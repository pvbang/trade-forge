"""DST-aware / calendar-driven overnight tests: use actual daily break (NY 5pm rollover) detected from M5 bars."""
import os, sys, argparse, datetime as dt
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "scripts"))
import p3lib as L
from p3_events import mk_ev, sim, fmt_stats
from simlib import simulate_events, metrics
import valid

RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")


def calendar(m5):
    """For each UTC date, detect the daily break (gap >45min between M5 bars within 18:00-24:00 UTC).
    Returns arrays: date, close_ts (ts of last bar before gap), reopen_ts (first bar after gap), gap_min."""
    ts = m5["ts"]
    d0 = int(ts[0] // L.DAY) + 1; d1 = int(ts[-1] // L.DAY)
    rows = []
    for d in range(d0, d1):
        lo = d * L.DAY + 18 * L.HOUR; hi = d * L.DAY + L.DAY
        i0 = np.searchsorted(ts, lo); i1 = np.searchsorted(ts, hi)
        if i1 - i0 < 5: continue
        tt = ts[i0:i1]
        gaps = np.diff(tt)
        k = np.argmax(gaps)
        if gaps[k] >= 45 * 60000:
            rows.append((d, int(tt[k]), int(tt[k + 1]), float(gaps[k] / 60000.0)))
    return rows


def atr_arr(bars, n=14):
    h, l, c = bars["h"], bars["l"], bars["c"]
    pc = np.concatenate(([np.nan], c[:-1]))
    tr = np.maximum(h - l, np.maximum(np.abs(h - pc), np.abs(l - pc)))
    out = np.full(len(c), np.nan)
    for i in range(n, len(c)): out[i] = np.mean(tr[i - n + 1:i + 1])
    return out


def prep(sym):
    m5 = L.load_m5(sym)
    day = m5["ts"] // L.DAY
    u, cnt = np.unique(day, return_counts=True)
    d1 = L.resample_m5(m5, 1440)
    keep = np.isin(d1["ts"] // L.DAY, u[cnt >= 100])
    d1 = {k: v[keep] for k, v in d1.items()}
    return m5, d1, atr_arr(d1, 14)


def build(sym, m5, d1, atr1, entry_mode, exit_h, sl_mult, weekdays=(0, 1, 2, 3), max_gap=120.0):
    cal = calendar(m5)
    ts = m5["ts"]
    et_l, ref_l, av_l, xt_l, wd_l = [], [], [], [], []
    d1_close = d1["ts"] + L.DAY
    for d, close_ts, reopen_ts, gap_min in cal:
        wd = dt.datetime.fromtimestamp(int(d * L.DAY) / 1000, dt.timezone.utc).weekday()
        if wd not in weekdays: continue
        if gap_min > max_gap: continue  # skip holiday/weekend-like gaps
        if entry_mode == "pre":
            et = close_ts + L.M5  # NOTE: fills at first tick after the break (same as reopen)
        elif entry_mode == "prebar":
            et = close_ts  # open of last M5 bar before the break -> genuinely pre-break fill
        elif entry_mode == "prebar2":
            et = close_ts + 2 * 60000
        elif entry_mode == "pre30":
            et = close_ts + L.M5 - 30 * 60000
        elif entry_mode == "reopen":
            et = reopen_ts + 60000
        elif entry_mode == "fixed21":
            et = d * L.DAY + 21 * L.HOUR
        elif entry_mode == "fixed20":
            et = d * L.DAY + 20 * L.HOUR
        elif entry_mode == "fixed22":
            et = d * L.DAY + 22 * L.HOUR
        else:
            raise ValueError(entry_mode)
        j = np.searchsorted(d1_close, et, side="right") - 1
        if j < 0 or not np.isfinite(atr1[j]): continue
        k = np.searchsorted(ts, et, side="left") - 1
        if k < 0: continue
        # exit at next UTC day exit_h
        xt = (et // L.DAY + 1) * L.DAY + int(exit_h * L.HOUR)
        et_l.append(et); ref_l.append(m5["c"][k]); av_l.append(atr1[j]); xt_l.append(xt); wd_l.append(wd)
    et = np.array(et_l, dtype=np.int64); ref = np.array(ref_l); av = np.array(av_l, dtype=np.float64)
    xt = np.array(xt_l, dtype=np.int64)
    sl = ref - sl_mult * av
    ev = mk_ev(et, 1, sl, tp=None, exit_ts=xt, max_hold_ms=np.full(len(et), 2 * L.DAY, dtype=np.int64), ref=ref)
    return ev


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--symbol", default="XAUUSD")
    a = ap.parse_args()
    sym = a.symbol
    m5, d1, atr1 = prep(sym)
    cal = calendar(m5)
    out = [f"===== {sym} DST/calendar overnight tests (cost {L.COST[sym]}) ====="]
    # calendar summary
    g = np.array([c[3] for c in cal])
    wd = np.array([dt.datetime.fromtimestamp(c[0] * L.DAY / 1000, dt.timezone.utc).weekday() for c in cal])
    out.append(f"break calendar: days={len(cal)} gap_med={np.median(g):.0f}m; Mon-Thu gaps: " +
               " ".join(f"wd{w}:{(g[(wd==w)&(g<120)]).mean():.0f}m×{((wd==w)&(g<120)).sum()}" for w in range(5) if ((wd==w)&(g<120)).sum()))
    # show break hour distribution
    hours = np.array([dt.datetime.fromtimestamp(c[1] * 1000, dt.timezone.utc).hour for c in cal if c[3] < 120 and wd[cal.index(c)] < 4]) if False else None
    for mode in ("prebar", "prebar2", "reopen"):
        for ex in (13.0,):
            for slm in (0.5, 0.75, 1.0):
                ev = build(sym, m5, d1, atr1, mode, ex, slm)
                tr = sim(ev, sym)
                out.append(fmt_stats(f"{mode:8s} ex{ex:4.1f} sl{slm:.2f}D1 (n_ev={len(ev['entry_ts'])})", tr, days=2189))
    # exit-hour plateau for best modes
    out.append("\n-- exit hour sweep (mode=prebar, sl0.75) --")
    for ex in (11.0, 12.0, 12.5, 13.0, 13.5, 14.0, 15.0):
        ev = build(sym, m5, d1, atr1, "prebar", ex, 0.75)
        tr = sim(ev, sym)
        out.append(fmt_stats(f"prebar ex{ex:4.1f}", tr, days=2189))
    out.append("\n-- exit hour sweep (mode=reopen, sl0.75) --")
    for ex in (11.0, 12.0, 12.5, 13.0, 13.5, 14.0, 15.0):
        ev = build(sym, m5, d1, atr1, "reopen", ex, 0.75)
        tr = sim(ev, sym)
        out.append(fmt_stats(f"reopen ex{ex:4.1f}", tr, days=2189))
    out.append("\n-- exit hour sweep (mode=pre, sl0.75) --")
    for ex in (11.0, 12.0, 12.5, 13.0, 13.5, 14.0, 15.0):
        ev = build(sym, m5, d1, atr1, "pre", ex, 0.75)
        tr = sim(ev, sym)
        out.append(fmt_stats(f"pre    ex{ex:4.1f}", tr, days=2189))
    # entry day-of-week sweep for reopen/pre
    out.append("\n-- weekday subsets (mode=reopen ex13 sl0.75) --")
    for wds in ((0, 1, 2, 3), (0, 1, 2, 3, 4), (0,), (1, 2, 3), (1, 2, 3, 4)):
        ev = build(sym, m5, d1, atr1, "reopen", 13.0, 0.75, weekdays=wds)
        tr = sim(ev, sym)
        out.append(fmt_stats(f"reopen wd{wds}", tr, days=2189))
    out.append("\n-- weekday subsets (mode=pre ex13 sl0.75) --")
    for wds in ((0, 1, 2, 3), (0, 1, 2, 3, 4), (0,), (1, 2, 3), (1, 2, 3, 4)):
        ev = build(sym, m5, d1, atr1, "pre", 13.0, 0.75, weekdays=wds)
        tr = sim(ev, sym)
        out.append(fmt_stats(f"pre    wd{wds}", tr, days=2189))
    txt = "\n".join(out)
    open(os.path.join(RES, f"ovn2_{sym}.txt"), "w", encoding="utf-8").write(txt)
    print(txt)


if __name__ == "__main__":
    main()
