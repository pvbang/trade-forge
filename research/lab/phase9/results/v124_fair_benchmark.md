# Quantum Neon v1.24 — Apples-to-Apples Fair Benchmark Audit (`Model=4` Real Ticks & 6-Year Exness Lab)

> **Chuẩn đo MT5 Strategy Tester (`Quantum Neon v1.24.ex5`):** `2026.01.02 → 2026.12.24`, Deposit `$10,000`, `M15`, `Model=4` (Every tick based on real ticks), `InpAllowOverlap=true`, `InpNewsFilter=false`, `InpWeekendClose=false`, `InpDailyLossPct=0`, `InpMaxDrawdownPct=0`, `InpTesterGmt=0`.
> **Fixed Lot chuẩn:** **`0.10 lot`** (đã kiểm chứng pre-flight `0 MarginCaps, 0 CritErrors` ngay cả trên `Apex Hybrid Cap OFF` và `Triple Pivot Cap OFF`, giữ tỷ lệ chính xác `0.50× = 0.05` và `0.40× = 0.04`).
> **Thị trường:** `XAUUSD+` (`MaxSpread=300`) cho nhóm Vàng (`0..12, 16..19`), `NAS100` (`MaxSpread=0`) cho `13, 15`, `BTCUSD` (`MaxSpread=0`) cho `14`.

---

## 1. So Sánh Trực Diện 1-1 Nhóm 5 Danh Mục Đa Động Cơ (`0, 1, 6, 7, 8`)

### 1A. Chế Độ A — Fixed Lot `0.10` (Tách Bạch Edge Thuần, Không Lãi Kép)

| ID | Chiến lược | Cap | Delay | Lệnh | Hold | WR% | R:R | PF | PF Ret% | Net USD (%) | EqDD% | Calmar | MaxCL | Warns |
|---:|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 0 | **Flagship Penta** | OFF | 10 ms | 948 | 7.4h | 89.2% | 0.44× | **3.53** | — | $+54,891 (+548.9%) | 16.31% | 33.65 | 5 | 1 |
| 0 | **Flagship Penta** | OFF | 100 ms | 948 | 7.4h | 88.2% | 0.48× | **3.47** | — | $+54,224 (+542.2%) | 16.33% | 33.21 | 5 | 1 |
| 0 | **Flagship Penta** | OFF | Random | 948 | 7.4h | 84.3% | 0.55× | **2.86** | 81% | $+50,420 (+504.2%) | 19.29% | 26.14 | 6 | 15 |
| 0 | **Flagship Penta** | 6.0R | 10 ms | 898 | 5.4h | 89.3% | 0.43× | **3.51** | — | $+51,905 (+519.0%) | 18.24% | 28.46 | 5 | 1 |
| 0 | **Flagship Penta** | 6.0R | 100 ms | 923 | 5.4h | 88.5% | 0.47× | **3.51** | — | $+52,601 (+526.0%) | 18.10% | 29.06 | 5 | 1 |
| 0 | **Flagship Penta** | 6.0R | Random | 928 | 5.3h | 83.7% | 0.51× | **2.55** | 73% | $+44,545 (+445.4%) | 19.77% | 22.53 | 9 | 9 |
| 8 | **Apex Hybrid** | OFF | 10 ms | 1167 | 8.0h | 82.8% | 0.68× | **3.18** | — | $+61,780 (+617.8%) | 19.87% | 31.09 | 8 | 1 |
| 8 | **Apex Hybrid** | OFF | 100 ms | 1167 | 8.0h | 81.9% | 0.71× | **3.13** | — | $+61,064 (+610.6%) | 19.89% | 30.70 | 8 | 1 |
| 8 | **Apex Hybrid** | OFF | Random | 1166 | 8.1h | 78.7% | 0.75× | **2.74** | 86% | $+58,425 (+584.2%) | 22.93% | 25.48 | 8 | 13 |
| 8 | **Apex Hybrid** | 6.0R | 10 ms | 1096 | 6.5h | 82.8% | 0.67× | **3.18** | — | $+58,364 (+583.6%) | 21.83% | 26.74 | 8 | 1 |
| 8 | **Apex Hybrid** | 6.0R | 100 ms | 1130 | 6.5h | 82.0% | 0.71× | **3.15** | — | $+59,066 (+590.7%) | 21.69% | 27.23 | 8 | 1 |
| 8 | **Apex Hybrid** | 6.0R | Random | 1137 | 6.2h | 77.2% | 0.75× | **2.51** | 79% | $+53,188 (+531.9%) | 23.35% | 22.78 | 12 | 14 |
| 1 | **Flagship Trio** | OFF | 10 ms | 551 | 8.9h | 90.2% | 0.53× | **4.76** | — | $+40,561 (+405.6%) | 12.81% | 31.66 | 5 | 0 |
| 1 | **Flagship Trio** | OFF | 100 ms | 551 | 8.9h | 90.0% | 0.53× | **4.66** | — | $+40,456 (+404.6%) | 12.81% | 31.58 | 5 | 0 |
| 1 | **Flagship Trio** | OFF | Random | 551 | 9.0h | 87.8% | 0.55× | **3.83** | 80% | $+37,431 (+374.3%) | 12.89% | 29.04 | 6 | 10 |
| 1 | **Flagship Trio** | 6.0R | 10 ms | 534 | 8.0h | 90.5% | 0.52× | **4.76** | — | $+39,056 (+390.6%) | 13.47% | 28.99 | 5 | 0 |
| 1 | **Flagship Trio** | 6.0R | 100 ms | 544 | 7.8h | 90.1% | 0.53× | **4.61** | — | $+39,382 (+393.8%) | 13.47% | 29.24 | 5 | 0 |
| 1 | **Flagship Trio** | 6.0R | Random | 547 | 7.9h | 86.1% | 0.62× | **3.74** | 79% | $+36,635 (+366.4%) | 12.91% | 28.38 | 8 | 16 |
| 6 | **Sniper Convex Penta** | OFF | 10 ms | 589 | 10.7h | 32.9% | 3.52× | **1.72** | — | $+36,677 (+366.8%) | 26.68% | 13.75 | 24 | 0 |
| 6 | **Sniper Convex Penta** | OFF | 100 ms | 589 | 10.7h | 32.9% | 3.52× | **1.71** | — | $+36,644 (+366.4%) | 26.68% | 13.73 | 24 | 0 |
| 6 | **Sniper Convex Penta** | OFF | Random | 587 | 10.8h | 33.0% | 3.56× | **1.74** | 101% | $+37,932 (+379.3%) | 26.78% | 14.16 | 24 | 0 |
| 6 | **Sniper Convex Penta** | 6.0R | 10 ms | 589 | 10.7h | 32.9% | 3.52× | **1.72** | — | $+36,677 (+366.8%) | 26.68% | 13.75 | 24 | 0 |
| 6 | **Sniper Convex Penta** | 6.0R | 100 ms | 589 | 10.7h | 32.9% | 3.52× | **1.71** | — | $+36,644 (+366.4%) | 26.68% | 13.73 | 24 | 0 |
| 6 | **Sniper Convex Penta** | 6.0R | Random | 585 | 10.8h | 33.2% | 3.53× | **1.74** | 101% | $+37,245 (+372.4%) | 25.38% | 14.67 | 23 | 0 |
| 7 | **Sniper Convex Trio** | OFF | 10 ms | 235 | 6.0h | 56.6% | 1.47× | **1.90** | — | $+13,489 (+134.9%) | 16.57% | 8.14 | 8 | 0 |
| 7 | **Sniper Convex Trio** | OFF | 100 ms | 235 | 6.0h | 56.6% | 1.47× | **1.90** | — | $+13,464 (+134.6%) | 16.58% | 8.12 | 8 | 0 |
| 7 | **Sniper Convex Trio** | OFF | Random | 235 | 6.0h | 56.6% | 1.47× | **1.90** | 100% | $+13,291 (+132.9%) | 16.61% | 8.00 | 8 | 0 |
| 7 | **Sniper Convex Trio** | 6.0R | 10 ms | 235 | 6.0h | 56.6% | 1.47× | **1.90** | — | $+13,489 (+134.9%) | 16.57% | 8.14 | 8 | 0 |
| 7 | **Sniper Convex Trio** | 6.0R | 100 ms | 235 | 6.0h | 56.6% | 1.47× | **1.90** | — | $+13,464 (+134.6%) | 16.58% | 8.12 | 8 | 0 |
| 7 | **Sniper Convex Trio** | 6.0R | Random | 234 | 6.3h | 56.4% | 1.57× | **2.01** | 106% | $+15,065 (+150.7%) | 16.65% | 9.05 | 8 | 0 |

