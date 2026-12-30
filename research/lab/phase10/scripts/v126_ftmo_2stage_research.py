#!/usr/bin/env python3
"""Quantum Neon v1.26 — FTMO 2-Stage ($100,000) Optimization & MT5 Model=4 Verification.

Part A: Stage 1 — FTMO Challenge FastPass ($100K) 6Y 10,000-Path Prague CE(S)T MC
  - Grid: {Apex Hybrid [0], Flagship Penta [1]} x Risk {0.50..1.00%} x Cap {3R, 4R, 5R, OFF} x Wknd {false, true}
  - Guards: DailyLoss 3.8%, MaxDD 8.0%, Min 4 trading days/phase, Base 1.0x & Stress 2.0x

Part B: Stage 2 — FTMO Funded Safe <1% Trade Idea ($100K) 6Y 10,000-Path MC
  - Enforces exact same-direction concurrent risk cap (0.85% / risk_pct) + Cap=3.0R
  - Guards: DailyLoss 3.5%, MaxDD 7.5%, WeekendClose=true, Base 1.0x & Stress 2.0x

Part C: Real MT5 Strategy Tester CLI (Model=4 Real Ticks 2026, Quantum Neon v1.26.ex5)
  - Personal MaxProfit ($10K) 100.00% cent-for-cent non-regression vs v1.25
  - FTMO Challenge FastPass ($100K) 100ms, Random, and WeekendClose=true ablation
  - FTMO Funded Safe <1% ($100K) 100ms & Random for Flagship Penta [1] & Apex Hybrid [0]
  - Unmentioned variant: Sniper Convex Penta [7] (Stop+Limit+Market) with MaxSameDirRiskPct=0.85

Saves -> research/lab/phase10/results/v126_ftmo_2stage_research.{txt,jsonl}
"""
import argparse
import datetime as dt
import heapq
import json
import os
import pickle
import re
import shutil
import subprocess
import sys
import time
from zoneinfo import ZoneInfo
import numpy as np

_THIS = os.path.dirname(os.path.abspath(__file__))
_P10 = os.path.dirname(_THIS)
_LAB = os.path.dirname(_P10)
_ROOT = os.path.dirname(os.path.dirname(_LAB))
sys.path.insert(0, _THIS)
sys.path.insert(0, os.path.join(_LAB, "phase9", "scripts"))
sys.path.insert(0, os.path.join(_LAB, "phase8", "scripts"))
sys.path.insert(0, os.path.join(_LAB, "phase6", "scripts"))

from p8lib import simulate_multi_portfolio, FULL_LO, FULL_HI
from v119_mvp_tournament import TERM, DATA, decode_mt5
from v122_mt5_verify import count_weekends_held
from v124_mt5_fair_benchmark import parse_htm_complete, parse_latest_tester_log
from p10_drill4_ftmo_and_mt5 import find_weekend_trades, parse_guard_line
from v125_ftmo_100k_shootout import audit_holiday_deals

PRAGUE = ZoneInfo("Europe/Prague")
P10_RES = os.path.join(_P10, "results")
os.makedirs(P10_RES, exist_ok=True)
TMP_MT5 = os.path.join(os.environ.get("TEMP", r"C:\Users\phanv\AppData\Local\Temp"), "qn_v126_mt5")
os.makedirs(TMP_MT5, exist_ok=True)

TXT_OUT = os.path.join(P10_RES, "v126_ftmo_2stage_research.txt")
JSONL_OUT = os.path.join(P10_RES, "v126_ftmo_2stage_research.jsonl")


def group_by_sub(tr_list):
    d = {}
    for t in tr_list:
        d.setdefault(t["sub_engine"], []).append(t)
    return d


def filter_weekend_close(tr_list):
    """Approximate WeekendClose=true on 6Y historical trades (exclude Fri >=20:30 UTC entries & weekend-crossing holds)."""
    out = []
    for t in tr_list:
        t0 = dt.datetime.fromtimestamp(t["entry_ts"] / 1000.0, tz=dt.timezone.utc)
        t1 = dt.datetime.fromtimestamp(t["exit_ts"] / 1000.0, tz=dt.timezone.utc)
        if t0.weekday() == 4 and (t0.hour > 20 or (t0.hour == 20 and t0.minute >= 30)):
            continue
        if t0.isocalendar()[:2] != t1.isocalendar()[:2]:
            # Crossed weekend boundary — in live EA it gets flattened Friday 21:40 UTC; drop conservatively
            continue
        out.append(t)
    return out


