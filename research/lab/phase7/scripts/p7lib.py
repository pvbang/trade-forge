"""Phase 7 shared tick-exact simulation & indicator library for Iron Stops (IronEngine.mqh).

100% faithful to ea/QuantumNeon/IronEngine.mqh + StratUtil.mqh (QN_SuTrailTick):
  - MT5-exact indicators on strictly closed (shift-1) bars:
      EMA, MACD(12,26,9 with SMA signal), Wilder Parabolic SAR (with 2-bar clamp),
      Wilder iATR(14), SMA-ATR(14), QN_SuAtrRatio(14,50), Wilder ADX(14), Kaufman ER.
  - Exact QN_IronTargetMin, QN_IronGapAllowed, QN_IronProbMult (0.5x/1.0x/2.0x).
  - Dedicated Numba tick-exact kernel with continuous multi-year state carry-over:
      * Simultaneous positions up to max_pos (default 3) + optional overlap guard
      * Market entry at first tick >= entry_ts (within 60s), spread cap in price units
      * M5-bar-close BE & Chandelier Trail with ABSOLUTE R-multiple lock floor (lockR)
        and market exit (reason=4) if trail/lock level already crossed live bid/ask
      * Exact QN_IronManageAged (mode=1: v1 >12h profit & >75% M15 adverse;
        mode=2: loss/stall-only aged exit for Step 3 research; mode=0: off)
      * Optional Partial TP + BE + runner trail (Step 3 research)
      * Conservative SL-before-TP tick check, US-DST swap + Wed triple swap, comm, stress
      * Full per-trade telemetry (MFE_R, MAE_R, hold_h, exit reason, pass_used, utc_hour)
"""
import os
import sys
import datetime as dt
import numpy as np
from numba import njit

_THIS = os.path.dirname(os.path.abspath(__file__))
_LAB = os.path.dirname(os.path.dirname(_THIS))
for p in (
    os.path.join(_LAB, "scripts"),
    os.path.join(_LAB, "phase3", "scripts"),
    os.path.join(_LAB, "phase4", "scripts"),
    os.path.join(_LAB, "phase5", "scripts"),
    os.path.join(_LAB, "phase6", "scripts"),
):
    if p not in sys.path:
        sys.path.insert(0, p)

from p6lib import (
    COST, TICK_SIZE, YEAR_BOUNDS, YEARS, DAY, HOUR, M5,
    load_tf_bars, load_year_ticks_contig, d1_atr_causal, stress_c,
    p6_metrics, fmt_p6, _dst_table, drop_top5, robust_stats, fmt_robust,
    segment_stats, bootstrap_ci, simulate_portfolio, fmt_portfolio,
    run_lookahead_audit,
)
from p4lib import stitched_summary, metrics_p4

P7_ROOT = os.path.dirname(_THIS)
P7_RES = os.path.join(P7_ROOT, "results")
P7_CHARTS = os.path.join(P7_ROOT, "charts")
for d in (P7_RES, P7_CHARTS):
    os.makedirs(d, exist_ok=True)

IS_LO = YEAR_BOUNDS[2021][0]
IS_HI = YEAR_BOUNDS[2024][1]   # 2021-01-01 .. 2024-12-31
OOS_LO = YEAR_BOUNDS[2025][0]
OOS_HI = YEAR_BOUNDS[2026][1]  # 2025-01-01 .. 2026-12-31

REASON_NAMES = {
    0: "SL",
    1: "TP",
    2: "BE_SL",
    3: "TRAIL_SL",
    4: "TRAIL_MKT",
    5: "AGED",
    6: "EOT",
}


# ==============================================================================
# 1. MT5-FAITHFUL CAUSAL INDICATORS (Numba-accelerated)
# ==============================================================================
@njit(cache=True)
def ema_mt5(x, n):
    m = len(x)
    y = np.empty(m, dtype=np.float64)
    if m == 0:
        return y
    a = 2.0 / (n + 1.0)
    y[0] = x[0]
    for i in range(1, m):
        y[i] = a * x[i] + (1.0 - a) * y[i - 1]
    return y


@njit(cache=True)
def macd_mt5(close, fast=12, slow=26, sig=9):
    m = ema_mt5(close, fast) - ema_mt5(close, slow)
    n = len(m)
    s = np.empty(n, dtype=np.float64)
    acc = 0.0
    for i in range(n):
        acc += m[i]
        if i >= sig:
            acc -= m[i - sig]
            s[i] = acc / sig
        else:
            s[i] = acc / (i + 1)
    return m, s


@njit(cache=True)
def sar_mt5(high, low, step=0.02, maxaf=0.2):
    """Exact MT5 Wilder Parabolic SAR with 2-bar clamp."""
    n = len(high)
    out = np.empty(n, dtype=np.float64)
    if n == 0:
        return out
    up = True
    af = step
    ep = high[0]
    s = low[0]
    out[0] = s
    for i in range(1, n):
        prev_s = s
        s = prev_s + af * (ep - prev_s)
        if up:
            # 2-bar clamp: SAR cannot be above prior 1-2 bars' lows
            if s > low[i - 1]:
                s = low[i - 1]
            if i >= 2 and s > low[i - 2]:
                s = low[i - 2]
            if low[i] < s:
                up = False
                s = ep
                if s < high[i]:
                    s = high[i]
                if s < high[i - 1]:
                    s = high[i - 1]
                ep = low[i]
                af = step
            else:
                if high[i] > ep:
                    ep = high[i]
                    af = af + step
                    if af > maxaf:
                        af = maxaf
        else:
            # 2-bar clamp: SAR cannot be below prior 1-2 bars' highs
            if s < high[i - 1]:
                s = high[i - 1]
            if i >= 2 and s < high[i - 2]:
                s = high[i - 2]
            if high[i] > s:
                up = True
                s = ep
                if s > low[i]:
                    s = low[i]
                if s > low[i - 1]:
                    s = low[i - 1]
                ep = high[i]
                af = step
            else:
                if low[i] < ep:
                    ep = low[i]
                    af = af + step
                    if af > maxaf:
                        af = maxaf
        out[i] = s
    return out


@njit(cache=True)
def atr_wilder(high, low, close, n=14):
    """Exact MT5 iATR (Wilder SMMA of True Range)."""
    m = len(close)
    out = np.full(m, np.nan, dtype=np.float64)
    if m < n + 1:
        return out
    tr = np.empty(m, dtype=np.float64)
    tr[0] = high[0] - low[0]
    for i in range(1, m):
        a = high[i] - low[i]
        b = abs(high[i] - close[i - 1])
        c = abs(low[i] - close[i - 1])
        tr[i] = a if (a >= b and a >= c) else (b if b >= c else c)
    s = 0.0
    for i in range(n):
        s += tr[i]
    out[n - 1] = s / n
    for i in range(n, m):
        out[i] = (out[i - 1] * (n - 1) + tr[i]) / n
    return out


@njit(cache=True)
def atr_sma(high, low, close, n=14):
    """Exact QN_SuAtrSma (simple mean of last n TRs)."""
    m = len(close)
    out = np.full(m, np.nan, dtype=np.float64)
    if m < n + 1:
        return out
    tr = np.empty(m, dtype=np.float64)
    tr[0] = high[0] - low[0]
    for i in range(1, m):
        a = high[i] - low[i]
        b = abs(high[i] - close[i - 1])
        c = abs(low[i] - close[i - 1])
        tr[i] = a if (a >= b and a >= c) else (b if b >= c else c)
    acc = 0.0
    for i in range(1, m):
        acc += tr[i]
        if i > n:
            acc -= tr[i - n]
        if i >= n:
            out[i] = acc / n
    return out


