import sys, warnings
warnings.filterwarnings("ignore")
sys.path.insert(0, "tools")
import research_sim as R
from datetime import datetime, timedelta
M15, UTC, N, ATR, EMA20, EMA50 = R.M15, R.UTC, R.N, R.ATR, R.EMA20, R.EMA50
H1, H1C, H1E50, H1E100, h1_last_closed, is_dev = R.H1, R.H1C, R.H1E50, R.H1E100, R.h1_last_closed, R.is_dev

def trend_entries(rr=2.5, buf=0.25, maxext=1.5, sess=(7,20), min_atr=1.0, require_prev_break=True,
                  bias_mode="h1_50_100", body_frac=0.0, touch_mode="prev_or_cur"):
    out = []
    for i in range(60, N-1):
        if not is_dev(i): continue
        t = UTC[i]; h = t.hour
        if h < sess[0] or h >= sess[1]: continue
        if ATR[i] is None or EMA20[i] is None or ATR[i] < min_atr: continue
        k = h1_last_closed[i]
        bias = 0
        if bias_mode == "h1_50_100":
            if k >= 4 and H1E50[k] and H1E100[k] and H1E50[k-4]:
                if H1C[k] > H1E50[k] and H1E50[k] > H1E100[k] and H1E50[k] > H1E50[k-4]: bias = 1
                elif H1C[k] < H1E50[k] and H1E50[k] < H1E100[k] and H1E50[k] < H1E50[k-4]: bias = -1
        elif bias_mode == "h1_100":
            if k >= 1 and H1E100[k]:
                bias = 1 if H1C[k] > H1E100[k] else -1
        elif bias_mode == "h1_20_50":
            H1E20 = EMA20  # placeholder not used
        elif bias_mode == "none":
            bias = 1 if EMA20[i] > EMA50[i] else -1
        if bias == 0: continue
        b = M15[i]; p = M15[i-1]
        rng = b["h"]-b["l"]
        if rng <= 0: continue
        if bias > 0:
            touch = (p["l"] <= EMA20[i-1]) or (b["l"] <= EMA20[i]) if touch_mode=="prev_or_cur" else (p["l"] <= EMA20[i-1])
            ok = touch and b["c"] > b["o"] and b["c"] > EMA20[i] and (b["c"]-EMA20[i]) <= maxext*ATR[i]
            if require_prev_break: ok = ok and b["c"] > p["h"]
            if body_frac > 0: ok = ok and (b["c"]-b["l"])/rng >= body_frac
            if ok: out.append((i, 1, min(b["l"], p["l"]) - buf*ATR[i], "t"))
        else:
            touch = (p["h"] >= EMA20[i-1]) or (b["h"] >= EMA20[i]) if touch_mode=="prev_or_cur" else (p["h"] >= EMA20[i-1])
            ok = touch and b["c"] < b["o"] and b["c"] < EMA20[i] and (EMA20[i]-b["c"]) <= maxext*ATR[i]
            if require_prev_break: ok = ok and b["c"] < p["l"]
            if body_frac > 0: ok = ok and (b["h"]-b["c"])/rng >= body_frac
            if ok: out.append((i, -1, max(b["h"], p["h"]) + buf*ATR[i], "t"))
    return out

def show(tag, entries, **kw):
    r = R.simulate(entries, label=tag, **kw)
    print(f"{tag:55s} n={r['n']:4d} wr={r['wr']:5.1f} avgR={r['avgR']:+.3f} pf={r['pf']:5.2f} sumR={r['sumR']:6.1f} mdd={r['mdd_pct']:4.1f}%")

if __name__ == "__main__":
    base = trend_entries()
    show("base rr2.5 maxbars48 be1", base, rr=2.5, max_bars=48, be_r=1.0)
    for rr in (2.0, 2.5, 3.0, 4.0):
        for be in (None, 1.0, 1.5):
            e = trend_entries(rr=rr)
            show(f"rr{rr} be{be} mb48", e, rr=rr, max_bars=48, be_r=be)
    print("--- time stop")
    for mb in (16, 24, 32, 48, 96):
        e = trend_entries(rr=2.5)
        show(f"rr2.5 mb{mb} be1", e, rr=2.5, max_bars=mb, be_r=1.0)
    print("--- sessions")
    for sess in ((0,24),(7,12),(7,16),(12,20),(12,21),(7,21)):
        e = trend_entries(rr=2.5, sess=sess)
        show(f"sess{sess}", e, rr=2.5, max_bars=48, be_r=1.0)
    print("--- maxext")
    for me in (0.5, 1.0, 1.5, 2.5, 4.0):
        e = trend_entries(rr=2.5, maxext=me)
        show(f"maxext{me}", e, rr=2.5, max_bars=48, be_r=1.0)
    print("--- buf")
    for bf in (0.1, 0.25, 0.5, 0.75):
        e = trend_entries(rr=2.5, buf=bf)
        show(f"buf{bf}", e, rr=2.5, max_bars=48, be_r=1.0)
    print("--- bias modes")
    for bm in ("h1_50_100", "h1_100", "none"):
        e = trend_entries(rr=2.5, bias_mode=bm)
        show(f"bias_{bm}", e, rr=2.5, max_bars=48, be_r=1.0)
    print("--- confirmations")
    for rpb in (True, False):
        for bf in (0.0, 0.5, 0.65):
            e = trend_entries(rr=2.5, require_prev_break=rpb, body_frac=bf)
            show(f"prevbrk{rpb} body{bf}", e, rr=2.5, max_bars=48, be_r=1.0)
    print("--- trail")
    for tr in (None, (1.5, 2.0), (2.0, 2.5), (1.0, 3.0)):
        e = trend_entries(rr=2.5)
        show(f"trail{tr}", e, rr=2.5, max_bars=48, be_r=1.0, trail=tr)
    print("--- rr with no BE")
    for rr in (2.0, 2.5, 3.0):
        e = trend_entries(rr=rr)
        show(f"rr{rr} noBE mb48", e, rr=rr, max_bars=48)
