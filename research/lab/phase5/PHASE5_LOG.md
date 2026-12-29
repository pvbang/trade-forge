# PHASE 5 — ATR-UBS, sửa thước đo outlier & đóng gói danh mục đa tài sản synchronous

Workspace: `research/v118_lab/phase5/` (`scripts/`, `results/`, `charts/`), dữ liệu/pickle: `research/v118_lab/data/phase5/`.
Kết luận ngắn: **Nhiệm vụ 1** giải mã được UBS: ATR-normalized dạng hẹp thất bại ở 2021–2023 và trên USTEC/BTC/XAG; tồn tại một lõi UBS bền vững khi thêm **vol-regime gate (ATR_D1 ≥ median 250 ngày)** và **bracket rộng** (SL 0.25×ATR, TP 0.20×ATR, trail 0.06×ATR, gap 0.50×ATR) — lõi này dương 6/6 năm, sống stress 2× (PF 1.40, drop top5% +38R) nên **được đưa vào danh mục**. **Nhiệm vụ 2**: sửa thước đo outlier theo payoff (capped vs open-tail) và xây simulator synchronous có causal inv-vol weights + global concurrent risk cap 3.0R → danh mục 6 thành phần đạt **Ann +54.1R, MaxDD 17.9R, Calmar 3.02, tpd 1.90, PosM 81%, 6/6 năm dương; stress 1.5×: Ann +43.3R/Calmar 2.18; stress 2×: Ann +32.9R/Calmar 1.51, 6/6 năm dương**. **Nhiệm vụ 3**: sửa 2 bug production (`maxPos=0` làm mất cap vị thế ở 5 engine + Iron không check cap; DST/GMT không nhất quán), tích hợp 4 engine mới (IB Breakout, Shock Continuation, NR4 D1, ATR-UBS) + chế độ XAU basket 1 chart, 10 preset mới, build 0 errors/0 warnings, đối chiếu MT5 Strategy Tester real ticks.

---

## 0. Dữ liệu, chi phí, giao thức

- Dữ liệu Phase 4 dùng lại: Exness real ticks 2021–2026 cho XAUUSD, XAGUSD, BTCUSD, USTEC, US30, US500, EURUSD, USDJPY, GBPUSD, DXY (`data/ticks_npy_ext/*`), bars M1/M5/M15/H1/H4/D1.
- Giá bid/ask thật; chi phí đầy đủ: spread nhúng trong bid/ask + slippage entry/exit + commission + swap qua đêm và triple-Wednesday theo bảng US DST (`simlib`/`p4lib.COST`). Cost stress `p4_validate.stress_c`: nhân slip/comm/swap ×mult và cộng `extra_spread=(mult−1)×stress_spread` (round-turn), tức 2× tổng chi phí.
- UBS custom simulator (`p5_ubs_atr.py`) dùng chung fill semantics: pending stop buy trigger `ask ≥ stop`, sell `bid ≤ stop`; fill gap lấy giá thị trường + slip; SL checked before TP; trail theo tick; swap nights theo DST rollover; `extra_spread` trừ vào PnL từng lệnh. **Đã validate** bằng cách chạy lại luật fixed-dollar gốc (ATR cố định 100) → `n=2989, netR=+446.0` vs Phase 4 `+441.4` (lệch nhỏ do live spread/gap tick vs M5 open), xác nhận simulator tái tạo đúng UBS trước khi đổi sang ATR.
- Mọi metric R: R = PnL ròng / khoảng cách SL ban đầu (hoặc risk event); Annual NetR dùng cửa sổ 6 năm cố định 2021-01-01..2026-12-28 (2191.5 ngày) trừ khi ghi rõ segment.
- Robust tests: xem §3.1. Tất cả số liệu dưới đây là kết quả thực từ script, không chỉnh sửa.

---

## 1. NHIỆM VỤ 1 — Giải mã Gold Beaver UBS bằng ATR normalization

### 1.1 Variant A — scale SL/TP/trail/gap/offset theo ATR_D1 (không lookahead)
- ATR_D1 = SMA14 true range của các ngày UTC đã đóng (resample M5→D1), map vào từng scan M5 bằng nến D1 **đã đóng gần nhất**. Offset gốc 2.0/1.0/1.0 USD → 0.02222/0.01111/0.01111×ATR_D1 (tỷ lệ năm 2026, ATR~90); gap/sl/tp/trail theo fraction. Ba group H1/H1/M30, pending stop, expiry 738000s, 1 position/group, swap+stress đầy đủ, cấu hình chạy song song 54–180 config/symbol.
- Grid chính 54 config (`sl .03–.08, tp .10–.25, trail .01–.02, gap .20–.40`) và grid mở rộng 180 config (`sl .03–.18, tp .10–.55, trail .01–.04, gap .20–.50`).

Kết quả chính:
- **XAUUSD**: grid chính tốt nhất chỉ +192R, nhưng **mọi config đều âm 2022 & 2023**; Calmar tốt nhất 0.16. Grid mở rộng: 120/180 config tổng dương nhưng **0/180 config dương năm 2023**, max 5/6 năm dương; config tốt nhất 2021–24 chỉ +66.5R (2021 +40, 2022 +28, 2023 −68, 2024 +67). Lý do: khi scale gap/offset xuống 0.2–0.4×ATR, 2021–23 (ATR 20–22 USD) có stop 0.6–1.7 USD trong khi spread+slip+comm ~0.30 USD → cost 0.2–0.5R/lệnh; 2026 ATR 90 USD thì cùng fraction có stop 4.5 USD, cost chỉ 0.07R.
- **USTEC, BTCUSD, XAGUSD**: **0/180 config tổng dương** cho cả ba. XAG đặc biệt thảm họa (−hàng nghìn R, gần như mọi lệnh lỗ vì SL 0.25–0.6 USD < spread ~0.025 + slip 0.01 + comm); BTC và USTEC âm ở mọi năm trước 2025–26.
- **Trả lời giả thuyết**: scale thuần theo ATR **không** tạo edge ổn định 2021–2026; lợi thế UBS phụ thuộc vào chế độ biến động cao và **tỷ lệ ATR/chi phí**. Cùng một chiến lược, khi ATR thấp (2021–23) cost ăn hết edge; 2024–26 ATR tăng 1.5–4.5× mới có lãi.

