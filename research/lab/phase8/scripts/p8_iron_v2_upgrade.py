"""Phase 8 Pillar 1B: Structural Upgrade Research & Full Validation for Iron Stops v2 -> v3 Candidates.

STRICT ANTI-OVERFIT DISCIPLINE:
  - All candidate selection is strictly on IS (2021-2024) using Curve Quality + Robustness.
  - OOS (2025-2026), Stress 1.5x/2.0x, Lookahead (TRUNCATION & CORRUPTION), 2D Plateau,
    Bootstrap 95% CI, and MC Direction-Flip are evaluated UNTOUCHED.
  - Every tested variant is logged honestly to phase8/results/p8_iron_v2_upgrade.txt.
  - Generates high-res comparison PNG -> phase8/charts/p8_iron_upgrade_compare.png.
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
from p8lib import (
    P8_RES, P8_CHARTS, YEARS, YEAR_BOUNDS, DAY, HOUR, FULL_LO, FULL_HI, IS_LO, IS_HI,
    load_year_ticks_contig, curve_metrics, fmt_curve_row, bootstrap_ci, drop_top5,
    run_lookahead_audit, plot_monthly_heatmap,
)
from p7lib import prep_iron_context, sim_iron_events, split_is_oos, brief_stats
from p7_iron_v2_research import build_v2_events


def is_curve_score(trades):
    """Strict IS (2021-2024) composite score rewarding Calmar, low Stagnation, low ZeroWinM, high PosM%."""
    tr_is = [t for t in trades if IS_LO <= t["exit_ts"] < IS_HI]
    if len(tr_is) < 120:
        return -999.0
    m = curve_metrics(tr_is, "XAUUSD", start_ms=IS_LO, end_ms=IS_HI)
    if m["net_r"] <= 0 or m["pf"] < 1.15:
        return -999.0
    pos_is_y = sum(1 for y in (2021, 2022, 2023, 2024) if m["years"][y]["net"] > 0)
    # 48 IS months
    m_is_w = sum(1 for y in (2021, 2022, 2023, 2024) for mo in range(1, 13) if m["monthly_w"][f"{y}-{mo:02d}"] == 0)
    m_is_p = sum(1 for y in (2021, 2022, 2023, 2024) for mo in range(1, 13) if m["monthly_r"][f"{y}-{mo:02d}"] > 0)
    cal_is = (m["net_r"] / 4.0) / max(m["maxdd_r"], 1.0)
    return (
        cal_is * 12.0
        + pos_is_y * 2.5
        + (m_is_p / 48.0) * 10.0
        - (m["max_stag_d"] / 100.0) * 3.0
        - (m_is_w / 48.0) * 12.0
        - max(m["max_cl"] - 8, 0) * 0.25
    )


def main():
    t0 = time.time()
    lines = []
    def log(s=""):
        lines.append(s)
        print(s, flush=True)

    log("=" * 140)
    log("PHASE 8 PILLAR 1B: IRON STOPS v2 STRUCTURAL RE-ARCHITECTURE (RANKED STRICTLY ON IS 2021-2024, OOS 2025-2026 UNTOUCHED)")
    log("=" * 140)

    tick_cache = {("XAUUSD", yr): load_year_ticks_contig("XAUUSD", yr) for yr in YEARS}
    ctx = prep_iron_context("XAUUSD")

    def run_cfg(ev_kw, sim_kw, cost_mult=1.0, trunc_ms=None, corr_ms=None):
        ev = build_v2_events(ctx, **ev_kw)
        kw = dict(
            cost_mult=cost_mult, use_prob_mult=False, max_pos=3, allow_overlap=False,
            spread_cap_usd=0.80, use_be=True, be_r=2.0, be_lock_r=0.0,
            use_trail=False, aged_mode=0, tick_cache=tick_cache,
            truncate_ms=trunc_ms, corrupt_after_ms=corr_ms,
        )
        kw.update(sim_kw)
        return sim_iron_events(ctx, ev, "XAUUSD", **kw)

    base_ev = dict(schedule="fixed", fixed_mins={960}, dir_mode="v1_3pass",
                   trend_mode="dual_h4_d1", sl_mode="atr_h1", sl_mult=2.0, tp_r=4.0)
    tr_base = run_cfg(base_ev, {})
    log("  [BASELINE] " + fmt_curve_row("Iron_v2_Base(TP4_BE2)", tr_base, "XAUUSD"))

    all_cands = []

    # ==================================================================
    # TRACK 1A: BREAKING THE ALL-OR-NOTHING 4.0R TP TRAP
    # ==================================================================
    log("\n=== TRACK 1A: PAYOFF RE-ARCHITECTURE (PARTIAL TP + MODERATE TP + RATCHET TRAIL) ===")
    t1a_specs = [
        # Moderate Fixed TP + proportional BE
        ("1A_TP2.0_BE1.0",           dict(base_ev, tp_r=2.0), dict(use_be=True, be_r=1.0, be_lock_r=0.05)),
        ("1A_TP2.5_BE1.25",          dict(base_ev, tp_r=2.5), dict(use_be=True, be_r=1.25, be_lock_r=0.05)),
        ("1A_TP3.0_BE1.5",           dict(base_ev, tp_r=3.0), dict(use_be=True, be_r=1.5, be_lock_r=0.05)),
        ("1A_TP3.0_BE1.5_NoLock",    dict(base_ev, tp_r=3.0), dict(use_be=True, be_r=1.5, be_lock_r=0.0)),
        ("1A_TP2.5_NoBE",            dict(base_ev, tp_r=2.5), dict(use_be=False)),
        ("1A_TP3.0_NoBE",            dict(base_ev, tp_r=3.0), dict(use_be=False)),
        # Partial TP 50% + BE + Runner TP
        ("1A_P50@1.5_BE_TP3.5",      dict(base_ev, tp_r=3.5), dict(use_be=False, part_frac=0.50, part_r=1.5, part_move_be=True, part_be_lock_r=0.05)),
        ("1A_P50@1.5_BE_TP4.0",      dict(base_ev, tp_r=4.0), dict(use_be=False, part_frac=0.50, part_r=1.5, part_move_be=True, part_be_lock_r=0.05)),
        ("1A_P50@1.5_BE_TP5.0",      dict(base_ev, tp_r=5.0), dict(use_be=False, part_frac=0.50, part_r=1.5, part_move_be=True, part_be_lock_r=0.05)),
        ("1A_P50@2.0_BE_TP4.0",      dict(base_ev, tp_r=4.0), dict(use_be=False, part_frac=0.50, part_r=2.0, part_move_be=True, part_be_lock_r=0.05)),
        ("1A_P50@2.0_BE_TP5.0",      dict(base_ev, tp_r=5.0), dict(use_be=False, part_frac=0.50, part_r=2.0, part_move_be=True, part_be_lock_r=0.05)),
        ("1A_P40@1.5_BE_TP4.0",      dict(base_ev, tp_r=4.0), dict(use_be=False, part_frac=0.40, part_r=1.5, part_move_be=True, part_be_lock_r=0.05)),
        ("1A_P60@1.5_BE_TP4.0",      dict(base_ev, tp_r=4.0), dict(use_be=False, part_frac=0.60, part_r=1.5, part_move_be=True, part_be_lock_r=0.05)),
        # Partial TP 50% + Runner Chandelier Trail
        ("1A_P50@1.5_BE_Tr1.0R",     dict(base_ev, tp_r=0.0), dict(use_be=False, part_frac=0.50, part_r=1.5, part_move_be=True, use_trail=True, trail_start_r=2.0, trail_dist_r=1.0, lock_r=0.5)),
        ("1A_P50@1.5_BE_Tr1.2R",     dict(base_ev, tp_r=0.0), dict(use_be=False, part_frac=0.50, part_r=1.5, part_move_be=True, use_trail=True, trail_start_r=2.0, trail_dist_r=1.2, lock_r=0.5)),
        ("1A_P50@2.0_BE_Tr1.0R",     dict(base_ev, tp_r=0.0), dict(use_be=False, part_frac=0.50, part_r=2.0, part_move_be=True, use_trail=True, trail_start_r=2.5, trail_dist_r=1.0, lock_r=1.0)),
        # Progressive Lock-in without partial (single order, super clean in MT5!)
        ("1A_TP4_BE1.5_Lock1@2.5",   dict(base_ev, tp_r=4.0), dict(use_be=True, be_r=1.5, use_trail=True, trail_start_r=2.5, trail_dist_r=1.2, lock_r=1.0, remove_tp_on_trail=False)),
        ("1A_TP4_BE1.5_Lock1.5@3.0", dict(base_ev, tp_r=4.0), dict(use_be=True, be_r=1.5, use_trail=True, trail_start_r=3.0, trail_dist_r=1.2, lock_r=1.5, remove_tp_on_trail=False)),
        ("1A_TP4_BE2.0_Lock1@2.5",   dict(base_ev, tp_r=4.0), dict(use_be=True, be_r=2.0, use_trail=True, trail_start_r=2.5, trail_dist_r=1.0, lock_r=1.0, remove_tp_on_trail=False)),
        ("1A_NoTP_BE1.5_Tr1.0R",     dict(base_ev, tp_r=0.0), dict(use_be=True, be_r=1.5, use_trail=True, trail_start_r=2.0, trail_dist_r=1.0, lock_r=0.5)),
    ]
    for nm, ekw, skw in t1a_specs:
        tr = run_cfg(ekw, skw)
        sc = is_curve_score(tr)
        log("  " + fmt_curve_row(nm, tr, "XAUUSD") + f"  [IS_sc={sc:+.1f}]")
        all_cands.append((sc, nm, ekw, skw, tr))

    # ==================================================================
    # TRACK 1B: QUALITY DENSITY EXPANSION (MULTI-SESSION & EVENT-DRIVEN + PARTIAL/LOCK)
    # ==================================================================
    log("\n=== TRACK 1B: QUALITY DENSITY EXPANSION (MULTI-SESSION & EVENT-DRIVEN) ===")
    t1b_specs = [
        ("1B_1330+1600_P50@1.5_TP4",   dict(base_ev, fixed_mins={810, 960}, tp_r=4.0),
         dict(use_be=False, part_frac=0.50, part_r=1.5, part_move_be=True, part_be_lock_r=0.05)),
        ("1B_1330+1600_TP3_BE1.5",     dict(base_ev, fixed_mins={810, 960}, tp_r=3.0),
         dict(use_be=True, be_r=1.5, be_lock_r=0.05)),
        ("1B_1500+1600_P50@1.5_TP4",   dict(base_ev, fixed_mins={900, 960}, tp_r=4.0),
         dict(use_be=False, part_frac=0.50, part_r=1.5, part_move_be=True, part_be_lock_r=0.05)),
        ("1B_08+1330+16_P50@1.5_TP4",  dict(base_ev, fixed_mins={480, 810, 960}, tp_r=4.0),
         dict(use_be=False, part_frac=0.50, part_r=1.5, part_move_be=True, part_be_lock_r=0.05)),
        ("1B_EvPass0_Dual_CD8_P50@1.5", dict(schedule="event_cd", dir_mode="pass0_strict", trend_mode="dual_h4_d1", sl_mode="atr_h1", sl_mult=2.0, tp_r=4.0, cd_hours=8, max_per_day=2),
         dict(use_be=False, part_frac=0.50, part_r=1.5, part_move_be=True, part_be_lock_r=0.05)),
        ("1B_EvPass0_Dual_CD8_TP3_BE1.5", dict(schedule="event_cd", dir_mode="pass0_strict", trend_mode="dual_h4_d1", sl_mode="atr_h1", sl_mult=2.0, tp_r=3.0, cd_hours=8, max_per_day=2),
         dict(use_be=True, be_r=1.5, be_lock_r=0.05)),
        ("1B_EvPass0_Dual_Ovl12-17_P50", dict(schedule="event_cd", allowed_hours=set(range(12, 18)), dir_mode="pass0_strict", trend_mode="dual_h4_d1", sl_mode="atr_h1", sl_mult=2.0, tp_r=4.0, cd_hours=6, max_per_day=2),
         dict(use_be=False, part_frac=0.50, part_r=1.5, part_move_be=True, part_be_lock_r=0.05)),
        ("1B_EvPass0_Dual_LN07-17_P50", dict(schedule="event_cd", allowed_hours=set(range(7, 18)), dir_mode="pass0_strict", trend_mode="dual_h4_d1", sl_mode="atr_h1", sl_mult=2.0, tp_r=4.0, cd_hours=8, max_per_day=2),
         dict(use_be=False, part_frac=0.50, part_r=1.5, part_move_be=True, part_be_lock_r=0.05)),
        ("1B_EvMACD_Dual_LN07-17_P50", dict(schedule="event_cd", allowed_hours=set(range(7, 18)), dir_mode="macd_only", trend_mode="dual_h4_d1", sl_mode="atr_h1", sl_mult=2.0, tp_r=4.0, cd_hours=8, max_per_day=2),
         dict(use_be=False, part_frac=0.50, part_r=1.5, part_move_be=True, part_be_lock_r=0.05)),
    ]
    for nm, ekw, skw in t1b_specs:
        tr = run_cfg(ekw, skw)
        sc = is_curve_score(tr)
        log("  " + fmt_curve_row(nm, tr, "XAUUSD") + f"  [IS_sc={sc:+.1f}]")
        all_cands.append((sc, nm, ekw, skw, tr))

    # ==================================================================
    # TRACK 1C: NON-STARVING STALL EXIT (aged_mode=2) & LIGHT REGIME FILTERS
    # ==================================================================
    log("\n=== TRACK 1C: LOSS/STALL-ONLY AGED EXIT & LIGHT REGIME FILTERS ON TOP 1A/1B WINNERS ===")
    all_cands.sort(key=lambda x: x[0], reverse=True)
    top_prev = all_cands[:3]
    for _, p_nm, p_ekw, p_skw, _ in top_prev:
        for t_nm, add_e, add_s in [
            ("Aged18h_<=0.2R", {}, dict(aged_mode=2, aged_sec=18 * 3600.0, aged_max_r=0.20)),
            ("Aged24h_<=0.2R", {}, dict(aged_mode=2, aged_sec=24 * 3600.0, aged_max_r=0.20)),
            ("ADX>=18", dict(min_adx_h4=18.0), {}),
            ("ER>=0.15", dict(min_er_h4=0.15), {}),
        ]:
            ekw = dict(p_ekw); ekw.update(add_e)
            skw = dict(p_skw); skw.update(add_s)
            nm = f"{p_nm[:15]}+{t_nm}"
            tr = run_cfg(ekw, skw)
            sc = is_curve_score(tr)
            log("  " + fmt_curve_row(nm, tr, "XAUUSD") + f"  [IS_sc={sc:+.1f}]")
            all_cands.append((sc, nm, ekw, skw, tr))

    # ==================================================================
    # RIGOROUS VALIDATION OF TOP 3 FINALISTS (STRESS 1.5x/2.0x, LOOKAHEAD, CI, 2D PLATEAU)
    # ==================================================================
    all_cands.sort(key=lambda x: x[0], reverse=True)
    # Deduplicate by name and pick top 3 distinct winners
    seen = set()
    finalists = []
    for item in all_cands:
        if item[1] not in seen:
            seen.add(item[1])
            finalists.append(item)
        if len(finalists) >= 3:
            break

    log("\n" + "=" * 140)
    log("FINALIST VALIDATION SUITE (TOP 3 BY STRICT IS SCORE vs IRON v2 BASELINE)")
    log("=" * 140)

    val_data = {"Iron_v2_Base": tr_base}
    for sc, nm, ekw, skw, tr1 in finalists:
        val_data[nm] = tr1
        tr15 = run_cfg(ekw, skw, cost_mult=1.5)
        tr20 = run_cfg(ekw, skw, cost_mult=2.0)
        R = np.array([t["R"] for t in tr1], dtype=np.float64)
        bci = bootstrap_ci(R)
        lo_ci, hi_ci = (bci[1], bci[2]) if len(bci) >= 3 else (bci[0], bci[1])
        d5_net, d5_pf = drop_top5(tr1)

        # Lookahead audit
        def _la_fn(mode, cms):
            if mode == "truncate":
                return run_cfg(ekw, skw, trunc_ms=cms)
            elif mode == "corrupt":
                return run_cfg(ekw, skw, corr_ms=cms + 15 * DAY)
            return run_cfg(ekw, skw)
        la = run_lookahead_audit(_la_fn)

        # 2D Plateau (sl_mult x tp_r or part_r)
        sl_grid = [1.5, 1.75, 2.0, 2.5]
        tp_base = ekw.get("tp_r", 4.0)
        tp_grid = [2.5, 3.0, 3.5, 4.5] if tp_base > 0 else [0.8, 1.0, 1.2, 1.5]
        pos_cells = 0; min_c = 1e9; max_c = -1e9
        for slm in sl_grid:
            for tpv in tp_grid:
                e2 = dict(ekw); s2 = dict(skw)
                e2["sl_mult"] = slm
                if tp_base > 0:
                    e2["tp_r"] = tpv
                else:
                    s2["trail_dist_r"] = tpv
                t_c = run_cfg(e2, s2)
                nr = sum(t["R"] for t in t_c)
                if nr > 0:
                    pos_cells += 1
                min_c = min(min_c, nr); max_c = max(max_c, nr)

        log(f"\n--- {nm} (IS_score={sc:+.2f}) ---")
        log("  " + fmt_curve_row(nm + "_S1.0x", tr1, "XAUUSD"))
        log("  " + fmt_curve_row(nm + "_S1.5x", tr15, "XAUUSD"))
        log("  " + fmt_curve_row(nm + "_S2.0x", tr20, "XAUUSD"))
        log(f"  Lookahead: TRUNC={'PASS' if la['trunc_pass'] else 'FAIL'} CORR={'PASS' if la['corrupt_pass'] else 'FAIL'} (n={la['n_checked']})")
        log(f"  Bootstrap 95% CI: [{lo_ci:+.3f}, {hi_ci:+.3f}] | DropTop5%: Net={d5_net:+.1f}R PF={d5_pf:.2f} | 2D Plateau: {pos_cells}/16 ({100*pos_cells/16:.0f}%) [{min_c:+.1f}R..{max_c:+.1f}R]")

    out_txt = os.path.join(P8_RES, "p8_iron_v2_upgrade.txt")
    with open(out_txt, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    with open(os.path.join(P8_RES, "p8_iron_v2_upgrade.pkl"), "wb") as f:
        pickle.dump(dict(base=tr_base, finalists=[(nm, ekw, skw, tr) for _, nm, ekw, skw, tr in finalists]), f)

    # ==================================================================
    # HIGH-RES COMPARISON CHART
    # ==================================================================
    fig = plt.figure(figsize=(16, 10.5), dpi=140)
    gs = fig.add_gridspec(2, 2, hspace=0.32, wspace=0.22)
    m_base = curve_metrics(tr_base, "XAUUSD")
    n_days = len(m_base["eq_d"])
    dates = [dt.datetime.fromtimestamp((FULL_LO + i * DAY) / 1000, dt.timezone.utc) for i in range(n_days)]
    cols = ["#EF4444", "#10B981", "#2563EB", "#F59E0B"]

    # Panel 1: 6-Year Equity
    ax1 = fig.add_subplot(gs[0, 0])
    for (nm, tr), col in zip(val_data.items(), cols):
        m = curve_metrics(tr, "XAUUSD")
        ax1.plot(dates, m["eq_d"], color=col, lw=1.8 if nm != "Iron_v2_Base" else 1.4,
                 ls="--" if nm == "Iron_v2_Base" else "-",
                 label=f"{nm[:22]} (Net={m['net_r']:+.0f}R, Stag={m['max_stag_d']}d, 0Win={m['zero_win_m']})")
    ax1.set_title("Iron v2 Baseline vs Top 3 Structural Upgrades (2021-2026)", fontsize=10, fontweight="bold")
    ax1.set_ylabel("Cumulative R")
    ax1.grid(alpha=0.25)
    ax1.legend(loc="upper left", fontsize=7.5)

    # Panel 2: Underwater Drawdown Curves
    ax2 = fig.add_subplot(gs[0, 1])
    for (nm, tr), col in zip(val_data.items(), cols):
        eq = curve_metrics(tr, "XAUUSD")["eq_d"]
        pk = np.maximum.accumulate(np.concatenate(([0.0], eq)))[1:]
        dd = eq - pk
        ax2.plot(dates, dd, color=col, lw=1.4 if nm != "Iron_v2_Base" else 1.2,
                 ls="--" if nm == "Iron_v2_Base" else "-", label=nm[:22])
    ax2.set_title("Underwater Drawdown & Stagnation Depth (R)", fontsize=10, fontweight="bold")
    ax2.set_ylabel("Drawdown from Peak (R)")
    ax2.grid(alpha=0.25)
    ax2.legend(loc="lower left", fontsize=7.5)

    # Panel 3: 2026 Zoom (Jul-Oct & Nov-Dec spotlight)
    ax3 = fig.add_subplot(gs[1, 0])
    i26 = (YEAR_BOUNDS[2026][0] - FULL_LO) // DAY
    d26 = dates[i26:]
    for (nm, tr), col in zip(val_data.items(), cols):
        eq = curve_metrics(tr, "XAUUSD")["eq_d"]
        eq26 = eq[i26:] - (eq[i26 - 1] if i26 > 0 else 0.0)
        ax3.plot(d26, eq26, color=col, lw=1.7, ls="--" if nm == "Iron_v2_Base" else "-", label=nm[:22])
    ax3.axvspan(dt.datetime(2026, 7, 1, tzinfo=dt.timezone.utc), dt.datetime(2026, 10, 15, tzinfo=dt.timezone.utc),
                color="#F59E0B", alpha=0.15)
    ax3.axvspan(dt.datetime(2026, 11, 23, tzinfo=dt.timezone.utc), dt.datetime(2026, 12, 31, tzinfo=dt.timezone.utc),
                color="#EF4444", alpha=0.18)
    ax3.xaxis.set_major_formatter(mdates.DateFormatter("%b"))
    ax3.set_title("2026 Zoom: Did Upgrades Cure Jul-Oct & Nov-Dec Bleed?", fontsize=10, fontweight="bold")
    ax3.set_ylabel("2026 Cum R")
    ax3.grid(alpha=0.25)
    ax3.legend(loc="upper left", fontsize=7.5)

    # Panel 4: Best Finalist 72-Month Heatmap
    best_nm = finalists[0][1]
    m_best = curve_metrics(finalists[0][4], "XAUUSD")
    ax4 = fig.add_subplot(gs[1, 1])
    plot_monthly_heatmap(ax4, m_best["monthly_r"], m_best["monthly_n"],
                         title=f"Best Upgrade: {best_nm[:24]} (PosM={m_best['pos_m_pct']:.1f}%, 0WinM={m_best['zero_win_m']}, Stag={m_best['max_stag_d']}d)")

    out_png = os.path.join(P8_CHARTS, "p8_iron_upgrade_compare.png")
    fig.savefig(out_png, bbox_inches="tight")
    plt.close(fig)
    print(f"Done in {time.time()-t0:.1f}s -> {out_txt}\nChart -> {out_png}", flush=True)


if __name__ == "__main__":
    main()
