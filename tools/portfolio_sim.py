#!/usr/bin/env python3
"""Offline portfolio combination test (market-entry engines only, reliable lab).
Combines F1(M15), M5 trend pullback, H4 pullback, PD sweep-with-trend with one-position constraint.
"""
import sys, warnings, bisect, csv, statistics
from datetime import timedelta
warnings.filterwarnings("ignore")
sys.path.insert(0, "tools")
import research_lab as L

S = L.Series(["research/data/xau_M15_2019_2021.csv", "research/data/xau_M15_2022_2025.csv", "research/data/xau_M15.csv"])
N = S.n

def make_h1(Sx):
    H1 = []; cur = None
    for i in range(Sx.n):
        key = Sx.utc[i].strftime("%Y%m%d%H")
        if key != cur:
            H1.append(dict(i=i, t=Sx.utc[i], h=Sx.h[i], l=Sx.l[i], c=Sx.c[i])); cur = key
        else:
            H1[-1]["h"] = max(H1[-1]["h"], Sx.h[i]); H1[-1]["l"] = min(H1[-1]["l"], Sx.l[i]); H1[-1]["c"] = Sx.c[i]
    return H1

# ---------- F1 on M15
ATR = S.atr(14); ATR50 = S.atr(50); EMA20 = S.ema(20)
H1 = make_h1(S); H1T = [x["t"] for x in H1]; H1C = [x["c"] for x in H1]
H1E50 = S.ema(50, H1C); H1E100 = S.ema(100, H1C)
def atr_hl(hl, period=14):
    out = [None]*len(hl); trs = []; prev = None; prev_c = 0; s = 0.0
    for i, (h, l, c) in enumerate(hl):
        tr = h-l if prev is None else max(h-l, abs(h-prev), abs(l-prev_c)); trs.append(tr)
        if i >= period-1:
            if i == period-1: s = sum(trs[-period:])
            else: s = s - trs[-period-1] + tr
            out[i] = s/period
        prev, prev_c = h, c
    return out
H1ATR = atr_hl([(x["h"], x["l"], x["c"]) for x in H1], 14)
H1IDX = [bisect.bisect_right(H1T, S.utc[i]-timedelta(hours=1))-1 for i in range(N)]
def h1bias(i):
    k = H1IDX[i]
    if k < 5 or H1E50[k] is None or H1E100[k] is None or H1E50[k-4] is None: return 0, k
    if H1C[k] > H1E50[k] and H1E50[k] > H1E100[k] and H1E50[k] > H1E50[k-4]: return 1, k
    if H1C[k] < H1E50[k] and H1E50[k] < H1E100[k] and H1E50[k] < H1E50[k-4]: return -1, k
    return 0, k

def f1_entries(sess=(12, 20), ar=1.0, strength=0.8, mode="reclaim"):
    out = []
    for i in range(260, N-1):
        h = S.utc[i].hour
        if h < sess[0] or h >= sess[1]: continue
        if ATR[i] is None or EMA20[i] is None or ATR[i] < 1.0: continue
        if ar > 0 and ATR50[i] and ATR[i]/ATR50[i] < ar: continue
        b, k = h1bias(i)
        if b != 0 and strength > 0 and k is not None and H1ATR[k] and abs(H1C[k]-H1E50[k])/H1ATR[k] < strength: b = 0
        if b == 0: continue
        o, c, hi, lo = S.o[i], S.c[i], S.h[i], S.l[i]
        if mode == "reclaim":
            if b > 0 and S.l[i-1] <= EMA20[i-1] and c > o and c > EMA20[i] and (c-EMA20[i]) <= 1.5*ATR[i] and c > S.h[i-1]:
                out.append(dict(i=i, dir=1, entry="market", sl=min(lo, S.l[i-1])-0.25*ATR[i], tag="F1L"))
            elif b < 0 and S.h[i-1] >= EMA20[i-1] and c < o and c < EMA20[i] and (EMA20[i]-c) <= 1.5*ATR[i] and c < S.l[i-1]:
                out.append(dict(i=i, dir=-1, entry="market", sl=max(hi, S.h[i-1])+0.25*ATR[i], tag="F1S"))
        elif mode == "wick":
            if b > 0 and lo <= EMA20[i] and c > EMA20[i] and c > o and c > S.h[i-1]:
                out.append(dict(i=i, dir=1, entry="market", sl=lo-0.25*ATR[i], tag="WKL"))
            elif b < 0 and hi >= EMA20[i] and c < EMA20[i] and c < o and c < S.l[i-1]:
                out.append(dict(i=i, dir=-1, entry="market", sl=hi+0.25*ATR[i], tag="WKS"))
    return out

def sim_m15(entries, label):
    cfg = dict(trail_start_R=0.5, trail_atr=2.5, trail_mode="close", time_bars=96, conservative_fill=True, gap_aware=True)
    r = L.simulate(S, entries, cfg, label=label, fixed_spread=0.12)
    return r

