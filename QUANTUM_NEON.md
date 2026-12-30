# Quantum Neon v1.23 — Production Multi-Strategy, Multi-Asset & Sniper Convex EA (MetaTrader 5)

> **Phiên bản hiện hành:** `Quantum Neon v1.23` (`ea/QuantumNeon/Quantum Neon v1.23.mq5`) — **20 chiến lược (`ENUM_QN_STRATEGY 0..19`)**, **21 input thương mại**, **6 preset production UTF-16LE** trong `ea/QuantumNeon/presets/`.
> **Kiểm chứng:** Biên dịch `0 errors / 0 warnings` · Subagent kiểm toán độc lập **`0 CRITICAL, 0 HIGH, 0 MEDIUM, 0 LOW`** · Độ trễ `OnTick()` **`0.199–0.307 µs/tick`** (46.85M real ticks) · 16/16 kịch bản MT5 `Model=4` Real Ticks `0 CritErrors` · **0% regression** trên toàn bộ chiến lược `v1.22`.
> *Lưu trữ lịch sử các bản/phase nghiên cứu trước (`v1.02..v1.22`, các chiến lược cũ đã loại bỏ khỏi EA): xem `research/lab/EXPERIMENTS_LOG.md`, `research/lab/phase2..phase9/`, `research/lab/AUDIT_v122_REPORT.md` và `ea/QuantumNeon/versions/`.*

---

## 1. Cấu trúc Mã nguồn & Build (`v1.23`)

```
ea/QuantumNeon/
  Quantum Neon v1.23.mq5     EA chính (20 chiến lược enum 0..19, 21 input, Single-Pass OnTick, FTMO CE(S)T Guard + Weekend Close, NewsFilter, Global BE+-aware RiskCap)
  Quantum Neon v1.23.ex5     Bản biên dịch sẵn (0 err/0 warn, đồng bộ sang versions/ & MT5 MQL5/Experts/)
  Exec.mqh                   Tầng thực thi hardened: SQnTickSnap, BL_SendMarket/Stop/Limit, static spec cache, CLOSEONLY mode, TOO_MANY_REQUESTS circuit breaker + rate guard, crash-safe Virtual SL/TP
  StratUtil.mqh              O(1) UTC/CE(S)T clock & QN_BarTimeCached, Single-Pass QN_SnapBuild, BE+-aware PortfolioRiskCap (local/global), QN_SuTrailTick với khôi phục MFE sau restart
  DailyVol.mqh               Tổng hợp D1 UTC từ M5 (0 lookahead, backfill gap khi reconnect): ATR14 D1 + median 250
  NewsFilter.mqh             Bộ lọc tin tức Native MT5 Economic Calendar (100% trên OnTimer, 0 WebRequest)
  CoreEngine.mqh             Breakout M15 % giá + F90 (magic +2..+20)
  ReaperEngine.mqh           Reaper Safe Multi-Pivot H1 (O(N) monotonic stack M1, magic +52..+59)
  TitanEngine.mqh            Titan H1 Breakout % giá, M1 lock, US-DST Friday flatten (magic +51)
  UbsAtrEngine.mqh           UBS-ATR Strict & Active (Soft250, magic +30..+32)
  ScalpEngine.mqh            H1 Pivot Scalper (Hoggy, +36..+44/+50) & Triple Pivot Scalper (UBS, +78..+80)
  TrendEngine.mqh            Trend Pullback ATR H1/M15 (magic +0)
  IronEngine.mqh             Iron Stops Swing High-RR Phase 8 v3 (magic +77)
  MultiAssetEngine.mqh       Phase 8 Multi-Asset Diversifiers: Index MR, Crypto H4 CTA, Global D1 CTA (magic +81..+83)
  SniperConvexEngine.mqh     Phase 9 Sniper Convex Suite (5 sub-engine trực giao S1/S3/S4/S5/S6: Core750 Stop, G-Host H1 Swing, Dual TrendPB 1:8, Dynamic Range Bar 0.15×ATR_D1 E3 Runner, 1-Active-Pending Limit EMA20 1:8; magic +84..+88)
  Dash.mqh                   CCanvas HUD (QN_VER v1.23, 0 µs khi tắt trong non-visual tester)
  SignalFx.mqh               Lớp vẽ tín hiệu lên chart (Dirty-Flag Diffing, 0 µs khi tắt)
  build.py                   Sync → DATA/MQL5/Experts/QuantumNeon → MetaEditor64 CLI → deploy repo + versions/ + MQL5/Experts/ + sync presets → MQL5/Presets & Profiles/Tester
  presets/                   6 preset production UTF-16LE (BOM + CRLF, 100% audit pass)
```

