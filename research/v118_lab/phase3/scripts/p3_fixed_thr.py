"""Fixed-threshold versions of the flow signals (no rolling history needed) + TP variants."""
import os, sys, datetime as dt
import numpy as np, pyarrow.parquet as pq
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "scripts"))
import p3lib as L
from p3_flow_roll import ctx
from p3_flow_ic import derived
from p3_events import mk_ev, sim, fmt_stats
from simlib import metrics
import valid
RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")


def make_fixed(sym, hour, feats, side, thr, sl_mult=1.0, tp_r=0.0, hold_h=24, mode="ge"):
    micro, m5, F = ctx(sym)
    mm = micro[(micro["ts"] % L.DAY) == hour * 3600000].sort_values("ts").reset_index(drop=True)
    Fd = derived(mm); tsm = mm["ts"].to_numpy().astype(np.int64)
    wd = np.array([dt.datetime.fromtimestamp(int(t) / 1000, dt.timezone.utc).weekday() for t in tsm])
    elig = np.isin(wd, [0, 1, 2, 3]) if sym != "BTCUSD" else np.ones(len(tsm), bool)
    v = np.ones(len(tsm), bool)
    for f in feats:
        x = Fd[f]
        if mode == "ge": v &= np.isfinite(x) & (x >= thr)
        else: v &= np.isfinite(x) & (x <= thr)
    m = elig & v
    idx = np.flatnonzero(m); et = tsm[idx] + L.M5
    d1 = F["d1"]; atr1 = F["atr"]; d1c = d1["ts"] + L.DAY
    k = np.searchsorted(d1c, et, side="right") - 1
    atrd1 = np.where((k >= 0) & (k < len(atr1)), atr1[np.clip(k, 0, len(atr1) - 1)], np.nan)
    j = np.searchsorted(m5["ts"], et - L.M5, side="left")
    ok = (j < len(m5["ts"])) & np.isfinite(atrd1) & (atrd1 > 0)
    et, atrd1, j = et[ok], atrd1[ok], j[ok]
    ref = m5["c"][j]; sd = np.full(len(et), side, dtype=np.int8)
    sl = np.where(sd > 0, ref - sl_mult * atrd1, ref + sl_mult * atrd1)
    tp = np.where(sd > 0, ref + tp_r * atrd1, ref - tp_r * atrd1) if tp_r > 0 else np.zeros(len(et))
    ev = mk_ev(et, sd, sl, tp=tp, exit_ts=et + hold_h * L.HOUR, max_hold_ms=np.full(len(et), int((hold_h + 2) * L.HOUR), dtype=np.int64), ref=ref)
    return ev


