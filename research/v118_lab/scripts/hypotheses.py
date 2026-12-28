"""Candidate strategy signal generators (M5 bar-close signals) for screening.

Each generator returns a dict of numpy arrays:
  sig  : signal bar index in the M5 Bars object (entry at next bar open)
  side : +1 long / -1 short
  sl, tp : absolute prices (bid basis; entry at next bar open)
  hold_min : max holding minutes (time stop)
  exit_hour : UTC hour forced exit same day (or 0/None)
All logic uses closed bars only (index i info up to close of i), no lookahead.
"""
import os
import sys
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from scanlib import Bars, eval_m5, stats, fmt, DAY, HOUR, M5


def norm_sig(sig, side, sl, tp, hold_min, exit_hour=None):
    sig = np.asarray(sig, dtype=np.int64)
    side = np.asarray(side, dtype=np.int8)
    sl = np.asarray(sl, dtype=np.float64)
    tp = np.asarray(tp, dtype=np.float64)
    hold = np.full(len(sig), hold_min, dtype=np.int32) if np.isscalar(hold_min) else np.asarray(hold_min, dtype=np.int32)
    eh = np.full(len(sig), -1 if exit_hour is None else int(exit_hour), dtype=np.int32) if exit_hour is None or np.isscalar(exit_hour) else np.asarray(exit_hour, dtype=np.int32)
    return dict(sig=sig, side=side, sl=sl, tp=tp, hold_min=hold, exit_hour=eh)


