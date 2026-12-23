#!/usr/bin/env python3
"""Research lab: flexible offline simulator for XAUUSD M15/M5 (research only, not production).
Supports market/limit entries, flexible SL/TP (fixed R, absolute, structure), trailing (close/chandelier,
ATR or structure), partial TP, breakeven, time exits, spread/commission/swap, per-year stats and
compounding equity stats. Data: M15 2019-2026 (research/data/*.csv, server timestamps).
"""
import csv, bisect, statistics
from datetime import datetime, timedelta

def last_sunday(y, m):
    d = datetime(y, m, 31)
    while d.weekday() != 6:
        d -= timedelta(days=1)
    return d.replace(hour=1)

def srv_to_utc(t):
    y = t.year
    dst = last_sunday(y, 3) <= t - timedelta(hours=1) < last_sunday(y, 10)
    return t - timedelta(hours=3 if dst else 2)

class Series:
    def __init__(self, files, tz=True):
        seen = set(); rows = []
        for f in files:
            try:
                for r in csv.DictReader(open(f)):
                    if not r.get("time"): continue
                    t = datetime.strptime(r["time"], "%Y.%m.%d %H:%M:%S")
                    if t in seen: continue
                    seen.add(t)
                    rows.append((t, float(r["open"]), float(r["high"]), float(r["low"]), float(r["close"]), int(r.get("tick_volume") or 0), int(r.get("spread") or 10)))
            except FileNotFoundError:
                continue
        rows.sort(key=lambda x: x[0])
        self.t = [x[0] for x in rows]
        self.utc = [srv_to_utc(x[0]) for x in rows]
        self.o = [x[1] for x in rows]; self.h = [x[2] for x in rows]; self.l = [x[3] for x in rows]; self.c = [x[4] for x in rows]
        self.v = [x[5] for x in rows]; self.sp = [x[6] for x in rows]
        self.n = len(rows)
        self._ind = {}

    def ema(self, period, src=None):
        key = ("ema", period, id(src))
        if key in self._ind: return self._ind[key]
        vals = src or self.c
        out = [None]*self.n; k = 2.0/(period+1); e = None
        for i, v in enumerate(vals):
            if e is None:
                if i >= period-1:
                    e = sum(vals[i-period+1:i+1])/period
            else:
                e = v*k + e*(1-k)
            out[i] = e
        self._ind[key] = out
        return out

    def atr(self, period=14):
        key = ("atr", period)
        if key in self._ind: return self._ind[key]
        out = [None]*self.n; trs = []; prev = None; s = 0.0
        for i in range(self.n):
            h, l = self.h[i], self.l[i]
            tr = h-l if prev is None else max(h-l, abs(h-prev), abs(l-prev))
            trs.append(tr)
            if i >= period-1:
                if i == period-1: s = sum(trs[-period:])
                else: s = s - trs[-period-1] + tr
                out[i] = s/period
            prev = self.c[i]
        self._ind[key] = out
        return out

    def rsi(self, period=14):
        key = ("rsi", period)
        if key in self._ind: return self._ind[key]
        out = [None]*self.n; ag = al = 0.0
        for i in range(1, self.n):
            ch = self.c[i]-self.c[i-1]
            if i <= period:
                ag += max(ch, 0); al += max(-ch, 0)
                if i == period:
                    ag /= period; al /= period; out[i] = 100*ag/(ag+al) if ag+al > 0 else 50
            else:
                ag = (ag*(period-1)+max(ch, 0))/period; al = (al*(period-1)+max(-ch, 0))/period
                out[i] = 100*ag/(ag+al) if ag+al > 0 else 50
        self._ind[key] = out
        return out

    def bb(self, period=20, mult=2.0):
        key = ("bb", period, mult)
        if key in self._ind: return self._ind[key]
        mid = [None]*self.n; up = [None]*self.n; lo = [None]*self.n
        for i in range(period-1, self.n):
            w = self.c[i-period+1:i+1]
            m = sum(w)/period
            sd = (sum((x-m)**2 for x in w)/period) ** 0.5
            mid[i] = m; up[i] = m+mult*sd; lo[i] = m-mult*sd
        self._ind[key] = (mid, up, lo)
        return mid, up, lo

    def pivots(self, left=3, right=3):
        key = ("piv", left, right)
        if key in self._ind: return self._ind[key]
        ph = [None]*self.n; pl = [None]*self.n
        for i in range(left, self.n-right):
            if all(self.h[i] > self.h[i-k] for k in range(1, left+1)) and all(self.h[i] >= self.h[i+k] for k in range(1, right+1)):
                ph[i] = self.h[i]
            if all(self.l[i] < self.l[i-k] for k in range(1, left+1)) and all(self.l[i] <= self.l[i+k] for k in range(1, right+1)):
                pl[i] = self.l[i]
        # last confirmed pivot value as of bar i (confirmed at index j+right)
        last_h = [None]*self.n; last_l = [None]*self.n
        lh = None; ll = None
        for i in range(self.n):
            j = i - right
            if j >= 0:
                if ph[j] is not None: lh = (j, ph[j])
                if pl[j] is not None: ll = (j, pl[j])
            last_h[i] = lh; last_l[i] = ll
        self._ind[key] = (last_h, last_l)
        return last_h, last_l

    def session_day(self, i, reset_hour=0):
        t = self.t[i] - timedelta(hours=reset_hour)
        return t.date()

    def idx_of_time(self, dt):
        return bisect.bisect_left(self.t, dt)

