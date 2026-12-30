"""Phase 9 — Axis 7 Gap Checks, Ablation/Placebo, S5 Lookahead/Plateau, Exact Fill-Timestamp MC,
Strict 1-Active-Pending MQL5 Parity, Iron_Stops_v3 Correlation & MQL5-Faithful Ensemble Shootout.

Closes all 5 Planner Review gaps before Stage 2 (Quantum Neon v1.23) architecture lock:
  Gap A: S5_RangeBar15_E3 end-to-end Mechanical Lookahead Audit + 4x4 (16-cell) 2D Plateau
  Gap B: Exact Fill-Timestamp MC 1,000x Direction-Flip for S1, S3, S6 & Ensemble
  Gap C: Component Ablation, Placebo, be_lock_r sensitivity & S6 strict 1-active-pending parity
  Gap D: Populate Iron_Stops_v3 in v122_baselines.pkl & re-check Daily/Monthly |rho|
  Gap E: MQL5-Faithful Ensemble Shootout (SC_Quad_MQL5, SC_Penta_MQL5, SC_Trio_MQL5) & refresh corr_vs_v122.png

Saves -> research/lab/phase9/results/p9_axis7_gap_checks.txt
"""
import os
import sys
import time
import pickle
import datetime as dt
import numpy as np
from numba import njit
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p9lib import (
    P9_RES, P9_CHARTS, P9_DATA, YEARS, YEAR_BOUNDS, DAY, HOUR, M5, M15,
    ALL_72_MONTHS, FULL_LO, FULL_HI,
    load_tf_bars, load_year_ticks_contig, sim_events_p9, _sim_one_p9,
    exit_cfg, EXIT_LAB_PRESETS, convex_metrics, fmt_convex_row,
    block_bootstrap_ci, stitched_wfo_8fold, load_or_build_v122_baselines,
    corr_vs_v122, simulate_multi_portfolio, run_lookahead_audit,
    p8_stress_cost, _dst_table, curve_metrics,
)
from p7lib import ema_mt5, atr_wilder
from p9_axis1_beaver_highrr import build_xau_contexts, build_core_channel_events, build_ghost_h1_events
from p9_axis2_trend_event import build_trend_events
from p9_axis3_kb_highrr import _dual_trend_map, _pack
from p9_axis5_micro_infobars_ml import (
    _build_range_bars_year, load_or_build_infobars, build_infobar_events,
)
from p9_axis7_tournament_charts import build_limit_ema20_events, _trunc_corrupt_bars


# ==============================================================================
# GAP B: EXACT FILL-TIMESTAMP MONTE CARLO 1,000x DIRECTION-FLIP
# ==============================================================================
def mc_fill_timestamp(trades, exit_spec, tick_cache, bar_ctx, n_trials=1000, seed=42):
    """Exact 1,000x Direction-Flip MC at actual fill timestamps (fixes pending-order flip bias)."""
    n = len(trades)
    if n == 0:
        return dict(obs=0.0, mean=0.0, p95=0.0, p99=0.0, p_value=1.0)
    et = np.array([t["entry_ts"] for t in trades], dtype=np.int64)
    sd = np.array([-t["side"] for t in trades], dtype=np.int8)
    sl = np.array([-t["risk"] for t in trades], dtype=np.float64)
    ev_flip = dict(
        entry_ts=et, side=sd, sl=sl,
        tp=np.zeros(n, dtype=np.float64),
        trig=np.zeros(n, dtype=np.float64),
        expire_ts=np.zeros(n, dtype=np.int64),
        ord_kind=np.zeros(n, dtype=np.int8),
        exit_ts=np.zeros(n, dtype=np.int64),
        max_hold_ms=np.full(n, 7 * DAY, dtype=np.int64),
    )
    tr_flip = sim_events_p9(
        ev_flip, "XAUUSD", 1.0, exit_spec,
        max_pos=64, cooldown_ms=0, spread_cap=0.0, delay_ms=0,
        bar_ctx=bar_ctx, m5_flag_ctx=None, tick_cache=tick_cache,
    )
    r0 = np.array([t["R"] for t in trades], dtype=np.float64)
    r1 = np.zeros(n, dtype=np.float64)
    for t in tr_flip:
        r1[t["idx"]] = t["R"]
    obs = float(r0.sum())
    rng = np.random.default_rng(seed)
    sims = np.empty(n_trials, dtype=np.float64)
    for k in range(n_trials):
        fl = rng.random(n) < 0.5
        sims[k] = float(np.where(fl, r1, r0).sum())
    pval = float(np.mean(sims >= obs))
    return dict(obs=obs, mean=float(sims.mean()), p95=float(np.percentile(sims, 95)),
                p99=float(np.percentile(sims, 99)), p_value=pval, r0=r0, r1=r1)


