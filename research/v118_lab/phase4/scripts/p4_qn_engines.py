"""Pillar 1 forensic audit of existing Quantum Neon engines on XAUUSD real ticks 2021-2026:
 Trend Pullback ATR (enum 4), Pullback Mean-Reversion (enum 12), Opening Range Breakout (enum 14).
Rules ported from TrendEngine.mqh / MeanRevEngine.mqh / OrbEngine.mqh."""
import os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p4lib import L, DAY, HOUR, M5, load_m5, COST, sim_p4, metrics_p4, fmt_p4, drop_top5
from p3lib import resample_m5
from p3_events import mk_ev
from simlib import load_bars

RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")
M15 = 15 * 60000


def ema(x, n):
    a = 2.0 / (n + 1.0)
    y = np.empty_like(x); y[0] = x[0]
    for i in range(1, len(x)):
        y[i] = a * x[i] + (1 - a) * y[i - 1]
    return y


def atr_sma(h, l, c, n):
    pc = np.concatenate(([c[0]], c[:-1]))
    tr = np.maximum(h - l, np.maximum(np.abs(h - pc), np.abs(l - pc)))
    out = np.full(len(c), np.nan)
    cs = np.concatenate(([0.0], np.cumsum(tr)))
    for i in range(n, len(c)):
        out[i] = (cs[i + 1] - cs[i + 1 - n]) / n
    return out


def rsi_wilder(c, n=14):
    d = np.diff(c, prepend=c[0])
    up = np.maximum(d, 0.0); dn = np.maximum(-d, 0.0)
    out = np.full(len(c), np.nan)
    au = up[1:n + 1].mean() if len(c) > n else 0.0
    ad = dn[1:n + 1].mean() if len(c) > n else 0.0
    for i in range(n, len(c)):
        if i > n:
            au = (au * (n - 1) + up[i]) / n
            ad = (ad * (n - 1) + dn[i]) / n
        if ad == 0: out[i] = 100.0 if au > 0 else 50.0
        else:
            rs = au / ad
            out[i] = 100.0 - 100.0 / (1.0 + rs)
    return out


def h1_h4_series(m5, sym):
    b1 = resample_m5(m5, 60)
    ts1 = b1["ts"].astype(np.int64); c1 = b1["c"].astype(float); h1 = b1["h"].astype(float); l1 = b1["l"].astype(float)
    e50 = ema(c1, 50); e100 = ema(c1, 100)
    a14 = atr_sma(h1, l1, c1, 14)
    try:
        h4 = load_bars(sym, "H4")
        ts4 = h4["ts"].astype(np.int64); c4 = h4["c"].astype(float)
        if len(ts4) < 210: raise FileNotFoundError
    except Exception:
        b4 = resample_m5(m5, 240)
        ts4 = b4["ts"].astype(np.int64); c4 = b4["c"].astype(float)
    e4f = ema(c4, 50); e4s = ema(c4, 200)
    return dict(ts1=ts1, c1=c1, e50=e50, e100=e100, a14=a14, ts4=ts4, e4f=e4f, e4s=e4s)


def _last_closed(ts, T, t):
    return np.searchsorted(ts + T, t, side="right") - 1


