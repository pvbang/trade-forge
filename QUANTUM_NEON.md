# Quantum Neon v1.26 — Production Multi-Strategy, Multi-Asset & Sniper Convex EA (MetaTrader 5)

> **Phiên bản hiện hành:** `Quantum Neon v1.26` (`ea/QuantumNeon/Quantum Neon v1.26.mq5`) — **20 chiến lược chia 6 nhóm trực quan (`ENUM_QN_STRATEGY 0..19`)**, **23 input thương mại** (bổ sung `InpHolidayGuard = true` tính lịch ngày lễ động `2020..2099` và `InpMaxSameDirRiskPct` khóa cứng tổng rủi ro Trade Idea `< 1%` cho FTMO Funded), **3 preset production UTF-16LE tinh gọn** (`Personal MaxProfit` + `FTMO Challenge FastPass` + `FTMO Funded Safe <1%`) trong `ea/QuantumNeon/presets/`.
> **Chiến lược mặc định (`Enum 0 — default`):** **`[HYBRID] Apex Hybrid (Penta + 0.5x Sniper Trio) (default)`** (`Risk 1.0%`, `Cap OFF`, `HolidayGuard=ON`, `MaxSameDirRiskPct=0.0`) — thắng công tâm tuyệt đối ở cả Personal (`+$61,617 / +616.2%` Hol=ON) lẫn **Chặng 1 FTMO Challenge FastPass `$100K`** (`Risk 0.50%`, `Cap 5.0R`, `RawD5=0.00%`, `P1+2=89.4%`, MT5 2026 pass P1 trong `10` ngày giao dịch & P2 trong `4` ngày giao dịch!). **`Flagship Penta (Enum 1)`** là vô địch **Chặng 2 FTMO Funded Safe `<1%` `$100K`** (`Risk 0.30%`, `Cap 3.0R`, `MaxSameDir=0.85%` → thực tế MT5 `OpenSD = 0.93% < 1.0%`, `EqDD 2.02%`, `WDay 0.78%`, `PeakReq/Day = 85 << 2000`, `WeekendsHeld=0`, `HolidayHeld=0`).
> **Kiểm chứng:** Biên dịch `0 errors / 0 warnings` · `HolidayGuard` xác minh 100% parity **5,478/5,478 ngày (`2021..2035`)** giữa Python & MQL5 biên dịch thật · `OnTick()` latency **`0.305–0.403 µs/tick`** (46.85M ticks Q1 2026, `< 0.45 µs`) · **151/151** kịch bản MT5 Fair Benchmark + **10/10** kịch bản kiểm định `v1.26` (`0 CritErrors`, `100.00%` non-regression từng cent cho Personal) · `v1.25.ex5` được lưu giữ tại `ea/QuantumNeon/versions/`.
> *Báo cáo chốt sổ nghiên cứu Phase 10 & FTMO 2 chặng `$100,000`:* [`research/lab/phase10/RESEARCH_CLOSURE_SUMMARY.md`](research/lab/phase10/RESEARCH_CLOSURE_SUMMARY.md) · [`v126_ftmo_2stage_research.txt`](research/lab/phase10/results/v126_ftmo_2stage_research.txt) · [`v125_holiday_calendar_2021_2028.txt`](research/lab/phase10/results/v125_holiday_calendar_2021_2028.txt).

---

## 1. Cấu trúc Mã nguồn & Build (`v1.26`)

