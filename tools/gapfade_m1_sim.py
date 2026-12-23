#!/usr/bin/env python3
"""GapFade v3 (market entry after reopen) on M1 window data 2019-2026.
Entry at first tradeable minute (01:01 server default) when rollover gap<0.
SL = entry - slAtr*ATR(M15 prior), time exit at fixed minute, conservative SL-first on M1 bars."""
import pandas as pd, numpy as np, sys
sys.stdout.reconfigure(encoding="utf-8", errors="replace")
m1 = pd.read_csv("research/data/xau_m1win.csv")
m1["t"] = pd.to_datetime(m1["time"], format="%Y.%m.%d %H:%M:%S")
m1 = m1.drop_duplicates("t").set_index("t").sort_index()
m5 = pd.read_csv("research/data/xau_M5_2019_2026.csv")
m5["t"] = pd.to_datetime(m5["time"], format="%Y.%m.%d %H:%M:%S")
m5 = m5.set_index("t").sort_index()
# ATR15 at 23:45 M15 bar from M15 data
import glob
dfs=[]
for f in ["research/data/xau_M15_2019_2021.csv","research/data/xau_M15_2022_2025.csv","research/data/xau_M15.csv"]:
    x=pd.read_csv(f); x["t"]=pd.to_datetime(x["time"],format="%Y.%m.%d %H:%M:%S"); dfs.append(x.set_index("t"))
m15 = pd.concat(dfs); m15 = m15[~m15.index.duplicated(keep="last")].sort_index()
pc = m15["close"].shift(1).fillna(m15["close"])
tr = np.maximum(m15["high"]-m15["low"], np.maximum((m15["high"]-pc).abs(), (m15["low"]-pc).abs()))
m15["atr"] = tr.ewm(alpha=1/14, adjust=False, min_periods=14).mean()
atr15 = m15["atr"]
COMM=0.012
days = m1[(m1.index.hour==1)&(m1.index.minute==0)].index
data=[]
for t0 in days:
    prevbar = m5[(m5.index > t0 - pd.Timedelta(hours=4)) & (m5.index < t0)].tail(1)
    if len(prevbar)==0: continue
    key = t0 - pd.Timedelta(hours=1, minutes=15)  # 23:45 previous day
    if key not in atr15.index:
        sub = atr15.loc[:key]
        if len(sub)==0: continue
        a = sub.iloc[-1]
    else: a = atr15.loc[key]
    win = m1.loc[t0:t0+pd.Timedelta(minutes=40)]
    if len(win) < 20 or not np.isfinite(a) or a<=0: continue
    data.append(dict(t0=t0, year=t0.year, prevC=prevbar["close"].iloc[0], atr=a, win=win))
print("days:", len(data))

def run(entry_min=1, gap_mode="neg", gthr=0.0, sl_atr=1.0, exit_min=15, slip=0.0, use_sl=True):
    out=[]
    for rec in data:
        t0=rec["t0"]; win=rec["win"]; a=rec["atr"]
        te = t0 + pd.Timedelta(minutes=entry_min)
        if te not in win.index: continue
        o0 = win["open"].iloc[0]
        gap = o0 - rec["prevC"]
        if gap_mode=="neg" and not (gap < 0): continue
        if gap_mode=="neg_x" and not (gap < -gthr*a): continue
        entry = win.loc[te,"open"] + win.loc[te,"spread"]*0.01 + slip
        sl = entry - sl_atr*a
        tx = t0 + pd.Timedelta(minutes=exit_min)
        seg = win.loc[te:tx - pd.Timedelta(minutes=1)]
        if len(seg)==0: continue
        exitp=None; reason="TIME"
        for ts,row in seg.iterrows():
            if use_sl and row["low"] <= sl:
                exitp = sl if ts==te else min(sl, row["open"]); reason="SL"; break
        if exitp is None:
            # close at tx boundary: use close of last bar in seg (tx-1min bar close ~ price at tx)
            exitp = seg["close"].iloc[-1]
        exitp -= slip
        net = exitp - entry - COMM
        out.append((net, net/(entry-sl), reason, rec["year"], gap/a))
    rs=np.array([x[0] for x in out]); R=np.array([x[1] for x in out]); yrs=np.array([x[3] for x in out])
    reasons=[x[2] for x in out]
    pf = rs[rs>0].sum()/abs(rs[rs<=0].sum()) if (rs<=0).any() else 99
    eq=1.0; peak=1.0; mdd=0.0
    for r in R:
        eq*=1+0.01*r; peak=max(peak,eq); mdd=max(mdd,(peak-eq)/peak)
    per=" ".join(f"{y}:{rs[yrs==y].mean():+.2f}/{100*(rs[yrs==y]>0).mean():.0f}%" for y in range(2019,2027))
    return dict(n=len(rs), mean=rs.mean(), wr=100*(rs>0).mean(), avgR=R.mean(), pf=pf, mdd=mdd*100, sl=reasons.count("SL"), per=per)
