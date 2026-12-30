"""Phase 9 — Axis 6: 15-Market Volatility-Normalized Multi-Asset Expansion.

Takes the Top 5 distinct Sniper Convex architectures discovered across Axes 1-3 (ranked on XAUUSD IS),
volatility-normalizes ALL distance/SL/TP parameters dynamically using each market's causal D1/H1/M15 ATR
and calibrated spread floor (SL >= 12 * median_spread — ZERO hardcoded XAUUSD constants!),
and evaluates across ALL 15 Exness Real-Tick markets (2021-2026) at Base 1.0x and Stress 2.0x:
  Arch1_CoreHighRR_E2  : M15 lb=750 structural breakout, SL=0.25*ATR_D1, E2_BE12_TP10
  Arch1_CoreHighRR_E1  : M15 lb=750 structural breakout, SL=0.25*ATR_D1, E1_TP8 (Pure 1:8)
  Arch2_GHostH1_E2     : H1 strict swing pivot (24/12), SL=0.25*ATR_D1, E2_BE12_TP10
  Arch3_TrendPB_E1     : Dual H4+D1 + M15 EMA20 pullback reclaim, structural swing SL, E1_TP8
  Arch4_EvPass0_E1     : Dual H4+D1 + M15 MACD+SAR Pass0, SL=1.2*ATR_H1, E1_TP8
  Arch5_KB1Sweep_E1    : Dual H4+D1 + M15 16-bar Liquidity Sweep Reclaim, sweep SL, E1_TP8

Also builds & evaluates Synchronous Multi-Asset Sniper Convex Portfolios (XAU Solo vs Multi-Asset).
Saves results -> phase9/results/p9_axis6_multiasset_15.{txt,pkl}.
"""
import os
import sys
import time
import pickle
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p9lib import (
    P9_RES, P8_SYMBOLS, ASSET_CLASS, P8_COST, YEARS, DAY, HOUR, M5, M15,
    load_tf_bars, load_year_ticks_contig, d1_atr_causal,
    sim_events_p9, exit_cfg, EXIT_LAB_PRESETS, convex_metrics, fmt_convex_row,
    simulate_multi_portfolio,
)
from p6_beaver_core import rolling_max_min
from p7lib import ema_mt5, atr_wilder
from p9_axis3_kb_highrr import _dual_trend_map, _pack


def build_arch1_core_volnorm(m5, m15, h4, sl_atr_d1=0.25, lb=750, min_sl=0.0):
    t15 = m15["ts"].astype(np.int64)
    h15, l15 = m15["h"].astype(np.float64), m15["l"].astype(np.float64)
    rmax, rmin = rolling_max_min(h15, lb)[0], rolling_max_min(l15, lb)[1]
    scan_ts = h4["ts"].astype(np.int64)
    scan_o = h4["o"].astype(np.float64)
    jm = np.searchsorted(t15 + M15, scan_ts, side="right") - 1
    d1v = d1_atr_causal(m5)
    ja = np.searchsorted(m5["ts"].astype(np.int64), scan_ts, side="right") - 1
    et, sd, sl, ref, tr, ex, ok = [], [], [], [], [], [], []
    exp_ms = 2500 * 60000
    for k in range(len(scan_ts)):
        im = jm[k]
        if im < lb or ja[k] < 0:
            continue
        bl = rmax[im]; slv = rmin[im]; op = scan_o[k]; at = d1v["atr"][ja[k]]
        if not (np.isfinite(bl) and np.isfinite(slv) and op > 0.0 and at > 0.0):
            continue
        md = 0.05 * at
        sld = max(min_sl, sl_atr_d1 * at)
        if bl >= op + md:
            et.append(scan_ts[k]); sd.append(1); sl.append(-sld); ref.append(bl)
            tr.append(bl); ex.append(scan_ts[k] + exp_ms); ok.append(1)
        if slv <= op - md:
            et.append(scan_ts[k]); sd.append(-1); sl.append(-sld); ref.append(slv)
            tr.append(slv); ex.append(scan_ts[k] + exp_ms); ok.append(1)
    return _pack(et, sd, sl, ref, tr, ex, ok)


