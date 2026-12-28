"""Phase 6 Task 3: Fresh Alpha Discovery Outside Claude Code's Box (Exit-First & Asymmetric MFE Lock-in).

Part 0: Mathematical MFE/MAE Diagnostic at 1m, 5m, 15m, 60m, 240m for H1 Pivots, Session H/L,
        Round Numbers vs Random Controls (explaining WHY Asymmetric Wide-SL + Fast Lock-in + Early Cut wins).
F1: Session Liquidity Stop-Hunt Impulse (Asia H/L, London H/L, PDH/PDL, PWH/PWL) + Asymmetric Lock-in + M1/M15 Favourability Exit.
F2: Psychological Round-Number ($25/$50/$100 XAU; $100/$250 USTEC; $500/$1000 BTC) Fresh Break + Early Cut.
F3: Unified "Structural Liquidity Impulse" (SLI, <=5 params): M30/H1/H4 unbroken pivots + Front-Run +
    M1/M15 Favourability Exit + Asymmetric ATR Lock-in/Trail + Bounce-Recovery Escape TP (+ full ablations).
F4: Revisit KB_SYNTHESIS.md Top Setups (NY OR 15m/60m, H1 NR7 Compression, H1 Engulfing + H4 EMA)
    with Exit-First (Asymmetric High-WR + M15 Favourability Cut).
"""
import os
import sys
import time
import pickle
import datetime as dt
import numpy as np
from numba import njit

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p6lib import (
    COST, TICK_SIZE, YEAR_BOUNDS, P6_RES, P6_DATA, DAY, HOUR, M5,
    load_tf_bars, load_year_ticks_contig, d1_atr_causal, stress_c,
    p6_metrics, fmt_p6, _dst_table, drop_top5, sessions_for_dates,
)


