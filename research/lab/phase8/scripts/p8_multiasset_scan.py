"""Phase 8 Pillar 3A: Multi-Asset Alpha Discovery Across All 15 Real-Tick Markets (2021-2026).

Strict Anti-Overfit & Volatility-Normalized Architecture:
  - ZERO per-symbol magic-number curve fitting: every family uses universal ATR_D1 / ATR_H1 multiples.
  - Evaluates Base 1.0x AND Stress 2.0x on every (Symbol, Strategy) pair.
  - Reports IS (2021-2024) vs OOS (2025-2026) + full Phase 8 Curve Quality Metrics.

3 Strategy Families:
  1. Core-ATR  (M15 channel breakout + early BE_ARM, ATR_D1 normalized) -> all 15 symbols
  2. Titan-ATR & UBS-ATR (H1/M30 pivot breakout + asymmetric lock-in)   -> all 15 symbols
  3. Asset-Class-Native Session/Trend + Early BE_ARM:
     - Indices (USTEC, US30, US500 @ 09:30 NY; DE30 @ 08:00 Berlin): ORB 15m/30m/60m + Early BE
     - FX (GBPJPY, EURJPY, USDJPY, GBPUSD, EURUSD, AUDUSD, USDCAD): Asia Range Brk + DualTrend H1
     - Crypto (BTCUSD, ETHUSD): 24/7 H1 Donchian 48h/72h + Early BE (full 18.25%/yr swap)
"""
import argparse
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
    DAY, HOUR, M5, FULL_LO, FULL_HI,
    load_tf_bars, load_year_ticks_contig, d1_atr_causal, p8_stress_cost,
    curve_metrics, fmt_curve_row, _dst_table,
)
import p6_beaver_core as CORE
import p6_ubs_v2_titan_full as UBT
from p7lib import ema_mt5, atr_wilder

NY_TZ = ZoneInfo("America/New_York")
DE_TZ = ZoneInfo("Europe/Berlin")
UTC_TZ = dt.timezone.utc


