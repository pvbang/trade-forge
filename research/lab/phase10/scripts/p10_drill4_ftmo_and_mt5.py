#!/usr/bin/env python3
"""Phase 10 — Drill 4A: Final Combat Defense Audit (MT5 Model=4 Real Ticks 2026).

Modes:
  --mode baseline : Runs Quantum Neon v1.24.ex5 on:
      - $1,000 Standard (Apex Hybrid 8 @ 1.0% & 0.5%, Flagship Penta 0 @ 1.0%, 100ms) -> exact MinLot 0.01%
      - FTMO $10,000 (NewsFilter=true, InpWeekendClose=true, DailyLoss=3.5%, MaxDD=7.5%, Cap=3.0R, 100ms & Random)
        for Apex Hybrid (8), Flagship Penta (0), Sniper Convex Trio (7) -> verifies Wknd & Black Friday 2026-11-27!
  --mode proto --proto-arch <H0_holidayfix|H1|H2|H2b> --proto-weight <0.50> :
      - Copies ea/QuantumNeon/ to %TEMP%/qn_p10_proto/ (ZERO edits to tracked repo files!)
      - Applies algorithmic US-holiday early-close Friday fix in Exec.mqh (Black Friday / Dec 24 / Jul 3)
      - Optionally wires H1 (S4+S5+S6) / H2 (Sniper Penta) / H2b (S3+S4+S5+S6) into Enum 8 at --proto-weight
      - Compiles via MetaEditor64.exe (0 errors/0 warnings), deploys temp QN_P10_Proto.ex5,
        runs apples-to-apples MT5 matrix (Fixed 0.10 + Risk 1.0% x Cap OFF/6R x 10ms/100ms/Random + $1k + FTMO),
        and removes QN_P10_Proto.ex5 from MQL5/Experts/ on exit.

Saves -> research/lab/phase10/results/p10_drill4_mt5_results.{txt,jsonl}
"""
import argparse
import datetime as dt
import glob
import json
import os
import re
import shutil
import subprocess
import sys
import time

_THIS = os.path.dirname(os.path.abspath(__file__))
_P10 = os.path.dirname(_THIS)
_LAB = os.path.dirname(_P10)
_ROOT = os.path.dirname(os.path.dirname(_LAB))
sys.path.insert(0, os.path.join(_LAB, "phase9", "scripts"))
sys.path.insert(0, os.path.join(_LAB, "phase6", "scripts"))
sys.path.insert(0, os.path.join(_LAB, "phase8", "scripts"))

from v119_mvp_tournament import TERM, DATA, decode_mt5
from v122_mt5_verify import count_weekends_held
from v124_mt5_fair_benchmark import parse_htm_complete, parse_latest_tester_log

METAEDITOR = r"C:\Program Files\MetaTrader 5\MetaEditor64.exe"
EXPERTS_DIR = os.path.join(DATA, "MQL5", "Experts")
P10_RES = os.path.join(_P10, "results")
os.makedirs(P10_RES, exist_ok=True)
TMP_MT5 = os.path.join(os.environ.get("TEMP", r"C:\Users\phanv\AppData\Local\Temp"), "qn_p10_mt5")
TMP_PROTO = os.path.join(DATA, "MQL5", "Experts", "_qn_p10_proto")
os.makedirs(TMP_MT5, exist_ok=True)

JSONL_PATH = os.path.join(P10_RES, "p10_drill4_mt5_results.jsonl")
TXT_PATH = os.path.join(P10_RES, "p10_drill4_mt5_results.txt")


def find_weekend_trades(htm_path):
    """Return list of (open_str, close_str, in_comment) for trades held across Saturday/Sunday."""
    out = []
    if not os.path.exists(htm_path):
        return out
    html = decode_mt5(htm_path)
    in_deals = False
    hdr = []
    opens = {}
    for m in re.finditer(r"<tr[^>]*>(.*?)</tr>", html, re.S | re.I):
        tds = [re.sub(r"<[^>]+>", "", x).strip() for x in re.findall(r"<t[dh][^>]*>(.*?)</t[dh]>", m.group(1), re.S | re.I)]
        if not tds:
            continue
        low = [x.lower() for x in tds]
        if "deal" in low and "direction" in low and "order" in low:
            hdr = low
            in_deals = True
            continue
        if not in_deals or len(tds) < len(hdr):
            continue
        ts_s = tds[0]
        if not re.match(r"^\d{4}\.\d{2}\.\d{2}\s+\d{2}:\d{2}:\d{2}$", ts_s):
            continue
        t = dt.datetime.strptime(ts_s, "%Y.%m.%d %H:%M:%S")
        d = tds[hdr.index("direction")].lower()
        cmt = tds[hdr.index("comment")] if "comment" in hdr else ""
        oid = tds[hdr.index("order")]
        if d == "in":
            opens[oid] = (t, cmt)
        elif d == "out" and opens:
            k0 = next(iter(opens))
            t0, c0 = opens.pop(k0)
            cur = t0
            wk = False
            while cur.date() < t.date():
                cur += dt.timedelta(days=1)
                if cur.weekday() in (5, 6):
                    wk = True
            if wk:
                out.append((t0.strftime("%Y-%m-%d %H:%M"), t.strftime("%Y-%m-%d %H:%M"), c0))
    return out


