# Quantum Neon v1.05 — EA đa chiến lược nhẹ (XAUUSD, MT5)

> EA: **Quantum Neon** — file chính `ea/QuantumNeon/Quantum Neon v1.05.mq5` (tên file mang số phiên bản, không nhúng version vào input).
> Xây từ **code gốc Gold Beaver 5.58** (giải nén từ `ea/Gold_Beaver_5.58 source.zip`, bản gốc trong `ea/Gold Beaver 5.58 HandMapped/`) + engine **Trend Pullback ATR** của Forge (F1plus) đã tối ưu lại + strategy **H1 Pivot Swing** (v1.02) + **Trend DCA** (v1.03) + **UT Bot DCA** (v1.04). v1.05: làm mới HUD + chart theme + lớp vẽ tín hiệu lên chart (`SignalFx.mqh`), giữ H1 Pivot Scalper là chiến lược chủ lực; trend-aligned DCA add cho UT Bot DCA. Ảnh logo `logo-quantum-trading-neon.png` được cắt cho avatar tròn `assets/qn_avatar*.bmp`.

## 1. Cấu trúc

```
ea/QuantumNeon/
  Quantum Neon v1.05.mq5     EA chính (8 chiến lược enum, 11 input, guard, timer tối ưu)
  Quantum Neon v1.05.ex5     bản compile sẵn
  Exec.mqh                   thực thi lệnh: pre-validate, retry/backoff, virtual SL/TP, lot sizing
  CoreEngine.mqh             breakout channels + F90 (port Gold Beaver) + retry cửa sổ ngắn
  ScalpEngine.mqh            H1 Pivot Scalper (Hoggy) + Triple Pivot Scalper (UBS)
  TrendEngine.mqh            Trend Pullback ATR (Forge F1plus) + retry cùng nến
  SwingEngine.mqh            H1 Pivot Swing (v1.02) — pivot Hoggy + trend/vol filter + ATR SL/TP/trail
  DcaEngine.mqh              DCA basket engine dùng chung: Trend DCA (v1.03, bias H1+H4, pullback M15) + UT Bot DCA (v1.04, UT Bot trên khung đang mở, auto bias khung lớn hơn)
  Dash.mqh                   HUD CCanvas v1.05 (typography nhỏ gọn, card AA, avatar gradient ring, sparkline, chip thu gọn) + chart theme + watermark
  SignalFx.mqh               lớp vẽ tín hiệu lên chart (native object, throttle 2.5 Hz, chạy sau logic, chỉ live/visual)
  assets/qn_avatar.bmp       avatar 40×40 (HUD lớn)
  assets/qn_avatar_s.bmp     avatar 32×32 (HUD thu gọn)
  assets/qn_toggle_open.bmp  nút thu gọn 24×24 (dấu −)
  assets/qn_toggle_min.bmp   nút mở rộng 24×24 (dấu +)
  assets/qn_logo.bmp         logo 56×56 cũ (không còn #resource, giữ tham khảo)
  logo-quantum-trading-neon.png  logo gốc
  build.py                   build script: sync → DATA/MQL5/Experts/QuantumNeon → compile → deploy ex5
presets/QuantumNeon_<Strategy>_<Risk|Fixed>.set   16 preset (8 chiến lược × 2 chế độ lot)
ea/Gold Beaver 5.58 HandMapped/ + ea/Gold_Beaver_5.58 source.zip   source gốc tham khảo
knowledge_base/            knowledge base
(src/, server.ts, docs/, ...)  web chart AurumQuant (TradingView-style)
```

**Build:** `python ea/QuantumNeon/build.py` (MetaEditor CLI lỗi với đường dẫn có dấu cách nên script compile qua tên tạm `_qn_build.mq5` trong `DATA/MQL5/Experts/QuantumNeon`, rồi copy ex5 về repo và `DATA/MQL5/Experts/Quantum Neon v1.05.ex5`). Các `#resource "assets\\*.bmp"` chỉ resolve khi source nằm trong cây MQL5.

## 2. Chiến lược (InpStrategy enum)

