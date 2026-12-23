# RESEARCH — Hành trình nghiên cứu & thiết kế Forge EA (XAUUSD)

Ngày: 2026-12-23 · Nguồn dữ liệu: MT5 VantageMarkets-Live 19, `XAUUSD+`, History Center.

---

## 1. Tóm tắt điều hành

- Đã tiêu hóa toàn bộ **55 file `knowledge_base/`** (Price Action, SMC/ICT, Key Level/SNR, Order Block/FVG, Liquidity Sweep, session trading) thành `research/knowledge_matrix.md` (4 bảng theo tác giả + Consensus/Contradictions).
- Đã kiểm toán **45 mục trong `ea/`** thành `research/ea_audit.md` (pattern tốt vs lỗi hệ thống như hardcode FOK → retcode 10030, thiếu stops-level check, lookahead shift 0, không SL, Sleep/WebRequest nặng…). Không sửa bất kỳ file nào trong `knowledge_base/` hay `ea/` gốc.
- Khảo sát vi cấu trúc XAUUSD trên dữ liệu M15 2022–2026 (117k nến) và D1/H1 2019–2026: đặc điểm phiên, spread theo năm, swap qua đêm, volatility clustering.
- Hình thành và kiểm chứng nhiều luận điểm; **kết quả cuối**: 1 chiến lược **F1 Trend Pullback + ATR Trailing** đạt KPI chính trên Dev / Val / OOS / WFA (2026 real ticks) và dương qua nhiều năm (mô phỏng M15 có swap); các hướng khác (ORB, sweep thuần, RSI fade, Donchian, drift) bị loại có bằng chứng.
- Phát hiện & sửa một lỗi phương pháp nghiêm trọng trong mô phỏng offline (múi giờ), ghi lại đầy đủ để tránh lặp lại.

---

## 2. Tri thức từ `knowledge_base/` — Điều gì được dùng, điều gì bị loại

### 2.1 Nguyên lý đồng thuận (độ tin cậy cấu trúc cao, ưu tiên thử)
1. **Thanh khoản là mục tiêu**: giá quét đỉnh/đáy swing, đỉnh/đáy phiên, Equal H/L trước khi đảo chiều hoặc tiếp diễn (xuất hiện ở hầu hết file Yoshi/Miền Trung/NNH).
2. **HTF xác định bias, LTF tìm entry**: cặp H1→M15, H4→M15, Daily→H1… được nhắc lặp lại.
3. **Xác nhận bằng thân nến đóng cửa**, không đuổi breakout; chờ hồi về vùng giá trị (EMA/FVG/OB).
4. **Chỉ dùng vùng/level "first touch"** chưa bị khai thác.
5. **R:R tối thiểu ≥ 2**, SL ngoài cấu trúc, ưu tiên phiên London–NY, tránh phiên Á mỏng/tin mạnh.
6. **Risk-first**, rủi ro cố định mỗi lệnh, kỷ luật journaling.

### 2.2 Mâu thuẫn được chuyển thành thí nghiệm A/B
| Mâu thuẫn | Thí nghiệm | Kết quả |
|---|---|---|
| Limit tại POI vs chờ xác nhận nến LTF | F2 sweep `ConfirmDir` on/off | Xác nhận thân nến làm PF giảm mạnh (0.84 vs 1.15–1.24) trên M15 → không dùng cho F2; với F1 (pullback xu hướng) xác nhận reclaim đóng cửa là cốt lõi của edge |
| SL sát cấu trúc vs SL ATR | `SlBufAtr` 0.1–0.75 | Plateau rộng quanh 0.25; buffer quá lớn (>0.5) giảm PF |
| TP cố định vs trailing cấu trúc/ATR | RR 2–4 cố định vs ATR trail 0–1R × 2–3 ATR | **Trailing vượt trội rõ** (PF 1.27 → 1.49 offline; AvgR 0.14 → 0.24); quyết định giữ trailing, bỏ TP cố định cho F1 |
| Trailing sớm vs giữ TP cứng | trail start 0/0.5/1.0/1.5R | Plateau 0.5–1.0R; chọn 0.5R để kiểm soát DD |
| Chỉ London vs cả NY overlap | Session 7–12 vs 7–20 vs 12–20 UTC | Với UTC đúng: London-only PF ~0.84–1.08 (âm/không ổn định), **NY 12–20 UTC là nơi edge tập trung** (PF 1.37–1.49) |
| Wick BOS hợp lệ hay không | F2 `MinWickRatio` 0 vs 0.35 | Yêu cầu wick làm giảm số tín hiệu và PF; không hiệu quả |

### 2.3 Điều chỉnh từ audit `ea/`
- Học cách kiểm tra `SYMBOL_TRADE_STOPS_LEVEL`, `SymbolInfoInteger` trước khi modify, `OrderCalcMargin`, guard tách khỏi signal (VuTruEA), kiến trúc module, virtual SL promote (Gold Beaver), risk + stops-level + margin (Virtual_Straddle).
- Tránh các lỗi đã gặp trong `ea/`: hardcode FOK (`EA1–EA5`, Nas Hunter), lookahead shift 0 (FirstFVG, My AI Gold, The Invincible repaint), đóng nhầm magic khác (PRO_ONE), không SL (Goldfarm1, Smart_Money), `Sleep` dài trong tick.

---

## 3. Đặc điểm thị trường XAUUSD đo được (dữ liệu MT5)

