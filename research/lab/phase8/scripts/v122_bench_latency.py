#!/usr/bin/env python3
"""Quantum Neon v1.21 vs v1.22 — OnTick() Microsecond Latency & UI Overhead Benchmark.

Builds an instrumented temporary copy in MT5's `MQL5/Experts/QuantumNeonBench/`
(NEVER modifying repo source files) that measures every `OnTick()` duration via
`GetMicrosecondCount()` into a zero-allocation fixed histogram (0..2047 us @ 1us,
2048..12287 us @ 10us, overflow, sum, count, max) and also benchmarks UI render
path (`QN_UpdateDash`, `CQNDash::CalcStateHash`, `CQNDash::BakeStaticFull`,
`CQNDash::Draw`) in a controlled micro-loop when `InpShowDashboard=true`.

Usage:
    python research/lab/phase8/scripts/v122_bench_latency.py --tag v121
    python research/lab/phase8/scripts/v122_bench_latency.py --tag v122 --cleanup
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
_ROOT = os.path.dirname(os.path.dirname(_LAB))
sys.path.insert(0, os.path.join(_LAB, "phase6", "scripts"))
from v119_mvp_tournament import TERM, DATA, decode_mt5

METAEDITOR = r"C:\Program Files\MetaTrader 5\MetaEditor64.exe"
SRC_DIR = os.path.join(_ROOT, "ea", "QuantumNeon")
BENCH_DIR = os.path.join(DATA, "MQL5", "Experts", "QuantumNeonBench")
RES_DIR = os.path.join(os.path.dirname(_THIS), "results")
os.makedirs(RES_DIR, exist_ok=True)
TMP_DIR = os.path.join(os.environ.get("TEMP", r"C:\Users\phanv\AppData\Local\Temp"), "qn_v122_bench")
os.makedirs(TMP_DIR, exist_ok=True)

BENCH_GLOBALS = r"""
//=== [QN_BENCH] zero-allocation microsecond histogram ===
ulong g_bCount = 0;
ulong g_bSumUs = 0;
ulong g_bMaxUs = 0;
uint  g_bH1[2048];
uint  g_bH10[1024];
uint  g_bHOver = 0;

void QN_BenchInit()
{
   g_bCount = 0; g_bSumUs = 0; g_bMaxUs = 0; g_bHOver = 0;
   ArrayInitialize(g_bH1, 0);
   ArrayInitialize(g_bH10, 0);
}

void QN_BenchRecord(ulong dt)
{
   g_bCount++;
   g_bSumUs += dt;
   if(dt > g_bMaxUs) g_bMaxUs = dt;
   if(dt < 2048UL) g_bH1[(int)dt]++;
   else if(dt < 12288UL) g_bH10[(int)((dt - 2048UL) / 10UL)]++;
   else g_bHOver++;
}

ulong QN_BenchPct(double q)
{
   if(g_bCount == 0) return 0;
   ulong target = (ulong)MathCeil((double)g_bCount * q);
   if(target == 0) target = 1;
   ulong acc = 0;
   for(int i = 0; i < 2048; i++)
   {
      acc += g_bH1[i];
      if(acc >= target) return (ulong)i;
   }
   for(int i = 0; i < 1024; i++)
   {
      acc += g_bH10[i];
      if(acc >= target) return 2048UL + (ulong)i * 10UL;
   }
   return g_bMaxUs;
}