| # | Tên | Gốc | Logic |
|---|---|---|---|
| 0 | **H1 Pivot Scalper (DEFAULT)** | Gold Beaver m37 "Hoggy" | 10 slot breakout đỉnh/đáy pivot H1: entry offset f0×giá, SL/TP $ cố định, expiry giờ, cooldown, trail f3% |
| 1 | **Triple Pivot Scalper** | m32 "UBS Scalp C Plus" | 3 group pivot H1/H1/M30, offset $2/$1/$1, SL $3, TP $10, trail $0.8×scale, NFP flatten |
| 2 | **Breakout Matrix** | m13 "GOLD ALL" | 6 kênh breakout đỉnh/đáy N nến M15 + 1 kênh F90 momentum; SL/TP theo % giá, expiry, BE-lock 0.15% |
| 3 | **Breakout Duo** | m15 "Combo Safe" | 2 kênh breakout (N=1100/1600, de-overlap) + 2 kênh F90 (M15/H4) |
| 4 | **Trend Pullback ATR** | Forge F1plus | H1 EMA50/100 bias + strength≥0.8; M15 pullback EMA20 reclaim (close>prevHigh); 12–20 UTC; ATR14/ATR50≥1.0; SL swing±0.25ATR; trail 2.5×ATR từ 0.5R trên nến đóng; max 96 nến; không TP cố định |
| 5 | **H1 Pivot Swing** (v1.02) | phát triển từ Hoggy | 10 pivot H1 gốc Hoggy, level xếp hàng chờ giá tới gần mới đặt pending stop (entry sớm trước level kiểu Hoggy `-f0×raw`); lọc trend H1+H4 EMA50/200 đồng thuận, lọc biến động ATR14/ATR50 ∈ [0.8, 2.5]; SL = level − 2.0×ATR(H1), TP = 4R; trail 1.5×ATR từ +1R trên nến H1 đóng; time exit 96 nến H1; tối đa 3 positions + 6 pendings; giữ position qua weekend, hủy pending từ 21:00 thứ Sáu; magic = base+60 |
| 6 | **Trend DCA** (v1.03) | thiết kế mới, dùng Exec + khung M15/H1/H4 | Bias H1+H4 EMA50/200 đồng thuận; tín hiệu nến M15 đóng: giá hồi về EMA20 (low nến trước ≤ EMA20 prev) rồi đóng cửa thuận trend trở lại trên EMA20, không quá xa EMA20 (>1.5×ATR); vào market ở tick đầu nến M15 kế tiếp; lọc ATR14/ATR50≥1.2, trend strength abs(H1 close−H1 EMA50)/H1 ATR≥0.5, phiên 13–20 UTC; DCA tối đa 5 lớp, thêm lớp khi giá đi ngược 0.35×ATR(M15) so với lớp gần nhất (lot ×1.5 mỗi lớp); mọi lớp dùng chung TP = VWAP + 1.0×ATR(M15), SL cứng = worst entry − 3.0×ATR(M15); thoát khi TP/SL (broker + virtual), trend flip (bias đổi), equity stop −5% balance, time exit 24 h, phẳng trước weekend (thứ Sáu 21:00 server); magic = base+70 |
| 7 | **UT Bot DCA** (v1.04; siết add v1.05) | thiết kế mới, dùng chung DcaEngine + Exec; công thức UT Bot khớp `ea/UTBot.pine` | **Chạy theo khung thời gian đang mở** (`_Period`): UT Bot trailing stop (ATR 22, key 4.0 — đúng mặc định `UTBot.pine`: RMA ATR(22), nLoss=4×ATR, trailing stop + tín hiệu flip `c>ts && c1<=tsPrev`) tính lại trên nến đóng của khung chart; chế độ regime (mode 2) nhập lệnh ở **mỗi nến đóng** khi giá đóng cùng phía trailing stop + bias; **tự bias khung lớn hơn**: M1→M15 (bias2 H1), M5→M30 (bias2 H4), M15→H1 (bias2 H4), M30→H4 (bias2 D1), H1→H4 (bias2 D1), H4→D1 (bias2 W1), D1→W1 (bias2 MN1), lọc EMA50/200 trên khung bias; DCA 5 lớp **chỉ thêm khi trend bias và UT regime vẫn cùng chiều basket** (v1.05: `ubDir == b.dir`, không averaging ngược trend/signal), giá đi ngược 0.5×ATR(khung bias) so với lớp gần nhất (lot ×1.0), ATR dùng từ khung bias nên tự scale theo TF; TP = VWAP + 0.8×ATR, SL cứng = worst entry − 2.0×ATR, equity stop −5% balance, time exit 4 h, phẳng trước weekend; lọc ATR14/ATR50≥1.0, phiên 12–20 UTC, spread ≤50 điểm; magic = base+70 |

## 3. Inputs (11)

