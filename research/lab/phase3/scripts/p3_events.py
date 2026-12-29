"""Helpers: build tick-simulator event dicts, run & report with per-year stats, fold stats."""
import os, sys, datetime as dt
import numpy as np
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "scripts"))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from simlib import simulate_events, metrics
import p3lib as L

DAY, HOUR, M5 = L.DAY, L.HOUR, L.M5


def mk_ev(entry_ts, side, sl, tp=None, exit_ts=None, max_hold_ms=DAY, trail_on=0.0,
          trail_start_r=0.0, trail_dist_r=0.0, trail_lock=0.0, clear_tp_on_trail=0.0,
          trig=None, expire_ts=None, ord_kind=0, mgmt_tick=0, be_on=0, be_r=0, be_lock=0,
          limit_buf=None, ref=None):
    entry_ts = np.asarray(entry_ts, dtype=np.int64)
    n = len(entry_ts)
    side = np.asarray(side, dtype=np.int8) * np.ones(n, dtype=np.int8)
    z = lambda v, d=0.0: (np.asarray(v, dtype=np.float64) * np.ones(n)) if not np.isscalar(v) else np.full(n, d if v is None else v)
    ev = dict(
        entry_ts=entry_ts, side=side,
        sl=np.asarray(sl, dtype=np.float64) * np.ones(n) if np.isscalar(sl) else np.asarray(sl, dtype=np.float64),
        tp=z(tp, 0.0),
        ref=z(ref, 0.0) if ref is not None else np.zeros(n),
        exit_ts=z(exit_ts, 0.0).astype(np.int64),
        max_hold_ms=np.full(n, int(max_hold_ms), dtype=np.int64) if np.isscalar(max_hold_ms) else np.asarray(max_hold_ms, dtype=np.int64),
        be_on=z(be_on), be_r=z(be_r), be_lock_r=z(be_lock),
        trail_on=z(trail_on), trail_start_r=z(trail_start_r), trail_dist_r=z(trail_dist_r),
        trail_lock=z(trail_lock), clear_tp_on_trail=z(clear_tp_on_trail),
        trig=z(trig, 0.0), expire_ts=z(expire_ts, 0.0).astype(np.int64),
        ord_kind=np.full(n, int(ord_kind), dtype=np.int8),
        mgmt_tick=np.full(n, int(mgmt_tick), dtype=np.int8),
    )
    if limit_buf is not None:
        ev["limit_buf"] = z(limit_buf, 0.0)
    return ev


def sim(ev, symbol, cost=None):
    c = dict(L.COST[symbol])
    if cost:
        c.update(cost)
    return simulate_events(ev, symbol, cost=c)


def fmt_stats(name, tr, days=None, show_years=True):
    if not tr:
        return f"{name:46s} n=0"
    R = np.array([t["R"] for t in tr]); w = R[R > 0]; l = R[R <= 0]
    pf = w.sum() / max(-l.sum(), 1e-9)
    m = metrics(tr)
    yrs = np.array([dt.datetime.fromtimestamp(t["entry_ts"] / 1000, dt.timezone.utc).year for t in tr])
    s = f"{name:46s} n={len(R):4d} WR={100*len(w)/len(R):5.1f}% PF={pf:4.2f} expR={R.mean():+.3f} netR={R.sum():+7.1f} mddR={m['max_dd_r']:5.1f} CL={m['max_cl']:2d} avgn={np.mean([t['nights'] for t in tr]):.2f}"
    if days:
        s += f" tpd={len(R)/days:.2f}"
    if show_years:
        yt = []
        for y in range(2021, 2027):
            mk = yrs == y
            if mk.sum() == 0: continue
            rr = R[mk]; ww = rr[rr > 0]; ll = rr[rr <= 0]
            yt.append(f"{y}:{int(mk.sum())}t/{100*len(ww)/len(rr):.0f}%/{ww.sum()/max(-ll.sum(),1e-9):.2f}/{rr.sum():+.1f}")
        s += " | " + " ".join(yt)
    return s


def folds():
    out = []
    for k in range(8):
        y = 2023 + k // 2; sm = 1 if k % 2 == 0 else 7
        ey, em = (y, 7) if sm == 1 else (y + 1, 1)
        lo = int(dt.datetime(y, sm, 1, tzinfo=dt.timezone.utc).timestamp() * 1000)
        hi = int(dt.datetime(ey, em, 1, tzinfo=dt.timezone.utc).timestamp() * 1000)
        out.append((lo, hi, f"{y}H{1 if sm == 1 else 2}"))
    return out


def fold_stats(tr):
    out = []
    for lo, hi, lab in folds():
        sub = [t for t in tr if lo <= t["entry_ts"] < hi]
        out.append((lab, sub))
    return out


def simulate_pair_safe(ev, symbol, cost=None):
    """Direction-flip placebo preserving bracket distances; TP=0 stays no-TP (mirroring 0 would create a phantom TP)."""
    from simlib import simulate_events
    n = len(ev["entry_ts"])
    R0 = np.zeros(n); R1 = np.zeros(n)
    for t in simulate_events(ev, symbol, cost=cost): R0[t["idx"]] = t["R"]
    evm = {k: np.array(v, copy=True) for k, v in ev.items()}
    ref = np.asarray(ev.get("ref", np.zeros(n)), dtype=float)
    evm["side"] = -np.asarray(ev["side"], dtype=np.int8)
    evm["sl"] = 2.0 * ref - np.asarray(ev["sl"], dtype=float)
    tp0 = np.asarray(ev["tp"], dtype=float)
    evm["tp"] = np.where(tp0 > 0, 2.0 * ref - tp0, 0.0)
    for t in simulate_events(evm, symbol, cost=cost): R1[t["idx"]] = t["R"]
    return R0, R1
