"""Pillar 4: tick-exact multi-leg management simulator — winner pyramiding (adds), split entry, partial scale-out."""
import os, sys
import numpy as np
from numba import njit
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p4lib import L, DAY, HOUR, M5, COST
from simlib import load_ticks, _dst_table


@njit(cache=True)
def _nights_between(t0, t1, dst, triple):
    if t1 <= t0:
        return 0
    d0 = t0 // 86400000
    d1 = t1 // 86400000
    n = 0
    # iterate days from d0 possibly crossing boundary in d0
    d = d0
    # boundary in day d: hour 21 if dst else 22 UTC
    hb = 21 if (d >= 0 and d < len(dst) and dst[d] > 0) else 22
    b = d * 86400000 + hb * 3600000
    if b <= t0:
        d += 1
    cnt = 0
    while d <= d1 + 1:
        hb = 21 if (d >= 0 and d < len(dst) and dst[d] > 0) else 22
        b = d * 86400000 + hb * 3600000
        if b > t1:
            break
        if b > t0:
            if triple and ((d + 3) % 7) == 2:
                cnt += 3
            else:
                cnt += 1
        d += 1
        if d > d1 + 2:
            break
    return cnt


@njit(cache=True)
def _run_one(i0, side, sl, tp, trig, expire_ts, exit_ts, max_hold_ms, ts, bid, ask,
             add1, add2, size2, size3, partial_frac, partial_r,
             split_on, split_frac, split_off_r, split_valid_ms,
             slip_entry, slip_exit, comm_rt, swap_night, dst, triple, nslots):
    n = len(ts)
    if i0 >= n:
        return 0.0, -1, -1
    # pending stop entry support
    e1 = 0.0
    if trig > 0.0:
        j = i0
        lim_t = expire_ts if expire_ts > 0 else 1e18
        found = -1
        while j < n and ts[j] <= lim_t:
            if side > 0 and ask[j] >= trig:
                e1 = (trig if trig > ask[j] else ask[j]) + slip_entry
                found = j; break
            if side < 0 and bid[j] <= trig:
                e1 = (trig if trig < bid[j] else bid[j]) - slip_entry
                found = j; break
            j += 1
        if found < 0:
            return 0.0, -1, -1
        i0 = found
    else:
        if side > 0:
            e1 = ask[i0] + slip_entry
        else:
            e1 = bid[i0] - slip_entry
    ets = ts[i0]
    # leg arrays: entry, sl, tp, size, entry_ts, active, reason
    lent = np.zeros(4); lsl = np.zeros(4); ltp = np.zeros(4); lsz = np.zeros(4)
    lts = np.zeros(4); lact = np.zeros(4, dtype=np.int8); lpart = np.zeros(4)
    risk = (e1 - sl) if side > 0 else (sl - e1)
    if risk <= 0.0:
        return 0.0, -1, -1
    s1 = split_frac if split_on else 1.0
    lent[0] = e1; lsl[0] = sl; ltp[0] = tp; lsz[0] = s1; lts[0] = ets; lact[0] = 1
    nleg = 1
    # split pending
    sp_active = False; sp_px = 0.0; sp_sz = 0.0; sp_exp = 0
    if split_on and split_frac < 1.0:
        sp_active = True
        sp_px = e1 - side * split_off_r * risk
        sp_sz = 1.0 - split_frac
        sp_exp = ets + split_valid_ms
    added2 = False; added3 = False
    part_done = False
    total_pnl = 0.0
    rem_exit_reason = 2  # time
    last_exit_ts = ts[i0]
    for i in range(i0, n):
        t = ts[i]
        b = bid[i]; a = ask[i]
        fav = b if side > 0 else a
        # split fill: buy limit below market fills when ask <= sp_px (long) ; sell limit above market fills when bid >= sp_px
        if sp_active:
            if t > sp_exp:
                sp_active = False
            else:
                if side > 0 and a <= sp_px:
                    lent[nleg] = sp_px; lsl[nleg] = sl; ltp[nleg] = tp; lsz[nleg] = sp_sz; lts[nleg] = t; lact[nleg] = 1
                    nleg += 1; sp_active = False
                elif side < 0 and b >= sp_px:
                    lent[nleg] = sp_px; lsl[nleg] = sl; ltp[nleg] = tp; lsz[nleg] = sp_sz; lts[nleg] = t; lact[nleg] = 1
                    nleg += 1; sp_active = False
        # pyramiding adds (use favourable price)
        if add1 > 0.0 and not added2 and side * (fav - e1) >= add1 * risk:
            # move initial leg SL to BE
            if side > 0:
                if lsl[0] < e1: lsl[0] = e1
            else:
                if lsl[0] > e1: lsl[0] = e1
            entry2 = (a + slip_entry) if side > 0 else (b - slip_entry)
            lent[nleg] = entry2; lsl[nleg] = e1; ltp[nleg] = tp; lsz[nleg] = size2; lts[nleg] = t; lact[nleg] = 1
            nleg += 1
            added2 = True
        if add2 > 0.0 and not added3 and side * (fav - e1) >= add2 * risk:
            lockpx = e1 + side * (add2 - 1.0) * risk
            if side > 0:
                if lsl[0] < lockpx: lsl[0] = lockpx
                if lsl[1] < e1: lsl[1] = e1
                l3sl = e1 + add1 * risk
            else:
                if lsl[0] > lockpx: lsl[0] = lockpx
                if lsl[1] > e1: lsl[1] = e1
                l3sl = e1 - add1 * risk
            entry3 = (a + slip_entry) if side > 0 else (b - slip_entry)
            lent[nleg] = entry3; lsl[nleg] = l3sl; ltp[nleg] = tp; lsz[nleg] = size3; lts[nleg] = t; lact[nleg] = 1
            nleg += 1
            added3 = True
        # partial scale-out on leg 0
        if partial_frac > 0.0 and not part_done:
            ptgt = e1 + side * partial_r * risk
            if (side > 0 and b >= ptgt) or (side < 0 and a <= ptgt):
                frac = partial_frac
                if frac > lsz[0]: frac = lsz[0]
                total_pnl += frac * ((ptgt - e1) * side - comm_rt)
                lsz[0] -= frac
                if lsz[0] <= 1e-9: lact[0] = 0
                # move remaining leg0 SL to BE
                if side > 0:
                    if lsl[0] < e1: lsl[0] = e1
                else:
                    if lsl[0] > e1: lsl[0] = e1
                part_done = True
        # exits: SL before TP per leg
        all_done = True
        for k in range(nleg):
            if lact[k] == 0:
                continue
            if side > 0:
                if b <= lsl[k]:
                    px = lsl[k] - slip_exit
                    total_pnl += lsz[k] * ((px - lent[k]) - comm_rt) - lsz[k] * swap_night * _nights_between(int(lts[k]), int(t), dst, triple)
                    lact[k] = 0
                elif ltp[k] > 0.0 and b >= ltp[k]:
                    total_pnl += lsz[k] * ((ltp[k] - lent[k]) - comm_rt) - lsz[k] * swap_night * _nights_between(int(lts[k]), int(t), dst, triple)
                    lact[k] = 0
            else:
                if a >= lsl[k]:
                    px = lsl[k] + slip_exit
                    total_pnl += lsz[k] * ((lent[k] - px) - comm_rt) - lsz[k] * swap_night * _nights_between(int(lts[k]), int(t), dst, triple)
                    lact[k] = 0
                elif ltp[k] > 0.0 and a <= ltp[k]:
                    total_pnl += lsz[k] * ((lent[k] - ltp[k]) - comm_rt) - lsz[k] * swap_night * _nights_between(int(lts[k]), int(t), dst, triple)
                    lact[k] = 0
            if lact[k] != 0:
                all_done = False
        if all_done:
            # also check pending split expiry/leg0 partial already closed; if split pending still active and leg0 closed? just end
            last_exit_ts = t
            return total_pnl / risk, 0, last_exit_ts
        # time exit (after SL/TP checks on tick)
        if t >= exit_ts and exit_ts > 0:
            for k in range(nleg):
                if lact[k] == 0: continue
                px = (b - slip_exit) if side > 0 else (a + slip_exit)
                total_pnl += lsz[k] * (((px - lent[k]) * side) - comm_rt) - lsz[k] * swap_night * _nights_between(int(lts[k]), int(t), dst, triple)
                lact[k] = 0
            return total_pnl / risk, 2, t
        if t - ets >= max_hold_ms:
            for k in range(nleg):
                if lact[k] == 0: continue
                px = (b - slip_exit) if side > 0 else (a + slip_exit)
                total_pnl += lsz[k] * (((px - lent[k]) * side) - comm_rt) - lsz[k] * swap_night * _nights_between(int(lts[k]), int(t), dst, triple)
                lact[k] = 0
            return total_pnl / risk, 2, t
    return total_pnl / risk, 3, ts[n - 1]


