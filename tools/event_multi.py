import sys, warnings, statistics
warnings.filterwarnings("ignore")
sys.path.insert(0,"tools")
import research_multi as M
N, UTC, M15, ATR, RSI14 = M.N, M.UTC, M.M15, M.ATR, M.RSI14

def stats_by_year(name, idx, k=4, dirn=1):
    out=[]
    for y in range(2022, 2027):
        vals=[dirn*(M15[i+k]["c"]-M15[i]["c"]) for i in idx if i+k<N and UTC[i].year==y]
        if not vals: continue
        pos=sum(1 for v in vals if v>0)
        out.append(f"{y}:{statistics.mean(vals):+.2f}/{100*pos/len(vals):.0f}%({len(vals)})")
    print(f"{name:34s} " + " ".join(out))

print("--- hourly drift M15 (per bar $) by year")
byh={}
for i in range(1,N):
    byh.setdefault(UTC[i].hour,[]).append(i)
for h in sorted(byh):
    vals=[M15[i]["c"]-M15[i-1]["c"] for i in byh[h]]
    yr={}
    for i in byh[h]: yr.setdefault(UTC[i].year,[]).append(M15[i]["c"]-M15[i-1]["c"])
    print(f"UTC {h:02d}: all={statistics.mean(vals):+.4f} " + " ".join(f"{y}:{statistics.mean(v):+.3f}" for y,v in sorted(yr.items())))
print("--- RSI<25 k=4 long")
idx=[i for i in range(50,N-4) if RSI14[i] is not None and RSI14[i]<25]
stats_by_year("RSI<25 long k4", idx, 4, 1)
stats_by_year("RSI<25 long k8", idx, 8, 1)
idx=[i for i in range(50,N-4) if RSI14[i] is not None and RSI14[i]>75]
stats_by_year("RSI>75 short k4", idx, 4, -1)
stats_by_year("RSI>75 short k8", idx, 8, -1)
print("--- big bear bar >2 ATR fade long")
idx=[i for i in range(50,N-8) if ATR[i] and M15[i]["c"]<M15[i]["o"] and (M15[i]["h"]-M15[i]["l"])>2*ATR[i]]
stats_by_year("bigbear fade k4", idx, 4, 1)
stats_by_year("bigbear fade k8", idx, 8, 1)
print("--- Asian range breakout continuation")
idx=[]
for i in range(60,N-8):
    h=UTC[i].hour
    if h<7 or h>=14: continue
    d=M.D1[UTC[i].date()]
    if d["al"]>=1e9: continue
    b=M15[i]
    if b["c"]>d["ah"] and b["c"]>b["o"]: idx.append((i,1))
    elif b["c"]<d["al"] and b["c"]<b["o"]: idx.append((i,-1))
for k in (4,8):
    for y in range(2022,2027):
        vals=[d*(M15[i+k]["c"]-M15[i]["c"]) for i,d in idx if i+k<N and UTC[i].year==y]
        if vals: print(f"ARB k{k} {y}: n={len(vals)} mean={statistics.mean(vals):+.2f} win={100*sum(1 for v in vals if v>0)/len(vals):.0f}%")
