"""Phase 8 Pillar 3B: Asset-Class-Native Structural Alpha Scanner Across 14 Non-XAU Markets (2021-2026).

Tests the TRUE structural microstructure of each asset class (ZERO per-symbol magic-number tuning,
strictly causal closed bars, volatility-normalized ATR_H1/ATR_D1, Base 1.0x & Stress 2.0x):
  1. FX (GBPJPY, EURJPY, USDJPY, GBPUSD, EURUSD, AUDUSD, USDCAD):
     - FX_JudasMR:      London Open (06-11 UTC) Asia-Range sweep-reclaim fade (Mean-Reversion!)
     - FX_PostFixMR:    Post-London-Fix (16-20 UTC) overextension fade (EOD 20:50 UTC = 0 rollover!)
     - FX_SwingPull:    Macro Dual H4==D1 EMA20/50 pullback-in-trend (SL=2.0*ATR_H1, TP=2.5R, BE=1.25R)
     - FX_H4_RSI2_MR:   H4 RSI(2) extreme reversion in D1 EMA20/50 trend (SL=2.0*ATR_H1, TP=1.8R, BE=0.9R)
  2. Global Equity Indices (USTEC, US30, US500, DE30):
     - Idx_DipBuy_D1:   Long-only D1>EMA50 H1 RSI(2)<10 dip-buy (SL=2.0*ATR_H1, TP=2.5R, BE=1.2R)
     - Idx_DipBuy_Sym:  Symmetric control (compare long-drift vs symmetric!)
     - Idx_ORB30_Fade:  Opening Range (30m) false-breakout reclaim fade (EOD close)
     - Idx_SwingMom:    Dual H4==D1 trend at Cash Open +30m with Pillar 1A payoff (TP4_BE1.5_Lock1@2.5)
  3. 24/7 Crypto (BTCUSD, ETHUSD) — full 18.25%/yr swap + Wed 3x:
     - Cry_H4Donch40_L: Long-only (D1 EMA20>50) H4 40-bar Donchian breakout + Chandelier 2.5*ATR_H4
     - Cry_H4Donch40_S: Symmetric H4 40-bar Donchian breakout + Chandelier 2.5*ATR_H4
     - Cry_DipBuy_H4:   Long-only (D1 EMA20>50) H4 RSI(2)<12 dip-buy (SL=2.5*ATR_H4, TP=3.0R, BE=1.25R)
  4. Silver (XAGUSD):
     - XAG_SwingPull:   Dual H4==D1 pullback swing (SL=2.0*ATR_H1, TP=3.0R, BE=1.5R)
     - XAG_IronV3:      Pillar 1A Iron v3 (16:00 UTC, Dual H4==D1, SL=2.0*ATR_H1, TP4_BE1.5_Lock1@2.5)
"""
import os
import sys
import time
import pickle
import datetime as dt
from zoneinfo import ZoneInfo
import numpy as np
from numba import njit

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p8lib import (
    P8_SYMBOLS, ASSET_CLASS, P8_RES, YEARS, YEAR_BOUNDS, DAY, HOUR,
    load_tf_bars, load_year_ticks_contig, d1_atr_causal, p8_stress_cost,
    curve_metrics, fmt_curve_row, _dst_table,
)
from p7lib import ema_mt5, atr_wilder, prep_iron_context, sim_iron_events
from p7_iron_v2_research import build_v2_events

NY_TZ = ZoneInfo("America/New_York")
DE_TZ = ZoneInfo("Europe/Berlin")
UTC_TZ = dt.timezone.utc


@njit(cache=True)
def rsi_wilder(close, n=2):
    m = len(close)
    out = np.full(m, 50.0, dtype=np.float64)
    if m < n + 2:
        return out
    up = 0.0; dn = 0.0
    for i in range(1, n + 1):
        d = close[i] - close[i - 1]
        if d > 0: up += d
        else: dn -= d
    au = up / n; ad = dn / n
    out[n] = 100.0 if ad < 1e-12 else 100.0 - 100.0 / (1.0 + au / ad)
    for i in range(n + 1, m):
        d = close[i] - close[i - 1]
        u = d if d > 0 else 0.0
        v = -d if d < 0 else 0.0
        au = (au * (n - 1) + u) / n
        ad = (ad * (n - 1) + v) / n
        out[i] = 100.0 if ad < 1e-12 else 100.0 - 100.0 / (1.0 + au / ad)
    return out


