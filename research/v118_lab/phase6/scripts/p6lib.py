"""Phase 6 shared quantitative evaluation, causal ATR/volatility context, and lookahead audit library.

Reuses simlib, p3lib, p4lib, p4_validate, and p5lib without duplicating core loaders/cost tables.
Adds Phase 6 requirements:
  - Winrate, AvgWinR, AvgLossR, Expectancy R
  - Monthly trade-count distribution & 2025-2026 drought detector (<5 trades/mo, min 2026 monthly trades)
  - 2026 SL USD median/p90 & minimum account size for 0.01 lot @ 1% risk (small-account friendliness)
  - Causal multi-window D1 ATR14 medians, quantiles (p25/p30/p35/p40), and GoldBeaver 60d daily range scale
  - Automated Lookahead Bias Audit: Truncation ("Time-Travel") + Future-Corruption test
"""
import os
import sys
import datetime as dt
import numpy as np

_THIS = os.path.dirname(os.path.abspath(__file__))
_LAB = os.path.dirname(os.path.dirname(_THIS))
for p in (
    os.path.join(_LAB, "scripts"),
    os.path.join(_LAB, "phase3", "scripts"),
    os.path.join(_LAB, "phase4", "scripts"),
    os.path.join(_LAB, "phase5", "scripts"),
):
    if p not in sys.path:
        sys.path.insert(0, p)

from simlib import load_bars, load_ticks, _dst_table, simulate_events, metrics
from p3lib import load_m5, resample_m5, DAY, HOUR, M5
from p4lib import COST, metrics_p4, fmt_p4, stitched_summary, drop_top5, sessions_for_dates
from p4_validate import stress_c
from p5lib import (
    YEARS, FULL_DAYS, SPLIT_MS, fixed_metrics, robust_stats, fmt_robust,
    segment_stats, bootstrap_ci, simulate_portfolio, fmt_portfolio,
)

P6_ROOT = os.path.dirname(_THIS)
P6_RES = os.path.join(P6_ROOT, "results")
P6_CHARTS = os.path.join(P6_ROOT, "charts")
P6_DATA = os.path.join(_LAB, "data", "phase6")
for d in (P6_RES, P6_CHARTS, P6_DATA):
    os.makedirs(d, exist_ok=True)

TICK_SIZE = {
    "XAUUSD": 0.01, "XAGUSD": 0.001, "BTCUSD": 0.01, "USTEC": 0.01,
    "US500": 0.01, "US30": 0.1, "EURUSD": 0.00001, "USDJPY": 0.001, "GBPUSD": 0.00001,
}

# Lot value per $1 price move for 0.01 min lot (used for $10k @ 1% small-account audit)
MIN_LOT_USD_PER_PT = {
    "XAUUSD": 1.0,    # 0.01 lot * 100 oz = $1 / $1 move
    "XAGUSD": 50.0,   # 0.01 lot * 5000 oz = $50 / $1 move
    "BTCUSD": 0.01,   # 0.01 lot * 1 BTC = $0.01 / $1 move
    "USTEC": 0.01,    # 0.01 lot * 1 contract (Exness/Vantage index CFD)
    "US500": 0.01,
    "US30": 0.01,
}

YEAR_BOUNDS = {
    y: (
        int(dt.datetime(y, 1, 1, tzinfo=dt.timezone.utc).timestamp() * 1000),
        int(dt.datetime(y + 1, 1, 1, tzinfo=dt.timezone.utc).timestamp() * 1000),
    )
    for y in range(2021, 2027)
}

_BAR_CACHE = {}


def load_tf_bars(symbol, tf):
    """Load bar dict(ts, o, h, l, c, avg_spread, ...) for any symbol and TF (M1/M5/M15/M30/H1/H4/D1)."""
    key = (symbol, tf)
    if key in _BAR_CACHE:
        return _BAR_CACHE[key]
    tf_min = {"M1": 1, "M5": 5, "M15": 15, "M30": 30, "H1": 60, "H4": 240, "D1": 1440}
    try:
        b = load_bars(symbol, tf)
        if len(b["ts"]) > 100:
            out = {k: (v.astype(np.int64) if k in ("ts", "ticks") else v.astype(np.float64)) for k, v in b.items()}
            _BAR_CACHE[key] = out
            return out
    except Exception:
        pass
    m5 = load_m5(symbol)
    if tf == "M5":
        _BAR_CACHE[key] = m5
        return m5
    out = resample_m5(m5, tf_min[tf])
    _BAR_CACHE[key] = out
    return out


def load_year_ticks_contig(symbol, yr):
    """Return contiguous (ts int64, bid float32, ask float32) for Numba."""
    tk = load_ticks(symbol, yr)
    if tk is None:
        return None
    return (
        np.ascontiguousarray(tk["ts"], dtype=np.int64),
        np.ascontiguousarray(tk["bid"], dtype=np.float32),
        np.ascontiguousarray(tk["ask"], dtype=np.float32),
    )


