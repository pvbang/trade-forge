# PHASE 8 LOG — Stagnation & Equity Curve Quality Audit, Iron Stops v3 & Multi-Asset Prop Portfolio (Quantum Neon v1.20)

> **Date:** 2026-12-29 | **Workspace:** `research/lab/phase8/` | **Target EA:** `ea/QuantumNeon/Quantum Neon v1.20.mq5` (`errors=0, warnings=0`)
> **Dataset:** 15 Exness Real-Tick Markets (`2021-01-01` → `2026-12-31`, **72 months**, **2.23 billion real ticks**, 0 inverted quotes, real-spread calibrated costs in `results/p8_cost_calibration.json`).

---

## 0. Data Expansion & Calibration (15 Real-Tick Markets)
Expanded the 6-year Exness Real Tick warehouse from 9 to **15 tradeable instruments** (`432/432` months ingested with 0 errors):
- **Metals (2):** `XAUUSD` (ATR% 1.26%), `XAGUSD` (2.26%)
- **FX Majors & JPY Crosses (6):** `EURUSD` (0.47%), `GBPUSD` (0.58%), `USDJPY` (0.71%), `AUDUSD` (0.80%), `USDCAD` (0.51%), `GBPJPY` (0.79%), `EURJPY` (0.70%) *(7 FX pairs total)*
- **Global Equity Indices (4):** `USTEC` (1.61%), `US500` (1.11%), `US30` (1.03%), `DE30` (1.23% — Exness ticker for DAX; `DE40`/`GER40` are 404)
- **Crypto 24/7 (2):** `BTCUSD` (4.24%), `ETHUSD` (5.31%)

*Key structural observation:* Daily `ATR%` spans a **10× range** (`0.47%` on `EURUSD` to `5.31%` on `ETHUSD`), proving why copying XAUUSD `% price` thresholds blindly across asset classes failed in Phase 6.

---

## 1. Pillar 1 — Forensic Audit & Structural Upgrade of `Iron Stops v2` → `Iron Stops v3` (Enum `14`)

### 1.1 Trade-by-Trade Forensic Diagnosis (`results/p8_iron_v2_forensic.txt`, `charts/p8_iron_v2_forensic.png`)
- **Baseline `Iron Stops v2` (Enum `13`):** `n=483`, `Net +189.6R`, `PF 1.63`, `MaxDD 18.5R`, `Calmar 1.71`, **`MaxStag 293d`**, **`MaxCLM 4`**, **`ZeroWinM 23/72`**, `PosM 50.0%`, `Roll60 66.6%`, `26JO (Jul 1–Oct 15) = -4.5R`, `26ND (Nov 23–Dec 31) = -11.2R`.
- **Root cause:** **All-or-Nothing `TP = 4.0R` trap.** Out of `357` non-TP trades:
  - **`153` (`42.9%`)** reached `MFE >= +1.0R` before reversing to SL/BE.
  - **`77` (`21.6%`)** reached `MFE >= +2.0R` and gave back everything to BE (`0R`).
  - **`34` (`9.5%`)** reached `MFE >= +3.0R` and still closed at `0R`!
  - In the 2026 Jul–Dec pain windows alone, **6 trades** reached `+1.94R .. +3.66R` before reversing to `0R` / `-1R`.

### 1.2 Structural Upgrades Ranked on IS (`2021–2024`) & Validated on OOS (`2025–2026`) (`results/p8_iron_v2_validate.txt`, `charts/p8_iron_upgrade_compare.png`)

