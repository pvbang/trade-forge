#!/usr/bin/env python3
"""Generate and 100% contract-audit all 6 production UTF-16LE .set files for Quantum Neon v1.24.

Presets shipped in `ea/QuantumNeon/presets/` (updated for v1.24 6-group Enum 0..19):
  1. QuantumNeon_Personal_MaxProfit.set         (Enum 0: [FLAGSHIP] Flagship Penta, Risk 1.0%, Cap 0.0)
  2. QuantumNeon_Prop_FTMO.set                  (Enum 0: [FLAGSHIP] Flagship Penta, Risk 0.30%, Daily 3.5%, MaxDD 7.5%, Cap 3.0R, WkndClose=true)
  3. QuantumNeon_SniperConvex_Penta_Personal.set(Enum 6: [SNIPER]   Sniper Convex Penta, Risk 0.50%, Cap 6.0R)
  4. QuantumNeon_SniperConvex_Trio_Personal.set (Enum 7: [SNIPER]   Sniper Convex Trio, Risk 1.0%, Cap 4.0R)
  5. QuantumNeon_SniperConvex_Prop_FTMO.set     (Enum 7: [SNIPER]   Sniper Convex Trio, Risk 0.25%, Daily 3.5%, MaxDD 7.5%, Cap 3.0R, WkndClose=true)
  6. QuantumNeon_ApexHybrid_Personal.set        (Enum 8: [HYBRID]   Apex Hybrid, Risk 1.00%, Cap 0.0 OFF — v1.24 Champion)
"""
import os
import re
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", "..", ".."))
MQ5_PATH = os.path.join(ROOT, "ea", "QuantumNeon", "Quantum Neon v1.24.mq5")
PRESETS_DIR = os.path.join(ROOT, "ea", "QuantumNeon", "presets")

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
    inputs, enum_vals = parse_mq5_contract(MQ5_PATH)
    print(f"[contract] {os.path.basename(MQ5_PATH)}: {len(inputs)} inputs, {len(enum_vals)} strategies (0..{max(enum_vals)})")
    assert len(enum_vals) == 20 and sorted(enum_vals.keys()) == list(range(20)), f"Bad enum range: {enum_vals}"
    assert enum_vals[0] == "QN_STRAT_FLAGSHIP_PENTA"
    assert enum_vals[6] == "QN_STRAT_SNIPER_CONVEX_PENTA"
    assert enum_vals[7] == "QN_STRAT_SNIPER_CONVEX_TRIO"
    assert enum_vals[8] == "QN_STRAT_APEX_HYBRID"
    assert list(BASE.keys()) == inputs, f"BASE keys mismatch:\n  BASE={list(BASE.keys())}\n  MQ5 ={inputs}"

    specs = [
        ("QuantumNeon_Personal_MaxProfit.set", dict(BASE, InpStrategy=0, InpRiskPercent=1.0, InpPortfolioRiskCap=0.0)),
        ("QuantumNeon_Prop_FTMO.set", dict(BASE, InpStrategy=0, InpRiskPercent=0.30, InpDailyLossPct=3.5, InpMaxDrawdownPct=7.5, InpWeekendClose="true", InpPortfolioRiskCap=3.0)),
        ("QuantumNeon_SniperConvex_Penta_Personal.set", dict(BASE, InpStrategy=6, InpRiskPercent=0.50, InpPortfolioRiskCap=6.0)),
        ("QuantumNeon_SniperConvex_Trio_Personal.set", dict(BASE, InpStrategy=7, InpRiskPercent=1.0, InpPortfolioRiskCap=4.0)),
        ("QuantumNeon_SniperConvex_Prop_FTMO.set", dict(BASE, InpStrategy=7, InpRiskPercent=0.25, InpDailyLossPct=3.5, InpMaxDrawdownPct=7.5, InpWeekendClose="true", InpPortfolioRiskCap=3.0)),
        ("QuantumNeon_ApexHybrid_Personal.set", dict(BASE, InpStrategy=8, InpRiskPercent=1.0, InpPortfolioRiskCap=0.0)),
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
            f"  [PASS] {fn:46s} | strat={strat_idx:2d} ({enum_vals[strat_idx]:28s}) "
            f"| risk={vals['InpRiskPercent']}% cap={vals['InpPortfolioRiskCap']}R "
            f"daily={vals['InpDailyLossPct']}% maxDD={vals['InpMaxDrawdownPct']}% wknd={vals['InpWeekendClose']}"
        )

    print(f"\n[AUDIT PASS] {len(actual_files)}/{len(specs)} presets verified 100% against Quantum Neon v1.24.mq5!")
    return 0


if __name__ == "__main__":
    sys.exit(main())
