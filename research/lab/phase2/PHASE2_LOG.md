# PHASE 2 LOG — Phá băng Alpha: Nghiên cứu phi truyền thống trên real ticks 2021–2026

Mục tiêu: tái sử dụng toàn bộ dữ liệu + tick simulator Phase 1 để tìm quy luật mới ngoài khuôn khổ indicator retail, kiểm định bằng **Rolling WFO (6 tháng cuốn chiếu 2023H1→2026H2) + 6 bài sắt thép**, và chỉ tích hợp nếu vượt trội rõ rệt so với NY-ORE. Kết quả cuối: **không có chiến lược mới nào vượt qua toàn bộ kiểm định** → báo cáo trung thực **Alpha Frontier Map**; mã nguồn Quantum Neon v1.18 giữ nguyên (không thêm strategy mới).

## 0. Dữ liệu & công cụ bổ sung
- Giữ nguyên XAUUSD Exness real ticks 286.4M (2021-01→2026-12) + simulator tick-exact `scripts/simlib.py` (nay hỗ trợ thêm market/stop/limit, BE/trail M5-close & tick-level, trail-lock 50%, **exit-flag theo nến M5** cho adverse-flow exit).
- Tải thêm **real ticks Exness cho 4 tài sản chéo** 2021–2026 (287/288 file tháng, 2.27 GB): `XAGUSD`, `EURUSD`, `USDJPY`, `DXY` → `data/ticks_ext/`, bars M1/M5 `data/bars_ext/` (`phase2/scripts/download_ext.py`, `ingest_ext.py`).
- **Microstructure features** (Hướng 1): `phase2/scripts/micro_features.py` quét toàn bộ 286M tick, xuất 423,036 dòng M5 × 34 đặc trưng tick-level (`data/phase2/micro_XAUUSD_M5.parquet`): tick count, tick-rule imbalance, magnitude-weighted imbalance, OFI proxy (Δbid−Δask), quote imbalance, spread mean/max/min, realized volatility, skew/kurt của tick returns, max up/down run, nửa đầu/cuối nến (tick acceleration & displacement shift), burst ticks/giây, path length, hiệu suất (efficiency), thời điểm high/low trong nến, max gap tick.
- **Ma trận đặc trưng 72 cột** (`phase2/scripts/features.py` → `data/phase2/features_XAU_M5.npz`) = Microstructure (27) + Price-action/fractal/volatility/moments (26: returns 5–240m /ATR15, VWAP z, day position, PDH/PDL distance, efficiency 12/48, variance ratio 5/12, skew/kurt 24/96, entropy, tickvol_z, hour/session, H1/H4/D1 trend, RSI M15…) + Cross-asset (19: XAG/EUR/JPY/DXY returns 15/60/240m, z-scores, gold-silver ratio z, xau-xag relative strength, USD shock).
- **Preprocessing causal**: mọi rolling (std/median/variance/z) dùng dữ liệu quá khứ (`shift(1)` nơi cần); timestamp mapping HTF dùng thời điểm đóng nến M5. Một lỗi lookahead phát hiện và sửa trong `regime_router.py` (feature được tra tại nến sau entry thay vì nến tín hiệu) — đã sửa và chạy lại; các số trong log này là sau khi sửa.

## 1. Vòng 1 — Data-driven Discovery (IC screening, tail analysis, cross-asset, info bars)

