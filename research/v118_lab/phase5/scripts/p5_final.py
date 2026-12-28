"""Final validation for selected synchronous portfolio (Core5 + XAU_UBS_ATR_robust) and
standalone robust-UBS candidate: robust tests, splits, stitched 2023-26, stress, plateau, charts data."""
import os, sys, pickle, datetime as dt
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "phase4", "scripts"))
import p5lib as P
from p4lib import metrics_p4

RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")
DATA5 = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "data", "phase5")
CH = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "charts")
LO = int(dt.datetime(2021, 1, 1, tzinfo=dt.timezone.utc).timestamp() * 1000)
HI = int(dt.datetime(2026, 12, 28, tzinfo=dt.timezone.utc).timestamp() * 1000)
CORE = ["XAU_IB_frac75_tp2", "USTEC_IB_tuned", "BTC_ShockCont", "XAU_FlowFixed", "XAU_NR4_D1"]
SEL = CORE + ["XAU_UBS_ATR_robust"]


def stitched(m):
    # 2023-01-01..2026-12-28 metrics
    lo = int(dt.datetime(2023, 1, 1, tzinfo=dt.timezone.utc).timestamp() * 1000)
    return P.fixed_metrics([t for t in m if t["entry_ts"] >= lo], span_days=(HI - lo) / 86400000.0)


def fmt_fm(name, fm):
    ys = " ".join(f"{y}:{fm['years'].get(y,{}).get('net',0.0):+.0f}" for y in P.YEARS)
    return (f"{name:28s} n={fm['n']:4d} Net={fm['net']:+7.1f} Ann={fm['ann']:+6.1f} DD={fm['dd']:5.1f} "
            f"Cal={fm['cal']:4.2f} tpd={fm['tpd']:.2f} PosM={fm['posm']:.0f}% WstM={fm['worstm']:+.1f} CL={fm['cl']:2d} "
            f"PosQ={fm['quarters_pos']}/{fm['quarters_n']} | {ys}")


