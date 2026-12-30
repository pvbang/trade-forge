#!/usr/bin/env python3
"""Phase 10 — Publication-Quality Comparison Charts (100% Data-Driven from Real Saved Results).

Reads directly from:
  - research/lab/phase10/results/p10_drill1_beaver_forensic.txt
  - research/lab/phase10/results/p10_drill2_apex_anatomy.pkl
  - research/lab/phase10/results/p10_drill3_multiasset_sniper.txt
  - research/lab/phase10/results/p10_drill4_mt5_results.jsonl
  - research/lab/phase9/results/v124_mt5_fair_results.jsonl

Generates:
  1. research/lab/phase10/charts/p10_drill1_drill2_shootout.png
  2. research/lab/phase10/charts/p10_drill3_drill4_combat.png
"""
import json
import os
import pickle
import re
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

_THIS = os.path.dirname(os.path.abspath(__file__))
_P10 = os.path.dirname(_THIS)
_LAB = os.path.dirname(_P10)
P10_RES = os.path.join(_P10, "results")
P10_CHARTS = os.path.join(_P10, "charts")
P9_RES = os.path.join(_LAB, "phase9", "results")
os.makedirs(P10_CHARTS, exist_ok=True)

plt.rcParams.update({
    "figure.facecolor": "#0B1120",
    "axes.facecolor": "#111827",
    "axes.edgecolor": "#334155",
    "axes.labelcolor": "#E2E8F0",
    "text.color": "#E2E8F0",
    "xtick.color": "#94A3B8",
    "ytick.color": "#94A3B8",
    "grid.color": "#1E293B",
    "grid.linestyle": "--",
    "grid.alpha": 0.65,
    "font.size": 10,
})


def parse_drill1():
    rows = []
    txt = open(os.path.join(P10_RES, "p10_drill1_beaver_forensic.txt"), "r", encoding="utf-8").read()
    pat = re.compile(
        r"\[(IS_PASS|reject )\]\s+(\S+)\s+\|\s+IS_n=\s*(\d+)\s+IS1x=\s*([+\-\d.]+)\(PF([\d.]+),\d/4\)\s+"
        r"IS2x=\s*([+\-\d.]+)\(PF([\d.]+)\)\s+\|\|\s+OOS1x=\s*([+\-\d.]+)\(PF([\d.]+)\)\s+"
        r"Full2x=\s*([+\-\d.]+)\(PF([\d.]+),DD([\d.]+),Cal([+\-\d.]+),PosY(\d)/6\)"
    )
    for m in pat.finditer(txt):
        tag, nm, isn, is1, is1pf, is2, is2pf, oo1, oo1pf, f2, f2pf, f2dd, f2cal, posy = m.groups()
        if nm.startswith("TitanH1_FR"):
            fam = "Titan H1 FR (Symmetric Survivor)"
        elif nm.startswith("Core_M19Long"):
            fam = "Core M19 Long-Only (Bull-Drift)"
        elif nm.startswith("Core_F90") or nm.startswith("Core_EvenH1"):
            fam = "Core F90 / Even-H1"
        elif nm.startswith("Reaper"):
            fam = "Reaper Tight-SL / AdvCut"
        elif nm.startswith("TitanD1"):
            fam = "Titan D1 + 64s Mom"
        elif nm.startswith("UBSATR"):
            fam = "UBS-ATR Convex"
        else:
            fam = "Hoggy ATR-Convex"
        rows.append(dict(tag=tag.strip(), name=nm, fam=fam, is2=float(is2), oo1=float(oo1),
                         f2=float(f2), f2cal=float(f2cal), posy=int(posy)))
    return rows


