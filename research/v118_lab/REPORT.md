# BÁO CÁO TỔNG KẾT — Quantum Neon v1.18 Quant Research

## 1. Bảng so sánh các chiến lược đã thử nghiệm (real ticks 2021–2026, IS = 2021-01-01→2024-07-31)

Mọi con số là tick-exact trên Exness XAUUSD real ticks (bid/ask thật, spread thực, slippage/commission/swap bảo thủ). Các chiến lược bị loại chỉ đánh giá trên **IS** (không chạm Val/OOS để tránh p-hacking). Chi tiết từng lần thử trong `EXPERIMENTS_LOG.md`.

| Chiến lược / họ | n (IS) | WR | PF (IS) | Expectancy | MaxCL | Trades/ngày | Monte Carlo p | Stress 2× cost | Kết luận |
|---|---|---|---|---|---|---|---|---|---|
| VWAP band fade (tốt nhất) | 1,276 (full) | 57.5% | 0.98 | −0.005R | 10 | 0.98 | — | — | Loại (âm) |
| Asia-session VWAP fade | 26–44 | 47–59% | 0.58–0.67 | âm | 5 | 0.02–0.03 | — | — | Loại |
| Asia range sweep → London fade | 143+ | 12–24% | 0.24–0.35 | âm | 12+ | — | — | — | Loại |
| PDH/PDL sweep fade | 59+ | 59–68% | 0.50–0.90 | âm | — | — | — | — | Loại |
| Rejection wick N-bar fade | 612 | 61.6% | 0.60 | −0.18R | — | — | — | — | Loại |
| OR failure fade (London/NY) | 125 | 32–38% | 0.10–0.24 | âm | — | — | — | — | Loại |
| Trend pullback VWAP/EMA (market) | 562–580 | 39–57% | 0.53–0.57 | −0.20R | 6–12 | — | — | — | Loại |
| Box compression pending-stop (+trail-lock) | 2,084–4,044 | 61–63% | 0.71–0.77 | âm | 7–10 | 1.6–3.6 | — | — | Loại |
| Level breakout continuation (Asia/London/PDH) | 343–647 | 32–53% | 0.63–0.95 (M5) | âm | 7–16 | — | — | — | Loại |
| M15 RSI exhaustion fade (H4-up short) | 137–263 | 59–62% | 0.95–1.04 | ≈0 | 4–8 | 0.10–0.20 | — | — | Loại (marginal) |
| VWAP limit pullback + tick BE | 2,504–2,552 | 67.9–73.5% | 0.87–0.91 | −0.03R | 7–10 | 1.9 | — | — | Loại |
| Daily fixed-hour trend rider | 1,855×24 | 26–55% | 0.74–0.94 | âm | — | 1.0 | — | — | Loại |
| VWAP band momentum stop (+trail) | 3,776–6,789 | 55–60% | 0.54–0.64 | −0.14R | 9–12 | 2.9–5.2 | — | — | Loại |
| NY ORB pending-stop, no trend / London | 757–1,683 | 57–67% | 0.87–0.96 | âm | 4–8 | 0.35–1.3 | — | — | Loại |
| **NY Opening Range Expansion (NY-ORE) — CHỌN** | **342** | **59.1%** | **1.21** | **+0.042R** | **6** | **0.26** | **0.020 (full 645 lệnh)** | **PF 1.04 (+5.6R)** | **Tích hợp (opt-in, enum 15)** |

### NY-ORE — IS / Val / Blind OOS / Tổng

| Segment | n | WR | PF | Expectancy | NetR | MaxDD% (1% risk) | MaxCL | Trades/ngày |
|---|---|---|---|---|---|---|---|---|
| IS 60% | 342 | 59.1% | 1.21 | +0.042R | +14.4R | 5.6 | 6 | 0.26 |
| Validation 20% | 144 | 63.9% | 1.01 | +0.002R | +0.3R | 8.5 | 5 | 0.33 |
| Blind OOS 20% | 159 | 66.0% | 1.13 | +0.029R | +4.6R | 5.7 | 3 | 0.36 |
| ALL | 645 | 61.9% | 1.14 | +0.030R | +19.3R | 8.8 | 6 | 0.29 |

- **Đạt:** dương trên cả 3 đoạn dữ liệu; maxCL ≤6; parameter plateau 25/25 + 25/25 ô dương; ablation cho thấy rời phiên NY (11h/16h UTC) PF tụt 0.91, bỏ lọc trend PF 0.99; stress cost 1.5×/2× vẫn dương; MT5 real-tick 10–11/2026: 23 lệnh, WR 73.9%, PF **1.40**, MaxDD 0.89%, maxCL 1.
- **KHÔNG đạt hard targets của đề bài (ghi nhận trung thực):** PF IS 1.21 < 1.45; WR IS 59.1% ở biên dưới 60%; tần suất 0.26–0.36 lệnh/ngày < 0.8; Monte Carlo p=0.020 > 0.01; bỏ top 5% lệnh thắng → −20R (PF 0.85) → FAIL outlier; 12 tháng gần nhất PF 1.00, 6 tháng gần nhất PF 0.80 → FAIL recent/alpha-decay.
- Do không đạt toàn bộ 6 bài, NY-ORE **không được đặt làm mặc định**, không đưa vào Combo; chỉ là strategy riêng opt-in để người dùng tự quyết định (preset `NYORE_Fixed/Risk`).

