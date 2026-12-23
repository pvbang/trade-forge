#!/usr/bin/env python3
"""Focused scan: late-day/Asia drift long + US opening-range short + big-candle fade, with MAE/MFE."""
import pandas as pd, numpy as np, sys
sys.stdout.reconfigure(encoding="utf-8", errors="replace")
sys.path.insert(0, "tools")
from deep_event_study import load, add_features

COST = 0.13
df = load(["research/data/xau_M15_2019_2021.csv","research/data/xau_M15_2022_2025.csv","research/data/xau_M15.csv"])
df = add_features(df)
o,h,l,c = df["open"].values, df["high"].values, df["low"].values, df["close"].values
atr = df["atr"].values; ar = df["atr_ratio"].values; ema200 = df["ema200"].values; ema50=df["ema50"].values
utc = df["utc"].values; years = df["year"].values; mon = df["utc"].dt.month.values; hour=df["hour"].values; minute=df["minute"].values
wd = df["weekday"].values
n = len(df)

def stats(mask, d, k, label, show_years=False):
    idx = np.where(mask)[0]; idx = idx[(idx>=1)&(idx+k<n)]
    if len(idx) < 40: return
    e = o[idx+1]; x = c[idx+k]
    pnl = (x-e)*d - COST
    # MAE/MFE in $/oz over k bars
    mae = np.array([ (e[j]-l[idx[j]+1:idx[j]+k+1].min()) if d>0 else (h[idx[j]+1:idx[j]+k+1].max()-e[j]) for j in range(len(idx)) ])
    mfe = np.array([ (h[idx[j]+1:idx[j]+k+1].max()-e[j]) if d>0 else (e[j]-l[idx[j]+1:idx[j]+k+1].min()) for j in range(len(idx)) ])
    ys = years[idx]
    per = []
    for y in range(2019, 2027):
        m = ys==y
        if m.sum()==0: per.append("  -  ")
        else: per.append(f"{pnl[m].mean():+.2f}")
    ym = df["ym"].values[idx]
    d26 = (ym>=202601)&(ym<=202608); p26=(ym>=202609)
    seg = f"19-21:{pnl[ys<=2021].mean():+.2f} 22-25:{pnl[(ys>=2022)&(ys<=2025)].mean():+.2f} 26d:{pnl[d26].mean():+.2f} 26p:{pnl[p26].mean():+.2f}"
    print(f"{label:46s} n={len(idx):4d} mean={pnl.mean():+.3f} wr={100*(pnl>0).mean():4.1f}% mae={mae.mean():5.2f} mfe={mfe.mean():5.2f} | {seg} | {' '.join(per)}")

print("=== A. night-drift LONG: entry offsets & horizons (UTC) ===")
for hr in (20,21,22,23):
    for mn in (0,15,30,45):
        for k in (4,8,12,16):
            m = (hour==hr)&(minute==mn)
            stats(m, 1, k, f"LONG {hr:02d}:{mn:02d} k={k}")

print("\n=== A2. night-drift LONG 22:00/22:15 filtered (k=8) ===")
for mn in (0,15,30,45):
    base = (hour==22)&(minute==mn)
    for name, f in [("all", np.ones(n,bool)), ("ar<1", ar<1.0), ("ar>=1", ar>=1.0), ("c>ema200", c>ema200), ("c<ema200", c<ema200),
                    ("c>ema50", c>ema50), ("dow 0-3", wd<=3), ("dow 4", wd==4)]:
        stats(base & f, 1, 8, f"22:{mn:02d} {name}")
print("\n=== A3. 21:00/21:30 filters (k=8) ===")
for mn in (0,30):
    base = (hour==21)&(minute==mn)
    for name, f in [("all", np.ones(n,bool)), ("ar<1", ar<1.0), ("c>ema200", c>ema200), ("c<ema200", c<ema200), ("dow<=2", wd<=2)]:
        stats(base & f, 1, 8, f"21:{mn:02d} {name}")
print("\n=== A4. SHORT at night? 22:00 short k=8 ===")
stats((hour==22)&(minute==0), -1, 8, "SHORT 22:00 k=8")

print("\n=== B. US opening range (09:30 ET DST-aware) first 30m ===")
# ET time via tz
utc_idx = pd.DatetimeIndex(df["utc"])
et = utc_idx.tz_localize("UTC").tz_convert("America/New_York")
eth = et.hour.values; etm = et.minute.values
etd = et.date
mod = eth*60+etm
m_open = 9*60+30
orh = {}; orl = {}
for i in range(n):
    mm = mod[i]; d = etd[i]
    if m_open < mm <= m_open+30:
        cur = orh.get(d, [-1e9,1e9]); cur[0]=max(cur[0],h[i]); cur[1]=min(cur[1],l[i]); orh[d]=cur
