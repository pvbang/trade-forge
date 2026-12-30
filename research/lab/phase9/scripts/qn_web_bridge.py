"""Quantum Neon v1.26 — Persistent Real-Tick Python Bridge Worker (`qn_web_bridge.py`).

Single-source quantitative backend for the Quantum Neon Web Command Center (`server.ts`).
Serves:
  1. 16 local Exness real-tick markets (2021-2026) OHLCV across 1m/5m/15m/30m/1h/4h/1d
  2. 20-strategy catalog (`v124_web_catalog.json`, 6 groups Enum 0..19) + precomputed real-tick ledgers
  3. On-demand cross-asset real-tick Numba simulations dispatched by symbolic `enum` name
     (zero hardcoded integer strategy IDs; XAUUSD-only portfolios return explicit
     `unsupportedOnSymbol: true` on non-XAUUSD pairs).

Modes:
  python qn_web_bridge.py --worker    # Persistent JSON-lines RPC on stdin/stdout
  python qn_web_bridge.py --selftest  # Run end-to-end self-test & MQ5 contract assertions
"""
import datetime as dt
import json
import math
import os
import pickle
import re
import sys
import traceback
from collections import OrderedDict

# CRITICAL: Preserve original stdout strictly for JSON-RPC frames; route any library prints to stderr.
_RPC_OUT = sys.stdout
if "--worker" in sys.argv:
    sys.stdout = sys.stderr

import numpy as np
import pyarrow.parquet as pq

_THIS = os.path.dirname(os.path.abspath(__file__))
_LAB = os.path.dirname(os.path.dirname(_THIS))
if _THIS not in sys.path:
    sys.path.insert(0, _THIS)

from p9lib import (
    P9_DATA, YEARS, YEAR_BOUNDS, DAY, HOUR, M5, M15,
    load_year_ticks_contig, d1_atr_causal, sim_events_p9, exit_cfg, EXIT_LAB_PRESETS,
    simulate_multi_portfolio,
)
from p7lib import ema_mt5, atr_wilder
from p9_axis1_beaver_highrr import build_core_channel_events, build_ghost_h1_events
from p9_axis2_trend_event import build_trend_events
from p9_axis3_kb_highrr import _dual_trend_map, _pack
from p9_axis5_micro_infobars_ml import build_infobar_events

LAB_DATA = os.path.join(_LAB, "data")
BARS_XAU = os.path.join(LAB_DATA, "bars", "XAUUSD")
BARS_EXT = os.path.join(LAB_DATA, "bars_ext")
TICKS_EXT = os.path.join(LAB_DATA, "ticks_npy_ext")

ALL_16_SYMBOLS = [
    "XAUUSD", "XAGUSD",
    "USTEC", "US500", "US30", "DE30",
    "EURUSD", "GBPUSD", "USDJPY", "GBPJPY", "EURJPY", "AUDUSD", "USDCAD", "DXY",
    "BTCUSD", "ETHUSD",
]

INTERVAL_SEC = {
    "1m": 60,
    "5m": 300,
    "15m": 900,
    "30m": 1800,
    "1h": 3600,
    "4h": 14400,
    "1d": 86400,
}

INTERVAL_TO_XAU_FILE = {
    "1m": "M1.parquet",
    "5m": "M5.parquet",
    "15m": "M15.parquet",
    "30m": "M30.parquet",
    "1h": "H1.parquet",
    "4h": "H4.parquet",
    "1d": "D1.parquet",
}

PORTABLE_CROSS_ASSET_ENUMS = {
    "QN_STRAT_SNIPER_CONVEX_PENTA",
    "QN_STRAT_SNIPER_CONVEX_TRIO",
    "QN_STRAT_IRON_STOPS",
    "QN_STRAT_TREND_PULLBACK",
    "QN_STRAT_IDX_MR_RSI2",
    "QN_STRAT_CRYPTO_H4_CTA",
    "QN_STRAT_GLOBAL_D1_CTA",
}

SUGGESTED_PORTABLE_ENUMS = [
    "QN_STRAT_SNIPER_CONVEX_TRIO",
    "QN_STRAT_SNIPER_CONVEX_PENTA",
    "QN_STRAT_IRON_STOPS",
    "QN_STRAT_CRYPTO_H4_CTA",
]

# In-process caches (warm for the lifetime of the worker)
_CATALOG = None
_TRADES_CACHE = None
_BARS_LRU = OrderedDict()  # (symbol, interval) -> dict of numpy arrays (ts_sec, o, h, l, c, vol, spread)
_BARS_LRU_MAX = 48
_SIM_LRU = OrderedDict()   # (enum_name, symbol, costMult, from_yr, to_yr) -> list[dict] normalized trades (ms)
_SIM_LRU_MAX = 32
_SUMMARIES_CACHE = None


def _load_catalog():
    global _CATALOG
    if _CATALOG is None:
        path = os.path.join(P9_DATA, "v125_web_catalog.json")
        with open(path, "r", encoding="utf-8") as f:
            _CATALOG = json.load(f)
    return _CATALOG


def _load_trades_cache():
    global _TRADES_CACHE
    if _TRADES_CACHE is None:
        path = os.path.join(P9_DATA, "v125_trades_cache.pkl")
        with open(path, "rb") as f:
            _TRADES_CACHE = pickle.load(f)
    return _TRADES_CACHE


def _read_parquet_raw(path):
    tbl = pq.read_table(path)
    ts = tbl["ts"].to_numpy().astype(np.int64)
    o = tbl["o"].to_numpy().astype(np.float64)
    h = tbl["h"].to_numpy().astype(np.float64)
    l = tbl["l"].to_numpy().astype(np.float64)
    c = tbl["c"].to_numpy().astype(np.float64)
    vol = tbl["ticks"].to_numpy().astype(np.int64) if "ticks" in tbl.column_names else np.ones(len(ts), dtype=np.int64)
    sp = tbl["avg_spread"].to_numpy().astype(np.float64) if "avg_spread" in tbl.column_names else np.zeros(len(ts), dtype=np.float64)
    return ts, o, h, l, c, vol, sp