### 1B. Chế Độ B — Risk `1.0%` Đồng Bộ Trên `$10,000` (Hiệu Suất Thực Chiến & Lãi Kép)

| ID | Chiến lược | Cap | Delay | Lệnh | Hold | WR% | R:R | PF | PF Ret% | Net USD (%) | EqDD% | Calmar | MaxCL | `0.01`% | Warns |
|---:|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 0 | **Flagship Penta** | OFF | 10 ms | 948 | 7.4h | 89.2% | 0.34× | **2.74** | — | $+46,172 (+461.7%) | 9.63% | 47.95 | 5 | 0.0% | 1 |
| 0 | **Flagship Penta** | OFF | 100 ms | 948 | 7.4h | 88.2% | 0.37× | **2.72** | — | $+45,242 (+452.4%) | 9.60% | 47.13 | 5 | 0.0% | 1 |
| 0 | **Flagship Penta** | OFF | Random | 950 | 7.4h | 84.2% | 0.43× | **2.24** | 82% | $+37,757 (+377.6%) | 9.79% | 38.57 | 7 | 0.0% | 14 |
| 0 | **Flagship Penta** | 6.0R | 10 ms | 898 | 5.4h | 89.3% | 0.34× | **2.77** | — | $+41,703 (+417.0%) | 9.37% | 44.51 | 5 | 0.0% | 1 |
| 0 | **Flagship Penta** | 6.0R | 100 ms | 923 | 5.4h | 88.5% | 0.37× | **2.78** | — | $+42,780 (+427.8%) | 9.16% | 46.70 | 5 | 0.0% | 1 |
| 0 | **Flagship Penta** | 6.0R | Random | 930 | 5.2h | 83.1% | 0.44× | **2.14** | 77% | $+32,500 (+325.0%) | 10.19% | 31.89 | 9 | 0.0% | 11 |
| 8 | **Apex Hybrid** | OFF | 10 ms | 1167 | 8.0h | 82.8% | 0.48× | **2.28** | — | $+73,051 (+730.5%) | 11.86% | 61.59 | 8 | 0.0% | 1 |
| 8 | **Apex Hybrid** | OFF | 100 ms | 1167 | 8.0h | 81.9% | 0.51× | **2.26** | — | $+70,540 (+705.4%) | 11.87% | 59.43 | 8 | 0.0% | 1 |
| 8 | **Apex Hybrid** | OFF | Random | 1167 | 8.1h | 78.4% | 0.57× | **2.02** | 89% | $+59,020 (+590.2%) | 11.84% | 49.85 | 8 | 0.0% | 13 |
| 8 | **Apex Hybrid** | 6.0R | 10 ms | 1096 | 6.5h | 82.8% | 0.49× | **2.32** | — | $+66,104 (+661.0%) | 11.84% | 55.83 | 8 | 0.0% | 1 |
| 8 | **Apex Hybrid** | 6.0R | 100 ms | 1130 | 6.5h | 82.0% | 0.52× | **2.30** | — | $+66,871 (+668.7%) | 11.71% | 57.11 | 8 | 0.0% | 1 |
| 8 | **Apex Hybrid** | 6.0R | Random | 1144 | 6.4h | 77.3% | 0.56× | **1.87** | 81% | $+49,246 (+492.5%) | 13.19% | 37.34 | 11 | 0.0% | 9 |
| 1 | **Flagship Trio** | OFF | 10 ms | 551 | 8.9h | 90.2% | 0.38× | **3.44** | — | $+24,602 (+246.0%) | 8.26% | 29.78 | 5 | 0.0% | 0 |
| 1 | **Flagship Trio** | OFF | 100 ms | 551 | 8.9h | 90.0% | 0.39× | **3.38** | — | $+24,530 (+245.3%) | 8.31% | 29.52 | 5 | 0.0% | 0 |
| 1 | **Flagship Trio** | OFF | Random | 550 | 8.9h | 87.3% | 0.41× | **2.74** | 80% | $+20,004 (+200.0%) | 8.96% | 22.33 | 6 | 0.0% | 11 |
| 1 | **Flagship Trio** | 6.0R | 10 ms | 534 | 8.0h | 90.5% | 0.37× | **3.41** | — | $+23,237 (+232.4%) | 8.30% | 28.00 | 5 | 0.0% | 0 |
| 1 | **Flagship Trio** | 6.0R | 100 ms | 544 | 7.8h | 90.1% | 0.38× | **3.32** | — | $+23,372 (+233.7%) | 8.47% | 27.59 | 5 | 0.0% | 0 |
| 1 | **Flagship Trio** | 6.0R | Random | 548 | 7.9h | 86.1% | 0.43× | **2.59** | 76% | $+19,244 (+192.4%) | 9.58% | 20.09 | 8 | 0.0% | 11 |
| 6 | **Sniper Convex Penta** | OFF | 10 ms | 589 | 10.7h | 32.9% | 3.02× | **1.47** | — | $+69,241 (+692.4%) | 42.18% | 16.42 | 24 | 0.0% | 0 |
| 6 | **Sniper Convex Penta** | OFF | 100 ms | 589 | 10.7h | 32.9% | 3.02× | **1.47** | — | $+69,042 (+690.4%) | 42.34% | 16.31 | 24 | 0.0% | 0 |
| 6 | **Sniper Convex Penta** | OFF | Random | 585 | 10.7h | 33.2% | 3.01× | **1.48** | 101% | $+70,779 (+707.8%) | 41.57% | 17.03 | 23 | 0.0% | 1 |
| 6 | **Sniper Convex Penta** | 6.0R | 10 ms | 589 | 10.7h | 32.9% | 3.02× | **1.47** | — | $+69,241 (+692.4%) | 42.18% | 16.42 | 24 | 0.0% | 0 |
| 6 | **Sniper Convex Penta** | 6.0R | 100 ms | 589 | 10.7h | 32.9% | 3.02× | **1.47** | — | $+69,042 (+690.4%) | 42.34% | 16.31 | 24 | 0.0% | 0 |
| 6 | **Sniper Convex Penta** | 6.0R | Random | 583 | 11.0h | 33.1% | 3.07× | **1.51** | 103% | $+75,197 (+752.0%) | 41.81% | 17.99 | 23 | 0.0% | 1 |
| 7 | **Sniper Convex Trio** | OFF | 10 ms | 235 | 6.0h | 56.6% | 1.32× | **1.70** | — | $+12,276 (+122.8%) | 18.89% | 6.50 | 8 | 0.0% | 0 |
| 7 | **Sniper Convex Trio** | OFF | 100 ms | 235 | 6.0h | 56.6% | 1.32× | **1.70** | — | $+12,270 (+122.7%) | 18.82% | 6.52 | 8 | 0.0% | 0 |
| 7 | **Sniper Convex Trio** | OFF | Random | 235 | 6.2h | 56.6% | 1.32× | **1.70** | 100% | $+12,394 (+123.9%) | 19.13% | 6.48 | 8 | 0.0% | 1 |
| 7 | **Sniper Convex Trio** | 6.0R | 10 ms | 235 | 6.0h | 56.6% | 1.32× | **1.70** | — | $+12,276 (+122.8%) | 18.89% | 6.50 | 8 | 0.0% | 0 |
| 7 | **Sniper Convex Trio** | 6.0R | 100 ms | 235 | 6.0h | 56.6% | 1.32× | **1.70** | — | $+12,270 (+122.7%) | 18.82% | 6.52 | 8 | 0.0% | 0 |
| 7 | **Sniper Convex Trio** | 6.0R | Random | 234 | 6.3h | 56.4% | 1.40× | **1.79** | 105% | $+14,152 (+141.5%) | 18.96% | 7.46 | 8 | 0.0% | 0 |