def simulate_samedir_portfolio(strats_dict, cap_total_r=3.0, max_samedir_r=0.0, weights=None,
                               start_ms=FULL_LO, end_ms=FULL_HI):
    """Synchronous path-dependent portfolio enforcing BOTH total-R cap and per-direction R cap."""
    weights = weights or {}
    items = []
    order_idx = {n: i for i, n in enumerate(strats_dict)}
    for n, tr in strats_dict.items():
        for k, t in enumerate(tr):
            if start_ms <= t["entry_ts"] < end_ms:
                items.append((t["entry_ts"], order_idx[n], k, n, t))
    items.sort(key=lambda x: (x[0], x[1], x[2]))

    open_heap = []  # (exit_ts, risk_w, side, uid)
    active_total = 0.0
    active_buy = 0.0
    active_sell = 0.0
    open_buy_cnt = 0
    open_sell_cnt = 0
    executed = []
    skipped_total = 0
    skipped_samedir = 0
    opp_hedge_cnt = 0
    uid = 0

    for ets, oi, k, n, t in items:
        while open_heap and open_heap[0][0] <= ets:
            _, sz, sd, _ = heapq.heappop(open_heap)
            active_total -= sz
            if sd > 0:
                active_buy -= sz
                open_buy_cnt -= 1
            else:
                active_sell -= sz
                open_sell_cnt -= 1
        if active_total < 1e-9:
            active_total = 0.0
        if active_buy < 1e-9:
            active_buy = 0.0
        if active_sell < 1e-9:
            active_sell = 0.0

        w = float(weights.get(n, 1.0))
        side = int(t.get("side", 1))
        if cap_total_r > 0.0 and active_total + w > cap_total_r + 1e-9:
            skipped_total += 1
            continue
        cur_dir_r = active_buy if side > 0 else active_sell
        eff_w = w
        if max_samedir_r > 0.0 and cur_dir_r + eff_w > max_samedir_r + 1e-9:
            rem = max_samedir_r - cur_dir_r
            if rem >= 0.25 * w:
                eff_w = rem
            else:
                skipped_samedir += 1
                continue

        if (side > 0 and open_sell_cnt > 0) or (side < 0 and open_buy_cnt > 0):
            opp_hedge_cnt += 1

        uid += 1
        heapq.heappush(open_heap, (t["exit_ts"], eff_w, side, uid))
        active_total += eff_w
        if side > 0:
            active_buy += eff_w
            open_buy_cnt += 1
        else:
            active_sell += eff_w
            open_sell_cnt += 1

        nt = dict(t)
        nt["R"] = float(t["R"]) * eff_w
        nt["port_w"] = eff_w
        nt["port_comp"] = n
        executed.append(nt)

    opp_pct = (100.0 * opp_hedge_cnt / len(executed)) if executed else 0.0
    return dict(
        trades=executed,
        skipped_total=skipped_total,
        skipped_samedir=skipped_samedir,
        opp_hedge_cnt=opp_hedge_cnt,
        opp_hedge_pct=opp_pct,
    )


def build_cest_daily_full(trades):
    """Return (daily_r, daily_neg, daily_has_trade, monthly_r_array) on Prague CE(S)T weekdays."""
    day_r, day_neg, day_cnt = {}, {}, {}
    mo_r = {}
    for t in trades:
        d_dt = dt.datetime.fromtimestamp(t["exit_ts"] / 1000.0, tz=dt.timezone.utc).astimezone(PRAGUE)
        d = d_dt.date()
        day_r[d] = day_r.get(d, 0.0) + t["R"]
        day_cnt[d] = day_cnt.get(d, 0) + 1
        if t["R"] < 0:
            day_neg[d] = day_neg.get(d, 0.0) + t["R"]
        mk = (d.year, d.month)
        mo_r[mk] = mo_r.get(mk, 0.0) + t["R"]
    d0, d1 = dt.date(2021, 1, 1), dt.date(2026, 12, 31)
    arr_r, arr_n, arr_ht = [], [], []
    cur = d0
    while cur <= d1:
        if cur.weekday() < 5:
            arr_r.append(day_r.get(cur, 0.0))
            arr_n.append(day_neg.get(cur, 0.0))
            arr_ht.append(1 if day_cnt.get(cur, 0) > 0 else 0)
        cur += dt.timedelta(days=1)
    all_months = [(y, m) for y in range(2021, 2027) for m in range(1, 13)]
    arr_mo = np.array([mo_r.get(mk, 0.0) for mk in all_months], dtype=np.float64)
    return (
        np.array(arr_r, dtype=np.float64),
        np.array(arr_n, dtype=np.float64),
        np.array(arr_ht, dtype=np.int32),
        arr_mo,
    )


