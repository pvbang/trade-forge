#!/usr/bin/env python3
"""Quantum Neon v1.23 — Full MT5 Strategy Tester CLI (Model=4 Real Ticks) Verification.

Tests all 3 new Phase 9 Sniper Convex modes across 0ms / 100ms / Random delays, $1k & $10k,
Personal & Prop FTMO, plus v1.22 Non-Regression (Flagship Penta, Iron Stops) and BTCUSD multi-asset smoke:
  - Trio (17):   $1k 1% 100ms; $10k 1% (0ms, 100ms, Random); $10k Prop FTMO 0.25% Wknd=1 (100ms, Random)
  - Penta (18):  $1k 0.5% 100ms; $10k 0.5% (0ms, 100ms, Random); $10k 1.0% 100ms
  - Apex (19):   $10k 0.5% Cap 6R (100ms, Random)
  - NonReg:      Flagship Penta (0) $10k 1% 100ms; Iron Stops (13) $10k 1% 100ms
  - MultiAsset:  BTCUSD Sniper Convex Trio (17) $10k 0.5% MaxSpread=0 100ms

Saves report -> research/lab/phase9/results/v123_mt5_verify.txt
"""
import argparse
import glob
import os
import re
import shutil
import subprocess
import sys
import time

_THIS = os.path.dirname(os.path.abspath(__file__))
_LAB = os.path.dirname(os.path.dirname(_THIS))
sys.path.insert(0, os.path.join(_LAB, "phase6", "scripts"))
sys.path.insert(0, os.path.join(_LAB, "phase8", "scripts"))
from v119_mvp_tournament import TERM, DATA, parse_report, decode_mt5
from v122_mt5_verify import count_weekends_held

RES = os.path.join(os.path.dirname(_THIS), "results")
os.makedirs(RES, exist_ok=True)
TMP = os.path.join(os.environ.get("TEMP", r"C:\Users\phanv\AppData\Local\Temp"), "qn_v123_verify")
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

ALL_RUNS = [
    # Sniper Convex Trio (Enum 17)
    ("v123_sc_trio_1k_d100",       "trio",   "XAUUSD+", "2026.01.02", "2026.12.24",  1000, 100, dict(InpStrategy=17, InpRiskPercent=1.0,  InpPortfolioRiskCap=4.0)),
    ("v123_sc_trio_10k_d0",        "trio",   "XAUUSD+", "2026.01.02", "2026.12.24", 10000,   0, dict(InpStrategy=17, InpRiskPercent=1.0,  InpPortfolioRiskCap=4.0)),
    ("v123_sc_trio_10k_d100",      "trio",   "XAUUSD+", "2026.01.02", "2026.12.24", 10000, 100, dict(InpStrategy=17, InpRiskPercent=1.0,  InpPortfolioRiskCap=4.0)),
    ("v123_sc_trio_10k_drnd",      "trio",   "XAUUSD+", "2026.01.02", "2026.12.24", 10000,  -1, dict(InpStrategy=17, InpRiskPercent=1.0,  InpPortfolioRiskCap=4.0)),
    ("v123_sc_ftmo_10k_d100",      "trio",   "XAUUSD+", "2026.01.02", "2026.12.24", 10000, 100, dict(InpStrategy=17, InpRiskPercent=0.25, InpDailyLossPct=3.5, InpMaxDrawdownPct=7.5, InpPortfolioRiskCap=3.0, InpWeekendClose="true")),
    ("v123_sc_ftmo_10k_drnd",      "trio",   "XAUUSD+", "2026.01.02", "2026.12.24", 10000,  -1, dict(InpStrategy=17, InpRiskPercent=0.25, InpDailyLossPct=3.5, InpMaxDrawdownPct=7.5, InpPortfolioRiskCap=3.0, InpWeekendClose="true")),

    # Sniper Convex Penta (Enum 18)
    ("v123_sc_penta_1k_d100",      "penta",  "XAUUSD+", "2026.01.02", "2026.12.24",  1000, 100, dict(InpStrategy=18, InpRiskPercent=0.50, InpPortfolioRiskCap=6.0)),
    ("v123_sc_penta_10k_d0",       "penta",  "XAUUSD+", "2026.01.02", "2026.12.24", 10000,   0, dict(InpStrategy=18, InpRiskPercent=0.50, InpPortfolioRiskCap=6.0)),
    ("v123_sc_penta_10k_d100",     "penta",  "XAUUSD+", "2026.01.02", "2026.12.24", 10000, 100, dict(InpStrategy=18, InpRiskPercent=0.50, InpPortfolioRiskCap=6.0)),
    ("v123_sc_penta_10k_drnd",     "penta",  "XAUUSD+", "2026.01.02", "2026.12.24", 10000,  -1, dict(InpStrategy=18, InpRiskPercent=0.50, InpPortfolioRiskCap=6.0)),
    ("v123_sc_penta_10k_1pct",     "penta",  "XAUUSD+", "2026.01.02", "2026.12.24", 10000, 100, dict(InpStrategy=18, InpRiskPercent=1.0,  InpPortfolioRiskCap=6.0)),

    # Apex Hybrid (Enum 19: Flagship Penta + 0.5x Sniper Convex Trio)
    ("v123_apex_10k_d100",         "apex",   "XAUUSD+", "2026.01.02", "2026.12.24", 10000, 100, dict(InpStrategy=19, InpRiskPercent=0.50, InpPortfolioRiskCap=6.0)),
    ("v123_apex_10k_drnd",         "apex",   "XAUUSD+", "2026.01.02", "2026.12.24", 10000,  -1, dict(InpStrategy=19, InpRiskPercent=0.50, InpPortfolioRiskCap=6.0)),

    # Non-Regression (v1.22 Flagship Penta & Iron Stops) + Multi-Asset BTCUSD Smoke
    ("v123_nonreg_penta_10k_d100", "nonreg", "XAUUSD+", "2026.01.02", "2026.12.24", 10000, 100, dict(InpStrategy=0,  InpRiskPercent=1.0,  InpPortfolioRiskCap=0.0)),
    ("v123_nonreg_iron_10k_d100",  "nonreg", "XAUUSD+", "2026.01.02", "2026.12.24", 10000, 100, dict(InpStrategy=13, InpRiskPercent=1.0,  InpAllowOverlap="false", InpPortfolioRiskCap=0.0)),
    ("v123_btc_sc_trio_10k_d100",  "nonreg", "BTCUSD",  "2026.01.02", "2026.12.24", 10000, 100, dict(InpStrategy=17, InpRiskPercent=0.50, InpPortfolioRiskCap=4.0, InpMaxSpreadPoints=0)),
]


