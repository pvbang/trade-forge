"""Portfolio-level validation for the Phase 3 candidate set (stress, outlier, ablation, recent, MC, DD)."""
import os, sys, pickle, datetime as dt
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "scripts"))
import p3lib as L
from p3_flow_roll import make
from p3_components import SPECS, nyore_trades
from p3_events import sim, folds, fmt_stats
from p3_portfolio import run_portfolio, report, yr_net
from simlib import simulate_events, metrics, simulate_pair
import valid
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "data", "phase3"); RES = os.path.join(ROOT, "phase3", "results")
P3_NAMES = ["XAU_H04_flow", "XAU_H00_skew", "XAU_H16_skew", "XAU_H20_skew", "NY_ORE", "US500_H16_disp", "USDJPY_H16_disp", "EURUSD_H20_rimb"]
P4_NAMES = ["XAU_H04_flow", "NY_ORE", "USDJPY_H16_disp", "EURUSD_H20_rimb", "US500_H16_disp"]


def build_trades(names, mult=1.0):
    comps = {}
    for nm in names:
        if nm == "NY_ORE":
            tr = nyore_trades()
        else:
            sp = SPECS[nm]
            ev = make(sp["sym"], sp["hour"], sp["feats"], sp["side"], sp["q"], sp["sl_mult"], sp["hold_h"])
            c2 = dict(L.COST[sp["sym"]])
            if mult != 1.0:
                for key in ("slip_entry", "slip_exit", "comm_round_turn", "swap_night"): c2[key] *= mult
                c2["extra_spread"] = (mult - 1.0) * L.COST[sp["sym"]]["stress_spread"]
            tr = simulate_events(ev, sp["sym"], cost=c2) if mult != 1.0 else sim(ev, sp["sym"])
        for t in tr: t["strategy"] = nm; t["symbol"] = "XAUUSD" if nm in ("NY_ORE", "XAU_H04_flow", "XAU_H00_skew", "XAU_H16_skew", "XAU_H20_skew") else SPECS[nm]["sym"]
        comps[nm] = tr
    return comps


def port_metrics(tr):
    m = metrics(tr)
    return m


def stack(trades, cap=None):
    # stack chronological for metrics (entry order)
    tr = sorted(trades, key=lambda t: t["exit_ts"])
    return tr


def main():
    out = []
    comps = build_trades(P3_NAMES, 1.0)
    for label, names in (("P3_all8", P3_NAMES), ("P4_core", P4_NAMES)):
        tr = run_portfolio(comps, names, max_per_symbol=1, max_total=None)
        out.append("=== " + label + " ===")
        out.append(report(label + " full", tr))
        st = [t for t in tr if t["entry_ts"] >= valid.ms("2023-01-01")]
        out.append(report("  stitched 2023-26", st, days=1461))
        # outlier at portfolio level
        mo = valid.outlier_test(tr, 0.05)
        out.append(f"  OUTLIER top5% wins: n={mo['n']} PF={mo['pf']:.2f} netR={mo['net_r']:+.1f} expR={mo['exp_r']:+.3f}")
        R = np.array([t["R"] for t in tr]); wins = np.sort(R[R > 0])[::-1]
        k5 = max(1, int(np.ceil(len(R) * 0.05)))
        out.append(f"  wins n={len(wins)} avg={wins.mean():+.2f} top5%({k5}) sum={wins[:k5].sum():.1f}R gross={wins.sum():.1f}R share={100*wins[:k5].sum()/wins.sum():.1f}%")
        # recent
        end = valid.ms("2026-12-27") + 86400000
        for nm, dd in (("12M", 365), ("6M", 182)):
            sub = valid.trades_in(tr, end - dd * 86400000, end)
            out.append("  " + report("  recent " + nm, sub, days=dd))
        # yearly PF
        yrs = np.array([dt.datetime.fromtimestamp(t["entry_ts"] / 1000, dt.timezone.utc).year for t in tr])
        ytxt = []
        for y in range(2021, 2027):
            sub = [t for t in tr if yrs[list(range(len(tr)))][tr.index(t)] == y] if False else [tr[i] for i in range(len(tr)) if yrs[i] == y]
            m = metrics(sub); ytxt.append(f"{y}: n={m['n']} PF={m['pf']:.2f} netR={m['net_r']:+.1f} mddR={m['max_dd_r']:.1f}")
        out.append("  " + " | ".join(ytxt))
        # ablation
        out.append("  -- ablation (remove component) --")
        for rm in names:
            sub = run_portfolio(comps, [x for x in names if x != rm], max_per_symbol=1)
            m = metrics(sub); st2 = [t for t in sub if t["entry_ts"] >= valid.ms("2023-01-01")]; m2 = metrics(st2)
            out.append(f"    without {rm:16s}: full n={m['n']} PF={m['pf']:.2f} netR={m['net_r']:+.1f} tpd={m['n']/2189:.2f} | stitch PF={m2['pf']:.2f} netR={m2['net_r']:+.1f}")
        # max concurrency
        ev = sorted([(t["entry_ts"], 1) for t in tr] + [(t["exit_ts"], -1) for t in tr], key=lambda x: (x[0], x[1]))
        cur = mx = 0
        for _, d in ev:
            cur += d; mx = max(mx, cur)
        out.append(f"  max concurrent positions: {mx}")
        # stress
        out.append("  -- cost stress --")
        for mult in (1.5, 2.0):
            cm = build_trades(names, mult)
            tr2 = run_portfolio(cm, names, max_per_symbol=1)
            m = metrics(tr2); st2 = [t for t in tr2 if t["entry_ts"] >= valid.ms("2023-01-01")]; m2 = metrics(st2)
            out.append(f"    {mult:.1f}x: full n={m['n']} PF={m['pf']:.2f} netR={m['net_r']:+.1f} expR={m['exp_r']:+.3f} mddR={m['max_dd_r']:.1f} | stitch PF={m2['pf']:.2f} netR={m2['net_r']:+.1f}")
    txt = "\n".join(out)
    open(os.path.join(RES, "portfolio_validate.txt"), "w", encoding="utf-8").write(txt)
    print(txt)


if __name__ == "__main__":
    main()
