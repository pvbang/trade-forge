"""Validation tournament for finalist strategies: IS/Val/OOS, walk-forward, Monte Carlo,
outlier removal, recent-period, cost stress, charts. Metrics are computed exactly on ticks.

Usage:
  python tournament.py --cand C1 --name VWAPFade --params '{"zth":2.0}' [--plateau]
Writes results/<name>.json, results/<name>.md and charts/<name>_*.png
"""
import argparse
import json
import os
import sys
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import hypotheses as H
from scanlib import Bars
from events import signals_to_events
from simlib import simulate_events, metrics, simulate_pair, DEFAULT_COST
import valid
import charts

RESULTS = os.path.join(os.path.dirname(H.__file__), "..", "results")
os.makedirs(RESULTS, exist_ok=True)

CANDIDATES = {
    "C1": H.c1_vwap_fade,
    "C2": H.c2_asia_sweep_fade,
    "C3": H.c3_pdh_pdl_sweep_fade,
    "C4": H.c4_wick_fade,
    "C5": H.c5_or_failure,
    "C6": H.c6_trend_pullback,
    "C8": H.c8_round_fade,
}


def build(bars, cand, params):
    fn = CANDIDATES[cand]
    return fn(bars, **params)


def seg_stats(trades):
    b = valid.split_bounds()
    out = {}
    for k in ("IS", "VAL", "OOS", "ALL"):
        lo, hi = b[k]
        sub = valid.trades_in(trades, lo, hi)
        m = metrics(sub)
        m["trades_per_day"] = len(sub) / max(valid.days_between(lo, hi), 1)
        out[k] = m
    return out


def fmt_metrics(name, m):
    if m.get("n", 0) == 0:
        return f"{name:5s} n=0"
    return (f"{name:5s} n={m['n']:4d} WR={100*m['wr']:5.1f}% PF={m['pf']:4.2f} expR={m['exp_r']:+.3f} "
            f"netR={m['net_r']:+7.1f} maxDD%={m['max_dd_pct']:5.1f} maxCL={m['max_cl']} "
            f"tr/day={m.get('trades_per_day',0):.2f} avgW={m['avg_win_r']:+.2f} avgL={m['avg_loss_r']:+.2f} dur={m['avg_trade_dur_min']:.0f}m")


def stress_trade(trades_by_mult):
    lines = []
    for lab, mult in trades_by_mult:
        m = metrics(mult)
        lines.append(fmt_metrics(lab, m))
    return "\n".join(lines)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cand", required=True)
    ap.add_argument("--params", default="{}")
    ap.add_argument("--name", required=True)
    ap.add_argument("--no-mc", action="store_true")
    a = ap.parse_args()
    params = json.loads(a.params)
    bars = Bars("XAUUSD")
    d = build(bars, a.cand, params)
    ev = signals_to_events(bars, d)
    trades = simulate_events(ev, "XAUUSD")
    segs = seg_stats(trades)
    out = {"name": a.name, "cand": a.cand, "params": params, "segments": segs}
    lines = [f"# {a.name} ({a.cand} {params})", ""]
    for k in ("IS", "VAL", "OOS", "ALL"):
        lines.append(fmt_metrics(k, segs[k]))
    lines.append("")
    # walk-forward half-year
    wf = valid.walk_forward(trades)
    lines.append("## Walk-forward (half-year)")
    for k, m in wf.items():
        lines.append(fmt_metrics(k, m))
    # outlier
    mo = valid.outlier_test(trades, 0.05)
    lines.append("")
    lines.append("## Outlier: drop top 5% wins -> " + fmt_metrics("CLEAN", mo))
    # recent 12m / 6m relative to data end (2026-12-27)
    end = valid.ms("2026-12-27") + 86400000
    r12 = valid.trades_in(trades, end - 365 * 86400000, end)
    r6 = valid.trades_in(trades, end - 182 * 86400000, end)
    lines.append("## Recent 12m: " + fmt_metrics("12M", metrics(r12)))
    lines.append("## Recent 6m:  " + fmt_metrics("6M", metrics(r6)))
    # cost stress: 1.5x and 2x (slip, comm, swap scaled; extra spread added)
    stress_res = []
    for mult in (1.5, 2.0):
        c = dict(DEFAULT_COST)
        base_spread = float(np.median(bars.sp)) if len(bars.sp) else 0.3
        c["slip_entry"] = DEFAULT_COST["slip_entry"] * mult
        c["slip_exit"] = DEFAULT_COST["slip_exit"] * mult
        c["comm_round_turn"] = DEFAULT_COST["comm_round_turn"] * mult
        c["swap_night"] = DEFAULT_COST["swap_night"] * mult
        c["extra_spread"] = (mult - 1.0) * base_spread * 0.5
        t_m = simulate_events(ev, "XAUUSD", c)
        stress_res.append((f"{mult:.1f}x", t_m))
        out[f"stress_{mult}"] = metrics(t_m)
    lines.append("## Cost stress")
    lines.append(stress_trade(stress_res))
    # Monte Carlo
    if not a.no_mc:
        R0, R1 = simulate_pair(ev, "XAUUSD")
        p, mc_sums, obs = valid.monte_carlo_direction(R0, R1, ev["side"], n_runs=1000)
        out["mc_p_value"] = p
        out["mc_obs_R"] = obs
        out["mc_mean_R"] = float(np.mean(mc_sums))
        lines.append(f"## Monte Carlo direction placebo: p={p:.4f} obs={obs:+.1f}R mc_mean={np.mean(mc_sums):+.1f}R")
        if len(trades):
            charts.plot_mc_hist(mc_sums, obs, a.name, p)
    # charts
    if len(trades):
        charts.plot_equity(trades, a.name)
        charts.plot_monthly_heatmap(trades, a.name)
        charts.plot_mae_mfe(trades, a.name)
        charts.plot_hour_day(trades, a.name)
    with open(os.path.join(RESULTS, a.name + ".json"), "w") as f:
        json.dump(out, f, indent=1, default=float)
    md = "\n".join(lines)
    with open(os.path.join(RESULTS, a.name + ".md"), "w", encoding="utf-8") as f:
        f.write(md)
    print(md)


if __name__ == "__main__":
    main()
