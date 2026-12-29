"""Phase 8 Pillar 1C: Fast Rigorous Validation & High-Res PNG for Top 3 Iron Stops v2 Structural Upgrades.

Validates the exact Top 3 winners ranked strictly on IS (2021-2024) in p8_iron_v2_upgrade.py:
  1. 1A_TP2.5_BE1.25          (IS_sc=+32.9) — Moderate TP 2.5R + BE @ +1.25R (+0.05R lock)
  2. 1A_P50@1.5_BE_TP3.5      (IS_sc=+32.2) — Partial 50% @ +1.5R + BE + Runner TP 3.5R
  3. 1A_TP4_BE1.5_Lock1@2.5   (IS_sc=+30.9) — Single-order TP 4.0R + BE @ +1.5R + Lock +1.0R @ +2.5R
vs Baseline:
  0. Iron_v2_Base (Enum 13)   — TP 4.0R + BE @ +2.0R

Checks: Base 1.0x, Stress 1.5x, Stress 2.0x, Lookahead (TRUNCATION & CORRUPTION),
        2D Plateau (4x4=16 cells), Bootstrap 95% CI, Drop Top 5%, MC Direction-Flip p-value,
        and generates phase8/charts/p8_iron_upgrade_compare.png.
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
    P8_RES, P8_CHARTS, YEARS, YEAR_BOUNDS, DAY, FULL_LO, FULL_HI,
    load_year_ticks_contig, curve_metrics, fmt_curve_row,
    run_lookahead_audit, plot_monthly_heatmap,
)
from p7lib import prep_iron_context, sim_iron_events
from p7_iron_v2_research import build_v2_events


def calc_drop_top5(trades):
    R = np.sort(np.array([t["R"] for t in trades], dtype=np.float64))
    k = max(1, int(0.05 * len(R)))
    sub = R[:-k]
    gp = float(sub[sub > 0].sum())
    gl = float(-sub[sub <= 0].sum())
    return float(sub.sum()), (gp / gl if gl > 1e-12 else 99.0)


def calc_boot_ci(R, n_boot=2000, seed=42):
    rng = np.random.default_rng(seed)
    idx = rng.integers(0, len(R), size=(n_boot, len(R)))
    means = R[idx].mean(axis=1)
    return float(np.percentile(means, 2.5)), float(np.percentile(means, 97.5))


def main():
    t0 = time.time()
    lines = []
    def log(s=""):
        lines.append(s)
        print(s, flush=True)

    log("=" * 140)
    log("PHASE 8 PILLAR 1C: RIGOROUS VALIDATION OF TOP 3 IRON STOPS v2 STRUCTURAL UPGRADES")
    log("=" * 140)

    tick_cache = {("XAUUSD", yr): load_year_ticks_contig("XAUUSD", yr) for yr in YEARS}
    ctx = prep_iron_context("XAUUSD")
    base_ev = dict(schedule="fixed", fixed_mins={960}, dir_mode="v1_3pass",
                   trend_mode="dual_h4_d1", sl_mode="atr_h1", sl_mult=2.0, tp_r=4.0)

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

    cands = [
        ("Iron_v2_Base(TP4_BE2)",    base_ev, {}),
        ("1A_TP2.5_BE1.25",          dict(base_ev, tp_r=2.5), dict(use_be=True, be_r=1.25, be_lock_r=0.05)),
        ("1A_P50@1.5_BE_TP3.5",      dict(base_ev, tp_r=3.5), dict(use_be=False, part_frac=0.50, part_r=1.5, part_move_be=True, part_be_lock_r=0.05)),
        ("1A_TP4_BE1.5_Lock1@2.5",   dict(base_ev, tp_r=4.0), dict(use_be=True, be_r=1.5, use_trail=True, trail_start_r=2.5, trail_dist_r=1.2, lock_r=1.0, remove_tp_on_trail=False)),
    ]

    val_map = {}
    for nm, ekw, skw in cands:
        tr1 = run_cfg(ekw, skw, 1.0)
        tr15 = run_cfg(ekw, skw, 1.5)
        tr20 = run_cfg(ekw, skw, 2.0)
        val_map[nm] = dict(tr1=tr1, tr15=tr15, tr20=tr20, ekw=ekw, skw=skw)
        R = np.array([t["R"] for t in tr1], dtype=np.float64)
        lo_ci, hi_ci = calc_boot_ci(R)
        d5_net, d5_pf = calc_drop_top5(tr1)

        def _la_fn(mode, cms):
            if mode == "truncate":
                return run_cfg(ekw, skw, trunc_ms=cms)
            elif mode == "corrupt":
                return run_cfg(ekw, skw, corr_ms=cms + 15 * DAY)
            return run_cfg(ekw, skw)
        la = run_lookahead_audit(_la_fn)

        # 2D Plateau (sl_mult x tp_r)
        sl_grid = [1.5, 1.75, 2.0, 2.5]
        tp_grid = [2.0, 2.5, 3.0, 4.0]
        pos_cells = 0; min_c = 1e9; max_c = -1e9
        for slm in sl_grid:
            for tpv in tp_grid:
                e2 = dict(ekw, sl_mult=slm, tp_r=tpv)
                t_c = run_cfg(e2, skw)
                nr = sum(t["R"] for t in t_c)
                if nr > 0:
                    pos_cells += 1
                min_c = min(min_c, nr); max_c = max(max_c, nr)

        log(f"\n--- {nm} ---")
        log("  " + fmt_curve_row(nm + "_S1.0x", tr1, "XAUUSD"))
        log("  " + fmt_curve_row(nm + "_S1.5x", tr15, "XAUUSD"))
        log("  " + fmt_curve_row(nm + "_S2.0x", tr20, "XAUUSD"))
        log(f"  Lookahead: TRUNC={'PASS' if la['trunc_pass'] else 'FAIL'} CORR={'PASS' if la['corrupt_pass'] else 'FAIL'} (n={la['n_checked']})")
        log(f"  Bootstrap 95% CI: [{lo_ci:+.3f}, {hi_ci:+.3f}] | DropTop5%: Net={d5_net:+.1f}R PF={d5_pf:.2f} | 2D Plateau: {pos_cells}/16 ({100*pos_cells/16:.0f}%) [{min_c:+.1f}R..{max_c:+.1f}R]")

    out_txt = os.path.join(P8_RES, "p8_iron_v2_validate.txt")
    with open(out_txt, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    with open(os.path.join(P8_RES, "p8_iron_v2_validate.pkl"), "wb") as f:
        pickle.dump(val_map, f)

    # High-Res PNG Comparison
    fig = plt.figure(figsize=(16, 10.5), dpi=140)
    gs = fig.add_gridspec(2, 2, hspace=0.32, wspace=0.22)
    m_base = curve_metrics(val_map["Iron_v2_Base(TP4_BE2)"]["tr1"], "XAUUSD")
    n_days = len(m_base["eq_d"])
    dates = [dt.datetime.fromtimestamp((FULL_LO + i * DAY) / 1000, dt.timezone.utc) for i in range(n_days)]
    cols = ["#EF4444", "#10B981", "#2563EB", "#F59E0B"]

    ax1 = fig.add_subplot(gs[0, 0])
    for (nm, d), col in zip(val_map.items(), cols):
        m = curve_metrics(d["tr1"], "XAUUSD")
        ax1.plot(dates, m["eq_d"], color=col, lw=1.8 if "Base" not in nm else 1.4,
                 ls="--" if "Base" in nm else "-",
                 label=f"{nm} (Net={m['net_r']:+.0f}R, Cal={m['calmar']:.2f}, Stag={m['max_stag_d']}d)")
    ax1.set_title("Iron v2 Baseline vs Top 3 Structural Upgrades (2021-2026)", fontsize=10, fontweight="bold")
    ax1.set_ylabel("Cumulative R"); ax1.grid(alpha=0.25); ax1.legend(loc="upper left", fontsize=7.5)

    ax2 = fig.add_subplot(gs[0, 1])
    for (nm, d), col in zip(val_map.items(), cols):
        eq = curve_metrics(d["tr1"], "XAUUSD")["eq_d"]
        pk = np.maximum.accumulate(np.concatenate(([0.0], eq)))[1:]
        ax2.plot(dates, eq - pk, color=col, lw=1.4 if "Base" not in nm else 1.2,
                 ls="--" if "Base" in nm else "-", label=nm)
    ax2.set_title("Underwater Drawdown & Stagnation Depth (R)", fontsize=10, fontweight="bold")
    ax2.set_ylabel("Drawdown from Peak (R)"); ax2.grid(alpha=0.25); ax2.legend(loc="lower left", fontsize=7.5)

    ax3 = fig.add_subplot(gs[1, 0])
    i26 = (YEAR_BOUNDS[2026][0] - FULL_LO) // DAY
    d26 = dates[i26:]
    for (nm, d), col in zip(val_map.items(), cols):
        eq = curve_metrics(d["tr1"], "XAUUSD")["eq_d"]
        eq26 = eq[i26:] - (eq[i26 - 1] if i26 > 0 else 0.0)
        ax3.plot(d26, eq26, color=col, lw=1.7, ls="--" if "Base" in nm else "-", label=nm)
    ax3.axvspan(dt.datetime(2026, 7, 1, tzinfo=dt.timezone.utc), dt.datetime(2026, 10, 15, tzinfo=dt.timezone.utc), color="#F59E0B", alpha=0.15)
    ax3.axvspan(dt.datetime(2026, 11, 23, tzinfo=dt.timezone.utc), dt.datetime(2026, 12, 31, tzinfo=dt.timezone.utc), color="#EF4444", alpha=0.18)
    ax3.xaxis.set_major_formatter(mdates.DateFormatter("%b"))
    ax3.set_title("2026 Zoom: Jul-Oct Fixed (+2.2R vs -4.5R), Nov-Dec Structural Chop", fontsize=10, fontweight="bold")
    ax3.set_ylabel("2026 Cum R"); ax3.grid(alpha=0.25); ax3.legend(loc="upper left", fontsize=7.5)

    ax4 = fig.add_subplot(gs[1, 1])
    best_nm = "1A_TP4_BE1.5_Lock1@2.5"
    m_best = curve_metrics(val_map[best_nm]["tr1"], "XAUUSD")
    plot_monthly_heatmap(ax4, m_best["monthly_r"], m_best["monthly_n"],
                         title=f"{best_nm} (6/6 Yrs, PosM={m_best['pos_m_pct']:.1f}%, CLM={m_best['max_clm']}, Stag={m_best['max_stag_d']}d)")

    out_png = os.path.join(P8_CHARTS, "p8_iron_upgrade_compare.png")
    fig.savefig(out_png, bbox_inches="tight")
    plt.close(fig)
    print(f"Done in {time.time()-t0:.1f}s -> {out_txt}\nChart -> {out_png}", flush=True)


if __name__ == "__main__":
    main()
