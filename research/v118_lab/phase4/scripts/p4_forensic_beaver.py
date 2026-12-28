"""Pillar 1 forensic replica of Gold Beaver 5.58 UBS engine (Mode 38, groups 0-2) on XAUUSD real ticks.

Rules (GoldBeaverStrategy.mqh:2884-3170):
 - H1 (grp 0/1, maxBars 50) and M30 (grp 2, maxBars 100) most-recent unbroken pivot high/low,
   confirming > prev bar, > next 20 older bars, >= all newer bars; only first unbroken pivot; gap >= 20 USD.
 - Pending STOP orders: buy stop at pivot_high - offset (offset 2.0 grp0, 1.0 grp1/2),
   sell stop at pivot_low + offset; SL 3.0, TP 10.0; expiry 738000s (205h); re-price on M5 scan if moved >=0.005.
 - One position per group (scan skips when group has open pos); spread <= 0.30 USD at M5 scan.
 - Management: emergency close at open -/+ 3.0; trail after profit >= 0.8 -> SL = bid -/+ 0.8 (ratchet >0.004).
"""
import os, sys, time
import numpy as np
from numba import njit
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p4lib import L, DAY, HOUR, M5, load_m5, COST, metrics_p4, fmt_p4, drop_top5
from p3lib import resample_m5
from simlib import load_bars, load_ticks, _dst_table

RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")


def pivot_series(ts, hi, lo, maxBars):
    """For every closed bar index t return first unbroken pivot high/low value (or -1) as seen at time of t close."""
    n = len(hi)
    phi = np.full(n, -1.0); plo = np.full(n, -1.0)
    pmax20 = np.full(n, np.inf); pmin20 = np.full(n, -np.inf)
    for i in range(20, n):
        pmax20[i] = hi[i - 20:i].max()
        pmin20[i] = lo[i - 20:i].min()
    cand_hi = np.zeros(n, dtype=bool); cand_lo = np.zeros(n, dtype=bool)
    for i in range(20, n - 1):
        if hi[i] > pmax20[i] + 1e-9:
            cand_hi[i] = True
        if lo[i] < pmin20[i] - 1e-9:
            cand_lo[i] = True
    for t in range(21, n):
        m_new = hi[t]
        best = -1.0
        lo_i = max(t - maxBars + 1, 20)
        for i in range(t - 1, lo_i - 1, -1):
            h = hi[i]
            if cand_hi[i] and h > hi[i + 1] + 1e-9 and h + 1e-9 >= m_new:
                best = h; break
            if h > m_new: m_new = h
        phi[t] = best
        m_new = lo[t]
        best = -1.0
        for i in range(t - 1, lo_i - 1, -1):
            l = lo[i]
            if cand_lo[i] and l < lo[i + 1] - 1e-9 and l - 1e-9 <= m_new:
                best = l; break
            if l < m_new: m_new = l
        plo[t] = best
    return phi, plo


def build_scan_arrays(symbol, tf, maxBars):
    """Return per-M5-bar-start scan arrays: piv_hi_entry, piv_lo_entry (entry prices, -1 invalid), spread_ok."""
    m5 = load_m5(symbol)
    ts5 = m5["ts"].astype(np.int64)
    if tf == "H1":
        try:
            hb = load_bars(symbol, "H1")
            if len(hb["ts"]) < 100:
                raise FileNotFoundError
            hts = hb["ts"].astype(np.int64); hh = hb["h"].astype(float); hl = hb["l"].astype(float)
        except Exception:
            b = resample_m5(m5, 60)
            hts, hh, hl = b["ts"], b["h"].astype(float), b["l"].astype(float)
        T = HOUR
    else:
        try:
            hb = load_bars(symbol, "M30")
            if len(hb["ts"]) < 100:
                raise FileNotFoundError
            hts = hb["ts"].astype(np.int64); hh = hb["h"].astype(float); hl = hb["l"].astype(float)
        except Exception:
            b = resample_m5(m5, 30)
            hts, hh, hl = b["ts"], b["h"].astype(float), b["l"].astype(float)
        T = 30 * 60000
    phi, plo = pivot_series(hts, hh, hl, maxBars)
    # closed-bar index at each M5 bar open time: last HTF bar with ts + T <= ts5
    close_ts = hts + T
    # EA scans on new M5 bucket; evaluate near bar open using bid~m5 open (approx; gap check uses live bid >= pivot-20)
    j = np.searchsorted(close_ts, ts5, side="right") - 1
    bid_ref = m5["o"].astype(float)
    ph = np.where(j >= 0, phi[np.maximum(j, 0)], -1.0)
    pl = np.where(j >= 0, plo[np.maximum(j, 0)], -1.0)
    ph = np.where((ph > 0) & (ph - bid_ref >= 20.0 - 1e-9), ph, -1.0)   # gap high - bid >= 20
    pl = np.where((pl > 0) & (bid_ref - pl >= 20.0 - 1e-9), pl, -1.0)   # gap bid - low >= 20
    sp_ok = m5["avg_spread"].astype(float) <= 0.30 + 1e-9
    return dict(ts=ts5, phi=ph, plo=pl, sp_ok=sp_ok, n_closed=j)


