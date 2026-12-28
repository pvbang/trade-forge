"""Phase 5 charts: selected portfolio equity/DD/monthly heatmap/correlation/components + UBS ATR stress."""
import os, sys, pickle, datetime as dt
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.colors import TwoSlopeNorm
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "phase4", "scripts"))
import p5lib as P

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CH = os.path.join(ROOT, "charts"); os.makedirs(CH, exist_ok=True)
DATA5 = os.path.join(os.path.dirname(ROOT), "data", "phase5")
RES = os.path.join(ROOT, "results")
SEL = ["XAU_IB_frac75_tp2", "USTEC_IB_tuned", "BTC_ShockCont", "XAU_FlowFixed", "XAU_NR4_d1"]
SEL = ["XAU_IB_frac75_tp2", "USTEC_IB_tuned", "BTC_ShockCont", "XAU_FlowFixed", "XAU_NR4_D1", "XAU_UBS_ATR_robust"]
SHORT = {"XAU_IB_frac75_tp2": "XAU IB", "USTEC_IB_tuned": "USTEC IB", "BTC_ShockCont": "BTC Shock",
         "XAU_FlowFixed": "XAU Flow", "XAU_NR4_D1": "XAU NR4", "XAU_UBS_ATR_robust": "XAU UBS-ATR"}