void QN_BenchPrint(string tag)
{
   double avg = (g_bCount > 0) ? ((double)g_bSumUs / (double)g_bCount) : 0.0;
   PrintFormat("QN_BENCH_TICK tag=%s count=%I64u avg_us=%.3f p50_us=%I64u p95_us=%I64u p99_us=%I64u max_us=%I64u over=%u",
               tag, g_bCount, avg, QN_BenchPct(0.50), QN_BenchPct(0.95), QN_BenchPct(0.99), g_bMaxUs, g_bHOver);
   if(InpShowDashboard)
   {
      datetime now = TimeCurrent();
      double eq = AccountInfoDouble(ACCOUNT_EQUITY);
      ulong u0 = GetMicrosecondCount();
      for(int i = 0; i < 1000; i++) QN_UpdateDash(now, eq + (double)(i % 3) * 0.01);
      ulong u1 = GetMicrosecondCount();
      PrintFormat("QN_BENCH_UI tag=%s update_dash_avg_us=%.3f (1000 calls=%I64u us)", tag, (double)(u1 - u0) / 1000.0, (u1 - u0));
   }
   else
   {
      PrintFormat("QN_BENCH_UI tag=%s update_dash_avg_us=0.000 (dashboard disabled)", tag);
   }
}
//=== [/QN_BENCH] ===
"""


def instrument_mq5(src_text, tag):
    # 1. Inject globals right before `int OnInit()`
    assert "int OnInit()" in src_text, "int OnInit() not found"
    src_text = src_text.replace("int OnInit()", BENCH_GLOBALS + "\nint OnInit()", 1)

    # 2. Call QN_BenchInit() at start of OnInit()
    src_text = re.sub(r"(int\s+OnInit\s*\(\s*\)\s*\{)", r"\1\n   QN_BenchInit();", src_text, count=1)

    # 3. Call QN_BenchPrint() at start of OnDeinit()
    src_text = re.sub(
        r"(void\s+OnDeinit\s*\([^)]*\)\s*\{)",
        rf'\1\n   QN_BenchPrint("{tag}");',
        src_text,
        count=1,
    )

    # 4. Rename `void OnTick()` -> `void _QN_OrigOnTick()` and wrap it
    m = re.search(r"\bvoid\s+OnTick\s*\(\s*\)", src_text)
    assert m, "void OnTick() not found"
    src_text = src_text[: m.start()] + "void _QN_OrigOnTick()" + src_text[m.end() :]
    wrapper = """
