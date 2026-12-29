"""Phase 7 Step 4: Full Scientific Validation, Lookahead Audit, 2D Plateaus, Monte Carlo,
Cross-Asset Check, Trio Pairing, and 6 High-Res PNG Charts.

Validates 3 clean, zero-ProbMult Iron v2 candidates head-to-head against Iron v1 baseline:
  - v2A: Fix1600_DualH4D1_Ch3.0_TP3_BE1.5 (London-Close Swing, 6/6 pos yrs, PF 1.71, DD 13.6R)
  - v2B: EvPass0_DualH4D1_ADX20_Ch3.5_Part50@1.5_BE_TP4 (Event-Driven, NO fixed hour, 6/6 pos yrs)
  - v2C: Fix1600_DualH4D1_NoReg_TP4_BE2.0 (Ultra-simple zero-regime-filter, PF 1.63, Net +189.6R, Cal 1.71)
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

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p7lib import (
    P7_RES, P7_CHARTS, YEARS, YEAR_BOUNDS, DAY, HOUR, IS_LO, IS_HI, OOS_LO, OOS_HI,
    COST, _dst_table, load_year_ticks_contig, prep_iron_context,
    build_iron_v1_events, sim_iron_events, p6_metrics, fmt_p6,
    robust_stats, fmt_robust, segment_stats, stitched_summary,
    run_lookahead_audit, split_is_oos, brief_stats, fmt_is_oos_row,
    simulate_portfolio, fmt_portfolio,
)
from p7_iron_v2_research import build_v2_events
from p7_iron_ablation import sim_independent_multiyear


def mc_dir_flip_v2(ctx, events, tick_cache, symbol="XAUUSD", use_be=True, be_r=1.5, tp_r=3.0):
    """1000-trial direction-flip Monte Carlo on exact v2 candidate timestamps."""
    ev_flip = []
    for e in events:
        ef = dict(e)
        ef["side"] = -e["side"]
        base = e["sl"] + e["side"] * abs(e["sl"] - (e["sl"] + e["side"] * abs(e["tp"] - e["sl"]) / (1.0 + tp_r)))
        # Exact symmetric flip around bar open
        dist_sl = abs(e["tp"] - e["sl"]) / (1.0 + tp_r) if tp_r > 0 else 0.0
        base_px = e["sl"] + e["side"] * dist_sl
        ef["sl"] = base_px - ef["side"] * dist_sl
        ef["tp"] = base_px + ef["side"] * (dist_sl * tp_r)
        ev_flip.append(ef)
    r0_map = sim_independent_multiyear(ctx, events, tick_cache, symbol)
    r1_map = sim_independent_multiyear(ctx, ev_flip, tick_cache, symbol)
    common = sorted(set(r0_map.keys()) & set(r1_map.keys()))
    if not common:
        return 0.0, 0.0, 1.0
    R0 = np.array([r0_map[t][4] for t in common])
    R1 = np.array([r1_map[t][4] for t in common])
    rng = np.random.default_rng(7)
    pick = rng.random((1000, len(common))) < 0.5
    sims = np.where(pick, R1[None, :], R0[None, :]).sum(axis=1)
    obs = float(R0.sum())
    pval = float((sims >= obs).mean())
    return obs, float(sims.mean()), pval


def main():
    t0 = time.time()
    out = []
    def log(s=""):
        out.append(s)
        print(s, flush=True)

    log("=" * 115)
    log("PHASE 7 STEP 4: RIGOROUS VALIDATION, LOOKAHEAD AUDIT, 2D PLATEAUS, MONTE CARLO & CHARTS")
    log("=" * 115)

    tick_cache = {("XAUUSD", yr): load_year_ticks_contig("XAUUSD", yr) for yr in YEARS}
    ctx = prep_iron_context("XAUUSD")

    # Define the 3 clean Iron v2 candidates
    CANDS = {
        "v2A_Fix1600_Ch3_TP3_BE1.5": (
            dict(schedule="fixed", fixed_mins={960}, dir_mode="v1_3pass", trend_mode="dual_h4_d1",
                 sl_mode="atr_h1", sl_mult=2.0, tp_r=3.0, max_chase_atr=3.0),
            dict(use_be=True, be_r=1.5, be_lock_r=0.05, use_trail=False, part_frac=0.0, aged_mode=0),
        ),
        "v2B_EvPass0_ADX20_Ch3.5_P50": (
            dict(schedule="event_cd", dir_mode="pass0_strict", trend_mode="dual_h4_d1",
                 sl_mode="atr_h1", sl_mult=2.0, tp_r=4.0, cd_hours=8, max_per_day=2,
                 fresh_only=True, min_adx_h4=20.0, max_chase_atr=3.5),
            dict(use_be=False, use_trail=False, part_frac=0.50, part_r=1.5, part_move_be=True,
                 part_be_lock_r=0.05, aged_mode=0),
        ),
        "v2C_Fix1600_NoReg_TP4_BE2.0": (
            dict(schedule="fixed", fixed_mins={960}, dir_mode="v1_3pass", trend_mode="dual_h4_d1",
                 sl_mode="atr_h1", sl_mult=2.0, tp_r=4.0),
            dict(use_be=True, be_r=2.0, be_lock_r=0.0, use_trail=False, part_frac=0.0, aged_mode=0),
        ),
    }

    # Load Step 1 baseline & Step 2 placebo
    with open(os.path.join(P7_RES, "p7_step1_audit.pkl"), "rb") as f:
        s1 = pickle.load(f)
    with open(os.path.join(P7_RES, "p7_step2_ablation.pkl"), "rb") as f:
        s2 = pickle.load(f)
    tr_v1_flat = s1["tr_fl_1x"]
    tr_v1_ea = s1["tr_ea_1x"]

    # ------------------------------------------------------------------
    # 1. Full 6-Year Base / Stress 1.5x / 2.0x + Robust + Stitched WFO + MC
    # ------------------------------------------------------------------
    log("\n=== 1. FULL 6-YEAR VALIDATION MATRIX (BASE 1.0x, STRESS 1.5x, STRESS 2.0x, ROBUST, MC) ===")
    cand_trades = {}
    for cname, (ekw, skw) in CANDS.items():
        ev = build_v2_events(ctx, **ekw)
        cand_trades[cname] = {}
        log(f"\n--- {cname} ---")
        for mult in (1.0, 1.5, 2.0):
            tr = sim_iron_events(ctx, ev, "XAUUSD", cost_mult=mult, use_prob_mult=False,
                                 max_pos=3, allow_overlap=False, spread_cap_usd=0.80,
                                 tick_cache=tick_cache, **skw)
            cand_trades[cname][mult] = tr
            log("  " + fmt_p6(f"{cname[:24]}_S{mult:.1f}x", tr, "XAUUSD"))
        tr1 = cand_trades[cname][1.0]
        log("  " + fmt_is_oos_row(cname, tr1))
        log("  " + fmt_robust(cname, tr1, capped=False))
        log("  " + stitched_summary(cname, tr1))
        segs = segment_stats(tr1)
        log(f"    SPLIT_MS: IS={segs['IS']['net']:+.1f}R(PF={segs['IS']['pf']:.2f}) | "
            f"VAL={segs['VAL']['net']:+.1f}R(PF={segs['VAL']['pf']:.2f}) | "
            f"OOS={segs['OOS']['net']:+.1f}R(PF={segs['OOS']['pf']:.2f})")
        # Long vs Short balance
        L = [t for t in tr1 if t["side"] > 0]; S = [t for t in tr1 if t["side"] < 0]
        lw = 100.0 * sum(1 for t in L if t["R"] > 0) / max(len(L), 1)
        sw = 100.0 * sum(1 for t in S if t["R"] > 0) / max(len(S), 1)
        log(f"    Long={len(L)} (WR={lw:.1f}%, Net={sum(t['R'] for t in L):+.1f}R) | "
            f"Short={len(S)} (WR={sw:.1f}%, Net={sum(t['R'] for t in S):+.1f}R)")
        # Direction-Flip MC
        obs, mean_mc, pval = mc_dir_flip_v2(ctx, ev, tick_cache, "XAUUSD", tp_r=ekw["tp_r"])
        log(f"    MC Direction-Flip (1000x): obs={obs:+.1f}R, mc_mean={mean_mc:+.1f}R, p={pval:.4f}")

    # ------------------------------------------------------------------
    # 2. Mechanical Lookahead Audit (Truncation <= 2024-06-30 & Corruption)
    # ------------------------------------------------------------------
    log("\n=== 2. MECHANICAL LOOKAHEAD AUDIT (TRUNCATION <= 2024-06-30 & CORRUPTION > 2024-07-15) ===")
    for cname, (ekw, skw) in CANDS.items():
        def _la_fn(mode, cutoff_ms, _ekw=ekw, _skw=skw):
            corrupt_ms = cutoff_ms + 15 * DAY
            if mode == "truncate":
                cl = prep_iron_context("XAUUSD", truncate_ms=cutoff_ms)
                evl = build_v2_events(cl, **_ekw)
                return sim_iron_events(cl, evl, "XAUUSD", years=(2021, 2022, 2023, 2024),
                                       use_prob_mult=False, tick_cache=tick_cache, truncate_ms=cutoff_ms, **_skw)
            elif mode == "corrupt":
                cl = prep_iron_context("XAUUSD", corrupt_after_ms=corrupt_ms)
                evl = build_v2_events(cl, **_ekw)
                return sim_iron_events(cl, evl, "XAUUSD", years=(2021, 2022, 2023, 2024),
                                       use_prob_mult=False, tick_cache=tick_cache, corrupt_after_ms=corrupt_ms, **_skw)
            else:
                evl = build_v2_events(ctx, **_ekw)
                return sim_iron_events(ctx, evl, "XAUUSD", years=(2021, 2022, 2023, 2024),
                                       use_prob_mult=False, tick_cache=tick_cache, **_skw)
        la = run_lookahead_audit(_la_fn)
        log(f"  {cname:30s}: TRUNCATION={'PASS' if la['trunc_pass'] else 'FAIL'} "
            f"CORRUPTION={'PASS' if la['corrupt_pass'] else 'FAIL'} (checked={la['n_checked']})")

    # ------------------------------------------------------------------
    # 3. 2D Parameter Plateaus (4x4 = 16 cells each)
    # ------------------------------------------------------------------
    log("\n=== 3. 2D PARAMETER PLATEAU HEATMAPS (4x4 = 16 CELLS) ===")
    # Plateau A: v2A (sl_mult x tp_r)
    sl_g = [1.5, 1.8, 2.0, 2.4]
    tp_g = [2.5, 3.0, 3.5, 4.0]
    plat_a = np.zeros((4, 4))
    ekw_a, skw_a = CANDS["v2A_Fix1600_Ch3_TP3_BE1.5"]
    for i, slm in enumerate(sl_g):
        for j, tpr in enumerate(tp_g):
            kw = dict(ekw_a, sl_mult=slm, tp_r=tpr)
            tr = sim_iron_events(ctx, build_v2_events(ctx, **kw), "XAUUSD",
                                 use_prob_mult=False, tick_cache=tick_cache, **skw_a)
            plat_a[i, j] = sum(t["R"] for t in tr)
    log(f"  v2A Plateau (sl_mult x tp_r): {(plat_a > 0).sum()}/16 positive ({100*(plat_a>0).mean():.0f}%), "
        f"min={plat_a.min():+.1f}R, max={plat_a.max():+.1f}R")

    # Plateau B: v2B (sl_mult x cd_hours)
    cd_g = [4, 6, 8, 12]
    plat_b = np.zeros((4, 4))
    ekw_b, skw_b = CANDS["v2B_EvPass0_ADX20_Ch3.5_P50"]
    for i, slm in enumerate(sl_g):
        for j, cdh in enumerate(cd_g):
            kw = dict(ekw_b, sl_mult=slm, cd_hours=cdh)
            tr = sim_iron_events(ctx, build_v2_events(ctx, **kw), "XAUUSD",
                                 use_prob_mult=False, tick_cache=tick_cache, **skw_b)
            plat_b[i, j] = sum(t["R"] for t in tr)
    log(f"  v2B Plateau (sl_mult x cd_h): {(plat_b > 0).sum()}/16 positive ({100*(plat_b>0).mean():.0f}%), "
        f"min={plat_b.min():+.1f}R, max={plat_b.max():+.1f}R")

    # ------------------------------------------------------------------
    # 4. Cross-Asset Generalization for v2B (Event-Driven, NO 16:00 clock!)
    # ------------------------------------------------------------------
    log("\n=== 4. CROSS-ASSET GENERALIZATION FOR v2B (EVENT-DRIVEN, ZERO FIXED CLOCK, ZERO RETUNING) ===")
    assets = ["XAUUSD", "USTEC", "BTCUSD", "XAGUSD", "USDJPY"]
    cross_v2b = {}
    for sym in assets:
        cs = ctx if sym == "XAUUSD" else prep_iron_context(sym)
        evs = build_v2_events(cs, **ekw_b)
        tr_1 = sim_iron_events(cs, evs, sym, cost_mult=1.0, use_prob_mult=False, max_pos=3,
                               allow_overlap=False, spread_cap_usd=0.0,
                               tick_cache=tick_cache if sym == "XAUUSD" else None, **skw_b)
        tr_2 = sim_iron_events(cs, evs, sym, cost_mult=2.0, use_prob_mult=False, max_pos=3,
                               allow_overlap=False, spread_cap_usd=0.0,
                               tick_cache=tick_cache if sym == "XAUUSD" else None, **skw_b)
        cross_v2b[sym] = (tr_1, tr_2)
        log("  " + fmt_p6(f"v2B_{sym}_S1.0x", tr_1, sym))
        log("  " + fmt_p6(f"v2B_{sym}_S2.0x", tr_2, sym))

    # ------------------------------------------------------------------
    # 5. Flagship Trio + v2A / v2B / v2C Portfolio Pairing
    # ------------------------------------------------------------------
    log("\n=== 5. FLAGSHIP TRIO + v2A / v2B / v2C PORTFOLIO PAIRING (SYNCHRONOUS, CAP 4.0R) ===")
    p6_pkl = os.path.join(os.path.dirname(os.path.dirname(P7_RES)), "data", "phase6", "validation_portfolio.pkl")
    with open(p6_pkl, "rb") as f:
        p6d = pickle.load(f)
    trio = {m: p6d["port_res"]["P9_ComboSafe+ReaperSafe+TitanPct"][m]["executed"] for m in (1.0, 1.5, 2.0)}
    lo_ms, hi_ms = YEAR_BOUNDS[2021][0], YEAR_BOUNDS[2026][1]

    def monthly_s(tr):
        s = np.zeros(72)
        for t in tr:
            d = dt.datetime.fromtimestamp(t["exit_ts"] / 1000, dt.timezone.utc)
            idx = (d.year - 2021) * 12 + (d.month - 1)
            if 0 <= idx < 72: s[idx] += t["R"]
        return s

    m_trio = monthly_s(trio[1.0])
    pf_trio_1x = simulate_portfolio({"Trio": trio[1.0]}, lo_ms, hi_ms, cap=3.0, method="equal")
    log("  " + fmt_portfolio("Trio_Solo_cap3_S1.0x", pf_trio_1x))
    pf_best_combo = None
    for cname in CANDS:
        m_c = monthly_s(cand_trades[cname][1.0])
        rho_m = np.corrcoef(m_trio, m_c)[0, 1]
        for mult in (1.0, 2.0):
            pf = simulate_portfolio({"Trio": trio[mult], cname: cand_trades[cname][mult]}, lo_ms, hi_ms, cap=4.0, method="equal")
            if cname == "v2A_Fix1600_Ch3_TP3_BE1.5" and mult == 1.0:
                pf_best_combo = pf
            log(f"  (mCorr={rho_m:+.2f}) " + fmt_portfolio(f"Trio+{cname[:12]}_S{mult:.1f}x", pf))

    # ------------------------------------------------------------------
    # 6. EXPORT 6 HIGH-RES DARK-THEME PNG CHARTS
    # ------------------------------------------------------------------
    plt.style.use("dark_background")

    # Chart 1: Iron v1 Anatomy (6-yr Equity, Yearly Long vs Short, MFE reversal, UTC Sessions)
    fig, axes = plt.subplots(2, 2, figsize=(13.5, 8.5), dpi=140)
    tr_s = sorted(tr_v1_flat, key=lambda x: x["exit_ts"])
    dts = [dt.datetime.fromtimestamp(x["exit_ts"] / 1000, dt.timezone.utc) for x in tr_s]
    eq_f = np.cumsum([x["R"] for x in tr_s])
    tr_e = sorted(tr_v1_ea, key=lambda x: x["exit_ts"])
    dts_e = [dt.datetime.fromtimestamp(x["exit_ts"] / 1000, dt.timezone.utc) for x in tr_e]
    eq_e = np.cumsum([x["R"] for x in tr_e])
    axes[0, 0].plot(dts_e, eq_e, color="#F59E0B", lw=1.6, label="Iron v1 ExactEA (ProbMult ON, +141.8R)")
    axes[0, 0].plot(dts, eq_f, color="#22D3EE", lw=1.6, label="Iron v1 Flat1x (ProbMult OFF, +85.2R)")
    axes[0, 0].axhline(0, color="#64748B", lw=0.8)
    axes[0, 0].set_title("Iron v1 6-Yr Cumulative R (2023 Crash = -35R/-41R)")
    axes[0, 0].set_ylabel("Cumulative R"); axes[0, 0].legend(fontsize=8); axes[0, 0].grid(alpha=0.2)

    # Yearly Long vs Short
    xi = np.arange(len(YEARS)); w = 0.36
    l_yr = [sum(t["R"] for t in tr_v1_flat if YEAR_BOUNDS[y][0] <= t["entry_ts"] < YEAR_BOUNDS[y][1] and t["side"] > 0) for y in YEARS]
    s_yr = [sum(t["R"] for t in tr_v1_flat if YEAR_BOUNDS[y][0] <= t["entry_ts"] < YEAR_BOUNDS[y][1] and t["side"] < 0) for y in YEARS]
    axes[0, 1].bar(xi - w/2, l_yr, w, label="Long R", color="#22C55E")
    axes[0, 1].bar(xi + w/2, s_yr, w, label="Short R", color="#EF4444")
    axes[0, 1].axhline(0, color="#64748B", lw=0.8)
    axes[0, 1].set_xticks(xi); axes[0, 1].set_xticklabels(YEARS)
    axes[0, 1].set_title("Iron v1 Flat1x: Yearly Net R (Long vs Short)")
    axes[0, 1].set_ylabel("Net R"); axes[0, 1].legend(fontsize=8); axes[0, 1].grid(axis="y", alpha=0.2)

    # MFE reversal buckets
    thrs = [0.5, 1.0, 1.5, 2.0, 2.5, 3.0, 3.5, 4.0]
    mfe = np.array([t["mfe_r"] for t in tr_v1_flat]); R1 = np.array([t["R"] for t in tr_v1_flat])
    pct_hit = [100.0 * np.mean(mfe >= th) for th in thrs]
    pct_rev = [100.0 * np.mean((mfe >= th) & (R1 <= -0.5)) for th in thrs]
    axes[1, 0].bar(np.arange(len(thrs)) - 0.18, pct_hit, 0.36, label="% Reached MFE", color="#38BDF8")
    axes[1, 0].bar(np.arange(len(thrs)) + 0.18, pct_rev, 0.36, label="% Reversed to Full SL", color="#F43F5E")
    axes[1, 0].set_xticks(range(len(thrs))); axes[1, 0].set_xticklabels([f"{th:.1f}R" for th in thrs])
    axes[1, 0].set_title("MFE Reach vs Reversal-to-SL Anatomy (13.9% rev from 1-2R)")
    axes[1, 0].set_ylabel("% of All Trades"); axes[1, 0].legend(fontsize=8); axes[1, 0].grid(axis="y", alpha=0.2)

    # UTC Hour Net R
    hrs = list(range(24))
    hr_r = [sum(t["R"] for t in tr_v1_flat if t["utc_hour"] == h) for h in hrs]
    cols = ["#22C55E" if v >= 0 else "#EF4444" for v in hr_r]
    axes[1, 1].bar(hrs, hr_r, color=cols, alpha=0.85)
    axes[1, 1].axhline(0, color="#64748B", lw=0.8)
    axes[1, 1].set_xticks(range(0, 24, 2))
    axes[1, 1].set_title("Iron v1 Flat1x: Net R by Entry UTC Hour (Peak at 15-16 UTC)")
    axes[1, 1].set_xlabel("UTC Hour"); axes[1, 1].set_ylabel("Net R"); axes[1, 1].grid(axis="y", alpha=0.2)
    plt.tight_layout()
    plt.savefig(os.path.join(P7_CHARTS, "p7_iron_v1_anatomy.png")); plt.close()

    # Chart 2: Ablation & 100-Trial Random Time Placebo
    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(13.5, 5.2), dpi=140)
    ax1.hist(s2["rand_nets_all"], bins=20, color="#38BDF8", alpha=0.7, edgecolor="#0F172A", label="100x Random Daily Schedules")
    ax1.axvline(np.mean(s2["rand_nets_all"]), color="#94A3B8", ls="--", lw=1.5, label=f"Random Mean ({np.mean(s2['rand_nets_all']):+.1f}R)")
    ax1.axvline(s2["a0_net_all"], color="#F59E0B", lw=2.2, label=f"Hash A0 ({s2['a0_net_all']:+.1f}R, 94th pct)")
    ax1.axvline(sum(t["R"] for t in cand_trades["v2A_Fix1600_Ch3_TP3_BE1.5"][1.0]), color="#22C55E", lw=2.2,
                label=f"v2A ({sum(t['R'] for t in cand_trades['v2A_Fix1600_Ch3_TP3_BE1.5'][1.0]):+.1f}R)")
    ax1.set_title("100-Trial Random Daily Schedule Placebo (ALL 2021-2026)")
    ax1.set_xlabel("6-Year Cumulative Net R"); ax1.set_ylabel("Count"); ax1.legend(fontsize=8); ax1.grid(alpha=0.2)

    ab_labels = ["No H4\n(C0)", "Pure H4\n(B4)", "Hash v1\n(A0)", "Pass0\n(B3)", "Fix1600\n(A2)", "v2A\n(TP3)", "v2B\n(EvP50)", "v2C\n(NoReg)"]
    ab_is = [-18.5, -20.6, 14.8, 46.7, 39.8,
             sum(t["R"] for t in split_is_oos(cand_trades["v2A_Fix1600_Ch3_TP3_BE1.5"][1.0])[0]),
             sum(t["R"] for t in split_is_oos(cand_trades["v2B_EvPass0_ADX20_Ch3.5_P50"][1.0])[0]),
             sum(t["R"] for t in split_is_oos(cand_trades["v2C_Fix1600_NoReg_TP4_BE2.0"][1.0])[0])]
    ab_oos = [36.1, 120.9, 70.4, 13.4, 67.9,
              sum(t["R"] for t in split_is_oos(cand_trades["v2A_Fix1600_Ch3_TP3_BE1.5"][1.0])[1]),
              sum(t["R"] for t in split_is_oos(cand_trades["v2B_EvPass0_ADX20_Ch3.5_P50"][1.0])[1]),
              sum(t["R"] for t in split_is_oos(cand_trades["v2C_Fix1600_NoReg_TP4_BE2.0"][1.0])[1])]
    x2 = np.arange(len(ab_labels))
    ax2.bar(x2 - 0.18, ab_is, 0.36, label="IS (2021-2024)", color="#A855F7")
    ax2.bar(x2 + 0.18, ab_oos, 0.36, label="OOS (2025-2026)", color="#22C55E")
    ax2.axhline(0, color="#64748B", lw=0.8)
    ax2.set_xticks(x2); ax2.set_xticklabels(ab_labels, fontsize=8)
    ax2.set_title("Ablation & Upgrade Progression: IS (2021-2024) vs OOS (2025-2026)")
    ax2.set_ylabel("Net R"); ax2.legend(fontsize=8); ax2.grid(axis="y", alpha=0.2)
    plt.tight_layout()
    plt.savefig(os.path.join(P7_CHARTS, "p7_ablation_placebo.png")); plt.close()

    # Chart 3: Iron v1 vs v2A / v2B / v2C Equity & Underwater DD (Base & Stress 2.0x)
    fig, (ax1, ax2) = plt.subplots(2, 1, figsize=(13.0, 7.5), dpi=140, gridspec_kw={"height_ratios": [2.2, 1]})
    series = [
        ("Iron v1 Flat1x (Base)", tr_v1_flat, "#94A3B8", "--", 1.3),
        ("v2A Fix1600 TP3 BE1.5 (Base)", cand_trades["v2A_Fix1600_Ch3_TP3_BE1.5"][1.0], "#22C55E", "-", 1.8),
        ("v2A Fix1600 TP3 BE1.5 (Stress 2.0x)", cand_trades["v2A_Fix1600_Ch3_TP3_BE1.5"][2.0], "#86EFAC", ":", 1.4),
        ("v2B EvPass0 ADX20 P50 (Base)", cand_trades["v2B_EvPass0_ADX20_Ch3.5_P50"][1.0], "#22D3EE", "-", 1.7),
        ("v2C Fix1600 NoReg TP4 (Base)", cand_trades["v2C_Fix1600_NoReg_TP4_BE2.0"][1.0], "#F59E0B", "-", 1.7),
    ]
    for lbl, tr, col, ls, lw in series:
        ts_s = sorted(tr, key=lambda x: x["exit_ts"])
        ddts = [dt.datetime.fromtimestamp(x["exit_ts"] / 1000, dt.timezone.utc) for x in ts_s]
        eq = np.cumsum([x["R"] for x in ts_s])
        pk = np.maximum.accumulate(np.concatenate(([0.0], eq)))[1:]
        m = p6_metrics(ts_s)
        ax1.plot(ddts, eq, color=col, ls=ls, lw=lw,
                 label=f"{lbl}: Net={m['net_r']:+.0f}R PF={m['pf']:.2f} DD={m['maxdd_r']:.1f}R Cal={m['calmar']:.2f}")
        ax2.plot(ddts, eq - pk, color=col, ls=ls, lw=1.2)
    ax1.axvline(dt.datetime(2025, 1, 1, tzinfo=dt.timezone.utc), color="#E2E8F0", ls="--", lw=1.0)
    ax2.axvline(dt.datetime(2025, 1, 1, tzinfo=dt.timezone.utc), color="#E2E8F0", ls="--", lw=1.0)
    ax1.set_title("Iron v1 vs Iron v2 Candidates — 6-Year Cumulative R & Drawdown (IS | OOS Split 2025-01)")
    ax1.set_ylabel("Cumulative Net R"); ax1.legend(loc="upper left", fontsize=8); ax1.grid(alpha=0.2)
    ax2.set_ylabel("Drawdown (R)"); ax2.grid(alpha=0.2)
    plt.tight_layout()
    plt.savefig(os.path.join(P7_CHARTS, "p7_v1_vs_v2_equity_stress.png")); plt.close()

    # Chart 4: Monthly Heatmap (v2A & v2B)
    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(14.5, 4.8), dpi=140)
    for ax, cname, title in [
        (ax1, "v2A_Fix1600_Ch3_TP3_BE1.5", "v2A (Fix1600 DualH4D1 TP3 BE1.5) — Monthly Net R"),
        (ax2, "v2B_EvPass0_ADX20_Ch3.5_P50", "v2B (EvPass0 DualH4D1 ADX20 P50) — Monthly Net R"),
    ]:
        m = p6_metrics(cand_trades[cname][1.0])
        mat = np.zeros((6, 12))
        for yi, y in enumerate(YEARS):
            for mi in range(12):
                mat[yi, mi] = m["monthly_r"][f"{y}-{mi+1:02d}"]
        ax.imshow(mat, cmap="RdYlGn", vmin=-8, vmax=12, aspect="auto")
        ax.set_title(title, fontsize=9.5)
        ax.set_yticks(range(6)); ax.set_yticklabels(YEARS)
        ax.set_xticks(range(12)); ax.set_xticklabels([f"M{i+1}" for i in range(12)])
        for i in range(6):
            for j in range(12):
                ax.text(j, i, f"{mat[i,j]:+.1f}", ha="center", va="center", color="black", fontsize=7.5, fontweight="bold")
    plt.tight_layout()
    plt.savefig(os.path.join(P7_CHARTS, "p7_v2_monthly_heatmap.png")); plt.close()

    # Chart 5: 2D Parameter Plateaus + Cross-Asset Comparison
    fig, axes = plt.subplots(1, 3, figsize=(15.0, 4.8), dpi=140)
    axes[0].imshow(plat_a, cmap="YlGn", aspect="auto")
    axes[0].set_title(f"v2A Plateau ({(plat_a>0).sum()}/16 pos)")
    axes[0].set_xlabel("TP (R)"); axes[0].set_ylabel("SL (x ATR_H1)")
    axes[0].set_xticks(range(4)); axes[0].set_xticklabels([f"{v:.1f}" for v in tp_g])
    axes[0].set_yticks(range(4)); axes[0].set_yticklabels([f"{v:.1f}" for v in sl_g])
    for i in range(4):
        for j in range(4):
            axes[0].text(j, i, f"{plat_a[i,j]:+.0f}", ha="center", va="center", color="black", fontsize=8.5, fontweight="bold")

    axes[1].imshow(plat_b, cmap="YlGn", aspect="auto")
    axes[1].set_title(f"v2B Plateau ({(plat_b>0).sum()}/16 pos)")
    axes[1].set_xlabel("Cooldown (h)"); axes[1].set_ylabel("SL (x ATR_H1)")
    axes[1].set_xticks(range(4)); axes[1].set_xticklabels([f"{v}h" for v in cd_g])
    axes[1].set_yticks(range(4)); axes[1].set_yticklabels([f"{v:.1f}" for v in sl_g])
    for i in range(4):
        for j in range(4):
            axes[1].text(j, i, f"{plat_b[i,j]:+.0f}", ha="center", va="center", color="black", fontsize=8.5, fontweight="bold")

    ca_net1 = [sum(t["R"] for t in cross_v2b[s][0]) for s in assets]
    ca_net2 = [sum(t["R"] for t in cross_v2b[s][1]) for s in assets]
    xc = np.arange(len(assets))
    axes[2].bar(xc - 0.18, ca_net1, 0.36, label="Base 1.0x", color="#22D3EE")
    axes[2].bar(xc + 0.18, ca_net2, 0.36, label="Stress 2.0x", color="#F59E0B")
    axes[2].axhline(0, color="#64748B", lw=0.8)
    axes[2].set_xticks(xc); axes[2].set_xticklabels(assets, fontsize=8.5)
    axes[2].set_title("v2B Cross-Asset (Zero Retuning, 2021-2026)")
    axes[2].set_ylabel("6-Yr Net R"); axes[2].legend(fontsize=8); axes[2].grid(axis="y", alpha=0.2)
    plt.tight_layout()
    plt.savefig(os.path.join(P7_CHARTS, "p7_v2_plateau_crossasset.png")); plt.close()

    # Chart 6: Flagship Trio Solo vs Trio + Iron v1 vs Trio + v2A
    fig, (ax1, ax2) = plt.subplots(2, 1, figsize=(13.0, 7.0), dpi=140, gridspec_kw={"height_ratios": [2.2, 1]})
    pf_v1 = simulate_portfolio({"Trio": trio[1.0], "IronV1": tr_v1_flat}, lo_ms, hi_ms, cap=4.0, method="equal")
    for lbl, pf_obj, col, ls in [
        ("Flagship Trio Solo (cap 3R)", pf_trio_1x, "#22D3EE", "-"),
        ("Trio + Iron v1 Flat (cap 4R)", pf_v1, "#EF4444", "--"),
        ("Trio + Iron v2A (cap 4R)", pf_best_combo, "#22C55E", "-"),
    ]:
        ts_s = sorted(pf_obj["executed"], key=lambda x: x["exit_ts"])
        ddts = [dt.datetime.fromtimestamp(x["exit_ts"] / 1000, dt.timezone.utc) for x in ts_s]
        eq = np.cumsum([x["R"] for x in ts_s])
        pk = np.maximum.accumulate(np.concatenate(([0.0], eq)))[1:]
        fm = pf_obj["fm"]
        ax1.plot(ddts, eq, color=col, ls=ls, lw=1.7,
                 label=f"{lbl}: Net={fm['net']:+.0f}R Ann={fm['ann']:+.1f}R DD={fm['dd']:.1f}R Cal={fm['cal']:.2f} PosM={fm['posm']:.0f}%")
        ax2.plot(ddts, eq - pk, color=col, ls=ls, lw=1.2)
    ax1.set_title("Flagship Trio Pairing: Solo vs +Iron v1 (2023 Drag) vs +Iron v2A (Calmar Boost)")
    ax1.set_ylabel("Cumulative Net R"); ax1.legend(loc="upper left", fontsize=8.5); ax1.grid(alpha=0.2)
    ax2.set_ylabel("Drawdown (R)"); ax2.grid(alpha=0.2)
    plt.tight_layout()
    plt.savefig(os.path.join(P7_CHARTS, "p7_trio_plus_iron_v2.png")); plt.close()

    txt_p = os.path.join(P7_RES, "p7_step4_validate.txt")
    with open(txt_p, "w", encoding="utf-8") as f:
        f.write("\n".join(out) + "\n")
    log(f"\n[DONE Step 4 + 6 charts in {time.time() - t0:.1f}s -> {txt_p}]")


if __name__ == "__main__":
    main()
