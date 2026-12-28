"""Phase 6 Task 1A: Full Tick-Exact Audit & ATR Upgrade of Gold Beaver 5.58 Core Channel Engine.

Covers ALL 12 Core modes (0 V2 Legacy, 1 HiWR v2, 4 V3 Triple v2, 5 HiWR v3, 11 V3 A-Dual,
13 GOLD ALL, 14 F-Dual, 15 Combo Safe, 19 Long-3000+2000, 21 F90 Twin, 24 Combo Beast,
27 Combo Safe Plus), individual channel decomposition, BE_ARM & F90 ablations,
ATR-normalized modernization (Core-ATR), Stress 1.5x/2.0x, and cross-asset (USTEC, BTCUSD, XAGUSD).

Zero lookahead: strictly closed M15/H4/D1 bars (shift >= 1) prior to each H4 / even-H1 scan.
"""
import os
import sys
import time
import pickle
import numpy as np
from numba import njit, prange

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p6lib import (
    COST, TICK_SIZE, YEAR_BOUNDS, P6_RES, P6_DATA, DAY, HOUR, M5,
    load_tf_bars, load_year_ticks_contig, d1_atr_causal, stress_c,
    p6_metrics, fmt_p6, _dst_table, drop_top5,
)


def rolling_max_min(arr, w):
    """Fast causal rolling max/min over last w closed elements (index i covers i-w+1..i)."""
    from collections import deque
    n = len(arr)
    rmax = np.full(n, np.nan, dtype=np.float64)
    rmin = np.full(n, np.nan, dtype=np.float64)
    dq_max = deque()
    dq_min = deque()
    for i in range(n):
        v = arr[i]
        while dq_max and arr[dq_max[-1]] <= v:
            dq_max.pop()
        dq_max.append(i)
        if dq_max[0] <= i - w:
            dq_max.popleft()
        while dq_min and arr[dq_min[-1]] >= v:
            dq_min.pop()
        dq_min.append(i)
        if dq_min[0] <= i - w:
            dq_min.popleft()
        if i >= w - 1:
            rmax[i] = arr[dq_max[0]]
            rmin[i] = arr[dq_min[0]]
    return rmax, rmin


@njit(cache=True)
def _atr_spike_pct_series(h, l, c, win_after):
    """Exact causal ComputeATRSpikeRatioPct(tf, barsAfter=win_after) on closed bar index i."""
    n = len(c)
    tr = np.zeros(n, dtype=np.float64)
    for i in range(1, n):
        a = h[i] - l[i]
        b = abs(h[i] - c[i - 1])
        d = abs(l[i] - c[i - 1])
        tr[i] = max(a, max(b, d))
    atr14 = np.zeros(n, dtype=np.float64)
    s = 0.0
    for i in range(1, n):
        s += tr[i]
        if i > 14:
            s -= tr[i - 14]
        if i >= 14:
            atr14[i] = s / 14.0
    out = np.zeros(n, dtype=np.float64)
    for i in range(14 + win_after, n):
        base = atr14[i]
        cnt = 0
        for k in range(1, win_after + 1):
            if base > atr14[i - k]:
                cnt += 1
        out[i] = (cnt / float(win_after)) * 100.0
    return out