### Hướng 1 — Tick microstructure: có tín hiệu thống kê thật nhưng biên độ < chi phí
Kết quả `screen.py` (Rank IC theo năm, `results/feature_ic.txt`, chart `charts/ic_stability_120m.png`) — các đặc trưng ổn định 6/6 năm tại horizon 30m:
| Feature | mean IC | t-like | 2021..2026 | Diễn giải |
|---|---|---|---|---|
| `xau_xag_zdiv` | +0.0112 | +7.09 | +0.010/+0.018/+0.010/+0.013/+0.006/+0.010 | Bạc mạnh hơn vàng ngắn hạn → vàng đuổi theo |
| `rsi15` | −0.0164 | −6.42 | −0.027/−0.015/−0.020/−0.016/−0.014/−0.006 | Mean-reversion ngắn hạn |
| `ret_12` (60m) | −0.0221 | −6.05 | −0.040/−0.024/−0.022/−0.015/−0.020/−0.011 | Mean-reversion sau nhịp đẩy |
| `ret_6` | −0.0219 | −5.04 | −0.044/−0.023/−0.021/−0.014/−0.016/−0.013 | nt |
| `m_tick_imb` (micro!) | −0.0094 | −5.01 | −0.016/−0.014/−0.009/−0.008/−0.006/−0.003 | Tick imbalance dương → giá giảm tiếp 30m (**absorption**) |
| `m_eff_x_tickimb` | −0.0110 | −4.87 | −0.019/−0.017/−0.012/−0.009/−0.005/−0.004 | Hiệu suất thấp + imbalance mạnh → đảo chiều |
| `m_w_imb` | −0.0140 | −4.49 | −0.027/−0.019/−0.015/−0.011/−0.004/−0.007 | Imbalance có trọng số biên độ → đảo chiều |
| `m_quote_imb` | −0.0144 | −4.41 | −0.029/−0.019/−0.015/−0.014/−0.005/−0.006 | Quote asymmetry → đảo chiều |
| `m_t_high` / `m_t_low` | −0.0112 / +0.0108 | −4.4 / +4.2 | cùng dấu 6/6 | Đỉnh/đáy nến xuất hiện sớm/muộn |
| `xag_lead_6` | +0.0208 | +5.19 | +0.039/+0.027/+0.016/+0.016/+0.009/+0.016 | Cross-asset lead |
| `vwap_dist_atr`, `z_vwap`, `ema200_dist` | −0.012…−0.014 | −3.4…−4.7 | cùng dấu 6/6 | Stretched → revert 30m |
| `m_spread_z` (60m) | +0.0066 | +4.96 | +0.007/+0.008/+0.013/+0.003/+0.003/+0.006 | Spread giãn → forward dương nhẹ 60m |
| `h1_trend` | +0.0096 | +3.17 | 5/6 | Trend filter nhẹ |

- **Nhưng magnitude quá nhỏ:** decile D10−D1 spread chỉ ~0.06–0.12 USD/30m (0.02–0.03 ATR15) so với chi phí round-trip thực ~0.22–0.30 USD (spread + slip + comm). Không thể trade trực tiếp.
- **Tail analysis** (`tails.py`, `results/tails.txt`) tìm các đuôi có edge lớn hơn:
  - `tickvol_z < q05` (nến ít tick bất thường) → LONG: +0.59 USD/30m, hit 54.9%, +0.80/60m, dương cả 6 năm → **bẫy chi phí**: sự kiện tập trung 85% ở 20–23h UTC (thanh khoản mỏng, spread/slippage thật cao; tick-exact chỉ đạt +0.16 USD gross → âm sau cost).
  - `XAGUSD 15m z > 2.0–2.5` → LONG vàng: +0.36 USD/30m, hit 54.4%, dương cả 6 năm; hiệu ứng tập trung mạnh ở 2025–26.
  - `ret12_lo` (vàng giảm mạnh 60m) → LONG +0.40/30m, hit 54.1%, nhưng 2023–24 âm nhẹ (edge chủ yếu 2025–26).
  - `spread_z` cao → LONG +0.25/30m (spread rộng lúc vào = chi phí cao hơn).
  - Absorption composite (upbar + imbalance cao + efficiency thấp) không ổn định giữa các năm.

### Hướng 2 — Information-driven bars (López de Prado)
`info_bars.py` dựng lại toàn bộ 286M tick thành 6 loại bar (`results/info_bars.txt`, chart `charts/info_bars_stats.png`):
| Bar type | n | Excess kurtosis | sign autocorr lag-1 | momentum mean/bar (USD) | Momentum hit% |
|---|---|---|---|---|---|
| Time M5 (baseline) | 423,035 | **130.6** | −0.017 | +0.002 | 49.1% |
| Tick 500 ticks | 572,791 | 26.4 | −0.009 | −0.001 | 49.5% |
| Tick 2000 ticks | 143,173 | 13.2 | −0.007 | +0.013 | 49.6% |
| TIB ±60 | 276,204 | 12.0 | −0.003 | +0.036 | 49.8% |
| TIB ±200 | 62,054 | 10.3 | −0.013 | −0.003 | 49.3% |
| Range 0.3×ATR_D1 | 151,663 | 64.1 | **+0.140** | +0.048 | **57.0%** |
| Range 0.6×ATR_D1 | 57,653 | 93.6 | +0.089 | +0.080 | 54.4% |
- Information bars **chuẩn hóa đuôi phân phối rất mạnh** (kurtosis 130 → 10–26) đúng lý thuyết; TIB/range bars làm lộ **serial autocorrelation dương** (đặc biệt range bars sign-ac 0.14, momentum hit 54–57%).
- Tuy nhiên kỳ vọng gross/bar chỉ 0.04–0.08 USD, **nhỏ hơn chi phí ~$0.30/lệnh**; range-bar có median duration rất ngắn (3.8s) và kurtosis vẫn cao → tín hiệu là micro-momentum trong vài giây–vài chục giây, không khả thi sau spread/slippage retail. Muốn khai thác phải có execution HFT/zero-fee; ghi nhận là hướng nghiên cứu tương lai, không tích hợp.