## 2. Vì sao NY-ORE hoạt động & nó yếu ở đâu
- **Cơ chế thị trường:** 60 phút đầu sau khi chứng khoán Mỹ mở cửa (DST-aware 13:30 UTC mùa hè / 14:30 UTC mùa đông) là cửa sổ thanh khoản/khối lượng tăng đột biến khi dòng tiền định chế vào vàng theo tin tức/chỉ số. Range hình thành trong giờ này thường bị phá theo hướng xu hướng H4 (EMA50/200) và tiếp diễn (trong EDA IS: breakout Asia range vào phiên NY tiếp diễn 22–23% đạt +0.5×ATR_D1 trong 60 phút, gấp ~5 lần phiên London). Pending stop đặt trước ở biên range cho phép khớp đúng lúc phá vỡ; trailing tick **khoá 50% biên độ lãi ngay khi đạt +0.4R** biến phần lớn lệnh đúng hướng thành lãi nhỏ/hoà vốn (WR 59–74%), trong khi lệnh sai bị cắt ở SL đối diện (≈1R).
- **Điểm yếu:** (1) Edge phụ thuộc chế độ trend — 2021–2022 và 2025H1 gần như đi ngang/âm nhẹ; (2) tần suất thấp vì chỉ trade ngày có H4 trend rõ và chỉ 1 lệnh/ngày; (3) lợi nhuận tập trung vào nhóm thắng lớn do trail (fail outlier); (4) spread giãn (phiên Á/holiday) hoặc tin tác động mạnh dễ quét hai đầu; (5) khi giá gap qua trigger (đầu phiên) lệnh fill kém hơn mức stop.
- **Khuyến nghị dùng:** bật khi thị trường trend rõ (H4 EMA50/200 giãn rộng), ưu tiên Vantage/Exness spread thấp, giữ News Filter bật (mặc định EA), không chạy trên tài khoản netting/nhiều lệnh cùng lúc.

## 3. Đường dẫn biểu đồ PNG quan trọng (đã tự đọc/kiểm tra bằng mắt)
- Equity IS/Val/OOS + Drawdown: `research/v118_lab/charts/NY_OR_Expansion_equity.png` — đường đi lên mượt 2021–2024, có giai đoạn phẳng/drawdown 2025H1 (~8.5%) rồi hồi phục cuối 2025–2026; kết thúc ~1.25× equity (1% risk/lệnh).
- Heatmap lợi nhuận theo tháng: `charts/NY_OR_Expansion_monthly.png`
- MAE vs MFE: `charts/NY_OR_Expansion_maemfe.png`
- Plateau (or_bars × offset): `charts/NY_OR_Expansion_or_off_plateau.png`; (sl_atr × expire): `charts/NY_OR_Expansion_sl_exp_plateau.png` — toàn bộ 25/25 ô xanh (9–28R).
- Phân phối Monte Carlo 1000 lần: `charts/NY_OR_Expansion_montecarlo.png` (p=0.020).
- Expectancy theo giờ/ngày: `charts/NY_OR_Expansion_hour_weekday.png`
- Báo cáo text: `results/NY_OR_Expansion.md`; JSON: `results/NY_OR_Expansion.json`; log EDA: `data/eda_is.txt`; event study: `data/event_study*_is.txt`; KB: `KB_SYNTHESIS.md`; nhật ký đầy đủ: `EXPERIMENTS_LOG.md`.

## 4. File MQL5 / preset / docs đã tạo & cập nhật cho Quantum Neon v1.18
- Mới: `ea/QuantumNeon/NyOreEngine.mqh` — engine NY Opening Range Expansion (DST-aware NY open, OR 12 nến M5, pending stop ±0.1×ATR_M15, SL đối diện ∓0.3×ATR_M15, TP 3R, expiry 120 phút, tick-level trail 0.4R/0.4R + khoá 50% biên độ, bỏ TP khi trail, thoát cứng 21:00 UTC, magic base+74, 1 lệnh/ngày).
- Cập nhật: `ea/QuantumNeon/Quantum Neon v1.18.mq5` (đổi tên từ v1.17, enum `QN_STRAT_NY_ORE = 15`, khởi tạo/deinit/dispatch OnTick, tên strategy, version 1.18; default vẫn là H1 Pivot Scalper), `Dash.mqh` (`QN_VER v1.18`), `SignalFx.mqh` (tên + overlay pack cho NY_ORE).
- Build: `ea/QuantumNeon/Quantum Neon v1.18.ex5` (0 errors, 0 warnings) + bản lưu `ea/QuantumNeon/versions/Quantum Neon v1.18.ex5`.
- Preset mới: `presets/QuantumNeon_NYORE_Fixed.set`, `presets/QuantumNeon_NYORE_Risk.set` (UTF-16LE BOM, `InpStrategy=15`).
- Tài liệu: `QUANTUM_NEON.md` thêm mục v1.18 (nguyên lý, luật vào/thoát, kết quả kiểm định 6 bước, hướng dẫn giờ server/DST); `research/v118_lab/{KB_SYNTHESIS.md,EXPERIMENTS_LOG.md,REPORT.md}`; `.gitignore` bỏ dữ liệu nặng.
- Đối chiếu MT5: Strategy Tester CLI `Model=4` Vantage XAUUSD+ 10–11/2026 xác nhận engine chạy đúng (23 lệnh, PF 1.40, WR 73.9%, DD 0.89%, giờ đặt lệnh 17:30 server = OR end đúng DST).
