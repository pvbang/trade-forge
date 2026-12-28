"""Stop-entry (pending stop order) breakout hypotheses on M5 bars, IS evaluation helpers."""
import os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from scanlib import Bars, atr_sma, ema, DAY, HOUR
from stoplib import eval_stops, stats_stop

M5 = 300000


def ms(s):
    import datetime as dt
    return int(dt.datetime.fromisoformat(s).replace(tzinfo=dt.timezone.utc).timestamp() * 1000)


def exit_indices(bars, trig_idx, hold_min, exit_hour):
    """exit bar (exclusive) = min(bar at trig + hold, first bar at hour>=exit_hour same day, next day start)."""
    trig_idx = np.asarray(trig_idx, dtype=np.int64)
    out = np.empty(len(trig_idx), dtype=np.int64)
    for k, i in enumerate(trig_idx):
        j = min(bars.n, i + max(1, hold_min // 5))
        if exit_hour is not None and exit_hour >= 0:
            day0 = bars.day[i] * DAY
            jh = np.searchsorted(bars.ts, day0 + exit_hour * HOUR, side="left")
            if jh > i and jh < j:
                j = jh
        dn = np.searchsorted(bars.day, bars.day[i] + 1, side="left")
        if j > dn and dn > i:
            j = dn
        if j <= i:
            j = i + 1
        out[k] = min(j, bars.n)
    return out


def make_events_stop(bars, trig_idx, side, trig, sl, tp, expire_idx, hold_min, exit_hour):
    trig_idx = np.asarray(trig_idx, dtype=np.int64)
    ex = exit_indices(bars, trig_idx, hold_min, exit_hour)
    exp = np.minimum(np.asarray(expire_idx, dtype=np.int64), ex)
    return dict(trig_idx=trig_idx, side=np.asarray(side, dtype=np.int8), trig=np.asarray(trig, dtype=np.float64),
                sl=np.asarray(sl, dtype=np.float64), tp=np.asarray(tp, dtype=np.float64), expire_idx=exp, exit_idx=ex)


def eval_events_stop(bars, ev, cost=None):
    R, rsn = eval_stops(bars, ev["trig_idx"], ev["side"], ev["trig"], ev["sl"], ev["tp"], ev["expire_idx"], ev["exit_idx"], cost)
    return R, rsn, stats_stop(R, rsn)


def slice_ev(ev, lo, hi):
    t = bars_ts_cache
    return ev


# ---------------------------------------------------------------- triggers
def h1_pivot_stop(bars, lb=1, offset_atr=0.05, sl_atr=0.6, tp_r=3.0, expire_h=4, exit_hour=21,
                  hold_min=1200, atr_src="m15", h0=0, h1=24, confirm_delay=1):
    """Confirmed H1 fractal pivots -> pending buy stop at pivot high + offset*ATR, sell stop at pivot low - offset.
    Order active from the confirmation H1 close for expire_h hours. SL = level -/+ sl_atr*ATR from trigger."""
    from simlib import load_bars
    h1b = load_bars(bars.symbol, "H1")
    ht = h1b["ts"].astype(np.int64); hh = h1b["h"].astype(np.float64); hl = h1b["l"].astype(np.float64)
    atr = bars._atrmap.get(atr_src, bars.atr15)
    nh = len(ht)
    trig_idx, side, trig, sl, tp, exp = [], [], [], [], [], []
    for i in range(lb, nh - lb):
        confirm_bar = i + lb + confirm_delay - 1
        if confirm_bar >= nh:
            continue
        # time when confirmation H1 bar closes = start + HOUR
        conf_close_ts = ht[confirm_bar] + HOUR
        j0 = np.searchsorted(bars.ts, conf_close_ts, side="left")
        if j0 >= bars.n:
            continue
        hr = bars.hour[j0]
        if not (h0 <= hr < h1):
            continue
        a = atr[j0]
        if a <= 0:
            continue
        exp_i = j0 + int(expire_h * 12)
        # pivot high
        if hh[i] == hh[i - lb:i + lb + 1].max():
            lvl = hh[i]
            trg = lvl + offset_atr * a
            slp = lvl - sl_atr * a
            risk = trg - slp
            if risk > 0:
                trig_idx.append(j0); side.append(1); trig.append(trg); sl.append(slp); tp.append(trg + tp_r * risk); exp.append(exp_i)
        if hl[i] == hl[i - lb:i + lb + 1].min():
            lvl = hl[i]
            trg = lvl - offset_atr * a
            slp = lvl + sl_atr * a
            risk = slp - trg
            if risk > 0:
                trig_idx.append(j0); side.append(-1); trig.append(trg); sl.append(slp); tp.append(trg - tp_r * risk); exp.append(exp_i)
    return make_events_stop(bars, trig_idx, side, trig, sl, tp, exp, hold_min, exit_hour)


def orb_stop(bars, sess_hour=7, sess_min=0, or_bars=3, offset_atr=0.05, sl_mode="opp", sl_atr=0.5,
             sl_frac=1.0, tp_r=2.0, expire_bars=36, exit_hour=16, hold_min=1200, atr_src="m15",
             direction="both", trend_mode="none"):
    """Opening range (first or_bars M5 bars starting at sess_hour:sess_min) -> pending stops at OR high/low
    +/- offset*ATR; SL = opposite OR side (or mid/fraction), TP = tp_r*R; expire after expire_bars."""
    atr = bars._atrmap.get(atr_src, bars.atr15)
    trig_idx, side, trig, sl, tp, exp = [], [], [], [], [], []
    for d in range(bars.ndays):
        a, e = bars.day_first[d], bars.day_last[d] + 1
        target = bars.uniq_day[d] * DAY + sess_hour * HOUR + sess_min * 60000
        j = np.searchsorted(bars.ts[a:e], target, side="left") + a
        if j + or_bars + 2 >= e:
            continue
        oh = bars.h[j:j + or_bars].max(); ol = bars.l[j:j + or_bars].min()
        j0 = j + or_bars
        ai = atr[j0]
        if ai <= 0 or oh <= ol:
            continue
        exp_i = min(j0 + expire_bars, e)
        for s in (+1, -1):
            if direction == "long" and s < 0:
                continue
            if direction == "short" and s > 0:
                continue
            if trend_mode == "with":
                if s > 0 and bars.h1_trend[j0] < 0:
                    continue
                if s < 0 and bars.h1_trend[j0] > 0:
                    continue
            if s > 0:
                trg = oh + offset_atr * ai
                if sl_mode == "opp":
                    slp = ol - sl_atr * ai
                elif sl_mode == "mid":
                    slp = (oh + ol) / 2
                else:
                    slp = trg - sl_frac * (oh - ol)
                risk = trg - slp
                if risk <= 0:
                    continue
                trig_idx.append(j0); side.append(1); trig.append(trg); sl.append(slp); tp.append(trg + tp_r * risk); exp.append(exp_i)
            else:
                trg = ol - offset_atr * ai
                if sl_mode == "opp":
                    slp = oh + sl_atr * ai
                elif sl_mode == "mid":
                    slp = (oh + ol) / 2
                else:
                    slp = trg + sl_frac * (oh - ol)
                risk = slp - trg
                if risk <= 0:
                    continue
                trig_idx.append(j0); side.append(-1); trig.append(trg); sl.append(slp); tp.append(trg - tp_r * risk); exp.append(exp_i)
    return make_events_stop(bars, trig_idx, side, trig, sl, tp, exp, hold_min, exit_hour)


def box_stop(bars, n_bars=6, range_atr_max=1.5, offset_atr=0.05, sl_mode="opp", sl_atr=0.4,
             tp_r=2.0, expire_bars=24, exit_hour=21, hold_min=1200, h0=7, h1=18,
             atr_src="m15", cooldown_bars=12, direction="both", trend_mode="none", lookback_scan=None):
    """Compression box of n_bars M5 bars (range <= range_atr_max*ATR) -> pending stops at box high/low."""
    atr = bars._atrmap.get(atr_src, bars.atr15)
    trig_idx, side, trig, sl, tp, exp = [], [], [], [], [], []
    last_sig = -10**9
    start = max(n_bars, lookback_scan or 0)
    for i in range(start, bars.n - 2):
        if not (h0 <= bars.hour[i] < h1):
            continue
        if i - last_sig < cooldown_bars:
            continue
        a = atr[i]
        if a <= 0:
            continue
        hi = bars.h[i - n_bars + 1:i + 1].max(); lo = bars.l[i - n_bars + 1:i + 1].min()
        if hi - lo > range_atr_max * a:
            continue
        j0 = i + 1
        exp_i = min(j0 + expire_bars, bars.n)
        any_ = False
        for s in (+1, -1):
            if direction == "long" and s < 0: continue
            if direction == "short" and s > 0: continue
            if trend_mode == "with":
                if s > 0 and bars.h1_trend[i] < 0: continue
                if s < 0 and bars.h1_trend[i] > 0: continue
            if s > 0:
                trg = hi + offset_atr * a
                slp = (lo - sl_atr * a) if sl_mode == "opp" else (trg - sl_atr * a)
                risk = trg - slp
            else:
                trg = lo - offset_atr * a
                slp = (hi + sl_atr * a) if sl_mode == "opp" else (trg + sl_atr * a)
                risk = slp - trg
            if risk <= 0:
                continue
            trig_idx.append(j0); side.append(s); trig.append(trg); sl.append(slp); tp.append(trg + s * tp_r * risk); exp.append(exp_i)
            any_ = True
        if any_:
            last_sig = i
    return make_events_stop(bars, trig_idx, side, trig, sl, tp, exp, hold_min, exit_hour)


def vwap_band_stop(bars, zth=2.0, offset_atr=0.0, sl_mode="bar", sl_atr=0.5, sl_buf_atr=0.1,
                   tp_r=2.0, expire_bars=18, exit_hour=21, hold_min=600, h0=7, h1=20,
                   atr_src="m15", cooldown_bars=6, tf_confirm="m5"):
    """Price closes beyond VWAP band (z>zth / z<-zth) -> momentum stop at bar high/low.
    SL = signal bar opposite extreme (bar) or entry - sl_atr*ATR (atr)."""
    atr = bars._atrmap.get(atr_src, bars.atr15)
    z = (bars.c - bars.vwap) / np.maximum(bars.vstd, 1e-9)
    tf_ok = bars.is_m15_close if tf_confirm == "m15" else np.ones(bars.n, dtype=bool)
    trig_idx, side, trig, sl, tp, exp = [], [], [], [], [], []
    last_sig = -10**9
    for i in range(80, bars.n):
        if not (h0 <= bars.hour[i] < h1) or not tf_ok[i]:
            continue
        if i - last_sig < cooldown_bars:
            continue
        a = atr[i]
        if a <= 0:
            continue
        s = 0
        if z[i] > zth:
            s = 1
        elif z[i] < -zth:
            s = -1
        if s == 0:
            continue
        j0 = i + 1
        if j0 >= bars.n:
            continue
        exp_i = min(j0 + expire_bars, bars.n)
        if s > 0:
            trg = bars.h[i] + offset_atr * a
            slp = (bars.l[i] - sl_buf_atr * a) if sl_mode == "bar" else (trg - sl_atr * a)
            risk = trg - slp
        else:
            trg = bars.l[i] - offset_atr * a
            slp = (bars.h[i] + sl_buf_atr * a) if sl_mode == "bar" else (trg + sl_atr * a)
            risk = slp - trg
        if risk <= 0:
            continue
        trig_idx.append(j0); side.append(s); trig.append(trg); sl.append(slp); tp.append(trg + s * tp_r * risk); exp.append(exp_i)
        last_sig = i
    return make_events_stop(bars, trig_idx, side, trig, sl, tp, exp, hold_min, exit_hour)


def _us_dst(ts_ms):
    import datetime as dt
    d = dt.datetime.fromtimestamp(ts_ms / 1000, dt.timezone.utc)
    if d.month in (4, 5, 6, 7, 8, 9, 10):
        return True
    if d.month in (1, 2, 12):
        return False
    # Mar: 2nd Sunday 02:00; Nov: 1st Sunday 02:00
    import calendar
    if d.month == 3:
        first = dt.datetime(d.year, 3, 1, tzinfo=dt.timezone.utc)
        sun = 1 + (6 - first.weekday()) % 7
        second = sun + 7
        return d.day > second or (d.day == second and d.hour >= 2)
    first = dt.datetime(d.year, 11, 1, tzinfo=dt.timezone.utc)
    sun = 1 + (6 - first.weekday()) % 7
    return d.day < sun or (d.day == sun and d.hour < 2)


def _eu_dst(ts_ms):
    import datetime as dt
    d = dt.datetime.fromtimestamp(ts_ms / 1000, dt.timezone.utc)
    if d.month in (5, 6, 7, 8, 9):
        return True
    if d.month in (1, 2, 11, 12):
        return False
    import calendar
    if d.month == 3:
        last = calendar.monthrange(d.year, 3)[1]
        sun = last - (dt.date(d.year, 3, last).weekday() + 1) % 7
        return d.day > sun or (d.day == sun and d.hour >= 1)
    last = calendar.monthrange(d.year, 10)[1]
    sun = last - (dt.date(d.year, 10, last).weekday() + 1) % 7
    return d.day < sun or (d.day == sun and d.hour < 1)


def orb_stop_multi(bars, sessions=("ny_dst",), or_bars=12, offset_atr=0.1, sl_mode="opp", sl_atr=0.3,
                   sl_frac=1.0, tp_r=3.0, expire_bars=24, exit_hour=21, hold_min=1200,
                   atr_src="m15", direction="both", trend_mode="with", trend_src="h1",
                   min_or_atr=0.0, max_or_atr=None):
    """DST-aware ORB pending stops. sessions supported: london_dst, ny_dst, london(07:00), ny(13:30),
    12, 13, 14, 15 (fixed UTC hours), both_dst (london_dst + ny_dst)."""
    atr = bars._atrmap.get(atr_src, bars.atr15)
    specs = []
    for s in sessions:
        if s == "london_dst": specs.append(("london_dst",))
        elif s == "ny_dst": specs.append(("ny_dst",))
        elif s == "both_dst": specs.extend([("london_dst",), ("ny_dst",)])
        elif s == "both_fixed": specs.extend([("fixed", 7), ("fixed", 13)])
        elif s.isdigit(): specs.append(("fixed", int(s)))
        elif s == "london": specs.append(("fixed", 7))
        elif s == "ny": specs.append(("fixed", 13))
        else: raise ValueError(s)
    trig_idx, side, trig, sl, tp, exp = [], [], [], [], [], []
    for d in range(bars.ndays):
        a, e = bars.day_first[d], bars.day_last[d] + 1
        day_ms = bars.uniq_day[d] * DAY
        if e - a < or_bars + 3:
            continue
        us = _us_dst(day_ms + 12 * HOUR)
        eu = _eu_dst(day_ms + 12 * HOUR)
        sess_times = []
        for sp in specs:
            if sp[0] == "london_dst":
                sess_times.append(7 * 60 if eu else 8 * 60)
            elif sp[0] == "ny_dst":
                sess_times.append(13 * 60 + 30 if us else 14 * 60 + 30)
            else:
                sess_times.append(sp[1] * 60)
        for sh_min in sess_times:
            target = day_ms + sh_min * 60000
            j = np.searchsorted(bars.ts[a:e], target, side="left") + a
            if j + or_bars + 2 >= e:
                continue
            if bars.ts[j] - target > 10 * 60000:  # missing bars (holiday/close) skip
                continue
            oh = bars.h[j:j + or_bars].max(); ol = bars.l[j:j + or_bars].min()
            j0 = j + or_bars
            ai = atr[j0]
            if ai <= 0 or oh <= ol:
                continue
            rng = oh - ol
            if rng < min_or_atr * ai or (max_or_atr is not None and rng > max_or_atr * ai):
                continue
            exp_i = min(j0 + expire_bars, e)
            for s in (+1, -1):
                if direction == "long" and s < 0: continue
                if direction == "short" and s > 0: continue
                if trend_mode == "with" or trend_mode == "h4":
                    tr = bars.h1_trend[j0] if trend_src == "h1" else bars.h4_trend[j0]
                    if trend_mode == "h4":
                        tr = bars.h4_trend[j0]
                    if s > 0 and tr < 0: continue
                    if s < 0 and tr > 0: continue
                if s > 0:
                    trg = oh + offset_atr * ai
                    if sl_mode == "opp": slp = ol - sl_atr * ai
                    elif sl_mode == "mid": slp = (oh + ol) / 2
                    elif sl_mode == "bar": slp = bars.l[j + or_bars - 1] - sl_atr * ai
                    else: slp = trg - sl_frac * rng
                    risk = trg - slp
                    if risk <= 0: continue
                    trig_idx.append(j0); side.append(1); trig.append(trg); sl.append(slp); tp.append(trg + tp_r * risk); exp.append(exp_i)
                else:
                    trg = ol - offset_atr * ai
                    if sl_mode == "opp": slp = oh + sl_atr * ai
                    elif sl_mode == "mid": slp = (oh + ol) / 2
                    elif sl_mode == "bar": slp = bars.h[j + or_bars - 1] + sl_atr * ai
                    else: slp = trg + sl_frac * rng
                    risk = slp - trg
                    if risk <= 0: continue
                    trig_idx.append(j0); side.append(-1); trig.append(trg); sl.append(slp); tp.append(trg - tp_r * risk); exp.append(exp_i)
    return make_events_stop(bars, trig_idx, side, trig, sl, tp, exp, hold_min, exit_hour)


# ---------------------------------------------------------------- limit-order helpers & triggers
from stoplib import eval_limits


def eval_limits_events(bars, trig_idx, side, trig, sl, tp, expire_idx, exit_idx, cost=None):
    if cost is None:
        c = bars.sp[np.asarray(trig_idx, dtype=np.int64)] + 0.07
    else:
        c = None
    R, rsn = eval_limits(bars, trig_idx, side, trig, sl, tp, expire_idx, exit_idx, cost)
    return R, rsn, stats_stop(R, rsn)


def limit_vwap_pullback(bars, k_sigma=1.0, sl_sigma=2.0, tp_sigma=1.0, tp_r=0.0, mode="trend",
                        trend_src="h4", h0=7, h1=20, valid_bars=24, exit_hour=21, hold_min=600,
                        atr_src="m15", sl_atr=None, side_mode="both", min_dist=0.0, rearm_bars=None,
                        min_sigma_frac=0.0, max_signals=None):
    """Place staging limit orders at VWAP -/+ k*sigma; re-arm only every rearm_bars (default valid_bars//2).
    SL = entry -/+ sl_sigma*std (or sl_atr*ATR); TP = entry + tp_sigma*std toward VWAP (or tp_r*risk)."""
    atr = bars._atrmap.get(atr_src, bars.atr15)
    std = np.maximum(bars.vstd, 1e-9)
    if rearm_bars is None:
        rearm_bars = max(3, valid_bars // 2)
    trig_idx, side, trig, sl, tp, exp = [], [], [], [], [], []
    last_place = {1: -10**12, -1: -10**12}
    for i in range(80, bars.n):
        if not (h0 <= bars.hour[i] < h1) or bars.vcum[i] < 12:
            continue
        s_std = std[i]
        vw = bars.vwap[i]
        a = atr[i]
        if mode == "trend":
            tr = bars.h4_trend[i] if trend_src == "h4" else (bars.h1_trend[i] if trend_src == "h1" else bars.m15_trend[i])
            sides = [1] if tr > 0 else ([-1] if tr < 0 else [])
        else:
            sides = [1, -1]
        for s_ in sides:
            if side_mode == "long" and s_ < 0: continue
            if side_mode == "short" and s_ > 0: continue
            if bars.ts[i] - last_place[s_] < rearm_bars * 300000:
                continue
            if s_ > 0:
                trg = vw - k_sigma * s_std
                if bars.c[i] - trg < min_dist:
                    continue
                slp = trg - (sl_atr * a if sl_atr else sl_sigma * s_std)
                tpp = (trg + tp_sigma * s_std) if tp_r <= 0 else (trg + tp_r * (trg - slp))
                if tpp <= trg or slp >= trg:
                    continue
            else:
                trg = vw + k_sigma * s_std
                if trg - bars.c[i] < min_dist:
                    continue
                slp = trg + (sl_atr * a if sl_atr else sl_sigma * s_std)
                tpp = (trg - tp_sigma * s_std) if tp_r <= 0 else (trg - tp_r * (slp - trg))
                if tpp >= trg or slp <= trg:
                    continue
            j0 = i + 1
            if j0 >= bars.n:
                continue
            trig_idx.append(j0); side.append(s_); trig.append(trg); sl.append(slp); tp.append(tpp)
            exp.append(min(j0 + valid_bars, bars.n))
            last_place[s_] = bars.ts[i]
    return make_events_stop(bars, trig_idx, side, trig, sl, tp, exp, hold_min, exit_hour)