# ---------- M5 trend pullback (from scan4)
M5 = L.Series(["research/data/xau_M5_2019_2026.csv"])
H1m = make_h1(M5); H1T5 = [x["t"] for x in H1m]; H1C5 = [x["c"] for x in H1m]
H1E50_5 = M5.ema(50, H1C5); H1E100_5 = M5.ema(100, H1C5)
H1IDX5 = [bisect.bisect_right(H1T5, M5.utc[i]-timedelta(hours=1))-1 for i in range(M5.n)]
A5 = M5.atr(14); A50_5 = M5.atr(50); E20_5 = M5.ema(20)
def m5_entries(sess=(12, 20), ar=1.0):
    out = []
    for i in range(300, M5.n-1):
        h = M5.utc[i].hour
        if h < sess[0] or h >= sess[1]: continue
        if A5[i] is None or E20_5[i] is None or A5[i] < 1.0: continue
        if ar > 0 and A50_5[i] and A5[i]/A50_5[i] < ar: continue
        k = H1IDX5[i]
        if k < 5 or H1E50_5[k] is None or H1E100_5[k] is None: continue
        bias = 0
        if H1C5[k] > H1E50_5[k] and H1E50_5[k] > H1E100_5[k] and H1E50_5[k] > H1E50_5[k-4]: bias = 1
        elif H1C5[k] < H1E50_5[k] and H1E50_5[k] < H1E100_5[k] and H1E50_5[k] < H1E50_5[k-4]: bias = -1
        if bias == 0: continue
        if bias > 0 and M5.l[i-1] <= E20_5[i-1] and M5.c[i] > M5.o[i] and M5.c[i] > E20_5[i] and (M5.c[i]-E20_5[i]) <= 1.5*A5[i] and M5.c[i] > M5.h[i-1]:
            out.append(dict(i=i, dir=1, entry="market", sl=min(M5.l[i], M5.l[i-1])-0.25*A5[i], tag="M5L"))
        elif bias < 0 and M5.h[i-1] >= E20_5[i-1] and M5.c[i] < M5.o[i] and M5.c[i] < E20_5[i] and (E20_5[i]-M5.c[i]) <= 1.5*A5[i] and M5.c[i] < M5.l[i-1]:
            out.append(dict(i=i, dir=-1, entry="market", sl=max(M5.h[i], M5.h[i-1])+0.25*A5[i], tag="M5S"))
    return out

