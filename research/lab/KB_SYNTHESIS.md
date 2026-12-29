# KB SYNTHESIS — Quy tắc định lượng 100% từ `knowledge_base/` (55 file)

- Phạm vi: toàn bộ 55 file `trading_exp_*.md` (13), `trading_mientrung_*.md` (14), `trading_nnh_*.md` (10), `trading_yoshi_*.md` (18). Bỏ qua `knowledge_base/vid/`.
- Nguyên tắc lọc: chỉ giữ quy tắc có thể lượng hóa thành code (con số, điều kiện giá/nến/thời gian rõ ràng). Mọi tham số định tính trong nguồn được đánh dấu `SUBJECTIVE` hoặc `UNSPECIFIED` thay vì tự bịa.
- Quy ước đơn vị “giá” của vàng: 1 giá = 1 USD/oz (xác nhận trong `trading_mientrung_14.md` §3 và `trading_mientrung_6.md` §9: “10.37 giá / 1037 pip”).
- Mọi bullet đều ghi nguồn dạng `[file]`. Số liệu giữ nguyên như văn bản nguồn.

---

## 1. Bảng tổng hợp nguồn (55 file)

| # | File | Tiêu đề | Tác giả / Nguồn | Chủ đề chính / tags |
|---|---|---|---|---|
| 1 | trading_exp_1.md | Chiến Lược Scalping 60 Phút Mở Phiên Với Quy Tắc 1 Cây Nến | Scarface Trades (lồng tiếng Daily Market Community) | One-Candle Rule, Opening Range 09:30–10:30 EST, 1m, Daily trend, R:R ≥ 2 |
| 2 | trading_exp_2.md | Chiến Lược Giao Dịch Breakout & Retest Vùng Giá Nến 15 Phút Đầu Phiên | Trader's Path (Việt hóa), tác giả gốc KHÔNG RÕ | 15M Opening Range Breakout, M15→M5, retest, R:R ~2.08 |
| 3 | trading_exp_3.md | 7 Kiến Thức ICT Quan Trọng Chỉ Trong 1 Phút | Giải Mã SMC (@giaimasmc) / THE SMC ROOM | OB, Liquidity Sweep, Displacement/GAP, IFVG, Internal Range Liquidity, PO3, Killzone |
| 4 | trading_exp_4.md | Hiểu Premium vs Discount để Lọc FVG và Tìm Điểm Vào Lệnh Tối Ưu | Giải Mã SMC | FVG + Discount <50%, liquidity sweep, Order Flow, NASDAQ 15M |
| 5 | trading_exp_5.md | Sự thay đổi hành vi giá Vàng (XAUUSD) theo phiên và cách chọn thời điểm giao dịch | KHÔNG RÕ | Hành vi XAUUSD theo phiên, 8:30–9:00 VN, 20:30 VN, tránh phiên Âu |
| 6 | trading_exp_6.md | Những Khung Giờ Giá Hay Quét SL Trong Ngày Và Cách Xử Lý Lệnh Limit | Thắng | 3 mốc quét SL 08:00 / 12:30 / 20:30 (giờ VN), tránh Limit, nến rút chân, SL hòa |
| 7 | trading_exp_7.md | Cách nhận biết đảo chiều xu hướng bằng CHOCH và Setup vào lệnh với Fibonacci 0.31 | KHÔNG RÕ | BOS thân nến vs CHOCH râu nến, Fibo 0.31, SL sau đáy sóng, TP đỉnh cũ |
| 8 | trading_exp_8.md | Vai trò của Model, Bias, Narrative, Thời điểm Entry và Quản lý rủi ro | KHÔNG RÕ | Tư duy: Model 30%, Bias+Narrative+Timing 50–60% winrate (định tính) |
| 9 | trading_exp_9.md | Chiến Lược Giao Dịch Vàng (XAUUSD) Hiệu Quả Với 3 Bước Có Xác Nhận | Pat (Việt hóa: YoShi Smart Trading) | XAUUSD M5, EMA200, S/R 2 chạm, liquidity sweep, trendline break, nến ATR |
| 10 | trading_exp_10.md | Price Action 3 Bước Đơn Giản Hóa: Xác Định Xu Hướng, Momentum Và Điểm Vào Lệnh An Toàn | STRADE - SAFE TRADING | Xu hướng, momentum (độ dốc/số nến), đọc nến xác nhận, R:R 1.8–3.92 |
| 11 | trading_exp_11.md | Top 5 Dấu Hiệu Cơ Bản Của Price Action & SMC Cho Người Mới | KHÔNG RÕ | Market structure, liquidity sweep, multi-TF, sessions (Asia/London/NY AM/Lunch/PM), AMD, CISD, DOL |
| 12 | trading_exp_12.md | 10 Mẹo Giao Dịch Price Action (Hành Động Giá) Cốt Lõi | KHÔNG RÕ | 10 mẹo: vùng S/R, lọc pullback 1–2 nến, nến thân lớn, NR7, rejection wick, 50% thân nến, Gap Trap, hồi 50% sóng, chuỗi ngày, nhịp hồi đầu xu hướng |
| 13 | trading_exp_13.md | Phương pháp giao dịch phiên London kết hợp bộ EMA (5,9,13,21,200) và FVG của Tyler (TG Capital) | Safe Trade / Tyler (TG Capital) | M30, London 03:00–06:30 NY, EMA stacking, FVG, rejection+confirmation candle, thoát theo EMA |
| 14 | trading_mientrung_2.md | Phương pháp tìm Key Level canh Buy Scalping Vàng theo SNR và CHOCH | Trading Miền Trung | 3 mốc SNR từ nến râu dài, CHOCH, SL vài giá, scalping vàng |
| 15 | trading_mientrung_3.md | Scalping Vàng sau cú xả mạnh và Pending Support/Resistance theo cụm nến áp đảo | Trading Miền Trung | Sell retest hỗ trợ bị phá sau tin (SL 5–7 giá), Pending S/R tại Open nến nhỏ, first touch |
| 16 | trading_mientrung_4.md | Kỹ Thuật Hedging 2 Đầu Khi Đánh Tin Tức Mạnh (Non-Farm, CPI, GDP, FED) | Trading Miền Trung | 2 tài khoản Buy/Sell trước tin 5–10 giây, điều kiện nén, đòn bẩy 1:2000, stop out |
| 17 | trading_mientrung_5.md | Hệ Thống Các Mô Hình Hỗ Trợ & Kháng Cự (SNR): V/A, QML, RBS, SBR, OCL, C.E Wick | Trading Miền Trung | 8 setup SNR, limit tại key level, SL ngoài râu, TP swing đối diện, R:R 1:2–1:4 |
| 18 | trading_mientrung_6.md | Kỹ thuật giao dịch SNR kết hợp quét thanh khoản FVG sau BOS | Trading Miền Trung | Không sell sớm tại BOS; Sell Limit tại Open cặp nến giảm áp đảo trong sideway; R:R 1:4–1:10 |
| 19 | trading_mientrung_7.md | Nhận biết sớm đảo chiều và Entry Scalping Vàng sau khi quét thanh khoản (Tập 7) | Trading Miền Trung | Liquidity sweep/Spring sau tin FED, chờ cụm nến xanh bao phủ nến đỏ, retest đỉnh nến đỏ |
| 20 | trading_mientrung_8.md | Chiến Lược Giao Dịch Vàng 1 Lệnh/Ngày: Hợp Lưu Bollinger Bands Và RBS | KHÔNG RÕ (Series 100 Entry Trade Vàng - Tập 8) | BB 20/2/SMA, H4 middle band + RBS, H1 lower band + RBS, SL 4.36 giá, BE, RR 1:4–1:7 |
| 21 | trading_mientrung_9.md | 3 Kỹ Thuật Giao Dịch Bollinger Bands Kết Hợp SNR & Nguyên Tắc Vùng Cản (Tập 9) | TradingMienTrung | Tối đa 1–2 lần trade/vùng cản; BB+SNR, phá band bám trend, quét band đảo chiều; phiên Mỹ |
| 22 | trading_mientrung_10.md | Chiến lược Scalping Vàng bắt đảo chiều: Công thức CHoCH + OTE (Fibonacci) | TradingMienTrung | CHoCH + OTE 0.618–0.79 (0.705), SL 1.0, TP 0.0, RR 2.39 |
| 23 | trading_mientrung_11.md | Nhận diện Nến Thanh Khoản và Quét Thanh Khoản tại Swing High/Swing Low kết hợp OTE (Tập 11) | TradingMienTrung | Sweep SWING HIGH/LOW, nến thanh khoản, OTE; Entry 0.618, SL trên 0.79, TP 0 → RR 5.63 |
| 24 | trading_mientrung_12.md | Tầm quan trọng của dữ liệu bối cảnh, gồng lời R:R cao và tư duy tồn tại 10 năm (Tập 12) | KHÔNG RÕ (Series 100 Entry Trade Vàng - Tập 12) | Hồi 80% sóng (0.79–0.886), RR 1:6.5, 1 lệnh thắng bù 10–20 lệnh thua, lộ trình backtest/demo/live |
| 25 | trading_mientrung_13.md | Review lệnh Buy Vàng theo MSNR, Điểm Hội Tụ Kỹ Thuật và Bot SNR System (Tập 13) | KHÔNG RÕ (Series 100 Entry Scalping Vàng - Tập 13) | Chờ key level hội tụ; tham số bot: RR 2–5, DCA 5 lệnh, trailing, max pending 10 |
| 26 | trading_mientrung_14.md | Cách Gồng Lãi 100 Giá Vàng Theo Trend Dài Hạn Bằng SnR, Mô Hình 2 Đỉnh Và Break & Retest (Tập 14) | Trading Miền Trung | D1/H4/H1, 2 đỉnh = quét thanh khoản 2 lần, Sell Limit kháng cự, SL ~5 giá trên râu, Break&Retest H4→H1 |
| 27 | trading_mientrung_15.md | 9 Cách Tìm Entry Sell Vàng Trong Xu Hướng Giảm Mạnh (Tập 15) | Trading Miền Trung (Lab TradingMienTrung) | SNR flip, FVG fill, OB, OTE 0.618–0.786, trendline, EMA/BB mid, sweep, nến đảo chiều, confluence ≥2 |
| 28 | trading_nnh_1.md | Phương pháp giao dịch Price Action với một mẫu nến duy nhất: Engulfing và Pin Bar Engulfing | NNH kiến thức Trading (@nnhkienthuctrading) | M15 lọc H1/M30, Engulfing body ≥1.5–2×, entry Open nến trước, SL ngoài râu, TP R2–R3 |
| 29 | trading_nnh_2.md | 7 Ngày Nhập Môn Trading - Ngày 1: Mặt Sáng, Mặt Tối Và Tư Duy Đúng | KHÔNG RÕ | Tư duy người mới, học phí nhỏ, không vay/all-in (định tính) |
| 30 | trading_nnh_3.md | 7 Ngày Nhập Môn Trading - Ngày 2: Bản Chất, Các Loại Thị Trường Và Pháp Lý | KHÔNG RÕ | Phân loại thị trường, BO lừa đảo, pháp lý VN; lệnh mẫu Sell Limit XAUUSD 2H RR 2.81 |
| 31 | trading_nnh_4.md | Nhập Môn Trading Ngày 4: Nến và Biểu Đồ Nến Cơ Bản | KHÔNG RÕ | Cấu tạo nến, 15 nến 1m = 1 nến 15m, thân dài/râu dài |
| 32 | trading_nnh_5.md | 7 Ngày Nhập Môn Trading - Ngày 4 Phần 2: Các Mô Hình Nến Phổ Biến | KHÔNG RÕ | Pin bar, Engulfing, Inside bar, Doji, 3 lính/3 quạ; 3 nến 15m = Engulfing 1h |
| 33 | trading_nnh_6.md | Các Mô Hình Giá Phổ Biến (7 Ngày Học Làm Trader - Ngày 4 Phần 3) | KHÔNG RÕ | 2/3 đỉnh đáy, vai đầu vai, tam giác/hộp/cờ/nêm; TP bằng chiều cao mô hình (file bị cắt cuối) |
| 34 | trading_nnh_7.md | 7 Ngày Học Trade Cho Người Mới - Ngày 5: Xu Hướng và Cấu Trúc Thị Trường | KHÔNG RÕ | 3 xu hướng, cấu trúc HH/HL vs LH/LL, HTF > LTF, không chống xu hướng |
| 35 | trading_nnh_8.md | Nhập Môn Trading Ngày 5 (Phần 2): Hỗ Trợ - Kháng Cự, Phá Vỡ Cấu Trúc và Phá Vỡ Giả | KHÔNG RÕ | S/R từ đỉnh đáy cũ, false break (râu nến), role reversal, momentum sát cản |
| 36 | trading_nnh_9.md | 7 ngày nhập môn trading - Ngày cuối: Quản lý lệnh, vốn và tâm lý | KHÔNG RÕ | Set-and-Forget, tránh tin CPI/Non-farm, dời SL, kỷ luật |
| 37 | trading_nnh_10.md | Nhập môn Trading ngày 6: Hội tụ các điểm vào lệnh đẹp | KHÔNG RÕ | 3 tiêu chí hội tụ (trend 5m~4h, S/R, nến/mô hình), SL dưới S/R, TP ≥ R2 |
| 38 | trading_yoshi_1.md | Hướng dẫn nhận diện và tránh bẫy Inducement (Vùng dẫn dụ) trong SMC | Yoshi Smart Trading | H1 + M10/M15, inducement vs actual zone, imbalance phía sau, SL dưới sweep wick, R:R 1:7–1:10 |
| 39 | trading_yoshi_2.md | Bí quyết phân biệt thật giả quanh Trendline – Thanh khoản theo xu hướng (Trend Liquidity) | YoShi Smart Trading | Trendline = thanh khoản; sweep trendline tại Supply/Demand; SL ngoài True Structure Point; RR ≥ 1:3 |
| 40 | trading_yoshi_3.md | 5 Bí Quyết Dùng FVG Đúng Cách Trong Trading & 3 Chiến Lược Nâng Cao | YOSHI SMART TRADING | 5 filter FVG, entry midline 50%, SL ngoài FVG, TP 1:2; Inversion FVG; FVG+Fib 61.8; MTF EMA200+MACD |
| 41 | trading_yoshi_4.md | Chiến Lược Giao Dịch Đảo Chiều Với Nến Heikin Ashi Và Vùng Cản Kỹ Thuật | YoShi (Yoshi Trading) | Heikin Ashi 5m, HA Doji tại vùng S/R, entry High/Low Doji, SL ngoài râu, TP 2:1 |
| 42 | trading_yoshi_5.md | Hệ thống giao dịch ICT tinh gọn: Thanh khoản, Cấu trúc, Market Maker Model và 3 mô hình Entry | Yoshi Smart Trading | IRL/ERL, “No key level tap = No Trade”, IFVG/CISD/MSS+FVG, SL lowest low, RR ≥ 2:1, ma trận TF, PO3 |
| 43 | trading_yoshi_6.md | Hướng dẫn nhận diện bẫy Inducement và cấu trúc thanh khoản trong SMC | YoShi SMART TRADING (slide: Smart Risk) | 3 loại inducement, Fake BOS/CHOCH khi chưa hồi 50% Fib, time-based: sweep London H/L khi mở NY |
| 44 | trading_yoshi_7.md | Hiểu Về Cấu Trúc Thị Trường Trước Khi Giao Dịch & Hệ Thống Giao Dịch TLS | YoShi Smart Trading | TLS 30M→5M: Trend-Level-Signal, pin/tailed bar tại S/R lật, SL ngoài cản, TP ≥ 2:1; range-bound |
| 45 | trading_yoshi_8.md | Hướng dẫn phân biệt và giao dịch Order Block chất lượng cao theo SMC | Yoshi Smart Trading | OB 3 điều kiện, chấm điểm +1/-1, T3–T5 London/NY, backtest 100 setup (win 43.06%, PF 1.51, DD 9.93%) |
| 46 | trading_yoshi_9.md | Order Flow – Hiểu Dòng Tiền, Vào Lệnh Chính Xác | YoShi Smart Trading | Double auction, chu kỳ Range→Initiation→Mitigation→Continuation, 3 loại S/D zone, 8 tiêu chí, Fixed 3R |
| 47 | trading_yoshi_10.md | Bí Mật Về Price Action – Hành Động Giá Trong Giao Dịch | YOSHI SMART TRADING | Nến Marubozu hỗ trợ, mean reversion MA50, momentum, Fib pullback yếu/mạnh 0.382/0.5/0.618 |
| 48 | trading_yoshi_11.md | Quy tắc Reclaim Entry khi bị Stop Loss săn thanh khoản trước khi giá chạy đúng hướng | YoShi SMART TRADING (nguồn: Scarface Trades) | First 5-min candle, Premarket H/L 04:00–09:30 EST, PDH/PDL 09:30–16:00 EST, Reclaim Entry, RR ≥ 2R, 90 phút đầu |
| 49 | trading_yoshi_12.md | Bản chất quét Stop Loss của Smart Money và Chiến lược Giao dịch theo Thanh khoản (Liquidity) | YoShi Smart Trading | 4 vùng thanh khoản, giờ vàng London 03:00 EST / NY 09:30 EST / overlap 08:00–11:00 EST, tránh phiên Á, 7 bước |
| 50 | trading_yoshi_13.md | Đọc Nến Nhật Như Smart Money Quan Sát Thị Trường | YOSHI SMART TRADING | Strength/Control-shift/Indecision candle, demand zone từ Doji, momentum thời gian 15h vs 4 ngày, SL dưới wick control-shift |
| 51 | trading_yoshi_14.md | Chiến lược giao dịch SMC với 5 bước cốt lõi | YoShi Smart Trading | HTF 1H/LTF 15M, quy trình 5 bước, POI 3 tiêu chuẩn, trailing theo Protected High/Low, RR ~1:4 |
| 52 | trading_yoshi_15.md | Tối ưu hóa thời điểm vào lệnh theo chu kỳ phiên giao dịch (Sessions & Timing) | Yoshi Smart Trading | Giờ UK: Asia 01:00–07:00, London 08:00–12:00, NY 13:00–17:00; Asian sweep→London push→NY reversal; 5 PM Rule |
| 53 | trading_yoshi_16.md | Hướng Dẫn Toàn Diện Về Cấu Trúc Thị Trường: Major High/Low, External/Internal, BOS & CHOCH | YOSHI SMART TRADING | Major High/Low, external/internal, valid BOS (thân nến) + “exceeding second wick”, Major vs Minor CHOCH |
| 54 | trading_yoshi_17.md | Hệ Thống Giao Dịch Trong Ngày Đơn Giản, Dễ Lặp Lại Dựa Trên Đa Khung Thời Gian Và Vùng Cung Cầu METS | YoShi Smart Trading (nội dung gốc tiếng Anh) | EMA100 HTF 4H/1H, Break & Retest, LTF 15M/5M explosive move 3–4 nến, demand/supply zone, RR 1:1.5–1:3 |
| 55 | trading_yoshi_18.md | Trader Chuyên Nghiệp Nhìn Thị Trường Khác Biệt Thế Nào? – Thanh Khoản, Volume, Quy Trình | YoShi Smart Trading | Effort vs Result, Volume Divergence, Stopping Volume, Buying Climax, Risk first, journaling |

