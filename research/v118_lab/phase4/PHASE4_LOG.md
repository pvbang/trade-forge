# PHASE 4 LOG — Kiến trúc lợi nhuận thực chiến (Real-Tick, 2021–2026)

Ngày chạy: 2026-12-28. Workspace: `research/v118_lab/phase4/` (`scripts/`, `results/`, `charts/`).
Dữ liệu: real ticks Exness 2021–2026 (đến 2026-12-27) cho `XAUUSD`, `XAGUSD`, `EURUSD`, `USDJPY`, `GBPUSD`, `BTCUSD`, `US500`, `USTEC`, `US30`, `DXY`.
Mọi backtest trong log này là **tick-exact** qua `simlib.py` / simulator chuyên dụng Phase 4, tính đủ spread nhúng trong bid/ask + slippage + commission + swap (DST-aware, triple-swap thứ Tư) trừ khi ghi rõ khác.

---

## 0. Dữ liệu mới & quy ước chi phí

- Tải mới 2021–2026 cho **USTEC** và **US30** từ `ticks.ex2archive.com` (72 file tháng mỗi mã, `data/exness_monthly_ext/{USTEC,US30}`), ingest bằng `phase2/scripts/ingest_ext.py` → `data/ticks_ext/<SYM>/YYYY-MM.parquet` (bid/ask float64) + `data/bars_ext/<SYM>/{M1,M5}.parquet`; cache tick năm `data/ticks_npy_ext/<SYM>_<year>_{ts,bid,ask}.npy` (float32, overlap 7 ngày năm sau) bằng `phase3/scripts/build_ticks_npy_p3.py`.
- Thống kê dữ liệu (từ M5):
  - `USTEC`: 410.205 nến M5 (2021: 66.056 … 2026: 69.268), ~250.6k tick/ngày, giá 12.896 → 27.872, spread M5-avg median 2.59 điểm (p25 1.41 / p75 3.09; median theo năm 2021–24 ~2.7–3.3, 2025–26 ~1.3–1.5).
  - `US30`: 409.816 nến M5, ~122.7k tick/ngày, giá 30.621 → 50.472, spread M5-avg median 4.23 điểm (p25 1.80 / p75 4.73; 2025–26 ~1.5–1.8).
- Chi phí Phase 4 bổ sung trong `scripts/p4lib.py` (bảo thủ, calibrated từ spread thực):
  - `USTEC`: slip 0.5/0.5, comm 0, swap 0 (giả định CFD index qua đêm ~0 — hạn chế), stress_spread 2.6.
  - `US30`: slip 0.8/0.8, comm 0, swap 0 (giả định), stress_spread 4.2.
  - Các mã cũ giữ nguyên `COST` Phase 3 (XAU: slip 0.05, comm 0.07, swap 0.20/đêm, stress_spread 0.125; BTC swap 20/đêm …). Stress 1.5x/2x: nhân slip/comm/swap và cộng thêm `(mult−1)×stress_spread`.
- Helpers: `p4lib.py` (metrics bắt buộc: Annual NetR, MaxDD_R, Calmar, tpd, Positive Months %, Worst Month, Max CL, per-year, 6M/12M; stitched 8 fold 2023H1→2026H2; drop-top-5%; MC random-side), `p4_events.py` (tái dùng `p3_events.mk_ev/sim/simulate_pair_safe`).

---

## 1. Trụ cột 1 — Mổ xẻ pháp y (Forensic Alpha Audit)

### 1.1 Gold Beaver 5.58 — kiến trúc & động cơ

Đọc `ea/Gold Beaver 5.58 HandMapped/GoldBeaverStrategy.mqh` (5.245 dòng). Mode mặc định 38 = Combo Scalper: **UBS** (3 group stop-order quanh pivot H1/M30) + **Titan** (H1 pivot cross + D1 breakout) + **Hoggy** (10 slot pivot H1). Không grid/martingale; lot cố định theo % balance; SL/TP broker; nhiều engine đặt pending đồng thời (rủi ro cụm lệnh tương quan, không trần exposure ngoài margin). Không có lookahead trong source (bar shift ≥1), nhưng phụ thuộc mạnh server-time, throttle 1500 request/24h, virtual-SL modify (tighten <0.3 hoặc <10s lưu ảo rồi đóng market), bỏ qua tester-sync.

**Replica UBS tick-exact** (`scripts/p4_forensic_beaver.py`; numba state machine từng group, scan M5, pivot H1 50 bar / M30 100 bar, buy stop `pivot_high − offset`, sell stop `pivot_low + offset`, SL 3.0, TP 10.0, expiry 738000s, trail sau +0.8 = `bid∓0.8`, spread ≤0.30 tại scan, gap pivot ≥20 USD, 1 vị thế/group):

| Biến thể | n | NetR | AnnR | MaxDD | Calmar | tpd | 2021 | 2022 | 2023 | 2024 | 2025 | 2026 | Drop top5% |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| UBS grp0 (H1, off 2.0) | 904 | +104.0 | +17.3 | 40.5R | 0.43 | 0.42 | −1.8 | −12.3 | −7.1 | −7.2 | +2.5 | +130.0 | +17.8 (PF 1.07) |
| UBS grp1 (H1, off 1.0) | 879 | +163.6 | +27.3 | 16.7R | 1.63 | 0.40 | +5.5 | −2.2 | −3.8 | +7.3 | +21.2 | +135.5 | +81.3 (PF 1.44) |
| UBS grp2 (M30, off 1.0) | 1216 | +175.9 | +29.3 | 17.5R | 1.67 | 0.56 | +6.3 | −7.4 | −2.8 | +0.5 | +23.5 | +155.8 | +62.7 (PF 1.22) |
| UBS ALL | 2999 | +443.5 | +73.9 | 54.6R | 1.35 | 1.38 | +10.0 | −21.9 | −13.7 | +0.5 | +47.2 | +421.3 | +156.7 (PF 1.22) |
| UBS ALL stress 1.5x | 2999 | +350.0 | +58.3 | 79.2R | 0.74 | 1.38 | +3.8 | −29.2 | −17.6 | −9.0 | +23.8 | +378.2 | — |
| UBS ALL stress 2.0x | 2999 | +262.6 | +43.8 | 116.9R | 0.37 | 1.38 | −4.6 | −37.6 | −20.9 | −20.0 | −1.6 | +347.4 | — |