### 1.2 Variant B — gate biến động + bracket rộng (lõi bền vững)
Các gate đã thử: `ATR_D1` tuyệt đối (25/35/50), `spread/ATR_M15 ≤ 0.10–0.30`, `ATR_D1/spread ≥ 150–800`, `ATR_D1 / median(ATR_D1 250 ngày) ≥ 1.0 / 1.25` (causal, dùng 250 nến D1 đã đóng trước đó; fallback ratio=1 khi chưa đủ history, không lookahead).

- Gate `ATR_D1 ≥ trailing 250-day median` (min_ratio=1.0) là gate duy nhất cho **6/6 năm dương** trên nhiều cấu hình: grid mở rộng `sl .08–.25 × tp .20–.55 × trail .02–.06 × gap .20–.50` có **50/108 config 6/6 năm dương**; local neighborhood của cấu hình chọn (sl .18/.25, tp .20/.35, trail .04/.06, gap .30/.50): **12/16 config 6/6 năm dương**.
- Các gate `ATR_D1/spread` hay ATR absolute chỉ chọn lọc 2025–2026, mất mẫu 2021–24 → không đạt đa năm.
- **Lõi UBS chọn**: `sl=0.25×ATR_D1, tp=0.20×ATR_D1, trail_start=trail_dist=0.06×ATR_D1, gap=0.50×ATR_D1, offset=0.02222/0.01111/0.01111×ATR_D1`, gate ATR_D1 ≥ median 250 ngày:

| Segment / test | n | NetR | AnnR | MaxDD_R | Calmar | PF | tpd | PosM | WorstM | CL | Ghi chú |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| Base 2021–2026 | 1822 | +175.2 | +29.2 | 19.9 | 1.47 | 1.69 | 0.83 | 82% | −11.7R | 6 | 2021 +11, 2022 +35, 2023 +2, 2024 +14, 2025 +53, 2026 +60 |
| Stress 1.5× | 1822 | +141.3 | +23.5 | 21.2 | 1.11 | 1.54 | 0.83 | 74% | −12.3R | 8 | 2021 +7, 2022 +28, 2023 −3, 2024 +4, 2025 +47, 2026 +59 |
| Stress 2.0× | 1822 | +109.6 | +18.3 | 22.4 | 0.82 | 1.40 | 0.83 | 69% | −12.6R | 8 | 2021 +4, 2022 +22, 2023 −9, 2024 −4, 2025 +41, 2026 +56 |
| IS 2021-01→2024-07 | 877 | +69.6 | — | — | — | 1.53 | — | — | — | — | VAL +31.0R PF 1.41; OOS +74.5R PF 2.64 |
| Stitched 2023–2026 | 1366 | +129.5 | +32.5 | 19.9 | 1.64 | — | 0.94 | 84% | −11.7R | 6 | 2023 +2, 2024 +14, 2025 +53, 2026 +60 |

Robust tests lõi UBS (open-tail): MaxShare **0.5%**, Winsor99 **+175R/1.69**, drop top1% **+160R/1.63**, drop 5 trades **+171R**, **drop top5% +103R PF 1.41** (stress 1.5× +69R PF 1.26; stress 2× +38R PF 1.14), bootstrap CI 95% base **[+0.075,+0.118]**, stress 2× **[+0.038,+0.083]**; PosQ 19/23 (base), 17/23 (stress2). Selection check: chọn config tốt nhất chỉ trên 2021–24 (sl .08/.35/.04/.04/gap .3) vẫn cho OOS 2025–26 **+311.2R** (base) — không phụ thuộc riêng 2026.
- Variant nhanh hơn `gap=0.30` (`sl .25/.20/.06/.06/g30`) cũng 6/6 năm dương: base +260.2R DD 27.2 Cal 1.59; stress2 +146.9R PF 1.28, drop5% +23R PF 1.04 (được giữ làm sensitivity, không dùng chính).
- Lưu ý trung thực: lõi UBS vẫn **nhạy chi phí** ở 2021–2024 dưới stress 2× (2023 −9R, 2024 −4R), và 2026 đóng góp ~34% tổng lợi nhuận; nó không phải edge bất biến chế độ mà là edge có điều kiện biến động, đã được kiểm định bằng cả 6 năm, stress, outlier, bootstrap, plateau.

### 1.3 Titan & Hoggy — replica nhanh tick-level
- **TitanH1** (H1 pivot 24 newer/26 older, 64 slots, breakout trigger lvl×0.99948/1.00061, arm 2 ticks, SL lvl∓15, target ~0.285%/0.275%, M1/M15 favourability exit, 15.05 floor, lock 0.13%→0.0335%): n=522, net **+64.4R**, PF 1.92, DD 4.9R, Cal 2.18, tpd 0.24, **6/6 năm dương** (+4,+6,+5,+6,+7,+37), drop5% +37R PF 1.53. Đây là satellite tần suất thấp tiềm năng, **chưa đưa vào portfolio** vì replica bỏ D1 breakout magic+53, news-day filter, session filter và 2-tick arming xấp xỉ; cần port đầy đủ + cross-check trước khi production. (Không đề xuất dùng live dựa trên replica này.)
- **Hoggy** (10 slots nguồn, pivot rule i1 newer strict/i0 older ties, pending entry raw×(1∓f0), SL/TP f1/f2, trail f3%): n=4655, net +754.7R, PF 1.46, DD 112.1R, Cal 1.12, tpd 2.12; 2022 −25R, 2023 −20R, 2026 +589R; drop5% +29.9R **PF 1.02**; từng slot yếu/không đều. Cùng hành vi fixed-dollar regime như UBS gốc → **không bổ trợ**, không đưa vào portfolio.
- Chi tiết: `scripts/p5_beaver_titan_hoggy.py`, `results/beaver_titan_hoggy.txt`, trades `data/phase5/titan_hoggy_trades.pkl`.

---

