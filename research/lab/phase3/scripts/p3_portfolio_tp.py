"""Portfolio experiments with TP-capped payoff + concurrency policy to test outlier survival."""
import os, sys, datetime as dt
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "scripts"))
import p3lib as L
from p3_components import SPECS, nyore_trades
from p3_tune_h04 import make_tp
from p3_flow_roll import make
from p3_portfolio import run_portfolio, report
from simlib import simulate_events, metrics
import valid
RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")


def build(specs, tp=0.0, mult=1.0):
    comps = {}
    for nm in specs:
        if nm == "NY_ORE":
            tr = nyore_trades()
        else:
            sp = SPECS[nm]
            if tp > 0:
                ev = make_tp(sp["sym"], sp["hour"], sp["feats"], sp["side"], sp["q"], sp["sl_mult"], tp, sp["hold_h"])
            else:
                ev = make(sp["sym"], sp["hour"], sp["feats"], sp["side"], sp["q"], sp["sl_mult"], sp["hold_h"])
            c2 = dict(L.COST[sp["sym"]])
            if mult != 1.0:
                for key in ("slip_entry", "slip_exit", "comm_round_turn", "swap_night"): c2[key] *= mult
                c2["extra_spread"] = (mult - 1.0) * L.COST[sp["sym"]]["stress_spread"]
            tr = simulate_events(ev, sp["sym"], cost=c2) if mult != 1.0 else simulate_events(ev, sp["sym"], cost=c2)
        sym = "XAUUSD" if nm in ("NY_ORE", "XAU_H04_flow", "XAU_H00_skew", "XAU_H16_skew", "XAU_H20_skew") else SPECS[nm]["sym"]
        for t in tr: t["strategy"] = nm; t["symbol"] = sym
        comps[nm] = tr
    return comps


def evaluate(label, comps, names, mps=1, cap=None, tp=0.0, mult=1.0):
    tr = run_portfolio(comps, names, max_per_symbol=mps, max_total=cap)
    out = [report(label + " FULL", tr)]
    st = [t for t in tr if t["entry_ts"] >= valid.ms("2023-01-01")]
    out.append(report("  STITCH", st, days=1461))
    mo = valid.outlier_test(tr, 0.05)
    out.append(f"  OUTLIER: PF={mo['pf']:.2f} netR={mo['net_r']:+.1f} expR={mo['exp_r']:+.3f}")
    R = np.array([t["R"] for t in tr]); wins = np.sort(R[R > 0])[::-1]; k5 = max(1, int(np.ceil(len(R) * 0.05)))
    out.append(f"  top5%({k5}) wins sum={wins[:k5].sum():.1f}R gross={wins.sum():.1f}R share={100*wins[:k5].sum()/wins.sum():.1f}%")
    end = valid.ms("2026-12-27") + 86400000
    for nm, dd in (("12M", 365), ("6M", 182)):
        sub = valid.trades_in(tr, end - dd * 86400000, end)
        out.append("  " + report("  " + nm, sub, days=dd))
    if mult == 1.0:
        for m2 in (1.5, 2.0):
            cm = build(names, tp=tp, mult=m2)
            tr2 = run_portfolio(cm, names, max_per_symbol=mps, max_total=cap)
            m = metrics(tr2); st2 = [t for t in tr2 if t["entry_ts"] >= valid.ms("2023-01-01")]; m2_ = metrics(st2)
            out.append(f"  STRESS {m2:.1f}x: full PF={m['pf']:.2f} netR={m['net_r']:+.1f} | stitch PF={m2_['pf']:.2f} netR={m2_['net_r']:+.1f}")
    return out


def main():
    N8 = ["XAU_H04_flow", "XAU_H00_skew", "XAU_H16_skew", "XAU_H20_skew", "NY_ORE", "US500_H16_disp", "USDJPY_H16_disp", "EURUSD_H20_rimb"]
    lines = []
    for tp in (1.0, 0.5, 1.5):
        comps = build(N8, tp=tp)
        for mps, cap in ((1, None), (2, 4), (3, 5)):
            lines += evaluate(f"P3 tp{tp} mps{mps} cap{cap}", comps, N8, mps, cap, tp)
    txt = "\n".join(lines)
    open(os.path.join(RES, "portfolio_tp.txt"), "w", encoding="utf-8").write(txt)
    print(txt)


if __name__ == "__main__":
    main()
