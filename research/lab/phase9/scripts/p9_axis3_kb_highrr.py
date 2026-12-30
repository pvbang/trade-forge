"""Phase 9 — Axis 3: True High-RR Quantitative Mining of 55-File `KB_SYNTHESIS.md` (KB-1 .. KB-6).

All 6 models coded 100% objectively, strictly causal (shift >= 1), zero lookahead,
with tight structural SL (>= $2.50, small-account safe) + Ultra-Long TP / Exit Lab E1..E6:
  KB-1: Dual H4+D1 Trend + Liquidity Sweep -> CHoCH/CISD -> OTE (0.705) / FVG Midline Limit & Market
  KB-2: Inducement + Unmitigated OB / Flip-SNR (RBS/SBR) + Break & Retest (H4 -> M15)
  KB-3: Bollinger Bands (20, 2) Squeeze Breakout Riding Band & Middle-Band Pullback (M15/M30)
  KB-4: London+NY EMA Stack (5, 9, 13, 21, 200) + Pullback Rejection Runner (M15/M30)
  KB-5: Opening Range (London/COMEX/NY DST-aware) + Reclaim Entry after SL Hunt (Scarface/Yoshi)
  KB-6: Control-Shift Pin-Engulfing + 50% Body & NR7 Compression Breakout (M15/H1, Dual H4+D1)

Strict IS (2021-2024) ranking; saves results -> phase9/results/p9_axis3_kb_highrr.{txt,pkl}.
"""
import os
import sys
import time
import pickle
import datetime as dt
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p9lib import (
    P9_RES, YEARS, DAY, HOUR, M5, M15, M30,
    load_tf_bars, load_year_ticks_contig, _dst_table,
    sim_events_p9, exit_cfg, EXIT_LAB_PRESETS, convex_metrics, fmt_convex_row,
)
from p7lib import ema_mt5, atr_wilder


def _dual_trend_map(h4, d1, query_ts):
    t4 = h4["ts"].astype(np.int64) + 4 * HOUR
    e4f = ema_mt5(h4["c"], 20); e4s = ema_mt5(h4["c"], 50)
    d4 = np.where(e4f > e4s, 1, np.where(e4f < e4s, -1, 0)).astype(np.int8)

    td = d1["ts"].astype(np.int64) + DAY
    edf = ema_mt5(d1["c"], 20); eds = ema_mt5(d1["c"], 50)
    dd = np.where(edf > eds, 1, np.where(edf < eds, -1, 0)).astype(np.int8)

    j4 = np.searchsorted(t4, query_ts, side="right") - 1
    jd = np.searchsorted(td, query_ts, side="right") - 1
    out = np.zeros(len(query_ts), dtype=np.int8)
    for k in range(len(query_ts)):
        if j4[k] >= 55 and jd[k] >= 55 and d4[j4[k]] == dd[jd[k]] and d4[j4[k]] != 0:
            out[k] = d4[j4[k]]
    return out


def _pack(et, sd, sl, ref, trig=None, exp=None, ok=None):
    n = len(et)
    return dict(
        entry_ts=np.array(et, dtype=np.int64),
        side=np.array(sd, dtype=np.int8),
        sl=np.array(sl, dtype=np.float64),
        tp=np.zeros(n, dtype=np.float64),
        trig=np.zeros(n, dtype=np.float64) if trig is None else np.array(trig, dtype=np.float64),
        expire_ts=np.zeros(n, dtype=np.int64) if exp is None else np.array(exp, dtype=np.int64),
        ord_kind=np.zeros(n, dtype=np.int8) if ok is None else np.array(ok, dtype=np.int8),
        max_hold_ms=np.full(n, 7 * DAY, dtype=np.int64),
        ref=np.array(ref, dtype=np.float64),
    )


