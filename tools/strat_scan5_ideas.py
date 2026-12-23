import sys, warnings, bisect; warnings.filterwarnings("ignore"); sys.path.insert(0,"tools")
import research_lab as L
from datetime import timedelta
S=L.Series(["research/data/xau_M15_2019_2021.csv","research/data/xau_M15_2022_2025.csv","research/data/xau_M15.csv"])
N=S.n; ATR=S.atr(14); ATR50=S.atr(50); EMA20=S.ema(20); EMA50=S.ema(50); EMA200=S.ema(200); RSI=S.rsi(14)
BBM,BBU,BBL=S.bb(20,2.0)
pivH,pivL=S.pivots(3,3)
H1=[]; cur=None
for i in range(N):
    key=S.utc[i].strftime("%Y%m%d%H")
    if key!=cur: H1.append(dict(t=S.utc[i],h=S.h[i],l=S.l[i],c=S.c[i])); cur=key
    else: H1[-1]["h"]=max(H1[-1]["h"],S.h[i]); H1[-1]["l"]=min(H1[-1]["l"],S.l[i]); H1[-1]["c"]=S.c[i]
H1T=[x["t"] for x in H1]; H1C=[x["c"] for x in H1]; H1E50=S.ema(50,H1C); H1E100=S.ema(100,H1C)
H1IDX=[bisect.bisect_right(H1T, S.utc[i]-timedelta(hours=1))-1 for i in range(N)]
def h1bias(i):
    k=H1IDX[i]
    if k<5 or H1E50[k] is None or H1E100[k] is None: return 0
    if H1C[k]>H1E50[k] and H1E50[k]>H1E100[k] and H1E50[k]>H1E50[k-4]: return 1
    if H1C[k]<H1E50[k] and H1E50[k]<H1E100[k] and H1E50[k]<H1E50[k-4]: return -1
    return 0
BASE=dict(trail_start_R=0.5, trail_atr=2.0, trail_mode="close", time_bars=96, conservative_fill=True)
def run(tag, e, cfg=None, **kw):
    c=dict(BASE)
    if cfg: c.update(cfg)
    r=L.simulate(S,e,c,label=tag,fixed_spread=0.12,**kw)
    print(L.fmt(r)); return r

print("=== A. Trend pullback LIMIT entry at EMA20 (no reclaim confirm) ===")
def trend_limit(sess=(12,20), valid=6, buf=0.25, sl_lb=5, atr_ratio=1.0):
    out=[]
    for i in range(260,N-1):
        h=S.utc[i].hour
        if h<sess[0] or h>=sess[1]: continue
        if ATR[i] is None or EMA20[i] is None or ATR[i]<1.0: continue
        if atr_ratio>0 and ATR50[i] and ATR[i]/ATR50[i]<atr_ratio: continue
        b=h1bias(i)
        if b==0: continue
        if b>0 and S.c[i]>EMA20[i] and S.l[i]>EMA20[i]:
            lim=EMA20[i]
            sl=min(S.l[i-sl_lb:i])-buf*ATR[i]
            if sl < lim: out.append(dict(i=i,dir=1,entry=lim,valid=valid,sl=sl,tag="limL"))
        if b<0 and S.c[i]<EMA20[i] and S.h[i]<EMA20[i]:
            lim=EMA20[i]
            sl=max(S.h[i-sl_lb:i])+buf*ATR[i]
            if sl > lim: out.append(dict(i=i,dir=-1,entry=lim,valid=valid,sl=sl,tag="limS"))
    return out
for ar in (0.8,1.0):
    e=trend_limit(atr_ratio=ar)
    for cfg in (dict(trail_atr=2.0),dict(trail_atr=2.5),dict(trail_mode="extreme",trail_atr=2.5)):
        run(f"trend limit ar{ar} {cfg.get('trail_mode','close')} ta{cfg.get('trail_atr')}", e, cfg)

print("=== B. Squeeze breakout ===")
# bandwidth percentile
BW=[None]*N
for i in range(20,N):
    if BBM[i] and BBM[i]>0: BW[i]=(BBU[i]-BBL[i])/BBM[i]
def bw_avg(i, lb=50):
    vals=[BW[j] for j in range(i-lb,i) if BW[j] is not None]
    return sum(vals)/len(vals) if vals else None
def squeeze_entries(sess=(0,24), squeeze=0.75, look=20, body_atr=0.5, buf_atr=0.0):
    out=[]
    for i in range(260,N-1):
        if ATR[i] is None or BW[i] is None: continue
        h=S.utc[i].hour
        if h<sess[0] or h>=sess[1]: continue
        ba=bw_avg(i)
        if ba is None or BW[i] > squeeze*ba: continue
        hi=max(S.h[i-look:i]); lo=min(S.l[i-look:i])
        if S.c[i]>hi+buf_atr*ATR[i] and abs(S.c[i]-S.o[i])>=body_atr*ATR[i]:
            out.append(dict(i=i,dir=1,entry="market",sl=S.c[i]-1.0*ATR[i],tag="sqL"))
        elif S.c[i]<lo-buf_atr*ATR[i] and abs(S.c[i]-S.o[i])>=body_atr*ATR[i]:
            out.append(dict(i=i,dir=-1,entry="market",sl=S.c[i]+1.0*ATR[i],tag="sqS"))
    return out
for sq in (0.6,0.75,0.9):
    e=squeeze_entries(squeeze=sq)
    run(f"squeeze {sq} NY", [x for x in e if 12<=S.utc[x['i']].hour<20], dict(trail_atr=2.0,time_bars=96))
    run(f"squeeze {sq} all", e, dict(trail_atr=2.0,time_bars=96))

