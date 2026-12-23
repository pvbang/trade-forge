#!/usr/bin/env python3
"""Rollover open-jump (Asian open) simulator on M5 2019-2026.
After the daily server break (last bar 23:55, first bar 01:00), buy if rollover gap < 0.
SL/TP in ATR(M5) units; time exit after N M5 bars. Conservative SL-first intrabar."""
import pandas as pd, numpy as np, sys
sys.stdout.reconfigure(encoding="utf-8", errors="replace")

d = pd.read_csv("research/data/xau_M5_2019_2026.csv")
t = pd.to_datetime(d["time"], format="%Y.%m.%d %H:%M:%S")
hh=t.dt.hour.values; mm=t.dt.minute.values
o=d["open"].values; h=d["high"].values; l=d["low"].values; c=d["close"].values
sp=d["spread"].values*0.01; vol=d["tick_volume"].values
n=len(d)
# wilder ATR14 on M5
pc = np.concatenate([[c[0]], c[:-1]])
tr = np.maximum(h-l, np.maximum(np.abs(h-pc), np.abs(l-pc)))
atr = pd.Series(tr).ewm(alpha=1/14, adjust=False, min_periods=14).mean().values
brk = np.where((hh==1)&(mm==0))[0]
entries=[]
for i in brk:
    if i<20 or i+12>=n: continue
    if not (hh[i-1]==23 and mm[i-1]==55): continue
    entries.append(i)
entries=np.array(entries)
years = t.dt.year.values[entries]
COMM = 0.012  # round trip $/oz

def sim(gap_mode="all", gmin=0.0, sl_atr=1.0, tp_atr=None, hold=3, slip=0.0, use_atr_prev=True, tp_r=None, trail=None):
    out=[]
    for i in entries:
        a = atr[i-1]
        if not np.isfinite(a) or a<=0: continue
        gap = o[i]-c[i-1]
        if gap_mode=="neg" and not (gap < 0): continue
        if gap_mode=="neg_x" and not (gap < -gmin*a): continue
        if gap_mode=="pos" and not (gap >= 0): continue
        if gap_mode=="big" and not (gap < -gmin): continue
        entry = o[i] + sp[i] + slip
        sl = entry - sl_atr*a
        if tp_r is not None:
            tp = entry + tp_r*(entry-sl)
        elif tp_atr is not None:
            tp = entry + tp_atr*a
        else:
            tp = None
        risk = entry - sl
        exitp=None; reason="TIME"; j_end = i+hold-1
        for j in range(i, min(j_end, n-1)+1):
            lo = l[j]; hi = h[j]
            if j==i:
                lo = min(lo, o[j])  # open is entry; low below
            # conservative: SL first
            if lo <= sl:
                exitp = min(o[j], sl) if j>i else sl
                reason="SL"; break
            if tp is not None and hi >= tp:
                exitp = max(o[j], tp) if j>i else tp
                reason="TP"; break
        if exitp is None:
            exitp = c[min(j_end, n-1)]
        exitp -= slip
        gross = exitp - entry
        net = gross - COMM
        out.append((i, net, net/risk, reason, risk, t.iloc[i].year, gap/a))
    if not out: return None
    rs = np.array([x[1] for x in out]); R = np.array([x[2] for x in out]); yrs=np.array([x[5] for x in out])
    reasons = [x[3] for x in out]
    pf = rs[rs>0].sum()/abs(rs[rs<=0].sum()) if (rs<=0).any() else 99
    # equity with 1% risk compounding in R
    eq=1.0; peak=1.0; mdd=0.0
    for r in R:
        eq *= (1+0.01*r); peak=max(peak,eq); mdd=max(mdd,(peak-eq)/peak)
    per = " ".join(f"{y}:{rs[yrs==y].mean():+.2f}/{100*(rs[yrs==y]>0).mean():.0f}%" for y in range(2019,2027))
    return dict(n=len(rs), mean=rs.mean(), wr=100*(rs>0).mean(), avgR=R.mean(), pf=pf, mdd=mdd*100, sl=reasons.count("SL"), tp=reasons.count("TP"), per=per)

def show(label, r):
    if r is None: print(label, "none"); return
    print(f"{label:42s} n={r['n']:4d} $/oz={r['mean']:+.3f} wr={r['wr']:5.1f}% avgR={r['avgR']:+.3f} pf={r['pf']:.2f} MDD1%={r['mdd']:5.1f}% SL={r['sl']:3d} TP={r['tp']:3d} | {r['per']}")

print("=== A. gap filter x hold (SL=1.0 ATR, no TP) ===")
for gm,g in [("all",0),("neg",0)]:
    for hold in (1,2,3,6):
        show(f"{gm} hold={hold*5}m SL1.0", sim(gm, 0, sl_atr=1.0, hold=hold))
print("\n=== B. gap<0, hold=3 (15m), SL x TP grid ===")
for sl_atr in (0.5,0.75,1.0,1.5,2.0):
    for tp_atr in (None, 0.5, 0.75, 1.0, 1.5):
        show(f"neg SL{sl_atr} TP{tp_atr} hold3", sim("neg",0,sl_atr=sl_atr,tp_atr=tp_atr,hold=3))
print("\n=== C. gap<0, hold=2 (10m) & hold=6 (30m), SL x TP ===")
for hold in (2,6):
    for sl_atr in (0.75,1.0,1.5):
        for tp_atr in (None,0.75,1.0):
            show(f"neg SL{sl_atr} TP{tp_atr} hold{hold}", sim("neg",0,sl_atr=sl_atr,tp_atr=tp_atr,hold=hold))
print("\n=== D. gap thresholds (SL1.0, hold=3) ===")
for g in (0.0,0.2,0.3,0.5,0.8):
    show(f"gap<-{g}ATR hold3 SL1.0", sim("neg_x", g, sl_atr=1.0, hold=3))
    show(f"gap<-{g}ATR hold3 SL1.0 TP0.75", sim("neg_x", g, sl_atr=1.0, tp_atr=0.75, hold=3))
print("\n=== E. slippage stress (gap<0, SL1.0, hold3, TP none / 0.75) ===")
for slip in (0.0,0.1,0.2,0.3,0.5):
    show(f"neg slip={slip} SL1.0 hold3", sim("neg",0,sl_atr=1.0,hold=3,slip=slip))
    show(f"neg slip={slip} SL1.0 TP0.75 hold3", sim("neg",0,sl_atr=1.0,tp_atr=0.75,hold=3,slip=slip))
print("\n=== F. all-days baseline (no gap filter) SL1.0 hold3 TP0.75 ===")
show("all SL1.0 TP0.75 hold3", sim("all",0,sl_atr=1.0,tp_atr=0.75,hold=3))
show("pos SL1.0 TP0.75 hold3", sim("pos",0,sl_atr=1.0,tp_atr=0.75,hold=3))
