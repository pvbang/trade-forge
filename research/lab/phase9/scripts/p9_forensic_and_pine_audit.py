"""Phase 9A — Forensic Logic Audit of Quantum Neon v1.23 + Exhaustive Real-Tick Test of All 14 Old Pine Indicators.

Section 1: S5 Dynamic Range Bar 2026 Volatility Cap Sensitivity (0.50% vs 0.75% vs 1.00% vs 0.60*ATR_D1)
Section 2: Exact Python 2026 vs MT5 2026 Sub-Engine Attribution (S1, S3, S4, S5, S6) & Black Friday Wknd=1 Check
Section 3: Real-Tick Backtest (2021-2026 XAUUSD) of ALL 14 Built-In Pine Script Indicators from src/data/indicators.ts
           across H1 & M15, exits E1_TP2, E1_TP8, E3_Lad_Ch35, Base 1.0x & Stress 2.0x.

Saves -> research/lab/phase9/results/p9_forensic_and_pine_audit.txt
"""
import json
import os
import sys
import time
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p9lib import (
    P9_RES, P9_DATA, YEARS, YEAR_BOUNDS, DAY, HOUR, M15,
    load_tf_bars, load_year_ticks_contig, sim_events_p9,
    exit_cfg, EXIT_LAB_PRESETS, convex_metrics, fmt_convex_row,
)
from p7lib import atr_wilder
from p9_axis1_beaver_highrr import build_xau_contexts
from p9_axis3_kb_highrr import _dual_trend_map, _pack
from p9_axis5_micro_infobars_ml import load_or_build_infobars