@njit(cache=True)
def atr_ratio_sma(high, low, close, period=14, avg_len=50):
    """Exact QN_SuAtrRatio(tf, shift=1, period=14, avgLen=50)."""
    a = atr_sma(high, low, close, period)
    m = len(a)
    out = np.full(m, np.nan, dtype=np.float64)
    for i in range(period + avg_len, m):
        s = 0.0
        for j in range(1, avg_len + 1):
            s += a[i - j]
        pm = s / avg_len
        if pm > 0.0 and not np.isnan(a[i]):
            out[i] = a[i] / pm
    return out


@njit(cache=True)
def adx_wilder(high, low, close, n=14):
    """Wilder ADX(n) strictly causal."""
    m = len(close)
    out = np.full(m, np.nan, dtype=np.float64)
    if m < 2 * n + 2:
        return out
    tr = np.zeros(m, dtype=np.float64)
    pdm = np.zeros(m, dtype=np.float64)
    mdm = np.zeros(m, dtype=np.float64)
    for i in range(1, m):
        a = high[i] - low[i]
        b = abs(high[i] - close[i - 1])
        c = abs(low[i] - close[i - 1])
        tr[i] = a if (a >= b and a >= c) else (b if b >= c else c)
        up_m = high[i] - high[i - 1]
        dn_m = low[i - 1] - low[i]
        if up_m > dn_m and up_m > 0.0:
            pdm[i] = up_m
        if dn_m > up_m and dn_m > 0.0:
            mdm[i] = dn_m
    str_ = 0.0; sp = 0.0; sm = 0.0
    for i in range(1, n + 1):
        str_ += tr[i]; sp += pdm[i]; sm += mdm[i]
    dx = np.full(m, np.nan, dtype=np.float64)
    for i in range(n, m):
        if i > n:
            str_ = str_ - str_ / n + tr[i]
            sp = sp - sp / n + pdm[i]
            sm = sm - sm / n + mdm[i]
        if str_ > 1e-12:
            pdi = 100.0 * sp / str_
            mdi = 100.0 * sm / str_
            den = pdi + mdi
            dx[i] = 100.0 * abs(pdi - mdi) / den if den > 1e-12 else 0.0
        else:
            dx[i] = 0.0
    s_dx = 0.0
    for i in range(n, 2 * n):
        s_dx += dx[i]
    out[2 * n - 1] = s_dx / n
    for i in range(2 * n, m):
        out[i] = (out[i - 1] * (n - 1) + dx[i]) / n
    return out


@njit(cache=True)
def efficiency_ratio(close, n=20):
    """Kaufman Efficiency Ratio ER(n) in [0, 1]."""
    m = len(close)
    out = np.full(m, np.nan, dtype=np.float64)
    for i in range(n, m):
        chg = abs(close[i] - close[i - n])
        vol = 0.0
        for k in range(i - n + 1, i + 1):
            vol += abs(close[k] - close[k - 1])
        out[i] = (chg / vol) if vol > 1e-12 else 0.0
    return out


def iron_target_min(y, m, d):
    idx = (y % 100) * 365 + m * 31 + 5377 + d
    return ((idx * 73) % 1440) // 30 * 30


def iron_gap_allowed(t30, j):
    """Exact QN_IronGapAllowed (IronEngine.mqh:216-226) checking shifts 1..10."""
    for i in range(1, 11):
        if j - i - 1 < 0:
            continue
        newer = int(t30[j - i])
        older = int(t30[j - i - 1])
        if newer <= 0 or older <= 0:
            continue
        dn = dt.datetime.fromtimestamp(newer / 1000, dt.timezone.utc)
        do = dt.datetime.fromtimestamp(older / 1000, dt.timezone.utc)
        # Monday morning (dow==0 in Python == 1 in MQL) or Friday late (dow==4 in Python == 5 in MQL)
        if (dn.weekday() == 0 and dn.hour <= 6) or (do.weekday() == 4 and do.hour >= 18):
            continue
        if (newer - older) > 9000_000:
            return False
    return True


def iron_prob_mult(side, span, oH, hH, lH, cH, aH, ratioH, c15, cOld, atr15_sma):
    """Exact QN_IronProbMult (IronEngine.mqh:236-259) + QN_SuProbMult (0.5/1.0/2.0)."""
    if atr15_sma <= 0.0 or aH <= 0.0 or c15 <= 0.0 or cOld <= 0.0 or span <= 0.0:
        return 1.0
    if np.isnan(atr15_sma) or np.isnan(aH):
        return 1.0
    f_wick = side * ((hH - max(oH, cH)) - (min(oH, cH) - lH)) / aH
    f_aratio = ratioH if (not np.isnan(ratioH) and ratioH > 0.0) else 1.0
    f_ret16 = float(side) * (c15 - cOld) / atr15_sma
    span_atr = span / atr15_sma
    f_wick = min(max(f_wick, -0.9322), 1.0214)
    f_aratio = min(max(f_aratio, 0.5181), 1.8530)
    f_ret16 = min(max(f_ret16, -3.8819), 6.1359)
    span_atr = min(max(span_atr, 1.0146), 2.0863)
    z = -0.74270 - 0.769537 * f_wick - 0.566330 * f_aratio + 0.026018 * f_ret16 + 0.483683 * span_atr
    z = min(max(z, -20.0), 20.0)
    p = 1.0 / (1.0 + np.exp(-z))
    if p <= 0.3077:
        return 0.5
    if p >= 0.4128:
        return 2.0
    return 1.0


