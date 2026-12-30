#!/usr/bin/env python3
"""Quantum Neon v1.24 — Fair Apples-to-Apples MT5 Strategy Tester (Model=4 Real Ticks) Benchmark.

Fixed uniform benchmark protocol across ALL 20 strategies (Enum 0..19):
  - Period: 2026.01.02 -> 2026.12.24, Deposit=$10,000, M15, Model=4 (Every tick based on real ticks)
  - Uniform settings: InpAllowOverlap=true, InpNewsFilter=false, InpWeekendClose=false,
    InpDailyLossPct=0.0, InpMaxDrawdownPct=0.0, InpMaxTotalPos=0, InpGlobalRiskCap=false,
    InpTesterGmt=0, InpSlippagePoints=50, InpMagic=909
  - Symbols: XAUUSD+ (MaxSpread=300) for Gold (0..12, 16..19); NAS100 (MaxSpread=0) for 13, 15;
    BTCUSD (MaxSpread=0) for 14.
  - Sizing: Fixed Lot (InpLotMode=0, configurable --fixed-lot) AND Risk 1.0% (InpLotMode=1)
  - RiskCap: Cap OFF (0.0) for all 20; Cap 6.0R for 5 multi-engine portfolios (+ Reaper Safe probe)
  - Latency: 10 ms (ExecutionMode=10), 100 ms (ExecutionMode=100), Random delay (ExecutionMode=-1)

Resumable JSONL checkpoint -> research/lab/phase9/results/v124_mt5_fair_results.jsonl
Archived HTML reports      -> research/lab/phase9/results/v124_htm/<run>.htm
"""
import argparse
import datetime as dt
import glob
import json
import os
import re
import shutil
import subprocess
import sys
import time

_THIS = os.path.dirname(os.path.abspath(__file__))
_LAB = os.path.dirname(os.path.dirname(_THIS))
_ROOT = os.path.dirname(os.path.dirname(_LAB))
sys.path.insert(0, os.path.join(_LAB, "phase6", "scripts"))
from v119_mvp_tournament import TERM, DATA, decode_mt5

MQ5_PATH = os.path.join(_ROOT, "ea", "QuantumNeon", "Quantum Neon v1.24.mq5")
RES_DIR = os.path.join(os.path.dirname(_THIS), "results")
HTM_DIR = os.path.join(RES_DIR, "v124_htm")
JSONL_PATH = os.path.join(RES_DIR, "v124_mt5_fair_results.jsonl")
TMP_DIR = os.path.join(os.environ.get("TEMP", r"C:\Users\phanv\AppData\Local\Temp"), "qn_v124_fair")
for _d in (RES_DIR, HTM_DIR, TMP_DIR):
    os.makedirs(_d, exist_ok=True)

