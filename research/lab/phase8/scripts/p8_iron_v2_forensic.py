"""Phase 8 Pillar 1A: Trade-by-Trade Forensic Dissection of Iron Stops v2 (Enum 13).

Quantitatively diagnoses:
  1. Full 2026 Jul-Oct (2026-07-01..2026-10-15) & Nov-Dec (2026-11-23..2026-12-31) trade-by-trade logs
  2. Top 3 longest underwater stagnation periods in 2021-2025
  3. Root Cause (a): All-or-Nothing 4.0R TP trap (MFE distribution of losers & BE exits + counterfactuals)
  4. Root Cause (b): Sparse 16:00 UTC single-shot distortion vs London/NY sessions inside bleed windows
  5. Root Cause (c): Dual-TF EMA20/50 (H4==D1) lag vs faster H4 trend structures during chop/reversal
  6. Root Cause (d): SL = 2.0*ATR(H1) width & MAE distribution in low-vol summer vs high-vol crash
  7. Generates high-res forensic PNG -> phase8/charts/p8_iron_v2_forensic.png
"""
import os
import sys
import datetime as dt
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import matplotlib.dates as mdates

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p8lib import (
    P8_RES, P8_CHARTS, YEARS, YEAR_BOUNDS, DAY, HOUR, FULL_LO, FULL_HI,
    W26_JO_LO, W26_JO_HI, W26_ND_LO, W26_ND_HI,
    load_year_ticks_contig, curve_metrics, fmt_curve_row, top_stagnations,
    plot_monthly_heatmap,
)
from p7lib import prep_iron_context, sim_iron_events, REASON_NAMES
from p7_iron_v2_research import build_v2_events


def fmt_ts(ms):
    return dt.datetime.fromtimestamp(ms / 1000, dt.timezone.utc).strftime("%Y-%m-%d %H:%M")


