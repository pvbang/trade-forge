#!/usr/bin/env python3
"""Quantum Neon v1.25 — FTMO $100,000 Shootout (6Y 10k-Path MC + MT5 Model=4 Real Ticks 2026).

Part A: 6-Year Python 10,000-Path Prague CE(S)T Block-Bootstrap MC on $100,000 (Cap=3.0R, Base 1.0x & Stress 2.0x)
  - Apex Hybrid (Enum 0) @ Risk 0.25% & 0.30%
  - Flagship Penta (Enum 1) @ Risk 0.25% & 0.30%

Part B: Real MT5 Strategy Tester CLI (Model=4 Real Ticks 2026.01.02..2026.12.29, Quantum Neon v1.25.ex5)
  - Personal $10,000 HolidayGuard ON vs OFF (100ms & Random)
  - FTMO $100,000 Shootout: Apex Hybrid (0) @ 0.25% & 0.30% vs Flagship Penta (1) @ 0.30% (100ms & Random)
  - Crypto ETHUSD Sniper Convex Trio (8) probe verifying Crypto spread patch & 24/7 holiday exemption

Saves -> research/lab/phase10/results/v125_ftmo_100k_shootout.{txt,jsonl}
"""
import datetime as dt
import glob
import json
import os
import pickle
import re
import shutil
import subprocess
import sys
import time
import numpy as np

_THIS = os.path.dirname(os.path.abspath(__file__))
_P10 = os.path.dirname(_THIS)
_LAB = os.path.dirname(_P10)
_ROOT = os.path.dirname(os.path.dirname(_LAB))
sys.path.insert(0, _THIS)
sys.path.insert(0, os.path.join(_LAB, "phase9", "scripts"))
sys.path.insert(0, os.path.join(_LAB, "phase8", "scripts"))
sys.path.insert(0, os.path.join(_LAB, "phase6", "scripts"))

from p8lib import simulate_multi_portfolio
from p8_ftmo_mc_sizing import build_cest_daily, ftmo_mc_vec
from v119_mvp_tournament import TERM, DATA, decode_mt5
from v122_mt5_verify import count_weekends_held
from v124_mt5_fair_benchmark import parse_htm_complete, parse_latest_tester_log
from p10_drill4_ftmo_and_mt5 import find_weekend_trades, parse_guard_line
from v125_holiday_audit import days_from_civil, compute_utc_day

P10_RES = os.path.join(_P10, "results")
os.makedirs(P10_RES, exist_ok=True)
TMP_MT5 = os.path.join(os.environ.get("TEMP", r"C:\Users\phanv\AppData\Local\Temp"), "qn_v125_mt5")
os.makedirs(TMP_MT5, exist_ok=True)

TXT_OUT = os.path.join(P10_RES, "v125_ftmo_100k_shootout.txt")
JSONL_OUT = os.path.join(P10_RES, "v125_ftmo_100k_shootout.jsonl")


def is_us_dst(t):
    if 3 < t.month < 11:
        return True
    if t.month < 3 or t.month > 11:
        return False
    first_dow = (dt.date(t.year, t.month, 1).weekday() + 1) % 7  # 0=Sun
    sun1 = 1 + ((7 - first_dow) % 7)
    sun = (sun1 + 7) if t.month == 3 else sun1
    if t.day == sun:
        return (t.hour >= 2) if t.month == 3 else (t.hour < 2)
    return (t.day > sun) if t.month == 3 else (t.day < sun)


def vantage_srv_to_utc(t):
    off_h = 3 if is_us_dst(t) else 2
    return t - dt.timedelta(hours=off_h)


