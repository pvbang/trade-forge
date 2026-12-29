"""Phase 8 Step 0B: Data Integrity & Real-Spread Cost Calibration Audit for all 15 symbols (2021-2026).

Verifies:
  - 72/72 months coverage & tick counts
  - Zero inverted quotes (ask >= bid) after float32 mmap load
  - Median & p90 real bid-ask spread, daily ATR14 (abs & % price)
  - Writes calibrated P8_COST JSON to phase8/results/p8_cost_calibration.json
"""
import os
import sys
import json
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p8lib import (
    P8_SYMBOLS, P8_RES, P8_COST, P8_MIN_LOT_USD_PER_PT, YEARS,
    load_tf_bars, load_year_ticks_contig, d1_atr_causal,
)

# Realistic ECN commission ($7/lot RT) & overnight swap (~3.65%/yr FX/Indices/Metals, 18.25%/yr Crypto)
def calibrate_symbol_cost(sym, med_spr, med_px):
    c = dict(P8_COST[sym])
    # stress_spread = median real tick spread (so Stress 2.0x adds +1.0x real spread on top of embedded bid/ask)
    c["stress_spread"] = float(med_spr)
    c["slip_entry"] = float(max(med_spr * 0.30, 1e-6))
    c["slip_exit"] = float(max(med_spr * 0.30, 1e-6))
    c["limit_buf"] = float(max(med_spr * 0.20, 1e-6))
    # Commission $7/lot RT converted to price units (0 for spread-only CFD indices)
    if sym in ("USTEC", "US30", "US500", "DE30"):
        c["comm_round_turn"] = 0.0
    elif sym in ("EURUSD", "GBPUSD", "AUDUSD"):
        c["comm_round_turn"] = 0.00007
    elif sym == "USDCAD":
        c["comm_round_turn"] = float(0.00007 * med_px)
    elif sym in ("USDJPY", "GBPJPY", "EURJPY"):
        c["comm_round_turn"] = float(0.00007 * med_px)
    elif sym == "ETHUSD":
        c["comm_round_turn"] = float(max(0.50, 0.0002 * med_px))
    # Overnight swap (~3.65%/yr -> 0.01%/day of price; Crypto 18.25%/yr -> 0.05%/day)
    if sym in ("BTCUSD", "ETHUSD"):
        c["swap_night"] = float(0.0005 * med_px)
    elif sym in ("GBPJPY", "EURJPY", "AUDUSD", "USDCAD", "DE30"):
        c["swap_night"] = float(0.0001 * med_px)
    c["triple_swap"] = 1
    return c


def main():
    lines = []
    def log(s=""):
        lines.append(s)
        print(s, flush=True)

    log("=" * 120)
    log("PHASE 8 DATA INTEGRITY & REAL-SPREAD COST CALIBRATION AUDIT (15 SYMBOLS, 2021-2026)")
    log("=" * 120)
    log(f"{'Symbol':8s} | {'Yrs':3s} | {'Ticks(M)':8s} | {'Inv':4s} | {'MedPx':10s} | {'MedSpr':9s} | {'P90Spr':9s} | {'ATR_D1':9s} | {'ATR%':6s} | {'ATR/Spr':7s}")
    log("-" * 120)

    cal = {}
    new_syms = {"GBPJPY", "EURJPY", "AUDUSD", "USDCAD", "DE30", "ETHUSD"}
    for sym in P8_SYMBOLS:
        tot_t = 0
        inv_t = 0
        yrs_ok = 0
        spr_samples = []
        px_samples = []
        for yr in YEARS:
            tk = load_year_ticks_contig(sym, yr)
            if tk is None or len(tk[0]) == 0:
                continue
            ts, bid, ask = tk
            yrs_ok += 1
            tot_t += len(ts)
            inv_t += int(np.sum(ask < bid))
            step = max(1, len(ts) // 20000)
            spr_samples.append((ask[::step].astype(np.float64) - bid[::step].astype(np.float64)))
            px_samples.append(bid[::step].astype(np.float64))
        if yrs_ok == 0:
            log(f"{sym:8s} | MISSING")
            continue
        spr_all = np.concatenate(spr_samples)
        px_all = np.concatenate(px_samples)
        med_spr = float(np.median(spr_all))
        p90_spr = float(np.percentile(spr_all, 90))
        med_px = float(np.median(px_all))

        m5 = load_tf_bars(sym, "M5")
        atr_ctx = d1_atr_causal(m5)
        atr_v = atr_ctx["atr"]
        atr_v = atr_v[atr_v > 0]
        med_atr = float(np.median(atr_v)) if len(atr_v) else 0.0
        atr_pct = 100.0 * med_atr / med_px if med_px > 0 else 0.0
        asr = med_atr / med_spr if med_spr > 1e-12 else 0.0

        log(f"{sym:8s} | {yrs_ok}/6 | {tot_t/1e6:8.2f} | {inv_t:4d} | {med_px:10.5g} | {med_spr:9.5g} | {p90_spr:9.5g} | {med_atr:9.5g} | {atr_pct:5.2f}% | {asr:7.1f}")
        if sym in new_syms:
            cal[sym] = calibrate_symbol_cost(sym, med_spr, med_px)

    out_json = os.path.join(P8_RES, "p8_cost_calibration.json")
    with open(out_json, "w", encoding="utf-8") as f:
        json.dump(cal, f, indent=2)
    log(f"\nCalibrated costs written to {out_json}:")
    for k, v in cal.items():
        log(f"  {k:8s}: slip={v['slip_entry']:.5g} comm={v['comm_round_turn']:.5g} swap={v['swap_night']:.5g} stress_spr={v['stress_spread']:.5g}")

    out_txt = os.path.join(P8_RES, "p8_data_audit.txt")
    with open(out_txt, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    print(f"Saved -> {out_txt}")


if __name__ == "__main__":
    main()
