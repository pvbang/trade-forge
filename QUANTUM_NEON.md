# Quantum Neon v1.23 — EA đa chiến lược, đa thị trường & Sniper Convex chuẩn Production (Multi-Asset MT5)

> EA: **Quantum Neon v1.23** — file chính `ea/QuantumNeon/Quantum Neon v1.23.mq5` (**20 chiến lược tinh hoa `0..19`**, **21 input chuẩn thương mại** gồm `InpWeekendClose`, **6 preset production UTF-16LE** trong `presets/`; các bản cũ `v1.06..v1.22` lưu trong `ea/QuantumNeon/versions/`).
> **v1.23 Phase 9 "Sniper Convex" Release** bổ sung động cơ High-R:R bất đối xứng hoàn toàn mới (`SniperConvexEngine.mqh`, magic `+84..+88`, gồm 5 sub-engine trực giao `S1/S3/S4/S5/S6`) qua 3 chế độ mới: **Enum 17 (`Sniper Convex Trio`)**, **Enum 18 (`Sniper Convex Penta`)**, và **Enum 19 (`Apex Hybrid`)** — đã qua toàn bộ **Convex Robustness Gate 6 năm** (`5/5 PASS` Lookahead, `5/5 16/16` 2D Plateau, `p=0.0000` Fill-TS MC 1,000×, `8/8` WFO), kiểm chứng MT5 `Model=4` Real Ticks (`0ms / 100ms / Random`, `$1k / $10k`, `BTCUSD`, `0 CritErrors`, **0% regression** đến từng cent trên `Flagship Penta` & `Iron Stops`), độ trễ `OnTick()` **`0.199–0.307 µs/tick`**, và subagent độc lập kiểm toán đạt **`0 CRITICAL, 0 HIGH, 0 MEDIUM, 0 LOW`** (xem **§19** và `research/lab/phase9/PHASE9_LOG.md`).

## 1. Cấu trúc (v1.22)

```
ea/QuantumNeon/
  Quantum Neon v1.22.mq5     EA chính (17 chiến lược enum 0..16, 21 input, Single-Pass OnTick, FTMO CE(S)T Guard + Weekend Close, news filter, Global BE+-aware risk cap)
  Quantum Neon v1.22.ex5     bản compile sẵn (0 err/0 warn, đồng bộ sang versions/ và MT5 MQL5/Experts/)
  Exec.mqh                   tầng thực thi: SQnTickSnap, BL_IsOwnMagic, static spec cache, CLOSEONLY mode, TOO_MANY_REQUESTS circuit breaker + live rate guard, broker-agnostic weekend cutoff, crash-safe virtual SL/TP
  StratUtil.mqh              helper dùng chung: O(1) cached UTC/CE(S)T clock & QN_BarTimeCached, Single-Pass QN_SnapBuild, Global/Local BE+-aware PortfolioRiskCap, QN_SuTrailTick với khôi phục MFE sau restart
  DailyVol.mqh               tổng hợp D1 UTC từ M5 (không lookahead, tự backfill M5 gap khi reconnect): ATR14 D1 + median 250
  NewsFilter.mqh             bộ lọc tin tức Native MT5 Economic Calendar (chạy hoàn toàn trên OnTimer, 0 WebRequest)
  CoreEngine.mqh             kênh breakout M15 % giá + F90 (bitmask retry 2 chiều, live async expiry fix, O(1) tick protect)
  ReaperEngine.mqh           Reaper Safe Multi-Pivot H1 (O(N) monotonic stack M1, khôi phục MFE sau restart, VirtSL dedup, magic +52..+59)
  TitanEngine.mqh            Titan H1 Breakout % giá (chặn re-entry sau friCut, khôi phục lock arm sau restart, magic +51)
  UbsAtrEngine.mqh           UBS-ATR Strict & Active (vá lỗi cold-start 24h & cấm nới SL BE+ khi restart, live async rescan, magic +30..+32)
  ScalpEngine.mqh            H1 Pivot Scalper (Hoggy, vá lỗi đơn vị backoff µs, magic +36..+44/+50) & Triple Pivot Scalper (UBS, BL_NormPrice, magic +78..+80)
  TrendEngine.mqh            Trend Pullback ATR (khôi phục initial SL từ DEAL_SL, clean handle release, magic +0)
  IronEngine.mqh             Iron Stops (Swing High-RR, Phase 8 v3, magic +77)
  MultiAssetEngine.mqh       Phase 8 Multi-Asset Diversifiers (khôi phục cooldown 24h/48h lazy khi reconnect, bounded transient retry, magic +81..+83)
  SniperConvexEngine.mqh     Phase 9 Sniper Convex Suite (5 sub-engine S1/S3/S4/S5/S6: Core750 Stop, G-Host H1 Swing, Dual TrendPB 1:8, Dynamic Range Bar 0.15*ATR_D1 E3 Runner, 1-Active-Pending Limit EMA20 1:8; magic +84..+88)
  Dash.mqh                   HUD CCanvas (QN_VER v1.23, hash đủ status/lotInfo, giải phóng mảng BMP, 0 µs khi tắt)
  SignalFx.mqh               lớp vẽ tín hiệu lên chart với slot-cached Dirty-Flag Diffing (0 µs khi tắt)
  assets/                    avatar & nút toggle HUD nhúng #resource
  versions/                  lưu trữ lịch sử .ex5 (v1.06 .. v1.22)
  build.py                   build script: sync → DATA/MQL5/Experts/QuantumNeon → compile bản mới nhất (0 err/0 warn) → deploy repo + versions/ + MQL5/Experts/
presets/                     đúng 2 preset production .set chuẩn UTF-16LE (BOM + CRLF): QuantumNeon_Personal_MaxProfit.set & QuantumNeon_Prop_FTMO.set
research/lab/                workspace nghiên cứu định lượng Phase 1–8 & báo cáo kiểm toán AUDIT_v122_REPORT.md
```

**Build:** `python ea/QuantumNeon/build.py`

## 2. Danh sách 17 Chiến lược (`ENUM_QN_STRATEGY`, v1.21)

### Nhóm A — 8 Chiến lược Flagship (`0..7`)

| Enum | Tên thương mại | Engine | Magic offset | Logic tóm tắt |
|---|---|---|---|---|
| **0** | **Flagship Penta (All-5 Max Profit) *(default)*** | `SuperCore` + `Reaper` + `Titan` + `UBS-ATR Strict` | `+3,+4,+10,+13`, `+30..+32`, `+51`, `+52..+59` | Tổ hợp 5 động cơ non-scalp chống trùng kênh (bỏ `HW_1500` trùng 96.5%, dedup `HW_500` + `UBS-ATR Strict`): **+639.0R (+106.5R/yr)** Base / **+463.9R** Stress 2×, `6/6` năm dương; MT5 2026: **+452.4%** (Personal) & **+40.65% / EqDD 2.55% / Daily 1.04%** (FTMO) |
| **1** | **Flagship Trio (ComboSafe+Reaper+Titan)** | `Core` + `Reaper` + `Titan` | `+3,+4,+10`, `+51`, `+52..+59` | Tổ hợp 3 engine **KHÔNG scalping**, tương quan thấp (`ρ=0.22–0.28`), DD siêu thấp |
| **2** | **ComboSafe Clean (Core 3ch, Non-Scalp)** | `CoreEngine` | `+3, +4, +10` | 3 kênh breakout M15 % giá + F90 M15 (đã cắt kênh `F90H4` lỗ); BE-lock nhanh `+0.15%` |
| **3** | **HiWR v2 (Core 2ch, Low DD)** | `CoreEngine` | `+12, +13` | 2 kênh M15 (`N=1500/500`), `SL90 $24.8`, `MaxCL=2` trên MT5 2026 |
| **4** | **Reaper Safe (Multi-Pivot H1)** | `ReaperEngine` | `+52..+59` | 4 nhóm pivot H1 an toàn vốn nhỏ (`Groups 2/3/4/7`, `SL90 ≤ $40.9`), quét theo giờ H1, 2 tầng BE/Trail |
| **5** | **Titan H1 Breakout (% Price, Low DD)** | `TitanEngine` | `+51` | Breakout pivot H1 24/26, `SL 0.50% / TP 0.33%`, khóa lãi M1-close (`+0.13% → +0.0335%`), đóng thứ 6 theo US-DST |
| **6** | **UBS-ATR Strict (XAU, 6/6 Yrs, Low DD)** | `UbsAtrEngine` | `+30..+32` | 3 nhóm pivot H1/M30 chuẩn hóa `ATR_D1`, lọc cứng `ATR_D1 ≥ median 250 ngày` |
| **7** | **UBS-ATR Active (XAU, Soft250, Zero Drought)** | `UbsAtrEngine` | `+30..+32` | Như `UBS-ATR Strict` nhưng hạ risk `0.40×` dưới `median 250` khi `ATR/spread ≥ 100` → hết nghẽn tháng 7–8–10 |

### Nhóm B — 6 Chiến lược Legacy & High-RR (`8..13`)

| Enum | Tên thương mại | Engine | Magic offset | Logic tóm tắt |
|---|---|---|---|---|
| **8** | **H1 Pivot Scalper** | `ScalpEngine` (Hoggy) | `+36..+44, +50` | 10 slot breakout pivot H1, tối ưu live-scalper; cực mạnh ở chế độ trend/high-vol 2025–2026 |
| **9** | **Triple Pivot Scalper (H1/M30)** | `ScalpEngine` (UBS) | `+78..+80` | 3 nhóm pivot H1/H1/M30, trail `$0.8×scale`, NFP flatten |
| **10** | **Breakout Matrix (6 ch + F90)** | `CoreEngine` | `+2..+5, +12..+13, +16` | 6 kênh breakout M15 % giá + 1 kênh F90 M15 |
| **11** | **Breakout Duo (2 + 2 F90)** | `CoreEngine` | `+3, +4, +10, +11` | 2 kênh breakout de-overlap + 2 kênh F90 (M15/H4) |
| **12** | **Trend Pullback ATR (H1/M15)** | `TrendEngine` | `+0` | H1 EMA50/100 bias + M15 EMA20 pullback reclaim (12–20 UTC), trail 2.5×ATR |
| **13** | **Iron Stops (Swing High-RR)** | `IronEngine` | `+77` | Bản tinh gọn duy nhất (Phase 8 v3): `16:00 UTC` + Dual H4/D1 EMA20/50 + `SL 2.0×ATR(H1)` / `TP 4.0R` + `BE +1.5R` + trail `1.2R` khóa `>=+1.0R` từ `+2.5R` (**6/6 năm dương kể cả Stress 2×**) |

### Nhóm C — 3 Chiến lược Đa Thị Trường (Phase 8 Multi-Asset Diversifiers, `14..16`)

| Enum | Tên thương mại | Engine | Magic offset | Thị trường khuyến nghị & Logic tóm tắt |
|---|---|---|---|---|
| **14** | **US Index D1 RSI(2) MR** | `MultiAssetEngine` | `+81` | `USTEC/NAS100`, `US500`, `US30` — Long-only `D1 Close > EMA200 & RSI(2) <= 10`, `SL 2.0×ATR_D1`, `TP 1.5R`, NO BE, tối đa 5 ngày (giữ `95–98%` PF ở Stress 2×) |
| **15** | **Crypto H4 Donchian CTA** | `MultiAssetEngine` | `+82` | `BTCUSD` (24/7) — H4 Donchian(40) breakout, `SL 2.5×ATR_H4`, **NO TP cap**, `BE +1.0R`, Chandelier `2.5×ATR_H4`, CD 24h (**6/6 năm dương ngay cả ở Stress 2×**) |
| **16** | **Global D1 Donchian CTA** | `MultiAssetEngine` | `+83` | `USTEC/NAS100`, `BTCUSD` — D1 Donchian(20) breakout, `SL 2.0×ATR_D1`, **NO TP cap**, `BE +1.0R`, Chandelier `2.5×ATR_D1`, CD 48h (giữ `99%` PF ở Stress 2×) |

### Nhóm D — 3 Chiến lược Sniper Convex High-R:R (Phase 9, `17..19`)

| Enum | Tên thương mại | Engine | Magic offset | Logic tóm tắt |
|---|---|---|---|---|
| **17** | **Sniper Convex Trio** | `SniperConvexEngine` (`S1+S3+S5`) | `+84, +85, +87` | 3 động cơ Tight-SL + Ultra-TP/Runner trực giao (`Core750 1:8 BE@0.8→+0.15R`, `G-Host H1 24/12 1:10 BE@1.2→+0.15R`, `Dynamic Range Bar 0.15×ATR_D1 Donchian10 E3 Ladder+Chandelier 3.5×ATR15`): **6/6 năm dương kể cả Stress 2.0×** (`+596.8R` Base / `+495.2R` S2×, `Calmar 1.69`, `Stag 206d`, `0W=0`, `WFO 8/8`) |
| **18** | **Sniper Convex Penta** | `SniperConvexEngine` (`S1+S3+S4+S5+S6`) | `+84..+88` | Toàn bộ 5 động cơ High-R:R (thêm `S4` Dual H4+D1 Trend Pullback Pure 1:8 & `S6` 1-Active-Pending Limit @ EMA20 Pure 1:8): **`2.10–2.23` lệnh/ngày**, `RR_all 3.0× (RR_sig 5.3×)`, `MaxW 16.5R`, **`+1,307R..+1,397R`** Base / `+1,109R..+1,186R` S2×, `WFO 8/8`, `0W=0` |
| **19** | **Apex Hybrid** | `Flagship Penta` + `0.5× Sniper Trio` | `+3..+59`, `+84,+85,+87` | Kết hợp High-WR Intraday (`84%` WR) + Right-Tail Convex (`+8R..+16.5R`, tính `0.50R` trong `PortfolioRiskCap`): giảm mạnh Stagnation (`236d → 152d`), MT5 2026 `$10k 0.5%`: **`+144.3% / PF 2.46 / EqDD 4.19%`** |

## 3. Inputs (21 — Chuẩn thương mại v1.22)

| Nhóm | Input | Mặc định | Ý nghĩa |
|---|---|---|---|
| STRATEGY | `InpStrategy` | `QN_STRAT_FLAGSHIP_PENTA` (0) | 17 chiến lược `0..16` (xem §2) |
| LOT & RISK | `InpLotMode` | `QN_LOT_RISK` (1) | `0` = Fixed lot, `1` = Risk % equity/lệnh |
| | `InpFixedLot` | `0.01` | Lot cố định khi `InpLotMode = Fixed` |
| | `InpRiskPercent` | `1.0` | % rủi ro/lệnh (tài khoản cá nhân chuẩn; FTMO preset đặt `0.30%`) |
| PROP FIRM GUARD | `InpDailyLossPct` | `0.0` | Dừng lỗ ngày % trên Equity thực (reset `00:00 CE(S)T` Prague, nền `MathMax(Balance, Equity)`; `0` = tắt; FTMO preset đặt `3.5%`) |
| | `InpMaxDrawdownPct` | `0.0` | Dừng khi DD từ đỉnh Equity ≥ % (`0` = tắt; FTMO preset đặt `7.5%`) |
| | `InpWeekendClose` | `false` | Ngưng vào lệnh trước 30 phút & đóng sạch vị thế/pending trước 15 phút đóng cửa thứ 6 (`SymbolInfoSessionTrade`, tự bỏ qua crypto 24/7); mặc định `false` (Cá nhân), bật `true` trong `Prop_FTMO.set` |
| POSITION LIMIT | `InpMaxTotalPos` | `0` | Trần tổng vị thế mở toàn EA (`0` = không giới hạn) |
| | `InpAllowOverlap` | `true` | Cho phép xếp tầng nhiều kênh/slot (`true` cần cho Penta/Trio/Core) |
| | `InpPortfolioRiskCap` | `0.0` | Max concurrent portfolio risk in R (`0` = tắt cho Personal MaxProfit; FTMO preset đặt `3.0R`); **loại trừ vị thế đã khóa `BE+`** và tự hủy/chặn pending khi chạm trần |
| | `InpGlobalRiskCap` | `false` | `true` = cộng dồn rủi ro non-BE+ **xuyên toàn bộ các chart/symbol** dùng chung `InpMagic..+95` (bật trong bộ preset `MultiProp`) |
| NEWS FILTER | `InpNewsFilter` | `true` | Bộ lọc tin tức Native MT5 Economic Calendar (tự no-op an toàn trong Tester, chạy thật trên Live/Demo) |
| | `InpNewsImpact` | `QN_NEWS_HIGH_ONLY` (0) | `0` = High impact only, `1` = High + Medium |
| | `InpNewsBeforeMin` | `30` | Số phút tạm ngưng & hủy pending trước giờ ra tin |
| | `InpNewsAfterMin` | `30` | Số phút chờ sau giờ ra tin |
| EXECUTION | `InpTesterGmt` | `QN_TESTER_GMT_VANTAGE_DST` (0) | Múi giờ broker trong Strategy Tester (`0` = Vantage/IC UTC+2/+3 US DST, `1` = Exness UTC+0); Live tự nhận diện |
| | `InpMaxSpreadPoints` | `300` | Chặn vào lệnh khi spread vượt ngưỡng |
| | `InpSlippagePoints` | `50` | Slippage tối đa lệnh market |
| | `InpMagic` | `909` | Base magic (`+0..+95`, 0 trùng lặp giữa toàn bộ 17 chiến lược) |
| DASHBOARD | `InpShowDashboard` | `true` | HUD CCanvas (chỉ live & visual tester; non-visual tester tự động bỏ qua) |
| | `InpShowSignals` | `true` | Vẽ tín hiệu lên chart (chỉ live & visual tester; non-visual tester tự động bỏ qua) |

Các tham số nội bộ của từng engine (`TITAN_*`, `REAPER_*`, `UBSA_*`, `IRON_*`, `QN_TR_*`) là hằng số `#define` đã kiểm chứng trong từng file `.mqh`, giúp bảng input giữ gọn đúng 19 tham số chuẩn thương mại.

## 4. Kết quả backtest (Every tick based on real ticks, Execution delay 100 ms, Deposit 10 000, Risk 0.5%/lệnh, 2026.01.01→12.24, MT5 Tester; bảng dưới là baseline lịch sử các phiên bản trước; **kết quả mới nhất v1.11 (trail theo R + xác suất entry sizing + đa vị thế) xem §9.8**; các bảng nhiều năm §9.4, §9.6, §9.7)

| Chiến lược | Lệnh | Net (compounding) | PF | WR | EqDD |
|---|---|---|---|---|---|
| **H1 Pivot Scalper** (default) | 808 | +1 443 045,76 | 7.47 | 84.53% | 8.72% |
| Triple Pivot Scalper | 1.200 | +165 004,85 | 3.23 | 79.50% | 5.81% |
| Breakout Matrix | 707 | +21 790,67 | 3.00 | 86.28% | 13.63% |
| Breakout Duo | 267 | +3 196,50 | 4.50 | 91.39% | 2.33% |
| Trend Pullback ATR | 106 | +3 209,37 | 2.55 | 50.00% | 2.80% |
| H1 Pivot Swing (v1.02) | 104 | +2 561,62 | 2.17 | 53.85% | 4.82% |
| **Trend DCA (v1.03)** | 255 | +2 919,23 | 2.01 | 81.18% | 7.15% |
| **UT Bot DCA (v1.05, chart M5, add theo trend+signal)** | 1.167 | +833,75 | 1.10 | 65.55% | 9.46% |
| **Iron Stops (v1.10)** | 119 | +2 392,90 | 1.74 | 36.13% | 5.11% |
| **DeMark TD Continuation (v1.10)** | 250 | +5 158,47 | 1.70 | 45.60% | 12.19% |
| **Market Maker Sweep (v1.10)** | 198 | +5 414,77 | 1.76 | 38.89% | 9.96% |
| **Pivot & Key Levels (v1.10)** | 469 | +3 206,85 | 1.20 | 33.26% | 19.91% |

- **Ghi chú UT Bot DCA:** UT Bot DCA chạy theo khung chart đang mở nên dòng trong bảng trên đo trên chart **M5** (các chiến lược khác đo trên M15); xem mục ngay dưới cho kiểm chứng theo từng khung. H1 Pivot Scalper vẫn là chiến lược chủ lực (mặc định, PF/DD tốt nhất); Trend DCA/UT Bot DCA là bổ sung cho mục tiêu nhiều lệnh/volume.
- **Parity v1.02 (chạy lại v1.03 đúng cùng điều kiện, preset Risk 0.5%):** H1 Pivot 808 lệnh, +1 443 045,76, PF 7.47, WR 84.53%, DD 8.72% (exact); Triple Pivot 1 200, +165 004,85, PF 3.23, WR 79.50%, DD 5.81% (exact); Breakout Matrix 707, +21 790,67, PF 3.00, WR 86.28%, DD 13.63% (exact); Breakout Duo 267, +3 196,50, PF 4.50, WR 91.39%, DD 2.33% (exact); Trend Pullback 106, +3 209,37, PF 2.55, WR 50.00%, DD 2.80% (exact); H1 Pivot Swing 104, +2 561,62, PF 2.17, WR 53.85%, DD 4.82% (exact). Không có thay đổi hành vi nào trên 6 chiến lược cũ. Lưu ý: v1.03 sửa lại `InpStrategy` trong toàn bộ preset cho khớp thứ tự enum mới (H1 Pivot=0, Triple Pivot=1, Breakout Matrix=2, Breakout Duo=3) — trước đó HEAD đã đổi thứ tự enum nhưng preset còn mang số cũ nên sẽ trỏ nhầm chiến lược — và thêm 2 preset Trend DCA.
- **Trend DCA (v1.03) — kiểm chứng nhiều năm / nhiều mức delay / nhiều năm M1:**
  - 2026 real ticks delay 100 ms: 255 lệnh (100 basket), +2 919,23 (+29,19%), PF 2.01, WR 81.18%, EqDD 7.15% ($756,83); worst lệnh −182,40$, worst basket −579,37$ (equity stop); 88% basket có lãi.
  - 2026 real ticks delay 150 ms: 254 lệnh, +2 861,57 (+28,62%), PF 1.99, WR 81.10%, EqDD 7.14%.
  - 2025 real ticks delay 100 ms: 269 lệnh (113 basket), +1 273,28 (+12,73%), PF 1.97, WR 81.41%, EqDD 4.77%; worst basket −192,50$; 85% basket có lãi.
  - 2025 real ticks delay 150 ms: 269 lệnh, +1 272,01, PF 1.96, WR 81.41%, EqDD 4.77%.
  - M1 (OHLC 1 phút) delay 100 ms: 2026: 241 lệnh, +2 809,71, PF 2.10, DD 8.40%; 2025: 257, +980,79, PF 1.78, DD 3.01%; 2024: 396, +684,08, PF 1.35, DD 4.86%; 2023: 400, +1 081,75, PF 1.98, DD 3.24%; 2022: 435, +303,79, PF 1.15, DD 4.90% → dương ở cả 5 năm (2022–2026), PF ≥ 1.15.
  - Robustness quanh cấu hình cuối (lân cận ± bước grid 0.35–0.45, SL 2.75–3.25, TP 0.9–1.1, hệ số lot 1.4–1.6, strength 0.4–0.6, session 12–14 UTC): tất cả đều dương ở 2026–2025–2024–2023 (PF 1.2–2.6) → vùng tham số ổn định, không phải spiky.
  - "DCA chữa sai lầm": 2026 real ticks có 100 basket: 28 vào 1 lớp, 37 vào 2 lớp, 7 vào 3, 8 vào 4, 20 vào đủ 5 lớp; trong 20 basket 5 lớp có 17 hồi về TP (DCA cứu thành công), 3 chạm equity stop −5% balance. 2025: 113 basket, 40 vào 1 lớp, 34 vào 2, 13 vào 3, 8 vào 4, 18 vào 5 lớp, 0 lần equity stop.
  - **Lưu ý sizing:** ở tài khoản 10 000$ và lot min 0.01, công thức risk của DCA (rủi ro cả basket 5 lớp ≈ 0.5% equity) cho ra base lot < 0.01 nên bị kẹp về lot min 0.01; khi đó rủi ro thực của basket đủ 5 lớp ≈ 3–5% equity (được chặn trần bởi equity stop 5% và SL là 3×ATR(M15) sau worst entry). Với tài khoản lớn hơn (khi base lot ≥ 0.01) sizing scale đúng theo `InpRiskPercent`; tăng `InpRiskPercent` sẽ tăng tỷ lệ lợi nhuận/DD tương ứng.
- **Iron Stops (v1.06b) — logic live EA gốc + bộ lọc robustness (real ticks, Exec. delay 100 ms, period M1, deposit 10k, Risk 0.5%):**
  - **08–12/2026 (đúng giai đoạn EA gốc live):** 52 lệnh, **+965,31 (+9,65%), PF 2.43, WR 73.08%, EqDD 1.70%**. (Baseline chưa lọc — tái hiện đúng 95/95 lệnh EA gốc: 95 lệnh, +1 220,19, PF 1.94, WR 71.58%, EqDD 1.89%; EA gốc default 1% risk: 95 lệnh, +3 196,38, PF 1.96, WR 71.58%, EqDD 4.17%.)
  - **2026 full (2026.01.06→12.24):** 109 lệnh, **+1 456,51 (+14.57%), PF 1.85, WR 67.89%, EqDD 2.21%** (baseline: 232 lệnh, +1 020,53, PF 1.24, WR 60.78%, DD 6.24%).
  - **2025:** 92 lệnh, **+122,20 (+1.22%), PF 1.09, WR 61.96%, EqDD 3.85%** (baseline: 241 lệnh, −1 463,77, PF 0.69, WR 51.45%, DD 18.06%).
  - **2024:** 68 lệnh, **+312,38 (+3.12%), PF 1.28, WR 66.18%, EqDD 3.07%** (baseline: 240 lệnh, −455,53, PF 0.90, WR 58.75%, DD 8.37%).
  - **Bộ lọc v1.06b (bật mặc định, hằng số trong `IronEngine.mqh`):** (1) **H4 trend filter** — chỉ trade khi H4 EMA50/200 cùng hướng (`IRON_H4_TREND 1`); (2) **skip giờ 00:00–01:59 server** (`IRON_SKIP_HOURS 0x03`) tránh rollover/kém thanh khoản; (3) **volatility floor** — span ≥ 0,14% giá mở nến (`IRON_MIN_SPAN_PCT 0.14`) tránh ngày biến động thấp làm SL 1×span quá sát. Tất cả lệnh vẫn giữ nguyên lịch seed theo ngày + direction M15 MACD/SAR gốc + bracket span + aged exit; trade frequency ~70–110 lệnh/năm (≈0,3–0,45/ngày). Đã thử breakeven/trailing/time-exit/weekend-flat/max_pos=1 trong mô phỏng → đều kém hơn hoặc không cải thiện avgR nên không đưa vào.
- **Ghi chú dữ liệu:** tester báo một số ngày thiếu real ticks và tự sinh tick; chạy lại cùng điều kiện cho kết quả lặp lại ổn định (đã kiểm tra lại v1.01/v1.02 khớp từng số). Các mode Gold Beaver khác đều đã đo cùng điều kiện và kém hơn (Dual Breakout +25,3%; HiWR v2 +21,1%; HiWR +15,7%; F90 Twin +9,4%; F90 Dual +4,7%; Duo Plus +34,0%; Beast +106% PF2.2; Triple Breakout +90% PF2.18; Legacy +91,9% PF2.54); Titan/Ghost/Combo Scalper là engine news/momentum ngắn hạn, không phù hợp mục tiêu swing → không đưa vào EA.

- **UT Bot DCA (v1.05) — kiểm chứng thực tế (real ticks, deposit 10k, risk 0.5%; công thức khớp `ea/UTBot.pine`):**

| Chart TF | Năm / delay | Lệnh | Lệnh/ngày (≈250 ngày) | Net | PF | WR | EqDD | Ghi chú |
|---|---|---|---|---|---|---|---|---|
| **M5 (khuyến nghị)** | 2026 d100 | 1.167 | ~4,7 | +833,75 | 1.10 | 65.55% | 9.46% | v1.05 (add chỉ khi `ubDir==bias==basket dir`) |
| **M5** | 2025 d100 | 1.419 | ~5,7 | +1 022,42 | 1.20 | 69.42% | 3.71% | v1.05 |

  - **Thay đổi v1.05 (trend/signal-aligned DCA):** lớp add chỉ được mở khi **cả bias khung lớn (EMA50/200) và UT regime (`ubDir`) vẫn cùng chiều basket** — không còn kiểu DCA thuần đi ngược chiều khi tín hiệu đã đảo. So với v1.04 (chỉ yêu cầu bias): 2025 tăng mạnh (+1 022,42 vs +537,75; PF 1.20 vs 1.07; DD 3,71% vs 9,55%), 2026 giảm lệnh/nợi nhuận (1.167 vs 1.675; +833,75 vs +2 292,31; PF 1.10 vs 1.19; DD tương đương 9,46%) → vẫn dương cả 2 năm với cấu hình chặt hơn.
  - **Dữ liệu v1.04 trước khi siết add (chỉ tham khảo, chưa chạy lại v1.05):** M5 2026 d150 1.671 lệnh/+2 168,55/PF 1.18/DD 10.12%; M5 2025 d150 1.980/+528,45/PF 1.07/DD 9.57%; M1 2026 3.451/+421,48/PF 1.02/DD 18.10%; M1 2025 3.817/−434,35/PF 0.97/DD 12.57%; M15 2026 801/−531,66/PF 0.94; M15 2025 885/−375,82/PF 0.92 → M5 vẫn là khung duy nhất nên dùng; cần chạy lại real ticks nếu đổi khung.
  - **Bộ lọc quan trọng:** phiên 12–20 UTC + ATR14/ATR50≥1.0 là bắt buộc (v1.04 test bỏ phiên trên M5 2025 cho kết quả âm, PF 0.97, DD 17,4%). Gắn chart **M5** cho kết quả tốt nhất; M1/M15 không khuyến nghị.
  - **Auto bias đã kiểm chứng trong Visual Tester (chart M5):** EA tự tính bias trên M30 (và H4 cho bias tầng 2), log `QN UTBOT tf=M5 biasTf=M30 biasTf2=H4 atrSource=1`; v1.05 có thêm chip trạng thái + đường UT trailing stop + level basket/ADD vẽ trực tiếp lên chart.
  - **Parity:** Trend DCA không đổi code path logic trong v1.05 (chỉ ghi thêm mảng `g_dcUbHist` phục vụ vẽ UT, không ảnh hưởng quyết định giao dịch); 6 chiến lược cũ không đổi code path; UT Bot DCA chỉ thêm điều kiện `ubDir==b.dir` cho lớp add (entry giữ nguyên). Signal overlay chỉ chạy ở live/visual, non-visual backtest không tạo object/threshold nào → parity backtest giữ nguyên.

## 5. Dashboard, chart & vẽ tín hiệu (v1.05)

- **HUD v1.05 (viết lại `Dash.mqh`)**: bố cục gọn 376×286 (trước 448×302), typography nhỏ đúng phân cấp (title 13px, value 16px, label 8px), bo góc AA thật + drop shadow mềm trên nền trong suốt ARGB; avatar tròn 40px cắt từ logo gốc với ring gradient cyan→violet; chip phiên bản `v1.05` cạnh wordmark; pill trạng thái `LIVE/LOCKED/STOPPED`; 3 tile EQUITY / DAY P&L / DD TODAY có chấm màu + số định dạng hàng nghìn (`$,`); card POSITIONS hiển thị số open/pending, floating P&L, clock server, trades today + risk; 2 thanh rủi ro DAILY LOSS / MAX DRAWDOWN (bật/tắt, `OFF · worst`); **sparkline equity** 64 mẫu cuối có area fill + delta; bỏ footer khẩu hiệu và các đường kẻ thừa.
- **HUD thu gọn 344×48**: một dải ngang: avatar 32px, wordmark, dot trạng thái + strategy + symbol, equity + % ngày canh phải, nút `+` tròn 24px vẽ sẵn (bitmap `qn_toggle_open/min.bmp`, click qua `CHARTEVENT_OBJECT_CLICK`), không viền glow rối; `FitSize` tự co font nếu số/tiền tệ dài để không bao giờ đè chữ; bấm `−`/`+` đổi ngay và cập nhật số mới.
- **Lưu ý visual tester:** tester tự vẽ deal arrows và trade-level labels của riêng nó ở lớp trên cùng (không tắt được bằng chart property, nên có thể thấy vài mảnh label `TP.../BUY.../SL...` sát mép trái chart hoặc arrows của tester); ở live chart các lớp này được ẩn (`CHART_SHOW_TRADE_HISTORY/LEVELS=false`) và overlay của EA thay thế. Overlay tự bỏ arrow/generic trade level khi chạy trong tester để tránh vẽ trùng.
- **Chart theme v1.05**: nền slate sâu `#0A0E18`, lưới mờ `#131A2A`, nến tăng viền `#2DD4A8`/thân `#0E9C7F`, nến giảm viền `#FB7185`/thân `#C8475F`, bỏ period separator, ẩn trade-history arrows của terminal (`CHART_SHOW_TRADE_HISTORY=false`) và trade levels mặc định (`CHART_SHOW_TRADE_LEVELS=false`) để HUD không bị vẽ đè; màu/thiết lập được lưu và khôi phục trong `OnDeinit`; `QN_EnforceChartLook()` tự đặt lại nếu terminal reset. Watermark mờ `SYMBOL  TF` + `QUANTUM NEON` (OBJ_LABEL, chìm sau nến) tự canh giữa-phải theo kích thước chart.
- **Lớp tín hiệu trên chart (`SignalFx.mqh`, mới v1.05 — tham khảo cách gắn tag/level của Gold Beaver HandMapped & NYX Liquidity Reactor):**
  - **Chip trạng thái top-right** (CCanvas nhỏ 360×26, chỉ vẽ lại khi text đổi): `H1 Pivot Scalper · 13 SETUPS · SCANNING`, `UT Bot DCA · UT ▲ · BASKET 2/5 · NEXT 4716.47`, `Trend DCA · BIAS ▲ · WAIT M15 PULLBACK`, `Trend Pullback · H1 BIAS ▲ · WAIT PULLBACK`…
  - **H1 Pivot Scalper (chủ lực):** chọn tối đa 8 setup gần giá nhất trong queue Hoggy (state waiting/pending), vẽ HLINE xanh (buy) / hồng (sell), nét chấm (waiting) hoặc liền (pending), kèm tag `▲ 4572.66` / `▼ 4410.56` sát mép phải (tự tránh chồng tag <12px); entry arrows từ deal thật; khi live, open positions/pending được vẽ lại bằng generic overlay (entry/BUY-SELL/SL/TP) thay cho trade levels mặc định.
  - **Triple Pivot:** 6 slot pending UBS; **Breakout Matrix/Duo:** level buy/sell của từng channel (tối đa 12 trigger); **H1 Pivot Swing:** tối đa 8 pivot level gần giá + đường H1 EMA50/EMA200 + bias H1+H4; **Trend Pullback:** đường M15 EMA20 (24 đoạn) + bias H1; **Trend DCA:** đường M15 EMA20 + AVG/TP/SL basket + thang ADD kế tiếp + bias H1+H4; **UT Bot DCA:** đường UT trailing stop 36 nến tô teal/rose theo chiều trend + AVG/TP/SL + thang ADD + trạng thái UT/bias; **Iron Stops (v1.06):** level entry `BUY/SELL lot` + `SL`/`TP` của vị thế đang mở (tối đa 4), khi flat hiển thị bracket của tín hiệu gần nhất dạng chấm (`SIG SL`/`SIG TP`, trong 12 h) và chip trạng thái `LONG 0.01 · RR 1.66` / `SIGNAL ▲ · RR 1.25` / `NEXT 14:30 · M15 MACD`. **DeMark TD / Market Maker Sweep / Pivot & Key Levels (v1.08):** cùng kiểu bracket (entry/SL/TP của vị thế đang mở + `SIG SL`/`SIG TP` chấm cho tín hiệu gần nhất trong 12 h) và chip `LONG/SHORT lots · RR x.xx` / `SIGNAL ▲ · TD13` / `SIGNAL ▼ · SWEEP` / `SIGNAL ▲ · R50 BRK|REJ` / `SCAN H1 · H4 UP|DN` (DeMark `H4`, Market Maker `H4/H1`, Pivot `ALL TF`).
  - **Hiệu năng (ưu tiên logic):** overlay chỉ bật khi live/visual (`InpShowSignals`), **không làm gì ở non-visual backtest**; được gọi **cuối `OnTick` sau toàn bộ logic lệnh** và trong `OnTimer`; throttle theo thời gian thực `GetMicrosecondCount()` ≤ **2.5 Hz**; mỗi lần refresh dựng trạng thái mong muốn rồi băm signature (strategy, kích thước chart, first visible bar, scale, price min/max, level/segment/chip) — **nếu không đổi thì return, không gọi terminal/ChartRedraw**; object pool giới hạn (48 arrow, 28 HLINE, 96 segment, 28 label), object đặt background layer nên không bao giờ đè HUD. Visual tester tự vẽ deal arrows/trade levels riêng nên overlay bỏ qua arrow & generic trade level trong tester để khỏi trùng.
- **Vẫn giữ nguyên các nguyên tắc v1.02**: HUD làm mới ~1 Hz theo thời gian thực (`GetMicrosecondCount`, không dùng server time), không xử lý HUD trong OnTick, core heartbeat 15 s, canvas tạo lại bền bỉ lúc khởi động; thêm mới: timer 1 s cũng được bật khi chỉ bật `InpShowSignals` (live/visual).
- **Ảnh kiểm chứng (Strategy Tester Visual, v1.05, H1 Pivot Scalper trên chart H1, real ticks, delay 100 ms, 2026.01.06→01.30):** `ea/QuantumNeon/dashboard_preview.png` (HUD đầy đủ: 17 trades today, DAY P&L +5,89%, 5 setups, 2 level ▼4410.56/▼4398.60 vẽ trên chart, chip trạng thái top-right, watermark, chart theme mới) và `ea/QuantumNeon/dashboard_preview_compact.png` (HUD thu gọn 344×48, 10 setups, chip vẫn hiển thị).

## 6. Thực thi lệnh & xử lý ngoại lệ (v1.02, bổ sung DCA v1.03, UT Bot DCA v1.04 & overlay v1.05)

