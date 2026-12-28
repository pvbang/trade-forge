"""Pillar 1a: tick-exact overnight / off-hours session tests (long-only, hard SL, swap+triple Wed)."""
import os, sys, datetime as dt, argparse
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import p3lib as L
from p3_events import mk_ev, sim, fmt_stats, DAY, HOUR


def ctx(symbol):
    m5 = L.load_m5(symbol)
    ts = m5["ts"]
    # count M5 bars per UTC day
    day = ts // DAY
    u, idx, cnt = np.unique(day, return_index=True, return_counts=True)
    d1 = L.resample_m5(m5, 1440)
    keep = np.isin(d1["ts"] // DAY, u[cnt >= 100])
    d1 = {k: v[keep] for k, v in d1.items()}
    h4 = L.resample_m5(m5, 240)
    return m5, d1, h4


def atr_array(bars, n=14):
    h, l, c = bars["h"], bars["l"], bars["c"]
    pc = np.concatenate(([np.nan], c[:-1]))
    tr = np.maximum(h - l, np.maximum(np.abs(h - pc), np.abs(l - pc)))
    out = np.full(len(c), np.nan)
    for i in range(n, len(c)):
        out[i] = np.mean(tr[i - n + 1:i + 1])
    return out


def map_last_closed(bars, val, tf_ms, at_ts):
    close_ts = bars["ts"] + tf_ms
    j = np.searchsorted(close_ts, at_ts, side="right") - 1
    out = np.full(len(at_ts), np.nan)
    ok = (j >= 0) & (j < len(val))
    out[ok] = val[j[ok]]
    return out


def has_bar(m5, t0, tol=45 * 60000):
    j = np.searchsorted(m5["ts"], t0, side="left")
    return (j < len(m5["ts"])) & (m5["ts"][np.minimum(j, len(m5["ts"]) - 1)] - t0 <= tol)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--symbol", default="XAUUSD")
    ap.add_argument("--days", default="1")  # 0=trading days? placeholder
    a = ap.parse_args()
    sym = a.symbol
    out = []
    m5, d1, h4 = ctx(sym)
    atr4 = atr_array(h4, 14); atr1 = atr_array(d1, 14)
    ts = m5["ts"]
    d0 = int(ts[0] // DAY) + 1; d1e = int(ts[-1] // DAY)
    dates = np.arange(d0, d1e)
    for h_entry, hold_h in ((21, 3), (21, 16), (21, 19), (0, 13), (0, 21), (13, 8)):
        et = dates * DAY + h_entry * HOUR
        keep = has_bar(m5, et)
        et = et[keep]
        # exit at fixed clock time: add hold_h hours from entry
        if hold_h == 16:
            xt = (et // DAY) * DAY + 13 * HOUR + DAY  # next day 13:00 for 21:00 entry
        elif hold_h == 19:
            xt = (et // DAY) * DAY + 16 * HOUR  # not used
        else:
            xt = et + hold_h * HOUR
        if h_entry == 21 and hold_h == 3:
            xt = (et // DAY) * DAY + DAY  # next day 00:00
        if h_entry == 0 and hold_h == 13:
            xt = (et // DAY) * DAY + 13 * HOUR
        if h_entry == 0 and hold_h == 21:
            xt = (et // DAY) * DAY + 21 * HOUR
        if h_entry == 13 and hold_h == 8:
            xt = (et // DAY) * DAY + 21 * HOUR
        a4 = map_last_closed(h4, atr4, 4 * HOUR, et)
        a1 = map_last_closed(d1, atr1, DAY, et)
        ok = np.isfinite(a4) & np.isfinite(a1) & (a4 > 0)
        et = et[ok]; xt = xt[ok]; a4 = a4[ok]; a1 = a1[ok]
        for name, av in (("H4", a4), ("D1", a1)):
            for mult in (0.5, 0.75, 1.0, 1.5):
                # SL based on nominal price at entry (~ prior close). Use last M5 close before entry.
                j = np.searchsorted(ts, et, side="left") - 1
                ref = m5["c"][np.clip(j, 0, len(ts) - 1)]
                sl = ref - mult * av
                # exit earlier of fixed clock and max_hold
                ev = mk_ev(et, 1, sl, tp=None, exit_ts=xt, max_hold_ms=hold_h * HOUR + 60000)
                tr = sim(ev, sym)
                out.append(fmt_stats(f"ovn entry{h_entry:02d} hold{hold_h:02d} SL{mult}xATR_{name}", tr, days=1461))
    txt = f"===== {sym} overnight session tests (tick-exact, cost {L.COST[sym]}) =====\n" + "\n".join(out)
    RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")
    open(os.path.join(RES, f"ovn_{sym}.txt"), "w", encoding="utf-8").write(txt)
    print(txt)


if __name__ == "__main__":
    main()
