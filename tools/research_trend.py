import sys, warnings, math
warnings.filterwarnings("ignore")
sys.path.insert(0,"tools")
import research_multi as M
from datetime import timedelta
N, UTC, M15, ATR, EMA20, EMA50, EMA200, H1, H1C, H1E50, H1E100, h1_at = (
    M.N, M.UTC, M.M15, M.ATR, M.EMA20, M.EMA50, M.EMA200, M.H1, M.H1C, M.H1E50, M.H1E100, M.h1_at)

def is_dst(u):
    y=u.year
    return M.last_sunday(y,3) <= u - timedelta(hours=1) < M.last_sunday(y,10)

def swap_cost(open_u, close_u, d, lot=0.1):
    def tosrv(t): return t + timedelta(hours=3 if is_dst(t) else 2)
    s0=tosrv(open_u); s1=tosrv(close_u)
    days=(s1.date()-s0.date()).days
    if days<=0: return 0.0
    total=0
    for k in range(1, days+1):
        dd=s0.date()+timedelta(days=k)
        total += 3 if dd.weekday()==2 else 1
    return (-66.9 if d>0 else 29.5)*lot*total

def trend_entries(sess=(12,20), maxext=1.5, buf=0.25, bias_mode="h1_50_100", min_atr=1.0, body=0.0, years=None):
    out=[]
    for i in range(250, N-1):
        if years and UTC[i].year not in years: continue
        h=UTC[i].hour
        if h<sess[0] or h>=sess[1]: continue
        if ATR[i] is None or EMA20[i] is None or ATR[i]<min_atr: continue
        bias=0
        if bias_mode=="h1_50_100":
            k=h1_at(i)
            if k>=5 and H1E50[k] and H1E100[k] and H1E50[k-4]:
                if H1C[k]>H1E50[k] and H1E50[k]>H1E100[k] and H1E50[k]>H1E50[k-4]: bias=1
                elif H1C[k]<H1E50[k] and H1E50[k]<H1E100[k] and H1E50[k]<H1E50[k-4]: bias=-1
        elif bias_mode=="h1_200":
            k=h1_at(i)
            if k>=1 and H1E100[k]: bias = 1 if H1C[k]>H1E100[k] else -1
        elif bias_mode=="none":
            bias = 1 if EMA20[i]>EMA50[i] else -1
        elif bias_mode=="m15_200":
            bias = 1 if (EMA200[i] and M15[i]["c"]>EMA200[i]) else -1
        if bias==0: continue
        b=M15[i]; p=M15[i-1]; rng=b["h"]-b["l"]
        if rng<=0: continue
        if bias>0:
            ok = p["l"]<=EMA20[i-1] and b["c"]>b["o"] and b["c"]>EMA20[i] and (b["c"]-EMA20[i])<=maxext*ATR[i] and b["c"]>p["h"]
            if body>0: ok = ok and (b["c"]-b["l"])/rng>=body
            if ok: out.append((i,1,min(b["l"],p["l"])-buf*ATR[i],"t"))
        else:
            ok = p["h"]>=EMA20[i-1] and b["c"]<b["o"] and b["c"]<EMA20[i] and (EMA20[i]-b["c"])<=maxext*ATR[i] and b["c"]<p["l"]
            if body>0: ok = ok and (b["h"]-b["c"])/rng>=body
            if ok: out.append((i,-1,max(b["h"],p["h"])+buf*ATR[i],"t"))
    return out

def pct_trail(vals, p):
    return vals[min(len(vals)-1, int(p*len(vals)))]

