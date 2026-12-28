"""Phase 6 Task 2: Unlocking UBS-ATR v2 (fixing Jul/Aug/Oct drought) & Full Titan (H1 + D1 + ATR + Multi).

Part A (UBS-ATR v2):
  - Reproduces Phase 5 UBS-ATR baseline (sl=0.25, tp=0.20, trail=0.06, gap=0.50, gate ATR_D1 >= med250)
    and diagnoses exact 2021-2026 monthly trade counts.
  - Tests causal drought-free replacements:
      A1. Shorter causal medians (med40, med60, med90, med120) x ratios (0.75..1.00)
      A2. Causal quantiles (p25, p35, p40 of trailing 120d ATR_D1)
      A3. Soft Risk Scaling (NO hard shutoff: w=1.0 if vol_ratio>=0.95 else 0.5/0.65, plus physical ATR/spread>=100)
      A4. Adaptive gap (0.25..0.50), GoldBeaver 60d daily-range trail scale, and M1/M15 Favourability Exit
  - Stress 1.5x & 2.0x, drop5%, IS/VAL/OOS, cross-asset (USTEC, BTCUSD, XAGUSD).

Part B (Titan Full):
  - B1. Faithful Titan H1 (base+54): 64-slot H1 24/26 pivot, front-run 0.99948/1.00061, 2-tick arm,
        SL $15, M1/M15 favourability exit + $15.05 floor, TP ~0.285%/0.275%, minute lock 0.13%->0.0335%,
        Friday 22:57 close; tested pure AND with causal 1st-Friday NFP (zero 2025-27 asymmetry).
  - B2. Faithful Titan D1 (base+53): prev D1 H/L +- $0.98, 5s & 30s mid-price momentum filter,
        SL $4, TP $51, trail $1.0 -> $0.8.
  - B3. Titan H1 ATR-Normalized (Titan-ATR): SL/TP/front-run/BE scaled by ATR_D1 + M1/M15 ablation.
  - B4. Titan Multi-Window (Titan-Multi): combining non-overlapping H1/M30 pivot horizons (higher tpd).
  - B5. Titan D1 ATR-Normalized + 5s/30s momentum filter.
  - Stress 1.5x & 2.0x + cross-asset (USTEC, BTCUSD, XAGUSD).
"""
import os
import sys
import time
import pickle
import datetime as dt
import numpy as np
from numba import njit, prange

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p6lib import (
    COST, TICK_SIZE, YEAR_BOUNDS, P6_RES, P6_DATA, DAY, HOUR, M5,
    load_tf_bars, load_year_ticks_contig, d1_atr_causal, stress_c,
    p6_metrics, fmt_p6, _dst_table, drop_top5, is_first_friday_utc,
)
import p4_forensic_beaver as B

OFF_FRAC = (2.0 / 90.0, 1.0 / 90.0, 1.0 / 90.0)


@njit(cache=True)
def _roundtick(x, tick):
    return np.floor(x / tick + 0.5) * tick