def d1_atr_causal(m5, period=14, med_windows=(40, 60, 90, 120, 250)):
    """Compute strictly causal previous-closed UTC D1 ATR14, trailing medians, quantiles,
    and GoldBeaver 60-day daily-range scale, mapped onto M5 timestamps (zero lookahead)."""
    d1 = resample_m5(m5, 1440)
    t = d1["ts"].astype(np.int64)
    h = d1["h"].astype(np.float64)
    l = d1["l"].astype(np.float64)
    c = d1["c"].astype(np.float64)
    nd = len(t)
    pc = np.concatenate(([c[0]], c[:-1]))
    tr = np.maximum(h - l, np.maximum(np.abs(h - pc), np.abs(l - pc)))
    rng = h - l
    atr = np.full(nd, np.nan)
    cs = np.concatenate(([0.0], np.cumsum(tr)))
    for i in range(period, nd):
        atr[i] = (cs[i + 1] - cs[i + 1 - period]) / period

    meds = {w: np.full(nd, np.nan) for w in med_windows}
    q25_120 = np.full(nd, np.nan)
    q35_120 = np.full(nd, np.nan)
    q40_120 = np.full(nd, np.nan)
    day_scale = np.ones(nd, dtype=np.float64)

    for i in range(1, nd):
        for w in med_windows:
            sl = atr[max(0, i - w):i]
            sl = sl[np.isfinite(sl)]
            if len(sl) >= 10:
                meds[w][i] = np.median(sl)
        sl120 = atr[max(0, i - 120):i]
        sl120 = sl120[np.isfinite(sl120)]
        if len(sl120) >= 15:
            q25_120[i] = np.percentile(sl120, 25)
            q35_120[i] = np.percentile(sl120, 35)
            q40_120[i] = np.percentile(sl120, 40)
        r60 = rng[max(0, i - 60):i]
        if len(r60) >= 20:
            rm = np.median(r60)
            if rm > 0:
                day_scale[i] = np.clip(rng[i] / rm, 0.5, 2.0)

    ts = m5["ts"].astype(np.int64)
    # Previous CLOSED UTC day: d1 bar at t[j] closes at t[j] + DAY <= ts
    j = np.searchsorted(t + DAY, ts, side="right") - 1
    ok = j >= 0
    jj = np.maximum(j, 0)
    out_atr = np.where(ok, np.nan_to_num(atr[jj], nan=0.0), 0.0)
    out_meds = {}
    for w in med_windows:
        mv = meds[w][jj]
        out_meds[w] = np.where(ok & np.isfinite(mv) & (mv > 0), mv, out_atr)
    out = dict(
        atr=out_atr,
        meds=out_meds,
        q25_120=np.where(ok & np.isfinite(q25_120[jj]) & (q25_120[jj] > 0), q25_120[jj], out_atr),
        q35_120=np.where(ok & np.isfinite(q35_120[jj]) & (q35_120[jj] > 0), q35_120[jj], out_atr),
        q40_120=np.where(ok & np.isfinite(q40_120[jj]) & (q40_120[jj] > 0), q40_120[jj], out_atr),
        day_scale=np.where(ok, day_scale[jj], 1.0),
    )
    return out


def is_first_friday_utc(ts_ms):
    """Causal 1st-Friday-of-month NFP proxy (uniform across all years 2021-2026)."""
    d = dt.datetime.fromtimestamp(ts_ms / 1000, dt.timezone.utc)
    return d.weekday() == 4 and d.day <= 7