# ==============================================================================
# UNIVERSAL TICK-EXACT SESSION / RANGE / DONCHIAN BREAKOUT + EARLY BE_ARM KERNEL
# ==============================================================================
@njit(cache=True)
def _sim_bracket_stop_year(
    ts, bid, ask,
    ev_start, ev_end, ev_eod, ev_hi, ev_lo, ev_sl_dist, ev_allow_dir,
    tp_r, be_arm_r, be_lock_r, max_trades_per_ev,
    slip_e, slip_x, comm, swap, extra_spread, dst, triple,
    year_lo, year_hi, max_tr,
):
    """Tick-exact bracket stop breakout simulator with early BE_ARM + EOD flatten.
    ev_allow_dir: 0 = both sides, 1 = buy only, -1 = sell only.
    ev_eod: 0 = no EOD close (multi-day hold allowed), else UTC ms timestamp to flatten.
    """
    out = np.zeros((max_tr, 10), dtype=np.float64)
    nt = 0
    n = len(ts)
    ne = len(ev_start)
    ei = 0

    # Active bracket window
    w_act = 0
    w_end = np.int64(0); w_eod = np.int64(0)
    w_hi = 0.0; w_lo = 0.0; w_sld = 0.0; w_dir = 0; w_taken = 0

    # Single open position
    p_act = 0; p_sd = 0
    p_ent = 0.0; p_sl = 0.0; p_tp = 0.0; p_rsk = 0.0
    p_ets = np.int64(0); p_eod = np.int64(0)
    p_ngt = np.int64(0); p_swd = np.int64(0); p_be = 0

    for i in range(n):
        t = ts[i]; b = float(bid[i]); a = float(ask[i])

        # Load next bracket window
        while ei < ne and ev_start[ei] <= t:
            if p_act == 0:
                w_act = 1
                w_end = ev_end[ei]
                w_eod = ev_eod[ei]
                w_hi = ev_hi[ei]
                w_lo = ev_lo[ei]
                w_sld = ev_sl_dist[ei]
                w_dir = ev_allow_dir[ei]
                w_taken = 0
            ei += 1

        if w_act == 1 and t >= w_end:
            w_act = 0

        # Entry trigger
        if p_act == 0 and w_act == 1 and w_taken < max_trades_per_ev and w_sld > 0.0:
            if (w_dir == 0 or w_dir == 1) and a >= w_hi:
                px = (w_hi if w_hi > a else a) + slip_e
                sl = px - w_sld
                tp = px + w_sld * tp_r
                p_act = 1; p_sd = 1; p_ent = px; p_sl = sl; p_tp = tp; p_rsk = w_sld
                p_ets = t; p_eod = w_eod; p_ngt = 0; p_swd = t // 86400000; p_be = 0
                w_taken += 1
                if w_taken >= max_trades_per_ev:
                    w_act = 0
            elif (w_dir == 0 or w_dir == -1) and b <= w_lo:
                px = (w_lo if w_lo < b else b) - slip_e
                sl = px + w_sld
                tp = px - w_sld * tp_r
                p_act = 1; p_sd = -1; p_ent = px; p_sl = sl; p_tp = tp; p_rsk = w_sld
                p_ets = t; p_eod = w_eod; p_ngt = 0; p_swd = t // 86400000; p_be = 0
                w_taken += 1
                if w_taken >= max_trades_per_ev:
                    w_act = 0

        # Manage open position
        if p_act == 1:
            hsw = 21 if (p_swd >= 0 and p_swd < len(dst) and dst[p_swd] > 0) else 22
            lastb = p_swd * 86400000 + hsw * 3600000
            while t >= lastb:
                if triple > 0.5 and ((p_swd + 3) % 7) == 2:
                    p_ngt += 3
                else:
                    p_ngt += 1
                p_swd += 1
                hsw = 21 if (p_swd >= 0 and p_swd < len(dst) and dst[p_swd] > 0) else 22
                lastb = p_swd * 86400000 + hsw * 3600000

            exit_px = 0.0; reason = -1
            if p_sd > 0:
                if b <= p_sl:
                    exit_px = p_sl - slip_x; reason = 0
                elif b >= p_tp:
                    exit_px = p_tp; reason = 1
            else:
                if a >= p_sl:
                    exit_px = p_sl + slip_x; reason = 0
                elif a <= p_tp:
                    exit_px = p_tp; reason = 1

            # EOD forced exit
            if reason < 0 and p_eod > 0 and t >= p_eod:
                exit_px = (b - slip_x) if p_sd > 0 else (a + slip_x)
                reason = 2

            # Early BE_ARM lock-in (on live tick, matching CoreEngine/Titan)
            if reason < 0 and p_be == 0 and be_arm_r > 0.0:
                fav = (b - p_ent) if p_sd > 0 else (p_ent - a)
                if fav >= be_arm_r * p_rsk:
                    cand = p_ent + p_sd * be_lock_r * p_rsk
                    if (p_sd > 0 and cand > p_sl) or (p_sd < 0 and cand < p_sl):
                        p_sl = cand
                        p_be = 1

            if reason >= 0:
                pnl = (exit_px - p_ent) * p_sd - comm - extra_spread - p_ngt * swap
                if p_ets >= year_lo and p_ets < year_hi and nt < max_tr:
                    out[nt, 0] = p_ets; out[nt, 1] = t; out[nt, 2] = p_sd
                    out[nt, 3] = p_ent; out[nt, 4] = exit_px; out[nt, 5] = reason
                    out[nt, 6] = pnl / p_rsk; out[nt, 7] = p_ngt; out[nt, 8] = p_rsk
                    nt += 1
                p_act = 0

    return out[:nt]


