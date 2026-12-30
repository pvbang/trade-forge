"""Phase 9 — Axis 5: Information Bars, Tick Microstructure & Cross-Asset Sniper Triggers,
Asymmetric Triple-Barrier ML (72 features), and Passive Limit Execution v2.

  5A: Causal Dynamic Range Bars (k * prev_D1_ATR, k in {0.15, 0.25, 0.35}) & Tick-Imbalance Bars (TIBs)
      built directly from 286M real ticks via Numba (cached to phase9/data/infobars_XAUUSD.npz).
      Tests Multi-Bar Donchian Breakout (N=10, 20) & 2-Bar Pullback Continuation with tight SL (2-3 bars)
      + Ultra-Long TP / Exit Lab E1..E6.
  5B: Tick Microstructure (micro_XAUUSD_M5.parquet, 34 features) & Cross-Asset (XAGUSD, DXY)
      as (a) Sniper Breakout Confirmation and (b) E5 Adverse-Flow Early Cut on breakout signals.
  5C: Asymmetric Triple-Barrier Feature Mining (SL=-1R tight, TP=+5R/+8R, T_max=48h) on features_XAU_M5.npz (72 cols)
      strictly on IS (2021-2024): 4/4-year consistent features -> shallow DecisionTree (max_depth<=3,
      min_samples_leaf>=1500) -> tick-exact simulation + Exit Lab.
  5D: Passive Limit Execution v2 — Dual H4+D1 Trend-Aligned Structural Retest Limit Order
      (conservative Ask<=Limit-buf / Bid>=Limit+buf) vs Market 1-to-1 comparison.

Saves results -> phase9/results/p9_axis5_micro_infobars_ml.{txt,pkl}.
"""
import os
import sys
import time
import pickle
import datetime as dt
import numpy as np
import pyarrow.parquet as pq
from numba import njit
from sklearn.tree import DecisionTreeClassifier

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p9lib import (
    P9_RES, P9_DATA, YEARS, YEAR_BOUNDS, DAY, HOUR, M5, M15,
    load_tf_bars, load_year_ticks_contig, d1_atr_causal,
    sim_events_p9, exit_cfg, EXIT_LAB_PRESETS, convex_metrics, fmt_convex_row,
)
from p7lib import ema_mt5, atr_wilder
from p9_axis3_kb_highrr import _dual_trend_map, _pack

LAB_DATA = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", "data"))


# ==============================================================================
# 5A: NUMBA CAUSAL DYNAMIC RANGE BARS & TICK-IMBALANCE BARS (TIBs)
# ==============================================================================
@njit(cache=True)
def _build_range_bars_year(ts, bid, ask, d1_ts, d1_atr, k_atr, max_bars):
    """Build strictly causal Dynamic Range Bars: bar closes when (hi - lo) >= k_atr * prev_closed_D1_ATR."""
    n = len(ts)
    b_close_ts = np.zeros(max_bars, dtype=np.int64)
    b_o = np.zeros(max_bars, dtype=np.float64)
    b_h = np.zeros(max_bars, dtype=np.float64)
    b_l = np.zeros(max_bars, dtype=np.float64)
    b_c = np.zeros(max_bars, dtype=np.float64)
    b_thr = np.zeros(max_bars, dtype=np.float64)
    nb = 0
    if n == 0:
        return b_close_ts[:0], b_o[:0], b_h[:0], b_l[:0], b_c[:0], b_thr[:0]

    nd = len(d1_ts)
    jd = 0
    o = 0.5 * (float(bid[0]) + float(ask[0]))
    h = o; l = o
    for i in range(n):
        t = ts[i]
        m = 0.5 * (float(bid[i]) + float(ask[i]))
        while jd + 1 < nd and d1_ts[jd + 1] + 86400000 <= t:
            jd += 1
        thr = d1_atr[jd] * k_atr
        if thr < 2.50:
            thr = 2.50
        if m > h: h = m
        if m < l: l = m
        if (h - l) >= thr:
            if nb < max_bars:
                b_close_ts[nb] = t
                b_o[nb] = o; b_h[nb] = h; b_l[nb] = l; b_c[nb] = m; b_thr[nb] = thr
                nb += 1
            o = m; h = m; l = m
    return b_close_ts[:nb], b_o[:nb], b_h[:nb], b_l[:nb], b_c[:nb], b_thr[:nb]


