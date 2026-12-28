"""High-resolution PNG charts for strategy validation."""
import datetime as dt
import os
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import matplotlib.dates as mdates

from simlib import ROOT, metrics
from valid import split_bounds, halfyear_key

CH = os.path.join(ROOT, "charts")
os.makedirs(CH, exist_ok=True)
plt.rcParams.update({"font.size": 9, "figure.dpi": 150, "axes.grid": True, "grid.alpha": 0.25})


def _dt(ms):
    return dt.datetime.fromtimestamp(ms / 1000, dt.timezone.utc)


def plot_equity(trades, name, risk_pct=1.0):
    """Equity curve (compounding at risk_pct per trade) colored by IS/Val/OOS + underwater DD."""
    if not trades:
        return None
    b = split_bounds()
    ts = [_dt(t["exit_ts"]) for t in trades]
    R = np.array([t["R"] for t in trades])
    eq = 1.0
    eqs = []
    for r in R:
        eq *= (1.0 + risk_pct / 100.0 * r)
        eqs.append(eq)
    eqs = np.array(eqs)
    peak = np.maximum.accumulate(np.concatenate(([1.0], eqs)))[1:]
    dd = (peak - eqs) / peak * 100.0
    fig, (a1, a2) = plt.subplots(2, 1, figsize=(12, 6.5), sharex=True, gridspec_kw={"height_ratios": [2.2, 1]})
    # color segments by split
    x = mdates.date2num(ts)
    a1.plot(x, eqs, color="#64748b", lw=1.0, alpha=0.7)
    for lab, col in (("IS", "#2563eb"), ("VAL", "#d97706"), ("OOS", "#dc2626")):
        lo, hi = b[lab]
        mask = np.array([lo <= t["entry_ts"] <= hi for t in trades])
        if mask.any():
            xs = x[mask]; ys = eqs[mask]
            # connect to previous point
            i0 = np.flatnonzero(mask)[0]
            if i0 > 0:
                xs = np.concatenate(([x[i0 - 1]], xs)); ys = np.concatenate(([eqs[i0 - 1]], ys))
            a1.plot(xs, ys, color=col, lw=1.6, label=lab)
            if lab != "OOS":
                a1.axvline(_dt(hi), color="#94a3b8", ls="--", lw=0.8)
    a1.axhline(1.0, color="#94a3b8", lw=0.8)
    a1.set_yscale("log")
    a1.set_ylabel(f"Equity (x, {risk_pct:.1f}% risk/trade, log)")
    a1.set_title(f"{name} - Equity curve (IS/Val/OOS)  n={len(trades)}  PF={metrics(trades)['pf']:.2f}  WR={100*metrics(trades)['wr']:.1f}%")
    a1.legend(loc="upper left")
    a2.fill_between(x, -dd, 0, color="#ef4444", alpha=0.55)
    a2.set_ylabel("Underwater DD %")
    a2.xaxis_date()
    a2.xaxis.set_major_formatter(mdates.DateFormatter("%Y-%m"))
    p = os.path.join(CH, f"{name}_equity.png")
    fig.tight_layout(); fig.savefig(p); plt.close(fig)
    return p


def plot_monthly_heatmap(trades, name):
    if not trades:
        return None
    import calendar
    from collections import defaultdict
    m = defaultdict(float); cnt = defaultdict(int)
    for t in trades:
        d = _dt(t["entry_ts"])
        m[(d.year, d.month)] += t["R"]
        cnt[(d.year, d.month)] += 1
    years = sorted({k[0] for k in m})
    grid = np.full((len(years), 12), np.nan)
    for i, y in enumerate(years):
        for mo in range(1, 13):
            if (y, mo) in m:
                grid[i, mo - 1] = m[(y, mo)]
    fig, ax = plt.subplots(figsize=(11, 0.55 * len(years) + 2.2))
    vmax = np.nanmax(np.abs(grid)) if np.isfinite(grid).any() else 1
    im = ax.imshow(grid, cmap="RdYlGn", vmin=-vmax, vmax=vmax, aspect="auto")
    ax.set_xticks(range(12)); ax.set_xticklabels([calendar.month_abbr[i] for i in range(1, 13)])
    ax.set_yticks(range(len(years))); ax.set_yticklabels(years)
    for i in range(len(years)):
        for j in range(12):
            if np.isfinite(grid[i, j]):
                ax.text(j, i, f"{grid[i, j]:+.1f}R", ha="center", va="center", fontsize=7)
    ax.set_title(f"{name} - Monthly net R")
    ax.grid(False)
    fig.colorbar(im, ax=ax, label="R")
    p = os.path.join(CH, f"{name}_monthly.png")
    fig.tight_layout(); fig.savefig(p); plt.close(fig)
    return p


