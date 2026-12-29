"""Payoff tuning for XAU H04 flow signal: SL x TP x hold, with outlier-drop top5% wins."""
import os, sys, datetime as dt
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "scripts"))
import p3lib as L
from p3_flow_roll import ctx, roll_pct
from p3_flow_ic import derived
from p3_events import mk_ev, sim, fmt_stats
from simlib import metrics
import valid
RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")


def make_tp(sym, hour, feats, side, q, sl_mult, tp_r, hold_h, wds=None):
    micro, m5, F = ctx(sym)
    mm = micro[(micro["ts"] % L.DAY) == hour * 3600000].sort_values("ts").reset_index(drop=True)
    Fd = derived(mm); tsm = mm["ts"].to_numpy().astype(np.int64)
    if wds is None: wds = (0, 1, 2, 3)
    wd = np.array([dt.datetime.fromtimestamp(int(t) / 1000, dt.timezone.utc).weekday() for t in tsm])
    elig = np.isin(wd, list(wds))
    pct = np.zeros(len(tsm)); allok = np.ones(len(tsm), bool)
    for f in feats:
        r = roll_pct(Fd[f], 252); allok &= np.isfinite(r); pct += np.nan_to_num(r)
    pct /= len(feats)
    m = elig & allok & ((pct >= q) if side > 0 else (pct <= q))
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
    sym = "XAUUSD"
    for feats in (["quote_n", "w_imb"], ["w_imb"], ["quote_n"]):
        out.append(f"===== {feats} =====")
        for slm in (0.5, 0.75, 1.0, 1.5):
            for tpr in (0.0, 0.5, 1.0, 1.5, 2.0):
                for hold in (12, 24):
                    ev = make_tp(sym, 4, feats, 1, 0.80, slm, tpr, hold)
                    tr = sim(ev, sym)
                    m = metrics(tr)
                    mo = valid.outlier_test(tr, 0.05)
                    out.append(f" sl{slm:4.2f} tp{tpr:3.1f} h{hold:2d}: n={m['n']:3d} WR={100*m['wr']:4.1f} PF={m['pf']:4.2f} netR={m['net_r']:+6.1f} expR={m['exp_r']:+.3f} mddR={m['max_dd_r']:4.1f} | OUTL PF={mo['pf']:.2f} netR={mo['net_r']:+5.1f}")
    # hold horizon scan with no TP
    out.append("\n-- hold scan (feats combo, sl1.0, tp0) --")
    for hold in (4, 8, 12, 16, 24, 48):
        ev = make_tp(sym, 4, ["quote_n", "w_imb"], 1, 0.80, 1.0, 0.0, hold)
        tr = sim(ev, sym)
        m = metrics(tr); mo = valid.outlier_test(tr, 0.05)
        out.append(f" h{hold:2d}: n={m['n']} WR={100*m['wr']:.1f}% PF={m['pf']:.2f} netR={m['net_r']:+.1f} expR={m['exp_r']:+.3f} mddR={m['max_dd_r']:.1f} | OUTL PF={mo['pf']:.2f} netR={mo['net_r']:+.1f}")
    txt = "\n".join(out)
    open(os.path.join(RES, "tune_h04.txt"), "w", encoding="utf-8").write(txt)
    print(txt)


if __name__ == "__main__":
    main()