doneL=set(); doneS=set(); ev_s=[]; ev_l=[]
for i in range(n):
    d = etd[i]; mm = mod[i]
    if d not in orh or not (m_open+30 < mm < m_open+30+240): continue
    if d not in doneS and l[i] < orl.get(d, orh[d][1]) and c[i] < orh[d][1]:
        pass
    if d not in doneS and l[i] < orh[d][1] and c[i] < orh[d][1] and c[i] < o[i]:
        doneS.add(d); ev_s.append(i)
    if d not in doneL and h[i] > orh[d][0] and c[i] > orh[d][0] and c[i] > o[i]:
        doneL.add(d); ev_l.append(i)
def stats_idx(idxs, d, k, label):
    idx = np.array([i for i in idxs if i+k < n-1], int)
    if len(idx) < 40: return
    e = o[idx+1]; x = c[idx+k]; pnl = (x-e)*d - COST
    mae = np.array([ (e[j]-l[idx[j]+1:idx[j]+k+1].min()) if d>0 else (h[idx[j]+1:idx[j]+k+1].max()-e[j]) for j in range(len(idx)) ])
    mfe = np.array([ (h[idx[j]+1:idx[j]+k+1].max()-e[j]) if d>0 else (e[j]-l[idx[j]+1:idx[j]+k+1].min()) for j in range(len(idx)) ])
    ys = years[idx]; ym = df["ym"].values[idx]
    per = " ".join(f"{y}:{pnl[ys==y].mean():+.2f}" for y in range(2019,2027) if (ys==y).sum())
    print(f"{label:40s} n={len(idx):4d} mean={pnl.mean():+.3f} wr={100*(pnl>0).mean():4.1f}% mae={mae.mean():5.2f} mfe={mfe.mean():5.2f} | 19-21:{pnl[ys<=2021].mean():+.2f} 22-25:{pnl[(ys>=2022)&(ys<=2025)].mean():+.2f} 26d:{pnl[(ym>=202601)&(ym<=202608)].mean():+.2f} 26p:{pnl[ym>=202609].mean():+.2f} | {per}")
for k in (4,8,12,16):
    stats_idx(ev_s, -1, k, f"ET-OR 09:30 SHORT break k={k}")
    stats_idx(ev_l, 1, k, f"ET-OR 09:30 LONG break k={k}")
print("\n=== B2. US OR short with filters (k=8) ===")
for name, f in [("all", np.ones(n,bool)), ("H1down(c<e200)", c<ema200), ("H1up(c>e200)", c>ema200), ("ar>=1", ar>=1.0), ("ar<1", ar<1.0)]:
    m = np.zeros(n,bool); m[ev_s]=True
    stats(m & f, -1, 8, f"ET-OR short {name}")
print("\n=== B3. fixed UTC 13:30 OR short (as event study) with filters ===")
orh2={}; orl2={}
for i in range(n):
    mm = hour[i]*60+minute[i]; d = df["udate"].values[i]
    if 13*60 < mm <= 14*60:
        cur = orh2.get(d, [-1e9,1e9]); cur[0]=max(cur[0],h[i]); cur[1]=min(cur[1],l[i]); orh2[d]=cur
done=set(); ev=[]
for i in range(n):
    d = df["udate"].values[i]; mm = hour[i]*60+minute[i]
    if d not in orh2 or not (14*60 < mm < 17*60): continue
    if d not in done and l[i] < orh2[d][1] and c[i] < orh2[d][1] and c[i] < o[i]:
        done.add(d); ev.append(i)
for k in (4,8,12):
    stats_idx(ev, -1, k, f"UTC-OR 13:30 SHORT break k={k}")
for name, f in [("all", np.ones(n,bool)), ("c<e200", c<ema200), ("c>e200", c>ema200), ("ar>=1", ar>=1.0), ("ar<1", ar<1.0)]:
    m = np.zeros(n,bool); m[ev]=True
    stats(m&f, -1, 8, f"UTC-OR short {name}")

print("\n=== C. big candle fade ===")
body = np.abs(c-o)
for mult in (1.5,2.0,2.5):
    for name, f in [("all", np.ones(n,bool)), ("ar<1", ar<1.0), ("rsi<30", df["rsi"].values<30), ("8-16utc", (hour>=8)&(hour<16)), ("16-22utc",(hour>=16)&(hour<22))]:
        stats((body>mult*atr)&(c<o)&f, 1, 8, f"bigdn>{mult} fade {name}")
        stats((body>mult*atr)&(c>o)&f, -1, 8, f"bigup>{mult} fade {name}")
