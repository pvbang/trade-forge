"""Pillar 4 evaluation: winner pyramiding / split entry / partial scale-out on Phase 4 candidate signal events."""
import os, sys, datetime as dt
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p4lib import L, DAY, HOUR, M5, COST, fmt_p4, metrics_p4, drop_top5
from p4_pyramid import simulate_managed
from p3_events import mk_ev, sim
from p4_orb import orb_events, atr_map, htf_arrays
from p4lib import load_m5

RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")


def flow_fixed_events():
    from p3_flow_roll import ctx
    from p3_flow_ic import derived
    sym = "XAUUSD"
    micro, m5, F = ctx(sym)
    mm = micro[(micro["ts"] % L.DAY) == 4 * 3600000].sort_values("ts").reset_index(drop=True)
    Fd = derived(mm); tsm = mm["ts"].to_numpy().astype(np.int64)
    wd = np.array([dt.datetime.fromtimestamp(int(t) / 1000, dt.timezone.utc).weekday() for t in tsm])
    m = np.isin(wd, [0, 1, 2, 3]) & (Fd["quote_n"] >= 0.013) & (Fd["w_imb"] >= 0.04) & np.isfinite(Fd["quote_n"]) & np.isfinite(Fd["w_imb"])
    idx = np.flatnonzero(m)
    et = tsm[idx] + L.M5; d1 = F["d1"]; atr1 = F["atr"]; d1c = d1["ts"] + L.DAY
    k = np.searchsorted(d1c, et, side="right") - 1
    atrd1 = atr1[np.clip(k, 0, len(atr1) - 1)]
    j = np.searchsorted(m5["ts"], et - L.M5, side="left")
    ok = (j < len(m5["ts"])) & np.isfinite(atrd1) & (atrd1 > 0)
    et, atrd1, j = et[ok], atrd1[ok], j[ok]
    ref = m5["c"][j]; sl = ref - atrd1
    return mk_ev(et, 1, sl, tp=0.0, exit_ts=et + 24 * L.HOUR, max_hold_ms=np.full(len(et), 26 * L.HOUR, dtype=np.int64), ref=ref)


def nr4_events():
    from p3_nr4_deep import prep, events
    F = prep("XAUUSD")
    return events(F, nr=4, trend_win=200, sl_mult=1.5, tp_r=0.0, hold_days=3, direction="long")


def ib_events(sym, sl_mode, sl_frac, tp_r, trend="with"):
    m5 = load_m5(sym); atr = atr_map(m5, 15, 14); h4t = htf_arrays(m5, sym, 240)[0]
    return orb_events(m5, sym, anchor=(9, 30), or_bars=12, offset_atr=0.05, sl_mode=sl_mode, sl_atr=0.0,
                      sl_frac=sl_frac, tp_r=tp_r, expire_bars=36, exit_mode="ny_close", trend_mode=trend,
                      direction="both", atr=atr, h4trend=h4t)


def qn_events(kind):
    import p4_qn_engines as Q
    m5 = load_m5("XAUUSD")
    if kind == "trend":
        return Q.trend_events(m5, "XAUUSD")
    if kind == "meanrev":
        return Q.meanrev_events(m5, "XAUUSD")
    if kind == "orb13":
        return Q.orb_events(m5, "XAUUSD")


def run_case(name, sym, ev, variants):
    out = []
    for label, kw in variants:
        tr = simulate_managed(ev, sym, **kw)
        # note: original events may include trail via simlib; managed baseline ignores trail
        k5, net5, pf5 = drop_top5(tr)
        line = f"{name:26s} {label:22s} " + fmt_p4("", tr)
        out.append(line + f" | drop5={net5:+.1f}R PF={pf5:.2f}")
        print(out[-1], flush=True)
    return out


def main():
    variants = [
        ("base", dict()),
        ("pyr 1R/2R s.5/.5", dict(add1=1.0, add2=2.0, size2=0.5, size3=0.5)),
        ("pyr .75/1.5 s.5/.5", dict(add1=0.75, add2=1.5, size2=0.5, size3=0.5)),
        ("pyr 1R/2R s.75/.5", dict(add1=1.0, add2=2.0, size2=0.75, size3=0.5)),
        ("partial .5@1R", dict(partial_frac=0.5, partial_r=1.0)),
        ("split .4@.5R", dict(split_on=True, split_frac=0.4, split_off_r=0.5, split_valid_ms=4 * HOUR)),
    ]
    out = []
    out += run_case("FlowDaily fixed XAU", "XAUUSD", flow_fixed_events(), variants)
    out += run_case("NR4 D1 gold", "XAUUSD", nr4_events(), variants)
    out += run_case("XAU IB mid tp3", "XAUUSD", ib_events("XAUUSD", "mid", 1.0, 3.0), variants)
    out += run_case("XAU IB frac.75 tp2", "XAUUSD", ib_events("XAUUSD", "frac", 0.75, 2.0), variants)
    out += run_case("USTEC IB frac.75 tp2", "USTEC", ib_events("USTEC", "frac", 0.75, 2.0), variants)
    out += run_case("QN TrendPullback", "XAUUSD", qn_events("trend"), variants)
    out += run_case("QN MeanRev", "XAUUSD", qn_events("meanrev"), variants)
    open(os.path.join(RES, "pyramid_eval.txt"), "w", encoding="utf-8").write("\n".join(out) + "\n")


if __name__ == "__main__":
    main()
