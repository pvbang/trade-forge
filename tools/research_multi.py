#!/usr/bin/env python3
"""Multi-year research harness on dumped M15 bars (research-only).
Loads 2022-2025 history (model=1) + 2026 dump; correct server->UTC (Vantage UTC+2/+3 EU DST).
Evaluates entries with realistic spread/commission and reports per-period stats.
"""
import csv, calendar, statistics
from datetime import datetime, timedelta

def last_sunday(y, m):
    d = datetime(y, m, 31)
    while d.weekday() != 6:
        d -= timedelta(days=1)
    return d.replace(hour=1)

def server_to_utc(t):
    y = t.year
    dst = last_sunday(y, 3) <= t - timedelta(hours=1) < last_sunday(y, 10)
    return t - timedelta(hours=3 if dst else 2)

def load(path):
    out = []
    for r in csv.DictReader(open(path)):
        if not r["time"]:
            continue
        t = datetime.strptime(r["time"], "%Y.%m.%d %H:%M:%S")
        out.append(dict(t=t, utc=server_to_utc(t), o=float(r["open"]), h=float(r["high"]),
                        l=float(r["low"]), c=float(r["close"]), v=int(r["tick_volume"]), sp=int(r["spread"])))
    return out

def load_all():
    a = load("research/data/xau_M15_2022_2025.csv")
    b = load("research/data/xau_M15.csv")
    seen = set()
    out = []
    for x in a + b:
        if x["t"] in seen:
            continue
        seen.add(x["t"])
        out.append(x)
    out.sort(key=lambda x: x["t"])
    return out

M15 = load_all()
N = len(M15)
UTC = [b["utc"] for b in M15]
CLOSE = [b["c"] for b in M15]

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
    out = [None]*len(bars); trs = []; prev = None; s = 0.0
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

def rsi(closes, p=14):
    out = [None]*len(closes); ag = al = 0.0
    for i in range(1, len(closes)):
        ch = closes[i]-closes[i-1]
        if i <= p:
            ag += max(ch, 0); al += max(-ch, 0)
            if i == p:
                ag /= p; al /= p; out[i] = 100*ag/(ag+al) if ag+al > 0 else 50
        else:
            ag = (ag*(p-1)+max(ch, 0))/p; al = (al*(p-1)+max(-ch, 0))/p
            out[i] = 100*ag/(ag+al) if ag+al > 0 else 50
    return out

ATR = atr(M15, 14)
ATR50 = atr(M15, 50)
EMA20 = ema(CLOSE, 20)
EMA50 = ema(CLOSE, 50)
EMA200 = ema(CLOSE, 200)
RSI14 = rsi(CLOSE, 14)

# H1 aggregates (UTC hour)
H1 = []
cur = None
for i, b in enumerate(M15):
    key = UTC[i].strftime("%Y%m%d%H")
    if key != cur:
        H1.append(dict(t=UTC[i], o=b["o"], h=b["h"], l=b["l"], c=b["c"]))
        cur = key
    else:
        H1[-1]["h"] = max(H1[-1]["h"], b["h"]); H1[-1]["l"] = min(H1[-1]["l"], b["l"]); H1[-1]["c"] = b["c"]
H1C = [x["c"] for x in H1]
H1E50 = ema(H1C, 50); H1E100 = ema(H1C, 100); H1E20 = ema(H1C, 20)
H1E50_hist = Dummy = None
h1_idx = []
hi = -1
for i in range(N):
    while hi+1 < len(H1) and H1[hi+1]["t"] + timedelta(hours=1) <= UTC[i]:
        hi += 1
    h1_idx.append(hi)
H1ATR = atr(H1, 14)

# Daily aggregate levels (UTC day)
D1 = {}
for i, b in enumerate(M15):
    d = UTC[i].date()
    a = D1.setdefault(d, dict(h=-1e9, l=1e9, ah=-1e9, al=1e9))
    a["h"] = max(a["h"], b["h"]); a["l"] = min(a["l"], b["l"])
    if UTC[i].hour < 7:
        a["ah"] = max(a["ah"], b["h"]); a["al"] = min(a["al"], b["l"])
DAYS = sorted(D1)
DAY_IDX = {d: k for k, d in enumerate(DAYS)}

def h1_at(i):
    return h1_idx[i]

def pd_levels(i):
    k = DAY_IDX[UTC[i].date()]
    if k == 0:
        return None, None
    p = D1[DAYS[k-1]]
    return p["h"], p["l"]

COST_PER_LOT_SIDE = 0.6
LOT = 0.10