```text
ea/QuantumNeon/
  Quantum Neon v1.26.mq5     EA chính (Enum 0 = Apex Hybrid default, 20 chiến lược 6 nhóm 0..19, 23 input, Single-Pass OnTick, Algorithmic HolidayGuard, Hard Same-Dir Trade-Idea Risk Cap, FTMO CE(S)T Guard + Weekend Close, NewsFilter, Global BE+-aware RiskCap)
  Quantum Neon v1.26.ex5     Bản biên dịch sẵn (0 err/0 warn, đồng bộ sang versions/ & MT5 MQL5/Experts/)
  HolidayGuard.mqh           Lịch ngày lễ & đóng cửa sớm động hằng năm (2020..2099, 0 hardcode năm, O(1) cache theo ngày UTC, 2 lớp bảo vệ + miễn trừ Crypto 24/7 tự động)
  Exec.mqh                   Tầng thực thi hardened: SQnTickSnap, BL_SendMarket/Stop/Limit, BL_EnforceSameDirRisk & BL_TrimExcessSameDirRiskPendings (FTMO <1% Trade Idea guard), BL_TodaySessionCloseSec, static spec cache, CLOSEONLY mode, TOO_MANY_REQUESTS circuit breaker + rate guard, crash-safe Virtual SL/TP, Tester telemetry (PeakReq/Day, MaxSimulOrd, PeakSameDirRisk%)
  StratUtil.mqh              O(1) UTC/CE(S)T clock & QN_BarTimeCached, Single-Pass QN_SnapBuild, BE+-aware PortfolioRiskCap (local/global), QN_SuTrailTick với khôi phục MFE sau restart
  DailyVol.mqh               Tổng hợp D1 UTC từ M5 (0 lookahead, backfill gap khi reconnect): ATR14 D1 + median 250
  NewsFilter.mqh             Bộ lọc tin tức Native MT5 Economic Calendar (100% trên OnTimer, 0 WebRequest)
  CoreEngine.mqh             Breakout M15 % giá + F90 (magic +2..+20)
  ReaperEngine.mqh           Reaper Safe Multi-Pivot H1 (O(N) monotonic stack M1, magic +52..+59)
  TitanEngine.mqh            Titan H1 Breakout % giá, M1 lock, US-DST Friday flatten (magic +51)
  UbsAtrEngine.mqh           UBS-ATR Strict & Active (Soft250, magic +30..+32)
  ScalpEngine.mqh            H1 Pivot Scalper (Hoggy, +36..+44/+50) & Triple Pivot Scalper (UBS, +78..+80)
  TrendEngine.mqh            Trend Pullback ATR H1/M15 (magic +0)
  IronEngine.mqh             Iron Stops Swing High-RR Phase 8 v3 (magic +77)
  MultiAssetEngine.mqh       Phase 8 Multi-Asset Diversifiers: Index MR, Crypto H4 CTA, Global D1 CTA (magic +81..+83)
  SniperConvexEngine.mqh     Phase 9 Sniper Convex Suite (5 sub-engine trực giao S1/S3/S4/S5/S6; magic +84..+88; tự nới trần spread 0.25% riêng cho Crypto 24/7, giữ nguyên 0.06% cho XAU/FX/Index)
  Dash.mqh                   CCanvas HUD (QN_VER v1.26, trạng thái HOLIDAY/WKND/NEWS, 0 µs khi tắt trong non-visual tester)
  SignalFx.mqh               Lớp vẽ tín hiệu lên chart (Dirty-Flag Diffing, 0 µs khi tắt)
  build.py                   Sync → DATA/MQL5/Experts/QuantumNeon → MetaEditor64 CLI → deploy repo + versions/ + MQL5/Experts/ + tự dọn preset cũ & sync 3 preset v1.26
  presets/                   3 preset production UTF-16LE tinh gọn (BOM + CRLF, 23 inputs, 3/3 audit pass)
  versions/                  Lưu trữ đầy đủ các bản `.ex5` lịch sử (bao gồm `Quantum Neon v1.25.ex5` & `v1.24.ex5`)
```

**Lệnh build (Windows + MT5):** `python ea/QuantumNeon/build.py`

---

## 2. Danh mục 20 Chiến lược Theo 6 Nhóm (`ENUM_QN_STRATEGY 0..19`) & Bản đồ Magic (`+0..+95`, 0 trùng lặp)

### Nhóm 1 — `[HYBRID]` Pha trộn High-WR + High-RR (`0`, **Mặc định `v1.26`**)
| Enum | Tên hiển thị trên MT5 Dropdown | Engine | Magic Offset | Tóm tắt cơ chế |
|---:|---|---|---|---|
| **0** | **`[HYBRID] Apex Hybrid (Penta + 0.5x Sniper Trio) (default)`** | `Flagship Penta` + `0.5× Sniper Trio` | `+3..+59`, `+84,+85,+87` | **MVP `v1.26` (Enum 0 default):** Kết hợp nền High-WR `82%` + đuôi phải `+8R..16.5R` (`0.50R` weight): thắng tuyệt đối ở cả MT5 (`+$70,540` Hol=OFF / `+$61,617` Hol=ON `EqDD 9.10%`, `PF Ret 89%`) lẫn 6 năm Python (`+930.5R`, `Stress 2× Calmar 3.31`, cắt stagnation `236d → 130d`) |

### Nhóm 2 — `[FLAGSHIP]` Intraday High-WR (`1..6`, ổn định chủ lực, WR 85–92%)
| Enum | Tên hiển thị trên MT5 Dropdown | Engine | Magic Offset | Tóm tắt cơ chế |
|---:|---|---|---|---|
| **1** | `[FLAGSHIP] Penta - All-5 High-WR Core` | `SuperCore + Reaper + Titan + UBS Strict` | `+3,+4,+10,+13`, `+30..+32`, `+51`, `+52..+59` | Tổ hợp 5 động cơ non-scalp chống trùng kênh; DD thấp nhất nhóm đa động cơ (`9.60%` @ `1%`, `2.63%` @ FTMO `$100K`), **vô địch Quỹ Prop FTMO `$100,000`** |
| **2** | `[FLAGSHIP] Trio - Core 3-Engine Balanced` | `Core + Reaper + Titan` | `+3,+4,+10`, `+51`, `+52..+59` | Tổ hợp 3 engine non-scalp, Calmar 6 năm cao nhất (`5.17`), DD cực gọn (`8.31%` MT5) |
| **3** | `[FLAGSHIP] ComboSafe Clean (Core 3ch)` | `CoreEngine` | `+3, +4, +10` | 3 kênh breakout M15 % giá + F90 M15, khóa BE nhanh `+0.15%`, PF MT5 `4.94` |
| **4** | `[FLAGSHIP] HiWR v2 (Core 2ch, Low DD)` | `CoreEngine` | `+12, +13` | 2 kênh M15 (`N=1500/500`), `MaxCL=2`, PF Retention `99%` dưới Random delay |
| **5** | `[FLAGSHIP] Reaper Safe (Multi-Pivot H1)` | `ReaperEngine` | `+52..+59` | 4 nhóm pivot H1 an toàn vốn nhỏ (`Groups 2/3/4/7`), quét H1, 2 tầng BE/Trail |
| **6** | `[FLAGSHIP] Titan H1 Breakout (% Price)` | `TitanEngine` | `+51` | Breakout pivot H1 24/26, `SL 0.50% / TP 0.33%`, khóa lãi M1-close, đóng thứ 6 US-DST |