def main():
    out = []
    cases = [
        ("XAUUSD", 4, ["quote_n"], "ge", [0.010, 0.011, 0.012, 0.013, 0.014, 0.016]),
        ("XAUUSD", 4, ["w_imb"], "ge", [0.03, 0.04, 0.05, 0.06, 0.08]),
        ("XAUUSD", 4, ["quote_n>=0.012&w_imb>=0.04"], "combo", []),
        ("XAUUSD", 0, ["tick_skew"], "ge", [0.09, 0.10, 0.11, 0.12, 0.14]),
        ("XAUUSD", 16, ["tick_skew"], "ge", [0.08, 0.09, 0.10, 0.11]),
        ("XAUUSD", 20, ["tick_skew"], "ge", [0.10, 0.11, 0.12, 0.14]),
        ("US500", 16, ["disp_shift"], "ge", [0.6, 0.7, 0.8, 0.9]),
        ("USDJPY", 16, ["disp_shift"], "ge", [0.8, 0.9, 1.0, 1.1, 1.2]),
        ("EURUSD", 20, ["run_imb"], "le", [-0.12, -0.15, -0.18, -0.20]),
    ]
    for sym, hour, feats, mode, thrs in cases:
        for thr in thrs:
            for tp in (0.0, 1.0):
                if len(feats) == 1 and ">=" in feats[0]:
                    continue
                ev = make_fixed(sym, hour, feats, -1 if mode == "le" else 1, thr, 1.0, tp, 24, "le" if mode == "le" else "ge")
                tr = sim(ev, sym)
                m = metrics(tr); mo = valid.outlier_test(tr, 0.05)
                yrs = [dt.datetime.fromtimestamp(t["entry_ts"] / 1000, dt.timezone.utc).year for t in tr]
                R = np.array([t["R"] for t in tr])
                yn = [round(float(R[np.array(yrs) == y].sum()), 1) if len(R) else 0 for y in range(2021, 2027)]
                yc = [int(np.sum(np.array(yrs) == y)) for y in range(2021, 2027)]
                out.append(f"{sym} h{hour:02d} {feats[0]} {mode} thr{thr} tp{tp}: n={m['n']:3d} WR={100*m['wr']:4.1f} PF={m['pf']:4.2f} netR={m['net_r']:+6.1f} OUTL={mo['pf']:.2f}/{mo['net_r']:+.1f} yrs={yn} cnt={yc}")
    # special combo fixed for h04: quote_n>=0.012 & w_imb>=0.04
    micro, m5, F = ctx("XAUUSD")
    mm = micro[(micro["ts"] % L.DAY) == 4 * 3600000].sort_values("ts").reset_index(drop=True)
    Fd = derived(mm); tsm = mm["ts"].to_numpy().astype(np.int64)
    wd = np.array([dt.datetime.fromtimestamp(int(t) / 1000, dt.timezone.utc).weekday() for t in tsm])
    for thrq, thrw in ((0.011, 0.03), (0.012, 0.03), (0.012, 0.04), (0.013, 0.04), (0.012, 0.05)):
        m = np.isin(wd, [0, 1, 2, 3]) & (Fd["quote_n"] >= thrq) & (Fd["w_imb"] >= thrw)
        idx = np.flatnonzero(m)
        for tp in (0.0, 1.0):
            ev = make_fixed.__wrapped__ if False else None
            # reuse make_fixed logic by directly building through ctx duplicates: quick manual
            et = tsm[idx] + L.M5; d1 = F["d1"]; atr1 = F["atr"]; d1c = d1["ts"] + L.DAY
            k = np.searchsorted(d1c, et, side="right") - 1
            atrd1 = atr1[np.clip(k, 0, len(atr1) - 1)]
            j = np.searchsorted(m5["ts"], et - L.M5, side="left")
            ok = (j < len(m5["ts"])) & np.isfinite(atrd1) & (atrd1 > 0)
            et, atrd1, j = et[ok], atrd1[ok], j[ok]
            ref = m5["c"][j]; sl = ref - atrd1; tpv = (ref + tp * atrd1) if tp > 0 else np.zeros(len(ref))
            ev = mk_ev(et, 1, sl, tp=tpv, exit_ts=et + 24 * L.HOUR, max_hold_ms=np.full(len(et), 26 * L.HOUR, dtype=np.int64), ref=ref)
            tr = sim(ev, "XAUUSD"); mm2 = metrics(tr); mo = valid.outlier_test(tr, 0.05)
            yrs = np.array([dt.datetime.fromtimestamp(t["entry_ts"] / 1000, dt.timezone.utc).year for t in tr]); R = np.array([t["R"] for t in tr])
            out.append(f"XAU h04 quote>={thrq}&wimb>={thrw} tp{tp}: n={mm2['n']} WR={100*mm2['wr']:.1f} PF={mm2['pf']:.2f} netR={mm2['net_r']:+.1f} OUTL={mo['pf']:.2f}/{mo['net_r']:+.1f} yrs={[round(float(R[yrs==y].sum()),1) for y in range(2021,2027)]}")
    txt = "\n".join(out)
    open(os.path.join(RES, "fixed_thr.txt"), "w", encoding="utf-8").write(txt)
    print(txt)


if __name__ == "__main__":
    main()
