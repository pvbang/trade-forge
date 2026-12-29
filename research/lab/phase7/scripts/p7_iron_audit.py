"""Phase 7 Step 1: 100% Faithful Baseline Audit of IronEngine.mqh (2021-2026 Real Ticks).

Audits:
  1. Exact EA (ProbMult ON) vs Unweighted (1.0x flat) vs Exness 3-digit spread bug ($0.08)
  2. 2026 Exness parity vs MT5 v119_iron_d100_report.htm (116 trades, PF 2.14, L34/S82)
  3. Full 6-year anatomy (Yearly, Quarterly, Monthly, IS/VAL/OOS, Stitched WFO, Stress 1.5x/2.0x, Outlier/Bootstrap)
  4. Long vs Short per year & per MACD/SAR pass (diagnosing 2026 Long WR 23.5%)
  5. 2023 disaster forensic (regime metrics vs other years)
  6. MFE/MAE bucket anatomy & Aged Exit counterfactual (mode=1 vs mode=0)
  7. UTC Hour & Session breakdown (IS 2021-2024 vs OOS 2025-2026)
  8. Mechanical Lookahead Audit (Truncation <= 2024-06-30 & Future-Corruption > 2024-07-15)
"""
import os
import sys
import time
import pickle
import datetime as dt
from collections import Counter, defaultdict
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p7lib import (
    P7_RES, YEARS, YEAR_BOUNDS, DAY, HOUR,
    REASON_NAMES, IS_LO, IS_HI, OOS_LO, OOS_HI,
    load_year_ticks_contig, prep_iron_context, build_iron_v1_events,
    sim_iron_events, p6_metrics, fmt_p6, robust_stats, fmt_robust,
    segment_stats, stitched_summary, run_lookahead_audit,
    split_is_oos, brief_stats, fmt_is_oos_row,
)


def _pf(R):
    R = np.asarray(R, dtype=np.float64)
    if len(R) == 0:
        return 0.0
    gp = float(R[R > 0].sum())
    gl = float(-R[R <= 0].sum())
    return gp / gl if gl > 1e-12 else (99.0 if gp > 0 else 0.0)


