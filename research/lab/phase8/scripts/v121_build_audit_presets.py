#!/usr/bin/env python3
"""Clean presets/ and generate + strictly audit the 2 production UTF-16LE .set files for Quantum Neon v1.21.

Dynamically parses `ea/QuantumNeon/Quantum Neon v1.21.mq5` to verify:
  - Exactly 2 files exist in `presets/`:
      1. `QuantumNeon_Personal_MaxProfit.set`
      2. `QuantumNeon_Prop_FTMO.set`
  - Every file is valid UTF-16LE with BOM (0xFF 0xFE) and CRLF line endings
  - Every file's keys match all 20 declared `input` parameters of v1.21 in exact order
  - Every `InpStrategy` integer is valid in `0..16` and matches the specification
"""
import os
import re
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", "..", ".."))
MQ5_PATH = os.path.join(ROOT, "ea", "QuantumNeon", "Quantum Neon v1.21.mq5")
PRESETS_DIR = os.path.join(ROOT, "presets")

BASE = dict(
    InpStrategy=0,
    InpLotMode=1,
    InpFixedLot=0.01,
    InpRiskPercent=1.0,
    InpDailyLossPct=0.0,
    InpMaxDrawdownPct=0.0,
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
    InpShowDashboard="true",
    InpShowSignals="true",
)

SPECS = [
    (
        "QuantumNeon_Personal_MaxProfit.set",
        dict(
            BASE,
            InpStrategy=0,
            InpLotMode=1,
            InpRiskPercent=1.0,
            InpDailyLossPct=0.0,
            InpMaxDrawdownPct=0.0,
            InpAllowOverlap="true",
            InpPortfolioRiskCap=0.0,
            InpNewsFilter="true",
        ),
    ),
    (
        "QuantumNeon_Prop_FTMO.set",
        dict(
            BASE,
            InpStrategy=0,
            InpLotMode=1,
            InpRiskPercent=0.30,
            InpDailyLossPct=3.5,
            InpMaxDrawdownPct=7.5,
            InpAllowOverlap="true",
            InpPortfolioRiskCap=3.0,
            InpNewsFilter="true",
        ),
    ),
]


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
    assert len(enum_vals) == 17 and sorted(enum_vals.keys()) == list(range(17)), f"Bad enum range: {enum_vals}"
    assert enum_vals[0] == "QN_STRAT_FLAGSHIP_PENTA", f"Expected enum 0 = QN_STRAT_FLAGSHIP_PENTA, got {enum_vals[0]}"
    assert enum_vals[1] == "QN_STRAT_FLAGSHIP_TRIO", f"Expected enum 1 = QN_STRAT_FLAGSHIP_TRIO, got {enum_vals[1]}"
    assert list(BASE.keys()) == inputs, f"BASE keys mismatch:\n  BASE={list(BASE.keys())}\n  MQ5 ={inputs}"

    os.makedirs(PRESETS_DIR, exist_ok=True)
    removed = 0
    for fn in os.listdir(PRESETS_DIR):
        p = os.path.join(PRESETS_DIR, fn)
        if os.path.isfile(p):
            os.remove(p)
            removed += 1
    print(f"[clean] removed {removed} old preset files from presets/")

    for fname, cfg in SPECS:
        lines = [f"{k}={cfg[k]}" for k in inputs]
        payload = ("\r\n".join(lines) + "\r\n").encode("utf-16")
        with open(os.path.join(PRESETS_DIR, fname), "wb") as f:
            f.write(payload)

    actual_files = sorted(os.listdir(PRESETS_DIR))
    expected_files = sorted(fn for fn, _ in SPECS)
    assert actual_files == expected_files, f"Preset dir mismatch!\n  actual={actual_files}\n  expect={expected_files}"

    spec_map = {fn: cfg for fn, cfg in SPECS}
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
            f"  [PASS] {fn:38s} | strat={strat_idx} ({enum_vals[strat_idx]}) "
            f"| risk={vals['InpRiskPercent']}% cap={vals['InpPortfolioRiskCap']}R "
            f"daily={vals['InpDailyLossPct']}% maxDD={vals['InpMaxDrawdownPct']}% news={vals['InpNewsFilter']}"
        )

    print(f"\n[AUDIT PASS] {len(actual_files)}/{len(SPECS)} presets verified 100% against Quantum Neon v1.21.mq5!")
    return 0


if __name__ == "__main__":
    sys.exit(main())
