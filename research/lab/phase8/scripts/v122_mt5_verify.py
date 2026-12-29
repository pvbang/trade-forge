#!/usr/bin/env python3
"""Quantum Neon v1.22 — Comprehensive MT5 Model=4 Real Ticks Non-Regression & Stress Verification.

Executes sequential headless MT5 Strategy Tester runs comparing v1.22 1-to-1 against v1.21 baselines:
  Group 1 (Presets & Weekend A/B):
    - v122_personal_1k_d100        (Personal_MaxProfit, $1k, 100ms)
    - v122_personal_10k_d100       (Personal_MaxProfit, $10k, 100ms)
    - v122_personal_10k_drnd       (Personal_MaxProfit, $10k, Random)
    - v122_prop_ftmo_10k_d100_wk0  (Prop_FTMO, $10k, 100ms, InpWeekendClose=false -> exact v1.21 parity)
    - v122_prop_ftmo_10k_d100_wk1  (Prop_FTMO, $10k, 100ms, InpWeekendClose=true  -> 0 weekends held!)
    - v122_prop_ftmo_10k_drnd_wk1  (Prop_FTMO, $10k, Random, InpWeekendClose=true)
    - v122_prop_ftmo_25k_d100_wk1  (Prop_FTMO, $25k, 100ms, InpWeekendClose=true)
  Group 2 (Core Strategies Non-Regression):
    - v122_trio_10k_d100 / drnd    (Flagship Trio Enum 1, Cap 3.0R, XAUUSD+)
    - v122_iron_10k_d100 / drnd    (Iron Stops Enum 13, Cap 0.0, XAUUSD+)
    - v122_btc_h4cta_10k_d100/drnd (Crypto H4 CTA Enum 15, BTCUSD, MaxSpread=0)
  Group 3 (Edge-Case Stress Tests — 1-month window):
    - v122_guard_stress            (DailyLoss=0.5%, MaxDD=1.5%, verifies flatten & lock & stop)
    - v122_hoggy_smoke             (H1 Pivot Scalper Enum 8, 1-month, verifies ScalpEngine backoff fix)

Saves full report -> research/lab/phase8/results/v122_mt5_verify.txt
"""
import argparse
import datetime as dt
import glob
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
sys.path.insert(0, _THIS)
from v119_mvp_tournament import TERM, DATA, parse_report, decode_mt5
from v121_mt5_release_verify import parse_deals_daily_and_dec

RES = os.path.join(os.path.dirname(_THIS), "results")
os.makedirs(RES, exist_ok=True)
TMP = os.path.join(os.environ.get("TEMP", r"C:\Users\phanv\AppData\Local\Temp"), "qn_v122_verify")
os.makedirs(TMP, exist_ok=True)