# ==============================================================================
# FAMILY 1: CORE-ATR (M15 CHANNEL BREAKOUT + EARLY BE_ARM, ATR_D1 NORMALIZED)
# ==============================================================================
def run_core_atr(sym, specs, cost_mult=1.0, tick_cache=None):
    ctx = CORE.prep_symbol_core(sym)
    c = p8_stress_cost(sym, cost_mult)
    dst = _dst_table()
    trades = []
    for yr in YEARS:
        tk = tick_cache.get((sym, yr)) if tick_cache is not None else load_year_ticks_contig(sym, yr)
        if tk is None:
            continue
        ts, bid, ask = tk
        ylo, yhi = YEAR_BOUNDS[yr]
        for sp in specs:
            st = ctx["h4_ts"]; at = ctx["atr_h4"]
            b_arr, s_arr = ctx["lookbacks"][sp["lb"]][0], ctx["lookbacks"][sp["lb"]][1]
            allow = np.ones(len(st), dtype=np.int8)
            exp_ms = int(sp["exp_m"] * 60000)
            keep = (st >= ylo - exp_ms - 4 * HOUR) & (st <= ts[-1])
            arr = CORE._sim_core_channel_year(
                ts, bid, ask, st[keep], b_arr[keep], s_arr[keep], allow[keep], at[keep],
                1, sp["sl"], sp["tp"], sp["min_d"], sp["step"], exp_ms, sp["max_p"], 0,
                sp["be_arm"], sp["be_lock"], 0.0, 0, ctx["m15_ts"], ctx["m15_o"],
                c["slip_entry"], c["slip_exit"], c["comm_round_turn"], c["swap_night"],
                c.get("extra_spread", 0.0), dst, float(c.get("triple_swap", 1)),
                0.0,  # spread_cap=0 (real spread embedded + stress 2.0x!)
                float(ylo), float(yhi), 8000,
            )
            for k in range(len(arr)):
                r = arr[k]
                trades.append(dict(
                    entry_ts=int(r[0]), exit_ts=int(r[1]), side=int(r[2]),
                    entry=float(r[3]), exit=float(r[4]), reason=int(r[5]),
                    R=float(r[6]), nights=float(r[7]), risk=float(r[8]),
                    symbol=sym, component=sp["name"],
                ))
    return trades


# ==============================================================================
# FAMILY 2: TITAN-ATR & UBS-ATR (ATR_D1 NORMALIZED)
# ==============================================================================
def run_titan_atr(sym, sl_a=0.45, tp_a=0.35, fr_a=0.045, lock_arm=0.12, lock_off=0.03,
                  cost_mult=1.0, tick_cache=None):
    ev_ts, ev_lvl, ev_dir, ev_exp, ev_atr = UBT.build_titan_pivot_events(sym, "H1", 24, 26, 141)
    m1 = load_tf_bars(sym, "M1"); m15 = load_tf_bars(sym, "M15")
    m1_ts = m1["ts"].astype(np.int64); m1_o = m1["o"].astype(np.float64)
    m15_ts = m15["ts"].astype(np.int64); m15_o = m15["o"].astype(np.float64)
    c = p8_stress_cost(sym, cost_mult)
    dst = _dst_table()
    use_fri = 0 if ASSET_CLASS.get(sym) == "Crypto" else 1
    trades = []
    for yr in YEARS:
        tk = tick_cache.get((sym, yr)) if tick_cache is not None else load_year_ticks_contig(sym, yr)
        if tk is None:
            continue
        ts, bid, ask = tk
        ylo, yhi = YEAR_BOUNDS[yr]
        keep = (ev_ts >= ylo - 141 * HOUR) & (ev_ts <= ts[-1])
        arr = UBT._titan_h1_sim_year(
            ts, bid, ask,
            ev_ts[keep], ev_lvl[keep], ev_dir[keep], ev_exp[keep], ev_atr[keep],
            1, sl_a, tp_a, fr_a, lock_arm, lock_off,
            0, 0, use_fri,
            m1_ts, m1_o, m15_ts, m15_o,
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
                symbol=sym, component="TitanATR",
            ))
    return trades


def run_ubs_atr_univ(sym, sl_f=0.30, tp_f=0.24, tr_f=0.07, gap_f=0.45,
                     cost_mult=1.0, tick_cache=None):
    ctx = UBT.prep_ubs_symbol(sym)
    ac = ctx["atr_ctx"]; atr = ac["atr"]; ref = ac["meds"][250]; ds = ac["day_scale"]
    c = p8_stress_cost(sym, cost_mult)
    tick = P8_TICK_SIZE[sym]; dst = _dst_table()
    trades = []
    for yr in YEARS:
        tk = tick_cache.get((sym, yr)) if tick_cache is not None else load_year_ticks_contig(sym, yr)
        if tk is None:
            continue
        ts, bid, ask = tk
        ylo, yhi = YEAR_BOUNDS[yr]
        keep = (ctx["ts5"] >= ylo - 738000000 - 600000) & (ctx["ts5"] <= ts[-1])
        arr = UBT._sim_ubs_v2_year(
            ts, bid, ask,
            ctx["ts5"][keep], ctx["ph1"][keep], ctx["pl1"][keep], atr[keep], ref[keep], ds[keep],
            ctx["ts5"][keep], ctx["ph2"][keep], ctx["pl2"][keep], atr[keep], ref[keep], ds[keep],
            sl_f, tp_f, tr_f, tr_f, gap_f, UBT.OFF_FRAC[0], UBT.OFF_FRAC[1], UBT.OFF_FRAC[2],
            0.0, 0.40, 1.00, 60.0, 0, 0,
            ctx["m15_ts"], ctx["m15_o"],
            738000000.0, c["slip_entry"], c["slip_exit"], c["comm_round_turn"], c["swap_night"],
            c.get("extra_spread", 0.0), dst, float(c.get("triple_swap", 1)), float(tick),
            float(ylo), float(yhi), 12000,
        )
        for k in range(len(arr)):
            r = arr[k]
            trades.append(dict(
                entry_ts=int(r[0]), exit_ts=int(r[1]), side=int(r[2]),
                entry=float(r[3]), exit=float(r[4]), reason=int(r[5]),
                R=float(r[6]), nights=float(r[7]), risk=float(r[8]),
                symbol=sym, component="UBS_ATR",
            ))
    return trades