- **Năm 2026 rất biến động**: đỉnh ~$5599 (Q1), đáy ~$3427, đóng ~$3619 (-16% năm); tháng ±10–13% thường xuyên; đây là các regime trend rõ.
- **Phiên (UTC)**: M15 range trung bình cao nhất tại 12–16 UTC (London–NY overlap / US data + open: $12–16/bar), thấp nhất tại 00–06 UTC và sát rollover ($7–9). Đỉnh hoạt động server 15–18h.
- **Spread**: real ticks 2026 ~8–12 points (median 8–10); giãn ~12 tại rollover. Dữ liệu Model=1 lịch sử có spread bất thường (2022 median 1 pt, 2023 median 18 pts) → chỉ tin cậy cho 2026 real ticks.
- **Swap** (từ report MT5 thực tế): buy vàng ~-66.9 USD/lot/đêm (thứ Tư ×3), sell vàng ~+29.5 USD/lot/đêm. Giữ qua đêm là một chi phí đáng kể — phải mô hình hóa trong mô phỏng và tính vào thiết kế exit.
- **Holiday**: thứ Sáu lễ Mỹ (19/06, 03/07/2026) đóng sớm 19:45 server → 1 lệnh giữ qua cuối tuần 3 ngày trong backtest, lỗ -2.0R do gap.

---

## 4. Nhật ký các hướng đã thử

| # | Giả thuyết | Cách kiểm | Kết quả | Quyết định |
|---|---|---|---|---|
| H1 | F1 Trend pullback H1 bias + M15 EMA20 reclaim, TP cố định rr2–3, BE 1R | Offline M15 2026 Dev | Với UTC sai ban đầu PF cao ảo; sửa UTC: PF 1.09–1.24 | Cải tiến sang trailing |
| H2 | F1 + ATR trailing (bỏ TP cố định) | Offline multi-year 2022–2026d | **PF 1.37 base; 1.49–1.53 có lọc**; dương cả 5 năm | **CHỌN** |
| H3 | F2 Asian/PD/London H-L sweep reversal, confirm/non-confirm, fixed/trail | Offline multi-year | Asian trail PF 1.33 (MDD 11%); PD fixed PF 1.24; confirm làm hỏng edge | Giữ module, tắt default |
| H4 | F3 London ORB (07:00–07:30 UTC) | Offline 2026 + M15/M1 | PF 0.86–1.00 mọi biến thể | Loại khỏi default |
| H5 | Asian range breakout momentum | Offline multi-year | 2022–25 ~0/âm; 2025–26 mới dương | Loại |
| H6 | RSI(14) extreme fade (M15) | Offline multi-year | PF ~1.0–1.1, không ổn định | Loại |
| H7 | Big-bar (>2ATR) fade; 3-bar momentum | Offline multi-year | Không ổn định | Loại |
| H8 | Donchian/EMA cross + ATR trail | Offline multi-year | PF 1.02–1.13, MDD 18–46% | Loại |
| H9 | Late-day drift long 20:45→21:15 UTC | Offline multi-year có swap | Năm 2022 mean net âm; chỉ tốt 2025–26 | Loại |
| H10 | Tick-level BE 1R + trail 1.5R/2ATR trên EA thực | MT5 Dev | PF 0.94 vs sim 1.59 → tick-level BE cắt winner | Bỏ BE sớm; trailing trên nến đóng |
| H11 | F1 có lọc ATR-ratio ≥0.8 + H1 strength ≥0.5 | Offline + MT5 | PF 1.49; MT5 Dev/Val/OOS đạt KPI | **CHỐT (frozen)** |
| H12 | Skip hour 16 UTC | Offline +0.04 PF | Cải thiện nhỏ, rủi ro overfit giờ | Không đưa vào EA |

---

## 5. Lỗi phương pháp & bài học

1. **Lỗi UTC trong `research_sim.py`**: dùng `datetime.timestamp()` trên datetime naive theo local time (UTC+7) khiến mọi timestamp lệch 7 giờ; các "edge" sweep/ORB ban đầu là ảo. Đã sửa bằng trừ offset server trực tiếp (`t - 2/3h`), mọi kết luận cũ bị vô hiệu hóa. Bài học: luôn đối chiếu simulator với EA thật trên cùng tập lệnh (overlap check) trước khi tin kết quả.
2. **`.set` không BOM**: `clean_set` decode sai khi file nguồn UTF-8/UTF-16LE không BOM → set rỗng → EA chạy mặc định. Sửa `decode_text`.
3. **Guard ngưỡng 0**: hiểu nhầm "0 = tắt" trong khi `loss >= 0` luôn đúng → khoá mọi entry. Sửa: ngưỡng ≤ 0 = tắt.
4. **Swap/commission/spread**: sim đầu tiên bỏ qua swap; sau khi thêm swap (-66.9/+29.5 per lot/night, thứ Tư ×3), PF thực tế giảm (~0.07–0.1 PF). Luôn mô hình hóa chi phí trước khi kết luận.
5. **Trailing trên tick vs nến đóng**: tick-level cập nhật nhiều lần làm SL bị siết quá sớm; chuyển sang cập nhật trên nến đóng khớp với nghiên cứu và ổn định hơn.
6. **Khớp simulator ↔ EA**: sau khi sửa UTC + đồng bộ quy tắc, 120/143 lệnh Dev trùng thời điểm vào lệnh; sai khác còn lại do tick thực tế và thứ tự xử lý lệnh trong ngày.

---

## 6. Kiến trúc cuối cùng (vì sao chọn)