**Lệnh build (Windows + MT5):** `python ea/QuantumNeon/build.py`

---

## 2. Danh mục 20 Chiến lược (`ENUM_QN_STRATEGY 0..19`) & Bản đồ Magic (`+0..+95`, 0 trùng lặp)

### Nhóm A — XAUUSD Flagship All-Weather (`0..7`)
| Enum | Tên chiến lược | Engine | Magic Offset | Tóm tắt cơ chế |
|---:|---|---|---|---|
| **0** | **Flagship Penta *(default)*** | `SuperCore + Reaper + Titan + UBS Strict` | `+3,+4,+10,+13`, `+30..+32`, `+51`, `+52..+59` | Tổ hợp 5 động cơ non-scalp chống trùng kênh; 6/6 năm dương kể cả Stress 2.0×, phù hợp cả Personal MaxProfit lẫn Prop FTMO |
| **1** | **Flagship Trio** | `Core + Reaper + Titan` | `+3,+4,+10`, `+51`, `+52..+59` | Tổ hợp 3 engine non-scalp (`Cap 3.0R`), tương quan thấp, DD cực gọn |
| **2** | **ComboSafe Clean** | `CoreEngine` | `+3, +4, +10` | 3 kênh breakout M15 % giá + F90 M15, khóa BE nhanh `+0.15%` |
| **3** | **HiWR v2** | `CoreEngine` | `+12, +13` | 2 kênh M15 (`N=1500/500`), `SL90 $24.8`, `MaxCL=2` trên MT5 2026 |
| **4** | **Reaper Safe** | `ReaperEngine` | `+52..+59` | 4 nhóm pivot H1 an toàn vốn nhỏ (`Groups 2/3/4/7`), quét H1, 2 tầng BE/Trail |
| **5** | **Titan H1 Breakout** | `TitanEngine` | `+51` | Breakout pivot H1 24/26, `SL 0.50% / TP 0.33%`, khóa lãi M1-close, đóng thứ 6 US-DST |
| **6** | **UBS-ATR Strict** | `UbsAtrEngine` | `+30..+32` | 3 nhóm pivot H1/M30 chuẩn hóa `ATR_D1`, lọc cứng `ATR_D1 >= median 250d` |
| **7** | **UBS-ATR Active** | `UbsAtrEngine` | `+30..+32` | Bản Soft250: hạ risk `0.40×` dưới median 250d khi `ATR/spread >= 100` |

### Nhóm B — Legacy & High-RR Swing (`8..13`)
| Enum | Tên chiến lược | Engine | Magic Offset | Tóm tắt cơ chế |
|---:|---|---|---|---|
| **8** | **H1 Pivot Scalper** | `ScalpEngine (Hoggy)` | `+36..+44, +50` | 10 slot scalper pivot H1 (nhạy spread/latency ở Stress 2.0×) |
| **9** | **Triple Pivot Scalper** | `ScalpEngine (UBS)` | `+78..+80` | 3 nhóm scalper H1/M30 (legacy — chỉ dương mạnh ở biến động cao 2026, âm Stress 2.0×) |
| **10** | **Breakout Matrix** | `CoreEngine` | `+2..+5, +12..+13, +16` | 6 kênh breakout M15 % giá + F90 M15 (tần suất cao, DD cao hơn ComboSafe) |
| **11** | **Breakout Duo** | `CoreEngine` | `+3, +4, +10, +11` | 2 kênh breakout de-overlap + 2 kênh F90 (M15/H4) |
| **12** | **Trend Pullback ATR** | `TrendEngine` | `+0` | H1 EMA50/100 + M15 EMA20 pullback reclaim (`12–20 UTC`), trail `2.5×ATR` (legacy) |
| **13** | **Iron Stops** | `IronEngine` | `+77` | Phase 8 v3: `16:00 UTC` + Dual H4/D1 EMA20/50 + `SL 2×ATR(H1)` / `TP 4R` + `BE@1.5R` + `Lock>=1R@2.5R` (6/6 năm dương kể cả Stress 2.0×) |

