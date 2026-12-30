"""Phase 9 Shared Quantitative Library (`p9lib.py`) — Sniper Convex Lab.

Owning research layer for all 7 Phase 9 axes:
  1. Unified Numba Tick-Exact High-R:R Simulator (`sim_events_p9`):
     - Market (kind=0), Pending Stop (kind=1), Conservative Pending Limit (kind=2: Ask<=L-buf / Bid>=L+buf)
     - Optional execution delay stress (`delay_ms`, e.g. 0 or 100 ms) for entries & SL modifications
     - Full calibrated 15-market cost model (embedded real Bid/Ask + extra_spread + slip + comm + DST Wed-3x swap)
     - Strict No-Same-Tick-Lookahead (checks SL before TP on current tick; updates MFE/BE/trail for subsequent ticks)
     - Full Exit Lab Matrix:
         E1: Pure Fixed Ultra-Long TP (no BE/trail)
         E2: Tight-SL + Fast BE_ARM Shield + Ultra-Long TP (both R-based & %-price-based)
         E3: Stepped Profit-Lock Ladder (up to 3 tiers) + Closed-Bar Chandelier/ATR Trail + Open/Mega Runner
         E4: Partial Profit ("Pay-the-Rent") + BE + Mega Runner (exact weighted R)
         E5: Early Invalidation / Adverse Cut (M5/M15 exit flag + Time-Decay stall cut)
         E6: Zero-Extra-Risk Winner Pyramiding (up to 3 legs; worst-case cluster loss strictly <= 1.0R)
     - Concurrency & cooldown enforcement (`max_pos`, `cooldown_ms`)
  2. Convex Robustness Gate (`convex_metrics`, `convex_outlier_suite`, `block_bootstrap_ci`,
     `mc_direction_flip`, `stitched_wfo_8fold`, `corr_vs_v122`, `run_convex_gate`):
     - Reports BOTH `RR_all` (true AvgWin/AvgLoss matching MT5) AND `RR_sig` (excluding BE scratches |R|<0.5),
       plus `Scratch%`, `Win3R%`, `Win5R%`, `MaxWinR`.
     - Replaces flawed `drop_top5%` with `Winsor99`, `DropTop1%`, `DropTop5Trades`, `DropBestMonth`, `DropBestYear`,
       Monthly Block-Bootstrap 95% CI, MC 1,000x Direction-Flip, 2D Plateau, Mechanical Lookahead Audit.
"""
import os
import sys
import math
import pickle
import datetime as dt
import numpy as np
from numba import njit

_THIS = os.path.dirname(os.path.abspath(__file__))
_LAB = os.path.dirname(os.path.dirname(_THIS))
for p in (
    os.path.join(_LAB, "scripts"),
    os.path.join(_LAB, "phase3", "scripts"),
    os.path.join(_LAB, "phase4", "scripts"),
    os.path.join(_LAB, "phase5", "scripts"),
    os.path.join(_LAB, "phase6", "scripts"),
    os.path.join(_LAB, "phase7", "scripts"),
    os.path.join(_LAB, "phase8", "scripts"),
):
    if p not in sys.path:
        sys.path.insert(0, p)

from p8lib import (
    P8_SYMBOLS, ASSET_CLASS, P8_TICK_SIZE, P8_MIN_LOT_USD_PER_PT, P8_COST,
    p8_stress_cost, curve_metrics, top_stagnations, simulate_multi_portfolio,
    plot_monthly_heatmap, IS_LO, IS_HI, OOS_LO, OOS_HI, FULL_LO, FULL_HI,
    ALL_72_MONTHS, YEARS, YEAR_BOUNDS, DAY, HOUR, M5,
    load_tf_bars, load_year_ticks_contig, d1_atr_causal, _dst_table,
    run_lookahead_audit,
)

P9_ROOT = os.path.dirname(_THIS)
P9_RES = os.path.join(P9_ROOT, "results")
P9_CHARTS = os.path.join(P9_ROOT, "charts")
P9_DATA = os.path.join(P9_ROOT, "data")
for _d in (P9_RES, P9_CHARTS, P9_DATA):
    os.makedirs(_d, exist_ok=True)

M15 = 15 * 60000
M30 = 30 * 60000