# ==============================================================================
# GAP C: STRICT 1-ACTIVE-PENDING-ORDER LIMIT SIMULATOR (EXACT MQL5 PARITY)
# ==============================================================================
@njit(cache=True)
def _sim_limit_1pend_year(
    sig_ts, sig_side, sig_sl_dist, sig_lim, sig_exp,
    replace_mode, tp_r, max_pos, cooldown_ms,
    ts, bid, ask,
    bar_close_ts, bar_c, bar_h, bar_l, bar_atr,
    slip_e, slip_x, comm_rt, swap_night, extra_spread, limit_buf, triple_swap, dst, delay_ms,
):
    """Strictly causal bar-by-bar / tick-by-tick simulation with AT MOST 1 resting pending limit order.
    replace_mode=0 (keep): ignore new signals while a pending limit is resting & unexpired.
    replace_mode=1 (replace): cancel resting pending limit and replace with new signal.
    """
    ns = len(sig_ts)
    nt = len(ts)
    out = np.zeros((ns, 11), dtype=np.float64)
    out[:, 4] = -1.0
    if ns == 0 or nt == 0:
        return out

    open_exits = np.zeros(64, dtype=np.int64)
    n_open = 0
    last_fill_ts = -1000000000000
    m5_cts = np.zeros(0, dtype=np.int64)
    m5_fl = np.zeros(0, dtype=np.float64)

    # Current active pending limit state
    has_p = False
    p_idx = -1
    p_side = 0
    p_lim = 0.0
    p_sld = 0.0
    p_exp = 0
    p_tick_start = 0

    for k in range(ns):
        st = sig_ts[k]
        # Before processing signal k at timestamp st, advance any resting pending limit up to min(st, p_exp)
        if has_p:
            end_t = st if (st < p_exp) else p_exp
            i_end = np.searchsorted(ts, end_t, side="right")
            filled_i = -1
            for j in range(p_tick_start, i_end):
                if p_side > 0:
                    if float(ask[j]) <= p_lim - limit_buf:
                        filled_i = j
                        break
                else:
                    if float(bid[j]) >= p_lim + limit_buf:
                        filled_i = j
                        break
            if filled_i >= 0:
                fill_t = ts[filled_i]
                # Check cooldown & max_pos at actual fill time
                ok_fill = True
                if cooldown_ms > 0 and (fill_t - last_fill_ts) < cooldown_ms:
                    ok_fill = False
                if ok_fill and max_pos > 0:
                    w = 0
                    for m in range(n_open):
                        if open_exits[m] > fill_t:
                            open_exits[w] = open_exits[m]
                            w += 1
                    n_open = w
                    if n_open >= max_pos:
                        ok_fill = False
                if ok_fill:
                    sl_px = p_lim - p_side * p_sld
                    tp_px = p_lim + p_side * (tp_r * p_sld)
                    ei, epx, xpx, rsn, rsk, tot_r, mfe_r, mae_r, ng, legs = _sim_one_p9(
                        filled_i, p_side, sl_px, tp_px, 0, 7 * DAY,
                        0.0, 0.0, 0.0, 0.0,
                        0.0, 0.0, 0.0, 0.0,
                        0.0, 0.0, 0.0,
                        0.0, 0.0, 0.0,
                        0, 0.0, 0,
                        0.0, 0.0, 0.0, 0.0, 0.0,
                        ts, bid, ask,
                        bar_close_ts, bar_c, bar_h, bar_l, bar_atr,
                        m5_cts, m5_fl,
                        slip_e, slip_x, comm_rt, swap_night, extra_spread, triple_swap, dst,
                        delay_ms, p_lim,
                    )
                    if ei >= 0 and rsn >= 0:
                        out[p_idx, 0] = fill_t
                        out[p_idx, 1] = ts[ei]
                        out[p_idx, 2] = epx
                        out[p_idx, 3] = xpx
                        out[p_idx, 4] = rsn
                        out[p_idx, 5] = rsk
                        out[p_idx, 6] = tot_r
                        out[p_idx, 7] = mfe_r
                        out[p_idx, 8] = mae_r
                        out[p_idx, 9] = ng
                        out[p_idx, 10] = legs
                        last_fill_ts = fill_t
                        if max_pos > 0 and n_open < 64:
                            open_exits[n_open] = ts[ei]
                            n_open += 1
                has_p = False
            elif st >= p_exp:
                has_p = False
            else:
                p_tick_start = i_end

        # Now decide whether to arm signal k at st
        if (not has_p) or (replace_mode == 1):
            # Also check if we are currently allowed to place a new pending (not at max_pos & past cooldown)
            i_st = np.searchsorted(ts, st, side="left")
            if i_st < nt:
                has_p = True
                p_idx = k
                p_side = sig_side[k]
                p_lim = sig_lim[k]
                p_sld = sig_sl_dist[k]
                p_exp = sig_exp[k]
                p_tick_start = i_st

    # Flush final resting pending after last signal
    if has_p:
        i_end = np.searchsorted(ts, p_exp, side="right")
        filled_i = -1
        for j in range(p_tick_start, i_end):
            if p_side > 0:
                if float(ask[j]) <= p_lim - limit_buf:
                    filled_i = j; break
            else:
                if float(bid[j]) >= p_lim + limit_buf:
                    filled_i = j; break
        if filled_i >= 0:
            fill_t = ts[filled_i]
            ok_fill = (cooldown_ms <= 0 or (fill_t - last_fill_ts) >= cooldown_ms)
            if ok_fill and max_pos > 0:
                w = 0
                for m in range(n_open):
                    if open_exits[m] > fill_t:
                        open_exits[w] = open_exits[m]; w += 1
                n_open = w
                if n_open >= max_pos:
                    ok_fill = False
            if ok_fill:
                sl_px = p_lim - p_side * p_sld
                tp_px = p_lim + p_side * (tp_r * p_sld)
                ei, epx, xpx, rsn, rsk, tot_r, mfe_r, mae_r, ng, legs = _sim_one_p9(
                    filled_i, p_side, sl_px, tp_px, 0, 7 * DAY,
                    0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
                    0.0, 0.0, 0.0, 0, 0.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0,
                    ts, bid, ask, bar_close_ts, bar_c, bar_h, bar_l, bar_atr, m5_cts, m5_fl,
                    slip_e, slip_x, comm_rt, swap_night, extra_spread, triple_swap, dst, delay_ms, p_lim,
                )
                if ei >= 0 and rsn >= 0:
                    out[p_idx, 0] = fill_t; out[p_idx, 1] = ts[ei]; out[p_idx, 2] = epx
                    out[p_idx, 3] = xpx; out[p_idx, 4] = rsn; out[p_idx, 5] = rsk
                    out[p_idx, 6] = tot_r; out[p_idx, 7] = mfe_r; out[p_idx, 8] = mae_r
                    out[p_idx, 9] = ng; out[p_idx, 10] = legs
    return out