# ---------- H4 pullback (from H1 resample)
H1S = L.Series(["research/data/xauh_H1.csv"])
H4 = []
for i in range(H1S.n):
    key = H1S.utc[i].strftime("%Y%m%d") + str(H1S.utc[i].hour//4)
    if not H4 or H4[-1]["key"] != key:
        H4.append(dict(key=key, t=H1S.utc[i], o=H1S.o[i], h=H1S.h[i], l=H1S.l[i], c=H1S.c[i]))
    else:
        x = H4[-1]; x["h"] = max(x["h"], H1S.h[i]); x["l"] = min(x["l"], H1S.l[i]); x["c"] = H1S.c[i]
class Sub:
    def __init__(self, data):
        self.t = [x["t"] for x in data]; self.utc = self.t
        self.o = [x["o"] for x in data]; self.h = [x["h"] for x in data]; self.l = [x["l"] for x in data]; self.c = [x["c"] for x in data]
        self.sp = [10]*len(data); self.n = len(data); self.v = [0]*self.n; self._ind = {}
    def ema(self, p, src=None): return L.Series.ema(self, p, src)
    def atr(self, p=14): return L.Series.atr(self, p)
SUB = Sub(H4)
ha = SUB.atr(14); he20 = SUB.ema(20); he50 = SUB.ema(50); he100 = SUB.ema(100)
def h4_entries():
    out = []
    for i in range(300, SUB.n-1):
        if ha[i] is None or he20[i] is None: continue
        bias = 0
        if SUB.c[i] > he50[i] and he50[i] > he100[i] and he50[i] > he50[i-4]: bias = 1
        elif SUB.c[i] < he50[i] and he50[i] < he100[i] and he50[i] < he50[i-4]: bias = -1
        if bias > 0 and SUB.l[i-1] <= he20[i-1] and SUB.c[i] > SUB.o[i] and SUB.c[i] > he20[i] and SUB.c[i] > SUB.h[i-1]:
            out.append(dict(i=i, dir=1, entry="market", sl=min(SUB.l[i], SUB.l[i-1])-0.25*ha[i], tag="H4L"))
        elif bias < 0 and SUB.h[i-1] >= he20[i-1] and SUB.c[i] < SUB.o[i] and SUB.c[i] < he20[i] and SUB.c[i] < SUB.l[i-1]:
            out.append(dict(i=i, dir=-1, entry="market", sl=max(SUB.h[i], SUB.h[i-1])+0.25*ha[i], tag="H4S"))
    return out

# ---------- PD / Asian sweep with H1 trend bias, market entry (M15)
ASIAN = {}; PD = {}
days = {}
for i in range(N):
    d = S.utc[i].date()
    a = days.setdefault(d, dict(h=-1e9, l=1e9, ah=-1e9, al=1e9))
    a["h"] = max(a["h"], S.h[i]); a["l"] = min(a["l"], S.l[i])
    if S.utc[i].hour < 7:
        a["ah"] = max(a["ah"], S.h[i]); a["al"] = min(a["al"], S.l[i])
ds = sorted(days)
for k, d in enumerate(ds):
    ASIAN[d] = (days[d]["ah"], days[d]["al"]) if days[d]["al"] < 1e9 else (None, None)
    PD[d] = (days[ds[k-1]]["h"], days[ds[k-1]]["l"]) if k > 0 else (None, None)
def sweep_entries(mode="pd", sess=(7, 20), buf=0.25):
    out = []; swept = {}
    for i in range(260, N-1):
        h = S.utc[i].hour
        if h < sess[0] or h >= sess[1]: continue
        if ATR[i] is None or ATR[i] < 1.0: continue
        b, _ = h1bias(i)
        if b == 0: continue
        key = S.utc[i].date(); st = swept.setdefault(key, set())
        if mode in ("asian", "both") and h >= 7:
            ah, al = ASIAN[key]
            if ah is not None:
                if b > 0 and ("AL" not in st) and S.l[i] < al:
                    st.add("AL")
                    if S.c[i] > al: out.append(dict(i=i, dir=1, entry="market", sl=S.l[i]-buf*ATR[i], tag="swAL"))
                if b < 0 and ("AH" not in st) and S.h[i] > ah:
                    st.add("AH")
                    if S.c[i] < ah: out.append(dict(i=i, dir=-1, entry="market", sl=S.h[i]+buf*ATR[i], tag="swAH"))
        if mode in ("pd", "both"):
            ph, pl = PD[key]
            if ph is not None:
                if b > 0 and ("PL" not in st) and S.l[i] < pl:
                    st.add("PL")
                    if S.c[i] > pl: out.append(dict(i=i, dir=1, entry="market", sl=S.l[i]-buf*ATR[i], tag="swPL"))
                if b < 0 and ("PH" not in st) and S.h[i] > ph:
                    st.add("PH")
                    if S.c[i] < ph: out.append(dict(i=i, dir=-1, entry="market", sl=S.h[i]+buf*ATR[i], tag="swPH"))
    return out

def summarize_trades(trs, label, risk_pct=0.5):
    return L.summarize([dict(tag=t.get("tag",""), dir=t["dir"], open=t["open"], close=t["close"], R=t["R"]) for t in trs], label, risk_pct)

if __name__ == "__main__":
    print("building trade sets...")
    rF1 = sim_m15(f1_entries(), "F1"); tF1 = rF1["_trades"]
    print(L.fmt(rF1))
    rW = sim_m15(f1_entries(mode="wick"), "F1wick"); tW = rW["_trades"]
    print(L.fmt(rW))
    M5CFG = dict(trail_start_R=0.5, trail_atr=2.5, trail_mode="close", time_bars=192, conservative_fill=True, gap_aware=True)
    rM5 = L.simulate(M5, m5_entries(), M5CFG, label="M5", fixed_spread=0.12); tM5 = rM5["_trades"]
    print(L.fmt(rM5))
    H4CFG = dict(trail_start_R=0.5, trail_atr=2.0, trail_mode="close", time_bars=96, conservative_fill=True, gap_aware=True)
    rH4 = L.simulate(SUB, h4_entries(), H4CFG, label="H4", fixed_spread=0.12); tH4 = rH4["_trades"]
    print(L.fmt(rH4))
    rSW = sim_m15(sweep_entries("pd"), "SW"); tSW = rSW["_trades"]
    print(L.fmt(rSW))
    rSWb = sim_m15(sweep_entries("both"), "SWboth"); tSWb = rSWb["_trades"]
    print(L.fmt(rSWb))

    def combine(sets, label):
        all_t = []
        for name, trs in sets:
            for t in trs:
                all_t.append(dict(t, eng=name))
        all_t.sort(key=lambda t: t["open"])
        acc = []; last_close = None
        for t in all_t:
            if last_close is not None and t["open"] <= last_close: continue
            acc.append(t); last_close = t["close"]
        r = summarize_trades(acc, label)
        print(L.fmt(r))
        return r, acc
    combine([("F1", tF1), ("M5", tM5), ("H4", tH4)], "F1+M5+H4")
    combine([("F1", tF1), ("M5", tM5)], "F1+M5")
    combine([("F1", tF1), ("H4", tH4)], "F1+H4")
    combine([("F1", tF1), ("SW", tSW)], "F1+SW")
    combine([("F1", tF1), ("M5", tM5), ("H4", tH4), ("SW", tSW), ("SWb", tSWb)], "ALL")
    combine([("F1", tF1), ("W", tW)], "F1+wick")
