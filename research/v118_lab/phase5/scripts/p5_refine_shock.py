"""Refinement grid for BTC post-shock continuation: tick-speed threshold, shock size, delay, offset, TP."""
import os, sys, pickle, time
from concurrent.futures import ProcessPoolExecutor, as_completed
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "phase4", "scripts"))
from p4lib import load_m5, COST, sim_p4
from p4_shock_strat import build_events
import p5lib as P

RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")
DATA5 = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "data", "phase5")


def stress_c(sym, mult):
    base = COST[sym]; c = dict(base)
    for k in ("slip_entry", "slip_exit", "comm_round_turn", "swap_night"):
        c[k] = base[k] * mult
    c["extra_spread"] = (mult - 1.0) * base.get("stress_spread", 0.0)
    return c


def build_ev(cfg):
    m5 = load_m5("BTCUSD")
    return build_events(m5, k=cfg["k"], tickr_min=cfg["tickr"], mode="cont", delay_min=cfg["delay"],
                        window_min=cfg.get("window", 180), hold_min=cfg.get("hold", 240),
                        off_atr=cfg["off"], sl_mode="shock", tp_r=cfg["tp"])


def eval_one(args):
    cfg, mult = args
    ev = build_ev(cfg)
    tr = sim_p4(ev, "BTCUSD") if ev is not None else []
    if mult:
        tr = sim_p4(ev, "BTCUSD", cost=stress_c("BTCUSD", mult)) if ev is not None else []
    rs = P.robust_stats(tr, capped=True)
    return dict(cfg=cfg, mult=mult, n=len(tr), net=sum(t["R"] for t in tr),
                seg=P.segment_stats(tr), rs={k: rs.get(k) for k in ("max_single_share", "winsor99_net", "winsor99_pf",
                                   "drop_top1pct_net", "drop_top1pct_pf", "drop_top5trades_net", "ci_lo", "ci_hi",
                                   "pos_years", "n_years", "pos_quarters", "n_quarters", "pf", "fm")},
                trades=tr)


def main():
    t0 = time.time()
    cfgs = []
    for k in (2.2, 2.5, 3.0):
        for tickr in (2.0, 2.5, 3.0):
            for tp in (1.5, 2.0, 2.5, 3.0):
                cfgs.append(dict(k=k, tickr=tickr, delay=15, off=0.1, tp=tp))
    # delay/offset variations on promising base grid subset
    for k in (2.5, 3.0):
        for tickr in (2.0, 3.0):
            for delay, off in ((15, 0.05), (30, 0.1), (15, 0.15), (30, 0.05)):
                cfgs.append(dict(k=k, tickr=tickr, delay=delay, off=off, tp=2.0))
    res = []
    with ProcessPoolExecutor(max_workers=8) as ex:
        futs = [ex.submit(eval_one, (c, 0.0)) for c in cfgs]
        for f in as_completed(futs):
            res.append(f.result())
    res.sort(key=lambda r: -r["net"])
    lines = [f"== BTC shock continuation refinement ({len(cfgs)} configs, tick-exact) =="]
    for r in res:
        c = r["cfg"]; seg = r["seg"]; rs = r["rs"]
        lines.append(f"k={c['k']} tr={c['tickr']} d={c['delay']} off={c['off']} tp={c['tp']} n={r['n']:4d} net={r['net']:+7.1f} "
                     f"seg[IS {seg['IS']['net']:+.1f}/{seg['IS']['pf']:.2f} VAL {seg['VAL']['net']:+.1f}/{seg['VAL']['pf']:.2f} OOS {seg['OOS']['net']:+.1f}/{seg['OOS']['pf']:.2f}] "
                     f"PF={rs['pf']:.2f} sh={100*rs['max_single_share']:.1f}% w99={rs['winsor99_net']:+.0f} d1={rs['drop_top1pct_net']:+.0f} "
                     f"CI[{rs['ci_lo']:+.3f},{rs['ci_hi']:+.3f}] Q{rs['pos_quarters']}/{rs['n_quarters']} Y{rs['pos_years']}/{rs['n_years']}")
    lines.append("-- top stress --")
    for r in res[:8]:
        for mult in (1.5, 2.0):
            sr = eval_one((r["cfg"], mult))
            lines.append(f"  STRESS {mult}x {r['cfg']}: n={sr['n']} Net={sr['net']:+.1f} PF={sr['rs']['pf']:.2f} "
                         f"seg[IS {sr['seg']['IS']['net']:+.1f} VAL {sr['seg']['VAL']['net']:+.1f} OOS {sr['seg']['OOS']['net']:+.1f}]")
    txt = "\n".join(lines) + "\n"
    open(os.path.join(RES, "refine_btc_shock.txt"), "w", encoding="utf-8").write(txt)
    print(txt, flush=True)
    with open(os.path.join(DATA5, "refine_btc_shock.pkl"), "wb") as f:
        pickle.dump(res, f)
    print(f"total {time.time()-t0:.0f}s")


if __name__ == "__main__":
    main()