def simulate_managed(ev, symbol, add1=0.0, add2=0.0, size2=0.5, size3=0.5, partial_frac=0.0, partial_r=1.0,
                     split_on=False, split_frac=0.5, split_off_r=0.5, split_valid_ms=4 * HOUR,
                     cost=None, fixed_risk_from_ref=True):
    """Apply multi-leg management to base signal events ev (mk_ev dict with market entries).
    Returns list of trade dicts with R = total PnL / initial risk."""
    c = dict(COST[symbol]); c.update(cost or {})
    dst = _dst_table()
    n = len(ev["entry_ts"])
    order = np.argsort(ev["entry_ts"], kind="stable")
    E = {k: np.asarray(v)[order] for k, v in ev.items()}
    side_all = E["side"].astype(np.int8)
    entry_all = E["entry_ts"].astype(np.int64)
    sl_all = E["sl"].astype(np.float64)
    tp_all = E["tp"].astype(np.float64)
    ex_all = E["exit_ts"].astype(np.int64)
    mh_all = E["max_hold_ms"].astype(np.int64)
    trig_all = np.asarray(E.get("trig", np.zeros(n)), dtype=np.float64)
    exp_all = np.asarray(E.get("expire_ts", np.zeros(n)), dtype=np.int64)
    import datetime as dt
    yrs = np.array([dt.datetime.fromtimestamp(t / 1000, dt.timezone.utc).year for t in entry_all])
    res = np.zeros((n, 3))  # R, reason, exit_ts
    for yr in np.unique(yrs):
        idx = np.flatnonzero(yrs == yr)
        tk = load_ticks(symbol, int(yr))
        if tk is None: continue
        ts = tk["ts"].astype(np.int64); bid = tk["bid"].astype(np.float64); ask = tk["ask"].astype(np.float64)
        for k in idx:
            i0 = np.searchsorted(ts, entry_all[k], side="left")
            if i0 >= len(ts):
                res[k, 0] = 0.0; res[k, 1] = -1; continue
            r, rsn, xt = _run_one(i0, side_all[k], sl_all[k], tp_all[k], trig_all[k], exp_all[k], ex_all[k], mh_all[k], ts, bid, ask,
                                  float(add1), float(add2), float(size2), float(size3), float(partial_frac), float(partial_r),
                                  bool(split_on), float(split_frac), float(split_off_r), int(split_valid_ms),
                                  c["slip_entry"], c["slip_exit"], c["comm_round_turn"], c["swap_night"], dst,
                                  float(c.get("triple_swap", 0)), 4)
            res[k, 0] = r; res[k, 1] = rsn; res[k, 2] = xt
    out = []
    for k in range(n):
        if res[k, 1] < 0: continue
        out.append(dict(entry_ts=int(entry_all[k]), exit_ts=int(res[k, 2]), side=int(side_all[k]),
                        R=float(res[k, 0]), reason=int(res[k, 1]), idx=int(order[k])))
    return out
