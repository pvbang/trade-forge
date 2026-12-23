import sys, warnings; warnings.filterwarnings("ignore")
sys.path.insert(0,"tools")
import research_multi as M, research_trend as T
N, UTC, M15, ATR, EMA20, EMA50, H1, H1C, H1E50, H1E100, h1_at = (
    M.N, M.UTC, M.M15, M.ATR, M.EMA20, M.EMA50, M.H1, M.H1C, M.H1E50, M.H1E100, M.h1_at)

def trend_entries(sess=(12,20), maxext=1.5, buf=0.25, min_atr=1.0, atr_ratio_min=0.0, atr_ratio_max=99.0,
                  skip_hours=(), strength_min=0.0, ema20_slope_min=0.0, extra_sl_atr=0.0, years=None):
    out=[]
    for i in range(250, N-1):
        h=UTC[i].hour
        if h<sess[0] or h>=sess[1] or h in skip_hours: continue
        if ATR[i] is None or EMA20[i] is None or ATR[i]<min_atr: continue
        ratio = ATR[i]/M.ATR50[i] if M.ATR50[i] else 1.0
        if ratio<atr_ratio_min or ratio>atr_ratio_max: continue
        k=h1_at(i)
        if not (k>=5 and H1E50[k] and H1E100[k] and H1E50[k-4]): continue
        bias=0
        if H1C[k]>H1E50[k] and H1E50[k]>H1E100[k] and H1E50[k]>H1E50[k-4]: bias=1
        elif H1C[k]<H1E50[k] and H1E50[k]<H1E100[k] and H1E50[k]<H1E50[k-4]: bias=-1
        if bias==0: continue
        if strength_min>0:
            # distance of H1 close from EMA50 relative to H1 ATR(14)
            ha=H1[k]["h"]-H1[k]["l"]  # approx
            if abs(H1C[k]-H1E50[k]) < strength_min*(M.H1ATR[k] or ha): continue
        if ema20_slope_min>0:
            if EMA20[i-1] is None or EMA20[i-3] is None: continue
            if bias>0 and EMA20[i-1]-EMA20[i-3] < ema20_slope_min*ATR[i]: continue
            if bias<0 and EMA20[i-3]-EMA20[i-1] < ema20_slope_min*ATR[i]: continue
        b=M15[i]; p=M15[i-1]
        if bias>0:
            if p["l"]<=EMA20[i-1] and b["c"]>b["o"] and b["c"]>EMA20[i] and (b["c"]-EMA20[i])<=maxext*ATR[i] and b["c"]>p["h"]:
                sl=min(b["l"],p["l"])-buf*ATR[i]
                out.append((i,1,min(sl, b["c"]-extra_sl_atr*ATR[i]) if extra_sl_atr>0 else sl,"t"))
        else:
            if p["h"]>=EMA20[i-1] and b["c"]<b["o"] and b["c"]<EMA20[i] and (EMA20[i]-b["c"])<=maxext*ATR[i] and b["c"]<p["l"]:
                sl=max(b["h"],p["h"])+buf*ATR[i]
                out.append((i,-1,max(sl, b["c"]+extra_sl_atr*ATR[i]) if extra_sl_atr>0 else sl,"t"))
    return out

def show(tag, e, **kw):
    r=T.simulate_trend(e, trail_start_R=0.5, trail_atr=2.0, max_bars=96, **kw)
    print(f"{tag:32s}", M.fmt(dict(r, label="")))

if __name__=="__main__":
    base=trend_entries()
    show("base", base)
    print("--- atr ratio filters")
    for lo,hi in ((0.0,99),(0.6,99),(0.8,99),(0.0,2.0),(0.0,1.6),(0.7,2.2),(1.0,99)):
        show(f"atrratio {lo}-{hi}", trend_entries(atr_ratio_min=lo, atr_ratio_max=hi))
    print("--- skip hours")
    for sk in ((),(16,),(20,),(16,20),(14,15,16),(16,17,18)):
        show(f"skip {sk}", trend_entries(skip_hours=sk))
    print("--- strength/slope")
    for s in (0.0,0.25,0.5,0.8):
        show(f"strength>={s}", trend_entries(strength_min=s))
    for s in (0.0,0.02,0.05,0.1):
        show(f"ema20slope>={s}", trend_entries(ema20_slope_min=s))
    print("--- extra sl atr (wider min stop)")
    for x in (0.0,1.0,1.5,2.0):
        show(f"extra_sl_atr {x}", trend_entries(extra_sl_atr=x))
    print("--- corners combos")
    for e_tag, e in (
        ("ratio .7-2.2 slope.02", trend_entries(atr_ratio_min=0.7, atr_ratio_max=2.2, ema20_slope_min=0.02)),
        ("ratio .8-99 skip16", trend_entries(atr_ratio_min=0.8, skip_hours=(16,))),
        ("skip16 str.25", trend_entries(skip_hours=(16,), strength_min=0.25)),
    ):
        show(e_tag, e)
