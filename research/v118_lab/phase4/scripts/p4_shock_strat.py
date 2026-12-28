"""Pillar 2 tick-exact post-shock strategies: continuation (break of shock-bar extreme after a delay) and fade."""
import os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p4lib import L, DAY, HOUR, M5, load_m5, COST, sim_p4, metrics_p4, fmt_p4, drop_top5
from p3lib import resample_m5
from p3_events import mk_ev

RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")
M15 = 15 * 60000


def shock_scan(m5, k=2.5, tickr_min=0.0, atr_n=14):
    b = resample_m5(m5, 15)
    ts = b["ts"].astype(np.int64); o = b["o"].astype(float); h = b["h"].astype(float); l = b["l"].astype(float); c = b["c"].astype(float)
    n = len(ts)
    pc = np.concatenate(([c[0]], c[:-1]))
    tr = np.maximum(h - l, np.maximum(np.abs(h - pc), np.abs(l - pc)))
    atr = np.full(n, np.nan)
    cs = np.concatenate(([0.0], np.cumsum(tr)))
    for i in range(atr_n, n):
        atr[i] = (cs[i + 1] - cs[i + 1 - atr_n]) / atr_n
    tk = b["ticks"].astype(float)
    tkr = np.ones(n)
    # rolling median of previous 96 M15 bars, updated every bar (vectorized with stride trick)
    if n > 96:
        win = np.lib.stride_tricks.sliding_window_view(tk, 96)
        med = np.median(win, axis=1)  # med[j] = median(tk[j:j+96]) -> for bar i use med[i-96]
        tkr[96:] = tk[96:] / np.maximum(med[:n - 96], 1.0)
    rng = h - l
    shock = (rng > k * atr) & np.isfinite(atr) & (tkr >= tickr_min)
    idx = np.flatnonzero(shock)
    idx = idx[(idx >= 20) & (idx + 16 < n)]
    return dict(ts=ts, o=o, h=h, l=l, c=c, atr=atr, idx=idx, tkr=tkr, rng=rng)