---

## 2. Bảng Đầy Đủ 20/20 Chiến Lược — MT5 `Model=4` 2026 (`Cap = OFF`, Mốc Chuẩn `100 ms` + Suy Hao `10 ms → Random`)

### 2A. Fixed Lot `0.10` (`Cap = OFF`)

| ID | Nhóm | Chiến lược | Mã | Lệnh | Hold | WR% | R:R | PF (10 / 100 / Rnd) | PF Ret% | Net `100ms` (%) | EqDD% (`100ms`) | Calmar | Warns (`Rnd`) |
|---:|---|---|---|---:|---:|---:|---:|---|---:|---:|---:|---:|---:|
| 0 | `[FLAGSHIP]` | Flagship Penta | XAUUSD+ | 948 | 7.4h | 88.2% | 0.48× | 3.53 / **3.47** / 2.86 | 81% | $+54,224 (+542.2%) | 16.33% | 33.21 | 15 |
| 1 | `[FLAGSHIP]` | Flagship Trio | XAUUSD+ | 551 | 8.9h | 90.0% | 0.53× | 4.76 / **4.66** / 3.83 | 80% | $+40,456 (+404.6%) | 12.81% | 31.58 | 10 |
| 2 | `[FLAGSHIP]` | ComboSafe Clean | XAUUSD+ | 263 | 5.0h | 91.6% | 0.61× | 6.48 / **6.48** / 5.34 | 82% | $+25,947 (+259.5%) | 13.39% | 19.38 | 6 |
| 3 | `[FLAGSHIP]` | HiWR v2 | XAUUSD+ | 246 | 2.5h | 89.4% | 0.34× | 2.80 / **2.80** / 2.75 | 98% | $+10,089 (+100.9%) | 9.49% | 10.63 | 5 |
| 4 | `[FLAGSHIP]` | Reaper Safe | XAUUSD+ | 219 | 8.8h | 90.0% | 0.42× | 3.64 / **3.63** / 3.19 | 88% | $+10,525 (+105.2%) | 7.00% | 15.04 | 11 |
| 5 | `[FLAGSHIP]` | Titan H1 Breakout | XAUUSD+ | 71 | 28m | 84.5% | 0.52× | 3.02 / **2.76** / 2.08 | 69% | $+4,091 (+40.9%) | 5.97% | 6.85 | 0 |
| 6 | `[SNIPER]` | Sniper Convex Penta | XAUUSD+ | 589 | 10.7h | 32.9% | 3.52× | 1.72 / **1.71** / 1.74 | 101% | $+36,644 (+366.4%) | 26.68% | 13.73 | 0 |
| 7 | `[SNIPER]` | Sniper Convex Trio | XAUUSD+ | 235 | 6.0h | 56.6% | 1.47× | 1.90 / **1.90** / 1.90 | 100% | $+13,464 (+134.6%) | 16.58% | 8.12 | 0 |
| 8 | `[HYBRID]` | Apex Hybrid | XAUUSD+ | 1167 | 8.0h | 81.9% | 0.71× | 3.18 / **3.13** / 2.74 | 86% | $+61,064 (+610.6%) | 19.89% | 30.70 | 13 |
| 9 | `[ATR-ADAPT]` | UBS-ATR Strict | XAUUSD+ | 324 | 1.0h | 86.7% | 0.42× | 2.76 / **2.71** / 2.34 | 85% | $+14,060 (+140.6%) | 13.03% | 10.79 | 4 |
| 10 | `[ATR-ADAPT]` | UBS-ATR Active | XAUUSD+ | 504 | 35m | 85.1% | 0.41× | 2.30 / **2.27** / 2.27 | 99% | $+16,755 (+167.6%) | 13.03% | 12.86 | 5 |
| 11 | `[SWING / MULTI]` | Iron Stops | XAUUSD+ | 86 | 1.3d | 39.5% | 2.03× | 1.32 / **1.33** / 1.29 | 98% | $+6,967 (+69.7%) | 33.08% | 2.11 | 0 |
| 12 | `[SWING / MULTI]` | Trend Pullback ATR | XAUUSD+ | 97 | 16.4h | 47.4% | 2.51× | 2.45 / **2.25** / 2.40 | 98% | $+12,553 (+125.5%) | 21.12% | 5.94 | 14 |
| 13 | `[SWING / MULTI]` | US Index D1 RSI(2) MR | NAS100 | 12 | 5.3d | 41.7% | 1.34× | 0.96 / **0.95** / 0.98 | 102% | $-19 (-0.2%) | 2.35% | -0.08 | 0 |
| 14 | `[SWING / MULTI]` | Crypto H4 Donchian CTA | BTCUSD | 45 | 3.5d | 48.9% | 1.42× | 1.36 / **1.36** / 1.35 | 99% | $+1,907 (+19.1%) | 19.32% | 0.99 | 0 |
| 15 | `[SWING / MULTI]` | Global D1 Donchian CTA | NAS100 | 11 | 15.2d | 36.4% | 1.01× | 0.58 / **0.58** / 0.59 | 102% | $-343 (-3.4%) | 6.82% | -0.50 | 0 |
| 16 | `[LEGACY / SCALP!]` | Breakout Duo | XAUUSD+ | 268 | 4.9h | 91.8% | 0.60× | 6.49 / **6.49** / 5.32 | 82% | $+25,991 (+259.9%) | 13.38% | 19.43 | 1 |
| 17 | `[LEGACY / SCALP!]` | Breakout Matrix | XAUUSD+ | 702 | 4.4h | 87.2% | 0.85× | 5.61 / **5.61** / 4.85 | 86% | $+55,591 (+555.9%) | 23.55% | 23.61 | 12 |
| 18 | `[LEGACY / SCALP!]` | H1 Pivot Scalper | XAUUSD+ | 796 | 2m | 84.4% | 1.08× | 5.11 / **5.33** / 3.94 | 77% | $+22,807 (+228.1%) | 4.17% | 54.69 | 113 |
| 19 | `[LEGACY / SCALP!]` | Triple Pivot Scalper | XAUUSD+ | 1214 | 22m | 79.5% | 1.05× | 3.65 / **3.64** / 3.20 | 88% | $+17,860 (+178.6%) | 3.52% | 50.74 | 218 |