### Nhóm C — Multi-Asset Uncorrelated Diversifiers (`14..16`, `|ρ| < 0.03` vs XAU Trio)
| Enum | Tên chiến lược | Engine | Magic Offset | Thị trường & Cơ chế |
|---:|---|---|---|---|
| **14** | **US Index D1 RSI(2) MR** | `MultiAssetEngine` | `+81` | `USTEC/NAS100`, `US500`, `US30` — Long-only `D1 Close > EMA200 & RSI(2) <= 10`, `SL 2×ATR_D1`, `TP 1.5R`, NO BE, tối đa 5 ngày |
| **15** | **Crypto H4 Donchian CTA** | `MultiAssetEngine` | `+82` | `BTCUSD` (24/7) — H4 Donchian(40), `SL 2.5×ATR_H4`, Open Runner Chandelier `2.5×ATR_H4`, 24h CD (6/6 năm dương @ 2.0×) |
| **16** | **Global D1 Donchian CTA** | `MultiAssetEngine` | `+83` | `USTEC/NAS100`, `BTCUSD` — D1 Donchian(20), `SL 2×ATR_D1`, Open Runner Chandelier `2.5×ATR_D1`, 48h CD |

### Nhóm D — Phase 9 Sniper Convex High-R:R Suite (`17..19`)
| Enum | Tên chiến lược | Engine | Magic Offset | Tóm tắt cơ chế |
|---:|---|---|---|---|
| **17** | **Sniper Convex Trio** | `SniperConvexEngine` (`S1+S3+S5`) | `+84, +85, +87` | `S1` Core750 Stop (`SL 0.30%, BE@0.8→+0.15R, TP 8R`) + `S3` G-Host H1 Swing 24/12 (`SL 0.30%, BE@1.2→+0.15R, TP 10R`) + `S5` Dynamic Range Bar `0.15×ATR_D1` Donchian 10 (`E3` Ladder + Chandelier `3.5×ATR15` Open Runner): **6/6 năm dương kể cả Stress 2.0×** |
| **18** | **Sniper Convex Penta** | `SniperConvexEngine` (`All-5`) | `+84..+88` | Đủ 5 động cơ trực giao (thêm `S4` Dual H4+D1 Trend Pullback Pure `1:8` & `S6` 1-Active-Pending Limit @ EMA20 Pure `1:8`): `2.1/ngày`, `RR 3.04× (RR_sig 5.34×)`, `MaxW 16.5R`, `WFO 8/8`, `0W=0` |
| **19** | **Apex Hybrid** | `Flagship Penta` + `0.5× Sniper Trio` | `+3..+59`, `+84,+85,+87` | Pha trộn High-WR Intraday (`84%` WR) + Right-Tail Convex (`+8R..16.5R`, tính `0.50R` trong `PortfolioRiskCap`): `6/6` năm dương kể cả Stress 2.0×, giảm stagnation `236d → 152d` |

---

## 3. Bảng Backtest Chi Tiết 6 Năm (`2021–2026`) Cho Toàn Bộ 20 Chiến lược (`Enum 0..19`)

> **Nguồn dữ liệu:** 2.23 tỷ real ticks Exness (`2021-01-01 → 2026-12-31`, full real Bid/Ask + extra spread + slippage + commission + DST Wed-3× swap), sinh tự động từ single-source [qn_v123_engine_lab.py](research/lab/phase9/scripts/qn_v123_engine_lab.py) → [v123_all20_6yr_matrix.txt](research/lab/phase9/results/v123_all20_6yr_matrix.txt). Đơn vị lợi nhuận/DD tính bằng **R** (1R = 1 lần rủi ro mỗi lệnh).