# ==============================================================================
# FAMILY 3: ASSET-CLASS-NATIVE SESSION & DONCHIAN ENGINES + EARLY BE_ARM
# ==============================================================================
def build_index_orb_events(sym, or_mins=30, sl_lo_atr=0.25, sl_hi_atr=0.75):
    """Build strictly causal Opening Range Breakout events for US indices (09:30 NY) or DE30 (08:00 Berlin)."""
    m5 = load_tf_bars(sym, "M5")
    ac = d1_atr_causal(m5)
    ts5 = m5["ts"].astype(np.int64); h5 = m5["h"]; l5 = m5["l"]; atr5 = ac["atr"]
    tz = DE_TZ if sym == "DE30" else NY_TZ
    open_h, open_m = (8, 0) if sym == "DE30" else (9, 30)
    close_h, close_m = (17, 25) if sym == "DE30" else (15, 55)

    ev_s, ev_e, ev_eod, ev_hi, ev_lo, ev_sld, ev_dir = [], [], [], [], [], [], []
    d = dt.date(2021, 1, 1)
    end_d = dt.date(2026, 12, 31)
    while d <= end_d:
        if d.weekday() < 5:
            t_open = int(dt.datetime(d.year, d.month, d.day, open_h, open_m, tzinfo=tz).astimezone(UTC_TZ).timestamp() * 1000)
            t_or_end = t_open + or_mins * 60000
            t_eod = int(dt.datetime(d.year, d.month, d.day, close_h, close_m, tzinfo=tz).astimezone(UTC_TZ).timestamp() * 1000)
            t_trig_end = t_eod - 60 * 60000
            i0 = int(np.searchsorted(ts5, t_open, side="left"))
            i1 = int(np.searchsorted(ts5, t_or_end, side="left"))
            if i1 > i0 and i1 < len(ts5) and atr5[i1] > 0:
                hi = float(np.max(h5[i0:i1]))
                lo = float(np.min(l5[i0:i1]))
                rng = hi - lo
                at = float(atr5[i1])
                if rng > 0 and at > 0:
                    sld = float(np.clip(rng, sl_lo_atr * at, sl_hi_atr * at))
                    ev_s.append(t_or_end); ev_e.append(t_trig_end); ev_eod.append(t_eod)
                    ev_hi.append(hi); ev_lo.append(lo); ev_sld.append(sld); ev_dir.append(0)
        d += dt.timedelta(days=1)
    return (np.array(ev_s, np.int64), np.array(ev_e, np.int64), np.array(ev_eod, np.int64),
            np.array(ev_hi, np.float64), np.array(ev_lo, np.float64),
            np.array(ev_sld, np.float64), np.array(ev_dir, np.int8))


