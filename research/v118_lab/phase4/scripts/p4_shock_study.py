"""Pillar 2 event study: Post-Shock Institutional Drift on M15 bars (shock = range > k*ATR14 plus tick-speed spike)."""
import os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p4lib import L, DAY, HOUR, M5, load_m5, COST
from p3lib import resample_m5

RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")


def has_data(sym):
    return any(os.path.exists(os.path.join(L.DATA, b, sym, "M5.parquet")) for b in ("bars", "bars_ext"))


def build_m15(sym):
    m5 = load_m5(sym)
    b = resample_m5(m5, 15)
    h = b["h"].astype(float); l = b["l"].astype(float); o = b["o"].astype(float); c = b["c"].astype(float)
    n = len(h)
    pc = np.concatenate(([c[0]], c[:-1]))
    tr = np.maximum(h - l, np.maximum(np.abs(h - pc), np.abs(l - pc)))
    atr = np.full(n, np.nan)
    cs = np.concatenate(([0.0], np.cumsum(tr)))
    for i in range(14, n):
        atr[i] = (cs[i] - cs[i - 14]) / 14.0
    tk = b["ticks"].astype(float)
    # tick speed ratio vs median of previous 96 bars
    tkr = np.full(n, np.nan)
    for i in range(96, n):
        med = np.median(tk[i - 96:i])
        tkr[i] = tk[i] / med if med > 0 else np.nan
    return b, o, h, l, c, atr, tk, tkr


def year_of(ts_ms):
    import datetime as dt
    return np.array([dt.datetime.fromtimestamp(t / 1000, dt.timezone.utc).year for t in ts_ms])


def study(sym, ks=(2.2, 2.5, 3.0), tickr_min=0.0):
    b, o, h, l, c, atr, tk, tkr = build_m15(sym)
    rng = h - l
    body = np.abs(c - o)
    year = year_of(b["ts"])
    out = []
    for k in ks:
        shock = (rng > k * atr) & np.isfinite(atr) & (tkr >= tickr_min)
        idx = np.flatnonzero(shock)
        # exclude last 16 bars in sample
        idx = idx[idx + 16 < len(c)]
        if len(idx) < 20:
            out.append(f"{sym} k={k} tickr>={tickr_min}: n={len(idx)} (too few)")
            continue
        sgn = np.where(c[idx] >= o[idx], 1.0, -1.0)
        # wick fraction: wick against direction
        upper = h[idx] - np.maximum(o[idx], c[idx])
        lower = np.minimum(o[idx], c[idx]) - l[idx]
        wick = np.where(sgn > 0, upper, lower) / np.maximum(rng[idx], 1e-9)
        line = [f"== {sym} shock k={k} tickr>={tickr_min}: n={len(idx)} years=" +
                ",".join(f"{y}:{int((year[idx]==y).sum())}" for y in range(2021, 2027))]
        for hz in (1, 2, 4, 8, 12, 16):
            fwd = (c[idx + hz] - c[idx]) / atr[idx] * sgn  # continuation in ATR units
            line.append(f"  +{hz*15:3d}m cont/ATR mean={np.mean(fwd):+.3f} med={np.median(fwd):+.3f} hit={np.mean(fwd>0)*100:.1f}% | "
                        + " ".join(f"{y}:{np.mean(fwd[year[idx]==y]):+.2f}" for y in range(2021, 2027) if (year[idx]==y).sum() > 5))
        # max favorable / adverse within 16 bars (4h) in ATR units
        fut = 16
        mfe = np.zeros(len(idx)); mae = np.zeros(len(idx))
        for j, i in enumerate(idx):
            hs = h[i + 1:i + 1 + fut]; ls = l[i + 1:i + 1 + fut]
            if sgn[j] > 0:
                mfe[j] = (hs.max() - c[i]) / atr[i]; mae[j] = (c[i] - ls.min()) / atr[i]
            else:
                mfe[j] = (c[i] - ls.min()) / atr[i]; mae[j] = (hs.max() - c[i]) / atr[i]
        line.append(f"  4h MFE/ATR mean={np.mean(mfe):+.2f} MAE/ATR mean={np.mean(mae):+.2f} | P(MFE>=1 before MAE>=1) approx={np.mean(mfe>=1)*100:.0f}%/{np.mean(mae>=1)*100:.0f}%")
        # wick > 0.6 fade stats
        for wf in (0.4, 0.6):
            mk = wick >= wf
            if mk.sum() >= 10:
                for hz in (2, 4, 8):
                    rev = -(c[idx + hz] - c[idx]) / atr[idx] * sgn
                    line.append(f"  wick>={wf} n={int(mk.sum())} +{hz*15}m fade/ATR mean={np.mean(rev[mk]):+.3f} hit={np.mean(rev[mk]>0)*100:.1f}%")
        out.append("\n".join(line))
    return out


def main():
    out = []
    for sym in ["XAUUSD", "XAGUSD", "US500", "USTEC", "US30", "BTCUSD"]:
        if not has_data(sym):
            continue
        for tr in (0.0, 2.0):
            out += study(sym, tickr_min=tr)
    txt = "\n".join(out)
    print(txt)
    os.makedirs(RES, exist_ok=True)
    open(os.path.join(RES, "shock_study.txt"), "w", encoding="utf-8").write(txt + "\n")


if __name__ == "__main__":
    main()