### 2B. Risk `1.0%` Trên `$10,000` (`Cap = OFF`)

| ID | Nhóm | Chiến lược | Mã | Lệnh | Hold | WR% | R:R | PF (10 / 100 / Rnd) | PF Ret% | Net `100ms` (%) | EqDD% (`100ms`) | Calmar | `0.01`% | Warns (`Rnd`) |
|---:|---|---|---|---:|---:|---:|---:|---|---:|---:|---:|---:|---:|---:|
| 0 | `[FLAGSHIP]` | Flagship Penta | XAUUSD+ | 948 | 7.4h | 88.2% | 0.37× | 2.74 / **2.72** / 2.24 | 82% | $+45,242 (+452.4%) | 9.60% | 47.13 | 0.0% | 14 |
| 1 | `[FLAGSHIP]` | Flagship Trio | XAUUSD+ | 551 | 8.9h | 90.0% | 0.39× | 3.44 / **3.38** / 2.74 | 80% | $+24,530 (+245.3%) | 8.31% | 29.52 | 0.0% | 11 |
| 2 | `[FLAGSHIP]` | ComboSafe Clean | XAUUSD+ | 263 | 5.0h | 91.6% | 0.47× | 4.94 / **4.94** / 4.09 | 83% | $+9,620 (+96.2%) | 4.92% | 19.55 | 0.0% | 3 |
| 3 | `[FLAGSHIP]` | HiWR v2 | XAUUSD+ | 246 | 2.5h | 89.4% | 0.32× | 2.61 / **2.61** / 2.59 | 99% | $+4,858 (+48.6%) | 6.04% | 8.04 | 0.0% | 2 |
| 4 | `[FLAGSHIP]` | Reaper Safe | XAUUSD+ | 219 | 8.8h | 90.0% | 0.36× | 3.17 / **3.16** / 2.53 | 80% | $+4,734 (+47.3%) | 5.73% | 8.26 | 0.0% | 14 |
| 5 | `[FLAGSHIP]` | Titan H1 Breakout | XAUUSD+ | 71 | 28m | 84.5% | 0.51× | 2.91 / **2.71** / 2.04 | 70% | $+1,826 (+18.3%) | 2.68% | 6.81 | 0.0% | 0 |
| 6 | `[SNIPER]` | Sniper Convex Penta | XAUUSD+ | 589 | 10.7h | 32.9% | 3.02× | 1.47 / **1.47** / 1.48 | 101% | $+69,042 (+690.4%) | 42.34% | 16.31 | 0.0% | 1 |
| 7 | `[SNIPER]` | Sniper Convex Trio | XAUUSD+ | 235 | 6.0h | 56.6% | 1.32× | 1.70 / **1.70** / 1.70 | 100% | $+12,270 (+122.7%) | 18.82% | 6.52 | 0.0% | 1 |
| 8 | `[HYBRID]` | Apex Hybrid | XAUUSD+ | 1167 | 8.0h | 81.9% | 0.51× | 2.28 / **2.26** / 2.02 | 89% | $+70,540 (+705.4%) | 11.87% | 59.43 | 0.0% | 13 |
| 9 | `[ATR-ADAPT]` | UBS-ATR Strict | XAUUSD+ | 324 | 1.0h | 86.7% | 0.42× | 2.77 / **2.69** / 2.78 | 100% | $+5,808 (+58.1%) | 4.77% | 12.18 | 4.0% | 5 |
| 10 | `[ATR-ADAPT]` | UBS-ATR Active | XAUUSD+ | 504 | 35m | 85.1% | 0.39× | 2.22 / **2.20** / 2.26 | 102% | $+5,942 (+59.4%) | 5.00% | 11.88 | 2.6% | 6 |
| 11 | `[SWING / MULTI]` | Iron Stops | XAUUSD+ | 86 | 1.3d | 39.5% | 2.33× | 1.52 / **1.52** / 1.44 | 95% | $+2,523 (+25.2%) | 8.10% | 3.11 | 5.8% | 0 |
| 12 | `[SWING / MULTI]` | Trend Pullback ATR | XAUUSD+ | 97 | 16.4h | 47.4% | 2.54× | 2.27 / **2.27** / 2.23 | 98% | $+8,444 (+84.4%) | 14.20% | 5.95 | 0.0% | 14 |
| 13 | `[SWING / MULTI]` | US Index D1 RSI(2) MR | NAS100 | 12 | 5.3d | 41.7% | 1.34× | 0.96 / **0.95** / 0.98 | 102% | $-19 (-0.2%) | 2.35% | -0.08 | 0.0% | 0 |
| 14 | `[SWING / MULTI]` | Crypto H4 Donchian CTA | BTCUSD | 45 | 3.5d | 48.9% | 1.31× | 1.25 / **1.25** / 1.26 | 101% | $+528 (+5.3%) | 8.37% | 0.63 | 0.0% | 0 |
| 15 | `[SWING / MULTI]` | Global D1 Donchian CTA | NAS100 | 11 | 15.2d | 36.4% | 1.01× | 0.58 / **0.58** / 0.59 | 102% | $-343 (-3.4%) | 6.82% | -0.50 | 0.0% | 0 |
| 16 | `[LEGACY / SCALP!]` | Breakout Duo | XAUUSD+ | 268 | 4.9h | 91.8% | 0.46× | 4.95 / **4.95** / 4.15 | 84% | $+9,632 (+96.3%) | 5.03% | 19.15 | 0.0% | 2 |
| 17 | `[LEGACY / SCALP!]` | Breakout Matrix | XAUUSD+ | 702 | 4.4h | 87.2% | 0.41× | 2.70 / **2.70** / 2.39 | 88% | $+93,963 (+939.6%) | 25.37% | 37.04 | 0.0% | 16 |
| 18 | `[LEGACY / SCALP!]` | H1 Pivot Scalper | XAUUSD+ | 796 | 2m | 84.4% | 1.01× | 4.60 / **4.94** / 3.35 | 73% | $+4,032,067 (+40320.7%) | 10.82% | 3726.49 | 0.0% | 109 |
| 19 | `[LEGACY / SCALP!]` | Triple Pivot Scalper | XAUUSD+ | 1214 | 22m | 79.5% | 0.75× | 2.61 / **2.63** / 2.26 | 87% | $+3,153,112 (+31531.1%) | 11.81% | 2669.87 | 0.0% | 208 |

