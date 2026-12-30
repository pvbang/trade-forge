"""Phase 9 — Axis 1: Gold Beaver 5.58 High-RR Excavation (Core High-RR, Reaper B0 + Short Tiers, Titan D1 & G-Host Redesign).

Completes what Phase 6 skipped (Phase 6 only filtered WR >= 80%):
  Part 1A: Core Channel High-RR (Ch_V2_B 1:20, Ch_V3_B 1:6.7, Ch_V3_A, Ch_V3_C, Ch_M19, Mode4)
           under Base 1.0x / Stress 1.5x / Stress 2.0x / delay_ms=100, BE_ARM ablation + Exit Lab E1..E6,
           Multi-Lookback Tight-SL Breakout Matrix (% price & ATR_D1) + H4/D1 trend ablation.
  Part 1B: Combo Reaper Branch 0 (Grp 2, 3, 4) + Shorter Pivot Tiers + NoAllowedMin / NoM1M15Exit ablations
           + Exit Lab E1..E6 (testing 2022 Stress 2.0x fix).
  Part 1C: Titan D1 (PDH/PDL + 64s momentum) & G-Host (H1 strict swing pivots) core entries redesigned
           with tight % price SL + Exit Lab E1..E6 (removing the fatal $0.8 trail).

Strict IS (2021-2024) ranking discipline; saves top finalists -> phase9/results/p9_axis1_beaver_highrr.{txt,pkl}.
"""
import os
import sys
import time
import pickle
import datetime as dt
import numpy as np
from numba import njit

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p9lib import (
    P9_RES, P9_DATA, YEARS, YEAR_BOUNDS, DAY, HOUR, M5, M15,
    load_tf_bars, load_year_ticks_contig, d1_atr_causal, p8_stress_cost,
    sim_events_p9, exit_cfg, EXIT_LAB_PRESETS, convex_metrics, fmt_convex_row,
    simulate_multi_portfolio, _dst_table,
)
from p6_beaver_core import rolling_max_min
from p6_beaver_reaper import REAPER_GROUPS, REAPER_CFGS, compute_left_dom, scan_reaper_levels
from p7lib import ema_mt5, atr_wilder


# ==============================================================================
# HELPER: BUILD CAUSAL H4/D1 TREND & M15 CHANDELIER BAR CONTEXT
# ==============================================================================
def build_xau_contexts():
    m15 = load_tf_bars("XAUUSD", "M15")
    h1 = load_tf_bars("XAUUSD", "H1")
    h4 = load_tf_bars("XAUUSD", "H4")
    d1 = load_tf_bars("XAUUSD", "D1")
    m5 = load_tf_bars("XAUUSD", "M5")
    d1_vol = d1_atr_causal(m5)

    # M15 Chandelier context (strictly closed bar close_ts = ts + M15)
    t15 = m15["ts"].astype(np.int64)
    c15 = m15["c"].astype(np.float64)
    h15 = m15["h"].astype(np.float64)
    l15 = m15["l"].astype(np.float64)
    a15 = np.nan_to_num(atr_wilder(h15, l15, c15, 14), nan=0.0)
    bar_ctx_m15 = (t15 + M15, c15, h15, l15, a15)

    # H1 Chandelier context
    t1h = h1["ts"].astype(np.int64)
    c1h = h1["c"].astype(np.float64)
    h1h = h1["h"].astype(np.float64)
    l1h = h1["l"].astype(np.float64)
    a1h = np.nan_to_num(atr_wilder(h1h, l1h, c1h, 14), nan=0.0)
    bar_ctx_h1 = (t1h + HOUR, c1h, h1h, l1h, a1h)

    # Dual H4(20/50) + D1(20/50) causal trend
    t4 = h4["ts"].astype(np.int64)
    c4 = h4["c"].astype(np.float64)
    e4_20 = ema_mt5(c4, 20)
    e4_50 = ema_mt5(c4, 50)
    h4_dir = np.where(e4_20 > e4_50, 1, np.where(e4_20 < e4_50, -1, 0)).astype(np.int8)

    td = d1["ts"].astype(np.int64)
    cd = d1["c"].astype(np.float64)
    ed_20 = ema_mt5(cd, 20)
    ed_50 = ema_mt5(cd, 50)
    d1_dir = np.where(ed_20 > ed_50, 1, np.where(ed_20 < ed_50, -1, 0)).astype(np.int8)

    return dict(
        m5=m5, m15=m15, h1=h1, h4=h4, d1=d1, d1_vol=d1_vol,
        bar_ctx_m15=bar_ctx_m15, bar_ctx_h1=bar_ctx_h1,
        h4_cts=t4 + 4 * HOUR, h4_dir=h4_dir,
        d1_cts=td + DAY, d1_dir=d1_dir,
    )