- **Tier 1 Single-Entry** theo thứ bậc PROMPT: 1 vị thế/lệnh, SL cứng, trailing ATR, không martingale/grid.
- **F1 Trend Pullback + ATR Trailing**:
  - Bias H1 (close > EMA50 > EMA100, EMA50 dốc theo hướng, độ mạnh |close−EMA50|/ATR_H1 ≥ 0.5).
  - Entry M15: nến trước chạm/vượt EMA20, nến hiện tại reclaim (close>open hướng trend, close vượt EMA20, close vượt high/low nến trước), không quá xa EMA20 (≤1.5 ATR), ATR/ATR50 ≥ 0.8, giờ UTC 12–20.
  - SL: swing 2 nến ± 0.25 ATR; Exit: trailing 2.0×ATR từ +0.5R (cập nhật nến đóng), time-exit 96 nến; không BE, không TP cố định.
  - Sizing: % rủi ro trên min(balance, equity), làm tròn xuống step, kiểm tra margin.
- **Portfolio Tier 2**: không ghép F2/F3 vì bằng chứng yếu/không đều; giữ module trong code để nghiên cứu tiếp.
- **Live/FTMO**: AccountGuard (soft 3.5 / hard 4.0 / overall 7.5 / profit target 10% hoặc 5%), RolloverBlackout 21–23 UTC, NewsBlackout CSV, weekend close tùy chọn, filling mode động Không phụ thuộc API mạng; ghi rõ giới hạn.

---

## 7. Giới hạn & rủi ro trung thực

- Dữ liệu real ticks chỉ có **~1 năm (2026)**; Dev 8 tháng, Val 2 tháng (24 lệnh), OOS 1.5 tháng (27 lệnh) → mẫu OOS nhỏ.
- Multi-year Model=1 2022–2025: 820 lệnh, PF 1.24–1.27 mỗi năm, dương cả 4 năm nhưng MDD 12% @0.5% risk; **2019–2021 âm (PF 0.80–0.93)** — edge không hoạt động trong regime ít biến động/trend chậm thời kỳ đó, và spread lịch sử Model=1 không đáng tin (2022 1pt vs 2023 18pts). Kết luận trung thực: chiến lược phù hợp regime vàng biến động cao hiện đại (2022+, đặc biệt 2026), không phải "viên đạn bạc" mọi chu kỳ.
- Chi phí thực tế (swap/commission/spread) đã mô hình hóa nhưng slippage/gap bất thường vẫn xảy ra (01 lệnh -1.93R do gap 1 giây; 01 lệnh -2.01R qua cuối tuần).
- Backtest không có lịch tin vĩ mô đầy đủ → NewsBlackout cần file CSV khi live.
- Model=1 2026 full-year (196 lệnh, PF 1.79) khớp Model=4 (194 lệnh, PF 1.73) xác nhận không có lookahead/lệ thuộc mô hình tick.
- Phiên bản hiện tại là Single-Engine; chưa đạt Tier 2 portfolio do thiếu engine thứ 2 đủ mạnh & độc lập.

---

## 8. Vòng nghiên cứu bổ sung (Phase 4b) — đào sâu KB, R:R linh hoạt & mục tiêu lợi nhuận cao

**Phản hồi người dùng dẫn đến vòng này:** cần hội quán sâu hơn toàn bộ tri thức KB/EA, không cứng nhắc R:R (có thể SL gần–TP xa hoặc TP gần–SL xa tùy cấu trúc/setup), và mục tiêu lợi nhuận cao với sẵn sàng chấp nhận DD tới 50% cho tài khoản cá nhân.

### 8.1 Đọc sâu hơn KB → danh sách giả thuyết bổ sung đã kiểm chứng bằng lab thống kê
Xây dựng `tools/research_lab.py` (simulator linh hoạt: limit/market, SL/TP theo cấu trúc, trailing close/extreme/chandelier, partial, BE, time-exit, swap, spread/commission, gap-aware SL) và mở rộng dữ liệu M15 về **2019–2026** (M15 2019–2021 dựng từ M5 dump), cố định spread 12 điểm để so sánh công bằng qua các regime.
Đã quét lại các họ từ KB: Engulfing/Pin Bar (NNH-01/09, MienTrung), FVG retest (YOS-03/05, EXP-04), OB retest (YOS-08/09), BOS retest (YOS-16), NY open one-candle/half-hour (EXP-01/02), MienTrung dominance reversal (M03), momentum breakout, squeeze breakout, sweep-with-trend, round numbers, Donchian/EMA cross, H1/H4/D1 trend pullback, M5 trend pullback.

Kết quả chính (lab M15/M5, fixed spread 12pts, conservative/gap-aware SL):
- **Engulfing/PinBar thuần hoặc có lọc HTF**: PF ~0.90–1.10 qua các năm → không có edge bền; Pin Bar scalp kiểu TP gần–SL xa (TP 0.5–1×ATR, SL 1.5–2.5×ATR, WR 56–70%) đều **lỗ** vì spread/chi phí và đuôi thua lớn (PF 0.70–0.87). → Xác nhận "TP gần–SL xa" không hoạt động trên XAUUSD M15 với chi phí thực.
- **FVG retest** (bản có trailing) PF 1.1–1.2 sau khi kiểm tra kỹ; khi bật kiểm tra SL trên nến khớp, lợi thế ban đầu biến mất phần lớn; bản limit tại midpoint EMA/FVG không cạnh tranh F1.
- **OB/BOS retest, MienTrung reversal, squeeze breakout, momentum breakout**: PF ~0.9–1.1 (hoặc không đều giữa các năm) → loại.
- **NY open half-hour breakout có trailing**: PF 1.10–1.22 nhưng năm yếu ~1.0; thấp hơn nhiều F1.
- **H4 pullback** (EMA50/100 bias): PF 1.18–1.39; thêm lọc ATR/ATR50≥0.8 & strength≥0.5 → PF 1.33–1.39, **dương cả 2019–2026** nhưng tần suất thấp (~4 lệnh/tháng); năm 2026d bản lọc mạnh bị yếu (0.26–0.39 PF) → không ổn định, không đưa vào EA.
- **M5 trend pullback**: PF 1.10–1.19, dương phần lớn các năm; là bản "nhiễu" của cùng edge F1 (trades tốt trùng thời điểm F1, phần không trùng có sumR âm) → không bổ sung độc lập nếu chạy một vị thế; không thêm làm engine riêng.
- **Sweep-with-trend (market)**: PDH/PDL theo bias H1 PF 1.33–1.47 nhưng mẫu nhỏ (149 lệnh/7 năm) và 2026p yếu → không đưa vào default.
- **Structure TP hybrid (TP tại đỉnh/đáy 20 nến NẾU nằm trong 1–2.5R)**: PF 1.00 — loại. Trailing ATR thuần vượt trội so với TP cố định theo cấu trúc.
- **Bộ lọc D1 (close D1 vs EMA50)**: PF 1.40→1.48, giảm DD nhưng giảm ~25% số lệnh; giữ làm hướng nâng cấp tùy chọn, chưa bật mặc định (mẫu OOS đã nhỏ).

