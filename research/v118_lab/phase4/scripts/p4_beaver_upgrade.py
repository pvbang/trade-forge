"""Pillar 1 surgical upgrade of Gold Beaver UBS: regime gates (H4 trend/strength, daily-range vol ratio) on top of exact replica."""
import os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p4lib import L, DAY, HOUR, M5, COST, metrics_p4, fmt_p4, drop_top5
import p4_forensic_beaver as B
from p3lib import resample_m5
from simlib import load_bars, load_ticks, _dst_table

RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")


def ema(x, n):
    a = 2.0 / (n + 1.0)
    y = np.empty_like(x); y[0] = x[0]
    for i in range(1, len(x)):
        y[i] = a * x[i] + (1 - a) * y[i - 1]
    return y


def htf_features(symbol, m5_ts):
    """Gate masks per M5 scan timestamp using last closed H4 (EMA50/200 + strength) and D1 range ratio."""
    try:
        h4 = load_bars(symbol, "H4"); d1 = load_bars(symbol, "D1")
        if len(h4["ts"]) < 300 or len(d1["ts"]) < 100:
            raise FileNotFoundError
        h4t = h4["ts"].astype(np.int64); h4h = h4["h"].astype(float); h4l = h4["l"].astype(float); h4c = h4["c"].astype(float)
        d1t = d1["ts"].astype(np.int64); d1h = d1["h"].astype(float); d1l = d1["l"].astype(float)
    except Exception:
        b4 = resample_m5(L.load_m5(symbol), 240)
        h4t = b4["ts"].astype(np.int64); h4h = b4["h"].astype(float); h4l = b4["l"].astype(float); h4c = b4["c"].astype(float)
        bd = resample_m5(L.load_m5(symbol), 1440)
        d1t = bd["ts"].astype(np.int64); d1h = bd["h"].astype(float); d1l = bd["l"].astype(float)
    e50 = ema(h4c, 50); e200 = ema(h4c, 200)
    pc = np.concatenate(([h4c[0]], h4c[:-1]))
    tr = np.maximum(h4h - h4l, np.maximum(np.abs(h4h - pc), np.abs(h4l - pc)))
    atr = np.full(len(h4c), np.nan)
    cs = np.concatenate(([0.0], np.cumsum(tr)))
    for i in range(14, len(h4c)):
        atr[i] = (cs[i] - cs[i - 14]) / 14.0
    strength = (e50 - e200) / np.maximum(atr, 1e-9)
    # last closed H4 at scan time (close_ts = h4t + 4h)
    j4 = np.searchsorted(h4t + 4 * HOUR, m5_ts, side="right") - 1
    str_s = np.where(j4 >= 0, strength[np.maximum(j4, 0)], 0.0)
    e50s = np.where(j4 >= 0, e50[np.maximum(j4, 0)], 0.0)
    e200s = np.where(j4 >= 0, e200[np.maximum(j4, 0)], 0.0)
    # D1 range ratio vs prior 60 days median (using closed D1 at scan time)
    drng = d1h - d1l
    ratio = np.full(len(drng), np.nan)
    for i in range(60, len(drng)):
        ratio[i] = drng[i] / max(np.median(drng[i - 60:i]), 1e-9)
    jd = np.searchsorted(d1t + DAY, m5_ts, side="right") - 1
    vol_s = np.where(jd >= 0, ratio[np.maximum(jd, 0)], 1.0)
    vol_s = np.nan_to_num(vol_s, nan=1.0)
    # H1 ATR for adaptive brackets
    try:
        h1 = load_bars(symbol, "H1"); h1t = h1["ts"].astype(np.int64); h1h = h1["h"].astype(float); h1l = h1["l"].astype(float); h1c = h1["c"].astype(float)
    except Exception:
        b1 = resample_m5(L.load_m5(symbol), 60)
        h1t = b1["ts"].astype(np.int64); h1h = b1["h"].astype(float); h1l = b1["l"].astype(float); h1c = b1["c"].astype(float)
    pc1 = np.concatenate(([h1c[0]], h1c[:-1]))
    tr1 = np.maximum(h1h - h1l, np.maximum(np.abs(h1h - pc1), np.abs(h1l - pc1)))
    atr1 = np.full(len(h1c), np.nan)
    cs1 = np.concatenate(([0.0], np.cumsum(tr1)))
    for i in range(14, len(h1c)):
        atr1[i] = (cs1[i] - cs1[i - 14]) / 14.0
    j1 = np.searchsorted(h1t + HOUR, m5_ts, side="right") - 1
    atr1_s = np.where(j1 >= 0, atr1[np.maximum(j1, 0)], np.nan)
    return dict(str_s=str_s, up=e50s > e200s, dn=e50s < e200s, vol=vol_s, atr_h1=atr1_s)


