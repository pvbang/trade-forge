#!/usr/bin/env python3
"""Offline research simulator on dumped M15 bars (research-only, not the production harness).
Fills at next bar open with spread; conservative SL-first intrabar; fixed R accounting.
Usage: python tools/research_sim.py
"""
import csv, math, statistics
from datetime import datetime

def load(f):
    out = []
    for r in csv.DictReader(open(f)):
        if not r["time"]:
            continue
        out.append(dict(t=datetime.strptime(r["time"], "%Y.%m.%d %H:%M:%S"),
                        o=float(r["open"]), h=float(r["high"]), l=float(r["low"]),
                        c=float(r["close"]), v=int(r["tick_volume"]), sp=int(r["spread"])))
    return out

M15 = load("research/data/xau_M15.csv")
# UTC time: server = UTC+2 (winter) / +3 (EU summer). 2026 DST: Mar 29 -> Oct 25.
def utc_of(t):
    from datetime import timedelta
    dst = (t.month > 3 and t.month < 10) or (t.month == 3 and t.day >= 29) or (t.month == 10 and t.day < 25)
    return t - timedelta(hours=3 if dst else 2)

UTC = [utc_of(b["t"]) for b in M15]
N = len(M15)

def ema(vals, period):
    out = [None]*len(vals); k = 2.0/(period+1); e = None
    for i, v in enumerate(vals):
        if e is None:
            if i >= period-1:
                e = sum(vals[i-period+1:i+1])/period
        else:
            e = v*k + e*(1-k)
        out[i] = e
    return out

def atr(bars, period=14):
    out = [None]*len(bars); trs = []
    prev = None; s = 0.0
    for i, b in enumerate(bars):
        tr = b["h"]-b["l"] if prev is None else max(b["h"]-b["l"], abs(b["h"]-prev), abs(b["l"]-prev))
        trs.append(tr)
        if i >= period-1:
            if i == period-1:
                s = sum(trs[-period:])
            else:
                s = s - trs[-period-1] + tr
            out[i] = s/period
        prev = b["c"]
    return out

CLOSE = [b["c"] for b in M15]
ATR = atr(M15, 14)
EMA20 = ema(CLOSE, 20)
EMA50 = ema(CLOSE, 50)
# H1 aggregates from M15: completed H1 bars by UTC hour
H1 = []
cur_h = None
for i, b in enumerate(M15):
    h = UTC[i].strftime("%Y%m%d%H")
    if h != cur_h:
        H1.append(dict(t=UTC[i], o=b["o"], h=b["h"], l=b["l"], c=b["c"], ci=i))
        cur_h = h
    else:
        H1[-1]["h"] = max(H1[-1]["h"], b["h"]); H1[-1]["l"] = min(H1[-1]["l"], b["l"]); H1[-1]["c"] = b["c"]
# last closed H1 index per M15 bar
H1C = [x["c"] for x in H1]
H1E50 = ema(H1C, 50); H1E100 = ema(H1C, 100)
h1_last_closed = []
hi = -1
for i in range(N):
    # H1 bar is closed for decisions if its hour end <= current bar open time
    while hi+1 < len(H1) and H1[hi+1]["t"] + __import__("datetime").timedelta(hours=1) <= UTC[i]:
        hi += 1
    h1_last_closed.append(hi)

COST_PER_LOT_SIDE = 0.6      # commission $ per lot per side (from tester: -0.06 on 0.01 lot)
LOT = 0.10                   # fixed sim lot for R calc (normalized later)