@njit(cache=True)
def _build_tib_year(ts, bid, ask, init_thr, alpha_ema, max_bars):
    """Build strictly causal Adaptive Tick-Imbalance Bars (TIBs)."""
    n = len(ts)
    b_close_ts = np.zeros(max_bars, dtype=np.int64)
    b_o = np.zeros(max_bars, dtype=np.float64)
    b_h = np.zeros(max_bars, dtype=np.float64)
    b_l = np.zeros(max_bars, dtype=np.float64)
    b_c = np.zeros(max_bars, dtype=np.float64)
    nb = 0
    if n < 2:
        return b_close_ts[:0], b_o[:0], b_h[:0], b_l[:0], b_c[:0]

    prev_m = 0.5 * (float(bid[0]) + float(ask[0]))
    o = prev_m; h = prev_m; l = prev_m
    cum_b = 0.0
    last_s = 1.0
    thr = float(init_thr)
    for i in range(1, n):
        t = ts[i]
        m = 0.5 * (float(bid[i]) + float(ask[i]))
        dm = m - prev_m
        prev_m = m
        if dm > 1e-9:
            last_s = 1.0
        elif dm < -1e-9:
            last_s = -1.0
        cum_b += last_s
        if m > h: h = m
        if m < l: l = m
        if abs(cum_b) >= thr:
            if nb < max_bars:
                b_close_ts[nb] = t
                b_o[nb] = o; b_h[nb] = h; b_l[nb] = l; b_c[nb] = m
                nb += 1
            # Slowly adapt threshold within [0.5*init_thr, 2.0*init_thr]
            thr = alpha_ema * abs(cum_b) + (1.0 - alpha_ema) * thr
            if thr < 0.5 * init_thr: thr = 0.5 * init_thr
            if thr > 2.0 * init_thr: thr = 2.0 * init_thr
            o = m; h = m; l = m
            cum_b = 0.0
    return b_close_ts[:nb], b_o[:nb], b_h[:nb], b_l[:nb], b_c[:nb]


def load_or_build_infobars(tick_cache):
    cache_p = os.path.join(P9_DATA, "infobars_XAUUSD.npz")
    if os.path.exists(cache_p):
        z = np.load(cache_p)
        return {k: z[k] for k in z.files}

    d1 = load_tf_bars("XAUUSD", "D1")
    d1_ts = d1["ts"].astype(np.int64)
    d1_atr = np.nan_to_num(atr_wilder(d1["h"], d1["l"], d1["c"], 14), nan=15.0)
    out = {}
    for k_atr, lbl in [(0.15, "rb15"), (0.25, "rb25"), (0.35, "rb35")]:
        ts_l, o_l, h_l, l_l, c_l, th_l = [], [], [], [], [], []
        for yr in YEARS:
            ts, bid, ask = tick_cache[("XAUUSD", yr)]
            ylo, yhi = YEAR_BOUNDS[yr]
            m = (ts >= ylo) & (ts < yhi)
            bt, bo, bh, bl, bc, bth = _build_range_bars_year(ts[m], bid[m], ask[m], d1_ts, d1_atr, k_atr, 200000)
            ts_l.append(bt); o_l.append(bo); h_l.append(bh); l_l.append(bl); c_l.append(bc); th_l.append(bth)
        out[f"{lbl}_ts"] = np.concatenate(ts_l)
        out[f"{lbl}_o"] = np.concatenate(o_l)
        out[f"{lbl}_h"] = np.concatenate(h_l)
        out[f"{lbl}_l"] = np.concatenate(l_l)
        out[f"{lbl}_c"] = np.concatenate(c_l)
        out[f"{lbl}_thr"] = np.concatenate(th_l)

    ts_l, o_l, h_l, l_l, c_l = [], [], [], [], []
    for yr in YEARS:
        ts, bid, ask = tick_cache[("XAUUSD", yr)]
        ylo, yhi = YEAR_BOUNDS[yr]
        m = (ts >= ylo) & (ts < yhi)
        bt, bo, bh, bl, bc = _build_tib_year(ts[m], bid[m], ask[m], 400.0, 0.05, 200000)
        ts_l.append(bt); o_l.append(bo); h_l.append(bh); l_l.append(bl); c_l.append(bc)
    out["tib_ts"] = np.concatenate(ts_l)
    out["tib_o"] = np.concatenate(o_l)
    out["tib_h"] = np.concatenate(h_l)
    out["tib_l"] = np.concatenate(l_l)
    out["tib_c"] = np.concatenate(c_l)

    np.savez_compressed(cache_p, **out)
    return out