def build_fx_asia_events(sym, use_d1_trend=False, sl_lo_atr=0.25, sl_hi_atr=0.70):
    """Build strictly causal Asia Range (00:00-06:00 UTC) London Open Breakout events for FX."""
    m5 = load_tf_bars(sym, "M5")
    d1 = load_tf_bars(sym, "D1")
    ac = d1_atr_causal(m5)
    ts5 = m5["ts"].astype(np.int64); h5 = m5["h"]; l5 = m5["l"]; atr5 = ac["atr"]
    d1_ts = d1["ts"].astype(np.int64); d1_c = d1["c"].astype(np.float64)
    ema20 = ema_mt5(d1_c, 20); ema50 = ema_mt5(d1_c, 50)
    d1_close_t = d1_ts + DAY

    ev_s, ev_e, ev_eod, ev_hi, ev_lo, ev_sld, ev_dir = [], [], [], [], [], [], []
    d = dt.date(2021, 1, 1)
    end_d = dt.date(2026, 12, 31)
    while d <= end_d:
        if d.weekday() < 5:
            t0 = int(dt.datetime(d.year, d.month, d.day, 0, 0, tzinfo=UTC_TZ).timestamp() * 1000)
            t_end_asia = t0 + 6 * HOUR
            t_trig_end = t0 + 16 * HOUR
            t_eod = t0 + 20 * HOUR
            i0 = int(np.searchsorted(ts5, t0, side="left"))
            i1 = int(np.searchsorted(ts5, t_end_asia, side="left"))
            if i1 - i0 >= 24 and i1 < len(ts5) and atr5[i1] > 0:
                hi = float(np.max(h5[i0:i1]))
                lo = float(np.min(l5[i0:i1]))
                rng = hi - lo
                at = float(atr5[i1])
                if rng > 0 and at > 0:
                    sld = float(np.clip(rng, sl_lo_atr * at, sl_hi_atr * at))
                    allow = 0
                    if use_d1_trend:
                        id1 = int(np.searchsorted(d1_close_t, t_end_asia, side="right")) - 1
                        if id1 < 50:
                            d += dt.timedelta(days=1); continue
                        allow = 1 if ema20[id1] > ema50[id1] else -1
                    ev_s.append(t_end_asia); ev_e.append(t_trig_end); ev_eod.append(t_eod)
                    ev_hi.append(hi); ev_lo.append(lo); ev_sld.append(sld); ev_dir.append(allow)
        d += dt.timedelta(days=1)
    return (np.array(ev_s, np.int64), np.array(ev_e, np.int64), np.array(ev_eod, np.int64),
            np.array(ev_hi, np.float64), np.array(ev_lo, np.float64),
            np.array(ev_sld, np.float64), np.array(ev_dir, np.int8))


def build_crypto_donchian_events(sym, lookback_h=48, sl_atr=0.55):
    """Strictly causal H1 Donchian breakout on 24/7 Crypto (closed bars shift 1..lookback_h)."""
    h1 = load_tf_bars(sym, "H1")
    m5 = load_tf_bars(sym, "M5")
    ac = d1_atr_causal(m5)
    ts5 = m5["ts"].astype(np.int64); atr5 = ac["atr"]
    t1 = h1["ts"].astype(np.int64); h1h = h1["h"]; h1l = h1["l"]

    ev_s, ev_e, ev_eod, ev_hi, ev_lo, ev_sld, ev_dir = [], [], [], [], [], [], []
    # Re-arm every 4 hours with strictly closed lookback_h H1 bars
    for j in range(lookback_h + 1, len(t1), 4):
        t_start = int(t1[j])
        j5 = int(np.searchsorted(ts5, t_start, side="right")) - 1
        if j5 < 0 or atr5[j5] <= 0:
            continue
        hi = float(np.max(h1h[j - lookback_h:j]))
        lo = float(np.min(h1l[j - lookback_h:j]))
        sld = sl_atr * float(atr5[j5])
        if sld > 0:
            ev_s.append(t_start); ev_e.append(t_start + 4 * HOUR); ev_eod.append(0)
            ev_hi.append(hi); ev_lo.append(lo); ev_sld.append(sld); ev_dir.append(0)
    return (np.array(ev_s, np.int64), np.array(ev_e, np.int64), np.array(ev_eod, np.int64),
            np.array(ev_hi, np.float64), np.array(ev_lo, np.float64),
            np.array(ev_sld, np.float64), np.array(ev_dir, np.int8))


def sim_bracket_events(sym, ev_tuple, tp_r=1.0, be_arm_r=0.35, be_lock_r=0.05,
                       cost_mult=1.0, tick_cache=None, comp_name="Bracket"):
    ev_s, ev_e, ev_eod, ev_hi, ev_lo, ev_sld, ev_dir = ev_tuple
    c = p8_stress_cost(sym, cost_mult)
    dst = _dst_table()
    trades = []
    for yr in YEARS:
        tk = tick_cache.get((sym, yr)) if tick_cache is not None else load_year_ticks_contig(sym, yr)
        if tk is None:
            continue
        ts, bid, ask = tk
        ylo, yhi = YEAR_BOUNDS[yr]
        keep = (ev_s >= ylo - DAY) & (ev_s <= ts[-1])
        arr = _sim_bracket_stop_year(
            ts, bid, ask,
            ev_s[keep], ev_e[keep], ev_eod[keep], ev_hi[keep], ev_lo[keep], ev_sld[keep], ev_dir[keep],
            tp_r, be_arm_r, be_lock_r, 1,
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
                symbol=sym, component=comp_name,
            ))
    return trades


