# Forge EA — Hướng dẫn cài đặt, tham số & Checklist trước khi chạy Live

Forge là Expert Advisor MQL5 đa module cho **XAUUSD (vàng)** trên MetaTrader 5, hiện thực chiến lược **F1 Trend Pullback + ATR Trailing** (bias H1 có độ mạnh + ATR regime → M15 pullback về EMA20 và reclaim → trailing theo ATR từ +0.5R), kèm sẵn các module **AccountGuard (FTMO), RolloverBlackout, NewsBlackout, Telemetry, Dashboard** và các engine phụ (F2 Liquidity Sweep, F3 London ORB, F4 TrendLimit pending-order) đang **tắt mặc định**.

"> **Cập nhật v008 (2026-12-23) — 2 ENGINE SCALP TẦN SUẤT CAO (Hoggy & UBS):** trả lời việc EA quá ít lệnh, đã tách & kiểm chứng 2 engine scalper tốt nhất từ Gold Beaver và đưa vào `InpStrategy`:
> - `SCALP_HOGGY` (enum=5): breakout đỉnh/đáy pivot H1, 10 slot, ~3–4 lệnh/ngày trên real ticks 2026 — M4 full 2026 (risk 0.5%/lệnh, Balanced): **782 lệnh, PF 6.83, WR 84.7%, 12/12 tháng dương**, avgR **+1.22R/lệnh**; multi-year M1 2019–2026: 7.956 lệnh, avgR +0.49R, 85/92 tháng dương.
> - `SCALP_UBS` (enum=6): 3 group pivot H1/H1/M30, SL $3/TP $10 + trail $0.8, ~4–5 lệnh/ngày — M4 full 2026 (Balanced): **1.184 lệnh, PF 3.09, WR 79.9%, 12/12 tháng dương**, avgR **+0.49R/lệnh**; multi-year M1: 2.960 lệnh, avgR +0.61R, 69/92 tháng dương.
> - Preset mới: `Scalp_Hoggy_Balanced`, `Scalp_UBS_Balanced`, `Scalp_Hoggy_FTMO_Challenge`, `Scalp_UBS_FTMO_Challenge`. Cả 2 dùng **lot theo % rủi ro**, tổng rủi ro vị thế mở ≤ `MaxTotalRiskPercent`, SL cứng từng lệnh, không martingale; dùng chung AccountGuard/telemetry/HUD (chip HOGGY/UBS, vị thế đầu tiên hiển thị trên HUD).
> - **F1 mặc định không thay đổi** (regression M4 full 2026: 105 lệnh +32.32% PF 2.61 y hệt v006/v007). Chi tiết & rủi ro (gap −5.2R, compounding lý thuyết, slippage live) xem `RESEARCH.md §11`, `BACKTEST_REPORT.md §0a`.

> **Cập nhật v007 (2026-12-23) — INPUTS TINH GỌN THEO ENUM:** tab Inputs giờ chỉ còn **8 tham số** dễ hiểu (thay vì 85):
> - `InpStrategy` (enum): `F1_TREND_PULLBACK` (mặc định, tốt nhất), `F1_FREQUENT` (nhiều lệnh hơn), `SCALP_HOGGY` (scalper tần suất cao ~3–4 lệnh/ngày), `SCALP_UBS` (scalper ~4–5 lệnh/ngày), và 3 chế độ research (`RESEARCH_SWEEP`, `RESEARCH_ORB`, `RESEARCH_LIMIT` — chỉ để nghiên cứu, không dùng live).
> - `InpProfile` (enum chọn bộ set/risk+guard): `CONSERVATIVE` (0.25%), `BALANCED` (0.5%, mặc định), `FTMO_CHALLENGE` (0.75%, target 10%), `FTMO_VERIFIED` (0.5%, target 5%), `AGGRESSIVE` (5%), `EXTREME_50DD` (8%), `CUSTOM` (dùng `InpCustomRiskPercent`).
> - `InpCustomRiskPercent`, `InpMagic`, `InpSlippagePoints`, `InpShowDashboard`, `InpNewsBlackout`, `InpExportTelemetry`.
> Toàn bộ tham số kỹ thuật (bộ lọc, trailing, session…) được EA tự set theo Strategy/Profile — bảng mô tả bên dưới chỉ mang tính tham khảo nội bộ. Kiểm chứng: defaults-only full 2026 M1 = **105 lệnh, +32.82%, PF 2.66, DD 2.89%** (trùng khớp v006); preset `FTMO_Challenge` = 8 lệnh chạm +10.18% rồi khoá (trùng khớp cũ). Preset `.set` giờ chỉ còn 8 dòng (đọc theo enum số 0–6).

