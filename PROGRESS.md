# PROGRESS — v008 (Scalp engines Hoggy & UBS: tần suất cao, multi-position, risk-sized; F1 mặc định giữ nguyên)

> Updated: 2026-12-23 22:10 | Phase 0–7 complete + vòng 4b (F1plus) + vòng 5 (deep research, HUD, defaults) + vòng 6 (tách Gold Beaver → Hoggy/UBS → v008)

## v008 (2026-12-23 đêm) — trả lời "sao ít signal?"
- **Cô lập engine Gold Beaver** (bản copy `ea/_dev/BeaverTest`, fixed 0.01 lot, spread cap 300, M15):
  - M4 real ticks 2026.06–08: m31 UBS-C 88/6.44, m32 UBS-Plus 304/5.68, m33 G-Host 400/5.27, m36 Titan 70/3.01, **m37 Hoggy 194/10.13**, m38 Combo 566/5.94 (lệnh/PF).
  - **M4 full 2026:** Hoggy 793 lệnh +19.76% PF 6.96 WR 83.5% eqDD 0.27% 12/12 tháng; UBS Plus 1.190 lệnh +17.32% PF 3.66 WR 77.9% eqDD 0.37% 12/12 tháng.
  - **M1 2019–2026.08:** Hoggy 8.254 lệnh PF 2.51 WR 71.1% 87/92 tháng (mọi năm dương); UBS 2.961 PF 3.18 66/92; G-Host PF 1.38 (yếu); Titan PF 0.99 (loại).
- **Tích hợp Forge v008:** `modules/ScalpEngine.mqh` (CScalpEngine: Hoggy 10 slot + UBS 3 group, pending STOP + multi-position + trail riêng), `ExecutionEngine.PlaceStop`, `InpStrategy` thêm **SCALP_HOGGY=5**, **SCALP_UBS=6**, fill-risk notify (`PopFillNotify` + `HandleFill`), guard soft-lock hủy pending, HUD chips HOGGY/UBS + hiển thị vị thế scalper; 4 preset `Scalp_*`; sửa `analyze_report` telemetry DD% & `run_backtest` log tail.
- **Kiểm chứng (binary md5 75a00e7d…):**
  - Fidelity 3m M4: Hoggy 193 lệnh PF 9.94 WR 87.96% (ref 194/10.13); UBS 303 lệnh PF 5.81 WR 83.99% (ref 304/5.68).
  - M4 full 2026 Balanced (0.5%/lệnh, max open 2%): **Hoggy 782 lệnh, PF 6.83, WR 84.68%, eqDD 8.86%, 12/12 tháng, avgR +1.219, sumR +953.6R, MDD 14.1R**; **UBS 1.184 lệnh, PF 3.09, WR 79.89%, eqDD 5.36%, 12/12 tháng, avgR +0.486, sumR +576R, MDD 10.6R**.
  - FTMO_Challenge 3m: Hoggy 5 lệnh +10.05% → target; UBS 30 lệnh +10.05% PF 4.42 → target.
  - M1 2019–2026.08: Hoggy 7.956 lệnh avgR +0.485 WR 70.0% 85/92 tháng; UBS 2.960 lệnh avgR +0.610 WR 77.0% 69/92 tháng.
  - **F1 default regression M4 full 2026: 105 lệnh +3231.66 (+32.32%) PF 2.61 WR 49.52% eqDD 2.80% — y hệt v006/v007.** GuardTest 23/23 PASS; compile 0/0.
- **Rủi ro:** gap qua SL −5.22R (2026.09.03); 2026.09.16 daily DD 4.76% vượt hard stop 4.0% (gap nhiều lệnh); compounding lý thuyết (cuối năm ~24 lot/lệnh); slippage live chưa kiểm chứng → demo trước, risk ≤0.5%.
- Docs: RESEARCH §11, BACKTEST_REPORT §0a, README_EA v008 note + §3.8 + presets; experiments E022–E023; snapshot v008.