@njit(cache=True)
def _sim_market_events_year(
    ts, bid, ask,
    ev_ts, ev_side, ev_sl_dist, ev_eod, ev_atr_tr,
    tp_r, be_r, be_lock_r, trail_start_r, trail_dist_r, trail_lock_r,
    use_atr_trail, trail_atr_mult, max_pos,
    slip_e, slip_x, comm, swap, extra_spread, dst, triple,
    year_lo, year_hi, max_tr,
):
    """Fast, symbol-agnostic tick-exact market-entry simulator with SL, TP, BE, Chandelier/R trail, EOD close."""
    out = np.zeros((max_tr, 10), dtype=np.float64)
    nt = 0
    n = len(ts); ne = len(ev_ts); ei = 0

    MP = 4
    p_act = np.zeros(MP, dtype=np.int8)
    p_sd = np.zeros(MP, dtype=np.int8)
    p_ent = np.zeros(MP); p_sl = np.zeros(MP); p_tp = np.zeros(MP); p_rsk = np.zeros(MP)
    p_mfe = np.zeros(MP); p_atr = np.zeros(MP)
    p_ets = np.zeros(MP, dtype=np.int64); p_eod = np.zeros(MP, dtype=np.int64)
    p_ngt = np.zeros(MP, dtype=np.int64); p_swd = np.zeros(MP, dtype=np.int64)
    p_be = np.zeros(MP, dtype=np.int8); p_tr = np.zeros(MP, dtype=np.int8)

    for i in range(n):
        t = ts[i]; b = float(bid[i]); a = float(ask[i])

        while ei < ne and ev_ts[ei] <= t:
            if t - ev_ts[ei] <= 120000:  # within 2 min of bar open
                cnt = 0; slot = -1
                for k in range(MP):
                    if p_act[k] == 1: cnt += 1
                    elif slot < 0: slot = k
                if cnt < max_pos and slot >= 0 and ev_sl_dist[ei] > 0.0:
                    sd = ev_side[ei]
                    px = (a + slip_e) if sd > 0 else (b - slip_e)
                    rk = ev_sl_dist[ei]
                    p_act[slot] = 1; p_sd[slot] = sd; p_ent[slot] = px
                    p_sl[slot] = px - sd * rk
                    p_tp[slot] = (px + sd * rk * tp_r) if tp_r > 0.0 else 0.0
                    p_rsk[slot] = rk; p_mfe[slot] = px; p_atr[slot] = ev_atr_tr[ei]
                    p_ets[slot] = t; p_eod[slot] = ev_eod[ei]
                    p_ngt[slot] = 0; p_swd[slot] = t // 86400000
                    p_be[slot] = 0; p_tr[slot] = 0
            ei += 1

        for k in range(MP):
            if p_act[k] == 0:
                continue
            sd = p_sd[k]
            hsw = 21 if (p_swd[k] >= 0 and p_swd[k] < len(dst) and dst[p_swd[k]] > 0) else 22
            lastb = p_swd[k] * 86400000 + hsw * 3600000
            while t >= lastb:
                if triple > 0.5 and ((p_swd[k] + 3) % 7) == 2: p_ngt[k] += 3
                else: p_ngt[k] += 1
                p_swd[k] += 1
                hsw = 21 if (p_swd[k] >= 0 and p_swd[k] < len(dst) and dst[p_swd[k]] > 0) else 22
                lastb = p_swd[k] * 86400000 + hsw * 3600000

            exit_px = 0.0; reason = -1
            if sd > 0:
                if b <= p_sl[k]: exit_px = p_sl[k] - slip_x; reason = 0
                elif p_tp[k] > 0.0 and b >= p_tp[k]: exit_px = p_tp[k]; reason = 1
                if b > p_mfe[k]: p_mfe[k] = b
            else:
                if a >= p_sl[k]: exit_px = p_sl[k] + slip_x; reason = 0
                elif p_tp[k] > 0.0 and a <= p_tp[k]: exit_px = p_tp[k]; reason = 1
                if a < p_mfe[k]: p_mfe[k] = a

            if reason < 0 and p_eod[k] > 0 and t >= p_eod[k]:
                exit_px = (b - slip_x) if sd > 0 else (a + slip_x)
                reason = 2

            if reason < 0:
                fav = (p_mfe[k] - p_ent[k]) * sd
                rk = p_rsk[k]
                if be_r > 0.0 and p_be[k] == 0 and fav >= be_r * rk:
                    cand = p_ent[k] + sd * be_lock_r * rk
                    if (sd > 0 and cand > p_sl[k]) or (sd < 0 and cand < p_sl[k]):
                        p_sl[k] = cand
                    p_be[k] = 1
                if trail_start_r > 0.0 and fav >= trail_start_r * rk:
                    p_tr[k] = 1
                    dist = (trail_atr_mult * p_atr[k]) if (use_atr_trail == 1 and p_atr[k] > 0.0) else (trail_dist_r * rk)
                    cand = p_mfe[k] - sd * dist
                    if trail_lock_r > 0.0:
                        fl = p_ent[k] + sd * trail_lock_r * rk
                        cand = max(cand, fl) if sd > 0 else min(cand, fl)
                    if (sd > 0 and cand > p_sl[k] and cand < b) or (sd < 0 and cand < p_sl[k] and cand > a):
                        p_sl[k] = cand

            if reason >= 0:
                pnl = (exit_px - p_ent[k]) * sd - comm - extra_spread - p_ngt[k] * swap
                if p_ets[k] >= year_lo and p_ets[k] < year_hi and nt < max_tr:
                    out[nt, 0] = p_ets[k]; out[nt, 1] = t; out[nt, 2] = sd
                    out[nt, 3] = p_ent[k]; out[nt, 4] = exit_px; out[nt, 5] = reason
                    out[nt, 6] = pnl / p_rsk[k]; out[nt, 7] = p_ngt[k]; out[nt, 8] = p_rsk[k]
                    nt += 1
                p_act[k] = 0

    return out[:nt]


