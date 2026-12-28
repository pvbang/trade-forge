"""Phase 2: Rolling WFO (train-window context / fixed rules, test 6m folds 2023H1..2026H2) stitched OOS,
Alpha Frontier Map + charts. Also computes final candidate comparisons."""
import os, sys, datetime as dt, itertools
import numpy as np, matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import matplotlib.dates as mdates

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "scripts")); sys.path.insert(0, os.path.join(ROOT, "phase2", "scripts"))
from simlib import simulate_events, metrics
import candidates as C
from signal_eval import build_extra, events_from_mask
P2 = os.path.join(ROOT, "data", "phase2"); CH = os.path.join(ROOT, "phase2", "charts")
os.makedirs(CH, exist_ok=True)
DAY = 86400000


def fold_bounds():
    out = []
    for k in range(8):
        y = 2023 + k // 2
        sm = 1 if k % 2 == 0 else 7
        ey, em = (y, 7) if sm == 1 else (y + 1, 1)
        lo = int(dt.datetime(y, sm, 1, tzinfo=dt.timezone.utc).timestamp() * 1000)
        hi = int(dt.datetime(ey, em, 1, tzinfo=dt.timezone.utc).timestamp() * 1000)
        out.append((lo, hi, f"{y}H{1 if sm == 1 else 2}"))
    return out


def m_of(tr):
    if not tr:
        return dict(n=0, wr=0, pf=0, exp_r=0, net_r=0, max_cl=0)
    m = metrics(tr)
    return m


def fmt(label, tr, days=None):
    if not tr:
        return f"{label:26s} n=0"
    m = metrics(tr)
    R = np.array([t["R"] for t in tr]); w = R[R > 0]; l = R[R <= 0]
    s = f"{label:26s} n={len(tr):4d} WR={100*len(w)/len(tr):5.1f}% PF={w.sum()/max(-l.sum(),1e-9):4.2f} expR={R.mean():+.3f} netR={R.sum():+6.1f} maxCL={m['max_cl']:2d}"
    if days:
        s += f" tpd={len(tr)/days:.2f}"
    return s


def stitched_curve(trades, folds):
    test = []
    for lo, hi, lab in folds:
        test.extend([t for t in trades if lo <= t["entry_ts"] < hi])
    test.sort(key=lambda t: t["exit_ts"])
    eq = 1.0; xs = []; ys = []
    for t in test:
        eq *= 1.0 + 0.01 * t["R"]
        xs.append(dt.datetime.fromtimestamp(t["exit_ts"] / 1000, dt.timezone.utc)); ys.append(eq)
    return test, xs, ys