### Nhóm 3 — `[SNIPER]` High-R:R Convex (`7..8`, SL ngắn ~0.25–0.30%, TP dài 8R–16.5R, miễn nhiễm độ trễ `100–101%`)
| Enum | Tên hiển thị trên MT5 Dropdown | Engine | Magic Offset | Tóm tắt cơ chế |
|---:|---|---|---|---|
| **7** | `[SNIPER] Convex Penta (5-Engine High-RR)` | `SniperConvexEngine` (`All-5`) | `+84..+88` | Đủ 5 động cơ trực giao (`S1` Core750 `1:8` + `S3` G-Host `1:10` + `S4` Dual TrendPB `1:8` + `S5` Dynamic Range Bar E3 Runner + `S6` Limit EMA20 `1:8`): `+1,397R` 6 năm, `PF Ret 101%` |
| **8** | `[SNIPER] Convex Trio (3-Engine Balanced)` | `SniperConvexEngine` (`S1+S3+S5`) | `+84, +85, +87` | 3 động cơ cân bằng `S1+S3+S5`: **6/6 năm dương kể cả Stress `2.0×`**, `PF Ret 100%`, đa tài sản (`NAS100 +104.5%`, `ETHUSD Q4 +14.8% PF 2.05`) |

### Nhóm 4 — `[ATR-ADAPT]` Bán-Scalping Thích nghi Biến động (`9..10`, Avg Hold 35–61m)
| Enum | Tên hiển thị trên MT5 Dropdown | Engine | Magic Offset | Tóm tắt cơ chế |
|---:|---|---|---|---|
| **9** | `[ATR-ADAPT] UBS-ATR Strict (6/6 Yrs, Low DD)` | `UbsAtrEngine` | `+30..+32` | 3 nhóm pivot H1/M30 chuẩn hóa `ATR_D1`, lọc cứng `ATR_D1 >= median 250d`, `PF Ret 100%` |
| **10** | `[ATR-ADAPT] UBS-ATR Active (Soft250, Zero Drought)` | `UbsAtrEngine` | `+30..+32` | Bản Soft250: hạ risk `0.40×` dưới median 250d khi `ATR/spread >= 100`, `0` tháng khô lệnh |

### Nhóm 5 — `[SWING / MULTI]` Giữ lệnh dài H4/D1 & Đa thị trường (`11..15`, miễn nhiễm trượt giá `95–102%`)
| Enum | Tên hiển thị trên MT5 Dropdown | Engine | Magic Offset | Thị trường & Cơ chế |
|---:|---|---|---|---|
| **11** | `[SWING] Iron Stops (XAU London Close, High-RR)` | `IronEngine` | `+77` | `XAUUSD+` — `16:00 UTC` + Dual H4/D1 EMA20/50 + `SL 2×ATR(H1)` / `TP 4R` + `BE@1.5R` + `Lock>=1R@2.5R` (**6/6 năm dương @ Stress 2.0×**) |
| **12** | `[SWING] Trend Pullback ATR (XAU H1/M15)` | `TrendEngine` | `+0` | `XAUUSD+` — H1 EMA50/100 + M15 EMA20 pullback reclaim (`12–20 UTC`), trail `2.5×ATR` |
| **13** | `[MULTI] US Index D1 RSI(2) MR (USTEC/US500/US30)` | `MultiAssetEngine` | `+81` | `NAS100 / USTEC / US500 / US30` — Long-only `D1 Close > EMA200 & RSI(2) <= 10`, `SL 2×ATR_D1`, `TP 1.5R`, NO BE (`|ρ| = 0.00` vs Vàng) |
| **14** | `[MULTI] Crypto H4 Donchian CTA (BTCUSD)` | `MultiAssetEngine` | `+82` | `BTCUSD` (24/7) — H4 Donchian(40), `SL 2.5×ATR_H4`, Chandelier `2.5×ATR_H4` (**6/6 năm dương @ 2.0×**, `PF Ret 101%`) |
| **15** | `[MULTI] Global D1 Donchian CTA (USTEC/BTCUSD)` | `MultiAssetEngine` | `+83` | `NAS100 / USTEC / BTCUSD` — D1 Donchian(20), `SL 2×ATR_D1`, Chandelier `2.5×ATR_D1`, 48h CD |