def run_gated(symbol, gate_fn, label, cost=None, gdefs=None):
    c = dict(COST[symbol]); c.update(cost or {})
    dst = _dst_table()
    scans = {"H1": B.build_scan_arrays(symbol, "H1", 50), "M30": B.build_scan_arrays(symbol, "M30", 100)}
    feat = htf_features(symbol, scans["H1"]["ts"])
    gdefs = gdefs or {0: ("H1", 2.0), 1: ("H1", 1.0), 2: ("M30", 1.0)}
    # gate returns (allow_buy, allow_sell) boolean arrays per scan timestamp (H1 scans; M30 has identical ts)
    allow_buy, allow_sell = gate_fn(feat)
    allt = []
    for yr in range(2021, 2027):
        tk = load_ticks(symbol, yr)
        if tk is None: continue
        ts = tk["ts"].astype(np.int64); bid = tk["bid"].astype(np.float64); ask = tk["ask"].astype(np.float64)
        t0y, t1y = int(ts[0]), int(ts[-1])
        for g, (tf, off) in gdefs.items():
            sc = scans[tf]
            keep = (sc["ts"] >= t0y - 738000000000) & (sc["ts"] <= t1y)
            phi = np.where(allow_buy & sc["sp_ok"], sc["phi"], -1.0)
            plo = np.where(allow_sell & sc["sp_ok"], sc["plo"], -1.0)
            arr = B._sim_group(ts, bid, ask, sc["ts"][keep], phi[keep], plo[keep], np.ones(keep.sum(), dtype=np.bool_),
                               off, 3.0, 10.0, 0.8, 0.8, 738000000.0,
                               c["slip_entry"], c["slip_exit"], c["comm_round_turn"], c["swap_night"], dst, float(c.get("triple_swap", 1)))
            for r in arr:
                ets = int(r[0])
                if ets < ts[0] or ets > ts[-1]: continue
                allt.append(dict(entry_ts=ets, exit_ts=int(r[1]), side=int(r[2]), entry=float(r[3]), exit=float(r[4]),
                                 reason=int(r[5]), R=float(r[6]), nights=float(r[7]), grp=g, symbol=symbol))
    seen = set(); ded = []
    for t in allt:
        k = (t["grp"], t["entry_ts"], t["side"])
        if k in seen: continue
        seen.add(k); ded.append(t)
    return ded, fmt_p4(label, ded)


def main():
    out = []
    gates = {
        "baseline": lambda f: (np.ones(len(f["vol"]), bool), np.ones(len(f["vol"]), bool)),
        "H4_trend_dir": lambda f: (f["up"], f["dn"]),
        "H4_strength>=0.5": lambda f: (f["up"] & (f["str_s"] >= 0.5), f["dn"] & (f["str_s"] <= -0.5)),
        "H4_strength>=1.0": lambda f: (f["up"] & (f["str_s"] >= 1.0), f["dn"] & (f["str_s"] <= -1.0)),
        "vol>=0.8": lambda f: (f["vol"] >= 0.8, f["vol"] >= 0.8),
        "vol>=1.0": lambda f: (f["vol"] >= 1.0, f["vol"] >= 1.0),
        "vol>=1.2": lambda f: (f["vol"] >= 1.2, f["vol"] >= 1.2),
        "trend+vol>=0.8": lambda f: (f["up"] & (f["vol"] >= 0.8), f["dn"] & (f["vol"] >= 0.8)),
        "trend+vol>=1.0": lambda f: (f["up"] & (f["vol"] >= 1.0), f["dn"] & (f["vol"] >= 1.0)),
        "trend+strength0.5+vol0.8": lambda f: (f["up"] & (f["str_s"] >= 0.5) & (f["vol"] >= 0.8),
                                               f["dn"] & (f["str_s"] <= -0.5) & (f["vol"] >= 0.8)),
    }
    for name, fn in gates.items():
        tr, line = run_gated("XAUUSD", fn, f"UBS {name}")
        k5, net5, pf5 = drop_top5(tr)
        out.append(line + f" | drop5={net5:+.1f}R PF={pf5:.2f}")
        print(out[-1], flush=True)
    open(os.path.join(RES, "beaver_upgrade.txt"), "w", encoding="utf-8").write("\n".join(out) + "\n")


if __name__ == "__main__":
    main()