def compute_f90_signals(m15, h4, scan_ts):
    """Causal F90SignalM15 and F90SignalH4 mapped onto scan_ts (strictly closed bars)."""
    m15_t = m15["ts"].astype(np.int64)
    m15_c = m15["c"].astype(np.float64)
    m15_h = m15["h"].astype(np.float64)
    m15_l = m15["l"].astype(np.float64)
    nm = len(m15_t)
    cs = np.concatenate(([0.0], np.cumsum(m15_c)))
    sma50 = np.full(nm, np.nan)
    sma200 = np.full(nm, np.nan)
    for i in range(49, nm):
        sma50[i] = (cs[i + 1] - cs[i + 1 - 50]) / 50.0
    for i in range(199, nm):
        sma200[i] = (cs[i + 1] - cs[i + 1 - 200]) / 200.0
    m15_atr_pct = _atr_spike_pct_series(m15_h, m15_l, m15_c, 500)

    h4_t = h4["ts"].astype(np.int64)
    h4_c = h4["c"].astype(np.float64)
    h4_h = h4["h"].astype(np.float64)
    h4_l = h4["l"].astype(np.float64)
    nh = len(h4_t)
    csh = np.concatenate(([0.0], np.cumsum(h4_c)))
    h4_sma50 = np.full(nh, np.nan)
    for i in range(49, nh):
        h4_sma50[i] = (csh[i + 1] - csh[i + 1 - 50]) / 50.0
    h4_atr_pct = _atr_spike_pct_series(h4_h, h4_l, h4_c, 250)

    # Map strictly closed M15 (close = ts + 15m <= scan_ts) and H4 (close = ts + 4h <= scan_ts)
    jm = np.searchsorted(m15_t + 15 * 60000, scan_ts, side="right") - 1
    jh = np.searchsorted(h4_t + 4 * HOUR, scan_ts, side="right") - 1
    ns = len(scan_ts)
    f90_m15 = np.zeros(ns, dtype=np.int8)
    f90_h4 = np.zeros(ns, dtype=np.int8)
    for k in range(ns):
        im = jm[k]
        ih = jh[k]
        if im < 230 or ih < 60:
            continue
        c1 = m15_c[im]
        s50 = sma50[im]
        s200 = sma200[im]
        if not (np.isfinite(s50) and np.isfinite(s200) and s200 > 0):
            continue
        dist200 = (c1 - s200) / s200 * 100.0
        bull_ok = (s50 <= s200) and (dist200 <= -0.5) and (m15_atr_pct[im] <= 65.0)
        h4c1 = h4_c[ih]
        h4c51 = h4_c[ih - 50]
        h4mom = ((h4c1 - h4c51) / h4c51 * 100.0) if h4c51 > 0 else 0.0
        h4s = h4_sma50[ih]
        h4dist = ((h4c1 - h4s) / h4s * 100.0) if (np.isfinite(h4s) and h4s > 0) else 0.0
        bear_ok = (h4_atr_pct[ih] <= 50.0) and (h4mom > 0.5) and (h4dist >= 0.4)
        if bull_ok or bear_ok:
            f90_m15[k] = 1

        c11 = m15_c[im - 10]
        c51 = m15_c[im - 50]
        mom10 = ((c1 - c11) / c11 * 100.0) if c11 > 0 else 0.0
        mom50 = ((c1 - c51) / c51 * 100.0) if c51 > 0 else 0.0
        s200_prev = sma200[im - 20]
        slope200 = ((s200 - s200_prev) / s200 * 100.0) if (np.isfinite(s200_prev) and s200 > 0) else 0.0
        atr_sp = m15_atr_pct[im]
        ca = (mom10 > 0.55) and (0.058 <= slope200 <= 0.158) and (dist200 >= 1.0)
        cb = (mom10 > 0.456) and (0.058 <= slope200 <= 0.2) and (atr_sp >= 92.0)
        cc = (mom10 > 0.456) and (0.058 <= slope200 <= 0.2) and (mom50 > 1.0)
        if ca or cb or cc:
            f90_h4[k] = 1
    return f90_m15, f90_h4