def audit_holiday_deals(htm_path):
    """Return (holiday_trades_opened_in_L2_pause, holiday_held_across_full_closure, details)."""
    if not os.path.exists(htm_path):
        return 0, 0, []
    html = decode_mt5(htm_path)
    in_deals = False
    hdr = []
    opens = {}
    hol_trades = 0
    hol_held = 0
    details = []
    for m in re.finditer(r"<tr[^>]*>(.*?)</tr>", html, re.S | re.I):
        tds = [re.sub(r"<[^>]+>", "", x).strip() for x in re.findall(r"<t[dh][^>]*>(.*?)</t[dh]>", m.group(1), re.S | re.I)]
        if not tds:
            continue
        low = [x.lower() for x in tds]
        if "deal" in low and "direction" in low and "order" in low:
            hdr = low
            in_deals = True
            continue
        if not in_deals or len(tds) < len(hdr):
            continue
        ts_s = tds[0]
        if not re.match(r"^\d{4}\.\d{2}\.\d{2}\s+\d{2}:\d{2}:\d{2}$", ts_s):
            continue
        t_srv = dt.datetime.strptime(ts_s, "%Y.%m.%d %H:%M:%S")
        t_utc = vantage_srv_to_utc(t_srv)
        d = tds[hdr.index("direction")].lower()
        cmt = tds[hdr.index("comment")] if "comment" in hdr else ""
        oid = tds[hdr.index("order")]
        if d == "in":
            opens[oid] = (t_utc, cmt)
            z = days_from_civil(t_utc.year, t_utc.month, t_utc.day)
            nm, ps, pe, ec, pf, fc = compute_utc_day(z)
            sec = t_utc.hour * 3600 + t_utc.minute * 60 + t_utc.second
            if ps >= 0 and ps <= sec < pe:
                hol_trades += 1
                details.append(f"L2_ENTRY:{t_utc.strftime('%Y-%m-%d %H:%M')}UTC({nm})[{cmt}]")
        elif d == "out" and opens:
            k0 = next(iter(opens))
            t0, c0 = opens.pop(k0)
            cur = t0.date()
            while cur < t_utc.date():
                cur += dt.timedelta(days=1)
                z = days_from_civil(cur.year, cur.month, cur.day)
                nm, ps, pe, ec, pf, fc = compute_utc_day(z)
                if fc and cur < t_utc.date():
                    hol_held += 1
                    details.append(f"HOL_HELD:{t0.strftime('%Y-%m-%d %H:%M')}->{t_utc.strftime('%Y-%m-%d %H:%M')}({nm})[{c0}]")
                    break
    return hol_trades, hol_held, details


def run_mt5_v125(name, sym, dep, exec_mode, from_date, to_date, inp_overrides):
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
        "Expert=Quantum Neon v1.25.ex5",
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
    rec = dict(
        name=name, sym=sym, dep=dep, delay=exec_mode, from_date=from_date, to_date=to_date,
        inputs=inp, rc=rc, sec=round(el, 1), rep=rep, log=lg, guard=guard,
        wknd=wknd, wk_list=wk_list, hol_trades=hol_tr, hol_held=hol_held, hol_det=hol_det[:8],
    )
    with open(JSONL_OUT, "a", encoding="utf-8") as f:
        f.write(json.dumps(rec) + "\n")
    return rec


