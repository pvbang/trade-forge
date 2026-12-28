"""Synchronous multi-strategy / multi-asset portfolio simulator: concurrency caps, daily correlation, stitched WFO."""
import os, sys, pickle, datetime as dt
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import p3lib as L
from p3_events import folds, fmt_stats
from simlib import metrics
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "data", "phase3"); RES = os.path.join(ROOT, "phase3", "results")
DAY = 86400000


def run_portfolio(comps, names, max_per_symbol=1, max_total=None, multiply=None, days=2189):
    trades = []
    for nm in names:
        for t in comps[nm]:
            tt = dict(t); tt["strategy"] = nm
            if multiply and nm in multiply: tt["R"] = tt["R"] * multiply[nm]
            trades.append(tt)
    trades.sort(key=lambda t: (t["entry_ts"], t["strategy"]))
    active = []  # (exit_ts, symbol, strategy)
    kept = []
    for t in trades:
        now = t["entry_ts"]
        active = [a for a in active if a[0] > now]
        if max_per_symbol is not None:
            k = sum(1 for a in active if a[1] == t["symbol"])
            if k >= max_per_symbol: continue
        if max_total is not None and len(active) >= max_total: continue
        active.append((t["exit_ts"], t["symbol"], t["strategy"]))
        kept.append(t)
    return kept


def pf_of(tr):
    if not tr: return 0.0
    R = np.array([t["R"] for t in tr]); w = R[R > 0]; l = R[R <= 0]
    return float(w.sum() / max(-l.sum(), 1e-9))


def yr_net(tr):
    R = np.array([t["R"] for t in tr]); y = np.array([dt.datetime.fromtimestamp(t["entry_ts"] / 1000, dt.timezone.utc).year for t in tr])
    return {yy: round(float(R[y == yy].sum()), 1) for yy in range(2021, 2027)}


def report(name, tr, days=2189):
    m = metrics(tr)
    return (f"{name:42s} n={m['n']:4d} WR={100*m['wr']:5.1f}% PF={m['pf']:4.2f} expR={m['exp_r']:+.3f} netR={m['net_r']:+7.1f} "
            f"mddR={m['max_dd_r']:5.1f} mdd%={m['max_dd_pct']:4.1f} CL={m['max_cl']:2d} tpd={m['n']/days:.2f} yrs={yr_net(tr)}")


def daily_pnl(tr):
    out = {}
    for t in tr:
        d = dt.datetime.fromtimestamp(t["exit_ts"] / 1000, dt.timezone.utc).strftime("%Y-%m-%d")
        out[d] = out.get(d, 0.0) + t["R"]
    return out


def main():
    comps = pickle.load(open(os.path.join(OUT, "components.pkl"), "rb"))
    out = []
    combos = {
        "P1_H04+NYORE": (["XAU_H04_flow", "NY_ORE"], None, None),
        "P2_gold_flow4": (["XAU_H04_flow", "XAU_H00_skew", "XAU_H16_skew", "XAU_H20_skew"], None, None),
        "P3_all8": (["XAU_H04_flow", "XAU_H00_skew", "XAU_H16_skew", "XAU_H20_skew", "NY_ORE", "US500_H16_disp", "USDJPY_H16_disp", "EURUSD_H20_rimb"], None, None),
        "P4_core": (["XAU_H04_flow", "NY_ORE", "USDJPY_H16_disp", "EURUSD_H20_rimb", "US500_H16_disp"], None, None),
        "P5_gold_all+NYORE": (["XAU_H04_flow", "XAU_H00_skew", "XAU_H16_skew", "XAU_H20_skew", "NY_ORE"], None, None),
    }
    out.append("=== Portfolio variants (all trades, per-symbol max 1 concurrent, no total cap) ===")
    results = {}
    for nm, (names, mps, mt) in combos.items():
        tr = run_portfolio(comps, names, max_per_symbol=mps, max_total=mt)
        results[nm] = tr
        out.append(report(nm, tr))
    out.append("\n=== Stitched WFO OOS 2023-01-01 .. 2026-12-31 (causal rolling percentile; folds 2023H1..2026H2) ===")
    for nm, tr in results.items():
        st = [t for t in tr if t["entry_ts"] >= int(dt.datetime(2023, 1, 1, tzinfo=dt.timezone.utc).timestamp() * 1000)]
        out.append(report("STITCH " + nm, st, days=1461))
        fstr = []
        for lo, hi, lab in folds():
            sub = [t for t in st if lo <= t["entry_ts"] < hi]
            fstr.append(f"{lab}:{pf_of(sub):.2f}/{sum(t['R'] for t in sub):+.1f}({len(sub)})")
        out.append("   folds: " + " ".join(fstr))
    # concurrency cap test on P3_all8 & P4_core
    out.append("\n=== Concurrency caps (max_total open positions) ===")
    for nm in ("P3_all8", "P4_core", "P5_gold_all+NYORE"):
        names = combos[nm][0]
        for cap in (1, 2, 3, None):
            tr = run_portfolio(comps, names, max_per_symbol=1, max_total=cap)
            out.append(report(f"{nm} cap{cap}", tr))
    # daily PnL correlation matrix among components (2021-2026)
    out.append("\n=== Daily realized PnL correlation (exit-day, 2021-2026) ===")
    names = list(comps.keys())
    dms = {nm: daily_pnl(comps[nm]) for nm in names}
    alldays = sorted(set().union(*[set(d.keys()) for d in dms.values()]))
    M = np.array([[dms[nm].get(d, 0.0) for d in alldays] for nm in names])
    C = np.corrcoef(M)
    hdr = "            " + " ".join(f"{nm[:9]:>9s}" for nm in names)
    out.append(hdr)
    for i, nm in enumerate(names):
        out.append(f"{nm[:11]:11s} " + " ".join(f"{C[i, j]:+9.2f}" for j in range(len(names))))
    # same-symbol correlation / overlap
    out.append("\n=== Total-pairwise daily correlation (portfolio candidates) ===")
    for nm in ("P1_H04+NYORE", "P2_gold_flow4", "P3_all8", "P4_core", "P5_gold_all+NYORE"):
        tr = results[nm]
        dd = daily_pnl(tr)
        days = sorted(dd)
        xs = np.array([dd[d] for d in days])
        out.append(f"{nm}: active_days={len(days)} daily_mean={xs.mean():+.3f} daily_std={xs.std():.3f} days/total={len(days)/2189:.2f}")
    txt = "\n".join(out)
    open(os.path.join(RES, "portfolio.txt"), "w", encoding="utf-8").write(txt)
    print(txt)


if __name__ == "__main__":
    main()