### Nhóm 6 — `[LEGACY / SCALP!]` Cổ điển & Scalping Siêu Ngắn (`16..19` — Cảnh báo nhạy ping / DD cao)
| Enum | Tên hiển thị trên MT5 Dropdown | Engine | Magic Offset | Tóm tắt & Cảnh báo |
|---:|---|---|---|---|
| **16** | `[LEGACY] Breakout Duo (2+2 F90)` | `CoreEngine` | `+3, +4, +10, +11` | 2 kênh breakout de-overlap + 2 kênh F90 (M15/H4); bản breakout cổ điển |
| **17** | `[LEGACY] Breakout Matrix (6ch+F90, High DD)` | `CoreEngine` | `+2..+5, +12..+13, +16` | 6 kênh breakout M15 % giá + F90 M15 (DD cao `25.37%` MT5 / `46.7R` 6 năm) |
| **18** | `[SCALP!] H1 Pivot Scalper (Avg 1m, Ping <5ms)` | `ScalpEngine (Hoggy)` | `+36..+44, +50` | **CẢNH BÁO:** Giữ lệnh `~2m`, `109–113 ExecWarns` ở Random delay, 6 năm Stress `2×` chỉ còn `Calmar 0.06` |
| **19** | `[SCALP!] Triple Pivot Scalper (Avg 47s, Ping <5ms)` | `ScalpEngine (UBS)` | `+78..+80` | **CẢNH BÁO:** `208–218 ExecWarns` ở Random delay, **lỗ `-390.8R` (`1/6` năm dương)** ở Stress `2×` |

---

## 3. Bảng Benchmark Công Tâm Tuyệt Đối — MT5 `Model=4` Real Ticks (`2026.01.02 → 2026.12.24`, `$10,000`, `0 CritErrors`)

> **Điều kiện đồng bộ tuyệt đối cho cả 20 chiến lược:** `Quantum Neon v1.24/v1.25` (alpha 100% đồng nhất khi `HolidayGuard=OFF`), `M15`, `Model=4`, `Deposit=$10,000`, `AllowOverlap=true`, `NewsFilter=false`, `WeekendClose=false`, `DailyLoss=0`, `MaxDD=0`, `Fixed Lot = 0.10` (`0 MarginCaps`) và `Risk = 1.0%`, đo đủ 3 mức độ trễ `10 ms / 100 ms / Random delay` (ID hiển thị theo thứ tự mới `v1.25`).

### 3A. Đối Đầu Trực Diện 1-1 Nhóm 5 Danh Mục Đa Động Cơ (`Fixed 0.10` vs `Risk 1.0%` × `Cap OFF` vs `Cap 6.0R` × `10ms / 100ms / Random`)

| ID | Chiến lược | Chế độ | Cap | PF (`10 / 100 / Rnd`) | PF Ret% | Net `10ms` | **Net `100ms` (%)** | Net `Rnd` | EqDD% (`100ms`) | Calmar (`100ms`) | Warns (`Rnd`) |
|---:|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **0** | **`Apex Hybrid` *(default)*** | Fixed `0.10` | OFF | 3.18 / **3.13** / 2.74 | **86%** | +$61,780 | **+$61,064 (+610.6%)** | +$58,425 | 19.89% | 30.70 | 13 |
| **1** | **`Flagship Penta`** | Fixed `0.10` | OFF | 3.53 / **3.47** / 2.86 | 81% | +$54,891 | **+$54,224 (+542.2%)** | +$50,420 | **16.33%** | **33.21** | 15 |
| **2** | `Flagship Trio` | Fixed `0.10` | OFF | 4.76 / **4.66** / 3.83 | 80% | +$40,561 | +$40,456 (+404.6%) | +$37,431 | **12.81%** | 31.58 | 10 |
| **7** | `Sniper Convex Penta` | Fixed `0.10` | OFF | 1.72 / **1.71** / 1.74 | **101%** | +$36,677 | +$36,644 (+366.4%) | +$37,932 | 26.68% | 13.73 | **0** |
| **8** | `Sniper Convex Trio` | Fixed `0.10` | OFF | 1.90 / **1.90** / 1.90 | **100%** | +$13,489 | +$13,464 (+134.6%) | +$13,291 | 16.58% | 8.12 | **0** |
| **0** | **`Apex Hybrid` *(default)*** | **Risk `1.0%`** | **OFF** | 2.28 / **2.26** / 2.02 | **89%** | +$73,051 | **+$70,540 (+705.4%)** | **+$59,020** | 11.87% | **59.43** | 13 |
| **0** | `Apex Hybrid` | Risk `1.0%` | 6.0R | 2.32 / **2.30** / 1.87 | 81% | +$66,104 | +$66,871 (+668.7%) | +$49,246 | 11.71% | 57.11 | 9 |
| **1** | **`Flagship Penta`** | **Risk `1.0%`** | **OFF** | 2.74 / **2.72** / 2.24 | 82% | +$46,172 | **+$45,242 (+452.4%)** | +$37,757 | **9.60%** | 47.13 | 14 |
| **1** | `Flagship Penta` | Risk `1.0%` | 6.0R | 2.77 / **2.78** / 2.14 | 77% | +$41,703 | +$42,780 (+427.8%) | +$32,500 | **9.16%** | 46.70 | 11 |
| **2** | `Flagship Trio` | Risk `1.0%` | OFF | 3.44 / **3.38** / 2.74 | 80% | +$24,602 | +$24,530 (+245.3%) | +$20,004 | **8.31%** | 29.52 | 11 |
| **2** | `Flagship Trio` | Risk `1.0%` | 6.0R | 3.41 / **3.32** / 2.59 | 76% | +$23,237 | +$23,372 (+233.7%) | +$19,244 | 8.47% | 27.59 | 11 |
| **7** | `Sniper Convex Penta` | Risk `1.0%` | OFF | 1.47 / **1.47** / 1.48 | **101%** | +$69,241 | +$69,042 (+690.4%) | +$70,779 | 42.34% | 16.31 | **1** |
| **7** | `Sniper Convex Penta` | Risk `1.0%` | 6.0R | 1.47 / **1.47** / 1.51 | **103%** | +$69,241 | +$69,042 (+690.4%) | +$75,197 | 42.34% | 16.31 | **1** |
| **8** | `Sniper Convex Trio` | Risk `1.0%` | OFF / 6R | 1.70 / **1.70** / 1.70 | **100%** | +$12,276 | +$12,270 (+122.7%) | +$12,394 | 18.82% | 6.52 | **1** |

