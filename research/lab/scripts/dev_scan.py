import os, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__))))
from scanlib import Bars, stats, fmt
import hypotheses as H
t0=time.time()
b = Bars("XAUUSD")
print("bars", b.n, "days", b.ndays, f"load {time.time()-t0:.1f}s")
tests = [
 ("C1 vwap fade z2.0 sl1.6 tp0.8", H.c1_vwap_fade(b)),
 ("C1 z1.5 sl1.8 tp0.6", H.c1_vwap_fade(b, zth=1.5, sl_mult=1.8, tp_mult=0.6)),
 ("C2 asia sweep london fade", H.c2_asia_sweep_fade(b)),
 ("C3 pdh/pdl sweep fade", H.c3_pdh_pdl_sweep_fade(b)),
 ("C4 wick fade", H.c4_wick_fade(b)),
 ("C5 OR failure london", H.c5_or_failure(b)),
 ("C6 trend pullback", H.c6_trend_pullback(b)),
 ("C8 round fade", H.c8_round_fade(b)),
]
for name, d in tests:
    t=time.time()
    R, rsn = H.scan_eval(b, d)
    s = stats(R)
    print(fmt(name, s, f"[{time.time()-t:.1f}s] tp={int((rsn==1).sum())} sl={int((rsn==2).sum())} time={int((rsn==3).sum())}"))