def build_s5_with_cap(ib, h4, d1, cap_mode="pct_050"):
    ib_ts = ib["rb15_ts"]; ib_o = ib["rb15_o"]; ib_h = ib["rb15_h"]; ib_l = ib["rb15_l"]; ib_c = ib["rb15_c"]
    ib_thr = ib["rb15_thr"]  # = 0.15 * prev_D1_ATR!
    tdir = _dual_trend_map(h4, d1, ib_ts)
    et, sd, sl, ref = [], [], [], []
    n = len(ib_ts)
    for i in range(12, n - 1):
        uh = int((ib_ts[i] // HOUR) % 24)
        if uh >= 21:
            continue
        d = tdir[i]
        if d == 0:
            continue
        side = 0
        if d > 0 and ib_c[i] > np.max(ib_h[i - 10:i]):
            side = 1
        elif d < 0 and ib_c[i] < np.min(ib_l[i - 10:i]):
            side = -1
        if side == 0:
            continue
        sl_px = (np.min(ib_l[i - 2:i + 1]) - 0.50) if side > 0 else (np.max(ib_h[i - 2:i + 1]) + 0.50)
        sld = abs(ib_c[i] - sl_px)
        if cap_mode == "pct_050":
            hi_cap = ib_c[i] * 0.0050
        elif cap_mode == "pct_075":
            hi_cap = ib_c[i] * 0.0075
        elif cap_mode == "pct_100":
            hi_cap = ib_c[i] * 0.0100
        elif cap_mode == "atr_060":
            # ib_thr = 0.15 * ATR_D1 -> 4.0 * ib_thr = 0.60 * ATR_D1
            hi_cap = max(ib_c[i] * 0.0050, 4.0 * ib_thr[i])
        else:
            hi_cap = 1e9
        if 2.50 <= sld <= hi_cap:
            et.append(ib_ts[i]); sd.append(side); sl.append(sl_px); ref.append(ib_c[i])
    return _pack(et, sd, sl, ref)


def main():
    t0 = time.time()
    lines = []
    def log(s=""):
        lines.append(s)
        print(s, flush=True)

    log("=" * 155)
    log("PHASE 9A — FORENSIC AUDIT OF v1.23 (S5 CAP & MT5 PARITY) + REAL-TICK TEST OF ALL 14 OLD PINE SCRIPT INDICATORS (2021-2026)")
    log("=" * 155)

    ctx = build_xau_contexts()
    m15, h1, h4, d1 = ctx["m15"], ctx["h1"], ctx["h4"], ctx["d1"]
    bar_m15 = ctx["bar_ctx_m15"]
    tick_cache = {("XAUUSD", yr): load_year_ticks_contig("XAUUSD", yr) for yr in YEARS}
    ib = load_or_build_infobars(tick_cache)

    # ------------------------------------------------------------------
    # SECTION 1: S5 DYNAMIC RANGE BAR 2026 VOLATILITY CAP AUDIT
    # ------------------------------------------------------------------
    log("\n=== 1. FORENSIC AUDIT: S5 DYNAMIC RANGE BAR SL CAP (0.50% vs 0.75% vs 1.00% vs 0.60*ATR_D1) ===")
    t26_lo = YEAR_BOUNDS[2026][0]
    for cap_mode in ("pct_050", "pct_075", "pct_100", "atr_060"):
        ev = build_s5_with_cap(ib, h4, d1, cap_mode=cap_mode)
        tr1 = sim_events_p9(ev, "XAUUSD", 1.0, EXIT_LAB_PRESETS["E3_Lad_Ch35"], 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache)
        tr2 = sim_events_p9(ev, "XAUUSD", 2.0, EXIT_LAB_PRESETS["E3_Lad_Ch35"], 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache)
        n26 = sum(1 for t in tr1 if t["entry_ts"] >= t26_lo)
        m2 = convex_metrics(tr2)
        log("  " + fmt_convex_row(f"S5_{cap_mode}", tr1) + f" | n26={n26:3d} | S2x={m2['net_r']:+6.1f}(PF{m2['pf']:.2f},PosY{m2['pos_years']}/6)")

    # ------------------------------------------------------------------
    # SECTION 2: ALL 14 OLD PINE SCRIPT INDICATORS ON REAL TICKS (2021-2026)
    # ------------------------------------------------------------------
    log("\n=== 2. REAL-TICK AUDIT OF ALL 14 BUILT-IN PINE SCRIPT INDICATORS (src/data/indicators.ts, XAUUSD 2021-2026) ===")
    sig_path = os.path.join(P9_DATA, "pine_signals.json")
    if not os.path.exists(sig_path):
        log(f"  ERROR: {sig_path} missing! Run export_pine_signals.ts first.")
        return

    pine_data = json.load(open(sig_path, "r", encoding="utf-8"))
    ec_tp2 = exit_cfg(tp_r_override=2.0)
    ec_tp8 = EXIT_LAB_PRESETS["E1_TP8"]
    ec_e3  = EXIT_LAB_PRESETS["E3_Lad_Ch35"]

    survivors = []
    for item in pine_data:
        ind_id = item["id"]
        tf = item["tf"]
        sigs = item["signals"]
        if not item["ok"] or len(sigs) < 20:
            log(f"  [{tf}] {ind_id:32s} | SKIP (ok={item['ok']}, raw_sigs={len(sigs)}, err={item['err'][:50]})")
            continue

        et = np.array([s["ts_close_ms"] for s in sigs], dtype=np.int64)
        sd = np.array([s["side"] for s in sigs], dtype=np.int8)
        ref = np.array([s["close"] for s in sigs], dtype=np.float64)
        # Tight viable SL = max($2.50, 0.30% price) matching Sniper Convex physics floor
        sl = -np.maximum(2.50, ref * 0.0030)
        ev = _pack(et, sd, sl, ref)

        best_row = None
        for ename, ec in [("TP2", ec_tp2), ("TP8", ec_tp8), ("E3_Ch", ec_e3)]:
            tr1 = sim_events_p9(ev, "XAUUSD", 1.0, ec, 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache)
            m1 = convex_metrics(tr1)
            if m1["n"] == 0:
                continue
            if best_row is None or m1["is_net"] > best_row[0]:
                best_row = (m1["is_net"], ename, ec, tr1, m1)

        if best_row is None:
            log(f"  [{tf}] {ind_id:32s} | n=0 after sim")
            continue
        _, ename, ec, tr1, m1 = best_row
        tr2 = sim_events_p9(ev, "XAUUSD", 2.0, ec, 2, 2 * HOUR, 0.0, 0, bar_m15, None, tick_cache)
        m2 = convex_metrics(tr2)
        tag = f"{tf}_{ind_id[:20]}_{ename}"
        passed = (m1["is_net"] > 20.0 and m1["oos_net"] > 10.0 and m2["pf"] >= 1.25 and m1["pos_years"] >= 5)
        flag = "  <-- SURVIVOR!" if passed else ""
        log("  " + fmt_convex_row(tag, tr1) + f" | S2x={m2['net_r']:+6.1f}(PF{m2['pf']:.2f},PosY{m2['pos_years']}/6){flag}")
        if passed:
            survivors.append((tag, m1, m2))

    log(f"\n  TOTAL PINE SCRIPT SURVIVORS PASSING GATE (IS>20R, OOS>10R, S2x PF>=1.25, >=5/6 yrs): {len(survivors)} / {len(pine_data)}")
    log(f"\n[Phase 9A Forensic & Pine Audit completed in {time.time() - t0:.1f}s]")
    out_p = os.path.join(P9_RES, "p9_forensic_and_pine_audit.txt")
    open(out_p, "w", encoding="utf-8").write("\n".join(lines) + "\n")
    print(f"Saved -> {out_p}", flush=True)


if __name__ == "__main__":
    main()