## v007 (2026-12-23 khuya)
- Inputs 85 → **8**: `InpStrategy` (F1_TREND_PULLBACK mặc định, F1_FREQUENT, RESEARCH_SWEEP/ORB/LIMIT), `InpProfile` (CONSERVATIVE/BALANCED/FTMO_CHALLENGE/FTMO_VERIFIED/AGGRESSIVE/EXTREME_50DD/CUSTOM), `InpCustomRiskPercent`, `InpMagic`, `InpSlippagePoints`, `InpShowDashboard`, `InpNewsBlackout`, `InpExportTelemetry`; toàn bộ tham số khác tự set trong `ApplyStrategyAndProfile()`.
- Verified: defaults-only M1 full 2026 = 105 lệnh +32.82% PF2.66 DD2.89% (trùng v006); `FTMO_Challenge.set` = 8 lệnh +10.18% PF4.46 (chạm target, khoá). 6 preset sinh lại dạng enum (8 dòng/file). Compile 0/0.
- **Gold Beaver 5.58 HandMapped** (đã đọc 5.245 dòng, tự compile & test bản sao): Mode 38 fixed lot 0.01 — M4 2026.06–08: 566 lệnh +12.01% PF5.94 WR83.9% DD0.24%; M1 2019–2026.08: 14.042 lệnh +121.5% PF2.10 WR67.2% DD1.87%, 83/92 tháng dương. Kết luận: scalper đa engine thực sự mạnh nhưng phức tạp + có lot multiplier martingale ẩn → chưa port; đã lấy ý tưởng UX enum; hướng tiếp: tách từng engine (G-Host/UBS/Titan/Hoggy/Core).

## v006 fixes (2026-12-23 tối)
- **Root cause "default chạy lỗ":** `MQL5\Experts\Forge.ex5` trong terminal là bản **v003 (14:55)** → run không load set = v003 defaults (352 lệnh, PF0.90, −755 USD). Đã ghi đè bản v006 (md5 a21e28… khớp build cuối); cần Refresh Navigator/mở lại MT5.
- **Defaults-only verification (không set):** M4 full-year 2026.01.06–12.19 = **105 lệnh, +3231.66 (+32.32%), PF 2.61, WR 49.52%, eqDD 2.80%, 10/12 tháng dương**; M1 full-year = 105 lệnh +32.82% PF2.66 DD2.89% (khớp Live_Balanced). Tháng 11 +265.4, tháng 12 (3 lệnh, đến 19/12) −90.5; OOS Nov–Dec 12 lệnh +1.07% PF1.45 (mẫu nhỏ, không tune thêm).
- **Inputs:** 85 input giữ nguyên tên/giá trị, chia 6 nhóm `input group` + chú thích.
- **HUD:** hiển thị trong Tester Visual (`MQL_VISUAL_MODE`), tự compact khi có subwindow; tắt trong backtest thường. Ảnh: `backtests/hud_forge_vis3.png`, `hud_forge_vis7.png`. Compile 0/0; GuardTest 23/23.

## Current best (`versions/best/` = v006)
- Forge F1plus (logic v004, không đổi): H1 bias EMA50/100 + slope & strength>=0.8; M15 EMA20 reclaim (close>prevHigh); session 12–20 UTC; ATR/ATR50>=1.0; SL swing±0.25ATR; không TP cố định; trail 2.5×ATR từ 0.5R trên nến đóng; max 96 nến; risk 0.5%.
- v005: defaults trong source = bộ tốt nhất (= `Live_Balanced.set`); HUD CCanvas live-only (OnTimer 1 Hz, tắt trong Tester, OnTick chỉ copy state); getter ExitManager. Compile 0 lỗi/0 cảnh báo.