def ftmo_challenge_mc(daily_r, daily_neg, daily_ht, risk_pct, n_paths=10000, block_days=5, seed=42,
                      daily_guard=3.8, total_guard=8.0, ftmo_daily=5.0, ftmo_total=10.0,
                      max_days=252, min_trade_days=4):
    nd = len(daily_r)
    rng = np.random.default_rng(seed)
    n_blocks = (max_days + block_days - 1) // block_days
    starts = rng.integers(0, nd - block_days + 1, size=(n_paths, n_blocks))
    offs = np.arange(block_days)
    idx = (starts[:, :, None] + offs[None, None, :]).reshape(n_paths, -1)[:, :max_days]
    dr = daily_r[idx] * risk_pct
    dn = np.minimum(dr, daily_neg[idx] * risk_pct)
    ht = daily_ht[idx]
    cum_td = np.cumsum(ht, axis=1)

    raw_d5 = float(np.mean(np.any(-dn >= ftmo_daily, axis=1)) * 100.0)
    eq_prev = np.concatenate([np.full((n_paths, 1), 100.0), 100.0 + np.cumsum(dr, axis=1)[:, :-1]], axis=1)
    eq_intra_raw = eq_prev + dn
    raw_t10 = float(np.mean(np.any(eq_intra_raw <= 100.0 - ftmo_total, axis=1)) * 100.0)

    hit_g = (-dn >= daily_guard)
    grd_d_pct = float(np.mean(np.any(hit_g, axis=1)) * 100.0)
    step = np.where(hit_g, -(daily_guard + 0.20), dr)
    intra_g = np.where(hit_g, -(daily_guard + 0.20), dn)
    eq_end = 100.0 + np.cumsum(step, axis=1)
    eq_p = np.concatenate([np.full((n_paths, 1), 100.0), eq_end[:, :-1]], axis=1)
    eq_in = eq_p + intra_g
    pk = np.maximum.accumulate(np.concatenate([np.full((n_paths, 1), 100.0), eq_end], axis=1), axis=1)[:, :-1]
    dd_tr = 100.0 * (pk - eq_in) / pk
    max_dd = np.max(dd_tr, axis=1)
    grd_t_pct = float(np.mean(max_dd >= total_guard) * 100.0)

    # FTMO P1: +10% target & >=4 trading days, before daily 5% or static total 10% breach
    fail_p1 = (-intra_g >= ftmo_daily) | (eq_in <= 100.0 - ftmo_total)
    pass_p1 = (eq_end >= 110.0) & (cum_td >= min_trade_days)
    f_idx = np.where(np.any(fail_p1, axis=1), np.argmax(fail_p1, axis=1), max_days + 1)
    p_idx = np.where(np.any(pass_p1, axis=1), np.argmax(pass_p1, axis=1), max_days + 1)
    p1_ok = (p_idx < f_idx) & (p_idx < max_days)
    p1_days = p_idx[p1_ok] + 1
    p1_fail_days = f_idx[(f_idx < p_idx) & (f_idx < max_days)] + 1

    # FTMO P2: +5% target & >=4 trading days
    rng2 = np.random.default_rng(seed + 1)
    s2 = rng2.integers(0, nd - block_days + 1, size=(n_paths, n_blocks))
    i2 = (s2[:, :, None] + offs[None, None, :]).reshape(n_paths, -1)[:, :max_days]
    dr2 = daily_r[i2] * risk_pct
    dn2 = np.minimum(dr2, daily_neg[i2] * risk_pct)
    ht2 = daily_ht[i2]
    cum_td2 = np.cumsum(ht2, axis=1)
    h2 = (-dn2 >= daily_guard)
    st2 = np.where(h2, -(daily_guard + 0.20), dr2)
    in2 = np.where(h2, -(daily_guard + 0.20), dn2)
    e2 = 100.0 + np.cumsum(st2, axis=1)
    ep2 = np.concatenate([np.full((n_paths, 1), 100.0), e2[:, :-1]], axis=1)
    ein2 = ep2 + in2
    f2_cond = (-in2 >= ftmo_daily) | (ein2 <= 100.0 - ftmo_total)
    p2_cond = (e2 >= 105.0) & (cum_td2 >= min_trade_days)
    f2 = np.where(np.any(f2_cond, axis=1), np.argmax(f2_cond, axis=1), max_days + 1)
    p2 = np.where(np.any(p2_cond, axis=1), np.argmax(p2_cond, axis=1), max_days + 1)
    p2_ok = (p2 < f2) & (p2 < max_days)
    p2_days = p2[p2_ok] + 1
    p2_fail_days = f2[(f2 < p2) & (f2 < max_days)] + 1

    p1_prob = float(np.mean(p1_ok))
    p2_prob = float(np.mean(p2_ok))
    both_prob = p1_prob * p2_prob
    p1_med = float(np.median(p1_days)) if len(p1_days) else 999.0
    p1_p75 = float(np.percentile(p1_days, 75)) if len(p1_days) else 999.0
    p2_med = float(np.median(p2_days)) if len(p2_days) else 999.0
    p2_p75 = float(np.percentile(p2_days, 75)) if len(p2_days) else 999.0

    # Expected total trading days including retries (renewal theory)
    if both_prob > 0.05:
        d1_ok = float(np.mean(p1_days)) if len(p1_days) else 252.0
        d1_fl = float(np.mean(p1_fail_days)) if len(p1_fail_days) else 60.0
        d2_ok = float(np.mean(p2_days)) if len(p2_days) else 252.0
        d2_fl = float(np.mean(p2_fail_days)) if len(p2_fail_days) else 60.0
        exp_one_attempt_days = (
            (1.0 - p1_prob) * d1_fl
            + p1_prob * (1.0 - p2_prob) * (d1_ok + d2_fl)
            + both_prob * (d1_ok + d2_ok)
        )
        exp_total_days = exp_one_attempt_days / both_prob
    else:
        exp_total_days = 999.0

    return dict(
        raw_d5=raw_d5, raw_t10=raw_t10, grd_d=grd_d_pct, grd_t=grd_t_pct,
        dd_p95=float(np.percentile(max_dd, 95)), dd_p99=float(np.percentile(max_dd, 99)),
        wd_p99=float(np.percentile(np.max(-dn, axis=1), 99)),
        p1_pct=p1_prob * 100.0, p1_med=p1_med, p1_p75=p1_p75,
        p2_pct=p2_prob * 100.0, p2_med=p2_med, p2_p75=p2_p75,
        both_pct=both_prob * 100.0,
        tot_med=p1_med + p2_med,
        exp_att=(1.0 / both_prob) if both_prob > 0.01 else 99.0,
        exp_days=exp_total_days,
        yr_med=float(np.median(eq_end[:, -1] - 100.0)),
    )