@njit(cache=True)
def _sim_core_channel_year(
    ts, bid, ask,
    scan_ts, buy_lvl, sell_lvl, allow_mask, atr_d1,
    mode_atr,       # 0 = % price (faithful), 1 = ATR_D1 normalized
    sl_val, tp_val, min_dist_val, step_val,
    exp_ms, max_pend, buy_only,
    be_arm_val, be_lock_val, trail_dist_val,
    use_m15_fav, m15_ts, m15_o,
    slip_e, slip_x, comm, swap, extra_spread, dst, triple, spread_cap,
    year_lo, year_hi, max_tr,
):
    """Simulate a single Core Channel (up to 2 pending / 2 open positions per side) tick-exact."""
    out = np.zeros((max_tr, 10), dtype=np.float64)
    nt = 0
    # Up to 2 pending orders per side, 2 open positions per side
    pb_px = np.zeros(2); pb_sl = np.zeros(2); pb_tp = np.zeros(2); pb_exp = np.zeros(2, dtype=np.int64); pb_atr = np.zeros(2)
    ps_px = np.zeros(2); ps_sl = np.zeros(2); ps_tp = np.zeros(2); ps_exp = np.zeros(2, dtype=np.int64); ps_atr = np.zeros(2)
    pb_act = np.zeros(2, dtype=np.int8); ps_act = np.zeros(2, dtype=np.int8)

    # Open positions (up to 4 total)
    pos_act = np.zeros(4, dtype=np.int8)
    pos_sd = np.zeros(4, dtype=np.int8)
    pos_entry = np.zeros(4); pos_sl = np.zeros(4); pos_tp = np.zeros(4); pos_risk = np.zeros(4)
    pos_ets = np.zeros(4, dtype=np.int64); pos_nights = np.zeros(4, dtype=np.int64); pos_swday = np.zeros(4, dtype=np.int64)
    pos_atr = np.zeros(4); pos_be_done = np.zeros(4, dtype=np.int8)
    pos_m15_chk = np.zeros(4, dtype=np.int64); pos_m15_open = np.zeros(4); pos_m15_done = np.zeros(4, dtype=np.int8)

    n = len(ts); ns = len(scan_ts); si = 0
    nm15 = len(m15_ts)
    prev_b = float(bid[0]) if n > 0 else 0.0
    for i in range(n):
        t = ts[i]; b = float(bid[i]); a = float(ask[i])
        # Process scans
        while si < ns and scan_ts[si] <= t:
            st = scan_ts[si]
            # Expire pendings
            for k in range(2):
                if pb_act[k] == 1 and st >= pb_exp[k]: pb_act[k] = 0
                if ps_act[k] == 1 and st >= ps_exp[k]: ps_act[k] = 0
            if allow_mask[si] == 1 and (spread_cap <= 0.0 or (a - b) <= spread_cap):
                bl = buy_lvl[si]; slv = sell_lvl[si]; at = atr_d1[si]
                if bl > 0.0 and slv > 0.0 and (mode_atr == 0 or at > 0.0):
                    # Count active pendings & open positions per side
                    cb_p = int(pb_act[0] + pb_act[1])
                    cs_p = int(ps_act[0] + ps_act[1])
                    cb_o = 0; cs_o = 0
                    for p in range(4):
                        if pos_act[p] == 1:
                            if pos_sd[p] > 0: cb_o += 1
                            else: cs_o += 1
                    allow_b = (cb_p + 2 * cb_o < max_pend) if max_pend > 0 else (cb_p == 0)
                    allow_s = (buy_only == 0) and ((cs_p + 2 * cs_o < max_pend) if max_pend > 0 else (cs_p == 0))
                    if allow_b and cb_p < 2:
                        thr = (a + a * min_dist_val / 100.0) if mode_atr == 0 else (a + min_dist_val * at)
                        if bl >= thr:
                            epx = (bl + bl * step_val * cb_p / 100.0) if mode_atr == 0 else (bl + step_val * cb_p * at)
                            if epx > a:
                                sld = ((a - b) + epx * sl_val / 100.0) if mode_atr == 0 else (sl_val * at)
                                tpd = (epx * tp_val / 100.0) if mode_atr == 0 else (tp_val * at)
                                slot = 0 if pb_act[0] == 0 else 1
                                pb_act[slot] = 1; pb_px[slot] = epx; pb_sl[slot] = epx - sld
                                pb_tp[slot] = epx + tpd; pb_exp[slot] = st + exp_ms; pb_atr[slot] = at
                    if allow_s and cs_p < 2:
                        thr = (b - b * min_dist_val / 100.0) if mode_atr == 0 else (b - min_dist_val * at)
                        if slv <= thr:
                            epx = (slv - slv * step_val * cs_p / 100.0) if mode_atr == 0 else (slv - step_val * cs_p * at)
                            if epx < b:
                                sld = ((a - b) + epx * sl_val / 100.0) if mode_atr == 0 else (sl_val * at)
                                tpd = (epx * tp_val / 100.0) if mode_atr == 0 else (tp_val * at)
                                slot = 0 if ps_act[0] == 0 else 1
                                ps_act[slot] = 1; ps_px[slot] = epx; ps_sl[slot] = epx + sld
                                ps_tp[slot] = epx - tpd; ps_exp[slot] = st + exp_ms; ps_atr[slot] = at
            si += 1

        # Check pending fills
        for k in range(2):
            if pb_act[k] == 1:
                if t >= pb_exp[k]:
                    pb_act[k] = 0
                elif a >= pb_px[k]:
                    fp = -1
                    for p in range(4):
                        if pos_act[p] == 0: fp = p; break
                    if fp >= 0:
                        px = (pb_px[k] if pb_px[k] > a else a) + slip_e
                        rk = px - pb_sl[k]
                        if rk > 0.0:
                            pos_act[fp] = 1; pos_sd[fp] = 1; pos_entry[fp] = px
                            pos_sl[fp] = pb_sl[k]; pos_tp[fp] = pb_tp[k]; pos_risk[fp] = rk
                            pos_ets[fp] = t; pos_nights[fp] = 0; pos_swday[fp] = t // 86400000
                            pos_atr[fp] = pb_atr[k]; pos_be_done[fp] = 0
                            pos_m15_chk[fp] = (t // 900000 + 1) * 900000
                            pos_m15_done[fp] = 0 if use_m15_fav == 1 else 1
                            if use_m15_fav == 1 and nm15 > 0:
                                jm = np.searchsorted(m15_ts, t, side="right") - 1
                                pos_m15_open[fp] = m15_o[jm] if jm >= 0 else b
                    pb_act[k] = 0
            if ps_act[k] == 1:
                if t >= ps_exp[k]:
                    ps_act[k] = 0
                elif b <= ps_px[k]:
                    fp = -1
                    for p in range(4):
                        if pos_act[p] == 0: fp = p; break
                    if fp >= 0:
                        px = (ps_px[k] if ps_px[k] < b else b) - slip_e
                        rk = ps_sl[k] - px
                        if rk > 0.0:
                            pos_act[fp] = 1; pos_sd[fp] = -1; pos_entry[fp] = px
                            pos_sl[fp] = ps_sl[k]; pos_tp[fp] = ps_tp[k]; pos_risk[fp] = rk
                            pos_ets[fp] = t; pos_nights[fp] = 0; pos_swday[fp] = t // 86400000
                            pos_atr[fp] = ps_atr[k]; pos_be_done[fp] = 0
                            pos_m15_chk[fp] = (t // 900000 + 1) * 900000
                            pos_m15_done[fp] = 0 if use_m15_fav == 1 else 1
                            if use_m15_fav == 1 and nm15 > 0:
                                jm = np.searchsorted(m15_ts, t, side="right") - 1
                                pos_m15_open[fp] = m15_o[jm] if jm >= 0 else b
                    ps_act[k] = 0

        # Manage open positions
        for p in range(4):
            if pos_act[p] == 0:
                continue
            sd = pos_sd[p]
            # Swap rollover
            hsw = 21 if dst[pos_swday[p]] > 0 else 22
            lastb = pos_swday[p] * 86400000 + hsw * 3600000
            while t >= lastb:
                if triple > 0.5 and ((pos_swday[p] + 3) % 7) == 2: pos_nights[p] += 3
                else: pos_nights[p] += 1
                pos_swday[p] += 1
                hsw = 21 if dst[pos_swday[p]] > 0 else 22
                lastb = pos_swday[p] * 86400000 + hsw * 3600000

            exit_px = 0.0; reason = -1
            if sd > 0:
                if b <= pos_sl[p]: exit_px = pos_sl[p] - slip_x; reason = 0
                elif b >= pos_tp[p]: exit_px = pos_tp[p]; reason = 1
            else:
                if a >= pos_sl[p]: exit_px = pos_sl[p] + slip_x; reason = 0
                elif a <= pos_tp[p]: exit_px = pos_tp[p]; reason = 1

            # Optional M15 favourability cut
            if reason < 0 and pos_m15_done[p] == 0 and t >= pos_m15_chk[p]:
                pos_m15_done[p] = 1
                if (prev_b - pos_m15_open[p]) * sd < 0.0:
                    exit_px = (b - slip_x) if sd > 0 else (a + slip_x)
                    reason = 2

            # BE_ARM & optional trailing
            if reason < 0:
                ep = pos_entry[p]; at = pos_atr[p]
                prof = (b - ep) if sd > 0 else (ep - a)
                if be_arm_val > 0.0 and pos_be_done[p] == 0:
                    arm_d = (ep * be_arm_val / 100.0) if mode_atr == 0 else (be_arm_val * at)
                    if prof >= arm_d:
                        lck_d = (ep * be_lock_val / 100.0) if mode_atr == 0 else (be_lock_val * at)
                        cand = ep + sd * lck_d
                        if (sd > 0 and cand > pos_sl[p] and cand < b) or (sd < 0 and cand < pos_sl[p] and cand > a):
                            pos_sl[p] = cand
                            pos_be_done[p] = 1
                if trail_dist_val > 0.0:
                    tr_d = (ep * trail_dist_val / 100.0) if mode_atr == 0 else (trail_dist_val * at)
                    if prof >= tr_d:
                        cand = (b - tr_d) if sd > 0 else (a + tr_d)
                        if (sd > 0 and cand > pos_sl[p] + 1e-6) or (sd < 0 and cand < pos_sl[p] - 1e-6):
                            pos_sl[p] = cand

            if reason >= 0:
                if pos_ets[p] >= year_lo and pos_ets[p] < year_hi and nt < max_tr:
                    gross = (exit_px - pos_entry[p]) * sd
                    net = gross - comm - swap * pos_nights[p] - extra_spread
                    out[nt, 0] = pos_ets[p]; out[nt, 1] = t; out[nt, 2] = sd
                    out[nt, 3] = pos_entry[p]; out[nt, 4] = exit_px; out[nt, 5] = reason
                    out[nt, 6] = net / pos_risk[p]; out[nt, 7] = pos_nights[p]
                    out[nt, 8] = pos_risk[p]; out[nt, 9] = pos_atr[p]
                    nt += 1
                pos_act[p] = 0
        prev_b = b
    return out[:nt]


def prep_symbol_core(symbol):
    m5 = load_tf_bars(symbol, "M5")
    m15 = load_tf_bars(symbol, "M15")
    h1 = load_tf_bars(symbol, "H1")
    h4 = load_tf_bars(symbol, "H4")
    atr_ctx = d1_atr_causal(m5)

    # H4 scan timestamps (skip day_of_year < 4 not needed for general, keep strictly causal)
    h4_ts = h4["ts"].astype(np.int64)
    # Even-H1 scan timestamps
    h1_ts = h1["ts"].astype(np.int64)
    even_h1_mask = ((h1_ts // HOUR) % 2) == 0
    even_h1_ts = h1_ts[even_h1_mask]

    # Map ATR_D1 onto H4 and even-H1 scan timestamps
    m5_ts = m5["ts"].astype(np.int64)
    j4 = np.clip(np.searchsorted(m5_ts, h4_ts, side="right") - 1, 0, len(m5_ts) - 1)
    j1 = np.clip(np.searchsorted(m5_ts, even_h1_ts, side="right") - 1, 0, len(m5_ts) - 1)
    atr_h4 = atr_ctx["atr"][j4]
    atr_eh1 = atr_ctx["atr"][j1]

    f90_m15, f90_h4 = compute_f90_signals(m15, h4, h4_ts)

    # Precompute rolling M15 high/low for all required lookbacks
    m15_close_ts = m15["ts"].astype(np.int64) + 15 * 60000
    jm4 = np.searchsorted(m15_close_ts, h4_ts, side="right") - 1
    jm1 = np.searchsorted(m15_close_ts, even_h1_ts, side="right") - 1
    h_arr = m15["h"].astype(np.float64)
    l_arr = m15["l"].astype(np.float64)
    lookbacks = {}
    for lb in (150, 300, 500, 750, 1000, 1100, 1500, 1600, 2000, 3000):
        rmax, rmin = rolling_max_min(h_arr, lb)
        # Note: rmax uses h_arr, rmin should use l_arr!
        _, rmin = rolling_max_min(l_arr, lb)
        b4 = np.where(jm4 >= lb, rmax[np.maximum(jm4, 0)], -1.0)
        s4 = np.where(jm4 >= lb, rmin[np.maximum(jm4, 0)], -1.0)
        b1 = np.where(jm1 >= lb, rmax[np.maximum(jm1, 0)], -1.0)
        s1 = np.where(jm1 >= lb, rmin[np.maximum(jm1, 0)], -1.0)
        lookbacks[lb] = (b4, s4, b1, s1)

    return dict(
        symbol=symbol, h4_ts=h4_ts, eh1_ts=even_h1_ts,
        atr_h4=atr_h4, atr_eh1=atr_eh1,
        f90_m15=f90_m15, f90_h4=f90_h4,
        lookbacks=lookbacks,
        m15_ts=m15["ts"].astype(np.int64), m15_o=m15["o"].astype(np.float64),
    )


def run_channels(ctx, channel_specs, cost_mult=1.0, tick_cache=None):
    """Run a list of channel specs against yearly ticks, returning list of trade lists."""
    sym = ctx["symbol"]
    c = stress_c(sym, cost_mult) if cost_mult != 1.0 else dict(COST[sym])
    dst = _dst_table()
    spread_cap = 3.0 if sym == "XAUUSD" else 0.0  # 300 pts on 2-digit = $3.0 (non-restrictive on Exness)
    out_trades = [[] for _ in channel_specs]
    for yr in range(2021, 2027):
        if tick_cache is not None and (sym, yr) in tick_cache:
            ts, bid, ask = tick_cache[(sym, yr)]
        else:
            tk = load_year_ticks_contig(sym, yr)
            if tk is None:
                continue
            ts, bid, ask = tk
            if tick_cache is not None:
                tick_cache[(sym, yr)] = (ts, bid, ask)
        ylo, yhi = YEAR_BOUNDS[yr]
        for ci, sp in enumerate(channel_specs):
            is_eh1 = sp.get("even_h1", False)
            st = ctx["eh1_ts"] if is_eh1 else ctx["h4_ts"]
            at = ctx["atr_eh1"] if is_eh1 else ctx["atr_h4"]
            b_arr, s_arr = (ctx["lookbacks"][sp["lb"]][2], ctx["lookbacks"][sp["lb"]][3]) if is_eh1 else (ctx["lookbacks"][sp["lb"]][0], ctx["lookbacks"][sp["lb"]][1])
            f90 = sp.get("f90", 0)
            if f90 == 1:
                allow = ctx["f90_m15"]
            elif f90 == 2:
                allow = ctx["f90_h4"]
            else:
                allow = np.ones(len(st), dtype=np.int8)
            exp_ms = int(sp["exp_m"] * 60000)
            keep = (st >= ylo - exp_ms - 4 * HOUR) & (st <= ts[-1])
            arr = _sim_core_channel_year(
                ts, bid, ask,
                st[keep], b_arr[keep], s_arr[keep], allow[keep], at[keep],
                int(sp.get("mode_atr", 0)),
                float(sp["sl"]), float(sp["tp"]), float(sp["min_d"]), float(sp.get("step", 0.005)),
                exp_ms, int(sp.get("max_p", 1)), int(sp.get("buy_only", 0)),
                float(sp.get("be_arm", 0.1125)), float(sp.get("be_lock", 0.0225)), float(sp.get("trail", 0.0)),
                int(sp.get("m15_fav", 0)), ctx["m15_ts"], ctx["m15_o"],
                c["slip_entry"], c["slip_exit"], c["comm_round_turn"], c["swap_night"],
                c.get("extra_spread", 0.0), dst, float(c.get("triple_swap", 1)),
                float(sp.get("spread_cap", spread_cap)),
                float(ylo), float(yhi), 8000,
            )
            for k in range(len(arr)):
                r = arr[k]
                out_trades[ci].append(dict(
                    entry_ts=int(r[0]), exit_ts=int(r[1]), side=int(r[2]),
                    entry=float(r[3]), exit=float(r[4]), reason=int(r[5]),
                    R=float(r[6]), nights=float(r[7]), risk=float(r[8]), atr=float(r[9]),
                    symbol=sym, component=sp["name"],
                ))
    return out_trades


def main():
    t0 = time.time()
    out = []
    saved = {}
    tick_cache = {}
    ctx = prep_symbol_core("XAUUSD")
    print(f"[Core prep XAUUSD {time.time()-t0:.1f}s]", flush=True)

    # 1. All unique individual Core channels (faithful % price + Auto smooth BE_ARM = 0.1125% -> +0.0225%)
    base_channels = [
        dict(name="Ch_V2_A_1500_050_200", lb=1500, sl=0.50, tp=2.0, min_d=0.3, step=0.005, exp_m=5000, max_p=0, be_arm=0.1125, be_lock=0.0225),
        dict(name="Ch_V2_B_750_010_200",  lb=750,  sl=0.10, tp=2.0, min_d=0.2, step=-0.006, exp_m=5000, max_p=0, be_arm=0.1125, be_lock=0.0225),
        dict(name="Ch_HiWR_A_1500_050_150", lb=1500, sl=0.50, tp=1.5, min_d=0.3, step=0.005, exp_m=5000, max_p=1, be_arm=0.1125, be_lock=0.0225),
        dict(name="Ch_HiWR_B_500_050_040",  lb=500,  sl=0.50, tp=0.4, min_d=0.2, step=-0.006, exp_m=5000, max_p=1, be_arm=0.1125, be_lock=0.0225),
        dict(name="Ch_HiWRv3_1500_050_040", lb=1500, sl=0.50, tp=0.4, min_d=0.3, step=0.005, exp_m=10000, max_p=2, be_arm=0.1125, be_lock=0.0225),
        dict(name="Ch_V3_A_1500_085_400",   lb=1500, sl=0.85, tp=4.0, min_d=0.3, step=0.005, exp_m=15000, max_p=1, be_arm=0.1125, be_lock=0.0225),
        dict(name="Ch_V3_B_750_030_200",    lb=750,  sl=0.30, tp=2.0, min_d=0.2, step=-0.006, exp_m=5000, max_p=1, be_arm=0.1125, be_lock=0.0225),
        dict(name="Ch_V3_C_150_025_100",    lb=150,  sl=0.25, tp=1.0, min_d=0.2, step=0.005, exp_m=750, max_p=1, be_arm=0.1125, be_lock=0.0225),
        dict(name="Ch_ADual_H1_300_085_200",lb=300,  sl=0.85, tp=2.0, min_d=0.3, step=0.005, exp_m=10000, max_p=1, even_h1=True, be_arm=0.1125, be_lock=0.0225),
        dict(name="Ch_GAll_12_1500_085_500",lb=1500, sl=0.85, tp=5.0, min_d=0.3, step=0.005, exp_m=5000, max_p=1, be_arm=0.1125, be_lock=0.0225),
        dict(name="Ch_F90_M15_1500",        lb=1500, sl=0.90, tp=0.5, min_d=0.3, step=0.005, exp_m=10000, max_p=2, f90=1, be_arm=0.1125, be_lock=0.0225),
        dict(name="Ch_F90_M15_500",         lb=500,  sl=0.90, tp=0.5, min_d=0.3, step=0.005, exp_m=10000, max_p=2, f90=1, be_arm=0.1125, be_lock=0.0225),
        dict(name="Ch_F90_H4_1500",         lb=1500, sl=0.90, tp=0.5, min_d=0.3, step=0.005, exp_m=10000, max_p=2, f90=2, be_arm=0.1125, be_lock=0.0225),
        dict(name="Ch_F90_NOGATE_1500",     lb=1500, sl=0.90, tp=0.5, min_d=0.3, step=0.005, exp_m=10000, max_p=2, f90=0, be_arm=0.1125, be_lock=0.0225),
        dict(name="Ch_M19_L3000_060_600",   lb=3000, sl=0.60, tp=6.0, min_d=1.0, step=0.005, exp_m=10000, max_p=1, buy_only=1, be_arm=0.1125, be_lock=0.0225),
        dict(name="Ch_M19_D2000_120_400",   lb=2000, sl=1.20, tp=4.0, min_d=0.5, step=0.005, exp_m=10000, max_p=1, be_arm=0.1125, be_lock=0.0225),
        # Ablations: BE_ARM OFF and Wider BE_ARM (0.20% -> 0.04%) on HiWR v2 & HiWR v3
        dict(name="ABL_HiWR_A_NOBE",        lb=1500, sl=0.50, tp=1.5, min_d=0.3, step=0.005, exp_m=5000, max_p=1, be_arm=0.0, be_lock=0.0),
        dict(name="ABL_HiWR_B_NOBE",        lb=500,  sl=0.50, tp=0.4, min_d=0.2, step=-0.006, exp_m=5000, max_p=1, be_arm=0.0, be_lock=0.0),
        dict(name="ABL_HiWRv3_NOBE",        lb=1500, sl=0.50, tp=0.4, min_d=0.3, step=0.005, exp_m=10000, max_p=2, be_arm=0.0, be_lock=0.0),
        dict(name="ABL_HiWR_B_WIDEBE",      lb=500,  sl=0.50, tp=0.4, min_d=0.2, step=-0.006, exp_m=5000, max_p=1, be_arm=0.20, be_lock=0.04),
        dict(name="ABL_ComboSafe_1100",     lb=1100, sl=0.50, tp=0.4, min_d=0.3, step=0.005, exp_m=10000, max_p=2, be_arm=0.1125, be_lock=0.0225),
        dict(name="ABL_ComboSafe_1600",     lb=1600, sl=0.85, tp=4.0, min_d=0.3, step=0.005, exp_m=15000, max_p=1, be_arm=0.1125, be_lock=0.0225),
    ]

    ch_tr = run_channels(ctx, base_channels, cost_mult=1.0, tick_cache=tick_cache)
    ch_map = {sp["name"]: tr for sp, tr in zip(base_channels, ch_tr)}
    out.append("=== 1. INDIVIDUAL CORE CHANNELS & ABLATIONS (XAUUSD 2021-2026, BASE) ===")
    for sp, tr in zip(base_channels, ch_tr):
        line = fmt_p6(sp["name"], tr, "XAUUSD")
        out.append(line)
        print(line, flush=True)

    # Assemble all 12 Gold Beaver Core Modes
    modes = {
        "Mode0_V2_Legacy":    ch_map["Ch_V2_A_1500_050_200"] + ch_map["Ch_V2_B_750_010_200"],
        "Mode1_HiWR_v2":      ch_map["Ch_HiWR_A_1500_050_150"] + ch_map["Ch_HiWR_B_500_050_040"],
        "Mode1_HiWR_v2_NOBE": ch_map["ABL_HiWR_A_NOBE"] + ch_map["ABL_HiWR_B_NOBE"],
        "Mode4_V3_Triple_v2": ch_map["Ch_V3_A_1500_085_400"] + ch_map["Ch_V3_B_750_030_200"] + ch_map["Ch_V3_C_150_025_100"],
        "Mode5_HiWR_v3":      ch_map["Ch_HiWRv3_1500_050_040"],
        "Mode11_V3_ADual":    ch_map["Ch_V3_A_1500_085_400"] + ch_map["Ch_ADual_H1_300_085_200"],
        "Mode13_GOLD_ALL":    (ch_map["Ch_V2_B_750_010_200"] + ch_map["Ch_HiWR_A_1500_050_150"] +
                               ch_map["Ch_HiWR_B_500_050_040"] + ch_map["Ch_V3_A_1500_085_400"] +
                               ch_map["Ch_GAll_12_1500_085_500"] + ch_map["Ch_HiWRv3_1500_050_040"] +
                               ch_map["Ch_F90_M15_1500"]),
        "Mode14_F_Dual":      ch_map["Ch_F90_M15_1500"] + ch_map["Ch_F90_H4_1500"],
        "Mode15_Combo_Safe":  (ch_map["ABL_ComboSafe_1100"] + ch_map["ABL_ComboSafe_1600"] +
                               ch_map["Ch_F90_M15_1500"] + ch_map["Ch_F90_H4_1500"]),
        "Mode19_Long3000_2000": ch_map["Ch_M19_L3000_060_600"] + ch_map["Ch_M19_D2000_120_400"],
        "Mode21_F90_Twin":    ch_map["Ch_F90_M15_1500"] + ch_map["Ch_F90_M15_500"],
        "Mode24_Combo_Beast": (ch_map["Ch_V3_A_1500_085_400"] + ch_map["Ch_V3_B_750_030_200"] +
                               ch_map["Ch_V3_C_150_025_100"] + ch_map["Ch_F90_M15_1500"] + ch_map["Ch_F90_M15_500"]),
        "Mode27_ComboSafePlus": (ch_map["Ch_HiWRv3_1500_050_040"] + ch_map["Ch_V3_A_1500_085_400"] +
                                 ch_map["Ch_F90_M15_1500"] + ch_map["Ch_F90_H4_1500"]),
    }

    out.append("\n=== 2. ALL 12 GOLD BEAVER CORE MODES (FAITHFUL, XAUUSD 2021-2026, BASE) ===")
    for mname, tr in modes.items():
        line = fmt_p6(mname, tr, "XAUUSD")
        _, n5, pf5 = drop_top5(tr)
        line += f" drop5%={n5:+.1f}/{pf5:.2f}"
        out.append(line)
        print(line, flush=True)
        saved[mname] = tr

    # Stress 1.5x and 2.0x on key faithful modes
    out.append("\n=== 3. STRESS 1.5x & 2.0x ON FAITHFUL CORE CHANNELS ===")
    for mult in (1.5, 2.0):
        st_tr = run_channels(ctx, base_channels, cost_mult=mult, tick_cache=tick_cache)
        sm = {sp["name"]: tr for sp, tr in zip(base_channels, st_tr)}
        for mname, chs in [
            ("Mode1_HiWR_v2", ["Ch_HiWR_A_1500_050_150", "Ch_HiWR_B_500_050_040"]),
            ("Mode4_V3_Triple_v2", ["Ch_V3_A_1500_085_400", "Ch_V3_B_750_030_200", "Ch_V3_C_150_025_100"]),
            ("Mode5_HiWR_v3", ["Ch_HiWRv3_1500_050_040"]),
            ("Mode11_V3_ADual", ["Ch_V3_A_1500_085_400", "Ch_ADual_H1_300_085_200"]),
            ("Mode13_GOLD_ALL", ["Ch_V2_B_750_010_200", "Ch_HiWR_A_1500_050_150", "Ch_HiWR_B_500_050_040",
                                 "Ch_V3_A_1500_085_400", "Ch_GAll_12_1500_085_500", "Ch_HiWRv3_1500_050_040", "Ch_F90_M15_1500"]),
            ("Mode14_F_Dual", ["Ch_F90_M15_1500", "Ch_F90_H4_1500"]),
            ("Mode15_Combo_Safe", ["ABL_ComboSafe_1100", "ABL_ComboSafe_1600", "Ch_F90_M15_1500", "Ch_F90_H4_1500"]),
        ]:
            tr = []
            for cn in chs: tr.extend(sm[cn])
            line = fmt_p6(f"{mname}_S{mult:.1f}x", tr, "XAUUSD")
            out.append(line)
            print(line, flush=True)
            saved[f"{mname}_S{mult:.1f}x"] = tr

    # 4. ATR-Normalized Core Modernization (Core-ATR) — clean plateau grid
    atr_specs = []
    for lb in (150, 300, 500, 1000, 1500):
        for sl, tp, be_a, be_l, trl, m15f in [
            (0.35, 0.25, 0.10, 0.025, 0.0, 0),
            (0.45, 0.35, 0.12, 0.030, 0.0, 0),
            (0.45, 0.35, 0.12, 0.030, 0.08, 0),
            (0.45, 0.35, 0.12, 0.030, 0.08, 1),
            (0.35, 0.25, 0.10, 0.025, 0.07, 1),
            (0.50, 0.80, 0.15, 0.030, 0.0, 0),
            (0.40, 0.30, 0.0,  0.0,   0.08, 0),
        ]:
            nm = f"CoreATR_lb{lb}_sl{sl:.2f}_tp{tp:.2f}_b{be_a:.2f}_t{trl:.2f}_f{m15f}"
            atr_specs.append(dict(
                name=nm, lb=lb, mode_atr=1, sl=sl, tp=tp, min_d=0.12, step=0.01,
                exp_m=5000, max_p=1, be_arm=be_a, be_lock=be_l, trail=trl, m15_fav=m15f,
            ))

    atr_tr = run_channels(ctx, atr_specs, cost_mult=1.0, tick_cache=tick_cache)
    out.append(f"\n=== 4. CORE-ATR MODERNIZATION ({len(atr_specs)} CONFIGS, XAUUSD BASE) ===")
    scored = []
    for sp, tr in zip(atr_specs, atr_tr):
        m = p6_metrics(tr, "XAUUSD")
        scored.append((m["calmar"] if m["pos_years"] >= 5 else -1.0, m["net_r"], sp, tr, m))
    scored.sort(key=lambda x: (-x[0], -x[1]))
    pos_cnt = sum(1 for _, net, _, _, _ in scored if net > 0)
    pos6_cnt = sum(1 for _, net, _, _, m in scored if net > 0 and m["pos_years"] == 6)
    out.append(f"Core-ATR plateau: {pos_cnt}/{len(scored)} net>0, {pos6_cnt}/{len(scored)} 6/6 years positive")
    for _, _, sp, tr, m in scored[:15]:
        line = fmt_p6(sp["name"], tr, "XAUUSD")
        out.append(line)
        print(line, flush=True)
        saved[sp["name"]] = tr

    # Stress 1.5x & 2.0x on top 5 Core-ATR
    top5_specs = [x[2] for x in scored[:5]]
    out.append("\n=== 5. TOP 5 CORE-ATR STRESS 1.5x & 2.0x ===")
    for mult in (1.5, 2.0):
        trs = run_channels(ctx, top5_specs, cost_mult=mult, tick_cache=tick_cache)
        for sp, tr in zip(top5_specs, trs):
            line = fmt_p6(f"{sp['name']}_S{mult:.1f}x", tr, "XAUUSD")
            out.append(line)
            print(line, flush=True)
            saved[f"{sp['name']}_S{mult:.1f}x"] = tr

    # 6. Cross-Asset test (USTEC, BTCUSD, XAGUSD) on Mode1 HiWR v2 + top 3 Core-ATR
    out.append("\n=== 6. CROSS-ASSET TEST (USTEC, BTCUSD, XAGUSD) ===")
    cross_specs = [
        dict(name="HiWR_A_1500", lb=1500, sl=0.50, tp=1.5, min_d=0.3, step=0.005, exp_m=5000, max_p=1, be_arm=0.1125, be_lock=0.0225),
        dict(name="HiWR_B_500",  lb=500,  sl=0.50, tp=0.4, min_d=0.2, step=-0.006, exp_m=5000, max_p=1, be_arm=0.1125, be_lock=0.0225),
    ] + top5_specs[:3]
    for sym in ("USTEC", "BTCUSD", "XAGUSD"):
        sctx = prep_symbol_core(sym)
        trs = run_channels(sctx, cross_specs, cost_mult=1.0)
        hiwr = trs[0] + trs[1]
        line = fmt_p6(f"{sym}_Mode1_HiWR_v2", hiwr, sym)
        out.append(line); print(line, flush=True)
        saved[f"{sym}_Mode1_HiWR_v2"] = hiwr
        for sp, tr in zip(cross_specs[2:], trs[2:]):
            line = fmt_p6(f"{sym}_{sp['name']}", tr, sym)
            out.append(line); print(line, flush=True)
            saved[f"{sym}_{sp['name']}"] = tr

    with open(os.path.join(P6_RES, "beaver_core.txt"), "w", encoding="utf-8") as f:
        f.write("\n".join(out) + "\n")
    with open(os.path.join(P6_DATA, "beaver_core.pkl"), "wb") as f:
        pickle.dump(saved, f)
    print(f"[DONE beaver_core in {time.time()-t0:.1f}s]", flush=True)


if __name__ == "__main__":
    main()