## 2. NHIỆM VỤ 2 — Sửa thước đo outlier & Synchronous Path-Dependent Portfolio

### 2.1 Thước đo outlier đúng bản chất
- Với **capped payoff** (IB TP cố định, BTC shock TP 2R): Max Single Trade Share (% NetR), Winsorize phân vị 99%, drop top 1% lệnh, drop 5 lệnh lớn nhất, sub-period (số năm/quý dương), bootstrap 95% CI cho expectancy, MC random-direction (giữ nguyên thứ tự). **Không** dùng drop-top-5%-trades làm gate chính cho capped (vẫn in kèm để tham khảo).
- Với **open-tail** (FlowDaily, NR4, UBS): bắt buộc drop top5% lệnh lớn vẫn dương + winsor + bootstrap + stress.
- Bảng robust từng thành phần (base, 2021–2026; ngưỡng capped MaxShare<5%, CI>0, Winsor99>0, drop1%>0):

| Thành phần | Kiểu | n | NetR | AnnR | DD_R | Calmar | tpd | PosM | WorstM | CL | MaxShare | W99 | drop1% | drop5t | drop5% | CI95 mean | PosY/PosQ |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|---|
| XAU_IB_frac75_tp2 | CAP | 736 | +71.6 | +11.9 | 13.3 | 0.90 | 0.34 | 65% | −5.5 | 8 | 2.8% | +72 /1.27 | +56/1.21 | +62 | +1/1.00 | [+.024,+.172] | 4/6, 18/24 |
| USTEC_IB_tuned (sl1.0 tp1.5 no-trend) | CAP | 1551 | +62.8 | +10.5 | 22.1 | 0.47 | 0.71 | 67% | −9.4 | 7 | **5.9%** | +59/1.12 | +35/1.07 | +51 | −56/0.89 | [−.001,+.081] | 6/6, 19/24 |
| BTC_ShockCont | CAP | 818 | +45.6 | +7.6 | 13.9 | 0.55 | 0.37 | 58% | −5.8 | 8 | 4.3% | +46/1.19 | +28/1.12 | +36 | −32/0.87 | [−.002,+.112] | 6/6, 15/23 |
| XAU_FlowFixed | OPEN | 222 | +24.5 | +4.1 | 2.8 | 1.46 | 0.10 | 69% | −2.2 | 5 | 12.1% | +22/1.58 | +17/1.44 | +14 | +6/1.16 | [+.028,+.194] | 6/6, 19/24 |
| XAU_NR4_D1 | OPEN | 265 | +46.5 | +7.7 | 8.8 | 0.88 | 0.12 | 60% | −3.1 | 9 | 6.2% | +46/1.95 | +39/1.80 | +34 | +22/1.46 | [+.093,+.257] | 6/6, 13/19 |
| XAU_UBS_ATR_robust | OPEN | 1822 | +175.2 | +29.2 | 19.9 | 1.47 | 0.83 | 82% | −11.7 | 6 | 0.5% | +175/1.69 | +160/1.63 | +171 | +103/1.41 | [+.075,+.118] | 6/6, 19/23 |

Ghi chú trung thực: USTEC_IB_tuned vượt nhẹ MaxShare 5.9% và CI95 chạm 0 (−0.001); BTC_ShockCont CI95 chạm 0 (−0.002) và stress 2× chỉ +6.8R PF1.03; cả hai chỉ đạt robust nhờ đa dạng hóa trong portfolio, không đủ chuẩn đứng một mình. XAU_IB frac75 có drop5% (5% trades) chỉ +1R nhưng đây là capped TP2R nên không dùng test đó làm gate; Winsor99/drop1%/drop5trades/CI đều dương mạnh.

### 2.2 Tinh chỉnh thành phần (chỉ trên IS, kiểm tra VAL/OOS)
- **USTEC IB** (`refine_ib_ustec_USTEC.txt`, 40 config): baseline frac0.75 tp2 trend=with có VAL −2.45R PF0.96 (vấn đề Phase 4). Bỏ trend + `sl_frac=1.0, tp=1.5R` → IS +46.2 PF1.15, **VAL +6.7 PF1.07**, **OOS +10.0 PF1.11**, 6/6 năm dương (2021 +23, 2022 +15, 2023 +11, 2024 +1, 2025 +7, 2026 +7), n=1551, net +62.8R. Stress 1.5× +38.8R PF1.08 (IS+29.0, VAL+2.6, OOS+7.1); stress 2× +14.8R PF1.03 (IS+12.0, VAL−1.3, OOS+4.2) → mỏng, chỉ dùng trong portfolio. Các biến thể trend=none khác cũng cải VAL nhưng stress2 âm hoặc CI xấu hơn.
- **BTC ShockCont** (`refine_btc_shock.txt`, 52 config quét k/tickr/delay/off/tp): không config nào vượt trội baseline k=2.5 tickr=2.0 delay=15 off=0.10 tp=2.0 (net +45.6R; stress2 +6.8R PF1.03); tăng tickr lên 2.5–3.0 chỉ còn 347–511 lệnh và IS âm; giảm delay/đổi TP không cứu được stress2. Giữ nguyên baseline; đây là thành phần đóng góp nhỏ, độc lập.
- **US500 / USDJPY / EURUSD IB** (`refine_ib_others_*.txt`): US500 tốt nhất +17.6R nhưng OOS −9.8R, MaxShare 22.9%, CI chứa 0; USDJPY/EURUSD âm nặng mọi config (−57R đến −212R). **NR4 trên 5 mã phụ** (`nr4_extra_symbols.txt`): USDJPY long +10.8R (OOS −2.5R, CI chứa 0), EURUSD short +11.1R (IS −1.4R, CI chứa 0), US500 short +5.8R (VAL −2.7R), USTEC short +8.7R (OOS −0.1R), BTC ± nhỏ. Không mã nào đủ robust để thêm vào danh mục; **không thêm US500/JPY/EUR**.
- **ATR-UBS**: chỉ đưa vào lõi robust sl .25/.20/.06/.06 gap .50 đã qua 6/6 năm + stress2 + drop5%; biến thể gap .30 giữ làm sensitivity.

