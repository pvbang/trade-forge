"""Validation toolkit: IS/Val/OOS splits, walk-forward, Monte Carlo direction placebo,
parameter plateau summary, outlier / recent / cost stress tests, daily PnL & correlation."""
import datetime as dt
import numpy as np

SPLIT_DATES = {
    "IS": ("2021-01-01", "2024-07-31"),
    "VAL": ("2024-08-01", "2025-10-07"),
    "OOS": ("2025-10-08", "2026-12-27"),
    "ALL": ("2021-01-01", "2026-12-27"),
}


def ms(s):
    return int(dt.datetime.fromisoformat(s).replace(tzinfo=dt.timezone.utc).timestamp() * 1000)


def split_bounds():
    return {k: (ms(v[0]), ms(v[1]) + 86400000 - 1) for k, v in SPLIT_DATES.items()}


def trades_in(trades, lo_ms, hi_ms):
    return [t for t in trades if lo_ms <= t["entry_ts"] <= hi_ms]


def segment_trades(trades):
    b = split_bounds()
    return {k: trades_in(trades, *b[k]) for k in ("IS", "VAL", "OOS")}


def days_between(lo_ms, hi_ms):
    return (hi_ms - lo_ms) / 86400000.0


def halfyear_key(ts_ms):
    d = dt.datetime.fromtimestamp(ts_ms / 1000, dt.timezone.utc)
    return f"{d.year}H{1 if d.month <= 6 else 2}"


def walk_forward(trades):
    """Per half-year: n, wr, pf, net_r."""
    from simlib import metrics
    groups = {}
    for t in trades:
        groups.setdefault(halfyear_key(t["entry_ts"]), []).append(t)
    out = {}
    for k in sorted(groups):
        m = metrics(groups[k])
        out[k] = m
    return out


def monte_carlo_direction(R0, R1, side, n_runs=1000, seed=42):
    """Placebo test: keep entry times and bracket distances, randomly reassign directions
    preserving the number of longs (hypergeometric). R0[i] = outcome at original side,
    R1[i] = outcome at opposite side. Returns (p_value, mc_sums, observed_sum)."""
    rng = np.random.default_rng(seed)
    n = len(R0)
    n_long = int((side > 0).sum())
    obs = float(R0.sum())
    # outcome table per event: if assigned +1 -> (side>0 ? R0 : R1); if -1 -> (side>0 ? R1 : R0)
    buy_out = np.where(side > 0, R0, R1)
    sell_out = np.where(side > 0, R1, R0)
    mc_sums = np.empty(n_runs)
    base = sell_out.sum()
    diff = buy_out - sell_out
    for r in range(n_runs):
        idx = rng.choice(n, size=n_long, replace=False)
        mc_sums[r] = base + diff[idx].sum()
    p = (np.sum(mc_sums >= obs) + 1) / (n_runs + 1.0)
    return float(p), mc_sums, obs


def outlier_test(trades, top_frac=0.05):
    """Remove top 5% winning trades (by R) and recompute metrics."""
    from simlib import metrics
    if not trades:
        return metrics([])
    Rs = np.array([t["R"] for t in trades])
    wins = np.sort(Rs[Rs > 0])
    k = max(1, int(np.ceil(len(Rs) * top_frac)))
    thresh = wins[-k] if len(wins) >= k else np.inf
    kept = [t for t in trades if t["R"] < thresh - 1e-12]
    return metrics(kept)


def daily_pnl(trades):
    """dict day_str -> sum R"""
    out = {}
    for t in trades:
        d = dt.datetime.fromtimestamp(t["entry_ts"] / 1000, dt.timezone.utc).strftime("%Y-%m-%d")
        out[d] = out.get(d, 0.0) + t["R"]
    return out


def correlation_matrix(daily_dicts, names):
    all_days = sorted(set().union(*[set(d.keys()) for d in daily_dicts]))
    M = np.zeros((len(names), len(all_days)))
    for i, dd in enumerate(daily_dicts):
        for j, day in enumerate(all_days):
            M[i, j] = dd.get(day, 0.0)
    return np.corrcoef(M), all_days
