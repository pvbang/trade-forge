# Quantum Neon v1.01 — EA đa chiến lược nhẹ (XAUUSD, MT5)

> EA: **Quantum Neon** — file chính `ea/QuantumNeon/Quantum Neon v1.01.mq5` (tên file mang số phiên bản; khi lên bản mới chỉ cần đổi tên file kiểu `Quantum Neon v1.02.mq5`, không nhúng version vào input).
> Xây từ **code gốc Gold Beaver 5.58** (giải nén từ `ea/Gold_Beaver_5.58 source.zip`, bản gốc trong `ea/Gold Beaver 5.58 HandMapped/`) + engine **Trend Pullback ATR** của Forge (F1plus) đã tối ưu lại. Dashboard neon dùng logo `logo-quantum-trading-neon.png` → `ea/QuantumNeon/assets/qn_logo.bmp`.

## 1. Cấu trúc

```
ea/QuantumNeon/
  Quantum Neon v1.01.mq5     EA chính (5 chiến lược enum, 10 input, guard, timer tối ưu)
  Quantum Neon v1.01.ex5     bản compile sẵn
  Exec.mqh                   thực thi lệnh, lot sizing, virtual SL/TP deferral, backoff
  CoreEngine.mqh             breakout channels + F90 (port Gold Beaver)
  ScalpEngine.mqh            H1 Pivot Scalper (Hoggy) + Triple Pivot Scalper (UBS)
  TrendEngine.mqh            Trend Pullback ATR (Forge F1plus)
  Dash.mqh                   HUD neon CCanvas (bo góc, glow, logo, risk bars) + chart theme
  assets/qn_logo.bmp         logo 56×56 cho #resource
  logo-quantum-trading-neon.png  logo gốc
  build.py                   build script: sync → DATA/MQL5/Experts/QuantumNeon → compile → deploy ex5
presets/QuantumNeon_<Strategy>_<Risk|Fixed>.set   10 preset (5 chiến lược × 2 chế độ lot)
ea/Gold Beaver 5.58 HandMapped/ + ea/Gold_Beaver_5.58 source.zip   source gốc tham khảo
knowledge_base/            knowledge base
(src/, server.ts, docs/, ...)  web chart AurumQuant (TradingView-style)
```

**Build:** `python ea/QuantumNeon/build.py` (MetaEditor CLI lỗi với đường dẫn có dấu cách nên script compile qua tên tạm `_qn_build.mq5` trong `DATA/MQL5/Experts/QuantumNeon`, rồi copy ex5 về repo và `DATA/MQL5/Experts/Quantum Neon v1.01.ex5`). Logo `#resource "assets\\qn_logo.bmp"` chỉ resolve khi source nằm trong cây MQL5.

## 2. Chiến lược (InpStrategy enum)

| # | Tên | Gốc | Logic |
|---|---|---|---|
| 2 | **H1 Pivot Scalper (DEFAULT)** | Gold Beaver m37 "Hoggy" | 10 slot breakout đỉnh/đáy pivot H1: entry offset f0×giá, SL/TP $ cố định, expiry giờ, cooldown, trail f3% |
| 3 | **Triple Pivot Scalper** | m32 "UBS Scalp C Plus" | 3 group pivot H1/H1/M30, offset $2/$1/$1, SL $3, TP $10, trail $0.8×scale, NFP flatten |
| 0 | **Breakout Matrix** | m13 "GOLD ALL" | 6 kênh breakout đỉnh/đáy N nến M15 + 1 kênh F90 momentum; SL/TP theo % giá, expiry, BE-lock 0.15% |
| 1 | **Breakout Duo** | m15 "Combo Safe" | 2 kênh breakout (N=1100/1600, de-overlap) + 2 kênh F90 (M15/H4) |
| 4 | **Trend Pullback ATR** | Forge F1plus | H1 EMA50/100 bias + strength≥0.8; M15 pullback EMA20 reclaim (close>prevHigh); 12–20 UTC; ATR14/ATR50≥1.0; SL swing±0.25ATR; trail 2.5×ATR từ 0.5R trên nến đóng; max 96 nến; không TP cố định |

## 3. Inputs (10)

| Nhóm | Input | Mặc định | Ý nghĩa |
|---|---|---|---|
| STRATEGY | `InpStrategy` | `QN_STRAT_H1_PIVOT_SCALPER` | 5 chiến lược enum |
| LOT & RISK | `InpLotMode` | `QN_LOT_RISK` | Fixed lot hoặc Risk % vốn/lệnh (theo khoảng SL) |
| | `InpFixedLot` | 0.01 | Lot cố định |
| | `InpRiskPercent` | 0.5 | % rủi ro/lệnh (compounding theo equity) |
| | `InpDailyLossPct` | 0.0 | Dừng lỗ ngày % (0=tắt): hủy pending + đóng lệnh + khóa ngày |
| | `InpMaxDrawdownPct` | 0.0 | Dừng khi DD từ đỉnh ≥ % (0=tắt) |
| EXECUTION | `InpMaxSpreadPoints` | 300 | Chặn vào lệnh khi spread vượt ngưỡng (Trend Pullback dùng tối đa 60) |
| | `InpSlippagePoints` | 50 | Slippage tối đa lệnh market (đóng khẩn/guard/trend) |
| | `InpMagic` | 909 | Base magic (mỗi kênh/slot magic riêng base+offset) |
| DASHBOARD | `InpShowDashboard` | true | HUD neon + chart theme neon (chỉ live & visual tester) |

