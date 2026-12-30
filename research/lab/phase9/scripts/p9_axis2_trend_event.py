"""Phase 9 — Axis 2: Trend Pullback ATR Forensic Surgery & Phase 7 Event-Driven High-RR Completion.

Part 2A:
  1. 100% faithful replica of `ea/QuantumNeon/TrendEngine.mqh` reconciling:
     - MT5 2026 Model=4 (`v119_trend_d100_report.htm`: 95 trades, PF 2.35, WR 47.4%, AvgW/L 2.63x)
     - Phase 4 bug (`p4_trend_faithful.py`: no max_pos=1, no extra_spread!)
     - Phase 8 bug (`p8_v119_stagnation_audit.py`: 4 wrong entry rules + M5 trail!)
  2. Surgical Upgrade (strictly IS 2021-2024 ranked):
     - Digit-agnostic spread & ATR floors
     - HTF trend variants: H1(50/100), Dual H4(20/50)+D1(20/50), H1+H4
     - Session expansion: 12-20 UTC, 07-20 UTC, 00-20 UTC
     - Tight LTF structural SL + remove 96-bar runner cap + full Exit Lab E1..E6 (incl. E6 Pyramiding)
Part 2B:
  Finish Phase 7's unfinished Event-Driven High-RR engines (`EvM30Brk_DualH4D1`, `EvPass0_DualH4D1`,
  `EvSarFlip_DualH4D1`, `EvM15Brk_DualH4D1`) with Tight Structural / LTF SL (~$10-$22 instead of ~$50)
  + Ultra-Long TP / Exit Lab E1..E6.

Saves results -> phase9/results/p9_axis2_trend_event.{txt,pkl}.
"""
import os
import sys
import time
import pickle
import datetime as dt
import numpy as np
from numba import njit

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p9lib import (
    P9_RES, YEARS, YEAR_BOUNDS, DAY, HOUR, M5, M15, M30,
    load_tf_bars, load_year_ticks_contig, p8_stress_cost,
    sim_events_p9, exit_cfg, EXIT_LAB_PRESETS, convex_metrics, fmt_convex_row,
    _calc_nights, _dst_table,
)
from p7lib import prep_iron_context, ema_mt5, atr_wilder


@njit(cache=True)
def _sim_trend_exact_year(
    ts, bid, ask, t15_close, c15, a15,
    entry_ts, side, sl, max_hold_ms,
    slip_e, slip_x, comm_rt, swap_night, extra_spread, dst, triple,
    trail_start_r, trail_mult, tighten, max_pos, spread_cap,
):
    """Exact M15-close-bar ATR trail matching TrendEngine.mqh (WITH extra_spread & max_pos=1!)."""
    n = len(ts); ne = len(entry_ts); n15 = len(t15_close)
    out = np.zeros((ne, 7), dtype=np.float64)  # fill_ts, exit_ts, entry, exit, rsn, risk, R
    out[:, 4] = -1.0
    last_exit_ts = -1000000000000
    for k in range(ne):
        et = entry_ts[k]
        if max_pos == 1 and et < last_exit_ts:
            continue
        i0 = np.searchsorted(ts, et, side="left")
        if i0 >= n:
            continue
        if spread_cap > 0.0 and (float(ask[i0]) - float(bid[i0])) > spread_cap:
            continue
        sd = side[k]
        entry = (float(ask[i0]) + slip_e) if sd > 0 else (float(bid[i0]) - slip_e)
        risk = (entry - sl[k]) if sd > 0 else (sl[k] - entry)
        if risk <= 1e-9:
            continue
        cur_sl = sl[k]
        ets = ts[i0]
        jb = np.searchsorted(t15_close, ets, side="right") - 1
        for i in range(i0, n):
            t = ts[i]; b = float(bid[i]); a = float(ask[i])
            # 1. SL check
            if (sd > 0 and b <= cur_sl) or (sd < 0 and a >= cur_sl):
                ex = (cur_sl - slip_x) if sd > 0 else (cur_sl + slip_x)
                ng = _calc_nights(ets, t, dst, triple)
                pnl = (ex - entry) * sd - comm_rt - swap_night * ng - extra_spread
                out[k, 0] = ets; out[k, 1] = t; out[k, 2] = entry; out[k, 3] = ex
                out[k, 4] = 0; out[k, 5] = risk; out[k, 6] = pnl / risk
                last_exit_ts = t
                break
            # 2. Time exit (96 M15 bars)
            if max_hold_ms > 0 and (t - ets) >= max_hold_ms:
                ex = (b - slip_x) if sd > 0 else (a + slip_x)
                ng = _calc_nights(ets, t, dst, triple)
                pnl = (ex - entry) * sd - comm_rt - swap_night * ng - extra_spread
                out[k, 0] = ets; out[k, 1] = t; out[k, 2] = entry; out[k, 3] = ex
                out[k, 4] = 2; out[k, 5] = risk; out[k, 6] = pnl / risk
                last_exit_ts = t
                break
            # 3. Closed M15 bar ATR trail (ref = bar close, from +0.5R)
            while jb + 1 < n15 and t15_close[jb + 1] <= t:
                jb += 1
                ref = c15[jb]; a14 = a15[jb]
                if a14 > 0.0:
                    rm = (ref - entry) * sd / risk
                    if rm >= trail_start_r:
                        nsl = (ref - trail_mult * a14) if sd > 0 else (ref + trail_mult * a14)
                        if (sd > 0 and nsl > cur_sl + tighten and nsl < b) or (sd < 0 and nsl < cur_sl - tighten and nsl > a):
                            cur_sl = nsl
    return out