### 3B. Toàn Bộ 20/20 Chiến Lược — MT5 `Model=4` 2026 (`Cap = OFF`, Mốc Chuẩn `100 ms` + Suy Hao `10 ms → Random`)

| ID | Nhóm | Chiến lược | Mã | Lệnh | Hold | Fixed `0.10` Net (`PF`) | Risk `1.0%` Net (`PF`) | EqDD% (`1%`) | Calmar (`1%`) | PF Ret% (`10→Rnd`) | Warns (`Rnd`) |
|---:|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **0** | **`[HYBRID]`** | **Apex Hybrid *(default)*** | XAUUSD+ | 1,167 | 8.0h | **+$61,064 (3.13)** | **+$70,540 (2.26)** | 11.87% | **59.43** | **89%** | 13 |
| **1** | `[FLAGSHIP]` | Flagship Penta | XAUUSD+ | 948 | 7.4h | +$54,224 (3.47) | **+$45,242 (2.72)** | 9.60% | 47.13 | 82% | 14 |
| **2** | `[FLAGSHIP]` | Flagship Trio | XAUUSD+ | 551 | 8.9h | +$40,456 (4.66) | +$24,530 (3.38) | 8.31% | 29.52 | 80% | 11 |
| **3** | `[FLAGSHIP]` | ComboSafe Clean | XAUUSD+ | 263 | 5.0h | +$25,947 (6.48) | +$9,620 (4.94) | 4.92% | 19.55 | 83% | 3 |
| **4** | `[FLAGSHIP]` | HiWR v2 | XAUUSD+ | 246 | 2.5h | +$10,089 (2.80) | +$4,858 (2.61) | 6.04% | 8.04 | **99%** | 2 |
| **5** | `[FLAGSHIP]` | Reaper Safe | XAUUSD+ | 219 | 8.8h | +$10,525 (3.63) | +$4,734 (3.16) | 5.73% | 8.26 | 80% | 14 |
| **6** | `[FLAGSHIP]` | Titan H1 Breakout | XAUUSD+ | 71 | 28m | +$4,091 (2.76) | +$1,826 (2.71) | **2.68%** | 6.81 | 70% | 0 |
| **7** | `[SNIPER]` | Sniper Convex Penta | XAUUSD+ | 589 | 10.7h | +$36,644 (1.71) | **+$69,042 (1.47)** | 42.34% | 16.31 | **101%** | 1 |
| **8** | `[SNIPER]` | Sniper Convex Trio | XAUUSD+ | 235 | 6.0h | +$13,464 (1.90) | +$12,270 (1.70) | 18.82% | 6.52 | **100%** | 1 |
| **9** | `[ATR-ADAPT]` | UBS-ATR Strict | XAUUSD+ | 324 | 1.0h | +$14,060 (2.71) | +$5,808 (2.69) | 4.77% | 12.18 | **100%** | 5 |
| **10** | `[ATR-ADAPT]` | UBS-ATR Active | XAUUSD+ | 504 | 35m | +$16,755 (2.27) | +$5,942 (2.20) | 5.00% | 11.88 | **102%** | 6 |
| **11** | `[SWING]` | Iron Stops | XAUUSD+ | 86 | 1.3d | +$6,967 (1.33) | +$2,523 (1.52) | 8.10% | 3.11 | **95%** | 0 |
| **12** | `[SWING]` | Trend Pullback ATR | XAUUSD+ | 97 | 16.4h | +$12,553 (2.25) | +$8,444 (2.27) | 14.20% | 5.95 | **98%** | 14 |
| **13** | `[MULTI]` | US Index D1 RSI(2) MR | NAS100 | 12 | 5.3d | -$19 (0.95) | -$19 (0.95) | 2.35% | -0.08 | **102%** | 0 |
| **14** | `[MULTI]` | Crypto H4 Donchian CTA | BTCUSD | 45 | 3.5d | +$1,907 (1.36) | +$528 (1.25) | 8.37% | 0.63 | **101%** | 0 |
| **15** | `[MULTI]` | Global D1 Donchian CTA | NAS100 | 11 | 15.2d | -$343 (0.58) | -$343 (0.58) | 6.82% | -0.50 | **102%** | 0 |
| **16** | `[LEGACY]` | Breakout Duo | XAUUSD+ | 268 | 4.9h | +$25,991 (6.49) | +$9,632 (4.95) | 5.03% | 19.15 | 84% | 2 |
| **17** | `[LEGACY]` | Breakout Matrix | XAUUSD+ | 702 | 4.4h | +$55,591 (5.61) | +$93,963 (2.70) | 25.37% | 37.04 | 88% | 16 |
| **18** | `[SCALP!]` | *H1 Pivot Scalper* | XAUUSD+ | 796 | **2m** | +$22,807 (5.33) | +$4.03M* (4.94) | 10.82% | — | **73%** | **109** |
| **19** | `[SCALP!]` | *Triple Pivot Scalper* | XAUUSD+ | 1,214 | **22m** | +$17,860 (3.64) | +$3.15M* (2.63) | 11.81% | — | 87% | **208** |

