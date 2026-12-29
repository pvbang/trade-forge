"""Full 6-test validation suite for NY-ORE finalist (v1.18). Saves results/<name>.json/.md and charts."""
import os, sys, json, time
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from scanlib import Bars, DAY
import candidates as C
from simlib import simulate_events, metrics, DEFAULT_COST
import valid, charts

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "results")
os.makedirs(OUT, exist_ok=True)
NAME = "NY_OR_Expansion"


def fmt(k, m):
    if m.get("n", 0) == 0:
        return f"{k:6s} n=0"
    return (f"{k:6s} n={m['n']:4d} WR={100*m['wr']:5.1f}% PF={m['pf']:4.2f} expR={m['exp_r']:+.3f} netR={m['net_r']:+7.1f} "
            f"maxDD%={m['max_dd_pct']:5.1f} maxCL={m['max_cl']:2d} tpd={m.get('tpd',0):.2f} "
            f"avgW={m['avg_win_r']:+.2f} avgL={m['avg_loss_r']:+.2f} dur={m['avg_trade_dur_min']:.0f}m")


def main():
    t0 = time.time()
    b = Bars("XAUUSD")
    p = dict(C.DEFAULTS_NYORE)
    te, ev = C.ny_ore_events(b, p)
    trades = simulate_events(te, "XAUUSD")
    lines = [f"# {NAME} validation", f"params: {p}", ""]
    segs = {}
    for k, m in C.seg_report(trades):
        segs[k] = m
        lines.append(fmt(k, m))
    # walk-forward half-year
    lines.append("\n## Walk-forward (half-year)")
    wf = valid.walk_forward(trades)
    for k, m in wf.items():
        lines.append(fmt(k, m))
    # outlier
    mo = valid.outlier_test(trades, 0.05)
    lines.append("\n## Outlier drop top 5% wins: " + fmt("CLEAN", mo))
    # recent 12m / 6m
    end = valid.ms("2026-12-27") + DAY
    lines.append("## Recent 12m: " + fmt("12M", metrics(valid.trades_in(trades, end - 365 * DAY, end))))
    lines.append("## Recent 6m:  " + fmt("6M", metrics(valid.trades_in(trades, end - 182 * DAY, end))))
    # cost stress
    lines.append("\n## Cost stress")
    stress = {}
    for mult in (1.5, 2.0):
        c = dict(DEFAULT_COST)
        c["slip_entry"] = DEFAULT_COST["slip_entry"] * mult
        c["slip_exit"] = DEFAULT_COST["slip_exit"] * mult
        c["comm_round_turn"] = DEFAULT_COST["comm_round_turn"] * mult
        c["swap_night"] = DEFAULT_COST["swap_night"] * mult
        c["extra_spread"] = (mult - 1.0) * 0.13 * 0.5
        tm = simulate_events(te, "XAUUSD", c)
        stress[f"{mult:.1f}x"] = metrics(tm)
        lines.append(fmt(f"{mult:.1f}x", stress[f"{mult:.1f}x"]))
    # ---------------- Monte Carlo: random direction per active day (both OR orders simulated)
    p_both = dict(p)
    p_both.update(trend_mode="none", sessions=("ny_dst",))
    te_b, ev_b = C.ny_ore_events(b, p_both)
    tr_b = simulate_events(te_b, "XAUUSD")
    # map day -> R for long/short side from both-sides sim
    day_long, day_short = {}, {}
    for t in tr_b:
        idx = t["idx"]
        day = int(te_b["entry_ts"][idx] // DAY)
        side = int(te_b["side"][idx])
        dmap = day_long if side > 0 else day_short
        dmap[day] = dmap.get(day, 0.0) + t["R"]
    # active orders from strategy event set: group by day -> list of sides actually ordered
    active = {}
    for k in range(len(te["entry_ts"])):
        day = int(te["entry_ts"][k] // DAY)
        active.setdefault(day, []).append(int(te["side"][k]))
    days = sorted(active.keys())
    obs_sum = 0.0
    for d in days:
        for s_ in active[d]:
            obs_sum += day_long.get(d, 0.0) if s_ > 0 else day_short.get(d, 0.0)
    rng = np.random.default_rng(20261228)
    n_runs = 1000
    mc_sums = np.empty(n_runs)
    for r in range(n_runs):
        tot = 0.0
        for d in days:
            k = len(active[d])
            if k >= 2:
                tot += day_long.get(d, 0.0) + day_short.get(d, 0.0)
            else:
                if rng.random() < 0.5:
                    tot += day_long.get(d, 0.0)
                else:
                    tot += day_short.get(d, 0.0)
        mc_sums[r] = tot
    pval = float((np.sum(mc_sums >= obs_sum) + 1) / (n_runs + 1.0))
    lines.append(f"\n## Monte Carlo random direction per active day (n=1000): observed={obs_sum:+.1f}R MC mean={mc_sums.mean():+.1f}R p={pval:.4f}")
    charts.plot_mc_hist(mc_sums, obs_sum, NAME, pval)
    # ---------------- Ablation / placebo
    lines.append("\n## Ablation & placebo tests")
    abl = {}
    variants = {
        "no_trend_filter": dict(trend_mode="none"),
        "no_trail_fixed_tp": dict(trail_on=0.0, mgmt_tick=0.0, clear_tp_on_trail=0.0),
        "no_trail_no_be": dict(trail_on=0.0, be_on=0.0, mgmt_tick=0.0, clear_tp_on_trail=0.0),
        "session_shift_11h": dict(sessions=(("fixed", 11),)),
        "session_shift_16h": dict(sessions=(("fixed", 16),)),
        "trend_h1": dict(trend_src="h1"),
        "offset_0": dict(offset_atr=0.0),
        "offset_0.3": dict(offset_atr=0.3),
        "short_only": dict(direction="short"),
        "long_only": dict(direction="long"),
    }
    for nm, ov in variants.items():
        pp = dict(p); pp.update(ov)
        if "sessions" not in ov:
            pp["sessions"] = p["sessions"]
        te_v, _ = C.ny_ore_events(b, pp)
        tr_v = simulate_events(te_v, "XAUUSD")
        mv = metrics(tr_v)
        abl[nm] = mv
        lines.append(f"{nm:20s} " + fmt("", mv))
    # ---------------- Plateau (2D grid): or_bars x offset ; sl_atr x expire_bars
    lines.append("\n## Parameter plateau")
    or_list = [10, 12, 14, 16, 18]
    off_list = [0.05, 0.1, 0.15, 0.2, 0.25]
    grid1 = np.zeros((len(off_list), len(or_list)))
    pos1 = 0; tot1 = 0
    for iy, off in enumerate(off_list):
        for ix, orb in enumerate(or_list):
            pp = dict(p); pp["or_bars"] = orb; pp["offset_atr"] = off; pp["sessions"] = p["sessions"]
            te_v, _ = C.ny_ore_events(b, pp)
            tr_v = simulate_events(te_v, "XAUUSD")
            mv = metrics(tr_v)
            grid1[iy, ix] = mv.get("net_r", 0.0)
            tot1 += 1; pos1 += 1 if mv.get("net_r", 0.0) > 0 and mv.get("pf", 0) > 1.0 else 0
    print("plateau or_bars x offset: %d/%d profitable" % (pos1, tot1))
    charts.plot_plateau(grid1, [str(x) for x in or_list], [str(x) for x in off_list], NAME + "_or_off", "or_bars", "offset_atr", metric="netR")
    sl_list = [0.15, 0.3, 0.45, 0.6, 0.75]
    ex_list = [12, 18, 24, 30, 36]
    grid2 = np.zeros((len(sl_list), len(ex_list)))
    pos2 = 0; tot2 = 0
    for iy, sla in enumerate(sl_list):
        for ix, exb in enumerate(ex_list):
            pp = dict(p); pp["sl_atr"] = sla; pp["expire_bars"] = exb; pp["sessions"] = p["sessions"]
            te_v, _ = C.ny_ore_events(b, pp)
            tr_v = simulate_events(te_v, "XAUUSD")
            mv = metrics(tr_v)
            grid2[iy, ix] = mv.get("net_r", 0.0)
            tot2 += 1; pos2 += 1 if mv.get("net_r", 0.0) > 0 and mv.get("pf", 0) > 1.0 else 0
    print("plateau sl_atr x expire: %d/%d profitable" % (pos2, tot2))
    charts.plot_plateau(grid2, [str(x) for x in ex_list], [str(x) for x in sl_list], NAME + "_sl_exp", "expire_bars", "sl_atr", metric="netR")
    lines.append(f"plateau or_bars x offset: {pos1}/{tot1} profitable; sl_atr x expire_bars: {pos2}/{tot2} profitable")
    # ---------------- charts
    if trades:
        charts.plot_equity(trades, NAME)
        charts.plot_monthly_heatmap(trades, NAME)
        charts.plot_mae_mfe(trades, NAME)
        charts.plot_hour_day(trades, NAME)
    out = {"name": NAME, "params": p, "segments": segs, "mc": {"p": pval, "obs": obs_sum, "mean": float(mc_sums.mean())},
           "stress": stress, "ablation": abl, "plateau": {"or_off": [pos1, tot1], "sl_exp": [pos2, tot2]},
           "outlier": mo}
    with open(os.path.join(OUT, NAME + ".json"), "w") as f:
        json.dump(out, f, indent=1, default=float)
    with open(os.path.join(OUT, NAME + ".md"), "w", encoding="utf-8") as f:
        f.write("\n".join(lines))
    print("\n".join(lines))
    print(f"[validate] done in {time.time()-t0:.0f}s")


if __name__ == "__main__":
    main()
