"""Phase 7 Step 2: Systematic Ablation Study & Placebo Tests for Iron Stops.

Evaluates strictly on IS (2021-2024) vs OOS (2025-2026) + Stitched WFO (Unweighted 1.0x R):
  Group A: Hash Schedule Key Question
    - A0: Hash baseline
    - A1: Event-Driven (fresh pass0 / 3-pass alignment with cooldown 4h/8h/12h/24h, max 2/day)
    - A2: Fixed Real-Liquidity UTC Sessions (07:00, 08:00, 12:30, 13:00, 13:30, 14:00, 15:00, 16:00, 08+13:30, 07+12:30+15)
    - A3: 100-trial Random Daily Minute Placebo (exact max_pos=3 replay)
    - A4: 1000-trial Direction-Flip Monte Carlo Placebo (H4=OFF and H4=ON)
  Group B: Signal & Trend Filter Ablation
    - B1..B5: NoSAR, NoMACD, Pass0_Strict, PureH4_Always (no MACD/SAR!), MACD_Cross
    - C0..C7: NoH4, H4_EMA50_200, H4_EMA20_50, H1_EMA50_200, D1_EMA20_50, H4_Close_EMA100, H4_Close_EMA200, Dual_H4_D1
  Group C: Exit & Sizing Ablation
    - D0..D4: RawBracket -> +BE2R -> +Trail3.5R -> +AgedExit -> +ProbMult
"""
import os
import sys
import time
import pickle
import datetime as dt
import numpy as np
from numba import njit

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p7lib import (
    P7_RES, YEARS, YEAR_BOUNDS, DAY, HOUR, IS_LO, IS_HI, OOS_LO, OOS_HI,
    COST, _dst_table, load_year_ticks_contig, prep_iron_context,
    build_iron_v1_events, sim_iron_events, split_is_oos, brief_stats,
    fmt_is_oos_row, stitched_summary,
)


