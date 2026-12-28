"""Phase 5 Task 2: rebuild component trade sets (base + stress 1.5x/2x), robust outlier tests,
and synchronous path-dependent portfolio simulation with causal risk budgeting + concurrent risk cap."""
import os, sys, pickle, time, json
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "phase4", "scripts"))
from p4lib import COST, sim_p4, load_m5
import p4_candidates as C
import p4_validate as V
import p5lib as P
import p5_ubs_atr as A

RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")
DATA5 = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "data", "phase5")
PDATA = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "data", "phase4")
LO = int(__import__("datetime").datetime(2021, 1, 1, tzinfo=__import__("datetime").timezone.utc).timestamp() * 1000)
HI = int(__import__("datetime").datetime(2026, 12, 28, tzinfo=__import__("datetime").timezone.utc).timestamp() * 1000)
STS = [1.0, 1.5, 2.0]


def stress_c(sym, mult):
    return V.stress_c(sym, mult)


def build_components(force=False):
    p = os.path.join(DATA5, "portfolio_components.pkl")
    if os.path.exists(p) and not force:
        with open(p, "rb") as f:
            return pickle.load(f)
    t0 = time.time()
    comp = {}
    def add_from_ev(name, sym, ev, capped):
        base = sim_p4(ev, sym) if ev is not None else []
        st = {}
        for m in (1.5, 2.0):
            st[m] = sim_p4(ev, sym, cost=stress_c(sym, m)) if ev is not None else []
        comp[name] = dict(symbol=sym, capped=capped, trades=base, stress=st)
        print(f"[comp] {name} n={len(base)} net={sum(t['R'] for t in base):+.1f} "
              f"s15={sum(t['R'] for t in st[1.5]):+.1f} s20={sum(t['R'] for t in st[2.0]):+.1f} ({time.time()-t0:.0f}s)", flush=True)
    add_from_ev("XAU_IB_frac75_tp2", "XAUUSD", C.ib_ev("XAUUSD", "frac", 0.75, 0.0, 2.0, "with"), True)
    add_from_ev("USTEC_IB_tuned", "USTEC", C.ib_ev("USTEC", "frac", 1.0, 0.0, 1.5, "none"), True)
    add_from_ev("BTC_ShockCont", "BTCUSD", C.shock_cont_ev(), True)
    add_from_ev("XAU_FlowFixed", "XAUUSD", C.flow_fixed_ev(), False)
    add_from_ev("XAU_NR4_D1", "XAUUSD", C.nr4_ev(), False)
    # ATR-UBS gated from Phase5 Task1 Variant B (ATR >= trailing 250d median, wide brackets):
    # primary robust config sl .25 tp .20 trail .06 gap .50; also gap .30 higher-return variant.
    for nm, cfg in [("XAU_UBS_ATR_robust", [(0.25, 0.20, 0.06, 0.06, 0.50)]),
                    ("XAU_UBS_ATR_g30", [(0.25, 0.20, 0.06, 0.06, 0.30)])]:
        base = A.run_configs("XAUUSD", cfg, min_ratio=1.0, verbose=False)[0]
        st = {}
        for m in (1.5, 2.0):
            st[m] = A.run_configs("XAUUSD", cfg, cost=stress_c("XAUUSD", m), min_ratio=1.0, verbose=False)[0]
        comp[nm] = dict(symbol="XAUUSD", capped=False, trades=base, stress=st)
        print(f"[comp] {nm} n={len(base)} net={sum(t['R'] for t in base):+.1f} "
              f"s15={sum(t['R'] for t in st[1.5]):+.1f} s20={sum(t['R'] for t in st[2.0]):+.1f} ({time.time()-t0:.0f}s)", flush=True)
    with open(p, "wb") as f:
        pickle.dump(comp, f)
    return comp


def stats_strats(comp, names):
    return {n: comp[n]["trades"] for n in names}


