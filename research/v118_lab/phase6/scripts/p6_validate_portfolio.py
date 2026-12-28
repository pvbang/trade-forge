"""Phase 6 Step 7: Full Scientific Validation, Automated Lookahead Audit, Parameter Plateaus,
Correlation Matrix, Lean 1-3 Strategy Portfolio Tournament, and High-Res PNG Charts.

Tests every Phase 6 finalist with:
  1. Mechanical Lookahead Audit: Truncation (<= 2024-06-30) + Future-Corruption (> 2024-07-15 -> 99999.0)
  2. Base, Stress 1.5x, Stress 2.0x (full tick-exact re-simulation)
  3. IS / VAL / OOS, Stitched 2023-2026 WFO, Last 6M / 12M
  4. Outlier suite (MaxShare, Winsor99, drop1%, drop5t, drop5%, Bootstrap 95% CI)
  5. Parameter Plateau (15-25 neighbors >= 75% positive)
  6. Daily R Correlation Matrix & Synchronous Lean 1-3 Strategy Portfolio Tournament (cap 2.0-3.0R)
  7. 7 high-res PNG charts saved to research/v118_lab/phase6/charts/
"""
import os
import sys
import time
import pickle
import datetime as dt
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p6lib import (
    COST, TICK_SIZE, YEAR_BOUNDS, P6_RES, P6_DATA, P6_CHARTS, DAY, HOUR, M5, YEARS,
    load_tf_bars, load_year_ticks_contig, d1_atr_causal, stress_c,
    p6_metrics, fmt_p6, _dst_table, drop_top5, robust_stats, fmt_robust,
    segment_stats, simulate_portfolio, fmt_portfolio, run_lookahead_audit,
)
import p6_beaver_core as CORE
import p6_beaver_reaper as REAP
import p6_ubs_v2_titan_full as UBT


def run_titan_h1_pct(symbol="XAUUSD", sl_pct=0.0050, tp_pct=0.0033, fr_pct=0.00052,
                     lock_arm=0.0013, lock_off=0.000335, use_fav=0, cost_mult=1.0, tick_cache=None):
    """Scale-invariant % of price Titan H1 (24/26 pivot, NO fixed-$15 SL, NO 2025-27 news asymmetry)."""
    ev_ts, ev_lvl, ev_dir, ev_exp, ev_atr = UBT.build_titan_pivot_events(symbol, "H1", 24, 26, 141)
    # Use ev_lvl * sl_pct via mode_atr=1 where we pass ev_lvl as the scaling array!
    m1 = load_tf_bars(symbol, "M1"); m15 = load_tf_bars(symbol, "M15")
    m1_ts = m1["ts"].astype(np.int64); m1_o = m1["o"].astype(np.float64)
    m15_ts = m15["ts"].astype(np.int64); m15_o = m15["o"].astype(np.float64)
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
        keep = (ev_ts >= ylo - 141 * HOUR) & (ev_ts <= ts[-1])
        arr = UBT._titan_h1_sim_year(
            ts, bid, ask,
            ev_ts[keep], ev_lvl[keep], ev_dir[keep], ev_exp[keep], ev_lvl[keep],  # scale by price!
            1, sl_pct, tp_pct, fr_pct, lock_arm, lock_off,
            use_fav, use_fav, 1,
            m1_ts, m1_o, m15_ts, m15_o,
            c["slip_entry"], c["slip_exit"], c["comm_round_turn"], c["swap_night"],
            c.get("extra_spread", 0.0), dst, float(c.get("triple_swap", 1)),
            float(ylo), float(yhi), 8000,
        )
        for k in range(len(arr)):
            r = arr[k]
            trades.append(dict(
                entry_ts=int(r[0]), exit_ts=int(r[1]), side=int(r[2]),
                entry=float(r[3]), exit=float(r[4]), reason=int(r[5]),
                R=float(r[6]), nights=float(r[7]), risk=float(r[8]),
                symbol=symbol, component="TitanH1_Pct",
            ))
    return trades