| Nhóm | Input | Mặc định | Ý nghĩa |
|---|---|---|---|
| STRATEGY | `InpStrategy` | `QN_STRAT_H1_PIVOT_SCALPER` | 8 chiến lược enum (xem §2) |
| LOT & RISK | `InpLotMode` | `QN_LOT_RISK` | Fixed lot hoặc Risk % vốn/lệnh (theo khoảng SL; Trend DCA tính theo rủi ro cả basket tối đa 5 lớp) |
| | `InpFixedLot` | 0.01 | Lot cố định (lớp đầu của DCA; các lớp sau ×1.5) |
| | `InpRiskPercent` | 0.5 | % rủi ro/lệnh (compounding theo equity) |
| | `InpDailyLossPct` | 0.0 | Dừng lỗ ngày % (0=tắt): hủy pending + đóng lệnh + khóa ngày |
| | `InpMaxDrawdownPct` | 0.0 | Dừng khi DD từ đỉnh ≥ % (0=tắt) |
| EXECUTION | `InpMaxSpreadPoints` | 300 | Chặn vào lệnh khi spread vượt ngưỡng (Trend Pullback tối đa 60; Pivot Swing tối đa 80; Trend DCA tối đa 80; UT Bot DCA tối đa 50) |
| | `InpSlippagePoints` | 50 | Slippage tối đa lệnh market (đóng khẩn/guard/trend/swing/DCA) |
| | `InpMagic` | 909 | Base magic (mỗi kênh/slot/engine magic riêng base+offset; DCA base+70) |
| DASHBOARD | `InpShowDashboard` | true | HUD (live & visual tester; bỏ qua hoàn toàn ở non-visual backtest) |
| | `InpShowSignals` | true | Vẽ tín hiệu chiến lược lên chart: chip trạng thái, level, đường EMA/UT, mũi tên entry (live & visual tester) + chart theme/watermark |

Các tham số nội bộ của Trend DCA (`DC_*`) và UT Bot DCA (`UB_*`: ATR period/key, signal mode, bias mode, grid step, lot multiplier, TP/SL ATR, session, equity stop…) là hằng số `#define` trong `DcaEngine.mqh` (giống SwingEngine), không thêm input.

## 4. Kết quả backtest (Every tick based on real ticks, Execution delay 100 ms, Deposit 10 000, Risk 0.5%/lệnh, 2026.01.06→12.24, MT5 Tester)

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
  - **Triple Pivot:** 6 slot pending UBS; **Breakout Matrix/Duo:** level buy/sell của từng channel (tối đa 12 trigger); **H1 Pivot Swing:** tối đa 8 pivot level gần giá + đường H1 EMA50/EMA200 + bias H1+H4; **Trend Pullback:** đường M15 EMA20 (24 đoạn) + bias H1; **Trend DCA:** đường M15 EMA20 + AVG/TP/SL basket + thang ADD kế tiếp + bias H1+H4; **UT Bot DCA:** đường UT trailing stop 36 nến tô teal/rose theo chiều trend + AVG/TP/SL + thang ADD + trạng thái UT/bias.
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
  - **Trend DCA (v1.03)**: vào lệnh/add bằng market order qua `BL_SendMarket` (tự retry requote/price-changed tức thời 1 lần với tick mới); lỗi transient khi mở basket được thử lại trong cùng nến M15 (tối đa 5 lần, cách 1 s, vẫn kiểm tra lại spread/phiên/giá/SL/TP/lot/margin); add lỗi transient thử lại tối đa 4 lần cách 1 s rồi cooldown 30 s; sau mỗi lần add, TP/SL của **mọi** lớp được đồng bộ lại về TP/SL basket bằng `BL_ModifySLTP(..., skipVirtDefer=true)` (có backoff 2 s/ticket, bỏ qua khi giá chạm stops level — virtual check sẽ đóng basket); đóng basket theo cơ chế latch (một khi đã kích hoạt exit thì tiếp tục đóng mọi lớp mỗi tick cho tới khi flat, `BL_ClosePosition` backoff 1 s/ticket); tôn trọng `BL_TradeSessionOpen`, market-closed cooldown, `ACCOUNT_MARGIN_LEVEL ≥ 250%` khi add, `BL_MoneyOk` trước mỗi lệnh. Trong 2026 real ticks delay 100 ms: 0 lỗi thực thi; 2025: 1 lần `op=close retcode=10018(MARKET_CLOSED)` đã được latch + backoff xử lý và đóng sạch sau đó.