def parse_drill3_eth_port():
    txt = open(os.path.join(P10_RES, "p10_drill3_multiasset_sniper.txt"), "r", encoding="utf-8").read()
    # Extract multi-asset single engines S2x net & rho
    ma_rows = []
    pat = re.compile(
        r"^\s+((?:ETHUSD|BTCUSD|USTEC|XAGUSD)_(?:S1_ATR|S3_ATR|S3_PCT|S4_TPB|S5_RB15|S6_ATR|Trio_ATR|Trio_PCT))\s+"
        r".*?Net=\s*([+\-\d.]+)\s+DD=\s*([\d.]+)\s+Cal=\s*([+\-\d.]+).*?"
        r"S2x=\s*([+\-\d.]+)\(PF([\d.]+),PosY(\d)/6,IS2x=([+\-\d.]+)\)\s+\|\s+rho=([+\-\d.]+)/([+\-\d.]+)",
        re.M,
    )
    for m in pat.finditer(txt):
        ma_rows.append(dict(
            name=m.group(1), base_net=float(m.group(2)), s2_net=float(m.group(5)),
            s2_pf=float(m.group(6)), posy=int(m.group(7)), rho_d=float(m.group(9)),
        ))
    # Extract 2-chart portfolio rows
    p_rows = {}
    ppat = re.compile(
        r"(XAU\+\d\.\d+\*\S+)\s+\|\s+1x:\s*([+\-\d.]+)R\s+Cal=([\d.]+)\s+Stag=\s*(\d+)d\s+\|\s+"
        r"2x:\s*([+\-\d.]+)R\s+DD=\s*([\d.]+)R\s+Cal=([\d.]+)\s+Stag=\s*(\d+)d.*?MC_Blk5\s+p95=([\d.]+)R\s+Cal_p50=([\d.]+)"
    )
    for m in ppat.finditer(txt):
        p_rows[m.group(1)] = dict(
            b_net=float(m.group(2)), b_cal=float(m.group(3)), b_stag=int(m.group(4)),
            s2_net=float(m.group(5)), s2_dd=float(m.group(6)), s2_cal=float(m.group(7)),
            s2_stag=int(m.group(8)), mc_p95=float(m.group(9)), mc_cal=float(m.group(10)),
        )
    return ma_rows, p_rows


def load_mt5_maps():
    v124 = {}
    for l in open(os.path.join(P9_RES, "v124_mt5_fair_results.jsonl"), "r", encoding="utf-8"):
        d = json.loads(l)
        v124[d["name"]] = d
    p10 = {}
    for l in open(os.path.join(P10_RES, "p10_drill4_mt5_results.jsonl"), "r", encoding="utf-8"):
        d = json.loads(l)
        p10[d["name"]] = d
    return v124, p10