---

## 2. Quy luật theo phiên (Asia / London / NY, giờ GMT/UTC nếu nguồn ghi rõ)

### 2.1 Mốc giờ mở/đóng phiên được nêu trực tiếp
- **Giờ UK (nguồn ghi “UK Time”, dùng cho Forex majors, khung M15)**: Asia `01:00–07:00`, London `08:00–12:00`, New York `13:00–17:00`; cửa sổ NY đáng chú ý `12:00–14:00` — `trading_yoshi_15.md`.
- **Giờ EST (nguồn ghi “EST”)**: London mở `3:00 AM EST`, New York mở `9:30 AM EST`, cửa sổ giao thoa London–NY `8:00–11:00 AM EST` (khối lượng cao nhất); phiên Á bị khuyến nghị **không giao dịch** — `trading_yoshi_12.md`.
- **Giờ New York cho phương pháp London (nguồn ghi rõ)**: “Vùng thanh khoản London” `03:00–06:30` giờ New York = `15:00–18:30` giờ VN mùa đông / `14:00–17:30` giờ VN mùa hè; các nến mạnh/sạch nhất xuất hiện lúc `02:30`, `03:00`, `03:30` giờ New York — `trading_exp_13.md`.
- **Phiên chứng khoán Mỹ (EST)**: giờ giao dịch chính `09:30–16:00` (định nghĩa Previous Day High/Low); tiền thị trường `04:00–09:30` (định nghĩa Premarket High/Low) — `trading_yoshi_11.md`.
- **Quy tắc 17:00 (5 PM Rule, giờ UK)**: đóng toàn bộ lệnh trước hoặc đúng `17:00`; sau 17:00 thanh khoản sụt mạnh, thị trường “80%–85%” đi ngang tích lũy cho tới sáng hôm sau; không giữ lệnh intraday qua đêm — `trading_yoshi_15.md`.
- **Mốc giờ giờ VN (GMT+7) cho XAUUSD**: Sàn vàng Thượng Hải mở cửa `8:30–9:00 sáng`; phiên Mỹ nên bắt đầu từ `20:30` (8:30 tối) trở đi — `trading_exp_5.md`.
- **3 khung giờ giao phiên dễ quét SL (theo ngữ cảnh GMT+7)**: `08:00`, `12:30`, `20:30` — `trading_exp_6.md` (nguồn không ghi múi giờ; bản trích xuất suy luận GMT+7).
- **Nhãn phiên trên biểu đồ** (không kèm giờ số): các hộp `Asia`, `London`, `NY AM`, `NY Lunch`, `NY PM` — `trading_exp_11.md`; các hộp `ASIA`, `LONDON`, `NEW YORK` — `trading_exp_3.md`.
- **Giờ công bố tin của kỹ thuật hedging**: vào lệnh đúng `5–10 giây` trước thời điểm tin ra — `trading_mientrung_4.md`.
- **Khung giờ vào lệnh đẹp nhất trong ngày (theo yoshi_15)**: khung 1 ≈ `08:00` giờ UK (mở London); khung 2 ≈ `12:00–14:00` giờ UK (mở New York).

