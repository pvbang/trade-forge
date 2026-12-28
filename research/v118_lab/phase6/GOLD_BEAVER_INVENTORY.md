# GOLD BEAVER 5.58 — KIỂM KÊ 100% CHIẾN LƯỢC & KIẾN TRÚC

Nguồn kiểm toán: `ea/Gold Beaver 5.58 HandMapped/GoldBeaverStrategy.mqh` (5.245 dòng), `Gold Beaver_5.58_HandMapped.mq5`, `GoldBeaverCardData.mqh`.

---

## 1. Tổng quan 6 Sub-Engine độc lập trong Gold Beaver 5.58

Phase 4–5 chỉ kiểm tra mỗi **UBS (Mode 31/32/38)** và bản nháp chưa hoàn chỉnh của **TitanH1 / Hoggy**, bỏ sót hoàn toàn **Core Channel Engine (11 mode, bao gồm `HiWR-V2`, `HiWR-V3`, `F-Dual`, `Combo Safe`)**, **Combo Reaper Engine (7 group / 14 sub-strategies)**, **G-Host Engine (8 slot H1)** và **Titan D1 Breakout (`magic+53`)**.

| # | Sub-Engine | Các Mode kích hoạt | Magic Offset | Đơn vị SL/TP gốc | Độ nhạy trượt giá (gốc) | Ưu tiên Phase 6 |
|---|---|---|---|---|---|---|
| 1 | **Core Channel Engine** (`RunCoreDispatch` + `BE_ARM`) | 0, 1, 4, 5, 11, 13, 14, 15, 21, 24, 27 (+ 28/30 nhánh Core; retired 9, 19, 25, 26) | `+0..+16` (BE_ARM quét `+0..+20`) | **% giá** (SL 0.10–1.20%, TP 0.40–6.0%, BE_ARM +0.1125%/0.15%) | **THẤP** (không scalping siêu ngắn; SL/TP $8–$160!) | **SỐ 1 (Backtest đầy đủ + ATR)** |
| 2 | **Combo Reaper Engine** (`RunComboReaper`) | 28 (branch 0 + F-Dual), 29 (branch 1), 30 (branch 0 + GOLD ALL) | `+71..+77` (7 groups) | **Price-ratio scaled** (`m1Open / denom`, SL $7–$101×r, TP $8–$49×r) | **THẤP–TRUNG BÌNH** (chú ý Grp 6 SL quá to cho TK nhỏ) | **SỐ 1 (Audit từng group + ATR)** |
| 3 | **Titan Engine** (`RunTitan`: **H1 + D1**) | 36 (Titan Scalper), 38 (Combo Scalper) | `+54` (H1), `+53` (D1) | H1: SL `$15`, TP `~0.28%`, lock `0.13%→0.0335%` + M1/M15 exit; D1: SL `$4`, TP `$51`, trail `$0.8` | **THẤP–TB (H1)** / **CAO (D1 trail $0.8)** | **SỐ 1 (Port full H1+D1 + ATR)** |
| 4 | **UBS Engine** (`RunUBS` + `UBSGetDailyScale`) | 31 (1 grp), 32 (3 grps + daily scale), 38 (Combo) | `+78..+80` | Fixed `$` (SL `$3`, TP `$10`, trail `$0.8×scale`, gap `$20`) | **CAO (gốc)** → **THẤP khi ATR-normalized (`UBS-ATR`)** | **SỐ 1 (Mở khóa nghẽn T7–T8–T10)** |
| 5 | **G-Host Engine** (`RunGHost`) | 33 (G-Host Scalper; retired 34→33, 35→32) | `+45..49, +51, +52, +68` | Fixed `$` (SL `$3–$9.5`, TP `$11–$25`, trail `$0.70–$1.50`) | **CAO** (trail `$0.70–$1.50` quá hẹp trên Gold 2026) | **SỐ 2 (Faithful + ATR mở rộng)** |
| 6 | **Hoggy Engine** (`RunHoggy`) | 37 (Hoggy Scalper), 38 (Combo Scalper) | `+36..44, +50` | Fixed `$` (SL `$1.8–$2.3`, TP `$13–$21`, trail `$1.0` / `0.03–0.04%`) | **RẤT CAO** (ultra-short scalping) | **SỐ 2 (Chỉ test ATR mở rộng)** |

---

## 2. Bảng ánh xạ đầy đủ 39 Mode (0..38) & Published Panel Stats

`RemapModeExact`: `2,3,6,7,8,17,20,22,23,26 → 4`; `9,10,16,18,19,25 → 15`; `12 → 1`; `34 → 33`; `35 → 32`.