print("=== C. Asian/PD sweep WITH H1 trend bias ===")
def sweep_trend_entries(sess=(7,20), buf=0.25, mode="asian", limit_retest=False, valid=6):
    out=[]; swept={}
    for i in range(260,N-1):
        h=S.utc[i].hour
        if h<sess[0] or h>=sess[1]: continue
        if ATR[i] is None or ATR[i]<1.0: continue
        b=h1bias(i)
        if b==0: continue
        d=S.session_day(i)
        # need day highs/lows from S data: precompute Asian levels separately
        key=S.utc[i].date()
        st=swept.setdefault(key,set())
        if mode in ("asian","both") and h>=7:
            ah,al=ASIAN.get(key,(None,None))
            if ah is not None:
                if b>0 and ("AL" not in st) and S.l[i]<al:
                    st.add("AL")
                    if S.c[i]>al:
                        sl=S.l[i]-buf*ATR[i]
                        if limit_retest: out.append(dict(i=i,dir=1,entry=al,valid=valid,sl=sl,tag="swL"))
                        else: out.append(dict(i=i,dir=1,entry="market",sl=sl,tag="swL"))
                if b<0 and ("AH" not in st) and S.h[i]>ah:
                    st.add("AH")
                    if S.c[i]<ah:
                        sl=S.h[i]+buf*ATR[i]
                        if limit_retest: out.append(dict(i=i,dir=-1,entry=ah,valid=valid,sl=sl,tag="swS"))
                        else: out.append(dict(i=i,dir=-1,entry="market",sl=sl,tag="swS"))
        if mode in ("pd","both"):
            ph,pl=PD.get(key,(None,None))
            if ph is not None:
                if b>0 and ("PL" not in st) and S.l[i]<pl:
                    st.add("PL")
                    if S.c[i]>pl:
                        sl=S.l[i]-buf*ATR[i]
                        if limit_retest: out.append(dict(i=i,dir=1,entry=pl,valid=valid,sl=sl,tag="pdL"))
                        else: out.append(dict(i=i,dir=1,entry="market",sl=sl,tag="pdL"))
                if b<0 and ("PH" not in st) and S.h[i]>ph:
                    st.add("PH")
                    if S.c[i]<ph:
                        sl=S.h[i]+buf*ATR[i]
                        if limit_retest: out.append(dict(i=i,dir=-1,entry=ph,valid=valid,sl=sl,tag="pdS"))
                        else: out.append(dict(i=i,dir=-1,entry="market",sl=sl,tag="pdS"))
    return out
# precompute ASIAN & PD
ASIAN={}; PD={}
days={}
for i in range(N):
    d=S.utc[i].date()
    a=days.setdefault(d,dict(h=-1e9,l=1e9,ah=-1e9,al=1e9))
    a["h"]=max(a["h"],S.h[i]); a["l"]=min(a["l"],S.l[i])
    if S.utc[i].hour<7:
        a["ah"]=max(a["ah"],S.h[i]); a["al"]=min(a["al"],S.l[i])
ds=sorted(days)
for k,d in enumerate(ds):
    ASIAN[d]=(days[d]["ah"],days[d]["al"]) if days[d]["al"]<1e9 else (None,None)
    PD[d]=(days[ds[k-1]]["h"],days[ds[k-1]]["l"]) if k>0 else (None,None)
for mode in ("asian","pd","both"):
    for lr in (False,True):
        e=sweep_trend_entries(mode=mode,limit_retest=lr)
        for cfg in (dict(trail_atr=2.0),dict(trail_atr=2.5,trail_mode="extreme")):
            run(f"sweep {mode} lr{int(lr)} {cfg.get('trail_mode','close')}", e, cfg)

print("=== D. Filtered engulf/pin at SR + H1 bias ===")
def eng2_entries(level=True, body_atr=0.6):
    out=[]
    for i in range(260,N-1):
        if ATR[i] is None or ATR[i]<1.0: continue
        b=h1bias(i)
        if b==0: continue
        o1,c1,h1,l1,o2,c2,h2,l2=S.o[i],S.c[i],S.h[i],S.l[i],S.o[i-1],S.c[i-1],S.h[i-1],S.l[i-1]
        b1=abs(c1-o1); b2=abs(c2-o2)
        if b2<=0 or b1<1.5*b2 or b1<body_atr*ATR[i]: continue
        if b>0 and c1>o1 and c2<o2 and c1>=max(o2,c2):
            if level and not (pivL[i] and abs(l1-pivL[i][1])<=0.6*ATR[i]): continue
            out.append(dict(i=i,dir=1,entry="market",sl=min(l1,l2)-0.15*ATR[i],tag="engL"))
        if b<0 and c1<o1 and c2>o2 and c1<=min(o2,c2):
            if level and not (pivH[i] and abs(h1-pivH[i][1])<=0.6*ATR[i]): continue
            out.append(dict(i=i,dir=-1,entry="market",sl=max(h1,h2)+0.15*ATR[i],tag="engS"))
    return out
for lv in (False,True):
    e=eng2_entries(level=lv)
    run(f"eng+bias lvl{int(lv)} rr2", e, dict(trail_start_R=None,trail_atr=None,time_bars=48), default_tp_r=2.0)
    run(f"eng+bias lvl{int(lv)} trail", e, dict(trail_atr=2.0))
