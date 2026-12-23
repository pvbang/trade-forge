import sys, warnings, statistics; warnings.filterwarnings("ignore"); sys.path.insert(0,"tools")
import research_lab as L
from datetime import timedelta
import strat_scan6_limit as P
S=P.S; N=S.n; ATR=S.atr(14); ATR50=S.atr(50); EMA20=S.ema(20); EMA10=S.ema(10); EMA30=S.ema(30)

def entries(ema=None, valid=12, buf=0.25, sl_lb=5, ar=1.0, strength=0.5, min_risk_atr=0.0, max_risk_atr=99.0, sess=(12,20), atr_max=99.0, atr_ratio_slope=0.0):
    E = ema or EMA20
    out=[]
    for i in range(260,N-1):
        h=S.utc[i].hour
        if h<sess[0] or h>=sess[1]: continue
        if ATR[i] is None or E[i] is None or ATR[i]<1.0: continue
        if ar>0 and ATR50[i] and ATR[i]/ATR50[i]<ar: continue
        if ATR50[i] and ATR[i]/ATR50[i] > atr_max: continue
        b,k=P.h1bias(i)
        if b!=0 and strength>0 and k is not None and P.H1ATR[k] and abs(P.H1C[k]-P.H1E50[k])/P.H1ATR[k] < strength: b=0
        if b==0: continue
        if b>0:
            if S.l[i]<=E[i]: continue
            lim=E[i]; sl=min(S.l[i-sl_lb:i])-buf*ATR[i]; risk=lim-sl
            if sl>=lim: continue
            if risk<min_risk_atr*ATR[i] or risk>max_risk_atr*ATR[i]: continue
            out.append(dict(i=i,dir=1,entry=lim,valid=valid,sl=sl,tag="limL"))
        else:
            if S.h[i]>=E[i]: continue
            lim=E[i]; sl=max(S.h[i-sl_lb:i])+buf*ATR[i]; risk=sl-lim
            if sl<=lim: continue
            if risk<min_risk_atr*ATR[i] or risk>max_risk_atr*ATR[i]: continue
            out.append(dict(i=i,dir=-1,entry=lim,valid=valid,sl=sl,tag="limS"))
    return out
BASE=dict(trail_start_R=0.5, trail_atr=2.5, trail_mode="close", time_bars=96, conservative_fill=True)
def run(tag, e, cfg=None, fixed_spread=0.12, **kw):
    c=dict(BASE)
    if cfg: c.update(cfg)
    r=L.simulate(S,e,c,label=tag,fixed_spread=fixed_spread,**kw)
    print(L.fmt(r)); return r

print("=== EMA period / valid matrix ===")
for name,E in (("EMA10",EMA10),("EMA20",EMA20),("EMA30",EMA30)):
    for v in (6,12,18):
        run(f"{name} valid{v}", entries(ema=E,valid=v))
print("=== valid12: SL lookback / buffer ===")
for lb in (3,4,5,6,8):
    run(f"valid12 sl_lb{lb}", entries(valid=12,sl_lb=lb))
for bu in (0.1,0.25,0.4,0.6):
    run(f"valid12 buf{bu}", entries(valid=12,buf=bu))
print("=== filters ===")
for ar in (0.8,0.9,1.0,1.1):
    run(f"valid12 ar{ar}", entries(valid=12,ar=ar))
for st in (0.0,0.3,0.5,0.8):
    run(f"valid12 str{st}", entries(valid=12,strength=st))
for mr in (0.0,0.25,0.4,0.6):
    run(f"valid12 minrisk{mr}", entries(valid=12,min_risk_atr=mr))
for sess in ((7,20),(12,20),(12,21),(12,18),(13,20)):
    run(f"valid12 sess{sess}", entries(valid=12,sess=sess))
print("=== spread stress (valid12) ===")
e12=entries(valid=12)
for sp in (0.10,0.15,0.20,0.30,0.40):
    run(f"valid12 spread{sp}", e12, fixed_spread=sp)
print("=== trail variants valid12 ===")
for ts,ta,mode in ((0.0,2.5,"close"),(0.5,2.5,"close"),(0.5,3.0,"close"),(1.0,2.5,"close"),(0.5,2.5,"extreme"),(0.0,3.0,"extreme")):
    run(f"valid12 {mode} ts{ts} ta{ta}", e12, dict(trail_start_R=ts,trail_atr=ta,trail_mode=mode))
print("=== minrisk0.25 + spread stress ===")
e12m=entries(valid=12,min_risk_atr=0.25)
for sp in (0.12,0.2,0.3):
    run(f"minrisk.25 spread{sp}", e12m, fixed_spread=sp)
# monthly stats for valid12
r=L.simulate(S,build if False else e12, dict(BASE), label="v12", fixed_spread=0.12)
tr=r["_trades"]
from collections import defaultdict
by=defaultdict(list)
for t in tr: by[t["open"].strftime("%Y-%m")].append(t["R"])
months=sorted(by)
print("months",len(months),"neg months",sum(1 for m in months if sum(by[m])<0),"worst",sorted(((m,round(sum(by[m]),1)) for m in months), key=lambda x:x[1])[:5])
print("risk distribution quantiles:", [round(q,2) for q in [0.1,0.25,0.5,0.75,0.9]])
