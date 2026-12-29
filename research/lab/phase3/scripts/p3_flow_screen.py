"""Broad screen: order-flow features at selected hours -> 24h direction, fast M5 sim, all assets."""
import os, sys, datetime as dt, itertools
import numpy as np, pyarrow.parquet as pq
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import p3lib as L, p3_fastsim as FS
from p3_nr4_deep import prep
from p3_flow_ic import derived
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
P3 = os.path.join(ROOT, "data", "phase3"); RES = os.path.join(ROOT, "phase3", "results")
SYMS = ["XAUUSD", "XAGUSD", "EURUSD", "USDJPY", "GBPUSD", "BTCUSD", "US500"]
HOURS = [0, 4, 7, 13, 16, 20]
FEATS = ["run_imb", "quote_n", "w_imb", "tick_imb", "ofi_n", "eff", "eff_xtick", "t_high", "t_low",
         "burst", "accel", "disp_shift", "tick_skew", "n_ticks", "tick_kurt"]


def main():
    data = {}
    for sym in SYMS:
        micro = pq.read_table(os.path.join(P3, f"micro_hours_{sym}.parquet")).to_pandas()
        m5 = L.load_m5(sym); F = prep(sym)
        data[sym] = (micro, m5, F)
    rows = []
    for sym in SYMS:
        micro, m5, F = data[sym]
        d1 = F["d1"]; atr1 = F["atr"]; d1_close_ts = d1["ts"] + L.DAY
        for hour in HOURS:
            mm = micro[(micro["ts"] % L.DAY) == hour * 3600000].sort_values("ts").reset_index(drop=True)
            if len(mm) < 200: continue
            Fd = derived(mm); tsm = mm["ts"].to_numpy().astype(np.int64)
            wd = np.array([dt.datetime.fromtimestamp(int(t) / 1000, dt.timezone.utc).weekday() for t in tsm])
            wmask = np.ones(len(tsm), bool) if sym == "BTCUSD" else np.isin(wd, [0, 1, 2, 3])
            et0 = tsm + L.M5
            k = np.searchsorted(d1_close_ts, et0, side="right") - 1
            atrd1 = np.where((k >= 0) & (k < len(atr1)), atr1[np.clip(k, 0, len(atr1) - 1)], np.nan)
            j = np.searchsorted(m5["ts"], tsm, side="left")
            okb = (j < len(m5["ts"])) & (m5["ts"][np.minimum(j, len(m5["ts"]) - 1)] == tsm)
            # exit bar exists within 24h ~ require next day same hour bar exists roughly (skip Friday etc.)
            xt = et0 + L.DAY
            jx = np.searchsorted(m5["ts"], xt, side="left")
            okx = (jx < len(m5["ts"])) & (np.abs(m5["ts"][np.minimum(jx, len(m5["ts"]) - 1)] - xt) <= 4 * 3600000)
            ref = np.where(okb, m5["c"][np.clip(j, 0, len(m5["ts"]) - 1)], np.nan)
            base_ok = wmask & np.isfinite(atrd1) & (atrd1 > 0) & okb & okx
            for feat in FEATS:
                v = Fd[feat]
                fin = np.isfinite(v) & base_ok
                if fin.sum() < 150: continue
                for side, q in ((1, 0.80), (-1, 0.20)):
                    thr = np.quantile(v[fin], q)
                    m = fin & ((v >= thr) if side > 0 else (v <= thr))
                    if m.sum() < 60: continue
                    idx = np.flatnonzero(m)
                    et = tsm[idx] + L.M5
                    sl = np.where(side > 0, ref[idx] - 1.0 * atrd1[idx], ref[idx] + 1.0 * atrd1[idx])
                    tr = FS.simulate_m5(et, np.full(len(idx), side, np.int8), sl, np.zeros(len(idx)),
                                        np.full(len(idx), 24 * 3600000), None, sym, m5)
                    if len(tr) < 40: continue
                    R = np.array([t["R"] for t in tr]); yrs = np.array([dt.datetime.fromtimestamp(t["entry_ts"] / 1000, dt.timezone.utc).year for t in tr])
                    w = R[R > 0]; l = R[R <= 0]; pf = w.sum() / max(-l.sum(), 1e-9)
                    yn = []; ypos = 0; nyr = 0
                    for y in range(2021, 2027):
                        rr = R[yrs == y]
                        if len(rr) >= 5:
                            nyr += 1; yp = rr.sum(); yn.append(round(float(yp), 1)); ypos += yp > 0
                    rows.append((pf, ypos, len(tr), R.mean(), R.sum(), sym, hour, feat, side, yn, nyr))
    rows.sort(key=lambda r: (-(r[0] * (0.5 + 0.5 * r[1] / max(r[10], 1))) if r[2] >= 150 else 0))
    out = ["pf  posY n   expR  netR  sym    hour feat          side  per-year"]
    for r in rows[:45]:
        pf, ypos, n, expr, nr, sym, hour, feat, side, yn, nyr = r
        out.append(f"{pf:4.2f} {ypos}/{nyr} {n:4d} {expr:+.3f} {nr:+6.1f} {sym:7s} {hour:02d} {feat:13s} {'L' if side>0 else 'S':4s} {yn}")
    txt = "\n".join(out)
    open(os.path.join(RES, "flow_screen.txt"), "w", encoding="utf-8").write(txt)
    print(txt)


if __name__ == "__main__":
    main()