### 2.2 Opening range / First-hour / hành vi đầu phiên
- **One-Candle Scalping 60 phút**: chỉ giao dịch trong 60 phút đầu mở phiên Mỹ `09:30–10:30 EST` (tối đa đến `11:00 EST`); sau 60–90 phút đầu, biến động mạnh thường hạ nhiệt; ngoài khung giờ → không vào lệnh — `trading_exp_1.md`.
- **Opening Range Breakout 15 phút**: đợi cây nến `M15` đầu tiên (lời nói: 9:00 sáng; trên chart: 09:30) đóng cửa, lấy `RANGE HIGH = High` và `RANGE LOW = Low` của nến đó; chuyển sang M5 chờ nến M5 đóng cửa hoàn toàn bên ngoài range (chỉ rút râu không tính) → xác nhận hướng; chờ pullback về vùng hỗ trợ gần nhất (dưới RANGE HIGH) hoặc trendline vừa phá → entry; SL tại RANGE LOW; R:R hiển thị ~`2.08–2.09` — `trading_exp_2.md`.
- **First 5-minute candle**: sau giờ mở cửa `09:30 EST`, lấy High/Low của cây nến M5 đầu tiên làm key level; chờ giá phá vỡ + retest trên M1; 90 phút đầu tiên là cửa sổ giao dịch (“90% lợi nhuận trong ngày được tạo ra trong 90 phút đầu”) — `trading_yoshi_11.md`.
- **Premarket High/Low**: đỉnh/đáy hình thành trong `04:00–09:30 EST` làm key level giao dịch sau khi mở cửa — `trading_yoshi_11.md`.
- **Previous Day High/Low (PDH/PDL)**: đỉnh/đáy giờ chính khóa `09:30–16:00 EST` ngày hôm trước làm key level — `trading_yoshi_11.md`.

### 2.3 Session sweep / Fake breakout / Quét đỉnh-đáy phiên trước
- **Mô hình chuẩn 3 pha trong ngày (Forex majors, giờ UK)**: `07:00–08:00` quét thanh khoản biên phiên Á (`Asian Sweep` — chọc qua Asian High hoặc Asian Low) → `08:00` phiên London đẩy giá mạnh theo chiều ngược phía vừa bị quét (`London Push`) → `12:00–14:00` New York đảo chiều (hoặc tiếp diễn — “New York Push”); đặc tính này xảy ra khoảng `80%–85%` số ngày; chỉ vào lệnh khi phiên Á đi ngang tích lũy (nếu phiên Á dốc một chiều quá mạnh → giảm xác suất setup); M15 là khung tốt nhất để thấy hộp phiên Á — `trading_yoshi_15.md`, `trading_yoshi_6.md`.
- **Bẫy 2 đầu phiên khi mở New York (Time-based Inducement)**: phiên London đi ngang tạo `London High`/`London Low`; khi NY mở cửa: (1) giá tăng giả quét London High → (2) quay đầu giảm cực mạnh đâm thủng London Low → (3) đảo chiều tăng thực sự; chờ mô hình quét 2 đầu hoàn tất mới bám sóng chính; hạn chế vào lệnh breakout trong các phút đầu mở phiên London/NY — `trading_yoshi_6.md`.
- **Ví dụ thực tế**: khi NY mở cửa, giá quét đỉnh London (London High) → vào lệnh Bán sau xác nhận đảo chiều; TP1 tại cụm Equal Lows gần nhất, TP2 tại đáy biên độ giao dịch (External Sell-side Liquidity) — `trading_yoshi_12.md`.
- **Quét đỉnh/đáy phiên cũ**: các điểm tập trung thanh khoản gồm đỉnh/đáy phiên trước (`Session Highs/Lows`), `Equal Highs/Equal Lows` (bị quét quá `1–2 pip` trước khi đảo chiều), `Trendline Liquidity`, External/Internal Liquidity — `trading_yoshi_12.md`.
- **Quét thanh khoản tại Swing High/Swing Low (vàng)**: khi giá đã quét Swing High gần nhất mà không giảm tiếp được, kỳ vọng giá tìm lên vùng thanh khoản cao hơn `OTE` (Fib 0.618–0.79 của sóng lớn) trước khi sập — `trading_mientrung_11.md`.
- **Sau cú xả tin tức (dump)**: không dò đáy mua; chỉ tìm Sell khi giá hồi lên retest vùng hỗ trợ cũ vừa bị phá (nay là kháng cự) — `trading_mientrung_3.md`.
- **Quét đáy sau tin FED (Wyckoff Spring)**: nến biến động mạnh do tin xả thủng đáy cũ rồi rút râu; không bắt đáy tại râu, chờ cụm nến xanh bao phủ hoàn toàn cây nến đỏ giảm mạnh trước đó (đóng cửa trên đỉnh nến đỏ) → đánh retest đỉnh nến đỏ (R→S) — `trading_mientrung_7.md`.
- **Killzone**: ưu tiên London và NY vì thanh khoản/biến động mạnh nhất; không nêu giờ số — `trading_exp_3.md`.
- **Mở cửa/đóng cửa 4 phiên (Á, Âu, Mỹ, Úc)** là lúc biến động lớn nhất — `trading_exp_11.md`.

### 2.4 Hành vi đặc thù theo phiên (XAUUSD)
- **Phiên Á (XAUUSD)**: từ `8:30–9:00 sáng` VN (Sàn vàng Thượng Hải mở cửa, dòng tiền Trung Quốc gom vàng) thường chạy sóng mạnh “20–30 giá” (≈0.5–0.75% giá trị vàng ở vùng 4.000 USD) — `trading_exp_5.md`.
- **Phiên Âu (XAUUSD)**: sau sóng mạnh phiên Á → thường sideway/pullback hoặc rút râu hai đầu quét thanh khoản; khuyến nghị tránh giao dịch phiên Âu và không FOMO cuối phiên sáng; ngoại lệ: nếu phiên Á chưa chạy xa thì phiên Âu vẫn có thể chạy sóng mạnh — `trading_exp_5.md`.
- **Phiên Mỹ (XAUUSD)**: từ `20:30` (8:30 tối) trở đi là phiên bùng nổ nhất — `trading_exp_5.md`.
- **Phiên Mỹ mạnh cho sóng phá Band bám trend**; phiên Á/Âu đa số sideway, không áp dụng cứng kỹ thuật bám trend — `trading_mientrung_9.md`.
- **Phiên Á theo ICT (FX)**: khối lượng thấp, tích lũy, khuyến nghị KHÔNG giao dịch; lý do “chờ đợi ngoài giờ là kỷ luật” — `trading_yoshi_12.md`.
- **Mốc 3 giờ giao phiên hay quét SL (giờ VN)**: `08:00 sáng`, `12:30 trưa`, `20:30 tối` — giá thường “quét hai đầu hoặc quét hẳn một đầu” trước khi chạy ngược lại; tại các mốc này: **không đặt lệnh Limit**, thay bằng chờ giá quét SL xong và xuất hiện nến rút chân trên khung nhỏ để vào Market; cẩn thận dời SL về hòa vốn (breakeven) trước/c trong các khung giờ này vì dễ bị “đá SL hòa” — `trading_exp_6.md`.
- **Lunch lull**: `trading_exp_11.md` chỉ gắn nhãn `NY Lunch` trên biểu đồ (không có quy tắc số); `trading_exp_6.md` có mốc `12:30 trưa` là giờ quét SL.

### 2.5 Không có trong KB (không được bịa)
- Không file nào định nghĩa **London Fix / NY Fix** (giờ fix giá vàng), **VWAP**, **Power Hour** hay giờ **rollover/spread giãn** cụ thể. Chỉ có cảnh báo spread chung ở `trading_yoshi_8.md` (cộng spread vào giá entry, OB phản ứng trong phạm vi ~1 pip) và khuyến nghị tránh tin ở mục 5.

---

## 3. Cấu trúc nến & Price Action định lượng được

