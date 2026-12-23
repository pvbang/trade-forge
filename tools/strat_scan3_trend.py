import sys, warnings, bisect; warnings.filterwarnings("ignore"); sys.path.insert(0,"tools")
import research_lab as L
from datetime import timedelta
S=L.Series(["research/data/xau_M15_2019_2021.csv","research/data/xau_M15_2022_2025.csv","research/data/xau_M15.csv"])
N=S.n; ATR=S.atr(14); ATR50=S.atr(50); EMA20=S.ema(20); EMA50=S.ema(50); EMA200=S.ema(200)
# H1 resample
H1=[]; cur=None
for i in range(N):
    key=S.utc[i].strftime("%Y%m%d%H")
    if key!=cur:
        H1.append(dict(i=i,t=S.utc[i],h=S.h[i],l=S.l[i],c=S.c[i])); cur=key
    else:
        H1[-1]["h"]=max(H1[-1]["h"],S.h[i]); H1[-1]["l"]=min(H1[-1]["l"],S.l[i]); H1[-1]["c"]=S.c[i]
H1T=[x["t"] for x in H1]
H1C=[x["c"] for x in H1]
H1E50=S.ema(50,H1C); H1E100=S.ema(100,H1C)
# H1 ATR from H1 bars
def atr_hl(hl, period=14):
    out=[None]*len(hl); trs=[]; prev=None; s=0.0
    for i,(h,l,c) in enumerate(hl):
        tr=h-l if prev is None else max(h-l, abs(h-prev_c), abs(l-prev_c))
        trs.append(tr)
        if i>=period-1:
            if i==period-1: s=sum(trs[-period:])
            else: s=s-trs[-period-1]+tr
            out[i]=s/period
        prev, prev_c = h, c
    return out
H1ATR=atr_hl([(x["h"],x["l"],x["c"]) for x in H1],14)
H1IDX=[bisect.bisect_right(H1T, S.utc[i]-timedelta(hours=1))-1 for i in range(N)]
def bias_h1(i):
    k=H1IDX[i]
    if k<5 or H1E50[k] is None or H1E100[k] is None or H1E50[k-4] is None: return 0, None
    if H1C[k]>H1E50[k] and H1E50[k]>H1E100[k] and H1E50[k]>H1E50[k-4]: return 1, k
    if H1C[k]<H1E50[k] and H1E50[k]<H1E100[k] and H1E50[k]<H1E50[k-4]: return -1, k
    return 0, k

def trend_entries(sess=(12,20), maxext=1.5, buf=0.25, atr_ratio=0.8, strength=0.5, touch_lb=1, prev_break=True, min_atr=1.0, sl_mode="swing", sl_atr=1.5):
    out=[]
    for i in range(260,N-1):
        h=S.utc[i].hour
        if h<sess[0] or h>=sess[1]: continue
        if ATR[i] is None or EMA20[i] is None or ATR[i]<min_atr: continue
        if atr_ratio>0 and ATR50[i] and ATR[i]/ATR50[i] < atr_ratio: continue
        b,k=bias_h1(i)
        if b==0: continue
        if strength>0 and k is not None and H1ATR[k] and abs(H1C[k]-H1E50[k])/H1ATR[k] < strength: continue
        bar_h, bar_l, bar_o, bar_c = S.h[i], S.l[i], S.o[i], S.c[i]
        if b>0:
            touch=any(S.l[i-j]<=EMA20[i-j] for j in range(1,touch_lb+1))
            ok=touch and bar_c>bar_o and bar_c>EMA20[i] and (bar_c-EMA20[i])<=maxext*ATR[i]
            if prev_break: ok=ok and bar_c>S.h[i-1]
            if ok:
                sl = min(bar_l,S.l[i-1])-buf*ATR[i] if sl_mode=="swing" else bar_c - sl_atr*ATR[i]
                out.append(dict(i=i,dir=1,entry="market",sl=sl,tag="tL"))
        else:
            touch=any(S.h[i-j]>=EMA20[i-j] for j in range(1,touch_lb+1))
            ok=touch and bar_c<bar_o and bar_c<EMA20[i] and (EMA20[i]-bar_c)<=maxext*ATR[i]
            if prev_break: ok=ok and bar_c<S.l[i-1]
            if ok:
                sl = max(bar_h,S.h[i-1])+buf*ATR[i] if sl_mode=="swing" else bar_c + sl_atr*ATR[i]
                out.append(dict(i=i,dir=-1,entry="market",sl=sl,tag="tS"))
    return out

BASE=dict(trail_start_R=0.5, trail_atr=2.0, trail_mode="close", time_bars=96, conservative_fill=True)
def run(tag, e, cfg=None, **kw):
    c=dict(BASE); 
    if cfg: c.update(cfg)
    r=L.simulate(S,e,c,label=tag,fixed_spread=0.12,**kw)
    print(L.fmt(r)); return r

