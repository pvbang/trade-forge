import sys, warnings, statistics
warnings.filterwarnings("ignore")
sys.path.insert(0,"tools")
import research_sim as R
from datetime import datetime, timedelta, date
M15,UTC,N,ATR,EMA20,EMA50=R.M15,R.UTC,R.N,R.ATR,R.EMA20,R.EMA50

def fwd(i,k):
    if i+k>=N: return None
    return M15[i+k]["c"]-M15[i]["c"]

def report(name, idx, k=4, dirn=1):
    vals=[dirn*fwd(i,k) for i in idx if fwd(i,k) is not None and is_dev(i)]
    if not vals: print(name,"n=0"); return
    pos=sum(1 for v in vals if v>0)
    print(f"{name:52s} n={len(vals):4d} mean={statistics.mean(vals):+.3f} med={statistics.median(vals):+.3f} win={100*pos/len(vals):.1f}% meanATR={statistics.mean(vals)/1:+.2f}$")

def is_dev(i): return UTC[i] < datetime(2026,9,1)

# hourly drift
print("=== hourly drift (M15 close-to-close, dev 2026)")
byh={}
for i in range(1,N):
    if UTC[i].year!=2026: continue
    h=UTC[i].hour
    byh.setdefault(h,[]).append((M15[i]["c"]-M15[i-1]["c"], M15[i]["h"]-M15[i]["l"]))
for h in sorted(byh):
    a=byh[h]; print(f"UTC {h:02d}: n={len(a)} meanc={statistics.mean(x[0] for x in a):+.3f} range={statistics.mean(x[1] for x in a):.2f}")

print("=== sweep Asian (close back in) forward returns")
# build asian range by UTC date
day={}
for i in range(N):
    d=UTC[i].date()
    a=day.setdefault(d,[1e9,-1e9])
    if UTC[i].hour<7: a[0]=min(a[0],M15[i]["l"]); a[1]=max(a[1],M15[i]["h"])
for k in (2,4,8):
    up=[]; dn=[]
    for i in range(60,N-1):
        if UTC[i].hour<7 or UTC[i].hour>=20: continue
        ah,al=day[UTC[i].date()]
        if al>=1e9: continue
        b=M15[i]
        if b["l"]<al and b["c"]>al: up.append(i)
        if b["h"]>ah and b["c"]<ah: dn.append(i)
    report(f"sweepAL close-back k={k} long", up, k, 1)
    report(f"sweepAH close-back k={k} short", dn, k, -1)

print("=== big bar continuation/reversal")
for mult in (1.5,2.0,2.5):
    up=[]; dn=[]
    for i in range(60,N-1):
        if ATR[i] is None: continue
        rng=M15[i]["h"]-M15[i]["l"]
        if rng>mult*ATR[i]:
            (up if M15[i]["c"]>M15[i]["o"] else dn).append(i)
    for k in (4,8):
        report(f"bigbar>{mult}ATR bull k={k} long", up, k, 1)
        report(f"bigbar>{mult}ATR bull k={k} short(fade)", up, k, -1)
        report(f"bigbar>{mult}ATR bear k={k} short", dn, k, -1)
        report(f"bigbar>{mult}ATR bear k={k} long(fade)", dn, k, 1)

print("=== 3 consecutive bars same direction")
up=[]; dn=[]
for i in range(60,N-1):
    d3=[1 if M15[i-j]["c"]>M15[i-j]["o"] else -1 for j in range(3)]
    if all(x==1 for x in d3): up.append(i)
    if all(x==-1 for x in d3): dn.append(i)
for k in (4,8):
    report(f"3bull k={k} long", up, k, 1); report(f"3bull k={k} short", up, k, -1)
    report(f"3bear k={k} short", dn, k, -1); report(f"3bear k={k} long", dn, k, 1)

print("=== round number touch (x00 / x50) at 2026")
up=[]; dn=[]
for i in range(60,N-1):
    b=M15[i]; p=M15[i-1]
    for lvl in (50.0, 100.0):
        base=round(p["c"]/lvl)*lvl
        if abs(base-p["c"])<0.8*lvl: continue
        if b["l"]<=base and b["c"]>base: up.append(i)
        if b["h"]>=base and b["c"]<base: dn.append(i)
for k in (4,8):
    report(f"round-bounce k={k} long", up, k, 1); report(f"round-bounce k={k} short", up, k, -1)
    report(f"round-reject k={k} short", dn, k, -1)

print("=== RSI(14) extremes M15")
# compute rsi
def rsi(closes, p=14):
    out=[None]*len(closes); g=l=0
    for i in range(1,len(closes)):
        ch=closes[i]-closes[i-1]
        if i<=p:
            g+=max(ch,0); l+=max(-ch,0)
            if i==p:
                ag,al=g/p,l/p; out[i]=100*ag/(ag+al) if ag+al>0 else 50
        else:
            ag=(ag*(p-1)+max(ch,0))/p; al=(al*(p-1)+max(-ch,0))/p
            out[i]=100*ag/(ag+al) if ag+al>0 else 50
    return out
RSI=rsi([b["c"] for b in M15],14)
for th in (25,30,70,75):
    idx=[i for i in range(60,N-1) if RSI[i] is not None and (RSI[i]<th if th<50 else RSI[i]>th)]
    d=1 if th<50 else -1
    for k in (4,8):
        report(f"RSI<{th if th<50 else '>'+str(th)} k={k} dir{d}", idx, k, d)
