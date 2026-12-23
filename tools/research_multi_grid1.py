import sys, warnings
warnings.filterwarnings("ignore")
sys.path.insert(0,"tools")
import research_multi as M
from datetime import datetime
N, UTC, M15, ATR, EMA20, EMA50, EMA200, RSI14, H1, H1C, H1E50, H1E100, H1E20, H1ATR, h1_at, pd_levels = (
    M.N, M.UTC, M.M15, M.ATR, M.EMA20, M.EMA50, M.EMA200, M.RSI14, M.H1, M.H1C, M.H1E50, M.H1E100, M.H1E20, M.H1ATR, M.h1_at, M.pd_levels)

def is_2026(i): return UTC[i].year == 2026

def trend_entries(sess=(0,24), rr=2.5, buf=0.25, maxext=1.5, bias_mode="h1_50_100", min_atr=1.0, years=None):
    out=[]
    for i in range(250, N-1):
        if years and UTC[i].year not in years: continue
        h=UTC[i].hour
        if h<sess[0] or h>=sess[1]: continue
        if ATR[i] is None or EMA20[i] is None or ATR[i]<min_atr: continue
        k=h1_at(i); bias=0
        if bias_mode=="h1_50_100":
            if k>=5 and H1E50[k] and H1E100[k] and H1E50[k-4]:
                if H1C[k]>H1E50[k] and H1E50[k]>H1E100[k] and H1E50[k]>H1E50[k-4]: bias=1
                elif H1C[k]<H1E50[k] and H1E50[k]<H1E100[k] and H1E50[k]<H1E50[k-4]: bias=-1
        elif bias_mode=="none":
            bias = 1 if EMA20[i]>EMA50[i] else -1
        if bias==0: continue
        b=M15[i]; p=M15[i-1]
        if bias>0:
            if p["l"]<=EMA20[i-1] and b["c"]>b["o"] and b["c"]>EMA20[i] and (b["c"]-EMA20[i])<=maxext*ATR[i] and b["c"]>p["h"]:
                out.append((i,1,min(b["l"],p["l"])-buf*ATR[i],"t"))
        else:
            if p["h"]>=EMA20[i-1] and b["c"]<b["o"] and b["c"]<EMA20[i] and (EMA20[i]-b["c"])<=maxext*ATR[i] and b["c"]<p["l"]:
                out.append((i,-1,max(b["h"],p["h"])+buf*ATR[i],"t"))
    return out

def rsi_entries(lo=25, hi=75, sl_atr=1.5, session=None, use_ema_filter=False, years=None):
    out=[]
    for i in range(50, N-1):
        if years and UTC[i].year not in years: continue
        if RSI14[i] is None or ATR[i] is None: continue
        if session and not (session[0]<=UTC[i].hour<session[1]): continue
        b=M15[i]
        if RSI14[i] < lo:
            if use_ema_filter and not (b["c"] < EMA200[i]): continue
            out.append((i,1,b["c"]-sl_atr*ATR[i],"rL"))
        elif RSI14[i] > hi:
            if use_ema_filter and not (b["c"] > EMA200[i]): continue
            out.append((i,-1,b["c"]+sl_atr*ATR[i],"rS"))
    return out

def sweep_entries(mode="asian", sess=(0,24), confirm=False, wick=0.0, buf=0.25, years=None, aligned=0):
    out=[]; sw={}
    for i in range(60, N-1):
        if years and UTC[i].year not in years: continue
        if ATR[i] is None or ATR[i]<1.0: continue
        h=UTC[i].hour
        if h<sess[0] or h>=sess[1]: continue
        b=M15[i]; rng=b["h"]-b["l"]
        if rng<=0: continue
        uw=b["h"]-max(b["o"],b["c"]); lw=min(b["o"],b["c"])-b["l"]
        lv=[]
        if mode in ("asian","all") and h>=7:
            d=M.D1[UTC[i].date()]
            if d["al"]<1e9: lv += [("AH",d["ah"],-1),("AL",d["al"],1)]
        if mode in ("pd","all"):
            ph,pl=pd_levels(i)
            if ph: lv += [("PH",ph,-1),("PL",pl,1)]
        key=UTC[i].date(); s=sw.setdefault(key,set())
        for name,lvl,dr in lv:
            tag=(name,dr)
            if tag in s: continue
            if dr<0 and b["h"]>lvl:
                s.add(tag)
                rej = b["c"]<lvl
                if wick>0: rej = rej and uw/rng>=wick
                if confirm: rej = rej and b["c"]<b["o"]
                if aligned and not (EMA20[i]<EMA50[i]): rej=False
                if rej: out.append((i,-1,b["h"]+buf*ATR[i],"sw"))
            elif dr>0 and b["l"]<lvl:
                s.add(tag)
                rej = b["c"]>lvl
                if wick>0: rej = rej and lw/rng>=wick
                if confirm: rej = rej and b["c"]>b["o"]
                if aligned and not (EMA20[i]>EMA50[i]): rej=False
                if rej: out.append((i,1,b["l"]-buf*ATR[i],"sw"))
    return out

if __name__=="__main__":
    print("bars", N, M15[0]["t"], M15[-1]["t"])
    print("== trend pullback")
    for sess in ((0,24),(7,12),(12,20),(12,21),(7,20),(13,20),(12,18)):
        e=trend_entries(sess=sess, rr=2.5)
        r=M.simulate(e, rr=2.5, max_bars=48, be_r=1.0, label=f"trend sess{sess} rr2.5")
        print(M.fmt(r))
    print("== RSI fade")
    for lo,hi in ((25,75),(30,70),(20,80)):
        for slx in (1.5, 2.5):
            e=rsi_entries(lo,hi,slx)
            for rr in (1.5, 2.0):
                r=M.simulate(e, rr=rr, max_bars=16, label=f"rsi {lo}/{hi} sl{slx} rr{rr}")
                print(M.fmt(r))
    print("== sweep")
    for mode in ("asian","pd"):
        for confirm in (False,True):
            e=sweep_entries(mode, confirm=confirm)
            for rr in (1.5, 2.5):
                r=M.simulate(e, rr=rr, max_bars=32, label=f"sweep {mode} c{confirm} rr{rr}")
                print(M.fmt(r))
