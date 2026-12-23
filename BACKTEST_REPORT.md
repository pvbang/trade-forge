# BACKTEST REPORT — Forge EA v005 (F1 Trend Pullback+ — XAUUSD+)

Ngày: 2026-12-23 · Phiên bản chốt: **v005** (`versions/best/`, logic = v004; defaults trong source = `presets/Live_Balanced.set`, risk 0.50%/lệnh)

> **v005 (chốt cuối):** không đổi logic tín hiệu so với v004. Thay đổi: (1) defaults trong source đặt đúng bộ tham số tốt nhất; (2) HUD CCanvas live-only (tắt trong Tester); (3) thêm getter cho ExitManager. Kiểm chứng lại trên build cuối: Dev Model=4 = **78 lệnh, net +2901.63 (+29.02%), PF 3.17, WR 51.28%, eqDD 2.78%, maxDD$ 338.52** — trùng khớp từng chỉ số với v004 (log `backtests/reports/v005_dev_check_*`, snapshot `versions/v005_forge_v005_hud_defaults/`). GuardTest 23/23 PASS, compile 0 lỗi/0 cảnh báo. Toàn bộ bảng kết quả bên dưới (v004) vẫn là kết quả kiểm chứng của cùng logic này.
Broker/Account: VantageMarkets-Live 19 · Symbol `XAUUSD+` · Signal TF **M15**, HTF **H1** · Deposit $10,000 · Leverage 1:100 · ExecutionMode 0
Mọi metric trích từ report MT5 thực tế (`backtests/reports/v004_*`, `*_wfa_*`, `*_preset_*`, `*_sens_*`, `*_abl_*`). Không chỉnh sửa/néo kết quả.

> **Thay đổi v004 so với v003:** bộ lọc `ATR/ATR50 ≥ 1.0` (thay 0.8), độ mạnh xu hướng H1 `|close−EMA50|/ATR_H1 ≥ 0.8` (thay 0.5), trailing `2.5×ATR` từ `+0.5R` (thay 2.0×ATR). Kết quả: PF cao hơn ~1.6×, DD thấp hơn ~43%, lợi nhuận cao hơn dù tần suất lệnh giảm còn ~70–105 lệnh/năm. v003 lưu tại `versions/v003_forge_F1_trend_trail_frozen/` để rollback.

---

## 0a. v008 — Scalp engines (Hoggy & UBS) — tín hiệu tần suất cao từ Gold Beaver

**Thay đổi:** thêm `InpStrategy = SCALP_HOGGY (5)` và `SCALP_UBS (6)` (module mới `modules/ScalpEngine.mqh`, `ExecutionEngine.PlaceStop`, fill-risk notify + guard soft-lock cancel pendings, HUD chips). F1 mặc định giữ nguyên. Lot theo `InpRiskPercent` với SL cố định; tổng rủi ro vị thế đang mở ≤ `InpMaxTotalRiskPercent` (Balanced 2.0% ⇒ tối đa 4 vị thế đồng thời 0.5%).

**Nguồn (cô lập từng engine Gold Beaver 5.58 HandMapped, fixed 0.01 lot, M15, spread cap 300):**
| Mode | Engine | M4 3m 2026.06–08 (lệnh / PF / WR) | M4 full 2026 (lệnh / net / PF / WR / eqDD / tháng+) | M1 2019–2026.08 (lệnh / PF / WR / tháng+) |
|---|---|---|---|---|
| 37 | **Hoggy** | 194 / 10.13 / 86.6% | **793 / +19.76% / 6.96 / 83.5% / 0.27% / 12/12** | 8,254 / 2.51 / 71.1% / 87/92 |
| 32 | **UBS Plus** | 304 / 5.68 / 83.9% | **1,190 / +17.32% / 3.66 / 77.9% / 0.37% / 12/12** | 2,961 / 3.18 / 69.0% / 66/92 |
| 33 | G-Host | 400 / 5.27 / 70.8% | – | 15,985 / 1.38 / 53.0% / 67/92 (năm âm) |
| 36 | Titan | 70 / 3.01 / 82.9% | – | 2,829 / 0.99 / 53.8% / 40/92 → loại |
| 38 | Combo (32+36+37) | 566 / 5.94 / 83.9% | – | 14,042 / 2.10 / 67.2% / 83/92 |
| 31 | UBS C (1 group) | 88 / 6.44 / 81.8% | – | 904 / 2.70 / 67.9% / 58/91 |

