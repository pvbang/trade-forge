"""Fast M5-path bracket simulator for screening (market entry, SL, TP, time exit, swap w/ triple day).
Finalists are re-verified with tick-exact simlib."""
import os, sys
import numpy as np
from numba import njit
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "scripts"))
import p3lib as L
from simlib import _dst_table

DAY, HOUR, M5 = 86400000, 3600000, 300000
_BOUND = {}


def swap_boundaries(sym, triple_wd=2):
    """Sorted swap boundary timestamps (duplicated 3x on triple day) 2020-2028."""
    key = (sym, triple_wd)
    if key not in _BOUND:
        import datetime as dt
        dst = _dst_table()
        times = []
        for d in range(18250, 21400):
            h = 21 if dst[d] > 0 else 22
            t = d * DAY + h * HOUR
            w = 3 if ((d + 3) % 7) == triple_wd else 1
            if sym == "BTCUSD":
                # crypto: rollover at 00:00 UTC, triple Friday
                t = d * DAY
                w = 3 if ((d + 3) % 7) == triple_wd else 1
            times.extend([t] * w)
        _BOUND[key] = np.array(sorted(times), dtype=np.int64)
    return _BOUND[key]


@njit(cache=True)
def _one(i0, sd, sl, tp, ex_bar, o, h, l, c, sp, slip_entry, slip_exit, comm_rt):
    n = len(o)
    if i0 >= n:
        return -1, 0.0, -1
    if sd > 0:
        entry = o[i0] + sp[i0] + slip_entry
    else:
        entry = o[i0] - slip_entry
    risk = (entry - sl) if sd > 0 else (sl - entry)
    if risk <= 0:
        return -1, 0.0, -1
    for j in range(i0, min(ex_bar + 1, n)):
        if sd > 0:
            if l[j] <= sl:
                return j, sl - slip_exit, 0
            if tp > 0 and h[j] >= tp:
                return j, tp, 1
        else:
            if h[j] + sp[j] >= sl:
                return j, sl + slip_exit, 0
            if tp > 0 and l[j] + sp[j] <= tp:
                return j, tp, 1
        if j == ex_bar:
            # exit at close of final bar
            if sd > 0:
                return j, c[j] - slip_exit, 2
            else:
                return j, c[j] + sp[j] + slip_exit, 2
    j = min(ex_bar, n - 1)
    if sd > 0:
        return j, c[j] - slip_exit, 2
    return j, c[j] + sp[j] + slip_exit, 2


def simulate_m5(entry_ts, side, sl, tp, max_hold_ms, exit_ts=None, sym="XAUUSD", m5=None, cost=None, triple_wd=2):
    c = dict(L.COST[sym])
    if cost: c.update(cost)
    if m5 is None: m5 = L.load_m5(sym)
    ts = m5["ts"]; o = m5["o"]; h = m5["h"]; l = m5["l"]; cl = m5["c"]; sp = m5["avg_spread"]
    entry_ts = np.asarray(entry_ts, dtype=np.int64); side = np.asarray(side, dtype=np.int8)
    sl = np.asarray(sl, dtype=np.float64); tp = np.asarray(tp, dtype=np.float64)
    max_hold_ms = np.asarray(max_hold_ms, dtype=np.int64) * np.ones(len(entry_ts), dtype=np.int64)
    ex_ts = np.asarray(exit_ts, dtype=np.int64) if exit_ts is not None else np.zeros(len(entry_ts), dtype=np.int64)
    bnd = swap_boundaries(sym, triple_wd)
    trades = []
    for k in range(len(entry_ts)):
        i0 = np.searchsorted(ts, entry_ts[k], side="left")
        if i0 >= len(ts): continue
        lim_t = entry_ts[k] + max_hold_ms[k]
        if ex_ts[k] > 0 and ex_ts[k] < lim_t: lim_t = ex_ts[k]
        ex_bar = np.searchsorted(ts, lim_t, side="right") - 1
        # entry price
        if side[k] > 0: entry = o[i0] + sp[i0] + c["slip_entry"]
        else: entry = o[i0] - c["slip_entry"]
        j, ex, rsn = _one(i0, side[k], sl[k], tp[k], ex_bar, o, h, l, cl, sp,
                          c["slip_entry"], c["slip_exit"], c["comm_round_turn"])
        if j < 0: continue
        risk = (entry - sl[k]) if side[k] > 0 else (sl[k] - entry)
        if risk <= 0: continue
        # swap boundaries crossed after fill time (use bar open time as fill approx)
        t_fill = ts[i0]; t_exit = int(ts[j] + (cl[j] * 0 + M5))  # exit at end of bar j
        nights = int(np.searchsorted(bnd, t_exit, side="right") - np.searchsorted(bnd, t_fill, side="right"))
        sw = nights * 0.0  # bnd already duplicated; charge one swap per boundary entry
        swap_per = c["swap_night"]
        pnl = (ex - entry) * side[k] - c["comm_round_turn"] - swap_per * nights - c.get("extra_spread", 0.0)
        trades.append(dict(entry_ts=int(entry_ts[k]), exit_ts=int(ts[j]), side=int(side[k]), entry=float(entry), exit=float(ex),
                           reason=int(rsn), risk=float(risk), pnl=float(pnl), R=float(pnl / risk), nights=nights,
                           idx=k, sl=float(sl[k]), tp=float(tp[k]), mfe_r=0.0, mae_r=0.0))
    return trades


def fast_metrics(tr, name="", days=2189):
    from simlib import metrics
    from p3_events import fmt_stats
    return fmt_stats(name, tr, days=days, show_years=False)
