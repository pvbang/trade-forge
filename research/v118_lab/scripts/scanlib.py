"""Fast M5-path screening library (vectorized signals + Numba bracket evaluator).

Used for screening many hypotheses quickly on In-Sample bars; finalists are then
re-verified with the tick-level simulator in simlib.py (MT5 fill semantics).
Screening approximates execution: entry at next M5 bar open (bid), full round-trip
cost (spread + slippage + commission) subtracted in USD, SL checked before TP inside
each M5 bar (conservative), time/session exit at bar close.
"""
import os
import sys
import datetime as dt
import numpy as np
from numba import njit

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from simlib import load_bars, ROOT

DAY = 86_400_000
HOUR = 3_600_000
M5 = 300_000


class Bars:
    def __init__(self, symbol="XAUUSD"):
        self.symbol = symbol
        b = load_bars(symbol, "M5")
        self.ts = b["ts"].astype(np.int64)
        self.o = b["o"].astype(np.float64)
        self.h = b["h"].astype(np.float64)
        self.l = b["l"].astype(np.float64)
        self.c = b["c"].astype(np.float64)
        self.sp = b["avg_spread"].astype(np.float64)
        self.n = len(self.ts)
        self.hour = ((self.ts % DAY) // HOUR).astype(np.int32)
        self.day = (self.ts // DAY).astype(np.int64)
        self.up = (self.ts // DAY) * DAY + ((self.ts % DAY) // 1000) * 1000  # placeholder
        self.close_ts = self.ts + M5
        # day index (dense, 0..D-1) and first bar index of each day
        uniq, inv = np.unique(self.day, return_inverse=True)
        self.day_id = inv.astype(np.int32)
        first = np.searchsorted(self.day_id, np.arange(len(uniq)), side="left")
        last = np.searchsorted(self.day_id, np.arange(len(uniq)), side="right") - 1
        self.day_first = first
        self.day_last = last
        # per-bar: index of first bar of its day, last bar of its day
        self.bar_day_first = first[inv]
        self.bar_day_last = last[inv]
        self.vcum = (np.arange(self.n) - self.bar_day_first + 1).astype(np.int32)
        self.ndays = len(uniq)
        self.uniq_day = uniq
        # EMA50/200 H1 equivalents resampled from M5 close (approx H1 by 12 bars)
        self.ema20 = ema(self.c, 20)
        self.ema50 = ema(self.c, 50)
        self.ema200 = ema(self.c, 200)
        self.atr14 = atr_sma(self.h, self.l, self.c, 14)
        self.atr48 = atr_sma(self.h, self.l, self.c, 48)
        # M15 ATR14 and H1 ATR14 mapped onto M5 bars (last closed HTF bar at bar open)
        def _map_atr(tf, T, n=14):
            hb = load_bars(symbol, tf)
            a = atr_sma(hb["h"].astype(np.float64), hb["l"].astype(np.float64), hb["c"].astype(np.float64), n)
            close_ts = hb["ts"].astype(np.int64) + T
            j = np.searchsorted(close_ts, self.ts + M5, side="right") - 1
            out = np.full(self.n, np.nan)
            ok = (j >= 0) & (j < len(a))
            out[ok] = a[j[ok]]
            return np.nan_to_num(out, nan=0.0)
        self.atr15 = _map_atr("M15", 15 * 60000)
        self.atr_h1 = _map_atr("H1", HOUR)
        self._atrmap = {"m5": self.atr14, "m5s": self.atr48, "m15": self.atr15, "h1": self.atr_h1}
        # bar is the last M5 bar of an M15 / M30 / H1 bucket (bucket close)
        self.is_m15_close = ((self.ts % 900000) == 600000)
        self.is_m30_close = ((self.ts % 1800000) == 1500000)
        self.is_h1_close = ((self.ts % HOUR) == 3000000)
        # daily cumulative VWAP & sigma (from day start)
        self.vwap = np.empty(self.n)
        self.vstd = np.empty(self.n)
        tp = (self.h + self.l + self.c) / 3.0
        for d in range(self.ndays):
            a, e = first[d], last[d] + 1
            cs = np.cumsum(tp[a:e])
            k = np.arange(1, e - a + 1)
            vw = cs / k
            sq = np.cumsum((tp[a:e] - vw) ** 2)
            self.vwap[a:e] = vw
            self.vstd[a:e] = np.sqrt(np.maximum(sq / k, 1e-12))
        # daily open/close/high/low arrays
        self.dopen = self.o[first]
        self.dclose = self.c[last]
        self.dhigh = np.maximum.reduceat(self.h, first)
        self.dlow = np.minimum.reduceat(self.l, first)
        # previous day high/low per day
        self.pdh = np.concatenate(([np.nan], self.dhigh[:-1]))
        self.pdl = np.concatenate(([np.nan], self.dlow[:-1]))
        self.bar_pdh = self.pdh[inv]
        self.bar_pdl = self.pdl[inv]
        self.bar_dopen = self.dopen[inv]
        # H1 / H4 EMA50/200 trend state as seen at each M5 bar (last closed HTF bar)
        for tf, T, attr in (("H1", HOUR, "h1_trend"), ("H4", 4 * HOUR, "h4_trend"), ("M15", 15 * 60000, "m15_trend")):
            try:
                hb = load_bars(symbol, tf)
            except Exception:
                setattr(self, attr, np.zeros(self.n, dtype=np.int8))
                continue
            e50 = ema(hb["c"].astype(np.float64), 50)
            e200 = ema(hb["c"].astype(np.float64), 200)
            tr = np.sign(e50 - e200).astype(np.int8)
            close_ts = hb["ts"].astype(np.int64) + T
            j = np.searchsorted(close_ts, self.ts + M5, side="right") - 1
            arr = np.zeros(self.n, dtype=np.int8)
            ok = j >= 0
            arr[ok] = tr[j[ok]]
            setattr(self, attr, arr)


def ema(x, n):
    a = 2.0 / (n + 1.0)
    y = np.empty_like(x)
    y[0] = x[0]
    for i in range(1, len(x)):
        y[i] = a * x[i] + (1 - a) * y[i - 1]
    return y


def atr_sma(h, l, c, n):
    pc = np.concatenate(([c[0]], c[:-1]))
    tr = np.maximum(h - l, np.maximum(np.abs(h - pc), np.abs(l - pc)))
    cs = np.cumsum(np.concatenate(([0.0], tr)))
    out = np.empty_like(tr)
    out[: n] = np.nan
    out[n:] = (cs[n + 1:] - cs[1:len(tr) - n + 1]) / n
    return out


@njit(cache=True)
def _sim(sig, side, entry, sl, tp, exit_i, hi, lo, cl, cost, slip):
    """M5 bracket sim. entry/sl/tp in price; exits checked on bid hi/lo from bar sig+1.
    Returns R (0 if invalid/skipped)."""
    n = len(sig)
    R = np.zeros(n)
    rsn = np.zeros(n, dtype=np.int8)  # 1 TP, 2 SL, 3 TIME
    for k in range(n):
        i0 = sig[k] + 1
        xi = exit_i[k]
        if i0 >= exit_i[k] or xi > len(hi):
            continue
        e = entry[k]
        risk = (e - sl[k]) if side[k] > 0 else (sl[k] - e)
        if risk <= 0.0:
            continue
        ex = 0.0
        reason = 0
        if side[k] > 0:
            for j in range(i0, xi):
                if lo[j] <= sl[k]:
                    ex = sl[k] - slip
                    reason = 2
                    break
                if hi[j] >= tp[k]:
                    ex = tp[k]
                    reason = 1
                    break
            if reason == 0:
                ex = cl[xi - 1] - slip
                reason = 3
            pnl = (ex - e) - cost[k]
        else:
            for j in range(i0, xi):
                if hi[j] >= sl[k]:
                    ex = sl[k] + slip
                    reason = 2
                    break
                if lo[j] <= tp[k]:
                    ex = tp[k]
                    reason = 1
                    break
            if reason == 0:
                ex = cl[xi - 1] + slip
                reason = 3
            pnl = (e - ex) - cost[k]
        R[k] = pnl / risk
        rsn[k] = reason
    return R, rsn


def eval_m5(bars, sig, side, sl, tp, exit_i, cost=None):
    """Evaluate signals. If cost None: per-signal cost = avg_spread + slip*2 + comm."""
    sig = np.asarray(sig, dtype=np.int64)
    side = np.asarray(side, dtype=np.int8)
    sl = np.asarray(sl, dtype=np.float64)
    tp = np.asarray(tp, dtype=np.float64)
    exit_i = np.asarray(exit_i, dtype=np.int64)
    # entry at next bar open (skip bars with invalid next open)
    ok = (sig + 1 < bars.n) & (exit_i > sig + 1)
    sig, side, sl, tp, exit_i = sig[ok], side[ok], sl[ok], tp[ok], exit_i[ok]
    if len(sig) == 0:
        return np.zeros(0), np.zeros(0, dtype=np.int8)
    ent = bars.o[sig + 1]
    if cost is None:
        sp = bars.sp[sig]
        c_arr = sp + 0.10 + 0.07  # slip entry+exit 0.05 each + comm 0.07 (per oz USD)
        c_arr = np.minimum(c_arr, 0.8)
    else:
        c_arr = np.full(len(sig), float(cost))
    R, rsn = _sim(sig, side, ent, sl, tp, exit_i, bars.h, bars.l, bars.c, c_arr, 0.05)
    return R, rsn


def stats(R, days=None):
    R = np.asarray(R)
    R = R[R != 0] if False else R
    if len(R) == 0:
        return dict(n=0)
    w = R[R > 0]; l = R[R < 0]
    pf = w.sum() / (-l.sum()) if l.sum() < 0 else float("inf")
    return dict(n=len(R), wr=100 * len(w) / len(R), pf=pf, exp=R.mean(), net=R.sum(),
                avg_win=w.mean() if len(w) else 0, avg_loss=l.mean() if len(l) else 0)


def horizon_idx(bars, sig, max_min, exit_hour_utc=None):
    """Exit index = first bar at/after sig+max_min/5 bars, optionally capped at exit_hour UTC same day."""
    sig = np.asarray(sig, dtype=np.int64)
    xi = sig + int(max_min // 5)
    if exit_hour_utc is not None:
        # first bar of next day or hour >= exit_hour
        out = np.empty_like(sig)
        for k, i in enumerate(sig):
            dlast = bars.bar_day_last[i]
            # find first j in (i, dlast] with hour >= exit_hour
            j = max(xi[k], i + 1)
            cand = i + 1
            # search linearly from i+1 for hour >= exit_hour (bounded by day)
            hit = dlast + 1
            for jj in range(i + 1, min(dlast, i + 1 + 400) + 1):
                if bars.hour[jj] >= exit_hour_utc:
                    hit = jj
                    break
            out[k] = min(max(i + 3, xi[k]), hit)
        xi = out
    else:
        xi = np.minimum(xi, bars.n)
    return xi


def fmt(name, s, extra=""):
    if s.get("n", 0) == 0:
        return f"{name:44s} n=0"
    return (f"{name:44s} n={s['n']:5d} WR={s['wr']:5.1f}% PF={s['pf']:4.2f} expR={s['exp']:+.3f} "
            f"netR={s['net']:+8.1f} {extra}")
