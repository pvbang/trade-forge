"""Grid/plateau for XAUUSD 00:05 flow-momentum long 24h (run_imb / quote_n / w_imb / composite)."""
import os, sys, datetime as dt
import numpy as np, pyarrow.parquet as pq
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import p3lib as L
from p3_events import mk_ev, sim, fmt_stats, folds
from p3_nr4_deep import prep
from p3_flow_ic import derived
from p3_flow_multi import ctx, validate
from simlib import metrics, simulate_events
import valid
RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")


def make(sym, feat, side, q, hour=0, hold_h=24, sl_mult=1.0, wds=(0,1,2,3), combo=None):
    micro, m5, F = ctx(sym)
    micro = micro[(micro["ts"] % L.DAY) == hour * 3600000].sort_values("ts").reset_index(drop=True)
    Fd = derived(micro)
    ts_micro = micro["ts"].to_numpy().astype(np.int64)
    if combo:
        # combined z-like ranks
        s = np.zeros(len(ts_micro))
        for f, sg in combo:
            v = Fd[f]; m = np.isfinite(v)
            r = np.full(len(v), np.nan); r[m] = (np.argsort(np.argsort(v[m])) + 0.5) / m.sum()
            s = s + sg * np.nan_to_num(r, nan=0.5)
        v = s
    elif feat is None:
        v = np.ones(len(ts_micro))
    else:
        v = Fd[feat]
    fin = np.isfinite(v)
    if feat is None:
        m = fin
    else:
        thr = np.quantile(v[fin], q)
        m = fin & ((v >= thr) if q >= 0.5 else (v <= thr))
    if wds is not None:
        wd = np.array([dt.datetime.fromtimestamp(int(t) / 1000, dt.timezone.utc).weekday() for t in ts_micro])
        m &= np.isin(wd, list(wds))
    idx = np.flatnonzero(m)
    et = ts_micro[idx] + L.M5
    d1 = F["d1"]; atr1 = F["atr"]; d1_close_ts = d1["ts"] + L.DAY
    k = np.searchsorted(d1_close_ts, et, side="right") - 1
    atrd1 = np.where((k >= 0) & (k < len(atr1)), atr1[np.clip(k, 0, len(atr1) - 1)], np.nan)
    j = np.searchsorted(m5["ts"], et - L.M5, side="left")
    ok = (j < len(m5["ts"])) & np.isfinite(atrd1) & (atrd1 > 0)
    et, atrd1, j = et[ok], atrd1[ok], j[ok]
    ref = m5["c"][j]
    sd = np.full(len(et), side, dtype=np.int8)
    sl = np.where(sd > 0, ref - sl_mult * atrd1, ref + sl_mult * atrd1)
    ev = mk_ev(et, sd, sl, tp=None, exit_ts=et + hold_h * L.HOUR, max_hold_ms=np.full(len(et), int((hold_h + 1) * L.HOUR), dtype=np.int64), ref=ref)
    return ev