*\*Số liệu lãi kép cực đoan của 2 bản `[SCALP!]` chỉ xảy ra trong năm biến động mạnh 2026; Fixed `0.10` lot và bảng 6 năm Stress `2.0×` bên dưới cho thấy edge thực yếu và dễ sụp đổ khi độ trễ/spread tăng.*

---

## 4. Bảng Backtest 6 Năm Exness Real Ticks (`2021–2026`, `Cap = OFF` — Base `1.0×` & Stress `2.0×`)

> Nguồn single-source: [`qn_v124_engine_lab.py`](research/lab/phase9/scripts/qn_v124_engine_lab.py) → [`v124_all20_6yr_matrix.txt`](research/lab/phase9/results/v124_all20_6yr_matrix.txt).

| ID | Chiến lược | Mã | Lệnh (`m≥`) | Hold | WR% | R:R | **Base NetR** | Base PF / DD / Cal | **Stress 2× NetR** | S2× PF / Cal | Stag | PosM% | `ρ`(Penta) | 6-Yr Split Base (21..26) | Y+ (1×/2×) |
|---:|---|---|---:|---:|---:|---:|---:|---|---:|---|---:|---:|---:|---|---|
| **0** | **`Apex Hybrid` *(default)*** | XAU | 7,976 (`39`) | 8.6h | 71.0% | 0.69 | **+930.5R** | 1.68 / 31.8R / **4.88** | **+712.3R** | 1.50 / **3.31** | **130d** | 73.6% | +0.85 | +86/+104/+129/+103/+244/+266 | **6/6 · 6/6** |
| **1** | **Flagship Penta** | XAU | 5,254 (`25`) | 4.1h | 84.3% | 0.36 | **+619.4R** | 1.96 / 24.8R / **4.16** | **+453.3R** | 1.65 / **2.26** | 236d | 76.4% | +1.00 | +78/+69/+72/+72/+143/+187 | **6/6 · 6/6** |
| **2** | **Flagship Trio** | XAU | 3,424 (`16`) | 6.0h | 85.3% | 0.37 | **+445.1R** | 2.13 / 14.4R / **5.17** | **+344.9R** | 1.81 / **2.61** | 186d | 70.8% | +0.92 | +68/+34/+70/+57/+90/+127 | **6/6 · 6/6** |
| **3** | ComboSafe Clean | XAU | 1,442 (`0`) | 6.9h | 84.9% | 0.42 | +206.5R | 2.34 / 11.4R / 3.01 | +168.8R | 2.03 / 2.29 | 212d | 70.8% | +0.70 | +22/+16/+22/+22/+61/+64 | **6/6 · 6/6** |
| **4** | HiWR v2 | XAU | 1,172 (`3`) | 4.3h | 82.3% | 0.39 | +135.4R | 1.81 / 8.9R / 2.52 | +102.3R | 1.57 / 1.40 | 260d | 68.1% | +0.55 | +4/+15/+18/+16/+46/+36 | 6/6 · 5/6 |
| **5** | Reaper Safe | XAU | 1,539 (`10`) | 5.8h | 87.0% | 0.33 | +187.1R | 2.19 / 14.2R / 2.20 | +139.1R | 1.83 / 1.21 | 305d | 62.5% | +0.72 | +35/+14/+39/+29/+25/+45 | **6/6 · 6/6** |
| **6** | Titan H1 Breakout | XAU | 443 (`2`) | 3.6h | 80.4% | 0.39 | +51.5R | 1.61 / 4.3R / 2.01 | +36.9R | 1.41 / 1.31 | 216d | 75.0% | +0.49 | +11/+4/+9/+6/+5/+18 | **6/6 · 6/6** |
| **7** | **Sniper Convex Penta** | XAU | 4,877 (`8`) | 20.1h | 32.6% | **2.94** | **+1,397.4R** | 1.42 / 151.1R / 1.54 | **+1,186.2R** | 1.35 / 1.15 | 286d | 65.3% | +0.42 | -15/+232/+163/+227/+422/+369 | 5/6 · 5/6 |
| **8** | **Sniper Convex Trio** | XAU | 2,722 (`8`) | 17.2h | 45.3% | 1.74 | **+622.2R** | 1.44 / 64.7R / 1.60 | **+518.0R** | 1.35 / 1.25 | 200d | 62.5% | +0.44 | +16/+69/+113/+63/+203/+158 | **6/6 · 6/6** |
| **9** | UBS-ATR Strict | XAU | 1,830 (`0`) | 38m | 82.5% | 0.36 | +174.4R | 1.69 / 19.9R / 1.46 | +108.4R | 1.39 / 0.81 | 286d | 73.6% | +0.60 | +10/+35/+2/+14/+53/+60 | 6/6 · 4/6 |
| **10** | UBS-ATR Active | XAU | 3,160 (`12`) | 39m | 77.9% | 0.40 | +152.8R | 1.42 / 23.8R / 1.07 | +61.1R | 1.15 / 0.22 | 413d | 70.8% | +0.55 | +2/+33/-11/+13/+54/+62 | 5/6 · 3/6 |
| **11** | **Iron Stops** | XAU | 486 (`1`) | 1.9d | 32.7% | **3.39** | +172.7R | 1.65 / 14.7R / 1.96 | +141.8R | 1.50 / 1.51 | 187d | 62.5% | +0.29 | +17/+28/+19/+25/+43/+42 | **6/6 · 6/6** |
| **12** | *Trend Pullback ATR* | XAU | 795 (`4`) | 11.2h | 37.4% | 1.91 | +57.0R | 1.14 / 62.0R / 0.15 | +20.7R | 1.05 / 0.04 | 1688d | 51.4% | +0.13 | -9/-7/-31/+34/+25/+44 | 3/6 · 3/6 |
| **13** | US Index D1 RSI(2) MR | USTEC | 57 (`0`) | 5.0d | 57.9% | 1.27 | +8.2R | 1.74 / 1.9R / 0.71 | +7.8R | 1.70 / 0.66 | 532d | 27.8% | **-0.00** | +3/-1/+3/+2/+2/+1 | 5/6 · 5/6 |
| **14** | Crypto H4 Donchian CTA | BTC | 247 (`0`) | 4.0d | 50.2% | 1.23 | +28.3R | 1.24 / 9.6R / 0.49 | +23.5R | 1.19 / 0.39 | 310d | 48.6% | **-0.03** | +5/+2/+12/+6/+2/+2 | **6/6 · 6/6** |
| **15** | Global D1 Donchian CTA | USTEC | 56 (`0`) | 21.7d | 57.1% | 1.12 | +11.8R | 1.49 / 5.0R / 0.39 | +11.4R | 1.47 / 0.38 | 442d | 36.1% | **+0.03** | -2/+2/+4/+6/+2/-0 | 4/6 · 4/6 |
| **16** | Breakout Duo | XAU | 1,471 (`0`) | 6.9h | 84.7% | 0.41 | +204.4R | 2.29 / 11.4R / 2.98 | +166.2R | 1.98 / 2.18 | 212d | 70.8% | +0.70 | +22/+15/+21/+21/+60/+65 | **6/6 · 6/6** |
| **17** | Breakout Matrix | XAU | 3,510 (`5`) | 7.6h | 76.8% | 0.62 | +720.8R | 2.06 / 46.7R / 2.57 | +534.6R | 1.71 / 1.35 | 297d | 58.3% | +0.49 | +79/+117/+25/+65/+259/+176 | 6/6 · 5/6 |
| **18** | *H1 Pivot Scalper* | XAU | 3,928 (`24`) | 57m | 73.8% | 0.46 | +193.2R | 1.31 / 61.7R / 0.52 | +35.6R | 1.05 / 0.06 | 806d | 62.5% | +0.46 | +14/+45/-18/+24/+68/+60 | 5/6 · 4/6 |
| **19** | *Triple Pivot Scalper* | XAU | 8,194 (`83`) | 1.4h | 47.9% | 1.09 | -2.3R | 1.00 / 253.7R / 0.00 | **-390.8R** | **0.75 / -0.11** | 2166d | 37.5% | +0.17 | -52/-39/-84/-51/-9/+232 | 1/6 · 1/6 |