def build_events(m5, k=2.5, tickr_min=0.0, mode="cont", delay_min=30, window_min=180, hold_min=240,
                 off_atr=0.0, sl_atr=0.5, sl_mode="shock", tp_r=2.0, wick_min=None, min_range_atr=None,
                 direction="both"):
    sc = shock_scan(m5, k, tickr_min)
    ts = sc["ts"]; o = sc["o"]; h = sc["h"]; l = sc["l"]; c = sc["c"]; atr = sc["atr"]
    rows = []
    for i in sc["idx"]:
        ai = atr[i]
        if ai <= 0: continue
        bull = c[i] >= o[i]
        sgn = 1 if bull else -1
        rng = max(h[i] - l[i], 1e-9)
        if min_range_atr is not None and rng < min_range_atr * ai:
            continue
        wick = ((h[i] - max(o[i], c[i])) if bull else (min(o[i], c[i]) - l[i])) / rng
        tclose = int(ts[i] + M15)
        if mode == "cont":
            if direction == "long" and sgn < 0: continue
            if direction == "short" and sgn > 0: continue
            if wick_min is not None and wick >= wick_min:  # reject long-wick shocks if requested
                continue
            entry_ts = tclose + delay_min * 60000
            exp_ts = entry_ts + window_min * 60000
            ex_ts = tclose + hold_min * 60000
            if exp_ts > ex_ts:
                exp_ts = ex_ts
            for s in ([sgn] if mode == "cont" else []):
                if s > 0:
                    trig = h[i] + off_atr * ai
                    if sl_mode == "shock": slp = l[i] - 0.0
                    else: slp = trig - sl_atr * ai
                    risk = trig - slp
                    if risk <= 0 or risk > 8 * ai: continue
                    tpp = trig + tp_r * risk if tp_r > 0 else 0.0
                else:
                    trig = l[i] - off_atr * ai
                    if sl_mode == "shock": slp = h[i] + 0.0
                    else: slp = trig + sl_atr * ai
                    risk = slp - trig
                    if risk <= 0 or risk > 8 * ai: continue
                    tpp = trig - tp_r * risk if tp_r > 0 else 0.0
                rows.append(dict(entry_ts=entry_ts, side=s, sl=slp, tp=tpp, trig=trig, exp_ts=exp_ts, ex_ts=ex_ts, risk=risk, ev_ts=tclose))
        elif mode == "fade":
            if wick_min is not None and wick < wick_min:
                continue
            if direction == "long" and sgn > 0: continue
            if direction == "short" and sgn < 0: continue
            s = -sgn
            entry_ts = tclose
            ex_ts = tclose + hold_min * 60000
            if s > 0:
                slp = l[i] - sl_atr * ai
                # entry approx at close; risk computed from actual entry inside simulator -> need tp relative to entry
                # use close as reference for TP; simulator risk uses actual entry; close enough for screening
                risk = c[i] - slp
                if risk <= 0: continue
                tpp = c[i] + tp_r * risk if tp_r > 0 else 0.0
                trig = 0.0
            else:
                slp = h[i] + sl_atr * ai
                risk = slp - c[i]
                if risk <= 0: continue
                tpp = c[i] - tp_r * risk if tp_r > 0 else 0.0
                trig = 0.0
            rows.append(dict(entry_ts=entry_ts, side=s, sl=slp, tp=tpp, trig=trig, exp_ts=0, ex_ts=ex_ts, risk=risk, ev_ts=tclose))
    if not rows:
        return None
    n = len(rows)
    # For fade TP anchored at close but actual entry differs: adjust tp by (entry - close)? sim uses fixed tp; risk small diff.
    return mk_ev(np.array([r["entry_ts"] for r in rows], dtype=np.int64),
                 np.array([r["side"] for r in rows], dtype=np.int8),
                 sl=np.array([r["sl"] for r in rows]),
                 tp=np.array([r["tp"] for r in rows]),
                 exit_ts=np.array([r["ex_ts"] for r in rows], dtype=np.int64),
                 max_hold_ms=int(24 * HOUR),
                 trig=np.array([r["trig"] for r in rows]),
                 expire_ts=np.array([r["exp_ts"] for r in rows], dtype=np.int64),
                 ord_kind=(1 if mode == "cont" else 0),
                 ref=np.array([r["trig"] if mode == "cont" else (r["sl"] + r["tp"]) / 2.0 for r in rows]))


def main():
    want = sys.argv[1:] or ["US500", "USTEC", "US30", "BTCUSD", "XAUUSD"]
    syms = [s for s in want
            if any(os.path.exists(os.path.join(L.DATA, b, s, "M5.parquet")) for b in ("bars", "bars_ext"))]
    out = []
    for sym in syms:
        m5 = load_m5(sym)
        # continuation grid
        for k in (2.5, 3.0):
            for tickr in (0.0, 2.0):
                for delay in (15, 30, 45):
                    for off in (0.0, 0.1):
                        ev = build_events(m5, k=k, tickr_min=tickr, mode="cont", delay_min=delay, window_min=180,
                                          hold_min=240, off_atr=off, sl_mode="shock", tp_r=2.0)
                        tr = sim_p4(ev, sym) if ev is not None else []
                        if not tr: continue
                        m = metrics_p4(tr)
                        out.append(f"{sym} CONT k={k} tr={tickr} d={delay} off={off} " + fmt_p4("", tr))
        # fade grid
        for k in (2.5, 3.0):
            for wf in (0.5, 0.6):
                for sl_atr in (0.1, 0.25):
                    ev = build_events(m5, k=k, tickr_min=0.0, mode="fade", hold_min=120, sl_atr=sl_atr, tp_r=1.5, wick_min=wf)
                    tr = sim_p4(ev, sym) if ev is not None else []
                    if not tr: continue
                    out.append(f"{sym} FADE k={k} wf={wf} sl={sl_atr} " + fmt_p4("", tr))
        print(f"done {sym}", flush=True)
    txt = "\n".join(out)
    fn = "shock_strat.txt" if len(sys.argv) <= 1 else "shock_strat_" + "_".join(sys.argv[1:]) + ".txt"
    open(os.path.join(RES, fn), "w", encoding="utf-8").write(txt + "\n")
    # print compact top: sorted by netR per symbol/kind
    print(txt[-6000:])


if __name__ == "__main__":
    main()