def parse_guard_line():
    """Extract QN_TESTER_GUARD metrics from latest Tester log (even-aligned UTF-16LE seek)."""
    logs = sorted(glob.glob(os.path.join(DATA, "Tester", "logs", "*.log")), key=os.path.getmtime)
    if not logs:
        return ""
    p = logs[-1]
    fsize = os.path.getsize(p)
    tail = min(fsize, 12_000_000)
    offset = (fsize - tail) & ~1
    with open(p, "rb") as f:
        f.seek(offset)
        raw = f.read()
    s = raw.decode("utf-16-le", errors="ignore")
    ls = s.splitlines()
    last_init = -1
    for i, l in enumerate(ls):
        if "QN_INIT" in l:
            last_init = i
    if last_init < 0:
        return ""
    for l in reversed(ls[last_init:]):
        if "QN_TESTER_GUARD" in l:
            return l.strip().split("\t")[-1]
    return ""


def run_mt5_case(expert, name, sym, dep, exec_mode, inp_overrides):
    inp = dict(
        InpStrategy=8,
        InpLotMode=1,
        InpFixedLot=0.10,
        InpRiskPercent=1.0,
        InpDailyLossPct=0.0,
        InpMaxDrawdownPct=0.0,
        InpWeekendClose="false",
        InpMaxTotalPos=0,
        InpAllowOverlap="true",
        InpPortfolioRiskCap=0.0,
        InpGlobalRiskCap="false",
        InpNewsFilter="false",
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
    inp.update(inp_overrides)
    ini = os.path.join(TMP_MT5, name + ".ini")
    cfg = [
        "[Tester]",
        f"Expert={expert}",
        f"Symbol={sym}",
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
    open(ini, "w", encoding="utf-8").write("\n".join(cfg) + "\n")

    rp = os.path.join(DATA, name + ".htm")
    if os.path.exists(rp):
        os.remove(rp)
    t0 = time.time()
    try:
        p = subprocess.run([TERM, "/config:" + ini], timeout=420)
        rc = p.returncode
    except subprocess.TimeoutExpired:
        rc = -999
    el = time.time() - t0
    dst_htm = os.path.join(TMP_MT5, name + ".htm")
    if os.path.exists(rp):
        shutil.move(rp, dst_htm)
    rep = parse_htm_complete(dst_htm, float(dep))
    lg = parse_latest_tester_log()
    guard = parse_guard_line()
    wknd = count_weekends_held(dst_htm)
    wk_list = find_weekend_trades(dst_htm) if wknd > 0 else []
    rec = dict(
        name=name, expert=expert, sym=sym, dep=dep, delay=exec_mode,
        inputs=inp, rc=rc, sec=round(el, 1), rep=rep, log=lg,
        guard=guard, wknd=wknd, wk_list=wk_list,
    )
    with open(JSONL_PATH, "a", encoding="utf-8") as f:
        f.write(json.dumps(rec) + "\n")
    return rec


def fmt_rec(rec):
    rp = rec["rep"]
    lg = rec["log"]
    line = (
        f"  {rec['name']:32s} | Dep=${rec['dep']:5d} D={rec['delay']:3d} | Tr={rp['trades']:4d} WR={rp['wr']:4.1f}% "
        f"RR={rp['rr']:4.2f}x PF={rp['pf']:4.2f} Net=${rp['net']:+9.2f} ({rp['ret_pct']:+6.1f}%) "
        f"EqDD={rp['eq_dd_max_pct']:5.2f}% Cal={rp['calmar_2026']:5.2f} CL={rp['max_cl']:2d} "
        f"0.01={rp['minlot_pct']:4.1f}% Wknd={rec['wknd']} Crit={lg['crit_cnt']} W={lg['exec_warns']} ({rec['sec']}s)"
    )
    if rec["guard"]:
        line += f"\n      -> {rec['guard']}"
    if rec["wk_list"]:
        line += f"\n      -> WKND_TRADES: {rec['wk_list']}"
    return line


def build_disposable_proto(arch, weight):
    """Build disposable QN_P10_Proto.ex5 in %TEMP%/qn_p10_proto/ (ZERO edits to tracked repo files)."""
    if os.path.exists(TMP_PROTO):
        shutil.rmtree(TMP_PROTO)
    os.makedirs(TMP_PROTO, exist_ok=True)
    src_dir = os.path.join(_ROOT, "ea", "QuantumNeon")
    for fn in os.listdir(src_dir):
        if fn.endswith(".mqh"):
            shutil.copy2(os.path.join(src_dir, fn), os.path.join(TMP_PROTO, fn))
    if os.path.isdir(os.path.join(src_dir, "assets")):
        shutil.copytree(os.path.join(src_dir, "assets"), os.path.join(TMP_PROTO, "assets"))
    mq5_dst = os.path.join(TMP_PROTO, "QN_P10_Proto.mq5")
    shutil.copy2(os.path.join(src_dir, "Quantum Neon v1.24.mq5"), mq5_dst)

    # 1. Algorithmic US-holiday early-close Friday fix in Exec.mqh (Black Friday / Dec 24 / Jul 3)
    exec_p = os.path.join(TMP_PROTO, "Exec.mqh")
    ex_src = open(exec_p, "r", encoding="utf-8").read()
    old_wk = (
        "   int sec = (int)((long)now % 86400L);\n"
        "   int blockFrom   = MathMax(60, g_blFriCloseSec - 1800); // pause new entries 30 min before Friday close\n"
        "   int flattenFrom = MathMax(60, g_blFriCloseSec - 900);  // flatten all positions/pendings 15 min before close"
    )
    new_wk = (
        "   int sec = (int)((long)now % 86400L);\n"
        "   int effCloseSec = g_blFriCloseSec;\n"
        "   MqlDateTime dth; TimeToStruct(now, dth);\n"
        "   // Algorithmic US holiday early-close Fridays (CME Metals/Indices close ~3h15m early):\n"
        "   // Black Friday (Fri after 4th Thu of Nov = Nov 23..29), Dec 24, Jul 3\n"
        "   bool earlyFri = ((dth.mon == 11 && dth.day >= 23 && dth.day <= 29) ||\n"
        "                    (dth.mon == 12 && dth.day == 24) ||\n"
        "                    (dth.mon == 7  && dth.day == 3));\n"
        "   if(earlyFri && effCloseSec > 12600) effCloseSec -= 11700; // 3h15m earlier (~18:40 UTC / 20:40 Vantage)\n"
        "   int blockFrom   = MathMax(60, effCloseSec - 1800); // pause new entries 30 min before Friday close\n"
        "   int flattenFrom = MathMax(60, effCloseSec - 900);  // flatten all positions/pendings 15 min before close"
    )
    assert old_wk in ex_src.replace("\r\n", "\n"), "BL_WeekendStatus anchor not found in Exec.mqh"
    ex_src_n = ex_src.replace("\r\n", "\n").replace(old_wk, new_wk, 1)
    open(exec_p, "w", encoding="utf-8", newline="\r\n").write(ex_src_n)

    # 2. Wire architecture into SniperConvexEngine.mqh + QN_P10_Proto.mq5 if arch != H0_holidayfix
    sc_p = os.path.join(TMP_PROTO, "SniperConvexEngine.mqh")
    sc_src = open(sc_p, "r", encoding="utf-8").read().replace("\r\n", "\n")
    mq_src = open(mq5_dst, "r", encoding="utf-8").read().replace("\r\n", "\n")

    if arch != "H0_holidayfix":
        if arch in ("H1", "H2b"):
            # Add SC_MODE_ORTHO = 3 (S4+S5+S6) and SC_MODE_NOS1 = 4 (S3+S4+S5+S6)
            sc_src = sc_src.replace(
                "#define SC_MODE_PENTA      2",
                "#define SC_MODE_PENTA      2\n#define SC_MODE_ORTHO      3\n#define SC_MODE_NOS1       4",
                1,
            )
            sc_src = sc_src.replace(
                "if(mode == SC_MODE_PENTA)",
                "if(mode == SC_MODE_PENTA || mode == SC_MODE_ORTHO || mode == SC_MODE_NOS1)",
                1,
            )
            open(sc_p, "w", encoding="utf-8", newline="\r\n").write(sc_src)

        mode_map = {"H1": "SC_MODE_ORTHO", "H2": "SC_MODE_PENTA", "H2b": "SC_MODE_NOS1"}
        sc_mode_str = mode_map[arch]
        old_apex = "QN_ScInit(SC_MODE_TRIO, 0.50)"
        new_apex = f"QN_ScInit({sc_mode_str}, {weight:.2f})"
        assert old_apex in mq_src, "Apex Hybrid init anchor not found"
        mq_src = mq_src.replace(old_apex, new_apex, 1)
        open(mq5_dst, "w", encoding="utf-8", newline="\r\n").write(mq_src)

    log_p = os.path.join(TMP_PROTO, "compile.log")
    subprocess.run([METAEDITOR, f'/compile:{mq5_dst}', f'/log:{log_p}'], timeout=120)
    clog = open(log_p, "rb").read().decode("utf-16-le", errors="ignore")
    m = re.search(r"Result:\s*(\d+)\s+errors,\s*(\d+)\s+warnings", clog, re.I)
    assert m and int(m.group(1)) == 0 and int(m.group(2)) == 0, f"Proto compile failed:\n{clog[-1000:]}"
    ex5_src = os.path.join(TMP_PROTO, "QN_P10_Proto.ex5")
    ex5_dst = os.path.join(EXPERTS_DIR, "QN_P10_Proto.ex5")
    shutil.copy2(ex5_src, ex5_dst)
    return ex5_dst


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--mode", choices=["baseline", "proto"], required=True)
    ap.add_argument("--proto-arch", default="H0_holidayfix", choices=["H0_holidayfix", "H1", "H2", "H2b"])
    ap.add_argument("--proto-weight", type=float, default=0.50)
    ap.add_argument("--full-matrix", action="store_true", help="Run full Fixed/Risk1 x Cap OFF/6R x 10/100/Rnd on proto")
    ap.add_argument("--quick-matrix", action="store_true", help="Run compact Fixed/Risk1 x Cap OFF x 100ms/Rnd on proto")
    args = ap.parse_args()

    lines = []
    def log(s=""):
        lines.append(s)
        print(s, flush=True)

    if args.mode == "baseline":
        log("=" * 155)
        log("PHASE 10 — DRILL 4A: v1.24 BASELINE COMBAT DEFENSE ($1,000 STANDARD & FTMO $10,000 BLACK FRIDAY AUDIT)")
        log("=" * 155)
        ex = "Quantum Neon v1.24.ex5"
        cases = [
            # $1,000 Standard (Cap OFF, News=false, Wknd=false, 100ms)
            ("p10_v124_1k_apex_r10_d100",    "XAUUSD+",  1000, 100, dict(InpStrategy=8, InpRiskPercent=1.0,  InpPortfolioRiskCap=0.0)),
            ("p10_v124_1k_apex_r05_d100",    "XAUUSD+",  1000, 100, dict(InpStrategy=8, InpRiskPercent=0.5,  InpPortfolioRiskCap=0.0)),
            ("p10_v124_1k_penta_r10_d100",   "XAUUSD+",  1000, 100, dict(InpStrategy=0, InpRiskPercent=1.0,  InpPortfolioRiskCap=0.0)),
            # FTMO $10,000 (News=true, Wknd=true, DailyLoss=3.5%, MaxDD=7.5%, Cap=3.0R)
            ("p10_v124_ftmo_apex_r25_d100",  "XAUUSD+", 10000, 100, dict(InpStrategy=8, InpRiskPercent=0.25, InpDailyLossPct=3.5, InpMaxDrawdownPct=7.5, InpPortfolioRiskCap=3.0, InpNewsFilter="true", InpWeekendClose="true")),
            ("p10_v124_ftmo_apex_r25_drnd",  "XAUUSD+", 10000,  -1, dict(InpStrategy=8, InpRiskPercent=0.25, InpDailyLossPct=3.5, InpMaxDrawdownPct=7.5, InpPortfolioRiskCap=3.0, InpNewsFilter="true", InpWeekendClose="true")),
            ("p10_v124_ftmo_apex_r30_d100",  "XAUUSD+", 10000, 100, dict(InpStrategy=8, InpRiskPercent=0.30, InpDailyLossPct=3.5, InpMaxDrawdownPct=7.5, InpPortfolioRiskCap=3.0, InpNewsFilter="true", InpWeekendClose="true")),
            ("p10_v124_ftmo_penta_r30_d100", "XAUUSD+", 10000, 100, dict(InpStrategy=0, InpRiskPercent=0.30, InpDailyLossPct=3.5, InpMaxDrawdownPct=7.5, InpPortfolioRiskCap=3.0, InpNewsFilter="true", InpWeekendClose="true")),
            ("p10_v124_ftmo_sctrio_r25_d100","XAUUSD+", 10000, 100, dict(InpStrategy=7, InpRiskPercent=0.25, InpDailyLossPct=3.5, InpMaxDrawdownPct=7.5, InpPortfolioRiskCap=3.0, InpNewsFilter="true", InpWeekendClose="true")),
        ]
        for nm, sym, dep, em, ov in cases:
            rec = run_mt5_case(ex, nm, sym, dep, em, ov)
            log(fmt_rec(rec))

    else:
        log("=" * 155)
        log(f"PHASE 10 — DRILL 4A: DISPOSABLE PROTOTYPE ({args.proto_arch}, w={args.proto_weight:.2f}) + BLACK FRIDAY FIX AUDIT")
        log("=" * 155)
        ex5_dst = build_disposable_proto(args.proto_arch, args.proto_weight)
        try:
            ex = "QN_P10_Proto.ex5"
            tag = f"p10_{args.proto_arch}_w{int(round(args.proto_weight*100)):03d}"
            cases = []
            if args.full_matrix:
                for sz_lbl, lot_m in (("fix010", 0), ("risk10", 1)):
                    for cap_lbl, cap_v in (("c0", 0.0), ("c6", 6.0)):
                        for d_lbl, d_v in (("d10", 10), ("d100", 100), ("drnd", -1)):
                            cases.append((f"{tag}_{sz_lbl}_{cap_lbl}_{d_lbl}", "XAUUSD+", 10000, d_v,
                                          dict(InpStrategy=8, InpLotMode=lot_m, InpFixedLot=0.10, InpRiskPercent=1.0, InpPortfolioRiskCap=cap_v)))
                cases.append((f"{tag}_1k_r10_d100", "XAUUSD+", 1000, 100,
                              dict(InpStrategy=8, InpLotMode=1, InpRiskPercent=1.0, InpPortfolioRiskCap=0.0)))
            elif args.quick_matrix:
                for sz_lbl, lot_m in (("fix010", 0), ("risk10", 1)):
                    for d_lbl, d_v in (("d100", 100), ("drnd", -1)):
                        cases.append((f"{tag}_{sz_lbl}_c0_{d_lbl}", "XAUUSD+", 10000, d_v,
                                      dict(InpStrategy=8, InpLotMode=lot_m, InpFixedLot=0.10, InpRiskPercent=1.0, InpPortfolioRiskCap=0.0)))
            # Always verify FTMO Black Friday early-close fix (Wknd=0!)
            cases.append((f"{tag}_ftmo_apex_r25_d100", "XAUUSD+", 10000, 100,
                          dict(InpStrategy=8, InpRiskPercent=0.25, InpDailyLossPct=3.5, InpMaxDrawdownPct=7.5, InpPortfolioRiskCap=3.0, InpNewsFilter="true", InpWeekendClose="true")))
            cases.append((f"{tag}_ftmo_apex_r25_drnd", "XAUUSD+", 10000, -1,
                          dict(InpStrategy=8, InpRiskPercent=0.25, InpDailyLossPct=3.5, InpMaxDrawdownPct=7.5, InpPortfolioRiskCap=3.0, InpNewsFilter="true", InpWeekendClose="true")))
            cases.append((f"{tag}_ftmo_sctrio_r25_d100", "XAUUSD+", 10000, 100,
                          dict(InpStrategy=7, InpRiskPercent=0.25, InpDailyLossPct=3.5, InpMaxDrawdownPct=7.5, InpPortfolioRiskCap=3.0, InpNewsFilter="true", InpWeekendClose="true")))
            for nm, sym, dep, em, ov in cases:
                rec = run_mt5_case(ex, nm, sym, dep, em, ov)
                log(fmt_rec(rec))
        finally:
            if os.path.exists(ex5_dst):
                os.remove(ex5_dst)
            if os.path.isdir(TMP_PROTO):
                shutil.rmtree(TMP_PROTO, ignore_errors=True)
            log(f"  [Cleaned up disposable {ex5_dst} & {TMP_PROTO}]")

    with open(TXT_PATH, "a", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")


if __name__ == "__main__":
    main()
