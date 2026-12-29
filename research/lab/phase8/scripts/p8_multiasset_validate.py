"""Phase 8 Pillar 3D: Rigorous Scientific Validation of All Non-XAU Multi-Asset Finalists.

Validates every surviving non-XAU finalist from Steps 3A/3B/3C:
  1. US Index D1 RSI(2) Mean-Reversion (USTEC, US500, US30 — standalone & 3-Index Basket)
  2. Crypto CTA Trend (BTCUSD H4Donch40, BTCUSD D1Donch20, Crypto BTC+ETH H4Donch40 Basket)
  3. USTEC CTA_D1Donch20 & USTEC CoreATR_Swing & USDJPY TitanATR_Fast (diversifier controls)

Tests for each:
  - Base 1.0x, Stress 1.5x, Stress 2.0x
  - Automated Mechanical Lookahead Audit (TRUNCATION <= 2024-06-30 & CORRUPTION > 2024-07-15)
  - 2D Parameter Plateau (4x4 = 16 neighboring cells)
  - Bootstrap 95% CI, Drop Top 5% PF, Small-Account SL90 ($1k/$10k)
  - Generates phase8/charts/p8_multiasset_winners.png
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
from p8lib import (
    P8_RES, P8_CHARTS, YEARS, YEAR_BOUNDS, DAY, FULL_LO, FULL_HI,
    load_year_ticks_contig, curve_metrics, fmt_curve_row,
    run_lookahead_audit, simulate_multi_portfolio,
)
from p8_multiasset_native_scan import run_market_sim
from p8_multiasset_cta_reaper import ev_cta_donchian, ev_mr_d1_rsi2
from p8_multiasset_scan import run_core_atr, run_titan_atr, CORE_PRESETS


def boot_ci(R, n=2000, seed=42):
    if len(R) < 5:
        return 0.0, 0.0
    rng = np.random.default_rng(seed)
    idx = rng.integers(0, len(R), size=(n, len(R)))
    m = R[idx].mean(axis=1)
    return float(np.percentile(m, 2.5)), float(np.percentile(m, 97.5))


def d5_stats(trades):
    if len(trades) < 10:
        return 0.0, 0.0
    R = np.sort(np.array([t["R"] for t in trades], dtype=np.float64))
    k = max(1, int(0.05 * len(R)))
    sub = R[:-k]
    gp = float(sub[sub > 0].sum()); gl = float(-sub[sub <= 0].sum())
    return float(sub.sum()), (gp / gl if gl > 1e-12 else 99.0)


def run_la_market(sym, ev_fn, sim_kw, tk_cache):
    """Mechanical truncation + corruption lookahead test for market-event strategies."""
    cutoff_ms = int(dt.datetime(2024, 6, 30, tzinfo=dt.timezone.utc).timestamp() * 1000)
    corrupt_ms = cutoff_ms + 15 * DAY

    def _sim(mode, cms):
        tc = {}
        for yr in (2022, 2023, 2024):
            ts, b, a = tk_cache[(sym, yr)]
            if mode == "truncate":
                m = ts <= cms
                tc[(sym, yr)] = (ts[m], b[m], a[m])
            elif mode == "corrupt":
                b2 = b.copy(); a2 = a.copy()
                m = ts > corrupt_ms
                b2[m] = np.float32(99999.0); a2[m] = np.float32(99999.5)
                tc[(sym, yr)] = (ts, b2, a2)
            else:
                tc[(sym, yr)] = (ts, b, a)
        ev = ev_fn()
        return run_market_sim(sym, ev, tc, cost_mult=1.0, **sim_kw)

    return run_lookahead_audit(_sim, cutoff_date="2024-06-30", check_before="2024-06-01")


def main():
    t0 = time.time()
    lines = []
    def log(s=""):
        lines.append(s)
        print(s, flush=True)

    log("=" * 140)
    log("PHASE 8 PILLAR 3D: RIGOROUS SCIENTIFIC VALIDATION OF NON-XAU MULTI-ASSET FINALISTS")
    log("=" * 140)

    syms_needed = ["USTEC", "US500", "US30", "BTCUSD", "ETHUSD", "USDJPY"]
    tk_all = {}
    for s in syms_needed:
        for yr in YEARS:
            tk_all[(s, yr)] = load_year_ticks_contig(s, yr)

    validated = {}

    # ------------------------------------------------------------------
    # 1. US Equity Index MR_D1_RSI2_NoBE (USTEC, US500, US30)
    # ------------------------------------------------------------------
    idx_mr_1x = {}; idx_mr_15 = {}; idx_mr_2x = {}
    for sym in ("USTEC", "US500", "US30"):
        ev = ev_mr_d1_rsi2(sym, long_only=True, sl_atr=2.0)
        skw = dict(tp_r=1.5, be_r=0.0, comp=f"{sym}_MR_RSI2")
        tr1  = run_market_sim(sym, ev, tk_all, 1.0, **skw)
        tr15 = run_market_sim(sym, ev, tk_all, 1.5, **skw)
        tr2  = run_market_sim(sym, ev, tk_all, 2.0, **skw)
        idx_mr_1x[sym] = tr1; idx_mr_15[sym] = tr15; idx_mr_2x[sym] = tr2

        la = run_la_market(sym, lambda _s=sym: ev_mr_d1_rsi2(_s, long_only=True, sl_atr=2.0), skw, tk_all)
        # 2D Plateau: sl_atr [1.5, 2.0, 2.5, 3.0] x tp_r [1.0, 1.25, 1.5, 2.0]
        pos_c = 0; mn = 1e9; mx = -1e9
        for sla in (1.5, 2.0, 2.5, 3.0):
            ev_p = ev_mr_d1_rsi2(sym, long_only=True, sl_atr=sla)
            for tpr in (1.0, 1.25, 1.5, 2.0):
                nr = sum(t["R"] for t in run_market_sim(sym, ev_p, tk_all, 1.0, tp_r=tpr, be_r=0.0))
                if nr > 0: pos_c += 1
                mn = min(mn, nr); mx = max(mx, nr)

        R = np.array([t["R"] for t in tr1])
        lo, hi = boot_ci(R); d5n, d5p = d5_stats(tr1)
        m1 = curve_metrics(tr1, sym)
        nm = f"{sym}_MR_D1_RSI2"
        log(f"\n--- {nm} ---")
        log("  " + fmt_curve_row(nm + "_S1.0x", tr1, sym))
        log("  " + fmt_curve_row(nm + "_S1.5x", tr15, sym))
        log("  " + fmt_curve_row(nm + "_S2.0x", tr2, sym))
        log(f"  Lookahead: TRUNC={'PASS' if la['trunc_pass'] else 'FAIL'} CORR={'PASS' if la['corrupt_pass'] else 'FAIL'} (n={la['n_checked']})")
        log(f"  CI95=[{lo:+.3f},{hi:+.3f}] | Drop5%: {d5n:+.1f}R(PF {d5p:.2f}) | Plateau: {pos_c}/16 ({100*pos_c/16:.0f}%) [{mn:+.1f}..{mx:+.1f}R] | SL90={m1['sl_p90']:.1f} (MinAcct1%=${m1['min_acct_1pct']:.0f})")
        validated[nm] = dict(sym=sym, tr1=tr1, tr15=tr15, tr2=tr2, la=la, plat=pos_c, ci=(lo, hi))

    # 3-Index MR_D1_RSI2 Combined Basket
    b_mr1  = simulate_multi_portfolio(idx_mr_1x, cap=3.0)["trades"]
    b_mr15 = simulate_multi_portfolio(idx_mr_15, cap=3.0)["trades"]
    b_mr2  = simulate_multi_portfolio(idx_mr_2x, cap=3.0)["trades"]
    R = np.array([t["R"] for t in b_mr1]); lo, hi = boot_ci(R); d5n, d5p = d5_stats(b_mr1)
    log(f"\n--- US_Idx3_MR_D1_RSI2_Basket (USTEC+US500+US30, cap=3R) ---")
    log("  " + fmt_curve_row("US_Idx3_MR_S1.0x", b_mr1, "USTEC"))
    log("  " + fmt_curve_row("US_Idx3_MR_S1.5x", b_mr15, "USTEC"))
    log("  " + fmt_curve_row("US_Idx3_MR_S2.0x", b_mr2, "USTEC"))
    log(f"  CI95=[{lo:+.3f},{hi:+.3f}] | Drop5%: {d5n:+.1f}R(PF {d5p:.2f})")
    validated["US_Idx3_MR_Basket"] = dict(sym="USTEC", tr1=b_mr1, tr15=b_mr15, tr2=b_mr2, ci=(lo, hi))

    # ------------------------------------------------------------------
    # 2. BTCUSD CTA_H4Donch40 & BTCUSD CTA_D1Donch20 & Crypto Basket
    # ------------------------------------------------------------------
    cta_specs = [
        ("BTCUSD_CTA_H4Donch40", "BTCUSD", "H4", 40, 2.5, 24, 2.5),
        ("ETHUSD_CTA_H4Donch40", "ETHUSD", "H4", 40, 2.5, 24, 2.5),
        ("BTCUSD_CTA_D1Donch20", "BTCUSD", "D1", 20, 2.0, 48, 2.5),
        ("USTEC_CTA_D1Donch20",  "USTEC",  "D1", 20, 2.0, 48, 2.5),
    ]
    cry_1x = {}; cry_15 = {}; cry_2x = {}
    for nm, sym, tf, lb, sla, cdh, trm in cta_specs:
        ev = ev_cta_donchian(sym, tf, lb, sla, cdh, False)
        skw = dict(tp_r=0.0, be_r=1.0, be_lock_r=0.05, trail_start_r=1.0, use_atr_trail=1, trail_atr_mult=trm, comp=nm)
        tr1  = run_market_sim(sym, ev, tk_all, 1.0, **skw)
        tr15 = run_market_sim(sym, ev, tk_all, 1.5, **skw)
        tr2  = run_market_sim(sym, ev, tk_all, 2.0, **skw)
        if "H4Donch40" in nm:
            cry_1x[sym] = tr1; cry_15[sym] = tr15; cry_2x[sym] = tr2

        la = run_la_market(sym, lambda _s=sym, _tf=tf, _lb=lb, _sl=sla, _cd=cdh: ev_cta_donchian(_s, _tf, _lb, _sl, _cd, False), skw, tk_all)
        # 2D Plateau: lb x trail_atr_mult
        lb_g = [30, 40, 50, 60] if tf == "H4" else [15, 20, 25, 30]
        tr_g = [2.0, 2.5, 3.0, 3.5]
        pos_c = 0; mn = 1e9; mx = -1e9
        for lbi in lb_g:
            ev_p = ev_cta_donchian(sym, tf, lbi, sla, cdh, False)
            for trmi in tr_g:
                nr = sum(t["R"] for t in run_market_sim(sym, ev_p, tk_all, 1.0, tp_r=0.0, be_r=1.0, be_lock_r=0.05,
                                                        trail_start_r=1.0, use_atr_trail=1, trail_atr_mult=trmi))
                if nr > 0: pos_c += 1
                mn = min(mn, nr); mx = max(mx, nr)

        R = np.array([t["R"] for t in tr1]); lo, hi = boot_ci(R); d5n, d5p = d5_stats(tr1)
        m1 = curve_metrics(tr1, sym)
        log(f"\n--- {nm} ---")
        log("  " + fmt_curve_row(nm + "_S1.0x", tr1, sym))
        log("  " + fmt_curve_row(nm + "_S1.5x", tr15, sym))
        log("  " + fmt_curve_row(nm + "_S2.0x", tr2, sym))
        log(f"  Lookahead: TRUNC={'PASS' if la['trunc_pass'] else 'FAIL'} CORR={'PASS' if la['corrupt_pass'] else 'FAIL'} (n={la['n_checked']})")
        log(f"  CI95=[{lo:+.3f},{hi:+.3f}] | Drop5%: {d5n:+.1f}R(PF {d5p:.2f}) | Plateau: {pos_c}/16 ({100*pos_c/16:.0f}%) [{mn:+.1f}..{mx:+.1f}R] | SL90={m1['sl_p90']:.1f} (MinAcct1%=${m1['min_acct_1pct']:.0f})")
        validated[nm] = dict(sym=sym, tr1=tr1, tr15=tr15, tr2=tr2, la=la, plat=pos_c, ci=(lo, hi))

    # Crypto CTA Basket (BTC + ETH)
    b_cr1  = simulate_multi_portfolio(cry_1x, cap=2.0)["trades"]
    b_cr15 = simulate_multi_portfolio(cry_15, cap=2.0)["trades"]
    b_cr2  = simulate_multi_portfolio(cry_2x, cap=2.0)["trades"]
    R = np.array([t["R"] for t in b_cr1]); lo, hi = boot_ci(R); d5n, d5p = d5_stats(b_cr1)
    log(f"\n--- Crypto_CTA_H4Donch40_Basket (BTC+ETH, cap=2R) ---")
    log("  " + fmt_curve_row("Crypto_CTA_S1.0x", b_cr1, "BTCUSD"))
    log("  " + fmt_curve_row("Crypto_CTA_S1.5x", b_cr15, "BTCUSD"))
    log("  " + fmt_curve_row("Crypto_CTA_S2.0x", b_cr2, "BTCUSD"))
    log(f"  CI95=[{lo:+.3f},{hi:+.3f}] | Drop5%: {d5n:+.1f}R(PF {d5p:.2f})")
    validated["Crypto_CTA_Basket"] = dict(sym="BTCUSD", tr1=b_cr1, tr15=b_cr15, tr2=b_cr2, ci=(lo, hi))

    # ------------------------------------------------------------------
    # 3. Diversifier Controls: USTEC CoreATR_Swing & USDJPY TitanATR_Fast
    # ------------------------------------------------------------------
    tr_us1 = run_core_atr("USTEC", CORE_PRESETS["CoreATR_Swing"], 1.0, tk_all)
    tr_us15 = run_core_atr("USTEC", CORE_PRESETS["CoreATR_Swing"], 1.5, tk_all)
    tr_us2 = run_core_atr("USTEC", CORE_PRESETS["CoreATR_Swing"], 2.0, tk_all)
    R = np.array([t["R"] for t in tr_us1]); lo, hi = boot_ci(R)
    log(f"\n--- USTEC_CoreATR_Swing (Control) ---")
    log("  " + fmt_curve_row("USTEC_CoreATR_S1.0x", tr_us1, "USTEC"))
    log("  " + fmt_curve_row("USTEC_CoreATR_S2.0x", tr_us2, "USTEC"))
    log(f"  CI95=[{lo:+.3f},{hi:+.3f}]")
    validated["USTEC_CoreATR_Swing"] = dict(sym="USTEC", tr1=tr_us1, tr15=tr_us15, tr2=tr_us2, ci=(lo, hi))

    tr_jp1 = run_titan_atr("USDJPY", 0.45, 0.35, 0.045, 0.12, 0.03, 1.0, tk_all)
    tr_jp15 = run_titan_atr("USDJPY", 0.45, 0.35, 0.045, 0.12, 0.03, 1.5, tk_all)
    tr_jp2 = run_titan_atr("USDJPY", 0.45, 0.35, 0.045, 0.12, 0.03, 2.0, tk_all)
    R = np.array([t["R"] for t in tr_jp1]); lo, hi = boot_ci(R)
    log(f"\n--- USDJPY_TitanATR_Fast (Control) ---")
    log("  " + fmt_curve_row("USDJPY_TitanATR_S1.0x", tr_jp1, "USDJPY"))
    log("  " + fmt_curve_row("USDJPY_TitanATR_S2.0x", tr_jp2, "USDJPY"))
    log(f"  CI95=[{lo:+.3f},{hi:+.3f}]")
    validated["USDJPY_TitanATR_Fast"] = dict(sym="USDJPY", tr1=tr_jp1, tr15=tr_jp15, tr2=tr_jp2, ci=(lo, hi))

    out_txt = os.path.join(P8_RES, "p8_multiasset_validate.txt")
    with open(out_txt, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    with open(os.path.join(P8_RES, "p8_multiasset_validate.pkl"), "wb") as f:
        pickle.dump(validated, f)

    # ==================================================================
    # HIGH-RES WINNERS PNG
    # ==================================================================
    fig, axes = plt.subplots(2, 2, figsize=(16, 10), dpi=140)
    n_days = int((FULL_HI - FULL_LO) // DAY)
    dates = [dt.datetime.fromtimestamp((FULL_LO + i * DAY) / 1000, dt.timezone.utc) for i in range(n_days)]

    # Panel 1: US Index MR_D1_RSI2 (USTEC, US500, US30 + Basket)
    ax = axes[0, 0]
    for nm, col, lw in [("USTEC_MR_D1_RSI2", "#2563EB", 1.5), ("US500_MR_D1_RSI2", "#10B981", 1.5),
                        ("US30_MR_D1_RSI2", "#F59E0B", 1.4), ("US_Idx3_MR_Basket", "#7C3AED", 2.2)]:
        m = curve_metrics(validated[nm]["tr1"], validated[nm]["sym"])
        m2 = curve_metrics(validated[nm]["tr2"], validated[nm]["sym"])
        ax.plot(dates, m["eq_d"], color=col, lw=lw, label=f"{nm} (1x PF={m['pf']:.2f}, 2x PF={m2['pf']:.2f}, Net={m['net_r']:+.1f}R)")
    ax.set_title("US Equity Indices — D1 RSI(2) Mean-Reversion (No BE, 95-98% Stress 2x Retention)", fontsize=9.5, fontweight="bold")
    ax.set_ylabel("Cum R"); ax.grid(alpha=0.25); ax.legend(loc="upper left", fontsize=7.5)

    # Panel 2: Crypto CTA Trend (BTC H4Donch40, BTC D1Donch20, ETH H4Donch40, Basket)
    ax = axes[0, 1]
    for nm, col, lw in [("BTCUSD_CTA_H4Donch40", "#F59E0B", 1.8), ("ETHUSD_CTA_H4Donch40", "#3B82F6", 1.4),
                        ("BTCUSD_CTA_D1Donch20", "#10B981", 1.5), ("Crypto_CTA_Basket", "#EF4444", 2.2)]:
        m = curve_metrics(validated[nm]["tr1"], validated[nm]["sym"])
        m2 = curve_metrics(validated[nm]["tr2"], validated[nm]["sym"])
        ax.plot(dates, m["eq_d"], color=col, lw=lw, label=f"{nm} (1x PF={m['pf']:.2f}, 2x PF={m2['pf']:.2f}, Net={m['net_r']:+.1f}R)")
    ax.set_title("Crypto 24/7 — H4/D1 Donchian CTA Trend + Chandelier Trail (Full Swap)", fontsize=9.5, fontweight="bold")
    ax.set_ylabel("Cum R"); ax.grid(alpha=0.25); ax.legend(loc="upper left", fontsize=7.5)

    # Panel 3: Diversifier Controls (USTEC CoreATR_Swing, USTEC D1Donch20, USDJPY TitanATR_Fast)
    ax = axes[1, 0]
    for nm, col, lw in [("USTEC_CoreATR_Swing", "#2563EB", 1.6), ("USTEC_CTA_D1Donch20", "#10B981", 1.6),
                        ("USDJPY_TitanATR_Fast", "#EC4899", 1.6)]:
        m = curve_metrics(validated[nm]["tr1"], validated[nm]["sym"])
        m2 = curve_metrics(validated[nm]["tr2"], validated[nm]["sym"])
        ax.plot(dates, m["eq_d"], color=col, lw=lw, label=f"{nm} (1x PF={m['pf']:.2f}, 2x PF={m2['pf']:.2f}, Net={m['net_r']:+.1f}R)")
    ax.set_title("Cross-Asset Breakout/Trend Diversifiers (USTEC & USDJPY)", fontsize=9.5, fontweight="bold")
    ax.set_ylabel("Cum R"); ax.grid(alpha=0.25); ax.legend(loc="upper left", fontsize=7.5)

    # Panel 4: Base 1.0x vs Stress 2.0x PF Bar Comparison
    ax = axes[1, 1]
    bar_nms = ["USTEC_MR_D1_RSI2", "US500_MR_D1_RSI2", "US30_MR_D1_RSI2", "USTEC_CTA_D1Donch20",
               "BTCUSD_CTA_D1Donch20", "BTCUSD_CTA_H4Donch40", "USDJPY_TitanATR_Fast", "USTEC_CoreATR_Swing"]
    pf1 = [curve_metrics(validated[n]["tr1"], validated[n]["sym"])["pf"] for n in bar_nms]
    pf2 = [curve_metrics(validated[n]["tr2"], validated[n]["sym"])["pf"] for n in bar_nms]
    x = np.arange(len(bar_nms)); w = 0.36
    ax.bar(x - w / 2, pf1, w, color="#3B82F6", label="Base 1.0x PF")
    ax.bar(x + w / 2, pf2, w, color="#10B981", label="Stress 2.0x PF")
    ax.axhline(1.25, color="#EF4444", ls="--", lw=1, label="PF 1.25 Threshold")
    ax.set_xticks(x); ax.set_xticklabels([n.replace("_", "\n") for n in bar_nms], fontsize=7)
    ax.set_title("Non-XAU Finalists — Profit Factor Retention (Base 1.0x vs Stress 2.0x)", fontsize=9.5, fontweight="bold")
    ax.set_ylabel("Profit Factor"); ax.grid(axis="y", alpha=0.25); ax.legend(fontsize=8)

    plt.tight_layout()
    out_png = os.path.join(P8_CHARTS, "p8_multiasset_winners.png")
    fig.savefig(out_png, bbox_inches="tight")
    plt.close(fig)
    print(f"Done in {time.time()-t0:.1f}s -> {out_txt}\nChart -> {out_png}", flush=True)


if __name__ == "__main__":
    main()
