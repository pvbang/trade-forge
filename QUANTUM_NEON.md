# Quantum Neon v1.06 — EA đa chiến lược nhẹ (XAUUSD, MT5)

> EA: **Quantum Neon** — file chính `ea/QuantumNeon/Quantum Neon v1.06.mq5` (tên file mang số phiên bản, không nhúng version vào input).
> Xây từ **code gốc Gold Beaver 5.58** (giải nén từ `ea/Gold_Beaver_5.58 source.zip`, bản gốc trong `ea/Gold Beaver 5.58 HandMapped/`) + engine **Trend Pullback ATR** của Forge (F1plus) đã tối ưu lại + strategy **H1 Pivot Swing** (v1.02) + **Trend DCA** (v1.03) + **UT Bot DCA** (v1.04) + **Iron Stops** (v1.06, port đúng logic live của EA `Iron Stops v1.18` từ 08/2026: lịch vào lệnh theo ngày + multiplier seed theo ngày + hướng M15 MACD/SAR + bracket SL/TP theo span). v1.05: làm mới HUD + chart theme + lớp vẽ tín hiệu lên chart (`SignalFx.mqh`), giữ H1 Pivot Scalper là chiến lược chủ lực; trend-aligned DCA add cho UT Bot DCA. v1.06: thêm strategy **Iron Stops** (daily schedule seed theo ngày + hướng M15 MACD/SAR + bracket SL/TP theo span) + overlay tín hiệu riêng (`IronEngine.mqh`). Ảnh logo `logo-quantum-trading-neon.png` được cắt cho avatar tròn `assets/qn_avatar*.bmp`.

## 1. Cấu trúc

```
ea/QuantumNeon/
  Quantum Neon v1.06.mq5     EA chính (9 chiến lược enum, 11 input, guard, timer tối ưu)
  Quantum Neon v1.06.ex5     bản compile sẵn
  Exec.mqh                   thực thi lệnh: pre-validate, retry/backoff, virtual SL/TP, lot sizing
  CoreEngine.mqh             breakout channels + F90 (port Gold Beaver) + retry cửa sổ ngắn
  ScalpEngine.mqh            H1 Pivot Scalper (Hoggy) + Triple Pivot Scalper (UBS)
  TrendEngine.mqh            Trend Pullback ATR (Forge F1plus) + retry cùng nến
  SwingEngine.mqh            H1 Pivot Swing (v1.02) — pivot Hoggy + trend/vol filter + ATR SL/TP/trail
  DcaEngine.mqh              DCA basket engine dùng chung: Trend DCA (v1.03, bias H1+H4, pullback M15) + UT Bot DCA (v1.04, UT Bot trên khung đang mở, auto bias khung lớn hơn)
  IronEngine.mqh             Iron Stops (v1.06): lịch vào lệnh theo ngày (công thức ngày + offset server), multiplier seed theo ngày, hướng M15 MACD/SAR, SL/TP theo span, aged exit
  Dash.mqh                   HUD CCanvas v1.05 (typography nhỏ gọn, card AA, avatar gradient ring, sparkline, chip thu gọn) + chart theme + watermark
  SignalFx.mqh               lớp vẽ tín hiệu lên chart (native object, throttle 2.5 Hz, chạy sau logic, chỉ live/visual; v1.06 thêm builder Iron Stops)
  assets/qn_avatar.bmp       avatar 40×40 (HUD lớn)
  assets/qn_avatar_s.bmp     avatar 32×32 (HUD thu gọn)
  assets/qn_toggle_open.bmp  nút thu gọn 24×24 (dấu −)
  assets/qn_toggle_min.bmp   nút mở rộng 24×24 (dấu +)
  assets/qn_logo.bmp         logo 56×56 cũ (không còn #resource, giữ tham khảo)
  logo-quantum-trading-neon.png  logo gốc
  build.py                   build script: sync → DATA/MQL5/Experts/QuantumNeon → compile → deploy ex5
presets/QuantumNeon_<Strategy>_<Risk|Fixed>.set   18 preset (9 chiến lược × 2 chế độ lot)
ea/Gold Beaver 5.58 HandMapped/ + ea/Gold_Beaver_5.58 source.zip   source gốc tham khảo
ea/IronStop/               EA gốc tham khảo (Iron Stops v1.18.ex5 + set; file .mq5 kèm theo là bản demo giả định, không phải source gốc)
knowledge_base/            knowledge base
(src/, server.ts, docs/, ...)  web chart AurumQuant (TradingView-style)
```