def _resample_bars_ms(ts_ms, o, h, l, c, vol, sp, tf_ms):
    """Vectorized fast OHLCV resampling from base bars (ms) to target tf_ms."""
    if len(ts_ms) == 0:
        return ts_ms, o, h, l, c, vol, sp
    buckets = (ts_ms // tf_ms) * tf_ms
    change = np.empty(len(buckets), dtype=np.bool_)
    change[0] = True
    change[1:] = buckets[1:] != buckets[:-1]
    starts = np.flatnonzero(change)
    ends = np.empty_like(starts)
    ends[:-1] = starts[1:]
    ends[-1] = len(buckets)

    out_ts = buckets[starts]
    out_o = o[starts]
    out_c = c[ends - 1]
    out_h = np.maximum.reduceat(h, starts)
    out_l = np.minimum.reduceat(l, starts)
    out_v = np.add.reduceat(vol, starts)
    counts = (ends - starts).astype(np.float64)
    out_sp = np.add.reduceat(sp, starts) / np.maximum(counts, 1.0)
    return out_ts, out_o, out_h, out_l, out_c, out_v, out_sp


def _sanitize_bars_dict(ts_ms, o, h, l, c, vol, sp):
    """Convert ms -> strictly ascending Unix seconds and sanitize OHLC bounds."""
    valid = (
        np.isfinite(o) & np.isfinite(h) & np.isfinite(l) & np.isfinite(c)
        & (o > 0) & (c > 0)
    )
    ts_sec = (ts_ms[valid] // 1000).astype(np.int64)
    o = o[valid]
    h = h[valid]
    l = l[valid]
    c = c[valid]
    vol = np.maximum(vol[valid], 0)
    sp = np.nan_to_num(sp[valid], nan=0.0)

    if len(ts_sec) > 1:
        # Ensure strictly ascending unique timestamps
        order = np.argsort(ts_sec, kind="mergesort")
        ts_sec = ts_sec[order]
        o = o[order]; h = h[order]; l = l[order]; c = c[order]; vol = vol[order]; sp = sp[order]
        keep = np.empty(len(ts_sec), dtype=np.bool_)
        keep[0] = True
        keep[1:] = ts_sec[1:] > ts_sec[:-1]
        ts_sec = ts_sec[keep]
        o = o[keep]; h = h[keep]; l = l[keep]; c = c[keep]; vol = vol[keep]; sp = sp[keep]

    h = np.maximum(h, np.maximum(o, c))
    l = np.minimum(l, np.minimum(o, c))
    return dict(ts_sec=ts_sec, o=o, h=h, l=l, c=c, vol=vol, sp=sp)


def get_bars_arrays(symbol, interval):
    symbol = symbol.upper().strip()
    if symbol not in ALL_16_SYMBOLS:
        raise ValueError(f"Unsupported symbol: {symbol}")
    if interval not in INTERVAL_SEC:
        raise ValueError(f"Unsupported interval: {interval}")

    key = (symbol, interval)
    if key in _BARS_LRU:
        _BARS_LRU.move_to_end(key)
        return _BARS_LRU[key]

    if symbol == "XAUUSD":
        p = os.path.join(BARS_XAU, INTERVAL_TO_XAU_FILE[interval])
        ts, o, h, l, c, vol, sp = _read_parquet_raw(p)
    else:
        base_file = "M1.parquet" if interval == "1m" else "M5.parquet"
        p = os.path.join(BARS_EXT, symbol, base_file)
        if not os.path.exists(p):
            raise FileNotFoundError(f"Missing local parquet for {symbol}: {p}")
        ts, o, h, l, c, vol, sp = _read_parquet_raw(p)
        if interval not in ("1m", "5m"):
            ts, o, h, l, c, vol, sp = _resample_bars_ms(ts, o, h, l, c, vol, sp, INTERVAL_SEC[interval] * 1000)

    data = _sanitize_bars_dict(ts, o, h, l, c, vol, sp)
    _BARS_LRU[key] = data
    if len(_BARS_LRU) > _BARS_LRU_MAX:
        _BARS_LRU.popitem(last=False)
    return data


def _load_bars_ms_dict(symbol, tf_label):
    """Return dict(ts, o, h, l, c, avg_spread, ticks) in ms for strategy event builders."""
    tf_map = {"M1": "1m", "M5": "5m", "M15": "15m", "M30": "30m", "H1": "1h", "H4": "4h", "D1": "1d"}
    arr = get_bars_arrays(symbol, tf_map[tf_label])
    return dict(
        ts=arr["ts_sec"].astype(np.int64) * 1000,
        o=arr["o"], h=arr["h"], l=arr["l"], c=arr["c"],
        avg_spread=arr["sp"], ticks=arr["vol"],
    )


def handle_summaries():
    global _SUMMARIES_CACHE
    if _SUMMARIES_CACHE is not None:
        return _SUMMARIES_CACHE
    out = {}
    for sym in ALL_16_SYMBOLS:
        try:
            d1 = get_bars_arrays(sym, "1d")
            ts = d1["ts_sec"]
            c = d1["c"]
            h = d1["h"]
            l = d1["l"]
            if len(ts) == 0:
                continue
            y26 = ts >= int(dt.datetime(2026, 1, 1, tzinfo=dt.timezone.utc).timestamp())
            last_close = float(c[-1])
            prev_close = float(c[-2]) if len(c) >= 2 else last_close
            chg_pct = ((last_close - prev_close) / prev_close * 100.0) if prev_close > 0 else 0.0
            has_ticks = os.path.exists(os.path.join(TICKS_EXT, f"{sym}_2026_ts.npy"))
            out[sym] = dict(
                symbol=sym,
                lastClose=round(last_close, 5),
                changePct=round(chg_pct, 2),
                high2026=round(float(np.max(h[y26])) if np.any(y26) else float(np.max(h)), 5),
                low2026=round(float(np.min(l[y26])) if np.any(y26) else float(np.min(l)), 5),
                minTime=int(ts[0]),
                maxTime=int(ts[-1]),
                d1Bars=int(len(ts)),
                hasTicks=bool(has_ticks),
                avgSpread=round(float(np.mean(d1["sp"][-60:])) if len(d1["sp"]) > 0 else 0.0, 5),
            )
        except Exception:
            continue
    _SUMMARIES_CACHE = out
    return out


def handle_ohlcv(params):
    symbol = str(params.get("symbol", "XAUUSD")).upper().strip()
    interval = str(params.get("interval", "15m")).lower().strip()
    limit = int(params.get("limit", 1200))
    limit = max(50, min(4000, limit))
    from_sec = params.get("fromSec")
    to_sec = params.get("toSec")
    before_sec = params.get("beforeSec")

    arr = get_bars_arrays(symbol, interval)
    ts = arr["ts_sec"]
    n = len(ts)
    if n == 0:
        return dict(
            symbol=symbol, interval=interval,
            source="Exness Real-Tick Local Parquet (2021–2026)",
            bars=[], totalBars=0, minTime=None, maxTime=None, hasMore=False, oldestTime=None, latestBar=None,
        )

    i_lo = 0
    i_hi = n
    if from_sec is not None:
        i_lo = int(np.searchsorted(ts, int(from_sec), side="left"))
    if to_sec is not None:
        i_hi = int(np.searchsorted(ts, int(to_sec), side="right"))
    if before_sec is not None:
        i_hi = min(i_hi, int(np.searchsorted(ts, int(before_sec), side="left")))

    if i_hi <= i_lo:
        # Fallback cleanly to nearest window if requested range is outside bar bounds
        i_lo = max(0, min(i_lo, n - 1))
        i_hi = min(n, i_lo + limit)

    span = i_hi - i_lo
    if span > limit:
        if from_sec is not None and to_sec is not None:
            # Center around requested window midpoint if both bounds given, else take tail
            mid = (i_lo + i_hi) // 2
            half = limit // 2
            s_lo = max(i_lo, mid - half)
            s_hi = min(i_hi, s_lo + limit)
        else:
            s_hi = i_hi
            s_lo = max(i_lo, i_hi - limit)
    else:
        s_lo, s_hi = i_lo, i_hi

    o = arr["o"]; h = arr["h"]; l = arr["l"]; c = arr["c"]; v = arr["vol"]; sp = arr["sp"]
    bars = [
        dict(
            time=int(ts[i]),
            open=round(float(o[i]), 5),
            high=round(float(h[i]), 5),
            low=round(float(l[i]), 5),
            close=round(float(c[i]), 5),
            volume=int(v[i]),
            spread=round(float(sp[i]), 5),
        )
        for i in range(s_lo, s_hi)
    ]

    latest = dict(
        time=int(ts[-1]),
        open=round(float(o[-1]), 5),
        high=round(float(h[-1]), 5),
        low=round(float(l[-1]), 5),
        close=round(float(c[-1]), 5),
        volume=int(v[-1]),
        spread=round(float(sp[-1]), 5),
    )

    return dict(
        symbol=symbol,
        interval=interval,
        source="Exness Real-Tick Local Parquet (2021–2026)",
        bars=bars,
        totalBars=int(n),
        minTime=int(ts[0]),
        maxTime=int(ts[-1]),
        hasMore=bool(s_lo > 0),
        oldestTime=bars[0]["time"] if bars else None,
        latestBar=latest,
    )


# ==============================================================================
# CROSS-ASSET REAL-TICK ON-DEMAND SIMULATOR (PORTABLE ENGINES: ENUMS 6, 7, 11..15)
# ==============================================================================
def _build_symbol_ctx(symbol):
    m5 = _load_bars_ms_dict(symbol, "M5")
    m15 = _load_bars_ms_dict(symbol, "M15")
    h1 = _load_bars_ms_dict(symbol, "H1")
    h4 = _load_bars_ms_dict(symbol, "H4")
    d1 = _load_bars_ms_dict(symbol, "D1")
    d1_vol = d1_atr_causal(m5)

    t15 = m15["ts"]; c15 = m15["c"]; h15 = m15["h"]; l15 = m15["l"]
    a15 = np.nan_to_num(atr_wilder(h15, l15, c15, 14), nan=0.0)
    bar_ctx_m15 = (t15 + M15, c15, h15, l15, a15)

    t1h = h1["ts"]; c1h = h1["c"]; h1h = h1["h"]; l1h = h1["l"]
    a1h = np.nan_to_num(atr_wilder(h1h, l1h, c1h, 14), nan=0.0)
    bar_ctx_h1 = (t1h + HOUR, c1h, h1h, l1h, a1h)

    t4 = h4["ts"]; c4 = h4["c"]; h4h = h4["h"]; l4h = h4["l"]
    a4 = np.nan_to_num(atr_wilder(h4h, l4h, c4, 14), nan=0.0)
    bar_ctx_h4 = (t4 + 4 * HOUR, c4, h4h, l4h, a4)
    e4_20 = ema_mt5(c4, 20); e4_50 = ema_mt5(c4, 50)
    h4_dir = np.where(e4_20 > e4_50, 1, np.where(e4_20 < e4_50, -1, 0)).astype(np.int8)

    td = d1["ts"]; cd = d1["c"]; hd = d1["h"]; ld = d1["l"]
    ad = np.nan_to_num(atr_wilder(hd, ld, cd, 14), nan=0.0)
    bar_ctx_d1 = (td + DAY, cd, hd, ld, ad)
    ed_20 = ema_mt5(cd, 20); ed_50 = ema_mt5(cd, 50)
    d1_dir = np.where(ed_20 > ed_50, 1, np.where(ed_20 < ed_50, -1, 0)).astype(np.int8)

    return dict(
        m5=m5, m15=m15, h1=h1, h4=h4, d1=d1, d1_vol=d1_vol,
        bar_ctx_m15=bar_ctx_m15, bar_ctx_h1=bar_ctx_h1,
        bar_ctx_h4=bar_ctx_h4, bar_ctx_d1=bar_ctx_d1,
        h4_cts=t4 + 4 * HOUR, h4_dir=h4_dir,
        d1_cts=td + DAY, d1_dir=d1_dir,
    )


def _build_m1_rangebars(symbol, m5_ts, d1_vol, mult=0.15):
    """Build causal Dynamic Range Bars from M1 closes (exact MQL5 S5 parity, works on all 16 markets)."""
    m1 = _load_bars_ms_dict(symbol, "M1")
    ts = m1["ts"]
    c = m1["c"]
    if len(ts) < 200:
        return np.zeros(0, dtype=np.int64), np.zeros(0), np.zeros(0), np.zeros(0), np.zeros(0)
    d_ts = m5_ts
    d_atr = d1_vol["atr"]
    jd = np.searchsorted(d_ts, ts, side="right") - 1

    rb_ts = []; rb_o = []; rb_h = []; rb_l = []; rb_c = []
    cur_o = float(c[0]); cur_h = cur_o; cur_l = cur_o
    for i in range(1, len(ts)):
        j = jd[i]
        if j < 20:
            cur_o = float(c[i]); cur_h = cur_o; cur_l = cur_o
            continue
        rsize = float(d_atr[j]) * mult
        if rsize <= 0.0:
            continue
        px = float(c[i])
        if px > cur_h: cur_h = px
        if px < cur_l: cur_l = px
        if (cur_h - cur_l) >= rsize:
            rb_ts.append(int(ts[i]) + 60000)
            rb_o.append(cur_o); rb_h.append(cur_h); rb_l.append(cur_l); rb_c.append(px)
            cur_o = px; cur_h = px; cur_l = px

    return (
        np.asarray(rb_ts, dtype=np.int64),
        np.asarray(rb_o, dtype=np.float64),
        np.asarray(rb_h, dtype=np.float64),
        np.asarray(rb_l, dtype=np.float64),
        np.asarray(rb_c, dtype=np.float64),
    )


def _build_limit_ema20_generic(m15, h4, d1, sl_pct=0.25, brk_lb=10, ttl_bars=12):
    """Digit-agnostic Limit EMA20 event builder (works across Gold, Indices, Forex, Crypto)."""
    t15 = m15["ts"]; h15 = m15["h"]; l15 = m15["l"]; c15 = m15["c"]
    e20 = ema_mt5(c15, 20)
    dec15 = t15 + M15
    tdir = _dual_trend_map(h4, d1, dec15)
    et, sd, sl, ref, tr, ex, ok = [], [], [], [], [], [], []
    for i in range(40, len(t15) - 1):
        d = tdir[i]
        if d == 0:
            continue
        uh = int((dec15[i] // HOUR) % 24)
        if uh >= 21:
            continue
        sld = max(c15[i] * 0.0005, c15[i] * sl_pct / 100.0)
        if d > 0 and c15[i] > np.max(h15[i - brk_lb:i]) and c15[i] > e20[i]:
            et.append(dec15[i]); sd.append(1); sl.append(-sld); ref.append(e20[i])
            tr.append(e20[i]); ex.append(dec15[i] + ttl_bars * M15); ok.append(2)
        elif d < 0 and c15[i] < np.min(l15[i - brk_lb:i]) and c15[i] < e20[i]:
            et.append(dec15[i]); sd.append(-1); sl.append(-sld); ref.append(e20[i])
            tr.append(e20[i]); ex.append(dec15[i] + ttl_bars * M15); ok.append(2)
    return _pack(et, sd, sl, ref, tr, ex, ok)


def _build_iron_events(ctx):
    """Phase 8 v3 Iron Stops (16:00 UTC + Dual H4/D1 EMA20/50 + SL 2xATR_H1)."""
    h1 = ctx["h1"]; h4 = ctx["h4"]; d1 = ctx["d1"]
    t1 = h1["ts"]; c1 = h1["c"]; h1h = h1["h"]; l1h = h1["l"]
    a1 = np.nan_to_num(atr_wilder(h1h, l1h, c1, 14), nan=0.0)
    dec1 = t1 + HOUR
    tdir = _dual_trend_map(h4, d1, dec1)
    et, sd, sl, ref, tr, ex, ok = [], [], [], [], [], [], []
    for i in range(60, len(t1) - 1):
        uh = int((dec1[i] // HOUR) % 24)
        if uh != 16:
            continue
        d = tdir[i]
        if d == 0 or a1[i] <= 0.0:
            continue
        sld = 2.0 * a1[i]
        et.append(dec1[i]); sd.append(int(d)); sl.append(-sld); ref.append(c1[i])
        tr.append(0.0); ex.append(dec1[i] + 5 * DAY); ok.append(0)
    return _pack(et, sd, sl, ref, tr, ex, ok)


def _build_rsi2_mr_events(ctx):
    """Enum 13 (QN_STRAT_IDX_MR_RSI2): US Index D1 RSI(2) <= 10 Mean-Reversion (Long-only Close > EMA200, SL 2xATR_D1)."""
    d1 = ctx["d1"]
    td = d1["ts"]; cd = d1["c"]; hd = d1["h"]; ld = d1["l"]
    e200 = ema_mt5(cd, 200)
    ad = np.nan_to_num(atr_wilder(hd, ld, cd, 14), nan=0.0)
    # Wilder RSI(2)
    diff = np.diff(cd, prepend=cd[0])
    gain = np.where(diff > 0, diff, 0.0)
    loss = np.where(diff < 0, -diff, 0.0)
    avg_g = np.zeros_like(cd); avg_l = np.zeros_like(cd)
    for i in range(2, len(cd)):
        avg_g[i] = (avg_g[i - 1] + gain[i]) * 0.5
        avg_l[i] = (avg_l[i - 1] + loss[i]) * 0.5
    rs = avg_g / np.maximum(avg_l, 1e-12)
    rsi2 = 100.0 - 100.0 / (1.0 + rs)

    dec = td + DAY
    et, sd, sl, ref, tr, ex, ok = [], [], [], [], [], [], []
    for i in range(205, len(td) - 1):
        if ad[i] <= 0.0:
            continue
        if cd[i] > e200[i] and rsi2[i] <= 10.0:
            et.append(dec[i]); sd.append(1); sl.append(-2.0 * ad[i]); ref.append(cd[i])
            tr.append(0.0); ex.append(dec[i] + 5 * DAY); ok.append(0)
    return _pack(et, sd, sl, ref, tr, ex, ok)


def _build_donchian_cta_events(bars, tf_ms, lb, sl_atr_mult, max_hold_days=30):
    ts = bars["ts"]; c = bars["c"]; h = bars["h"]; l = bars["l"]
    atr = np.nan_to_num(atr_wilder(h, l, c, 14), nan=0.0)
    dec = ts + tf_ms
    et, sd, sl, ref, tr, ex, ok = [], [], [], [], [], [], []
    for i in range(lb + 15, len(ts) - 1):
        if atr[i] <= 0.0:
            continue
        hi = np.max(h[i - lb:i])
        lo = np.min(l[i - lb:i])
        if c[i] > hi:
            et.append(dec[i]); sd.append(1); sl.append(-sl_atr_mult * atr[i]); ref.append(c[i])
            tr.append(0.0); ex.append(dec[i] + max_hold_days * DAY); ok.append(0)
        elif c[i] < lo:
            et.append(dec[i]); sd.append(-1); sl.append(-sl_atr_mult * atr[i]); ref.append(c[i])
            tr.append(0.0); ex.append(dec[i] + max_hold_days * DAY); ok.append(0)
    return _pack(et, sd, sl, ref, tr, ex, ok)


def _tag_comp(trades, tag):
    out = []
    for t in trades:
        c = dict(t)
        c["component"] = tag
        out.append(c)
    return out


def _norm_raw_trade(t, default_comp="EA"):
    side = int(t.get("side", 1))
    ent = float(t.get("entry", 0.0))
    ex = float(t.get("exit", ent))
    rsk = abs(float(t.get("risk", 0.0)))
    if rsk <= 1e-9 and ent > 0:
        rsk = max(abs(ex - ent), ent * 0.003)
    sl_init = ent - side * rsk
    reason_raw = t.get("reason", 0)
    if isinstance(reason_raw, int):
        rmap = {0: "SL", 1: "TP", 2: "MAX_HOLD", 3: "EXIT_TS", 4: "BE_TRAIL", 5: "ADV_CUT", 6: "STALL"}
        reason = rmap.get(reason_raw, str(reason_raw))
    else:
        reason = str(reason_raw)
    return dict(
        entry_ts=int(t["entry_ts"]),
        exit_ts=int(t["exit_ts"]),
        side=side,
        entry=round(ent, 5),
        exit=round(ex, 5),
        sl_init=round(sl_init, 5),
        risk=round(rsk, 5),
        R=round(float(t["R"]), 4),
        mfe_r=round(float(t.get("mfe_r", max(0.0, float(t["R"])))), 3),
        mae_r=round(float(t.get("mae_r", min(0.0, float(t["R"])))), 3),
        reason=reason,
        sub_engine=str(t.get("component", t.get("sub_engine", default_comp))),
    )


def _run_ondemand_sim(enum_name, symbol, cost_mult, from_yr=2021, to_yr=2026):
    key = (enum_name, symbol, cost_mult, from_yr, to_yr)
    if key in _SIM_LRU:
        _SIM_LRU.move_to_end(key)
        return _SIM_LRU[key]

    ctx = _build_symbol_ctx(symbol)
    tick_cache = {}
    for yr in range(from_yr, to_yr + 1):
        try:
            tick_cache[(symbol, yr)] = load_year_ticks_contig(symbol, yr)
        except Exception:
            continue
    if not tick_cache:
        raise RuntimeError(f"No real-tick data found for {symbol}")

    bar_m15 = ctx["bar_ctx_m15"]
    if enum_name in ("QN_STRAT_SNIPER_CONVEX_TRIO", "QN_STRAT_SNIPER_CONVEX_PENTA"):
        ev_s1 = build_core_channel_events(ctx, 750, 0.30, 0.0, 0.05, 2500, mode_atr=0, trend_mode=0)
        ev_s3 = build_ghost_h1_events(ctx, n_older=24, n_newer=12, sl_pct=0.30, tp_r=10.0, exp_hrs=48)
        rb = _build_m1_rangebars(symbol, ctx["m5"]["ts"], ctx["d1_vol"], mult=0.15)
        ev_s5 = build_infobar_events(rb[0], rb[1], rb[2], rb[3], rb[4], ctx["h4"], ctx["d1"],
                                     mode="donchian", lb=10, sl_bars=2, use_trend=True)
        ec_s1 = exit_cfg(be_arm_r=0.8, be_lock_r=0.15, tp_r_override=8.0)
        ec_s3 = exit_cfg(be_arm_r=1.2, be_lock_r=0.15, tp_r_override=10.0)
        ec_s5 = EXIT_LAB_PRESETS["E3_Lad_Ch35"]

        sub = {
            "S1_Core750": _tag_comp(sim_events_p9(ev_s1, symbol, cost_mult, ec_s1, 2, 4 * HOUR, 0.0, 0, bar_m15, None, tick_cache), "S1_Core750"),
            "S3_GHostH1": _tag_comp(sim_events_p9(ev_s3, symbol, cost_mult, ec_s3, 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache), "S3_GHostH1"),
            "S5_Range15": _tag_comp(sim_events_p9(ev_s5, symbol, cost_mult, ec_s5, 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache), "S5_Range15"),
        }
        if enum_name == "QN_STRAT_SNIPER_CONVEX_PENTA":
            ev_s4 = build_trend_events(ctx["m15"], ctx["h1"], ctx["h4"], ctx["d1"],
                                       htf_mode="dual_h4_d1", sess_lo=12, sess_hi=20,
                                       sl_buf_atr=0.25, require_reclaim_hl=True, sl_cap_pct=0.45)
            ev_s6 = _build_limit_ema20_generic(ctx["m15"], ctx["h4"], ctx["d1"], sl_pct=0.25, brk_lb=10, ttl_bars=12)
            sub["S4_TrendPB"] = _tag_comp(sim_events_p9(ev_s4, symbol, cost_mult, EXIT_LAB_PRESETS["E1_TP8"], 2, HOUR, 0.0, 0, bar_m15, None, tick_cache), "S4_TrendPB")
            sub["S6_LimEMA20"] = _tag_comp(sim_events_p9(ev_s6, symbol, cost_mult, EXIT_LAB_PRESETS["E1_TP8"], 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache), "S6_LimEMA20")
            raw = simulate_multi_portfolio(sub, cap=6.0)["trades"]
        else:
            raw = simulate_multi_portfolio(sub, cap=4.0)["trades"]
    elif enum_name == "QN_STRAT_IRON_STOPS":
        ev = _build_iron_events(ctx)
        ec = exit_cfg(be_arm_r=1.5, be_lock_r=0.05, step2_r=2.5, lock2_r=1.0, tp_r_override=4.0)
        raw = _tag_comp(sim_events_p9(ev, symbol, cost_mult, ec, 1, 20 * HOUR, 0.0, 0, ctx["bar_ctx_h1"], None, tick_cache), "IronStops")
    elif enum_name == "QN_STRAT_IDX_MR_RSI2":
        ev = _build_rsi2_mr_events(ctx)
        ec = exit_cfg(tp_r_override=1.5)
        raw = _tag_comp(sim_events_p9(ev, symbol, cost_mult, ec, 1, DAY, 0.0, 0, ctx["bar_ctx_d1"], None, tick_cache), "RSI2_MR")
    elif enum_name == "QN_STRAT_CRYPTO_H4_CTA":
        ev = _build_donchian_cta_events(ctx["h4"], 4 * HOUR, lb=40, sl_atr_mult=2.5, max_hold_days=30)
        ec = exit_cfg(trail_start_r=1.0, trail_atr_mult=2.5, tp_r_override=0.0)
        raw = _tag_comp(sim_events_p9(ev, symbol, cost_mult, ec, 1, DAY, 0.0, 0, ctx["bar_ctx_h4"], None, tick_cache), "H4_Donch40")
    elif enum_name == "QN_STRAT_GLOBAL_D1_CTA":
        ev = _build_donchian_cta_events(ctx["d1"], DAY, lb=20, sl_atr_mult=2.0, max_hold_days=45)
        ec = exit_cfg(trail_start_r=1.0, trail_atr_mult=2.5, tp_r_override=0.0)
        raw = _tag_comp(sim_events_p9(ev, symbol, cost_mult, ec, 1, 2 * DAY, 0.0, 0, ctx["bar_ctx_d1"], None, tick_cache), "D1_Donch20")
    elif enum_name == "QN_STRAT_TREND_PULLBACK":
        ev = build_trend_events(ctx["m15"], ctx["h1"], ctx["h4"], ctx["d1"],
                                htf_mode="h1_orig", sess_lo=12, sess_hi=20,
                                sl_buf_atr=0.25, require_reclaim_hl=False, sl_cap_pct=1.0)
        ec = exit_cfg(trail_start_r=0.5, trail_atr_mult=2.5, tp_r_override=0.0)
        raw = _tag_comp(sim_events_p9(ev, symbol, cost_mult, ec, 1, HOUR, 0.0, 0, bar_m15, None, tick_cache), "TrendPB")
    else:
        return None

    normed = [_norm_raw_trade(x) for x in raw]
    _SIM_LRU[key] = normed
    if len(_SIM_LRU) > _SIM_LRU_MAX:
        _SIM_LRU.popitem(last=False)
    return normed


def _interpolate_15x(t1, t2):
    """Linear midpoint interpolation between cached Base 1.0x and Stress 2.0x ledgers."""
    m2 = {(x["entry_ts"], x["side"], x["sub_engine"]): x for x in t2}
    out = []
    for x in t1:
        y = m2.get((x["entry_ts"], x["side"], x["sub_engine"]))
        c = dict(x)
        if y is not None:
            c["R"] = round((x["R"] + y["R"]) * 0.5, 4)
        out.append(c)
    return out


def _estimate_tp_price(enum_name, tr):
    """Honest TP estimate for chart display (returns None if open-runner/no fixed TP)."""
    sub = tr.get("sub_engine", "")
    side = tr["side"]
    ent = tr["entry"]
    rsk = tr["risk"]
    if rsk <= 0:
        return None
    if "S1_" in sub or "S4_" in sub or "S6_" in sub:
        return round(ent + side * 8.0 * rsk, 5)
    if "S3_" in sub:
        return round(ent + side * 10.0 * rsk, 5)
    if enum_name == "QN_STRAT_IRON_STOPS":
        return round(ent + side * 4.0 * rsk, 5)
    if enum_name == "QN_STRAT_IDX_MR_RSI2":
        return round(ent + side * 1.5 * rsk, 5)
    if enum_name == "QN_STRAT_TITAN_H1":
        return round(ent * (1.0 + side * 0.0033), 5)
    return None


def _downsample_equity(points, max_pts=500):
    if len(points) <= max_pts:
        return points
    n = len(points)
    picked = {0, n - 1}
    # Preserve max drawdown trough & peak equity indices
    min_dd_i = max(range(n), key=lambda i: points[i]["ddPct"])
    max_eq_i = max(range(n), key=lambda i: points[i]["equityUsd"])
    picked.add(min_dd_i); picked.add(max_eq_i)
    stride = (n - 1) / float(max_pts - 4)
    for k in range(max_pts - 4):
        picked.add(min(n - 1, int(round(k * stride))))
    return [points[i] for i in sorted(picked)]


def handle_backtest(params):
    sid = int(params.get("strategyId", 0))
    symbol = str(params.get("symbol", "XAUUSD")).upper().strip()
    cost_mult = float(params.get("costMult", 1.0))
    if cost_mult not in (1.0, 1.5, 2.0):
        cost_mult = 1.0
    from_yr = max(2021, min(2026, int(params.get("fromYear", 2021))))
    to_yr = max(from_yr, min(2026, int(params.get("toYear", 2026))))
    deposit = max(100.0, min(10_000_000.0, float(params.get("deposit", 10000.0))))
    risk_pct = max(0.05, min(10.0, float(params.get("riskPct", 1.0))))
    compounding = bool(params.get("compounding", True))

    if symbol not in ALL_16_SYMBOLS:
        raise ValueError(f"Unsupported symbol: {symbol}")
    catalog = _load_catalog()
    if sid < 0 or sid >= len(catalog):
        raise ValueError(f"Unsupported strategyId: {sid}")
    meta = catalog[sid]

    tcache = _load_trades_cache()
    cost_note = f"Exness Real Ticks · Cost Stress {cost_mult:.1f}×"
    sim_mode = "cached_exact"

    enum_name = meta["enum"]
    raw_trades = None
    if cost_mult in (1.0, 2.0) and (sid, symbol, cost_mult) in tcache:
        raw_trades = tcache[(sid, symbol, cost_mult)]
    elif cost_mult == 1.5 and (sid, symbol, 1.0) in tcache and (sid, symbol, 2.0) in tcache:
        raw_trades = _interpolate_15x(tcache[(sid, symbol, 1.0)], tcache[(sid, symbol, 2.0)])
        cost_note = "Exness Real Ticks · Stress 1.5× (interpolated from 1.0× & 2.0× tick ledgers)"
        sim_mode = "cached_interp_15x"
    elif meta.get("portable") or enum_name in PORTABLE_CROSS_ASSET_ENUMS:
        raw_trades = _run_ondemand_sim(enum_name, symbol, cost_mult, from_yr, to_yr)
        cost_note = f"Exness Real Ticks · On-Demand Cross-Asset Numba Simulation ({cost_mult:.1f}×)"
        sim_mode = "ondemand_realtick"
    else:
        enum_to_id = {c["enum"]: c["id"] for c in catalog}
        suggestions = [enum_to_id[e] for e in SUGGESTED_PORTABLE_ENUMS if e in enum_to_id]
        return dict(
            unsupportedOnSymbol=True,
            strategyId=sid,
            strategyName=meta["name"],
            symbol=symbol,
            recommendedSymbol=meta["defaultSym"],
            portableSuggestions=suggestions,
            message=(
                f"{meta['name']} (Enum {sid}) is an XAUUSD-exclusive multi-engine portfolio calibrated specifically "
                f"for Spot Gold microstructure. Switch to XAUUSD to inspect its exact 6-year real-tick ledger, "
                f"or select a portable cross-asset engine (Sniper Convex Trio/Penta, Iron Stops, Trend Pullback, "
                f"or Multi-Asset CTA/MR) to run a live real-tick simulation on {symbol}."
            ),
            mt5Reference=meta.get("mt5_2026"),
        )

    lo_ms = int(dt.datetime(from_yr, 1, 1, tzinfo=dt.timezone.utc).timestamp() * 1000)
    hi_ms = int(dt.datetime(to_yr + 1, 1, 1, tzinfo=dt.timezone.utc).timestamp() * 1000)
    filtered = [t for t in raw_trades if lo_ms <= t["entry_ts"] < hi_ms]
    filtered.sort(key=lambda x: (x["exit_ts"], x["entry_ts"]))

    eq_usd = deposit
    peak_usd = deposit
    max_dd_usd = 0.0
    max_dd_pct = 0.0

    cum_r = 0.0
    peak_r = 0.0
    max_dd_r = 0.0
    cur_cl = 0
    max_cl = 0

    gp_r = 0.0
    gl_r = 0.0
    wins = []
    losses = []
    sig_wins = []
    sig_losses = []
    hold_mins_list = []

    yr_map = {y: dict(trades=0, netR=0.0, netUsd=0.0, wins=0, gp=0.0, gl=0.0, cum=0.0, pk=0.0, dd=0.0)
              for y in range(from_yr, to_yr + 1)}
    mo_map = {}
    sub_map = {}

    eq_points = [dict(time=int(lo_ms // 1000), equityUsd=round(deposit, 2), equityR=0.0, ddPct=0.0, ddR=0.0)]
    out_trades = []

    for idx, t in enumerate(filtered):
        r = float(t["R"])
        risk_usd = (eq_usd if compounding else deposit) * (risk_pct / 100.0)
        pnl_usd = r * risk_usd
        eq_usd = max(0.0, eq_usd + pnl_usd)

        if eq_usd > peak_usd:
            peak_usd = eq_usd
        dd_usd = peak_usd - eq_usd
        dd_pct = (dd_usd / peak_usd * 100.0) if peak_usd > 0 else 0.0
        if dd_usd > max_dd_usd: max_dd_usd = dd_usd
        if dd_pct > max_dd_pct: max_dd_pct = dd_pct

        cum_r += r
        if cum_r > peak_r:
            peak_r = cum_r
        dd_r = peak_r - cum_r
        if dd_r > max_dd_r:
            max_dd_r = dd_r

        if r > 0:
            gp_r += r
            wins.append(r)
            cur_cl = 0
        else:
            gl_r += -r
            losses.append(-r)
            cur_cl += 1
            if cur_cl > max_cl:
                max_cl = cur_cl

        if r >= 0.5:
            sig_wins.append(r)
        elif r <= -0.5:
            sig_losses.append(-r)

        entry_sec = int(t["entry_ts"] // 1000)
        exit_sec = int(t["exit_ts"] // 1000)
        hold_m = max(1, int(round((exit_sec - entry_sec) / 60.0)))
        hold_mins_list.append(hold_m)

        dt_ent = dt.datetime.fromtimestamp(entry_sec, tz=dt.timezone.utc)
        yr = dt_ent.year
        if yr in yr_map:
            ym = yr_map[yr]
            ym["trades"] += 1
            ym["netR"] += r
            ym["netUsd"] += pnl_usd
            if r > 0:
                ym["wins"] += 1
                ym["gp"] += r
            else:
                ym["gl"] += -r
            ym["cum"] += r
            if ym["cum"] > ym["pk"]: ym["pk"] = ym["cum"]
            if (ym["pk"] - ym["cum"]) > ym["dd"]: ym["dd"] = ym["pk"] - ym["cum"]

        mk = (yr, dt_ent.month)
        if mk not in mo_map:
            mo_map[mk] = dict(year=yr, month=dt_ent.month, netR=0.0, trades=0)
        mo_map[mk]["netR"] += r
        mo_map[mk]["trades"] += 1

        sub = t.get("sub_engine", meta["name"])
        if sub not in sub_map:
            sub_map[sub] = dict(name=sub, trades=0, wins=0, netR=0.0, gp=0.0, gl=0.0, maxWinR=0.0)
        sm = sub_map[sub]
        sm["trades"] += 1
        sm["netR"] += r
        if r > 0:
            sm["wins"] += 1
            sm["gp"] += r
            if r > sm["maxWinR"]: sm["maxWinR"] = r
        else:
            sm["gl"] += -r

        eq_points.append(dict(
            time=exit_sec,
            equityUsd=round(eq_usd, 2),
            equityR=round(cum_r, 2),
            ddPct=round(dd_pct, 2),
            ddR=round(dd_r, 2),
        ))

        out_trades.append(dict(
            id=idx + 1,
            entryTime=entry_sec,
            exitTime=exit_sec,
            side="LONG" if t["side"] > 0 else "SHORT",
            entryPrice=t["entry"],
            exitPrice=t["exit"],
            stopLoss=t["sl_init"],
            takeProfitEst=_estimate_tp_price(enum_name, t),
            riskDist=t["risk"],
            rMultiple=round(r, 3),
            pnlUsd=round(pnl_usd, 2),
            equityAfterUsd=round(eq_usd, 2),
            mfeR=t["mfe_r"],
            maeR=t["mae_r"],
            holdMins=hold_m,
            reason=t["reason"],
            subEngine=sub,
        ))

    n_tr = len(out_trades)
    n_yrs = max(1, to_yr - from_yr + 1)
    cal_days = max(1.0, n_yrs * 365.25)
    tpd = n_tr / cal_days
    wr = (len(wins) / n_tr * 100.0) if n_tr > 0 else 0.0
    avg_w = (sum(wins) / len(wins)) if wins else 0.0
    avg_l = (sum(losses) / len(losses)) if losses else 1.0
    rr_all = (avg_w / avg_l) if avg_l > 0 else 0.0
    rr_sig = ((sum(sig_wins) / len(sig_wins)) / (sum(sig_losses) / len(sig_losses))) if (sig_wins and sig_losses) else rr_all
    pf = (gp_r / gl_r) if gl_r > 0 else (99.9 if gp_r > 0 else 0.0)
    ann_r = cum_r / n_yrs
    calmar = (ann_r / max_dd_r) if max_dd_r > 0 else 0.0
    pos_yrs = sum(1 for ym in yr_map.values() if ym["trades"] > 0 and ym["netR"] > 0)

    yearly = [
        dict(
            year=y,
            trades=ym["trades"],
            netR=round(ym["netR"], 2),
            netUsd=round(ym["netUsd"], 2),
            winRate=round((ym["wins"] / ym["trades"] * 100.0) if ym["trades"] > 0 else 0.0, 1),
            pf=round((ym["gp"] / ym["gl"]) if ym["gl"] > 0 else (99.9 if ym["gp"] > 0 else 0.0), 2),
            maxDdR=round(ym["dd"], 2),
        )
        for y, ym in sorted(yr_map.items())
    ]

    monthly = [
        dict(year=v["year"], month=v["month"], netR=round(v["netR"], 2), trades=v["trades"])
        for _, v in sorted(mo_map.items())
    ]

    sub_engines = [
        dict(
            name=sm["name"],
            trades=sm["trades"],
            winRate=round((sm["wins"] / sm["trades"] * 100.0) if sm["trades"] > 0 else 0.0, 1),
            netR=round(sm["netR"], 2),
            pf=round((sm["gp"] / sm["gl"]) if sm["gl"] > 0 else (99.9 if sm["gp"] > 0 else 0.0), 2),
            avgR=round(sm["netR"] / sm["trades"], 3) if sm["trades"] > 0 else 0.0,
            maxWinR=round(sm["maxWinR"], 2),
        )
        for sm in sorted(sub_map.values(), key=lambda x: -x["netR"])
    ]

    return dict(
        unsupportedOnSymbol=False,
        strategyId=sid,
        strategyName=meta["name"],
        symbol=symbol,
        costMult=cost_mult,
        fromYear=from_yr,
        toYear=to_yr,
        deposit=deposit,
        riskPct=risk_pct,
        compounding=compounding,
        simMode=sim_mode,
        costModelNote=cost_note,
        dataSource="Exness Real-Tick Engine (Python/Numba) — Reference MT5 Model=4 for Authoritative Production Validation",
        mt5Reference=meta.get("mt5_2026"),
        metrics=dict(
            trades=n_tr,
            tradesPerDay=round(tpd, 2),
            winRate=round(wr, 1),
            rrAll=round(rr_all, 2),
            rrSig=round(rr_sig, 2),
            profitFactor=round(pf, 2),
            netR=round(cum_r, 2),
            netUsd=round(eq_usd - deposit, 2),
            returnPct=round((eq_usd - deposit) / deposit * 100.0, 1),
            maxDdR=round(max_dd_r, 2),
            maxDdPct=round(max_dd_pct, 2),
            maxDdUsd=round(max_dd_usd, 2),
            calmar=round(calmar, 2),
            maxConsecLosses=int(max_cl),
            maxWinR=round(max(wins) if wins else 0.0, 2),
            avgHoldHours=round((sum(hold_mins_list) / len(hold_mins_list) / 60.0) if hold_mins_list else 0.0, 2),
            positiveYears=int(pos_yrs),
            totalYears=int(n_yrs),
        ),
        equityCurve=_downsample_equity(eq_points, 500),
        yearly=yearly,
        monthly=monthly,
        subEngines=sub_engines,
        trades=out_trades,
    )


def dispatch(action, params):
    if action == "ping":
        return dict(pong=True, markets=len(ALL_16_SYMBOLS), strategies=len(_load_catalog()))
    if action == "catalog":
        return _load_catalog()
    if action == "summaries":
        return handle_summaries()
    if action == "ohlcv":
        return handle_ohlcv(params or {})
    if action == "backtest":
        return handle_backtest(params or {})
    raise ValueError(f"Unknown action: {action}")


def run_worker():
    # Pre-warm catalog & trades cache on startup
    _load_catalog()
    _load_trades_cache()
    _RPC_OUT.write(json.dumps({"ready": True, "markets": len(ALL_16_SYMBOLS), "strategies": len(_CATALOG)}) + "\n")
    _RPC_OUT.flush()

    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        req_id = None
        try:
            req = json.loads(line)
            req_id = req.get("id")
            action = req.get("action")
            params = req.get("params", {})
            data = dispatch(action, params)
            payload = json.dumps({"id": req_id, "ok": True, "data": data}, allow_nan=False)
        except Exception as e:
            payload = json.dumps({"id": req_id, "ok": False, "error": str(e), "trace": traceback.format_exc(limit=4)})
        _RPC_OUT.write(payload + "\n")
        _RPC_OUT.flush()


def run_selftest():
    print("=== qn_web_bridge.py v1.26 SELFTEST ===", flush=True)
    cat = dispatch("catalog", {})
    assert len(cat) == 20, f"Expected 20 strategies, got {len(cat)}"

    # Contract check against latest Quantum Neon v*.mq5 (dynamic discovery, matches build.py)
    ea_dir = os.path.join(os.path.dirname(os.path.dirname(_LAB)), "ea", "QuantumNeon")
    mq5_files = sorted(f for f in os.listdir(ea_dir) if f.lower().endswith(".mq5"))
    assert mq5_files, f"No .mq5 found in {ea_dir}"
    mq5_name = mq5_files[-1]
    mq5_p = os.path.join(ea_dir, mq5_name)
    src = open(mq5_p, "r", encoding="utf-8").read()
    m = re.search(r"enum\s+ENUM_QN_STRATEGY\s*\{(.*?)\};", src, re.S)
    assert m, f"ENUM_QN_STRATEGY missing in {mq5_name}"
    mq5_enums = {int(em.group(2)): em.group(1) for em in re.finditer(r"(QN_STRAT_\w+)\s*=\s*(\d+)", m.group(1))}
    for c in cat:
        assert mq5_enums[c["id"]] == c["enum"], f"Contract drift at {c['id']}: {c['enum']} != {mq5_enums[c['id']]}"
    print(f"[PASS] catalog: {len(cat)} strategies loaded & 100% matched against {mq5_name}", flush=True)

    sums = dispatch("summaries", {})
    assert len(sums) == 16, f"Expected 16 market summaries, got {len(sums)}"
    print(f"[PASS] summaries: {len(sums)} markets loaded (XAUUSD last={sums['XAUUSD']['lastClose']}, BTCUSD last={sums['BTCUSD']['lastClose']})", flush=True)

    for sym, tf in [("XAUUSD", "15m"), ("BTCUSD", "1h"), ("USTEC", "1d"), ("EURUSD", "15m")]:
        o = dispatch("ohlcv", {"symbol": sym, "interval": tf, "limit": 500})
        bars = o["bars"]
        assert len(bars) >= 100, f"{sym} {tf} too few bars: {len(bars)}"
        assert bars[0]["time"] < 2_000_000_000, f"Timestamp not in seconds: {bars[0]['time']}"
        for i in range(1, len(bars)):
            assert bars[i]["time"] > bars[i - 1]["time"], "Non-monotonic bar time"
        print(f"[PASS] ohlcv {sym} {tf}: {len(bars)} bars (range {bars[0]['time']}..{bars[-1]['time']})", flush=True)

    # Active v1.25+ enum IDs: 0=Apex Hybrid, 1=Flagship Penta, 7=Sniper Penta, 8=Sniper Trio, 13=Index MR, 14=Crypto H4 CTA
    for sid, sym, cm in [(0, "XAUUSD", 1.0), (1, "XAUUSD", 1.0), (7, "XAUUSD", 1.0), (8, "XAUUSD", 2.0), (13, "USTEC", 1.0), (14, "BTCUSD", 1.0)]:
        r = dispatch("backtest", {"strategyId": sid, "symbol": sym, "costMult": cm, "fromYear": 2021, "toYear": 2026})
        assert not r["unsupportedOnSymbol"]
        assert r["metrics"]["trades"] > 0
        assert r["trades"][0]["entryTime"] < 2_000_000_000
        if sid == 0:
            assert r["metrics"]["trades"] == 7976, f"Enum 0 Apex Hybrid trade count drift: {r['metrics']['trades']}"
        if sid == 1:
            assert r["metrics"]["trades"] == 5254, f"Enum 1 Flagship Penta trade count drift: {r['metrics']['trades']}"
        print(f"[PASS] cached backtest Enum {sid:2d} ({cat[sid]['name']:22s}) {sym:6s} {cm:.1f}x: n={r['metrics']['trades']} NetR={r['metrics']['netR']:+.1f} PF={r['metrics']['profitFactor']:.2f}", flush=True)

    # Test 1.5x interpolated (Enum 8 = Sniper Convex Trio)
    r15 = dispatch("backtest", {"strategyId": 8, "symbol": "XAUUSD", "costMult": 1.5, "fromYear": 2021, "toYear": 2026})
    assert r15["simMode"] == "cached_interp_15x" and r15["metrics"]["trades"] > 0
    print(f"[PASS] interp 1.5x Enum 8 (Sniper Trio) XAUUSD: NetR={r15['metrics']['netR']:+.1f}", flush=True)

    # Test on-demand cross-asset real-tick simulation (Enum 8 Sniper Trio on BTCUSD, Enum 11 Iron Stops on EURUSD)
    r_btc8 = dispatch("backtest", {"strategyId": 8, "symbol": "BTCUSD", "costMult": 1.0, "fromYear": 2021, "toYear": 2026})
    assert r_btc8["simMode"] == "ondemand_realtick" and r_btc8["metrics"]["trades"] > 50
    print(f"[PASS] on-demand real-tick Enum 8 BTCUSD: n={r_btc8['metrics']['trades']} NetR={r_btc8['metrics']['netR']:+.1f} PF={r_btc8['metrics']['profitFactor']:.2f}", flush=True)

    r_eu11 = dispatch("backtest", {"strategyId": 11, "symbol": "EURUSD", "costMult": 1.0, "fromYear": 2021, "toYear": 2026})
    assert r_eu11["simMode"] == "ondemand_realtick" and r_eu11["metrics"]["trades"] > 20
    print(f"[PASS] on-demand real-tick Enum 11 (Iron Stops) EURUSD: n={r_eu11['metrics']['trades']} NetR={r_eu11['metrics']['netR']:+.1f} PF={r_eu11['metrics']['profitFactor']:.2f}", flush=True)

    # Test unsupported XAUUSD-only on EURUSD
    r_unsup = dispatch("backtest", {"strategyId": 0, "symbol": "EURUSD", "costMult": 1.0})
    assert r_unsup["unsupportedOnSymbol"] is True
    assert r_unsup["portableSuggestions"] == [8, 7, 11, 14], f"Unexpected suggestions: {r_unsup['portableSuggestions']}"
    print("[PASS] unsupportedOnSymbol guard for Enum 0 on EURUSD (suggestions=[8, 7, 11, 14])", flush=True)

    # Verify strict JSON serialization (no NaN/Inf)
    json.dumps(r_btc8, allow_nan=False)
    print("=== ALL SELFTESTS PASSED ===", flush=True)


if __name__ == "__main__":
    if "--worker" in sys.argv:
        run_worker()
    else:
        run_selftest()
