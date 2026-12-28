"""Extended ATR-UBS search under causal volatility-regime gate (ATR_D1 >= trailing 250d median),
wider SL/TP/trail/gap grid + stress 1.5x/2x on finalists."""
import os, sys, pickle, time
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "phase4", "scripts"))
from p4lib import metrics_p4
import p5_ubs_atr as A
import p5lib as P
import p4_validate as V

RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")
DATA5 = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "data", "phase5")


def main():
    t0 = time.time()
    grid = []
    for sl in (0.08, 0.12, 0.18, 0.25):
        for tp in (0.20, 0.35, 0.55):
            for tr in (0.02, 0.04, 0.06):
                for gap in (0.20, 0.30, 0.50):
                    grid.append((sl, tp, tr, tr, gap))
    trs = A.run_configs("XAUUSD", grid, min_ratio=1.0, verbose=True)
    rows = []
    for i, tr in enumerate(trs):
        m = metrics_p4(tr); net = sum(t["R"] for t in tr); dd = m["maxdd_r"]
        yrs = {y: m["years"].get(y, {}).get("net_r", 0.0) for y in range(2021, 2027)}
        npos = sum(v > 0 for v in yrs.values())
        rows.append(dict(i=i, cfg=grid[i], n=len(tr), net=net, dd=dd, cal=(net / 6) / dd if dd > 0 else 0,
                         npos=npos, yrs=yrs, trades=tr))
    rows.sort(key=lambda r: -r["net"])
    out = [f"== XAU ATR-UBS gate min_ratio=1.0 extended grid ({len(grid)} configs) =="]
    for r in rows[:40]:
        out.append(f"{A.cfg_label(r['cfg']):32s} n={r['n']:4d} net={r['net']:+7.1f} Ann={r['net']/6:+6.1f} DD={r['dd']:6.1f} "
                   f"Cal={r['cal']:4.2f} PosY={r['npos']}/6 | " + " ".join(f"{y}:{r['yrs'][y]:+.0f}" for y in range(2021, 2027)))
    # candidates: all 6 years positive and net>0, sorted by Cal with minimum n; take top 6 + highest net
    cand = [r for r in rows if r["npos"] == 6 and r["net"] > 0]
    out.append(f"-- 6/6-positive-year configs: {len(cand)}/{len(grid)} --")
    sel = []
    for r in sorted(cand, key=lambda x: -x["cal"]):
        if all(r["cfg"] != x["cfg"] for x in sel) and len(sel) < 6:
            sel.append(r)
    for r in rows[:4]:
        if all(r["cfg"] != x["cfg"] for x in sel):
            sel.append(r)
    # dedupe by neighborhoods: also include best net among 6/6
    if cand:
        bn = sorted(cand, key=lambda x: -x["net"])[0]
        if all(bn["cfg"] != x["cfg"] for x in sel):
            sel.append(bn)
    out.append("-- stress on finalists --")
    for r in sel:
        line = (f"{A.cfg_label(r['cfg'])} base n={r['n']} net={r['net']:+.1f} DD={r['dd']:.1f} Cal={r['cal']:.2f} PosY={r['npos']}/6")
        out.append(line); print(line, flush=True)
        for mult in (1.5, 2.0):
            tk = A.run_configs("XAUUSD", [r["cfg"]], cost=V.stress_c("XAUUSD", mult), min_ratio=1.0, verbose=False)[0]
            R = np.array([t["R"] for t in tk]) if tk else np.zeros(0)
            pf = R[R > 0].sum() / max(-R[R <= 0].sum(), 1e-9) if len(R) else 0
            m = metrics_p4(tk); yrs = {y: m["years"].get(y, {}).get("net_r", 0.0) for y in range(2021, 2027)}
            nl = (f"  STRESS {mult}x n={len(tk)} net={R.sum():+.1f} PF={pf:.2f} DD={m['maxdd_r']:.1f} | " +
                  " ".join(f"{y}:{yrs[y]:+.0f}" for y in range(2021, 2027)))
            out.append(nl); print(nl, flush=True)
    txt = "\n".join(out) + "\n"
    open(os.path.join(RES, "ubs_atr_gate_ext.txt"), "w", encoding="utf-8").write(txt)
    with open(os.path.join(DATA5, "ubs_atr_gate_ext.pkl"), "wb") as f:
        pickle.dump(dict(grid=grid, rows=rows), f)
    print(f"total {time.time()-t0:.0f}s")


if __name__ == "__main__":
    main()