@njit(cache=True)
def _sim_independent_batch(
    ts, bid, ask, m5_ts, m5_h, m5_l,
    ev_ts, ev_side, ev_sl, ev_tp, ev_atr15,
    spread_cap_usd, use_be, be_r, use_trail, trail_start_r, trail_mult, lock_r, remove_tp,
    slip_entry, slip_exit, comm_rt, swap_night, triple_swap, dst,
):
    """Fast tick-exact single-trade simulator for independent events (used for 100x placebo & 1000x MC)."""
    nev = len(ev_ts)
    nt = len(ts)
    nm5 = len(m5_ts)
    ndst = len(dst)
    # out: valid(0/1), entry_ts, exit_ts, entry_px, R
    out = np.zeros((nev, 5), dtype=np.float64)
    if nt == 0 or nev == 0:
        return out
    for k in range(nev):
        ets = ev_ts[k]
        i0 = np.searchsorted(ts, ets, side="left")
        if i0 >= nt or (ts[i0] - ets) > 60_000:
            continue
        b0 = float(bid[i0]); a0 = float(ask[i0])
        if spread_cap_usd > 0.0 and (a0 - b0) > spread_cap_usd:
            continue
        sd = int(ev_side[k])
        entry = (a0 + slip_entry) if sd > 0 else (b0 - slip_entry)
        sl = ev_sl[k]; tp = ev_tp[k]
        risk = (entry - sl) if sd > 0 else (sl - entry)
        if risk <= 0.0:
            continue
        cur_sl = sl; cur_tp = tp
        atv = ev_atr15[k]
        mfe_m5 = entry
        be_done = False; tr_act = False; tp_clr = (tp <= 0.0)
        nights = 0
        t0 = ts[i0]
        sw_d = int(t0 // 86400000)
        h_sw = 21 if (sw_d >= 0 and sw_d < ndst and dst[sw_d] > 0) else 22
        nr = sw_d * 86400000 + h_sw * 3600000
        if nr <= t0:
            sw_d += 1
            h_sw = 21 if (sw_d >= 0 and sw_d < ndst and dst[sw_d] > 0) else 22
            nr = sw_d * 86400000 + h_sw * 3600000
        j_m5 = np.searchsorted(m5_ts, t0, side="right")
        ex_t = ts[nt - 1]
        ex_px = (float(bid[nt - 1]) - slip_exit) if sd > 0 else (float(ask[nt - 1]) + slip_exit)
        for i in range(i0, nt):
            t = ts[i]; b = float(bid[i]); a = float(ask[i])
            if j_m5 < nm5 and t >= m5_ts[j_m5]:
                while j_m5 < nm5 and t >= m5_ts[j_m5]:
                    j_m5 += 1
                pm = j_m5 - 2
                if pm >= 0 and m5_ts[pm] >= t0 - 1000:
                    fav = m5_h[pm] if sd > 0 else m5_l[pm]
                    if sd > 0:
                        if fav > mfe_m5: mfe_m5 = fav
                    else:
                        if fav < mfe_m5: mfe_m5 = fav
                    if use_be and not be_done:
                        if (fav >= entry + be_r * risk) if sd > 0 else (fav <= entry - be_r * risk):
                            cand = entry
                            if (cand > cur_sl + 1e-9 and cand <= b - 1e-9) if sd > 0 else (cand < cur_sl - 1e-9 and cand >= a + 1e-9):
                                cur_sl = cand; be_done = True
                    if use_trail:
                        if not tr_act:
                            if (fav >= entry + trail_start_r * risk) if sd > 0 else (fav <= entry - trail_start_r * risk):
                                tr_act = True
                        if tr_act and atv > 0.0:
                            dist = trail_mult * atv
                            cand = (mfe_m5 - dist) if sd > 0 else (mfe_m5 + dist)
                            if lock_r > 0.0:
                                flr = entry + sd * lock_r * risk
                                if sd > 0 and flr > cand: cand = flr
                                if sd < 0 and flr < cand: cand = flr
                            if (cand > cur_sl + 0.01 * atv) if sd > 0 else (cand < cur_sl - 0.01 * atv):
                                if (cand <= b - 1e-9) if sd > 0 else (cand >= a + 1e-9):
                                    cur_sl = cand
                                else:
                                    ex_t = t; ex_px = (b - slip_exit) if sd > 0 else (a + slip_exit)
                                    break
                            if remove_tp and not tp_clr and cur_tp > 0.0:
                                cur_tp = 0.0; tp_clr = True
            while t >= nr:
                if triple_swap > 0.5 and ((sw_d + 3) % 7) == 2:
                    nights += 3
                else:
                    nights += 1
                sw_d += 1
                h_sw = 21 if (sw_d >= 0 and sw_d < ndst and dst[sw_d] > 0) else 22
                nr = sw_d * 86400000 + h_sw * 3600000
            if (b <= cur_sl) if sd > 0 else (a >= cur_sl):
                ex_t = t; ex_px = (cur_sl - slip_exit) if sd > 0 else (cur_sl + slip_exit)
                break
            if cur_tp > 0.0 and ((b >= cur_tp) if sd > 0 else (a <= cur_tp)):
                ex_t = t; ex_px = cur_tp
                break
        pnl = (ex_px - entry) * sd - comm_rt - swap_night * nights
        out[k, 0] = 1.0; out[k, 1] = t0; out[k, 2] = ex_t; out[k, 3] = entry; out[k, 4] = pnl / risk
    return out


def sim_independent_multiyear(ctx, events, tick_cache, symbol="XAUUSD"):
    """Simulate independent single-trade outcomes for fast placebo/MC checks."""
    c = dict(COST[symbol]); dst = _dst_table()
    m5_ts = np.ascontiguousarray(ctx["m5"]["ts"], dtype=np.int64)
    m5_h = np.ascontiguousarray(ctx["m5"]["h"], dtype=np.float64)
    m5_l = np.ascontiguousarray(ctx["m5"]["l"], dtype=np.float64)
    ev_ts = np.array([e["entry_ts"] for e in events], dtype=np.int64)
    ev_side = np.array([e["side"] for e in events], dtype=np.int8)
    ev_sl = np.array([e["sl"] for e in events], dtype=np.float64)
    ev_tp = np.array([e["tp"] for e in events], dtype=np.float64)
    ev_atr15 = np.array([e["atr15"] for e in events], dtype=np.float64)

    res = {}  # entry_ts -> (entry_ts, exit_ts, entry_px, side, R)
    for yr in YEARS:
        ts, bid, ask = tick_cache[(symbol, yr)]
        ylo, yhi = YEAR_BOUNDS[yr]
        # Append 10 days of next year if available so Dec trades finish cleanly
        if yr < 2026 and (symbol, yr + 1) in tick_cache:
            ts2, b2, a2 = tick_cache[(symbol, yr + 1)]
            cut = np.searchsorted(ts2, YEAR_BOUNDS[yr + 1][0] + 10 * DAY, side="right")
            ts_c = np.ascontiguousarray(np.concatenate([ts, ts2[:cut]]))
            b_c = np.ascontiguousarray(np.concatenate([bid, b2[:cut]]))
            a_c = np.ascontiguousarray(np.concatenate([ask, a2[:cut]]))
        else:
            ts_c, b_c, a_c = ts, bid, ask
        m = (ev_ts >= ylo) & (ev_ts < yhi)
        idx = np.flatnonzero(m)
        if len(idx) == 0:
            continue
        arr = _sim_independent_batch(
            ts_c, b_c, a_c, m5_ts, m5_h, m5_l,
            ev_ts[idx], ev_side[idx], ev_sl[idx], ev_tp[idx], ev_atr15[idx],
            0.80, True, 2.0, True, 3.5, 0.8, 1.5, True,
            c["slip_entry"], c["slip_exit"], c["comm_round_turn"], c["swap_night"],
            float(c.get("triple_swap", 1)), dst,
        )
        for p, k in enumerate(idx):
            if arr[p, 0] > 0.5:
                res[int(ev_ts[k])] = (int(arr[p, 1]), int(arr[p, 2]), float(arr[p, 3]), int(ev_side[k]), float(arr[p, 4]))
    return res


def filter_cooldown(events, cd_hours, max_per_day=2, fresh_only=False):
    """Apply causal cooldown & daily cap (and optional fresh-transition filter)."""
    out = []
    last_ts = -10**18
    day_cnt = {}
    prev_j = -999
    prev_side = 0
    for e in events:
        j = e["j30"]; sd = e["side"]; t = e["entry_ts"]
        is_fresh = (j != prev_j + 1) or (sd != prev_side)
        prev_j = j; prev_side = sd
        if fresh_only and not is_fresh:
            continue
        if (t - last_ts) < int(cd_hours * HOUR):
            continue
        dk = t // DAY
        if day_cnt.get(dk, 0) >= max_per_day:
            continue
        out.append(e)
        last_ts = t
        day_cnt[dk] = day_cnt.get(dk, 0) + 1
    return out


def main():
    t0 = time.time()
    out = []
    def log(s=""):
        out.append(s)
        print(s, flush=True)

    log("=" * 115)
    log("PHASE 7 STEP 2: SYSTEMATIC ABLATION STUDY & PLACEBO TESTS (UNWEIGHTED 1.0x R, IS 2021-2024 vs OOS 2025-2026)")
    log("=" * 115)

    tick_cache = {("XAUUSD", yr): load_year_ticks_contig("XAUUSD", yr) for yr in YEARS}
    ctx = prep_iron_context("XAUUSD")

    def run_cfg(name, events, **sim_kw):
        kw = dict(cost_mult=1.0, use_prob_mult=False, max_pos=3, allow_overlap=False,
                  spread_cap_usd=0.80, tick_cache=tick_cache)
        kw.update(sim_kw)
        tr = sim_iron_events(ctx, events, "XAUUSD", **kw)
        line = fmt_is_oos_row(name, tr)
        log("  " + line)
        return tr

    # ------------------------------------------------------------------
    # GROUP A: HASH SCHEDULE vs EVENT-DRIVEN vs FIXED SESSIONS vs PLACEBO
    # ------------------------------------------------------------------
    log("\n=== GROUP A: SCHEDULE / TIMING ABLATION (HASH vs EVENT-DRIVEN vs FIXED SESSIONS) ===")
    ev_hash = build_iron_v1_events(ctx, schedule_mode="hash")
    tr_a0 = run_cfg("A0_Hash_Baseline", ev_hash)

    ev_all_3p = build_iron_v1_events(ctx, schedule_mode="all_m30", dir_mode="v1_3pass")
    ev_all_p0 = build_iron_v1_events(ctx, schedule_mode="all_m30", dir_mode="pass0_strict")

    for cd in (4, 8, 12, 24):
        run_cfg(f"A1_Event_Pass0_Fresh_CD{cd}h", filter_cooldown(ev_all_p0, cd, max_per_day=2, fresh_only=True))
    for cd in (8, 12, 24):
        run_cfg(f"A1_Event_3Pass_CD{cd}h", filter_cooldown(ev_all_3p, cd, max_per_day=2, fresh_only=False))

    fixed_sets = [
        ("A2_Fixed_0700_UTC (London)",   {420}),
        ("A2_Fixed_0800_UTC (London+1)", {480}),
        ("A2_Fixed_1230_UTC (NY_Pre)",   {750}),
        ("A2_Fixed_1300_UTC (Overlap)",  {780}),
        ("A2_Fixed_1330_UTC (NY_Open)",  {810}),
        ("A2_Fixed_1400_UTC (NY+30)",    {840}),
        ("A2_Fixed_1500_UTC (LonFix)",   {900}),
        ("A2_Fixed_1600_UTC (LonCls)",   {960}),
        ("A2_Fixed_0800+1330_UTC",       {480, 810}),
        ("A2_Fixed_0700+1230+1500_UTC",  {420, 750, 900}),
    ]
    for nm, fset in fixed_sets:
        ev_f = build_iron_v1_events(ctx, schedule_mode="fixed", fixed_minutes=fset)
        run_cfg(nm, ev_f)

    # A3: 100-trial Random Daily Minute Placebo (using exact pre-simulated M30 outcomes + max_pos=3 replay)
    log("\n=== A3: 100-TRIAL RANDOM DAILY MINUTE PLACEBO (same H4 + MACD/SAR + SL/TP/BE/Trail, random M30/day) ===")
    t_p = time.time()
    all_res = sim_independent_multiyear(ctx, ev_all_3p, tick_cache, "XAUUSD")
    # Group valid M30 timestamps by UTC date
    by_day = {}
    for e in ev_all_3p:
        ets = e["entry_ts"]
        if ets not in all_res:
            continue
        d = dt.datetime.fromtimestamp(ets / 1000, dt.timezone.utc)
        dk = (d.year, d.month, d.day)
        by_day.setdefault(dk, []).append((int((ets % DAY) // 60000), ets))
    # Map each UTC date -> list of 48 possible M30 minutes; pick 1 random minute/day
    all_days = sorted(by_day.keys())
    rng = np.random.default_rng(42)
    rand_nets_all, rand_nets_is, rand_nets_oos, rand_pfs_all = [], [], [], []
    for trial in range(100):
        # For each calendar day, choose 1 random M30 minute in {0, 30, ..., 1410}
        chosen = []
        for dk in all_days:
            rm = int(rng.integers(0, 48)) * 30
            for m_min, ets in by_day[dk]:
                if m_min == rm:
                    chosen.append(all_res[ets])
                    break
        # Replay exact max_pos=3
        chosen.sort(key=lambda x: x[0])
        open_exits = []
        Rs_all, Rs_is, Rs_oos = [], [], []
        for (et, xt, epx, sd, rval) in chosen:
            open_exits = [x for x in open_exits if x > et]
            if len(open_exits) >= 3:
                continue
            open_exits.append(xt)
            Rs_all.append(rval)
            if IS_LO <= et < IS_HI:
                Rs_is.append(rval)
            elif OOS_LO <= et < OOS_HI:
                Rs_oos.append(rval)
        Ra = np.array(Rs_all)
        rand_nets_all.append(float(Ra.sum()))
        rand_nets_is.append(float(sum(Rs_is)))
        rand_nets_oos.append(float(sum(Rs_oos)))
        gp = float(Ra[Ra > 0].sum()); gl = float(-Ra[Ra <= 0].sum())
        rand_pfs_all.append(gp / gl if gl > 1e-12 else 0.0)

    a0_is, a0_oos = split_is_oos(tr_a0)
    a0_net_all = sum(t["R"] for t in tr_a0)
    a0_net_is = sum(t["R"] for t in a0_is)
    a0_net_oos = sum(t["R"] for t in a0_oos)
    pct_all = 100.0 * np.mean(np.array(rand_nets_all) <= a0_net_all)
    pct_is = 100.0 * np.mean(np.array(rand_nets_is) <= a0_net_is)
    pct_oos = 100.0 * np.mean(np.array(rand_nets_oos) <= a0_net_oos)
    log(f"  [100 random schedules computed in {time.time() - t_p:.1f}s]")
    log(f"  Random-Time 100x ALL(21-26): mean={np.mean(rand_nets_all):+.1f}R med={np.median(rand_nets_all):+.1f}R "
        f"p5={np.percentile(rand_nets_all,5):+.1f}R p95={np.percentile(rand_nets_all,95):+.1f}R meanPF={np.mean(rand_pfs_all):.2f} "
        f"| Hash A0={a0_net_all:+.1f}R (rank={pct_all:.0f}th pct)")
    log(f"  Random-Time 100x IS(21-24) : mean={np.mean(rand_nets_is):+.1f}R med={np.median(rand_nets_is):+.1f}R "
        f"p5={np.percentile(rand_nets_is,5):+.1f}R p95={np.percentile(rand_nets_is,95):+.1f}R "
        f"| Hash A0={a0_net_is:+.1f}R (rank={pct_is:.0f}th pct)")
    log(f"  Random-Time 100x OOS(25-26): mean={np.mean(rand_nets_oos):+.1f}R med={np.median(rand_nets_oos):+.1f}R "
        f"p5={np.percentile(rand_nets_oos,5):+.1f}R p95={np.percentile(rand_nets_oos,95):+.1f}R "
        f"| Hash A0={a0_net_oos:+.1f}R (rank={pct_oos:.0f}th pct)")

    # A4: 1000-trial Direction-Flip MC Placebo (at exact A0 timestamps, flipping side)
    log("\n=== A4: 1000-TRIAL DIRECTION-FLIP MONTE CARLO PLACEBO (AT EXACT HASH TIMESTAMPS) ===")
    ev_hash_flip = []
    for e in ev_hash:
        ef = dict(e)
        ef["side"] = -e["side"]
        base = float(ctx["m30"]["o"][e["j30"]])
        ef["sl"] = base - ef["side"] * 1.5 * e["span"]
        ef["tp"] = base + ef["side"] * 6.0 * e["span"]
        ev_hash_flip.append(ef)
    res_orig = sim_independent_multiyear(ctx, ev_hash, tick_cache, "XAUUSD")
    res_flip = sim_independent_multiyear(ctx, ev_hash_flip, tick_cache, "XAUUSD")
    common_ts = sorted(set(res_orig.keys()) & set(res_flip.keys()))
    R0 = np.array([res_orig[t][4] for t in common_ts])
    R1 = np.array([res_flip[t][4] for t in common_ts])
    rng2 = np.random.default_rng(7)
    pick = rng2.random((1000, len(common_ts))) < 0.5
    sims = np.where(pick, R1[None, :], R0[None, :]).sum(axis=1)
    obs = float(R0.sum())
    pval = float((sims >= obs).mean())
    log(f"  MC Direction-Flip (n={len(common_ts)}): obs={obs:+.1f}R | flipped_all={R1.sum():+.1f}R | "
        f"MC_mean={sims.mean():+.1f}R p95={np.percentile(sims,95):+.1f}R p99={np.percentile(sims,99):+.1f}R | p={pval:.4f}")

    # ------------------------------------------------------------------
    # GROUP B: SIGNAL & TREND FILTER ABLATION
    # ------------------------------------------------------------------
    log("\n=== GROUP B: SIGNAL & TREND FILTER ABLATION (HASH SCHEDULE, UNWEIGHTED 1.0x) ===")
    for nm, dm in [
        ("B1_NoSAR (MACD only)",       "macd_only"),
        ("B2_NoMACD (SAR only)",       "sar_only"),
        ("B3_Pass0_Strict (MACD+SAR)", "pass0_strict"),
        ("B4_PureH4_Always (NO M15!)", "pure_trend"),
        ("B5_MACD_Cross (main>sig)",   "macd_cross"),
    ]:
        ev = build_iron_v1_events(ctx, schedule_mode="hash", dir_mode=dm, trend_mode="h4_ema50_200")
        run_cfg(nm, ev)

    log("\n  Trend Filter Swaps (keeping v1_3pass direction):")
    for nm, tm, hf in [
        ("C0_NoH4 (Trend OFF)",         "none",            False),
        ("C1_H4_EMA50_200 (v1)",        "h4_ema50_200",    True),
        ("C2_H4_EMA20_50",              "h4_ema20_50",     True),
        ("C3_H1_EMA50_200",             "h1_ema50_200",    True),
        ("C4_D1_EMA20_50",              "d1_ema20_50",     True),
        ("C5_H4_Close_vs_EMA100",       "h4_close_ema100", True),
        ("C6_H4_Close_vs_EMA200",       "h4_close_ema200", True),
        ("C7_Dual_H4_20_50_&_D1_20_50", "dual_h4_d1",      True),
    ]:
        ev = build_iron_v1_events(ctx, schedule_mode="hash", dir_mode="v1_3pass", trend_mode=tm, h4_filter=hf)
        run_cfg(nm, ev)

    # ------------------------------------------------------------------
    # GROUP C: EXIT & SIZING ABLATION
    # ------------------------------------------------------------------
    log("\n=== GROUP C: EXIT & SIZING ABLATION (HASH SCHEDULE + H4 EMA50/200) ===")
    run_cfg("D0_RawBracket (SL1.5/TP4 only)", ev_hash, use_be=False, use_trail=False, aged_mode=0)
    run_cfg("D1_Add_BE2R",                    ev_hash, use_be=True,  use_trail=False, aged_mode=0)
    run_cfg("D2_Add_Trail3.5R_Lock1.5R",      ev_hash, use_be=True,  use_trail=True,  aged_mode=0)
    run_cfg("D3_Add_AgedExit (=v1 Flat)",     ev_hash, use_be=True,  use_trail=True,  aged_mode=1)
    run_cfg("D4_Add_ProbMult (=v1 ExactEA)",  ev_hash, use_be=True,  use_trail=True,  aged_mode=1, use_prob_mult=True)

    # Save
    txt_p = os.path.join(P7_RES, "p7_step2_ablation.txt")
    with open(txt_p, "w", encoding="utf-8") as f:
        f.write("\n".join(out) + "\n")
    pkl_p = os.path.join(P7_RES, "p7_step2_ablation.pkl")
    with open(pkl_p, "wb") as f:
        pickle.dump(dict(
            rand_nets_all=rand_nets_all, rand_nets_is=rand_nets_is, rand_nets_oos=rand_nets_oos,
            a0_net_all=a0_net_all, a0_net_is=a0_net_is, a0_net_oos=a0_net_oos,
            mc_obs=obs, mc_sims=sims, mc_p=pval,
        ), f)
    log(f"\n[DONE Step 2 in {time.time() - t0:.1f}s -> {txt_p}]")


if __name__ == "__main__":
    main()
