# EXPERIMENTS LOG — Quantum Neon v1.18 Quant Research

Nhật ký trung thực mọi giả thuyết, thử nghiệm, kết quả và lý do loại bỏ (kể cả thất bại).
Mọi mốc giờ là **UTC (GMT+0)**. Giá: bid/ask thật (USD/oz, 3 chữ số), dữ liệu **real tick của Exness** (nguồn ưu tiên 1 theo đề bài).
Chi phí mô phỏng mặc định (bảo thủ cho XAUUSD Standard/ECN): slippage vào 0.05 USD/oz (market/stop), slippage thoát 0.05 USD/oz (SL/market exit), commission 0.07 USD/oz round-turn (~$7/lot, dù Exness Standard thực tế 0 commission), swap 0.15 USD/oz/đêm khi giữ qua 22:00 UTC; spread lấy trực tiếp từ bid/ask tick.

## Bước 0 — Khảo sát repo & môi trường
- Bản EA hiện tại trong repo lúc bắt đầu: `ea/QuantumNeon/Quantum Neon v1.17.mq5` (15 enum strategy 0..14), kiến trúc `*Engine.mqh`, magic offset đã dùng: 70 (DCA), 71 (Pivot), 72 (MR), 73 (ORB), 75 (Iron), 76 (DeMark), 77 (MM), Core channels 2–16 → còn trống **74**, 78, 79, 80 trong dải `InpMagic..InpMagic+80`. Chiến lược mới v1.18 dùng **magic +74**.
- Kết quả nghiên cứu cũ (QUANTUM_NEON.md §9.9): các fade thuần (BB/RSI, PDH/PDL failed breakout, range fade) đã thua trên vàng 2019–2026 → hướng mới phải khác cơ chế/hình học (WR cao, quản lý lệnh linh hoạt, TP/avgspread ≥10).
- Workspace: `research/v118_lab/{data,scripts,charts,results}`; `.gitignore` bỏ `research/v118_lab/data/` và `__pycache__`.
- Python 3.13 (numpy 2.5.3, pyarrow 25, numba 0.68.1, scipy 1.18.1); cài thêm `matplotlib 3.11.2`, `duckdb 2.0.1`, `exfinance` (chỉ để tra URL Exness).

## Bước 1 — Kho tri thức
- Đọc toàn bộ 55 file `knowledge_base/*.md` (bỏ `knowledge_base/vid/`) → `research/v118_lab/KB_SYNTHESIS.md` (mọi bullet cite file nguồn; chỉ giữ quy tắc định lượng được).
- Mâu thuẫn nguồn ghi nhận: múi giờ UK/EST/VN lẫn nhau (chuẩn hóa UTC + DST); CHOCH râu vs thân; TP số tròn được khuyên/cấm; không file nào nêu VWAP/London Fix/rollover; tuyên bố winrate ~90% chưa kiểm chứng.
- Quy tắc định lượng nổi bật: ORB M15 đầu phiên + retest; One-Candle Rule 09:30–10:30 EST; chu kỳ phiên UK (Asia 01–07, sweep 07–08, London push 08:00, NY reversal 12–14, exit 17:00); sweep→CHoCH→OTE 0.705; engulfing body ≥1.5–2×; NR7; 50% body; gap trap; SL sau râu quét/SL 5–7 giá; tránh tin CPI/NFP/FOMC; quy tắc không giao dịch sau 17:00 UK.

## Bước 2 — Dữ liệu real tick (Đã hoàn tất)
- **Nguồn ưu tiên 1 — Exness `https://ticks.ex2archive.com/`:** root chỉ trả SPA 115 byte cho mọi path trần; đọc source gói `exfinance` tìm được endpoint thật `/ticks/<SYMBOL>/<YYYY>/<MM>/Exness_<SYMBOL>_<YYYY>_<MM>.zip` (file ZIP tháng, CSV `Exness,Symbol,Timestamp,Bid,Ask`, timestamp ISO UTC ms).
  - Đã tải đủ **72/72 file tháng** (2021-01 → 2026-12, 2.68 GB) về `data/exness_monthly/`, băm thành `data/ticks/XAUUSD/YYYY-MM.parquet` (`ingest_exness_months.py`, DuckDB) + bars M1/M5/M15/M30/H1/H4/D1 (`build_bars.py`) + memmap năm cho tick backtest (`build_yearticks.py`).
  - **Phát hiện lỗi nguồn:** file ZIP **theo năm** (`Exness_XAUUSD_YYYY.zip`) bị cắt dữ liệu (vd 2024 chỉ tới 2024-12-22, 2025 chỉ tới 2025-07-16) → **loại bỏ file năm, chỉ dùng file tháng**; đã ghi nhận rõ.