- **Overlay tín hiệu không đụng logic lệnh:** `QN_FxRefresh()` chỉ đọc state engine/positions/history và gọi object API; mọi gọi đặt **sau** khối xử lý chiến lược trong `OnTick`; `OnTradeTransaction` chỉ push sự kiện deal vào ring buffer nhỏ (96 phần tử) khi `InpShowSignals` bật và đang ở live/visual; lỗi tạo object không ảnh hưởng luồng lệnh. Trong non-visual backtest toàn bộ lớp này là no-op.
- **Log lỗi có kiểm soát**: `QN EXEC fail op=<stop|market|remove|modify|close> retcode=<n>(<tên>)`, tối đa 1 dòng/60 s cho cùng retcode (live dễ chẩn đoán, không spam log). Log sự kiện DCA: `QN DCA entry/add/exit trigger/basket flat ... net=...` (mỗi basket/lớp/lần thoát, phục vụ chẩn đoán và audit).
- Entry chủ yếu bằng **pending stop** (khớp tại giá đặt, ít trượt giá); SL cập nhật nhỏ/nhanh dồn vào virtual SL (chỉ sửa SL thật khi bước ≥ $0.3 và ≥10 s); backoff khi modify lỗi; lệnh market (UBS khẩn/NFP/guard/Trend/Swing/DCA) có deviation giới hạn.
- Restart an toàn: mọi vị thế/pending theo magic riêng (base+offset; Swing base+60; DCA base+70); Hoggy/UBS/Trend/Swing tự đối soát lại; **DCA dựng lại basket hoàn toàn từ positions đang mở** (số lớp, VWAP, worst entry, lot lớp đầu, thời gian mở, cờ latch/đích TP-SL) nên restart giữa basket vẫn quản lý tiếp; guard flatten bắt mọi magic trong dải base..base+80.

## 7. Live / an toàn

- Kết quả §4 là backtest trên dữ liệu 2022–2026 (2026 thuận lợi nhất) + delay 100–150 ms — luôn demo trước khi live; có thể bật `InpDailyLossPct` / `InpMaxDrawdownPct` để chặn DD.
- H1 Pivot Swing giữ vị thế qua weekend (đã kiểm chứng lỗ xấu nhất ≈ 0,5% equity mỗi lệnh trên real ticks 2025–2026, kể cả các lần giữ qua weekend), nhưng pending order luôn bị hủy từ 21:00 thứ Sáu để tránh khớp gap đầu tuần; có thể đổi `SW_WEEKEND_FLAT true` trong `SwingEngine.mqh` nếu muốn phẳng hoàn toàn trước weekend.
- UT Bot DCA (v1.05): chạy đúng theo khung thời gian đang mở, tự bias khung lớn hơn (M5→M30/H4, M1→M15/H1…), công thức khớp `UTBot.pine` (ATR 22, key 4.0); lớp DCA chỉ thêm khi UT regime + bias vẫn cùng chiều basket. Gắn chart **M5**: real ticks 2025–2026 đều dương (~4,7–5,7 lệnh/ngày; 2025 +1 022,42/PF 1.20/DD 3,71%; 2026 +833,75/PF 1.10/DD 9,46%). Đây là chiến lược phụ, tần suất cao, edge mỏng, phụ thuộc phí/spread/rebate — không thay thế H1 Pivot Scalper (chủ lực); chạy demo và theo dõi DD trước; dữ liệu real ticks ở terminal chỉ có 2025–2026.
- H1 Pivot Scalper vẫn là chiến lược chính (mặc định): v1.05 không thay đổi logic/exec; được ưu tiên hiển thị trực quan nhất trên chart (setup levels, pending, arrows, chip trạng thái) và dùng làm ảnh preview chính.
- Trend DCA: **luôn phẳng trước weekend** (đóng toàn bộ basket từ 21:00 thứ Sáu server, không mở mới từ 19:00 thứ Sáu), có hard basket SL 3×ATR sau worst entry + equity stop −5% balance + time exit 24 h + trend-flip exit; giới hạn 5 lớp, 1 basket/lúc (không hedge), margin level tối thiểu 250% khi add, lot multiplier 1.5 nằm trong ngân sách rủi ro basket nên không nổ tài khoản kiểu martingale không giới hạn. Khi tài khoản nhỏ (10 000$, lot min 0.01) base lot bị kẹp về min nên rủi ro thực mỗi basket đủ lớp ≈ 3–5% equity (xem §4); tăng `InpRiskPercent` chỉ nên làm sau khi kiểm chứng demo.
