import sys, warnings, bisect, statistics; warnings.filterwarnings("ignore"); sys.path.insert(0,"tools")
import research_lab as L
from datetime import timedelta
S=L.Series(["research/data/xau_M15_2019_2021.csv","research/data/xau_M15_2022_2025.csv","research/data/xau_M15.csv"])
N=S.n; ATR=S.atr(14); ATR50=S.atr(50); EMA20=S.ema(20)
H1=[]; cur=None
for i in range(N):
    key=S.utc[i].strftime("%Y%m%d%H")
    if key!=cur: H1.append(dict(t=S.utc[i],h=S.h[i],l=S.l[i],c=S.c[i])); cur=key
    else: H1[-1]["h"]=max(H1[-1]["h"],S.h[i]); H1[-1]["l"]=min(H1[-1]["l"],S.l[i]); H1[-1]["c"]=S.c[i]
H1T=[x["t"] for x in H1]; H1C=[x["c"] for x in H1]; H1E50=S.ema(50,H1C); H1E100=S.ema(100,H1C)
def atr_hl(hl, period=14):
    out=[None]*len(hl); trs=[]; prev=None; prev_c=0; s=0.0
    for i,(h,l,c) in enumerate(hl):
        tr=h-l if prev is None else max(h-l, abs(h-prev), abs(l-prev_c)); trs.append(tr)
        if i>=period-1:
            if i==period-1: s=sum(trs[-period:])
            else: s=s-trs[-period-1]+tr
            out[i]=s/period
        prev,prev_c=h,c
    return out
H1ATR=atr_hl([(x["h"],x["l"],x["c"]) for x in H1],14)
H1IDX=[bisect.bisect_right(H1T, S.utc[i]-timedelta(hours=1))-1 for i in range(N)]
def h1bias(i):
    k=H1IDX[i]
    if k<5 or H1E50[k] is None or H1E100[k] is None or H1E50[k-4] is None: return 0,k,0.0
    st=abs(H1C[k]-H1E50[k])/H1ATR[k] if H1ATR[k] else 0
    if H1C[k]>H1E50[k] and H1E50[k]>H1E100[k] and H1E50[k]>H1E50[k-4]: return 1,k,st
    if H1C[k]<H1E50[k] and H1E50[k]<H1E100[k] and H1E50[k]<H1E50[k-4]: return -1,k,st
    return 0,k,st
# D1 bars from D1 dump 2019-2026 (server time)
D1=L.Series(["research/data/xauh_D1.csv"])
D1E50=D1.ema(50); D1E20=D1.ema(20)
D1IDX=[bisect.bisect_right(D1.t, S.t[i]-timedelta(days=1))-1 for i in range(N)]
def d1bias(i, mode="ema50"):
    k=D1IDX[i]
    if k<60 or D1E50[k] is None: return 0
    if mode=="ema50":
        return 1 if D1.c[k]>D1E50[k] else -1
    if mode=="stack":
        if D1E20[k]>D1E50[k] and D1.c[k]>D1E50[k]: return 1
        if D1E20[k]<D1E50[k] and D1.c[k]<D1E50[k]: return -1
        return 0
    return 0
def f1_entries(d1f=None, weekdays=None, min_strength=0.8, ar=1.0, tradepath=None):
    out=[]
    for i in range(260,N-1):
        h=S.utc[i].hour
        if h<12 or h>=20: continue
        if ATR[i] is None or EMA20[i] is None or ATR[i]<1.0: continue
        if ar>0 and ATR50[i] and ATR[i]/ATR50[i]<ar: continue
        b,k,st=h1bias(i)
        if b==0 or st<min_strength: continue
        if weekdays is not None and S.utc[i].weekday() not in weekdays: continue
        if d1f:
            db=d1bias(i, d1f)
            if db!=0 and db!=b: continue
        o,c,hi,lo=S.o[i],S.c[i],S.h[i],S.l[i]
        if b>0 and S.l[i-1]<=EMA20[i-1] and c>o and c>EMA20[i] and (c-EMA20[i])<=1.5*ATR[i] and c>S.h[i-1]:
            e=dict(i=i,dir=1,entry="market",sl=min(lo,S.l[i-1])-0.25*ATR[i],tag="f1L"); e["_st"]=st; out.append(e)
        elif b<0 and S.h[i-1]>=EMA20[i-1] and c<o and c<EMA20[i] and (EMA20[i]-c)<=1.5*ATR[i] and c<S.l[i-1]:
            e=dict(i=i,dir=-1,entry="market",sl=max(hi,S.h[i-1])+0.25*ATR[i],tag="f1S"); e["_st"]=st; out.append(e)
    return out
BASE=dict(trail_start_R=0.5, trail_atr=2.5, trail_mode="close", time_bars=96, conservative_fill=True, gap_aware=True)
def run(tag,e,cfg=None):
    c=dict(BASE)
    if cfg: c.update(cfg)
    r=L.simulate(S,e,c,label=tag,fixed_spread=0.12)
    print(L.fmt(r)); return r
if __name__=="__main__":
    run("base", f1_entries())
    for d1 in ("ema50","stack"):
        run(f"D1 {d1}", f1_entries(d1f=d1))
    for wd in ((0,1,2,3,4),(1,2,3,4),(0,1,2,3),(2,3,4)):
        run(f"weekdays{wd}", f1_entries(weekdays=wd))
    for ms in (0.8,1.0,1.2,1.5):
        run(f"min_strength{ms}", f1_entries(min_strength=ms))
    # structure TP hybrid: if nearest recent 20-bar extreme within [1.0R, 2.5R], take fixed TP; else trail
    e=f1_entries()
    est=[]
    for x in e:
        i=x["i"]; entry=S.c[i]; risk=abs(entry-x["sl"]); d=x["dir"]
        if d>0:
            tgt=max(S.h[i-20:i])
        else:
            tgt=min(S.l[i-20:i])
        dist=(tgt-entry)*d
        if 1.0*risk <= dist <= 2.5*risk:
            y=dict(x); y["tp"]=tgt; est.append(y)
    run("struct TP hybrid (fixed part)", est, dict(time_bars=96))
    # weekend flat: add cfg? not supported directly; approximate via time_bars only. skip.