- **Nguồn ưu tiên 2 — Dukascopy public feed** (`http://datafeed.dukascopy.com/datafeed/...bi5`): thử trước khi tìm ra endpoint Exness; tải được một phần 2021 (định dạng big-endian `>IIIff`, giá ×1e-3) rồi **throttle 429/301** → ngừng; chỉ còn dùng làm đối chứng phụ (dữ liệu raw nằm ở `data/raw_bi5`, đã ignore).
- **Chất lượng dữ liệu (data integrity):** tổng **287,498,024 tick thô** → lọc **286,413,317 tick hợp lệ** (loại 1,084,707 tick trùng timestamp/biên; 0 tick âm/ask<bid). Không có tháng thiếu.
  | Năm | Tháng | Ticks hợp lệ | Median spread (USD) |
  |---|---|---|---|
  | 2021 | 12 | 22,338,197 | 0.125–0.188 |
  | 2022 | 12 | 27,539,663 | 0.125 |
  | 2023 | 12 | 26,115,202 | 0.125 |
  | 2024 | 12 | 39,766,254 | 0.112–0.125 |
  | 2025 | 12 | 76,057,041 | 0.112 |
  | 2026 | 12 | 94,596,960 | 0.112–0.252 |
  - Khoảng phủ: 2021-01-03 23:05:00 UTC → 2026-12-27 23:59:59 UTC. Giờ UTC không DST; phần DST của phiên London/NY được xử lý bằng hàm US DST (2nd Sunday 3月 02:00 → 1st Sunday 11月 02:00 UTC) khớp `StratUtil.QN_SuIsUSDST`; Exness không có tick giờ 21:00 UTC hằng ngày (nghỉ rollover ~20:58–22:05 UTC) → mọi chiến lược phải thoát trước 21:00 UTC.
- **Chia tách dữ liệu (chốt trước khi nghiên cứu):** IS 2021-01-01→2024-07-31 (60.0%), Val 2024-08-01→2025-10-07 (19.9%), Blind OOS 2025-10-08→2026-12-27 (20.5%). Mọi tinh chỉnh tham số chỉ dùng IS.