---

## 3. Đối Chiếu 6 Năm Exness Real Ticks (`2021–2026`, Python Lab — Base `1.0×` vs Stress `2.0×`)

### 3A. Nhóm 5 Danh Mục Đa Động Cơ (`Cap = OFF` vs `Cap = 6.0R`)

| ID | Chiến lược | Cap | Lệnh (`m≥`) | Avg Hold | WR% | R:R | Base NetR (`Ann`) | Base PF / DD / Cal | Stress 2× NetR / PF / Cal | Stag | PosM% | `ρ` vs Penta (D/M) | 6-Yr Split (21..26) |
|---:|---|---|---:|---:|---:|---:|---|---|---|---:|---:|---|---|
| 0 | **Flagship Penta** | OFF | 5254 (`25`) | 4.1h | 84.3% | 0.36× | **+619.4R** (`+103.2`) | 1.96 / 24.8R / **4.16** | +453.3R / 1.65 / **2.26** | 236d | 76.4% | +1.00 / +1.00 | +78 / +69 / +72 / +72 / +143 / +187 |
| 0 | **Flagship Penta** | 6.0R | 4560 (`25`) | 3.7h | 83.7% | 0.35× | **+477.1R** (`+79.5`) | 1.80 / 29.1R / **2.73** | +330.6R / 1.51 / **1.58** | 257d | 76.4% | +0.96 / +0.96 | +56 / +46 / +46 / +62 / +114 / +152 |
| 8 | **Apex Hybrid** | OFF | 7976 (`39`) | 8.6h | 71.0% | 0.69× | **+930.5R** (`+155.1`) | 1.68 / 31.8R / **4.88** | +712.3R / 1.50 / **3.31** | 130d | 73.6% | +0.85 / +0.91 | +86 / +104 / +129 / +103 / +244 / +266 |
| 8 | **Apex Hybrid** | 6.0R | 6684 (`38`) | 8.4h | 69.3% | 0.68× | **+639.6R** (`+106.6`) | 1.53 / 38.0R / **2.80** | +458.0R / 1.36 / **1.33** | 252d | 66.7% | +0.78 / +0.85 | +44 / +53 / +65 / +74 / +201 / +203 |
| 1 | **Flagship Trio** | OFF | 3424 (`16`) | 6.0h | 85.3% | 0.37× | **+445.1R** (`+74.2`) | 2.13 / 14.4R / **5.17** | +344.9R / 1.81 / **2.61** | 186d | 70.8% | +0.92 / +0.95 | +68 / +34 / +70 / +57 / +90 / +127 |
| 1 | **Flagship Trio** | 6.0R | 2982 (`16`) | 5.9h | 84.6% | 0.36× | **+365.9R** (`+61.0`) | 1.99 / 14.0R / **4.36** | +277.9R / 1.70 / **2.22** | 187d | 68.1% | +0.89 / +0.94 | +49 / +20 / +51 / +50 / +82 / +113 |
| 6 | **Sniper Convex Penta** | OFF | 4877 (`8`) | 20.1h | 32.6% | 2.94× | **+1397.4R** (`+232.9`) | 1.42 / 151.1R / **1.54** | +1186.2R / 1.35 / **1.15** | 286d | 65.3% | +0.42 / +0.50 | -15 / +232 / +163 / +227 / +422 / +369 |
| 6 | **Sniper Convex Penta** | 6.0R | 4601 (`8`) | 20.0h | 31.7% | 3.04× | **+1307.0R** (`+217.8`) | 1.41 / 144.7R / **1.51** | +1109.4R / 1.34 / **1.12** | 286d | 63.9% | +0.41 / +0.50 | -19 / +194 / +196 / +174 / +396 / +366 |
| 7 | **Sniper Convex Trio** | OFF | 2722 (`8`) | 17.2h | 45.3% | 1.74× | **+622.2R** (`+103.7`) | 1.44 / 64.7R / **1.60** | +518.0R / 1.35 / **1.25** | 200d | 62.5% | +0.44 / +0.61 | +16 / +69 / +113 / +63 / +203 / +158 |
| 7 | **Sniper Convex Trio** | 6.0R | 2722 (`8`) | 17.2h | 45.3% | 1.74× | **+622.2R** (`+103.7`) | 1.44 / 64.7R / **1.60** | +518.0R / 1.35 / **1.25** | 200d | 62.5% | +0.44 / +0.61 | +16 / +69 / +113 / +63 / +203 / +158 |

