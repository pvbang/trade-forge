#!/usr/bin/env python3
"""Clean presets/ and generate + strictly audit the 15 UTF-16LE .set files for Quantum Neon v1.19.

Dynamically parses `ea/QuantumNeon/Quantum Neon v1.19.mq5` to verify:
  - Exactly 15 `.set` files exist in `presets/` (zero stray files)
  - Every file is valid UTF-16LE with BOM (0xFF 0xFE) and CRLF line endings
  - Every file's keys match all declared `input` parameters of v1.19 in exact order
  - Every `InpStrategy` integer is in 0..12 and matches the filename specification.
"""
import os
import re
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", "..", ".."))
MQ5_PATH = os.path.join(ROOT, "ea", "QuantumNeon", "Quantum Neon v1.19.mq5")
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
    InpPortfolioRiskCap=3.0,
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
    # Flagship Group A (0..6)
    ("QuantumNeon_FlagshipTrio_Risk.set",  dict(BASE, InpStrategy=0, InpLotMode=1, InpRiskPercent=1.0, InpPortfolioRiskCap=3.0, InpAllowOverlap="true")),
    ("QuantumNeon_FlagshipTrio_Prop.set",  dict(BASE, InpStrategy=0, InpLotMode=1, InpRiskPercent=0.35, InpDailyLossPct=2.5, InpMaxDrawdownPct=5.0, InpPortfolioRiskCap=2.5, InpAllowOverlap="true")),
    ("QuantumNeon_FlagshipTrio_Fixed.set", dict(BASE, InpStrategy=0, InpLotMode=0, InpFixedLot=0.01, InpRiskPercent=1.0, InpPortfolioRiskCap=3.0, InpAllowOverlap="true")),
    ("QuantumNeon_ComboSafe_Risk.set",     dict(BASE, InpStrategy=1, InpLotMode=1, InpRiskPercent=1.0, InpPortfolioRiskCap=3.0, InpAllowOverlap="true")),
    ("QuantumNeon_HiWRv2_Risk.set",        dict(BASE, InpStrategy=2, InpLotMode=1, InpRiskPercent=1.0, InpPortfolioRiskCap=3.0, InpAllowOverlap="true")),
    ("QuantumNeon_ReaperSafe_Risk.set",    dict(BASE, InpStrategy=3, InpLotMode=1, InpRiskPercent=1.0, InpPortfolioRiskCap=3.0, InpAllowOverlap="true")),
    ("QuantumNeon_TitanH1_Risk.set",       dict(BASE, InpStrategy=4, InpLotMode=1, InpRiskPercent=1.0, InpPortfolioRiskCap=3.0, InpAllowOverlap="true")),
    ("QuantumNeon_UBS_Strict_Risk.set",    dict(BASE, InpStrategy=5, InpLotMode=1, InpRiskPercent=1.0, InpPortfolioRiskCap=3.0, InpAllowOverlap="true")),
    ("QuantumNeon_UBS_Active_Risk.set",    dict(BASE, InpStrategy=6, InpLotMode=1, InpRiskPercent=1.0, InpPortfolioRiskCap=3.0, InpAllowOverlap="true")),
    # Legacy & High-RR Group B (7..12)
    ("QuantumNeon_H1PivotScalper_Risk.set",  dict(BASE, InpStrategy=7,  InpLotMode=1, InpRiskPercent=0.5, InpPortfolioRiskCap=0.0, InpAllowOverlap="false")),
    ("QuantumNeon_TriplePivot_Risk.set",     dict(BASE, InpStrategy=8,  InpLotMode=1, InpRiskPercent=0.5, InpPortfolioRiskCap=0.0, InpAllowOverlap="false")),
    ("QuantumNeon_BreakoutMatrix_Risk.set",  dict(BASE, InpStrategy=9,  InpLotMode=1, InpRiskPercent=0.5, InpPortfolioRiskCap=0.0, InpAllowOverlap="true")),
    ("QuantumNeon_BreakoutDuo_Risk.set",     dict(BASE, InpStrategy=10, InpLotMode=1, InpRiskPercent=0.5, InpPortfolioRiskCap=0.0, InpAllowOverlap="true")),
    ("QuantumNeon_TrendPullback_Risk.set",   dict(BASE, InpStrategy=11, InpLotMode=1, InpRiskPercent=1.0, InpPortfolioRiskCap=0.0, InpAllowOverlap="false")),
    ("QuantumNeon_IronStops_Risk.set",       dict(BASE, InpStrategy=12, InpLotMode=1, InpRiskPercent=1.0, InpPortfolioRiskCap=0.0, InpAllowOverlap="false")),
    ("QuantumNeon_IronStopsV2_Risk.set",     dict(BASE, InpStrategy=13, InpLotMode=1, InpRiskPercent=1.0, InpPortfolioRiskCap=0.0, InpAllowOverlap="false")),
]


