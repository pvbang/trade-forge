"""Convert scan signal dicts (M5 bar indices) to tick simulator event arrays and run tick-exact sim."""
import os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from simlib import simulate_events, metrics, ROOT
from scanlib import DAY, HOUR, M5

def signals_to_events(bars, d, be_on=0.0, be_r=0.0, trail_on=0.0, trail_start_r=0.0, trail_dist_r=0.0,
                      clear_tp_on_trail=0.0):
    sig = np.asarray(d["sig"], dtype=np.int64)
    n = len(sig)
    entry_ts = bars.ts[sig] + M5
    side = np.asarray(d["side"], dtype=np.int8)
    sl = np.asarray(d["sl"], dtype=np.float64)
    tp = np.asarray(d["tp"], dtype=np.float64)
    ref = bars.c[sig].astype(np.float64)
    eh = np.asarray(d["exit_hour"], dtype=np.int32)
    hold = np.asarray(d["hold_min"], dtype=np.int64)
    exit_ts = np.zeros(n, dtype=np.int64)
    m = eh >= 0
    exit_ts[m] = bars.day[sig[m]] * DAY + eh[m].astype(np.int64) * HOUR
    # if exit_ts <= entry_ts (signal at/after exit hour) set 0 (no forced exit)
    exit_ts[(exit_ts > 0) & (exit_ts <= entry_ts)] = 0
    ev = dict(
        entry_ts=entry_ts.astype(np.int64), side=side, sl=sl, tp=tp, ref=ref,
        exit_ts=exit_ts, max_hold_ms=hold * 60000,
        be_on=np.full(n, be_on), be_r=np.full(n, be_r), trail_on=np.full(n, trail_on),
        trail_start_r=np.full(n, trail_start_r), trail_dist_r=np.full(n, trail_dist_r),
        clear_tp_on_trail=np.full(n, clear_tp_on_trail),
        trig=np.zeros(n), expire_ts=np.zeros(n, dtype=np.int64),
    )
    return ev

def tick_eval(bars, d, cost=None, **kw):
    ev = signals_to_events(bars, d, **kw)
    trades = simulate_events(ev, bars.symbol, cost)
    return trades, metrics(trades)