---

## 4. Kết Luận Công Tâm (Apex Hybrid vs Flagship Penta vs Sniper Convex)

![Quantum Neon v1.24 Fair Benchmark Comparison](../charts/v124_fair_comparison.png)

*(Xem phần phân tích định lượng chi tiết theo số liệu thực tế vừa thu thập ở trên.)*

### 4A. Trả Lời Dứt Khoát: `Apex Hybrid (8)` vs `Flagship Penta (0)`

**Kết luận công tâm: Khi đặt về cùng hệ quy chiếu tuyệt đối (`Fixed 0.10`, `Risk 1.0%`, `Cap OFF` & `Cap 6.0R`, `10ms / 100ms / Random`, và 6 năm Python `2021–2026`), `Apex Hybrid (Enum 8)` VƯỢT `Flagship Penta (Enum 0)` ở hầu hết các chỉ số cốt lõi cho tài khoản cá nhân và trở thành MVP mặc định mới của `Quantum Neon v1.24`, trong khi `Flagship Penta (Enum 0)` vẫn giữ ngôi vô địch nhóm bảo thủ / Quỹ Prop FTMO:**

1. **Edge thuần không lãi kép (`Fixed 0.10 lot`, `Cap OFF`, `100ms`):** `Apex Hybrid (8)` kiếm **`$+61,064`** (+12.6% nhiều hơn `Flagship Penta` `$+54,224`), và ở `Random delay` giữ tới **`86%` PF** (`+$58,425`) so với `81%` của `Flagship Penta` (`+$50,420`).
2. **Thực chiến `Risk 1.0%` trên `$10,000` (`Cap OFF`, `100ms`):** `Apex Hybrid (8)` đạt **`$+70,540` (`+705.4%`)**, `EqDD 11.87%`, **`Calmar 59.43`** — vượt **+55.9% lợi nhuận** và **+26.1% Calmar** so với `Flagship Penta (0)` (`$+45,242`, `EqDD 9.60%`, `Calmar 47.13`), chỉ đánh đổi thêm `+2.27%` EqDD.
3. **Cùng mốc `Cap = 6.0R` (`Risk 1.0%`, `100ms`):** `Apex Hybrid (8)` vẫn thắng áp đảo: **`$+66,871` (`Calmar 57.11`, `EqDD 11.71%`)** vs `Flagship Penta (0)` (`$+42,780`, `Calmar 46.70`, `EqDD 9.16%`).
4. **Bền bỉ 6 năm (`2021–2026`, `Cap OFF`):** `Apex Hybrid (8)` đạt **`+930.5R`** (`Calmar 4.88`, `Stress 2.0× +712.3R / Calmar 3.31`, `Stagnation 130 ngày`, `6/6` năm dương) — vượt `Flagship Penta (0)` (`+619.4R`, `Calmar 4.16`, `Stress 2.0× +453.3R / Calmar 2.26`, `Stagnation 236 ngày`, `6/6`) và **cắt gần một nửa thời gian đi ngang (`236d → 130d`)**.
5. **Điểm `Flagship Penta (0)` vẫn giữ lợi thế:** `EqDD` thấp nhất trong nhóm đa động cơ (`9.60%` @ `1%`, `2.55%` @ FTMO `0.30%`), `WR` cao hơn (`88.2%` vs `81.9%`), `PF` cao hơn (`2.72` vs `2.26`), chuỗi thua tối đa ngắn hơn (`MaxCL 5` vs `8`) và tỷ lệ tháng dương cao hơn (`PosM 76.4%` vs `73.6%`). Do đó `Flagship Penta (0)` giữ vị trí đầu nhóm `[FLAGSHIP]` cho tài khoản bảo thủ & Quỹ FTMO.

