"""Pillar 1/3: weekly time-series momentum across assets (tick-exact, swap+triple, hard SL)."""
import os, sys, argparse, datetime as dt
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "scripts"))
import p3lib as L
from p3_events import mk_ev, sim, fmt_stats
RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")


def atr_arr(bars, n=14):
    h, l, c = bars["h"], bars["l"], bars["c"]
    pc = np.concatenate(([np.nan], c[:-1]))
    tr = np.maximum(h - l, np.maximum(np.abs(h - pc), np.abs(l - pc)))
    out = np.full(len(c), np.nan)
    for i in range(n, len(c)): out[i] = np.mean(tr[i - n + 1:i + 1])
    return out


def build_d1(sym):
    m5 = L.load_m5(sym)
    day = m5["ts"] // L.DAY
    u, cnt = np.unique(day, return_counts=True)
    d1 = L.resample_m5(m5, 1440)
    keep = np.isin(d1["ts"] // L.DAY, u[cnt >= 100])
    d1 = {k: v[keep] for k, v in d1.items()}
    d1["atr"] = atr_arr(d1, 14)
    return d1


def events_tsmom(sym, d1, lookback=20, hold_days=7, sl_mult=2.5, mode="both", rule="mom", anchor_wd=0):
    """Weekly rebalance at anchor weekday 00:00 UTC; signal from last closed D1 bar."""
    ts = d1["ts"]; c = d1["c"]; atr = d1["atr"]
    d_close = ts + L.DAY
    # all anchor timestamps: dates with weekday anchor within data range
    d0 = int(ts[0] // L.DAY) + 1; d1e = int((ts[-1] + L.DAY) // L.DAY)
    dates = np.arange(d0, d1e)
    wd = np.array([dt.datetime.fromtimestamp(int(d) * 86400, dt.timezone.utc).weekday() for d in dates])
    dates = dates[wd == anchor_wd]
    et = dates * L.DAY
    # last closed D1 bar before et
    j = np.searchsorted(d_close, et, side="right") - 1
    ok = (j >= max(lookback, 20)) & (j < len(c)) & np.isfinite(atr[j])
    j = j[ok]; et = et[ok]
    if rule == "mom":
        sig = c[j] / c[j - lookback] - 1.0
    elif rule == "sma":
        sma = np.array([np.mean(c[max(0, i - 199):i + 1]) if i >= 199 else np.nan for i in range(len(c))])
        sig = c[j] - sma[j]
    elif rule == "mom_sma":
        sma = np.array([np.mean(c[max(0, i - 199):i + 1]) if i >= 199 else np.nan for i in range(len(c))])
        sig = np.where((c[j] > sma[j]) & (c[j] / c[j - lookback] - 1.0 > 0), 1.0,
                       np.where((c[j] < sma[j]) & (c[j] / c[j - lookback] - 1.0 < 0), -1.0, 0.0))
    else:
        raise ValueError(rule)
    sd = np.where(sig > 0, 1, np.where(sig < 0, -1, 0)).astype(np.int8)
    if mode == "long":
        sd = np.where(sd > 0, 1, 0).astype(np.int8)
    elif mode == "short":
        sd = np.where(sd < 0, -1, 0).astype(np.int8)
    m = sd != 0
    j, et, sd = j[m], et[m], sd[m]
    if len(et) == 0: return None
    sl = np.where(sd > 0, c[j] - sl_mult * atr[j], c[j] + sl_mult * atr[j])
    xt = et + hold_days * L.DAY
    ev = mk_ev(et, sd, sl, tp=None, exit_ts=xt, max_hold_ms=hold_days * L.DAY)
    return ev


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--symbols", nargs="+", default=["XAUUSD", "XAGUSD", "BTCUSD", "US500", "EURUSD", "GBPUSD", "USDJPY"])
    ap.add_argument("--lookbacks", nargs="+", type=int, default=[20])
    ap.add_argument("--holds", nargs="+", type=int, default=[7])
    ap.add_argument("--slmults", nargs="+", type=float, default=[2.5])
    ap.add_argument("--modes", nargs="+", default=["both", "long"])
    ap.add_argument("--rules", nargs="+", default=["mom"])
    a = ap.parse_args()
    lines = []
    cache = {}
    for sym in a.symbols:
        try:
            d1 = cache.get(sym) or build_d1(sym); cache[sym] = d1
        except Exception as e:
            lines.append(f"{sym}: load fail {e}"); continue
        for rule in a.rules:
            for mode in a.modes:
                for lb in a.lookbacks:
                    for hd in a.holds:
                        for slm in a.slmults:
                            ev = events_tsmom(sym, d1, lb, hd, slm, mode, rule)
                            if ev is None:
                                lines.append(f"{sym} {rule} {mode} lb{lb} h{hd} sl{slm}: n=0"); continue
                            tr = sim(ev, sym)
                            lines.append(fmt_stats(f"{sym:7s} {rule} {mode:5s} lb{lb} h{hd} sl{slm}", tr, days=2189))
                            print(lines[-1], flush=True)
    open(os.path.join(RES, "tsmom.txt"), "w", encoding="utf-8").write("\n".join(lines))


if __name__ == "__main__":
    main()
