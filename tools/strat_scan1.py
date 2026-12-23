#!/usr/bin/env python3
"""Strategy scan 1: engulfing, pinbar, FVG, BOS/OB retest, NY open, Mientrung, momentum breakout (M15 2022-2026)."""
import sys, warnings
warnings.filterwarnings("ignore")
sys.path.insert(0, "tools")
import research_lab as L
from datetime import timedelta

S = L.Series(["research/data/xau_M15_2019_2021.csv", "research/data/xau_M15_2022_2025.csv", "research/data/xau_M15.csv"])
FIX_SPREAD = 0.12  # fixed 12-point spread across years for fair cross-regime comparison
N = S.n
ATR = S.atr(14); ATR50 = S.atr(50)
EMA20 = S.ema(20); EMA50 = S.ema(50); EMA200 = S.ema(200)
RSI = S.rsi(14)
BBM, BBU, BBL = S.bb(20, 2.0)
pivH, pivL = S.pivots(3, 3)

def second_sunday(y, m):
    d = L.datetime(y, m, 1)
    while d.weekday() != 6: d += timedelta(days=1)
    return d + timedelta(days=7)
def first_sunday(y, m):
    d = L.datetime(y, m, 1)
    while d.weekday() != 6: d += timedelta(days=1)
    return d
def et_of(utc):
    y = utc.year
    dst = second_sunday(y, 3) + timedelta(hours=7) <= utc < first_sunday(y, 11) + timedelta(hours=6)
    return utc - timedelta(hours=4 if dst else 5)

def htf_bias_h1(i):
    """H1 bias using last closed H1 made of M15 bars: approximate with M15 EMA200 + EMA50 stack."""
    if EMA50[i] is None or EMA200[i] is None: return 0
    if S.c[i] > EMA50[i] and EMA50[i] > EMA200[i]: return 1
    if S.c[i] < EMA50[i] and EMA50[i] < EMA200[i]: return -1
    return 0

def hour_utc(i): return S.utc[i].hour
def sess(i, a, b): return a <= hour_utc(i) < b

results = []
def run(name, entries, cfg, tp_r=None, **kw):
    cfg = dict(cfg); cfg.setdefault("conservative_fill", True)
    r = L.simulate(S, entries, cfg, label=name, default_tp_r=tp_r, fixed_spread=FIX_SPREAD, **kw)
    results.append(r)
    print(L.fmt(r))
    return r

def entry(i, d, sl, tag, entry_mode="market", valid=4, tp=None, tp_r=None, cfg=None):
    e = dict(i=i, dir=d, entry=entry_mode, valid=valid, sl=sl, tp=tp, tp_r=tp_r, tag=tag)
    if cfg: e["cfg"] = cfg
    return e

# ---------------- 1. Engulfing ----------------
def engulf_entries(bias_filter=0, min_body_atr=0.0, sess_win=None, wick_ratio=None):
    out = []
    for i in range(210, N-1):
        if ATR[i] is None or ATR[i] < 1.0: continue
        if sess_win and not sess(i, *sess_win): continue
        o1, c1, h1, l1 = S.o[i], S.c[i], S.h[i], S.l[i]
        o2, c2, h2, l2 = S.o[i-1], S.c[i-1], S.h[i-1], S.l[i-1]
        b1 = abs(c1-o1); b2 = abs(c2-o2)
        if b2 <= 0 or b1 < 1.5*b2: continue
        if b1 < min_body_atr*ATR[i]: continue
        rng = h1-l1
        if rng <= 0: continue
        bias = htf_bias_h1(i) if bias_filter else 0
        if c1 > o1 and c2 < o2 and c1 >= max(o2, c2) and l1 <= l2 + 0.3*ATR[i]:
            if bias_filter and bias < 0: continue
            if wick_ratio is not None and (c1-l1)/rng < wick_ratio: continue
            out.append(entry(i, 1, min(l1, l2) - 0.15*ATR[i], "engL"))
        elif c1 < o1 and c2 > o2 and c1 <= min(o2, c2) and h1 >= h2 - 0.3*ATR[i]:
            if bias_filter and bias > 0: continue
            if wick_ratio is not None and (h1-c1)/rng < wick_ratio: continue
            out.append(entry(i, -1, max(h1, h2) + 0.15*ATR[i], "engS"))
    return out

