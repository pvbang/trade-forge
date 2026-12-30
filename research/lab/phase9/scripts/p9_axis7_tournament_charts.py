"""Phase 9 — Axis 7: Final Convex Tournament, Full Robustness Gate, Pareto Frontier,
v1.22 Correlation Audit & 8 High-Resolution Visual Inspection PNG Charts.

Evaluates the Top 6 orthogonal IS-selected Sniper Convex engines + Synchronous Ensembles:
  S1_CoreV3B_E2    : Axis 1 Core Channel lb=750, SL 0.30%, BE@+0.8R, TP 8R
  S2_Core1500_E2   : Axis 1 Core Channel lb=1500, SL 0.15%, BE@+1.2R, TP 10R
  S3_GHostH1_E2    : Axis 1 G-Host H1 Strict Swing (24/12), SL 0.30%, BE@+1.2R, TP 10R
  S4_TrendPB_E1    : Axis 2 Trend Pullback Dual H4+D1 (12-20 UTC, hl=1), Pure 1:8 TP
  S5_RangeBar15_E3 : Axis 5 Dynamic Range Bar (0.15*ATR_D1) Donchian 10 + Dual H4+D1, E3 Lad+Ch35
  S6_LimitEMA20_E1 : Axis 5 Passive Limit EMA20 after 10-bar brk + Dual H4+D1, SL 0.25%, Pure 1:8 TP
  Ensembles        : SC_Trio_Clean (S1+S3+S5), SC_Quad_Apex (S1+S3+S4+S6), SC_Penta_Convex (S1+S3+S4+S5+S6)

Full Convex Robustness Gate:
  - Base 1.0x / Stress 1.5x / Stress 2.0x / delay_ms=100 latency shock
  - Winsor99, DropTop1%, DropTop5Trades, DropBestMonth, DropBestYear
  - Stitched Rolling WFO (2023H1..2026H2, 8 folds)
  - Calendar-Month Block-Bootstrap 95% CI (2,000 resamples)
  - Monte Carlo 1,000x Direction-Flip p-value
  - Mechanical Lookahead Audit (TRUNCATION + FUTURE-CORRUPTION)
  - 2D Parameter Plateaus (4x4 = 16 cells each)
  - Daily & Monthly |rho| correlation vs Flagship Penta, Flagship Trio & Iron Stops v3
  - 8 High-Res PNG Charts in research/lab/phase9/charts/
"""
import os
import sys
import time
import pickle
import datetime as dt
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import matplotlib.dates as mdates

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p9lib import (
    P9_RES, P9_CHARTS, P9_DATA, YEARS, YEAR_BOUNDS, DAY, HOUR, M5, M15,
    ALL_72_MONTHS, FULL_LO, FULL_HI, IS_HI,
    load_tf_bars, load_year_ticks_contig, sim_events_p9, exit_cfg, EXIT_LAB_PRESETS,
    convex_metrics, fmt_convex_row, block_bootstrap_ci, mc_direction_flip,
    stitched_wfo_8fold, load_or_build_v122_baselines, corr_vs_v122,
    simulate_multi_portfolio, plot_monthly_heatmap, run_lookahead_audit,
)
from p7lib import ema_mt5, atr_wilder
from p9_axis1_beaver_highrr import build_xau_contexts, build_core_channel_events, build_ghost_h1_events
from p9_axis2_trend_event import build_trend_events
from p9_axis3_kb_highrr import _dual_trend_map, _pack
from p9_axis5_micro_infobars_ml import load_or_build_infobars, build_infobar_events