### Hướng 3 — Cross-asset lead-lag & relative value
`leadlag.py` (`results/leadlag.txt`, chart `charts/cross_asset_leadlag.png`) trên M5 2021–2026:
- **Tương quan đồng thời (lag 0):** XAU–XAG mạnh (~0.7–0.8), XAU–DXY ≈ −0.37, XAU–USDJPY ≈ −0.29, XAU–EURUSD ≈ +0.34 — đúng quan hệ macro.
- **Tương quan chéo lag ±5…±40 phút:** gần như 0 (|corr| < 0.01–0.02 mọi lag hai phía cho cả 4 tài sản) → **không có lead-lag tuyến tính khai thác được** ở khung M5; thông tin macro được hấp thụ đồng thời.
- **Conditional on silver shock:** phi tuyến yếu — silver 15m z > +2 → gold fwd 30m +0.145 USD (hit 50.4%, tương ứng ~52–54% theo tail chi tiết hơn); DXY z < −2 → +0.156 USD (hit 50%). Biên độ ~ nửa chi phí.
- **Relative value ratio z** (log XAU/XAG z>2 → short gold, <-2 → long gold): fwd 30m ±0.2 USD lệch nhau, hit 48–51%, không ổn định giữa các năm (phụ thuộc regime 2025–26).
- **Kết luận Hướng 3:** có thông tin chéo (đặc biệt bạc dẫn vàng ngắn hạn) và IC ổn định 6/6 năm, nhưng sau chi phí tick-exact không dương đều; chỉ là filter/bổ trợ tiềm năng, không đủ thành chiến lược độc lập.

### Hướng 4a — Systematic Feature Mining qua Rolling WFO + Decision Tree siêu nông
`wfo_tree.py` (`results/wfo_tree.txt`): 8 fold test 6 tháng (2023H1→2026H2), train 24 tháng trước đó; DecisionTreeRegressor max_depth 2/3, min_samples_leaf 3000, target fwd/ATR15.
- **IC OOS stitched** (120m, depth3): +0.017; (120m, depth2): +0.024; 60m: +0.015 — dương nhỏ, khớp với IC screening.
- **Tín hiệu top/bottom decile sau chi phí đều âm hoặc ~0** (`gross(per trade)` −0.33…+0.29 USD, net sau cost −0.2…−0.6 USD/lệnh; stitched pred>=0.5 chỉ n=126–3090 lệnh, mean +0.8–0.96 USD nhưng hit 53%, phân bố không ổn định).
- Các split lặp lại: `m_spread_rel` (spread/ATR — chế độ thanh khoản/biến động), `tickvol_z`, `ema200_dist`, `skew_24`, `day_range_pos`, `vr_12`, `xag_z`/`xau_xag_ratio_z`, `USDJPY_ret_48`, `DXY_ret_48`. Tree không tạo ra edge đủ lớn sau chi phí.

## 2. Vòng 2 — Tick-exact verification, chẩn đoán & sửa lỗi
`signal_eval.py` (`results/signal_eval.log`) đánh giá tick-exact các phát hiện:
| Ứng viên (tick-exact) | n | WR | PF | expR | netR | Ghi chú |
|---|---|---|---|---|---|---|
| QuietBarLong tv<-0.8 h60 | 6,827 | 47.1% | 0.59* | −0.059 | −399.5 | gross gần 0 (+0.03 USD), cost giết; tập trung giờ 20–23h mỏng |
| SilverLead xz>2.5 h60 | 2,854 | 46.8% | 0.99 | −0.004 | −10.9 | dương 2025+2026, âm 2021–23; cost ~0.30 vs edge ~0.25 |
| SilverLead short xz<-2.5 | 3,040 | 43.0% | 0.92 | −0.029 | −88.0 | loại |
| RSI>75 short fade (payoff variants) | 457–1,250 | 40–62% | 0.74–0.89 | âm | âm | time-decay (30/60/240m) & TP/SL đều âm |
| Phase 1 VWAP limit pullback (noBE, tick) | 2,552 | 52.3% | 0.91 | −0.040 | −~100 | WR cao nhưng avgL −0.95R |
| **NY-ORE (baseline Phase 1)** | 645 | 61.9% | 1.14 | +0.030 | +19.3 | vẫn là tốt nhất |