# ---------------- 2. Pin bar / rejection candle ----------------
def pin_entries(at_level=True, level_atr=0.5, wick_min=0.55, body_max=0.35, sess_win=None, direction_mode="both"):
    out = []
    for i in range(210, N-1):
        if ATR[i] is None or ATR[i] < 1.0: continue
        if sess_win and not sess(i, *sess_win): continue
        o, c, h, l = S.o[i], S.c[i], S.h[i], S.l[i]
        rng = h-l
        if rng <= 0: continue
        body = abs(c-o)
        uw = h - max(o, c); lw = min(o, c) - l
        lh = pivL[i]; ph = pivH[i]
        if lw/rng >= wick_min and body/rng <= body_max and (c-l)/rng >= 0.6:
            ok = True
            if at_level:
                ok = lh is not None and (l <= lh[1] + level_atr*ATR[i]) and (l >= lh[1] - 1.5*ATR[i] or True)
                # require proximity to last swing low (support)
            if ok and direction_mode in ("both", "long"):
                out.append(entry(i, 1, l - 0.1*ATR[i], "pinL"))
        if uw/rng >= wick_min and body/rng <= body_max and (h-c)/rng >= 0.6:
            ok = True
            if at_level:
                ok = ph is not None and (h >= ph[1] - level_atr*ATR[i])
            if ok and direction_mode in ("both", "short"):
                out.append(entry(i, -1, h + 0.1*ATR[i], "pinS"))
    return out

# ---------------- 3. FVG retest ----------------
def fvg_entries(min_gap_atr=0.15, bias_filter=0, valid=12, entry_frac=0.5, need_impulse=1.0):
    out = []
    for i in range(210, N-1):
        if ATR[i] is None or ATR[i] < 1.0: continue
        bias = htf_bias_h1(i) if bias_filter else 0
        # bullish FVG: low[i] > high[i-2]
        if S.l[i] > S.h[i-2]:
            gap = S.l[i] - S.h[i-2]
            impulse = abs(S.c[i]-S.o[i]) + abs(S.c[i-1]-S.o[i-1])
            if gap >= min_gap_atr*ATR[i] and impulse >= need_impulse*ATR[i]:
                if bias_filter and bias < 0: continue
                top = S.l[i]; bot = S.h[i-2]
                lim = top - entry_frac*(top-bot)
                sl = bot - 0.15*ATR[i]
                out.append(entry(i, 1, sl, "fvgL", entry_mode=lim, valid=valid))
        if S.h[i] < S.l[i-2]:
            gap = S.l[i-2] - S.h[i]
            impulse = abs(S.c[i]-S.o[i]) + abs(S.c[i-1]-S.o[i-1])
            if gap >= min_gap_atr*ATR[i] and impulse >= need_impulse*ATR[i]:
                if bias_filter and bias > 0: continue
                bot = S.h[i]; top = S.l[i-2]
                lim = bot + entry_frac*(top-bot)
                sl = top + 0.15*ATR[i]
                out.append(entry(i, -1, sl, "fvgS", entry_mode=lim, valid=valid))
    return out

# ---------------- 4. BOS / retest  ----------------
def bos_entries(lookback_piv=3, retest_valid=8, use_market=False, body_min_atr=0.2):
    """When close breaks last confirmed swing high/low, enter on retest (limit) or market."""
    out = []
    last_bos_i = -100
    for i in range(210, N-1):
        if ATR[i] is None or ATR[i] < 1.0: continue
        lh = pivH[i]; ll = pivL[i]
        if lh is None or ll is None: continue
        body = abs(S.c[i]-S.o[i])
        if S.c[i] > lh[1] and S.c[i-1] <= lh[1] and body >= body_min_atr*ATR[i]:
            sl = ll[1] - 0.15*ATR[i] if ll[1] < lh[1] else S.l[i] - ATR[i]
            if use_market: out.append(entry(i, 1, S.l[i] - 0.2*ATR[i], "bosM"))
            else: out.append(entry(i, 1, min(S.l[i], lh[1] - 0.5*ATR[i]) - 0.15*ATR[i], "bosL", entry_mode=lh[1], valid=retest_valid))
        if S.c[i] < ll[1] and S.c[i-1] >= ll[1] and body >= body_min_atr*ATR[i]:
            if use_market: out.append(entry(i, -1, S.h[i] + 0.2*ATR[i], "bosM"))
            else: out.append(entry(i, -1, max(S.h[i], ll[1] + 0.5*ATR[i]) + 0.15*ATR[i], "bosS", entry_mode=ll[1], valid=retest_valid))
    return out