### 3A. Base `1.0×` Cost — Chi Tiết Từng Năm (`2021–2026`)

| ID | Chiến lược | Mã | Lệnh (`tpd`) | WR% | R:R | PF | **2021** | **2022** | **2023** | **2024** | **2025** | **2026** | **Tổng NetR** | MaxDD | Calmar | MaxCL | Năm `+` |
|---:|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **0** | **Flagship Penta *(default)*** | XAUUSD | 5,254 (2.40) | 84.3% | 0.36 | **1.96** | +77.5 | +69.1 | +72.0 | +71.5 | +142.8 | +186.6 | **+619.4R** | 24.8R | **4.16** | 11 | **6/6** |
| **1** | **Flagship Trio** | XAUUSD | 2,180 (0.99) | 84.1% | 0.34 | 1.78 | +25.1 | +14.0 | +23.1 | +34.1 | +51.2 | +79.8 | **+227.4R** | 11.3R | **3.37** | 6 | **6/6** |
| **2** | **ComboSafe Clean** | XAUUSD | 1,442 (0.66) | 84.9% | 0.42 | **2.34** | +22.1 | +15.7 | +21.8 | +21.7 | +60.8 | +64.4 | **+206.5R** | 11.4R | 3.01 | 7 | **6/6** |
| **3** | **HiWR v2** | XAUUSD | 1,172 (0.53) | 82.3% | 0.39 | 1.81 | +4.4 | +15.1 | +18.0 | +15.5 | +45.9 | +36.3 | **+135.4R** | 8.9R | 2.52 | 4 | **6/6** |
| **4** | **Reaper Safe** | XAUUSD | 1,539 (0.70) | 87.0% | 0.33 | 2.19 | +35.3 | +14.4 | +39.0 | +29.3 | +24.6 | +44.5 | **+187.1R** | 14.2R | 2.20 | 7 | **6/6** |
| **5** | **Titan H1 Breakout** | XAUUSD | 443 (0.20) | 80.4% | 0.39 | 1.61 | +10.5 | +3.9 | +8.7 | +6.0 | +4.6 | +17.8 | **+51.5R** | 4.3R | 2.01 | 3 | **6/6** |
| **6** | **UBS-ATR Strict** | XAUUSD | 1,830 (0.84) | 82.5% | 0.36 | 1.69 | +9.7 | +35.1 | +2.4 | +14.4 | +52.7 | +59.9 | **+174.4R** | 19.9R | 1.46 | 6 | **6/6** |
| **7** | **UBS-ATR Active** | XAUUSD | 3,160 (1.44) | 77.9% | 0.40 | 1.42 | +1.7 | +33.2 | -10.5 | +12.7 | +53.6 | +62.3 | **+152.8R** | 23.8R | 1.07 | 7 | 5/6 |
| **8** | *H1 Pivot Scalper (Legacy)* | XAUUSD | 3,928 (1.79) | 73.8% | 0.46 | 1.31 | +13.7 | +44.5 | -17.7 | +24.4 | +67.9 | +60.3 | +193.2R | 61.7R | 0.52 | 16 | 5/6 |
| **9** | *Triple Pivot Scalper (Legacy)* | XAUUSD | 8,194 (3.74) | 47.9% | 1.09 | 1.00 | -51.5 | -38.5 | -84.3 | -50.5 | -9.0 | +231.6 | -2.3R | 253.7R | 0.00 | 14 | 1/6 |
| **10** | **Breakout Matrix** | XAUUSD | 3,510 (1.60) | 76.8% | 0.62 | 2.06 | +79.0 | +116.7 | +25.2 | +64.7 | +259.0 | +176.3 | **+720.8R** | 46.7R | 2.57 | 16 | **6/6** |
| **11** | **Breakout Duo** | XAUUSD | 1,471 (0.67) | 84.7% | 0.41 | 2.29 | +22.1 | +14.8 | +21.3 | +20.8 | +60.4 | +65.0 | **+204.4R** | 11.4R | 2.98 | 8 | **6/6** |
| **12** | *Trend Pullback ATR (Legacy)* | XAUUSD | 795 (0.36) | 37.4% | 1.91 | 1.14 | -8.7 | -7.0 | -30.5 | +33.9 | +24.8 | +44.4 | +57.0R | 62.0R | 0.15 | 17 | 3/6 |
| **13** | **Iron Stops** | XAUUSD | 486 (0.22) | 32.7% | **3.39** | 1.65 | +16.6 | +28.3 | +18.8 | +24.7 | +42.8 | +41.5 | **+172.7R** | 14.7R | 1.96 | 13 | **6/6** |
| **14** | **US Index D1 RSI(2) MR** | USTEC | 57 (0.03) | 57.9% | 1.27 | 1.74 | +2.5 | -1.0 | +2.5 | +1.6 | +1.5 | +1.1 | +8.2R | 1.9R | 0.71 | 3 | 5/6 |
| **15** | **Crypto H4 Donchian CTA** | BTCUSD | 247 (0.11) | 50.2% | 1.23 | 1.24 | +4.8 | +2.0 | +12.0 | +6.0 | +1.9 | +1.6 | +28.3R | 9.6R | 0.49 | 5 | **6/6** |
| **16** | **Global D1 Donchian CTA** | USTEC | 56 (0.03) | 57.1% | 1.12 | 1.49 | -1.9 | +1.6 | +4.4 | +5.7 | +2.1 | -0.2 | +11.8R | 5.0R | 0.39 | 5 | 4/6 |
| **17** | **Sniper Convex Trio ★** | XAUUSD | 2,621 (1.20) | 45.0% | 1.75 | 1.43 | +12.8 | +52.0 | **+128.1** | +55.5 | +189.4 | +159.1 | **+596.8R** | 58.7R | **1.69** | 16 | **6/6** |
| **18** | **Sniper Convex Penta ★** | XAUUSD | 4,601 (2.10) | 31.7% | **3.04** | 1.41 | -19.0 | **+193.7** | **+195.8** | +174.4 | **+396.2** | **+365.9** | **+1,307.0R** | 144.7R | 1.51 | 31 | 5/6 |
| **19** | **Apex Hybrid ★** | XAUUSD | 6,626 (3.02) | 69.5% | 0.67 | 1.54 | +43.6 | +54.0 | +70.3 | +75.8 | +194.0 | +203.1 | **+640.8R** | 37.1R | **2.88** | 13 | **6/6** |

