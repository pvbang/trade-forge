"""Intraday 30-min average return profile (UTC) per symbol, 2021-2026; flags persistent buckets."""
import argparse, os, sys, datetime as dt
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import p3lib as L
DAY, HOUR = L.DAY, L.HOUR


def profile(sym, m5, out):
    ts = m5["ts"]
    d0 = int(ts[0] // DAY) + 1; d1 = int(ts[-1] // DAY) - 1
    dates = np.arange(d0, d1)
    nb = 48
    offs = (np.arange(nb + 1) * (DAY // nb))
    P = np.full((len(dates), nb + 1), np.nan)
    for b in range(nb + 1):
        P[:, b] = L.price_at_boundary_vec(m5, dates * DAY + offs[b], tol=10 * 60000)
    ret = P[:, 1:] / P[:, :-1] - 1.0
    yrs = np.array([dt.datetime.fromtimestamp(int(t) / 1000, dt.timezone.utc).year for t in dates * DAY])
    out.append(f"\n== {sym} 30-min UTC profile (bp per bucket; mean / t / hit / posYears) ==")
    sig = []
    for b in range(nb):
        v = ret[:, b]; ok = np.isfinite(v)
        if ok.sum() < 200: continue
        x = v[ok]; y = yrs[ok]
        m = 1e4 * x.mean(); t = x.mean() / (x.std(ddof=1) / np.sqrt(len(x)))
        hit = 100 * np.mean(x > 0)
        pos = 0; nyr = 0; per = {}
        for yy in range(2021, 2027):
            xx = x[y == yy]
            if len(xx) > 50:
                nyr += 1; per[yy] = 100 * np.sum(np.log1p(xx)); pos += per[yy] > 0
        if abs(t) > 2.2 or pos == nyr:
            sig.append((b, m, t, hit, pos, nyr))
        hh = offs[b] // HOUR; mm = (offs[b] % HOUR) // 60000
        if (abs(t) > 2.2) or (pos == nyr and nyr >= 5) or b in (0, 14, 26, 42):
            out.append(f"  {hh:02d}:{mm:02d}  mean={m:+6.2f}bp t={t:+5.2f} hit={hit:4.1f}% posY={pos}/{nyr} per={{{' '.join(f'{k}:{v:+.0f}' for k,v in per.items())}}}")
    return ret, dates, yrs, offs


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--symbols", nargs="+", default=["XAUUSD", "EURUSD", "USDJPY", "GBPUSD", "XAGUSD", "BTCUSD", "US500"])
    a = ap.parse_args()
    RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")
    out = []
    for sym in a.symbols:
        try:
            m5 = L.load_m5(sym)
        except Exception as e:
            out.append(f"[skip {sym}: {e}]"); continue
        profile(sym, m5, out)
    txt = "\n".join(out)
    open(os.path.join(RES, "intraday_profile.txt"), "w", encoding="utf-8").write(txt)
    print(txt)


if __name__ == "__main__":
    main()