### 8.2 Phát hiện & sửa một lead giả nghiêm trọng (pending limit orders)
Ban đầu lab (xử lý entry theo danh sách signal) cho thấy chiến lược "BUY/SELL LIMIT tại EMA20, valid 12–48 nến" có PF 1.8–2.3 ảo rất cao. Khi triển khai thực tế vào Forge (engine F4, pending orders) và backtest Model=4: **PF 0.83, net −4.9%** — thấp hơn rất nhiều. Nguyên nhân: lab xử lý các lệnh limit chồng lấn không đúng thứ tự thời gian (sorted theo signal index thay vì fill time; cho phép nhiều pending orders cùng lúc không bị hủy). Khi viết simulator hướng sự kiện `tools/ea_sim.py` mô phỏng đúng luật EA (pending theo thời gian, expiry, một vị thế, hủy khi khớp):
- 1 pending tại một thời điểm: PF 0.94 (khớp với MT5 ~0.83).
- Nhiều pending + hủy khi khớp: PF tối đa 1.41 (avgR 0.28, 2019–21 1.24, 2022 1.62, 2026d 2.87, 2026p 1.19) — thấp hơn F1 plus (PF 1.40–2.8 tuỳ nguồn) và không ổn định.
→ Kết luận: **không dùng engine pending-order**; giữ F4 trong code mặc định tắt. Bài học: mọi chiến lược limit/pending phải được kiểm bằng event-driven simulator khớp luật EA trước khi tin kết quả.

### 8.3 Nâng cấp F1 được kiểm chứng trên MT5 real ticks (v004)
Từ lab (2019–2026, fixed spread, conservative/gap-aware): tăng bộ lọc `ATR/ATR50 ≥ 1.0` (thay 0.8) và `strength ≥ 0.8` (thay 0.5), trailing `2.5×ATR` từ `0.5R` (thay 2.0×ATR) → PF 2022–2026d từ 1.24 lên 1.40, PF 2019–21 từ 0.92 lên 1.16 (dương ở mọi giai đoạn), avgR 0.21, DD giảm 21%→14%.
Kiểm chứng MT5 (final build):
- Model=1 full 2026: 105 lệnh, +32.82%, PF 2.66, WR 50.5%, eqDD 2.89%, 10/12 tháng dương.
- **Model=4 real ticks**: Dev 2026.01.06–08.31: **78 lệnh, +29.02%, PF 3.17, WR 51.3%, eqDD 2.78%, 7/8 tháng dương**; Val 09–10: 14 lệnh +2.03%, PF 1.94, DD 2.40%; OOS 11.01–12.19: 12 lệnh +1.07%, PF 1.45, DD 2.09%. Gộp 104 lệnh, PF 2.80, WR 50.0%, avgR 0.639, 10/12 tháng dương. So với v003 (194 lệnh, PF 1.73, +28.7% compounded, DD 4.89%) → v004 **PF cao hơn ~1.6×, DD thấp hơn ~43%, net cao hơn** dù ít lệnh hơn.

### 8.4 Quy mô hóa cho mục tiêu lợi nhuận cao & DD tới 50% (tài khoản cá nhân)
Từ chuỗi R thực tế 104 lệnh 2026 M4 (avgR 0.639, thua tối đa −1.52R, thắng tối đa +9.91R), mô phỏng compounding fixed-fractional và Monte Carlo 2,000 lần (bootstrap R):
| Risk/lệnh | Kết quả tuần tự 2026 | MC MDD p95 / p99 | Median final (104 lệnh) |
|---|---|---|---|
| 0.5% | +38.6%, MDD 2.8% | 5% / 7% | x1.39 |
| 1% | +90%, MDD 5.5% | 10% / 13% | x1.91 |
| 2% | +246%, MDD 10.8% | 20% / 25% | x3.43 |
| 3% | +507%, MDD 15.8% | 29% / 34% | x5.97 |
| 5% | +1574%, MDD 25.1% | 42% / 52% | x16.9 |
| 8% | +5983%, MDD 37.5% | 62% / 73% | x57.4 |