def run_market_sim(sym, ev_tuple, tk_cache, cost_mult=1.0, tp_r=2.0, be_r=1.0, be_lock_r=0.05,
                   trail_start_r=0.0, trail_dist_r=1.0, trail_lock_r=0.0,
                   use_atr_trail=0, trail_atr_mult=2.5, max_pos=1, comp="Native"):
    ev_ts, ev_sd, ev_sl, ev_eod, ev_atr = ev_tuple
    if len(ev_ts) == 0:
        return []
    c = p8_stress_cost(sym, cost_mult)
    dst = _dst_table()
    trades = []
    for yr in YEARS:
        tk = tk_cache.get((sym, yr))
        if tk is None:
            continue
        ts, bid, ask = tk
        ylo, yhi = YEAR_BOUNDS[yr]
        keep = (ev_ts >= ylo - 5 * DAY) & (ev_ts <= ts[-1])
        if not np.any(keep):
            continue
        arr = _sim_market_events_year(
            ts, bid, ask,
            ev_ts[keep], ev_sd[keep], ev_sl[keep], ev_eod[keep], ev_atr[keep],
            tp_r, be_r, be_lock_r, trail_start_r, trail_dist_r, trail_lock_r,
            use_atr_trail, trail_atr_mult, max_pos,
            c["slip_entry"], c["slip_exit"], c["comm_round_turn"], c["swap_night"],
            c.get("extra_spread", 0.0), dst, float(c.get("triple_swap", 1)),
            float(ylo), float(yhi), 8000,
        )
        for k in range(len(arr)):
            r = arr[k]
            trades.append(dict(
                entry_ts=int(r[0]), exit_ts=int(r[1]), side=int(r[2]),
                entry=float(r[3]), exit=float(r[4]), reason=int(r[5]),
                R=float(r[6]), nights=float(r[7]), risk=float(r[8]),
                symbol=sym, component=comp,
            ))
    return trades


