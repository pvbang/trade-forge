"""Hướng 4: Systematic feature screening — Rank IC theo năm (2021-2026), stability score,
conditional expectancy deciles. Output data/phase2/feature_ic.txt + charts/ic_stability.png
"""
import os, sys
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from scipy.stats import rankdata

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
P2 = os.path.join(ROOT, "data", "phase2")
CH = os.path.join(ROOT, "phase2", "charts")
os.makedirs(CH, exist_ok=True)


def main():
    z = np.load(os.path.join(P2, "features_XAU_M5.npz"), allow_pickle=True)
    X = z["X"].astype(np.float64); names = [str(s) for s in z["names"]]
    ts = z["ts"].astype(np.int64); fwd = z["fwd"]; atr15 = z["atr15"].astype(np.float64)
    import datetime as dt
    years = np.array([dt.datetime.fromtimestamp(t / 1000, dt.timezone.utc).year for t in ts])
    H = [("30m", 0), ("60m", 1), ("120m", 2), ("240m", 3)]
    lines = []
    for hl, hi in H:
        ok = np.isfinite(fwd[:, hi])
        lines.append(f"\n===== Horizon {hl} (rank IC per year) =====")
        lines.append("feature".ljust(22) + "meanIC  tlike  yrsSame  " + " ".join(f"{y:>7d}" for y in range(2021, 2027)))
        rows = []
        for fi, nm in enumerate(names):
            x = X[:, fi]
            ics = []
            for y in range(2021, 2027):
                m = ok & (years == y) & np.isfinite(x)
                if m.sum() < 500:
                    ics.append(np.nan); continue
                rx = rankdata(x[m]); ry = rankdata(fwd[m, hi])
                rx = rx - rx.mean(); ry = ry - ry.mean()
                den = np.sqrt((rx * rx).sum() * (ry * ry).sum())
                ics.append(float((rx * ry).sum() / den) if den > 0 else 0.0)
            ics = np.array(ics)
            mean_ic = np.nanmean(ics)
            std_ic = np.nanstd(ics) + 1e-9
            same = int(np.nansum(np.sign(ics) == np.sign(mean_ic) if mean_ic != 0 else np.zeros(6, bool)))
            tlike = mean_ic / (std_ic / np.sqrt(6))
            rows.append((abs(tlike), nm, mean_ic, tlike, same, ics))
        rows.sort(reverse=True)
        for _, nm, mic, tl, same, ics in rows[:25]:
            lines.append(f"{nm:22s}{mic:+7.4f} {tl:+6.2f} {same:5d}    " + " ".join(f"{v:+7.3f}" for v in ics))
        # conditional expectancy deciles for top stable features (pooled 2021-2026)
        lines.append("-- decile D10-D1 mean fwd USD (and /ATR15) for top stable (same>=5) --")
        cnt = 0
        for _, nm, mic, tl, same, ics in rows:
            if same < 5 or abs(mic) < 0.008: continue
            fi = names.index(nm)
            x = X[:, fi]; m = ok & np.isfinite(x) & (atr15 > 0)
            if m.sum() < 5000: continue
            qs = np.quantile(x[m], np.linspace(0, 1, 11))
            d = np.clip(np.searchsorted(qs, x[m], side="right") - 1, 0, 9)
            f = fwd[m, hi]
            top = f[d == 9].mean(); bot = f[d == 0].mean()
            lines.append(f"{nm:22s} D10={top:+7.2f} D1={bot:+7.2f} spread={top-bot:+7.2f} ({(top-bot)/np.mean(atr15[m]):+.3f} ATR15)")
            cnt += 1
            if cnt >= 15: break
        if hi == 2:
            # plot top 8 stable ic per year
            top = [r for r in rows if r[3] and abs(r[2]) > 0.01][:8]
            if top:
                fig, ax = plt.subplots(figsize=(10, 5))
                xs = list(range(2021, 2027))
                for _, nm, mic, tl, same, ics in top:
                    ax.plot(xs, ics, marker="o", label=f"{nm} ({mic:+.3f})")
                ax.axhline(0, color="black", lw=0.8)
                ax.set_xticks(xs); ax.set_ylabel("Rank IC"); ax.set_title("Feature IC stability by year (horizon 120m, XAUUSD M5)")
                ax.legend(fontsize=7, ncol=2); ax.grid(alpha=0.3)
                fig.tight_layout(); fig.savefig(os.path.join(CH, "ic_stability_120m.png")); plt.close(fig)
    txt = "\n".join(lines)
    with open(os.path.join(P2, "feature_ic.txt"), "w", encoding="utf-8") as f:
        f.write(txt)
    print(txt[:12000])


if __name__ == "__main__":
    main()