BASE_INP = dict(
    InpStrategy=0,
    InpLotMode=1,
    InpFixedLot=0.01,
    InpRiskPercent=1.0,
    InpDailyLossPct=0.0,
    InpMaxDrawdownPct=0.0,
    InpWeekendClose="false",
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

# (name, group, symbol, from_d, to_d, dep, exec_mode, overrides)
ALL_RUNS = [
    ("v122_personal_1k_d100",       "g1", "XAUUSD+", "2026.01.02", "2026.12.24",  1000, 100, dict()),
    ("v122_personal_10k_d100",      "g1", "XAUUSD+", "2026.01.02", "2026.12.24", 10000, 100, dict()),
    ("v122_personal_10k_drnd",      "g1", "XAUUSD+", "2026.01.02", "2026.12.24", 10000,  -1, dict()),
    ("v122_prop_ftmo_10k_d100_wk0", "g1", "XAUUSD+", "2026.01.02", "2026.12.24", 10000, 100, dict(InpRiskPercent=0.30, InpDailyLossPct=3.5, InpMaxDrawdownPct=7.5, InpPortfolioRiskCap=3.0, InpWeekendClose="false")),
    ("v122_prop_ftmo_10k_d100_wk1", "g1", "XAUUSD+", "2026.01.02", "2026.12.24", 10000, 100, dict(InpRiskPercent=0.30, InpDailyLossPct=3.5, InpMaxDrawdownPct=7.5, InpPortfolioRiskCap=3.0, InpWeekendClose="true")),
    ("v122_prop_ftmo_10k_drnd_wk1", "g1", "XAUUSD+", "2026.01.02", "2026.12.24", 10000,  -1, dict(InpRiskPercent=0.30, InpDailyLossPct=3.5, InpMaxDrawdownPct=7.5, InpPortfolioRiskCap=3.0, InpWeekendClose="true")),
    ("v122_prop_ftmo_25k_d100_wk1", "g1", "XAUUSD+", "2026.01.02", "2026.12.24", 25000, 100, dict(InpRiskPercent=0.30, InpDailyLossPct=3.5, InpMaxDrawdownPct=7.5, InpPortfolioRiskCap=3.0, InpWeekendClose="true")),

    ("v122_trio_10k_d100",          "g2", "XAUUSD+", "2026.01.02", "2026.12.24", 10000, 100, dict(InpStrategy=1, InpPortfolioRiskCap=3.0)),
    ("v122_trio_10k_drnd",          "g2", "XAUUSD+", "2026.01.02", "2026.12.24", 10000,  -1, dict(InpStrategy=1, InpPortfolioRiskCap=3.0)),
    ("v122_iron_10k_d100",          "g2", "XAUUSD+", "2026.01.02", "2026.12.24", 10000, 100, dict(InpStrategy=13, InpAllowOverlap="false", InpPortfolioRiskCap=0.0)),
    ("v122_iron_10k_drnd",          "g2", "XAUUSD+", "2026.01.02", "2026.12.24", 10000,  -1, dict(InpStrategy=13, InpAllowOverlap="false", InpPortfolioRiskCap=0.0)),
    ("v122_btc_h4cta_10k_d100",     "g2", "BTCUSD",  "2026.01.02", "2026.12.24", 10000, 100, dict(InpStrategy=15, InpAllowOverlap="false", InpPortfolioRiskCap=0.0, InpMaxSpreadPoints=0)),
    ("v122_btc_h4cta_10k_drnd",     "g2", "BTCUSD",  "2026.01.02", "2026.12.24", 10000,  -1, dict(InpStrategy=15, InpAllowOverlap="false", InpPortfolioRiskCap=0.0, InpMaxSpreadPoints=0)),

    ("v122_guard_stress",           "g3", "XAUUSD+", "2026.01.02", "2026.02.01", 10000, 100, dict(InpStrategy=0, InpRiskPercent=1.0, InpDailyLossPct=0.5, InpMaxDrawdownPct=1.5, InpPortfolioRiskCap=0.0)),
    ("v122_hoggy_smoke",            "g3", "XAUUSD+", "2026.01.02", "2026.02.01", 10000, 100, dict(InpStrategy=8, InpRiskPercent=1.0, InpAllowOverlap="false", InpPortfolioRiskCap=0.0)),
]


def count_weekends_held(report_htm_path):
    if not os.path.exists(report_htm_path):
        return -1
    html = decode_mt5(report_htm_path)
    hdr = []
    in_deals = False
    deals = []
    for m in re.finditer(r"<tr[^>]*>(.*?)</tr>", html, re.S | re.I):
        tds = [re.sub(r"<[^>]+>", "", x).strip() for x in re.findall(r"<t[dh][^>]*>(.*?)</t[dh]>", m.group(1), re.S | re.I)]
        if not tds:
            continue
        low = [x.lower() for x in tds]
        if "deal" in low and "profit" in low and "balance" in low:
            hdr = low
            in_deals = True
            continue
        if not in_deals or len(tds) < len(hdr) or not re.match(r"^\d{4}\.\d{2}\.\d{2}\s+\d{2}:\d{2}:\d{2}$", tds[0]):
            continue
        typ = tds[hdr.index("type")].lower()
        if typ not in ("buy", "sell"):
            continue
        t = dt.datetime.strptime(tds[0], "%Y.%m.%d %H:%M:%S")
        deals.append((t, int(tds[hdr.index("deal")]), tds[hdr.index("direction")].lower()))
    deals.sort(key=lambda x: (x[0], x[1]))
    open_cnt = 0
    wknds = 0
    prev_t = None
    for t, did, d in deals:
        if prev_t and open_cnt > 0:
            dc = prev_t.date() + dt.timedelta(days=1)
            while dc < t.date():
                if dc.weekday() >= 5:
                    wknds += 1
                    break
                dc += dt.timedelta(days=1)
        if d == "in":
            open_cnt += 1
        elif d == "out":
            open_cnt -= 1
        prev_t = t
    return wknds


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--groups", default="g1,g2,g3", help="Comma-separated groups to run")
    ap.add_argument("--append", action="store_true")
    args = ap.parse_args()
    want = set(g.strip() for g in args.groups.split(",") if g.strip())

    out_path = os.path.join(RES, "v122_mt5_verify.txt")
    blocks = []
    for name, grp, sym, from_d, to_d, dep, exec_mode, ov in ALL_RUNS:
        if grp not in want:
            continue
        inp = dict(BASE_INP)
        inp.update(ov)
        ini = os.path.join(TMP, name + ".ini")
        lines = [
            "[Tester]",
            "Expert=Quantum Neon v1.22.ex5",
            f"Symbol={sym}",
            "Period=M15",
            "Model=4",
            f"ExecutionMode={exec_mode}",
            f"FromDate={from_d}",
            f"ToDate={to_d}",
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
        open(ini, "w", encoding="utf-8").write("\n".join(lines) + "\n")

        t0 = time.time()
        print(f"RUN {name} ({sym} Strat={inp['InpStrategy']}, Dep=${dep}, ExecMode={exec_mode}) ...", flush=True)
        try:
            p = subprocess.run([TERM, "/config:" + ini], timeout=360)
            rc = p.returncode
        except subprocess.TimeoutExpired:
            rc = "TIMEOUT"
        el = time.time() - t0

        rep = parse_report(name, dep)
        rp = os.path.join(DATA, name + ".htm")
        dst_rp = os.path.join(RES, name + "_report.htm")
        if os.path.exists(rp):
            shutil.copy2(rp, dst_rp)
        w_usd, w_pct, w_day, dec_pnl, dec_n = parse_deals_daily_and_dec(dst_rp if os.path.exists(dst_rp) else rp, dep)
        wknd_cnt = count_weekends_held(dst_rp if os.path.exists(dst_rp) else rp)

        logs = sorted(glob.glob(os.path.join(DATA, "Tester", "logs", "*.log")), key=os.path.getmtime)
        crit_lines, warn_lines, margin_lines, guard_lines = [], [], [], []
        init_line = "NO INIT LOG"
        tester_guard = "NO QN_TESTER_GUARD"
        if logs:
            raw = open(logs[-1], "rb").read()
            s = raw[-10_000_000:].decode("utf-16-le", errors="ignore")
            ls = s.splitlines()
            last_init = -1
            for i, l in enumerate(ls):
                if "QN_INIT" in l:
                    last_init = i
            seg = ls[last_init:] if last_init >= 0 else []
            if seg:
                init_line = seg[0][:240]
            for l in seg:
                if "QN_TESTER_GUARD" in l:
                    tester_guard = l.strip()[-200:]
                elif "QN GUARD" in l:
                    guard_lines.append(l)
                elif "10030" in l or "NO_MONEY" in l or "INVALID_FILL" in l:
                    crit_lines.append(l)
                elif "QN RISK margin cap" in l:
                    margin_lines.append(l)
                elif "QN EXEC fail" in l:
                    warn_lines.append(l)

        mo = rep.get("Monthly", [0])
        b = [
            f"=== {name} ({sym} Strat={inp['InpStrategy']}, Dep=${dep}, ExecMode={exec_mode}, rc={rc}, elapsed={el:.0f}s) ===",
            f"  Init: {init_line}",
            f"  GuardTelemetry: {tester_guard}",
            f"  Quality={rep.get('HistoryQuality')} Ticks={rep.get('Ticks')}",
            f"  Net={rep.get('NetProfit')} ({rep.get('ReturnPct')}) PF={rep.get('ProfitFactor')} WR={rep.get('ProfitTrades')} Trades={rep.get('TotalTrades')}",
            f"  Long={rep.get('LongWon')} | Short={rep.get('ShortWon')}",
            f"  EqDD={rep.get('EquityDD')} BalDD={rep.get('BalanceDD')} RF={rep.get('RecoveryFactor')} Sharpe={rep.get('Sharpe')} LR={rep.get('LRCorr')}",
            f"  MaxConsLoss={rep.get('MaxConsLoss')} MinLot0.01={rep.get('MinLotShare')} WeekendsHeld={wknd_cnt}",
            f"  WorstRealizedCestDay={w_day}: ${w_usd:+,.2f} ({w_pct:+.2f}% of init) | Dec2026=${dec_pnl:+,.2f} ({dec_n} deals)",
            f"  Monthly2026={mo} (min={min(mo)})",
            f"  CritErrors={len(crit_lines)} ExecWarns={len(warn_lines)} MarginCaps={len(margin_lines)} GuardTriggers={len(guard_lines)}",
        ]
        for ln in (crit_lines + guard_lines + margin_lines + warn_lines)[:5]:
            b.append("    LOG: " + ln[:200])
        txt_b = "\n".join(b) + "\n"
        print(txt_b, flush=True)
        blocks.append(txt_b)

    mode = "a" if args.append else "w"
    open(out_path, mode, encoding="utf-8").write("\n".join(blocks))
    print(f"[DONE v1.22 MT5 Verify ({args.groups}) -> {out_path}]", flush=True)


if __name__ == "__main__":
    main()
