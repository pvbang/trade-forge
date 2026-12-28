"""Hướng 3: Cross-asset lead-lag & relative-value analytics (XAUUSD vs XAGUSD/EURUSD/USDJPY/DXY)
trên M5 2021-2026. Xuất bảng tương quan chéo theo lag (-40..+40 phút), conditional expectancy
khi tài sản phụ sốc trước vàng, và biểu đồ cross-correlation."""
import os, sys
import numpy as np
import pyarrow.parquet as pq
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import pandas as pd

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
P2 = os.path.join(ROOT, "data", "phase2"); CH = os.path.join(ROOT, "phase2", "charts")
SYMS = ["XAGUSD", "EURUSD", "USDJPY", "DXY"]
M5 = 300000


def load(sym):
    t = pq.read_table(os.path.join(ROOT, "data", "bars_ext", sym, "M5.parquet"))
    return t["ts"].to_numpy().astype(np.int64), t["c"].to_numpy().astype(np.float64)


def align(x_ts, x_c, ts):
    j = np.searchsorted(x_ts, ts, side="right") - 1
    out = np.full(len(ts), np.nan)
    ok = j >= 0
    out[ok] = x_c[j[ok]]
    return out


def main():
    m = pq.read_table(os.path.join(ROOT, "data", "bars", "XAUUSD", "M5.parquet"))
    ts = m["ts"].to_numpy().astype(np.int64); xc = m["c"].to_numpy().astype(np.float64)
    n = len(ts)
    r = np.full(n, np.nan); r[1:] = np.diff(xc) / xc[:-1]
    import datetime as dt
    yrs = np.array([dt.datetime.fromtimestamp(t / 1000, dt.timezone.utc).year for t in ts])
    lines = []
    fig, axes = plt.subplots(2, 2, figsize=(12, 8))
    lags = range(-8, 9)
    for sym, ax in zip(SYMS, axes.ravel()):
        p = os.path.join(ROOT, "data", "bars_ext", sym, "M5.parquet")
        if not os.path.exists(p):
            lines.append(f"{sym}: missing"); continue
        et, ec = load(sym)
        ac = align(et, ec, ts)
        re = np.full(n, np.nan); re[1:] = np.diff(ac) / ac[:-1]
        lines.append(f"\n=== {sym} vs XAUUSD (M5 returns, correlation xAU(t) with x(t+lag)) ===")
        lines.append("lag(min)   all     2021    2022    2023    2024    2025    2026")
        corrs_all = []
        for lag in lags:
            # corr( xau[t], sym[t+lag] )
            if lag >= 0:
                a = r[:n - lag]; b = re[lag:]
            else:
                a = r[-lag:]; b = re[:n + lag]
            def cc(mask):
                ok = np.isfinite(a) & np.isfinite(b) & mask
                if ok.sum() < 1000: return np.nan
                aa = a[ok]; bb = b[ok]
                return float(np.corrcoef(aa, bb)[0, 1])
            allyr = cc(np.ones(len(a), bool))
            per = []
            base_mask = np.zeros(n, bool); base_mask[:n - max(lag, 0)] = True
            # easier: recompute mask by year using timestamp of xau at position
            for y in range(2021, 2027):
                yy = yrs[:len(a)] if lag >= 0 else yrs[-lag:]
                per.append(cc(yy == y))
            lines.append(f"{lag*5:+.0f}      {allyr:+.4f} " + " ".join(f"{v:+.4f}" for v in per))
            corrs_all.append(allyr)
        ax.plot([l * 5 for l in lags], corrs_all, marker="o")
        ax.axvline(0, color="k", lw=0.8); ax.axhline(0, color="k", lw=0.8)
        ax.set_title(f"XAU(t) vs {sym}(t+lag) M5 return corr"); ax.set_xlabel("lag (min, >0 = XAU leads)"); ax.grid(alpha=0.3)
        # conditional expectancy: sym past 3-bar move z (lead) vs XAU fwd 6-bar
        rr = np.full(n, np.nan)
        rrr = np.full(n, np.nan)
        rr[3:] = (ac[3:] - ac[:-3]) / ac[:-3]
        # rolling sd of 3-bar returns over prior 288 bars
        sd = pd.Series(rr).rolling(288, min_periods=100).std().shift(1).to_numpy()
        zz = rr / np.where(sd > 0, sd, np.nan)
        fwd = np.full(n, np.nan); fwd[:-6] = xc[6:] - xc[:-6]
        lines.append(f"-- Conditional: {sym} past 15m z -> XAU fwd 30m USD --")
        for zlo, zhi in ((2.0, 99), (1.0, 2.0), (-1.0, 1.0), (-2.0, -1.0), (-99, -2.0)):
            msk = np.isfinite(zz) & np.isfinite(fwd) & (zz >= zlo) & (zz < zhi)
            if msk.sum() < 200: continue
            lines.append(f"  z in [{zlo:+.1f},{zhi:+.1f}) n={msk.sum():6d} mean fwd30m=${fwd[msk].mean():+.3f} hit={100*(fwd[msk]>0).mean():.1f}%")
        # lead divergence: sym shock today while gold lag (sym past 15m z minus gold same-window z*beta)
    fig.tight_layout(); fig.savefig(os.path.join(CH, "cross_asset_leadlag.png")); plt.close(fig)
    txt = "\n".join(lines)
    open(os.path.join(P2, "leadlag.txt"), "w", encoding="utf-8").write(txt)
    print(txt)


if __name__ == "__main__":
    main()