def swap_cost(srv_open, srv_close, d, lot=0.1):
    days = (srv_close.date() - srv_open.date()).days
    if days <= 0: return 0.0
    total = 0
    for k in range(1, days+1):
        dd = srv_open.date() + timedelta(days=k)
        total += 3 if dd.weekday() == 2 else 1
    return (-66.9 if d > 0 else 29.5) * lot * total

COMM = 0.6  # $ per lot per side

def summarize(trades, label="", risk_pct=0.5):
    if not trades:
        return dict(label=label, n=0)
    def stats(ts):
        if not ts: return dict(n=0)
        Rs = [t["R"] for t in ts]
        wins = [r for r in Rs if r > 0]; losses = [r for r in Rs if r <= 0]
        pf = sum(wins)/abs(sum(losses)) if losses and sum(losses) != 0 else 99
        eq = 1.0; peak = 1.0; mdd = 0.0
        for r in Rs:
            eq *= (1 + risk_pct/100.0*r); peak = max(peak, eq); mdd = max(mdd, (peak-eq)/peak)
        return dict(n=len(Rs), wr=round(100*len(wins)/len(Rs), 1), avgR=round(sum(Rs)/len(Rs), 3),
                    pf=round(pf, 2), sumR=round(sum(Rs), 1), mdd_pct=round(100*mdd, 1),
                    ret_pct=round(100*(eq-1), 1))
    overall = stats(trades)
    overall["label"] = label
    yrs = {}
    for y in range(2019, 2027):
        if y == 2026:
            yrs["2026d"] = stats([t for t in trades if t["open"].year == 2026 and t["open"].month <= 8])
            yrs["2026p"] = stats([t for t in trades if t["open"].year == 2026 and t["open"].month > 8])
        else:
            yrs[y] = stats([t for t in trades if t["open"].year == y])
    yrs["2019-21"] = stats([t for t in trades if 2019 <= t["open"].year <= 2021])
    overall["years"] = yrs
    return overall

def fmt(res):
    if res.get("n", 0) == 0:
        return f"{res.get('label',''):40s} n=0"
    keys = ["2019-21", 2022, 2023, 2024, 2025, "2026d", "2026p"]
    ys = " ".join(f"{y}:{res['years'][y]['pf']}({res['years'][y]['n']})" for y in keys if y in res["years"] and res["years"][y].get("n", 0) > 0)
    return (f"{res.get('label',''):40s} n={res['n']:4d} wr={res['wr']:5.1f} avgR={res['avgR']:+.3f} pf={res['pf']:5.2f} "
            f"sumR={res['sumR']:7.1f} mdd={res['mdd_pct']:5.1f}% | {ys}")