def build_trend_events(m15, h1, h4, d1, htf_mode="h1_orig", sess_lo=12, sess_hi=20,
                       sl_buf_atr=0.25, max_ext_atr=1.5, atr_ratio_min=1.0,
                       require_reclaim_hl=True, sl_cap_pct=0.0):
    """Build strictly causal Trend Pullback events (exact TrendEngine.mqh when htf_mode='h1_orig')."""
    t15 = m15["ts"].astype(np.int64)
    o15, h15, l15, c15 = m15["o"], m15["h"], m15["l"], m15["c"]
    a14 = atr_wilder(h15, l15, c15, 14)
    a50 = atr_wilder(h15, l15, c15, 50)
    e20 = ema_mt5(c15, 20)

    t1 = h1["ts"].astype(np.int64)
    c1, h1h, l1h = h1["c"], h1["h"], h1["l"]
    h1_e50 = ema_mt5(c1, 50)
    h1_e100 = ema_mt5(c1, 100)
    h1_a14 = atr_wilder(h1h, l1h, c1, 14)

    t4 = h4["ts"].astype(np.int64); c4 = h4["c"]
    h4_e20 = ema_mt5(c4, 20); h4_e50 = ema_mt5(c4, 50)
    td = d1["ts"].astype(np.int64); cd = d1["c"]
    d1_e20 = ema_mt5(cd, 20); d1_e50 = ema_mt5(cd, 50)

    h1_cts = t1 + HOUR
    h4_cts = t4 + 4 * HOUR
    d1_cts = td + DAY

    et_l, sd_l, sl_l, ref_l = [], [], [], []
    for i in range(60, len(t15) - 1):
        dec = int(t15[i] + M15)
        uh = int((dec // HOUR) % 24)
        if uh >= 21 or uh < sess_lo or uh >= sess_hi:
            continue
        ai = a14[i]; aslow = a50[i]
        if not (np.isfinite(ai) and np.isfinite(aslow) and ai > 0.5 and aslow > 0.0):
            continue
        if atr_ratio_min > 0.0 and (ai / aslow) < atr_ratio_min:
            continue

        bias = 0
        if htf_mode == "h1_orig":
            j1 = int(np.searchsorted(h1_cts, dec, side="right")) - 1
            if j1 < 105 or not np.isfinite(h1_a14[j1]) or h1_a14[j1] <= 0.0:
                continue
            hc = c1[j1]; ef = h1_e50[j1]; es = h1_e100[j1]; ef3 = h1_e50[j1 - 3]
            if hc > ef and ef > es and ef > ef3:
                bias = 1
            elif hc < ef and ef < es and ef < ef3:
                bias = -1
            if bias != 0 and abs(hc - ef) / h1_a14[j1] < 0.8:
                bias = 0
        elif htf_mode == "dual_h4_d1":
            j4 = int(np.searchsorted(h4_cts, dec, side="right")) - 1
            jd = int(np.searchsorted(d1_cts, dec, side="right")) - 1
            if j4 < 55 or jd < 55:
                continue
            b4 = 1 if h4_e20[j4] > h4_e50[j4] else (-1 if h4_e20[j4] < h4_e50[j4] else 0)
            bd = 1 if d1_e20[jd] > d1_e50[jd] else (-1 if d1_e20[jd] < d1_e50[jd] else 0)
            if b4 == bd and b4 != 0:
                bias = b4
        elif htf_mode == "h1_plus_h4":
            j1 = int(np.searchsorted(h1_cts, dec, side="right")) - 1
            j4 = int(np.searchsorted(h4_cts, dec, side="right")) - 1
            if j1 < 105 or j4 < 55:
                continue
            b1 = 1 if (c1[j1] > h1_e50[j1] and h1_e50[j1] > h1_e100[j1]) else (-1 if (c1[j1] < h1_e50[j1] and h1_e50[j1] < h1_e100[j1]) else 0)
            b4 = 1 if h4_e20[j4] > h4_e50[j4] else (-1 if h4_e20[j4] < h4_e50[j4] else 0)
            if b1 == b4 and b1 != 0:
                bias = b1

        if bias == 0:
            continue

        if bias > 0:
            touch = (l15[i - 1] <= e20[i - 1])
            reclaim = (c15[i] > o15[i] and c15[i] > e20[i])
            notext = (c15[i] - e20[i]) <= max_ext_atr * ai
            rechl = (c15[i] > h15[i - 1]) if require_reclaim_hl else True
            if touch and reclaim and notext and rechl:
                sl = min(l15[i], l15[i - 1]) - sl_buf_atr * ai
                sld = c15[i] - sl
                if sld < 2.50:
                    sl = c15[i] - 2.50
                elif sl_cap_pct > 0.0 and sld > c15[i] * sl_cap_pct / 100.0:
                    continue
                et_l.append(dec); sd_l.append(1); sl_l.append(sl); ref_l.append(c15[i])
        else:
            touch = (h15[i - 1] >= e20[i - 1])
            reclaim = (c15[i] < o15[i] and c15[i] < e20[i])
            notext = (e20[i] - c15[i]) <= max_ext_atr * ai
            rechl = (c15[i] < l15[i - 1]) if require_reclaim_hl else True
            if touch and reclaim and notext and rechl:
                sl = max(h15[i], h15[i - 1]) + sl_buf_atr * ai
                sld = sl - c15[i]
                if sld < 2.50:
                    sl = c15[i] + 2.50
                elif sl_cap_pct > 0.0 and sld > c15[i] * sl_cap_pct / 100.0:
                    continue
                et_l.append(dec); sd_l.append(-1); sl_l.append(sl); ref_l.append(c15[i])

    return dict(
        entry_ts=np.array(et_l, dtype=np.int64),
        side=np.array(sd_l, dtype=np.int8),
        sl=np.array(sl_l, dtype=np.float64),
        tp=np.zeros(len(et_l), dtype=np.float64),
        max_hold_ms=np.full(len(et_l), 7 * DAY, dtype=np.int64),
        ref=np.array(ref_l, dtype=np.float64),
    )


def run_trend_exact(ev, m15, tick_cache, cost_mult=1.0, max_pos=1, spread_cap=0.60, max_hold_bars=96):
    t15_c = m15["ts"].astype(np.int64) + M15
    c15 = m15["c"].astype(np.float64)
    a15 = np.nan_to_num(atr_wilder(m15["h"], m15["l"], c15, 14), nan=0.0)
    c = p8_stress_cost("XAUUSD", cost_mult)
    dst = _dst_table()
    et = ev["entry_ts"]; sd = ev["side"]; sl = ev["sl"]
    yrs = np.array([dt.datetime.fromtimestamp(int(t) / 1000.0, dt.timezone.utc).year for t in et])
    trades = []
    for yr in YEARS:
        idx = np.flatnonzero(yrs == yr)
        if len(idx) == 0:
            continue
        ts, bid, ask = tick_cache[("XAUUSD", yr)]
        res = _sim_trend_exact_year(
            ts, bid, ask, t15_c, c15, a15,
            et[idx], sd[idx], sl[idx], int(max_hold_bars * M15),
            float(c["slip_entry"]), float(c["slip_exit"]), float(c["comm_round_turn"]),
            float(c["swap_night"]), float(c.get("extra_spread", 0.0)), dst, float(c.get("triple_swap", 1.0)),
            0.5, 2.5, 0.20, int(max_pos), float(spread_cap),
        )
        ylo, yhi = YEAR_BOUNDS[yr]
        for j in range(len(idx)):
            if res[j, 4] < 0:
                continue
            ft = int(res[j, 0])
            if ft < ylo or ft >= yhi:
                continue
            trades.append(dict(
                entry_ts=ft, exit_ts=int(res[j, 1]), side=int(sd[idx[j]]),
                entry=float(res[j, 2]), exit=float(res[j, 3]), reason=int(res[j, 4]),
                risk=float(res[j, 5]), R=float(res[j, 6]),
            ))
    trades.sort(key=lambda x: x["exit_ts"])
    return trades


# ==============================================================================
# PART 2B: PHASE 7 EVENT-DRIVEN HIGH-RR WITH TIGHT STRUCTURAL / LTF SL
# ==============================================================================
def build_event_highrr(ctx_p7, m15, kind="ev_m30_brk", sl_mode="atr_h1_08", sess_filter="all"):
    """Build Phase 7's unfinished Event-Driven High-RR setups (Dual H4+D1 trend) with TIGHT SL."""
    t15 = m15["ts"].astype(np.int64)
    o15, h15, l15, c15 = m15["o"], m15["h"], m15["l"], m15["c"]
    a15 = atr_wilder(h15, l15, c15, 14)

    # M30 bars & H1/H4/D1 from p7 context
    m30 = ctx_p7["m30"]
    t30 = m30["ts"].astype(np.int64)
    h30, l30, c30 = m30["h"], m30["l"], m30["c"]

    h1 = ctx_p7["h1"]
    h1_cts = h1["ts"].astype(np.int64) + HOUR
    a1h = ctx_p7["atr1h_w"]

    h4 = ctx_p7["h4"]
    h4_cts = h4["ts"].astype(np.int64) + 4 * HOUR
    h4_e20 = ema_mt5(h4["c"], 20); h4_e50 = ema_mt5(h4["c"], 50)

    d1 = ctx_p7["d1"]
    d1_cts = d1["ts"].astype(np.int64) + DAY
    d1_e20 = ema_mt5(d1["c"], 20); d1_e50 = ema_mt5(d1["c"], 50)

    # M15 MACD + SAR from p7 context
    macd_m = ctx_p7["mm15"]; macd_s = ctx_p7["ms15"]; sar = ctx_p7["sar15"]
    m15_cts = ctx_p7["m15"]["ts"].astype(np.int64) + M15

    et_l, sd_l, sl_l, ref_l = [], [], [], []

    if kind == "ev_m30_brk":
        # M30 close breaks prior 4-bar M30 high/low in Dual H4+D1 trend
        for i in range(10, len(t30) - 1):
            dec = int(t30[i] + M30)
            uh = int((dec // HOUR) % 24)
            if uh >= 21:
                continue
            if sess_filter == "lon_ny" and not (7 <= uh < 18):
                continue
            j4 = int(np.searchsorted(h4_cts, dec, side="right")) - 1
            jd = int(np.searchsorted(d1_cts, dec, side="right")) - 1
            j1 = int(np.searchsorted(h1_cts, dec, side="right")) - 1
            if j4 < 55 or jd < 55 or j1 < 20 or not np.isfinite(a1h[j1]) or a1h[j1] <= 0.0:
                continue
            b4 = 1 if h4_e20[j4] > h4_e50[j4] else (-1 if h4_e20[j4] < h4_e50[j4] else 0)
            bd = 1 if d1_e20[jd] > d1_e50[jd] else (-1 if d1_e20[jd] < d1_e50[jd] else 0)
            if b4 != bd or b4 == 0:
                continue
            sd = 0
            if b4 > 0 and c30[i] > np.max(h30[i - 4:i]):
                sd = 1
            elif b4 < 0 and c30[i] < np.min(l30[i - 4:i]):
                sd = -1
            if sd == 0:
                continue
            if sl_mode == "atr_h1_08":
                sld = max(2.50, 0.8 * a1h[j1])
                sl = -sld
            elif sl_mode == "atr_h1_12":
                sld = max(2.50, 1.2 * a1h[j1])
                sl = -sld
            elif sl_mode == "m30_bar":
                sl = (l30[i] - 0.15 * a1h[j1]) if sd > 0 else (h30[i] + 0.15 * a1h[j1])
                if abs(c30[i] - sl) < 2.50:
                    sl = c30[i] - sd * 2.50
            else:
                sld = max(2.50, c30[i] * 0.25 / 100.0)
                sl = -sld
            et_l.append(dec); sd_l.append(sd); sl_l.append(sl); ref_l.append(c30[i])

    elif kind in ("ev_pass0", "ev_sar_flip", "ev_m15_brk"):
        for i in range(40, len(t15) - 1):
            dec = int(t15[i] + M15)
            uh = int((dec // HOUR) % 24)
            if uh >= 21:
                continue
            if sess_filter == "lon_ny" and not (7 <= uh < 18):
                continue
            j4 = int(np.searchsorted(h4_cts, dec, side="right")) - 1
            jd = int(np.searchsorted(d1_cts, dec, side="right")) - 1
            j1 = int(np.searchsorted(h1_cts, dec, side="right")) - 1
            if j4 < 55 or jd < 55 or j1 < 20 or not np.isfinite(a1h[j1]) or a1h[j1] <= 0.0:
                continue
            b4 = 1 if h4_e20[j4] > h4_e50[j4] else (-1 if h4_e20[j4] < h4_e50[j4] else 0)
            bd = 1 if d1_e20[jd] > d1_e50[jd] else (-1 if d1_e20[jd] < d1_e50[jd] else 0)
            if b4 != bd or b4 == 0:
                continue
            sd = 0
            if kind == "ev_pass0":
                # Fresh MACD+SAR agreement aligned with Dual H4+D1
                jm = int(np.searchsorted(m15_cts, dec, side="right")) - 1
                if jm < 2:
                    continue
                m_bull = (macd_m[jm] > macd_s[jm]) and (sar[jm] < c15[i])
                m_bear = (macd_m[jm] < macd_s[jm]) and (sar[jm] > c15[i])
                prev_bull = (macd_m[jm - 1] > macd_s[jm - 1]) and (sar[jm - 1] < c15[i - 1])
                prev_bear = (macd_m[jm - 1] < macd_s[jm - 1]) and (sar[jm - 1] > c15[i - 1])
                if b4 > 0 and m_bull and not prev_bull:
                    sd = 1
                elif b4 < 0 and m_bear and not prev_bear:
                    sd = -1
            elif kind == "ev_sar_flip":
                jm = int(np.searchsorted(m15_cts, dec, side="right")) - 1
                if jm < 2:
                    continue
                if b4 > 0 and sar[jm] < c15[i] and sar[jm - 1] > c15[i - 1]:
                    sd = 1
                elif b4 < 0 and sar[jm] > c15[i] and sar[jm - 1] < c15[i - 1]:
                    sd = -1
            elif kind == "ev_m15_brk":
                if b4 > 0 and c15[i] > np.max(h15[i - 8:i]):
                    sd = 1
                elif b4 < 0 and c15[i] < np.min(l15[i - 8:i]):
                    sd = -1
            if sd == 0:
                continue
            if sl_mode == "atr_h1_08":
                sl = -max(2.50, 0.8 * a1h[j1])
            elif sl_mode == "atr_h1_12":
                sl = -max(2.50, 1.2 * a1h[j1])
            elif sl_mode == "m15_swing":
                ai = a15[i] if np.isfinite(a15[i]) else 5.0
                sl = (np.min(l15[i - 2:i + 1]) - 0.25 * ai) if sd > 0 else (np.max(h15[i - 2:i + 1]) + 0.25 * ai)
                if abs(c15[i] - sl) < 2.50:
                    sl = c15[i] - sd * 2.50
            else:
                sl = -max(2.50, c15[i] * 0.25 / 100.0)
            et_l.append(dec); sd_l.append(sd); sl_l.append(sl); ref_l.append(c15[i])

    return dict(
        entry_ts=np.array(et_l, dtype=np.int64),
        side=np.array(sd_l, dtype=np.int8),
        sl=np.array(sl_l, dtype=np.float64),
        tp=np.zeros(len(et_l), dtype=np.float64),
        max_hold_ms=np.full(len(et_l), 7 * DAY, dtype=np.int64),
        ref=np.array(ref_l, dtype=np.float64),
    )


def main():
    t0 = time.time()
    lines = []
    def log(s=""):
        lines.append(s)
        print(s, flush=True)

    log("=" * 150)
    log("PHASE 9 — AXIS 2: TREND PULLBACK ATR FORENSIC SURGERY & EVENT-DRIVEN HIGH-RR COMPLETION (XAUUSD 2021-2026)")
    log("=" * 150)

    m15 = load_tf_bars("XAUUSD", "M15")
    h1 = load_tf_bars("XAUUSD", "H1")
    h4 = load_tf_bars("XAUUSD", "H4")
    d1 = load_tf_bars("XAUUSD", "D1")
    tick_cache = {("XAUUSD", yr): load_year_ticks_contig("XAUUSD", yr) for yr in YEARS}

    a15 = np.nan_to_num(atr_wilder(m15["h"], m15["l"], m15["c"], 14), nan=0.0)
    bar_m15 = (m15["ts"].astype(np.int64) + M15, m15["c"].astype(np.float64),
               m15["h"].astype(np.float64), m15["l"].astype(np.float64), a15)
    saved = {}

    # ------------------------------------------------------------------
    # PART 2A-1: FORENSIC RESOLUTION OF TrendEngine.mqh (p4 vs p8 vs MT5)
    # ------------------------------------------------------------------
    log("\n=== 2A-1. FORENSIC RECONCILIATION: TrendEngine.mqh (Faithful vs Phase 4 Bug vs MT5 2026) ===")
    ev_orig = build_trend_events(m15, h1, h4, d1, htf_mode="h1_orig", sess_lo=12, sess_hi=20)
    tr_f1 = run_trend_exact(ev_orig, m15, tick_cache, cost_mult=1.0, max_pos=1, spread_cap=0.60, max_hold_bars=96)
    tr_f2 = run_trend_exact(ev_orig, m15, tick_cache, cost_mult=2.0, max_pos=1, spread_cap=0.60, max_hold_bars=96)
    tr_ov = run_trend_exact(ev_orig, m15, tick_cache, cost_mult=1.0, max_pos=0, spread_cap=0.0, max_hold_bars=96)
    log("  " + fmt_convex_row("TrendExact_maxPos1_1x", tr_f1))
    log("  " + fmt_convex_row("TrendExact_maxPos1_2x", tr_f2))
    log("  " + fmt_convex_row("TrendExact_NOcap_P4bug", tr_ov))
    # 2026 parity check vs MT5 (95 trades, PF 2.35, WR 47.4%, AvgW/L 2.63x)
    t26 = [t for t in tr_f1 if t["entry_ts"] >= YEAR_BOUNDS[2026][0]]
    m26 = convex_metrics(t26, start_ms=YEAR_BOUNDS[2026][0], end_ms=YEAR_BOUNDS[2026][1])
    log(f"  [2026 PARITY CHECK] Python Faithful: n={m26['n']}, WR={m26['wr']:.1f}%, PF={m26['pf']:.2f}, RR={m26['rr_all']:.2f}x, Net={m26['net_r']:+.1f}R | MT5 v1.19 100ms: n=95, WR=47.4%, PF=2.35, RR=2.63x")
    saved["TrendExact_1x"] = tr_f1
    saved["TrendExact_2x"] = tr_f2

    # ------------------------------------------------------------------
    # PART 2A-2: SURGICAL UPGRADE OF TREND PULLBACK (IS-RANKED)
    # ------------------------------------------------------------------
    log("\n=== 2A-2. SURGICAL UPGRADE OF TREND PULLBACK (HTF x SESSION x EXIT LAB E1..E6) ===")
    tr_cands = []
    for htf in ("h1_orig", "dual_h4_d1", "h1_plus_h4"):
        for sl_lo, sl_hi, s_lbl in [(12, 20, "12-20"), (7, 20, "07-20"), (0, 20, "00-20")]:
            for req_hl in (True, False):
                ev = build_trend_events(m15, h1, h4, d1, htf_mode=htf, sess_lo=sl_lo, sess_hi=sl_hi,
                                        sl_buf_atr=0.25, require_reclaim_hl=req_hl, sl_cap_pct=0.45)
                for enam in ("E1_TP8", "E2_BE12_TP10", "E3_Lad_Ch35", "E4_P30@25_Ch", "E6_Pyr_Ch30"):
                    ec = EXIT_LAB_PRESETS[enam]
                    tr1_is = sim_events_p9(ev, "XAUUSD", cost_mult=1.0, exit_spec=ec, max_pos=2,
                                           cooldown_ms=HOUR, bar_ctx=bar_m15, tick_cache=tick_cache,
                                           years=[2021, 2022, 2023, 2024])
                    m1 = convex_metrics(tr1_is)
                    if m1["is_n"] >= 100 and m1["is_net"] > 10.0:
                        sc = m1["is_net"] * min(m1["is_pf"], 3.0) / max(m1["maxdd_r"], 5.0)
                        tr_cands.append((sc, f"TrUpg_{htf}_{s_lbl}_hl{int(req_hl)}_{enam}",
                                         (htf, sl_lo, sl_hi, req_hl, enam)))
    tr_cands.sort(key=lambda x: x[0], reverse=True)
    log(f"  {len(tr_cands)} Trend upgrades passed IS pre-filter. Top 12 by IS score:")
    for sc, nm, params in tr_cands[:12]:
        htf, sl_lo, sl_hi, req_hl, enam = params
        ev = build_trend_events(m15, h1, h4, d1, htf_mode=htf, sess_lo=sl_lo, sess_hi=sl_hi,
                                sl_buf_atr=0.25, require_reclaim_hl=req_hl, sl_cap_pct=0.45)
        tr1 = sim_events_p9(ev, "XAUUSD", cost_mult=1.0, exit_spec=EXIT_LAB_PRESETS[enam], max_pos=2,
                            cooldown_ms=HOUR, bar_ctx=bar_m15, tick_cache=tick_cache)
        tr2 = sim_events_p9(ev, "XAUUSD", cost_mult=2.0, exit_spec=EXIT_LAB_PRESETS[enam], max_pos=2,
                            cooldown_ms=HOUR, bar_ctx=bar_m15, tick_cache=tick_cache)
        m2 = convex_metrics(tr2)
        log("  " + fmt_convex_row(nm, tr1) + f" | S2x={m2['net_r']:+6.1f}(PF{m2['pf']:.2f},PosY{m2['pos_years']}/6)")
        saved[nm] = (tr1, tr2, params)

    # ------------------------------------------------------------------
    # PART 2B: PHASE 7 EVENT-DRIVEN HIGH-RR WITH TIGHT LTF/STRUCTURAL SL
    # ------------------------------------------------------------------
    log("\n=== 2B. PHASE 7 EVENT-DRIVEN HIGH-RR (TIGHT SL + EXIT LAB E1..E6, IS-RANKED) ===")
    ctx_p7 = prep_iron_context("XAUUSD")
    ev_cands = []
    for kind in ("ev_m30_brk", "ev_pass0", "ev_sar_flip", "ev_m15_brk"):
        for sl_mode in ("atr_h1_08", "atr_h1_12", "pct_025", "m15_swing" if kind != "ev_m30_brk" else "m30_bar"):
            for sess in ("all", "lon_ny"):
                ev = build_event_highrr(ctx_p7, m15, kind=kind, sl_mode=sl_mode, sess_filter=sess)
                for cd_h in (2, 6):
                    for enam in ("E1_TP8", "E2_BE12_TP10", "E3_Lad_Ch35", "E4_P30@25_Ch", "E5_Stall6h_L", "E6_Pyr_Ch30"):
                        ec = EXIT_LAB_PRESETS[enam]
                        tr1_is = sim_events_p9(ev, "XAUUSD", cost_mult=1.0, exit_spec=ec, max_pos=2,
                                               cooldown_ms=cd_h * HOUR, bar_ctx=bar_m15, tick_cache=tick_cache,
                                               years=[2021, 2022, 2023, 2024])
                        m1 = convex_metrics(tr1_is)
                        if m1["is_n"] >= 150 and m1["is_net"] > 20.0:
                            sc = m1["is_net"] * min(m1["is_pf"], 3.0) / max(m1["maxdd_r"], 5.0)
                            ev_cands.append((sc, f"{kind}_{sl_mode}_{sess}_cd{cd_h}_{enam}",
                                             (kind, sl_mode, sess, cd_h, enam)))
    ev_cands.sort(key=lambda x: x[0], reverse=True)
    log(f"  {len(ev_cands)} Event-Driven configs passed IS pre-filter. Top 15 by IS score:")
    for sc, nm, params in ev_cands[:15]:
        kind, sl_mode, sess, cd_h, enam = params
        ev = build_event_highrr(ctx_p7, m15, kind=kind, sl_mode=sl_mode, sess_filter=sess)
        tr1 = sim_events_p9(ev, "XAUUSD", cost_mult=1.0, exit_spec=EXIT_LAB_PRESETS[enam], max_pos=2,
                            cooldown_ms=cd_h * HOUR, bar_ctx=bar_m15, tick_cache=tick_cache)
        tr2 = sim_events_p9(ev, "XAUUSD", cost_mult=2.0, exit_spec=EXIT_LAB_PRESETS[enam], max_pos=2,
                            cooldown_ms=cd_h * HOUR, bar_ctx=bar_m15, tick_cache=tick_cache)
        m2 = convex_metrics(tr2)
        log("  " + fmt_convex_row(nm, tr1) + f" | S2x={m2['net_r']:+6.1f}(PF{m2['pf']:.2f},PosY{m2['pos_years']}/6)")
        saved[nm] = (tr1, tr2, params)

    log(f"\n[Axis 2 completed in {time.time() - t0:.1f}s]")
    with open(os.path.join(P9_RES, "p9_axis2_trend_event.txt"), "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    with open(os.path.join(P9_RES, "p9_axis2_trend_event.pkl"), "wb") as f:
        pickle.dump(saved, f)


if __name__ == "__main__":
    main()
