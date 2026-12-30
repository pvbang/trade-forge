#!/usr/bin/env python3
"""Generate and 100% contract-audit the 3 streamlined production UTF-16LE .set files for Quantum Neon v1.26.

Presets shipped in `ea/QuantumNeon/presets/` (23 inputs, v1.26 Enum 0..19):
  1. QuantumNeon_Personal_MaxProfit.set      (Enum 0: Apex Hybrid, Risk 1.0%, Cap 0.0, SameDir 0.0, HolGuard=true, Wknd=false)
  2. QuantumNeon_FTMO_Challenge_FastPass.set (Enum 0: Apex Hybrid, Risk 0.50%, Cap 5.0R, SameDir 0.0, Daily 3.8%, MaxDD 8.0%, News=true, Hol=true, Wknd=false)
  3. QuantumNeon_FTMO_Funded_Safe1Pct.set    (Enum 1: Flagship Penta, Risk 0.30%, Cap 3.0R, SameDir 0.85%, Daily 3.5%, MaxDD 7.5%, News=true, Hol=true, Wknd=true)
"""
import os
import re
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", "..", ".."))
MQ5_PATH = os.path.join(ROOT, "ea", "QuantumNeon", "Quantum Neon v1.26.mq5")
PRESETS_DIR = os.path.join(ROOT, "ea", "QuantumNeon", "presets")

BASE = dict(
    InpStrategy=0,
    InpLotMode=1,
    InpFixedLot=0.01,
    InpRiskPercent=1.0,
    InpDailyLossPct=0.0,
    InpMaxDrawdownPct=0.0,
    InpWeekendClose="false",
    InpHolidayGuard="true",
    InpMaxTotalPos=0,
    InpAllowOverlap="true",
    InpPortfolioRiskCap=0.0,
    InpGlobalRiskCap="false",
    InpMaxSameDirRiskPct=0.0,
    InpNewsFilter="true",
    InpNewsImpact=0,
    InpNewsBeforeMin=30,
    InpNewsAfterMin=30,
    InpTesterGmt=0,
    InpMaxSpreadPoints=300,
    InpSlippagePoints=50,
    InpMagic=909,
    InpShowDashboard="true",
    InpShowSignals="true",
)


def parse_mq5_contract(path):
    src = open(path, "r", encoding="utf-8").read()
    inputs = re.findall(r"^\s*input\s+(?!group\b)[\w]+\s+(Inp\w+)\s*=", src, re.M)
    m = re.search(r"enum\s+ENUM_QN_STRATEGY\s*\{(.*?)\};", src, re.S)
    assert m, "ENUM_QN_STRATEGY not found in mq5"
    enum_vals = {}
    for em in re.finditer(r"(QN_STRAT_\w+)\s*=\s*(\d+)", m.group(1)):
        enum_vals[int(em.group(2))] = em.group(1)
    return inputs, enum_vals


def main():
    inputs, enum_vals = parse_mq5_contract(MQ5_PATH)
    print(f"[contract] {os.path.basename(MQ5_PATH)}: {len(inputs)} inputs, {len(enum_vals)} strategies (0..{max(enum_vals)})")
    assert len(inputs) == 23, f"Expected 23 inputs, got {len(inputs)}"
    assert len(enum_vals) == 20 and sorted(enum_vals.keys()) == list(range(20)), f"Bad enum range: {enum_vals}"
    assert enum_vals[0] == "QN_STRAT_APEX_HYBRID"
    assert enum_vals[1] == "QN_STRAT_FLAGSHIP_PENTA"
    assert list(BASE.keys()) == inputs, f"BASE keys mismatch:\n  BASE={list(BASE.keys())}\n  MQ5 ={inputs}"

    specs = [
        ("QuantumNeon_Personal_MaxProfit.set", dict(
            BASE,
            InpStrategy=0,
            InpRiskPercent=1.0,
            InpPortfolioRiskCap=0.0,
            InpMaxSameDirRiskPct=0.0,
            InpAllowOverlap="true",
            InpNewsFilter="true",
            InpHolidayGuard="true",
            InpWeekendClose="false",
            InpDailyLossPct=0.0,
            InpMaxDrawdownPct=0.0,
        )),
        ("QuantumNeon_FTMO_Challenge_FastPass.set", dict(
            BASE,
            InpStrategy=0,
            InpRiskPercent=0.50,
            InpPortfolioRiskCap=5.0,
            InpMaxSameDirRiskPct=0.0,
            InpAllowOverlap="true",
            InpNewsFilter="true",
            InpHolidayGuard="true",
            InpWeekendClose="false",
            InpDailyLossPct=3.8,
            InpMaxDrawdownPct=8.0,
        )),
        ("QuantumNeon_FTMO_Funded_Safe1Pct.set", dict(
            BASE,
            InpStrategy=1,
            InpRiskPercent=0.30,
            InpPortfolioRiskCap=3.0,
            InpMaxSameDirRiskPct=0.85,
            InpAllowOverlap="true",
            InpNewsFilter="true",
            InpHolidayGuard="true",
            InpWeekendClose="true",
            InpDailyLossPct=3.5,
            InpMaxDrawdownPct=7.5,
        )),
    ]

    os.makedirs(PRESETS_DIR, exist_ok=True)
    for fn in os.listdir(PRESETS_DIR):
        p = os.path.join(PRESETS_DIR, fn)
        if os.path.isfile(p):
            os.remove(p)

    for fname, cfg in specs:
        lines = [f"{k}={cfg[k]}" for k in inputs]
        payload = ("\r\n".join(lines) + "\r\n").encode("utf-16")
        with open(os.path.join(PRESETS_DIR, fname), "wb") as f:
            f.write(payload)

    actual_files = sorted(os.listdir(PRESETS_DIR))
    expected_files = sorted(fn for fn, _ in specs)
    assert actual_files == expected_files, f"Preset dir mismatch: {actual_files} != {expected_files}"

    spec_map = {fn: cfg for fn, cfg in specs}
    for fn in actual_files:
        p = os.path.join(PRESETS_DIR, fn)
        raw = open(p, "rb").read()
        assert raw[:2] == b"\xff\xfe", f"{fn}: missing UTF-16LE BOM"
        txt = raw.decode("utf-16")
        assert "\r\n" in txt, f"{fn}: missing CRLF"
        rows = [l for l in txt.splitlines() if l.strip()]
        keys = [r.split("=", 1)[0] for r in rows]
        vals = {r.split("=", 1)[0]: r.split("=", 1)[1] for r in rows}
        assert keys == inputs, f"{fn}: key order/name mismatch: {keys}"
        strat_idx = int(vals["InpStrategy"])
        assert strat_idx in enum_vals and strat_idx == spec_map[fn]["InpStrategy"]
        print(
            f"  [PASS] {fn:40s} | strat={strat_idx:2d} ({enum_vals[strat_idx]:24s}) "
            f"| risk={vals['InpRiskPercent']}% cap={vals['InpPortfolioRiskCap']}R "
            f"sameDir={vals['InpMaxSameDirRiskPct']}% daily={vals['InpDailyLossPct']}% "
            f"maxDD={vals['InpMaxDrawdownPct']}% hol={vals['InpHolidayGuard']} wknd={vals['InpWeekendClose']}"
        )

    print(f"\n[AUDIT PASS] {len(actual_files)}/{len(specs)} presets verified 100% against Quantum Neon v1.26.mq5!")
    return 0


if __name__ == "__main__":
    sys.exit(main())
