"""Cross-asset daily (00:05 close -> next 24h) rank IC of micro order-flow features."""
import os, sys, datetime as dt
import numpy as np, pyarrow.parquet as pq
from scipy.stats import rankdata
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import p3lib as L
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
P3 = os.path.join(ROOT, "data", "phase3")
RES = os.path.join(ROOT, "phase3", "results")
SYMS = ["XAUUSD", "XAGUSD", "EURUSD", "USDJPY", "GBPUSD", "BTCUSD", "US500"]


def derived(df):
    n = np.maximum(df["n"].to_numpy().astype(float), 1.0)
    sp = df["spread_mean"].to_numpy().astype(float)
    out = {}
    out["tick_imb"] = df["tick_imb"].to_numpy().astype(float)
    out["w_imb"] = df["w_imb"].to_numpy().astype(float)
    out["eff"] = df["eff_ratio"].to_numpy().astype(float)
    out["ofi_n"] = df["ofi"].to_numpy().astype(float) / np.maximum(sp * n, 1e-12)
    out["quote_n"] = df["quote_imb"].to_numpy().astype(float) / np.maximum(sp * n, 1e-12)
    mu = df["max_up_run"].to_numpy().astype(float); md = df["max_dn_run"].to_numpy().astype(float)
    out["run_imb"] = (mu - md) / (mu + md + 1.0)
    out["burst"] = df["burst_max1s"].to_numpy().astype(float) / n
    out["accel"] = (df["ticks_h2"].to_numpy().astype(float) - df["ticks_h1"].to_numpy().astype(float)) / n
    out["disp_shift"] = (df["disp_h2"].to_numpy().astype(float) - df["disp_h1"].to_numpy().astype(float)) / np.maximum(df["rv"].to_numpy().astype(float), 1e-12)
    out["t_high"] = df["t_high_frac"].to_numpy().astype(float)
    out["t_low"] = df["t_low_frac"].to_numpy().astype(float)
    out["eff_xtick"] = out["eff"] * out["tick_imb"]
    out["tick_skew"] = np.clip(df["skew"].to_numpy().astype(float), -10, 10)
    out["tick_kurt"] = np.clip(df["kurt"].to_numpy().astype(float), -5, 50)
    out["n_ticks"] = n
    return out


def main():
    lines = []
    for sym in SYMS:
        micro = pq.read_table(os.path.join(P3, f"micro_hours_{sym}.parquet")).to_pandas()
        micro = micro[(micro["ts"] % L.DAY) == 0].sort_values("ts")
        m5 = L.load_m5(sym); ts = m5["ts"]; c = m5["c"]
        j = np.searchsorted(ts, micro["ts"].to_numpy(), side="left")
        ok = (j < len(ts)) & (ts[np.minimum(j, len(ts) - 1)] == micro["ts"].to_numpy())
        ok &= j + 288 < len(ts)
        j = j[ok]
        t0 = ts[j]; t1 = ts[j] + L.DAY
        k = np.searchsorted(ts, t1, side="left")
        ok2 = (k < len(ts)) & (np.abs(ts[np.minimum(k, len(ts) - 1)] - t1) <= 4 * 3600000)
        j = j[ok2]; k = k[ok2]
        fwd = c[k] / c[j] - 1.0
        tsel = ts[j]
        df = micro.iloc[np.flatnonzero(ok)[ok2]].reset_index(drop=True)
        F = derived(df)
        wy = np.array([dt.datetime.fromtimestamp(int(t) / 1000, dt.timezone.utc).year for t in tsel])
        lines.append(f"\n===== {sym} daily 00:05 -> +24h (n={len(fwd)}) =====")
        lines.append("feature".ljust(14) + "meanIC  tlike same   " + " ".join(f"{y:>7d}" for y in range(2021, 2027)) + "   D10-D1/ATR")
        rows = []
        atr = np.median(np.abs(np.diff(c[j]))) * 100  # rough scale
        for nm, x in F.items():
            ics = []
            for y in range(2021, 2027):
                m = (wy == y) & np.isfinite(x)
                if m.sum() < 60: ics.append(np.nan); continue
                rx = rankdata(x[m]); ry = rankdata(fwd[m]); rx -= rx.mean(); ry -= ry.mean()
                den = np.sqrt((rx * rx).sum() * (ry * ry).sum())
                ics.append(float((rx * ry).sum() / den) if den > 0 else 0.0)
            ics = np.array(ics); mic = np.nanmean(ics); sd = np.nanstd(ics) + 1e-9
            tl = mic / (sd / np.sqrt(np.isfinite(ics).sum()))
            same = int(np.nansum(np.sign(ics) == np.sign(mic))) if mic != 0 else 0
            m = np.isfinite(x)
            if m.sum() > 100:
                qs = np.quantile(x[m], np.linspace(0, 1, 11))
                d = np.clip(np.searchsorted(qs, x[m], side="right") - 1, 0, 9)
                sp = (fwd[m][d == 9].mean() - fwd[m][d == 0].mean()) / atr
            else: sp = 0
            rows.append((abs(tl), nm, mic, tl, same, ics, sp))
        rows.sort(reverse=True)
        for _, nm, mic, tl, same, ics, sp in rows[:10]:
            lines.append(f"{nm:14s}{mic:+7.4f} {tl:+6.2f} {same:4d}   " + " ".join(f"{v:+7.3f}" for v in ics) + f"   {sp:+7.2f}")
    txt = "\n".join(lines)
    open(os.path.join(RES, "flow_ic_multi.txt"), "w", encoding="utf-8").write(txt)
    print(txt)


if __name__ == "__main__":
    main()
