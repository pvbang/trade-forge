#!/usr/bin/env python3
"""Open-jump simulator v2: M15-ATR based SL, weekend flag, more exits."""
import pandas as pd, numpy as np, sys
sys.stdout.reconfigure(encoding="utf-8", errors="replace")
d = pd.read_csv("research/data/xau_M5_2019_2026.csv")
t = pd.to_datetime(d["time"], format="%Y.%m.%d %H:%M:%S")
hh=t.dt.hour.values; mm=t.dt.minute.values
o=d["open"].values; h=d["high"].values; l=d["low"].values; c=d["close"].values
sp=d["spread"].values*0.01
n=len(d)
# M15 ATR from M5 resampled (proper M15 bars)
df = pd.DataFrame({"t":t,"o":o,"h":h,"l":l,"c":c}).set_index("t")
m15 = df.resample("15min").agg({"o":"first","h":"max","l":"min","c":"last"}).dropna()
pc = m15["c"].shift(1).fillna(m15["c"])
tr = np.maximum(m15["h"]-m15["l"], np.maximum((m15["h"]-pc).abs(), (m15["l"]-pc).abs()))
m15["atr"] = tr.ewm(alpha=1/14, adjust=False, min_periods=14).mean()
atr15 = m15["atr"]
brk = np.where((hh==1)&(mm==0))[0]
entries=[]
for i in brk:
    if i<30 or i+12>=n: continue
    if not (hh[i-1]==23 and mm[i-1]==55): continue
    entries.append(i)
COMM=0.012
# map ATR15 of the 23:45 bar preceding break
atr_map={}
for i in entries:
    prev_close_t = t.iloc[i-1]; prev_m15 = prev_close_t - pd.Timedelta(minutes=10)  # 23:45 bar starts at 23:45, ends 00:00; label 23:45
    key = t.iloc[i].normalize() + pd.Timedelta(hours=23, minutes=45)
    if key in atr15.index: atr_map[i]=atr15.loc[key]
    else:
        # search last available <= key
        sub = atr15.loc[:key]
        if len(sub)>0: atr_map[i]=sub.iloc[-1]
def sim(gap_mode="neg", gmin=0.0, sl_atr=1.0, tp_atr=None, hold=3, slip=0.0, atr_src="m15", skip_weekend=False, be_atr=None, trail_atr=None):
    out=[]
    for i in entries:
        a = atr_map.get(i, np.nan) if atr_src=="m15" else np.nan
        if not np.isfinite(a) or a<=0: continue
        prevt = t.iloc[i-1]
        is_wk = (t.iloc[i]-prevt).total_seconds() > 3600*5
        if skip_weekend and is_wk: continue
        gap = o[i]-c[i-1]
        if gap_mode=="neg" and not (gap<0): continue
        if gap_mode=="neg_x" and not (gap < -gmin*a): continue
        if gap_mode=="neg_usd" and not (gap < -gmin): continue
        entry = o[i] + sp[i] + slip
        sl = entry - sl_atr*a
        tp = None
        if tp_atr is not None: tp = entry + tp_atr*a
        risk = entry - sl
        cur_sl = sl
        exitp=None; reason="TIME"
        j_end = i+hold-1
        mfe=0.0
        for j in range(i, min(j_end, n-1)+1):
            if j>i and be_atr is not None:
                # if previous bar(s) reached +be_atr*a, move SL to entry
                if mfe >= be_atr*a: cur_sl = max(cur_sl, entry)
            if (l[j] <= cur_sl):
                exitp = min(o[j], cur_sl) if j>i else cur_sl
                reason="SL"; break
            if tp is not None and h[j] >= tp:
                exitp = max(o[j], tp) if j>i else tp
                reason="TP"; break
            mfe = max(mfe, h[j]-entry)
            if trail_atr is not None and j>i:
                cur_sl = max(cur_sl, h[j] - trail_atr*a)
        if exitp is None: exitp = c[min(j_end, n-1)]
        exitp -= slip
        net = exitp - entry - COMM
        out.append((i, net, net/risk, reason, t.iloc[i].year, is_wk))
    if not out: return None
    rs=np.array([x[1] for x in out]); R=np.array([x[2] for x in out]); yrs=np.array([x[4] for x in out]); wk=np.array([x[5] for x in out])
    pf = rs[rs>0].sum()/abs(rs[rs<=0].sum())
    eq=1.0; peak=1.0; mdd=0.0
    for r in R:
        eq*=1+0.01*r; peak=max(peak,eq); mdd=max(mdd,(peak-eq)/peak)
    per=" ".join(f"{y}:{rs[yrs==y].mean():+.2f}/{100*(rs[yrs==y]>0).mean():.0f}%" for y in range(2019,2027))
    return dict(n=len(rs), mean=rs.mean(), wr=100*(rs>0).mean(), avgR=R.mean(), pf=pf, mdd=mdd*100, per=per, wk=rs[wk].mean() if wk.any() else 0, wkn=wk.sum())
def show(label, r):
    if r is None: print(label,"none"); return
    print(f"{label:44s} n={r['n']:4d} $/oz={r['mean']:+.3f} wr={r['wr']:5.1f}% avgR={r['avgR']:+.3f} pf={r['pf']:.2f} MDD1%={r['mdd']:5.1f}% wk={r['wkn']}:{r['wk']:+.2f} | {r['per']}")
print("=== M15-ATR SL grid, hold=3 (15m) ===")
for sl in (0.4,0.5,0.6,0.8,1.0,1.25,1.5):
    show(f"neg SL{sl}xATR15 hold3", sim("neg", 0, sl_atr=sl, hold=3, atr_src="m15"))
print("=== M15-ATR: hold variants for best SL ===")
for hold in (2,3,4,6,8):
    for sl in (0.5,0.75,1.0):
        show(f"neg SL{sl}xATR15 hold{hold}", sim("neg",0,sl_atr=sl,hold=hold,atr_src="m15"))
print("=== gap threshold (x ATR15), SL=0.75 hold=3 ===")
for g in (0.0,0.25,0.5,0.75,1.0):
    show(f"gap<-{g}ATR15 SL0.75 hold3", sim("neg_x", g, sl_atr=0.75, hold=3, atr_src="m15"))
print("=== slippage stress SL=0.75 ATR15 hold3 ===")
for slip in (0.0,0.05,0.1,0.15,0.2,0.3):
    show(f"slip={slip} SL0.75 hold3", sim("neg",0,sl_atr=0.75,hold=3,slip=slip,atr_src="m15"))
print("=== BE/trail variants SL=0.75 hold6 ===")
for be in (None, 0.3, 0.5):
    show(f"SL0.75 hold6 be={be}", sim("neg",0,sl_atr=0.75,hold=6,be_atr=be,atr_src="m15"))
for tr in (0.5, 0.75):
    show(f"SL0.75 hold6 trail={tr}", sim("neg",0,sl_atr=0.75,hold=6,trail_atr=tr,atr_src="m15"))
print("=== skip weekend (daily only) ===")
show("neg SL0.75 hold3 no-weekend", sim("neg",0,sl_atr=0.75,hold=3,atr_src="m15",skip_weekend=True))
show("neg SL1.0 hold3 no-weekend", sim("neg",0,sl_atr=1.0,hold=3,atr_src="m15",skip_weekend=True))