def main():
    lines = []
    def log(s=""):
        lines.append(s)
        print(s, flush=True)

    log("=" * 125)
    log("PHASE 8 PILLAR 1A: IRON STOPS v2 (ENUM 13) TRADE-BY-TRADE FORENSIC DISSECTION (2021-2026)")
    log("=" * 125)

    tick_cache = {("XAUUSD", yr): load_year_ticks_contig("XAUUSD", yr) for yr in YEARS}
    ctx = prep_iron_context("XAUUSD")

    # Exact Iron Stops v2 (v2C): 16:00 UTC, Dual H4(20/50)==D1(20/50), 3-pass M15 MACD+SAR, SL=2.0*ATR1H, TP=4.0R, BE=+2.0R
    ev_v2 = build_v2_events(
        ctx, schedule="fixed", fixed_mins={960}, dir_mode="v1_3pass",
        trend_mode="dual_h4_d1", sl_mode="atr_h1", sl_mult=2.0, tp_r=4.0,
    )
    tr_v2 = sim_iron_events(
        ctx, ev_v2, "XAUUSD", cost_mult=1.0, use_prob_mult=False, max_pos=3,
        allow_overlap=False, spread_cap_usd=0.80,
        use_be=True, be_r=2.0, use_trail=False, aged_mode=0, tick_cache=tick_cache,
    )
    tr_v2_2x = sim_iron_events(
        ctx, ev_v2, "XAUUSD", cost_mult=2.0, use_prob_mult=False, max_pos=3,
        allow_overlap=False, spread_cap_usd=0.80,
        use_be=True, be_r=2.0, use_trail=False, aged_mode=0, tick_cache=tick_cache,
    )

    m_v2 = curve_metrics(tr_v2, "XAUUSD")
    log("\n=== 1. BASELINE CURVE QUALITY SUMMARY ===")
    log("  " + fmt_curve_row("Iron_v2_Base1.0x", tr_v2, "XAUUSD"))
    log("  " + fmt_curve_row("Iron_v2_Stress2.0x", tr_v2_2x, "XAUUSD"))
    log(f"  Max Stagnation: {m_v2['max_stag_d']} days ({m_v2['stag_start']} -> {m_v2['stag_end']})")

    # Top 5 stagnation periods
    stags = top_stagnations(tr_v2, k=5)
    log("\n=== 2. TOP 5 LONGEST UNDERWATER STAGNATION PERIODS (2021-2026) ===")
    for idx, (dur, d0, d1, dd, _, _) in enumerate(stags, 1):
        t0_ms = int(dt.datetime.fromisoformat(d0).replace(tzinfo=dt.timezone.utc).timestamp() * 1000)
        t1_ms = int(dt.datetime.fromisoformat(d1).replace(tzinfo=dt.timezone.utc).timestamp() * 1000)
        sub = [t for t in tr_v2 if t0_ms <= t["exit_ts"] <= t1_ms]
        nw = sum(1 for t in sub if t["R"] > 0)
        nbe = sum(1 for t in sub if t["reason"] == 2)
        nsl = sum(1 for t in sub if t["reason"] == 0)
        log(f"  #{idx}: {dur:3d} days | {d0} -> {d1} | MaxDD={dd:5.1f}R | n={len(sub):2d} (TP/Win={nw}, BE={nbe}, SL={nsl})")

    # Trade-by-trade dump for 2026 Jul-Oct & Nov-Dec
    def dump_window(title, lo_ms, hi_ms):
        sub = [t for t in tr_v2 if lo_ms <= t["entry_ts"] < hi_ms]
        log(f"\n=== 3. TRADE-BY-TRADE: {title} (n={len(sub)}, Net={sum(t['R'] for t in sub):+.2f}R) ===")
        log(f"  {'Entry UTC':16s} | {'Exit UTC':16s} | {'Dir':4s} | {'Entry':8s} | {'Risk$':6s} | {'MFE_R':6s} | {'MAE_R':6s} | {'HoldH':6s} | {'Res':6s} | {'R':>6s}")
        for t in sub:
            sd = "BUY" if t["side"] > 0 else "SELL"
            rn = REASON_NAMES.get(t["reason"], str(t["reason"]))
            log(f"  {fmt_ts(t['entry_ts']):16s} | {fmt_ts(t['exit_ts']):16s} | {sd:4s} | "
                f"{t['entry']:8.2f} | {t['risk']:6.2f} | {t['mfe_r']:6.2f} | {t['mae_r']:6.2f} | "
                f"{t['hold_h']:6.1f} | {rn:6s} | {t['R']:+6.2f}")
        return sub

    sub_jo = dump_window("2026-07-01 -> 2026-10-15 (3.5-Mo Bleed)", W26_JO_LO, W26_JO_HI)
    sub_nd = dump_window("2026-11-23 -> 2026-12-31 (1-Mo Staircase)", W26_ND_LO, W26_ND_HI)

    # Root Cause (a): MFE distribution of non-TP trades (SL + BE) overall & inside bleed windows
    log("\n=== 4. ROOT CAUSE (a): ALL-OR-NOTHING 4.0R TP TRAP — MFE ANALYSIS ===")
    for lbl, grp in [("ALL 2021-2026", tr_v2), ("2026 Jul-Oct", sub_jo), ("2026 Nov-Dec", sub_nd)]:
        non_tp = [t for t in grp if t["reason"] != 1]
        n_all = max(len(grp), 1)
        n_nt = max(len(non_tp), 1)
        b05 = sum(1 for t in non_tp if t["mfe_r"] >= 0.5)
        b10 = sum(1 for t in non_tp if t["mfe_r"] >= 1.0)
        b15 = sum(1 for t in non_tp if t["mfe_r"] >= 1.5)
        b20 = sum(1 for t in non_tp if t["mfe_r"] >= 2.0)
        b25 = sum(1 for t in non_tp if t["mfe_r"] >= 2.5)
        b30 = sum(1 for t in non_tp if t["mfe_r"] >= 3.0)
        b35 = sum(1 for t in non_tp if t["mfe_r"] >= 3.5)
        log(f"  {lbl:15s} (n={len(grp):3d}, nonTP={len(non_tp):3d}): "
            f"MFE>=0.5R:{b05:3d}({100*b05/n_nt:4.1f}%) | >=1.0R:{b10:3d}({100*b10/n_nt:4.1f}%) | "
            f">=1.5R:{b15:3d}({100*b15/n_nt:4.1f}%) | >=2.0R:{b20:3d}({100*b20/n_nt:4.1f}%) | "
            f">=2.5R:{b25:3d}({100*b25/n_nt:4.1f}%) | >=3.0R:{b30:3d}({100*b30/n_nt:4.1f}%) | >=3.5R:{b35:3d}")

    # Root Cause (b): Session comparison inside bleed windows & full 6 years
    log("\n=== 5. ROOT CAUSE (b): SESSION COMPARISON (08:00 London vs 13:30 NY vs 16:00 London Close) ===")
    for s_nm, mins in [("Fix_0800_Lon", {480}), ("Fix_1330_NY", {810}), ("Fix_1400_NY", {840}),
                       ("Fix_1500_NY", {900}), ("Fix_1600_LC(v2)", {960}), ("Multi_08+14+16", {480, 840, 960})]:
        ev_s = build_v2_events(ctx, schedule="fixed", fixed_mins=mins, dir_mode="v1_3pass",
                               trend_mode="dual_h4_d1", sl_mode="atr_h1", sl_mult=2.0, tp_r=4.0)
        tr_s = sim_iron_events(ctx, ev_s, "XAUUSD", cost_mult=1.0, use_prob_mult=False, max_pos=3,
                               allow_overlap=False, spread_cap_usd=0.80,
                               use_be=True, be_r=2.0, use_trail=False, aged_mode=0, tick_cache=tick_cache)
        log("  " + fmt_curve_row(s_nm, tr_s, "XAUUSD"))

    # Root Cause (c): Trend filter lag comparison
    log("\n=== 6. ROOT CAUSE (c): TREND FILTER LAG COMPARISON (at 16:00 UTC) ===")
    for t_nm, tm in [("Dual_H4(20/50)==D1(20/50)[v2]", "dual_h4_d1"),
                     ("H4_EMA20/50_Only", "h4_ema20_50"),
                     ("D1_EMA20/50_Only", "d1_ema20_50"),
                     ("H4_EMA50/200_Only", "h4_ema50_200"),
                     ("Dual_H4(50/200)==D1(20/50)", "dual_h450_d1")]:
        ev_t = build_v2_events(ctx, schedule="fixed", fixed_mins={960}, dir_mode="v1_3pass",
                               trend_mode=tm, sl_mode="atr_h1", sl_mult=2.0, tp_r=4.0)
        tr_t = sim_iron_events(ctx, ev_t, "XAUUSD", cost_mult=1.0, use_prob_mult=False, max_pos=3,
                               allow_overlap=False, spread_cap_usd=0.80,
                               use_be=True, be_r=2.0, use_trail=False, aged_mode=0, tick_cache=tick_cache)
        log("  " + fmt_curve_row(t_nm, tr_t, "XAUUSD"))

    # Root Cause (d): SL width & MAE stats by regime
    log("\n=== 7. ROOT CAUSE (d): SL WIDTH (2.0*ATR_H1) & MAE DISTRIBUTION ===")
    for lbl, grp in [("ALL 2021-2026", tr_v2), ("2026 H1 (Strong)", [t for t in tr_v2 if YEAR_BOUNDS[2026][0] <= t["entry_ts"] < W26_JO_LO]),
                     ("2026 Jul-Oct (Bleed)", sub_jo), ("2026 Nov-Dec (Drop)", sub_nd)]:
        if not grp:
            continue
        rsk = np.array([t["risk"] for t in grp])
        rsk_pct = np.array([100.0 * t["risk"] / t["entry"] for t in grp])
        mae = np.array([t["mae_r"] for t in grp])
        mfe = np.array([t["mfe_r"] for t in grp])
        log(f"  {lbl:22s} n={len(grp):3d} | Risk$ med={np.median(rsk):5.2f} p90={np.percentile(rsk,90):5.2f} "
            f"(Risk% med={np.median(rsk_pct):.2f}%) | MFE med={np.median(mfe):.2f}R | MAE med={np.median(mae):.2f}R")

    # Save text report
    out_txt = os.path.join(P8_RES, "p8_iron_v2_forensic.txt")
    with open(out_txt, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")

    # ==================================================================
    # HIGH-RES FORENSIC CHART
    # ==================================================================
    fig = plt.figure(figsize=(16, 11), dpi=140)
    gs = fig.add_gridspec(3, 2, height_ratios=[1.1, 1.0, 1.1], hspace=0.35, wspace=0.22)

    # Panel 1: 6-Year Equity + Top Stagnation Shaded
    ax1 = fig.add_subplot(gs[0, :])
    n_days = len(m_v2["eq_d"])
    dates = [dt.datetime.fromtimestamp((FULL_LO + i * DAY) / 1000, dt.timezone.utc) for i in range(n_days)]
    eq = m_v2["eq_d"]
    pk = np.maximum.accumulate(np.concatenate(([0.0], eq)))[1:]
    ax1.plot(dates, eq, color="#2563EB", lw=1.6, label=f"Iron v2 Base (Net={m_v2['net_r']:+.1f}R, PF={m_v2['pf']:.2f}, MaxStag={m_v2['max_stag_d']}d)")
    ax1.plot(dates, pk, color="#94A3B8", lw=0.8, ls="--", alpha=0.7, label="Peak Equity")
    for idx, (dur, d0, d1, dd, s0, s1) in enumerate(stags[:3]):
        ax1.axvspan(dates[s0], dates[s1], color="#EF4444", alpha=0.14 if idx == 0 else 0.08)
        ax1.text(dates[(s0 + s1) // 2], pk[s0] + 5, f"Stag #{idx+1}\n{dur}d (-{dd:.1f}R)",
                 ha="center", fontsize=7.5, color="#B91C1C", fontweight="bold")
    ax1.set_title("Iron Stops v2 (Enum 13) — 6-Year Equity Curve & Top 3 Underwater Stagnation Periods", fontsize=11, fontweight="bold")
    ax1.set_ylabel("Cumulative R")
    ax1.grid(alpha=0.25)
    ax1.legend(loc="upper left", fontsize=8.5)

    # Panel 2: 2026 Zoom highlighting Jul-Oct & Nov-Dec Bleed
    ax2 = fig.add_subplot(gs[1, 0])
    i26 = (YEAR_BOUNDS[2026][0] - FULL_LO) // DAY
    d26 = dates[i26:]
    eq26 = eq[i26:] - (eq[i26 - 1] if i26 > 0 else 0.0)
    ax2.plot(d26, eq26, color="#1D4ED8", lw=1.8)
    ax2.axvspan(dt.datetime(2026, 7, 1, tzinfo=dt.timezone.utc), dt.datetime(2026, 10, 15, tzinfo=dt.timezone.utc),
                color="#F59E0B", alpha=0.20, label=f"Jul-Oct Bleed ({m_v2['r_26jo']:+.1f}R, n={m_v2['n_26jo']})")
    ax2.axvspan(dt.datetime(2026, 11, 23, tzinfo=dt.timezone.utc), dt.datetime(2026, 12, 31, tzinfo=dt.timezone.utc),
                color="#EF4444", alpha=0.22, label=f"Nov-Dec Drop ({m_v2['r_26nd']:+.1f}R, n={m_v2['n_26nd']})")
    ax2.xaxis.set_major_formatter(mdates.DateFormatter("%b"))
    ax2.set_title("2026 Equity Zoom — Exact Bleed Windows", fontsize=10, fontweight="bold")
    ax2.set_ylabel("2026 Cum R")
    ax2.grid(alpha=0.25)
    ax2.legend(loc="upper left", fontsize=8)

    # Panel 3: MFE Distribution of Non-TP Trades (All-or-Nothing 4.0R Trap)
    ax3 = fig.add_subplot(gs[1, 1])
    non_tp = [t for t in tr_v2 if t["reason"] != 1]
    mfes = [t["mfe_r"] for t in non_tp]
    bins = [0, 0.5, 1.0, 1.5, 2.0, 2.5, 3.0, 3.5, 4.0]
    counts, _ = np.histogram(mfes, bins=bins)
    labels = ["0-0.5", "0.5-1", "1-1.5", "1.5-2", "2-2.5", "2.5-3", "3-3.5", "3.5-4"]
    colors = ["#94A3B8", "#94A3B8", "#F59E0B", "#F59E0B", "#EF4444", "#EF4444", "#B91C1C", "#7F1D1D"]
    bars = ax3.bar(labels, counts, color=colors, edgecolor="black", alpha=0.85)
    for b, c in zip(bars, counts):
        ax3.text(b.get_x() + b.get_width() / 2, c + 2, f"{c}", ha="center", fontsize=8)
    ax3.set_title(f"MFE of Non-TP Trades (n={len(non_tp)} / {len(tr_v2)}): Missed Profits Turning to SL/BE", fontsize=10, fontweight="bold")
    ax3.set_xlabel("Max Favorable Excursion (R) Before Reversing")
    ax3.set_ylabel("Trade Count")
    ax3.grid(axis="y", alpha=0.25)

    # Panel 4: 72-Month Calendar Heatmap
    ax4 = fig.add_subplot(gs[2, :])
    plot_monthly_heatmap(ax4, m_v2["monthly_r"], m_v2["monthly_n"],
                         title=f"Iron Stops v2 — 72-Month Calendar Heatmap (PosM={m_v2['pos_m_pct']:.1f}%, ZeroWinM={m_v2['zero_win_m']}, MaxCLM={m_v2['max_clm']})")

    out_png = os.path.join(P8_CHARTS, "p8_iron_v2_forensic.png")
    fig.savefig(out_png, bbox_inches="tight")
    plt.close(fig)
    print(f"Saved report -> {out_txt}\nSaved chart  -> {out_png}", flush=True)


if __name__ == "__main__":
    main()