def map_dual_trend(ctx, query_ts):
    """Map causal Dual H4+D1 trend direction (+1/-1/0) onto query_ts."""
    j4 = np.searchsorted(ctx["h4_cts"], query_ts, side="right") - 1
    jd = np.searchsorted(ctx["d1_cts"], query_ts, side="right") - 1
    out = np.zeros(len(query_ts), dtype=np.int8)
    for k in range(len(query_ts)):
        if j4[k] >= 55 and jd[k] >= 55:
            a = ctx["h4_dir"][j4[k]]
            b = ctx["d1_dir"][jd[k]]
            if a == b and a != 0:
                out[k] = a
    return out


# ==============================================================================
# PART 1A: CORE CHANNEL HIGH-RR EVENT GENERATOR (FAITHFUL H4 SCAN -> PENDING STOP)
# ==============================================================================
def build_core_channel_events(ctx, lb_m15, sl_val, tp_val, min_dist_val=0.05,
                              exp_min=2000, mode_atr=0, trend_mode=0, scan_tf="H4"):
    """Generate strictly causal pending-stop events for a Gold Beaver Core Channel.
    Uses closed M15 rolling max/min at each H4 (or H1) bar open.
    sl_val / tp_val: in % of price if mode_atr==0, or multiple of D1 ATR14 if mode_atr==1.
    trend_mode: 0=both sides, 1=H4 trend only, 2=Dual H4+D1 trend only.
    """
    m15 = ctx["m15"]
    t15 = m15["ts"].astype(np.int64)
    h15 = m15["h"].astype(np.float64)
    l15 = m15["l"].astype(np.float64)
    c15 = m15["c"].astype(np.float64)
    rmax, rmin = rolling_max_min(h15, lb_m15)[0], rolling_max_min(l15, lb_m15)[1]

    scan_bars = ctx["h4"] if scan_tf == "H4" else ctx["h1"]
    scan_ts = scan_bars["ts"].astype(np.int64)
    scan_o = scan_bars["o"].astype(np.float64)

    # Strictly closed M15 bar: close_ts = t15 + M15 <= scan_ts
    jm = np.searchsorted(t15 + M15, scan_ts, side="right") - 1

    # Map causal D1 ATR14 onto scan_ts
    m5_ts = ctx["m5"]["ts"].astype(np.int64)
    m5_atr = ctx["d1_vol"]["atr"]
    ja = np.searchsorted(m5_ts, scan_ts, side="right") - 1

    # Optional trend filter
    if trend_mode == 1:
        j4 = np.searchsorted(ctx["h4_cts"], scan_ts, side="right") - 1
        tdir = np.where(j4 >= 55, ctx["h4_dir"][np.maximum(j4, 0)], 0).astype(np.int8)
    elif trend_mode == 2:
        tdir = map_dual_trend(ctx, scan_ts)
    else:
        tdir = np.zeros(len(scan_ts), dtype=np.int8)

    et_l, sd_l, sl_l, tp_l, tr_l, ex_l, ok_l, ref_l = [], [], [], [], [], [], [], []
    exp_ms = int(exp_min) * 60000

    for k in range(len(scan_ts)):
        im = jm[k]
        if im < lb_m15:
            continue
        bl = rmax[im]
        slv = rmin[im]
        op = scan_o[k]
        if not (np.isfinite(bl) and np.isfinite(slv) and op > 0.0):
            continue
        at = m5_atr[ja[k]] if ja[k] >= 0 else 0.0
        if mode_atr == 1 and at <= 0.0:
            continue

        # Minimum distance check (price must be below buyLvl / above sellLvl)
        md = (op * min_dist_val / 100.0) if mode_atr == 0 else (min_dist_val * at)
        sld = (bl * sl_val / 100.0) if mode_atr == 0 else (sl_val * at)
        # Cost physics floor: SL >= $2.50 (15x median spread)
        if sld < 2.50:
            continue

        if bl >= op + md and (trend_mode == 0 or tdir[k] == 1):
            tpd = (bl * tp_val / 100.0) if (tp_val > 0.0 and mode_atr == 0) else (tp_val * at if tp_val > 0.0 else 0.0)
            et_l.append(scan_ts[k])
            sd_l.append(1)
            sl_l.append(-sld)
            tp_l.append(bl + tpd if tpd > 0.0 else 0.0)
            tr_l.append(bl)
            ex_l.append(scan_ts[k] + exp_ms)
            ok_l.append(1)
            ref_l.append(bl)

        sld_s = (slv * sl_val / 100.0) if mode_atr == 0 else (sl_val * at)
        if sld_s >= 2.50 and slv <= op - md and (trend_mode == 0 or tdir[k] == -1):
            tpd_s = (slv * tp_val / 100.0) if (tp_val > 0.0 and mode_atr == 0) else (tp_val * at if tp_val > 0.0 else 0.0)
            et_l.append(scan_ts[k])
            sd_l.append(-1)
            sl_l.append(-sld_s)
            tp_l.append(slv - tpd_s if tpd_s > 0.0 else 0.0)
            tr_l.append(slv)
            ex_l.append(scan_ts[k] + exp_ms)
            ok_l.append(1)
            ref_l.append(slv)

    return dict(
        entry_ts=np.array(et_l, dtype=np.int64),
        side=np.array(sd_l, dtype=np.int8),
        sl=np.array(sl_l, dtype=np.float64),
        tp=np.array(tp_l, dtype=np.float64),
        trig=np.array(tr_l, dtype=np.float64),
        expire_ts=np.array(ex_l, dtype=np.int64),
        ord_kind=np.array(ok_l, dtype=np.int8),
        max_hold_ms=np.full(len(et_l), 10 * DAY, dtype=np.int64),
        ref=np.array(ref_l, dtype=np.float64),
    )