# Authoritative 20-strategy v1.24 table: (id, enum, short_name, group, symbol, max_spread)
STRATEGIES_V124 = [
    (0,  "QN_STRAT_FLAGSHIP_PENTA",      "Flagship Penta",        "FLAGSHIP",     "XAUUSD+", 300),
    (1,  "QN_STRAT_FLAGSHIP_TRIO",       "Flagship Trio",         "FLAGSHIP",     "XAUUSD+", 300),
    (2,  "QN_STRAT_COMBO_SAFE",          "ComboSafe Clean",       "FLAGSHIP",     "XAUUSD+", 300),
    (3,  "QN_STRAT_HIWR_V2",             "HiWR v2",               "FLAGSHIP",     "XAUUSD+", 300),
    (4,  "QN_STRAT_REAPER_SAFE",         "Reaper Safe",           "FLAGSHIP",     "XAUUSD+", 300),
    (5,  "QN_STRAT_TITAN_H1",            "Titan H1 Breakout",     "FLAGSHIP",     "XAUUSD+", 300),
    (6,  "QN_STRAT_SNIPER_CONVEX_PENTA", "Sniper Convex Penta",   "SNIPER",       "XAUUSD+", 300),
    (7,  "QN_STRAT_SNIPER_CONVEX_TRIO",  "Sniper Convex Trio",    "SNIPER",       "XAUUSD+", 300),
    (8,  "QN_STRAT_APEX_HYBRID",         "Apex Hybrid",           "HYBRID",       "XAUUSD+", 300),
    (9,  "QN_STRAT_UBS_STRICT",          "UBS-ATR Strict",        "ATR_ADAPT",    "XAUUSD+", 300),
    (10, "QN_STRAT_UBS_ACTIVE",          "UBS-ATR Active",        "ATR_ADAPT",    "XAUUSD+", 300),
    (11, "QN_STRAT_IRON_STOPS",          "Iron Stops",            "SWING_MULTI",  "XAUUSD+", 300),
    (12, "QN_STRAT_TREND_PULLBACK",      "Trend Pullback ATR",    "SWING_MULTI",  "XAUUSD+", 300),
    (13, "QN_STRAT_IDX_MR_RSI2",         "US Index D1 RSI(2) MR", "SWING_MULTI",  "NAS100",    0),
    (14, "QN_STRAT_CRYPTO_H4_CTA",       "Crypto H4 Donchian CTA","SWING_MULTI",  "BTCUSD",    0),
    (15, "QN_STRAT_GLOBAL_D1_CTA",       "Global D1 Donchian CTA","SWING_MULTI",  "NAS100",    0),
    (16, "QN_STRAT_BREAKOUT_DUO",        "Breakout Duo",          "LEGACY_SCALP", "XAUUSD+", 300),
    (17, "QN_STRAT_BREAKOUT_MATRIX",     "Breakout Matrix",       "LEGACY_SCALP", "XAUUSD+", 300),
    (18, "QN_STRAT_H1_PIVOT_SCALPER",    "H1 Pivot Scalper",      "LEGACY_SCALP", "XAUUSD+", 300),
    (19, "QN_STRAT_TRIPLE_PIVOT",        "Triple Pivot Scalper",  "LEGACY_SCALP", "XAUUSD+", 300),
]
STRAT_BY_ID = {row[0]: row for row in STRATEGIES_V124}

