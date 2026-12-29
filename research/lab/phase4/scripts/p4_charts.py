"""Phase 4 charts: stitched portfolio equity & drawdown, monthly heatmap, correlation matrix, trend faithful,
UBS forensic yearly, Monte Carlo placebo histograms."""
import os, sys, pickle, datetime as dt
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.colors import TwoSlopeNorm
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import p4_wfo_meta as M
from p4lib import DAY, HOUR, COST, mc_random_side, load_m5
import p4_candidates as C

RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")
CH = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "charts")
os.makedirs(CH, exist_ok=True)
plt.rcParams.update({"figure.dpi": 110, "font.size": 9})


def daily_from_trades(tr, lo, hi):
    return M.daily_series(tr, lo, hi)


def dates_axis(lo, nd):
    return [dt.datetime.fromtimestamp((lo + i * DAY) / 1000, dt.timezone.utc) for i in range(nd)]


def chart_portfolio(sets, lo, hi):
    nd = int((hi - lo) // DAY) + 1
    D = {n: daily_from_trades(sets[n][1], lo, hi) for n in sets}
    sel6 = ["XAU_IB_mid_tp3", "USTEC_IB_frac75_tp2", "BTC_ShockCont", "XAU_UBS_vol08", "XAU_FlowFixed", "XAU_NR4_D1"]
    ew6 = sum(D[n] for n in sel6)
    ew5 = sum(D[n] for n in sel6 if n != "XAU_UBS_vol08")
    ew6h = sum(D[n] * (0.5 if n == "XAU_UBS_vol08" else 1.0) for n in sel6)
    trend = D.get("QN_Trend_faithful", np.zeros(nd))
    x = dates_axis(lo, nd)
    fig, (ax1, ax2) = plt.subplots(2, 1, figsize=(12, 7), sharex=True, gridspec_kw={"height_ratios": [3, 1.4]})
    for s, lab, col in [(ew6, "EW6 (6 strategies)", "#1f77b4"), (ew6h, "EW6 UBS x0.5", "#2ca02c"),
                        (ew5, "EW5 ex-UBS", "#ff7f0e"), (trend, "QN Trend Pullback (faithful replica)", "#9467bd")]:
        ax1.plot(x, np.cumsum(s), label=lab, lw=1.4, color=col)
    for dstr, lab in [("2024-07-31", "IS|VAL"), ("2025-10-07", "VAL|OOS")]:
        t = dt.datetime.fromisoformat(dstr).replace(tzinfo=dt.timezone.utc)
        ax1.axvline(t, color="gray", ls="--", lw=0.8)
        ax1.text(t, ax1.get_ylim()[1] * 0.95, lab, color="gray", fontsize=8)
    ax1.set_ylabel("Cumulative R")
    ax1.set_title("Phase 4 portfolio candidates — cumulative R (2021-2026, tick-exact, full cost)")
    ax1.grid(alpha=0.3); ax1.legend(loc="upper left", fontsize=8)
    # drawdown EW6
    cum = np.cumsum(ew6)
    peak = np.maximum.accumulate(np.concatenate(([0.0], cum)))[1:]
    dd = peak - cum
    ax2.fill_between(x, -dd, 0, color="#d62728", alpha=0.5)
    ax2.set_ylabel("EW6 DD (R)"); ax2.grid(alpha=0.3)
    fig.tight_layout()
    fig.savefig(os.path.join(CH, "stitched_equity_portfolio.png"), dpi=140)
    plt.close(fig)
    return D


def chart_heatmap(ew, lo, hi):
    nd = len(ew)
    yrs = list(range(2021, 2027))
    mat = np.full((len(yrs), 12), np.nan)
    for i, v in enumerate(ew):
        d = dt.datetime.fromtimestamp((lo + i * DAY) / 1000, dt.timezone.utc)
        if d.year in yrs:
            ri = yrs.index(d.year)
            mat[ri, d.month - 1] = (mat[ri, d.month - 1] if np.isfinite(mat[ri, d.month - 1]) else 0.0) + v
    fig, ax = plt.subplots(figsize=(11, 3.8))
    vmax = np.nanmax(np.abs(mat))
    im = ax.imshow(mat, aspect="auto", cmap="RdYlGn", norm=TwoSlopeNorm(vmin=-vmax, vcenter=0, vmax=vmax))
    ax.set_xticks(range(12)); ax.set_xticklabels(["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"])
    ax.set_yticks(range(len(yrs))); ax.set_yticklabels(yrs)
    for i in range(len(yrs)):
        for j in range(12):
            if np.isfinite(mat[i, j]):
                ax.text(j, i, f"{mat[i, j]:.0f}", ha="center", va="center", fontsize=7)
    ax.set_title("Monthly Net R — EW6 portfolio (UBS x0.5)")
    fig.colorbar(im, ax=ax, label="R")
    fig.tight_layout()
    fig.savefig(os.path.join(CH, "monthly_heatmap_R.png"), dpi=140)
    plt.close(fig)


def chart_corr(names, corr):
    fig, ax = plt.subplots(figsize=(8.5, 7))
    im = ax.imshow(corr, cmap="RdBu_r", vmin=-1, vmax=1)
    ax.set_xticks(range(len(names))); ax.set_xticklabels(names, rotation=45, ha="right", fontsize=8)
    ax.set_yticks(range(len(names))); ax.set_yticklabels(names, fontsize=8)
    for i in range(len(names)):
        for j in range(len(names)):
            ax.text(j, i, f"{corr[i, j]:.2f}", ha="center", va="center", fontsize=7)
    ax.set_title("Daily R correlation matrix (2021-2026)")
    fig.colorbar(im, ax=ax, label="rho")
    fig.tight_layout()
    fig.savefig(os.path.join(CH, "correlation_matrix.png"), dpi=140)
    plt.close(fig)


def chart_trend(sets, lo, hi):
    if "QN_Trend_faithful" not in sets: return
    D = daily_from_trades(sets["QN_Trend_faithful"][1], lo, hi)
    cum = np.cumsum(D); peak = np.maximum.accumulate(np.concatenate(([0.0], cum)))[1:]; dd = peak - cum
    x = dates_axis(lo, len(D))
    fig, (ax1, ax2) = plt.subplots(2, 1, figsize=(11, 6), sharex=True, gridspec_kw={"height_ratios": [3, 1.3]})
    ax1.plot(x, cum, color="#9467bd", lw=1.4)
    ax1.set_title("Quantum Neon Trend Pullback ATR — faithful tick-exact replica (M15 ATR trail, 96-bar exit)")
    ax1.set_ylabel("Cumulative R"); ax1.grid(alpha=0.3)
    ax2.fill_between(x, -dd, 0, color="#d62728", alpha=0.5); ax2.set_ylabel("DD (R)"); ax2.grid(alpha=0.3)
    fig.tight_layout()
    fig.savefig(os.path.join(CH, "trend_faithful_equity.png"), dpi=140)
    plt.close(fig)


def chart_ubs():
    """Yearly net R of Gold Beaver UBS replica: baseline vs vol>=0.8 gate (from beaver_upgrade/forensic results)."""
    yrs = ["2021", "2022", "2023", "2024", "2025", "2026"]
    base = [10.0, -21.9, -13.7, -0.5, 46.2, 421.3]
    gated = [11.0, -9.2, -11.8, -1.3, 39.8, 348.1]
    x = np.arange(len(yrs)); w = 0.38
    fig, ax = plt.subplots(figsize=(9, 4.2))
    ax.bar(x - w / 2, base, w, label="UBS replica (all regimes)", color="#1f77b4")
    ax.bar(x + w / 2, gated, w, label="UBS + daily-range vol>=0.8 gate", color="#2ca02c")
    ax.axhline(0, color="black", lw=0.7)
    ax.set_xticks(x); ax.set_xticklabels(yrs); ax.set_ylabel("Net R")
    ax.set_title("Forensic replica Gold Beaver UBS (Mode 38) — yearly Net R")
    ax.legend(fontsize=8); ax.grid(axis="y", alpha=0.3)
    fig.tight_layout()
    fig.savefig(os.path.join(CH, "forensic_ubs_yearly.png"), dpi=140)
    plt.close(fig)


def chart_mc(cands):
    # MC placebo hist for up to 2 candidates: XAU_IB_frac75_tp2 and XAU_NR4_D1
    fig, axes = plt.subplots(1, 2, figsize=(11, 4))
    for ax, name in zip(axes, ["XAU_IB_frac75_tp2", "XAU_NR4_D1"]):
        if name not in cands: continue
        sym, ev = cands[name]
        cc = dict(COST[sym])
        from p3_events import simulate_pair_safe
        R0, R1 = simulate_pair_safe(ev, sym, cost=cc)
        rng = np.random.default_rng(7)
        n = len(R0); obs = R0.sum()
        sims = np.where(rng.random((2000, n)) < 0.5, R1[None, :], R0[None, :]).sum(axis=1)
        p = (sims >= obs).mean()
        ax.hist(sims, bins=50, color="#aaaaaa", alpha=0.8)
        ax.axvline(obs, color="#d62728", lw=2, label=f"observed {obs:+.1f}R")
        ax.set_title(f"{name}: MC random-side (2000 runs), p={p:.4f}")
        ax.set_xlabel("Sum R"); ax.legend(fontsize=8)
    fig.tight_layout()
    fig.savefig(os.path.join(CH, "mc_placebo_hist.png"), dpi=140)
    plt.close(fig)


def main():
    sets = M.load_trades_all()
    lo = M.ms("2021-01-01"); hi = M.ms("2026-12-28")
    nd = int((hi - lo) // DAY) + 1
    D = chart_portfolio(sets, lo, hi)
    sel6 = ["XAU_IB_mid_tp3", "USTEC_IB_frac75_tp2", "BTC_ShockCont", "XAU_UBS_vol08", "XAU_FlowFixed", "XAU_NR4_D1"]
    ew6h = sum(D[n] * (0.5 if n == "XAU_UBS_vol08" else 1.0) for n in sel6)
    chart_heatmap(ew6h, lo, hi)
    names = list(sets.keys())
    arr = np.vstack([D[n] for n in names])
    corr = np.corrcoef(arr)
    chart_corr(names, corr)
    chart_trend(sets, lo, hi)
    chart_ubs()
    cands = C.get_event_candidates()
    try:
        chart_mc(cands)
    except Exception as e:
        print("MC chart skipped:", e)
    print("charts written to", CH)


if __name__ == "__main__":
    main()