def parse_extra_stats(htm_path):
    """Extract Realized R:R, Max Winner $, MaxCL, and 0.01 min-lot clamp % from MT5 HTML report."""
    out = dict(rr=0.0, max_win=0.0, max_cl=0, minlot_pct=0.0, avg_w=0.0, avg_l=0.0)
    if not os.path.exists(htm_path):
        return out
    html = decode_mt5(htm_path)
    def _num(pat):
        m = re.search(pat, html, re.S | re.I)
        if not m:
            return 0.0
        s = re.sub(r"[^0-9.\-]", "", m.group(1).replace(" ", ""))
        try:
            return float(s)
        except Exception:
            return 0.0

    avg_w = _num(r"Average\s+profit\s+trade:.*?<td[^>]*><b>([^<]+)</b>")
    avg_l = abs(_num(r"Average\s+loss\s+trade:.*?<td[^>]*><b>([^<]+)</b>"))
    max_w = _num(r"Largest\s+profit\s+trade:.*?<td[^>]*><b>([^<]+)</b>")
    mcl_m = re.search(r"Maximum\s+consecutive\s+losses.*?<td[^>]*><b>(\d+)", html, re.S | re.I)
    out["avg_w"] = avg_w
    out["avg_l"] = avg_l
    out["rr"] = (avg_w / avg_l) if avg_l > 1e-9 else 0.0
    out["max_win"] = max_w
    out["max_cl"] = int(mcl_m.group(1)) if mcl_m else 0

    # Min-lot 0.01 clamp % across IN deals
    in_deals = False
    hdr = []
    n_in = 0
    n_min = 0
    for m in re.finditer(r"<tr[^>]*>(.*?)</tr>", html, re.S | re.I):
        tds = [re.sub(r"<[^>]+>", "", x).strip() for x in re.findall(r"<t[dh][^>]*>(.*?)</t[dh]>", m.group(1), re.S | re.I)]
        if not tds:
            continue
        low = [x.lower() for x in tds]
        if "deal" in low and "volume" in low and "direction" in low:
            hdr = low
            in_deals = True
            continue
        if not in_deals or len(tds) < len(hdr):
            continue
        if tds[hdr.index("direction")].lower() == "in":
            n_in += 1
            try:
                v = float(tds[hdr.index("volume")].replace(" ", ""))
                if v <= 0.0101:
                    n_min += 1
            except Exception:
                pass
    out["minlot_pct"] = (100.0 * n_min / n_in) if n_in > 0 else 0.0
    return out