---

## 5. 23 Input Thương Mại, Bộ Lịch `HolidayGuard`, Rào Chắn `<1%` Trade Idea & 3 Preset Production Tinh Gọn (`ea/QuantumNeon/presets/*.set`, UTF-16LE BOM + CRLF)

| Preset | Enum (`v1.26`) | Risk% | RiskCap | SameDirCap | Daily / MaxDD | Holiday | Weekend | Kết quả MT5 `v1.26` (`Model=4`, `2026.01.02–12.29`) |
|---|---:|---:|---:|---:|---|---|---|---|
| **`QuantumNeon_Personal_MaxProfit.set`** | **`0` (Apex Hybrid)** | **`1.00%`** | `OFF` | `OFF (0.0)` | `OFF` | **`true`** | `false` | `$10k`: `+$61,616.71 (+616.2%)` (`100ms`, `PF 2.23`, `EqDD 9.10%`, 100% khớp `v1.25`) · `HolH=0`, `Crit=0` |
| **`QuantumNeon_FTMO_Challenge_FastPass.set`** *(Chặng 1 `$100K`)* | **`0` (Apex Hybrid)** | **`0.50%`** | **`5.0R`** | `OFF (0.0)` | **`3.8% / 8.0%`** | **`true`** | `false` | `$100k`: **P1 `10td` (17cd), P2 `4td` (5cd)** · `+$189,748 (+189.8%)` (`100ms`, `PF 2.48`, `EqDD 5.40%`, `WDay 2.76%`) · `+$177,409` (`Rnd`, `WDay 3.81%`) · `PeakReq/Day 261`, `Crit=0` |
| **`QuantumNeon_FTMO_Funded_Safe1Pct.set`** *(Chặng 2 `$100K`)* | **`1` (Flagship Penta)** | **`0.30%`** | **`3.0R`** | **`0.85%`** | **`3.5% / 7.5%`** | **`true`** | **`true`** | `$100k`: `+$18,005 (+18.0%)` (`100ms`, `PF 3.85`, `EqDD 2.02%`, `WDay 0.78%`) · `+$16,285` (`Rnd`) · **`OpenSD=0.93% (<1%)` · `CmtSD=0.93%` · `PeakReq/Day 85` · `Wknd=0` · `HolH=0` · `Crit=0`** |

