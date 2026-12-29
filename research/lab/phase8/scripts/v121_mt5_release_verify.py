#!/usr/bin/env python3
"""Quantum Neon v1.21 — MT5 Strategy Tester CLI Release Verification (Model=4 Real Ticks).

Reads inputs directly from the shipped UTF-16LE `.set` presets in `presets/`
(overriding only InpShowDashboard=false, InpShowSignals=false for non-visual speed)
and executes 5 verification runs on XAUUSD+ M15 (2026.01.02 -> 2026.12.24, Leverage 1:100):
  1. v121_personal_1k_d100   : QuantumNeon_Personal_MaxProfit.set, $1,000,  100 ms
  2. v121_personal_10k_d100  : QuantumNeon_Personal_MaxProfit.set, $10,000, 100 ms
  3. v121_prop_ftmo_10k_d100 : QuantumNeon_Prop_FTMO.set,          $10,000, 100 ms
  4. v121_prop_ftmo_10k_drnd : QuantumNeon_Prop_FTMO.set,          $10,000, Random delay
  5. v121_prop_ftmo_25k_d100 : QuantumNeon_Prop_FTMO.set,          $25,000, 100 ms

Extracts:
  - Standard MT5 HTML metrics (Net$, Net%, PF, WR, Trades, EqDD%, BalDD%, RF, LR, MaxCL, Monthly2026, MinLot0.01)
  - Tick-exact `QN_TESTER_GUARD` telemetry from Tester log (worstDailyEqDD%, $, maxPeakEqDD%, dayLockHits, stopped)
  - Realized worst single-day CE(S)T P&L from HTML Deals table ($ and % of initial deposit)
  - CritErrors, ExecWarns, MarginCaps

Saves full report -> research/lab/phase8/results/v121_mt5_release_verify.txt
"""
import os
import re
import sys
import glob
import time
import shutil
import datetime as dt
from zoneinfo import ZoneInfo
import subprocess

_THIS = os.path.dirname(os.path.abspath(__file__))
_LAB = os.path.dirname(os.path.dirname(_THIS))
_ROOT = os.path.dirname(os.path.dirname(_LAB))
sys.path.insert(0, os.path.join(_LAB, "phase6", "scripts"))
from v119_mvp_tournament import TERM, DATA, parse_report, decode_mt5

PRESETS_DIR = os.path.join(_ROOT, "presets")
RES = os.path.join(os.path.dirname(_THIS), "results")
os.makedirs(RES, exist_ok=True)
TMP = os.path.join(os.environ.get("TEMP", r"C:\Users\phanv\AppData\Local\Temp"), "qn_v121_release")
os.makedirs(TMP, exist_ok=True)
PRAGUE = ZoneInfo("Europe/Prague")
US_NY = ZoneInfo("America/New_York")

RUNS = [
    ("v121_personal_1k_d100",   "QuantumNeon_Personal_MaxProfit.set",  1000, 100),
    ("v121_personal_10k_d100",  "QuantumNeon_Personal_MaxProfit.set", 10000, 100),
    ("v121_prop_ftmo_10k_d100", "QuantumNeon_Prop_FTMO.set",          10000, 100),
    ("v121_prop_ftmo_10k_drnd", "QuantumNeon_Prop_FTMO.set",          10000,  -1),
    ("v121_prop_ftmo_25k_d100", "QuantumNeon_Prop_FTMO.set",          25000, 100),
]


def load_preset_kv(preset_name):
    p = os.path.join(PRESETS_DIR, preset_name)
    txt = open(p, "rb").read().decode("utf-16")
    out = {}
    for line in txt.splitlines():
        line = line.strip()
        if not line or "=" not in line:
            continue
        k, v = line.split("=", 1)
        out[k.strip()] = v.strip()
    return out


def server_to_prague_date(ts_str):
    """Convert Vantage server timestamp (UTC+2 winter / UTC+3 US DST) to Prague CE(S)T date."""
    naive = dt.datetime.strptime(ts_str, "%Y.%m.%d %H:%M:%S")
    # Check US DST on that date (2nd Sunday Mar -> 1st Sunday Nov)
    ny_probe = dt.datetime(naive.year, naive.month, naive.day, 12, 0, tzinfo=US_NY)
    off_h = 3 if ny_probe.dst() and ny_probe.dst().total_seconds() > 0 else 2
    utc_dt = (naive - dt.timedelta(hours=off_h)).replace(tzinfo=dt.timezone.utc)
    return utc_dt.astimezone(PRAGUE).date()


