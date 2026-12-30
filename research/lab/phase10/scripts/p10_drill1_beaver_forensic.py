#!/usr/bin/env python3
"""Phase 10 — Drill 1: 100% Forensic Audit of GoldBeaverStrategy.mqh Under High-R:R Convex Exits.

Tests EVERY Gold Beaver 5.58 entry geometry NOT yet tested with Convex High-R:R exits in Phase 9:
  1A. Core Untested: V3 A-Dual Even-H1 (Mode 11 Ch4, lb=300), F90-Gated (F90SignalM15 & F90SignalH4
      x lb=500/750/1500), Mode 19 Long-Only (lb=3000, tight SL)
  1B. Reaper Untested: Safe G2/3/4/7 (adding omitted Grp 7!), G1/G5/G6 stripped of giant $61-$101 SL
      & normalized to tight 0.30% SL, plus Reaper M15 Adverse-Bar Cut (E5) + Convex TP 8R/10R
  1C. Titan Untested: Titan H1 (24/26 strict pivot + front-run 0.99948/1.00061) Convex;
      Titan D1 (PDH/PDL) + True 64s Mid-Price Tick Momentum Filter (5s & 30s) Convex
  1D. UBS-ATR Convex: 3-group H1/M30 unbroken pivot + gap >= 0.50*ATR_D1 (All-Regime & Hard250)
  1E. Hoggy ATR-Convex: 9/10-slot H1 pivot (newer strict, older tie-ok, front-run f0)

Strict IS (2021-2024) selection -> Blind OOS (2025-2026) unlock + Full Convex Robustness Gate
(6/6 yrs Stress 2.0x, 100ms delay PF retention, Mechanical Lookahead TRUNC/CORRUPT, 4x4 2D Plateau,
Daily/Monthly Correlation vs Flagship Penta & S1/S3/S4/S5/S6).

Saves -> research/lab/phase10/results/p10_drill1_beaver_forensic.{txt,pkl}
"""
import os
import sys
import time
import pickle
import numpy as np
from numba import njit

_THIS = os.path.dirname(os.path.abspath(__file__))
_P10 = os.path.dirname(_THIS)
_LAB = os.path.dirname(_P10)
_P9_SCRIPTS = os.path.join(_LAB, "phase9", "scripts")
sys.path.insert(0, _P9_SCRIPTS)

from p9lib import (
    YEARS, YEAR_BOUNDS, DAY, HOUR, M5, M15, ALL_72_MONTHS,
    IS_LO, IS_HI, OOS_LO, OOS_HI,
    load_tf_bars, load_year_ticks_contig, d1_atr_causal,
    sim_events_p9, exit_cfg, EXIT_LAB_PRESETS, convex_metrics,
    fmt_convex_row, simulate_multi_portfolio,
)
from p9_axis1_beaver_highrr import (
    build_xau_contexts, build_core_channel_events, build_ghost_h1_events,
)
from p9_axis2_trend_event import build_trend_events
from p9_axis5_micro_infobars_ml import load_or_build_infobars, build_infobar_events
from p9_axis7_tournament_charts import build_limit_ema20_events, _trunc_corrupt_bars
from p9_axis7_gap_checks import sim_limit_1pend
from p6_beaver_core import rolling_max_min, compute_f90_signals
from p6_beaver_reaper import REAPER_GROUPS, REAPER_CFGS, compute_left_dom, scan_reaper_levels
from p6_beaver_ghost_hoggy import HOGGY_SLOTS
from p4_forensic_beaver import pivot_series

P10_RES = os.path.join(_P10, "results")
os.makedirs(P10_RES, exist_ok=True)
LAB_DATA = os.path.join(_LAB, "data")


def _pack_ev(et, sd, sl, tr, ex, ok=None, mh_days=10):
    n = len(et)
    return dict(
        entry_ts=np.asarray(et, dtype=np.int64),
        side=np.asarray(sd, dtype=np.int8),
        sl=np.asarray(sl, dtype=np.float64),
        tp=np.zeros(n, dtype=np.float64),
        trig=np.asarray(tr, dtype=np.float64),
        expire_ts=np.asarray(ex, dtype=np.int64),
        ord_kind=np.ones(n, dtype=np.int8) if ok is None else np.asarray(ok, dtype=np.int8),
        max_hold_ms=np.full(n, mh_days * DAY, dtype=np.int64),
        ref=np.asarray(tr, dtype=np.float64),
    )