**Forge v008 — kiểm chứng (binary md5 75a00e7d…, Balanced 0.5%/lệnh, 0.01→risk-sized):**
| Strategy / run | Trades | Net | PF | WR | eqDD | Tháng+ | avgR | sumR | MDD R | Worst |
|---|---|---|---|---|---|---|---|---|---|---|
| Scalp Hoggy — M4 full 2026.01.06–12.19 | 782 | +$934,821.50 (+9348.22%, compounding) | 6.83 | 84.68% | 8.86% | 12/12 | +1.219 | +953.6R | 14.1R | −5.22R |
| Scalp UBS — M4 full 2026.01.06–12.19 | 1,184 | +$156,614.97 (+1566.15%) | 3.09 | 79.89% | 5.36% | 12/12 | +0.486 | +576.0R | 10.6R | −2.84R |
| Scalp Hoggy — M1 2019.01–2026.08 | 7,956 | compounding (avgR là thước đo) | 2.92* | 70.0% | 17.23% | 85/92 | +0.485 | +3,858R | 35.2R | −2.03R |
| Scalp UBS — M1 2019.01–2026.08 | 2,960 | compounding | 11.06* | 77.0% | 18.40% | 69/92 | +0.610 | +1,807R | 13.6R | −1.69R |
| Hoggy fidelity 3m 2026.06–08 | 193 | +223.73% | 9.94 | 87.96% | 4.92% | 3/3 | – | – | – | – |
| UBS fidelity 3m 2026.06–08 | 303 | +141.89% | 5.81 | 83.99% | 2.15% | 3/3 | – | – | – | – |
| Hoggy FTMO_Challenge 3m | 5 | +10.05% (target) | 88.7 | 100% | 0.00% | – | – | – | – | – |
| UBS FTMO_Challenge 3m | 30 | +10.05% (target) | 4.42 | 74.2% | 1.79% | – | – | – | – | – |
| **F1 default regression M4 full 2026** | **105** | **+3231.66 (+32.32%)** | **2.61** | **49.52%** | **2.80%** | **10/12** | – | – | – | – |

*PF dạng $ bị méo bởi compounding (thắng lớn về cuối với lot tăng) → đọc avgR/sumR/MDD R thay thế. GuardTest 23/23 PASS; compile 0 lỗi/0 cảnh báo. Log: `backtests/reports/forge_scalphy_*`, `forge_scalpubs_*`, `forge_default_fy_m4_regress_*`, `backtests/logs/forge_*`; thí nghiệm: `research/experiments.csv` E022–E023; chi tiết: `RESEARCH.md §11`.

**Cảnh báo:** số compounding là lý thuyết trên tester (cuối năm Hoggy ~24 lot/lệnh, chạm trần khối lượng broker; chưa mô phỏng slippage/market impact). Trên real ticks đã có lệnh lỗ −5.22R do gap (2026.09.03) và ngày 2026.09.16 daily DD 4.76% vượt hard stop 4.0% (gap nhiều lệnh cùng lúc). Chạy demo trước, ưu tiên risk ≤0.5%.

## 0b. v007 — Inputs dạng enum (Strategy + Profile) & nghiên cứu Gold Beaver 5.58

**Inputs:** 85 input → **8 input** (2 enum + 6 tham số chung). `InpStrategy` chọn chiến lược (`F1_TREND_PULLBACK` mặc định, `F1_FREQUENT`, 3 research mode sweep/ORB/limit), `InpProfile` chọn bộ set/risk+guard (Conservative/Balanced/FTMO Challenge/FTMO Verified/Aggressive 5%/Extreme 50DD 8%/Custom). `ApplyStrategyAndProfile()` set toàn bộ tham số nội bộ lúc OnInit.
- Kiểm chứng defaults-only (chỉ `InpMagic`, không set gì khác) M1 full 2026: **105 lệnh, +3281.79 (+32.82%), PF 2.66, WR 50.48%, DD 2.89%, 10/12 tháng dương** — trùng khớp v006 từng chỉ số.
- Kiểm chứng preset `FTMO_Challenge` (enum=2): **8 lệnh, +10.18%, PF 4.46, DD 3.30%** rồi tự khoá do chạm profit target — trùng khớp kết quả cũ.
- 6 preset đã sinh lại theo dạng enum (mỗi file 8 dòng).