### 3B. Stress `2.0×` Cost (Nhân Đôi Toàn Bộ Spread / Slippage / Commission) — Chi Tiết Từng Năm

| ID | Chiến lược | Mã | PF 2× | **2021** | **2022** | **2023** | **2024** | **2025** | **2026** | **Net 2×** | DD 2× | Cal 2× | Năm `+` |
|---:|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **0** | **Flagship Penta** | XAUUSD | **1.65** | +50.2 | +38.2 | +37.7 | +32.7 | +119.2 | +175.4 | **+453.3R** | 33.5R | **2.26** | **6/6** |
| **1** | **Flagship Trio** | XAUUSD | 1.53 | +13.4 | +3.2 | +9.8 | +20.5 | +43.2 | +74.9 | **+165.0R** | 16.6R | 1.65 | **6/6** |
| **2** | **ComboSafe Clean** | XAUUSD | **2.03** | +14.8 | +9.3 | +14.3 | +14.2 | +55.1 | +61.2 | **+168.8R** | 12.3R | **2.29** | **6/6** |
| **3** | **HiWR v2** | XAUUSD | 1.57 | -0.9 | +12.6 | +9.4 | +6.0 | +41.8 | +33.3 | +102.3R | 12.1R | 1.40 | 5/6 |
| **4** | **Reaper Safe** | XAUUSD | 1.83 | +25.4 | +4.7 | +25.7 | +21.5 | +20.5 | +41.3 | **+139.1R** | 19.2R | 1.21 | **6/6** |
| **5** | **Titan H1 Breakout** | XAUUSD | 1.41 | +7.7 | +2.3 | +6.6 | +1.3 | +2.1 | +17.0 | +36.9R | 4.7R | 1.31 | **6/6** |
| **6** | **UBS-ATR Strict** | XAUUSD | 1.39 | +2.3 | +21.9 | -8.9 | -4.3 | +41.5 | +56.0 | +108.4R | 22.4R | 0.81 | 4/6 |
| **7** | **UBS-ATR Active** | XAUUSD | 1.15 | -11.0 | +13.4 | -31.3 | -7.7 | +40.4 | +57.3 | +61.1R | 46.8R | 0.22 | 3/6 |
| **8** | *H1 Pivot Scalper* | XAUUSD | 1.05 | -20.8 | +11.5 | -60.0 | +1.3 | +54.0 | +49.7 | +35.6R | 103.5R | 0.06 | 4/6 |
| **9** | *Triple Pivot Scalper* | XAUUSD | **0.75** | -118.4 | -110.1 | -152.0 | -117.0 | -68.5 | +175.2 | **-390.8R** | 581.3R | -0.11 | 1/6 |
| **10** | **Breakout Matrix** | XAUUSD | 1.71 | +48.6 | +87.4 | -14.1 | +17.6 | +233.7 | +161.5 | **+534.6R** | 66.0R | 1.35 | 5/6 |
| **11** | **Breakout Duo** | XAUUSD | 1.98 | +14.6 | +8.4 | +13.6 | +13.2 | +54.7 | +61.8 | **+166.2R** | 12.7R | 2.18 | **6/6** |
| **12** | *Trend Pullback ATR* | XAUUSD | 1.05 | -14.6 | -16.7 | -37.8 | +27.6 | +19.8 | +42.5 | +20.7R | 85.6R | 0.04 | 3/6 |
| **13** | **Iron Stops** | XAUUSD | 1.50 | +10.7 | +20.8 | +12.0 | +19.3 | +39.2 | +39.8 | **+141.8R** | 15.7R | 1.51 | **6/6** |
| **14** | **US Index D1 RSI(2) MR** | USTEC | 1.70 | +2.4 | -1.0 | +2.4 | +1.5 | +1.4 | +1.1 | +7.8R | 1.9R | 0.66 | 5/6 |
| **15** | **Crypto H4 Donchian CTA** | BTCUSD | 1.19 | +4.5 | +0.8 | +10.4 | +5.4 | +1.5 | +0.9 | +23.5R | 9.9R | 0.39 | **6/6** |
| **16** | **Global D1 Donchian CTA** | USTEC | 1.47 | -2.0 | +1.6 | +4.3 | +5.6 | +2.1 | -0.3 | +11.4R | 5.0R | 0.38 | 4/6 |
| **17** | **Sniper Convex Trio ★** | XAUUSD | **1.35** | +1.0 | +26.3 | **+105.5** | +40.5 | +178.0 | +143.9 | **+495.2R** | 63.7R | **1.30** | **6/6** |
| **18** | **Sniper Convex Penta ★** | XAUUSD | **1.34** | -43.6 | +133.9 | **+155.9** | +145.6 | **+374.5** | **+343.1** | **+1,109.4R** | 164.9R | 1.12 | 5/6 |
| **19** | **Apex Hybrid ★** | XAUUSD | **1.36** | +15.9 | +12.8 | +33.2 | +35.6 | +169.5 | +192.0 | **+459.1R** | 54.4R | **1.41** | **6/6** |

