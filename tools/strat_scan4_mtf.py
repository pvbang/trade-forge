import sys, warnings, bisect; warnings.filterwarnings("ignore"); sys.path.insert(0,"tools")
import research_lab as L
from datetime import timedelta

def fmt_res(r): print(L.fmt(r))

# ---------- M5 trend pullback ----------
print("=== M5 F1-like trend pullback ===")
M5=L.Series(["research/data/xau_M5_2019_2026.csv"])
# H1 bias from M5 resample
H1=[]; cur=None
for i in range(M5.n):
    key=M5.utc[i].strftime("%Y%m%d%H")
    if key!=cur:
        H1.append(dict(t=M5.utc[i],h=M5.h[i],l=M5.l[i],c=M5.c[i])); cur=key
    else:
        H1[-1]["h"]=max(H1[-1]["h"],M5.h[i]); H1[-1]["l"]=min(H1[-1]["l"],M5.l[i]); H1[-1]["c"]=M5.c[i]
H1T=[x["t"] for x in H1]; H1C=[x["c"] for x in H1]
H1E50=M5.ema(50,H1C); H1E100=M5.ema(100,H1C)
H1IDX=[bisect.bisect_right(H1T, M5.utc[i]-timedelta(hours=1))-1 for i in range(M5.n)]
A=M5.atr(14); A50=M5.atr(50); E20=M5.ema(20); E50=M5.ema(50)
def m5_trend_entries(sess=(12,20), maxext=1.5, buf=0.25, atr_ratio=1.0, strength=0.0, min_atr=1.0):
    out=[]
    for i in range(300, M5.n-1):
        h=M5.utc[i].hour
        if h<sess[0] or h>=sess[1]: continue
        if A[i] is None or E20[i] is None or A[i]<min_atr: continue
        if atr_ratio>0 and A50[i] and A[i]/A50[i] < atr_ratio: continue
        k=H1IDX[i]
        if k<5 or H1E50[k] is None or H1E100[k] is None: continue
        bias=0
        if H1C[k]>H1E50[k] and H1E50[k]>H1E100[k] and H1E50[k]>H1E50[k-4]: bias=1
        elif H1C[k]<H1E50[k] and H1E50[k]<H1E100[k] and H1E50[k]<H1E50[k-4]: bias=-1
        if bias==0: continue
        if bias>0:
            if M5.l[i-1]<=E20[i-1] and M5.c[i]>M5.o[i] and M5.c[i]>E20[i] and (M5.c[i]-E20[i])<=maxext*A[i] and M5.c[i]>M5.h[i-1]:
                out.append(dict(i=i,dir=1,entry="market",sl=min(M5.l[i],M5.l[i-1])-buf*A[i],tag="L"))
        else:
            if M5.h[i-1]>=E20[i-1] and M5.c[i]<M5.o[i] and M5.c[i]<E20[i] and (E20[i]-M5.c[i])<=maxext*A[i] and M5.c[i]<M5.l[i-1]:
                out.append(dict(i=i,dir=-1,entry="market",sl=max(M5.h[i],M5.h[i-1])+buf*A[i],tag="S"))
    return out
for sess in ((12,20),(7,20)):
    e=m5_trend_entries(sess=sess)
    for ts,ta,mode in ((0.5,2.0,"close"),(0.5,2.5,"close"),(1.0,3.0,"close")):
        r=L.simulate(M5,e,dict(trail_start_R=ts,trail_atr=ta,trail_mode=mode,time_bars=192,conservative_fill=True),label=f"M5 trend sess{sess} {mode} ts{ts} atr{ta}",fixed_spread=0.12)
        print(L.fmt(r))

# ---------- D1 trend following ----------
print("=== D1 trend following (H1/D1 dumps) ===")
D1=L.Series(["research/data/xauh_D1.csv"])
da=D1.atr(14); de20=D1.ema(20); de50=D1.ema(50); de100=D1.ema(100); de200=D1.ema(200)
def donchian_entries(S, Nbar, allow_short=True, sess=None):
    out=[]
    for i in range(max(300,Nbar+50), S.n-1):
        if S.atr()[i] is None: continue
        hi=max(S.h[i-Nbar:i]); lo=min(S.l[i-Nbar:i])
        if S.c[i]>hi and S.c[i]>S.o[i]:
            out.append(dict(i=i,dir=1,entry="market",sl=S.c[i]-2.0*S.atr()[i],tag="donL"))
        elif allow_short and S.c[i]<lo and S.c[i]<S.o[i]:
            out.append(dict(i=i,dir=-1,entry="market",sl=S.c[i]+2.0*S.atr()[i],tag="donS"))
    return out
for nb in (10,20,40,55):
    for allow_short in (True, False):
        e=donchian_entries(D1, nb, allow_short)
        for ts,ta,mode in ((0.0,3.0,"close"),(0.0,4.0,"extreme"),(1.0,3.0,"close")):
            r=L.simulate(D1,e,dict(trail_start_R=ts,trail_atr=ta,trail_mode=mode,time_bars=500,conservative_fill=True),label=f"D1 donch{nb} short{int(allow_short)} {mode} ta{ta}",fixed_spread=0.12)
            print(L.fmt(r))

