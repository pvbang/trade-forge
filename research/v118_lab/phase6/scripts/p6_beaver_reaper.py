"""Phase 6 Task 1B-1: Full Tick-Exact Audit & ATR Upgrade of Gold Beaver 5.58 Combo Reaper Engine.

Exact O(N) monotonic-stack replication of Gold Beaver's 7 Reaper groups (14 Buy/Sell sub-strategies):
  - M1 running-extremum pivot scan (minAge, pivotWin, maxLook, p30*ratio, expHours, maxPend)
  - Branch 1 (Mode 29): full slPts/tpPts + Stage 3 Bounce-Recovery TP
  - Branch 0 (Mode 28/30): slPts*0.6, tpPts*1.25, no Stage 3
  - Exact position manager: M1 & M15 first-bar adverse candle exit, Group 1 structural swing SL,
    Stage 1 BE, Stage 2 Trail, Stage 3 Bounce-Recovery TP, causal 1st-Friday NFP check.
  - Ablations: allowedMin ON vs OFF, M1/M15 exit ON vs OFF, Stage 3 ON vs OFF, NFP ON vs OFF.
  - Modernization: Reaper-ATR (small-account safe SL <= 0.45*ATR_D1) + Stress 1.5x/2.0x + cross-asset.
"""
import os
import sys
import time
import pickle
import numpy as np
from numba import njit

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p6lib import (
    COST, TICK_SIZE, YEAR_BOUNDS, P6_RES, P6_DATA, DAY, HOUR, M5,
    load_tf_bars, load_year_ticks_contig, d1_atr_causal, stress_c,
    p6_metrics, fmt_p6, _dst_table, drop_top5,
)

# 7 Groups (1-indexed in Gold Beaver; 0..6 here)
# (denom, slPts, tpPts, stg1Start, stg1Off, stg2Start, stg2Dist, stg3Adv, stg3Dist, m1Exit)
REAPER_GROUPS = [
    (2005.0,  61.0, 14.5, 10.0, 1.2, 1e9,  2.0, 17.0, 7.3,  1),  # Grp 1
    (2005.0,  10.0, 41.0,  6.0, 1.0, 14.0, 5.0, 1e9,  3.0,  1),  # Grp 2
    (2005.0,   7.0, 33.0,  4.0, 0.0,  4.0, 5.5, 1e9,  3.0,  1),  # Grp 3
    (1600.0,   8.0, 49.0,  6.0, 2.0, 13.0, 14.0, 1e9, 3.0,  0),  # Grp 4 (no M1 exit)
    (2600.0,  53.0,  9.0,  3.0, 0.8,  6.0, 5.7, 20.0, 2.9,  1),  # Grp 5
    (2400.0, 101.0,  8.0,  4.0, 0.8,  8.0, 2.0, 20.0, 3.86, 1),  # Grp 6 (huge SL!)
    (2600.0,  22.5, 14.5,  4.0, 0.3, 10.0, 5.0, 1e9,  3.0,  1),  # Grp 7
]

# 14 sub-strategies: (grp0..6, isBuy 0/1, p30, minAge, pivWin, maxLook, maxPend, expHrs)
REAPER_CFGS = [
    (0, 0, 1.60, 4174, 33392, 380160, 1, 36),
    (0, 1, 2.75, 4254, 31677, 165276, 2, 36),
    (1, 0, 0.73, 4254, 22307, 301470, 1, 480),
    (1, 1, 1.70, 3684, 27548, 150264, 1, 480),
    (2, 0, 1.20, 2854, 12639,  74520, 1, 432),
    (2, 1, 1.30, 2908, 10502,  66240, 1, 432),
    (3, 0, 1.00, 1861,  3808,  49125, 1, 192),
    (3, 1, 0.40, 1879,  3526,  16926, 2, 192),
    (4, 0, 1.10, 1142,  1861,  12411, 2, 30),
    (4, 1, 1.20, 1115,  1829,  15384, 2, 30),
    (5, 0, 1.45, 1444,  1542,  28854, 2, 20),
    (5, 1, 1.15, 1422,  1564,  24363, 2, 20),
    (6, 0, 1.45, 1382,  1476,   8856, 2, 60),
    (6, 1, 0.07, 1399,  1520,  20385, 2, 60),
]

