"""Fast M5-path grid runner (IS only) used to rank candidate configs before tick verification."""
import sys, os, itertools, json, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from scanlib import Bars, stats
import hypotheses as H

DAY = 86400000
def ms(s):
    import datetime as dt
    return int(dt.datetime.fromisoformat(s).replace(tzinfo=dt.timezone.utc).timestamp() * 1000)
IS_LO = ms("2021-01-01"); IS_HI = ms("2024-07-31") + DAY - 1

def eval_is(b, d, lo=IS_LO, hi=IS_HI):
    d = {k: v for k, v in H.slice_between(b, d, "2021-01-01", "2024-07-31").items()}
    xi = H.exit_idx_of(b, d)
    R, rsn = H.eval_m5(b, d["sig"], d["side"], d["sl"], d["tp"], xi, None)
    s = stats(R)
    ok = (d["sig"] + 1 < b.n) & (xi > d["sig"] + 1)
    sig_ok = d["sig"][ok]
    # yearly breakdown by signal time
    import datetime as dt
    yrs = {}
    for y in (2021, 2022, 2023, 2024):
        msk = (b.ts[sig_ok] >= ms(f"{y}-01-01")) & (b.ts[sig_ok] <= ms(f"{y}-12-31"))
        yy = stats(R[msk])
        yrs[y] = yy
    s["yrs"] = yrs
    return s

def fmt(name, s):
    if s.get("n", 0) == 0: return f"{name}: n=0"
    yr = " ".join(f"{y}:{s['yrs'][y].get('net',0):+.0f}R/{100*s['yrs'][y].get('wr',0):.0f}%" for y in s["yrs"] if s['yrs'][y].get('n',0)>5)
    return f"{name:64s} n={s['n']:4d} WR={100*s['wr']:5.1f}% PF={s['pf']:4.2f} expR={s['exp']:+.3f} | {yr}"
