#!/usr/bin/env python3
"""Compile + deploy + run MT5 Strategy Tester headless + parse metrics (Python stdlib only).

Example:
  python tools/run_backtest.py --mq5 ea/_dev/Forge/Forge.mq5 --set presets/dev_v001.set \
      --symbol XAUUSD+ --period M15 --from 2026.01.06 --to 2026.08.31 --model 4 --name dev_forge_v001
"""
import argparse, json, os, re, shutil, subprocess, sys, time, glob
sys.stdout.reconfigure(encoding='utf-8', errors='replace')

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MT5_DIR = r"C:\Program Files\MetaTrader 5"
TERMINAL = os.path.join(MT5_DIR, "terminal64.exe")
METAEDITOR = os.path.join(MT5_DIR, "MetaEditor64.exe")
DATA = r"C:\Users\phanv\AppData\Roaming\MetaQuotes\Terminal\D0E8209F77C8CF37AD8BF550E51FF075"
COMMON_FILES = r"C:\Users\phanv\AppData\Roaming\MetaQuotes\Terminal\Common\Files"
sys.path.insert(0, os.path.join(REPO, "tools"))
import analyze_report as ar


def read_log_utf16(path):
    raw = open(path, "rb").read()
    try:
        return raw.decode("utf-16")
    except UnicodeDecodeError:
        return raw.decode("utf-8", errors="replace")


def compile_mq5(mq5, force=False, quiet=False):
    mq5 = os.path.abspath(mq5)
    ex5 = os.path.splitext(mq5)[0] + ".ex5"
    src_dir = os.path.dirname(mq5)
    deps = glob.glob(os.path.join(src_dir, "**", "*.mqh"), recursive=True) + glob.glob(os.path.join(src_dir, "**", "*.mq5"), recursive=True)
    need = force or not os.path.exists(ex5)
    if not need:
        ex5t = os.path.getmtime(ex5)
        need = any(os.path.getmtime(d) > ex5t for d in deps)
    if not need:
        return ex5, True, "up-to-date"
    log = os.path.join(REPO, "backtests", "logs", "compile_%s.log" % os.path.splitext(os.path.basename(mq5))[0])
    os.makedirs(os.path.dirname(log), exist_ok=True)
    if os.path.exists(log):
        os.remove(log)
    subprocess.run([METAEDITOR, "/compile:%s" % mq5, "/log:%s" % log], timeout=180)
    if not os.path.exists(log):
        return ex5, False, "compile log missing"
    txt = read_log_utf16(log)
    m = re.search(r"Result:\s*(\d+)\s*errors?,\s*(\d+)\s*warnings?", txt)
    if not m:
        return ex5, False, "cannot parse compile log:\n" + txt[-2000:]
    errs, warns = int(m.group(1)), int(m.group(2))
    lines = [l.strip() for l in txt.splitlines() if l.strip()]
    bad = [l for l in lines if re.search(r"\berror\b", l, re.I) and not l.lower().startswith("result")]
    if errs > 0:
        return ex5, False, "compile failed (%d errors, %d warnings):\n" % (errs, warns) + "\n".join(bad[:20])
    if not quiet:
        print("[compile] OK %s (%d warnings)" % (os.path.basename(mq5), warns))
    return ex5, True, "compiled (%d warnings)" % warns


def decode_text(raw):
    if raw[:2] in (b"\xff\xfe", b"\xfe\xff"):
        return raw.decode("utf-16", errors="replace")
    if len(raw) > 3 and raw[1:2] == b"\x00" and raw[3:4] == b"\x00":
        return raw.decode("utf-16-le", errors="replace")
    try:
        return raw.decode("utf-8")
    except UnicodeDecodeError:
        return raw.decode("cp1252", errors="replace")