### 3C. Kiểm Chứng Chuẩn Thực Chiến MT5 Strategy Tester (`Quantum Neon v1.23.ex5`, `Model=4` Real Ticks `2026.01.02–12.24`, `0 CritErrors`)

| Kịch bản | Symbol / Delay | Lệnh | WR% | R:R | MaxWin `$` | PF | Net Profit (%) | EqDD% | MaxCL | `0.01` Lot% | Wknd |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `Flagship Penta (0)` `$10k 1.0%` *(non-reg)* | `XAUUSD+` `100ms` | 948 | 88.2% | 0.37× | $2,367.2 | **2.72** | **+$45,242.40 (+452.4%)** | 9.60% | 5 | **0.0%** | 7 |
| `Prop FTMO (0)` `$10k 0.30%` *(wknd=1)* | `XAUUSD+` `100ms` | 737 | 88.5% | 0.37× | — | **2.96** | **+$3,704.69 (+37.1%)** | **2.55%** | 7 | 90.9% | **0** |
| `Iron Stops (13)` `$10k 1.0%` *(non-reg)* | `XAUUSD+` `100ms` | 84 | 39.3% | 2.34× | $478.4 | 1.51 | **+$2,431.65 (+24.3%)** | 7.95% | 10 | 6.0% | 14 |
| `Sniper Trio (17)` `$1k 1.0%` | `XAUUSD+` `100ms` | 235 | 56.6% | 1.42× | $151.5 | **1.83** | **+$1,302.12 (+130.2%)** | 13.80% | 8 | 88.9% | 6 |
| `Sniper Trio (17)` `$10k 1.0%` | `XAUUSD+` `0ms / 100ms / Rnd` | 235 | 56.6% | 1.32× | $2,081.4 | **1.70** | **+$12,013 / +$12,278 / +$11,761** | 18.82% | 8 | **0.0%** | 6 |
| `Sniper FTMO (17)` `$10k 0.25%` | `XAUUSD+` `100ms / Rnd` | 235 | 56.6% | 1.30× | $257.2 | 1.67 | **+$1,450 (+14.5%) / +$1,462 (+14.6%)** | **4.86%** | 8 | 48.9% | 1* |
| `Sniper Penta (18)` `$1k 0.50%` | `XAUUSD+` `100ms` | 589 | 32.9% | **3.57×** | $181.6 | **1.74** | **+$4,051.50 (+405.1%)** | 17.34% | 24 | 89.5% | 21 |
| `Sniper Penta (18)` `$10k 0.50%` | `XAUUSD+` `0ms / 100ms / Rnd` | 589 | 32.9% | **3.15×** | $1,178.3 | **1.54** | **+$19,748 / +$19,845 / +$20,175** | 23.47% | 24 | **0.0%** | 21 |
| `Sniper Penta (18)` `$10k 1.0%` | `XAUUSD+` `100ms` | 589 | 32.9% | **3.01×** | **$6,186.1** | 1.47 | **+$68,125.10 (+681.3%)** | 42.30% | 24 | **0.0%** | 21 |
| **`Apex Hybrid (19)` `$10k 0.50%`** | `XAUUSD+` `100ms / Rnd` | 1,130 | **82.0%** | 0.55× | $526.0 | **2.46** | **+$14,431 (+144.3%) / +$12,699 (+127.0%)** | **4.19%** | 8 | 11.8% | 11 |
| *Multi-Asset* `Sniper Trio (17)` `$10k` | `BTCUSD` `100ms` | 348 | 52.9% | 1.01× | $614.0 | 1.13 | **+$1,296.14 (+13.0%)** | 23.53% | 7 | **0.0%** | 2 |

