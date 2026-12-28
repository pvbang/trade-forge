"""Phase 4 shared helpers: cost model for new index symbols, NY-time/DST utilities, R-metrics."""
import os, sys, datetime as dt
from zoneinfo import ZoneInfo
import numpy as np

_P3 = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "phase3", "scripts")
_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, _P3)
sys.path.insert(0, os.path.dirname(_P3))
import p3lib as L
from p3lib import TICK_SCALE, load_m5, resample_m5, price_at_boundary, price_at_boundary_vec
from p3_events import mk_ev, sim, fmt_stats, folds, fold_stats, simulate_pair_safe
from simlib import simulate_events, metrics

DAY, HOUR, M5 = L.DAY, L.HOUR, L.M5
NY = ZoneInfo("America/New_York")
UTC = dt.timezone.utc

# Phase 4 cost additions for indices (calibrated from real tick spread after ingest; see p4_data_check.py)
COST = {k: dict(v) for k, v in L.COST.items()}
COST["USTEC"] = dict(slip_entry=0.5, slip_exit=0.5, comm_round_turn=0.0, swap_night=0.0,
                     extra_spread=0.0, triple_swap=0, limit_buf=0.5, stress_spread=2.6)
COST["US30"] = dict(slip_entry=0.8, slip_exit=0.8, comm_round_turn=0.0, swap_night=0.0,
                    extra_spread=0.0, triple_swap=0, limit_buf=0.5, stress_spread=4.2)

P4_SYMBOLS = ["XAUUSD", "XAGUSD", "EURUSD", "USDJPY", "GBPUSD", "BTCUSD", "US500", "USTEC", "US30", "DXY"]


def sim_p4(ev, symbol, cost=None):
    c = dict(COST[symbol])
    if cost:
        c.update(cost)
    return simulate_events(ev, symbol, cost=c)


def stress_cost(symbol, mult):
    """Return cost override scaling all spread-like friction by `mult` (1.5x / 2.0x total cost test)."""
    base = COST[symbol]
    extra = (mult - 1.0) * base.get("stress_spread", 0.0) * 2.0
    return {"extra_spread": extra,
            "slip_entry": base["slip_entry"] * mult,
            "slip_exit": base["slip_exit"] * mult}


# ---------------------------------------------------------------- NY time / DST
def ny_to_utc_ms(y, mo, d, hh, mm=0):
    """New York local wall-clock -> UTC epoch ms, DST-aware."""
    t = dt.datetime(y, mo, d, hh, mm, tzinfo=NY)
    return int(t.astimezone(UTC).timestamp() * 1000)


def utc_date(ts_ms):
    return dt.datetime.fromtimestamp(ts_ms / 1000, UTC).date()


def ny_date(ts_ms):
    return dt.datetime.fromtimestamp(ts_ms / 1000, UTC).astimezone(NY).date()


def sessions_for_dates(y0, y1):
    """List of dicts per calendar UTC date: date, ny_open_utc(ms), ny_close? and key session markers."""
    out = []
    d = dt.date(y0, 1, 1)
    while d.year <= y1:
        base = dt.datetime(d.year, d.month, d.day, tzinfo=UTC)
        def to_utc(hh, mm):
            # find UTC instant whose NY wall clock for date d is hh:mm
            # try EST/EDT via zoneinfo: localize on date d
            loc = dt.datetime(d.year, d.month, d.day, hh, mm, tzinfo=NY)
            return int(loc.astimezone(UTC).timestamp() * 1000)
        out.append({
            "date": d.isoformat(),
            "dow": d.weekday(),
            "ny_open": to_utc(9, 30),       # NYSE cash open 09:30 NY
            "ny_ib_end": to_utc(10, 30),     # initial balance end
            "comex_open": to_utc(8, 20),     # COMEX gold open 08:20 NY
            "overlap_start": to_utc(8, 0),   # London/NY overlap start
            "overlap_end": to_utc(11, 30),
            "ny_pm_open": to_utc(13, 0),
            "close": to_utc(16, 0),
        })
        d += dt.timedelta(days=1)
    return out


# ---------------------------------------------------------------- Phase 4 metrics
def _month_key(ts_ms):
    t = dt.datetime.fromtimestamp(ts_ms / 1000, UTC)
    return f"{t.year}-{t.month:02d}"