**Chẩn đoán:** lợi nhuận gần như toàn bộ đến từ 2025–2026 (vol vàng bùng nổ, 2026 +421R từ 1266 lệnh); 2022–2024 âm. Kết quả định tính khớp quan sát MT5 trước đây (PF 1.48–4.25 ở 2025–2026, chết ở giai đoạn trước).

**Phẫu thuật nâng cấp** (`scripts/p4_beaver_upgrade.py` — gate H4 trend EMA50/200, strength |EMA50−EMA200|/ATR_H4, daily-range ratio `range_D1 / median 60 ngày` tại thời điểm scan):

| Gate | n | NetR | AnnR | MaxDD | Calmar | tpd | 2021 | 2022 | 2023 | 2024 | 2025 | 2026 | Drop5 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Baseline | 3001 | +441.4 | +73.6 | 54.6R | 1.35 | 1.38 | +10.0 | −21.9 | −13.7 | −0.5 | +46.2 | +421.3 | +156.7 (1.22) |
| H4 trend direction | 1694 | +205.9 | +34.3 | 40.4R | 0.85 | 0.78 | +14.7 | −14.0 | −7.5 | −5.6 | +22.3 | +195.9 | +58.9 (1.15) |
| Vol ratio ≥0.8 | 2276 | +376.7 | +62.8 | 38.5R | 1.63 | 1.05 | +11.0 | −9.2 | −11.8 | −1.3 | +39.8 | +348.1 | +154.8 (1.30) |
| Vol ratio ≥1.0 | 1923 | +314.8 | +52.5 | 33.4R | 1.57 | 0.88 | +20.5 | −7.8 | −6.5 | −6.6 | +32.6 | +282.7 | +126.8 (1.28) |
| Vol≥0.8 + trend | 1261 | +169.3 | +28.2 | 27.9R | 1.01 | 0.58 | +9.6 | −4.8 | −4.9 | −5.6 | +23.9 | +151.1 | +55.9 (1.19) |

→ Gate vol cải thiện Calmar/DD nhưng **không sửa được 2022–2024 âm**; hiệu quả vẫn là đòn bẩy chế độ high-vol, không phải edge ổn định đa năm (IS 2021–2024: PF 1.01, +2.5R; OOS 2025-10→2026-12: PF 2.74, +361.8R). Stress UBS vol≥0.8: 1.5x +302.3R, 2x +230.1R (năm 2021–24 vẫn âm). **Không đạt gate tích hợp.**
Hạn chế replica: chưa mô phỏng NFP-Friday flatten, virtual-SL/modify throttling, daily-range scale trong trail (double-mode scale 0.5–2.0), bar forming (shift 0) trong pivot, spread filter kiểm tại M5-avg thay vì tick; Titan/Hoggy chưa chạy riêng (chỉ audit rule, cùng họ pivot-breakout nên kỳ vọng regime-dependent tương tự).

### 1.2 Iron Stops v1.18 — bảng mẫu nhúng vs luật live

Đọc `ea/IronStop/Iron Stops v1.18 MQ5 Source Code Test Demo Unlimited.mq5` (7.694 dòng). Phát hiện cốt lõi:
- `IRON_PATTERNS_DATA[3991][11]` (dòng 96–4088) là **bảng mẫu lịch sử 2004-06-11 → 2026-07-27** (5 close M30 + tolerance + side + sl/tp multiplier + timestamp). EA quét 5 nến M30 khớp ≤ `2×tol` để tìm lệnh trong lịch sử → **đây là lookahead/survivorship data-mining trên chính quá khứ**, không phải rule live.
- Phần **live/fallback** (sau 2026-07-27 / khi idle >25 ngày): `clock = server − (180′ DST / 120′)` = UTC; `target = ((yy%100)*365 + mon*31 + 5377 + day)*73 % 1440` làm tròn bội 30 → 1 lệnh/ngày tại nến M30 đầu tiên; hướng từ M15 MACD(12,26,9, SMA signal) + SAR(0.02,0.2) 3-pass; filter H4 EMA50/200; bracket `span = mean(H−L)` 8 nến M30 shift 2..9; `SL=1.5 span`, `TP=4R`; BE +2R; trail từ +3.5R 0.8×ATR14(M15); aged exit >12h.

**Replica tick-exact luật live** (`scripts/p4_forensic_iron.py`, `mk_ev` + `simlib`, BE/trail tick-level; chưa mô phỏng aged-exit và spread tick-level):

| Biến thể | n | NetR | AnnR | MaxDD | Calmar | tpd | 2021 | 2022 | 2023 | 2024 | 2025 | 2026 | Drop top5% |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Live H4=1 (không spread cap) | 701 | +54.0 | +9.0 | 70.7R | 0.13 | 0.32 | +16.9 | +15.1 | **−46.1** | +7.3 | +12.9 | +47.9 | −84.3 (PF 0.82) |
| Live H4=0 | 1468 | −22.3 | −3.7 | 104.1R | −0.04 | 0.67 | −0.8 | −26.8 | −35.5 | +9.3 | −11.2 | +42.8 | −307.0 (0.70) |
| Live H4=1, spread M30-avg ≤0.30 | 696 | +58.1 | +9.7 | 70.7R | 0.14 | 0.32 | +16.9 | +15.1 | −46.1 | +10.4 | +12.9 | +48.9 | −76.4 (0.83) |
| Live H4=1, stress 1.5x | 701 | +38.4 | +6.4 | 76.0R | 0.08 | 0.32 | +11.0 | +16.0 | −49.9 | +2.0 | +12.6 | +46.7 | — |
| Live H4=1, spread ≤0.08 | 0 | — | — | — | — | — | — | — | — | — | — | — | — |

→ Quy tắc "spread ≤80 points" thực tế cho 0 lệnh trên Exness nếu point=0.001 (XAU 3-digit); tức trên broker 2-digit (0.80 USD) mới có nghĩa — cần cấu hình lại khi port. Luật live thật **không có edge bền** (2023 −46R, drop top5% âm, Calmar 0.13). Lợi nhuận lịch sử của EA thương mại = bảng mẫu nhúng. Quantum Neon hiện có `IronEngine.mqh` port phần live — kết quả trên giải thích vì sao engine này chỉ dựa vào sizing/prob filter mà không phải core edge độc lập.