### 3.1 Nến đơn, mẫu nến, engulfing/absorption/pin bar
- **Engulfing**: thân nến hiện tại phủ nhận nến ngay trước, thân dài gấp khoảng `1.5` đến `2` lần thân nến trước; điều kiện code: `Body_Size(Candle[1]) >= 1.5 * Body_Size(Candle[2])` — `trading_nnh_1.md`.
- **Pin Bar Engulfing**: nến 1 là Pin Bar (râu dài từ chối giá), nến 2 là Engulfing nhấn chìm Pin Bar theo hướng từ chối — `trading_nnh_1.md`.
- **Vùng entry/ SL cho Engulfing**: entry Limit tại `Open` của nến ngược màu đứng trước Engulfing; SL phía ngoài râu cực trị của cây nến trước đó (hoặc cụm 2 nến); TP R2–R3 — `trading_nnh_1.md`.
- **Pin bar / Tailed bar**: nến râu dài một phía, thân nhỏ; Bearish Pin Bar râu trên dài tại kháng cự; Bullish Pin Bar/Tailed bar râu dưới dài tại hỗ trợ; entry tại Close của nến tín hiệu — `trading_yoshi_7.md`; tương tự `trading_nnh_5.md`.
- **Inside bar**: `current_high <= previous_high AND current_low >= previous_low` → trạng thái lưỡng lự; breakout hướng nào chạy mạnh hướng đó (không đưa ngưỡng) — `trading_nnh_5.md`.
- **Doji / Indecision**: râu 2 đầu xấp xỉ nhau, thân rất nhỏ; không giao dịch trực tiếp theo Doji; dùng để đánh dấu gốc vùng Cung/Cầu (Demand zone vẽ tại nến Doji trước đợt bứt phá) — `trading_yoshi_13.md`.
- **Heikin Ashi Doji**: thân nhỏ, râu trên và râu dưới đều dài; điều kiện code tham khảo (suy luận trong bản trích xuất): `body_size <= 0.15 * range` AND `upper_wick > 0.3 * range` AND `lower_wick > 0.3 * range` — `trading_yoshi_4.md`; nguồn không cho % chính thức (SUBJECTIVE).
- **3 loại nến (Smart Money)**: (a) **Strength candle** = thân lớn, bóng rất nhỏ/không bóng; thân càng lớn độ tin cậy càng cao; nến tăng thân lớn không bóng trên = kiểm soát tuyệt đối; (b) **Control-shift candle** = bóng dài về MỘT phía duy nhất, thân nhỏ đóng gần mở cửa (pinbar), màu thân không quan trọng; (c) **Indecision** = bóng cả hai đầu, mở ≈ đóng — `trading_yoshi_13.md`.
- **Engulfing nhiều nến**: 1 nến giảm nuốt trọn biên độ 4 nến tăng trước đó (nhanh gấp 4 lần) → chuyển quyền kiểm soát sang phe bán — `trading_yoshi_13.md`.
- **Nến xanh lớn không bóng (Marubozu tăng)**: đặt hỗ trợ tại chân nến (Open); chờ giá hồi về test và có nến bật tăng → Buy — `trading_yoshi_10.md`.
- **Nến rút chân (rejection candle)** trên khung nhỏ sau quét SL → tín hiệu vào Market (không đặt Limit trước) — `trading_exp_6.md`.
- **Quy tắc 50% thân nến**: đảo chiều quan trọng chỉ xảy ra khi nến hiện tại đi vào tối thiểu 50% nến trước và đóng cửa ít nhất 50% vào thân nến ngày trước; code: `close[0] >= close[1] + 0.50*(open[1]-close[1])` khi nến trước giảm — `trading_exp_12.md`.
- **Gap Trap (đảo chiều tăng)**: `open[0] < low[1]` (hoặc `< close[1]`) và `close[0] > open[0]` (nến ngày tăng dù mở gap down) — `trading_exp_12.md`.
- **Rejection wick**: râu dưới dài trong nhịp giảm = vùng giá bị từ chối → tín hiệu đảo chiều tăng; râu trên dài ở đỉnh = đảo chiều giảm; không cần tên mẫu nến — `trading_exp_12.md`.
- **Absorption / Effort vs Result (volume)**: volume rất lớn + thân nến dài = lành mạnh; volume rất lớn + thân nến cực nhỏ/giá đi ngang = cảnh báo có lực hấp thụ đối ứng — `trading_yoshi_18.md` (không có ngưỡng số).
- **Volume Divergence**: giá tạo Higher High nhưng volume thấp hơn đỉnh trước (`Volume[Current] < Volume[Previous]`) → xu hướng suy yếu — `trading_yoshi_18.md`.
- **Stopping Volume**: cuối xu hướng giảm, volume cao đột biến + nến giảm biên độ lớn/rút râu + nến sau giảm yếu đi (weak follow-through) → cảnh báo đảo chiều sớm — `trading_yoshi_18.md`.
- **Buying Climax**: cuối xu hướng tăng, nến tăng dựng đứng + volume tăng vọt cực đại + giá bắt đầu khó tăng tiếp → phân phối — `trading_yoshi_18.md`.
- **NR7**: nến có biên độ hẹp nhất 7 phiên; kẻ đỉnh = buy break, đáy = sell break, vào lệnh khi giá phá qua (nguồn nói “nến thân nhỏ/NR7”, không công thức) — `trading_exp_12.md`.
- **Momentum đếm nến & độ dốc**: nhịp đẩy tăng cần 7 nến xanh nhưng nhịp giảm chỉ cần 2 nến đỏ (1 nến đỏ thân to, dốc đứng) → không mua tại đỉnh gần, chờ mua tại đáy sâu hơn; độ dốc nhịp hồi ≤ 50% độ dốc nhịp đẩy → vùng đỉnh cũ vừa phá là vùng mua — `trading_exp_10.md`.
- **Momentum thời gian**: sóng tăng mất 15 giờ, sóng giảm điều chỉnh mất 4 ngày (~96 giờ) → phe mua áp đảo → Demand zone đáng tin — `trading_yoshi_13.md`.

### 3.2 Cấu trúc thị trường, BOS / CHOCH
- **Xu hướng tăng**: đỉnh sau > đỉnh trước và đáy sau > đáy trước; **xu hướng giảm**: đỉnh sau < đỉnh trước và đáy sau < đáy trước; **sideway**: biên trên/dưới ngang — `trading_nnh_7.md`, `trading_exp_11.md`.
- **BOS (trading_exp_7)**: yêu cầu **thân nến đóng cửa** qua cản; **CHOCH**: chỉ cần **râu nến** vượt qua là xác nhận — `trading_exp_7.md`.
- **Valid BOS (yoshi_16)**: thân nến đóng cửa hoàn toàn ngoài Major High/Low; ngoại lệ “Exceeding Second wick”: nến 1 quét râu qua cản đóng thân vào trong nhưng nến 2 có râu vượt râu nến 1 → vẫn là valid BOS; **Major CHOCH** cũng phải đóng thân nến; chỉ quét râu qua Major Low = `Invalid CHOCH`; `Minor CHOCH` (phá đỉnh/đáy nội bộ) **không phải** đảo chiều — `trading_yoshi_16.md`.
- **Mâu thuẫn CHOCH**: `trading_exp_7.md` cho phép chỉ râu nến; `trading_yoshi_16.md` bắt buộc thân nến (xem §7).
- **Swing High/Low chuẩn 3 nến** (nến giữa cao nhất/thấp nhất so với 2 nến bên cạnh), mở rộng 5 nến để lọc nhiễu tốt hơn — `trading_yoshi_14.md`, `trading_yoshi_5.md`.
- **Major High / Major Low**: đỉnh cao nhất trước nhịp điều chỉnh; đáy thấp nhất tại vùng cực trị (extreme) khởi phát sóng tạo BOS phá đỉnh; vùng giữa Major Low–Major High là Trading Range, mọi dao động bên trong là Internal Structure — `trading_yoshi_16.md`.
- **False break / quét thanh khoản**: nến vượt cản bằng râu nhưng không đóng cửa ngoài cản → là Liquidity Sweep; sau đó giá thường chạy mạnh ngược chiều — `trading_nnh_8.md`, `trading_yoshi_16.md`.
- **Role reversal**: kháng cự bị phá (đóng cửa trên) → hỗ trợ; hỗ trợ bị phá → kháng cự — `trading_nnh_8.md`, `trading_yoshi_7.md`.
- **Xu hướng tăng bị vỡ**: hình thành một Lower Low + một Lower High — `trading_nnh_8.md`.
- **PO3/AMD**: Accumulation (range) → Manipulation (quét một đầu) → Distribution — `trading_exp_3.md`, `trading_exp_11.md` (CISD: nến giảm thân dài đóng cửa phá xuống dưới đường CISD).
- **CISD (yoshi_5)**: nến tăng đóng cửa vượt lên trên giá Open của cây nến giảm đầu tiên trong chuỗi nến giảm liên tiếp vừa quét thanh khoản — `trading_yoshi_5.md`.
- **TLS**: Trend (30M đồng pha 5M) → Level (vùng S/R lật sau impulse break) → Signal (pin bar/tailed bar đóng cửa tại Level) — `trading_yoshi_7.md`.

### 3.3 Vùng cung cầu / Order Block / SNR
- **Order Block (ICT)**: cây nến cuối cùng đóng cửa ngược hướng trước cú dịch chuyển mạnh; vùng OB = [Low, High] của nến đó — `trading_exp_3.md`.
- **OB chất lượng cao (3 quy tắc bắt buộc)**: (1) tạo ra Inefficiency/Gap (khoảng trống giữa râu nến 1 và nến 3); (2) tạo BOS hoặc CHOCH; (3) Unmitigated (lần chạm đầu tiên) — `trading_yoshi_8.md`.
- **Chấm điểm OB**: `-1` nếu ngay dưới OB1 có Gap + OB2 hợp lệ; `+1` nếu nhịp tạo OB đã quét Equal Lows/Highs trước đó; `+1` nếu trước khi tới OB có cụm Equal Lows/Highs tích lũy phía trên — `trading_yoshi_8.md`.
- **SNR (chạm cản để xác nhận)**: kháng cự chỉ hợp lệ khi giá bị đẩy xuống từ cùng mức giá tối thiểu 2 lần (hoặc tích lũy ngang rồi sập); nến sau phải bị “áp đảo” — `trading_exp_9.md`; chấm dứt hiệu lực vùng cản sau 1–2 lần trade / 1–2 lần test đầu — `trading_mientrung_9.md`, `trading_mientrung_3.md`.
- **Các mô hình SNR (Trading Miền Trung)**: Support V Formation, Resistance A Formation, Buy/Sell QML (Quasimodo: Left Shoulder → LL/HH → Break), RBS, SBR, OCL (Open-Close Level: đóng cửa nến 1 ≈ mở cửa nến 2), C.E Wick 50% (Consequent Encroachment: mốc 50% râu nến dài, đo từ thân đến chóp râu) — `trading_mientrung_5.md`.
- **Pending Support/Resistance**: nến nhỏ (đỏ với support / xanh với resistance) + nến sau áp đảo hoàn toàn (đóng cửa vượt High/Low nến nhỏ); kẻ đường tại **Open** của nến nhỏ; giá retest chạm lần đầu → entry; dùng tối đa 1–2 lần rồi bỏ (vùng bị thủng thì hủy) — `trading_mientrung_3.md`.
- **Mốc 3 tầng từ nến râu dài (trading_mientrung_2)**: Mốc 1 = đỉnh thân/vùng hỗ trợ trên nến râu dưới dài; Mốc 2 = Open của nến đó; Mốc 3 = Low (đáy râu); ưu tiên Buy tại Mốc 1–2; nếu thủng Mốc 3 → cấu trúc suy yếu/hủy; SL “vài giá” — `trading_mientrung_2.md`.
- **Trendline Liquidity & True Structure Point**: trendline nối ≥2–3 điểm chạm là vùng thanh khoản của đám đông; điểm quét trendline (đóng cửa ngoài trendline) chỉ là sweep nếu chưa phá True Structure Point (Higher Low gần nhất trong uptrend / Lower High trong downtrend); SL đặt ngoài True Structure Point, không đặt theo trendline — `trading_yoshi_2.md`.
- **False break EOF + trendline break (Pat)**: quét thanh khoản vượt hộp S/R 1–2 nến (hoặc cụm tích lũy ngắn) → vẽ trendline nối các pullback → chờ nến lớn (nến ATR) đóng cửa phá trendline → entry; SL sát dưới/trên râu nến quét; TP tại vùng S/R đối diện — `trading_exp_9.md`.
- **Supply/Demand zone (yoshi_14, yoshi_17)**: vùng Supply = cây nến tăng cuối cùng trước đợt giảm mạnh (hoặc nến tạo FVG); Demand = cây nến giảm cuối cùng trước đợt tăng mạnh; tiêu chuẩn vùng: có Inefficiency/FVG + BOS + khoảng đẩy xa (pushed distance) — `trading_yoshi_14.md`.
- **Order Flow 3 loại vùng**: Range S&D (hộp nhiều nến tích lũy, lấy High–Low cả biên độ), Pivot S&D (1–2 nến: nến “Buy to Sell”/“Sell to Buy” — nến trước bị nến sau đóng cửa vượt đáy/đỉnh), Fractal S&D (inside bar, dâu nến STB/BTS, dâu nến lớn) — `trading_yoshi_9.md`.
- **8 tiêu chí vùng S/D xác suất cao**: BOS, Flip Zone, Sweep Zone, Inducement phía trước (không có → 90% là bẫy), Stacked HTF, HTF Alignment, Premium/Discount 50%, Unmitigated (First Touch) — `trading_yoshi_9.md`.
- **Inducement**: vùng cản trung gian phía trước vùng cản thực (Actual Zone) với Imbalance/Gap phía sau → bỏ qua; Actual Zone = vùng khởi phát cú đẩy phá vỡ cấu trúc HTF — `trading_yoshi_1.md`; Fake BOS khi giá phá đỉnh nhưng nhịp trước chưa hồi về 50% Fib (Discount); Fake CHOCH khi phá đỉnh swing trong downtrend nhưng chưa chạm 50% Fib (Premium) — `trading_yoshi_6.md`.