MT5 chạy thực tế preset (M1 2026): risk 3% → +491.85%, eqDD 18.18%; risk 5% → +1547.69%, eqDD 28.63%; risk 8% → +5934.69%, eqDD 41.97% (khớp mô phỏng R-space; xác nhận khớp luật margin/CaclLot). Thêm 2 preset: `Live_Aggressive` (5%/lệnh, max total 10%) và `Live_Extreme_50DD` (8%/lệnh, max total 16%), tắt AccountGuard để không bị khoá sớm; vẫn SL cứng/lệnh, không martingale.
**Cảnh báo trung thực:** các con số "x16/x57" là compounding lý thuyết trên mẫu 2026 (năm thuận lợi, 104 lệnh); các năm 2019–2023 PF thấp hơn (1.1–1.5) nên tăng trưởng thực tế kỳ vọng thấp hơn nhiều, trong khi DD vẫn lớn (P(<0.5x tài khoản) trong bootstrap mẫu 2026 thấp nhưng không phản ánh đủ tail risk; mẫu 104 lệnh nhỏ). Khuyến nghị bắt đầu 1–2% risk, chạy demo, tăng dần khi tài khoản chịu đựng được.

---

## 9. Vòng nghiên cứu bổ sung (2026-12-23, theo chỉ đạo "đi hết hướng khả quan")

### 9.1 Deep event study M15/M5 toàn 2019–2026 (`tools/deep_event_study.py`)
Dựng bộ đặc trưng (ATR/ATR50, EMA20/50/100/200, RSI, BB bandwidth, wick/body, tick-volume ratio, VWAP phiên + độ lệch σ, Asian range, PDH/PDL, round-number, streak, volume spike, opening range) rồi đo forward return sau chi phí, tách theo năm.
- Lỗi ban đầu: localize giờ server bằng `Europe/Berlin` trong khi server = UTC+2/+3 → nhãn giờ bị lệch +1h; đã sửa về đúng UTC (server − 1h rồi mới localize Berlin, hoặc trừ trực tiếp 2/3h).
- Kết quả nổi bật (đúng UTC): LONG 21:00–21:45 UTC (chỉ tồn tại nửa năm – nến cuối trước break ở giờ server 23:xx) +1.68–1.93/oz k=8; LONG 20:00 UTC (mọi ngày) +0.79 k=8 / +1.17 k=16; OR 13:30 UTC SHORT break +0.76 k=8 nhưng chỉ 4/8 năm dương; fade nến giảm >2ATR +1.06/oz nhưng 2023–2024 âm; VWAP ±2σ fade, RSI<25, PDH break, round-number, streak, OR 07:00/12:30/15:00: yếu/không đều năm. M5 cho cùng họ kết quả (top là time-of-day 21:00 k=24 = hiệu ứng quanh break).

### 9.2 Hiệu ứng "rollover opening-jump" — phát hiện đẹp nhưng bị chặn thực thi
Tách nhỏ khoảng nghỉ ngày (nến cuối 23:45 server → nến đầu 01:00 server):
- Nến M15 đầu tiên sau break: `close−open` trung bình **+0.53 $/oz, WR 57.9%**, dương cả 8 năm; nếu gap mở cửa so với close trước break < 0 (n=772): **+0.82 $/oz, WR 65%**, dương cả 8 năm (2019 +0.45 … 2025 +1.23, 2026 +4.60); nến M5 đầu +0.49 $/oz WR 59.3%.
- **Sự thật broker (kiểm bằng `SymbolInfoSessionTrade/Quote`):** Quote session **01:00–23:58** nhưng Trade session **01:01–23:58** server. Nghĩa là mọi market order lúc 01:00:00–01:00:59 bị từ chối `10018 market closed`; cú nhảy xảy ra trong vài giây–vài chục giây đầu KHÔNG thể khớp bằng market order (real ticks 2026: ask đã chạy +2.05 $ sau 37 giây ngày 01.06, +9.16 $ sau 6 giây ngày 01.29, +20.5 $ trong phút đầu ngày 02.04).
- Thử lách bằng **buy limit đặt trước break** (23:55–23:57 server, cách giá 0.30$): bị khớp trước break gần như mọi ngày trong vài–vài chục giây (giá vàng dao động 0.30$ trong ~20 giây); đặt xa hơn (offset 0.5–1.0$) thì tỷ lệ chạm trước break 19.6% / 12.8% / 8.4%, tỷ lệ được khớp đúng giá mở cửa chỉ 8.6% / 6.3% / 5.3% số ngày (EV/danh nghĩa +0.02…+0.10 $/oz/ngày sau chi phí chạm) → quá mỏng, tần suất ~12–18 lệnh/năm. Thêm nữa lệnh chờ không hủy được lúc 01:00 (market closed) nên dễ thành lệnh rác.
- Thử **market order lúc 01:01** (lúc trade session mở): gap<0 → o1→01:15 gross +0.33 $/oz (8/8 năm dương) nhưng trừ spread thực tế giờ mở cửa (median 8–19pt; các năm 2020/2023 mean 24–41pt) thì 2019–2022 ≈ 0 hoặc âm; test MT5 real ticks 2026 (01.14–02.10): 4 lệnh, +0.16% ở risk 0.5%, biến động phút đầu 2026 quá lớn (±6–20 $) so với edge.
→ **Loại GapFade khỏi EA** (đã thêm thử, kiểm chứng, rồi revert sạch về v004). Bài học: edge cấp tick ở thời điểm quote mở cửa nhưng trade session mở muộn hơn 1 phút là không khai thác được bằng market order; limit trước break bị "touch" trước break.