# ==============================================================================
# EVENT BUILDERS (STRICTLY CAUSAL CLOSED BARS)
# ==============================================================================
def ev_fx_judas_mr(sym):
    """FX London Open (06-11 UTC) Asia-Range (00-06 UTC) false-breakout sweep-reclaim fade."""
    m15 = load_tf_bars(sym, "M15")
    h1 = load_tf_bars(sym, "H1")
    m5 = load_tf_bars(sym, "M5")
    ac = d1_atr_causal(m5)
    t15 = m15["ts"].astype(np.int64); h15, l15, c15 = m15["h"], m15["l"], m15["c"]
    t1h = h1["ts"].astype(np.int64); atr1h = atr_wilder(h1["h"], h1["l"], h1["c"], 14)
    h1_cl = t1h + HOUR
    ts5 = m5["ts"].astype(np.int64); atr5 = ac["atr"]

    ev_ts, ev_sd, ev_sl, ev_eod, ev_atr = [], [], [], [], []
    d = dt.date(2021, 1, 1)
    while d <= dt.date(2026, 12, 31):
        if d.weekday() < 5:
            t0 = int(dt.datetime(d.year, d.month, d.day, 0, 0, tzinfo=UTC_TZ).timestamp() * 1000)
            t6 = t0 + 6 * HOUR; t11 = t0 + 11 * HOUR; t20 = t0 + 20 * HOUR
            i0 = int(np.searchsorted(t15, t0, side="left"))
            i1 = int(np.searchsorted(t15, t6, side="left"))
            i2 = int(np.searchsorted(t15, t11, side="left"))
            if i1 - i0 >= 12 and i2 > i1:
                a_hi = float(np.max(h15[i0:i1])); a_lo = float(np.min(l15[i0:i1]))
                j5 = int(np.searchsorted(ts5, t6, side="right")) - 1
                ad1 = float(atr5[j5]) if j5 >= 0 else 0.0
                if ad1 > 0 and (a_hi - a_lo) > 0.10 * ad1:
                    swept_hi = False; swept_lo = False; max_sw = a_hi; min_sw = a_lo
                    for k in range(i1, i2):
                        if h15[k] > a_hi:
                            swept_hi = True; max_sw = max(max_sw, float(h15[k]))
                        if l15[k] < a_lo:
                            swept_lo = True; min_sw = min(min_sw, float(l15[k]))
                        dec_t = int(t15[k] + 15 * 60000)
                        ih = int(np.searchsorted(h1_cl, dec_t, side="right")) - 1
                        ah1 = float(atr1h[ih]) if (ih >= 0 and not np.isnan(atr1h[ih])) else 0.0
                        if ah1 <= 0: continue
                        if swept_hi and c15[k] < a_hi:
                            sld = float(np.clip((max_sw - c15[k]) + 0.3 * ah1, 0.25 * ad1, 0.70 * ad1))
                            ev_ts.append(dec_t); ev_sd.append(-1); ev_sl.append(sld); ev_eod.append(t20); ev_atr.append(ah1)
                            break
                        if swept_lo and c15[k] > a_lo:
                            sld = float(np.clip((c15[k] - min_sw) + 0.3 * ah1, 0.25 * ad1, 0.70 * ad1))
                            ev_ts.append(dec_t); ev_sd.append(1); ev_sl.append(sld); ev_eod.append(t20); ev_atr.append(ah1)
                            break
        d += dt.timedelta(days=1)
    return (np.array(ev_ts, np.int64), np.array(ev_sd, np.int8), np.array(ev_sl, np.float64),
            np.array(ev_eod, np.int64), np.array(ev_atr, np.float64))


def ev_fx_postfix_mr(sym, ext_mult=1.8):
    """FX Post-London-Fix (16:00-19:30 UTC) overextension fade back to H1 EMA20, EOD 20:50 UTC (0 rollover)."""
    m15 = load_tf_bars(sym, "M15"); h1 = load_tf_bars(sym, "H1")
    t15 = m15["ts"].astype(np.int64); o15, c15 = m15["o"], m15["c"]
    t1h = h1["ts"].astype(np.int64); c1h = h1["c"]
    ema20 = ema_mt5(c1h, 20); atr1h = atr_wilder(h1["h"], h1["l"], c1h, 14)
    h1_cl = t1h + HOUR

    ev_ts, ev_sd, ev_sl, ev_eod, ev_atr = [], [], [], [], []
    last_day = -1
    for j in range(30, len(t15) - 1):
        dec_t = int(t15[j] + 15 * 60000)
        day_k = dec_t // DAY
        if day_k == last_day:
            continue
        mod_min = (dec_t % DAY) // 60000
        if mod_min < 16 * 60 or mod_min > 19 * 60 + 30:
            continue
        ih = int(np.searchsorted(h1_cl, dec_t, side="right")) - 1
        if ih < 25 or np.isnan(atr1h[ih]) or atr1h[ih] <= 0:
            continue
        ah1 = float(atr1h[ih]); em = float(ema20[ih])
        dev = (c15[j] - em) / ah1
        sd = 0
        if dev >= ext_mult and c15[j] < o15[j]:
            sd = -1
        elif dev <= -ext_mult and c15[j] > o15[j]:
            sd = 1
        if sd != 0:
            last_day = day_k
            t_eod = day_k * DAY + 20 * HOUR + 50 * 60000
            ev_ts.append(dec_t); ev_sd.append(sd); ev_sl.append(1.5 * ah1); ev_eod.append(t_eod); ev_atr.append(ah1)
    return (np.array(ev_ts, np.int64), np.array(ev_sd, np.int8), np.array(ev_sl, np.float64),
            np.array(ev_eod, np.int64), np.array(ev_atr, np.float64))


