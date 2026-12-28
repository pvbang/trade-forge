# PHASE 3 LOG — Thoát khỏi "bức tường chi phí": Swing cấu trúc, Passive Limit, Đa tài sản & Order-Flow Daily

Ngày chốt: 2026-12-28. Dữ liệu: Exness real ticks 2021-01 → 2026-12 cho **XAUUSD, XAGUSD, EURUSD, USDJPY, DXY (đã có từ Phase 2) + BTCUSD, US500, GBPUSD (tải mới Phase 3, mỗi mã 72 file tháng)**. Mọi kết quả dưới đây là **tick-exact** (simlib numba), chi phí: spread thực trong tick + slip 0.3×spread mỗi chiều + commission $7/lot round-turn + **swap qua đêm ~3.65%/năm notional (BTC 18.25%/năm) + triple-swap thứ Tư**, tức mô hình chi phí bảo thủ hơn Phase 1 (swap XAU cố định 0.15 → giờ 0.20 và theo DST).

> **Phát hiện hạ tầng quan trọng:** dữ liệu Exness nghỉ hằng ngày **21:00–22:00 UTC khi Mỹ đang DST (khoảng tháng 3–11), 22:00–23:00 UTC khi Mỹ mùa đông** (đúng New York 17:00). `simlib` được sửa để mốc rollover/swap và triple-swap (thứ Tư) theo bảng US DST thay vì cố định 22:00 UTC; `load_ticks/load_bars` mở rộng cho mọi tài sản; cache tick năm có **overlap 7 ngày sang năm sau** để không mất trade hold xuyên năm. Phát hiện thêm: `simulate_pair` mirror `tp=0` thành `tp=2*ref` gây "TP ma" cho kịch bản không TP → đã thay bằng `simulate_pair_safe` (TP=0 giữ nguyên 0), và toàn bộ MC trong log này dùng bản đã sửa.

---

## TRỤ CỘT 1 — Kéo dãn chân trời (H1/H4/D1 structural & session flow)

### 1.1 Overnight / Intraday & Session handoff (`results/study_*.txt`, `intraday_profile.txt`, `ovn_*.txt`, `ovn2_*.txt`)
- **Vàng:** drift dương rõ ngoài giờ Mỹ: long 21:00→13:00 UTC +90% log-return 6 năm (5/6 năm dương); US hours 13→21 long −21%. Nhưng khi tính đủ chi phí + swap + triple-swap và test tất cả ngày thường Mon–Thu bằng lịch nghỉ thật (mode pre-break/reopen), tick-exact chỉ **PF 1.16–1.19**, 2022 âm; phiên bản "chỉ mùa đông 21:00→13:00" PF 1.43 trước đó là **do lọc mẫu theo mùa** (has_bar chỉ đúng tháng 11–3) — bác bỏ, không dùng.
- **FX overnight drift là ảo giác chi phí:** EURUSD/GBPUSD/USDJPY có drift dương 21:30–23:00 UTC t-stat 7–9 (6/6 năm) rất hấp dẫn trên bid, **nhưng spread Exness nới 3–6× đúng 21:00–23:00 UTC** (EURUSD 0.54bp → 2.27/1.87bp; USDJPY 0.47 → 2.75/2.62bp). Tick-exact long 21:00→13:00: EURUSD PF 0.69–0.72, USDJPY PF 0.77, XAG PF 0.78 → loại. Đây là minh chứng rõ nhất cho "kiểm tra chi phí trước khi tin vào drift".
- **US500:** overnight 21→13 calendar PF 0.94–1.06 → không có edge.
- **BTC:** basis 2.8bp, London 07–13 +4.9bp (6/6 năm) và off 21→13 +7.6bp nhưng 2022 −16.5bp/2026 −9.7bp; tick-exact long 00:05/24h chỉ PF 0.9–1.0; v1.18 không dùng.