### 1.3 Các engine hiện có trong Quantum Neon (tick-exact XAUUSD 2021–2026)

Audit source: `ScalpEngine.mqh` (Hoggy/UBS), `PivotEngine/ MakerEngine/ TrendEngine/ SwingEngine/ NyOreEngine/ FlowDailyEngine/ MeanRevEngine/ OrbEngine/ DemarkEngine/ IronEngine`. Phát hiện phụ: một số engine truyền `maxPos=0` → **cap vị thế đồng thời bị vô hiệu**; Trend dùng EU-DST trên server-time còn chung U/M/P/O dùng US-DST → lệch vài tuần chuyển DST; comment/header lệch code vài chỗ.

Replica tick-exact các engine đơn giản (`scripts/p4_qn_engines.py`; riêng Trend dùng `p4_trend_faithful.py` với trail đúng trên nến M15 đóng):

| Engine | n | NetR | AnnR | MaxDD | Calmar | tpd | 2021 | 2022 | 2023 | 2024 | 2025 | 2026 | Drop top5% | Stress 1.5x / 2x |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| **Trend Pullback ATR** (M15 trail 2.5 ATR từ +0.5R, 96 bar) | 1417 | **+184.1** | +30.7 | 72.5R | 0.42 | 0.65 | −13.7 | +40.4 | +2.5 | +3.8 | +37.2 | +113.9 | **−209.3R PF 0.71** | +162.7 / +141.6 |
| Trend không trail (tham chiếu) | 1417 | +200.6 | +33.4 | 92.9R | 0.36 | 0.65 | +59.4 | −8.9 | +11.2 | +54.2 | +49.7 | +34.9 | — | — |
| Trend trail_mult=3.5 | 1417 | +193.7 | +32.3 | 78.4R | 0.41 | 0.65 | +3.2 | +37.0 | −1.2 | +7.4 | +45.8 | +101.5 | — | — |
| Pullback Mean-Reversion RSI | 694 | +48.1 | +8.0 | 55.0R | 0.15 | 0.32 | −23.2 | −2.7 | +5.8 | +32.4 | +14.2 | +21.5 | −52.9R PF 0.90 | +3.4 / −39.6 |
| ORB 13:00 UTC | 691 | +22.5 | +3.8 | 10.8R | 0.35 | 0.32 | −5.9 | −1.5 | +14.1 | −0.6 | +16.3 | +0.2 | −51.0R PF 0.72 | +15.4 / +8.3 |

- **Trend Pullback ATR** là engine duy nhất hiện có có lợi nhuận đáng kể (convex trend-following, 2026 +114R) và sống sót stress 2x, nhưng **phụ thuộc đuôi**: bỏ top 5% lệnh thắng → −209R (PF 0.71), MaxDD 72.5R (Calmar 0.42), stitch 2023–26 PF 1.33 (+156.6R, 2024H1 −35.5R). Lưu ý: trail tick-level xấp xỉ ban đầu cho kết quả sai (+59.7R) do cắt winner; bản M15-close trail đúng cho +184R. **Không phải chiến lược mới, không thay đổi EA.**
- MeanRev/ORB yếu sau cost, fail stress 2x/outlier.

---

## 2. Trụ cột 2 — Mở rộng USTEC/US30 & mốc dòng tiền tổ chức

### 2.1 Event study (M5, DST New York-aware, `scripts/p4_session_ny.py`, `p4_shock_study.py`)

- **NYSE Initial Balance (09:30–10:30 NY)**: IB range/ATR_D14 median — XAU 0.39, XAG 0.41, US500 0.44, BTC 0.26. Tỉ lệ phá IB: US500 up 66.8%/down 60.8% (first break up 51.8%), BTC ~70% (BTC 24/7), XAU ~57/54%. Điều kiện tiếp diễn sau first break: ext cùng chiều ≥1×IB — US500 31.7% (up-first) / 37.5% (dn-first), BTC 46.8/49.5%, XAU 23.6/24.6%. → Index có continuation tốt hơn vàng rõ rệt.
- **COMEX open 08:20 NY / London–NY overlap**: profile mean return theo bucket nhỏ (|mean| ~0.01–0.03%/bucket, đổi dấu theo năm) — không có drift đồng nhất; chỉ có giá trị khi kết hợp breakout có filter trend (dưới đây).
- **Post-shock (M15, range > k×ATR14, tick-speed ratio vs median 96 nến trước)**: XAU continuation ≈ 0 (mean −0.04…+0.02 ATR theo horizon); fade wick≥0.6 cũng âm/không ổn định. US500 continuation yếu (+0.08–0.15 ATR ở 60–240m nhưng hit ~50%); BTC khi tick-speed ≥2× có drift dương (+0.23–0.34 ATR tại 120–240m; 2022–2026 dương). USTEC tương tự yếu.

### 2.2 Chiến lược IB breakout tick-exact (`scripts/p4_orb.py`, `p4_index_orb.py`; 109 cấu hình)

Top theo NetR (6 năm, ~2021–2026; bond `sl_mode/frac/tp/trend`):