def main():
    sym = "XAUUSD"
    out = []
    # baseline long every Mon-Thu
    for slm in (1.0,):
        ev = make(sym, None, 1, 0.0, 0, 24, slm, (0,1,2,3))
        tr = sim(ev, sym)
        out.append(fmt_stats(f"BASELINE all-days long h24 sl{slm}", tr, days=2189))
    out.append("\n-- run_imb threshold scan (h24 sl1.0) --")
    for q in (0.50, 0.60, 0.70, 0.75, 0.80, 0.85, 0.90, 0.95):
        ev = make(sym, "run_imb", 1, q, 0, 24, 1.0)
        tr = sim(ev, sym)
        out.append(fmt_stats(f"run_imb q{int(q*100)}", tr, days=2189))
    out.append("\n-- quote_n threshold scan (h24 sl1.0) --")
    for q in (0.50, 0.60, 0.70, 0.75, 0.80, 0.85, 0.90):
        ev = make(sym, "quote_n", 1, q, 0, 24, 1.0); tr = sim(ev, sym)
        out.append(fmt_stats(f"quote_n q{int(q*100)}", tr, days=2189))
    out.append("\n-- w_imb / t_high / ofi_n threshold scan q80 --")
    for feat in ("w_imb", "t_high", "ofi_n", "eff_xtick"):
        for q in (0.70, 0.80, 0.90):
            ev = make(sym, feat, 1, q, 0, 24, 1.0); tr = sim(ev, sym)
            out.append(fmt_stats(f"{feat} q{int(q*100)}", tr, days=2189))
    out.append("\n-- SL x hold for run_imb q80 --")
    for slm in (0.5, 0.75, 1.0, 1.25, 1.5, 2.0):
        for hold in (12, 24, 48):
            ev = make(sym, "run_imb", 1, 0.80, 0, hold, slm)
            # enforce cooldown for 48h via manual filter
            if hold == 48:
                keep = [0]
                for i in range(1, len(ev["entry_ts"])):
                    if ev["entry_ts"][i] - ev["entry_ts"][keep[-1]] >= 48 * 3600000: keep.append(i)
                keep = np.array(keep)
                ev = {k: (v[keep] if isinstance(v, np.ndarray) and len(v) == len(ev["entry_ts"]) else v) for k, v in ev.items()}
            tr = sim(ev, sym)
            out.append(fmt_stats(f"run q80 sl{slm} h{hold}", tr, days=2189))
    out.append("\n-- combos q (run_imb + quote_n / w_imb / t_high) --")
    # proper combo quantiles
    micro, m5, F = ctx(sym)
    micro = micro[(micro["ts"] % L.DAY) == 0].sort_values("ts").reset_index(drop=True)
    Fd = derived(micro); ts_m = micro["ts"].to_numpy().astype(np.int64)
    def ranks(v):
        m = np.isfinite(v); r = np.full(len(v), np.nan); r[m] = (np.argsort(np.argsort(v[m])) + 0.5) / m.sum(); return r
    for combo in ([("run_imb", 1), ("quote_n", 1)], [("run_imb", 1), ("w_imb", 1)], [("run_imb", 1), ("t_high", 1)]):
        sc = sum(ranks(Fd[f]) * sg for f, sg in combo)
        for q in (0.70, 0.80, 0.90):
            thr = np.nanquantile(sc, q); m = np.isfinite(sc) & (sc >= thr)
            wd = np.array([dt.datetime.fromtimestamp(int(t)/1000, dt.timezone.utc).weekday() for t in ts_m])
            m &= np.isin(wd, [0,1,2,3])
            idx = np.flatnonzero(m); et = ts_m[idx] + L.M5
            d1 = F["d1"]; atr1 = F["atr"]; d1_close_ts = d1["ts"] + L.DAY
            k = np.searchsorted(d1_close_ts, et, side="right") - 1
            atrd1 = atr1[np.clip(k, 0, len(atr1)-1)]; j = np.searchsorted(m5["ts"], et - L.M5, side="left")
            ok = (j < len(m5["ts"])) & np.isfinite(atrd1) & (atrd1 > 0)
            et, atrd1, j = et[ok], atrd1[ok], j[ok]; ref = m5["c"][j]
            ev = mk_ev(et, 1, ref - 1.0 * atrd1, tp=None, exit_ts=et + 24*L.HOUR, max_hold_ms=np.full(len(et), 25*L.HOUR, dtype=np.int64), ref=ref)
            tr = sim(ev, sym)
            out.append(fmt_stats(f"combo {'+'.join(f for f,_ in combo)} q{int(q*100)}", tr, days=2189))
    txt = "\n".join(out)
    open(os.path.join(RES, "flow_grid_XAU.txt"), "w", encoding="utf-8").write(txt)
    print(txt)


if __name__ == "__main__":
    main()
