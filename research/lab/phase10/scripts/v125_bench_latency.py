#!/usr/bin/env python3
"""Quantum Neon v1.25 — OnTick() Microsecond Latency Benchmark (HolidayGuard=ON & WeekendClose=ON).

Instruments a temporary copy in MT5 `MQL5/Experts/QuantumNeonBench/` (never touching repo files),
runs Model=4 Real Ticks on XAUUSD+ (2026.01.02..2026.04.01), measures avg/p50/p95/p99/max us,
asserts avg_us < 0.50 us/tick, and cleans up the temporary bench directory on exit.

Saves -> research/lab/phase10/results/v125_bench_latency.txt
"""
import glob
import os
import re
import shutil
import subprocess
import sys
import time

_THIS = os.path.dirname(os.path.abspath(__file__))
_P10 = os.path.dirname(_THIS)
_LAB = os.path.dirname(_P10)
sys.path.insert(0, os.path.join(_LAB, "phase6", "scripts"))
sys.path.insert(0, os.path.join(_LAB, "phase8", "scripts"))
from v119_mvp_tournament import TERM, DATA
from v122_bench_latency import METAEDITOR, SRC_DIR, BENCH_DIR, instrument_mq5

RES_DIR = os.path.join(_P10, "results")
os.makedirs(RES_DIR, exist_ok=True)
TMP_DIR = os.path.join(os.environ.get("TEMP", r"C:\Users\phanv\AppData\Local\Temp"), "qn_v125_bench")
os.makedirs(TMP_DIR, exist_ok=True)


def build_bench(tag):
    if os.path.isdir(BENCH_DIR):
        shutil.rmtree(BENCH_DIR)
    shutil.copytree(SRC_DIR, BENCH_DIR)
    mq5_name = "Quantum Neon v1.25.mq5"
    src_txt = open(os.path.join(BENCH_DIR, mq5_name), "r", encoding="utf-8").read()
    inst_txt = instrument_mq5(src_txt, tag)
    bench_mq5 = f"_bench_{tag}.mq5"
    open(os.path.join(BENCH_DIR, bench_mq5), "w", encoding="utf-8").write(inst_txt)
    log = os.path.join(BENCH_DIR, "_bench_build.log")
    subprocess.run([METAEDITOR, f"/compile:{os.path.join(BENCH_DIR, bench_mq5)}", f"/log:{log}"], timeout=180)
    raw = open(log, "rb").read().decode("utf-16", errors="replace")
    m = re.search(r"Result:\s*(\d+)\s*errors?,\s*(\d+)\s*warnings?", raw)
    assert m and int(m.group(1)) == 0, f"Bench compile failed:\n{raw[-1500:]}"
    ex5_src = os.path.join(BENCH_DIR, f"_bench_{tag}.ex5")
    ex5_dst = os.path.join(DATA, "MQL5", "Experts", f"_bench_{tag}.ex5")
    shutil.copy2(ex5_src, ex5_dst)
    return f"_bench_{tag}.ex5", ex5_dst


def run_bench_case(ex5_rel, tag, strat_id, risk_pct, cap_r, wknd="true"):
    ini = os.path.join(TMP_DIR, f"bench_{tag}.ini")
    lines = [
        "[Tester]",
        f"Expert={ex5_rel}",
        "Symbol=XAUUSD+",
        "Period=M15",
        "Model=4",
        "ExecutionMode=100",
        "FromDate=2026.01.02",
        "ToDate=2026.04.01",
        "Deposit=10000",
        "Currency=USD",
        "Leverage=100",
        "Optimization=0",
        "ForwardMode=0",
        f"Report=bench_{tag}",
        "ReplaceReport=1",
        "ShutdownTerminal=1",
        "Visual=0",
        "[TesterInputs]",
        f"InpStrategy={strat_id}",
        "InpLotMode=1",
        f"InpRiskPercent={risk_pct}",
        f"InpPortfolioRiskCap={cap_r}",
        "InpAllowOverlap=true",
        "InpNewsFilter=true",
        "InpHolidayGuard=true",
        f"InpWeekendClose={wknd}",
        "InpMaxSpreadPoints=300",
        "InpShowDashboard=false",
        "InpShowSignals=false",
    ]
    open(ini, "w", encoding="utf-8").write("\n".join(lines) + "\n")
    t0 = time.time()
    subprocess.run([TERM, "/config:" + ini], timeout=360)
    el = time.time() - t0
    logs = sorted(glob.glob(os.path.join(DATA, "Tester", "logs", "*.log")), key=os.path.getmtime)
    bench_line = "NO QN_BENCH_TICK FOUND"
    if logs:
        p = logs[-1]
        fsize = os.path.getsize(p)
        tail = min(fsize, 4_000_000)
        offset = (fsize - tail) & ~1
        with open(p, "rb") as f:
            f.seek(offset)
            raw = f.read()
        s = raw.decode("utf-16-le", errors="ignore")
        for l in reversed(s.splitlines()):
            if "QN_BENCH_TICK" in l and f"tag={tag}" in l:
                bench_line = l.strip().split("\t")[-1]
                break
    return f"{tag:28s} ({el:5.1f}s) | {bench_line}"


def main():
    out_lines = [
        "=" * 125,
        "QUANTUM NEON v1.25 — OnTick() MICROSECOND LATENCY BENCHMARK (XAUUSD+ Q1 2026 REAL TICKS, HolidayGuard=ON)",
        "=" * 125,
    ]
    cleanup_ex5 = []
    try:
        for tag, sid, rp, cap, wk in [
            ("v125_apex_hol_wknd",  0, 1.0, 0.0, "true"),
            ("v125_penta_ftmo_hol", 1, 0.3, 3.0, "true"),
        ]:
            ex5, ex5_dst = build_bench(tag)
            cleanup_ex5.append(ex5_dst)
            res = run_bench_case(ex5, tag, sid, rp, cap, wk)
            print(res, flush=True)
            out_lines.append(res)
            m = re.search(r"avg_us=([0-9.]+)", res)
            assert m and float(m.group(1)) < 0.50, f"Latency threshold exceeded: {res}"
    finally:
        for p in cleanup_ex5:
            if os.path.exists(p):
                os.remove(p)
        if os.path.isdir(BENCH_DIR):
            shutil.rmtree(BENCH_DIR, ignore_errors=True)
    out_p = os.path.join(RES_DIR, "v125_bench_latency.txt")
    open(out_p, "w", encoding="utf-8").write("\n".join(out_lines) + "\n")
    print(f"Saved -> {out_p}", flush=True)


if __name__ == "__main__":
    main()