| Chiến lược | n | NetR | AnnR | MaxDD | Calmar | tpd | PosM | 6M/12M | 2021..2026 (NetR) |
|---|---|---|---|---|---|---|---|---|---|
| XAU IB mid, tp=3, H4 trend | 736 | +80.3 | +13.4 | 22.7R | 0.59 | 0.34 | 65% | −3.2/−2.2 | +6.6, +12.4, +42.2, −5.5, +25.8, −1.2 |
| XAU IB frac 0.75, tp=2, H4 trend | 736 | +71.6 | +11.9 | 13.3R | 0.90 | 0.34 | 65% | −5.3/−0.8 | +11.7, +6.5, +31.9, −4.7, +27.0, −0.8 |
| USTEC IB frac 0.75, tp=2, H4 trend | 788 | +63.4 | +10.6 | 16.3R | 0.65 | 0.36 | 62% | −3.5/−3.1 | +13.2, +19.6, +24.2, +6.6, +2.8, −3.0 |
| USTEC IB frac 0.75, tp=2, no trend | 1551 | +63.3 | +10.5 | 26.2R | 0.40 | 0.71 | 62% | −0.0/+3.8 | (nhiều lệnh hơn, DD cao hơn, 2026 yếu) |
| XAU COMEX 08:20 NY frac, tp=2, H4 trend, exit 16:00 NY | 951 | +57.5 | +9.6 | 21.6R | 0.44 | 0.44 | 60% | +0.2/−2.7 | +8.0, +20.7, +26.6, … |
| XAU COMEX 08:00 NY frac, tp=2, H4 trend, exit 16:00 NY | 993 | +57.0 | +9.5 | 15.3R | 0.62 | 0.46 | 56% | +1.3/+6.1 | +2.9, +12.4, +17.9, … |
| US30 IB frac 1.0, tp=2, long-only | 790 | +23.4 | +3.9 | 16.3R | 0.24 | 0.36 | 57% | −4.5/−8.1 | +4.6, −6.0, +15.5, +14.7, +2.6, −4.9 |
| US500 IB (best) | 878 | +10.0 | +1.7 | 47.2R | 0.04 | 0.40 | 56% | −0.6/−1.3 | 2023 −28R |
| XAG toàn bộ IB/COMEX | — | âm nặng (−154…−391R) | — | — | — | — | — | — | loại |

Validate đầy đủ (`scripts/p4_validate.py`, `results/validate_candidates.txt`):

| Candidate | Stitch 2023–26 PF / NetR / Calmar | IS/VAL/OOS PF | Drop top5% | Stress 1.5x / 2x PF | MC p | Kết luận |
|---|---|---|---|---|---|---|
| XAU_IB_mid_tp3 | 1.24 / +61.3R / 0.67 | 1.33 / 1.14 / 1.06 | **−25.9R PF 0.93** | 1.16 / 1.10 | 0.0000 | Fail outlier + OOS yếu |
| XAU_IB_frac75_tp2 | 1.28 / +53.4R / 1.01 | 1.35 / 1.26 / 1.12 | +0.5R PF 1.00 | 1.21 / 1.15 | 0.0000 | Fail outlier (biên) |
| USTEC_IB_frac75_tp2 | 1.14 / +30.6R / 0.47 | 1.34 / 0.96 / 1.04 | **−18.3R PF 0.94** | 1.15 / 1.09 | **0.0170** (>0.01) | Fail outlier + MC + VAL âm |
| US30_IB_long_tp2 | 1.15 / +24.7R / 0.38 | 1.16 / 1.05 / 0.87 | −53.2R PF 0.79 | 1.04 / 0.99 | 0.0090 | Fail nhiều |

### 2.3 Post-shock strategies tick-exact (`scripts/p4_shock_strat.py`, 128 cấu hình)

- Continuation (pending stop tại extreme nến shock sau delay 15–45′, cửa sổ 180′, SL = extreme đối diện, TP 2R, exit tối đa 240′): XAU âm toàn bộ trừ vài cấu hình trải tick-speed k=3.0 gần hòa (+5…+11R); US500 âm; US30 âm; USTEC dương nhẹ +31.8R (k=2.5, tick≥2, d=15; tpd 0.84) nhưng 12M −15.6R, 2022 âm; **BTCUSD +45.6R** (k=2.5, tickr≥2, d=15, off=0.1; n=818, tpd 0.38, PosM 58%, MaxDD 13.9R, Calmar 0.55; 5/6 năm dương: 2021 +1.5, 2022 +7.8, 2023 +3.5, 2024 +7.3, 2025 +16.5, 2026 +9.1). Validate BTC_ShockCont: Stitch PF 1.17 (+36.4R, Calmar 0.66), OOS PF 1.15, **drop top5% −32.4R PF 0.87 fail**, stress 1.5x PF 1.10 / 2x PF 1.03 (mỏng), MC p 0.0000. → không đạt gate độc lập.
- Fade (market ngược shock khi wick ≥0.5/0.6, SL ngoài extreme): XAU tốt nhất k=3.0 wick≥0.5 SL 0.25 ATR: +11.7R/6y nhưng 2021 −4.2, 2023 −4.5, 2026 −2.5 (không bền); BTC/US500/USTEC/US30 âm.

---

## 3. Trụ cột 3 — State Machine đa bước (`scripts/p4_statemachines.py`)

- **SM-A (Sweep → Displacement/MSS → Retest)**: quét PDH/PDL hoặc Asia H/L, displacement bar body > k×ATR15 + phá micro-swing, entry market hoặc limit retrace 50%. Kết quả 5 mã × 24 cấu hình: **tất cả âm**. Tốt nhất XAU pdl_pdh retest body=1.0 tp=2.5: n=128, −5.4R. Nguyên nhân: phí + tỷ lệ sweep thất bại cao ở khung M5, đặc biệt 2022–2023.
- **SM-B (Compression coil M30 → break → retest)**: coil 8 nến M30 ≤ 1.5–2.5×ATR, break close + entry market/retest biên coil. Tốt nhất USTEC market cr=1.5 tp=2.5: n=685, −3.9R (2021 −19.2R); XAU tốt nhất −46.3R; BTC −142.6R; US500 −47.4R. → Không có edge sau cost.
- **SM-C (Trend-day → VWAP pullback)**: bản v1 (limit tại VWAP, regime sticky) âm rất nặng do regime không vô hiệu khi giá đóng dưới VWAP (mua dao rơi). Bản v2 (`results/statemachines_c2.txt`): regime tắt khi close xuyên VWAP; mua nhịp dip chạm VWAP rồi reclaim, SL đáy 6 nến ∓0.2ATR, TP 1.5–3R, exit 16:00 NY. Vẫn âm toàn bộ: tốt nhất XAU sl0.5 tp3.0: n=667, −46.8R (2025–26 mới dương: 12M +12.3R nhưng 2022 −12.1, 2023 –); USTEC tốt nhất −37.4R; US500 −297.6R; BTC −266.5R; US30 −149.6R.
→ Kết luận trung thực: 3 state machine kinh điển SMC/PA đều **không sống sót sau spread+slip+commission** ở M5/M30 trên 2021–2026; trend-day pullback chỉ dương ở 2025–26 (regime trend mạnh) nhưng không bền.