# ==============================================================================
# 2. SYMBOL CONTEXT PRECOMPUTATION (STRICTLY CAUSAL)
# ==============================================================================
def prep_iron_context(symbol="XAUUSD", truncate_ms=None, corrupt_after_ms=None):
    """Build all multi-TF bars & causal indicators for Iron Stops audit/ablation/research.
    Supports mechanical lookahead tests via truncate_ms and corrupt_after_ms.
    """
    m5_raw = load_tf_bars(symbol, "M5")
    m5 = {k: v.copy() for k, v in m5_raw.items()}
    if truncate_ms is not None:
        mask = m5["ts"] <= truncate_ms
        m5 = {k: v[mask] for k, v in m5.items()}
    if corrupt_after_ms is not None:
        cm = m5["ts"] > corrupt_after_ms
        for k in ("o", "h", "l", "c"):
            m5[k] = m5[k].astype(np.float64)
            m5[k][cm] = 99999.0

    from p3lib import resample_m5
    m15 = resample_m5(m5, 15)
    m30 = resample_m5(m5, 30)
    h1 = resample_m5(m5, 60)
    h4 = resample_m5(m5, 240)
    d1 = resample_m5(m5, 1440)

    # M15 indicators
    c15 = m15["c"].astype(np.float64)
    h15 = m15["h"].astype(np.float64)
    l15 = m15["l"].astype(np.float64)
    mm15, ms15 = macd_mt5(c15, 12, 26, 9)
    sar15 = sar_mt5(h15, l15, 0.02, 0.2)
    atr15_w = atr_wilder(h15, l15, c15, 14)
    atr15_s = atr_sma(h15, l15, c15, 14)

    # M30 indicators
    c30 = m30["c"].astype(np.float64)
    h30 = m30["h"].astype(np.float64)
    l30 = m30["l"].astype(np.float64)
    atr30_w = atr_wilder(h30, l30, c30, 14)

    # H1 indicators
    c1h = h1["c"].astype(np.float64)
    h1h = h1["h"].astype(np.float64)
    l1h = h1["l"].astype(np.float64)
    o1h = h1["o"].astype(np.float64)
    atr1h_w = atr_wilder(h1h, l1h, c1h, 14)
    atr1h_s = atr_sma(h1h, l1h, c1h, 14)
    aratio1h = atr_ratio_sma(h1h, l1h, c1h, 14, 50)
    ema50_h1 = ema_mt5(c1h, 50)
    ema200_h1 = ema_mt5(c1h, 200)
    adx_h1 = adx_wilder(h1h, l1h, c1h, 14)
    er_h1 = efficiency_ratio(c1h, 20)

    # H4 indicators
    c4h = h4["c"].astype(np.float64)
    h4h = h4["h"].astype(np.float64)
    l4h = h4["l"].astype(np.float64)
    ema20_h4 = ema_mt5(c4h, 20)
    ema50_h4 = ema_mt5(c4h, 50)
    ema100_h4 = ema_mt5(c4h, 100)
    ema200_h4 = ema_mt5(c4h, 200)
    atr4h_w = atr_wilder(h4h, l4h, c4h, 14)
    adx_h4 = adx_wilder(h4h, l4h, c4h, 14)
    er_h4_14 = efficiency_ratio(c4h, 14)
    er_h4_20 = efficiency_ratio(c4h, 20)

    # D1 indicators
    c1d = d1["c"].astype(np.float64)
    h1d = d1["h"].astype(np.float64)
    l1d = d1["l"].astype(np.float64)
    ema20_d1 = ema_mt5(c1d, 20)
    ema50_d1 = ema_mt5(c1d, 50)
    atr1d_w = atr_wilder(h1d, l1d, c1d, 14)

    return dict(
        symbol=symbol,
        m5=m5, m15=m15, m30=m30, h1=h1, h4=h4, d1=d1,
        mm15=mm15, ms15=ms15, sar15=sar15, atr15_w=atr15_w, atr15_s=atr15_s,
        atr30_w=atr30_w,
        atr1h_w=atr1h_w, atr1h_s=atr1h_s, aratio1h=aratio1h,
        ema50_h1=ema50_h1, ema200_h1=ema200_h1, adx_h1=adx_h1, er_h1=er_h1,
        ema20_h4=ema20_h4, ema50_h4=ema50_h4, ema100_h4=ema100_h4, ema200_h4=ema200_h4,
        atr4h_w=atr4h_w, adx_h4=adx_h4, er_h4_14=er_h4_14, er_h4_20=er_h4_20,
        ema20_d1=ema20_d1, ema50_d1=ema50_d1, atr1d_w=atr1d_w,
    )


