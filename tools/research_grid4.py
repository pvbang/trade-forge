import sys, warnings
warnings.filterwarnings("ignore")
sys.path.insert(0, "tools")
import research_sim as R
from datetime import datetime, timedelta
M15, UTC, N, ATR, EMA20, EMA50 = R.M15, R.UTC, R.N, R.ATR, R.EMA20, R.EMA50
H1, H1C, H1E50, H1E100, h1_last_closed, is_dev = R.H1, R.H1C, R.H1E50, R.H1E100, R.h1_last_closed, R.is_dev

def entries(rr=3.0, buf=0.25, maxext=1.5, sess=(7,20), bias_mode="strict", require_prev_break=True,
            touch_lookback=1, htf_slope=True, use_trail=None, stop_hour=None):
    out=[]
    for i in range(60,N-1):
        if not is_dev(i) or ATR[i] is None or ATR[i]<1.0: continue
        t=UTC[i]; h=t.hour
        if h<sess[0] or h>=sess[1]: continue
        k=h1_last_closed[i]; bias=0
        if k>=5 and H1E50[k] and H1E100[k] and H1E50[k-4]:
            if bias_mode=="strict":
                if H1C[k]>H1E50[k] and H1E50[k]>H1E100[k] and (not htf_slope or H1E50[k]>H1E50[k-4]): bias=1
                elif H1C[k]<H1E50[k] and H1E50[k]<H1E100[k] and (not htf_slope or H1E50[k]<H1E50[k-4]): bias=-1
            elif bias_mode=="noslope":
                if H1C[k]>H1E50[k] and H1E50[k]>H1E100[k]: bias=1
                elif H1C[k]<H1E50[k] and H1E50[k]<H1E100[k]: bias=-1
            elif bias_mode=="ema100slope":
                if H1C[k]>H1E100[k] and H1E100[k]>H1E100[k-4]: bias=1
                elif H1C[k]<H1E100[k] and H1E100[k]<H1E100[k-4]: bias=-1
            elif bias_mode=="structure":
                # higher highs & higher lows in last 10 H1 bars
                if k>=10:
                    hh=max(x["h"] for x in H1[k-5:k+1])>max(x["h"] for x in H1[k-10:k-5])
                    hl=min(x["l"] for x in H1[k-5:k+1])>min(x["l"] for x in H1[k-10:k-5])
                    lh=max(x["h"] for x in H1[k-5:k+1])<max(x["h"] for x in H1[k-10:k-5])
                    ll=min(x["l"] for x in H1[k-5:k+1])<min(x["l"] for x in H1[k-10:k-5])
                    if hh and hl and H1C[k]>H1E50[k]: bias=1
                    elif lh and ll and H1C[k]<H1E50[k]: bias=-1
        if bias==0: continue
        b=M15[i]; p=M15[i-1]
        if bias>0:
            touch=any(M15[i-j]["l"]<=EMA20[i-j] for j in range(1,touch_lookback+1))
            ok=touch and b["c"]>b["o"] and b["c"]>EMA20[i] and (b["c"]-EMA20[i])<=maxext*ATR[i]
            if require_prev_break: ok=ok and b["c"]>p["h"]
            if ok: out.append((i,1,min(b["l"],p["l"])-buf*ATR[i],"t"))
        else:
            touch=any(M15[i-j]["h"]>=EMA20[i-j] for j in range(1,touch_lookback+1))
            ok=touch and b["c"]<b["o"] and b["c"]<EMA20[i] and (EMA20[i]-b["c"])<=maxext*ATR[i]
            if require_prev_break: ok=ok and b["c"]<p["l"]
            if ok: out.append((i,-1,max(b["h"],p["h"])+buf*ATR[i],"t"))
    return out

def show(tag, entries, **kw):
    r=R.simulate(entries, label=tag, **kw)
    print(f"{tag:46s} n={r.get('n',0):4d} wr={r.get('wr',0):5.1f} avgR={r.get('avgR',0):+.3f} pf={r.get('pf',0):5.2f} sumR={r.get('sumR',0):6.1f} mdd={r.get('mdd_pct',0):4.1f}%")

if __name__=="__main__":
    for bm in ("strict","noslope","ema100slope","structure"):
        e=entries(rr=3.0, bias_mode=bm)
        show(f"bias {bm} rr3 be1", e, rr=3.0, max_bars=48, be_r=1.0)
    for tlb in (1,2,3):
        e=entries(rr=3.0, touch_lookback=tlb)
        show(f"touch_lb{tlb} rr3 be1", e, rr=3.0, max_bars=48, be_r=1.0)
    for rr in (2.5,3.0,3.5):
        for be in (None,1.0):
            e=entries(rr=rr)
            show(f"rr{rr} be{be} mb48", e, rr=rr, max_bars=48, be_r=be)
            show(f"rr{rr} be{be} mb72", e, rr=rr, max_bars=72, be_r=be)
    # monthly split of best-config trades
    e=entries(rr=3.0); e=entries(rr=3.0)
    res=R.simulate(e, rr=3.0, max_bars=48, be_r=1.0)
    # need trade list -> modify simulate not to summarize? recompute inline
    print("--- combined trend+orb+asian sweep (rr3)")
    import research_grid2 as G2, research_grid3 as G3
    ev=entries(rr=3.0)+G2.orb_entries(rr=3.0, buf=0.0, endh=10, mins=30)
    show("trend rr3 + orb rr3 mix", sorted(ev), rr=3.0, max_bars=48, be_r=1.0)
    ev=entries(rr=3.0)+G3.sweep_entries("asian", confirm=False, wick=0.0)
    show("trend rr3 + asian sweep rr3", sorted(ev), rr=3.0, max_bars=48, be_r=1.0)