@njit(cache=True)
def _sim_group(ts, bid, ask,
               scan_ts, scan_phi, scan_plo, scan_ok,
               offset, sl_dist, tp_dist, trail_start, trail_dist, expire_ms,
               slip_entry, slip_exit, comm_rt, swap_night, dst, triple_swap):
    n = len(ts); ns = len(scan_ts)
    max_tr = 20000
    out = np.zeros((max_tr, 8), dtype=np.float64)
    nt = 0
    s = 0
    pb = -1.0; ps = -1.0  # pending prices
    pb_ts = 0; ps_ts = 0
    pos = 0  # 0 flat, 1 long, -1 short
    entry = 0.0; sl = 0.0; tp = 0.0; ets = 0; side = 0
    nights = 0
    # swap boundary tracking
    sw_day = -1
    for i in range(n):
        t = ts[i]
        b = bid[i]; a = ask[i]
        # process scans with scan_ts <= t
        while s < ns and scan_ts[s] <= t:
            if pos == 0:
                if scan_ok[s]:
                    ph = scan_phi[s]
                    if ph > 0.0:
                        e = round(ph - offset, 2)
                        if pb < 0.0 or abs(pb - e) >= 0.005:
                            if e > a:   # valid buy stop must be above current Ask
                                pb = e; pb_ts = scan_ts[s]
                            else:
                                pb = -1.0
                    pl = scan_plo[s]
                    if pl > 0.0:
                        e = round(pl + offset, 2)
                        if ps < 0.0 or abs(ps - e) >= 0.005:
                            if e < b:   # valid sell stop must be below current Bid
                                ps = e; ps_ts = scan_ts[s]
                            else:
                                ps = -1.0
            # expire pending (only if not filled; EA expiry check runs even with position open, but harmless)
            if pb > 0.0 and t - pb_ts >= expire_ms: pb = -1.0
            if ps > 0.0 and t - ps_ts >= expire_ms: ps = -1.0
            s += 1
        if pos == 0:
            # fill checks (buy stop: ask >= pb ; sell stop: bid <= ps)
            if pb > 0.0 and a >= pb:
                entry = (pb if pb > a else a) + slip_entry
                pos = 1; side = 1; sl = entry - sl_dist; tp = entry + tp_dist; ets = t
                sw_day = t // 86400000
                nights = 0
                pb = -1.0; ps = -1.0  # filled pending consumed; single position per group
            elif ps > 0.0 and b <= ps:
                entry = (ps if ps < b else b) - slip_entry
                pos = -1; side = -1; sl = entry + sl_dist; tp = entry - tp_dist; ets = t
                sw_day = t // 86400000
                nights = 0
                pb = -1.0; ps = -1.0
        if pos != 0:
            # swap nights across DST rollover boundary (21 UTC summer / 22 UTC winter)
            if sw_day < 0:
                sw_day = t // 86400000
            hsw = 21 if dst[sw_day] > 0 else 22
            lastb = sw_day * 86400000 + hsw * 3600000
            while t >= lastb:
                if triple_swap and ((sw_day + 3) % 7) == 2:
                    nights += 3
                else:
                    nights += 1
                sw_day += 1
                hsw = 21 if dst[sw_day] > 0 else 22
                lastb = sw_day * 86400000 + hsw * 3600000
            if side > 0:
                if b <= sl:  # includes emergency (sl = open-3 at entry)
                    px = sl - slip_exit
                    nt = _record(out, nt, ets, t, 1, entry, px, 0, nights, comm_rt, swap_night, sl_dist)
                    pos = 0; continue
                if b >= tp:
                    px = tp
                    nt = _record(out, nt, ets, t, 1, entry, px, 1, nights, comm_rt, swap_night, sl_dist)
                    pos = 0; continue
                profit = b - entry
                if profit >= trail_start - 1e-9:
                    cand = b - trail_dist
                    if cand > sl + 0.004:
                        sl = cand
            else:
                if a >= sl:
                    px = sl + slip_exit
                    nt = _record(out, nt, ets, t, -1, entry, px, 0, nights, comm_rt, swap_night, sl_dist)
                    pos = 0; continue
                if a <= tp:
                    px = tp
                    nt = _record(out, nt, ets, t, -1, entry, px, 1, nights, comm_rt, swap_night, sl_dist)
                    pos = 0; continue
                profit = entry - a
                if profit >= trail_start - 1e-9:
                    cand = a + trail_dist
                    if cand < sl - 0.004:
                        sl = cand
    return out[:nt]