- **Nguyên nhân gốc phát hiện ở Vòng 1–2:** (1) M5-path approximation cho limit/stop bị optimistic do lookahead trong nến entry → loại khỏi mọi quyết định; (2) các edge microstructure/IC tuy thật về thống kê nhưng 1–2 bậc nhỏ hơn chi phí; (3) tín hiệu cross-asset/high-WR có phụ thuộc regime, không đủ bền 2021–2024.
- **Lỗi code đã sửa (ghi nhận trung thực):** helper `events_from_mask` thừa dấu SL/TP cho short (đã sửa, kết quả short RSI/SilverLead được tính lại — vẫn âm); `simlib` lỗi segfault do exit-flag bị argsort theo event-order (đã sửa: giữ raw flag ngoài event order + guard j>=2); `regime_router` lookahead khi tra feature tại nến sau entry (đã sửa, số liệu trong log là sau sửa).

## 3. Vòng 3 — Payoff engineering, Regime router & Rolling WFO Stitched OOS
### Payoff engineering (Hướng 4b) — `payoff_eng.py`
- **Adverse tick-flow exit** (exit-flag theo M5-bar-close: `m_w_imb`/`m_tick_imb` ngược chiều vượt ngưỡng) trên NY-ORE: cải thiện nhẹ — `m_w_imb±0.2` đưa PF 1.14→**1.20**, netR +19.3→**+25.3R**, expR +0.030→+0.039 (2021 +3.4, 2022 +5.9, 2023 +10.1, 2024 +0.7, 2025 +5.4, 2026 −0.1), maxCL 6→7. Không thay đổi bản chất outlier/recent (xem Phase1 tests) → **chưa đủ để nâng cấp engine**; ghi nhận là hướng tinh chỉnh tiềm năng.
- Trên SilverLead: flowexit −10.9→−8.5R (không cứu được). Trên RSI fade short: không cải thiện (PF 0.74). Time-decay (30/60/240m) làm tăng tần suất nhưng PF giảm.
- Kết luận: cơ chế cắt sớm theo dòng tick không thể biến các tín hiệu WR cao nhưng negative-skew thành dương nếu bản thân phân phối forward không có bias > cost.

### Regime detector & router (Hướng 5) — `regime_router.py`
- Regime proxy causal: `eff_48` (Kaufman efficiency 4h), `vr_12` (variance ratio), `atr_ratio_15_h1`, trend H4/H1.
- **NY-ORE theo regime:** PF ổn định ở mọi tercile eff48/atr_ratio (1.07–1.21); vr12 thấp (<0.63) PF 1.20, giữa 0.89, cao (>1.4) PF 1.42. Lọc NY-ORE không cải thiện rõ (eff48<=q70 PF 1.22 nhưng netR 20.7 vs 19.3, n giảm 1/3).
- **SilverLead theo regime:** chỉ dương ở vr12 cao (bin2 PF 1.10, netR +25.6) và eff48 thấp; các regime khác âm.
- **Ensemble NY-ORE + SilverLead(vr12>1):** n=1421, WR 55.0%, PF 1.10, netR +34.8R, tpd 0.65; tick-exact event-level mask (cooldown khác) n=1669, chỉ +~22R. **Không rõ ràng vượt trội NY-ORE** (PF thấp hơn, drawdown 2023–24 sâu hơn — xem `charts/stitched_wfo_equity.png`).