def metrics_p4(trades, years=(2021, 2022, 2023, 2024, 2025, 2026), span_days=None, ref_end_ms=None):
    """R-based practical metrics: Annual NetR, MaxDD_R, Calmar, tpd, positive months %, worst month, maxCL, per-year, last 6M/12M."""
    if not trades:
        return dict(n=0, net_r=0.0, annual_netr=0.0, maxdd_r=0.0, calmar=0.0, tpd=0.0,
                    pos_months_pct=0.0, worst_month_r=0.0, max_cl=0,
                    years={}, last12_netr=0.0, last6_netr=0.0, first_ts=None, last_ts=None)
    tr = sorted(trades, key=lambda t: t["exit_ts"])
    R = np.array([t["R"] for t in tr], dtype=float)
    cum = np.cumsum(R)
    peak = np.maximum.accumulate(np.concatenate(([0.0], cum)))[1:]
    maxdd_r = float(np.max(peak - cum)) if len(cum) else 0.0
    # max consecutive losses (chronological by exit)
    cl = cur = 0
    for r in R:
        if r <= 0:
            cur += 1; cl = max(cl, cur)
        else:
            cur = 0
    yrs = {}
    for y in years:
        rr = np.array([t["R"] for t in tr if utc_date(t["exit_ts"]).year == y], dtype=float)
        if len(rr):
            yrs[y] = dict(n=len(rr), net_r=float(rr.sum()), pf=float(rr[rr > 0].sum() / max(-rr[rr <= 0].sum(), 1e-9)),
                          wr=float(np.mean(rr > 0)))
    months = {}
    for t in tr:
        k = _month_key(t["exit_ts"])
        months[k] = months.get(k, 0.0) + t["R"]
    pos_m = sum(1 for v in months.values() if v > 0)
    pos_months_pct = pos_m / max(len(months), 1) * 100.0
    worst_month_r = min(months.values()) if months else 0.0
    first_ts = min(t["entry_ts"] for t in tr)
    last_ts = max(t["exit_ts"] for t in tr)
    # annualized net R using active-year count: span from first entry year to last exit year
    y0 = utc_date(first_ts).year; y1 = utc_date(last_ts).year
    n_years = max(y1 - y0 + 1, 1)
    annual_netr = float(R.sum()) / n_years
    calmar = annual_netr / maxdd_r if maxdd_r > 0 else 0.0
    if ref_end_ms is None:
        ref_end_ms = last_ts
    last12 = sum(t["R"] for t in tr if t["exit_ts"] > ref_end_ms - 365 * DAY)
    last6 = sum(t["R"] for t in tr if t["exit_ts"] > ref_end_ms - 182 * DAY)
    if span_days is None:
        span_days = max((last_ts - first_ts) / DAY, 1.0)
    return dict(n=len(tr), net_r=float(R.sum()), annual_netr=annual_netr, maxdd_r=maxdd_r, calmar=calmar,
                tpd=len(tr) / span_days, years=yrs, pos_months_pct=pos_months_pct,
                worst_month_r=float(worst_month_r), max_cl=int(cl), n_months=len(months),
                last12_netr=float(last12), last6_netr=float(last6),
                first_ts=int(first_ts), last_ts=int(last_ts), months=months)


def fmt_p4(name, trades, span_days=None, ref_end_ms=None):
    m = metrics_p4(trades, span_days=span_days, ref_end_ms=ref_end_ms)
    if m["n"] == 0:
        return f"{name:32s} n=0"
    ys = " ".join(f"{y}:{v['net_r']:+.1f}R/{v['pf']:.2f}/{v['n']}t" for y, v in m["years"].items())
    return (f"{name:32s} n={m['n']:4d} netR={m['net_r']:+7.1f} AnnR={m['annual_netr']:+6.1f} "
            f"MaxDD={m['maxdd_r']:5.1f}R Calmar={m['calmar']:4.2f} tpd={m['tpd']:.2f} "
            f"PosM={m['pos_months_pct']:.0f}% WorstM={m['worst_month_r']:+.1f}R CL={m['max_cl']:2d} "
            f"6M={m['last6_netr']:+.1f}R 12M={m['last12_netr']:+.1f}R | {ys}")


def stitched(trades, fold_list=None):
    """Return per-fold (label, trades) using the 8 half-year folds 2023H1..2026H2 (entry time in fold)."""
    if fold_list is None:
        fold_list = folds()
    return [(lab, [t for t in trades if lo <= t["entry_ts"] < hi]) for lo, hi, lab in fold_list]


def stitched_summary(name, trades):
    fs = stitched(trades)
    allt = [t for _, sub in fs for t in sub]
    m = metrics_p4(allt)
    R = np.array([t["R"] for t in allt]) if allt else np.zeros(0)
    pf = R[R > 0].sum() / max(-R[R <= 0].sum(), 1e-9) if len(R) else 0.0
    return (f"{name:32s} STITCH n={m['n']:4d} PF={pf:4.2f} netR={m['net_r']:+7.1f} "
            f"AnnR={m['annual_netr']:+5.1f} MaxDD={m['maxdd_r']:4.1f}R Calmar={m['calmar']:4.2f} "
            f"tpd={m['tpd']:.2f} | " + " ".join(f"{lab}:{sum(t['R'] for t in sub):+.1f}" for lab, sub in fs))


def drop_top5(trades, k=0.05):
    if not trades:
        return [], 0.0, 0.0
    s = sorted(trades, key=lambda t: t["R"], reverse=True)
    ncut = max(int(np.floor(len(s) * k)), 1)
    keep = s[ncut:]
    R = np.array([t["R"] for t in keep]) if keep else np.zeros(0)
    pf = R[R > 0].sum() / max(-R[R <= 0].sum(), 1e-9) if len(R) else 0.0
    return keep, float(R.sum()), float(pf)


def mc_random_side(ev, symbol, n_mc=1000, cost=None, seed=7):
    """Monte Carlo direction randomization using simulate_pair_safe (R0 observed, R1 flipped; random pick per trade)."""
    cc = dict(COST[symbol]); cc.update(cost or {})
    R0, R1 = simulate_pair_safe(ev, symbol, cost=cc)
    rng = np.random.default_rng(seed)
    obs = R0.sum()
    n = len(R0)
    # random side each event: with p=0.5 pick R0[k] or R1[k]
    pick = rng.random((n_mc, n)) < 0.5
    sims = np.where(pick, R1[None, :], R0[None, :]).sum(axis=1)
    p = float((sims >= obs).mean())
    return obs, float(sims.mean()), p, float(np.percentile(sims, 99))