### 1.2 Volatility contraction → expansion & trend cấu trúc (`struct_*.txt`, `nr4_deep_XAUUSD.txt`, `h4_nr.txt`, `tsmom.txt`)
- **XAUUSD NR4 + close>SMA200 D1, long 3 ngày, SL 1.5×ATR_D1:** n=265, WR 58.5%, PF **1.96**, netR +46.5R, 6/6 năm dương; drop top 5% wins PF 1.43; stress 2× PF 1.83; MC p=0.001; plateau NR3–NR7 × SMA50–250: 25/25 dương (PF 1.73–2.16). **Nhưng:** 2026 chỉ +0.4R (PF 1.03), 6 tháng cuối âm nhẹ; **không generalize** sang XAG (PF 1.10), EURUSD (0.95), USDJPY (1.18), BTC (0.98) — là edge riêng vàng, có thể đã suy biến trong chế độ 2026. → không tích hợp.
- Inside day + uptrend PF 1.71 nhưng 2026 −1.9R; Squeeze ATR percentile PF 1.27; NR7 PF 1.41; breakout 20 ngày D1 trên vàng không có edge (n nhỏ, phụ thuộc 1 vài siêu lệnh); post-extreme reversal n=31–47 PF ~0.98 (quá nhỏ); H4 NR8/NR12 long PF 1.34–1.37 nhưng 2021/2023 âm và không ổn định; BTC breakout_up PF 1.72 nhưng 2021 −4.6, 2025 −0.4 (do 2 siêu thắng 2023) → loại.
- TSMOM tuần (20 ngày, hold 7 ngày, SL 2.5×ATR_D1) trên 7 mã: XAU long PF 1.38 (2021–23 âm), USDJPY long 1.23, US500 long 1.12, XAG 1.17, BTC 0.98, EUR 0.81, GBP 0.77 → không đủ bền. Short trên vàng/silver/BTC đều lỗ mạnh → **bất đối xứng long/short được xác nhận: chỉ long mới có kỳ vọng dương trên tài sản trend-up.**
- DXY/XAG cross-conditioning at D1 không tạo edge đủ mạnh (chi tiết `study_*`).

---

## TRỤ CỘT 2 — Passive Limit Execution (`limit_eval.txt`)

- Tín hiệu absorption/overextension 6/6 năm (m_w_imb, m_tick_imb, m_quote_imb, ret_12, rsi15) thuận trend H4/D1; đặt Buy/Sell Limit sâu 0.3–0.8×ATR15, TTL 15–60', **fill siêu bảo thủ** (Ask ≤ Limit − buffer 0.03 với buy; Bid ≥ Limit + buffer với sell; khớp giá limit không cải thiện), SL 1.5×ATR15, TP 2R, hold 120'.
- Kết quả 18 cấu hình: fill 39–55%, **PF 0.71–0.91**, WR 37–44%, expR −0.04 → −0.16R, lỗ mọi năm 2021–2024. Adverse selection: lệnh chỉ khớp khi giá xuyên sâu tiếp tục chạy; tiết kiệm spread không bù nổi. → loại hoàn toàn.

---

## TRỤ CỘT 3 & 4 — Đa tài sản, Feature Mining, Payoff & Conviction (`flow_*.txt`, `fixed_thr.txt`, `final_h04.txt`, `portfolio*.txt`, `components_validation.txt`)

### 3.1 Phát hiện chính: Order-flow bar 5 phút đầu giờ cố định dự báo lợi suất 24h
Từ 34 đặc trưng tick microstructure (mở rộng cho 6 mốc 00/04/07/13/16/20 UTC trên 7 mã), quét Rank IC 24h phi chồng lấn và sàng lọc rolling-percentile/trailing 252 ngày:

- **XAUUSD 04:00–04:05 UTC:** `quote_n = ΣdAsk/(meanSpread·n)` IC 24h **+0.049 (t-like 3.4, 5/6 năm)**; `w_imb = ΣdMid/Σ|dMid|` IC +0.048 (5/6); cả cluster (quote_n, w_imb, eff_xtick, run_imb, tick_imb, t_high) đều dương tại đúng giờ 04h → không phải 1 feature may mắn. Các giờ khác 00/07/13/16/20 yếu hơn nhiều (rolling pct q80: PF 1.23 / 0.83 / 1.17 / 0.95 / 1.18). Tín hiệu = **mua vàng giữ 24h** (long-only; short thua đậm).
- Các cluster phụ: XAU tick_skew tại 00/16/20h; US500 `disp_shift` 16h (IC +0.06–0.10 các năm 2021–25, đổi dấu 2026 — đúng với việc backtest 2026 âm); USDJPY `disp_shift`/`ofi_n` 16h; EURUSD `run_imb` 20h short (IC không ổn định dấu, lãi tập trung 2021). BTC không có flow feature ổn định (IC cao nhất ~0.02).
- Fixed threshold thay rolling: `quote_n` phân vị 80 mỗi năm rất ổn định (0.010–0.014) → dùng ngưỡng cố định được; `w_imb` trôi dần (0.123→0.024) nhưng ngưỡng 0.04 vẫn giữ chân plateau.

