# Quantum Neon v1.02 — EA đa chiến lược nhẹ (XAUUSD, MT5)

> EA: **Quantum Neon** — file chính `ea/QuantumNeon/Quantum Neon v1.02.mq5` (tên file mang số phiên bản; khi lên bản mới chỉ cần đổi tên file kiểu `Quantum Neon v1.03.mq5`, không nhúng version vào input).
> Xây từ **code gốc Gold Beaver 5.58** (giải nén từ `ea/Gold_Beaver_5.58 source.zip`, bản gốc trong `ea/Gold Beaver 5.58 HandMapped/`) + engine **Trend Pullback ATR** của Forge (F1plus) đã tối ưu lại + strategy mới **H1 Pivot Swing** (v1.02). Dashboard neon dùng logo `logo-quantum-trading-neon.png` → `ea/QuantumNeon/assets/qn_logo.bmp`.

## 1. Cấu trúc

```
ea/QuantumNeon/
  Quantum Neon v1.02.mq5     EA chính (6 chiến lược enum, 10 input, guard, timer tối ưu)
  Quantum Neon v1.02.ex5     bản compile sẵn
  Exec.mqh                   thực thi lệnh: pre-validate, retry/backoff, virtual SL/TP, lot sizing
  CoreEngine.mqh             breakout channels + F90 (port Gold Beaver) + retry cửa sổ ngắn
  ScalpEngine.mqh            H1 Pivot Scalper (Hoggy) + Triple Pivot Scalper (UBS)
  TrendEngine.mqh            Trend Pullback ATR (Forge F1plus) + retry cùng nến
  SwingEngine.mqh            H1 Pivot Swing (mới v1.02) — pivot Hoggy + trend/vol filter + ATR SL/TP/trail
  Dash.mqh                   HUD neon CCanvas (bo góc, glow, logo, risk bars) + chart theme + nút minimize
  assets/qn_logo.bmp         logo 56×56 cho #resource
  logo-quantum-trading-neon.png  logo gốc
  build.py                   build script: sync → DATA/MQL5/Experts/QuantumNeon → compile → deploy ex5
presets/QuantumNeon_<Strategy>_<Risk|Fixed>.set   12 preset (6 chiến lược × 2 chế độ lot)
ea/Gold Beaver 5.58 HandMapped/ + ea/Gold_Beaver_5.58 source.zip   source gốc tham khảo
knowledge_base/            knowledge base
(src/, server.ts, docs/, ...)  web chart AurumQuant (TradingView-style)
```

**Build:** `python ea/QuantumNeon/build.py` (MetaEditor CLI lỗi với đường dẫn có dấu cách nên script compile qua tên tạm `_qn_build.mq5` trong `DATA/MQL5/Experts/QuantumNeon`, rồi copy ex5 về repo và `DATA/MQL5/Experts/Quantum Neon v1.02.ex5`). Logo `#resource "assets\\qn_logo.bmp"` chỉ resolve khi source nằm trong cây MQL5.

## 2. Chiến lược (InpStrategy enum)

| # | Tên | Gốc | Logic |
|---|---|---|---|
| 2 | **H1 Pivot Scalper (DEFAULT)** | Gold Beaver m37 "Hoggy" | 10 slot breakout đỉnh/đáy pivot H1: entry offset f0×giá, SL/TP $ cố định, expiry giờ, cooldown, trail f3% |
| 3 | **Triple Pivot Scalper** | m32 "UBS Scalp C Plus" | 3 group pivot H1/H1/M30, offset $2/$1/$1, SL $3, TP $10, trail $0.8×scale, NFP flatten |
| 0 | **Breakout Matrix** | m13 "GOLD ALL" | 6 kênh breakout đỉnh/đáy N nến M15 + 1 kênh F90 momentum; SL/TP theo % giá, expiry, BE-lock 0.15% |
| 1 | **Breakout Duo** | m15 "Combo Safe" | 2 kênh breakout (N=1100/1600, de-overlap) + 2 kênh F90 (M15/H4) |
| 4 | **Trend Pullback ATR** | Forge F1plus | H1 EMA50/100 bias + strength≥0.8; M15 pullback EMA20 reclaim (close>prevHigh); 12–20 UTC; ATR14/ATR50≥1.0; SL swing±0.25ATR; trail 2.5×ATR từ 0.5R trên nến đóng; max 96 nến; không TP cố định |
| 5 | **H1 Pivot Swing (mới v1.02)** | phát triển từ Hoggy | 10 pivot H1 gốc Hoggy, level xếp hàng chờ giá tới gần mới đặt pending stop (entry sớm trước level kiểu Hoggy `-f0×raw`); lọc trend H1+H4 EMA50/200 đồng thuận, lọc biến động ATR14/ATR50 ∈ [0.8, 2.5]; SL = level − 2.0×ATR(H1), TP = 4R; trail 1.5×ATR từ +1R trên nến H1 đóng; time exit 96 nến H1; tối đa 3 positions + 6 pendings; giữ position qua weekend, hủy pending từ 21:00 thứ Sáu; magic = base+60 |