def trend_events(m5, sym):
    b = resample_m5(m5, 15)
    ts = b["ts"].astype(np.int64); o = b["o"].astype(float); h = b["h"].astype(float); l = b["l"].astype(float); c = b["c"].astype(float)
    atr = atr_sma(h, l, c, 14); atr50 = atr_sma(h, l, c, 50)
    e20 = ema(c, 20)
    hf = h1_h4_series(m5, sym)
    rows = []
    for i in range(55, len(ts) - 1):
        dec = int(ts[i] + M15)  # bar i closed at dec; signal evaluated on closed bar i
        import datetime as dt
        uh = dt.datetime.fromtimestamp(dec / 1000, dt.timezone.utc).hour
        if uh < 12 or uh >= 20: continue
        if not np.isfinite(atr[i]) or not np.isfinite(atr50[i]) or atr50[i] <= 0: continue
        if atr[i] <= 0.10: continue  # 100 points (3-digit gold)
        if atr[i] / atr50[i] < 1.0: continue
        j1 = _last_closed(hf["ts1"], HOUR, dec)
        if j1 < 4: continue
        hc = hf["c1"][j1]; e50 = hf["e50"][j1]; e100 = hf["e100"][j1]; e50prev3 = hf["e50"][j1 - 3]; hAtr = hf["a14"][j1]
        bias = 0
        if hc > e50 and e50 > e100 and e50 > e50prev3: bias = 1
        elif hc < e50 and e50 < e100 and e50 < e50prev3: bias = -1
        if bias != 0 and hAtr > 0:
            if abs(hc - e50) / hAtr < 0.8: bias = 0
        if bias == 0: continue
        ai = atr[i]
        if bias > 0:
            touch = l[i - 1] <= e20[i - 1]
            reclaim = c[i] > o[i] and c[i] > e20[i]
            notext = (c[i] - e20[i]) <= 1.5 * ai
            rech = c[i] > h[i - 1]
            if touch and reclaim and notext and rech:
                sl = min(l[i], l[i - 1]) - 0.25 * ai
                rows.append(dict(entry_ts=dec, side=1, sl=sl, tp=0.0, risk=abs(c[i] - sl), atr=ai,
                                 exit_ts=0, max_hold=96 * M15, trail=1, ref=c[i]))
        else:
            touch = h[i - 1] >= e20[i - 1]
            reclaim = c[i] < o[i] and c[i] < e20[i]
            notext = (e20[i] - c[i]) <= 1.5 * ai
            recl = c[i] < l[i - 1]
            if touch and reclaim and notext and recl:
                sl = max(h[i], h[i - 1]) + 0.25 * ai
                rows.append(dict(entry_ts=dec, side=-1, sl=sl, tp=0.0, risk=abs(sl - c[i]), atr=ai,
                                 exit_ts=0, max_hold=96 * M15, trail=1, ref=c[i]))
    if not rows: return None
    ev = mk_ev(np.array([r["entry_ts"] for r in rows]), np.array([r["side"] for r in rows]),
               sl=np.array([r["sl"] for r in rows]), tp=0.0,
               exit_ts=np.zeros(len(rows), dtype=np.int64),
               max_hold_ms=np.array([r["max_hold"] for r in rows], dtype=np.int64),
               trail_on=1.0, trail_start_r=0.5,
               trail_dist_r=np.array([2.5 * r["atr"] / max(r["risk"], 1e-9) for r in rows]),
               trail_lock=0.0, clear_tp_on_trail=0.0, mgmt_tick=1,
               ref=np.array([r["ref"] for r in rows]))
    return ev


def meanrev_events(m5, sym):
    b = resample_m5(m5, 15)
    ts = b["ts"].astype(np.int64); o = b["o"].astype(float); h = b["h"].astype(float); l = b["l"].astype(float); c = b["c"].astype(float)
    atr = atr_sma(h, l, c, 14)
    rsi = rsi_wilder(c, 14)
    e200 = ema(c, 200)
    hf = h1_h4_series(m5, sym)
    rows = []
    for i in range(210, len(ts) - 1):
        dec = int(ts[i] + M15)
        j4 = _last_closed(hf["ts4"], 4 * HOUR, dec)
        if j4 < 0: continue
        tr = 1 if hf["e4f"][j4] > hf["e4s"][j4] else (-1 if hf["e4f"][j4] < hf["e4s"][j4] else 0)
        if tr == 0 or not np.isfinite(atr[i]) or not np.isfinite(rsi[i]): continue
        side = 0
        if tr == 1 and rsi[i] < 35.0 and c[i] > e200[i]: side = 1
        elif tr == -1 and rsi[i] > 65.0 and c[i] < e200[i]: side = -1
        if side == 0: continue
        sw = slice(i - 6, i)  # M15 shifts 2..7 relative to last closed bar i
        swH = h[sw].max(); swL = l[sw].min()
        sl = (swL - 0.2 * atr[i]) if side > 0 else (swH + 0.2 * atr[i])
        risk = abs(c[i] - sl)
        if risk < 0.4 * atr[i] or risk > 6.0 * atr[i]: continue
        tp = c[i] + side * 3.0 * risk
        rows.append(dict(entry_ts=dec, side=side, sl=sl, tp=tp, max_hold=48 * HOUR, ref=c[i]))
    if not rows: return None
    ev = mk_ev(np.array([r["entry_ts"] for r in rows]), np.array([r["side"] for r in rows]),
               sl=np.array([r["sl"] for r in rows]), tp=np.array([r["tp"] for r in rows]),
               exit_ts=np.zeros(len(rows), dtype=np.int64),
               max_hold_ms=np.array([r["max_hold"] for r in rows], dtype=np.int64),
               ref=np.array([r["ref"] for r in rows]))
    return ev