*\*`Wknd=1` trên `Sniper FTMO` là ngày Black Friday (`2026-11-27`) sàn CME đóng cửa sớm ~18:45 trước giờ đóng thứ 6 chuẩn 23:55; cả 51 thứ 6 thường đều đóng sạch 100%.*

---

## 4. 21 Input Thương Mại & 6 Preset Production (`ea/QuantumNeon/presets/*.set`, UTF-16LE BOM + CRLF)

| Preset | Enum | Risk% | RiskCap | Daily / MaxDD | WeekendClose | Mục đích |
|---|---:|---:|---:|---|---|---|
| `QuantumNeon_Personal_MaxProfit.set` | `0` (Flagship Penta) | `1.00%` | `OFF` | `OFF` | `false` | Tài khoản cá nhân High-WR tối đa lợi nhuận (`$1k+`) |
| `QuantumNeon_Prop_FTMO.set` | `0` (Flagship Penta) | `0.30%` | `3.0R` | `3.5% / 7.5%` | `true` | Quỹ FTMO Standard/Swing (`$10k–$100k`, `0` cuối tuần) |
| `QuantumNeon_SniperConvex_Trio_Personal.set` | `17` (Sniper Trio) | `1.00%` | `4.0R` | `OFF` | `false` | Cá nhân High-R:R 6/6 năm dương, Calmar `1.69` |
| `QuantumNeon_SniperConvex_Penta_Personal.set` | `18` (Sniper Penta) | `0.50%` | `6.0R` | `OFF` | `false` | Cá nhân High-Freq Convex (`2.1/ngày`, `1:8..16.5R`) |
| `QuantumNeon_SniperConvex_Prop_FTMO.set` | `17` (Sniper Trio) | `0.25%` | `3.0R` | `3.5% / 7.5%` | `true` | Quỹ FTMO phong cách High-R:R (`EqDD 4.86%`) |
| `QuantumNeon_ApexHybrid_Personal.set` | `19` (Apex Hybrid) | `0.50%` | `6.0R` | `OFF` | `false` | Tổ hợp High-WR + Sniper Convex (`EqDD 4.19%` MT5 2026) |