# ---------------- 5. Order block after BOS ----------------
def ob_entries(valid=12, entry_frac=0.5, lookback=10):
    out = []
    for i in range(210, N-1):
        if ATR[i] is None or ATR[i] < 1.0: continue
        lh = pivH[i]; ll = pivL[i]
        if lh is None or ll is None: continue
        # bullish BOS
        if S.c[i] > lh[1] and S.c[i-1] <= lh[1]:
            j = None
            for k in range(i-1, max(i-1-lookback, 0), -1):
                if S.c[k] < S.o[k]: j = k; break
            if j is not None:
                top = S.h[j]; bot = S.l[j]
                lim = top - entry_frac*(top-bot)
                out.append(entry(i, 1, bot - 0.1*ATR[i], "obL", entry_mode=lim, valid=valid))
        if S.c[i] < ll[1] and S.c[i-1] >= ll[1]:
            j = None
            for k in range(i-1, max(i-1-lookback, 0), -1):
                if S.c[k] > S.o[k]: j = k; break
            if j is not None:
                top = S.h[j]; bot = S.l[j]
                lim = bot + entry_frac*(top-bot)
                out.append(entry(i, -1, top + 0.1*ATR[i], "obS", entry_mode=lim, valid=valid))
    return out

# ---------------- 6. NY open (ET 09:30) first candle / 30 min range ----------------
def ny_open_entries(mode="one_candle", retest=True, valid=8):
    out = []
    active = {}
    for i in range(210, N-1):
        if ATR[i] is None or ATR[i] < 1.0: continue
        et = et_of(S.utc[i])
        if et.hour == 9 and et.minute == 30:
            # bar covers 09:30-09:45 ET (start time)
            active[et.date()] = dict(h=S.h[i], l=S.l[i], bars=0, i=i, doneL=False, doneS=False)
            continue
        key = et.date()
        st = active.get(key)
        if st is None: continue
        st["bars"] += 1
        if mode == "half_hour":
            if st["bars"] == 1:
                st["h"] = max(st["h"], S.h[i]); st["l"] = min(st["l"], S.l[i]); continue
            if st["bars"] < 2: continue
        if st["bars"] > 28: continue
        rng = st["h"]-st["l"]
        if rng <= 0 or rng > 2.5*ATR[i]: continue
        if not st["doneL"] and S.c[i] > st["h"] and S.c[i] > S.o[i]:
            st["doneL"] = True
            if retest:
                out.append(entry(i, 1, st["l"] - 0.1*ATR[i], "nyoL", entry_mode=st["h"], valid=valid))
            else:
                out.append(entry(i, 1, st["l"] - 0.1*ATR[i], "nyoM"))
        if not st["doneS"] and S.c[i] < st["l"] and S.c[i] < S.o[i]:
            st["doneS"] = True
            if retest:
                out.append(entry(i, -1, st["h"] + 0.1*ATR[i], "nyoS", entry_mode=st["l"], valid=valid))
            else:
                out.append(entry(i, -1, st["h"] + 0.1*ATR[i], "nyoM"))
    return out

