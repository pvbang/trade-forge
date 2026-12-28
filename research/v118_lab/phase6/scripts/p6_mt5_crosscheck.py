"""Phase 6 Step 4: MT5 Strategy Tester CLI Real-Tick (Model=4) Verification on $10k & $50k.

Runs headless terminal64.exe on XAUUSD+ M15 (2026.01.02 -> 2026.12.24, Model=4 real ticks,
1% risk per trade) across all 5 Phase-6 modes on both $10,000 and $50,000 accounts.
Parses full HTML reports, monthly trade counts (zero-drought check), and checks Tester logs
for execution errors (10030, INVALID_STOPS, NO_MONEY).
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
TMP = os.path.join(os.environ.get("TEMP", r"C:\Users\phanv\AppData\Local\Temp"), "qn_p6_cross")
os.makedirs(TMP, exist_ok=True)

COMMON_INP = dict(
    InpLotMode=1,
    InpFixedLot=0.01,
    InpRiskPercent=1.0,
    InpDailyLossPct=0.0,
    InpMaxDrawdownPct=0.0,
    InpMaxTotalPos=0,
    InpAllowOverlap="true",
    InpNewsFilter="false",
    InpTesterGmt=0,
    InpMaxSpreadPoints=300,
    InpSlippagePoints=50,
    InpMagic=909,
    InpShowDashboard="false",
    InpShowSignals="false",
)

RUNS = [
    ("p6_trio_10k_r1",  "XAUUSD+", "M15", "2026.01.02", "2026.12.24", 10000,
     dict(COMMON_INP, InpStrategy=22, InpPortfolioRiskCap=3.0)),
    ("p6_trio_50k_r1",  "XAUUSD+", "M15", "2026.01.02", "2026.12.24", 50000,
     dict(COMMON_INP, InpStrategy=22, InpPortfolioRiskCap=3.0)),
    ("p6_combo_10k_r1", "XAUUSD+", "M15", "2026.01.02", "2026.12.24", 10000,
     dict(COMMON_INP, InpStrategy=23, InpPortfolioRiskCap=0.0)),
    ("p6_hiwr_10k_r1",  "XAUUSD+", "M15", "2026.01.02", "2026.12.24", 10000,
     dict(COMMON_INP, InpStrategy=24, InpPortfolioRiskCap=0.0)),
    ("p6_titan_10k_r1", "XAUUSD+", "M15", "2026.01.02", "2026.12.24", 10000,
     dict(COMMON_INP, InpStrategy=25, InpPortfolioRiskCap=0.0)),
    ("p6_ubsv2_50k_r1", "XAUUSD+", "M15", "2026.01.02", "2026.12.24", 50000,
     dict(COMMON_INP, InpStrategy=26, InpPortfolioRiskCap=0.0)),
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
    # Extract key cells from table rows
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

    # Parse monthly closed deals (out / in/out) from Deals table
    monthly = {f"2026.{mo:02d}": 0 for mo in range(1, 13)}
    lot_min_cnt = 0
    lot_tot_cnt = 0
    # Deals rows: <tr ...><td>2026.01.05 14:23:11</td><td>deal</td><td>XAUUSD+</td><td>buy/sell</td><td>in/out</td><td>0.03</td>...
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
    only = sys.argv[1:]
    out = []
    out_path = os.path.join(RES, "mt5_crosscheck_p6.txt")
    if not only:
        open(out_path, "w", encoding="utf-8").write("")

    for (name, sym, per, fd, td, dep, inp) in RUNS:
        if only and name not in only:
            continue
        ini = os.path.join(TMP, name + ".ini")
        lines = [
            "[Tester]",
            "Expert=Quantum Neon v1.18.ex5",
            f"Symbol={sym}",
            f"Period={per}",
            "Model=4",
            f"FromDate={fd}",
            f"ToDate={td}",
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
        print(f"RUN {name} (strat={inp['InpStrategy']}, dep=${dep}, {fd}..{td}) ...", flush=True)
        try:
            p = subprocess.run([TERM, "/config:" + ini], timeout=600)
            rc = p.returncode
        except subprocess.TimeoutExpired:
            rc = "TIMEOUT"
        el = time.time() - t0

        rep = parse_report(name, dep)
        # Copy HTML report into phase6/results/
        rp = os.path.join(DATA, name + ".htm")
        if os.path.exists(rp):
            shutil.copy2(rp, os.path.join(RES, name + "_report.htm"))

        # Check latest Tester log for errors
        logs = sorted(glob.glob(os.path.join(DATA, "Tester", "logs", "*.log")), key=os.path.getmtime)
        err_lines = []
        init_line = "NO INIT LOG"
        if logs:
            raw = open(logs[-1], "rb").read()
            s = raw[-8_000_000:].decode("utf-16-le", errors="ignore")
            ls = s.splitlines()
            last_init = -1
            for i, l in enumerate(ls):
                if "QN_INIT" in l:
                    last_init = i
            seg = ls[last_init:] if last_init >= 0 else []
            if seg:
                init_line = seg[0][:240]
            err_lines = [l for l in seg if ("QN EXEC fail" in l or "10030" in l or "NO_MONEY" in l or "INVALID_STOPS" in l)]

        block = [
            f"=== {name} ({sym} {per} {fd}..{td}, Dep=${dep}, rc={rc}, elapsed={el:.0f}s) ===",
            f"  Init: {init_line}",
            f"  Quality={rep.get('HistoryQuality')} Ticks={rep.get('Ticks')}",
            f"  Net={rep.get('NetProfit')} ({rep.get('ReturnPct')}) PF={rep.get('ProfitFactor')} WR={rep.get('ProfitTrades')} Trades={rep.get('TotalTrades')}",
            f"  Long={rep.get('LongWon')} | Short={rep.get('ShortWon')}",
            f"  EqDD={rep.get('EquityDD')} BalDD={rep.get('BalanceDD')} RF={rep.get('RecoveryFactor')} Sharpe={rep.get('Sharpe')} LR={rep.get('LRCorr')}",
            f"  MaxConsLoss={rep.get('MaxConsLoss')} MinLot0.01={rep.get('MinLotShare')}",
            f"  Monthly2026={rep.get('Monthly')} (min={min(rep.get('Monthly', [0]))})",
            f"  ExecErrors={len(err_lines)}",
        ]
        for eln in err_lines[:5]:
            block.append("    ERR: " + eln[:200])
        txt_b = "\n".join(block) + "\n"
        print(txt_b, flush=True)
        out.append(txt_b)
        with open(out_path, "a", encoding="utf-8") as f:
            f.write(txt_b + "\n")

    print("[DONE ALL MT5 CROSSCHECKS]", flush=True)


if __name__ == "__main__":
    main()