| Candidate | Cost | n | WR | PF | NetR | DD | Calmar | MaxStag | CLM | 0WinM | PosM% | Roll60% | 26JO | 26ND | 6-Yr Split | Lookahead / Plateau / CI95 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| `Iron_v2_Base` (`TP4_BE2`) | 1.0x | 483 | 26.1% | 1.63 | +189.6 | 18.5 | 1.71 | 293d | 4 | 23 | 50.0% | 66.6% | -4.5 | -11.2 | `6/6` | PASS / 100% / `[+0.211,+0.573]` |
| `1A_TP2.5_BE1.25` | 1.0x | 491 | 44.0% | 1.66 | +157.8 | 13.7 | 1.92 | 216d | 3 | 12 | 56.9% | 72.1% | +1.7 | -10.0 | `6/6` | PASS / 100% / `[+0.193,+0.453]` |
| `1A_P50@1.5_BE_TP3.5` | 1.0x | 484 | 46.9% | 1.66 | +161.2 | 12.6 | 2.13 | 222d | 2 | 11 | 58.3% | 73.1% | +2.0 | -8.6 | `6/6` | PASS / 100% / `[+0.200,+0.466]` |
| **`Iron_v3` (`1A_TP4_BE1.5_Lock1@2.5`)** | **1.0x** | **486** | **32.7%** | **1.65** | **+172.7** | **14.7** | **1.96** | **187d** | **2** | **14** | **62.5%** | **72.0%** | **+2.2** | **-9.2** | **`6/6`** | **PASS / 16/16 (100%) / `[+0.201,+0.515]`** |
| **`Iron_v3` (`1A_TP4_BE1.5_Lock1@2.5`)** | **2.0x** | **486** | **32.5%** | **1.50** | **+141.7** | **15.6** | **1.51** | **266d** | **2** | **14** | **61.1%** | **69.3%** | **+1.7** | **-9.7** | **`6/6`** | `21:+11 22:+21 23:+12 24:+19 25:+39 26:+40` |

- **Selected for Production (`Enum 14`, magic `base+77`):** **`Iron Stops v3` (`1A_TP4_BE1.5_Lock1@2.5`)** — single-order native `QN_SuTrailTick` (`BE @ +1.5R`, trail `1.2R` & lock `>= +1.0R` from `+2.5R`, keeps broker `TP = 4.0R`). Cuts MaxDD by **-21%**, cuts Max Stagnation by **-36%** (`293d → 187d`), halves MaxCLM (`4 → 2`), lifts `PosM%` (`50.0% → 62.5%`), flips 2026 Jul–Oct from **`-4.5R → +2.2R`**, and stays **6/6 positive years even at Stress 2.0×**.
- **Honest limit:** `26ND` chop (`-9.2R`) and the `~185d` single-symbol stagnation floor are structural on XAUUSD alone — solved by Pillar 3 (Multi-Asset Diversification).

---

## 2. Pillar 2 — Complete `v1.19` Stagnation & Seasonality Audit (`results/p8_v119_stagnation_audit.txt`, `charts/p8_v119_stagnation_audit.png`)
- **Flagship Trio (`Enum 0`, cap 3R):** `Net +227.4R`, `PF 1.78`, `MaxDD 11.3R`, `Calmar 3.37`, `MaxStag 187d` (`2023-04..10`), `ZeroWinM 0`, `PosM 69.4%`, `Roll60 79.6%`. Every XAUUSD-only strategy has a `187d–413d` stagnation floor.
- **Late-December Seasonality (Dec 20–31, 6 years):** **NOT a negative seasonal edge!** `Flagship Trio` was positive **4/6 years** in Dec 20–31 (`ComboSafe` positive `4/5` years, `+9.7R`); removing Dec 20–31 leaves 6-year Trio virtually identical (`+226.8R` vs `+227.4R`). **Decision:** Keep `Flagship Trio` 100% untouched (no calendar hack!).
- **UBS-ATR Jul–Nov 2026 flat:** Driven by `ATR_D1 / Med250` falling to `0.69–0.95` (Oct 2026: `0` trades Strict; `77` trades @ `0.4x` = `+0.19R` Active).

---