def simulate(entries, rr=1.5, sl_buf_atr=None, max_bars=32, be_r=None, trail=None, time_stop_hour=None, label=""):
    """entries: list of (signal_idx, dir, sl_price, tag). Enter at open of signal_idx+1 with spread.
    Returns summary dict + per-trade list. R = net PnL / initial risk_usd (for fixed LOT)."""
    trades = []
    # avoid overlapping trades (one at a time globally) processed chronologically
    entries = sorted(entries)
    last_exit_idx = -1
    for (si, d, sl, tag) in entries:
        if si+1 <= last_exit_idx or si+1 >= N-1:
            continue
        ei = si+1
        b = M15[ei]
        sp = b["sp"]*0.01
        entry = b["o"] + (sp if d > 0 else 0.0)
        risk = abs(entry - sl)
        if risk <= 0 or risk > 60:
            continue
        tp = entry + d*rr*risk
        cur_sl = sl
        max_c = max(0, int(risk*len(M15)/1e9))
        # simulate
        exit_i = None; exit_price = None; reason = ""
        be_done = False
        for j in range(ei, min(N, ei+max_bars+1)):
            bj = M15[j]
            if j > ei:
                # SL first (conservative)
                if d > 0 and bj["l"] <= cur_sl:
                    exit_i, exit_price, reason = j, cur_sl - 0.0, "SL"; break
                if d < 0 and bj["h"] >= cur_sl:
                    exit_i, exit_price, reason = j, cur_sl, "SL"; break
                if d > 0 and bj["h"] >= tp:
                    exit_i, exit_price, reason = j, tp, "TP"; break
                if d < 0 and bj["l"] <= tp:
                    exit_i, exit_price, reason = j, tp, "TP"; break
                # BE / trail update at bar close
                close_ = bj["c"]
                prof = (close_ - entry)*d
                if be_r and not be_done and prof >= be_r*risk:
                    cur_sl = entry + d*0.05*risk
                    be_done = True
                if trail and ATR[j] and prof >= trail[0]*risk:
                    new_sl = close_ - d*trail[1]*ATR[j]
                    if d > 0 and new_sl > cur_sl: cur_sl = new_sl
                    if d < 0 and new_sl < cur_sl: cur_sl = new_sl
            if time_stop_hour is not None and UTC[j].hour >= time_stop_hour:
                exit_i, exit_price, reason = j+1 if j+1 < N else j, M15[min(j+1, N-1)]["o"], "TIME"; break
        if exit_i is None:
            exit_i = min(N-1, ei+max_bars)
            exit_price = M15[exit_i]["c"]; reason = "TIMEOUT"
        # apply exit spread: buy closes at bid => exit_price as is; sell closes at ask => +spread
        sp_exit = M15[min(exit_i, N-1)]["sp"]*0.01
        if d < 0:
            exit_price -= sp_exit  # sell entry at bid (no +spread), close at ask
        else:
            pass
        gross = (exit_price - entry)*d
        comm = 2*COST_PER_LOT_SIDE*LOT
        net_usd = gross*LOT*100 - comm
        risk_usd = risk*LOT*100
        R = net_usd/risk_usd if risk_usd > 0 else 0
        trades.append(dict(tag=tag, dir=d, entry_t=UTC[ei], exit_t=UTC[min(exit_i, N-1)], R=R, net=net_usd, reason=reason))
        last_exit_idx = exit_i
    simulate.last_trades = trades
    return summarize(trades, label)

def summarize(trades, label):
    if not trades:
        return dict(label=label, n=0)
    Rs = [t["R"] for t in trades]
    wins = [r for r in Rs if r > 0]
    losses = [r for r in Rs if r <= 0]
    pf = sum(wins)/abs(sum(losses)) if losses and sum(losses) != 0 else 99
    # equity with 0.5% risk per trade
    eq = 1.0; peak = 1.0; mdd = 0.0
    for r in Rs:
        eq *= (1 + 0.005*r); peak = max(peak, eq); mdd = max(mdd, (peak-eq)/peak)
    return dict(label=label, n=len(Rs), wr=round(100*len(wins)/len(Rs), 1), avgR=round(sum(Rs)/len(Rs), 3),
                pf=round(pf, 2), sumR=round(sum(Rs), 1), mdd_pct=round(100*mdd, 1))

def session_utc(t):
    h = t.hour
    if h < 7: return "A"
    if h < 12: return "L"
    if h < 16: return "O"
    if h < 21: return "N"
    return "R"

def is_dev(i):
    return UTC[i] < datetime(2026, 9, 1)