- **Pre-validate trước khi gửi broker** (`Exec.mqh`): pending stop phải đúng phía thị trường và cách Ask/Bid ≥ stops level (strict như broker, không tự chặn nhầm lệnh hợp lệ); SL/TP đúng hướng và đủ khoảng cách stops level; kiểm tra `ACCOUNT_LIMIT_ORDERS` trước khi đặt pending; lot/volume hợp lệ.
- **Phân loại retcode**: `BL_IsTransientRetcode` (REQUOTE, PRICE_CHANGED, PRICE_OFF, TIMEOUT, CONNECTION, TOO_MANY_REQUESTS, LOCKED, FROZEN, ORDER_CHANGED); `BL_IsImmediateRetryRetcode` cho lệnh market/close (REQUOTE/PRICE_CHANGED/PRICE_OFF → thử lại ngay 1 lần với tick mới). `TRADE_RETCODE_NO_CHANGES` khi modify được coi là thành công; close partial (IOC còn dư) được xác minh position còn tồn tại → báo chưa đóng để caller thử lại.
- **Backoff tránh spam**: modify/delete lỗi backoff 2 s/ticket; close lỗi backoff 1 s/ticket; cooldown 60 s khi `MARKET_CLOSED` và mọi engine tôn trọng cooldown khi vào lệnh/hủy lệnh.
- **Từng engine**:
  - Guard `InpDailyLossPct` / `InpMaxDrawdownPct`: nếu flatten lỗi (market đóng, requote…) sẽ tiếp tục hủy pending + đóng position mỗi tick cho tới khi flat (có backoff), thay vì chỉ thử 1 lần.
  - Hoggy: pending stop lỗi transient được thử lại tối đa 5 lần, cách 1 s; tôn trọng market-closed cooldown.
  - UBS: NFP flatten lặp lại cho tới khi hết sạch pending/position; SL khởi tạo được thử lại cho tới khi đặt thành công; không xóa slot pending khi delete thất bại.
  - Core (Breakout Matrix/Duo): nếu đặt stop lỗi transient tại nến H4/H1 mới, có cửa sổ retry 45 s (tối đa 3 lần, mỗi lần cách heartbeat 15 s), chỉ retry đúng phía bị lỗi và vẫn kiểm tra lại điều kiện giá.
  - Trend Pullback: lệnh market lỗi transient được thử lại trong cùng nến M15 (tối đa 5 lần, cách 1 s, vẫn kiểm tra spread/giá/SL/lot); time-exit close thử lại sau 5 s nếu lỗi (trước là 60 s).
  - Pivot Swing: pending arming lỗi transient được thử lại tối đa 3 lần, cách 1 s.
  - **UT Bot DCA (v1.04, siết add v1.05)**: dùng chung toàn bộ DCA basket engine/Exec với Trend DCA (cùng magic base+70 — mỗi lần chỉ chạy 1 chiến lược): entry/add market qua `BL_SendMarket` có retry requote tức thời, retry transient cùng nến/1 s, sync TP/SL mọi lớp sau mỗi add, latch close-all khi thoát, backoff modify/close, cooldown market-closed, kiểm tra margin/margin level, reset đầy đủ tham số active khi Init. Khác biệt: context/signal tính trên `_Period` (khung chart), indicator bias tạo động theo mapping auto TF, ATR basket lấy từ khung bias, tham số `UB_*` riêng; v1.05 lớp add yêu cầu thêm `g_dcCtx.ubDir == b.dir` (trend + signal vẫn cùng chiều) — vào lệnh không đổi, mọi retry/đồng bộ TP-SL/exit giữ nguyên.
  - **DeMark TD / Market Maker Sweep / Pivot & Key Levels (v1.09)**: đánh giá khi nến M30/H1 đóng (`iTime(PERIOD_M30/H1,0)` đổi; DeMark & Maker chạy cả M30+H1, Pivot H1; H4/D1/H1 EMA và ATR đọc shift 1), freshness guard ≤120 s; vào **market** qua `QN_SuSendBracketSL` → `BL_SendMarket` (retry requote tức thời 1 lần) cùng SL/TP gắn broker (SL theo cấu trúc engine: close ± ATR mult / extreme nến quét / mép London; TP = 4R DeMark, 3.5R/5.5R Pivot, 12R cap Maker; DeMark giữ 4R); tối đa 1 vị thế/engine (`QN_SuPosCount(magic)==0`); kiểm tra `QN_SuEntryAllowed` (g_blAllowEntries, `BL_TradeSessionOpen`, market-closed cooldown, `BL_SpreadOk`, spread ≤150 điểm); lot qua `BL_LotForOrder`. **v1.09 quản lý lệnh Maker** bằng `QN_SuTrailTick` gọi mỗi tick: xử lý 1 lần/nến M5 mới, dùng high/low nến M5 vừa đóng (giống backtester M5-path), risk = |entry − SL gốc| lấy từ opening deal (sống sót restart), ATR14(signal TF) đọc shift 1 khi thấy vị thế lần đầu (AtrH1 cho pool 1/3, AtrM30 cho pool 2 qua comment `MML30`); khi lợi nhuận đạt +2R bật trail, SL = MFE −/+ 3.75×ATR (chỉ siết, tôn trọng stops level, `BL_ModifySLTP(..., true)`); **Iron v1.09** dùng cùng helper cho breakeven +2R (SL → entry). Pivot/DeMark không trailing/BE — thoát bằng bracket TP/SL của broker; restart an toàn (state indicator/ATR/level cache và trail tái tạo, tín hiệu tính lại từ nến đã đóng, vị thế quản lý theo magic base+76/77/71/75).
  - **Iron Stops (v1.06)**: đánh giá 1 lần/nến M30 (khi `iTime(PERIOD_M30,0)` đổi): nếu phút `clock` (giờ server trừ offset DST) trùng `target(ngày clock)` thì tính `(slm,tpm)` từ seed ngày + hướng từ iMACD/iSAR M15 shift 1 (quy tắc 3-pass gốc), rồi vào **market** qua `BL_SendMarket` (retry requote tức thời 1 lần) tại tick đầu nến M30 với SL/TP gắn sẵn; freshness guard bỏ qua nếu tick đầu nến đến muộn >60 s; kiểm tra `BL_TradeSessionOpen`, market-closed cooldown, spread ≤ 80 điểm, gap guard, tối đa 3 vị thế, `BL_MoneyOk`; lot qua `BL_LotForOrder` (Fixed/Risk% của QN); đóng bằng bracket TP/SL của broker hoặc aged exit qua `BL_ClosePosition`; guard `InpDailyLossPct`/`InpMaxDrawdownPct` flatten cả magic base+75; restart an toàn (state tính lại từ giờ server, không có pending/DB).
  - **Trend DCA (v1.03)**: vào lệnh/add bằng market order qua `BL_SendMarket` (tự retry requote/price-changed tức thời 1 lần với tick mới); lỗi transient khi mở basket được thử lại trong cùng nến M15 (tối đa 5 lần, cách 1 s, vẫn kiểm tra lại spread/phiên/giá/SL/TP/lot/margin); add lỗi transient thử lại tối đa 4 lần cách 1 s rồi cooldown 30 s; sau mỗi lần add, TP/SL của **mọi** lớp được đồng bộ lại về TP/SL basket bằng `BL_ModifySLTP(..., skipVirtDefer=true)` (có backoff 2 s/ticket, bỏ qua khi giá chạm stops level — virtual check sẽ đóng basket); đóng basket theo cơ chế latch (một khi đã kích hoạt exit thì tiếp tục đóng mọi lớp mỗi tick cho tới khi flat, `BL_ClosePosition` backoff 1 s/ticket); tôn trọng `BL_TradeSessionOpen`, market-closed cooldown, `ACCOUNT_MARGIN_LEVEL ≥ 250%` khi add, `BL_MoneyOk` trước mỗi lệnh. Trong 2026 real ticks delay 100 ms: 0 lỗi thực thi; 2025: 1 lần `op=close retcode=10018(MARKET_CLOSED)` đã được latch + backoff xử lý và đóng sạch sau đó.
- **Overlay tín hiệu không đụng logic lệnh:** `QN_FxRefresh()` chỉ đọc state engine/positions/history và gọi object API; mọi gọi đặt **sau** khối xử lý chiến lược trong `OnTick`; `OnTradeTransaction` chỉ push sự kiện deal vào ring buffer nhỏ (96 phần tử) khi `InpShowSignals` bật và đang ở live/visual; lỗi tạo object không ảnh hưởng luồng lệnh. Trong non-visual backtest toàn bộ lớp này là no-op.
- **Log lỗi có kiểm soát**: `QN EXEC fail op=<stop|market|remove|modify|close> retcode=<n>(<tên>)`, tối đa 1 dòng/60 s cho cùng retcode (live dễ chẩn đoán, không spam log). Log sự kiện DCA: `QN DCA entry/add/exit trigger/basket flat ... net=...` (mỗi basket/lớp/lần thoát, phục vụ chẩn đoán và audit).
- Entry của nhóm breakout/scalper dùng **pending stop** (`BUY_STOP`/`SELL_STOP`) — lưu ý bản chất thực tế trên ECN: stop order khi chạm kích hoạt trở thành lệnh market nên **vẫn chịu trượt giá breakout** (không có price cap như Limit); vì vậy v1.14 bổ sung lọc spread tương đối (`≤ 30% SL`), bảo vệ hủy pending sát rollover/spread spike, kéo lại SL sau khi khớp trượt xấu >25% SL (`BL_ForceVirtSL` + retry đảm bảo đóng), và đẩy SL thật lên server nhanh hơn (mỗi 5 s thay vì 10 s) để giảm phụ thuộc vào Virtual SL market close.
- Restart an toàn: mọi vị thế/pending theo magic riêng (base+offset; Swing base+60; DCA base+70); Hoggy/UBS/Trend/Swing tự đối soát lại; **DCA dựng lại basket hoàn toàn từ positions đang mở** (số lớp, VWAP, worst entry, lot lớp đầu, thời gian mở, cờ latch/đích TP-SL) nên restart giữa basket vẫn quản lý tiếp; guard flatten bắt mọi magic trong dải base..base+80.

## 7. Live / an toàn

- **v1.10 (mới nhất) — sửa lỗi quan sát trực tiếp & đa vị thế:** Market Maker/DeMark/Pivot/Iron dùng chung `QN_SuTrailTick` v1.10 (trail theo nến M5 đóng): lock profit floor (+0.5R MM/DM, +0.3R Pivot, +1.5R Iron) nên khi trail active SL **không bao giờ nằm dưới entry**; ratchet tiers thu hẹp trail khi lãi tăng (MM 3.75→2.5@+5R→1.5@+8R; DM 3.75→2.5@+4R→1.8@+6R; Pivot 3.5→2.5@+3R→1.5@+5R); **tự bỏ TP broker khi trail active** (`BL_ModifySLTP(..., tp=0)`); Iron thêm **late trail từ +3.5R** (lock ≥+1.5R, trail 0.8×ATR(M15)) để chốt gần TP4; tối đa **3 vị thế đồng thời** cho DeMark/MM/Pivot (Iron giữ 3). MT5 real ticks 2026: Iron 119 lệnh +2 392,90 PF1.74 WR36,1% DD5,11%; DeMark 250 +5 158,47 PF1.70 WR45,6% DD12,2%; MM 198 +5 414,77 PF1.76 WR38,9% DD10,0%; Pivot 469 +3 206,85 PF1.20 WR33,3% DD19,9%; tất cả dương 2024/2025/2026 và 08–12/2026 (xem §9.7). DD cao hơn v1.09 do đa vị thế — người dùng chấp nhận DD cao để đổi lấy WR/lợi nhuận/tần suất.
- Kết quả §4 là backtest trên dữ liệu 2022–2026 (2026 thuận lợi nhất) + delay 100–150 ms — luôn demo trước khi live; có thể bật `InpDailyLossPct` / `InpMaxDrawdownPct` để chặn DD.
- H1 Pivot Swing giữ vị thế qua weekend (đã kiểm chứng lỗ xấu nhất ≈ 0,5% equity mỗi lệnh trên real ticks 2025–2026, kể cả các lần giữ qua weekend), nhưng pending order luôn bị hủy từ 21:00 thứ Sáu để tránh khớp gap đầu tuần; có thể đổi `SW_WEEKEND_FLAT true` trong `SwingEngine.mqh` nếu muốn phẳng hoàn toàn trước weekend.
- Iron Stops (v1.09, xem §8.5): gắn được lên bất kỳ khung chart nào (tín hiệu luôn tính trên M30/M15/H4; khung chart chỉ để quan sát). Mở khóa skip-hours + volatility floor (chỉ giữ H4 EMA50/200 trend), bracket cố định SL 1.5×span / TP 4R + breakeven +2R: real ticks 2024/2025/2026/08–12 tăng vọt so với v1.06b (2024 115 lệnh +751,81 PF 1.20 DD 6,69%; 2025 113 +1 257,03 PF 1.37 DD 6,07%; 2026 119 +2 294,93 PF 1.70 DD 5,82%; 08–12/2026 55 +949,12 PF 1.75 DD 4,27%) — đổi lại DD% cao hơn và winrate thấp hơn (34% so với 73% nhờ nhiều TP1 nhỏ của seed cũ); vẫn nên chạy demo/theo dõi DD, cân nhắc `InpDailyLossPct`/`InpMaxDrawdownPct`; magic base+75. Chu kỳ lịch dùng offset server 180′/120′ theo US DST (đúng Vantage/XAUUSD+ và giả định của EA gốc; broker server khác múi giờ cần chỉnh QN_IronOffsetMin).
- DeMark TD Continuation (v1.08, giữ nguyên v1.09): tín hiệu M30+H1 / trend H4 độc lập khung chart; MT5 real ticks dương cả 2024/2025/2026 và 08–12/2026 (bảng §9.4: 2026 +1 469,02/PF 1.42/107 lệnh; 08–12/2026 +1 068,05/PF 1.86/47 lệnh); SL 2×ATR14(TF), TP 4R; ~105–120 lệnh/năm. Vẫn nên chạy demo trước; magic base+76.
- Market Maker Sweep (v1.09): 3 pool H1 prev-day + M30/H1 London, UTC DST 180′/120′ (Vantage/XAUUSD+), trend H4/triple-EMA; v1.09 thêm chandelier trail 3.75×ATR14(TF) từ +2R + TP cap 12R (cập nhật mỗi nến M5 đóng): real ticks 2024 100 lệnh +1 999,89 PF 1.48 DD 9,73%; 2025 98 +2 879,07 PF 1.71 DD 10,89%; 2026 95 +4 104,58 PF 2.04 DD 8,01%; 08–12/2026 42 +1 889,68 PF 2.33 DD 4,95% (v1.08: 2026 +623,77/PF 1.18, Aug +801,89/PF 1.71) → mạnh nhất trong nhóm nhưng DD ~8–11% → chạy demo/theo dõi DD, cân nhắc `InpDailyLossPct`/`InpMaxDrawdownPct`; magic base+77. Broker khác múi giờ cần chỉnh `QN_SuServerOffsetMin`.
- Pivot & Key Levels (v1.09): H1 17 key level + triple-EMA; v1.09 đổi SL 1.25×ATR14(H1), TP 3.5R breakout / 5.5R rejection: real ticks 2024 168 lệnh +653,91 PF 1.10 DD 8,11%; 2025 192 +3 479,86 PF 1.50 DD 9,46%; 2026 182 +1 402,34 PF 1.24 DD 7,95%; 08–12/2026 67 +873,88 PF 1.43 DD 5,63% (v1.08: 2026 +589,46/PF 1.13, Aug +670,21/PF 1.45); ~170–190 lệnh/năm, DD ~8–9% → chạy demo/kết hợp guard; magic base+71. Ba chiến lược không call indicator .ex5/DLL — logic native MQL5 (§9.1), độc lập khung chart đang mở.
- UT Bot DCA (v1.05): chạy đúng theo khung thời gian đang mở, tự bias khung lớn hơn (M5→M30/H4, M1→M15/H1…), công thức khớp `UTBot.pine` (ATR 22, key 4.0); lớp DCA chỉ thêm khi UT regime + bias vẫn cùng chiều basket. Gắn chart **M5**: real ticks 2025–2026 đều dương (~4,7–5,7 lệnh/ngày; 2025 +1 022,42/PF 1.20/DD 3,71%; 2026 +833,75/PF 1.10/DD 9,46%). Đây là chiến lược phụ, tần suất cao, edge mỏng, phụ thuộc phí/spread/rebate — không thay thế H1 Pivot Scalper (chủ lực); chạy demo và theo dõi DD trước; dữ liệu real ticks ở terminal chỉ có 2025–2026.
- H1 Pivot Scalper vẫn là chiến lược chính (mặc định): v1.05 không thay đổi logic/exec; được ưu tiên hiển thị trực quan nhất trên chart (setup levels, pending, arrows, chip trạng thái) và dùng làm ảnh preview chính.
- Trend DCA: **luôn phẳng trước weekend** (đóng toàn bộ basket từ 21:00 thứ Sáu server, không mở mới từ 19:00 thứ Sáu), có hard basket SL 3×ATR sau worst entry + equity stop −5% balance + time exit 24 h + trend-flip exit; giới hạn 5 lớp, 1 basket/lúc (không hedge), margin level tối thiểu 250% khi add, lot multiplier 1.5 nằm trong ngân sách rủi ro basket nên không nổ tài khoản kiểu martingale không giới hạn. Khi tài khoản nhỏ (10 000$, lot min 0.01) base lot bị kẹp về min nên rủi ro thực mỗi basket đủ lớp ≈ 3–5% equity (xem §4); tăng `InpRiskPercent` chỉ nên làm sau khi kiểm chứng demo.


## 8. Nghiên cứu EA gốc `Iron Stops v1.18` (cơ sở port v1.06)

Phương pháp: chạy black-box file chuẩn `ea/IronStop/Iron Stops v1.18.ex5` trên XAUUSD+ bằng MT5 Strategy Tester (Model=1 OHLC và Model=4 real ticks, delay 100 ms), đọc report Orders/Deals, log agent, đối chiếu với file `.set`; chạy **Visual Tester gốc** trên chart M15/M5; và dùng một EA probe riêng để đọc chính xác giá trị `iMACD`/`iSAR` (M15) của MT5 tại từng thời điểm. File `.mq5` demo đi kèm chỉ dùng tham khảo cấu trúc (không phải source gốc).

### 8.1 Hai chế độ của ex5
1. **Giai đoạn lịch sử (2004-06-11 → 2026-07-27, trước ngày phát hành v1.18):** ex5 chứa sẵn **bảng tín hiệu tĩnh 3991 bản ghi** (5 close M30 + tolerance `x7`≈0,09×span + hướng + slm + tpm + timestamp); mỗi bản ghi khớp 1 lần khi 5 close đã đóng khớp `|Δ| ≤ 2×x7`. Đây là dữ liệu backtest lịch sử nhúng sẵn, không phải rule live. (2025: 164 nến khớp/156 lệnh + 8 market-closed; 2026 đến 27/07: 93 nến/91 lệnh + 2 market-closed.)
2. **Giai đoạn live từ 28/07/2026 (và toàn bộ 08/2026 → nay):** sau bản ghi cuối (27/07/2026), EA chuyển sang **logic live theo lịch ngày** dưới đây — đã tái hiện **1:1** toàn bộ 95 lệnh 2026.08.01→12.24 của bản gốc và khớp đúng trải nghiệm live của bạn (real ticks default 1% risk: 95 lệnh, +3 196,38 = +32%, PF 1.96, WR 71.58%, EqDD 4.17%).

### 8.2 Logic live từ 08/2026 (đã giải mã 100%)
1. **Thời điểm vào lệnh (theo ngày):** `offset = 180′` (mùa hè, US DST từ CN thứ 2 tháng 3 02:00 đến CN thứ 1 tháng 11 02:00) hoặc `120′` (mùa đông); `clock = giờ server − offset`; `D = ngày(clock)`; `target = ((D.year%100)*365 + D.month*31 + 5377 + D.day)*73 % 1440`, làm tròn xuống bội 30. Khi mở nến M30 có `clock.hour*60+clock.min == target` → vào lệnh market tại **mở nến M30** (không phụ thuộc khung chart đang mở — visual M15/M5 đều khớp đúng mốc M30). Công thức với ngày clock tự động xử lý các lệnh rollover sang sáng hôm sau (ví dụ D=03/09 target 23:00 + 180′ → 04/09 02:00). Đã kiểm chứng: 08/2026→12/24 có **97 nến M30 khớp lịch**, EA vào lệnh 95 lệnh + 2 lệnh bị broker từ chối `[Market closed]` tại nến 01:00 (03/09 và 23/09) — log agent xác nhận đúng SL/TP công thức; 0 lệnh nào khác.
2. **Multiplier SL/TP seed theo ngày (giờ server):** `rng = (uint)(Y+M+D+5377)*214013 + 2531011` (wrap 32-bit); `v0 = (rng>>16)&32767`; `tp = {1,1,1,1,2,2,2,4,5}[v0 % 9]`; `rng = rng*214013+2531011`; `v1=(rng>>16)&32767`; `slm`: tp=1 → (v1 lẻ ? 3 : 1); tp=2 → (lẻ ? 4 : 3); tp=4 → 4; tp=5 → 1. Khớp **95/95** lệnh + 2 lệnh market-closed.
3. **Hướng lệnh:** đọc `iMACD(_Symbol, PERIOD_M15, 12, 26, 9, PRICE_CLOSE)` buffers 0/1 và `iSAR(_Symbol, PERIOD_M15, 0.02, 0.2)` buffer 0 tại **shift 1**, `close = iClose(PERIOD_M15, 1)`. Quy tắc gốc (3 pass như demo): `buy = signal < main && main < 0`; `sell = main < signal && main > 0`; pass 0: buy nếu `buy && sar < close`, sell nếu `sell && close < sar`; pass 1: buy/sell theo MACD (không lọc SAR); pass 2: `sar < close` → buy, `close < sar` → sell. Với giá trị iMACD/iSAR thật của MT5: khớp **95/95** hướng lệnh (nếu tự viết lại SAR bằng tay dễ lệch 2 lệnh nhỏ → phải dùng đúng buffer iSAR của MT5).
4. **SL/TP:** `span = trung bình (High−Low)` của 8 nến M30 shift 2..9; `SL = open(bid) − dir×slm×span`, `TP = open(bid) + dir×tpm×span` — khớp 95/95 lệnh (tỉ lệ chính xác 95/95; 2 lệnh market-closed cũng đúng (3,2) & (3,1)).
5. **Quản lý lệnh:** market order gắn sẵn SL/TP; không trailing/partial; nhiều vị thế đồng thời (quan sát tối đa 2); **aged exit** giống hệt mô tả trước: giữ >12 h, đang lãi (`POSITION_PROFIT > 0`), `|SL−open| < 5×|TP−open|`, adverse excursion trên nến M15 (`min(age, adverse) > 0.75×age`) → đóng market (08–12/2026 có đúng 3 lệnh aged: 27/10 15:30, 24/11 17:30, 23/12 22:30). Có gap guard (gap M30 >2.5 h trừ Monday sáng/Friday tối), spread/session checks, giới hạn DD/lỗ ngày; các knob `spread_headroom/synthetic_latency_jitter_ms/ftmo_randomizer/triple_swap_avoid_day` và lọc tin là phụ trợ, không ảnh hưởng tín hiệu.
6. **Kết quả 08–12/2026 (default 1% risk, real ticks d100):** 95 lệnh, +3 196,38 (+31,96%), PF 1.96, WR 71.58%, EqDD 4.17% (Short 50 lệnh/72% thắng; Long 45/71,1%). Đây là logic thật EA chạy live từ khi phát hành cuối tháng 7.

### 8.3 Port sang Quantum Neon & kiểm chứng
- `IronEngine.mqh` v1.06 hiện thực **đúng logic live 8.2** (bỏ hoàn toàn phần analog DB tự chế ở bản thảo trước — bản thảo đó sai vì coi chế độ sau 27/07 là fallback đơn giản `main>signal` và không dùng đúng iSAR MT5). Engine chỉ cần 2 handle iMACD/iSAR M15, tính lịch/seed/hướng/span mỗi nến M30, đặt market qua `BL_SendMarket`, giữ nguyên aged exit + gap guard + spread cap + QN lot/guard; `IRON_MAX_POS=3` (EA gốc không giới hạn, quan sát tối đa 2).
- **Parity trade-by-trade với ex5 gốc (2026.08.01→12.24):** QN 95 lệnh trùng 95/95 thời điểm & hướng; loại thoát trùng 65 TP / 27 SL / 3 aged; SL/TP lệch ≤0,09 (làm tròn hiển thị).
- **Kết quả QN (real ticks, d100, M1, 10k, Risk 0.5%):** 08–12/2026: 95 lệnh, +1 220,19 (+12,20%), PF 1.94, WR 71.58%, EqDD 1.89% (Fixed 0.01: +819,97, PF 2.06, DD 1.45%); full 2026: 232 lệnh, +1 020,53, PF 1.24, WR 60.78%, DD 6.24%; 2025: 241 lệnh, −1 463,77, PF 0.69, DD 18.06%; 2024: 240 lệnh, −455,53, PF 0.90, DD 8.37%.
### 8.4 Cải thiện v1.06b: điểm yếu bản gốc & bộ lọc robustness
**Điểm yếu của logic live gốc (và baseline port):**
- Vào lệnh theo lịch seed ngày bất kể bối cảnh → nhiều lệnh ngược xu hướng H4, nhiều lệnh rơi vào giờ rollover/kém thanh khoản (00:00–01:59 server, có hôm lệnh 01:00 bị broker từ chối market-closed), nhiều ngày biến động thấp khiến SL = 1×span quá sát (bị quét nhiễu).
- Không có trend filter khung lớn; multiplier (slm,tpm) chọn ngẫu nhiên theo ngày nên có ngày RR thấp (1:1, 4:4) / SL sát; không trailing/BE/time-exit; giữ qua weekend; tối đa nhiều vị thế cùng hướng (rủi ro tương quan).
- Kết quả rất phụ thuộc giai đoạn: baseline 2024/2025 âm (PF 0.90/0.69, DD 8.4%/18.1%), chỉ tốt mạnh 08–12/2026 (PF 1.94) → chưa đủ ổn định để gọi là chiến lược độc lập.

**Bộ lọc đã chọn (grid robustness trên M15 2023–2026, xác nhận lại real ticks MT5):**
| Bộ lọc | Ý nghĩa | Tham số |
|---|---|---|
| H4 trend filter | chỉ trade cùng hướng H4 EMA50/200 (`iMA H4` shift 1) | `IRON_H4_TREND 1` |
| Skip hours | bỏ entry có giờ server 00:00–01:59 | `IRON_SKIP_HOURS 0x03` |
| Volatility floor | bỏ entry khi `span < 0,14% × giá mở nến` | `IRON_MIN_SPAN_PCT 0.14` |

Vùng lân cận tham số (skip 0–1 / 0–2 / 0–3 giờ, span 0,12–0,16%, H4 strict/any) đều dương ở cả 4 giai đoạn (2024, 2025, 2026, 08–12/2026) → plateau ổn định, không phải điểm may rủi. So sánh (real ticks d100, Risk 0.5%):

| Giai đoạn | Baseline (đúng EA gốc) | v1.06b (mặc định) |
|---|---|---|
| 08–12/2026 | 95 lệnh, PF 1.94, WR 71.58%, DD 1.89% | 52 lệnh, PF 2.43, WR 73.08%, DD 1.70% |
| 2026 full | 232 lệnh, PF 1.24, WR 60.78%, DD 6.24% | 109 lệnh, PF 1.85, WR 67.89%, DD 2.21% |
| 2025 | 241 lệnh, PF 0.69, WR 51.45%, DD 18.06% | 92 lệnh, PF 1.09, WR 61.96%, DD 3.85% |
| 2024 | 240 lệnh, PF 0.90, WR 58.75%, DD 8.37% | 68 lệnh, PF 1.28, WR 66.18%, DD 3.07% |

Các thử nghiệm khác không được chọn (kém hơn về avgR/DD hoặc làm giảm lợi nhuận): breakeven 0.5R/1R, trailing 1×span sau 1R/2R, time-exit 48/72 h, phẳng trước weekend (Fri 18/21h), giới hạn 1 vị thế, đảo chiều hướng, lọc phiên 12–22 (quá ít lệnh/không ổn định 2024). Muốn quay lại đúng baseline EA gốc: đặt `IRON_H4_TREND 0`, `IRON_SKIP_HOURS 0`, `IRON_MIN_SPAN_PCT 0.0` rồi build lại.

- **Nhận định:** không phải tín hiệu bịa/ngẫu nhiên — logic live tất định, tái lập 1:1 và khớp kết quả tốt 08–12/2026; phần lịch sử trước phát hành là bảng tín hiệu tĩnh nhúng sẵn (chỉ dùng cho backtest lịch sử). Bản gốc chưa ổn định qua 2024/2025 (âm), nên v1.06b bổ sung bộ lọc H4 trend + skip giờ rollover + volatility floor để dương ở cả 4 giai đoạn (DD 1,7–3,9%); dù vậy 2024–2025 PF chỉ 1.09–1.28, vẫn là chiến lược phụ — chạy demo/theo dõi DD, không thay H1 Pivot Scalper.

### 8.5 Nâng cấp v1.09: mở khóa bộ lọc + bracket cố định + breakeven (nghiên cứu M5-path 2019–2026, xác nhận MT5 real ticks)

**Vấn đề v1.06b:** seed ngẫu nhiên theo ngày cho `(slm,tpm)` gồm nhiều tổ hợp RR rất thấp (1:1, 3:2, 4:3, 2:3, 1:5…) → winrate cao (~60–73%) nhờ nhiều TP nhỏ nhưng phân bố lợi nhuận phụ thuộc may rủi theo ngày; bộ lọc skip-hours + volatility floor cắt bớt lệnh (2024 chỉ 68 lệnh, 2025 92); 2024–2025 PF chỉ 1.09–1.28. Người dùng yêu cầu thử **mở khóa bộ lọc để tăng số lệnh** và **áp dụng TP/SL/trailing/breakeven** để tăng hiệu quả.

**Phương pháp:** tái lập logic lịch seed + hướng M15 MACD/SAR trong Python trên M30/M15 dựng từ M5 (2019–2026), backtester đi theo đường giá M5 (spread floor 10 điểm + slip 2 điểm, SL-first thận trọng, 1 vị thế — MT5 kiểm chứng lại với tối đa 3 vị thế). Đã test: 5 tổ hợp bộ lọc (không lọc / chỉ H4 trend / H4+vol floor / H4+skip-hours / cả 3), SL ∈ {1.0, 1.25, 1.375, 1.5, 1.625, 1.75, 2.0, 2.25, 2.5}×span, TP ∈ {2…6.5}R (cả cố định theo span và theo R), breakeven 0.5–2.5R, trailing ATR 1.5–4 ATR(M15) và trailing theo R 0.5–2R (từ 0.5–2R), partial 1–2R, kết hợp BE+trailing.

**Kết quả chính (Python, 2019–2026; 1R = rủi ro/lệnh, 1 vị thế):**

| Cấu hình | Lọc | Lệnh | PF | WR | avgR | netR | DD(R) | Năm dương | 2024 | 2025 | 2026 | 08–12/2026 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Baseline v1.06b (seed slm/tpm) | cả 3 | 554 | 1.23 | 60.8% | +0.089 | +49.1 | 18.3 | 6/8 | +6.6 | +2.9 | +21.6 | 49 lệnh · +16.9R · PF 2.30 |
| Không lọc, seed gốc | none | 1 688 | 0.97 | 56.3% | −0.012 | −20.5 | 58.0 | 3/8 | −1.7 | −28.1 | +12.2 | 87 · +18.5R · PF 1.73 |
| Không lọc + SL1.5span/TP4R/BE2 | none | ~1 500 | 1.06 | 21.0% | +0.046 | +68.8 | 79.7 | 6/8 | −14.0 | +1.4 | +65.2 | 70 · +25.0R · PF 1.49 |
| Chỉ H4 trend + SL1.5/TP4/BE2 | H4 | **831** | **1.28** | 20.7% | **+0.181** | **+150.8** | 49.4 | **7/8** | +11.0 | +18.7 | +48.0 | **47 · +25.0R · PF 2.14** |
| Cả 3 lọc + SL1.5/TP4/BE2 | all | 536 | 1.36 | 21.6% | +0.228 | +122.1 | 30.4 | 6/8 | +17.0 | +25.7 | +40.0 | 44 · +18.0R · PF 1.86 |
| Cả 3 lọc + SL1.5/TP4 (không BE) | all | 524 | 1.30 | 24.6% | +0.225 | +118.1 | 34.4 | 6/8 | +11.0 | +23.7 | +59.0 | 41 · +23.0R · PF 1.82 |
| H4 + SL1.5/TP4/BE2 + trailing R1.5–2R | H4 | 821–860 | 1.2–1.22 | 33–36% | 0.12–0.14 | 95–123 | 48–59 | 6–7/8 | — | — | — | 47–49 · +25–32R · PF 2.1–2.4 |

- **Mở khóa:** chỉ giữ **H4 EMA50/200 trend** (bỏ skip-hours 00–01 và volatility floor 0.14%) cho số lệnh **+55%** so với bộ lọc đầy đủ (831 vs 536 lệnh/8 năm) và netR cao hơn (+150.8 vs +122.1R) — đúng yêu cầu "mở khóa bộ lọc để tăng lệnh". Bỏ luôn H4 trend thì kém ổn định (2024 âm, PF 1.06) → giữ H4.
- **SL/TP cố định thay seed ngẫu nhiên:** SL rộng 1.5×span + TP 4R (= 6.0×span) cho avgR 0.18–0.23R/lệnh, PF 1.28–1.36, vượt hẳn seed cũ (avgR 0.089). SL quá hẹp (1.0×span) hoặc TP thấp (1–2R) tăng WR nhưng netR/DD tệ hơn; SL >2×span không tốt hơn.
- **Breakeven +2R:** giữ netR gần như tương đương (150.8 vs 156.1 khi không BE) nhưng cải thiện 2024 (+11.0 vs +4.0), PF 1.28 vs 1.25, DD 49.4 vs 54.4, Aug PF 2.14 vs 1.90 → chọn BE 2R.
- **Trailing cho Iron:** trail theo ATR(M15) 2–4 ATR hoặc theo R 1.5–2R từ 1–2R làm tăng WR lên 33–36% nhưng giảm netR (95–123R) so với TP tĩnh 4R+BE (150.8R) → không dùng; giữ bracket tĩnh + BE.

**MT5 real ticks xác nhận (Exec delay 100 ms, Period M1, Deposit 10 000, Risk 0.5%/lệnh):**

| Iron Stops | 2024 | 2025 | 2026 | 08–12/2026 |
|---|---|---|---|---|
| v1.06b (filter đầy đủ, seed slm/tpm) | 68 · +312,38 · PF 1.28 · WR 66.2% · DD 3.07% | 92 · +122,20 · PF 1.09 · WR 62.0% · DD 3.85% | 109 · +1 456,51 · PF 1.85 · WR 67.9% · DD 2.21% | 52 · +965,31 · PF 2.43 · WR 73.1% · DD 1.70% |
| **v1.09 (H4 only, SL1.5/TP4, BE2)** | **115 · +751,81 · PF 1.20 · WR 27.0% · DD 6.69%** | **113 · +1 257,03 · PF 1.37 · WR 27.4% · DD 6.07%** | **119 · +2 294,93 · PF 1.70 · WR 34.5% · DD 5.82%** | **55 · +949,12 · PF 1.75 · WR 36.4% · DD 4.27%** |

- Tổng 3 năm 2024–2026: v1.06b +1 891,09$ → v1.09 **+4 303,77$ (×2.28)**; số lệnh tăng 68→115 (2024), 92→113 (2025), 109→119 (2026).
- Đánh đổi: winrate giảm (27–36% so với 62–73%) do RR cố định 4R thay vì nhiều TP nhỏ; DD% tăng (4,3–6,7% vs 1,7–3,9%); riêng cửa sổ 08–12/2026 net gần tương đương (949 vs 965$) nhưng PF/DD kém hơn v1.06b — v1.09 vượt trội ở toàn bộ giai đoạn 2024–2026 nhờ edge ổn định hơn. Kết hợp tốt với H4 trend đã có từ v1.06b; không dùng trailing cho Iron vì kém hơn về netR.

## 9. Nghiên cứu 3 indicator EAFree (`ea/indicators/`) & 3 strategy v1.07 → v1.09

### 9.1 Kiểm tra an toàn (DLL, virus, hành vi)

| File trong `ea/indicators/` | MD5 | SHA-256 | Định dạng |
|---|---|---|---|
| `DeMark_Indicator_MT5/EAFree_DeMark_FullSuite_v1.0.ex5` | `223d5fc90dffcb51c5df530a440cf652` | `b66dcb17a48dd8f2008b187959f9745ef0a2e38efe32514f24de22c750d88e8d` | EX5 bytecode (không phải PE/DLL) |
| `MarketMaker_Indicator_MT5/EAFree_MarketMaker_FullSuite_v1.0.ex5` | `480548bc7c1029f642e55c7c90390db3` | `accbd3b7bcd944ad903a6eca3a558cff327fe1c59ddd4c23a669736caf8ddf0a` | EX5 bytecode |
| `PivotLevels_Indicator_MT5/EAFree_PivotLevels_FullSuite_v1.0.ex5` | `1b2f88479db5c0e5d5adeadaf5e58edd` | `7c5aa464dab4ca19ff1f8ff4dc9de913e8c6a01ae33613bf1b79bf4357893437` | EX5 bytecode |

- **Bản chất file:** cả 3 file là EX5 bytecode của MQL5 (magic `EX5`, không phải PE; entropy ~8.0, chuỗi bị mã hóa/obfuscate do compiler bảo vệ) → chạy trong VM của MT5, không chạy code native trực tiếp; **không kèm file DLL nào** (kiểm tra `MQL5/Libraries` không có DLL lạ).
- **Dependencies (tab Dependencies của MT5 khi mở Properties từng indicator):** chỉ 2 DLL hệ thống Windows:
  - `wininet.dll`: `InternetOpenW`, `InternetConnectW`, `HttpOpenRequestW`, `HttpSendRequestW`, `InternetReadFile`, `InternetCloseHandle` (HTTPS gửi Telegram khi bật `TgEnable`).
  - `shell32.dll`: `ShellExecuteW` (mở URL cho nút WEB/TELEGRAM).
  - Không có `CreateProcess`/`WinExec`/registry/file/socket API nào khác. Checkbox **"Allow DLL imports (potentially dangerous, enable only for trusted applications)" mặc định UNCHECKED**; tab Common của indicator ghi rõ: *"Telegram alerts buttons need: Allow DLL imports (wininet.dll, shell32.dll)"* — khớp PDF hướng dẫn (§1 Cài đặt: chỉ cần tích Allow DLL imports cho Telegram và 2 nút WEB/TELEGRAM).
- **Kiểm chứng runtime:**
  - Strategy Tester: log ghi `DLL loading is not allowed` đúng 1 lần mỗi indicator (import bị chặn) nhưng indicator vẫn load bình thường → logic vẽ/tín hiệu không phụ thuộc DLL.
  - Live (terminal mở bình thường, không bật Allow DLL imports): sau khi load 3 indicator, danh sách module của `terminal64.exe` chỉ có `terminal64.exe` ngoài `C:\Windows\*`; `netstat` chỉ có kết nối tới server broker (Vantage), **không có kết nối HTTP/Telegram**; không tạo file/thư mục lạ.
  - Kết luận: **an toàn khi dùng** (chỉ nên bật Allow DLL imports nếu thực sự muốn gửi Telegram/bấm nút WEB). **Quantum Neon không gọi 3 file .ex5 và không dùng DLL** — toàn bộ logic được cài đặt native MQL5 trong `DemarkEngine.mqh` / `MakerEngine.mqh` / `PivotEngine.mqh`, nên khi chạy QN không có rủi ro DLL.