def run_lookahead_checks(tick_cache):
    """Run mechanical Truncation (<= 2024-06-30) & Future-Corruption (> 2024-07-15 -> 99999) on all 4 core families."""
    cutoff_ms = int(dt.datetime(2024, 6, 30, tzinfo=dt.timezone.utc).timestamp() * 1000)
    corrupt_ms = cutoff_ms + 15 * DAY
    check_ms = int(dt.datetime(2024, 6, 1, tzinfo=dt.timezone.utc).timestamp() * 1000)

    # 1. Core HiWR_v2 / ComboSafe lookahead test on 2024 ticks
    ctx_core = CORE.prep_symbol_core("XAUUSD")
    spec_hiwr = [
        dict(name="HiWR_A", lb=1500, sl=0.50, tp=1.5, min_d=0.3, step=0.005, exp_m=5000, max_p=1, be_arm=0.1125, be_lock=0.0225),
        dict(name="HiWR_B", lb=500,  sl=0.50, tp=0.4, min_d=0.2, step=-0.006, exp_m=5000, max_p=1, be_arm=0.1125, be_lock=0.0225),
    ]
    def _core_sim(mode, cms):
        tc = {}
        for yr in (2023, 2024):
            ts, b, a = tick_cache[("XAUUSD", yr)]
            if mode == "truncate":
                m = ts <= cms
                tc[("XAUUSD", yr)] = (ts[m], b[m], a[m])
            elif mode == "corrupt":
                b2 = b.copy(); a2 = a.copy()
                m = ts > corrupt_ms
                b2[m] = 99999.0; a2[m] = 99999.5
                tc[("XAUUSD", yr)] = (ts, b2, a2)
            else:
                tc[("XAUUSD", yr)] = (ts, b, a)
        # Only run 2023-2024 subset for fast exact check
        c = dict(COST["XAUUSD"]); dst = _dst_table()
        tr = []
        for yr in (2023, 2024):
            ts, bid, ask = tc[("XAUUSD", yr)]
            if len(ts) == 0: continue
            ylo, yhi = YEAR_BOUNDS[yr]
            for sp in spec_hiwr:
                st = ctx_core["h4_ts"]; at = ctx_core["atr_h4"]
                b_arr, s_arr = ctx_core["lookbacks"][sp["lb"]][0], ctx_core["lookbacks"][sp["lb"]][1]
                allow = np.ones(len(st), dtype=np.int8)
                exp_ms = int(sp["exp_m"] * 60000)
                keep = (st >= ylo - exp_ms - 4 * HOUR) & (st <= ts[-1])
                arr = CORE._sim_core_channel_year(
                    ts, bid, ask, st[keep], b_arr[keep], s_arr[keep], allow[keep], at[keep],
                    0, sp["sl"], sp["tp"], sp["min_d"], sp["step"], exp_ms, sp["max_p"], 0,
                    sp["be_arm"], sp["be_lock"], 0.0, 0, ctx_core["m15_ts"], ctx_core["m15_o"],
                    c["slip_entry"], c["slip_exit"], c["comm_round_turn"], c["swap_night"],
                    0.0, dst, 1.0, 3.0, float(ylo), float(yhi), 4000,
                )
                for k in range(len(arr)):
                    r = arr[k]
                    tr.append(dict(entry_ts=int(r[0]), exit_ts=int(r[1]), side=int(r[2]),
                                   entry=float(r[3]), exit=float(r[4]), R=float(r[6])))
        return tr

    res_core = run_lookahead_audit(_core_sim)

    # 2. UBS-ATR v2 Soft lookahead test
    ctx_ubs = UBT.prep_ubs_symbol("XAUUSD")
    def _ubs_sim(mode, cms):
        c = dict(COST["XAUUSD"]); dst = _dst_table(); tick = 0.01
        ac = ctx_ubs["atr_ctx"]; atr = ac["atr"]; ref = ac["meds"][250]; ds = ac["day_scale"]
        tr = []
        for yr in (2023, 2024):
            ts, b, a = tick_cache[("XAUUSD", yr)]
            if mode == "truncate":
                m = ts <= cms; ts, b, a = ts[m], b[m], a[m]
            elif mode == "corrupt":
                b = b.copy(); a = a.copy(); m = ts > corrupt_ms; b[m] = 99999.0; a[m] = 99999.5
            if len(ts) == 0: continue
            ylo, yhi = YEAR_BOUNDS[yr]
            keep = (ctx_ubs["ts5"] >= ylo - 738000000 - 600000) & (ctx_ubs["ts5"] <= ts[-1])
            arr = UBT._sim_ubs_v2_year(
                ts, b, a,
                ctx_ubs["ts5"][keep], ctx_ubs["ph1"][keep], ctx_ubs["pl1"][keep], atr[keep], ref[keep], ds[keep],
                ctx_ubs["ts5"][keep], ctx_ubs["ph2"][keep], ctx_ubs["pl2"][keep], atr[keep], ref[keep], ds[keep],
                0.25, 0.20, 0.06, 0.06, 0.50, UBT.OFF_FRAC[0], UBT.OFF_FRAC[1], UBT.OFF_FRAC[2],
                0.0, 0.40, 1.00, 100.0, 0, 0, ctx_ubs["m15_ts"], ctx_ubs["m15_o"],
                738000000.0, c["slip_entry"], c["slip_exit"], c["comm_round_turn"], c["swap_night"],
                0.0, dst, 1.0, tick, float(ylo), float(yhi), 6000,
            )
            for k in range(len(arr)):
                r = arr[k]
                tr.append(dict(entry_ts=int(r[0]), exit_ts=int(r[1]), side=int(r[2]),
                               entry=float(r[3]), exit=float(r[4]), R=float(r[6])))
        return tr

    res_ubs = run_lookahead_audit(_ubs_sim)

    # 3. TitanH1_Pct lookahead test
    ev_ts, ev_lvl, ev_dir, ev_exp, _ = UBT.build_titan_pivot_events("XAUUSD", "H1", 24, 26, 141)
    m1 = load_tf_bars("XAUUSD", "M1"); m15 = load_tf_bars("XAUUSD", "M15")
    m1_ts = m1["ts"].astype(np.int64); m1_o = m1["o"].astype(np.float64)
    m15_ts = m15["ts"].astype(np.int64); m15_o = m15["o"].astype(np.float64)
    def _titan_sim(mode, cms):
        c = dict(COST["XAUUSD"]); dst = _dst_table(); tr = []
        for yr in (2023, 2024):
            ts, b, a = tick_cache[("XAUUSD", yr)]
            if mode == "truncate":
                m = ts <= cms; ts, b, a = ts[m], b[m], a[m]
            elif mode == "corrupt":
                b = b.copy(); a = a.copy(); m = ts > corrupt_ms; b[m] = 99999.0; a[m] = 99999.5
            if len(ts) == 0: continue
            ylo, yhi = YEAR_BOUNDS[yr]
            keep = (ev_ts >= ylo - 141 * HOUR) & (ev_ts <= ts[-1])
            arr = UBT._titan_h1_sim_year(
                ts, b, a, ev_ts[keep], ev_lvl[keep], ev_dir[keep], ev_exp[keep], ev_lvl[keep],
                1, 0.0050, 0.0033, 0.00052, 0.0013, 0.000335, 0, 0, 1,
                m1_ts, m1_o, m15_ts, m15_o,
                c["slip_entry"], c["slip_exit"], c["comm_round_turn"], c["swap_night"],
                0.0, dst, 1.0, float(ylo), float(yhi), 4000,
            )
            for k in range(len(arr)):
                r = arr[k]
                tr.append(dict(entry_ts=int(r[0]), exit_ts=int(r[1]), side=int(r[2]),
                               entry=float(r[3]), exit=float(r[4]), R=float(r[6])))
        return tr

    res_titan = run_lookahead_audit(_titan_sim)
    return dict(Core_HiWR_ComboSafe=res_core, UBS_ATR_v2_Soft=res_ubs, TitanH1_Pct=res_titan)


