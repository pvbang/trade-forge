"""Quick event-driven replicas of Gold Beaver Titan (H1 pivot core) and Hoggy (10-slot H1 pivot
pending orders) on XAUUSD 2021-2026, to check whether they add anything orthogonal to UBS.

Titan: H1 strict pivot (24 newer + 25 older around bar, confirmed 25 bars later), 64-slot table,
breakout trigger at lvl*0.99948 / lvl*1.00061, 2-tick arm, market entry, SL lvl*0.999525-15 /
lvl*1.000525+15, managed target ~0.285%/0.275% of level, M1/M15 favourability exit, 15.05 floor,
profit lock at entry*0.0013 -> SL entry*0.000335. D1 breakout magic+53, news filter and session
filter omitted in this quick replica (noted in log).
Hoggy: 10 source slots, pivot rules (i1 newer strict, i0 older ties allowed), raw level, entry
raw*(1-dir*f0) rounded 2dp, M1-orientated placement (gap 0<gap<=6.75 at i4 boundary/return,
pending i3 hours, cooldown i4 sec), trigger located tick-exact inside the trigger M1 bar, then
tick-exact SL/TP/trailing (f1/f2/f3). Queue overlap across events allowed; per-event scan is a
simplification of the 600-slot state machine (noted in log).
"""
import os, sys, time, pickle
import numpy as np
from numba import njit
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "phase4", "scripts"))
from p4lib import COST, metrics_p4, fmt_p4, drop_top5
from simlib import load_bars, load_ticks, _dst_table
from p3lib import load_m5, resample_m5

RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")
DATA5 = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "data", "phase5")
HOUR = 3600000
M1 = 60000

HOGGY_SLOTS = [
    (1, 0.0006259, 1.9, 15.0, 20, 12, 136, 15, 900, 0.0415),
    (1, 0.0005007, 2.0, 15.0, 20, 18, 127, 20, 300, 0.0332),
    (1, 0.0005665, 2.2, 14.0, 25, 18, 221, 55, 900, 0.0306),
    (1, 0.0004576, 2.2, 21.0, 8, 18, 105, 30, 900, 0.0306),
    (1, 0.0005388, 2.3, 14.0, 20, 18, 135, 60, 900, 0.0300),
    (-1, 0.0006390, 1.8, 16.0, 20, 16, 169, 20, 300, 0.0337),
    (-1, 0.0005158, 2.0, 14.0, 25, 16, 111, 30, 900, 0.0306),
    (-1, 0.0005356, 2.1, 13.0, 10, 12, 260, 15, 900, 0.0425),
    (-1, 0.0006350, 1.8, 16.0, 20, 22, 169, 60, 900, 0.0300),
    (-1, 0.0005158, 2.0, 14.0, 25, 16, 111, 55, 900, 0.0306),
]


def load_h1_xau():
    b = load_bars("XAUUSD", "H1")
    return b["ts"].astype(np.int64), b["h"].astype(np.float64), b["l"].astype(np.float64)


# ---------------------------------------------------------------- Titan
@njit(cache=True)
def _titan_seg_scan(ts, bid, i0, i1, prev0, lvl, trig, d):
    """return (status, found_idx, prev): status 0 not found, 1 invalidated, 2 found"""
    prev = prev0
    for i in range(i0, i1):
        if d > 0:
            if prev > lvl:
                return 1, -1, prev
            if prev < trig and bid[i] >= trig:
                return 2, i, prev
        else:
            if prev < lvl:
                return 1, -1, prev
            if prev > trig and bid[i] <= trig:
                return 2, i, prev
        prev = bid[i]
    return 0, -1, prev