---

## 4. Trụ cột 4 — Payoff Multiplier: Pyramiding, Split Entry, Scaling Out

Simulator tick-exact đa leg (`scripts/p4_pyramid.py`, numba): các nhánh thêm sau khi giá đạt +add1R/+add2R, dời SL leg trước về BE/+1R, size 0.5–0.75R; split entry 2 viên đạn (0.4 tại tín hiệu + 0.6 tại limit −0.5R, cùng SL); partial scale-out 50% tại +1R rồi dời SL về BE. Kết quả (`results/pyramid_eval.txt`):

| Chiến lược nền | Base NetR / MaxDD / Calmar | Pyr 1R/2R s.5/.5 | Pyr .75/1.5 s.5/.5 | Partial 50%@1R | Split .4@.5R |
|---|---|---|---|---|---|
| XAU FlowDaily fixed (n=222) | +24.5 / 2.8 / 1.46 | +27.3 / 3.3 / 1.38 | +28.3 / 3.2 / 1.46 | +22.3 / 2.5 / 1.47 | +10.0 / 1.1 / 1.49 |
| XAU NR4 D1 long (n=265) | +45.7 / 8.9 / 0.86 | +48.8 / 9.2 / 0.88 | +51.1 / 9.0 / 0.95 | +42.7 / 8.5 / 0.84 | +18.4 / 3.5 / 0.86 |
| XAU IB mid tp3 (n=736) | +80.0 / 22.7 / 0.59 | +83.8 / 32.9 / 0.42 | +90.5 / 30.8 / 0.49 | +41.6 / 19.9 / 0.35 | +58.5 / 12.6 / 0.77 |
| XAU IB frac.75 tp2 (n=736) | +71.3 / 13.3 / 0.90 | +61.7 / 21.9 / 0.47 | +69.1 / 20.0 / 0.58 | +51.4 / 12.5 / 0.69 | +44.7 / 9.1 / 0.82 |
| USTEC IB frac.75 tp2 (n=788) | +60.9 / 16.0 / 0.63 | +52.2 / 24.5 / 0.36 | +41.0 / 25.0 / 0.27 | +45.3 / 14.4 / 0.53 | +29.7 / 12.1 / 0.41 |
| QN Trend (base không trail) | +200.6 / 92.9 / 0.36 | +159.8 / 145.3 / 0.18 | +147.0 / 134.6 / 0.18 | +57.3 / 63.2 / 0.15 | +120.6 / 51.7 / 0.39 |
| QN MeanRev (n=694) | +47.6 / 55.2 / 0.14 | −64.2 / 94.7 / −0.11 | −113.6 / 143.8 / −0.13 | −29.7 / 54.7 / −0.09 | +2.8 / 51.5 / 0.01 |

→ **Không có "payoff multiplier" 2–3×**: pyramiding chỉ nhích nhẹ NR4/Flow (và tăng DD tương ứng, Calmar không tăng), tổn thương trên trend/IB high-vol (thêm lệnh gần đỉnh ngắn hạn làm tăng lỗ khi đảo chiều). Partial/split giảm NetR gần như tuyến tính với giảm MaxDD (Calmar ~không đổi, thỉnh thoảng cải thiện biên). Không đưa pyramiding vào EA.

---

## 5. Trụ cột 5 — Adaptive Walk-Forward Refit & Online Meta-Allocator

### 5.1 True Rolling WFO Recalibration (`scripts/p4_wfo_meta.py wfo`)

Grid IB ORB 12 cấu hình × (sl_mode mid/frac, sl_frac 0.75/1.0, tp 1.5/2/3, trend with/none). Tại mỗi nửa năm 2023H1→2026H2: train 12 tháng liền trước; chọn cấu hình có **điểm neighborhood-smoothed expectancy** (trung bình expR của các cấu hình lân cận, shrink theo số lệnh ≥8, tie-break n) để tránh đỉnh nhọn; chạy blind 6 tháng kế tiếp.

- **XAUUSD WFO-refit 2023–26**: n=525, PF 1.18, NetR +43.6R, AnnualNetR +10.9R, MaxDD 20.0R, Calmar 0.54, tpd 0.36 — **kém hơn** static chọn trên 2021–22 (+47.6R, Calmar 0.72) và kém hơn cả static best-full in-sample look (+61.3R, Calmar 0.67). Pick đổi liên tục (frac.75/tp3 → mid/tp3 → mid/tp1.5 …).
- **USTEC WFO-refit 2023–26**: PF 0.97, NetR **−10.2R**, MaxDD 45.0R, Calmar −0.06 (static 2021–22 best −15.4R; static full-look +30.6R).
→ Refit cuốn chiếu **không tạo alpha**, chủ yếu đuổi nhiễu regime. Ghi nhận trung thực là thất bại.

### 5.2 Online Meta-Portfolio Allocator (`results/wfo_meta_meta.txt`, `portfolio_outlier.txt`)

Tương quan lợi nhuận ngày (`charts/correlation_matrix.png`) rất thấp giữa các mã/chiến lược: XAU IB mid vs frac 0.90 (cùng họ — chỉ chọn 1); US30 IB vs USTEC IB 0.20; còn lại |ρ| ≤ 0.13 (FlowDaily vs QN Trend 0.13; hầu hết |ρ| ≤ 0.05). Max concurrent open positions: EW6 = 8, EW7 = 9, EW5 = 7 (rủi ro đồng thời cần trần trong thực chiến).

