"""Phase 8 Step 4: Synchronous Multi-Asset Prop Portfolio Construction, Correlation Matrix & 10k MC Sizing.

Combines:
  - XAUUSD Flagship Trio (ComboSafe Clean + Reaper Safe + Titan H1)
  - XAUUSD Iron Stops v3 (1A_TP4_BE1.5_Lock1@2.5)
  - Validated Non-XAU Finalists (US Index D1 RSI2 MR, Crypto CTA H4Donch40, USTEC CTA D1Donch20,
    and diversifier controls USTEC CoreATR_Swing & USDJPY TitanATR_Fast)

Evaluates at Base 1.0x, Stress 1.5x, Stress 2.0x:
  - Daily & Monthly Return Correlation Matrix
  - Full Portfolio Ladder with Phase 8 Curve Quality Metrics (MaxStagD, MaxCLM, ZeroWinM, PosM%, Roll60d%)
  - XAUUSD Pain-Window Spotlight (2026 Jul-Oct, 2026 Nov-Dec, worst XAUUSD quarters 2021-2025)
  - 10,000-Path Monte Carlo Resampling -> safe per-trade risk % for $1k, $10k, and $100k Prop Firm
  - Generates:
      phase8/charts/p8_multiasset_corr_heatmap.png
      phase8/charts/p8_portfolio_master.png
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
    P8_RES, P8_CHARTS, YEARS, YEAR_BOUNDS, DAY, FULL_LO, FULL_HI, ALL_72_MONTHS,
    curve_metrics, fmt_curve_row, simulate_multi_portfolio, plot_monthly_heatmap,
)

LAB_DATA = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", "data"))


def mc_dd_percentiles(trades, n_paths=10000, block_days=5, seed=42):
    """10,000-path circular-block bootstrap of daily R returns -> p50, p90, p95, p99 MaxDD (in R) & Worst Day (in R)."""
    m = curve_metrics(trades)
    dr = m["daily_r"]
    nd = len(dr)
    rng = np.random.default_rng(seed)
    n_blocks = (nd + block_days - 1) // block_days
    dds = np.empty(n_paths, dtype=np.float64)
    for p in range(n_paths):
        starts = rng.integers(0, nd - block_days + 1, size=n_blocks)
        idx = np.concatenate([np.arange(s, s + block_days) for s in starts])[:nd]
        eq = np.cumsum(dr[idx])
        pk = np.maximum.accumulate(np.concatenate(([0.0], eq)))[1:]
        dds[p] = float(np.max(pk - eq))
    worst_day = float(np.min(dr))
    return dict(
        dd_p50=float(np.percentile(dds, 50)),
        dd_p90=float(np.percentile(dds, 90)),
        dd_p95=float(np.percentile(dds, 95)),
        dd_p99=float(np.percentile(dds, 99)),
        worst_day_r=worst_day,
    )


def main():
    t0 = time.time()
    lines = []
    def log(s=""):
        lines.append(s)
        print(s, flush=True)

    log("=" * 145)
    log("PHASE 8 STEP 4: SYNCHRONOUS MULTI-ASSET PROP PORTFOLIO, CORRELATION MATRIX & 10,000-PATH MC SIZING")
    log("=" * 145)

    vp = pickle.load(open(os.path.join(LAB_DATA, "phase6", "validation_portfolio.pkl"), "rb"))
    p8i = pickle.load(open(os.path.join(P8_RES, "p8_iron_v2_validate.pkl"), "rb"))
    p8m = pickle.load(open(os.path.join(P8_RES, "p8_multiasset_validate.pkl"), "rb"))

    fin = vp["finalists"]
    # Build XAU Flagship Trio streams at 1.0x, 1.5x, 2.0x
    trio = {
        cm: simulate_multi_portfolio(
            {"ComboSafe": fin["ComboSafe_Clean"][cm],
             "ReaperSafe": fin["Reaper_Safe2347_Clean"][cm],
             "TitanH1": fin["TitanH1_Pct_Clean"][cm]},
            cap=3.0,
        )["trades"]
        for cm in (1.0, 1.5, 2.0)
    }
    iron3 = {
        1.0: p8i["1A_TP4_BE1.5_Lock1@2.5"]["tr1"],
        1.5: p8i["1A_TP4_BE1.5_Lock1@2.5"]["tr15"],
        2.0: p8i["1A_TP4_BE1.5_Lock1@2.5"]["tr20"],
    }

    def get_m(key, cm):
        kmap = {1.0: "tr1", 1.5: "tr15", 2.0: "tr2"}
        return p8m[key][kmap[cm]]

    # ==================================================================
    # 1. DAILY & MONTHLY CORRELATION MATRIX ACROSS ALL COMPONENTS
    # ==================================================================
    comp_1x = {
        "XAU_Trio":        trio[1.0],
        "XAU_IronV3":      iron3[1.0],
        "USTEC_MR_RSI2":   get_m("USTEC_MR_D1_RSI2", 1.0),
        "US500_MR_RSI2":   get_m("US500_MR_D1_RSI2", 1.0),
        "US30_MR_RSI2":    get_m("US30_MR_D1_RSI2", 1.0),
        "USTEC_CTA_D1":    get_m("USTEC_CTA_D1Donch20", 1.0),
        "BTC_CTA_H4":      get_m("BTCUSD_CTA_H4Donch40", 1.0),
        "ETH_CTA_H4":      get_m("ETHUSD_CTA_H4Donch40", 1.0),
        "USTEC_CoreATR":   get_m("USTEC_CoreATR_Swing", 1.0),
        "USDJPY_TitanATR": get_m("USDJPY_TitanATR_Fast", 1.0),
    }
    cnames = list(comp_1x.keys())
    daily_mat = np.vstack([curve_metrics(comp_1x[k])["daily_r"] for k in cnames])
    monthly_mat = np.vstack([[curve_metrics(comp_1x[k])["monthly_r"][m] for m in ALL_72_MONTHS] for k in cnames])
    corr_d = np.corrcoef(daily_mat)
    corr_m = np.corrcoef(monthly_mat)

    log("\n=== 1. DAILY RETURN CORRELATION MATRIX (vs XAU_Trio & XAU_IronV3) ===")
    log("  " + f"{'Component':16s} | {'dCorr(Trio)':11s} | {'mCorr(Trio)':11s} | {'dCorr(Iron3)':12s} | {'mCorr(Iron3)':12s}")
    for i, nm in enumerate(cnames):
        log(f"  {nm:16s} | {corr_d[i,0]:+11.3f} | {corr_m[i,0]:+11.3f} | {corr_d[i,1]:+12.3f} | {corr_m[i,1]:+12.3f}")

    # ==================================================================
    # 2. PORTFOLIO LADDER (BASE 1.0x, STRESS 1.5x, STRESS 2.0x)
    # ==================================================================
    def build_port_dict(mode, cm):
        if mode == "P0_XAU_Trio_Solo":
            return {"XAU_Trio": trio[cm]}
        if mode == "P1_XAU_Trio+IronV3":
            return {"XAU_Trio": trio[cm], "XAU_IronV3": iron3[cm]}
        if mode == "P2_XAU+USIdx_MR":
            return {
                "XAU_Trio": trio[cm], "XAU_IronV3": iron3[cm],
                "USTEC_MR": get_m("USTEC_MR_D1_RSI2", cm),
                "US500_MR": get_m("US500_MR_D1_RSI2", cm),
                "US30_MR":  get_m("US30_MR_D1_RSI2", cm),
            }
        if mode == "P3_XAU+Crypto_CTA":
            return {
                "XAU_Trio": trio[cm], "XAU_IronV3": iron3[cm],
                "BTC_CTA": get_m("BTCUSD_CTA_H4Donch40", cm),
                "ETH_CTA": get_m("ETHUSD_CTA_H4Donch40", cm),
            }
        if mode == "P4_Prop_Core_Multi":
            return {
                "XAU_Trio": trio[cm], "XAU_IronV3": iron3[cm],
                "USTEC_MR": get_m("USTEC_MR_D1_RSI2", cm),
                "US500_MR": get_m("US500_MR_D1_RSI2", cm),
                "US30_MR":  get_m("US30_MR_D1_RSI2", cm),
                "USTEC_CTA": get_m("USTEC_CTA_D1Donch20", cm),
                "BTC_CTA":  get_m("BTCUSD_CTA_H4Donch40", cm),
                "ETH_CTA":  get_m("ETHUSD_CTA_H4Donch40", cm),
            }
        if mode == "P5_Prop_Full_Multi":
            d = build_port_dict("P4_Prop_Core_Multi", cm)
            d["USTEC_CoreATR"] = get_m("USTEC_CoreATR_Swing", cm)
            d["USDJPY_TitanATR"] = get_m("USDJPY_TitanATR_Fast", cm)
            return d
        return {}

    port_specs = [
        ("P0_XAU_Trio_Solo",   3.0),
        ("P1_XAU_Trio+IronV3", 4.0),
        ("P2_XAU+USIdx_MR",    5.0),
        ("P3_XAU+Crypto_CTA",  5.0),
        ("P4_Prop_Core_Multi", 5.0),
        ("P4_Prop_Core_Cap6",  6.0),
        ("P5_Prop_Full_Multi", 6.0),
    ]

    log("\n=== 2. SYNCHRONOUS PORTFOLIO LADDER (BASE 1.0x vs STRESS 1.5x vs STRESS 2.0x) ===")
    port_res = {}
    for pname, cap in port_specs:
        mode = "P4_Prop_Core_Multi" if pname == "P4_Prop_Core_Cap6" else pname
        r1  = simulate_multi_portfolio(build_port_dict(mode, 1.0), cap=cap)
        r15 = simulate_multi_portfolio(build_port_dict(mode, 1.5), cap=cap)
        r2  = simulate_multi_portfolio(build_port_dict(mode, 2.0), cap=cap)
        port_res[pname] = dict(r1=r1, r15=r15, r2=r2, cap=cap)
        log(f"\n  [{pname} | cap={cap:.1f}R | skip1x={r1['skipped']} | maxOpen={r1['max_open']}]")
        log("    " + fmt_curve_row(pname + "_S1.0x", r1["trades"]))
        log("    " + fmt_curve_row(pname + "_S1.5x", r15["trades"]))
        log("    " + fmt_curve_row(pname + "_S2.0x", r2["trades"]))

    # ==================================================================
    # 3. XAUUSD PAIN-WINDOW & WORST-QUARTER SPOTLIGHT
    # ==================================================================
    log("\n=== 3. XAUUSD PAIN-WINDOW SPOTLIGHT (DOES MULTI-ASSET CARRY GOLD STAGNATION?) ===")
    m_p0 = port_res["P0_XAU_Trio_Solo"]["r1"]["metrics"]
    m_p4 = port_res["P4_Prop_Core_Cap6"]["r1"]["metrics"]
    m_p5 = port_res["P5_Prop_Full_Multi"]["r1"]["metrics"]
    # Find 4 worst calendar quarters for XAU_Trio_Solo
    q_r = {}
    for y in YEARS:
        for q in range(1, 5):
            ms = [f"{y}-{3*(q-1)+k:02d}" for k in (1, 2, 3)]
            q_r[f"{y}-Q{q}"] = (
                sum(m_p0["monthly_r"][m] for m in ms),
                sum(m_p4["monthly_r"][m] for m in ms),
                sum(m_p5["monthly_r"][m] for m in ms),
            )
    worst_qs = sorted(q_r.items(), key=lambda x: x[1][0])[:5]
    log(f"  {'Window':16s} | {'XAU Trio Solo':14s} | {'P4 Prop Core':14s} | {'P5 Prop Full':14s} | {'Lift (P4-P0)':14s}")
    for qk, (v0, v4, v5) in worst_qs:
        log(f"  {qk:16s} | {v0:+13.2f}R | {v4:+13.2f}R | {v5:+13.2f}R | {v4-v0:+13.2f}R")
    log(f"  {'2026 Jul-Oct':16s} | {m_p0['r_26jo']:+13.2f}R | {m_p4['r_26jo']:+13.2f}R | {m_p5['r_26jo']:+13.2f}R | {m_p4['r_26jo']-m_p0['r_26jo']:+13.2f}R")
    log(f"  {'2026 Nov-Dec':16s} | {m_p0['r_26nd']:+13.2f}R | {m_p4['r_26nd']:+13.2f}R | {m_p5['r_26nd']:+13.2f}R | {m_p4['r_26nd']-m_p0['r_26nd']:+13.2f}R")

    # ==================================================================
    # 4. 10,000-PATH MONTE CARLO PROP FIRM SIZING
    # ==================================================================
    log("\n=== 4. 10,000-PATH MONTE CARLO BLOCK BOOTSTRAP & SAFE RISK % SIZING ===")
    log(f"  {'Portfolio':22s} | {'HistDD':7s} | {'MC p50':7s} | {'MC p90':7s} | {'MC p95':7s} | {'MC p99':7s} | {'WstDay':7s} | {'Prop10%DD Risk':14s} | {'Personal Risk':13s}")
    for pname in ("P0_XAU_Trio_Solo", "P1_XAU_Trio+IronV3", "P4_Prop_Core_Cap6", "P5_Prop_Full_Multi"):
        tr = port_res[pname]["r1"]["trades"]
        m = port_res[pname]["r1"]["metrics"]
        mc = mc_dd_percentiles(tr, n_paths=10000, block_days=5)
        # Safe Prop Firm risk: keep MC p95 DD <= 8.0% (2% buffer under 10% limit) & worst day <= 4.0%
        prop_r = min(8.0 / max(mc["dd_p95"], 1.0), 4.0 / max(abs(mc["worst_day_r"]), 1.0))
        pers_r = min(20.0 / max(mc["dd_p95"], 1.0), 1.0)
        log(f"  {pname:22s} | {m['maxdd_r']:6.1f}R | {mc['dd_p50']:6.1f}R | {mc['dd_p90']:6.1f}R | "
            f"{mc['dd_p95']:6.1f}R | {mc['dd_p99']:6.1f}R | {mc['worst_day_r']:+6.1f}R | "
            f"{prop_r:5.2f}% / trade | {pers_r:5.2f}% / trade")

    out_txt = os.path.join(P8_RES, "p8_portfolio_build.txt")
    with open(out_txt, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")

    # ==================================================================
    # CHART 1: CORRELATION HEATMAP (DAILY & MONTHLY)
    # ==================================================================
    fig, axes = plt.subplots(1, 2, figsize=(16, 6.5), dpi=140)
    for ax, mat, title in [(axes[0], corr_d, "Daily Return Correlation Matrix (2021-2026)"),
                           (axes[1], corr_m, "Monthly Return Correlation Matrix (72 Months)")]:
        im = ax.imshow(mat, cmap="coolwarm", vmin=-1.0, vmax=1.0)
        ax.set_xticks(range(len(cnames))); ax.set_xticklabels(cnames, rotation=45, ha="right", fontsize=8)
        ax.set_yticks(range(len(cnames))); ax.set_yticklabels(cnames, fontsize=8)
        for i in range(len(cnames)):
            for j in range(len(cnames)):
                ax.text(j, i, f"{mat[i, j]:+.2f}", ha="center", va="center", fontsize=7,
                        color="white" if abs(mat[i, j]) > 0.55 else "black")
        ax.set_title(title, fontsize=10, fontweight="bold")
        fig.colorbar(im, ax=ax, fraction=0.046, pad=0.04)
    plt.tight_layout()
    out_corr = os.path.join(P8_CHARTS, "p8_multiasset_corr_heatmap.png")
    fig.savefig(out_corr, bbox_inches="tight")
    plt.close(fig)

    # ==================================================================
    # CHART 2: MASTER PORTFOLIO EQUITY, STAGNATION, 2026 ZOOM & 72-MO HEATMAP
    # ==================================================================
    fig = plt.figure(figsize=(17, 11), dpi=140)
    gs = fig.add_gridspec(2, 2, hspace=0.32, wspace=0.22)
    n_days = len(m_p0["eq_d"])
    dates = [dt.datetime.fromtimestamp((FULL_LO + i * DAY) / 1000, dt.timezone.utc) for i in range(n_days)]

    # Panel 1: 6-Year Equity Comparison
    ax1 = fig.add_subplot(gs[0, 0])
    for pname, col, lw, ls in [
        ("P0_XAU_Trio_Solo",   "#64748B", 1.5, "--"),
        ("P1_XAU_Trio+IronV3", "#F59E0B", 1.6, "-"),
        ("P4_Prop_Core_Cap6",  "#10B981", 2.2, "-"),
        ("P5_Prop_Full_Multi", "#2563EB", 1.8, "-"),
    ]:
        m = port_res[pname]["r1"]["metrics"]
        m2 = port_res[pname]["r2"]["metrics"]
        ax1.plot(dates, m["eq_d"], color=col, lw=lw, ls=ls,
                 label=f"{pname} (1x:{m['net_r']:+.0f}R Cal={m['calmar']:.2f} Stag={m['max_stag_d']}d | 2x Cal={m2['calmar']:.2f})")
    ax1.set_title("XAU Trio Solo vs Multi-Asset Prop Portfolio (6-Year Equity, 2021-2026)", fontsize=10, fontweight="bold")
    ax1.set_ylabel("Cumulative R"); ax1.grid(alpha=0.25); ax1.legend(loc="upper left", fontsize=7.5)

    # Panel 2: Underwater Drawdown & Stagnation Depth
    ax2 = fig.add_subplot(gs[0, 1])
    for pname, col, lw, ls in [
        ("P0_XAU_Trio_Solo",   "#64748B", 1.3, "--"),
        ("P1_XAU_Trio+IronV3", "#F59E0B", 1.4, "-"),
        ("P4_Prop_Core_Cap6",  "#10B981", 1.8, "-"),
        ("P5_Prop_Full_Multi", "#2563EB", 1.5, "-"),
    ]:
        eq = port_res[pname]["r1"]["metrics"]["eq_d"]
        pk = np.maximum.accumulate(np.concatenate(([0.0], eq)))[1:]
        ax2.plot(dates, eq - pk, color=col, lw=lw, ls=ls, label=pname)
    ax2.set_title("Underwater Drawdown & Stagnation Comparison (R)", fontsize=10, fontweight="bold")
    ax2.set_ylabel("Drawdown from Peak (R)"); ax2.grid(alpha=0.25); ax2.legend(loc="lower left", fontsize=8)

    # Panel 3: 2026 Zoom
    ax3 = fig.add_subplot(gs[1, 0])
    i26 = (YEAR_BOUNDS[2026][0] - FULL_LO) // DAY
    d26 = dates[i26:]
    for pname, col, lw, ls in [
        ("P0_XAU_Trio_Solo",   "#64748B", 1.5, "--"),
        ("P1_XAU_Trio+IronV3", "#F59E0B", 1.6, "-"),
        ("P4_Prop_Core_Cap6",  "#10B981", 2.2, "-"),
        ("P5_Prop_Full_Multi", "#2563EB", 1.8, "-"),
    ]:
        eq = port_res[pname]["r1"]["metrics"]["eq_d"]
        eq26 = eq[i26:] - (eq[i26 - 1] if i26 > 0 else 0.0)
        ax3.plot(d26, eq26, color=col, lw=lw, ls=ls, label=pname)
    ax3.axvspan(dt.datetime(2026, 7, 1, tzinfo=dt.timezone.utc), dt.datetime(2026, 10, 15, tzinfo=dt.timezone.utc), color="#F59E0B", alpha=0.14)
    ax3.axvspan(dt.datetime(2026, 11, 23, tzinfo=dt.timezone.utc), dt.datetime(2026, 12, 31, tzinfo=dt.timezone.utc), color="#EF4444", alpha=0.16)
    ax3.xaxis.set_major_formatter(mdates.DateFormatter("%b"))
    ax3.set_title("2026 Equity Zoom: XAU Trio Solo vs Multi-Asset Prop Portfolio", fontsize=10, fontweight="bold")
    ax3.set_ylabel("2026 Cum R"); ax3.grid(alpha=0.25); ax3.legend(loc="upper left", fontsize=8)

    # Panel 4: P4_Prop_Core_Cap6 72-Month Heatmap
    ax4 = fig.add_subplot(gs[1, 1])
    plot_monthly_heatmap(ax4, m_p4["monthly_r"], m_p4["monthly_n"],
                         title=f"P4 Multi-Asset Prop Core — 72-Mo Heatmap (PosM={m_p4['pos_m_pct']:.1f}%, Stag={m_p4['max_stag_d']}d, 0WinM={m_p4['zero_win_m']})")

    out_master = os.path.join(P8_CHARTS, "p8_portfolio_master.png")
    fig.savefig(out_master, bbox_inches="tight")
    plt.close(fig)
    print(f"Done in {time.time()-t0:.1f}s -> {out_txt}\nCharts -> {out_corr}, {out_master}", flush=True)


if __name__ == "__main__":
    main()