## 3. Pillar 3 — 15-Market Multi-Asset Alpha Discovery & Validation (`results/p8_multiasset_validate.txt`, `charts/p8_multiasset_winners.png`)
Tested 3 distinct families (ATR-Normalized Core/Titan/Reaper/UBS, Asset-Class-Native Session/MR, and Universal CTA H4/D1 Donchian + Chandelier Trail with NO TP cap) across 14 non-XAU markets:
- **FX (`EURUSD`, `GBPUSD`, `USDJPY`, `GBPJPY`, `EURJPY`, `AUDUSD`, `USDCAD`):** Intraday breakouts, Judas MR, PostFix MR, and H4 pullbacks failed Stress 2.0× under conservative Exness Standard spread + ECN comm (`USDJPY TitanATR_Fast` was `6/6` Base `PF 1.37` but collapsed to `PF 1.08` at 2.0× stress). Rejected from production.
- **Validated Non-XAU Winners (Integrated as Enums `15..17` in `MultiAssetEngine.mqh`):**

| Engine (Enum) | Symbol(s) | 1.0x PF / NetR / DD | 2.0x PF / NetR (Ret%) | 6-Yr Pos | Lookahead | 2D Plateau | Daily Corr vs XAU Trio |
|---|---|---|---|---|---|---|---|
| **US Index D1 RSI(2) MR (`15`)** | `USTEC` | `1.74` / `+8.2R` / `1.9R` | `1.70` / `+7.8R` (**98%**) | `5/6` | **PASS** | **16/16 (100%)** | `-0.010` |
| **US Index D1 RSI(2) MR (`15`)** | `US500` | `1.85` / `+8.4R` / `2.4R` | `1.76` / `+7.7R` (**95%**) | `5/6` | **PASS** | **16/16 (100%)** | `-0.005` |
| **US Index D1 RSI(2) MR (`15`)** | `US30` | `1.59` / `+8.7R` / `2.3R` | `1.54` / `+8.2R` (**97%**) | `4/6` | **PASS** | **16/16 (100%)** | `+0.005` |
| *US_Idx3 MR Basket (cap 3R)* | *3 Indices* | `1.67` / `+24.0R` / `5.3R` | `1.62` / `+22.5R` (**97%**) | `5/6` | — | `CI95 [+0.041,+0.231]` | `~0.00` |
| **Crypto H4 Donchian(40) CTA (`16`)** | `BTCUSD` | `1.24` / `+28.3R` / `9.6R` | `1.19` / `+23.5R` (**96%**) | **`6/6` (even @ 2x!)** | **PASS** | **16/16 (100%)** | `-0.016` |
| **Global D1 Donchian(20) CTA (`17`)** | `USTEC` | `1.49` / `+11.8R` / `5.0R` | `1.47` / `+11.4R` (**99%**) | `4/6` | **PASS** | **16/16 (100%)** | `+0.026` |
| **Global D1 Donchian(20) CTA (`17`)** | `BTCUSD` | `1.35` / `+13.2R` / `7.4R` | `1.33` / `+12.5R` (**99%**) | `5/6` | **PASS** | `11/16 (69%)` | `~0.00` |

---

## 4. Synchronous Multi-Asset Portfolio & 10,000-Path MC Sizing (`results/p8_portfolio_build.txt`, `charts/p8_multiasset_corr_heatmap.png`, `charts/p8_portfolio_master.png`)

| Portfolio | Cap | 1x NetR (/yr) | 1x PF / DD / Calmar | 2x NetR / PF / Calmar | MaxStag | CLM | 0WinM | PosM% | Roll60% | MC p99 DD | Prop 10% Risk | Personal Risk |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| `P0_XAU_Trio_Solo` | 3.0R | `+227.4R` (`+37.9`) | `1.78` / `11.3R` / `3.37` | `+165R` / `1.53` / `1.65` | `187d` | 2 | 0 | `69.4%` | `79.6%` | `28.4R` | `0.35%` | `0.88%` |
| `P1_XAU_Trio+IronV3` | 4.0R | `+388.8R` (`+64.8`) | `1.71` / `14.4R` / `4.51` | `+297R` / `1.51` / `2.59` | `148d` | 2 | 0 | `72.2%` | `82.1%` | `39.2R` | `0.25%` | `0.63%` |
| `P2_XAU+USIdx_MR` | 5.0R | `+422.0R` (`+70.3`) | `1.73` / `17.5R` / `4.02` | `+329R` / `1.53` / `2.95` | `142d` | **1** | 0 | **`79.2%`** | `84.9%` | — | — | — |
| **`P4_Prop_Core_Cap6`** | **6.0R** | **`+467.3R` (`+77.9`)** | **`1.55` / `16.8R` / `4.63`** | **`+361R` / `1.40` / `2.64`** | **`106d`** | **2** | **0** | **`75.0%`** | **`86.3%`** | **`48.0R`** | **`0.21%`** | **`0.52%`** |

