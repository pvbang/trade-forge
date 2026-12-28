"""Pillar 2 grid: NYSE cash-open IB breakout (indices + gold/silver) tick-exact, plus COMEX open ORB for metals."""
import os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p4lib import L, DAY, HOUR, M5, load_m5, COST, sim_p4, metrics_p4, fmt_p4, drop_top5
from p4_orb import orb_events, atr_map, htf_arrays

RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")


def has(sym):
    return any(os.path.exists(os.path.join(L.DATA, b, sym, "M5.parquet")) for b in ("bars", "bars_ext"))


def main():
    out = []
    syms = [s for s in ["USTEC", "US30", "US500", "XAUUSD", "XAGUSD"] if has(s)]
    for sym in syms:
        m5 = load_m5(sym)
        atr = atr_map(m5, 15, 14)
        h4t = htf_arrays(m5, sym, 240)[0]
        configs = [
            # sl_mode, sl_atr, sl_frac, tp_r, trend, direction, exit_mode, expire
            ("opp", 0.3, 1.0, 3.0, "none", "both"),   # NY-ORE-like baseline
            ("mid", 0.0, 1.0, 2.0, "none", "both"),
            ("mid", 0.0, 1.0, 3.0, "none", "both"),
            ("mid", 0.0, 1.0, 2.0, "with", "both"),
            ("mid", 0.0, 1.0, 3.0, "with", "both"),
            ("frac", 0.0, 1.0, 1.5, "none", "both"),
            ("frac", 0.0, 1.0, 2.0, "none", "both"),
            ("frac", 0.0, 1.0, 1.5, "with", "both"),
            ("frac", 0.0, 1.0, 2.0, "with", "both"),
            ("atr", 0.5, 1.0, 2.0, "none", "both"),
            ("atr", 0.5, 1.0, 3.0, "none", "both"),
            ("atr", 1.0, 1.0, 2.0, "with", "both"),
            ("atr", 1.0, 1.0, 3.0, "with", "both"),
            ("frac", 0.0, 0.75, 2.0, "none", "both"),
            ("frac", 0.0, 0.75, 2.0, "with", "both"),
            ("frac", 0.0, 1.0, 2.0, "none", "long"),
            ("frac", 0.0, 1.0, 2.0, "with", "long"),
        ]
        for sl_mode, sl_atr, sl_frac, tp_r, trend, direction in configs:
            ev = orb_events(m5, sym, anchor=(9, 30), or_bars=12, offset_atr=0.05, sl_mode=sl_mode, sl_atr=sl_atr,
                            sl_frac=sl_frac, tp_r=tp_r, expire_bars=36, exit_mode="ny_close", trend_mode=trend,
                            direction=direction, atr=atr, h4trend=h4t)
            tr = sim_p4(ev, sym) if ev is not None else []
            if not tr: continue
            out.append(f"{sym} IB sl={sl_mode}{sl_atr} fr={sl_frac} tp={tp_r} tr={trend} dir={direction} " + fmt_p4("", tr))
        print(f"done {sym}", flush=True)
    # COMEX gold open (08:20 NY) ORB on XAU/XAG
    for sym in [s for s in ["XAUUSD", "XAGUSD"] if has(s)]:
        m5 = load_m5(sym); atr = atr_map(m5, 15, 14); h4t = htf_arrays(m5, sym, 240)[0]
        for sl_mode, sl_atr, tp_r, trend, anchor in [
            ("frac", 0.0, 2.0, "none", (8, 20)), ("frac", 0.0, 2.0, "with", (8, 20)),
            ("atr", 0.5, 2.0, "none", (8, 20)), ("atr", 0.5, 3.0, "with", (8, 20)),
            ("frac", 0.0, 2.0, "none", (8, 0)), ("frac", 0.0, 2.0, "with", (8, 0)),
        ]:
            for exit_mode, ex_hour in (("ny_close", 16), ("utc_hour", 21)):
                ev = orb_events(m5, sym, anchor=anchor, or_bars=12, offset_atr=0.05, sl_mode=sl_mode, sl_atr=sl_atr,
                                sl_frac=1.0, tp_r=tp_r, expire_bars=36, exit_mode=exit_mode, exit_utc_hour=ex_hour,
                                exit_ny=(16, 0), trend_mode=trend, direction="both", atr=atr, h4trend=h4t)
                tr = sim_p4(ev, sym) if ev is not None else []
                if not tr: continue
                out.append(f"{sym} {anchor} sl={sl_mode}{sl_atr} tp={tp_r} tr={trend} ex={exit_mode}{ex_hour} " + fmt_p4("", tr))
        print(f"done COMEX {sym}", flush=True)
    open(os.path.join(RES, "index_orb.txt"), "w", encoding="utf-8").write("\n".join(out) + "\n")
    print("saved", len(out))


if __name__ == "__main__":
    main()
