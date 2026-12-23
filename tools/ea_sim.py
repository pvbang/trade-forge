#!/usr/bin/env python3
"""Event-driven simulator mirroring Forge EA pending-order logic (research only).
Bar-by-bar: pending limit orders with expiry, fill rules, conservative/gap-aware SL, ATR trailing on close,
time exit, one position at a time, signal generation on closed M15 bars (H1 bias, ATR/ATR50, strength).
"""
import sys, bisect, statistics
from datetime import datetime, timedelta
sys.path.insert(0, "tools")
import research_lab as L

S = L.Series(["research/data/xau_M15_2019_2021.csv", "research/data/xau_M15_2022_2025.csv", "research/data/xau_M15.csv"])
N = S.n
ATR = S.atr(14); ATR50 = S.atr(50); EMA20 = S.ema(20)
# H1 resample
H1 = []; cur = None
for i in range(N):
    key = S.utc[i].strftime("%Y%m%d%H")
    if key != cur:
        H1.append(dict(t=S.utc[i], h=S.h[i], l=S.l[i], c=S.c[i])); cur = key
    else:
        H1[-1]["h"] = max(H1[-1]["h"], S.h[i]); H1[-1]["l"] = min(H1[-1]["l"], S.l[i]); H1[-1]["c"] = S.c[i]
H1T = [x["t"] for x in H1]; H1C = [x["c"] for x in H1]
H1E50 = S.ema(50, H1C); H1E100 = S.ema(100, H1C)
def atr_hl(hl, period=14):
    out = [None]*len(hl); trs = []; prev = None; prev_c = 0; s = 0.0
    for i, (h, l, c) in enumerate(hl):
        tr = h-l if prev is None else max(h-l, abs(h-prev), abs(l-prev_c))
        trs.append(tr)
        if i >= period-1:
            if i == period-1: s = sum(trs[-period:])
            else: s = s - trs[-period-1] + tr
            out[i] = s/period
        prev, prev_c = h, c
    return out
H1ATR = atr_hl([(x["h"], x["l"], x["c"]) for x in H1], 14)
H1IDX = [bisect.bisect_right(H1T, S.utc[i]-timedelta(hours=1))-1 for i in range(N)]

def bias_h1(i):
    k = H1IDX[i]
    if k < 5 or H1E50[k] is None or H1E100[k] is None or H1E50[k-4] is None: return 0, k
    if H1C[k] > H1E50[k] and H1E50[k] > H1E100[k] and H1E50[k] > H1E50[k-4]: return 1, k
    if H1C[k] < H1E50[k] and H1E50[k] < H1E100[k] and H1E50[k] < H1E50[k-4]: return -1, k
    return 0, k

def gen_signal(i, p):
    """Return dict(dir, limit, sl, tag) or None for bar i (closed)."""
    h = S.utc[i].hour
    if h < p["sess"][0] or h >= p["sess"][1]: return None
    if ATR[i] is None or EMA20[i] is None or ATR[i] < p["min_atr"]: return None
    if p["atr_ratio"] > 0 and ATR50[i] and ATR[i]/ATR50[i] < p["atr_ratio"]: return None
    b, k = bias_h1(i)
    if b != 0 and p["strength"] > 0 and k is not None and H1ATR[k] and abs(H1C[k]-H1E50[k])/H1ATR[k] < p["strength"]: b = 0
    if b == 0: return None
    lb = p["sl_lb"]
    if b > 0:
        if S.l[i] <= EMA20[i]: return None
        limit = EMA20[i]
        sl = min(S.l[i+1-lb:i+1]) - p["buf"]*ATR[i]   # include signal bar like EA histLow[0..lb-1]
        risk = limit - sl
        if risk <= 0 or risk < p["min_risk"]*ATR[i] or risk > p["max_risk"]*ATR[i]: return None
        return dict(dir=1, limit=limit, sl=sl, tag="F4L", i=i)
    else:
        if S.h[i] >= EMA20[i]: return None
        limit = EMA20[i]
        sl = max(S.h[i+1-lb:i+1]) + p["buf"]*ATR[i]
        risk = sl - limit
        if risk <= 0 or risk < p["min_risk"]*ATR[i] or risk > p["max_risk"]*ATR[i]: return None
        return dict(dir=-1, limit=limit, sl=sl, tag="F4S", i=i)