@njit(cache=True)
def _titan_trade(ts, bid, ask, i_entry, d, lvl, m1_ts, m1_o, m15_ts, m15_o,
                 slip_e, slip_x, comm, swap, dst, triple):
    n = len(ts)
    if d > 0:
        entry = ask[i_entry] + slip_e
        sl = lvl * 0.999525 - 15.0
        target = lvl * (1.0 - 0.00045)
        thr = target * 0.0033
    else:
        entry = bid[i_entry] - slip_e
        sl = lvl * 1.000525 + 15.0
        target = lvl * (1.0 + 0.00045)
        thr = target * 0.003201
    risk = abs(entry - sl)
    t0 = ts[i_entry]
    # M1/M15 open of bar containing entry
    jm1 = np.searchsorted(m1_ts, t0, side="right") - 1
    if jm1 < 0: jm1 = 0
    m1_open = m1_o[jm1]
    jm15 = np.searchsorted(m15_ts, t0, side="right") - 1
    if jm15 < 0: jm15 = 0
    m15_open = m15_o[jm15]
    m1_check = (t0 // 60000 + 1) * 60000
    m15_check = (t0 // 900000 + 1) * 900000
    m1_done = False; m15_done = False; lock_done = False
    sw_day = t0 // 86400000; nights = 0
    prev_bid = bid[i_entry - 1] if i_entry > 0 else bid[i_entry]
    prev_ask = ask[i_entry - 1] if i_entry > 0 else ask[i_entry]
    prev_t = ts[i_entry - 1] if i_entry > 0 else t0 - 1
    exit_px = 0.0; reason = -1; exit_ts = 0
    for i in range(i_entry, n):
        t = ts[i]; b = float(bid[i]); a = float(ask[i])
        hsw = 21 if dst[sw_day] > 0 else 22
        lastb = sw_day * 86400000 + hsw * 3600000
        while t >= lastb:
            if triple > 0.5 and ((sw_day + 3) % 7) == 2: nights += 3
            else: nights += 1
            sw_day += 1
            hsw = 21 if dst[sw_day] > 0 else 22
            lastb = sw_day * 86400000 + hsw * 3600000
        # broker SL first
        if d > 0:
            if b <= sl:
                exit_px = sl - slip_x; reason = 0; exit_ts = t; break
        else:
            if a >= sl:
                exit_px = sl + slip_x; reason = 0; exit_ts = t; break
        fav_ok = True
        if (not m1_done) and t >= m1_check:
            m1_done = True
            if d > 0:
                floor_sl = max(sl, entry - 15.05)
            else:
                floor_sl = min(sl, entry + 15.05) if sl > 0.0 else entry + 15.05
            if floor_sl != sl:
                sl = floor_sl
            fav_ok = ((prev_bid - m1_open) * d >= 0.0)
        if fav_ok and (not m15_done) and t >= m15_check:
            m15_done = True
            fav_ok = ((prev_bid - m15_open) * d >= 0.0)
        if not fav_ok:
            exit_px = (b - slip_x) if d > 0 else (a + slip_x)
            reason = 2; exit_ts = t; break
        mkt = b if d > 0 else a
        if (mkt - target) * d >= thr:
            exit_px = (b - slip_x) if d > 0 else (a + slip_x)
            reason = 1; exit_ts = t; break
        if (not lock_done) and prev_t > 0 and (t // 60000) != (prev_t // 60000):
            fav = (prev_bid - entry) if d > 0 else (entry - prev_ask)
            if fav >= entry * 0.0013:
                lock_done = True
                cand = entry * (1.0 + d * 0.000335)
                if d > 0:
                    if cand > sl: sl = cand
                else:
                    if cand < sl: sl = cand
        prev_bid = b; prev_ask = a; prev_t = t
    if reason < 0:
        t = ts[n - 1]; b = float(bid[n - 1]); a = float(ask[n - 1])
        exit_px = (b - slip_x) if d > 0 else (a + slip_x)
        reason = 3; exit_ts = t
    pnl = (exit_px - entry) * d - comm - swap * nights
    return entry, exit_ts, exit_px, reason, nights, risk, pnl


def build_titan_events():
    hts, hh, hl = load_h1_xau()
    n = len(hts)
    ev = []
    for p in range(26, n - 25):
        c = p + 25
        val = hh[p]
        if val > hh[p - 26:p].max() and val > hh[p + 1:p + 25].max():
            ev.append((int(hts[c]), c, p, 1, float(val)))
        val = hl[p]
        if val < hl[p - 26:p].min() and val < hl[p + 1:p + 25].min():
            ev.append((int(hts[c]), c, p, -1, float(val)))
    ev.sort(key=lambda x: (x[0], x[3]))
    # 64-slot deterministic table + lifecycle records
    used = [False] * 64
    lvl = [0.0] * 64; dr = [0] * 64; sp = [0] * 64
    active = []   # dict lvl,dir,p,confirm_idx,end_c
    by_p = {}
    # process confirmations grouped by bar c
    groups = {}
    for e in ev:
        groups.setdefault(e[1], []).append(e)
    for c in sorted(groups):
        # purge aged slots and close records
        for rec in active:
            if c - rec["p"] >= 141 and rec["end_c"] is None:
                rec["end_c"] = c
        # update slot table purge
        for k in range(64):
            if used[k] and c - sp[k] >= 141:
                used[k] = False
        for (_, c2, p, d, v) in groups[c]:
            dup = False
            for k in range(64):
                if used[k] and dr[k] == d and abs(lvl[k] - v) < 1e-6:
                    dup = True; break
            if dup: continue
            dst = -1
            for k in range(64):
                if not used[k]:
                    dst = k; break
            if dst < 0:
                oldest = min((sp[k], k) for k in range(64) if used[k])[1]
                dst = oldest
            used[dst] = True; lvl[dst] = v; dr[dst] = d; sp[dst] = p
            active.append(dict(lvl=v, dir=d, p=p, confirm_c=c, confirm_ts=int(hts[c]), end_c=None))
    for rec in active:
        if rec["end_c"] is None:
            rec["end_ts"] = int(hts[-1] + 7 * 86400000)
        else:
            rec["end_ts"] = int(hts[rec["end_c"]])
        rec["expire_idx"] = rec["p"] + 141
    return hts, active


def _tick_cache():
    return {}


def find_titan_trigger(rec, tc):
    lvl = rec["lvl"]; d = rec["dir"]
    trig = lvl * 0.99948 if d > 0 else lvl * 1.00061
    t0, t1 = rec["confirm_ts"], rec["end_ts"]
    import datetime as dt
    y0 = dt.datetime.fromtimestamp(t0 / 1000, dt.timezone.utc).year
    y1 = dt.datetime.fromtimestamp(t1 / 1000, dt.timezone.utc).year
    prev = None
    for y in range(y0, y1 + 1):
        if y not in tc:
            tk = load_ticks("XAUUSD", y)
            if tk is None: continue
            tc[y] = (np.asarray(tk["ts"], dtype=np.int64), np.asarray(tk["bid"], dtype=np.float32), np.asarray(tk["ask"], dtype=np.float32))
        ts, bid, ask = tc[y]
        i0 = int(np.searchsorted(ts, t0, side="left"))
        i1 = int(np.searchsorted(ts, t1, side="right"))
        if i1 <= i0: continue
        if prev is None:
            prev = float(bid[i0 - 1]) if i0 > 0 else float(bid[i0])
        st, idx, prev = _titan_seg_scan(ts, bid, i0, i1, prev, lvl, trig, d)
        if st == 2:
            return y, int(idx), int(ts[idx])
        if st == 1:
            return None
    return None


def run_titan():
    hts, recs = build_titan_events()
    tc = _tick_cache()
    cand = []
    for rec in recs:
        r = find_titan_trigger(rec, tc)
        if r is not None:
            y, idx, ttr = r
            cand.append((ttr, y, idx, rec))
    cand.sort(key=lambda x: x[0])
    m1 = load_bars("XAUUSD", "M1"); m15 = load_bars("XAUUSD", "M15")
    m1_ts = m1["ts"].astype(np.int64); m1_o = m1["o"].astype(np.float64)
    m15_ts = m15["ts"].astype(np.int64); m15_o = m15["o"].astype(np.float64)
    c = COST["XAUUSD"]; dst = _dst_table()
    trades = []; busy = 0
    for (ttr, y, idx, rec) in cand:
        if ttr <= busy: continue
        ts, bid, ask = tc[y]
        ie = idx + 2
        if ie >= len(ts): continue
        if int(ts[ie]) <= busy: continue
        d = rec["dir"]; lvl = rec["lvl"]
        entry, exit_ts, exit_px, reason, nights, risk, pnl = _titan_trade(
            ts, bid, ask, int(ie), d, lvl, m1_ts, m1_o, m15_ts, m15_o,
            c["slip_entry"], c["slip_exit"], c["comm_round_turn"], c["swap_night"], dst, float(c.get("triple_swap", 1)))
        if risk <= 0: continue
        # trade must belong to entry year for accounting (all events in y)
        trades.append(dict(entry_ts=int(ts[ie]), exit_ts=int(exit_ts), side=int(d), entry=float(entry), exit=float(exit_px),
                           reason=int(reason), R=float(pnl / risk), nights=float(nights), grp=0, symbol="XAUUSD",
                           component="TitanH1"))
        busy = int(exit_ts)
    return trades


# ---------------------------------------------------------------- Hoggy
@njit(cache=True)
def _hoggy_m1_scan(m1_ts, m1_h, m1_l, m1_c, j0, j1, raw, entry, d, i3_ms, i4_ms, expire_ts):
    """Simplified source state0/state1 scan at M1 resolution. Returns trigger M1 bar index or -1."""
    state = 0
    pending_t = 0
    cooldown_until = 0
    prev_bucket = -1
    prev_gap = 0.0
    moved = False
    for j in range(j0, j1):
        t = int(m1_ts[j])
        if t >= expire_ts:
            break
        hi = m1_h[j]; lo = m1_l[j]; cl = m1_c[j]
        bucket = t // i4_ms
        # raw invalidation only while queued state0
        if state == 0:
            if (d > 0 and hi > raw) or (d < 0 and lo < raw):
                return -1
        if state == 1:
            if t - pending_t >= i3_ms:
                state = 0
                cooldown_until = (t // i4_ms + 1) * i4_ms
            else:
                if d > 0:
                    if hi >= entry:
                        return j
                else:
                    if lo <= entry:
                        return j
        if state == 0:
            gap = (entry - cl) * d
            if gap > 6.75:
                moved = True
            allow = (bucket != prev_bucket) or (moved and prev_gap > 6.75 and gap <= 6.75)
            if t >= cooldown_until and gap > 0.0 and gap <= 6.75 and allow:
                state = 1
                pending_t = t
                moved = False
            prev_gap = gap
        prev_bucket = bucket
    return -1


@njit(cache=True)
def _hoggy_trade(ts, bid, ask, i_entry, d, entry, sl, tp, f3, slip_x, comm, swap, dst, triple):
    n = len(ts); t0 = ts[i_entry]
    sw_day = t0 // 86400000; nights = 0
    exit_px = 0.0; reason = -1; exit_ts = 0
    for i in range(i_entry, n):
        t = ts[i]; b = float(bid[i]); a = float(ask[i])
        hsw = 21 if dst[sw_day] > 0 else 22
        lastb = sw_day * 86400000 + hsw * 3600000
        while t >= lastb:
            if triple > 0.5 and ((sw_day + 3) % 7) == 2: nights += 3
            else: nights += 1
            sw_day += 1
            hsw = 21 if dst[sw_day] > 0 else 22
            lastb = sw_day * 86400000 + hsw * 3600000
        if d > 0:
            if b <= sl:
                exit_px = sl - slip_x; reason = 0; exit_ts = t; break
            if b >= tp:
                exit_px = tp; reason = 1; exit_ts = t; break
            move = b - entry
            if move >= 1.0 - 1e-9:
                lock = max(0.5 * move, move - entry * f3 / 100.0)
                cand = entry + lock
                if cand > sl:
                    sl = cand
        else:
            if a >= sl:
                exit_px = sl + slip_x; reason = 0; exit_ts = t; break
            if a <= tp:
                exit_px = tp; reason = 1; exit_ts = t; break
            move = entry - a
            if move >= 1.0 - 1e-9:
                lock = max(0.5 * move, move - entry * f3 / 100.0)
                cand = entry - lock
                if cand < sl:
                    sl = cand
    if reason < 0:
        t = ts[n - 1]; b = float(bid[n - 1]); a = float(ask[n - 1])
        exit_px = (b - slip_x) if d > 0 else (a + slip_x)
        reason = 3; exit_ts = t
    pnl = (exit_px - entry) * d - comm - swap * nights
    return exit_ts, exit_px, reason, nights, pnl


def build_hoggy_triggers():
    hts, hh, hl = load_h1_xau()
    n = len(hts)
    m1 = load_bars("XAUUSD", "M1")
    m1t = m1["ts"].astype(np.int64); m1o = m1["o"].astype(np.float64)
    m1h = m1["h"].astype(np.float64); m1l = m1["l"].astype(np.float64); m1c = m1["c"].astype(np.float64)
    trigs = []
    for si, (d, f0, f1, f2, i0, i1, i2, i3h, i4sec, f3) in enumerate(HOGGY_SLOTS):
        for p in range(i0, n - i1 - 1):
            c = p + i1 + 1
            if c >= n: break
            if d > 0:
                v = hh[p]
                ok = v > hh[p + 1:p + i1 + 1].max() and v >= hh[p - i0:p].max()
            else:
                v = hl[p]
                ok = v < hl[p + 1:p + i1 + 1].min() and v <= hl[p - i0:p].min()
            if not ok: continue
            confirm_ts = int(hts[c])
            exp_idx = p + i2 + 1
            expire_ts = int(hts[exp_idx]) if exp_idx < n else int(hts[-1] + (exp_idx - n + 1) * HOUR)
            raw = float(v)
            entry = round(raw * (1.0 - d * f0), 2)
            j0 = int(np.searchsorted(m1t, confirm_ts, side="left"))
            j1 = int(np.searchsorted(m1t, expire_ts, side="right"))
            if j1 <= j0: continue
            jtr = _hoggy_m1_scan(m1t, m1h, m1l, m1c, j0, j1, raw, entry, d, i3h * HOUR, i4sec * 1000, expire_ts)
            if jtr < 0: continue
            trigs.append((int(m1t[jtr]), si, d, raw, entry, f1, f2, f3, int(si)))
    trigs.sort(key=lambda x: x[0])
    return trigs


def run_hoggy():
    trigs = build_hoggy_triggers()
    # group triggers by year of trigger M1 bar
    import datetime as dt
    by_year = {}
    for tr in trigs:
        y = dt.datetime.fromtimestamp(tr[0] / 1000, dt.timezone.utc).year
        by_year.setdefault(y, []).append(tr)
    c = COST["XAUUSD"]; dst = _dst_table()
    trades = []
    for y in sorted(by_year):
        tk = load_ticks("XAUUSD", y)
        if tk is None: continue
        ts = np.asarray(tk["ts"], dtype=np.int64); bid = np.asarray(tk["bid"], dtype=np.float32); ask = np.asarray(tk["ask"], dtype=np.float32)
        for (m1bar_ts, si, d, raw, entry, f1, f2, f3, _) in by_year[y]:
            i0 = int(np.searchsorted(ts, m1bar_ts, side="left"))
            i1 = int(np.searchsorted(ts, m1bar_ts + M1, side="left"))
            itr = -1
            if i0 < len(ts):
                if d > 0:
                    m = ask[i0:i1]
                    k = np.flatnonzero(m >= entry - 1e-9)
                    if len(k): itr = i0 + int(k[0])
                else:
                    m = bid[i0:i1]
                    k = np.flatnonzero(m <= entry + 1e-9)
                    if len(k): itr = i0 + int(k[0])
            if itr < 0:
                continue
            if d > 0:
                px = (entry if entry > ask[itr] else float(ask[itr])) + c["slip_entry"]
                sl = entry - f1; tp = entry + f2
            else:
                px = (entry if entry < bid[itr] else float(bid[itr])) - c["slip_entry"]
                sl = entry + f1; tp = entry - f2
            ex_ts, ex_px, rsn, nights, pnl = _hoggy_trade(
                ts, bid, ask, itr, d, px, sl, tp, f3, c["slip_exit"], c["comm_round_turn"], c["swap_night"], dst, float(c.get("triple_swap", 1)))
            trades.append(dict(entry_ts=int(ts[itr]), exit_ts=int(ex_ts), side=int(d), entry=float(px), exit=float(ex_px),
                               reason=int(rsn), R=float(pnl / f1), nights=float(nights), grp=int(si), symbol="XAUUSD",
                               component="HoggySlot%d" % si))
    return trades


def summarize(name, tr):
    m = metrics_p4(tr)
    R = np.array([t["R"] for t in tr]) if tr else np.zeros(0)
    pf = R[R > 0].sum() / max(-R[R <= 0].sum(), 1e-9) if len(R) else 0.0
    net = R.sum()
    yrs = " ".join(f"{y}:{m['years'].get(y,{}).get('net_r',0.0):+.0f}" for y in range(2021, 2027))
    line = (f"{name:18s} n={len(tr):4d} net={net:+7.1f} PF={pf:.2f} Ann6={net/6:+.1f} DD={m['maxdd_r']:.1f} "
            f"Cal={net/6/max(m['maxdd_r'],1e-9):.2f} tpd={len(tr)/2191.5:.2f} PosM={m['pos_months_pct']:.0f}% | {yrs}")
    return line, m


def main():
    t0 = time.time()
    out = []
    tr_t = run_titan()
    print("titan done", len(tr_t), time.time() - t0, flush=True)
    tr_h = run_hoggy()
    print("hoggy done", len(tr_h), time.time() - t0, flush=True)
    for name, tr in [("TitanH1", tr_t), ("HoggyAll", tr_h)]:
        line, m = summarize(name, tr)
        k5, n5, pf5 = drop_top5(tr)
        out.append(line + f" drop5={n5:+.1f} PF={pf5:.2f}")
    for si in range(10):
        sub = [t for t in tr_h if t["grp"] == si]
        line, m = summarize(f"HoggySlot{si}", sub)
        out.append(line)
    # combined Titan+Hoggy and correlation of monthly R with UBS fixed/ATR-gated if available
    comb = tr_t + tr_h
    line, _ = summarize("Titan+Hoggy", comb)
    out.append(line)
    txt = "\n".join(out)
    print(txt)
    open(os.path.join(RES, "beaver_titan_hoggy.txt"), "w", encoding="utf-8").write(txt + "\n")
    with open(os.path.join(DATA5, "titan_hoggy_trades.pkl"), "wb") as f:
        pickle.dump(dict(TitanH1=tr_t, HoggyAll=tr_h), f)


if __name__ == "__main__":
    main()
