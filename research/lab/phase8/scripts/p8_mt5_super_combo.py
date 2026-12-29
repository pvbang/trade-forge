#!/usr/bin/env python3
"""Phase 8 Super Combo MT5 Model=4 Verification on compiled Quantum Neon v1.20.ex5.

Runs XAUUSD+ M15 (2026.01.02 -> 2026.12.24, Model=4 Real Ticks, Deposit=$10,000, Risk 1.0%, Leverage 1:100):
  1. Flagship Trio (Enum 0, Cap 3.0R) @ 100ms & Random -> 100% non-regression check
  2. Flagship Penta (Enum 1) @ Cap 3.0R, 6.0R, 0.0 (OFF) — both 100ms & Random
  3. Iron Stops (Swing High-RR, Enum 13, AllowOverlap=false, Cap 0.0) @ 100ms -> 100% parity with Phase 8 v3

Extracts full MT5 HTML metrics + exact December 2026 Net P&L ($) from the Deals table +
MinLot0.01 share + Tester log audit (CritErrors, ExecWarns, QN RISK margin cap, NO_MONEY).
Saves report -> research/lab/phase8/results/p8_mt5_super_combo.txt.
"""
import os
import re
import sys
import glob
import time
import shutil
import subprocess

_THIS = os.path.dirname(os.path.abspath(__file__))
_P6 = os.path.join(os.path.dirname(os.path.dirname(_THIS)), "phase6", "scripts")
sys.path.insert(0, _P6)
from v119_mvp_tournament import TERM, DATA, COMMON, parse_report, decode_mt5

RES = os.path.join(os.path.dirname(_THIS), "results")
os.makedirs(RES, exist_ok=True)
TMP = os.path.join(os.environ.get("TEMP", r"C:\Users\phanv\AppData\Local\Temp"), "qn_p8_super_combo")
os.makedirs(TMP, exist_ok=True)

RUNS = [
    ("p8sc_trio_cap3_d100",   "XAUUSD+", "M15",  0, 100, 10000, dict(InpAllowOverlap="true",  InpPortfolioRiskCap=3.0, InpGlobalRiskCap="false", InpMaxSpreadPoints=300)),
    ("p8sc_trio_cap3_drnd",   "XAUUSD+", "M15",  0,  -1, 10000, dict(InpAllowOverlap="true",  InpPortfolioRiskCap=3.0, InpGlobalRiskCap="false", InpMaxSpreadPoints=300)),
    ("p8sc_penta_cap3_d100",  "XAUUSD+", "M15",  1, 100, 10000, dict(InpAllowOverlap="true",  InpPortfolioRiskCap=3.0, InpGlobalRiskCap="false", InpMaxSpreadPoints=300)),
    ("p8sc_penta_cap3_drnd",  "XAUUSD+", "M15",  1,  -1, 10000, dict(InpAllowOverlap="true",  InpPortfolioRiskCap=3.0, InpGlobalRiskCap="false", InpMaxSpreadPoints=300)),
    ("p8sc_penta_cap6_d100",  "XAUUSD+", "M15",  1, 100, 10000, dict(InpAllowOverlap="true",  InpPortfolioRiskCap=6.0, InpGlobalRiskCap="false", InpMaxSpreadPoints=300)),
    ("p8sc_penta_cap6_drnd",  "XAUUSD+", "M15",  1,  -1, 10000, dict(InpAllowOverlap="true",  InpPortfolioRiskCap=6.0, InpGlobalRiskCap="false", InpMaxSpreadPoints=300)),
    ("p8sc_penta_cap0_d100",  "XAUUSD+", "M15",  1, 100, 10000, dict(InpAllowOverlap="true",  InpPortfolioRiskCap=0.0, InpGlobalRiskCap="false", InpMaxSpreadPoints=300)),
    ("p8sc_penta_cap0_drnd",  "XAUUSD+", "M15",  1,  -1, 10000, dict(InpAllowOverlap="true",  InpPortfolioRiskCap=0.0, InpGlobalRiskCap="false", InpMaxSpreadPoints=300)),
    ("p8sc_iron_d100",        "XAUUSD+", "M15", 13, 100, 10000, dict(InpAllowOverlap="false", InpPortfolioRiskCap=0.0, InpGlobalRiskCap="false", InpMaxSpreadPoints=300)),
]


