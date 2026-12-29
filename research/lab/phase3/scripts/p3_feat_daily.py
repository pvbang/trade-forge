"""Tick-exact daily-horizon test of swing-IC features at 00:00 UTC (entry 00:05, hold 24h, hard SL)."""
import os, sys, datetime as dt
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import p3lib as L
from p3_events import mk_ev, sim, fmt_stats
from p3_nr4_deep import prep
import valid
RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")
P2 = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "data", "phase2")


def main():
    sym = "XAUUSD"
    z = np.load(os.path.join(P2, "features_XAU_M5.npz"), allow_pickle=True)
    names = [str(s) for s in z["names"]]; X = z["X"].astype(np.float64)
    ts = z["ts"].astype(np.int64); c = z["c"].astype(np.float64); a15 = z["atr15"].astype(np.float64)
    ix = {n: i for i, n in enumerate(names)}
    F = prep(sym); d1 = F["d1"]; atr1 = F["atr"]; d1_close_ts = d1["ts"] + L.DAY
    # daily 00:00 UTC bars
    sel = np.flatnonzero((ts % L.DAY) == 0)
    tgt = ts[sel] + L.DAY
    j = np.searchsorted(ts, tgt, side="right") - 1
    ok = (j < len(ts)) & (np.abs(ts[np.minimum(j, len(ts) - 1)] - tgt) <= 4 * 3600000) & np.isfinite(a15[sel]) & (a15[sel] > 0)
    sel = sel[ok]
    et = ts[sel] + L.M5
    xt = ts[sel] + L.DAY + L.M5  # exit at next-day bar close time ~00:05
    k = np.searchsorted(d1_close_ts, et, side="right") - 1
    atrd1 = np.where((k >= 0) & (k < len(atr1)), atr1[np.clip(k, 0, len(atr1) - 1)], np.nan)
    ok2 = np.isfinite(atrd1) & (atrd1 > 0)
    sel, et, xt, atrd1 = sel[ok2], et[ok2], xt[ok2], atrd1[ok2]
    print("daily 00:00 samples:", len(sel), "years", sorted(set(dt.datetime.fromtimestamp(int(t)/1000, dt.timezone.utc).year for t in ts[sel])))
    lines = []
    defs = [
        ("ret_1", X[sel, ix["ret_1"]], +1),
        ("day_pos", X[sel, ix["day_pos"]], +1),
        ("vwap_dist_atr", X[sel, ix["vwap_dist_atr"]], +1),
        ("m_run_imb", X[sel, ix["m_run_imb"]], +1),
        ("m_quote_imb", X[sel, ix["m_quote_imb"]], +1),
        ("m_w_imb", X[sel, ix["m_w_imb"]], +1),
        ("XAGUSD_z1", X[sel, ix["XAGUSD_z1"]], +1),
        ("vr_12", X[sel, ix["vr_12"]], -1),
    ]
    ref = c[sel]
    for nm, v, sgn in defs:
        fin = np.isfinite(v)
        qs = np.quantile(v[fin], [0.2, 0.3, 0.5, 0.7, 0.8])
        for q, tag in ((qs[4], "top20"), (qs[3], "top30"), (qs[2], "top50")):
            if sgn > 0:
                m = fin & (v >= q)
            else:
                qq = qs[0] if tag == "top20" else (qs[1] if tag == "top30" else qs[2])
                m = fin & (v <= qq)
            for slm in (1.0, 1.5):
                sl = ref[m] - slm * atrd1[m]
                ev = mk_ev(et[m], 1, sl, tp=None, exit_ts=xt[m], max_hold_ms=np.full(m.sum(), 2 * L.DAY, dtype=np.int64))
                tr = sim(ev, sym)
                lines.append(fmt_stats(f"{sym} {nm} {tag} long sl{slm}D1", tr, days=2189))
    # combined: XAGUSD_z1 top30 & ret_1 top50, long; and short bottom variants
    for nm, v, sgn in defs:
        fin = np.isfinite(v)
        q = np.quantile(v[fin], 0.2)
        m = fin & (v <= q)
        sl = ref[m] + 1.0 * atrd1[m]
        ev = mk_ev(et[m], -1, sl, tp=None, exit_ts=xt[m], max_hold_ms=np.full(m.sum(), 2 * L.DAY, dtype=np.int64))
        tr = sim(ev, sym)
        lines.append(fmt_stats(f"{sym} {nm} bottom20 short sl1.0D1", tr, days=2189))
    out = "\n".join(lines)
    open(os.path.join(RES, "feat_daily_XAUUSD.txt"), "w", encoding="utf-8").write(out)
    print(out)


if __name__ == "__main__":
    main()
