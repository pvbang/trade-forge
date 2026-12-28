"""Broad rolling-percentile (trailing 252d) order-flow screen, all assets/hours/features, fast M5 sim."""
import os, sys, datetime as dt
import numpy as np, pyarrow.parquet as pq
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import p3lib as L, p3_fastsim as FS
from p3_nr4_deep import prep
from p3_flow_ic import derived
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
P3 = os.path.join(ROOT, "data", "phase3"); RES = os.path.join(ROOT, "phase3", "results")
SYMS = ["XAUUSD", "XAGUSD", "EURUSD", "USDJPY", "GBPUSD", "BTCUSD", "US500"]
HOURS = [0, 4, 7, 13, 16, 20]
FEATS = ["run_imb", "quote_n", "w_imb", "tick_imb", "eff", "eff_xtick", "t_high", "t_low",
         "burst", "accel", "disp_shift", "tick_skew", "tick_kurt"]


def roll_pct(v, win=252):
    out = np.full(len(v), np.nan)
    for i in range(len(v)):
        lo = max(0, i - win)
        w = v[lo:i]; w = w[np.isfinite(w)]
        if len(w) >= 60 and np.isfinite(v[i]):
            out[i] = (np.sum(w <= v[i]) + 0.5) / (len(w) + 1.0)
    return out


def main():
    rows = []
    cache = {}
    for sym in SYMS:
        micro = pq.read_table(os.path.join(P3, f"micro_hours_{sym}.parquet")).to_pandas()
        m5 = L.load_m5(sym); F = prep(sym)
        d1 = F["d1"]; atr1 = F["atr"]; d1_close_ts = d1["ts"] + L.DAY
        for hour in HOURS:
            mm = micro[(micro["ts"] % L.DAY) == hour * 3600000].sort_values("ts").reset_index(drop=True)
            if len(mm) < 400: continue
            Fd = derived(mm); tsm = mm["ts"].to_numpy().astype(np.int64)
            wd = np.array([dt.datetime.fromtimestamp(int(t) / 1000, dt.timezone.utc).weekday() for t in tsm])
            wmask = np.ones(len(tsm), bool) if sym == "BTCUSD" else np.isin(wd, [0, 1, 2, 3])
            et0 = tsm + L.M5
            k = np.searchsorted(d1_close_ts, et0, side="right") - 1
            atrd1 = np.where((k >= 0) & (k < len(atr1)), atr1[np.clip(k, 0, len(atr1) - 1)], np.nan)
            j = np.searchsorted(m5["ts"], tsm, side="left")
            okb = (j < len(m5["ts"])) & (m5["ts"][np.minimum(j, len(m5["ts"]) - 1)] == tsm)
            xt = et0 + L.DAY
            jx = np.searchsorted(m5["ts"], xt, side="left")
            okx = (jx < len(m5["ts"])) & (np.abs(m5["ts"][np.minimum(jx, len(m5["ts"]) - 1)] - xt) <= 4 * 3600000)
            ref = np.where(okb, m5["c"][np.clip(j, 0, len(m5["ts"]) - 1)], np.nan)
            base_ok = wmask & np.isfinite(atrd1) & (atrd1 > 0) & okb & okx
            for feat in FEATS:
                v = Fd[feat]
                r = roll_pct(v)
                for side in (1, -1):
                    m = base_ok & ((r >= 0.80) if side > 0 else (r <= 0.20))
                    idx = np.flatnonzero(m)
                    if len(idx) < 100: continue
                    et = tsm[idx] + L.M5
                    sl = np.where(side > 0, ref[idx] - atrd1[idx], ref[idx] + atrd1[idx])
                    tr = FS.simulate_m5(et, np.full(len(idx), side, np.int8), sl, np.zeros(len(idx)),
                                        np.full(len(idx), 24 * 3600000), None, sym, m5)
                    if len(tr) < 80: continue
                    R = np.array([t["R"] for t in tr]); yrs = np.array([dt.datetime.fromtimestamp(t["entry_ts"] / 1000, dt.timezone.utc).year for t in tr])
                    w = R[R > 0]; l = R[R <= 0]; pf = w.sum() / max(-l.sum(), 1e-9)
                    ycount = [int((yrs == y).sum()) for y in range(2021, 2027)]
                    yn = [round(float(R[yrs == y].sum()), 1) for y in range(2021, 2027)]
                    ypos = sum(1 for i in range(6) if ycount[i] >= 5 and yn[i] > 0)
                    nyr = sum(1 for i in range(6) if ycount[i] >= 5)
                    maxshare = max(ycount) / max(len(tr), 1)
                    rows.append((pf, ypos, nyr, len(tr), R.mean(), R.sum(), sym, hour, feat, side, yn, ycount, maxshare))
    rows = [r for r in rows if r[12] < 0.35]
    rows.sort(key=lambda r: -(r[0] * (0.4 + 0.6 * r[1] / max(r[2], 1)) * min(1.0, r[3] / 180.0)))
    out = ["pf  posY n  expR netR  sym     hr feat          side per-year | ycount"]
    for r in rows[:50]:
        pf, ypos, nyr, n, expr, nr, sym, hour, feat, side, yn, yc, ms = r
        out.append(f"{pf:4.2f} {ypos}/{nyr} {n:4d} {expr:+.3f} {nr:+6.1f} {sym:7s} {hour:02d} {feat:12s} {'L' if side>0 else 'S':4s} {yn} | {yc}")
    txt = "\n".join(out)
    open(os.path.join(RES, "flow_screen_roll.txt"), "w", encoding="utf-8").write(txt)
    print(txt)


if __name__ == "__main__":
    main()
