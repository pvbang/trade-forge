"""IS/VAL/OOS refinement grid for NY IB breakout on USTEC (and light IB check on US500/USDJPY/EURUSD)."""
import os, sys, pickle, time
from concurrent.futures import ProcessPoolExecutor, as_completed
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "phase4", "scripts"))
from p4lib import load_m5, COST, sim_p4, metrics_p4
from p4_orb import orb_events, atr_map, htf_arrays
import p5lib as P

RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")
DATA5 = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "data", "phase5")


def stress_c(sym, mult):
    base = COST[sym]; c = dict(base)
    for k in ("slip_entry", "slip_exit", "comm_round_turn", "swap_night"):
        c[k] = base[k] * mult
    c["extra_spread"] = (mult - 1.0) * base.get("stress_spread", 0.0)
    return c


def build_ev(sym, cfg):
    m5 = load_m5(sym)
    atr = atr_map(m5, 15, 14)
    h4t = htf_arrays(m5, sym, 240)[0] if cfg["trend"] != "none" else None
    return orb_events(m5, sym, anchor=(9, 30), or_bars=12, offset_atr=cfg.get("offset", 0.05),
                      sl_mode="frac", sl_frac=cfg["sl_frac"], tp_r=cfg["tp_r"], expire_bars=cfg.get("expire", 36),
                      exit_mode="ny_close", trend_mode=cfg["trend"], direction=cfg.get("direction", "both"),
                      atr=atr, h4trend=h4t)


def eval_one(args):
    sym, cfg, stress_mult = args
    ev = build_ev(sym, cfg)
    tr = sim_p4(ev, sym) if ev is not None else []
    out = dict(sym=sym, cfg=cfg, n=len(tr), net=sum(t["R"] for t in tr),
               seg=P.segment_stats(tr), trades=None)
    rs = P.robust_stats(tr, capped=True)
    out["rs"] = {k: rs.get(k) for k in ("max_single_share", "winsor99_net", "winsor99_pf", "drop_top1pct_net",
                                          "drop_top1pct_pf", "drop_top5trades_net", "ci_lo", "ci_hi",
                                          "pos_years", "n_years", "pos_quarters", "n_quarters", "pf")}
    if stress_mult:
        trs = sim_p4(ev, sym, cost=stress_c(sym, stress_mult)) if ev is not None else []
        s = P.robust_stats(trs, capped=True)
        out["stress"] = dict(mult=stress_mult, net=s["net"], pf=s["pf"], dd=s["fm"]["dd"])
    out["trades"] = tr
    return out


def run_grid(sym, cfgs, workers=8, tag="ib_grid", stress_top=2):
    t0 = time.time()
    res = []
    with ProcessPoolExecutor(max_workers=workers) as ex:
        futs = [ex.submit(eval_one, (sym, c, 0.0)) for c in cfgs]
        for f in as_completed(futs):
            r = f.result(); res.append(r)
    # sort: prefer all-period net, but record segments
    res.sort(key=lambda r: -r["net"])
    lines = [f"== {sym} IB refinement grid ({len(cfgs)} configs, tick-exact, base cost) =="]
    for r in res:
        c = r["cfg"]; seg = r["seg"]; rs = r["rs"]
        lines.append(f"sl{c['sl_frac']} tp{c['tp_r']} tr={c['trend']} dir={c.get('direction','both')} off={c.get('offset',0.05)} exp={c.get('expire',36)} "
                     f"n={r['n']:4d} net={r['net']:+7.1f} seg[IS {seg['IS']['net']:+.1f}/{seg['IS']['pf']:.2f} VAL {seg['VAL']['net']:+.1f}/{seg['VAL']['pf']:.2f} OOS {seg['OOS']['net']:+.1f}/{seg['OOS']['pf']:.2f}] "
                     f"sh={100*rs['max_single_share']:.1f}% w99={rs['winsor99_net']:+.0f} d1={rs['drop_top1pct_net']:+.0f} ci[{rs['ci_lo']:+.3f},{rs['ci_hi']:+.3f}] Q{rs['pos_quarters']}/{rs['n_quarters']} Y{rs['pos_years']}/{rs['n_years']}")
    # stress top few with full stress stats
    lines.append("-- stress wrappers on top candidates --")
    for r in res[:6]:
        for mult in (1.5, 2.0):
            ev = build_ev(sym, r["cfg"])
            trs = sim_p4(ev, sym, cost=stress_c(sym, mult)) if ev is not None else []
            fs = P.fixed_metrics(trs); s = P.robust_stats(trs, capped=True)
            lines.append(f"  STRESS {mult}x {r['cfg']}: n={len(trs)} Net={s['net']:+.1f} PF={s['pf']:.2f} DD={fs['dd']:.1f} seg[IS {P.segment_stats(trs)['IS']['net']:+.1f} VAL {P.segment_stats(trs)['VAL']['net']:+.1f} OOS {P.segment_stats(trs)['OOS']['net']:+.1f}]")
    txt = "\n".join(lines) + "\n"
    fn = os.path.join(RES, f"refine_{tag}_{sym}.txt")
    open(fn, "w", encoding="utf-8").write(txt)
    print(txt, flush=True)
    with open(os.path.join(DATA5, f"refine_{tag}_{sym}.pkl"), "wb") as f:
        pickle.dump(res, f)
    print(f"[{sym} grid done {time.time()-t0:.0f}s]", flush=True)
    return res


def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else "ustec"
    if mode == "ustec":
        cfgs = []
        for sl in (0.5, 0.75, 1.0, 1.25):
            for tp in (1.5, 2.0, 2.5, 3.0):
                for tr in ("with", "none"):
                    cfgs.append(dict(sl_frac=sl, tp_r=tp, trend=tr, direction="both"))
        # light IS direction/session variations
        for sl, tp, tr, d, off, exp in [(0.75, 1.5, "with", "long", 0.05, 36), (1.0, 1.5, "with", "long", 0.05, 36),
                                        (0.75, 2.0, "with", "long", 0.05, 36), (1.0, 2.0, "with", "long", 0.05, 36),
                                        (0.75, 1.5, "with", "both", 0.0, 24), (1.0, 1.5, "with", "both", 0.0, 24),
                                        (0.75, 1.5, "with", "both", 0.1, 48), (1.0, 1.5, "with", "both", 0.1, 48)]:
            cfgs.append(dict(sl_frac=sl, tp_r=tp, trend=tr, direction=d, offset=off, expire=exp))
        run_grid("USTEC", cfgs, workers=8, tag="ib_ustec")
    elif mode == "others":
        cfgs = [dict(sl_frac=sl, tp_r=tp, trend=tr, direction="both") for sl in (0.75, 1.0) for tp in (1.5, 2.0, 3.0) for tr in ("with", "none")]
        for sym in ("US500", "USDJPY", "EURUSD"):
            run_grid(sym, cfgs, workers=8, tag="ib_others")


if __name__ == "__main__":
    main()
