"""Phase 9 — Axis 4: Multi-Step State Machines v2 & Zero-Risk Pyramiding (SM-A / SM-B / SM-C v2).

Fixes all crude Phase 4 `p4_statemachines.py` limitations (no 2.5R TP cap, no 8-12h hold cap,
adds Dual H4+D1 alignment, tight LTF structural SL, and Exit Lab E1..E6 including E6 0-Risk Pyramiding):
  SM-A v2: HTF-Aligned Liquidity Sweep (Asia/London/PDL-PDH/H1-Swing) -> Displacement/FVG -> Tight SL + Runner
  SM-B v2: Multi-TF Volatility Squeeze/NR4/NR7 Coil (H1/H4/D1) -> LTF M15 Tight-SL Breakout -> Multi-Day Runner
  SM-C v2: Trend-Day Detection (IB break + Session VWAP + XAU/XAG alignment) -> Shallow Pullback + E6 Pyramiding

Saves results -> phase9/results/p9_axis4_statemachines_v2.{txt,pkl}.
"""
import os
import sys
import time
import pickle
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p9lib import (
    P9_RES, YEARS, DAY, HOUR, M5, M15,
    load_tf_bars, load_year_ticks_contig, _dst_table,
    sim_events_p9, exit_cfg, EXIT_LAB_PRESETS, convex_metrics, fmt_convex_row,
)
from p7lib import ema_mt5, atr_wilder
from p9_axis3_kb_highrr import _dual_trend_map, _pack