def parse_dec2026_pnl(report_htm_path):
    """Sum net P&L (Commission + Fee + Swap + Profit) of closed deals in 2026.12 from MT5 HTML Deals table."""
    if not os.path.exists(report_htm_path):
        return 0.0, 0
    html = decode_mt5(report_htm_path)
    dec_pnl = 0.0
    dec_n = 0
    col_dir = col_comm = col_fee = col_swap = col_prof = -1
    in_deals = False
    for tr_m in re.finditer(r"<tr[^>]*>(.*?)</tr>", html, re.S | re.I):
        row = tr_m.group(1)
        tds = [re.sub(r"<[^>]+>", "", x).strip() for x in re.findall(r"<t[dh][^>]*>(.*?)</t[dh]>", row, re.S | re.I)]
        if not tds:
            continue
        low = [x.lower() for x in tds]
        if "deal" in low and "profit" in low and "balance" in low:
            in_deals = True
            col_dir  = low.index("direction") if "direction" in low else 4
            col_comm = low.index("commission") if "commission" in low else -1
            col_fee  = low.index("fee") if "fee" in low else -1
            col_swap = low.index("swap") if "swap" in low else -1
            col_prof = low.index("profit")
            continue
        if not in_deals or len(tds) <= col_prof or not tds[0].startswith("2026.12."):
            continue
        if tds[col_dir].lower() not in ("out", "in/out"):
            continue
        def _f(idx):
            if idx < 0 or idx >= len(tds):
                return 0.0
            s = tds[idx].replace(" ", "").replace("\xa0", "").replace(",", "")
            try:
                return float(s)
            except Exception:
                return 0.0
        dec_pnl += _f(col_comm) + _f(col_fee) + _f(col_swap) + _f(col_prof)
        dec_n += 1
    return dec_pnl, dec_n


def main():
    out_path = os.path.join(RES, "p8_mt5_super_combo.txt")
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
        print(f"RUN {name} ({sym} Strat={strat}, Cap={extra['InpPortfolioRiskCap']}, ExecMode={exec_mode}) ...", flush=True)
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
        dec_pnl, dec_n = parse_dec2026_pnl(dst_rp if os.path.exists(dst_rp) else rp)

        logs = sorted(glob.glob(os.path.join(DATA, "Tester", "logs", "*.log")), key=os.path.getmtime)
        crit_lines, warn_lines, margin_lines = [], [], []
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
                elif "QN RISK margin cap" in l:
                    margin_lines.append(l)
                elif "QN EXEC fail" in l:
                    warn_lines.append(l)

        mo = rep.get("Monthly", [0])
        b = [
            f"=== {name} ({sym} Strat={strat}, Cap={extra['InpPortfolioRiskCap']}, ExecMode={exec_mode}, Dep=${dep}, rc={rc}, elapsed={el:.0f}s) ===",
            f"  Init: {init_line}",
            f"  Quality={rep.get('HistoryQuality')} Ticks={rep.get('Ticks')}",
            f"  Net={rep.get('NetProfit')} ({rep.get('ReturnPct')}) PF={rep.get('ProfitFactor')} WR={rep.get('ProfitTrades')} Trades={rep.get('TotalTrades')}",
            f"  Long={rep.get('LongWon')} | Short={rep.get('ShortWon')}",
            f"  EqDD={rep.get('EquityDD')} BalDD={rep.get('BalanceDD')} RF={rep.get('RecoveryFactor')} Sharpe={rep.get('Sharpe')} LR={rep.get('LRCorr')}",
            f"  MaxConsLoss={rep.get('MaxConsLoss')} MinLot0.01={rep.get('MinLotShare')}",
            f"  Monthly2026={mo} (min={min(mo)}) | Dec2026_Net=${dec_pnl:+,.2f} ({dec_n} deals)",
            f"  CritErrors={len(crit_lines)} ExecWarns={len(warn_lines)} MarginCaps={len(margin_lines)}",
        ]
        for ln in (crit_lines + margin_lines + warn_lines)[:5]:
            b.append("    LOG: " + ln[:200])
        txt_b = "\n".join(b) + "\n"
        print(txt_b, flush=True)
        blocks.append(txt_b)

    open(out_path, "w", encoding="utf-8").write("\n".join(blocks))
    print(f"[DONE Super Combo MT5 Verify -> {out_path}]", flush=True)


if __name__ == "__main__":
    main()
