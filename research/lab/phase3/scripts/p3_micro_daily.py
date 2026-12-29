"""Explore daily 00:00 (and other times) microstructure-conditioned long gold, excluding Friday (weekend gap)."""
import os, sys, datetime as dt
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import p3lib as L
from p3_events import mk_ev, sim, fmt_stats, folds
from p3_nr4_deep import prep
from simlib import simulate_events, metrics, simulate_pair
import valid
RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")
P2 = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "data", "phase2")


def load():
    z = np.load(os.path.join(P2, "features_XAU_M5.npz"), allow_pickle=True)
    names = [str(s) for s in z["names"]]
    return z["X"].astype(np.float64), {n: i for i, n in enumerate(names)}, z["ts"].astype(np.int64), z["c"].astype(np.float64), z["atr15"].astype(np.float64)


def run_for(feat, sgn, q, hour=0, hold_h=24, sl_mult=1.0, tp_r=0.0, wds=(0, 1, 2, 3), X=None, ix=None, ts=None, c=None, a15=None, F=None, verbose=False, name=""):
    sym = "XAUUSD"
    sel_all = np.flatnonzero((ts % L.DAY) == hour * 60 * 60000)
    wd = np.array([dt.datetime.fromtimestamp(int(t) / 1000, dt.timezone.utc).weekday() for t in ts[sel_all]])
    sel_all = sel_all[np.isin(wd, wds)]
    v = X[sel_all, ix[feat]] if feat else np.ones(len(sel_all))
    fin = np.isfinite(v) & (a15[sel_all] > 0) & np.isfinite(c[sel_all])
    sel_all, v = sel_all[fin], v[fin]
    if sgn > 0:
        thr = np.quantile(v, q); m = v >= thr
    else:
        thr = np.quantile(v, q); m = v <= thr
    sel = sel_all[m]
    if len(sel) == 0: return None, name + " n=0"
    et = ts[sel] + L.M5
    xt = et + hold_h * L.HOUR
    d1 = F["d1"]; atr1 = F["atr"]; d1_close_ts = d1["ts"] + L.DAY
    k = np.searchsorted(d1_close_ts, et, side="right") - 1
    atrd1 = np.where((k >= 0) & (k < len(atr1)), atr1[np.clip(k, 0, len(atr1) - 1)], np.nan)
    ok = np.isfinite(atrd1) & (atrd1 > 0)
    sel, et, xt, atrd1 = sel[ok], et[ok], xt[ok], atrd1[ok]
    ref = c[sel]
    sl = ref - sl_mult * atrd1
    tp = ref + tp_r * sl_mult * atrd1 if tp_r > 0 else np.zeros(len(sel))
    ev = mk_ev(et, 1, sl, tp=tp, exit_ts=xt, max_hold_ms=np.full(len(sel), int((hold_h + 1) * L.HOUR), dtype=np.int64), ref=ref)
    tr = sim(ev, sym)
    return tr, fmt_stats(name, tr, days=2189)


def main():
    X, ix, ts, c, a15 = load()
    F = prep("XAUUSD")
    out = []
    tests = [
        ("m_run_imb", +1, 0.80, 0, 24, 1.0),
        ("m_run_imb", +1, 0.70, 0, 24, 1.0),
        ("m_quote_imb", +1, 0.70, 0, 24, 1.0),
        ("vr_12", -1, 0.50, 0, 24, 1.0),
        ("m_run_imb", +1, 0.80, 0, 12, 1.0),
        ("m_run_imb", +1, 0.80, 0, 48, 1.0),
        ("m_quote_imb", +1, 0.70, 0, 12, 1.0),
        ("vr_12", -1, 0.50, 0, 48, 1.0),
    ]
    for feat, sgn, q, hour, hold, slm in tests:
        tr, line = run_for(feat, sgn, q, hour, hold, slm, X=X, ix=ix, ts=ts, c=c, a15=a15, F=F, name=f"00:05 {feat} {'>=' if sgn>0 else '<='}q{int(q*100)} h{hold} sl{slm}")
        out.append(line); print(line, flush=True)
        if tr:
            # weekday and year detail
            wd = [dt.datetime.fromtimestamp(t["entry_ts"] / 1000, dt.timezone.utc).weekday() for t in tr]
            R = np.array([t["R"] for t in tr])
            out.append("   weekday netR: " + " ".join(f"{w}:{R[np.array(wd)==w].sum():+.1f}({(np.array(wd)==w).sum()})" for w in range(5)))
            print(out[-1])
    # other hours for m_run_imb top20 & vr_12 bottom50 (Mon-Thu)
    out.append("\n-- entry hour scan (Mon-Thu) --")
    for hour in (0, 4, 7, 8, 13, 16, 20):
        tr, line = run_for("m_run_imb", +1, 0.80, hour, 24, 1.0, X=X, ix=ix, ts=ts, c=c, a15=a15, F=F, name=f"{hour:02d}:05 m_run top20 h24 sl1")
        out.append(line); print(line)
        tr, line = run_for("vr_12", -1, 0.50, hour, 24, 1.0, X=X, ix=ix, ts=ts, c=c, a15=a15, F=F, name=f"{hour:02d}:05 vr12 bot50 h24 sl1")
        out.append(line); print(line)
    open(os.path.join(RES, "micro_daily.txt"), "w", encoding="utf-8").write("\n".join(out))


if __name__ == "__main__":
    main()