### 9.3 Quét lại exit F1plus — xác nhận trailing ATR là tối ưu (`tools/strat_scan11/12`)
1,019 tín hiệu lab 2019–2026 (fixed spread 12pt, conservative/gap-aware):
- Trailing nến đóng 2.5×ATR từ 0.5R: PF 1.40, avgR 0.210, MDD 14.3%. Trail 3.0×ATR: avgR 0.234 nhưng MDD 16.6%; 1.5×ATR tệ hơn (PF 1.24). Trail theo extreme: PF 1.36.
- **TP cố định 1.0/1.5/2/2.5/3/4/5/6R (tắt trail): PF 1.10–1.22 — kém xa trailing.** TP cố định + trail: PF 1.14–1.32. Partial TP (1.0–2.0R, 30–50%): PF 1.13–1.24. BE 1.0R: PF 1.43 (tương đương). Time-exit 48–160 nến: gần như không đổi (nghĩa là trail quyết định exit).
- Entry: strength 0.9 → PF 1.43 (−5% lệnh); ATR ratio 1.1 → PF 1.28; D1 EMA50 filter → PF 1.48 nhưng −25% lệnh; các mức khác tệ hơn. Kết luận: giữ đúng cấu hình v004 (ar 1.0, strength 0.8, trail 2.5); "R:R linh hoạt" đã được hiện thực bằng SL cấu trúc + trail ATR thay vì TP cố định — mọi biến thể TP gần/xa đều kém hơn.

### 9.4 H1 Donchian trend-following (long-only) — hướng duy nhất còn tiềm năng, chưa đưa vào EA
Sequential, không chồng lệnh, H1 2019–2026: breakout 96/192/240 nến (4–10 ngày) + close>EMA200, SL 1.0×ATR(H1), trail 2.0×ATR(H1), max 300 nến: avgR **+0.29…+0.34**, PF **1.52–1.61**, 35–71 lệnh/năm, 7/8 năm dương (2022 âm −0.3…−0.4), MDD R-space 21–32% (ở 1% risk). Hai phía (L+S): PF 1.34–1.38. Đây là trend-following cổ điển ăn sóng tăng vàng 2019–2026, tương quan dương với thiên hướng long của F1plus, 2022 âm và DD lớn — **chưa triển khai vào Forge/kiểm chứng MT5**, ghi lại làm hướng nghiên cứu tiếp theo (không đưa vào defaults/presets).

### 9.5 Kết luận vòng
Các hướng tần suất cao còn lại (GapFade, OR short, big-candle fade, VWAP, Donchian) hoặc không vượt được chi phí thực thi, hoặc thưa/kém ổn định hơn F1plus. Bản chốt **v005 = logic v004 + defaults tốt nhất trong source + HUD CCanvas**, đã kiểm chứng lại metric không đổi (xem BACKTEST_REPORT.md).

---

## 10. Gold Beaver 5.58 HandMapped — tự test & khả năng áp dụng (2026-12-23)

- Cấu trúc: `Gold Beaver_5.58_HandMapped.mq5` (23 input gốc, `Mode` 0..38) + `GoldBeaverStrategy.mqh` (5.245 dòng): (a) Core engine: 53 slot, mỗi slot đặt BUY/SELL STOP tại đỉnh/đáy cao-thấp N nến M15 (30/22/32/25/20/50… nến tuỳ mode), SL/TP tính theo % giá, order có expiry (phút), BE/trail, de-overlap giá, lot multiplier theo slot (có slot 14.55× → martingale nếu auto-MM); (b) các engine phụ: F90 signal (M15/H4 momentum/ATR spike), UBS (pivot M1 + lịch NFP), G-Host (lưới pending theo bucket), Titan (pivot H1/D1 + tin), Hoggy (pivot H1), ComboReaper (14 cấu hình + M1 history); (c) PropGuard nhiều giới hạn DD/ngày/FTMO; virtual SL/TP 64 slot; panel bitmap; replay self-check.
- Tự test (compile bản sao `ea/_dev/BeaverTest/Beaver.mq5`, bỏ resource logo):
  - Mode 38 "Combo Scalper", `InpUseFixedLot=true` (0.01), M4 real ticks 2026.06–08: 566 lệnh, +12.01%, PF 5.94, WR 83.9%, avg win 3.00 / avg loss −2.46, eqDD 0.24%.
  - Mode 38, M1 2019.01–2026.08: 14.042 lệnh, +121.5%, PF 2.10, WR 67.2%, eqDD 1.87%, 83/92 tháng dương (lưu ý Model=1 OHLC lạc quan cho stop-order + spread lịch sử không tin cậy trước 2026).
- Kết luận: edge scalping tần suất cao có thật trên 2026 real ticks và đáng theo đuổi, nhưng khối lượng logic quá lớn và có yếu tố martingale ẩn → **không port nguyên vào Forge**. Đã áp dụng ý tưởng UX (một `Mode`/enum chọn chiến lược & set) vào Forge v007; hướng tiếp: tách riêng từng engine (G-Host, UBS, Titan, Hoggy, Core channel) kiểm chứng độc lập bằng lab M15/M1 có spread thật rồi thêm làm `InpStrategy` mới.

---

## 11. Tách engine Gold Beaver & tích hợp Scalp engines vào Forge (v008, 2026-12-23)

### 11.1 Vì sao ít lệnh? — Cô lập từng engine scalper của Gold Beaver
F1plus chỉ ~105 lệnh/năm (0.3–0.4 lệnh/ngày) vì là trend-pullback M15 có bộ lọc mạnh. Trong Gold Beaver 5.58 có sẵn các engine scalper tần suất cao; đã chạy **từng engine riêng lẻ** (`Beaver.ex5` bản copy, `InpUseFixedLot=true` 0.01 lot, spread cap 300, M15 chart) để tìm engine thực sự có edge bền:

**M4 real ticks 2026.06.01–2026.08.31 (3 tháng):**
| Mode | Engine | Lệnh | Net$ (0.01 lot) | PF | WR | eqDD |
|---|---|---|---|---|---|---|
| 31 | UBS Scalp C (1 group H1) | 88 | +193.07 | 6.44 | 81.8% | 0.05% |
| 32 | UBS Scalp C Plus (3 group H1/H1/M30) | 304 | +544.69 | 5.68 | 81.9% | 0.12% |
| 33 | G-Host Scalper | 400 | +885.41 | 5.27 | 70.8% | 0.30% |
| 36 | Titan Scalper | 70 | +145.61 | 3.01 | 82.9% | 0.19% |
| 37 | **Hoggy Scalper** (10 slot pivot H1) | 194 | +509.57 | **10.13** | 86.6% | 0.12% |
| 38 | Combo Scalper (= 32+36+37) | 566 | +1201.39 | 5.94 | 83.9% | 0.24% |

**M4 real ticks full-year 2026.01.06–2026.12.19 (0.01 lot):**
- **Hoggy (37): 793 lệnh (~3.1/ngày), +$1,976.36 (+19.76%), PF 6.96, WR 83.5%, eqDD 0.27%, 12/12 tháng dương**, avg hold ~27s.
- **UBS Plus (32): 1,190 lệnh (~4.8/ngày), +$1,731.86 (+17.32%), PF 3.66, WR 77.9%, eqDD 0.37%, 12/12 tháng dương**, avg hold ~46s.

**M1 2019.01–2026.08.31 (92 tháng, Model=1 — lưu ý spread lịch sử không tin cậy tuyệt đối trước 2026):**
| Mode | Engine | Lệnh | Net$ (0.01 lot) | PF | WR | eqDD | Tháng dương |
|---|---|---|---|---|---|---|---|
| 31 | UBS Scalp C | 904 | +1,105.56 | 2.70 | 67.9% | 0.46% | 58/91 |
| 32 | UBS Scalp C Plus | 2,961 | +4,153.41 | 3.18 | 69.0% | 1.12% | 66/92 |
| 33 | G-Host | 15,985 | +5,979.96 | 1.38 | 53.0% | 5.60% | 67/92 (2019/2023 âm) |
| 36 | Titan | 2,829 | −52.73 | 0.99 | 53.8% | 2.79% | 40/92 → **loại** |
| 37 | **Hoggy** | 8,254 | +8,049.95 | **2.51** | 71.1% | 0.71% | **87/92** |
| 38 | Combo | 14,042 | +12,151.99 | 2.10 | 67.2% | 1.87% | 83/92 |

→ Chọn **Hoggy** (tần suất ~4/ngày + ổn định nhất: mọi năm 2019–2026 dương, 87/92 tháng dương) và **UBS Plus** (PF cao, 3 group, đơn giản hơn). G-Host yếu ở multi-year; Titan âm → không port.

**Phân tích đồng thời (concurrency) từ trades M1 của Hoggy:** max 14 vị thế mở cùng lúc (median hold 2.3 phút). Giới hạn K vị thế đồng thời: K=1 giữ 2,650 lệnh net 1,888/8,050; K=2 4,225/3,317; K=3 5,576/4,776; **K=4 6,757/6,163 (~77% net)**; K=5 7,678/7,395; K=8 8,137/7,930. → Cap tổng rủi ro mở 2% ở risk 0.5%/lệnh (≈4 vị thế) giữ ~85% lệnh/năm, đủ an toàn.

### 11.2 Port vào Forge (v008) — kiến trúc & khác biệt so với reference
- `modules/ScalpEngine.mqh` (mới): `CScalpEngine` gồm 2 sub-engine tự quản pending + position, dùng chung `InpMagic` (mọi lệnh cùng magic để AccountGuard/telemetry/HUD hoạt động), comment tag `Forge|HOG<slot>` / `Forge|UBS<grp>`:
  - **Hoggy**: 10 slot (5 buy breakout đỉnh H1, 5 sell breakdown đáy H1), mỗi slot có bộ tham số pivot `i0/i1/i2`, offset vào `f0×giá`, SL/TP cố định `f1/f2` ($), expiry treo `i3` giờ, cooldown `i4` giây, trail `f3`% giá; hàng đợi state 0 wait → 1 pending → 2 position → 3 retired; pending STOP đặt khi giá cách entry ≤ $6.75 và vào bucket `i4` mới hoặc quay lại từ xa; trail khi lãi ≥ $1.0: `lock = max(0.5×move, move − open×f3%)`.
  - **UBS Plus**: 3 group (H1 50 nến offset $2.0; H1 50 nến offset $1.0; M30 100 nến offset $1.0), tìm "first unbroken pivot" cách bid ≥ $20; BUY/SELL STOP tại pivot∓offset, SL $3, TP $10, order sống 205h, rescan mỗi 5 phút; trail khi lãi ≥ $0.8: SL = bid/ask − 0.8×scale (scale = prevDailyRange/median60, clamp 0.5–2.0, cho 2 group H1); emergency close tại −$3; NFP thứ Sáu 14:40–16:00 server: flatten hết (bảng ngày NFP 2020–2026.10.02 + fallback thứ Sáu ngày <8); gate 01:02 server.