## Bước 3 — EDA (In-Sample) & event study
Script: `eda.py` (báo cáo `data/eda_is.txt`), `event_study.py`/`event_study2.py`/`event_study3.py` (kết quả `data/event_study*_is.txt`).
- **Theo giờ (H1):** biên độ tăng vọt 12:00–15:00 UTC (London/NY overlap: range TB 8.6–9.4 USD vs 2–5 USD các giờ khác, DST-shift rõ); drift trung bình theo giờ nhỏ (±0.3 USD/h, không ổn định giữa các năm) → **không có edge thuần theo giờ** đủ bù cost.
- **Theo ngày:** mean return D1 ~0 ± 2.4 USD, không ổn định; weekend gap (Chủ nhật 22:00 UTC) chỉ xảy ra ~1 lần/tuần → không đạt tần suất ≥0.8 lệnh/ngày.
- **PDH/PDL sweep:** trong 00–07 UTC nghiêng đảo chiều nhẹ (close back 30m 47–52%); 12–14 UTC có tỷ lệ tiếp diễn 0.5×ATR_D1 ~24–29% trong 60m; mẫu 18–21h nhỏ (13–16).
- **Asia range (00–07 UTC) sweep về đêm:** London 07–16h rev30 ~51%, không edge rõ; **NY 13–20h:** rev30 35%, tiếp diễn 0.5×ATR_D1 22–23%, mean đi tiếp +2.7–2.9 USD trong 60m → cơ sở cho giả thuyết breakout giờ NY.
- **Volatility shock M5 (>2–3×ATR_M5):** continuation chỉ 45–48% (hơi nghiêng mean-reversion), biên độ trung bình ±0.1–0.3 USD — nhỏ hơn cost.
- **VWAP daily (equal-weight M5):** z>+2.0 không đảo chiều (50%), z<−2.0 hồi nhẹ (53%+, +0.09–0.12 USD/60m) — quá mỏng so với cost nếu vào market, nhưng cho thấy bất đối xứng (mua dip tốt hơn bán đỉnh).
- **MAE/MFE theo giờ (entry HH:00, horizon 4h):** MFE/MAE median ~3–7 USD ở giờ hoạt động; 21:00 UTC có lệch LONG mạnh nhưng là artifact giờ nghỉ hiếm (n=288) → loại.
- **Tick volume (event_study3):** volume burst, absorption, divergence chỉ ±0.1–0.5 USD, không ổn định giữa 2021–2024 → loại.
- **H1/H4 trend + RSI pullback:** M15 RSI<25 trong H4 uptrend âm trên IS 2021–2024H1 (2024 âm mạnh); M15 RSI>75 trong H4 uptrend → short có mean +1.08 USD/4h (hit 55.7%, 3/4 năm dương) nhưng sau chi phí PF ≈ 0.95–1.04 → không đủ.

## Bước 4–6 — Các giả thuyết đã thử & kết quả tick-exact (IS)
Trình mô phỏng: `simlib.py` (numba, tick thật; market/stop/limit entry; SL/TP theo tick; BE/trail mức M5-close và tick-level; trail lock 50% move; swap/commission/slippage; M5 bars của Bid cho OHLC). `scanlib.py`/`hypotheses.py` dùng M5-path để sàng lọc nhanh; **chỉ kết quả tick mới được tin** — đã phát hiện M5-path cho limit/stop entry bị optimistic do lookahead trong nến entry (bỏ qua hoàn toàn).