def run_part_a_challenge(tc, log):
    log("=" * 155)
    log("PART A — STAGE 1: FTMO CHALLENGE FASTPASS ($100,000) 6Y 10,000-PATH MC (PRAGUE CE(S)T, DAILY=3.8%, MAXDD=8.0%, MIN 4D)")
    log("=" * 155)

    for cm in (1.0, 2.0):
        # CRITICAL: Use tc[1] (Flagship Penta, 1.0R) + tc[8] (Sniper Trio, 1.0R unweighted) with weights=0.50!
        fp_sub = group_by_sub(tc[(1, "XAUUSD", cm)])
        sc_sub = group_by_sub(tc[(8, "XAUUSD", cm)])
        apex_sub = dict(fp_sub)
        apex_sub.update(sc_sub)
        apex_w = {k: 1.0 for k in fp_sub}
        for k in sc_sub:
            apex_w[k] = 0.50

        log(f"\n--- COST {cm:.1f}x (WeekendClose=false) ---")
        log(
            f"  {'Strategy':15s} {'Cap':>4s} {'Risk':>5s} | {'RawD5':>6s} {'RawT10':>6s} {'DD95':>5s} {'DD99':>5s} | "
            f"{'P1%':>5s} {'P1m':>4s} {'P1p75':>5s} | {'P2%':>5s} {'P2m':>4s} {'P2p75':>5s} | "
            f"{'P1+2%':>5s} {'TotM':>4s} {'ExpD':>5s} {'Att':>4s}"
        )
        for nm, sd, wts in [
            ("Apex Hybrid [0]", apex_sub, apex_w),
            ("FlagshipPenta[1]", fp_sub, None),
        ]:
            for cap in (3.0, 4.0, 5.0, 0.0):
                trs = simulate_multi_portfolio(sd, cap=cap, weights=wts)["trades"]
                dr, dn, ht, _ = build_cest_daily_full(trs)
                cap_s = "OFF" if cap == 0.0 else f"{cap:.0f}R"
                for rk in (0.50, 0.65, 0.75, 0.85, 1.00):
                    mc = ftmo_challenge_mc(dr, dn, ht, rk, daily_guard=3.8, total_guard=8.0)
                    log(
                        f"  {nm:15s} {cap_s:>4s} {rk:4.2f}% | {mc['raw_d5']:5.2f}% {mc['raw_t10']:5.2f}% "
                        f"{mc['dd_p95']:4.2f}% {mc['dd_p99']:4.2f}% | "
                        f"{mc['p1_pct']:5.1f} {mc['p1_med']:3.0f}d {mc['p1_p75']:4.0f}d | "
                        f"{mc['p2_pct']:5.1f} {mc['p2_med']:3.0f}d {mc['p2_p75']:4.0f}d | "
                        f"{mc['both_pct']:5.1f} {mc['tot_med']:3.0f}d {mc['exp_days']:4.0f}d {mc['exp_att']:4.2f}"
                    )

    # WeekendClose=false vs true impact on top candidates (Base 1.0x)
    log("\n--- WEEKEND CLOSE IMPACT (Base 1.0x, Cap=4.0R & Cap=3.0R) ---")
    fp_sub = group_by_sub(tc[(1, "XAUUSD", 1.0)])
    sc_sub = group_by_sub(tc[(8, "XAUUSD", 1.0)])
    apex_sub = dict(fp_sub)
    apex_sub.update(sc_sub)
    apex_w = {k: 1.0 for k in fp_sub}
    for k in sc_sub:
        apex_w[k] = 0.50

    for nm, sd, wts, cap, rk in [
        ("Apex Hybrid [0]", apex_sub, apex_w, 4.0, 0.65),
        ("Apex Hybrid [0]", apex_sub, apex_w, 3.0, 0.75),
        ("FlagshipPenta[1]", fp_sub, None, 4.0, 0.75),
        ("FlagshipPenta[1]", fp_sub, None, 3.0, 0.85),
    ]:
        t_hold = simulate_multi_portfolio(sd, cap=cap, weights=wts)["trades"]
        t_wknd = filter_weekend_close(t_hold)
        mc_h = ftmo_challenge_mc(*build_cest_daily_full(t_hold)[:3], rk, daily_guard=3.8, total_guard=8.0)
        mc_w = ftmo_challenge_mc(*build_cest_daily_full(t_wknd)[:3], rk, daily_guard=3.8, total_guard=8.0)
        log(
            f"  {nm:15s} Cap={cap:.0f}R R={rk:.2f}% | HoldWknd: n={len(t_hold):4d} P1={mc_h['p1_med']:2.0f}d P2={mc_h['p2_med']:2.0f}d P1+2={mc_h['both_pct']:5.1f}% "
            f"| WkndClose: n={len(t_wknd):4d} P1={mc_w['p1_med']:2.0f}d P2={mc_w['p2_med']:2.0f}d P1+2={mc_w['both_pct']:5.1f}% (Delta P1={mc_w['p1_med']-mc_h['p1_med']:+.0f}d)"
        )