def simulate_trend(entries, trail_start_R=0.5, trail_atr=2.0, max_bars=96, rr=0.0,
                   weekend_flat=False, time_close_hour=None, use_swap=True, label="",
                   trail_on_close=True, tighten_pts=0.0):
    trades=[]; entries=sorted(entries, key=lambda e:e[0]); last_exit=-1
    for (si,d,sl,tag) in entries:
        ei=si+1
        if ei<=last_exit or ei>=N-1: continue
        b=M15[ei]; sp=b["sp"]*0.01
        entry=b["o"]+(sp if d>0 else 0.0)
        cur_sl=sl; risk=abs(entry-sl)
        if risk<=0 or risk>150: continue
        tp=entry+d*rr*risk if rr>0 else None
        exit_i=None; exit_p=None; reason=""
        for j in range(ei, min(N, ei+max_bars+1)):
            bj=M15[j]
            if j>ei:
                if d>0 and bj["l"]<=cur_sl: exit_i,exit_p,reason=j,cur_sl,"SL"; break
                if d<0 and bj["h"]>=cur_sl: exit_i,exit_p,reason=j,cur_sl,"SL"; break
                if tp is not None:
                    if d>0 and bj["h"]>=tp: exit_i,exit_p,reason=j,tp,"TP"; break
                    if d<0 and bj["l"]<=tp: exit_i,exit_p,reason=j,tp,"TP"; break
                prof=(bj["c"]-entry)*d
                if ATR[j] and prof>=trail_start_R*risk:
                    ns=bj["c"]-d*trail_atr*ATR[j]
                    if d>0 and ns>cur_sl+tighten_pts: cur_sl=ns
                    if d<0 and ns<cur_sl-tighten_pts: cur_sl=ns
            if weekend_flat and UTC[j].weekday()==4 and UTC[j].hour>=20:
                exit_i=min(j+1,N-1); exit_p=M15[exit_i]["o"]; reason="WEEKEND"; break
            if time_close_hour is not None and UTC[j].hour>=time_close_hour:
                exit_i=min(j+1,N-1); exit_p=M15[exit_i]["o"]; reason="TIME"; break
        if exit_i is None:
            exit_i=min(N-1,ei+max_bars); exit_p=M15[exit_i]["c"]; reason="TIMEOUT"
        sp_exit=M15[min(exit_i,N-1)]["sp"]*0.01
        if d<0: exit_p-=sp_exit
        gross=(exit_p-entry)*d
        comm=2*0.6*0.1
        sw=swap_cost(UTC[ei], UTC[min(exit_i,N-1)], d) if use_swap else 0.0
        net=gross*10-comm+sw
        R=net/(risk*10)
        trades.append(dict(dir=d, open_t=UTC[ei], close_t=UTC[min(exit_i,N-1)], R=R, net=net,
                           reason=reason, gross_R=gross*10/(risk*10)))
        last_exit=exit_i
    simulate_trend.last_trades=trades
    return M.summarize(trades, label)

if __name__=="__main__":
    print("== swap + trailing grid (all years incl 2026)")
    e=trend_entries()
    for ts in (0.0, 0.5, 1.0):
        for ta in (2.0, 2.5, 3.0):
            for mb in (96, 192):
                r=simulate_trend(e, trail_start_R=ts, trail_atr=ta, max_bars=mb, label=f"ts{ts} atr{ta} mb{mb}")
                print(M.fmt(r))
    print("== no-swap vs swap ts0.5 atr2.0 mb96")
    print(M.fmt(simulate_trend(e, trail_start_R=0.5, trail_atr=2.0, max_bars=96, use_swap=False, label="noswap")))
    print("== weekend flat")
    print(M.fmt(simulate_trend(e, trail_start_R=0.5, trail_atr=2.0, max_bars=96, weekend_flat=True, label="wkflat")))
    print("== sessions with ts0.5 atr2 mb96")
    for sess in ((0,24),(7,20),(12,20),(12,21),(13,20),(7,12)):
        print(M.fmt(simulate_trend(trend_entries(sess=sess), trail_start_R=0.5, trail_atr=2.0, max_bars=96, label=f"sess{sess}")))
    print("== bias modes")
    for bm in ("h1_50_100","h1_200","none","m15_200"):
        print(M.fmt(simulate_trend(trend_entries(bias_mode=bm), trail_start_R=0.5, trail_atr=2.0, max_bars=96, label=f"bias {bm}")))