### 3.4 FVG / Imbalance / IFVG
- **FVG tăng (3 nến)**: `candle_3.low > candle_1.high` → vùng FVG `[candle_1.high, candle_3.low]`; FVG giảm: `candle_3.high < candle_1.low` — `trading_exp_4.md`, `trading_yoshi_3.md` (khi có cụm 3 nến).
- **FVG invalid**: giá đóng cửa xuyên qua biên ngoài cùng của FVG (dưới đáy với FVG tăng / trên đỉnh với FVG giảm) — `trading_yoshi_3.md`.
- **5 bộ lọc FVG**: (1) Unmitigated (chưa từng chạm); (2) kích thước lớn nhất trong các FVG cùng vùng; (3) vị trí: Buy chỉ FVG ở nửa dưới 50% biên độ sóng (Discount), Sell chỉ FVG nửa trên (Premium); (4) tránh FVG đâm thẳng vào Key Level lớn; (5) ưu tiên FVG hình thành ngay sau BOS — `trading_yoshi_3.md`.
- **Premium/Discount (50%)**: `equilibrium_50 = (range_high + range_low)/2`; Buy chỉ khi FVG nằm trong Discount (`fvg_top <= 50%`), không mua FVG ở Premium — `trading_exp_4.md`.
- **Entry FVG**: điểm giữa FVG (midline 50%) bằng Gann Box; SL ngoài biên đối diện của FVG; TP 1:2 — `trading_yoshi_3.md`.
- **IFVG**: FVG tăng bị nến đóng cửa xuyên thủng xuống → đổi thành kháng cự; giá hồi chạm vùng IFVG lần đầu → Sell; SL trên đỉnh FVG; TP 1:2; chỉ dùng 1 lần (nếu giá cắt qua lại nhiều lần thì hủy) — `trading_yoshi_3.md`, `trading_exp_3.md`.
- **Imbalance trong giao dịch Order Flow**: Imbalance = vùng giá còn mở (khoảng trống chưa retest); Inducement nằm trước vùng thực sự — `trading_yoshi_9.md`.

### 3.5 Fibonacci / OTE / 50% / Round numbers
- **OTE (Trading Miền Trung)**: vùng `0.618–0.79` (hoặc `0.618–0.786`), mốc quan trọng nhất `0.705`; Entry tại `0.705`, SL tại `1.0` (đỉnh/đáy sóng), TP tại `0.0` (đỉnh/đáy đối diện) → R:R hiển thị `2.39` = 0.705/0.295 — `trading_mientrung_10.md`, `trading_mientrung_11.md`.
- **Hồi 80% sóng tăng**: vùng điều chỉnh giữa `0.79` và `0.886` là vùng đảo chiều tiềm năng, không đuổi lệnh Sell ở đáy nhịp giảm — `trading_mientrung_12.md`.
- **Fib 0.31 của trading_exp_7**: tác giả đặt mốc `0` ở đáy sóng, `1` ở đỉnh sóng; mức `0.31` tương đương hồi lại ~69% chiều dài (gần vùng OTE 0.705); Entry tại `0.31`, SL phía ngoài đáy sóng, TP tại đỉnh sóng (mốc 1.0) — `trading_exp_7.md`.
- **Fib 61.8% (Golden Zone)**: lọc FVG trùng mức Fib 61.8% của sóng đẩy gần nhất; nến xác nhận đóng cửa trong/trên FVG — `trading_yoshi_3.md`.
- **Weak/Strong pullback (MA50 + Fib 0.382/0.5/0.618)**: pullback dừng trên mức 0.382 (hoặc 0.618 nếu đặt Fib ngược chiều) = Weak Pullback → mua tiếp; xuyên sâu qua 0.382 = Strong Pullback → không mua — `trading_yoshi_10.md`.
- **Quy tắc 50% sóng**: nhịp hồi không quá 50% độ dài sóng tăng trước; nếu hồi đúng 50% rồi bật lên → tín hiệu tiếp tục — `trading_exp_12.md`.
- **Round numbers**: dùng mốc tâm lý tròn ($326 của AAPL) làm TP — `trading_exp_1.md`; mốc 412 làm TP — `trading_yoshi_11.md`; **ngược lại**, `trading_yoshi_12.md` cấm chốt lời theo mức Fibonacci mở rộng hoặc số tròn tùy ý (xem §7).

### 3.6 Volatility compression → expansion & ATR
- **Nén rồi bung (volume/nến)**: cụm nến thân nhỏ (NR7) sau xu hướng → báo hiệu sắp bung/đảo chiều; breakout qua high/low nến NR7 là tín hiệu — `trading_exp_12.md` (không ngưỡng số, có ví dụ minh họa NR7 = nến hẹp nhất 7 phiên).
- **Bollinger Band co thắt → mở rộng** (M30/M15): dải Band trước đó co thắt, sau đó bung mở & chúc xuống/ngửa lên + nến đóng cửa bám dải ngoài → phá Band bám xu hướng; chờ hồi về SNR rồi vào lệnh thuận xu hướng — `trading_mientrung_9.md`.
- **ATR candle**: nến lớn (ATR) dùng để xác nhận phá trendline — `trading_exp_9.md` (không nêu chu kỳ ATR/hệ số).
- **Nến thân lớn/nhỏ**: định nghĩa định tính “thân dài vượt trội so với nến xung quanh” — `trading_exp_12.md`, `trading_yoshi_13.md`; không có ngưỡng số.
- **Giao dịch nén thanh khoản**: đoạn đi ngang ngay trước cú bung mạnh tạo FVG → vùng Supply/Demand có FVG có xác suất cao hơn — `trading_yoshi_14.md`.

### 3.7 Volume / Order Flow
- **Chu kỳ dòng lệnh**: Range → Initiation → Mitigation → Continuation — `trading_yoshi_9.md`.
- **Nỗ lực - Kết quả (Effort vs Result)**: volume lớn + thân dài = đúng hướng; volume lớn + thân nhỏ/giá đi ngang = hấp thụ (cảnh báo) — `trading_yoshi_18.md`.
- **Bể thanh khoản (liquidity pool)**: điểm tập trung Stop Loss / lệnh chờ Breakout: ngoài đỉnh/đáy xoay chiều, trên Equal Highs, dưới Swing Low, quanh S/R — `trading_yoshi_18.md`, `trading_yoshi_12.md`.
- **Sweep thanh khoản = stop hunt**: giá vượt qua cản để quét SL rồi nhanh chóng đảo chiều (V-shape reaction) — `trading_yoshi_12.md`.

---

## 4. Quy tắc SL/TP/R:R và quản lý lệnh

### 4.1 Quy tắc đặt Stop Loss
- **Sau râu nến quét thanh khoản**: SL đặt ngay phía trên đỉnh râu nến quét (Short) / phía dưới đáy râu nến quét (Long) — `trading_exp_9.md`, `trading_yoshi_1.md`, `trading_yoshi_5.md` (`Lowest_Low` của pha thao túng), `trading_yoshi_12.md` (`Sweep_High + buffer`/`Sweep_Low - buffer`).
- **Vùng cản**: SL phía trên vùng kháng cự / dưới vùng hỗ trợ — `trading_exp_9.md`, `trading_yoshi_9.md`, `trading_nnh_10.md`; SL dưới đáy/thân nến trước Engulfing — `trading_nnh_1.md`; SL dưới/trên wick nến Control-Shift — `trading_yoshi_13.md`.
- **Khoảng cách cố định (XAUUSD, 5–7 giá)**: sau cú xả mạnh, SL đặt phía trên vùng kháng cự khoảng `5–7 giá` — `trading_mientrung_3.md`; SL phía trên râu vùng kháng cự “một chút xíu, tầm 5 giá” (ví dụ: râu ~4,148 → SL ~4,153) — `trading_mientrung_14.md`.
- **Theo cấu trúc Fibonacci**: SL tại mốc Fib `1.0` hoặc trên mốc `0.79` — `trading_mientrung_10.md`, `trading_mientrung_11.md`.
- **Dưới/trên vùng cản thật**: SL ngoài True Structure Point (đỉnh/đáy cấu trúc thật), không đặt theo trendline — `trading_yoshi_2.md`.
- **Dưới đáy/đỉnh vùng cung cầu**: SL dưới `Demand_Zone.Low - buffer` / trên `Supply_Zone.High + buffer` (buffer UNSPECIFIED) — `trading_yoshi_9.md`, `trading_yoshi_17.md`.
- **SL theo OB**: SL tại mép cuối vùng OB (backtest cơ bản) hoặc cách đáy OB vài pip; entry tại mép đầu OB + spread — `trading_yoshi_8.md`.
- **SL theo nến tín hiệu**: SL tại Low (Buy)/High (Sell) của nến tín hiệu (Pin bar/Tailed bar/Doji/Engulfing) — `trading_yoshi_7.md`, `trading_yoshi_4.md`, `trading_nnh_1.md`; trong ví dụ Heikin Ashi, SL dưới râu nến thấp nhất cụm phản ứng — `trading_yoshi_4.md`.
- **SL theo hộp range**: SL tại `RANGE LOW` (ORB M15) — `trading_exp_2.md`.
- **SL theo bollinger band**: SL dưới dải Bollinger + dưới râu nến từ chối H4; H1: SL dưới râu nến H1 gần nhất tạo phản ứng (ví dụ khoảng cách `4.36 giá`) — `trading_mientrung_8.md`.
- **SL theo bước sóng**: Fibo 1.0 — `trading_mientrung_10.md`; SL tại đáy râu quét tạo đáy `- buffer` — `trading_yoshi_12.md`.
- **SL = vị trí mất hiệu lực FVG**: ngoài biên đối diện FVG — `trading_yoshi_3.md`.
- **SL cho Cuối tuần/ngày cụ thể**: không có quy tắc riêng; `trading_yoshi_8.md` khuyên tránh T2/T6 do thanh khoản mỏng.