def run_part_a_mc(log):
    log("=" * 145)
    log("PART A — 6-YEAR PYTHON 10,000-PATH FTMO $100,000 MONTE CARLO (PRAGUE CE(S)T DAYS, CAP=3.0R, ADVERSE INTRADAY ORDER, 252d)")
    log("=" * 145)
    tc_path = os.path.join(_LAB, "phase9", "data", "v124_trades_cache.pkl")
    tc = pickle.load(open(tc_path, "rb"))

    def group_by_sub(tr_list):
        d = {}
        for t in tr_list:
            d.setdefault(t["sub_engine"], []).append(t)
        return d

    for cm in (1.0, 2.0):
        fp_sub = group_by_sub(tc[(0, "XAUUSD", cm)])   # v1.24 Enum 0 = Flagship Penta (Cap OFF)
        sc_sub = group_by_sub(tc[(7, "XAUUSD", cm)])   # v1.24 Enum 7 = Sniper Convex Trio (Cap OFF, unweighted 1.0R)
        apex_sub = dict(fp_sub)
        apex_sub.update(sc_sub)
        apex_w = {k: 1.0 for k in fp_sub}
        for k in sc_sub:
            apex_w[k] = 0.50

        fp_c3 = simulate_multi_portfolio(fp_sub, cap=3.0)["trades"]
        ap_c3 = simulate_multi_portfolio(apex_sub, cap=3.0, weights=apex_w)["trades"]

        log(f"\n--- COST {cm:.1f}x (Cap = 3.0R) ---")
        log(f"  {'Candidate (v1.25 Enum)':28s} | {'n(6Y)':>5s} {'HistWD':>7s} {'HistNeg':>7s} | {'RawD5':>6s} {'RawT10':>6s} | {'G3.5%':>6s} {'DD95':>5s} {'DD99':>5s} {'WD99':>5s} | {'P1%':>5s} {'P1d':>4s} {'P2%':>5s} {'P2d':>4s} {'P1+2%':>5s} {'YrMed':>6s}")
        for nm, trs, risks in [
            ("Apex Hybrid [Enum 0]", ap_c3, [0.25, 0.30]),
            ("Flagship Penta [Enum 1]", fp_c3, [0.25, 0.30]),
        ]:
            dr, dn = build_cest_daily(trs)
            for rk in risks:
                mc = ftmo_mc_vec(dr, dn, rk, n_paths=10000, block_days=5, seed=42,
                                 daily_guard=3.5, total_guard=7.5, ftmo_daily=5.0, ftmo_total=10.0, max_days=252)
                lbl = f"{nm} R={rk:.2f}%"
                log(
                    f"  {lbl:28s} | {len(trs):5d} {np.min(dr)*rk:+6.2f}% {np.min(dn)*rk:+6.2f}% | "
                    f"{mc['raw_d5']:5.2f}% {mc['raw_t10']:5.2f}% | "
                    f"{mc['grd_d']:5.2f}% {mc['dd_p95']:4.2f}% {mc['dd_p99']:4.2f}% {mc['wd_p99']:4.2f}% | "
                    f"{mc['p1_pct']:5.1f} {mc['p1_med']:3.0f}d {mc['p2_pct']:5.1f} {mc['p2_med']:3.0f}d {mc['both_pct']:5.1f} {mc['yr_med']:+5.1f}%"
                )


def fmt_mt5(rec):
    rp = rec["rep"]
    lg = rec["log"]
    wdd_m = re.search(r"worstDailyEqDD=([0-9.]+%)", rec["guard"])
    wdd = wdd_m.group(1) if wdd_m else "n/a"
    line = (
        f"  {rec['name']:30s} | {rec['sym']:7s} ${rec['dep']:6d} D={rec['delay']:3d} | "
        f"Tr={rp['trades']:4d} WR={rp['wr']:4.1f}% PF={rp['pf']:4.2f} "
        f"Net=${rp['net']:+10.2f} ({rp['ret_pct']:+6.1f}%) EqDD={rp['eq_dd_max_pct']:5.2f}% "
        f"WDay={wdd:>6s} 0.01={rp['minlot_pct']:4.1f}% "
        f"Wknd={rec['wknd']} HolH={rec['hol_held']} HolTr={rec['hol_trades']} Crit={lg['crit_cnt']} ({rec['sec']}s)"
    )
    if rec["guard"]:
        line += f"\n      -> {rec['guard']}"
    if rec["wk_list"]:
        line += f"\n      -> WKND_TRADES: {rec['wk_list']}"
    if rec["hol_det"]:
        line += f"\n      -> HOL_DETAILS: {rec['hol_det']}"
    return line