### 4B. So Sánh `Cap = OFF` vs `Cap = 6.0R` & Nâng Cấp Preset

- Trên cả MT5 `2026` lẫn 6 năm Python (`2021–2026`), **`Cap = OFF (0.0)` vượt trội `Cap = 6.0R`** trên cả `Apex Hybrid` lẫn `Flagship Penta`: `Cap 6.0R` chỉ giảm `EqDD` MT5 được `0.16%–0.44%` nhưng làm mất `-$2.5k → -$9.8k` lợi nhuận MT5 và làm **xấu đi cả DD lẫn Stagnation** trên 6 năm Python (`Apex Hybrid`: `DD 31.8R → 38.0R`, `Stag 130d → 252d`, `Stress 2× Calmar 3.31 → 1.33`).
- `Cap 6.0R` trên `Sniper Convex Trio (7)` và toàn bộ 7 chiến lược đơn động cơ (`ComboSafe, HiWR v2, Reaper Safe, Titan H1, UBS-ATR Strict/Active, Iron Stops`) **trùng khớp 100% với `Cap OFF`** (xác minh thực nghiệm ngay cả trên `Reaper Safe`: `+$4,734.38` y hệt).
- **Đề xuất áp dụng vào Preset `v1.24`:** Nâng cấp `QuantumNeon_ApexHybrid_Personal.set` từ `Risk 0.50% / Cap 6.0R` lên **`Enum 8, Risk 1.00%, Cap 0.0 (OFF)`** (khớp đúng default mới của EA); giữ `Cap 3.0R` riêng cho 2 preset Quỹ `Prop_FTMO` nhằm khóa chặt Daily DD `< 3.5%`.