def clean_set(src_set, dst_set):
    """Normalize .set -> UTF-16 LE with BOM, Name=value (strip || ranges)."""
    txt = decode_text(open(src_set, "rb").read())
    out = []
    for line in txt.splitlines():
        s = line.strip()
        if not s or s.startswith(";") or s.startswith("#") or "=" not in s:
            continue
        k, v = s.split("=", 1)
        v = v.split("||")[0]
        out.append("%s=%s" % (k.strip(), v.strip()))
    with open(dst_set, "w", encoding="utf-16") as f:
        f.write("\n".join(out) + "\n")
    return out


def run(mq5, set_path, symbol="XAUUSD+", period="M15", frm="2026.01.06", to="2026.08.31",
        model=4, deposit=10000, leverage="1:100", execution_mode=0, name=None,
        timeout=5400, force_compile=False, skip_compile=False, no_analyze=False,
        extra_inputs=None, telemetry=True):
    t0 = time.time()
    if name is None:
        name = os.path.splitext(os.path.basename(mq5))[0] + "_" + frm.replace(".", "") + "_" + to.replace(".", "")
    name = re.sub(r"[^A-Za-z0-9_\-]", "_", name)
    ex5 = os.path.splitext(os.path.abspath(mq5))[0] + ".ex5"
    if not skip_compile:
        ex5, ok, msg = compile_mq5(mq5, force=force_compile)
        if not ok:
            print("[ERROR] " + msg)
            return None
    else:
        if not os.path.exists(ex5):
            print("[ERROR] ex5 missing: " + ex5)
            return None
        msg = "skipped"
    ex5name = os.path.basename(ex5)
    shutil.copy2(ex5, os.path.join(DATA, "MQL5", "Experts", ex5name))

    setname = name + ".set"
    set_dst = os.path.join(DATA, "MQL5", "Profiles", "Tester", setname)
    entries = clean_set(set_path, set_dst)
    if extra_inputs:
        kv = {e.split("=", 1)[0]: e.split("=", 1)[1] for e in entries}
        kv.update(extra_inputs)
        with open(set_dst, "w", encoding="utf-16") as f:
            f.write("\n".join("%s=%s" % (k, v) for k, v in kv.items()) + "\n")

    os.makedirs(os.path.join(REPO, "backtests", "configs"), exist_ok=True)
    report_base = name + "_report"
    ini_path = os.path.join(REPO, "backtests", "configs", name + ".ini")
    ini = f"""[Tester]
Expert={ex5name}
ExpertParameters={setname}
Symbol={symbol}
Period={period}
Model={model}
FromDate={frm}
ToDate={to}
Deposit={deposit}
Currency=USD
Leverage={leverage}
ExecutionMode={execution_mode}
Optimization=0
Report={report_base}
ReplaceReport=1
ShutdownTerminal=1
Visual=0
"""
    with open(ini_path, "w", encoding="utf-8") as f:
        f.write(ini)

    # clean stale outputs
    for p in (os.path.join(DATA, report_base + ".htm"),):
        if os.path.exists(p):
            os.remove(p)
    common_telem = os.path.join(COMMON_FILES, "Forge_telemetry.csv")
    common_trades = os.path.join(COMMON_FILES, "Forge_trades.csv")
    if telemetry:
        for p in (common_telem, common_trades):
            if os.path.exists(p):
                os.remove(p)

    log_dir = os.path.join(DATA, "Tester", "logs")
    before = set(glob.glob(os.path.join(log_dir, "*.log")))
    sizes_before = {p: os.path.getsize(p) for p in before}
    started = time.time()
    try:
        proc = subprocess.run([TERMINAL, "/config:%s" % ini_path], timeout=timeout,
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except subprocess.TimeoutExpired:
        print("[ERROR] backtest timeout after %ds: %s" % (timeout, name))
        return None
    elapsed = time.time() - started

    reports_dir = os.path.join(REPO, "backtests", "reports")
    os.makedirs(reports_dir, exist_ok=True)
    rep_src = os.path.join(DATA, report_base + ".htm")
    rep_dst = os.path.join(reports_dir, name + "_report.htm")
    if not os.path.exists(rep_src):
        print("[ERROR] report not produced: %s" % rep_src)
        return None
    if os.path.exists(rep_dst):
        os.remove(rep_dst)
    shutil.move(rep_src, rep_dst)
    for ext in ("png", "-holding.png", "-hst.png", "-mfemae.png"):
        p = os.path.join(DATA, report_base + ext)
        if os.path.exists(p):
            try:
                os.remove(p)
            except OSError:
                pass
    # tester log
    new_logs = sorted(set(glob.glob(os.path.join(log_dir, "*.log"))) - before) or \
               [max(glob.glob(os.path.join(log_dir, "*.log")), key=os.path.getmtime)]
    log_dst = os.path.join(REPO, "backtests", "logs", name + "_tester.log")
    if new_logs:
        src_log = new_logs[-1]
        off = sizes_before.get(src_log, 0)
        with open(src_log, "rb") as sf:
            sf.seek(off)
            tail = sf.read()
        with open(log_dst, "wb") as df:
            df.write(tail)

    telem_dst = trades_dst = None
    if telemetry and os.path.exists(common_telem):
        telem_dst = os.path.join(reports_dir, name + "_telemetry.csv")
        shutil.move(common_telem, telem_dst)
    if telemetry and os.path.exists(common_trades):
        trades_dst = os.path.join(reports_dir, name + "_trades.csv")
        shutil.move(common_trades, trades_dst)

    metrics = None
    if not no_analyze:
        metrics = ar.analyze(rep_dst, telem_dst, trades_dst)
        slim = dict(metrics)
        slim.pop("trades", None)
        slim["meta"] = {"name": name, "symbol": symbol, "period": period, "from": frm, "to": to,
                        "model": model, "deposit": deposit, "leverage": leverage,
                        "execution_mode": execution_mode, "elapsed_s": round(elapsed, 1),
                        "mq5": os.path.relpath(os.path.abspath(mq5), REPO).replace("\\", "/"),
                        "set": os.path.abspath(set_path), "report": os.path.relpath(rep_dst, REPO).replace("\\", "/"),
                        "telemetry": os.path.relpath(telem_dst, REPO).replace("\\", "/") if telem_dst else None,
                        "trades_csv": os.path.relpath(trades_dst, REPO).replace("\\", "/") if trades_dst else None}
        with open(os.path.join(reports_dir, name + "_metrics.json"), "w", encoding="utf-8") as f:
            json.dump(slim, f, indent=1, ensure_ascii=False)
    # compact stdout (<= 15 lines)
    print("[run %s] %s %s %s->%s model=%d elapsed=%.1fs (%s)" % (name, symbol, period, frm, to, model, elapsed, msg))
    if metrics:
        for l in ar.summary_lines(metrics)[:12]:
            print(l)
    return metrics


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--mq5", required=True)
    ap.add_argument("--set", required=True)
    ap.add_argument("--symbol", default="XAUUSD+")
    ap.add_argument("--period", default="M15")
    ap.add_argument("--from", dest="frm", default="2026.01.06")
    ap.add_argument("--to", default="2026.08.31")
    ap.add_argument("--model", type=int, default=4)
    ap.add_argument("--deposit", type=float, default=10000)
    ap.add_argument("--leverage", default="1:100")
    ap.add_argument("--execution-mode", type=int, default=0)
    ap.add_argument("--name")
    ap.add_argument("--timeout", type=int, default=5400)
    ap.add_argument("--force-compile", action="store_true")
    ap.add_argument("--skip-compile", action="store_true")
    ap.add_argument("--no-analyze", action="store_true")
    ap.add_argument("--no-telemetry", action="store_true")
    ap.add_argument("--set-kv", action="append", default=[], help="override input key=value")
    a = ap.parse_args()
    extra = {}
    for kv in a.set_kv:
        k, v = kv.split("=", 1)
        extra[k] = v
    run(a.mq5, a.set, a.symbol, a.period, a.frm, a.to, a.model, a.deposit, a.leverage,
        a.execution_mode, a.name, a.timeout, a.force_compile, a.skip_compile, a.no_analyze,
        extra or None, telemetry=not a.no_telemetry)


if __name__ == "__main__":
    main()
