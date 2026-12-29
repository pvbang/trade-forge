#!/usr/bin/env python3
"""Generate and strictly audit the 2 production UTF-16LE .set files for Quantum Neon v1.22.

Dynamically parses `ea/QuantumNeon/Quantum Neon v1.22.mq5` to verify:
  - Exactly 2 files exist in `presets/`:
      1. `QuantumNeon_Personal_MaxProfit.set`
      2. `QuantumNeon_Prop_FTMO.set`
  - Valid UTF-16LE with BOM (0xFF 0xFE) and CRLF line endings
  - All 21 declared `input` parameters (including `InpWeekendClose`) match in exact order
  - Valid `InpStrategy` in `0..16`
"""
import argparse
import os
import re
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", "..", ".."))
MQ5_PATH = os.path.join(ROOT, "ea", "QuantumNeon", "Quantum Neon v1.22.mq5")
PRESETS_DIR = os.path.join(ROOT, "presets")

BASE = dict(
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
    ap = argparse.ArgumentParser()
    ap.add_argument("--ftmo-weekend-close", default="true", choices=["true", "false"])
    args = ap.parse_args()

    specs = [
        (
            "QuantumNeon_Personal_MaxProfit.set",
            dict(
                BASE,
                InpStrategy=0,
                InpLotMode=1,
                InpRiskPercent=1.0,
                InpDailyLossPct=0.0,
                InpMaxDrawdownPct=0.0,
                InpWeekendClose="false",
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
                InpWeekendClose=args.ftmo_weekend_close,
                InpAllowOverlap="true",
                InpPortfolioRiskCap=3.0,
                InpNewsFilter="true",
            ),
        ),
    ]

    inputs, enum_vals = parse_mq5_contract(MQ5_PATH)
    print(f"[contract] {os.path.basename(MQ5_PATH)}: {len(inputs)} inputs, {len(enum_vals)} strategies (0..{max(enum_vals)})")
    assert len(enum_vals) == 17 and sorted(enum_vals.keys()) == list(range(17)), f"Bad enum range: {enum_vals}"
    assert enum_vals[0] == "QN_STRAT_FLAGSHIP_PENTA"
    assert enum_vals[1] == "QN_STRAT_FLAGSHIP_TRIO"
    assert list(BASE.keys()) == inputs, f"BASE keys mismatch:\n  BASE={list(BASE.keys())}\n  MQ5 ={inputs}"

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
            f"  [PASS] {fn:38s} | strat={strat_idx} ({enum_vals[strat_idx]}) "
            f"| risk={vals['InpRiskPercent']}% cap={vals['InpPortfolioRiskCap']}R "
            f"daily={vals['InpDailyLossPct']}% maxDD={vals['InpMaxDrawdownPct']}% "
            f"wkndClose={vals['InpWeekendClose']} news={vals['InpNewsFilter']}"
        )

    print(f"\n[AUDIT PASS] {len(actual_files)}/{len(specs)} presets verified 100% against Quantum Neon v1.22.mq5!")
    return 0


if __name__ == "__main__":
    sys.exit(main())
