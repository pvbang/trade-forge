import sys, os, time, itertools
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from scanlib import Bars
import hypotheses as H
from events import tick_eval
import valid

END_IS = "2024-07-31"

def evaluate(b, d, lo="2021-01-01", hi=END_IS, split_years=True):
    d = H.slice_between(b, d, lo, hi)
    tr, m = tick_eval(b, d)
    out = {"all": m, "trades": tr}
    if split_years:
        yrs = {}
        for y in range(2021, 2027):
            sub = [t for t in tr if __import__('datetime').datetime.fromtimestamp(t['entry_ts']/1000, __import__('datetime').timezone.utc).year == y]
            yrs[y] = valid.metrics(sub) if False else None
        from simlib import metrics
        out["yr"] = {y: metrics([t for t in tr if __import__('datetime').datetime.fromtimestamp(t['entry_ts']/1000, __import__('datetime').timezone.utc).year == y]) for y in range(2021, 2027)}
    return out

def line(name, out):
    m = out["all"]
    if m.get("n", 0) == 0: return f"{name}: n=0"
    yr = " ".join(f"{y}:{out['yr'][y]['net_r']:+.0f}R/{100*out['yr'][y]['wr']:.0f}%" for y in range(2021, 2027) if out["yr"][y].get("n",0)>0)
    return (f"{name:50s} n={m['n']:4d} WR={100*m['wr']:5.1f}% PF={m['pf']:4.2f} expR={m['exp_r']:+.3f} "
            f"avgW={m['avg_win_r']:.2f} avgL={m['avg_loss_r']:.2f} CL={m['max_cl']} tpd={m['n']/1308:.2f} | {yr}")
