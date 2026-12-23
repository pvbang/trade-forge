import sys, warnings; warnings.filterwarnings("ignore"); sys.path.insert(0,"tools")
import research_lab as L
S=L.Series(["research/data/xau_M15_2022_2025.csv","research/data/xau_M15.csv"])
N=S.n; ATR=S.atr(14); ATR50=S.atr(50); EMA20=S.ema(20); EMA50=S.ema(50); EMA200=S.ema(200)
# H1 EMA50/100 from resampled M15 (UTC hour bars) for bias test
def make_h1(S):
    h1=[]; cur=None
    for i in range(S.n):
        key=S.utc[i].strftime("%Y%m%d%H")
        if key!=cur:
            h1.append(dict(i=i,t=S.utc[i],h=S.h[i],l=S.l[i],c=S.c[i])); cur=key
        else:
            h1[-1]["h"]=max(h1[-1]["h"],S.h[i]); h1[-1]["l"]=min(h1[-1]["l"],S.l[i]); h1[-1]["c"]=S.c[i]
    return h1
H1=make_h1(S)
H1C=[x["c"] for x in H1]; H1E50=S.ema(50,H1C); H1E100=S.ema(100,H1C)
import bisect
def h1_last(i):
    # last closed H1: index of bar whose end <= S.utc[i]
    j=bisect.bisect_right([x["t"] for x in H1], S.utc[i] - __import__("datetime").timedelta(hours=1)) - 1
    return j
H1IDX=[h1_last(i) for i in range(N)]
def bias_h1(i):
    k=H1IDX[i]
    if k<5 or H1E50[k] is None or H1E100[k] is None: return 0
    if H1C[k]>H1E50[k] and H1E50[k]>H1E100[k] and H1E50[k]>H1E50[k-4]: return 1
    if H1C[k]<H1E50[k] and H1E50[k]<H1E100[k] and H1E50[k]<H1E50[k-4]: return -1
    return 0
def bias_m15(i):
    if EMA50[i] is None or EMA200[i] is None: return 0
    if S.c[i]>EMA50[i] and EMA50[i]>EMA200[i]: return 1
    if S.c[i]<EMA50[i] and EMA50[i]<EMA200[i]: return -1
    return 0

def fvg_entries(min_gap=0.15, bias="m15", valid=12, frac=0.5, impulse=1.0, slbuf=0.15, sess=None, side="both", fresh_only=True):
    out=[]
    for i in range(260,N-1):
        if ATR[i] is None or ATR[i]<1.0: continue
        if sess and not (sess[0]<=S.utc[i].hour<sess[1]): continue
        b = bias_m15(i) if bias=="m15" else (bias_h1(i) if bias=="h1" else 0)
        if S.l[i] > S.h[i-2]:
            gap=S.l[i]-S.h[i-2]; imp=abs(S.c[i]-S.o[i])+abs(S.c[i-1]-S.o[i-1])
            if gap>=min_gap*ATR[i] and imp>=impulse*ATR[i]:
                if side in ("both","long") and (bias=="none" or b>=0):
                    top=S.l[i]; bot=S.h[i-2]; lim=top-frac*(top-bot); sl=bot-slbuf*ATR[i]
                    out.append(dict(i=i,dir=1,entry=lim,valid=valid,sl=sl,tag="fvgL"))
        if S.h[i] < S.l[i-2]:
            gap=S.l[i-2]-S.h[i]; imp=abs(S.c[i]-S.o[i])+abs(S.c[i-1]-S.o[i-1])
            if gap>=min_gap*ATR[i] and imp>=impulse*ATR[i]:
                if side in ("both","short") and (bias=="none" or b<=0):
                    bot=S.h[i]; top=S.l[i-2]; lim=bot+frac*(top-bot); sl=top+slbuf*ATR[i]
                    out.append(dict(i=i,dir=-1,entry=lim,valid=valid,sl=sl,tag="fvgS"))
    return out

def run(tag, e, cfg, **kw):
    r=L.simulate(S,e,cfg,label=tag,**kw)
    print(L.fmt(r)); return r

base=dict(trail_start_R=0.5, trail_atr=2.0, trail_mode="extreme", time_bars=96, conservative_fill=True)
print("=== FVG bias + conservative fill ===")
for bias in ("none","m15","h1"):
    e=fvg_entries(bias=bias)
    r=run(f"fvg bias={bias} base", e, base)
print("=== grid: min_gap / impulse / frac / slbuf ===")
for mg in (0.08,0.15,0.25,0.4):
    run(f"gap{mg}", fvg_entries(min_gap=mg,bias="h1"), base)
for imp in (0.6,1.0,1.5,2.0):
    run(f"impulse{imp}", fvg_entries(impulse=imp,bias="h1"), base)
for fr in (0.3,0.5,0.7,1.0):
    run(f"frac{fr}", fvg_entries(frac=fr,bias="h1"), base)
for sb in (0.05,0.15,0.3,0.5):
    run(f"slbuf{sb}", fvg_entries(slbuf=sb,bias="h1"), base)
for v in (4,8,12,24,48):
    run(f"valid{v}", fvg_entries(valid=v,bias="h1"), base)
print("=== exit params (bias=h1, gap.15) ===")
e=fvg_entries(bias="h1")
for mode in ("close","extreme"):
    for ts in (0.0,0.5,1.0):
        for ta in (1.5,2.0,2.5,3.0):
            cfg=dict(trail_start_R=ts, trail_atr=ta, trail_mode=mode, time_bars=96, conservative_fill=True)
            run(f"{mode} ts{ts} atr{ta}", e, cfg)
print("=== time_bars / partial ===")
for tb in (48,96,192,384):
    cfg=dict(base); cfg["time_bars"]=tb
    run(f"timebars{tb}", e, cfg)
for part in ([], [(1.0,0.5)],[(2.0,0.5)],[(1.0,0.3),(2.0,0.3)]):
    cfg=dict(base); cfg["partial"]=part
    run(f"partial{part}", e, cfg)
print("=== sessions ===")
for sess in ((0,24),(7,20),(12,20),(12,16),(16,21),(7,12)):
    run(f"sess{sess}", fvg_entries(bias="h1",sess=sess), base)
print("=== side ===")
run("long only", fvg_entries(bias="h1",side="long"), base)
run("short only", fvg_entries(bias="h1",side="short"), base)
print("=== fixed RR ===")
for rr in (2.0,3.0,4.0,5.0):
    run(f"rr{rr}", e, dict(time_bars=96, conservative_fill=True), default_tp_r=rr)