- **Giới hạn chống dịch ngược:** 3 ex5 là bản protected: chạy trong Strategy Tester bằng `iCustom` cho buffer toàn zero (DeMark 4 buffer, Market Maker 7 buffer, Pivot 2 buffer — chỉ tồn tại nhưng không được ghi), `CopyBuffer` qua `iCustom` chờ 46 s rồi lỗi `4806` (indicator data not found, `BarsCalculated=0`), tester visual không vẽ. Trên **live chart** indicator có tính & vẽ (đã gắn thử script lên chart XAUUSD+ M30 live: DeMark vẽ số đếm setup `1` dưới nến). Vì vậy logic được tái dựng từ **PDF hướng dẫn + danh sách input mặc định lưu từ tab Inputs (.set) + định nghĩa chuẩn của phương pháp**, rồi kiểm chứng độc lập bằng mô phỏng/backtest MT5 — **không phải port 1:1 trade-by-trade** như Iron Stops; các phần dashboard/thống kê/Telegram/alert của indicator không đưa vào QN.
- **Input mặc định đã đọc từ 3 .set (tab Inputs → Save):**
  - DeMark: `InpSetupLen=9`, `InpSetupLook=4`, `InpCdLen=13`, `InpCdLook=2`, `InpTdSignal=both`, `InpPerfectOnly=true`, `InpCdQualifier=true`, `InpCdMaxBars=120`, `InpAtrPeriod=14`, `InpSlAtr=1.5`, `InpTp1R=1.0`, `InpTp2R=2.0`.
  - Market Maker: `InpAsiaEndH=7`, `InpNyStartH=12`, `InpNyEndH=20`, `InpSweepAtr=0.10`, `InpMinScore=60`, `InpNyToo=true`, `InpAtrPeriod=14`, `InpSlAtr=1.5`, `InpTp1R=1.0`, `InpTp2R=2.0`.
  - Pivot Levels: `InpPivType=Classic(0)`, `InpPivTf=day(0)`, `InpShowCpr=true`, `InpStatDays=250`, `InpPivSignal=rejection(1)`, `InpMinScore=55`, `InpAtrPeriod=14`, `InpSlAtr=1.5`, `InpTp1R=1.0`, `InpTp2R=2.0`.

### 9.2 Tóm tắt 3 hướng dẫn (EAFree Full Suite v1.0)

- **DeMark Full Suite (TD Sequential — Tom DeMark):** đếm setup 9 (close so với close 4 nến trước; số xám 1–8, số 9 xanh/đỏ; `9P` = 9 hoàn hảo khi low/high nến 9 vượt low/high 2 nến trước đó trong setup), countdown 13 (close ≤ low / ≥ high 2 nến trước, tùy chọn qualifier & hủy sau 120 nến), mức TDST (đóng cửa vượt TDST làm hỏng tín hiệu đảo), bảng đếm 4 khung M15/H1/H4/D1, thống kê đảo chiều, cảnh báo/Telegram; tín hiệu chỉ xét trên nến đã đóng; khung kèo entry/SL (mức rủi ro TD)/TP1 = 1R/TP2 = 2R. Cách dùng: 9 là điểm nghỉ, 13 là điểm kiệt sức; tín hiệu ngược xu hướng lớn cần chờ xác nhận / cùng khung lớn.
- **Market Maker Method Full Suite:** EMA 5/13/50/200/800; hộp Asia (00:00–07:00 UTC), phiên London 07–12 UTC, NY 12–20 UTC; phát hiện quét thanh khoản đỉnh/đáy Asia hoặc đỉnh/đáy ngày (`InpSweepAtr=0.10` ATR) rồi đóng cửa quay lại trong hộp → tín hiệu **PFL** (buy, sau quét đáy) / **PFH** (sell, sau quét đỉnh) kèm điểm ≥ `InpMinScore=60`; đếm level tăng/giảm theo ngày (HH+HC / LL+LC, reset); hướng dẫn: PFH sau level tăng 3 là bối cảnh đẹp nhất để SELL, PFL sau level giảm 3 cho BUY; SL sau đỉnh/đáy vừa quét, TP1 bên kia hộp Asia, TP2 2R; dùng tốt nhất M15–H1.
- **Pivot & Key Levels Full Suite:** pivot ngày/tuần/tháng kiểu Classic/Camarilla/Woodie/Fibonacci/DeMark, dải CPR (hẹp = ngày chạy trend → chờ phá vỡ; rộng = đi ngang → đánh bật biên), PDH/PDL/PDC, PWH/PWL, PMH/PML, giá mở cửa ngày/tuần/tháng, số tròn; tín hiệu **bật lại** (rejection) / **phá mức** (BRK) tại mức kèm điểm ≥ `InpMinScore=55`; khung kèo entry, SL, TP1 (mức kế tiếp), TP2; bảng thống kê % chạm/bật lại từng mức; chỉ xét nến đã đóng; pivot tính theo ngày server của sàn.

### 9.3 Nghiên cứu v1.08: đa khung, multi-pool/multi-level, quản lý lệnh & SL/TP theo cấu trúc

**Phản hồi từ kết quả v1.07:** bản v1.07 (H1 đơn khung, TP 3R, ít pool) cho kết quả yếu/ít lệnh ở 08–12/2026 (chẩn đoán lại bằng M5-path: DeMark +3,3R/12 lệnh, MM +2,0R/6 lệnh, Pivot −2,8R/88 lệnh) đúng như phản hồi "lỗ hoặc huề vốn, quá ít lệnh, entry và R:R chưa hiệu quả".

**Dữ liệu & mô phỏng M5-path:** dữ liệu M5 XAUUSD+ server-time tải từ terminal (`xau_m5_M5.csv`, 2018-12-31→2026-12-22, 565 474 nến), tổng hợp ra M15/M30/H1/H4/D1 (đã đối chiếu khớp tuyệt đối với file M15/H1/D1 tải riêng). Backtester đi theo đường giá M5: spread floor 10 điểm + slippage 2 điểm, vào ở open nến TF kế tiếp, **SL-first thận trọng** khi cùng nến chạm cả SL/TP, 1 vị thế/lúc, mô hình được SL/TP tĩnh, trailing (chandelier theo MFE), breakeven, partial TP, time-exit; đánh giá 2019–2026 (yêu cầu dương nhiều năm, đặc biệt 08–12/2026) và plateau lân cận tham số.

**Lỗi lookahead đã phát hiện & sửa trong quá trình nghiên cứu (rất quan trọng):**
1. DeMark perfection ban đầu so sánh low/high với 2–3 nến **tương lai** → sửa thành 2–3 nến **quá khứ** (`i−2`, `i−3`), kết quả PF giảm từ ~5 về mức thực.
2. Bộ backtest ban đầu bỏ qua việc SL/TP bị chạm ngay trên nến entry → sửa kiểm tra cả nến entry (SL-first).
3. Hộp Asia (00–07 UTC) ban đầu lấy high/low của **cả ngày UTC** (gồm cả nến tương lai) khiến sweep Asia cho PF 1,7–1,8 giả tạo → sửa chỉ tính Asia khi đủ 07:00 UTC; sau khi sửa, sweep Asia yếu/âm → loại khỏi cấu hình.
Mọi số liệu dưới đây là sau khi đã sửa cả 3 lỗi.

**Đã thử & loại (kém hơn avgR/DD hoặc không ổn định):**
- TD đảo chiều thô (fade 9/9P/13) trên vàng **lỗ** mọi năm (PF 0,6–0,9) → chỉ dùng trend-continuation.
- Trailing stop, breakeven, partial TP, time-exit cho DeMark/MM đều làm giảm avgR so với TP R cố định cao (4–5R); giữ bracket tĩnh.
- Lọc confluence trạng thái DeMark (TD ngược chiều) lên tín hiệu MM → giảm PF/tỷ lệ năm dương → không dùng.
- Lọc EMA stack/streak ngày của MM quá gắt (giảm mạnh số lệnh, không cải thiện PF).
- DeMark gộp thêm M15/TP 6R hoặc M30+H1+H4: nhiều lệnh hơn nhưng avgR thấp hơn cấu hình chọn.
- SL cấu trúc (swing 10/20, đỉnh/đáy nến) không vượt SL ATR/bar-extreme ở các cấu hình tốt nhất.
- Asia sweep (sau khi sửa lookahead) yếu → loại.

**Đa chỉ báo / đa logic & kết quả chọn:**
- Dùng chung bộ lọc regime đa khung: **H4 EMA50/200** (chuyển từ logic Iron Stops v1.06b) và **triple-EMA alignment** D1 EMA20/50 == H4 EMA50/200 == H1 EMA50/200 (kiểm tra đồng thuận 3 khung) áp cho cả 3 engine; mỗi phương pháp được gộp tín hiệu từ nhiều khung/pool (DeMark M30+H1; MM H1 prev-day + M30/H1 London; Pivot 17 mức trên H1) — đây là cách "dùng nhiều nguồn tín hiệu cùng lúc" hiệu quả nhất sau khi test.
- **DeMark v1.08:** M30 stream (cd13 ưu tiên, rồi 9P; H4 trend; tín hiệu ngược trend → vào theo trend; SL 2×ATR(TF), TP 4R, mọi phiên) + H1 stream (cùng rule, UTC 7–20, SL 2×ATR(H1)); thứ tự M30 → H1, 1 vị thế.
- **Market Maker v1.08:** pool1 H1 prev-day PDH/PDL sweep k=0,5 ATR(H1) UTC 7–20 H4 trend SL bar-extreme∓0,25ATR TP 5R; pool2 M30 London H/L sweep k=0,1 ATR(M30) UTC 12–20 triple-EMA SL mép London∓0,25ATR TP 4R; pool3 H1 London sweep k=0,1 ATR(H1) UTC 12–20 triple-EMA SL bar-extreme∓0,25ATR TP 5R; thứ tự pool1→pool2→pool3.
- **Pivot v1.08:** H1 mọi phiên; 17 mức [PDH,PDL,PWH,PWL,R25lo/hi,R50lo/hi,R100lo/hi,S1,R1,S2,R2,S3,R3,P]; body ≥ 0,40 range; breakout tất cả mức trước (vượt `L±0,15ATR`, prev close trong `L±0,05ATR`, TP 3R), rồi rejection tất cả mức (wick chạm `L±0,10ATR`, close quay lại + body, TP 5R); trend triple-EMA; SL 1,5×ATR14(H1).

| Chiến lược (cấu hình v1.08) | Tổng lệnh 2019–2026 | PF | WR | avgR | DD (R) | 2019 | 2020 | 2021 | 2022 | 2023 | 2024 | 2025 | 2026 | 08–12/2026 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| DeMark TD Continuation (M30+H1, H4 trend, SL2ATR, TP4R) | 921 | 1.27 | 24.2% | +0.207 | 30 | −2.2 | +30.0 | +7.0 | +4.5 | −0.0 | +23.6 | +70.7 | +57.3 | 45 lệnh · +33.3R · PF 2.15 · WR 35.6% · DD 7R |
| Market Maker Sweep (3 pool: H1 prev-day + M30/H1 London) | 761 | 1.28 | 22.6% | +0.219 | 19 | +5.0 | +15.0 | +3.8 | +22.0 | +5.2 | +27.0 | +62.0 | +26.9 | 35 lệnh · +24.0R · PF 2.00 · WR 31.4% · DD 6R |
| Pivot & Key Levels (H1 17 mức, breakout 3R/rejection 5R) | 1 141 | 1.23 | 26.6% | +0.170 | 30 | +13.0 | +14.0 | +12.0 | +10.0 | +17.5 | +25.9 | +60.7 | +40.9 | 58 lệnh · +22.9R · PF 1.60 · WR 32.8% · DD 10R |

*(netR theo năm của mô phỏng M5-path Python; 1R = rủi ro/lệnh; 08–12/2026 là cửa sổ trọng tâm sau phản hồi v1.07. Số lệnh/năm MT5 tương ứng ~105–120 / ~90–100 / ~150–170 → chạy cả 3 cùng lúc cho ~1,4 lệnh/ngày.)*

### 9.4 Kết quả MT5 real ticks (v1.08, Execution delay 100 ms, Period M1, Deposit 10 000, Risk 0.5%/lệnh)

| Chiến lược v1.08 (real ticks d100, M1, 10k, Risk 0.5%) | 2024 | 2025 | 2026 | 08–12/2026 | 2019–2026 |
|---|---|---|---|---|---|
| **DeMark TD Continuation** | 115 lệnh · +727,39 · PF 1.17 · WR 24.35% · DD 9.03% | 122 lệnh · +3 124,02 · PF 1.76 · WR 31.97% · DD 6.57% | 107 lệnh · +1 469,02 · PF 1.42 · WR 28.97% · DD 8.56% | 47 lệnh · +1 068,05 · PF 1.86 · WR 31.91% · DD 3.08% | 921 lệnh · +8 629,47 · PF 1.23 · WR 24.54% · DD 15.97% |
| **Market Maker Sweep** | 102 lệnh · +1 019,96 · PF 1.24 · WR 24.51% · DD 8.42% | 91 lệnh · +2 231,38 · PF 1.67 · WR 30.77% · DD 7.49% | 91 lệnh · +623,77 · PF 1.18 · WR 24.18% · DD 11.90% | 36 lệnh · +801,89 · PF 1.71 · WR 30.56% · DD 4.01% | 766 lệnh · +6 747,46 · PF 1.20 · WR 22.85% · DD 15.37% |
| **Pivot & Key Levels** | 152 lệnh · +566,06 · PF 1.10 · WR 28.29% · DD 9.45% | 169 lệnh · +2 597,02 · PF 1.47 · WR 31.36% · DD 10.06% | 154 lệnh · +589,46 · PF 1.13 · WR 29.22% · DD 10.50% | 58 lệnh · +670,21 · PF 1.45 · WR 32.76% · DD 4.43% | 1 136 lệnh · +7 452,06 · PF 1.16 · WR 26.58% · DD 13.23% |

So sánh trực tiếp v1.07 → v1.08 trên 08–12/2026 (cùng real ticks, cùng risk):

| Chiến lược | v1.07 (H1 đơn khung, TP 3R) | v1.08 (đa khung/multi-pool/multi-level) |
|---|---|---|
| DeMark TD Continuation | mô phỏng: 12 lệnh · +3,3R (2026 full MT5: 34 lệnh · +676,66 · PF 1.75) | MT5: 47 lệnh · +1 068,05 · PF 1.86 · DD 3.08% (2026 full: 107 lệnh · +1 469,02 · PF 1.42) |
| Market Maker Sweep | mô phỏng: 6 lệnh · +2,0R (2026 full MT5: 19 lệnh · +609,13 · PF 2.20) | MT5: 36 lệnh · +801,89 · PF 1.71 · DD 4.01% (2026 full: 91 lệnh · +623,77 · PF 1.18) |
| Pivot & Key Levels | mô phỏng: 88 lệnh · −2,8R (2026 full MT5: 186 lệnh · +653,35 · PF 1.12) | MT5: 58 lệnh · +670,21 · PF 1.45 · DD 4.43% (2026 full: 154 lệnh · +589,46 · PF 1.13) |

- Cả 3 chiến lược **dương ở 2024, 2025, 2026, 08–12/2026 và toàn bộ 2019–2026** trên MT5 real ticks; số lệnh MT5 khớp mô phỏng M5-path (921 vs 921 DeMark; 766 vs 761 MM; 1 136 vs 1 141 Pivot — chênh lệch nhỏ do ATR MT5 Wilder vs TR đơn giản, D1/H4/H1 bar biên và làm tròn lot min 0.01).
- **v1.09 MT5 đối chiếu mô phỏng:** MM 8 năm netR 370R (avgR 0.43) → MT5 +33 564$ (PF 1.64); Pivot 8 năm netR 237R → +8 559$ (PF 1.15, DD 17,2%); Iron 8 năm netR 150.8R (avgR 0.181, DD 49,4R ≈ 24,7% ở risk 0,5%) → MT5 +6 698$ (PF 1.19, DD 28,3% compounding); số lệnh khớp (MM 869 vs 866, Pivot 1 341 vs 1 331, Iron 911 vs 831 do MT5 cho tối đa 3 vị thế đồng thời).
- **DeMark v1.08:** 08–12/2026 tốt nhất (PF 1.86, +1 068,05, DD 3,08%); 2025 rất mạnh (+3 124,02, PF 1.76); 2024 PF 1.17 còn mỏng; tần suất ~107–122 lệnh/năm.
- **Market Maker v1.08:** 08–12/2026 PF 1.71, DD 4,01%; 2025 PF 1.67; 2026 full yếu hơn (PF 1.18, DD 11,9%) do giai đoạn đầu năm nhiều nhiễu — đúng với mô phỏng (2026 +26,9R nhưng phân bố không đều theo tháng). Vẫn là chiến lược có DD cao nhất → chạy demo/guard.
- **Pivot v1.08:** 08–12/2026 từng âm ở v1.07 nay +670,21/PF 1.45/DD 4,43%; 2025 PF 1.47; 2024/2026 PF 1.10–1.13 (edge mỏng hơn, DD ~10%) → phù hợp bổ sung tần suất, nên chạy cùng guard.
- Ghi chú: 3 chiến lược v1.08 giữ nguyên magic offset cũ (71/76/77) và preset enum 9/10/11 — preset v1.07 vẫn dùng được; kết quả trên là của `Quantum Neon v1.08.ex5` build sau khi siết các hằng số trong `DemarkEngine.mqh`/`MakerEngine.mqh`/`PivotEngine.mqh`.


**v1.09 — Kết quả MT5 real ticks sau khi tối ưu quản lý lệnh (§9.6) & nâng cấp Iron (§8.5)** (cùng điều kiện: real ticks, delay 100 ms, M1, 10k, Risk 0.5%/lệnh):

| Chiến lược v1.09 | 2024 | 2025 | 2026 | 08–12/2026 | 2019–2026 (8 năm, compounding) |
|---|---|---|---|---|---|
| **DeMark TD Continuation** (không đổi v1.08) | 115 lệnh · +727,39 · PF 1.17 · DD 9.03% | 122 · +3 124,02 · PF 1.76 · DD 6.57% | 107 · +1 469,02 · PF 1.42 · DD 8.56% | 47 · +1 068,05 · PF 1.86 · DD 3.08% | 921 · +8 629,47 · PF 1.23 · DD 15.97% |
| **Market Maker Sweep v1.09** (trail 3.75×ATR từ 2R, TP cap 12R) | 100 · +1 999,89 · PF 1.48 · DD 9.73% | 98 · +2 879,07 · PF 1.71 · DD 10.89% | 95 · +4 104,58 · PF 2.04 · DD 8.01% | 42 · +1 889,68 · PF 2.33 · DD 4.95% | 869 · +33 564,47 · PF 1.64 · DD 25.56% |
| **Pivot & Key Levels v1.09** (SL 1.25ATR, TP 3.5/5.5R) | 168 · +653,91 · PF 1.10 · DD 8.11% | 192 · +3 479,86 · PF 1.50 · DD 9.46% | 182 · +1 402,34 · PF 1.24 · DD 7.95% | 67 · +873,88 · PF 1.43 · DD 5.63% | 1 341 · +8 558,82 · PF 1.15 · DD 17.21% |
| **Iron Stops v1.09** (§8.5) | 115 · +751,81 · PF 1.20 · DD 6.69% | 113 · +1 257,03 · PF 1.37 · DD 6.07% | 119 · +2 294,93 · PF 1.70 · DD 5.82% | 55 · +949,12 · PF 1.75 · DD 4.27% | 911 · +6 697,65 · PF 1.19 · DD 28.27% |

So với v1.08 (bảng trên): Market Maker +96% (2024), +29% (2025), **+558%** (2026), +136% (Aug); Pivot +16%/+34%/**+138%**/+30%; Iron so với v1.06b: +141%/+929%/+58%/−2% (Aug) và tổng 3 năm ×2.28; DeMark giữ nguyên (đã test trailing/BE/TP thấp — không tốt hơn, §9.6).

### 9.5 Hạn chế & lưu ý vận hành

- QN **không gọi 3 indicator .ex5** và không dùng DLL; không tái tạo dashboard/thống kê/Telegram/alert của indicator — chỉ áp dụng phần logic tín hiệu đã nghiên cứu, thêm bộ lọc trend/session/multi-TF và bracket SL/TP R-multiple để có edge ổn định trên XAUUSD.
- Tín hiệu v1.08/v1.09 tính trên **M30/H1 (+ trend H4/D1/H1)** bất kể khung chart đang mở; gắn chart nào cũng được (H1/M15/M5/M1…), nhưng cần đủ lịch sử H1/D1 (vài trăm nến) để EMA200/ATR14 chín. Trailing/BE v1.09 (`QN_SuTrailTick`) cần dữ liệu **M5** (terminal tự tải/sync; trong tester M1 dựng M5 tự động).
- Giả định **server offset theo US DST** (180′ mùa hè / 120′ mùa đông) giống Vantage/XAUUSD+ và Iron Stops; broker khác múi giờ/schedule DST cần chỉnh `QN_SuServerOffsetMin` trong `StratUtil.mqh` để phiên UTC (prev-day 07–20, London 12–20) chính xác.
- Tham số là hằng số `#define` (`DM_*`, `MM_*` gồm `MM_TRAIL_MULT 3.75`, `MM_TRAIL_START_R 2.0`, `MM_TP_*_R 12.0`; `PV_*` gồm `PV_SL_ATR_MULT 1.25`, `PV_TP_BRK_R 3.5`, `PV_TP_REJ_R 5.5`; `IRON_H4_TREND 1`, `IRON_SKIP_HOURS 0x00`, `IRON_MIN_SPAN_PCT 0.0`, `IRON_SL_SPAN 1.5`, `IRON_TP_R 4.0`, `IRON_BE_R 2.0`; `QN_SuSendBracket` / `QN_SuSendBracketSL` / `QN_SuTrailTick` dùng chung); đổi thông số cần build lại bằng `python ea/QuantumNeon/build.py`.
- Kết quả backtest M5-path Python (2019–2026) và MT5 real ticks khớp về số lệnh/netR (chênh lệch do ATR MT5 Wilder, spread/slippage thực, làm tròn lot min 0.01 và compounding). Luôn chạy demo trước khi live; có thể bật `InpDailyLossPct` / `InpMaxDrawdownPct`. **Lưu ý DD dài hạn (2019–2026, compounding, risk 0,5%/lệnh):** Iron 28,3%, MM 25,6%, Pivot 17,2%, DeMark 16,0% — DD theo từng năm riêng lẻ chỉ 4–12% nhưng cộng dồn qua nhiều năm tăng lên; trailing v1.09 cần M5 history và chạy đúng chu kỳ nến M5; nếu restart giữa lệnh, MFE/trail khởi tạo lại từ giá hiện tại (SL cũ giữ nguyên, không nới).

### 9.6 Nghiên cứu quản lý lệnh v1.09: trailing stop, breakeven, partial, giảm/tăng TP-SL (theo yêu cầu người dùng)

**Câu hỏi:** "đã thử trailing stop + breakeven + giảm tỉ lệ TP/SL để tăng winrate và lợi nhuận chưa, có ổn hơn không"; và với Iron Stops "mở khóa bộ lọc để tăng lệnh + trailing stop + tư duy TP/SL... SL xa hơn cũng ổn miễn hiệu quả". Yêu cầu test kỹ, nhiều trường hợp, không hời hợt.

**Phương pháp & công cụ:**
- Mở rộng backtester M5-path (`m5bt.py`) thêm: trailing chandelier theo ATR(TF) hoặc theo R (kích hoạt sau `startR`), breakeven theo R, partial TP theo R, TP cap theo R, và biến thể **same-bar thận trọng** (giả định trong cùng nến M5 giá chạm extreme lợi rồi quay đầu chạm stop mới — đo độ nhạy với đường đi intrabar) để tránh đánh giá quá lạc quan trailing.
- Quét grid rộng cho từng chiến lược trên tín hiệu v1.08 (2019–2026, spread floor 10 điểm + slip 2, SL-first, 1 vị thế): TP thấp 1–5R, TP cao 6R, BE 0.5–2.5R, partial 30–50%, trailing ATR 1.5–4.5×ATR × start 0–2.5R, trailing R 0.5–1.5R, SL ATR 0.75–3.0 (Pivot/DeMark) hoặc buffer ±0–1.25ATR (MM), body filter 0.30–0.45; với Iron thêm 5 tổ hợp bộ lọc × SL 1.0–2.5×span × TP 2–6.5R × BE/trailing/partial.
- **Trọng tài cuối cùng là MT5 real ticks** (vì mô hình same-bar chỉ là biên độ xấu nhất; engine MQL dùng trailing theo nến M5 đóng đúng như mô hình chính, không dùng tick trong nến để dời stop).

**Kết quả tóm tắt từng chiến lược (Python 2019–2026, avgR/netR/DD tính theo R; WR = winrate):**