def main():
    with open(os.path.join(DATA5, "portfolio_sync.pkl"), "rb") as f:
        D = pickle.load(f)
    comp = D["comp"]
    out = []
    # rebuild selected portfolio base + stress with same causal weights
    st = {n: comp[n]["trades"] for n in SEL}
    wt, _ = P.causal_weight_table(st, LO, HI, method="vol", look=180, clip=(0.25, 1.5))
    base = P.simulate_portfolio(st, LO, HI, cap=3.0, method="vol", look=180, clip=(0.25, 1.5),
                                cap_mode="skip", weights_table=wt)
    stress = {}
    for mult in (1.5, 2.0):
        sst = {n: comp[n]["stress"][mult] for n in SEL}
        stress[mult] = P.simulate_portfolio(sst, LO, HI, cap=3.0, method="vol", look=180, clip=(0.25, 1.5),
                                            cap_mode="skip", weights_table=wt)
    out.append("== SELECTED PORTFOLIO: RP6 invVol(look180,clip.25-1.5) + global concurrent risk cap 3.0R (skip if full) ==")
    out.append(P.fmt_portfolio("BASE", base))
    out.append("  " + P.fmt_robust("BASE robust", base["executed"], capped=True))
    for mult in (1.5, 2.0):
        out.append(P.fmt_portfolio(f"STRESS {mult}x", stress[mult]))
    out.append("-- segments base --")
    for k, (a, b) in P.SPLIT_MS.items():
        sub = [t for t in base["executed"] if a <= t["entry_ts"] <= b]
        fm = P.fixed_metrics(sub, (b - a) / 86400000.0)
        out.append(f"  {k}: n={fm['n']} Net={fm['net']:+.1f} PF={P._pf([x['R'] for x in sub]):.2f} DD={fm['dd']:.1f}")
    fm23 = stitched(base["executed"])
    out.append("  " + fmt_fm("STITCHED 2023-26", fm23))
    out.append("-- component contribution (executed weighted R) --")
    for n in SEL:
        sub = [t for t in base["executed"] if t["strategy"] == n]
        sub_s = {m: [t for t in stress[m]["executed"] if t["strategy"] == n] for m in (1.5, 2.0)}
        allc = [t for t in comp[n]["trades"]]
        taken = len(sub); alln = len(allc)
        avg_size = float(np.mean([t["size"] for t in sub])) if sub else 0.0
        out.append(f"  {n:22s} cand={alln:4d} taken={taken:4d} avgSize={avg_size:.2f} baseR={sum(t['R'] for t in sub):+7.1f} "
                   f"s15R={sum(t['R'] for t in sub_s[1.5]):+7.1f} s20R={sum(t['R'] for t in sub_s[2.0]):+7.1f}")
    out.append("-- stress segments --")
    for mult in (1.5, 2.0):
        seg = {}
        for k, (a, b) in P.SPLIT_MS.items():
            sub = [t for t in stress[mult]["executed"] if a <= t["entry_ts"] <= b]
            seg[k] = f"{sum(x['R'] for x in sub):+.1f}/{P._pf([x['R'] for x in sub]):.2f}"
        out.append(f"  {mult}x IS/VAL/OOS: {seg}")

    # standalone robust UBS
    out.append("\n== STANDALONE XAU UBS ATR-robust (cfg sl.25 tp.20 trail.06 gap.50, gate ATR>=250d median) ==")
    trr = comp["XAU_UBS_ATR_robust"]["trades"]
    out.append("  " + P.fmt_robust("UBSrob base", trr, capped=False))
    for mult in (1.5, 2.0):
        tk = comp["XAU_UBS_ATR_robust"]["stress"][mult]
        out.append(f"  STRESS {mult}x: " + P.fmt_robust("UBSrob", tk, capped=False))
    seg = P.segment_stats(trr)
    out.append(f"  segments: {seg}")
    out.append("  " + fmt_fm("STITCHED 2023-26 UBSrob", stitched(trr)))
    # plateau from extended grid pickle
    with open(os.path.join(DATA5, "ubs_atr_gate_ext.pkl"), "rb") as f:
        G = pickle.load(f)
    rows = G["rows"]
    n66 = sum(1 for r in rows if r["npos"] == 6 and r["net"] > 0)
    loc = [r for r in rows if r["cfg"][0] in (0.18, 0.25) and r["cfg"][1] in (0.20, 0.35)
           and r["cfg"][2] in (0.04, 0.06) and r["cfg"][4] in (0.30, 0.50)]
    loc_pos = sum(1 for r in loc if r["npos"] == 6 and r["net"] > 0)
    out.append(f"  plateau: extended grid 6/6-positive {n66}/{len(rows)}; local neighbourhood (sl .18/.25, tp .20/.35, trail .04/.06, gap .30/.50): {loc_pos}/{len(loc)} 6/6-positive")
    # selection-on-2021-24 check (no use of 2025-26 for choice)
    def is24(r):
        return sum(r["yrs"].get(y, 0.0) for y in (2021, 2022, 2023, 2024))
    best_is = max(rows, key=lambda r: is24(r))
    oos = sum(best_is["yrs"].get(y, 0.0) for y in (2025, 2026))
    out.append(f"  IS-2021-24 selected best cfg={tuple(round(x,2) for x in best_is['cfg'])}: IS4y={is24(best_is):+.1f} OOS25-26={oos:+.1f} (base)")
    # final data save
    txt = "\n".join(out) + "\n"
    open(os.path.join(RES, "final_portfolio.txt"), "w", encoding="utf-8").write(txt)
    print(txt)
    with open(os.path.join(DATA5, "final_portfolio.pkl"), "wb") as f:
        pickle.dump(dict(base=base, stress=stress, comp=comp, sel=SEL, lo=LO, hi=HI, weights=wt), f)


if __name__ == "__main__":
    main()
