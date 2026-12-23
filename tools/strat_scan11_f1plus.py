import sys, warnings; warnings.filterwarnings("ignore"); sys.path.insert(0,"tools")
import strat_scan10_f1filters as B
L=B.L; S=B.S
BASE=dict(B.BASE)
def run(tag,e,cfg=None,quiet=False):
    c=dict(BASE)
    if cfg: c.update(cfg)
    r=L.simulate(S,e,c,label=tag,fixed_spread=0.12)
    if not quiet: print(L.fmt(r), flush=True)
    return r
if __name__=="__main__":
    e0=B.f1_entries()
    print("entries:", len(e0))
    run("BASE", e0)
    print("--- exit variants")
    for ta in (1.5,2.0,2.5,3.0,3.5):
        run(f"trail_atr {ta}", e0, dict(trail_atr=ta))
    for ts in (0.25,0.4,0.5,0.75,1.0,1.5):
        run(f"trail_start {ts}", e0, dict(trail_start_R=ts))
    for mode in ("close","extreme"):
        run(f"trail_mode {mode}", e0, dict(trail_mode=mode))
    for tb in (48,64,96,128,160):
        run(f"time_bars {tb}", e0, dict(time_bars=tb))
    for be in (0.5,1.0,1.5):
        run(f"be_R {be}", e0, dict(be_R=be))
    for part in ([(1.0,0.3)],[(1.5,0.5)],[(2.0,0.5)],[(1.5,0.5),(3.0,0.25)],[(1.0,0.5)]):
        run(f"partial {part}", e0, dict(partial=part))
    print("--- fixed TP without trail")
    for tp in (1.5,2.0,3.0,4.0,5.0):
        run(f"TP {tp}R no-trail", e0, dict(tp_r=tp, trail_start_R=None, trail_atr=None))
    for tp in (2.0,3.0,4.0):
        run(f"TP {tp}R + trail 2.5 from 0.5", e0, dict(tp_r=tp))
    for tp in (2.0,3.0,4.0):
        run(f"TP {tp}R + trail 2.5 from 1.0", e0, dict(tp_r=tp, trail_start_R=1.0))
    print("--- entry variants")
    for ms in (0.6,0.7,0.8,0.9,1.0,1.1):
        run(f"strength {ms}", B.f1_entries(min_strength=ms))
    for ar in (0.8,0.9,1.0,1.1,1.2,1.3):
        run(f"ar {ar}", B.f1_entries(ar=ar))
    for d1 in ("ema50","stack"):
        run(f"D1 {d1}", B.f1_entries(d1f=d1))
