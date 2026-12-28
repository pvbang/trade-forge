"""Stop-entry (pending buy/sell stop) breakout evaluator on M5 path + trigger generators.

Pending buy stop triggers when Ask >= trigger; on M5 bid bars approximated with h >= trigger (cost added at end
covers spread). Fill at max(trigger, open) + slip for gap; SL checked before TP inside each bar.
"""
import os, sys
import numpy as np
from numba import njit
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))


@njit(cache=True)
def _stop_sim(trig_idx, side, trig, sl, tp, expire_idx, exit_idx, o, h, l, c, cost, slip):
    n = len(trig_idx)
    R = np.zeros(n)
    rsn = np.zeros(n, dtype=np.int8)  # 0 not filled, 1 TP, 2 SL, 3 TIME, 4 EXPIRED
    for k in range(n):
        i0 = trig_idx[k]
        ei = expire_idx[k]
        xi = exit_idx[k]
        if side[k] > 0:
            filled = False
            fe = 0.0
            for j in range(i0, min(ei, len(h))):
                if h[j] >= trig[k]:
                    fe = max(trig[k], o[j]) + slip
                    filled = True
                    # SL may be hit in the same bar after trigger (conservative)
                    if l[j] <= sl[k]:
                        R[k] = ((sl[k] - slip - fe) - cost[k]) / (fe - sl[k])
                        rsn[k] = 2
                        break
                    if h[j] >= tp[k]:
                        R[k] = ((tp[k] - fe) - cost[k]) / (fe - sl[k])
                        rsn[k] = 1
                        break
                    # continue next bars
                    for jj in range(j + 1, xi):
                        if l[jj] <= sl[k]:
                            R[k] = ((sl[k] - slip - fe) - cost[k]) / (fe - sl[k]); rsn[k] = 2; break
                        if h[jj] >= tp[k]:
                            R[k] = ((tp[k] - fe) - cost[k]) / (fe - sl[k]); rsn[k] = 1; break
                    else:
                        R[k] = ((c[xi - 1] - slip - fe) - cost[k]) / (fe - sl[k]); rsn[k] = 3
                    break
            if not filled:
                rsn[k] = 4
        else:
            filled = False
            fe = 0.0
            for j in range(i0, min(ei, len(l))):
                if l[j] <= trig[k]:
                    fe = min(trig[k], o[j]) - slip
                    filled = True
                    if h[j] >= sl[k]:
                        R[k] = ((fe - (sl[k] + slip)) - cost[k]) / (sl[k] - fe)
                        rsn[k] = 2
                        break
                    if l[j] <= tp[k]:
                        R[k] = ((fe - tp[k]) - cost[k]) / (sl[k] - fe)
                        rsn[k] = 1
                        break
                    for jj in range(j + 1, xi):
                        if h[jj] >= sl[k]:
                            R[k] = ((fe - (sl[k] + slip)) - cost[k]) / (sl[k] - fe); rsn[k] = 2; break
                        if l[jj] <= tp[k]:
                            R[k] = ((fe - tp[k]) - cost[k]) / (sl[k] - fe); rsn[k] = 1; break
                    else:
                        R[k] = ((fe - (c[xi - 1] + slip)) - cost[k]) / (sl[k] - fe); rsn[k] = 3
                    break
            if not filled:
                rsn[k] = 4
    return R, rsn


def eval_stops(bars, trig_idx, side, trig, sl, tp, expire_idx, exit_idx, cost=None):
    trig_idx = np.asarray(trig_idx, dtype=np.int64)
    side = np.asarray(side, dtype=np.int8)
    trig = np.asarray(trig, dtype=np.float64)
    sl = np.asarray(sl, dtype=np.float64)
    tp = np.asarray(tp, dtype=np.float64)
    expire_idx = np.asarray(expire_idx, dtype=np.int64)
    exit_idx = np.asarray(exit_idx, dtype=np.int64)
    if cost is None:
        c = bars.sp[trig_idx] + 0.10 + 0.07
    else:
        c = np.full(len(trig_idx), float(cost))
    ok = (trig_idx >= 0) & (trig_idx < bars.n) & (exit_idx > trig_idx) & (expire_idx > trig_idx)
    trig_idx, side, trig, sl, tp, expire_idx, exit_idx, c = (
        trig_idx[ok], side[ok], trig[ok], sl[ok], tp[ok], expire_idx[ok], exit_idx[ok], c[ok])
    R, rsn = _stop_sim(trig_idx, side, trig, sl, tp, expire_idx, exit_idx,
                       bars.o, bars.h, bars.l, bars.c, c, 0.05)
    return R, rsn