def p6_metrics(trades, symbol="XAUUSD", span_days=FULL_DAYS):
    """Comprehensive Phase 6 metrics including WR, monthly drought, small-account SL audit, IS/VAL/OOS."""
    if not trades:
        return dict(
            n=0, wr=0.0, pf=0.0, exp_r=0.0, avg_win_r=0.0, avg_loss_r=0.0,
            net_r=0.0, ann_r=0.0, maxdd_r=0.0, calmar=0.0, tpd=0.0,
            pos_months_pct=0.0, worst_month_r=0.0, max_cl=0, pos_years=0,
            years={}, segs={}, min_m_2026=0, drought_25_26=24,
            sl_med_2026=0.0, sl_p90_2026=0.0, min_acct_1pct=0.0,
            monthly_counts={}, monthly_r={},
        )
    tr = sorted(trades, key=lambda x: x["exit_ts"])
    R = np.array([t["R"] for t in tr], dtype=np.float64)
    wins = R[R > 0]
    losses = R[R <= 0]
    wr = float(len(wins) / len(R)) * 100.0
    gp = float(wins.sum())
    gl = float(-losses.sum())
    pf = gp / gl if gl > 1e-12 else (99.0 if gp > 0 else 0.0)
    fm = fixed_metrics(tr, span_days=span_days)
    segs = segment_stats(tr)

    # Monthly counts and R across all 72 months 2021-01..2026-12
    m_cnt = {}
    m_r = {}
    for y in range(2021, 2027):
        for mo in range(1, 13):
            k = f"{y}-{mo:02d}"
            m_cnt[k] = 0
            m_r[k] = 0.0
    for t in tr:
        d = dt.datetime.fromtimestamp(t["entry_ts"] / 1000, dt.timezone.utc)
        k = f"{d.year}-{d.month:02d}"
        if k in m_cnt:
            m_cnt[k] += 1
            m_r[k] += t["R"]
    c2026 = [m_cnt[f"2026-{mo:02d}"] for mo in range(1, 13)]
    c2526 = [m_cnt[f"{y}-{mo:02d}"] for y in (2025, 2026) for mo in range(1, 13)]
    min_m_2026 = int(min(c2026))
    drought_25_26 = int(sum(1 for c in c2526 if c < 5))

    # Small-account SL audit (2026 trades)
    y26_lo = YEAR_BOUNDS[2026][0]
    sl26 = [float(t["risk"]) for t in tr if t["entry_ts"] >= y26_lo and t.get("risk", 0.0) > 0]
    if not sl26:
        sl26 = [float(t["risk"]) for t in tr if t.get("risk", 0.0) > 0]
    sl_med = float(np.median(sl26)) if sl26 else 0.0
    sl_p90 = float(np.percentile(sl26, 90)) if sl26 else 0.0
    usd_pt = MIN_LOT_USD_PER_PT.get(symbol, 1.0)
    min_acct_1pct = sl_p90 * usd_pt * 100.0  # $ account where 0.01 lot SL <= 1%

    pos_years = sum(1 for y in YEARS if fm["years"].get(y, {}).get("net", 0.0) > 0)
    return dict(
        n=len(tr), wr=wr, pf=float(pf), exp_r=float(R.mean()),
        avg_win_r=float(wins.mean()) if len(wins) else 0.0,
        avg_loss_r=float(losses.mean()) if len(losses) else 0.0,
        net_r=fm["net"], ann_r=fm["ann"], maxdd_r=fm["dd"], calmar=fm["cal"],
        tpd=fm["tpd"], pos_months_pct=fm["posm"], worst_month_r=fm["worstm"],
        max_cl=fm["cl"], pos_years=pos_years, years=fm["years"], segs=segs,
        min_m_2026=min_m_2026, drought_25_26=drought_25_26,
        sl_med_2026=sl_med, sl_p90_2026=sl_p90, min_acct_1pct=min_acct_1pct,
        monthly_counts=m_cnt, monthly_r=m_r,
    )


def fmt_p6(name, trades, symbol="XAUUSD"):
    m = p6_metrics(trades, symbol=symbol)
    if m["n"] == 0:
        return f"{name:34s} n=0"
    yrs = " ".join(f"{y}:{m['years'].get(y,{}).get('net',0.0):+.0f}" for y in YEARS)
    return (
        f"{name:34s} n={m['n']:4d} WR={m['wr']:4.1f}% PF={m['pf']:4.2f} "
        f"Net={m['net_r']:+7.1f} Ann={m['ann_r']:+5.1f} DD={m['maxdd_r']:5.1f} Cal={m['calmar']:4.2f} "
        f"CL={m['max_cl']:2d} tpd={m['tpd']:.2f} PosM={m['pos_months_pct']:3.0f}% "
        f"m26>={m['min_m_2026']:2d} SL90={m['sl_p90_2026']:5.1f} PosY={m['pos_years']}/6 | {yrs}"
    )


def run_lookahead_audit(sim_fn, cutoff_date="2024-06-30", check_before="2024-06-01"):
    """Mechanical Lookahead Audit (Truncation + Future-Corruption).

    sim_fn(mode, cutoff_ms) -> list of trades where:
      - mode == 'full': run on full 2021-2026 data
      - mode == 'truncate': truncate all bars & ticks strictly <= cutoff_ms
      - mode == 'corrupt': replace all bar/tick prices after cutoff_ms + 15d with 99999.0
    Returns dict(trunc_pass, corrupt_pass, n_checked, diffs_trunc, diffs_corrupt).
    """
    cutoff_ms = int(dt.datetime.fromisoformat(cutoff_date).replace(tzinfo=dt.timezone.utc).timestamp() * 1000)
    check_ms = int(dt.datetime.fromisoformat(check_before).replace(tzinfo=dt.timezone.utc).timestamp() * 1000)

    def _key_list(tr):
        sub = [t for t in tr if t["exit_ts"] < check_ms]
        sub.sort(key=lambda x: (x["entry_ts"], x["exit_ts"], x["side"]))
        return [
            (t["entry_ts"], t["exit_ts"], t["side"], round(t["entry"], 4), round(t["exit"], 4), round(t["R"], 5))
            for t in sub
        ]

    base = _key_list(sim_fn("full", cutoff_ms))
    trunc = _key_list(sim_fn("truncate", cutoff_ms))
    corr = _key_list(sim_fn("corrupt", cutoff_ms))

    trunc_pass = (base == trunc) and (len(base) > 0)
    corrupt_pass = (base == corr) and (len(base) > 0)
    return dict(
        trunc_pass=trunc_pass,
        corrupt_pass=corrupt_pass,
        n_checked=len(base),
        n_trunc=len(trunc),
        n_corrupt=len(corr),
    )