# ---------------- 7. Mientrung red-then-green dominance ----------------
def mientrung_entries(valid=5, sess_win=None):
    out = []
    for i in range(210, N-1):
        if ATR[i] is None or ATR[i] < 1.0: continue
        if sess_win and not sess(i, *sess_win): continue
        o1, c1, h1, l1 = S.o[i], S.c[i], S.h[i], S.l[i]
        o2, c2, h2, l2 = S.o[i-1], S.c[i-1], S.h[i-1], S.l[i-1]
        b1 = abs(c1-o1); b2 = abs(c2-o2)
        if b2 <= 0: continue
        if c2 < o2 and c1 > o1 and c1 > h2 and b1 >= 1.5*b2:
            out.append(entry(i, 1, min(l1, l2) - 0.1*ATR[i], "mtL", entry_mode=o2, valid=valid))
        if c2 > o2 and c1 < o1 and c1 < l2 and b1 >= 1.5*b2:
            out.append(entry(i, -1, max(h1, h2) + 0.1*ATR[i], "mtS", entry_mode=o2, valid=valid))
    return out

# ---------------- 8. Momentum breakout tight SL ----------------
def breakout_entries(Nbars=20, body_atr=0.8, sess_win=None, buf_atr=0.0):
    out = []
    for i in range(210, N-1):
        if ATR[i] is None or ATR[i] < 1.0: continue
        if sess_win and not sess(i, *sess_win): continue
        hi = max(S.h[i-Nbars:i]); lo = min(S.l[i-Nbars:i])
        body = abs(S.c[i]-S.o[i])
        if body < body_atr*ATR[i]: continue
        if S.c[i] > hi + buf_atr*ATR[i] and S.c[i] > S.o[i]:
            out.append(entry(i, 1, S.l[i] - 0.1*ATR[i], "brkL"))
        elif S.c[i] < lo - buf_atr*ATR[i] and S.c[i] < S.o[i]:
            out.append(entry(i, -1, S.h[i] + 0.1*ATR[i], "brkS"))
    return out