def run_part_b_funded(tc, log):
    log("\n" + "=" * 155)
    log("PART B — STAGE 2: FTMO FUNDED SAFE <1% ($100,000) 6Y 10,000-PATH MC (MAX_SAMEDIR=0.85%, CAP=3.0R, DAILY=3.5%, MAXDD=7.5%)")
    log("=" * 155)

    for cm in (1.0, 2.0):
        fp_sub = group_by_sub(tc[(1, "XAUUSD", cm)])
        sc_sub = group_by_sub(tc[(8, "XAUUSD", cm)])
        apex_sub = dict(fp_sub)
        apex_sub.update(sc_sub)
        apex_w = {k: 1.0 for k in fp_sub}
        for k in sc_sub:
            apex_w[k] = 0.50

        log(f"\n--- COST {cm:.1f}x (Cap=3.0R, MaxSameDir=0.85%, WeekendClose=true) ---")
        log(
            f"  {'Strategy':15s} {'Risk':>5s} {'SD_R':>5s} | {'n(6Y)':>5s} {'SkipSD':>6s} {'OppH%':>6s} | "
            f"{'RawD5':>6s} {'RawT10':>6s} {'DD95':>5s} {'DD99':>5s} | "
            f"{'MoMean':>6s} {'MoMed':>6s} {'PosMo%':>6s} {'YrMed':>6s}"
        )
        for nm, sd, wts in [
            ("Apex Hybrid [0]", apex_sub, apex_w),
            ("FlagshipPenta[1]", fp_sub, None),
        ]:
            for rk in (0.25, 0.30, 0.35):
                sd_r = 0.85 / rk
                sim = simulate_samedir_portfolio(sd, cap_total_r=3.0, max_samedir_r=sd_r, weights=wts)
                trs = filter_weekend_close(sim["trades"])
                dr, dn, ht, arr_mo = build_cest_daily_full(trs)
                mc = ftmo_challenge_mc(dr, dn, ht, rk, daily_guard=3.5, total_guard=7.5)
                mo_pct = arr_mo * rk
                log(
                    f"  {nm:15s} {rk:4.2f}% {sd_r:4.2f}R | {len(trs):5d} {sim['skipped_samedir']:6d} {sim['opp_hedge_pct']:5.1f}% | "
                    f"{mc['raw_d5']:5.2f}% {mc['raw_t10']:5.2f}% {mc['dd_p95']:4.2f}% {mc['dd_p99']:4.2f}% | "
                    f"{np.mean(mo_pct):+5.2f}% {np.median(mo_pct):+5.2f}% {100.0*np.mean(mo_pct>0):5.1f}% {mc['yr_med']:+5.1f}%"
                )