| Danh mục (1R/lệnh mỗi strategy) | NetR | AnnR | MaxDD | Calmar | PosM | WorstM | 2021..2026 | Stitch 23–26 AnnR / Calmar | Drop top5% |
|---|---|---|---|---|---|---|---|---|---|
| EW6: XAU_IB_mid_tp3, USTEC_IB, BTC_Shock, XAU_UBS_vol08, FlowFixed, NR4_D1 | +637.1 | +106.3 | 32.6R | 3.26 | 71% | −14.5R | +34.3, +35.3, +70.6, +33.1, +105.5, +358.3 | +142.1 / 4.36 | **+24.9R PF 1.02** |
| EW6 UBS×0.5 | +448.7 | +74.9 | 24.9R | 3.00 | 75% | −12.1R | +28.8, +39.9, +76.4, +33.8, +85.6, +184.3 | +95.1 / 3.82 | **−137.2R PF 0.89** |
| EW5 ex-UBS | +260.4 | +43.4 | 29.3R | **1.48** | 68% | −17.2R | +23.3, +44.5, +82.3, +34.4, +65.7, +10.2 | +48.2 / 1.65 | **−107.3R PF 0.89** |
| EW7 + QN Trend faithful | +812.5 | +135.5 | 46.4R | 2.92 | 68% | −20.3R | +25.6, +69.9, +62.8, +37.7, +143.9, +472.6 | +179.5 / 3.87 | **−233.8R PF 0.90** |
| EW7 UBS×0.5 | +624.2 | +104.1 | 40.5R | 2.57 | 71% | −19.4R | +20.1, +74.5, +68.7, +38.3, +124.0, +298.5 | +132.6 / 3.28 | **−400.8R PF 0.80** |
| ALLOC perf α0.5 look180 (EW6) | +752.0 | +125.4 | 31.3R | 4.01 | 75% | −15.7R | +31.1, +42.5, +79.6, +38.8, +118.3, +441.7 | +169.8 / 6.71 | (inherits) |
| ALLOC perf α0.5 look180 (EW5 exUBS) | +282.3 | +47.1 | 32.1R | 1.47 | 67% | −18.9R | +23.6, +52.9, +88.2, +39.2, +71.8, +6.6 | +51.5 / 1.61 | — |
| ALLOC perf α1.0 look120 (EW6) | +714.9 | +119.3 | 29.1R | 4.10 | 72% | — | — | +165.8 / 6.35 | — |
| ALLOC perf + VolTarget (EW6) | +522.1 | +87.1 | 38.8R | 2.25 | 71% | — | — | +111.8 / 4.06 | — |

Allocator dùng **chỉ dữ liệu quá khứ**: weight mỗi strategy = clip(0.25…1.25, 1 + α·tanh(trailing netR(180d)/4)); vol-target = clip(0.5…1.5, median vol / trailing 60d std) — vol-target làm hại lợi nhuận/Calmar. Trailing-performance weighting giúp tăng Calmar chủ yếu nhờ tăng tỷ trọng UBS trong chuỗi thắng 2026 (và giảm khi lỗ 2022–24) — nhưng **không chứng minh được alpha bền**: dangling trên 2026, EW5 exUBS allocator Calmar 1.47 không cải thiện so với EW 1.48.

**Chẩn đoán tổng hợp (outlier):** top 5% lệnh thắng chiếm 28–39% tổng lãi gộp; bỏ chúng → EW6 chỉ còn +24.9R (PF 1.02), EW6 UBS×0.5 −137R, EW5 −107R, EW7 −234R. Tức lợi nhuận danh mục **định cư ở đuôi phân phối** (đặc biệt UBS 2026 và trend convex 2026) — chính xác là điều kiện Phase 4 yêu cầu phải vượt qua để tích hợp.

---

## 6. Bảng tổng hợp ứng viên chính (metrics bắt buộc)

| Ứng viên | Sym | n | Annual NetR | MaxDD_R | Calmar | tpd | PosM% | WorstM | MaxCL | 6M / 12M NetR | Stitch PF 23–26 | Outlier PF | Stress 2x PF | MC p |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| XAU IB mid tp3 trend | XAU | 736 | +13.4 | 22.7 | 0.59 | 0.34 | 65 | −8.2 | 10 | −3.2 / −2.2 | 1.24 | 0.93 | 1.10 | 0.0000 |
| XAU IB frac.75 tp2 trend | XAU | 736 | +11.9 | 13.3 | 0.90 | 0.34 | 65 | −5.5 | 8 | −5.3 / −0.8 | 1.28 | 1.00 | 1.15 | 0.0000 |
| USTEC IB frac.75 tp2 trend | USTEC | 788 | +10.6 | 16.3 | 0.65 | 0.36 | 62 | −6.4 | 7 | −3.5 / −3.1 | 1.14 | 0.94 | 1.09 | 0.0170 |
| US30 IB long tp2 | US30 | 790 | +3.9 | 16.3 | 0.24 | 0.36 | 57 | −7.2 | 9 | −4.5 / −8.1 | 1.15 | 0.79 | 0.99 | 0.0090 |
| BTC ShockCont k2.5 tick2 d15 | BTC | 818 | +7.6 | 13.9 | 0.55 | 0.38 | 58 | −5.8 | 8 | +2.2 / +8.7 | 1.17 | 0.87 | 1.03 | 0.0000 |
| XAU UBS vol≥0.8 (replica) | XAU | 2276 | +62.8 | 38.5 | 1.63 | 1.05 | 60 | −11.1 | 9 | +170.2 / +352.2 | 1.92 | 1.30 | net +230.1R* | n/a |
| XAU FlowDaily fixed (đã tích hợp v1.18) | XAU | 222 | +4.1 | 2.8 | 1.46 | 0.10 | 69 | −2.2 | 5 | +1.3 / +6.4 | 1.89 | 1.16 | 1.51 | 0.0010 |
| XAU NR4 D1 + close>SMA200 | XAU | 265 | +7.7 | 8.8 | 0.88 | 0.15 | 60 | −3.1 | 9 | −6.9 / +4.6 | 2.04 | 1.46 | 1.82 | 0.0000 |
| QN TrendPullback ATR faithful | XAU | 1417 | +30.7 | 72.5 | 0.42 | 0.65 | 51 | −18.8 | 19 | +21.0 / +122.1 | 1.33 | 0.71 | 2.0x net +141.6R | n/a |
| QN MeanRev RSI | XAU | 694 | +8.0 | 55.0 | 0.15 | 0.32 | 60 | −19.0 | 23 | −7.3 / +26.3 | — | 0.90 | −39.6R | n/a |
| UBS baseline (all groups) | XAU | 2999 | +73.9 | 54.6 | 1.35 | 1.38 | 57 | −12.2 | 9 | +197.0 / +427.3 | — | 1.22 | net +262.6R* | n/a |

