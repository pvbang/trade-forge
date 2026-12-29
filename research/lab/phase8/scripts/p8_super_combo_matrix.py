"""Phase 8 Super Combo Research: 6-Year (2021-2026) Non-Scalp Max-Profit Matrix & Cap Sensitivity.

Evaluates on Exness Real Ticks (2021-2026, Base 1.0x, Stress 1.5x, Stress 2.0x):
  Part A: Exact channel overlap audit between ComboSafe Clean (3ch) and HiWR v2 (2ch),
          plus dedup comparison (HW_500_Only, HW_500_PriceDedup, HiWR_Full_PriceDedup, HiWR_Raw).
  Part B: Full matrix A0..A3 x PortfolioRiskCap {3.0R, 5.0R, 8.0R, 0=OFF}:
          - Both conservative full-hold RiskCap AND realistic BE+-aware RiskCap (matching MQL5 QN_ActiveRiskR)
          - Both UBS-ATR Active (Soft250) and UBS-ATR Strict (Hard250)
          - Full Curve Quality Metrics + Skip% + Dec 2026 R + 2021..2026 yearly NetR
  Part C: 10,000-path circular-block bootstrap MC drawdown percentiles for preset sizing.
  Part D: High-res 4-panel PNG -> research/lab/phase8/charts/p8_super_combo_compare.png
"""
import os
import sys
import heapq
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
    curve_metrics, plot_monthly_heatmap,
)

LAB_DATA = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", "data"))


def sim_sync_cap(strats_dict, cap=0.0, be_aware=False):
    """Synchronous path-dependent portfolio simulator with exact weight-aware risk accounting.
    When be_aware=True, winning trades (R > 0) release their 1R/0.4R risk slot early once
    BE+ locks (modeled at min(exit_ts, entry_ts + min(30m, 0.15*hold))), whereas losing
    trades hold full risk until exit_ts — mirroring MQL5 QN_ActiveRiskR().
    """
    items = []
    oidx = {n: i for i, n in enumerate(strats_dict)}
    for n, tr in strats_dict.items():
        for k, t in enumerate(tr):
            if FULL_LO <= t["entry_ts"] < FULL_HI:
                items.append((t["entry_ts"], oidx[n], k, n, t))
    items.sort(key=lambda x: (x[0], x[1], x[2]))

    open_heap = []  # (release_ts, risk_w, uid)
    active_risk = 0.0
    executed = []
    skipped = 0
    max_open = 0
    max_risk = 0.0
    uid = 0

    for ets, oi, k, n, t in items:
        while open_heap and open_heap[0][0] <= ets:
            _, rw, _ = heapq.heappop(open_heap)
            active_risk -= rw
        if active_risk < 1e-9:
            active_risk = 0.0

        rw = float(t.get("weight", 1.0))
        if cap > 0.0 and active_risk + rw > cap + 1e-9:
            skipped += 1
            continue

        uid += 1
        xts = t["exit_ts"]
        if be_aware and t["R"] > 0.0:
            hold = max(0, xts - ets)
            rel_ts = ets + min(30 * 60000, int(0.15 * hold))
            if rel_ts > xts:
                rel_ts = xts
        else:
            rel_ts = xts
        heapq.heappush(open_heap, (rel_ts, rw, uid))
        active_risk += rw
        if len(open_heap) > max_open:
            max_open = len(open_heap)
        if active_risk > max_risk:
            max_risk = active_risk
        executed.append(t)

    tot = len(items)
    return dict(
        trades=executed,
        skipped=skipped,
        skip_pct=100.0 * skipped / max(tot, 1),
        max_open=max_open,
        max_risk=max_risk,
        metrics=curve_metrics(executed, "XAUUSD"),
    )


def dedup_against(target_tr, ref_tr, time_ms=3600000, price_tol=1.0):
    """Drop trades in target_tr whose same-side entry is within time_ms & price_tol of any ref_tr trade."""
    # Sort ref_tr by entry_ts for fast binary-search windowing
    ref_sorted = sorted(ref_tr, key=lambda x: x["entry_ts"])
    ref_ts = np.array([x["entry_ts"] for x in ref_sorted], dtype=np.int64)
    out = []
    dropped = 0
    for t in target_tr:
        ets = t["entry_ts"]
        lo = int(np.searchsorted(ref_ts, ets - time_ms, side="left"))
        hi = int(np.searchsorted(ref_ts, ets + time_ms, side="right"))
        dup = False
        for j in range(lo, hi):
            r = ref_sorted[j]
            if r["side"] == t["side"] and abs(r["entry"] - t["entry"]) <= price_tol:
                dup = True
                break
        if dup:
            dropped += 1
        else:
            out.append(t)
    return out, dropped


