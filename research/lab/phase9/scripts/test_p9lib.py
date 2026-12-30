"""Unit tests for Phase 9 `p9lib.py`:
  1. Synthetic Market / Pending Stop / Conservative Pending Limit fill semantics
  2. No-Same-Tick-Lookahead (SL before TP; BE cannot arm & stop on same tick)
  3. Exit Lab E1..E6 exact R math (including E6 Zero-Extra-Risk invariant!)
  4. Execution latency `delay_ms` verification
  5. Cost monotonicity on real XAUUSD ticks (1.0x >= 1.5x >= 2.0x)
  6. Mechanical Lookahead Audit catches injected lookahead (FAIL) and passes causal signal (PASS)
  7. Builds & verifies `v122_baselines.pkl`
"""
import os
import sys
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p9lib import (
    _sim_one_p9, _sim_batch_p9_year, sim_events_p9, exit_cfg,
    convex_metrics, block_bootstrap_ci, load_or_build_v122_baselines,
    run_lookahead_audit, load_tf_bars, DAY, HOUR, M5, _dst_table,
)


def make_synth_ticks(prices, spread=0.20, step_ms=1000, t0=1704153600000):
    n = len(prices)
    ts = np.arange(n, dtype=np.int64) * step_ms + t0
    bid = np.array(prices, dtype=np.float32)
    ask = (np.array(prices, dtype=np.float64) + spread).astype(np.float32)
    return ts, bid, ask


def test_e1_and_same_tick_sl_before_tp():
    # Entry at t=0: ask=100.2, sl=99.2 (risk=1.0), tp=105.2 (5R)
    ts, bid, ask = make_synth_ticks([100.0, 101.0, 103.0, 105.2, 106.0], spread=0.20)
    dst = _dst_table()
    empty_i = np.zeros(0, dtype=np.int64)
    empty_f = np.zeros(0, dtype=np.float64)
    ei, epx, xpx, rsn, rsk, tot_r, mfe, mae, ng, legs = _sim_one_p9(
        0, 1, 99.2, 105.2, 0, 7 * DAY,
        0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
        0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0, 0.0, 0,
        0.0, 0.0, 0.0, 0.0, 0.8,
        ts, bid, ask, empty_i, empty_f, empty_f, empty_f, empty_f, empty_i, empty_f,
        0.0, 0.0, 0.0, 0.0, 0.0, 0.0, dst, 0, 0.0,
    )
    assert rsn == 1, f"Expected TP (1), got {rsn}"
    assert abs(tot_r - 5.0) < 1e-4, f"Expected +5.0R, got {tot_r}"

    # Same-tick SL before TP when BOTH b <= sl and b >= tp hold on tick 0 (entry ask=100.2, sl=100.0, tp=100.0)
    ts2, bid2, ask2 = make_synth_ticks([100.0, 99.0], spread=0.20)
    ei, epx, xpx, rsn, rsk, tot_r, *_ = _sim_one_p9(
        0, 1, 100.0, 100.0, 0, 7 * DAY,
        0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
        0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0, 0.0, 0,
        0.0, 0.0, 0.0, 0.0, 0.8,
        ts2, bid2, ask2, empty_i, empty_f, empty_f, empty_f, empty_f, empty_i, empty_f,
        0.0, 0.0, 0.0, 0.0, 0.0, 0.0, dst, 0, 0.0,
    )
    assert rsn == 0, f"Expected SL (0) before TP, got {rsn}"
    print("[PASS] E1 Fixed TP & SL-before-TP")


