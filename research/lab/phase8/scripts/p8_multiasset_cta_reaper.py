"""Phase 8 Pillar 3C: Focused Multi-Asset Institutional Pivot Across 14 Non-XAU Markets (2021-2026).

Tests 4 genuinely distinct institutional families with ZERO per-symbol curve-fitting:
  A. Universal Multi-Asset CTA Trend Following (H4/D1 Donchian + Chandelier Trail, NO TP cap!):
     - CTA_H4Donch40:   H4 40-bar Donchian breakout (SL=2.5*ATR_H4, BE@1R, Trail 2.5*ATR_H4)
     - CTA_H4Donch60:   H4 60-bar Donchian breakout (SL=2.5*ATR_H4, BE@1R, Trail 3.0*ATR_H4)
     - CTA_D1Donch20:   Classic Turtle D1 20-bar Donchian (SL=2.0*ATR_D1, BE@1R, Trail 2.5*ATR_D1)
     - CTA_H4DualDonch: D1 EMA20/50 aligned H4 20-bar Donchian (SL=2.5*ATR_H4, Trail 3.0*ATR_H4)
     + Evaluates Universal Zero-Retuned Multi-Asset CTA Baskets (FX JPY, Indices, Crypto, All Non-XAU)
  B. Tick-Agnostic Reaper-ATR (4 safe M1/H1 monotonic-stack pivot horizons scaled by ATR_D1 & tick_size)
     on USTEC, US30, DE30, USDJPY, GBPJPY, BTCUSD, ETHUSD (+ XAUUSD sanity check)
  C. Clean Mean-Reversion WITHOUT Early-BE Kill-Switch (be_r=0.0):
     - MR_D1_RSI2_NoBE: Closed D1 RSI(2)<10 (D1>EMA200; symmetric FX, long-only Indices), exit D1 Close>SMA5
     - MR_H4_BB25_NoBE: Closed H4 re-entry inside BB(20, 2.5s), TP=SMA20(H4), SL=2.0*ATR_H4
  D. Index Overnight Drift (USTEC, US30, US500, DE30):
     - Idx_Overnight_D1: Buy Cash Close (15:55 NY / 17:25 Berlin) when D1>SMA50, exit Cash Open, SL=1.5*ATR_D1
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
    P8_SYMBOLS, ASSET_CLASS, P8_TICK_SIZE, P8_RES, YEARS, YEAR_BOUNDS,
    DAY, HOUR, FULL_LO, FULL_HI,
    load_tf_bars, load_year_ticks_contig, d1_atr_causal, p8_stress_cost,
    curve_metrics, fmt_curve_row, _dst_table, simulate_multi_portfolio,
)
from p7lib import ema_mt5, atr_wilder
from p8_multiasset_native_scan import rsi_wilder, run_market_sim
from p6_beaver_reaper import compute_left_dom

NY_TZ = ZoneInfo("America/New_York")
DE_TZ = ZoneInfo("Europe/Berlin")
UTC_TZ = dt.timezone.utc


# ==============================================================================
# FAMILY A: UNIVERSAL CTA TREND EVENT BUILDERS
# ==============================================================================
def ev_cta_donchian(sym, tf="H4", lb=40, sl_atr=2.5, cd_hours=24, dual_d1_filter=False):
    b = load_tf_bars(sym, tf)
    t = b["ts"].astype(np.int64); h, l, c = b["h"], b["l"], b["c"]
    bar_ms = 4 * HOUR if tf == "H4" else DAY
    atr = atr_wilder(h, l, c, 14)

    d1 = load_tf_bars(sym, "D1")
    td = d1["ts"].astype(np.int64); e20 = ema_mt5(d1["c"], 20); e50 = ema_mt5(d1["c"], 50); d1_cl = td + DAY

    ev_ts, ev_sd, ev_sl, ev_eod, ev_atr = [], [], [], [], []
    last_t = -10**18
    for j in range(lb + 15, len(t) - 1):
        dec_t = int(t[j] + bar_ms)
        if dec_t - last_t < cd_hours * HOUR or np.isnan(atr[j]) or atr[j] <= 0:
            continue
        hi = float(np.max(h[j - lb:j])); lo = float(np.min(l[j - lb:j]))
        sd = 0
        if c[j] > hi:
            sd = 1
        elif c[j] < lo:
            sd = -1
        if sd == 0:
            continue
        if dual_d1_filter:
            id1 = int(np.searchsorted(d1_cl, dec_t, side="right")) - 1
            if id1 < 50:
                continue
            dd = 1 if e20[id1] > e50[id1] else -1
            if sd != dd:
                continue
        last_t = dec_t
        a = float(atr[j])
        ev_ts.append(dec_t); ev_sd.append(sd); ev_sl.append(sl_atr * a); ev_eod.append(0); ev_atr.append(a)
    return (np.array(ev_ts, np.int64), np.array(ev_sd, np.int8), np.array(ev_sl, np.float64),
            np.array(ev_eod, np.int64), np.array(ev_atr, np.float64))


# ==============================================================================
# FAMILY B: TICK-AGNOSTIC REAPER-ATR (SCALED BY ATR_D1 & TICK_SIZE)
# ==============================================================================
# 4 safe Reaper horizons (normalized to XAUUSD ATR_D1 ~ $25 -> sl, tp, s1s, s1o, s2s, s2d, p30 in ATR_D1)
REAPER_ATR_SUBS = [
    # (isBuy, sl_a, tp_a, s1s_a, s1o_a, s2s_a, s2d_a, p30_a, minAge, pivWin, maxLook, maxPend, expHrs)
    (0, 0.40, 1.60, 0.085, 0.020, 0.55, 0.20, 0.030, 4254, 22307, 301470, 1, 480),
    (1, 0.40, 1.60, 0.085, 0.020, 0.55, 0.20, 0.065, 3684, 27548, 150264, 1, 480),
    (0, 0.30, 1.30, 0.060, 0.020, 0.16, 0.22, 0.048, 2854, 12639,  74520, 1, 432),
    (1, 0.30, 1.30, 0.060, 0.020, 0.16, 0.22, 0.052, 2908, 10502,  66240, 1, 432),
    (0, 0.40, 2.00, 0.105, 0.025, 0.65, 0.70, 0.050, 1861,  3808,  49125, 1, 192),
    (1, 0.40, 2.00, 0.105, 0.025, 0.65, 0.70, 0.020, 1879,  3526,  16926, 2, 192),
    (0, 0.70, 0.45, 0.055, 0.020, 0.38, 0.20, 0.055, 1382,  1476,   8856, 2,  60),
    (1, 0.70, 0.45, 0.055, 0.020, 0.38, 0.20, 0.005, 1399,  1520,  20385, 2,  60),
]


@njit(cache=True)
def _scan_reaper_atr_levels(m1_o, m1_h, m1_l, dom_hi, dom_lo, scan_idx, scan_atr,
                            is_buy, p30_a, min_age, piv_win, max_look, tick):
    ns = len(scan_idx)
    out_px = np.full(ns, -1.0, dtype=np.float64)
    for si in range(ns):
        k = scan_idx[si]
        at = scan_atr[si]
        if k <= min_age or at <= 0.0:
            continue
        m1_open = m1_o[k]
        max_sc = k if k < max_look else max_look
        run_ext = -1e18 if is_buy == 1 else 1e18
        for age in range(1, max_sc):
            idx = k - age
            v = m1_h[idx] if is_buy == 1 else m1_l[idx]
            if is_buy == 1:
                if v <= run_ext: continue
                run_ext = v
            else:
                if v >= run_ext: continue
                run_ext = v
            if age < min_age: continue
            raw_e = v - p30_a * at if is_buy == 1 else v + p30_a * at
            entry = np.floor(raw_e / tick + 0.5) * tick
            if is_buy == 1:
                if entry <= m1_open: continue
                if dom_hi[idx] >= piv_win:
                    out_px[si] = entry; break
            else:
                if entry >= m1_open: continue
                if dom_lo[idx] >= piv_win:
                    out_px[si] = entry; break
    return out_px


@njit(cache=True)
def _sim_reaper_atr_sub_year(
    ts, bid, ask, scan_ts, cand_px, scan_atr,
    is_buy, sl_a, tp_a, s1s_a, s1o_a, s2s_a, s2d_a, max_pend, exp_ms,
    slip_e, slip_x, comm, swap, extra_spread, dst, triple, year_lo, year_hi, max_tr,
):
    out = np.zeros((max_tr, 10), dtype=np.float64)
    nt = 0; sd = 1 if is_buy == 1 else -1
    p_act = np.zeros(4, dtype=np.int8); p_px = np.zeros(4); p_sl = np.zeros(4); p_tp = np.zeros(4)
    p_exp = np.zeros(4, dtype=np.int64); p_at = np.zeros(4)
    o_act = np.zeros(4, dtype=np.int8); o_ent = np.zeros(4); o_sl = np.zeros(4); o_tp = np.zeros(4)
    o_rsk = np.zeros(4); o_at = np.zeros(4); o_ets = np.zeros(4, dtype=np.int64)
    o_ngt = np.zeros(4, dtype=np.int64); o_swd = np.zeros(4, dtype=np.int64); o_mfav = np.zeros(4)

    n = len(ts); ns = len(scan_ts); si = 0
    for i in range(n):
        t = ts[i]; b = float(bid[i]); a = float(ask[i])
        while si < ns and scan_ts[si] <= t:
            st = scan_ts[si]
            for k in range(4):
                if p_act[k] == 1 and st >= p_exp[k]: p_act[k] = 0
            epx = cand_px[si]; at = scan_atr[si]
            if epx > 0.0 and at > 0.0:
                valid = (epx > a) if sd > 0 else (epx < b)
                if valid:
                    dup = False; fk = -1; dedup = 0.005 * at
                    for k in range(4):
                        if p_act[k] == 1:
                            if abs(p_px[k] - epx) < dedup: dup = True; break
                        elif fk < 0: fk = k
                    if (not dup) and fk >= 0:
                        p_act[fk] = 1; p_px[fk] = epx
                        p_sl[fk] = epx - sd * sl_a * at; p_tp[fk] = epx + sd * tp_a * at
                        p_exp[fk] = st + exp_ms; p_at[fk] = at
                        while True:
                            cnt = 0; wk = -1; wpx = 0.0
                            for k in range(4):
                                if p_act[k] == 1:
                                    cnt += 1
                                    if wk < 0 or (sd > 0 and p_px[k] > wpx) or (sd < 0 and p_px[k] < wpx):
                                        wk = k; wpx = p_px[k]
                            if cnt <= max_pend or wk < 0: break
                            p_act[wk] = 0
            si += 1

        for k in range(4):
            if p_act[k] == 0: continue
            if t >= p_exp[k]: p_act[k] = 0; continue
            if (sd > 0 and a >= p_px[k]) or (sd < 0 and b <= p_px[k]):
                fo = -1
                for j in range(4):
                    if o_act[j] == 0: fo = j; break
                if fo >= 0:
                    px = ((p_px[k] if p_px[k] > a else a) + slip_e) if sd > 0 else ((p_px[k] if p_px[k] < b else b) - slip_e)
                    rk = (px - p_sl[k]) * sd
                    if rk > 0.0:
                        o_act[fo] = 1; o_ent[fo] = px; o_sl[fo] = p_sl[k]; o_tp[fo] = p_tp[k]
                        o_rsk[fo] = rk; o_at[fo] = p_at[k]; o_ets[fo] = t
                        o_ngt[fo] = 0; o_swd[fo] = t // 86400000; o_mfav[fo] = 0.0
                p_act[k] = 0

        for j in range(4):
            if o_act[j] == 0: continue
            hsw = 21 if (o_swd[j] >= 0 and o_swd[j] < len(dst) and dst[o_swd[j]] > 0) else 22
            lastb = o_swd[j] * 86400000 + hsw * 3600000
            while t >= lastb:
                if triple > 0.5 and ((o_swd[j] + 3) % 7) == 2: o_ngt[j] += 3
                else: o_ngt[j] += 1
                o_swd[j] += 1
                hsw = 21 if (o_swd[j] >= 0 and o_swd[j] < len(dst) and dst[o_swd[j]] > 0) else 22
                lastb = o_swd[j] * 86400000 + hsw * 3600000

            exit_px = 0.0; reason = -1
            if sd > 0:
                if b <= o_sl[j]: exit_px = o_sl[j] - slip_x; reason = 0
                elif b >= o_tp[j]: exit_px = o_tp[j]; reason = 1
            else:
                if a >= o_sl[j]: exit_px = o_sl[j] + slip_x; reason = 0
                elif a <= o_tp[j]: exit_px = o_tp[j]; reason = 1

            if reason < 0:
                cur = b if sd > 0 else a
                fav = (cur - o_ent[j]) * sd
                if fav > o_mfav[j]: o_mfav[j] = fav
                at = o_at[j]
                if o_mfav[j] >= s1s_a * at:
                    cand = o_ent[j] + sd * s1o_a * at
                    if (sd > 0 and cand > o_sl[j]) or (sd < 0 and cand < o_sl[j]): o_sl[j] = cand
                if o_mfav[j] >= s2s_a * at:
                    cand = o_ent[j] + sd * (o_mfav[j] - s2d_a * at)
                    if ((sd > 0 and cand > o_sl[j] and cand < b) or (sd < 0 and cand < o_sl[j] and cand > a)):
                        o_sl[j] = cand

            if reason >= 0:
                pnl = (exit_px - o_ent[j]) * sd - comm - extra_spread - o_ngt[j] * swap
                if o_ets[j] >= year_lo and o_ets[j] < year_hi and nt < max_tr:
                    out[nt, 0] = o_ets[j]; out[nt, 1] = t; out[nt, 2] = sd
                    out[nt, 3] = o_ent[j]; out[nt, 4] = exit_px; out[nt, 5] = reason
                    out[nt, 6] = pnl / o_rsk[j]; out[nt, 7] = o_ngt[j]; out[nt, 8] = o_rsk[j]
                    nt += 1
                o_act[j] = 0
    return out[:nt]


def run_reaper_atr(sym, tk_cache, cost_mult=1.0):
    m1 = load_tf_bars(sym, "M1"); m5 = load_tf_bars(sym, "M5")
    m1_ts = m1["ts"].astype(np.int64); m1_o = m1["o"].astype(np.float64)
    m1_h = m1["h"].astype(np.float64); m1_l = m1["l"].astype(np.float64)
    dom_hi, dom_lo = compute_left_dom(m1_h, m1_l)
    # Hourly scan points (first M1 bar of each UTC hour)
    hr_bkt = m1_ts // HOUR
    scan_idx = np.flatnonzero(np.diff(hr_bkt)) + 1
    scan_ts = m1_ts[scan_idx]
    ac = d1_atr_causal(m5)
    j5 = np.clip(np.searchsorted(m5["ts"].astype(np.int64), scan_ts, side="right") - 1, 0, len(ac["atr"]) - 1)
    scan_atr = ac["atr"][j5].astype(np.float64)

    tick = P8_TICK_SIZE[sym]; c = p8_stress_cost(sym, cost_mult); dst = _dst_table()
    # Precompute levels for all 8 subs once
    sub_px = []
    for sub in REAPER_ATR_SUBS:
        is_buy, sl_a, tp_a, s1s_a, s1o_a, s2s_a, s2d_a, p30_a, min_age, piv_win, max_look, max_p, exp_h = sub
        px = _scan_reaper_atr_levels(m1_o, m1_h, m1_l, dom_hi, dom_lo, scan_idx, scan_atr,
                                     is_buy, p30_a, min_age, piv_win, max_look, tick)
        sub_px.append(px)

    trades = []
    for yr in YEARS:
        tk = tk_cache.get((sym, yr))
        if tk is None: continue
        ts, bid, ask = tk
        ylo, yhi = YEAR_BOUNDS[yr]
        for s_i, sub in enumerate(REAPER_ATR_SUBS):
            is_buy, sl_a, tp_a, s1s_a, s1o_a, s2s_a, s2d_a, p30_a, min_age, piv_win, max_look, max_p, exp_h = sub
            exp_ms = int(exp_h * HOUR)
            keep = (scan_ts >= ylo - exp_ms - DAY) & (scan_ts <= ts[-1])
            arr = _sim_reaper_atr_sub_year(
                ts, bid, ask, scan_ts[keep], sub_px[s_i][keep], scan_atr[keep],
                is_buy, sl_a, tp_a, s1s_a, s1o_a, s2s_a, s2d_a, max_p, exp_ms,
                c["slip_entry"], c["slip_exit"], c["comm_round_turn"], c["swap_night"],
                c.get("extra_spread", 0.0), dst, float(c.get("triple_swap", 1)),
                float(ylo), float(yhi), 4000,
            )
            for k in range(len(arr)):
                r = arr[k]
                trades.append(dict(
                    entry_ts=int(r[0]), exit_ts=int(r[1]), side=int(r[2]),
                    entry=float(r[3]), exit=float(r[4]), reason=int(r[5]),
                    R=float(r[6]), nights=float(r[7]), risk=float(r[8]),
                    symbol=sym, component=f"ReaperATR_{s_i}",
                ))
    return trades


# ==============================================================================
# FAMILY C: NO-BE MEAN REVERSION (D1 RSI2 & H4 BB2.5) + FAMILY D: OVERNIGHT DRIFT
# ==============================================================================
def ev_mr_h4_bb25(sym, sd_mult=2.5, sl_atr=2.0):
    """H4 Bollinger(20, 2.5s) re-entry inside band, target middle band SMA20, SL=2.0*ATR_H4, NO BE."""
    h4 = load_tf_bars(sym, "H4")
    t4 = h4["ts"].astype(np.int64); c4 = h4["c"]
    atr4 = atr_wilder(h4["h"], h4["l"], c4, 14)
    ev_ts, ev_sd, ev_sl, ev_eod, ev_atr = [], [], [], [], []
    last_t = -10**18
    for j in range(25, len(t4) - 1):
        dec_t = int(t4[j] + 4 * HOUR)
        if dec_t - last_t < 16 * HOUR or np.isnan(atr4[j]) or atr4[j] <= 0:
            continue
        w = c4[j - 20:j]
        mu = float(np.mean(w)); std = float(np.std(w))
        if std <= 0: continue
        w_p = c4[j - 21:j - 1]
        mu_p = float(np.mean(w_p)); std_p = float(np.std(w_p))
        sd = 0
        if c4[j - 1] > mu_p + sd_mult * std_p and c4[j] <= mu + sd_mult * std:
            sd = -1
        elif c4[j - 1] < mu_p - sd_mult * std_p and c4[j] >= mu - sd_mult * std:
            sd = 1
        if sd != 0:
            last_t = dec_t
            ev_ts.append(dec_t); ev_sd.append(sd); ev_sl.append(sl_atr * float(atr4[j])); ev_eod.append(0); ev_atr.append(float(atr4[j]))
    return (np.array(ev_ts, np.int64), np.array(ev_sd, np.int8), np.array(ev_sl, np.float64),
            np.array(ev_eod, np.int64), np.array(ev_atr, np.float64))


def ev_mr_d1_rsi2(sym, long_only=False, sl_atr=2.0):
    """D1 RSI(2)<10 in D1>EMA200 (symmetric on FX, long-only on Indices), NO BE, 5-day max hold."""
    d1 = load_tf_bars(sym, "D1")
    td = d1["ts"].astype(np.int64); cd = d1["c"]
    rsi2 = rsi_wilder(cd, 2); ema200 = ema_mt5(cd, 200); atr_d = atr_wilder(d1["h"], d1["l"], cd, 14)
    ev_ts, ev_sd, ev_sl, ev_eod, ev_atr = [], [], [], [], []
    for j in range(205, len(td) - 1):
        dec_t = int(td[j] + DAY)
        if np.isnan(atr_d[j]) or atr_d[j] <= 0: continue
        sd = 0
        if cd[j] > ema200[j] and rsi2[j] <= 10.0:
            sd = 1
        elif (not long_only) and cd[j] < ema200[j] and rsi2[j] >= 90.0:
            sd = -1
        if sd != 0:
            ev_ts.append(dec_t); ev_sd.append(sd); ev_sl.append(sl_atr * float(atr_d[j]))
            ev_eod.append(dec_t + 5 * DAY); ev_atr.append(float(atr_d[j]))
    return (np.array(ev_ts, np.int64), np.array(ev_sd, np.int8), np.array(ev_sl, np.float64),
            np.array(ev_eod, np.int64), np.array(ev_atr, np.float64))


def ev_idx_overnight(sym):
    """Index Overnight Drift: Buy Cash Close (15:55 NY / 17:25 Berlin) when D1>EMA50, exit next Cash Open."""
    d1 = load_tf_bars(sym, "D1")
    td = d1["ts"].astype(np.int64); cd = d1["c"]; ema50 = ema_mt5(cd, 50)
    atr_d = atr_wilder(d1["h"], d1["l"], cd, 14); d1_cl = td + DAY
    tz = DE_TZ if sym == "DE30" else NY_TZ
    ch, cm = (17, 25) if sym == "DE30" else (15, 55)
    oh, om = (8, 0) if sym == "DE30" else (9, 30)

    ev_ts, ev_sd, ev_sl, ev_eod, ev_atr = [], [], [], [], []
    d = dt.date(2021, 1, 1)
    while d <= dt.date(2026, 12, 30):
        if d.weekday() < 4:  # Mon-Thu overnight only (no weekend gap!)
            t_in = int(dt.datetime(d.year, d.month, d.day, ch, cm, tzinfo=tz).astimezone(UTC_TZ).timestamp() * 1000)
            nd = d + dt.timedelta(days=1)
            t_out = int(dt.datetime(nd.year, nd.month, nd.day, oh, om, tzinfo=tz).astimezone(UTC_TZ).timestamp() * 1000)
            id1 = int(np.searchsorted(d1_cl, t_in, side="right")) - 1
            if id1 >= 55 and not np.isnan(atr_d[id1]) and atr_d[id1] > 0 and cd[id1] > ema50[id1]:
                ev_ts.append(t_in); ev_sd.append(1); ev_sl.append(1.5 * float(atr_d[id1]))
                ev_eod.append(t_out); ev_atr.append(float(atr_d[id1]))
        d += dt.timedelta(days=1)
    return (np.array(ev_ts, np.int64), np.array(ev_sd, np.int8), np.array(ev_sl, np.float64),
            np.array(ev_eod, np.int64), np.array(ev_atr, np.float64))


def main():
    t0 = time.time()
    lines = []
    def log(s=""):
        lines.append(s)
        print(s, flush=True)

    log("=" * 145)
    log("PHASE 8 PILLAR 3C: CTA TREND FOLLOWING, REAPER-ATR, NO-BE MEAN REVERSION & OVERNIGHT DRIFT (14 NON-XAU MARKETS)")
    log("=" * 145)

    non_xau = [s for s in P8_SYMBOLS if s != "XAUUSD"]
    reaper_syms = {"USTEC", "US30", "DE30", "USDJPY", "GBPJPY", "BTCUSD", "ETHUSD"}
    cta_streams_1x = {k: {} for k in ("CTA_H4Donch40", "CTA_H4Donch60", "CTA_D1Donch20", "CTA_H4DualDonch")}
    cta_streams_2x = {k: {} for k in ("CTA_H4Donch40", "CTA_H4Donch60", "CTA_D1Donch20", "CTA_H4DualDonch")}
    winners = []
    saved_tr = {}

    for sym in non_xau:
        tk_cache = {(sym, yr): load_year_ticks_contig(sym, yr) for yr in YEARS}
        cls = ASSET_CLASS[sym]
        log(f"\n--- {sym} ({cls}) ---")

        def run_t(sname, fn, store_cta=None):
            tr1 = fn(1.0)
            m1 = curve_metrics(tr1, sym)
            if m1["n"] < 30:
                log(f"  {sym+'_'+sname:30s} n={m1['n']:4d} (too sparse)")
                return
            tr2 = fn(2.0)
            m2 = curve_metrics(tr2, sym)
            if store_cta is not None:
                cta_streams_1x[store_cta][sym] = tr1
                cta_streams_2x[store_cta][sym] = tr2
            flag = ""
            if m1["pos_years"] >= 5 and m1["is_net"] > 0 and m1["oos_net"] > 0 and m2["pf"] >= 1.20 and m2["net_r"] > 0:
                flag = "  <== CANDIDATE"
                winners.append((sym, sname, m1, m2, tr1, tr2))
                saved_tr[(sym, sname)] = (tr1, tr2)
            log("  " + fmt_curve_row(f"{sym}_{sname}_1x", tr1, sym) +
                f" | S2x:PF={m2['pf']:4.2f} Net={m2['net_r']:+5.0f} ({m2['pos_years']}/6){flag}")

        # Family A: Universal CTA Trend (NO TP cap + Chandelier ATR Trail!)
        e_d40 = ev_cta_donchian(sym, "H4", 40, 2.5, 24, False)
        e_d60 = ev_cta_donchian(sym, "H4", 60, 2.5, 24, False)
        e_d1  = ev_cta_donchian(sym, "D1", 20, 2.0, 48, False)
        e_du  = ev_cta_donchian(sym, "H4", 20, 2.5, 24, True)
        run_t("CTA_H4Donch40",   lambda cm, _e=e_d40: run_market_sim(sym, _e, tk_cache, cm, tp_r=0.0, be_r=1.0, be_lock_r=0.05, trail_start_r=1.0, use_atr_trail=1, trail_atr_mult=2.5, comp="CTA40"), "CTA_H4Donch40")
        run_t("CTA_H4Donch60",   lambda cm, _e=e_d60: run_market_sim(sym, _e, tk_cache, cm, tp_r=0.0, be_r=1.0, be_lock_r=0.05, trail_start_r=1.0, use_atr_trail=1, trail_atr_mult=3.0, comp="CTA60"), "CTA_H4Donch60")
        run_t("CTA_D1Donch20",   lambda cm, _e=e_d1:  run_market_sim(sym, _e, tk_cache, cm, tp_r=0.0, be_r=1.0, be_lock_r=0.05, trail_start_r=1.0, use_atr_trail=1, trail_atr_mult=2.5, comp="CTAD1"), "CTA_D1Donch20")
        run_t("CTA_H4DualDonch", lambda cm, _e=e_du:  run_market_sim(sym, _e, tk_cache, cm, tp_r=0.0, be_r=1.0, be_lock_r=0.05, trail_start_r=1.0, use_atr_trail=1, trail_atr_mult=3.0, comp="CTADual"), "CTA_H4DualDonch")

        # Family B: Reaper-ATR
        if sym in reaper_syms:
            run_t("ReaperATR_8sub", lambda cm: run_reaper_atr(sym, tk_cache, cm))

        # Family C: Clean No-BE Mean Reversion
        if cls in ("FX", "Indices"):
            e_r2 = ev_mr_d1_rsi2(sym, long_only=(cls == "Indices"), sl_atr=2.0)
            e_bb = ev_mr_h4_bb25(sym, 2.5, 2.0)
            run_t("MR_D1_RSI2_NoBE", lambda cm, _e=e_r2: run_market_sim(sym, _e, tk_cache, cm, tp_r=1.5, be_r=0.0, comp="MR_RSI2"))
            run_t("MR_H4_BB25_NoBE", lambda cm, _e=e_bb: run_market_sim(sym, _e, tk_cache, cm, tp_r=1.2, be_r=0.0, comp="MR_BB25"))

        # Family D: Index Overnight Drift
        if cls == "Indices":
            e_ov = ev_idx_overnight(sym)
            run_t("Idx_Overnight_D1", lambda cm, _e=e_ov: run_market_sim(sym, _e, tk_cache, cm, tp_r=0.0, be_r=0.0, comp="Overnight"))

        del tk_cache

    # ==================================================================
    # UNIVERSAL ZERO-RETUNED MULTI-ASSET CTA BASKET EVALUATION
    # ==================================================================
    log("\n" + "=" * 145)
    log("UNIVERSAL ZERO-RETUNED MULTI-ASSET CTA TREND BASKETS (CAP=4.0R, BASE 1.0x & STRESS 2.0x)")
    log("=" * 145)
    baskets = {
        "FX_JPY(USD/GBP/EURJPY)": ["USDJPY", "GBPJPY", "EURJPY"],
        "Indices(USTEC/US30/DE30)": ["USTEC", "US30", "DE30"],
        "Crypto(BTC/ETH)": ["BTCUSD", "ETHUSD"],
        "CrossAsset6(JPY+Idx+Cry)": ["USDJPY", "GBPJPY", "USTEC", "DE30", "BTCUSD", "ETHUSD"],
        "All14_NonXAU": non_xau,
    }
    basket_pkls = {}
    for cta_nm in ("CTA_H4Donch40", "CTA_H4Donch60", "CTA_D1Donch20", "CTA_H4DualDonch"):
        log(f"\n  --- {cta_nm} ---")
        for b_nm, b_syms in baskets.items():
            d1 = {s: cta_streams_1x[cta_nm][s] for s in b_syms if s in cta_streams_1x[cta_nm]}
            d2 = {s: cta_streams_2x[cta_nm][s] for s in b_syms if s in cta_streams_2x[cta_nm]}
            if not d1: continue
            p1 = simulate_multi_portfolio(d1, cap=4.0)
            p2 = simulate_multi_portfolio(d2, cap=4.0)
            m2 = p2["metrics"]
            log("    " + fmt_curve_row(f"{b_nm}_1x", p1["trades"], "XAUUSD") +
                f" | S2x:PF={m2['pf']:4.2f} Net={m2['net_r']:+5.0f} Cal={m2['calmar']:4.2f} ({m2['pos_years']}/6)")
            basket_pkls[(cta_nm, b_nm)] = (p1["trades"], p2["trades"])

    log("\n" + "=" * 145)
    log(f"STANDALONE NON-XAU CANDIDATES (PosY>=5/6, IS>0, OOS>0, Stress2.0x PF>=1.20): {len(winners)}")
    log("=" * 145)
    winners.sort(key=lambda x: (x[3]["calmar"], x[3]["pf"]), reverse=True)
    for sym, snm, m1, m2, _, _ in winners:
        log(f"  {sym:7s} | {snm:18s} | 1x: n={m1['n']:4d} PF={m1['pf']:4.2f} Net={m1['net_r']:+6.1f} Cal={m1['calmar']:4.2f} "
            f"Stag={m1['max_stag_d']:3d}d PosM={m1['pos_m_pct']:4.1f}% | "
            f"2x: PF={m2['pf']:4.2f} Net={m2['net_r']:+6.1f} Cal={m2['calmar']:4.2f} ({m2['pos_years']}/6) | "
            f"IS={m1['is_net']:+.0f}(PF {m1['is_pf']:.2f}) OOS={m1['oos_net']:+.0f}(PF {m1['oos_pf']:.2f})")

    out_txt = os.path.join(P8_RES, "p8_multiasset_cta_reaper.txt")
    with open(out_txt, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    with open(os.path.join(P8_RES, "p8_multiasset_cta_reaper.pkl"), "wb") as f:
        pickle.dump(dict(winners=[(s, n, tr1, tr2) for s, n, _, _, tr1, tr2 in winners],
                         cta_1x=cta_streams_1x, cta_2x=cta_streams_2x, baskets=basket_pkls), f)
    print(f"\nDone in {time.time()-t0:.1f}s -> {out_txt}", flush=True)


if __name__ == "__main__":
    main()