## 4. Kết quả (real ticks + delay 100 ms + Risk 0.5%/lệnh, 2026.01.06→12.24, MT5 Tester)

| Chiến lược | Lệnh | Net (compounding) | PF | WR | EqDD |
|---|---|---|---|---|---|
| **H1 Pivot Scalper** (default) | 800 | **+11.607%** | 6.81 | 84.4% | 8.72% |
| Triple Pivot Scalper | 1.195 | +1.471,6% | 3.05 | 79.5% | 4.38% |
| Breakout Matrix | 716 | +227,9% | 3.13 | 87,2% | 13,21% |
| Breakout Duo | 273 | +33,64% | 4.86 | 91,9% | 2,33% |
| Trend Pullback ATR | 106 | +32,38% | 2.59 | 50,0% | 2,80% |

Các mode Gold Beaver khác đều đã đo cùng điều kiện và kém hơn (Dual Breakout +25,3%; HiWR v2 +21,1%; HiWR +15,7%; F90 Twin +9,4%; F90 Dual +4,7%; Duo Plus +34,0%; Beast +106% PF2.2; Triple Breakout +90% PF2.18; Legacy +91,9% PF2.54) → không đưa vào EA.

Parity logic gốc (fixed lot 0.01, không delay, M1 2026): Breakout Matrix 711 lệnh PF5.76 (gốc 712/5.76); Breakout Duo 274/7.44 (gốc 275/7.43); H1 Pivot 710/19.73 (gốc 711/19.62); Triple Pivot 1189/5.89 (gốc 1190/6.01); Trend Pullback 105 lệnh +32,98% PF2.65 WR50,48% (Forge v007: 105/+32,82%/2.66/50,48%).

## 5. Dashboard & tối ưu hiệu năng (v1.01)

- **Làm mới HUD theo thời gian thực, tối đa 1 lần/60 giây** (không vẽ theo tick): `EventSetTimer(15)` (cùng nhịp heartbeat của Gold Beaver core) → `OnTimer` chỉ gọi `QN_UpdateDash + Render` khi `GetMicrosecondCount() − g_lastDashUs ≥ 60 s`. Dùng `GetMicrosecondCount()` (đã kiểm chứng chạy theo thời gian thực trong Tester) thay vì thời gian mô phỏng vì visual tester tua nhanh ~100×, còn `GetTickCount64()` bị đóng băng trong Tester. Không có bất kỳ xử lý HUD nào trong `OnTick`.
- **Tạo canvas bền bỉ lúc khởi động**: nếu lần vẽ đầu thất bại (chart visual chưa sẵn sàng), chỉ thử lại tối đa 1 lần/giây thực và không tiêu tốn ngân sách 60 s cho tới khi canvas tạo thành công.
- **Không có HUD và không có timer trong backtest không-visual cho Scalper/Trend** (không cần heartbeat): backtest nhanh, kết quả không đổi. Core modes giữ timer 15 s cho heartbeat (bucket 15 s).
- **Chart theme neon** áp 1 lần trong `OnInit` khi bật dashboard (live/visual): nền `#070B1C`, nến tăng `#00E5A0`, nến giảm `#FF4D7A`, lưới `#101A3C`, bid line cyan, ask line hồng; khôi phục màu gốc trong `OnDeinit`. Không tốn chi phí mỗi tick.
- HUD neon: panel bo góc có viền glow + gradient line, tile logo phát sáng, tiêu đề glow, pill phiên bản `v1.01`, pill trạng thái có chấm nhấp nháy, 3 thẻ metric bo góc (EQUITY / DAY P&L / DD TODAY), card POSITIONS, 2 thanh rủi ro (DAILY LOSS BUDGET / MAX DRAWDOWN) + footer.
- **Nút minimize/expand** (góc trên-phải HUD, `OBJ_BUTTON` xử lý qua `OnChartEvent(CHARTEVENT_OBJECT_CLICK)`): bấm `−` thu gọn thành thanh ngang 448×72 (logo, tên + version, chiến lược, trạng thái, equity + % ngày), bấm `+` phóng to lại; mỗi lần bấm cập nhật số liệu mới và vẽ lại ngay. Nút được tạo lại sau canvas để luôn nằm trên cùng; tooltip mặc định của object bị tắt.
- Ảnh kiểm chứng trong Strategy Tester Visual: `ea/QuantumNeon/dashboard_preview.png` (đầy đủ) và `ea/QuantumNeon/dashboard_preview_compact.png` (thu gọn).

## 6. Live / an toàn

- Entry chủ yếu bằng **pending stop** (khớp tại giá đặt, ít trượt giá); SL cập nhật nhỏ/nhanh dồn vào virtual SL (chỉ sửa SL thật khi bước ≥ $0.3 và ≥10s); backoff khi modify lỗi; lệnh market (UBS khẩn/NFP/guard/Trend) có deviation giới hạn.
- Restart an toàn: mọi vị thế/pending theo magic riêng (base+offset); Hoggy/UBS/Trend tự đối soát lại.
- Kết quả §4 là backtest trên dữ liệu 2026 (năm thuận lợi) + delay 100 ms — luôn demo trước khi live; có thể bật `InpDailyLossPct` / `InpMaxDrawdownPct` để chặn DD.
