import pandas as pd, numpy as np, sys
sys.stdout.reconfigure(encoding="utf-8", errors="replace")
dfs=[]
for f in ["research/data/xau_M15_2019_2021.csv","research/data/xau_M15_2022_2025.csv","research/data/xau_M15.csv"]:
    x=pd.read_csv(f); x["t"]=pd.to_datetime(x["time"],format="%Y.%m.%d %H:%M:%S"); dfs.append(x)
m=pd.concat(dfs).drop_duplicates("t").set_index("t").sort_index()
h1=m.resample("60min").agg({"open":"first","high":"max","low":"min","close":"last","tick_volume":"sum"}).dropna()
h1.to_csv("research/data/xau_H1_2019_2026.csv")
h=h1["high"].values; l=h1["low"].values; c=h1["close"].values; o=h1["open"].values; n=len(h1)
tr=np.maximum(h-l, np.maximum(np.abs(h-np.roll(c,1)), np.abs(l-np.roll(c,1)))); tr[0]=h[0]-l[0]
atr=pd.Series(tr).ewm(alpha=1/14,adjust=False).mean().values
ema=pd.Series(c).ewm(span=200,adjust=False).mean().values
df_idx=h1.index
COST=0.15
def sim(sig_idx, sig_dir, sl_atr=2.0, trail_atr=3.0, maxbars=200, name=""):
    Rs=[]; yrs=[]
    for i,d in zip(sig_idx, sig_dir):
        if i+2>=n: continue
        e = o[i+1] + (COST/2 if d>0 else -COST/2)  # half spread each side, no slip
        risk = sl_atr*atr[i]
        sl = e - d*risk
        cur = sl; best = e; ex=None
        for j in range(i+1, min(n, i+1+maxbars)):
            if d>0:
                if l[j] <= cur: ex = cur; break
                best=max(best,h[j]); ns = best - trail_atr*atr[j]
                if ns > cur: cur = ns
            else:
                if h[j] >= cur: ex = cur; break
                best=min(best,l[j]); ns = best + trail_atr*atr[j]
                if ns < cur: cur = ns
        if ex is None: ex = c[min(n-1,i+maxbars)]
        net = (ex - e)*d - COST
        Rs.append(net/risk); yrs.append(df_idx[i].year)
    if len(Rs)<30: print(name,"n",len(Rs)); return
    R=np.array(Rs); yrs=np.array(yrs); pf = R[R>0].sum()/abs(R[R<=0].sum())
    per=" ".join(f"{y}:{R[yrs==y].mean():+.2f}({(yrs==y).sum()})" for y in range(2019,2027) if (yrs==y).sum()>0)
    print(f"{name:38s} n={len(R):4d} avgR={R.mean():+.3f} pf={pf:.2f} wr={100*(R>0).mean():.1f}% | {per}")
for N in (24,48,96,192):
    hh = pd.Series(h).rolling(N).max().shift(1).values; ll=pd.Series(l).rolling(N).min().shift(1).values
    up = (c>hh)&(c>ema); dn=(c<ll)&(c<ema)
    # first breakout only: skip if already in position handled by gaps below
    # dedupe overlapping: take signals spaced
    for sl,tl in ((1.5,2.5),(2.0,3.0),(1.0,2.0)):
        for side,mask,d in (("L",up,1),("S",dn,-1),("LS",up|dn,None)):
            idx=np.where(mask)[0]
            if side=="LS": dirs=np.where(c[idx]>ema[idx],1,-1)
            else: dirs=np.full(len(idx),d)
            # enforce non-overlap sequential
            keep=[]
            last_end=-1
            for k,(i,dd) in enumerate(zip(idx,dirs)):
                if i<=last_end: continue
                keep.append((i,dd)); last_end=i+1+ (200 if False else 60)
            sim([k[0] for k in keep],[k[1] for k in keep],sl,tl,200,f"N{N} {side} sl{sl} tl{tl}")