> **Cập nhật v006 (2026-12-23):** (1) Sửa gốc sự cố "kết quả tệ khi không load set": terminal đang chạy **Forge.ex5 cũ (v003, 14:55)** trong `MQL5\Experts\` chứ không phải bản mới — đã ghi đè bản v006; khi mở MT5 hãy **chuột phải Navigator → Refresh** rồi chọn lại Expert (hoặc gỡ/tải lại EA). (2) **Inputs được nhóm lại rõ ràng** bằng `input group` (0. Identity → 1. Risk & Guard → 2. Strategy F1 → 3. Exit → 4. HUD/Telemetry → 5. Advanced/research keep OFF) kèm chú thích từng tham số; defaults trong source = `Live_Balanced.set` (đã kiểm chứng: chạy Tester không load set = 105 lệnh, +32.82%, PF 2.66, DD 2.89% khớp Live_Balanced). (3) **HUD hiển thị cả trong Tester chế độ Visual** (`MQL_VISUAL_MODE`), tự chuyển **layout compact** khi pane chart thấp (có subwindow), vẫn tắt hoàn toàn trong backtest thường/optimization. (4) Full-year 2026 **real ticks Model=4** với defaults: xem BACKTEST_REPORT.md.

> **Cập nhật v005 (2026-12-23) — BẢN CHỐT CUỐI:** giữ nguyên logic tín hiệu v004 (đã kiểm chứng lại Model=4 Dev: 78 lệnh, +29.02%, PF 3.17, eqDD 2.78% — trùng khớp tuyệt đối), **đặt thẳng bộ tham số tốt nhất làm mặc định trong source** (trùng `Live_Balanced.set`), nâng cấp **Dashboard HUD CCanvas** kiểu bảng điều khiển hiện đại (live-only, cập nhật 1 Hz bằng `OnTimer`, tắt hoàn toàn trong Tester, `OnTick` chỉ copy số liệu — không ảnh hưởng tín hiệu/hiệu năng). Ảnh xem trước: `versions/best/hud_preview.png`.

> **Cập nhật v004 (2026-12-23):** bộ lọc mạnh hơn (`ATR/ATR50 ≥ 1.0`, độ mạnh xu hướng H1 `≥ 0.8`) và trailing rộng hơn (`2.5 × ATR` từ `+0.5R`) cho PF cao hơn rõ rệt và DD thấp hơn trên real ticks 2026 (Dev PF 3.17, DD 2.78%; Val 1.94; OOS 1.45). Có thêm preset rủi ro cao cho tài khoản cá nhân chấp nhận DD lớn (`Live_Aggressive`, `Live_Extreme_50DD`).

> Nguồn chuẩn cuối cùng: `versions/best/` (snapshot tự chứa = v005) và `ea/_dev/Forge/` (bản đang phát triển). Báo cáo định lượng: `BACKTEST_REPORT.md`. Nhật ký nghiên cứu: `RESEARCH.md`.

---

## 1. Cấu trúc file

```
versions/best/                       Snapshot tự chứa của bản chốt (v005 = logic v004 + default tốt nhất + HUD)
versions/best/src/Forge.mq5          (cùng các file trong src/modules/*.mqh)
versions/best/Forge.ex5              (bản compile sẵn)
versions/best/params.set             (= Live_Balanced, trùng defaults trong source)
versions/best/hud_preview*.png       Ảnh chụp HUD trong MT5 tester visual mode
presets/Live_Conservative.set        Rủi ro thấp (0.25%/lệnh)
presets/Live_Balanced.set            Cân bằng (0.50%/lệnh)
presets/Live_Aggressive.set          Rủi ro cao – tăng trưởng nhanh (5%/lệnh, DD có thể 25–50%+)
presets/Live_Extreme_50DD.set        Cực đoan, chấp nhận DD tới ~50% (8%/lệnh, DD ước tính 40–60%+)
presets/FTMO_Challenge.set           FTMO Challenge (0.75%/lệnh, target +10%)
presets/FTMO_Verification_Funded.set FTMO Verification/Funded (0.50%/lệnh, target +5%)
```

Module trong `src/modules/`:
- `Common.mqh` — enum/struct, tiện ích thời gian (server→UTC, EU DST).
- `RegimeFilter.mqh` — ATR/EMA trên khung tín hiệu, ATR chậm, bias/ATR H1, level ngày (PDH/PDL), cờ phiên, Asian range.
- `SignalEngine_TrendPullback.mqh` (F1), `SignalEngine_LiquiditySweep.mqh` (F2), `SignalEngine_Orb.mqh` (F3).
- `ExitManager.mqh` — SL/TP, breakeven, ATR trailing (mặc định theo nến đóng), partial TP, time-exit, tự gắn lại vị thế sau restart.
- `RiskSizer.mqh` — sizing theo % equity, làm tròn xuống theo volume step, kiểm tra margin.
- `ExecutionEngine.mqh` — dò `SYMBOL_FILLING_MODE` động (IOC ưu tiên), retry lỗi tạm thời, kiểm tra stops/freeze level.
- `AccountGuard.mqh` — daily soft/hard stop, overall stop, profit target, consistency cap, lưu trạng thái qua `GlobalVariable`.
- `Telemetry.mqh` — ghi CSV daily equity & trade CSV (FILE_COMMON, chỉ trong Tester để phân tích), điểm `OnTester()`.
- `Dashboard.mqh` — HUD CCanvas (header + logo, pill trạng thái LIVE/LOCKED/STOPPED/TARGET/HALTED, 3 thẻ Equity / Day P&L / DD Today, thanh ngân sách Daily Loss & Max Drawdown, thẻ Position kèm R-bar, chip engine TREND/SWEEP/ORB/LIMIT, footer server time/session/spread/ATR). Chỉ tạo trong live (`MQL_TESTER` luôn tắt), vẽ 1 Hz trong `OnTimer`, `OnTick` chỉ gọi `SetState()` copy struct.

---

## 2. Biên dịch & cài đặt trên MT5

1. Copy thư mục `src/` vào `<Data Folder>\MQL5\Experts\Forge\` (giữ nguyên cấu trúc `modules/`).
2. Mở `Forge.mq5` bằng MetaEditor → Compile (F7), hoặc dùng CLI:
   ```powershell
   & "C:\Program Files\MetaTrader 5\MetaEditor64.exe" /compile:"<Data Folder>\MQL5\Experts\Forge\Forge.mq5" /log:"<path>\compile_Forge.log"
   ```
   (log là UTF-16; kết quả mong đợi `Result: 0 errors, 0 warnings`.)
3. Copy file `.set` trong `presets/` vào `<Data Folder>\MQL5\Profiles\Tester\` để chạy Strategy Tester, hoặc load trực tiếp trong hộp thoại EA (Load → chọn `.set`).
4. Gắn EA lên chart `XAUUSD+` khung **M15** (khung chart không bắt buộc vì EA tự đọc dữ liệu theo `InpSignalTF`/`InpHtfTF`, nhưng đặt M15 để đồng bộ quan sát/Tester).
5. Bật **AutoTrading**.

Kiểm tra `OnInit` log: EA in `FORGE_INIT symbol=... digits=2 ... filling_mode=2` và (nếu tự chọn IOC) mọi lệnh sẽ dùng IOC — tránh `retcode 10030`.

---

## 3. Tham số `input` (nhóm chính)

> **v007 — bề mặt input mới (8 tham số):** `InpStrategy` (enum), `InpProfile` (enum), `InpCustomRiskPercent`, `InpMagic`, `InpSlippagePoints`, `InpShowDashboard`, `InpNewsBlackout`, `InpExportTelemetry`. Các bảng 3.1–3.6 bên dưới liệt kê tham số nội bộ (EA tự điều khiển theo enum) để tra cứu khi cần tùy biến sâu.

> Tab **Inputs** của EA được chia nhóm bằng `input group` theo thứ tự: **0. Identity & Timeframes** → **1. Risk & Account Guard** → **2. Strategy F1 - Trend Pullback** → **3. Exit Management** → **4. HUD Dashboard & Telemetry** → **5. Advanced / Research engines (keep OFF)**. Chỉ nhóm 1–3 là cần quan tâm khi dùng thật; nhóm 5 để OFF.

**Quan trọng — vì sao đôi khi "không load set thì kết quả tệ":** MT5 lưu lại tham số lần chạy trước theo tên Expert và có thể dùng bản `.ex5` cũ trong `MQL5\Experts\`. Khi cập nhật EA: copy/compile đè bản mới, **chuột phải Navigator → Refresh**, rồi mở lại Strategy Tester (nên bấm **Reset** ở tab Inputs để lấy đúng defaults, hoặc Load `presets/Live_Balanced.set`).

### 3.1 Định danh & thị trường
| Input | Mặc định | Ý nghĩa |
|---|---|---|
| `InpMagic` | 20261223 | Magic number duy nhất cho EA/lệnh |
| `InpCommentPrefix` | Forge | Tiền tố comment; comment đầy đủ `Forge\|<tag>` |
| `InpSlippagePoints` | 40 | Độ trượt tối đa khi khớp thị trường (points) |
| `InpSignalTF` / `InpHtfTF` | 15 / 16385 | M15 / H1 (giá trị enum MT5: M15=15, H1=16385) |
| `InpTzMode` | 2 | 0=fixed UTC+2, 1=fixed UTC+3, 2=auto EU DST (Vantage) |
| `InpAtrPeriod` / `InpAtrSlowPeriod` | 14 / 50 | ATR tín hiệu & ATR chậm (bộ lọc regime) |
| `InpEmaFastPeriod` / `InpEmaSlowPeriod` | 20 / 50 | EMA trên khung tín hiệu |
| `InpHtfEmaFast` / `InpHtfEmaSlow` | 50 / 100 | EMA trên khung HTF cho bias |
| `InpHtfAtrPeriod` | 14 | ATR trên HTF cho bộ lọc độ mạnh xu hướng |

### 3.2 Engine F1 — Trend Pullback (bật mặc định)
| Input | Mặc định | Ý nghĩa |
|---|---|---|
| `InpUseTrend` | true | Bật engine F1 |
| `InpTrendSessStartUtc` / `InpTrendSessEndUtc` | 12 / 20 | Cửa sổ entry theo giờ UTC (NY session) |
| `InpTrendSlBufAtr` | 0.25 | Buffer SL ngoài swing 2 nến (×ATR) |
| `InpTrendRR` | 0.0 | 0 = không TP cố định (dựa vào trailing); >0 = TP theo R:R |
| `InpTrendMaxExtAtr` | 1.5 | Khoảng cách tối đa close−EMA20 (×ATR) khi reclaim |
| `InpTrendMinAtrPoints` | 100 | ATR tối thiểu (points) để giao dịch |
| `InpTrendUseHtfBias` | 1 | 1 = bắt buộc bias H1 (close>EMA50>EMA100 + EMA50 dốc) |
| `InpTrendAtrRatioMin` | 1.0 | ATR/ATR50 tối thiểu (tránh thị trường chết; 1.0 = cần biến động ≥ trung bình 50 nến) |
| `InpTrendStrengthMin` | 0.8 | \|H1close−H1EMA50\|/ATR_H1 tối thiểu (độ mạnh xu hướng) |

### 3.3 Engine F2/F3/F4 phụ (tắt mặc định — chỉ dùng nghiên cứu)
> Ghi chú: F4 (`InpUseTrendLimit`) là engine pending-order thử nghiệm; kết quả mô phỏng/backtest cho thấy không cạnh tranh với F1 nên **không nằm trong preset nào**. Giữ trong code cho nghiên cứu tiếp.
| Input | Mặc định | Ý nghĩa |
|---|---|---|
| `InpUseSweep` | false | Bật F2 (sweep + close back inside) |
| `InpSweepSessStartUtc` / `InpSweepSessEndUtc` | 7 / 20 | Cửa sổ entry F2 |
| `InpSweepSlBufAtr` | 0.25 | Buffer SL ngoài wick (×ATR) |
| `InpSweepRR` | 3.0 | RR cố định cho F2 |
| `InpSweepMinWickRatio` | 0.0 | Tỷ lệ râu tối thiểu (0 = không yêu cầu) |
| `InpSweepMinAtrPoints` | 100 | ATR tối thiểu |
| `InpSweepLevelMode` | 0 | 0=Asian range, 1=PDH/PDL, 2=cả hai |
| `InpSweepNeedReclaim` / `InpSweepConfirmDir` | true / false | Yêu cầu close quay lại trong range / yêu cầu nến đảo chiều |
| `InpUseOrb` | false | Bật F3 |
| `InpOrbStartUtc` / `InpOrbMinutes` / `InpOrbBreakEndUtc` | 7 / 30 / 12 | Opening range & hạn breakout |
| `InpOrbSlBufAtr` / `InpOrbRR` | 0.20 / 1.5 | SL buffer & RR |
| `InpOrbMinRangeAtr` / `InpOrbMaxRangeAtr` / `InpOrbBreakBufferAtr` | 0.3 / 3.0 / 0.10 | Bộ lọc kích thước OR & buffer breakout |

### 3.4 Rủi ro & thực thi
| Input | Mặc định | Ý nghĩa |
|---|---|---|
| `InpRiskPercent` | 0.5 (preset Live_Balanced) | Rủi ro mỗi lệnh (% equity) |
| `InpMaxTotalRiskPercent` | 2.0 | Tổng rủi ro đồng thời tối đa |
| `InpMaxSpreadPoints` | 60 | Spread tối đa khi vào lệnh |
| `InpAllowMultiPosition` | false | Cho phép mở nhiều vị thế (mặc định 1) |

### 3.5 AccountGuard (mặc định FTMO)
| Input | Mặc định preset | Ý nghĩa |
|---|---|---|
| `InpDailySoftPct` | 3.5 | Chạm -3.5% equity trong ngày → khoá mở lệnh mới đến ngày kế tiếp |
| `InpDailyHardPct` | 4.0 | Chạm -4.0% → đóng toàn bộ vị thế + khoá đến hết ngày |
| `InpMaxOverallPct` | 7.5 | Chạm -7.5% so với equity khởi đầu → đóng tất cả + dừng EA (GV persist) |
| `InpProfitTargetPct` | 0 / 10 / 5 | 0=off; Challenge 10%; Verification 5% → tự khoá khi chạm |
| `InpConsistencyCapPct` | 0 | Giới hạn lợi nhuận 1 ngày theo % initial (0=off) |
| `InpDayResetHourServer` | 0 | Giờ reset ngày theo server time |
| `InpRolloverStartUtc` / `InpRolloverEndUtc` | 21 / 23 | Rollover blackout: chặn entry mới |
| `InpWeekendClose` / `InpWeekendCloseUtc` | false / 20 | Đóng vị thế thứ Sáu sau giờ UTC (tùy chọn) |
| `InpNewsBlackout` | true | Bật chặn entry quanh tin từ file CSV |
| `InpNewsFile` | Forge_news.csv | File trong `Terminal\Common\Files\` (mỗi dòng 1 thời điểm UTC `YYYY.MM.DD HH:MM`) |
| `InpNewsBeforeMin` / `InpNewsAfterMin` | 30 / 30 | Cửa sổ chặn trước/sau tin (phút) |

**NewsBlackout:** không phụ thuộc API mạng; người dùng tự export lịch tin mạnh (CPI/NFP/FOMC) một lần/tuần vào `Forge_news.csv`. Nếu file không tồn tại, tính năng tắt (log `FORGE news blackout loaded events=0`). Backtest không có lịch tin đầy đủ — ghi rõ giới hạn trong BACKTEST_REPORT.

### 3.6 Thoát lệnh
| Input | Mặc định | Ý nghĩa |
|---|---|---|
| `InpBeTriggerR` / `InpBeOffsetR` | 0.0 / 0.05 | Off mặc định; nếu >0: dời SL về entry + offset×risk (R) khi đạt trigger |
| `InpTrailStartR` | 0.5 | Bắt đầu trailing khi lợi nhuận ≥ 0.5R |
| `InpTrailAtrMult` | 2.5 | Khoảng cách trail = mult × ATR (nến đóng) |
| `InpTrailTightenPts` | 20 | SL mới phải tốt hơn SL cũ ít nhất N points |
| `InpTrailOnBarClose` | true | Chỉ cập nhật trail trên nến đóng (khớp backtest) |
| `InpPartialR` / `InpPartialFrac` | 0.0 / 0.5 | Chốt một phần (R / tỷ lệ) — off mặc định |
| `InpMaxBarsInTrade` | 96 | Time-exit sau 96 nến M15 (24 giờ) |
| `InpCloseAllUtcHour` / `InpNoEntryMinutesBeforeClose` | 0 / 60 | Đóng tất cả tại giờ UTC & chặn entry trước đó (0=off, dùng cho chiến lược intraday) |

### 3.7 Dashboard HUD & Telemetry
`InpShowDashboard=true`: bật HUD CCanvas ở góc trên-trái chart (live). Trong Tester HUD luôn bị bỏ qua nên không ảnh hưởng backtest. `InpExportTelemetry=true` (ghi `Forge_telemetry.csv` & `Forge_trades.csv` vào `Terminal\Common\Files\` khi chạy Tester; dùng bởi `tools/run_backtest.py` → `tools/analyze_report.py`). `OnTester()` trả điểm tổng hợp cân bằng PF/DD/số lệnh. `InpShowDashboard` chỉ hiển thị trên chart Live (tự tắt trong Tester).

### 3.8 Scalp engines — Hoggy & UBS (v008, `InpStrategy=5/6`)
Không có input riêng: chọn `InpStrategy = SCALP_HOGGY` hoặc `SCALP_UBS` + `InpProfile` (risk/guard). EA tự bật `CScalpEngine` (file `modules/ScalpEngine.mqh`) và tắt các engine F1/F2/F3/F4.
- **Hoggy**: 10 slot (5 buy breakout đỉnh H1, 5 sell breakdown đáy H1) — pivot xác định bởi (i0 nến cũ strict, i1 nến mới tie-ok), entry offset `f0×giá`, SL/TP cố định `f1/f2` ($), order treo tối đa `i3` giờ, cooldown `i4` giây, trail khi lãi ≥ $1 theo `f3`% giá. Bảng slot nằm trong `CScalpEngine::Init` (nguồn: Gold Beaver 5.58 HandMapped).
- **UBS Plus**: 3 group (H1-50 offset $2.0; H1-50 offset $1.0; M30-100 offset $1.0); pivot "first unbroken" cách bid ≥ $20; BUY/SELL STOP tại pivot∓offset, SL $3 / TP $10, order sống 205h, rescan mỗi 5 phút, trail khi lãi ≥ $0.8 (SL = giá ± 0.8×scale, scale = dailyRange/median60 clamp 0.5–2.0 cho 2 group H1), đóng khẩn tại −$3, flatten NFP thứ Sáu 14:40–16:00 server.
- **Rủi ro**: mỗi lệnh tính lot theo `InpRiskPercent` với SL cố định (~$1.8–2.3 Hoggy, $3 UBS); tổng rủi ro **các vị thế đang mở** + lệnh mới ≤ `InpMaxTotalRiskPercent` (Balanced 2.0% ⇒ tối đa ~4 vị thế đồng thời ở 0.5%/lệnh). Spread tối đa cho scalper = 300 points. Không martingale/grid.
- **Guard**: soft-lock/hard-stop hủy hết pending + (hard) đóng hết vị thế; trade ghi telemetry với engine tag `HOG<slot>` / `UBS<group>`; cột `R` = net/riskMoney.
- **Lưu ý**: cấu hình Balanced cho kết quả rất lớn nhờ compounding 0.5%/lệnh (xem BACKTEST_REPORT §0a) — con số lý thuyết trên tester; risk gap có thể vượt 1R (đã thấy −5.2R). Demo trước khi live.

---

## 4. Chọn preset

| Preset | Risk%/lệnh | MaxTotalRisk% | Guard | Mục tiêu sử dụng |
|---|---|---|---|---|
| `Live_Conservative` | 0.25% | 1.0 | Soft 3.5 / Hard 4.0 / Overall 7.5 | Tài khoản cá nhân ưu tiên bảo toàn vốn |
| `Live_Balanced` | 0.50% | 2.0 | Soft 3.5 / Hard 4.0 / Overall 7.5 | Tài khoản cá nhân, cân bằng |
| `FTMO_Challenge` | 0.75% | 3.0 | Soft 3.5 / Hard 4.0 / Overall 7.5 + target +10% | Vòng Challenge (mục tiêu +10% trước giới hạn) |
| `FTMO_Verification_Funded` | 0.50% | 2.0 | Soft 3.5 / Hard 4.0 / Overall 7.5 + target +5% | Vòng Verification & duy trì Funded |
| `Live_Aggressive` | **5.0%** | 10.0 | **Tắt** (0/0/0) | Tài khoản cá nhân chấp nhận DD lớn để tăng trưởng nhanh; Monte Carlo 2026: MDD trung vị ~27%, p95 ~42%, p99 ~52% |
| `Live_Extreme_50DD` | **8.0%** | 16.0 | **Tắt** (0/0/0) | Cực đoan, chấp nhận DD tới ~50%+; MC 2026: MDD trung vị ~40%, p95 ~62%; chỉ dùng vốn chấp nhận mất phần lớn tài khoản |
| `Scalp_Hoggy_Balanced` | 0.50% | 2.0 | Soft 3.5 / Hard 4.0 / Overall 7.5 | Scalp Hoggy, ~3–4 lệnh/ngày (2026 M4: 782 lệnh, PF 6.83, WR 84.7%, 12/12 tháng dương) |
| `Scalp_UBS_Balanced` | 0.50% | 2.0 | Soft 3.5 / Hard 4.0 / Overall 7.5 | Scalp UBS, ~4–5 lệnh/ngày (2026 M4: 1.184 lệnh, PF 3.09, WR 79.9%, 12/12 tháng dương) |
| `Scalp_Hoggy_FTMO_Challenge` | 0.75% | 3.0 | Soft 3.5 / Hard 4.0 / Overall 7.5 + target +10% | Vòng FTMO Challenge với Scalp Hoggy (3 tháng 2026.06–08: chạm +10% sau 5 lệnh) |
| `Scalp_UBS_FTMO_Challenge` | 0.75% | 3.0 | Soft 3.5 / Hard 4.0 / Overall 7.5 + target +10% | Vòng FTMO Challenge với Scalp UBS (3 tháng 2026.06–08: chạm +10% sau 30 lệnh, PF 4.42) |

Các preset chuẩn dùng cùng logic F1 (bộ lọc + trailing) — khác risk %, tổng rủi ro tối đa và mục tiêu lợi nhuận. **Cảnh báo:** hai preset aggressive cố tình tắt AccountGuard để biên lợi nhuận/DD tối đa theo yêu cầu chấp nhận rủi ro cao; vẫn có SL cứng từng lệnh, không martingale/grid. Hãy chạy demo ≥2–4 tuần trước khi dùng tiền thật và bắt đầu ở mức risk thấp hơn nếu chưa quen biến động. Không bao giờ đặt `InpRiskPercent ≥ 1.0` cho tài khoản FTMO.

---

## 5. Giới hạn rủi ro & điều cần biết

- **Gap/slippage vượt SL** có thể xảy ra (đã quan sát 1 lệnh lỗ ~-1.9R do gap 1 giây tại 19:00 UTC 09/12/2026 trong OOS, và 1 lệnh lỗ -2.0R qua cuối tuần). Không có hard SL bảo vệ hoàn toàn gap; AccountGuard daily hard stop/overall stop hỗ trợ chặn thiệt hại lan rộng.
- **Swap:** mua vàng chịu swap âm (~-67 USD/lot/đêm tại broker hiện tại, thứ Tư ×3), bán vàng nhận swap dương (~+29.5 USD/lot/đêm). Chiến lược có giữ qua đêm; swap đã được kiểm tra trong backtest.
- **Spread:** dữ liệu lịch sử Model=1 trước 2026 có spread không nhất quán (2022 median 1 pt, 2023 median 18 pts) nên kết quả multi-year Model=1 mang tính tham khảo; kết quả chuẩn là Model=4 real ticks 2026.
- **News:** backtest không có lịch kinh tế đầy đủ. Trước khi chạy thật, cập nhật `Forge_news.csv` các ngày có CPI/NFP/FOMC.
- **Scalp engines (v008) — tail risk & thực thi:** SL cố định ($) + trail rất sát nên WR cao, nhưng gap qua SL có thể lỗ nhiều R (đã thấy −5.22R ngày 2026.09.03 trên real ticks) và daily DD có thể vượt hard stop khi nhiều lệnh dừng cùng lúc (2026.09.16: 4.76% > 4.0%); thời gian giữ lệnh ~30 giây nên slippage/spread ảnh hưởng trực tiếp; compounding ở 0.5%/lệnh cho số liệu lý thuyết rất lớn (xem §0a) nhưng khối lượng sẽ tăng nhanh (cuối năm tới ~24 lot/lệnh) — thực tế giới hạn thanh khoản. Bắt đầu `Scalp_*_Balanced` hoặc risk thấp hơn ở demo.
- **Không dùng martingale/grid.** Mỗi lệnh có SL cứng; khối lượng tính theo % rủi ro.
- **Rủi ro preset aggressive:** với `InpRiskPercent` 5–8%, một chuỗi thua 8–12 lệnh liên tiếp có thể làm equity giảm 30–50%+ (MC 2026: MDD p95 42–62%). Lợi nhuận lịch sử rất cao nhờ compounding nhưng phụ thuộc mạnh thứ tự lệnh và điều kiện thanh khoản; margin/khối lượng bị giới hạn bởi `OrderCalcMargin` (80% free margin) và `InpMaxTotalRiskPercent` phải ≥ `InpRiskPercent`. Nếu broker giới hạn volume tối đa, mức rủi ro thực tế sẽ tự giảm.

---

## 6. Checklist chạy Demo / Forward-test trước khi nạp tiền thật (bắt buộc ≥ 2–4 tuần)

1. **Cài đặt:** copy `src/` + compile `Forge.mq5` (0 error), gắn EA lên chart demo `XAUUSD+` M15 với preset `Live_Balanced.set` (hoặc `Live_Conservative.set`).
2. **Kiểm tra khởi động:** log `OnInit` in `FORGE_INIT`, không có `FORGE_INIT_FAIL`; broker filling = IOC được chọn; HUD hiển thị đầy đủ (LIVE pill, Equity/Day P&L/DD, thanh risk, Position, engine chips) và không giật/lag.
3. **Đối chiếu tín hiệu:** mỗi ngày, so sánh danh sách lệnh demo (giờ UTC, hướng, SL, TP=0/trailing) với bảng trade kỳ vọng; ghi lại spread/slippage thực tế so với backtest (kỳ vọng: spread 8–15 points ngoài rollover; lệnh market khớp trong ≤ 40 points).
4. **Theo dõi chênh lệch:** ghi lại từng ngày: net PnL, max daily floating DD, số lệnh, phí/swap. Cảnh báo nếu slippage trung bình > 30% chi phí giả định hoặc số lệnh lệch > 20%.
5. **Kiểm tra guard:** xác nhận log `GUARD DAILY SOFT/HARD STOP` xuất hiện khi thua lỗ đúng ngưỡng (có thể test trên demo bằng cách tạm hạ `InpDailySoftPct` xuống 0.2 trên tài khoản nhỏ trước khi trả lại preset).
6. **Kiểm tra restart:** restart terminal/EA giữa lúc có lệnh mở → EA phải tự gắn lại vị thế (ExitManager Sync), tiếp tục trailing, không mở lệnh trùng; `dayStartEquity` không bị reset giữa ngày (lưu qua GlobalVariable).
7. **HUD trong Tester Visual:** chạy Tester với "Visual mode" sẽ thấy HUD góc trên-trái (Equity, Day P&L, DD Today, 2 thanh risk, Position + R-bar, chip engine). Nếu chart có indicator ở subwindow làm pane chính thấp, HUD tự rút gọn (compact: ẩn chip + footer). Trong backtest thường/optimization HUD luôn tắt để không ảnh hưởng tốc độ/kết quả.
8. **Điều kiện nâng lên tài khoản thật:** sau ≥ 2–4 tuần demo ổn định, không có lỗi thực thi, slippage/spread trong biên kỳ vọng, kết quả không lệch bất thường so với backtest → bắt đầu với `Live_Conservative` (0.25%) trong 2–4 tuần đầu, rồi tăng dần theo preset.
9. **Không thay đổi tham số giữa chu kỳ demo** (tránh curve-fit tay); mọi thay đổi phải ghi lại trong `research/experiments.csv` và chạy lại quy trình kiểm chứng.

---

## 7. Kết nối phân tích nội bộ

```bash
python tools/run_backtest.py --mq5 ea/_dev/Forge/Forge.mq5 --set presets/Live_Balanced.set \
    --from 2026.01.06 --to 2026.08.31 --name dev_check
python tools/analyze_report.py --report backtests/reports/dev_check_report.htm \
    --telemetry backtests/reports/dev_check_telemetry.csv
python tools/snapshot_version.py --list
```