def stats_stop(R, rsn):
    f = rsn != 4
    Rf = R[f]
    if len(Rf) == 0:
        return dict(n=0)
    w = Rf[Rf > 0]; l = Rf[Rf < 0]
    pf = w.sum() / (-l.sum()) if l.sum() < 0 else float("inf")
    return dict(n=len(Rf), filled=len(Rf), total=len(R), wr=100 * len(w) / len(Rf), pf=pf, exp=Rf.mean(), net=Rf.sum(),
                avg_win=w.mean() if len(w) else 0, avg_loss=l.mean() if len(l) else 0,
                tp=int((rsn == 1).sum()), sl=int((rsn == 2).sum()), time=int((rsn == 3).sum()))


@njit(cache=True)
def _limit_sim(trig_idx, side, trig, sl, tp, expire_idx, exit_idx, o, h, l, c, cost, slip):
    """Pending limit orders. side>0 = buy limit (fills when l <= trig, fill=min(trig,o));
    side<0 = sell limit (fills when h >= trig, fill=max(trig,o)). No entry slippage; exit slip=slip."""
    n = len(trig_idx)
    R = np.zeros(n)
    rsn = np.zeros(n, dtype=np.int8)
    for k in range(n):
        i0 = trig_idx[k]
        ei = expire_idx[k]
        xi = exit_idx[k]
        filled = False
        fe = 0.0
        if side[k] > 0:
            for j in range(i0, min(ei, len(l))):
                if l[j] <= trig[k]:
                    fe = min(trig[k], o[j])
                    filled = True
                    if l[j] <= sl[k]:
                        R[k] = ((sl[k] - slip - fe) - cost[k]) / (fe - sl[k]); rsn[k] = 2; break
                    if h[j] >= tp[k]:
                        R[k] = ((tp[k] - fe) - cost[k]) / (fe - sl[k]); rsn[k] = 1; break
                    for jj in range(j + 1, xi):
                        if l[jj] <= sl[k]:
                            R[k] = ((sl[k] - slip - fe) - cost[k]) / (fe - sl[k]); rsn[k] = 2; break
                        if h[jj] >= tp[k]:
                            R[k] = ((tp[k] - fe) - cost[k]) / (fe - sl[k]); rsn[k] = 1; break
                    else:
                        R[k] = ((c[xi - 1] - slip - fe) - cost[k]) / (fe - sl[k]); rsn[k] = 3
                    break
            if not filled:
                rsn[k] = 4
        else:
            for j in range(i0, min(ei, len(h))):
                if h[j] >= trig[k]:
                    fe = max(trig[k], o[j])
                    filled = True
                    if h[j] >= sl[k]:
                        R[k] = ((fe - (sl[k] + slip)) - cost[k]) / (sl[k] - fe); rsn[k] = 2; break
                    if l[j] <= tp[k]:
                        R[k] = ((fe - tp[k]) - cost[k]) / (sl[k] - fe); rsn[k] = 1; break
                    for jj in range(j + 1, xi):
                        if h[jj] >= sl[k]:
                            R[k] = ((fe - (sl[k] + slip)) - cost[k]) / (sl[k] - fe); rsn[k] = 2; break
                        if l[jj] <= tp[k]:
                            R[k] = ((fe - tp[k]) - cost[k]) / (sl[k] - fe); rsn[k] = 1; break
                    else:
                        R[k] = ((fe - (c[xi - 1] + slip)) - cost[k]) / (sl[k] - fe); rsn[k] = 3
                    break
            if not filled:
                rsn[k] = 4
    return R, rsn


def eval_limits(bars, trig_idx, side, trig, sl, tp, expire_idx, exit_idx, cost=None):
    trig_idx = np.asarray(trig_idx, dtype=np.int64)
    side = np.asarray(side, dtype=np.int8)
    trig = np.asarray(trig, dtype=np.float64)
    sl = np.asarray(sl, dtype=np.float64)
    tp = np.asarray(tp, dtype=np.float64)
    expire_idx = np.asarray(expire_idx, dtype=np.int64)
    exit_idx = np.asarray(exit_idx, dtype=np.int64)
    if cost is None:
        c = bars.sp[trig_idx] + 0.07
    else:
        c = np.full(len(trig_idx), float(cost))
    ok = (trig_idx >= 0) & (trig_idx < bars.n) & (exit_idx > trig_idx) & (expire_idx > trig_idx)
    trig_idx, side, trig, sl, tp, expire_idx, exit_idx, c = (
        trig_idx[ok], side[ok], trig[ok], sl[ok], tp[ok], expire_idx[ok], exit_idx[ok], c[ok])
    R, rsn = _limit_sim(trig_idx, side, trig, sl, tp, expire_idx, exit_idx, bars.o, bars.h, bars.l, bars.c, c, 0.05)
    return R, rsn