def parse_deals_daily_and_dec(report_htm_path, deposit):
    """Extract worst realized single-day CE(S)T P&L ($ & %) and Dec 2026 P&L from HTML Deals table."""
    if not os.path.exists(report_htm_path):
        return 0.0, 0.0, "N/A", 0.0, 0
    html = decode_mt5(report_htm_path)
    day_pnl = {}
    dec_pnl = 0.0
    dec_n = 0
    col_dir = col_comm = col_fee = col_swap = col_prof = -1
    in_deals = False
    for tr_m in re.finditer(r"<tr[^>]*>(.*?)</tr>", html, re.S | re.I):
        tds = [re.sub(r"<[^>]+>", "", x).strip() for x in re.findall(r"<t[dh][^>]*>(.*?)</t[dh]>", tr_m.group(1), re.S | re.I)]
        if not tds:
            continue
        low = [x.lower() for x in tds]
        if "deal" in low and "profit" in low and "balance" in low:
            in_deals = True
            col_dir = low.index("direction") if "direction" in low else 4
            col_comm = low.index("commission") if "commission" in low else -1
            col_fee = low.index("fee") if "fee" in low else -1
            col_swap = low.index("swap") if "swap" in low else -1
            col_prof = low.index("profit")
            continue
        if not in_deals or len(tds) <= col_prof or not re.match(r"^\d{4}\.\d{2}\.\d{2}\s+\d{2}:\d{2}:\d{2}$", tds[0]):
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
        net = _f(col_comm) + _f(col_fee) + _f(col_swap) + _f(col_prof)
        pday = server_to_prague_date(tds[0])
        day_pnl[pday] = day_pnl.get(pday, 0.0) + net
        if tds[0].startswith("2026.12."):
            dec_pnl += net
            dec_n += 1

    if not day_pnl:
        return 0.0, 0.0, "N/A", dec_pnl, dec_n
    worst_day = min(day_pnl, key=lambda d: day_pnl[d])
    worst_usd = day_pnl[worst_day]
    worst_pct = 100.0 * worst_usd / deposit
    return worst_usd, worst_pct, str(worst_day), dec_pnl, dec_n


def main():
    out_path = os.path.join(RES, "v121_mt5_release_verify.txt")
    blocks = []
    for name, preset_fn, dep, exec_mode in RUNS:
        inp = load_preset_kv(preset_fn)
        inp["InpShowDashboard"] = "false"
        inp["InpShowSignals"] = "false"
        ini = os.path.join(TMP, name + ".ini")
        lines = [
            "[Tester]",
            "Expert=Quantum Neon v1.21.ex5",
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
        print(f"RUN {name} ({preset_fn}, Dep=${dep}, ExecMode={exec_mode}) ...", flush=True)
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
            f"=== {name} ({preset_fn}, Dep=${dep}, ExecMode={exec_mode}, rc={rc}, elapsed={el:.0f}s) ===",
            f"  Init: {init_line}",
            f"  GuardTelemetry: {tester_guard}",
            f"  Quality={rep.get('HistoryQuality')} Ticks={rep.get('Ticks')}",
            f"  Net={rep.get('NetProfit')} ({rep.get('ReturnPct')}) PF={rep.get('ProfitFactor')} WR={rep.get('ProfitTrades')} Trades={rep.get('TotalTrades')}",
            f"  Long={rep.get('LongWon')} | Short={rep.get('ShortWon')}",
            f"  EqDD={rep.get('EquityDD')} BalDD={rep.get('BalanceDD')} RF={rep.get('RecoveryFactor')} Sharpe={rep.get('Sharpe')} LR={rep.get('LRCorr')}",
            f"  MaxConsLoss={rep.get('MaxConsLoss')} MinLot0.01={rep.get('MinLotShare')}",
            f"  WorstRealizedCestDay={w_day}: ${w_usd:+,.2f} ({w_pct:+.2f}% of init) | Dec2026=${dec_pnl:+,.2f} ({dec_n} deals)",
            f"  Monthly2026={mo} (min={min(mo)})",
            f"  CritErrors={len(crit_lines)} ExecWarns={len(warn_lines)} MarginCaps={len(margin_lines)} GuardTriggers={len(guard_lines)}",
        ]
        for ln in (crit_lines + guard_lines + margin_lines + warn_lines)[:5]:
            b.append("    LOG: " + ln[:200])
        txt_b = "\n".join(b) + "\n"
        print(txt_b, flush=True)
        blocks.append(txt_b)

    open(out_path, "w", encoding="utf-8").write("\n".join(blocks))
    print(f"[DONE v1.21 MT5 Release Verify -> {out_path}]", flush=True)


if __name__ == "__main__":
    main()