def sim_limit_1pend(ev, cost_mult=1.0, replace_mode=0, tp_r=8.0, max_pos=2,
                    cooldown_ms=2 * HOUR, delay_ms=0, bar_ctx=None, tick_cache=None):
    c = p8_stress_cost("XAUUSD", cost_mult)
    dst = _dst_table()
    b_cts, b_c, b_h, b_l, b_atr = bar_ctx
    et_all = np.asarray(ev["entry_ts"], dtype=np.int64)
    sd_all = np.asarray(ev["side"], dtype=np.int8)
    sld_all = np.abs(np.asarray(ev["sl"], dtype=np.float64))
    lim_all = np.asarray(ev["trig"], dtype=np.float64)
    exp_all = np.asarray(ev["expire_ts"], dtype=np.int64)
    yrs_arr = np.array([dt.datetime.fromtimestamp(int(t) / 1000.0, dt.timezone.utc).year for t in et_all])
    trades = []
    for yr in YEARS:
        idx = np.flatnonzero(yrs_arr == yr)
        if len(idx) == 0:
            continue
        ts, bid, ask = tick_cache[("XAUUSD", yr)]
        res = _sim_limit_1pend_year(
            et_all[idx], sd_all[idx], sld_all[idx], lim_all[idx], exp_all[idx],
            int(replace_mode), float(tp_r), int(max_pos), int(cooldown_ms),
            ts, bid, ask, b_cts, b_c, b_h, b_l, b_atr,
            float(c["slip_entry"]), float(c["slip_exit"]), float(c["comm_round_turn"]),
            float(c["swap_night"]), float(c.get("extra_spread", 0.0)),
            float(c.get("limit_buf", 0.0)), float(c.get("triple_swap", 1.0)), dst, int(delay_ms),
        )
        ylo, yhi = YEAR_BOUNDS[yr]
        for j in range(len(idx)):
            if res[j, 4] < 0:
                continue
            ft = int(res[j, 0])
            if ft < ylo or ft >= yhi:
                continue
            trades.append(dict(
                idx=int(idx[j]), entry_ts=ft, exit_ts=int(res[j, 1]),
                side=int(sd_all[idx[j]]), entry=float(res[j, 2]), exit=float(res[j, 3]),
                reason=int(res[j, 4]), risk=float(res[j, 5]), R=float(res[j, 6]),
                mfe_r=float(res[j, 7]), mae_r=float(res[j, 8]),
                nights=int(res[j, 9]), legs=int(res[j, 10]),
            ))
    trades.sort(key=lambda x: x["exit_ts"])
    return trades


def fmt_full_curve(name, trades):
    m = convex_metrics(trades, "XAUUSD")
    base = fmt_convex_row(name, trades)
    if m["n"] == 0:
        return base
    return (
        base + f" | PosM={m['pos_m_pct']:.1f}% Roll60={m['roll60_wr']:.1f}% "
        f"CLM={m['max_clm']} 6M={m['r_6m']:+.1f} 12M={m['r_12m']:+.1f}"
    )