@njit(cache=True)
def _record(out, nt, ets, xts, side, entry, px, reason, nights, comm_rt, swap_night, risk):
    if nt >= out.shape[0]:
        return nt
    gross = (px - entry) * side
    net = gross - comm_rt - swap_night * nights
    out[nt, 0] = ets; out[nt, 1] = xts; out[nt, 2] = side; out[nt, 3] = entry
    out[nt, 4] = px; out[nt, 5] = reason; out[nt, 6] = net / risk; out[nt, 7] = nights
    return nt + 1


def run_symbol(symbol="XAUUSD", groups=None, cost=None, save_prefix=True):
    c = dict(COST[symbol]); c.update(cost or {})
    dst = _dst_table()
    m5 = load_m5(symbol)
    scans = {"H1": build_scan_arrays(symbol, "H1", 50), "M30": build_scan_arrays(symbol, "M30", 100)}
    # groups: index -> (tf, offset, maxBars)
    gdefs = groups or {0: ("H1", 2.0), 1: ("H1", 1.0), 2: ("M30", 1.0)}
    all_trades = []
    lines = []
    for yr in range(2021, 2027):
        tk = load_ticks(symbol, yr)
        if tk is None: continue
        ts = tk["ts"].astype(np.int64); bid = tk["bid"].astype(np.float64); ask = tk["ask"].astype(np.float64)
        # restrict scans to this year window (+margin) but keep prior scans? use global scan arrays
        for g, (tf, off) in gdefs.items():
            sc = scans[tf]
            t0y, t1y = int(ts[0]), int(ts[-1])
            keep = (sc["ts"] >= t0y - 7380000000) & (sc["ts"] <= t1y)
            arr = _sim_group(ts, bid, ask, sc["ts"][keep], sc["phi"][keep], sc["plo"][keep], sc["sp_ok"][keep],
                             off, 3.0, 10.0, 0.8, 0.8, 738000000.0,
                             c["slip_entry"], c["slip_exit"], c["comm_round_turn"], c["swap_night"], dst, float(c.get("triple_swap", 1)))
            for r in arr:
                ets = int(r[0])
                if ets < ts[0] or ets > ts[-1]:
                    continue
                side = int(r[2])
                all_trades.append(dict(entry_ts=ets, exit_ts=int(r[1]), side=side, entry=float(r[3]), exit=float(r[4]),
                                       reason=int(r[5]), R=float(r[6]), nights=float(r[7]), grp=g, symbol=symbol))
    # dedupe trades appearing in overlapping yearly arrays: each year array includes overlap into next year (7 days)
    seen = set(); ded = []
    for t in all_trades:
        key = (t["grp"], t["entry_ts"], t["side"])
        if key in seen: continue
        seen.add(key); ded.append(t)
    for g in gdefs:
        tr = [t for t in ded if t["grp"] == g]
        lines.append(fmt_p4(f"{symbol} UBS grp{g} ({gdefs[g][0]} off{gdefs[g][1]})", tr))
        lines.append(f"   dropTop5: net={drop_top5(tr)[1]:+.1f}R PF={drop_top5(tr)[2]:.2f}  n={len(tr)}")
    lines.append(fmt_p4(f"{symbol} UBS ALL", ded))
    return ded, lines


def main():
    out = []
    t0 = time.time()
    tr, lines = run_symbol("XAUUSD")
    out += lines
    for mult in (1.5, 2.0):
        base = COST["XAUUSD"]
        c = dict(extra_spread=(mult - 1) * base["stress_spread"],
                 slip_entry=base["slip_entry"] * mult, slip_exit=base["slip_exit"] * mult,
                 comm_round_turn=base["comm_round_turn"] * mult)
        trk, l2 = run_symbol("XAUUSD", cost=c)
        out.append(f"[stress {mult}x] " + fmt_p4("UBS ALL stress", trk))
    out.append(f"elapsed {time.time()-t0:.0f}s")
    txt = "\n".join(out)
    print(txt)
    open(os.path.join(RES, "forensic_beaver_ubs.txt"), "w", encoding="utf-8").write(txt + "\n")


if __name__ == "__main__":
    main()