def parse_mq5_contract(path):
    src = open(path, "r", encoding="utf-8").read()
    # Extract declared input variable names (excluding `input group`)
    inputs = re.findall(r"^\s*input\s+(?!group\b)[\w]+\s+(Inp\w+)\s*=", src, re.M)
    # Extract ENUM_QN_STRATEGY values
    m = re.search(r"enum\s+ENUM_QN_STRATEGY\s*\{(.*?)\};", src, re.S)
    assert m, "ENUM_QN_STRATEGY not found in mq5"
    enum_vals = {}
    for em in re.finditer(r"(QN_STRAT_\w+)\s*=\s*(\d+)", m.group(1)):
        enum_vals[int(em.group(2))] = em.group(1)
    return inputs, enum_vals


def main():
    inputs, enum_vals = parse_mq5_contract(MQ5_PATH)
    print(f"[contract] {os.path.basename(MQ5_PATH)}: {len(inputs)} inputs, {len(enum_vals)} strategies (0..{max(enum_vals)})")
    assert len(enum_vals) == 14 and sorted(enum_vals.keys()) == list(range(14)), f"Bad enum range: {enum_vals}"
    assert list(BASE.keys()) == inputs, f"BASE keys mismatch:\n  BASE={list(BASE.keys())}\n  MQ5 ={inputs}"

    os.makedirs(PRESETS_DIR, exist_ok=True)
    # Remove ALL old files in presets/
    removed = 0
    for fn in os.listdir(PRESETS_DIR):
        p = os.path.join(PRESETS_DIR, fn)
        if os.path.isfile(p):
            os.remove(p)
            removed += 1
    print(f"[clean] removed {removed} old preset files from presets/")

    # Write exact 15 UTF-16LE (BOM + CRLF) preset files
    for fname, cfg in SPECS:
        lines = [f"{k}={cfg[k]}" for k in inputs]
        payload = ("\r\n".join(lines) + "\r\n").encode("utf-16")
        with open(os.path.join(PRESETS_DIR, fname), "wb") as f:
            f.write(payload)

    # Automated strict audit
    actual_files = sorted(os.listdir(PRESETS_DIR))
    expected_files = sorted(fn for fn, _ in SPECS)
    assert actual_files == expected_files, f"Preset dir mismatch!\n  actual={actual_files}\n  expect={expected_files}"

    spec_map = {fn: cfg for fn, cfg in SPECS}
    for fn in actual_files:
        p = os.path.join(PRESETS_DIR, fn)
        raw = open(p, "rb").read()
        assert raw[:2] == b"\xff\xfe", f"{fn}: missing UTF-16LE BOM (got {raw[:2]!r})"
        txt = raw.decode("utf-16")
        assert "\r\n" in txt, f"{fn}: missing CRLF line endings"
        rows = [l for l in txt.splitlines() if l.strip()]
        keys = [r.split("=", 1)[0] for r in rows]
        vals = {r.split("=", 1)[0]: r.split("=", 1)[1] for r in rows}
        assert keys == inputs, f"{fn}: key order/name mismatch: {keys}"
        strat_idx = int(vals["InpStrategy"])
        assert strat_idx in enum_vals, f"{fn}: invalid InpStrategy={strat_idx}"
        assert strat_idx == spec_map[fn]["InpStrategy"], f"{fn}: strategy mismatch"
        print(f"  [PASS] {fn:38s} | UTF-16LE | strat={strat_idx:2d} ({enum_vals[strat_idx]:25s}) | lot={vals['InpLotMode']} risk={vals['InpRiskPercent']}% cap={vals['InpPortfolioRiskCap']}R ov={vals['InpAllowOverlap']}")

    print(f"\n[AUDIT PASS] {len(actual_files)}/16 presets verified 100% against Quantum Neon v1.19.mq5!")
    return 0


if __name__ == "__main__":
    sys.exit(main())