# ==============================================================================
# 3. NUMBA CONTINUOUS MULTI-YEAR TICK-EXACT IRON SIMULATOR
# ==============================================================================
@njit(cache=True)
def _sim_iron_chunk(
    # Tick arrays for current year
    ts, bid, ask,
    # M5 & M15 closed-bar arrays (full 6-yr arrays, monotonic ts)
    m5_ts, m5_h, m5_l,
    m15_ts, m15_h, m15_l,
    # Candidate events sorted by entry_ts (only those with entry_ts in [chunk_lo, chunk_hi))
    ev_ts, ev_side, ev_sl, ev_tp, ev_atr15, ev_span, ev_prob, ev_pass, ev_hour,
    # Persistent open-slot state carried across years (length MAX_SLOTS=16)
    st_active, st_entry_ts, st_side, st_entry_px, st_cur_sl, st_cur_tp, st_init_sl,
    st_init_risk, st_atr15, st_mfe_m5, st_mfe_tk, st_mae_tk,
    st_be_done, st_trail_act, st_tp_clr, st_part_done, st_rem_sz, st_part_pnl,
    st_nights, st_next_roll, st_sw_day, st_span, st_prob, st_pass, st_hour,
    # Parameters
    max_pos, allow_overlap, spread_cap_usd,
    use_be, be_r, be_lock_r,
    use_trail, trail_start_r, trail_mult, trail_dist_r, lock_r, remove_tp_on_trail,
    part_frac, part_r, part_move_be, part_be_lock_r,
    aged_mode, aged_sec, aged_adv, aged_max_r,
    max_hold_sec,
    slip_entry, slip_exit, comm_rt, swap_night, extra_spread, triple_swap, dst,
    force_close_end,
    max_out,
):
    """Simulate one year of ticks while carrying open positions seamlessly from prior year."""
    MAX_SLOTS = len(st_active)
    out = np.zeros((max_out, 18), dtype=np.float64)
    # cols:
    #  0: entry_ts, 1: exit_ts, 2: side, 3: entry_px, 4: exit_px,
    #  5: init_sl, 6: init_tp, 7: init_risk, 8: span, 9: prob_mult,
    # 10: R_unweighted, 11: R_weighted, 12: reason, 13: mfe_r, 14: mae_r,
    # 15: nights, 16: pass_used, 17: utc_hour
    nout = 0
    nt = len(ts)
    if nt == 0:
        return out[:0]
    nev = len(ev_ts)
    ev_i = 0
    nm5 = len(m5_ts)
    nm15 = len(m15_ts)
    ndst = len(dst)

    j_m5 = np.searchsorted(m5_ts, ts[0], side="right")
    j_m15 = np.searchsorted(m15_ts, ts[0], side="right")

    for i in range(nt):
        t = ts[i]
        b = float(bid[i])
        a = float(ask[i])
        sp = a - b

        # ------------------------------------------------------------------
        # A. M5-bar-close management (QN_SuTrailTick) BEFORE entries & SL/TP
        # ------------------------------------------------------------------
        if j_m5 < nm5 and t >= m5_ts[j_m5]:
            while j_m5 < nm5 and t >= m5_ts[j_m5]:
                j_m5 += 1
            prev_m5 = j_m5 - 2
            if prev_m5 >= 0:
                bar_t = m5_ts[prev_m5]
                hi1 = m5_h[prev_m5]
                lo1 = m5_l[prev_m5]
                for s in range(MAX_SLOTS):
                    if st_active[s] == 0:
                        continue
                    # MQL: if(barTime < posTime) continue;
                    if bar_t < st_entry_ts[s] - 1000:
                        continue
                    sd = st_side[s]
                    entry = st_entry_px[s]
                    risk = st_init_risk[s]
                    if sd > 0:
                        if hi1 > st_mfe_m5[s]:
                            st_mfe_m5[s] = hi1
                        fav = hi1
                    else:
                        if lo1 < st_mfe_m5[s]:
                            st_mfe_m5[s] = lo1
                        fav = lo1

                    # BE
                    if use_be and st_be_done[s] == 0:
                        reached = (fav >= entry + be_r * risk) if sd > 0 else (fav <= entry - be_r * risk)
                        if reached:
                            cand = entry + (be_lock_r * risk if sd > 0 else -be_lock_r * risk)
                            better = (st_cur_sl[s] <= 0.0 or cand > st_cur_sl[s] + 1e-9) if sd > 0 else (st_cur_sl[s] <= 0.0 or cand < st_cur_sl[s] - 1e-9)
                            if not better:
                                st_be_done[s] = 1
                            else:
                                okd = (cand <= b - 1e-9) if sd > 0 else (cand >= a + 1e-9)
                                if okd:
                                    st_cur_sl[s] = cand
                                    st_be_done[s] = 1

                    # Trail
                    if use_trail:
                        if st_trail_act[s] == 0:
                            reached = (fav >= entry + trail_start_r * risk) if sd > 0 else (fav <= entry - trail_start_r * risk)
                            if reached:
                                st_trail_act[s] = 1
                        closed_now = False
                        atv = st_atr15[s]
                        if st_trail_act[s] == 1 and (atv > 0.0 or trail_dist_r > 0.0):
                            if trail_dist_r > 0.0:
                                dist = trail_dist_r * risk
                                eps = 0.01 * risk
                            else:
                                dist = trail_mult * atv
                                eps = 0.01 * atv
                            cand = (st_mfe_m5[s] - dist) if sd > 0 else (st_mfe_m5[s] + dist)
                            if lock_r > 0.0:
                                flr = entry + sd * lock_r * risk
                                if sd > 0:
                                    if flr > cand:
                                        cand = flr
                                else:
                                    if flr < cand:
                                        cand = flr
                            better = (st_cur_sl[s] <= 0.0 or cand > st_cur_sl[s] + eps) if sd > 0 else (st_cur_sl[s] <= 0.0 or cand < st_cur_sl[s] - eps)
                            if better:
                                okd = (cand <= b - 1e-9) if sd > 0 else (cand >= a + 1e-9)
                                if okd:
                                    st_cur_sl[s] = cand
                                else:
                                    # Close immediately at market (QN|trail-stop)
                                    ex_px = (b - slip_exit) if sd > 0 else (a + slip_exit)
                                    gross = st_part_pnl[s] + st_rem_sz[s] * (ex_px - entry) * sd
                                    pnl = gross - comm_rt - swap_night * st_nights[s] - extra_spread
                                    r_unw = pnl / risk
                                    if nout < max_out:
                                        out[nout, 0] = st_entry_ts[s]; out[nout, 1] = t
                                        out[nout, 2] = sd; out[nout, 3] = entry; out[nout, 4] = ex_px
                                        out[nout, 5] = st_init_sl[s]; out[nout, 6] = st_cur_tp[s]
                                        out[nout, 7] = risk; out[nout, 8] = st_span[s]; out[nout, 9] = st_prob[s]
                                        out[nout, 10] = r_unw; out[nout, 11] = r_unw * st_prob[s]
                                        out[nout, 12] = 4.0
                                        out[nout, 13] = (st_mfe_tk[s] - entry) * sd / risk
                                        out[nout, 14] = (st_mae_tk[s] - entry) * sd / risk
                                        out[nout, 15] = st_nights[s]; out[nout, 16] = st_pass[s]; out[nout, 17] = st_hour[s]
                                        nout += 1
                                    st_active[s] = 0
                                    closed_now = True
                        if (not closed_now) and st_trail_act[s] == 1 and remove_tp_on_trail and st_tp_clr[s] == 0 and st_cur_tp[s] > 0.0:
                            st_cur_tp[s] = 0.0
                            st_tp_clr[s] = 1

        # ------------------------------------------------------------------
        # B. M15-bar-open Aged Exit management (QN_IronManageAged)
        # ------------------------------------------------------------------
        if aged_mode > 0 and j_m15 < nm15 and t >= m15_ts[j_m15]:
            while j_m15 < nm15 and t >= m15_ts[j_m15]:
                j_m15 += 1
            for s in range(MAX_SLOTS):
                if st_active[s] == 0:
                    continue
                age_sec = (t - st_entry_ts[s]) * 0.001
                if age_sec <= aged_sec:
                    continue
                sd = st_side[s]
                entry = st_entry_px[s]
                risk = st_init_risk[s]
                fp = (b - entry) if sd > 0 else (entry - a)
                do_close = False
                if aged_mode == 1:
                    # Exact IronEngine.mqh aged exit: >12h, in profit, sl>0 & tp>0, adverse > 75%
                    if fp > 0.0 and st_cur_sl[s] > 0.0 and st_cur_tp[s] > 0.0:
                        if abs(st_cur_sl[s] - entry) < abs(st_cur_tp[s] - entry) * 5.0:
                            t_end = t - 900_000
                            k0 = np.searchsorted(m15_ts, st_entry_ts[s], side="left")
                            k1 = np.searchsorted(m15_ts, t_end, side="right")
                            adv = 0.0
                            for k in range(k0, k1):
                                rng = m15_h[k] - m15_l[k]
                                if rng <= 0.0:
                                    continue
                                frac = (entry - m15_l[k]) / rng if sd > 0 else (m15_h[k] - entry) / rng
                                if frac < 0.0:
                                    frac = 0.0
                                elif frac > 1.0:
                                    frac = 1.0
                                adv += frac * 900.0
                            if (age_sec if age_sec < adv else adv) > age_sec * aged_adv:
                                do_close = True
                elif aged_mode == 2:
                    # Loss / Stall-only aged exit (NEVER cuts healthy winners!)
                    if fp / risk <= aged_max_r:
                        do_close = True
                if do_close:
                    ex_px = (b - slip_exit) if sd > 0 else (a + slip_exit)
                    gross = st_part_pnl[s] + st_rem_sz[s] * (ex_px - entry) * sd
                    pnl = gross - comm_rt - swap_night * st_nights[s] - extra_spread
                    r_unw = pnl / risk
                    if nout < max_out:
                        out[nout, 0] = st_entry_ts[s]; out[nout, 1] = t
                        out[nout, 2] = sd; out[nout, 3] = entry; out[nout, 4] = ex_px
                        out[nout, 5] = st_init_sl[s]; out[nout, 6] = st_cur_tp[s]
                        out[nout, 7] = risk; out[nout, 8] = st_span[s]; out[nout, 9] = st_prob[s]
                        out[nout, 10] = r_unw; out[nout, 11] = r_unw * st_prob[s]
                        out[nout, 12] = 5.0
                        out[nout, 13] = (st_mfe_tk[s] - entry) * sd / risk
                        out[nout, 14] = (st_mae_tk[s] - entry) * sd / risk
                        out[nout, 15] = st_nights[s]; out[nout, 16] = st_pass[s]; out[nout, 17] = st_hour[s]
                        nout += 1
                    st_active[s] = 0

        # ------------------------------------------------------------------
        # C. Process new entries at first tick >= ev_ts[ev_i] (freshness <= 60s)
        # ------------------------------------------------------------------
        while ev_i < nev and t >= ev_ts[ev_i]:
            ets = ev_ts[ev_i]
            if (t - ets) <= 60_000 and (spread_cap_usd <= 0.0 or sp <= spread_cap_usd):
                # Count open positions
                open_cnt = 0
                for s in range(MAX_SLOTS):
                    if st_active[s] != 0:
                        open_cnt += 1
                if open_cnt < max_pos:
                    sd = int(ev_side[ev_i])
                    entry = (a + slip_entry) if sd > 0 else (b - slip_entry)
                    sl0 = ev_sl[ev_i]
                    tp0 = ev_tp[ev_i]
                    risk = (entry - sl0) if sd > 0 else (sl0 - entry)
                    # Optional overlap check (BL_CountSameSideNearPrice)
                    ov_ok = True
                    if allow_overlap == 0:
                        tol = entry * 0.0005
                        if sp * 5.0 > tol:
                            tol = sp * 5.0
                        for s in range(MAX_SLOTS):
                            if st_active[s] != 0 and st_side[s] == sd:
                                if abs(st_entry_px[s] - entry) <= tol:
                                    ov_ok = False
                                    break
                    if ov_ok and risk > 0.0:
                        # Find free slot
                        dst_s = -1
                        for s in range(MAX_SLOTS):
                            if st_active[s] == 0:
                                dst_s = s
                                break
                        if dst_s >= 0:
                            st_active[dst_s] = 1
                            st_entry_ts[dst_s] = t
                            st_side[dst_s] = sd
                            st_entry_px[dst_s] = entry
                            st_cur_sl[dst_s] = sl0
                            st_cur_tp[dst_s] = tp0
                            st_init_sl[dst_s] = sl0
                            st_init_risk[dst_s] = risk
                            st_atr15[dst_s] = ev_atr15[ev_i]
                            st_mfe_m5[dst_s] = entry
                            st_mfe_tk[dst_s] = entry
                            st_mae_tk[dst_s] = entry
                            st_be_done[dst_s] = 0
                            st_trail_act[dst_s] = 0
                            st_tp_clr[dst_s] = 1 if tp0 <= 0.0 else 0
                            st_part_done[dst_s] = 0
                            st_rem_sz[dst_s] = 1.0
                            st_part_pnl[dst_s] = 0.0
                            st_nights[dst_s] = 0
                            sw_d = int(t // 86400000)
                            h_sw = 21 if (sw_d >= 0 and sw_d < ndst and dst[sw_d] > 0) else 22
                            nr = sw_d * 86400000 + h_sw * 3600000
                            if nr <= t:
                                sw_d += 1
                                h_sw = 21 if (sw_d >= 0 and sw_d < ndst and dst[sw_d] > 0) else 22
                                nr = sw_d * 86400000 + h_sw * 3600000
                            st_sw_day[dst_s] = sw_d
                            st_next_roll[dst_s] = nr
                            st_span[dst_s] = ev_span[ev_i]
                            st_prob[dst_s] = ev_prob[ev_i]
                            st_pass[dst_s] = ev_pass[ev_i]
                            st_hour[dst_s] = ev_hour[ev_i]
            ev_i += 1

        # ------------------------------------------------------------------
        # D. Tick-level Swap, MFE/MAE, Partial TP, SL, TP, MaxHold checks
        # ------------------------------------------------------------------
        for s in range(MAX_SLOTS):
            if st_active[s] == 0:
                continue
            sd = st_side[s]
            entry = st_entry_px[s]
            risk = st_init_risk[s]

            # Swap rollover
            while t >= st_next_roll[s]:
                sw_d = st_sw_day[s]
                if triple_swap > 0.5 and ((sw_d + 3) % 7) == 2:
                    st_nights[s] += 3
                else:
                    st_nights[s] += 1
                sw_d += 1
                st_sw_day[s] = sw_d
                h_sw = 21 if (sw_d >= 0 and sw_d < ndst and dst[sw_d] > 0) else 22
                st_next_roll[s] = sw_d * 86400000 + h_sw * 3600000

            # Tick-level MFE / MAE
            if sd > 0:
                if b > st_mfe_tk[s]:
                    st_mfe_tk[s] = b
                if b < st_mae_tk[s]:
                    st_mae_tk[s] = b
            else:
                if a < st_mfe_tk[s]:
                    st_mfe_tk[s] = a
                if a > st_mae_tk[s]:
                    st_mae_tk[s] = a

            # Conservative SL check FIRST
            hit_sl = (b <= st_cur_sl[s]) if sd > 0 else (a >= st_cur_sl[s])
            if hit_sl:
                ex_px = (st_cur_sl[s] - slip_exit) if sd > 0 else (st_cur_sl[s] + slip_exit)
                gross = st_part_pnl[s] + st_rem_sz[s] * (ex_px - entry) * sd
                pnl = gross - comm_rt - swap_night * st_nights[s] - extra_spread
                r_unw = pnl / risk
                if st_trail_act[s] == 1:
                    rsn = 3.0
                elif st_be_done[s] == 1 and ((st_cur_sl[s] - entry) * sd >= -1e-6):
                    rsn = 2.0
                else:
                    rsn = 0.0
                if nout < max_out:
                    out[nout, 0] = st_entry_ts[s]; out[nout, 1] = t
                    out[nout, 2] = sd; out[nout, 3] = entry; out[nout, 4] = ex_px
                    out[nout, 5] = st_init_sl[s]; out[nout, 6] = st_cur_tp[s]
                    out[nout, 7] = risk; out[nout, 8] = st_span[s]; out[nout, 9] = st_prob[s]
                    out[nout, 10] = r_unw; out[nout, 11] = r_unw * st_prob[s]
                    out[nout, 12] = rsn
                    out[nout, 13] = (st_mfe_tk[s] - entry) * sd / risk
                    out[nout, 14] = (st_mae_tk[s] - entry) * sd / risk
                    out[nout, 15] = st_nights[s]; out[nout, 16] = st_pass[s]; out[nout, 17] = st_hour[s]
                    nout += 1
                st_active[s] = 0
                continue

            # Optional Partial TP
            if part_frac > 0.0 and st_part_done[s] == 0:
                p_px = entry + sd * part_r * risk
                hit_p = (b >= p_px) if sd > 0 else (a <= p_px)
                if hit_p:
                    st_part_pnl[s] = part_frac * (p_px - entry) * sd
                    st_rem_sz[s] = 1.0 - part_frac
                    st_part_done[s] = 1
                    if part_move_be:
                        cand = entry + sd * part_be_lock_r * risk
                        better = (cand > st_cur_sl[s] + 1e-9) if sd > 0 else (cand < st_cur_sl[s] - 1e-9)
                        okd = (cand <= b - 1e-9) if sd > 0 else (cand >= a + 1e-9)
                        if better and okd:
                            st_cur_sl[s] = cand
                            st_be_done[s] = 1

            # TP check
            if st_cur_tp[s] > 0.0:
                hit_tp = (b >= st_cur_tp[s]) if sd > 0 else (a <= st_cur_tp[s])
                if hit_tp:
                    ex_px = st_cur_tp[s]
                    gross = st_part_pnl[s] + st_rem_sz[s] * (ex_px - entry) * sd
                    pnl = gross - comm_rt - swap_night * st_nights[s] - extra_spread
                    r_unw = pnl / risk
                    if nout < max_out:
                        out[nout, 0] = st_entry_ts[s]; out[nout, 1] = t
                        out[nout, 2] = sd; out[nout, 3] = entry; out[nout, 4] = ex_px
                        out[nout, 5] = st_init_sl[s]; out[nout, 6] = st_cur_tp[s]
                        out[nout, 7] = risk; out[nout, 8] = st_span[s]; out[nout, 9] = st_prob[s]
                        out[nout, 10] = r_unw; out[nout, 11] = r_unw * st_prob[s]
                        out[nout, 12] = 1.0
                        out[nout, 13] = (st_mfe_tk[s] - entry) * sd / risk
                        out[nout, 14] = (st_mae_tk[s] - entry) * sd / risk
                        out[nout, 15] = st_nights[s]; out[nout, 16] = st_pass[s]; out[nout, 17] = st_hour[s]
                        nout += 1
                    st_active[s] = 0
                    continue

            # Optional hard max_hold_sec
            if max_hold_sec > 0.0 and (t - st_entry_ts[s]) * 0.001 >= max_hold_sec:
                ex_px = (b - slip_exit) if sd > 0 else (a + slip_exit)
                gross = st_part_pnl[s] + st_rem_sz[s] * (ex_px - entry) * sd
                pnl = gross - comm_rt - swap_night * st_nights[s] - extra_spread
                r_unw = pnl / risk
                if nout < max_out:
                    out[nout, 0] = st_entry_ts[s]; out[nout, 1] = t
                    out[nout, 2] = sd; out[nout, 3] = entry; out[nout, 4] = ex_px
                    out[nout, 5] = st_init_sl[s]; out[nout, 6] = st_cur_tp[s]
                    out[nout, 7] = risk; out[nout, 8] = st_span[s]; out[nout, 9] = st_prob[s]
                    out[nout, 10] = r_unw; out[nout, 11] = r_unw * st_prob[s]
                    out[nout, 12] = 6.0
                    out[nout, 13] = (st_mfe_tk[s] - entry) * sd / risk
                    out[nout, 14] = (st_mae_tk[s] - entry) * sd / risk
                    out[nout, 15] = st_nights[s]; out[nout, 16] = st_pass[s]; out[nout, 17] = st_hour[s]
                    nout += 1
                st_active[s] = 0

    # End-of-test close on final chunk
    if force_close_end:
        t = ts[nt - 1]
        b = float(bid[nt - 1])
        a = float(ask[nt - 1])
        for s in range(MAX_SLOTS):
            if st_active[s] == 0:
                continue
            sd = st_side[s]
            entry = st_entry_px[s]
            risk = st_init_risk[s]
            ex_px = (b - slip_exit) if sd > 0 else (a + slip_exit)
            gross = st_part_pnl[s] + st_rem_sz[s] * (ex_px - entry) * sd
            pnl = gross - comm_rt - swap_night * st_nights[s] - extra_spread
            r_unw = pnl / risk
            if nout < max_out:
                out[nout, 0] = st_entry_ts[s]; out[nout, 1] = t
                out[nout, 2] = sd; out[nout, 3] = entry; out[nout, 4] = ex_px
                out[nout, 5] = st_init_sl[s]; out[nout, 6] = st_cur_tp[s]
                out[nout, 7] = risk; out[nout, 8] = st_span[s]; out[nout, 9] = st_prob[s]
                out[nout, 10] = r_unw; out[nout, 11] = r_unw * st_prob[s]
                out[nout, 12] = 6.0
                out[nout, 13] = (st_mfe_tk[s] - entry) * sd / risk
                out[nout, 14] = (st_mae_tk[s] - entry) * sd / risk
                out[nout, 15] = st_nights[s]; out[nout, 16] = st_pass[s]; out[nout, 17] = st_hour[s]
                nout += 1
            st_active[s] = 0

    return out[:nout]


def sim_iron_events(
    ctx,
    events,
    symbol="XAUUSD",
    years=(2021, 2022, 2023, 2024, 2025, 2026),
    cost_mult=1.0,
    use_prob_mult=False,
    max_pos=3,
    allow_overlap=False,
    spread_cap_usd=0.80,
    use_be=True,
    be_r=2.0,
    be_lock_r=0.0,
    use_trail=True,
    trail_start_r=3.5,
    trail_mult=0.8,
    trail_dist_r=0.0,
    lock_r=1.5,
    remove_tp_on_trail=True,
    part_frac=0.0,
    part_r=1.5,
    part_move_be=True,
    part_be_lock_r=0.0,
    aged_mode=1,
    aged_sec=43200.0,
    aged_adv=0.75,
    aged_max_r=0.0,
    max_hold_sec=0.0,
    tick_cache=None,
    truncate_ms=None,
    corrupt_after_ms=None,
):
    """Run tick-exact continuous multi-year Iron simulation and return list of trade dicts."""
    if not events:
        return []
    ev_ts = np.array([e["entry_ts"] for e in events], dtype=np.int64)
    order = np.argsort(ev_ts, kind="mergesort")
    ev_ts = ev_ts[order]
    ev_side = np.array([events[i]["side"] for i in order], dtype=np.int8)
    ev_sl = np.array([events[i]["sl"] for i in order], dtype=np.float64)
    ev_tp = np.array([events[i]["tp"] for i in order], dtype=np.float64)
    ev_atr15 = np.array([events[i]["atr15"] for i in order], dtype=np.float64)
    ev_span = np.array([events[i]["span"] for i in order], dtype=np.float64)
    ev_prob = np.array([events[i]["prob_mult"] if use_prob_mult else 1.0 for i in order], dtype=np.float64)
    ev_pass = np.array([events[i].get("pass_used", 0) for i in order], dtype=np.float64)
    ev_hour = np.array([events[i].get("utc_hour", 0) for i in order], dtype=np.float64)

    m5_ts = np.ascontiguousarray(ctx["m5"]["ts"], dtype=np.int64)
    m5_h = np.ascontiguousarray(ctx["m5"]["h"], dtype=np.float64)
    m5_l = np.ascontiguousarray(ctx["m5"]["l"], dtype=np.float64)
    m15_ts = np.ascontiguousarray(ctx["m15"]["ts"], dtype=np.int64)
    m15_h = np.ascontiguousarray(ctx["m15"]["h"], dtype=np.float64)
    m15_l = np.ascontiguousarray(ctx["m15"]["l"], dtype=np.float64)

    c = stress_c(symbol, cost_mult) if cost_mult != 1.0 else dict(COST[symbol])
    dst = _dst_table()

    # Persistent slot state across years
    MS = 16
    st_active = np.zeros(MS, dtype=np.int8)
    st_entry_ts = np.zeros(MS, dtype=np.int64)
    st_side = np.zeros(MS, dtype=np.int8)
    st_entry_px = np.zeros(MS, dtype=np.float64)
    st_cur_sl = np.zeros(MS, dtype=np.float64)
    st_cur_tp = np.zeros(MS, dtype=np.float64)
    st_init_sl = np.zeros(MS, dtype=np.float64)
    st_init_risk = np.zeros(MS, dtype=np.float64)
    st_atr15 = np.zeros(MS, dtype=np.float64)
    st_mfe_m5 = np.zeros(MS, dtype=np.float64)
    st_mfe_tk = np.zeros(MS, dtype=np.float64)
    st_mae_tk = np.zeros(MS, dtype=np.float64)
    st_be_done = np.zeros(MS, dtype=np.int8)
    st_trail_act = np.zeros(MS, dtype=np.int8)
    st_tp_clr = np.zeros(MS, dtype=np.int8)
    st_part_done = np.zeros(MS, dtype=np.int8)
    st_rem_sz = np.ones(MS, dtype=np.float64)
    st_part_pnl = np.zeros(MS, dtype=np.float64)
    st_nights = np.zeros(MS, dtype=np.int32)
    st_next_roll = np.zeros(MS, dtype=np.int64)
    st_sw_day = np.zeros(MS, dtype=np.int32)
    st_span = np.zeros(MS, dtype=np.float64)
    st_prob = np.ones(MS, dtype=np.float64)
    st_pass = np.zeros(MS, dtype=np.float64)
    st_hour = np.zeros(MS, dtype=np.float64)

    trades = []
    yr_list = list(years)
    for idx_y, yr in enumerate(yr_list):
        if tick_cache is not None and (symbol, yr) in tick_cache:
            ts, bid, ask = tick_cache[(symbol, yr)]
        else:
            tk = load_year_ticks_contig(symbol, yr)
            if tk is None:
                continue
            ts, bid, ask = tk
            if tick_cache is not None:
                tick_cache[(symbol, yr)] = (ts, bid, ask)

        if truncate_ms is not None:
            if ts[0] > truncate_ms:
                continue
            if ts[-1] > truncate_ms:
                m = ts <= truncate_ms
                ts, bid, ask = np.ascontiguousarray(ts[m]), np.ascontiguousarray(bid[m]), np.ascontiguousarray(ask[m])
        if corrupt_after_ms is not None and ts[-1] > corrupt_after_ms:
            bid = bid.copy()
            ask = ask.copy()
            cm = ts > corrupt_after_ms
            bid[cm] = np.float32(99999.0)
            ask[cm] = np.float32(99999.5)
        if len(ts) == 0:
            continue

        ylo, yhi = YEAR_BOUNDS[yr]
        # Events falling within this tick chunk's timestamp range
        keep = (ev_ts >= ts[0]) & (ev_ts <= ts[-1])
        is_last = (idx_y == len(yr_list) - 1) or (truncate_ms is not None and ts[-1] >= truncate_ms)

        arr = _sim_iron_chunk(
            ts, bid, ask,
            m5_ts, m5_h, m5_l, m15_ts, m15_h, m15_l,
            ev_ts[keep], ev_side[keep], ev_sl[keep], ev_tp[keep],
            ev_atr15[keep], ev_span[keep], ev_prob[keep], ev_pass[keep], ev_hour[keep],
            st_active, st_entry_ts, st_side, st_entry_px, st_cur_sl, st_cur_tp, st_init_sl,
            st_init_risk, st_atr15, st_mfe_m5, st_mfe_tk, st_mae_tk,
            st_be_done, st_trail_act, st_tp_clr, st_part_done, st_rem_sz, st_part_pnl,
            st_nights, st_next_roll, st_sw_day, st_span, st_prob, st_pass, st_hour,
            int(max_pos), 1 if allow_overlap else 0, float(spread_cap_usd),
            bool(use_be), float(be_r), float(be_lock_r),
            bool(use_trail), float(trail_start_r), float(trail_mult), float(trail_dist_r),
            float(lock_r), bool(remove_tp_on_trail),
            float(part_frac), float(part_r), bool(part_move_be), float(part_be_lock_r),
            int(aged_mode), float(aged_sec), float(aged_adv), float(aged_max_r),
            float(max_hold_sec),
            float(c["slip_entry"]), float(c["slip_exit"]), float(c["comm_round_turn"]),
            float(c["swap_night"]), float(c.get("extra_spread", 0.0)), float(c.get("triple_swap", 1)),
            dst, bool(is_last),
            max(int(keep.sum()) + 32, 64),
        )
        for k in range(len(arr)):
            r = arr[k]
            r_val = float(r[11]) if use_prob_mult else float(r[10])
            trades.append(dict(
                entry_ts=int(r[0]),
                exit_ts=int(r[1]),
                side=int(r[2]),
                entry=float(r[3]),
                exit=float(r[4]),
                sl=float(r[5]),
                tp=float(r[6]),
                risk=float(r[7]),
                span=float(r[8]),
                prob_mult=float(r[9]),
                R_unweighted=float(r[10]),
                R_weighted=float(r[11]),
                R=r_val,
                reason=int(r[12]),
                mfe_r=float(r[13]),
                mae_r=float(r[14]),
                nights=float(r[15]),
                hold_h=(float(r[1]) - float(r[0])) / 3600000.0,
                pass_used=int(r[16]),
                utc_hour=int(r[17]),
                symbol=symbol,
            ))
    return trades


# ==============================================================================
# 4. EXACT IRON V1 EVENT BUILDER (100% IronEngine.mqh PARITY)
# ==============================================================================
def build_iron_v1_events(
    ctx,
    h4_filter=True,
    gap_guard=True,
    dir_mode="v1_3pass",
    trend_mode="h4_ema50_200",
    sl_span=1.5,
    tp_r=4.0,
    schedule_mode="hash",
    fixed_minutes=None,
    random_day_map=None,
):
    """Build strictly causal Iron Stops entry events on M30 bar opens.

    schedule_mode:
      - 'hash': exact QN_IronTargetMin(utc_date)
      - 'fixed': trigger on UTC minutes-of-day in fixed_minutes (set of ints)
      - 'random_map': trigger when mod == random_day_map[(y, m, d)]
      - 'all_m30': evaluate every M30 bar (for event-driven strategies with cooldown)
    dir_mode:
      - 'v1_3pass': exact IronEngine.mqh 3-pass (MACD+SAR -> MACD -> SAR)
      - 'pass0_strict': ONLY when MACD AND SAR both agree
      - 'macd_only': M15 MACD contrarian only (no SAR)
      - 'sar_only': M15 SAR only (no MACD)
      - 'pure_trend': ignore M15 MACD/SAR; always take trend direction
      - 'macd_cross': simple main > sig (buy) / main < sig (sell)
    trend_mode:
      - 'none', 'h4_ema50_200', 'h4_ema20_50', 'h1_ema50_200', 'd1_ema20_50',
        'h4_close_ema100', 'h4_close_ema200', 'dual_h4_d1'
    """
    m30 = ctx["m30"]
    m15 = ctx["m15"]
    h1 = ctx["h1"]
    h4 = ctx["h4"]
    d1 = ctx["d1"]

    t30 = m30["ts"]; o30 = m30["o"]; h30 = m30["h"]; l30 = m30["l"]
    t15 = m15["ts"]; c15 = m15["c"]
    t1h = h1["ts"]; o1h = h1["o"]; h1h = h1["h"]; l1h = h1["l"]; c1h = h1["c"]
    t4h = h4["ts"]; c4h = h4["c"]
    t1d = d1["ts"]

    mm15 = ctx["mm15"]; ms15 = ctx["ms15"]; sar15 = ctx["sar15"]
    atr15_w = ctx["atr15_w"]; atr15_s = ctx["atr15_s"]
    atr1h_s = ctx["atr1h_s"]; aratio1h = ctx["aratio1h"]
    ema20_h4 = ctx["ema20_h4"]; ema50_h4 = ctx["ema50_h4"]
    ema100_h4 = ctx["ema100_h4"]; ema200_h4 = ctx["ema200_h4"]
    ema50_h1 = ctx["ema50_h1"]; ema200_h1 = ctx["ema200_h1"]
    ema20_d1 = ctx["ema20_d1"]; ema50_d1 = ctx["ema50_d1"]

    mod = ((t30 % DAY) // 60000).astype(np.int32)
    m15_close_t = t15 + 15 * 60000
    h1_close_t = t1h + HOUR
    h4_close_t = t4h + 4 * HOUR
    d1_close_t = t1d + DAY

    events = []
    for j in range(12, len(t30)):
        t = int(t30[j])
        d = dt.datetime.fromtimestamp(t / 1000, dt.timezone.utc)
        if schedule_mode == "hash":
            if int(mod[j]) != iron_target_min(d.year, d.month, d.day):
                continue
        elif schedule_mode == "fixed":
            if int(mod[j]) not in fixed_minutes:
                continue
        elif schedule_mode == "random_map":
            tgt = random_day_map.get((d.year, d.month, d.day), -1)
            if int(mod[j]) != tgt:
                continue
        elif schedule_mode == "all_m30":
            pass

        if gap_guard and not iron_gap_allowed(t30, j):
            continue

        # Strictly closed M15 bar (shift 1)
        i15 = int(np.searchsorted(m15_close_t, t, side="right")) - 1
        if i15 < 20 or np.isnan(atr15_w[i15]):
            continue

        # Trend filter (strictly closed higher-TF bar)
        i4 = int(np.searchsorted(h4_close_t, t, side="right")) - 1
        i1 = int(np.searchsorted(h1_close_t, t, side="right")) - 1
        id1 = int(np.searchsorted(d1_close_t, t, side="right")) - 1
        if i4 < 1 or i1 < 1 or id1 < 1:
            continue

        tr_dir = 0
        if not h4_filter or trend_mode == "none":
            tr_dir = 0
        elif trend_mode == "h4_ema50_200":
            tr_dir = 1 if ema50_h4[i4] > ema200_h4[i4] else (-1 if ema50_h4[i4] < ema200_h4[i4] else 0)
        elif trend_mode == "h4_ema20_50":
            tr_dir = 1 if ema20_h4[i4] > ema50_h4[i4] else (-1 if ema20_h4[i4] < ema50_h4[i4] else 0)
        elif trend_mode == "h1_ema50_200":
            tr_dir = 1 if ema50_h1[i1] > ema200_h1[i1] else (-1 if ema50_h1[i1] < ema200_h1[i1] else 0)
        elif trend_mode == "d1_ema20_50":
            tr_dir = 1 if ema20_d1[id1] > ema50_d1[id1] else (-1 if ema20_d1[id1] < ema50_d1[id1] else 0)
        elif trend_mode == "h4_close_ema100":
            tr_dir = 1 if c4h[i4] > ema100_h4[i4] else (-1 if c4h[i4] < ema100_h4[i4] else 0)
        elif trend_mode == "h4_close_ema200":
            tr_dir = 1 if c4h[i4] > ema200_h4[i4] else (-1 if c4h[i4] < ema200_h4[i4] else 0)
        elif trend_mode == "dual_h4_d1":
            d4 = 1 if ema20_h4[i4] > ema50_h4[i4] else -1
            dd = 1 if ema20_d1[id1] > ema50_d1[id1] else -1
            tr_dir = d4 if d4 == dd else 99  # 99 = block

        if tr_dir == 99:
            continue

        # Direction
        main = mm15[i15]; sig = ms15[i15]; sr = sar15[i15]; cl = c15[i15]
        buy_m = (sig < main and main < 0.0)
        sell_m = (main < sig and main > 0.0)
        side = 0
        pass_used = -1
        if dir_mode == "v1_3pass":
            if buy_m and sr < cl:
                side = 1; pass_used = 0
            elif sell_m and cl < sr:
                side = -1; pass_used = 0
            elif buy_m:
                side = 1; pass_used = 1
            elif sell_m:
                side = -1; pass_used = 1
            elif sr < cl:
                side = 1; pass_used = 2
            elif cl < sr:
                side = -1; pass_used = 2
        elif dir_mode == "pass0_strict":
            if buy_m and sr < cl:
                side = 1; pass_used = 0
            elif sell_m and cl < sr:
                side = -1; pass_used = 0
        elif dir_mode == "macd_only":
            if buy_m:
                side = 1; pass_used = 1
            elif sell_m:
                side = -1; pass_used = 1
        elif dir_mode == "sar_only":
            if sr < cl:
                side = 1; pass_used = 2
            elif cl < sr:
                side = -1; pass_used = 2
        elif dir_mode == "pure_trend":
            if tr_dir in (1, -1):
                side = tr_dir; pass_used = 3
        elif dir_mode == "macd_cross":
            if main > sig:
                side = 1; pass_used = 4
            elif main < sig:
                side = -1; pass_used = 4

        if side == 0:
            continue
        if h4_filter and trend_mode != "none" and tr_dir != 0 and side != tr_dir:
            continue

        # Span: mean(H - L) of M30 shifts 2..9 -> indices j-9 .. j-2 inclusive
        span = float(np.mean(h30[j - 9:j - 1] - l30[j - 9:j - 1]))
        if span <= 0.0:
            continue
        base = float(o30[j])
        sl = base - side * sl_span * span
        tp = base + side * (sl_span * tp_r) * span if tp_r > 0 else 0.0

        # Exact QN_IronProbMult
        cOld = c15[i15 - 16] if i15 >= 16 else c15[0]
        pm = iron_prob_mult(
            side, span,
            float(o1h[i1]), float(h1h[i1]), float(l1h[i1]), float(c1h[i1]),
            float(atr1h_s[i1]), float(aratio1h[i1]),
            float(cl), float(cOld), float(atr15_s[i15]),
        )

        events.append(dict(
            entry_ts=t, side=side, sl=sl, tp=tp,
            atr15=float(atr15_w[i15]), span=span, prob_mult=pm,
            pass_used=pass_used, utc_hour=d.hour,
            j30=j, i15=i15, i1=i1, i4=i4, id1=id1,
        ))
    return events


# ==============================================================================
# 5. REPORTING & HELPER METRICS
# ==============================================================================
def split_is_oos(trades):
    tr_is = [t for t in trades if IS_LO <= t["entry_ts"] < IS_HI]
    tr_oos = [t for t in trades if OOS_LO <= t["entry_ts"] < OOS_HI]
    return tr_is, tr_oos


def brief_stats(trades):
    if not trades:
        return dict(n=0, wr=0.0, pf=0.0, net=0.0, ann=0.0, dd=0.0, cal=0.0, cl=0, posm=0.0, rr=0.0, hold_h=0.0)
    tr = sorted(trades, key=lambda x: x["exit_ts"])
    R = np.array([t["R"] for t in tr], dtype=np.float64)
    w = R[R > 0]; l = R[R <= 0]
    gp = float(w.sum()); gl = float(-l.sum())
    pf = gp / gl if gl > 1e-12 else (99.0 if gp > 0 else 0.0)
    wr = 100.0 * len(w) / len(R)
    avg_w = float(w.mean()) if len(w) else 0.0
    avg_l = float(-l.mean()) if len(l) else 0.0
    rr = avg_w / avg_l if avg_l > 1e-12 else 0.0
    m = metrics_p4(tr)
    hold_h = float(np.mean([t.get("hold_h", (t["exit_ts"] - t["entry_ts"]) / 3600000.0) for t in tr]))
    return dict(
        n=len(tr), wr=wr, pf=pf, net=float(R.sum()), ann=m["annual_netr"],
        dd=m["maxdd_r"], cal=m["calmar"], cl=m["max_cl"], posm=m["pos_months_pct"],
        rr=rr, hold_h=hold_h, worstm=m["worst_month_r"], years=m["years"],
    )


def fmt_is_oos_row(name, trades):
    tr_is, tr_oos = split_is_oos(trades)
    s_all = brief_stats(trades)
    s_is = brief_stats(tr_is)
    s_oos = brief_stats(tr_oos)
    pos_y = sum(1 for y in YEARS if s_all.get("years", {}).get(y, {}).get("net_r", 0.0) > 0)
    y23 = s_all.get("years", {}).get(2023, {}).get("net_r", 0.0)
    return (
        f"{name:34s} | "
        f"IS(21-24): n={s_is['n']:4d} PF={s_is['pf']:4.2f} Net={s_is['net']:+6.1f} DD={s_is['dd']:4.1f} CL={s_is['cl']:2d} y23={y23:+5.1f} | "
        f"OOS(25-26): n={s_oos['n']:3d} PF={s_oos['pf']:4.2f} Net={s_oos['net']:+6.1f} | "
        f"ALL: n={s_all['n']:4d} WR={s_all['wr']:4.1f}% RR={s_all['rr']:.2f} PF={s_all['pf']:4.2f} "
        f"Net={s_all['net']:+6.1f} DD={s_all['dd']:4.1f} Cal={s_all['cal']:4.2f} PosM={s_all['posm']:3.0f}% CL={s_all['cl']:2d} PosY={pos_y}/6 Hold={s_all['hold_h']:.1f}h"
    )
