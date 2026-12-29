#!/usr/bin/env python3
"""Clean presets/ and generate + strictly audit UTF-16LE .set files for Quantum Neon v1.20.

Dynamically parses `ea/QuantumNeon/Quantum Neon v1.20.mq5` to verify:
  - Every file is valid UTF-16LE with BOM (0xFF 0xFE) and CRLF line endings
  - Every file's keys match all declared `input` parameters of v1.20 in exact order (20 inputs)
  - Every `InpStrategy` integer is in 0..16 and matches the filename specification
  - Clean symbol-grouped naming: XAUUSD (incl. Flagship Penta MaxProfit/Balanced & single Iron Stops),
    BTCUSD, USTEC, US500, US30 + Multi-Asset Prop Portfolio presets.
"""
import os
import re
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", "..", ".."))
MQ5_PATH = os.path.join(ROOT, "ea", "QuantumNeon", "Quantum Neon v1.20.mq5")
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
    # --- XAUUSD Flagship & Core (0..7) ---
    ("QuantumNeon_XAU_FlagshipTrio_Risk.set",       dict(BASE, InpStrategy=0,  InpLotMode=1, InpRiskPercent=1.0,  InpPortfolioRiskCap=3.0, InpAllowOverlap="true")),
    ("QuantumNeon_XAU_FlagshipTrio_Prop.set",       dict(BASE, InpStrategy=0,  InpLotMode=1, InpRiskPercent=0.35, InpDailyLossPct=2.5, InpMaxDrawdownPct=5.0, InpPortfolioRiskCap=2.5, InpAllowOverlap="true")),
    ("QuantumNeon_XAU_FlagshipTrio_Fixed.set",      dict(BASE, InpStrategy=0,  InpLotMode=0, InpFixedLot=0.01,    InpRiskPercent=1.0, InpPortfolioRiskCap=3.0, InpAllowOverlap="true")),
    ("QuantumNeon_XAU_FlagshipPenta_MaxProfit.set", dict(BASE, InpStrategy=1,  InpLotMode=1, InpRiskPercent=1.0,  InpPortfolioRiskCap=0.0, InpAllowOverlap="true")),
    ("QuantumNeon_XAU_FlagshipPenta_Balanced.set",  dict(BASE, InpStrategy=1,  InpLotMode=1, InpRiskPercent=1.0,  InpPortfolioRiskCap=5.0, InpAllowOverlap="true")),
    ("QuantumNeon_XAU_ComboSafe_Risk.set",          dict(BASE, InpStrategy=2,  InpLotMode=1, InpRiskPercent=1.0,  InpPortfolioRiskCap=3.0, InpAllowOverlap="true")),
    ("QuantumNeon_XAU_HiWRv2_Risk.set",             dict(BASE, InpStrategy=3,  InpLotMode=1, InpRiskPercent=1.0,  InpPortfolioRiskCap=3.0, InpAllowOverlap="true")),
    ("QuantumNeon_XAU_ReaperSafe_Risk.set",         dict(BASE, InpStrategy=4,  InpLotMode=1, InpRiskPercent=1.0,  InpPortfolioRiskCap=3.0, InpAllowOverlap="true")),
    ("QuantumNeon_XAU_TitanH1_Risk.set",            dict(BASE, InpStrategy=5,  InpLotMode=1, InpRiskPercent=1.0,  InpPortfolioRiskCap=3.0, InpAllowOverlap="true")),
    ("QuantumNeon_XAU_UBS_Strict_Risk.set",         dict(BASE, InpStrategy=6,  InpLotMode=1, InpRiskPercent=1.0,  InpPortfolioRiskCap=3.0, InpAllowOverlap="true")),
    ("QuantumNeon_XAU_UBS_Active_Risk.set",         dict(BASE, InpStrategy=7,  InpLotMode=1, InpRiskPercent=1.0,  InpPortfolioRiskCap=3.0, InpAllowOverlap="true")),

    # --- XAUUSD Legacy & High-RR Swing (8..13) ---
    ("QuantumNeon_XAU_H1PivotScalper_Risk.set",     dict(BASE, InpStrategy=8,  InpLotMode=1, InpRiskPercent=0.5,  InpPortfolioRiskCap=0.0, InpAllowOverlap="false")),
    ("QuantumNeon_XAU_TriplePivot_Risk.set",        dict(BASE, InpStrategy=9,  InpLotMode=1, InpRiskPercent=0.5,  InpPortfolioRiskCap=0.0, InpAllowOverlap="false")),
    ("QuantumNeon_XAU_BreakoutMatrix_Risk.set",     dict(BASE, InpStrategy=10, InpLotMode=1, InpRiskPercent=0.5,  InpPortfolioRiskCap=0.0, InpAllowOverlap="true")),
    ("QuantumNeon_XAU_BreakoutDuo_Risk.set",        dict(BASE, InpStrategy=11, InpLotMode=1, InpRiskPercent=0.5,  InpPortfolioRiskCap=0.0, InpAllowOverlap="true")),
    ("QuantumNeon_XAU_TrendPullback_Risk.set",      dict(BASE, InpStrategy=12, InpLotMode=1, InpRiskPercent=1.0,  InpPortfolioRiskCap=0.0, InpAllowOverlap="false")),
    ("QuantumNeon_XAU_IronStops_Risk.set",          dict(BASE, InpStrategy=13, InpLotMode=1, InpRiskPercent=1.0,  InpPortfolioRiskCap=0.0, InpAllowOverlap="false")),

    # --- Phase 8 Multi-Asset Diversifiers (14..16, InpMaxSpreadPoints=0 uses ATR-relative guard) ---
    ("QuantumNeon_USTEC_IdxMR_RSI2_Risk.set",       dict(BASE, InpStrategy=14, InpLotMode=1, InpRiskPercent=1.0,  InpPortfolioRiskCap=0.0, InpAllowOverlap="false", InpMaxSpreadPoints=0)),
    ("QuantumNeon_US500_IdxMR_RSI2_Risk.set",       dict(BASE, InpStrategy=14, InpLotMode=1, InpRiskPercent=1.0,  InpPortfolioRiskCap=0.0, InpAllowOverlap="false", InpMaxSpreadPoints=0)),
    ("QuantumNeon_US30_IdxMR_RSI2_Risk.set",        dict(BASE, InpStrategy=14, InpLotMode=1, InpRiskPercent=1.0,  InpPortfolioRiskCap=0.0, InpAllowOverlap="false", InpMaxSpreadPoints=0)),
    ("QuantumNeon_BTC_H4DonchianCTA_Risk.set",      dict(BASE, InpStrategy=15, InpLotMode=1, InpRiskPercent=1.0,  InpPortfolioRiskCap=0.0, InpAllowOverlap="false", InpMaxSpreadPoints=0)),
    ("QuantumNeon_USTEC_D1DonchianCTA_Risk.set",    dict(BASE, InpStrategy=16, InpLotMode=1, InpRiskPercent=1.0,  InpPortfolioRiskCap=0.0, InpAllowOverlap="false", InpMaxSpreadPoints=0)),
    ("QuantumNeon_BTC_D1DonchianCTA_Risk.set",      dict(BASE, InpStrategy=16, InpLotMode=1, InpRiskPercent=1.0,  InpPortfolioRiskCap=0.0, InpAllowOverlap="false", InpMaxSpreadPoints=0)),

    # --- Phase 8 Multi-Asset Prop Portfolio Pack (attach across 5-6 charts with Global Risk Cap 6.0R, 0.21% Prop / 0.50% Personal) ---
    ("QuantumNeon_MultiProp_1_XAU_Trio.set",        dict(BASE, InpStrategy=0,  InpLotMode=1, InpRiskPercent=0.21, InpDailyLossPct=3.0, InpMaxDrawdownPct=8.0, InpPortfolioRiskCap=6.0, InpGlobalRiskCap="true", InpAllowOverlap="true")),
    ("QuantumNeon_MultiProp_2_XAU_IronStops.set",   dict(BASE, InpStrategy=13, InpLotMode=1, InpRiskPercent=0.21, InpDailyLossPct=3.0, InpMaxDrawdownPct=8.0, InpPortfolioRiskCap=6.0, InpGlobalRiskCap="true", InpAllowOverlap="true")),
    ("QuantumNeon_MultiProp_3_USTEC_IdxMR.set",     dict(BASE, InpStrategy=14, InpLotMode=1, InpRiskPercent=0.21, InpDailyLossPct=3.0, InpMaxDrawdownPct=8.0, InpPortfolioRiskCap=6.0, InpGlobalRiskCap="true", InpAllowOverlap="false", InpMaxSpreadPoints=0)),
    ("QuantumNeon_MultiProp_4_US500_IdxMR.set",     dict(BASE, InpStrategy=14, InpLotMode=1, InpRiskPercent=0.21, InpDailyLossPct=3.0, InpMaxDrawdownPct=8.0, InpPortfolioRiskCap=6.0, InpGlobalRiskCap="true", InpAllowOverlap="false", InpMaxSpreadPoints=0)),
    ("QuantumNeon_MultiProp_5_BTC_H4CTA.set",       dict(BASE, InpStrategy=15, InpLotMode=1, InpRiskPercent=0.21, InpDailyLossPct=3.0, InpMaxDrawdownPct=8.0, InpPortfolioRiskCap=6.0, InpGlobalRiskCap="true", InpAllowOverlap="false", InpMaxSpreadPoints=0)),
    ("QuantumNeon_MultiProp_6_USTEC_D1CTA.set",     dict(BASE, InpStrategy=16, InpLotMode=1, InpRiskPercent=0.21, InpDailyLossPct=3.0, InpMaxDrawdownPct=8.0, InpPortfolioRiskCap=6.0, InpGlobalRiskCap="true", InpAllowOverlap="false", InpMaxSpreadPoints=0)),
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
        print(f"  [PASS] {fn:45s} | strat={strat_idx:2d} ({enum_vals[strat_idx]:24s}) | risk={vals['InpRiskPercent']:4s}% cap={vals['InpPortfolioRiskCap']}R glob={vals['InpGlobalRiskCap']:5s} sp={vals['InpMaxSpreadPoints']}")

    print(f"\n[AUDIT PASS] {len(actual_files)}/{len(SPECS)} presets verified 100% against Quantum Neon v1.20.mq5!")
    return 0


if __name__ == "__main__":
    sys.exit(main())