def main():
    # precompute daily levels (PDH/PDL) and Asian range per UTC day
    pdh = [None]*N; pdl = [None]*N; asian_h = [None]*N; asian_l = [None]*N
    days = {}
    for i, t in enumerate(UTC):
        if not is_dev(i): continue
        key = t.date()
        d = days.setdefault(key, dict(h=-1e9, l=1e9, ah=-1e9, al=1e9))
        d["h"] = max(d["h"], M15[i]["h"]); d["l"] = min(d["l"], M15[i]["l"])
        if t.hour < 7:  # bar starting before 07:00 contributes? use bar whose close <= 07:00 => start hour < 6:45
            d["ah"] = max(d["ah"], M15[i]["h"]); d["al"] = min(d["al"], M15[i]["l"])
    keys = sorted(days)
    prev = None
    for i, t in enumerate(UTC):
        key = t.date()
        d = days.get(key)
        if d is None: continue
        p = days.get(keys[keys.index(key)-1]) if keys.index(key) > 0 else None
        if p:
            pdh[i] = p["h"]; pdl[i] = p["l"]
        if t.hour >= 7 and t.hour < 21:
            ah = asian_h_prev_day if False else None
        # current day asian range valid after 07:00 UTC (use bars with hour <=6)
        if t.hour >= 7: asian_h[i] = d["ah"]; asian_l[i] = d["al"]

    # ---------- Strategy 1: Trend pullback (H1 EMA bias + M15 pullback)
    def strat_trend(use_bias=True, rr=2.0, buf=0.25, maxext=1.5, sess=(7,20)):
        out = []
        last_sig = -10
        for i in range(60, N-1):
            if not is_dev(i): continue
            t = UTC[i]; h = t.hour
            if h < sess[0] or h >= sess[1]: continue
            if ATR[i] is None or EMA20[i] is None: continue
            if ATR[i] < 1.0: continue
            k = h1_last_closed[i]
            bias = 0
            if use_bias and k >= 4 and H1E50[k] and H1E100[k] and H1E50[k-4]:
                if H1C[k] > H1E50[k] and H1E50[k] > H1E100[k] and H1E50[k] > H1E50[k-4]: bias = 1
                elif H1C[k] < H1E50[k] and H1E50[k] < H1E100[k] and H1E50[k] < H1E50[k-4]: bias = -1
            elif not use_bias:
                bias = 1 if EMA20[i] > EMA50[i] else -1
            if bias == 0: continue
            b = M15[i]; p = M15[i-1]
            if bias > 0:
                if p["l"] <= EMA20[i-1] and b["c"] > b["o"] and b["c"] > EMA20[i] and (b["c"]-EMA20[i]) <= maxext*ATR[i] and b["c"] > p["h"]:
                    sl = min(b["l"], p["l"]) - buf*ATR[i]
                    out.append((i, 1, sl, "trend")); last_sig = i
            else:
                if p["h"] >= EMA20[i-1] and b["c"] < b["o"] and b["c"] < EMA20[i] and (EMA20[i]-b["c"]) <= maxext*ATR[i] and b["c"] < p["l"]:
                    sl = max(b["h"], p["h"]) + buf*ATR[i]
                    out.append((i, -1, sl, "trend")); last_sig = i
        return out

    # ---------- Strategy 2: sweep of Asian high/low or PDH/PDL
    def strat_sweep(mode="asian", rr=1.5, buf=0.25, wick=0.35, sess=(7,20), need_reclaim=True, confirm=True):
        out = []
        swept = {}
        for i in range(60, N-1):
            if not is_dev(i): continue
            t = UTC[i]; h = t.hour
            if h < sess[0] or h >= sess[1]: continue
            if ATR[i] is None or ATR[i] < 1.0: continue
            key = t.date()
            sw = swept.setdefault(key, set())
            b = M15[i]; rng = b["h"]-b["l"]
            if rng <= 0 or b["c"]==b["o"] and rng < 1e-9: continue
            uw = b["h"]-max(b["o"], b["c"]); lw = min(b["o"], b["c"])-b["l"]
            levels = []
            if mode in ("asian","both") and asian_h[i] is not None and t.hour >= 7:
                levels.append(("AH", asian_h[i], -1)); levels.append(("AL", asian_l[i], 1))
            if mode in ("pd","both") and pdh[i] is not None:
                levels.append(("PH", pdh[i], -1)); levels.append(("PL", pdl[i], 1))
            for name, lvl, d in levels:
                if (name, d) in sw: continue
                if d < 0 and b["h"] > lvl:
                    sw.add((name, d))
                    rej = b["c"] < lvl and (uw/rng >= wick if need_reclaim else True)
                    if rej and (not confirm or b["c"] < b["o"]):
                        sl = b["h"] + buf*ATR[i]; out.append((i, -1, sl, "sw_"+name))
                if d > 0 and b["l"] < lvl:
                    sw.add((name, d))
                    rej = b["c"] > lvl and (lw/rng >= wick if need_reclaim else True)
                    if rej and (not confirm or b["c"] > b["o"]):
                        sl = b["l"] - buf*ATR[i]; out.append((i, 1, sl, "sw_"+name))
        return out

    # ---------- Strategy 3: ORB London
    def strat_orb(rr=1.5, mins=30, endh=12, buf=0.1, slbuf=0.2, minr=0.3, maxr=3.0, dir_mode="both"):
        out = []
        orh = {}; orl = {}
        done = {}
        for i in range(60, N-1):
            if not is_dev(i): continue
            t = UTC[i]
            if t.hour < 7 or t.hour >= endh: continue
            if ATR[i] is None or ATR[i] < 1.0: continue
            key = t.date()
            mod = t.hour*60 + t.minute
            if 7*60 < mod <= 7*60+mins:
                orh[key] = max(orh.get(key, -1e9), M15[i]["h"]); orl[key] = min(orl.get(key, 1e9), M15[i]["l"])
                continue
            if mod <= 7*60+mins or key not in orh: continue
            rng = orh[key]-orl[key]
            if rng < minr*ATR[i] or rng > maxr*ATR[i]: continue
            done_set = done.setdefault(key, set())
            b = M15[i]
            if "L" not in done_set and b["c"] > orh[key] + buf*ATR[i] and b["c"] > b["o"]:
                done_set.add("L"); out.append((i, 1, orl[key]-slbuf*ATR[i], "orb"))
            if "S" not in done_set and b["c"] < orl[key] - buf*ATR[i] and b["c"] < b["o"]:
                done_set.add("S"); out.append((i, -1, orh[key]+slbuf*ATR[i], "orb"))
        return out

    # ---------- Strategy 4: Asian range breakout (momentum continuation)
    def strat_asian_break(rr=1.5, buf=0.0, slbuf=0.2, minr=0.5, maxr=4.0, sess=(7,14)):
        out = []; done = {}
        for i in range(60, N-1):
            if not is_dev(i): continue
            t = UTC[i]
            if t.hour < sess[0] or t.hour >= sess[1]: continue
            if asian_h[i] is None or ATR[i] is None or ATR[i] < 1.0: continue
            rng = asian_h[i]-asian_l[i]
            if rng <= 0 or rng < minr*ATR[i] or rng > maxr*ATR[i]: continue
            key = t.date()
            ds = done.setdefault(key, set())
            b = M15[i]
            if "L" not in ds and b["c"] > asian_h[i] + buf*ATR[i] and b["c"] > b["o"]:
                ds.add("L"); out.append((i, 1, asian_l[i] - slbuf*ATR[i], "arb"))
            if "S" not in ds and b["c"] < asian_l[i] - buf*ATR[i] and b["c"] < b["o"]:
                ds.add("S"); out.append((i, -1, asian_h[i] + slbuf*ATR[i], "arb"))
        return out

    print("=== Trend pullback (with H1 bias), rr 1.5/2.0, BE 1R, maxbars 48")
    for rr in (1.5, 2.0, 2.5):
        e = strat_trend(True, rr)
        print(simulate(e, rr=rr, max_bars=48, be_r=1.0, label=f"trend_bias_rr{rr}"))
        print("   no-bias:", simulate(strat_trend(False, rr), rr=rr, max_bars=48, be_r=1.0, label="trend_nobias"))
    print("=== Sweep Asian only")
    for rr in (1.0, 1.5, 2.0):
        e = strat_sweep("asian", rr)
        print(simulate(e, rr=rr, max_bars=32, label=f"sweep_asian_rr{rr}"), " n_sig=", len(e))
    print("=== Sweep PDH/PDL")
    for rr in (1.0, 1.5, 2.0):
        e = strat_sweep("pd", rr)
        print(simulate(e, rr=rr, max_bars=32, label=f"sweep_pd_rr{rr}"), " n_sig=", len(e))
    print("=== Sweep both")
    for rr in (1.5, 2.0):
        e = strat_sweep("both", rr)
        print(simulate(e, rr=rr, max_bars=32, label=f"sweep_both_rr{rr}"), " n_sig=", len(e))
    print("=== ORB")
    for rr in (1.0, 1.5, 2.0):
        e = strat_orb(rr)
        print(simulate(e, rr=rr, max_bars=32, label=f"orb_rr{rr}"), " n_sig=", len(e))
    print("=== Asian range breakout (momentum)")
    for rr in (1.0, 1.5, 2.0):
        e = strat_asian_break(rr)
        print(simulate(e, rr=rr, max_bars=32, be_r=1.0, label=f"arb_rr{rr}"), " n_sig=", len(e))

if __name__ == "__main__":
    main()