| Period | Model | Trades | Net% | PF | EqDD% | WR% |
|---|---|---|---|---|---|---|
| Dev 2026.01.06–08.31 (build v005) | M4 | 78 | +29.02 | 3.17 | 2.78 | 51.3 |
| Val 2026.09–10 | M4 | 14 | +2.03 | 1.94 | 2.40 | 50.0 |
| OOS 2026.11–12.19 | M4 | 12 | +1.07 | 1.45 | 2.09 | 41.7 |
| Gộp 2026 | M4 | 104 | +32.5 | 2.80 | ≤2.78/kỳ | 50.0 |
| WFA 6 folds | M4 | 104 | 6/6 dương | 1.45–3.46 | ≤2.74 | – |
| 2026 full | M1 | 105 | +32.82 | 2.66 | 2.89 | 50.5 |
| 2022–2025 | M1 | 591 | +55.46 | 1.31 | 18.30 | 39.1 |
| 2019–2021 | M1 | 409 | +10.00 | 1.09 | 12.69 | 36.2 |

## Presets (đủ bộ, đóng gói trong `presets/`)
- Live_Conservative 0.25% (+15.59% PF3.0 DD2.01); Live_Balanced 0.50% (+32.82% PF2.66 DD2.89 = defaults); FTMO_Challenge 0.75% target10 (chạm +10.18% sau 8 lệnh); FTMO_Verification_Funded 0.50% target5 (+5.01% sau 8 lệnh); **Live_Aggressive 5%** (M1 2026 +1547.69% eqDD 28.63%, MC MDD p95 42); **Live_Extreme_50DD 8%** (M1 2026 +5934.69% eqDD 41.97%, MC MDD p95 62).
- Kèm preset nghiên cứu: dev_*.set, datadump*.set, variants/.

## Verified v005
- Build cuối chạy lại Dev M4 với defaults/Live_Balanced: **78 lệnh, +2901.63 (+29.02%), PF 3.17, WR 51.28%, eqDD 2.78%** — trùng khớp v004 (log `backtests/reports/v005_dev_check_*`).
- GuardTest 23/23 PASS (`backtests/smoke/guardtest_results.txt`).
- HUD xem trực tiếp trong MT5 tester visual mode (`backtests/dash_preview2*.png`, `versions/best/hud_preview*.png`) — bố cục sạch, không chồng chữ sau khi chỉnh header.
- Sens 12/12 PF1.76–2.70; ablations dương; cost +80pts PF2.41; MC@0.5% P(DD>10%)=0.1%, p99 6.9%; FTMO@0.75% MC98.7%; news blackout 14→0 lệnh; guard hard/overall runtime OK.

## Vòng nghiên cứu 5 (tóm tắt — chi tiết RESEARCH.md §9)
- Deep event study M15/M5 2019–2026 (đã sửa lỗi lệch UTC +1h): chỉ nổi bật nhóm hiệu ứng quanh daily break + OR 13:30 short (4/8 năm) — còn lại yếu.
- Rollover opening-jump: M15 đầu sau break +0.53 (58%), gap<0 +0.82 (65%) cả 8 năm — nhưng Trade session mở 01:01 trong khi Quote 01:00; market order bị chặn, limit trước break bị chạm trước break 8–30%, EV/ngày quá mỏng → **loại, revert sạch khỏi EA**.
- F1plus exit scan: mọi TP cố định/partial/BE đều kém trailing ATR nến đóng 2.5×ATR (PF 1.40 vs 1.10–1.32) → giữ nguyên v004.
- H1 Donchian long-only (N=96–240, trail ATR H1): PF 1.52–1.61, avgR 0.29–0.34, 7/8 năm dương nhưng 2022 âm, tương quan F1plus, chưa validate MT5 → để làm hướng tiếp, không đưa vào default.

## Rủi ro mở
- Cỡ mẫu nhỏ: Dev 78, Val+OOS 26 lệnh — đánh đổi để lấy PF 2.8 & DD 2.78%.
- Multi-year 2019–2025 PF 1.09–1.31, DD 12–18% → edge phụ thuộc regime biến động cao.
- Preset aggressive 5–8% rất rủi ro (MC MDD p95 42–62%); gap/slippage vẫn có; HUD mới chỉ kiểm compile + preview, chưa chạy live demo nhiều ngày.
- Bàn giao: `versions/best/` (v005), `versions/INDEX.md`, `presets/` (6 preset live/FTMO + dev), `research/`, `RESEARCH.md`, `BACKTEST_REPORT.md`, `README_EA.md`.