- **Toàn bộ 21 Input:** `InpStrategy (0..19)`, `InpLotMode`, `InpFixedLot`, `InpRiskPercent`, `InpDailyLossPct` (CE(S)T Prague), `InpMaxDrawdownPct`, `InpWeekendClose`, `InpMaxTotalPos`, `InpAllowOverlap`, `InpPortfolioRiskCap` (BE+-aware), `InpGlobalRiskCap`, `InpNewsFilter`, `InpNewsImpact`, `InpNewsBeforeMin`, `InpNewsAfterMin`, `InpTesterGmt`, `InpMaxSpreadPoints`, `InpSlippagePoints`, `InpMagic (909, +0..+95)`, `InpShowDashboard`, `InpShowSignals`.

---

## 5. Gia Cố Live-VPS, Độ Trễ `OnTick()` & Kiểm Toán Độc Lập

- **Live-VPS Hardening:** Single-Pass `SQnTickSnap` (0 quét thừa khi flat), `BL_TradePermissionsOk()`, hỗ trợ `SYMBOL_TRADE_MODE_CLOSEONLY`, Circuit Breakers (`TOO_MANY_REQUESTS 10024` exponential backoff, `CONNECTION`, `NO_MONEY`, `TRADE_DISABLED`), Live Request Rate Guard (`45 req/phút`, `1800 req/ngày`, luôn giữ headroom cho urgent exit), tự xoay `type_filling` (`IOC/FOK/RETURN`), khôi phục đầy đủ sau crash/VPS restart (`DEAL_SL`, MFE từ M1/M5, M1 Range Bar warmup 1,440 nến, cooldown 72h, GTC expiry theo `ORDER_TIME_SETUP`, FTMO Guard `GlobalVariablesFlush`).
- **Benchmark độ trễ `OnTick()` (46.85 triệu real ticks Q1/2026, `XAUUSD+`):**
  - `Flagship Penta (0)`: **`0.307 µs/tick`** (`p50=0, p95=1, p99=1`)
  - `Sniper Convex Trio (17)`: **`0.199 µs/tick`** (`p50=0, p95=1, p99=1`)
  - `Sniper Convex Penta (18)`: **`0.303 µs/tick`** (`p50=0, p95=1, p99=2`)
- **Kiểm toán độc lập (Read-Only Subagent):** `v1.22` (`0/0/0/0`) + `v1.23` 3 vòng kiểm toán `SniperConvexEngine.mqh` / `Exec.mqh` / `StratUtil.mqh` / `v1.23.mq5` / `ea/QuantumNeon/presets/` → **`CRITICAL=0, HIGH=0, MEDIUM=0, LOW=0` — PASS**.
