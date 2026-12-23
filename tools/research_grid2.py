import sys, warnings
warnings.filterwarnings("ignore")
sys.path.insert(0, "tools")
import research_sim as R
from datetime import datetime, timedelta
M15, UTC, N, ATR, EMA20, EMA50 = R.M15, R.UTC, R.N, R.ATR, R.EMA20, R.EMA50
is_dev = R.is_dev

def orb_entries(rr=2.0, mins=30, start=7, endh=12, buf=0.1, slbuf=0.2, minr=0.3, maxr=3.0, slmode="or", dir_mode="both", require_atr=1.0):
    out = []; orh = {}; orl = {}; done = {}
    for i in range(60, N-1):
        if not is_dev(i): continue
        t = UTC[i]
        if t.hour < start or t.hour >= endh: continue
        if ATR[i] is None or ATR[i] < require_atr: continue
        key = t.date(); mod = t.hour*60 + t.minute
        if start*60 < mod <= start*60+mins:
            orh[key] = max(orh.get(key, -1e9), M15[i]["h"]); orl[key] = min(orl.get(key, 1e9), M15[i]["l"])
            continue
        if mod <= start*60+mins or key not in orh: continue
        rng = orh[key]-orl[key]
        if rng < minr*ATR[i] or rng > maxr*ATR[i]: continue
        ds = done.setdefault(key, set()); b = M15[i]
        if dir_mode in ("both","long") and "L" not in ds and b["c"] > orh[key] + buf*ATR[i] and b["c"] > b["o"]:
            ds.add("L")
            sl = orl[key]-slbuf*ATR[i] if slmode=="or" else b["c"] - max(slbuf, 1.0)*ATR[i]
            out.append((i, 1, sl, "orb"))
        if dir_mode in ("both","short") and "S" not in ds and b["c"] < orl[key] - buf*ATR[i] and b["c"] < b["o"]:
            ds.add("S")
            sl = orh[key]+slbuf*ATR[i] if slmode=="or" else b["c"] + max(slbuf, 1.0)*ATR[i]
            out.append((i, -1, sl, "orb"))
    return out

def show(tag, entries, **kw):
    r = R.simulate(entries, label=tag, **kw)
    print(f"{tag:52s} n={r.get('n',0):4d} wr={r.get('wr',0):5.1f} avgR={r.get('avgR',0):+.3f} pf={r.get('pf',0):5.2f} sumR={r.get('sumR',0):6.1f} mdd={r.get('mdd_pct',0):4.1f}%")

if __name__ == "__main__":
    print("=== ORB rr")
    for rr in (1.5, 2.0, 2.5, 3.0):
        for be in (None, 1.0):
            show(f"orb rr{rr} be{be} 30m", orb_entries(rr=rr), rr=rr, max_bars=32, be_r=be)
    print("=== ORB mins")
    for mins in (15, 30, 45, 60):
        show(f"orb rr2.5 mins{mins}", orb_entries(rr=2.5, mins=mins), rr=2.5, max_bars=32)
    print("=== ORB end hour")
    for eh in (10, 12, 14, 16, 20):
        show(f"orb rr2.5 end{eh}", orb_entries(rr=2.5, endh=eh), rr=2.5, max_bars=32)
    print("=== ORB buffer/minr/maxr")
    for buf in (0.0, 0.05, 0.1, 0.25):
        show(f"orb rr2.5 buf{buf}", orb_entries(rr=2.5, buf=buf), rr=2.5, max_bars=32)
    for minr, maxr in ((0.0, 99), (0.3, 3.0), (0.5, 2.5), (1.0, 4.0)):
        show(f"orb rr2.5 range{minr}-{maxr}", orb_entries(rr=2.5, minr=minr, maxr=maxr), rr=2.5, max_bars=32)
    print("=== ORB slmode atr / start hour")
    for sm in ("or", "atr"):
        for rr in (2.0, 2.5):
            show(f"orb rr{rr} sl{sm}", orb_entries(rr=rr, slmode=sm, slbuf=1.0), rr=rr, max_bars=32)
    for st in (6, 7, 8, 12):
        show(f"orb rr2.5 start{st}", orb_entries(rr=2.5, start=st, endh=st+5), rr=2.5, max_bars=32)
    print("=== ORB maxbars")
    for mb in (16, 24, 32, 48, 96):
        show(f"orb rr2.5 mb{mb}", orb_entries(rr=2.5), rr=2.5, max_bars=mb)