### 4.2 Quy tắc Take Profit
- **R:R tối thiểu**:
  - `MIN_RR = 2.0` (1:2) — `trading_exp_1.md`, `trading_nnh_1.md` (R2–R3, có thể R1 nếu xấu), `trading_yoshi_4.md` (2:1), `trading_yoshi_5.md` (≥2:1), `trading_yoshi_7.md` (≥2:1), `trading_yoshi_8.md` (1:2), `trading_yoshi_11.md` (≥2R), `trading_nnh_10.md` (≥R2).
  - `1:3` trở lên — `trading_yoshi_2.md` (≥1:3), `trading_yoshi_9.md` (Fixed 3R).
  - `1:4–1:10` — `trading_mientrung_6.md` (1:4–1:10), `trading_mientrung_8.md` (1:4–1:7), `trading_yoshi_14.md` (~1:4).
  - `1:1.5–1:3` — `trading_yoshi_17.md`.
  - `1:2.39` (công thức Fib OTE 0.705/0.295) — `trading_mientrung_10.md`; `1:5.63` (OTE 0.618–0.85) — `trading_mientrung_11.md`; `1:6.5` (CHoCH) — `trading_mientrung_12.md`; `1:2.81` (Sell Limit XAUUSD 2H) — `trading_nnh_3.md`.
- **TP theo cấu trúc / mục tiêu giá**: đỉnh/đáy swing đối diện (`Swing High/Low`), vùng S/R gần nhất, `Previous High/Low`, đỉnh thất bại (Failed High) — `trading_yoshi_1.md`, `trading_yoshi_2.md`, `trading_yoshi_17.md`, `trading_yoshi_5.md`.
- **TP theo thanh khoản**: TP1 tại Equal Lows/Highs gần nhất; TP2 tại External Liquidity / biên đối diện của Trading Range — `trading_yoshi_12.md`.
- **TP theo chiều cao mô hình (chart pattern)**: TP cách Entry một khoảng tương đương chiều cao mô hình tích lũy / đoạn tăng trước — `trading_nnh_6.md`.
- **TP theo hộp range**: biên đối diện của Range (Range-Bound Bounce) — `trading_yoshi_7.md`; TP1 tại `Asia_High` (hoặc cạnh đối diện phiên Á) — `trading_yoshi_15.md`.
- **TP theo round number**: mốc tâm lý tròn — `trading_exp_1.md`, `trading_yoshi_11.md` (nhưng `trading_yoshi_12.md` cấm — xem §7).
- **TP cố định R**: Fixed R method 3R, Set-and-Forget — `trading_yoshi_9.md`; TP 2R cố định — `trading_yoshi_4.md`, `trading_yoshi_3.md` (1:2).
- **TP động (trailing)**: gồng theo EMA (thoát khi EMA co cụm/cắt nhau) — `trading_exp_13.md`; trailing theo Protected High/Low sau mỗi BOS — `trading_yoshi_14.md`; trailing theo các Higher Low mới — `trading_yoshi_8.md`; dời SL theo nến đỏ cao nhất mới (One-Candle Rule) — `trading_exp_1.md`; dời SL về mức hòa vốn sau khi có phản ứng rút râu — `trading_mientrung_8.md`, `trading_mientrung_3.md`.

### 4.3 Quản lý lệnh: breakeven, partial, trailing, time-stop, session-close
- **Breakeven**: chỉ dời SL về hòa vốn sau khi giá có lợi nhuận ban đầu (phản ứng rút râu ngay khi chạm band) — `trading_mientrung_8.md`; sau cú hồi hòa vốn cần khoảng trống để “kéo SL về hòa vốn” — `trading_exp_12.md`; cảnh báo dời SL hòa tại giờ quét SL (12:30) dễ bị “đá SL hòa” — `trading_exp_6.md`.
- **Partial TP**: không nêu quy tắc số ở hầu hết file (UNSPECIFIED); chỉ `trading_yoshi_12.md` nhắc **chốt lời 2 phần** (TP1 tại thanh khoản gần nhất, TP2 tại vùng thanh khoản đối diện) nhưng không nêu % khối lượng.
- **Time-stop / hết hiệu lực lệnh chờ**: lệnh chờ BB H1 chỉ có hiệu lực trong nến H1 hiện tại (tối đa 60 phút), nếu hết nến mà chưa khớp phải hủy và tính lại — `trading_mientrung_8.md`; `trading_mientrung_9.md` nêu BB H1 đổi sau 1 giờ, H4 đổi sau 4 giờ.
- **Session-close / Hard exit**: đóng toàn bộ lệnh trước/đúng `17:00` giờ UK (5 PM Rule), hủy mọi lệnh chờ; không giữ lệnh intraday qua đêm — `trading_yoshi_15.md`; đóng lệnh khi hết khung giờ phiên giao dịch mà chưa có xác nhận — `trading_yoshi_12.md` (trong logic).
- **Giới hạn số lần trade / vùng cản**: tối đa `1–2 lần` trade trên một vùng cản, thất bại 2 lần coi như vùng cản vô hiệu — `trading_mientrung_9.md`; Pending Support/Resistance chỉ dùng `1 lần` (tối đa 1–2 lần) — `trading_mientrung_3.md`; FVG/IFVG chỉ dùng lần chạm đầu — `trading_yoshi_3.md`; tối đa `1 lệnh/ngày` — `trading_mientrung_8.md`.
- **Max consecutive losses**: không file nào quy định; `trading_yoshi_8.md` chỉ báo cáo backtest có chuỗi thua liên tiếp tối đa 5 lệnh.
- **Quy tắc 17:00 và chốt lời**: không giao dịch sau 17:00 giờ UK; nếu có lợi nhuận trong ngày → chốt — `trading_yoshi_15.md`.
- **Không gồng lỗ**: khi cản bị xuyên thủng, cắt lỗ, không trung bình giá — `trading_mientrung_9.md`.

### 4.4 Rủi ro mỗi lệnh, kỳ vọng thống kê, hướng dẫn high-winrate/low-RR
- **Tối đa 1–2% rủi ro/lệnh**? Không có file nào nêu % cụ thể, trừ `trading_yoshi_8.md`: backtest dùng **rủi ro 2% tài khoản/lệnh**, mục tiêu 4% (R:R 1:2), trên tài khoản $10,000 → lệnh đầu rủi ro $200.
- **Kết quả backtest 100 setup EURUSD 1H** (`trading_yoshi_8.md`): 28 setup hủy (28%), 72 lệnh thực thi, 31 thắng/41 thua → winrate `43.06%`, tỷ lệ hòa vốn lý thuyết 34% (với 1:2), Profit Factor `1.51`, Max DD `9.93%` (~10%), Net PnL `+47.33%` (+$4,733.37 → $14,733.37), chuỗi thắng liên tiếp max 3, chuỗi thua liên tiếp max 5, Edge Score 82.27.
- **Tuyên bố winrate cao**: Tyler (TG Capital) ~`90%`, R:R từ `20R` trở lên, ~`10 setup/năm` mỗi cặp tiền — `trading_exp_13.md` (chưa kiểm chứng); ví dụ kiểm chứng 7.98R (EURUSD) & 5.38R (XAUUSD) — `trading_exp_13.md`.
- **One-candle rule ví dụ**: rủi ro $0.80–0.90/cổ phiếu, TP $326 → lợi nhuận $1,620, R:R >1:3; Short TSLA rủi ro $100 → TP $200 (1:2) — `trading_exp_1.md`.
- **Tỷ lệ bù lỗ**: 1 lệnh thắng bù được `10`, `20` hoặc “mấy chục” lệnh thua — `trading_mientrung_12.md`, `trading_mientrung_14.md` (“1 lệnh gồng lãi tốt bù hàng trăm lệnh dò”).
- **Chấp nhận winrate < 50% với RR 1:2**: cần thắng >34% để hòa vốn — `trading_yoshi_8.md`.
- **Hướng dẫn high-winrate low-R:R**: `trading_exp_13.md` (chọn lọc cực kỳ, 10 setup/năm, tỷ lệ thắng ~90% theo tuyên bố); `trading_mientrung_8.md` “1 lệnh/ngày, RR 1:4–1:7”; `trading_nnh_1.md` khuyên R:R vừa phải R2–R3, nếu thị trường xấu chốt R1 để tránh giá quay đầu.
- **Quản lý vốn**: không dùng tiền tiết kiệm gia đình, chỉ dùng vốn nhỏ, không vay, không all-in — `trading_nnh_2.md`, `trading_mientrung_12.md`; `trading_yoshi_18.md`: “Max Risk = Known Amount”, ưu tiên quản trị rủi ro trước lợi nhuận.
- **Tham số bot SNR System (tham khảo từ UI)**: `RR` 2.000 và 5.000, `Lot` 0.01–10.00, `Cách giá` 1.5/11.0, `Max pending 10`, `Max lệnh DCA 5`, `Khoảng DCA` 1.0/3.0, `Hệ số nhân` 2.0, `Trailing` 200/100/15/20 hoặc 300/150/15/20 — `trading_mientrung_13.md` (chỉ là tham số hiển thị, không phải quy tắc chuẩn).

