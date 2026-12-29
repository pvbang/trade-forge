"""Phase 7 Step 3: Systematic 4-Axis Upgrade Research for Iron Stops v2.

STRICT ANTI-OVERFIT DISCIPLINE:
  - All candidate ranking & structural selection is performed STRICTLY on IS (2021-2024).
  - OOS (2025-2026), Stress 1.5x/2.0x, and Cross-Asset (USTEC, BTCUSD, XAGUSD, USDJPY)
    are evaluated UNTOUCHED after IS selection.
  - Every variant tested is logged honestly to p7_step3_research.txt.
  - Zero in-sample logistic sizing (unweighted 1.0x R throughout).

Axes:
  1. Entry Architecture: Session-invariant ATR(H1/H4) SL vs M30 span; Event-Driven MACD/SAR
     vs Post-NY-Open Liquidity Windows vs Breakout-in-Trend; Trend filter upgrades.
  2. Regime Filters: ER(H4), ADX(H4), |EMA_sep|/ATR, Anti-chase extension, Dual H4+D1.
  3. Payoff Engineering: TP, BE (+1.2/1.5/2.0R), Partial TP (35-50% @ 1.5-2.0R) + BE + Runner,
     Loss/Stall-only Aged Exit (aged_mode=2).
  4. Cross-Asset Generalization (USTEC, BTCUSD, XAGUSD, USDJPY) & Flagship Trio Pairing.
"""
import os
import sys
import time
import pickle
import datetime as dt
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p7lib import (
    P7_RES, YEARS, YEAR_BOUNDS, DAY, HOUR, IS_LO, IS_HI, OOS_LO, OOS_HI,
    COST, load_year_ticks_contig, prep_iron_context, build_iron_v1_events,
    sim_iron_events, p6_metrics, fmt_p6, split_is_oos, brief_stats,
    fmt_is_oos_row, simulate_portfolio, fmt_portfolio, iron_gap_allowed,
)