BASE_FAIR_INP = dict(
    InpStrategy=0,
    InpLotMode=1,
    InpFixedLot=0.10,
    InpRiskPercent=1.0,
    InpDailyLossPct=0.0,
    InpMaxDrawdownPct=0.0,
    InpWeekendClose="false",
    InpMaxTotalPos=0,
    InpAllowOverlap="true",
    InpPortfolioRiskCap=0.0,
    InpGlobalRiskCap="false",
    InpNewsFilter="false",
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

DELAYS = [
    ("d10", 10),
    ("d100", 100),
    ("drnd", -1),
]


def verify_mq5_enum_contract():
    src = open(MQ5_PATH, "r", encoding="utf-8").read()
    m = re.search(r"enum\s+ENUM_QN_STRATEGY\s*\{(.*?)\};", src, re.S)
    assert m, f"ENUM_QN_STRATEGY not found in {MQ5_PATH}"
    parsed = {int(em.group(2)): em.group(1) for em in re.finditer(r"(QN_STRAT_\w+)\s*=\s*(\d+)", m.group(1))}
    assert len(parsed) == 20 and sorted(parsed.keys()) == list(range(20)), f"Bad enum keys: {parsed}"
    for sid, ename, *_ in STRATEGIES_V124:
        assert parsed[sid] == ename, f"Enum mismatch at {sid}: script={ename} vs mq5={parsed[sid]}"


def build_run_specs(fixed_lot):
    runs = []

    def _add(name, grp, sid, sizing, cap, exec_mode, overrides=None):
        _, ename, sname, sgrp, sym, max_sp = STRAT_BY_ID[sid]
        inp = dict(BASE_FAIR_INP)
        inp["InpStrategy"] = sid
        inp["InpMaxSpreadPoints"] = max_sp
        inp["InpPortfolioRiskCap"] = cap
        if sizing == "fixed":
            inp["InpLotMode"] = 0
            inp["InpFixedLot"] = fixed_lot
            inp["InpRiskPercent"] = 1.0
        else:
            inp["InpLotMode"] = 1
            inp["InpFixedLot"] = 0.01
            inp["InpRiskPercent"] = 1.0
        if overrides:
            inp.update(overrides)
        runs.append(dict(
            name=name, group=grp, strat_id=sid, enum=ename, strat_name=sname,
            strat_group=sgrp, sym=sym, sizing=sizing, fixed_lot=(fixed_lot if sizing == "fixed" else 0.0),
            risk_pct=float(inp["InpRiskPercent"]), cap=float(cap), exec_mode=int(exec_mode),
            inputs=inp,
        ))

    # Pre-flight verification (5 runs): v1.23 non-regression + 10ms delay check + fixed-lot safety probe
    _add("pf_nonreg_penta_v123", "preflight", 0, "risk1", 0.0, 100, dict(InpNewsFilter="true"))
    _add("pf_nonreg_sctrio_v123", "preflight", 7, "risk1", 4.0, 100, dict(InpNewsFilter="true"))
    _add("pf_delay10_titan", "preflight", 5, "risk1", 0.0, 10)
    _add(f"pf_fixlot{int(round(fixed_lot*100)):02d}_apex", "preflight", 8, "fixed", 0.0, 100)
    _add(f"pf_fixlot{int(round(fixed_lot*100)):02d}_triple", "preflight", 19, "fixed", 0.0, 100)

    # Batch M1: 5 Multi-Engine Portfolios (0, 1, 6, 7, 8) x 2 sizing x 2 caps (OFF, 6R) x 3 delays = 60 runs
    for sid in (0, 1, 6, 7, 8):
        for sizing in ("fixed", "risk1"):
            for cap_tag, cap_val in (("c0", 0.0), ("c6", 6.0)):
                for d_tag, d_val in DELAYS:
                    _add(f"v124_s{sid:02d}_{sizing}_{cap_tag}_{d_tag}", "m1_portfolios", sid, sizing, cap_val, d_val)

    # Batch M2: 7 Single-Engine Top Contenders (2, 3, 4, 5, 9, 10, 11) x 2 sizing x Cap OFF x 3 delays = 42 runs
    # + 1 Reaper Safe (4) Cap 6R probe @ risk1 100ms
    for sid in (2, 3, 4, 5, 9, 10, 11):
        for sizing in ("fixed", "risk1"):
            for d_tag, d_val in DELAYS:
                _add(f"v124_s{sid:02d}_{sizing}_c0_{d_tag}", "m2_top_single", sid, sizing, 0.0, d_val)
    _add("v124_s04_risk1_c6_d100", "m2_top_single", 4, "risk1", 6.0, 100)

    # Batch M3: Remaining 8 Strategies (12, 13, 14, 15, 16, 17, 18, 19) x 2 sizing x Cap OFF x 3 delays = 48 runs
    for sid in (12, 13, 14, 15, 16, 17, 18, 19):
        for sizing in ("fixed", "risk1"):
            for d_tag, d_val in DELAYS:
                _add(f"v124_s{sid:02d}_{sizing}_c0_{d_tag}", "m3_remaining", sid, sizing, 0.0, d_val)

    return runs


def _num(html, pat):
    m = re.search(pat, html, re.S | re.I)
    if not m:
        return 0.0
    s = re.sub(r"[^0-9.\-]", "", m.group(1).replace(" ", "").replace("\xa0", ""))
    try:
        return float(s)
    except Exception:
        return 0.0


def parse_htm_complete(htm_path, deposit=10000.0):
    out = dict(
        trades=0, wr=0.0, avg_w=0.0, avg_l=0.0, rr=0.0,
        max_win=0.0, max_loss=0.0, pf=0.0, net=0.0, ret_pct=0.0,
        eq_dd_max_usd=0.0, eq_dd_max_pct=0.0, eq_dd_rel_pct=0.0, bal_dd_pct=0.0,
        rf=0.0, sharpe=0.0, lr_corr=0.0, calmar_2026=0.0,
        max_cl=0, minlot_pct=0.0, avg_hold_min=0.0,
        monthly_trades=[0] * 12, min_mo=0,
    )
    if not os.path.exists(htm_path):
        return out
    html = decode_mt5(htm_path)

    out["net"] = _num(html, r"Total\s+Net\s+Profit:.*?<td[^>]*>\s*<b>([^<]+)</b>")
    out["ret_pct"] = round(out["net"] / deposit * 100.0, 2)
    out["pf"] = _num(html, r"Profit\s+Factor:.*?<td[^>]*>\s*<b>([^<]+)</b>")
    out["rf"] = _num(html, r"Recovery\s+Factor:.*?<td[^>]*>\s*<b>([^<]+)</b>")
    out["sharpe"] = _num(html, r"Sharpe\s+Ratio:.*?<td[^>]*>\s*<b>([^<]+)</b>")
    out["lr_corr"] = _num(html, r"LR\s+Correlation:.*?<td[^>]*>\s*<b>([^<]+)</b>")
    out["trades"] = int(_num(html, r"Total\s+Trades:.*?<td[^>]*>\s*<b>([^<]+)</b>"))
    out["avg_w"] = _num(html, r"Average\s+profit\s+trade:.*?<td[^>]*>\s*<b>([^<]+)</b>")
    out["avg_l"] = abs(_num(html, r"Average\s+loss\s+trade:.*?<td[^>]*>\s*<b>([^<]+)</b>"))
    out["rr"] = round((out["avg_w"] / out["avg_l"]) if out["avg_l"] > 1e-9 else 0.0, 3)
    out["max_win"] = _num(html, r"Largest\s+profit\s+trade:.*?<td[^>]*>\s*<b>([^<]+)</b>")
    out["max_loss"] = _num(html, r"Largest\s+loss\s+trade:.*?<td[^>]*>\s*<b>([^<]+)</b>")

    m_wr = re.search(r"Profit\s+Trades\s*\([^)]*\):.*?<td[^>]*>\s*<b>\d+\s*\(([0-9.]+)%\)</b>", html, re.S | re.I)
    if m_wr:
        out["wr"] = float(m_wr.group(1))
    m_cl = re.search(r"Maximum\s+consecutive\s+losses.*?<td[^>]*>\s*<b>(\d+)", html, re.S | re.I)
    if m_cl:
        out["max_cl"] = int(m_cl.group(1))

    m_eqm = re.search(r"Equity\s+Drawdown\s+Maximal:.*?<td[^>]*>\s*<b>([0-9 .,\-]+)\s*\(([0-9.]+)%\)</b>", html, re.S | re.I)
    if m_eqm:
        out["eq_dd_max_usd"] = float(re.sub(r"[^0-9.\-]", "", m_eqm.group(1)))
        out["eq_dd_max_pct"] = float(m_eqm.group(2))
    m_eqr = re.search(r"Equity\s+Drawdown\s+Relative:.*?<td[^>]*>\s*<b>([0-9.]+)%", html, re.S | re.I)
    if m_eqr:
        out["eq_dd_rel_pct"] = float(m_eqr.group(1))
    else:
        out["eq_dd_rel_pct"] = out["eq_dd_max_pct"]
    m_bm = re.search(r"Balance\s+Drawdown\s+Maximal:.*?<td[^>]*>\s*<b>[^<(]+\(([0-9.]+)%\)</b>", html, re.S | re.I)
    if m_bm:
        out["bal_dd_pct"] = float(m_bm.group(1))

    dd_denom = max(out["eq_dd_rel_pct"], out["eq_dd_max_pct"])
    out["calmar_2026"] = round((out["ret_pct"] / dd_denom) if dd_denom > 0.01 else 0.0, 2)

    # Parse Deals table for minlot_pct, monthly_trades, and avg_hold_min (FIFO by side)
    in_deals = False
    hdr = []
    n_in = 0
    n_min = 0
    monthly = {m: 0 for m in range(1, 13)}
    open_q = {"buy": [], "sell": []}
    holds_min = []

    for m in re.finditer(r"<tr[^>]*>(.*?)</tr>", html, re.S | re.I):
        tds = [re.sub(r"<[^>]+>", "", x).strip() for x in re.findall(r"<t[dh][^>]*>(.*?)</t[dh]>", m.group(1), re.S | re.I)]
        if not tds:
            continue
        low = [x.lower() for x in tds]
        if "deal" in low and "volume" in low and "direction" in low and "profit" in low:
            hdr = low
            in_deals = True
            continue
        if not in_deals or len(tds) < len(hdr):
            continue
        ts_s = tds[0]
        if not re.match(r"^\d{4}\.\d{2}\.\d{2}\s+\d{2}:\d{2}:\d{2}$", ts_s):
            continue
        typ = tds[hdr.index("type")].lower()
        if typ not in ("buy", "sell"):
            continue
        direc = tds[hdr.index("direction")].lower()
        t_dt = dt.datetime.strptime(ts_s, "%Y.%m.%d %H:%M:%S")
        if direc == "in":
            n_in += 1
            try:
                vol = float(tds[hdr.index("volume")].replace(" ", ""))
                if vol <= 0.0101:
                    n_min += 1
            except Exception:
                pass
            open_q[typ].append(t_dt)
        elif direc in ("out", "in/out"):
            if t_dt.year == 2026:
                monthly[t_dt.month] += 1
            # Closing a buy position executes a sell deal, and vice versa
            orig_side = "sell" if typ == "buy" else "buy"
            if open_q[orig_side]:
                t_open = open_q[orig_side].pop(0)
                holds_min.append(max(0.0, (t_dt - t_open).total_seconds() / 60.0))

    out["minlot_pct"] = round((100.0 * n_min / n_in) if n_in > 0 else 0.0, 1)
    out["monthly_trades"] = [monthly[m] for m in range(1, 13)]
    out["min_mo"] = min(out["monthly_trades"]) if out["monthly_trades"] else 0
    out["avg_hold_min"] = round((sum(holds_min) / len(holds_min)) if holds_min else 0.0, 1)
    return out


def parse_latest_tester_log():
    """Extract delay_log, crit_cnt, exec_warns, margin_caps, and QN_TESTER_GUARD from the just-finished run."""
    out = dict(delay_log="", crit_cnt=0, exec_warns=0, margin_caps=0, guard_worst_daily_dd=0.0, guard_max_peak_dd=0.0, guard_line="")
    logs = sorted(glob.glob(os.path.join(DATA, "Tester", "logs", "*.log")), key=os.path.getmtime)
    if not logs:
        return out
    with open(logs[-1], "rb") as lf:
        fsize = os.path.getsize(logs[-1])
        tail_bytes = 12_000_000
        start_pos = max(0, (fsize - tail_bytes) & ~1)
        if start_pos == 0 and fsize >= 2:
            lf.seek(0)
            raw = lf.read()
            s = raw.decode("utf-16", errors="ignore")
        else:
            lf.seek(start_pos)
            raw = lf.read()
            if len(raw) % 2 == 1:
                raw = raw[:-1]
            s = raw.decode("utf-16-le", errors="ignore")
    ls = s.splitlines()
    last_init = -1
    for i in range(len(ls) - 1, -1, -1):
        if "QN_INIT" in ls[i]:
            last_init = i
            break
    if last_init < 0:
        return out
    pre_lo = max(0, last_init - 25)
    for l in ls[pre_lo:last_init + 1]:
        if "testing with execution delay" in l.lower() or "random delay" in l.lower():
            out["delay_log"] = l.strip().split("\t")[-1]
    for l in ls[last_init:]:
        if "QN_TESTER_GUARD" in l:
            gl = l.strip().split("\t")[-1]
            out["guard_line"] = gl
            md = re.search(r"worstDailyEqDD=([0-9.]+)%", gl)
            mp = re.search(r"maxPeakEqDD=([0-9.]+)%", gl)
            if md:
                out["guard_worst_daily_dd"] = float(md.group(1))
            if mp:
                out["guard_max_peak_dd"] = float(mp.group(1))
        if any(k in l for k in ("10030", "NO_MONEY", "INVALID_FILL", "array out of range", "zero divide", "critical error", "QN_INIT_FAIL")):
            out["crit_cnt"] += 1
        if "QN EXEC fail" in l:
            out["exec_warns"] += 1
        if "QN RISK margin cap" in l:
            out["margin_caps"] += 1
    return out


def load_completed():
    done = {}
    if not os.path.exists(JSONL_PATH):
        return done
    with open(JSONL_PATH, "r", encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            try:
                rec = json.loads(line)
                if rec.get("rc") == 0 and os.path.exists(rec.get("htm_path", "")):
                    done[rec["name"]] = rec
            except Exception:
                continue
    return done


def append_result(rec):
    with open(JSONL_PATH, "a", encoding="utf-8") as f:
        f.write(json.dumps(rec, ensure_ascii=False) + "\n")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--groups", default="preflight", help="Comma-separated: preflight,m1_portfolios,m2_top_single,m3_remaining,all")
    ap.add_argument("--names", default="", help="Optional comma-separated specific run names")
    ap.add_argument("--fixed-lot", type=float, default=0.10, help="Fixed lot size for InpLotMode=0")
    ap.add_argument("--force", action="store_true", help="Re-run even if already present in JSONL")
    args = ap.parse_args()

    verify_mq5_enum_contract()
    all_specs = build_run_specs(args.fixed_lot)
    want_groups = set(g.strip() for g in args.groups.split(",") if g.strip())
    want_names = set(n.strip() for n in args.names.split(",") if n.strip())

    selected = []
    for sp in all_specs:
        if want_names:
            if sp["name"] in want_names:
                selected.append(sp)
        elif "all" in want_groups or sp["group"] in want_groups:
            selected.append(sp)

    done = {} if args.force else load_completed()
    todo = [sp for sp in selected if sp["name"] not in done]
    print(f"[v124_fair] Selected={len(selected)} | AlreadyDone={len(selected) - len(todo)} | ToRun={len(todo)} | FixedLot={args.fixed_lot:.2f}", flush=True)

    for idx, sp in enumerate(todo, 1):
        name = sp["name"]
        ini = os.path.join(TMP_DIR, name + ".ini")
        cfg_lines = [
            "[Tester]",
            "Expert=Quantum Neon v1.24.ex5",
            f"Symbol={sp['sym']}",
            "Period=M15",
            "Model=4",
            f"ExecutionMode={sp['exec_mode']}",
            "FromDate=2026.01.02",
            "ToDate=2026.12.24",
            "Deposit=10000",
            "Currency=USD",
            "Leverage=100",
            "Optimization=0",
            "ForwardMode=0",
            f"Report={name}",
            "ReplaceReport=1",
            "ShutdownTerminal=1",
            "Visual=0",
            "[TesterInputs]",
        ] + [f"{k}={v}" for k, v in sp["inputs"].items()]
        open(ini, "w", encoding="utf-8").write("\n".join(cfg_lines) + "\n")

        t0 = time.time()
        print(f"[{idx:02d}/{len(todo):02d}] RUN {name} ({sp['sym']} s={sp['strat_id']:02d} {sp['strat_name']} | {sp['sizing']} cap={sp['cap']:.0f}R mode={sp['exec_mode']}) ...", flush=True)
        try:
            p = subprocess.run([TERM, "/config:" + ini], timeout=480)
            rc = p.returncode
        except subprocess.TimeoutExpired:
            rc = -999
        el = round(time.time() - t0, 1)

        rp = os.path.join(DATA, name + ".htm")
        dst_rp = os.path.join(HTM_DIR, name + ".htm")
        if os.path.exists(rp):
            shutil.copy2(rp, dst_rp)

        htm_stats = parse_htm_complete(dst_rp, deposit=10000.0)
        log_stats = parse_latest_tester_log()

        rec = dict(
            name=name, group=sp["group"], strat_id=sp["strat_id"], enum=sp["enum"],
            strat_name=sp["strat_name"], strat_group=sp["strat_group"], sym=sp["sym"],
            sizing=sp["sizing"], fixed_lot=sp["fixed_lot"], risk_pct=sp["risk_pct"],
            cap=sp["cap"], exec_mode=sp["exec_mode"], rc=rc, elapsed=el,
            htm_path=dst_rp,
        )
        rec.update(htm_stats)
        rec.update(log_stats)
        append_result(rec)

        print(
            f"  -> rc={rc} {el:5.1f}s | Tr={rec['trades']:4d} WR={rec['wr']:4.1f}% RR={rec['rr']:4.2f}x "
            f"PF={rec['pf']:4.2f} Net=${rec['net']:+10.2f} ({rec['ret_pct']:+6.1f}%) "
            f"EqDD={rec['eq_dd_rel_pct']:5.2f}% CL={rec['max_cl']:2d} 0.01={rec['minlot_pct']:4.1f}% "
            f"Hold={rec['avg_hold_min']:5.0f}m Crit={rec['crit_cnt']} Warn={rec['exec_warns']} Mcap={rec['margin_caps']} | {rec['delay_log']}",
            flush=True,
        )

    print(f"\n[DONE] Saved -> {JSONL_PATH}", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