@njit(cache=True)
def _sim_ubs_v2_year(
    ts, bid, ask,
    s1_ts, s1_phi, s1_plo, s1_atr, s1_ref, s1_dscale,
    s2_ts, s2_phi, s2_plo, s2_atr, s2_ref, s2_dscale,
    sl_f, tp_f, trs_f, trd_f, gap_f, off0, off1, off2,
    min_ratio, soft_lo_w, soft_thr, min_asr, use_dscale, use_m15_fav,
    m15_ts, m15_o,
    expire_ms, slip_e, slip_x, comm, swap, extra_spread, dst, triple, tick,
    year_lo, year_hi, max_tr,
):
    """UBS-ATR v2 simulator supporting hard gate, soft risk scaling, daily trail scale, and M15 favourability exit."""
    out = np.zeros((max_tr, 12), dtype=np.float64)
    nt = 0
    pb = np.full(3, -1.0); ps = np.full(3, -1.0)
    pb_ts = np.zeros(3, dtype=np.int64); ps_ts = np.zeros(3, dtype=np.int64)
    pb_atr = np.zeros(3); ps_atr = np.zeros(3)
    pb_w = np.ones(3); ps_w = np.ones(3)
    pb_ds = np.ones(3); ps_ds = np.ones(3)

    pos = np.zeros(3, dtype=np.int64)
    entry = np.zeros(3); sl = np.zeros(3); tp = np.zeros(3)
    tstart = np.zeros(3); tdist = np.zeros(3); risk = np.zeros(3); w_pos = np.ones(3)
    atr_fill = np.zeros(3)
    ets_g = np.zeros(3, dtype=np.int64)
    nights = np.zeros(3, dtype=np.int64); sw_day = np.zeros(3, dtype=np.int64)
    m15_chk = np.zeros(3, dtype=np.int64); m15_op = np.zeros(3); m15_dn = np.zeros(3, dtype=np.int8)

    n = len(ts); n1 = len(s1_ts); n2 = len(s2_ts); nm15 = len(m15_ts)
    s1 = 0; s2 = 0
    prev_b = float(bid[0]) if n > 0 else 0.0
    for i in range(n):
        t = ts[i]; b = float(bid[i]); a = float(ask[i])
        while s1 < n1 and s1_ts[s1] <= t:
            st = s1_ts[s1]; at = s1_atr[s1]; rf = s1_ref[s1]; ds = s1_dscale[s1]
            for g in range(2):
                if pos[g] == 0:
                    ok = at > 0.0
                    if ok and min_asr > 0.0 and (a - b) > 1e-12 and (at / (a - b)) < min_asr:
                        ok = False
                    rat = (at / rf) if rf > 0.0 else 1.0
                    w = 1.0
                    if soft_lo_w > 0.0:
                        if rat < soft_thr:
                            w = soft_lo_w
                    else:
                        if min_ratio > 0.0 and rat < min_ratio:
                            ok = False
                    if ok:
                        off = off0 if g == 0 else off1
                        ph = s1_phi[s1]
                        if ph > 0.0 and ph - b >= gap_f * at:
                            e = _roundtick(ph - off * at, tick)
                            if pb[g] < 0.0 or abs(pb[g] - e) >= 0.5 * tick:
                                if e > a:
                                    pb[g] = e; pb_ts[g] = st; pb_atr[g] = at; pb_w[g] = w; pb_ds[g] = ds
                                else:
                                    pb[g] = -1.0
                        pl = s1_plo[s1]
                        if pl > 0.0 and b - pl >= gap_f * at:
                            e = _roundtick(pl + off * at, tick)
                            if ps[g] < 0.0 or abs(ps[g] - e) >= 0.5 * tick:
                                if e < b:
                                    ps[g] = e; ps_ts[g] = st; ps_atr[g] = at; ps_w[g] = w; ps_ds[g] = ds
                                else:
                                    ps[g] = -1.0
                if pb[g] > 0.0 and st - pb_ts[g] >= expire_ms: pb[g] = -1.0
                if ps[g] > 0.0 and st - ps_ts[g] >= expire_ms: ps[g] = -1.0
            s1 += 1

        while s2 < n2 and s2_ts[s2] <= t:
            st = s2_ts[s2]; at = s2_atr[s2]; rf = s2_ref[s2]; ds = s2_dscale[s2]; g = 2
            if pos[g] == 0:
                ok = at > 0.0
                if ok and min_asr > 0.0 and (a - b) > 1e-12 and (at / (a - b)) < min_asr:
                    ok = False
                rat = (at / rf) if rf > 0.0 else 1.0
                w = 1.0
                if soft_lo_w > 0.0:
                    if rat < soft_thr:
                        w = soft_lo_w
                else:
                    if min_ratio > 0.0 and rat < min_ratio:
                        ok = False
                if ok:
                    ph = s2_phi[s2]
                    if ph > 0.0 and ph - b >= gap_f * at:
                        e = _roundtick(ph - off2 * at, tick)
                        if pb[g] < 0.0 or abs(pb[g] - e) >= 0.5 * tick:
                            if e > a:
                                pb[g] = e; pb_ts[g] = st; pb_atr[g] = at; pb_w[g] = w; pb_ds[g] = ds
                            else:
                                pb[g] = -1.0
                    pl = s2_plo[s2]
                    if pl > 0.0 and b - pl >= gap_f * at:
                        e = _roundtick(pl + off2 * at, tick)
                        if ps[g] < 0.0 or abs(ps[g] - e) >= 0.5 * tick:
                            if e < b:
                                ps[g] = e; ps_ts[g] = st; ps_atr[g] = at; ps_w[g] = w; ps_ds[g] = ds
                            else:
                                ps[g] = -1.0
            if pb[g] > 0.0 and st - pb_ts[g] >= expire_ms: pb[g] = -1.0
            if ps[g] > 0.0 and st - ps_ts[g] >= expire_ms: ps[g] = -1.0
            s2 += 1

        for g in range(3):
            if pos[g] == 0:
                if pb[g] > 0.0 and a >= pb[g]:
                    px = (pb[g] if pb[g] > a else a) + slip_e
                    atf = pb_atr[g]; ds = pb_ds[g] if (use_dscale == 1 and g != 2) else 1.0
                    entry[g] = px; pos[g] = 1; risk[g] = sl_f * atf
                    sl[g] = px - risk[g]; tp[g] = px + tp_f * atf
                    tstart[g] = trs_f * atf; tdist[g] = trd_f * atf * ds
                    w_pos[g] = pb_w[g]; atr_fill[g] = atf
                    ets_g[g] = t; nights[g] = 0; sw_day[g] = t // 86400000
                    m15_chk[g] = (t // 900000 + 1) * 900000
                    m15_dn[g] = 0 if use_m15_fav == 1 else 1
                    if use_m15_fav == 1 and nm15 > 0:
                        jm = np.searchsorted(m15_ts, t, side="right") - 1
                        m15_op[g] = m15_o[jm] if jm >= 0 else b
                    pb[g] = -1.0; ps[g] = -1.0
                elif ps[g] > 0.0 and b <= ps[g]:
                    px = (ps[g] if ps[g] < b else b) - slip_e
                    atf = ps_atr[g]; ds = ps_ds[g] if (use_dscale == 1 and g != 2) else 1.0
                    entry[g] = px; pos[g] = -1; risk[g] = sl_f * atf
                    sl[g] = px + risk[g]; tp[g] = px - tp_f * atf
                    tstart[g] = trs_f * atf; tdist[g] = trd_f * atf * ds
                    w_pos[g] = ps_w[g]; atr_fill[g] = atf
                    ets_g[g] = t; nights[g] = 0; sw_day[g] = t // 86400000
                    m15_chk[g] = (t // 900000 + 1) * 900000
                    m15_dn[g] = 0 if use_m15_fav == 1 else 1
                    if use_m15_fav == 1 and nm15 > 0:
                        jm = np.searchsorted(m15_ts, t, side="right") - 1
                        m15_op[g] = m15_o[jm] if jm >= 0 else b
                    pb[g] = -1.0; ps[g] = -1.0
            if pos[g] != 0:
                sd = pos[g]
                hsw = 21 if dst[sw_day[g]] > 0 else 22
                lastb = sw_day[g] * 86400000 + hsw * 3600000
                while t >= lastb:
                    if triple > 0.5 and ((sw_day[g] + 3) % 7) == 2: nights[g] += 3
                    else: nights[g] += 1
                    sw_day[g] += 1
                    hsw = 21 if dst[sw_day[g]] > 0 else 22
                    lastb = sw_day[g] * 86400000 + hsw * 3600000
                exit_px = 0.0; reason = -1
                if sd > 0:
                    if b <= sl[g]: exit_px = sl[g] - slip_x; reason = 0
                    elif b >= tp[g]: exit_px = tp[g]; reason = 1
                else:
                    if a >= sl[g]: exit_px = sl[g] + slip_x; reason = 0
                    elif a <= tp[g]: exit_px = tp[g]; reason = 1
                if reason < 0 and m15_dn[g] == 0 and t >= m15_chk[g]:
                    m15_dn[g] = 1
                    if (prev_b - m15_op[g]) * sd < 0.0:
                        exit_px = (b - slip_x) if sd > 0 else (a + slip_x)
                        reason = 2
                if reason < 0:
                    if sd > 0:
                        if b - entry[g] >= tstart[g] - 1e-9:
                            cand = b - tdist[g]
                            if cand > sl[g] + 0.4 * tick: sl[g] = cand
                    else:
                        if entry[g] - a >= tstart[g] - 1e-9:
                            cand = a + tdist[g]
                            if cand < sl[g] - 0.4 * tick: sl[g] = cand
                if reason >= 0:
                    if ets_g[g] >= year_lo and ets_g[g] < year_hi and nt < max_tr:
                        gross = (exit_px - entry[g]) * sd
                        net = gross - comm - swap * nights[g] - extra_spread
                        out[nt, 0] = ets_g[g]; out[nt, 1] = t; out[nt, 2] = sd
                        out[nt, 3] = entry[g]; out[nt, 4] = exit_px; out[nt, 5] = reason
                        out[nt, 6] = (net / risk[g]) * w_pos[g]; out[nt, 7] = nights[g]
                        out[nt, 8] = risk[g]; out[nt, 9] = g; out[nt, 10] = w_pos[g]; out[nt, 11] = atr_fill[g]
                        nt += 1
                    pos[g] = 0
        prev_b = b
    return out[:nt]


def prep_ubs_symbol(symbol):
    m5 = load_tf_bars(symbol, "M5")
    m15 = load_tf_bars(symbol, "M15")
    h1 = load_tf_bars(symbol, "H1")
    m30 = load_tf_bars(symbol, "M30")
    ts5 = m5["ts"].astype(np.int64)
    atr_ctx = d1_atr_causal(m5)

    phi1, plo1 = B.pivot_series(h1["ts"].astype(np.int64), h1["h"].astype(np.float64), h1["l"].astype(np.float64), 50)
    j1 = np.searchsorted(h1["ts"].astype(np.int64) + HOUR, ts5, side="right") - 1
    ph1 = np.where(j1 >= 0, phi1[np.maximum(j1, 0)], -1.0)
    pl1 = np.where(j1 >= 0, plo1[np.maximum(j1, 0)], -1.0)

    phi2, plo2 = B.pivot_series(m30["ts"].astype(np.int64), m30["h"].astype(np.float64), m30["l"].astype(np.float64), 100)
    j2 = np.searchsorted(m30["ts"].astype(np.int64) + 30 * 60000, ts5, side="right") - 1
    ph2 = np.where(j2 >= 0, phi2[np.maximum(j2, 0)], -1.0)
    pl2 = np.where(j2 >= 0, plo2[np.maximum(j2, 0)], -1.0)

    return dict(
        symbol=symbol, ts5=ts5, ph1=ph1, pl1=pl1, ph2=ph2, pl2=pl2,
        atr_ctx=atr_ctx, m15_ts=m15["ts"].astype(np.int64), m15_o=m15["o"].astype(np.float64),
    )


def run_ubs_v2(ctx, ref_key="med250", sl_f=0.25, tp_f=0.20, tr_f=0.06, gap_f=0.50,
               min_ratio=1.0, soft_lo_w=0.0, soft_thr=0.95, min_asr=0.0,
               use_dscale=0, use_m15_fav=0, cost_mult=1.0, tick_cache=None):
    sym = ctx["symbol"]
    ac = ctx["atr_ctx"]
    if ref_key.startswith("med"):
        ref = ac["meds"][int(ref_key[3:])]
    else:
        ref = ac[ref_key]
    atr = ac["atr"]; ds = ac["day_scale"]
    c = stress_c(sym, cost_mult) if cost_mult != 1.0 else dict(COST[sym])
    tick = TICK_SIZE[sym]; dst = _dst_table()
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
        keep = (ctx["ts5"] >= ylo - 738000000 - 600000) & (ctx["ts5"] <= ts[-1])
        arr = _sim_ubs_v2_year(
            ts, bid, ask,
            ctx["ts5"][keep], ctx["ph1"][keep], ctx["pl1"][keep], atr[keep], ref[keep], ds[keep],
            ctx["ts5"][keep], ctx["ph2"][keep], ctx["pl2"][keep], atr[keep], ref[keep], ds[keep],
            sl_f, tp_f, tr_f, tr_f, gap_f, OFF_FRAC[0], OFF_FRAC[1], OFF_FRAC[2],
            min_ratio, soft_lo_w, soft_thr, min_asr, use_dscale, use_m15_fav,
            ctx["m15_ts"], ctx["m15_o"],
            738000000.0, c["slip_entry"], c["slip_exit"], c["comm_round_turn"], c["swap_night"],
            c.get("extra_spread", 0.0), dst, float(c.get("triple_swap", 1)), float(tick),
            float(ylo), float(yhi), 12000,
        )
        for k in range(len(arr)):
            r = arr[k]
            trades.append(dict(
                entry_ts=int(r[0]), exit_ts=int(r[1]), side=int(r[2]),
                entry=float(r[3]), exit=float(r[4]), reason=int(r[5]),
                R=float(r[6]), nights=float(r[7]), risk=float(r[8]),
                grp=int(r[9]), weight=float(r[10]), atr=float(r[11]),
                symbol=sym, component="UBS_ATR_v2",
            ))
    return trades


# ==============================================================================
# PART B: FULL TITAN (H1 + D1 + ATR-NORMALIZED + MULTI-WINDOW)
# ==============================================================================
@njit(cache=True)
def _titan_h1_sim_year(
    ts, bid, ask,
    ev_ts, ev_lvl, ev_dir, ev_exp, ev_atr,
    mode_atr, sl_val, tp_val, fr_val, lock_arm, lock_off,
    use_m1_fav, use_m15_fav, use_fri_close,
    m1_ts, m1_o, m15_ts, m15_o,
    slip_e, slip_x, comm, swap, extra_spread, dst, triple,
    year_lo, year_hi, max_tr,
):
    """Exact tick-level 64-slot Titan H1 simulator (faithful or ATR-normalized)."""
    out = np.zeros((max_tr, 10), dtype=np.float64)
    nt = 0
    s_used = np.zeros(64, dtype=np.int8)
    s_lvl = np.zeros(64); s_dir = np.zeros(64, dtype=np.int8)
    s_exp = np.zeros(64, dtype=np.int64); s_atr = np.zeros(64); s_trig_t = np.zeros(64, dtype=np.int64)

    arm_cnt = 0; arm_dir = 0; arm_lvl = 0.0; arm_trig = 0.0; arm_atr = 0.0
    pos_act = 0; pos_dir = 0; pos_ent = 0.0; pos_sl = 0.0; pos_tgt = 0.0; pos_thr = 0.0
    pos_rsk = 0.0; pos_atr = 0.0; pos_ets = np.int64(0); pos_ngt = np.int64(0); pos_swd = np.int64(0)
    m1_chk = np.int64(0); m15_chk = np.int64(0); m1_op = 0.0; m15_op = 0.0
    m1_dn = 0; m15_dn = 0; lck_dn = 0

    n = len(ts); ne = len(ev_ts); ei = 0
    nm1 = len(m1_ts); nm15 = len(m15_ts)
    prev_b = float(bid[0]) if n > 0 else 0.0
    prev_a = float(ask[0]) if n > 0 else 0.0
    prev_t = ts[0] if n > 0 else np.int64(0)

    for i in range(n):
        t = ts[i]; b = float(bid[i]); a = float(ask[i])
        while ei < ne and ev_ts[ei] <= t:
            # Purge expired slots & insert new pivot
            lvl = ev_lvl[ei]; dr = ev_dir[ei]; expt = ev_exp[ei]; at = ev_atr[ei]
            dup = False; dst_s = -1; old_e = np.int64(9223372036854775807); old_s = 0
            for k in range(64):
                if s_used[k] == 1 and t >= s_exp[k]:
                    s_used[k] = 0
                if s_used[k] == 1:
                    if s_dir[k] == dr and abs(s_lvl[k] - lvl) < 1e-6:
                        dup = True
                    if s_exp[k] < old_e:
                        old_e = s_exp[k]; old_s = k
                elif dst_s < 0:
                    dst_s = k
            if not dup:
                if dst_s < 0: dst_s = old_s
                s_used[dst_s] = 1; s_lvl[dst_s] = lvl; s_dir[dst_s] = dr
                s_exp[dst_s] = expt; s_atr[dst_s] = at; s_trig_t[dst_s] = 0
            ei += 1

        # 2-tick arm countdown execution
        if arm_cnt > 0:
            arm_cnt -= 1
            if arm_cnt == 0 and pos_act == 0:
                dr = arm_dir; at = arm_atr
                if dr > 0:
                    ent = a + slip_e
                    sl = (arm_lvl * 0.999525 - sl_val) if mode_atr == 0 else (ent - sl_val * at)
                    tgt = (arm_lvl * (1.0 - 0.00045)) if mode_atr == 0 else ent
                    thr = (tgt * tp_val) if mode_atr == 0 else (tp_val * at)
                else:
                    ent = b - slip_e
                    sl = (arm_trig + sl_val) if mode_atr == 0 else (ent + sl_val * at)
                    tgt = (arm_lvl * (1.0 + 0.00045)) if mode_atr == 0 else ent
                    thr = (tgt * (tp_val * 0.97)) if mode_atr == 0 else (tp_val * at)
                rk = (ent - sl) * dr
                if rk > 0.0:
                    pos_act = 1; pos_dir = dr; pos_ent = ent; pos_sl = sl
                    pos_tgt = tgt; pos_thr = thr; pos_rsk = rk; pos_atr = at
                    pos_ets = t; pos_ngt = 0; pos_swd = t // 86400000
                    m1_chk = (t // 60000 + 1) * 60000
                    m15_chk = (t // 900000 + 1) * 900000
                    jm1 = np.searchsorted(m1_ts, t, side="right") - 1
                    m1_op = m1_o[jm1] if (jm1 >= 0 and jm1 < nm1) else b
                    jm15 = np.searchsorted(m15_ts, t, side="right") - 1
                    m15_op = m15_o[jm15] if (jm15 >= 0 and jm15 < nm15) else b
                    m1_dn = 0 if use_m1_fav == 1 else 1
                    m15_dn = 0 if use_m15_fav == 1 else 1
                    lck_dn = 0

        # Manage open position
        if pos_act == 1:
            dr = pos_dir
            hsw = 21 if dst[pos_swd] > 0 else 22
            lastb = pos_swd * 86400000 + hsw * 3600000
            while t >= lastb:
                if triple > 0.5 and ((pos_swd + 3) % 7) == 2: pos_ngt += 3
                else: pos_ngt += 1
                pos_swd += 1
                hsw = 21 if dst[pos_swd] > 0 else 22
                lastb = pos_swd * 86400000 + hsw * 3600000

            exit_px = 0.0; reason = -1
            if dr > 0:
                if b <= pos_sl: exit_px = pos_sl - slip_x; reason = 0
            else:
                if a >= pos_sl: exit_px = pos_sl + slip_x; reason = 0

            if reason < 0:
                fav_ok = True
                if m1_dn == 0 and t >= m1_chk:
                    m1_dn = 1
                    if mode_atr == 0:
                        fl = max(pos_sl, pos_ent - 15.05) if dr > 0 else min(pos_sl, pos_ent + 15.05)
                        pos_sl = fl
                    fav_ok = ((prev_b - m1_op) * dr >= 0.0)
                if fav_ok and m15_dn == 0 and t >= m15_chk:
                    m15_dn = 1
                    fav_ok = ((prev_b - m15_op) * dr >= 0.0)
                if not fav_ok:
                    exit_px = (b - slip_x) if dr > 0 else (a + slip_x)
                    reason = 2

            if reason < 0:
                mkt = b if dr > 0 else a
                if (mkt - pos_tgt) * dr >= pos_thr:
                    exit_px = (b - slip_x) if dr > 0 else (a + slip_x)
                    reason = 1

            # Friday late close (22:57 UTC)
            if reason < 0 and use_fri_close == 1:
                day_i = t // 86400000
                dow = (day_i + 3) % 7  # 4 = Friday
                tod_s = (t // 1000) % 86400
                if dow == 4 and tod_s > 82619:
                    exit_px = (b - slip_x) if dr > 0 else (a + slip_x)
                    reason = 3

            # Minute-bar profit lock
            if reason < 0 and lck_dn == 0 and lock_arm > 0.0 and (t // 60000) != (prev_t // 60000):
                fav = (prev_b - pos_ent) if dr > 0 else (pos_ent - prev_a)
                arm_d = (pos_ent * lock_arm) if mode_atr == 0 else (lock_arm * pos_atr)
                if fav >= arm_d:
                    lck_dn = 1
                    off_d = (pos_ent * lock_off) if mode_atr == 0 else (lock_off * pos_atr)
                    cand = pos_ent + dr * off_d
                    if (dr > 0 and cand > pos_sl and cand < b) or (dr < 0 and cand < pos_sl and cand > a):
                        pos_sl = cand

            if reason >= 0:
                if pos_ets >= year_lo and pos_ets < year_hi and nt < max_tr:
                    gross = (exit_px - pos_ent) * dr
                    net = gross - comm - swap * pos_ngt - extra_spread
                    out[nt, 0] = pos_ets; out[nt, 1] = t; out[nt, 2] = dr
                    out[nt, 3] = pos_ent; out[nt, 4] = exit_px; out[nt, 5] = reason
                    out[nt, 6] = net / pos_rsk; out[nt, 7] = pos_ngt
                    out[nt, 8] = pos_rsk; out[nt, 9] = pos_atr
                    nt += 1
                pos_act = 0

        # Scan 64 slots on every tick (exact Gold Beaver bid/prevBid trigger)
        if i > 0:
            for k in range(64):
                if s_used[k] == 0:
                    continue
                if t >= s_exp[k]:
                    s_used[k] = 0; continue
                lvl = s_lvl[k]; dr = s_dir[k]; at = s_atr[k]
                if dr > 0:
                    if prev_b > lvl:
                        s_used[k] = 0; continue
                    trig = (lvl * (1.0 - fr_val)) if mode_atr == 0 else (lvl - fr_val * at)
                    if b >= trig and prev_b < trig and arm_cnt <= 0 and pos_act == 0 and (t - s_trig_t[k]) >= 60000:
                        s_trig_t[k] = t; arm_cnt = 2; arm_dir = 1; arm_lvl = lvl; arm_trig = trig; arm_atr = at
                else:
                    if prev_b < lvl:
                        s_used[k] = 0; continue
                    trig = (lvl * (1.0 + fr_val * 1.173)) if mode_atr == 0 else (lvl + fr_val * at)
                    if b <= trig and prev_b > trig and arm_cnt <= 0 and pos_act == 0 and (t - s_trig_t[k]) >= 60000:
                        s_trig_t[k] = t; arm_cnt = 2; arm_dir = -1; arm_lvl = lvl; arm_trig = trig; arm_atr = at

        prev_b = b; prev_a = a; prev_t = t
    return out[:nt]


@njit(cache=True)
def _titan_d1_sim_year(
    ts, bid, ask,
    d1_ts, d1_h, d1_l, d1_atr,
    mode_atr, off_v, sl_v, tp_v, tr_start_v, tr_dist_v,
    slip_e, slip_x, comm, swap, extra_spread, dst, triple,
    year_lo, year_hi, max_tr,
):
    """Exact tick-level Titan D1 Breakout (magic+53) with 64-second mid-price ring momentum filter (5s & 30s)."""
    out = np.zeros((max_tr, 10), dtype=np.float64)
    nt = 0
    mid_ring = np.zeros(64); mid_sec = np.zeros(64, dtype=np.int64)
    used_b = 0; used_s = 0
    cur_d1_h = 0.0; cur_d1_l = 0.0; cur_atr = 0.0; d1_cache_t = np.int64(0)
    d1_prev_b = 0.0; d1_prev_a = 0.0
    di = 0; nd = len(d1_ts)

    pos_act = np.zeros(2, dtype=np.int8)  # 0=buy, 1=sell
    pos_ent = np.zeros(2); pos_sl = np.zeros(2); pos_tp = np.zeros(2)
    pos_rsk = np.zeros(2); pos_atr = np.zeros(2)
    pos_ets = np.zeros(2, dtype=np.int64); pos_ngt = np.zeros(2, dtype=np.int64); pos_swd = np.zeros(2, dtype=np.int64)

    n = len(ts)
    for i in range(n):
        t = ts[i]; b = float(bid[i]); a = float(ask[i])
        sec = t // 1000
        mid = 0.5 * (b + a)
        mid_ring[sec & 63] = mid
        mid_sec[sec & 63] = sec

        # New D1 bar refresh (strictly closed previous day d1_ts[di-1])
        while di < nd and d1_ts[di] <= t:
            if di >= 1:
                cur_d1_h = d1_h[di - 1]
                cur_d1_l = d1_l[di - 1]
                cur_atr = d1_atr[di - 1]
                used_b = 0; used_s = 0
                d1_cache_t = t
                d1_prev_b = b; d1_prev_a = a
            di += 1

        # Manage open positions (trail on every tick)
        for p in range(2):
            if pos_act[p] == 0: continue
            sd = 1 if p == 0 else -1
            hsw = 21 if dst[pos_swd[p]] > 0 else 22
            lastb = pos_swd[p] * 86400000 + hsw * 3600000
            while t >= lastb:
                if triple > 0.5 and ((pos_swd[p] + 3) % 7) == 2: pos_ngt[p] += 3
                else: pos_ngt[p] += 1
                pos_swd[p] += 1
                hsw = 21 if dst[pos_swd[p]] > 0 else 22
                lastb = pos_swd[p] * 86400000 + hsw * 3600000

            exit_px = 0.0; reason = -1
            if sd > 0:
                if b <= pos_sl[p]: exit_px = pos_sl[p] - slip_x; reason = 0
                elif b >= pos_tp[p]: exit_px = pos_tp[p]; reason = 1
                else:
                    ts_d = tr_start_v if mode_atr == 0 else (tr_start_v * pos_atr[p])
                    td_d = tr_dist_v if mode_atr == 0 else (tr_dist_v * pos_atr[p])
                    if b - pos_ent[p] >= ts_d - 1e-9:
                        cand = b - td_d
                        if cand > pos_sl[p] + 1e-6: pos_sl[p] = cand
            else:
                if a >= pos_sl[p]: exit_px = pos_sl[p] + slip_x; reason = 0
                elif a <= pos_tp[p]: exit_px = pos_tp[p]; reason = 1
                else:
                    ts_d = tr_start_v if mode_atr == 0 else (tr_start_v * pos_atr[p])
                    td_d = tr_dist_v if mode_atr == 0 else (tr_dist_v * pos_atr[p])
                    if pos_ent[p] - a >= ts_d - 1e-9:
                        cand = a + td_d
                        if cand < pos_sl[p] - 1e-6: pos_sl[p] = cand
            if reason >= 0:
                if pos_ets[p] >= year_lo and pos_ets[p] < year_hi and nt < max_tr:
                    gross = (exit_px - pos_ent[p]) * sd
                    net = gross - comm - swap * pos_ngt[p] - extra_spread
                    out[nt, 0] = pos_ets[p]; out[nt, 1] = t; out[nt, 2] = sd
                    out[nt, 3] = pos_ent[p]; out[nt, 4] = exit_px; out[nt, 5] = reason
                    out[nt, 6] = net / pos_rsk[p]; out[nt, 7] = pos_ngt[p]
                    out[nt, 8] = pos_rsk[p]; out[nt, 9] = pos_atr[p]
                    nt += 1
                pos_act[p] = 0

        # Entry check
        if cur_d1_h > 0.0 and (mode_atr == 0 or cur_atr > 0.0) and (t - d1_cache_t) >= 300000:
            off = off_v if mode_atr == 0 else (off_v * cur_atr)
            if used_b == 0 and d1_prev_a > 0.0 and a >= cur_d1_h - off and d1_prev_a < cur_d1_h - off:
                used_b = 1
                # 5s & 30s momentum check
                mom_ok = True
                for back in range(5, 0, -1):
                    ts_b = sec - back
                    if mid_sec[ts_b & 63] == ts_b and mid_ring[ts_b & 63] > 0.0:
                        if mid - mid_ring[ts_b & 63] < 0.0: mom_ok = False
                        break
                if mom_ok:
                    for back in range(30, 0, -1):
                        ts_b = sec - back
                        if mid_sec[ts_b & 63] == ts_b and mid_ring[ts_b & 63] > 0.0:
                            if mid - mid_ring[ts_b & 63] < 0.0: mom_ok = False
                            break
                if mom_ok and pos_act[0] == 0:
                    ent = a + slip_e
                    sld = sl_v if mode_atr == 0 else (sl_v * cur_atr)
                    tpd = tp_v if mode_atr == 0 else (tp_v * cur_atr)
                    pos_act[0] = 1; pos_ent[0] = ent; pos_sl[0] = b - sld; pos_tp[0] = b + tpd
                    pos_rsk[0] = ent - pos_sl[0]; pos_atr[0] = cur_atr
                    pos_ets[0] = t; pos_ngt[0] = 0; pos_swd[0] = t // 86400000
            if used_s == 0 and d1_prev_b > 0.0 and b <= cur_d1_l + off and d1_prev_b > cur_d1_l + off:
                used_s = 1
                mom_ok = True
                for back in range(5, 0, -1):
                    ts_b = sec - back
                    if mid_sec[ts_b & 63] == ts_b and mid_ring[ts_b & 63] > 0.0:
                        if mid - mid_ring[ts_b & 63] > 0.0: mom_ok = False
                        break
                if mom_ok:
                    for back in range(30, 0, -1):
                        ts_b = sec - back
                        if mid_sec[ts_b & 63] == ts_b and mid_ring[ts_b & 63] > 0.0:
                            if mid - mid_ring[ts_b & 63] > 0.0: mom_ok = False
                            break
                if mom_ok and pos_act[1] == 0:
                    ent = b - slip_e
                    sld = sl_v if mode_atr == 0 else (sl_v * cur_atr)
                    tpd = tp_v if mode_atr == 0 else (tp_v * cur_atr)
                    pos_act[1] = 1; pos_ent[1] = ent; pos_sl[1] = a + sld; pos_tp[1] = a - tpd
                    pos_rsk[1] = pos_sl[1] - ent; pos_atr[1] = cur_atr
                    pos_ets[1] = t; pos_ngt[1] = 0; pos_swd[1] = t // 86400000

        d1_prev_b = b; d1_prev_a = a
    return out[:nt]


def build_titan_pivot_events(symbol, tf="H1", n_newer=24, n_older=26, max_age=141):
    bars = load_tf_bars(symbol, tf)
    m5 = load_tf_bars(symbol, "M5")
    atr_ctx = d1_atr_causal(m5)
    m5_ts = m5["ts"].astype(np.int64)
    ts = bars["ts"].astype(np.int64)
    h = bars["h"].astype(np.float64)
    l = bars["l"].astype(np.float64)
    tf_ms = HOUR if tf == "H1" else 30 * 60000
    n = len(ts)
    ev_ts, ev_lvl, ev_dir, ev_exp, ev_atr = [], [], [], [], []
    for p in range(n_older, n - n_newer - 1):
        c = p + n_newer + 1  # confirmed when bar p+n_newer closes (= open of bar c)
        # Check high pivot
        vh = h[p]
        if vh > h[p - n_older:p].max() and vh > h[p + 1:p + n_newer + 1].max():
            ct = int(ts[c])
            jm = min(max(int(np.searchsorted(m5_ts, ct, side="right") - 1), 0), len(m5_ts) - 1)
            ev_ts.append(ct); ev_lvl.append(float(vh)); ev_dir.append(1)
            ev_exp.append(int(ts[p] + max_age * tf_ms)); ev_atr.append(float(atr_ctx["atr"][jm]))
        vl = l[p]
        if vl < l[p - n_older:p].min() and vl < l[p + 1:p + n_newer + 1].min():
            ct = int(ts[c])
            jm = min(max(int(np.searchsorted(m5_ts, ct, side="right") - 1), 0), len(m5_ts) - 1)
            ev_ts.append(ct); ev_lvl.append(float(vl)); ev_dir.append(-1)
            ev_exp.append(int(ts[p] + max_age * tf_ms)); ev_atr.append(float(atr_ctx["atr"][jm]))
    return (
        np.array(ev_ts, dtype=np.int64),
        np.array(ev_lvl, dtype=np.float64),
        np.array(ev_dir, dtype=np.int8),
        np.array(ev_exp, dtype=np.int64),
        np.array(ev_atr, dtype=np.float64),
    )


def run_titan_h1(symbol, tf="H1", n_newer=24, n_older=26, max_age=141,
                 mode_atr=0, sl_val=15.0, tp_val=0.0033, fr_val=0.00052, lock_arm=0.0013, lock_off=0.000335,
                 use_m1_fav=1, use_m15_fav=1, use_fri_close=1, nfp_filter=False,
                 cost_mult=1.0, tick_cache=None, comp_name="TitanH1"):
    ev_ts, ev_lvl, ev_dir, ev_exp, ev_atr = build_titan_pivot_events(symbol, tf, n_newer, n_older, max_age)
    m1 = load_tf_bars(symbol, "M1"); m15 = load_tf_bars(symbol, "M15")
    m1_ts = m1["ts"].astype(np.int64); m1_o = m1["o"].astype(np.float64)
    m15_ts = m15["ts"].astype(np.int64); m15_o = m15["o"].astype(np.float64)
    c = stress_c(symbol, cost_mult) if cost_mult != 1.0 else dict(COST[symbol])
    dst = _dst_table()
    tf_ms = HOUR if tf == "H1" else 30 * 60000
    trades = []
    for yr in range(2021, 2027):
        if tick_cache is not None and (symbol, yr) in tick_cache:
            ts, bid, ask = tick_cache[(symbol, yr)]
        else:
            tk = load_year_ticks_contig(symbol, yr)
            if tk is None: continue
            ts, bid, ask = tk
            if tick_cache is not None:
                tick_cache[(symbol, yr)] = (ts, bid, ask)
        ylo, yhi = YEAR_BOUNDS[yr]
        keep = (ev_ts >= ylo - max_age * tf_ms) & (ev_ts <= ts[-1])
        arr = _titan_h1_sim_year(
            ts, bid, ask,
            ev_ts[keep], ev_lvl[keep], ev_dir[keep], ev_exp[keep], ev_atr[keep],
            mode_atr, sl_val, tp_val, fr_val, lock_arm, lock_off,
            use_m1_fav, use_m15_fav, use_fri_close,
            m1_ts, m1_o, m15_ts, m15_o,
            c["slip_entry"], c["slip_exit"], c["comm_round_turn"], c["swap_night"],
            c.get("extra_spread", 0.0), dst, float(c.get("triple_swap", 1)),
            float(ylo), float(yhi), 8000,
        )
        for k in range(len(arr)):
            r = arr[k]
            if nfp_filter and is_first_friday_utc(int(r[0])):
                continue
            trades.append(dict(
                entry_ts=int(r[0]), exit_ts=int(r[1]), side=int(r[2]),
                entry=float(r[3]), exit=float(r[4]), reason=int(r[5]),
                R=float(r[6]), nights=float(r[7]), risk=float(r[8]), atr=float(r[9]),
                symbol=symbol, component=comp_name,
            ))
    return trades


def run_titan_d1(symbol, mode_atr=0, off_v=0.98, sl_v=4.0, tp_v=51.0, tr_s=1.0, tr_d=0.8,
                 cost_mult=1.0, tick_cache=None):
    m5 = load_tf_bars(symbol, "M5")
    d1 = load_tf_bars(symbol, "D1")
    d1_ts = d1["ts"].astype(np.int64)
    d1_h = d1["h"].astype(np.float64); d1_l = d1["l"].astype(np.float64); d1_c = d1["c"].astype(np.float64)
    pc = np.concatenate(([d1_c[0]], d1_c[:-1]))
    tr = np.maximum(d1_h - d1_l, np.maximum(np.abs(d1_h - pc), np.abs(d1_l - pc)))
    d1_atr = np.zeros(len(d1_ts))
    cs = np.concatenate(([0.0], np.cumsum(tr)))
    for i in range(14, len(d1_ts)):
        d1_atr[i] = (cs[i + 1] - cs[i + 1 - 14]) / 14.0
    c = stress_c(symbol, cost_mult) if cost_mult != 1.0 else dict(COST[symbol])
    dst = _dst_table()
    trades = []
    for yr in range(2021, 2027):
        if tick_cache is not None and (symbol, yr) in tick_cache:
            ts, bid, ask = tick_cache[(symbol, yr)]
        else:
            tk = load_year_ticks_contig(symbol, yr)
            if tk is None: continue
            ts, bid, ask = tk
            if tick_cache is not None:
                tick_cache[(symbol, yr)] = (ts, bid, ask)
        ylo, yhi = YEAR_BOUNDS[yr]
        keep = (d1_ts >= ylo - 5 * DAY) & (d1_ts <= ts[-1])
        arr = _titan_d1_sim_year(
            ts, bid, ask, d1_ts[keep], d1_h[keep], d1_l[keep], d1_atr[keep],
            mode_atr, off_v, sl_v, tp_v, tr_s, tr_d,
            c["slip_entry"], c["slip_exit"], c["comm_round_turn"], c["swap_night"],
            c.get("extra_spread", 0.0), dst, float(c.get("triple_swap", 1)),
            float(ylo), float(yhi), 4000,
        )
        for k in range(len(arr)):
            r = arr[k]
            trades.append(dict(
                entry_ts=int(r[0]), exit_ts=int(r[1]), side=int(r[2]),
                entry=float(r[3]), exit=float(r[4]), reason=int(r[5]),
                R=float(r[6]), nights=float(r[7]), risk=float(r[8]), atr=float(r[9]),
                symbol=symbol, component="TitanD1",
            ))
    return trades


def main():
    t0 = time.time()
    out = []
    saved = {}
    tick_cache = {}
    ctx = prep_ubs_symbol("XAUUSD")
    print(f"[UBS/Titan prep XAUUSD {time.time()-t0:.1f}s]", flush=True)

    # ---- PART A: UBS-ATR v2 ----
    out.append("=== PART A: UBS-ATR v2 (UNLOCKING JUL/AUG/OCT DROUGHT, XAUUSD BASE) ===")
    ubs_tests = [
        ("P5_Base_med250_r1.00_g50",   dict(ref_key="med250", min_ratio=1.00, gap_f=0.50)),
        ("U_NoGate_g50",               dict(ref_key="med250", min_ratio=0.00, gap_f=0.50)),
        ("U_med60_r0.85_g50",          dict(ref_key="med60",  min_ratio=0.85, gap_f=0.50)),
        ("U_med60_r0.90_g50",          dict(ref_key="med60",  min_ratio=0.90, gap_f=0.50)),
        ("U_med60_r1.00_g50",          dict(ref_key="med60",  min_ratio=1.00, gap_f=0.50)),
        ("U_med90_r0.85_g50",          dict(ref_key="med90",  min_ratio=0.85, gap_f=0.50)),
        ("U_med90_r0.90_g50",          dict(ref_key="med90",  min_ratio=0.90, gap_f=0.50)),
        ("U_med120_r0.85_g50",         dict(ref_key="med120", min_ratio=0.85, gap_f=0.50)),
        ("U_med120_r0.90_g50",         dict(ref_key="med120", min_ratio=0.90, gap_f=0.50)),
        ("U_q25_120_g50",              dict(ref_key="q25_120", min_ratio=1.00, gap_f=0.50)),
        ("U_q35_120_g50",              dict(ref_key="q35_120", min_ratio=1.00, gap_f=0.50)),
        ("U_SoftScale_m90_w0.5_g50",   dict(ref_key="med90",  soft_lo_w=0.50, soft_thr=0.95, min_asr=100.0, gap_f=0.50)),
        ("U_SoftScale_m120_w0.5_g50",  dict(ref_key="med120", soft_lo_w=0.50, soft_thr=0.95, min_asr=100.0, gap_f=0.50)),
        ("U_SoftScale_m120_w0.5_g35",  dict(ref_key="med120", soft_lo_w=0.50, soft_thr=0.95, min_asr=100.0, gap_f=0.35)),
        ("U_SoftScale_m120_w0.5_g30",  dict(ref_key="med120", soft_lo_w=0.50, soft_thr=0.95, min_asr=100.0, gap_f=0.30)),
        ("U_SoftScale_m60_w0.5_g35",   dict(ref_key="med60",  soft_lo_w=0.50, soft_thr=0.95, min_asr=100.0, gap_f=0.35)),
        ("U_SoftScale_m120_dscale_g50",dict(ref_key="med120", soft_lo_w=0.50, soft_thr=0.95, min_asr=100.0, use_dscale=1, gap_f=0.50)),
        ("U_SoftScale_m120_m15fav_g50",dict(ref_key="med120", soft_lo_w=0.50, soft_thr=0.95, min_asr=100.0, use_m15_fav=1, gap_f=0.50)),
        ("U_ASR150_g50",               dict(ref_key="med120", min_ratio=0.0, min_asr=150.0, gap_f=0.50)),
        ("U_ASR150_g35",               dict(ref_key="med120", min_ratio=0.0, min_asr=150.0, gap_f=0.35)),
        ("U_med90_r0.85_g35",          dict(ref_key="med90",  min_ratio=0.85, gap_f=0.35)),
        ("U_med90_r0.85_g30",          dict(ref_key="med90",  min_ratio=0.85, gap_f=0.30)),
    ]

    ubs_ranked = []
    for nm, kw in ubs_tests:
        tr = run_ubs_v2(ctx, cost_mult=1.0, tick_cache=tick_cache, **kw)
        m = p6_metrics(tr, "XAUUSD")
        _, n5, pf5 = drop_top5(tr)
        line = fmt_p6(nm, tr, "XAUUSD") + f" drop5%={n5:+.1f}/{pf5:.2f}"
        out.append(line); print(line, flush=True)
        saved[nm] = tr
        if nm == "P5_Base_med250_r1.00_g50":
            c26 = [m["monthly_counts"][f"2026-{mo:02d}"] for mo in range(1, 13)]
            out.append(f"  P5_Base 2026 monthly counts: {c26}")
        if m["pos_years"] == 6 and m["min_m_2026"] >= 5:
            ubs_ranked.append((m["calmar"], m["ann_r"], nm, kw, tr, m))

    ubs_ranked.sort(key=lambda x: (-x[0], -x[1]))
    out.append("\n=== PART A2: TOP UBS-ATR v2 STRESS 1.5x & 2.0x + 2026 MONTHLY COUNTS ===")
    for _, _, nm, kw, tr, m in ubs_ranked[:6]:
        c26 = [m["monthly_counts"][f"2026-{mo:02d}"] for mo in range(1, 13)]
        out.append(f"  {nm} 2026 monthly counts: {c26}")
        for mult in (1.5, 2.0):
            ts_tr = run_ubs_v2(ctx, cost_mult=mult, tick_cache=tick_cache, **kw)
            _, n5, pf5 = drop_top5(ts_tr)
            l = fmt_p6(f"{nm}_S{mult:.1f}x", ts_tr, "XAUUSD") + f" drop5%={n5:+.1f}/{pf5:.2f}"
            out.append(l); print(l, flush=True)
            saved[f"{nm}_S{mult:.1f}x"] = ts_tr

    # ---- PART B: TITAN FULL (H1 + D1 + ATR + MULTI-WINDOW) ----
    out.append("\n=== PART B: TITAN FULL (FAITHFUL H1, D1, ATR-NORMALIZED, MULTI-WINDOW) ===")
    titan_tests = [
        ("TitanH1_Faithful_NoNews",  dict(tf="H1", n_newer=24, n_older=26, max_age=141, mode_atr=0, sl_val=15.0, tp_val=0.0033, fr_val=0.00052, lock_arm=0.0013, lock_off=0.000335, use_m1_fav=1, use_m15_fav=1, nfp_filter=False)),
        ("TitanH1_Faithful_NFP1Fri", dict(tf="H1", n_newer=24, n_older=26, max_age=141, mode_atr=0, sl_val=15.0, tp_val=0.0033, fr_val=0.00052, lock_arm=0.0013, lock_off=0.000335, use_m1_fav=1, use_m15_fav=1, nfp_filter=True)),
        ("TitanH1_ABL_NoFavExit",    dict(tf="H1", n_newer=24, n_older=26, max_age=141, mode_atr=0, sl_val=15.0, tp_val=0.0033, fr_val=0.00052, lock_arm=0.0013, lock_off=0.000335, use_m1_fav=0, use_m15_fav=0, nfp_filter=False)),
        ("TitanATR_H1_24_sl30_tp22", dict(tf="H1", n_newer=24, n_older=26, max_age=141, mode_atr=1, sl_val=0.30, tp_val=0.22, fr_val=0.015, lock_arm=0.09, lock_off=0.025, use_m1_fav=1, use_m15_fav=1)),
        ("TitanATR_H1_24_sl35_tp25", dict(tf="H1", n_newer=24, n_older=26, max_age=141, mode_atr=1, sl_val=0.35, tp_val=0.25, fr_val=0.015, lock_arm=0.10, lock_off=0.030, use_m1_fav=1, use_m15_fav=1)),
        ("TitanATR_H1_24_sl45_tp30", dict(tf="H1", n_newer=24, n_older=26, max_age=141, mode_atr=1, sl_val=0.45, tp_val=0.30, fr_val=0.020, lock_arm=0.12, lock_off=0.030, use_m1_fav=1, use_m15_fav=1)),
        ("TitanATR_H1_12_sl30_tp22", dict(tf="H1", n_newer=12, n_older=14, max_age=100, mode_atr=1, sl_val=0.30, tp_val=0.22, fr_val=0.015, lock_arm=0.09, lock_off=0.025, use_m1_fav=1, use_m15_fav=1)),
        ("TitanATR_H1_12_sl35_tp25", dict(tf="H1", n_newer=12, n_older=14, max_age=100, mode_atr=1, sl_val=0.35, tp_val=0.25, fr_val=0.015, lock_arm=0.10, lock_off=0.030, use_m1_fav=1, use_m15_fav=1)),
        ("TitanATR_M30_24_sl30_tp22",dict(tf="M30",n_newer=24, n_older=26, max_age=141, mode_atr=1, sl_val=0.30, tp_val=0.22, fr_val=0.015, lock_arm=0.09, lock_off=0.025, use_m1_fav=1, use_m15_fav=1)),
        ("TitanATR_H1_12_NoFav",     dict(tf="H1", n_newer=12, n_older=14, max_age=100, mode_atr=1, sl_val=0.30, tp_val=0.22, fr_val=0.015, lock_arm=0.09, lock_off=0.025, use_m1_fav=0, use_m15_fav=0)),
    ]
    t_map = {}
    for nm, kw in titan_tests:
        tr = run_titan_h1("XAUUSD", cost_mult=1.0, tick_cache=tick_cache, comp_name=nm, **kw)
        _, n5, pf5 = drop_top5(tr)
        line = fmt_p6(nm, tr, "XAUUSD") + f" drop5%={n5:+.1f}/{pf5:.2f}"
        out.append(line); print(line, flush=True)
        saved[nm] = tr; t_map[nm] = (kw, tr)

    # Titan Multi-Window combined (H1 12/14 + H1 24/26, and H1 24/26 + M30 24/26)
    for mnm, parts in [
        ("TitanATR_Multi_H1_12_24", ["TitanATR_H1_12_sl30_tp22", "TitanATR_H1_24_sl30_tp22"]),
        ("TitanATR_Multi_H1_M30",   ["TitanATR_H1_24_sl30_tp22", "TitanATR_M30_24_sl30_tp22"]),
    ]:
        comb = t_map[parts[0]][1] + t_map[parts[1]][1]
        _, n5, pf5 = drop_top5(comb)
        line = fmt_p6(mnm, comb, "XAUUSD") + f" drop5%={n5:+.1f}/{pf5:.2f}"
        out.append(line); print(line, flush=True)
        saved[mnm] = comb

    # Titan D1 Faithful & ATR-Normalized
    for nm, kw in [
        ("TitanD1_Faithful",       dict(mode_atr=0, off_v=0.98, sl_v=4.0, tp_v=51.0, tr_s=1.0, tr_d=0.8)),
        ("TitanD1_ATR_sl20_tr06",  dict(mode_atr=1, off_v=0.015, sl_v=0.20, tp_v=0.60, tr_s=0.06, tr_d=0.06)),
        ("TitanD1_ATR_sl25_tr08",  dict(mode_atr=1, off_v=0.015, sl_v=0.25, tp_v=0.60, tr_s=0.08, tr_d=0.08)),
    ]:
        tr = run_titan_d1("XAUUSD", cost_mult=1.0, tick_cache=tick_cache, **kw)
        _, n5, pf5 = drop_top5(tr)
        line = fmt_p6(nm, tr, "XAUUSD") + f" drop5%={n5:+.1f}/{pf5:.2f}"
        out.append(line); print(line, flush=True)
        saved[nm] = tr

    # Stress 1.5x & 2.0x on top Titan candidates
    out.append("\n=== PART B2: TITAN STRESS 1.5x & 2.0x ===")
    for nm in ("TitanH1_Faithful_NoNews", "TitanATR_H1_24_sl30_tp22", "TitanATR_H1_12_sl30_tp22", "TitanATR_M30_24_sl30_tp22"):
        kw = t_map[nm][0]
        for mult in (1.5, 2.0):
            ts_tr = run_titan_h1("XAUUSD", cost_mult=mult, tick_cache=tick_cache, comp_name=nm, **kw)
            _, n5, pf5 = drop_top5(ts_tr)
            l = fmt_p6(f"{nm}_S{mult:.1f}x", ts_tr, "XAUUSD") + f" drop5%={n5:+.1f}/{pf5:.2f}"
            out.append(l); print(l, flush=True)
            saved[f"{nm}_S{mult:.1f}x"] = ts_tr

    # Cross-asset test on TitanATR_H1_12_sl30_tp22 & best UBS-ATR v2
    out.append("\n=== PART C: CROSS-ASSET (USTEC, BTCUSD, XAGUSD) ===")
    for sym in ("USTEC", "BTCUSD", "XAGUSD"):
        tr_t = run_titan_h1(sym, tf="H1", n_newer=12, n_older=14, max_age=100, mode_atr=1,
                            sl_val=0.30, tp_val=0.22, fr_val=0.015, lock_arm=0.09, lock_off=0.025,
                            use_m1_fav=1, use_m15_fav=1, cost_mult=1.0, comp_name=f"{sym}_TitanATR")
        line = fmt_p6(f"{sym}_TitanATR_H1_12", tr_t, sym)
        out.append(line); print(line, flush=True)
        saved[f"{sym}_TitanATR_H1_12"] = tr_t

        if ubs_ranked:
            sctx = prep_ubs_symbol(sym)
            tr_u = run_ubs_v2(sctx, cost_mult=1.0, **ubs_ranked[0][3])
            lu = fmt_p6(f"{sym}_{ubs_ranked[0][2]}", tr_u, sym)
            out.append(lu); print(lu, flush=True)
            saved[f"{sym}_{ubs_ranked[0][2]}"] = tr_u

    with open(os.path.join(P6_RES, "ubs_v2_titan_full.txt"), "w", encoding="utf-8") as f:
        f.write("\n".join(out) + "\n")
    with open(os.path.join(P6_DATA, "ubs_v2_titan_full.pkl"), "wb") as f:
        pickle.dump(saved, f)
    print(f"[DONE ubs_v2_titan_full in {time.time()-t0:.1f}s]", flush=True)


if __name__ == "__main__":
    main()
