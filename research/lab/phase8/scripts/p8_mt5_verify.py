#!/usr/bin/env python3
"""Phase 8 Step 5.4: MT5 Strategy Tester CLI Verification for Quantum Neon v1.20.ex5.

Verifies (Model=4 Real Ticks, 2026.01.02 -> 2026.12.24, Deposit=$10,000, Risk 1.0%/trade):
  1. Non-regression on XAUUSD+: Flagship Trio (Enum 0, 100ms & Random) + Iron v2 (Enum 13, 100ms).
  2. New Iron Stops v3 (Enum 14, XAUUSD+, 100ms & Random).
  3. New Multi-Asset Crypto CTA on BTCUSD (Enum 16 H4 Donchian CTA 100ms & Random, Enum 17 D1 CTA 100ms).
  4. Probe US Index D1 RSI(2) MR (Enum 15) on NAS100 (reports honestly if broker lacks tick history).
"""
import os
import sys
import glob
import time
import shutil
import subprocess

_THIS = os.path.dirname(os.path.abspath(__file__))
_P6 = os.path.join(os.path.dirname(os.path.dirname(_THIS)), "phase6", "scripts")
sys.path.insert(0, _P6)
from v119_mvp_tournament import TERM, DATA, COMMON, parse_report

RES = os.path.join(os.path.dirname(_THIS), "results")
os.makedirs(RES, exist_ok=True)
TMP = os.path.join(os.environ.get("TEMP", r"C:\Users\phanv\AppData\Local\Temp"), "qn_p8_v120_mt5")
os.makedirs(TMP, exist_ok=True)

# (name, symbol, period, strat, exec_mode, dep, extra_inputs)
RUNS = [
    ("p8_trio_d100",      "XAUUSD+", "M15", 0,  100, 10000, dict(InpAllowOverlap="true",  InpPortfolioRiskCap=3.0, InpGlobalRiskCap="false", InpMaxSpreadPoints=300)),
    ("p8_trio_drnd",      "XAUUSD+", "M15", 0,   -1, 10000, dict(InpAllowOverlap="true",  InpPortfolioRiskCap=3.0, InpGlobalRiskCap="false", InpMaxSpreadPoints=300)),
    ("p8_iron_v2_d100",   "XAUUSD+", "M15", 13, 100, 10000, dict(InpAllowOverlap="false", InpPortfolioRiskCap=0.0, InpGlobalRiskCap="false", InpMaxSpreadPoints=300)),
    ("p8_iron_v3_d100",   "XAUUSD+", "M15", 14, 100, 10000, dict(InpAllowOverlap="false", InpPortfolioRiskCap=0.0, InpGlobalRiskCap="false", InpMaxSpreadPoints=300)),
    ("p8_iron_v3_drnd",   "XAUUSD+", "M15", 14,  -1, 10000, dict(InpAllowOverlap="false", InpPortfolioRiskCap=0.0, InpGlobalRiskCap="false", InpMaxSpreadPoints=300)),
    ("p8_btc_h4cta_d100", "BTCUSD",  "M15", 16, 100, 10000, dict(InpAllowOverlap="false", InpPortfolioRiskCap=0.0, InpGlobalRiskCap="false", InpMaxSpreadPoints=0)),
    ("p8_btc_h4cta_drnd", "BTCUSD",  "M15", 16,  -1, 10000, dict(InpAllowOverlap="false", InpPortfolioRiskCap=0.0, InpGlobalRiskCap="false", InpMaxSpreadPoints=0)),
    ("p8_btc_d1cta_d100", "BTCUSD",  "M15", 17, 100, 10000, dict(InpAllowOverlap="false", InpPortfolioRiskCap=0.0, InpGlobalRiskCap="false", InpMaxSpreadPoints=0)),
    ("p8_idx_mr_d100",    "NAS100",  "M15", 15, 100, 10000, dict(InpAllowOverlap="false", InpPortfolioRiskCap=0.0, InpGlobalRiskCap="false", InpMaxSpreadPoints=0)),
]


def main():
    out_path = os.path.join(RES, "p8_mt5_verify.txt")
    blocks = []
    for name, sym, period, strat, exec_mode, dep, extra in RUNS:
        inp = dict(COMMON, InpStrategy=strat, InpTesterGmt=0)
        inp.update(extra)
        ini = os.path.join(TMP, name + ".ini")
        lines = [
            "[Tester]",
            "Expert=Quantum Neon v1.20.ex5",
            f"Symbol={sym}",
            f"Period={period}",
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
        ] + [f"{k}={v}" for k, v in inp.items()]
        open(ini, "w", encoding="utf-8").write("\n".join(lines) + "\n")

        t0 = time.time()
        print(f"RUN {name} ({sym} Strat={strat}, ExecMode={exec_mode}, Dep=${dep}) ...", flush=True)
        try:
            p = subprocess.run([TERM, "/config:" + ini], timeout=300)
            rc = p.returncode
        except subprocess.TimeoutExpired:
            rc = "TIMEOUT"
        el = time.time() - t0

        rep = parse_report(name, dep)
        rp = os.path.join(DATA, name + ".htm")
        if os.path.exists(rp):
            shutil.copy2(rp, os.path.join(RES, name + "_report.htm"))

        logs = sorted(glob.glob(os.path.join(DATA, "Tester", "logs", "*.log")), key=os.path.getmtime)
        crit_lines, warn_lines = [], []
        init_line = "NO INIT LOG"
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
                if "10030" in l or "NO_MONEY" in l or "INVALID_FILL" in l:
                    crit_lines.append(l)
                elif "QN EXEC fail" in l:
                    warn_lines.append(l)

        b = [
            f"=== {name} ({sym} Strat={strat}, ExecMode={exec_mode}, Dep=${dep}, rc={rc}, elapsed={el:.0f}s) ===",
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
            b.append("    LOG: " + ln[:200])
        txt_b = "\n".join(b) + "\n"
        print(txt_b, flush=True)
        blocks.append(txt_b)

    open(out_path, "w", encoding="utf-8").write("\n".join(blocks))
    print(f"[DONE MT5 v1.20 Verify -> {out_path}]", flush=True)


if __name__ == "__main__":
    main()
