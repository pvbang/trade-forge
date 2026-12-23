import pandas as pd, numpy as np, sys
sys.stdout.reconfigure(encoding="utf-8", errors="replace")
h1=pd.read_csv("research/data/xau_H1_2019_2026.csv"); h1["t"]=pd.to_datetime(h1["t"]); h1=h1.set_index("t")
h=h1["high"].values; l=h1["low"].values; c=h1["close"].values; o=h1["open"].values; n=len(h1)
tr=np.maximum(h-l, np.maximum(np.abs(h-np.roll(c,1)), np.abs(l-np.roll(c,1)))); tr[0]=h[0]-l[0]
atr=pd.Series(tr).ewm(alpha=1/14,adjust=False).mean().values
ema=pd.Series(c).ewm(span=200,adjust=False).mean().values
COST=0.15
def sim(N=192, sl_atr=1.0, trail_atr=2.0, maxbars=200, ema_filter=True, long_only=True, name=""):
    hh=pd.Series(h).rolling(N).max().shift(1).values; ll=pd.Series(l).rolling(N).min().shift(1).values
    i=60; trades=[]
    while i < n-2:
        up = c[i]>hh[i] and (not ema_filter or c[i]>ema[i])
        dn = (not long_only) and c[i]<ll[i] and (not ema_filter or c[i]<ema[i])
        if not (up or dn): i+=1; continue
        d = 1 if up else -1
        e = o[i+1] + (COST/2 if d>0 else -COST/2)
        risk = sl_atr*atr[i]; sl=e-d*risk; cur=sl; best=e; ex=None; j=i+1
        while j < min(n, i+1+maxbars):
            if d>0:
                if l[j] <= cur: ex=cur; break
                best=max(best,h[j]); ns=best-trail_atr*atr[j]
                if ns>cur: cur=ns
            else:
                if h[j] >= cur: ex=cur; break
                best=min(best,l[j]); ns=best+trail_atr*atr[j]
                if ns<cur: cur=ns
            j+=1
        if ex is None: ex=c[min(n-1,i+maxbars)]; j=min(n-1,i+maxbars)
        net=(ex-e)*d - COST
        trades.append((h1.index[i], net/risk, net))
        i = j+1
    if len(trades)<10: print(name,"n",len(trades)); return
    R=np.array([x[1] for x in trades]); yrs=np.array([x[0].year for x in trades])
    pf=R[R>0].sum()/abs(R[R<=0].sum())
    eq=1.0; peak=1.0; mdd=0.0
    for r in R: eq*=1+0.01*r; peak=max(peak,eq); mdd=max(mdd,(peak-eq)/peak)
    per=" ".join(f"{y}:{R[yrs==y].mean():+.2f}({(yrs==y).sum()})" for y in range(2019,2027) if (yrs==y).sum()>0)
    # yearly sums
    print(f"{name:34s} n={len(R):4d} avgR={R.mean():+.3f} pf={pf:.2f} wr={100*(R>0).mean():.1f}% MDD1%={100*mdd:4.1f}% | {per}")
for N in (96,192,240):
    for sl,tl in ((1.0,2.0),(1.5,2.5),(2.0,3.0),(0.75,1.5)):
        sim(N,sl,tl,300,True,True,f"H1 N{N} L sl{sl} tl{tl}")
        sim(N,sl,tl,300,False,True,f"H1 N{N} L noEMA sl{sl} tl{tl}")
print("--- both sides")
for N in (96,192):
    for sl,tl in ((1.0,2.0),(1.5,2.5)):
        sim(N,sl,tl,300,True,False,f"H1 N{N} LS sl{sl} tl{tl}")