@njit(cache=True)
def _sim_level_impulse_year(
    ts, bid, ask,
    ev_ts, ev_lvl, ev_dir, ev_exp, ev_atr,
    fr_f, sl_f, tp_f, tr_s_f, tr_d_f,
    use_m1_fav, use_m15_fav, bounce_adv_r, bounce_esc_r,
    max_open,
    m1_ts, m1_o, m15_ts, m15_o,
    slip_e, slip_x, comm, swap, extra_spread, dst, triple,
    year_lo, year_hi, max_tr,
):
    """Generic tick-exact Level-Breakout Stop / Front-Run Impulse Simulator with:
      - Asymmetric SL/TP/ATR-trail
      - M1 & M15 Favourability Exit (cut failed breakouts immediately)
      - Optional Bounce-Recovery Escape TP (pull TP to bounce_esc_r when MAE >= bounce_adv_r)
    """
    out = np.zeros((max_tr, 11), dtype=np.float64)
    nt = 0
    # Up to 32 active pending levels
    p_act = np.zeros(32, dtype=np.int8)
    p_px = np.zeros(32); p_lvl = np.zeros(32); p_dir = np.zeros(32, dtype=np.int8)
    p_exp = np.zeros(32, dtype=np.int64); p_atr = np.zeros(32)

    # Up to 4 open positions
    o_act = np.zeros(4, dtype=np.int8); o_dir = np.zeros(4, dtype=np.int8)
    o_ent = np.zeros(4); o_sl = np.zeros(4); o_tp = np.zeros(4)
    o_rsk = np.zeros(4); o_atr = np.zeros(4)
    o_ets = np.zeros(4, dtype=np.int64); o_ngt = np.zeros(4, dtype=np.int64); o_swd = np.zeros(4, dtype=np.int64)
    o_mfe = np.zeros(4); o_mae = np.zeros(4)
    o_m1chk = np.zeros(4, dtype=np.int64); o_m1op = np.zeros(4); o_m1dn = np.zeros(4, dtype=np.int8)
    o_m15chk = np.zeros(4, dtype=np.int64); o_m15op = np.zeros(4); o_m15dn = np.zeros(4, dtype=np.int8)
    o_bnc = np.zeros(4, dtype=np.int8)

    n = len(ts); ne = len(ev_ts); ei = 0
    nm1 = len(m1_ts); nm15 = len(m15_ts)
    prev_b = float(bid[0]) if n > 0 else 0.0

    for i in range(n):
        t = ts[i]; b = float(bid[i]); a = float(ask[i])
        while ei < ne and ev_ts[ei] <= t:
            lvl = ev_lvl[ei]; dr = ev_dir[ei]; expt = ev_exp[ei]; at = ev_atr[ei]
            if at > 0.0 and lvl > 0.0:
                epx = lvl - dr * fr_f * at
                valid = (epx > a) if dr > 0 else (epx < b)
                if valid:
                    dup = False; fk = -1
                    for k in range(32):
                        if p_act[k] == 1 and t >= p_exp[k]:
                            p_act[k] = 0
                        if p_act[k] == 1:
                            if p_dir[k] == dr and abs(p_px[k] - epx) < 0.05 * at:
                                dup = True
                        elif fk < 0:
                            fk = k
                    if (not dup) and fk >= 0:
                        p_act[fk] = 1; p_px[fk] = epx; p_lvl[fk] = lvl
                        p_dir[fk] = dr; p_exp[fk] = expt; p_atr[fk] = at
            ei += 1

        # Count open positions
        n_open = int(o_act[0] + o_act[1] + o_act[2] + o_act[3])

        # Check pending fills
        for k in range(32):
            if p_act[k] == 0: continue
            if t >= p_exp[k]:
                p_act[k] = 0; continue
            dr = p_dir[k]
            trig = (a >= p_px[k]) if dr > 0 else (b <= p_px[k])
            if trig:
                if n_open < max_open:
                    fo = -1
                    for j in range(4):
                        if o_act[j] == 0: fo = j; break
                    if fo >= 0:
                        at = p_atr[k]
                        ent = ((p_px[k] if p_px[k] > a else a) + slip_e) if dr > 0 else ((p_px[k] if p_px[k] < b else b) - slip_e)
                        rk = sl_f * at
                        if rk > 0.0:
                            o_act[fo] = 1; o_dir[fo] = dr; o_ent[fo] = ent
                            o_sl[fo] = ent - dr * rk; o_tp[fo] = ent + dr * tp_f * at
                            o_rsk[fo] = rk; o_atr[fo] = at
                            o_ets[fo] = t; o_ngt[fo] = 0; o_swd[fo] = t // 86400000
                            o_mfe[fo] = 0.0; o_mae[fo] = 0.0; o_bnc[fo] = 0
                            o_m1chk[fo] = (t // 60000 + 1) * 60000
                            o_m15chk[fo] = (t // 900000 + 1) * 900000
                            jm1 = np.searchsorted(m1_ts, t, side="right") - 1
                            o_m1op[fo] = m1_o[jm1] if (jm1 >= 0 and jm1 < nm1) else b
                            jm15 = np.searchsorted(m15_ts, t, side="right") - 1
                            o_m15op[fo] = m15_o[jm15] if (jm15 >= 0 and jm15 < nm15) else b
                            o_m1dn[fo] = 0 if use_m1_fav == 1 else 1
                            o_m15dn[fo] = 0 if use_m15_fav == 1 else 1
                            n_open += 1
                p_act[k] = 0

        # Manage open positions
        for j in range(4):
            if o_act[j] == 0: continue
            dr = o_dir[j]
            hsw = 21 if dst[o_swd[j]] > 0 else 22
            lastb = o_swd[j] * 86400000 + hsw * 3600000
            while t >= lastb:
                if triple > 0.5 and ((o_swd[j] + 3) % 7) == 2: o_ngt[j] += 3
                else: o_ngt[j] += 1
                o_swd[j] += 1
                hsw = 21 if dst[o_swd[j]] > 0 else 22
                lastb = o_swd[j] * 86400000 + hsw * 3600000

            cur_px = b if dr > 0 else a
            fav = (cur_px - o_ent[j]) * dr
            adv = (o_ent[j] - cur_px) * dr
            if fav > o_mfe[j]: o_mfe[j] = fav
            if adv > o_mae[j]: o_mae[j] = adv

            exit_px = 0.0; reason = -1
            if dr > 0:
                if b <= o_sl[j]: exit_px = o_sl[j] - slip_x; reason = 0
                elif b >= o_tp[j]: exit_px = o_tp[j]; reason = 1
            else:
                if a >= o_sl[j]: exit_px = o_sl[j] + slip_x; reason = 0
                elif a <= o_tp[j]: exit_px = o_tp[j]; reason = 1

            # M1 & M15 Favourability Exit
            if reason < 0 and o_m1dn[j] == 0 and t >= o_m1chk[j]:
                o_m1dn[j] = 1
                if (prev_b - o_m1op[j]) * dr < 0.0:
                    exit_px = (b - slip_x) if dr > 0 else (a + slip_x)
                    reason = 2
            if reason < 0 and o_m15dn[j] == 0 and t >= o_m15chk[j]:
                o_m15dn[j] = 1
                if (prev_b - o_m15op[j]) * dr < 0.0:
                    exit_px = (b - slip_x) if dr > 0 else (a + slip_x)
                    reason = 3

            # Bounce-Recovery Escape TP
            if reason < 0 and bounce_adv_r > 0.0 and o_bnc[j] == 0:
                if o_mae[j] >= bounce_adv_r * o_rsk[j]:
                    o_bnc[j] = 1
                    cand_tp = o_ent[j] + dr * bounce_esc_r * o_rsk[j]
                    if (o_tp[j] - cand_tp) * dr > 0.0:
                        o_tp[j] = cand_tp

            # ATR Trail
            if reason < 0 and tr_s_f > 0.0 and fav >= tr_s_f * o_atr[j]:
                cand = cur_px - dr * tr_d_f * o_atr[j]
                if (cand - o_sl[j]) * dr > 1e-6 and (cur_px - cand) * dr > 0.0:
                    o_sl[j] = cand

            if reason >= 0:
                if o_ets[j] >= year_lo and o_ets[j] < year_hi and nt < max_tr:
                    gross = (exit_px - o_ent[j]) * dr
                    net = gross - comm - swap * o_ngt[j] - extra_spread
                    out[nt, 0] = o_ets[j]; out[nt, 1] = t; out[nt, 2] = dr
                    out[nt, 3] = o_ent[j]; out[nt, 4] = exit_px; out[nt, 5] = reason
                    out[nt, 6] = net / o_rsk[j]; out[nt, 7] = o_ngt[j]
                    out[nt, 8] = o_rsk[j]; out[nt, 9] = o_mfe[j] / o_rsk[j]; out[nt, 10] = o_mae[j] / o_rsk[j]
                    nt += 1
                o_act[j] = 0
        prev_b = b
    return out[:nt]


def run_level_events(symbol, ev_ts, ev_lvl, ev_dir, ev_exp, ev_atr,
                     fr_f=0.015, sl_f=0.30, tp_f=0.22, tr_s_f=0.07, tr_d_f=0.07,
                     use_m1_fav=1, use_m15_fav=1, bounce_adv_r=0.0, bounce_esc_r=0.0,
                     max_open=2, cost_mult=1.0, tick_cache=None, comp_name="Fresh"):
    m1 = load_tf_bars(symbol, "M1"); m15 = load_tf_bars(symbol, "M15")
    m1_ts = m1["ts"].astype(np.int64); m1_o = m1["o"].astype(np.float64)
    m15_ts = m15["ts"].astype(np.int64); m15_o = m15["o"].astype(np.float64)
    c = stress_c(symbol, cost_mult) if cost_mult != 1.0 else dict(COST[symbol])
    dst = _dst_table()
    order = np.argsort(ev_ts, kind="stable")
    ev_ts = ev_ts[order]; ev_lvl = ev_lvl[order]; ev_dir = ev_dir[order]
    ev_exp = ev_exp[order]; ev_atr = ev_atr[order]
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
        keep = (ev_ts >= ylo - 10 * DAY) & (ev_ts <= ts[-1])
        arr = _sim_level_impulse_year(
            ts, bid, ask,
            ev_ts[keep], ev_lvl[keep], ev_dir[keep], ev_exp[keep], ev_atr[keep],
            fr_f, sl_f, tp_f, tr_s_f, tr_d_f,
            use_m1_fav, use_m15_fav, bounce_adv_r, bounce_esc_r, max_open,
            m1_ts, m1_o, m15_ts, m15_o,
            c["slip_entry"], c["slip_exit"], c["comm_round_turn"], c["swap_night"],
            c.get("extra_spread", 0.0), dst, float(c.get("triple_swap", 1)),
            float(ylo), float(yhi), 10000,
        )
        for k in range(len(arr)):
            r = arr[k]
            trades.append(dict(
                entry_ts=int(r[0]), exit_ts=int(r[1]), side=int(r[2]),
                entry=float(r[3]), exit=float(r[4]), reason=int(r[5]),
                R=float(r[6]), nights=float(r[7]), risk=float(r[8]),
                mfe_r=float(r[9]), mae_r=float(r[10]),
                symbol=symbol, component=comp_name,
            ))
    return trades


# ---- Event Builders ----
def build_session_liquidity_events(symbol):
    """F1: Strictly causal Asia H/L (00-07 UTC), London H/L (07-12 UTC), PDH/PDL, PWH/PWL."""
    m5 = load_tf_bars(symbol, "M5")
    d1 = load_tf_bars(symbol, "D1")
    atr_ctx = d1_atr_causal(m5)
    m5_ts = m5["ts"].astype(np.int64); m5_h = m5["h"].astype(np.float64); m5_l = m5["l"].astype(np.float64)
    ev_ts, ev_lvl, ev_dir, ev_exp, ev_atr = [], [], [], [], []

    # Group M5 by UTC date
    day_id = m5_ts // DAY
    uniq_days, starts = np.unique(day_id, return_index=True)
    ends = np.append(starts[1:], len(m5_ts))
    for i in range(len(uniq_days)):
        s, e = starts[i], ends[i]
        dts = m5_ts[s:e]; dh = m5_h[s:e]; dl = m5_l[s:e]
        day0 = int(uniq_days[i]) * DAY
        hrs = (dts - day0) // HOUR
        # Asia 00-07 UTC -> placed at 07:00 UTC, expires 21:00 UTC
        am = (hrs >= 0) & (hrs < 7)
        if am.sum() >= 20:
            t_pl = day0 + 7 * HOUR
            jm = min(max(int(np.searchsorted(m5_ts, t_pl, side="right") - 1), 0), len(m5_ts) - 1)
            at = float(atr_ctx["atr"][jm])
            if at > 0:
                ev_ts.append(t_pl); ev_lvl.append(float(dh[am].max())); ev_dir.append(1); ev_exp.append(day0 + 21 * HOUR); ev_atr.append(at)
                ev_ts.append(t_pl); ev_lvl.append(float(dl[am].min())); ev_dir.append(-1); ev_exp.append(day0 + 21 * HOUR); ev_atr.append(at)
        # London 07-12 UTC -> placed at 12:00 UTC, expires 21:00 UTC
        lm = (hrs >= 7) & (hrs < 12)
        if lm.sum() >= 20:
            t_pl = day0 + 12 * HOUR
            jm = min(max(int(np.searchsorted(m5_ts, t_pl, side="right") - 1), 0), len(m5_ts) - 1)
            at = float(atr_ctx["atr"][jm])
            if at > 0:
                ev_ts.append(t_pl); ev_lvl.append(float(dh[lm].max())); ev_dir.append(1); ev_exp.append(day0 + 21 * HOUR); ev_atr.append(at)
                ev_ts.append(t_pl); ev_lvl.append(float(dl[lm].min())); ev_dir.append(-1); ev_exp.append(day0 + 21 * HOUR); ev_atr.append(at)

    # PDH / PDL from closed previous D1 bar
    d1_ts = d1["ts"].astype(np.int64); d1_h = d1["h"].astype(np.float64); d1_l = d1["l"].astype(np.float64)
    for k in range(1, len(d1_ts)):
        t_pl = int(d1_ts[k]) + 5 * 60000
        jm = min(max(int(np.searchsorted(m5_ts, t_pl, side="right") - 1), 0), len(m5_ts) - 1)
        at = float(atr_ctx["atr"][jm])
        if at > 0:
            ev_ts.append(t_pl); ev_lvl.append(float(d1_h[k - 1])); ev_dir.append(1); ev_exp.append(t_pl + 23 * HOUR); ev_atr.append(at)
            ev_ts.append(t_pl); ev_lvl.append(float(d1_l[k - 1])); ev_dir.append(-1); ev_exp.append(t_pl + 23 * HOUR); ev_atr.append(at)

    return (
        np.array(ev_ts, dtype=np.int64), np.array(ev_lvl, dtype=np.float64),
        np.array(ev_dir, dtype=np.int8), np.array(ev_exp, dtype=np.int64), np.array(ev_atr, dtype=np.float64),
    )


def build_round_number_events(symbol, step=50.0, untouched_h1=36):
    """F2: Fresh psychological round-number levels not touched in prior `untouched_h1` H1 bars."""
    h1 = load_tf_bars(symbol, "H1")
    m5 = load_tf_bars(symbol, "M5")
    atr_ctx = d1_atr_causal(m5)
    m5_ts = m5["ts"].astype(np.int64)
    hts = h1["ts"].astype(np.int64); hh = h1["h"].astype(np.float64); hl = h1["l"].astype(np.float64); hc = h1["c"].astype(np.float64)
    ev_ts, ev_lvl, ev_dir, ev_exp, ev_atr = [], [], [], [], []
    # Scan every 4 H1 bars
    for i in range(untouched_h1 + 1, len(hts), 4):
        c_px = hc[i - 1]
        hi_w = hh[i - untouched_h1:i].max()
        lo_w = hl[i - untouched_h1:i].min()
        t_pl = int(hts[i])
        jm = min(max(int(np.searchsorted(m5_ts, t_pl, side="right") - 1), 0), len(m5_ts) - 1)
        at = float(atr_ctx["atr"][jm])
        if at <= 0: continue
        up_lvl = np.ceil(c_px / step) * step
        dn_lvl = np.floor(c_px / step) * step
        if up_lvl > hi_w and (up_lvl - c_px) <= 0.8 * at and (up_lvl - c_px) >= 0.08 * at:
            ev_ts.append(t_pl); ev_lvl.append(float(up_lvl)); ev_dir.append(1); ev_exp.append(t_pl + 24 * HOUR); ev_atr.append(at)
        if dn_lvl < lo_w and (c_px - dn_lvl) <= 0.8 * at and (c_px - dn_lvl) >= 0.08 * at:
            ev_ts.append(t_pl); ev_lvl.append(float(dn_lvl)); ev_dir.append(-1); ev_exp.append(t_pl + 24 * HOUR); ev_atr.append(at)
    return (
        np.array(ev_ts, dtype=np.int64), np.array(ev_lvl, dtype=np.float64),
        np.array(ev_dir, dtype=np.int8), np.array(ev_exp, dtype=np.int64), np.array(ev_atr, dtype=np.float64),
    )


def build_mtf_fractal_events(symbol, specs=(("M30", 20, 20, 120), ("H1", 16, 18, 120), ("H4", 8, 10, 80))):
    """F3: Unified Multi-Timeframe Structural Liquidity Impulse (M30 + H1 + H4 unbroken swing pivots)."""
    m5 = load_tf_bars(symbol, "M5")
    atr_ctx = d1_atr_causal(m5)
    m5_ts = m5["ts"].astype(np.int64)
    tf_ms_map = {"M30": 30 * 60000, "H1": HOUR, "H4": 4 * HOUR}
    ev_ts, ev_lvl, ev_dir, ev_exp, ev_atr = [], [], [], [], []
    for tf, n_new, n_old, max_age in specs:
        bars = load_tf_bars(symbol, tf)
        ts = bars["ts"].astype(np.int64); h = bars["h"].astype(np.float64); l = bars["l"].astype(np.float64)
        tf_ms = tf_ms_map[tf]
        for p in range(n_old, len(ts) - n_new - 1):
            c = p + n_new + 1
            vh = h[p]
            if vh > h[p - n_old:p].max() and vh > h[p + 1:p + n_new + 1].max():
                ct = int(ts[c])
                jm = min(max(int(np.searchsorted(m5_ts, ct, side="right") - 1), 0), len(m5_ts) - 1)
                at = float(atr_ctx["atr"][jm])
                if at > 0:
                    ev_ts.append(ct); ev_lvl.append(float(vh)); ev_dir.append(1)
                    ev_exp.append(int(ts[p] + max_age * tf_ms)); ev_atr.append(at)
            vl = l[p]
            if vl < l[p - n_old:p].min() and vl < l[p + 1:p + n_new + 1].min():
                ct = int(ts[c])
                jm = min(max(int(np.searchsorted(m5_ts, ct, side="right") - 1), 0), len(m5_ts) - 1)
                at = float(atr_ctx["atr"][jm])
                if at > 0:
                    ev_ts.append(ct); ev_lvl.append(float(vl)); ev_dir.append(-1)
                    ev_exp.append(int(ts[p] + max_age * tf_ms)); ev_atr.append(at)
    return (
        np.array(ev_ts, dtype=np.int64), np.array(ev_lvl, dtype=np.float64),
        np.array(ev_dir, dtype=np.int8), np.array(ev_exp, dtype=np.int64), np.array(ev_atr, dtype=np.float64),
    )


def build_kb_nr7_events(symbol):
    """F4b: KB_SYNTHESIS H1 NR7 Compression Breakout (narrowest range of last 7 H1 bars)."""
    h1 = load_tf_bars(symbol, "H1")
    m5 = load_tf_bars(symbol, "M5")
    atr_ctx = d1_atr_causal(m5)
    m5_ts = m5["ts"].astype(np.int64)
    hts = h1["ts"].astype(np.int64); hh = h1["h"].astype(np.float64); hl = h1["l"].astype(np.float64)
    rng = hh - hl
    ev_ts, ev_lvl, ev_dir, ev_exp, ev_atr = [], [], [], [], []
    for i in range(7, len(hts) - 1):
        if rng[i] > 0 and rng[i] <= rng[i - 6:i + 1].min() + 1e-12:
            t_pl = int(hts[i] + HOUR)
            jm = min(max(int(np.searchsorted(m5_ts, t_pl, side="right") - 1), 0), len(m5_ts) - 1)
            at = float(atr_ctx["atr"][jm])
            if at > 0:
                ev_ts.append(t_pl); ev_lvl.append(float(hh[i])); ev_dir.append(1); ev_exp.append(t_pl + 6 * HOUR); ev_atr.append(at)
                ev_ts.append(t_pl); ev_lvl.append(float(hl[i])); ev_dir.append(-1); ev_exp.append(t_pl + 6 * HOUR); ev_atr.append(at)
    return (
        np.array(ev_ts, dtype=np.int64), np.array(ev_lvl, dtype=np.float64),
        np.array(ev_dir, dtype=np.int8), np.array(ev_exp, dtype=np.int64), np.array(ev_atr, dtype=np.float64),
    )


def build_kb_ny_or_events(symbol, or_mins=60):
    """F4a: KB_SYNTHESIS NY Opening Range (15m or 60m) Breakout DST-aware."""
    m5 = load_tf_bars(symbol, "M5")
    atr_ctx = d1_atr_causal(m5)
    m5_ts = m5["ts"].astype(np.int64); m5_h = m5["h"].astype(np.float64); m5_l = m5["l"].astype(np.float64)
    sess = sessions_for_dates(2021, 2026)
    ev_ts, ev_lvl, ev_dir, ev_exp, ev_atr = [], [], [], [], []
    for s in sess:
        if s["dow"] >= 5: continue
        t0 = s["ny_open"]; t1 = t0 + or_mins * 60000; t_end = s["close"]
        i0 = int(np.searchsorted(m5_ts, t0, side="left"))
        i1 = int(np.searchsorted(m5_ts, t1, side="left"))
        if i1 - i0 < max(or_mins // 5 - 1, 2): continue
        orh = float(m5_h[i0:i1].max()); orl = float(m5_l[i0:i1].min())
        jm = min(max(i1 - 1, 0), len(m5_ts) - 1)
        at = float(atr_ctx["atr"][jm])
        if at <= 0 or orh <= orl: continue
        ev_ts.append(t1); ev_lvl.append(orh); ev_dir.append(1); ev_exp.append(t_end); ev_atr.append(at)
        ev_ts.append(t1); ev_lvl.append(orl); ev_dir.append(-1); ev_exp.append(t_end); ev_atr.append(at)
    return (
        np.array(ev_ts, dtype=np.int64), np.array(ev_lvl, dtype=np.float64),
        np.array(ev_dir, dtype=np.int8), np.array(ev_exp, dtype=np.int64), np.array(ev_atr, dtype=np.float64),
    )


def build_kb_engulfing_events(symbol):
    """F4c: KB_SYNTHESIS H1 Engulfing (body >= 1.5x prev) aligned with H4 EMA50/200 -> breakout stop."""
    h1 = load_tf_bars(symbol, "H1")
    h4 = load_tf_bars(symbol, "H4")
    m5 = load_tf_bars(symbol, "M5")
    atr_ctx = d1_atr_causal(m5)
    m5_ts = m5["ts"].astype(np.int64)
    # H4 EMA50 / EMA200 causal
    h4_c = h4["c"].astype(np.float64); h4_ts = h4["ts"].astype(np.int64)
    ema50 = np.zeros(len(h4_c)); ema200 = np.zeros(len(h4_c))
    a50 = 2.0 / 51.0; a200 = 2.0 / 201.0
    ema50[0] = h4_c[0]; ema200[0] = h4_c[0]
    for i in range(1, len(h4_c)):
        ema50[i] = a50 * h4_c[i] + (1.0 - a50) * ema50[i - 1]
        ema200[i] = a200 * h4_c[i] + (1.0 - a200) * ema200[i - 1]
    hts = h1["ts"].astype(np.int64); ho = h1["o"].astype(np.float64); hh = h1["h"].astype(np.float64)
    hl = h1["l"].astype(np.float64); hc = h1["c"].astype(np.float64)
    ev_ts, ev_lvl, ev_dir, ev_exp, ev_atr = [], [], [], [], []
    for i in range(2, len(hts) - 1):
        b1 = abs(hc[i] - ho[i]); b0 = abs(hc[i - 1] - ho[i - 1])
        if b0 <= 0 or b1 < 1.5 * b0: continue
        t_pl = int(hts[i] + HOUR)
        jh = int(np.searchsorted(h4_ts + 4 * HOUR, t_pl, side="right") - 1)
        if jh < 200: continue
        trend = 1 if ema50[jh] > ema200[jh] else -1
        jm = min(max(int(np.searchsorted(m5_ts, t_pl, side="right") - 1), 0), len(m5_ts) - 1)
        at = float(atr_ctx["atr"][jm])
        if at <= 0: continue
        if trend > 0 and hc[i] > ho[i] and hc[i - 1] < ho[i - 1] and hc[i] > ho[i - 1]:
            ev_ts.append(t_pl); ev_lvl.append(float(hh[i])); ev_dir.append(1); ev_exp.append(t_pl + 8 * HOUR); ev_atr.append(at)
        elif trend < 0 and hc[i] < ho[i] and hc[i - 1] > ho[i - 1] and hc[i] < ho[i - 1]:
            ev_ts.append(t_pl); ev_lvl.append(float(hl[i])); ev_dir.append(-1); ev_exp.append(t_pl + 8 * HOUR); ev_atr.append(at)
    return (
        np.array(ev_ts, dtype=np.int64), np.array(ev_lvl, dtype=np.float64),
        np.array(ev_dir, dtype=np.int8), np.array(ev_exp, dtype=np.int64), np.array(ev_atr, dtype=np.float64),
    )


def compute_mfe_mae_diagnostic(symbol="XAUUSD"):
    """Part 0: Measure conditional MFE/MAE in ATR_D1 units at 1m, 5m, 15m, 60m, 240m after breakout fills
    vs random timestamps (proves the mathematical basis of Asymmetric MFE Lock-in + Early Cut)."""
    m1 = load_tf_bars(symbol, "M1")
    m5 = load_tf_bars(symbol, "M5")
    atr_ctx = d1_atr_causal(m5)
    m1_ts = m1["ts"].astype(np.int64); m1_h = m1["h"].astype(np.float64)
    m1_l = m1["l"].astype(np.float64); m1_c = m1["c"].astype(np.float64)
    m5_ts = m5["ts"].astype(np.int64)

    # Sample H1 pivot breakouts vs random points
    ev_ts, ev_lvl, ev_dir, ev_exp, ev_atr = build_mtf_fractal_events(symbol, (("H1", 16, 18, 120),))
    horizons = (1, 5, 15, 60, 240)
    # Approximate trigger on M1 bars for fast clean diagnostic
    piv_res = {h: ([], []) for h in horizons}
    rnd_res = {h: ([], []) for h in horizons}
    rng = np.random.default_rng(42)

    for k in range(0, len(ev_ts), 2):
        i0 = int(np.searchsorted(m1_ts, ev_ts[k], side="left"))
        i1 = int(np.searchsorted(m1_ts, ev_exp[k], side="left"))
        lvl = ev_lvl[k]; dr = ev_dir[k]; at = ev_atr[k]
        if at <= 0 or i1 <= i0: continue
        if dr > 0:
            hits = np.flatnonzero(m1_h[i0:i1] >= lvl)
        else:
            hits = np.flatnonzero(m1_l[i0:i1] <= lvl)
        if len(hits) == 0: continue
        j = i0 + int(hits[0])
        if j + 245 >= len(m1_ts): continue
        for h in horizons:
            if dr > 0:
                mfe = (m1_h[j:j + h].max() - lvl) / at
                mae = (lvl - m1_l[j:j + h].min()) / at
            else:
                mfe = (lvl - m1_l[j:j + h].min()) / at
                mae = (m1_h[j:j + h].max() - lvl) / at
            piv_res[h][0].append(mfe); piv_res[h][1].append(mae)

    # Random control of same size
    n_s = len(piv_res[15][0])
    r_idx = rng.integers(500, len(m1_ts) - 300, size=max(n_s, 1000))
    r_dir = rng.choice([-1, 1], size=len(r_idx))
    for j, dr in zip(r_idx, r_dir):
        jm = min(max(int(np.searchsorted(m5_ts, m1_ts[j], side="right") - 1), 0), len(m5_ts) - 1)
        at = float(atr_ctx["atr"][jm])
        if at <= 0: continue
        px = m1_c[j]
        for h in horizons:
            if dr > 0:
                mfe = (m1_h[j:j + h].max() - px) / at
                mae = (px - m1_l[j:j + h].min()) / at
            else:
                mfe = (px - m1_l[j:j + h].min()) / at
                mae = (m1_h[j:j + h].max() - px) / at
            rnd_res[h][0].append(mfe); rnd_res[h][1].append(mae)

    diag = {}
    lines = ["=== PART 0: MATHEMATICAL MFE/MAE DIAGNOSTIC (XAUUSD, units = ATR_D1) ==="]
    for h in horizons:
        pm, pa = np.median(piv_res[h][0]), np.median(piv_res[h][1])
        rm, ra = np.median(rnd_res[h][0]), np.median(rnd_res[h][1])
        diag[h] = dict(piv_mfe=float(pm), piv_mae=float(pa), rnd_mfe=float(rm), rnd_mae=float(ra),
                       piv_ratio=float(pm / max(pa, 1e-6)), rnd_ratio=float(rm / max(ra, 1e-6)))
        lines.append(f"  H={h:3d}m | Pivot MFE={pm:.4f} MAE={pa:.4f} (MFE/MAE={pm/max(pa,1e-6):.2f}) "
                     f"| Random MFE={rm:.4f} MAE={ra:.4f} (MFE/MAE={rm/max(ra,1e-6):.2f})")
    return diag, lines


def main():
    t0 = time.time()
    out = []
    saved = {}
    tick_cache = {}

    diag, dlines = compute_mfe_mae_diagnostic("XAUUSD")
    out.extend(dlines)
    for l in dlines: print(l, flush=True)
    with open(os.path.join(P6_DATA, "mfe_mae_diag.pkl"), "wb") as f:
        pickle.dump(diag, f)

    # ---- F1: Session Liquidity Stop-Hunt Impulse ----
    out.append("\n=== F1: SESSION LIQUIDITY IMPULSE (ASIA/LONDON/PDH-PDL, XAUUSD BASE + STRESS 2x) ===")
    ev_f1 = build_session_liquidity_events("XAUUSD")
    for nm, kw in [
        ("F1_SessLiq_sl30_tp22_tr07_Fav", dict(fr_f=0.015, sl_f=0.30, tp_f=0.22, tr_s_f=0.07, tr_d_f=0.07, use_m1_fav=1, use_m15_fav=1)),
        ("F1_SessLiq_sl35_tp25_tr08_Fav", dict(fr_f=0.015, sl_f=0.35, tp_f=0.25, tr_s_f=0.08, tr_d_f=0.08, use_m1_fav=1, use_m15_fav=1)),
        ("F1_SessLiq_sl30_tp22_NoFav",    dict(fr_f=0.015, sl_f=0.30, tp_f=0.22, tr_s_f=0.07, tr_d_f=0.07, use_m1_fav=0, use_m15_fav=0)),
        ("F1_SessLiq_NoFR_Fav",           dict(fr_f=0.000, sl_f=0.30, tp_f=0.22, tr_s_f=0.07, tr_d_f=0.07, use_m1_fav=1, use_m15_fav=1)),
    ]:
        tr = run_level_events("XAUUSD", *ev_f1, cost_mult=1.0, tick_cache=tick_cache, comp_name=nm, **kw)
        _, n5, pf5 = drop_top5(tr)
        line = fmt_p6(nm, tr, "XAUUSD") + f" drop5%={n5:+.1f}/{pf5:.2f}"
        out.append(line); print(line, flush=True)
        saved[nm] = tr
        if p6_metrics(tr, "XAUUSD")["net_r"] > 0:
            tr2 = run_level_events("XAUUSD", *ev_f1, cost_mult=2.0, tick_cache=tick_cache, comp_name=nm, **kw)
            l2 = fmt_p6(f"{nm}_S2.0x", tr2, "XAUUSD")
            out.append(l2); print(l2, flush=True); saved[f"{nm}_S2.0x"] = tr2

    # ---- F2: Round-Number Stop-Run Impulse ----
    out.append("\n=== F2: ROUND-NUMBER IMPULSE ($25/$50/$100 XAUUSD BASE + STRESS 2x) ===")
    for step in (25.0, 50.0, 100.0):
        ev_f2 = build_round_number_events("XAUUSD", step=step, untouched_h1=36)
        nm = f"F2_Round{int(step)}_Fav"
        tr = run_level_events("XAUUSD", *ev_f2, fr_f=0.015, sl_f=0.30, tp_f=0.22, tr_s_f=0.07, tr_d_f=0.07,
                              use_m1_fav=1, use_m15_fav=1, cost_mult=1.0, tick_cache=tick_cache, comp_name=nm)
        _, n5, pf5 = drop_top5(tr)
        line = fmt_p6(nm, tr, "XAUUSD") + f" drop5%={n5:+.1f}/{pf5:.2f}"
        out.append(line); print(line, flush=True)
        saved[nm] = tr
        if p6_metrics(tr, "XAUUSD")["net_r"] > 0:
            tr2 = run_level_events("XAUUSD", *ev_f2, fr_f=0.015, sl_f=0.30, tp_f=0.22, tr_s_f=0.07, tr_d_f=0.07,
                                   use_m1_fav=1, use_m15_fav=1, cost_mult=2.0, tick_cache=tick_cache, comp_name=nm)
            l2 = fmt_p6(f"{nm}_S2.0x", tr2, "XAUUSD")
            out.append(l2); print(l2, flush=True); saved[f"{nm}_S2.0x"] = tr2

    # ---- F3: Unified Structural Liquidity Impulse (SLI, <=5 params) + Ablations ----
    out.append("\n=== F3: STRUCTURAL LIQUIDITY IMPULSE (MTF M30+H1+H4, XAUUSD BASE + STRESS 1.5x/2x) ===")
    ev_f3 = build_mtf_fractal_events("XAUUSD")
    f3_cfgs = [
        ("F3_SLI_Core_Fav",          dict(fr_f=0.015, sl_f=0.30, tp_f=0.22, tr_s_f=0.07, tr_d_f=0.07, use_m1_fav=1, use_m15_fav=1, bounce_adv_r=0.0, bounce_esc_r=0.0, max_open=2)),
        ("F3_SLI_Core_Fav_Bounce",   dict(fr_f=0.015, sl_f=0.30, tp_f=0.22, tr_s_f=0.07, tr_d_f=0.07, use_m1_fav=1, use_m15_fav=1, bounce_adv_r=0.50, bounce_esc_r=-0.10, max_open=2)),
        ("F3_SLI_Wide_Fav",          dict(fr_f=0.020, sl_f=0.35, tp_f=0.28, tr_s_f=0.08, tr_d_f=0.08, use_m1_fav=1, use_m15_fav=1, bounce_adv_r=0.0, bounce_esc_r=0.0, max_open=2)),
        ("F3_SLI_ABL_NoFav",         dict(fr_f=0.015, sl_f=0.30, tp_f=0.22, tr_s_f=0.07, tr_d_f=0.07, use_m1_fav=0, use_m15_fav=0, bounce_adv_r=0.0, bounce_esc_r=0.0, max_open=2)),
        ("F3_SLI_ABL_NoFrontRun",    dict(fr_f=0.000, sl_f=0.30, tp_f=0.22, tr_s_f=0.07, tr_d_f=0.07, use_m1_fav=1, use_m15_fav=1, bounce_adv_r=0.0, bounce_esc_r=0.0, max_open=2)),
        ("F3_SLI_ABL_OnlyM15Fav",    dict(fr_f=0.015, sl_f=0.30, tp_f=0.22, tr_s_f=0.07, tr_d_f=0.07, use_m1_fav=0, use_m15_fav=1, bounce_adv_r=0.0, bounce_esc_r=0.0, max_open=2)),
    ]
    best_f3 = None; best_f3_cal = -1e9
    for nm, kw in f3_cfgs:
        tr = run_level_events("XAUUSD", *ev_f3, cost_mult=1.0, tick_cache=tick_cache, comp_name=nm, **kw)
        m = p6_metrics(tr, "XAUUSD")
        _, n5, pf5 = drop_top5(tr)
        line = fmt_p6(nm, tr, "XAUUSD") + f" drop5%={n5:+.1f}/{pf5:.2f}"
        out.append(line); print(line, flush=True)
        saved[nm] = tr
        if m["net_r"] > 0 and m["calmar"] > best_f3_cal:
            best_f3_cal = m["calmar"]; best_f3 = (nm, kw)
        if m["net_r"] > 0 and "ABL" not in nm:
            for mult in (1.5, 2.0):
                ts_tr = run_level_events("XAUUSD", *ev_f3, cost_mult=mult, tick_cache=tick_cache, comp_name=nm, **kw)
                _, n5s, pf5s = drop_top5(ts_tr)
                ls = fmt_p6(f"{nm}_S{mult:.1f}x", ts_tr, "XAUUSD") + f" drop5%={n5s:+.1f}/{pf5s:.2f}"
                out.append(ls); print(ls, flush=True)
                saved[f"{nm}_S{mult:.1f}x"] = ts_tr

    # ---- F4: KB_SYNTHESIS Exit-First (Asymmetric High-WR + M15 Favourability Cut) ----
    out.append("\n=== F4: KB_SYNTHESIS EXIT-FIRST (ASYMMETRIC HIGH-WR + M15 FAV CUT, XAUUSD) ===")
    for nm, ev_fn, kw in [
        ("F4a_KB_NY_OR15_AsymFav", build_kb_ny_or_events("XAUUSD", 15), dict(fr_f=0.0, sl_f=0.35, tp_f=0.22, tr_s_f=0.08, tr_d_f=0.08, use_m1_fav=0, use_m15_fav=1)),
        ("F4a_KB_NY_OR60_AsymFav", build_kb_ny_or_events("XAUUSD", 60), dict(fr_f=0.0, sl_f=0.40, tp_f=0.25, tr_s_f=0.09, tr_d_f=0.09, use_m1_fav=0, use_m15_fav=1)),
        ("F4b_KB_H1_NR7_AsymFav",  build_kb_nr7_events("XAUUSD"),       dict(fr_f=0.0, sl_f=0.30, tp_f=0.22, tr_s_f=0.07, tr_d_f=0.07, use_m1_fav=0, use_m15_fav=1)),
        ("F4c_KB_H1_Engulf_AsymFav", build_kb_engulfing_events("XAUUSD"), dict(fr_f=0.0, sl_f=0.35, tp_f=0.25, tr_s_f=0.08, tr_d_f=0.08, use_m1_fav=0, use_m15_fav=1)),
    ]:
        tr = run_level_events("XAUUSD", *ev_fn, cost_mult=1.0, tick_cache=tick_cache, comp_name=nm, **kw)
        _, n5, pf5 = drop_top5(tr)
        line = fmt_p6(nm, tr, "XAUUSD") + f" drop5%={n5:+.1f}/{pf5:.2f}"
        out.append(line); print(line, flush=True)
        saved[nm] = tr
        if p6_metrics(tr, "XAUUSD")["net_r"] > 0:
            tr2 = run_level_events("XAUUSD", *ev_fn, cost_mult=2.0, tick_cache=tick_cache, comp_name=nm, **kw)
            l2 = fmt_p6(f"{nm}_S2.0x", tr2, "XAUUSD")
            out.append(l2); print(l2, flush=True); saved[f"{nm}_S2.0x"] = tr2

    # ---- Cross-Asset Check on F1 & Best F3 ----
    out.append("\n=== CROSS-ASSET (USTEC, BTCUSD, XAGUSD) FOR F1 & BEST F3 ===")
    for sym in ("USTEC", "BTCUSD", "XAGUSD"):
        ev_s1 = build_session_liquidity_events(sym)
        tr1 = run_level_events(sym, *ev_s1, fr_f=0.015, sl_f=0.30, tp_f=0.22, tr_s_f=0.07, tr_d_f=0.07,
                               use_m1_fav=1, use_m15_fav=1, cost_mult=1.0, comp_name=f"{sym}_F1")
        l1 = fmt_p6(f"{sym}_F1_SessLiq", tr1, sym)
        out.append(l1); print(l1, flush=True); saved[f"{sym}_F1_SessLiq"] = tr1

        if best_f3 is not None:
            ev_s3 = build_mtf_fractal_events(sym)
            tr3 = run_level_events(sym, *ev_s3, cost_mult=1.0, comp_name=f"{sym}_F3", **best_f3[1])
            l3 = fmt_p6(f"{sym}_{best_f3[0]}", tr3, sym)
            out.append(l3); print(l3, flush=True); saved[f"{sym}_{best_f3[0]}"] = tr3

    with open(os.path.join(P6_RES, "fresh_alpha.txt"), "w", encoding="utf-8") as f:
        f.write("\n".join(out) + "\n")
    with open(os.path.join(P6_DATA, "fresh_alpha.pkl"), "wb") as f:
        pickle.dump(saved, f)
    print(f"[DONE fresh_alpha in {time.time()-t0:.1f}s]", flush=True)


if __name__ == "__main__":
    main()