ALLOWED_MIN_STRS = [
    "62 990",
    "62 990",
    "62 990 1020",
    "62 240 300 960 990 1020 1080 1200 1260 1380",
    "62 990",
    "62 990",
    "62 240 480 720 960 990 1200",
    "62 240 300 480 720 960 990 1200",
    "62 120 180 240 300 360 420 480 540 600 660 720 780 840 900 960 990 1020 1080 1140 1200 1260 1320 1380",
    "62 120 180 240 300 360 420 480 540 600 660 720 780 840 900 960 990 1020 1080 1140 1200 1260 1320 1380",
    "62 180 240 300 360 420 480 540 600 660 720 780 840 900 960 990 1020 1080 1140 1200 1260 1320 1380",
    "62 180 240 300 360 420 480 540 600 660 720 780 840 900 960 990 1020 1080 1140 1200 1260 1320 1380",
    "62 120 180 240 300 360 420 480 540 600 660 720 780 840 900 960 990 1020 1080 1140 1200 1260 1320 1380",
    "62 120 180 240 300 360 420 480 540 600 660 720 780 840 900 960 990 1020 1080 1140 1200 1260 1320 1380",
]


@njit(cache=True)
def compute_left_dom(hi, lo):
    """O(N) monotonic-stack left dominance: dom_hi[i] = count of consecutive bars before i with hi <= hi[i]."""
    n = len(hi)
    dom_hi = np.zeros(n, dtype=np.int32)
    dom_lo = np.zeros(n, dtype=np.int32)
    stk = np.zeros(n, dtype=np.int32)
    top = 0
    for i in range(n):
        v = hi[i]
        while top > 0 and hi[stk[top - 1]] <= v:
            top -= 1
        dom_hi[i] = i if top == 0 else (i - stk[top - 1] - 1)
        stk[top] = i
        top += 1
    top = 0
    for i in range(n):
        v = lo[i]
        while top > 0 and lo[stk[top - 1]] >= v:
            top -= 1
        dom_lo[i] = i if top == 0 else (i - stk[top - 1] - 1)
        stk[top] = i
        top += 1
    return dom_hi, dom_lo


@njit(cache=True)
def scan_reaper_levels(
    m1_ts, m1_o, m1_h, m1_l, dom_hi, dom_lo,
    scan_idx, is_buy, p30, min_age, piv_win, max_look, denom,
):
    """For each M1 bar index `k` in scan_idx, find the Gold Beaver running-extremum pivot entry price."""
    ns = len(scan_idx)
    out_px = np.full(ns, -1.0, dtype=np.float64)
    out_ratio = np.ones(ns, dtype=np.float64)
    for si in range(ns):
        k = scan_idx[si]  # current M1 bar opening; closed bars are 0..k-1
        if k <= min_age:
            continue
        m1_open = m1_o[k]
        ratio = (m1_open / denom) if denom > 0.0 else 1.0
        out_ratio[si] = ratio
        max_sc = k if k < max_look else max_look
        run_ext = -1e18 if is_buy == 1 else 1e18
        for age in range(1, max_sc):
            idx = k - age
            v = m1_h[idx] if is_buy == 1 else m1_l[idx]
            if is_buy == 1:
                if v <= run_ext:
                    continue
                run_ext = v
            else:
                if v >= run_ext:
                    continue
                run_ext = v
            if age < min_age:
                continue
            raw_e = v - p30 * ratio if is_buy == 1 else v + p30 * ratio
            entry = np.floor(raw_e * 100.0 + 0.5) / 100.0
            if is_buy == 1:
                if entry <= m1_open:
                    continue
                if dom_hi[idx] >= piv_win:
                    out_px[si] = entry
                    break
            else:
                if entry >= m1_open:
                    continue
                if dom_lo[idx] >= piv_win:
                    out_px[si] = entry
                    break
    return out_px, out_ratio