- **Lot theo rủi ro**: thay vì fixed 0.01, mỗi lệnh được `CRiskSizer.CalcLot(entry, SL, InpRiskPercent)` (risk %/lệnh); tổng rủi ro các vị thế **đang mở** (registry risk) + lệnh mới ≤ `InpMaxTotalRiskPercent` (Balanced 2.0% → tối đa 4 vị thế 0.5%). Không martingale/grid; mỗi lệnh có SL cứng.
- **Guard**: `mustFlatten` → hủy hết pending + đóng hết vị thế; khi soft-lock (canOpen=false) → hủy/không đặt pending mới (tránh fill thêm khi đã chạm daily soft 3.5%). Trade đóng được `OnTradeTransaction` ghi telemetry + `AddTrade()`; risk đăng ký qua `OnTradeTransaction` (live) hoặc hàng đợi `PopFillNotify` (tester/fallback) → R hiển thị đúng trong telemetry và HUD.
- **Khác biệt có chủ ý so với reference**: trail cập nhật SL mỗi tick khi cải thiện (>0.4 cent) thay vì defer 0.3$/10s + virtual SL; không giới hạn 1500 request/24h. Kết quả: trên M1 multi-year WR Forge cao hơn reference ~5–10pp (UBS 77.0% vs 69.0%; Hoggy 70.7% vs 71.1% gần như trùng) trong khi số lệnh trùng (UBS 2960 vs 2961; Hoggy 7956 vs 8254 do cap rủi ro).
- **Diff khác**: `ExecutionEngine.PlaceStop` (BuyStop/SellStop có validate stops level), `InpStrategy` thêm `SCALP_HOGGY=5`, `SCALP_UBS=6`; `InpMaxSpreadPoints=300` cho scalper; HUD chip đổi nhãn HOGGY/UBS; fix `analyze_report` telemetry DD% (trước chia $DD cho vốn ban đầu → sai khi compounding) và `run_backtest` chỉ copy phần log mới.

### 11.3 Kiểm chứng v008 (binary cuối md5 75a00e7d…)
**Fidelity so với reference (3 tháng M4 2026.06–08, Balanced 0.5%):**
- Hoggy Forge: 193 lệnh, PF 9.94, WR 87.96% (ref 194 / 10.13 / 86.6%).
- UBS Forge: 303 lệnh, PF 5.81, WR 83.99% (ref 304 / 5.68 / 83.88%).

**Full-year M4 real ticks 2026.01.06–12.19 (Balanced, risk 0.5%/lệnh, max open 2%):**
| Strategy | Lệnh | Net (compounding) | PF | WR | eqDD | Tháng dương | avgR | sumR | MDD R | Worst trade |
|---|---|---|---|---|---|---|---|---|---|---|
| **Scalp Hoggy** | 782 | +$934,821.50 (+9348.22%) | 6.83 | 84.68% | 8.86% | 12/12 | **+1.219** | +953.6R | 14.1R | −5.22R |
| **Scalp UBS** | 1,184 | +$156,614.97 (+1566.15%) | 3.09 | 79.89% | 5.36% | 12/12 | **+0.486** | +576.0R | 10.6R | −2.84R |

- FTMO Challenge (0.75%, target +10%) 3 tháng 2026.06–08: Hoggy 5 lệnh +10.05% (PF 88.7) → chạm target khoá; UBS 30 lệnh +10.05% (PF 4.42) → chạm target khoá.
- **M1 multi-year 2019.01–2026.08 (Balanced 0.5%):** Hoggy 7,956 lệnh, WR 70.0%, avgR +0.485, sumR +3,858R, MDD 35.2R, 85/92 tháng dương, mọi năm dương; UBS 2,960 lệnh, WR 77.0%, avgR +0.610, sumR +1,807R, MDD 13.6R, 69/92 tháng dương. (PF $ trong log bị compounding làm méo — dùng avgR/sumR để đánh giá.)
- **F1 mặc định không đổi:** chạy lại defaults-only M4 full 2026: 105 lệnh, +3231.66 (+32.32%), PF 2.61, WR 49.52%, eqDD 2.80%, maxDD$ 372.05, 10/12 tháng dương — **trùng khớp từng chỉ số v006/v007**. GuardTest 23/23 PASS; compile 0 lỗi/0 cảnh báo.

### 11.4 Rủi ro & lưu ý trung thực
- **Con số compounding (+9348%, +1566%) là lý thuyết trên tester** (rủi ro 0.5% tài khoản mỗi lệnh => khối lượng tăng dần; cuối năm Hoggy vào tới ~24 lot/lệnh để hở 100 lot max của broker). Thực tế: thanh khoản/slippage/market impact ở size lớn sẽ ăn mòn edge; nên đánh giá theo **avgR/sumR** (Hoggy +1.22R/lệnh 2026; 0.49R/lệnh 2019–2026) hoặc chạy risk thấp.
- **Gap risk qua SL (tail):** đã quan sát trên real ticks: 1 lệnh Hoggy lỗ **−5.22R** ngày 2026.09.03 (giá nhảy $11.42 trong cùng giây) và ngày 2026.09.16 nhiều lệnh cùng dừng làm daily DD chạm 4.76% (vượt hard stop 4.0% vì gap) — dù guard đã hủy/đóng theo chuẩn. Với risk 0.5%, một cú gap −5R ≈ −2.5% tài khoản.
- **Slippage/execution live chưa kiểm chứng** (test là M4 real ticks của broker, khớp pending tại giá order & SL đúng mức — thực tế có trượt giá, đặc biệt lúc tin). Thời gian giữ lệnh rất ngắn (Hoggy ~27s, UBS ~46s) nên độ nhạy spread/slippage cao. Khuyến nghị demo tối thiểu 2–4 tuần, bắt đầu risk 0.25% (Conservative) hoặc 0.5%.
- **Spread lịch sử trước 2026** (Model=1) không tin cậy tuyệt đối (2022 median 1pt, 2023 median 18pt): kết quả multi-year chỉ là tham khảo hướng; bằng chứng chuẩn là M4 real ticks 2026.
- **MC của `analyze_report`** dùng $ tuyệt đối → vô nghĩa với lệnh compounding; dùng R-space (trades.csv cột R).
