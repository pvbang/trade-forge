#!/usr/bin/env python3
"""Phase 7 Step 5.4: Direct 1-to-1 MT5 Strategy Tester CLI Benchmark — Iron Stops v1 vs Iron Stops v2.

Runs headless terminal64.exe on Quantum Neon v1.19.ex5 (XAUUSD+, M15, Model=4 real ticks,
2026.01.02 -> 2026.12.24, Deposit=$10,000, Risk 1.0%/trade) across ExecutionMode=100 & -1 (Random delay).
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
TMP = os.path.join(os.environ.get("TEMP", r"C:\Users\phanv\AppData\Local\Temp"), "qn_p7_iron_mt5")
os.makedirs(TMP, exist_ok=True)

RUNS = [
    ("p7_iron_v1_d100", 12, 100, 10000),
    ("p7_iron_v1_drnd", 12,  -1, 10000),
    ("p7_iron_v2_d100", 13, 100, 10000),
    ("p7_iron_v2_drnd", 13,  -1, 10000),
]


def main():
    out_path = os.path.join(RES, "p7_mt5_verify.txt")
    blocks = []
    for name, strat, exec_mode, dep in RUNS:
        inp = dict(COMMON, InpStrategy=strat, InpAllowOverlap="false", InpPortfolioRiskCap=0.0, InpTesterGmt=0)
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
        ] + [f"{k}={v}" for k, v in inp.items()]
        open(ini, "w", encoding="utf-8").write("\n".join(lines) + "\n")

        t0 = time.time()
        print(f"RUN {name} (Strat={strat}, ExecMode={exec_mode}, Dep=${dep}) ...", flush=True)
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
            f"=== {name} (Strat={strat}, ExecMode={exec_mode}, Dep=${dep}, rc={rc}, elapsed={el:.0f}s) ===",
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
    print(f"[DONE MT5 1-to-1 Verify -> {out_path}]", flush=True)


if __name__ == "__main__":
    main()