### 3.2 Payoff engineering
- với H04 flow: **TP 1R** giảm phụ thuộc đuôi (outlier-drop PF 1.21 vs 1.14) nhưng làm OOS 2025–26 xấu đi (PF 1.18 vs 1.94) do cắt bớt winner lớn → bản tích hợp dùng **không TP, time-exit 24h**.
- SL 0.5–2.0×ATR_D1, hold 12/24/48h, TP 0–2R: toàn bộ 24 ô dương PF 1.10–1.79 (hold 24h tốt nhất, SL 1.0 cân bằng) → plateau rộng.
- Adverse tick-flow exit / time-decay trên H04 không cải thiện so với time-exit 24h; conviction sizing 2-3 tầng không được tích hợp (chưa đủ bằng chứng vượt trội ngoài mẫu, tránh overfit).

### 3.3 Portfolio đa tài sản (`portfolio_validate.txt`, `portfolio_tp.txt`)
- Bộ 8 thành phần: XAU H04 flow + XAU H00/H16/H20 tick_skew + NY-ORE + US500 H16 disp_shift + USDJPY H16 disp_shift + EURUSD H20 run_imb short, giới hạn 1 vị thế/mã: full PF 1.35, stitched 2023–26 PF 1.31, tpd 0.71; **outlier drop top 5% wins: PF 0.99 (−3.4R) → FAIL**; stress 2× stitch PF 1.21; 2026 +0.7R; recent 6M −2.8R.
- Nới 2 vị thế/mã + TP 1R: full PF 1.34, stitched PF 1.31, tpd 0.94, outlier **+30R (PF 1.07)** — sống sót nhưng mỏng; 2026 +2.6R; 6M −6.5R. TP 1.5R: stitched 1.39, tpd 1.03, outlier +16.4R (PF 1.04), 2026 +7.1R, 6M −7.1R.
- Correlation daily PnL giữa các thành phần rất thấp (|ρ|≤0.25, hầu hết <0.1) → về nguyên lý portfolio là đa dạng thật. Tuy nhiên từng thành phần phụ (US500/USDJPY/EURUSD, XAU tick_skew) có IC/outlier yếu và 2026 suy giảm; ưu điểm portfolio đến từ tần suất + đa dạng, không đủ để gọi "vượt trội rõ rệt, ổn định" theo gate. → **Không tích hợp cả bộ; chỉ tích hợp lõi XAU H04 đạt gate độc lập.**
- Giới hạn trung thực: bộ feature được chọn trên toàn bộ 2021–2026 rồi mới đánh giá "OOS" 2023–26 (threshold cố định, không refit) — OOS không hoàn toàn mù với việc chọn feature; các thành phần phụ càng dễ bị data-snooping.

### 3.4 Chiến lược tích hợp: XAUUSD Order-Flow Daily (fixed threshold, enum 16, magic +75)
Luật: Mon–Thu UTC; bar 04:00–04:05 UTC tích lũy tick (prev tick liên tục từ toàn bộ feed, đúng semantics nghiên cứu); tại tick đầu ≥ 04:05 UTC: nếu `quote_n ≥ 0.013` và `w_imb ≥ 0.04` → BUY market; SL = bid tham chiếu − 1.0×ATR14(UTC D1); TP = 0; time-exit tại tick đầu ≥ 24h sau 04:05 UTC; 1 lệnh/ngày; long-only.