def exit_idx_of(bars, d, right=False):
    """Exit bar index (exclusive): min(first bar at sig+hold, first bar same day at hour>=exit_hour, next-day first bar)."""
    sig = d["sig"]
    n = len(sig)
    out = np.empty(n, dtype=np.int64)
    for k in range(n):
        i = sig[k]
        j = i + max(1, int(d["hold_min"][k]) // 5)
        e = int(d["exit_hour"][k])
        if e >= 0:
            day0 = bars.day[i] * DAY
            jh = np.searchsorted(bars.ts, day0 + e * HOUR, side="left")
            if jh < j:
                j = jh
        dstart = bars.day[i]
        dnext = np.searchsorted(bars.day, dstart + 1, side="left")
        if j > dnext:
            j = dnext
        if j <= i:
            j = i + 1
        if j > bars.n:
            j = bars.n
        out[k] = j
    return out


def scan_eval(bars, d, cost=None):
    xi = exit_idx_of(bars, d)
    return eval_m5(bars, d["sig"], d["side"], d["sl"], d["tp"], xi, cost)


def in_range(bars, lo_ms, hi_ms):
    return (bars.ts >= lo_ms) & (bars.ts < hi_ms)


# ---------------------------------------------------------------- helpers
def atr_mult(bars, sig, mult):
    """ATR14(M5) * mult at signal bars."""
    return bars.atr14[sig] * mult


def prev_swing(bars, i, n, side):
    """For long: min low of bars i-n..i; short: max high."""
    if side > 0:
        return np.min(bars.l[i - n + 1:i + 1])
    return np.max(bars.h[i - n + 1:i + 1])


# ---------------------------------------------------------------- C1 VWAP extreme fade
def c1_vwap_fade(bars, zth=2.0, sl_mult=1.6, tp_mult=0.8, h0=7, h1=20, hold=120, exit_hour=21,
                 cooldown_min=30, require_reject=True, atr_ref="m5", tp_mode="atr", trend_mode="none",
                 trend_src="h1"):
    """Fade extension beyond daily VWAP +- zth*sigma in session hours.
    SL = signal bar extreme -/+ sl_mult*ATR; TP = entry -/+ tp_mult*ATR (or VWAP)."""
    atr = bars.atr14 if atr_ref == "m5" else bars.atr48
    z = (bars.c - bars.vwap) / np.maximum(bars.vstd, 1e-9)
    hour_ok = (bars.hour >= h0) & (bars.hour < h1)
    # need at least 12 bars into the day for stable vwap
    valid = atr > 0
    sigs, sides, sls, tps = [], [], [], []
    last_t = -10**12
    for i in range(60, bars.n):
        if not hour_ok[i] or not valid[i]:
            continue
        s = 0
        if z[i] > zth:
            s = -1
        elif z[i] < -zth:
            s = 1
        if s == 0:
            continue
        if trend_mode != "none":
            tr = bars.h1_trend[i] if trend_src == "h1" else (bars.h4_trend[i] if trend_src == "h4" else bars.m15_trend[i])
            if trend_mode == "with" and s != tr:
                continue
            if trend_mode == "against" and s == tr:
                continue
        if require_reject:
            # reversal candle: close moves back toward vwap relative to open
            if s < 0 and bars.c[i] >= bars.o[i]:
                continue
            if s > 0 and bars.c[i] <= bars.o[i]:
                continue
        if bars.ts[i] - last_t < cooldown_min * 60000:
            continue
        e = bars.c[i]
        a = atr[i]
        if s > 0:
            sl = bars.l[i] - sl_mult * a
            risk = e - sl
            tp = (e + tp_mult * a) if tp_mode == "atr" else bars.vwap[i]
        else:
            sl = bars.h[i] + sl_mult * a
            risk = sl - e
            tp = (e - tp_mult * a) if tp_mode == "atr" else bars.vwap[i]
        if risk <= 0 or (tp - e) * s <= 0:
            continue
        # sanity: min TP span
        sigs.append(i); sides.append(s); sls.append(sl); tps.append(tp)
        last_t = bars.ts[i]
    return norm_sig(sigs, sides, sls, tps, hold, exit_hour)


# ---------------------------------------------------------------- C2 Asia range sweep -> London reclaim fade
def asia_range(bars, h_end=7):
    ah = np.full(bars.ndays, np.nan)
    al = np.full(bars.ndays, np.nan)
    for d in range(bars.ndays):
        a, e = bars.day_first[d], bars.day_last[d] + 1
        hrs = bars.hour[a:e]
        m = hrs < h_end
        if m.sum() >= 12:
            ah[d] = bars.h[a:e][m].max()
            al[d] = bars.l[a:e][m].min()
    return ah, al


def c2_asia_sweep_fade(bars, sw_h0=7, sw_h1=12, close_back_bars=2, sl_buf_atr=0.15, tp_r=1.0,
                       tp_mode="r", tp_atr=0.8, exit_hour=16, hold=300, min_depth_atr=0.05,
                       max_depth_atr=1.5, max_risk_atr=1.5, max_range_atr=None, atr_src="m5",
                       one_per_side=True, require_reject=True, sweep_window_only=False):
    """Sweep of Asia high/low during sw window; M5 close back inside the range -> fade.
    SL = sweep extreme +/- sl_buf_atr*ATR, TP = tp_r * risk (default) or entry +/- tp_atr*ATR."""
    ah, al = asia_range(bars)
    atr = bars.atr14 if atr_src == "m5" else bars.atr48
    sigs, sides, sls, tps = [], [], [], []
    for d in range(1, bars.ndays):
        if np.isnan(ah[d]) or np.isnan(al[d]):
            continue
        a, e = bars.day_first[d], bars.day_last[d] + 1
        rng = ah[d] - al[d]
        if atr[a] <= 0:
            continue
        if max_range_atr is not None and rng > max_range_atr * bars.atr14[a]:
            continue
        hrs = bars.hour[a:e]
        sw = np.flatnonzero((hrs >= sw_h0) & (hrs < sw_h1)) + a
        if len(sw) == 0:
            continue
        up_state = 0  # 0 none, 1 swept awaiting reclaim, 2 locked
        dn_state = 0
        up_ext = dn_ext = 0.0
        up_bar = dn_bar = -1
        for i in sw:
            ai = atr[i]
            if ai <= 0:
                continue
            if up_state == 0 and bars.h[i] > ah[d]:
                dep = bars.h[i] - ah[d]
                if min_depth_atr * ai <= dep <= max_depth_atr * ai:
                    up_state = 1; up_ext = bars.h[i]; up_bar = i
            if dn_state == 0 and bars.l[i] < al[d]:
                dep = al[d] - bars.l[i]
                if min_depth_atr * ai <= dep <= max_depth_atr * ai:
                    dn_state = 1; dn_ext = bars.l[i]; dn_bar = i
            if up_state == 1 and i > up_bar and (i - up_bar) <= close_back_bars and bars.c[i] < ah[d]:
                ent = bars.c[i]
                sl = up_ext + sl_buf_atr * ai
                risk = sl - ent
                if 0 < risk <= max_risk_atr * ai:
                    # doji/reject condition: close in lower half of bar
                    rngi = bars.h[i] - bars.l[i]
                    ok = (not require_reject) or (bars.c[i] < bars.l[i] + 0.5 * rngi)
                    if ok:
                        tp = (ent - tp_r * risk) if tp_mode == "r" else (ent - tp_atr * ai)
                    if ok and tp < ent:
                        sigs.append(i); sides.append(-1); sls.append(sl); tps.append(tp)
                up_state = 2 if one_per_side else 0
            if dn_state == 1 and i > dn_bar and (i - dn_bar) <= close_back_bars and bars.c[i] > al[d]:
                ent = bars.c[i]
                sl = dn_ext - sl_buf_atr * ai
                risk = ent - sl
                if 0 < risk <= max_risk_atr * ai:
                    rngi = bars.h[i] - bars.l[i]
                    ok = (not require_reject) or (bars.c[i] > bars.h[i] - 0.5 * rngi)
                    if ok:
                        tp = (ent + tp_r * risk) if tp_mode == "r" else (ent + tp_atr * ai)
                    if ok and tp > ent:
                        sigs.append(i); sides.append(1); sls.append(sl); tps.append(tp)
                dn_state = 2 if one_per_side else 0
    return norm_sig(sigs, sides, sls, tps, hold, exit_hour)


# ---------------------------------------------------------------- C3 PDH/PDL sweep fade
def c3_pdh_pdl_sweep_fade(bars, h0=7, h1=18, reclaim_bars=3, sl_buf_atr=0.2, tp_r=1.0, tp_atr=0.9,
                          tp_mode="r", exit_hour=21, hold=240, min_depth_atr=0.05, max_depth_atr=0.8,
                          max_risk_atr=1.5, one_per_level=True, atr_src="m5", require_reject=False):
    """First sweep of previous-day high/low in window; M5 close back inside within reclaim_bars -> fade.
    SL = sweep extreme +/- sl_buf_atr*ATR; TP = tp_r*risk."""
    atr = bars.atr14 if atr_src == "m5" else bars.atr48
    sigs, sides, sls, tps = [], [], [], []
    for d in range(1, bars.ndays):
        pdh, pdl = bars.pdh[d], bars.pdl[d]
        if np.isnan(pdh) or np.isnan(pdl):
            continue
        a, e = bars.day_first[d], bars.day_last[d] + 1
        hrs = bars.hour[a:e]
        cand = np.flatnonzero((hrs >= h0) & (hrs < h1)) + a
        up_state = dn_state = 0
        up_ext = dn_ext = 0.0
        up_bar = dn_bar = -1
        for i in cand:
            ai = atr[i]
            if ai <= 0:
                continue
            if up_state == 0 and bars.h[i] > pdh:
                dep = bars.h[i] - pdh
                if min_depth_atr * ai <= dep <= max_depth_atr * ai:
                    up_state = 1; up_ext = bars.h[i]; up_bar = i
            if dn_state == 0 and bars.l[i] < pdl:
                dep = pdl - bars.l[i]
                if min_depth_atr * ai <= dep <= max_depth_atr * ai:
                    dn_state = 1; dn_ext = bars.l[i]; dn_bar = i
            if up_state == 1 and i > up_bar and (i - up_bar) <= reclaim_bars and bars.c[i] < pdh:
                ent = bars.c[i]; sl = up_ext + sl_buf_atr * ai; risk = sl - ent
                rngi = bars.h[i] - bars.l[i]
                ok = (not require_reject) or (bars.c[i] < bars.l[i] + 0.5 * rngi)
                if 0 < risk <= max_risk_atr * ai and ok:
                    tp = (ent - tp_r * risk) if tp_mode == "r" else (ent - tp_atr * ai)
                    if tp < ent:
                        sigs.append(i); sides.append(-1); sls.append(sl); tps.append(tp)
                up_state = 2 if one_per_level else 0
            if dn_state == 1 and i > dn_bar and (i - dn_bar) <= reclaim_bars and bars.c[i] > pdl:
                ent = bars.c[i]; sl = dn_ext - sl_buf_atr * ai; risk = ent - sl
                rngi = bars.h[i] - bars.l[i]
                ok = (not require_reject) or (bars.c[i] > bars.h[i] - 0.5 * rngi)
                if 0 < risk <= max_risk_atr * ai and ok:
                    tp = (ent + tp_r * risk) if tp_mode == "r" else (ent + tp_atr * ai)
                    if tp > ent:
                        sigs.append(i); sides.append(1); sls.append(sl); tps.append(tp)
                dn_state = 2 if one_per_level else 0
    return norm_sig(sigs, sides, sls, tps, hold, exit_hour)


# ---------------------------------------------------------------- C4 exhaustion wick fade
def c4_wick_fade(bars, n_ext=20, wick_frac=0.5, h0=7, h1=20, sl_buf_atr=0.1, tp_r=0.8, tp_atr=0.5,
                 hold=60, exit_hour=21, cooldown_min=20, body_max_frac=0.5, atr_min_frac=None,
                 tp_mode="r", max_risk_atr=1.2, atr_src="m5"):
    """New N-bar extreme with long rejection wick + close in opposite half -> fade.
    SL = bar extreme +/- sl_buf_atr*ATR; TP = tp_r*risk."""
    atr = bars.atr14 if atr_src == "m5" else bars.atr48
    hh = bars.h; ll = bars.l
    sigs, sides, sls, tps = [], [], [], []
    last_t = -10**12
    for i in range(n_ext + 1, bars.n):
        if not (h0 <= bars.hour[i] < h1):
            continue
        if bars.ts[i] - last_t < cooldown_min * 60000:
            continue
        rng = hh[i] - ll[i]
        a = atr[i]
        if rng <= 0 or a <= 0:
            continue
        if atr_min_frac is not None and rng < atr_min_frac * a:
            continue
        hi_n = hh[i - n_ext:i].max()
        lo_n = ll[i - n_ext:i].min()
        upper = hh[i] - max(bars.c[i], bars.o[i])
        lower = min(bars.c[i], bars.o[i]) - ll[i]
        body = abs(bars.c[i] - bars.o[i])
        if hh[i] > hi_n and upper >= wick_frac * rng and body <= body_max_frac * rng:
            ent = bars.c[i]; sl = hh[i] + sl_buf_atr * a; risk = sl - ent
            if 0 < risk <= max_risk_atr * a:
                tp = (ent - tp_r * risk) if tp_mode == "r" else (ent - tp_atr * a)
                if tp < ent:
                    sigs.append(i); sides.append(-1); sls.append(sl); tps.append(tp); last_t = bars.ts[i]
        elif ll[i] < lo_n and lower >= wick_frac * rng and body <= body_max_frac * rng:
            ent = bars.c[i]; sl = ll[i] - sl_buf_atr * a; risk = ent - sl
            if 0 < risk <= max_risk_atr * a:
                tp = (ent + tp_r * risk) if tp_mode == "r" else (ent + tp_atr * a)
                if tp > ent:
                    sigs.append(i); sides.append(1); sls.append(sl); tps.append(tp); last_t = bars.ts[i]
    return norm_sig(sigs, sides, sls, tps, hold, exit_hour)


# ---------------------------------------------------------------- C5 opening range failure (London / NY)
def opening_range(bars, start_hour, or_bars=3):
    oh = np.full(bars.ndays, np.nan)
    ol = np.full(bars.ndays, np.nan)
    or_idx = np.full(bars.ndays, -1, dtype=np.int64)
    for d in range(bars.ndays):
        a, e = bars.day_first[d], bars.day_last[d] + 1
        target = bars.day[d] * DAY + start_hour * HOUR
        j = np.searchsorted(bars.ts[a:e], target, side="left") + a
        if j + or_bars > e:
            continue
        oh[d] = bars.h[j:j + or_bars].max()
        ol[d] = bars.l[j:j + or_bars].min()
        or_idx[d] = j + or_bars
    return oh, ol, or_idx


def c5_or_failure(bars, start_hour=7, or_bars=3, search_hours=3, sl_buf_atr=0.15, tp_r=1.0,
                  tp_atr=0.8, tp_mode="r", hold=180, exit_hour=14, atr_src="m5",
                  max_depth_atr=1.0, reclaim_bars=2, max_risk_atr=1.2, require_reject=True,
                  direction="fade"):
    """Room after OR formed: first sweep of OR high/low then close back inside OR within reclaim_bars.
    direction='fade' = revert inside OR; 'break' = enter in breakout direction on close outside."""
    oh, ol, or_i = opening_range(bars, start_hour, or_bars)
    atr = bars.atr14 if atr_src == "m5" else bars.atr48
    sigs, sides, sls, tps = [], [], [], []
    for d in range(1, bars.ndays):
        if or_i[d] < 0 or np.isnan(oh[d]):
            continue
        a, e = bars.day_first[d], bars.day_last[d] + 1
        start = int(or_i[d])
        end = min(e, start + int(search_hours * 12))
        up_state = dn_state = 0
        up_bar = dn_bar = -1; up_ext = dn_ext = 0.0
        for i in range(start, end):
            ai = atr[i]
            if ai <= 0:
                continue
            if up_state == 0 and bars.h[i] > oh[d]:
                dep = bars.h[i] - oh[d]
                if dep <= max_depth_atr * ai:
                    up_state = 1; up_bar = i; up_ext = bars.h[i]
            if dn_state == 0 and bars.l[i] < ol[d]:
                dep = ol[d] - bars.l[i]
                if dep <= max_depth_atr * ai:
                    dn_state = 1; dn_bar = i; dn_ext = bars.l[i]
            if up_state == 1 and i > up_bar and (i - up_bar) <= reclaim_bars and bars.c[i] < oh[d]:
                ent = bars.c[i]
                if direction == "fade":
                    sl = up_ext + sl_buf_atr * ai
                    risk = sl - ent
                    rngi = bars.h[i] - bars.l[i]
                    ok = (not require_reject) or (bars.c[i] < bars.l[i] + 0.5 * rngi)
                    sdir = -1
                else:
                    sl = ol[d] - sl_buf_atr * ai
                    risk = ent - sl
                    ok = True
                    sdir = -1
                if 0 < risk <= max_risk_atr * ai and ok:
                    tp = (ent + sdir * tp_r * risk) if tp_mode == "r" else (ent + sdir * tp_atr * ai)
                    if (tp - ent) * sdir > 0:
                        sigs.append(i); sides.append(sdir); sls.append(sl); tps.append(tp)
                up_state = 2
            if dn_state == 1 and i > dn_bar and (i - dn_bar) <= reclaim_bars and bars.c[i] > ol[d]:
                ent = bars.c[i]
                if direction == "fade":
                    sl = dn_ext - sl_buf_atr * ai
                    risk = ent - sl
                    rngi = bars.h[i] - bars.l[i]
                    ok = (not require_reject) or (bars.c[i] > bars.h[i] - 0.5 * rngi)
                    sdir = 1
                else:
                    sl = oh[d] + sl_buf_atr * ai
                    risk = sl - ent
                    ok = True
                    sdir = 1
                if 0 < risk <= max_risk_atr * ai and ok:
                    tp = (ent + sdir * tp_r * risk) if tp_mode == "r" else (ent + sdir * tp_atr * ai)
                    if (tp - ent) * sdir > 0:
                        sigs.append(i); sides.append(sdir); sls.append(sl); tps.append(tp)
                dn_state = 2
    return norm_sig(sigs, sides, sls, tps, hold, exit_hour)


# ---------------------------------------------------------------- C6 trend pullback to VWAP/EMA in trend
def c6_trend_pullback(bars, h0=7, h1=20, sl_lookback=8, sl_buf_atr=0.2, tp_atr=0.9, hold=150,
                      exit_hour=21, dip_atr=0.0, use_vwap=True, trend_mode="h1",
                      cooldown_min=45, atr_src="m5", sl_mode="swing", sl_atr=1.2):
    """H1-ish trend filter (EMA50>EMA200 on M5 ~ H1 trend), pullback to VWAP (or below EMA) then
    reversal close -> enter with trend. SL = local swing low/high -/+ buf; TP = tp_atr."""
    atr = bars.atr14 if atr_src == "m5" else bars.atr48
    sigs, sides, sls, tps = [], [], [], []
    last_t = -10**12
    e50 = bars.ema50; e200 = bars.ema200
    for i in range(250, bars.n):
        if not (h0 <= bars.hour[i] < h1):
            continue
        if bars.ts[i] - last_t < cooldown_min * 60000:
            continue
        a = atr[i]
        if a <= 0 or bars.vcum[i] < 12:
            continue
        ratio = (bars.c[i] - bars.vwap[i]) / max(a, 1e-9)
        if trend_mode == "h1":
            trend_up = bars.h1_trend[i] > 0
            trend_dn = bars.h1_trend[i] < 0
        elif trend_mode == "h4":
            trend_up = bars.h4_trend[i] > 0
            trend_dn = bars.h4_trend[i] < 0
        else:
            trend_up = e50[i] > e200[i]
            trend_dn = e50[i] < e200[i]
        s = 0
        if trend_up and ratio < -dip_atr and bars.c[i] > bars.o[i] and bars.c[i] > bars.h[i - 1]:
            s = 1
        elif trend_dn and ratio > dip_atr and bars.c[i] < bars.o[i] and bars.c[i] < bars.l[i - 1]:
            s = -1
        if s == 0:
            continue
        if s > 0:
            if sl_mode == "swing":
                sl = bars.l[i - sl_lookback + 1:i + 1].min() - sl_buf_atr * a
            else:
                sl = bars.c[i] - sl_atr * a
            ent = bars.c[i]
            if sl >= ent:
                continue
            tp = ent + tp_atr * a
            if tp <= ent:
                continue
        else:
            if sl_mode == "swing":
                sl = bars.h[i - sl_lookback + 1:i + 1].max() + sl_buf_atr * a
            else:
                sl = bars.c[i] + sl_atr * a
            ent = bars.c[i]
            if sl <= ent:
                continue
            tp = ent - tp_atr * a
            if tp >= ent:
                continue
        sigs.append(i); sides.append(s); sls.append(sl); tps.append(tp)
        last_t = bars.ts[i]
    return norm_sig(sigs, sides, sls, tps, hold, exit_hour)


# ---------------------------------------------------------------- C7 round-number sweep fade
def c8_round_fade(bars, step=10.0, h0=7, h1=20, max_pen_frac=0.5, sl_buf_atr=0.2, tp_atr=0.6,
                  hold=90, exit_hour=21, cooldown_min=20, atr_src="m5"):
    """Bar sweeps a round level (multiple of step) intraday, closes back on the original side -> fade.
    Long case: low < L (round) and close > L, with low within max_pen*ATR below L."""
    atr = bars.atr14 if atr_src == "m5" else bars.atr48
    sigs, sides, sls, tps = [], [], [], []
    last_t = -10**12
    for i in range(50, bars.n):
        if not (h0 <= bars.hour[i] < h1):
            continue
        if bars.ts[i] - last_t < cooldown_min * 60000:
            continue
        a = atr[i]
        if a <= 0:
            continue
        # nearest round levels around low/high
        L = np.floor(bars.l[i] / step) * step
        s = 0
        if L > 0 and bars.l[i] < L <= bars.c[i] and (L - bars.l[i]) <= max_pen_frac * a and bars.c[i] > bars.o[i]:
            s = 1
        else:
            U = np.ceil(bars.h[i] / step) * step
            if U > 0 and bars.h[i] > U >= bars.c[i] and (bars.h[i] - U) <= max_pen_frac * a and bars.c[i] < bars.o[i]:
                s = -1
        if s == 0:
            continue
        ent = bars.c[i]
        if s > 0:
            sl = bars.l[i] - sl_buf_atr * a
            tp = ent + tp_atr * a
            if sl >= ent or tp <= ent:
                continue
        else:
            sl = bars.h[i] + sl_buf_atr * a
            tp = ent - tp_atr * a
            if sl <= ent or tp >= ent:
                continue
        sigs.append(i); sides.append(s); sls.append(sl); tps.append(tp)
        last_t = bars.ts[i]
    return norm_sig(sigs, sides, sls, tps, hold, exit_hour)


# ---------------------------------------------------------------- C9 level breakout continuation (Asia range / PDH-PDL / London)
def c9_level_break(bars, pool="asia", brk_h0=12, brk_h1=20, buf_atr=0.0, sl_atr=0.8, tp_r=1.0,
                   tp_atr=1.0, tp_mode="r", exit_hour=21, hold=240, one_per_side=True,
                   atr_src="m5", max_sl_atr=None, sl_mode="level", trend_mode="none",
                   retest=False, retest_bars=6):
    """First M5 close beyond session pool level in window -> breakout continuation.
    SL = level -/+ sl_atr*ATR (sl_mode='level') or entry -/+ sl_atr*ATR ('entry'); TP = tp_r*risk."""
    atr = bars._atrmap.get(atr_src, bars.atr14)
    if pool == "asia":
        ah, al = asia_range(bars)
    elif pool == "london":
        ah = np.full(bars.ndays, np.nan); al = np.full(bars.ndays, np.nan)
        for d in range(bars.ndays):
            a, e = bars.day_first[d], bars.day_last[d] + 1
            m = (bars.hour[a:e] >= 7) & (bars.hour[a:e] < 12)
            if m.sum() >= 12:
                ah[d] = bars.h[a:e][m].max(); al[d] = bars.l[a:e][m].min()
    else:  # pdh / pdl uses previous day high/low
        ah = bars.pdh; al = bars.pdl
    sigs, sides, sls, tps = [], [], [], []
    for d in range(1, bars.ndays):
        if np.isnan(ah[d]) or np.isnan(al[d]):
            continue
        a, e = bars.day_first[d], bars.day_last[d] + 1
        hrs = bars.hour[a:e]
        cand = np.flatnonzero((hrs >= brk_h0) & (hrs < brk_h1)) + a
        up_done = dn_done = False
        for i in cand:
            ai = atr[i]
            if ai <= 0:
                continue
            if trend_mode == "with":
                tr = bars.h1_trend[i]
            else:
                tr = 0
            if not up_done and bars.c[i] > ah[d] + buf_atr * ai:
                if trend_mode != "with" or tr >= 0:
                    ent = bars.c[i]
                    if sl_mode == "level":
                        sl = ah[d] - sl_atr * ai
                    else:
                        sl = ent - sl_atr * ai
                    risk = ent - sl
                    if risk > 0 and (max_sl_atr is None or risk <= max_sl_atr * ai):
                        tp = (ent + tp_r * risk) if tp_mode == "r" else (ent + tp_atr * ai)
                        if tp > ent:
                            sigs.append(i); sides.append(1); sls.append(sl); tps.append(tp)
                    up_done = one_per_side
            if not dn_done and bars.c[i] < al[d] - buf_atr * ai:
                if trend_mode != "with" or tr <= 0:
                    ent = bars.c[i]
                    if sl_mode == "level":
                        sl = al[d] + sl_atr * ai
                    else:
                        sl = ent + sl_atr * ai
                    risk = sl - ent
                    if risk > 0 and (max_sl_atr is None or risk <= max_sl_atr * ai):
                        tp = (ent - tp_r * risk) if tp_mode == "r" else (ent - tp_atr * ai)
                        if tp < ent:
                            sigs.append(i); sides.append(-1); sls.append(sl); tps.append(tp)
                    dn_done = one_per_side
    return norm_sig(sigs, sides, sls, tps, hold, exit_hour)


def slice_between(bars, d, start_iso=None, end_iso=None):
    import datetime as _dt
    ts = bars.ts[np.asarray(d["sig"], dtype=np.int64)]
    m = np.ones(len(ts), dtype=bool)
    if start_iso:
        m &= ts >= int(_dt.datetime.fromisoformat(start_iso).replace(tzinfo=_dt.timezone.utc).timestamp() * 1000)
    if end_iso:
        m &= ts <= int(_dt.datetime.fromisoformat(end_iso).replace(tzinfo=_dt.timezone.utc).timestamp() * 1000)
    return {k: np.asarray(v)[m] for k, v in d.items()}


# ---------------------------------------------------------------- C9b level breakout v2 (TF close / structure SL / filters)
def c9b_break(bars, pool="asia", brk_h0=13, brk_h1=20, tf_close="m15", buf_atr=0.0, sl_mode="level",
              sl_atr=1.5, sl_buf_atr=0.1, tp_r=0.8, tp_mode="r", tp_atr=1.0, exit_hour=21, hold=300,
              atr_src="m15", trend_mode="none", max_range_atr=None, atr_range_src="h1",
              require_po3=False, one_per_side=True):
    """Breakout continuation with TF-close confirmation and flexible SL/TP.
    sl_mode: 'level' (level -/+ sl_atr*ATR), 'bar' (signal bar extreme -/+ buf), 'entry' (entry -/+ sl_atr*ATR).
    require_po3: before breaking one side, the opposite side of the range must have been swept in same day."""
    atr = bars._atrmap.get(atr_src, bars.atr14)
    if pool == "asia":
        ah, al = asia_range(bars)
    elif pool == "london":
        ah = np.full(bars.ndays, np.nan); al = np.full(bars.ndays, np.nan)
        for d in range(bars.ndays):
            a, e = bars.day_first[d], bars.day_last[d] + 1
            m = (bars.hour[a:e] >= 7) & (bars.hour[a:e] < 12)
            if m.sum() >= 12:
                ah[d] = bars.h[a:e][m].max(); al[d] = bars.l[a:e][m].min()
    else:
        ah = bars.pdh; al = bars.pdl
    tf_ok = bars.is_m15_close if tf_close == "m15" else (bars.is_m30_close if tf_close == "m30" else (bars.is_h1_close if tf_close == "h1" else np.ones(bars.n, dtype=bool)))
    rng_atr = bars._atrmap.get(atr_range_src, bars.atr_h1)
    sigs, sides, sls, tps = [], [], [], []
    for d in range(1, bars.ndays):
        if np.isnan(ah[d]) or np.isnan(al[d]):
            continue
        a, e = bars.day_first[d], bars.day_last[d] + 1
        if max_range_atr is not None and (ah[d] - al[d]) > max_range_atr * rng_atr[a]:
            continue
        hrs = bars.hour[a:e]
        cand = np.flatnonzero((hrs >= brk_h0) & (hrs < brk_h1)) + a
        up_done = dn_done = False
        up_swept = dn_swept = False
        for i in cand:
            ai = atr[i]
            if ai <= 0:
                continue
            # track opposite-side sweeps for PO3 (intraday manipulation)
            if bars.l[i] < al[d]:
                dn_swept = True
            if bars.h[i] > ah[d]:
                up_swept = True
            if not tf_ok[i]:
                continue
            c = bars.c[i]
            if not up_done and c > ah[d] + buf_atr * ai:
                ok = True
                if require_po3 and not dn_swept:
                    ok = False
                if trend_mode == "with" and bars.h1_trend[i] < 0:
                    ok = False
                if trend_mode == "h4" and bars.h4_trend[i] < 0:
                    ok = False
                if ok:
                    ent = c
                    if sl_mode == "level":
                        sl = ah[d] - sl_atr * ai
                    elif sl_mode == "bar":
                        sl = bars.l[i] - sl_buf_atr * ai
                    else:
                        sl = ent - sl_atr * ai
                    risk = ent - sl
                    if risk > 0:
                        tp = (ent + tp_r * risk) if tp_mode == "r" else (ent + tp_atr * ai)
                        if tp > ent:
                            sigs.append(i); sides.append(1); sls.append(sl); tps.append(tp)
                    up_done = one_per_side
            if not dn_done and c < al[d] - buf_atr * ai:
                ok = True
                if require_po3 and not up_swept:
                    ok = False
                if trend_mode == "with" and bars.h1_trend[i] > 0:
                    ok = False
                if trend_mode == "h4" and bars.h4_trend[i] > 0:
                    ok = False
                if ok:
                    ent = c
                    if sl_mode == "level":
                        sl = al[d] + sl_atr * ai
                    elif sl_mode == "bar":
                        sl = bars.h[i] + sl_buf_atr * ai
                    else:
                        sl = ent + sl_atr * ai
                    risk = sl - ent
                    if risk > 0:
                        tp = (ent - tp_r * risk) if tp_mode == "r" else (ent - tp_atr * ai)
                        if tp < ent:
                            sigs.append(i); sides.append(-1); sls.append(sl); tps.append(tp)
                    dn_done = one_per_side
    return norm_sig(sigs, sides, sls, tps, hold, exit_hour)


# ---------------------------------------------------------------- C1c VWAP reversion with ATR_M15 geometry and filters
def c1c_vwap_rev(bars, zth=2.0, atr_src="m15", sl_mult=1.5, sl_mode="atr", sl_buf_atr=0.15,
                 tp_mult=0.6, tp_mode="atr", tp_vwap_frac=0.5, h0=7, h1=20, hold=180, exit_hour=21,
                 cooldown_min=60, require_reject=True, trend_mode="none", trend_src="h1",
                 min_tp_usd=2.5, max_sl_usd=None, side_filter="both", z_min_abs=None,
                 vwap_from_hour=0):
    """Fade extension beyond daily VWAP +- zth*sigma in session hours with ATR_M15-scaled bracket."""
    atr = bars._atrmap.get(atr_src, bars.atr15)
    z = (bars.c - bars.vwap) / np.maximum(bars.vstd, 1e-9)
    sigs, sides, sls, tps = [], [], [], []
    last_t = -10**12
    for i in range(80, bars.n):
        if not (h0 <= bars.hour[i] < h1):
            continue
        a = atr[i]
        if a <= 0:
            continue
        s = 0
        if z[i] > zth:
            s = -1
        elif z[i] < -zth:
            s = 1
        if s == 0:
            continue
        if side_filter == "long" and s < 0:
            continue
        if side_filter == "short" and s > 0:
            continue
        if trend_mode != "none":
            tr = bars.h1_trend[i] if trend_src == "h1" else (bars.h4_trend[i] if trend_src == "h4" else bars.m15_trend[i])
            if trend_mode == "with" and s != tr:
                continue
            if trend_mode == "against" and s == tr:
                continue
        if require_reject:
            if s < 0 and bars.c[i] >= bars.o[i]:
                continue
            if s > 0 and bars.c[i] <= bars.o[i]:
                continue
        if bars.ts[i] - last_t < cooldown_min * 60000:
            continue
        ent = bars.c[i]
        if sl_mode == "bar":
            sl = (bars.l[i] - sl_buf_atr * a) if s > 0 else (bars.h[i] + sl_buf_atr * a)
        else:
            sl = (ent - sl_mult * a) if s > 0 else (ent + sl_mult * a)
        risk = (ent - sl) if s > 0 else (sl - ent)
        if risk <= 0:
            continue
        if max_sl_usd is not None and risk > max_sl_usd:
            continue
        if tp_mode == "vwap":
            tp = ent + s * abs(bars.vwap[i] - ent) * tp_vwap_frac
        else:
            tp = ent + s * tp_mult * a
        if (tp - ent) * s <= 0 or abs(tp - ent) < min_tp_usd:
            continue
        sigs.append(i); sides.append(s); sls.append(sl); tps.append(tp)
        last_t = bars.ts[i]
    return norm_sig(sigs, sides, sls, tps, hold, exit_hour)


# ---------------------------------------------------------------- helpers: HTF RSI on M15
def rsi_series(x, n=14):
    d = np.diff(x, prepend=x[0])
    up = np.maximum(d, 0.0); dn = np.maximum(-d, 0.0)
    au = np.empty_like(x); ad = np.empty_like(x)
    au[0] = up[:n].mean(); ad[0] = dn[:n].mean()
    a = 1.0 / n
    for i in range(1, len(x)):
        au[i] = au[i - 1] + a * (up[i] - au[i - 1])
        ad[i] = ad[i - 1] + a * (dn[i] - ad[i - 1])
    return 100.0 * au / np.maximum(au + ad, 1e-12)


_M15_RSI_CACHE = {}


def m15_rsi_mapped(bars):
    key = id(bars)
    if key in _M15_RSI_CACHE:
        return _M15_RSI_CACHE[key]
    from simlib import load_bars
    hb = load_bars(bars.symbol, "M15")
    r = rsi_series(hb["c"].astype(np.float64), 14)
    close_ts = hb["ts"].astype(np.int64) + 900000
    j = np.searchsorted(close_ts, bars.ts + 300000, side="right") - 1
    out = np.full(bars.n, 50.0)
    ok = j >= 0
    out[ok] = r[j[ok]]
    # only valid on M15 close bars (third M5 bar of bucket) for exact "closed M15 bar" signals
    _M15_RSI_CACHE[key] = out
    return out


# ---------------------------------------------------------------- C1d VWAP band reclaim / rejection in trend
def c1d_vwap_band(bars, zth=2.0, mode="reject", atr_src="m15", sl_mult=1.2, sl_mode="atr",
                  sl_buf_atr=0.1, tp_r=0.8, tp_atr=0.0, h0=7, h1=20, hold=180, exit_hour=21,
                  cooldown_min=45, trend_mode="none", trend_src="h4", min_tp_usd=2.5,
                  max_sl_usd=None, tf_confirm="m5", side_filter="both", min_range_atr=0.2):
    """Long: price touches lower VWAP band (low <= vwap - zth*std) then closes back above band
    (mode='reject': close>open and close in upper half; mode='reclaim': close>vwap).
    Mirror for short at upper band. Trend filter optional. TP = tp_r * risk (or tp_atr*ATR)."""
    atr = bars._atrmap.get(atr_src, bars.atr15)
    z = (bars.c - bars.vwap) / np.maximum(bars.vstd, 1e-9)
    zb_lo = (bars.l - bars.vwap) / np.maximum(bars.vstd, 1e-9)
    zb_hi = (bars.h - bars.vwap) / np.maximum(bars.vstd, 1e-9)
    tf_ok = bars.is_m15_close if tf_confirm == "m15" else (bars.is_m30_close if tf_confirm == "m30" else np.ones(bars.n, dtype=bool))
    rng = bars.h - bars.l
    sigs, sides, sls, tps = [], [], [], []
    last_t = -10**12
    for i in range(80, bars.n):
        if not (h0 <= bars.hour[i] < h1) or not tf_ok[i]:
            continue
        a = atr[i]
        if a <= 0 or rng[i] < min_range_atr * a:
            continue
        s = 0
        if zb_lo[i] <= -zth:
            if mode == "reclaim":
                ok = bars.c[i] > bars.vwap[i]
            else:
                ok = (bars.c[i] > bars.o[i]) and (bars.c[i] - bars.l[i] >= 0.5 * rng[i])
            if ok:
                s = 1
        elif zb_hi[i] >= zth:
            if mode == "reclaim":
                ok = bars.c[i] < bars.vwap[i]
            else:
                ok = (bars.c[i] < bars.o[i]) and (bars.h[i] - bars.c[i] >= 0.5 * rng[i])
            if ok:
                s = -1
        if s == 0:
            continue
        if side_filter == "long" and s < 0:
            continue
        if side_filter == "short" and s > 0:
            continue
        if trend_mode != "none":
            tr = bars.h4_trend[i] if trend_src == "h4" else (bars.h1_trend[i] if trend_src == "h1" else bars.m15_trend[i])
            if trend_mode == "with" and s != tr:
                continue
            if trend_mode == "against" and s == tr:
                continue
        if bars.ts[i] - last_t < cooldown_min * 60000:
            continue
        ent = bars.c[i]
        if sl_mode == "bar":
            sl = (bars.l[i] - sl_buf_atr * a) if s > 0 else (bars.h[i] + sl_buf_atr * a)
        else:
            sl = (ent - sl_mult * a) if s > 0 else (ent + sl_mult * a)
        risk = (ent - sl) if s > 0 else (sl - ent)
        if risk <= 0:
            continue
        if max_sl_usd is not None and risk > max_sl_usd:
            continue
        tp = ent + s * (tp_r * risk if tp_atr <= 0 else tp_atr * a)
        if (tp - ent) * s <= 0 or abs(tp - ent) < min_tp_usd:
            continue
        sigs.append(i); sides.append(s); sls.append(sl); tps.append(tp)
        last_t = bars.ts[i]
    return norm_sig(sigs, sides, sls, tps, hold, exit_hour)


# ---------------------------------------------------------------- C2b generic sweep+reclaim (Asia / London / PDH-PDL)
def c2b_sweep_reclaim(bars, pool="asia", h0=7, h1=16, tf_confirm="m15", reclaim_bars=2,
                      sl_buf_atr=0.1, tp_r=0.9, tp_atr=0.0, exit_hour=21, hold=300,
                      min_depth_atr=0.05, max_depth_atr=1.0, max_risk_atr=1.5, atr_src="m15",
                      one_per_side=True, require_reject=True, trend_mode="none", min_rej_frac=0.45):
    """Sweep of pool level during h0..h1, then TF close back inside within reclaim_bars -> fade.
    SL = sweep extreme +/- sl_buf*ATR; TP = tp_r*risk (or tp_atr*ATR)."""
    atr = bars._atrmap.get(atr_src, bars.atr15)
    if pool == "asia":
        lh, ll = asia_range(bars)
    elif pool == "london":
        lh = np.full(bars.ndays, np.nan); ll = np.full(bars.ndays, np.nan)
        for d in range(bars.ndays):
            a, e = bars.day_first[d], bars.day_last[d] + 1
            m = (bars.hour[a:e] >= 7) & (bars.hour[a:e] < 12)
            if m.sum() >= 12:
                lh[d] = bars.h[a:e][m].max(); ll[d] = bars.l[a:e][m].min()
    else:
        lh = bars.pdh; ll = bars.pdl
    tf_ok = bars.is_m15_close if tf_confirm == "m15" else (bars.is_m30_close if tf_confirm == "m30" else (bars.is_h1_close if tf_confirm == "h1" else np.ones(bars.n, dtype=bool)))
    sigs, sides, sls, tps = [], [], [], []
    for d in range(1, bars.ndays):
        if np.isnan(lh[d]) or np.isnan(ll[d]):
            continue
        a, e = bars.day_first[d], bars.day_last[d] + 1
        hrs = bars.hour[a:e]
        cand = np.flatnonzero((hrs >= h0) & (hrs < h1)) + a
        up_state = dn_state = 0
        up_ext = dn_ext = 0.0
        up_cnt = dn_cnt = 0
        for i in cand:
            ai = atr[i]
            if ai <= 0:
                continue
            if up_state == 0 and bars.h[i] > lh[d]:
                dep = bars.h[i] - lh[d]
                if min_depth_atr * ai <= dep <= max_depth_atr * ai:
                    up_state = 1; up_ext = bars.h[i]; up_cnt = 0
                elif dep > max_depth_atr * ai:
                    up_state = 3  # too deep -> ignore side for the day
            if dn_state == 0 and bars.l[i] < ll[d]:
                dep = ll[d] - bars.l[i]
                if min_depth_atr * ai <= dep <= max_depth_atr * ai:
                    dn_state = 1; dn_ext = bars.l[i]; dn_cnt = 0
                elif dep > max_depth_atr * ai:
                    dn_state = 3
            if up_state == 1:
                if not tf_ok[i]:
                    continue
                up_cnt += 1
                rngi = bars.h[i] - bars.l[i]
                close_pos = (bars.c[i] - bars.l[i]) / max(rngi, 1e-9)
                if bars.c[i] < lh[d] and up_cnt <= reclaim_bars and ((not require_reject) or close_pos <= 1.0 - min_rej_frac):
                    ent = bars.c[i]
                    sl = up_ext + sl_buf_atr * ai
                    risk = sl - ent
                    if 0 < risk <= max_risk_atr * ai:
                        tp = ent - (tp_r * risk if tp_atr <= 0 else tp_atr * ai)
                        if tp < ent:
                            sigs.append(i); sides.append(-1); sls.append(sl); tps.append(tp)
                    up_state = 2 if one_per_side else 0
                elif bars.c[i] > lh[d] + 0.5 * ai:
                    up_state = 2 if one_per_side else 0  # ran away -> no fade
                elif up_cnt > reclaim_bars:
                    up_state = 2 if one_per_side else 0
            if dn_state == 1:
                if not tf_ok[i]:
                    continue
                dn_cnt += 1
                rngi = bars.h[i] - bars.l[i]
                close_pos = (bars.c[i] - bars.l[i]) / max(rngi, 1e-9)
                if bars.c[i] > ll[d] and dn_cnt <= reclaim_bars and ((not require_reject) or close_pos >= min_rej_frac):
                    ent = bars.c[i]
                    sl = dn_ext - sl_buf_atr * ai
                    risk = ent - sl
                    if 0 < risk <= max_risk_atr * ai:
                        tp = ent + (tp_r * risk if tp_atr <= 0 else tp_atr * ai)
                        if tp > ent:
                            sigs.append(i); sides.append(1); sls.append(sl); tps.append(tp)
                    dn_state = 2 if one_per_side else 0
                elif bars.c[i] < ll[d] - 0.5 * ai:
                    dn_state = 2 if one_per_side else 0
                elif dn_cnt > reclaim_bars:
                    dn_state = 2 if one_per_side else 0
    return norm_sig(sigs, sides, sls, tps, hold, exit_hour)


# ---------------------------------------------------------------- C10 M15 RSI exhaustion fade
def c10_rsi_fade(bars, rth_hi=75.0, rth_lo=25.0, tf_confirm="m15", side_mode="short_only",
                 trend_mode="h4up", atr_src="m15", sl_mult=1.2, tp_r=0.6, hold=240, exit_hour=21,
                 h0=0, h1=24, cooldown_min=60, min_tp_usd=2.5, max_sl_usd=None):
    """When closed M15 bar RSI14 > rth_hi -> short (exhaustion); RSI14 < rth_lo -> long.
    TP = tp_r * risk, SL = sl_mult * ATR_M15. side_mode: short_only / long_only / both."""
    atr = bars._atrmap.get(atr_src, bars.atr15)
    r = m15_rsi_mapped(bars)
    tf_ok = bars.is_m15_close if tf_confirm == "m15" else (bars.is_m30_close if tf_confirm == "m30" else bars.is_h1_close)
    sigs, sides, sls, tps = [], [], [], []
    last_long = last_short = -10**12
    for i in range(60, bars.n):
        if not tf_ok[i] or not (h0 <= bars.hour[i] < h1):
            continue
        a = atr[i]
        if a <= 0:
            continue
        s = 0
        if r[i] >= rth_hi and side_mode in ("short_only", "both"):
            s = -1
        elif r[i] <= rth_lo and side_mode in ("long_only", "both"):
            s = 1
        if s == 0:
            continue
        if trend_mode == "h4up" and bars.h4_trend[i] < 0:
            continue
        if trend_mode == "h4dn" and bars.h4_trend[i] > 0:
            continue
        if trend_mode == "h1up" and bars.h1_trend[i] < 0:
            continue
        if trend_mode == "h1dn" and bars.h1_trend[i] > 0:
            continue
        if s > 0 and bars.ts[i] - last_long < cooldown_min * 60000:
            continue
        if s < 0 and bars.ts[i] - last_short < cooldown_min * 60000:
            continue
        ent = bars.c[i]
        sl = (ent - sl_mult * a) if s > 0 else (ent + sl_mult * a)
        risk = (ent - sl) if s > 0 else (sl - ent)
        if risk <= 0 or (max_sl_usd is not None and risk > max_sl_usd):
            continue
        tp = ent + s * tp_r * risk
        if abs(tp - ent) < min_tp_usd:
            continue
        sigs.append(i); sides.append(s); sls.append(sl); tps.append(tp)
        if s > 0:
            last_long = bars.ts[i]
        else:
            last_short = bars.ts[i]
    return norm_sig(sigs, sides, sls, tps, hold, exit_hour)