# ==============================================================================
# PART 1B: COMBO REAPER BRANCH 0 + SHORTER PIVOT TIERS EVENT GENERATOR
# ==============================================================================
def build_reaper_b0_events(m1, tiers, sl_mult_b0=0.6, tp_mult_b0=1.25):
    """Build causal hourly-scan pending-stop events for Reaper Branch 0 + custom shorter tiers.
    tiers: list of (name, is_buy, p30, min_age, piv_win, max_look, denom, sl_pts, tp_pts, exp_hrs)
    """
    m1_ts = m1["ts"].astype(np.int64)
    m1_o = m1["o"].astype(np.float64)
    m1_h = m1["h"].astype(np.float64)
    m1_l = m1["l"].astype(np.float64)
    dom_hi, dom_lo = compute_left_dom(m1_h, m1_l)

    # Scan on every H1 boundary (minute == 0, causal NoAllowedMin — proved superior in Phase 6!)
    mins = (m1_ts // 60000) % 60
    scan_idx = np.flatnonzero(mins == 0).astype(np.int32)
    scan_ts = m1_ts[scan_idx]

    per_tier = {}
    for (nm, is_buy, p30, min_age, piv_win, max_look, denom, sl_pts, tp_pts, exp_hrs) in tiers:
        cpx, crat = scan_reaper_levels(
            m1_ts, m1_o, m1_h, m1_l, dom_hi, dom_lo,
            scan_idx, is_buy, p30, min_age, piv_win, max_look, denom,
        )
        sd = 1 if is_buy == 1 else -1
        exp_ms = int(exp_hrs) * HOUR
        et_l, sd_l, sl_l, tp_l, tr_l, ex_l, ok_l, ref_l = [], [], [], [], [], [], [], []
        last_px = -1.0
        for si in range(len(scan_idx)):
            px = cpx[si]
            if px <= 0.0:
                continue
            # Deduplicate identical pivot level on consecutive H1 scans
            if abs(px - last_px) < 0.25:
                continue
            last_px = px
            rat = crat[si]
            sld = sl_pts * sl_mult_b0 * rat
            tpd = tp_pts * tp_mult_b0 * rat
            if sld < 2.50:
                continue
            et_l.append(scan_ts[si])
            sd_l.append(sd)
            sl_l.append(-sld)
            tp_l.append(px + sd * tpd)
            tr_l.append(px)
            ex_l.append(scan_ts[si] + exp_ms)
            ok_l.append(1)
            ref_l.append(px)
        per_tier[nm] = dict(
            entry_ts=np.array(et_l, dtype=np.int64),
            side=np.array(sd_l, dtype=np.int8),
            sl=np.array(sl_l, dtype=np.float64),
            tp=np.array(tp_l, dtype=np.float64),
            trig=np.array(tr_l, dtype=np.float64),
            expire_ts=np.array(ex_l, dtype=np.int64),
            ord_kind=np.array(ok_l, dtype=np.int8),
            max_hold_ms=np.full(len(et_l), 10 * DAY, dtype=np.int64),
            ref=np.array(ref_l, dtype=np.float64),
        )
    return per_tier


# ==============================================================================
# PART 1C: TITAN D1 (PDH/PDL) & G-HOST (H1 STRICT SWING PIVOT) CORE ENTRIES
# ==============================================================================
def build_titan_d1_events(ctx, sl_pct=0.20, tp_r=10.0, off_pct=0.04):
    """Titan D1 core entry: Previous closed UTC D1 High/Low breakout (1 per side per day),
    redesigned with % price SL/TP instead of $4 SL / $0.8 trail."""
    d1 = ctx["d1"]
    td = d1["ts"].astype(np.int64)
    hd = d1["h"].astype(np.float64)
    ld = d1["l"].astype(np.float64)
    cd = d1["c"].astype(np.float64)
    et_l, sd_l, sl_l, tp_l, tr_l, ex_l, ok_l, ref_l = [], [], [], [], [], [], [], []
    for i in range(1, len(td) - 1):
        day_start = td[i] + DAY
        day_end = day_start + DAY - HOUR
        pdh = hd[i]
        pdl = ld[i]
        ref_c = cd[i]
        off = ref_c * off_pct / 100.0
        sld = max(2.50, ref_c * sl_pct / 100.0)
        # Buy stop at PDH + off
        btrig = pdh + off
        et_l.append(day_start); sd_l.append(1); sl_l.append(-sld); tp_l.append(-tp_r)
        tr_l.append(btrig); ex_l.append(day_end); ok_l.append(1); ref_l.append(btrig)
        # Sell stop at PDL - off
        strig = pdl - off
        et_l.append(day_start); sd_l.append(-1); sl_l.append(-sld); tp_l.append(-tp_r)
        tr_l.append(strig); ex_l.append(day_end); ok_l.append(1); ref_l.append(strig)
    return dict(
        entry_ts=np.array(et_l, dtype=np.int64),
        side=np.array(sd_l, dtype=np.int8),
        sl=np.array(sl_l, dtype=np.float64),
        tp=np.array(tp_l, dtype=np.float64),
        trig=np.array(tr_l, dtype=np.float64),
        expire_ts=np.array(ex_l, dtype=np.int64),
        ord_kind=np.array(ok_l, dtype=np.int8),
        max_hold_ms=np.full(len(et_l), 7 * DAY, dtype=np.int64),
        ref=np.array(ref_l, dtype=np.float64),
    )


def build_ghost_h1_events(ctx, n_older=12, n_newer=6, sl_pct=0.25, tp_r=8.0, exp_hrs=48):
    """G-Host H1 strict swing pivot core entry with anti-repeat memory (NO $0.8 trail!)."""
    h1 = ctx["h1"]
    t1 = h1["ts"].astype(np.int64)
    h = h1["h"].astype(np.float64)
    l = h1["l"].astype(np.float64)
    c = h1["c"].astype(np.float64)
    n = len(t1)
    et_l, sd_l, sl_l, tp_l, tr_l, ex_l, ok_l, ref_l = [], [], [], [], [], [], [], []
    # Causal pivot at bar p is only confirmed once bar p + n_newer has closed (at t1[p + n_newer] + HOUR)
    for p in range(n_older, n - n_newer - 1):
        conf_idx = p + n_newer
        conf_ts = t1[conf_idx] + HOUR
        cur_c = c[conf_idx]
        sld = max(2.50, cur_c * sl_pct / 100.0)
        # Strict swing high
        if h[p] > np.max(h[p - n_older:p]) and h[p] > np.max(h[p + 1:p + n_newer + 1]):
            if h[p] > cur_c * 1.0004:
                et_l.append(conf_ts); sd_l.append(1); sl_l.append(-sld); tp_l.append(-tp_r)
                tr_l.append(h[p]); ex_l.append(conf_ts + exp_hrs * HOUR); ok_l.append(1); ref_l.append(h[p])
        # Strict swing low
        if l[p] < np.min(l[p - n_older:p]) and l[p] < np.min(l[p + 1:p + n_newer + 1]):
            if l[p] < cur_c * 0.9996:
                et_l.append(conf_ts); sd_l.append(-1); sl_l.append(-sld); tp_l.append(-tp_r)
                tr_l.append(l[p]); ex_l.append(conf_ts + exp_hrs * HOUR); ok_l.append(1); ref_l.append(l[p])
    return dict(
        entry_ts=np.array(et_l, dtype=np.int64),
        side=np.array(sd_l, dtype=np.int8),
        sl=np.array(sl_l, dtype=np.float64),
        tp=np.array(tp_l, dtype=np.float64),
        trig=np.array(tr_l, dtype=np.float64),
        expire_ts=np.array(ex_l, dtype=np.int64),
        ord_kind=np.array(ok_l, dtype=np.int8),
        max_hold_ms=np.full(len(et_l), 7 * DAY, dtype=np.int64),
        ref=np.array(ref_l, dtype=np.float64),
    )


def main():
    t0 = time.time()
    lines = []
    def log(s=""):
        lines.append(s)
        print(s, flush=True)

    log("=" * 150)
    log("PHASE 9 — AXIS 1: GOLD BEAVER 5.58 HIGH-RR EXCAVATION (STRICT IS 2021-2024 RANKING, XAUUSD REAL TICKS 2021-2026)")
    log("=" * 150)

    ctx = build_xau_contexts()
    tick_cache = {("XAUUSD", yr): load_year_ticks_contig("XAUUSD", yr) for yr in YEARS}
    bar_m15 = ctx["bar_ctx_m15"]
    bar_h1 = ctx["bar_ctx_h1"]
    saved = {}

    # ------------------------------------------------------------------
    # PART 1A: CORE CHANNEL HIGH-RR AUDIT + EXIT LAB E1..E6
    # ------------------------------------------------------------------
    log("\n=== 1A-1. GOLD BEAVER CORE HIGH-RR CHANNELS — EXIT LAB & LATENCY AUDIT ===")
    gb_be = exit_cfg(be_arm_pct=0.1125, be_lock_pct=0.0225)
    core_specs = [
        ("Ch_V2_B_750_010_200", 750, 0.10, 2.00, 0.05, 2500),
        ("Ch_V3_B_750_030_200", 750, 0.30, 2.00, 0.05, 2500),
        ("Ch_V3_A_1500_085_400", 1500, 0.85, 4.00, 0.05, 5000),
        ("Ch_V3_C_150_025_100", 150, 0.25, 1.00, 0.05, 1200),
        ("Ch_M19_3000_060_600", 3000, 0.60, 6.00, 0.05, 10000),
    ]
    for nm, lb, slp, tpp, md, expm in core_specs:
        ev = build_core_channel_events(ctx, lb, slp, tpp, md, expm, mode_atr=0, trend_mode=0)
        for lbl, ec, cm, dms in [
            ("GB_BE_1x",    gb_be, 1.0, 0),
            ("GB_BE_2x",    gb_be, 2.0, 0),
            ("GB_BE_100ms", gb_be, 1.0, 100),
            ("E1_NoBE_1x",  exit_cfg(), 1.0, 0),
            ("E1_NoBE_2x",  exit_cfg(), 2.0, 0),
        ]:
            tr = sim_events_p9(ev, "XAUUSD", cost_mult=cm, exit_spec=ec, max_pos=2,
                               cooldown_ms=4 * HOUR, bar_ctx=bar_m15, tick_cache=tick_cache)
            log("  " + fmt_convex_row(f"{nm}_{lbl}", tr))
            if lbl == "GB_BE_1x":
                saved[nm + "_GB_BE"] = tr

    # Full Exit Lab E1..E6 on Ch_V3_B_750_030_200 & Ch_V2_B_750_010_200
    log("\n=== 1A-2. EXIT LAB MATRIX (E1..E6) ON Ch_V3_B_750 (SL 0.30%) & Ch_V2_B_750 (SL 0.15%) ===")
    for nm, lb, slp in [("V3B_750_sl030", 750, 0.30), ("V2B_750_sl015", 750, 0.15)]:
        ev = build_core_channel_events(ctx, lb, slp, 0.0, 0.05, 2500, mode_atr=0, trend_mode=0)
        for enam, ec in EXIT_LAB_PRESETS.items():
            tr1 = sim_events_p9(ev, "XAUUSD", cost_mult=1.0, exit_spec=ec, max_pos=2,
                                cooldown_ms=4 * HOUR, bar_ctx=bar_m15, tick_cache=tick_cache)
            tr2 = sim_events_p9(ev, "XAUUSD", cost_mult=2.0, exit_spec=ec, max_pos=2,
                                cooldown_ms=4 * HOUR, bar_ctx=bar_m15, tick_cache=tick_cache)
            m1 = convex_metrics(tr1); m2 = convex_metrics(tr2)
            log("  " + fmt_convex_row(f"{nm}_{enam}", tr1) + f" | S2x={m2['net_r']:+6.1f}(PF{m2['pf']:.2f},IS{m2['is_net']:+.0f})")

    # Multi-Lookback Tight-SL Breakout Matrix (ranked strictly on IS 2021-2024)
    log("\n=== 1A-3. MULTI-LOOKBACK TIGHT-SL BREAKOUT MATRIX (IS-RANKED) ===")
    matrix_rows = []
    for mode_atr, mode_lbl, sl_list in [
        (0, "PCT", [0.15, 0.25, 0.35]),
        (1, "ATR", [0.15, 0.22, 0.30]),
    ]:
        for lb in (150, 300, 500, 750, 1500):
            for slv in sl_list:
                for tm in (0, 1, 2):  # 0=all, 1=H4 trend, 2=Dual H4+D1
                    ev = build_core_channel_events(ctx, lb, slv, 0.0, 0.05, min(lb * 4, 5000),
                                                   mode_atr=mode_atr, trend_mode=tm)
                    for enam in ("E1_TP8", "E2_BE12_TP10", "E3_Lad_Ch35", "E4_P30@25_Ch"):
                        ec = EXIT_LAB_PRESETS[enam]
                        tr1 = sim_events_p9(ev, "XAUUSD", cost_mult=1.0, exit_spec=ec, max_pos=2,
                                            cooldown_ms=2 * HOUR, bar_ctx=bar_m15, tick_cache=tick_cache)
                        m1 = convex_metrics(tr1)
                        if m1["is_n"] >= 80 and m1["is_net"] > 15.0:
                            score = m1["is_net"] * min(m1["is_pf"], 3.0) / max(m1["maxdd_r"], 5.0)
                            matrix_rows.append((score, f"MLB_{mode_lbl}_lb{lb}_sl{slv:.2f}_T{tm}_{enam}",
                                                (mode_atr, lb, slv, tm, enam), tr1, m1))
    matrix_rows.sort(key=lambda x: x[0], reverse=True)
    log(f"  Tested grid; {len(matrix_rows)} configs passed IS pre-filter (is_n>=80, is_net>15). Top 15 by IS score:")
    for sc, nm, params, tr1, m1 in matrix_rows[:15]:
        mode_atr, lb, slv, tm, enam = params
        ev = build_core_channel_events(ctx, lb, slv, 0.0, 0.05, min(lb * 4, 5000),
                                       mode_atr=mode_atr, trend_mode=tm)
        tr2 = sim_events_p9(ev, "XAUUSD", cost_mult=2.0, exit_spec=EXIT_LAB_PRESETS[enam], max_pos=2,
                            cooldown_ms=2 * HOUR, bar_ctx=bar_m15, tick_cache=tick_cache)
        m2 = convex_metrics(tr2)
        log("  " + fmt_convex_row(nm, tr1) + f" | S2x={m2['net_r']:+6.1f}(PF{m2['pf']:.2f},PosY{m2['pos_years']}/6)")
        saved[nm] = (tr1, tr2, params)

    # Test Multi-Lookback High-Frequency Sniper Portfolio (combining top distinct lookbacks 150+300+750+1500)
    log("\n=== 1A-4. MULTI-LOOKBACK HIGH-FREQ SNIPER PORTFOLIO (150 + 300 + 750 + 1500) ===")
    for enam, ec in [
        ("E1_TP8", EXIT_LAB_PRESETS["E1_TP8"]),
        ("E2_BE12_TP10", EXIT_LAB_PRESETS["E2_BE12_TP10"]),
        ("E3_Lad_Ch35", EXIT_LAB_PRESETS["E3_Lad_Ch35"]),
        ("E4_P30@25_Ch", EXIT_LAB_PRESETS["E4_P30@25_Ch"]),
        ("E6_Pyr_Ch30", EXIT_LAB_PRESETS["E6_Pyr_Ch30"]),
    ]:
        for tm in (0, 2):
            d1x, d2x = {}, {}
            for lb, slv in [(150, 0.25), (300, 0.25), (750, 0.30), (1500, 0.35)]:
                ev = build_core_channel_events(ctx, lb, slv, 0.0, 0.05, min(lb * 4, 5000), mode_atr=0, trend_mode=tm)
                d1x[f"lb{lb}"] = sim_events_p9(ev, "XAUUSD", cost_mult=1.0, exit_spec=ec, max_pos=1,
                                               cooldown_ms=2 * HOUR, bar_ctx=bar_m15, tick_cache=tick_cache)
                d2x[f"lb{lb}"] = sim_events_p9(ev, "XAUUSD", cost_mult=2.0, exit_spec=ec, max_pos=1,
                                               cooldown_ms=2 * HOUR, bar_ctx=bar_m15, tick_cache=tick_cache)
            p1 = simulate_multi_portfolio(d1x, cap=4.0)["trades"]
            p2 = simulate_multi_portfolio(d2x, cap=4.0)["trades"]
            m2 = convex_metrics(p2)
            pnm = f"MLB4_T{tm}_{enam}"
            log("  " + fmt_convex_row(pnm, p1) + f" | S2x={m2['net_r']:+6.1f}(PF{m2['pf']:.2f},PosY{m2['pos_years']}/6)")
            saved[pnm] = (p1, p2)

    # ------------------------------------------------------------------
    # PART 1B: COMBO REAPER BRANCH 0 + SHORTER PIVOT TIERS
    # ------------------------------------------------------------------
    log("\n=== 1B. COMBO REAPER BRANCH 0 (GRP 2/3/4) + SHORTER PIVOT TIERS + EXIT LAB ===")
    m1 = load_tf_bars("XAUUSD", "M1")
    reaper_tiers = [
        # Original Branch 0 High-RR Groups 2, 3, 4 (NoAllowedMin hourly scan)
        ("B0_G2_S", 0, 0.73, 4254, 22307, 301470, 2005.0, 10.0, 41.0, 480),
        ("B0_G2_B", 1, 1.70, 3684, 27548, 150264, 2005.0, 10.0, 41.0, 480),
        ("B0_G3_S", 0, 1.20, 2854, 12639,  74520, 2005.0,  7.0, 33.0, 432),
        ("B0_G3_B", 1, 1.30, 2908, 10502,  66240, 2005.0,  7.0, 33.0, 432),
        ("B0_G4_S", 0, 1.00, 1861,  3808,  49125, 1600.0,  8.0, 49.0, 192),
        ("B0_G4_B", 1, 0.40, 1879,  3526,  16926, 1600.0,  8.0, 49.0, 192),
        # New Shorter-Horizon Pivot Tiers to raise frequency to >= 1.0/day!
        ("B0_S1_S", 0, 0.60,  720,  1440,  20000, 1800.0,  8.0, 48.0,  72),
        ("B0_S1_B", 1, 0.60,  720,  1440,  20000, 1800.0,  8.0, 48.0,  72),
        ("B0_S2_S", 0, 0.40,  360,   720,  10000, 1800.0,  7.0, 42.0,  48),
        ("B0_S2_B", 1, 0.40,  360,   720,  10000, 1800.0,  7.0, 42.0,  48),
    ]
    rp_evs = build_reaper_b0_events(m1, reaper_tiers)

    for grp_lbl, keys in [
        ("ReaperB0_G234", ["B0_G2_S", "B0_G2_B", "B0_G3_S", "B0_G3_B", "B0_G4_S", "B0_G4_B"]),
        ("ReaperB0_Short", ["B0_S1_S", "B0_S1_B", "B0_S2_S", "B0_S2_B"]),
        ("ReaperB0_All5T", [t[0] for t in reaper_tiers]),
    ]:
        for enam, ec in [
            ("E1_OrigTP",    exit_cfg()),
            ("E2_BE12_TP10", EXIT_LAB_PRESETS["E2_BE12_TP10"]),
            ("E3_Lad_Ch35",  EXIT_LAB_PRESETS["E3_Lad_Ch35"]),
            ("E4_P30@25_Ch", EXIT_LAB_PRESETS["E4_P30@25_Ch"]),
        ]:
            d1x, d2x = {}, {}
            for k in keys:
                d1x[k] = sim_events_p9(rp_evs[k], "XAUUSD", cost_mult=1.0, exit_spec=ec, max_pos=1,
                                       cooldown_ms=2 * HOUR, bar_ctx=bar_m15, tick_cache=tick_cache)
                d2x[k] = sim_events_p9(rp_evs[k], "XAUUSD", cost_mult=2.0, exit_spec=ec, max_pos=1,
                                       cooldown_ms=2 * HOUR, bar_ctx=bar_m15, tick_cache=tick_cache)
            p1 = simulate_multi_portfolio(d1x, cap=4.0)["trades"]
            p2 = simulate_multi_portfolio(d2x, cap=4.0)["trades"]
            m2 = convex_metrics(p2)
            rnm = f"{grp_lbl}_{enam}"
            log("  " + fmt_convex_row(rnm, p1) + f" | S2x={m2['net_r']:+6.1f}(PF{m2['pf']:.2f},22:{m2['years'][2022]['net']:+.0f},PosY{m2['pos_years']}/6)")
            saved[rnm] = (p1, p2)

    # ------------------------------------------------------------------
    # PART 1C: TITAN D1 & G-HOST CORE ENTRY REDESIGN (NO $0.8 TRAIL!)
    # ------------------------------------------------------------------
    log("\n=== 1C. TITAN D1 & G-HOST H1 CORE ENTRY REDESIGN (TIGHT % SL + EXIT LAB) ===")
    for slp in (0.15, 0.25):
        ev_td = build_titan_d1_events(ctx, sl_pct=slp, tp_r=10.0)
        for enam in ("E1_TP8", "E2_BE12_TP10", "E3_Lad_Ch35", "E4_P30@25_Ch"):
            tr1 = sim_events_p9(ev_td, "XAUUSD", cost_mult=1.0, exit_spec=EXIT_LAB_PRESETS[enam], max_pos=2,
                                bar_ctx=bar_m15, tick_cache=tick_cache)
            tr2 = sim_events_p9(ev_td, "XAUUSD", cost_mult=2.0, exit_spec=EXIT_LAB_PRESETS[enam], max_pos=2,
                                bar_ctx=bar_m15, tick_cache=tick_cache)
            m2 = convex_metrics(tr2)
            log("  " + fmt_convex_row(f"TitanD1_sl{slp:.2f}_{enam}", tr1) + f" | S2x={m2['net_r']:+6.1f}(PF{m2['pf']:.2f})")

    for n_old, n_new, slp in [(12, 6, 0.25), (18, 10, 0.25), (24, 12, 0.30)]:
        ev_gh = build_ghost_h1_events(ctx, n_older=n_old, n_newer=n_new, sl_pct=slp, tp_r=8.0)
        for enam in ("E1_TP8", "E2_BE12_TP10", "E3_Lad_Ch35", "E4_P30@25_Ch"):
            tr1 = sim_events_p9(ev_gh, "XAUUSD", cost_mult=1.0, exit_spec=EXIT_LAB_PRESETS[enam], max_pos=2,
                                cooldown_ms=2 * HOUR, bar_ctx=bar_m15, tick_cache=tick_cache)
            tr2 = sim_events_p9(ev_gh, "XAUUSD", cost_mult=2.0, exit_spec=EXIT_LAB_PRESETS[enam], max_pos=2,
                                cooldown_ms=2 * HOUR, bar_ctx=bar_m15, tick_cache=tick_cache)
            m2 = convex_metrics(tr2)
            gnm = f"GHostH1_{n_old}_{n_new}_sl{slp:.2f}_{enam}"
            log("  " + fmt_convex_row(gnm, tr1) + f" | S2x={m2['net_r']:+6.1f}(PF{m2['pf']:.2f},PosY{m2['pos_years']}/6)")
            saved[gnm] = (tr1, tr2)

    log(f"\n[Axis 1 completed in {time.time() - t0:.1f}s]")
    with open(os.path.join(P9_RES, "p9_axis1_beaver_highrr.txt"), "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    with open(os.path.join(P9_RES, "p9_axis1_beaver_highrr.pkl"), "wb") as f:
        pickle.dump(saved, f)


if __name__ == "__main__":
    main()
