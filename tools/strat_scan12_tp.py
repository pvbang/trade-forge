import sys, warnings; warnings.filterwarnings("ignore"); sys.path.insert(0,"tools")
import strat_scan10_f1filters as B
L=B.L; S=B.S
BASE=dict(B.BASE)
e0=B.f1_entries()
def run(tag,cfg=None,tp=None,e=None,base=None):
    c=dict(base or BASE)
    if cfg: c.update(cfg)
    r=L.simulate(S,e or e0,c,label=tag,fixed_spread=0.12,default_tp_r=tp)
    print(L.fmt(r), flush=True)
run("BASE trail 2.5 from 0.5")
print("--- fixed TP, no trail (time 96)")
for tp in (1.0,1.5,2.0,2.5,3.0,4.0,5.0,6.0):
    run(f"TP {tp}R notrail", dict(trail_start_R=None, trail_atr=None), tp)
print("--- fixed TP + trail 2.5 from 0.5")
for tp in (1.5,2.0,2.5,3.0,4.0):
    run(f"TP {tp}R + trail2.5@0.5", None, tp)
print("--- fixed TP + trail 3.0 from 0.75 (time 96)")
for tp in (2.0,3.0,4.0):
    run(f"TP {tp}R + trail3.0@0.75", dict(trail_start_R=0.75, trail_atr=3.0), tp)
print("--- fixed TP + trail 2.5 from 0.75 + strong trend (be 1.0)")
for tp in (2.0,3.0,4.0):
    run(f"TP {tp}R + trail2.5@0.75 be1", dict(trail_start_R=0.75, trail_atr=2.5, be_R=1.0), tp)
print("--- TP 1.5R + wide trail 3.5 from 0.25 (let it run)")
for tp in (1.5,2.5):
    run(f"TP {tp}R + trail3.5@0.25", dict(trail_start_R=0.25, trail_atr=3.5), tp)