**Build:** `python ea/QuantumNeon/build.py` (MetaEditor CLI lỗi với đường dẫn có dấu cách nên script compile qua tên tạm `_qn_build.mq5` trong `DATA/MQL5/Experts/QuantumNeon`, rồi copy ex5 về repo và `DATA/MQL5/Experts/Quantum Neon v1.06.ex5`). Các `#resource "assets\\*.bmp"` chỉ resolve khi source nằm trong cây MQL5.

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
| 8 | **Iron Stops** (v1.06) | port đúng logic live của EA thương mại `Iron Stops v1.18.ex5` từ 08/2026 (đã dịch ngược & đối chiếu 95/95 lệnh; xem §8) | **M30, vào 1 lệnh market/ngày theo lịch seed từ ngày** (độc lập khung chart đang mở): `clock = giờ server − offset` (180′ mùa hè / 120′ mùa đông theo US DST), `D = ngày(clock)`, `target = ((yy%100)*365 + mon*31 + 5377 + day)*73 % 1440` làm tròn bội 30; khi mở nến M30 trùng phút `clock == target` (tự xử lý rollover sang sáng hôm sau) → xác định `(slm,tpm)` từ seed ngày `rng=(Y+M+D+5377)*214013+2531011`: `tp = {1,1,1,1,2,2,2,4,5}[(rng>>16 & 32767)%9]`, bước RNG kế tiếp chọn `sl = tp1:1/3, tp2:3/4, tp4:4, tp5:1`; hướng từ M15 MACD(12,26,9) main/signal + SAR(0.02,0.2) shift 1 theo quy tắc 3-pass gốc (`buy = signal<main && main<0`, `sell = main<signal && main>0`, pass 0 lọc SAR, pass 1 MACD, pass 2 SAR); `span = trung bình (High−Low)` 8 nến M30 shift 2..9; `SL = open − dir×slm×span`, `TP = open + dir×tpm×span`; tối đa 3 vị thế đồng thời (EA gốc không giới hạn, quan sát tối đa 2); không trailing/partial; thoát thêm bằng **aged exit** gốc (>12 h, đang lãi, adverse-excursion M15 > 75% tuổi lệnh); gap guard (>2.5 h), spread ≤80 điểm, giữ qua weekend; nến 01:00 bị bỏ qua do market-closed; **bộ lọc robustness v1.06b (bật mặc định, xem §8.4):** chỉ vào lệnh khi H4 EMA50/200 cùng hướng, bỏ giờ server 00:00–01:59 (rollover/kém thanh khoản), bỏ khi span < 0,14% giá (biến động thấp); magic = base+75 |

## 3. Inputs (11)

| Nhóm | Input | Mặc định | Ý nghĩa |
|---|---|---|---|
| STRATEGY | `InpStrategy` | `QN_STRAT_H1_PIVOT_SCALPER` | 9 chiến lược enum (xem §2; Iron Stops = `8`) |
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

Các tham số nội bộ của Trend DCA (`DC_*`), UT Bot DCA (`UB_*`: ATR period/key, signal mode, bias mode, grid step, lot multiplier, TP/SL ATR, session, equity stop…) và Iron Stops (`IRON_*`: max positions, spread cap, gap guard, aged exit, `IRON_H4_TREND`, `IRON_SKIP_HOURS`, `IRON_MIN_SPAN_PCT`) là hằng số `#define` trong `DcaEngine.mqh` / `IronEngine.mqh` (giống SwingEngine), không thêm input.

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
| **Iron Stops (v1.06b)** | 109 | +1 456,51 | 1.85 | 67.89% | 2.21% |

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
  - **Triple Pivot:** 6 slot pending UBS; **Breakout Matrix/Duo:** level buy/sell của từng channel (tối đa 12 trigger); **H1 Pivot Swing:** tối đa 8 pivot level gần giá + đường H1 EMA50/EMA200 + bias H1+H4; **Trend Pullback:** đường M15 EMA20 (24 đoạn) + bias H1; **Trend DCA:** đường M15 EMA20 + AVG/TP/SL basket + thang ADD kế tiếp + bias H1+H4; **UT Bot DCA:** đường UT trailing stop 36 nến tô teal/rose theo chiều trend + AVG/TP/SL + thang ADD + trạng thái UT/bias; **Iron Stops (v1.06):** level entry `BUY/SELL lot` + `SL`/`TP` của vị thế đang mở (tối đa 4), khi flat hiển thị bracket của tín hiệu gần nhất dạng chấm (`SIG SL`/`SIG TP`, trong 12 h) và chip trạng thái `LONG 0.01 · RR 1.66` / `SIGNAL ▲ · RR 1.25` / `NEXT 14:30 · M15 MACD`.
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
  - **Iron Stops (v1.06)**: đánh giá 1 lần/nến M30 (khi `iTime(PERIOD_M30,0)` đổi): nếu phút `clock` (giờ server trừ offset DST) trùng `target(ngày clock)` thì tính `(slm,tpm)` từ seed ngày + hướng từ iMACD/iSAR M15 shift 1 (quy tắc 3-pass gốc), rồi vào **market** qua `BL_SendMarket` (retry requote tức thời 1 lần) tại tick đầu nến M30 với SL/TP gắn sẵn; freshness guard bỏ qua nếu tick đầu nến đến muộn >60 s; kiểm tra `BL_TradeSessionOpen`, market-closed cooldown, spread ≤ 80 điểm, gap guard, tối đa 3 vị thế, `BL_MoneyOk`; lot qua `BL_LotForOrder` (Fixed/Risk% của QN); đóng bằng bracket TP/SL của broker hoặc aged exit qua `BL_ClosePosition`; guard `InpDailyLossPct`/`InpMaxDrawdownPct` flatten cả magic base+75; restart an toàn (state tính lại từ giờ server, không có pending/DB).
  - **Trend DCA (v1.03)**: vào lệnh/add bằng market order qua `BL_SendMarket` (tự retry requote/price-changed tức thời 1 lần với tick mới); lỗi transient khi mở basket được thử lại trong cùng nến M15 (tối đa 5 lần, cách 1 s, vẫn kiểm tra lại spread/phiên/giá/SL/TP/lot/margin); add lỗi transient thử lại tối đa 4 lần cách 1 s rồi cooldown 30 s; sau mỗi lần add, TP/SL của **mọi** lớp được đồng bộ lại về TP/SL basket bằng `BL_ModifySLTP(..., skipVirtDefer=true)` (có backoff 2 s/ticket, bỏ qua khi giá chạm stops level — virtual check sẽ đóng basket); đóng basket theo cơ chế latch (một khi đã kích hoạt exit thì tiếp tục đóng mọi lớp mỗi tick cho tới khi flat, `BL_ClosePosition` backoff 1 s/ticket); tôn trọng `BL_TradeSessionOpen`, market-closed cooldown, `ACCOUNT_MARGIN_LEVEL ≥ 250%` khi add, `BL_MoneyOk` trước mỗi lệnh. Trong 2026 real ticks delay 100 ms: 0 lỗi thực thi; 2025: 1 lần `op=close retcode=10018(MARKET_CLOSED)` đã được latch + backoff xử lý và đóng sạch sau đó.