void OnTick()
{
   ulong _bt0 = GetMicrosecondCount();
   _QN_OrigOnTick();
   ulong _bt1 = GetMicrosecondCount();
   QN_BenchRecord(_bt1 - _bt0);
}
"""
    src_text = src_text + "\n" + wrapper
    return src_text


def build_bench_ex5(tag):
    if os.path.isdir(BENCH_DIR):
        shutil.rmtree(BENCH_DIR)
    shutil.copytree(SRC_DIR, BENCH_DIR)
    mq5s = sorted(f for f in os.listdir(SRC_DIR) if f.lower().endswith(".mq5"))
    assert mq5s, f"No .mq5 in {SRC_DIR}"
    mq5_name = mq5s[-1]
    src_txt = open(os.path.join(BENCH_DIR, mq5_name), "r", encoding="utf-8").read()
    inst_txt = instrument_mq5(src_txt, tag)
    bench_mq5 = f"_bench_{tag}.mq5"
    open(os.path.join(BENCH_DIR, bench_mq5), "w", encoding="utf-8").write(inst_txt)
    log = os.path.join(BENCH_DIR, "_bench_build.log")
    if os.path.exists(log):
        os.remove(log)
    subprocess.run([METAEDITOR, f"/compile:{os.path.join(BENCH_DIR, bench_mq5)}", f"/log:{log}"], timeout=180)
    assert os.path.exists(log), "MetaEditor bench compile log missing"
    txt = decode_mt5(log)
    m = re.search(r"Result:\s*(\d+)\s*errors?,\s*(\d+)\s*warnings?", txt)
    assert m and int(m.group(1)) == 0, f"Bench compile failed:\n{txt[-1500:]}"
    ex5_src = os.path.join(BENCH_DIR, f"_bench_{tag}.ex5")
    ex5_dst = os.path.join(DATA, "MQL5", "Experts", f"_bench_{tag}.ex5")
    shutil.copy2(ex5_src, ex5_dst)
    print(f"[bench-build] {mq5_name} -> {ex5_dst} (errors={m.group(1)} warnings={m.group(2)})", flush=True)
    return f"_bench_{tag}.ex5"


def run_case(ex5_name, run_name, dash_on, to_date="2026.02.01"):
    ini = os.path.join(TMP_DIR, run_name + ".ini")
    dash_val = "true" if dash_on else "false"
    lines = [
        "[Tester]",
        f"Expert={ex5_name}",
        "Symbol=XAUUSD+",
        "Period=M15",
        "Model=4",
        "ExecutionMode=100",
        "FromDate=2026.01.02",
        f"ToDate={to_date}",
        "Deposit=10000",
        "Currency=USD",
        "Leverage=100",
        "Optimization=0",
        "ForwardMode=0",
        f"Report={run_name}",
        "ReplaceReport=1",
        "ShutdownTerminal=1",
        "Visual=0",
        "[TesterInputs]",
        "InpStrategy=0",
        "InpLotMode=1",
        "InpFixedLot=0.01",
        "InpRiskPercent=1.0",
        "InpDailyLossPct=0.0",
        "InpMaxDrawdownPct=0.0",
        "InpMaxTotalPos=0",
        "InpAllowOverlap=true",
        "InpPortfolioRiskCap=0.0",
        "InpGlobalRiskCap=false",
        "InpNewsFilter=true",
        "InpNewsImpact=0",
        "InpNewsBeforeMin=30",
        "InpNewsAfterMin=30",
        "InpTesterGmt=0",
        "InpMaxSpreadPoints=300",
        "InpSlippagePoints=50",
        "InpMagic=909",
        f"InpShowDashboard={dash_val}",
        f"InpShowSignals={dash_val}",
    ]
    open(ini, "w", encoding="utf-8").write("\n".join(lines) + "\n")
    t0 = time.time()
    print(f"RUN {run_name} (Dash={dash_val}) ...", flush=True)
    p = subprocess.run([TERM, "/config:" + ini], timeout=300)
    el = time.time() - t0

    logs = sorted(glob.glob(os.path.join(DATA, "Tester", "logs", "*.log")), key=os.path.getmtime)
    bench_line = "NO QN_BENCH_TICK"
    ui_line = ""
    if logs:
        raw = open(logs[-1], "rb").read()
        s = raw[-5_000_000:].decode("utf-16-le", errors="ignore")
        for ln in reversed(s.splitlines()):
            if "QN_BENCH_UI" in ln and not ui_line:
                ui_line = ln.strip()
            if "QN_BENCH_TICK" in ln and bench_line == "NO QN_BENCH_TICK":
                bench_line = ln.strip()
            if ui_line and bench_line != "NO QN_BENCH_TICK":
                break
    res_line = f"[{run_name}] rc={p.returncode} wall={el:.2f}s | {bench_line}"
    if ui_line:
        res_line += f"\n  UI: {ui_line}"
    print(res_line, flush=True)
    return res_line


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--tag", required=True, help="v121 or v122")
    ap.add_argument("--to-date", default="2026.02.01")
    ap.add_argument("--cleanup", action="store_true", help="Remove temporary bench artifacts after run")
    args = ap.parse_args()

    ex5_name = build_bench_ex5(args.tag)
    out_lines = []
    out_lines.append(run_case(ex5_name, f"bench_{args.tag}_dash_off", False, args.to_date))
    out_lines.append(run_case(ex5_name, f"bench_{args.tag}_dash_on", True, args.to_date))

    out_file = os.path.join(RES_DIR, f"v122_bench_{args.tag}.txt")
    open(out_file, "w", encoding="utf-8").write("\n".join(out_lines) + "\n")
    print(f"[DONE -> {out_file}]", flush=True)

    if args.cleanup:
        if os.path.isdir(BENCH_DIR):
            shutil.rmtree(BENCH_DIR)
        ex5_dst = os.path.join(DATA, "MQL5", "Experts", ex5_name)
        if os.path.exists(ex5_dst):
            os.remove(ex5_dst)
        print("[cleanup] removed temporary QuantumNeonBench files", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
