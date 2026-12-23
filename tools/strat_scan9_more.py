import sys, warnings, bisect; warnings.filterwarnings("ignore"); sys.path.insert(0,"tools")
import research_lab as L
from datetime import timedelta

# ---------- M5 improved trend pullback ----------
M5=L.Series(["research/data/xau_M5_2019_2026.csv"])
def make_h1(Sx):
    H=[]; cur=None
    for i in range(Sx.n):
        key=Sx.utc[i].strftime("%Y%m%d%H")
        if key!=cur: H.append(dict(t=Sx.utc[i],h=Sx.h[i],l=Sx.l[i],c=Sx.c[i])); cur=key
        else: H[-1]["h"]=max(H[-1]["h"],Sx.h[i]); H[-1]["l"]=min(H[-1]["l"],Sx.l[i]); H[-1]["c"]=Sx.c[i]
    return H
H1m=make_h1(M5); T5=[x["t"] for x in H1m]; C5=[x["c"] for x in H1m]
E50_5=M5.ema(50,C5); E100_5=M5.ema(100,C5)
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
ATR5_1H=atr_hl([(x["h"],x["l"],x["c"]) for x in H1m],14)
IDX5=[bisect.bisect_right(T5, M5.utc[i]-timedelta(hours=1))-1 for i in range(M5.n)]
A5=M5.atr(14); A50_5=M5.atr(50); E20_5=M5.ema(20)
def m5_entries(sess=(12,20), ar=1.0, strength=0.0, maxext=1.5, buf=0.25):
    out=[]
    for i in range(300,M5.n-1):
        h=M5.utc[i].hour
        if h<sess[0] or h>=sess[1]: continue
        if A5[i] is None or E20_5[i] is None or A5[i]<0.5: continue
        if ar>0 and A50_5[i] and A5[i]/A50_5[i]<ar: continue
        k=IDX5[i]
        if k<5 or E50_5[k] is None or E100_5[k] is None: continue
        bias=0
        if C5[k]>E50_5[k] and E50_5[k]>E100_5[k] and E50_5[k]>E50_5[k-4]: bias=1
        elif C5[k]<E50_5[k] and E50_5[k]<E100_5[k] and E50_5[k]<E50_5[k-4]: bias=-1
        if bias==0: continue
        if strength>0 and ATR5_1H[k] and abs(C5[k]-E50_5[k])/ATR5_1H[k]<strength: continue
        o,c,hi,lo=M5.o[i],M5.c[i],M5.h[i],M5.l[i]
        if bias>0 and M5.l[i-1]<=E20_5[i-1] and c>o and c>E20_5[i] and (c-E20_5[i])<=maxext*A5[i] and c>M5.h[i-1]:
            out.append(dict(i=i,dir=1,entry="market",sl=min(lo,M5.l[i-1])-buf*A5[i],tag="m5L"))
        elif bias<0 and M5.h[i-1]>=E20_5[i-1] and c<o and c<E20_5[i] and (E20_5[i]-c)<=maxext*A5[i] and c<M5.l[i-1]:
            out.append(dict(i=i,dir=-1,entry="market",sl=max(hi,M5.h[i-1])+buf*A5[i],tag="m5S"))
    return out
def run5(tag,e,cfg):
    c=dict(trail_start_R=0.5,trail_mode="close",time_bars=192,conservative_fill=True,gap_aware=True); c.update(cfg)
    r=L.simulate(M5,e,c,label=tag,fixed_spread=0.12); print(L.fmt(r)); return r

# ---------- H4 improved ----------
H1S=L.Series(["research/data/xauh_H1.csv"])
H4=[]
for i in range(H1S.n):
    key=H1S.utc[i].strftime("%Y%m%d")+str(H1S.utc[i].hour//4)
    if not H4 or H4[-1]["key"]!=key: H4.append(dict(key=key,t=H1S.utc[i],o=H1S.o[i],h=H1S.h[i],l=H1S.l[i],c=H1S.c[i]))
    else:
        x=H4[-1]; x["h"]=max(x["h"],H1S.h[i]); x["l"]=min(x["l"],H1S.l[i]); x["c"]=H1S.c[i]
class Sub:
    def __init__(self,data):
        self.t=[x["t"] for x in data]; self.utc=self.t
        self.o=[x["o"] for x in data]; self.h=[x["h"] for x in data]; self.l=[x["l"] for x in data]; self.c=[x["c"] for x in data]
        self.sp=[10]*len(data); self.n=len(data); self.v=[0]*self.n; self._ind={}
    def ema(self,p,src=None): return L.Series.ema(self,p,src)
    def atr(self,p=14): return L.Series.atr(self,p)
SUB=Sub(H4); ha=SUB.atr(14); ha50=SUB.atr(50); he20=SUB.ema(20); he50=SUB.ema(50); he100=SUB.ema(100)
def h4_entries(ar=0.0, strength=0.0, maxext=1.5, buf=0.25):
    out=[]
    for i in range(300,SUB.n-1):
        if ha[i] is None or he20[i] is None: continue
        if ar>0 and ha50[i] and ha[i]/ha50[i]<ar: continue
        bias=0
        if SUB.c[i]>he50[i] and he50[i]>he100[i] and he50[i]>he50[i-4]: bias=1
        elif SUB.c[i]<he50[i] and he50[i]<he100[i] and he50[i]<he50[i-4]: bias=-1
        if bias==0: continue
        if strength>0 and ha[i] and abs(SUB.c[i]-he50[i])/ha[i]<strength: continue
        o,c,hi,lo=SUB.o[i],SUB.c[i],SUB.h[i],SUB.l[i]
        if bias>0 and SUB.l[i-1]<=he20[i-1] and c>o and c>he20[i] and (c-he20[i])<=maxext*ha[i] and c>SUB.h[i-1]:
            out.append(dict(i=i,dir=1,entry="market",sl=min(lo,SUB.l[i-1])-buf*ha[i],tag="h4L"))
        elif bias<0 and SUB.h[i-1]>=he20[i-1] and c<o and c<he20[i] and (he20[i]-c)<=maxext*ha[i] and c<SUB.l[i-1]:
            out.append(dict(i=i,dir=-1,entry="market",sl=max(hi,SUB.h[i-1])+buf*ha[i],tag="h4S"))
    return out
def run4(tag,e,cfg):
    c=dict(trail_start_R=0.5,trail_mode="close",time_bars=96,conservative_fill=True,gap_aware=True); c.update(cfg)
    r=L.simulate(SUB,e,c,label=tag,fixed_spread=0.12); print(L.fmt(r)); return r

if __name__=="__main__":
    print("=== M5 improved ===")
    for ar in (1.0,1.1):
        for st in (0.0,0.5,0.8):
            for ta in (2.0,2.5):
                run5(f"M5 ar{ar} st{st} ta{ta}", m5_entries(ar=ar,strength=st), dict(trail_atr=ta))
    print("=== H4 improved ===")
    for ar in (0.0,0.8,1.0):
        for st in (0.0,0.5,0.8):
            for ta in (2.0,2.5):
                run4(f"H4 ar{ar} st{st} ta{ta}", h4_entries(ar=ar,strength=st), dict(trail_atr=ta))
