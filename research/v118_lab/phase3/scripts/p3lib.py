"""Phase 3 shared library: multi-asset M5/H1/H4/D1 bar loaders, session helpers, cost models."""
import os, glob
import numpy as np
import pyarrow.parquet as pq

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DATA = os.path.join(ROOT, "data")
DAY = 86_400_000
HOUR = 3_600_000
M5 = 300_000

# per-symbol price scale used in int32 yearly tick caches
TICK_SCALE = {"XAUUSD": 1000, "XAGUSD": 1000, "EURUSD": 100000, "GBPUSD": 100000,
              "USDJPY": 1000, "BTCUSD": 100, "US500": 100, "DXY": 1000}

ORDER = ["XAUUSD", "XAGUSD", "BTCUSD", "US500", "EURUSD", "GBPUSD", "USDJPY", "DXY"]


def _find_bars(symbol, tf):
    p1 = os.path.join(DATA, "bars", symbol, tf + ".parquet")
    if os.path.exists(p1):
        return p1
    p2 = os.path.join(DATA, "bars_ext", symbol, tf + ".parquet")
    if os.path.exists(p2):
        return p2
    return None


def load_m5(symbol):
    p = _find_bars(symbol, "M5")
    t = pq.read_table(p)
    out = {k: t[k].to_numpy() for k in t.column_names}
    for k in ("o", "h", "l", "c", "avg_spread", "max_spread"):
        if k in out:
            out[k] = out[k].astype(np.float64)
    out["ts"] = out["ts"].astype(np.int64)
    return out


def resample_m5(m5, minutes):
    """Aggregate UTC-aligned M5 bars into OHLC bars of `minutes` length."""
    T = int(minutes) * 60000
    ts = m5["ts"]
    bucket = (ts // T) * T
    idx = np.flatnonzero(np.diff(bucket)) + 1
    starts = np.concatenate(([0], idx))
    ends = np.concatenate((idx, [len(ts)]))
    out = dict(ts=bucket[starts], o=m5["o"][starts], h=np.maximum.reduceat(m5["h"], starts),
               l=np.minimum.reduceat(m5["l"], starts), c=m5["c"][ends - 1],
               avg_spread=np.add.reduceat(m5["avg_spread"], starts) / (ends - starts),
               ticks=np.add.reduceat(m5["ticks"].astype(np.int64), starts).astype(np.int64))
    return out


def m5_cached(symbol):
    return load_m5(symbol)


def price_at_boundary(m5, b, tol=15 * 60000):
    """Price at UTC boundary b: open of first bar >= b (within tol) else close of last bar < b (within tol)."""
    ts = m5["ts"]
    j = np.searchsorted(ts, b, side="left")
    if j < len(ts) and ts[j] - b <= tol:
        return m5["o"][j]
    j2 = j - 1
    if j2 >= 0 and b - (ts[j2] + M5) <= tol:
        return m5["c"][j2]
    return np.nan


def price_at_boundary_vec(m5, bs, tol=15 * 60000):
    ts = m5["ts"]; o = m5["o"]; c = m5["c"]
    j = np.searchsorted(ts, bs, side="left")
    out = np.full(len(bs), np.nan)
    ok = (j < len(ts)) & (ts[np.minimum(j, len(ts) - 1)] - bs <= tol)
    out[ok] = o[j[ok]]
    j2 = j - 1
    ok2 = (~ok) & (j2 >= 0) & (bs - (ts[np.maximum(j2, 0)] + M5) <= tol)
    out[ok2] = c[j2[ok2]]
    return out


# default cost models (per price unit; embedded tick spread is already in bid/ask)
# comm $7/lot round-turn converted to price units; slips ~0.3x median spread; swap ~3.65%/yr of notional,
# BTC 18.25%/yr; triple swap on Wednesday rollover.
COST = {
    "XAUUSD": dict(slip_entry=0.05, slip_exit=0.05, comm_round_turn=0.07, swap_night=0.20,
                   extra_spread=0.0, triple_swap=1, limit_buf=0.03, stress_spread=0.125),
    "XAGUSD": dict(slip_entry=0.010, slip_exit=0.010, comm_round_turn=0.0014, swap_night=0.0030,
                   extra_spread=0.0, triple_swap=1, limit_buf=0.006, stress_spread=0.0255),
    "BTCUSD": dict(slip_entry=5.0, slip_exit=5.0, comm_round_turn=7.0, swap_night=20.0,
                   extra_spread=0.0, triple_swap=1, limit_buf=3.0, stress_spread=15.7),
    "US500": dict(slip_entry=0.25, slip_exit=0.25, comm_round_turn=0.0, swap_night=0.60,
                  extra_spread=0.0, triple_swap=1, limit_buf=0.15, stress_spread=0.88),
    "EURUSD": dict(slip_entry=0.000018, slip_exit=0.000018, comm_round_turn=0.00007, swap_night=0.00006,
                   extra_spread=0.0, triple_swap=1, limit_buf=0.00001, stress_spread=0.00006),
    "GBPUSD": dict(slip_entry=0.000022, slip_exit=0.000022, comm_round_turn=0.00007, swap_night=0.00007,
                   extra_spread=0.0, triple_swap=1, limit_buf=0.000012, stress_spread=0.00007),
    "USDJPY": dict(slip_entry=0.0025, slip_exit=0.0025, comm_round_turn=0.010, swap_night=0.008,
                   extra_spread=0.0, triple_swap=1, limit_buf=0.0015, stress_spread=0.00685),
    "DXY": dict(slip_entry=0.005, slip_exit=0.005, comm_round_turn=0.01, swap_night=0.01,
                extra_spread=0.0, triple_swap=0, limit_buf=0.003),
}