# ==============================================================================
# MAIN MULTI-ASSET SCANNER
# ==============================================================================
CORE_PRESETS = {
    "CoreATR_HiWR": [
        dict(name="CA_1500", lb=1500, sl=0.45, tp=1.30, min_d=0.20, step=0.005, exp_m=5000, max_p=1, be_arm=0.10, be_lock=0.02),
        dict(name="CA_500",  lb=500,  sl=0.45, tp=0.35, min_d=0.15, step=-0.005, exp_m=5000, max_p=1, be_arm=0.10, be_lock=0.02),
    ],
    "CoreATR_Swing": [
        dict(name="CS_1500", lb=1500, sl=0.60, tp=1.50, min_d=0.22, step=0.005, exp_m=5000, max_p=1, be_arm=0.15, be_lock=0.03),
        dict(name="CS_500",  lb=500,  sl=0.60, tp=0.60, min_d=0.18, step=-0.005, exp_m=5000, max_p=1, be_arm=0.15, be_lock=0.03),
    ],
    "CoreATR_Combo3": [
        dict(name="CC_1100", lb=1100, sl=0.45, tp=0.40, min_d=0.22, step=0.005, exp_m=10000, max_p=2, be_arm=0.11, be_lock=0.025),
        dict(name="CC_1600", lb=1600, sl=0.75, tp=2.00, min_d=0.22, step=0.005, exp_m=15000, max_p=1, be_arm=0.11, be_lock=0.025),
        dict(name="CC_500",  lb=500,  sl=0.45, tp=0.45, min_d=0.18, step=-0.005, exp_m=5000, max_p=1, be_arm=0.11, be_lock=0.025),
    ],
}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--symbols", nargs="+", default=None)
    a = ap.parse_args()
    syms = a.symbols or P8_SYMBOLS

    t0 = time.time()
    lines = []
    def log(s=""):
        lines.append(s)
        print(s, flush=True)

    log("=" * 145)
    log(f"PHASE 8 PILLAR 3A: MULTI-ASSET ALPHA SCAN ACROSS {len(syms)} REAL-TICK MARKETS (2021-2026, BASE 1.0x & STRESS 2.0x)")
    log("=" * 145)

    winners = []  # (sym, strat_name, m1, m2, tr1, tr2)
    all_res = {}

    for sym in syms:
        # Verify ticks exist for all 6 years
        tk_cache = {}
        ok = True
        for yr in YEARS:
            tk = load_year_ticks_contig(sym, yr)
            if tk is None or len(tk[0]) == 0:
                ok = False; break
            tk_cache[(sym, yr)] = tk
        if not ok:
            log(f"\n[SKIP] {sym}: missing yearly tick npy")
            continue

        cls = ASSET_CLASS.get(sym, "Other")
        log(f"\n--- {sym} ({cls}) ---")

        def test_pair(sname, fn_sim):
            tr1 = fn_sim(1.0)
            m1 = curve_metrics(tr1, sym)
            if m1["n"] < 60:
                log(f"  {sym+'_'+sname:30s} n={m1['n']:4d} (too sparse)")
                return
            tr2 = fn_sim(2.0)
            m2 = curve_metrics(tr2, sym)
            flag = ""
            if m1["pos_years"] >= 5 and m1["is_net"] > 0 and m1["oos_net"] > 0 and m2["pf"] >= 1.25 and m2["net_r"] > 0:
                flag = "  <== CANDIDATE"
                winners.append((sym, sname, m1, m2, tr1, tr2))
            log("  " + fmt_curve_row(f"{sym}_{sname}_1x", tr1, sym) +
                f" | S2x:PF={m2['pf']:4.2f} Net={m2['net_r']:+5.0f} ({m2['pos_years']}/6){flag}")
            all_res[(sym, sname)] = dict(m1=m1, m2=m2)

        # Family 1: Core-ATR
        for p_nm, sp in CORE_PRESETS.items():
            test_pair(p_nm, lambda cm, _sp=sp: run_core_atr(sym, _sp, cm, tk_cache))

        # Family 2: Titan-ATR & UBS-ATR
        test_pair("TitanATR_Fast", lambda cm: run_titan_atr(sym, 0.45, 0.35, 0.045, 0.12, 0.03, cm, tk_cache))
        test_pair("TitanATR_Wide", lambda cm: run_titan_atr(sym, 0.55, 0.55, 0.045, 0.16, 0.04, cm, tk_cache))
        test_pair("UBS_ATR_Univ",  lambda cm: run_ubs_atr_univ(sym, 0.30, 0.24, 0.07, 0.45, cm, tk_cache))

        # Family 3: Asset-Class-Native
        if cls == "Indices":
            ev15 = build_index_orb_events(sym, 15, 0.20, 0.60)
            ev30 = build_index_orb_events(sym, 30, 0.25, 0.75)
            ev60 = build_index_orb_events(sym, 60, 0.30, 0.80)
            test_pair("IdxORB15_HiWR", lambda cm, _e=ev15: sim_bracket_events(sym, _e, 0.85, 0.30, 0.05, cm, tk_cache, "ORB15"))
            test_pair("IdxORB30_HiWR", lambda cm, _e=ev30: sim_bracket_events(sym, _e, 1.00, 0.35, 0.05, cm, tk_cache, "ORB30"))
            test_pair("IdxORB60_Asym", lambda cm, _e=ev60: sim_bracket_events(sym, _e, 1.50, 0.40, 0.05, cm, tk_cache, "ORB60"))
        elif cls == "FX":
            ev_a0 = build_fx_asia_events(sym, False, 0.25, 0.70)
            ev_a1 = build_fx_asia_events(sym, True, 0.25, 0.70)
            test_pair("FX_AsiaBrk_HiWR",  lambda cm, _e=ev_a0: sim_bracket_events(sym, _e, 1.00, 0.35, 0.05, cm, tk_cache, "AsiaBrk"))
            test_pair("FX_AsiaBrk_Trend", lambda cm, _e=ev_a1: sim_bracket_events(sym, _e, 1.50, 0.45, 0.05, cm, tk_cache, "AsiaTrd"))
        elif cls == "Crypto":
            ev_d48 = build_crypto_donchian_events(sym, 48, 0.55)
            ev_d72 = build_crypto_donchian_events(sym, 72, 0.65)
            test_pair("Cry_Donch48_BE", lambda cm, _e=ev_d48: sim_bracket_events(sym, _e, 1.20, 0.35, 0.05, cm, tk_cache, "Donch48"))
            test_pair("Cry_Donch72_BE", lambda cm, _e=ev_d72: sim_bracket_events(sym, _e, 2.00, 0.50, 0.05, cm, tk_cache, "Donch72"))

        # Free tick cache for this symbol to keep RAM bounded
        del tk_cache

    log("\n" + "=" * 145)
    log(f"CANDIDATES PASSING SCREENING GATE (PosY>=5/6, IS>0, OOS>0, Stress2.0x PF>=1.25): {len(winners)}")
    log("=" * 145)
    winners.sort(key=lambda x: (x[3]["calmar"], x[3]["pf"]), reverse=True)
    for sym, snm, m1, m2, _, _ in winners:
        log(f"  {sym:7s} | {snm:18s} | 1x: n={m1['n']:4d} PF={m1['pf']:4.2f} Net={m1['net_r']:+6.1f} Cal={m1['calmar']:4.2f} "
            f"Stag={m1['max_stag_d']:3d}d PosM={m1['pos_m_pct']:4.1f}% | "
            f"2x: PF={m2['pf']:4.2f} Net={m2['net_r']:+6.1f} Cal={m2['calmar']:4.2f} ({m2['pos_years']}/6) | "
            f"IS={m1['is_net']:+.0f}(PF {m1['is_pf']:.2f}) OOS={m1['oos_net']:+.0f}(PF {m1['oos_pf']:.2f})")

    out_txt = os.path.join(P8_RES, "p8_multiasset_scan.txt")
    with open(out_txt, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    out_pkl = os.path.join(P8_RES, "p8_multiasset_scan.pkl")
    with open(out_pkl, "wb") as f:
        pickle.dump(dict(winners=[(s, n, tr1, tr2) for s, n, _, _, tr1, tr2 in winners], all_res=all_res), f)
    print(f"\nDone in {time.time()-t0:.1f}s -> {out_txt}", flush=True)


if __name__ == "__main__":
    main()