| Mode | Tên Mode | Engine(s) | Auto Smooth (`eff/bit`) | Panel WR% | Panel PF | Panel PosM% | Ghi chú cấu trúc |
|---:|---|---|---|---:|---:|---:|---|
| **0** | V2 Legacy | Core (2 ch: 1500/750) | 3 / false | 59.3 | 2.99 | 54 | Ch3 SL0.50/TP2.0, Ch4 SL0.10/TP2.0 (không lọc spread ở cond) |
| **1** | **HiWR v2** | Core (2 ch: 1500/500) | 1 / false | 81.0 | 2.05 | 74 | **Ch3: 1500 M15 SL0.50%/TP1.50%; Ch4: 500 M15 SL0.50%/TP0.40%** |
| **4** | V3 Triple v2 | Core (3 ch: 1500/750/150) | 1 / true | 68.4 | 2.22 | 69 | Ch3 SL0.85/TP4.0, Ch4 SL0.30/TP2.0, Ch5 SL0.25/TP1.0 |
| **5** | **HiWR v3** | Core (1 ch: 1500, max2) | 1 / false | 83.1 | 2.23 | 68 | Ch3: 1500 M15 SL0.50%/TP0.40%, exp 10000m, maxPend 2 |
| **11** | V3 A-Dual | Core (2 ch: H4 1500 + EvenH1 300) | 1 / false | 80.7 | 2.61 | 62 | Ch3 H4 SL0.85/TP4.0 + Ch4 Even-H1 300 SL0.85/TP2.0 |
| **13** | GOLD ALL | Core (6 ch + 1 F90 M15) | 1 / false | 82.1 | 5.21 | 79 | Đã có trong QN enum 2 (`Breakout Matrix`), chưa từng tick-test 2021–2026 |
| **14** | **F-Dual** | Core F90 (M15 + H4) | 3 / false | 91.0 | 5.79 | 81 | 2 kênh F90 1500 M15, SL0.90%/TP0.50%, maxPend 2 |
| **15** | **Combo Safe** | Core (HiWR v3 + V3 A + F90 M15 + F90 H4) | 3 / true | 86.4 | 5.48 | 77 | Đã có trong QN enum 3 (`Breakout Duo`), de-overlap + half-SL |
| **19** | *(retired→15, còn trong switch)* | Core (Long-only 3000 + Dual 2000) | — | — | — | — | Ch29 Buy-only 3000 SL0.60/TP6.0; Ch30 Dual 2000 SL1.20/TP4.0 |
| **21** | F90 Twin | Core F90 (1500 + 500 M15) | 1 / false | 89.8 | 4.46 | 79 | Cả 2 kênh gated bởi `F90SignalM15()` |
| **24** | Combo Beast | Core (V3 Triple v2 + F90 Twin) | 3 / false | 74.7 | 2.83 | 73 | 5 kênh Core |
| **27** | Combo Safe Plus | Core (như Mode 15, de-overlap riêng) | 1 / true | 86.4 | 5.96 | 80 | Candidate windows `{20,22,25,27}` |
| **28** | **Combo Reaper Plus** | Core (`F-Dual` vì `g_reaperBranch139859e=true`) + **ComboReaper (branch 0)** | 1 / true | 77.2 | 6.39 | 89 | Reaper branch 0: `slPts*0.6`, `tpPts*1.25`, không Stage 3 |
| **29** | **Combo Reaper** | **ComboReaper (branch 1)** | 1 / true | 76.8 | 5.12 | 84 | Reaper branch 1: full `slPts`/`tpPts` + Stage 3 bounce-recovery TP |
| **30** | GOLD ALL V2 | Core (`GOLD ALL`) + **ComboReaper (branch 0)** | 3 / false | 79.5 | 4.57 | 82 | Tổng hợp Core + Reaper |
| **31** | UBS Scalp C | UBS (1 grp: H1 off 2.0) | 0 / false | 69.4 | 2.42 | 77 | Fixed-$ scalper |
| **32** | UBS Scalp C Plus | UBS (3 grps + `UBSGetDailyScale`) | 0 / false | 71.1 | 2.44 | 82 | Đã có trong QN enum 1 (`Triple Pivot`) |
| **33** | G-Host Scalper | G-Host (8 slots H1 strict pivot) | 0 / false | 55.1 | 2.02 | 77 | Chưa từng backtest ở Phase 1–5 |
| **36** | **Titan Scalper** | **Titan H1 (`+54`) + Titan D1 (`+53`)** | 1 / false | 80.2 | 2.43 | 91 | Phase 5 chỉ làm nháp H1, bỏ D1 & news/session |
| **37** | Hoggy Scalper | Hoggy (10 slots H1 pivot) | 1 / false | 71.2 | 2.34 | 91 | Đã có trong QN enum 0 (`H1 Pivot Scalper`) |
| **38** | Combo Scalper | UBS (3 grps) + Titan (H1+D1) + Hoggy (10 slots) | 1 / false | 72.0 | 2.21 | 86 | Mode mặc định của Gold Beaver 5.58 |