*Stress UBS 2x: net +262.6R (baseline, Calmar 0.37) / +230.1R (vol≥0.8, Calmar 0.43) và các năm 2021–24 âm. FlowDaily/NR4 chi tiết ở v1.18 §12 & phase3 log (đã có). Per-year đầy đủ nằm trong `results/validate_candidates.txt`, `index_orb.txt`, `shock_strat*.txt`, `forensic_*.txt`, `trend_faithful.txt`, `wfo_meta_*.txt`.

**Plateau (đếm cấu hình lân cận dương trong các grid Phase 4):** XAU IB ORB 13/17 dương (76%, từ −134R đến +80R); USTEC IB ORB 14/17 (82%, −236R đến +63R); UBS gate grid 10/10 dương nhưng phân bố theo năm không đều; BTC post-shock continuation 10/24 dương (42%) — **không đạt ngưỡng 75–80%**; BTC fade 0/8. Với FlowDaily/NR4 D1, plateau đã kiểm ở Phase 3 (35/35 ô dương cho FlowDaily fixed; NR4 25/25) nhưng tần suất thấp. Như vậy plateau tốt ở IB ORB và Flow/NR4 nhưng outlier hoặc tần suất chặn tích hợp; BTC shock vừa outlier vừa plateau kém.

---

## 7. Quyết định tích hợp Quantum Neon — KHÔNG tích hợp (trung thực)

Theo tiêu chí Phase 4: chỉ tích hợp chiến lược đơn lẻ đạt **Annual OOS NetR ≥ +20R/năm** hoặc danh mục **≥ +40R/năm, Calmar ≥ 2.0+**, vượt stress test chi phí, và giữ kỷ luật Monte Carlo/Outlier/Plateau:

1. **Chiến lược đơn lẻ:** không ứng viên mới nào vượt đồng thời: XAU IB/Ustec IB/US30 IB/BTC Shock đều **fail outlier top-5%** (hoặc MC p>0.01); NR4 D1 & FlowDaily bền nhưng tần suất thấp (0.15/0.10 lệnh/ngày), Annual NetR 7.7/4.1R — không đạt ngưỡng +20R/năm, NR4 còn phẳng 2026 và không generalize đa tài sản (đã loại từ Phase 3); QN Trend faithful đạt Annual NetR 30.7R nhưng **Calmar 0.42, MaxDD 72.5R, fail outlier (−209R)**, và đây là engine đã có trong EA (không phải chiến lược mới). UBS vol-gated đạt Calmar 1.63 và stress sống nhưng **2022–2024 âm** (IS PF 1.01) → không bền.
2. **Danh mục đa tài sản/chiến lược:** EW6 đạt headline +106.3R/năm, Calmar 3.26 (stitched 2023–26 Calmar 4.36) và stress 2x tổng các thành phần vẫn dương (~+371R), **nhưng** phụ thuộc UBS 2026 (59% NetR): bỏ UBS còn +43.4R/năm nhưng Calmar 1.48 (<2.0) và **outlier drop-top5% âm ở mọi biến thể** (EW6 +24.9R PF 1.02; UBS×0.5 −137R; EW5 −107R; EW7 −234R). Allocator trailing-performance nâng Calmar (4.0–4.85) nhưng bản chất là tăng tỷ trọng UBS trong siêu chu kỳ 2026, không tạo alpha mới và vẫn fail outlier; ex-UBS allocator Calmar 1.47.
3. **WFO refit** âm ở USTEC, kém static ở XAU → không có cơ chế thích nghi ổn định.
4. **Vì vậy không thay đổi `ea/QuantumNeon/`** (giữ nguyên v1.18 / enum 16 / 34 preset). Không tạo preset mới. Ghi nhận các hướng có tiềm năng nghiên cứu tiếp (không đủ điều kiện production):
   - Trend Pullback ATR (engine hiện có) có convexity dương và sống stress nhưng cần cơ chế chốt đuôi/hedge để giảm outlier-dependence và DD 72.5R trước khi nâng tỷ trọng; muốn giữ winrate cần kết hợp partial/trailing cấu trúc — chưa chứng minh.
   - UBS/pivot-breakout chỉ đáng dùng như **regime satellite** khi vol ratio cao (adverse 2022–24 loại nếu thiếu regime gate & cap rủi ro), cần test thêm Titan/Hoggy đầy đủ + NFP + virtual-SL mới có thể kết luận.
   - USTEC IB và BTC post-shock continuation có IC dương nhẹ nhưng outlier/decay fail — cần thêm biến thể payoff (trailing chặt hơn/partial) hoặc nhiều mã hơn để giảm outlier share.

---

## 8. Biểu đồ & tự đọc ảnh

- `charts/stitched_equity_portfolio.png` — đường cumulative R 2021–2026 (EW6, EW6 UBS×0.5, EW5 ex-UBS, QN Trend faithful) + DD của EW6, vạch IS/VAL/OOS. Đọc ảnh: EW5/EW6 đi lên ổn định 2021–2025, sau đó **phân kỳ rõ 2026**: EW5 (cam) phẳng/đi ngang từ đầu 2026, trong khi EW6/EW6×0.5 bùng nổ nhờ UBS; QN Trend (tím) chỉ bật mạnh nửa đầu 2026 rồi đi ngang, trước đó có DD sâu 2024–25. DD EW6 sâu nhất ~−32R quanh 2024–25 — chấp nhận nhưng không đều.
- `charts/monthly_heatmap_R.png` — heatmap tháng×năm của EW6 UBS×0.5: phần lớn tháng xanh nhạt; 2026 có các tháng +32/+35/+43R (Jan/Mar/Aug) do UBS; các tháng đỏ đáng kể: Oct/Nov 2022 (−12/−4), Oct 2024 (−6), Sep 2026 (−7) → lợi nhuận tập trung cực đoan vào 2026.
- `charts/correlation_matrix.png` — XAU IB mid vs frac = 0.90 (không dùng cả hai); US30 vs USTEC IB 0.20; tất cả cặp còn lại |ρ| ≤ 0.13 → đa dạng hóa thực sự.
- `charts/trend_faithful_equity.png` — QN TrendPullback ATR faithful: đường equity dạng bậc, phẳng/âm 2021–2024, bật mạnh 2026 H1 (+~100R trong vài tháng); DD đáy ~−72R giữa 2024–2025 → đặc trưng convex/outlier-dependent.
- `charts/forensic_ubs_yearly.png` — UBS replica baseline vs vol≥0.8 gate theo năm: cột 2026 cao vọt (421 vs 348R), 2022–2024 âm nhỏ → xác nhận regime concentration.
- `charts/mc_placebo_hist.png` — MC random-side 2000 lần cho XAU_IB_frac75_tp2 (observed +71.6R, p=0.0000) và XAU_NR4_D1 (observed +46.5R, p=0.0000): cả hai vượt xa phân phối ngẫu nhiên, xác nhận tín hiệu không phải may mắn hướng lệnh; phê bình nằm ở outlier/decay chứ không phải MC.