| # | Giả thuyết | Kết quả IS tick-exact | Kết luận / lý do loại |
|---|---|---|---|
| H1 | VWAP band fade (z≥1.5–2.5, SL/TP theo ATR_M15), có/không lọc H1/H4 trend | n=1276, WR 57.5%, PF 0.98, expR −0.005R (cấu hình tốt nhất z2.3 sl4 tp2.5 with) | Loại: cost ~0.3 USD ăn hết bias hồi quy; PF <1 |
| H2 | Asia range sweep → London reclaim fade (R-based TP) | M5/tick PF 0.24–0.95; SL cấu trúc thường quá xa/entry muộn | Loại |
| H3 | PDH/PDL sweep fade (reclaim 1–3 nến, TP 0.5–1.2R) | PF 0.50–0.9; n nhỏ | Loại (trùng ý tưởng MM Sweep nhưng geometry khác và thua) |
| H4 | Rejection wick N-bar fade | M5 PF 0.60–0.85 | Loại |
| H5 | Opening range failure fade (London/NY M15) | PF 0.10–0.49 | Loại |
| H6 | Trend pullback về VWAP/EMA21 (market) | M5 PF 0.53–0.78 | Loại |
| H7 | Compression box nến (NR/inside) pending-stop breakout | M5 PF 0.82–0.92; tick + trail-lock PF 0.71–0.86 (WR 61–64% nhưng avgW quá nhỏ) | Loại |
| H8 | Round-number sweep fade | logic ban đầu sai (floor thay vì level bị quét); bản sửa cho signal quá ít | Loại |
| H9 | Level breakout continuation (Asia/London/PDH, close-confirm) | M5 PF 0.63–0.95; tick không dương | Loại |
| H10 | M15 RSI exhaustion fade (RSI>75 H4 up → short; <25 long) | tick PF 0.95–1.04, n=137–263, tpd 0.1–0.27 | Loại (marginal, PF<1.45, tần suất thấp) |
| H11 | Asia-session VWAP fade (00–07 UTC) | n=26–44, PF 0.58–0.67 | Loại: quá ít tín hiệu + âm |
| H12 | VWAP limit pullback (limit tại VWAP±kσ, SL ATR_M15, BE/trail, H1/H4 trend) | M5-path (sai do lookahead) PF 1.24–1.43; **tick thật**: noBE PF 0.91, BE tick-lock PF 0.87–0.91 (WR 67–74% nhưng avgL −0.96R) | Loại: dù WR cao, expectancy âm sau cost; là bài học chống lookahead |
| H13 | Daily fixed-hour trend rider (07:00/13:00 UTC theo H4/H1 trend, TP 0.5–2R) | tick PF 0.74–0.94 toàn bộ 24 cấu hình | Loại |
| H14 | **NY Opening Range breakout pending-stop + H4 trend** (DST-aware OR 60 phút) | tick: PF 1.29 (WR 50.5%, n=313, maxCL?) không trail; **có tick trail-lock 50%**: PF 1.21, WR 59.1%, n=342, maxCL 6, tpd 0.26; 2021..2024H1 đều ≥0 | **Giữ lại — ứng viên duy nhất tick-dương ổn định trên IS** |
| H15 | London ORB / Both sessions ORB | London PF 0.87; combined PF 0.90–1.06 | Loại (session NY là nguồn edge) |
| H16 | VWAP band momentum stop | tick PF 0.54–0.64 (kể cả trail-lock) | Loại |
| H17 | Calibration: mô phỏng trung thực H1-pivot pending-stop + 50% trail-lock (Hoggy-like, 1 slot mua/1 slot bán) | IS 2021–2024H1: PF 0.92–0.94; **2025: PF 1.48–1.60; 2026: PF 3.45–4.25, WR 75–80%** — khớp báo cáo Gold Beaver 2026 (PF 3–5, WR 80%+) | Xác nhận simulator đúng; đồng thời cho thấy chế độ trend mạnh 2025–2026 rất khác 2021–2024H1 |

## Bước 5–6 — Kiểm định 6 bài cho ứng viên NY-ORE (base config)
File: `results/NY_OR_Expansion.md|json`, `charts/NY_OR_Expansion_*.png`, script `validate_candidate.py`; tham số `DEFAULTS_NYORE` trong `candidates.py`.
- **Kết quả tổng hợp (tick exact, cost mặc định):**
  | Segment | n | WR | PF | expR | netR | MaxDD% | maxCL | tpd |
  |---|---|---|---|---|---|---|---|---|
  | IS (60%) | 342 | 59.1% | 1.21 | +0.042 | +14.4R | 5.6 | 6 | 0.26 |
  | Val (20%) | 144 | 63.9% | 1.01 | +0.002 | +0.3R | 8.5 | 5 | 0.33 |
  | Blind OOS (20%) | 159 | 66.0% | 1.13 | +0.029 | +4.6R | 5.7 | 3 | 0.36 |
  | ALL | 645 | 61.9% | 1.14 | +0.030 | +19.3R | 8.8 | 6 | 0.29 |