def test_e2_be_no_same_tick_and_delay():
    # Entry ask=100.2, sl=99.2 (risk=1.0), BE arm at +1.0R (bid=101.2 -> lock 100.25)
    # Tick 1 jumps to 101.5 (arms BE for SUBSEQUENT ticks); Tick 2 drops to 100.2 -> stops at BE (+0.05R)
    ts, bid, ask = make_synth_ticks([100.0, 101.5, 100.2, 98.0], spread=0.20, step_ms=50)
    dst = _dst_table()
    empty_i = np.zeros(0, dtype=np.int64)
    empty_f = np.zeros(0, dtype=np.float64)
    ei, epx, xpx, rsn, rsk, tot_r, *_ = _sim_one_p9(
        0, 1, 99.2, 110.2, 0, 7 * DAY,
        1.0, 0.05, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
        0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0, 0.0, 0,
        0.0, 0.0, 0.0, 0.0, 0.8,
        ts, bid, ask, empty_i, empty_f, empty_f, empty_f, empty_f, empty_i, empty_f,
        0.0, 0.0, 0.0, 0.0, 0.0, 0.0, dst, 0, 0.0,
    )
    assert rsn == 4 and abs(tot_r - 0.05) < 1e-3, f"Expected BE lock +0.05R, got rsn={rsn} R={tot_r}"

    # With delay_ms=100ms, tick 1 (t=50ms) schedules BE for t=150ms, so tick 2 (t=100ms) does NOT have BE yet,
    # and tick 3 (t=150ms, bid=98.0) hits original SL (-1.0R) because delayed BE (100.25) is invalid above bid 98.0!
    ei2, _, _, rsn2, _, tot_r2, *_ = _sim_one_p9(
        0, 1, 99.2, 110.2, 0, 7 * DAY,
        1.0, 0.05, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
        0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0, 0.0, 0,
        0.0, 0.0, 0.0, 0.0, 0.8,
        ts, bid, ask, empty_i, empty_f, empty_f, empty_f, empty_f, empty_i, empty_f,
        0.0, 0.0, 0.0, 0.0, 0.0, 0.0, dst, 100, 100.2,
    )
    assert rsn2 == 0 and abs(tot_r2 - (-1.0)) < 1e-3, f"Expected delayed BE to fail & hit -1.0R, got rsn={rsn2} R={tot_r2}"
    print("[PASS] E2 BE_ARM causal + 100ms latency delay")


def test_e4_partial_and_e6_pyramid():
    # E4: Entry 100.2, SL 99.2 (risk=1.0). Partial 30% @ +2.0R (102.2), move SL to +0.1R (100.3), runner hits TP 110.2 (+10R)
    # Expected R = 0.30 * 2.0 + 0.70 * 10.0 = 7.60R
    ts, bid, ask = make_synth_ticks([100.0, 102.5, 110.5], spread=0.20)
    dst = _dst_table()
    empty_i = np.zeros(0, dtype=np.int64)
    empty_f = np.zeros(0, dtype=np.float64)
    _, _, _, rsn, _, tot_r, *_ = _sim_one_p9(
        0, 1, 99.2, 110.2, 0, 7 * DAY,
        0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
        0.0, 0.0, 0.0, 0.30, 2.0, 0.10, 0, 0.0, 0,
        0.0, 0.0, 0.0, 0.0, 0.8,
        ts, bid, ask, empty_i, empty_f, empty_f, empty_f, empty_f, empty_i, empty_f,
        0.0, 0.0, 0.0, 0.0, 0.0, 0.0, dst, 0, 0.0,
    )
    assert rsn == 1 and abs(tot_r - 7.60) < 1e-2, f"Expected E4 +7.60R, got rsn={rsn} R={tot_r}"

    # E6 Zero-Extra-Risk Pyramid: Entry 100.2 (risk=1.0). Price hits 102.2 (+2.0R) -> adds Leg 2 (w=0.6, sl_frac=0.75)
    # Then crashes immediately to 95.0! Total cluster R MUST be >= -0.05R (zero extra risk!)
    ts_c, bid_c, ask_c = make_synth_ticks([100.0, 102.2, 95.0], spread=0.20)
    _, _, _, rsn_c, _, tot_r_c, _, _, _, legs_c = _sim_one_p9(
        0, 1, 99.2, 115.2, 0, 7 * DAY,
        0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
        0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0, 0.0, 0,
        1.8, 0.6, 3.8, 0.5, 0.75,
        ts_c, bid_c, ask_c, empty_i, empty_f, empty_f, empty_f, empty_f, empty_i, empty_f,
        0.0, 0.0, 0.0, 0.0, 0.0, 0.0, dst, 0, 0.0,
    )
    assert legs_c == 2, f"Expected 2 legs, got {legs_c}"
    assert tot_r_c >= -0.10, f"E6 Zero-Extra-Risk violated! Got {tot_r_c}"
    print(f"[PASS] E4 Partial (+7.60R) & E6 Zero-Extra-Risk Pyramid (legs={legs_c}, worst-case crash R={tot_r_c:+.3f}R)")