---

## 3. Giải mã chi tiết cơ chế từng Engine

### 3.1 Core Channel Engine (`RunCoreDispatch`, lines 2067–2600 + `ManageVirtSLTPAndBE`, lines 1730–1795)
- **Entry:** Trên mỗi nến H4 mới (riêng Mode 11 Ch4 trên nến H1 chẵn), tính `buyLvl = Highest(M15, lookback)` và `sellLvl = Lowest(M15, lookback)`. Đặt Buy Stop / Sell Stop nếu `buyLvl >= Ask * (1 + slEntryStep/100)` (hoặc `sellLvl <= Bid * (1 - slEntryStep/100)`), có `extraMinDistPct * cntStop` cho lệnh thứ 2. Expiry `750–15000` phút.
- **F90 Signal Gates (`F90SignalM15` & `F90SignalH4`):**
  - `F90SignalM15`: `(M15 SMA50 <= SMA200 & dist200 <= -0.5% & M15_ATR_pct500 <= 65)` OR `(H4_ATR_pct250 <= 50 & H4_mom50 > 0.5% & H4_dist50 >= 0.4%)`.
  - `F90SignalH4`: M15 `mom10 > 0.55% & slope200 ∈ [0.058, 0.158] & dist200 >= 1.0%`, OR `mom10 > 0.456% & slope200 ∈ [0.058, 0.2] & (atrSpike >= 92% OR mom50 > 1.0%)`.
- **Exit:** SL = `entry ∓ (spread + entry * slPct/100)` (giảm nửa nếu `smoothBit && CountAtSamePrice >= 2`), TP = `entry ± entry * tpPct/100`.
- **BE_ARM (On-Tick):** Khi giá đi thuận `>= 5 * g_smoothCoeff%` (`0.1125%` khi `effSmooth ∈ {1,3}`, `0.15%` khi `effSmooth ∈ {0,2}`) → dời SL lên khóa `BE ± max(g_smoothCoeff, 0.02)%` (`+0.0225%` hoặc `+0.03%`). **Đây là lý do Core modes có WR 75–91%!**

### 3.2 Combo Reaper Engine (`InitComboReaper`, `RunComboReaper`, `ReaperManagePositions`, lines 4560–5092)
- **Entry:** Quét lịch sử M1 (`maxLook` 8.856–380.160 nến M1) tìm running-extremum pivot có tuổi `>= minAge` (1.115–4.254 nến M1 ≈ 1–3 ngày) và vượt trội liên tục `pivotWin` nến M1 trước đó (1.476–33.392 nến ≈ 1–23 ngày). Đặt Buy/Sell Stop tại `pivot ∓ p30 * ratio` (`ratio = m1Open / denom`). Có lịch quét `allowedMin` theo phút trong ngày và NFP Friday `[13:50, 16:30)` flatten.
- **7 Groups (Branch 1 = Mode 29; Branch 0 = Mode 28/30 nhân `sl*0.6, tp*1.25`, tắt Stage 3):**
  - **Grp 1** (`denom=2005`, `SL=61`, `TP=14.5`, `stg1=10→1.2`, `stg3Adv=17→7.3`, **structural M1 swing SL tightening**): High-WR, SL rộng.
  - **Grp 2** (`denom=2005`, `SL=10`, `TP=41`, `stg1=6→1.0`, `stg2=14/5.0`): Trend/breakout R:R cao, SL nhỏ thân thiện TK $10k!
  - **Grp 3** (`denom=2005`, `SL=7`, `TP=33`, `stg1=4→0.0`, `stg2=4/5.5`): SL rất gọn, R:R cao.
  - **Grp 4** (`denom=1600`, `SL=8`, `TP=49`, `stg1=6→2.0`, `stg2=13/14`, **không M1 exit**, chỉ M15 exit): SL gọn.
  - **Grp 5** (`denom=2600`, `SL=53`, `TP=9`, `stg1=3→0.8`, `stg2=6/5.7`, `stg3Adv=20→2.9`): Ultra-High-WR, SL rộng.
  - **Grp 6** (`denom=2400`, `SL=101`, `TP=8`, `stg1=4→0.8`, `stg2=8/2.0`, `stg3Adv=20→3.86`): **CẢNH BÁO TK NHỎ** (SL `$101×ratio ≈ $180` năm 2026!).
  - **Grp 7** (`denom=2600`, `SL=22.5`, `TP=14.5`, `stg1=4→0.3`, `stg2=10/5.0`): Cân bằng.