- Walk-forward nửa năm: dương ở 8/12 nửa năm; âm nhẹ 2021H2 (−1.1R), 2025H1 (−4.0R), 2026H2 (−3.1R).
- **Ablation/placebo:** bỏ lọc trend PF 0.99 (−4.0R); dịch giờ phiên sang 11:00 UTC PF 0.91 (−30.3R); 16:00 UTC PF 0.91 (−15.7R); bỏ trail TP 3R PF 1.14 (+26.1R, WR 49.5%); 1.5×/2× cost vẫn dương (PF 1.09/1.04).
- **Monte Carlo random direction (1.000 lần, giữ nguyên ngày/khung OR/bracket, chọn ngẫu nhiên Long/Short):** observed +19.3R, MC mean −2.2R, **p = 0.020** → không đạt ngưỡng <0.01 (đạt <0.05).
- **Parameter plateau:** 2 lưới 5×5 (or_bars 10–18 × offset 0.05–0.25 ATR_M15; sl_atr 0.15–0.75 × expire 12–36) → **25/25 và 25/25 ô dương** (netR 9–28R) → đạt tiêu chí ≥75–80%.
- **Outlier:** bỏ top 5% lệnh thắng → netR −20.0R, PF 0.85 → **FAIL** (lợi nhuận phụ thuộc nhóm thắng lớn do trail).
- **Recent:** 12 tháng gần nhất PF 1.00 (~0R); 6 tháng gần nhất PF 0.80 (−3.1R) → **FAIL tiêu chí alpha decay**.
- **Ngưỡng hard targets:** không đạt PF≥1.45, WR 60–75% chỉ đạt biên (59–66%), tần suất 0.26–0.36 lệnh/ngày < 0.8, MC p<0.01, outlier, recent; điểm sáng: dương net trên cả IS/Val/OOS, maxCL ≤6, plateau 50/50, stress 2× cost vẫn dương.
- **Quyết định trung thực:** NY-ORE **không vượt qua toàn bộ 6 bài** theo chuẩn đề bài; được tích hợp vào v1.18 như **strategy riêng, tùy chọn (enum 15, preset riêng)**, KHÔNG đặt mặc định và KHÔNG thêm vào Combo, ghi rõ giới hạn trong tài liệu.

## Đối chiếu MT5 Strategy Tester (Vantage XAUUSD+, Model=4 real ticks, 2026, Risk 0.5%, Deposit $10k)
- Build ex5 v1.18 (0 errors, 0 warnings), chạy bằng bản compile tạm đặt `InpStrategy=NY_ORE` (do CLI `ExpertParameters` của bản cài này không nạp preset — MT5 dùng cache input cũ cùng tên ex5; đã bypass bằng tên ex5 mới; sau đó **khôi phục default H1 Pivot Scalper** và build lại bản phát hành). MT5 tester cũng xác nhận preset `NYORE_Risk.set` đọc đúng khi đổi tên ex5 mới (InpStrategy=15).
- **10–11/2026:** 23 lệnh (toàn bộ short đúng H4 trend giảm), WR 73.9%, PF **1.40**, Net +$57.13, MaxDD 0.89%, max consecutive losses 1; giờ đặt lệnh hiển thị 17:30 server = 14:30 UTC (đúng OR kết thúc theo DST).
- **Ghi chú sai lệch:** lần chạy đầu tiên vô tình dùng default H1 Pivot Scalper (InpStrategy=0 do cache) nên bị loại khỏi số liệu NY-ORE; lần "full 2026" do đó **không hợp lệ** và không dùng.
- Khác biệt MT5 vs Python OOS (PF 1.40 vs 1.13): dữ liệu Vantage vs Exness, căn H4 theo giờ server vs UTC, trail từng tick của EA, news filter Tester no-op, và sizing risk 0.5% lãi kép. Kiểm tra log: lệnh đúng geometry (SL = biên đối diện OR ∓ 0.3×ATR, TP = 3R, lot ~0.5% risk), expiry/exit hoạt động.

## Giới hạn & bài học
- Không tìm được chiến lược nào trên XAUUSD 2021–2026 (real tick, cost thật, chống lookahead) thỏa **đồng thời** WR 60–75%, PF ≥1.45, ≥0.8 lệnh/ngày, maxCL ≤4–6, outlier và recent 6–12 tháng. Các edge đơn lẻ (M5–M15) đều ≤ ~0.2–0.3 USD/60m, bị cost ~0.3 USD ăn hết; các edge dương chỉ xuất hiện ở breakout pending-stop + trailing theo trend, tần suất thấp.
- Chế độ thị trường 2025–2026 (trend rất mạnh, biến động lớn) khác hẳn 2021–2024H1; chiến lược breakout/trail hoạt động tốt hơn nhiều ở 2025–2026 (đối chiếu cả Gold Beaver-like calibration), nhưng chiến lược được chọn chỉ dựa trên IS và được kiểm chứng blind OOS đúng quy trình.