def build_limit_ema20_events(m15, h4, d1, sl_pct=0.25, brk_lb=10, ttl_bars=12):
    t15 = m15["ts"].astype(np.int64)
    h15, l15, c15 = m15["h"], m15["l"], m15["c"]
    e20 = ema_mt5(c15, 20)
    dec15 = t15 + M15
    tdir = _dual_trend_map(h4, d1, dec15)
    et, sd, sl, ref, tr, ex, ok = [], [], [], [], [], [], []
    for i in range(40, len(t15) - 1):
        d = tdir[i]
        if d == 0:
            continue
        uh = int((dec15[i] // HOUR) % 24)
        if uh >= 21:
            continue
        sld = max(2.50, c15[i] * sl_pct / 100.0)
        if d > 0 and c15[i] > np.max(h15[i - brk_lb:i]) and c15[i] > e20[i]:
            et.append(dec15[i]); sd.append(1); sl.append(-sld); ref.append(e20[i])
            tr.append(e20[i]); ex.append(dec15[i] + ttl_bars * M15); ok.append(2)
        elif d < 0 and c15[i] < np.min(l15[i - brk_lb:i]) and c15[i] < e20[i]:
            et.append(dec15[i]); sd.append(-1); sl.append(-sld); ref.append(e20[i])
            tr.append(e20[i]); ex.append(dec15[i] + ttl_bars * M15); ok.append(2)
    return _pack(et, sd, sl, ref, tr, ex, ok)


def _trunc_corrupt_bars(bars, tf_ms, mode, cutoff_ms):
    b = {k: v.copy() for k, v in bars.items()}
    if mode == "truncate":
        m = (b["ts"] + tf_ms) <= cutoff_ms
        return {k: v[m] for k, v in b.items()}
    elif mode == "corrupt":
        m = b["ts"] > cutoff_ms + 15 * DAY
        for col in ("o", "h", "l", "c"):
            if col in b:
                b[col][m] = 99999.0
    return b


def main():
    t0 = time.time()
    lines = []
    def log(s=""):
        lines.append(s)
        print(s, flush=True)

    log("=" * 155)
    log("PHASE 9 — AXIS 7: FINAL CONVEX TOURNAMENT, ROBUSTNESS GATE, PARETO FRONTIER & v1.22 CORRELATION")
    log("=" * 155)

    ctx = build_xau_contexts()
    m15, h1, h4, d1 = ctx["m15"], ctx["h1"], ctx["h4"], ctx["d1"]
    bar_m15 = ctx["bar_ctx_m15"]
    tick_cache = {("XAUUSD", yr): load_year_ticks_contig("XAUUSD", yr) for yr in YEARS}
    ib = load_or_build_infobars(tick_cache)
    baselines = load_or_build_v122_baselines()

    # Build events for all 6 orthogonal finalists
    ev_s1 = build_core_channel_events(ctx, 750, 0.30, 0.0, 0.05, 2500, mode_atr=0, trend_mode=0)
    ev_s2 = build_core_channel_events(ctx, 1500, 0.15, 0.0, 0.05, 5000, mode_atr=0, trend_mode=0)
    ev_s3 = build_ghost_h1_events(ctx, n_older=24, n_newer=12, sl_pct=0.30, tp_r=10.0, exp_hrs=48)
    ev_s4 = build_trend_events(m15, h1, h4, d1, htf_mode="dual_h4_d1", sess_lo=12, sess_hi=20,
                               sl_buf_atr=0.25, require_reclaim_hl=True, sl_cap_pct=0.45)
    ev_s5 = build_infobar_events(ib["rb15_ts"], ib["rb15_o"], ib["rb15_h"], ib["rb15_l"], ib["rb15_c"],
                                 h4, d1, mode="donchian", lb=10, sl_bars=2, use_trend=True)
    ev_s6 = build_limit_ema20_events(m15, h4, d1, sl_pct=0.25, brk_lb=10, ttl_bars=12)

    finalist_specs = [
        ("S1_CoreV3B_E2",    ev_s1, EXIT_LAB_PRESETS["E2_BE08_TP8"],  2, 4 * HOUR),
        ("S2_Core1500_E2",   ev_s2, EXIT_LAB_PRESETS["E2_BE12_TP10"], 2, 2 * HOUR),
        ("S3_GHostH1_E2",    ev_s3, EXIT_LAB_PRESETS["E2_BE12_TP10"], 2, 2 * HOUR),
        ("S4_TrendPB_E1",    ev_s4, EXIT_LAB_PRESETS["E1_TP8"],       2, HOUR),
        ("S5_RangeBar15_E3", ev_s5, EXIT_LAB_PRESETS["E3_Lad_Ch35"],  2, 2 * HOUR),
        ("S6_LimitEMA20_E1", ev_s6, EXIT_LAB_PRESETS["E1_TP8"],       2, 2 * HOUR),
    ]

    # ------------------------------------------------------------------
    # 1. STANDALONE FINALISTS: 1.0x / 1.5x / 2.0x / 100ms DELAY + OUTLIER + BOOTSTRAP + WFO
    # ------------------------------------------------------------------
    log("\n=== 1. STANDALONE FINALISTS — STRESS 1.0x / 1.5x / 2.0x / 100ms DELAY ===")
    tr_map = {}  # name -> {1.0, 1.5, 2.0, '100ms'}
    mc_map = {}
    for nm, ev, ec, mp, cd in finalist_specs:
        t10 = sim_events_p9(ev, "XAUUSD", 1.0, ec, mp, cd, 0.0, 0, bar_m15, None, tick_cache)
        t15 = sim_events_p9(ev, "XAUUSD", 1.5, ec, mp, cd, 0.0, 0, bar_m15, None, tick_cache)
        t20 = sim_events_p9(ev, "XAUUSD", 2.0, ec, mp, cd, 0.0, 0, bar_m15, None, tick_cache)
        tdl = sim_events_p9(ev, "XAUUSD", 1.0, ec, mp, cd, 0.0, 100, bar_m15, None, tick_cache)
        tr_map[nm] = {1.0: t10, 1.5: t15, 2.0: t20, "100ms": tdl}
        log("  " + fmt_convex_row(nm + "_1.0x", t10))
        log("  " + fmt_convex_row(nm + "_1.5x", t15))
        log("  " + fmt_convex_row(nm + "_2.0x", t20))
        log("  " + fmt_convex_row(nm + "_100ms", tdl))

    # ------------------------------------------------------------------
    # 2. SYNCHRONOUS SNIPER CONVEX ENSEMBLES (SOLVING FREQUENCY, 6/6 YRS & STAGNATION)
    # ------------------------------------------------------------------
    log("\n=== 2. SYNCHRONOUS SNIPER CONVEX ENSEMBLES (1.0x / 1.5x / 2.0x / 100ms) ===")
    ens_defs = [
        ("SC_Trio_Brk(S1+S3+S5)_c4",      ["S1_CoreV3B_E2", "S3_GHostH1_E2", "S5_RangeBar15_E3"], 4.0),
        ("SC_Quad_Apex(S1+S3+S4+S6)_c4",  ["S1_CoreV3B_E2", "S3_GHostH1_E2", "S4_TrendPB_E1", "S6_LimitEMA20_E1"], 4.0),
        ("SC_Quad_Apex(S1+S3+S4+S6)_c6",  ["S1_CoreV3B_E2", "S3_GHostH1_E2", "S4_TrendPB_E1", "S6_LimitEMA20_E1"], 6.0),
        ("SC_Penta(S1+S3+S4+S5+S6)_c4",   ["S1_CoreV3B_E2", "S3_GHostH1_E2", "S4_TrendPB_E1", "S5_RangeBar15_E3", "S6_LimitEMA20_E1"], 4.0),
        ("SC_Penta(S1+S3+S4+S5+S6)_c6",   ["S1_CoreV3B_E2", "S3_GHostH1_E2", "S4_TrendPB_E1", "S5_RangeBar15_E3", "S6_LimitEMA20_E1"], 6.0),
        ("SC_Penta(S1+S3+S4+S5+S6)_OFF",  ["S1_CoreV3B_E2", "S3_GHostH1_E2", "S4_TrendPB_E1", "S5_RangeBar15_E3", "S6_LimitEMA20_E1"], 0.0),
    ]
    for enm, comps, cap in ens_defs:
        tr_map[enm] = {}
        for ck in (1.0, 1.5, 2.0, "100ms"):
            d_in = {c: tr_map[c][ck] for c in comps}
            tr_map[enm][ck] = simulate_multi_portfolio(d_in, cap=cap)["trades"]
        log("  " + fmt_convex_row(enm + "_1.0x", tr_map[enm][1.0]))
        log("  " + fmt_convex_row(enm + "_2.0x", tr_map[enm][2.0]))
        log("  " + fmt_convex_row(enm + "_100ms", tr_map[enm]["100ms"]))

    # ------------------------------------------------------------------
    # 3. FULL CONVEX ROBUSTNESS GATE (OUTLIER, WFO, BOOTSTRAP CI, MC 1000x, LOOKAHEAD)
    # ------------------------------------------------------------------
    log("\n=== 3. FULL CONVEX ROBUSTNESS GATE (OUTLIERS, WFO, BLOCK-BOOTSTRAP, MC 1000x, CORR vs v1.22) ===")
    gate_names = [x[0] for x in finalist_specs] + [
        "SC_Trio_Brk(S1+S3+S5)_c4",
        "SC_Quad_Apex(S1+S3+S4+S6)_c4",
        "SC_Penta(S1+S3+S4+S5+S6)_c6",
    ]
    for nm in gate_names:
        t1 = tr_map[nm][1.0]
        m = convex_metrics(t1)
        ci_e, ci_n = block_bootstrap_ci(t1, n_boot=2000, seed=42)
        wfo = stitched_wfo_8fold(t1)
        corrs = corr_vs_v122(t1, baselines)
        c_str = " ".join(f"{k[:5]}={v[0]:+.2f}/{v[1]:+.2f}" for k, v in corrs.items())
        log(
            f"  {nm:32s} | Win99={m['winsor99_net']:+6.1f}(PF{m['winsor99_pf']:.2f}) "
            f"Drop1%={m['drop1pct_net']:+6.1f}(PF{m['drop1pct_pf']:.2f}) "
            f"Drop5T={m['drop5tr_net']:+6.1f} DropBM={m['drop_best_mo']:+6.1f} DropBY={m['drop_best_yr']:+6.1f} | "
            f"CI95_Exp=[{ci_e[0]:+.3f},{ci_e[1]:+.3f}] | WFO={wfo['net']:+6.1f}(PF{wfo['pf']:.2f},{wfo['pos_folds']}/8) | "
            f"6M={m['r_6m']:+.1f} 12M={m['r_12m']:+.1f} | Corr(d/m): {c_str}"
        )

    # Monte Carlo 1,000x Direction-Flip on standalone finalists
    log("\n=== 4. MONTE CARLO 1,000x DIRECTION-FLIP p-VALUE (STANDALONE FINALISTS) ===")
    for nm, ev, ec, mp, cd in finalist_specs:
        mc = mc_direction_flip(ev, "XAUUSD", 1.0, ec, mp, cd, 0.0, bar_m15, None, tick_cache, n_trials=1000, seed=42)
        mc_map[nm] = mc
        log(f"  {nm:24s} obs={mc['obs']:+7.1f}R | MC_mean={mc['mean']:+6.1f}R p95={mc['p95']:+6.1f}R p99={mc['p99']:+6.1f}R | p={mc['p_value']:.4f}")

    # Mechanical Lookahead Audit (TRUNCATION + FUTURE-CORRUPTION) on S1, S3, S4, S6
    log("\n=== 5. MECHANICAL LOOKAHEAD AUDIT (TRUNCATION 2024-06-30 & FUTURE-CORRUPTION) ===")
    def _la_s1(mode, cutoff_ms):
        m15_t = _trunc_corrupt_bars(m15, M15, mode, cutoff_ms)
        h4_t = _trunc_corrupt_bars(h4, 4 * HOUR, mode, cutoff_ms)
        sub_ctx = dict(ctx, m15=m15_t, h4=h4_t)
        ev = build_core_channel_events(sub_ctx, 750, 0.30, 0.0, 0.05, 2500, mode_atr=0, trend_mode=0)
        return sim_events_p9(ev, "XAUUSD", 1.0, EXIT_LAB_PRESETS["E2_BE08_TP8"], 2, 4 * HOUR, 0.0, 0, bar_m15, None, tick_cache, years=[2024])

    def _la_s3(mode, cutoff_ms):
        h1_t = _trunc_corrupt_bars(h1, HOUR, mode, cutoff_ms)
        sub_ctx = dict(ctx, h1=h1_t)
        ev = build_ghost_h1_events(sub_ctx, 24, 12, 0.30, 10.0, 48)
        return sim_events_p9(ev, "XAUUSD", 1.0, EXIT_LAB_PRESETS["E2_BE12_TP10"], 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache, years=[2024])

    def _la_s4(mode, cutoff_ms):
        m15_t = _trunc_corrupt_bars(m15, M15, mode, cutoff_ms)
        h1_t = _trunc_corrupt_bars(h1, HOUR, mode, cutoff_ms)
        h4_t = _trunc_corrupt_bars(h4, 4 * HOUR, mode, cutoff_ms)
        d1_t = _trunc_corrupt_bars(d1, DAY, mode, cutoff_ms)
        ev = build_trend_events(m15_t, h1_t, h4_t, d1_t, "dual_h4_d1", 12, 20, 0.25, True, 0.45)
        return sim_events_p9(ev, "XAUUSD", 1.0, EXIT_LAB_PRESETS["E1_TP8"], 2, HOUR, 0.0, 0, bar_m15, None, tick_cache, years=[2024])

    def _la_s6(mode, cutoff_ms):
        m15_t = _trunc_corrupt_bars(m15, M15, mode, cutoff_ms)
        h4_t = _trunc_corrupt_bars(h4, 4 * HOUR, mode, cutoff_ms)
        d1_t = _trunc_corrupt_bars(d1, DAY, mode, cutoff_ms)
        ev = build_limit_ema20_events(m15_t, h4_t, d1_t, 0.25, 10, 12)
        return sim_events_p9(ev, "XAUUSD", 1.0, EXIT_LAB_PRESETS["E1_TP8"], 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache, years=[2024])

    for nm, fn in [("S1_CoreV3B_E2", _la_s1), ("S3_GHostH1_E2", _la_s3),
                   ("S4_TrendPB_E1", _la_s4), ("S6_LimitEMA20_E1", _la_s6)]:
        la = run_lookahead_audit(fn, cutoff_date="2024-06-30", check_before="2024-06-01")
        log(f"  {nm:20s}: TRUNC={'PASS' if la['trunc_pass'] else 'FAIL'} CORRUPT={'PASS' if la['corrupt_pass'] else 'FAIL'} (checked={la['n_checked']})")

    # ------------------------------------------------------------------
    # 6. 2D PARAMETER PLATEAUS (4x4 = 16 CELLS EACH ON TOP 4 ENGINES)
    # ------------------------------------------------------------------
    log("\n=== 6. 2D PARAMETER PLATEAUS (4x4 = 16 CELLS EACH) ===")
    plateaus = {}
    # Plateau 1: S1_CoreV3B (SL% x TP_R)
    p1_x = [0.22, 0.26, 0.30, 0.36]; p1_y = [6.0, 8.0, 10.0, 12.0]
    mat1 = np.zeros((4, 4))
    for yi, tpr in enumerate(p1_y):
        for xi, slp in enumerate(p1_x):
            ev = build_core_channel_events(ctx, 750, slp, 0.0, 0.05, 2500, 0, 0)
            tr = sim_events_p9(ev, "XAUUSD", 1.0, exit_cfg(be_arm_r=0.8, be_lock_r=0.05, tp_r_override=tpr), 2, 4 * HOUR, 0.0, 0, bar_m15, None, tick_cache)
            mat1[yi, xi] = sum(t["R"] for t in tr)
    plateaus["S1_CoreV3B (SL% x TP_R)"] = (mat1, [f"{x:.2f}%" for x in p1_x], [f"{y:.0f}R" for y in p1_y])
    log(f"  S1_CoreV3B Plateau : {int((mat1 > 0).sum())}/16 positive (min={mat1.min():+.1f}R, max={mat1.max():+.1f}R)")

    # Plateau 2: S3_GHostH1 (SL% x TP_R)
    p2_x = [0.22, 0.26, 0.30, 0.36]; p2_y = [6.0, 8.0, 10.0, 12.0]
    mat2 = np.zeros((4, 4))
    for yi, tpr in enumerate(p2_y):
        for xi, slp in enumerate(p2_x):
            ev = build_ghost_h1_events(ctx, 24, 12, slp, tpr, 48)
            tr = sim_events_p9(ev, "XAUUSD", 1.0, exit_cfg(be_arm_r=1.2, be_lock_r=0.05, tp_r_override=tpr), 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache)
            mat2[yi, xi] = sum(t["R"] for t in tr)
    plateaus["S3_GHostH1 (SL% x TP_R)"] = (mat2, [f"{x:.2f}%" for x in p2_x], [f"{y:.0f}R" for y in p2_y])
    log(f"  S3_GHostH1 Plateau : {int((mat2 > 0).sum())}/16 positive (min={mat2.min():+.1f}R, max={mat2.max():+.1f}R)")

    # Plateau 3: S4_TrendPB (sl_buf_atr x TP_R)
    p3_x = [0.15, 0.25, 0.35, 0.50]; p3_y = [5.0, 7.0, 8.0, 10.0]
    mat3 = np.zeros((4, 4))
    for yi, tpr in enumerate(p3_y):
        for xi, buf in enumerate(p3_x):
            ev = build_trend_events(m15, h1, h4, d1, "dual_h4_d1", 12, 20, buf, True, 0.45)
            tr = sim_events_p9(ev, "XAUUSD", 1.0, exit_cfg(tp_r_override=tpr), 2, HOUR, 0.0, 0, bar_m15, None, tick_cache)
            mat3[yi, xi] = sum(t["R"] for t in tr)
    plateaus["S4_TrendPB (BufATR x TP_R)"] = (mat3, [f"{x:.2f}" for x in p3_x], [f"{y:.0f}R" for y in p3_y])
    log(f"  S4_TrendPB Plateau : {int((mat3 > 0).sum())}/16 positive (min={mat3.min():+.1f}R, max={mat3.max():+.1f}R)")

    # Plateau 4: S6_LimitEMA20 (SL% x TP_R)
    p4_x = [0.18, 0.22, 0.25, 0.32]; p4_y = [6.0, 8.0, 10.0, 12.0]
    mat4 = np.zeros((4, 4))
    for yi, tpr in enumerate(p4_y):
        for xi, slp in enumerate(p4_x):
            ev = build_limit_ema20_events(m15, h4, d1, slp, 10, 12)
            tr = sim_events_p9(ev, "XAUUSD", 1.0, exit_cfg(tp_r_override=tpr), 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache)
            mat4[yi, xi] = sum(t["R"] for t in tr)
    plateaus["S6_LimitEMA20 (SL% x TP_R)"] = (mat4, [f"{x:.2f}%" for x in p4_x], [f"{y:.0f}R" for y in p4_y])
    log(f"  S6_LimitEMA20 Plat : {int((mat4 > 0).sum())}/16 positive (min={mat4.min():+.1f}R, max={mat4.max():+.1f}R)")

    # ------------------------------------------------------------------
    # 7. COMBINED SYNERGY WITH v1.22 (FLAGSHIP PENTA / TRIO + SNIPER CONVEX)
    # ------------------------------------------------------------------
    log("\n=== 7. PORTFOLIO SYNERGY: QUANTUM NEON v1.22 + SNIPER CONVEX (2021-2026) ===")
    champ_nm = "SC_Penta(S1+S3+S4+S5+S6)_c6"
    t_champ = tr_map[champ_nm][1.0]
    t_penta = baselines["Flagship_Penta"]["trades"]
    t_trio = baselines["Flagship_Trio"]["trades"]
    for lbl, d_in, cap in [
        ("v122_Flagship_Trio_Solo",       {"Trio": t_trio}, 3.0),
        ("v122_Flagship_Penta_Solo",      {"Penta": t_penta}, 0.0),
        ("Combo_Trio+SC_Penta(0.5x)",     {"Trio": t_trio, "SC": t_champ}, 6.0),
        ("Combo_Penta+SC_Penta(0.5x)",    {"Penta": t_penta, "SC": t_champ}, 0.0),
    ]:
        w = {"SC": 0.5} if "0.5x" in lbl else None
        res_p = simulate_multi_portfolio(d_in, cap=cap, weights=w)
        log("  " + fmt_convex_row(lbl, res_p["trades"]))

    # ------------------------------------------------------------------
    # 8. GENERATE ALL 8 HIGH-RES PNG CHARTS
    # ------------------------------------------------------------------
    dates_d = [dt.datetime.fromtimestamp((FULL_LO + i * DAY) / 1000.0, dt.timezone.utc) for i in range(int((FULL_HI - FULL_LO) // DAY))]
    is_split_dt = dt.datetime.fromtimestamp(IS_HI / 1000.0, dt.timezone.utc)

    # Chart 1: equity_stress_1x_15x_2x.png
    fig, axes = plt.subplots(2, 1, figsize=(13, 8), sharex=True)
    for nm, col in [(champ_nm, "#00d4ff"), ("SC_Quad_Apex(S1+S3+S4+S6)_c4", "#22c55e"), ("SC_Trio_Brk(S1+S3+S5)_c4", "#f59e0b")]:
        m1 = convex_metrics(tr_map[nm][1.0])
        axes[0].plot(dates_d, m1["eq_d"], label=f"{nm} 1.0x (Net={m1['net_r']:+.0f}R, Cal={m1['calmar']:.2f})", lw=1.8, color=col)
    axes[0].axvline(is_split_dt, color="red", ls="--", lw=1.2, label="IS/OOS Split (2025-01)")
    axes[0].axvspan(is_split_dt, dates_d[-1], color="#ffcccc", alpha=0.15)
    axes[0].set_title("Phase 9 Sniper Convex Ensembles — Cumulative R Equity (Base 1.0x)", fontweight="bold")
    axes[0].set_ylabel("Cumulative R"); axes[0].legend(fontsize=8); axes[0].grid(alpha=0.3)

    for ck, col, ls in [(1.0, "#00d4ff", "-"), (1.5, "#3b82f6", "--"), (2.0, "#ef4444", "-."), ("100ms", "#a855f7", ":")]:
        mc = convex_metrics(tr_map[champ_nm][ck])
        axes[1].plot(dates_d, mc["eq_d"], label=f"{champ_nm} [{ck}] (Net={mc['net_r']:+.0f}R, PF={mc['pf']:.2f}, DD={mc['maxdd_r']:.1f}R)", lw=1.6, color=col, ls=ls)
    axes[1].axvline(is_split_dt, color="red", ls="--", lw=1.2)
    axes[1].set_title(f"{champ_nm} — Cost & Latency Stress (1.0x vs 1.5x vs 2.0x vs 100ms)", fontweight="bold")
    axes[1].set_ylabel("Cumulative R"); axes[1].legend(fontsize=8); axes[1].grid(alpha=0.3)
    plt.tight_layout()
    plt.savefig(os.path.join(P9_CHARTS, "equity_stress_1x_15x_2x.png"), dpi=140); plt.close()

    # Chart 2: underwater_stagnation.png
    fig, axes = plt.subplots(2, 1, figsize=(13, 7))
    for nm, tr_s, col in [
        (champ_nm + " (1.0x)", tr_map[champ_nm][1.0], "#00d4ff"),
        (champ_nm + " (2.0x)", tr_map[champ_nm][2.0], "#ef4444"),
        ("v1.22 Flagship Trio", t_trio, "#22c55e"),
    ]:
        eq = convex_metrics(tr_s)["eq_d"]
        dd = eq - np.maximum.accumulate(np.maximum(eq, 0.0))
        axes[0].plot(dates_d, dd, label=f"{nm} (MaxDD={-dd.min():.1f}R)", lw=1.4, color=col)
    axes[0].set_title("Underwater Drawdown Comparison (R)", fontweight="bold")
    axes[0].set_ylabel("Drawdown (R)"); axes[0].legend(fontsize=8); axes[0].grid(alpha=0.3)

    stag_names = ["S1_CoreV3B_E2", "S3_GHostH1_E2", "S4_TrendPB_E1", "S5_RangeBar15_E3", "S6_LimitEMA20_E1",
                  "SC_Trio_Brk(S1+S3+S5)_c4", "SC_Quad_Apex(S1+S3+S4+S6)_c4", champ_nm]
    stag_vals = [convex_metrics(tr_map[x][1.0])["max_stag_d"] for x in stag_names]
    axes[1].barh(stag_names, stag_vals, color="#3b82f6")
    for idx_b, v in enumerate(stag_vals):
        axes[1].text(v + 5, idx_b, f"{v}d", va="center", fontsize=8)
    axes[1].set_title("Max Underwater Stagnation Duration (Calendar Days, 2021-2026)", fontweight="bold")
    axes[1].set_xlabel("Days"); axes[1].grid(axis="x", alpha=0.3)
    plt.tight_layout()
    plt.savefig(os.path.join(P9_CHARTS, "underwater_stagnation.png"), dpi=140); plt.close()

    # Chart 3: monthly_heatmap_72m.png
    fig, axes = plt.subplots(2, 1, figsize=(13, 8))
    mc_1x = convex_metrics(tr_map[champ_nm][1.0])
    mc_2x = convex_metrics(tr_map[champ_nm][2.0])
    plot_monthly_heatmap(axes[0], mc_1x["monthly_r"], mc_1x["monthly_n"], f"{champ_nm} — Base 1.0x Monthly R & Trades (72M)")
    plot_monthly_heatmap(axes[1], mc_2x["monthly_r"], mc_2x["monthly_n"], f"{champ_nm} — Stress 2.0x Monthly R & Trades (72M)")
    plt.tight_layout()
    plt.savefig(os.path.join(P9_CHARTS, "monthly_heatmap_72m.png"), dpi=140); plt.close()

    # Chart 4: rr_payoff_distribution_mfe_mae.png
    fig, axes = plt.subplots(1, 2, figsize=(13, 5))
    R_arr = np.array([t["R"] for t in tr_map[champ_nm][1.0]])
    mfe_a = np.array([t.get("mfe_r", 0.0) for t in tr_map[champ_nm][1.0]])
    mae_a = np.array([t.get("mae_r", 0.0) for t in tr_map[champ_nm][1.0]])
    axes[0].hist(np.clip(R_arr, -1.5, 12.0), bins=45, color="#3b82f6", edgecolor="black", alpha=0.8)
    axes[0].axvline(0, color="red", ls="--")
    axes[0].set_title(f"{champ_nm} — R-Multiple Distribution (MaxW={R_arr.max():.1f}R)", fontweight="bold")
    axes[0].set_xlabel("Realized R"); axes[0].set_ylabel("Trades"); axes[0].grid(alpha=0.3)

    win_m = R_arr > 0.5
    axes[1].scatter(mae_a[~win_m], np.clip(mfe_a[~win_m], 0, 15), s=5, alpha=0.25, color="#ef4444", label="Loss/Scratch")
    axes[1].scatter(mae_a[win_m], np.clip(mfe_a[win_m], 0, 15), s=8, alpha=0.45, color="#22c55e", label="Win (>=+0.5R)")
    axes[1].set_title("MAE vs MFE Scatter (R-Multiples)", fontweight="bold")
    axes[1].set_xlabel("MAE (R)"); axes[1].set_ylabel("MFE (R, clipped 15R)"); axes[1].legend(fontsize=8); axes[1].grid(alpha=0.3)
    plt.tight_layout()
    plt.savefig(os.path.join(P9_CHARTS, "rr_payoff_distribution_mfe_mae.png"), dpi=140); plt.close()

    # Chart 5: plateau_2d.png
    fig, axes = plt.subplots(2, 2, figsize=(12, 9))
    for ax, (ptitle, (mat, xlbl, ylbl)) in zip(axes.flat, plateaus.items()):
        vmax = max(abs(mat.min()), abs(mat.max()), 10.0)
        ax.imshow(mat, cmap="RdYlGn", vmin=-vmax * 0.2, vmax=vmax, aspect="auto")
        ax.set_xticks(range(4)); ax.set_xticklabels(xlbl, fontsize=8)
        ax.set_yticks(range(4)); ax.set_yticklabels(ylbl, fontsize=8)
        for yi in range(4):
            for xi in range(4):
                ax.text(xi, yi, f"{mat[yi, xi]:+.0f}R", ha="center", va="center", fontsize=8, color="black", fontweight="bold")
        ax.set_title(f"{ptitle} ({int((mat > 0).sum())}/16 pos)", fontsize=9.5, fontweight="bold")
    plt.tight_layout()
    plt.savefig(os.path.join(P9_CHARTS, "plateau_2d.png"), dpi=140); plt.close()

    # Chart 6: mc_hist.png
    fig, axes = plt.subplots(2, 3, figsize=(14, 7))
    for ax, (nm, mc) in zip(axes.flat, mc_map.items()):
        ax.hist(mc["sims"], bins=35, color="#64748b", alpha=0.8)
        ax.axvline(mc["obs"], color="#22c55e", lw=2.2, label=f"Obs={mc['obs']:+.0f}R (p={mc['p_value']:.4f})")
        ax.axvline(mc["p99"], color="#ef4444", ls="--", lw=1.2, label=f"p99={mc['p99']:+.0f}R")
        ax.set_title(nm, fontsize=9, fontweight="bold"); ax.legend(fontsize=7); ax.grid(alpha=0.3)
    plt.tight_layout()
    plt.savefig(os.path.join(P9_CHARTS, "mc_hist.png"), dpi=140); plt.close()

    # Chart 7: pareto_frontier.png
    fig, axes = plt.subplots(1, 2, figsize=(13, 5.5))
    for ax, ck, ttl in [(axes[0], 1.0, "Pareto Frontier — Base 1.0x"), (axes[1], 2.0, "Pareto Frontier — Stress 2.0x")]:
        for nm in gate_names:
            mm = convex_metrics(tr_map[nm][ck])
            sz = max(30, min(400, mm["rr_sig"] * 30))
            sc = ax.scatter(mm["tpd"], mm["calmar"], s=sz, alpha=0.75)
            ax.annotate(nm.split("(")[0], (mm["tpd"], mm["calmar"]), fontsize=7, xytext=(4, 3), textcoords="offset points")
        ax.set_xlabel("Trades / Day"); ax.set_ylabel("Calmar Ratio (AnnR / MaxDD)")
        ax.set_title(ttl + " (Bubble size ~ RR_sig)", fontweight="bold"); ax.grid(alpha=0.3)
    plt.tight_layout()
    plt.savefig(os.path.join(P9_CHARTS, "pareto_frontier.png"), dpi=140); plt.close()

    # Chart 8: corr_vs_v122.png
    fig, axes = plt.subplots(1, 2, figsize=(13, 5.5))
    c_names = ["S1_CoreV3B_E2", "S3_GHostH1_E2", "S4_TrendPB_E1", "S5_RangeBar15_E3", "S6_LimitEMA20_E1",
               champ_nm, "v122_Trio", "v122_Penta"]
    d_vecs = [convex_metrics(tr_map[x][1.0])["daily_r"] for x in c_names[:-2]] + [
        baselines["Flagship_Trio"]["metrics"]["daily_r"],
        baselines["Flagship_Penta"]["metrics"]["daily_r"],
    ]
    cmat = np.corrcoef(np.vstack(d_vecs))
    im = axes[0].imshow(cmat, cmap="coolwarm", vmin=-1.0, vmax=1.0)
    axes[0].set_xticks(range(len(c_names))); axes[0].set_xticklabels([x[:10] for x in c_names], rotation=45, ha="right", fontsize=7.5)
    axes[0].set_yticks(range(len(c_names))); axes[0].set_yticklabels([x[:12] for x in c_names], fontsize=7.5)
    for i in range(len(c_names)):
        for j in range(len(c_names)):
            axes[0].text(j, i, f"{cmat[i, j]:+.2f}", ha="center", va="center", fontsize=7)
    axes[0].set_title("Daily R Correlation Matrix (Phase 9 vs v1.22)", fontweight="bold")

    eq_p = baselines["Flagship_Penta"]["metrics"]["eq_d"]
    eq_sc = convex_metrics(tr_map[champ_nm][1.0])["eq_d"]
    eq_cb = convex_metrics(simulate_multi_portfolio({"Penta": t_penta, "SC": t_champ}, cap=0.0, weights={"SC": 0.5})["trades"])["eq_d"]
    axes[1].plot(dates_d, eq_p, label="v1.22 Flagship Penta Solo", lw=1.6, color="#3b82f6")
    axes[1].plot(dates_d, eq_sc, label=f"{champ_nm} Solo", lw=1.6, color="#22c55e")
    axes[1].plot(dates_d, eq_cb, label="Combined Penta + 0.5x Sniper Convex", lw=1.9, color="#f59e0b")
    axes[1].set_title("Equity Synergy: v1.22 Penta vs Sniper Convex", fontweight="bold")
    axes[1].set_ylabel("Cumulative R"); axes[1].legend(fontsize=8); axes[1].grid(alpha=0.3)
    plt.tight_layout()
    plt.savefig(os.path.join(P9_CHARTS, "corr_vs_v122.png"), dpi=140); plt.close()

    log(f"\n[Axis 7 completed in {time.time() - t0:.1f}s — 8 PNG charts saved to research/lab/phase9/charts/]")
    with open(os.path.join(P9_RES, "p9_axis7_tournament.txt"), "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    with open(os.path.join(P9_RES, "p9_axis7_tournament.pkl"), "wb") as f:
        pickle.dump(dict(tr_map=tr_map, mc_map=mc_map, plateaus=plateaus), f)


if __name__ == "__main__":
    main()