def cum(trades, lo, hi):
    nd = int((hi - lo) // P.DAY) + 1
    s = np.zeros(nd)
    for t in trades:
        d = (t["exit_ts"] - lo) // P.DAY
        if 0 <= d < nd: s[d] += t["R"]
    return np.cumsum(s), s


def dd(c):
    peak = np.maximum.accumulate(np.concatenate(([0.0], c)))[1:]
    return c - peak


def main():
    D = pickle.load(open(os.path.join(DATA5, "final_portfolio.pkl"), "rb"))
    lo, hi = D["lo"], D["hi"]
    base, stress = D["base"], D["stress"]
    nd = int((hi - lo) // P.DAY) + 1
    days = [dt.datetime.fromtimestamp((lo + i * P.DAY) / 1000, dt.timezone.utc) for i in range(nd)]
    c0, _ = cum(base["executed"], lo, hi)
    c15, _ = cum(stress[1.5]["executed"], lo, hi)
    c20, _ = cum(stress[2.0]["executed"], lo, hi)

    plt.figure(figsize=(12, 5.5))
    plt.plot(days, c0, color="#1f77b4", lw=1.8, label="Base cost")
    plt.plot(days, c15, color="#ff7f0e", lw=1.5, label="Stress 1.5x cost")
    plt.plot(days, c20, color="#d62728", lw=1.5, label="Stress 2.0x cost")
    plt.axhline(0, color="#888", lw=.7)
    plt.title("Phase-5 synchronous portfolio (Core5 + robust ATR-UBS): cumulative R")
    plt.ylabel("Cumulative R"); plt.grid(alpha=.25); plt.legend(); plt.tight_layout()
    plt.savefig(os.path.join(CH, "portfolio_equity.png"), dpi=150); plt.close()

    plt.figure(figsize=(12, 4.5))
    plt.plot(days, dd(c0), color="#1f77b4", lw=1.5, label="Base")
    plt.plot(days, dd(c15), color="#ff7f0e", lw=1.2, label="Stress 1.5x")
    plt.plot(days, dd(c20), color="#d62728", lw=1.2, label="Stress 2x")
    plt.title("Portfolio drawdown (closed-trade R)")
    plt.ylabel("Drawdown R"); plt.grid(alpha=.25); plt.legend(); plt.tight_layout()
    plt.savefig(os.path.join(CH, "drawdown.png"), dpi=150); plt.close()

    # monthly heatmap
    months = {}
    for t in base["executed"]:
        k = dt.datetime.fromtimestamp(t["exit_ts"] / 1000, dt.timezone.utc).strftime("%Y-%m")
        months[k] = months.get(k, 0.0) + t["R"]
    years = list(range(2021, 2027))
    mat = np.full((6, 12), np.nan)
    for k, v in months.items():
        y, m = k.split("-"); mat[int(y) - 2021, int(m) - 1] = v
    plt.figure(figsize=(12, 4.2))
    lim = np.nanmax(np.abs(mat))
    im = plt.imshow(mat, aspect="auto", cmap="RdBu_r", norm=TwoSlopeNorm(vmin=-lim, vcenter=0, vmax=lim))
    plt.colorbar(im, label="R (base cost)")
    plt.xticks(range(12), ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"])
    plt.yticks(range(6), years)
    for i in range(6):
        for j in range(12):
            if np.isfinite(mat[i, j]):
                plt.text(j, i, f"{mat[i,j]:.0f}", ha="center", va="center", fontsize=8,
                         color="black" if abs(mat[i, j]) < lim * 0.6 else "white")
    plt.title("Monthly R heatmap (selected portfolio, base cost)")
    plt.tight_layout(); plt.savefig(os.path.join(CH, "monthly_heatmap_R.png"), dpi=150); plt.close()

    # correlation matrix daily zero-filled
    daily = {n: P._daily_series(D["comp"][n]["trades"], lo, hi) for n in SEL}
    arr = np.vstack([daily[n] for n in SEL])
    corr = np.corrcoef(arr)
    plt.figure(figsize=(7, 6))
    im = plt.imshow(corr, cmap="RdBu_r", vmin=-1, vmax=1)
    plt.colorbar(im, label="daily R correlation")
    names = [SHORT[n] for n in SEL]
    plt.xticks(range(len(names)), names, rotation=35, ha="right")
    plt.yticks(range(len(names)), names)
    for i in range(len(names)):
        for j in range(len(names)):
            plt.text(j, i, f"{corr[i,j]:.2f}", ha="center", va="center", fontsize=8,
                     color="white" if abs(corr[i, j]) > 0.55 else "black")
    plt.title("Component daily R correlation (zero-filled, 2021-2026)")
    plt.tight_layout(); plt.savefig(os.path.join(CH, "correlation_matrix.png"), dpi=150); plt.close()

    # component contribution base/stress
    comps = SEL
    vals = {}
    for lab, pf in [("Base", base), ("Stress1.5x", stress[1.5]), ("Stress2x", stress[2.0])]:
        vals[lab] = [sum(t["R"] for t in pf["executed"] if t["strategy"] == n) for n in comps]
    x = np.arange(len(comps)); w = 0.27
    plt.figure(figsize=(11, 5))
    for k, (lab, col) in enumerate(zip(["Base", "Stress1.5x", "Stress2x"], ["#1f77b4", "#ff7f0e", "#d62728"])):
        plt.bar(x + (k - 1) * w, vals[lab], width=w, label=lab, color=col)
    plt.xticks(x, [SHORT[n] for n in comps]); plt.ylabel("Weighted R contribution (6y)")
    plt.title("Component contribution to selected portfolio: base vs cost stress")
    plt.axhline(0, color="#555", lw=.7); plt.grid(axis="y", alpha=.25); plt.legend(); plt.tight_layout()
    plt.savefig(os.path.join(CH, "component_contribution.png"), dpi=150); plt.close()

    # UBS robust standalone base/stress equity
    trr = D["comp"]["XAU_UBS_ATR_robust"]["trades"]
    st = D["comp"]["XAU_UBS_ATR_robust"]["stress"]
    curves = [cum(trr, lo, hi)[0], cum(st[1.5], lo, hi)[0], cum(st[2.0], lo, hi)[0]]
    plt.figure(figsize=(12, 5))
    for c, lab, col in zip(curves, ["Base", "Stress 1.5x", "Stress 2x"], ["#2a9d8f", "#e9c46a", "#e76f51"]):
        plt.plot(days, c, label=lab, lw=1.6, color=col)
    plt.axhline(0, color="#888", lw=.7); plt.grid(alpha=.25); plt.legend()
    plt.title("XAU ATR-UBS robust (sl .25/tp .20/trail .06/gap .50, vol gate): cumulative R")
    plt.ylabel("Cumulative R"); plt.tight_layout()
    plt.savefig(os.path.join(CH, "ubs_atr_stress.png"), dpi=150); plt.close()


    # yearly stacked breakdown by component
    years = list(range(2021, 2027))
    comp_year = {n: [0.0] * 6 for n in SEL}
    for t in base["executed"]:
        y = dt.datetime.fromtimestamp(t["exit_ts"] / 1000, dt.timezone.utc).year
        if 2021 <= y <= 2026:
            comp_year[t["strategy"]][y - 2021] += t["R"]
    plt.figure(figsize=(11, 5))
    bottom_pos = np.zeros(6); bottom_neg = np.zeros(6)
    colors = ["#4c72b0", "#55a868", "#c44e52", "#8172b2", "#ccb974", "#64b5cd"]
    for ci, n in enumerate(SEL):
        vals = np.array(comp_year[n])
        b = np.where(vals >= 0, bottom_pos, bottom_neg)
        plt.bar(years, vals, bottom=b, label=SHORT[n], color=colors[ci])
        bottom_pos += np.where(vals >= 0, vals, 0)
        bottom_neg += np.where(vals < 0, vals, 0)
    plt.axhline(0, color="#444", lw=.8)
    plt.title("Yearly weighted R breakdown by component (selected portfolio, base cost)")
    plt.ylabel("Net R"); plt.grid(axis="y", alpha=.25); plt.legend(fontsize=8, ncol=3)
    plt.tight_layout(); plt.savefig(os.path.join(CH, "yearly_breakdown.png"), dpi=150); plt.close()

    # worst drawdown anatomy: locate peak->trough on sorted-by-exit equity
    ex = sorted(base["executed"], key=lambda t: t["exit_ts"])
    R = np.array([t["R"] for t in ex]); eqcum = np.cumsum(R)
    peak_val = 0.0; peak_i = -1; best = 0.0; pk = -1; tr = -1
    run_peak = 0.0; run_i = -1
    for i, v in enumerate(eqcum):
        if v > run_peak:
            run_peak = v; run_i = i
        ddv = run_peak - v
        if ddv > best:
            best = ddv; pk = run_i; tr = i
    t_pk = ex[pk]["exit_ts"]; t_tr = ex[tr]["exit_ts"]
    dd_trades = [t for t in ex[pk + 1:tr + 1]]
    by_c = {n: sum(t["R"] for t in dd_trades if t["strategy"] == n) for n in SEL}
    fig, ax = plt.subplots(1, 2, figsize=(13, 4.8), gridspec_kw={"width_ratios": [2.2, 1]})
    i0 = max(0, pk - 120); i1 = min(len(ex), tr + 120)
    xs = [dt.datetime.fromtimestamp(ex[i]["exit_ts"] / 1000, dt.timezone.utc) for i in range(i0, i1)]
    ys = eqcum[i0:i1]
    ax[0].plot(xs, ys, color="#1f77b4", lw=1.5)
    ax[0].scatter([dt.datetime.fromtimestamp(t_pk / 1000, dt.timezone.utc), dt.datetime.fromtimestamp(t_tr / 1000, dt.timezone.utc)],
                  [eqcum[pk], eqcum[tr]], color=["#2ca02c", "#d62728"], zorder=5)
    ax[0].annotate(f"peak {eqcum[pk]:.1f}R", (dt.datetime.fromtimestamp(t_pk / 1000, dt.timezone.utc), eqcum[pk]), textcoords="offset points", xytext=(0, 8), ha="center", fontsize=8)
    ax[0].annotate(f"trough {eqcum[tr]:.1f}R (-{best:.1f}R)", (dt.datetime.fromtimestamp(t_tr / 1000, dt.timezone.utc), eqcum[tr]), textcoords="offset points", xytext=(0, -14), ha="center", fontsize=8)
    ax[0].set_title(f"Worst DD window ({dt.datetime.fromtimestamp(t_pk/1000, dt.timezone.utc).date()} → {dt.datetime.fromtimestamp(t_tr/1000, dt.timezone.utc).date()}): cumulative R")
    ax[0].grid(alpha=.25)
    names = [SHORT[n] for n in SEL]; vals = [by_c[n] for n in SEL]
    ax[1].barh(names, vals, color=["#2ca02c" if v >= 0 else "#d62728" for v in vals])
    ax[1].axvline(0, color="#444", lw=.7); ax[1].set_title("Component R inside worst DD"); ax[1].grid(axis="x", alpha=.25)
    plt.tight_layout(); plt.savefig(os.path.join(CH, "worst_dd_anatomy.png"), dpi=150); plt.close()
    with open(os.path.join(RES, "worst_dd_anatomy.txt"), "w", encoding="utf-8") as f:
        f.write(f"worst_dd={best:.2f}R peak_ts={t_pk} trough_ts={t_tr}\n")
        f.write("component_R_inside=" + str({SHORT[n]: round(by_c[n], 2) for n in SEL}) + "\n")
        f.write("trades_inside=" + str(len(dd_trades)) + "\n")
    print("worst DD", best, dt.datetime.fromtimestamp(t_pk/1000, dt.timezone.utc), dt.datetime.fromtimestamp(t_tr/1000, dt.timezone.utc), {SHORT[n]: round(by_c[n],1) for n in SEL})

    # save monthly csv
    with open(os.path.join(RES, "portfolio_monthly_R.csv"), "w", encoding="utf-8") as f:
        f.write("month,R\n")
        for k in sorted(months): f.write(f"{k},{months[k]:.4f}\n")
    print("charts written to", CH)


if __name__ == "__main__":
    main()