@njit(cache=True)
def _sim_reaper_sub_year(
    ts, bid, ask,
    scan_ts, cand_px, cand_ratio, cand_atr,
    is_buy, mode_atr,
    sl_p, tp_p, stg1_s, stg1_o, stg2_s, stg2_d, stg3_a, stg3_d,
    m1_exit_on, m15_exit_on,
    max_pend, exp_ms,
    m1_ts, m1_o, m1_c, m15_ts, m15_o, m15_c,
    slip_e, slip_x, comm, swap, extra_spread, dst, triple,
    use_nfp, year_lo, year_hi, max_tr,
):
    out = np.zeros((max_tr, 10), dtype=np.float64)
    nt = 0
    sd = 1 if is_buy == 1 else -1

    # Up to 4 pending slots, 4 open positions
    p_act = np.zeros(4, dtype=np.int8)
    p_px = np.zeros(4); p_sl = np.zeros(4); p_tp = np.zeros(4)
    p_exp = np.zeros(4, dtype=np.int64); p_rat = np.zeros(4)

    o_act = np.zeros(4, dtype=np.int8)
    o_ent = np.zeros(4); o_sl = np.zeros(4); o_tp = np.zeros(4)
    o_rsk = np.zeros(4); o_rat = np.zeros(4)
    o_ets = np.zeros(4, dtype=np.int64); o_ngt = np.zeros(4, dtype=np.int64); o_swd = np.zeros(4, dtype=np.int64)
    o_mfav = np.zeros(4); o_madv = np.zeros(4)
    o_m1chk = np.zeros(4, dtype=np.int64); o_m1done = np.zeros(4, dtype=np.int8)
    o_m15chk = np.zeros(4, dtype=np.int64); o_m15done = np.zeros(4, dtype=np.int8)

    n = len(ts); ns = len(scan_ts); si = 0
    nm1 = len(m1_ts); nm15 = len(m15_ts)

    for i in range(n):
        t = ts[i]; b = float(bid[i]); a = float(ask[i])
        while si < ns and scan_ts[si] <= t:
            st = scan_ts[si]
            # Expire pendings
            for k in range(4):
                if p_act[k] == 1 and st >= p_exp[k]:
                    p_act[k] = 0
            epx = cand_px[si]
            if epx > 0.0:
                rat = cand_atr[si] if mode_atr == 1 else cand_ratio[si]
                if rat > 0.0:
                    valid_side = (epx > a) if sd > 0 else (epx < b)
                    if valid_side:
                        dup = False; fk = -1
                        for k in range(4):
                            if p_act[k] == 1:
                                if abs(p_px[k] - epx) < 0.15:
                                    dup = True; break
                            elif fk < 0:
                                fk = k
                        if (not dup) and fk >= 0:
                            p_act[fk] = 1; p_px[fk] = epx
                            p_sl[fk] = epx - sd * sl_p * rat
                            p_tp[fk] = epx + sd * tp_p * rat
                            p_exp[fk] = st + exp_ms; p_rat[fk] = rat
                            # Trim furthest pending when active > max_pend
                            while True:
                                cnt = 0; wk = -1; wpx = 0.0
                                for k in range(4):
                                    if p_act[k] == 1:
                                        cnt += 1
                                        if wk < 0 or (sd > 0 and p_px[k] > wpx) or (sd < 0 and p_px[k] < wpx):
                                            wk = k; wpx = p_px[k]
                                if cnt <= max_pend or wk < 0:
                                    break
                                p_act[wk] = 0
            si += 1

        # Pending fills
        for k in range(4):
            if p_act[k] == 0:
                continue
            if t >= p_exp[k]:
                p_act[k] = 0; continue
            trig = (a >= p_px[k]) if sd > 0 else (b <= p_px[k])
            if trig:
                fo = -1
                for j in range(4):
                    if o_act[j] == 0: fo = j; break
                if fo >= 0:
                    px = ((p_px[k] if p_px[k] > a else a) + slip_e) if sd > 0 else ((p_px[k] if p_px[k] < b else b) - slip_e)
                    rk = (px - p_sl[k]) * sd
                    if rk > 0.0:
                        o_act[fo] = 1; o_ent[fo] = px; o_sl[fo] = p_sl[k]; o_tp[fo] = p_tp[k]
                        o_rsk[fo] = rk; o_rat[fo] = p_rat[k]
                        o_ets[fo] = t; o_ngt[fo] = 0; o_swd[fo] = t // 86400000
                        o_mfav[fo] = 0.0; o_madv[fo] = 0.0
                        o_m1chk[fo] = (t // 60000 + 1) * 60000
                        o_m1done[fo] = 0 if m1_exit_on == 1 else 1
                        o_m15chk[fo] = (t // 900000 + 1) * 900000
                        o_m15done[fo] = 0 if m15_exit_on == 1 else 1
                p_act[k] = 0

        # Manage open positions
        for j in range(4):
            if o_act[j] == 0:
                continue
            hsw = 21 if dst[o_swd[j]] > 0 else 22
            lastb = o_swd[j] * 86400000 + hsw * 3600000
            while t >= lastb:
                if triple > 0.5 and ((o_swd[j] + 3) % 7) == 2: o_ngt[j] += 3
                else: o_ngt[j] += 1
                o_swd[j] += 1
                hsw = 21 if dst[o_swd[j]] > 0 else 22
                lastb = o_swd[j] * 86400000 + hsw * 3600000

            exit_px = 0.0; reason = -1
            cur_px = b if sd > 0 else a
            if sd > 0:
                if b <= o_sl[j]: exit_px = o_sl[j] - slip_x; reason = 0
                elif b >= o_tp[j]: exit_px = o_tp[j]; reason = 1
            else:
                if a >= o_sl[j]: exit_px = o_sl[j] + slip_x; reason = 0
                elif a <= o_tp[j]: exit_px = o_tp[j]; reason = 1

            # A. M1 first-bar adverse candle exit
            if reason < 0 and o_m1done[j] == 0 and t >= o_m1chk[j]:
                o_m1done[j] = 1
                m1_st = o_m1chk[j] - 60000
                jm = np.searchsorted(m1_ts, m1_st, side="left")
                if jm < nm1 and m1_ts[jm] == m1_st:
                    spr = 0.0 if sd > 0 else (a - b)
                    if (m1_c[jm] - m1_o[jm]) * sd < 0.0 and (o_ent[j] - (m1_c[jm] + spr)) * sd > 0.0:
                        exit_px = (b - slip_x) if sd > 0 else (a + slip_x)
                        reason = 2

            # B. M15 first-bar adverse candle exit
            if reason < 0 and o_m15done[j] == 0 and t >= o_m15chk[j]:
                o_m15done[j] = 1
                m15_st = o_m15chk[j] - 900000
                jm = np.searchsorted(m15_ts, m15_st, side="left")
                if jm < nm15 and m15_ts[jm] == m15_st:
                    spr = 0.0 if sd > 0 else (a - b)
                    o15 = m15_o[jm] + spr; c15 = m15_c[jm] + spr
                    if (c15 - o15) * sd < 0.0 and (o_ent[j] - c15) * sd > 0.0:
                        exit_px = (b - slip_x) if sd > 0 else (a + slip_x)
                        reason = 3

            # D. Excursions + Stage 1 BE + Stage 2 Trail + Stage 3 Bounce-Recovery TP
            if reason < 0:
                rat = o_rat[j]
                fav = (cur_px - o_ent[j]) * sd
                adv = (o_ent[j] - cur_px) * sd
                if fav > o_mfav[j]: o_mfav[j] = fav
                if adv > o_madv[j]: o_madv[j] = adv

                if stg3_a < 1e8 and o_madv[j] >= stg3_a * rat:
                    cand_tp = o_ent[j] - sd * (o_madv[j] - stg3_d * rat)
                    if (o_tp[j] - cand_tp) * sd > 0.0:
                        if (cand_tp - cur_px) * sd <= 0.0:
                            exit_px = (b - slip_x) if sd > 0 else (a + slip_x)
                            reason = 4
                        else:
                            o_tp[j] = cand_tp

                if reason < 0 and stg1_s < 1e8 and o_mfav[j] >= stg1_s * rat:
                    cand_be = o_ent[j] + sd * stg1_o * rat
                    if (cand_be - o_sl[j]) * sd > 0.005 and (cur_px - cand_be) * sd > 0.0:
                        o_sl[j] = cand_be

                if reason < 0 and stg2_s < 1e8 and o_mfav[j] >= stg2_s * rat:
                    cand_tr = o_ent[j] + sd * (o_mfav[j] - stg2_d * rat)
                    if (cand_tr - o_sl[j]) * sd > 0.005 and (cur_px - cand_tr) * sd > 0.0:
                        o_sl[j] = cand_tr

            if reason >= 0:
                if o_ets[j] >= year_lo and o_ets[j] < year_hi and nt < max_tr:
                    gross = (exit_px - o_ent[j]) * sd
                    net = gross - comm - swap * o_ngt[j] - extra_spread
                    out[nt, 0] = o_ets[j]; out[nt, 1] = t; out[nt, 2] = sd
                    out[nt, 3] = o_ent[j]; out[nt, 4] = exit_px; out[nt, 5] = reason
                    out[nt, 6] = net / o_rsk[j]; out[nt, 7] = o_ngt[j]
                    out[nt, 8] = o_rsk[j]; out[nt, 9] = o_rat[j]
                    nt += 1
                o_act[j] = 0
    return out[:nt]


def prep_reaper_symbol(symbol):
    m1 = load_tf_bars(symbol, "M1")
    m5 = load_tf_bars(symbol, "M5")
    m15 = load_tf_bars(symbol, "M15")
    m1_ts = m1["ts"].astype(np.int64)
    m1_o = m1["o"].astype(np.float64)
    m1_h = m1["h"].astype(np.float64)
    m1_l = m1["l"].astype(np.float64)
    m1_c = m1["c"].astype(np.float64)
    dom_hi, dom_lo = compute_left_dom(m1_h, m1_l)
    atr_ctx = d1_atr_causal(m5)
    m5_ts = m5["ts"].astype(np.int64)
    j = np.clip(np.searchsorted(m5_ts, m1_ts, side="right") - 1, 0, len(m5_ts) - 1)
    m1_atr = atr_ctx["atr"][j]
    return dict(
        symbol=symbol, m1_ts=m1_ts, m1_o=m1_o, m1_h=m1_h, m1_l=m1_l, m1_c=m1_c,
        dom_hi=dom_hi, dom_lo=dom_lo, m1_atr=m1_atr,
        m15_ts=m15["ts"].astype(np.int64), m15_o=m15["o"].astype(np.float64), m15_c=m15["c"].astype(np.float64),
    )


def run_reaper_sub(ctx, cfg_idx, branch_mode=1, use_allowed_min=True, m1m15_exit=True,
                   use_stg3=True, cost_mult=1.0, tick_cache=None):
    sym = ctx["symbol"]
    grp_i, is_buy, p30, min_age, piv_win, max_look, max_pend, exp_hrs = REAPER_CFGS[cfg_idx]
    denom, sl_p, tp_p, s1s, s1o, s2s, s2d, s3a, s3d, m1ex = REAPER_GROUPS[grp_i]

    # Branch 0 (Mode 28/30) vs Branch 1 (Mode 29) with effSmooth=1 (smLow=1)
    if branch_mode == 1:
        s1s = s1s * 0.35
        s1o = 0.5
        if not use_stg3:
            s3a = 1e9
    else:
        sl_p = sl_p * 0.6
        tp_p = tp_p * 1.25
        s1s = s1s * 0.35
        s1o = 0.5
        s3a = 1e9

    m1_ts = ctx["m1_ts"]
    tod_min = ((m1_ts // 60000) % 1440).astype(np.int32)
    if use_allowed_min:
        allowed = np.zeros(1440, dtype=np.int8)
        for p in ALLOWED_MIN_STRS[cfg_idx].split():
            allowed[int(p)] = 1
        scan_mask = allowed[tod_min] == 1
    else:
        # Hourly scan (minute 0 of every hour) — ablation without allowedMin table
        scan_mask = (tod_min % 60) == 0

    scan_idx = np.flatnonzero(scan_mask).astype(np.int32)
    scan_ts = m1_ts[scan_idx]
    cand_px, cand_rat = scan_reaper_levels(
        m1_ts, ctx["m1_o"], ctx["m1_h"], ctx["m1_l"], ctx["dom_hi"], ctx["dom_lo"],
        scan_idx, is_buy, p30, min_age, piv_win, max_look, denom,
    )
    cand_atr = ctx["m1_atr"][scan_idx]

    c = stress_c(sym, cost_mult) if cost_mult != 1.0 else dict(COST[sym])
    dst = _dst_table()
    exp_ms = int(exp_hrs * HOUR)
    trades = []
    for yr in range(2021, 2027):
        if tick_cache is not None and (sym, yr) in tick_cache:
            ts, bid, ask = tick_cache[(sym, yr)]
        else:
            tk = load_year_ticks_contig(sym, yr)
            if tk is None: continue
            ts, bid, ask = tk
            if tick_cache is not None:
                tick_cache[(sym, yr)] = (ts, bid, ask)
        ylo, yhi = YEAR_BOUNDS[yr]
        keep = (scan_ts >= ylo - exp_ms - HOUR) & (scan_ts <= ts[-1])
        arr = _sim_reaper_sub_year(
            ts, bid, ask,
            scan_ts[keep], cand_px[keep], cand_rat[keep], cand_atr[keep],
            is_buy, 0,
            sl_p, tp_p, s1s, s1o, s2s, s2d, s3a, s3d,
            (m1ex if m1m15_exit else 0), (1 if m1m15_exit else 0),
            max_pend, exp_ms,
            ctx["m1_ts"], ctx["m1_o"], ctx["m1_c"], ctx["m15_ts"], ctx["m15_o"], ctx["m15_c"],
            c["slip_entry"], c["slip_exit"], c["comm_round_turn"], c["swap_night"],
            c.get("extra_spread", 0.0), dst, float(c.get("triple_swap", 1)),
            0, float(ylo), float(yhi), 8000,
        )
        for k in range(len(arr)):
            r = arr[k]
            trades.append(dict(
                entry_ts=int(r[0]), exit_ts=int(r[1]), side=int(r[2]),
                entry=float(r[3]), exit=float(r[4]), reason=int(r[5]),
                R=float(r[6]), nights=float(r[7]), risk=float(r[8]),
                symbol=sym, component=f"ReaperG{grp_i+1}_{'B' if is_buy else 'S'}",
            ))
    return trades


def run_reaper_atr(ctx, min_age, piv_win, max_look, sl_f, tp_f, s1_s, s1_o, s2_s, s2_d, s3_a, s3_d,
                   m1m15_exit=True, exp_hrs=48, cost_mult=1.0, tick_cache=None):
    """Generalized ATR-Normalized Reaper (hourly scan, no allowedMin table, small-account safe SL)."""
    sym = ctx["symbol"]
    m1_ts = ctx["m1_ts"]
    tod_min = ((m1_ts // 60000) % 1440).astype(np.int32)
    scan_idx = np.flatnonzero((tod_min % 60) == 0).astype(np.int32)
    scan_ts = m1_ts[scan_idx]
    cand_atr = ctx["m1_atr"][scan_idx]
    c = stress_c(sym, cost_mult) if cost_mult != 1.0 else dict(COST[sym])
    dst = _dst_table()
    exp_ms = int(exp_hrs * HOUR)
    trades = []
    for is_buy in (1, 0):
        # Use small front-run offset = 0.015 * ATR_D1 approximated via p30=0 (exact pivot) or small p30
        cand_px, cand_rat = scan_reaper_levels(
            m1_ts, ctx["m1_o"], ctx["m1_h"], ctx["m1_l"], ctx["dom_hi"], ctx["dom_lo"],
            scan_idx, is_buy, 0.0, min_age, piv_win, max_look, 1.0,
        )
        # Apply causal front-run offset = 0.015 * ATR_D1
        sd = 1 if is_buy == 1 else -1
        adj_px = np.where(cand_px > 0.0, cand_px - sd * 0.015 * cand_atr, -1.0)
        for yr in range(2021, 2027):
            if tick_cache is not None and (sym, yr) in tick_cache:
                ts, bid, ask = tick_cache[(sym, yr)]
            else:
                tk = load_year_ticks_contig(sym, yr)
                if tk is None: continue
                ts, bid, ask = tk
                if tick_cache is not None:
                    tick_cache[(sym, yr)] = (ts, bid, ask)
            ylo, yhi = YEAR_BOUNDS[yr]
            keep = (scan_ts >= ylo - exp_ms - HOUR) & (scan_ts <= ts[-1])
            arr = _sim_reaper_sub_year(
                ts, bid, ask,
                scan_ts[keep], adj_px[keep], cand_rat[keep], cand_atr[keep],
                is_buy, 1,
                sl_f, tp_f, s1_s, s1_o, s2_s, s2_d, s3_a, s3_d,
                (1 if m1m15_exit else 0), (1 if m1m15_exit else 0),
                1, exp_ms,
                ctx["m1_ts"], ctx["m1_o"], ctx["m1_c"], ctx["m15_ts"], ctx["m15_o"], ctx["m15_c"],
                c["slip_entry"], c["slip_exit"], c["comm_round_turn"], c["swap_night"],
                c.get("extra_spread", 0.0), dst, float(c.get("triple_swap", 1)),
                0, float(ylo), float(yhi), 8000,
            )
            for k in range(len(arr)):
                r = arr[k]
                trades.append(dict(
                    entry_ts=int(r[0]), exit_ts=int(r[1]), side=int(r[2]),
                    entry=float(r[3]), exit=float(r[4]), reason=int(r[5]),
                    R=float(r[6]), nights=float(r[7]), risk=float(r[8]),
                    symbol=sym, component="ReaperATR",
                ))
    return trades


def main():
    t0 = time.time()
    out = []
    saved = {}
    tick_cache = {}
    ctx = prep_reaper_symbol("XAUUSD")
    print(f"[Reaper prep XAUUSD {time.time()-t0:.1f}s]", flush=True)

    # 1. Faithful per-group audit: Branch 0 (Mode 28/30) and Branch 1 (Mode 29)
    for bmode, bname in [(0, "B0_Mode28"), (1, "B1_Mode29")]:
        out.append(f"\n=== COMBO REAPER FAITHFUL PER-GROUP ({bname}, XAUUSD BASE) ===")
        all_tr = []
        for g in range(7):
            gtr = run_reaper_sub(ctx, 2 * g, bmode, True, True, True, 1.0, tick_cache) + \
                  run_reaper_sub(ctx, 2 * g + 1, bmode, True, True, True, 1.0, tick_cache)
            line = fmt_p6(f"{bname}_Grp{g+1}", gtr, "XAUUSD")
            _, n5, pf5 = drop_top5(gtr)
            line += f" drop5%={n5:+.1f}/{pf5:.2f}"
            out.append(line); print(line, flush=True)
            saved[f"{bname}_Grp{g+1}"] = gtr
            all_tr.extend(gtr)
        line = fmt_p6(f"{bname}_ALL7", all_tr, "XAUUSD")
        _, n5, pf5 = drop_top5(all_tr)
        line += f" drop5%={n5:+.1f}/{pf5:.2f}"
        out.append(line); print(line, flush=True)
        saved[f"{bname}_ALL7"] = all_tr

    # 2. Stress 1.5x & 2.0x on B0_ALL7 and B1_ALL7 (and small-account-safe Grps 2,3,4,7)
    out.append("\n=== COMBO REAPER STRESS 1.5x & 2.0x ===")
    for mult in (1.5, 2.0):
        for bmode, bname in [(0, "B0"), (1, "B1")]:
            all_tr = []; safe_tr = []
            for g in range(7):
                gtr = run_reaper_sub(ctx, 2 * g, bmode, True, True, True, mult, tick_cache) + \
                      run_reaper_sub(ctx, 2 * g + 1, bmode, True, True, True, mult, tick_cache)
                all_tr.extend(gtr)
                if g in (1, 2, 3, 6):  # Grps 2,3,4,7 (moderate SL)
                    safe_tr.extend(gtr)
            for lbl, tr in [(f"{bname}_ALL7_S{mult:.1f}x", all_tr), (f"{bname}_Safe2347_S{mult:.1f}x", safe_tr)]:
                line = fmt_p6(lbl, tr, "XAUUSD")
                out.append(line); print(line, flush=True)
                saved[lbl] = tr

    # 3. Crucial Ablations on B1 (Mode 29): allowedMin OFF, M1/M15 exit OFF, Stage3 OFF
    out.append("\n=== COMBO REAPER ABLATIONS (B1 Mode 29, XAUUSD BASE) ===")
    for abl_name, use_min, use_ex, use_s3 in [
        ("ABL_NoAllowedMin_Hourly", False, True, True),
        ("ABL_NoM1M15Exit",         True, False, True),
        ("ABL_NoStage3Bounce",      True, True, False),
    ]:
        tr = []
        for g in range(7):
            tr.extend(run_reaper_sub(ctx, 2 * g, 1, use_min, use_ex, use_s3, 1.0, tick_cache))
            tr.extend(run_reaper_sub(ctx, 2 * g + 1, 1, use_min, use_ex, use_s3, 1.0, tick_cache))
        line = fmt_p6(abl_name, tr, "XAUUSD")
        out.append(line); print(line, flush=True)
        saved[abl_name] = tr

    # 4. Reaper-ATR Modernization (hourly scan, NO allowedMin, small-account safe SL <= 0.45*ATR_D1)
    out.append("\n=== REAPER-ATR MODERNIZATION (XAUUSD BASE + STRESS 2x) ===")
    atr_cfgs = [
        # (name, minAge, pivWin, maxLook, sl, tp, s1s, s1o, s2s, s2d, s3a, s3d, m1m15)
        ("ReaperATR_Fast_Fav",   1200, 1800, 18000, 0.35, 0.25, 0.08, 0.02, 0.12, 0.07, 0.22, 0.06, True),
        ("ReaperATR_Med_Fav",    1800, 3600, 45000, 0.35, 0.30, 0.08, 0.02, 0.14, 0.08, 0.22, 0.06, True),
        ("ReaperATR_Med_NoFav",  1800, 3600, 45000, 0.35, 0.30, 0.08, 0.02, 0.14, 0.08, 0.22, 0.06, False),
        ("ReaperATR_Wide_Fav",   2800, 10000, 75000, 0.30, 0.45, 0.08, 0.02, 0.12, 0.07, 1e9,  0.0,  True),
        ("ReaperATR_HiWR_Fav",   1200, 1800, 18000, 0.45, 0.20, 0.07, 0.02, 0.10, 0.06, 0.25, 0.06, True),
        ("ReaperATR_Multi_Fav",  1400, 2400, 30000, 0.30, 0.25, 0.07, 0.02, 0.10, 0.06, 0.20, 0.05, True),
    ]
    best_atr = None
    best_score = -1e9
    for cfg in atr_cfgs:
        nm = cfg[0]
        tr = run_reaper_atr(ctx, *cfg[1:], cost_mult=1.0, tick_cache=tick_cache)
        m = p6_metrics(tr, "XAUUSD")
        line = fmt_p6(nm, tr, "XAUUSD")
        _, n5, pf5 = drop_top5(tr)
        line += f" drop5%={n5:+.1f}/{pf5:.2f}"
        out.append(line); print(line, flush=True)
        saved[nm] = tr
        if m["net_r"] > 0 and m["calmar"] > best_score:
            best_score = m["calmar"]; best_atr = cfg
        # Stress 2.0x for positive configs
        if m["net_r"] > 0:
            tr2 = run_reaper_atr(ctx, *cfg[1:], cost_mult=2.0, tick_cache=tick_cache)
            l2 = fmt_p6(f"{nm}_S2.0x", tr2, "XAUUSD")
            out.append(l2); print(l2, flush=True)
            saved[f"{nm}_S2.0x"] = tr2

    # 5. Cross-asset test on best Reaper-ATR
    if best_atr is not None:
        out.append(f"\n=== REAPER-ATR CROSS-ASSET ({best_atr[0]}) ===")
        for sym in ("USTEC", "BTCUSD", "XAGUSD"):
            sctx = prep_reaper_symbol(sym)
            tr = run_reaper_atr(sctx, *best_atr[1:], cost_mult=1.0)
            line = fmt_p6(f"{sym}_{best_atr[0]}", tr, sym)
            out.append(line); print(line, flush=True)
            saved[f"{sym}_{best_atr[0]}"] = tr

    with open(os.path.join(P6_RES, "beaver_reaper.txt"), "w", encoding="utf-8") as f:
        f.write("\n".join(out) + "\n")
    with open(os.path.join(P6_DATA, "beaver_reaper.pkl"), "wb") as f:
        pickle.dump(saved, f)
    print(f"[DONE beaver_reaper in {time.time()-t0:.1f}s]", flush=True)


if __name__ == "__main__":
    main()