if __name__=="__main__":
    print("=== F1 base in lab (fixed spread 12pts, conservative fill) ===")
    e=trend_entries()
    run("F1 base close trail", e)
    run("F1 extreme trail", e, dict(trail_mode="extreme", trail_atr=2.5))
    for mode in ("close","extreme"):
        for ts in (0.0,0.5,1.0):
            for ta in (2.0,2.5,3.0):
                run(f"{mode} ts{ts} atr{ta}", e, dict(trail_mode=mode, trail_start_R=ts, trail_atr=ta))
    print("=== partials ===")
    for part in ([(1.0,0.5)],[(2.0,0.5)],[(1.0,0.3),(2.0,0.3)],[(1.0,0.5),(3.0,0.25)]):
        run(f"partial {part}", e, dict(partial=part))
    print("=== time bars ===")
    for tb in (48,96,192,480,2000):
        run(f"tb{tb}", e, dict(time_bars=tb))
    print("=== SL variants ===")
    for slm, sla in (("swing",0),("atr",1.0),("atr",1.5),("atr",2.0)):
        ee=trend_entries(sl_mode=slm, sl_atr=sla)
        run(f"sl {slm}{sla}", ee)
    for buf in (0.1,0.25,0.5,0.8):
        run(f"buf{buf}", trend_entries(buf=buf))
    print("=== sessions ===")
    for sess in ((0,24),(7,20),(12,20),(12,21),(13,20),(12,18),(18,24)):
        run(f"sess{sess}", trend_entries(sess=sess))
    print("=== maxext / filters / strength ===")
    for me in (1.0,1.5,2.5,4.0):
        run(f"maxext{me}", trend_entries(maxext=me))
    for ar in (0.0,0.6,0.8,1.0,1.2):
        run(f"atr_ratio>{ar}", trend_entries(atr_ratio=ar))
    for st in (0.0,0.25,0.5,0.8,1.2):
        run(f"strength>{st}", trend_entries(strength=st))
    for tlb in (1,2,3):
        run(f"touch{tlb}", trend_entries(touch_lb=tlb))
    run("no prev_break", trend_entries(prev_break=False))
    print("=== structure TP / fixed RR ===")
    # fixed tp variants via default_tp_r
    for rr in (1.5,2.0,3.0,5.0):
        run(f"fixed rr{rr} no trail", e, dict(trail_start_R=None, trail_atr=None, time_bars=96), default_tp_r=rr)
    # structure TP: opposite H1 extreme / last swing (test with tp = entry + (recent high - entry) when long)
    # build entries with structure TP: target = highest high of last 20 bars before entry for long, lowest low for short
    est=[]
    for x in e:
        i=x["i"]; entry_guess=S.c[i]
        if x["dir"]>0:
            tgt=max(S.h[i-20:i]) if max(S.h[i-20:i])>entry_guess else entry_guess+2*(entry_guess-x["sl"])
        else:
            tgt=min(S.l[i-20:i]) if min(S.l[i-20:i])<entry_guess else entry_guess-2*(x["sl"]-entry_guess)
        # require target at least 1R away
        risk=abs(entry_guess-x["sl"])
        if (tgt-entry_guess)*x["dir"] < 1.0*risk: continue
        est.append(dict(x, tp=tgt))
    run("struct TP 20-bar extreme", est, dict(trail_start_R=None, trail_atr=None, time_bars=96))
    print("=== H1 pullback ===")
    # aggregate H1 based strategy: use H1 series directly
    H1S=L.Series(["research/data/xauh_H1.csv"])
    # ensure only 2019-2026; skip
    A=H1S.atr(14); E20=H1S.ema(20); E50=H1S.ema(50); E100=H1S.ema(100)
    h1e=[]
    for i in range(260,H1S.n-1):
        if A[i] is None or E20[i] is None: continue
        if E50[i] is None or E100[i] is None: continue
        h=H1S.utc[i].hour
        if not (7<=h<21): continue
        bias=0
        if H1S.c[i]>E50[i] and E50[i]>E100[i] and E50[i]>E50[i-4]: bias=1
        elif H1S.c[i]<E50[i] and E50[i]<E100[i] and E50[i]<E50[i-4]: bias=-1
        if bias==0: continue
        if bias>0 and H1S.l[i-1]<=E20[i-1] and H1S.c[i]>H1S.o[i] and H1S.c[i]>E20[i] and H1S.c[i]>H1S.h[i-1]:
            h1e.append(dict(i=i,dir=1,entry="market",sl=min(H1S.l[i],H1S.l[i-1])-0.25*A[i],tag="h1L"))
        elif bias<0 and H1S.h[i-1]>=E20[i-1] and H1S.c[i]<H1S.o[i] and H1S.c[i]<E20[i] and H1S.c[i]<H1S.l[i-1]:
            h1e.append(dict(i=i,dir=-1,entry="market",sl=max(H1S.h[i],H1S.h[i-1])+0.25*A[i],tag="h1S"))
    for ts,ta,mode in ((0.5,2.0,"close"),(0.5,2.5,"extreme"),(1.0,2.5,"close")):
        r=L.simulate(H1S, h1e, dict(trail_start_R=ts,trail_atr=ta,trail_mode=mode,time_bars=96,conservative_fill=True), label=f"H1 {mode} ts{ts} atr{ta}", fixed_spread=0.12)
        print(L.fmt(r))