def ev_h1_rsi2_pullback(sym, trend_filter="dual_h4_d1", long_only=False, rsi_thr=12.0,
                        sl_atr_mult=2.0, cd_hours=12, tf_sig="H1"):
    """Causal H1 or H4 RSI(2) pullback-in-trend (Dual H4==D1 or D1>EMA50)."""
    sig_b = load_tf_bars(sym, tf_sig)
    h1 = load_tf_bars(sym, "H1")
    h4 = load_tf_bars(sym, "H4")
    d1 = load_tf_bars(sym, "D1")
    ts_s = sig_b["ts"].astype(np.int64); c_s = sig_b["c"]
    bar_ms = HOUR if tf_sig == "H1" else 4 * HOUR
    rsi2 = rsi_wilder(c_s, 2)
    atr_s = atr_wilder(sig_b["h"], sig_b["l"], c_s, 14)

    t4 = h4["ts"].astype(np.int64); e20_4 = ema_mt5(h4["c"], 20); e50_4 = ema_mt5(h4["c"], 50); h4_cl = t4 + 4 * HOUR
    td = d1["ts"].astype(np.int64); e20_d = ema_mt5(d1["c"], 20); e50_d = ema_mt5(d1["c"], 50); cd = d1["c"]; d1_cl = td + DAY

    ev_ts, ev_sd, ev_sl, ev_eod, ev_atr = [], [], [], [], []
    last_t = -10**18
    for j in range(60, len(ts_s) - 1):
        dec_t = int(ts_s[j] + bar_ms)
        if dec_t - last_t < cd_hours * HOUR:
            continue
        if np.isnan(atr_s[j]) or atr_s[j] <= 0:
            continue
        i4 = int(np.searchsorted(h4_cl, dec_t, side="right")) - 1
        id1 = int(np.searchsorted(d1_cl, dec_t, side="right")) - 1
        if i4 < 50 or id1 < 50:
            continue
        if trend_filter == "dual_h4_d1":
            d4 = 1 if e20_4[i4] > e50_4[i4] else -1
            dd = 1 if e20_d[id1] > e50_d[id1] else -1
            if d4 != dd:
                continue
            tr_dir = d4
        elif trend_filter == "d1_close_ema50":
            tr_dir = 1 if cd[id1] > e50_d[id1] else -1
        elif trend_filter == "d1_ema20_50":
            tr_dir = 1 if e20_d[id1] > e50_d[id1] else -1
        else:
            tr_dir = 0

        if long_only and tr_dir <= 0:
            continue
        sd = 0
        if tr_dir > 0 and rsi2[j] <= rsi_thr:
            sd = 1
        elif (not long_only) and tr_dir < 0 and rsi2[j] >= (100.0 - rsi_thr):
            sd = -1
        if sd != 0:
            last_t = dec_t
            a = float(atr_s[j])
            ev_ts.append(dec_t); ev_sd.append(sd); ev_sl.append(sl_atr_mult * a); ev_eod.append(0); ev_atr.append(a)
    return (np.array(ev_ts, np.int64), np.array(ev_sd, np.int8), np.array(ev_sl, np.float64),
            np.array(ev_eod, np.int64), np.array(ev_atr, np.float64))