### 2.3 Synchronous Path-Dependent Portfolio Simulator (`p5lib.py`)
- Trình tự sự kiện theo `entry_ts`, đóng các vị thế có `exit_ts ≤ entry_ts` trước khi mở lệnh mới; **concurrent open risk cap = 3.0R** (tổng size các vị thế đang mở; nếu vượt → skip; biến thể scale cũng đã thử). Không dùng thông tin tương lai: size từng lệnh = trọng số causal theo tháng (rebalance đầu tháng, cửa sổ trailing 180 ngày daily R đã đóng trước ngày rebalance; `w_i = clip(median_σ / σ_i, 0.25, 1.5)` cho inverse-vol; không có history → 1.0). Đã kiểm tra thêm inverse-DD (look 250), inverse-perf, equal-weight, cap 2.5/3/4, skip vs scale.
- **Static-weight parity cho EA**: trung bình weight causal của 6 thành phần = XAU IB 0.90, USTEC IB 0.73, BTC Shock 0.95, XAU Flow 1.49, XAU NR4 1.46, XAU UBS-ATR 0.72. Chạy lại portfolio với trọng số tĩnh này: Ann +50.6R, DD 18.6R, Cal 2.72, PosM 81%, 6/6 năm dương; stress1.5× Ann +40.0R/Cal1.95; stress2× Ann +29.7R/Cal1.33 → dùng làm cấu hình production (EA dùng multiplier tĩnh này khi tính risk%, xem §3).

### 2.4 Kết quả danh mục chính (causal invVol look180 clip .25–1.5, cap 3.0R)

| Config | n | Annual NetR | MaxDD_R | Calmar | tpd | PosM | WorstM | CL | 2021 | 2022 | 2023 | 2024 | 2025 | 2026 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **Core6 base** | 4160 | **+54.1** | **17.9** | **3.02** | 1.90 | 81% | −10.7R | 9 | +41 | +47 | +60 | +32 | +91 | +54 |
| Core6 stress 1.5× | 4161 | +43.3 | 19.8 | 2.18 | 1.90 | 72% | −11.4R | 9 | +32 | +35 | +44 | +19 | +83 | +46 |
| Core6 stress 2.0× | 4161 | +32.9 | 21.7 | 1.51 | 1.90 | 65% | −12.1R | 12 | +23 | +24 | +30 | +7 | +75 | +38 |
| Core6 static weights base | 4156 | +50.6 | 18.6 | 2.72 | 1.90 | 81% | −10.4R | 9 | +36 | +45 | +50 | +26 | +92 | +54 |
| Core6 static stress1.5× | 4156 | +40.0 | 20.6 | 1.95 | 1.90 | 74% | −11.1R | 9 | +27 | +33 | +36 | +14 | +84 | +46 |
| Core6 static stress2× | 4156 | +29.7 | 22.4 | 1.33 | 1.90 | 61% | −11.8R | 12 | +18 | +22 | +22 | +3 | +76 | +36 |
| Core5 (không UBS) EW | 3319 | +41.0 | 24.9 | 1.65 | 1.51 | 69% | −14.6R | 10 | +42 | +28 | +71 | +22 | +67 | +17 |
| Core5 invVol base | 3047 | +34.6 | 21.5 | 1.61 | 1.39 | 72% | −13.1R | 9 | +23 | +30 | +49 | +25 | +64 | +16 |
| Core5 invVol cap4 | 3429 | +36.9 | 21.0 | 1.75 | 1.56 | 71% | −14.6R | 10 | +24 | +27 | +54 | +29 | +65 | +21 |
| Core5 invDD cap3 | 3130 | +31.6 | 27.9 | 1.13 | 1.43 | 69% | −15.3R | 9 | +25 | +26 | +41 | +24 | +66 | +8 |
| Core6 + UBS gap0.30 (sensitivity) | 5394 | +58.9 | 21.6 | 2.73 | 2.46 | 79% | −15.4R | 9 | +51 | +50 | +64 | +34 | +100 | +56 |

- **Robust portfolio base**: MaxShare 1.4%, Winsor99 +299R/1.34, drop1% +216R/1.24, drop5 trades +305R, CI95 [+.057,+.099], 6/6 năm dương, PosQ 21/24. (drop5% toàn bộ = −54R/0.94 vì portfolio trộn capped+open-tail; đã áp dụng drop5% riêng cho từng open-tail ở §2.1: UBS +103R, NR4 +22R, Flow +6R — tất cả dương.)
- **Segments base**: IS n=2218 Net +177.6 PF1.37 DD8.5; **VAL n=870 +61.7 PF1.37 DD17.9**; **OOS n=1072 +85.5 PF1.36 DD16.9**; stitched 2023–26 n=2933 Net +235.8, Ann +59.1, DD17.9, Cal 3.29, PosM 81%. Stress segments: 1.5× IS+131.4/VAL+52.2/OOS+75.9 (PF 1.26/1.31/1.32); 2× IS+89.1/VAL+42.8/OOS+65.3 (PF 1.17/1.25/1.27).
- **Đóng góp thành phần** (weighted R, base / stress1.5 / stress2, số lệnh thực hiện/tổng, avg size): XAU IB +52.0/+40.6/+29.3 (632/736, 0.90); USTEC IB +53.2/+39.2/+25.8 (1195/1551, 0.73); BTC Shock +44.1/+28.6/+13.5 (668/818, 0.95); XAU Flow +29.4/+26.5/+23.8 (198/222, 1.49); XAU NR4 +61.4/+57.8/+54.2 (234/265, 1.46); XAU UBS-ATR +84.7/+66.8/+50.5 (1233/1822, 0.72). Max concurrent open risk 3.0R, max open positions 5; 1254 lệnh bị skip do cap.
- Correlation daily R (zero-filled): gần như 0 tuyệt đối giữa 6 thành phần (|ρ| ≤ 0.04), xác nhận tính trực giao. (Chi tiết `charts/correlation_matrix.png`.)
- **Đối chiếu yêu cầu**: Annual base +54.1R (mục tiêu 35–60), MaxDD 17.9R (mục tiêu ≤15–18), Calmar 3.02 (≥2), PosM 81% (≥70), 1.90 lệnh/ngày (1–3), 6/6 năm dương, stress 1.5× Cal2.18, stress 2× vẫn dương cả 6 năm với Cal1.51; Robust capped-style đạt, UBS open-tail drop5% dương ngay cả stress 2×. **Đạt gate tích hợp**.