def build_infobar_events(ib_ts, ib_o, ib_h, ib_l, ib_c, h4, d1, mode="donchian", lb=15, sl_bars=2, use_trend=True):
    tdir = _dual_trend_map(h4, d1, ib_ts) if use_trend else np.zeros(len(ib_ts), dtype=np.int8)
    et, sd, sl, ref = [], [], [], []
    n = len(ib_ts)
    for i in range(max(lb + 2, 10), n - 1):
        uh = int((ib_ts[i] // HOUR) % 24)
        if uh >= 21:
            continue
        d = tdir[i]
        side = 0
        if mode == "donchian":
            if ib_c[i] > np.max(ib_h[i - lb:i]) and ((not use_trend) or d > 0):
                side = 1
            elif ib_c[i] < np.min(ib_l[i - lb:i]) and ((not use_trend) or d < 0):
                side = -1
        else:
            # 2-bar pullback continuation inside Dual H4+D1 trend
            if d > 0 and ib_c[i] > ib_o[i] and ib_c[i - 1] < ib_o[i - 1] and ib_c[i] > ib_h[i - 1]:
                side = 1
            elif d < 0 and ib_c[i] < ib_o[i] and ib_c[i - 1] > ib_o[i - 1] and ib_c[i] < ib_l[i - 1]:
                side = -1
        if side == 0:
            continue
        sl_px = (np.min(ib_l[i - sl_bars:i + 1]) - 0.50) if side > 0 else (np.max(ib_h[i - sl_bars:i + 1]) + 0.50)
        sld = abs(ib_c[i] - sl_px)
        if 2.50 <= sld <= ib_c[i] * 0.0050:
            et.append(ib_ts[i]); sd.append(side); sl.append(sl_px); ref.append(ib_c[i])
    return _pack(et, sd, sl, ref)


# ==============================================================================
# 5C: ASYMMETRIC TRIPLE-BARRIER LABELER (STRICTLY ON IS 2021-2024)
# ==============================================================================
@njit(cache=True)
def _label_triple_barrier_m5(c, h, l, atr15, tp_mult, sl_mult, max_bars):
    """For each M5 bar i, label +1 if +tp_mult*SL hit before -sl_mult*SL (long), else 0. Same for short."""
    n = len(c)
    y_long = np.full(n, -1, dtype=np.int8)
    y_short = np.full(n, -1, dtype=np.int8)
    for i in range(50, n - max_bars):
        a = atr15[i]
        if not (a > 0.5):
            continue
        r = sl_mult * a
        if r < 2.50:
            r = 2.50
        ep = c[i]
        # Long barrier
        sl_l = ep - r; tp_l = ep + tp_mult * r
        res_l = 0
        for j in range(i + 1, i + max_bars):
            if l[j] <= sl_l:
                res_l = 0; break
            if h[j] >= tp_l:
                res_l = 1; break
        y_long[i] = res_l
        # Short barrier
        sl_s = ep + r; tp_s = ep - tp_mult * r
        res_s = 0
        for j in range(i + 1, i + max_bars):
            if h[j] >= sl_s:
                res_s = 0; break
            if l[j] <= tp_s:
                res_s = 1; break
        y_short[i] = res_s
    return y_long, y_short


def main():
    t0 = time.time()
    lines = []
    def log(s=""):
        lines.append(s)
        print(s, flush=True)

    log("=" * 150)
    log("PHASE 9 — AXIS 5: INFORMATION BARS, TICK MICROSTRUCTURE/CROSS-ASSET, TRIPLE-BARRIER ML & PASSIVE LIMIT v2")
    log("=" * 150)

    m5 = load_tf_bars("XAUUSD", "M5")
    m15 = load_tf_bars("XAUUSD", "M15")
    h4 = load_tf_bars("XAUUSD", "H4")
    d1 = load_tf_bars("XAUUSD", "D1")
    tick_cache = {("XAUUSD", yr): load_year_ticks_contig("XAUUSD", yr) for yr in YEARS}

    a15 = np.nan_to_num(atr_wilder(m15["h"], m15["l"], m15["c"], 14), nan=0.0)
    bar_m15 = (m15["ts"].astype(np.int64) + M15, m15["c"].astype(np.float64),
               m15["h"].astype(np.float64), m15["l"].astype(np.float64), a15)
    saved = {}

    # ------------------------------------------------------------------
    # 5A: INFORMATION-DRIVEN BARS (DYNAMIC RANGE BARS & TIBS)
    # ------------------------------------------------------------------
    log("\n=== 5A. INFORMATION-DRIVEN BARS (DYNAMIC RANGE BARS & TIBS) ===")
    ib = load_or_build_infobars(tick_cache)
    for lbl in ("rb15", "rb25", "rb35", "tib"):
        log(f"  [{lbl}] total bars 2021-2026 = {len(ib[lbl + '_ts']):,d} ({len(ib[lbl + '_ts'])/2190.0:.1f} bars/day)")

    ib_rows = []
    for lbl in ("rb15", "rb25", "rb35", "tib"):
        for mode, lb, slb, ut in [
            ("donchian", 10, 2, True),
            ("donchian", 20, 2, True),
            ("donchian", 15, 2, False),
            ("pullback", 10, 2, True),
        ]:
            ev = build_infobar_events(ib[f"{lbl}_ts"], ib[f"{lbl}_o"], ib[f"{lbl}_h"],
                                      ib[f"{lbl}_l"], ib[f"{lbl}_c"], h4, d1,
                                      mode=mode, lb=lb, sl_bars=slb, use_trend=ut)
            for enam in ("E1_TP8", "E2_BE12_TP10", "E3_Lad_Ch35", "E4_P30@25_Ch"):
                ec = EXIT_LAB_PRESETS[enam]
                tr1 = sim_events_p9(ev, "XAUUSD", cost_mult=1.0, exit_spec=ec, max_pos=2,
                                    cooldown_ms=2 * HOUR, bar_ctx=bar_m15, tick_cache=tick_cache)
                m1 = convex_metrics(tr1)
                if m1["is_n"] >= 80 and m1["is_net"] > 15.0:
                    sc = m1["is_net"] * min(m1["is_pf"], 3.0) / max(m1["maxdd_r"], 5.0)
                    ib_rows.append((sc, f"IB_{lbl}_{mode}{lb}_T{int(ut)}_{enam}",
                                    (lbl, mode, lb, slb, ut, enam), tr1, m1))
    ib_rows.sort(key=lambda x: x[0], reverse=True)
    log(f"  {len(ib_rows)} InfoBar configs passed IS pre-filter. Top 12 by IS score:")
    for sc, nm, params, tr1, m1 in ib_rows[:12]:
        lbl, mode, lb, slb, ut, enam = params
        ev = build_infobar_events(ib[f"{lbl}_ts"], ib[f"{lbl}_o"], ib[f"{lbl}_h"],
                                  ib[f"{lbl}_l"], ib[f"{lbl}_c"], h4, d1,
                                  mode=mode, lb=lb, sl_bars=slb, use_trend=ut)
        tr2 = sim_events_p9(ev, "XAUUSD", cost_mult=2.0, exit_spec=EXIT_LAB_PRESETS[enam], max_pos=2,
                            cooldown_ms=2 * HOUR, bar_ctx=bar_m15, tick_cache=tick_cache)
        m2 = convex_metrics(tr2)
        log("  " + fmt_convex_row(nm, tr1) + f" | S2x={m2['net_r']:+6.1f}(PF{m2['pf']:.2f},PosY{m2['pos_years']}/6)")
        saved[nm] = (tr1, tr2, params)

    # ------------------------------------------------------------------
    # 5B: TICK MICROSTRUCTURE & CROSS-ASSET AS SNIPER FILTER + E5 ADVERSE CUT
    # ------------------------------------------------------------------
    log("\n=== 5B. TICK MICROSTRUCTURE & CROSS-ASSET SNIPER CONFIRMATION + E5 ADVERSE-FLOW CUT ===")
    micro_t = pq.read_table(os.path.join(LAB_DATA, "phase2", "micro_XAUUSD_M5.parquet"),
                            columns=["ts", "w_imb", "tick_imb", "n"])
    m_ts = micro_t["ts"].to_numpy().astype(np.int64) + M5  # closed M5 timestamp
    m_wimb = np.nan_to_num(micro_t["w_imb"].to_numpy().astype(np.float64), nan=0.0)
    m_ticks = micro_t["n"].to_numpy().astype(np.float64)

    # E5 adverse-flow flag: strong adverse w_imb (> 0.35 or < -0.35)
    m5_flag_35 = np.where(m_wimb > 0.35, 1.0, np.where(m_wimb < -0.35, -1.0, 0.0))

    # Test on a clean M15 Dual-H4+D1 breakout baseline (20-bar M15 high/low)
    t15 = m15["ts"].astype(np.int64); h15, l15, c15 = m15["h"], m15["l"], m15["c"]
    dec15 = t15 + M15
    tdir15 = _dual_trend_map(h4, d1, dec15)

    # Load XAGUSD & DXY M15 for cross-asset confirmation
    z_f = np.load(os.path.join(LAB_DATA, "phase2", "features_XAU_M5.npz"), allow_pickle=True)
    f_names = [str(x) for x in z_f["names"]]
    f_ts = z_f["ts"].astype(np.int64) + M5
    f_X = z_f["X"]
    idx_xag = f_names.index("xag_lead_6") if "xag_lead_6" in f_names else -1
    idx_dxy = f_names.index("DXY_ret_12") if "DXY_ret_12" in f_names else -1
    idx_tvz = f_names.index("tickvol_z") if "tickvol_z" in f_names else -1

    jf = np.searchsorted(f_ts, dec15, side="right") - 1
    jm = np.searchsorted(m_ts, dec15, side="right") - 1

    for flt_lbl in ("Base_NoFlt", "Flt_TickVel", "Flt_XAG_Align", "Flt_DXY_Inv", "Base_E5_AdverseCut"):
        et, sd, sl, ref = [], [], [], []
        for i in range(25, len(t15) - 1):
            d = tdir15[i]
            if d == 0 or not np.isfinite(a15[i]) or a15[i] <= 0.5:
                continue
            uh = int((dec15[i] // HOUR) % 24)
            if uh >= 21:
                continue
            side = 0
            if d > 0 and c15[i] > np.max(h15[i - 16:i]):
                side = 1
            elif d < 0 and c15[i] < np.min(l15[i - 16:i]):
                side = -1
            if side == 0:
                continue
            fi = jf[i]
            if flt_lbl == "Flt_TickVel" and idx_tvz >= 0 and fi >= 0:
                if f_X[fi, idx_tvz] < 0.3:
                    continue
            elif flt_lbl == "Flt_XAG_Align" and idx_xag >= 0 and fi >= 0:
                if side * f_X[fi, idx_xag] <= 0.0:
                    continue
            elif flt_lbl == "Flt_DXY_Inv" and idx_dxy >= 0 and fi >= 0:
                if side * (-f_X[fi, idx_dxy]) <= 0.0:
                    continue
            sld = max(2.50, c15[i] * 0.25 / 100.0)
            et.append(dec15[i]); sd.append(side); sl.append(-sld); ref.append(c15[i])
        ev_b = _pack(et, sd, sl, ref)
        ec = dict(EXIT_LAB_PRESETS["E3_Lad_Ch35"])
        m5_ctx = None
        if flt_lbl == "Base_E5_AdverseCut":
            ec["use_m5_flag"] = 1
            m5_ctx = (m_ts, m5_flag_35)
        tr1 = sim_events_p9(ev_b, "XAUUSD", cost_mult=1.0, exit_spec=ec, max_pos=2,
                            cooldown_ms=2 * HOUR, bar_ctx=bar_m15, m5_flag_ctx=m5_ctx, tick_cache=tick_cache)
        tr2 = sim_events_p9(ev_b, "XAUUSD", cost_mult=2.0, exit_spec=ec, max_pos=2,
                            cooldown_ms=2 * HOUR, bar_ctx=bar_m15, m5_flag_ctx=m5_ctx, tick_cache=tick_cache)
        m2 = convex_metrics(tr2)
        log("  " + fmt_convex_row(f"5B_{flt_lbl}", tr1) + f" | S2x={m2['net_r']:+6.1f}(PF{m2['pf']:.2f},PosY{m2['pos_years']}/6)")

    # ------------------------------------------------------------------
    # 5C: ASYMMETRIC TRIPLE-BARRIER FEATURE MINING (72 FEATURES, IS-ONLY!)
    # ------------------------------------------------------------------
    log("\n=== 5C. ASYMMETRIC TRIPLE-BARRIER ML (SL=-1R, TP=+5R, STRICTLY TRAINED ON IS 2021-2024) ===")
    # Align m5 H/L/C to f_ts (both have 423,036 rows)
    m5_c = m5["c"].astype(np.float64); m5_h = m5["h"].astype(np.float64); m5_l = m5["l"].astype(np.float64)
    atr15_f = np.nan_to_num(z_f["atr15"].astype(np.float64), nan=0.0)
    y_long, y_short = _label_triple_barrier_m5(m5_c, m5_h, m5_l, atr15_f, 5.0, 1.5, 48 * 12)

    # Subsample every 3rd M5 bar (= M15 cadence) strictly inside IS (2021-2024)
    f_raw_ts = z_f["ts"].astype(np.int64)
    is_mask = (f_raw_ts >= YEAR_BOUNDS[2021][0]) & (f_raw_ts < YEAR_BOUNDS[2024][1]) & (y_long >= 0)
    is_idx = np.flatnonzero(is_mask)[::3]
    X_clean = np.nan_to_num(f_X, nan=0.0, posinf=0.0, neginf=0.0)

    # Screen features for 4/4 IS-year consistent conditional lift on +5R hit rate
    yr_masks = [(f_raw_ts >= YEAR_BOUNDS[y][0]) & (f_raw_ts < YEAR_BOUNDS[y][1]) & (y_long >= 0) for y in (2021, 2022, 2023, 2024)]
    consistent_cols = []
    for ci in range(X_clean.shape[1]):
        diffs = []
        for ym in yr_masks:
            yi = np.flatnonzero(ym)[::3]
            fv = X_clean[yi, ci]
            med = np.median(fv)
            hi = y_long[yi][fv > med]
            lo = y_long[yi][fv <= med]
            if len(hi) > 50 and len(lo) > 50:
                diffs.append(float(hi.mean() - lo.mean()))
        if len(diffs) == 4 and (all(d > 0.005 for d in diffs) or all(d < -0.005 for d in diffs)):
            consistent_cols.append((abs(np.mean(diffs)), ci, f_names[ci], np.mean(diffs)))
    consistent_cols.sort(reverse=True)
    log(f"  4/4 IS-year consistent +5R barrier features: {len(consistent_cols)} / 72")
    for _, ci, fn, md in consistent_cols[:10]:
        log(f"    {fn:24s} mean_lift={md:+.4f}")

    if len(consistent_cols) >= 3:
        sel_ci = [x[1] for x in consistent_cols[:12]]
        # Fit shallow interpretable trees strictly on IS (2021-2024)
        clf_l = DecisionTreeClassifier(max_depth=3, min_samples_leaf=1500, random_state=42)
        clf_l.fit(X_clean[is_idx][:, sel_ci], y_long[is_idx])
        clf_s = DecisionTreeClassifier(max_depth=3, min_samples_leaf=1500, random_state=42)
        clf_s.fit(X_clean[is_idx][:, sel_ci], y_short[is_idx])

        base_l = float(y_long[is_idx].mean()); base_s = float(y_short[is_idx].mean())
        p_l = clf_l.predict_proba(X_clean[:, sel_ci])[:, 1]
        p_s = clf_s.predict_proba(X_clean[:, sel_ci])[:, 1]
        log(f"  Base +5R hit rate on IS: Long={base_l*100:.2f}%, Short={base_s*100:.2f}%")

        # Generate signals at M15 cadence where predicted prob > 1.25x base rate
        et, sd, sl, ref = [], [], [], []
        for i in range(60, len(f_raw_ts) - 1, 3):
            dec = int(f_raw_ts[i] + M5)
            uh = int((dec // HOUR) % 24)
            if uh >= 21 or atr15_f[i] <= 0.5:
                continue
            if p_l[i] >= base_l * 1.20 and p_l[i] > p_s[i]:
                sld = max(2.50, 1.5 * atr15_f[i])
                et.append(dec); sd.append(1); sl.append(-sld); ref.append(m5_c[i])
            elif p_s[i] >= base_s * 1.20 and p_s[i] > p_l[i]:
                sld = max(2.50, 1.5 * atr15_f[i])
                et.append(dec); sd.append(-1); sl.append(-sld); ref.append(m5_c[i])
        ev_ml = _pack(et, sd, sl, ref)
        for enam in ("E1_TP8", "E2_BE12_TP10", "E3_Lad_Ch35"):
            tr1 = sim_events_p9(ev_ml, "XAUUSD", cost_mult=1.0, exit_spec=EXIT_LAB_PRESETS[enam], max_pos=2,
                                cooldown_ms=2 * HOUR, bar_ctx=bar_m15, tick_cache=tick_cache)
            tr2 = sim_events_p9(ev_ml, "XAUUSD", cost_mult=2.0, exit_spec=EXIT_LAB_PRESETS[enam], max_pos=2,
                                cooldown_ms=2 * HOUR, bar_ctx=bar_m15, tick_cache=tick_cache)
            m2 = convex_metrics(tr2)
            log("  " + fmt_convex_row(f"5C_TB_Tree3_{enam}", tr1) + f" | S2x={m2['net_r']:+6.1f}(PF{m2['pf']:.2f},PosY{m2['pos_years']}/6)")
            saved[f"5C_TB_Tree3_{enam}"] = (tr1, tr2)

    # ------------------------------------------------------------------
    # 5D: PASSIVE LIMIT EXECUTION v2 (TREND-ALIGNED RETEST vs MARKET)
    # ------------------------------------------------------------------
    log("\n=== 5D. PASSIVE LIMIT EXECUTION v2 (DUAL H4+D1 TREND RETEST vs MARKET 1-TO-1) ===")
    e20_15 = ema_mt5(c15, 20)
    for mode_lbl, is_lim, lim_off in [("Market_EMA20", False, 0.0), ("Limit_EMA20_0.0", True, 0.0), ("Limit_EMA20_0.3A", True, 0.3)]:
        et, sd, sl, ref, tr, ex, ok = [], [], [], [], [], [], []
        for i in range(40, len(t15) - 1):
            d = tdir15[i]
            if d == 0 or not np.isfinite(a15[i]) or a15[i] <= 0.5:
                continue
            uh = int((dec15[i] // HOUR) % 24)
            if uh >= 21:
                continue
            # Only arm after a fresh breakout bar (close > 10-bar high in uptrend)
            if d > 0 and c15[i] > np.max(h15[i - 10:i]) and c15[i] > e20_15[i]:
                sld = max(2.50, c15[i] * 0.25 / 100.0)
                if not is_lim:
                    et.append(dec15[i]); sd.append(1); sl.append(-sld); ref.append(c15[i])
                    tr.append(0.0); ex.append(0); ok.append(0)
                else:
                    lim = e20_15[i] - lim_off * a15[i]
                    if lim < c15[i]:
                        et.append(dec15[i]); sd.append(1); sl.append(-sld); ref.append(lim)
                        tr.append(lim); ex.append(dec15[i] + 12 * M15); ok.append(2)
            elif d < 0 and c15[i] < np.min(l15[i - 10:i]) and c15[i] < e20_15[i]:
                sld = max(2.50, c15[i] * 0.25 / 100.0)
                if not is_lim:
                    et.append(dec15[i]); sd.append(-1); sl.append(-sld); ref.append(c15[i])
                    tr.append(0.0); ex.append(0); ok.append(0)
                else:
                    lim = e20_15[i] + lim_off * a15[i]
                    if lim > c15[i]:
                        et.append(dec15[i]); sd.append(-1); sl.append(-sld); ref.append(lim)
                        tr.append(lim); ex.append(dec15[i] + 12 * M15); ok.append(2)
        ev_d = _pack(et, sd, sl, ref, tr, ex, ok)
        for enam in ("E1_TP8", "E3_Lad_Ch35"):
            tr1 = sim_events_p9(ev_d, "XAUUSD", cost_mult=1.0, exit_spec=EXIT_LAB_PRESETS[enam], max_pos=2,
                                cooldown_ms=2 * HOUR, bar_ctx=bar_m15, tick_cache=tick_cache)
            tr2 = sim_events_p9(ev_d, "XAUUSD", cost_mult=2.0, exit_spec=EXIT_LAB_PRESETS[enam], max_pos=2,
                                cooldown_ms=2 * HOUR, bar_ctx=bar_m15, tick_cache=tick_cache)
            m2 = convex_metrics(tr2)
            log("  " + fmt_convex_row(f"5D_{mode_lbl}_{enam}", tr1) + f" | S2x={m2['net_r']:+6.1f}(PF{m2['pf']:.2f},PosY{m2['pos_years']}/6)")
            saved[f"5D_{mode_lbl}_{enam}"] = (tr1, tr2)

    log(f"\n[Axis 5 completed in {time.time() - t0:.1f}s]")
    with open(os.path.join(P9_RES, "p9_axis5_micro_infobars_ml.txt"), "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    with open(os.path.join(P9_RES, "p9_axis5_micro_infobars_ml.pkl"), "wb") as f:
        pickle.dump(saved, f)


if __name__ == "__main__":
    main()