def ev_idx_orb_fade(sym, or_mins=30):
    """Index Cash-Open (09:30 NY / 08:00 Berlin) Opening Range false-breakout fade."""
    m5 = load_tf_bars(sym, "M5"); ac = d1_atr_causal(m5)
    ts5 = m5["ts"].astype(np.int64); h5, l5, c5 = m5["h"], m5["l"], m5["c"]; atr5 = ac["atr"]
    tz = DE_TZ if sym == "DE30" else NY_TZ
    oh, om = (8, 0) if sym == "DE30" else (9, 30)
    ch, cm = (17, 25) if sym == "DE30" else (15, 55)

    ev_ts, ev_sd, ev_sl, ev_eod, ev_atr = [], [], [], [], []
    d = dt.date(2021, 1, 1)
    while d <= dt.date(2026, 12, 31):
        if d.weekday() < 5:
            t_op = int(dt.datetime(d.year, d.month, d.day, oh, om, tzinfo=tz).astimezone(UTC_TZ).timestamp() * 1000)
            t_or = t_op + or_mins * 60000
            t_win = t_op + 180 * 60000
            t_eod = int(dt.datetime(d.year, d.month, d.day, ch, cm, tzinfo=tz).astimezone(UTC_TZ).timestamp() * 1000)
            i0 = int(np.searchsorted(ts5, t_op, side="left"))
            i1 = int(np.searchsorted(ts5, t_or, side="left"))
            i2 = int(np.searchsorted(ts5, t_win, side="left"))
            if i1 > i0 and i2 > i1 and i1 < len(ts5) and atr5[i1] > 0:
                hi = float(np.max(h5[i0:i1])); lo = float(np.min(l5[i0:i1])); ad1 = float(atr5[i1])
                sw_hi = False; sw_lo = False; mx = hi; mn = lo
                for k in range(i1, i2):
                    if h5[k] > hi: sw_hi = True; mx = max(mx, float(h5[k]))
                    if l5[k] < lo: sw_lo = True; mn = min(mn, float(l5[k]))
                    dec_t = int(ts5[k] + 5 * 60000)
                    if sw_hi and c5[k] < hi:
                        sld = float(np.clip((mx - c5[k]) + 0.1 * ad1, 0.25 * ad1, 0.75 * ad1))
                        ev_ts.append(dec_t); ev_sd.append(-1); ev_sl.append(sld); ev_eod.append(t_eod); ev_atr.append(ad1)
                        break
                    if sw_lo and c5[k] > lo:
                        sld = float(np.clip((c5[k] - mn) + 0.1 * ad1, 0.25 * ad1, 0.75 * ad1))
                        ev_ts.append(dec_t); ev_sd.append(1); ev_sl.append(sld); ev_eod.append(t_eod); ev_atr.append(ad1)
                        break
        d += dt.timedelta(days=1)
    return (np.array(ev_ts, np.int64), np.array(ev_sd, np.int8), np.array(ev_sl, np.float64),
            np.array(ev_eod, np.int64), np.array(ev_atr, np.float64))


def ev_crypto_h4_donchian(sym, lb=40, long_only=False, sl_atr_h4=2.5):
    """24/7 Crypto H4 Donchian breakout (closed H4 bar breaks prior lb H4 bars)."""
    h4 = load_tf_bars(sym, "H4"); d1 = load_tf_bars(sym, "D1")
    t4 = h4["ts"].astype(np.int64); h4h, h4l, h4c = h4["h"], h4["l"], h4["c"]
    atr4 = atr_wilder(h4h, h4l, h4c, 14)
    td = d1["ts"].astype(np.int64); e20 = ema_mt5(d1["c"], 20); e50 = ema_mt5(d1["c"], 50); d1_cl = td + DAY

    ev_ts, ev_sd, ev_sl, ev_eod, ev_atr = [], [], [], [], []
    last_t = -10**18
    for j in range(lb + 15, len(t4) - 1):
        dec_t = int(t4[j] + 4 * HOUR)
        if dec_t - last_t < 24 * HOUR or np.isnan(atr4[j]) or atr4[j] <= 0:
            continue
        hi = float(np.max(h4h[j - lb:j])); lo = float(np.min(h4l[j - lb:j]))
        sd = 0
        if h4c[j] > hi:
            sd = 1
        elif (not long_only) and h4c[j] < lo:
            sd = -1
        if sd != 0:
            if long_only:
                id1 = int(np.searchsorted(d1_cl, dec_t, side="right")) - 1
                if id1 < 50 or e20[id1] <= e50[id1]:
                    continue
            last_t = dec_t
            a = float(atr4[j])
            ev_ts.append(dec_t); ev_sd.append(sd); ev_sl.append(sl_atr_h4 * a); ev_eod.append(0); ev_atr.append(a)
    return (np.array(ev_ts, np.int64), np.array(ev_sd, np.int8), np.array(ev_sl, np.float64),
            np.array(ev_eod, np.int64), np.array(ev_atr, np.float64))