## 3. Inputs (10)

| Nhóm | Input | Mặc định | Ý nghĩa |
|---|---|---|---|
| STRATEGY | `InpStrategy` | `QN_STRAT_H1_PIVOT_SCALPER` | 6 chiến lược enum |
| LOT & RISK | `InpLotMode` | `QN_LOT_RISK` | Fixed lot hoặc Risk % vốn/lệnh (theo khoảng SL) |
| | `InpFixedLot` | 0.01 | Lot cố định |
| | `InpRiskPercent` | 0.5 | % rủi ro/lệnh (compounding theo equity) |
| | `InpDailyLossPct` | 0.0 | Dừng lỗ ngày % (0=tắt): hủy pending + đóng lệnh + khóa ngày |
| | `InpMaxDrawdownPct` | 0.0 | Dừng khi DD từ đỉnh ≥ % (0=tắt) |
| EXECUTION | `InpMaxSpreadPoints` | 300 | Chặn vào lệnh khi spread vượt ngưỡng (Trend Pullback tối đa 60; Pivot Swing tối đa 80) |
| | `InpSlippagePoints` | 50 | Slippage tối đa lệnh market (đóng khẩn/guard/trend/swing) |
| | `InpMagic` | 909 | Base magic (mỗi kênh/slot/engine magic riêng base+offset) |
| DASHBOARD | `InpShowDashboard` | true | HUD neon + chart theme neon (live & visual tester) |

## 4. Kết quả backtest (Every tick based on real ticks, Execution delay 100 ms, Deposit 10 000, Risk 0.5%/lệnh, 2026.01.06→12.24, MT5 Tester)

| Chiến lược | Lệnh | Net (compounding) | PF | WR | EqDD |
|---|---|---|---|---|---|
| **H1 Pivot Scalper** (default) | 808 | +1 443 045,76 | 7.47 | 84.53% | 8.72% |
| Triple Pivot Scalper | 1.200 | +165 004,85 | 3.23 | 79.50% | 5.81% |
| Breakout Matrix | 707 | +21 790,67 | 3.00 | 86.28% | 13.63% |
| Breakout Duo | 267 | +3 196,50 | 4.50 | 91.39% | 2.33% |
| Trend Pullback ATR | 106 | +3 207,45 | 2.55 | 50.00% | 2.80% |
| **H1 Pivot Swing (v1.02)** | 104 | +2 561,62 | 2.17 | 53.85% | 4.82% |

- **Parity với v1.01 (cùng điều kiện, chạy lại v1.01 để so sánh):** H1 Pivot 1 443 045,76 (exact); Triple Pivot 165 004,85 (exact); Breakout Matrix 21 790,67 (exact); Breakout Duo 3 196,50 (exact); Trend Pullback 106 lệnh, +3 207,45 (v1.01), +3 209,37 (v1.02): lệnh đóng time-exit thử lại sau 5 s thay vì 60 s (một lệnh đóng sớm 5 s, +1,92$). Không có thay đổi hành vi nào khác trên đường happy-path.
- **H1 Pivot Swing — kiểm chứng nhiều năm / nhiều mức delay:**
  - 2026 real ticks delay 100 ms: 104 lệnh, +25,62%, PF 2.17, WR 53.85%, EqDD 4.82% (worst trade −63,52$ ≈ 0,5% equity lúc đó).
  - 2025 real ticks delay 100 ms: 146 lệnh, +44,95%, PF 2.43, WR 55.48%, EqDD 8.99%.
  - 2026 real ticks delay 150 ms: 103 lệnh, +24,82%, PF 2.13, WR 52.43%, EqDD 4.85%.
  - 2026 M1 (1 phút OHLC) delay 100 ms: 93 lệnh, +24,31%, PF 2.26, EqDD 3.83%; 2025: 141 lệnh, +43,11%, PF 2.46; 2024: 88 lệnh, +16,40%, PF 1.79, EqDD 10.35%; 2023: 129 lệnh, +25,40%, PF 1.91, EqDD 7.68% → dương ở cả 4 năm, PF ≥ 1.79.
  - H1 Pivot Scalper 2026 delay 150 ms: 807 lệnh, PF 7.66, EqDD 9.28%.
- **Ghi chú dữ liệu:** tester báo một số ngày thiếu real ticks và tự sinh tick; chạy lại cùng điều kiện cho kết quả lặp lại ổn định (đã kiểm tra lại v1.01 khớp từng số). Các mode Gold Beaver khác đều đã đo cùng điều kiện và kém hơn (Dual Breakout +25,3%; HiWR v2 +21,1%; HiWR +15,7%; F90 Twin +9,4%; F90 Dual +4,7%; Duo Plus +34,0%; Beast +106% PF2.2; Triple Breakout +90% PF2.18; Legacy +91,9% PF2.54); Titan/Ghost/Combo Scalper là engine news/momentum ngắn hạn, không phù hợp mục tiêu swing → không đưa vào EA.