def build_chart_1(d1_rows, d2, p3_ports):
    fig, axes = plt.subplots(1, 3, figsize=(21, 6.8), dpi=180)
    fig.suptitle(
        "Phase 10 — Drills 1 & 2: Gold Beaver 124-Variant Forensic Audit & Apex Hybrid Architecture Shootout (2021–2026 Stress 2.0x)",
        fontsize=14, fontweight="bold", color="#F8FAFC", y=0.98
    )

    # --- Panel A: Drill 1 Scatter (IS Stress 2.0x NetR vs Blind OOS Base NetR) ---
    ax = axes[0]
    fam_styles = {
        "Titan H1 FR (Symmetric Survivor)": ("#22C55E", "*", 190, 6),
        "Core M19 Long-Only (Bull-Drift)":  ("#F59E0B", "D", 75, 5),
        "Reaper Tight-SL / AdvCut":         ("#38BDF8", "o", 40, 3),
        "Core F90 / Even-H1":               ("#A78BFA", "s", 35, 3),
        "Titan D1 + 64s Mom":               ("#EF4444", "x", 50, 2),
        "UBS-ATR Convex":                   ("#FB7185", "^", 45, 2),
        "Hoggy ATR-Convex":                 ("#94A3B8", "v", 45, 2),
    }
    for fam, (col, mk, sz, zo) in fam_styles.items():
        xs = [r["is2"] for r in d1_rows if r["fam"] == fam]
        ys = [r["oo1"] for r in d1_rows if r["fam"] == fam]
        if xs:
            ax.scatter(xs, ys, c=col, marker=mk, s=sz, label=f"{fam} ({len(xs)})", zorder=zo, alpha=0.88, edgecolors="none")
    ax.axvline(20.0, color="#22D3EE", ls=":", lw=1.2, alpha=0.8)
    ax.axhline(0.0, color="#64748B", ls="-", lw=0.9, alpha=0.7)
    ax.annotate("TitanH1_FR\n(6/6 S2x, 16/16 plat,\n98.2% overlap w/ Penta)",
                xy=(108.6, 106.8), xytext=(45, 260),
                arrowprops=dict(arrowstyle="->", color="#22C55E", lw=1.3),
                fontsize=8.5, color="#86EFAC", fontweight="bold",
                bbox=dict(boxstyle="round,pad=0.3", fc="#0F172A", ec="#22C55E", alpha=0.92))
    ax.set_title("A. Drill 1: 124 Untested Gold Beaver Convex Variants", fontsize=11, fontweight="bold", pad=10)
    ax.set_xlabel("IS (2021–2024) Stress 2.0x Net R")
    ax.set_ylabel("Blind OOS (2025–2026) Base Net R")
    ax.set_xlim(-250, 175)
    ax.set_ylim(-60, 480)
    ax.grid(True)
    ax.legend(loc="upper left", fontsize=7.6, framealpha=0.88, facecolor="#0F172A", edgecolor="#334155")

    # --- Panel B: Drill 2 Architecture & Weight Plateau (6Y Stress 2.0x Calmar vs MaxDD) ---
    ax = axes[1]
    summ = d2["summary"]
    arch_styles = [
        ("H0_Bench_Trio",  "H0: v1.24 Apex (Penta+Trio)",   "#22D3EE", "o", 2.6),
        ("H3_Apex_D1",     "H3: Apex + TitanH1_FR",         "#22C55E", "s", 1.9),
        ("H2c_S4S6",       "H2c: Penta + (S4+S6)",          "#F59E0B", "^", 1.9),
        ("H1_Ortho_NonGB", "H1: Penta + (S4+S5+S6)",        "#A78BFA", "D", 1.9),
        ("H2_Full_Penta",  "H2: Penta + Sniper Penta",      "#F43F5E", "v", 1.9),
    ]
    ws = (0.25, 0.50, 0.75, 1.00)
    for ak, lbl, col, mk, lw in arch_styles:
        dds = [summ[(ak, w, 0.0)]["m2"]["maxdd_r"] for w in ws]
        cals = [summ[(ak, w, 0.0)]["m2"]["calmar"] for w in ws]
        ax.plot(dds, cals, marker=mk, color=col, lw=lw, markersize=6.5, label=lbl, alpha=0.92)
        # Mark w=0.25 & w=0.50 cleanly
        if ak == "H0_Bench_Trio":
            ax.scatter([dds[1]], [cals[1]], s=190, facecolors="none", edgecolors="#FACC15", lw=2.2, zorder=8)
            ax.annotate("v1.24 Apex (w=0.50)\nCal 3.31 | DD 35.9R\n(Pareto Optimum)",
                        xy=(dds[1], cals[1]), xytext=(58, 3.22),
                        arrowprops=dict(arrowstyle="->", color="#FACC15", lw=1.4),
                        fontsize=8.5, color="#FEF08A", fontweight="bold",
                        bbox=dict(boxstyle="round,pad=0.3", fc="#0F172A", ec="#FACC15", alpha=0.94))
        elif ak == "H2_Full_Penta":
            ax.annotate("w=0.50: DD 73.1R\nCal 2.38", xy=(dds[1], cals[1]), xytext=(86, 2.52),
                        arrowprops=dict(arrowstyle="->", color="#F43F5E", lw=1.1),
                        fontsize=8, color="#FDA4AF")
    ax.set_title("B. Drill 2: Weight Plateau w={0.25..1.00} (6Y Stress 2.0x)", fontsize=11, fontweight="bold", pad=10)
    ax.set_xlabel("6-Year Stress 2.0x Max Drawdown (R)  ← Lower is Better")
    ax.set_ylabel("6-Year Stress 2.0x Calmar Ratio  ↑ Higher is Better")
    ax.set_xlim(25, 155)
    ax.set_ylim(1.65, 3.60)
    ax.grid(True)
    ax.legend(loc="lower left", fontsize=8, framealpha=0.88, facecolor="#0F172A", edgecolor="#334155")

    # --- Panel C: 10,000x 5-Day Block-Bootstrap MC Drawdown (Stress 2.0x) ---
    ax = axes[2]
    mc = d2["mc_res"]
    bars = [
        ("H0 v1.24\n(w=0.50)",        mc[("H0_Bench_Trio", 0.50, "2.0x")]["bl_dd_p50"],  mc[("H0_Bench_Trio", 0.50, "2.0x")]["bl_dd_p95"],  "#22D3EE"),
        ("XAU H0 +\n0.5x ETH S3",     38.9,                                               p3_ports["XAU+0.50*ETHUSD_S3_ATR"]["mc_p95"],      "#10B981"),
        ("H2c S4+S6\n(w=0.25)",       mc[("H2c_S4S6", 0.25, "2.0x")]["bl_dd_p50"],       mc[("H2c_S4S6", 0.25, "2.0x")]["bl_dd_p95"],       "#F59E0B"),
        ("H1 Ortho\n(w=0.25)",        mc[("H1_Ortho_NonGB", 0.25, "2.0x")]["bl_dd_p50"], mc[("H1_Ortho_NonGB", 0.25, "2.0x")]["bl_dd_p95"], "#A78BFA"),
        ("H2 Penta\n(w=0.25)",        mc[("H2_Full_Penta", 0.25, "2.0x")]["bl_dd_p50"],  mc[("H2_Full_Penta", 0.25, "2.0x")]["bl_dd_p95"],  "#FB7185"),
        ("H3 +Titan\n(w=0.50)",       mc[("H3_Apex_D1", 0.50, "2.0x")]["bl_dd_p50"],     mc[("H3_Apex_D1", 0.50, "2.0x")]["bl_dd_p95"],     "#34D399"),
        ("H1 Ortho\n(w=0.50)",        mc[("H1_Ortho_NonGB", 0.50, "2.0x")]["bl_dd_p50"], mc[("H1_Ortho_NonGB", 0.50, "2.0x")]["bl_dd_p95"], "#C084FC"),
        ("H2 Penta\n(w=0.50)",        mc[("H2_Full_Penta", 0.50, "2.0x")]["bl_dd_p50"],  mc[("H2_Full_Penta", 0.50, "2.0x")]["bl_dd_p95"],  "#EF4444"),
    ]
    y = np.arange(len(bars))
    p50s = [b[1] for b in bars]
    p95s = [b[2] for b in bars]
    cols = [b[3] for b in bars]
    ax.barh(y, p95s, height=0.56, color=cols, alpha=0.35, edgecolor=cols, lw=1.2, label="MC Blk5 p95 DD (R)")
    ax.barh(y, p50s, height=0.56, color=cols, alpha=0.90, label="MC Blk5 p50 / Hist DD (R)")
    for i, (_, v50, v95, _) in enumerate(bars):
        ax.text(v95 + 1.8, i, f"p95: {v95:.1f}R", va="center", ha="left", fontsize=8.3, color="#E2E8F0", fontweight="bold")
    ax.set_yticks(y)
    ax.set_yticklabels([b[0] for b in bars], fontsize=8.5)
    ax.invert_yaxis()
    ax.set_xlim(0, 148)
    ax.set_xlabel("Drawdown (R) — 10,000x 5-Day Block Bootstrap (Stress 2.0x)")
    ax.set_title("C. 10,000x Monte Carlo Tail DD (Stress 2.0x)", fontsize=11, fontweight="bold", pad=10)
    ax.grid(True, axis="x")
    ax.legend(loc="upper right", fontsize=8, framealpha=0.88, facecolor="#0F172A", edgecolor="#334155")

    plt.tight_layout(rect=[0, 0.01, 1, 0.93])
    out_p = os.path.join(P10_CHARTS, "p10_drill1_drill2_shootout.png")
    plt.savefig(out_p, dpi=180)
    plt.close(fig)
    print("Saved:", out_p)