def analyze_htm_deals_2026(htm_path, dep=100000.0):
    """Parse MT5 .htm deals to compute exact 2026 P1 (+10%) & P2 (+5%) days and Opposite-Hedging Trade %."""
    if not os.path.exists(htm_path):
        return dict(p1_cal_d=None, p1_trd_d=None, p2_cal_d=None, p2_trd_d=None, opp_hedge_pct=0.0, opp_hedge_n=0, n_in=0)
    html = decode_mt5(htm_path)
    in_deals = False
    hdr = []
    # Track open positions by direction for opposite-hedging + daily equity progression for P1/P2
    open_buy = set()
    open_sell = set()
    opp_in = 0
    total_in = 0
    first_date = None
    p1_date = None
    p1_trd_days = set()
    p1_trd_cnt = None
    p2_date = None
    p2_trd_days = set()
    p2_trd_cnt = None
    p1_base = dep
    p2_base = None

    for m in re.finditer(r"<tr[^>]*>(.*?)</tr>", html, re.S | re.I):
        tds = [re.sub(r"<[^>]+>", "", x).strip() for x in re.findall(r"<t[dh][^>]*>(.*?)</t[dh]>", m.group(1), re.S | re.I)]
        if not tds:
            continue
        low = [x.lower() for x in tds]
        if "deal" in low and "direction" in low and "balance" in low:
            hdr = low
            in_deals = True
            continue
        if not in_deals or len(tds) < len(hdr):
            continue
        ts_s = tds[0]
        if not re.match(r"^\d{4}\.\d{2}\.\d{2}\s+\d{2}:\d{2}:\d{2}$", ts_s):
            continue
        t_dt = dt.datetime.strptime(ts_s, "%Y.%m.%d %H:%M:%S")
        d_day = t_dt.date()
        direction = tds[hdr.index("direction")].lower()
        dtype = tds[hdr.index("type")].lower() if "type" in hdr else ""
        oid = tds[hdr.index("order")] if "order" in hdr else ""
        bal_s = tds[hdr.index("balance")].replace(" ", "").replace("\xa0", "")
        bal = float(bal_s) if bal_s else None

        if direction == "in":
            total_in += 1
            if first_date is None:
                first_date = d_day
            if p1_date is None:
                p1_trd_days.add(d_day)
            elif p2_date is None:
                p2_trd_days.add(d_day)
            if dtype == "buy":
                if len(open_sell) > 0:
                    opp_in += 1
                open_buy.add(oid)
            elif dtype == "sell":
                if len(open_buy) > 0:
                    opp_in += 1
                open_sell.add(oid)
        elif direction == "out":
            # In MT5 deals table, an out deal of type "sell" closes a buy position and vice versa
            if dtype == "sell" and open_buy:
                open_buy.pop()
            elif dtype == "buy" and open_sell:
                open_sell.pop()
            if bal is not None and first_date is not None:
                if p1_date is None and bal >= p1_base * 1.10 and len(p1_trd_days) >= 4:
                    p1_date = d_day
                    p1_trd_cnt = len(p1_trd_days)
                    p2_base = bal
                elif p1_date is not None and p2_date is None and p2_base is not None:
                    if bal >= p2_base * 1.05 and len(p2_trd_days) >= 4:
                        p2_date = d_day
                        p2_trd_cnt = len(p2_trd_days)

    p1_cal = (p1_date - first_date).days + 1 if (p1_date and first_date) else None
    p2_cal = (p2_date - p1_date).days if (p2_date and p1_date) else None
    return dict(
        p1_cal_d=p1_cal, p1_trd_d=p1_trd_cnt,
        p2_cal_d=p2_cal, p2_trd_d=p2_trd_cnt,
        opp_hedge_pct=(100.0 * opp_in / total_in) if total_in else 0.0,
        opp_hedge_n=opp_in, n_in=total_in,
    )


def run_mt5_v126(name, sym, dep, exec_mode, from_date, to_date, inp_overrides):
    inp = dict(
        InpStrategy=0,
        InpLotMode=1,
        InpFixedLot=0.01,
        InpRiskPercent=1.0,
        InpDailyLossPct=0.0,
        InpMaxDrawdownPct=0.0,
        InpWeekendClose="false",
        InpHolidayGuard="true",
        InpMaxTotalPos=0,
        InpAllowOverlap="true",
        InpPortfolioRiskCap=0.0,
        InpGlobalRiskCap="false",
        InpMaxSameDirRiskPct=0.0,
        InpNewsFilter="true",
        InpNewsImpact=0,
        InpNewsBeforeMin=30,
        InpNewsAfterMin=30,
        InpTesterGmt=0,
        InpMaxSpreadPoints=300,
        InpSlippagePoints=50,
        InpMagic=909,
        InpShowDashboard="false",
        InpShowSignals="false",
    )
    inp.update(inp_overrides)
    ini = os.path.join(TMP_MT5, name + ".ini")
    cfg = [
        "[Tester]",
        "Expert=Quantum Neon v1.26.ex5",
        f"Symbol={sym}",
        "Period=M15",
        "Model=4",
        f"ExecutionMode={exec_mode}",
        f"FromDate={from_date}",
        f"ToDate={to_date}",
        f"Deposit={dep}",
        "Currency=USD",
        "Leverage=100",
        "Optimization=0",
        "ForwardMode=0",
        f"Report={name}",
        "ReplaceReport=1",
        "ShutdownTerminal=1",
        "Visual=0",
        "[TesterInputs]",
    ] + [f"{k}={v}" for k, v in inp.items()]
    open(ini, "w", encoding="utf-8").write("\n".join(cfg) + "\n")

    rp = os.path.join(DATA, name + ".htm")
    if os.path.exists(rp):
        os.remove(rp)
    t0 = time.time()
    try:
        p = subprocess.run([TERM, "/config:" + ini], timeout=420)
        rc = p.returncode
    except subprocess.TimeoutExpired:
        rc = -999
    el = time.time() - t0
    dst_htm = os.path.join(TMP_MT5, name + ".htm")
    if os.path.exists(rp):
        shutil.move(rp, dst_htm)
    rep = parse_htm_complete(dst_htm, float(dep))
    lg = parse_latest_tester_log()
    guard = parse_guard_line()
    wknd = count_weekends_held(dst_htm)
    wk_list = find_weekend_trades(dst_htm) if wknd > 0 else []
    hol_tr, hol_held, hol_det = audit_holiday_deals(dst_htm)
    d26 = analyze_htm_deals_2026(dst_htm, float(dep))
    rec = dict(
        name=name, sym=sym, dep=dep, delay=exec_mode, from_date=from_date, to_date=to_date,
        inputs=inp, rc=rc, sec=round(el, 1), rep=rep, log=lg, guard=guard,
        wknd=wknd, wk_list=wk_list, hol_trades=hol_tr, hol_held=hol_held, hol_det=hol_det[:8],
        d26=d26,
    )
    with open(JSONL_OUT, "a", encoding="utf-8") as f:
        f.write(json.dumps(rec) + "\n")
    return rec