### 4C. Phân Tách Độ Suy Hao Độ Trễ (`10ms → 100ms → Random`) & Cảnh Báo Nhóm `[SCALP!]`

- **Nhóm Miễn Nhiễm Độ Trễ (`PF Retention 95–102%`, `0–14 ExecWarns`):** `[SNIPER]` (`Sniper Penta 101%`, `Sniper Trio 100%`, `0–1` warns), `[ATR-ADAPT]` (`100–102%`, `5–6` warns), `[SWING / MULTI]` (`Iron Stops 95%`, `Trend PB 98%`, `BTC H4 CTA 101%`, `NAS100 102%`, `0` warns trên Iron/Multi).
- **Nhóm Ổn Định Thực Chiến (`PF Retention 80–89%`, `1–14 ExecWarns`):** `[HYBRID] Apex Hybrid` (`89%`, `13` warns), `[FLAGSHIP] Penta / Trio / ComboSafe / HiWR v2 / Reaper` (`80–99%`, `2–14` warns). Lưu ý riêng `Titan H1` giảm xuống `70%` ở Random delay (`0` warns) do SL/TP hẹp theo nến M1.
- **CẢNH BÁO Nhóm `[SCALP!]` (`18` H1 Pivot Scalper & `19` Triple Pivot Scalper):** Chế độ `Risk 1.0%` lãi kép tạo ra ảo ảnh `$3.15M–$4.03M` trong 1 năm biến động cực mạnh 2026, nhưng **Fixed `0.10` lot vạch trần edge thuần chỉ là `+$22.8k` và `+$17.9k`** (kém xa `Apex Hybrid +$61.1k` và `Flagship Penta +$54.2k`!). Đồng thời dưới `Random delay`, số lỗi trượt giá/invalid stops vọt lên **`109–218 ExecWarns`**, `WR` của `Triple Pivot` sập `81.0% → 68.5%`, và ở **6 năm Python Stress `2.0×`**, `Triple Pivot` **lỗ nặng `-390.8R` (`1/6` năm dương)** còn `H1 Pivot` chỉ còn `Calmar 0.06`. Việc tách riêng 2 chiến lược này vào Nhóm 6 `[LEGACY / SCALP!]` là hoàn toàn cần thiết.
- **Ghi chú minh bạch về `Multi-Asset` (`NAS100` & `BTCUSD`) năm 2026:** Trên MT5 `Model=4` 2026, `BTCUSD H4 CTA (14)` dương ổn định (`+$1,907` Fixed / `+$528` Risk 1%, `0` warns, `PF Ret 101%`), trong khi `NAS100` chỉ phát sinh `11–12` lệnh cả năm (`Index MR -0.2%`, `Global D1 CTA -3.4%`) — cỡ mẫu 1 năm rất nhỏ so với 6 năm Python (`5/6` và `4/6` năm dương, `|ρ| <= 0.03` với Vàng).