- **XAUUSD Pain-Window Carry (`P4_Prop_Core_Cap6` vs `XAU Trio Solo`):** `2022-Q4` flipped `-1.50R → +3.91R`, `2024-Q3` flipped `-0.12R → +18.55R`, `2025-Q1` flipped `0.00R → +8.28R`, `2023-Q2` `+0.52R → +3.81R`, `2026 Jul–Oct` `+18.69R → +21.17R`!
- **2024–2026 Monthly Consistency (`P4_Prop_Core_Cap6`):** `11/12` positive months in 2024, `11/12` in 2025, `10/12` in 2026 (`0` Zero-Win months across all 72 months!).

---

## 5. Quantum Neon v1.20 Build, Subagent Audit & MT5 `Model=4` Verification (`results/p8_mt5_verify*.txt`)
- **Build:** `python ea/QuantumNeon/build.py` → **`Quantum Neon v1.20.ex5` (`errors=0, warnings=0`)**.
- **Presets:** `python research/lab/phase8/scripts/v120_build_audit_presets.py` → **`29/29` UTF-16LE presets PASS**.
- **Independent Read-Only Subagent Diff Audit (`MQL5 v1.20 Release Auditor`):** **0 CRITICAL**, 2 MEDIUM caught & fixed (`MA_D1_RETRY_SEC = 7200` to cover CME 1h daily break on Vantage; `curTryT <= 0` guard in `DailyVol.mqh`), 0 magic collisions across `+0..+95`, 100% zero-lookahead & non-regression PASS.
- **MT5 Strategy Tester CLI (`Model=4` Real Ticks, `2026.01.02 → 2026.12.24`, `$10,000`, Risk `1.0%`):**
  - `XAUUSD+ Flagship Trio (0)` `100ms`: `+$16,697 (+166.97%)`, `PF 3.36`, `WR 90.25%`, `EqDD 6.00%`, `RF 10.53`, `LR 0.99`, `0 CritErrors` | `Random`: `+$17,825 (+178.25%)`, `PF 2.60`, `EqDD 9.44%`, `0 CritErrors` (**100% non-regression**).
  - `XAUUSD+ UBS-ATR Active (6)` `100ms`: `+$5,942 (+59.42%)`, `PF 2.20`, `504` trades (`min=27/mo`), `EqDD 5.00%`, `0 CritErrors` (**`DailyVol.mqh` verified**).
  - `XAUUSD+ Iron Stops v2 (13)` `100ms`: `+$4,211 (+42.11%)`, `PF 1.70`, `EqDD 10.94%`, `LR 0.88`, `0/0` errors.
  - `XAUUSD+ Iron Stops v3 (14)` `100ms`: `+$2,432 (+24.32%)`, `PF 1.51`, **`EqDD 7.95%` (-27% vs v2)**, **`LR 0.92` (smoother than v2 0.88)**, `0/0` errors | `Random`: `+$2,168 (+21.68%)`, `PF 1.45` (`96%` retention), `EqDD 8.11%`, `0/0` errors.
  - `BTCUSD Crypto H4 Donchian CTA (16)` (80.2M real ticks, 100% quality): `100ms` **`+$528 (+5.28%)`, `PF 1.25`, `WR 48.89%`, `45` trades, `MaxCL 4`, `0/0` errors** | `Random` **`+$515 (+5.15%)`, `PF 1.24` (`99.2%` retention!)**, `0/0` errors.
  - `BTCUSD Global D1 Donchian CTA (17)` (80.2M real ticks, 100% quality): `100ms` **`+$834 (+8.34%)`, `PF 2.66`, `EqDD 3.83%`, `MaxCL 3`, `0/0` errors**.
  - `NAS100 US Index D1 RSI(2) MR (15)` (74.8M real ticks, 98% quality, after `MA_D1_RETRY_SEC=7200` fix): `100ms` `-$19 (-0.19%)`, `PF 0.95`, `12` trades, `EqDD 2.35%`, `0/0` errors (consistent with Python 2026 flat `+1R` vs `+8.2R` 6-yr total).
  - `NAS100 Global D1 Donchian CTA (17)` (74.8M real ticks, 98% quality): `100ms` `-$343 (-3.43%)`, `PF 0.58`, `11` trades, `EqDD 6.82%`, `0/0` errors (consistent with Python 2026 `-0R` vs `+11.8R` 6-yr total).

