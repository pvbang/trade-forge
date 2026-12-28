"""H4 volatility-contraction (NRn / range percentile) breakout-continuation rule, multi-asset, tick-exact."""
import os, sys, argparse
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "scripts"))
import p3lib as L
from p3_events import mk_ev, sim, fmt_stats
RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")


def build_h4(sym):
    m5 = L.load_m5(sym)
    h4 = L.resample_m5(m5, 240)
    h, l, c = h4["h"], h4["l"], h4["c"]; n = len(c)
    pc = np.concatenate(([np.nan], c[:-1]))
    tr = np.maximum(h - l, np.maximum(np.abs(h - pc), np.abs(l - pc)))
    atr = np.full(n, np.nan)
    for i in range(14, n): atr[i] = np.mean(tr[i - 13:i + 1])
    sma = np.full(n, np.nan)
    cs = np.cumsum(np.concatenate(([0.0], c)))
    for w in (50, 100, 200, 400):
        a = np.full(n, np.nan); a[w - 1:] = (cs[w:] - cs[:-w]) / w
        h4[f"sma{w}"] = a
    # compression percentile of range vs trailing 120 bars
    rng = h - l
    rpct = np.full(n, np.nan)
    for i in range(120, n):
        w = rng[i - 120:i]; rpct[i] = np.mean(w <= rng[i])
    h4.update(atr=atr, rng=rng, rpct=rpct)
    return h4


def events_h4(H, nr=8, trend="sma200", sl_mult=1.5, hold_bars=18, direction="long", rpct_th=None, min_atr=0.0):
    h, l, c, rng, atr, ts = H["h"], H["l"], H["c"], H["rng"], H["atr"], H["ts"]
    n = len(c)
    if rpct_th is not None:
        flag = v = H["rpct"] <= rpct_th
    else:
        flag = np.zeros(n, bool)
        for i in range(nr, n):
            flag[i] = rng[i] <= np.min(rng[i - nr + 1:i + 1]) + 1e-12
    if trend == "none":
        tr_up = np.ones(n, bool); tr_dn = np.ones(n, bool)
    else:
        s = H[trend]
        tr_up = (c > s); tr_dn = (c < s)
    if direction == "long":
        sig = flag & tr_up; sd = np.ones(n, np.int8)
    elif direction == "short":
        sig = flag & tr_dn; sd = -np.ones(n, np.int8)
    else:
        sig = flag & np.where(c > H["sma200"], True, False); sd = np.ones(n, np.int8)
    sig &= np.isfinite(atr) & (atr > min_atr)
    idx = np.flatnonzero(sig)
    et = ts[idx] + 4 * L.HOUR
    sd = sd[idx]
    ref = c[idx]
    sl = np.where(sd > 0, ref - sl_mult * atr[idx], ref + sl_mult * atr[idx])
    ev = mk_ev(et, sd, sl, tp=None, max_hold_ms=np.full(len(idx), hold_bars * 4 * L.HOUR, dtype=np.int64))
    return ev


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--symbols", nargs="+", default=["XAUUSD"])
    a = ap.parse_args()
    out = []
    for sym in a.symbols:
        H = build_h4(sym)
        out.append(f"===== {sym} H4 volatility-contraction (cost {L.COST[sym]}) =====")
        for nr in (4, 6, 8, 12):
            for tw in ("sma200", "sma400", "none"):
                for dr in ("long", "short"):
                    for slm, hb in ((1.5, 18),):
                        ev = events_h4(H, nr=nr, trend=tw, sl_mult=slm, hold_bars=hb, direction=dr)
                        tr = sim(ev, sym)
                        out.append(fmt_stats(f"{sym} NR{nr} {tw} {dr} sl{slm} h{hb}", tr, days=2189))
        for pct in (0.1, 0.2):
            for dr in ("long", "short"):
                ev = events_h4(H, trend="sma200", sl_mult=1.5, hold_bars=18, direction=dr, rpct_th=pct)
                tr = sim(ev, sym)
                out.append(fmt_stats(f"{sym} rngpct<={pct} sma200 {dr}", tr, days=2189))
    txt = "\n".join(out)
    open(os.path.join(RES, "h4_nr.txt"), "w", encoding="utf-8").write(txt)
    print(txt)


if __name__ == "__main__":
    main()