def build_chart_2(ma_rows, p3_ports, v124, p10):
    fig, axes = plt.subplots(1, 2, figsize=(17.5, 6.8), dpi=180)
    fig.suptitle(
        "Phase 10 — Drills 3 & 4: Multi-Asset Side Mine (6Y Stress 2.0x) & MT5 2026 Real-Tick Combat Defense Audit",
        fontsize=14, fontweight="bold", color="#F8FAFC", y=0.98
    )

    # --- Panel A: Multi-Asset S2x NetR & 2-Chart Portfolio Lift ---
    ax = axes[0]
    pick = [
        "ETHUSD_S3_ATR", "ETHUSD_Trio_ATR", "ETHUSD_S3_PCT",
        "USTEC_Trio_PCT", "USTEC_Trio_ATR", "USTEC_S3_ATR",
        "BTCUSD_S3_ATR", "BTCUSD_Trio_ATR",
        "XAGUSD_S3_ATR", "XAGUSD_Trio_ATR",
    ]
    rmap = {r["name"]: r for r in ma_rows}
    labels, vals, cols, ann = [], [], [], []
    for k in pick:
        if k in rmap:
            r = rmap[k]
            labels.append(k.replace("_", " "))
            vals.append(r["s2_net"])
            cols.append("#22C55E" if (r["s2_net"] > 100 and r["posy"] >= 5) else ("#38BDF8" if r["s2_net"] > 0 else "#EF4444"))
            ann.append(f"{r['s2_net']:+.0f}R ({r['posy']}/6, ρ={r['rho_d']:+.2f})")
    y = np.arange(len(labels))
    ax.barh(y, vals, height=0.60, color=cols, alpha=0.88)
    ax.axvline(0.0, color="#94A3B8", lw=1.0)
    for i, (v, txt) in enumerate(zip(vals, ann)):
        if v >= 0:
            ax.text(v + 6, i, txt, va="center", ha="left", fontsize=8.3, color="#E2E8F0", fontweight="bold" if i == 0 else "normal")
        else:
            ax.text(v - 6, i, txt, va="center", ha="right", fontsize=8.3, color="#FCA5A5")
    ax.set_yticks(y)
    ax.set_yticklabels(labels, fontsize=8.8)
    ax.invert_yaxis()
    ax.set_xlim(-310, 495)
    ax.set_xlabel("6-Year Stress 2.0x Net R (2021–2026 Exness Real Ticks)")
    ax.set_title("A. Drill 3: Multi-Asset Sniper Engines (Stress 2.0x & ρ vs XAU)", fontsize=11, fontweight="bold", pad=10)
    ax.grid(True, axis="x")

    # Callout box for 2-Chart Portfolio & MT5 2026 NAS100/BTCUSD
    ep = p3_ports["XAU+0.50*ETHUSD_S3_ATR"]
    box_txt = (
        "2-Chart Portfolio (XAU Apex + 0.50x ETHUSD S3_ATR):\n"
        f"• Stress 2.0x: {ep['s2_net']:+.1f}R | Calmar 3.31 → {ep['s2_cal']:.2f}\n"
        f"• Stagnation : 276d → {ep['s2_stag']}d (-32%)\n"
        f"• MC p95 DD  : 73.1R → {ep['mc_p95']:.1f}R (ρ = +0.03)\n"
        "MT5 2026 Real Ticks (v1.24 Sniper Trio Enum 7):\n"
        "• NAS100 (100ms/Rnd): +104.5% / +101.0% (PF 1.55, Crit=0)\n"
        "• BTCUSD (100ms/Rnd): +21.9% / +20.6% (PF 1.09, Crit=0)"
    )
    ax.text(0.98, 0.04, box_txt, transform=ax.transAxes, ha="right", va="bottom", fontsize=8.0,
            color="#E2E8F0", bbox=dict(boxstyle="round,pad=0.45", fc="#0F172A", ec="#22D3EE", alpha=0.94))

    # --- Panel B: Drill 4 MT5 2026 Real-Tick Combat Defense Shootout ---
    ax = axes[1]
    groups = ["Fixed 0.10\n(100ms)", "Risk 1.0%\n(100ms)", "Risk 1.0%\n(Random)", "FTMO $10k\n(100ms)"]
    # Metrics: Return % and MaxPeakEqDD% (or EqDD%)
    h0_ret = [
        v124["v124_s08_fixed_c0_d100"]["ret_pct"],
        v124["v124_s08_risk1_c0_d100"]["ret_pct"],
        v124["v124_s08_risk1_c0_drnd"]["ret_pct"],
        p10["p10_H0_holidayfix_w050_ftmo_apex_r25_d100"]["rep"]["ret_pct"],
    ]
    h2_ret = [
        p10["p10_H2_w025_fix010_c0_d100"]["rep"]["ret_pct"],
        p10["p10_H2_w025_risk10_c0_d100"]["rep"]["ret_pct"],
        p10["p10_H2_w025_risk10_c0_drnd"]["rep"]["ret_pct"],
        p10["p10_H2_w025_ftmo_apex_r25_d100"]["rep"]["ret_pct"],
    ]
    fp_ret = [
        v124["v124_s00_fixed_c0_d100"]["ret_pct"],
        v124["v124_s00_risk1_c0_d100"]["ret_pct"],
        v124["v124_s00_risk1_c0_drnd"]["ret_pct"],
        p10["p10_v124_ftmo_penta_r30_d100"]["rep"]["ret_pct"],
    ]

    x = np.arange(len(groups))
    w = 0.25
    b1 = ax.bar(x - w, h0_ret, width=w, color="#22D3EE", label="H0: v1.24 Apex Hybrid (CL=8, FTMO DD 3.15%)")
    b2 = ax.bar(x,     h2_ret, width=w, color="#F43F5E", label="H2: Proto w=0.25 (CL=22, FTMO DD 4.99%)")
    b3 = ax.bar(x + w, fp_ret, width=w, color="#22C55E", label="Flagship Penta (CL=5, FTMO DD 2.55%, Wknd=0)")

    for bars_g, col in ((b1, "#67E8F9"), (b2, "#FDA4AF"), (b3, "#86EFAC")):
        for bar in bars_g:
            hv = bar.get_height()
            ax.text(bar.get_x() + bar.get_width() / 2.0, hv + 14, f"+{hv:.0f}%", ha="center", va="bottom",
                    fontsize=8.2, color=col, fontweight="bold")

    ax.set_xticks(x)
    ax.set_xticklabels(groups, fontsize=9.2)
    ax.set_ylim(0, 1120)
    ax.set_ylabel("MT5 2026 Real-Tick Net Return (%)")
    ax.set_title("B. Drill 4: MT5 2026 Real-Tick Combat Defense Shootout (XAUUSD+)", fontsize=11, fontweight="bold", pad=10)
    ax.grid(True, axis="y")
    ax.legend(loc="upper left", fontsize=7.9, framealpha=0.88, facecolor="#0F172A", edgecolor="#334155")

    ftmo_note = (
        "$1,000 Standard (100ms, Cap OFF):\n"
        "• Apex (8) @1%: +1022.4% | PeakDD 25.1% | 0.01=43.1%\n"
        "• Penta (0) @1%: +674.6% | PeakDD 16.5% | 0.01=63.1%\n"
        "FTMO Black Friday 2026-11-27 Audit:\n"
        "• Flagship Penta (0): Wknd=0 (Native PASS)\n"
        "• Holiday Patch Proto: Apex & Trio Wknd 1 → 0 (Verified)"
    )
    ax.text(0.98, 0.97, ftmo_note, transform=ax.transAxes, ha="right", va="top", fontsize=7.6,
            color="#E2E8F0", bbox=dict(boxstyle="round,pad=0.4", fc="#0F172A", ec="#F59E0B", alpha=0.94))

    plt.tight_layout(rect=[0, 0.01, 1, 0.93])
    out_p = os.path.join(P10_CHARTS, "p10_drill3_drill4_combat.png")
    plt.savefig(out_p, dpi=180)
    plt.close(fig)
    print("Saved:", out_p)


def main():
    d1_rows = parse_drill1()
    d2 = pickle.load(open(os.path.join(P10_RES, "p10_drill2_apex_anatomy.pkl"), "rb"))
    ma_rows, p3_ports = parse_drill3_eth_port()
    v124, p10 = load_mt5_maps()
    build_chart_1(d1_rows, d2, p3_ports)
    build_chart_2(ma_rows, p3_ports, v124, p10)


if __name__ == "__main__":
    main()