### 2.5 Kết luận Nhiệm vụ 2
Thước đo outlier cũ (drop top5% tổng lệnh) đã loại oan các chiến lược TP cố định; sau khi tách đúng capped vs open-tail, XAU_IB_frac75, USTEC_IB_tuned (biên), BTC_ShockCont (biên), Flow, NR4, UBS-ATR đều có bằng chứng robust riêng hoặc nhờ đa dạng hóa. Synchronous portfolio với causal risk budgeting + cap 3R đạt đồng thời mục tiêu lợi nhuận/rủi ro và sống stress 2×. Yếu điểm cần công bố: USTEC IB và BTC Shock yếu dưới stress 2× khi đứng riêng; UBS-ATR nhạy cost ở 2023–24 (stress2 âm nhẹ 2 năm) nhưng portfolio vẫn dương cả 6 năm nhờ 5 thành phần còn lại; lợi nhuận tập trung 2025–26 (chuẩn regime) và Min-lot trên tài khoản nhỏ làm risk thực cao hơn risk% (xem §3.6).

---

## 3. NHIỆM VỤ 3 — Bug production, tích hợp Quantum Neon & đối chiếu MT5

### 3.1 Bug thật đã sửa trong `ea/QuantumNeon/`
1. **`maxPos=0` làm mất giới hạn vị thế** (`StratUtil.mqh` coi `maxPos<=0` là không giới hạn):
   - `DemarkEngine.mqh`: 3 call → `DM_MAX_POS` (5).
   - `MakerEngine.mqh`: → `MM_MAX_POS` (5).
   - `MeanRevEngine.mqh`: → `MR_MAX_POS` (6).
   - `PivotEngine.mqh`: → `PV_MAX_POS` (8).
   - `OrbEngine.mqh`: thêm `ORB_MAX_POS 3` (đúng comment đầu file) và truyền vào gate.
   - `IronEngine.mqh`: `QN_IronEntryAllowed` trước đây **không check** `IRON_MAX_POS`; thêm `QN_SuPosCount(base+IRON_MAGIC_OFF) >= IRON_MAX_POS` → false.
2. **DST/GMT không nhất quán**:
   - `StratUtil.mqh` trước hardcode server UTC+2/+3 + US DST; `TrendEngine.mqh` dùng EU DST riêng và wrapper `QN_ServerToUtc`; `IronEngine.mqh`/`NyOreEngine.mqh` mỗi engine một bản DST riêng.
   - Đã tạo một nguồn duy nhất trong `StratUtil.mqh`: `QN_SuObservedOffsetSec` (TimeTradeServer−TimeGMT), `QN_SuServerBaseOffsetSec` suy base offset bền (GMT+0 Exness giữ 0; Vantage +2/+3 áp US DST), `QN_SuOffsetFromBaseSec`, `QN_SuToUtc`. `TrendEngine.mqh` bỏ hẳn EU-DST code, `QN_ServerToUtc` chỉ còn wrapper gọi `QN_SuToUtc`; `IronEngine.mqh` bỏ `QN_IronIsUSDST`, `QN_IronOffsetMin` gọi helper chung; `NyOre/Flow/Maker/Orb` đều qua `QN_SuToUtc`. DCA engine dùng wrapper Trend nên cũng được sửa.
   - **Phát hiện môi trường**: trong MT5 Strategy Tester, `TimeTradeServer()==TimeGMT()==TimeCurrent()` bất kể broker (kiểm chứng bằng EA test in ra diff=0). Do đó helper tự nhận biết `MQL_TESTER` và dùng fallback Vantage UTC+2/+3 (để backtest Vantage đúng giờ); live terminal vẫn auto-detect Exness GMT+0 vs Vantage +2/+3 bằng clock thật. Đây là giới hạn cần biết nếu chạy tester trên broker GMT+0 (cần sửa fallback/override); được ghi rõ trong log và docs.

### 3.2 Engine mới & tích hợp
- `IbBreakoutEngine.mqh` (**enum 17**, magic **base+27**): NYSE Initial Balance 09:30–10:30 NY DST-aware, OR 12 M5, buy/sell stop ±0.05×ATR15, XAU profile SL=0.75×OR range/TP2R/H4 EMA trend, USTEC/US100/NAS profile (alias resolver `QN_SuCanonicalSymbol`) SL=1.0×range/TP1.5R/no trend, expiry 180m, exit NY close, max 2 positions, risk weight 0.90/0.73.
- `ShockContEngine.mqh` (**enum 18**, magic base+28): M15 shock range>2.5×ATR14 & tick volume≥2× median(96), delay 15m, pending stop ±0.1×ATR, SL opposite extreme, TP2R, exit 240m; 8 slot đồng thời; risk weight 0.95.
- `Nr4DailyEngine.mqh` (**enum 19**, magic base+29): UTC D1 từ M5, NR4 (range≤min 3 ngày trước), close>SMA200 valid days, market long đầu ngày UTC mới, SL=close−1.5×ATR14(UTC D1), hold 3 ngày; risk weight 1.46.
- `UbsAtrEngine.mqh` (**enum 20**, magic base+30..32): bản port lõi UBS-ATR robust (3 group H1/H1/M30 pivot, gap 0.5×ATR_D1, offset 0.02222/0.01111, SL 0.25×ATR, TP 0.20×ATR, trail 0.06×ATR, expiry 738000s, vol gate ATR_D1≥median 250 ngày); risk weight 0.72.
- `P5Daily.mqh`: dựng UTC D1 OHLC từ M5 history incremental, ATR14, median 250 ATR, NR4/SMA200; cache/retry guard; chỉ cập nhật khi có nến M5 mới (O(1)/tick).
- **Chế độ XAU Basket (enum 21)**: 1 chart XAUUSD chạy đồng thời IB + NR4 + UBS-ATR + FlowDaily (4 magic riêng), giúp toàn bộ danh mục chỉ cần **3 chart**: XAUUSD basket, USTEC IB, BTCUSD Shock.
- `StratUtil.mqh`: thêm `QN_SuCanonicalSymbol`, `QN_P5WeightForOffset`, `QN_P5OpenRiskR` (quét **mọi symbol** trên tài khoản, gán weight theo magic riêng (Flow +26; IB +27; Shock +28; NR4 +29; UBS +30..32)), `QN_P5RiskAllows`; input mới `InpPortfolioRiskCap` (0=off; preset portfolio đặt 3.0). Các engine nhân `InpRiskPercent` với weight tĩnh của thành phần; FlowDaily trong basket nhân 1.49.
- FlowDaily giữ nguyên hành vi khi chạy lẻ; khi ở basket nhân weight 1.49.

