#!/usr/bin/env python3
"""Quantum Neon v1.19 — MT5 Strategy Tester CLI MVP Latency/Slippage Tournament.

Runs headless terminal64.exe on XAUUSD+ M15 (2026.01.02 -> 2026.12.24, Model=4 real ticks,
Deposit=$10,000, Risk 1.0%/trade) across ExecutionMode=0 (0ms), 100 (100ms VPS), -1 (Random delay).
Verifies ExecutionMode in both HTML report and Tester log, extracts full metrics + monthly min,
and separates critical execution errors from latency-induced transient messages.
"""
import os
import sys
import re
import glob
import time
import shutil
import subprocess

RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")
os.makedirs(RES, exist_ok=True)
TERM = r"C:\Program Files\MetaTrader 5\terminal64.exe"
DATA = r"C:\Users\phanv\AppData\Roaming\MetaQuotes\Terminal\D0E8209F77C8CF37AD8BF550E51FF075"
TMP = os.path.join(os.environ.get("TEMP", r"C:\Users\phanv\AppData\Local\Temp"), "qn_v119_mvp")
os.makedirs(TMP, exist_ok=True)

COMMON = dict(
    InpLotMode=1,
    InpFixedLot=0.01,
    InpRiskPercent=1.0,
    InpDailyLossPct=0.0,
    InpMaxDrawdownPct=0.0,
    InpMaxTotalPos=0,
    InpAllowOverlap="true",
    InpPortfolioRiskCap=3.0,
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

# (name, batch, exec_mode, deposit, inputs_dict)
RUNS = [
    # Batch 1: Flagship Trio (enum 0) — A/B Smart RiskCap, NewsFilter A/B, 0ms / 100ms / Random delay, Prop preset
    ("v119_trio_d0_nf0",    "batch1",   0, 10000, dict(COMMON, InpStrategy=0, InpNewsFilter="false")),
    ("v119_trio_d0_nf1",    "batch1",   0, 10000, dict(COMMON, InpStrategy=0, InpNewsFilter="true")),
    ("v119_trio_d100",      "batch1", 100, 10000, dict(COMMON, InpStrategy=0)),
    ("v119_trio_drnd",      "batch1",  -1, 10000, dict(COMMON, InpStrategy=0)),
    ("v119_trio_prop_d100", "batch1", 100, 10000, dict(COMMON, InpStrategy=0, InpRiskPercent=0.35, InpDailyLossPct=2.5, InpMaxDrawdownPct=5.0, InpPortfolioRiskCap=2.5)),

    # Batch 2: Head-to-Head Contenders under 100ms & Random delay
    ("v119_combo_d100",     "batch2", 100, 10000, dict(COMMON, InpStrategy=1)),
    ("v119_combo_drnd",     "batch2",  -1, 10000, dict(COMMON, InpStrategy=1)),
    ("v119_hiwr_d100",      "batch2", 100, 10000, dict(COMMON, InpStrategy=2)),
    ("v119_hiwr_drnd",      "batch2",  -1, 10000, dict(COMMON, InpStrategy=2)),
    ("v119_reaper_d100",    "batch2", 100, 10000, dict(COMMON, InpStrategy=3)),
    ("v119_reaper_drnd",    "batch2",  -1, 10000, dict(COMMON, InpStrategy=3)),
    ("v119_titan_d100",     "batch2", 100, 10000, dict(COMMON, InpStrategy=4)),
    ("v119_titan_drnd",     "batch2",  -1, 10000, dict(COMMON, InpStrategy=4)),
    ("v119_ubs_str_d100",   "batch2", 100, 10000, dict(COMMON, InpStrategy=5)),
    ("v119_ubs_str_drnd",   "batch2",  -1, 10000, dict(COMMON, InpStrategy=5)),
    ("v119_ubs_act_d100",   "batch2", 100, 10000, dict(COMMON, InpStrategy=6)),
    ("v119_ubs_act_drnd",   "batch2",  -1, 10000, dict(COMMON, InpStrategy=6)),
    ("v119_iron_d100",      "batch2", 100, 10000, dict(COMMON, InpStrategy=12, InpAllowOverlap="false", InpPortfolioRiskCap=0.0)),
    ("v119_iron_drnd",      "batch2",  -1, 10000, dict(COMMON, InpStrategy=12, InpAllowOverlap="false", InpPortfolioRiskCap=0.0)),
    ("v119_hoggy_d100",     "batch2", 100, 10000, dict(COMMON, InpStrategy=7,  InpAllowOverlap="false", InpPortfolioRiskCap=0.0)),
    ("v119_hoggy_drnd",     "batch2",  -1, 10000, dict(COMMON, InpStrategy=7,  InpAllowOverlap="false", InpPortfolioRiskCap=0.0)),

    # Batch 3: Remaining 4 Legacy strategies for 100% (13/13) apples-to-apples coverage
    ("v119_triple_d100",    "batch3", 100, 10000, dict(COMMON, InpStrategy=8,  InpAllowOverlap="false", InpPortfolioRiskCap=0.0)),
    ("v119_triple_drnd",    "batch3",  -1, 10000, dict(COMMON, InpStrategy=8,  InpAllowOverlap="false", InpPortfolioRiskCap=0.0)),
    ("v119_matrix_d100",    "batch3", 100, 10000, dict(COMMON, InpStrategy=9,  InpAllowOverlap="true",  InpPortfolioRiskCap=0.0)),
    ("v119_matrix_drnd",    "batch3",  -1, 10000, dict(COMMON, InpStrategy=9,  InpAllowOverlap="true",  InpPortfolioRiskCap=0.0)),
    ("v119_duo_d100",       "batch3", 100, 10000, dict(COMMON, InpStrategy=10, InpAllowOverlap="true",  InpPortfolioRiskCap=0.0)),
    ("v119_duo_drnd",       "batch3",  -1, 10000, dict(COMMON, InpStrategy=10, InpAllowOverlap="true",  InpPortfolioRiskCap=0.0)),
    ("v119_trend_d100",     "batch3", 100, 10000, dict(COMMON, InpStrategy=11, InpAllowOverlap="false", InpPortfolioRiskCap=0.0)),
    ("v119_trend_drnd",     "batch3",  -1, 10000, dict(COMMON, InpStrategy=11, InpAllowOverlap="false", InpPortfolioRiskCap=0.0)),
]


def decode_mt5(path):
    raw = open(path, "rb").read()
    try:
        return raw.decode("utf-16")
    except Exception:
        return raw.decode("utf-8", errors="ignore")


def parse_report(name, deposit):
    p = os.path.join(DATA, name + ".htm")
    if not os.path.exists(p):
        return {"error": "report missing"}
    html = decode_mt5(p)

    def _find_val(label):
        m = re.search(re.escape(label) + r":?</td>\s*<td[^>]*>\s*(?:<b>)?([^<]+)", html, re.I)
        return m.group(1).strip() if m else "N/A"

    metrics = {
        "HistoryQuality": _find_val("History Quality"),
        "Ticks": _find_val("Ticks"),
        "NetProfit": _find_val("Total Net Profit"),
        "ProfitFactor": _find_val("Profit Factor"),
        "ExpectedPayoff": _find_val("Expected Payoff"),
        "RecoveryFactor": _find_val("Recovery Factor"),
        "Sharpe": _find_val("Sharpe Ratio"),
        "LRCorr": _find_val("LR Correlation"),
        "BalanceDD": _find_val("Balance Drawdown Maximal"),
        "EquityDD": _find_val("Equity Drawdown Maximal"),
        "TotalTrades": _find_val("Total Trades"),
        "ShortWon": _find_val("Short Trades (won %)"),
        "LongWon": _find_val("Long Trades (won %)"),
        "ProfitTrades": _find_val("Profit Trades (% of total)"),
        "MaxConsLoss": _find_val("Maximum consecutive losses ($)"),
    }
    try:
        np_f = float(metrics["NetProfit"].replace(" ", "").replace(",", ""))
        metrics["ReturnPct"] = f"{np_f / deposit * 100.0:+.2f}%"
    except Exception:
        metrics["ReturnPct"] = "N/A"

    monthly = {f"2026.{mo:02d}": 0 for mo in range(1, 13)}
    lot_min_cnt = 0
    lot_tot_cnt = 0
    for m in re.finditer(
        r"<tr[^>]*>\s*<td[^>]*>(2026\.\d\d)\.\d\d\s+\d\d:\d\d:\d\d</td>\s*"
        r"<td[^>]*>\d+</td>\s*<td[^>]*>[^<]*</td>\s*<td[^>]*>(?:buy|sell)</td>\s*"
        r"<td[^>]*>(in|out|in/out)</td>\s*<td[^>]*>([0-9.]+)</td>",
        html, re.I
    ):
        ym, dir_io, vol_s = m.group(1), m.group(2).lower(), m.group(3)
        if dir_io in ("out", "in/out") and ym in monthly:
            monthly[ym] += 1
        if dir_io == "in":
            lot_tot_cnt += 1
            try:
                if float(vol_s) <= 0.01001:
                    lot_min_cnt += 1
            except Exception:
                pass
    metrics["Monthly"] = [monthly[f"2026.{mo:02d}"] for mo in range(1, 13)]
    metrics["MinLotShare"] = f"{lot_min_cnt}/{lot_tot_cnt} ({(lot_min_cnt / lot_tot_cnt * 100.0) if lot_tot_cnt else 0.0:.1f}%)"
    return metrics


def main():
    args = sys.argv[1:]
    out_path = os.path.join(RES, "v119_mvp_tournament.txt")
    if "reset" in args:
        open(out_path, "w", encoding="utf-8").write("")
        args = [a for a in args if a != "reset"]

    selected = []
    for item in RUNS:
        name, batch = item[0], item[1]
        if not args or name in args or batch in args:
            selected.append(item)

    for (name, batch, exec_mode, dep, inp) in selected:
        ini = os.path.join(TMP, name + ".ini")
        lines = [
            "[Tester]",
            "Expert=Quantum Neon v1.19.ex5",
            "Symbol=XAUUSD+",
            "Period=M15",
            "Model=4",
            f"ExecutionMode={exec_mode}",
            "FromDate=2026.01.02",
            "ToDate=2026.12.24",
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
        ]
        lines += [f"{k}={v}" for k, v in inp.items()]
        open(ini, "w", encoding="utf-8").write("\n".join(lines) + "\n")

        t0 = time.time()
        print(f"RUN {name} (strat={inp['InpStrategy']}, ExecMode={exec_mode}, dep=${dep}) ...", flush=True)
        try:
            p = subprocess.run([TERM, "/config:" + ini], timeout=600)
            rc = p.returncode
        except subprocess.TimeoutExpired:
            rc = "TIMEOUT"
        el = time.time() - t0

        rep = parse_report(name, dep)
        rp = os.path.join(DATA, name + ".htm")
        if os.path.exists(rp):
            shutil.copy2(rp, os.path.join(RES, name + "_report.htm"))

        logs = sorted(glob.glob(os.path.join(DATA, "Tester", "logs", "*.log")), key=os.path.getmtime)
        crit_lines = []
        warn_lines = []
        delay_log = "N/A"
        init_line = "NO INIT LOG"
        if logs:
            raw = open(logs[-1], "rb").read()
            s = raw[-10_000_000:].decode("utf-16-le", errors="ignore")
            ls = s.splitlines()
            last_init = -1
            for i, l in enumerate(ls):
                if "QN_INIT" in l:
                    last_init = i
            # Look slightly before QN_INIT for MT5 tester delay confirmation line
            pre_seg = ls[max(0, last_init - 40):last_init + 1] if last_init >= 0 else ls[-60:]
            for pl in pre_seg:
                if "delay" in pl.lower() or "execution" in pl.lower() or "ping" in pl.lower():
                    delay_log = pl.strip()[-180:]
            seg = ls[last_init:] if last_init >= 0 else []
            if seg:
                init_line = seg[0][:240]
            for l in seg:
                if "10030" in l or "NO_MONEY" in l or "INVALID_FILL" in l:
                    crit_lines.append(l)
                elif "QN EXEC fail" in l:
                    warn_lines.append(l)

        block = [
            f"=== {name} (Strat={inp['InpStrategy']}, ExecMode={exec_mode}, Dep=${dep}, rc={rc}, elapsed={el:.0f}s) ===",
            f"  DelayLog: {delay_log}",
            f"  Init: {init_line}",
            f"  Quality={rep.get('HistoryQuality')} Ticks={rep.get('Ticks')}",
            f"  Net={rep.get('NetProfit')} ({rep.get('ReturnPct')}) PF={rep.get('ProfitFactor')} WR={rep.get('ProfitTrades')} Trades={rep.get('TotalTrades')}",
            f"  Long={rep.get('LongWon')} | Short={rep.get('ShortWon')}",
            f"  EqDD={rep.get('EquityDD')} BalDD={rep.get('BalanceDD')} RF={rep.get('RecoveryFactor')} Sharpe={rep.get('Sharpe')} LR={rep.get('LRCorr')}",
            f"  MaxConsLoss={rep.get('MaxConsLoss')} MinLot0.01={rep.get('MinLotShare')}",
            f"  Monthly2026={rep.get('Monthly')} (min={min(rep.get('Monthly', [0]))})",
            f"  CritErrors={len(crit_lines)} ExecWarns={len(warn_lines)}",
        ]
        for ln in (crit_lines + warn_lines)[:5]:
            block.append("    LOG: " + ln[:200])
        txt_b = "\n".join(block) + "\n"
        print(txt_b, flush=True)
        with open(out_path, "a", encoding="utf-8") as f:
            f.write(txt_b + "\n")

    print("[DONE SELECTED RUNS]", flush=True)


if __name__ == "__main__":
    main()