@njit(cache=True)
def _limit_sim_mgmt(trig_idx, side, trig, sl, tp, expire_idx, exit_idx, o, h, l, c, cost, slip,
                    be_on, be_trig, be_lock, trail_on, trail_start, trail_dist):
    """Limit-entry M5-path sim with bar-close breakeven and chandelier trail in R units.
    MFE is updated from bars after entry; SL moved at each bar close (EA M5-bar-close parity approx)."""
    n = len(trig_idx)
    R = np.zeros(n)
    rsn = np.zeros(n, dtype=np.int8)
    for k in range(n):
        i0 = trig_idx[k]; ei = expire_idx[k]; xi = exit_idx[k]
        filled = False
        fe = 0.0
        s = side[k]
        entry_bar = -1
        if s > 0:
            for j in range(i0, min(ei, len(l))):
                if l[j] <= trig[k]:
                    fe = min(trig[k], o[j]); filled = True; entry_bar = j; break
        else:
            for j in range(i0, min(ei, len(h))):
                if h[j] >= trig[k]:
                    fe = max(trig[k], o[j]); filled = True; entry_bar = j; break
        if not filled:
            rsn[k] = 4
            continue
        risk = (fe - sl[k]) if s > 0 else (sl[k] - fe)
        if risk <= 0.0:
            rsn[k] = 4
            continue
        cur_sl = sl[k]
        mfe = fe
        be_done = False
        tr_active = False
        # entry bar: check SL/TP from the bar's remainder conservatively
        for j in range(entry_bar, xi):
            if j > entry_bar:
                # apply management from previous closed bar extremes (already updated mfe at end of prev bar)
                if be_on and not be_done:
                    reached = (mfe >= fe + be_trig * risk) if s > 0 else (mfe <= fe - be_trig * risk)
                    if reached:
                        cand = fe + (be_lock * risk if s > 0 else -be_lock * risk)
                        if s > 0 and cand > cur_sl: cur_sl = cand
                        if s < 0 and cand < cur_sl: cur_sl = cand
                        be_done = True
                if trail_on:
                    mfe_r = (mfe - fe) / risk * s
                    if mfe_r >= trail_start:
                        cand = (mfe - trail_dist * risk) if s > 0 else (mfe + trail_dist * risk)
                        if s > 0 and cand > cur_sl: cur_sl = cand
                        if s < 0 and cand < cur_sl: cur_sl = cand
                        # TP removed once trail active (like EA removeTpOnTrail when tp=0)
            if s > 0:
                if l[j] <= cur_sl:
                    R[k] = ((cur_sl - slip - fe) - cost[k]) / risk; rsn[k] = 2; break
                if h[j] >= tp[k]:
                    R[k] = ((tp[k] - fe) - cost[k]) / risk; rsn[k] = 1; break
                if j > entry_bar and h[j] > mfe: mfe = h[j]
                elif j == entry_bar and h[j] > mfe: mfe = h[j]
            else:
                if h[j] >= cur_sl:
                    R[k] = ((fe - (cur_sl + slip)) - cost[k]) / risk; rsn[k] = 2; break
                if l[j] <= tp[k]:
                    R[k] = ((fe - tp[k]) - cost[k]) / risk; rsn[k] = 1; break
                if j > entry_bar and l[j] < mfe: mfe = l[j]
                elif j == entry_bar and l[j] < mfe: mfe = l[j]
        else:
            if s > 0:
                R[k] = ((c[xi - 1] - slip - fe) - cost[k]) / risk
            else:
                R[k] = ((fe - (c[xi - 1] + slip)) - cost[k]) / risk
            rsn[k] = 3
    return R, rsn


def eval_limits_mgmt(bars, trig_idx, side, trig, sl, tp, expire_idx, exit_idx, cost=None,
                     be_on=False, be_trig=0.5, be_lock=0.0, trail_on=False, trail_start=0.5, trail_dist=0.5):
    trig_idx = np.asarray(trig_idx, dtype=np.int64)
    side = np.asarray(side, dtype=np.int8)
    trig = np.asarray(trig, dtype=np.float64)
    sl = np.asarray(sl, dtype=np.float64)
    tp = np.asarray(tp, dtype=np.float64)
    expire_idx = np.asarray(expire_idx, dtype=np.int64)
    exit_idx = np.asarray(exit_idx, dtype=np.int64)
    if cost is None:
        c = bars.sp[trig_idx] + 0.07
    else:
        c = np.full(len(trig_idx), float(cost))
    ok = (trig_idx >= 0) & (trig_idx < bars.n) & (exit_idx > trig_idx) & (expire_idx > trig_idx)
    R, rsn = _limit_sim_mgmt(trig_idx[ok], side[ok], trig[ok], sl[ok], tp[ok], expire_idx[ok], exit_idx[ok],
                             bars.o, bars.h, bars.l, bars.c, c[ok], 0.05,
                             be_on, be_trig, be_lock, trail_on, trail_start, trail_dist)
    return R[rsn != 4], rsn[rsn != 4]
