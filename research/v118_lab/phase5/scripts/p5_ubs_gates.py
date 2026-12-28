"""Variant B: gates on ATR-normalized UBS (ATR_D1 threshold, spread/ATR_M15, ATR_D1/spread,
ATR ratio to trailing median) and wider brackets, with stress 1.5x/2x on finalists."""
import os, sys, pickle, time
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "phase4", "scripts"))
from p4lib import COST, metrics_p4
import p5_ubs_atr as A

RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")
DATA5 = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "data", "phase5")

CFGS = [(0.05, 0.55, 0.04, 0.04, 0.30),
        (0.08, 0.55, 0.04, 0.04, 0.30),
        (0.12, 0.55, 0.04, 0.04, 0.30),
        (0.08, 0.20, 0.04, 0.04, 0.50),
        (0.12, 0.35, 0.04, 0.04, 0.50),
        (0.05, 0.25, 0.02, 0.02, 0.30)]
LABELS = [A.cfg_label(c) for c in CFGS]


def stress_c(sym, mult):
    base = COST[sym]; c = dict(base)
    for k in ("slip_entry", "slip_exit", "comm_round_turn", "swap_night"):
        c[k] = base[k] * mult
    c["extra_spread"] = (mult - 1.0) * base.get("stress_spread", 0.0)
    return c


def gate_runs(symbol, scans, gates, cfgs=CFGS, out=None, save=True):
    out = out if out is not None else []
    res = {}
    for name, kw in gates:
        trs = A.run_configs(symbol, cfgs, scans=scans, verbose=False, **kw)
        rows = []
        for lab, tr in zip([A.cfg_label(c) for c in cfgs], trs):
            m = metrics_p4(tr); net = sum(t["R"] for t in tr); ann = net / 6.0
            dd = m["maxdd_r"]; cal = ann / dd if dd > 0 else 0.0
            yrs = {y: m["years"].get(y, {}).get("net_r", 0.0) for y in range(2021, 2027)}
            npos = sum(v > 0 for v in yrs.values())
            line = (f"{symbol} {name:28s} {lab:30s} n={len(tr):4d} net={net:+7.1f} Ann={ann:+6.1f} DD={dd:6.1f} "
                    f"Cal={cal:4.2f} PosY={npos}/6 | " + " ".join(f"{y}:{yrs[y]:+.0f}" for y in range(2021, 2027)))
            rows.append((name, lab, net, ann, dd, cal, npos, len(tr), tr))
            out.append(line)
            print(line, flush=True)
        res[name] = rows
        if save:
            open(os.path.join(RES, "ubs_atr_gates.txt"), "w", encoding="utf-8").write("\n".join(out) + "\n")
    return res, out


def main():
    out = []
    t0 = time.time()
    gates_xau = [
        ("baseline", dict()),
        ("min_atr25", dict(min_atr=25.0)),
        ("min_atr35", dict(min_atr=35.0)),
        ("min_atr50", dict(min_atr=50.0)),
        ("max_sr0.10", dict(max_sr=0.10)),
        ("max_sr0.15", dict(max_sr=0.15)),
        ("max_sr0.20", dict(max_sr=0.20)),
        ("max_sr0.30", dict(max_sr=0.30)),
        ("min_asr150", dict(min_asr=150.0)),
        ("min_asr250", dict(min_asr=250.0)),
        ("min_asr400", dict(min_asr=400.0)),
        ("min_asr600", dict(min_asr=600.0)),
        ("min_ratio1.0", dict(min_ratio=1.0)),
        ("min_ratio1.25", dict(min_ratio=1.25)),
        ("atr35+sr0.20", dict(min_atr=35.0, max_sr=0.20)),
        ("atr35+asr400", dict(min_atr=35.0, min_asr=400.0)),
    ]
    s = "XAUUSD"
    scans = (A.scan_base(s, "H1", 50), A.scan_base(s, "M30", 100))
    open(os.path.join(RES, "ubs_atr_gates.txt"), "w", encoding="utf-8").write("")
    resx, out = gate_runs(s, scans, gates_xau, out=out)
    # save pickled trades for all gate/config combos
    pkl = {f"{name}|{lab}": tr for name, rows in resx.items() for (_, lab, _, _, _, _, _, _, tr) in rows}
    with open(os.path.join(DATA5, "ubs_atr_gates_XAUUSD.pkl"), "wb") as f:
        pickle.dump(pkl, f)
    print(f"[gates XAU done {time.time()-t0:.0f}s]", flush=True)

    # USTEC representative gates
    s = "USTEC"
    scans_u = (A.scan_base(s, "H1", 50), A.scan_base(s, "M30", 100))
    gates_u = [("baseline", dict()), ("min_ratio1.0", dict(min_ratio=1.0)), ("min_ratio1.25", dict(min_ratio=1.25)),
               ("max_sr0.10", dict(max_sr=0.10)), ("max_sr0.20", dict(max_sr=0.20)),
               ("min_asr400", dict(min_asr=400.0)), ("min_asr800", dict(min_asr=800.0))]
    resu, out = gate_runs(s, scans_u, gates_u, out=out)
    pkl = {f"{name}|{lab}": tr for name, rows in resu.items() for (_, lab, _, _, _, _, _, _, tr) in rows}
    with open(os.path.join(DATA5, "ubs_atr_gates_USTEC.pkl"), "wb") as f:
        pickle.dump(pkl, f)
    print(f"[gates USTEC done {time.time()-t0:.0f}s]", flush=True)

    # BTC / XAG representative gates (baseline + ratio gate)
    for s in ("BTCUSD", "XAGUSD"):
        sc = (A.scan_base(s, "H1", 50), A.scan_base(s, "M30", 100))
        gs = [("baseline", dict()), ("min_ratio1.0", dict(min_ratio=1.0)), ("max_sr0.10", dict(max_sr=0.10))]
        r, out = gate_runs(s, sc, gs, out=out, save=True)

    # stress on XAU finalists: best gate pairs (by net with >=4 positive years) from XAU
    flat = [row for rows in resx.values() for row in rows]
    strong = [row for row in flat if row[2] > 0 and row[6] >= 4]
    strong.sort(key=lambda r: -r[2])
    out.append("-- stress finalists (positive net, >=4 positive years, top 5 by net) --")
    sel = strong[:5]
    for name, lab, net, ann, dd, cal, npos, n, tr in sel:
        cfg = dict(zip(LABELS, CFGS))[lab]
        kw = dict(gates_xau)[name]
        for mult in (1.5, 2.0):
            tk = A.run_configs("XAUUSD", [cfg], scans=scans, cost=stress_c("XAUUSD", mult), verbose=False, **kw)[0]
            R = np.array([t["R"] for t in tk]) if tk else np.zeros(0)
            pf = R[R > 0].sum() / max(-R[R <= 0].sum(), 1e-9) if len(R) else 0
            mm = metrics_p4(tk)
            line = (f"STRESS {mult}x {name} {lab}: n={len(tk)} net={R.sum():+.1f} PF={pf:.2f} DD={mm['maxdd_r']:.1f} "
                    f"yrs " + " ".join(f"{y}:{mm['years'].get(y,{}).get('net_r',0.0):+.0f}" for y in range(2021, 2027)))
            print(line, flush=True); out.append(line)
    open(os.path.join(RES, "ubs_atr_gates.txt"), "w", encoding="utf-8").write("\n".join(out) + "\n")
    print(f"total {time.time()-t0:.0f}s", flush=True)


if __name__ == "__main__":
    main()
