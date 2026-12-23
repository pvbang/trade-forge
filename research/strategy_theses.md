# Strategy Theses — XAUUSD (2026-12-23)

Nguồn: tổng hợp `research/knowledge_matrix.md` (55 file KB) + `research/ea_audit.md` + khảo sát vi cấu trúc XAUUSD 2019–2026 (`research/data/` dump từ MT5, model=1) + mô phỏng offline trên Dev `2026.01.06→2026.08.31` (`tools/research_sim.py`, `research_grid*.py`).
Quy ước: giờ **UTC** (server Vantage = UTC+2 mùa đông / UTC+3 EU DST; `InpTzMode=2` auto).

## 0. Đặc điểm thị trường quan sát được (2026, XAUUSD+)
- 2026 là năm biến động mạnh: đỉnh ~$5599 (Q1), đáy ~$3427, đóng năm -16% (Jan +12.9%, Feb +9.8%, Mar -11.9%, Jun -11.7%, Aug +9.0%, T9–T11 âm liên tiếp). → Cần hệ thống sống được trong cả trend tăng, trend giảm và nhiễu sideway.
- Volatility nội ngày cao nhất tại server 15–18h (= 12–15 UTC mùa hè / 13–16 UTC mùa đông: London–NY overlap / US open), thấp nhất sát rollover. Spread median 10 points ($0.10) trên M15 data, 8 points trên real tick; rollover giãn ~12+.
- Swap quovernight trên vàng đáng kể (-$2 đến -$8 cho 0.02–0.05 lot, tức ~0.05–0.2R) → ưu tiên đóng lệnh trước rollover (20:00 UTC) nếu không cải thiện expectancy.
- M15 ATR(14) điển hình ~$5–$15 (500–1500 points).

## 1. Nguyên lý đồng thuận xuyên tác giả (ưu tiên thử trước)
1. Thanh khoản là mục tiêu: giá quét đỉnh/đáy swing, đỉnh/đáy phiên (Asian/London/Daily), Equal H/L trước khi đảo chiều hoặc tiếp diễn.
2. HTF xác định bias (cấu trúc/EMA), LTF tìm entry (M15 sau H1/H4).
3. Xác nhận bằng thân nến đóng cửa; không đuổi breakout; chờ hồi về vùng giá trị (EMA/FVG/OB).
4. Chỉ dùng vùng/level "first touch" chưa bị khai thác.
5. R:R tối thiểu 2R; SL ngoài cấu trúc; ưu tiên London–NY; tránh phiên Á/rollover/news.
6. Risk-first: rủi ro cố định mỗi lệnh, kill-switch DD.

## 2. Mâu thuẫn → thí nghiệm A/B
| Mâu thuẫn | A/B experiment trong Forge |
|---|---|
| Limit tại POI vs chờ nến xác nhận LTF | `InpSweepNeedReclaim` + `InpSweepConfirmDir` (xác nhận thân nến) / trend engine chỉ vào khi nến reclaim đóng cửa |
| SL sát cấu trúc vs SL ATR | `SlBufAtr` (0.1–0.75 ATR ngoài wick/swing); ORB so sánh SL opposite-side vs ATR |
| TP cố định 2R vs trail cấu trúc/ATR | RR 2.0–4.0 fixed + BE 1R; `InpTrailStartR`/`InpTrailAtrMult` (trail 2.0/2.5) |
| Trailing sớm vs giữ TP cứng | Ablation `InpBeTriggerR` (off/1.0/1.5), `InpTrailStartR` |
| Chỉ London vs cả NY overlap | `SessionStart/EndUtc` (7–12 vs 12–20 vs 7–20) |
| Wick BOS hợp lệ hay không | Sweep engine: `InpSweepMinWickRatio` 0 vs 0.35 |

## 3. Các luận điểm chiến lược (cập nhật sau khi sửa lỗi UTC trong research_sim)

> **Bài học phương pháp:** Bản mô phỏng đầu tiên chuyển server→UTC sai (dùng `datetime.timestamp()` theo giờ máy UTC+7), khiến mọi kết luận session/level lệch 7 giờ. Sau khi sửa (server = UTC+2/+3 EU DST), các "edge" ban đầu của sweep/ORB biến mất; toàn bộ thí nghiệm dưới đây dùng UTC đúng, dữ liệu M15 2022–2025 (model=1 history) + 2026 (Dev tách riêng).