## 5. Dashboard & tối ưu hiệu năng (v1.02)

- **HUD làm mới ~1 Hz theo thời gian thực ở cả live và visual tester** (không còn đứng yên/60 s như v1.01): `EventSetTimer(1)` khi HUD hiển thị (live & visual); `OnTimer` gate bằng `GetMicrosecondCount() − g_lastDashUs ≥ 900 ms` (thời gian thực). Lý do: visual tester tua nhanh ~100× thời gian mô phỏng nên gate theo server time sẽ vẽ hàng trăm lần/giây gây lag; `GetMicrosecondCount()` đã kiểm chứng chạy theo thời gian thực trong Tester (còn `GetTickCount64()` bị đóng băng). **Không có bất kỳ xử lý HUD nào trong `OnTick`** — OnTick chỉ dành cho quản lý lệnh/thoát lệnh.
- **Core heartbeat giữ nhịp ~15 s**: live/visual gate `now ≥ g_coreHbNext`; non-visual backtest của Breakout Matrix/Duo vẫn dùng đúng timer 15 s như v1.01 (parity chính xác). Non-visual Scalper/Trend/Swing không có timer, không HUD.
- **Tạo canvas bền bỉ lúc khởi động**: nếu chart visual chưa sẵn sàng, thử lại tối đa 1 lần/giây thực, không tiêu tốn budget refresh.
- **Chart theme neon** áp 1 lần trong `OnInit` khi bật dashboard (live/visual): nền `#070B1C`, nến tăng `#00E5A0`, nến giảm `#FF4D7A`, lưới `#101A3C`, bid line cyan, ask line hồng; khôi phục màu gốc trong `OnDeinit`.
- HUD neon: panel bo góc có viền glow + gradient line, tile logo phát sáng, tiêu đề glow, pill phiên bản `v1.02`, pill trạng thái có chấm nhấp nháy, 3 thẻ metric bo góc (EQUITY / DAY P&L / DD TODAY), card POSITIONS, 2 thanh rủi ro (DAILY LOSS BUDGET / MAX DRAWDOWN) + footer.
- **Nút minimize/expand** (góc trên-phải HUD, `OBJ_BUTTON` xử lý qua `OnChartEvent(CHARTEVENT_OBJECT_CLICK)`): bấm `−` thu gọn thành thanh ngang 448×72 (logo, tên + version, chiến lược, trạng thái, equity + % ngày), bấm `+` phóng to lại; mỗi lần bấm cập nhật số liệu mới và vẽ lại ngay. Nút được tạo lại sau canvas để luôn nằm trên cùng; tooltip mặc định của object bị tắt.
- Ảnh kiểm chứng trong Strategy Tester Visual (v1.02, real ticks, delay 100 ms): `ea/QuantumNeon/dashboard_preview.png` (đầy đủ) và `ea/QuantumNeon/dashboard_preview_compact.png` (thu gọn) — chụp giữa bài test, HUD cập nhật liên tục theo thời gian thực; bấm minimize/expand thấy số liệu refresh ngay.

## 6. Thực thi lệnh & xử lý ngoại lệ (v1.02)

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
- **Log lỗi có kiểm soát**: `QN EXEC fail op=<stop|market|remove|modify|close> retcode=<n>(<tên>)`, tối đa 1 dòng/60 s cho cùng retcode (live dễ chẩn đoán, không spam log).
- Entry chủ yếu bằng **pending stop** (khớp tại giá đặt, ít trượt giá); SL cập nhật nhỏ/nhanh dồn vào virtual SL (chỉ sửa SL thật khi bước ≥ $0.3 và ≥10 s); backoff khi modify lỗi; lệnh market (UBS khẩn/NFP/guard/Trend/Swing) có deviation giới hạn.
- Restart an toàn: mọi vị thế/pending theo magic riêng (base+offset; Swing base+60); Hoggy/UBS/Trend/Swing tự đối soát lại; guard flatten bắt mọi magic trong dải base..base+80.

## 7. Live / an toàn

- Kết quả §4 là backtest trên dữ liệu 2023–2026 (2026 thuận lợi nhất) + delay 100–150 ms — luôn demo trước khi live; có thể bật `InpDailyLossPct` / `InpMaxDrawdownPct` để chặn DD.
- H1 Pivot Swing giữ vị thế qua weekend (đã kiểm chứng lỗ xấu nhất ≈ 0,5% equity mỗi lệnh trên real ticks 2025–2026, kể cả các lần giữ qua weekend), nhưng pending order luôn bị hủy từ 21:00 thứ Sáu để tránh khớp gap đầu tuần; có thể đổi `SW_WEEKEND_FLAT true` trong `SwingEngine.mqh` nếu muốn phẳng hoàn toàn trước weekend.