def orb_events(m5, sym):
    b1 = resample_m5(m5, 60)
    ts = b1["ts"].astype(np.int64); o = b1["o"].astype(float); h = b1["h"].astype(float); l = b1["l"].astype(float); c = b1["c"].astype(float)
    atr = atr_sma(h, l, c, 14)
    hf = h1_h4_series(m5, sym)
    rows = []
    rh = rl = None; day_key = None; done_buy = set(); done_sell = set()
    for i in range(20, len(ts) - 1):
        import datetime as dt
        t = int(ts[i]); uh = dt.datetime.fromtimestamp(t / 1000, dt.timezone.utc).hour
        dk = t // DAY
        if uh == 13:
            rh = h[i]; rl = l[i]; day_key = dk
            continue
        if uh <= 13 or uh >= 20: continue
        if day_key != dk or rh is None or rl is None or rh <= rl: continue
        if not np.isfinite(atr[i]) or atr[i] <= 0: continue
        dec = int(t + HOUR)
        j4 = _last_closed(hf["ts4"], 4 * HOUR, dec)
        if j4 < 0: continue
        trend = 1 if hf["e4f"][j4] > hf["e4s"][j4] else (-1 if hf["e4f"][j4] < hf["e4s"][j4] else 0)
        if trend == 0: continue
        buf = 0.05 * atr[i]
        window_end = int(dk * DAY + 20 * HOUR)
        side = 0
        if trend == 1 and c[i] > rh + buf and c[i - 1] <= rh + buf and dk not in done_buy:
            side = 1; done_buy.add(dk)
        elif trend == -1 and c[i] < rl - buf and c[i - 1] >= rl - buf and dk not in done_sell:
            side = -1; done_sell.add(dk)
        if side == 0: continue
        sl = (rl - 0.2 * atr[i]) if side > 0 else (rh + 0.2 * atr[i])
        risk = abs(c[i] - sl)
        if risk < 0.3 * atr[i] or risk > 5.0 * atr[i]: continue
        tp = c[i] + side * 3.0 * risk
        rows.append(dict(entry_ts=dec, side=side, sl=sl, tp=tp, ref=c[i]))
    if not rows: return None
    ev = mk_ev(np.array([r["entry_ts"] for r in rows]), np.array([r["side"] for r in rows]),
               sl=np.array([r["sl"] for r in rows]), tp=np.array([r["tp"] for r in rows]),
               exit_ts=np.zeros(len(rows), dtype=np.int64),
               max_hold_ms=np.full(len(rows), 9 * HOUR, dtype=np.int64),
               ref=np.array([r["ref"] for r in rows]))
    return ev


def main():
    out = []
    sym = "XAUUSD"
    m5 = load_m5(sym)
    for name, fn in (("TrendPullbackATR", trend_events), ("MeanRevRSI", meanrev_events), ("ORB13UTC", orb_events)):
        ev = fn(m5, sym)
        if ev is None:
            out.append(f"{name}: no events"); print(out[-1]); continue
        tr = sim_p4(ev, sym)
        n = len(ev["entry_ts"])
        line = fmt_p4(f"QN {name}", tr)
        k5, net5, pf5 = drop_top5(tr)
        out.append(f"{line} | events={n} filled={len(tr)} drop5={net5:+.1f}R PF={pf5:.2f}")
        print(out[-1], flush=True)
        # stress 1.5x/2x
        base = COST[sym]
        for mult in (1.5, 2.0):
            c = dict(extra_spread=(mult - 1) * base["stress_spread"], slip_entry=base["slip_entry"] * mult,
                     slip_exit=base["slip_exit"] * mult, comm_round_turn=base["comm_round_turn"] * mult)
            tr2 = sim_p4(ev, sym, cost=c)
            out.append("  stress%.1fx " % mult + fmt_p4("", tr2))
            print(out[-1], flush=True)
    open(os.path.join(RES, "qn_engines_forensic.txt"), "w", encoding="utf-8").write("\n".join(out) + "\n")


if __name__ == "__main__":
    main()