def simulate(entries, rr=2.0, max_bars=48, time_stop_hour=None, label="", be_r=None, trail=None, spread_extra=0.0):
    trades = []
    entries = sorted(entries, key=lambda e: e[0])
    last_exit = -1
    for (si, d, sl, tag) in entries:
        ei = si + 1
        if ei <= last_exit or ei >= N-1:
            continue
        b = M15[ei]
        sp = b["sp"]*0.01 + spread_extra
        entry = b["o"] + (sp if d > 0 else 0.0)
        risk = abs(entry - sl)
        if risk <= 0 or risk > 120:
            continue
        tp = entry + d*rr*risk
        cur_sl = sl; be_done = False
        exit_i = None; exit_price = None; reason = ""
        for j in range(ei, min(N, ei+max_bars+1)):
            bj = M15[j]
            if j > ei:
                if d > 0 and bj["l"] <= cur_sl:
                    exit_i, exit_price, reason = j, cur_sl, "SL"; break
                if d < 0 and bj["h"] >= cur_sl:
                    exit_i, exit_price, reason = j, cur_sl, "SL"; break
                if d > 0 and bj["h"] >= tp:
                    exit_i, exit_price, reason = j, tp, "TP"; break
                if d < 0 and bj["l"] <= tp:
                    exit_i, exit_price, reason = j, tp, "TP"; break
                close_ = bj["c"]; prof = (close_-entry)*d
                if be_r and not be_done and prof >= be_r*risk:
                    cur_sl = entry + d*0.05*risk; be_done = True
                if trail and ATR[j] and prof >= trail[0]*risk:
                    new_sl = close_ - d*trail[1]*ATR[j]
                    if d > 0 and new_sl > cur_sl: cur_sl = new_sl
                    if d < 0 and new_sl < cur_sl: cur_sl = new_sl
            if time_stop_hour is not None and UTC[j].hour >= time_stop_hour:
                exit_i = min(j+1, N-1); exit_price = M15[exit_i]["o"]; reason = "TIME"; break
        if exit_i is None:
            exit_i = min(N-1, ei+max_bars); exit_price = M15[exit_i]["c"]; reason = "TIMEOUT"
        sp_exit = M15[min(exit_i, N-1)]["sp"]*0.01 + spread_extra
        if d < 0:
            exit_price -= sp_exit
        gross = (exit_price - entry)*d
        comm = 2*COST_PER_LOT_SIDE*LOT
        net = gross*LOT*100 - comm
        risk_usd = risk*LOT*100
        R = net/risk_usd if risk_usd > 0 else 0
        trades.append(dict(tag=tag, dir=d, open_t=UTC[ei], close_t=UTC[min(exit_i, N-1)], R=R, net=net, reason=reason))
        last_exit = exit_i
    simulate.last_trades = trades
    return summarize(trades, label)

def summarize(trades, label):
    if not trades:
        return dict(label=label, n=0)
    def stats(ts):
        if not ts: return dict(n=0)
        Rs = [t["R"] for t in ts]
        wins = [r for r in Rs if r > 0]; losses = [r for r in Rs if r <= 0]
        pf = sum(wins)/abs(sum(losses)) if losses and sum(losses) != 0 else 99
        eq = 1.0; peak = 1.0; mdd = 0.0
        for r in Rs:
            eq *= (1 + 0.005*r); peak = max(peak, eq); mdd = max(mdd, (peak-eq)/peak)
        return dict(n=len(Rs), wr=round(100*len(wins)/len(Rs), 1), avgR=round(sum(Rs)/len(Rs), 3),
                    pf=round(pf, 2), sumR=round(sum(Rs), 1), mdd_pct=round(100*mdd, 1))
    overall = stats(trades)
    overall["label"] = label
    years = {}
    for y in range(2022, 2027):
        if y == 2026:
            years["2026d"] = stats([t for t in trades if t["open_t"].year == 2026 and t["open_t"].month <= 8])
            years["2026p"] = stats([t for t in trades if t["open_t"].year == 2026 and t["open_t"].month > 8])
        else:
            years[y] = stats([t for t in trades if t["open_t"].year == y])
    overall["years"] = years
    return overall

def fmt(res):
    if res.get("n", 0) == 0:
        return f"{res['label']:38s} n=0"
    ys = " ".join(f"{y}:{res['years'][y].get('pf','-')}({res['years'][y].get('n',0)})" for y in list(range(2022, 2026)) + ["2026d", "2026p"] if y in res["years"] and res["years"][y].get("n", 0) > 0)
    return (f"{res['label']:38s} n={res['n']:4d} wr={res['wr']:5.1f} avgR={res['avgR']:+.3f} pf={res['pf']:5.2f} "
            f"sumR={res['sumR']:7.1f} mdd={res['mdd_pct']:5.1f}% | {ys}")