def mc_dd_percentiles(trades, n_paths=10000, block_days=5, seed=42):
    m = curve_metrics(trades, "XAUUSD")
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
    return dict(
        dd_p50=float(np.percentile(dds, 50)),
        dd_p90=float(np.percentile(dds, 90)),
        dd_p95=float(np.percentile(dds, 95)),
        dd_p99=float(np.percentile(dds, 99)),
        worst_day_r=float(np.min(dr)),
    )


def fmt_row(nm, cap, res):
    m = res["metrics"]
    dec26 = m["monthly_r"].get("2026-12", 0.0)
    min_mo = min(m["monthly_n"].values()) if m["monthly_n"] else 0
    yrs = " ".join(f"{str(y)[2:]}:{m['years'][y]['net']:+.0f}" for y in YEARS)
    cap_s = "OFF" if cap <= 0 else f"{cap:.0f}R"
    return (
        f"  {nm:18s} {cap_s:3s} | n={m['n']:4d} sk={res['skip_pct']:4.1f}% "
        f"Net={m['net_r']:+6.1f} Ann={m['ann_r']:+5.1f} PF={m['pf']:4.2f} WR={m['wr']:4.1f}% "
        f"DD={m['maxdd_r']:4.1f} Cal={m['calmar']:4.2f} CL={m['max_cl']:2d} "
        f"Stag={m['max_stag_d']:3d}d PosM={m['pos_m_pct']:4.1f}% MinN={min_mo:2d} "
        f"Dec26={dec26:+5.1f} | {m['pos_years']}/6 {yrs}"
    )