def main():
    t0 = time.time()
    lines = []
    def log(s=""):
        lines.append(s)
        print(s, flush=True)

    log("=" * 145)
    log("PHASE 8 PILLAR 3B: ASSET-CLASS-NATIVE STRUCTURAL ALPHA SCANNER (14 NON-XAU MARKETS, BASE 1.0x & STRESS 2.0x)")
    log("=" * 145)

    non_xau = [s for s in P8_SYMBOLS if s != "XAUUSD"]
    winners = []
    all_res = {}

    for sym in non_xau:
        tk_cache = {(sym, yr): load_year_ticks_contig(sym, yr) for yr in YEARS}
        cls = ASSET_CLASS[sym]
        log(f"\n--- {sym} ({cls}) ---")

        def run_t(sname, fn):
            tr1 = fn(1.0)
            m1 = curve_metrics(tr1, sym)
            if m1["n"] < 50:
                log(f"  {sym+'_'+sname:30s} n={m1['n']:4d} (too sparse)")
                return
            tr2 = fn(2.0)
            m2 = curve_metrics(tr2, sym)
            flag = ""
            if m1["pos_years"] >= 5 and m1["is_net"] > 0 and m1["oos_net"] > 0 and m2["pf"] >= 1.25 and m2["net_r"] > 0:
                flag = "  <== CANDIDATE"
                winners.append((sym, sname, m1, m2, tr1, tr2))
            log("  " + fmt_curve_row(f"{sym}_{sname}_1x", tr1, sym) +
                f" | S2x:PF={m2['pf']:4.2f} Net={m2['net_r']:+5.0f} ({m2['pos_years']}/6){flag}")
            all_res[(sym, sname)] = dict(m1=m1, m2=m2)

        if cls == "FX":
            e_jud = ev_fx_judas_mr(sym)
            e_fix = ev_fx_postfix_mr(sym, 1.8)
            e_pul = ev_h1_rsi2_pullback(sym, "dual_h4_d1", False, 12.0, 2.0, 12, "H1")
            e_h4r = ev_h1_rsi2_pullback(sym, "d1_ema20_50", False, 10.0, 2.0, 16, "H4")
            run_t("FX_JudasMR",     lambda cm, _e=e_jud: run_market_sim(sym, _e, tk_cache, cm, tp_r=1.5, be_r=0.6, be_lock_r=0.05, comp="JudasMR"))
            run_t("FX_PostFixMR",   lambda cm, _e=e_fix: run_market_sim(sym, _e, tk_cache, cm, tp_r=1.5, be_r=0.6, be_lock_r=0.05, comp="PostFixMR"))
            run_t("FX_SwingPull",   lambda cm, _e=e_pul: run_market_sim(sym, _e, tk_cache, cm, tp_r=2.5, be_r=1.25, be_lock_r=0.05, max_pos=2, comp="SwingPull"))
            run_t("FX_H4_RSI2_MR",  lambda cm, _e=e_h4r: run_market_sim(sym, _e, tk_cache, cm, tp_r=1.8, be_r=0.9, be_lock_r=0.05, max_pos=2, comp="H4RSI2"))
        elif cls == "Indices":
            e_dipL = ev_h1_rsi2_pullback(sym, "d1_close_ema50", True,  10.0, 2.0, 12, "H1")
            e_dipS = ev_h1_rsi2_pullback(sym, "d1_close_ema50", False, 10.0, 2.0, 12, "H1")
            e_dip4 = ev_h1_rsi2_pullback(sym, "d1_close_ema50", True,  15.0, 2.0, 16, "H4")
            e_fade = ev_idx_orb_fade(sym, 30)
            run_t("Idx_DipBuy_H1_L",  lambda cm, _e=e_dipL: run_market_sim(sym, _e, tk_cache, cm, tp_r=2.5, be_r=1.2, be_lock_r=0.05, max_pos=2, comp="IdxDipL"))
            run_t("Idx_DipBuy_H1_S",  lambda cm, _e=e_dipS: run_market_sim(sym, _e, tk_cache, cm, tp_r=2.5, be_r=1.2, be_lock_r=0.05, max_pos=2, comp="IdxDipS"))
            run_t("Idx_DipBuy_H4_L",  lambda cm, _e=e_dip4: run_market_sim(sym, _e, tk_cache, cm, tp_r=2.5, be_r=1.2, be_lock_r=0.05, max_pos=2, comp="IdxDip4L"))
            run_t("Idx_ORB30_Fade",   lambda cm, _e=e_fade: run_market_sim(sym, _e, tk_cache, cm, tp_r=1.2, be_r=0.5, be_lock_r=0.05, comp="ORBFade"))
        elif cls == "Crypto":
            e_d40L = ev_crypto_h4_donchian(sym, 40, True,  2.5)
            e_d40S = ev_crypto_h4_donchian(sym, 40, False, 2.5)
            e_cDip = ev_h1_rsi2_pullback(sym, "d1_ema20_50", True, 12.0, 2.5, 16, "H4")
            run_t("Cry_H4Donch40_L", lambda cm, _e=e_d40L: run_market_sim(sym, _e, tk_cache, cm, tp_r=0.0, be_r=1.0, be_lock_r=0.05, trail_start_r=1.0, use_atr_trail=1, trail_atr_mult=2.5, comp="CryDonchL"))
            run_t("Cry_H4Donch40_S", lambda cm, _e=e_d40S: run_market_sim(sym, _e, tk_cache, cm, tp_r=0.0, be_r=1.0, be_lock_r=0.05, trail_start_r=1.0, use_atr_trail=1, trail_atr_mult=2.5, comp="CryDonchS"))
            run_t("Cry_DipBuy_H4_L", lambda cm, _e=e_cDip: run_market_sim(sym, _e, tk_cache, cm, tp_r=3.0, be_r=1.25, be_lock_r=0.05, max_pos=2, comp="CryDipL"))
        elif cls == "Metals":
            e_pul = ev_h1_rsi2_pullback(sym, "dual_h4_d1", False, 12.0, 2.0, 12, "H1")
            run_t("XAG_SwingPull", lambda cm, _e=e_pul: run_market_sim(sym, _e, tk_cache, cm, tp_r=3.0, be_r=1.5, be_lock_r=0.05, max_pos=2, comp="XAGPull"))

        del tk_cache

    log("\n" + "=" * 145)
    log(f"PILLAR 3B CANDIDATES PASSING SCREENING GATE (PosY>=5/6, IS>0, OOS>0, Stress2.0x PF>=1.25): {len(winners)}")
    log("=" * 145)
    winners.sort(key=lambda x: (x[3]["calmar"], x[3]["pf"]), reverse=True)
    for sym, snm, m1, m2, _, _ in winners:
        log(f"  {sym:7s} | {snm:18s} | 1x: n={m1['n']:4d} PF={m1['pf']:4.2f} Net={m1['net_r']:+6.1f} Cal={m1['calmar']:4.2f} "
            f"Stag={m1['max_stag_d']:3d}d PosM={m1['pos_m_pct']:4.1f}% | "
            f"2x: PF={m2['pf']:4.2f} Net={m2['net_r']:+6.1f} Cal={m2['calmar']:4.2f} ({m2['pos_years']}/6) | "
            f"IS={m1['is_net']:+.0f}(PF {m1['is_pf']:.2f}) OOS={m1['oos_net']:+.0f}(PF {m1['oos_pf']:.2f})")

    out_txt = os.path.join(P8_RES, "p8_multiasset_native_scan.txt")
    with open(out_txt, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    out_pkl = os.path.join(P8_RES, "p8_multiasset_native_scan.pkl")
    with open(out_pkl, "wb") as f:
        pickle.dump(dict(winners=[(s, n, tr1, tr2) for s, n, _, _, tr1, tr2 in winners], all_res=all_res), f)
    print(f"\nDone in {time.time()-t0:.1f}s -> {out_txt}", flush=True)


if __name__ == "__main__":
    main()