### Thesis A — HTF Trend Pullback + ATR Trailing (F1) — **CHỌN (triển khai)**
- **Cơ chế edge**: trong xu hướng H1 rõ (close>EMA50>EMA100 & EMA50 dốc lên; ngược lại cho short), nhịp hồi về EMA20 trên M15 rồi đóng cửa reclaim (close>open, close>EMA20, close>prevHigh) là điểm vào theo dòng tiền tổ chức. Không chốt TP cố định — dùng trailing SL theo ATR từ +0.5R (2.0×ATR, cập nhật trên nến đóng) để "cưỡi" xu hướng lớn; đây là khác biệt quyết định so với TP cố định (PF 1.27 → 1.49 với cùng entry).
- **Bộ lọc**: phiên NY 12:00–20:00 UTC (London-only âm trong dữ liệu); ATR(14)/ATR(50) ≥ 0.8 (tránh thị trường chết); độ mạnh xu hướng |H1close − EMA50|/ATR14_H1 ≥ 0.5.
- **SL/Exit**: SL = swing 2 nến ± 0.25×ATR; trail bắt đầu khi lợi nhuận ≥ 0.5R; max 96 nến (24h); không BE (BE sớm làm giảm PF).
- **Bằng chứng offline (M15, đã tính swap buy -66.9/lot/đêm, sell +29.5, commission 0.6/lot/side, spread thực)**:
  - Base (chưa lọc): n=1164, PF 1.37, avgR +0.183, MDD 8.4% @0.5% risk; PF theo năm 2022–2026d: 1.22/1.34/1.45/1.40/1.67.
  - Có lọc ATR-ratio≥0.8 + strength≥0.5: n=930, PF 1.49, avgR +0.240, MDD 6.8%; PF 2022/23/24/25/26d = 1.40/1.40/1.49/1.40/1.96.
  - Thêm skip hour 16 UTC: PF 1.53 (không đưa vào EA để tránh overfit giờ cụ thể).
- **Bằng chứng MT5 Model=4 (real ticks, frozen build)**: Dev 2026.01.06–08.31: 143 lệnh, +15.49%, PF 1.55, eqDD 4.89%, WR 46.2%, 6/8 tháng dương; Val 09–10: 24 lệnh +2.26%, PF 1.51, DD 3.29%; OOS 11.01–12.19: 27 lệnh +9.00%, PF 2.98, DD 2.42%.

### Thesis B — Liquidity Sweep Reversal (F2) — **GIỮ TRONG CODE, KHÔNG BẬT MẶC ĐỊNH**
- Asian range sweep (close back inside, no confirm) + trail: multi-year n=804 PF 1.33 nhưng MDD 11.4%, year PF 1.47/1.12/1.21/1.15/1.59(2026d) — yếu và không đều.
- PDH/PDL sweep (close back inside, no confirm) + fixed rr2.5: n=655 PF 1.24, các năm 1.27/1.27/1.24/1.33/1.43(2026d) — khá đều nhưng tần suất thấp (~11/tháng) và 2026p 0.6.
- Có xác nhận thân nến (confirm): PF 0.84–1.18 → xác nhận sớm làm hỏng edge của sweep.
- Kết luận: không ghép vào candidate vì không cải thiện rõ Calmar/ổn định.

### Thesis C — London Opening Range Breakout (F3) — **LOẠI**
- UTC đúng: OR 15–60', rr1–3, mọi buffer/session đều PF 0.86–1.00 (n=204). Xác nhận không có edge trên XAUUSD 2026 Dev. Giữ module trong EA nhưng tắt mặc định.

### Thesis D — Asian Range Breakout Continuation — **LOẠI**
- 2022–2025 event study mean fwd return ~0/âm; chỉ dương mạnh ở 2025–2026 (regime). Không bền.

### Thesis E — Các hướng đã khảo sát và loại khác
- RSI(14) M15 fade (<25/>75), big-bar fade (>2ATR), 3-bar momentum: không ổn định multi-year (PF ~1.0).
- Donchian breakout 24/48/96 + ATR trail, EMA20/50 cross + ATR trail: PF 1.02–1.13, MDD cao (18–46% @0.5%) → loại.
- Late-day drift long 20:45→21:15 UTC: PF năm 2022–24 yếu (mean net$ âm 2022), chỉ mạnh 2025–26 → loại vì không bền.
- PDH/PDL/London H-L sweeps có/không confirm: đã gộp vào Thesis B.

## 4. Tuyển chọn triển khai
- **Forge EA (v002/frozen)**: F1 TrendPullback + ATR trailing bật mặc định; F2 Sweep và F3 ORB có trong code (độc lập, tắt qua input) để ablation/portfolio sau này.
- **Quy trình kiểm chứng**: Dev Model=4 → Val → freeze → OOS → Rolling WFA 6 fold → Sensitivity → Cost stress → Monte Carlo → FTMO Simulator → M1 multi-year 2019–2025.

## 5. Ghi chú mô phỏng offline (đã sửa UTC; chỉ dùng để chọn hướng, quyết định cuối dựa trên MT5)
- M15 2022–2025 history + 2026 dump: 117,454 nến, spread/commission/swap thực tế theo thống kê từ MT5.
- F1 trailing là hướng duy nhất đạt PF >1.35 đồng thời dương ở cả 5 năm (2022–2026) với plateau rộng (trail start 0–1R × ATR 2–3, maxBars 96–192, session 12–20).