def main():
    t0 = time.time()
    lines = []
    def log(s=""):
        lines.append(s)
        print(s, flush=True)

    log("=" * 155)
    log("PHASE 8 SUPER COMBO RESEARCH: NON-SCALP MAX-PROFIT MATRIX (A0..A3 x CAP {3,5,8,0}) ON 6-YEAR EXNESS REAL TICKS (2021-2026)")
    log("=" * 155)

    vp = pickle.load(open(os.path.join(LAB_DATA, "phase6", "validation_portfolio.pkl"), "rb"))
    fin = vp["finalists"]

    # ==================================================================
    # PART A: EXACT CHANNEL OVERLAP AUDIT (ComboSafe Clean vs HiWR v2)
    # ==================================================================
    log("\n=== PART A: CHANNEL OVERLAP AUDIT (ComboSafe Clean 3ch vs HiWR v2 2ch) ===")
    cs1 = fin["ComboSafe_Clean"][1.0]
    hw1 = fin["HiWR_v2"][1.0]
    for comp in ("HW_1500", "HW_500"):
        sub = [t for t in hw1 if t["component"] == comp]
        _, d60 = dedup_against(sub, cs1, time_ms=60000, price_tol=1.0)
        uniq_1h, d1h = dedup_against(sub, cs1, time_ms=3600000, price_tol=1.0)
        m_all = curve_metrics(sub, "XAUUSD")
        m_uniq = curve_metrics(uniq_1h, "XAUUSD")
        log(f"  {comp:8s}: total n={len(sub):3d} (Net={m_all['net_r']:+6.1f}R PF={m_all['pf']:.2f}) | "
            f"dup<=60s&$1={d60:3d} ({100*d60/len(sub):5.1f}%) | "
            f"dup<=1h&$1={d1h:3d} ({100*d1h/len(sub):5.1f}%) | "
            f"UNIQUE n={len(uniq_1h):3d} (Net={m_uniq['net_r']:+6.1f}R PF={m_uniq['pf']:.2f} WR={m_uniq['wr']:.1f}%)")

    # Compare Stress 2.0x incremental value of unique HW_1500 vs unique HW_500
    cs2 = fin["ComboSafe_Clean"][2.0]
    hw2 = fin["HiWR_v2"][2.0]
    for comp in ("HW_1500", "HW_500"):
        sub2 = [t for t in hw2 if t["component"] == comp]
        u2, _ = dedup_against(sub2, cs2, time_ms=3600000, price_tol=1.0)
        m_u2 = curve_metrics(u2, "XAUUSD")
        log(f"  {comp:8s} UNIQUE @ Stress 2.0x: n={len(u2):3d} Net={m_u2['net_r']:+6.1f}R PF={m_u2['pf']:.2f} WR={m_u2['wr']:.1f}% posY={m_u2['pos_years']}/6")

    # ==================================================================
    # PART B: COMPLETE MATRIX A0..A3 x CAP {3, 5, 8, 0} @ 1.0x, 1.5x, 2.0x
    # ==================================================================
    results = {}  # (cm, be_aware, cand_name, cap) -> res
    for cm in (1.0, 1.5, 2.0):
        cs_t = fin["ComboSafe_Clean"][cm]
        hw_t = fin["HiWR_v2"][cm]
        rp_t = fin["Reaper_Safe2347_Clean"][cm]
        ti_t = fin["TitanH1_Pct_Clean"][cm]
        ua_t = fin["UBS_v2_Soft250_g50"][cm]
        us_t = fin["UBS_P5_Hard250"][cm]

        hw500_raw = [t for t in hw_t if t["component"] == "HW_500"]
        hw500_ded, _ = dedup_against(hw500_raw, cs_t, time_ms=3600000, price_tol=1.0)
        hw_all_ded, _ = dedup_against(hw_t, cs_t, time_ms=3600000, price_tol=1.0)

        cands = [
            ("A0_Trio",           {"CS": cs_t, "RP": rp_t, "TI": ti_t}),
            ("A1_Quad_HW500Ded",  {"CS": cs_t, "HW": hw500_ded, "RP": rp_t, "TI": ti_t}),
            ("A1_Quad_FullDed",   {"CS": cs_t, "HW": hw_all_ded, "RP": rp_t, "TI": ti_t}),
            ("A2_Trio+UBS_Act",   {"CS": cs_t, "RP": rp_t, "TI": ti_t, "UA": ua_t}),
            ("A2_Trio+UBS_Str",   {"CS": cs_t, "RP": rp_t, "TI": ti_t, "US": us_t}),
            ("A3_Penta_Act_Ded",  {"CS": cs_t, "HW": hw500_ded, "RP": rp_t, "TI": ti_t, "UA": ua_t}),
            ("A3s_Penta_Str_Ded", {"CS": cs_t, "HW": hw500_ded, "RP": rp_t, "TI": ti_t, "US": us_t}),
        ]

        log(f"\n=== PART B (COST {cm:.1f}x — CONSERVATIVE FULL-HOLD CAP) ===")
        for nm, sd in cands:
            for cap in (3.0, 5.0, 8.0, 0.0):
                r = sim_sync_cap(sd, cap=cap, be_aware=False)
                results[(cm, False, nm, cap)] = r
                log(fmt_row(nm, cap, r))

        if cm in (1.0, 2.0):
            log(f"\n=== PART B-BE (COST {cm:.1f}x — REALISTIC BE+-AWARE CAP, MATCHING MQL5 QN_ActiveRiskR) ===")
            for nm, sd in cands:
                if nm in ("A1_Quad_FullDed",):
                    continue
                for cap in (3.0, 5.0, 8.0, 0.0):
                    r = sim_sync_cap(sd, cap=cap, be_aware=True)
                    results[(cm, True, nm, cap)] = r
                    log(fmt_row(nm + "*", cap, r))

    # ==================================================================
    # PART C: 10,000-PATH MC DRAWDOWN SIZING (Trio vs Penta Strict vs Penta Active)
    # ==================================================================
    log("\n=== PART C: 10,000-PATH BLOCK-BOOTSTRAP MC DRAWDOWN & RISK SIZING (BASE 1.0x) ===")
    log(f"  {'Candidate':24s} | {'HistDD':7s} | {'MC p50':7s} | {'MC p90':7s} | {'MC p95':7s} | {'MC p99':7s} | {'WstDay':7s} | {'@1% Risk p95DD':14s}")
    mc_targets = [
        ("A0_Trio", 3.0),
        ("A0_Trio", 0.0),
        ("A3s_Penta_Str_Ded", 5.0),
        ("A3s_Penta_Str_Ded", 8.0),
        ("A3s_Penta_Str_Ded", 0.0),
        ("A3_Penta_Act_Ded", 5.0),
        ("A3_Penta_Act_Ded", 0.0),
    ]
    for nm, cap in mc_targets:
        res = results[(1.0, True, nm, cap)]
        m = res["metrics"]
        mc = mc_dd_percentiles(res["trades"], n_paths=10000, block_days=5)
        lbl = f"{nm} ({'OFF' if cap == 0 else f'{cap:.0f}R'})"
        log(f"  {lbl:24s} | {m['maxdd_r']:6.1f}R | {mc['dd_p50']:6.1f}R | {mc['dd_p90']:6.1f}R | "
            f"{mc['dd_p95']:6.1f}R | {mc['dd_p99']:6.1f}R | {mc['worst_day_r']:+6.1f}R | {mc['dd_p95']:6.1f}%")

    out_txt = os.path.join(P8_RES, "p8_super_combo_matrix.txt")
    with open(out_txt, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")

    # ==================================================================
    # PART D: HIGH-RES 4-PANEL COMPARISON CHART
    # ==================================================================
    fig = plt.figure(figsize=(17, 11), dpi=140)
    gs = fig.add_gridspec(2, 2, hspace=0.32, wspace=0.22)
    m_ref = results[(1.0, True, "A0_Trio", 3.0)]["metrics"]
    n_days = len(m_ref["eq_d"])
    dates = [dt.datetime.fromtimestamp((FULL_LO + i * DAY) / 1000, dt.timezone.utc) for i in range(n_days)]

    # Panel 1: 6-Year Equity Curves (Base 1.0x solid + Stress 2.0x dashed for top contenders)
    ax1 = fig.add_subplot(gs[0, 0])
    plot_specs = [
        ("A0_Trio",           3.0, "#64748B", 1.5, "A0 Trio (Cap 3R)"),
        ("A0_Trio",           0.0, "#38BDF8", 1.5, "A0 Trio (Cap OFF)"),
        ("A1_Quad_HW500Ded",  0.0, "#A855F7", 1.4, "A1 Quad HW500Ded (OFF)"),
        ("A3_Penta_Act_Ded",  0.0, "#F59E0B", 1.7, "A3 Penta Active (OFF)"),
        ("A3s_Penta_Str_Ded", 0.0, "#10B981", 2.2, "A3s Penta Strict (OFF) [WINNER]"),
    ]
    for nm, cap, col, lw, lbl in plot_specs:
        m1 = results[(1.0, True, nm, cap)]["metrics"]
        m2 = results[(2.0, True, nm, cap)]["metrics"]
        ax1.plot(dates, m1["eq_d"], color=col, lw=lw,
                 label=f"{lbl} | 1x:{m1['net_r']:+.0f}R Cal={m1['calmar']:.2f} | 2x:{m2['net_r']:+.0f}R")
        if nm in ("A0_Trio", "A3s_Penta_Str_Ded") and cap == 0.0:
            ax1.plot(dates, m2["eq_d"], color=col, lw=1.1, ls="--", alpha=0.65)
    ax1.set_title("6-Year Equity: Trio vs Quad vs Penta (Solid=1.0x, Dashed=Stress 2.0x)", fontsize=10, fontweight="bold")
    ax1.set_ylabel("Cumulative R")
    ax1.grid(alpha=0.25)
    ax1.legend(loc="upper left", fontsize=7.3)

    # Panel 2: Cap Sensitivity (Cap 3R, 5R, 8R, OFF — Annual NetR & Calmar @ Base 1.0x BE+-aware)
    ax2 = fig.add_subplot(gs[0, 1])
    caps = [3.0, 5.0, 8.0, 0.0]
    x = np.arange(len(caps))
    w = 0.24
    for idx_c, (nm, col, lbl) in enumerate([
        ("A0_Trio",           "#38BDF8", "A0 Trio"),
        ("A3_Penta_Act_Ded",  "#F59E0B", "A3 Penta Active"),
        ("A3s_Penta_Str_Ded", "#10B981", "A3s Penta Strict"),
    ]):
        anns = [results[(1.0, True, nm, c)]["metrics"]["ann_r"] for c in caps]
        cals = [results[(1.0, True, nm, c)]["metrics"]["calmar"] for c in caps]
        bars = ax2.bar(x + (idx_c - 1) * w, anns, w, color=col, alpha=0.85, edgecolor="black", label=lbl)
        for b, a, cl in zip(bars, anns, cals):
            ax2.text(b.get_x() + b.get_width() / 2, a + 1.5, f"{a:.0f}R\n({cl:.1f})", ha="center", va="bottom", fontsize=6.8)
    ax2.set_xticks(x)
    ax2.set_xticklabels(["Cap 3R", "Cap 5R", "Cap 8R", "Cap OFF"], fontsize=9)
    ax2.set_ylabel("Annualized Net R (Base 1.0x, BE+-Aware)")
    ax2.set_title("PortfolioRiskCap Sensitivity: Annual NetR & (Calmar)", fontsize=10, fontweight="bold")
    ax2.grid(axis="y", alpha=0.25)
    ax2.legend(loc="upper left", fontsize=8)

    # Panel 3: 2026 Equity Zoom (highlighting Jul-Oct & Dec 2026)
    ax3 = fig.add_subplot(gs[1, 0])
    i26 = (YEAR_BOUNDS[2026][0] - FULL_LO) // DAY
    d26 = dates[i26:]
    for nm, cap, col, lw, lbl in [
        ("A0_Trio",           3.0, "#64748B", 1.5, "A0 Trio (3R)"),
        ("A3_Penta_Act_Ded",  0.0, "#F59E0B", 1.6, "A3 Penta Active (OFF)"),
        ("A3s_Penta_Str_Ded", 5.0, "#3B82F6", 1.5, "A3s Penta Strict (5R)"),
        ("A3s_Penta_Str_Ded", 0.0, "#10B981", 2.2, "A3s Penta Strict (OFF)"),
    ]:
        eq = results[(1.0, True, nm, cap)]["metrics"]["eq_d"]
        eq26 = eq[i26:] - (eq[i26 - 1] if i26 > 0 else 0.0)
        dec26 = results[(1.0, True, nm, cap)]["metrics"]["monthly_r"].get("2026-12", 0.0)
        ax3.plot(d26, eq26, color=col, lw=lw, label=f"{lbl} (2026:{eq26[-1]:+.0f}R | Dec:{dec26:+.1f}R)")
    ax3.axvspan(dt.datetime(2026, 7, 1, tzinfo=dt.timezone.utc), dt.datetime(2026, 10, 15, tzinfo=dt.timezone.utc), color="#F59E0B", alpha=0.12)
    ax3.axvspan(dt.datetime(2026, 12, 1, tzinfo=dt.timezone.utc), dt.datetime(2026, 12, 31, tzinfo=dt.timezone.utc), color="#10B981", alpha=0.14)
    ax3.xaxis.set_major_formatter(mdates.DateFormatter("%b"))
    ax3.set_title("2026 Equity Zoom: Trio vs Penta Strict/Active (Dec 2026 Green Highlight)", fontsize=10, fontweight="bold")
    ax3.set_ylabel("2026 Cum R")
    ax3.grid(alpha=0.25)
    ax3.legend(loc="upper left", fontsize=7.5)

    # Panel 4: 72-Month Heatmap of Winner (A3s_Penta_Str_Ded, Cap OFF)
    ax4 = fig.add_subplot(gs[1, 1])
    mw = results[(1.0, True, "A3s_Penta_Str_Ded", 0.0)]["metrics"]
    plot_monthly_heatmap(
        ax4, mw["monthly_r"], mw["monthly_n"],
        title=f"Flagship Penta Strict (Cap OFF) — 72-Mo Heatmap (PosM={mw['pos_m_pct']:.1f}%, MinN={min(mw['monthly_n'].values())}/mo, 6/6 Yrs)",
    )

    out_png = os.path.join(P8_CHARTS, "p8_super_combo_compare.png")
    fig.savefig(out_png, bbox_inches="tight")
    plt.close(fig)
    print(f"Done in {time.time()-t0:.1f}s -> {out_txt}\nChart -> {out_png}", flush=True)


if __name__ == "__main__":
    main()