def build_arch2_ghost_volnorm(m5, h1, n_older=24, n_newer=12, sl_atr_d1=0.25, min_sl=0.0):
    t1 = h1["ts"].astype(np.int64)
    h, l, c = h1["h"].astype(np.float64), h1["l"].astype(np.float64), h1["c"].astype(np.float64)
    d1v = d1_atr_causal(m5)
    m5_ts = m5["ts"].astype(np.int64)
    et, sd, sl, ref, tr, ex, ok = [], [], [], [], [], [], []
    for p in range(n_older, len(t1) - n_newer - 1):
        ci = p + n_newer
        cts = t1[ci] + HOUR
        ja = int(np.searchsorted(m5_ts, cts, side="right")) - 1
        if ja < 0 or d1v["atr"][ja] <= 0.0:
            continue
        at = d1v["atr"][ja]
        sld = max(min_sl, sl_atr_d1 * at)
        if h[p] > np.max(h[p - n_older:p]) and h[p] > np.max(h[p + 1:p + n_newer + 1]) and h[p] > c[ci] + 0.04 * at:
            et.append(cts); sd.append(1); sl.append(-sld); ref.append(h[p])
            tr.append(h[p]); ex.append(cts + 48 * HOUR); ok.append(1)
        if l[p] < np.min(l[p - n_older:p]) and l[p] < np.min(l[p + 1:p + n_newer + 1]) and l[p] < c[ci] - 0.04 * at:
            et.append(cts); sd.append(-1); sl.append(-sld); ref.append(l[p])
            tr.append(l[p]); ex.append(cts + 48 * HOUR); ok.append(1)
    return _pack(et, sd, sl, ref, tr, ex, ok)