def parse_htm_full(htm_path):
    """Parse Total Net Profit, PF, Total Trades, WR%, and Maximal Equity DD% directly from MT5 HTML."""
    out = dict(trades=0, wr=0.0, pf=0.0, net=0.0, eq_dd_pct=0.0)
    if not os.path.exists(htm_path):
        return out
    html = decode_mt5(htm_path)
    def _f(pat):
        m = re.search(pat, html, re.S | re.I)
        if not m:
            return 0.0
        s = re.sub(r"[^0-9.\-]", "", m.group(1).replace(" ", ""))
        try:
            return float(s)
        except Exception:
            return 0.0
    out["net"] = _f(r"Total\s+Net\s+Profit:.*?<td[^>]*><b>([^<]+)</b>")
    out["pf"] = _f(r"Profit\s+Factor:.*?<td[^>]*><b>([^<]+)</b>")
    out["trades"] = int(_f(r"Total\s+Trades:.*?<td[^>]*><b>([^<]+)</b>"))
    m_wr = re.search(r"Profit\s+Trades\s*\([^)]*\):.*?<td[^>]*><b>\d+\s*\(([0-9.]+)%\)</b>", html, re.S | re.I)
    if m_wr:
        out["wr"] = float(m_wr.group(1))
    m_dd = re.search(r"Equity\s+Drawdown\s+Maximal:.*?<td[^>]*><b>[^<(]+\(([0-9.]+)%\)</b>", html, re.S | re.I)
    if m_dd:
        out["eq_dd_pct"] = float(m_dd.group(1))
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--groups", default="trio,penta,apex,nonreg")
    ap.add_argument("--names", default="")
    ap.add_argument("--parse-only", action="store_true")
    args = ap.parse_args()
    want = set(g.strip() for g in args.groups.split(",") if g.strip())
    want_names = set(n.strip() for n in args.names.split(",") if n.strip())

    lines = ["=" * 145, "QUANTUM NEON v1.23 — MT5 STRATEGY TESTER (Model=4 REAL TICKS) VERIFICATION", "=" * 145]
    for name, grp, sym, from_d, to_d, dep, exec_mode, ov in ALL_RUNS:
        if want_names and name not in want_names:
            continue
        if not want_names and grp not in want:
            continue
        inp = dict(BASE_INP)
        inp.update(ov)
        rc = 0
        el = 0.0
        if not args.parse_only:
            ini = os.path.join(TMP, name + ".ini")
            cfg_lines = [
                "[Tester]",
                "Expert=Quantum Neon v1.23.ex5",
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
            open(ini, "w", encoding="utf-8").write("\n".join(cfg_lines) + "\n")

            t0 = time.time()
            print(f"RUN {name} ({sym} Strat={inp['InpStrategy']} Dep=${dep} Risk={inp['InpRiskPercent']}% Mode={exec_mode}) ...", flush=True)
            try:
                p = subprocess.run([TERM, "/config:" + ini], timeout=420)
                rc = p.returncode
            except subprocess.TimeoutExpired:
                rc = "TIMEOUT"
            el = time.time() - t0

        rp = os.path.join(DATA, name + ".htm")
        dst_rp = os.path.join(RES, name + "_report.htm")
        if not args.parse_only and os.path.exists(rp):
            shutil.copy2(rp, dst_rp)
        htm_use = dst_rp if os.path.exists(dst_rp) else rp
        rep = parse_htm_full(htm_use)
        ex = parse_extra_stats(htm_use)
        wknd = count_weekends_held(htm_use)

        # Scan Tester log for CritErrors & QN_TESTER_GUARD
        crit_cnt = 0
        guard_line = ""
        logs = sorted(glob.glob(os.path.join(DATA, "Tester", "logs", "*.log")), key=os.path.getmtime)
        if logs:
            raw = open(logs[-1], "rb").read()
            s = raw[-8_000_000:].decode("utf-16-le", errors="ignore")
            ls = s.splitlines()
            last_init = -1
            for i, l in enumerate(ls):
                if "QN_INIT" in l:
                    last_init = i
            if last_init >= 0:
                for l in ls[last_init:]:
                    if "QN_TESTER_GUARD" in l:
                        guard_line = l.strip().split("\t")[-1]
                    if any(k in l for k in ("invalid stops", "no money", "array out of range", "zero divide", "critical error", "QN_INIT_FAIL")):
                        crit_cnt += 1

        row = (
            f"  {name:28s} | rc={rc} {el:5.1f}s | Tr={rep.get('trades',0):4d} WR={rep.get('wr',0):4.1f}% "
            f"RR={ex['rr']:4.2f}x MaxW=${ex['max_win']:7.1f} PF={rep.get('pf',0):4.2f} "
            f"Net=${rep.get('net',0):+10.2f} ({rep.get('net',0)/dep*100:+6.1f}%) EqDD={rep.get('eq_dd_pct',0):5.2f}% "
            f"CL={ex['max_cl']:2d} 0.01={ex['minlot_pct']:4.1f}% Wknd={wknd:2d} Crit={crit_cnt}"
        )
        print(row, flush=True)
        lines.append(row)
        if guard_line:
            lines.append(f"    -> {guard_line}")

    out_p = os.path.join(RES, "v123_mt5_verify.txt")
    open(out_p, "w", encoding="utf-8").write("\n".join(lines) + "\n")
    print(f"\nSaved -> {out_p}", flush=True)


if __name__ == "__main__":
    main()