if __name__ == "__main__":
    cfg_trail = dict(trail_start_R=0.5, trail_atr=2.0, trail_mode="close", time_bars=96)
    cfg_trail_ext = dict(trail_start_R=0.5, trail_atr=2.5, trail_mode="extreme", time_bars=96)
    print("=== 1. ENGULFING ===")
    for bf in (0, 1):
        e = engulf_entries(bias_filter=bf)
        for tp_r in (2.0, 3.0):
            run(f"engulf bias{bf} rr{tp_r}", e, dict(time_bars=48), tp_r=tp_r)
        run(f"engulf bias{bf} trail", e, cfg_trail)
    e = engulf_entries(min_body_atr=0.8)
    run("engulf body>=0.8ATR rr2", e, dict(time_bars=48), tp_r=2.0)
    run("engulf body>=0.8ATR trail", e, cfg_trail)
    e = engulf_entries(sess_win=(12, 20))
    run("engulf NY rr2", e, dict(time_bars=48), tp_r=2.0)
    run("engulf NY trail", e, cfg_trail)

    print("=== 2. PINBAR at level / scalp ===")
    for atl in (False, True):
        e = pin_entries(at_level=atl)
        run(f"pin atlvl{int(atl)} rr2", e, dict(time_bars=32), tp_r=2.0)
        run(f"pin atlvl{int(atl)} rr1", e, dict(time_bars=24), tp_r=1.0)
        # close TP wide SL (user hint)
        run(f"pin atlvl{int(atl)} sc: SL2.0ATR TP0.6ATR", e, dict(time_bars=24), tp_r=None) if False else None
    # reversion scalp config: override sl requires modifies entries
    def pin_scalp(levels=True, sl_atr=2.0, tp_atr=0.6, wick=0.5):
        out=[]
        for i in range(210, N-1):
            if ATR[i] is None or ATR[i] < 1.0: continue
            o,c,h,l = S.o[i],S.c[i],S.h[i],S.l[i]; rng=h-l
            if rng<=0: continue
            lw=min(o,c)-l; uw=h-max(o,c); body=abs(c-o)
            if lw/rng>=wick and (c-l)/rng>=0.6:
                if not levels or (pivL[i] and l <= pivL[i][1]+0.6*ATR[i]):
                    out.append(dict(i=i, dir=1, entry="market", sl=l-0.1*ATR[i], tp=c+tp_atr*ATR[i], tag="pinSclL"))
            if uw/rng>=wick and (h-c)/rng>=0.6:
                if not levels or (pivH[i] and h >= pivH[i][1]-0.6*ATR[i]):
                    out.append(dict(i=i, dir=-1, entry="market", sl=h+0.1*ATR[i], tp=c-tp_atr*ATR[i], tag="pinSclS"))
        return out
    for sl_a, tp_a in ((1.5,0.5),(2.0,0.6),(2.5,0.8),(1.5,1.0)):
        e=pin_scalp(True, sl_a, tp_a, 0.5)
        # positions use absolute TP already; sl from entry? use sl override: build with wide SL
        e2=[]
        for x in e:
            i=x["i"]; c=S.c[i]
            e2.append(dict(i=i, dir=x["dir"], entry="market", sl=c - x["dir"]*sl_a*ATR[i], tp=c + x["dir"]*tp_a*ATR[i], tag="pinSc"))
        run(f"pin scalp lvl SL{sl_a} TP{tp_a}", e2, dict(time_bars=16))

    print("=== 3. FVG RETEST ===")
    for bf in (0, 1):
        e = fvg_entries(min_gap_atr=0.15, bias_filter=bf)
        for tp_r in (2.0, 3.0):
            run(f"fvg bias{bf} rr{tp_r}", e, dict(time_bars=48), tp_r=tp_r)
        run(f"fvg bias{bf} trail", e, cfg_trail)
        run(f"fvg bias{bf} trail_ext", e, cfg_trail_ext)
    e = fvg_entries(min_gap_atr=0.3, bias_filter=1)
    run("fvg gap.3 bias1 rr2", e, dict(time_bars=48), tp_r=2.0)
    run("fvg gap.3 bias1 trail", e, cfg_trail)

    print("=== 4. BOS RETEST ===")
    e = bos_entries(use_market=False)
    for tp_r in (2.0, 3.0):
        run(f"bos retest rr{tp_r}", e, dict(time_bars=48), tp_r=tp_r)
    run("bos retest trail", e, cfg_trail)
    e = bos_entries(use_market=True)
    for tp_r in (2.0, 3.0):
        run(f"bos market rr{tp_r}", e, dict(time_bars=48), tp_r=tp_r)
    run("bos market trail", e, cfg_trail)

    print("=== 5. OB RETEST ===")
    e = ob_entries()
    for tp_r in (2.0, 3.0):
        run(f"ob retest rr{tp_r}", e, dict(time_bars=48), tp_r=tp_r)
    run("ob retest trail", e, cfg_trail)

    print("=== 6. NY OPEN ===")
    for mode in ("one_candle", "half_hour"):
        for retest in (False, True):
            e = ny_open_entries(mode=mode, retest=retest)
            run(f"nyo {mode} retest{int(retest)} rr2", e, dict(time_bars=32), tp_r=2.0)
            run(f"nyo {mode} retest{int(retest)} rr1.5", e, dict(time_bars=32), tp_r=1.5)
            run(f"nyo {mode} retest{int(retest)} trail", e, cfg_trail)
            # opposite-side TP: range size
            run(f"nyo {mode} retest{int(retest)} time20", e, dict(time_bars=32, time_hour=20))

    print("=== 7. MIENTRUNG ===")
    e = mientrung_entries()
    for tp_r in (2.0, 3.0):
        run(f"mientrung rr{tp_r}", e, dict(time_bars=48), tp_r=tp_r)
    run("mientrung trail", e, cfg_trail)
    e = mientrung_entries(sess_win=(12, 20))
    run("mientrung NY rr2", e, dict(time_bars=48), tp_r=2.0)

    print("=== 8. MOMENTUM BREAKOUT ===")
    for nb in (20, 40, 80):
        e = breakout_entries(nb, body_atr=0.8)
        for tp_r in (3.0,):
            run(f"brk{nb} rr{tp_r}", e, dict(time_bars=96), tp_r=tp_r)
        run(f"brk{nb} trail", e, cfg_trail)
        run(f"brk{nb} trail_ext", e, cfg_trail_ext)
        e = breakout_entries(nb, body_atr=0.8, sess_win=(12, 20))
        run(f"brk{nb} NY trail", e, cfg_trail)
