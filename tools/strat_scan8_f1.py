import sys, warnings, bisect; warnings.filterwarnings("ignore"); sys.path.insert(0,"tools")
import research_lab as L
from datetime import timedelta
S=L.Series(["research/data/xau_M15_2019_2021.csv","research/data/xau_M15_2022_2025.csv","research/data/xau_M15.csv"])
N=S.n; ATR=S.atr(14); ATR50=S.atr(50); EMA20=S.ema(20); EMA50=S.ema(50); EMA200=S.ema(200)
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
    if k<5 or H1E50[k] is None or H1E100[k] is None or H1E50[k-4] is None: return 0,k
    if H1C[k]>H1E50[k] and H1E50[k]>H1E100[k] and H1E50[k]>H1E50[k-4]: return 1,k
    if H1C[k]<H1E50[k] and H1E50[k]<H1E100[k] and H1E50[k]<H1E50[k-4]: return -1,k
    return 0,k

def f1_entries(sess=(12,20), maxext=1.5, buf=0.25, ar=0.8, strength=0.5, mode="reclaim", slmode="swing"):
    out=[]
    for i in range(260,N-1):
        h=S.utc[i].hour
        if h<sess[0] or h>=sess[1]: continue
        if ATR[i] is None or EMA20[i] is None or ATR[i]<1.0: continue
        if ar>0 and ATR50[i] and ATR[i]/ATR50[i]<ar: continue
        b,k=h1bias(i)
        if b!=0 and strength>0 and k is not None and H1ATR[k] and abs(H1C[k]-H1E50[k])/H1ATR[k]<strength: b=0
        if b==0: continue
        o,c,h_,l_=S.o[i],S.c[i],S.h[i],S.l[i]
        if mode=="reclaim":
            if b>0:
                touch=S.l[i-1]<=EMA20[i-1]
                ok=touch and c>o and c>EMA20[i] and (c-EMA20[i])<=maxext*ATR[i] and c>S.h[i-1]
                if ok:
                    sl=min(l_,S.l[i-1])-buf*ATR[i] if slmode=="swing" else l_-buf*ATR[i]
                    out.append(dict(i=i,dir=1,entry="market",sl=sl,tag="f1L"))
            else:
                touch=S.h[i-1]>=EMA20[i-1]
                ok=touch and c<o and c<EMA20[i] and (EMA20[i]-c)<=maxext*ATR[i] and c<S.l[i-1]
                if ok:
                    sl=max(h_,S.h[i-1])+buf*ATR[i] if slmode=="swing" else h_+buf*ATR[i]
                    out.append(dict(i=i,dir=-1,entry="market",sl=sl,tag="f1S"))
        elif mode=="wick":
            # bar pierces EMA20 intraday and closes back beyond it in trend direction
            if b>0:
                ok = l_<=EMA20[i] and c>EMA20[i] and c>o and c>S.h[i-1]
                if ok:
                    sl=(l_ if slmode=="bar" else min(l_,S.l[i-1]))-buf*ATR[i]
                    out.append(dict(i=i,dir=1,entry="market",sl=sl,tag="wkL"))
            else:
                ok = h_>=EMA20[i] and c<EMA20[i] and c<o and c<S.l[i-1]
                if ok:
                    sl=(h_ if slmode=="bar" else max(h_,S.h[i-1]))+buf*ATR[i]
                    out.append(dict(i=i,dir=-1,entry="market",sl=sl,tag="wkS"))
    return out

BASE=dict(trail_start_R=0.5, trail_atr=2.5, trail_mode="close", time_bars=96, conservative_fill=True, gap_aware=True)
def run(tag,e,cfg=None):
    c=dict(BASE)
    if cfg: c.update(cfg)
    r=L.simulate(S,e,c,label=tag,fixed_spread=0.12)
    print(L.fmt(r)); return r
if __name__=="__main__":
    print("=== F1 reclaim baseline improvements ===")
    for ar in (0.8,1.0,1.1):
        for st in (0.5,0.8):
            for ta in (2.0,2.5,3.0):
                e=f1_entries(ar=ar,strength=st)
                run(f"rec ar{ar} st{st} ta{ta}", e, dict(trail_atr=ta))
    print("=== wick-reclaim (tight SL) ===")
    for ar in (0.8,1.0):
        for st in (0.5,0.8):
            e=f1_entries(ar=ar,strength=st,mode="wick",slmode="bar",buf=0.25)
            run(f"wick ar{ar} st{st} b.25 ta2.5", e, dict(trail_atr=2.5))
            e2=f1_entries(ar=ar,strength=st,mode="wick",slmode="bar",buf=0.5)
            run(f"wick ar{ar} st{st} b.5 ta2.5", e2, dict(trail_atr=2.5))
    print("=== wick-reclaim with min risk filter / RR ===")
    e=f1_entries(ar=1.0,strength=0.5,mode="wick",slmode="bar",buf=0.25)
    # filter tiny risks
    e2=[x for x in e if abs(S.c[x["i"]]-x["sl"])>=0.3*ATR[x["i"]]]
    run("wick ar1.0 mr0.3 ta2.5", e2, dict(trail_atr=2.5))
    for rr in (2.0,3.0):
        run(f"wick ar1.0 rr{rr}", e2, dict(trail_start_R=None,trail_atr=None), default_tp_r=rr)
    print("=== session variants for best reclaim ===")
    for sess in ((7,20),(12,20),(12,18),(13,20)):
        e=f1_entries(sess=sess,ar=1.0,strength=0.8)
        run(f"rec sess{sess} ar1 st.8 ta2.5", e, dict(trail_atr=2.5))