def main():
    b = C.Bars("XAUUSD")
    z = np.load(os.path.join(P2, "features_XAU_M5.npz"), allow_pickle=True)
    X = z["X"].astype(float); names = [str(s) for s in z["names"]]
    ts = z["ts"].astype(np.int64); c = z["c"].astype(float); atr = z["atr15"].astype(float)
    ix = {n: i for i, n in enumerate(names)}
    vr = X[:, ix["vr_12"]]; tv = X[:, ix["tickvol_z"]]
    extra = build_extra(); xz = extra["XAGUSD_z15"]
    lines = []
    # --- strategies events
    te, _ = C.ny_ore_events(b, dict(C.DEFAULTS_NYORE))
    tr_ore = simulate_events(te, "XAUUSD")
    m_s2 = np.isfinite(xz) & (xz > 2.5) & np.isfinite(vr) & (vr > 1.0) & (atr > 0)
    _, ev_s2 = events_from_mask(ts, c, atr, m_s2, 1, 2.0, 0.0, 60, 60)
    tr_s2 = simulate_events(ev_s2, "XAUUSD")
    ens = sorted(tr_ore + tr_s2, key=lambda t: t["entry_ts"])
    folds = fold_bounds()
    lines.append("=== Rolling WFO test folds (rules fixed a priori; test windows 2023H1..2026H2) ===")
    for nm, tr in (("NY-ORE", tr_ore), ("NY-ORE+SilverLead(vr>1)", ens)):
        lines.append(f"\n## {nm}")
        stitched = []
        for lo, hi, lab in folds:
            sub = [t for t in tr if lo <= t["entry_ts"] < hi]
            stitched.extend(sub)
            mgr = np.mean([t["R"] for t in sub]) if sub else 0.0
            w = [t for t in sub if t["R"] > 0]; l = [t for t in sub if t["R"] <= 0]
            pf = sum(t["R"] for t in w) / max(-sum(t["R"] for t in l), 1e-9)
            lines.append(f"  fold {lab}: n={len(sub):3d} WR={100*len(w)/max(len(sub),1):5.1f}% PF={pf:4.2f} expR={mgr:+.3f} netR={sum(t['R'] for t in sub):+6.1f}")
        lines.append("  STITCHED 2023-2026: " + fmt("", stitched, days=1461))
    # extra reference candidates (tick-exact, full 2021-2026)
    m_qb = (tv < -0.8) & (atr > 0)
    _, ev_qb = events_from_mask(ts, c, atr, m_qb, 1, 2.0, 0.0, 60, 60)
    tr_qb = simulate_events(ev_qb, "XAUUSD")
    lines.append("\n=== Additional Phase 2 candidates (full 2021-2026 tick-exact) ===")
    lines.append(fmt("QuietBarLong tv<-0.8 h60", tr_qb, days=2189))
    _, ev_s2all = events_from_mask(ts, c, atr, np.isfinite(xz) & (xz > 2.5) & (atr > 0), 1, 2.0, 0.0, 60, 60)
    tr_s2all = simulate_events(ev_s2all, "XAUUSD")
    lines.append(fmt("SilverLead xz>2.5 h60", tr_s2all, days=2189))
    # NY-ORE + adverse flow exit w<-0.2 (from payoff)
    mw = X[:, ix["m_w_imb"]]
    flag = np.where(mw < -0.2, 1.0, np.where(mw > 0.2, -1.0, 0.0))
    te_f = dict(te); te_f["m5_exit_flag"] = flag
    tr_ore_f = simulate_events(te_f, "XAUUSD")
    lines.append(fmt("NY-ORE + flowexit(w .2)", tr_ore_f, days=2189))
    # --- charts: stitched equity
    fig, ax = plt.subplots(figsize=(12, 5))
    for nm, tr in (("NY-ORE", tr_ore), ("NY-ORE + SilverLead(vr12>1)", ens)):
        st, xs, ys = stitched_curve(tr, folds)
        ax.plot(xs, ys, label=f"{nm} (n={len(st)})")
    for lo, hi, lab in folds:
        ax.axvline(dt.datetime.fromtimestamp(lo / 1000, dt.timezone.utc), color="gray", lw=0.5, alpha=0.5)
    ax.set_yscale("log"); ax.set_ylabel("Equity x (1% risk/trade)"); ax.set_title("Stitched WFO OOS 2023-2026 (6-month test folds, no parameter refit on locked rules)")
    ax.legend(); ax.grid(alpha=0.3); fig.tight_layout(); fig.savefig(os.path.join(CH, "stitched_wfo_equity.png")); plt.close(fig)
    # --- monthly heatmap for NY-ORE+ensemble
    def heatmap(tr, name):
        import collections
        m = collections.defaultdict(float)
        for t in tr:
            d = dt.datetime.fromtimestamp(t["entry_ts"] / 1000, dt.timezone.utc)
            m[(d.year, d.month)] += t["R"]
        years = sorted({k[0] for k in m})
        grid = np.full((len(years), 12), np.nan)
        for i, y in enumerate(years):
            for mo in range(1, 13):
                if (y, mo) in m: grid[i, mo - 1] = m[(y, mo)]
        fig, ax = plt.subplots(figsize=(11, 0.6 * len(years) + 2))
        v = np.nanmax(np.abs(grid)) if np.isfinite(grid).any() else 1
        im = ax.imshow(grid, cmap="RdYlGn", vmin=-v, vmax=v, aspect="auto")
        ax.set_xticks(range(12)); ax.set_xticklabels(["J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"])
        ax.set_yticks(range(len(years))); ax.set_yticklabels(years)
        for i in range(len(years)):
            for j in range(12):
                if np.isfinite(grid[i, j]): ax.text(j, i, f"{grid[i, j]:+.1f}", ha="center", va="center", fontsize=7)
        ax.set_title(f"{name} - monthly net R 2021-2026"); ax.grid(False)
        fig.colorbar(im, ax=ax, label="R")
        fig.tight_layout(); fig.savefig(os.path.join(CH, name.replace(" ", "_") + "_monthly.png")); plt.close(fig)
    heatmap(ens, "NYORE_Ensemble")
    heatmap(tr_ore, "NYORE")
    # --- Alpha Frontier Map
    pts = [
        ("NY-ORE", tr_ore, 2189), ("NY-ORE+flowexit", tr_ore_f, 2189), ("Ensemble NY-ORE+Silver(vr>1)", ens, 2189),
        ("SilverLead xz>2.5", tr_s2all, 2189), ("QuietBarLong", tr_qb, 2189),
        ("NY-ORE (2023-26 WFO)", [t for t in tr_ore if t["entry_ts"] >= folds[0][0]], 1461),
    ]
    fig, ax = plt.subplots(figsize=(9, 6))
    for nm, tr, days in pts:
        if not tr: continue
        R = np.array([t["R"] for t in tr]); w = R[R > 0]; l = R[R <= 0]
        tpd = len(R) / days; pf = w.sum() / max(-l.sum(), 1e-9); wr = 100 * len(w) / len(R)
        ax.scatter(tpd, pf, s=max(30, wr * 4), alpha=0.7)
        ax.annotate(f"{nm}\nWR{wr:.0f}%", (tpd, pf), textcoords="offset points", xytext=(5, 4), fontsize=7)
    ax.axhline(1.45, color="green", ls="--", lw=1, label="PF target IS 1.45")
    ax.axhline(1.30, color="orange", ls="--", lw=1, label="PF target OOS 1.30")
    ax.axvline(0.8, color="blue", ls="--", lw=1, label="trades/day target 0.8")
    ax.set_xlim(left=0); ax.set_ylim(0.8, 1.7)
    ax.set_xlabel("Trades / day"); ax.set_ylabel("Profit Factor (net real-tick costs)")
    ax.set_title("Alpha Frontier Map - XAUUSD 2021-2026 real ticks (Exness), phase 1+2 candidates")
    ax.legend(fontsize=7); ax.grid(alpha=0.3); fig.tight_layout(); fig.savefig(os.path.join(CH, "alpha_frontier_map.png")); plt.close(fig)
    # --- info bars chart
    ib = {
        "time_M5": (130.6, -0.017), "tick500": (26.4, -0.009), "tick2000": (13.2, -0.007),
        "TIB60": (12.0, -0.003), "TIB200": (10.3, -0.013), "range0.3": (64.1, 0.140), "range0.6": (93.6, 0.089),
    }
    fig, axs = plt.subplots(1, 2, figsize=(12, 4))
    ks = list(ib.keys())
    axs[0].bar(ks, [ib[k][0] for k in ks], color="#60a5fa"); axs[0].set_title("Excess kurtosis of bar returns"); axs[0].tick_params(axis="x", rotation=35)
    axs[1].bar(ks, [ib[k][1] for k in ks], color=["#ef4444" if ib[k][1] < 0 else "#16a34a" for k in ks]); axs[1].axhline(0, color="k", lw=0.8)
    axs[1].set_title("Sign autocorrelation lag-1"); axs[1].tick_params(axis="x", rotation=35)
    fig.suptitle("Information-driven bars vs Time bars (XAUUSD 2021-2026)"); fig.tight_layout(); fig.savefig(os.path.join(CH, "info_bars_stats.png")); plt.close(fig)
    txt = "\n".join(lines)
    open(os.path.join(P2, "phase2_wfo.txt"), "w", encoding="utf-8").write(txt)
    print(txt)


if __name__ == "__main__":
    main()