# D1 EMA stack pullback
print("=== D1 EMA pullback ===")
out=[]
for i in range(300, D1.n-1):
    if da[i] is None or de20[i] is None: continue
    if D1.c[i]>de50[i] and de50[i]>de200[i] and D1.l[i-1]<=de20[i-1] and D1.c[i]>D1.o[i] and D1.c[i]>D1.h[i-1]:
        out.append(dict(i=i,dir=1,entry="market",sl=min(D1.l[i],D1.l[i-1])-0.3*da[i],tag="dpL"))
    elif D1.c[i]<de50[i] and de50[i]<de200[i] and D1.h[i-1]>=de20[i-1] and D1.c[i]<D1.o[i] and D1.c[i]<D1.l[i-1]:
        out.append(dict(i=i,dir=-1,entry="market",sl=max(D1.h[i],D1.h[i-1])+0.3*da[i],tag="dpS"))
for ts,ta in ((0.5,3.0),(1.0,4.0)):
    r=L.simulate(D1,out,dict(trail_start_R=ts,trail_atr=ta,trail_mode="close",time_bars=120,conservative_fill=True),label=f"D1 EMA pullback ts{ts} atr{ta}",fixed_spread=0.12)
    print(L.fmt(r))

# ---------- H4 trend pullback (aggregate H1 -> H4) ----------
print("=== H4 resampled from H1 ===")
H1S=L.Series(["research/data/xauh_H1.csv"])
H4=[]
for i in range(H1S.n):
    key=H1S.utc[i].strftime("%Y%m%d")+str(H1S.utc[i].hour//4)
    if not H4 or H4[-1]["key"]!=key:
        H4.append(dict(key=key,t=H1S.utc[i],o=H1S.o[i],h=H1S.h[i],l=H1S.l[i],c=H1S.c[i],sp=H1S.sp[i])); 
    else:
        x=H4[-1]; x["h"]=max(x["h"],H1S.h[i]); x["l"]=min(x["l"],H1S.l[i]); x["c"]=H1S.c[i]
import csv
with open("research/data/xau_H4_2019_2026.csv","w",newline="") as f:
    w=csv.writer(f); w.writerow(["time","open","high","low","close","tick_volume","spread"])
    for x in H4:
        # store server time = utc + 2 (function DST handles utc->utc mismatch? Series expects server time)
        w.writerow([x["t"].strftime("%Y.%m.%d %H:%M:%S"), x["o"],x["h"],x["l"],x["c"],0,10])
H4S=L.Series(["research/data/xau_H4_2019_2026.csv"])
# careful: H4S will convert again. Instead build H4 directly as Series-like? Simulate using a lightweight adapter:
class Sub:
    def __init__(self,data):
        self.t=[x["t"] for x in data]; self.utc=self.t
        self.o=[x["o"] for x in data]; self.h=[x["h"] for x in data]; self.l=[x["l"] for x in data]; self.c=[x["c"] for x in data]
        self.sp=[10]*len(data); self.n=len(data); self.v=[0]*self.n; self._ind={}
    def ema(self,p,src=None): return L.Series.ema(self,p,src)
    def atr(self,p=14): return L.Series.atr(self,p)
SUB=Sub(H4)
ha=SUB.atr(14); he20=SUB.ema(20); he50=SUB.ema(50); he100=SUB.ema(100)
out=[]
for i in range(300, SUB.n-1):
    if ha[i] is None or he20[i] is None: continue
    bias=0
    if SUB.c[i]>he50[i] and he50[i]>he100[i] and he50[i]>he50[i-4]: bias=1
    elif SUB.c[i]<he50[i] and he50[i]<he100[i] and he50[i]<he50[i-4]: bias=-1
    if bias>0 and SUB.l[i-1]<=he20[i-1] and SUB.c[i]>SUB.o[i] and SUB.c[i]>he20[i] and SUB.c[i]>SUB.h[i-1]:
        out.append(dict(i=i,dir=1,entry="market",sl=min(SUB.l[i],SUB.l[i-1])-0.25*ha[i],tag="h4L"))
    elif bias<0 and SUB.h[i-1]>=he20[i-1] and SUB.c[i]<SUB.o[i] and SUB.c[i]<he20[i] and SUB.c[i]<SUB.l[i-1]:
        out.append(dict(i=i,dir=-1,entry="market",sl=max(SUB.h[i],SUB.h[i-1])+0.25*ha[i],tag="h4S"))
for ts,ta in ((0.5,2.0),(1.0,2.5)):
    r=L.simulate(SUB,out,dict(trail_start_R=ts,trail_atr=ta,trail_mode="close",time_bars=96,conservative_fill=True),label=f"H4 pullback ts{ts} atr{ta}",fixed_spread=0.12)
    print(L.fmt(r))