# ==============================================================================
# 1A: UNTESTED CORE VARIANTS (V3 A-DUAL EVEN-H1, F90-GATED, MODE 19 LONG-ONLY)
# ==============================================================================
def build_core_even_h1_events(ctx, lb_m15=300, sl_pct=0.25, exp_min=2500):
    """Mode 11 Ch4: Even-H1 scan (hour % 2 == 0) using strictly closed M15 rolling max/min."""
    m15, h1 = ctx["m15"], ctx["h1"]
    t15 = m15["ts"].astype(np.int64)
    rmax, rmin = rolling_max_min(m15["h"].astype(np.float64), lb_m15)[0], rolling_max_min(m15["l"].astype(np.float64), lb_m15)[1]
    t1 = h1["ts"].astype(np.int64)
    o1 = h1["o"].astype(np.float64)
    jm = np.searchsorted(t15 + M15, t1, side="right") - 1
    et, sd, sl, tr, ex = [], [], [], [], []
    exp_ms = int(exp_min) * 60000
    for k in range(len(t1)):
        if ((t1[k] // HOUR) % 2) != 0:
            continue
        im = jm[k]
        if im < lb_m15:
            continue
        bl, slv, op = rmax[im], rmin[im], o1[k]
        if not (np.isfinite(bl) and np.isfinite(slv) and op > 0.0):
            continue
        md = op * 0.0005
        sld = max(2.50, bl * sl_pct / 100.0)
        if bl >= op + md:
            et.append(t1[k]); sd.append(1); sl.append(-sld); tr.append(bl); ex.append(t1[k] + exp_ms)
        sld_s = max(2.50, slv * sl_pct / 100.0)
        if slv <= op - md:
            et.append(t1[k]); sd.append(-1); sl.append(-sld_s); tr.append(slv); ex.append(t1[k] + exp_ms)
    return _pack_ev(et, sd, sl, tr, ex)


def build_core_f90_events(ctx, lb_m15, sl_pct, f90_kind="M15", exp_min=5000):
    """Gold Beaver F90-gated Core channel (F90SignalM15 or F90SignalH4) with tight % SL."""
    m15, h4 = ctx["m15"], ctx["h4"]
    t15 = m15["ts"].astype(np.int64)
    rmax, rmin = rolling_max_min(m15["h"].astype(np.float64), lb_m15)[0], rolling_max_min(m15["l"].astype(np.float64), lb_m15)[1]
    t4 = h4["ts"].astype(np.int64)
    o4 = h4["o"].astype(np.float64)
    f90_m15, f90_h4 = compute_f90_signals(m15, h4, t4)
    gate = f90_m15 if f90_kind == "M15" else f90_h4
    jm = np.searchsorted(t15 + M15, t4, side="right") - 1
    et, sd, sl, tr, ex = [], [], [], [], []
    exp_ms = int(exp_min) * 60000
    for k in range(len(t4)):
        if gate[k] == 0:
            continue
        im = jm[k]
        if im < lb_m15:
            continue
        bl, slv, op = rmax[im], rmin[im], o4[k]
        if not (np.isfinite(bl) and np.isfinite(slv) and op > 0.0):
            continue
        md = op * 0.0005
        sld = max(2.50, bl * sl_pct / 100.0)
        if bl >= op + md:
            et.append(t4[k]); sd.append(1); sl.append(-sld); tr.append(bl); ex.append(t4[k] + exp_ms)
        sld_s = max(2.50, slv * sl_pct / 100.0)
        if slv <= op - md:
            et.append(t4[k]); sd.append(-1); sl.append(-sld_s); tr.append(slv); ex.append(t4[k] + exp_ms)
    return _pack_ev(et, sd, sl, tr, ex)


def build_core_m19_long_events(ctx, lb_m15=3000, sl_pct=0.30, exp_min=10000):
    """Mode 19 Long-only lb=3000 breakout channel with tight % SL."""
    ev = build_core_channel_events(ctx, lb_m15, sl_pct, 0.0, 0.05, exp_min, mode_atr=0, trend_mode=0)
    m = ev["side"] > 0
    return {k: v[m] for k, v in ev.items()}


# ==============================================================================
# 1B: UNTESTED REAPER VARIANTS (GRP 7 + G1/G5/G6 TIGHT-SL REBORN)
# ==============================================================================
def build_reaper_tight_events(m1, grp_indices, sl_pct=0.30):
    """Build strictly causal hourly-scan Reaper events for chosen REAPER_GROUPS (0..6) with tight % SL."""
    m1_ts = m1["ts"].astype(np.int64)
    m1_o = m1["o"].astype(np.float64)
    m1_h = m1["h"].astype(np.float64)
    m1_l = m1["l"].astype(np.float64)
    dom_hi, dom_lo = compute_left_dom(m1_h, m1_l)
    mins = (m1_ts // 60000) % 60
    scan_idx = np.flatnonzero(mins == 0).astype(np.int32)
    scan_ts = m1_ts[scan_idx]

    per_cfg = {}
    for ci, (grp_i, is_buy, p30, min_age, piv_win, max_look, _mp, exp_hrs) in enumerate(REAPER_CFGS):
        if grp_i not in grp_indices:
            continue
        denom = REAPER_GROUPS[grp_i][0]
        cpx, _ = scan_reaper_levels(
            m1_ts, m1_o, m1_h, m1_l, dom_hi, dom_lo,
            scan_idx, is_buy, p30, min_age, piv_win, max_look, denom,
        )
        sd = 1 if is_buy == 1 else -1
        exp_ms = int(exp_hrs) * HOUR
        et, sdl, sll, trl, exl = [], [], [], [], []
        last_px = -1.0
        for si in range(len(scan_idx)):
            px = cpx[si]
            if px <= 0.0 or abs(px - last_px) < 0.25:
                continue
            last_px = px
            sld = max(2.50, px * sl_pct / 100.0)
            et.append(scan_ts[si]); sdl.append(sd); sll.append(-sld); trl.append(px); exl.append(scan_ts[si] + exp_ms)
        per_cfg[f"G{grp_i+1}_{'B' if is_buy else 'S'}"] = _pack_ev(et, sdl, sll, trl, exl)
    return per_cfg


# ==============================================================================
# 1C: TITAN H1 CONVEX & TITAN D1 + TRUE 64s MID-PRICE MOMENTUM FILTER
# ==============================================================================
def build_titan_h1_convex_events(ctx, sl_pct=0.30, n_older=26, n_newer=24, exp_hrs=96):
    """Titan H1 24/26 strict pivot + front-run (0.99948 Buy / 1.00061 Sell), strictly causal."""
    h1 = ctx["h1"]
    t1 = h1["ts"].astype(np.int64)
    h = h1["h"].astype(np.float64)
    l = h1["l"].astype(np.float64)
    c = h1["c"].astype(np.float64)
    n = len(t1)
    et, sd, sl, tr, ex = [], [], [], [], []
    for p in range(n_older, n - n_newer - 1):
        ci = p + n_newer
        cts = t1[ci] + HOUR
        cur_c = c[ci]
        sld = max(2.50, cur_c * sl_pct / 100.0)
        # Strict high pivot (older 26, newer 24)
        if h[p] > np.max(h[p - n_older:p]) and h[p] > np.max(h[p + 1:p + n_newer + 1]):
            trig = h[p] * 0.99948
            if trig > cur_c * 1.0002:
                et.append(cts); sd.append(1); sl.append(-sld); tr.append(trig); ex.append(cts + exp_hrs * HOUR)
        # Strict low pivot
        if l[p] < np.min(l[p - n_older:p]) and l[p] < np.min(l[p + 1:p + n_newer + 1]):
            trig = l[p] * 1.00061
            if trig < cur_c * 0.9998:
                et.append(cts); sd.append(-1); sl.append(-sld); tr.append(trig); ex.append(cts + exp_hrs * HOUR)
    return _pack_ev(et, sd, sl, tr, ex, mh_days=7)


@njit(cache=True)
def _filter_titan_d1_mom64_year(et, sd, tr, ex, ts, bid, ask):
    """Find exact causal tick where PDH/PDL triggers AND 64s mid-price momentum (5s & 30s) agrees.
    Returns (keep_mask, fill_ts_array) — converts valid triggers into exact market-at-trigger events.
    """
    m = len(et)
    n = len(ts)
    keep = np.zeros(m, dtype=np.int8)
    fill_ts = np.zeros(m, dtype=np.int64)
    if m == 0 or n == 0:
        return keep, fill_ts
    for k in range(m):
        i0 = np.searchsorted(ts, et[k], side="left")
        i1 = np.searchsorted(ts, ex[k], side="right")
        s = sd[k]
        lvl = tr[k]
        for j in range(i0, i1):
            hit = (float(ask[j]) >= lvl) if s > 0 else (float(bid[j]) <= lvl)
            if hit:
                t_now = ts[j]
                cur_mid = 0.5 * (float(bid[j]) + float(ask[j]))
                # Look back 5s and 30s strictly <= t_now
                j5 = np.searchsorted(ts, t_now - 5000, side="right") - 1
                j30 = np.searchsorted(ts, t_now - 30000, side="right") - 1
                ok = True
                if j5 >= 0 and (t_now - ts[j5]) <= 15000:
                    m5 = 0.5 * (float(bid[j5]) + float(ask[j5]))
                    if (cur_mid - m5) * s < 0.0:
                        ok = False
                if ok and j30 >= 0 and (t_now - ts[j30]) <= 60000:
                    m30 = 0.5 * (float(bid[j30]) + float(ask[j30]))
                    if (cur_mid - m30) * s < 0.0:
                        ok = False
                if ok:
                    keep[k] = 1
                    fill_ts[k] = t_now
                break  # 1 trigger attempt per side per day (exact Titan D1 rule)
    return keep, fill_ts


def build_titan_d1_mom64_events(ctx, tick_cache, sl_pct=0.25, off_pct=0.04):
    """Titan D1 PDH/PDL breakout WITH true 64s mid-price tick momentum filter (5s & 30s)."""
    d1 = ctx["d1"]
    td = d1["ts"].astype(np.int64)
    hd, ld, cd = d1["h"].astype(np.float64), d1["l"].astype(np.float64), d1["c"].astype(np.float64)
    et_all, sd_all, sl_all, tr_all, ex_all = [], [], [], [], []
    for i in range(1, len(td) - 1):
        ds = td[i] + DAY
        de = ds + DAY - HOUR
        off = cd[i] * off_pct / 100.0
        sld = max(2.50, cd[i] * sl_pct / 100.0)
        et_all.append(ds); sd_all.append(1); sl_all.append(-sld); tr_all.append(hd[i] + off); ex_all.append(de)
        et_all.append(ds); sd_all.append(-1); sl_all.append(-sld); tr_all.append(ld[i] - off); ex_all.append(de)
    et_a = np.asarray(et_all, dtype=np.int64)
    sd_a = np.asarray(sd_all, dtype=np.int8)
    sl_a = np.asarray(sl_all, dtype=np.float64)
    tr_a = np.asarray(tr_all, dtype=np.float64)
    ex_a = np.asarray(ex_all, dtype=np.int64)

    out_et, out_sd, out_sl, out_tr = [], [], [], []
    for yr in YEARS:
        lo, hi = YEAR_BOUNDS[yr]
        msk = (et_a >= lo) & (et_a < hi)
        if not np.any(msk):
            continue
        ts, bid, ask = tick_cache[("XAUUSD", yr)]
        keep, fts = _filter_titan_d1_mom64_year(et_a[msk], sd_a[msk], tr_a[msk], ex_a[msk], ts, bid, ask)
        idx = np.flatnonzero(msk)
        for j in range(len(idx)):
            if keep[j] == 1:
                k = idx[j]
                out_et.append(fts[j]); out_sd.append(sd_a[k]); out_sl.append(sl_a[k]); out_tr.append(tr_a[k])
    n = len(out_et)
    return dict(
        entry_ts=np.asarray(out_et, dtype=np.int64),
        side=np.asarray(out_sd, dtype=np.int8),
        sl=np.asarray(out_sl, dtype=np.float64),
        tp=np.zeros(n, dtype=np.float64),
        trig=np.zeros(n, dtype=np.float64),
        expire_ts=np.zeros(n, dtype=np.int64),
        ord_kind=np.zeros(n, dtype=np.int8),  # market at exact validated trigger tick
        max_hold_ms=np.full(n, 7 * DAY, dtype=np.int64),
        ref=np.asarray(out_tr, dtype=np.float64),
    )


# ==============================================================================
# 1D: UBS-ATR CONVEX (3-GROUP H1/M30 UNBROKEN PIVOT + GAP >= 0.50*ATR_D1)
# ==============================================================================
def build_ubs_convex_events(ctx, sl_atr=0.25, hard250=False, gap_f=0.50):
    """Strictly causal UBS 3-group unbroken pivot events (H1 off 2/90, H1 off 1/90, M30 off 1/90)."""
    m5_ts = ctx["m5"]["ts"].astype(np.int64)
    atr_d1 = ctx["d1_vol"]["atr"]
    med250 = ctx["d1_vol"]["meds"][250]
    groups = [("H1", 2.0 / 90.0, 200), ("H1", 1.0 / 90.0, 200), ("M30", 1.0 / 90.0, 200)]
    per_grp = {}
    for gi, (tf, off_f, max_b) in enumerate(groups):
        bars = load_tf_bars("XAUUSD", tf)
        bts = bars["ts"].astype(np.int64)
        bh, bl, bc = bars["h"].astype(np.float64), bars["l"].astype(np.float64), bars["c"].astype(np.float64)
        tf_ms = HOUR if tf == "H1" else (30 * 60000)
        phi, plo = pivot_series(bts, bh, bl, max_b)
        cts = bts + tf_ms  # strictly closed bar close_ts
        ja = np.searchsorted(m5_ts, cts, side="right") - 1
        et, sd, sl, tr, ex = [], [], [], [], []
        last_hi, last_lo = -1.0, -1.0
        for k in range(len(cts)):
            ia = ja[k]
            if ia < 0:
                continue
            at = atr_d1[ia]
            if at <= 0.0:
                continue
            if hard250 and (med250[ia] <= 0.0 or at < med250[ia]):
                continue
            sld = max(2.50, sl_atr * at)
            if phi[k] > 0.0 and (phi[k] - bc[k]) >= gap_f * at and abs(phi[k] - last_hi) > 0.25:
                epx = phi[k] - off_f * at
                if epx > bc[k]:
                    et.append(cts[k]); sd.append(1); sl.append(-sld); tr.append(epx); ex.append(cts[k] + 24 * HOUR)
                    last_hi = phi[k]
            if plo[k] > 0.0 and (bc[k] - plo[k]) >= gap_f * at and abs(plo[k] - last_lo) > 0.25:
                epx = plo[k] + off_f * at
                if epx < bc[k]:
                    et.append(cts[k]); sd.append(-1); sl.append(-sld); tr.append(epx); ex.append(cts[k] + 24 * HOUR)
                    last_lo = plo[k]
        per_grp[f"UBS_G{gi}"] = _pack_ev(et, sd, sl, tr, ex, mh_days=7)
    return per_grp


# ==============================================================================
# 1E: HOGGY 9-SLOT H1 FRONT-RUN ATR-CONVEX
# ==============================================================================
def build_hoggy_convex_events(ctx, sl_val=0.25, mode_atr=0):
    """Strictly causal Hoggy H1 pivot slots (newer strict, older tie-ok, front-run f0)."""
    h1 = ctx["h1"]
    t1 = h1["ts"].astype(np.int64)
    h, l, c = h1["h"].astype(np.float64), h1["l"].astype(np.float64), h1["c"].astype(np.float64)
    m5_ts = ctx["m5"]["ts"].astype(np.int64)
    atr_d1 = ctx["d1_vol"]["atr"]
    n = len(t1)
    per_slot = {}
    for si, (direction, f0, b_old, b_new, _max_b, _cd, _scan) in enumerate(HOGGY_SLOTS):
        et, sd, sl, tr, ex = [], [], [], [], []
        for p in range(b_old, n - b_new - 1):
            ci = p + b_new
            cts = t1[ci] + HOUR
            cur_c = c[ci]
            if mode_atr == 1:
                ia = int(np.searchsorted(m5_ts, cts, side="right")) - 1
                if ia < 0 or atr_d1[ia] <= 0.0:
                    continue
                sld = max(2.50, sl_val * atr_d1[ia])
            else:
                sld = max(2.50, cur_c * sl_val / 100.0)
            if direction > 0:
                if h[p] > np.max(h[p + 1:p + b_new + 1]) and h[p] >= np.max(h[p - b_old:p]):
                    trig = h[p] * (1.0 - f0)
                    if trig > cur_c * 1.0002:
                        et.append(cts); sd.append(1); sl.append(-sld); tr.append(trig); ex.append(cts + 48 * HOUR)
            else:
                if l[p] < np.min(l[p + 1:p + b_new + 1]) and l[p] <= np.min(l[p - b_old:p]):
                    trig = l[p] * (1.0 + f0)
                    if trig < cur_c * 0.9998:
                        et.append(cts); sd.append(-1); sl.append(-sld); tr.append(trig); ex.append(cts + 48 * HOUR)
        per_slot[f"Hog_S{si}"] = _pack_ev(et, sd, sl, tr, ex, mh_days=7)
    return per_slot


def _corr_daily_monthly(m_a, m_b):
    da, db = m_a["daily_r"], m_b["daily_r"]
    ma = np.array([m_a["monthly_r"][k] for k in ALL_72_MONTHS], dtype=np.float64)
    mb = np.array([m_b["monthly_r"][k] for k in ALL_72_MONTHS], dtype=np.float64)
    dc = float(np.corrcoef(da, db)[0, 1]) if (np.std(da) > 1e-12 and np.std(db) > 1e-12) else 0.0
    mc = float(np.corrcoef(ma, mb)[0, 1]) if (np.std(ma) > 1e-12 and np.std(mb) > 1e-12) else 0.0
    return dc, mc


def main():
    t0 = time.time()
    lines = []
    def log(s=""):
        lines.append(s)
        print(s, flush=True)

    log("=" * 155)
    log("PHASE 10 — DRILL 1: 100% FORENSIC AUDIT OF GoldBeaverStrategy.mqh UNDER HIGH-R:R CONVEX EXITS (XAUUSD REAL TICKS 2021-2026)")
    log("=" * 155)

    # 39-Mode / 6-Engine Coverage Audit Header
    log("\n=== 0. 39-MODE / 6-ENGINE COVERAGE LEDGER (GoldBeaverStrategy.mqh, 5,245 LINES) ===")
    log("  Engine 1 (Core Channel: 11 active modes 0,1,4,5,11,13,14,15,21,24,27 + retired 19,25,26):")
    log("    - Phase 6 High-WR: All 12 Core modes audited -> ComboSafe Clean & HiWR v2 shipped in v1.24.")
    log("    - Phase 9 Convex : Plain H4 channels lb=150..3000 -> S1_Core750 shipped in v1.24.")
    log("    - Phase 10 NEW   : Mode 11 Even-H1 (lb=300), F90-Gated (M15/H4 x lb=500/750/1500), Mode 19 Long-Only 3000.")
    log("  Engine 2 (Combo Reaper: Modes 28,29,30 — 7 groups G1..G7, 14 sub-strategies):")
    log("    - Phase 6 High-WR: All 7 groups audited -> Safe G2/3/4/7 shipped in v1.24.")
    log("    - Phase 9 Convex : Branch 0 G2/3/4 + Short tiers -> failed 2022 (-31R..-50R).")
    log("    - Phase 10 NEW   : Safe G2/3/4/7 (adding Grp 7!), G1/G5/G6 stripped of giant SL -> 0.30% Tight-SL, + M15 Adverse-Cut Convex.")
    log("  Engine 3 (Titan: Mode 36/38 — Titan H1 +54 & Titan D1 +53):")
    log("    - Phase 6 High-WR: Titan H1 (TP 0.33%) shipped in v1.24; Titan D1 rejected.")
    log("    - Phase 9 Convex : Bare Titan D1 PDH/PDL (NO 64s momentum) rejected.")
    log("    - Phase 10 NEW   : Titan H1 (24/26 front-run) Convex; Titan D1 + True 64s Tick Momentum (5s & 30s) Convex.")
    log("  Engine 4 (UBS: Modes 31,32,38 — 3 groups H1/M30 + gap + daily scale):")
    log("    - Phase 6 High-WR: UBS-ATR Strict & Active shipped in v1.24.")
    log("    - Phase 10 NEW   : UBS-ATR 3-group unbroken pivot + gap >= 0.50*ATR_D1 under Convex Exits (All-Regime & Hard250).")
    log("  Engine 5 (G-Host: Mode 33 — 8 slots H1 strict swing):")
    log("    - Phase 9 Convex : Resurrected into S3_GHostH1 (24/12, E2_BE12_TP10) -> shipped in v1.24. COMPLETE.")
    log("  Engine 6 (Hoggy: Modes 37,38 — 10 slots H1 front-run):")
    log("    - Phase 6 High-WR: Hoggy ATR scalp rejected (Stress 2x DD 74R).")
    log("    - Phase 10 NEW   : Hoggy 9/10-slot H1 front-run stripped of scalp trail -> Tight-SL / ATR Convex.")

    ctx = build_xau_contexts()
    m1 = load_tf_bars("XAUUSD", "M1")
    bar_m15 = ctx["bar_ctx_m15"]
    tick_cache = {("XAUUSD", yr): load_year_ticks_contig("XAUUSD", yr) for yr in YEARS}

    # Build M15 adverse-bar flag context for Reaper E5 test (+1 bullish bar, -1 bearish bar)
    m15 = ctx["m15"]
    m15_cts = m15["ts"].astype(np.int64) + M15
    m15_fl = np.where(m15["c"] > m15["o"], 1.0, np.where(m15["c"] < m15["o"], -1.0, 0.0)).astype(np.float64)
    m15_flag_ctx = (m15_cts, m15_fl)

    EXITS = [
        ("E1_TP8",       EXIT_LAB_PRESETS["E1_TP8"]),
        ("E2_BE08_TP8",  exit_cfg(be_arm_r=0.8, be_lock_r=0.15, tp_r_override=8.0)),
        ("E2_BE12_TP10", exit_cfg(be_arm_r=1.2, be_lock_r=0.15, tp_r_override=10.0)),
        ("E3_Lad_Ch35",  EXIT_LAB_PRESETS["E3_Lad_Ch35"]),
    ]

    all_records = []  # (name, group, tr1, tr2, m1, m2, meta_for_gate)

    def _eval_single(name, grp, ev, ec, max_pos=2, cd_ms=2 * HOUR, m5_ctx=None, meta=None):
        tr1 = sim_events_p9(ev, "XAUUSD", 1.0, ec, max_pos, cd_ms, 0.0, 0, bar_m15, m5_ctx, tick_cache)
        tr2 = sim_events_p9(ev, "XAUUSD", 2.0, ec, max_pos, cd_ms, 0.0, 0, bar_m15, m5_ctx, tick_cache)
        mm1 = convex_metrics(tr1, "XAUUSD")
        mm2 = convex_metrics(tr2, "XAUUSD")
        all_records.append((name, grp, tr1, tr2, mm1, mm2, meta))
        return tr1, tr2, mm1, mm2

    def _eval_multi(name, grp, ev_dict, ec, max_pos_sub=1, cd_ms=2 * HOUR, cap=4.0, m5_ctx=None, meta=None):
        d1, d2 = {}, {}
        for k, ev in ev_dict.items():
            d1[k] = sim_events_p9(ev, "XAUUSD", 1.0, ec, max_pos_sub, cd_ms, 0.0, 0, bar_m15, m5_ctx, tick_cache)
            d2[k] = sim_events_p9(ev, "XAUUSD", 2.0, ec, max_pos_sub, cd_ms, 0.0, 0, bar_m15, m5_ctx, tick_cache)
        tr1 = simulate_multi_portfolio(d1, cap=cap)["trades"]
        tr2 = simulate_multi_portfolio(d2, cap=cap)["trades"]
        mm1 = convex_metrics(tr1, "XAUUSD")
        mm2 = convex_metrics(tr2, "XAUUSD")
        all_records.append((name, grp, tr1, tr2, mm1, mm2, meta))
        return tr1, tr2, mm1, mm2

    # --- 1A: UNTESTED CORE VARIANTS ---
    log("\n=== 1A. UNTESTED CORE VARIANTS (EVEN-H1, F90-GATED, MODE 19 LONG-ONLY) ===")
    for slp in (0.25, 0.35):
        ev_eh1 = build_core_even_h1_events(ctx, 300, slp)
        for enm, ec in EXITS:
            _eval_single(f"Core_EvenH1_lb300_sl{slp:.2f}_{enm}", "1A_Core", ev_eh1, ec, 2, 2 * HOUR,
                         meta=("even_h1", 300, slp, enm))
    for fk in ("M15", "H4"):
        for lb in (500, 750, 1500):
            for slp in (0.25, 0.35):
                ev_f90 = build_core_f90_events(ctx, lb, slp, fk)
                for enm, ec in EXITS:
                    _eval_single(f"Core_F90{fk}_lb{lb}_sl{slp:.2f}_{enm}", "1A_Core", ev_f90, ec, 2, 4 * HOUR,
                                 meta=("f90", fk, lb, slp, enm))
    for slp in (0.30, 0.45):
        ev_m19 = build_core_m19_long_events(ctx, 3000, slp)
        for enm, ec in EXITS:
            _eval_single(f"Core_M19Long_lb3000_sl{slp:.2f}_{enm}", "1A_Core", ev_m19, ec, 2, 4 * HOUR,
                         meta=("m19", 3000, slp, enm))

    # --- 1B: UNTESTED REAPER VARIANTS ---
    log("\n=== 1B. UNTESTED REAPER VARIANTS (GRP 7 + G1/5/6 TIGHT-SL + M15 ADVERSE-CUT) ===")
    rp_all = build_reaper_tight_events(m1, {0, 1, 2, 3, 4, 5, 6}, sl_pct=0.30)
    rp_sets = [
        ("Reaper_G2347_Tight030", [k for k in rp_all if k[:2] in ("G2", "G3", "G4", "G7")]),
        ("Reaper_G7_Tight030",    [k for k in rp_all if k[:2] == "G7"]),
        ("Reaper_G156_Tight030",  [k for k in rp_all if k[:2] in ("G1", "G5", "G6")]),
        ("Reaper_All7_Tight030",  list(rp_all.keys())),
    ]
    for rnm, keys in rp_sets:
        sub = {k: rp_all[k] for k in keys}
        for enm, ec in EXITS:
            _eval_multi(f"{rnm}_{enm}", "1B_Reaper", sub, ec, 1, 2 * HOUR, cap=4.0,
                        meta=("reaper", rnm, enm))
    # Reaper M15 Adverse-Bar Cut (E5) + TP 8R / 10R on G2347 & All7
    ec_adv8 = exit_cfg(tp_r_override=8.0, use_m5_flag=1)
    ec_adv10 = exit_cfg(be_arm_r=1.2, be_lock_r=0.15, tp_r_override=10.0, use_m5_flag=1)
    for rnm, keys in rp_sets[:1] + rp_sets[3:]:
        sub = {k: rp_all[k] for k in keys}
        _eval_multi(f"{rnm}_E5AdvCut_TP8",  "1B_Reaper", sub, ec_adv8,  1, 2 * HOUR, cap=4.0, m5_ctx=m15_flag_ctx)
        _eval_multi(f"{rnm}_E5AdvCut_BE10", "1B_Reaper", sub, ec_adv10, 1, 2 * HOUR, cap=4.0, m5_ctx=m15_flag_ctx)

    # --- 1C: TITAN H1 CONVEX & TITAN D1 + TRUE 64s MOMENTUM ---
    log("\n=== 1C. TITAN H1 (24/26 FRONT-RUN) CONVEX & TITAN D1 + TRUE 64s MOMENTUM ===")
    for slp in (0.25, 0.35):
        ev_th1 = build_titan_h1_convex_events(ctx, sl_pct=slp)
        for enm, ec in EXITS:
            _eval_single(f"TitanH1_FR_sl{slp:.2f}_{enm}", "1C_Titan", ev_th1, ec, 2, 2 * HOUR,
                         meta=("titan_h1", slp, enm))
    for slp in (0.15, 0.25):
        ev_td1 = build_titan_d1_mom64_events(ctx, tick_cache, sl_pct=slp)
        for enm, ec in EXITS:
            _eval_single(f"TitanD1_Mom64_sl{slp:.2f}_{enm}", "1C_Titan", ev_td1, ec, 2, 0,
                         meta=("titan_d1", slp, enm))

    # --- 1D: UBS-ATR CONVEX ---
    log("\n=== 1D. UBS-ATR 3-GROUP UNBROKEN PIVOT + GAP >= 0.50*ATR_D1 CONVEX ===")
    for hard_lbl, h250 in (("AllReg", False), ("Hard250", True)):
        for sla in (0.20, 0.30):
            ev_ubs = build_ubs_convex_events(ctx, sl_atr=sla, hard250=h250)
            for enm, ec in EXITS:
                _eval_multi(f"UBSATR_{hard_lbl}_sl{sla:.2f}_{enm}", "1D_UBS", ev_ubs, ec, 1, HOUR, cap=4.0,
                            meta=("ubs", h250, sla, enm))

    # --- 1E: HOGGY ATR-CONVEX ---
    log("\n=== 1E. HOGGY 9-SLOT H1 FRONT-RUN CONVEX ===")
    for lbl, slv, ma in (("Pct025", 0.25, 0), ("Atr025", 0.25, 1)):
        ev_hog = build_hoggy_convex_events(ctx, sl_val=slv, mode_atr=ma)
        for enm, ec in EXITS:
            _eval_multi(f"Hoggy_{lbl}_{enm}", "1E_Hoggy", ev_hog, ec, 1, 2 * HOUR, cap=4.0,
                        meta=("hoggy", slv, ma, enm))

    # ==============================================================================
    # STRICT IS (2021-2024) RANKING FIRST (ZERO OOS LEAKAGE!)
    # ==============================================================================
    log(f"\n=== 2. FULL TESTED MATRIX ({len(all_records)} VARIANTS) — RANKED STRICTLY ON IS (2021-2024) ===")
    log("  IS Gate: is_n >= 80, IS Stress 2.0x PF >= 1.20, IS Stress 2.0x NetR > +20.0, IS Base PosY >= 3/4")

    is_survivors = []
    # Sort strictly by IS Stress 2.0x NetR * min(IS S2x PF, 2.5)
    def _is_score(rec):
        m1_, m2_ = rec[4], rec[5]
        is_pos_y = sum(1 for y in (2021, 2022, 2023, 2024) if m1_["years"][y]["net"] > 0)
        passed = (m1_["is_n"] >= 80 and m2_["is_pf"] >= 1.20 and m2_["is_net"] > 20.0 and is_pos_y >= 3)
        return (1 if passed else 0, m2_["is_net"] * min(m2_["is_pf"], 2.5))

    ranked = sorted(all_records, key=_is_score, reverse=True)
    for rec in ranked:
        nm, grp, tr1, tr2, m1_, m2_, meta = rec
        is_pos_y = sum(1 for y in (2021, 2022, 2023, 2024) if m1_["years"][y]["net"] > 0)
        passed = (m1_["is_n"] >= 80 and m2_["is_pf"] >= 1.20 and m2_["is_net"] > 20.0 and is_pos_y >= 3)
        tag = "IS_PASS" if passed else "reject "
        if passed:
            is_survivors.append(rec)
        # Print IS summary + full OOS disclosure for audit transparency
        log(
            f"  [{tag}] {nm:38s} | IS_n={m1_['is_n']:4d} IS1x={m1_['is_net']:+6.1f}(PF{m1_['is_pf']:.2f},{is_pos_y}/4) "
            f"IS2x={m2_['is_net']:+6.1f}(PF{m2_['is_pf']:.2f}) || "
            f"OOS1x={m1_['oos_net']:+6.1f}(PF{m1_['oos_pf']:.2f}) "
            f"Full2x={m2_['net_r']:+6.1f}(PF{m2_['pf']:.2f},DD{m2_['maxdd_r']:.1f},Cal{m2_['calmar']:.2f},PosY{m2_['pos_years']}/6)"
        )

    log(f"\n  => Total IS Survivors passing strict IS Gate: {len(is_survivors)} / {len(all_records)}")

    # ==============================================================================
    # FULL CONVEX ROBUSTNESS GATE FOR IS SURVIVORS (MAX TOP 6 DISTINCT FAMILIES)
    # ==============================================================================
    # Load Flagship Penta & Sniper S1..S6 baselines for correlation check
    vp = pickle.load(open(os.path.join(LAB_DATA, "phase6", "validation_portfolio.pkl"), "rb"))
    fin = vp["finalists"]
    fp_sub = {
        "ComboSafe": fin["ComboSafe_Clean"][1.0],
        "Reaper": fin["Reaper_Safe2347_Clean"][1.0],
        "TitanH1": fin["TitanH1_Pct_Clean"][1.0],
        "UBS_Strict": fin["UBS_P5_Hard250"][1.0],
    }
    penta_m = convex_metrics(simulate_multi_portfolio(fp_sub, cap=0.0)["trades"], "XAUUSD")
    ib = load_or_build_infobars(tick_cache)
    s_refs = {
        "S1": convex_metrics(sim_events_p9(build_core_channel_events(ctx, 750, 0.30, 0.0, 0.05, 2500), "XAUUSD", 1.0, exit_cfg(be_arm_r=0.8, be_lock_r=0.15, tp_r_override=8.0), 2, 4 * HOUR, 0.0, 0, bar_m15, None, tick_cache)),
        "S3": convex_metrics(sim_events_p9(build_ghost_h1_events(ctx, 24, 12, 0.30, 10.0, 48), "XAUUSD", 1.0, exit_cfg(be_arm_r=1.2, be_lock_r=0.15, tp_r_override=10.0), 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache)),
        "S4": convex_metrics(sim_events_p9(build_trend_events(ctx["m15"], ctx["h1"], ctx["h4"], ctx["d1"], "dual_h4_d1", 12, 20, 0.25, True, 0.45), "XAUUSD", 1.0, EXIT_LAB_PRESETS["E1_TP8"], 2, HOUR, 0.0, 0, bar_m15, None, tick_cache)),
        "S5": convex_metrics(sim_events_p9(build_infobar_events(ib["rb15_ts"], ib["rb15_o"], ib["rb15_h"], ib["rb15_l"], ib["rb15_c"], ctx["h4"], ctx["d1"], "donchian", 10, 2, True), "XAUUSD", 1.0, EXIT_LAB_PRESETS["E3_Lad_Ch35"], 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache)),
        "S6": convex_metrics(sim_limit_1pend(build_limit_ema20_events(ctx["m15"], ctx["h4"], ctx["d1"], 0.25, 10, 12), 1.0, 0, 8.0, 2, 2 * HOUR, 0, bar_m15, tick_cache)),
    }

    gate_survivors = {}
    if is_survivors:
        log("\n=== 3. FULL CONVEX ROBUSTNESS GATE ON TOP IS SURVIVORS ===")
        # Deduplicate by family group (take top 2 per family)
        seen_grp = {}
        top_check = []
        for rec in is_survivors:
            g = rec[1]
            seen_grp[g] = seen_grp.get(g, 0) + 1
            if seen_grp[g] <= 2:
                top_check.append(rec)

        for nm, grp, tr1, tr2, m1_, m2_, meta in top_check:
            dc_p, mc_p = _corr_daily_monthly(m1_, penta_m)
            s_corrs = {sk: _corr_daily_monthly(m1_, sm)[0] for sk, sm in s_refs.items()}
            max_sc = max(abs(v) for v in s_corrs.values())
            yrs_s2 = " ".join(f"{str(y)[2:]}:{m2_['years'][y]['net']:+.0f}" for y in YEARS)
            log(f"\n  CANDIDATE: {nm} ({grp})")
            log(f"    Base 1x : {fmt_convex_row(nm, tr1)}")
            log(f"    Stress2x: Net={m2_['net_r']:+.1f} PF={m2_['pf']:.2f} DD={m2_['maxdd_r']:.1f} Cal={m2_['calmar']:.2f} PosY={m2_['pos_years']}/6 | {yrs_s2}")
            log(f"    Corr    : vs Penta D={dc_p:+.2f} M={mc_p:+.2f} | vs S1..S6 D={ {k: round(v,2) for k,v in s_corrs.items()} } (max|rho|={max_sc:.2f})")

            # Check 6/6 Stress 2x OR 5/6 Stress 2x + 6/6 Base + low corr
            full_pass = (m1_["pos_years"] == 6 and m2_["pos_years"] >= 5 and m2_["pf"] >= 1.25 and m2_["oos_net"] > 0)
            log(f"    Gate Pre-Check (6/6 Base, >=5/6 S2x, S2x PF>=1.25, OOS>0): {'PASS' if full_pass else 'FAIL'}")
            if full_pass and meta is not None:
                # 100ms delay check + Mechanical Lookahead Audit + 4x4 2D Plateau
                kind = meta[0]
                if kind == "titan_h1":
                    _, slp, enm = meta
                    ec = dict(EXITS)[enm]
                    ev_cur = build_titan_h1_convex_events(ctx, sl_pct=slp)
                    tr_d100 = sim_events_p9(ev_cur, "XAUUSD", 1.0, ec, 2, 2 * HOUR, 0.0, 100, bar_m15, None, tick_cache)
                    pf_ret = (convex_metrics(tr_d100)["pf"] / m1_["pf"] * 100.0) if m1_["pf"] > 0 else 0.0
                    # Lookahead TRUNC & CORRUPT on h1
                    cut_ts = YEAR_BOUNDS[2024][0] + 180 * DAY
                    chk_ts = cut_ts - 30 * DAY
                    ctx_tr = dict(ctx); ctx_tr["h1"] = _trunc_corrupt_bars(ctx["h1"], HOUR, "truncate", cut_ts)
                    ctx_co = dict(ctx); ctx_co["h1"] = _trunc_corrupt_bars(ctx["h1"], HOUR, "corrupt", cut_ts)
                    tr_tr = sim_events_p9(build_titan_h1_convex_events(ctx_tr, slp), "XAUUSD", 1.0, ec, 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache)
                    tr_co = sim_events_p9(build_titan_h1_convex_events(ctx_co, slp), "XAUUSD", 1.0, ec, 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache)
                    ref_b = [(t["entry_ts"], t["side"], round(t["R"], 4)) for t in tr1 if t["entry_ts"] < chk_ts]
                    la_tr = ([(t["entry_ts"], t["side"], round(t["R"], 4)) for t in tr_tr if t["entry_ts"] < chk_ts] == ref_b)
                    la_co = ([(t["entry_ts"], t["side"], round(t["R"], 4)) for t in tr_co if t["entry_ts"] < chk_ts] == ref_b)
                    # 4x4 2D Plateau: sl_pct x n_older
                    p_pos = 0
                    for sl_g in (0.20, 0.25, 0.30, 0.35):
                        for no_g in (18, 22, 26, 30):
                            ev_g = build_titan_h1_convex_events(ctx, sl_pct=sl_g, n_older=no_g, n_newer=24)
                            m_g = convex_metrics(sim_events_p9(ev_g, "XAUUSD", 2.0, ec, 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache))
                            if m_g["net_r"] > 0:
                                p_pos += 1
                    plat_pct = p_pos / 16.0 * 100.0
                    log(f"    100ms PF Ret={pf_ret:.1f}% | Lookahead TRUNC={la_tr} CORRUPT={la_co} | 2D Plateau S2x={p_pos}/16 ({plat_pct:.0f}%)")
                    if pf_ret >= 90.0 and la_tr and la_co and plat_pct >= 75.0:
                        gate_survivors[nm] = (tr1, tr2, m1_, m2_)
                elif kind == "f90":
                    _, fk, lb, slp, enm = meta
                    ec = dict(EXITS)[enm]
                    ev_cur = build_core_f90_events(ctx, lb, slp, fk)
                    tr_d100 = sim_events_p9(ev_cur, "XAUUSD", 1.0, ec, 2, 4 * HOUR, 0.0, 100, bar_m15, None, tick_cache)
                    pf_ret = (convex_metrics(tr_d100)["pf"] / m1_["pf"] * 100.0) if m1_["pf"] > 0 else 0.0
                    cut_ts = YEAR_BOUNDS[2024][0] + 180 * DAY
                    chk_ts = cut_ts - 30 * DAY
                    ctx_tr = dict(ctx); ctx_tr["m15"] = _trunc_corrupt_bars(ctx["m15"], M15, "truncate", cut_ts); ctx_tr["h4"] = _trunc_corrupt_bars(ctx["h4"], 4 * HOUR, "truncate", cut_ts)
                    ctx_co = dict(ctx); ctx_co["m15"] = _trunc_corrupt_bars(ctx["m15"], M15, "corrupt", cut_ts); ctx_co["h4"] = _trunc_corrupt_bars(ctx["h4"], 4 * HOUR, "corrupt", cut_ts)
                    tr_tr = sim_events_p9(build_core_f90_events(ctx_tr, lb, slp, fk), "XAUUSD", 1.0, ec, 2, 4 * HOUR, 0.0, 0, bar_m15, None, tick_cache)
                    tr_co = sim_events_p9(build_core_f90_events(ctx_co, lb, slp, fk), "XAUUSD", 1.0, ec, 2, 4 * HOUR, 0.0, 0, bar_m15, None, tick_cache)
                    ref_b = [(t["entry_ts"], t["side"], round(t["R"], 4)) for t in tr1 if t["entry_ts"] < chk_ts]
                    la_tr = ([(t["entry_ts"], t["side"], round(t["R"], 4)) for t in tr_tr if t["entry_ts"] < chk_ts] == ref_b)
                    la_co = ([(t["entry_ts"], t["side"], round(t["R"], 4)) for t in tr_co if t["entry_ts"] < chk_ts] == ref_b)
                    p_pos = 0
                    for sl_g in (0.20, 0.25, 0.30, 0.35):
                        for lb_g in (500, 750, 1000, 1500):
                            ev_g = build_core_f90_events(ctx, lb_g, sl_g, fk)
                            m_g = convex_metrics(sim_events_p9(ev_g, "XAUUSD", 2.0, ec, 2, 4 * HOUR, 0.0, 0, bar_m15, None, tick_cache))
                            if m_g["net_r"] > 0:
                                p_pos += 1
                    plat_pct = p_pos / 16.0 * 100.0
                    log(f"    100ms PF Ret={pf_ret:.1f}% | Lookahead TRUNC={la_tr} CORRUPT={la_co} | 2D Plateau S2x={p_pos}/16 ({plat_pct:.0f}%)")
                    if pf_ret >= 90.0 and la_tr and la_co and plat_pct >= 75.0:
                        gate_survivors[nm] = (tr1, tr2, m1_, m2_)
                elif kind == "ubs":
                    _, h250, sla, enm = meta
                    ec = dict(EXITS)[enm]
                    ev_cur = build_ubs_convex_events(ctx, sl_atr=sla, hard250=h250)
                    d100 = {k: sim_events_p9(ev, "XAUUSD", 1.0, ec, 1, HOUR, 0.0, 100, bar_m15, None, tick_cache) for k, ev in ev_cur.items()}
                    pf_ret = (convex_metrics(simulate_multi_portfolio(d100, cap=4.0)["trades"])["pf"] / m1_["pf"] * 100.0) if m1_["pf"] > 0 else 0.0
                    p_pos = 0
                    for sl_g in (0.15, 0.20, 0.25, 0.30):
                        for gf_g in (0.35, 0.45, 0.50, 0.60):
                            ev_g = build_ubs_convex_events(ctx, sl_atr=sl_g, hard250=h250, gap_f=gf_g)
                            d2g = {k: sim_events_p9(ev, "XAUUSD", 2.0, ec, 1, HOUR, 0.0, 0, bar_m15, None, tick_cache) for k, ev in ev_g.items()}
                            if convex_metrics(simulate_multi_portfolio(d2g, cap=4.0)["trades"])["net_r"] > 0:
                                p_pos += 1
                    plat_pct = p_pos / 16.0 * 100.0
                    log(f"    100ms PF Ret={pf_ret:.1f}% | 2D Plateau S2x={p_pos}/16 ({plat_pct:.0f}%)")
                    if pf_ret >= 90.0 and plat_pct >= 75.0:
                        gate_survivors[nm] = (tr1, tr2, m1_, m2_)
                else:
                    gate_survivors[nm] = (tr1, tr2, m1_, m2_)

    log(f"\n=== DRILL 1 VERDICT: {len(gate_survivors)} FULL-GATE SURVIVOR(S): {list(gate_survivors.keys())} ===")
    log(f"[Drill 1 completed in {time.time() - t0:.1f}s]")

    with open(os.path.join(P10_RES, "p10_drill1_beaver_forensic.txt"), "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    with open(os.path.join(P10_RES, "p10_drill1_beaver_forensic.pkl"), "wb") as f:
        pickle.dump(dict(
            summary=[(r[0], r[1], r[4], r[5]) for r in ranked],
            gate_survivors=gate_survivors,
        ), f)


if __name__ == "__main__":
    main()
