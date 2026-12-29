"""Final validation of fixed-threshold XAUUSD H04 order-flow strategy (standalone candidate)."""
import os, sys, datetime as dt
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "scripts"))
import p3lib as L
from p3_fixed_thr import make_fixed
from p3_flow_roll import make
from p3_events import sim, fmt_stats, folds
from simlib import simulate_events, metrics
from p3_events import simulate_pair_safe as simulate_pair
import valid
RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")


def full_report(name, sym, ev, cost=None):
    c = dict(L.COST[sym]); 
    if cost: c.update(cost)
    tr = simulate_events(ev, sym, cost=c)
    out = [fmt_stats(name, tr, days=2189)]
    st = []
    for lo, hi, lab in folds(): st += [t for t in tr if lo <= t["entry_ts"] < hi]
    out.append("  STITCH " + fmt_stats("", st, days=1461, show_years=False))
    b = valid.split_bounds()
    for kk in ("IS", "VAL", "OOS"):
        out.append(f"  {kk} " + fmt_stats("", valid.trades_in(tr, *b[kk]), show_years=False))
    mo = valid.outlier_test(tr, 0.05)
    out.append(f"  OUTLIER5%wins: n={mo['n']} PF={mo['pf']:.2f} netR={mo['net_r']:+.1f} expR={mo['exp_r']:+.3f}")
    R = np.array([t["R"] for t in tr]); wins = np.sort(R[R > 0])[::-1]; k5 = max(1, int(np.ceil(len(R) * 0.05)))
    out.append(f"  top5%({k5}) wins sum={wins[:k5].sum():.1f} gross={wins.sum():.1f} share={100*wins[:k5].sum()/wins.sum():.1f}% avgwin={R[R>0].mean():+.2f} avgloss={R[R<=0].mean():+.2f}")
    for mult in (1.5, 2.0):
        c2 = dict(c)
        for key in ("slip_entry", "slip_exit", "comm_round_turn", "swap_night"): c2[key] *= mult
        c2["extra_spread"] = (mult - 1.0) * L.COST[sym]["stress_spread"]
        m = metrics(simulate_events(ev, sym, cost=c2))
        out.append(f"  STRESS {mult:.1f}x: PF={m['pf']:.2f} netR={m['net_r']:+.1f} expR={m['exp_r']:+.3f} WR={100*m['wr']:.1f}%")
    R0, R1 = simulate_pair(ev, sym, cost=L.COST[sym])
    rng = np.random.default_rng(20261228); n = len(R0); obs = float(R0.sum())
    mc = np.array([np.where(rng.random(n) < 0.5, R1, R0).sum() for _ in range(1000)])
    p = (np.sum(mc >= obs) + 1) / 1001.0
    out.append(f"  MC random side: obs={obs:+.1f} mean={mc.mean():+.1f} p={p:.4f}")
    end = valid.ms("2026-12-27") + 86400000
    for nm, dd in (("12M", 365), ("6M", 182)):
        sub = valid.trades_in(tr, end - dd * 86400000, end)
        out.append("  " + fmt_stats("RECENT " + nm, sub, days=dd, show_years=False))
    return tr, out


def main():
    sym = "XAUUSD"
    out = []
    variants = [
        ("FIXED quote>=0.013 & wimb>=0.04 SL1 TP0",
         lambda: make_fixed(sym, 4, ["quote_n", "w_imb"], 1, 0, 1.0, 0.0, 24), None),
    ]
    # manual builder for combo fixed
    def combo_fixed(thrq, thrw, tp_r=0.0, sl_mult=1.0):
        from p3_flow_roll import ctx
        from p3_flow_ic import derived
        micro, m5, F = ctx(sym)
        mm = micro[(micro["ts"] % L.DAY) == 4 * 3600000].sort_values("ts").reset_index(drop=True)
        Fd = derived(mm); tsm = mm["ts"].to_numpy().astype(np.int64)
        wd = np.array([dt.datetime.fromtimestamp(int(t) / 1000, dt.timezone.utc).weekday() for t in tsm])
        m = np.isin(wd, [0, 1, 2, 3]) & (Fd["quote_n"] >= thrq) & (Fd["w_imb"] >= thrw) & np.isfinite(Fd["quote_n"]) & np.isfinite(Fd["w_imb"])
        idx = np.flatnonzero(m)
        et = tsm[idx] + L.M5; d1 = F["d1"]; atr1 = F["atr"]; d1c = d1["ts"] + L.DAY
        k = np.searchsorted(d1c, et, side="right") - 1
        atrd1 = atr1[np.clip(k, 0, len(atr1) - 1)]
        j = np.searchsorted(m5["ts"], et - L.M5, side="left")
        ok = (j < len(m5["ts"])) & np.isfinite(atrd1) & (atrd1 > 0)
        et, atrd1, j = et[ok], atrd1[ok], j[ok]
        ref = m5["c"][j]; sl = ref - sl_mult * atrd1
        tp = ref + tp_r * atrd1 if tp_r > 0 else np.zeros(len(ref))
        from p3_events import mk_ev
        return mk_ev(et, 1, sl, tp=tp, exit_ts=et + 24 * L.HOUR, max_hold_ms=np.full(len(et), 26 * L.HOUR, dtype=np.int64), ref=ref)
    for label, ev in [
        ("FIXED q>=0.012 w>=0.04 SL1 TP0", combo_fixed(0.012, 0.04, 0.0)),
        ("FIXED q>=0.012 w>=0.04 SL1 TP1", combo_fixed(0.012, 0.04, 1.0)),
        ("FIXED q>=0.013 w>=0.04 SL1 TP0", combo_fixed(0.013, 0.04, 0.0)),
        ("FIXED q>=0.013 w>=0.04 SL1 TP1", combo_fixed(0.013, 0.04, 1.0)),
        ("FIXED q>=0.014 w>=0.04 SL1 TP1", combo_fixed(0.014, 0.04, 1.0)),
        ("ROLL pct80 q+w SL1 TP0", make(sym, 4, ["quote_n", "w_imb"], 1, 0.80, 1.0, 24)),
        ("ROLL pct80 q+w SL1 TP1", make_fixed(sym, 4, ["quote_n", "w_imb"], 1, 0, 1.0, 1.0, 24)),
    ]:
        if "ROLL pct80 q+w SL1 TP1" in label:
            continue
        tr, lines = full_report(label, sym, ev)
        out += lines
        print("\n".join(lines), flush=True)
    # plateau grid fixed combo q threshold x w threshold (SL1, TP0 and TP1) -> netR/PF and outlier PF
    out.append("\n-- fixed-threshold plateau (rows w_imb thr, cols quote_n thr): PF/netR/outlierPF --")
    for tp in (0.0, 1.0):
        for thrw in (0.02, 0.03, 0.04, 0.05, 0.06):
            row = []
            for thrq in (0.010, 0.011, 0.012, 0.013, 0.014, 0.015, 0.016):
                ev = combo_fixed(thrq, thrw, tp)
                tr = sim(ev, sym); m = metrics(tr); mo = valid.outlier_test(tr, 0.05)
                row.append(f"{m['pf']:.2f}/{m['net_r']:+.0f}/{mo['pf']:.2f}")
            out.append(f" tp{tp} w{thrw:.2f}: " + " | ".join(row))
    txt = "\n".join(out)
    open(os.path.join(RES, "final_h04.txt"), "w", encoding="utf-8").write(txt)
    print(txt)


if __name__ == "__main__":
    main()