def build_arch3_trendpb_volnorm(m15, h4, d1, min_sl=0.0, is_crypto=False):
    t = m15["ts"].astype(np.int64)
    o, h, l, c = m15["o"], m15["h"], m15["l"], m15["c"]
    a14 = atr_wilder(h, l, c, 14); a50 = atr_wilder(h, l, c, 50)
    e20 = ema_mt5(c, 20)
    dec = t + M15
    tdir = _dual_trend_map(h4, d1, dec)
    et, sd, sl, ref = [], [], [], []
    for i in range(60, len(t) - 1):
        d = tdir[i]
        if d == 0 or not (np.isfinite(a14[i]) and np.isfinite(a50[i]) and a50[i] > 0.0):
            continue
        if (a14[i] / a50[i]) < 1.0:
            continue
        uh = int((dec[i] // HOUR) % 24)
        if (not is_crypto) and (uh < 7 or uh >= 20):
            continue
        if d > 0:
            if l[i - 1] <= e20[i - 1] and c[i] > o[i] and c[i] > e20[i] and (c[i] - e20[i]) <= 1.5 * a14[i]:
                sl_px = min(l[i], l[i - 1]) - 0.25 * a14[i]
                sld = c[i] - sl_px
                if sld < min_sl:
                    sl_px = c[i] - min_sl
                if (c[i] - sl_px) <= 4.0 * a14[i]:
                    et.append(dec[i]); sd.append(1); sl.append(sl_px); ref.append(c[i])
        else:
            if h[i - 1] >= e20[i - 1] and c[i] < o[i] and c[i] < e20[i] and (e20[i] - c[i]) <= 1.5 * a14[i]:
                sl_px = max(h[i], h[i - 1]) + 0.25 * a14[i]
                sld = sl_px - c[i]
                if sld < min_sl:
                    sl_px = c[i] + min_sl
                if (sl_px - c[i]) <= 4.0 * a14[i]:
                    et.append(dec[i]); sd.append(-1); sl.append(sl_px); ref.append(c[i])
    return _pack(et, sd, sl, ref)


def build_arch5_kb1_volnorm(m15, h4, d1, min_sl=0.0, is_crypto=False):
    t = m15["ts"].astype(np.int64)
    o, h, l, c = m15["o"], m15["h"], m15["l"], m15["c"]
    a = atr_wilder(h, l, c, 14)
    dec = t + M15
    tdir = _dual_trend_map(h4, d1, dec)
    et, sd, sl, ref = [], [], [], []
    for i in range(25, len(t) - 1):
        d = tdir[i]
        if d == 0 or not np.isfinite(a[i]) or a[i] <= 0.0:
            continue
        uh = int((dec[i] // HOUR) % 24)
        if (not is_crypto) and uh >= 21:
            continue
        if d > 0:
            sw_lo = np.min(l[i - 18:i - 1])
            if ((l[i - 1] < sw_lo) or (l[i] < sw_lo)) and c[i] > sw_lo and c[i] > o[i] and c[i] > max(o[i - 1], c[i - 1]):
                sl_px = min(l[i - 1], l[i]) - 0.15 * a[i]
                if (c[i] - sl_px) < min_sl:
                    sl_px = c[i] - min_sl
                if (c[i] - sl_px) <= 4.0 * a[i]:
                    et.append(dec[i]); sd.append(1); sl.append(sl_px); ref.append(c[i])
        else:
            sw_hi = np.max(h[i - 18:i - 1])
            if ((h[i - 1] > sw_hi) or (h[i] > sw_hi)) and c[i] < sw_hi and c[i] < o[i] and c[i] < min(o[i - 1], c[i - 1]):
                sl_px = max(h[i - 1], h[i]) + 0.15 * a[i]
                if (sl_px - c[i]) < min_sl:
                    sl_px = c[i] + min_sl
                if (sl_px - c[i]) <= 4.0 * a[i]:
                    et.append(dec[i]); sd.append(-1); sl.append(sl_px); ref.append(c[i])
    return _pack(et, sd, sl, ref)


def build_arch6_limitema20_volnorm(m5, m15, h4, d1, sl_atr_d1=0.22, min_sl=0.0, is_crypto=False):
    t = m15["ts"].astype(np.int64)
    h, l, c = m15["h"], m15["l"], m15["c"]
    e20 = ema_mt5(c, 20)
    dec = t + M15
    tdir = _dual_trend_map(h4, d1, dec)
    d1v = d1_atr_causal(m5)
    ja = np.searchsorted(m5["ts"].astype(np.int64), dec, side="right") - 1
    et, sd, sl, ref, tr, ex, ok = [], [], [], [], [], [], []
    for i in range(40, len(t) - 1):
        d = tdir[i]
        if d == 0 or ja[i] < 0 or d1v["atr"][ja[i]] <= 0.0:
            continue
        uh = int((dec[i] // HOUR) % 24)
        if (not is_crypto) and uh >= 21:
            continue
        sld = max(min_sl, sl_atr_d1 * d1v["atr"][ja[i]])
        if d > 0 and c[i] > np.max(h[i - 10:i]) and c[i] > e20[i]:
            et.append(dec[i]); sd.append(1); sl.append(-sld); ref.append(e20[i])
            tr.append(e20[i]); ex.append(dec[i] + 12 * M15); ok.append(2)
        elif d < 0 and c[i] < np.min(l[i - 10:i]) and c[i] < e20[i]:
            et.append(dec[i]); sd.append(-1); sl.append(-sld); ref.append(e20[i])
            tr.append(e20[i]); ex.append(dec[i] + 12 * M15); ok.append(2)
    return _pack(et, sd, sl, ref, tr, ex, ok)


def main():
    t0 = time.time()
    lines = []
    def log(s=""):
        lines.append(s)
        print(s, flush=True)

    log("=" * 150)
    log("PHASE 9 — AXIS 6: 15-MARKET VOLATILITY-NORMALIZED MULTI-ASSET SNIPER CONVEX EXPANSION (2021-2026)")
    log("=" * 150)

    arch_names = [
        "Arch1_Core750_E2",
        "Arch1_Core750_E1",
        "Arch2_GHostH1_E2",
        "Arch3_TrendPB_E1",
        "Arch5_KB1Sweep_E1",
        "Arch6_LimitEMA20_E1",
    ]
    results_1x = {a: {} for a in arch_names}
    results_2x = {a: {} for a in arch_names}

    for sym in P8_SYMBOLS:
        st_t = time.time()
        is_crypto = ASSET_CLASS[sym] == "Crypto"
        sp_med = float(P8_COST[sym].get("stress_spread", 0.0))
        min_sl = 12.0 * sp_med

        m5 = load_tf_bars(sym, "M5")
        m15 = load_tf_bars(sym, "M15")
        h1 = load_tf_bars(sym, "H1")
        h4 = load_tf_bars(sym, "H4")
        d1 = load_tf_bars(sym, "D1")
        tc = { (sym, yr): load_year_ticks_contig(sym, yr) for yr in YEARS }

        ev_core = build_arch1_core_volnorm(m5, m15, h4, sl_atr_d1=0.25, lb=750, min_sl=min_sl)
        ev_gh = build_arch2_ghost_volnorm(m5, h1, n_older=24, n_newer=12, sl_atr_d1=0.25, min_sl=min_sl)
        ev_tp = build_arch3_trendpb_volnorm(m15, h4, d1, min_sl=min_sl, is_crypto=is_crypto)
        ev_kb = build_arch5_kb1_volnorm(m15, h4, d1, min_sl=min_sl, is_crypto=is_crypto)
        ev_lm = build_arch6_limitema20_volnorm(m5, m15, h4, d1, sl_atr_d1=0.22, min_sl=min_sl, is_crypto=is_crypto)

        jobs = [
            ("Arch1_Core750_E2",    ev_core, EXIT_LAB_PRESETS["E2_BE12_TP10"], 4 * HOUR),
            ("Arch1_Core750_E1",    ev_core, EXIT_LAB_PRESETS["E1_TP8"],       4 * HOUR),
            ("Arch2_GHostH1_E2",    ev_gh,   EXIT_LAB_PRESETS["E2_BE12_TP10"], 2 * HOUR),
            ("Arch3_TrendPB_E1",    ev_tp,   EXIT_LAB_PRESETS["E1_TP8"],       HOUR),
            ("Arch5_KB1Sweep_E1",   ev_kb,   EXIT_LAB_PRESETS["E1_TP8"],       2 * HOUR),
            ("Arch6_LimitEMA20_E1", ev_lm,   EXIT_LAB_PRESETS["E1_TP8"],       2 * HOUR),
        ]
        log(f"\n--- {sym} ({ASSET_CLASS[sym]}, min_sl={min_sl:.5g}) ---")
        for anm, ev, ec, cd in jobs:
            t1 = sim_events_p9(ev, sym, cost_mult=1.0, exit_spec=ec, max_pos=2, cooldown_ms=cd, tick_cache=tc)
            t2 = sim_events_p9(ev, sym, cost_mult=2.0, exit_spec=ec, max_pos=2, cooldown_ms=cd, tick_cache=tc)
            results_1x[anm][sym] = t1
            results_2x[anm][sym] = t2
            m2 = convex_metrics(t2, sym)
            log("  " + fmt_convex_row(f"{sym}_{anm}", t1, sym) + f" | S2x={m2['net_r']:+6.1f}(PF{m2['pf']:.2f},PosY{m2['pos_years']}/6)")
        del tc  # free memory between symbols

    # Cross-Asset Universality Summary
    log("\n=== CROSS-ASSET UNIVERSALITY SUMMARY (IS 2021-2024 POSITIVE MARKETS & FULL 6Y STRESS 2.0x SURVIVORS) ===")
    for anm in arch_names:
        is_pos = [s for s in P8_SYMBOLS if convex_metrics(results_1x[anm][s], s)["is_net"] > 0]
        s2_pos = [s for s in P8_SYMBOLS if convex_metrics(results_2x[anm][s], s)["net_r"] > 0 and convex_metrics(results_2x[anm][s], s)["pos_years"] >= 4]
        log(f"  {anm:20s}: IS>0 in {len(is_pos):2d}/15 {is_pos} | S2x(>=4/6y)>0 in {len(s2_pos):2d}/15 {s2_pos}")

    # Build IS-selected Multi-Asset Sniper Convex Portfolios (select symbols strictly on IS PF >= 1.15 & IS Net > 20!)
    log("\n=== SYNCHRONOUS MULTI-ASSET SNIPER CONVEX PORTFOLIOS (SYMBOLS SELECTED STRICTLY ON IS 2021-2024) ===")
    saved_port = {}
    for anm in arch_names:
        sel = [s for s in P8_SYMBOLS if convex_metrics(results_1x[anm][s], s)["is_pf"] >= 1.15 and convex_metrics(results_1x[anm][s], s)["is_net"] >= 20.0]
        if len(sel) >= 2:
            d1 = {f"{s}_{anm}": results_1x[anm][s] for s in sel}
            d2 = {f"{s}_{anm}": results_2x[anm][s] for s in sel}
            for cap in (4.0, 6.0):
                p1 = simulate_multi_portfolio(d1, cap=cap)["trades"]
                p2 = simulate_multi_portfolio(d2, cap=cap)["trades"]
                m2 = convex_metrics(p2)
                pnm = f"MA_{anm}_cap{int(cap)}({len(sel)}m)"
                log("  " + fmt_convex_row(pnm, p1) + f" | S2x={m2['net_r']:+6.1f}(PF{m2['pf']:.2f},PosY{m2['pos_years']}/6) | syms={sel}")
                saved_port[pnm] = (p1, p2, sel)

    log(f"\n[Axis 6 completed in {time.time() - t0:.1f}s]")
    with open(os.path.join(P9_RES, "p9_axis6_multiasset_15.txt"), "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    with open(os.path.join(P9_RES, "p9_axis6_multiasset_15.pkl"), "wb") as f:
        pickle.dump(dict(r1=results_1x, r2=results_2x, portfolios=saved_port), f)


if __name__ == "__main__":
    main()
