"""Phase 8 shared quantitative library: Curve Quality Metrics, 15-Symbol Cost/Spec Registry,
Synchronous Multi-Asset Portfolio Simulator, and High-Res Equity/Stagnation/Heatmap Plotting.

Reuses p6lib, p7lib, p5lib without duplicating core tick/bar loaders or lookahead harnesses.
"""
import os
import sys
import heapq
import datetime as dt
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import matplotlib.dates as mdates

_THIS = os.path.dirname(os.path.abspath(__file__))
_LAB = os.path.dirname(os.path.dirname(_THIS))
for p in (
    os.path.join(_LAB, "scripts"),
    os.path.join(_LAB, "phase3", "scripts"),
    os.path.join(_LAB, "phase4", "scripts"),
    os.path.join(_LAB, "phase5", "scripts"),
    os.path.join(_LAB, "phase6", "scripts"),
    os.path.join(_LAB, "phase7", "scripts"),
):
    if p not in sys.path:
        sys.path.insert(0, p)

from p6lib import (
    COST as _P6_COST, TICK_SIZE as _P6_TICK, MIN_LOT_USD_PER_PT as _P6_LOT_USD,
    YEAR_BOUNDS, YEARS, DAY, HOUR, M5,
    load_tf_bars, load_year_ticks_contig, d1_atr_causal, stress_c as _p6_stress_c,
    p6_metrics, fmt_p6, _dst_table, drop_top5, robust_stats, fmt_robust,
    segment_stats, bootstrap_ci, simulate_portfolio, fmt_portfolio,
    run_lookahead_audit,
)

P8_ROOT = os.path.dirname(_THIS)
P8_RES = os.path.join(P8_ROOT, "results")
P8_CHARTS = os.path.join(P8_ROOT, "charts")
for d in (P8_RES, P8_CHARTS):
    os.makedirs(d, exist_ok=True)

IS_LO = YEAR_BOUNDS[2021][0]
IS_HI = YEAR_BOUNDS[2024][1]
OOS_LO = YEAR_BOUNDS[2025][0]
OOS_HI = YEAR_BOUNDS[2026][1]
FULL_LO = YEAR_BOUNDS[2021][0]
FULL_HI = YEAR_BOUNDS[2026][1]

# 2026 spotlight pain windows from user's MT5 inspection
W26_JO_LO = int(dt.datetime(2026, 7, 1, tzinfo=dt.timezone.utc).timestamp() * 1000)
W26_JO_HI = int(dt.datetime(2026, 10, 16, tzinfo=dt.timezone.utc).timestamp() * 1000)
W26_ND_LO = int(dt.datetime(2026, 11, 23, tzinfo=dt.timezone.utc).timestamp() * 1000)
W26_ND_HI = int(dt.datetime(2027, 1, 1, tzinfo=dt.timezone.utc).timestamp() * 1000)

P8_SYMBOLS = [
    # Metals (2)
    "XAUUSD", "XAGUSD",
    # FX Majors & JPY Crosses (7)
    "GBPJPY", "EURJPY", "USDJPY", "GBPUSD", "EURUSD", "AUDUSD", "USDCAD",
    # Global Equity Indices (4)
    "USTEC", "US30", "US500", "DE30",
    # Crypto 24/7 (2)
    "BTCUSD", "ETHUSD",
]

ASSET_CLASS = {
    "XAUUSD": "Metals", "XAGUSD": "Metals",
    "GBPJPY": "FX", "EURJPY": "FX", "USDJPY": "FX",
    "GBPUSD": "FX", "EURUSD": "FX", "AUDUSD": "FX", "USDCAD": "FX",
    "USTEC": "Indices", "US30": "Indices", "US500": "Indices", "DE30": "Indices",
    "BTCUSD": "Crypto", "ETHUSD": "Crypto",
}