- **Toàn bộ 23 Input:** `InpStrategy (0..19, default=0 Apex Hybrid)`, `InpLotMode`, `InpFixedLot`, `InpRiskPercent (1.0)`, `InpDailyLossPct` (CE(S)T Prague), `InpMaxDrawdownPct`, `InpWeekendClose`, **`InpHolidayGuard (true)`**, `InpMaxTotalPos`, `InpAllowOverlap`, `InpPortfolioRiskCap (0.0 OFF)`, `InpGlobalRiskCap`, **`InpMaxSameDirRiskPct (0.0 OFF / 0.85% FTMO Funded)`**, `InpNewsFilter`, `InpNewsImpact`, `InpNewsBeforeMin`, `InpNewsAfterMin`, `InpTesterGmt`, `InpMaxSpreadPoints`, `InpSlippagePoints`, `InpMagic (909, +0..+95)`, `InpShowDashboard`, `InpShowSignals`.
- **Cơ chế `InpMaxSameDirRiskPct` (`Exec.mqh` — 0% ảnh hưởng khi `= 0.0`):** Trước mọi lệnh `Market / Stop / Limit / Async` trên tất cả 20 chiến lược, tính tổng rủi ro thực tế (`Open non-BE+` + `Pending cùng chiều` + `Async in-flight`) chia cho `MathMin(Balance, Equity)`. Nếu vượt trần (ví dụ `0.85%`), tự động thu nhỏ lot vừa khít ngân sách còn lại (chặn lệnh vụn `< 25%` kích thước gốc) hoặc chặn đặt thêm; kèm `BL_TrimExcessSameDirRiskPendings()` hủy bớt pending xa giá nhất nếu equity giảm. Đảm bảo toán học tổng rủi ro mỗi Trade Idea luôn `< 1.0%` kể cả khi spike khớp sạch pending!
- **Cơ chế `HolidayGuard.mqh` (0 hardcode năm, hoạt động cho `2020..2099`, cache O(1) theo ngày UTC):**
  - Tự tính hằng năm bằng thuật toán chuẩn (Howard Hinnant epoch-day, Anonymous Gregorian Computus cho Easter/Good Friday, Nth/Last weekday, Observed Weekday Shift + cross-year `Sat Jan 1 -> Fri Dec 31`).
  - **Lớp 1 (`InpWeekendClose=true`):** Kết hợp giờ đóng phiên sàn `SymbolInfoSessionTrade()` với giờ đóng sớm thuật toán (lấy mốc sớm hơn trừ đệm 25–35 phút) trên mọi thứ Sáu đóng sớm (Black Friday, Juneteenth Fri, Jul 3/4 Fri, NYE Fri) và ngày trước lễ đóng cửa trọn ngày (Maundy Thu trước Good Friday, Xmas Eve / Thu 23/12, NYE) → đảm bảo **`WeekendsHeld = 0` & `HolidayHeld = 0`**.
  - **Lớp 2 (`InpHolidayGuard=true`):** Chặn mở lệnh mới & hủy pending chờ khớp trong cửa sổ thanh khoản chết (Noel `24/12` 14:00 UTC → hết `26/12`, Tết Tây `31/12` 14:00 UTC → hết `01/01`/Obs, Good Friday, Thanksgiving `14:00 UTC` → hết Black Friday, chiều lễ liên bang Mỹ), giữ nguyên quản lý SL/BE/Trail cho lệnh đang mở.
  - **Miễn trừ Crypto 24/7 (`QN_IsCrypto247()`):** Tự nhận diện qua phiên Thứ Bảy `>= 12h` hoặc `SECTOR_CURRENCY_CRYPTO` (0 hardcode tên mã) để không áp lịch lễ Mỹ/CME lên Crypto, đồng thời tự nới trần spread `SniperConvexEngine` lên `0.25%` riêng cho Crypto (`ETHUSD` Q4 2026: `63` lệnh, `PF 2.05`, `+14.8%`, `Crit=0`; giữ nguyên `0.06%` trên Vàng/FX/Index).