Kết quả tick-exact (`final_h04.txt`):
| Kiểm định | Kết quả |
|---|---|
| Toàn kỳ 2021–2026 | n=222, WR 56.3%, **PF 1.64**, expR +0.111, netR +24.5R, maxDD 2.8R, maxCL 5, tpd 0.10 |
| Theo năm | 2021 +0.3 (PF1.04) · 2022 +2.8 (1.35) · 2023 +4.4 (1.98) · 2024 +8.2 (2.10) · 2025 +3.9 (1.49) · 2026 +4.9 (2.18) → **6/6 năm dương** |
| Stitched WFO 2023–26 | n=137, WR 59.1%, **PF 1.89**, netR +21.5R, maxDD 2.8R, tpd 0.09 |
| IS / VAL / OOS | PF 1.63 (+14.4R) / 1.45 (+4.0R) / **1.94** (+6.1R) |
| Bỏ top 5% wins | PF **1.14**, netR +5.2R (vẫn dương) |
| Stress 1.5× / 2× chi phí | PF **1.57 / 1.51**, netR +22.4 / +20.3R |
| Monte Carlo random-side 1000 | obs +24.5R, p=**0.003** (<0.01) |
| Plateau 7 quote_n × 5 w_imb | **35/35 dương** (PF 1.43–1.94; outlier PF >1.0 gần như toàn bộ) |
| Recent 12M / 6M | PF 2.18 (+4.9R) / PF 1.37 (+1.3R) |
| So NY-ORE (cùng chi phí) | NY-ORE PF 1.13, OOS 1.13, outlier PF 0.84 FAIL, tpd 0.29 → flow tốt hơn rõ rệt về PF/OOS/outlier/stress, kém hơn về tần suất |

**Đối chiếu MT5 Strategy Tester CLI** (Vantage XAUUSD+, M5, Model=4 real ticks, 2026-06-01→2026-12-15, Risk 0.5%, $10k, ex5 test tên QN118_FLOWTEST để tránh cache `ExpertParameters`): 9 lệnh BUY đúng 06:05 server mùa đông / 07:05 server mùa hè (= 04:05 UTC), SL đúng `refBid − ATR_D1` (ATR 70.9–113.9 USD), time-exit đúng 24h, 2 lệnh SL; final balance 10 007.90 USD. Chênh lệch với Exness do feed Vantage khác và min-lot 0.01 (risk thực ~1%/lệnh khi risk 0.5%). Log lưu `results/mt5_tester_flowdaily.txt`.

**Giới hạn:** tần suất 0.10 lệnh/ngày (thấp hơn mục tiêu portfolio 0.8–2.0); long-only; 2021 mỏng (+0.3R); số tín hiệu 2026 giảm còn 19; chưa có forward test ngoài 2026-12-27; phụ thuộc chất lượng tick/quote của broker cho `quote_n`; EA dùng offset server mặc định UTC+2/+3 (Vantage) qua `QN_SuServerOffsetMin` — broker khác cần kiểm tra giờ đặt lệnh rơi đúng 04:05 UTC.

---

## FILE BÀN GIAO
- Scripts: `research/v118_lab/phase3/scripts/` (`p3lib.py`, `simlib` patches in `research/v118_lab/scripts/simlib.py`, `build_ticks_npy_p3.py`, `download_ext3.py`, `micro_ext.py`, `p3_study.py`, `p3_intraday.py`, `p3_ovn.py`, `p3_ovn2.py`, `p3_ovn_deep.py`, `p3_struct_eval.py`, `p3_tsmom.py`, `p3_h4_nr.py`, `p3_nr4_deep.py`, `p3_limit_eval.py`, `p3_flow_ic.py`, `p3_flow_multi.py`, `p3_flow_verify.py`, `p3_flow_grid.py`, `p3_flow_roll.py`, `p3_flow_screen.py`, `p3_flow_screen_roll.py`, `p3_fixed_thr.py`, `p3_final_h04.py`, `p3_tune_h04.py`, `p3_components.py`, `p3_portfolio.py`, `p3_portfolio_validate.py`, `p3_portfolio_tp.py`, `p3_charts.py`, `p3_fastsim.py`, `p3_events.py`).
- Kết quả: `research/v118_lab/phase3/results/` (study_*, ovn*, struct_*, nr4*, h4_nr, tsmom, limit_eval, ic_swing, flow_ic_multi, flow_*, fixed_thr, final_h04, components_validation, portfolio*, mt5_tester_flowdaily).
- Charts (đã tự đọc kiểm tra): `phase3/charts/{stitched_equity_flow, monthly_heatmap_flow, flow_ic_stability, cross_asset_leadlag, mc_hist_flow, plateau_flow}.png`.
- Mã EA: `ea/QuantumNeon/FlowDailyEngine.mqh` (mới), wiring trong `Quantum Neon v1.18.mq5`, `SignalFx.mqh`; build 0 errors/0 warnings; `Quantum Neon v1.18.ex5` + `versions/`; preset `presets/QuantumNeon_FLOW_Fixed.set`, `QuantumNeon_FLOW_Risk.set`; docs `QUANTUM_NEON.md` §12, README.