---

## 5. Tránh bẫy tin tức / spread giãn / giờ xấu

### 5.1 Tin tức
- **Tránh giao dịch lúc ra tin mạnh (CPI, Non-farm...)**: giá giật rất mạnh, quét cả hai đầu; tra cứu lịch trên Forex Factory; “Set and Forget” khi đã đặt lệnh; nếu đang có lệnh và tin ra mạnh → thoát sớm — `trading_nnh_9.md`.
- **Hedging 2 đầu (kỹ thuật đánh tin)**: chỉ áp dụng khi tin loại `Non-Farm`, `CPI`, `GDP`, `FED`; điều kiện bắt buộc: 3–4 ngày trước tin *biến động rất lớn* và ngày ra tin *co hẹp biên độ gần như không biến động*; vào lệnh đúng `5–10 giây` trước giờ tin; 2 tài khoản độc lập (1 Buy-only, 1 Sell-only), đòn bẩy 1:2000 hoặc vô cực; mỗi tài khoản nạp đúng `1R` (ví dụ 10 USD hoặc 50 USD); SL = Stop out toàn tài khoản; nếu cả tuần biến động trung bình/yếu → không áp dụng — `trading_mientrung_4.md`.
- **Sau cú xả do tin**: tuyệt đối không dò đáy Buy; hướng chủ đạo Sell, chờ retest vùng hỗ trợ bị phá (R→S) — `trading_mientrung_3.md`.
- **Tin FED**: nến FED biên độ lớn xuất hiện; sau cú quét đáy, chờ cụm nến xanh bao phủ nến đỏ trước khi mua — `trading_mientrung_7.md`.
- **Bỏ qua setup nếu có tin tác động mạnh (high-impact news)** làm méo cấu trúc phiên; tránh máy móc áp dụng quy tắc phiên vào ngày tin — `trading_yoshi_15.md`.
- **Không giao dịch trong giờ ra tin mạnh**: chỉ ra Forex Factory — `trading_nnh_9.md`.

### 5.2 Spread / trượt giá
- **Cộng spread khi đặt Limit**: giá phản ứng với OB chỉ trong phạm vi 1 pip; nếu spread giãn, lệnh Limit đặt sát mép có thể không khớp hoặc dính SL sớm; cần cộng thêm spread vào điểm Entry khi Mua — `trading_yoshi_8.md`.
- **Buffer SL**: hầu hết file để buffer UNSPECIFIED; `trading_yoshi_12.md` dùng `Sweep_High + buffer` / `Sweep_Low - buffer`; `trading_yoshi_9.md` dùng `Zone.Bottom - Buffer_Spread`; `trading_yoshi_14.md` ghi “buffer spread” tại SL.

### 5.3 Giờ xấu / ngày xấu
- **3 mốc giờ giao phiên quét SL (giờ VN)**: `08:00`, `12:30`, `20:30` → không đặt lệnh Limit, chỉ vào tay sau nến rút chân; cẩn thận SL hòa — `trading_exp_6.md`.
- **Tránh phiên Á (FX)**: khối lượng thấp, tích lũy, dễ nhiễu — `trading_yoshi_12.md`.
- **Tránh phiên Âu với XAUUSD**: sideway/quét râu hai đầu sau sóng mạnh phiên Á; không FOMO cuối phiên sáng — `trading_exp_5.md`.
- **Không giao dịch sau `17:00` giờ UK** — `trading_yoshi_15.md`.
- **Tránh đầu tuần/cuối tuần (Mon/Fri)**: thanh khoản mỏng; ưu tiên thứ Ba–Năm, phiên London/NY — `trading_yoshi_8.md`.
- **Hạn chế cặp ngoại lai (Exotics)** vì đặc tính phiên sai lệch — `trading_yoshi_15.md`.
- **Thị trường chuyển pha / biến động mạnh - thao túng**: từ tháng 3 (năm 2026 theo dữ liệu video) vàng đóng cửa dưới EMA 200 hằng ngày → nhiều thao túng, không mù quáng mua tại mọi nhịp điều chỉnh — `trading_exp_9.md`.
- **Hạn chế giao dịch khi giá đi ngang không xu hướng (choppy sideway)** — `trading_exp_10.md`, `trading_nnh_7.md`.

### 5.4 Không có trong KB
- Không file nào nêu **giờ rollover / spread giãn theo giờ** hay quy tắc **ngày lễ (holiday)**.

---

## 6. Danh sách ý tưởng chiến lược ứng viên định lượng hóa được (15 dòng)

1. **ORB M15/M5 (Opening Range Breakout & Retest)** — Trigger: nến M15 đầu phiên (09:30 EST) đóng cửa → range high/low; nến M5 đóng cửa ngoài range; chờ retest vùng hỗ trợ dưới RANGE HIGH/trendline; SL = RANGE LOW; TP = R:R ~2.0. Nguồn: `trading_exp_2.md`.
2. **One-Candle Scalping 60 phút** — Trigger: Daily HH/HL (hoặc LL/LH) + trong 09:30–10:30 EST (tối đa 11:00) → xác định nến đỏ cao nhất trong nhịp đẩy tăng trên M1 (nến xanh thấp nhất trong nhịp đẩy giảm) → Buy/Sell khi retest vùng nến; SL dưới/trên đáy/đỉnh nến; TP ≥2R hoặc round number; trail theo nến đỏ cao nhất mới. Nguồn: `trading_exp_1.md`.
3. **London Open EMA Stack + FVG** — Trigger: khung M30, 03:00–06:30 giờ NY; EMA 5>9>13>21>200 (hoặc ngược lại) và giá trên/dưới EMA200; FVG 3 nến; giá hồi về FVG + nến từ chối có râu dài + nến kế tiếp đóng cửa không vượt High của nến từ chối; SL = Low nến từ chối; TP = thoát khi EMA co cụm/cắt nhau (không TP cố định). Nguồn: `trading_exp_13.md`.
4. **Liquidity Sweep + CHoCH + OTE (vàng)** — Trigger: xu hướng HTF + giá quét Swing High/Low; CHoCH; kéo Fib trên sóng CHoCH → entry tại 0.705 (vùng 0.618–0.79); SL tại 1.0 (đỉnh/đáy sóng); TP tại 0.0 (đáy/đỉnh đối diện); R:R ~2.39. Nguồn: `trading_mientrung_10.md`, `trading_mientrung_11.md`.
5. **First 5-Minute Candle + Reclaim Entry** — Trigger: 09:30 EST, 90 phút đầu; levels: High/Low nến M5 đầu tiên, Premarket H/L (04:00–09:30 EST), PDH/PDL (09:30–16:00 hôm trước); giá phá level + retest → Entry; SL dưới nến xung lực/đóng cửa ngược; TP ≥2R; nếu SL mà cấu trúc chưa vỡ (Structure Invalidation Level chưa chạm) → chờ nến M1 đóng cửa mạnh vượt lại level → Reclaim Entry; TP = TP ban đầu. Nguồn: `trading_yoshi_11.md`.
6. **Engulfing / Pin Bar Engulfing Retest (M15 lọc H1/M30)** — Trigger: Engulfing body nến 1 ≥1.5–2× body nến 2; không có mẫu nến ngược chiều trên H1/M30; entry Limit tại Open nến trước (đối với Short là nến xanh trước; đối với Long là nến đỏ/Pin Bar trước); SL ngoài râu nến trước; TP R2–R3 (R1 nếu setup yếu). Nguồn: `trading_nnh_1.md`.
7. **Asian Range Sweep → London Push → NY Reversal (giờ UK)** — Trigger: Asia range 01:00–07:00 UK; 07:00–08:00 sweep Asian High/Low; 08:00 London M15 đóng cửa quay lại trong range → Entry; SL ngoài đỉnh/đáy vừa quét; TP1 = biên đối diện phiên Á; TP2 = London push; đóng lệnh trước 17:00 UK; bỏ qua ngày tin mạnh. Nguồn: `trading_yoshi_15.md`, `trading_yoshi_6.md`.
8. **Heikin Ashi Doji reversal tại S/R** — Trigger: khung 5m Heikin Ashi; vùng cản = hộp từ râu đến thân nến swing; giá chạm vùng + nến HA Doji (thân ≤ ~15% range, râu trên/dưới >30%); Entry tại High (Long)/Low (Short) của nến Doji; SL ngoài râu cụm phản ứng; TP 2R; không dùng khung 1m. Nguồn: `trading_yoshi_4.md`.
9. **Bollinger Band + RBS/RBS H1-H4 (1 lệnh/ngày)** — Trigger: BB(20, SMA, Close, 2σ); H4: uptrend + vùng RBS + giá chạm Middle Band H4 → Buy; H1: Lower Band H1 nằm dưới sát RBS H1 → Buy khi giá chạm Lower Band; SL dưới râu nến H1 phản ứng (ví dụ 4.36 giá); dời SL về BE sau khi giá bật lên; TP RR 1:4–1:7 hoặc đỉnh cũ; entry chỉ hiệu lực trong 1 nến H1. Nguồn: `trading_mientrung_8.md`.
10. **50% Body Reversal + 50% Pullback Filter** — Trigger: nến trước giảm, nến hiện tại đóng cửa ≥50% thân nến trước (`close >= close[1] + 0.5*(open[1]-close[1])`) hoặc pullback ≤50% sóng đẩy; đỉnh Swing Point trước đó chỉ có 1–2 nến; không mua nếu swing point có nhiều nến trùng nhau. Nguồn: `trading_exp_12.md`.
11. **SNR 2-touch + Liquidity Sweep + Trendline Break (XAUUSD M5)** — Trigger: xu hướng xác nhận EMA200 (D1/M5); vùng S/R hình thành sau ≥2 lần chạm; giá quét qua hộp S/R 1–2 nến; trendline nối các nhịp hồi vẽ được; nến lớn (ATR) đóng cửa phá trendline → Entry; SL sát ngoài râu quét; TP tại vùng S/R đối diện. Nguồn: `trading_exp_9.md`.
12. **Pending Support/Resistance từ cặp nến áp đảo (first touch)** — Trigger: nến nhỏ (đỏ/xanh) + nến sau áp đảo đóng cửa vượt High/Low nến nhỏ; kẻ đường tại Open nến nhỏ; giá chạm lần đầu → Entry; SL ngoài râu (setup sau cú xả tin: SL 5–7 giá, TP đáy wick cú xả, dời SL về BE khi rút râu); tối đa 1–2 lần chạm; thủng vùng → hủy. Nguồn: `trading_mientrung_3.md`.
13. **Order Block 3-filter + scoring + Multi-TF CHOCH** — Trigger: OB có Inefficiency + BOS/CHOCH + Unmitigated; +1 điểm nếu có sweep Equal Lows/Highs trước hoặc trước OB; -1 nếu có Gap + OB2 dưới; chỉ ưu tiên T3–T5, London/NY; HTF OB bị chạm → LTF (4H→15m, 1H→5m, 15m→1m) chờ CHOCH → vào theo LTF OB (entry = OB High + spread, SL = OB Low − buffer) hoặc vùng Fib 0.618–0.786; SL dưới đáy OB; TP tại HTF Supply/đỉnh kế tiếp hoặc 1:2; trailing theo Higher Low mới. Nguồn: `trading_yoshi_8.md`.
14. **FVG đa bộ lọc + Inversion FVG + FVG+Fib61.8** — Trigger: FVG unmitigated, kích thước lớn, vị trí Discount (<50%) cho Buy, không đối diện Key Level lớn, tốt nhất sau BOS; entry tại midline 50% FVG; SL ngoài biên đối diện; TP 1:2; Inversion FVG: FVG tăng bị đóng cửa xuyên thủng → Sell khi retest lần đầu, SL trên Top FVG, TP 1:2; FVG+Fib61.8: FVG gần Fib 61.8%, nến xác nhận đóng cửa trên FVG. Nguồn: `trading_yoshi_3.md`.
15. **TLS 30M→5M / Break & Retest cản** — Trigger: HTF 30M và LTF 5M cùng xu hướng (HH/HL hoặc LH/LL); impulse phá kháng cự/hỗ trợ → vùng đổi vai; pullback về vùng đó + nến Pin bar/Tailed bar đóng cửa trên 5M → Market entry tại Close nến tín hiệu; SL ngoài vùng cản; TP ≥2:1 hoặc key level kế tiếp; không vào lệnh giữa range; Range-bound: chạm biên + sweep 30M + tailed bar 5M → TP biên đối diện. Nguồn: `trading_yoshi_7.md`.