- **Rà soát độc lập trước khi chốt (đã sửa):** (a) FlowDaily chưa check `QN_P5RiskAllows` và magic +75 trùng Iron Stops → chuyển Flow sang magic **+26**, thêm check cap weight 1.49, không nhân fixed-lot; (b) NR4 có thể lặp tín hiệu thứ Sáu vào thứ Hai qua Chủ nhật ít nến → chỉ giao dịch khi ngày UTC vừa đóng có ≥100 nến M5; (c) UBS-ATR dùng nhầm ATR của pending khác sau khi khớp → lưu `g_ubsaPendAtr` theo từng side slot và lấy đúng slot đã khớp khi firstSeen; (d) pivot UBS-ATR quét cả nến đang hình thành + sai luật bằng nhau → đổi vòng kiểm tra newer `k=1..b-1` (bỏ shift 0); (e) P5Daily offset DST theo bar (không theo server-day), yêu cầu ≥56k nến M5 (~200 ngày UTC valid) mới ready (tránh khoá lịch sử dở dang; tester Vantage giới hạn ~60k bars nên ngưỡng 80k ban đầu làm trễ tín hiệu), UBS median fallback ratio=1 khi <20 ATR; (f) IB set `placed` sau khi OR hợp lệ, dọn lệnh/vị thế IB cũ khi restart; (g) magic mới 26–32 nằm ngoài vùng Core 0–20 nên không bị `BL_CoreTickProtect` đụng nhầm. **Chưa sửa được tận gốc:** risk cap không reserve pending (có thể vượt cap đáng kể khi nhiều pending cùng khớp; cần central coordinator nếu muốn atomic) và test cross-check sau khi đổi magic/luật pivot cần chạy lại (ghi nhận bên dưới).

### 3.3 Build & preset
- Build: **0 errors, 0 warnings** (`python ea/QuantumNeon/build.py`, `Quantum Neon v1.18.mq5`, `Quantum Neon v1.18.ex5`).
- Preset mới (UTF-16LE, 18 inputs, copyable vào `MQL5/Profiles/Tester`):
  - `QuantumNeon_P5_XAU_Basket_Risk.set` (enum 21, risk unit **0.33%**, cap 3.0, spread 300, news off, overlap true).
  - `QuantumNeon_P5_USTEC_IB_Risk.set` (enum 17, risk **0.33%** — engine tự ×0.73; spread 800).
  - `QuantumNeon_P5_BTC_Shock_Risk.set` (enum 18, risk **0.33%** — engine tự ×0.95; spread **10000**).
  - `QuantumNeon_P5_{XAU_Basket,USTEC_IB,BTC_Shock}_Prop.set` (risk **0.22%**, `InpDailyLossPct=2.0`, `InpMaxDrawdownPct=4.0`).
  - `QuantumNeon_P5_XAU_Basket_Fixed.set` (fixed 0.01 lot cho test); `QuantumNeon_P5_XAU_IB_Risk.set`, `QuantumNeon_P5_NR4_Risk.set`, `QuantumNeon_P5_UBS_ATR_Risk.set` (engine lẻ).
- **Phân bổ vốn**:
  - Công thức risk mỗi lệnh = `InpRiskPercent × weight` (weight: IB XAU 0.90, IB USTEC 0.73, Shock 0.95, Flow 1.49, NR4 1.46, UBS 0.72); `InpPortfolioRiskCap=3.0` giới hạn tổng open-risk 3 đơn vị R.
  - **$10k**: KHÔNG khuyến nghị chạy XAU basket theo thiết kế: **min lot 0.01** trên XAU làm risk thực của NR4/Flow/IB/UBS cao hơn 0.33%×weight rất nhiều (NR4 SL ~$140/oz → 0.01 lot đã risk $140 ≈ 1.4% tài khoản $10k, gấp ~3× mức 0.48% thiết kế). Cross-check MT5 6 tháng 2026 trên $10k cho kết quả âm (xem §3.4); cùng 201 lệnh trên $100k lại dương nhờ sizing đúng → **sàn khuyến nghị ≥$30k** cho XAU basket (tại $30k NR4 0.01 lot ≈ đúng 0.48%; broker lot 0.001/cent cũng xử lý được). Với $10k chỉ nên chạy IB/Shock/UBS riêng hoặc giảm còn 1–2 chart và chấp nhận risk thực cao hơn.
  - **$1k**: không khả thi để chạy đủ 6 thành phần với min lot 0.01 (riêng NR4/Flow 0.01 lot đã risk ~7–14%/lệnh). Khuyến nghị: chỉ dùng cent/micro account có lot siêu nhỏ, hoặc chỉ chạy USTEC/BTC/IB với fixed 0.01 sau khi kiểm tra tick value, hoặc bỏ qua danh mục này ở $1k. Không khuyến nghị nhồi NR4/Flow/XAU basket lên $1k.
  - **Prop Firm**: dùng preset `_Prop` (0.22% unit → max per-trade 1.49×0.22=0.33%), `InpDailyLossPct=2.0`, `InpMaxDrawdownPct=4.0` (chỉnh theo rule quỹ), cap 3.0R = 0.66% open risk; hedging account bắt buộc (multi-position/multi-group); kiểm tra spread broker và tránh chạy khi tin lớn nếu quỹ yêu cầu (research tắt news filter để parity; có thể bật `InpNewsFilter=true` để thận trọng hơn nhưng sẽ giảm tần suất).
  - Lưu ý cap đồng bộ: EA kiểm tra tổng open-risk của các vị thế đã mở ở mọi chart trước khi đặt lệnh mới (dùng weight tĩnh theo magic); pending order chưa được reserve, nên nhiều pending có thể khớp cùng lúc và vượt cap đáng kể; đây là xấp xỉ production, không phải bộ điều phối atomic. Đây là xấp xỉ production của synchronous cap; nghiên cứu đã mô phỏng cap chính xác theo fill time.