def plot_mae_mfe(trades, name):
    if not trades:
        return None
    win = [t for t in trades if t["R"] > 0]
    los = [t for t in trades if t["R"] <= 0]
    fig, ax = plt.subplots(figsize=(7, 6))
    if win:
        ax.scatter([t["mfe_r"] for t in win], [t["mae_r"] for t in win], s=10, alpha=0.45, color="#16a34a", label="win")
    if los:
        ax.scatter([t["mfe_r"] for t in los], [t["mae_r"] for t in los], s=10, alpha=0.45, color="#dc2626", label="loss")
    ax.axhline(-1.0, color="#334155", ls="--", lw=1, label="MAE = -1R (SL)")
    for k in (1, 1.5, 2, 3):
        ax.axvline(k, color="#94a3b8", ls=":", lw=0.8)
    ax.set_xlabel("MFE (R)"); ax.set_ylabel("MAE (R, negative = adverse)")
    ax.set_title(f"{name} - MAE vs MFE (exit tick data)")
    ax.legend()
    p = os.path.join(CH, f"{name}_maemfe.png")
    fig.tight_layout(); fig.savefig(p); plt.close(fig)
    return p


def plot_plateau(grid, xlabels, ylabels, name, xname, yname, metric="net_r"):
    """grid[iy, ix] values, e.g. net R or PF."""
    arr = np.asarray(grid, dtype=float)
    fig, ax = plt.subplots(figsize=(1.0 * len(xlabels) + 2.5, 0.8 * len(ylabels) + 2))
    im = ax.imshow(arr, cmap="RdYlGn", aspect="auto",
                   vmin=np.nanmin(arr), vmax=np.nanmax(arr))
    ax.set_xticks(range(len(xlabels))); ax.set_xticklabels(xlabels)
    ax.set_yticks(range(len(ylabels))); ax.set_yticklabels(ylabels)
    for i in range(arr.shape[0]):
        for j in range(arr.shape[1]):
            if np.isfinite(arr[i, j]):
                ax.text(j, i, f"{arr[i, j]:.1f}", ha="center", va="center", fontsize=7)
    ax.set_xlabel(xname); ax.set_ylabel(yname)
    ax.set_title(f"{name} - parameter plateau ({metric})")
    ax.grid(False)
    fig.colorbar(im, ax=ax, label=metric)
    p = os.path.join(CH, f"{name}_plateau.png")
    fig.tight_layout(); fig.savefig(p); plt.close(fig)
    return p


def plot_mc_hist(mc_sums, obs, name, pval):
    fig, ax = plt.subplots(figsize=(8, 4.2))
    ax.hist(mc_sums, bins=50, color="#60a5fa", alpha=0.8, label="MC random direction (1000)")
    ax.axvline(obs, color="#dc2626", lw=2, label=f"strategy = {obs:.1f}R")
    ax.set_xlabel("Total net R"); ax.set_ylabel("runs")
    ax.set_title(f"{name} - Monte Carlo direction placebo (p={pval:.4f})")
    ax.legend()
    p = os.path.join(CH, f"{name}_montecarlo.png")
    fig.tight_layout(); fig.savefig(p); plt.close(fig)
    return p


def plot_hour_day(trades, name):
    """Win rate & expectancy by UTC hour and by weekday."""
    if not trades:
        return None
    hrs = np.array([_dt(t["entry_ts"]).hour for t in trades])
    wds = np.array([_dt(t["entry_ts"]).weekday() for t in trades])
    R = np.array([t["R"] for t in trades])
    fig, axs = plt.subplots(1, 2, figsize=(12, 3.5))
    for ax, arr, lab, ticks in ((axs[0], hrs, "UTC hour", range(24)), (axs[1], wds, "weekday (0=Mon)", range(7))):
        xs, er, cnt = [], [], []
        for v in ticks:
            m = arr == v
            if m.sum() >= 3:
                xs.append(v); er.append(R[m].mean()); cnt.append(m.sum())
        ax.bar(xs, er, color=["#16a34a" if e > 0 else "#dc2626" for e in er])
        ax.set_xticks(list(ticks)); ax.set_xlabel(lab); ax.set_ylabel("mean R")
        ax.set_title(f"{name} expectancy by {lab}")
    p = os.path.join(CH, f"{name}_hour_weekday.png")
    fig.tight_layout(); fig.savefig(p); plt.close(fig)
    return p