# ------------------------------------------------------------------------------
# KB-1: HTF Trend + Liquidity Sweep -> CHoCH/CISD -> OTE (0.705) / Market
# ------------------------------------------------------------------------------
def build_kb1_sweep_ote(m15, h4, d1, entry_mode="market"):
    t = m15["ts"].astype(np.int64)
    o, h, l, c = m15["o"], m15["h"], m15["l"], m15["c"]
    a = atr_wilder(h, l, c, 14)
    dec_ts = t + M15
    tdir = _dual_trend_map(h4, d1, dec_ts)

    et, sd, sl, ref, tr, ex, ok = [], [], [], [], [], [], []
    for i in range(25, len(t) - 1):
        d = tdir[i]
        if d == 0 or not np.isfinite(a[i]) or a[i] <= 0.5:
            continue
        uh = int((dec_ts[i] // HOUR) % 24)
        if uh >= 21:
            continue
        # Prior 16-bar swing low/high (bars i-18..i-2, strictly before bar i-1)
        if d > 0:
            sw_lo = np.min(l[i - 18:i - 1])
            # Bar i-1 or i swept below sw_lo, and bar i closed back above sw_lo + bullish CISD (close > open[i-1])
            swept = (l[i - 1] < sw_lo) or (l[i] < sw_lo)
            reclaim = (c[i] > sw_lo) and (c[i] > o[i]) and (c[i] > max(o[i - 1], c[i - 1]))
            if swept and reclaim:
                sweep_low = min(l[i - 1], l[i])
                sl_px = sweep_low - 0.15 * a[i]
                if entry_mode == "market":
                    if (c[i] - sl_px) >= 2.50 and (c[i] - sl_px) <= c[i] * 0.0045:
                        et.append(dec_ts[i]); sd.append(1); sl.append(sl_px); ref.append(c[i])
                        tr.append(0.0); ex.append(0); ok.append(0)
                else:
                    # OTE 0.618 retracement of displacement [sweep_low .. h[i]]
                    lim = h[i] - 0.618 * (h[i] - sweep_low)
                    if lim < c[i] and (lim - sl_px) >= 2.50 and (lim - sl_px) <= c[i] * 0.0040:
                        et.append(dec_ts[i]); sd.append(1); sl.append(sl_px); ref.append(lim)
                        tr.append(lim); ex.append(dec_ts[i] + 16 * M15); ok.append(2)
        else:
            sw_hi = np.max(h[i - 18:i - 1])
            swept = (h[i - 1] > sw_hi) or (h[i] > sw_hi)
            reclaim = (c[i] < sw_hi) and (c[i] < o[i]) and (c[i] < min(o[i - 1], c[i - 1]))
            if swept and reclaim:
                sweep_hi = max(h[i - 1], h[i])
                sl_px = sweep_hi + 0.15 * a[i]
                if entry_mode == "market":
                    if (sl_px - c[i]) >= 2.50 and (sl_px - c[i]) <= c[i] * 0.0045:
                        et.append(dec_ts[i]); sd.append(-1); sl.append(sl_px); ref.append(c[i])
                        tr.append(0.0); ex.append(0); ok.append(0)
                else:
                    lim = l[i] + 0.618 * (sweep_hi - l[i])
                    if lim > c[i] and (sl_px - lim) >= 2.50 and (sl_px - lim) <= c[i] * 0.0040:
                        et.append(dec_ts[i]); sd.append(-1); sl.append(sl_px); ref.append(lim)
                        tr.append(lim); ex.append(dec_ts[i] + 16 * M15); ok.append(2)
    return _pack(et, sd, sl, ref, tr, ex, ok)


# ------------------------------------------------------------------------------
# KB-2: Unmitigated OB / Flip-SNR (RBS/SBR) + Break & Retest
# ------------------------------------------------------------------------------
def build_kb2_ob_flip(m15, h4, d1, entry_mode="limit"):
    t = m15["ts"].astype(np.int64)
    o, h, l, c = m15["o"], m15["h"], m15["l"], m15["c"]
    a = atr_wilder(h, l, c, 14)
    dec_ts = t + M15
    tdir = _dual_trend_map(h4, d1, dec_ts)

    et, sd, sl, ref, tr, ex, ok = [], [], [], [], [], [], []
    for i in range(20, len(t) - 1):
        d = tdir[i]
        if d == 0 or not np.isfinite(a[i]) or a[i] <= 0.5:
            continue
        uh = int((dec_ts[i] // HOUR) % 24)
        if uh >= 21:
            continue
        body = abs(c[i] - o[i])
        if d > 0:
            # Impulse BOS bar i: bullish body >= 1.3*ATR closing above prior 12-bar high, bar i-1 bearish OB
            prior_hi = np.max(h[i - 12:i])
            if c[i] > o[i] and body >= 1.3 * a[i] and c[i] > prior_hi and c[i - 1] < o[i - 1]:
                # Flip-SNR / OB top
                zone_px = max(prior_hi, o[i - 1])
                sl_px = l[i - 1] - 0.15 * a[i]
                if entry_mode == "limit":
                    if zone_px < c[i] and (zone_px - sl_px) >= 2.50 and (zone_px - sl_px) <= c[i] * 0.0040:
                        et.append(dec_ts[i]); sd.append(1); sl.append(sl_px); ref.append(zone_px)
                        tr.append(zone_px); ex.append(dec_ts[i] + 24 * M15); ok.append(2)
                else:
                    if (c[i] - sl_px) >= 2.50 and (c[i] - sl_px) <= c[i] * 0.0045:
                        et.append(dec_ts[i]); sd.append(1); sl.append(sl_px); ref.append(c[i])
                        tr.append(0.0); ex.append(0); ok.append(0)
        else:
            prior_lo = np.min(l[i - 12:i])
            if c[i] < o[i] and body >= 1.3 * a[i] and c[i] < prior_lo and c[i - 1] > o[i - 1]:
                zone_px = min(prior_lo, o[i - 1])
                sl_px = h[i - 1] + 0.15 * a[i]
                if entry_mode == "limit":
                    if zone_px > c[i] and (sl_px - zone_px) >= 2.50 and (sl_px - zone_px) <= c[i] * 0.0040:
                        et.append(dec_ts[i]); sd.append(-1); sl.append(sl_px); ref.append(zone_px)
                        tr.append(zone_px); ex.append(dec_ts[i] + 24 * M15); ok.append(2)
                else:
                    if (sl_px - c[i]) >= 2.50 and (sl_px - c[i]) <= c[i] * 0.0045:
                        et.append(dec_ts[i]); sd.append(-1); sl.append(sl_px); ref.append(c[i])
                        tr.append(0.0); ex.append(0); ok.append(0)
    return _pack(et, sd, sl, ref, tr, ex, ok)


# ------------------------------------------------------------------------------
# KB-3: Bollinger Bands (20, 2) Squeeze Breakout & Middle-Band Pullback
# ------------------------------------------------------------------------------
def build_kb3_bb(bars, tf_ms, h4, d1, variant="squeeze_brk"):
    t = bars["ts"].astype(np.int64)
    o, h, l, c = bars["o"], bars["h"], bars["l"], bars["c"]
    a = atr_wilder(h, l, c, 14)
    dec_ts = t + tf_ms
    tdir = _dual_trend_map(h4, d1, dec_ts)

    n = len(c)
    sma = np.full(n, np.nan); std = np.full(n, np.nan); bw = np.full(n, np.nan)
    for i in range(20, n):
        w = c[i - 19:i + 1]
        m = np.mean(w); s = np.std(w)
        sma[i] = m; std[i] = s
        bw[i] = (4.0 * s / m) if m > 0 else np.nan

    et, sd, sl, ref = [], [], [], []
    for i in range(120, n - 1):
        d = tdir[i]
        if d == 0 or not np.isfinite(a[i]) or not np.isfinite(bw[i]) or a[i] <= 0.5:
            continue
        uh = int((dec_ts[i] // HOUR) % 24)
        if uh >= 21:
            continue
        up = sma[i] + 2.0 * std[i]; dn = sma[i] - 2.0 * std[i]
        if variant == "squeeze_brk":
            # Prior bar was squeezed (bw[i-1] <= p35 of prior 100 bars), bar i breaks band in Dual trend
            bwin = bw[i - 101:i - 1]
            if not np.all(np.isfinite(bwin)):
                continue
            if bw[i - 1] > np.percentile(bwin, 35):
                continue
            if d > 0 and c[i] > up and c[i - 1] <= (sma[i - 1] + 2.0 * std[i - 1]):
                sl_px = max(sma[i], l[i] - 0.2 * a[i])
                if (c[i] - sl_px) < 2.50:
                    sl_px = c[i] - max(2.50, 1.2 * a[i])
                if (c[i] - sl_px) <= c[i] * 0.0045:
                    et.append(dec_ts[i]); sd.append(1); sl.append(sl_px); ref.append(c[i])
            elif d < 0 and c[i] < dn and c[i - 1] >= (sma[i - 1] - 2.0 * std[i - 1]):
                sl_px = min(sma[i], h[i] + 0.2 * a[i])
                if (sl_px - c[i]) < 2.50:
                    sl_px = c[i] + max(2.50, 1.2 * a[i])
                if (sl_px - c[i]) <= c[i] * 0.0045:
                    et.append(dec_ts[i]); sd.append(-1); sl.append(sl_px); ref.append(c[i])
        else:
            # Middle-band pullback rejection in Dual H4+D1 trend
            if d > 0 and l[i] <= sma[i] and c[i] > sma[i] and c[i] > o[i]:
                sl_px = min(l[i], l[i - 1]) - 0.2 * a[i]
                if 2.50 <= (c[i] - sl_px) <= c[i] * 0.0040:
                    et.append(dec_ts[i]); sd.append(1); sl.append(sl_px); ref.append(c[i])
            elif d < 0 and h[i] >= sma[i] and c[i] < sma[i] and c[i] < o[i]:
                sl_px = max(h[i], h[i - 1]) + 0.2 * a[i]
                if 2.50 <= (sl_px - c[i]) <= c[i] * 0.0040:
                    et.append(dec_ts[i]); sd.append(-1); sl.append(sl_px); ref.append(c[i])
    return _pack(et, sd, sl, ref)


# ------------------------------------------------------------------------------
# KB-4: London+NY EMA Stack (5, 9, 13, 21, 200) Pullback Rejection
# ------------------------------------------------------------------------------
def build_kb4_ema_stack(bars, tf_ms, sess_lo=7, sess_hi=17):
    t = bars["ts"].astype(np.int64)
    o, h, l, c = bars["o"], bars["h"], bars["l"], bars["c"]
    a = atr_wilder(h, l, c, 14)
    e5 = ema_mt5(c, 5); e9 = ema_mt5(c, 9); e13 = ema_mt5(c, 13); e21 = ema_mt5(c, 21); e200 = ema_mt5(c, 200)
    dec_ts = t + tf_ms
    et, sd, sl, ref = [], [], [], []
    for i in range(210, len(t) - 1):
        uh = int((dec_ts[i] // HOUR) % 24)
        if uh < sess_lo or uh >= sess_hi:
            continue
        if not np.isfinite(a[i]) or a[i] <= 0.5:
            continue
        bull_stack = (e5[i] > e9[i] > e13[i] > e21[i] > e200[i])
        bear_stack = (e5[i] < e9[i] < e13[i] < e21[i] < e200[i])
        if bull_stack and l[i] <= e9[i] and l[i] >= e21[i] - 0.5 * a[i] and c[i] > o[i] and c[i] > e5[i]:
            sl_px = min(l[i], e21[i]) - 0.20 * a[i]
            if 2.50 <= (c[i] - sl_px) <= c[i] * 0.0040:
                et.append(dec_ts[i]); sd.append(1); sl.append(sl_px); ref.append(c[i])
        elif bear_stack and h[i] >= e9[i] and h[i] <= e21[i] + 0.5 * a[i] and c[i] < o[i] and c[i] < e5[i]:
            sl_px = max(h[i], e21[i]) + 0.20 * a[i]
            if 2.50 <= (sl_px - c[i]) <= c[i] * 0.0040:
                et.append(dec_ts[i]); sd.append(-1); sl.append(sl_px); ref.append(c[i])
    return _pack(et, sd, sl, ref)


# ------------------------------------------------------------------------------
# KB-5: Opening Range (London/COMEX/NY) + Reclaim Entry after SL Hunt
# ------------------------------------------------------------------------------
def build_kb5_or_reclaim(m15, h4, d1, use_trend=True):
    t = m15["ts"].astype(np.int64)
    o, h, l, c = m15["o"], m15["h"], m15["l"], m15["c"]
    a = atr_wilder(h, l, c, 14)
    dec_ts = t + M15
    tdir = _dual_trend_map(h4, d1, dec_ts)
    dst = _dst_table()

    # Track London OR (08:00 UTC) and NY/COMEX OR (13:30 UTC winter / 12:30 UTC summer)
    et, sd, sl, ref = [], [], [], []
    or_hi = -1.0; or_lo = -1.0; or_active_until = 0
    for i in range(20, len(t) - 1):
        day_i = int(t[i] // DAY)
        is_dst = (0 <= day_i < len(dst) and dst[day_i] > 0)
        hm = int((t[i] % DAY) // 60000)
        ny_or_m = (12 * 60 + 30) if is_dst else (13 * 60 + 30)
        if hm == 8 * 60 or hm == ny_or_m:
            or_hi = h[i]; or_lo = l[i]; or_active_until = dec_ts[i] + 3 * HOUR
            continue
        if dec_ts[i] > or_active_until or or_hi <= 0.0 or not np.isfinite(a[i]) or a[i] <= 0.5:
            continue
        d = tdir[i]
        # Bullish SL-hunt reclaim: bar i swept below or_lo and closed back inside (> or_lo) bullish
        if l[i] < or_lo and c[i] > or_lo and c[i] > o[i]:
            if (not use_trend) or d >= 0:
                sl_px = l[i] - 0.15 * a[i]
                if 2.50 <= (c[i] - sl_px) <= c[i] * 0.0040:
                    et.append(dec_ts[i]); sd.append(1); sl.append(sl_px); ref.append(c[i])
                    or_active_until = 0
        # Bearish SL-hunt reclaim: bar i swept above or_hi and closed back inside (< or_hi) bearish
        elif h[i] > or_hi and c[i] < or_hi and c[i] < o[i]:
            if (not use_trend) or d <= 0:
                sl_px = h[i] + 0.15 * a[i]
                if 2.50 <= (sl_px - c[i]) <= c[i] * 0.0040:
                    et.append(dec_ts[i]); sd.append(-1); sl.append(sl_px); ref.append(c[i])
                    or_active_until = 0
    return _pack(et, sd, sl, ref)


# ------------------------------------------------------------------------------
# KB-6: Control-Shift Pin-Engulfing & NR7 Compression Breakout (Dual H4+D1)
# ------------------------------------------------------------------------------
def build_kb6_engulf_nr7(bars, tf_ms, h4, d1, variant="pin_engulf"):
    t = bars["ts"].astype(np.int64)
    o, h, l, c = bars["o"], bars["h"], bars["l"], bars["c"]
    a = atr_wilder(h, l, c, 14)
    dec_ts = t + tf_ms
    tdir = _dual_trend_map(h4, d1, dec_ts)
    rng = h - l

    et, sd, sl, ref, tr, ex, ok = [], [], [], [], [], [], []
    for i in range(20, len(t) - 1):
        d = tdir[i]
        if d == 0 or not np.isfinite(a[i]) or a[i] <= 0.5:
            continue
        uh = int((dec_ts[i] // HOUR) % 24)
        if uh >= 21:
            continue
        if variant == "pin_engulf":
            b1 = abs(c[i] - o[i]); b2 = abs(c[i - 1] - o[i - 1])
            if d > 0 and c[i] > o[i] and c[i - 1] < o[i - 1] and b1 >= 1.5 * max(b2, 0.2 * a[i]) and c[i] > h[i - 1]:
                sl_px = min(l[i], l[i - 1]) - 0.15 * a[i]
                if 2.50 <= (c[i] - sl_px) <= c[i] * 0.0045:
                    et.append(dec_ts[i]); sd.append(1); sl.append(sl_px); ref.append(c[i])
                    tr.append(0.0); ex.append(0); ok.append(0)
            elif d < 0 and c[i] < o[i] and c[i - 1] > o[i - 1] and b1 >= 1.5 * max(b2, 0.2 * a[i]) and c[i] < l[i - 1]:
                sl_px = max(h[i], h[i - 1]) + 0.15 * a[i]
                if 2.50 <= (sl_px - c[i]) <= c[i] * 0.0045:
                    et.append(dec_ts[i]); sd.append(-1); sl.append(sl_px); ref.append(c[i])
                    tr.append(0.0); ex.append(0); ok.append(0)
        else:
            # NR7 narrowest range of last 7 bars -> stop breakout in Dual H4+D1 direction
            if rng[i] <= np.min(rng[i - 6:i + 1]) and rng[i] >= 0.25 * a[i]:
                if d > 0:
                    trig_px = h[i] + 0.05 * a[i]
                    sl_px = l[i] - 0.20 * a[i]
                    if (trig_px - sl_px) < 2.50:
                        sl_px = trig_px - 2.50
                    if (trig_px - sl_px) <= trig_px * 0.0040:
                        et.append(dec_ts[i]); sd.append(1); sl.append(sl_px); ref.append(trig_px)
                        tr.append(trig_px); ex.append(dec_ts[i] + 6 * tf_ms); ok.append(1)
                else:
                    trig_px = l[i] - 0.05 * a[i]
                    sl_px = h[i] + 0.20 * a[i]
                    if (sl_px - trig_px) < 2.50:
                        sl_px = trig_px + 2.50
                    if (sl_px - trig_px) <= trig_px * 0.0040:
                        et.append(dec_ts[i]); sd.append(-1); sl.append(sl_px); ref.append(trig_px)
                        tr.append(trig_px); ex.append(dec_ts[i] + 6 * tf_ms); ok.append(1)
    return _pack(et, sd, sl, ref, tr, ex, ok)


def main():
    t0 = time.time()
    lines = []
    def log(s=""):
        lines.append(s)
        print(s, flush=True)

    log("=" * 150)
    log("PHASE 9 — AXIS 3: 55-FILE KB_SYNTHESIS.md HIGH-RR QUANTITATIVE MINING (KB-1..KB-6, XAUUSD 2021-2026)")
    log("=" * 150)

    m15 = load_tf_bars("XAUUSD", "M15")
    m30 = load_tf_bars("XAUUSD", "M30")
    h1 = load_tf_bars("XAUUSD", "H1")
    h4 = load_tf_bars("XAUUSD", "H4")
    d1 = load_tf_bars("XAUUSD", "D1")
    tick_cache = {("XAUUSD", yr): load_year_ticks_contig("XAUUSD", yr) for yr in YEARS}

    a15 = np.nan_to_num(atr_wilder(m15["h"], m15["l"], m15["c"], 14), nan=0.0)
    bar_m15 = (m15["ts"].astype(np.int64) + M15, m15["c"].astype(np.float64),
               m15["h"].astype(np.float64), m15["l"].astype(np.float64), a15)

    models = [
        ("KB1_Sweep_Mkt",     build_kb1_sweep_ote(m15, h4, d1, "market")),
        ("KB1_Sweep_OTE_Lim", build_kb1_sweep_ote(m15, h4, d1, "limit")),
        ("KB2_OB_Flip_Lim",   build_kb2_ob_flip(m15, h4, d1, "limit")),
        ("KB2_OB_Flip_Mkt",   build_kb2_ob_flip(m15, h4, d1, "market")),
        ("KB3_BB_Sqz_M15",    build_kb3_bb(m15, M15, h4, d1, "squeeze_brk")),
        ("KB3_BB_Mid_M15",    build_kb3_bb(m15, M15, h4, d1, "mid_pb")),
        ("KB3_BB_Sqz_M30",    build_kb3_bb(m30, M30, h4, d1, "squeeze_brk")),
        ("KB4_EMAStack_M15",  build_kb4_ema_stack(m15, M15)),
        ("KB4_EMAStack_M30",  build_kb4_ema_stack(m30, M30)),
        ("KB5_OR_Reclaim_T1", build_kb5_or_reclaim(m15, h4, d1, True)),
        ("KB5_OR_Reclaim_T0", build_kb5_or_reclaim(m15, h4, d1, False)),
        ("KB6_PinEngulf_M15", build_kb6_engulf_nr7(m15, M15, h4, d1, "pin_engulf")),
        ("KB6_NR7_M15",       build_kb6_engulf_nr7(m15, M15, h4, d1, "nr7")),
        ("KB6_NR7_H1",        build_kb6_engulf_nr7(h1, HOUR, h4, d1, "nr7")),
    ]

    all_rows = []
    saved = {}
    for mnm, ev in models:
        log(f"\n--- {mnm} (raw signals={len(ev['entry_ts'])}) ---")
        for enam in ("E1_TP8", "E2_BE12_TP10", "E3_Lad_Ch35", "E4_P30@25_Ch", "E6_Pyr_Ch30"):
            ec = EXIT_LAB_PRESETS[enam]
            tr1 = sim_events_p9(ev, "XAUUSD", cost_mult=1.0, exit_spec=ec, max_pos=2,
                                cooldown_ms=2 * HOUR, bar_ctx=bar_m15, tick_cache=tick_cache)
            tr2 = sim_events_p9(ev, "XAUUSD", cost_mult=2.0, exit_spec=ec, max_pos=2,
                                cooldown_ms=2 * HOUR, bar_ctx=bar_m15, tick_cache=tick_cache)
            m1 = convex_metrics(tr1); m2 = convex_metrics(tr2)
            full_nm = f"{mnm}_{enam}"
            log("  " + fmt_convex_row(full_nm, tr1) + f" | S2x={m2['net_r']:+6.1f}(PF{m2['pf']:.2f},PosY{m2['pos_years']}/6)")
            if m1["is_n"] >= 60 and m1["is_net"] > 10.0:
                sc = m1["is_net"] * min(m1["is_pf"], 3.0) / max(m1["maxdd_r"], 5.0)
                all_rows.append((sc, full_nm, tr1, tr2))

    all_rows.sort(key=lambda x: x[0], reverse=True)
    log("\n=== TOP 10 AXIS 3 KB CANDIDATES (STRICTLY BY IS 2021-2024 SCORE) ===")
    for sc, nm, tr1, tr2 in all_rows[:10]:
        m2 = convex_metrics(tr2)
        log("  " + fmt_convex_row(nm, tr1) + f" | S2x={m2['net_r']:+6.1f}(PF{m2['pf']:.2f})")
        saved[nm] = (tr1, tr2)

    log(f"\n[Axis 3 completed in {time.time() - t0:.1f}s]")
    with open(os.path.join(P9_RES, "p9_axis3_kb_highrr.txt"), "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    with open(os.path.join(P9_RES, "p9_axis3_kb_highrr.pkl"), "wb") as f:
        pickle.dump(saved, f)


if __name__ == "__main__":
    main()