# ==============================================================================
# NUMBA HELPERS: SWAP NIGHTS & CORE SINGLE-TRADE / MULTI-LEG EXIT LAB KERNELS
# ==============================================================================
@njit(cache=True)
def _calc_nights(t_start, t_end, dst, triple_swap):
    if t_end <= t_start:
        return 0
    ndst = len(dst)
    sw_day = int(t_start // 86400000)
    h_sw = 21 if (0 <= sw_day < ndst and dst[sw_day] > 0) else 22
    nxt = sw_day * 86400000 + h_sw * 3600000
    if nxt <= t_start:
        sw_day += 1
        h_sw = 21 if (0 <= sw_day < ndst and dst[sw_day] > 0) else 22
        nxt = sw_day * 86400000 + h_sw * 3600000
    nights = 0
    while nxt <= t_end:
        if triple_swap > 0.5 and ((sw_day + 3) % 7) == 2:
            nights += 3
        else:
            nights += 1
        sw_day += 1
        h_sw = 21 if (0 <= sw_day < ndst and dst[sw_day] > 0) else 22
        nxt = sw_day * 86400000 + h_sw * 3600000
    return nights


@njit(cache=True)
def _sim_one_p9(
    i0, side, init_sl, init_tp, expire_or_exit_ts, max_hold_ms,
    # Exit Lab E2/E3/E4/E5 parameters:
    be_arm_r, be_lock_r,           # step 1 BE (in R; <=0 disables)
    be_arm_pct, be_lock_pct,       # optional %-price BE_ARM (GoldBeaver style; <=0 disables)
    step2_r, lock2_r,              # step 2 profit lock (in R; <=0 disables)
    step3_r, lock3_r,              # step 3 profit lock (in R; <=0 disables)
    trail_start_r, trail_atr_mult, # closed-bar Chandelier trail (trail_atr_mult <= 0 disables)
    trail_r_dist,                  # alternative R-based tick/bar trail distance (<=0 disables)
    partial_frac, partial_r, partial_be_r,  # E4 partial close (partial_frac <= 0 disables)
    stall_ms, stall_min_mfe_r,     # E5 time-decay stall exit (stall_ms <= 0 disables)
    use_m5_flag,                   # E5 M5 bar adverse-cut flag
    # Pyramid E6 parameters (add1_r <= 0 disables):
    pyr_add1_r, pyr_w1, pyr_add2_r, pyr_w2, pyr_sl_frac,
    # Market data & bar series:
    ts, bid, ask,
    bar_close_ts, bar_c, bar_h, bar_l, bar_atr,
    m5_close_ts, m5_flag,
    # Cost & latency:
    slip_e, slip_x, comm_rt, swap_night, extra_spread, triple_swap, dst,
    delay_ms, entry_px_override,
):
    """Simulate a single event (with optional E1..E6 management) strictly causally tick-by-tick.
    Returns (exit_idx, entry_px, exit_px, reason, risk, total_R, mfe_r, mae_r, nights, legs_used).
    Reason codes: 0=SL, 1=TP, 2=MAX_HOLD, 3=EXIT_TS, 4=TRAIL/LOCK_SL, 5=ADVERSE_FLAG, 6=STALL, -1=SKIP.
    """
    n = len(ts)
    if i0 < 0 or i0 >= n:
        return -1, 0.0, 0.0, -1, 0.0, 0.0, 0.0, 0.0, 0, 0

    # Apply entry execution latency if delay_ms > 0 and market/stop fill (not limit override)
    if delay_ms > 0 and entry_px_override <= 0.0:
        tgt_t = ts[i0] + delay_ms
        while i0 < n and ts[i0] < tgt_t:
            i0 += 1
        if i0 >= n:
            return -1, 0.0, 0.0, -1, 0.0, 0.0, 0.0, 0.0, 0, 0

    entry_ts = ts[i0]
    if entry_px_override > 0.0:
        entry = entry_px_override
    elif side > 0:
        entry = float(ask[i0]) + slip_e
    else:
        entry = float(bid[i0]) - slip_e

    risk = (entry - init_sl) if side > 0 else (init_sl - entry)
    if risk <= 1e-9:
        return -1, 0.0, 0.0, -1, 0.0, 0.0, 0.0, 0.0, 0, 0

    # Up to 3 legs (Leg 0 = primary, Leg 1 & 2 = E6 zero-extra-risk pyramid legs)
    leg_act = np.zeros(3, dtype=np.int8)
    leg_w = np.zeros(3, dtype=np.float64)
    leg_ent = np.zeros(3, dtype=np.float64)
    leg_ets = np.zeros(3, dtype=np.int64)
    leg_sl = np.zeros(3, dtype=np.float64)
    leg_tp = np.zeros(3, dtype=np.float64)
    leg_pend_sl = np.zeros(3, dtype=np.float64)
    leg_pend_ts = np.zeros(3, dtype=np.int64)

    leg_act[0] = 1
    leg_w[0] = 1.0
    leg_ent[0] = entry
    leg_ets[0] = entry_ts
    leg_sl[0] = init_sl
    leg_tp[0] = init_tp
    legs_used = 1

    realized_R = 0.0
    partial_done = False
    be_done = False
    s2_done = False
    s3_done = False
    trail_active = False
    mfe_px = entry
    mae_px = entry

    nb = len(bar_close_ts)
    jb = np.searchsorted(bar_close_ts, entry_ts, side="right")
    nm5 = len(m5_close_ts)
    jm5 = np.searchsorted(m5_close_ts, entry_ts, side="right")

    last_exit_idx = i0
    last_exit_px = entry
    last_reason = -1
    last_nights = 0

    for i in range(i0, n):
        t = ts[i]
        b = float(bid[i])
        a = float(ask[i])

        # 0. Apply any delayed SL modifications whose latency window has elapsed
        for lg in range(3):
            if leg_act[lg] == 1 and leg_pend_ts[lg] > 0 and t >= leg_pend_ts[lg]:
                nsl = leg_pend_sl[lg]
                if (side > 0 and nsl > leg_sl[lg] and nsl < b) or (side < 0 and nsl < leg_sl[lg] and nsl > a):
                    leg_sl[lg] = nsl
                leg_pend_ts[lg] = 0

        # 1. CHECK SL / TP FIRST ON CURRENT TICK (Zero Same-Tick Lookahead!)
        active_cnt = 0
        for lg in range(3):
            if leg_act[lg] == 0:
                continue
            hit_sl = False
            hit_tp = False
            ex_px = 0.0
            if side > 0:
                if b <= leg_sl[lg]:
                    hit_sl = True
                    ex_px = leg_sl[lg] - slip_x
                elif leg_tp[lg] > 0.0 and b >= leg_tp[lg]:
                    hit_tp = True
                    ex_px = leg_tp[lg]
            else:
                if a >= leg_sl[lg]:
                    hit_sl = True
                    ex_px = leg_sl[lg] + slip_x
                elif leg_tp[lg] > 0.0 and a <= leg_tp[lg]:
                    hit_tp = True
                    ex_px = leg_tp[lg]
            if hit_sl or hit_tp:
                ng = _calc_nights(leg_ets[lg], t, dst, triple_swap)
                gross = (ex_px - leg_ent[lg]) * side
                pnl = gross - comm_rt - swap_night * ng - extra_spread
                realized_R += leg_w[lg] * (pnl / risk)
                leg_act[lg] = 0
                last_exit_idx = i
                last_exit_px = ex_px
                last_nights = ng
                if hit_tp:
                    last_reason = 1
                else:
                    if (side > 0 and leg_sl[lg] > leg_ent[lg]) or (side < 0 and leg_sl[lg] < leg_ent[lg]):
                        last_reason = 4
                    else:
                        last_reason = 0
            else:
                active_cnt += 1

        if active_cnt == 0:
            mfe_r = (mfe_px - entry) * side / risk
            mae_r = (mae_px - entry) * side / risk
            return last_exit_idx, entry, last_exit_px, last_reason, risk, realized_R, mfe_r, mae_r, last_nights, legs_used

        # 2. CHECK TIME / SESSION EXIT
        force_reason = -1
        if max_hold_ms > 0 and (t - entry_ts) >= max_hold_ms:
            force_reason = 2
        elif expire_or_exit_ts > 0 and t >= expire_or_exit_ts:
            force_reason = 3

        # 3. E5 STALL / TIME-DECAY EXIT
        if force_reason < 0 and stall_ms > 0 and (t - entry_ts) >= stall_ms:
            cur_mfe_r = (mfe_px - entry) * side / risk
            cur_px = b if side > 0 else a
            cur_r = (cur_px - entry) * side / risk
            if cur_mfe_r < stall_min_mfe_r and cur_r < 0.0:
                force_reason = 6

        # 4. E5 M5 CLOSED-BAR ADVERSE FLAG EXIT
        if force_reason < 0 and use_m5_flag > 0 and nm5 > 0:
            while jm5 < nm5 and m5_close_ts[jm5] <= t:
                fl = m5_flag[jm5]
                jm5 += 1
                if (side > 0 and fl < -0.5) or (side < 0 and fl > 0.5):
                    force_reason = 5
                    break

        if force_reason >= 0:
            ex_px = (b - slip_x) if side > 0 else (a + slip_x)
            for lg in range(3):
                if leg_act[lg] == 1:
                    ng = _calc_nights(leg_ets[lg], t, dst, triple_swap)
                    gross = (ex_px - leg_ent[lg]) * side
                    pnl = gross - comm_rt - swap_night * ng - extra_spread
                    realized_R += leg_w[lg] * (pnl / risk)
                    leg_act[lg] = 0
                    last_nights = ng
            mfe_r = (mfe_px - entry) * side / risk
            mae_r = (mae_px - entry) * side / risk
            return i, entry, ex_px, force_reason, risk, realized_R, mfe_r, mae_r, last_nights, legs_used

        # 5. UPDATE MFE / MAE (using exit-side price)
        cur_p = b if side > 0 else a
        if side > 0:
            if cur_p > mfe_px:
                mfe_px = cur_p
            if cur_p < mae_px:
                mae_px = cur_p
        else:
            if cur_p < mfe_px:
                mfe_px = cur_p
            if cur_p > mae_px:
                mae_px = cur_p
        mfe_r = (mfe_px - entry) * side / risk
        fav_pct = (mfe_px - entry) * side / entry * 100.0

        # 6. E4 PARTIAL CLOSE ("Pay-the-Rent")
        if partial_frac > 0.0 and not partial_done and leg_act[0] == 1 and mfe_r >= partial_r:
            part_px = entry + side * partial_r * risk
            if (side > 0 and b >= part_px) or (side < 0 and a <= part_px):
                ng = _calc_nights(leg_ets[0], t, dst, triple_swap)
                gross = (part_px - leg_ent[0]) * side
                pnl = gross - comm_rt - swap_night * ng - extra_spread
                realized_R += partial_frac * (pnl / risk)
                leg_w[0] -= partial_frac
                partial_done = True
                # Move remaining runner SL to partial_be_r
                nsl = entry + side * partial_be_r * risk
                if (side > 0 and nsl > leg_sl[0]) or (side < 0 and nsl < leg_sl[0]):
                    if delay_ms > 0:
                        leg_pend_sl[0] = nsl
                        leg_pend_ts[0] = t + delay_ms
                    elif (side > 0 and nsl < b) or (side < 0 and nsl > a):
                        leg_sl[0] = nsl

        # 7. E2 / E3 STEPPED PROFIT-LOCK LADDER (applies to Leg 0 and tightens cluster SL)
        want_sl = leg_sl[0]
        if be_arm_r > 0.0 and not be_done and mfe_r >= be_arm_r:
            cand = entry + side * be_lock_r * risk
            if (side > 0 and cand > want_sl) or (side < 0 and cand < want_sl):
                want_sl = cand
            be_done = True
        if be_arm_pct > 0.0 and not be_done and fav_pct >= be_arm_pct:
            cand = entry + side * (entry * be_lock_pct / 100.0)
            if (side > 0 and cand > want_sl) or (side < 0 and cand < want_sl):
                want_sl = cand
            be_done = True
        if step2_r > 0.0 and not s2_done and mfe_r >= step2_r:
            cand = entry + side * lock2_r * risk
            if (side > 0 and cand > want_sl) or (side < 0 and cand < want_sl):
                want_sl = cand
            s2_done = True
        if step3_r > 0.0 and not s3_done and mfe_r >= step3_r:
            cand = entry + side * lock3_r * risk
            if (side > 0 and cand > want_sl) or (side < 0 and cand < want_sl):
                want_sl = cand
            s3_done = True

        # 8. E3 CLOSED-BAR CHANDELIER ATR TRAIL (strictly causal bar close)
        if trail_atr_mult > 0.0 and nb > 0:
            while jb < nb and bar_close_ts[jb] <= t:
                bc_val = bar_c[jb]
                ba_val = bar_atr[jb]
                jb += 1
                if ba_val > 0.0 and mfe_r >= trail_start_r:
                    trail_active = True
                    # Chandelier from MFE or closed bar
                    ref_tr = mfe_px
                    cand = ref_tr - side * trail_atr_mult * ba_val
                    if (side > 0 and cand > want_sl) or (side < 0 and cand < want_sl):
                        want_sl = cand

        # Alternative R-based trail distance
        if trail_r_dist > 0.0 and mfe_r >= trail_start_r:
            trail_active = True
            cand = mfe_px - side * trail_r_dist * risk
            if (side > 0 and cand > want_sl) or (side < 0 and cand < want_sl):
                want_sl = cand

        # Commit SL tightening across all active legs (with optional delay_ms)
        for lg in range(3):
            if leg_act[lg] == 1:
                if (side > 0 and want_sl > leg_sl[lg] + 1e-9) or (side < 0 and want_sl < leg_sl[lg] - 1e-9):
                    if delay_ms > 0:
                        if leg_pend_ts[lg] == 0 or (side > 0 and want_sl > leg_pend_sl[lg]) or (side < 0 and want_sl < leg_pend_sl[lg]):
                            leg_pend_sl[lg] = want_sl
                            leg_pend_ts[lg] = t + delay_ms
                    else:
                        if (side > 0 and want_sl < b) or (side < 0 and want_sl > a):
                            leg_sl[lg] = want_sl

        # 9. E6 ZERO-EXTRA-RISK WINNER PYRAMIDING (Legs 1 & 2)
        if pyr_add1_r > 0.0 and legs_used == 1 and leg_act[0] == 1 and mfe_r >= pyr_add1_r:
            # Lock Leg 0 SL high enough so Leg 1's risk is 100% funded by Leg 0 locked profit (0 extra risk!)
            new_ent = (a + slip_e) if side > 0 else (b - slip_e)
            sl2 = new_ent - side * (pyr_sl_frac * risk)
            # Compute worst-case cluster loss if both legs stop at sl2 (or leg0 stops at max(leg_sl[0], sl2))
            eff_sl0 = sl2 if ((side > 0 and sl2 > leg_sl[0]) or (side < 0 and sl2 < leg_sl[0])) else leg_sl[0]
            if (side > 0 and eff_sl0 < b and sl2 < b) or (side < 0 and eff_sl0 > a and sl2 > a):
                wc_leg0 = leg_w[0] * ((eff_sl0 - leg_ent[0]) * side / risk)
                wc_leg1 = pyr_w1 * ((sl2 - new_ent) * side / risk)
                # Strict Zero-Extra-Risk invariant: worst-case cluster R >= -0.05R (better than -1.0R!)
                if (wc_leg0 + wc_leg1) >= -0.05:
                    leg_sl[0] = eff_sl0
                    leg_act[1] = 1
                    leg_w[1] = pyr_w1
                    leg_ent[1] = new_ent
                    leg_ets[1] = t
                    leg_sl[1] = sl2
                    leg_tp[1] = init_tp
                    legs_used = 2

        if pyr_add2_r > 0.0 and legs_used == 2 and leg_act[0] == 1 and leg_act[1] == 1 and mfe_r >= pyr_add2_r:
            new_ent = (a + slip_e) if side > 0 else (b - slip_e)
            sl3 = new_ent - side * (pyr_sl_frac * risk)
            eff_sl0 = sl3 if ((side > 0 and sl3 > leg_sl[0]) or (side < 0 and sl3 < leg_sl[0])) else leg_sl[0]
            eff_sl1 = sl3 if ((side > 0 and sl3 > leg_sl[1]) or (side < 0 and sl3 < leg_sl[1])) else leg_sl[1]
            if (side > 0 and eff_sl0 < b and eff_sl1 < b and sl3 < b) or (side < 0 and eff_sl0 > a and eff_sl1 > a and sl3 > a):
                wc0 = leg_w[0] * ((eff_sl0 - leg_ent[0]) * side / risk)
                wc1 = leg_w[1] * ((eff_sl1 - leg_ent[1]) * side / risk)
                wc2 = pyr_w2 * ((sl3 - new_ent) * side / risk)
                if (wc0 + wc1 + wc2) >= 0.0:
                    leg_sl[0] = eff_sl0
                    leg_sl[1] = eff_sl1
                    leg_act[2] = 1
                    leg_w[2] = pyr_w2
                    leg_ent[2] = new_ent
                    leg_ets[2] = t
                    leg_sl[2] = sl3
                    leg_tp[2] = init_tp
                    legs_used = 3

    # End of tick array: close any remaining open legs at last tick
    ex_px = (float(bid[n - 1]) - slip_x) if side > 0 else (float(ask[n - 1]) + slip_x)
    for lg in range(3):
        if leg_act[lg] == 1:
            ng = _calc_nights(leg_ets[lg], ts[n - 1], dst, triple_swap)
            gross = (ex_px - leg_ent[lg]) * side
            pnl = gross - comm_rt - swap_night * ng - extra_spread
            realized_R += leg_w[lg] * (pnl / risk)
            last_nights = ng
    mfe_r = (mfe_px - entry) * side / risk
    mae_r = (mae_px - entry) * side / risk
    return n - 1, entry, ex_px, 2, risk, realized_R, mfe_r, mae_r, last_nights, legs_used


@njit(cache=True)
def _sim_batch_p9_year(
    entry_ts, side, sl, tp, trig, expire_ts, ord_kind, exit_ts, max_hold_ms,
    # Exit Lab config (scalar per batch):
    be_arm_r, be_lock_r, be_arm_pct, be_lock_pct,
    step2_r, lock2_r, step3_r, lock3_r,
    trail_start_r, trail_atr_mult, trail_r_dist,
    partial_frac, partial_r, partial_be_r,
    stall_ms, stall_min_mfe_r, use_m5_flag,
    pyr_add1_r, pyr_w1, pyr_add2_r, pyr_w2, pyr_sl_frac,
    # Concurrency & spread gate:
    max_pos, cooldown_ms, spread_cap,
    # Ticks & bars:
    ts, bid, ask,
    bar_close_ts, bar_c, bar_h, bar_l, bar_atr,
    m5_close_ts, m5_flag,
    # Costs & latency:
    slip_e, slip_x, comm_rt, swap_night, extra_spread, limit_buf, triple_swap, dst, delay_ms,
):
    n = len(entry_ts)
    nt = len(ts)
    # cols: fill_ts, exit_ts, entry_px, exit_px, reason, risk, total_R, mfe_r, mae_r, nights, legs_used
    out = np.zeros((n, 11), dtype=np.float64)
    out[:, 4] = -1.0

    # Simple concurrency tracker (up to 64 concurrent positions)
    open_exits = np.zeros(64, dtype=np.int64)
    n_open = 0
    last_fill_ts = -1000000000000

    for k in range(n):
        et = entry_ts[k]
        sd = side[k]
        i0 = np.searchsorted(ts, et, side="left")
        if i0 >= nt:
            continue

        # Enforce pending trigger (kind 1 = Stop, kind 2 = Conservative Limit)
        entry_ov = 0.0
        if ord_kind[k] == 1 or ord_kind[k] == 2:
            tr_px = trig[k]
            if tr_px <= 0.0:
                continue
            lim_i = nt
            if expire_ts[k] > 0 and expire_ts[k] < ts[nt - 1]:
                lim_i = np.searchsorted(ts, expire_ts[k], side="right")
            if exit_ts[k] > 0 and exit_ts[k] < ts[nt - 1]:
                e2 = np.searchsorted(ts, exit_ts[k], side="left")
                if e2 < lim_i:
                    lim_i = e2
            found = -1
            if ord_kind[k] == 1:
                for j in range(i0, lim_i):
                    if sd > 0:
                        if float(ask[j]) >= tr_px:
                            found = j
                            break
                    else:
                        if float(bid[j]) <= tr_px:
                            found = j
                            break
                if found < 0:
                    continue
                i0 = found
                # If delay_ms == 0, book Stop at max(trig, ask) + slip_e; if delay_ms > 0, _sim_one_p9 delays!
                if delay_ms <= 0:
                    if sd > 0:
                        ap = float(ask[i0])
                        entry_ov = (tr_px if tr_px > ap else ap) + slip_e
                    else:
                        bp = float(bid[i0])
                        entry_ov = (tr_px if tr_px < bp else bp) - slip_e
            else:
                # Conservative limit fill: must trade strictly through limit by limit_buf; filled at limit_px
                for j in range(i0, lim_i):
                    if sd > 0:
                        if float(ask[j]) <= tr_px - limit_buf:
                            found = j
                            entry_ov = tr_px
                            break
                    else:
                        if float(bid[j]) >= tr_px + limit_buf:
                            found = j
                            entry_ov = tr_px
                            break
                if found < 0:
                    continue
                i0 = found

        fill_t = ts[i0]

        # Spread cap at fill
        if spread_cap > 0.0 and (float(ask[i0]) - float(bid[i0])) > spread_cap:
            continue

        # Cooldown check
        if cooldown_ms > 0 and (fill_t - last_fill_ts) < cooldown_ms:
            continue

        # Concurrency check (prune exited trades)
        if max_pos > 0:
            w_idx = 0
            for m in range(n_open):
                if open_exits[m] > fill_t:
                    open_exits[w_idx] = open_exits[m]
                    w_idx += 1
            n_open = w_idx
            if n_open >= max_pos:
                continue

        # Adjust relative SL/TP if sl[k] was passed as distance (< 0 sentinel means distance = -sl[k])
        ep_est = entry_ov if entry_ov > 0.0 else (float(ask[i0]) + slip_e if sd > 0 else float(bid[i0]) - slip_e)
        sl_px = (ep_est - sd * (-sl[k])) if sl[k] < 0.0 else sl[k]
        if tp[k] < 0.0:
            # negative tp sentinel means TP in R-multiples relative to actual risk!
            r_est = abs(ep_est - sl_px)
            tp_px = ep_est + sd * ((-tp[k]) * r_est)
        else:
            tp_px = tp[k]

        ei, epx, xpx, rsn, rsk, tot_r, mfe_r, mae_r, ng, legs = _sim_one_p9(
            i0, sd, sl_px, tp_px, exit_ts[k], max_hold_ms[k],
            be_arm_r, be_lock_r, be_arm_pct, be_lock_pct,
            step2_r, lock2_r, step3_r, lock3_r,
            trail_start_r, trail_atr_mult, trail_r_dist,
            partial_frac, partial_r, partial_be_r,
            stall_ms, stall_min_mfe_r, use_m5_flag,
            pyr_add1_r, pyr_w1, pyr_add2_r, pyr_w2, pyr_sl_frac,
            ts, bid, ask,
            bar_close_ts, bar_c, bar_h, bar_l, bar_atr,
            m5_close_ts, m5_flag,
            slip_e, slip_x, comm_rt, swap_night, extra_spread, triple_swap, dst,
            delay_ms, entry_ov,
        )
        if ei < 0 or rsn < 0:
            continue

        out[k, 0] = fill_t
        out[k, 1] = ts[ei]
        out[k, 2] = epx
        out[k, 3] = xpx
        out[k, 4] = rsn
        out[k, 5] = rsk
        out[k, 6] = tot_r
        out[k, 7] = mfe_r
        out[k, 8] = mae_r
        out[k, 9] = ng
        out[k, 10] = legs

        last_fill_ts = fill_t
        if max_pos > 0 and n_open < 64:
            open_exits[n_open] = ts[ei]
            n_open += 1

    return out


# ==============================================================================
# EXIT LAB PRESET CONFIGS (E1..E6)
# ==============================================================================
def exit_cfg(**kw):
    """Build Exit Lab config dict with clean defaults (pure E1 by default)."""
    cfg = dict(
        be_arm_r=0.0, be_lock_r=0.05,
        be_arm_pct=0.0, be_lock_pct=0.0225,
        step2_r=0.0, lock2_r=0.0,
        step3_r=0.0, lock3_r=0.0,
        trail_start_r=0.0, trail_atr_mult=0.0, trail_r_dist=0.0,
        partial_frac=0.0, partial_r=0.0, partial_be_r=0.05,
        stall_ms=0, stall_min_mfe_r=0.5, use_m5_flag=0,
        pyr_add1_r=0.0, pyr_w1=0.5, pyr_add2_r=0.0, pyr_w2=0.5, pyr_sl_frac=0.8,
        tp_r_override=None,  # if set, overrides event tp with -tp_r_override (R multiple) or 0.0 (open runner)
    )
    cfg.update(kw)
    return cfg


EXIT_LAB_PRESETS = {
    "E1_TP5":       exit_cfg(tp_r_override=5.0),
    "E1_TP8":       exit_cfg(tp_r_override=8.0),
    "E1_TP12":      exit_cfg(tp_r_override=12.0),
    "E2_BE08_TP8":  exit_cfg(be_arm_r=0.8, be_lock_r=0.05, tp_r_override=8.0),
    "E2_BE12_TP10": exit_cfg(be_arm_r=1.2, be_lock_r=0.05, tp_r_override=10.0),
    "E3_Lad_Ch25":  exit_cfg(be_arm_r=1.3, be_lock_r=0.05, step2_r=2.8, lock2_r=1.0, step3_r=5.0, lock3_r=2.5,
                             trail_start_r=2.0, trail_atr_mult=2.5, tp_r_override=0.0),
    "E3_Lad_Ch35":  exit_cfg(be_arm_r=1.5, be_lock_r=0.05, step2_r=3.0, lock2_r=1.0, step3_r=6.0, lock3_r=3.0,
                             trail_start_r=2.5, trail_atr_mult=3.5, tp_r_override=0.0),
    "E4_P30@25_Ch": exit_cfg(partial_frac=0.30, partial_r=2.5, partial_be_r=0.05,
                             step2_r=4.0, lock2_r=1.5, trail_start_r=2.5, trail_atr_mult=3.0, tp_r_override=0.0),
    "E5_Stall6h_L": exit_cfg(be_arm_r=1.2, be_lock_r=0.05, step2_r=2.8, lock2_r=1.0,
                             trail_start_r=2.0, trail_atr_mult=2.8, stall_ms=6 * HOUR, stall_min_mfe_r=0.5, tp_r_override=0.0),
    "E6_Pyr_Ch30":  exit_cfg(be_arm_r=1.3, be_lock_r=0.05, step2_r=2.8, lock2_r=1.0,
                             trail_start_r=2.0, trail_atr_mult=3.0,
                             pyr_add1_r=1.8, pyr_w1=0.6, pyr_add2_r=3.8, pyr_w2=0.5, pyr_sl_frac=0.75,
                             tp_r_override=0.0),
}


def sim_events_p9(
    ev, symbol="XAUUSD", cost_mult=1.0, exit_spec=None,
    max_pos=1, cooldown_ms=0, spread_cap=0.0, delay_ms=0,
    bar_ctx=None, m5_flag_ctx=None, tick_cache=None,
    years=YEARS,
):
    """Run tick-exact Phase 9 simulation across years.

    ev: dict with arrays:
      - entry_ts (int64 ms), side (int8 +1/-1), sl (float64 price, OR negative = SL distance!),
      - tp (float64 price, 0=open, OR negative = TP in R multiples!)
      Optional: trig, expire_ts, ord_kind (0/1/2), exit_ts, max_hold_ms
    bar_ctx: optional tuple (bar_close_ts int64, bar_c, bar_h, bar_l, bar_atr) for Chandelier trail.
    """
    n = len(ev["entry_ts"])
    if n == 0:
        return []
    ec = exit_cfg() if exit_spec is None else dict(exit_spec)
    c = p8_stress_cost(symbol, cost_mult)
    dst = _dst_table()

    order = np.argsort(ev["entry_ts"], kind="stable")
    et_all = np.asarray(ev["entry_ts"], dtype=np.int64)[order]
    sd_all = np.asarray(ev["side"], dtype=np.int8)[order]
    sl_all = np.asarray(ev["sl"], dtype=np.float64)[order]
    if ec.get("tp_r_override") is not None:
        ov = float(ec["tp_r_override"])
        tp_all = np.full(n, -ov if ov > 0.0 else 0.0, dtype=np.float64)
    else:
        tp_all = np.asarray(ev.get("tp", np.zeros(n)), dtype=np.float64)[order]
    trig_all = np.asarray(ev.get("trig", np.zeros(n)), dtype=np.float64)[order]
    exp_all = np.asarray(ev.get("expire_ts", np.zeros(n)), dtype=np.int64)[order]
    ok_all = np.asarray(ev.get("ord_kind", np.zeros(n)), dtype=np.int8)[order]
    xts_all = np.asarray(ev.get("exit_ts", np.zeros(n)), dtype=np.int64)[order]
    mh_all = np.asarray(ev.get("max_hold_ms", np.full(n, 7 * DAY)), dtype=np.int64)[order]

    if bar_ctx is not None:
        b_cts, b_c, b_h, b_l, b_atr = bar_ctx
    else:
        b_cts = np.zeros(0, dtype=np.int64)
        b_c = b_h = b_l = b_atr = np.zeros(0, dtype=np.float64)

    if m5_flag_ctx is not None:
        m5_cts, m5_fl = m5_flag_ctx
    else:
        m5_cts = np.zeros(0, dtype=np.int64)
        m5_fl = np.zeros(0, dtype=np.float64)

    yrs_arr = np.array([dt.datetime.fromtimestamp(int(t) / 1000.0, dt.timezone.utc).year for t in et_all])
    trades = []
    for yr in years:
        idx = np.flatnonzero(yrs_arr == yr)
        if len(idx) == 0:
            continue
        if tick_cache is not None and (symbol, yr) in tick_cache:
            ts, bid, ask = tick_cache[(symbol, yr)]
        else:
            tk = load_year_ticks_contig(symbol, yr)
            if tk is None:
                continue
            ts, bid, ask = tk
            if tick_cache is not None:
                tick_cache[(symbol, yr)] = tk

        res = _sim_batch_p9_year(
            et_all[idx], sd_all[idx], sl_all[idx], tp_all[idx],
            trig_all[idx], exp_all[idx], ok_all[idx], xts_all[idx], mh_all[idx],
            float(ec["be_arm_r"]), float(ec["be_lock_r"]),
            float(ec["be_arm_pct"]), float(ec["be_lock_pct"]),
            float(ec["step2_r"]), float(ec["lock2_r"]),
            float(ec["step3_r"]), float(ec["lock3_r"]),
            float(ec["trail_start_r"]), float(ec["trail_atr_mult"]), float(ec["trail_r_dist"]),
            float(ec["partial_frac"]), float(ec["partial_r"]), float(ec["partial_be_r"]),
            int(ec["stall_ms"]), float(ec["stall_min_mfe_r"]), int(ec["use_m5_flag"]),
            float(ec["pyr_add1_r"]), float(ec["pyr_w1"]),
            float(ec["pyr_add2_r"]), float(ec["pyr_w2"]), float(ec["pyr_sl_frac"]),
            int(max_pos), int(cooldown_ms), float(spread_cap),
            ts, bid, ask,
            b_cts, b_c, b_h, b_l, b_atr,
            m5_cts, m5_fl,
            float(c["slip_entry"]), float(c["slip_exit"]),
            float(c["comm_round_turn"]), float(c["swap_night"]),
            float(c.get("extra_spread", 0.0)), float(c.get("limit_buf", 0.0)),
            float(c.get("triple_swap", 1.0)), dst, int(delay_ms),
        )
        ylo, yhi = YEAR_BOUNDS[yr]
        for j in range(len(idx)):
            if res[j, 4] < 0:
                continue
            ft = int(res[j, 0])
            if ft < ylo or ft >= yhi:
                continue
            trades.append(dict(
                idx=int(order[idx[j]]),
                entry_ts=ft,
                exit_ts=int(res[j, 1]),
                side=int(sd_all[idx[j]]),
                entry=float(res[j, 2]),
                exit=float(res[j, 3]),
                reason=int(res[j, 4]),
                risk=float(res[j, 5]),
                R=float(res[j, 6]),
                mfe_r=float(res[j, 7]),
                mae_r=float(res[j, 8]),
                nights=int(res[j, 9]),
                legs=int(res[j, 10]),
            ))
    trades.sort(key=lambda x: x["exit_ts"])
    return trades


# ==============================================================================
# CONVEX METRICS & ROBUSTNESS GATE
# ==============================================================================
def convex_metrics(trades, symbol="XAUUSD", start_ms=FULL_LO, end_ms=FULL_HI):
    """Full Phase 9 Sniper Convex metrics (extends Phase 8 curve_metrics with RR_sig, Scratch%, Tail stats)."""
    m = curve_metrics(trades, symbol=symbol, start_ms=start_ms, end_ms=end_ms)
    if m["n"] == 0:
        m.update(
            rr_all=0.0, rr_sig=0.0, scratch_pct=0.0,
            win3r_pct=0.0, win5r_pct=0.0, max_win_r=0.0,
            min_n_mo=0, r_6m=0.0, r_12m=0.0,
            winsor99_net=0.0, winsor99_pf=0.0,
            drop1pct_net=0.0, drop1pct_pf=0.0,
            drop5tr_net=0.0, drop5tr_pf=0.0,
            drop_best_mo=0.0, drop_best_yr=0.0,
        )
        return m

    R = np.array([t["R"] for t in trades], dtype=np.float64)
    wins = R[R > 0.0]
    losses = R[R <= 0.0]
    rr_all = (float(wins.mean()) / float(-losses.mean())) if (len(wins) and len(losses) and losses.mean() < -1e-12) else 0.0

    sig_w = R[R >= 0.5]
    sig_l = R[R <= -0.5]
    rr_sig = (float(sig_w.mean()) / float(-sig_l.mean())) if (len(sig_w) and len(sig_l) and sig_l.mean() < -1e-12) else 0.0

    scratch_pct = float(np.mean(np.abs(R) < 0.35) * 100.0)
    win3r_pct = float(np.mean(R >= 3.0) * 100.0)
    win5r_pct = float(np.mean(R >= 5.0) * 100.0)
    max_win_r = float(np.max(R))

    # Min trades per month across active span months
    m_counts = list(m["monthly_n"].values())
    min_n_mo = int(min(m_counts)) if m_counts else 0

    # Recent 6M / 12M (2026-07..12, 2026-01..12)
    t6m = int(dt.datetime(2026, 7, 1, tzinfo=dt.timezone.utc).timestamp() * 1000)
    t12m = YEAR_BOUNDS[2026][0]
    r_6m = float(sum(t["R"] for t in trades if t["exit_ts"] >= t6m))
    r_12m = float(sum(t["R"] for t in trades if t["exit_ts"] >= t12m))

    # Convex-appropriate outlier suite
    p99 = float(np.percentile(R, 99))
    rw = np.minimum(R, p99)
    w_gp = float(rw[rw > 0].sum()); w_gl = float(-rw[rw <= 0].sum())
    winsor99_net = float(rw.sum())
    winsor99_pf = w_gp / w_gl if w_gl > 1e-12 else 99.0

    rs = np.sort(R)
    k1 = max(1, int(math.floor(0.01 * len(rs))))
    r_d1 = rs[:-k1] if len(rs) > k1 else np.zeros(0)
    d1_gp = float(r_d1[r_d1 > 0].sum()); d1_gl = float(-r_d1[r_d1 <= 0].sum())
    drop1pct_net = float(r_d1.sum())
    drop1pct_pf = d1_gp / d1_gl if d1_gl > 1e-12 else 0.0

    r_d5 = rs[:-5] if len(rs) > 5 else np.zeros(0)
    d5_gp = float(r_d5[r_d5 > 0].sum()); d5_gl = float(-r_d5[r_d5 <= 0].sum())
    drop5tr_net = float(r_d5.sum())
    drop5tr_pf = d5_gp / d5_gl if d5_gl > 1e-12 else 0.0

    best_mo = max(m["monthly_r"].values()) if m["monthly_r"] else 0.0
    drop_best_mo = m["net_r"] - best_mo
    best_yr = max(v["net"] for v in m["years"].values()) if m["years"] else 0.0
    drop_best_yr = m["net_r"] - best_yr

    m.update(
        rr_all=rr_all, rr_sig=rr_sig, scratch_pct=scratch_pct,
        win3r_pct=win3r_pct, win5r_pct=win5r_pct, max_win_r=max_win_r,
        min_n_mo=min_n_mo, r_6m=r_6m, r_12m=r_12m,
        winsor99_net=winsor99_net, winsor99_pf=winsor99_pf,
        drop1pct_net=drop1pct_net, drop1pct_pf=drop1pct_pf,
        drop5tr_net=drop5tr_net, drop5tr_pf=drop5tr_pf,
        drop_best_mo=drop_best_mo, drop_best_yr=drop_best_yr,
    )
    return m


def fmt_convex_row(name, trades, symbol="XAUUSD"):
    m = convex_metrics(trades, symbol=symbol)
    if m["n"] == 0:
        return f"{name:32s} n=0"
    yrs = " ".join(f"{str(y)[2:]}:{m['years'][y]['net']:+.0f}" for y in YEARS)
    return (
        f"{name:32s} n={m['n']:4d} tpd={m['tpd']:.2f} m>={m['min_n_mo']:2d} "
        f"WR={m['wr']:4.1f}% RR={m['rr_all']:4.2f}({m['rr_sig']:4.2f}) MaxW={m['max_win_r']:4.1f} "
        f"PF={m['pf']:4.2f} Net={m['net_r']:+7.1f} DD={m['maxdd_r']:5.1f} Cal={m['calmar']:4.2f} "
        f"CL={m['max_cl']:2d} Stag={m['max_stag_d']:3d}d 0W={m['zero_win_m']:2d} "
        f"SL90={m['sl_p90']:4.1f} | IS={m['is_net']:+6.1f}({m['is_pf']:.2f}) "
        f"OOS={m['oos_net']:+6.1f}({m['oos_pf']:.2f}) | {m['pos_years']}/6 {yrs}"
    )


def block_bootstrap_ci(trades, n_boot=2000, seed=42):
    """Calendar-month block bootstrap 95% CI on trade expectancy (R/trade) and Total NetR."""
    if not trades:
        return (0.0, 0.0), (0.0, 0.0)
    by_mo = {m: [] for m in ALL_72_MONTHS}
    for t in trades:
        d = dt.datetime.fromtimestamp(t["exit_ts"] / 1000.0, dt.timezone.utc)
        k = f"{d.year}-{d.month:02d}"
        if k in by_mo:
            by_mo[k].append(t["R"])
    blocks = [np.array(by_mo[m], dtype=np.float64) for m in ALL_72_MONTHS]
    rng = np.random.default_rng(seed)
    n_b = len(blocks)
    exp_s = np.empty(n_boot, dtype=np.float64)
    net_s = np.empty(n_boot, dtype=np.float64)
    for b in range(n_boot):
        idx = rng.integers(0, n_b, size=n_b)
        tot = 0.0
        cnt = 0
        for ii in idx:
            arr = blocks[ii]
            tot += float(arr.sum())
            cnt += len(arr)
        net_s[b] = tot
        exp_s[b] = tot / max(cnt, 1)
    return (
        (float(np.percentile(exp_s, 2.5)), float(np.percentile(exp_s, 97.5))),
        (float(np.percentile(net_s, 2.5)), float(np.percentile(net_s, 97.5))),
    )


def mc_direction_flip(ev, symbol="XAUUSD", cost_mult=1.0, exit_spec=None,
                      max_pos=1, cooldown_ms=0, spread_cap=0.0,
                      bar_ctx=None, m5_flag_ctx=None, tick_cache=None,
                      n_trials=1000, seed=42):
    """Exact 1,000x Direction-Flip Monte Carlo p-value (preserves entry timestamps, SL distance, TP R-mult)."""
    tr_obs = sim_events_p9(ev, symbol, cost_mult, exit_spec, max_pos, cooldown_ms, spread_cap, 0,
                           bar_ctx, m5_flag_ctx, tick_cache)
    obs_net = float(sum(t["R"] for t in tr_obs))
    if not tr_obs:
        return dict(obs=0.0, mean=0.0, p99=0.0, p_value=1.0)

    # Mirror every event around entry price (using SL distance and TP R-mult)
    n = len(ev["entry_ts"])
    # Run once with flipped side (requires SL as negative distance or mirrored around ref)
    ev_m = {k: np.array(v, copy=True) for k, v in ev.items()}
    ev_m["side"] = -np.asarray(ev["side"], dtype=np.int8)
    if "ref" in ev:
        ref = np.asarray(ev["ref"], dtype=np.float64)
        sl_a = np.asarray(ev["sl"], dtype=np.float64)
        ev_m["sl"] = np.where(sl_a < 0.0, sl_a, 2.0 * ref - sl_a)
        if "tp" in ev:
            tp_a = np.asarray(ev["tp"], dtype=np.float64)
            ev_m["tp"] = np.where(tp_a <= 0.0, tp_a, 2.0 * ref - tp_a)
        if "trig" in ev:
            tr_a = np.asarray(ev["trig"], dtype=np.float64)
            ev_m["trig"] = np.where(tr_a <= 0.0, tr_a, 2.0 * ref - tr_a)
    tr_flip = sim_events_p9(ev_m, symbol, cost_mult, exit_spec, max_pos, cooldown_ms, spread_cap, 0,
                            bar_ctx, m5_flag_ctx, tick_cache)

    r0 = np.zeros(n, dtype=np.float64)
    r1 = np.zeros(n, dtype=np.float64)
    for t in tr_obs:
        r0[t["idx"]] = t["R"]
    for t in tr_flip:
        r1[t["idx"]] = t["R"]

    rng = np.random.default_rng(seed)
    sims = np.empty(n_trials, dtype=np.float64)
    for k in range(n_trials):
        fl = rng.random(n) < 0.5
        sims[k] = float(np.where(fl, r1, r0).sum())
    pval = float(np.mean(sims >= obs_net))
    return dict(obs=obs_net, mean=float(sims.mean()), p95=float(np.percentile(sims, 95)),
                p99=float(np.percentile(sims, 99)), p_value=pval, sims=sims)


def stitched_wfo_8fold(trades):
    """Evaluate 8 non-overlapping 6-month folds across 2023H1..2026H2."""
    folds = []
    pos_f = 0
    all_r = []
    for y in (2023, 2024, 2025, 2026):
        for half, m0, m1 in (("H1", 1, 7), ("H2", 7, 13)):
            t0 = int(dt.datetime(y, m0, 1, tzinfo=dt.timezone.utc).timestamp() * 1000)
            t1 = int(dt.datetime(y + (1 if m1 == 13 else 0), 1 if m1 == 13 else m1, 1, tzinfo=dt.timezone.utc).timestamp() * 1000)
            rr = [t["R"] for t in trades if t0 <= t["exit_ts"] < t1]
            net = float(sum(rr))
            if net > 0.0:
                pos_f += 1
            folds.append((f"{y}{half}", len(rr), net))
            all_r.extend(rr)
    arr = np.array(all_r, dtype=np.float64)
    gp = float(arr[arr > 0].sum()) if len(arr) else 0.0
    gl = float(-arr[arr <= 0].sum()) if len(arr) else 0.0
    pf = gp / gl if gl > 1e-12 else (99.0 if gp > 0 else 0.0)
    return dict(n=len(arr), net=float(arr.sum()), pf=pf, pos_folds=pos_f, folds=folds)


# ==============================================================================
# v1.22 BASELINES & CORRELATION
# ==============================================================================
def load_or_build_v122_baselines():
    """Load or build cached daily/monthly R series for Flagship Penta, Trio, and Iron Stops v3."""
    cache_p = os.path.join(P9_DATA, "v122_baselines.pkl")
    if os.path.exists(cache_p):
        with open(cache_p, "rb") as f:
            return pickle.load(f)

    vp_p = os.path.join(_LAB, "data", "phase6", "validation_portfolio.pkl")
    bc_p = os.path.join(_LAB, "data", "phase6", "beaver_core.pkl")
    ir_p = os.path.join(_LAB, "phase8", "results", "p8_iron_v2_validate.pkl")
    out = {}

    if os.path.exists(vp_p):
        vp = pickle.load(open(vp_p, "rb"))
        fin = vp["finalists"]
        trio = simulate_multi_portfolio(
            {"ComboSafe": fin["ComboSafe_Clean"][1.0],
             "ReaperSafe": fin["Reaper_Safe2347_Clean"][1.0],
             "TitanH1": fin["TitanH1_Pct_Clean"][1.0]},
            cap=3.0,
        )["trades"]
        out["Flagship_Trio"] = dict(trades=trio, metrics=curve_metrics(trio, "XAUUSD"))

        # Flagship Penta: SuperCore (ComboSafe + deduped HW_500) + Reaper + Titan + UBS Strict (cap OFF)
        penta_d = {
            "ComboSafe": fin["ComboSafe_Clean"][1.0],
            "ReaperSafe": fin["Reaper_Safe2347_Clean"][1.0],
            "TitanH1": fin["TitanH1_Pct_Clean"][1.0],
            "UBS_Strict": fin["UBS_P5_Hard250"][1.0],
        }
        if os.path.exists(bc_p):
            bc = pickle.load(open(bc_p, "rb"))
            if "Ch_HiWR_B_500_050_040" in bc:
                penta_d["HW_500"] = bc["Ch_HiWR_B_500_050_040"]
        penta = simulate_multi_portfolio(penta_d, cap=0.0)["trades"]
        out["Flagship_Penta"] = dict(trades=penta, metrics=curve_metrics(penta, "XAUUSD"))

    if os.path.exists(ir_p):
        ir = pickle.load(open(ir_p, "rb"))
        # Locate Iron v3 trades in p8_iron_v2_validate.pkl
        for k, v in ir.items():
            if "Lock1@2.5" in str(k) or "v3" in str(k).lower():
                tr = v[1.0] if isinstance(v, dict) and 1.0 in v else v
                if isinstance(tr, list) and tr:
                    out["Iron_Stops_v3"] = dict(trades=tr, metrics=curve_metrics(tr, "XAUUSD"))
                    break

    with open(cache_p, "wb") as f:
        pickle.dump(out, f)
    return out


def corr_vs_v122(trades, baselines=None):
    """Compute Daily & Monthly Pearson correlation against Flagship Penta, Trio, and Iron Stops v3."""
    if baselines is None:
        baselines = load_or_build_v122_baselines()
    m = curve_metrics(trades, "XAUUSD")
    d_x = m["daily_r"]
    m_x = np.array([m["monthly_r"][k] for k in ALL_72_MONTHS], dtype=np.float64)
    res = {}
    for bn, bd in baselines.items():
        bm = bd["metrics"]
        d_b = bm["daily_r"]
        m_b = np.array([bm["monthly_r"][k] for k in ALL_72_MONTHS], dtype=np.float64)
        dc = float(np.corrcoef(d_x, d_b)[0, 1]) if (np.std(d_x) > 1e-12 and np.std(d_b) > 1e-12) else 0.0
        mc = float(np.corrcoef(m_x, m_b)[0, 1]) if (np.std(m_x) > 1e-12 and np.std(m_b) > 1e-12) else 0.0
        res[bn] = (dc, mc)
    return res
