"""Run MT5 Strategy Tester CLI real-tick cross-checks for Phase-5 engines and extract summaries."""
import os, sys, subprocess, time, shutil, re, glob
RES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "results")
TERM = r"C:\Program Files\MetaTrader 5\terminal64.exe"
DATA = r"C:\Users\phanv\AppData\Roaming\MetaQuotes\Terminal\D0E8209F77C8CF37AD8BF550E51FF075"
TMP = os.path.join(os.environ.get("TEMP", r"C:\Users\phanv\AppData\Local\Temp"), "qn_p5_cross")
os.makedirs(TMP, exist_ok=True)

RUNS = [
    ("qn_p5_ib", "XAUUSD+", "M15", "2026.06.01", "2026.12.21",
     dict(InpStrategy=17, InpLotMode=1, InpRiskPercent=0.33, InpPortfolioRiskCap=0.0, InpNewsFilter="false",
          InpMaxSpreadPoints=300, InpAllowOverlap="true", InpShowDashboard="false", InpShowSignals="false")),
    ("qn_p5_nr4", "XAUUSD+", "M15", "2026.01.06", "2026.12.21",
     dict(InpStrategy=19, InpLotMode=1, InpRiskPercent=0.33, InpPortfolioRiskCap=0.0, InpNewsFilter="false",
          InpMaxSpreadPoints=300, InpAllowOverlap="true", InpShowDashboard="false", InpShowSignals="false")),
    ("qn_p5_ubs", "XAUUSD+", "M15", "2026.06.01", "2026.12.21",
     dict(InpStrategy=20, InpLotMode=1, InpRiskPercent=0.33, InpPortfolioRiskCap=0.0, InpNewsFilter="false",
          InpMaxSpreadPoints=300, InpAllowOverlap="true", InpShowDashboard="false", InpShowSignals="false")),
    ("qn_p5_basket", "XAUUSD+", "M15", "2026.06.01", "2026.12.21",
     dict(InpStrategy=21, InpLotMode=1, InpRiskPercent=0.33, InpPortfolioRiskCap=3.0, InpNewsFilter="false",
          InpMaxSpreadPoints=300, InpAllowOverlap="true", InpShowDashboard="false", InpShowSignals="false")),
    ("qn_p5_basket100k", "XAUUSD+", "M15", "2026.06.01", "2026.12.21",
     dict(InpStrategy=21, InpLotMode=1, InpRiskPercent=0.33, InpPortfolioRiskCap=3.0, InpNewsFilter="false",
          InpMaxSpreadPoints=300, InpAllowOverlap="true", InpShowDashboard="false", InpShowSignals="false")),
    ("qn_p5_shock", "BTCUSD", "M15", "2026.10.01", "2026.12.21",
     dict(InpStrategy=18, InpLotMode=1, InpRiskPercent=0.33, InpPortfolioRiskCap=0.0, InpNewsFilter="false",
          InpMaxSpreadPoints=10000, InpAllowOverlap="true", InpShowDashboard="false", InpShowSignals="false")),
]


def parse_report(name):
    p = os.path.join(DATA, name + ".htm")
    if not os.path.exists(p): return {}
    raw = open(p, "rb").read()
    try: txt = raw.decode("utf-16")
    except Exception: txt = raw.decode("utf-8", errors="ignore")
    txt = re.sub(r"\s+", " ", re.sub("<[^>]+>", " ", txt))
    out = {}
    for kw in ["Total Net Profit", "Profit Factor", "Total Trades", "Balance Drawdown Maximal",
               "Equity Drawdown Maximal", "Expected Payoff", "Recovery Factor", "Sharpe Ratio"]:
        i = txt.find(kw)
        if i >= 0: out[kw] = txt[i:i + 180]
    return out


def main():
    only = sys.argv[1:]
    out = []
    if not only:
        open(os.path.join(RES, "mt5_crosscheck.txt"), "w", encoding="utf-8").write("")
    for (name, sym, per, fd, td, inp) in RUNS:
        if only and name not in only: continue
        ini = os.path.join(TMP, name + ".ini")
        lines = ["[Tester]", "Expert=Quantum Neon v1.18.ex5", f"Symbol={sym}", f"Period={per}", "Model=4",
                 f"FromDate={fd}", f"ToDate={td}", f"Deposit={100000 if name=='qn_p5_basket100k' else 10000}", "Currency=USD", "Leverage=100",
                 "Optimization=0", "ForwardMode=0", f"Report={name}", "ReplaceReport=1", "ShutdownTerminal=1",
                 "Visual=0", "[TesterInputs]"]
        lines += [f"{k}={v}" for k, v in inp.items()]
        open(ini, "w", encoding="utf-8").write("\n".join(lines) + "\n")
        t0 = time.time(); print("RUN", name, flush=True)
        try:
            p = subprocess.run([TERM, "/config:" + ini], timeout=420)
            rc = p.returncode
        except subprocess.TimeoutExpired:
            rc = "TIMEOUT"
        el = time.time() - t0
        rep = parse_report(name)
        # copy tail section from tester log for this run
        logp = os.path.join(DATA, "Tester", "logs", "20261228.log")
        logs = sorted(glob.glob(os.path.join(DATA, "Tester", "logs", "*.log")), key=os.path.getmtime)
        if logs: logp = logs[-1]
        raw = open(logp, "rb").read()
        s = raw[-8_000_000:].decode("utf-16-le", errors="ignore")
        ls = s.splitlines()
        tag = {17: "IB", 19: "NR4", 20: "UBSA", 21: "IB", 18: "SHK"}[inp["InpStrategy"]]
        ids = [i for i, l in enumerate(ls) if "QN_INIT" in l and l.find("strategy=") >= 0]
        # find last init and strategy line
        last_init = -1
        for i, l in enumerate(ls):
            if "QN_INIT" in l: last_init = i
        seg = ls[last_init:] if last_init >= 0 else []
        tags = [l for l in seg if ("QN|" + tag) in l]
        qnlines = [l for l in seg if "QN|" in l][:10]
        out.append(f"=== {name} {sym} {per} {fd}..{td} rc={rc} elapsed={el:.0f}s ===")
        out.append("init: " + (seg[0][:260] if seg else "NO INIT LOG"))
        out.append(f"signals/log lines for QN|{tag}: {len(tags)}")
        for l in tags[:6]: out.append("  " + l[:240])
        out.append("first QN lines: " + str(len(qnlines)))
        for k, v in rep.items(): out.append(f"  {k}: {v}")
        # copy report
        rp = os.path.join(DATA, name + ".htm")
        if os.path.exists(rp):
            shutil.copy2(rp, os.path.join(RES, name + "_report.htm"))
        print("\n".join(out[-12:]), flush=True)
    txt = "\n".join(out) + "\n"
    open(os.path.join(RES, "mt5_crosscheck.txt"), "a", encoding="utf-8").write(txt)
    print("DONE")


if __name__ == "__main__":
    main()
