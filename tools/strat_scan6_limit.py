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
H1IDX=[bisect.bisect_right(H1T, S.utc[i]-timedelta(hours=1))-1 for i in range(N)]
def h1bias(i):
    k=H1IDX[i]
    if k<5 or H1E50[k] is None or H1E100[k] is None or H1E50[k-4] is None: return 0,k
    if H1C[k]>H1E50[k] and H1E50[k]>H1E100[k] and H1E50[k]>H1E50[k-4]: return 1,k
    if H1C[k]<H1E50[k] and H1E50[k]<H1E100[k] and H1E50[k]<H1E50[k-4]: return -1,k
    return 0,k
def atr_hl(hl, period=14):
    out=[None]*len(hl); trs=[]; prev=None; prev_c=0; s=0.0
    for i,(h,l,c) in enumerate(hl):
        tr=h-l if prev is None else max(h-l, abs(h-prev), abs(l-prev_c))
        trs.append(tr)
        if i>=period-1:
            if i==period-1: s=sum(trs[-period:])
            else: s=s-trs[-period-1]+tr
            out[i]=s/period
        prev,prev_c=h,c
    return out
H1ATR=atr_hl([(x["h"],x["l"],x["c"]) for x in H1],14)

def limit_entries(sess=(12,20), valid=6, buf=0.25, sl_lb=5, atr_ratio=1.0, strength=0.5, max_dist=99.0,
                  ema_off=0.0, min_risk_atr=0.0, max_risk_atr=99.0, bias_mode="h1", touch_ema_only=False, atr_max=99.0):
    out=[]
    for i in range(260,N-1):
        h=S.utc[i].hour
        if h<sess[0] or h>=sess[1]: continue
        if ATR[i] is None or EMA20[i] is None or ATR[i]<1.0: continue
        if atr_ratio>0 and ATR50[i] and ATR[i]/ATR50[i]<atr_ratio: continue
        if ATR[i]/ATR50[i] > atr_max: continue
        if bias_mode=="h1":
            b,k=h1bias(i)
            if b!=0 and strength>0 and k is not None and H1ATR[k] and abs(H1C[k]-H1E50[k])/H1ATR[k] < strength: b=0
        elif bias_mode=="m15":
            b = 1 if (EMA50[i] and EMA200[i] and EMA50[i]>EMA200[i] and S.c[i]>EMA50[i]) else (-1 if (EMA50[i] and EMA200[i] and EMA50[i]<EMA200[i] and S.c[i]<EMA50[i]) else 0)
        else:
            b = 1 if (EMA50[i] and S.c[i]>EMA50[i]) else -1
        if b==0: continue
        if b>0:
            if S.l[i]<=EMA20[i]: continue  # only place when price currently above EMA
            if (S.c[i]-EMA20[i]) > max_dist*ATR[i]: continue
            lim=EMA20[i]-ema_off*ATR[i]
            sl=min(S.l[i-sl_lb:i])-buf*ATR[i]
            risk=lim-sl
            if sl>=lim: continue
            if risk<min_risk_atr*ATR[i] or risk>max_risk_atr*ATR[i]: continue
            out.append(dict(i=i,dir=1,entry=lim,valid=valid,sl=sl,tag="limL"))
        else:
            if S.h[i]>=EMA20[i]: continue
            if (EMA20[i]-S.c[i]) > max_dist*ATR[i]: continue
            lim=EMA20[i]+ema_off*ATR[i]
            sl=max(S.h[i-sl_lb:i])+buf*ATR[i]
            risk=sl-lim
            if sl<=lim: continue
            if risk<min_risk_atr*ATR[i] or risk>max_risk_atr*ATR[i]: continue
            out.append(dict(i=i,dir=-1,entry=lim,valid=valid,sl=sl,tag="limS"))
    return out
BASE=dict(trail_start_R=0.5, trail_atr=2.5, trail_mode="close", time_bars=96, conservative_fill=True)
def run(tag, e, cfg=None, **kw):
    c=dict(BASE)
    if cfg: c.update(cfg)
    r=L.simulate(S,e,c,label=tag,fixed_spread=0.12,**kw)
    print(L.fmt(r)); return r
if __name__=="__main__":
    e=limit_entries()
    run("base ar1.0 str.5 ta2.5", e)
    print("=== valid / sl_lb / buf ===")
    for v in (3,6,9,12,18): run(f"valid{v}", limit_entries(valid=v))
    for lb in (3,5,8,12): run(f"sl_lb{lb}", limit_entries(sl_lb=lb))
    for bu in (0.1,0.25,0.5,0.8): run(f"buf{bu}", limit_entries(buf=bu))
    print("=== filters ===")
    for ar in (0.0,0.7,0.9,1.0,1.1,1.3): run(f"ar{ar}", limit_entries(atr_ratio=ar))
    for st in (0.0,0.25,0.5,0.8,1.2): run(f"str{st}", limit_entries(strength=st))
    for bm in ("h1","m15","ema50"): run(f"bias{bm}", limit_entries(bias_mode=bm))
    for md in (2.0,4.0,8.0,99.0): run(f"max_dist{md}", limit_entries(max_dist=md))
    for eo in (-0.2,0.0,0.2,0.4): run(f"ema_off{eo}", limit_entries(ema_off=eo))
    for mn,mx in ((0.0,99),(0.3,99),(0.5,99),(0.0,3.0),(0.5,3.0)):
        run(f"risk_range{mn}-{mx}", limit_entries(min_risk_atr=mn,max_risk_atr=mx))
    print("=== session ===")
    for sess in ((0,24),(7,20),(12,20),(12,21),(13,20),(12,18),(7,12),(16,21)):
        run(f"sess{sess}", limit_entries(sess=sess))
    print("=== exits ===")
    for mode in ("close","extreme"):
        for ts in (0.0,0.5,1.0):
            for ta in (1.5,2.0,2.5,3.0):
                run(f"{mode} ts{ts} ta{ta}", e, dict(trail_mode=mode, trail_start_R=ts, trail_atr=ta))
    for tb in (48,96,192,500): run(f"tb{tb}", e, dict(time_bars=tb))
    print("=== per-side & fixed rr ===")
    run("long only", [x for x in e if x["dir"]>0])
    run("short only", [x for x in e if x["dir"]<0])
    for rr in (2.0,3.0,5.0):
        run(f"rr{rr}", e, dict(trail_start_R=None,trail_atr=None), default_tp_r=rr)
