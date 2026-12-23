import sys, warnings
warnings.filterwarnings("ignore")
sys.path.insert(0, "tools")
import research_sim as R
from datetime import datetime, timedelta
M15, UTC, N, ATR, EMA20, EMA50 = R.M15, R.UTC, R.N, R.ATR, R.EMA20, R.EMA50
is_dev = R.is_dev

# build daily levels + asian + london ranges (UTC)
pdh=[None]*N; pdl=[None]*N; ah=[None]*N; al=[None]*N; lh=[None]*N; ll=[None]*N
day_agg={}
for i,t in enumerate(UTC):
    if t.year!=2026: continue
    d=day_agg.setdefault(t.date(), dict(h=-1e9,l=1e9,ah=-1e9,al=1e9,lh=-1e9,ll=1e9))
    d["h"]=max(d["h"],M15[i]["h"]); d["l"]=min(d["l"],M15[i]["l"])
    if t.hour<7: d["ah"]=max(d["ah"],M15[i]["h"]); d["al"]=min(d["al"],M15[i]["l"])
    if 7<=t.hour<12: d["lh"]=max(d["lh"],M15[i]["h"]); d["ll"]=min(d["ll"],M15[i]["l"])
keys=sorted(day_agg)
for i,t in enumerate(UTC):
    if t.year!=2026: continue
    k=t.date(); idx=keys.index(k)
    if idx>0:
        p=day_agg[keys[idx-1]]; pdh[i]=p["h"]; pdl[i]=p["l"]
    d=day_agg[k]
    if t.hour>=7: ah[i]=d["ah"]; al[i]=d["al"]
    if t.hour>=12: lh[i]=d["lh"]; ll[i]=d["ll"]

def sweep_entries(mode="asian", sess=(7,20), wick=0.0, confirm=True, buf=0.25, level_mode="first",
                  min_atr=1.0, need_reclaim=True, two_bar=False, htf_aligned=False):
    out=[]; swept={}
    for i in range(60,N-1):
        if not is_dev(i) or ATR[i] is None or ATR[i]<min_atr: continue
        t=UTC[i]; h=t.hour
        if h<sess[0] or h>=sess[1]: continue
        b=M15[i]; p=M15[i-1]
        rng=b["h"]-b["l"]
        if rng<=0: continue
        uw=b["h"]-max(b["o"],b["c"]); lw=min(b["o"],b["c"])-b["l"]
        lv=[]
        if mode in ("asian","all") and ah[i] is not None and t.hour>=7:
            lv += [("AH",ah[i],-1),("AL",al[i],1)]
        if mode in ("pd","all") and pdh[i] is not None:
            lv += [("PH",pdh[i],-1),("PL",pdl[i],1)]
        if mode in ("lon","all") and lh[i] is not None and t.hour>=12:
            lv += [("LH",lh[i],-1),("LL",ll[i],1)]
        key=t.date(); sw=swept.setdefault(key,set())
        for name,lvl,d in lv:
            tag=(mode,name,d)
            if level_mode=="first" and tag in sw:
                continue
            if d<0 and b["h"]>lvl:
                sw.add(tag)
                rej = (b["c"]<lvl) if need_reclaim else True
                if wick>0: rej = rej and uw/rng>=wick
                if confirm: rej = rej and b["c"]<b["o"]
                if htf_aligned: rej = rej and EMA50[i] is not None and EMA20[i]<EMA50[i]
                if rej: out.append((i,-1,b["h"]+buf*ATR[i],"sw"+name))
            if d>0 and b["l"]<lvl:
                sw.add(tag)
                rej = (b["c"]>lvl) if need_reclaim else True
                if wick>0: rej = rej and lw/rng>=wick
                if confirm: rej = rej and b["c"]>b["o"]
                if htf_aligned: rej = rej and EMA50[i] is not None and EMA20[i]>EMA50[i]
                if rej: out.append((i,1,b["l"]-buf*ATR[i],"sw"+name))
    return out

def show(tag, entries, **kw):
    r=R.simulate(entries, label=tag, **kw)
    print(f"{tag:48s} n={r.get('n',0):4d} wr={r.get('wr',0):5.1f} avgR={r.get('avgR',0):+.3f} pf={r.get('pf',0):5.2f} sumR={r.get('sumR',0):6.1f} mdd={r.get('mdd_pct',0):4.1f}%")

if __name__=="__main__":
    for mode in ("asian","pd","lon","all"):
        for confirm,wick in ((True,0.0),(True,0.35),(False,0.0)):
            e=sweep_entries(mode, confirm=confirm, wick=wick)
            show(f"sweep {mode} conf{confirm} wick{wick} rr2", e, rr=2.0, max_bars=32, be_r=1.0)
    print("--- rr sweep asian(all confirm)")
    for rr in (1.5,2.0,2.5,3.0):
        e=sweep_entries("all", confirm=False, wick=0.0)
        show(f"sweep all noconf rr{rr}", e, rr=rr, max_bars=32, be_r=1.0)
    print("--- htf aligned")
    for mode in ("asian","pd","all"):
        e=sweep_entries(mode, confirm=False, htf_aligned=True)
        show(f"sweep {mode} aligned rr2", e, rr=2.0, max_bars=32, be_r=1.0)
    print("--- sessions")
    for sess in ((7,12),(12,20),(7,20),(0,24)):
        e=sweep_entries("all", sess=sess, confirm=False)
        show(f"sweep all sess{sess} rr2", e, rr=2.0, max_bars=32, be_r=1.0)