### 3.4 Đối chiếu MT5 Strategy Tester CLI (real ticks, Vantage)
(Nguồn: `results/mt5_crosscheck*.txt`, report htm trong `results/qn_p5_*_report.htm`; chi tiết điền sau khi chạy xong — xem cập nhật cuối file.)

- IB XAUUSD+ (2026.06.01–12.21, Model=4 real ticks, 99.4M ticks, risk 0.33% unit): 78 lệnh (66 short/12 long), kết quả report PF 1.13, Net +$103.99, EquDD 2.82%; log đặt đúng 17:30 server mùa hè (= OR end 14:30 UTC), profile XAU. Python/Exness cùng kỳ 80 lệnh, netR −3.0R → khác chiều lợi nhuận nhỏ do feed Vantage vs Exness (và min-lot); số lệnh/giờ khớp.
- NR4 XAUUSD+ (2026.01.06–12.21): standalone cap-off 34 lệnh long, PF **0.73**, Net **−$562.48**, EqDD **14.38%**; với cap 3R: 33 lệnh, PF 0.80, Net −$399.12, EqDD 12.92%. Python/Exness cùng năm 40 lệnh, PF 1.03, net +0.35R → cùng sắc thái yếu nhưng Vantage/feed + min-lot 0.01 (risk thực ~1.4% thay vì 0.48%, gấp ~3×) làm EA âm sâu; **đây là cảnh báo đỏ cho NR4 live** (cần demo/feed validation).
- UBS-ATR XAUUSD+ (2026.06.01–12.21): 116 lệnh (72 short/44 long), PF **2.27**, Net **+$353.06**, EquDD **1.19%**, WR 90.5% (trailing chốt lãi nhỏ, min-lot cộng feed Vantage). Python/Exness cùng kỳ: 123 lệnh, netR +22.32, PF 3.78, cùng chiều dương; số lệnh/khung giờ khớp.
- **BTC Shock** BTCUSD (2026.10.01–12.21, real ticks Vantage): cap-off 41 lệnh, PF **1.04**, Net **+$13.36**, EqDD 1.87%; Python/Exness cùng kỳ 81 lệnh, netR +0.9R, PF1.04 → cùng sắc thái (dương mỏng); số lệnh khác do nguồn tick-volume Vantage khác Exness.
- **XAU Basket** XAUUSD+ (2026.06.01–12.21): $10k deposit → 201 lệnh, PF **0.84**, Net **−$349.53**, EqDD 8.06%; $100k deposit đúng sizing → cùng 201 lệnh, PF **1.07**, Net **+$1,188.65**, EqDD **4.39%**. Nguyên nhân âm ở $10k là **min-lot 0.01** khuếch đại risk NR4 lên ~3× (6 lệnh NR4 Jun/Aug 2026 đều thua, tổng khoảng −$700 (các lệnh −$26; −$152; −$141; −$89; −$153; −$146)), không phải lỗi logic; Python XAU-only static-weight cùng kỳ +10.6R (4 lệnh NR4), full 3-chart Python +17.5R. Chênh lệch EA vs Python còn do feed Vantage vs Exness và risk-cap không reserve pending/không chạy đồng thời USTEC/BTC. Kết luận: EA chạy đúng cấu trúc; **chỉ dùng XAU basket từ $30k+** hoặc broker lot nhỏ hơn; cross-check $10k âm là cảnh báo vận hành thực tế, đã công bố.

### 3.5 Quyết định tích hợp
- Đạt gate nghiên cứu trên đơn vị R (Annual +54.1R, Calmar 3.02, DD 17.9R, 6/6 năm dương, stress 1.5×/2× dương, bootstrap/outlier/plateau/IS-VAL-OOS đạt) → **tích hợp thành v1.18 mở rộng** (giữ version 1.18 theo yêu cầu "v1.18 hoặc v1.19"; code engine/preset mới đã thêm, build 0/0). Không đổi hành vi mặc định (default vẫn H1 Pivot Scalper); các chiến lược mới là opt-in qua enum 17–21 và preset P5. **Điều kiện vận hành bắt buộc:** dùng XAU basket với tài khoản ≥$30k (hoặc lot 0.001) để risk không bị min-lot khuếch đại; cross-check $10k trên Vantage 6 tháng 2026 âm nhưng $100k dương — đã nêu rõ trong docs/preset guide.
- Ghi rõ giới hạn production: auto-GMT trong tester dùng fallback Vantage (+2/+3); USTEC không có trong data tester của terminal hiện tại nên chưa cross-check MT5 cho USTEC; cap open-risk kiểm tra lúc đặt lệnh, không reserve pending (có thể vượt cap khi nhiều pending khớp cùng lúc); min-lot ảnh hưởng tài khoản nhỏ; **NR4 standalone cross-check trên Vantage 2026 âm (PF0.73) dù research Exness dương mỏng** → khuyến nghị chỉ chạy NR4/basket sau demo/feed validation, không coi cross-check Vantage là xác nhận; chiến lược mới chưa có forward test ngoài 2026-12-27.

---