def show(label, r):
    print(f"{label:44s} n={r['n']:4d} $/oz={r['mean']:+.3f} wr={r['wr']:5.1f}% avgR={r['avgR']:+.3f} pf={r['pf']:.2f} MDD1%={r['mdd']:5.1f}% SL={r['sl']:3d} | {r['per']}")

print("=== A. gap<0, entry at minute k, SL x ATR15, exit at minute 15 ===")
for em in (0,1,2):
    for sl in (0.5,0.75,1.0,1.5,2.0):
        show(f"entry+{em}m gap<0 SL{sl} exit15", run(em, "neg", 0, sl, 15))
print("\n=== B. gap<0, entry+1m, exit minute variants (SL=1.0) ===")
for ex in (5,10,15,20,30,45):
    show(f"entry+1m SL1.0 exit{ex}", run(1,"neg",0,1.0,ex))
print("\n=== C. entry+1m, SL1.0 exit15, gap threshold xATR15 ===")
for g in (0.0,0.1,0.2,0.3,0.5):
    show(f"gap<-{g}ATR entry+1m SL1.0 e15", run(1,"neg_x",g,1.0,15))
print("\n=== D. entry+1m SL1.0 exit15: no SL vs SL; slippage stress ===")
show("noSL entry+1m exit15", run(1,"neg",0,1.0,15,use_sl=False))
for slp in (0.05,0.1,0.15,0.2,0.3):
    show(f"slip={slp} entry+1m SL1.0 exit15", run(1,"neg",0,1.0,15,slip=slp))
show("slip=0.1 entry+1m SL1.5 exit15", run(1,"neg",0,1.5,15,slip=0.1))
show("slip=0.1 entry+1m SL2.0 exit15", run(1,"neg",0,2.0,15,slip=0.1))
print("\n=== E. all-days (no gap filter) entry+1m SL1.0 exit15 ===")
def run_all():
    out=[]
    for rec in data:
        t0=rec["t0"]; win=rec["win"]; a=rec["atr"]
        te=t0+pd.Timedelta(minutes=1)
        if te not in win.index: continue
        entry=win.loc[te,"open"]+win.loc[te,"spread"]*0.01; sl=entry-a
        seg=win.loc[te:t0+pd.Timedelta(minutes=14)]
        ex=None
        for ts,row in seg.iterrows():
            if row["low"]<=sl: ex=sl; break
        if ex is None: ex=seg["close"].iloc[-1]
        net=ex-entry-COMM; out.append((net, t0.year))
    rs=np.array([x[0] for x in out]); yrs=np.array([x[1] for x in out])
    print("all-days+gaps: n=%d mean=%+.3f wr=%.1f%% per-year: %s" % (len(rs), rs.mean(), 100*(rs>0).mean(), " ".join(f"{y}:{rs[yrs==y].mean():+.2f}" for y in range(2019,2027))))
run_all()