def fmt_mt5(rec):
    rp = rec["rep"]
    lg = rec["log"]
    g = rec["guard"]
    d26 = rec["d26"]
    def gx(pat, default="n/a"):
        m = re.search(pat, g)
        return m.group(1) if m else default
    wdd = gx(r"worstDailyEqDD=([0-9.]+%)")
    preq = gx(r"peakReqDay=(\d+)")
    msim = gx(r"maxSimulOrd=(\d+)")
    popn = gx(r"peakOpenSameDir=([0-9.]+%)")
    pcmt = gx(r"peakCommitSameDir=([0-9.]+%)")
    p1s = f"{d26['p1_trd_d']}td/{d26['p1_cal_d']}cd" if d26["p1_trd_d"] else "N/A"
    p2s = f"{d26['p2_trd_d']}td/{d26['p2_cal_d']}cd" if d26["p2_trd_d"] else "N/A"
    line = (
        f"  {rec['name']:32s} | {rec['sym']:7s} ${rec['dep']:6d} D={rec['delay']:3d} | "
        f"Tr={rp['trades']:4d} WR={rp['wr']:4.1f}% PF={rp['pf']:4.2f} "
        f"Net=${rp['net']:+10.2f} ({rp['ret_pct']:+6.1f}%) EqDD={rp['eq_dd_max_pct']:5.2f}% "
        f"WDay={wdd:>6s} | P1={p1s:>9s} P2={p2s:>9s} | "
        f"OpenSD={popn:>5s} CmtSD={pcmt:>5s} ReqD={preq:>4s} MaxO={msim:>2s} "
        f"OppH={d26['opp_hedge_pct']:4.1f}% Wknd={rec['wknd']} HolH={rec['hol_held']} Crit={lg['crit_cnt']} ({rec['sec']}s)"
    )
    if g:
        line += f"\n      -> {g}"
    if rec["wk_list"]:
        line += f"\n      -> WKND_TRADES: {rec['wk_list']}"
    return line


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--mc-only", action="store_true", help="Run Part A & Part B Monte Carlo only")
    ap.add_argument("--chal-strat", type=int, default=1, help="Stage 1 FastPass strategy enum")
    ap.add_argument("--chal-risk", type=float, default=0.75, help="Stage 1 FastPass risk %")
    ap.add_argument("--chal-cap", type=float, default=4.0, help="Stage 1 FastPass portfolio cap R")
    ap.add_argument("--fund-penta-risk", type=float, default=0.30, help="Stage 2 Penta risk %")
    ap.add_argument("--fund-apex-risk", type=float, default=0.30, help="Stage 2 Apex risk %")
    args = ap.parse_args()

    tc_path = os.path.join(_LAB, "phase9", "data", "v125_trades_cache.pkl")
    tc = pickle.load(open(tc_path, "rb"))

    lines = []
    def log(s=""):
        lines.append(s)
        print(s, flush=True)

    run_part_a_challenge(tc, log)
    run_part_b_funded(tc, log)

    if args.mc_only:
        open(TXT_OUT, "w", encoding="utf-8").write("\n".join(lines) + "\n")
        print(f"\n[MC-ONLY] Saved -> {TXT_OUT}", flush=True)
        return

    if os.path.exists(JSONL_OUT):
        os.remove(JSONL_OUT)

    log("\n" + "=" * 155)
    log("PART C — MT5 STRATEGY TESTER CLI (Model=4 REAL TICKS 2026.01.02..2026.12.29, Quantum Neon v1.26.ex5)")
    log("=" * 155)
    cases = [
        # 1. Personal MaxProfit ($10K) 100.00% cent-for-cent non-regression vs v1.25
        ("v126_pers_hol_on_d100", "XAUUSD+", 10000, 100, "2026.01.02", "2026.12.29",
         dict(InpStrategy=0, InpRiskPercent=1.0, InpPortfolioRiskCap=0.0, InpMaxSameDirRiskPct=0.0,
              InpHolidayGuard="true", InpWeekendClose="false")),
        ("v126_pers_hol_on_drnd", "XAUUSD+", 10000, -1, "2026.01.02", "2026.12.29",
         dict(InpStrategy=0, InpRiskPercent=1.0, InpPortfolioRiskCap=0.0, InpMaxSameDirRiskPct=0.0,
              InpHolidayGuard="true", InpWeekendClose="false")),
        # 2. Stage 1: FTMO Challenge FastPass ($100K) — Winner (Wknd=false) 100ms & Random + Wknd=true ablation
        ("v126_chal_fast_d100", "XAUUSD+", 100000, 100, "2026.01.02", "2026.12.29",
         dict(InpStrategy=args.chal_strat, InpRiskPercent=args.chal_risk, InpPortfolioRiskCap=args.chal_cap,
              InpMaxSameDirRiskPct=0.0, InpDailyLossPct=3.8, InpMaxDrawdownPct=8.0,
              InpHolidayGuard="true", InpWeekendClose="false", InpNewsFilter="true")),
        ("v126_chal_fast_drnd", "XAUUSD+", 100000, -1, "2026.01.02", "2026.12.29",
         dict(InpStrategy=args.chal_strat, InpRiskPercent=args.chal_risk, InpPortfolioRiskCap=args.chal_cap,
              InpMaxSameDirRiskPct=0.0, InpDailyLossPct=3.8, InpMaxDrawdownPct=8.0,
              InpHolidayGuard="true", InpWeekendClose="false", InpNewsFilter="true")),
        ("v126_chal_fast_wknd_on_d100", "XAUUSD+", 100000, 100, "2026.01.02", "2026.12.29",
         dict(InpStrategy=args.chal_strat, InpRiskPercent=args.chal_risk, InpPortfolioRiskCap=args.chal_cap,
              InpMaxSameDirRiskPct=0.0, InpDailyLossPct=3.8, InpMaxDrawdownPct=8.0,
              InpHolidayGuard="true", InpWeekendClose="true", InpNewsFilter="true")),
        # 3. Stage 2: FTMO Funded Safe <1% ($100K) — Flagship Penta [1] vs Apex Hybrid [0]
        ("v126_fund_penta_sd85_d100", "XAUUSD+", 100000, 100, "2026.01.02", "2026.12.29",
         dict(InpStrategy=1, InpRiskPercent=args.fund_penta_risk, InpPortfolioRiskCap=3.0,
              InpMaxSameDirRiskPct=0.85, InpDailyLossPct=3.5, InpMaxDrawdownPct=7.5,
              InpHolidayGuard="true", InpWeekendClose="true", InpNewsFilter="true")),
        ("v126_fund_penta_sd85_drnd", "XAUUSD+", 100000, -1, "2026.01.02", "2026.12.29",
         dict(InpStrategy=1, InpRiskPercent=args.fund_penta_risk, InpPortfolioRiskCap=3.0,
              InpMaxSameDirRiskPct=0.85, InpDailyLossPct=3.5, InpMaxDrawdownPct=7.5,
              InpHolidayGuard="true", InpWeekendClose="true", InpNewsFilter="true")),
        ("v126_fund_apex_sd85_d100", "XAUUSD+", 100000, 100, "2026.01.02", "2026.12.29",
         dict(InpStrategy=0, InpRiskPercent=args.fund_apex_risk, InpPortfolioRiskCap=3.0,
              InpMaxSameDirRiskPct=0.85, InpDailyLossPct=3.5, InpMaxDrawdownPct=7.5,
              InpHolidayGuard="true", InpWeekendClose="true", InpNewsFilter="true")),
        ("v126_fund_apex_sd85_drnd", "XAUUSD+", 100000, -1, "2026.01.02", "2026.12.29",
         dict(InpStrategy=0, InpRiskPercent=args.fund_apex_risk, InpPortfolioRiskCap=3.0,
              InpMaxSameDirRiskPct=0.85, InpDailyLossPct=3.5, InpMaxDrawdownPct=7.5,
              InpHolidayGuard="true", InpWeekendClose="true", InpNewsFilter="true")),
        # 4. Unmentioned variant: Sniper Convex Penta [7] (Stop+Limit+Market) with SameDirRiskPct=0.85
        ("v126_var_sniper7_sd85_q4", "XAUUSD+", 100000, 100, "2026.10.01", "2026.12.29",
         dict(InpStrategy=7, InpRiskPercent=0.35, InpPortfolioRiskCap=3.0,
              InpMaxSameDirRiskPct=0.85, InpDailyLossPct=3.5, InpMaxDrawdownPct=7.5,
              InpHolidayGuard="true", InpWeekendClose="true", InpNewsFilter="true")),
    ]

    for nm, sym, dep, em, fd, td, ov in cases:
        rec = run_mt5_v126(nm, sym, dep, em, fd, td, ov)
        log(fmt_mt5(rec))

    open(TXT_OUT, "w", encoding="utf-8").write("\n".join(lines) + "\n")
    print(f"\nSaved -> {TXT_OUT}", flush=True)


if __name__ == "__main__":
    main()