def simulate(S, entries, cfg=None, label="", conf=None, years=None, one_at_time=True, risk_pct=0.5, fixed_spread=None, default_tp_r=None):
    """entries: list of dict:
       i: signal bar index (entry occurs at i+1 open for market; or limit within bars i+1..i+valid)
       dir: +1/-1, entry: 'market' or float limit price, valid: bars for limit (default 3)
       sl: float (required), tp: float or None, tp_r: float or None (relative to entry & sl)
       tag: str, optional fields: exit override via entry['cfg']
       cfg: dict with trail_start_R, trail_atr, trail_mode ('close'|'extreme'), time_bars, time_hour,
       be_R, partial: list of (R, frac), sl_first=True
    """
    conf = conf or {}
    cfg = dict(cfg or {})
    out_trades = []
    ents = sorted(entries, key=lambda e: e["i"])
    last_exit = -1
    for e in ents:
        si = e["i"]
        if si >= S.n - 2: continue
        if years is not None and S.utc[si].year not in years: continue
        econf = dict(cfg)
        if "cfg" in e and e["cfg"]:
            econf.update(e["cfg"])
        d = e["dir"]
        # fill
        fill_i = None; entry_p = None
        if e.get("entry", "market") == "market":
            ei = si + 1
            sp = (fixed_spread if fixed_spread is not None else S.sp[ei]*0.01)
            entry_p = S.o[ei] + (sp if d > 0 else 0.0)
            fill_i = ei
        else:
            lim = float(e["entry"])
            valid = e.get("valid", 3)
            sp0 = (fixed_spread if fixed_spread is not None else S.sp[si]*0.01)
            fs = econf.get("fill_session", None)
            for j in range(si+1, min(S.n-1, si+1+valid)):
                if fs is not None:
                    hj = S.utc[j].hour
                    if hj < fs[0] or hj >= fs[1]:
                        if hj >= fs[1] and not (fs[0] <= S.utc[j-1].hour < fs[1]): break
                        continue
                sp = (fixed_spread if fixed_spread is not None else S.sp[j]*0.01)
                if d > 0 and S.l[j] <= lim - sp:
                    entry_p = lim; fill_i = j; break
                if d < 0 and S.h[j] >= lim + sp:
                    entry_p = lim; fill_i = j; break
            if fill_i is None: continue
        if one_at_time and fill_i <= last_exit: continue
        sl = float(e["sl"])
        risk = abs(entry_p - sl)
        if risk <= 0 or risk > 250: continue
        tp = e.get("tp")
        tp_r_eff = e.get("tp_r") if e.get("tp_r") is not None else default_tp_r
        if tp is None and tp_r_eff is not None:
            tp = entry_p + d*tp_r_eff*risk
        if tp is not None and ((d > 0 and tp <= entry_p) or (d < 0 and tp >= entry_p)):
            tp = None
        trail_start_R = econf.get("trail_start_R", None)
        trail_atr = econf.get("trail_atr", None)
        trail_mode = econf.get("trail_mode", "close")
        time_bars = econf.get("time_bars", 96)
        be_R = econf.get("be_R", None)
        partials = list(econf.get("partial", []))  # [(R, frac)]
        partial_done = [False]*len(partials)
        realized_R = 0.0
        rem_frac = 1.0
        cur_sl = sl
        max_px = entry_p; min_px = entry_p
        exit_i = None; exit_p = None; reason = ""
        end_i = min(S.n-1, fill_i + time_bars)
        for j in range(fill_i, end_i + 1):
            bj_h, bj_l, bj_c = S.h[j], S.l[j], S.c[j]
            if j == fill_i:
                max_px = max(max_px, bj_h); min_px = min(min_px, bj_l)
                if econf.get("conservative_fill", False):
                    if (d > 0 and bj_l <= sl) or (d < 0 and bj_h >= sl):
                        exit_i = j
                        if econf.get("gap_aware", False):
                            exit_p = min(S.o[j], sl) if d > 0 else max(S.o[j], sl)
                        else:
                            exit_p = sl
                        reason = "SL_FILL"; break
                if econf.get("time_hour") is not None and S.utc[j].hour >= econf["time_hour"]:
                    exit_i = j; exit_p = entry_p; reason = "TIME0"; break
                continue
            # SL / TP checks (conservative SL first)
            hit_sl = (d > 0 and bj_l <= cur_sl) or (d < 0 and bj_h >= cur_sl)
            hit_tp = tp is not None and ((d > 0 and bj_h >= tp) or (d < 0 and bj_l <= tp))
            # partials at target R levels
            for k, (pr, frac) in enumerate(partials):
                if not partial_done[k]:
                    prc = entry_p + d*pr*risk
                    if (d > 0 and bj_h >= prc) or (d < 0 and bj_l <= prc):
                        realized_R += pr * frac
                        rem_frac -= frac
                        partial_done[k] = True
                        # move SL to BE after partial if configured
                        if econf.get("be_after_partial", True):
                            be_sl = entry_p + d*0.0
                            if (d > 0 and be_sl > cur_sl) or (d < 0 and be_sl < cur_sl):
                                cur_sl = be_sl
            hit_sl = (d > 0 and bj_l <= cur_sl) or (d < 0 and bj_h >= cur_sl)
            if hit_sl:
                exit_i = j
                if econf.get("gap_aware", False):
                    exit_p = min(S.o[j], cur_sl) if d > 0 else max(S.o[j], cur_sl)
                else:
                    exit_p = cur_sl
                reason = "SL"; break
            if hit_tp:
                exit_i = j
                if econf.get("gap_aware", False):
                    exit_p = max(S.o[j], tp) if d > 0 else min(S.o[j], tp)
                else:
                    exit_p = tp
                reason = "TP"; break
            # end-of-bar updates
            max_px = max(max_px, bj_h); min_px = min(min_px, bj_l)
            prof = (bj_c - entry_p)*d
            if be_R is not None and prof >= be_R*risk:
                be_sl = entry_p + d*0.05*risk
                if (d > 0 and be_sl > cur_sl) or (d < 0 and be_sl < cur_sl):
                    cur_sl = be_sl
            if trail_start_R is not None and trail_atr is not None and (S.atr() [j] if False else S.atr()[j]) is not None:
                if prof >= trail_start_R*risk:
                    atr_j = S.atr()[j]
                    if trail_mode == "extreme":
                        ref = max_px if d > 0 else min_px
                    else:
                        ref = bj_c
                    ns = ref - d*trail_atr*atr_j
                    if (d > 0 and ns > cur_sl) or (d < 0 and ns < cur_sl):
                        cur_sl = ns
            if econf.get("time_hour") is not None and S.utc[j].hour >= econf["time_hour"]:
                exit_i = min(j+1, S.n-1); exit_p = S.o[exit_i]; reason = "TIME"; break
        if exit_i is None:
            exit_i = end_i; exit_p = S.c[exit_i]; reason = "TIMEOUT"
        sp_exit = (fixed_spread if fixed_spread is not None else S.sp[min(exit_i, S.n-1)]*0.01)
        if d < 0:
            exit_p = exit_p - sp_exit
        gross = (exit_p - entry_p)*d
        lot = 0.1
        comm = 2*COMM*lot
        sw = swap_cost(S.t[fill_i], S.t[min(exit_i, S.n-1)], d, lot)
        net = gross*lot*100 - comm + sw
        risk_usd = risk*lot*100
        # R including realized partials: realized_R is in R units (full-position R weighted by frac)
        exit_R = (exit_p - entry_p)*d / risk * rem_frac
        R = realized_R + exit_R - (comm - sw)/risk_usd if risk_usd > 0 else 0
        out_trades.append(dict(tag=e.get("tag", ""), dir=d, open=S.utc[fill_i], close=S.utc[min(exit_i, S.n-1)],
                               R=R, net=net, reason=reason, entry=entry_p, sl=sl, tp=tp))
        last_exit = exit_i
    res = summarize(out_trades, label, risk_pct)
    res["_trades"] = out_trades
    return res

if __name__ == "__main__":
    M15 = Series(["research/data/xau_M15_2022_2025.csv", "research/data/xau_M15.csv"])
    print("M15 bars", M15.n, M15.t[0], M15.t[-1])
    M5 = Series(["research/data/xau_M5_2019_2026.csv"])
    print("M5 bars", M5.n, M5.t[0], M5.t[-1])