def main():
    if os.path.exists(JSONL_OUT):
        os.remove(JSONL_OUT)
    lines = []
    def log(s=""):
        lines.append(s)
        print(s, flush=True)

    run_part_a_mc(log)

    log("\n" + "=" * 145)
    log("PART B — MT5 STRATEGY TESTER CLI (Model=4 REAL TICKS 2026.01.02..2026.12.29, Quantum Neon v1.25.ex5)")
    log("=" * 145)
    cases = [
        # 1. Personal $10,000 HolidayGuard ON vs OFF
        ("v125_pers_hol_on_d100",       "XAUUSD+",  10000, 100, "2026.01.02", "2026.12.29",
         dict(InpStrategy=0, InpRiskPercent=1.0, InpPortfolioRiskCap=0.0, InpHolidayGuard="true", InpWeekendClose="false")),
        ("v125_pers_hol_off_d100",      "XAUUSD+",  10000, 100, "2026.01.02", "2026.12.29",
         dict(InpStrategy=0, InpRiskPercent=1.0, InpPortfolioRiskCap=0.0, InpHolidayGuard="false", InpWeekendClose="false")),
        ("v125_pers_hol_on_drnd",       "XAUUSD+",  10000,  -1, "2026.01.02", "2026.12.29",
         dict(InpStrategy=0, InpRiskPercent=1.0, InpPortfolioRiskCap=0.0, InpHolidayGuard="true", InpWeekendClose="false")),
        # 2. FTMO $100,000 Shootout: Apex Hybrid (0) @ 0.25% & 0.30% vs Flagship Penta (1) @ 0.30%
        ("v125_ftmo100k_apex_r25_d100", "XAUUSD+", 100000, 100, "2026.01.02", "2026.12.29",
         dict(InpStrategy=0, InpRiskPercent=0.25, InpPortfolioRiskCap=3.0, InpDailyLossPct=3.5, InpMaxDrawdownPct=7.5, InpHolidayGuard="true", InpWeekendClose="true")),
        ("v125_ftmo100k_apex_r25_drnd", "XAUUSD+", 100000,  -1, "2026.01.02", "2026.12.29",
         dict(InpStrategy=0, InpRiskPercent=0.25, InpPortfolioRiskCap=3.0, InpDailyLossPct=3.5, InpMaxDrawdownPct=7.5, InpHolidayGuard="true", InpWeekendClose="true")),
        ("v125_ftmo100k_apex_r30_d100", "XAUUSD+", 100000, 100, "2026.01.02", "2026.12.29",
         dict(InpStrategy=0, InpRiskPercent=0.30, InpPortfolioRiskCap=3.0, InpDailyLossPct=3.5, InpMaxDrawdownPct=7.5, InpHolidayGuard="true", InpWeekendClose="true")),
        ("v125_ftmo100k_apex_r30_drnd", "XAUUSD+", 100000,  -1, "2026.01.02", "2026.12.29",
         dict(InpStrategy=0, InpRiskPercent=0.30, InpPortfolioRiskCap=3.0, InpDailyLossPct=3.5, InpMaxDrawdownPct=7.5, InpHolidayGuard="true", InpWeekendClose="true")),
        ("v125_ftmo100k_penta_r30_d100","XAUUSD+", 100000, 100, "2026.01.02", "2026.12.29",
         dict(InpStrategy=1, InpRiskPercent=0.30, InpPortfolioRiskCap=3.0, InpDailyLossPct=3.5, InpMaxDrawdownPct=7.5, InpHolidayGuard="true", InpWeekendClose="true")),
        ("v125_ftmo100k_penta_r30_drnd","XAUUSD+", 100000,  -1, "2026.01.02", "2026.12.29",
         dict(InpStrategy=1, InpRiskPercent=0.30, InpPortfolioRiskCap=3.0, InpDailyLossPct=3.5, InpMaxDrawdownPct=7.5, InpHolidayGuard="true", InpWeekendClose="true")),
        # 3. Unmentioned variant: ETHUSD Crypto spread patch & 24/7 holiday exemption
        ("v125_eth_sctrio_hol_on_d100", "ETHUSD",   10000, 100, "2026.10.01", "2026.12.29",
         dict(InpStrategy=8, InpRiskPercent=0.50, InpPortfolioRiskCap=0.0, InpMaxSpreadPoints=0, InpHolidayGuard="true", InpWeekendClose="false")),
    ]

    for nm, sym, dep, em, fd, td, ov in cases:
        rec = run_mt5_v125(nm, sym, dep, em, fd, td, ov)
        log(fmt_mt5(rec))

    open(TXT_OUT, "w", encoding="utf-8").write("\n".join(lines) + "\n")
    print(f"\nSaved -> {TXT_OUT}", flush=True)


if __name__ == "__main__":
    main()