- **3 Cơ chế thoát lệnh xuất sắc của Reaper:**
  1. **M1 First-Bar Adverse Candle Exit** (trừ Grp 4): đóng ngay nếu nến M1 đầu tiên đóng ngược hướng VÀ đang lỗ.
  2. **M15 First-Bar Adverse Candle Exit**: đóng ngay nếu nến M15 đầu tiên đóng ngược hướng VÀ đang lỗ.
  3. **Stage 3 Bounce-Recovery TP** (Mode 29, Grp 1/5/6): nếu `maxAdv >= stg3Adv*ratio`, kéo TP xuống `worstAdverse + stg3Dist*ratio` để thoát sớm khi giá hồi nhẹ thay vì chịu lỗ tối đa!

### 3.3 Titan Engine (`RunTitan`, lines 3520–3835)
- **Titan H1 (`base+54`):** 64-slot H1 strict pivot (`24 newer / 26 older`, max age 141 bars), front-run trigger `lvl*0.99948` (Buy) / `lvl*1.00061` (Sell), **2-tick arming countdown**, market entry, `SL = lvl*0.999525 - 15` / `trig + 15`, M1 & M15 favourability exit (+ `$15.05` SL floor tại M1 check), TP `target = lvl*(1∓0.00045)` đóng khi `(mkt-target)*dir >= target*(0.0033 / 0.003201)`, minute-bar BE lock (`fav >= 0.13% → lock +0.0335%`), Friday `22:57` close.
- **Titan D1 (`base+53`):** Previous D1 High/Low ± `$0.98`, mỗi chiều 1 lần/ngày, lọc động lượng **64-second mid-price ring buffer** (`curMid` phải thuận chiều so với CẢ 5s trước VÀ 30s trước!), `SL = $4.0`, `TP = $51.0`, trail khi lãi `>= $1.0` với `dist = $0.8`.

### 3.4 G-Host Engine (`RunGHost`, lines 3190–3460)
- 8 slot H1 strict swing pivot (`iA` older 7–24, `iB` newer 2–20, `iC` lookback 50–200), history memory tránh lặp pivot đã khớp/hết hạn, `entryOff $1.5–$4.5`, `SL $3.0–$9.5`, `TP $11–$25`, `trailStart $0.45–$1.90`, `trailDist $0.70–$1.50`, `trailStep $0.40–$1.60`.

### 3.5 UBS Engine (`RunUBS`, lines 2700–3188) & Hoggy Engine (`RunHoggy`, lines 3840–4558)
- **UBS:** 3 group (H1 off `$2`, H1 off `$1`, M30 off `$1`), gap `>= $20`, SL `$3`, TP `$10`, trail `$0.8 × UBSGetDailyScale` (Mode 32/38 dùng `clip(prevRange / med60, 0.5, 2.0)`!), NFP Friday `[14:40, 16:00]` flatten.
- **Hoggy:** 10 slot H1 pivot (newer strict, older tie-ok), front-run `f0` (0.046%–0.064%), SL `$1.8–$2.3`, TP `$13–$21`, trail từ `$1.0` giữ `max(0.5*move, move - open*f3%)`.

---

## 4. Kiểm toán Lookahead & Hardcoded History
1. **KHÔNG có bảng mẫu lịch sử giá (khác hẳn `Iron Stops`):** 0 mảng giá quá khứ hardcode.
2. **2 bảng lịch tin tức công khai (không phải price lookahead, nhưng cần xử lý công bằng):**
   - `InitNFPUbsReaperDates()`: 79 ngày NFP (2020–2026.10.02), sau đó dùng rule Thứ Sáu đầu tháng.
   - `TITAN_NEWS_DATES[48]`: **chỉ có 2025–2027 (KHÔNG có 2021–2024!)** → trong Phase 6, tuyệt đối không dùng bảng bất đối xứng này để so sánh 2021–2026; phải test bản thuần không lọc tin VÀ bản dùng rule causal Thứ Sáu đầu tháng đồng đều cả 6 năm.
3. **Vệ sinh bar `shift=0` vs `shift=1`:** `GetHighestM15` và `UBSFindPivot` trong source gốc có chạm bar `0`; toàn bộ backtest Phase 6 bắt buộc dùng **strictly closed bars (`shift >= 1`)** + kiểm định tự động **Truncation & Future-Corruption Test**.
4. **Rủi ro overfit tham số cần kiểm tra bằng Ablation:** `F90SignalM15`/`F90SignalH4` và `ComboReaper.allowedMin` có nhiều hằng số sắc nét → bắt buộc chạy ablation bật/tắt trong Phase 6.