## 4. Charts đã tự kiểm tra trực quan
- `charts/portfolio_equity.png`: equity 3 đường base/1.5×/2× tăng đều, stress2 vẫn kết thúc +~200R; không có gãy regime.
- `charts/drawdown.png`: DD sâu nhất base ~−17.9R, stress1.5× ~−19.8R, stress2× ~−21.7R (đo trên closed-trade equity; intra-trade DD có thể sâu hơn do 3R open risk); các nhịp DD lớn nhất quanh 2024–25 và 2026H2.
- `charts/monthly_heatmap_R.png`: 2021–2026 phần lớn xanh; tháng xấu nhất −11R (2026 Sep), vài tháng −5/−4/−3; không có chuỗi đỏ kéo dài; 2026 Jan +20, 2025 Oct +22.
- `charts/correlation_matrix.png`: |ρ|≤0.04 giữa 6 thành phần; không có cụm tương quan trùng lặp.
- `charts/component_contribution.png`: cả 6 thành phần dương ở cả 3 mức chi phí; UBS-ATR và NR4 đóng góp nhiều nhất, BTC Shock co mạnh nhất dưới stress2 nhưng vẫn dương.
- `charts/ubs_atr_stress.png`: equity UBS-ATR dốc lên đều 2021–2026 ở cả 3 mức; stress2 dao động mạnh 2023–24 nhưng vẫn dương.
- `charts/worst_dd_anatomy.png`: DD xấu nhất portfolio base **−17.94R, 2024-09-30 → 2024-11-07** (72 lệnh), do XAU IB −7.47R + UBS-ATR −7.16R + BTC Shock −2.80R + NR4 −1.29R, Flow +0.52R và USTEC IB +0.25R đỡ; chart chứng minh DD không đến từ một lệnh đơn lẻ hay một chiến lược duy nhất (hai nguồn lớn nhất gần bằng nhau).
- `charts/yearly_breakdown.png`: stacked bar theo năm × thành phần; 2021–2026 dương; 2024 mỏng nhất (+32R) do XAU IB âm nhẹ và UBS/NR4 nhỏ; 2025 mạnh nhất (+91R) nhờ NR4/UBS/Flow.

---

## 5. Files
- Scripts: `phase5/scripts/`: `p5lib.py` (robust metrics + synchronous portfolio + causal weights), `p5_ubs_atr.py` (ATR-UBS tick-exact + gates + diagnostics), `p5_ubs_gates.py`, `p5_ubs_gate_ext.py`, `p5_ubs_stress_more.py`, `p5_beaver_titan_hoggy.py`, `p5_refine_ib.py`, `p5_refine_shock.py`, `p5_portfolio.py`, `p5_final.py`, `p5_charts.py`, `p5_mt5_crosscheck.py`.
- Results tiêu biểu: `ubs_atr_validate_baseline.txt`, `ubs_atr_ext_*.txt`, `ubs_atr_gates.txt`, `ubs_atr_gate_ext.txt`, `ubs_atr_stress_more.txt`, `beaver_titan_hoggy.txt`, `refine_ib_ustec_USTEC.txt`, `refine_btc_shock.txt`, `refine_ib_others_*.txt`, `nr4_extra_symbols.txt`, `portfolio_sync.txt`, `final_portfolio.txt`, `mt5_crosscheck*.txt`, `qn_p5_*_report.htm`.
- Data pickle: `data/phase5/ubs_atr_*.pkl`, `portfolio_components.pkl`, `portfolio_sync.pkl`, `final_portfolio.pkl`, `titan_hoggy_trades.pkl`.
- EA: `ea/QuantumNeon/IbBreakoutEngine.mqh`, `ShockContEngine.mqh`, `Nr4DailyEngine.mqh`, `UbsAtrEngine.mqh`, `P5Daily.mqh`; sửa `StratUtil.mqh`, `TrendEngine.mqh`, `IronEngine.mqh`, `DemarkEngine.mqh`, `MakerEngine.mqh`, `MeanRevEngine.mqh`, `OrbEngine.mqh`, `PivotEngine.mqh`, `FlowDailyEngine.mqh`, `Quantum Neon v1.18.mq5`; presets mới `presets/QuantumNeon_P5_*.set`.

## 6. Hạn chế & điều chưa kiểm chứng
- Replica UBS/Titan/Hoggy có các đơn giản hóa đã nêu (Titan không D1 breakout/news/session/spread; Hoggy queue/overlap per-event xấp xỉ; UBS ATR dùng ATR/D1 từ M5 UTC; offset scale chọn theo tỷ lệ 2026 nhưng đã kiểm tra plateau local 12/16).
- Portfolio DD tính trên closed equity (realized R); chưa mô phỏng mark-to-market intra-trade đồng thời; với cap 3R, worst intra-trade có thể xấu hơn DD báo cáo. Chưa mô phỏng margin call/leverage trên tài khoản nhỏ; chưa forward test sau 2026-12-27.
- Cap open-risk trong EA xấp xỉ do không reserve pending và dùng weight tĩnh thay vì causal inv-vol theo tháng; chưa xử lý tranh chấp đồng thời giữa nhiều terminal/chart cùng lúc ở mức atomic.
- USTEC/US100/NAS chưa có dữ liệu trong MT5 terminal Vantage hiện tại để cross-check tester; chỉ kiểm tra tick-exact Python/Exness. IB profile index chỉ được kích hoạt qua alias canonical; tên symbol lạ sẽ rơi về profile XAU — cần kiểm tra log `profile=...` trước khi chạy live.
- Auto-GMT live dựa trên TimeGMT/TimeTradeServer (cần PC clock/timezone đúng); trong tester luôn fallback UTC+2/+3 Vantage (không auto Exness tester). Exness live GMT+0 đã thiết kế nhưng chưa chạy tester/live thực tế trong phiên này.
- Stress 2×: UBS-ATR standalone vẫn âm nhẹ 2023–24 (dù tổng dương +109.6R PF1.40), USTEC IB +14.8R PF1.03, BTC +6.8R PF1.03; portfolio stress2 dương cả 6 năm nhưng mỏng ở 2024 (+7R). Nếu broker có spread/slip tệ hơn giả định 2×, kỳ vọng sẽ giảm mạnh.
- Min-lot floor trên XAU (0.01 lot) làm risk thực lớn hơn risk% ở tài khoản nhỏ; con số MT5 NR4 (DD 11.2%) phản ánh điều này — không phải lỗi logic mà là ràng buộc broker.