### Rolling WFO Stitched OOS (2023H1→2026H2, 8 fold 6 tháng, rules cố định không refit) — `phase2_wfo.py`
| Strategy | Stitched n | WR | PF | expR | netR | maxCL | tpd |
|---|---|---|---|---|---|---|---|
| NY-ORE | 472 | 63.3% | **1.11** | +0.025 | +11.6R | 5 | 0.32 |
| NY-ORE + SilverLead(xz>2.5 & vr12>1, event-level) | 1185 | 54.1% | **1.06** | +0.017 | +19.6R | 7 | 0.81 |
- NY-ORE 8 folds: PF 1.42, 1.33, 1.02, 1.04, 0.76, 1.67, 1.20, 0.80 (5/8 folds dương; fold xấu nhất 2025H1 0.76, 2026H2 0.80).
- Ensemble phủ tần suất đạt 0.81 lệnh/ngày nhưng pha loãng chất lượng (PF 1.06) và drawdown sâu (~14% từ 2023H2→2024H2); **không đạt** các ngưỡng Phase 1/2.

## 4. Alpha Frontier Map — Bản đồ giới hạn lợi thế (kết luận trung thực)
Chart: `phase2/charts/alpha_frontier_map.png` (đã tự đọc: trục X trades/ngày, trục Y PF net real-tick cost, kích thước bong bóng ∝ WR).
| Vùng | Đại diện | Trades/ngày | WR | PF | Nhận xét |
|---|---|---|---|---|---|
| High-frequency microstructure/IC | QuietBarLong, feature-decile trees | 3–5+ | 42–54% | 0.6–1.0 | Edge < cost; cần execution/ fee institutional |
| Mean-reversion / high-WR small TP | VWAP limit, RSI fade, micro absorption | 0.5–3 | 60–74% | 0.74–0.91 | WR cao nhưng negative skew + cost → âm |
| Cross-asset lead / value | SilverLead, ratio z | 1.3 | 47% | 0.99 | Edge thật (IC 6/6 năm) nhưng ~= cost, regime-dependent |
| Breakout + trail (efficient mean ~0.03–0.08R) | NY-ORE (+flowexit), ensemble | 0.3–0.8 | 54–63% | 1.06–1.20 | Vùng khả thi duy nhất sau cost; đánh đổi tần suất ↔ PF |
| Hard targets đề bài | — | ≥0.8 | 60–75% | ≥1.45/1.30 OOS | **Không điểm nào trong dữ liệu 2021–2026 chạm đồng thời** |
- Kết luận định lượng về **biên Pareto**: trên XAUUSD Exness ticks 2021–2026 với spread thực 0.11–0.25 USD + slippage/commission mô phỏng bảo thủ, lợi thế net khả dụng lớn nhất (~0.03–0.08R/lệnh) nằm ở breakout có trailing; tăng tần suất bằng mọi tín hiệu thêm vào đều kéo PF về ≤1.1 và làm DD xấu đi. Muốn PF ≥1.3–1.45 ở tần suất ≥0.8–2.5/ngày cần: chi phí thấp hơn nữa (raw spread 0 + zero commission + co-location/limit-only) hoặc nguồn dữ liệu order-book/volume thật (Không có trong tick bid/ask của Exness) hoặc đa tài sản/multi-strategy với các edge độc lập (một vài tín hiệu cross-asset đã lộ nhưng còn nhỏ).
- Khuyến nghị trade-off: (a) nếu ưu tiên chất lượng/DD thấp: giữ **NY-ORE** (như v1.18, tùy chọn) hoặc thêm bộ lọc adverse flow `m_w_imb` (cần kiểm định thêm trước khi nâng cấp engine); (b) nếu ưu tiên tần suất: chấp nhận PF ~1.06–1.10 với ensemble NY-ORE + SilverLead(vr12>1) — không khuyến nghị đưa vào production.

## 5. Đầu ra & vị trí file
- Scripts: `phase2/scripts/{download_ext, ingest_ext, micro_features, info_bars, features, screen, leadlag, tails, wfo_tree, signal_eval, payoff_eng, regime_router, phase2_wfo}.py`.
- Results: `phase2/results/{feature_ic,wfo_tree,leadlag,tails,info_bars,signal_eval.log,payoff.log,regime_router,phase2_wfo}.txt`.
- Charts: `phase2/charts/{alpha_frontier_map, stitched_wfo_equity, cross_asset_leadlag, ic_stability_120m, info_bars_stats, regime_stitched_equity, NYORE_monthly, NYORE_Ensemble_monthly}.png`.
- Không có thay đổi MQL5/build/preset trong Phase 2 vì không có chiến lược mới đủ điều kiện tích hợp; `ea/QuantumNeon/Quantum Neon v1.18.*` giữ nguyên bản đã build & kiểm chứng ở Phase 1. `simlib.py` được mở rộng (exit-flag M5, bug fixes) phục vụ nghiên cứu.
