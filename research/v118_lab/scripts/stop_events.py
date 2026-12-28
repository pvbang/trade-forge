"""Convert stop_hyp event dicts (M5 pending-stop orders) to simlib tick-sim event arrays."""
import os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from simlib import simulate_events, metrics
from scanlib import DAY

def to_tick_events(bars, ev, be_on=0.0, be_r=0.0, be_lock_r=0.0, trail_on=0.0, trail_start_r=0.0, trail_dist_r=0.0,
                   trail_lock=0.0, clear_tp_on_trail=0.0, max_hold_ms=2 * 86400000, ord_kind=1, mgmt_tick=0):
    ti = np.asarray(ev["trig_idx"], dtype=np.int64)
    n = len(ti)
    exit_ts = np.zeros(n, dtype=np.int64)
    ok = ev["exit_idx"] < bars.n
    exit_ts[ok] = bars.ts[ev["exit_idx"][ok]]
    exp_i = ev["expire_idx"]
    exp_ts = np.where(exp_i < bars.n, bars.ts[np.minimum(exp_i, bars.n - 1)], 0).astype(np.int64)
    ref = np.asarray(ev["trig"], dtype=np.float64)
    return dict(
        entry_ts=bars.ts[ti].astype(np.int64), side=np.asarray(ev["side"], dtype=np.int8),
        sl=np.asarray(ev["sl"], dtype=np.float64), tp=np.asarray(ev["tp"], dtype=np.float64),
        ref=ref, exit_ts=exit_ts, max_hold_ms=np.full(n, max_hold_ms, dtype=np.int64),
        be_on=np.full(n, be_on), be_r=np.full(n, be_r), trail_on=np.full(n, trail_on),
        trail_start_r=np.full(n, trail_start_r), trail_dist_r=np.full(n, trail_dist_r),
        clear_tp_on_trail=np.full(n, clear_tp_on_trail),
        trig=np.asarray(ev["trig"], dtype=np.float64), expire_ts=exp_ts,
        ord_kind=np.full(n, ord_kind, dtype=np.int8), be_lock_r=np.full(n, be_lock_r),
        mgmt_tick=np.full(n, mgmt_tick, dtype=np.int8), trail_lock=np.full(n, trail_lock),
    )

def tick_stop_eval(bars, ev, cost=None, **kw):
    te = to_tick_events(bars, ev, **kw)
    tr = simulate_events(te, bars.symbol, cost)
    return tr, metrics(tr)