P8_TICK_SIZE = dict(_P6_TICK)
P8_TICK_SIZE.update({
    "GBPJPY": 0.001, "EURJPY": 0.001,
    "AUDUSD": 0.00001, "USDCAD": 0.00001,
    "DE30": 0.01, "ETHUSD": 0.01,
})

# Approx USD per 1.0 price unit move at 0.01 min lot (for $1k/$10k small-account SL90 audit)
P8_MIN_LOT_USD_PER_PT = dict(_P6_LOT_USD)
P8_MIN_LOT_USD_PER_PT.update({
    "EURUSD": 1000.0,   # 0.01 lot = 1000 EUR -> $1000 per 1.0 move ($0.10/pip)
    "GBPUSD": 1000.0,
    "AUDUSD": 1000.0,
    "USDCAD": 730.0,    # ~$0.073/pip at USDCAD ~1.37
    "USDJPY": 6.67,     # ~$0.067/pip at USDJPY ~150
    "GBPJPY": 6.67,
    "EURJPY": 6.67,
    "DE30": 0.011,      # 0.01 lot * 1 EUR/pt * 1.1 USD/EUR
    "ETHUSD": 0.01,     # 0.01 lot * 1 ETH = $0.01 per $1 move
})

# Initial cost models for new symbols (calibrated & overwritten from real ticks by p8_data_audit.py!)
P8_COST = {k: dict(v) for k, v in _P6_COST.items()}
P8_COST.update({
    "GBPJPY": dict(slip_entry=0.004, slip_exit=0.004, comm_round_turn=0.010, swap_night=0.012,
                   extra_spread=0.0, triple_swap=1, limit_buf=0.002, stress_spread=0.015),
    "EURJPY": dict(slip_entry=0.003, slip_exit=0.003, comm_round_turn=0.010, swap_night=0.010,
                   extra_spread=0.0, triple_swap=1, limit_buf=0.002, stress_spread=0.012),
    "AUDUSD": dict(slip_entry=0.000020, slip_exit=0.000020, comm_round_turn=0.00007, swap_night=0.00006,
                   extra_spread=0.0, triple_swap=1, limit_buf=0.00001, stress_spread=0.00007),
    "USDCAD": dict(slip_entry=0.000025, slip_exit=0.000025, comm_round_turn=0.00009, swap_night=0.00007,
                   extra_spread=0.0, triple_swap=1, limit_buf=0.000012, stress_spread=0.00008),
    "DE30":   dict(slip_entry=0.5, slip_exit=0.5, comm_round_turn=0.0, swap_night=1.2,
                   extra_spread=0.0, triple_swap=1, limit_buf=0.3, stress_spread=1.8),
    "ETHUSD": dict(slip_entry=0.30, slip_exit=0.30, comm_round_turn=0.50, swap_night=1.50,
                   extra_spread=0.0, triple_swap=1, limit_buf=0.20, stress_spread=1.20),
})

# Load calibrated costs if p8_data_audit.py has already written them
_CAL_JSON = os.path.join(P8_RES, "p8_cost_calibration.json")
if os.path.exists(_CAL_JSON):
    import json as _json
    try:
        with open(_CAL_JSON, "r", encoding="utf-8") as _f:
            _cal = _json.load(_f)
        for _sym, _cdict in _cal.items():
            if _sym in P8_COST:
                P8_COST[_sym].update(_cdict)
            else:
                P8_COST[_sym] = dict(_cdict)
    except Exception:
        pass


def p8_stress_cost(symbol, mult=1.0):
    """Return cost dict for symbol at cost multiplier (1.0x, 1.5x, 2.0x)."""
    base = dict(P8_COST[symbol])
    if mult == 1.0:
        return base
    # Extra spread adds (mult-1)*median_spread on top of real embedded bid/ask spread,
    # and scales slip & comm by mult.
    base["extra_spread"] = (mult - 1.0) * base.get("stress_spread", 0.0)
    base["slip_entry"] = base["slip_entry"] * mult
    base["slip_exit"] = base["slip_exit"] * mult
    base["comm_round_turn"] = base["comm_round_turn"] * mult
    return base