---

## 9. Danh sách file Phase 4

Scripts (`research/v118_lab/phase4/scripts/`):
- `p4lib.py` — cost Phase 4 (USTEC/US30), DST NY helpers, metrics bắt buộc, stress, outlier, MC.
- `p4_session_ny.py` — event study NY open/IB/COMEX/overlap; `p4_shock_study.py` — event study post-shock.
- `p4_forensic_beaver.py`, `p4_beaver_upgrade.py` — replica GoldBeaver UBS + gate grid.
- `p4_forensic_iron.py` — replica Iron live fallback; `p4_qn_engines.py`, `p4_trend_faithful.py` — replica QN engines.
- `p4_orb.py`, `p4_index_orb.py` — IB ORB/COMEX builder + grid.
- `p4_shock_strat.py` — post-shock continuation/fade tick-exact.
- `p4_statemachines.py` — SM-A/B/C (+ SM-C v2 mode `smc`).
- `p4_pyramid.py`, `p4_pyramid_eval.py` — multi-leg simulator + payoff experiments.
- `p4_candidates.py`, `p4_validate.py` — registry + validation suite (stitch, IS/VAL/OOS, outlier, stress, MC).
- `p4_wfo_meta.py` — rolling WFO refit + meta-allocator/correlation.
- `p4_charts.py` — xuất toàn bộ PNG.

Results (`research/v118_lab/phase4/results/`): `dl_ustec_us30.log`, `ingest_ustec_us30.log`, `npy_ustec_us30.log`, `session_ny.txt`, `shock_study.txt`, `forensic_beaver_ubs.txt`, `beaver_upgrade.txt`, `forensic_iron.txt`, `qn_engines_forensic.txt`, `trend_faithful.txt`, `index_orb.txt` + `.log`, `shock_strat.txt`, `shock_strat_USTEC_US30.txt`, `statemachines.txt`, `statemachines_c2.txt`, `pyramid_eval.txt`, `validate_candidates.txt`, `ubs_gate_stress.txt`, `wfo_meta_wfo.txt`, `wfo_meta_meta.txt`, `portfolio_outlier.txt`, `*.log`.

Dữ liệu trung gian: `research/v118_lab/data/ticks_ext/{USTEC,US30}` (144 parquet tháng), `data/bars_ext/{USTEC,US30}`, `data/ticks_npy_ext/{USTEC,US30}_<year>_{ts,bid,ask}.npy`, `data/phase4/candidate_trades.pkl`, `data/phase4/trend_faithful_trades.pkl`.

Charts (`research/v118_lab/phase4/charts/`): `stitched_equity_portfolio.png`, `monthly_heatmap_R.png`, `correlation_matrix.png`, `trend_faithful_equity.png`, `forensic_ubs_yearly.png`, `mc_placebo_hist.png`.

Không sửa `ea/QuantumNeon/`, `presets/`, `QUANTUM_NEON.md`, `README.md` (không tích hợp); không commit/push.

---

## 10. Hạn chế & việc chưa kiểm chứng

- Replica GoldBeaver UBS/Hoggy/Titan: dùng nến H1/M30 UTC-resampled cho index/ext, chưa mô phỏng NFP flatten, virtual-SL modify latency, forming-bar pivot, daily-scale trail, throttle request 1500/24h; UBS single-position/group + cancel opposite pending là đơn giản hóa. Titan/Hoggy chưa chạy tick-exact riêng.
- Iron replica: chưa aged-exit; spread filter dùng M30 avg thay vì tick spread; trailing dùng tick-level MFE (EA chỉnh SL theo giá hiện tại) — kết quả định tính (edge live yếu) nhất quán với nhiều biến thể.
- Trend faithful: dùng M15 bars resampled UTC; trail dời SL tại close M15 (đúng code TrendEngine) nhưng bỏ qua bước BL_ModifySLTP fail/latency và spread filter; H4 dùng bar H4 của bộ dữ liệu (XAU) / resample (mã khác).
- IB ORB/COMEX/State machines: dùng ATR M15 M5-resampled; trend H4 từ H4 bars (XAU) hoặc resample 240′ (index) — H4 boundary UTC lệch 2–3h so với server MT5; COMEX ORB giả định "entry stop tại biên range ±0.05 ATR" thay vì mô phỏng tick-level trong range.
- Cost USTEC/US30: swap qua đêm đặt 0 (giả định); slippage 0.5/0.8 point ước lượng từ median spread; không có commission; độ nhạy stress 1.5x/2x đã chạy nhưng chưa có bảng phí Exness thực tế cho index.
- Portfolio simulator cộng R theo ngày (additive) chưa mô phỏng path-dependent concurrent risk/margin/equity compounding; max concurrent 7–9 vị thế được báo cáo riêng; chưa có synchronous multi-asset simulator như Phase 3 (chỉ daily series + correlation).
- MC random-side cho UBS/QN Trend không chạy được (simulator riêng không có mirror event), chỉ chạy cho các event-based candidates; WFO refit chỉ thử 1 họ tham số (IB ORB) với 12 cấu hình — kết quả âm không khẳng định mọi họ khác cũng vậy.
- Một số kết quả phụ thuộc đơn vị R = 1R/lệnh; không phải quy đổi USD/PnL tài khoản; tỷ lệ lot cố định trong các replica không ảnh hưởng R.
