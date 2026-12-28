"""Build & tick-exact validate the final Phase 3 component trade sets; save to data/phase3/components.pkl."""
import os, sys, pickle, datetime as dt
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "scripts"))
import p3lib as L
from p3_flow_roll import make, validate
from p3_events import sim, fmt_stats
from simlib import simulate_events, metrics
import valid
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "data", "phase3")
RES = os.path.join(ROOT, "phase3", "results")

SPECS = {
    "XAU_H04_flow":   dict(sym="XAUUSD", hour=4, feats=["quote_n", "w_imb"], side=1, q=0.80, sl_mult=1.0, hold_h=24),
    "XAU_H04_wimb":   dict(sym="XAUUSD", hour=4, feats=["w_imb"], side=1, q=0.80, sl_mult=1.0, hold_h=24),
    "XAU_H04_quote":  dict(sym="XAUUSD", hour=4, feats=["quote_n"], side=1, q=0.80, sl_mult=1.0, hold_h=24),
    "XAU_H00_skew":   dict(sym="XAUUSD", hour=0, feats=["tick_skew"], side=1, q=0.80, sl_mult=1.0, hold_h=24),
    "XAU_H16_skew":   dict(sym="XAUUSD", hour=16, feats=["tick_skew"], side=1, q=0.80, sl_mult=1.0, hold_h=24),
    "XAU_H20_skew":   dict(sym="XAUUSD", hour=20, feats=["tick_skew"], side=1, q=0.80, sl_mult=1.0, hold_h=24),
    "XAU_H20_combo":  dict(sym="XAUUSD", hour=20, feats=["tick_skew", "tick_imb", "eff"], side=1, q=0.80, sl_mult=1.0, hold_h=24),
    "US500_H16_disp": dict(sym="US500", hour=16, feats=["disp_shift"], side=1, q=0.80, sl_mult=1.0, hold_h=24),
    "USDJPY_H16_disp": dict(sym="USDJPY", hour=16, feats=["disp_shift"], side=1, q=0.80, sl_mult=1.0, hold_h=24),
    "EURUSD_H20_rimb": dict(sym="EURUSD", hour=20, feats=["run_imb"], side=-1, q=0.20, sl_mult=1.0, hold_h=24),
}


def nyore_trades():
    """NY-ORE via Phase 1/2 candidate definition, simulated with current simlib + Phase3 cost."""
    import candidates as C
    b = C.Bars("XAUUSD")
    te, ev = C.ny_ore_events(b, dict(C.DEFAULTS_NYORE))
    tr = simulate_events(te, "XAUUSD", cost=L.COST["XAUUSD"])
    return tr


def main():
    out = []
    comps = {}
    for name, sp in SPECS.items():
        ev = make(sp["sym"], sp["hour"], sp["feats"], sp["side"], sp["q"], sp["sl_mult"], sp["hold_h"])
        tr, ls = validate(sp["sym"], ev, f"{name} ({sp['sym']} h{sp['hour']} {sp['feats']} side{sp['side']})")
        out += ls
        print("\n".join(ls), flush=True)
        for t in tr: t["strategy"] = name; t["symbol"] = sp["sym"]
        comps[name] = tr
    # NY-ORE
    tr = nyore_trades()
    for t in tr: t["strategy"] = "NY_ORE"; t["symbol"] = "XAUUSD"
    lines = [fmt_stats("NY_ORE (p3 cost)", tr, days=2189)]
    st = []
    from p3_events import folds
    for lo, hi, lab in folds(): st += [t for t in tr if lo <= t["entry_ts"] < hi]
    lines.append("  STITCH " + fmt_stats("", st, days=1461, show_years=False))
    b = valid.split_bounds()
    for kk in ("IS", "VAL", "OOS"):
        lines.append(f"  {kk} " + fmt_stats("", valid.trades_in(tr, *b[kk]), show_years=False))
    mo = valid.outlier_test(tr, 0.05)
    lines.append(f"  OUTLIER5%wins: n={mo['n']} PF={mo['pf']:.2f} netR={mo['net_r']:+.1f}")
    for mult in (1.5, 2.0):
        c2 = dict(L.COST["XAUUSD"])
        for key in ("slip_entry", "slip_exit", "comm_round_turn", "swap_night"): c2[key] *= mult
        c2["extra_spread"] = (mult - 1.0) * L.COST["XAUUSD"]["stress_spread"]
        m = metrics(simulate_events(te, "XAUUSD", cost=c2)) if False else None
    out += lines
    print("\n".join(lines), flush=True)
    comps["NY_ORE"] = tr
    with open(os.path.join(OUT, "components.pkl"), "wb") as f:
        pickle.dump(comps, f)
    open(os.path.join(RES, "components_validation.txt"), "w", encoding="utf-8").write("\n".join(out))


if __name__ == "__main__":
    main()