def main():
    t0 = time.time()
    out = []
    def log(s=""):
        out.append(s)
        print(s, flush=True)

    log("=" * 100)
    log("PHASE 7 STEP 1: 100% FAITHFUL BASELINE AUDIT OF IronEngine.mqh (2021-2026 EXNESS REAL TICKS)")
    log("=" * 100)

    # Load ticks once
    tick_cache = {}
    for yr in YEARS:
        tk = load_year_ticks_contig("XAUUSD", yr)
        if tk is not None:
            tick_cache[("XAUUSD", yr)] = tk
    log(f"[Loaded XAUUSD 2021-2026 real ticks in {time.time() - t0:.1f}s]")

    ctx = prep_iron_context("XAUUSD")
    events_v1 = build_iron_v1_events(ctx, h4_filter=True, gap_guard=True, dir_mode="v1_3pass", trend_mode="h4_ema50_200")
    log(f"[Built {len(events_v1)} causal v1 schedule+direction+H4 candidate events across 2021-2026]")

    # ------------------------------------------------------------------
    # 1. Core Variants & Stress Tests
    # ------------------------------------------------------------------
    log("\n=== 1. BASELINE VARIANTS & STRESS TESTS (2021-2026) ===")
    tr_ea_1x = sim_iron_events(ctx, events_v1, "XAUUSD", cost_mult=1.0, use_prob_mult=True,
                               max_pos=3, allow_overlap=False, spread_cap_usd=0.80, tick_cache=tick_cache)
    tr_ea_15 = sim_iron_events(ctx, events_v1, "XAUUSD", cost_mult=1.5, use_prob_mult=True,
                               max_pos=3, allow_overlap=False, spread_cap_usd=0.80, tick_cache=tick_cache)
    tr_ea_20 = sim_iron_events(ctx, events_v1, "XAUUSD", cost_mult=2.0, use_prob_mult=True,
                               max_pos=3, allow_overlap=False, spread_cap_usd=0.80, tick_cache=tick_cache)

    tr_fl_1x = sim_iron_events(ctx, events_v1, "XAUUSD", cost_mult=1.0, use_prob_mult=False,
                               max_pos=3, allow_overlap=False, spread_cap_usd=0.80, tick_cache=tick_cache)
    tr_fl_15 = sim_iron_events(ctx, events_v1, "XAUUSD", cost_mult=1.5, use_prob_mult=False,
                               max_pos=3, allow_overlap=False, spread_cap_usd=0.80, tick_cache=tick_cache)
    tr_fl_20 = sim_iron_events(ctx, events_v1, "XAUUSD", cost_mult=2.0, use_prob_mult=False,
                               max_pos=3, allow_overlap=False, spread_cap_usd=0.80, tick_cache=tick_cache)

    tr_ex3d = sim_iron_events(ctx, events_v1, "XAUUSD", cost_mult=1.0, use_prob_mult=True,
                              max_pos=3, allow_overlap=False, spread_cap_usd=0.08, tick_cache=tick_cache)

    tr_no_aged = sim_iron_events(ctx, events_v1, "XAUUSD", cost_mult=1.0, use_prob_mult=False,
                                 max_pos=3, allow_overlap=False, spread_cap_usd=0.80,
                                 aged_mode=0, tick_cache=tick_cache)

    for nm, tr in [
        ("Iron_v1_ExactEA (ProbMult ON)", tr_ea_1x),
        ("Iron_v1_ExactEA_Stress1.5x", tr_ea_15),
        ("Iron_v1_ExactEA_Stress2.0x", tr_ea_20),
        ("Iron_v1_Flat1x (ProbMult OFF)", tr_fl_1x),
        ("Iron_v1_Flat1x_Stress1.5x", tr_fl_15),
        ("Iron_v1_Flat1x_Stress2.0x", tr_fl_20),
        ("Iron_v1_Exness3dBug (sp<=0.08)", tr_ex3d),
        ("Iron_v1_Flat1x_NoAged", tr_no_aged),
    ]:
        log("  " + fmt_p6(nm, tr, "XAUUSD"))

    log("\n  IS/OOS & Robust Summary:")
    for nm, tr in [("ExactEA (ProbMult ON)", tr_ea_1x), ("Flat1x (ProbMult OFF)", tr_fl_1x)]:
        log("  " + fmt_is_oos_row(nm, tr))
        log("  " + fmt_robust(nm, tr, capped=False))
        log("  " + stitched_summary(nm, tr))
        segs = segment_stats(tr)
        log(f"    SPLIT_MS: IS={segs['IS']['net']:+.1f}R(PF={segs['IS']['pf']:.2f},n={segs['IS']['n']}) | "
            f"VAL={segs['VAL']['net']:+.1f}R(PF={segs['VAL']['pf']:.2f},n={segs['VAL']['n']}) | "
            f"OOS={segs['OOS']['net']:+.1f}R(PF={segs['OOS']['pf']:.2f},n={segs['OOS']['n']})")

    # ------------------------------------------------------------------
    # 2. 2026 Parity vs MT5 v119_iron_d100_report.htm
    # ------------------------------------------------------------------
    log("\n=== 2. 2026 PARITY CHECK VS MT5 v119_iron_d100 (116t, PF 2.14, WR 37.1%, L34/23.5%, S82/42.7%) ===")
    y26_lo, y26_hi = YEAR_BOUNDS[2026]
    for label, tr_all in [("ExactEA (ProbMult ON)", tr_ea_1x), ("Flat1x (ProbMult OFF)", tr_fl_1x)]:
        tr26 = [t for t in tr_all if y26_lo <= t["entry_ts"] < y26_hi]
        s26 = brief_stats(tr26)
        L26 = [t for t in tr26 if t["side"] > 0]
        S26 = [t for t in tr26 if t["side"] < 0]
        l_wr = 100.0 * sum(1 for t in L26 if t["R"] > 0) / max(len(L26), 1)
        s_wr = 100.0 * sum(1 for t in S26 if t["R"] > 0) / max(len(S26), 1)
        rcnt = Counter(REASON_NAMES[t["reason"]] for t in tr26)
        pm_cnt = Counter(t["prob_mult"] for t in tr26)
        log(f"  2026 {label}: n={s26['n']} WR={s26['wr']:.1f}% PF={s26['pf']:.2f} Net={s26['net']:+.1f}R "
            f"DD={s26['dd']:.1f}R CL={s26['cl']} RR={s26['rr']:.2f}x Hold={s26['hold_h']:.1f}h")
        log(f"    Long={len(L26)} (WR={l_wr:.1f}%, Net={sum(t['R'] for t in L26):+.1f}R) | "
            f"Short={len(S26)} (WR={s_wr:.1f}%, Net={sum(t['R'] for t in S26):+.1f}R)")
        log(f"    Exits={dict(rcnt)} | ProbMult dist={dict(pm_cnt)}")

    # ------------------------------------------------------------------
    # 3. Yearly, Quarterly & Monthly Breakdown (Flat 1.0x AND Exact EA)
    # ------------------------------------------------------------------
    log("\n=== 3. YEARLY & QUARTERLY BREAKDOWN (Flat 1.0x vs Exact EA) ===")
    log("  Year | Flat_n  Flat_WR Flat_PF  Flat_NetR Flat_DD Flat_CL | EA_PF  EA_NetR  EA_DD | L_n(WR%/Net)       S_n(WR%/Net)")
    for y in YEARS:
        ylo, yhi = YEAR_BOUNDS[y]
        tf = [t for t in tr_fl_1x if ylo <= t["entry_ts"] < yhi]
        te = [t for t in tr_ea_1x if ylo <= t["entry_ts"] < yhi]
        sf = brief_stats(tf); se = brief_stats(te)
        L = [t for t in tf if t["side"] > 0]; S = [t for t in tf if t["side"] < 0]
        lw = 100.0 * sum(1 for t in L if t["R"] > 0) / max(len(L), 1)
        sw = 100.0 * sum(1 for t in S if t["R"] > 0) / max(len(S), 1)
        ln = sum(t["R"] for t in L); sn = sum(t["R"] for t in S)
        log(f"  {y} | {sf['n']:6d}  {sf['wr']:5.1f}%  {sf['pf']:6.2f}  {sf['net']:+8.1f}R {sf['dd']:6.1f}R {sf['cl']:6d} | "
            f"{se['pf']:5.2f} {se['net']:+7.1f}R {se['dd']:5.1f}R | "
            f"{len(L):3d}({lw:4.1f}%/{ln:+6.1f}R)  {len(S):3d}({sw:4.1f}%/{sn:+6.1f}R)")

    # Quarterly table (Flat 1.0x)
    q_r = defaultdict(list)
    for t in tr_fl_1x:
        d = dt.datetime.fromtimestamp(t["entry_ts"] / 1000, dt.timezone.utc)
        q_r[f"{d.year}Q{(d.month - 1)//3 + 1}"].append(t["R"])
    log("\n  Quarterly Net R (Flat 1.0x):")
    q_pos = 0
    for y in YEARS:
        row = []
        for q in range(1, 5):
            k = f"{y}Q{q}"
            vals = q_r[k]
            s = sum(vals)
            if s > 0:
                q_pos += 1
            row.append(f"{k}:{s:+5.1f}({len(vals):2d})")
        log("    " + "  ".join(row))
    log(f"  Positive Quarters: {q_pos}/24 ({100*q_pos/24:.1f}%)")

    # ------------------------------------------------------------------
    # 4. Long vs Short & Pass-0/1/2 Forensic (Flat 1.0x)
    # ------------------------------------------------------------------
    log("\n=== 4. LONG vs SHORT & MACD/SAR PASS FORENSIC (Flat 1.0x, 2021-2026) ===")
    for p_id, pname in [(0, "Pass0 (MACD+SAR agree)"), (1, "Pass1 (MACD only)"), (2, "Pass2 (SAR fallback)")]:
        sub = [t for t in tr_fl_1x if t["pass_used"] == p_id]
        sb = brief_stats(sub)
        sub_is, sub_oos = split_is_oos(sub)
        log(f"  {pname:25s}: n={sb['n']:3d} WR={sb['wr']:4.1f}% PF={sb['pf']:4.2f} Net={sb['net']:+6.1f}R "
            f"| IS={sum(t['R'] for t in sub_is):+6.1f}R(n={len(sub_is)}) OOS={sum(t['R'] for t in sub_oos):+6.1f}R(n={len(sub_oos)})")

    # 2026 Monthly Long vs Short detail
    log("\n  2026 Monthly Long vs Short (Flat 1.0x):")
    for mo in range(1, 13):
        sub = [t for t in tr_fl_1x if dt.datetime.fromtimestamp(t["entry_ts"]/1000, dt.timezone.utc).year == 2026
               and dt.datetime.fromtimestamp(t["entry_ts"]/1000, dt.timezone.utc).month == mo]
        L = [t for t in sub if t["side"] > 0]; S = [t for t in sub if t["side"] < 0]
        lw = 100.0 * sum(1 for t in L if t["R"] > 0) / max(len(L), 1)
        sw = 100.0 * sum(1 for t in S if t["R"] > 0) / max(len(S), 1)
        log(f"    2026-{mo:02d}: n={len(sub):2d} Net={sum(t['R'] for t in sub):+6.1f}R | "
            f"L={len(L):2d}({lw:4.0f}%/{sum(t['R'] for t in L):+5.1f}R) "
            f"S={len(S):2d}({sw:4.0f}%/{sum(t['R'] for t in S):+5.1f}R)")

    # ------------------------------------------------------------------
    # 5. 2023 Disaster Forensic (Regime Comparison Across Years)
    # ------------------------------------------------------------------
    log("\n=== 5. 2023 DISASTER FORENSIC (H4 REGIME METRICS ACROSS 2021-2026) ===")
    h4_ts = ctx["h4"]["ts"]
    e50 = ctx["ema50_h4"]; e200 = ctx["ema200_h4"]
    atr4 = ctx["atr4h_w"]; adx4 = ctx["adx_h4"]; er4 = ctx["er_h4_20"]
    log("  Year | H4_Flips  Med|E50-E200|/ATR4  Med_ADX4  Med_ER4(20)  Med_ATR4% | Iron_Flat_NetR  PF")
    for y in YEARS:
        ylo, yhi = YEAR_BOUNDS[y]
        m = (h4_ts >= ylo) & (h4_ts < yhi)
        s_dir = np.where(e50[m] > e200[m], 1, -1)
        flips = int(np.sum(np.diff(s_dir) != 0))
        sep = np.abs(e50[m] - e200[m]) / np.maximum(atr4[m], 1e-9)
        sep = sep[np.isfinite(sep)]
        ax = adx4[m]; ax = ax[np.isfinite(ax)]
        er = er4[m]; er = er[np.isfinite(er)]
        ap = 100.0 * atr4[m] / np.maximum(ctx["h4"]["c"][m], 1e-9); ap = ap[np.isfinite(ap)]
        tf = [t for t in tr_fl_1x if ylo <= t["entry_ts"] < yhi]
        sf = brief_stats(tf)
        log(f"  {y} | {flips:8d}  {np.median(sep):18.2f}  {np.median(ax):8.1f}  {np.median(er):11.3f}  {np.median(ap):8.3f}% | "
            f"{sf['net']:+13.1f}R  {sf['pf']:4.2f}")

    # ------------------------------------------------------------------
    # 6. MFE / MAE Anatomy & Aged Exit Counterfactual (Flat 1.0x)
    # ------------------------------------------------------------------
    log("\n=== 6. MFE / MAE BUCKET ANATOMY & AGED EXIT COUNTERFACTUAL (Flat 1.0x) ===")
    mfe = np.array([t["mfe_r"] for t in tr_fl_1x])
    mae = np.array([t["mae_r"] for t in tr_fl_1x])
    R = np.array([t["R"] for t in tr_fl_1x])
    rsn = np.array([t["reason"] for t in tr_fl_1x])
    n_tot = len(tr_fl_1x)
    log(f"  Total trades={n_tot}, Exit reasons: {dict(Counter(REASON_NAMES[int(x)] for x in rsn))}")
    for thr in (0.5, 1.0, 1.5, 2.0, 2.5, 3.0, 3.5, 4.0):
        hit = mfe >= thr
        cnt = int(hit.sum())
        lost = int((hit & (R <= -0.5)).sum())
        be_out = int((hit & (R > -0.5) & (R <= 0.2)).sum())
        won = int((hit & (R > 0.2)).sum())
        log(f"  MFE >= {thr:3.1f}R: {cnt:4d} ({100*cnt/n_tot:5.1f}%) | ended Loss(<-0.5R)={lost:3d} ({100*lost/max(cnt,1):4.1f}%) "
            f"| BE/Flat={be_out:3d} | Win(>0.2R)={won:3d} ({100*won/max(cnt,1):4.1f}%) | AvgR={R[hit].mean() if cnt else 0:+.2f}")
    # Specific question: reached +1.0R..+1.99R (never hit BE +2R) then reversed to SL
    rev_1_2 = (mfe >= 1.0) & (mfe < 2.0) & (R <= -0.5)
    rev_15_2 = (mfe >= 1.5) & (mfe < 2.0) & (R <= -0.5)
    log(f"  Reached +1.0R..+1.99R then reversed to full SL: {rev_1_2.sum()} trades ({100*rev_1_2.sum()/n_tot:.1f}% of all trades, costing {R[rev_1_2].sum():+.1f}R)")
    log(f"  Reached +1.5R..+1.99R then reversed to full SL: {rev_15_2.sum()} trades ({100*rev_15_2.sum()/n_tot:.1f}% of all trades, costing {R[rev_15_2].sum():+.1f}R)")

    # Aged exit counterfactual
    aged_tr = [t for t in tr_fl_1x if t["reason"] == 5]
    no_aged_map = {t["entry_ts"]: t for t in tr_no_aged}
    cf_diffs = []
    for t in aged_tr:
        cf = no_aged_map.get(t["entry_ts"])
        if cf is not None:
            cf_diffs.append((t["R"], cf["R"], REASON_NAMES[cf["reason"]]))
    log(f"\n  Aged Exit (>12h, profit, >75% adverse): triggered {len(aged_tr)} times across 6 years")
    if cf_diffs:
        sum_aged = sum(x[0] for x in cf_diffs)
        sum_cf = sum(x[1] for x in cf_diffs)
        saved = sum(1 for x in cf_diffs if x[0] > x[1])
        cut_win = sum(1 for x in cf_diffs if x[1] > x[0])
        log(f"    Aged actual NetR={sum_aged:+.2f}R (avg={sum_aged/len(cf_diffs):+.2f}R) vs Counterfactual(NoAged)={sum_cf:+.2f}R "
            f"| Net impact={sum_aged - sum_cf:+.2f}R | Saved={saved}, CutWinners={cut_win}")
    log(f"    Overall 6-yr Flat1x: Aged ON={sum(t['R'] for t in tr_fl_1x):+.1f}R vs Aged OFF={sum(t['R'] for t in tr_no_aged):+.1f}R")

    # ------------------------------------------------------------------
    # 7. UTC Hour & Session Breakdown (IS vs OOS vs ALL)
    # ------------------------------------------------------------------
    log("\n=== 7. UTC HOUR & SESSION BREAKDOWN (Flat 1.0x) ===")
    sessions = [
        ("Asia (00-06 UTC)", set(range(0, 7))),
        ("London (07-11 UTC)", set(range(7, 12))),
        ("Overlap (12-16 UTC)", set(range(12, 17))),
        ("NY_PM (17-20 UTC)", set(range(17, 21))),
        ("Rollover (21-23 UTC)", set(range(21, 24))),
    ]
    for sname, hrs in sessions:
        sub = [t for t in tr_fl_1x if t["utc_hour"] in hrs]
        s_is, s_oos = split_is_oos(sub)
        ba = brief_stats(sub); bi = brief_stats(s_is); bo = brief_stats(s_oos)
        log(f"  {sname:22s}: ALL n={ba['n']:3d} WR={ba['wr']:4.1f}% PF={ba['pf']:4.2f} Net={ba['net']:+6.1f}R | "
            f"IS(21-24) n={bi['n']:3d} PF={bi['pf']:4.2f} Net={bi['net']:+6.1f}R | "
            f"OOS(25-26) n={bo['n']:2d} PF={bo['pf']:4.2f} Net={bo['net']:+6.1f}R")

    log("\n  Hourly (UTC 00..23) Flat 1.0x:")
    for h in range(24):
        sub = [t for t in tr_fl_1x if t["utc_hour"] == h]
        s_is, s_oos = split_is_oos(sub)
        ba = brief_stats(sub)
        log(f"    H{h:02d}: n={ba['n']:2d} WR={ba['wr']:4.1f}% PF={ba['pf']:4.2f} Net={ba['net']:+6.1f}R "
            f"(IS={sum(t['R'] for t in s_is):+5.1f}R, OOS={sum(t['R'] for t in s_oos):+5.1f}R)")

    # ------------------------------------------------------------------
    # 8. Mechanical Lookahead Audit on p7_iron_audit.py
    # ------------------------------------------------------------------
    log("\n=== 8. MECHANICAL LOOKAHEAD AUDIT (TRUNCATION <= 2024-06-30 & CORRUPTION > 2024-07-15) ===")
    def _la_sim(mode, cutoff_ms):
        corrupt_ms = cutoff_ms + 15 * DAY
        if mode == "truncate":
            c_loc = prep_iron_context("XAUUSD", truncate_ms=cutoff_ms)
            ev_loc = build_iron_v1_events(c_loc)
            return sim_iron_events(c_loc, ev_loc, "XAUUSD", years=(2021, 2022, 2023, 2024),
                                   use_prob_mult=False, tick_cache=tick_cache, truncate_ms=cutoff_ms)
        elif mode == "corrupt":
            c_loc = prep_iron_context("XAUUSD", corrupt_after_ms=corrupt_ms)
            ev_loc = build_iron_v1_events(c_loc)
            return sim_iron_events(c_loc, ev_loc, "XAUUSD", years=(2021, 2022, 2023, 2024),
                                   use_prob_mult=False, tick_cache=tick_cache, corrupt_after_ms=corrupt_ms)
        else:
            return sim_iron_events(ctx, events_v1, "XAUUSD", years=(2021, 2022, 2023, 2024),
                                   use_prob_mult=False, tick_cache=tick_cache)

    la = run_lookahead_audit(_la_sim)
    log(f"  Iron_v1_Simulator: TRUNCATION={'PASS' if la['trunc_pass'] else 'FAIL'} "
        f"CORRUPTION={'PASS' if la['corrupt_pass'] else 'FAIL'} "
        f"(checked={la['n_checked']} trades < 2024-06-01, trunc={la['n_trunc']}, corr={la['n_corrupt']})")

    # Save report & pickle
    txt_p = os.path.join(P7_RES, "p7_step1_audit.txt")
    with open(txt_p, "w", encoding="utf-8") as f:
        f.write("\n".join(out) + "\n")
    pkl_p = os.path.join(P7_RES, "p7_step1_audit.pkl")
    with open(pkl_p, "wb") as f:
        pickle.dump(dict(
            tr_ea_1x=tr_ea_1x, tr_ea_15=tr_ea_15, tr_ea_20=tr_ea_20,
            tr_fl_1x=tr_fl_1x, tr_fl_15=tr_fl_15, tr_fl_20=tr_fl_20,
            tr_no_aged=tr_no_aged, la=la,
        ), f)
    log(f"\n[DONE Step 1 in {time.time() - t0:.1f}s -> {txt_p}]")


if __name__ == "__main__":
    main()
