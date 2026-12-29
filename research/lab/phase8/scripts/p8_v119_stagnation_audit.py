"""Phase 8 Pillar 2: Complete v1.19 Stagnation, UBS-ATR 4-Mo Flat & Late-Dec 6-Year Seasonality Audit.

Audits all curated v1.19 strategies on 6 years Exness Real Ticks (2021-2026) using Phase 8
Curve Quality Metrics:
  - Flagship Trio (cap 3.0R), ComboSafe Clean, HiWR v2, Reaper Safe, Titan H1,
    UBS-ATR Strict, UBS-ATR Active (Soft250), Breakout Duo (4ch), Trend Pullback ATR,
    Iron Stops v1 (Flat1x), Iron Stops v2 (Enum 13)
Deep-dives:
  A. Why UBS-ATR went flat Jul-Nov 2026 (month-by-month ATR_D1/med250, n, WR, NetR + 2021-2025 stags)
  B. Why Flagship Trio dipped last 2 weeks of Dec 2026 — 6-year seasonality study (Dec 18-31 / Dec 20-31 / Dec 22-Jan 2)
  C. Minimalist structural check: does a causal Holiday Blackout (Dec 20-Jan 2) improve >=5/6 years & Stress 2.0x?
Generates high-res PNG -> phase8/charts/p8_v119_stagnation_audit.png
"""
import os
import sys
import pickle
import datetime as dt
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import matplotlib.dates as mdates

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p8lib import (
    P8_RES, P8_CHARTS, YEARS, YEAR_BOUNDS, DAY, HOUR, FULL_LO, FULL_HI,
    load_tf_bars, load_year_ticks_contig, d1_atr_causal, p8_stress_cost,
    curve_metrics, fmt_curve_row, top_stagnations, simulate_multi_portfolio,
    plot_monthly_heatmap,
)
from p7lib import prep_iron_context, sim_iron_events, ema_mt5, atr_wilder
from p7_iron_v2_research import build_v2_events

LAB_DATA = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", "data"))


def sim_trend_pullback_xau(tick_cache, cost_mult=1.0):
    """Faithful tick-exact simulation of TrendEngine.mqh (Enum 11) on XAUUSD 2021-2026."""
    m15 = load_tf_bars("XAUUSD", "M15")
    h1 = load_tf_bars("XAUUSD", "H1")
    t15 = m15["ts"].astype(np.int64)
    o15, h15, l15, c15 = m15["o"], m15["h"], m15["l"], m15["c"]
    t1h = h1["ts"].astype(np.int64)
    h1h, l1h, c1h = h1["h"], h1["l"], h1["c"]

    atr14 = atr_wilder(h15, l15, c15, 14)
    atr50 = atr_wilder(h15, l15, c15, 50)
    ema20 = ema_mt5(c15, 20)
    ema50h = ema_mt5(c1h, 50)
    ema100h = ema_mt5(c1h, 100)
    atr1h = atr_wilder(h1h, l1h, c1h, 14)

    h1_close_t = t1h + HOUR
    events = []
    for j in range(60, len(t15) - 1):
        # Closed M15 bar j -> decision at bar j+1 open = t15[j] + 15m
        dec_t = int(t15[j] + 15 * 60000)
        d = dt.datetime.fromtimestamp(dec_t / 1000, dt.timezone.utc)
        if d.hour < 12 or d.hour >= 20:
            continue
        a = atr14[j]; aslow = atr50[j]
        if np.isnan(a) or np.isnan(aslow) or a <= 1.0 or (aslow > 0 and a / aslow < 1.0):
            continue
        ih = int(np.searchsorted(h1_close_t, dec_t, side="right")) - 1
        if ih < 105 or np.isnan(atr1h[ih]) or atr1h[ih] <= 0:
            continue
        ef = ema50h[ih]; es = ema100h[ih]
        strength = abs(ef - es) / atr1h[ih]
        if strength < 0.8:
            continue
        htf_dir = 1 if ef > es else -1
        # Pullback reclaim of M15 EMA20
        side = 0
        if htf_dir > 0:
            if l15[j] <= ema20[j] and c15[j] > ema20[j] and c15[j] > o15[j]:
                ext = (c15[j] - ema20[j]) / a
                if ext <= 1.5:
                    side = 1
                    sl = min(l15[j], l15[j - 1]) - 0.25 * a
        else:
            if h15[j] >= ema20[j] and c15[j] < ema20[j] and c15[j] < o15[j]:
                ext = (ema20[j] - c15[j]) / a
                if ext <= 1.5:
                    side = -1
                    sl = max(h15[j], h15[j - 1]) + 0.25 * a
        if side == 0:
            continue
        events.append(dict(
            entry_ts=dec_t, side=side, sl=float(sl), tp=0.0,
            atr15=float(a), span=float(a), prob_mult=1.0, pass_used=0, utc_hour=d.hour,
        ))
    ctx = prep_iron_context("XAUUSD")
    return sim_iron_events(
        ctx, events, "XAUUSD", cost_mult=cost_mult, use_prob_mult=False,
        max_pos=1, allow_overlap=False, spread_cap_usd=0.60,
        use_be=False, use_trail=True, trail_start_r=0.5, trail_mult=2.5,
        lock_r=0.0, remove_tp_on_trail=False, aged_mode=0,
        max_hold_sec=96 * 900.0, tick_cache=tick_cache,
    )


