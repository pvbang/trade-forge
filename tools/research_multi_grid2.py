import sys, warnings
warnings.filterwarnings("ignore")
sys.path.insert(0,"tools")
import research_multi as M
N, UTC, M15, ATR, EMA20, EMA50, EMA200, H1, H1C, H1E50, H1E100, h1_at, pd_levels = (
    M.N, M.UTC, M.M15, M.ATR, M.EMA20, M.EMA50, M.EMA200, M.H1, M.H1C, M.H1E50, M.H1E100, M.h1_at, M.pd_levels)

def trend_entries(sess=(12,20), maxext=1.5, buf=0.25, years=None, rr_note=0):
    out=[]
    for i in range(250, N-1):
        h=UTC[i].hour
        if h<sess[0] or h>=sess[1]: continue
        if ATR[i] is None or EMA20[i] is None or ATR[i]<1.0: continue
        k=h1_at(i)
        if not (k>=5 and H1E50[k] and H1E100[k] and H1E50[k-4]): continue
        bias=0
        if H1C[k]>H1E50[k] and H1E50[k]>H1E100[k] and H1E50[k]>H1E50[k-4]: bias=1
        elif H1C[k]<H1E50[k] and H1E50[k]<H1E100[k] and H1E50[k]<H1E50[k-4]: bias=-1
        if bias==0: continue
        b=M15[i]; p=M15[i-1]
        if bias>0:
            if p["l"]<=EMA20[i-1] and b["c"]>b["o"] and b["c"]>EMA20[i] and (b["c"]-EMA20[i])<=maxext*ATR[i] and b["c"]>p["h"]:
                out.append((i,1,min(b["l"],p["l"])-buf*ATR[i],"t"))
        else:
            if p["h"]>=EMA20[i-1] and b["c"]<b["o"] and b["c"]<EMA20[i] and (EMA20[i]-b["c"])<=maxext*ATR[i] and b["c"]<p["l"]:
                out.append((i,-1,max(b["h"],p["h"])+buf*ATR[i],"t"))
    return out

def sim_trail(entries, sl_mode="signal", trail_start_R=1.0, trail_atr=2.5, max_bars=96, time_hour=None, label="", rr=0.0):
    """Custom simulator supporting trail-only exits (no fixed TP when rr==0)."""
    trades=[]; entries=sorted(entries, key=lambda e:e[0]); last_exit=-1
    for (si,d,sl,tag) in entries:
        ei=si+1
        if ei<=last_exit or ei>=N-1: continue
        b=M15[ei]; sp=b["sp"]*0.01
        entry=b["o"]+(sp if d>0 else 0.0)
        if sl_mode=="atr": risk=2.0*ATR[si]; cur_sl=entry-d*risk
        else: cur_sl=sl; risk=abs(entry-sl)
        if risk<=0 or risk>120: continue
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
                    if d>0 and ns>cur_sl: cur_sl=ns
                    if d<0 and ns<cur_sl: cur_sl=ns
            if time_hour is not None and UTC[j].hour>=time_hour:
                exit_i=min(j+1,N-1); exit_p=M15[exit_i]["o"]; reason="TIME"; break
        if exit_i is None:
            exit_i=min(N-1,ei+max_bars); exit_p=M15[exit_i]["c"]; reason="TIMEOUT"
        sp_exit=M15[min(exit_i,N-1)]["sp"]*0.01
        if d<0: exit_p-=sp_exit
        net=(exit_p-entry)*d*0.1*100-2*0.6*0.1
        R=net/(risk*0.1*100)
        trades.append(dict(dir=d, open_t=UTC[ei], close_t=UTC[min(exit_i,N-1)], R=R, reason=reason, net=net))
        last_exit=exit_i
    res=M.summarize(trades, label)
    return res

def donchian_entries(Nbars=48, buf=0.0, sess=(0,24), allow_short=True, use_ema_filter=False):
    out=[]
    for i in range(Nbars+250, N-1):
        h=UTC[i].hour
        if h<sess[0] or h>=sess[1]: continue
        if ATR[i] is None or ATR[i]<0.8: continue
        hi=max(M15[j]["h"] for j in range(i-Nbars, i))
        lo=min(M15[j]["l"] for j in range(i-Nbars, i))
        b=M15[i]
        if b["c"]>hi+buf and b["c"]>b["o"]:
            if use_ema_filter and not (EMA50[i] and b["c"]>EMA50[i]): continue
            out.append((i,1,0.0,"dc"))
        elif allow_short and b["c"]<lo-buf and b["c"]<b["o"]:
            if use_ema_filter and not (EMA50[i] and b["c"]<EMA50[i]): continue
            out.append((i,-1,0.0,"dc"))
    return out

def ema_cross_entries(fast=20, slow=50, sess=(0,24)):
    out=[]
    for i in range(250, N-1):
        if EMA20[i] is None or EMA50[i] is None or ATR[i] is None: continue
        h=UTC[i].hour
        if h<sess[0] or h>=sess[1]: continue
        if EMA20[i]>EMA50[i] and EMA20[i-1]<=EMA50[i-1]: out.append((i,1,0.0,"x"))
        elif EMA20[i]<EMA50[i] and EMA20[i-1]>=EMA50[i-1]: out.append((i,-1,0.0,"x"))
    return out

if __name__=="__main__":
    print("== trend pullback with ATR trail (no fixed TP)")
    e=trend_entries(sess=(12,20))
    for ts in (0.5, 1.0, 1.5):
        for ta in (2.0, 3.0):
            r=sim_trail(e, trail_start_R=ts, trail_atr=ta, max_bars=96, label=f"trail ts{ts} atr{ta}")
            print(M.fmt(r))
    print("== trend pullback rr2.5 be1 trail after 1R 2.5atr")
    print(M.fmt(sim_trail(e, trail_start_R=1.0, trail_atr=2.5, max_bars=96, rr=2.5, label="rr2.5+trail")))
    print("== donchian breakout + ATR trail")
    for nb in (24, 48, 96):
        for ta in (2.0, 3.0):
            e2=donchian_entries(nb, sess=(0,24))
            r=sim_trail(e2, sl_mode="atr", trail_start_R=0.0, trail_atr=ta, max_bars=192, label=f"donch{nb} trail{ta}")
            print(M.fmt(r))
    print("== donchian long-only w/ EMA filter")
    for nb in (48,):
        e2=donchian_entries(nb, allow_short=False, use_ema_filter=True)
        print(M.fmt(sim_trail(e2, sl_mode="atr", trail_start_R=0.0, trail_atr=2.5, max_bars=192, label=f"donch{nb} long ema")))
    print("== EMA cross + ATR trail")
    e3=ema_cross_entries()
    for ta in (2.5, 3.5):
        print(M.fmt(sim_trail(e3, sl_mode="atr", trail_start_R=0.0, trail_atr=ta, max_bars=192, label=f"emacross trail{ta}")))