def main():
    t0 = time.time()
    lines = []
    def log(s=""):
        lines.append(s)
        print(s, flush=True)

    log("=" * 155)
    log("PHASE 9 — AXIS 7 GAP CHECKS: S5 LOOKAHEAD/PLATEAU, EXACT FILL-TS MC, ABLATION/PLACEBO, 1-PEND PARITY, IRON CORR & MQL5 ENSEMBLES")
    log("=" * 155)

    ctx = build_xau_contexts()
    m15, h1, h4, d1 = ctx["m15"], ctx["h1"], ctx["h4"], ctx["d1"]
    bar_m15 = ctx["bar_ctx_m15"]
    tick_cache = {("XAUUSD", yr): load_year_ticks_contig("XAUUSD", yr) for yr in YEARS}
    ib = load_or_build_infobars(tick_cache)

    # ------------------------------------------------------------------
    # GAP D (first, so baselines include Iron_Stops_v3 everywhere)
    # ------------------------------------------------------------------
    log("\n=== GAP D: POPULATE Iron_Stops_v3 IN v122_baselines.pkl ===")
    baselines = load_or_build_v122_baselines()
    ir_p = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", "phase8", "results", "p8_iron_v2_validate.pkl"))
    if os.path.exists(ir_p):
        ir_d = pickle.load(open(ir_p, "rb"))
        tr_iron = ir_d["1A_TP4_BE1.5_Lock1@2.5"]["tr1"]
        baselines["Iron_Stops_v3"] = dict(trades=tr_iron, metrics=curve_metrics(tr_iron, "XAUUSD"))
        with open(os.path.join(P9_DATA, "v122_baselines.pkl"), "wb") as f:
            pickle.dump(baselines, f)
        log(f"  Populated Iron_Stops_v3 (n={len(tr_iron)}, Net={baselines['Iron_Stops_v3']['metrics']['net_r']:+.1f}R) -> v122_baselines.pkl")
    log(f"  Baselines available: {list(baselines.keys())}")

    # ------------------------------------------------------------------
    # GAP A: S5_RangeBar15_E3 MECHANICAL LOOKAHEAD & 4x4 2D PLATEAU
    # ------------------------------------------------------------------
    log("\n=== GAP A: S5_RangeBar15_E3 END-TO-END MECHANICAL LOOKAHEAD & 4x4 2D PLATEAU ===")
    ts24, bid24, ask24 = tick_cache[("XAUUSD", 2024)]
    ylo24, yhi24 = YEAR_BOUNDS[2024]
    m24 = (ts24 >= ylo24) & (ts24 < yhi24)
    ts24_y, bid24_y, ask24_y = ts24[m24], bid24[m24], ask24[m24]

    def _la_s5(mode, cutoff_ms):
        h4_t = _trunc_corrupt_bars(h4, 4 * HOUR, mode, cutoff_ms)
        d1_t = _trunc_corrupt_bars(d1, DAY, mode, cutoff_ms)
        d1_ts = d1_t["ts"].astype(np.int64)
        d1_atr = np.nan_to_num(atr_wilder(d1_t["h"], d1_t["l"], d1_t["c"], 14), nan=15.0)
        if mode == "truncate":
            tm = ts24_y <= cutoff_ms
            tk_ts, tk_b, tk_a = ts24_y[tm], bid24_y[tm], ask24_y[tm]
        elif mode == "corrupt":
            tk_ts = ts24_y
            tk_b = bid24_y.copy()
            tk_a = ask24_y.copy()
            cm = ts24_y > cutoff_ms + 15 * DAY
            tk_b[cm] = 99999.0
            tk_a[cm] = 99999.5
        else:
            tk_ts, tk_b, tk_a = ts24_y, bid24_y, ask24_y
        bt, bo, bh, bl, bc, _ = _build_range_bars_year(tk_ts, tk_b, tk_a, d1_ts, d1_atr, 0.15, 200000)
        ev = build_infobar_events(bt, bo, bh, bl, bc, h4_t, d1_t, mode="donchian", lb=10, sl_bars=2, use_trend=True)
        return sim_events_p9(ev, "XAUUSD", 1.0, EXIT_LAB_PRESETS["E3_Lad_Ch35"], 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache, years=[2024])

    la5 = run_lookahead_audit(_la_s5, cutoff_date="2024-06-30", check_before="2024-06-01")
    log(f"  S5_RangeBar15_E3    : TRUNC={'PASS' if la5['trunc_pass'] else 'FAIL'} CORRUPT={'PASS' if la5['corrupt_pass'] else 'FAIL'} (checked={la5['n_checked']})")

    # 4x4 Plateau for S5: k_atr in [0.12, 0.15, 0.18, 0.22] x lb in [8, 10, 12, 16]
    d1_ts_full = d1["ts"].astype(np.int64)
    d1_atr_full = np.nan_to_num(atr_wilder(d1["h"], d1["l"], d1["c"], 14), nan=15.0)
    k_grid = [0.12, 0.15, 0.18, 0.22]
    lb_grid = [8, 10, 12, 16]
    mat5 = np.zeros((4, 4))
    for yi, kv in enumerate(k_grid):
        if abs(kv - 0.15) < 1e-9:
            bt, bo, bh, bl, bc = ib["rb15_ts"], ib["rb15_o"], ib["rb15_h"], ib["rb15_l"], ib["rb15_c"]
        else:
            ts_l, o_l, h_l, l_l, c_l = [], [], [], [], []
            for yr in YEARS:
                ts, bid, ask = tick_cache[("XAUUSD", yr)]
                ylo, yhi = YEAR_BOUNDS[yr]
                m = (ts >= ylo) & (ts < yhi)
                bt0, bo0, bh0, bl0, bc0, _ = _build_range_bars_year(ts[m], bid[m], ask[m], d1_ts_full, d1_atr_full, kv, 250000)
                ts_l.append(bt0); o_l.append(bo0); h_l.append(bh0); l_l.append(bl0); c_l.append(bc0)
            bt, bo, bh, bl, bc = np.concatenate(ts_l), np.concatenate(o_l), np.concatenate(h_l), np.concatenate(l_l), np.concatenate(c_l)
        for xi, lbv in enumerate(lb_grid):
            ev = build_infobar_events(bt, bo, bh, bl, bc, h4, d1, mode="donchian", lb=lbv, sl_bars=2, use_trend=True)
            tr = sim_events_p9(ev, "XAUUSD", 1.0, EXIT_LAB_PRESETS["E3_Lad_Ch35"], 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache)
            mat5[yi, xi] = sum(t["R"] for t in tr)
    log(f"  S5_RangeBar15 Plateau (k_atr x lb): {int((mat5 > 0).sum())}/16 positive (min={mat5.min():+.1f}R, max={mat5.max():+.1f}R)")
    for yi, kv in enumerate(k_grid):
        row_s = "  ".join(f"lb{lb_grid[xi]:2d}:{mat5[yi, xi]:+6.1f}R" for xi in range(4))
        log(f"    k={kv:.2f}: {row_s}")

    # ------------------------------------------------------------------
    # BUILD BASE EVENTS FOR S1, S3, S4, S5, S6
    # ------------------------------------------------------------------
    ev_s1 = build_core_channel_events(ctx, 750, 0.30, 0.0, 0.05, 2500, mode_atr=0, trend_mode=0)
    ev_s3 = build_ghost_h1_events(ctx, n_older=24, n_newer=12, sl_pct=0.30, tp_r=10.0, exp_hrs=48)
    ev_s4 = build_trend_events(m15, h1, h4, d1, htf_mode="dual_h4_d1", sess_lo=12, sess_hi=20,
                               sl_buf_atr=0.25, require_reclaim_hl=True, sl_cap_pct=0.45)
    ev_s5 = build_infobar_events(ib["rb15_ts"], ib["rb15_o"], ib["rb15_h"], ib["rb15_l"], ib["rb15_c"], h4, d1, "donchian", 10, 2, True)
    ev_s6 = build_limit_ema20_events(m15, h4, d1, sl_pct=0.25, brk_lb=10, ttl_bars=12)

    # ------------------------------------------------------------------
    # GAP C: ABLATION, PLACEBO, be_lock_r SENSITIVITY & S6 1-PENDING PARITY
    # ------------------------------------------------------------------
    log("\n=== GAP C: COMPONENT ABLATION, PLACEBO, be_lock_r & S6 STRICT 1-PENDING MQL5 PARITY ===")

    # C1: S1_CoreV3B BE ablation & be_lock_r sweep
    log("  -- C1. S1_CoreV3B (lb=750, SL 0.30%, TP 8R) --")
    for lbl, ec in [
        ("S1_BE_OFF (E1_TP8)",       exit_cfg(tp_r_override=8.0)),
        ("S1_BE08_lock0.05",         exit_cfg(be_arm_r=0.8, be_lock_r=0.05, tp_r_override=8.0)),
        ("S1_BE08_lock0.15",         exit_cfg(be_arm_r=0.8, be_lock_r=0.15, tp_r_override=8.0)),
        ("S1_BE08_lock0.20",         exit_cfg(be_arm_r=0.8, be_lock_r=0.20, tp_r_override=8.0)),
        ("S1_BE08_lock0.25",         exit_cfg(be_arm_r=0.8, be_lock_r=0.25, tp_r_override=8.0)),
    ]:
        t1 = sim_events_p9(ev_s1, "XAUUSD", 1.0, ec, 2, 4 * HOUR, 0.0, 0, bar_m15, None, tick_cache)
        t2 = sim_events_p9(ev_s1, "XAUUSD", 2.0, ec, 2, 4 * HOUR, 0.0, 0, bar_m15, None, tick_cache)
        m2 = convex_metrics(t2)
        log("    " + fmt_convex_row(lbl, t1) + f" | S2x={m2['net_r']:+6.1f}(PF{m2['pf']:.2f},CL{m2['max_cl']},0W{m2['zero_win_m']})")

    # C2: S3_GHostH1 BE ablation, be_lock_r & +6h Placebo
    log("  -- C2. S3_GHostH1 (24/12, SL 0.30%, TP 10R) --")
    for lbl, ec in [
        ("S3_BE_OFF (E1_TP10)",      exit_cfg(tp_r_override=10.0)),
        ("S3_BE12_lock0.05",         exit_cfg(be_arm_r=1.2, be_lock_r=0.05, tp_r_override=10.0)),
        ("S3_BE12_lock0.15",         exit_cfg(be_arm_r=1.2, be_lock_r=0.15, tp_r_override=10.0)),
        ("S3_BE12_lock0.20",         exit_cfg(be_arm_r=1.2, be_lock_r=0.20, tp_r_override=10.0)),
        ("S3_BE12_lock0.25",         exit_cfg(be_arm_r=1.2, be_lock_r=0.25, tp_r_override=10.0)),
    ]:
        t1 = sim_events_p9(ev_s3, "XAUUSD", 1.0, ec, 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache)
        t2 = sim_events_p9(ev_s3, "XAUUSD", 2.0, ec, 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache)
        m2 = convex_metrics(t2)
        log("    " + fmt_convex_row(lbl, t1) + f" | S2x={m2['net_r']:+6.1f}(PF{m2['pf']:.2f},CL{m2['max_cl']},0W{m2['zero_win_m']})")
    # Placebo: +6h delayed market entry
    ev_s3_pl = dict(ev_s3)
    ev_s3_pl["entry_ts"] = ev_s3["entry_ts"] + 6 * HOUR
    ev_s3_pl["ord_kind"] = np.zeros(len(ev_s3["entry_ts"]), dtype=np.int8)
    ev_s3_pl["sl"] = -np.maximum(2.50, ev_s3["ref"] * 0.30 / 100.0)
    t_pl3 = sim_events_p9(ev_s3_pl, "XAUUSD", 1.0, exit_cfg(be_arm_r=1.2, be_lock_r=0.20, tp_r_override=10.0), 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache)
    log("    " + fmt_convex_row("S3_Placebo_+6h_Mkt", t_pl3))

    # C3: S4_TrendPB Ablation & +6h Placebo
    log("  -- C3. S4_TrendPB (Pure 1:8 TP) --")
    ev_s4_h4 = build_trend_events(m15, h1, h4, d1, htf_mode="h1_orig", sess_lo=12, sess_hi=20,
                                  sl_buf_atr=0.25, require_reclaim_hl=True, sl_cap_pct=0.45)
    ev_s4_hl0 = build_trend_events(m15, h1, h4, d1, htf_mode="dual_h4_d1", sess_lo=12, sess_hi=20,
                                   sl_buf_atr=0.25, require_reclaim_hl=False, sl_cap_pct=0.45)
    ev_s4_00 = build_trend_events(m15, h1, h4, d1, htf_mode="dual_h4_d1", sess_lo=0, sess_hi=20,
                                  sl_buf_atr=0.25, require_reclaim_hl=True, sl_cap_pct=0.45)
    ev_s4_pl = dict(ev_s4, entry_ts=ev_s4["entry_ts"] + 6 * HOUR, sl=-np.maximum(2.50, np.abs(ev_s4["ref"] - ev_s4["sl"])))
    for lbl, evx in [
        ("S4_Full (Dual+12-20+hl1)", ev_s4),
        ("S4_NoDual (H1_orig)",      ev_s4_h4),
        ("S4_NoReclaim (hl0)",       ev_s4_hl0),
        ("S4_AllSess (00-20)",       ev_s4_00),
        ("S4_Placebo_+6h",           ev_s4_pl),
    ]:
        t1 = sim_events_p9(evx, "XAUUSD", 1.0, EXIT_LAB_PRESETS["E1_TP8"], 2, HOUR, 0.0, 0, bar_m15, None, tick_cache)
        t2 = sim_events_p9(evx, "XAUUSD", 2.0, EXIT_LAB_PRESETS["E1_TP8"], 2, HOUR, 0.0, 0, bar_m15, None, tick_cache)
        m2 = convex_metrics(t2)
        log("    " + fmt_convex_row(lbl, t1) + f" | S2x={m2['net_r']:+6.1f}(PF{m2['pf']:.2f},PosY{m2['pos_years']}/6)")

    # C4: S5_RangeBar15 Ablation
    log("  -- C4. S5_RangeBar15 (k=0.15, lb=10) --")
    ev_s5_notr = build_infobar_events(ib["rb15_ts"], ib["rb15_o"], ib["rb15_h"], ib["rb15_l"], ib["rb15_c"], h4, d1, "donchian", 10, 2, False)
    for lbl, evx, ec in [
        ("S5_Full (Dual+E3_Ch35)",   ev_s5,      EXIT_LAB_PRESETS["E3_Lad_Ch35"]),
        ("S5_NoTrend (T0+E3_Ch35)",  ev_s5_notr, EXIT_LAB_PRESETS["E3_Lad_Ch35"]),
        ("S5_Pure_E1_TP8 (Dual)",    ev_s5,      EXIT_LAB_PRESETS["E1_TP8"]),
    ]:
        t1 = sim_events_p9(evx, "XAUUSD", 1.0, ec, 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache)
        t2 = sim_events_p9(evx, "XAUUSD", 2.0, ec, 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache)
        m2 = convex_metrics(t2)
        log("    " + fmt_convex_row(lbl, t1) + f" | S2x={m2['net_r']:+6.1f}(PF{m2['pf']:.2f},PosY{m2['pos_years']}/6)")

    # C5: S6_LimitEMA20 Market vs Batch Limit vs Strict 1-Active-Pending MQL5 Parity
    log("  -- C5. S6_LimitEMA20 (Dual H4+D1, SL 0.25%, Pure 1:8 TP) --")
    ev_s6_mkt = dict(ev_s6, ord_kind=np.zeros(len(ev_s6["entry_ts"]), dtype=np.int8))
    t6_mkt1 = sim_events_p9(ev_s6_mkt, "XAUUSD", 1.0, EXIT_LAB_PRESETS["E1_TP8"], 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache)
    t6_mkt2 = sim_events_p9(ev_s6_mkt, "XAUUSD", 2.0, EXIT_LAB_PRESETS["E1_TP8"], 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache)
    t6_bat1 = sim_events_p9(ev_s6, "XAUUSD", 1.0, EXIT_LAB_PRESETS["E1_TP8"], 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache)
    t6_bat2 = sim_events_p9(ev_s6, "XAUUSD", 2.0, EXIT_LAB_PRESETS["E1_TP8"], 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache)
    t6_kp1  = sim_limit_1pend(ev_s6, 1.0, replace_mode=0, tp_r=8.0, max_pos=2, cooldown_ms=2 * HOUR, delay_ms=0, bar_ctx=bar_m15, tick_cache=tick_cache)
    t6_kp2  = sim_limit_1pend(ev_s6, 2.0, replace_mode=0, tp_r=8.0, max_pos=2, cooldown_ms=2 * HOUR, delay_ms=0, bar_ctx=bar_m15, tick_cache=tick_cache)
    t6_kpd  = sim_limit_1pend(ev_s6, 1.0, replace_mode=0, tp_r=8.0, max_pos=2, cooldown_ms=2 * HOUR, delay_ms=100, bar_ctx=bar_m15, tick_cache=tick_cache)
    t6_rp1  = sim_limit_1pend(ev_s6, 1.0, replace_mode=1, tp_r=8.0, max_pos=2, cooldown_ms=2 * HOUR, delay_ms=0, bar_ctx=bar_m15, tick_cache=tick_cache)
    t6_rp2  = sim_limit_1pend(ev_s6, 2.0, replace_mode=1, tp_r=8.0, max_pos=2, cooldown_ms=2 * HOUR, delay_ms=0, bar_ctx=bar_m15, tick_cache=tick_cache)
    t6_rpd  = sim_limit_1pend(ev_s6, 1.0, replace_mode=1, tp_r=8.0, max_pos=2, cooldown_ms=2 * HOUR, delay_ms=100, bar_ctx=bar_m15, tick_cache=tick_cache)
    for lbl, t1, t2 in [
        ("S6_Market_1to1",           t6_mkt1, t6_mkt2),
        ("S6_Limit_BatchSim",        t6_bat1, t6_bat2),
        ("S6_Limit_1Pend_Keep",      t6_kp1,  t6_kp2),
        ("S6_Limit_1Pend_Replace",   t6_rp1,  t6_rp2),
    ]:
        m2 = convex_metrics(t2)
        log("    " + fmt_convex_row(lbl, t1) + f" | S2x={m2['net_r']:+6.1f}(PF{m2['pf']:.2f},PosY{m2['pos_years']}/6)")
    log("    " + fmt_convex_row("S6_Limit_1Pend_Keep_100ms", t6_kpd))
    log("    " + fmt_convex_row("S6_Limit_1Pend_Repl_100ms", t6_rpd))

    # ------------------------------------------------------------------
    # GAP B: EXACT FILL-TIMESTAMP MC 1,000x DIRECTION-FLIP
    # ------------------------------------------------------------------
    log("\n=== GAP B: EXACT FILL-TIMESTAMP MC 1,000x DIRECTION-FLIP (S1, S3, S4, S5, S6_1Pend & ENSEMBLE) ===")
    ec_s1_m = exit_cfg(be_arm_r=0.8, be_lock_r=0.15, tp_r_override=8.0)
    ec_s3_m = exit_cfg(be_arm_r=1.2, be_lock_r=0.15, tp_r_override=10.0)
    ec_s4_m = EXIT_LAB_PRESETS["E1_TP8"]
    ec_s5_m = EXIT_LAB_PRESETS["E3_Lad_Ch35"]
    ec_s6_m = EXIT_LAB_PRESETS["E1_TP8"]

    t_mql = {
        "S1": {1.0: sim_events_p9(ev_s1, "XAUUSD", 1.0, ec_s1_m, 2, 4 * HOUR, 0.0, 0, bar_m15, None, tick_cache),
               1.5: sim_events_p9(ev_s1, "XAUUSD", 1.5, ec_s1_m, 2, 4 * HOUR, 0.0, 0, bar_m15, None, tick_cache),
               2.0: sim_events_p9(ev_s1, "XAUUSD", 2.0, ec_s1_m, 2, 4 * HOUR, 0.0, 0, bar_m15, None, tick_cache),
               "100ms": sim_events_p9(ev_s1, "XAUUSD", 1.0, ec_s1_m, 2, 4 * HOUR, 0.0, 100, bar_m15, None, tick_cache)},
        "S3": {1.0: sim_events_p9(ev_s3, "XAUUSD", 1.0, ec_s3_m, 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache),
               1.5: sim_events_p9(ev_s3, "XAUUSD", 1.5, ec_s3_m, 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache),
               2.0: sim_events_p9(ev_s3, "XAUUSD", 2.0, ec_s3_m, 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache),
               "100ms": sim_events_p9(ev_s3, "XAUUSD", 1.0, ec_s3_m, 2, 2 * HOUR, 0.0, 100, bar_m15, None, tick_cache)},
        "S4": {1.0: sim_events_p9(ev_s4, "XAUUSD", 1.0, ec_s4_m, 2, HOUR, 0.0, 0, bar_m15, None, tick_cache),
               1.5: sim_events_p9(ev_s4, "XAUUSD", 1.5, ec_s4_m, 2, HOUR, 0.0, 0, bar_m15, None, tick_cache),
               2.0: sim_events_p9(ev_s4, "XAUUSD", 2.0, ec_s4_m, 2, HOUR, 0.0, 0, bar_m15, None, tick_cache),
               "100ms": sim_events_p9(ev_s4, "XAUUSD", 1.0, ec_s4_m, 2, HOUR, 0.0, 100, bar_m15, None, tick_cache)},
        "S5": {1.0: sim_events_p9(ev_s5, "XAUUSD", 1.0, ec_s5_m, 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache),
               1.5: sim_events_p9(ev_s5, "XAUUSD", 1.5, ec_s5_m, 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache),
               2.0: sim_events_p9(ev_s5, "XAUUSD", 2.0, ec_s5_m, 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache),
               "100ms": sim_events_p9(ev_s5, "XAUUSD", 1.0, ec_s5_m, 2, 2 * HOUR, 0.0, 100, bar_m15, None, tick_cache)},
        "S6": {1.0: t6_kp1,
               1.5: sim_limit_1pend(ev_s6, 1.5, replace_mode=0, tp_r=8.0, max_pos=2, cooldown_ms=2 * HOUR, delay_ms=0, bar_ctx=bar_m15, tick_cache=tick_cache),
               2.0: t6_kp2,
               "100ms": t6_kpd},
    }

    mc_res = {}
    for k, ec in [("S1", ec_s1_m), ("S3", ec_s3_m), ("S4", ec_s4_m), ("S5", ec_s5_m), ("S6", ec_s6_m)]:
        mc = mc_fill_timestamp(t_mql[k][1.0], ec, tick_cache, bar_m15, n_trials=1000, seed=42)
        mc_res[k] = mc
        log(f"  {k}_MQL5_FillTS_MC : obs={mc['obs']:+7.1f}R | MC_mean={mc['mean']:+6.1f}R p95={mc['p95']:+6.1f}R p99={mc['p99']:+6.1f}R | p={mc['p_value']:.4f}")

    # Combined Ensemble Fill-Timestamp MC (S1+S3+S4+S5+S6)
    r0_all = np.concatenate([mc_res[k]["r0"] for k in ("S1", "S3", "S4", "S5", "S6")])
    r1_all = np.concatenate([mc_res[k]["r1"] for k in ("S1", "S3", "S4", "S5", "S6")])
    rng = np.random.default_rng(42)
    sims_e = np.array([float(np.where(rng.random(len(r0_all)) < 0.5, r1_all, r0_all).sum()) for _ in range(1000)])
    obs_e = float(r0_all.sum())
    log(f"  SC_Penta_FillTS_MC: obs={obs_e:+7.1f}R | MC_mean={sims_e.mean():+6.1f}R p95={np.percentile(sims_e, 95):+6.1f}R p99={np.percentile(sims_e, 99):+6.1f}R | p={float(np.mean(sims_e >= obs_e)):.4f}")

    # ------------------------------------------------------------------
    # GAP E: MQL5-FAITHFUL ENSEMBLE SHOOTOUT & FULL CORRELATION (WITH IRON STOPS v3)
    # ------------------------------------------------------------------
    log("\n=== GAP E: MQL5-FAITHFUL ENSEMBLE SHOOTOUT (be_lock=0.15, S6 1-Pend Keep) ===")
    ens_specs = [
        ("SC_Trio_MQL5(S1+S3+S5)_c4",       ["S1", "S3", "S5"], 4.0),
        ("SC_Quad_MQL5(S1+S3+S4+S6)_c4",    ["S1", "S3", "S4", "S6"], 4.0),
        ("SC_Quad_MQL5(S1+S3+S4+S6)_c6",    ["S1", "S3", "S4", "S6"], 6.0),
        ("SC_Quad_MQL5(S1+S3+S4+S6)_OFF",   ["S1", "S3", "S4", "S6"], 0.0),
        ("SC_Penta_MQL5(S1+S3+S4+S5+S6)_c6",["S1", "S3", "S4", "S5", "S6"], 6.0),
        ("SC_Penta_MQL5(S1+S3+S4+S5+S6)_OFF",["S1", "S3", "S4", "S5", "S6"], 0.0),
    ]
    ens_tr = {}
    for enm, comps, cap in ens_specs:
        ens_tr[enm] = {}
        for ck in (1.0, 1.5, 2.0, "100ms"):
            ens_tr[enm][ck] = simulate_multi_portfolio({c: t_mql[c][ck] for c in comps}, cap=cap)["trades"]
        log("  " + fmt_full_curve(enm + "_1.0x", ens_tr[enm][1.0]))
        log("  " + fmt_full_curve(enm + "_1.5x", ens_tr[enm][1.5]))
        log("  " + fmt_full_curve(enm + "_2.0x", ens_tr[enm][2.0]))
        log("  " + fmt_full_curve(enm + "_100ms", ens_tr[enm]["100ms"]))
        t1 = ens_tr[enm][1.0]
        m = convex_metrics(t1)
        ci_e, _ = block_bootstrap_ci(t1, n_boot=2000, seed=42)
        wfo = stitched_wfo_8fold(t1)
        corrs = corr_vs_v122(t1, baselines)
        c_str = " ".join(f"{k}={v[0]:+.2f}/{v[1]:+.2f}" for k, v in corrs.items())
        log(f"    GATE: Win99={m['winsor99_net']:+.1f}(PF{m['winsor99_pf']:.2f}) Drop1%={m['drop1pct_net']:+.1f}(PF{m['drop1pct_pf']:.2f}) "
            f"Drop5T={m['drop5tr_net']:+.1f} DropBM={m['drop_best_mo']:+.1f} DropBY={m['drop_best_yr']:+.1f} "
            f"CI95=[{ci_e[0]:+.3f},{ci_e[1]:+.3f}] WFO={wfo['net']:+.1f}(PF{wfo['pf']:.2f},{wfo['pos_folds']}/8)")
        log(f"    CORR(d/m): {c_str}")

    # Also test max_pos=1 per sub-engine for SC_Quad_MQL5 & SC_Penta_MQL5
    log("\n  -- Sensitivity: max_pos=1 per sub-engine --")
    t_mp1 = {
        "S1": sim_events_p9(ev_s1, "XAUUSD", 1.0, ec_s1_m, 1, 4 * HOUR, 0.0, 0, bar_m15, None, tick_cache),
        "S3": sim_events_p9(ev_s3, "XAUUSD", 1.0, ec_s3_m, 1, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache),
        "S4": sim_events_p9(ev_s4, "XAUUSD", 1.0, ec_s4_m, 1, HOUR, 0.0, 0, bar_m15, None, tick_cache),
        "S5": sim_events_p9(ev_s5, "XAUUSD", 1.0, ec_s5_m, 1, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache),
        "S6": sim_limit_1pend(ev_s6, 1.0, replace_mode=0, tp_r=8.0, max_pos=1, cooldown_ms=2 * HOUR, delay_ms=0, bar_ctx=bar_m15, tick_cache=tick_cache),
    }
    t_mp1_2x = {
        "S1": sim_events_p9(ev_s1, "XAUUSD", 2.0, ec_s1_m, 1, 4 * HOUR, 0.0, 0, bar_m15, None, tick_cache),
        "S3": sim_events_p9(ev_s3, "XAUUSD", 2.0, ec_s3_m, 1, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache),
        "S4": sim_events_p9(ev_s4, "XAUUSD", 2.0, ec_s4_m, 1, HOUR, 0.0, 0, bar_m15, None, tick_cache),
        "S5": sim_events_p9(ev_s5, "XAUUSD", 2.0, ec_s5_m, 1, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache),
        "S6": sim_limit_1pend(ev_s6, 2.0, replace_mode=0, tp_r=8.0, max_pos=1, cooldown_ms=2 * HOUR, delay_ms=0, bar_ctx=bar_m15, tick_cache=tick_cache),
    }
    for enm, comps, cap in [
        ("SC_Quad_MP1(S1+S3+S4+S6)_c4",     ["S1", "S3", "S4", "S6"], 4.0),
        ("SC_Penta_MP1(S1+S3+S4+S5+S6)_c5", ["S1", "S3", "S4", "S5", "S6"], 5.0),
    ]:
        tr1 = simulate_multi_portfolio({c: t_mp1[c] for c in comps}, cap=cap)["trades"]
        tr2 = simulate_multi_portfolio({c: t_mp1_2x[c] for c in comps}, cap=cap)["trades"]
        log("    " + fmt_full_curve(enm + "_1.0x", tr1))
        log("    " + fmt_full_curve(enm + "_2.0x", tr2))

    # Standalone correlations with Iron_Stops_v3 included
    log("\n  -- Standalone Finalists Daily/Monthly |rho| vs Flagship_Penta / Flagship_Trio / Iron_Stops_v3 --")
    for k in ("S1", "S3", "S4", "S5", "S6"):
        corrs = corr_vs_v122(t_mql[k][1.0], baselines)
        c_str = " ".join(f"{bn}={v[0]:+.2f}/{v[1]:+.2f}" for bn, v in corrs.items())
        log(f"    {k}_MQL5: {c_str}")

    # Refresh corr_vs_v122.png including Iron_Stops_v3!
    dates_d = [dt.datetime.fromtimestamp((FULL_LO + i * DAY) / 1000.0, dt.timezone.utc) for i in range(int((FULL_HI - FULL_LO) // DAY))]
    champ_nm = "SC_Penta_MQL5(S1+S3+S4+S5+S6)_c6"
    t_champ = ens_tr[champ_nm][1.0]
    fig, axes = plt.subplots(1, 2, figsize=(14, 5.8))
    c_labels = ["S1_Core750", "S3_GHostH1", "S4_TrendPB", "S5_Range15", "S6_LimEMA",
                "SC_Penta", "v122_Trio", "v122_Penta", "Iron_v3"]
    d_vecs = [convex_metrics(t_mql[k][1.0])["daily_r"] for k in ("S1", "S3", "S4", "S5", "S6")] + [
        convex_metrics(t_champ)["daily_r"],
        baselines["Flagship_Trio"]["metrics"]["daily_r"],
        baselines["Flagship_Penta"]["metrics"]["daily_r"],
        baselines["Iron_Stops_v3"]["metrics"]["daily_r"],
    ]
    cmat = np.corrcoef(np.vstack(d_vecs))
    axes[0].imshow(cmat, cmap="coolwarm", vmin=-1.0, vmax=1.0)
    axes[0].set_xticks(range(len(c_labels))); axes[0].set_xticklabels(c_labels, rotation=45, ha="right", fontsize=8)
    axes[0].set_yticks(range(len(c_labels))); axes[0].set_yticklabels(c_labels, fontsize=8)
    for i in range(len(c_labels)):
        for j in range(len(c_labels)):
            axes[0].text(j, i, f"{cmat[i, j]:+.2f}", ha="center", va="center", fontsize=7)
    axes[0].set_title("Daily R Correlation (Phase 9 MQL5 vs v1.22 + Iron v3)", fontweight="bold")

    eq_p = baselines["Flagship_Penta"]["metrics"]["eq_d"]
    eq_sc = convex_metrics(t_champ)["eq_d"]
    eq_ir = baselines["Iron_Stops_v3"]["metrics"]["eq_d"]
    t_penta = baselines["Flagship_Penta"]["trades"]
    eq_cb = convex_metrics(simulate_multi_portfolio({"Penta": t_penta, "SC": t_champ}, cap=0.0, weights={"SC": 0.5})["trades"])["eq_d"]
    axes[1].plot(dates_d, eq_p, label="v1.22 Flagship Penta Solo", lw=1.6, color="#3b82f6")
    axes[1].plot(dates_d, eq_sc, label="SC_Penta_MQL5 Solo", lw=1.6, color="#22c55e")
    axes[1].plot(dates_d, eq_ir, label="v1.22 Iron Stops v3 Solo", lw=1.3, color="#a855f7", ls="--")
    axes[1].plot(dates_d, eq_cb, label="Combined Penta + 0.5x SC_Penta", lw=1.9, color="#f59e0b")
    axes[1].set_title("Equity Synergy: v1.22 Penta + Iron v3 + Sniper Convex", fontweight="bold")
    axes[1].set_ylabel("Cumulative R"); axes[1].legend(fontsize=8); axes[1].grid(alpha=0.3)
    plt.tight_layout()
    plt.savefig(os.path.join(P9_CHARTS, "corr_vs_v122.png"), dpi=140); plt.close()

    log(f"\n[Axis 7 Gap Checks completed in {time.time() - t0:.1f}s]")
    with open(os.path.join(P9_RES, "p9_axis7_gap_checks.txt"), "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")


if __name__ == "__main__":
    main()