---

## Addendum — Super Combo (`Flagship Penta`, Enum 1) & Consolidated `Iron Stops` (Enum 13)
- **Channel Overlap Audit (`p8_super_combo_matrix.py`):** `HW_1500` overlaps `ComboSafe Clean` on `96.5%` (361/374) of trades; its 13 unique trades lose `-4.0R` Base / `-4.5R` Stress 2.0x -> dropped. `HW_500` adds `409` unique 5-day breakouts (`+19.5R`, PF `1.35` Base / `+10.6R`, PF `1.18` Stress 2.0x) -> integrated in `BL_SetupSuperCore()` (`magic +13`, `dedupPrice=true, allowSmoothHalve=false, allowDeOverlap=false`).
- **Winner (`A3s_Penta_Str_Ded` = `SuperCore + Reaper + Titan + UBS-ATR Strict`):** Outperforms `Penta Active` across Base 1.0x (`+639.0R`, PF `1.91`, Calmar `3.83`, `12/12` 2026 months green, `Dec26 +5.0R`) and Stress 2.0x (`+463.9R`, PF `1.61`, DD `34.9R`, Calmar `2.22`, `6/6` positive years at all Caps `3/5/8/0`, `MinN=33/mo`).
- **MT5 `Model=4` Verification (`p8_mt5_super_combo.py`, `XAUUSD+`, `2026`, `$10k`, Risk `1.0%`):**
  - `Flagship Trio (0, Cap 3R)`: `100ms` `+$16,697 (+167.0%), PF 3.36, EqDD 6.00%, 0 Crit` (100% non-regression).
  - `Flagship Penta (1, Cap OFF)`: `100ms` **`+$45,242 (+452.4%), PF 2.72, WR 88.19%, EqDD 9.60%, MaxCL 5, 0 Crit / 3 Warn / 0 MarginCap`** | `Random` **`+$39,339 (+393.4%), PF 2.29, WR 85.43%, EqDD 9.41%, MaxCL 7, 0 Crit / 0 MarginCap`**.
  - `Flagship Penta (1, Cap 3R)`: `100ms` `+$25,406 (+254.1%), PF 2.68, EqDD 8.81%, Dec26 +$363` | `Random` `+$32,448 (+324.5%), PF 2.28, EqDD 9.96%, Dec26 +$1,478`.
  - `Iron Stops (13, single Phase 8 v3)`: `100ms` `+$2,432 (+24.3%), PF 1.51, EqDD 7.95%, 0/0 Crit/Warn` (100% parity).
- **Subagent Diff Audit (`MQL5 SuperCombo Diff Auditor`):** `0 CRITICAL, 0 MEDIUM, 6/6 PASS`; 2 LOW items fixed (`allowDeOverlap=false` for `HW_500`, `MultiAssetEngine.mqh` comment enum `14..16`), recompiled `0/0`, `29/29` presets PASS.
