# Phase 10 — "No-Regrets" Final Closure Audit (`PHASE10_LOG.md`)

**Date:** 2026-12-30  
**Git Baseline:** `Quantum Neon v1.24` (`290d672`, clean working tree — ZERO tracked EA/Web/Doc files altered)  
**Datasets:**
- **Python Tick-Exact Lab:** Exness Real Ticks `2021-01 → 2026-12` (72 months; `XAUUSD`, `ETHUSD`, `BTCUSD`, `USTEC`, `XAGUSD`), strict chronological split **IS `2021–2024` (4 yrs)** → **Blind OOS `2025–2026` (2 yrs)**, Base `1.0x` & Stress `2.0x` cost models.
- **MT5 Strategy Tester CLI:** VantageMarkets-Live 19 (`Model=4` Every tick based on real ticks, `2026.01.02 → 2026.12.24`, `M15`, `XAUUSD+`, `NAS100`, `BTCUSD`, plus symbol probes for `ETHUSD` & `XAGUSD`).

**Final Verdict:** **NO-REGRETS CLOSURE AT `QUANTUM NEON v1.24` (`Apex Hybrid [Enum 8]` RETAINS THE CROWN).** Across Drills 1–4, every XAUUSD alternative tested at comparable risk/return (`H1`, `H2`, `H2b`, `H2c`, and `H3 w=0.50` with Drill 1's `TitanH1_FR`) failed to beat `v1.24 Apex Hybrid (8)` on 6-year Stress `2.0x` Calmar (`3.31`), drawdown (`35.9R`), losing streak (`CL 8`), and MT5 2026 Fixed `0.10` efficiency (`PF 3.13`) *(note: `H3 w=0.25` nudged S2x Calmar to `3.35` only by sacrificing `-78.7R` NetR while adding `98.2%` redundant entry overlap with Flagship Titan H1)*. No EA code was forced or overfitted into a `v1.25`.

![Phase 10 Drills 1 & 2 Shootout](charts/p10_drill1_drill2_shootout.png)

---

## 1. Drill 1 — 100% Forensic Audit of `GoldBeaverStrategy.mqh` Under Convex High-R:R Exits

Source audited: `ea/Gold Beaver 5.58 HandMapped/GoldBeaverStrategy.mqh` (5,245 lines, 6 independent sub-engines, 39 modes) via [p10_drill1_beaver_forensic.py](scripts/p10_drill1_beaver_forensic.py) and [p10_drill1_gate_finish.py](scripts/p10_drill1_gate_finish.py) (raw output: [p10_drill1_beaver_forensic.txt](results/p10_drill1_beaver_forensic.txt)).

### 1.1 Complete 6-Engine / 39-Mode Coverage Ledger

| # | Gold Beaver Engine | Modes | Prior Audits (Phase 6 & Phase 9) | Phase 10 Untested Branches Audited (124 Variants) |
|---:|---|---|---|---|
| 1 | **Core Channel** | 0, 1, 4, 5, 11, 13, 14, 15, 21, 24, 27 (+19, 25, 26) | Ph6 High-WR → `ComboSafe Clean`, `HiWR v2`; Ph9 Convex → `S1_Core750` | Mode 11 Even-H1 (`lb=300`), `F90SignalM15`/`F90SignalH4`-gated (`lb=500/750/1500`), Mode 19 Long-Only (`lb=3000`, tight SL) |
| 2 | **Combo Reaper** | 28, 29, 30 (7 groups `G1..G7`) | Ph6 High-WR → `Reaper Safe (G2/3/4/7)`; Ph9 Convex → B0 `G2/3/4` failed 2022 | Added omitted **Grp 7**, stripped giant `$61–$101` SL from `G1/G5/G6` → `0.30%` Tight-SL, plus M15 Adverse-Bar Cut (`E5`) + Convex TP |
| 3 | **Titan (H1 + D1)** | 36, 38 (`+54` H1, `+53` D1) | Ph6 High-WR → `Titan H1` (`TP 0.33%`); Ph9 Convex → bare D1 PDH/PDL rejected | **Titan H1 (24/26 strict pivot + front-run `0.99948/1.00061`) Convex**; **Titan D1 + True 64s Tick Momentum (`5s` & `30s`)** Convex |
| 4 | **UBS** | 31, 32, 38 (3 groups H1/M30) | Ph6 High-WR → `UBS-ATR Strict` & `Active` | 3-group H1/M30 unbroken pivot + `gap ≥ 0.50×ATR_D1` under Convex `E1..E3` (`All-Regime` & `Hard250`) |
| 5 | **G-Host** | 33 (8 slots H1 strict swing) | Ph9 Convex → resurrected into `S3_GHostH1 (24/12, E2_BE12_TP10)` | Complete (`S3` already in `v1.24`; audited multi-asset in Drill 3) |
| 6 | **Hoggy** | 37, 38 (10 slots H1 front-run) | Ph6 High-WR → Hoggy ATR scalp rejected (`S2x DD 74R`) | 9/10-slot H1 front-run stripped of scalp trail → Tight-SL (`0.25%` & `0.25×ATR_D1`) Convex `E1..E3` |

### 1.2 Strict IS (`2021–2024`) Gate Results & Full Convex Robustness Gate (`16/124` IS Pass → `2` Symmetric Full-Gate Survivors)

IS Gate: `is_n ≥ 80`, `IS Stress 2.0x PF ≥ 1.20`, `IS Stress 2.0x NetR > +20.0`, `IS Base PosY ≥ 3/4`.

| Candidate | Direction | IS S2x Net (PF) | OOS 1x Net (PF) | Full 6Y S2x Net / PF / DD / Cal (`PosY`) | `100ms` PF Ret | Lookahead (`TRUNC/CORR`) | 4×4 2D Plateau (S2x) | Daily `ρ` vs Penta / `S1..S6` | Verdict |
|---|---|---:|---:|---|---:|---|---|---|----|
| **`TitanH1_FR_sl0.25_E1_TP8`** | **Long+Short** | **+108.6 (1.46)** | **+106.8 (1.98)** | **+203.1R / 1.58 / 25.0R / 1.36 (`6/6`)** | **96.8%** | **PASS / PASS** | **16/16 (100%)** | `+0.24` / `0.17..0.26` | **Standalone Gem** *(98.2% entry overlap w/ Flagship Titan H1 → hurts H3 Calmar)* |
| **`TitanH1_FR_sl0.25_E2_BE12_TP10`** | **Long+Short** | **+82.9 (1.60)** | **+109.6 (2.92)** | **+178.1R / 1.90 / 21.7R / 1.37 (`6/6`)** | **95.6%** | **PASS / PASS** | **16/16 (100%)** | `+0.30` / `0.16..0.45` | **Standalone Gem** *(CL=8, 6/6 yrs strong, same 98.2% overlap w/ Penta)* |
| `Core_M19Long_lb3000_sl0.30_E1_TP8` | Long-Only | +101.7 (1.96) | +167.4 (3.15) | +256.9R / 2.37 / 16.5R / 2.60 (`6/6`) | 98.8% | PASS / PASS | 16/16 (100%) | `+0.21` / `0.21..0.48` | **Flagged: Secular Bull-Drift Bias** (Long-only on Gold 2021–2026) |
| `Reaper_All7_Tight030_E2_BE08_TP8` | Long+Short | +109.8 (1.22) | +376.8 (3.34) | +473.7R / 1.71 / 51.9R / 1.52 (`5/6`) | — | — | — | — | Rejected (fails `6/6` S2x, 2022 drawdown `DD 51.9R`) |
| `TitanD1_Mom64` (all 8 variants) | Long+Short | `-85.9..-183.9` | `+57..+176` | `-103.0..+68.1R` (`1/6..4/6`) | — | — | — | — | **REJECTED on IS** (0/8 pass IS; 64s tick momentum cannot rescue PDH/PDL) |
| `UBSATR_Convex` (all 16 variants) | Long+Short | `-220.9..+19.2` | `-37.5..+188.4` | `-142.0..+102.5R` (`1/6..5/6`) | — | — | — | — | **REJECTED on IS** (0/16 pass IS Gate `IS2x > +20R & PF ≥ 1.20`) |
| `Hoggy_Convex` (all 8 variants) | Long+Short | `-225.4..+140.3` | `+197.0..+435.6` | `+201.6..+504.8R` (`2/6..5/6`) | — | — | — | — | **REJECTED** (worst `DD 340.5R`; best fails `6/6` S2x & IS PF `< 1.20` on 7/8) |
| `Core_EvenH1_lb300` (all 8) | Long+Short | `-111.0..+40.2` | `+91.9..+224.2` | `-31.0..+229.6R` (`2/6..3/6`) | — | — | — | — | **REJECTED on IS** (weak 2021–2024 consistency `≤3/6` yrs) |

---

## 2. Drill 2 — `Apex Hybrid` Architecture Anatomy, Overlap & 10,000× Monte Carlo DD

Script: [p10_drill2_apex_anatomy.py](scripts/p10_drill2_apex_anatomy.py) (raw output: [p10_drill2_apex_anatomy.txt](results/p10_drill2_apex_anatomy.txt)).  
Exact `v1.24` parity confirmed: `H0 (Flagship Penta + 0.50× Sniper Trio)` = Base `+930.5R (DD 31.8R, Cal 4.88, Stag 130d, 6/6)`, Stress `2.0x` `+712.3R (DD 35.9R, Cal 3.31, Stag 276d, 6/6)`.

### 2.1 Pairwise Correlation & Entry-Level Overlap vs `Flagship Penta`

| Sniper Component | Daily `ρ` vs Penta | Monthly `ρ` vs Penta | ±15m Same-Dir Overlap | ±60m Same-Dir Overlap | Open Same-Dir Overlap | Opposite-Dir Conflict |
|---|---:|---:|---:|---:|---:|---:|
| `S1_Core750` | `+0.36` | `+0.56` | **62.4%** | 64.4% | 79.4% | 0.4% |
| `S3_GHostH1` | `+0.31` | `+0.52` | **76.0%** | 77.1% | 75.7% | 3.3% |
| `S4_TrendPB` | `+0.24` | `+0.35` | **1.3%** | 4.7% | 20.6% | 2.9% |
| `S5_Range15` | `+0.27` | `+0.34` | 10.7% | 18.0% | 27.7% | 2.0% |
| `S6_LimEMA20` | `+0.24` | `+0.25` | **0.5%** | 3.8% | 18.1% | 2.0% |
| `D1_TitanH1_FR` *(Drill 1)* | `+0.30` | `+0.47` | **98.2%** | **99.2%** | 51.6% | 2.8% |

### 2.2 Architecture × Coarse Weight Plateau (`Cap = OFF`, Strict IS → Blind OOS & 10,000× MC DD)

| Architecture | `w` | IS S2x Net (Cal) | OOS S2x Net (Cal) | 6Y Base Net / DD / Cal | 6Y S2x Net / PF / DD / Cal / Stag (`PosY`) | MC Blk5 p50 / **p95 DD** (S2x) | MC Blk5 `Cal p50 / p05` (S2x) |
|---|---:|---:|---:|---|---|---:|---:|
| **`H0_Bench_Trio` (`v1.24` Default)** | **0.50** | +250.9 (1.50) | +461.4 (6.82) | **+930.5R / 31.8R / 4.88** | **+712.3R / 1.50 / 35.9R / 3.31 / 276d (`6/6`)** | 44.7R / **73.1R** | **2.65 / 1.24** |
| `H0_Bench_Trio` (neighbor) | 0.25 | +204.8 (1.48) | +378.0 (6.94) | +775.0R / 25.5R / 5.06 | +582.8R / 1.55 / 34.2R / 2.84 / 329d (`6/6`) | — | — |
| `H0_Bench_Trio` (neighbor) | 0.75 | +297.0 (1.37) | +544.8 (6.73) | +1086.1R / 38.2R / 4.74 | +841.8R / 1.47 / 48.1R / 2.92 / 178d (`6/6`) | — | — |
| `H1_Ortho_NonGB` (`S4+S5+S6`) | 0.25 | +241.0 (1.57) | +423.8 (6.16) | +867.4R / 32.2R / 4.49 | +664.8R / 1.48 / 40.1R / 2.76 / 303d (`6/6`) | 40.2R / 64.5R | 2.72 / 1.35 |
| `H1_Ortho_NonGB` (`S4+S5+S6`) | 0.50 | +323.3 (1.35) | +553.0 (5.72) | +1115.3R / 53.7R / 3.46 | +876.3R / 1.43 / **62.9R** / 2.32 / 331d (`6/6`) | 62.2R / **101.9R** | 2.32 / 1.08 |
| `H2_Full_Penta` (`S1..S6`) | 0.25 | +268.1 (1.45) | +481.8 (6.60) | +968.8R / 36.7R / 4.41 | +749.9R / 1.48 / **45.2R** / 2.77 / 252d (`6/6`) | 44.0R / 71.0R | 2.80 / 1.38 |
| `H2_Full_Penta` (`S1..S6`) | 0.50 | +377.4 (1.25) | +669.0 (6.37) | +1318.1R / **62.7R** / 3.50 | +1046.4R / 1.43 / **73.1R** / 2.38 / 230d (`6/6`) | 70.5R / **114.6R** | 2.44 / 1.14 |
| `H2b_NoS1` (`S3+S4+S5+S6`) | 0.25 | +257.7 (1.52) | +446.7 (6.27) | +915.3R / 35.3R / 4.32 | +704.3R / 1.48 / 43.5R / 2.70 / 266d (`6/6`) | 41.7R / 67.6R | 2.79 / 1.37 |
| `H2c_S4S6` (`S4+S6`) | 0.25 | +222.0 (1.62) | +398.4 (6.53) | +813.2R / 28.3R / 4.79 | +620.4R / 1.52 / 35.9R / 2.88 / 303d (`6/6`) | 35.9R / **57.9R** | 2.85 / 1.43 |
| `H3_Apex_D1` (`Apex + TitanH1_FR`) | 0.50 | +305.3 (1.81) | +508.6 (6.68) | +1044.7R / 35.3R / 4.93 | +813.9R / 1.51 / 42.1R / 3.22 / 188d (`6/6`) | 48.3R / 77.6R | 2.76 / 1.35 |

*(Cap `6.0R` degraded EVERY architecture across 2021–2026: e.g. `H0 w=0.50` S2x Calmar drops `3.31 → 1.33`, `H2 w=0.25` drops `2.77 → 1.82`.)*

**Why `S4` & `S6` Were Rightly Omitted from `Apex Hybrid (8)`:** Although `S4` (`1.3%`) and `S6` (`0.5%`) have near-zero entry overlap with `Flagship Penta`, they are pure `1:8` low-WR (`15–17%`, `MaxCL 44–47`) engines with **zero BE protection**. At `w=0.50`, adding them doubles historical & MC tail drawdowns (`35.9R → 62.9–73.1R`, Blk5 p95 `73.1R → 101.9–114.6R`). At `w=0.25`, `H0 (v1.24)` STILL holds the highest 6-year Stress `2.0x` Calmar (`3.31` vs `2.70–2.88`) and sits cleanly at the center of its own weight plateau (`2.84 / 3.31 / 2.92 / 2.56`).

---

## 3. Drill 3 — Multi-Asset Sniper "Side Mine" (`ETHUSD / BTCUSD / USTEC / XAGUSD`) & MT5 Audit

Script: [p10_drill3_multiasset_sniper.py](scripts/p10_drill3_multiasset_sniper.py) (raw output: [p10_drill3_multiasset_sniper.txt](results/p10_drill3_multiasset_sniper.txt)).

![Phase 10 Drills 3 & 4 Multi-Asset & MT5 Combat Defense](charts/p10_drill3_drill4_combat.png)

### 3.1 Python 6-Year Exness Real Ticks (`2021–2026`, `% Price` vs `ATR_D1` Scaling)

| Market & Engine | n | Base Net / DD / Cal (`PosY`) | Stress 2.0x Net / PF (`PosY`, `IS2x`) | `ρ` vs XAU Apex (D/M) | Robustness Audit |
|---|---:|---|---|---:|---|
| **`ETHUSD_S3_ATR`** *(0.25×ATR_D1)* | 992 | **+378.6R / 25.0R / 2.52 (`6/6`)** | **+311.2R / 1.52 (`6/6`, IS `+300`)** | **`+0.03 / +0.05`** | **Lookahead PASS, 16/16 (100%) 2D Plateau** |
| `ETHUSD_S3_PCT` *(0.30% price)* | 1012 | +265.1R / 53.5R / 0.83 (`5/6`) | +122.8R / 1.19 (`4/6`, IS `+100`) | `+0.02 / +0.13` | 3× lower Calmar than `ATR_D1` |
| `ETHUSD_Trio_ATR` | 3465 | +384.2R / 56.6R / 1.13 (`6/6`) | +167.9R / 1.08 (`5/6`, IS `+164`) | `+0.03 / +0.04` | Diluted by `S5_RB15` (`-171.4R` S2x) |
| `USTEC_S3_ATR` | 655 | +104.5R / 38.1R / 0.46 (`5/6`) | +57.6R / 1.16 (`5/6`, IS `+49`) | `-0.01 / -0.13` | Positive 5/6, modest Calmar |
| `USTEC_Trio_PCT` | 3011 | +351.8R / 92.3R / 0.64 (`5/6`) | +161.7R / 1.09 (`4/6`, IS `+94`) | `+0.06 / -0.11` | Strong OOS 2026 (`+103R`) |
| `BTCUSD_S3_ATR` | 1011 | +96.6R / 62.1R / 0.26 (`3/6`) | +25.4R / 1.04 (`3/6`, IS `+55`) | `+0.00 / +0.03` | Weak OOS 2025–2026 |
| `XAGUSD` (all engines) | — | Negative IS across all 8 single engines | `-228.9R..+28.5R` (`1/6..3/6`) | `+0.04..+0.16` / `+0.17..+0.49` | **REJECTED on IS** |

### 3.2 Synchronous 2-Chart Portfolio Lift (`XAUUSD Apex + ETHUSD_S3_ATR`, Cap = OFF)

| Portfolio | Base Net / Cal / Stag | Stress 2.0x Net / DD / Cal / Stag | MC Blk5 p95 DD (S2x) | MC Blk5 `Cal p50` (S2x) |
|---|---|---|---|---:|
| Solo `XAUUSD Apex H0` (`v1.24`) | +930.5R / 4.88 / 130d | +712.3R / 35.9R / 3.31 / 276d | 73.1R | 2.65 |
| `XAU Apex + 0.25× ETHUSD_S3_ATR` | +1025.2R / 5.15 / 127d | +790.1R / **35.4R** / **3.72** / **187d** | **68.9R** | **3.01** |
| **`XAU Apex + 0.50× ETHUSD_S3_ATR`** | **+1119.8R / 5.39 / 99d** | **+867.9R / 38.9R / 3.71 / 187d** | **70.5R** | **3.20** |

### 3.3 MT5 VantageMarkets-Live 19 Multi-Asset Real-Tick Verification (`Model=4`, `2026`, `v1.24.ex5`)

- **Symbol Availability & Root-Cause Diagnosis:**
  - `ETHUSD` **DOES exist with 100% real ticks on Vantage** (`9,456,808` real ticks in Nov 2026 probe), but `v1.24` placed `0` trades because `SniperConvexEngine.mqh:36` hardcodes `#define SC_SPREAD_MAX_PCT 0.0006` (`0.06%` ≈ `$1.50` on ETHUSD), blocking Vantage's wider Crypto spread even when `InpMaxSpreadPoints=0`.
  - `NAS100` & `BTCUSD` work out-of-the-box in `v1.24`:

| MT5 Run (`v1.24.ex5`) | Symbol | Enum | Risk% | Delay | Trades | WR% | R:R | PF | Net USD (%) | EqDD% | Calmar | Crit |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **`p10_nas_trio_r10_d100`** | **`NAS100`** | **7 (Trio)** | **1.0%** | **100 ms** | **329** | **49.9%** | **1.56×** | **1.55** | **`+$10,447.54 (+104.5%)`** | **22.13%** | **3.83** | **0** |
| **`p10_nas_trio_r10_drnd`** | **`NAS100`** | **7 (Trio)** | **1.0%** | **Random** | **331** | **49.2%** | **1.57×** | **1.52** | **`+$10,096.16 (+101.0%)`** | **24.57%** | **3.71** | **0** |
| `p10_nas_penta_r05_d100` | `NAS100` | 6 (Penta) | 0.5% | 100 ms | 700 | 28.7% | 2.52× | 1.01 | `+$304.78 (+3.0%)` | 35.19% | 0.09 | 0 |
| `p10_btc_trio_r05_d100` | `BTCUSD` | 7 (Trio) | 0.5% | 100 ms | 348 | 52.9% | 1.01× | 1.13 | `+$1,296.14 (+13.0%)` | 23.53% | 0.55 | 0 |
| `p10_btc_trio_r10_d100` | `BTCUSD` | 7 (Trio) | 1.0% | 100 ms | 348 | 52.9% | 0.97× | 1.09 | `+$2,191.41 (+21.9%)` | 42.30% | 0.52 | 0 |
| `p10_btc_trio_r10_drnd` | `BTCUSD` | 7 (Trio) | 1.0% | Random | 348 | 52.3% | 0.99× | 1.09 | `+$2,054.67 (+20.6%)` | 42.55% | 0.48 | 0 |
| `p10_btc_penta_r10_d100` | `BTCUSD` | 6 (Penta) | 1.0% | 100 ms | 775 | 29.7% | 2.29× | 0.97 | `-$2,523.41 (-25.2%)` | 82.04% | -0.31 | 0 |

---

## 4. Drill 4 — Final Combat Defense Audit (MT5 `Model=4` Real Ticks 2026: `$1k`, `FTMO $10k`, Black Friday & `H2 w=0.25`)

Script: [p10_drill4_ftmo_and_mt5.py](scripts/p10_drill4_ftmo_and_mt5.py) (raw outputs: [p10_drill4_mt5_results.txt](results/p10_drill4_mt5_results.txt), [p10_drill4_mt5_results.jsonl](results/p10_drill4_mt5_results.jsonl)).

### 4.1 `$1,000 Standard` & `FTMO $10,000` Combat Defense (`v1.24.ex5` Baseline vs Holiday Patch Prototype)

| Case | Deposit | Delay | Trades | WR% | PF | Net USD (%) | MaxPeak EqDD% | Worst DailyDD% | `0.01`% | `Wknd` | Crit | Notes |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| `v1.24 Apex (8) @ 1.0%` | $1,000 | 100 ms | 1167 | 81.9% | 2.38 | `+$10,223.65 (+1022.4%)` | 25.14% | 7.46% | 43.1% | 12 | 0 | Personal (`Wknd=OFF`) |
| `v1.24 Apex (8) @ 0.5%` | $1,000 | 100 ms | 1167 | 81.9% | 2.81 | `+$6,745.12 (+674.5%)` | 25.14% | 7.46% | 96.2% | 12 | 0 | Clamped to `0.01` lot |
| `v1.24 Penta (0) @ 1.0%` | $1,000 | 100 ms | 948 | 88.2% | 2.91 | `+$6,745.92 (+674.6%)` | **16.45%** | 4.72% | 63.1% | 7 | 0 | Lower Peak DD on `$1k` |
| **`v1.24 FTMO Penta (0) @ 0.30%`** | $10,000 | 100 ms | 737 | 88.5% | **2.96** | **`+$3,704.69 (+37.0%)`** | **2.55%** | **1.04%** | 91.5% | **`0`** | **0** | **FTMO Native `Wknd=0`!** |
| `v1.24 FTMO Apex (8) @ 0.25%` | $10,000 | 100 ms | 913 | 81.9% | 2.53 | `+$4,558.29 (+45.6%)` | 3.15% | 1.38% | 96.9% | `1` | 0 | **Black Friday `2026-11-27`** (`QN\|SCH_S3_B`) |
| `v1.24 FTMO Apex (8) @ 0.25%` | $10,000 | Random | 1020 | 77.5% | 2.42 | `+$5,751.56 (+57.5%)` | 3.55% | 1.65% | 95.2% | `1` | 0 | Black Friday `2026-11-27` |
| `v1.24 FTMO Trio (7) @ 0.25%` | $10,000 | 100 ms | 235 | 56.6% | 1.68 | `+$1,465.15 (+14.7%)` | 4.90% | 1.27% | 48.9% | `1` | 0 | Black Friday `2026-11-27` (`QN\|SC_S3_B`) |
| *Proto `H0_holidayfix` FTMO Apex* | $10,000 | 100 ms | 911 | 81.9% | 2.53 | `+$4,558.77 (+45.6%)` | 3.15% | 1.38% | 96.9% | **`0`** | 0 | **Verified `Wknd: 1 → 0`** |
| *Proto `H0_holidayfix` FTMO Apex* | $10,000 | Random | 1019 | 77.0% | 2.34 | `+$5,533.54 (+55.3%)` | 3.89% | 1.67% | 95.6% | **`0`** | 0 | **Verified `Wknd: 1 → 0`** |
| *Proto `H0_holidayfix` FTMO Trio* | $10,000 | 100 ms | 235 | 56.6% | 1.71 | `+$1,533.37 (+15.3%)` | 4.90% | 1.27% | 48.9% | **`0`** | 0 | **Verified `Wknd: 1 → 0`** (`+$68`) |

### 4.2 Apples-to-Apples MT5 Shootout: `H0 (v1.24 Apex Hybrid)` vs Disposable Prototype `H2 (Penta + 0.25× Sniper Penta)`

| Mode (`Cap = OFF`, `$10,000`) | `H0 (v1.24)` Net (%) | `H0` PF / PeakDD / Cal / CL | `H2 (w=0.25)` Net (%) | `H2` PF / PeakDD / Cal / CL | Winner |
|---|---:|---|---:|---|---|
| Fixed `0.10` (`100 ms`) | `+$61,064 (+610.6%)` | **3.13** / 19.89% / 30.70 / **CL 8** | `+$61,667 (+616.7%)` | 2.97 / 19.45% / 31.71 / **CL 22** | **Tie on Net (+1%), `H0` wins PF & CL (2.75× shorter)** |
| Fixed `0.10` (`Random`) | `+$58,425 (+584.2%)` | **2.74** / 22.93% / 25.48 / **CL 8** | `+$58,960 (+589.6%)` | 2.66 / 22.12% / 26.65 / **CL 22** | **`H0` wins PF & CL** |
| Risk `1.0%` (`100 ms`) | `+$70,540 (+705.4%)` | **2.26** / **11.87%** / 59.43 / **CL 8** | `+$83,941 (+839.4%)` | 2.06 / 13.16% / 63.78 / **CL 22** | `H2` +19% 2026 bull compounding, **worse DD/PF/CL & 6Y S2x Cal (`2.77` vs `3.31`)** |
| Risk `1.0%` (`Random`) | `+$59,020 (+590.2%)` | **2.02** / **11.84%** / 49.85 / **CL 8** | `+$74,371 (+743.7%)` | 1.92 / 14.67% / 50.70 / **CL 22** | Same: **higher peak DD & CL 22** |
| `FTMO $10k @ 0.25%` (`100 ms`) | `+$4,559 (+45.6%)` | **2.53** / **3.15%** / **14.47** / **CL 10** (`Wknd 0`*) | `+$6,030 (+60.3%)` | 1.94 / **4.99%** / 12.08 / **CL 21** (`Wknd 1` Juneteenth) | **`H0` wins cleanly (lower DD, higher PF & Calmar)** |

*\*Note: `Wknd 0` reflects `Proto H0_holidayfix` (`+$4,558.77`, `Wknd=0`); unmodified `v1.24` scored `+$4,558.29` with `Wknd=1` on Black Friday `2026-11-27`.*

---

## 5. Final Conclusion

Phase 10 definitively closes the 2021–2026 historical research cycle with zero regrets:
1. **100% of `GoldBeaverStrategy.mqh` (5,245 lines, 6 engines, 39 modes)** has now been excavated under both High-WR and Convex High-R:R frameworks.
2. **`Apex Hybrid (Enum 8)` in `Quantum Neon v1.24`** sits at the true Pareto frontier of XAUUSD (`6Y S2x Calmar 3.31`, `DD 35.9R`, `6/6` positive years, MT5 `Fixed +$61.1k PF 3.13`, `Risk 1% +$70.5k EqDD 11.87%`, `CL 8`, `PF Ret 89%`).
3. Per strict anti-overfit discipline, **we do NOT force a `v1.25` EA change** — see [RESEARCH_CLOSURE_SUMMARY.md](RESEARCH_CLOSURE_SUMMARY.md) for the official Forward Test 2027 certification and deployment playbook.