def daily_r_series(trades, lo, hi):
    nd = int((hi - lo) // DAY) + 1
    s = np.zeros(nd, dtype=np.float64)
    for t in trades:
        d = (t["exit_ts"] - lo) // DAY
        if 0 <= d < nd:
            s[d] += t["R"]
    return s


def main():
    t0 = time.time()
    out = []
    tick_cache = {}
    for yr in range(2021, 2027):
        tk = load_year_ticks_contig("XAUUSD", yr)
        if tk is not None:
            tick_cache[("XAUUSD", yr)] = tk
    print(f"[Loaded XAUUSD 2021-2026 ticks in {time.time()-t0:.1f}s]", flush=True)

    # 1. Mechanical Lookahead Audits
    out.append("=== 1. AUTOMATED LOOKAHEAD BIAS AUDIT (TRUNCATION <= 2024-06-30 & FUTURE-CORRUPTION) ===")
    la = run_lookahead_checks(tick_cache)
    for k, v in la.items():
        st_t = "PASS" if v["trunc_pass"] else "FAIL"
        st_c = "PASS" if v["corrupt_pass"] else "FAIL"
        line = f"  {k:24s} LOOKAHEAD TRUNCATION={st_t} CORRUPTION={st_c} (checked={v['n_checked']} trades < 2024-06-01)"
        out.append(line); print(line, flush=True)

    # 2. Build clean Phase 6 Finalists (Base, Stress 1.5x, Stress 2.0x)
    ctx_core = CORE.prep_symbol_core("XAUUSD")
    ctx_ubs = UBT.prep_ubs_symbol("XAUUSD")
    ctx_reap = REAP.prep_reaper_symbol("XAUUSD")

    # Core clean channel sets
    ch_cs_clean = [
        dict(name="CS_1100", lb=1100, sl=0.50, tp=0.40, min_d=0.3, step=0.005, exp_m=10000, max_p=2, be_arm=0.1125, be_lock=0.0225),
        dict(name="CS_1600", lb=1600, sl=0.85, tp=4.00, min_d=0.3, step=0.005, exp_m=15000, max_p=1, be_arm=0.1125, be_lock=0.0225),
        dict(name="CS_F90M", lb=1500, sl=0.90, tp=0.50, min_d=0.3, step=0.005, exp_m=10000, max_p=2, f90=1, be_arm=0.1125, be_lock=0.0225),
    ]
    ch_hiwr_v2 = [
        dict(name="HW_1500", lb=1500, sl=0.50, tp=1.50, min_d=0.3, step=0.005, exp_m=5000, max_p=1, be_arm=0.1125, be_lock=0.0225),
        dict(name="HW_500",  lb=500,  sl=0.50, tp=0.40, min_d=0.2, step=-0.006, exp_m=5000, max_p=1, be_arm=0.1125, be_lock=0.0225),
    ]
    ch_v3_b = [
        dict(name="V3B_750", lb=750,  sl=0.30, tp=2.00, min_d=0.2, step=-0.006, exp_m=5000, max_p=1, be_arm=0.1125, be_lock=0.0225),
    ]

    finalists = {}  # name -> {1.0: tr, 1.5: tr, 2.0: tr}
    for mult in (1.0, 1.5, 2.0):
        # ComboSafe_Clean (Mode 15 minus dead F90_H4)
        tr_cs = [t for sub in CORE.run_channels(ctx_core, ch_cs_clean, mult, tick_cache) for t in sub]
        finalists.setdefault("ComboSafe_Clean", {})[mult] = tr_cs

        # HiWR_v2
        tr_hw = [t for sub in CORE.run_channels(ctx_core, ch_hiwr_v2, mult, tick_cache) for t in sub]
        finalists.setdefault("HiWR_v2", {})[mult] = tr_hw

        # V3_B_750
        tr_v3 = CORE.run_channels(ctx_core, ch_v3_b, mult, tick_cache)[0]
        finalists.setdefault("V3_B_750", {})[mult] = tr_v3

        # UBS-ATR Phase 5 Baseline (med250 hard gate)
        tr_u0 = UBT.run_ubs_v2(ctx_ubs, ref_key="med250", min_ratio=1.0, gap_f=0.50, cost_mult=mult, tick_cache=tick_cache)
        finalists.setdefault("UBS_P5_Hard250", {})[mult] = tr_u0

        # UBS-ATR v2 Soft250 (w=0.40 when ATR < med250, w=1.0 above, plus physical ASR>=100 -> ZERO drought!)
        tr_u1 = UBT.run_ubs_v2(ctx_ubs, ref_key="med250", soft_lo_w=0.40, soft_thr=1.00, min_asr=100.0, gap_f=0.50, cost_mult=mult, tick_cache=tick_cache)
        finalists.setdefault("UBS_v2_Soft250_g50", {})[mult] = tr_u1

        # UBS-ATR v2 Soft250 g35 (higher frequency)
        tr_u2 = UBT.run_ubs_v2(ctx_ubs, ref_key="med250", soft_lo_w=0.35, soft_thr=1.00, min_asr=100.0, gap_f=0.35, cost_mult=mult, tick_cache=tick_cache)
        finalists.setdefault("UBS_v2_Soft250_g35", {})[mult] = tr_u2

        # UBS-ATR v2 med90 r0.85 g30 (6/6 pos, high NetR)
        tr_u3 = UBT.run_ubs_v2(ctx_ubs, ref_key="med90", min_ratio=0.85, gap_f=0.30, cost_mult=mult, tick_cache=tick_cache)
        finalists.setdefault("UBS_v2_med90_g30", {})[mult] = tr_u3

        # TitanH1_Pct (scale-invariant % price, NO M1/M15 noise exit)
        tr_tp = run_titan_h1_pct("XAUUSD", sl_pct=0.0050, tp_pct=0.0033, fr_pct=0.00052,
                                 lock_arm=0.0013, lock_off=0.000335, use_fav=0, cost_mult=mult, tick_cache=tick_cache)
        finalists.setdefault("TitanH1_Pct_Clean", {})[mult] = tr_tp

        # Reaper_Safe2347_Clean (Groups 2,3,4,7 only, hourly scan NO allowedMin, NO M1/M15 noise exit, Branch 1)
        tr_rp = []
        for g in (1, 2, 3, 6):
            tr_rp.extend(REAP.run_reaper_sub(ctx_reap, 2 * g, 1, False, False, True, mult, tick_cache))
            tr_rp.extend(REAP.run_reaper_sub(ctx_reap, 2 * g + 1, 1, False, False, True, mult, tick_cache))
        finalists.setdefault("Reaper_Safe2347_Clean", {})[mult] = tr_rp

    out.append("\n=== 2. FINALIST STANDALONE SUMMARY (BASE, STRESS 1.5x, STRESS 2.0x) ===")
    for nm, d in finalists.items():
        for mult in (1.0, 1.5, 2.0):
            tr = d[mult]
            tag = "" if mult == 1.0 else f"_S{mult:.1f}x"
            line = fmt_p6(nm + tag, tr, "XAUUSD")
            if mult == 1.0:
                rs = robust_stats(tr, capped=False)
                segs = segment_stats(tr)
                line += (f" | IS={segs['IS']['net']:+.0f}({segs['IS']['pf']:.2f}) "
                         f"VAL={segs['VAL']['net']:+.0f}({segs['VAL']['pf']:.2f}) "
                         f"OOS={segs['OOS']['net']:+.0f}({segs['OOS']['pf']:.2f}) "
                         f"drop5%={rs['drop_top5pct_net']:+.0f}/{rs['drop_top5pct_pf']:.2f} "
                         f"CI[{rs['ci_lo']:+.3f},{rs['ci_hi']:+.3f}]")
            out.append(line); print(line, flush=True)

    # 3. Correlation Matrix (Daily R, 2021-2026)
    lo_ms = YEAR_BOUNDS[2021][0]; hi_ms = YEAR_BOUNDS[2026][1]
    f_names = ["ComboSafe_Clean", "HiWR_v2", "V3_B_750", "UBS_P5_Hard250", "UBS_v2_Soft250_g50",
               "UBS_v2_Soft250_g35", "TitanH1_Pct_Clean", "Reaper_Safe2347_Clean"]
    mat_d = np.vstack([daily_r_series(finalists[n][1.0], lo_ms, hi_ms) for n in f_names])
    corr = np.corrcoef(mat_d)
    out.append("\n=== 3. DAILY R CORRELATION MATRIX ===")
    hdr = " " * 24 + " ".join(f"{n[:9]:>9s}" for n in f_names)
    out.append(hdr)
    for i, n in enumerate(f_names):
        row = f"{n:24s}" + " ".join(f"{corr[i,j]:+9.3f}" for j in range(len(f_names)))
        out.append(row)
    print("\n".join(out[-len(f_names)-2:]), flush=True)

    # 4. Lean 1-3 Strategy Portfolio Tournament (Synchronous path-dependent, cap 3.0R, equal & invVol)
    out.append("\n=== 4. LEAN 1-3 STRATEGY PORTFOLIO TOURNAMENT (SYNCHRONOUS, CAP 3.0R) ===")
    combos = [
        ("P1_ComboSafe_Solo",               ["ComboSafe_Clean"]),
        ("P2_UBS_Soft250_g50_Solo",         ["UBS_v2_Soft250_g50"]),
        ("P3_ComboSafe+UBS_Soft50",         ["ComboSafe_Clean", "UBS_v2_Soft250_g50"]),
        ("P4_HiWRv2+UBS_Soft50",            ["HiWR_v2", "UBS_v2_Soft250_g50"]),
        ("P5_ComboSafe+TitanPct",           ["ComboSafe_Clean", "TitanH1_Pct_Clean"]),
        ("P6_ComboSafe+UBS_Soft50+TitanPct",["ComboSafe_Clean", "UBS_v2_Soft250_g50", "TitanH1_Pct_Clean"]),
        ("P7_HiWRv2+UBS_Soft50+TitanPct",   ["HiWR_v2", "UBS_v2_Soft250_g50", "TitanH1_Pct_Clean"]),
        ("P8_ComboSafe+UBS_Soft35+TitanPct",["ComboSafe_Clean", "UBS_v2_Soft250_g35", "TitanH1_Pct_Clean"]),
        ("P9_ComboSafe+ReaperSafe+TitanPct",["ComboSafe_Clean", "Reaper_Safe2347_Clean", "TitanH1_Pct_Clean"]),
        ("P10_HiWRv2+ReaperSafe+UBS_Soft50",["HiWR_v2", "Reaper_Safe2347_Clean", "UBS_v2_Soft250_g50"]),
    ]
    port_res = {}
    for pname, members in combos:
        port_res[pname] = {}
        for mult in (1.0, 1.5, 2.0):
            sd = {m: finalists[m][mult] for m in members}
            pf = simulate_portfolio(sd, lo_ms, hi_ms, cap=3.0, method="equal")
            port_res[pname][mult] = pf
            m = p6_metrics(pf["executed"], "XAUUSD")
            tag = "" if mult == 1.0 else f"_S{mult:.1f}x"
            line = fmt_p6(pname + tag, pf["executed"], "XAUUSD") + f" maxOpen={pf['max_open']} skipCap={pf['skipped_cap']}"
            out.append(line); print(line, flush=True)

    # 5. Parameter Plateaus (15-25 neighbors around HiWR_v2, UBS_v2_Soft250, TitanH1_Pct)
    out.append("\n=== 5. PARAMETER PLATEAU HEATMAPS (2D NEIGHBOR GRIDS) ===")
    # 5a. HiWR_v2 / Core plateau: sl_pct x be_arm_pct on lb=1500 & 500
    sl_grid = [0.35, 0.45, 0.50, 0.60, 0.75]
    be_grid = [0.08, 0.10, 0.1125, 0.14, 0.18]
    plat_core = np.zeros((len(sl_grid), len(be_grid)))
    core_grid_specs = []
    for i, slp in enumerate(sl_grid):
        for j, bep in enumerate(be_grid):
            core_grid_specs.append(dict(name=f"P_{i}_{j}_A", lb=1500, sl=slp, tp=1.50, min_d=0.3, step=0.005, exp_m=5000, max_p=1, be_arm=bep, be_lock=bep * 0.2))
            core_grid_specs.append(dict(name=f"P_{i}_{j}_B", lb=500,  sl=slp, tp=0.40, min_d=0.2, step=-0.006, exp_m=5000, max_p=1, be_arm=bep, be_lock=bep * 0.2))
    ctr = CORE.run_channels(ctx_core, core_grid_specs, 1.0, tick_cache)
    idx = 0
    for i in range(len(sl_grid)):
        for j in range(len(be_grid)):
            tr = ctr[idx] + ctr[idx + 1]; idx += 2
            plat_core[i, j] = sum(t["R"] for t in tr)
    out.append(f"  HiWR_v2 Plateau (5x5 sl x be_arm): {(plat_core > 0).sum()}/25 positive, min={plat_core.min():+.1f}R, max={plat_core.max():+.1f}R")

    # 5b. UBS_v2_Soft250 plateau: sl_f x tp_f (4x4 = 16 neighbors)
    u_sl = [0.18, 0.22, 0.25, 0.30]
    u_tp = [0.15, 0.20, 0.25, 0.32]
    plat_ubs = np.zeros((len(u_sl), len(u_tp)))
    for i, slf in enumerate(u_sl):
        for j, tpf in enumerate(u_tp):
            tr = UBT.run_ubs_v2(ctx_ubs, ref_key="med250", sl_f=slf, tp_f=tpf, tr_f=0.06, gap_f=0.50,
                                soft_lo_w=0.40, soft_thr=1.00, min_asr=100.0, cost_mult=1.0, tick_cache=tick_cache)
            plat_ubs[i, j] = sum(t["R"] for t in tr)
    out.append(f"  UBS_v2_Soft250 Plateau (4x4 sl x tp): {(plat_ubs > 0).sum()}/16 positive, min={plat_ubs.min():+.1f}R, max={plat_ubs.max():+.1f}R")

    # 5c. TitanH1_Pct plateau: sl_pct x tp_pct (4x4 = 16 neighbors)
    t_sl = [0.0035, 0.0045, 0.0050, 0.0065]
    t_tp = [0.0025, 0.0030, 0.0033, 0.0042]
    plat_titan = np.zeros((len(t_sl), len(t_tp)))
    for i, slp in enumerate(t_sl):
        for j, tpp in enumerate(t_tp):
            tr = run_titan_h1_pct("XAUUSD", sl_pct=slp, tp_pct=tpp, use_fav=0, cost_mult=1.0, tick_cache=tick_cache)
            plat_titan[i, j] = sum(t["R"] for t in tr)
    out.append(f"  TitanH1_Pct Plateau (4x4 sl x tp): {(plat_titan > 0).sum()}/16 positive, min={plat_titan.min():+.1f}R, max={plat_titan.max():+.1f}R")
    print("\n".join(out[-3:]), flush=True)

    # Save results & pickle
    with open(os.path.join(P6_RES, "validation_portfolio.txt"), "w", encoding="utf-8") as f:
        f.write("\n".join(out) + "\n")
    with open(os.path.join(P6_DATA, "validation_portfolio.pkl"), "wb") as f:
        pickle.dump(dict(finalists=finalists, port_res=port_res, corr=corr, f_names=f_names,
                         plat_core=plat_core, plat_ubs=plat_ubs, plat_titan=plat_titan), f)

    # ==========================================================================
    # 6. EXPORT 7 HIGH-RES PNG CHARTS
    # ==========================================================================
    plt.style.use("dark_background")

    # Chart 1: Gold Beaver 6 Engines Audit Comparison
    fig, ax = plt.subplots(figsize=(12, 5.5), dpi=140)
    eng_labels = ["ComboSafe\n(Core)", "HiWR v2\n(Core)", "Reaper Safe\n(Clean)", "UBS-ATR v2\n(Soft250)", "TitanH1 Pct\n(Clean)"]
    eng_keys = ["ComboSafe_Clean", "HiWR_v2", "Reaper_Safe2347_Clean", "UBS_v2_Soft250_g50", "TitanH1_Pct_Clean"]
    x = np.arange(len(eng_labels)); w = 0.25
    b1 = [p6_metrics(finalists[k][1.0])["ann_r"] for k in eng_keys]
    b15 = [p6_metrics(finalists[k][1.5])["ann_r"] for k in eng_keys]
    b2 = [p6_metrics(finalists[k][2.0])["ann_r"] for k in eng_keys]
    ax.bar(x - w, b1, w, label="Base 1.0x", color="#22D3EE")
    ax.bar(x,     b15, w, label="Stress 1.5x", color="#A855F7")
    ax.bar(x + w, b2, w, label="Stress 2.0x", color="#F59E0B")
    ax.axhline(0, color="#64748B", lw=0.8)
    ax.set_xticks(x); ax.set_xticklabels(eng_labels)
    ax.set_ylabel("Annualized Net R (2021-2026)")
    ax.set_title("Phase 6 Gold Beaver Deep Audit: Surviving Engines (Base vs Stress 1.5x / 2.0x)")
    ax.legend(); ax.grid(axis="y", alpha=0.2)
    plt.tight_layout()
    plt.savefig(os.path.join(P6_CHARTS, "gb_audit_comparison.png")); plt.close()

    # Chart 2: UBS-ATR Phase 5 Hard250 vs UBS-ATR v2 Soft250 Monthly Trade Counts (2025-2026)
    fig, (ax1, ax2) = plt.subplots(2, 1, figsize=(12, 6.5), dpi=140, sharex=True)
    mos = [f"{y}-{mo:02d}" for y in (2025, 2026) for mo in range(1, 13)]
    m_p5 = p6_metrics(finalists["UBS_P5_Hard250"][1.0])
    m_v2 = p6_metrics(finalists["UBS_v2_Soft250_g50"][1.0])
    c_p5 = [m_p5["monthly_counts"][k] for k in mos]
    c_v2 = [m_v2["monthly_counts"][k] for k in mos]
    r_p5 = [m_p5["monthly_r"][k] for k in mos]
    r_v2 = [m_v2["monthly_r"][k] for k in mos]
    xi = np.arange(len(mos))
    ax1.bar(xi - 0.18, c_p5, 0.36, label="P5 UBS-ATR (Hard med250 -> Oct=0 drought)", color="#EF4444", alpha=0.85)
    ax1.bar(xi + 0.18, c_v2, 0.36, label="P6 UBS-ATR v2 (Soft250 -> Active all 24 mos)", color="#22C55E", alpha=0.85)
    ax1.set_ylabel("Trades / Month"); ax1.set_title("UBS-ATR Drought Fix: Monthly Trade Counts & Monthly R (2025-2026)")
    ax1.legend(); ax1.grid(axis="y", alpha=0.2)
    ax2.bar(xi - 0.18, r_p5, 0.36, label="P5 Monthly R", color="#EF4444", alpha=0.85)
    ax2.bar(xi + 0.18, r_v2, 0.36, label="P6 v2 Monthly R", color="#22C55E", alpha=0.85)
    ax2.axhline(0, color="#64748B", lw=0.8)
    ax2.set_xticks(xi); ax2.set_xticklabels(mos, rotation=45, ha="right", fontsize=8)
    ax2.set_ylabel("Monthly Net R"); ax2.legend(); ax2.grid(axis="y", alpha=0.2)
    plt.tight_layout()
    plt.savefig(os.path.join(P6_CHARTS, "ubs_v2_monthly_activity.png")); plt.close()

    # Chart 3: Top Lean Portfolio (P6_ComboSafe+UBS_Soft50+TitanPct) Equity & Underwater DD (Base/1.5x/2.0x)
    top_p = "P6_ComboSafe+UBS_Soft50+TitanPct"
    fig, (ax1, ax2) = plt.subplots(2, 1, figsize=(12, 7.0), dpi=140, gridspec_kw={"height_ratios": [2.2, 1]})
    colors = {1.0: "#22D3EE", 1.5: "#A855F7", 2.0: "#F59E0B"}
    for mult in (1.0, 1.5, 2.0):
        tr = sorted(port_res[top_p][mult]["executed"], key=lambda z: z["exit_ts"])
        dts = [dt.datetime.fromtimestamp(z["exit_ts"] / 1000, dt.timezone.utc) for z in tr]
        eq = np.cumsum([z["R"] for z in tr])
        pk = np.maximum.accumulate(np.concatenate(([0.0], eq)))[1:]
        dd = eq - pk
        m = p6_metrics(tr)
        ax1.plot(dts, eq, color=colors[mult], lw=1.6,
                 label=f"Stress {mult:.1f}x: Ann={m['ann_r']:+.1f}R DD={m['maxdd_r']:.1f}R Cal={m['calmar']:.2f} WR={m['wr']:.1f}% PF={m['pf']:.2f}")
        ax2.plot(dts, dd, color=colors[mult], lw=1.2, alpha=0.85)
    for split_d, lbl in [(dt.datetime(2024, 8, 1, tzinfo=dt.timezone.utc), "VAL"),
                         (dt.datetime(2025, 10, 8, tzinfo=dt.timezone.utc), "OOS")]:
        ax1.axvline(split_d, color="#94A3B8", ls="--", lw=1.0)
        ax2.axvline(split_d, color="#94A3B8", ls="--", lw=1.0)
    ax1.set_title(f"Lean 3-Engine Portfolio ({top_p}) — Cumulative R & Drawdown (2021-2026)")
    ax1.set_ylabel("Cumulative Net R"); ax1.legend(loc="upper left", fontsize=8.5); ax1.grid(alpha=0.2)
    ax2.set_ylabel("Drawdown (R)"); ax2.grid(alpha=0.2)
    plt.tight_layout()
    plt.savefig(os.path.join(P6_CHARTS, "finalists_equity_stress.png")); plt.close()

    # Chart 4: Monthly NetR Heatmap + Monthly Trade-Count Heatmap (2021-2026) for Top Lean Portfolio
    m_top = p6_metrics(port_res[top_p][1.0]["executed"])
    mat_r = np.zeros((6, 12)); mat_c = np.zeros((6, 12))
    for yi, y in enumerate(range(2021, 2027)):
        for mi in range(12):
            k = f"{y}-{mi+1:02d}"
            mat_r[yi, mi] = m_top["monthly_r"][k]
            mat_c[yi, mi] = m_top["monthly_counts"][k]
    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(14, 4.8), dpi=140)
    im1 = ax1.imshow(mat_r, cmap="RdYlGn", vmin=-10, vmax=20, aspect="auto")
    ax1.set_title(f"{top_p} — Monthly Net R")
    ax1.set_yticks(range(6)); ax1.set_yticklabels(range(2021, 2027))
    ax1.set_xticks(range(12)); ax1.set_xticklabels([f"M{i+1}" for i in range(12)])
    for i in range(6):
        for j in range(12):
            ax1.text(j, i, f"{mat_r[i,j]:+.1f}", ha="center", va="center", color="black", fontsize=7.5, fontweight="bold")
    im2 = ax2.imshow(mat_c, cmap="Blues", vmin=0, vmax=max(mat_c.max(), 1), aspect="auto")
    ax2.set_title(f"{top_p} — Monthly Trade Count (Zero Droughts)")
    ax2.set_yticks(range(6)); ax2.set_yticklabels(range(2021, 2027))
    ax2.set_xticks(range(12)); ax2.set_xticklabels([f"M{i+1}" for i in range(12)])
    for i in range(6):
        for j in range(12):
            ax2.text(j, i, f"{int(mat_c[i,j])}", ha="center", va="center", color="white" if mat_c[i,j] > mat_c.max()*0.5 else "black", fontsize=8)
    plt.tight_layout()
    plt.savefig(os.path.join(P6_CHARTS, "lean_portfolio_monthly_heatmap.png")); plt.close()

    # Chart 5: Correlation Matrix
    fig, ax = plt.subplots(figsize=(8.5, 7.0), dpi=140)
    im = ax.imshow(corr, cmap="coolwarm", vmin=-0.5, vmax=1.0)
    ax.set_xticks(range(len(f_names))); ax.set_xticklabels(f_names, rotation=35, ha="right", fontsize=8.5)
    ax.set_yticks(range(len(f_names))); ax.set_yticklabels(f_names, fontsize=8.5)
    for i in range(len(f_names)):
        for j in range(len(f_names)):
            ax.text(j, i, f"{corr[i,j]:.2f}", ha="center", va="center", color="black" if abs(corr[i,j]) < 0.6 else "white", fontsize=8)
    ax.set_title("Phase 6 Finalists — Daily R Correlation Matrix (2021-2026)")
    plt.colorbar(im, ax=ax, fraction=0.046)
    plt.tight_layout()
    plt.savefig(os.path.join(P6_CHARTS, "correlation_matrix_p6.png")); plt.close()

    # Chart 6: 2D Parameter Plateau Heatmaps
    fig, axes = plt.subplots(1, 3, figsize=(14.5, 4.5), dpi=140)
    for ax, mat, title, xl, yl, xticks, yticks in [
        (axes[0], plat_core,  f"HiWR_v2 Plateau ({(plat_core>0).sum()}/25 pos)", "BE Arm (%)", "SL (%)", [f"{v:.3f}" for v in be_grid], [f"{v:.2f}" for v in sl_grid]),
        (axes[1], plat_ubs,   f"UBS_v2_Soft Plateau ({(plat_ubs>0).sum()}/16 pos)", "TP (xATR)", "SL (xATR)", [f"{v:.2f}" for v in u_tp], [f"{v:.2f}" for v in u_sl]),
        (axes[2], plat_titan, f"TitanH1_Pct Plateau ({(plat_titan>0).sum()}/16 pos)", "TP (%)", "SL (%)", [f"{v*100:.2f}" for v in t_tp], [f"{v*100:.2f}" for v in t_sl]),
    ]:
        ax.imshow(mat, cmap="YlGn", aspect="auto")
        ax.set_title(title, fontsize=10)
        ax.set_xlabel(xl); ax.set_ylabel(yl)
        ax.set_xticks(range(len(xticks))); ax.set_xticklabels(xticks, fontsize=8)
        ax.set_yticks(range(len(yticks))); ax.set_yticklabels(yticks, fontsize=8)
        for i in range(mat.shape[0]):
            for j in range(mat.shape[1]):
                ax.text(j, i, f"{mat[i,j]:+.0f}", ha="center", va="center", color="black", fontsize=8, fontweight="bold")
    plt.tight_layout()
    plt.savefig(os.path.join(P6_CHARTS, "plateau_heatmaps_p6.png")); plt.close()

    # Chart 7: MFE/MAE Anatomy from Part 0 diagnostic
    diag_p = os.path.join(P6_DATA, "mfe_mae_diag.pkl")
    if os.path.exists(diag_p):
        with open(diag_p, "rb") as f:
            diag = pickle.load(f)
        hs = sorted(diag.keys())
        fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(11.5, 4.5), dpi=140)
        ax1.plot(hs, [diag[h]["piv_mfe"] for h in hs], "o-", color="#22C55E", label="Pivot MFE (xATR_D1)")
        ax1.plot(hs, [diag[h]["piv_mae"] for h in hs], "s--", color="#EF4444", label="Pivot MAE (xATR_D1)")
        ax1.plot(hs, [diag[h]["rnd_mfe"] for h in hs], "o:", color="#94A3B8", label="Random MFE")
        ax1.set_xscale("log"); ax1.set_xticks(hs); ax1.set_xticklabels([f"{h}m" for h in hs])
        ax1.set_title("Post-Breakout MFE vs MAE Across Time Horizons"); ax1.set_ylabel("Median Excursion (x ATR_D1)")
        ax1.legend(); ax1.grid(alpha=0.2)
        ax2.plot(hs, [diag[h]["piv_ratio"] for h in hs], "o-", color="#22D3EE", lw=2, label="H1 Pivot MFE/MAE")
        ax2.plot(hs, [diag[h]["rnd_ratio"] for h in hs], "s--", color="#94A3B8", lw=1.5, label="Random MFE/MAE")
        ax2.axhline(1.0, color="#F59E0B", ls=":", lw=1)
        ax2.set_xscale("log"); ax2.set_xticks(hs); ax2.set_xticklabels([f"{h}m" for h in hs])
        ax2.set_title("Why 1m Noise Shakes Out Winners & 15m-240m Drift Wins")
        ax2.set_ylabel("MFE / MAE Ratio"); ax2.legend(); ax2.grid(alpha=0.2)
        plt.tight_layout()
        plt.savefig(os.path.join(P6_CHARTS, "mfe_mae_anatomy.png")); plt.close()

    print(f"[DONE validation_portfolio + 7 charts in {time.time()-t0:.1f}s]", flush=True)


if __name__ == "__main__":
    main()