---

## 7. Điểm đáng chú ý / mâu thuẫn giữa các nguồn

1. **Múi giờ & mốc phiên không đồng nhất**: `trading_yoshi_15.md` dùng giờ UK (Asia 01:00–07:00, London 08:00–12:00, NY 13:00–17:00); `trading_yoshi_12.md` dùng EST (London 3:00 AM, NY 9:30 AM, overlap 8:00–11:00 AM); `trading_exp_13.md` dùng 03:00–06:30 giờ NY cho “London” (bằng 15:00–18:30 VN mùa đông, 14:00–17:30 VN mùa hè — chính file này ghi cả hai); `trading_exp_2.md` mâu thuẫn 09:00 (lời nói) vs 09:30 (chart); `trading_exp_5.md`/`trading_exp_6.md` dùng giờ VN. Không có múi giờ duy nhất, cần chuẩn hóa khi code.
2. **“Tránh phiên London/Âu” vs “London là phiên tốt nhất”**: `trading_exp_5.md` khuyên tránh phiên Âu cho XAUUSD (sideway/pullback sau sóng Á) trong khi `trading_exp_13.md`, `trading_yoshi_8.md`, `trading_yoshi_12.md` ưu tiên London/NY. Khác biệt do thị trường: XAUUSD hành vi phiên khác với FX majors; đồng thời `trading_yoshi_12.md` khuyên tránh phiên Á còn `trading_exp_5.md` xem phiên Á (8:30–9:00 VN) là khung giờ tốt cho vàng.
3. **Giờ đặt Limit xấu**: `trading_exp_6.md` cấm đặt lệnh Limit tại 08:00/12:30/20:30 giờ VN (12:30 trưa thuộc phiên Á) nhưng nhiều chiến lược khác yêu cầu đặt Limit tại điểm retest/đầu vùng cản (ví dụ `trading_mientrung_3.md`, `trading_nnh_1.md`, `trading_yoshi_3.md`). Giờ VN 12:30 = 05:30 UTC (đầu phiên London theo một số định nghĩa), cần đối chiếu trước khi áp dụng.
4. **Round numbers / TP tâm lý**: `trading_exp_1.md` và `trading_yoshi_11.md` dùng số tròn tâm lý làm TP; `trading_yoshi_12.md` lại cấm “chốt lời theo các mức Fibonacci mở rộng hoặc các mức giá làm tròn tùy ý”.
5. **Định nghĩa CHOCH/BOS**: `trading_exp_7.md` yêu cầu BOS = thân nến đóng cửa, CHOCH chỉ cần râu nến; `trading_yoshi_16.md` yêu cầu **cả** BOS và CHOCH (Major) phải đóng thân nến, chỉ quét râu là Invalid; ngoại lệ “exceeding second wick” chỉ có trong `trading_yoshi_16.md`.
6. **Hướng kéo Fib & mức OTE**: `trading_exp_7.md` dùng mức 0.31 nhưng tác giả đặt 0 ở đáy → thực chất là hồi ~69% (gần 0.705); `trading_mientrung_10.md` dùng OTE 0.618–0.79, mốc chính 0.705; `trading_yoshi_3.md` dùng Fib 61.8%; `trading_yoshi_10.md` lúc nói 0.382 (mạnh nếu dưới 0.382) lúc chart lại chỉ 0.618 (do đảo chiều kéo Fib) — chính file này ghi nhận mâu thuẫn nội tại.
7. **Winrate vs R:R**: `trading_yoshi_8.md` backtest RR 1:2 chỉ cần thắng 34% là hòa vốn (thực tế 43.06%); `trading_exp_13.md` tuyên bố winrate ~90% và R:R từ 20R trở lên; `trading_mientrung_12.md` nói 1 lệnh thắng bù 10–20 lệnh thua (ngụ ý winrate rất thấp) nhưng ngay sau đó lại nói “số lần thắng phải nhiều hơn số lần thua” (ngụ ý >50%) — nội tại mâu thuẫn; `trading_nnh_1.md` nhấn mạnh R:R càng cao xác suất thắng càng giảm, R2–R3 là tối ưu; `trading_yoshi_12.md` nói R:R cao không đồng nghĩa winrate cao.
8. **SL quá sát / không có SL mềm**: `trading_mientrung_4.md` dùng Stop out (cháy tài khoản) thay cho SL, mỗi tài khoản nạp đúng 1R; `trading_nnh_3.md` trên màn hình hiển thị mức SL `-1,104.51 USD` tương đương `-102.10%` tài khoản (all-in); `trading_nnh_2.md` đặt SL (4592.898) chỉ cách vạch Stop Out (4591.781) khoảng 1.1 giá với đòn bẩy 1:không giới hạn — nghịch lý so với lời khuyên “đóng học phí ít thôi” trong cùng video; đây là các ngoại lệ rủi ro cực lớn, không nên xem là mẫu chuẩn.
9. **SL “vài giá” vs SL theo cấu trúc**: `trading_mientrung_2.md` SL “vài giá”; `trading_mientrung_3.md` SL 5–7 giá; `trading_mientrung_14.md` SL ~5 giá trên râu nhưng ví dụ thực tế entry 4,145 → SL 4,153 (8 giá); `trading_mientrung_6.md` SL trên râu cao nhất của vùng sideway; các file yoshi đặt SL ngoài râu quét/True Structure Point/OB — khác biệt giữa scalping vàng (SL rất ngắn) và SMC (SL cấu trúc rộng hơn, RR cao).
10. **OB định nghĩa khác nhau**: `trading_exp_3.md` OB = nến cuối đóng cửa ngược hướng trước dịch chuyển; `trading_yoshi_15.md` nói OB giảm là “nến tăng cuối cùng trước cú giảm mạnh” (một nến) nhưng hình lại khoanh cặp nến; `trading_yoshi_14.md` cho phép chọn toàn bộ nến tạo FVG hoặc nến ngược màu cuối cùng trước cú đẩy, và nói hai cách không khác nhau nhiều.
11. **“Fair Value” dùng sai nghĩa**: `trading_exp_1.md` gọi vùng sideway tích lũy là “Fair Value” (khác FVG 3 nến ICT) — chính file ghi chú điều này.
12. **First touch / số lần retest**: `trading_mientrung_3.md` (Pending S/R dùng 1 lần, tối đa 1–2), `trading_mientrung_9.md` (1–2 lần/vùng cản), `trading_yoshi_3.md` (FVG/IFVG một lần), `trading_nnh_1.md` (vùng Engulfing có thể test tới 2 lần vẫn tốt) — không thống nhất; cần tham số hóa.
13. **Vàng: đặc tính phiên Á**: `trading_exp_5.md` nói phiên Á 8:30–9:00 VN chạy sóng 20–30 giá rất mạnh; `trading_yoshi_12.md` lại khuyên tránh hoàn toàn phiên Á — lệch do đối tượng (vàng vs FX).
14. **Định lượng “nến mạnh/nến yếu/râu dài”**: hầu hết file chỉ mô tả định tính (SUBJECTIVE), trừ `trading_nnh_1.md` (body ≥1.5–2×), `trading_yoshi_4.md` (HA Doji, ước lượng 0.15/0.3), `trading_exp_12.md` (50% body, NR7 = 7 phiên), `trading_exp_10.md` (7 nến xanh vs 2 nến đỏ).
15. **Số liệu tuyên bố chưa kiểm chứng**: nhiều file có kết quả ấn tượng nhưng tự ghi “chưa được kiểm chứng” — `trading_exp_4.md` (ảnh thống kê Trade win % 87.23%: 58 thắng / 1 hòa / 7 thua), `trading_exp_13.md` (Tyler: winrate ~90%, R:R từ 20R, 10 setup/năm), `trading_mientrung_4.md` (+1,650 USD), `trading_mientrung_8.md` (RR 7.56), `trading_mientrung_14.md` (+4,929.25 USD), `trading_yoshi_5.md` (+$41,100/ngày), `trading_yoshi_8.md` (backtest 100 lệnh, tự công bố). Cần xem là giả thuyết, không phải bằng chứng.
16. **Khoảng giờ NY/London bị lẫn DST**: `trading_exp_13.md` tự thừa nhận quy đổi giờ NY→VN mùa đông/mùa hè lẫn lộn giữa 02:30/03:00/03:30 và ví dụ tháng 4, tháng 8 vẫn dùng khung 15:00–18:30.
17. **“1 lệnh/ngày” vs “90 phút đầu ngày”**: `trading_mientrung_8.md` giới hạn 1 lệnh/ngày; `trading_exp_1.md` và `trading_yoshi_11.md` giới hạn thời gian 60–90 phút đầu; các file khác không giới hạn số lệnh/ngày.