- **Overlay tín hiệu không đụng logic lệnh:** `QN_FxRefresh()` chỉ đọc state engine/positions/history và gọi object API; mọi gọi đặt **sau** khối xử lý chiến lược trong `OnTick`; `OnTradeTransaction` chỉ push sự kiện deal vào ring buffer nhỏ (96 phần tử) khi `InpShowSignals` bật và đang ở live/visual; lỗi tạo object không ảnh hưởng luồng lệnh. Trong non-visual backtest toàn bộ lớp này là no-op.
- **Log lỗi có kiểm soát**: `QN EXEC fail op=<stop|market|remove|modify|close> retcode=<n>(<tên>)`, tối đa 1 dòng/60 s cho cùng retcode (live dễ chẩn đoán, không spam log). Log sự kiện DCA: `QN DCA entry/add/exit trigger/basket flat ... net=...` (mỗi basket/lớp/lần thoát, phục vụ chẩn đoán và audit).
- Entry chủ yếu bằng **pending stop** (khớp tại giá đặt, ít trượt giá); SL cập nhật nhỏ/nhanh dồn vào virtual SL (chỉ sửa SL thật khi bước ≥ $0.3 và ≥10 s); backoff khi modify lỗi; lệnh market (UBS khẩn/NFP/guard/Trend/Swing/DCA) có deviation giới hạn.
- Restart an toàn: mọi vị thế/pending theo magic riêng (base+offset; Swing base+60; DCA base+70); Hoggy/UBS/Trend/Swing tự đối soát lại; **DCA dựng lại basket hoàn toàn từ positions đang mở** (số lớp, VWAP, worst entry, lot lớp đầu, thời gian mở, cờ latch/đích TP-SL) nên restart giữa basket vẫn quản lý tiếp; guard flatten bắt mọi magic trong dải base..base+80.

## 7. Live / an toàn

- Kết quả §4 là backtest trên dữ liệu 2022–2026 (2026 thuận lợi nhất) + delay 100–150 ms — luôn demo trước khi live; có thể bật `InpDailyLossPct` / `InpMaxDrawdownPct` để chặn DD.
- H1 Pivot Swing giữ vị thế qua weekend (đã kiểm chứng lỗ xấu nhất ≈ 0,5% equity mỗi lệnh trên real ticks 2025–2026, kể cả các lần giữ qua weekend), nhưng pending order luôn bị hủy từ 21:00 thứ Sáu để tránh khớp gap đầu tuần; có thể đổi `SW_WEEKEND_FLAT true` trong `SwingEngine.mqh` nếu muốn phẳng hoàn toàn trước weekend.
- Iron Stops (v1.06b): gắn được lên bất kỳ khung chart nào (tín hiệu luôn tính trên M30/M15/H4; khung chart chỉ để quan sát). Baseline tái hiện 1:1 logic live EA gốc 08–12/2026; bản mặc định thêm bộ lọc H4 trend + skip giờ 00–01 + span ≥0,14% giá: dương ở cả 2024/2025/2026/08–12 (PF 1.28/1.09/1.85/2.43, DD 3–3.9%), nhưng vẫn là chiến lược phụ, 2024–2025 edge mỏng (PF 1.09–1.28) → chạy demo/theo dõi DD, cân nhắc bật `InpDailyLossPct`/`InpMaxDrawdownPct`; magic base+75. Chu kỳ lịch dùng offset server 180′/120′ theo US DST (đúng Vantage/XAUUSD+ và giả định của EA gốc; broker server khác múi giờ cần chỉnh QN_IronOffsetMin).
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
