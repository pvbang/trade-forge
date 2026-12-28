import os, sys, time
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "phase4", "scripts"))
from p4lib import metrics_p4
import p5_ubs_atr as A
import p4_validate as V
import p5lib as P
CFGS=[(0.25,0.20,0.06,0.06,0.30),(0.12,0.20,0.06,0.06,0.50),(0.12,0.35,0.06,0.06,0.50),(0.25,0.20,0.06,0.06,0.50),(0.18,0.20,0.04,0.04,0.50),(0.18,0.35,0.04,0.04,0.30)]
out=[]
for cfg in CFGS:
    base=A.run_configs('XAUUSD',[cfg],min_ratio=1.0,verbose=False)[0]
    rs=P.robust_stats(base,capped=False)
    line=(f"CFG {cfg} BASE n={len(base)} net={rs['net']:+.1f} DD={rs['fm']['dd']:.1f} Cal={rs['fm']['cal']:.2f} "
          f"drop5%={rs['drop_top5pct_net']:+.0f}/{rs['drop_top5pct_pf']:.2f} drop1%={rs['drop_top1pct_net']:+.0f} "
          f"PosY={rs['pos_years']}/{rs['n_years']} CI[{rs['ci_lo']:+.3f},{rs['ci_hi']:+.3f}]")
    out.append(line); print(line,flush=True)
    for m in (1.5,2.0):
        tk=A.run_configs('XAUUSD',[cfg],cost=V.stress_c('XAUUSD',m),min_ratio=1.0,verbose=False)[0]
        r2=P.robust_stats(tk,capped=False)
        yrs=' '.join(f"{y}:{r2['fm']['years'].get(y,{}).get('net',0):+.0f}" for y in range(2021,2027))
        l2=(f"  STRESS {m}x net={r2['net']:+.1f} PF={r2['pf']:.2f} DD={r2['fm']['dd']:.1f} drop5%={r2['drop_top5pct_net']:+.0f}/{r2['drop_top5pct_pf']:.2f} | {yrs}")
        out.append(l2); print(l2,flush=True)
open(os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),'results','ubs_atr_stress_more.txt'),'w').write('\n'.join(out)+'\n')