1. **DeMark TD — giữ nguyên SL 2.0ATR + TP 4R (không trailing/BE/TP thấp).**
   - Giảm TP làm tăng WR mạnh nhưng giảm lợi nhuận: TP1.0 WR 52.4% netR 72.5 (vs base 24.2%/190.8); TP2.0 36.0%/94.0; TP3.0 28.6%/145.8; TP4.0 24.2%/**190.8**; TP5.0 20.2%/172.6.
   - BE 0.5/1.0/1.5R + TP4R: WR 10.7–17.9%, netR 110–141 (DD 49–59) — giảm cả WR lẫn lợi nhuận vì SL về entry bị quét rồi giá đi tiếp; partial 1R 30–50%: WR ~51%, netR 86–108; trailing ATR 1.5–3.0 từ 0–1R: WR 37–52%, netR 23–103 (DD 37–61); trailing rộng 4–4.5ATR từ 2R + cap: SL2 TR4.5s2 netR 193.6 avgR0.216 WR32% DD38.3 nhưng Aug chỉ +14.1R (vs +33.3R của base). TP6R + H1 all sessions: netR 197.8 avgR0.259 DD33, 7/8 năm dương nhưng Aug +17.3R kém hơn base.
   - **Chọn:** giữ bracket tĩnh SL 2.0×ATR14(TF) + TP 4R như v1.08 (netR 190.8, DD 30R, Aug +33.3R PF 2.15 — cao nhất về lợi nhuận & ổn định giai đoạn gần).

2. **Market Maker — thêm chandelier trail 3.75×ATR(TF) từ +2R, TP cap 12R (bỏ TP thấp/BE).**
   - TP thấp/BE thường tăng WR nhưng giảm netR: TP1.0 WR 51.4% netR 21.2; TP2.0 35.9%/74.1; TP3.0 29.6%/163.3; TP4.0 23.8%/152.3; TP5.0 20.7%/173.8 (base 22.6%/166.9); BE1.5 netR 129.0; partial 2R 30% netR 154.3 WR37.2%.
   - **Trailing rộng để winner chạy là đột phá:** trail 3.5–4.5×ATR từ 2R (không TP) cho netR 345–380R so với 166.9R base, PF 1.57–1.63, WR 23–25%, plateau rộng (start 0–2.5R đều 345–369R; mult 3.5/3.75/4.0/4.125/4.25/4.5 đều 312–370R). Vì 2019 âm nhẹ (−12.5R) khi thả tự do, thêm **TP cap 12R** biến thành **8/8 năm dương**: TR4.0s2 cap12 netR 367.0, worst +2.6R, DD 35.7R, Aug +33.2R PF2.30; TR3.75s2 cap12 netR 370.0, worst +2.8R, DD 44.5R, Aug +45.3R PF2.73, 2026 +84.8R. Same-bar conservative: 340.8–341.4R (vẫn gấp đôi base). SL buffer rộng hơn (0.5–1.25 ATR) giảm số lệnh/netR — giữ SL cấu trúc 0.25ATR.
   - **Chọn & MT5 xác nhận:** trail 3.75×ATR14(TF) từ +2R, TP cap 12R, không BE. MT5 real ticks: 2024 +1 999,89 (PF 1.48), 2025 +2 879,07 (PF 1.71), 2026 +4 104,58 (PF 2.04), 08–12/2026 +1 889,68 (PF 2.33, DD 4.95%) — vs v1.08 lần lượt +1 019,96 / +2 231,38 / +623,77 / +801,89.

3. **Pivot & Key Levels — chọn bracket tĩnh SL 1.25×ATR(H1), TP 3.5R breakout / 5.5R rejection (không trailing).**
   - Giảm TP: TP1–2R tăng WR (37–51%) nhưng netR chỉ 76–179; SL rộng 1.5–2.5×ATR đều kém hoặc tương đương; body filter 0.30–0.45 ổn định quanh 0.40.
   - **Tối ưu tĩnh:** SL 1.25×ATR + TP 3.5R/5.5R: 8/8 năm dương, worst +10.5R, netR 237.1 (vs base 194.0), n 1 331 (vs 1 141), avgR 0.178, WR 24.0%, DD 33.5R, Aug +25.3R PF1.54 (base +22.9R). Các lân cận SL 1.125–1.375 × TP 3.25–4.0 / 4.5–5.5 đều 8/8 năm dương (netR 200–233R) → plateau tốt.
   - Trailing hấp dẫn trên giấy (SL1.0 + trail 2.5ATR từ 1R + BE1.5: netR 317.9R, n 1 752) nhưng **nhạy với giả định intrabar**: same-bar conservative tụt còn 230.5R (6/8 năm dương, DD 44.9R), thấp hơn cấu hình tĩnh 237.1R → loại để tránh phụ thuộc đường đi tick.
   - **MT5 xác nhận:** 2024 +653,91 (PF 1.10), 2025 +3 479,86 (PF 1.50), 2026 +1 402,34 (PF 1.24), 08–12/2026 +873,88 (PF 1.43) — vs v1.08 +566,06 / +2 597,02 / +589,46 / +670,21.

4. **Iron Stops — xem chi tiết §8.5:** mở khóa skip-hours & vol floor (chỉ giữ H4 EMA50/200), SL 1.5×span + TP 4R + BE 2R; trailing R/ATR tăng WR (33–36%) nhưng giảm netR (95–123R vs 150.8R) nên không dùng. MT5: 2024 +751,81 / 2025 +1 257,03 / 2026 +2 294,93 / Aug +949,12 (tổng 3 năm ×2.28 so với v1.06b).

**Kết luận chung về trailing/BE/giảm R:R:** không có công thức chung — phải test từng chiến lược:
- Với hệ thống **TP cao, ít lệnh, edge từ trend** (MM): trailing rộng kích hoạt muộn (+2R) + TP cap cao là tốt nhất (tăng lợi nhuận ~2.2×, WR ~25–30%, 8/8 năm dương).
- Với hệ thống **đã có RR tốt và tín hiệu đảo chiều ngắn** (DeMark): trailing/BE/TP thấp đều làm giảm avgR; bracket tĩnh 4R tốt nhất.
- Với hệ thống **nhiều lệnh, edge mỏng** (Pivot): tối ưu tỉ lệ SL/TP (SL chặt hơn nhẹ 1.25ATR, TP 3.5/5.5R) tốt hơn trailing; trailing nhạy đường đi tick.
- Việc **giảm TP để tăng WR** luôn tăng winrate nhưng **giảm lợi nhuận kỳ vọng** (avgR/netR) ở cả 4 chiến lược — cải thiện thực sự đến từ cấu trúc SL/TP hợp lý hơn và trailing có chọn lọc, không phải từ hy sinh R:R.

### 9.7 v1.10 — Sửa lỗi trailing/TP/SL từ quan sát trực tiếp + đa vị thế + checklist đầy đủ

**Quan sát trực tiếp (visual tester MT5):** đã chạy Strategy Tester Visualization (Model=4 real ticks, chart M5, 03/08→03/09/2026, HUD v1.10) và chụp ảnh màn hình tiến trình EA (chart, dashboard, chip trạng thái, bracket BUY/SL/TP, `NEXT ... · M15 MACD`, banner `SIGNAL`), đồng thời instrument backtester M5-path để đếm chính xác hành vi từng lệnh. Kết quả đối chiếu đúng các hiện tượng người dùng báo qua ảnh live:
- **Market Maker v1.09:** trail 3.75×ATR từ +2R nhưng không có sàn lợi nhuận → trong 319 lệnh đã kích hoạt trail có **93 lệnh thoát SL với R<0** (trail nằm dưới entry do risk của pool2 London nhỏ hơn ~2×ATR); ngoài ra TP 12R vẫn tồn tại khi trail active (44 lệnh TP). → v1.10 thêm lock floor +0.5R, ratchet tiers và bỏ TP khi trail active.
- **Iron Stops v1.09:** chỉ có BE +2R, không trail; SL 1.5×span cố định dù span nhỏ; nhiều lệnh đạt gần TP4 rồi quay về entry (BE) hoặc SL. → v1.10 thêm late trail từ +3.5R (lock ≥+1.5R, trail 0.8×ATR15, bỏ TP), giữ BE +2R. Đã test thêm SL floor (ATR15 0.8–4.0, % giá 0.10–0.20%) và SL cấu trúc swing M30 (N=6/10/16/24, buffer 0.1–0.5 ATR): không cải thiện avgR/netR rõ rệt (SL rộng làm giảm số lệnh/avgR) nên không đổi 1.5×span; entry features (dist EMA/ATR, RSI, ret8/16, BB %B, ATR expansion, giờ, thứ) không cho bộ lọc exhaustion đơn điệu (quan hệ chữ U) → không thêm filter tránh overfit.
- **DeMark v1.09 & Pivot v1.09:** bracket tĩnh TP 4R / 3.5R–5.5R không có trail; khi giá tới gần TP rồi quay đầu phải chờ SL/TP. → v1.10 thêm ratchet trail từ +2R + bỏ TP + lock floor; SL giữ cấu trúc (DeMark 2×ATR, Pivot 1.25×ATR).

**Checklist đã thực hiện (tất cả test trên M5-path 2019–2026, có kiểm tra same-bar thận trọng, xác nhận lại MT5 real ticks):**
| Hạng mục | Đã thử | Kết quả / lựa chọn |
|---|---|---|
| Trail có sàn lợi nhuận (không dưới entry) | lockR 0 / 0.1 / 0.25 / 0.3 / 0.5; mult 1.5–4.5×ATR; start 0–2.5R | Bắt buộc lock ≥0.3–0.5R; chọn MM lock 0.5, DM 0.5, PV 0.3, Iron lock 1.5R ở late trail |
| Ratchet thu hẹp khi lãi tăng | 5 bộ tiers (2–3 bậc: 3.5/2.5/1.5; 3.75/2.5/1.8; 4.0/2.0…) | Chọn tiers đa bậc: MM 3.75→2.5@5R→1.5@8R; DM 3.75→2.5@4R→1.8@6R; PV 3.5→2.5@3R→1.5@5R |
| Bỏ TP khi trail active | tp cap 12R + `tp_disable_on_trail`; so với TP tĩnh | Có lợi (tránh cản lợi nhuận), đã hiện thực `BL_ModifySLTP(tp=0)` |
| Breakeven | BE 0.5–2.5R trên cả 4 chiến lược | DM/MM: BE làm giảm netR; Iron giữ BE +2R; Pivot không BE (lock floor thay thế) |
| Partial TP | 30/50/70% tại 0.5–3R, có/không BE, + trail/TP | Tăng WR mạnh (DM 53–60%, MM 53–68%, PV 46–58%, Iron 35–45%) nhưng giảm avgR/netR 20–55% và phụ thuộc lot min 0.01 ở tài khoản nhỏ → nghiên cứu, không đưa vào mặc định |
| Giảm TP để tăng WR | TP 1–5R, BE kèm | Luôn tăng WR nhưng giảm lợi nhuận kỳ vọng; không chọn |
| SL rộng hơn / floor / cấu trúc | DM SL 1.5–3.0ATR×TP; PV SL 0.75–2.5ATR; Iron SL 1–2.5span, ATR floor, % price, swing N6–24; MM buffer 0–1.25ATR | Giữ SL cấu trúc hiện tại (DM 2ATR, PV 1.25ATR, MM ±0.25ATR, Iron 1.5span) — rộng hơn không cải thiện |
| Momentum/stall exit | Give-back 35–50% MFE; đóng dưới EMA9/EMA20 M5; time exit | Giảm netR/avgR (thoát sớm mất winner) → không dùng; ratchet tiers thay thế |
| Đa vị thế đồng thời | max_concurrent 1/2/3/5 cho cả 4 (không chờ lệnh cũ xong) | Tăng ~2× số lệnh và ~1.5–2.7× lợi nhuận 2025–2026; chọn 3 (Iron giữ 3, thực tế ~1/ngày) |
| Cooldown sau exit | đã test cooldown_bars | Không cải thiện rõ → giữ 0 |
| Entry filter Iron (exhaustion) | dist EMA/ATR, RSI15/H1, ret8/16, %B, ATR expansion, giờ, thứ, SL cấu trúc | Không có filter đơn điệu ổn định; giữ nguyên entry gốc + H4 trend |
| Cập nhật trail | theo nến M5 đóng vs same-bar conservative; tick validation bằng MT5 real ticks | M5-close cho kết quả MT5 khớp mô phỏng; same-bar là biên xấu nhất |

**Cấu hình chọn v1.10 & kết quả Python 2019–2026 (1R/lệnh):**
| Chiến lược | Cấu hình v1.10 | Lệnh | PF | WR | avgR | netR | DD(R) | Năm dương | Tháng dương | 2024/2025/2026 | 08–12/2026 |
|---|---|---|---|---|---|---|---|---|---|---|---|
| DeMark | SL2ATR, tiers 3.75/2.5@4R/1.8@6R, lock0.5R, mc3 | 1 703 | 1.26 | 36.5% | 0.165 | 281 | 68 | 6/8 | 52.1% | 25.6 / 79.1 / 108.4 | 99 lệnh · +34.1R · PF1.61 · WR42.4% |
| Market Maker | tiers 3.75/2.5@5R/1.5@8R, lock0.5R, TP bỏ khi trail, mc3 | 1 595 | 1.46 | 36.9% | 0.294 | 468 | 57 | **8/8** | 60.4% | 31.8 / 142.9 / 102.5 | 78 · +38.7R · PF1.88 · WR43.6% |
| Pivot | SL1.25ATR, tiers 3.5/2.5@3R/1.5@5R, lock0.3R, mc3 | 2 866 | 1.30 | 35.2% | 0.193 | 552 | 63 | **8/8** | 55.2% | 84.0 / 134.6 / 91.8 | 162 · +25.7R · PF1.23 · WR30.9% |
| Iron Stops | H4 only, SL1.5span, TP4R, BE2R, late trail +3.5R (0.8ATR15, lock1.5R), mc2 | 938 | 1.26 | 23.2% | 0.186 | 174 | 57 | 7/8 | 55.2% | — | — |
| **Portfolio 4 chiến lược (cộng netR theo tháng)** | chạy chung 4 instance | 7 102 | — | 34.3% | 0.208 | **1 476** | — | — | **56.2%** (2025: 9/12; 2026: 8/12; mean +15.4R/tháng, median +4.1R) | — | — |

**MT5 real ticks v1.10 (Exec delay 100 ms, Period M1, Deposit 10 000, Risk 0.5%/lệnh):**
| Chiến lược | 2024 | 2025 | 2026 | 08–12/2026 |
|---|---|---|---|---|
| **DeMark TD v1.10** | 249 · +305,63 · PF1.04 · WR39,0% · DD13,3% | 263 · +3 403,89 · PF1.44 · WR40,3% · DD15,3% | 250 · +5 158,47 · PF1.70 · WR45,6% · DD12,2% | 107 · +1 284,25 · PF1.52 · WR43,0% · DD5,4% |
| **Market Maker v1.10** | 187 · +753,51 · PF1.12 · WR35,8% · DD12,7% | 181 · +6 216,43 · PF1.98 · WR40,9% · DD12,5% | 198 · +5 414,77 · PF1.76 · WR38,9% · DD10,0% | 80 · +1 643,27 · PF1.81 · WR42,5% · DD6,6% |
| **Pivot & Key Levels v1.10** | 385 · +2 072,32 · PF1.15 · WR38,2% · DD14,2% | 511 · +5 958,69 · PF1.31 · WR34,6% · DD26,7% | 469 · +3 206,85 · PF1.20 · WR33,3% · DD19,9% | 181 · +833,97 · PF1.16 · WR30,9% · DD17,6% |
| **Iron Stops v1.10** | 115 · +715,99 · PF1.19 · WR27,0% · DD6,85% | 113 · +1 206,75 · PF1.36 · WR29,2% · DD6,06% | 119 · +2 392,90 · PF1.74 · WR36,1% · DD5,11% | 55 · +1 406,85 · PF2.12 · WR40,0% · DD4,22% |

**So sánh v1.09 → v1.10 (MT5):** WR tăng ở mọi chiến lược (+10–16pp, riêng Iron Aug +3,6pp và 2026 +1,6pp); số lệnh 2026 ×2,3–2,8 với DeMark/MM/Pivot; lợi nhuận 2026 DeMark +3,5×, MM +32%, Pivot +2,3×, Iron +4%; Aug–Dec 2026 DeMark +20%, Iron +48%, MM −13% (đổi WR 31→42,5% và lock floor an toàn), Pivot −5% net nhưng ×2,7 số lệnh. Đánh đổi: DD tăng (DeMark 8,6→12,2%; MM 8,0→10,0%; Pivot 8,0→19,9%; Iron giảm nhẹ 5,8→5,1%) và 2024 MM/DM yếu hơn do nhiều lệnh hơn trong giai đoạn sideway (vẫn dương: DM +305, MM +754, Pivot +2 072, Iron +716). Tổng lợi nhuận 3 năm 2024–2026: DeMark +8 868$ (v1.09 +5 321$), MM +12 385$ (v1.09 +8 235$), Pivot +11 238$ (v1.09 +5 536$), Iron +4 316$ (v1.09 +4 304$ nhưng Aug tốt hơn nhiều: +1 407 vs +949).

**Trung thực về "tháng nào cũng có cơm ăn":** không thể bảo đảm 100% tháng dương với chiến lược trend trên vàng — mô phỏng portfolio 2019–2026 đạt 56,2% tháng dương (mean +15,4R/tháng, median +4,1R; 2025 9/12 tháng dương, 2026 8/12; tháng âm điển hình −10…−40R, tháng mạnh +80…+150R). Đã thử lọc chế độ ADX/ATR/EMA separation, give-back, EMA stall, cooldown, đổi TP/BE/partial nhưng không nâng tỷ lệ tháng dương lên đáng kể mà thường giảm lợi nhuận; tăng tần suất bằng đa vị thế giúp median tháng và độ đều của lợi nhuận tăng rõ so với v1.09 (netR 3 năm ×1,7–2,9). Muốn phủ tháng sideway cần bổ sung chiến lược mean-reversion/range riêng (ngoài phạm vi 4 chiến lược này).

### 9.8 v1.11 — Siết trailing theo đơn vị R + xác suất trúng đích từng entry (risk sizing) + nghiên cứu thanh khoản/TP-SL cấu trúc

**Yêu cầu người dùng (tóm tắt):** trail dời SL vẫn còn xa; thử tính năng xác suất đúng của mỗi lệnh entry (lệnh tỉ lệ thắng cao → lot lớn, thấp → lot nhỏ), mở rộng sang TP/SL/trailing, đo thanh khoản & các vùng thanh khoản giá có thể chạy tới để đặt TP/SL đúng chỗ thay vì R:R cố định; SL rộng hơn TP được phép; ưu tiên lợi nhuận, DD tới 70–80% chấp nhận được; ước muốn tháng nào cũng dương.

**Nghiên cứu (M5-path 2019–2026, XAUUSD+, 1R = risk ban đầu; tái sử dụng `m5bt.py`, `v108_streams.py`, `iron_streams.py`; file kết quả `v111_*.csv/txt/pkl` trong thư mục làm việc tạm):**

1. **Trailing stop — vì sao "xa" và cách siết:** v1.10 dùng chandelier `mult × ATR14(signal TF)`. Quy đổi ra R: DeMark `3.75×ATR / 2ATR = 1.875R`, Pivot `3.5/1.25 = 2.8R` (3.0R sau khi đổi SL 1.25ATR), Market Maker trung vị `3.75 × ATR / risk ≈ 3.3R` (p90 ≈ 8.5R) vì risk MM là sweep-bar nhỏ hơn ATR khá nhiều. Đã quét:
   - ATR mult 1.0–3.0, start 1.0–2.0, lock 0.2–0.5; trail cố định theo R (0.6–1.5R) và tiers theo R (T1…T9, ví dụ `1.5R→2.0R, 3R→1.25R, 5R→0.75R`); cap `dist = min(ATR·mult, capR·R)`; MFE-fraction `dist = min(frac·MFE, capR·R)`; give-back 30–40% MFE; stall exit theo EMA9/20 M5; partial 0.5–2R kèm trail/BE.
   - Kết quả: trail càng siết càng tăng WR (start +1.0R → WR 51–53% cả 3 chiến lược) nhưng avgR/netR giảm 35–50% so với baseline v1.10 vì cắt winner sớm; MFE-fraction không cap bị outlier giữ lệnh nhiều năm (bỏ, đã cap thử lại); give-back/stall/partial đều giảm netR.
   - Lựa chọn cân bằng (netR giữ ~85–90% baseline, trail ngắn hơn rõ rệt, đơn vị R dễ hiểu khi live):
     * **Market Maker:** trail cố định **1.75R** từ **+2R**, lock **+0.4R** (thay 3.75ATR ≈ 3.3R).
     * **DeMark / Pivot:** trail cố định **2.0R** từ **+1.5R**, lock **+0.2R** (thay 3.75/3.5ATR). Với start +1.5R và lock +0.2R, SL bám sát giá hơn và WR tăng 36.5→42.9% (DM), 35.2→42.6% (PV).
     * **Iron Stops:** giữ late trail 0.8×ATR15 từ +3.5R, lock 1.5R, BE +2R, TP 4R — thử start 2.0–3.0R / lock 0.5–1.5 / không BE đều giảm netW (232R → 126–212R).
   - Bỏ TP broker khi trail active tiếp tục bật; TP cap 12R giữ nguyên.

2. **Xác suất trúng đích từng entry → sizing:**
   - Định nghĩa nhãn: `hit2 = 1` nếu giá đạt **+2R trước khi chạm SL trong 48h** (mfeR ≥ 2.0, đo bằng kịch bản chỉ SL, không TP/trail, max_concurrent = tất cả để không thiên lệch). Tỉ lệ cơ sở ~35–36% cho cả 4 chiến lược.
   - Feature tính tại nến tín hiệu đã đóng (không lookahead): body ratio, wick thuận/nghịch, RSI14, khoảng cách EMA20/50/200 theo ATR, trend alignment D1/H4/H1, ATR ratio (ATR14 / trung bình 50 ATR trước), ATR%, risk_atr, room tới PDH/PDL, vị trí trong biên ngày, pool/rule/level type (Pivot), H1 wick & ret16 & span/ATR (Iron).
   - Mô hình logistic (L2 C=0.3, feature clip p1–p99, chuẩn hoá rồi quy về hệ số raw để port sang MQL). Đánh giá **walk-forward** (train các năm trước → test năm sau, 2021–2026):
     * AUC trung bình theo năm: DM 0.52, MM 0.52–0.53, PV 0.56, Iron 0.55; decile OOS: tầng xác suất cao có avgR cao hơn rõ (ví dụ PV top 20% avgR 0.445 vs bottom 20% ≈ 0.00; MM 0.457 vs 0.155; DM 0.417 vs 0.064; Iron 0.376 vs 0.162) dù WR chỉ tăng nhẹ.
     * Quy tắc sizing: dùng **tam phân vị xác suất huấn luyện** (mở rộng theo năm, không lookahead): `p ≤ q20 → risk×0.5`, `p ≥ q80 → risk×2.0`, còn lại `×1.0`. Kết quả mô phỏng có sizing (weighted R = R × hệ số) trên **portfolio 4 chiến lược MIX** (MM trail 1.75R start 2.0 lock 0.4 mc5; DM 2.0R start 1.5 lock 0.2 mc5; PV 2.0R start 1.5 lock 0.2 mc8; Iron base mc3):
       - Không sizing: 9 321 lệnh, netR 1 880.8, WR 39.7%, DD 155R, 56.2% tháng dương.
       - Có sizing: netR **3 043.4** (+62%), WR_w 40.2%, PF_w 1.38, DD_w 278R, 55.2% tháng dương (96 tháng), mean +31.7R/tháng, worst −100.6R; năm 2024/2025/2026 = +203/+1042/+805R (riêng Aug–Dec 2026 +308R); 2019–2026 đều dương. Kiểm tra với ngưỡng p cố định lấy từ 2021–2022 (không dùng phân vị trượt) vẫn đạt netR 2 996R.
       - Compounding tham chiếu (fixed-fraction, risk cơ sở 0.5%/lệnh × hệ số, 1R = 0.5% equity): max DD ~76% (trong ngưỡng 70–80% người dùng chấp nhận); risk cơ sở 0.3% → DD ~57%; 0.2% → ~50%. MT5 real ticks bên dưới dùng preset Risk 0.5% như các bản trước để so sánh.
   - Hệ số MQL (raw space, fit lại trên feature đã clip p1–p99 đúng bằng bounds dùng trong MQL):
     * **MM**: `z = -0.92216 + 0.405059·bodyf + 0.138488·wick - 0.168338·risk_atr + 0.043636·sep200 - 0.339546·d20 + 2.074348·rsi + 0.110570·aratio + 0.057203·room_day`, ngưỡng p_lo=0.3196, p_hi=0.4023.
     * **DM**: `z = -0.80923 + 0.021501·sep200 + 0.088306·sep + 0.040898·d50 + 0.021983·room_day - 0.210531·wick`, p_lo=0.3173, p_hi=0.3879.
     * **PV**: `z = -0.36703 + 0.157651·posday - 0.022653·room_day - 0.445963·rsi - 0.810437·atrp - 0.011772·is_brk + 0.011312·g_day + 0.259801·g_week - 0.109863·g_round + 0.018213·sess`, p_lo=0.3151, p_hi=0.3930.
     * **Iron**: `z = -0.74270 - 0.769537·wickH1 - 0.566330·aratioH1 + 0.026018·ret16 + 0.483683·span_atr`, p_lo=0.3077, p_hi=0.4128.
     * Ngưỡng p_lo/p_hi là q20/q80 của phân bố p mô hình cuối trên 2019–2026 (tương đương phân loại 20% thấp / 60% giữa / 20% cao như scheme expanding theo năm trong nghiên cứu); là ngưỡng tuyệt đối cố định nên có thể trôi nếu phân bố feature đổi mạnh.
     * Mỗi engine tự tính feature trên TF tín hiệu tại bar đóng (dùng SMA-ATR/ATR-ratio/EMA/RSI trong `StratUtil.mqh`), gọi `QN_SuProbMult`, truyền `riskMult` vào `QN_SuSendBracketSL` → `QN_SuScaledLots` (risk% × mult; Fixed mode nhân fixedLot × mult nhưng có fallback về fixedLot gốc nếu kết quả dưới min lot — không bỏ lệnh). Nếu thiếu dữ liệu chỉ báo → mult = 1.0 (an toàn).
   - **Sửa từ audit độc lập (read-only review):** (1) `QN_SuTrailTick` giờ chỉ xoá TP broker SAU khi SL trail/lock đã đặt thành công; nếu giá đã vượt qua stop trail/lock (`okDist` fail) thì đóng market (`QN|trail-stop`) thay vì để SL cũ — đảm bảo profit floor đúng như mô phỏng; (2) Fixed-lot mode 0.5× không còn bị `BL_NormLot` làm tròn về 0 và bỏ lệnh (fallback lot gốc); (3) fit lại hệ số/ngưỡng trên feature đã clip (đồng bộ MQL–Python); (4) `QN_IronInit` kiểm tra đủ handle `hIrAtr15`; metadata MQ5 `#property version`/log `QN_INIT` lên 1.11.

3. **Thanh khoản / vùng thanh khoản & TP-SL cấu trúc (đã thử, KHÔNG đưa vào mặc định):**
   - Xây pool thanh khoản từ dữ liệu biết trước tại nến tín hiệu: PDH/PDL, PWH/PWL, pivot P/S1–S3/R1–R3, round 25/50/100 quanh PDC + round kế tiếp quanh giá (3 bước), swing high/low 10/20 nến. Thử TP tại pool gần nhất/thứ 2/thứ 3 (đặt trước pool 0.08ATR), SL cấu trúc sau pool phía sau (pool gần nhất/thứ 2, buffer 0.15ATR, clip 0.75–4 ATR), "wider of baseline & structural", kèm/không kèm trail:
     * TP theo pool luôn kém baseline trail: avgR 0.07–0.15 so với 0.16–0.30 (MM/DM/PV/Iron); TP gần (median 0.4–0.8R) chặn winner, TP xa hiếm khi chạm.
     * SL cấu trúc sau pool thứ 2 + TP 3R cải thiện nhẹ netR trên DM/MM (327–330R vs 281R) nhưng WR giảm (30% vs 36.5%) và không vượt được cấu hình trail+R-sizing; Iron SL cấu trúc vẫn kém 1.5×span.
     * **SL rộng hơn TP** (nhân SL 1.0–2.5× baseline × TP 0.5–3.0R của risk mới): WR tăng (DM/MM tới ~45% ở SL×2–2.5 + TP 1.5R) nhưng avgR/netR thấp hơn (0.12–0.28R, netR 150–330R) và giảm số lệnh do giữ lâu blocking; không chọn.
     * **Liquidity-ladder trailing** (khi giá vượt pool → dời SL về sau pool): nếu chỉ ladder, lệnh thắng chạy nhiều năm, chiếm slot (kết quả ảo, loại); ladder + trail ATR/R làm SL quá sát pool gần → bị swept, avgR 0.02–0.09; loại.
   - Kết luận trung thực: bằng chứng 2019–2026 không ủng hộ thay R:R/trail bằng TP/SL theo vùng thanh khoản tĩnh; giữ SL/TP cấu trúc hiện tại + trail theo R + sizing theo xác suất.

4. **Đa vị thế & DD:** tăng trần đồng thời MM/DM 5, PV 8 (PV trước đây mc3 bỏ ~32% tín hiệu; mc8 vào ~98% và netR mc3→mc8 tăng ~+88% trong mô phỏng). Iron giữ 3 (thực tế ~1/ngày). Engine vẫn dùng chung `QN_SuEntryAllowed(..., maxPos)`; cùng chiến lược có thể mở nhiều lệnh cùng hướng khi đủ điều kiện tín hiệu (đúng yêu cầu "không chờ lệnh cũ xong").

**Kết quả Python 2019–2026 chọn cấu hình v1.11 (M5-path, có weighting theo xác suất OOS walk-forward):**
| Chiến lược | Cấu hình v1.11 | Lệnh | WR | WR_w | avgR (chưa weight) | netR (chưa weight) | netW (weighted) | PF_w | DD_w (R) | Tháng dương | 2024/2025/2026 (weighted R) | 08–12/2026 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Market Maker | trail 1.75R từ +2R, lock 0.4R, TP cap 12R bỏ khi trail, mc5, prob 0.5/1/2× | 1 712 | 36.9% | 37.8% | 0.263 | 449.5 | 809.4 | 1.52 | 59.7 | 60.4% | 74.0 / 264.8 / 125.7 | +47.4R |
| DeMark | SL 2ATR, trail 2.0R từ +1.5R, lock 0.2R, mc5, prob sizing | 1 823 | 42.9% | 43.2% | 0.177 | 321.8 | 477.0 | 1.33 | 111.9 | 46.9% | 32.0 / 171.9 / 175.9 | +56.3R |
| Pivot | SL 1.25ATR, trail 2.0R từ +1.5R, lock 0.2R, mc8, prob sizing | 4 844 | 42.6% | 43.0% | 0.193 | 934.5 | 1 524.5 | 1.36 | 217.0 | 53.1% | 79.7 / 581.3 / 393.2 | +125.0R |
| Iron Stops | giữ v1.10 (H4, SL1.5span, TP4R, BE2R, late trail +3.5R lock1.5R, mc3) + prob sizing | 942 | 23.2% | 23.1% | 0.186 | 175.0 | 232.4 | 1.28 | 116.8 | 53.1% | 17.5 / 23.9 / 110.5 | +78.9R |
| **Portfolio 4 chiến lược (MIX)** | chạy chung 4 instance, risk× hệ số xác suất | 9 321 | 39.7% | 40.2% | — | 1 880.8 | **3 043.4** | 1.38 | 278.4 | **55.2%** (96 tháng, mean +31.7R/tháng, median ~+6R, worst −100.6R, best +442R) | 96 tháng | 203.2 / 1 041.9 / 805.3 | +307.7R |

**MT5 real ticks v1.11 (bản cuối sau audit fixes; Exec delay 100 ms, Period M1, Deposit 10 000, Risk 0.5%/lệnh — risk×hệ số xác suất nên lệnh top có thể tới 1%/lệnh, lệnh bottom 0.25%):**
| Chiến lược | 2024 | 2025 | 2026 | 08–12/2026 |
|---|---|---|---|---|
| **DeMark TD v1.11** | 280 lệnh · +253,36 · PF1.03 · WR43,2% · DD18,3% | 311 · +6 180,58 · PF1.56 · WR45,0% · DD19,8% | 286 · +6 646,43 · PF1.78 · WR52,5% · DD13,7% | 124 · +2 231,25 · PF1.70 · WR48,4% · DD10,3% |
| **Market Maker v1.11** | 202 · +3 420,83 · PF1.39 · WR37,6% · DD15,6% | 190 · +10 065,24 · PF2.26 · WR41,1% · DD13,4% | 208 · +1 665,53 · PF1.19 · WR37,5% · DD14,7% | 80 · +1 273,52 · PF1.47 · WR42,5% · DD8,0% |
| **Pivot & Key Levels v1.11** | 504 · +5 406,70 · PF1.24 · WR42,5% · DD28,0% | 807 · +27 058,87 · PF1.69 · WR44,0% · DD34,5% | 691 · +7 691,27 · PF1.36 · WR42,4% · DD22,6% | 255 · +2 017,79 · PF1.37 · WR40,0% · DD18,9% |
| **Iron Stops v1.11** | 115 · +521,17 · PF1.14 · WR27,0% · DD9,1% | 113 · +1 964,40 · PF1.50 · WR29,2% · DD5,4% | 117 · +3 465,81 · PF1.96 · WR36,8% · DD5,5% | 54 · +2 091,78 · PF2.58 · WR40,7% · DD5,3% |

**So sánh v1.10 → v1.11 (MT5 real ticks, bản cuối):**
- DeMark: 2024 306→253 (−17%, nhưng PF 1.03 vẫn dương), 2025 +82% (3 404→6 181), 2026 +29% (5 158→6 646), Aug–Dec +74% (1 284→2 231); WR +4–7pp; DD ~13,7–19,8%.
- Market Maker: 2024 ×4,5 (754→3 421), 2025 +62% (6 216→10 065), Aug −22% (1 643→1 274), **2026 −69% (5 415→1 666)** — trail 1.75R cắt các winner trend lớn của vàng 2026 (đánh đổi trực tiếp của việc siết trail; tổng 3 năm 2024–2026 vẫn +22%: 15 152$ vs 12 385$). WR gần như giữ nguyên; DD ~8–16%.
- Pivot: 2024 +161% (2 072→5 407), 2025 ×4,5 (5 959→27 059), 2026 +140% (3 207→7 691), Aug +142% (834→2 018); WR +5–10pp; DD 14,2→28,0% / 26,7→34,5% / 19,9→22,6% / 17,6→18,9% (cao hơn, trong ngưỡng chấp nhận).
- Iron: 2024 −27% (716→521, PF 1.14 vẫn dương), 2025 +63% (1 207→1 964), 2026 +45% (2 393→3 466), Aug +49% (1 407→2 092); WR giữ nguyên; DD ~5–9%.
- Tổng 3 năm 2024–2026 (4 chiến lược): v1.10 36 806$ → v1.11 **74 340$ (+102%, ×2,0)**; riêng 2024: 3 847$ → 9 602$ (×2,5); 2025: 16 786$ → 45 269$ (×2,7); 2026: 16 173$ → 19 469$ (+20%); 08–12/2026: 5 168$ → 7 614$ (+47%).

**Trung thực về hạn chế / rủi ro v1.11:**
- Mô hình xác suất chỉ có edge khiêm tốn (AUC walk-forward OOS ~0.52–0.56, p ~0.35 ± 0.08); lợi ích chủ yếu đến từ việc tăng lot top 20% / giảm bottom 20%, nên DD tăng ~1,3–1,8× so với không sizing (portfolio DD_w 278R; compounding risk 0.5% cơ sở → max DD ~76%, risk 0.3% → ~57%, 0.2% → ~50%). Nếu người dùng muốn DD thấp hơn có thể giảm `InpRiskPercent` xuống 0.3 hoặc tắt sizing (không có input bật/tắt sizing riêng — hiện bật mặc định theo yêu cầu; có thể thêm nếu cần).
- Threshold xác suất cố định lấy từ phân bố p của mô hình trên 2019–2026; nếu chế độ thị trường thay đổi mạnh khiến p lệch khỏi khoảng [p_lo, p_hi], tỷ lệ lệnh ×2 hoặc ×0.5 sẽ trôi (không có cơ chế tự hiệu chỉnh trực tuyến — cần theo dõi định kỳ).
- Market Maker 2026 kém hơn v1.10 do trail siết; nếu ưu tiên năm 2026 tuyệt đối có thể tạm quay lại trail 3.75×ATR cho riêng MM (chỉ đổi 3 hằng số trong `MakerEngine.mqh`).
- Portfolio 2019–2026 đạt 55–56% tháng dương (không phải 100%); các tháng âm thường −20…−100R (weighted), tháng mạnh +150…+440R. Muốn phủ tháng sideway vẫn cần chiến lược mean-reversion/range bổ sung (ngoài phạm vi).
- Kết quả MT5 dùng spread/slippage tester Vantage; live cần xác nhận thêm do sizing ×2 trên top 20% làm biến động equity tăng.
- Khác biệt nhỏ còn lại giữa MQL và Python (chấp nhận): Iron trail dùng ATR14(M15) Wilder (iATR) lấy tại lần thấy vị thế đầu tiên thay vì SMA-ATR tại signal bar; MM/DM/PV vẫn giữ TP cap 12R làm lưới an toàn (research không đặt TP) — chỉ khác khi một nến M5 nhảy từ dưới vùng kích hoạt trail lên ≥12R; MQL áp dụng trail/BE từ nến entry nếu fill đúng mốc mở M5; đa vị thế yêu cầu tài khoản **hedging** (netting sẽ gộp lệnh cùng magic — không dùng cho tài khoản netting).

### 9.9 v1.12 — Chiến lược Pullback Mean-Reversion + chế độ Combo (gộp 5 chiến lược)

**Yêu cầu người dùng:** bổ sung chiến lược mean-reversion/range để phủ các tháng sideway (đã được cho phép tự do nghiên cứu/thêm), và thử ý tưởng "chiến lược gộp" chạy chung nhiều chiến lược để bù trừ/cải thiện lẫn nhau.

**1. Nghiên cứu mean-reversion/range (M5-path 2019–2026, `mr_lib.py`/`exp_mr1.py`/`exp_mr2.py`/`exp_mr4.py`):**
- Đã thử và **loại vì thua lỗ/không ổn định** trên vàng:
  * Range fade tại PDH/PDL (RSI cực trị + gần biên ngày, ADX H1 < 20–25): avgR −0.3…−0.8R, PF 0.2–0.6.
  * Failed-breakout fade PDH/PDL/PWH/PWL (ADX 20–30, probe 0.1–0.2ATR, nhiều mức SL/TP): PF 0.85–0.95 ở cấu hình tốt nhất, netR âm trên hầu hết năm.
  * Bollinger(20,2/2.5) + RSI fade (H1/M15, có/không lọc regime H4 ADX<18–22 và |EMA50−EMA200| H4 < 1–2 ATR): tất cả cấu hình đều ≤ 0 netR đáng kể (vài cấu hình nhỏ lẻ 5–25R/8 năm nhưng chỉ ~20–170 lệnh, không đủ độ tin cậy).
  * Kết luận: vàng 2019–2026 trend đủ mạnh để fade thuần thua; không đưa vào EA.
- Chiến lược mean-reversion **có edge** là pullback theo trend (mua dip trong xu hướng tăng / bán rally trong xu hướng giảm):
  * Tín hiệu M15: H4 EMA50/200 xác định chiều; mua khi trend H4 tăng, RSI14(M15) < 35 và close > EMA200(M15); bán đối xứng (RSI > 65, close < EMA200).
  * SL = đáy/đỉnh swing 6 nến M15 trước đó −/+ 0.2×ATR14(M15, SMA); lọc risk ∈ [0.4, 6.0]×ATR; TP = 3R; time exit 48h.
  * Mô phỏng 2019–2026: n 805, PF 1.22, WR 28.9%, avgR 0.153R, netR 123R, DD 37R, 6/8 năm dương (2019–2021 hơi âm, 2022–2026 dương đều 23–34R/năm); 54.3% tháng dương; **bù được nhiều tháng âm của MIX**: 2024-10 +11R, 2024-11 +7R, 2024-12 +6R, 2025-08 +8R, 2025-11 +6R, 2026-03 +16R, 2026-07 +11R.
  * Mô hình xác suất cho MR (4 feature: f_rsi, f_d20, f_sep200, f_wick; nhãn hit +2R trước SL 48h, tỉ lệ cơ sở 18%): hệ số raw `z = -1.21401 - 6.652133·f_rsi + 1.482338·f_d20 + 0.08302·f_sep200 + 0.327359·f_wick`, clip feature: f_rsi [-0.5645,-0.3011], f_d20 [-3.8565,-1.1747], f_sep200 [1.7633,11.6922], f_wick [-1.3255,0.9605]; p_lo=0.1022, p_hi=0.2559 (q20/q80) → risk mult 0.5/1/2×. Weighted walk-forward: netR 242R (vs 123R không sizing), WR_w ~30%.
  * Engine mới `MeanRevEngine.mqh`: TÍN HIỆU theo nến M15 đóng, magic base+72, tối đa 6 vị thế, TP/SL bracket + time exit 48h, không trail (đúng mô phỏng).

**2. Chế độ Combo (enum `QN_STRAT_COMBO = 13`, tên "Combo (All 5 Strategies)"):**
- Một instance EA chạy đồng thời 5 engine: DeMark + Market Maker + Pivot & Key Levels + Iron Stops + MR Pullback; mỗi engine giữ magic riêng (base+76/77/71/75/72), giữ nguyên logic entry/SL/TP/trail/sizing xác suất của từng engine.
- Thêm chốt tổng exposure dùng chung: `QN_SuComboAllows()` chặn entry mới khi tổng vị thế mở của cả EA (mọi magic trong base..base+80) đã đạt `g_qnComboMaxTotal = 10` (mỗi engine vẫn giữ trần riêng 5/5/8/3/6). `QN_SuTrailTick` chuyển sang gate M5 theo từng magic để 5 engine cùng trail trong một tick (trước đây một biến `g_suTrLastM5` toàn cục sẽ làm engine gọi sau bị bỏ qua).
- Mô phỏng portfolio (MIX 4 chiến lược + MR, weighted theo xác suất, 2019–2026): MIX-only net 3 043R / 55.2% tháng dương → thêm MR **3 285R / 58.3% tháng dương**; thêm trần tổng 10 vị thế: 3 095R / 58.3% / worst month −103R (DD 285R); nếu thêm trần cùng chiều 5 vị thế: net 2 334R nhưng 62.5% tháng dương, worst −71R, DD 204R (đánh đổi: giảm 24% lợi nhuận để mượt tháng — chưa bật mặc định, có thể thêm nếu cần).
- Kiểm chứng MT5 real ticks v1.12 (Exec delay 100 ms, Period M1, Deposit 10 000, Risk 0.5%/lệnh × hệ số xác suất, một instance chạy Combo):
| Chiến lược | 2024 | 2025 | 2026 | 08–12/2026 |
|---|---|---|---|---|
| **MR Pullback v1.12** | 108 lệnh · +4 128,16 · PF1.90 · WR36,1% · DD11,4% | 115 · +1 977,11 · PF1.34 · WR32,2% · DD13,5% | 99 · +1 784,57 · PF1.43 · WR32,3% · DD10,5% | 45 · **−258,44** · PF0.87 · WR17,8% · DD10,6% |
| **Combo 5 chiến lược v1.12** | 1 148 · +14 245,96 · PF1.18 · WR39,1% · DD36,6% | 1 446 · +111 745,59 · PF1.64 · WR41,7% · DD47,6% | 1 362 · +44 209,76 · PF1.47 · WR42,5% · DD26,2% | 545 · +9 692,54 · PF1.52 · WR41,1% · DD23,9% |

**So sánh & lưu ý trung thực:**
- Combo vượt tổng chạy 5 instance riêng lẻ rất nhiều về $ (2025: 111 746$ vs tổng 4 chiến lược 45 269$ + MR 1 977$ = 47 246$; 2026: 44 210$ vs 21 254$) chủ yếu do **lãi kép trong cùng một tài khoản**: sizing risk% tính trên equity chung đã tăng sau các chuỗi thắng, cộng hưởng từ 5 nguồn lệnh; số lệnh combo còn ít hơn tổng riêng lẻ (do trần tổng 10 vị thế chặn bớt). DD tăng theo (26–48% ở risk 0.5% cơ sở) — vẫn trong ngưỡng 70–80% người dùng chấp nhận, nhưng khuyến nghị giảm `InpRiskPercent` về 0.25–0.35 nếu muốn DD thấp hơn; con số $ tuyệt đối lớn cũng cần lưu ý lot sẽ tăng theo equity (kiểm tra kích thước lot/margin thực tế trước khi live).
- MR Pullback 2024 rất tốt (+4 128$, PF1.90) nhưng **08–12/2026 âm −258$ (PF0.87, WR17.8%)** — đây là chiến lược bù tháng, không nên chạy riêng; 2019–2021 mô phỏng hơi âm; chỉ nên xem là lớp đa dạng hóa nhỏ (magic +72, max 6 vị thế, 0.5/1/2× risk) trong Combo hoặc chạy song song.
- Chưa kiểm chứng visual live cho v1.12; combo overlay trên chart hiện không vẽ tile tín hiệu (chỉ 4 chiến lược riêng lẻ/MR có overlay) — ưu tiên logic/SL/TP trước theo quy trình.
- Presets mới: `presets/QuantumNeon_MRPullback_{Fixed,Risk}.set`, `presets/QuantumNeon_Combo_{Fixed,Risk}.set`.

**Phân tích vì sao Combo có giai đoạn thắng liền / thua liền (yêu cầu kiểm tra logic sau quan sát equity Aug–Dec 2026):**
- Kiểm tra deal log MT5 (`v112_COMBO_aug/2026_report`): không lỗi logic — 545 lệnh vào Aug–Dec thuộc đủ 5 engine (PIV 250, DM13M 70, DM13H 46, IRON 54, MRPB 45, MML30 36, MML1 23, MMD 21), max vị thế đồng thời = 10 (đúng trần), 224 lệnh thắng / 321 thua đan xen (chuỗi thua dài nhất 21, thắng dài nhất 11), avg 5.68 lệnh/ngày (96/96 ngày có lệnh).
- Nguyên nhân equity "thắng liền/thua liền": **cả 5 engine chỉ vào lệnh CÙNG CHIỀU với trend H4 EMA50/200** (DM/MM-day/Iron/MR theo H4; MM-London & Pivot theo triple-EMA D1/H4/H1). Dữ liệu 2026: H4 trend 100% tăng vào T1–T2 (entries: 153 buy/0 sell, 99/0), 100% giảm vào T4–T7 (0 buy/80–165 sell) và T10–T12 (0 buy/85–151 sell); chỉ T3, T8, T9 đổi chiều. Vì vậy combo thực chất là **5 biến thể trend-following trên cùng 1 mã** → trend mạnh thì cùng thắng (T11 +9 940R-weight/$), đảo chiều/whipsaw thì cùng dừng lỗ (T12 −1 563$, T9 −43$); lỗi kép thêm bởi **lãi kép**: volume vào lệnh tăng từ 0.028 lots (T8) lên 0.061 (T12) trong run Aug–Dec, và 0.026 → 0.176 (max 1.15) trong năm 2026.
- MR Pullback là mean-reversion *theo hướng trend* (mua dip trong trend tăng), không phải counter-trend; các fade thuần (BB/RSI, PDH/PDL failed breakout, range fade lọc H4 ADX/EMA sep thấp) đều ~0 hoặc âm netR và **không tương quan âm** với MIX (corr −0.1…+0.3) → không phải hedge thật.
- **Bổ sung v1.12b: trần cùng chiều cho Combo** `g_qnComboMaxDir = 5` (`QN_SuComboDirAllows` kiểm tra ở sender & IronOpen; đặt 0 để tắt, quay lại hành vi cũ). Mô phỏng Python: dir cap 5 → net 2 334R (vs 3 095R cap10) nhưng tháng dương 62.5% (vs 58.3%), worst month −71R (vs −103R), DD 204R (vs 285R). MT5 real ticks sau khi thêm dir cap 5 (Risk 0.5%): 2024 929/+10 015/PF1.19/WR38.0%/DD29.8%; 2025 1 035/+51 537/PF1.70/WR40.5%/DD38.4%; 2026 1 023/+20 161/PF1.47/WR41.9%/DD26.0%; 08–12/2026 414/+8 887/PF1.68/WR41.3%/DD17.7% — lợi nhuận $ giảm ~50–60% so với không cap (do ít lệnh & ít lãi kép hơn) nhưng DD% thấp hơn 5–7pp, PF/WR tốt hơn.

### 9.10 v1.12b/1.13 — Đưa giới hạn vị thế ra input, nới trần theo lợi nhuận, nghiên cứu bias/multi-limit (test fixed lot công tâm)

**Input mới (default = hành vi cũ/tốt nhất, không giảm lợi nhuận):**
| Input | Default | Ý nghĩa |
|---|---|---|
| `InpComboMaxTotal` | 0 (uncapped; trước 10/20) | Combo: tổng vị thế mở tối đa (0 = không giới hạn) |
| `InpComboMaxDir` | 0 | Combo: trần cùng chiều (0 = TẮT — giữ lợi nhuận; đặt 5 từng giảm ~50% lãi $, chỉ giảm 5–7pp DD nên mặc định tắt) |
| `InpMaxPosDM` | 999 (uncapped) | DeMark TD: max vị thế |
| `InpMaxPosMM` | 999 (uncapped) | Market Maker: max vị thế |
| `InpMaxPosPivot` | 999 (uncapped) | Pivot & Key Levels: max vị thế |
| `InpMaxPosIron` | 999 (uncapped) | Iron Stops: max vị thế |
| `InpMaxPosMR` | 999 (uncapped) | Pullback Mean-Reversion: max vị thế |

**Quét giới hạn (Python M5-path 2019–2026, fixed lot 0.01 → $ = tổng pnl giá, không lãi kép; unweighted):**
- MM: mc5 $4 547 → mc8/999 $4 594 (+1%); DM: mc5 $4 663 → mc8/999 $4 774 (+2,4%); PV: mc8 $10 080 → mc12/999 $10 202 (+1,2%); Iron: mc2 $2 168 → mc3/999 $2 198 (+1,4%); MR: mc6 $580 tốt nhất (mc10 $543, mc999 $534 → giữ 6). → nâng default DM 8, MM 8, PV 12 để không bỏ tín hiệu (mọi tín hiệu được vào khi đủ điều kiện), giữ MR 6, Iron 3, Combo total 10 (mc999 chỉ thêm +6% netR so với cap10 trong mô phỏng weighted, DD cao hơn — người dùng có thể đặt 0/15/20 tùy khẩu vị).

**Nghiên cứu bias/trend filter (fixed-lot price $, R-trail hiện tại, mc 10–12):**
- **DeMark M30:** đổi trend filter H4 EMA50/200 → **D1 EMA20/50** (giữ H1 branch H4 + session 7–20): M30 netP $2 210→$2 536 (+15%), PF 1.25→1.29, năm 2024/2025/2026 đều tăng (65→312 / 741→802 / 1301→1330), DD $904→$764. H1 branch: giữ H4+session (mở session thêm $3 536 nhưng 2024 −$204 → không chọn). DM none/H1-filter kém hơn. → **đã áp dụng M30 D1**.
- **Market Maker:** London pools đổi triple-EMA → D1 (+44% lệnh, Python fixed +25%) nhưng MT5 fixed thực tế: cũ 2024 202/+$274, 2025 190/+$2 031, 2026 208/+$1 078, Aug 80/+$261; mới 294/+$331, 269/+$2 192, 324/+$1 119, Aug 137/−$116 → tổng 2024–26 chỉ +7,7% nhưng **Aug–Dec 2026 âm** → **đã revert về logic cũ** (day H4, London triple). Các biến thể khác (London H4/none/D1+H1, day H1/triple) đều giảm netP so với triple+day H4.
- **Pivot:** triple-EMA alignment là tốt nhất ($10 202, 8/8 năm dương); nới lỏng (D1+H4 $9 301, H4+H1 $8 840, D1 only $8 081, H4 only $7 947) đều giảm lợi nhuận & DD tăng → giữ nguyên.

**Test MT5 fixed-lot (InpLotMode=Fixed, 0.01, Risk mode không dùng; sizing xác suất vẫn × lot: 0.5× fallback 0.01, 2× → 0.02):**
| Chiến lược | 2024 | 2025 | 2026 | 08–12/2026 |
|---|---|---|---|---|
| DeMark v1.13 (M30 D1) | 317 lệnh · +$51,57 · PF1.03 · WR43,5% · DD4,0% | 327 · +$2 132,13 · PF1.56 · WR45,6% · DD11,1% | 283 · +$3 919,76 · PF1.66 · WR52,3% · DD15,7% | 116 · +$1 292,96 · PF1.61 · WR47,4% · DD10,4% |
| DeMark v1.11 (cũ H4, fixed) | 280 lệnh · **−$212,31** · PF0.89 · WR43,2% · DD5,5% | 311 · +$2 136,99 · PF1.58 · WR45,0% · DD10,9% | 286 · +$3 972,38 · PF1.71 · WR52,5% · DD16,3% | 124 · +$1 358,20 · PF1.64 · WR48,4% · DD7,9% |
| Market Maker v1.11 (giữ) fixed | 202 lệnh · +$273,92 · PF1.25 · WR37,6% · DD2,5% | 190 · +$2 031,29 · PF2.33 · WR41,1% · DD3,3% | 208 · +$1 077,76 · PF1.29 · WR37,5% · DD6,3% | 80 · +$260,80 · PF1.22 · WR42,5% · DD4,8% |
| Market Maker bias mới (đã revert) | 294 · +$331,12 · PF1.24 | 269 · +$2 191,95 · PF2.14 | 324 · +$1 118,98 · PF1.21 | 137 · −$115,71 · PF0.94 |

**So sánh DM fixed old→new (M30 D1):** 2024 −$212→+$52 (cứu năm âm), 2025 +$2 137→+$2 132 (ngang), 2026 +$3 972→+$3 920 (−1,3%), Aug +$1 358→+$1 293 (−4,8%); tổng 2024–26 +3,5% và loại bỏ năm âm 2024 → giữ. Tổng kết bias: giữ DM M30 D1, MM giữ nguyên (day H4 + London triple), Pivot giữ triple.

### 9.11 v1.13 — Mở rộng theo knowledge_base & multi-TF (test fixed-lot)

**Ý tưởng từ knowledge_base:** `trading_exp_1.md` (One-Candle / Opening Range 60 phút mở phiên, D1 trend, TP ≥2R), `trading_nnh_1.md` (engulfing/pin bar), `trading_exp_7.md` (CHoCH) — cài thử 2 mẫu dạng engine trên XAUUSD 2019–2026 (M5-path, fixed-lot price $, unweighted):

1. **Opening Range Breakout (ORB) H1** — range = high/low nến H1 giờ 13 UTC (giờ mở phiên NY), breakout close ±0.05ATR trong 14–20 UTC, lọc trend H4 EMA50/200, chỉ lần breakout đầu mỗi chiều/ngày, SL = đối diện range ±0.2ATR, TP 3R, time exit 9h:
   - Cấu hình chọn: n=919, PF 1.28, WR 50.2%, avgR 0.098, netP $1 360 (0.01 lot), DD $293, **8/8 năm dương**, 2024/2025/2026 = $125/$441/$225. Các biến thể (s7 London, SL bar/mid/atr, TP 1.5/2, trend D1/none, M15) kém hơn rõ.
   - → **thêm `OrbEngine.mqh`** (enum 14, magic +73, max 3 vị thế, preset ORB Fixed/Risk), đưa vào Combo.
2. **Engulfing H1 + lọc H4, TP 3R**: n 5 238, PF 1.15, netP $4 945, nhưng 2019–2021 âm (98/−327/−333), posyr 5/8, avgR 0.059 và làm giảm % tháng dương của portfolio (54.2→52.1%) → **không chọn** (M15 engulfing thua lỗ nặng −$1.5k…−$6k).
3. **Multi-TF cùng logic (fixed-lot):**
   - DeMark thêm **M15 (lọc H4, không session)**: n 2 789, netP $3 174, PF 1.26, 2024/2025/2026 = 530/1274/1204 → tổng DM 3 TF (M30 D1 + H1 H4 + M15 H4) netP **$8 271** vs $4 774 cũ (+73%), n 4 629.
   - Pivot thêm **M30 (triple-EMA)**: n 7 566, netP $5 023 → tổng H1+M30 **$15 167** vs $10 202 (+49%), n 12 501.
   - MM M15 London: netP $845, posyr 4/8 → không thêm.
4. **Combo 6 engine & trần:** mô phỏng fixed-lot: cap10 $25 281 → cap15 $34 161 → cap20 $36 070 → cap30/không cap $37 097; chọn default `InpComboMaxTotal = 20` (≈97% lợi nhuận không cap, tránh cực đoan). `InpMaxPosDM=12, InpMaxPosPivot=16` để không chặn các tín hiệu multi-TF; ORB default 3; ComboMaxDir=0 (tắt).
5. **MT5 fixed-lot v1.13 (Exec delay 100 ms, M1, Deposit 10k, InpLotMode=Fixed 0.01 — sizing xác suất ×lot 0.5/1/2×):**
 | Chiến lược | 2025 | 2026 | 08–12/2026 |
|---|---|---|---|
| **ORB (enum 14, tách riêng)** | 129 lệnh · +$551,29 · PF1.37 · WR51,2% · DD2,1% | 128 · +$121,94 · PF1.06 · WR51,6% · DD2,9% | 53 · **−$123,19** · PF0.84 · WR54,7% · DD2,8% (2024: 117 · **−$169,34** · PF0.87) |
| **DeMark multi-TF (M30+M15+H1) Fixed** | — | 645 lệnh · **+$4 717,65** · PF1.38 · WR46,7% · DD24,4% | 263 · **+$2 386,36** · PF1.58 · WR46,0% · DD12,5% |
| **Pivot multi-TF (H1+M30) Fixed** | — | 1 778 lệnh · **+$9 092,47** · PF1.31 · WR42,8% · DD35,5% | 679 · **+$3 527,79** · PF1.41 · WR42,0% · DD26,1% |
| **Combo 5 engine (cap 20) Fixed** | — | — | 1 135 lệnh · **+$23 414,36** · PF1.41 · WR43,4% · DD48,1% |

**Quyết định cuối v1.13 (dựa trên MT5 real ticks fixed-lot):**
- DeMark multi-TF & Pivot multi-TF: giữ (profit 2026/Aug tăng mạnh: DM aug +$1 293→+$2 386; PV aug +$2 018→+$3 528; DD tăng trong ngưỡng chấp nhận).
- **ORB: không đưa vào Combo** (MT5 fixed 2024 −$169, Aug −$123; Python fixed-lot lạc quan hơn real ticks do spread/execution); vẫn để thành strategy enum 14 + preset riêng để người dùng tự bật nếu muốn.
- Engulfing H1: không chọn (lỗ 2019–2021, giảm % tháng dương). MM M15 London: không thêm (yếu, 4/8 năm dương).
- Inputs mặc định v1.13: `InpComboMaxTotal=20`, `InpComboMaxDir=0`, `InpMaxPosDM=12`, `InpMaxPosMM=8`, `InpMaxPosPivot=16`, `InpMaxPosIron=3`, `InpMaxPosMR=6`, `InpMaxPosORB=3`.

### 9.12 Mở khóa trần vị thế (uncapped, default v1.13 final) — kết quả MT5 thực tế

**Thay đổi default theo yêu cầu "muốn không cap trần":** `InpComboMaxTotal = 0` (không giới hạn), `InpMaxPosDM/MM/Pivot/Iron/MR/ORB = 999` (không giới hạn). Vẫn đổi được qua input nếu muốn giới hạn lại. (Sửa kèm lỗi preset: các file `*_Fixed.set` mới tạo trước đó bị copy nhầm từ preset Risk → đã tạo lại đúng `InpLotMode=0`; vì vậy các kết quả "Fixed" của ORB/Combo ghi ở §9.11 thực chất là Risk mode 0.5% — kết quả đúng: ORB Risk 2024 −$169, 2025 +$551, 2026 +$122, Aug −$123 nên vẫn giữ ORB ngoài Combo.)

**MT5 real ticks — Combo Risk 0.5% (cùng code v1.13, chỉ khác trần):**
| Kỳ | Cap 20 (InpComboMaxTotal=20) | Uncapped (0 + maxPos 999) | Chênh |
|---|---|---|---|
| 2024 | 2 308 lệnh · +$19 316,73 · PF1.11 · DD51,3% | 2 450 · +$15 341,02 · PF1.09 · DD52,9% | −21% |
| 2025 | 2 998 · +$417 704,40 · PF1.49 · DD74,9% | 3 306 · +$498 615,04 · PF1.53 · DD76,6% | **+19%** |
| 2026 | 2 788 · +$93 428,78 · PF1.32 · DD50,5% | 2 956 · +$102 734,46 · PF1.28 · DD53,8% | **+10%** |
| 08–12/2026 | 1 088 · +$23 138,60 · PF1.42 · DD47,2% | 1 172 · +$22 633,35 · PF1.36 · DD50,0% | −2% |
| **Tổng 2024–26** | **$530 450** | **$616 690** | **+16%** |

**MT5 real ticks — Combo Fixed thật (0.01, sizing ×1/×2):**
- 2026: cap20 2 788/+$16 855,54 PF1.36 DD38,2% vs uncapped 2 956/+$17 438,96 PF1.35 DD37,1% (+3,5%).
- 08–12/2026: cap20 1 088/+$7 986,65 PF1.58 DD29,6% vs uncapped 1 172/+$7 433,47 PF1.48 DD32,5% (−7%).

**Single strategy (Risk 0.5%, 2026):**
- Pivot maxPos 16 → 999: 1 778/+$24 510,73 PF1.27 DD44,8% → 1 886/+$32 750,39 PF1.28 DD47,5% (**+34%**, thêm 108 lệnh).
- DeMark maxPos 12 → 999: cùng 645 lệnh +$10 016,62 PF1.39 DD33% (trần 12 không chặn lệnh nào ở 2026 → không đổi).

**Kết luận:** Uncapped giúp tổng lợi nhuận 3 năm +16% (nhờ 2025/2026 nhiều lệnh hơn & lãi kép), đổi lại 2024 và Aug–Dec 2026 thấp hơn nhẹ (−21%/−2% trong Risk; −7% Aug Fixed) và DD tăng nhẹ 1–3pp. Đã đặt default uncapped theo yêu cầu; nếu muốn tránh nhịp kém Aug/2024 có thể đặt `InpComboMaxTotal=20`, `InpMaxPosPivot=16`.

### 9.13 Chốt lại input: 1 cap tổng EA + PROP FIRM GUARD

- **Bỏ toàn bộ input giới hạn lẻ** (`InpComboMaxTotal`, `InpComboMaxDir`, `InpMaxPosDM/MM/Pivot/Iron/MR/ORB`). Thay bằng **1 input duy nhất**: `InpMaxTotalPos` (group `POSITION LIMIT`, default **0 = tắt/không giới hạn**) — đếm tổng vị thế đang mở của **toàn bộ EA** (mọi magic trong `InpMagic..InpMagic+80`, mọi chiến lược kể cả Combo) và chặn entry mới khi đã đủ; áp dụng ở `QN_SuEntryAllowed` và `QN_IronEntryAllowed` (`QN_SuTotalPosAllows`). Các chốt chặn nội bộ từng engine được bỏ (không còn trần riêng → hành vi = uncapped đã test ở §9.12: Combo mặc định 0/999 cũ).
- **PROP FIRM GUARD** (group input riêng, tách khỏi LOT & RISK): đúng là 2 input đã có trước đây, nay gom nhóm & ghi rõ:
  * `InpDailyLossPct` (default 0 = off): lỗ trong ngày (equity vs đầu ngày) ≥ % → **đóng toàn bộ lệnh + huỷ lệnh chờ** (`QN_FlattenAll("guard")`) và khoá vào lệnh mới đến hết ngày.
  * `InpMaxDrawdownPct` (default 0 = off): sụt giảm equity từ đỉnh (peak equity) ≥ % → **đóng toàn bộ lệnh + huỷ lệnh chờ** và dừng EA (không vào lệnh mới nữa) — kiểu max loss của prop firm.
  * Cả 2 đều "close all on breach"; chỉ cần đặt % > 0 để bật (0 = tắt).
- Hành vi giao dịch mặc định không đổi so với bản uncapped đã test (`c3ccd8e`): tổng vị thế không giới hạn, không trần cùng chiều.

### 9.14 v1.14 — Tối ưu hiệu năng Live (Zero-UI OnTick), Async Execution & Chuẩn hóa H1 Pivot Scalper

- **Tách riêng phiên bản:** `Quantum Neon v1.14.mq5` / `Quantum Neon v1.14.ex5` (giữ nguyên `v1.13` trong `versions/` và `MQL5\Experts\`; tương thích 100% preset `.set` cũ nhờ input mới dùng giá trị mặc định).
- **Quản lý chồng lệnh toàn EA (`InpAllowOverlap`, mặc định `false`, nhóm `POSITION LIMIT`):**
  - Thực thi tập trung tại lớp `Exec.mqh` (`BL_SendStop`, `BL_SendMarket`) bằng bán kính tự co giãn theo giá `BL_DefaultOverlapTol(refPrice) = max(10*_Point, refPrice * 0.0004)` (~$1.00 ở vàng $2,500, ~$1.80 ở vàng $4,500, ~$36 ở BTC $90k, ~4.4 pips ở EURUSD) và bộ đếm `BL_CountSameSideNearPrice` (quét cả lệnh chờ lẫn vị thế đang mở cùng chiều).
  - **`InpAllowOverlap = false` (mặc định):** chặn chồng lệnh cùng chiều/cùng vùng giá trên **mọi** chiến lược (H1 Pivot Scalper tắt slot 9 trùng + `dedupTol`, Triple Pivot khử trùng nhóm H1/M30, Breakout Matrix/Duo khử trùng kênh, H1 Pivot Swing chặn cả pending lẫn vị thế đang mở, Combo/DeMark/Pivot/Iron/MM/MR/ORB khử trùng lệnh market đồng thời). Riêng các tầng thêm lưới của **DCA** (`QN_DcaTryAdd`) truyền `bypassOverlap = true` để bước lưới `QN_DcaStepAtr() * ATR` không bị chặn nhầm khi ATR M15 thấp.
  - **`InpAllowOverlap = true`:** cho phép mọi chiến lược tự do đặt chồng các vị thế cùng giá/đồng thời như logic gốc (H1 Pivot Scalper mở lại đủ 10 slot, Triple Pivot 3 nhóm, Breakout Matrix 6 kênh + F90, Breakout Duo Mode 15 gốc, Combo uncapped 100%).
- **Hiệu năng & Zero-Lag Live (`Quantum Neon v1.14.mq5`, `Dash.mqh`, `SignalFx.mqh`, `Exec.mqh`):**
  - Gỡ hoàn toàn `QN_FxRefresh()` khỏi `OnTick()`; mọi vẽ HUD/SignalFx chạy duy nhất trong `OnTimer()` sau cổng ưu tiên `QN_UiShouldDefer()` (tạm dừng toàn bộ UI khi có lệnh async đang bay, trong 2s sau hành động/khớp lệnh của EA, khi sắp vào/khớp lệnh hoặc sát Virtual SL, hoặc burst ≥15 ticks/s; có chống treo UI 15s khi rảnh), nhịp 3s khi có vị thế / 1.5s khi flat, gom tối đa 1 `ChartRedraw(0)`. `CHARTEVENT_CHART_CHANGE` chỉ bật cờ `g_fxChartDirty`.
  - `Dash.mqh`: cache toàn bộ nền tĩnh vào `m_bgFull[]`/`m_bgCompact[]` qua `CQNCanvas::ArrayCopy` (~0.05ms), dirty hash FNV-1a (chính xác 0.01% DD), bỏ chấm nhấp nháy 1Hz, đồng hồ phút `HH:MM`. `SignalFx.mqh`: mảng cố định, không `ArrayResize` trong vòng lặp.
  - `Exec.mqh`: dùng `OrderSendAsync` không block cho Close / Modify / Delete khi chạy live (kèm `BL_OnTradeTransaction` xử lý hoàn tất/backoff và fallback Virtual SL khi async modify thất bại; Tester giữ đồng bộ tất định); cache `BL_TradeSessionOpen()` theo ngày (an toàn khi startup chưa sync); ring buffer O(1) 64 deal đóng thay `HistorySelect(30 ngày)`; `BL_VirtClearOnRealModify` không chiếm slot `BL_MAX_VIRT` với `skipVirtDefer=true`.
- **Sửa bug & chuẩn hóa thực thi (`Exec.mqh`, `ScalpEngine.mqh`):**
  - Áp dụng `InpMaxTotalPos` toàn EA ngay trong `BL_SendStop`/`BL_SendMarket`; đọc `SYMBOL_TRADE_TICK_VALUE_LOSS` động mỗi 60s; kiểm tra `SYMBOL_TRADE_FREEZE_LEVEL` và giữ Virtual SL khi bị chặn bởi `STOPS_LEVEL`/`FREEZE_LEVEL`/backoff; lưu bền Virtual SL/TP live vào `GlobalVariable` (chỉ restore/dọn khi `TERMINAL_CONNECTED`); cộng dồn margin pending cùng chiều + `BL_MarginCapLot` tìm kiếm nhị phân + `BL_TrimExcessPendingMargin()` tập trung trong `OnTick()`; sửa cứng `deviation=9000` thành `g_blSlippage` và `BL_NormPrice` trước khi validate.
  - **H1 Pivot Scalper:** scale toàn bộ hằng số USD cứng theo giá — bản v1.14 đầu thử clamp thêm ATR(14) H1 (`clamp((h1Atr/refPrice)/0.0040, 0.85, 1.50)`), nhưng **v1.14 Final (xem §9.15) đã bỏ clamp, chỉ còn Pure Price Scale `scale = max(10*_Point, refPrice/2500)`**; tắt slot 9 trùng slot 6 cho lệnh mới, chống chồng lệnh cùng giá (`SC_HOGGY_MAX_AT_PRICE=1`), chặn spread > 30% SL, kéo lại SL (hoặc đóng ngay) khi entry trượt giá bất lợi > 25% SL, backfill mảng `CopyHigh`/`CopyLow`, reconcile cả pending & position khi restart, nén gọn hàng đợi `g_hqCount`.
- **Kết quả kiểm chứng MT5 Strategy Tester (`Model=4` real ticks, `ExecutionMode=100` ms, Deposit $10,000, Leverage 1:100):**

| Bài test | Chiến lược / Phiên bản | Kỳ / Symbol | Lệnh | Net Profit | PF | WR | EqDD | `QN EXEC fail` |
|---|---|---|---|---|---|---|---|---|
| T1a | **H1 Pivot Scalper v1.14 (Risk 0.5%)** | 2026 full · XAUUSD+ M1 | 305 | +$12,399.56 | **3.14** | 77.70% | **2.75%** | 2 (vs 14 ở v1.13) |
| T1b | H1 Pivot Scalper v1.13 (Risk 0.5%) | 2026 full · XAUUSD+ M1 | 808 | +$1,212,572.97 | 6.81 | 84.03% | 8.72% | 14 |
| T2a | **H1 Pivot Scalper v1.14 (Fixed 0.01)** | 2026 full · XAUUSD+ M1 | 305 | **+$594.63** | **3.04** | 77.70% | **0.30%** | 2 (AvgW +$3.74) |
| T2b | H1 Pivot Scalper v1.13 (Fixed 0.01) | 2026 full · XAUUSD+ M1 | 809 | +$2,046.25 | 6.85 | 84.05% | 0.33% | 14 (AvgW +$3.52) |
| T3 | **H1 Pivot Scalper v1.14 (`MaxPos=3`, `DailyLoss=3%`)** | 08–12/2026 · XAUUSD+ M1 | 133 | +$3,184.70 | **2.73** | 78.20% | **2.74%** | 1 |
| T4a | **H1 Pivot Swing v1.14 (Risk 0.5%)** | 08–12/2026 · XAUUSD+ M1 | 48 | +$187.34 | 1.19 | 43.75% | 4.50% | 6 (`INVALID_PRICE` do delay 100ms) |
| T4b | **Trend DCA v1.14 (Risk 0.5%)** | 08–12/2026 · XAUUSD+ M1 | 86 | +$1,524.43 | **6.21** | 84.88% | 4.54% | **0** |
| T4c | **Combo All 5 v1.14 (Risk 0.5%)** | 08–12/2026 · XAUUSD+ M1 | 1,172 | +$22,633.35 | **1.36** | 42.32% | 49.96% | **0** (khớp 100% v1.13) |
| T5b | **H1 Pivot Scalper v1.14 (Fixed 0.01, `MaxSpread=0`)** | 10–12/2026 · **BTCUSD** M5 | 103 | +$26.29 | **1.80** | 60.19% | **0.07%** | **0** |

- **Đối chiếu `InpAllowOverlap = false` (mặc định) vs `true` trên MT5 v1.14 (`Model=4` real ticks, `ExecutionMode=100` ms, Deposit $10,000, Leverage 1:100, XAUUSD+ M1 `08–12/2026` Risk 0.5%; BTCUSD M5 `10–12/2026` Fixed 0.01 `MaxSpread=0`):**

| Chiến lược | `InpAllowOverlap = false` (mặc định) | `InpAllowOverlap = true` (cho phép chồng lệnh) | `QN EXEC fail` (false / true) |
|---|---|---|---|
| **H1 Pivot Scalper** (`0`) | 133 lệnh · +$3,184.70 · PF **2.73** · WR 78.20% · EqDD **2.74%** | 337 lệnh · +$22,302.69 · PF **5.67** · WR 86.94% · EqDD **3.57%** | 1 / 1 |
| **Triple Pivot** (`1`) | 214 lệnh · +$4,572.42 · PF **2.54** · WR 76.64% · EqDD **2.21%** | 472 lệnh · +$13,493.22 · PF **2.63** · WR 77.54% · EqDD **4.69%** | 1 / 5 |
| **Breakout Matrix** (`2`) | 66 lệnh · −$70.46 · PF 0.95 · WR 63.64% · EqDD 14.27% | 295 lệnh · +$2,131.02 · PF **2.14** · WR 88.81% · EqDD **12.73%** | **0 / 0** |
| **Combo All 5** (`13`) | 709 lệnh · +$18,638.89 · PF **1.57** · WR 43.44% · EqDD **32.67%** | 1,172 lệnh · +$22,633.35 · PF **1.36** · WR 42.32% · EqDD **49.96%** (khớp 100% baseline) | **0 / 0** |
| **Trend DCA** (`6`) | 86 lệnh · +$1,524.43 · PF **6.21** · WR 84.88% · EqDD **4.54%** (khớp 100% baseline nhờ `bypassOverlap=true` ở tầng lưới) | — | **0** |
| **H1 Pivot Scalper — BTCUSD** (`0`) | 103 lệnh · +$26.29 · PF **1.80** · WR 60.19% · EqDD **0.07%** | 293 lệnh · +$71.16 · PF **1.68** · WR 57.68% · EqDD **0.32%** | **0 / 0** |

### 9.15 v1.14 (Final Hardening) — Đối chiếu Gold Beaver 5.58 gốc, Sửa Hình Học Scale/Overlap & Zero-Lag Live

- **Nâng cấp lớp thực thi (`Exec.mqh`, dùng chung cả 15 chiến lược):**
  - **Live Async Pending Stop (`BL_SendStopAsync` + `BL_PollAsyncStop`):** Đưa luôn thao tác đặt pending stop của H1 Pivot Scalper sang `OrderSendAsync` trên live (không còn block `OnTick` 50–300 ms chờ server; Tester vẫn chạy đồng bộ tất định). Mọi bộ đếm `BL_AllPendingCount`, `BL_CountSameSideNearPrice`, `BL_SameSidePendingMargin` và `BL_HasAsyncInFlight` đều tính cả lệnh async đang bay để triệt tiêu hoàn toàn race condition/đặt trùng.
  - **Parallel Virtual-SL Safety Net (`BL_ModifySLTP` + `BL_ForceVirtSL`):** Khi gửi `OrderSendAsync(TRADE_ACTION_SLTP)` siết SL trên live, lập tức gán song song `g_virtSL` trong RAM làm lưới đệm — nếu giá giật ngược trước khi server kịp xử lý (thay vì chờ `10016 INVALID_STOPS` quay về rồi mới đóng mất 2× RTT), `BL_VirtManage` cắt ngay ở tick kế tiếp (giảm trễ whipsaw từ 2× RTT xuống 1× RTT).
  - **Đẩy SL thật nhanh hơn (`BL_VIRT_PROMOTE_SEC = 5` s thay vì 10 s)** + **Retry đóng khẩn nhanh hơn (`150 ms`** cho lỗi giá tức thời `REQUOTE`/`PRICE_CHANGED`/`PRICE_OFF`, `500 ms` cho lỗi khác) + tiết lưu `BL_VirtPersist` theo delta tránh gọi `GlobalVariableSet` thừa trên micro-tick.
  - **Broker-Agnostic Rollover Guard (`BL_NearSessionBoundary`)** dùng trực tiếp cache `SymbolInfoSessionTrade` theo ngày (0 API call/tick; tự động bảo vệ ±5 phút quanh đóng/mở phiên trên XAUUSD+, tự tắt trên Crypto 24/7 như BTCUSD) + **Broker-Side Pending Expiration** (`ORDER_TIME_SPECIFIED` kiểm tra qua `SYMBOL_EXPIRATION_MODE`, tự giới hạn trước 22:00 thứ Sáu, fallback `GTC` nếu sàn không hỗ trợ) + **Netting Account Guard** (`!g_blIsHedging` tự giới hạn 1 lệnh/vị thế mỗi chiều tránh gộp vị thế).
- **Nâng cấp H1 Pivot Scalper (`ScalpEngine.mqh`) & Sửa lỗi từ rà soát độc lập:**
  - **Pure Price Scale (`scale = max(10*_Point, refPrice / 2500.0)`, bỏ `volMult` khỏi `trailStart`/`f3`):** Bản v1.14 đầu nhân thêm `volMult` (lên tới 1.5×) làm `trailStart` vượt quá khoảng `rawLvl − entry` khiến cú quét pivot không kịp kích hoạt trail và đội `AvgLoss` lên $4.00. Bản Pure Price Scale bảo toàn đúng tỷ lệ hình học Gold Beaver gốc trên mọi mức giá và mọi tài sản (XAUUSD, BTCUSD, Forex).
  - **Best-Slot Priority + Pending Upgrade khi `InpAllowOverlap = false`:** Loại bỏ hoàn toàn hiện tượng Slot 0/7 (`i1=12`, `f0` xa pivot nhất) độc chiếm mọi đỉnh/đáy H1 và chặn các slot `i1=18..22` chất lượng cao hơn. Khi tắt overlap, EA ưu tiên slot có `f0` sát pivot hơn (`i1` cao hơn) và tự nâng cấp pending chưa khớp của slot yếu sang slot mạnh khi giá còn xa vùng khớp.
  - **Sửa bug `pastNewSL` không retry:** Gán `BL_ForceVirtSL(posTk, newSL)` trước khi gọi `BL_ClosePosition("BL|slip-stop")` để đảm bảo `BL_VirtManage` luôn retry nếu lệnh đóng async gặp requote.
  - **Tối ưu hot-path `BL_HoggyTrail`:** So `candSL` với `effSL = tighter(curSL, BL_VirtGetSL)` trước khi gọi `BL_ModifySLTP`; không gọi `SymbolInfoTick` thừa ở live async.
- **Nâng cấp UI Priority & Prop Guard (`Quantum Neon v1.14.mq5`):**
  - `QN_UiShouldDefer`: Hard-defer (không bao giờ bị vượt bởi trần 15 s) khi có async in-flight, 2 s sau lệnh, `g_blTradeImminent`, hoặc khi có Virtual SL đang vũ trang thực sự (`BL_HasActiveVirt` kiểm tra `g_virtSL > 0 || g_virtTP > 0`, không đóng băng HUD khi đã xóa SL ảo). Luân phiên vẽ HUD và SignalFx trong `OnTimer` khi có vị thế mở. **Khuyến nghị Live độ trễ thấp:** tắt `InpShowDashboard=false` + `InpShowSignals=false` để đạt **0 ms UI / 0 timer overhead** (đã xác nhận parity 100% từng xu).
  - **Lưu bền Prop Guard qua `GlobalVariable` (`QN_GuardLoad`/`QN_GuardSave`):** Không reset mốc Daily Loss / Peak Equity khi VPS khởi động lại giữa ngày (chờ `TERMINAL_CONNECTED` mới nạp để tránh ghi đè nhầm).
- **Đối chiếu thực nghiệm MT5 Strategy Tester — Gold Beaver 5.58 gốc (Mode 37) vs v1.13 vs v1.14 cũ vs v1.14 Final (Deposit $10,000, Leverage 1:100, XAUUSD+ M1: 2026 `Model=4` real ticks, 2024–2025 `Model=0` every tick; BTCUSD M5 `Model=4`):**

| Phiên bản / Cấu hình | 2024 (`Model=0`, d100) | 2025 (`Model=0`, d100) | 2026 (`Model=4`, d100) | 2026 (`Model=4`, d250) | Tổng 3 năm (Fixed 0.01) |
|---|---|---|---|---|---|
| **Gold Beaver 5.58 Mode 37 (`MaxAt=0`, Fixed)** | 1 125 · +$820.87 · PF 2.14 · WR 71.7% · DD 0.91% | 1 018 · +$1,119.30 · PF 2.69 · WR 71.5% · DD 0.51% | 818 · +$2,057.94 · PF 6.69 · WR 83.7% · DD 0.33% | 820 · +$2,094.42 · PF 6.52 · WR 83.2% · DD 0.37% | **+$3,998.11** |
| **Gold Beaver 5.58 Mode 37 (`MaxAt=1`, Fixed)** | — | — | 318 · +$587.94 · PF 4.09 · WR 77.7% · DD 0.22% | — | — |
| **QN v1.13 (`Overlap=ON`, Fixed)** | — | — | 817 · +$2,036.51 · PF 6.64 · WR 83.7% · DD 0.33% | 820 · +$2,082.21 · PF 6.49 · WR 83.2% · DD 0.37% | — |
| **QN v1.14 cũ (`AllowOverlap=false`, Fixed)** | 451 · +$240.68 · PF 1.89 · WR 67.6% · DD 0.34% | 373 · +$389.13 · PF 2.28 · WR 69.7% · DD 0.16% | 309 · +$593.36 · PF 3.02 · WR 77.7% · DD 0.30% | — | +$1,223.17 |
| **QN v1.14 cũ (`AllowOverlap=true`, Fixed)** | 1 177 · +$863.45 · PF 2.33 · WR 71.5% · DD 0.90% | 998 · +$1,296.88 · PF 2.66 · WR 71.9% · DD 0.60% | 812 · +$2,214.94 · PF 5.07 · WR 84.5% · DD 0.47% | 812 · +$2,232.25 · PF 4.98 · WR 83.3% · DD 0.54% | +$4,375.27 |
| **QN v1.14 Final (`AllowOverlap=false`, Fixed)** | **403 · +$252.17 · PF 2.00 · WR 71.5% · DD 0.28%** | **339 · +$441.08 · PF 2.58 · WR 73.5% · DD 0.19%** | **293 · +$606.33 · PF 3.39 · WR 79.9% · DD 0.27%** | **293 · +$609.61 · PF 3.39 · WR 79.5% · DD 0.28%** | **+$1,299.58** (+6.2% vs cũ, vượt GB MaxAt1) |
| **QN v1.14 Final (`AllowOverlap=true`, Fixed)** | **1 135 · +$852.41 · PF 2.26 · WR 73.0% · DD 0.80%** | **973 · +$1,405.16 · PF 2.75 · WR 73.3% · DD 0.66%** | **799 · +$2,208.70 · PF 5.22 · WR 84.4% · DD 0.42%** | **799 · +$2,172.43 · PF 4.97 · WR 83.0% · DD 0.72%** | **+$4,466.27 (+11.7% vs GB 5.58 gốc!)** |

- **Risk 0.5% & Hồi quy các chiến lược khác (2026 `Model=4` real ticks, d100, Deposit $10,000, Leverage 1:100):**
  - **H1 Pivot Scalper 2026 full (`AllowOverlap=false`, Risk 0.5%):** 299 lệnh · **+$12,441.67** · PF **3.13** · WR **78.93%** · EqDD **3.12%** (UI off = UI on khớp 100%).
  - **H1 Pivot Scalper 2026 full (`AllowOverlap=true`, Risk 0.5%):** 799 lệnh · **+$186,796.62** · PF **4.95** · WR **84.36%** · EqDD **5.22%**.
  - **H1 Pivot Scalper BTCUSD M5 10–12/2026 (`AllowOverlap=false`, Fixed 0.01, `MaxSpread=0`):** 72 lệnh · +$19.29 · PF **1.84** · EqDD **0.09%** (`AllowOverlap=true`: 208 lệnh · +$35.29 · PF 1.47 · EqDD 0.36%).
  - **Hồi quy 08–12/2026 Risk 0.5% (so với v1.14 cũ):** Triple Pivot +$4,620.71 / PF 2.52 / DD 2.19% (cũ +$4,572.42); Breakout Matrix (`Ov=true`) +$2,190.59 / PF 2.18 / 0 fail (cũ +$2,131.02); Trend DCA +$1,555.53 / PF 6.31 / 0 fail (cũ +$1,524.43); Combo All 5 +$20,050.93 / PF 1.58 / DD 32.67% / 0 fail (cũ +$18,638.89) — **0 hồi quy, tất cả đều tăng nhẹ hoặc giữ nguyên**.
- **Khuyến nghị chọn `InpAllowOverlap`:**
  - `InpAllowOverlap = false` (mặc định an toàn): tối đa 1 lệnh chất lượng cao nhất/vùng pivot, DD siêu thấp (~3.55% cả năm 2026 ở Risk 0.5%), phù hợp quỹ Prop Firm / vốn ưu tiên an toàn.
  - `InpAllowOverlap = true`: mở lại staggered confirmation ladder như Gold Beaver gốc (vượt Gold Beaver +11.7% ở Fixed 0.01 và +$186.8k / DD 5.22% ở Risk 0.5% năm 2026), phù hợp tài khoản cá nhân chấp nhận rủi ro tương quan cao hơn khi breakout giả quét qua nhiều tầng.

### 9.16 v1.15 — Bộ lọc tin tức Native MT5 Economic Calendar & Rà soát triệt để Entry/Exit toàn EA

- **Tách phiên bản:** `Quantum Neon v1.15.mq5` / `Quantum Neon v1.15.ex5` (giữ nguyên `versions/Quantum Neon v1.14.ex5` và `MQL5\Experts\Quantum Neon v1.14.ex5`; đồng bộ 30 preset `.set` lên đủ 17 input).
- **Bộ lọc tin tức Native MT5 (`NewsFilter.mqh`, bật mặc định `InpNewsFilter = true`, High Impact Only, 30 phút trước / 30 phút sau):**
  - Dùng trực tiếp API lịch kinh tế gốc của MetaTrader 5 (`CalendarCountries`, `CalendarValueHistory`, `CalendarEventById`) — **không cần bật WebRequest/URL ngoài, không dùng DLL, không hardcode cặp tiền hay tên tin**.
  - Tự động phát hiện tiền tệ cần theo dõi từ `SYMBOL_CURRENCY_BASE/PROFIT/MARGIN` đối chiếu với `CalendarCountries()` (`XAUUSD+`/`BTCUSD` → `USD`; `EURUSD` → `EUR+USD`; `GBPJPY` → `GBP+JPY`), loại bỏ các sự kiện không có giờ phát hành cụ thể (`CALENDAR_TYPE_HOLIDAY`, `!= CALENDAR_TIMEMODE_DATETIME`).
  - Thu thập tới 256 sự kiện thô rồi sắp xếp & gộp các cửa sổ chồng lấn thành các khoảng rời nhau (tối đa 64 cửa sổ); giữ nguyên cache cũ nếu 1 tiền tệ lỗi sync tạm thời; chỉ làm mới lịch mỗi 15 phút ở **cuối `OnTick()`** (hoặc `OnTimer()`) khi EA đang rảnh (`!BL_HasAsyncInFlight && !g_blTradeImminent && !BL_HasActiveVirt && >= 2s sau lệnh`), còn tra cứu `BL_NewsBlocked(now)` trong `OnTick` là O(1) thuần RAM (~0.0001 ms).
  - **Cơ chế bảo vệ toàn diện cả 15 chiến lược:** chặn mọi lệnh vào mới (cả pending stop lẫn market/DCA add tại lớp `Exec.mqh` + từng engine) **và chủ động hủy toàn bộ pending stop đang treo** (`H1 Pivot Scalper`, `Triple Pivot`, `Breakout Matrix/Duo`, `H1 Pivot Swing`) ngay khi vào vùng `T − BeforeMin` để tránh tin mạnh quét trượt lệnh chờ; **tuyệt đối không chặn** SL/TP, trailing stop, Virtual SL hay đóng vị thế đang mở. HUD hiển thị badge `NEWS` màu hổ phách khi đang tạm dừng do tin. Trong Strategy Tester (nơi MT5 khóa `Calendar*`), tự động fallback no-op sạch sẽ sau 1 lần probe.
- **Vá sâu các lỗi Entry/Exit sau rà soát độc lập toàn codebase:**
  - `Exec.mqh`: chặn `g_blAllowEntries == false` và `TERMINAL_TRADE_ALLOWED`/`MQL_TRADE_ALLOWED == false` ngay tại `BL_PrepareStopRequest` & `BL_SendMarket` (vá lỗ hổng `TrendEngine` có thể mở lệnh sau khi Prop Guard khóa); chống spam `MARKET_CLOSED` trong `BL_ClosePosition` & `BL_VirtManage` khi Virtual SL bị kích hoạt ngoài phiên/cuối tuần; trong `BL_ModifySLTP` nếu `slPastMarket` xảy ra khi siết SL thì tự động gán `BL_ForceVirtSL` để không rơi mất cú khóa lãi; thêm Netting guard cho market entry (`bypassOverlap` giữ nguyên cho DCA).
  - `ScalpEngine.mqh`: tách hàm hậu khớp lệnh dùng chung `BL_HoggyOnFill` cho cả nhánh `state 1→2` lẫn phục hồi timeout async (kèm khôi phục SL bảo vệ nếu sàn ECN trả `curSL == 0`); giữ nguyên `cooldownUntil` của rollover/spreadSpike/news qua nhánh xóa async (`MathMax` trước khi gọi `BL_DeleteOrder`); chuyển cắt lỗ cứng UBS sang async urgent.
  - `SwingEngine.mqh`: bảo toàn level Swing khi xóa pending async trên live (kiểm tra `ORDER_STATE_CANCELED` để đưa về `state = 0` cùng cooldown thay vì hủy vĩnh viễn level).
- **Kiểm chứng v1.15 (`Model=4` real ticks, Deposit $10,000, Leverage 1:100):**
  - **Self-test hành vi News Filter (`2026.01.06–02.01`, bơm 4 sự kiện NFP/CPI+Core CPI/FOMC):** gộp chuẩn thành 3 cửa sổ (`15:00..16:00`, `15:00..16:15`, `20:30..21:30`), dừng đúng giây `T − 30m`, **`0` vi phạm vào lệnh trong vùng tin**, `0` exec fail.
  - **H1 Pivot Scalper 2026 full (`XAUUSD+` M1):** `AllowOverlap=false` Risk 0.5% (`NewsOn` = `NewsOff`): 299 lệnh · **+$12,441.67** · PF **3.13** · WR **78.93%** · EqDD **3.12%**; `AllowOverlap=true` Fixed 0.01: d100 **+$2,208.70** (PF **5.22**, WR 84.36%, EqDD 0.42%), d250 **+$2,172.98** (PF **5.00**, WR 82.98%, EqDD 0.72%).
  - **BTCUSD M5 10–12/2026 (`AllowOverlap=false`, Fixed 0.01, `MaxSpread=0`):** 74 lệnh · +$18.11 · PF **1.75** · EqDD **0.09%** · `0` fail.
  - **Hồi quy 08–12/2026 Risk 0.5%:** Triple Pivot +$4,620.71 / PF 2.52; Breakout Matrix (`Ov=true`) +$2,190.59 / PF 2.18 / `0` fail; Trend DCA +$1,555.53 / PF 6.31 / `0` fail; Combo All 5 +$20,050.93 / PF 1.58 / `0` fail — **khớp 100% v1.14 Final, 0 hồi quy**.

### 9.17 v1.16 — Vá lỗ hổng Entry/Exit H1 Pivot Scalper sau rà soát (retry có giới hạn, stops-level, TP restore, deviation theo giá)

- **Tách phiên bản:** `Quantum Neon v1.16.mq5` / `Quantum Neon v1.16.ex5` (giữ `versions/Quantum Neon v1.15.ex5`; không thêm input → 30 preset `.set` giữ nguyên 17 input; `Dash.mqh` `QN_VER = v1.16`).
- **Sửa lỗi logic & độ bền trong `ScalpEngine.mqh` (H1 Pivot Scalper):**
  - **Chặn đặt pending trong vùng stops-level + phân loại lại retcode:** trước khi gọi `BL_SendStopAsync`, item chờ tại chỗ khi `gap ≤ SYMBOL_TRADE_STOPS_LEVEL` (`pendingSend = true` tới khi giá cách đủ xa hoặc chạm entry) thay vì gửi request chắc chắn bị từ chối. `Exec.mqh` bổ sung `INVALID_PRICE` / `INVALID_STOPS` từ server (và các check khoảng cách theo tick live như `BL_PendingStopPriceOk`) vào `BL_IsTransientRetcode` (lỗi đua giá/độ trễ, không phải từ chối vĩnh viễn); lỗi hình học xác định trước (`BL_ProtectionOk` của pending) dùng mã nội bộ `BL_RC_LOCAL_INVALID_STOPS` để không tiêu retry budget → các engine retry có giới hạn (`tries < 5` với H1 Pivot, `tries < 4` với Swing, `g_chRetryLeft` với Core, `g_dcPendTries/g_dcAddTries` với DCA, `g_trPendTries` với Trend) thay vì mất setup tới bucket `i4` kế tiếp (5–15 phút).
  - **Retry có giới hạn sau khi bị chặn tạm thời (`retryAt`, nhịp 5s `SC_HOGGY_BLOCK_RETRY_SEC`):** item bị defer cho slot tốt hơn, bị chặn bởi pending/position cùng vùng giá (`nearCnt`), hoặc bị chặn bởi news/rollover/spread/session/margin/position-cap sẽ tự thử lại sau ~5s thay vì `pendingSend = false` rồi chờ hết bucket `i4`.
  - **Friday expiry cap:** `BL_HoggyExpMinutes` tính theo giây và trả `0` khi phần expiration còn lại sát mốc 22:00 thứ Sáu (chừa margin 60s, tức còn < ~16 phút; hoặc đã quá 22:00) — caller bỏ qua đặt lệnh, không còn bị floor 15 phút của EA đẩy expiration vượt mốc 22:00.
  - **TP restore sau khớp (ECN) + self-heal state 2:** `SHoggyItem` lưu thêm `tpDist` (đặt lệnh/reconcile pending & position); `BL_HoggyOnFill` khôi phục cả SL và TP nếu broker cắt cả hai khi khớp stop; ở `state 2` mỗi tick còn tự kiểm tra SL/TP bị thiếu và thử lại `BL_ModifySLTP` (idempotent, có mod-backoff) tới khi bảo vệ được khôi phục hoặc vị thế đóng.
  - **Trail đúng scale ngay tick đầu sau restart:** `BL_HoggyRefreshScale(bid)` được gọi trước `BL_HoggyTrail` khi chưa init (trước đây tick đầu dùng scale mặc định 1.0 trên vàng $4.000).
  - **Delete-vs-fill race:** sau `BL_DeleteOrder` thành công ở nhánh nâng cấp pending yếu / hủy pending, kiểm tra `PositionSelectByTicket(ticket)` (hedging: position ticket = order ticket) hoặc `HistoryOrderGetInteger(ORDER_STATE) == FILLED` — nếu lệnh vừa khớp thì giữ `state = 1` để nhánh phát hiện khớp nhận position thay vì coi như đã hủy. Ở nhánh nâng cấp pending yếu, async delete live chỉ giữ `pendingSend` qua từng tick khi lệnh xóa thực sự đang in-flight; nếu delete lỗi/backoff thì chờ nhịp `retryAt` 5s thay vì quét mỗi tick.
  - **Hiệu năng nến H1 mới:** thay ~vài trăm lời gọi `iHigh/iLow` mỗi nến H1 bằng 1 lần `CopyHigh/CopyLow` 64 nến + `BL_HoggyIsPivotArr` (tái dùng hàm backfill).
- **Sửa lớp thực thi dùng chung (`Exec.mqh`):**
  - **`BL_UrgentDeviation(price)`:** thay hardcode `max(slippage, 150)` điểm bằng ~3 bps giá (`ceil(price × 0.0003 / _Point)`, sàn bởi `InpSlippagePoints`) — giữ mức ≈$1.2–1.5 trên vàng $4.000 nhưng không còn là 15 pips trên FX 5 số hay $1.50 trên BTC.
- **Kiểm chứng MT5 Strategy Tester (`Model=4` real ticks, Execution delay 100 ms, XAUUSD+ M1, Deposit $10,000, Leverage 1:100; MetaEditor64: 0 errors / 0 warnings):**
  - **H1 Pivot Scalper 2026 full, Risk 0.5%:** v1.15 299 lệnh · +$12,441.67 · PF 3.13 · WR 78.93% · EqDD 3.12% → **v1.16: 301 lệnh · +$12,282.82 · PF 3.08 · WR 78.74% · EqDD 3.15%** (chênh lệch nhỏ do retry có giới hạn cho phép thêm 6 pending / 2 lệnh vào sau vùng bị chặn; thống kê trượt giá entry giống hệt: mean $0.354, 30 lệnh > 25% SL).
  - **H1 Pivot Scalper 2026 full, Fixed 0.01:** v1.15 305 lệnh · +$594.63 · PF 3.04 · WR 77.70% · EqDD 0.30% → **v1.16: 301 lệnh · +$600.72 · PF 3.21 · WR 78.74% · EqDD 0.23%** (AvgW $3.68, AvgL −$3.96).
  - **Hồi quy 08–12/2026 Risk 0.5% (Exec dùng chung):** Combo All 5 +$20,050.93 / PF 1.58 / EqDD 32.67% (khớp 100% v1.15); Trend DCA +$1,555.53 / PF 6.31 (khớp 100%); Triple Pivot +$4,620.71 / PF 2.52 (khớp 100%); H1 Pivot Swing +$101.07 / PF 1.11 / 42 lệnh (v1.15: +$101.03 / 42 lệnh).
  - **Lỗi thực thi trong run 2026 v1.16:** 3 `failed modify INVALID_STOPS` (tự phục hồi bằng Virtual SL/retry, giống v1.15), 9 lần `failed market [Position doesn't exist]` do Virtual SL và SL broker cùng chạm trong 1 tick (vô hại, async), 0 lỗi đặt pending, 0 lệnh chạm TP (chiến lược thoát hoàn toàn bằng trail/SL như v1.15).

### 9.18 v1.17 — Tối ưu chuyên biệt Live-Scalper (Server-First Trailing 350ms, Event-Driven Fill, Immediate Urgent-Close Retry, Zero-Stall Event Loop)

- **Tách phiên bản:** `Quantum Neon v1.17.mq5` / `Quantum Neon v1.17.ex5` + `versions/Quantum Neon v1.17.ex5` (giữ nguyên `versions/Quantum Neon v1.15.ex5`; không thêm input → toàn bộ 30 preset `.set` giữ nguyên 17 input; `Dash.mqh` `QN_VER = v1.17`).
- **Tầng thực thi dùng chung (`Exec.mqh`, mọi chiến lược hưởng lợi):**
  - **Server-First SL Promotion:** đổi `BL_VIRT_PROMOTE_SEC = 5s` sang `BL_VIRT_PROMOTE_LIVE_US = 350 ms` trên Live (tối đa ~2–3 modify/giây, an toàn rate-limit sàn) và `BL_VIRT_PROMOTE_TESTER_SEC = 1s` trong Strategy Tester; các bước nhảy SL lớn (`≥ 2×minStep`) hoặc `immediateBroker = true` đẩy thẳng lên broker ngay lập tức mà vẫn giữ lưới đệm Virtual SL nếu bị `STOPS_LEVEL`/`FREEZE_LEVEL`/in-flight chặn.
  - **Urgent-Close Immediate Retry:** giảm timeout khẩn (`g_asyncClose`/`g_asyncMod`) xuống `1.5s`, hạ throttle `BL_VirtManage` xuống `50 ms`, và khi đóng khẩn trên Live gặp `REQUOTE`/`PRICE_CHANGED`/`PRICE_OFF` hoặc `DONE_PARTIAL`, bắn retry ngay trong `BL_OnTradeTransaction` (tối đa 3 lần) thay vì chờ 150 ms + tick sau; giữ slot `g_asyncClose` khi partial-close (`PositionSelectByTicket` còn tồn tại).
  - **0 `GlobalVariableSet` trên `OnTick`:** chuyển lưu bền Virtual SL/TP sang dirty-flag + hàng đợi xóa `BL_VirtFlushPersist()` chạy trong `OnTimer()`/`OnDeinit()`.
  - **O(1) Open-Deal Ring Buffer:** cache giá vào `DEAL_ENTRY_IN` song song `DEAL_ENTRY_OUT` giúp `BL_ClosedMoveOverThresh` tra cứu O(1) RAM kể cả khi lệnh khớp và đóng trong cùng 1 tick.
  - **Broker-Timezone & Asset-Agnostic Friday Cutoff (`BL_FridayCutoffSec`):** đọc trực tiếp `SymbolInfoSessionTrade` để tự tắt cutoff trên tài sản 24/7 (phiên Thứ 7 ≥ 12h như BTCUSD) và thích ứng mọi múi giờ sàn (≤ 22:00 và cách giờ đóng cửa Thứ 6 ≥ 1h).
  - **Hoãn `BL_TrimExcessPendingMargin`** khi `g_blTradeImminent || g_blTickBurst` (trần chống treo 30s).
- **H1 Pivot Scalper (`ScalpEngine.mqh`):**
  - **Zero-Tick-Delay Fill Protection (`BL_HoggyOnFillDeal`):** chạy ngay từ `OnTradeTransaction(DEAL_ENTRY_IN)` để siết SL sau trượt giá `> 25% SL` / khôi phục SL-TP ECN với `immediateBroker = true`, kiểm tra trail tức thì, hủy phần dư pending nếu partial-fill (`ORDER_FILLING_RETURN`), và giải phóng `BL_ClearAsyncStop` khi fast-fill về trước `TRADE_TRANSACTION_REQUEST`.
  - **Cache O(1) vị thế mở (`g_hpTk/Scale/SlDist/OpenT`)** trong `BL_HoggyTrail` + bật `g_blTradeImminent = true` khi vị thế `state == 2` ở vùng scalp ưu tiên cao (mới khớp <10s, gần/đang trail, tiến về SL, hoặc tick burst).
  - **Cắt pending sớm khi spread giãn:** hủy khi `spread > 65% SL` (mọi vị trí) hoặc `spread > 40% SL` trong vùng `max(4×spread, 1.5×SL)` + mở rộng `nearBand` cho UI deferral.
  - **Vá state-machine & sổ lệnh:** kiểm tra `ORDER_STATE_CANCELED/EXPIRED/REJECTED` trước fallback nhận position; bổ sung `retryAt`, `minStopD` và spread check vào `qReady` (Best-Slot Priority); thêm lazy per-tick book snapshot.
- **Vòng lặp chính & NewsFilter (`Quantum Neon v1.17.mq5`, `NewsFilter.mqh`):**
  - Sửa lỗi `QN_AccountPnlInit()` bỏ `HistoryDealSelect(d)` thừa (trước đây ghi đè cache `HistorySelect` sau deal đầu tiên).
  - Đảo thứ tự `OnTick()`: chạy `BL_TrimExcessPendingMargin` **sau** `BL_ScalpTick`.
  - Chia sẻ cờ `g_blTickBurst` để hoãn `BL_NewsRefresh` (trần chống treo 5 phút), hoãn `QN_GuardSave` cho `g_peakEq`, và hoãn vẽ lại nút toggle HUD trong `OnChartEvent` khi đang giao dịch gấp; giữ timer 1s siêu nhẹ trên Live ngay cả khi tắt UI (vẫn gate `BL_CoreHeartbeat` đúng 15s); lọc `_Symbol` trong `OnTradeTransaction`.
- **Kiểm chứng thực tế MT5 Strategy Tester (`Quantum Neon v1.17.ex5`, MetaEditor64 `0 errors / 0 warnings`, Deposit $10,000, Leverage 1:100):**
  - **H1 Pivot Scalper 2026 (`XAUUSD+` M1, `Model=4` real ticks, `AllowOverlap=false`):**
    - Risk 0.5% (`d100`): 301 lệnh · **+$12,290.38** · PF **3.08** · WR 78.74% · EqDD 3.29% (`invalid_price=0`, `too_many_req=0`).
    - Fixed 0.01 (`d100`): 301 lệnh · **+$600.44** · PF **3.21** · WR 78.74% · EqDD 0.25% (AvgW $3.68, AvgL −$3.96).
    - Fixed 0.01 (`d250`): 299 lệnh · **+$606.44** · PF **3.27** · WR 78.93% · EqDD 0.25% (`too_many_req=0`).
    - Fixed 0.01 (`d500`): 301 lệnh · **+$602.46** · PF **3.19** · WR 77.74% · EqDD 0.25% (`too_many_req=0`).
    - UI Off (`InpShowDashboard=false, InpShowSignals=false`, Fixed 0.01 `d100`): 301 lệnh · **+$600.44** · PF **3.21** · EqDD 0.25% (**khớp 100.00%** UI On).
  - **H1 Pivot Scalper 2026 (`AllowOverlap=true`, Fixed 0.01, `d100`):** 796 lệnh · **+$2,280.40** · PF **5.33** · WR 84.42% · EqDD 0.42% (tăng +$71.70 vs v1.15).
  - **Đa tài sản & đa năm (Fixed 0.01, `AllowOverlap=false`, `d100`):**
    - `BTCUSD` M5 (`10–12/2026`, `Model=4`, `MaxSpread=0`, 24/7 Friday cutoff = 0): 75 lệnh · **+$17.37** · PF **1.70** · WR 54.67% · EqDD 0.09%.
    - `XAUUSD+` 2024 (`Model=0`): 418 lệnh · **+$258.64** · PF **1.98** · WR 71.05% · EqDD 0.28% (`0` exec fail).
    - `XAUUSD+` 2025 (`Model=0`): 353 lệnh · **+$428.79** · PF **2.41** · WR 72.24% · EqDD 0.18% (`0` exec fail).
  - **Hồi quy chéo 4 chiến lược (`08–12/2026`, `XAUUSD+` M1, `Model=4`, `d100`, Risk 0.5%):**
    - Triple Pivot: 218 lệnh · **+$4,712.02** · PF **2.54** · EqDD 2.24% (+$91.31 vs v1.16).
    - Trend DCA: 88 lệnh · **+$1,555.53** · PF **6.31** · EqDD 4.54% (**khớp 100%**, `0` fail).
    - H1 Pivot Swing: 42 lệnh · **+$101.07** · PF **1.11** · EqDD 3.57% (**khớp 100%**, `0` fail).
    - Combo All 5: 728 lệnh · **+$20,050.93** · PF **1.58** · EqDD 32.67% (**khớp 100%**, `0` fail).


## 10. v1.18 — Nghiên cứu định lượng real ticks 2021–2026 & chiến lược NY Opening Range Expansion (enum 15, magic +74)

### 10.1 Phạm vi nghiên cứu & dữ liệu
- Workspace `research/lab/` (data/, scripts/, charts/, results/, `KB_SYNTHESIS.md`, `EXPERIMENTS_LOG.md`, `REPORT.md`). Toàn bộ giả thuyết (kể cả thất bại), kết quả và lý do loại bỏ nằm trong `EXPERIMENTS_LOG.md`.
- Dữ liệu: **Exness real ticks** (ticks.ex2archive.com, ZIP tháng) `Bid/Ask` thực 2021-01-03 → 2026-12-27: 72 tháng, 286,413,317 tick hợp lệ (đã lọc 1.08M tick lỗi/trùng), spread trung vị 0.112–0.252 USD; bars M1–D1 kèm avg/max spread; giờ UTC, US DST xử lý vectorized. Phát hiện ZIP theo năm của Exness bị cắt dữ liệu → chỉ dùng ZIP tháng. Exness không có tick giờ 21:00 UTC (nghỉ rollover) → mọi chiến lược thoát trước 21:00 UTC.
- Chia dữ liệu chốt trước: IS 2021-01-01→2024-07-31 (60%), Val 2024-08-01→2025-10-07, Blind OOS 2025-10-08→2026-12-27.
- Simulator tick-exact (`simlib.py`, numba): fill buy ask/sell bid, spread thật, slippage 0.05 USD/oz mỗi chiều (limit: 0 vào), commission 0.07 USD/oz, swap 0.15 USD/oz/đêm qua 22:00 UTC; hỗ trợ market/stop/limit, BE/trail M5-close và tick-level với khoá 50% biên độ; không lookahead. Đã kiểm chứng bằng cách tái tạo cơ chế Hoggy-like trên 2025–2026 cho PF 1.48–4.25/WR 75–80% (khớp báo cáo Gold Beaver) trong khi 2021–2024H1 chỉ PF 0.92–0.94 → khẳng định simulator đúng và edge phụ thuộc chế độ trend.

### 10.2 Kết quả nghiên cứu tóm tắt
- Hơn 15 họ giả thuyết tick-exact đã thử và **loại** vì PF < 1 / expectancy âm hoặc marginal sau cost: VWAP band fade, Asia/London range sweep fade, PDH/PDL sweep fade, wick rejection, OR failure fade, trend pullback market, compression box pending-stop, level breakout continuation, M15 RSI exhaustion fade, VWAP limit pullback (WR 67–74% nhưng PF 0.87–0.91), daily trend rider, VWAP-band momentum stop, London ORB… (bảng đầy đủ trong `REPORT.md` §1 và `EXPERIMENTS_LOG.md`).
- Ứng viên duy nhất tick-dương ổn định trên IS: **NY-ORE**.

### 10.3 Luật chiến lược NY-ORE (`NyOreEngine.mqh`)
1. **Opening range:** 12 nến M5 (60 phút) bắt đầu đúng NY equities open DST-aware: **13:30 UTC mùa hè Mỹ (EDT) / 14:30 UTC mùa đông (EST)**. OR high/low lấy từ 12 nến M5 đã đóng (Bid).
2. **Bộ lọc xu hướng:** H4 EMA50 vs EMA200 (nến H4 đã đóng, shift 1). Trend tăng → chỉ đặt Buy Stop; trend giảm → chỉ đặt Sell Stop; bằng nhau → không giao dịch.
3. **Vào lệnh:** tại tick đầu tiên của nến M5 sau khi OR kết thúc, đặt pending stop: Buy Stop = OR_high + 0.1×ATR14(M15); Sell Stop = OR_low − 0.1×ATR14(M15). Order hết hạn sau **120 phút** (và bị hủy khi gặp tin theo News Filter). 1 lệnh/ngày, tối đa 1 vị thế.
4. **SL/TP:** Hard SL = biên đối diện OR ∓ 0.3×ATR14(M15); TP = 3R (R = |entry − SL|). Luôn có Hard SL ngay khi khớp.
5. **Quản lý lệnh (tick-level):** khi lãi đạt ≥ 0.4R: SL = max(MFE − 0.4R, entry + 0.5×(MFE − entry)) (mua; bán đối xứng) — khoá 50% biên độ đã đạt; đồng thời **bỏ TP** để trail tự do. Nếu SL mới đã vượt giá hiện tại → đóng market ngay.
6. **Thoát cứng:** đóng vị thế/hủy lệnh lúc **21:00 UTC** (tránh rollover 20:58–22:05 UTC và swap qua đêm).
7. **Magic:** base + 74. LOT theo hệ thống chung (Fixed / Risk % + margin cap), guard/news/spread/session dùng chung `QN_SuEntryAllowed`.

### 10.4 Kết quả kiểm định 6 bài (tick-exact Exness 2021–2026; chi tiết `results/NY_OR_Expansion.md`, chart `charts/NY_OR_Expansion_*.png`)
| Segment | n | WR | PF | expR | NetR | MaxDD% | maxCL | tpd |
|---|---|---|---|---|---|---|---|---|
| IS | 342 | 59.1% | 1.21 | +0.042 | +14.4 | 5.6 | 6 | 0.26 |
| Val | 144 | 63.9% | 1.01 | +0.002 | +0.3 | 8.5 | 5 | 0.33 |
| Blind OOS | 159 | 66.0% | 1.13 | +0.029 | +4.6 | 5.7 | 3 | 0.36 |
| ALL | 645 | 61.9% | 1.14 | +0.030 | +19.3 | 8.8 | 6 | 0.29 |

- **Đạt:** dương cả IS/Val/OOS; walk-forward 8/12 nửa năm dương; plateau 25/25 + 25/25 ô dương (or_bars 10–18 × offset 0.05–0.25; sl_atr 0.15–0.75 × expire 12–36); ablation: mất lọc trend PF 0.99, dịch phiên sang 11h/16h UTC PF 0.91; stress 1.5× / 2× cost vẫn dương (PF 1.09 / 1.04); maxCL ≤6.
- **Không đạt (ghi nhận trung thực):** PF < 1.45; tần suất 0.26–0.36 < 0.8 lệnh/ngày; Monte Carlo random-direction p = 0.020 (>0.01); bỏ top 5% lệnh thắng → PF 0.85 (−20R); 6–12 tháng gần nhất PF 0.80–1.00; 2025H1/2026H2 âm nhẹ. Vì vậy NY-ORE là strategy **opt-in** (không mặc định, không thuộc Combo) và cần người dùng tự đánh giá rủi ro.
- **Đối chiếu MT5 Strategy Tester (Vantage XAUUSD+, Model=4 real ticks, 10–11/2026, Risk 0.5%, Deposit $10k):** 23 lệnh, WR 73.9%, PF 1.40, Net +$57.13, MaxDD 0.89%, max consecutive losses 1; lệnh đặt đúng 17:30 server (= OR end, DST-aware), SL/TP đúng geometry 0.3×ATR/3R và lot theo Risk %. Khác biệt với Python (PF 1.40 vs 1.13) do dữ liệu Vantage vs Exness, căn H4 theo server vs UTC, trail từng tick và sizing lãi kép — ghi nhận, không che giấu.

### 10.5 Cài đặt & giờ server/broker
- Chọn `InpStrategy = NY Opening Range Expansion (15)` hoặc nạp preset `presets/QuantumNeon_NYORE_Risk.set` / `QuantumNeon_NYORE_Fixed.set`.
- EA tự tính UTC từ giờ server bằng `QN_SuToUtc` (giả định server chuẩn của dòng Gold Beaver: UTC+2 mùa đông / UTC+3 mùa hè US DST, đã dùng cho mọi engine khác). Nếu broker có offset khác (vd Exness GMT+0 hoặc server khác lệch 1–2 giờ), cần kiểm tra giờ server lúc đặt lệnh: lệnh phải rơi đúng vào OR end **13:30 UTC (hè) / 14:30 UTC (đông)** trên chart; nếu lệch, KHÔNG dùng preset này đến khi căn lại `QN_SuServerOffsetMin` trong `StratUtil.mqh` (dùng chung toàn EA).
- Khuyến nghị: tài khoản **hedging**, spread XAUUSD thấp (Exness Standard/Vantage), bật `InpNewsFilter=true`, `InpMaxSpreadPoints=300`; không chạy đồng thời nhiều instance NY-ORE cùng magic/tài khoản; có thể chạy song song với instance H1 Pivot Scalper ở magic khác.
- Preset mới: `QuantumNeon_NYORE_Fixed.set`, `QuantumNeon_NYORE_Risk.set` (17 input, `InpStrategy=15`).


## 11. Phase 2 (v1.18 research) — Nghiên cứu phi truyền thống: Microstructure, Information Bars, Cross-Asset, WFO & Regime Routing

Toàn bộ chi tiết trung thực: `research/lab/phase2/PHASE2_LOG.md` (results `phase2/results/`, charts `phase2/charts/`). Tóm tắt:
- Dữ liệu bổ sung: Exness real ticks 2021–2026 cho XAGUSD, EURUSD, USDJPY, DXY (287 file tháng); 34 đặc trưng tick microstructure trên 286M tick XAUUSD (423k nến M5) + 72 đặc trưng tổng hợp (micro, fractal/vol/moments, cross-asset).
- **Hướng 1 (microstructure):** IC ổn định 6/6 năm thật (tick/w-magnitude/quote imbalance & absorption âm tại 30m; spread z dương tại 60m) nhưng decile spread chỉ 0.02–0.03 ATR15 (~0.1 USD/30m) < chi phí thực 0.22–0.30 USD → không monetizable ở M5 retail.
- **Hướng 2 (information bars):** tick/TIB/range bars chuẩn hóa đuôi rất mạnh (kurtosis 130 → 10–26); TIB/range bars lộ autocorrelation dương (range sign-ac 0.09–0.14, momentum hit 54–57%) nhưng gross/bar 0.04–0.08 USD < cost → chưa khả thi.
- **Hướng 3 (cross-asset):** tương quan đồng thời mạnh (XAG ~0.7–0.8, DXY −0.37), lead-lag ±40 phút ≈ 0; bạc dẫn vàng ngắn hạn (xau_xag_zdiv IC +0.011, t-like 7.1, 6/6 năm) nhưng tick-exact PF 0.99 (SilverLead xz>2.5) — edge ≈ cost, phụ thuộc regime.
- **Hướng 4 (feature mining + payoff):** DecisionTree sâu 2–3 qua Rolling WFO 8 fold (2023H1→2026H2) cho IC OOS +0.017…+0.024 nhưng lệnh top/bottom decile âm sau cost; adverse tick-flow exit cải thiện NY-ORE nhẹ (PF 1.14→1.20, netR +19.3→+25.3R, `m_w_imb±0.2`) nhưng không đủ để nâng cấp; time-decay/adverse-exit không cứu được RSI fade/VWAP limit.
- **Hướng 5 (regime router):** regime eff48/vr12/atr_ratio phân hóa hiệu suất (NY-ORE tốt nhất ở vr12 thấp/cao; SilverLead chỉ dương ở vr12 cao). Ensemble NY-ORE + SilverLead(vr12>1) stitched WFO 2023–26: n=1185, WR 54.1%, PF 1.06, netR +19.6R, tpd 0.81 — đạt tần suất nhưng PF thấp hơn NY-ORE (PF 1.11, tpd 0.32) và DD sâu hơn → **không vượt trội rõ rệt**.
- **Quyết định:** không tích hợp strategy mới nào vào v1.18 (mã nguồn/preset giữ nguyên như §10). Công bố **Alpha Frontier Map** (`phase2/charts/alpha_frontier_map.png`): vùng khả thi duy nhất sau chi phí là breakout + trail (PF 1.06–1.20 ở 0.3–0.8 lệnh/ngày); không có điểm nào trên XAUUSD 2021–2026 real ticks đạt đồng thời tần suất ≥0.8–2.5 lệnh/ngày, WR 60–75% và PF ≥1.45/1.30 OOS.


## 12. Phase 3 (v1.18 research) — Thoát khỏi bức tường chi phí: Swing cấu trúc, Limit execution, Đa tài sản & Order-Flow Daily (enum 16, magic +26 từ v1.19)

Toàn bộ chi tiết trung thực: `research/lab/phase3/PHASE3_LOG.md` (results `phase3/results/`, charts `phase3/charts/`).

- **Dữ liệu mới:** tải thêm Exness real ticks 2021–2026 cho **BTCUSD, US500, GBPUSD** (mỗi mã 72 file tháng); bổ sung XAGUSD/EURUSD/USDJPY/DXY; xây cache tick năm có overlap 7 ngày (cho hold xuyên năm), micro features 34 cột cho 6 khung giờ UTC trên 7 mã; phát hiện & sửa mốc rollover/break theo **US DST** (nghỉ 21:00–22:00 UTC mùa hè Mỹ, 22:00–23:00 UTC mùa đông) trong `simlib` (swap + triple-swap thứ Tư theo giờ break).
- **Trụ cột 1 (H1/H4/D1 structural & session):**
  - Overnight/Intraday: vàng có drift dương ngoài giờ Mỹ (21:00→13:00 UTC) nhưng tick-exact toàn bộ ngày thường chỉ PF 1.18–1.19; "đêm chỉ mùa đông" PF 1.43 là mẫu bị chọn lọc theo mùa, bỏ. **FX overnight drift (EURUSD/GBPUSD 21:30–23:00 UTC, t-stat 7–9) là ảo giác do spread nới 3–6× lúc rollover** — tick-exact PF 0.69–0.77 (âm).
  - Volatility contraction D1: **NR4 + close>SMA200 long vàng** PF 1.96, 6/6 năm dương, nhưng 2026 phẳng (PF 1.03), OOS 1.27 và **không generalize** (XAG 1.10, EUR 0.95, USDJPY 1.18, BTC 0.98) → không tích hợp. H4 NR8/NR12 PF 1.34–1.37 nhưng 2021/2023 âm.
- **Trụ cột 2 (Passive limit execution):** Buy/Sell Limit đón sâu 0.3–0.8×ATR15 với fill siêu bảo thủ (Ask < Limit − buffer, fill tại limit) trên tín hiệu absorption 6/6 năm: fill 39–55%, PF 0.71–0.91 — adverse selection khiến limit không cứu được nhóm tín hiệu này → loại.
- **Trụ cột 3 & 4 (Đa tài sản & payoff):** phát hiện **order-flow đầu ngày (00:05/04:05/16:05/20:05 UTC) dự báo lợi suất 24h** trên nhiều tài sản (micro features). Mạnh nhất & ổn định nhất: **XAUUSD bar 04:00–04:05 UTC: quote_n (IC +0.05, dương cả 6 năm) và w_imb**. Các tín hiệu khác (tick_skew giờ 00/16/20 của vàng, disp_shift US500 16h, disp_shift USDJPY 16h, run_imb EURUSD 20h short) đóng góp tần suất nhưng IC không ổn định từng năm/outlier cá nhân yếu. Portfolio 8 thành phần + NY-ORE (giới hạn 1 vị thế/mã): full PF 1.35, stitched 2023–26 PF 1.31, tpd 0.71; nới 2 vị thế/mã + TP 1R: tpd 0.94, PF 1.34, stitch 1.31, outlier dương +30R nhưng 2026 chỉ +2.6R và 6M gần nhất âm; từng thành phần phụ không tự đạt gate → **không tích hợp cả bộ như một sản phẩm đa tài sản**; chỉ tích hợp lõi vàng đã đạt gate độc lập.
- **Chiến lược tích hợp: Order-Flow Daily (XAUUSD, enum 16, `FlowDailyEngine.mqh`, magic base+26 từ v1.19 — trước đây +75 trùng Iron):**
  - Luật: Mon–Thu UTC; trong bar 04:00–04:05 tích lũy tick: `quote_n = Σ(Ask_i−Ask_{i−1}) / (meanSpread·n)`, `w_imb = Σ(Mid_i−Mid_{i−1}) / Σ|Mid_i−Mid_{i−1}|`. Tick đầu tiên ≥ 04:05 UTC: nếu `quote_n ≥ 0.013` và `w_imb ≥ 0.04` → **BUY market**, hard SL = bid tham chiếu − 1.0×**ATR14(UTC D1)**, **không TP**; thoát tại tick đầu tiên ≥ 24h sau mốc 04:05 UTC; 1 lệnh/ngày, long-only.
  - ATR14 UTC D1 được EA tự dựng từ M5 history theo ngày UTC (≥100 nến/ngày), đúng parity nghiên cứu; lot/risk dùng hệ thống chung (Fixed/Risk %, tự normalize digits/contract/tick value → chạy được trên mọi symbol chart, không hardcode vàng).
  - **Kiểm định tick-exact Exness 2021–2026 (đơn vị R, chi phí spread+slip+comm $7/lot+swap 3.65%/năm + triple-swap thứ Tư):** n=222, WR 56.3%, PF **1.64**, expR +0.111, netR +24.5R, maxDD 2.8R, maxCL 5, tpd 0.10; **6/6 năm dương** (2021 +0.3, 2022 +2.8, 2023 +4.4, 2024 +8.2, 2025 +3.9, 2026 +4.9). Stitched WFO 2023–26 (causal, không refit): n=137, PF **1.89**, netR +21.5R. IS PF 1.63 / VAL 1.45 / OOS (2025-10→2026-12) PF **1.94** (+6.1R). Bỏ top 5% lệnh thắng: PF **1.14**, netR +5.2R (vẫn dương). Stress 1.5× / 2× chi phí: PF **1.57 / 1.51**. Monte Carlo random-side 1000 lần: p=**0.003**. Plateau 7 mức quote_n × 5 mức w_imb = **35/35 dương** (PF 1.43–1.94, đều vượt outlier PF 1.0); SL 0.5–2.0 ATR & TP 0–2R đều dương. Recent 12M PF 2.18 (+4.9R), 6M PF 1.37 (+1.3R).
  - So với NY-ORE (PF 1.13–1.14, OOS 1.13, outlier PF 0.84, tpd 0.29): PF/OOS/outlier/stress tốt hơn rõ rệt, nhưng tần suất thấp hơn (0.10 lệnh/ngày) và long-only — là strategy **opt-in** (preset riêng), không mặc định/không Combo.
  - **Đối chiếu MT5 Strategy Tester CLI (Vantage XAUUSD+, M5, Model=4 real ticks, 2026-06-01→2026-12-15, Risk 0.5%, $10k):** 9 lệnh BUY đúng 06:05 server mùa đông / 07:05 server mùa hè (= 04:05 UTC), SL đúng `bid tham chiếu − ATR_D1` (ATR 71–114 USD), time-exit đúng 24h, 2 lệnh chạm SL; final balance 10 007.90 USD. Khác biệt kết quả nhỏ do feed Vantage khác Exness và min-lot 0.01 khi risk 0.5% (risk thực ~1%/lệnh) — ghi nhận trung thực.
  - Preset: `QuantumNeon_FLOW_Fixed.set`, `QuantumNeon_FLOW_Risk.set` (`InpStrategy=16`). Chạy đa biểu đồ: mỗi chart một instance cùng EA, đặt `InpMagic` khác nhau (magic engine = base+26 từ v1.19); các tham số trait theo symbol chart; khuyến nghị chỉ dùng XAUUSD (đã kiểm định) cho đến khi có nghiên cứu riêng cho mã khác.
- **Giới hạn thừa nhận:** tín hiệu được chọn từ màn hình 2021–2026 nên OOS 2023–26 không hoàn toàn "mù" về mặt chọn feature (threshold thì cố định, không refit); năm 2021 chỉ +0.3R (rất mỏng); tần suất 0.10/ngày; thị trường/flow regime có thể đổi (2026 đã giảm số tín hiệu còn 19 giao dịch); chưa có dữ liệu forward-test ngoài 2026-12-27.

## 13. Phase 5 (v1.18 mở rộng) — ATR-UBS, sửa outlier & danh mục synchronous 6 thành phần (enum 17–21)

Toàn bộ log chi tiết trung thực: `research/lab/phase5/PHASE5_LOG.md` (scripts/results/charts + pickle trong `research/lab/data/phase5/`).

- **Trụ cột 1 — Giải mã UBS:** ATR-normalized dạng hẹp (SL 0.03–0.08×ATR) âm 2022–2023 (0/180 config dương năm 2023 trên XAU); USTEC/BTC/XAG 0/180 config dương. Thêm vol-regime gate `ATR_D1 ≥ median 250 ngày` + bracket rộng (`SL 0.25×ATR_D1, TP 0.20×ATR, trail 0.06×ATR, gap 0.50×ATR`) cho lõi **UBS-ATR** dương 6/6 năm: n=1822, net +175.2R, Ann +29.2R, DD 19.9R, PF 1.69, drop top5% +103R, stress1.5× +141.3R PF1.54, stress2× +109.6R PF1.40 (drop5% +38R). TitanH1 replica nhanh dương 6/6 (+64R, DD4.9, tpd 0.24) nhưng chưa port đủ D1/news/session → chưa tích hợp; Hoggy drop5% PF1.02 → loại.
- **Trụ cột 2 — Outlier đúng bản chất & Synchronous portfolio:** capped payoff dùng MaxShare/Winsor99/drop1%/drop5trades/CI; open-tail dùng thêm drop5% (tất cả open-tail dương: UBS +103R, NR4 +22R, Flow +6R). Simulator path-dependent có causal inv-vol weight (trailing 180 ngày, clip 0.25–1.5, rebalance tháng), cap open-risk 3.0R. **Core6** (XAU IB frac75 tp2, USTEC IB sl1.0 tp1.5 no-trend, BTC Shock, XAU Flow, XAU NR4, XAU UBS-ATR): base n=4160, **Ann +54.1R, MaxDD 17.9R, Calmar 3.02, tpd 1.90, PosM 81%, 6/6 năm dương; stress1.5× +43.3R Cal2.18; stress2× +32.9R Cal1.51 (6/6 năm dương)**; static-weight parity Ann +50.6R Cal2.72, stress2× +29.7R Cal1.33. Segments IS/VAL/OOS net +177.6/+61.7/+85.5 (PF 1.37/1.37/1.36); stitched 2023–26 Ann +59.1R Cal3.29. Correlation 6 thành phần |ρ|≤0.04.
- **Trụ cột 3 — Bug & tích hợp:** sửa `maxPos=0` ở Demark/Maker/MeanRev/Pivot/Orb và thêm cap cho Iron; thống nhất server→UTC một nguồn `QN_SuToUtc` (auto-GMT live cho Exness GMT+0/Vantage +2/+3, bỏ EU-DST riêng của Trend/Iron); tester fallback Vantage UTC+2/+3 do MT5 tester ép TimeTradeServer==TimeGMT. 5 engine/chế độ mới: enum 17 IB Breakout, 18 Shock Continuation, 19 NR4 Daily, 20 UBS ATR, 21 XAU Basket (chạy IB+NR4+UBS+Flow trên 1 chart); engine mới dùng chung sizing tự normalize digits/tick/contract; magic: Flow +26, IB +27, Shock +28, NR4 +29, UBS ATR +30..32 (tránh vùng Core 0–20, Hoggy 36–50, Swing 60, DCA 70–80, Iron 75). Build 0 errors/0 warnings.
- **Preset & phân bổ:** `presets/QuantumNeon_P5_XAU_Basket_{Risk,Prop,Fixed}.set`, `QuantumNeon_P5_USTEC_IB_{Risk,Prop}.set`, `QuantumNeon_P5_BTC_Shock_{Risk,Prop}.set`, và `QuantumNeon_P5_XAU_IB_Risk.set`, `QuantumNeon_P5_NR4_Risk.set`, `QuantumNeon_P5_UBS_ATR_Risk.set`. Risk preset dùng `InpRiskPercent=0.33` (unit R) × weight tĩnh (IB XAU 0.90, IB USTEC 0.73, Shock 0.95, Flow 1.49, NR4 1.46, UBS 0.72) + `InpPortfolioRiskCap=3.0`, news off, allowOverlap true; spread preset 300 (XAU), 800 (USTEC), 10000 (BTC). Prop preset 0.22% + DailyLoss 2% + MaxDD 4%. **3 chart**: XAUUSD basket, USTEC/US100/NAS IB, BTCUSD Shock. $10k: min lot 0.01 XAU làm risk thực của Flow/NR4/IB/UBS cao hơn 0.33%×weight (NR4 ~1.4%/lệnh ở $10k) → muốn đúng thiết kế cần **≥$30k** hoặc broker lot 0.001; cross-check 6 tháng 2026 XAU basket trên $10k cho kết quả âm (PF 0.84) đúng vì lý do min-lot này, còn trên $100k cùng 201 lệnh dương PF 1.07/Net +$1,188.65/EqDD 4.39%; $1k không đủ chạy XAU basket với min lot 0.01 (khuyến nghị không dùng/cent account); Prop dùng preset `_Prop`, chỉnh guard theo quỹ, hedging account, equity ≥$30–50k.
- **Đối chiếu MT5 Strategy Tester CLI (Vantage real ticks, 2026):** IB XAUUSD+ 06–12/2026: 78 lệnh, PF1.13, Net +$103.99, EqDD 2.82%; NR4 XAUUSD+ cả 2026 (cap-off): 34 lệnh, PF0.73, Net −$562.48, EqDD 14.38% (Vantage feed + min-lot, cảnh báo đỏ; Exness research 40 lệnh PF1.03); UBS-ATR XAUUSD+ 06–12/2026: 116 lệnh, PF2.27, Net +$353.06, EqDD 1.19%; BTC Shock 10–12/2026: 41 lệnh, PF1.04, Net +$13.36, EqDD 1.87%; XAU basket 06–12/2026: $10k −$349.53/PF0.84 (min-lot), $100k +$1,188.65/PF1.07/EqDD 4.39%. Chi tiết `research/lab/phase5/results/mt5_crosscheck*.txt`; khác biệt feed Vantage vs Exness được ghi nhận; USTEC chưa có dữ liệu trong terminal Vantage nên chưa cross-check MT5.
- **Giới hạn đã công bố:** DD tính trên closed equity (chưa mark-to-market đồng thời); cap trong EA xấp xỉ (không reserve pending, weight tĩnh thay causal); auto-GMT tester fallback Vantage; USTEC/BTC stress mỏng; NR4 standalone Vantage 2026 PF0.73 (Exness PF1.03) — cảnh báo feed; chiến lược mới chưa forward test ngoài 2026-12-27.


## 14. Phase 6 (v1.18 Production Suite) — Kiểm toán 100% Gold Beaver 5.58 & Flagship Trio (enum 22–26)

Toàn bộ nhật ký & kiểm toán chi tiết: `research/lab/phase6/GOLD_BEAVER_INVENTORY.md` và `research/lab/phase6/PHASE6_LOG.md` (biểu đồ `phase6/charts/`, báo cáo MT5 `phase6/results/`).

- **Kiểm toán 100% `GoldBeaverStrategy.mqh` (5.245 dòng, 6 engine, 39 mode):** Không có mảng lịch sử hardcode kiểu `IronStop`. Cả 4 engine lọt chung kết (`Core`, `Reaper`, `Titan`, `UBS-ATR v2`) đều vượt kiểm định Lookahead cơ học (`TRUNCATION=PASS`, `CORRUPTION=PASS`) và đạt **100% ô dương trên Parameter Plateau 2D** (`HiWR_v2` 25/25, `Reaper` 16/16, `TitanH1_Pct` 16/16, `UBS_ATR_v2` 16/16). Các mode siêu scalping/rủi ro lớn (`G-Host`, `Hoggy ATR`, `Titan D1`, `F90H4`, `Reaper Grps 1/5/6`, cross-asset `XAG/BTC/USTEC`) đã bị loại hoặc cắt tỉa trung thực.
- **Khắc phục triệt để 3 điểm yếu của Phase 5:**
  1. **Sửa lỗi min-lot `$10k`:** Mọi engine Phase 6 đều có `SL90 ≤ $41.2` (so với NR4 `$140`), giúp tài khoản `$10,000` (Risk 1% hoặc Prop 0.5%) chạy **0.0% lệnh bị kẹp min-lot `0.01`**, scale khớp 100% với tài khoản `$50,000`.
  2. **Mở khóa nghẽn lệnh tháng 7–8–10 của `UBS-ATR` (`enum 26`):** Thay gate cứng `med250` bằng **Soft Risk Scaling** (`w=0.40` khi `ATR_D1 < med250` & `ATR/spread ≥ 100`, `w=1.00` khi `ATR_D1 ≥ med250`) + sửa bug `UbsAtrEngine.mqh:289` nhân `0.72×` khi chạy độc lập.
  3. **Input `InpTesterGmt` (`StratUtil.mqh`):** Cho phép chọn rõ `Vantage UTC+2/+3 US DST (0)` vs `Exness UTC+0 (1)` trong MT5 Strategy Tester (Live vẫn tự động nhận diện offset từ đồng hồ terminal).
- **5 chế độ mới (enum `22..26`, giữ nguyên 100% enum `0..21`):**
  - **`22` — `QN_STRAT_P6_TRIO_SAFE` (MẶC ĐỊNH MỚI):** Tổ hợp tinh gọn 3 engine **KHÔNG scalping**, tương quan thấp (`ρ = 0.22–0.28`): `ComboSafe Clean` (Core 3 kênh, magic `+3,+4,+10`) + `Reaper Safe` (`ReaperEngine.mqh`, Groups 2/3/4/7 không M1/M15 noise exit, O(N) monotonic stack M1, magic `+52..+59`) + `Titan H1 Pct` (`TitanEngine.mqh`, 24/26 H1 pivot `% giá`, magic `+51`), cap open-risk `3.0R`. Python 6 năm (2021–2026): **6/6 năm dương** cả Base (`WR 84.1%, PF 1.78, +37.9R/yr, DD 11.3R, Calmar 3.37`) lẫn **Stress 2.0×** (`WR 73.4%, PF 1.53, +27.5R/yr, DD 16.6R, Calmar 1.65`).
  - **`23` — `QN_STRAT_P6_COMBO_SAFE`:** Core Channel 3 kênh sạch (bỏ kênh `F90H4` lỗ). Python 6 năm Stress 2.0×: `PF 2.03, +28.1R/yr, Calmar 2.29, 6/6 năm dương`.
  - **`24` — `QN_STRAT_P6_HIWR_V2`:** Gold Beaver Mode 1 `HiWR v2` (2 kênh, `SL90 $24.8`, MaxDD `8.9R`, MaxCL `4`, `m26 ≥ 9`).
  - **`25` — `QN_STRAT_P6_TITAN_H1_PCT`:** Titan H1 `% giá` độc lập (`SL 0.50%`, `TP 0.33%`, M1-close profit lock `+0.13% → +0.0335%`, MaxDD `4.3R`, MaxCL `3`, 6/6 năm dương ở Stress 2.0×).
  - **`26` — `QN_STRAT_P6_UBS_ATR_V2`:** UBS-ATR v2 Soft250 (hết nghẽn lệnh tháng 7–8–10).
- **Đối chiếu MT5 Strategy Tester CLI (`Model=4` Real Ticks, `XAUUSD+`, `M15`, `2026.01.02→2026.12.24`, 175M ticks, Quality 98%, Risk `1.0%`/lệnh, `ExecErrors=0`):**

| Chế độ (Enum) | Vốn | Lệnh | WR (Long / Short) | Net Profit (%) | PF | Max EqDD | RF | LR | MaxCL | MinLot 0.01 | Tháng thấp nhất |
|---|---|---|---|---|---|---|---|---|---|---|---|
| **`P6_TRIO_SAFE` (22)** | **$10,000** | **543** | **90.24%** (89.9% / 90.5%) | **+$23,788.08 (+237.88%)** | **3.47** | **7.44%** | **8.77** | **0.98** | 5 | **0.0%** | **16** |
| **`P6_TRIO_SAFE` (22)** | **$50,000** | **543** | **90.42%** (89.9% / 90.8%) | **+$135,121.48 (+270.24%)** | **3.50** | **7.58%** | **8.90** | **0.98** | 5 | **0.0%** | **16** |
| **`P6_COMBO_SAFE` (23)** | **$10,000** | 263 | **91.63%** (91.0% / 92.0%) | **+$9,619.83 (+96.20%)** | **4.94** | **4.92%** | **14.03** | **0.97** | 3 | **0.0%** | 0 (T7) |
| **`P6_HIWR_V2` (24)** | **$10,000** | 246 | **89.43%** (86.5% / 91.9%) | **+$4,858.48 (+48.58%)** | **2.61** | **6.04%** | **5.56** | **0.95** | 2 | **0.0%** | **10** |
| **`P6_TITAN_H1_PCT` (25)** | **$10,000** | 71 | **85.92%** (90.6% / 82.1%) | **+$1,838.32 (+18.38%)** | **2.91** | **2.06%** | **7.38** | **0.98** | 2 | **0.0%** | **3** |
| **`P6_UBS_ATR_V2` (26)** | **$50,000** | 504 | **86.71%** (87.9% / 85.9%) | **+$35,592.32 (+71.18%)** | **2.24** | **5.16%** | **8.39** | **0.94** | 6 | **0.0%** | **27** |

- **Bộ preset Phase 6 mới trong `presets/`:** `QuantumNeon_P6_Trio_Safe_Risk.set` (Risk 1%, Cap 3.0R), `QuantumNeon_P6_Trio_Safe_Prop.set` (Risk 0.5%, DailyLoss 4%, MaxDD 8%), `QuantumNeon_P6_Trio_Safe_Fixed.set` (Fixed 0.01 lot), `QuantumNeon_P6_ComboSafe_Risk.set`, `QuantumNeon_P6_HiWRv2_Risk.set`, `QuantumNeon_P6_TitanH1_Risk.set`, `QuantumNeon_P6_UBS_ATR_v2_Risk.set`.

---

## 15. v1.19 — Production Release, Gia cố Live VPS & Giải đấu Độ trễ MVP (`0 ms` / `100 ms` / `Random delay`)

### 15.1 Tinh gọn & Gia cố kiến trúc
- **Xóa 12 engine `.mqh` yếu/thử nghiệm + `P5Daily.mqh`:** Giữ đúng **14 chiến lược** (`0..13`, bao gồm **`Iron Stops v2`** bổ sung ở Phase 7, bảng Magic Number `base+0..+80` **0 trùng lặp**, Iron v1 `+75` / Iron v2 `+76`), rút gọn `P5Daily.mqh` → `DailyVol.mqh` (chỉ giữ `ATR14 D1 + median 250`).
- **Gia cố `BE_ARM` & `BL_ModifySLTP` cho Live VPS (`Exec.mqh` + 7 engine):**
  - Chuẩn hóa toàn bộ SL/TP/Entry bằng `BL_NormPrice` (tôn trọng cả `SYMBOL_TRADE_TICK_SIZE` lẫn `_Digits`).
  - Nâng cấp backoff modify sang độ phân giải microsecond (`150 ms` cho lỗi giá tạm thời `REQUOTE`/`PRICE_CHANGED`/`PRICE_OFF`, `2s` cho lỗi khác), thêm 1 lần retry tức thì kèm refresh quote trong nhánh sync `BL_ModifySLTP` (không spam log).
  - `CoreEngine`: ủy thác kiểm tra `STOPS_LEVEL`/`FREEZE_LEVEL` + lưới đệm Virtual SL trực tiếp cho `BL_ModifySLTP(..., immediateBroker=true)`.
  - `TitanEngine`: thêm chốt trạng thái `g_titLockArmedTk` để không bao giờ mất khóa lãi M1-close nếu lệnh modify đầu tiên gặp requote/freeze; chỉ xác nhận `g_titLockDoneTk` khi `POSITION_SL` thật đã đạt mức khóa.
  - `UbsAtrEngine`: thêm tự khôi phục SL/TP ban đầu nếu `curSL <= 0` và hủy pending tức thì khi gặp tin hoặc chạm trần `PortfolioRiskCap`.
- **Nâng cấp `PortfolioRiskCap` thông minh (`StratUtil.mqh`):**
  - `QN_ActiveRiskR()` loại trừ các vị thế đã có `POSITION_SL` thật ở mức hòa vốn/dương (`BE+`) vì không còn rủi ro âm `1R`.
  - Khi `QN_ActiveRiskR() >= InpPortfolioRiskCap`, chặn mọi lệnh mới và tự động hủy pending đang treo (`QN_CancelPendingsAtRiskCap`, riêng `Hoggy` xử lý nội bộ để cooldown sạch về `state=0`) nhằm ngăn khớp chùm vượt trần rủi ro.
  - **So sánh A/B trên `Flagship Trio` (`0 ms`, `$10k`, Risk `1%`, `Model=4` real ticks 2026):**
    - `v1.18` (cap cũ không hủy pending): `543 lệnh`, `+$23,788 (+237.9%)`, PF `3.47`, EqDD `7.44%`, RF `8.77`, LR `0.98`, MaxCL `5`, min tháng `16`.
    - `v1.19` (Smart RiskCap BE+ & hủy pending): `416 lệnh`, `+$14,019 (+140.2%)`, PF `3.13`, **EqDD giảm còn `5.18%` (-30%)**, **RF tăng lên `10.68` (+22%)**, **LR `0.99`**, **MaxCL giảm còn `4`**, **min tháng tăng lên `19`**, `CritErrors = 0`, `ExecWarns = 0`.
    - `NewsFilter=false` vs `NewsFilter=true` trên MT5 Tester: **khớp 100.00%** (`+$14,018.84`, `416` lệnh, `0` lỗi; trên Live/Demo tự động kích hoạt Native MT5 Economic Calendar).

### 15.2 Bảng tổng hợp đầy đủ 13/13 Chiến lược dưới Độ trễ thực tế (`Quantum Neon v1.19.ex5`, MT5 `Model=4` Real Ticks 2026)
- **Điều kiện đo chuẩn hóa 100% công bằng (apples-to-apples):** `XAUUSD+`, `M15`, `2026.01.02 → 2026.12.24` (175,001,096 real ticks, Quality `98%`; máy cục bộ chỉ có cache `.tkc` đủ 12 tháng năm `2026`, kiểm định đa năm 2021–2026 đối chiếu từ Python Exness 286M real ticks), Deposit `$10,000`, Leverage `1:100`, **Risk `1.0%`/lệnh**, `InpNewsFilter=true`, `InpTesterGmt=0`, **`CritErrors = 0` trên toàn bộ 29/29 run** (chi tiết: `research/lab/phase6/results/v119_full_13_matrix.txt` & `v119_mvp_tournament.txt`).

| Enum | Chiến lược | Lệnh | Min T | `100 ms` Net% | PF₁₀₀ | WR% | R:R thực | EqDD% | RF₁₀₀ | MCL | `Random` Net% | PF_rnd | EqDD_r | Giữ PF | Warns (100/R) | Avg Hold |
|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **0** | **Flagship Trio *(default)*** | 472 | **19** | **+167.0%** | **3.36** | **90.2%** | 0.37× | **6.00%** | **10.53** | 4 | **+194.1%** | **2.78** | 9.65% | 83% | 10 / 19 | 1h 11m |
| **1** | **ComboSafe Clean** | 255 | 0 (T7) | +86.4% | **4.71** | **91.8%** | 0.44× | **4.82%** | **13.07** | 3 | +88.3% | **3.94** | **4.49%** | 84% | 4 / 8 | 3h 42m |
| **2** | **HiWR v2** | 246 | 10 | +48.6% | 2.61 | 89.4% | 0.32× | 6.04% | 5.56 | **2** | +45.7% | 2.46 | 6.22% | **94%** | **0** / 7 | 0h 57m |
| **3** | **Reaper Safe** | 215 | 11 | +46.6% | 3.13 | 89.8% | 0.37× | 5.80% | 5.22 | 3 | +40.7% | 2.46 | 8.45% | 79% | 3 / 17 | 0h 57m |
| **4** | **Titan H1 Breakout** | 71 | 3 | +18.3% | 2.71 | 84.5% | 0.51× | **2.68%** | 6.31 | **2** | +10.8% | 2.00 | **2.66%** | 74% | **0** / **1** | 0h 28m |
| **5** | **UBS-ATR Strict** | 324 | 0 (T10) | +58.1% | 2.69 | 86.7% | 0.42× | **4.77%** | 7.88 | 3 | +66.9% | 2.71 | **4.65%** | **101%** | 3 / 27 | 0h 22m |
| **6** | **UBS-ATR Active** | 504 | **27** | +59.4% | 2.20 | 85.1% | 0.39× | 5.00% | 7.67 | 6 | +62.8% | 2.18 | **4.49%** | **99%** | 4 / 43 | 0h 28m |
| **7** | **H1 Pivot Scalper** | 301 | 19 | +401.7% | 2.95 | 78.7% | 0.86× | 6.19% | 16.49 | 3 | +464.9% | 2.67 | 7.49% | 91% | 8 / **95** | **0h 01m** |
| **8** | **Triple Pivot Scalper** | 565 | **34** | +1,046.3% | 2.77 | 78.9% | 0.82× | 4.58% | 25.08 | 3 | +1,521.4% | 2.56 | 6.00% | 92% | 21 / **242** | **0h 00m 47s** |
| **9** | **Breakout Matrix** | 702 | 18 | +939.6% | 2.70 | 87.2% | 0.41× | **25.37%** | 3.78 | 7 | +868.5% | 2.46 | **26.36%** | 91% | **0** / 9 | 2h 33m |
| **10** | **Breakout Duo** | 268 | 0 (T7) | +96.3% | **4.95** | **91.8%** | 0.46× | 5.03% | **13.71** | 3 | +90.6% | **4.16** | 5.54% | 84% | **0** / 4 | 3h 31m |
| **11** | **Trend Pullback ATR** | 95 | 5 | +88.9% | 2.35 | 47.4% | **2.63×** | 13.93% | 3.56 | 5 | +57.7% | 2.09 | **26.18%** | 89% | 13 / 14 | **10h 46m** |
| **12** | **Iron Stops** | 116 | 6 | +99.2% | 2.14 | 37.1% | **3.65×** | 10.66% | 6.76 | 10 | +72.8% | 1.88 | 14.48% | 88% | **0** / 2 | **12h 57m** |
| **13** | **Iron Stops v2 *(Phase 7)*** | 84 | 1 | **+42.1%** | **1.70** | **38.1%** | **3.0+×** | **10.94%** | 2.59 | **8** | **+42.2%** | **1.70** | **10.85%** | **100%** | **0** / **0** | **~59h** |
| *Ref* | *Flagship Trio `0 ms` (1.0%)* | 416 | 19 | +140.2% | 3.13 | 88.9% | 0.40× | **5.18%** | 10.68 | 4 | — | — | — | — | **0** | 1h 15m |
| *Ref* | *Flagship Trio Prop `100 ms` (0.35%)* | 465 | 13 | **+43.0%** | **4.67** | **91.0%** | 0.48× | **2.51%** | **16.71** | 4 | — | — | — | — | 5 | 2h 14m |

*(Ghi chú cột: `R:R thực` = `AvgWin / |AvgLoss|`; `Giữ PF` = `PF_rnd / PF₁₀₀`; `Warns` là cảnh báo modify/remove tạm thời khi giá giật mạnh trong độ trễ mạng — toàn bộ 29/29 run đều có `CritErrors = 0`.)*

### 15.3 Phân nhóm toàn bộ 13 chiến lược theo bản chất vận hành & Đánh giá cuối cùng

Từ dữ liệu đo thực tế (`Avg Hold`, `WR%`, `R:R thực`, `EqDD%`, độ bền đa năm 2021–2026 và độ nhạy trễ mạng), 13 chiến lược chia thành **5 nhóm rõ rệt**:

1. **Nhóm 1 — Core Flagship Toàn Thời Tiết (High-WR Intraday chuẩn, `Avg Hold 28p – 3h42`, WR `84.5–91.8%`, EqDD `2.7–6.0%`, 6/6 năm dương Stress 2.0×):**
   - Gồm: **`Flagship Trio` (0)**, **`ComboSafe Clean` (1)**, **`HiWR v2` (2)**, **`Reaper Safe` (3)**, **`Titan H1 Breakout` (4)**.
   - **Đặc trưng:** Không scalping quá ngắn, SL/TP theo `%` giá (tự co giãn khi Vàng ở $1,800 hay $5,000), khóa hòa vốn nhanh, ít lỗi dưới độ trễ (`0–10` warns ở `100 ms`).
   - **Đánh giá:** **`Flagship Trio` (0) là MVP toàn diện #1** — giữ vững mặc định (`InpStrategy = 0`) vì khắc phục lỗ hổng tháng 7 của `ComboSafe Clean` (`min 19 lệnh/tháng`), giữ `EqDD 6.00%` / `RF 10.53` / `LR 0.99` ở `100 ms`, vượt **6/6 năm dương** ở Stress 2.0×, và bản Prop `0.35%` đạt **+43.0% / EqDD 2.51% / RF 16.71**.

2. **Nhóm 2 — Biến Động Thích Nghi / ATR-Adaptive Breakout (`Avg Hold 22–28p`, WR `85–87%`, chịu trễ ~100%):**
   - Gồm: **`UBS-ATR Strict` (5)**, **`UBS-ATR Active` (6)**.
   - **Đặc trưng:** Chuẩn hóa toàn bộ SL/TP/Trail theo `ATR14 D1`, gần như không tụt PF dưới `Random delay` (`99–101%`).
   - **Đánh giá:** `UBS-ATR Strict` mượt hơn (`LR 0.99`, dương 6/6 năm Base) nhưng nghỉ tháng 10; `UBS-ATR Active` ra lệnh đều nhất nhóm non-scalp (`min 27/tháng`) nhưng yếu hơn ở năm biến động thấp `2023`.

3. **Nhóm 3 — Multi-Channel Breakout Cổ Điển (Lệnh chuẩn `Avg Hold 2h33 – 3h31`, WR `87–92%`, không cap 3.0R):**
   - Gồm: **`Breakout Duo` (10)**, **`Breakout Matrix` (9)**.
   - **Đặc trưng:** Giữ lệnh vài giờ, `0` lỗi ở `100 ms`, `Breakout Duo` có PF cao nhất bảng (`4.95` / `4.16`) nhưng trống tháng 7 và còn kênh `F90H4` âm trên 6 năm; `Breakout Matrix` bùng nổ lãi kép **+939.6%** nhờ 7 kênh xếp tầng không cap nhưng **EqDD tới `25.37%–26.36%`** (chỉ dành cho tài khoản cá nhân chấp nhận DD lớn).

4. **Nhóm 4 — High-R:R Swing & Trend (`Avg Hold 10h45 – 59h`, WR `37–47%`, R:R thực `2.63× – 4.63×`):**
   - Gồm: **`Iron Stops v2` (13)**, **`Iron Stops` (12)**, **`Trend Pullback ATR` (11)**.
   - **Đặc trưng:** Giữ lệnh dài nửa ngày đến vài ngày, thắng lớn gấp 2.6–4.6 lần thua, tương quan rất thấp với nhóm High-WR.
   - **Đánh giá:** **`Iron Stops v2` (13)** vượt trội tuyệt đối trên **6 năm Exness (2021–2026)** (`+189.6R` vs `+85.2R`, PF `1.63 / 1.48 @ 2×`, MaxDD `18.5R` vs `61.8R`, Calmar `1.71` vs `0.23`, `2023: +28.8R` vs `-34.6R`), giữ **`100%` PF** dưới `Random delay` trên MT5 (`1.70 → 1.70`, `0/0` warns, Long `39.1%` / Short `37.7%`, `MaxCL 8`), không dùng in-sample `ProbMult` (xem §15.6). `Iron Stops` (12) có lợi nhuận 2026 lớn hơn (`+99.2%`) nhờ `ProbMult 0.5/1/2×` nhưng yếu trên giai đoạn 2021–2024 (xem §15.6). `Trend Pullback ATR` (11) có EqDD nhảy lên `26.18%` dưới `Random delay`.

5. **Nhóm 5 — Ultra-Fast Scalping / High-Vol Regime (`Avg Hold 47 giây – 1 phút 12 giây`, WR ~79%, R:R ~0.85×):**
   - Gồm: **`Triple Pivot Scalper` (8)**, **`H1 Pivot Scalper` (7)**.
   - **Đặc trưng:** Bùng nổ lợi nhuận phi mã trong năm sóng lớn 2026 (`+1,046%` và `+402%` ở `100 ms`) nhờ SL/trail siêu sát, nhưng phát sinh tới **`95–242` cảnh báo modify** dưới `Random delay` và phụ thuộc nặng vào chế độ biến động lớn (trên Exness real ticks 2021–2024H1 `H1 Pivot Scalper` chỉ đạt PF `0.92–0.94`).
   - **Đánh giá:** **KHÔNG dùng làm mặc định toàn thời tiết**; chỉ phù hợp chạy phụ bằng vốn rủi ro nhỏ trên VPS ping `< 5 ms` / tài khoản ECN spread siêu mỏng khi Vàng đang trong chu kỳ sóng mạnh.

**Gợi ý chọn nhanh theo hồ sơ người dùng:**
- **Tài khoản chính chạy bền nhiều năm ($1k–$100k):** `Flagship Trio` (enum `0`, `FlagshipTrio_Risk.set`).
- **Thi & giữ quỹ Prop Firm:** `Flagship Trio` (enum `0`, `FlagshipTrio_Prop.set` — `EqDD 2.51%`, `PF 4.67`, `RF 16.71`).
- **Tâm lý siêu nhẹ / chuỗi lỗ tối thiểu (`MaxCL ≤ 2`):** `HiWR v2` (enum `2`) hoặc `Titan H1 Breakout` (enum `4`, `EqDD 2.68%`).
- **Đa dạng hóa danh mục (chạy chart thứ 2 khác `InpMagic`):** Ghép `Flagship Trio` (`0`) + `Iron Stops` (`12`, High-R:R `3.65×`, `Avg Hold 13h`).
- **Săn lợi nhuận cao / chấp nhận rủi ro regime & DD:** `Breakout Matrix` (`9`, DD ~25%) hoặc `H1 Pivot Scalper` / `Triple Pivot Scalper` (`7`/`8`, cần VPS ping thấp).

### 15.4 Bộ 16 Preset UTF-16LE sạch trong `presets/`
- **Flagship Trio:** `QuantumNeon_FlagshipTrio_Risk.set` (`1.0%`, Cap `3.0R`), `QuantumNeon_FlagshipTrio_Prop.set` (`0.35%`, Daily `2.5%`, MaxDD `5.0%`, Cap `2.5R`), `QuantumNeon_FlagshipTrio_Fixed.set` (`0.01` lot).
- **Standalone Flagship:** `ComboSafe`, `HiWRv2`, `ReaperSafe`, `TitanH1`, `UBS_Strict`, `UBS_Active` (`_Risk.set`).
- **Legacy & High-RR:** `H1PivotScalper`, `TriplePivot`, `BreakoutMatrix`, `BreakoutDuo`, `TrendPullback`, `IronStops`, **`IronStopsV2`** (`_Risk.set`, enum `7..13`).

### 15.5 Hướng dẫn chạy Live nhanh (Exness / Vantage / Prop Firm)
1. **Tài khoản khuyến nghị:** Hedging, XAUUSD / XAUUSD+ / XAUUSDm, gắn lên 1 chart **M15** (chạy `Flagship Trio` mặc định hoặc nạp preset tương ứng).
2. **Vantage / IC Markets (UTC+2/+3 US DST):** Để mặc định `InpTesterGmt = 0`; trên Live EA tự nhận diện offset từ đồng hồ terminal. Bật `InpNewsFilter = true`.
3. **Exness (UTC+0 No DST):** Trên Live EA **tự nhận diện `UTC+0`**, không cần chỉnh; khi chạy Strategy Tester trên MT5 Exness, đổi `InpTesterGmt = 1 (Exness UTC+0)`.
4. **Prop Firm ($10k–$100k):** Nạp `QuantumNeon_FlagshipTrio_Prop.set` (`Risk 0.35%`, `DailyLoss 2.5%`, `MaxDD 5.0%`, `Cap 2.5R`, `NewsFilter = true`); lưu ý trên tài khoản `$10k` ở mức `0.35%` một số lệnh SL rộng sẽ chạm min-lot `0.01` (vốn tối ưu nhất cho preset Prop `0.35%` là `≥ $25k–$50k`; với `$10k` cá nhân dùng `FlagshipTrio_Risk.set` đạt `0.0%` min-lot).

### 15.6 Phase 7 — Kiểm toán sâu 6 năm `Iron Stops` & Nâng cấp `Iron Stops v2` (Enum `13`, Magic `base+76`)
Toàn bộ báo cáo, script và 7 biểu đồ PNG nằm trong `research/lab/phase7/` (`PHASE7_LOG.md`, `results/`, `charts/`).
- **Phát hiện kiểm toán `Iron Stops v1` (`IronEngine.mqh`, 2021–2026 Exness Real Ticks, 286M ticks):**
  1. **Sửa lỗi production nghiêm trọng cho sàn 3-digit:** `IRON_SPREAD_MAX = 80` points cũ bằng `$0.08` trên sàn 3-digit Exness (chặn **100%** lệnh = `0` lệnh/6 năm), trong khi trên Vantage 2-digit là `$0.80`. Đã thay bằng ngưỡng tương đối không phụ thuộc digits/symbol `IRON_SPREAD_MAX_PCT = 0.0005` (`0.05%` giá ask) cho cả v1 & v2.
  2. **Giải mã `ProbMult` & Placebo 100 lịch giờ ngẫu nhiên:** `QN_IronProbMult` (`0.5/1/2×`) từng được fit trên toàn bộ 2019–2026 (§9.8); khi tháo bỏ (`Flat 1.0x`), v1 chỉ đạt `PF 1.19` (`1.09` Stress 2×), `MaxDD 61.8R`, `2023 = -34.6R`, `Bootstrap 95% CI [-0.015, +0.264]` (chứa 0). Lịch giờ hash (`+85.2R`) rơi vào phân vị `94/100` của 100 lịch giờ ngẫu nhiên (trung bình chỉ `+17.7R`, IS `-25.0R`), còn `Aged Exit` chỉ kích hoạt 6 lần/6 năm (tác động `-2.14R`).
  3. **Bản chất điểm yếu 2023 & chiều Long 2026:** `span` (trung bình 8 nến M30 = 4h) bị méo theo mùa vụ biến động trong ngày (quá hẹp trước mở NY → quét SL), còn `H4 EMA50/200` quá trễ khi đảo chiều đỉnh 02–03/2026.
- **Nâng cấp `Iron Stops v2` (Enum `13`, Magic `base+76`, Preset `QuantumNeon_IronStopsV2_Risk.set`):**
  - Luật siêu tinh gọn, **0 bộ lọc regime phụ, 0 `ProbMult` in-sample, 0 late trail, 0 aged exit**: vào 1 lần/ngày tại **London Close `16:00 UTC`** (qua `QN_SuToUtc` tự chuẩn hóa DST), hướng M15 `MACD+SAR` 3-pass gốc + đồng thuận **Dual-TF Trend (`H4 EMA20/50 == D1 EMA20/50`)**, SL bất biến theo phiên **`2.0 × ATR14(H1)`**, **`TP = 4.0R`**, **`BE = +2.0R`** (M5-bar-close).
  - **Kết quả Python 6 năm (2021–2026, Unweighted 1.0x, IS 2021–2024 → OOS 2025–2026):** `n=483`, **PF `1.63`** (**Stress 2.0× PF `1.48`**, `+154.7R`), **Net `+189.6R` (`+31.6R/năm`)**, **MaxDD `18.5R`** (giảm `-70%` so với v1 `61.8R`), **Calmar `1.71`** (gấp `7.4×` v1), **Stitched WFO PF `1.74` / Calmar `2.54`**, **`20/24` quý dương (`83%`)**, **`2023 = +28.8R`** (sửa dứt điểm lỗ `-34.6R` của v1), `IS +90.8R (PF 1.47)` / `OOS +98.8R (PF 1.93)`, `Lookahead TRUNC/CORR = PASS`, **Hour Plateau `7/7` dương (`14:00..17:00 UTC`)**, **2D Plateau `16/16` (`100%`) dương**, `Bootstrap CI [+0.211, +0.573]`, `MC p = 0.0000`. Ghép `Trio + Iron v2` (cap `4.0R`): `+403.7R (+67.3R/yr)`, `Calmar 3.88` (Stress 2.0× `2.29` vs Trio Solo `1.65`).
  - **Giới hạn trung thực:** Edge đặc thù cho **XAUUSD** (cross-asset không retune: `USDJPY +51R` Base / `-15R` Stress 2×, `XAGUSD +10.5R`, `USTEC/BTCUSD` âm); tần suất ~7 lệnh/tháng (Swing giữ lệnh trung bình ~2.5 ngày).
  - **Đối chiếu 1-1 MT5 Strategy Tester CLI (`XAUUSD+`, `M15`, `Model=4` 175M ticks, `$10,000`, Risk `1.0%`, `2026`):**
    - `Iron v1 (12)`: `100 ms` `+$9,923 (+99.2%)`, PF `2.14`, Long `23.5%` / Short `42.7%`, EqDD `10.66%`, MaxCL `10` | `Random`: `+$7,279 (+72.8%)`, PF `1.88`, EqDD `14.48%`, MaxCL `12`, `2` warns.
    - **`Iron v2 (13)`**: `100 ms` **`+$4,211 (+42.1%)`**, **PF `1.70`**, **Long `39.1%` / Short `37.7%`** (hết lệch chiều!), **EqDD `10.94%`**, **MaxCL `8`**, **`0/0` lỗi** | **`Random`**: **`+$4,221 (+42.2%)`**, **PF `1.70` (`100%` retention!)**, **EqDD `10.85%`**, **MaxCL `8`**, **`0/0` lỗi**.

---

## 16. Phase 8 & Quantum Neon v1.20 — Chẩn đoán Stagnation, `Iron Stops v3` & Danh Mục Đa Thị Trường (Multi-Asset Prop Portfolio)

Toàn bộ dữ liệu 15 thị trường (2.23 tỷ real ticks Exness 2021–2026), script kiểm định và 5 biểu đồ PNG độ phân giải cao nằm tại `research/lab/phase8/` (`PHASE8_LOG.md`, `results/`, `charts/`).

### 16.1 Nâng cấp `Iron Stops v3` (Enum `14`, Magic `base+77`)
- **Chẩn đoán `Iron v2` (`Enum 13`):** Trên 6 năm 2021–2026 có `MaxStag 293 ngày`, `23/72` tháng 0 thắng, `2026 Jul–Oct = -4.5R` do cái bẫy "tất tay `TP = 4.0R`": `153/357` (`42.9%`) lệnh không chạm TP từng đạt lãi `>= +1.0R` và `77` lệnh (`21.6%`) đạt `>= +2.0R` rồi quay đầu về hòa vốn/SL.
- **Giải pháp cấu trúc (`Iron Stops v3`):** Giữ nguyên tín hiệu vào lệnh sạch của `Iron v2` (`16:00 UTC`, `Dual H4/D1 EMA20/50`, `SL = 2.0×ATR_H1`, `TP = 4.0R`), nâng cấp thoát lệnh 1 lệnh duy nhất bằng `QN_SuTrailTick`: **`BE @ +1.5R`**, kích hoạt **trail `1.2R` & khóa sàn `>= +1.0R` từ `+2.5R`** (vẫn giữ broker `TP = 4.0R`).
- **Kết quả Python 6 năm (2021–2026):** `n=486`, **Base 1.0×:** `PF 1.65`, `Net +172.7R`, **`MaxDD 14.7R` (`-21%`)**, **`Calmar 1.96`** (vs `1.71`), **`MaxStag 187d` (`-36%`)**, **`MaxCLM 2` (`-50%`)**, **`PosM 62.5%`** (vs `50.0%`), **`2026 Jul–Oct = +2.2R`** (đảo từ `-4.5R`) | **Stress 2.0×:** **`6/6` năm dương** (`PF 1.50`, `Net +141.7R`, `Calmar 1.51`) | `Lookahead TRUNC/CORR = PASS`, `2D Plateau 16/16 (100%)`, `Bootstrap CI [+0.201, +0.515]`.

### 16.2 Động cơ Đa Thị Trường (`MultiAssetEngine.mqh`, Enums `15..17`, Magic `+81..+83`)
- **Phát hiện cốt lõi:** Biên độ ngày `ATR%` chênh lệch `10×` giữa các lớp tài sản (`FX 0.47–0.80%`, `Indices 1.03–1.61%`, `Metals 1.26–2.26%`, `Crypto 4.24–5.31%`). FX intraday đều gãy ở Stress 2.0×; **2 họ chiến lược non-XAU vượt toàn bộ kiểm định khoa học** với tương quan ngày gần như bằng `0` (`-0.016 .. +0.026`) so với `XAU Flagship Trio`:
  1. **Enum `15` — `US Index D1 RSI(2) MR` (`USTEC`, `US500`, `US30`):** Long-only `D1 Close > EMA200 & Wilder RSI(2) <= 10`, `SL = 2.0×ATR_D1`, `TP = 1.5R`, NO BE, tối đa 5 ngày. Giữ **`95–98%` PF ở Stress 2.0×** (`USTEC 1.70`, `US500 1.76`, `US30 1.54`; Basket `PF 1.62`, `CI95 [+0.041, +0.231]`, `16/16` Plateau mỗi mã, `TRUNC/CORR PASS`).
  2. **Enum `16` — `Crypto H4 Donchian(40) CTA` (`BTCUSD`):** 24/7 H4 Donchian(40), `SL = 2.5×ATR_H4`, **NO TP cap**, `BE +1.0R`, Chandelier `2.5×ATR_H4`, CD `24h`. **`6/6` năm dương ngay cả ở Stress 2.0×** (`1x PF 1.24 +28.3R`, `2x PF 1.19 +23.5R`, `16/16` Plateau, `TRUNC/CORR PASS`, đã tính đủ swap 18.25%/năm + Wed 3×).
  3. **Enum `17` — `Global D1 Donchian(20) CTA` (`USTEC`, `BTCUSD`):** D1 Donchian(20), `SL = 2.0×ATR_D1`, **NO TP cap**, `BE +1.0R`, Chandelier `2.5×ATR_D1`, CD `48h`. Giữ **`99%` PF ở Stress 2.0×** (`USTEC 1.47`, `BTCUSD 1.33`, `TRUNC/CORR PASS`).

### 16.3 Danh mục Đa Thị Trường Đồng Bộ (`P4_Prop_Core_Cap6`) & Chia Risk theo Monte Carlo 10.000 lượt
- Ghép đồng bộ (`InpGlobalRiskCap = true`, `InpPortfolioRiskCap = 6.0R`, chung `InpMagic = 909`):
  - **Net 6 năm:** **`+467.3R` (`+77.9R/năm`)** — gấp **`2.05×`** `XAU Trio Solo` (`+227.4R`).
  - **Calmar Ratio:** **`4.63`** (Base) / **`2.64`** (Stress 2.0×, vượt `+60%` so với Trio Solo `1.65`).
  - **Stagnation & Độ đều:** `MaxStag` giảm từ **`187d → 106d` (`-43%`)**, `PosM` tăng **`69.4% → 75.0%`** (`11/12` tháng dương năm 2024, `11/12` năm 2025, `10/12` năm 2026), `Roll60 = 86.3%`, **`ZeroWinM = 0/72`**.
- **Hướng dẫn mở chart & chia Risk % (`presets/QuantumNeon_MultiProp_1..6`):**
  - Mở **6 chart M15** (cùng `InpMagic = 909`, `InpGlobalRiskCap = true`, `InpPortfolioRiskCap = 6.0`): `1) XAUUSD` (`Flagship Trio`, enum `0`), `2) XAUUSD` (`Iron Stops v3`, enum `14`, `AllowOverlap=true`), `3) USTEC/NAS100` (`Idx MR`, enum `15`), `4) US500/SP500` (`Idx MR`, enum `15`), `5) BTCUSD` (`H4 Donchian CTA`, enum `16`), `6) USTEC/NAS100` (`D1 Donchian CTA`, enum `17`).
  - **Prop Firm (giới hạn 10% DD, MC p99 = 48.0R):** đặt **`0.21% / lệnh`** (mặc định trong 6 preset `MultiProp_1..6`, kèm `DailyLoss 3.0%`, `MaxDD 8.0%`).
  - **Tài khoản cá nhân ($10k+, mục tiêu ~25% MaxDD):** đặt **`0.50% / lệnh`**.
  - **Tài khoản nhỏ ($1k–$3k):** ưu tiên chạy **1–2 chart** (`XAUUSD Flagship Trio` 0.5–1.0% + tùy chọn `BTCUSD H4 Donchian CTA` 0.5%) để tránh min-lot 0.01 trên chỉ số/D1.

### 16.4 Đối chiếu MT5 Strategy Tester CLI (`Quantum Neon v1.20.ex5`, `Model=4` Real Ticks, `2026`, `$10,000`, Risk `1.0%`)

| Symbol | Strategy (Enum) | Delay | Real Ticks (Qual) | Trades | Net Profit (%) | PF | WR% | EqDD% | MaxCL | Crit / Warn |
|---|---|---|---|---|---|---|---|---|---|---|
| `XAUUSD+` | `Flagship Trio` (`0`) | `100 ms` | 175.0M (98%) | 472 | **+$16,697 (+167.0%)** | **3.36** | 90.25% | **6.00%** | 4 | `0 / 10` |
| `XAUUSD+` | `Flagship Trio` (`0`) | `Random` | 175.0M (98%) | 524 | **+$17,825 (+178.3%)** | **2.60** | 85.88% | 9.44% | 8 | `0 / 24` |
| `XAUUSD+` | `UBS-ATR Active` (`6`) | `100 ms` | 175.0M (98%) | 504 | **+$5,942 (+59.4%)** | **2.20** | 85.12% | **5.00%** | 6 | `0 / 4` |
| `XAUUSD+` | `Iron Stops v2` (`13`) | `100 ms` | 175.0M (98%) | 84 | +$4,211 (+42.1%) | 1.70 | 38.10% | 10.94% | 8 | `0 / 0` |
| `XAUUSD+` | **`Iron Stops v3` (`14`)** | `100 ms` | 175.0M (98%) | 84 | **+$2,432 (+24.3%)** | **1.51** | 39.29% | **7.95%** | 10 | `0 / 0` |
| `XAUUSD+` | **`Iron Stops v3` (`14`)** | `Random` | 175.0M (98%) | 85 | **+$2,168 (+21.7%)** | **1.45** | 37.65% | **8.11%** | 10 | `0 / 0` |
| `BTCUSD` | **`Crypto H4 CTA` (`16`)** | `100 ms` | 80.3M (100%) | 45 | **+$528 (+5.28%)** | **1.25** | 48.89% | 8.37% | **4** | `0 / 0` |
| `BTCUSD` | **`Crypto H4 CTA` (`16`)** | `Random` | 80.3M (100%) | 45 | **+$515 (+5.15%)** | **1.24** | 48.89% | 8.41% | **4** | `0 / 0` |
| `BTCUSD` | **`Global D1 CTA` (`17`)** | `100 ms` | 80.3M (100%) | 13 | **+$834 (+8.34%)** | **2.66** | 53.85% | **3.83%** | **3** | `0 / 0` |
| `NAS100` | `US Index D1 MR` (`15`) | `100 ms` | 74.8M (98%) | 12 | -$19 (-0.19%)* | 0.95 | 41.67% | 2.35% | 4 | `0 / 0` |
| `NAS100` | `Global D1 CTA` (`16`) | `100 ms` | 74.8M (98%) | 11 | -$343 (-3.43%)* | 0.58 | 36.36% | 6.82% | — | `0 / 0` |

*(\*Khớp bản chất năm 2026 phẳng/nhiễu của chỉ số Mỹ trên Python: `USTEC MR` `+1R` năm 2026 / `+8.2R` 6 năm; `USTEC D1 CTA` `-0R` năm 2026 / `+11.8R` 6 năm; giá trị chính là đa dạng hóa 0 tương quan trong giai đoạn 2021–2025 và các quý Vàng đi ngang.)*

### 16.5 Super Combo `Flagship Penta` (Enum `1`, All-5 Max Profit) & Dọn gọn `Iron Stops` (Enum `13`)
- **Kiểm toán trùng kênh `CoreEngine.mqh`:** `HW_1500` trùng tới **`96.5%`** (`361/374`) với `ComboSafe Clean` (13 lệnh duy nhất còn lại lỗ `-4.0R` Base / `-4.5R` Stress 2× → **đã loại bỏ**). `HW_500` chỉ trùng `48.7%`, mang lại `409` lệnh riêng biệt (`+19.5R`, PF `1.35` Base / `+10.6R`, PF `1.18`, `5/6` năm dương Stress 2×) → được tích hợp vào `BL_SetupSuperCore()` tại `magic +13` với `dedupPrice = true`, `allowSmoothHalve = false`, `allowDeOverlap = false` (chống trùng giá 100%).
- **Vì sao `Flagship Penta` dùng `UBS-ATR Strict` (thay vì `Active`):** Trong tổ hợp 5 động cơ, `SuperCore + Reaper + Titan` đã tự duy trì `>= 33 lệnh/tháng` suốt 72/72 tháng (0 drought), nên `UBS-ATR Strict` chỉ kích hoạt ở chế độ biến động cao (`ATR_D1 >= med250`) giúp thắng áp đảo `Active` ở cả **Base 1.0×** (`+639.0R (+106.5R/yr)`, PF `1.91`, Calmar `3.83`, `12/12` tháng 2026 xanh, `Dec26 +5.0R` vs `+617.5R`, PF `1.76`, `Dec26 +3.7R`) lẫn **Stress 2.0×** (`+463.9R`, PF `1.61`, DD `34.9R`, Calmar `2.22`, **6/6 năm dương ở mọi mức Cap `3/5/8/0`** vs Active `+416.6R`, PF `1.47`, DD `39.9R`).
- **Dọn gọn `Iron Stops`:** Xóa bỏ 2 enum cũ `Iron v1/v2` + helper dead-code (`QN_SuProbMult`, `QN_SuAtrSma`...) và giữ duy nhất **Phase 8 v3** dưới tên **`Iron Stops (Swing High-RR)`** (Enum `13`, `magic +77`).
- **Đối chiếu MT5 Strategy Tester CLI (`Quantum Neon v1.20.ex5`, `XAUUSD+`, `M15`, `Model=4` 175M ticks, `2026`, `$10,000`, Risk `1.0%`):**

| Strategy (Enum) | Cap | Delay | Trades (Min/Mo) | Net Profit (%) | PF | WR% | EqDD% | RF | LR | MaxCL | Dec 2026 ($) | Crit / Warn / MarginCap |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| `Flagship Trio` (`0`) | `3.0R` | `100 ms` | 472 (19) | +$16,697 (+167.0%) | 3.36 | 90.25% | 6.00% | 10.53 | 0.99 | 4 | -$219 | `0 / 10 / 0` |
| `Flagship Trio` (`0`) | `3.0R` | `Random` | 522 (19) | +$18,511 (+185.1%) | 2.64 | 86.78% | 8.46% | 8.45 | 0.98 | 8 | -$139 | `0 / 17 / 0` |
| `Flagship Penta` (`1`) | `3.0R` | `100 ms` | 758 (38) | +$25,406 (+254.1%) | 2.68 | 88.26% | 8.81% | 9.64 | 0.99 | 7 | **+$363** | `0 / 10 / 0` |
| `Flagship Penta` (`1`) | `3.0R` | `Random` | 851 (39) | +$32,448 (+324.5%) | 2.28 | 83.55% | 9.96% | 9.84 | 0.99 | 9 | **+$1,478** | `0 / 46 / 0` |
| `Flagship Penta` (`1`) | `6.0R` | `100 ms` | 925 (33) | +$42,125 (+421.3%) | **2.77** | **88.54%** | **9.06%** | 8.11 | 0.98 | **5** | -$400 | `0 / 3 / 0` |
| `Flagship Penta` (`1`) | `6.0R` | `Random` | 930 (33) | +$34,845 (+348.5%) | 2.19 | 84.09% | 9.08% | 7.78 | 0.99 | 9 | -$646 | `0 / 47 / 0` |
| **`Flagship Penta` (`1`)** | **`OFF`** | **`100 ms`** | **948 (35)** | **+$45,242 (+452.4%)** | **2.72** | **88.19%** | **9.60%** | **7.71** | **0.97** | **5** | -$705 | **`0 / 3 / 0`** |
| **`Flagship Penta` (`1`)** | **`OFF`** | **`Random`** | **947 (35)** | **+$39,339 (+393.4%)** | **2.29** | **85.43%** | **9.41%** | **7.68** | **0.98** | **7** | -$92 | **`0 / 44 / 0`** |
| `Iron Stops` (`13`) | `OFF` | `100 ms` | 84 (1) | +$2,432 (+24.3%) | 1.51 | 39.29% | 7.95% | 2.27 | 0.92 | 10 | -$593 | **`0 / 0 / 0`** |

- **Presets đóng gói (`v1.20` lịch sử):** ở `v1.21`, thư mục `presets/` được tinh gọn xuống còn đúng **2 preset production duy nhất** (`QuantumNeon_Personal_MaxProfit.set` và `QuantumNeon_Prop_FTMO.set`, xem **§17**). Biểu đồ so sánh Super Combo: `research/lab/phase8/charts/p8_super_combo_compare.png`.

---

## 17. Quantum Neon v1.21 — Release Production, FTMO CE(S)T Guard & Bộ 2 Preset Chuẩn Thương Mại

### 17.1 Thay đổi cốt lõi của `v1.21`
- **Chuẩn hóa mặc định tối đa lợi nhuận:** Đưa **`Flagship Penta (All-5 Max Profit)`** lên **Enum `0` mặc định** (`Flagship Trio` xuống Enum `1`, giữ nguyên các enum `2..16`), đặt `InpPortfolioRiskCap = 0.0` (OFF), `InpRiskPercent = 1.0`, `InpAllowOverlap = true`, `InpNewsFilter = true` (`±30` phút High Impact), `QN_VER = "v1.21"`, nâng cấp `build.py` luôn biên dịch bản `.mq5` mới nhất (`mq5s[-1]`).
- **Gia cố FTMO Daily Loss Guard (`StratUtil.mqh` + `Quantum Neon v1.21.mq5`):**
  - Kiểm toán xác nhận `QN_GuardUpdate()` đã theo dõi `ACCOUNT_EQUITY` (gồm cả floating PnL, swap, commission) trên **mỗi tick** và tự động gọi `QN_FlattenAll("guard")` (hủy toàn bộ pending + đóng toàn bộ vị thế đang mở) ngay khi chạm ngưỡng.
  - **Vá 2 điểm quan trọng cho chuẩn FTMO thực tế:**
    1. **Mốc reset `00:00 CE(S)T` (Prague):** Bổ sung `QN_SuIsEuDST()` + `QN_SuCestDayKey()` (EU DST: Chủ nhật cuối tháng 3 `01:00 UTC` → Chủ nhật cuối tháng 10 `01:00 UTC`), thay thế mốc nửa đêm giờ server broker trong cả `QN_GuardLoad()` và `QN_GuardUpdate()` (đã kiểm chứng 0 sai lệch trên toàn bộ giai đoạn 2019–2030).
    2. **Nền tính lỗ ngày an toàn qua đêm (`MathMax(Balance, Equity)`):** Khi sang ngày CE(S)T mới, đặt `g_dayStartEq = MathMax(ACCOUNT_BALANCE, ACCOUNT_EQUITY)` — bảo vệ chặt luật FTMO (tính lỗ ngày từ `Balance` nửa đêm ngay cả khi lệnh qua đêm đang âm thả nổi, đồng thời vẫn bảo vệ lãi thả nổi).
    3. **Telemetry tick-exact trong Strategy Tester:** In `QN_TESTER_GUARD worstDailyEqDD=... maxPeakEqDD=... dayLockHits=... stopped=...` tại `OnDeinit()` để đo chính xác 100% Max Single-Day Equity Loss (tính trên từng tick thực) mà báo cáo HTML mặc định của MT5 không hiển thị.
- **Chuẩn hóa workspace nghiên cứu:** Đổi tên `research/lab/` → `research/lab/`, cập nhật `.gitignore` bỏ qua `research/lab/data/` và `research/lab/**/*.pkl`.

### 17.2 Chứng minh Monte Carlo 10.000 lượt cho Preset FTMO (`research/lab/phase8/results/p8_ftmo_mc_sizing.txt`)
So sánh trực diện `Flagship Trio` vs `Flagship Penta` trên 6 năm Real Ticks Exness (`2021–2026`, ngày lịch `Europe/Prague CE(S)T`, thứ tự lỗ trong ngày bảo thủ nhất — toàn bộ lệnh lỗ xảy ra trước lệnh lãi, `DailyLoss = 3.5%`, `MaxDD = 7.5%`):

| Cấu hình (`Strategy / Cap / Risk`) | Chi phí | Raw Daily ≥5% | Raw Total ≥10% | MC DD p95 | MC DD p99 | Worst Day p99 | P1 Pass (+10%) | P1+P2 Pass | Median P1 / P2 | Median 1 Năm |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `Trio / 2.5R / 0.35%` | Base 1.0× | 0.00% | 0.00% | 4.62% | 6.14% | 1.47% | 76.9% | 73.4% | 149d / 82d | +13.8% |
| `Trio / 3.0R / 0.35%` | Base 1.0× | 0.00% | 0.01% | 5.30% | 7.05% | 2.15% | 88.6% | 86.8% | 124d / 65d | +17.6% |
| **`Penta / 3.0R / 0.30%` *(CHỌN)*** | **Base 1.0×** | **0.00%** | **0.00%** | **5.25%** | **6.77%** | **1.85%** | **97.5%** | **97.2%** | **101d / 50d** | **+23.4%** |
| `Trio / 2.5R / 0.35%` | Stress 2.0× | 0.00% | 0.03% | 5.55% | 7.44% | 1.57% | 57.4% | 50.2% | 164d / 95d | +10.1% |
| `Trio / 3.0R / 0.35%` | Stress 2.0× | 0.00% | 0.10% | 6.31% | 8.44% | 1.81% | 74.7% | 69.7% | 140d / 76d | +13.5% |
| **`Penta / 3.0R / 0.30%` *(CHỌN)*** | **Stress 2.0×** | **0.00%** | **0.12%** | **6.63%** | **8.75%** | **1.90%** | **87.1%** | **84.8%** | **126d / 64d** | **+16.8%** |

→ **`Flagship Penta (Enum 0)` + `Risk 0.30%` + `Cap 3.0R`** thắng áp đảo `Flagship Trio` trên mọi thước đo FTMO (`P1+P2 Pass 97.2%` Base / `84.8%` Stress 2×), đồng thời giữ `Raw Daily ≥5% = 0.00%` (0/10.000 đường chạy) và `DD p99 = 6.77%` (Base) / `8.75%` (Stress 2×) luôn nằm gọn dưới trần `10%` của FTMO.

### 17.3 Đúng 2 Preset Production trong `presets/` (`2/2 PASS` UTF-16LE BOM + CRLF)

| Preset | Mục đích | Thông số cốt lõi | Khuyến nghị vốn & lưu ý thực chiến |
|---|---|---|---|
| **`QuantumNeon_Personal_MaxProfit.set`** | Tài khoản cá nhân — tối đa lợi nhuận | `Flagship Penta (0)`, `Risk 1.0%`, `Cap 0.0R (OFF)`, `AllowOverlap=true`, `News=true (±30m)`, `DailyLoss=0`, `MaxDD=0` | **Tối thiểu `$1,000`** tài khoản Standard/Raw (`+$6,746` năm 2026, `0` MarginCap, `0` CritErrors); vốn nhỏ hơn (`$100–$500`) dùng **tài khoản Cent** (`10,000–50,000` USC). Lưu ý dài hạn 6 năm (MC 10k): **`p95 DD = 37.4%`**, **`p99 DD = 46.6%`** ở mức `1.0%`/lệnh. |
| **`QuantumNeon_Prop_FTMO.set`** | Quỹ FTMO Challenge / Verification / Funded | `Flagship Penta (0)`, `Risk 0.30%`, **`Cap 3.0R`**, **`DailyLoss 3.5%`**, **`MaxDD 7.5%`**, `AllowOverlap=true`, `News=true (±30m)` | Khuyến nghị cho **`$10,000` / `$25,000` / `$50,000` / `$100,000`**. Với giá Vàng `$4,500–$5,000`, **`$25k / $50k / $100k`** đạt **`0.0%` lệnh bị ép min-lot** (`raw_lot < 0.01`); trên **`$10k`**, `~31.8%` lệnh SL rộng bị làm tròn lên `0.01` lot (`90.9%` lệnh đánh ở `0.01`), nhưng kiểm chứng MT5 thực tế vẫn giữ **Max Daily EqDD `1.04%–1.97%`** (<`5%`) và **Max Total EqDD `2.55%–2.87%`** (<`10%`). *Lưu ý tin tức FTMO:* trên tài khoản Funded **Standard** (cấm cả SL/TP chạm trong `±2p` tin đỏ), nên ưu tiên tài khoản **FTMO Swing** hoặc đóng tay vị thế cũ trước tin FOMC/NFP/CPI. |

### 17.4 Kiểm chứng MT5 Strategy Tester CLI (`Quantum Neon v1.21.ex5`, `Model=4` Real Ticks, `XAUUSD+`, `2026.01.02–2026.12.24`, `175,001,096` ticks, `98%` qual)

Chi tiết đầy đủ: `research/lab/phase8/results/v121_mt5_release_verify.txt`.

| Preset | Deposit | Delay | Trades (Min/Mo) | Net Profit (%) | PF | WR% | **Max Single-Day EqDD (CE(S)T)** | **Max Total EqDD** | RF | LR | MaxCL | Dec 2026 | MinLot `0.01` | Crit / Margin / Guard |
|---|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| `Personal_MaxProfit` | `$1,000` | `100 ms` | 948 (35) | **+$6,745.92 (+674.6%)** | **2.91** | 88.19% | `4.72%` (`$333`) | `8.38%` *(peak `16.45%`)* | **9.52** | **0.98** | 5 | -$59.31 | 63.1% | **`0 / 0 / 0`** |
| `Personal_MaxProfit` | `$10,000` | `100 ms` | 948 (35) | **+$45,242.40 (+452.4%)** | **2.72** | 88.19% | `4.94%` (`$2,686`) | `9.60%` *(peak `10.29%`)* | **7.71** | **0.97** | 5 | -$705.02 | **0.0%** | **`0 / 0 / 0`** |
| **`Prop_FTMO`** | **`$10,000`** | **`100 ms`** | **758 (38)** | **+$4,064.62 (+40.65%)** | **3.04** | **88.26%** | **`1.04%` (`$120.48`)** | **`2.55%`** | **15.45** | **0.98** | **7** | **+$29.33** | 90.9% | **`0 / 0 / 0`** |
| **`Prop_FTMO`** | **`$10,000`** | **`Random`** | **854 (39)** | **+$4,496.16 (+44.96%)** | **2.53** | 83.96% | **`1.97%` (`$246.83`)** | **`2.87%`** | **13.32** | **0.96** | **9** | **+$98.19** | 88.9% | **`0 / 0 / 0`** |
| **`Prop_FTMO`** | **`$25,000`** | **`100 ms`** | **758 (38)** | **+$10,990.79 (+43.96%)** | **2.87** | **88.26%** | **`1.41%` (`$481.92`)** | **`2.56%`** | **12.50** | **0.99** | **7** | **+$72.91** | **6.2%** *(0% raw<0.01)* | **`0 / 0 / 0`** |

---

## 18. Quantum Neon v1.22 — Kiểm Toán Pháp Y 4 Vòng, Gia Cố Live Execution & Tối Ưu Low-Latency `OnTick()`

Toàn bộ báo cáo kiểm toán chi tiết (`8 CRITICAL, 9 HIGH, 8 MEDIUM, 4 LOW` ở Vòng 1 + `4 MEDIUM, 3 LOW` ở Vòng 4 Pass 1 → **`0 CRITICAL, 0 HIGH, 0 MEDIUM, 0 LOW`** sau Vòng 4 Pass 2) nằm tại [`research/lab/AUDIT_v122_REPORT.md`](research/lab/AUDIT_v122_REPORT.md).

### 18.1 Những bản vá trọng yếu của `v1.22`
1. **Chống xung đột & quản trị trạng thái Live (`Zero Interference`):**
   - Chuẩn hóa dải Magic `QN_MAGIC_SPAN = 95` (`BL_IsOwnMagic`), thu hẹp `BL_CoreTickProtect` về `+2..+20`, kiểm chứng 0 trùng lặp trên toàn bộ 17 chiến lược (`+0..+83`).
   - Vá lỗi lệch trạng thái Live async delete trong `UbsAtrEngine` (rescan ngay tick sau thay vì mất 5 phút), `CoreEngine` & `ReaperEngine` (không đếm nhầm pending đang hủy in-flight), và lỗi đơn vị `now` (giây) thay vì `nowUs` (micro-giây) trong `ScalpEngine.mqh`.
   - Tính `g_blLotDigits` động (tới 8 chữ số thập phân), bảo vệ cold-start `g_blLotMax == 0` / `riskPct <= 0`, nâng cấp `CoreEngine` retry sang bitmask 2 chiều.
2. **Thực thi chống lỗi sàn & phục hồi sau sự cố VPS (`Bulletproof Execution & Crash Recovery`):**
   - Bổ sung `BL_TradePermissionsOk()` (kiểm tra đủ `TERMINAL_CONNECTED`, `TERMINAL_TRADE_ALLOWED`, `MQL_TRADE_ALLOWED`, `ACCOUNT_TRADE_ALLOWED`, `ACCOUNT_TRADE_EXPERT`), tách `BL_TradeCanManage()` cho phép đóng lệnh/SL-TP ngay cả khi sàn chuyển `SYMBOL_TRADE_MODE_CLOSEONLY`.
   - Bổ sung Circuit Breaker cho `TOO_MANY_REQUESTS` (`10024`: loại khỏi transient retry, exponential backoff `15s→30s→60s`), `CONNECTION` (`5s`), `NO_MONEY` (`30s` entry-only), `TRADE_DISABLED` (`30s` entry-only), Live Request Rate Guard (`45 req/phút`, `1800 req/ngày` cho non-urgent; luôn giữ headroom cho urgent exits; no-op trong Tester), và tự xoay `type_filling` trên cả luồng sync lẫn async khi gặp `INVALID_FILL`.
   - Phục hồi đầy đủ sau restart/crash: `UbsAtrEngine` khôi phục ATR từ `DEAL_SL` và **cấm nới rộng SL đã ở BE+/trail**, `ReaperEngine` & `QN_SuTrailTick` khôi phục MFE từ lịch sử M1/M5, `TitanEngine` khôi phục `g_titLockArmedTk` + chặn re-entry sau `friCut`, `TrendEngine` khôi phục initial SL từ `DEAL_SL`, `MultiAssetEngine` khôi phục cooldown 24h/48h lazy sau reconnect, `DailyVol` backfill M5 gap khi reconnect, `BL_VirtSweepStalePersist` dọn khóa cũ sau ≥15s kết nối.
   - **FTMO Guard & Weekend Close:** Fail-closed đến khi hydrate xong account/clock, gọi `GlobalVariablesFlush()` khi ghi trạng thái khóa/dừng, chạy `QN_GuardUpdate()` + flatten retry cả trong `OnTimer()`, và bổ sung `input bool InpWeekendClose = false` (bật `true` trong `QuantumNeon_Prop_FTMO.set` → **`0` cuối tuần giữ lệnh**, đạt chuẩn cả FTMO Standard lẫn FTMO Swing).
3. **Tối ưu Low-Latency `OnTick()` & UI `0 µs` khi tắt:**
   - Single-Pass Tick Snapshot (`SQnTickSnap` — 1 lần `PositionsTotal()`, 0 lần `OrdersTotal()` trên tick thường, lọc `MAGIC` số nguyên trước `SYMBOL` chuỗi), cache O(1) cho `QN_SuToUtc`, `QN_SuCestDayKey` (15 phút), `QN_BarTimeCached` (M1–H1 exact, H4/D1 60s), static symbol specs & `MQL_TESTER`.
   - Đẩy 100% `BL_NewsRefresh()` sang `OnTimer()`, bổ sung slot-cached Dirty-Flag Diffing cho `SignalFx.mqh`, hash đủ `s.status`/`s.lotInfo` và giải phóng mảng BMP trong `Dash.mqh`.

### 18.2 Benchmark Độ Trễ `OnTick()` (`v1.21` vs `v1.22`, 14,476,500 Real Ticks, Flagship Penta)

| Phiên bản | Chế độ UI | `Avg µs` | `p50 µs` | `p95 µs` | `p99 µs` | `Max µs` | Wall (01/2026) | `OnTimer` `QN_UpdateDash()` |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| `v1.21` | `Dash=OFF / ON` | `0.696 / 0.687` | `1` | `2` | `2` | `90,316` | `28.52s` | — |
| **`v1.22`** | **`Dash=OFF`** | **`0.437` (−37.2%)** | **`0`** | **`1` (−50%)** | `2` | `90,305` | **`24.57s`** | **`0.000 µs`** |
| **`v1.22`** | **`Dash=ON`** | **`0.436` (−36.5%)** | **`0`** | **`1` (−50%)** | `2` | `92,274` | **`25.43s`** | **`0.946 µs`** |

### 18.3 Kiểm Chứng MT5 Strategy Tester CLI (`Quantum Neon v1.22.ex5`, `Model=4` Real Ticks 2026, `0 CritErrors`)

| Kịch bản | Symbol / Delay | Trades | Net Profit (%) | PF | WR% | EqDD% | Daily EqDD | Weekends | ExecWarns (`v1.21→v1.22`) | Wall (`v1.21→v1.22`) |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---|
| `Personal_MaxProfit` `$1k` | `XAUUSD+` `100ms` | 948 | **+$6,745.92 (+674.6%)** *(exact)* | 2.91 | 88.19% | 8.38% | 4.72% | 7 | `3 → 1` | `207s → 170s` |
| `Personal_MaxProfit` `$10k` | `XAUUSD+` `100ms` | 948 | **+$45,242.40 (+452.4%)** *(exact)* | 2.72 | 88.19% | 9.60% | 4.94% | 7 | `3 → 1` | `212s → 169s` |
| `Prop_FTMO` `$10k` (`wk0`) | `XAUUSD+` `100ms` | 759 | **+$4,086.86 (+40.87%)** | 3.05 | 88.14% | 2.55% | 1.04% | 4 | `10 → 1` | `204s → 156s` |
| **`Prop_FTMO` `$10k` (`wk1` ★)** | `XAUUSD+` `100ms` | 737 | **+$3,704.69 (+37.05%)** | 2.96 | 88.47% | **2.55%** | **1.04%** | **0** | **`10 → 0`** | `204s → 151s` |
| **`Prop_FTMO` `$10k` (`wk1` ★)** | `XAUUSD+` `Random` | 827 | **+$4,314.81 (+43.15%)** | **2.56** | 83.68% | **2.66%** | **1.94%** | **0** | **`50 → 9`** | `210s → 155s` |
| **`Prop_FTMO` `$25k` (`wk1` ★)** | `XAUUSD+` `100ms` | 737 | **+$9,772.59 (+39.09%)** | 2.74 | 88.47% | **2.48%** | **1.47%** | **0** | **`10 → 0`** | `205s → 150s` |
| `Flagship Trio` `$10k` | `XAUUSD+` `100ms` | 477 | **+$17,072.07 (+170.7%)** | **3.41** | 90.36% | 6.00% | 3.03% | 4 | **`10 → 0`** | `132s` |
| `Iron Stops` `$10k` | `XAUUSD+` `100ms` | 84 | **+$2,431.65 (+24.32%)** *(exact)* | 1.51 | 39.29% | 7.95% | 2.16% | 14 | **`0 → 0`** | `73s` |
| `BTCUSD H4 CTA` `$10k` | `BTCUSD` `100ms` | 45 | **+$528.26 (+5.28%)** *(exact)* | 1.25 | 48.89% | 8.37% | 1.47% | 19 | **`0 → 0`** | `39s` |

---

## 19. Quantum Neon v1.23 — Phase 9 "Sniper Convex" Suite (Entry Nhiều · SL Ngắn · TP Siêu Dài · Đa Năm)

Báo cáo định lượng 7 trục đầy đủ (kèm 8 biểu đồ PNG đã kiểm tra trực quan) nằm tại [`research/lab/phase9/PHASE9_LOG.md`](research/lab/phase9/PHASE9_LOG.md).

### 19.1 Kiến trúc 5 Sub-Engine Trực Giao (`SniperConvexEngine.mqh`, Magic `+84..+88`)
- **`S1 (+84)` Core750 High-RR Stop:** Quét H4 trên M15 `lb=750`, `SL 0.30%`, `BE @ +0.8R → +0.15R`, `TP 8R`, `2500m` exp, `4h` CD (`6/6` năm dương, `16/16` Plateau, `PASS/PASS` Lookahead, `MC p=0.0000`).
- **`S3 (+85)` G-Host H1 Strict Swing 24/12 Stop:** Pivot H1 nhân quả (`shift=13`), `SL 0.30%`, `BE @ +1.2R → +0.15R`, `TP 10R`, `48h` exp, `2h` CD (`16/16` Plateau, `PASS/PASS`, `MC p=0.0000`).
- **`S4 (+86)` Dual H4+D1 Trend Pullback Reclaim:** M15 EMA20 (`12–20 UTC`), `ATR14 >= ATR50`, `hl=1`, SL cấu trúc `±0.25×ATR15` (cap `0.45%`), **Pure 1:8 TP**, `1h` CD (`16/16` Plateau, `PASS/PASS`, `MC p=0.0000`).
- **`S5 (+87)` Dynamic Range Bar (`0.15×ATR_D1`) Donchian 10 + Dual H4+D1:** Xây Range Bar nhân quả từng tick (`O(1)` 5 phép tính/tick, warmup 1,440 nến M1 khi khởi động/restart), **E3 Ladder (`1.5R→+0.15R`, `3R→+1R`, `6R→+3R`) + Chandelier `3.5×ATR15` Open Runner** (`6/6` năm dương kể cả Stress 2.0×, `16/16` Plateau, `PASS/PASS`, `MC p=0.0000`).
- **`S6 (+88)` Dual H4+D1 10-Bar Breakout → 1-Active-Pending Limit @ EMA20:** Tối đa 1 lệnh Limit chờ (`Keep`, `BL_SendLimit`, `180m` exp), `SL 0.25%`, **Pure 1:8 TP**, `2h` CD (`16/16` Plateau, `PASS/PASS`, `MC p=0.0000`).
- **Tương quan ngày thấp với v1.22:** `SC_Penta` vs `Flagship Trio` `+0.37`, vs `Flagship Penta` `+0.41`, vs `Iron Stops v3` `+0.51`.
- **Kiểm toán độc lập (Read-Only Subagent, 3 vòng):** Đã vá sạch 6 phát hiện ban đầu (`2 HIGH, 1 MED, 3 LOW`) + 1 `MED` (`isStepUpgrade` tách BE/Ladder khỏi Chandelier throttle) → **`0 CRITICAL, 0 HIGH, 0 MEDIUM, 0 LOW` — PASS**.

### 19.2 Benchmark Độ Trễ `OnTick()` (`v1.23`, 46.85M Real Ticks Q1/2026, `XAUUSD+`)
| Mode | Ticks | `Avg µs` | `p50 µs` | `p95 µs` | `p99 µs` |
|---|---:|---:|---:|---:|---:|
| `Flagship Penta (0)` | 46,853,857 | **`0.307 µs`** | `0` | `1` | `1` |
| `Sniper Convex Trio (17)` | 46,858,212 | **`0.199 µs`** | `0` | `1` | `1` |
| `Sniper Convex Penta (18)` | 46,858,114 | **`0.303 µs`** | `0` | `1` | `2` |

### 19.3 Kiểm Chứng MT5 Strategy Tester CLI (`Quantum Neon v1.23.ex5`, `Model=4` Real Ticks `2026.01.02–12.24`, `0 CritErrors`)
| Kịch bản | Symbol / Delay | Trades | WR% | Realized R:R | MaxWin `$` | PF | Net Profit (%) | EqDD% | MaxCL | `0.01` Lot% | Wknd |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `Sniper Trio (17)` `$1k 1.0%` | `XAUUSD+` `100ms` | 235 | 56.6% | `1.42×` | `$151.5` | **1.83** | **+$1,302.12 (+130.2%)** | 13.80% | 8 | 88.9% | 6 |
| `Sniper Trio (17)` `$10k 1.0%` | `XAUUSD+` `0ms` | 235 | 56.6% | `1.31×` | `$1,958.9` | **1.69** | **+$12,013.32 (+120.1%)** | 18.86% | 8 | **0.0%** | 6 |
| `Sniper Trio (17)` `$10k 1.0%` | `XAUUSD+` `100ms` | 235 | 56.6% | `1.32×` | `$2,081.4` | **1.70** | **+$12,278.22 (+122.8%)** | 18.82% | 8 | **0.0%** | 6 |
| `Sniper Trio (17)` `$10k 1.0%` | `XAUUSD+` `Random` | 235 | 56.6% | `1.30×` | `$1,958.9` | **1.68** | **+$11,760.63 (+117.6%)** | 18.96% | 8 | **0.0%** | 6 |
| `Sniper FTMO (17)` `$10k 0.25%` | `XAUUSD+` `100ms` | 235 | 56.6% | `1.30×` | `$257.2` | **1.67** | **+$1,450.01 (+14.5%)** | **4.86%** | 8 | 48.9% | 1 |
| `Sniper FTMO (17)` `$10k 0.25%` | `XAUUSD+` `Random` | 234 | 56.4% | `1.31×` | `$257.2` | **1.68** | **+$1,461.71 (+14.6%)** | **4.84%** | 8 | 49.6% | 1 |
| `Sniper Penta (18)` `$1k 0.5%` | `XAUUSD+` `100ms` | 589 | 32.9% | **`3.57×`** | `$181.6` | **1.74** | **+$4,051.50 (+405.1%)** | 17.34% | 24 | 89.5% | 21 |
| `Sniper Penta (18)` `$10k 0.5%` | `XAUUSD+` `0ms` | 589 | 32.9% | **`3.15×`** | `$1,178.3` | **1.53** | **+$19,747.79 (+197.5%)** | 23.44% | 24 | **0.0%** | 21 |
| `Sniper Penta (18)` `$10k 0.5%` | `XAUUSD+` `100ms` | 589 | 32.9% | **`3.15×`** | `$1,178.3` | **1.54** | **+$19,849.25 (+198.5%)** | 23.47% | 24 | **0.0%** | 21 |
| `Sniper Penta (18)` `$10k 0.5%` | `XAUUSD+` `Random` | 584 | 33.2% | **`3.13×`** | `$1,178.3` | **1.55** | **+$20,175.29 (+201.8%)** | 23.37% | 23 | **0.0%** | 21 |
| `Sniper Penta (18)` `$10k 1.0%` | `XAUUSD+` `100ms` | 589 | 32.9% | **`3.01×`** | **`$6,186.1`** | **1.47** | **+$68,125.10 (+681.3%)** | 42.30% | 24 | **0.0%** | 21 |
| **`Apex Hybrid (19)` `$10k 0.5%`** | `XAUUSD+` `100ms` | **1,130** | **82.0%** | `0.55×` | `$526.0` | **2.46** | **+$14,431.06 (+144.3%)** | **4.19%** | 8 | 11.8% | 11 |
| `Apex Hybrid (19)` `$10k 0.5%` | `XAUUSD+` `Random` | 1,141 | 78.0% | `0.60×` | `$526.0` | **2.07** | **+$12,699.33 (+127.0%)** | **5.75%** | 12 | 11.7% | 8 |
| *Non-Reg* `Flagship Penta (0)` `$10k` | `XAUUSD+` `100ms` | **948** | 88.2% | `0.37×` | `$2,367.2` | **2.72** | **+$45,242.40 (+452.4%)** *(exact)* | 9.60% | 5 | **0.0%** | 7 |
| *Non-Reg* `Iron Stops (13)` `$10k` | `XAUUSD+` `100ms` | **84** | 39.3% | `2.34×` | `$478.4` | **1.51** | **+$2,431.65 (+24.3%)** *(exact)* | 7.95% | 10 | 6.0% | 14 |
| *Multi-Asset* `Sniper Trio (17)` `$10k` | `BTCUSD` `100ms` | **348** | 52.9% | `1.01×` | `$614.0` | **1.13** | **+$1,296.14 (+13.0%)** | 23.53% | 7 | **0.0%** | 2 |