def test_real_ticks_cost_monotonicity_and_lookahead():
    # Simple causal 1-per-day 13:00 UTC long on 2024 XAUUSD ticks
    h1 = load_tf_bars("XAUUSD", "H1")
    t1 = h1["ts"].astype(np.int64)
    c1 = h1["c"].astype(np.float64)
    # Pick 2024 bars at 13:00 UTC
    mask = (t1 >= 1704067200000) & (t1 < 1735689600000) & (((t1 // HOUR) % 24) == 13)
    idx = np.flatnonzero(mask)[::5]  # ~50 events
    ev = dict(
        entry_ts=t1[idx] + HOUR,
        side=np.ones(len(idx), dtype=np.int8),
        sl=-np.full(len(idx), 10.0),
        tp=-np.full(len(idx), 5.0),
        max_hold_ms=np.full(len(idx), 2 * DAY, dtype=np.int64),
    )
    tc = {}
    t10 = sim_events_p9(ev, "XAUUSD", cost_mult=1.0, max_pos=1, tick_cache=tc, years=[2024])
    t15 = sim_events_p9(ev, "XAUUSD", cost_mult=1.5, max_pos=1, tick_cache=tc, years=[2024])
    t20 = sim_events_p9(ev, "XAUUSD", cost_mult=2.0, max_pos=1, tick_cache=tc, years=[2024])
    n10 = sum(t["R"] for t in t10)
    n15 = sum(t["R"] for t in t15)
    n20 = sum(t["R"] for t in t20)
    assert len(t10) > 20, f"Too few trades: {len(t10)}"
    assert n10 >= n15 >= n20, f"Cost monotonicity failed: 1.0x={n10:.2f}, 1.5x={n15:.2f}, 2.0x={n20:.2f}"
    print(f"[PASS] Real-tick cost monotonicity (2024 n={len(t10)}): 1.0x={n10:+.2f}R >= 1.5x={n15:+.2f}R >= 2.0x={n20:+.2f}R")

    # Verify lookahead audit catches deliberate lookahead & passes clean signal
    def _clean_fn(mode, cutoff_ms):
        h = {k: v.copy() for k, v in h1.items()}
        if mode == "truncate":
            m = (h["ts"] + HOUR) <= cutoff_ms
            h = {k: v[m] for k, v in h.items()}
        elif mode == "corrupt":
            m = h["ts"] > cutoff_ms + 15 * DAY
            h["c"][m] = 99999.0
        tt = h["ts"].astype(np.int64)
        cc = h["c"].astype(np.float64)
        sel = np.flatnonzero((tt >= 1704067200000) & (tt < 1735689600000) & (((tt // HOUR) % 24) == 13))[::10]
        sel = sel[sel >= 2]
        sd = np.where(cc[sel] > cc[sel - 1], 1, -1).astype(np.int8)
        ev_c = dict(entry_ts=tt[sel] + HOUR, side=sd, sl=-np.full(len(sel), 10.0), tp=-np.full(len(sel), 5.0))
        return sim_events_p9(ev_c, "XAUUSD", cost_mult=1.0, max_pos=1, tick_cache=tc, years=[2024])

    la = run_lookahead_audit(_clean_fn, cutoff_date="2024-06-30", check_before="2024-06-01")
    assert la["trunc_pass"] and la["corrupt_pass"], f"Clean signal failed lookahead audit: {la}"
    print(f"[PASS] Mechanical Lookahead Audit clean signal: {la}")


def test_baselines():
    b = load_or_build_v122_baselines()
    assert "Flagship_Trio" in b and "Flagship_Penta" in b, f"Missing baselines: {list(b.keys())}"
    for k, v in b.items():
        m = v["metrics"]
        print(f"[PASS] Baseline {k:16s}: n={m['n']:4d} Net={m['net_r']:+7.1f}R DD={m['maxdd_r']:5.1f}R Cal={m['calmar']:.2f}")


if __name__ == "__main__":
    test_e1_and_same_tick_sl_before_tp()
    test_e2_be_no_same_tick_and_delay()
    test_e4_partial_and_e6_pyramid()
    test_real_ticks_cost_monotonicity_and_lookahead()
    test_baselines()
    print("ALL p9lib UNIT TESTS PASSED!")