def build_v2_events(
    ctx,
    schedule="event_cd",       # 'event_cd', 'fixed', 'hash'
    fixed_mins=None,
    allowed_hours=None,        # set of UTC hours or None
    dir_mode="pass0_strict",   # 'pass0_strict', 'macd_only', 'v1_3pass', 'sar_flip', 'm30_brk'
    trend_mode="h4_ema50_200", # 'h4_ema50_200', 'd1_ema20_50', 'dual_h4_d1', 'dual_h450_d1'
    sl_mode="atr_h1",          # 'span', 'atr_h1', 'atr_h4', 'atr_m30'
    sl_mult=2.0,
    tp_r=4.0,
    cd_hours=8.0,
    max_per_day=2,
    fresh_only=True,
    min_er_h4=0.0,
    min_adx_h4=0.0,
    min_ema_sep=0.0,
    max_chase_atr=0.0,
):
    """Flexible, strictly causal event builder for Step 3 research (zero lookahead)."""
    m30 = ctx["m30"]; m15 = ctx["m15"]; h1 = ctx["h1"]; h4 = ctx["h4"]; d1 = ctx["d1"]
    t30 = m30["ts"]; o30 = m30["o"]; h30 = m30["h"]; l30 = m30["l"]; c30 = m30["c"]
    t15 = m15["ts"]; c15 = m15["c"]
    t1h = h1["ts"]; t4h = h4["ts"]; c4h = h4["c"]; t1d = d1["ts"]

    mm15 = ctx["mm15"]; ms15 = ctx["ms15"]; sar15 = ctx["sar15"]
    atr15_w = ctx["atr15_w"]; atr30_w = ctx["atr30_w"]
    atr1h_w = ctx["atr1h_w"]; atr4h_w = ctx["atr4h_w"]
    ema20_h4 = ctx["ema20_h4"]; ema50_h4 = ctx["ema50_h4"]; ema200_h4 = ctx["ema200_h4"]
    ema20_d1 = ctx["ema20_d1"]; ema50_d1 = ctx["ema50_d1"]
    adx_h4 = ctx["adx_h4"]; er_h4 = ctx["er_h4_20"]

    mod = ((t30 % DAY) // 60000).astype(np.int32)
    m15_close_t = t15 + 15 * 60000
    h1_close_t = t1h + HOUR
    h4_close_t = t4h + 4 * HOUR
    d1_close_t = t1d + DAY

    events = []
    last_ts = -10**18
    day_cnt = {}
    prev_sig_j = -999
    prev_sig_side = 0

    for j in range(20, len(t30)):
        t = int(t30[j])
        d = dt.datetime.fromtimestamp(t / 1000, dt.timezone.utc)
        if allowed_hours is not None and d.hour not in allowed_hours:
            continue
        if schedule == "fixed":
            if int(mod[j]) not in fixed_mins:
                continue
        elif schedule == "hash":
            from p7lib import iron_target_min
            if int(mod[j]) != iron_target_min(d.year, d.month, d.day):
                continue

        if not iron_gap_allowed(t30, j):
            continue

        i15 = int(np.searchsorted(m15_close_t, t, side="right")) - 1
        i1 = int(np.searchsorted(h1_close_t, t, side="right")) - 1
        i4 = int(np.searchsorted(h4_close_t, t, side="right")) - 1
        id1 = int(np.searchsorted(d1_close_t, t, side="right")) - 1
        if i15 < 20 or i1 < 20 or i4 < 20 or id1 < 5:
            continue
        if np.isnan(atr15_w[i15]) or np.isnan(atr1h_w[i1]) or np.isnan(atr4h_w[i4]):
            continue

        # Trend direction (strictly closed H4/D1)
        if trend_mode == "h4_ema50_200":
            tr_dir = 1 if ema50_h4[i4] > ema200_h4[i4] else -1
        elif trend_mode == "h4_ema20_50":
            tr_dir = 1 if ema20_h4[i4] > ema50_h4[i4] else -1
        elif trend_mode == "d1_ema20_50":
            tr_dir = 1 if ema20_d1[id1] > ema50_d1[id1] else -1
        elif trend_mode == "dual_h4_d1":
            d4 = 1 if ema20_h4[i4] > ema50_h4[i4] else -1
            dd = 1 if ema20_d1[id1] > ema50_d1[id1] else -1
            if d4 != dd:
                continue
            tr_dir = d4
        elif trend_mode == "dual_h450_d1":
            d4 = 1 if ema50_h4[i4] > ema200_h4[i4] else -1
            dd = 1 if ema20_d1[id1] > ema50_d1[id1] else -1
            if d4 != dd:
                continue
            tr_dir = d4
        else:
            tr_dir = 0

        # Regime filters (strictly closed H4)
        if min_er_h4 > 0.0:
            if np.isnan(er_h4[i4]) or er_h4[i4] < min_er_h4:
                continue
        if min_adx_h4 > 0.0:
            if np.isnan(adx_h4[i4]) or adx_h4[i4] < min_adx_h4:
                continue
        if min_ema_sep > 0.0:
            sep = abs(ema50_h4[i4] - ema200_h4[i4]) / max(atr4h_w[i4], 1e-9)
            if sep < min_ema_sep:
                continue
        if max_chase_atr > 0.0:
            ext = (c4h[i4] - ema50_h4[i4]) * tr_dir / max(atr4h_w[i4], 1e-9)
            if ext > max_chase_atr:
                continue

        # Entry signal
        main = mm15[i15]; sig = ms15[i15]; sr = sar15[i15]; cl = c15[i15]
        buy_m = (sig < main and main < 0.0)
        sell_m = (main < sig and main > 0.0)
        side = 0
        if dir_mode == "pass0_strict":
            if buy_m and sr < cl: side = 1
            elif sell_m and cl < sr: side = -1
        elif dir_mode == "macd_only":
            if buy_m: side = 1
            elif sell_m: side = -1
        elif dir_mode == "v1_3pass":
            if buy_m and sr < cl: side = 1
            elif sell_m and cl < sr: side = -1
            elif buy_m: side = 1
            elif sell_m: side = -1
            elif sr < cl: side = 1
            elif cl < sr: side = -1
        elif dir_mode == "sar_flip":
            # Fresh SAR flip on M15 into trend direction
            if i15 >= 2:
                prev_up = sar15[i15 - 1] < c15[i15 - 1]
                cur_up = sr < cl
                if cur_up and not prev_up: side = 1
                elif (not cur_up) and prev_up: side = -1
        elif dir_mode == "m30_brk":
            # M30 close breaks prior 8-bar high/low in trend direction
            hi8 = np.max(h30[j - 9:j - 1])
            lo8 = np.min(l30[j - 9:j - 1])
            if c30[j - 1] > hi8: side = 1
            elif c30[j - 1] < lo8: side = -1
        elif dir_mode == "pure_trend":
            side = tr_dir

        if side == 0 or (tr_dir != 0 and side != tr_dir):
            continue

        if schedule == "event_cd":
            is_fresh = (j != prev_sig_j + 1) or (side != prev_sig_side)
            prev_sig_j = j; prev_sig_side = side
            if fresh_only and not is_fresh:
                continue
            if (t - last_ts) < int(cd_hours * HOUR):
                continue
            dk = t // DAY
            if day_cnt.get(dk, 0) >= max_per_day:
                continue
            last_ts = t
            day_cnt[dk] = day_cnt.get(dk, 0) + 1

        # SL basis
        span = float(np.mean(h30[j - 9:j - 1] - l30[j - 9:j - 1]))
        if sl_mode == "span":
            unit = span
        elif sl_mode == "atr_m30":
            unit = float(atr30_w[j - 1])
        elif sl_mode == "atr_h1":
            unit = float(atr1h_w[i1])
        elif sl_mode == "atr_h4":
            unit = float(atr4h_w[i4])
        else:
            unit = span
        if unit <= 0.0 or np.isnan(unit):
            continue

        base = float(o30[j])
        sl_dist = sl_mult * unit
        sl = base - side * sl_dist
        tp = base + side * (sl_dist * tp_r) if tp_r > 0 else 0.0
        events.append(dict(
            entry_ts=t, side=side, sl=sl, tp=tp,
            atr15=float(atr15_w[i15]), span=span, prob_mult=1.0,
            pass_used=0, utc_hour=d.hour,
        ))
    return events


def is_score(trades):
    """Strict IS (2021-2024) ranking metric: favors positive IS Calmar, 2023 survival, low CL, decent count."""
    tr_is, _ = split_is_oos(trades)
    s = brief_stats(tr_is)
    if s["n"] < 150 or s["net"] <= 0:
        return -999.0
    y23 = s["years"].get(2023, {}).get("net_r", -99.0)
    pos_is_y = sum(1 for y in (2021, 2022, 2023, 2024) if s["years"].get(y, {}).get("net_r", 0.0) > 0)
    return s["cal"] * 10.0 + pos_is_y * 1.5 + (0.05 * min(y23, 15.0)) - 0.1 * max(s["cl"] - 10, 0)


def main():
    t0 = time.time()
    out = []
    def log(s=""):
        out.append(s)
        print(s, flush=True)

    log("=" * 120)
    log("PHASE 7 STEP 3: 4-AXIS IRON STOPS v2 RESEARCH (RANKED STRICTLY ON IS 2021-2024, OOS 2025-2026 UNTOUCHED)")
    log("=" * 120)

    tick_cache = {("XAUUSD", yr): load_year_ticks_contig("XAUUSD", yr) for yr in YEARS}
    ctx = prep_iron_context("XAUUSD")

    def eval_v(name, events, sim_kw=None):
        kw = dict(cost_mult=1.0, use_prob_mult=False, max_pos=3, allow_overlap=False,
                  spread_cap_usd=0.80, use_be=True, be_r=2.0, use_trail=False,
                  aged_mode=0, tick_cache=tick_cache)
        if sim_kw:
            kw.update(sim_kw)
        tr = sim_iron_events(ctx, events, "XAUUSD", **kw)
        log("  " + fmt_is_oos_row(name, tr))
        return tr, is_score(tr)

    # Baseline reference
    ev_v1 = build_iron_v1_events(ctx)
    tr_v1_flat = sim_iron_events(ctx, ev_v1, "XAUUSD", use_prob_mult=False, tick_cache=tick_cache)
    log("  [BASELINE] " + fmt_is_oos_row("Iron_v1_Flat1x", tr_v1_flat))

    # ==================================================================
    # AXIS 1: ENTRY ARCHITECTURE & SESSION-INVARIANT ATR SL
    # ==================================================================
    log("\n=== AXIS 1: ENTRY ARCHITECTURE (ATR SL vs SPAN, EVENT-DRIVEN vs POST-NY WINDOWS, TREND FILTERS) ===")
    a1_results = []
    a1_specs = [
        # (name, ev_kwargs)
        ("A1_Fix1600_span1.5_H4",        dict(schedule="fixed", fixed_mins={960}, dir_mode="v1_3pass", trend_mode="h4_ema50_200", sl_mode="span", sl_mult=1.5)),
        ("A1_Fix1600_atrH1_2.0_H4",      dict(schedule="fixed", fixed_mins={960}, dir_mode="v1_3pass", trend_mode="h4_ema50_200", sl_mode="atr_h1", sl_mult=2.0)),
        ("A1_Fix1600_atrH4_1.0_H4",      dict(schedule="fixed", fixed_mins={960}, dir_mode="v1_3pass", trend_mode="h4_ema50_200", sl_mode="atr_h4", sl_mult=1.0)),
        ("A1_Fix1500+1600_atrH1_2.0",    dict(schedule="fixed", fixed_mins={900, 960}, dir_mode="v1_3pass", trend_mode="h4_ema50_200", sl_mode="atr_h1", sl_mult=2.0)),
        ("A1_Fix1400+1600_atrH1_2.0",    dict(schedule="fixed", fixed_mins={840, 960}, dir_mode="v1_3pass", trend_mode="h4_ema50_200", sl_mode="atr_h1", sl_mult=2.0)),
        ("A1_Fix1600_DualH4D1_atrH1",    dict(schedule="fixed", fixed_mins={960}, dir_mode="v1_3pass", trend_mode="dual_h4_d1", sl_mode="atr_h1", sl_mult=2.0)),
        ("A1_Fix1600_Pass0_atrH1",       dict(schedule="fixed", fixed_mins={960}, dir_mode="pass0_strict", trend_mode="h4_ema50_200", sl_mode="atr_h1", sl_mult=2.0)),
        # Event-driven with session-invariant ATR(H1) SL
        ("A1_EvPass0_atrH1_2.0_CD8h",    dict(schedule="event_cd", dir_mode="pass0_strict", trend_mode="h4_ema50_200", sl_mode="atr_h1", sl_mult=2.0, cd_hours=8)),
        ("A1_EvPass0_atrH1_2.0_CD12h",   dict(schedule="event_cd", dir_mode="pass0_strict", trend_mode="h4_ema50_200", sl_mode="atr_h1", sl_mult=2.0, cd_hours=12)),
        ("A1_EvPass0_atrH4_1.0_CD8h",    dict(schedule="event_cd", dir_mode="pass0_strict", trend_mode="h4_ema50_200", sl_mode="atr_h4", sl_mult=1.0, cd_hours=8)),
        ("A1_EvPass0_DualH4D1_atrH1_8h", dict(schedule="event_cd", dir_mode="pass0_strict", trend_mode="dual_h4_d1", sl_mode="atr_h1", sl_mult=2.0, cd_hours=8)),
        ("A1_EvPass0_Ovl12-17_atrH1_6h", dict(schedule="event_cd", allowed_hours=set(range(12, 18)), dir_mode="pass0_strict", trend_mode="h4_ema50_200", sl_mode="atr_h1", sl_mult=2.0, cd_hours=6)),
        ("A1_EvPass0_NoRoll_atrH1_8h",   dict(schedule="event_cd", allowed_hours=set(range(0, 21)), dir_mode="pass0_strict", trend_mode="h4_ema50_200", sl_mode="atr_h1", sl_mult=2.0, cd_hours=8)),
        ("A1_EvMACD_atrH1_2.0_CD8h",     dict(schedule="event_cd", dir_mode="macd_only", trend_mode="h4_ema50_200", sl_mode="atr_h1", sl_mult=2.0, cd_hours=8)),
        ("A1_EvMACD_Ovl12-17_atrH1_6h",  dict(schedule="event_cd", allowed_hours=set(range(12, 18)), dir_mode="macd_only", trend_mode="h4_ema50_200", sl_mode="atr_h1", sl_mult=2.0, cd_hours=6)),
        ("A1_EvMACD_DualH4D1_atrH1_8h",  dict(schedule="event_cd", dir_mode="macd_only", trend_mode="dual_h4_d1", sl_mode="atr_h1", sl_mult=2.0, cd_hours=8)),
        ("A1_EvSarFlip_atrH1_2.0_CD8h",  dict(schedule="event_cd", dir_mode="sar_flip", trend_mode="h4_ema50_200", sl_mode="atr_h1", sl_mult=2.0, cd_hours=8)),
        ("A1_EvSarFlip_DualH4D1_CD8h",   dict(schedule="event_cd", dir_mode="sar_flip", trend_mode="dual_h4_d1", sl_mode="atr_h1", sl_mult=2.0, cd_hours=8)),
        ("A1_EvM30Brk_atrH1_2.0_CD8h",   dict(schedule="event_cd", dir_mode="m30_brk", trend_mode="h4_ema50_200", sl_mode="atr_h1", sl_mult=2.0, cd_hours=8)),
        ("A1_EvM30Brk_DualH4D1_CD8h",    dict(schedule="event_cd", dir_mode="m30_brk", trend_mode="dual_h4_d1", sl_mode="atr_h1", sl_mult=2.0, cd_hours=8)),
        ("A1_EvM30Brk_Ovl12-17_atrH1",   dict(schedule="event_cd", allowed_hours=set(range(12, 18)), dir_mode="m30_brk", trend_mode="h4_ema50_200", sl_mode="atr_h1", sl_mult=2.0, cd_hours=6)),
        ("A1_EvM30Brk_Ovl12-17_Dual",    dict(schedule="event_cd", allowed_hours=set(range(12, 18)), dir_mode="m30_brk", trend_mode="dual_h4_d1", sl_mode="atr_h1", sl_mult=2.0, cd_hours=6)),
        ("A1_EvM30Brk_LonNY07-17_Dual",  dict(schedule="event_cd", allowed_hours=set(range(7, 18)), dir_mode="m30_brk", trend_mode="dual_h4_d1", sl_mode="atr_h1", sl_mult=2.0, cd_hours=8)),
        ("A1_EvM30Brk_Dual50_atrH1_8h",  dict(schedule="event_cd", dir_mode="m30_brk", trend_mode="dual_h450_d1", sl_mode="atr_h1", sl_mult=2.0, cd_hours=8)),
        ("A1_Hash_atrH1_2.0_H4",         dict(schedule="hash", dir_mode="v1_3pass", trend_mode="h4_ema50_200", sl_mode="atr_h1", sl_mult=2.0)),
        ("A1_Hash_atrH4_1.0_H4",         dict(schedule="hash", dir_mode="v1_3pass", trend_mode="h4_ema50_200", sl_mode="atr_h4", sl_mult=1.0)),
        ("A1_Hash_Pass0_atrH1_2.0",      dict(schedule="hash", dir_mode="pass0_strict", trend_mode="h4_ema50_200", sl_mode="atr_h1", sl_mult=2.0)),
    ]
    for nm, kw in a1_specs:
        ev = build_v2_events(ctx, **kw)
        tr, sc = eval_v(nm, ev)
        a1_results.append((sc, nm, kw, tr))

    a1_results.sort(key=lambda x: x[0], reverse=True)
    log("\n  Top 4 Axis 1 Winners (strictly by IS 2021-2024 score):")
    top_a1 = a1_results[:4]
    for sc, nm, kw, _ in top_a1:
        log(f"    score={sc:+.2f} | {nm}")

    # ==================================================================
    # AXIS 2: CHOP / SIDEWAY REGIME FILTERS (ON TOP 3 AXIS 1 WINNERS)
    # ==================================================================
    log("\n=== AXIS 2: REGIME FILTERS ON TOP 3 AXIS 1 WINNERS (STRICTLY RANKED ON IS 2021-2024) ===")
    a2_results = []
    reg_tests = [
        ("NoReg",       {}),
        ("ER>=0.18",    dict(min_er_h4=0.18)),
        ("ER>=0.25",    dict(min_er_h4=0.25)),
        ("ADX>=20",     dict(min_adx_h4=20.0)),
        ("ADX>=25",     dict(min_adx_h4=25.0)),
        ("Sep>=1.5",    dict(min_ema_sep=1.5)),
        ("Chase<=3.0",  dict(max_chase_atr=3.0)),
        ("ER20+Ch3.5",  dict(min_er_h4=0.20, max_chase_atr=3.5)),
        ("ADX20+Ch3.5", dict(min_adx_h4=20.0, max_chase_atr=3.5)),
    ]
    for _, base_nm, base_kw, _ in top_a1[:3]:
        for rnm, rkw in reg_tests:
            kw = dict(base_kw); kw.update(rkw)
            ev = build_v2_events(ctx, **kw)
            nm = f"{base_nm[:18]}_{rnm}"
            tr, sc = eval_v(nm, ev)
            a2_results.append((sc, nm, kw, tr))

    a2_results.sort(key=lambda x: x[0], reverse=True)
    log("\n  Top 3 Axis 2 Winners (strictly by IS 2021-2024 score):")
    top_a2 = a2_results[:3]
    for sc, nm, kw, _ in top_a2:
        log(f"    score={sc:+.2f} | {nm}")

    # ==================================================================
    # AXIS 3: PAYOFF ENGINEERING (BE, PARTIAL TP + RUNNER, STALL AGED EXIT)
    # ==================================================================
    log("\n=== AXIS 3: PAYOFF ENGINEERING ON TOP 2 AXIS 2 WINNERS (RANKED STRICTLY ON IS 2021-2024) ===")
    payoff_tests = [
        ("P0_TP4_BE2.0",                  dict(tp_r=4.0), dict(use_be=True, be_r=2.0, be_lock_r=0.0, use_trail=False, part_frac=0.0, aged_mode=0)),
        ("P1_TP4_BE1.5",                  dict(tp_r=4.0), dict(use_be=True, be_r=1.5, be_lock_r=0.05, use_trail=False, part_frac=0.0, aged_mode=0)),
        ("P2_TP4_BE1.2",                  dict(tp_r=4.0), dict(use_be=True, be_r=1.2, be_lock_r=0.05, use_trail=False, part_frac=0.0, aged_mode=0)),
        ("P3_TP3_BE1.5",                  dict(tp_r=3.0), dict(use_be=True, be_r=1.5, be_lock_r=0.05, use_trail=False, part_frac=0.0, aged_mode=0)),
        ("P4_TP5_BE1.5",                  dict(tp_r=5.0), dict(use_be=True, be_r=1.5, be_lock_r=0.05, use_trail=False, part_frac=0.0, aged_mode=0)),
        ("P5_Part40@1.5+BE+TP4",          dict(tp_r=4.0), dict(use_be=False, use_trail=False, part_frac=0.40, part_r=1.5, part_move_be=True, part_be_lock_r=0.05, aged_mode=0)),
        ("P6_Part50@1.5+BE+TP4",          dict(tp_r=4.0), dict(use_be=False, use_trail=False, part_frac=0.50, part_r=1.5, part_move_be=True, part_be_lock_r=0.05, aged_mode=0)),
        ("P7_Part50@1.5+BE+Tr1.5R@2.5",   dict(tp_r=6.0), dict(use_be=False, use_trail=True, trail_start_r=2.5, trail_dist_r=1.5, lock_r=1.0, remove_tp_on_trail=True, part_frac=0.50, part_r=1.5, part_move_be=True, part_be_lock_r=0.05, aged_mode=0)),
        ("P8_Part40@2.0+BE+TP5",          dict(tp_r=5.0), dict(use_be=False, use_trail=False, part_frac=0.40, part_r=2.0, part_move_be=True, part_be_lock_r=0.05, aged_mode=0)),
        ("P9_TP4_BE1.5+Stall24h<=0R",     dict(tp_r=4.0), dict(use_be=True, be_r=1.5, be_lock_r=0.05, use_trail=False, part_frac=0.0, aged_mode=2, aged_sec=24*3600.0, aged_max_r=0.0)),
        ("P10_Part50@1.5+Stall24h<=0R",   dict(tp_r=4.0), dict(use_be=False, use_trail=False, part_frac=0.50, part_r=1.5, part_move_be=True, part_be_lock_r=0.05, aged_mode=2, aged_sec=24*3600.0, aged_max_r=0.0)),
        ("P11_Part50@1.2+BE+TP3.5",       dict(tp_r=3.5), dict(use_be=False, use_trail=False, part_frac=0.50, part_r=1.2, part_move_be=True, part_be_lock_r=0.05, aged_mode=0)),
    ]
    a3_results = []
    for _, base_nm, base_kw, _ in top_a2[:2]:
        for pnm, ev_upd, skw in payoff_tests:
            kw = dict(base_kw); kw.update(ev_upd)
            ev = build_v2_events(ctx, **kw)
            nm = f"{base_nm[:12]}_{pnm}"
            tr, sc = eval_v(nm, ev, sim_kw=skw)
            a3_results.append((sc, nm, kw, skw, tr))

    a3_results.sort(key=lambda x: x[0], reverse=True)
    log("\n  Top 3 Iron v2 Candidates (strictly by IS 2021-2024 score):")
    top_v2 = a3_results[:3]
    for sc, nm, kw, skw, tr in top_v2:
        log(f"    score={sc:+.2f} | {nm}")
        for mult in (1.0, 1.5, 2.0):
            ev = build_v2_events(ctx, **kw)
            sim_k = dict(cost_mult=mult, use_prob_mult=False, max_pos=3, allow_overlap=False,
                         spread_cap_usd=0.80, tick_cache=tick_cache)
            sim_k.update(skw)
            tr_m = sim_iron_events(ctx, ev, "XAUUSD", **sim_k)
            log("      " + fmt_p6(f"{nm}_S{mult:.1f}x", tr_m, "XAUUSD"))

    # ==================================================================
    # AXIS 4A: CROSS-ASSET GENERALIZATION (ZERO ASSET-SPECIFIC TUNING!)
    # ==================================================================
    log("\n=== AXIS 4A: CROSS-ASSET GENERALIZATION (UNCHANGED TOP 2 IRON v2 RULES ON 5 ASSETS) ===")
    assets = ["XAUUSD", "USTEC", "BTCUSD", "XAGUSD", "USDJPY"]
    cross_res = {}
    for rank_i, (sc, nm, kw, skw, _) in enumerate(top_v2[:2]):
        cross_res[nm] = {}
        log(f"\n  --- Candidate #{rank_i + 1}: {nm} ---")
        for sym in assets:
            c_sym = ctx if sym == "XAUUSD" else prep_iron_context(sym)
            ev_s = build_v2_events(c_sym, **kw)
            # Symbol-agnostic spread cap: 0.0 (rely on real tick spread, no XAU-$0.80 hardcode!)
            for mult in (1.0, 1.5, 2.0):
                sim_k = dict(cost_mult=mult, use_prob_mult=False, max_pos=3, allow_overlap=False,
                             spread_cap_usd=0.0, tick_cache=tick_cache if sym == "XAUUSD" else None)
                sim_k.update(skw)
                tr_s = sim_iron_events(c_sym, ev_s, sym, **sim_k)
                if mult == 1.0:
                    cross_res[nm][sym] = tr_s
                log("    " + fmt_p6(f"{sym}_S{mult:.1f}x", tr_s, sym))

    # ==================================================================
    # AXIS 4B: FLAGSHIP TRIO + IRON v1 / v2 CORRELATION & PAIRING
    # ==================================================================
    log("\n=== AXIS 4B: FLAGSHIP TRIO + IRON v1 / v2 CORRELATION & PORTFOLIO PAIRING (2021-2026) ===")
    p6_pkl = os.path.join(os.path.dirname(os.path.dirname(P7_RES)), "data", "phase6", "validation_portfolio.pkl")
    with open(p6_pkl, "rb") as f:
        p6d = pickle.load(f)
    trio_1x = p6d["port_res"]["P9_ComboSafe+ReaperSafe+TitanPct"][1.0]["executed"]
    trio_15 = p6d["port_res"]["P9_ComboSafe+ReaperSafe+TitanPct"][1.5]["executed"]
    trio_20 = p6d["port_res"]["P9_ComboSafe+ReaperSafe+TitanPct"][2.0]["executed"]

    lo_ms, hi_ms = YEAR_BOUNDS[2021][0], YEAR_BOUNDS[2026][1]
    def daily_s(tr):
        nd = int((hi_ms - lo_ms) // DAY) + 1
        s = np.zeros(nd)
        for t in tr:
            idx = int((t["exit_ts"] - lo_ms) // DAY)
            if 0 <= idx < nd: s[idx] += t["R"]
        return s

    def monthly_s(tr):
        s = np.zeros(72)
        for t in tr:
            d = dt.datetime.fromtimestamp(t["exit_ts"] / 1000, dt.timezone.utc)
            idx = (d.year - 2021) * 12 + (d.month - 1)
            if 0 <= idx < 72: s[idx] += t["R"]
        return s

    best_nm, best_kw, best_skw, best_tr_1x = top_v2[0][1], top_v2[0][2], top_v2[0][3], top_v2[0][4]
    ev_best = build_v2_events(ctx, **best_kw)
    best_tr_15 = sim_iron_events(ctx, ev_best, "XAUUSD", cost_mult=1.5, use_prob_mult=False, max_pos=3,
                                 allow_overlap=False, spread_cap_usd=0.80, tick_cache=tick_cache, **best_skw)
    best_tr_20 = sim_iron_events(ctx, ev_best, "XAUUSD", cost_mult=2.0, use_prob_mult=False, max_pos=3,
                                 allow_overlap=False, spread_cap_usd=0.80, tick_cache=tick_cache, **best_skw)

    d_trio, d_v1, d_v2 = daily_s(trio_1x), daily_s(tr_v1_flat), daily_s(best_tr_1x)
    m_trio, m_v1, m_v2 = monthly_s(trio_1x), monthly_s(tr_v1_flat), monthly_s(best_tr_1x)
    log(f"  Daily R Corr  : Trio vs Iron_v1 = {np.corrcoef(d_trio, d_v1)[0,1]:+.3f} | Trio vs Iron_v2({best_nm}) = {np.corrcoef(d_trio, d_v2)[0,1]:+.3f}")
    log(f"  Monthly R Corr: Trio vs Iron_v1 = {np.corrcoef(m_trio, m_v1)[0,1]:+.3f} | Trio vs Iron_v2({best_nm}) = {np.corrcoef(m_trio, m_v2)[0,1]:+.3f}")

    # Worst 6 months of Flagship Trio & Nov-Dec 2026 check
    worst_idx = np.argsort(m_trio)[:6]
    log("  Flagship Trio's 6 Worst Months vs Iron v1 & Iron v2:")
    for idx in worst_idx:
        y = 2021 + idx // 12; mo = 1 + idx % 12
        log(f"    {y}-{mo:02d}: Trio={m_trio[idx]:+6.1f}R | Iron_v1={m_v1[idx]:+6.1f}R | Iron_v2={m_v2[idx]:+6.1f}R | Trio+v2={m_trio[idx]+m_v2[idx]:+6.1f}R")
    log("  2026 Q4 (Oct-Dec 2026) Trio vs Iron v1 & Iron v2:")
    for mo in (10, 11, 12):
        idx = (2026 - 2021) * 12 + (mo - 1)
        log(f"    2026-{mo:02d}: Trio={m_trio[idx]:+6.1f}R | Iron_v1={m_v1[idx]:+6.1f}R | Iron_v2={m_v2[idx]:+6.1f}R | Trio+v2={m_trio[idx]+m_v2[idx]:+6.1f}R")

    # Synchronous portfolio comparison
    log("\n  Synchronous Portfolio Comparison (2021-2026, Base / Stress 1.5x / Stress 2.0x):")
    for pname, sd_map, cap in [
        ("Trio_Solo_cap3",       {1.0: {"Trio": trio_1x}, 1.5: {"Trio": trio_15}, 2.0: {"Trio": trio_20}}, 3.0),
        ("Trio+IronV1_cap4",     {1.0: {"Trio": trio_1x, "IronV1": tr_v1_flat}, 1.5: {"Trio": trio_15, "IronV1": sim_iron_events(ctx, ev_v1, "XAUUSD", cost_mult=1.5, use_prob_mult=False, tick_cache=tick_cache)}, 2.0: {"Trio": trio_20, "IronV1": sim_iron_events(ctx, ev_v1, "XAUUSD", cost_mult=2.0, use_prob_mult=False, tick_cache=tick_cache)}}, 4.0),
        ("Trio+IronV2_cap4",     {1.0: {"Trio": trio_1x, "IronV2": best_tr_1x}, 1.5: {"Trio": trio_15, "IronV2": best_tr_15}, 2.0: {"Trio": trio_20, "IronV2": best_tr_20}}, 4.0),
        ("Trio+IronV2_0.5x_cap4",{1.0: {"Trio": trio_1x, "IronV2": best_tr_1x}, 1.5: {"Trio": trio_15, "IronV2": best_tr_15}, 2.0: {"Trio": trio_20, "IronV2": best_tr_20}}, 4.0),
    ]:
        ov = {"IronV2": 0.5} if "0.5x" in pname else None
        for mult in (1.0, 1.5, 2.0):
            pf = simulate_portfolio(sd_map[mult], lo_ms, hi_ms, cap=cap, method="equal", overrides=ov)
            log("    " + fmt_portfolio(f"{pname}_S{mult:.1f}x", pf))

    # Save
    txt_p = os.path.join(P7_RES, "p7_step3_research.txt")
    with open(txt_p, "w", encoding="utf-8") as f:
        f.write("\n".join(out) + "\n")
    pkl_p = os.path.join(P7_RES, "p7_step3_research.pkl")
    with open(pkl_p, "wb") as f:
        pickle.dump(dict(
            top_v2=[(sc, nm, kw, skw, tr) for sc, nm, kw, skw, tr in top_v2],
            cross_res=cross_res,
            tr_v1_flat=tr_v1_flat,
            trio_1x=trio_1x,
        ), f)
    log(f"\n[DONE Step 3 in {time.time() - t0:.1f}s -> {txt_p}]")


if __name__ == "__main__":
    main()