# ------------------------------------------------------------------------------
# SM-A v2: HTF-Aligned Session/PDL-PDH Liquidity Sweep -> Displacement -> Entry
# ------------------------------------------------------------------------------
def build_sma_v2(m15, h4, d1, disp_k=1.0, entry_mode="market"):
    t = m15["ts"].astype(np.int64)
    o, h, l, c = m15["o"], m15["h"], m15["l"], m15["c"]
    a = atr_wilder(h, l, c, 14)
    dec_ts = t + M15
    tdir = _dual_trend_map(h4, d1, dec_ts)

    # Compute causal Asia session (00:00-07:00 UTC) H/L and Previous Day H/L
    td = d1["ts"].astype(np.int64) + DAY
    dh, dl = d1["h"], d1["l"]
    jd = np.searchsorted(td, dec_ts, side="right") - 1

    et, sd, sl, ref, tr, ex, ok = [], [], [], [], [], [], []
    asia_hi = -1.0; asia_lo = 1e18; cur_day = -1
    sweep_state = 0  # +1 bull sweep armed, -1 bear sweep armed
    sweep_ext = 0.0; sweep_bar = -100

    for i in range(25, len(t) - 1):
        day_i = int(t[i] // DAY)
        uh = int((t[i] // HOUR) % 24)
        if day_i != cur_day:
            cur_day = day_i
            asia_hi = -1.0; asia_lo = 1e18
            sweep_state = 0
        if 0 <= uh < 7:
            if h[i] > asia_hi: asia_hi = h[i]
            if l[i] < asia_lo: asia_lo = l[i]
            continue
        if uh >= 20 or not np.isfinite(a[i]) or a[i] <= 0.5 or jd[i] < 1:
            continue

        d = tdir[i]
        if d == 0:
            sweep_state = 0
            continue
        pdh = dh[jd[i]]; pdl = dl[jd[i]]

        # State 1: Detect HTF-aligned liquidity sweep (wick below Asia Low or PDL in uptrend; mirror downtrend)
        if d > 0:
            key_lo = min(asia_lo, pdl) if asia_lo < 1e17 else pdl
            if l[i] < key_lo or (asia_lo < 1e17 and l[i] < asia_lo):
                sweep_state = 1
                sweep_ext = l[i] if sweep_state != 1 else min(sweep_ext, l[i])
                sweep_bar = i
            # State 2: Displacement within 4 bars after sweep
            if sweep_state == 1 and 0 <= (i - sweep_bar) <= 4:
                body = c[i] - o[i]
                if body >= disp_k * a[i] and c[i] > h[i - 1]:
                    sl_px = min(sweep_ext, l[i]) - 0.15 * a[i]
                    if entry_mode == "market":
                        if 2.50 <= (c[i] - sl_px) <= c[i] * 0.0045:
                            et.append(dec_ts[i]); sd.append(1); sl.append(sl_px); ref.append(c[i])
                            tr.append(0.0); ex.append(0); ok.append(0)
                    else:
                        # Limit at 50% of displacement candle
                        lim = o[i] + 0.5 * body
                        if 2.50 <= (lim - sl_px) <= c[i] * 0.0040:
                            et.append(dec_ts[i]); sd.append(1); sl.append(sl_px); ref.append(lim)
                            tr.append(lim); ex.append(dec_ts[i] + 12 * M15); ok.append(2)
                    sweep_state = 0
        else:
            key_hi = max(asia_hi, pdh) if asia_hi > 0 else pdh
            if h[i] > key_hi or (asia_hi > 0 and h[i] > asia_hi):
                sweep_state = -1
                sweep_ext = h[i] if sweep_state != -1 else max(sweep_ext, h[i])
                sweep_bar = i
            if sweep_state == -1 and 0 <= (i - sweep_bar) <= 4:
                body = o[i] - c[i]
                if body >= disp_k * a[i] and c[i] < l[i - 1]:
                    sl_px = max(sweep_ext, h[i]) + 0.15 * a[i]
                    if entry_mode == "market":
                        if 2.50 <= (sl_px - c[i]) <= c[i] * 0.0045:
                            et.append(dec_ts[i]); sd.append(-1); sl.append(sl_px); ref.append(c[i])
                            tr.append(0.0); ex.append(0); ok.append(0)
                    else:
                        lim = o[i] - 0.5 * body
                        if 2.50 <= (sl_px - lim) <= c[i] * 0.0040:
                            et.append(dec_ts[i]); sd.append(-1); sl.append(sl_px); ref.append(lim)
                            tr.append(lim); ex.append(dec_ts[i] + 12 * M15); ok.append(2)
                    sweep_state = 0
    return _pack(et, sd, sl, ref, tr, ex, ok)


# ------------------------------------------------------------------------------
# SM-B v2: Multi-TF Squeeze/NR4/NR7 Coil (H4/D1) -> LTF M15 Tight-SL Breakout
# ------------------------------------------------------------------------------
def build_smb_v2(m15, h1, h4, d1, coil_tf="H4", sl_pct=0.25):
    t15 = m15["ts"].astype(np.int64)
    h15, l15, c15 = m15["h"], m15["l"], m15["c"]
    a15 = atr_wilder(h15, l15, c15, 14)
    dec_ts = t15 + M15
    tdir = _dual_trend_map(h4, d1, dec_ts)

    # Identify compression state on H4 or H1 (ATR14 <= p30 of rolling 100 bars OR NR4)
    src = h4 if coil_tf == "H4" else h1
    tf_ms = 4 * HOUR if coil_tf == "H4" else HOUR
    st = src["ts"].astype(np.int64) + tf_ms
    sh, sl_b, sc = src["h"], src["l"], src["c"]
    sa = atr_wilder(sh, sl_b, sc, 14)
    srng = sh - sl_b
    sqz = np.zeros(len(st), dtype=np.int8)
    for j in range(105, len(st)):
        w = sa[j - 100:j]
        if np.all(np.isfinite(w)) and np.isfinite(sa[j]):
            is_low_atr = sa[j] <= np.percentile(w, 30)
            is_nr4 = srng[j] <= np.min(srng[j - 3:j + 1])
            if is_low_atr or is_nr4:
                sqz[j] = 1

    js = np.searchsorted(st, dec_ts, side="right") - 1
    et, sd, sl, ref, tr, ex, ok = [], [], [], [], [], [], []
    for i in range(25, len(t15) - 1):
        if js[i] < 105 or sqz[js[i]] == 0:
            continue
        uh = int((dec_ts[i] // HOUR) % 24)
        if uh >= 21 or not np.isfinite(a15[i]) or a15[i] <= 0.5:
            continue
        d = tdir[i]
        # M15 8-bar tight breakout box
        box_hi = np.max(h15[i - 8:i + 1])
        box_lo = np.min(l15[i - 8:i + 1])
        sld = max(2.50, c15[i] * sl_pct / 100.0)
        if d >= 0 and c15[i] < box_hi:
            et.append(dec_ts[i]); sd.append(1); sl.append(-sld); ref.append(box_hi)
            tr.append(box_hi); ex.append(dec_ts[i] + 8 * M15); ok.append(1)
        if d <= 0 and c15[i] > box_lo:
            et.append(dec_ts[i]); sd.append(-1); sl.append(-sld); ref.append(box_lo)
            tr.append(box_lo); ex.append(dec_ts[i] + 8 * M15); ok.append(1)
    return _pack(et, sd, sl, ref, tr, ex, ok)


# ------------------------------------------------------------------------------
# SM-C v2: Trend-Day Detection (IB Break + VWAP Hold + XAU/XAG Sync) + Shallow Pullback
# ------------------------------------------------------------------------------
def build_smc_v2(m15, xag_m15, h4, d1):
    t = m15["ts"].astype(np.int64)
    o, h, l, c = m15["o"], m15["h"], m15["l"], m15["c"]
    a = atr_wilder(h, l, c, 14)
    e9 = ema_mt5(c, 9)
    dec_ts = t + M15
    tdir = _dual_trend_map(h4, d1, dec_ts)

    # Align XAGUSD 60m return causally
    tx = xag_m15["ts"].astype(np.int64) + M15
    cx = xag_m15["c"]
    jx = np.searchsorted(tx, dec_ts, side="right") - 1

    et, sd, sl, ref = [], [], [], []
    cur_day = -1; vwap_num = 0.0; vwap_den = 0.0
    ib_hi = -1.0; ib_lo = 1e18; td_bias = 0

    for i in range(25, len(t) - 1):
        day_i = int(t[i] // DAY)
        uh = int((t[i] // HOUR) % 24)
        if day_i != cur_day:
            cur_day = day_i
            vwap_num = 0.0; vwap_den = 0.0
            ib_hi = -1.0; ib_lo = 1e18; td_bias = 0
        typ = (h[i] + l[i] + c[i]) / 3.0
        vol = max(h[i] - l[i], 0.01)  # range-weighted session VWAP proxy
        vwap_num += typ * vol; vwap_den += vol
        vwap = vwap_num / vwap_den

        # Initial Balance = London Open 07:00-09:00 UTC
        if 7 <= uh < 9:
            if h[i] > ib_hi: ib_hi = h[i]
            if l[i] < ib_lo: ib_lo = l[i]
            continue
        if uh < 9 or uh >= 19 or not np.isfinite(a[i]) or a[i] <= 0.5 or ib_hi <= 0:
            continue

        # Detect Trend Day once price breaks IB & holds beyond VWAP with XAG confirmation
        xag_ret = 0.0
        if jx[i] >= 4 and cx[jx[i] - 4] > 0:
            xag_ret = (cx[jx[i]] - cx[jx[i] - 4]) / cx[jx[i] - 4]
        if td_bias == 0:
            if c[i] > ib_hi and c[i] > vwap and xag_ret > 0.001:
                td_bias = 1
            elif c[i] < ib_lo and c[i] < vwap and xag_ret < -0.001:
                td_bias = -1
        else:
            # Invalidate Trend Day if close crosses VWAP
            if (td_bias > 0 and c[i] < vwap) or (td_bias < 0 and c[i] > vwap):
                td_bias = 0
                continue
            # Shallow pullback to EMA9/VWAP + reclaim
            if td_bias > 0 and tdir[i] >= 0 and l[i] <= e9[i] and c[i] > e9[i] and c[i] > o[i]:
                sl_px = min(l[i], vwap) - 0.15 * a[i]
                if 2.50 <= (c[i] - sl_px) <= c[i] * 0.0035:
                    et.append(dec_ts[i]); sd.append(1); sl.append(sl_px); ref.append(c[i])
            elif td_bias < 0 and tdir[i] <= 0 and h[i] >= e9[i] and c[i] < e9[i] and c[i] < o[i]:
                sl_px = max(h[i], vwap) + 0.15 * a[i]
                if 2.50 <= (sl_px - c[i]) <= c[i] * 0.0035:
                    et.append(dec_ts[i]); sd.append(-1); sl.append(sl_px); ref.append(c[i])
    return _pack(et, sd, sl, ref)


def main():
    t0 = time.time()
    lines = []
    def log(s=""):
        lines.append(s)
        print(s, flush=True)

    log("=" * 150)
    log("PHASE 9 — AXIS 4: MULTI-STEP STATE MACHINES v2 & ZERO-RISK PYRAMIDING (XAUUSD 2021-2026)")
    log("=" * 150)

    m15 = load_tf_bars("XAUUSD", "M15")
    xag_m15 = load_tf_bars("XAGUSD", "M15")
    h1 = load_tf_bars("XAUUSD", "H1")
    h4 = load_tf_bars("XAUUSD", "H4")
    d1 = load_tf_bars("XAUUSD", "D1")
    tick_cache = {("XAUUSD", yr): load_year_ticks_contig("XAUUSD", yr) for yr in YEARS}

    a15 = np.nan_to_num(atr_wilder(m15["h"], m15["l"], m15["c"], 14), nan=0.0)
    bar_m15 = (m15["ts"].astype(np.int64) + M15, m15["c"].astype(np.float64),
               m15["h"].astype(np.float64), m15["l"].astype(np.float64), a15)

    models = [
        ("SM_A_v2_Mkt",     build_sma_v2(m15, h4, d1, disp_k=0.8, entry_mode="market")),
        ("SM_A_v2_Lim",     build_sma_v2(m15, h4, d1, disp_k=0.8, entry_mode="limit")),
        ("SM_B_v2_H4_sl20", build_smb_v2(m15, h1, h4, d1, coil_tf="H4", sl_pct=0.20)),
        ("SM_B_v2_H4_sl30", build_smb_v2(m15, h1, h4, d1, coil_tf="H4", sl_pct=0.30)),
        ("SM_B_v2_H1_sl25", build_smb_v2(m15, h1, h4, d1, coil_tf="H1", sl_pct=0.25)),
        ("SM_C_v2_TrendDay", build_smc_v2(m15, xag_m15, h4, d1)),
    ]

    saved = {}
    all_rows = []
    for mnm, ev in models:
        log(f"\n--- {mnm} (raw signals={len(ev['entry_ts'])}) ---")
        for enam in ("E1_TP8", "E2_BE12_TP10", "E3_Lad_Ch35", "E4_P30@25_Ch", "E5_Stall6h_L", "E6_Pyr_Ch30"):
            ec = EXIT_LAB_PRESETS[enam]
            tr1 = sim_events_p9(ev, "XAUUSD", cost_mult=1.0, exit_spec=ec, max_pos=2,
                                cooldown_ms=2 * HOUR, bar_ctx=bar_m15, tick_cache=tick_cache)
            tr2 = sim_events_p9(ev, "XAUUSD", cost_mult=2.0, exit_spec=ec, max_pos=2,
                                cooldown_ms=2 * HOUR, bar_ctx=bar_m15, tick_cache=tick_cache)
            m1 = convex_metrics(tr1); m2 = convex_metrics(tr2)
            fnm = f"{mnm}_{enam}"
            log("  " + fmt_convex_row(fnm, tr1) + f" | S2x={m2['net_r']:+6.1f}(PF{m2['pf']:.2f},PosY{m2['pos_years']}/6)")
            if m1["is_n"] >= 60 and m1["is_net"] > 10.0:
                sc = m1["is_net"] * min(m1["is_pf"], 3.0) / max(m1["maxdd_r"], 5.0)
                all_rows.append((sc, fnm, tr1, tr2))

    all_rows.sort(key=lambda x: x[0], reverse=True)
    log("\n=== TOP 10 AXIS 4 STATE MACHINE CANDIDATES (STRICTLY BY IS 2021-2024 SCORE) ===")
    for sc, nm, tr1, tr2 in all_rows[:10]:
        m2 = convex_metrics(tr2)
        log("  " + fmt_convex_row(nm, tr1) + f" | S2x={m2['net_r']:+6.1f}(PF{m2['pf']:.2f})")
        saved[nm] = (tr1, tr2)

    log(f"\n[Axis 4 completed in {time.time() - t0:.1f}s]")
    with open(os.path.join(P9_RES, "p9_axis4_statemachines_v2.txt"), "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    with open(os.path.join(P9_RES, "p9_axis4_statemachines_v2.pkl"), "wb") as f:
        pickle.dump(saved, f)


if __name__ == "__main__":
    main()
