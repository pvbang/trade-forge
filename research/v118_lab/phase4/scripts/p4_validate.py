"""Validate Phase 4 candidates: full metrics, stitched WFO folds, IS/VAL/OOS, outlier, stress, MC, save trades."""
import os, sys, pickle
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p4lib import (L, DAY, HOUR, M5, COST, sim_p4, metrics_p4, fmt_p4, stitched_summary, drop_top5,
                   mc_random_side, stress_cost)
import valid

RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")
OUTD = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "data", "phase4")
os.makedirs(OUTD, exist_ok=True)


def stress_c(sym, mult):
    base = COST[sym]
    c = dict(base)
    for key in ("slip_entry", "slip_exit", "comm_round_turn", "swap_night"):
        c[key] = base[key] * mult
    c["extra_spread"] = (mult - 1.0) * base.get("stress_spread", 0.0)
    return c


def validate(name, sym, ev):
    out = []
    tr = sim_p4(ev, sym)
    out.append(fmt_p4(name, tr))
    out.append("  " + stitched_summary(name, tr))
    b = valid.split_bounds()
    for kk in ("IS", "VAL", "OOS"):
        sub = valid.trades_in(tr, *b[kk])
        R = np.array([t["R"] for t in sub]) if sub else np.zeros(0)
        pf = R[R > 0].sum() / max(-R[R <= 0].sum(), 1e-9) if len(R) else 0
        out.append(f"  {kk}: n={len(sub)} PF={pf:.2f} netR={R.sum():+.1f}")
    k5, net5, pf5 = drop_top5(tr)
    out.append(f"  OUTLIER dropTop5%: netR={net5:+.1f} PF={pf5:.2f} n={len(k5)}")
    for mult in (1.5, 2.0):
        trs = sim_p4(ev, sym, cost=stress_c(sym, mult))
        m = metrics_p4(trs)
        R = np.array([t["R"] for t in trs]); pf = R[R > 0].sum() / max(-R[R <= 0].sum(), 1e-9)
        out.append(f"  STRESS {mult:.1f}x: n={len(trs)} PF={pf:.2f} netR={R.sum():+.1f} MaxDD={m['maxdd_r']:.1f}R")
    obs, mean, p, p99 = mc_random_side(ev, sym, n_mc=1000, cost=dict(COST[sym]))
    out.append(f"  MC random-side: obs={obs:+.1f} mean={mean:+.1f} p99={p99:+.1f} p={p:.4f}")
    return tr, out


def validate_trades(name, sym, tr):
    out = [fmt_p4(name, tr), "  " + stitched_summary(name, tr)]
    b = valid.split_bounds()
    for kk in ("IS", "VAL", "OOS"):
        sub = valid.trades_in(tr, *b[kk])
        R = np.array([t["R"] for t in sub]) if sub else np.zeros(0)
        pf = R[R > 0].sum() / max(-R[R <= 0].sum(), 1e-9) if len(R) else 0
        out.append(f"  {kk}: n={len(sub)} PF={pf:.2f} netR={R.sum():+.1f}")
    k5, net5, pf5 = drop_top5(tr)
    out.append(f"  OUTLIER dropTop5%: netR={net5:+.1f} PF={pf5:.2f} n={len(k5)}")
    return out


def main():
    import p4_candidates as C
    out = []
    saved = {}
    cands = C.get_event_candidates()
    only = sys.argv[1:] or list(cands.keys()) + ["XAU_UBS_vol08"]
    for name in only:
        if name == "XAU_UBS_vol08":
            if any("UBS" in x for x in only) or len(sys.argv) <= 1:
                tr = C.ubs_gated_trades("vol>=0.8")
                lines = validate_trades(name, "XAUUSD", tr)
                out += lines; saved[name] = ("XAUUSD", tr)
                print("\n".join(lines), flush=True)
            continue
        if name not in cands: continue
        sym, ev = cands[name]
        if ev is None:
            out.append(f"{name}: NO EVENTS"); continue
        tr, lines = validate(name, sym, ev)
        out += lines; saved[name] = (sym, tr)
        print("\n".join(lines), flush=True)
    txtp = os.path.join(RES, "validate_candidates.txt")
    mode = "a" if os.path.exists(txtp) and len(sys.argv) > 1 else "w"
    with open(txtp, mode, encoding="utf-8") as f:
        f.write("\n".join(out) + "\n")
    pklp = os.path.join(OUTD, "candidate_trades.pkl")
    if os.path.exists(pklp):
        with open(pklp, "rb") as f:
            old = pickle.load(f)
        old.update(saved)
        saved = old
    with open(pklp, "wb") as f:
        pickle.dump(saved, f)


if __name__ == "__main__":
    main()