**Gold Beaver 5.58 HandMapped — tự test & đánh giá:** bản clean-room 5.245 dòng + 13 module, 23 input gốc, 20 chế độ (`Mode` 0..38: V2 Legacy, HiWR, V3 Triple, GOLD ALL, Combo Safe/Beast/Reaper, UBS/G-Host/Titan/Hoggy/Combo Scalper). Cơ chế chính: nhiều kênh **stop-order breakout đỉnh/đáy N nến M15**, SL/TP theo % giá, expiry theo phút, BE/trail, nhiều "slot" với hệ số lot (có slot 14.55× → bản chất martingale nếu bật auto-MM; đặt `InpUseFixedLot=true` để tắt). Nhiều engine phụ (UBS/G-Host/Titan/Hoggy/Reaper) dựa trên pivot M1/H1, lịch NFP, giờ tin.
- Tự compile bản sao trong `ea/_dev/BeaverTest/` (bỏ logo resource) và chạy thử **Mode 38 (Combo Scalper), fixed lot 0.01, spread cap 300**:
  - **M4 real ticks 2026.06.01–08.31:** 566 lệnh, +1201 USD (+12.01%), **PF 5.94, WR 83.9%**, avg win $3.00 / avg loss −$2.46, eqDD 0.24%, 95% chuỗi thua ≤4, 3/3 tháng dương.
  - **M1 2019.01–2026.08 (7,7 năm, OHLC có cảnh báo spread):** 14.042 lệnh, +12.152 USD (+121.5%), **PF 2.10, WR 67.2%**, eqDD 1.87% (fixed 0.01 lot), 83/92 tháng dương.
- Đánh giá: đây là **scalper breakout/mean-reversion đa engine, tần suất rất cao, WR cao, lãi nhỏ đều** — thực sự đáng nghiên cứu tiếp; điểm mạnh chuyển giao được ngay là **UX một enum Mode** (đã áp dụng cho Forge v007). Logic engine quá lớn/phức tạp (5.245 dòng khôi phục từ binary, nhiều magic slot, martingale ẩn) nên **chưa port vào Forge**; hướng tiếp theo hợp lý là trích xuất 1 engine đơn lẻ (ví dụ G-Host/UBS/Titan) sang lab M15 2019–2026 với spread thật rồi mới tích hợp thành `InpStrategy` mới.

---

## 0. v006 — Sửa lỗi vận hành, inputs gọn, HUD trong Tester Visual, full-year real ticks