def simulate(p, fixed_spread=0.12, max_pending=1, cancel_on_fill=True, one_pending_per_bar=True, verbose=False):
    """Returns list of trades (R space, lot 0.1 costs) using EA-like pending logic."""
    trades = []
    pend = []   # list of dict: bar_placed(j), expire_j, dir, limit, sl, i(signal bar), tag
    pos = None  # dict: dir, entry, sl, tp, risk, fill_j, trail_sl, open_t (utc), max_px,min_px, partial..
    cfg_trail_start = p.get("trail_start_R", 0.5)
    cfg_trail_atr = p.get("trail_atr", 2.5)
    max_bars = p.get("time_bars", 96)
    for j in range(300, N):
        sp = fixed_spread if fixed_spread is not None else S.sp[j]*0.01
        # --- 1. manage open position on bar j
        if pos is not None:
            bj_h, bj_l, bj_o, bj_c = S.h[j], S.l[j], S.o[j], S.c[j]
            d = pos["dir"]
            if j == pos["fill_j"]:
                # conservative fill-bar SL
                if (d > 0 and bj_l <= pos["sl"]) or (d < 0 and bj_h >= pos["sl"]):
                    exit_p = min(bj_o, pos["sl"]) if d > 0 else max(bj_o, pos["sl"])
                    _close(pos, j, exit_p, sp, trades)
                    pos = None
                else:
                    pos["max_px"] = max(pos["max_px"], bj_h); pos["min_px"] = min(pos["min_px"], bj_l)
            else:
                hit_sl = (d > 0 and bj_l <= pos["sl"]) or (d < 0 and bj_h >= pos["sl"])
                if hit_sl:
                    exit_p = min(bj_o, pos["sl"]) if d > 0 else max(bj_o, pos["sl"])
                    _close(pos, j, exit_p, sp, trades)
                    pos = None
                else:
                    pos["max_px"] = max(pos["max_px"], bj_h); pos["min_px"] = min(pos["min_px"], bj_l)
                    # trailing on bar close (like EA Manage called on new bar with last closed close)
                    prof = (bj_c - pos["entry"])*d
                    if prof >= cfg_trail_start*pos["risk"] and ATR[j]:
                        ns = bj_c - d*cfg_trail_atr*ATR[j]
                        if (d > 0 and ns > pos["sl"] + 0.2) or (d < 0 and ns < pos["sl"] - 0.2):
                            pos["sl"] = ns
                    if j - pos["fill_j"] >= max_bars:
                        _close(pos, j, bj_c, sp, trades)
                        pos = None
        # expire pendings at bar start (EA ManagePending runs on new bar open)
        if pend:
            newpend = []
            for o in pend:
                if j > o["expire_j"]: continue
                # session end check (EA: outSession cancels)
                hj = S.utc[j].hour
                if hj < p["sess"][0] or hj >= p["sess"][1]: continue
                newpend.append(o)
            pend = newpend
        # --- 2. pending fills on bar j (if flat)
        if pos is None and pend:
            filled = None
            for o in pend:
                d = o["dir"]
                if d > 0 and S.l[j] <= o["limit"] - sp:
                    filled = o; break
                if d < 0 and S.h[j] >= o["limit"] + sp:
                    filled = o; break
            if filled is not None:
                d = filled["dir"]
                entry = filled["limit"]
                risk = abs(entry - filled["sl"])
                pos = dict(dir=d, entry=entry, sl=filled["sl"], tp=0.0, risk=risk, fill_j=j,
                           max_px=entry, min_px=entry, tag=filled["tag"], signal_i=filled["i"])
                if cancel_on_fill:
                    pend = []
                # conservative fill bar SL check
                if (d > 0 and S.l[j] <= pos["sl"]) or (d < 0 and S.h[j] >= pos["sl"]):
                    exit_p = min(S.o[j], pos["sl"]) if d > 0 else max(S.o[j], pos["sl"])
                    _close(pos, j, exit_p, sp, trades)
                    pos = None
        # --- 3. generate new signal at close of bar j if flat and pending slots available
        if pos is None and (not one_pending_per_bar or all(o["i"] != j for o in pend)) and len(pend) < max_pending:
            sig = gen_signal(j, p)
            if sig is not None:
                # EA requires buy limit below current market - stops: approximate ask=bid+sp
                ask = S.c[j] + sp; bid = S.c[j]
                ok_price = True
                if sig["dir"] > 0 and sig["limit"] >= ask - 0.2: ok_price = False
                if sig["dir"] < 0 and sig["limit"] <= bid + 0.2: ok_price = False
                if ok_price:
                    pend.append(dict(bar_placed=j, expire_j=min(j + p["valid"], S.n-1), dir=sig["dir"],
                                     limit=sig["limit"], sl=sig["sl"], i=j, tag=sig["tag"]))
    return L.summarize(trades, f"maxpend{max_pending}", 0.5), trades

def _close(pos, j, exit_p, sp, trades):
    d = pos["dir"]
    exit_bid = exit_p - (sp if d < 0 else 0.0)
    gross = (exit_bid - pos["entry"])*d
    comm = 2*0.6*0.1
    sw = L.swap_cost(S.t[pos["fill_j"]], S.t[j], d, 0.1)
    net = gross*0.1*100 - comm + sw
    risk_usd = pos["risk"]*0.1*100
    R = net/risk_usd if risk_usd > 0 else 0
    trades.append(dict(tag=pos["tag"], dir=d, open=S.utc[pos["fill_j"]], close=S.utc[j], R=R, net=net,
                       reason="SL", entry=pos["entry"], sl=pos["sl"], tp=0.0))

if __name__ == "__main__":
    P = dict(sess=(7, 20), valid=48, sl_lb=5, buf=0.25, atr_ratio=1.0, strength=0.5,
             min_risk=0.15, max_risk=5.0, min_atr=1.0, trail_start_R=0.5, trail_atr=2.5, time_bars=96)
    for mp in (1, 2, 4, 8, 1000):
        r, tr = simulate(P, max_pending=mp)
        print(L.fmt(r))
