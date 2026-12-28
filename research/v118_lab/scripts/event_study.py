"""Event study on IS M5 data: signed forward moves (USD and ATR_M15) + MFE/MAE, per year.
Every event returns a signal-side sign (+1 long, -1 short); 'favorable' = price moves in sign.
Usage: python event_study.py [--symbol XAUUSD] [--lo 2021-01-01] [--hi 2024-07-31]
"""
import argparse, os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from scanlib import Bars, ema, DAY, HOUR, M5

def ms(s):
    import datetime as dt
    return int(dt.datetime.fromisoformat(s).replace(tzinfo=dt.timezone.utc).timestamp() * 1000)

def rsi(x, n=14):
    d = np.diff(x, prepend=x[0])
    up = np.maximum(d, 0); dn = np.maximum(-d, 0)
    au = np.empty_like(x); ad = np.empty_like(x)
    au[0] = up[:n].mean(); ad[0] = dn[:n].mean()
    a = 1.0 / n
    for i in range(1, len(x)):
        au[i] = au[i-1] + a * (up[i] - au[i-1])
        ad[i] = ad[i-1] + a * (dn[i] - ad[i-1])
    return 100.0 * au / np.maximum(au + ad, 1e-12)

def evaluate(b, sig, side, lo, hi, label, horizons=(3, 6, 12, 24), mfe_bars=12):
    sig = np.asarray(sig, dtype=np.int64)
    side = np.asarray(side, dtype=np.int8)
    t = b.ts[sig]
    m = (t >= lo) & (t <= hi) & (sig + max(horizons) + 1 < b.n)
    sig, side, t = sig[m], side[m], t[m]
    if len(sig) < 15:
        return None
    print(f"\n### {label}  n={len(sig)}")
    # per year
    yrs = np.array([int(__import__("datetime").datetime.fromtimestamp(x / 1000, __import__("datetime").timezone.utc).year) for x in t])
    for k in horizons:
        fwd = (b.c[sig + k] - b.c[sig]) * side
        parts = []
        for y in sorted(set(yrs)):
            q = fwd[yrs == y]
            parts.append(f"{y}:{q.mean():+6.2f}({100*(q>0).mean():2.0f}%)")
        print(f"  +{k*5:3d}m: mean=${fwd.mean():+6.2f} med=${np.median(fwd):+6.2f} hit={100*(fwd>0).mean():4.1f}%  | " + " ".join(parts))
    # MFE/MAE over mfe_bars in ATR_M15 units
    a = b.atr15[sig]
    ok = a > 0
    sig2, side2, a2 = sig[ok], side[ok], a[ok]
    mx = np.empty(len(sig2)); mn = np.empty(len(sig2)); mxr = np.empty(len(sig2)); mnr = np.empty(len(sig2))
    for k, i in enumerate(sig2):
        seg_h = b.h[i + 1:i + 1 + mfe_bars]; seg_l = b.l[i + 1:i + 1 + mfe_bars]
        if side2[k] > 0:
            mx[k] = seg_h.max() - b.c[i]; mn[k] = b.c[i] - seg_l.min()
        else:
            mx[k] = b.c[i] - seg_l.min(); mn[k] = seg_h.max() - b.c[i]
    print(f"  MFE60m med=${np.median(mx):.2f} ({np.median(mx/a2):.2f}ATR15)  MAE60m med=${np.median(mn):.2f} ({np.median(mn/a2):.2f}ATR15)  P(MFE>=0.6ATR15)={100*np.mean(mx>=0.6*a2):.1f}%  P(MAE>=0.6ATR15)={100*np.mean(mn>=0.6*a2):.1f}%")

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--symbol", default="XAUUSD")
    ap.add_argument("--lo", default="2021-01-01")
    ap.add_argument("--hi", default="2024-07-31")
    a = ap.parse_args()
    b = Bars(a.symbol)
    lo, hi = ms(a.lo), ms(a.hi) + DAY - 1
    c, o, h, l = b.c, b.o, b.h, b.l
    a5 = b.atr14; a15 = b.atr15
    rng = h - l
    body = c - o
    r = rsi(c, 14)
    e21 = ema(c, 21); e50 = ema(c, 50)

    # E1 streak of 2/3 same-direction closes
    up2 = np.zeros(b.n, bool); dn2 = np.zeros(b.n, bool)
    up2[2:] = (c[2:] > c[1:-1]) & (c[1:-1] > c[:-2])
    dn2[2:] = (c[2:] < c[1:-1]) & (c[1:-1] < c[:-2])
    evaluate(b, np.flatnonzero(up2), np.ones(up2.sum()), lo, hi, "E1a 2 consecutive up closes -> long")
    evaluate(b, np.flatnonzero(dn2), -np.ones(dn2.sum()), lo, hi, "E1b 2 consecutive down closes -> short")
    up3 = np.zeros(b.n, bool); dn3 = np.zeros(b.n, bool)
    up3[3:] = up2[3:] & up2[2:-1]; dn3[3:] = dn2[3:] & dn2[2:-1]
    evaluate(b, np.flatnonzero(up3), np.ones(up3.sum()), lo, hi, "E1c 3 consecutive up -> long")
    evaluate(b, np.flatnonzero(dn3), -np.ones(dn3.sum()), lo, hi, "E1d 3 consecutive down -> short")

    # E2 displacement bar
    for k in (1.5, 2.5):
        m = np.abs(body) > k * a5
        idx = np.flatnonzero(m)
        evaluate(b, idx, np.sign(body[idx]).astype(np.int8), lo, hi, f"E2a displacement |body|>{k}ATR_M5 -> follow")
        evaluate(b, idx, (-np.sign(body[idx])).astype(np.int8), lo, hi, f"E2b displacement |body|>{k}ATR_M5 -> fade")
        # inside session hours only
        ms_ = m & (b.hour >= 7) & (b.hour < 20)
        idx = np.flatnonzero(ms_)
        evaluate(b, idx, np.sign(body[idx]).astype(np.int8), lo, hi, f"E2c displacement (07-20h) >{k}ATR_M5 -> follow")
        evaluate(b, idx, (-np.sign(body[idx])).astype(np.int8), lo, hi, f"E2d displacement (07-20h) >{k}ATR_M5 -> fade")

    # E4 VWAP deviation
    z = (c - b.vwap) / np.maximum(b.vstd, 1e-9)
    for zth in (2.0, 2.5):
        m = (z > zth) & (b.vcum > 12)
        idx = np.flatnonzero(m)
        evaluate(b, idx, -np.ones(len(idx)), lo, hi, f"E4a z>+{zth} -> short (revert)")
        evaluate(b, idx, np.ones(len(idx)), lo, hi, f"E4b z>+{zth} -> long (continue)")
        m = (z < -zth) & (b.vcum > 12)
        idx = np.flatnonzero(m)
        evaluate(b, idx, np.ones(len(idx)), lo, hi, f"E4c z<-{zth} -> long (revert)")
        evaluate(b, idx, -np.ones(len(idx)), lo, hi, f"E4d z<-{zth} -> short (continue)")

    # E5 new N-bar high close at high (momentum)
    for N in (12, 24, 48):
        hi_n = np.full(b.n, np.nan); lo_n = np.full(b.n, np.nan)
        for i in range(N, b.n):
            hi_n[i] = h[i - N:i].max(); lo_n[i] = l[i - N:i].min()
        m = (h > hi_n) & (c >= l + 0.7 * rng)
        idx = np.flatnonzero(m)
        evaluate(b, idx, np.ones(len(idx)), lo, hi, f"E5a new {N}-bar high, close in top 30% -> long")
        m = (l < lo_n) & (c <= l + 0.3 * rng)
        idx = np.flatnonzero(m)
        evaluate(b, idx, -np.ones(len(idx)), lo, hi, f"E5b new {N}-bar low, close in bottom 30% -> short")

    # E6 rejection wick at N-bar extreme
    for N in (12, 24):
        hi_n = np.full(b.n, np.nan); lo_n = np.full(b.n, np.nan)
        for i in range(N, b.n):
            hi_n[i] = h[i - N:i].max(); lo_n[i] = l[i - N:i].min()
        up_w = h - np.maximum(o, c); dn_w = np.minimum(o, c) - l
        m = (h > hi_n) & (up_w >= 0.5 * rng) & (c < l + 0.5 * rng)
        idx = np.flatnonzero(m)
        evaluate(b, idx, -np.ones(len(idx)), lo, hi, f"E6a {N}-bar high rejection wick -> short")
        m = (l < lo_n) & (dn_w >= 0.5 * rng) & (c > l + 0.5 * rng)
        idx = np.flatnonzero(m)
        evaluate(b, idx, np.ones(len(idx)), lo, hi, f"E6b {N}-bar low rejection wick -> long")

    # E10 RSI extremes
    m = r > 70; idx = np.flatnonzero(m)
    evaluate(b, idx, np.ones(len(idx)), lo, hi, "E10a RSI14>70 -> long (momentum)")
    evaluate(b, idx, -np.ones(len(idx)), lo, hi, "E10b RSI14>70 -> short (revert)")
    m = r < 30; idx = np.flatnonzero(m)
    evaluate(b, idx, -np.ones(len(idx)), lo, hi, "E10c RSI14<30 -> short (momentum)")
    evaluate(b, idx, np.ones(len(idx)), lo, hi, "E10d RSI14<30 -> long (revert)")

    # E11 hour-of-day drift (all hours, M5 bars aggregated per hour: month 0 of hour)
    for hr in range(24):
        m = (b.hour == hr)
        # subsample: first bar of each hour
        idx = np.flatnonzero(m & (b.ts % HOUR == 0))
        if len(idx) > 50:
            fwd = (b.c[np.minimum(idx + 12, b.n - 1)] - b.c[idx])
            if abs(fwd.mean()) > 0.15:
                print(f"  hour {hr:02d} drift +60m mean=${fwd.mean():+.2f} hit={100*(fwd>0).mean():.1f}% n={len(idx)}")

    # E12 trend pullback: h1 trend up, close below ema21 by >0.5 atr5, then close>open
    for tr_name, tr_up, tr_dn in (("h1", b.h1_trend > 0, b.h1_trend < 0),):
        m = tr_up & (c < e21 - 0.5 * a5) & (c > o) & (np.arange(b.n) > 100)
        idx = np.flatnonzero(m)
        evaluate(b, idx, np.ones(len(idx)), lo, hi, "E12a H1 uptrend pullback below EMA21, bullish bar -> long")
        m = tr_dn & (c > e21 + 0.5 * a5) & (c < o) & (np.arange(b.n) > 100)
        idx = np.flatnonzero(m)
        evaluate(b, idx, -np.ones(len(idx)), lo, hi, "E12b H1 downtrend rally above EMA21, bearish bar -> short")

    # E13 M15-scaled big bar (use M5 body > 1.5 ATR_M15)
    m = np.abs(body) > 1.5 * a15
    idx = np.flatnonzero(m)
    evaluate(b, idx, np.sign(body[idx]).astype(np.int8), lo, hi, "E13a big M5 bar >1.5 ATR_M15 -> follow")
    evaluate(b, idx, (-np.sign(body[idx])).astype(np.int8), lo, hi, "E13b big M5 bar >1.5 ATR_M15 -> fade")

if __name__ == "__main__":
    main()