**Nguyên nhân "chạy mặc định bị lỗ" (điều tra từ log Tester ngày 23/12 18:59):** thư mục `MQL5\Experts\` của terminal vẫn chứa **Forge.ex5 bản cũ v003 (14:55, md5 1bec3a…)**; run không load set của bạn là v003 defaults (Sweep bật, session 7–20, RR cố định 3.0…) → 352 lệnh, PF 0.90, −755 USD. Khi load `Live_Balanced.set`, cùng file ex5 đó chạy cấu hình mới → +32.57% (khớp kỳ vọng). Bản v006 đã được ghi đè vào `MQL5\Experts\Forge.ex5` (md5 a21e28…, đã kiểm tra khớp bản build cuối) — cần **Refresh Navigator** hoặc mở lại MT5 rồi chọn lại Expert.

**Kiểm chứng build v006 (không truyền tham số nào, chỉ defaults trong source):**
| Test | Model | Trades | Net | PF | WR | EqDD | Pos months |
|---|---|---|---|---|---|---|---|
| Full-year 2026.01.06–12.19 **real ticks** | **M4** | **105** | **+3231.66 (+32.32%)** | **2.61** | 49.52% | **2.80%** | **10/12** |
| Full-year 2026.01.06–12.19 | M1 (OHLC) | 105 | +3281.79 (+32.82%) | 2.66 | 50.48% | 2.89% | 10/12 |

- Tháng M4 2026: 01 +962.6 · 02 +147.8 · 03 +523.0 · 04 +187.6 · 05 +149.8 · 06 +323.1 · 07 +411.1 · 08 +142.4 · 09 +180.6 · 10 +28.9 · 11 +265.4 · 12 (đến 19/12) −90.5. avgR +0.624, lệnh thắng lớn nhất +460.5, lỗ lớn nhất −72.1, chuỗi thua 95% là 9 lệnh. FTMO rolling pass 49.6%, MC 92.9%.
- **2 tháng cuối (Nov–Dec 2026):** M4 OOS 12 lệnh, +1.07%, PF 1.45, DD 2.09% — vẫn dương nhưng thấp hơn trung bình vì mẫu nhỏ (12 lệnh) và thị trường đảo chiều mạnh (vàng 4100→3500→3800); M1 đầy đủ tháng 11 +265, tháng 12 (3 lệnh) −90. Không tinh chỉnh gì thêm trên 2 tháng này để tránh overfit OOS.
- **Inputs:** toàn bộ 85 input giữ nguyên tên & giá trị mặc định, được chia 6 nhóm `input group` (Identity/Timeframes → Risk & Guard → F1 Strategy → Exit → HUD/Telemetry → Advanced-Research keep OFF) + chú thích rõ từng tham số.
- **HUD:** hiển thị trong **Tester Visual** (kiểm tra ảnh `backtests/hud_forge_vis3.png`, `hud_forge_vis7.png`: HUD cập nhật đồng hồ/session/equity realtime), tự chuyển **compact** khi pane chính thấp do subwindow; vẫn tắt hoàn toàn trong backtest thường/optimization (metric không đổi: 105 lệnh, +32.32% M4).
- Compile 0 lỗi/0 cảnh báo; GuardTest 23/23 PASS.

---

## 1. Kết quả chính (Model=4 real ticks, 2026, risk 0.50%/lệnh)

| Giai đoạn | Khoảng ngày | Lệnh | Net ($) | Net (%) | PF | WR% | Max EqDD% | Worst daily DD% | RF | Expectancy $/lệnh | Tháng dương | Sharpe |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| **Dev** | 2026.01.06 → 2026.08.31 | 78 | +2,901.63 | +29.02% | 3.17 | 51.28 | 2.78 | 0.745 | 8.57 | 37.20 | 7/8 (87.5%) | 14.14 |
| **Validation** | 2026.09.01 → 2026.10.31 | 14 | +203.02 | +2.03% | 1.94 | 50.00 | 2.40 | 0.612 | 0.82 | 14.50 | 2/2 (100%) | 2.70 |
| **Untouched OOS** | 2026.11.01 → 2026.12.19 | 12 | +106.51 | +1.07% | 1.45 | 41.67 | 2.09 | 0.653 | 0.49 | 8.88 | 1/2 | 1.27 |
| **Gộp 2026 (M4)** | 2026.01.06 → 2026.12.19 | **104** | +3,211.16 (sum) | **+32.5%** (nối 3 kỳ) | **2.80** | **50.0** | ≤2.78 mỗi kỳ | 0.745 | – | 30.88 (~0.64R) | **10/12 (83%)** | – |

- Monthly PnL 2026 M4 ($/lệnh): Jan +962.56 (14), Feb −99.70 (6), Mar +770.53 (10), Apr +187.63 (10), May +149.84 (10), Jun +323.09 (12), Jul +411.08 (8), Aug +196.60 (8), Sep +179.59 (9), Oct +23.43 (5), Nov +216.50 (8), Dec −109.99 (4).
- Chi phí: commission −$15.42, swap −$36.11 (đã trừ trong net). Tập trung lợi nhuận tháng lớn nhất ~33% (<50% ✓).
- Tỷ suất @0.5% risk: Dev 3.4%/tháng (7.8 tháng), Val 1.0%/tháng, OOS 0.7%/tháng; **Calmar Dev ≈ annualized ~45% / 2.78% ≈ 16**.
- **So sánh v003**: v003 gộp 2026: 194 lệnh, PF 1.73, +28.7% (compound), eqDD đỉnh 4.89%. v004: 104 lệnh, PF 2.80, +32.5%, eqDD đỉnh 2.78%.
- Model=4 vs Model=1 2026: M4 gộp 104 lệnh PF 2.80; M1 full 2026 105 lệnh, +32.82%, PF 2.66, eqDD 2.89% → nhất quán, không phụ thuộc mô hình tick.
- Bằng chứng: `backtests/reports/v004_dev_report.htm`, `v004_val_report.htm`, `v004_oos_report.htm`, `v004_*_metrics.json`, `v004_2026_trades_all.csv`; snapshot `versions/v004_forge_F1plus_v004_final/`.

---

## 2. Rolling Walk-Forward (6 fold, Model=4, final build)

| Fold | Khoảng | Lệnh | Net ($) | PF | EqDD% | WR% | Expectancy |
|---|---|---|---|---|---|---|---|
| F1 | 2026.01.06 → 02.28 | 21 | +998.94 | 3.18 | 2.74 | 42.86 | 47.57 |
| F2 | 2026.03.01 → 04.30 | 19 | +439.37 | 2.95 | 1.44 | 47.37 | 23.12 |
| F3 | 2026.05.01 → 06.30 | 22 | +303.79 | 1.89 | 2.53 | 50.00 | 13.81 |
| F4 | 2026.07.01 → 08.31 | 16 | +450.72 | 3.46 | 1.83 | 68.75 | 28.17 |
| F5 | 2026.09.01 → 10.31 | 14 | +203.02 | 1.94 | 2.40 | 50.00 | 14.50 |
| F6 | 2026.11.01 → 12.19 | 12 | +106.51 | 1.45 | 2.09 | 41.67 | 8.88 |

→ **Folds dương: 6/6 = 100%** (≥75% ✓; không còn fold âm như v003). Nguồn `backtests/reports/v004_wfa_wfa_summary.json`.

---

## 3. Multi-year M1 OHLC cross-check (Model=1, 0.50% risk)

| Giai đoạn | Lệnh | Net (%) | PF | WR% | EqDD% | Worst daily DD% | Tháng dương | So v003 |
|---|---|---|---|---|---|---|---|---|
| 2026 full (M1) | 105 | +32.82% | 2.66 | 50.48 | 2.89 | 0.744 | 10/12 (83%) | PF 1.79→2.66 |
| 2022–2025 | 591 | +55.46% | 1.31 | 39.09 | 18.30 | 1.813 | 24/48 (50%) | PF 1.24→1.31 |
| 2019–2021 | 409 | **+10.00%** | **1.09** | 36.19 | 12.69 | 1.552 | 18/36 (50%) | PF 0.85 (âm) → dương |

- v004 **dương ở cả 3 giai đoạn 2019–2026** (2019–2021 không còn âm); tuy nhiên PF 1.09–1.31 ở giai đoạn lịch sử vẫn thấp và DD cao hơn do nhiều lệnh/năm → edge mạnh lên rõ rệt trong regime biến động cao 2024–2026. Spread lịch sử Model=1 trước 2026 không nhất quán (2022 1pt, 2023 18pts) — tham khảo, không dùng để tune.
- 2022–2025 chi tiết các năm cũ tốt hơn v003; 2019–2021 từ −20% lên +10%.

---

## 4. Parameter Sensitivity (±30% quanh v004, Model=1 full 2026; base PF 2.66, net +32.82%, DD 2.89%)

| Tham số | Giá trị | Lệnh | Net% | PF | EqDD% | WR% |
|---|---|---|---|---|---|---|
| `InpTrendSlBufAtr` | 0.18 / **0.25** / 0.33 | 106 / 105 / 104 | 33.48 / 32.82 / 27.88 | 2.57 / 2.66 / 2.45 | 2.83 / 2.89 / 2.83 | 48.1 / 50.5 / 51.0 |
| `InpTrendMaxExtAtr` | 1.05 / **1.5** / 1.95 | 93 / 105 / 113 | 26.72 / 32.82 / 32.99 | 2.53 / 2.66 / 2.58 | 2.77 / 2.89 / 2.88 | 49.5 / 50.5 / 50.4 |
| `InpTrendAtrRatioMin` | 0.7 / **1.0** / 1.3 | 179 / 105 / 39 | 29.56 / 32.82 / 8.86 | 1.76 / 2.66 / 2.32 | 4.46 / 2.89 / 2.03 | 43.6 / 50.5 / 46.2 |
| `InpTrendStrengthMin` | 0.56 / **0.8** / 1.04 | 116 / 105 / 98 | 36.21 / 32.82 / 27.73 | 2.70 / 2.66 / 2.43 | 3.05 / 2.89 / 2.81 | 49.1 / 50.5 / 49.0 |
| `InpTrailStartR` | 0.35 / **0.5** / 0.65 | 105 / 105 / 105 | 29.95 / 32.82 / 32.66 | 2.55 / 2.66 / 2.64 | 2.68 / 2.89 / 2.90 | 48.6 / 50.5 / 50.5 |
| `InpTrailAtrMult` | 1.75 / **2.5** / 3.25 | 110 / 105 / 103 | 21.70 / 32.82 / 29.91 | 2.19 / 2.66 / 2.37 | 2.43 / 2.89 / 2.88 | 54.5 / 50.5 / 47.6 |

→ Plateau rộng, mọi biến thể PF 1.76–2.70, DD ≤4.46%, không sụp đổ. (Riêng `AtrRatioMin` 0.7/1.3 đổi số lệnh nhiều 179↔39 nhưng vẫn PF >1.7.) Nguồn `v004_sens_sensitivity.json`.

---

## 5. Ablation thành phần (Model=1 full 2026)

| Biến thể | Lệnh | Net% | PF | EqDD% | Kết luận |
|---|---|---|---|---|---|
| **Base v004** | 105 | 32.82 | **2.66** | 2.89 | Chuẩn |
| Bỏ lọc ATR-ratio (<1.0) | 186 | 26.44 | 1.65 | 4.48 | Filter +1.01 PF |
| Bỏ lọc strength (<0.8) | 140 | 26.85 | 1.92 | 5.54 | Filter +0.74 PF |
| Bỏ cả hai filter | 243 | 24.40 | 1.43 | 6.12 | +1.23 PF, DD hơn 2× |
| Cả ngày (0–24 UTC) thay vì 12–20 | 196 | 26.80 | 1.56 | 5.96 | Session filter +1.1 PF |
| TP cố định 2R, không trail | 105 | 14.35 | 1.66 | 2.77 | Trailing gấp ~2.3× net |
| Bật BE 1R (+trail) | 108 | 22.91 | 2.31 | 2.98 | BE sớm giảm PF |

---

## 6. Cost / Spread / Slippage / Latency Stress

### 6.1 Offline cost stress trên 104 lệnh 2026 M4
| Thêm mỗi chiều | Lệnh | Net ($) | PF | WR% |
|---|---|---|---|---|
| 0 | 104 | 3,211.16 | 2.80 | 50.0 |
| +15 pts | 104 | 3,134.06 | 2.72 | 49.0 |
| +30 pts | 104 | 3,056.96 | 2.65 | 48.1 |
| +50 pts | 104 | 2,954.16 | 2.55 | 46.2 |
| +80 pts | 104 | 2,799.96 | **2.41** | 45.2 |

→ Ngay cả +80 điểm/chiều (~8× spread thường) PF vẫn 2.41 (>1.25 ✓).
### 6.2 Latency
- `ExecutionMode=500` (CLI tester) không tạo delay (kết quả trùng hệt baseline) → không mô phỏng được latency riêng trong tester; bù bằng stress spread/slippage ở 6.1. Ghi nhận giới hạn.
### 6.3 Gap/slippage thực tế
- Không còn lệnh "same-bar close" trong 104 lệnh v004 (sanity: 0); thua lớn nhất −1.52R (gap/slippage vượt SL nhẹ), thắng lớn nhất +9.91R. Ghi chú rủi ro gap vẫn tồn tại như mọi chiến lược stop-loss.

---

## 7. Monte Carlo & FTMO Simulator

### 7.1 Monte Carlo resample 2,000 lần trên 104 lệnh R-space (bootstrap R, compounding fixed-fractional)
| Risk/lệnh | Kết quả tuần tự 2026 | MDD trung vị | MDD p95 / p99 | P(DD>10%) | Median final (104 lệnh) |
|---|---|---|---|---|---|
| 0.50% | +38.6% | 3% | 5.4% / 6.9% | 0.1% | x1.39 |
| 0.75% | – | 4.5% | 7.9% / 10.1% | 1.0% | – |
| 1.00% | +90% | 6% | 10.5% / 13.2% | 6.1% | x1.91 |
| 2.00% | +246% | 12% | 20% / 25% | 100% | x3.43 |
| 3.00% | +507% | 17% | 29% / 34% | 100% | x5.97 |
| 5.00% | +1574% | 27% | 42% / 52% | 100% | x16.88 |
| 8.00% | +5983% | 40% | 62% / 73% | 100% | x57.44 |

- **KPI @0.5% risk**: MDD trung vị 3%, p99 6.9%, P(DD>10%) = 0.1% ✓ (≤1%).
- Report-level MC theo kỳ (analyze_report, 1,000 resample): Dev p95 4.11%/p99 5.49%, P>10%=0; Val p95 2.38%; OOS p95 2.80%.
- Theo 104-lệnh mẫu 2026, bootstrap cho P(equity <0.5×) = 0% ở mọi mức đến 8%, **nhưng mẫu nhỏ & năm thuận lợi — không được xem là bảo đảm**.

### 7.2 FTMO Simulator (daily floating equity 247 ngày từ telemetry M4)
| Kịch bản | Rolling windows | Monte Carlo (2,000) | Median days | Fail reasons |
|---|---|---|---|---|
| Challenge @0.50% | 50.6% (chỉ timeout do cửa sổ kết thúc) | **95.5%** | 77 / 76 | 0 DD-fail |
| Challenge @0.75% (scale) | 55.1% | **98.7%** | 54 / 45 | overall_dd 2/2000 |
| Challenge @1.00% (scale) | 66.0% | **99.4%** | 41 / 33 | overall_dd 3/2000 |
| Verification @0.50% | 66.0% | **99.5%** | 42 / 37 | timeout only |

- Rolling pass-rate thấp hơn MC vì 247 ngày dữ liệu → nhiều cửa sổ bắt đầu gần cuối chuỗi không đủ thời gian (phân loại `timeout`, không phải chạm giới hạn DD).
- Chạy preset thật (M1 2026): `FTMO_Challenge` (0.75%, target +10%) đạt +10.18% sau **8 lệnh**, eqDD 3.30%, worst daily 1.29% rồi tự khoá; `FTMO_Verification_Funded` (0.5%, target +5%) đạt +5.01% sau 8 lệnh, eqDD 1.99% rồi tự khoá. Không chạm −5% daily / −10% overall.

---

## 8. Presets (Model=1 full 2026, đã chạy xác nhận)

| Preset | Risk% | Lệnh | Net | PF | EqDD% | Worst daily% | Ghi chú |
|---|---|---|---|---|---|---|---|
| Live_Conservative | 0.25 | 96 | +15.59% | 3.00 | 2.01 | 0.41 | 10/12 tháng dương |
| Live_Balanced | 0.50 | 105 | +32.82% | 2.66 | 2.89 | 0.744 | bản chuẩn, 10/12 tháng dương |
| FTMO_Challenge | 0.75 | 8 (đến khi đạt target) | +10.18% | 4.46 | 3.30 | 1.286 | tự khoá +10% |
| FTMO_Verification_Funded | 0.50 | 8 (đến khi đạt target) | +5.01% | 3.78 | 1.99 | 0.744 | tự khoá +5% |
| **Live_Aggressive** | **5.0** | 105 | **+1547.69%** | 1.87 | **28.63** | 9.551 | guard OFF; MC MDD med 27% p95 42% |
| **Live_Extreme_50DD** | **8.0** | 105 | **+5934.69%** | 1.65 | **41.97** | 15.338 | guard OFF; MC MDD med 40% p95 62% |

MT5 xác nhận scale tuyến tính theo risk: risk 3% → +491.85%, eqDD 18.18% (khớp mô phỏng R-space). Preset aggressive tắt AccountGuard để không bị khoá sớm — phù hợp yêu cầu chấp nhận DD tới ~50% cho tài khoản cá nhân; phải chạy demo trước.

---

## 9. Kiểm thử Guard/Execution/Exit/Restart (final build v004)

- `GuardTest` (force-compile sau mọi thay đổi header): **23/23 PASS** (`backtests/smoke/guardtest_results.txt`) — soft/hard/overall/profit-target/day-reset/persist qua GlobalVariable/restart reattach/trail/time-exit/risk sizing/filling IOC/DST.
- Runtime tests v004 (M1 Jan 2026): NewsBlackout: baseline 14 lệnh (+9.68%) → **0 lệnh** khi có `Forge_news.csv`; log `FORGE skip: news blackout`. Daily hard stop (hạ ngưỡng 0.1%): log `GUARD DAILY SOFT/HARD STOP`, 11 lệnh/19 ngày. Overall stop (hạ ngưỡng 0.2%): log `GUARD OVERALL STOP: overallLoss=0.21%`, 1 lệnh rồi dừng.
- Rate-limit đóng lệnh thất bại (khi market closed) đã thêm để tránh spam log; RolloverBlackout/MaxSpread kiểm qua logic & log.
- Giới hạn: restart giữa lệnh mở được kiểm bằng unit test (Sync reattach + GV restore), chưa mô phỏng end-to-end trong tester.

---

## 10. Audit Lookahead & Sanity

- Tín hiệu chỉ trên nến đã đóng (`CopyRates(start=1)`, `CopyBuffer(shift>=1)`, D1/H1 shift 1); entry tại tick đầu nến kế tiếp; trailing trên nến đóng; H1 bias/strength từ nến H1 đã đóng. Không có `shift 0`.
- `tools/sanity_check.py` trên 104 lệnh v004: `entry_time_missing=0`, `entry_price_outside_bar=0`, `same_bar_closes=0`; R mean 0.639, max +9.91, min −1.52.
- Model=4 vs Model=1 tương đồng (PF 2.80 vs 2.66; 104 vs 105 lệnh).
- **Bài học nghiên cứu mở rộng (Phase 4b)**: xem `RESEARCH.md §8` — đã quét thêm nhiều họ chiến lược KB (Engulfing/PinBar, FVG, OB/BOS, NY open, MienTrung, breakout, squeeze, sweep-with-bias, H1/H4/D1, M5), thử R:R linh hoạt (TP gần–SL xa & ngược lại, TP theo cấu trúc), phát hiện và sửa một lead giả của chiến lược pending-limit bằng event-driven simulator (`tools/ea_sim.py`); kết quả chỉ giữ F1+ vì các họ khác yếu/không đều.

---

## 11. KPI Đối chiếu (mục 2.3 PROMPT) — v004

| KPI | Ngưỡng min | Kết quả v004 | Đánh giá |
|---|---|---|---|
| Lợi nhuận/tháng (quy năm) | ≥2.5–3%/th | Dev 3.4%/th @0.5%; gộp 2026 ~2.5%/th @0.5%; 3.7%/th @0.75% | ✓ (mức chuẩn); aggressive tùy chọn |
| Calmar / MAR | ≥2.5 | Dev ~16; 2026 ~11 | ✓ Tốt |
| Recovery Factor | ≥2.0 | Dev 8.57; gộp 2026 ~7.3 (net/DD max) | ✓ Tốt |
| FTMO Challenge pass | ≥75%, tốt 85–90% | @0.75%: MC 98.7%, median 54 ngày; @1.0%: MC 99.4%, 41 ngày | ✓ Tốt |
| PF OOS/WFA gộp | ≥1.25 | OOS 1.45; WFA 6/6 dương (min 1.45); Val 1.94 | ✓ |
| PF toàn giai đoạn | ≥1.35 | 2026 M4 gộp 2.80; M1 2026 2.66 | ✓ |
| Expectancy sau chi phí | >0R (tốt 0.12–0.25R) | +0.64R/lệnh | ✓ Tốt |
| Winrate theo R:R | ≥45–55% | 50.0% (trailing bất đối xứng; avgWin≫avgLoss) | ✓ |
| Max Floating Equity DD | ≤10% (≤8%) | 2.78% Dev / 2.40% Val / 2.09% OOS @0.5% | ✓ Tốt |
| Worst Daily Floating DD | ≤4% (≤3%) | 0.745% @0.5%; 1.29% @0.75% | ✓ Tốt |
| Tỷ lệ tháng dương | ≥65% | 10/12 (83%) gộp 2026; Dev 7/8 | ✓ |
| Số lệnh Dev / WFA+OOS | Dev ≥150; WFA+OOS ≥80 | Dev 78; Val+OOS 26 | ⚠ **Dưới ngưỡng** (đổi lại chất lượng PF/DD) |
| WFA folds dương | ≥75% | **6/6 = 100%** | ✓ Tốt |
| Sensitivity ±20–30% | PF >1.10 (tốt >1.25) | 12/12 biến thể PF 1.76–2.70 | ✓ |
| Monte Carlo (≥1,000) | P(DD>10%) ≤1% | @0.5%: 0.1% (p99 6.9%); @0.75%: 1.0% | ✓ |
| Cost Stress (spread 1.5–2x+) | PF >1.10 (tốt >1.25) | +30pts PF 2.65; +80pts PF 2.41 | ✓ |
| Multi-year 2019–2025 | – | 2022–2025 PF 1.31 (+55.5%, DD 18.3%); 2019–2021 PF 1.09 (+10%, DD 12.7%) | ✓ dương nhưng PF thấp/DD cao |

**Đánh giá trung thực:** v004 đạt hầu hết KPI với chất lượng vượt trội (PF/Calmar/DD/MC/WFA 100%), ngoại trừ **cỡ mẫu nhỏ** (78 Dev / 26 Val+OOS do bộ lọc chọn lọc hơn) — đây là đánh đổi có chủ đích; multi-year 2019–2025 dương nhưng PF 1.09–1.31 & DD 12–18% cho thấy edge phụ thuộc regime biến động cao. Không có "chén thánh" miễn nhiễm mọi thị trường; khuyến nghị quản trị rủi ro theo preset và forward-test.

---

## 12. File bằng chứng

- Reports: `backtests/reports/v004_{dev,val,oos}_report.htm`, `v004_wfa_f{1..6}_report.htm`, `v004_preset_*_report.htm`, `v004_sens_*_report.htm`, `v004_abl_*_report.htm`.
- Metrics/telemetry/trades: `backtests/reports/v004_*_{metrics.json,telemetry.csv,trades.csv}`, `v004_2026_trades_all.csv`.
- Configs & logs: `backtests/configs/`, `backtests/logs/`.
- Tests: `backtests/smoke/guardtest_results.txt`.
- Snapshots: `versions/v004_forge_F1plus_v004_final/` = `versions/best/`; prior `v003`, `v002`, `v001`.
- Experiments: `research/experiments.csv` (E001–E012).