# ==============================================================================
# PHASE 8 IRON-CLAD CURVE QUALITY METRICS
# ==============================================================================
def _all_72_months():
    return [f"{y}-{m:02d}" for y in range(2021, 2027) for m in range(1, 13)]


ALL_72_MONTHS = _all_72_months()


def curve_metrics(trades, symbol="XAUUSD", start_ms=FULL_LO, end_ms=FULL_HI):
    """Compute complete performance + Phase 8 Curve Quality Metrics across 2021-01..2026-12."""
    n_days = max(int((end_ms - start_ms) // DAY), 1)
    if not trades:
        return dict(
            n=0, wr=0.0, rr=0.0, pf=0.0, exp_r=0.0, net_r=0.0, ann_r=0.0,
            maxdd_r=0.0, calmar=0.0, max_cl=0, tpd=0.0, pos_years=0,
            max_stag_d=n_days, stag_start="", stag_end="",
            max_clm=72, zero_win_m=72, empty_m=72, pos_m_pct=0.0,
            roll60_wr=0.0, worst_m_r=0.0,
            r_26jo=0.0, n_26jo=0, r_26nd=0.0, n_26nd=0,
            is_net=0.0, is_pf=0.0, is_n=0, oos_net=0.0, oos_pf=0.0, oos_n=0,
            sl_p90=0.0, min_acct_1pct=0.0, years={}, monthly_r={m: 0.0 for m in ALL_72_MONTHS},
            monthly_n={m: 0 for m in ALL_72_MONTHS}, monthly_w={m: 0 for m in ALL_72_MONTHS},
        )

    tr = sorted(trades, key=lambda x: x["exit_ts"])
    R = np.array([t["R"] for t in tr], dtype=np.float64)
    wins = R[R > 0.0]
    losses = R[R <= 0.0]
    wr = 100.0 * len(wins) / len(R)
    avg_w = float(wins.mean()) if len(wins) else 0.0
    avg_l = float(-losses.mean()) if len(losses) else 0.0
    rr = (avg_w / avg_l) if avg_l > 1e-12 else 0.0
    gp = float(wins.sum())
    gl = float(-losses.sum())
    pf = gp / gl if gl > 1e-12 else (99.0 if gp > 0 else 0.0)
    net_r = float(R.sum())
    ann_r = net_r / 6.0

    # Trade-by-trade MaxDD and MaxCL
    cum_t = np.cumsum(R)
    pk_t = np.maximum.accumulate(np.concatenate(([0.0], cum_t)))[1:]
    maxdd_r = float(np.max(pk_t - cum_t)) if len(cum_t) else 0.0
    calmar = (ann_r / maxdd_r) if maxdd_r > 1e-12 else 0.0

    max_cl = cur_cl = 0
    for r in R:
        if r <= 0.0:
            cur_cl += 1
            if cur_cl > max_cl:
                max_cl = cur_cl
        else:
            cur_cl = 0

    # Daily equity curve across exact 2021-01-01..2026-12-31 for Stagnation & Rolling 60d WR
    daily_r = np.zeros(n_days, dtype=np.float64)
    for t in tr:
        di = int((t["exit_ts"] - start_ms) // DAY)
        if 0 <= di < n_days:
            daily_r[di] += t["R"]
    eq_d = np.cumsum(daily_r)

    # Max Stagnation (calendar days underwater from peak to strictly higher peak, incl. trailing)
    peak_val = 0.0
    peak_day = 0
    max_stag_d = 0
    best_s0 = 0
    best_s1 = 0
    for di in range(n_days):
        if eq_d[di] > peak_val + 1e-9:
            dur = di - peak_day
            if dur > max_stag_d:
                max_stag_d = dur
                best_s0 = peak_day
                best_s1 = di
            peak_val = eq_d[di]
            peak_day = di
    # Trailing underwater duration to end of period
    tail_dur = (n_days - 1) - peak_day
    if tail_dur > max_stag_d:
        max_stag_d = tail_dur
        best_s0 = peak_day
        best_s1 = n_days - 1
    d0 = dt.datetime.fromtimestamp((start_ms + best_s0 * DAY) / 1000, dt.timezone.utc).strftime("%Y-%m-%d")
    d1 = dt.datetime.fromtimestamp((start_ms + best_s1 * DAY) / 1000, dt.timezone.utc).strftime("%Y-%m-%d")

    # Rolling 60-calendar-day win rate (daily step)
    if n_days >= 60:
        cs_d = np.concatenate(([0.0], eq_d))
        r60 = cs_d[60:] - cs_d[:-60]
        roll60_wr = float(np.mean(r60 > 0.0) * 100.0)
    else:
        roll60_wr = 0.0

    # Monthly stats across ALL 72 calendar months (by exit_ts)
    m_r = {m: 0.0 for m in ALL_72_MONTHS}
    m_n = {m: 0 for m in ALL_72_MONTHS}
    m_w = {m: 0 for m in ALL_72_MONTHS}
    for t in tr:
        d = dt.datetime.fromtimestamp(t["exit_ts"] / 1000, dt.timezone.utc)
        k = f"{d.year}-{d.month:02d}"
        if k in m_r:
            m_r[k] += t["R"]
            m_n[k] += 1
            if t["R"] > 0.0:
                m_w[k] += 1

    pos_m = sum(1 for m in ALL_72_MONTHS if m_r[m] > 0.0)
    pos_m_pct = 100.0 * pos_m / len(ALL_72_MONTHS)
    zero_win_m = sum(1 for m in ALL_72_MONTHS if m_w[m] == 0)
    empty_m = sum(1 for m in ALL_72_MONTHS if m_n[m] == 0)
    worst_m_r = min(m_r.values())

    max_clm = cur_clm = 0
    for m in ALL_72_MONTHS:
        if m_r[m] < 0.0:
            cur_clm += 1
            if cur_clm > max_clm:
                max_clm = cur_clm
        else:
            cur_clm = 0

    # Yearly breakdown
    years_d = {}
    for y in YEARS:
        ylo, yhi = YEAR_BOUNDS[y]
        yr_r = np.array([t["R"] for t in tr if ylo <= t["exit_ts"] < yhi], dtype=np.float64)
        if len(yr_r):
            gp_y = float(yr_r[yr_r > 0].sum())
            gl_y = float(-yr_r[yr_r <= 0].sum())
            years_d[y] = dict(n=len(yr_r), net=float(yr_r.sum()), pf=gp_y / gl_y if gl_y > 1e-12 else 99.0)
        else:
            years_d[y] = dict(n=0, net=0.0, pf=0.0)
    pos_years = sum(1 for y in YEARS if years_d[y]["net"] > 0.0)

    # IS / OOS split
    is_r = np.array([t["R"] for t in tr if IS_LO <= t["exit_ts"] < IS_HI], dtype=np.float64)
    oos_r = np.array([t["R"] for t in tr if OOS_LO <= t["exit_ts"] < OOS_HI], dtype=np.float64)
    is_pf = float(is_r[is_r > 0].sum() / max(-is_r[is_r <= 0].sum(), 1e-12)) if len(is_r) else 0.0
    oos_pf = float(oos_r[oos_r > 0].sum() / max(-oos_r[oos_r <= 0].sum(), 1e-12)) if len(oos_r) else 0.0

    # 2026 spotlight pain windows
    t_jo = [t["R"] for t in tr if W26_JO_LO <= t["exit_ts"] < W26_JO_HI]
    t_nd = [t["R"] for t in tr if W26_ND_LO <= t["exit_ts"] < W26_ND_HI]

    # Small-account SL90 audit (2026 trades, fallback all)
    y26_lo = YEAR_BOUNDS[2026][0]
    sl26 = [float(t["risk"]) for t in tr if t["entry_ts"] >= y26_lo and t.get("risk", 0.0) > 0]
    if not sl26:
        sl26 = [float(t["risk"]) for t in tr if t.get("risk", 0.0) > 0]
    sl_p90 = float(np.percentile(sl26, 90)) if sl26 else 0.0
    min_acct_1pct = sl_p90 * P8_MIN_LOT_USD_PER_PT.get(symbol, 1.0) * 100.0

    return dict(
        n=len(tr), wr=wr, rr=rr, pf=pf, exp_r=float(R.mean()),
        net_r=net_r, ann_r=ann_r, maxdd_r=maxdd_r, calmar=calmar,
        max_cl=max_cl, tpd=len(tr) / float(n_days), pos_years=pos_years,
        max_stag_d=int(max_stag_d), stag_start=d0, stag_end=d1,
        max_clm=int(max_clm), zero_win_m=int(zero_win_m), empty_m=int(empty_m),
        pos_m_pct=pos_m_pct, roll60_wr=roll60_wr, worst_m_r=float(worst_m_r),
        r_26jo=float(sum(t_jo)), n_26jo=len(t_jo),
        r_26nd=float(sum(t_nd)), n_26nd=len(t_nd),
        is_net=float(is_r.sum()), is_pf=is_pf, is_n=len(is_r),
        oos_net=float(oos_r.sum()), oos_pf=oos_pf, oos_n=len(oos_r),
        sl_p90=sl_p90, min_acct_1pct=min_acct_1pct,
        years=years_d, monthly_r=m_r, monthly_n=m_n, monthly_w=m_w,
        daily_r=daily_r, eq_d=eq_d,
    )


def fmt_curve_row(name, trades, symbol="XAUUSD"):
    m = curve_metrics(trades, symbol=symbol)
    if m["n"] == 0:
        return f"{name:30s} n=0"
    yrs = " ".join(f"{str(y)[2:]}:{m['years'][y]['net']:+.0f}" for y in YEARS)
    return (
        f"{name:30s} n={m['n']:4d} WR={m['wr']:4.1f}% PF={m['pf']:4.2f} Net={m['net_r']:+6.1f} "
        f"DD={m['maxdd_r']:4.1f} Cal={m['calmar']:4.2f} CL={m['max_cl']:2d} | "
        f"Stag={m['max_stag_d']:3d}d CLM={m['max_clm']:2d} 0WinM={m['zero_win_m']:2d}(E{m['empty_m']:2d}) "
        f"PosM={m['pos_m_pct']:4.1f}% R60={m['roll60_wr']:4.1f}% | "
        f"26JO={m['r_26jo']:+5.1f} 26ND={m['r_26nd']:+5.1f} | {m['pos_years']}/6 {yrs}"
    )


def top_stagnations(trades, k=5, start_ms=FULL_LO, end_ms=FULL_HI):
    """Return top-k distinct underwater stagnation periods (days, start_date, end_date, max_dd_in_period)."""
    m = curve_metrics(trades, start_ms=start_ms, end_ms=end_ms)
    if m["n"] == 0:
        return []
    eq = m["eq_d"]
    n_days = len(eq)
    periods = []
    peak_val = 0.0
    peak_day = 0
    min_val = 0.0
    for di in range(n_days):
        if eq[di] > peak_val + 1e-9:
            dur = di - peak_day
            if dur >= 15:
                d0 = dt.datetime.fromtimestamp((start_ms + peak_day * DAY) / 1000, dt.timezone.utc).strftime("%Y-%m-%d")
                d1 = dt.datetime.fromtimestamp((start_ms + di * DAY) / 1000, dt.timezone.utc).strftime("%Y-%m-%d")
                periods.append((dur, d0, d1, peak_val - min_val, peak_day, di))
            peak_val = eq[di]
            peak_day = di
            min_val = eq[di]
        else:
            if eq[di] < min_val:
                min_val = eq[di]
    tail = (n_days - 1) - peak_day
    if tail >= 15:
        d0 = dt.datetime.fromtimestamp((start_ms + peak_day * DAY) / 1000, dt.timezone.utc).strftime("%Y-%m-%d")
        d1 = dt.datetime.fromtimestamp((start_ms + (n_days - 1) * DAY) / 1000, dt.timezone.utc).strftime("%Y-%m-%d")
        periods.append((tail, d0, d1, peak_val - min_val, peak_day, n_days - 1))
    periods.sort(key=lambda x: x[0], reverse=True)
    return periods[:k]


# ==============================================================================
# SYNCHRONOUS MULTI-ASSET PORTFOLIO SIMULATOR
# ==============================================================================
def simulate_multi_portfolio(strats_dict, cap=4.0, weights=None, start_ms=FULL_LO, end_ms=FULL_HI):
    """Synchronous path-dependent portfolio across multiple (Symbol, Strategy) streams.
    Respects exact concurrent open-risk cap (in R). Returns executed trades list & stats.
    """
    weights = weights or {}
    items = []
    order_idx = {n: i for i, n in enumerate(strats_dict)}
    for n, tr in strats_dict.items():
        for k, t in enumerate(tr):
            if start_ms <= t["entry_ts"] < end_ms:
                items.append((t["entry_ts"], order_idx[n], k, n, t))
    items.sort(key=lambda x: (x[0], x[1], x[2]))

    open_heap = []  # (exit_ts, risk_w, uid)
    active_risk = 0.0
    executed = []
    skipped = 0
    max_open = 0
    max_risk = 0.0
    uid = 0

    for ets, oi, k, n, t in items:
        while open_heap and open_heap[0][0] <= ets:
            _, sz, _ = heapq.heappop(open_heap)
            active_risk -= sz
        if active_risk < 1e-9:
            active_risk = 0.0

        w = float(weights.get(n, 1.0))
        if cap > 0.0 and active_risk + w > cap + 1e-9:
            skipped += 1
            continue
        uid += 1
        heapq.heappush(open_heap, (t["exit_ts"], w, uid))
        active_risk += w
        if len(open_heap) > max_open:
            max_open = len(open_heap)
        if active_risk > max_risk:
            max_risk = active_risk

        nt = dict(t)
        nt["R"] = float(t["R"]) * w
        nt["port_w"] = w
        nt["port_comp"] = n
        executed.append(nt)

    return dict(
        trades=executed,
        skipped=skipped,
        max_open=max_open,
        max_risk=max_risk,
        metrics=curve_metrics(executed, start_ms=start_ms, end_ms=end_ms),
    )


# ==============================================================================
# PLOTTING HELPERS
# ==============================================================================
def plot_monthly_heatmap(ax, m_r, m_n=None, title="Monthly R Heatmap (2021-2026)"):
    mat = np.zeros((6, 12), dtype=np.float64)
    for yi, y in enumerate(YEARS):
        for mi in range(1, 13):
            mat[yi, mi - 1] = m_r.get(f"{y}-{mi:02d}", 0.0)
    vmax = max(abs(mat.min()), abs(mat.max()), 5.0)
    im = ax.imshow(mat, cmap="RdYlGn", vmin=-vmax, vmax=vmax, aspect="auto")
    ax.set_yticks(range(6))
    ax.set_yticklabels([str(y) for y in YEARS], fontsize=8)
    ax.set_xticks(range(12))
    ax.set_xticklabels(["Jan", "Feb", "Mar", "Apr", "May", "Jun",
                        "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"], fontsize=8)
    for yi, y in enumerate(YEARS):
        for mi in range(1, 13):
            k = f"{y}-{mi:02d}"
            v = mat[yi, mi - 1]
            lbl = f"{v:+.1f}"
            if m_n is not None:
                lbl += f"\n({m_n.get(k, 0)})"
            ax.text(mi - 1, yi, lbl, ha="center", va="center", fontsize=6.5, color="black")
    ax.set_title(title, fontsize=9.5, fontweight="bold")
    return im
