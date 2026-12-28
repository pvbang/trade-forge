"""Rank IC of Phase 2 features at swing horizons (4h/8h/24h/72h), non-overlapping UTC-aligned samples, per year."""
import os, sys, datetime as dt
import numpy as np
from scipy.stats import rankdata
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
P2 = os.path.join(ROOT, "data", "phase2")
RES = os.path.join(ROOT, "phase3", "results")


def main():
    z = np.load(os.path.join(P2, "features_XAU_M5.npz"), allow_pickle=True)
    X = z["X"].astype(np.float64); names = [str(s) for s in z["names"]]
    ts = z["ts"].astype(np.int64); c = z["c"].astype(np.float64); atr = z["atr15"].astype(np.float64)
    years = np.array([dt.datetime.fromtimestamp(t / 1000, dt.timezone.utc).year for t in ts])
    M5 = 300000
    lines = []
    for Hname, Hmin in (("4h", 240), ("8h", 480), ("12h", 720), ("24h", 1440), ("72h", 4320)):
        Hms = Hmin * 60000
        # non-overlapping UTC-aligned sample: ts % Hms == 0 (for 4h/8h/24h/72h)
        sel = np.flatnonzero(((ts % Hms) == 0))
        tgt = ts[sel] + Hms
        j = np.searchsorted(ts, tgt, side="right") - 1
        ok = (j < len(ts)) & (ts[np.minimum(j, len(ts) - 1)] - tgt <= 4 * 3600000) & (c[sel] > 0) & (c[j] > 0)
        sel = sel[ok]; j = j[ok]
        fwd = c[j] / c[sel] - 1.0
        ys = years[sel]
        at = atr[sel]
        lines.append(f"\n===== Horizon {Hname} (non-overlapping, n={len(sel)}) =====")
        lines.append("feature".ljust(22) + "meanIC  tlike  same   " + " ".join(f"{y:>7d}" for y in range(2021, 2027)) + "   D10-D1/USD  /ATR15")
        rows = []
        for fi, nm in enumerate(names):
            x = X[sel, fi]
            ics = []
            for y in range(2021, 2027):
                m = (ys == y) & np.isfinite(x)
                if m.sum() < 80:
                    ics.append(np.nan); continue
                rx = rankdata(x[m]); ry = rankdata(fwd[m]); rx -= rx.mean(); ry -= ry.mean()
                den = np.sqrt((rx * rx).sum() * (ry * ry).sum())
                ics.append(float((rx * ry).sum() / den) if den > 0 else 0.0)
            ics = np.array(ics)
            mic = np.nanmean(ics); sd = np.nanstd(ics) + 1e-9
            same = int(np.nansum(np.sign(ics) == np.sign(mic))) if mic != 0 else 0
            tl = mic / (sd / np.sqrt(np.isfinite(ics).sum()))
            m = np.isfinite(x)
            if m.sum() > 200:
                qs = np.quantile(x[m], np.linspace(0, 1, 11))
                d = np.clip(np.searchsorted(qs, x[m], side="right") - 1, 0, 9)
                f = fwd[m] * c[sel][m]; sp = f[d == 9].mean() - f[d == 0].mean()
                sp_atr = sp / np.mean(at[m]) if np.mean(at[m]) > 0 else 0
            else:
                sp = sp_atr = 0
            rows.append((abs(tl), nm, mic, tl, same, ics, sp, sp_atr))
        rows.sort(reverse=True)
        for _, nm, mic, tl, same, ics, sp, sp_atr in rows[:18]:
            lines.append(f"{nm:22s}{mic:+7.4f} {tl:+6.2f} {same:5d}   " + " ".join(f"{v:+7.3f}" for v in ics) + f"   {sp:+7.2f}  {sp_atr:+.3f}")
    txt = "\n".join(lines)
    open(os.path.join(RES, "ic_swing.txt"), "w", encoding="utf-8").write(txt)
    print(txt)


if __name__ == "__main__":
    main()