def holiday_slice_stats(trades, md_start=(12, 20), md_end=(12, 31)):
    """Compute per-year and aggregate R/WR/n for a calendar month-day window across 2021-2026."""
    by_yr = {}
    all_r = []
    for y in YEARS:
        sub = []
        for t in trades:
            d = dt.datetime.fromtimestamp(t["entry_ts"] / 1000, dt.timezone.utc)
            if d.year != y:
                continue
            md = (d.month, d.day)
            if md_start <= md <= md_end:
                sub.append(t["R"])
        by_yr[y] = (len(sub), float(sum(sub)), (100.0 * sum(1 for r in sub if r > 0) / len(sub)) if sub else 0.0)
        all_r.extend(sub)
    neg_yrs = sum(1 for y in YEARS if by_yr[y][0] > 0 and by_yr[y][1] < 0)
    act_yrs = sum(1 for y in YEARS if by_yr[y][0] > 0)
    return dict(n=len(all_r), net=float(sum(all_r)),
                wr=(100.0 * sum(1 for r in all_r if r > 0) / len(all_r)) if all_r else 0.0,
                neg_yrs=neg_yrs, act_yrs=act_yrs, by_yr=by_yr)


def main():
    lines = []
    def log(s=""):
        lines.append(s)
        print(s, flush=True)

    log("=" * 130)
    log("PHASE 8 PILLAR 2: COMPLETE v1.19 CURVE QUALITY, STAGNATION, UBS-ATR & LATE-DEC SEASONALITY AUDIT (2021-2026)")
    log("=" * 130)

    # Load cached Phase 6 & Phase 7 trades
    vp = pickle.load(open(os.path.join(LAB_DATA, "phase6", "validation_portfolio.pkl"), "rb"))
    bc = pickle.load(open(os.path.join(LAB_DATA, "phase6", "beaver_core.pkl"), "rb"))
    p7a = pickle.load(open(os.path.join(LAB_DATA, "..", "phase7", "results", "p7_step1_audit.pkl"), "rb"))
    p7r = pickle.load(open(os.path.join(LAB_DATA, "..", "phase7", "results", "p7_step3_research.pkl"), "rb"))

    fin = vp["finalists"]
    # Build Flagship Trio synchronous (cap 3.0R) from cached components
    trio_1x = simulate_multi_portfolio(
        {"ComboSafe": fin["ComboSafe_Clean"][1.0],
         "ReaperSafe": fin["Reaper_Safe2347_Clean"][1.0],
         "TitanH1": fin["TitanH1_Pct_Clean"][1.0]},
        cap=3.0,
    )["trades"]
    trio_2x = simulate_multi_portfolio(
        {"ComboSafe": fin["ComboSafe_Clean"][2.0],
         "ReaperSafe": fin["Reaper_Safe2347_Clean"][2.0],
         "TitanH1": fin["TitanH1_Pct_Clean"][2.0]},
        cap=3.0,
    )["trades"]

    tick_cache = {("XAUUSD", yr): load_year_ticks_contig("XAUUSD", yr) for yr in YEARS}
    tr_trend_1x = sim_trend_pullback_xau(tick_cache, 1.0)
    tr_trend_2x = sim_trend_pullback_xau(tick_cache, 2.0)

    # Iron v2 exact
    ctx = prep_iron_context("XAUUSD")
    ev_v2 = build_v2_events(ctx, schedule="fixed", fixed_mins={960}, dir_mode="v1_3pass",
                            trend_mode="dual_h4_d1", sl_mode="atr_h1", sl_mult=2.0, tp_r=4.0)
    tr_v2_1x = sim_iron_events(ctx, ev_v2, "XAUUSD", cost_mult=1.0, use_prob_mult=False, max_pos=3,
                               allow_overlap=False, spread_cap_usd=0.80, use_be=True, be_r=2.0,
                               use_trail=False, aged_mode=0, tick_cache=tick_cache)
    tr_v2_2x = sim_iron_events(ctx, ev_v2, "XAUUSD", cost_mult=2.0, use_prob_mult=False, max_pos=3,
                               allow_overlap=False, spread_cap_usd=0.80, use_be=True, be_r=2.0,
                               use_trail=False, aged_mode=0, tick_cache=tick_cache)

    strats_1x = {
        "0_Flagship_Trio(cap3)":  trio_1x,
        "1_ComboSafe_Clean":      fin["ComboSafe_Clean"][1.0],
        "2_HiWR_v2":              fin["HiWR_v2"][1.0],
        "3_Reaper_Safe":          fin["Reaper_Safe2347_Clean"][1.0],
        "4_Titan_H1_Pct":         fin["TitanH1_Pct_Clean"][1.0],
        "5_UBS_ATR_Strict":       fin["UBS_P5_Hard250"][1.0],
        "6_UBS_ATR_Active":       fin["UBS_v2_Soft250_g50"][1.0],
        "10_Breakout_Duo(4ch)":   bc["Mode15_Combo_Safe"],
        "11_Trend_Pullback_ATR":  tr_trend_1x,
        "12_Iron_v1_Flat1x":      p7r["tr_v1_flat"],
        "13_Iron_v2_Enum13":      tr_v2_1x,
    }
    strats_2x = {
        "0_Flagship_Trio(cap3)":  trio_2x,
        "1_ComboSafe_Clean":      fin["ComboSafe_Clean"][2.0],
        "2_HiWR_v2":              fin["HiWR_v2"][2.0],
        "3_Reaper_Safe":          fin["Reaper_Safe2347_Clean"][2.0],
        "4_Titan_H1_Pct":         fin["TitanH1_Pct_Clean"][2.0],
        "5_UBS_ATR_Strict":       fin["UBS_P5_Hard250"][2.0],
        "6_UBS_ATR_Active":       fin["UBS_v2_Soft250_g50"][2.0],
        "11_Trend_Pullback_ATR":  tr_trend_2x,
        "13_Iron_v2_Enum13":      tr_v2_2x,
    }

    log("\n=== 1. FULL v1.19 CURVE QUALITY MASTER TABLE (BASE 1.0x, 2021-2026) ===")
    metrics_map = {}
    for nm, tr in strats_1x.items():
        metrics_map[nm] = curve_metrics(tr, "XAUUSD")
        log("  " + fmt_curve_row(nm, tr, "XAUUSD"))

    log("\n=== 2. STRESS 2.0x CURVE QUALITY COMPARISON ===")
    for nm, tr in strats_2x.items():
        log("  " + fmt_curve_row(nm + "_S2x", tr, "XAUUSD"))

    # ==================================================================
    # DEEP-DIVE A: WHY UBS-ATR WENT FLAT JUL-NOV 2026
    # ==================================================================
    log("\n=== 3. ANOMALY A: UBS-ATR 4-MONTH FLAT (JUL-NOV 2026) DIAGNOSIS ===")
    m5 = load_tf_bars("XAUUSD", "M5")
    ac = d1_atr_causal(m5)
    ts5 = m5["ts"].astype(np.int64)
    atr5 = ac["atr"]; med5 = ac["meds"][250]
    u_str = strats_1x["5_UBS_ATR_Strict"]
    u_act = strats_1x["6_UBS_ATR_Active"]
    log(f"  {'Month':7s} | {'ATR_D1':7s} | {'Med250':7s} | {'Ratio':6s} | {'%>=Med':6s} | {'Strict n/R':13s} | {'Active n/R/WR':18s}")
    for mo in range(1, 13):
        t0 = int(dt.datetime(2026, mo, 1, tzinfo=dt.timezone.utc).timestamp() * 1000)
        t1 = int(dt.datetime(2026 + (mo // 12), (mo % 12) + 1, 1, tzinfo=dt.timezone.utc).timestamp() * 1000)
        mask = (ts5 >= t0) & (ts5 < t1) & (med5 > 0)
        ma = float(np.median(atr5[mask])) if mask.any() else 0.0
        mm = float(np.median(med5[mask])) if mask.any() else 0.0
        pct_hi = float(np.mean(atr5[mask] >= med5[mask]) * 100.0) if mask.any() else 0.0
        st_m = [t["R"] for t in u_str if t0 <= t["exit_ts"] < t1]
        ac_m = [t["R"] for t in u_act if t0 <= t["exit_ts"] < t1]
        wr_ac = (100.0 * sum(1 for r in ac_m if r > 0) / len(ac_m)) if ac_m else 0.0
        log(f"  2026-{mo:02d} | {ma:7.2f} | {mm:7.2f} | {ma/max(mm,1e-9):6.2f} | {pct_hi:5.1f}% | "
            f"{len(st_m):3d} / {sum(st_m):+6.2f}R | {len(ac_m):3d} / {sum(ac_m):+6.2f}R ({wr_ac:4.1f}%)")

    log("\n  Top 3 Stagnation Periods — UBS-ATR Strict vs Active:")
    for nm in ("5_UBS_ATR_Strict", "6_UBS_ATR_Active", "0_Flagship_Trio(cap3)"):
        stags = top_stagnations(strats_1x[nm], k=3)
        s_txt = " | ".join(f"{d}d ({d0}..{d1}, DD={dd:.1f}R)" for d, d0, d1, dd, _, _ in stags)
        log(f"    {nm:24s}: {s_txt}")

    # ==================================================================
    # DEEP-DIVE B: 6-YEAR LATE-DECEMBER SEASONALITY (DEC 18-31 / DEC 20-31)
    # ==================================================================
    log("\n=== 4. ANOMALY B: 6-YEAR LATE-DECEMBER HOLIDAY SEASONALITY (2021-2026) ===")
    for w_lbl, d0, d1 in [("Dec 18-31", (12, 18), (12, 31)),
                          ("Dec 20-31", (12, 20), (12, 31)),
                          ("Dec 22-31", (12, 22), (12, 31))]:
        log(f"\n  --- Window: {w_lbl} ---")
        for nm in ("0_Flagship_Trio(cap3)", "1_ComboSafe_Clean", "3_Reaper_Safe",
                   "4_Titan_H1_Pct", "6_UBS_ATR_Active", "13_Iron_v2_Enum13"):
            hs = holiday_slice_stats(strats_1x[nm], d0, d1)
            yrs_s = " ".join(f"{str(y)[2:]}:{hs['by_yr'][y][1]:+.1f}({hs['by_yr'][y][0]})" for y in YEARS)
            log(f"    {nm:24s} n={hs['n']:3d} WR={hs['wr']:4.1f}% Net={hs['net']:+6.1f}R NegY={hs['neg_yrs']}/{hs['act_yrs']} | {yrs_s}")

    # Check counterfactual: Flagship Trio with Dec 20-31 blackout (Base 1.0x & Stress 2.0x)
    log("\n  --- Counterfactual Check: Flagship Trio Excluding Dec 20-31 ---")
    for lbl, tr_src in [("Trio_Base1.0x", trio_1x), ("Trio_Stress2.0x", trio_2x)]:
        tr_nohol = [t for t in tr_src if not (
            dt.datetime.fromtimestamp(t["entry_ts"] / 1000, dt.timezone.utc).month == 12 and
            dt.datetime.fromtimestamp(t["entry_ts"] / 1000, dt.timezone.utc).day >= 20
        )]
        log("    " + fmt_curve_row(lbl + "_Orig", tr_src, "XAUUSD"))
        log("    " + fmt_curve_row(lbl + "_NoDec20+", tr_nohol, "XAUUSD"))

    out_txt = os.path.join(P8_RES, "p8_v119_stagnation_audit.txt")
    with open(out_txt, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")

    # ==================================================================
    # HIGH-RES COMPARISON PNG
    # ==================================================================
    fig, axes = plt.subplots(2, 2, figsize=(16, 10), dpi=140)
    n_days = len(metrics_map["0_Flagship_Trio(cap3)"]["eq_d"])
    dates = [dt.datetime.fromtimestamp((FULL_LO + i * DAY) / 1000, dt.timezone.utc) for i in range(n_days)]

    # Panel 1: 6-Year Equity Curves of Top v1.19 Engines
    ax = axes[0, 0]
    plot_keys = [
        ("0_Flagship_Trio(cap3)", "#10B981", 2.0),
        ("1_ComboSafe_Clean", "#3B82F6", 1.3),
        ("3_Reaper_Safe", "#8B5CF6", 1.3),
        ("6_UBS_ATR_Active", "#F59E0B", 1.3),
        ("13_Iron_v2_Enum13", "#EF4444", 1.5),
    ]
    for nm, col, lw in plot_keys:
        m = metrics_map[nm]
        ax.plot(dates, m["eq_d"], color=col, lw=lw,
                label=f"{nm} (Net={m['net_r']:+.0f}R, Stag={m['max_stag_d']}d, PosM={m['pos_m_pct']:.0f}%)")
    ax.set_title("v1.19 Curated Engines — 6-Year Equity Curves (2021-2026)", fontsize=10, fontweight="bold")
    ax.set_ylabel("Cumulative R")
    ax.grid(alpha=0.25)
    ax.legend(loc="upper left", fontsize=7.5)

    # Panel 2: Max Stagnation Days vs % Positive Months Bar Comparison
    ax = axes[0, 1]
    nms = list(strats_1x.keys())
    short_nms = [n.split("_", 1)[1][:16] for n in nms]
    stags_v = [metrics_map[n]["max_stag_d"] for n in nms]
    posm_v = [metrics_map[n]["pos_m_pct"] for n in nms]
    x = np.arange(len(nms))
    colors = ["#10B981" if s < 120 else ("#F59E0B" if s < 220 else "#EF4444") for s in stags_v]
    bars = ax.barh(x, stags_v, color=colors, edgecolor="black", alpha=0.85)
    ax.set_yticks(x)
    ax.set_yticklabels(short_nms, fontsize=8)
    ax.invert_yaxis()
    for b, s, pm in zip(bars, stags_v, posm_v):
        ax.text(s + 5, b.get_y() + b.get_height() / 2, f"{s}d | PosM={pm:.0f}%", va="center", fontsize=7.5)
    ax.axvline(90, color="#10B981", ls="--", lw=1, alpha=0.7)
    ax.set_title("Max Stagnation Days (Lower = Better) & % Positive Months", fontsize=10, fontweight="bold")
    ax.set_xlabel("Max Underwater Duration (Calendar Days)")
    ax.grid(axis="x", alpha=0.25)

    # Panel 3: 2026 Zoom (Trio vs UBS Active vs Iron v2)
    ax = axes[1, 0]
    i26 = (YEAR_BOUNDS[2026][0] - FULL_LO) // DAY
    d26 = dates[i26:]
    for nm, col, lw in [("0_Flagship_Trio(cap3)", "#10B981", 2.0),
                        ("6_UBS_ATR_Active", "#F59E0B", 1.5),
                        ("5_UBS_ATR_Strict", "#94A3B8", 1.2),
                        ("13_Iron_v2_Enum13", "#EF4444", 1.6)]:
        eq = metrics_map[nm]["eq_d"]
        eq26 = eq[i26:] - (eq[i26 - 1] if i26 > 0 else 0.0)
        ax.plot(d26, eq26, color=col, lw=lw, label=nm)
    ax.axvspan(dt.datetime(2026, 7, 1, tzinfo=dt.timezone.utc), dt.datetime(2026, 10, 15, tzinfo=dt.timezone.utc),
               color="#F59E0B", alpha=0.12)
    ax.axvspan(dt.datetime(2026, 12, 18, tzinfo=dt.timezone.utc), dt.datetime(2026, 12, 31, tzinfo=dt.timezone.utc),
               color="#EF4444", alpha=0.18)
    ax.xaxis.set_major_formatter(mdates.DateFormatter("%b"))
    ax.set_title("2026 Equity Zoom: Trio vs UBS-ATR vs Iron v2", fontsize=10, fontweight="bold")
    ax.set_ylabel("2026 Cum R")
    ax.grid(alpha=0.25)
    ax.legend(loc="upper left", fontsize=7.5)

    # Panel 4: Flagship Trio 72-Month Heatmap
    m_trio = metrics_map["0_Flagship_Trio(cap3)"]
    plot_monthly_heatmap(axes[1, 1], m_trio["monthly_r"], m_trio["monthly_n"],
                         title=f"Flagship Trio (XAUUSD) — 72-Month Heatmap (PosM={m_trio['pos_m_pct']:.1f}%, Stag={m_trio['max_stag_d']}d)")

    plt.tight_layout()
    out_png = os.path.join(P8_CHARTS, "p8_v119_stagnation_audit.png")
    fig.savefig(out_png, bbox_inches="tight")
    plt.close(fig)
    print(f"Saved report -> {out_txt}\nSaved chart  -> {out_png}", flush=True)


if __name__ == "__main__":
    main()