def main():
    comp = build_components(force=("--force" in sys.argv))
    out = []
    out.append("== Component robust statistics (base cost; 2021-2026) ==")
    for n, c in comp.items():
        out.append(P.fmt_robust(n, c["trades"], capped=c["capped"]))
    # correlations daily
    lo, hi = LO, HI
    names_all = list(comp.keys())
    daily = {n: P._daily_series(comp[n]["trades"], lo, hi) for n in names_all}
    out.append("\n== daily R correlation (zero-filled) ==")
    arr = np.vstack([daily[n] for n in names_all])
    corr = np.corrcoef(arr)
    out.append("             " + " ".join(f"{n[:14]:>14s}" for n in names_all))
    for i, n in enumerate(names_all):
        out.append(f"{n[:14]:>14s} " + " ".join(f"{corr[i, j]:+14.2f}" for j in range(len(names_all))))

    core = ["XAU_IB_frac75_tp2", "USTEC_IB_tuned", "BTC_ShockCont", "XAU_FlowFixed", "XAU_NR4_D1"]
    strats = stats_strats(comp, core)
    weights_cache = {}
    def run(label, names, method="equal", look=180, clip=(0.25, 1.5), cap=3.0, cap_mode="skip",
            overrides=None, stress=True, sv=None):
        st = stats_strats(comp, names)
        wt, _ = P.causal_weight_table(st, lo, hi, method=method, look=look, clip=clip)
        pf = P.simulate_portfolio(st, lo, hi, cap=cap, method=method, look=look, clip=clip,
                                  cap_mode=cap_mode, overrides=overrides, weights_table=wt)
        out.append(P.fmt_portfolio(label, pf))
        out.append("   robust: " + P.fmt_robust(label, pf["executed"], capped=True))
        res = dict(label=label, pf=pf, stress={})
        if stress:
            for m in (1.5, 2.0):
                sst = {n: comp[n]["stress"][m] for n in names}
                pfs = P.simulate_portfolio(sst, lo, hi, cap=cap, method=method, look=look, clip=clip,
                                           cap_mode=cap_mode, overrides=overrides, weights_table=wt)
                sm = pfs["fm"]
                out.append(f"   STRESS {m}x: n={sm['n']} Net={sm['net']:+.1f} Ann={sm['ann']:+.1f} DD={sm['dd']:.1f} "
                           f"Cal={sm['cal']:.2f} PosM={sm['posm']:.0f}% WstM={sm['worstm']:+.1f} maxOpen={pfs['max_open']}/{pfs['max_risk']:.1f}")
                res["stress"][m] = pfs
        return res

    out.append("\n== Core 5 synchronous portfolios ==")
    results = {}
    results["EW5_skip3"] = run("EW5 equal cap3 skip", core, method="equal", cap=3.0, cap_mode="skip")
    results["EW5_scale3"] = run("EW5 equal cap3 scale", core, method="equal", cap=3.0, cap_mode="scale")
    results["RP5_vol_skip3"] = run("RP5 invVol15 clip.25-1.5 cap3", core, method="vol", look=180, clip=(0.25, 1.5), cap=3.0)
    results["RP5_vol_scale3"] = run("RP5 invVol15 scale cap3", core, method="vol", look=180, clip=(0.25, 1.5), cap=3.0, cap_mode="scale")
    results["RP5_vol_skip25"] = run("RP5 invVol15 cap2.5", core, method="vol", look=180, clip=(0.25, 1.5), cap=2.5)
    results["RP5_vol_skip4"] = run("RP5 invVol15 cap4", core, method="vol", look=180, clip=(0.25, 1.5), cap=4.0)
    results["RP5_dd_skip3"] = run("RP5 invDD250 clip.25-1.5 cap3", core, method="dd", look=250, clip=(0.25, 1.5), cap=3.0)
    results["RP5_dd_skip25"] = run("RP5 invDD250 cap2.5", core, method="dd", look=250, clip=(0.25, 1.5), cap=2.5)
    results["RP5_dd_skip4"] = run("RP5 invDD250 cap4", core, method="dd", look=250, clip=(0.25, 1.5), cap=4.0)

    out.append("\n== Add robust ATR-UBS gated (Task 1 Variant B) sensitivity ==")
    for uname, tag in (("XAU_UBS_ATR_robust", "UBSrob"), ("XAU_UBS_ATR_g30", "UBSg30")):
        cu = core + [uname]
        results[f"EW6_{tag}"] = run(f"EW6 +{uname}", cu, method="equal", cap=3.0)
        results[f"RP6_{tag}"] = run(f"RP6 +{uname} invVol cap3", cu, method="vol", look=180, clip=(0.25, 1.5), cap=3.0)
        results[f"RP6_{tag}_half"] = run(f"RP6 +{uname} x0.5 invVol cap3", cu, method="vol", look=180, clip=(0.25, 1.5), cap=3.0,
                                         overrides={uname: 0.5})
    # both UBS variants (different gap) as extra sensitivity
    cub = core + ["XAU_UBS_ATR_robust", "XAU_UBS_ATR_g30"]
    results["RP7_both"] = run("RP7 +both UBS invVol cap3", cub, method="vol", look=180, clip=(0.25, 1.5), cap=3.0)

    # Save details
    txt = "\n".join(out) + "\n"
    open(os.path.join(RES, "portfolio_sync.txt"), "w", encoding="utf-8").write(txt)
    print(txt, flush=True)
    with open(os.path.join(DATA5, "portfolio_sync.pkl"), "wb") as f:
        pickle.dump(dict(results=results, comp=comp, lo=lo, hi=hi), f)


if __name__ == "__main__":
    main()
