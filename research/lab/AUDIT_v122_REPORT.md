# Quantum Neon v1.21 → v1.22 — Comprehensive Forensic Audit Report

> **Audit Scope:** Full line-by-line adversarial audit across all 15 MQL5 source files in `ea/QuantumNeon/` (~9,800 lines), `build.py`, and `presets/*.set`.
> **Methodology:** Multi-pass static & dynamic audit (Vòng 1: full codebase audit → Vòng 2: owning-layer fixes & low-latency refactor → Vòng 3: `GetMicrosecondCount()` latency benchmark + MT5 `Model=4` Real Ticks non-regression → Vòng 4: independent read-only subagent audit loop until `0 CRITICAL, 0 HIGH, 0 MEDIUM`).

---

## 1. Trục 1 — Ma Trận Magic Number (Toàn bộ 17 Chiến Lược, 0 Trùng Lặp)

Dải Magic dành riêng cho mỗi instance EA: `[InpMagic .. InpMagic + 95]` (`QN_MAGIC_SPAN = 95`, tối đa đang dùng `+83`). Khi gắn nhiều chart độc lập (không dùng `InpGlobalRiskCap`), khuyến nghị giãn cách `InpMagic >= 100` (ví dụ `909`, `1009`, `1109`).

| Offset | Engine | Chiến lược (Enum) | Ghi chú |
|---|---|---|---|
| `+0` | `TrendEngine.mqh` | `Trend Pullback ATR` (`12`) | 1 vị thế |
| `+2, +3, +4, +5, +12, +13, +16` | `CoreEngine.mqh` | `Breakout Matrix` (`10`) | 7 kênh |
| `+3, +4, +10, +11` | `CoreEngine.mqh` | `Breakout Duo` (`11`) | 4 kênh |
| `+3, +4, +10` | `CoreEngine.mqh` | `ComboSafe Clean` (`2`), `Flagship Trio` (`1`) | 3 kênh |
| `+12, +13` | `CoreEngine.mqh` | `HiWR v2` (`3`) | 2 kênh |
| `+3, +4, +10, +13` | `CoreEngine.mqh` | `Flagship Penta` (`0` SuperCore) | 4 kênh (`+13` dedup) |
| `+30, +31, +32` | `UbsAtrEngine.mqh` | `Flagship Penta` (`0`), `UBS-ATR Strict` (`6`), `UBS-ATR Active` (`7`) | 3 nhóm H1/H1/M30 |
| `+36..+44, +50` | `ScalpEngine.mqh` | `H1 Pivot Scalper` (`8`) | 10 slot |
| `+51` | `TitanEngine.mqh` | `Flagship Penta` (`0`), `Flagship Trio` (`1`), `Titan H1` (`5`) | 1 magic |
| `+52..+59` | `ReaperEngine.mqh` | `Flagship Penta` (`0`), `Flagship Trio` (`1`), `Reaper Safe` (`4`) | 8 sub-strategies |
| `+77` | `IronEngine.mqh` | `Iron Stops` (`13`) | 1 magic (max 3 pos) |
| `+78, +79, +80` | `ScalpEngine.mqh` | `Triple Pivot Scalper` (`9`) | 3 nhóm UBS |
| `+81` | `MultiAssetEngine.mqh` | `US Index D1 RSI(2) MR` (`14`) | 1 magic |
| `+82` | `MultiAssetEngine.mqh` | `Crypto H4 Donchian CTA` (`15`) | 1 magic |
| `+83` | `MultiAssetEngine.mqh` | `Global D1 Donchian CTA` (`16`) | 1 magic |

**Kiểm chứng xung đột trong Combo:**
- `Flagship Penta (0)`: SuperCore (`+3,+4,+10,+13`) ∩ UBS-ATR (`+30..+32`) ∩ Titan (`+51`) ∩ Reaper (`+52..+59`) = **∅ (0 trùng lặp)**.
- `Flagship Trio (1)`: ComboSafe (`+3,+4,+10`) ∩ Titan (`+51`) ∩ Reaper (`+52..+59`) = **∅ (0 trùng lặp)**.
- Toàn bộ vòng lặp `PositionsTotal()`, `OrdersTotal()`, `HistoryDealsTotal()` đều lọc cả `_Symbol` lẫn `BL_IsOwnMagic()` (hoặc dải magic riêng của từng engine) — không bao giờ đóng nhầm lệnh tay hay lệnh của EA/chart khác.

---

## 2. Danh Sách Lỗi & Điểm Nghẽn Phát Hiện Trong Vòng 1 (Deep Static & Dynamic Audit)

### 2.1 CRITICAL (8 lỗi)

| ID | File:Line (`v1.21`) | Mô tả lỗi & Tác động thực tế trên Live | Phương án sửa (`v1.22`) |
|---|---|---|---|
| **C1** | `UbsAtrEngine.mqh:179-191` | **Nới rộng SL về mức lỗ khi restart VPS:** Khi MT5 khởi động lại lúc lệnh UBS-ATR đang lãi và đã trail SL lên BE+, `firstSeen` kích hoạt lại, tính `wantSL = entry - 0.25*atrD1` (vùng lỗ) và gọi `BL_ModifySLTP` ghi đè SL đang khóa lãi! Ngoài ra `atf` bị mất snapshot ATR gốc. | Khôi phục `atf` từ opening deal `DEAL_SL` (`|entry - initSL| / 0.25`); không bao giờ nới rộng `curSL` nếu `curSL` đã ở BE+ hoặc chặt hơn `wantSL`. |
| **C2** | `UbsAtrEngine.mqh:325-330`, `CoreEngine.mqh:406`, `ReaperEngine.mqh:411-430` | **Lệch trạng thái Async Delete trên Live:** `BL_DeleteOrder(..., true)` trên Live gửi `OrderSendAsync` và luôn trả về `false`. Do đó: (a) `UbsAtrEngine` bị bỏ qua cả nến M5 (mất 5 phút) mỗi lần thay pending; (b) `CoreEngine` vẫn đếm pending hết hạn vừa gửi hủy vào `cntBuyStop/cntSellStop`, chặn đặt lệnh breakout H4 mới suốt 4 giờ; (c) `ReaperEngine` thoát vòng trim sau 1 lệnh. | `UbsAtrEngine`: đặt `g_ubsaForceRescan=true` khi async delete in-flight để thay lệnh ngay tick sau; `CoreEngine` & `ReaperEngine`: loại trừ ticket đang `BL_IsAsyncDelInFlight()` khỏi bộ đếm pending. |
| **C3** | `Exec.mqh:1066`, `Exec.mqh:1164`, `Exec.mqh:730` | **Thiếu kiểm tra `ACCOUNT_TRADE_ALLOWED`/`ACCOUNT_TRADE_EXPERT` & khóa quản lý lệnh khi sàn bật `SYMBOL_TRADE_MODE_CLOSEONLY`:** Khi sàn chuyển sang `CLOSEONLY`, `BL_TradeSessionOpen()` trả về `false` khiến `BL_ModifySLTP`, `BL_VirtManage`, `QN_CancelPendingsAtRiskCap` bị tê liệt hoàn toàn! | Thêm `BL_TradePermissionsOk(isEntry)` kiểm tra đủ 5 cờ terminal/MQL/account/connected; tách `BL_TradeCanManage(now)` cho phép `CLOSEONLY`/`LONGONLY`/`SHORTONLY` đối với mọi thao tác đóng/hủy/SL-TP. |
| **C4** | `Exec.mqh:183-218` | **Thiếu Circuit Breaker cho `TOO_MANY_REQUESTS` (10024) & bộ giới hạn tần suất request Live:** `10024` bị xếp vào `BL_IsTransientRetcode()` khiến cả 5 engine tiếp tục spam retry khi broker đang throttle, dễ bị khóa tài khoản (>2000 msg/ngày trên FTMO). | Loại `10024` khỏi transient retry; thêm exponential cooldown (`15s→30s→60s`) cho `10024`, cooldown cho `CONNECTION` (5s), `NO_MONEY` (30s entry-only), `TRADE_DISABLED` (30s entry-only); thêm Live Request Rate Guard (`45 req/phút`, `1800 req/ngày` cho non-urgent; luôn ưu tiên urgent exits; no-op trong Tester). |
| **C5** | `Quantum Neon v1.21.mq5:393-420, 567` | **Prop Firm Guard mất trạng thái khóa khi cold-start/crash:** (a) `QN_GuardLoad` gán `g_guardLoaded=true` ngay cả khi `TimeCurrent()==0` hoặc `equity==0` lúc mới mở MT5 → xóa sạch `g_lockedDay`; (b) `g_blAllowEntries` khởi tạo `true` (fail-open) trước khi nạp xong Guard; (c) `QN_GuardSave` không gọi `GlobalVariablesFlush()` → crash OS đột ngột mất trạng thái khóa. | Yêu cầu `now>0 && equity>0 && login>0 && connected` trước khi đánh dấu `g_guardLoaded`; khởi tạo `g_blAllowEntries` fail-closed khi Guard bật; gọi `GlobalVariablesFlush()` khi lưu trạng thái khẩn (`locked/stopped/day-reset`); retry `QN_FlattenAll` cả trong `OnTimer()`. |
| **C6** | `ScalpEngine.mqh:1138` | **Sai đơn vị thời gian (`datetime` giây truyền vào hàm nhận micro-giây):** `BL_InModBackoff(delTk, now)` truyền `now` (giây) thay vì `nowUs` (micro-giây) → underflow `ulong`, làm hỏng backoff hủy pending yếu của Hoggy. | Đổi sang `BL_InModBackoff(delTk, nowUs)`. |
| **C7** | `Exec.mqh:1451-1456` | **Xóa nhầm `QN_VSL_*` khi MT5 mới kết nối:** `BL_VirtRestore()` quét xóa mọi `QN_VSL_*` ngay trên tick đầu tiên sau khi `TERMINAL_CONNECTED` bật, trước khi danh sách vị thế từ broker kịp đồng bộ xong. | Yêu cầu `login>0 && bid>0 && connected`; tách việc dọn dẹp `QN_VSL_*` cũ sang `BL_VirtSweepStalePersist()` trong `OnTimer()` sau khi kết nối ổn định ≥15 giây. |
| **C8** | `Quantum Neon v1.21.mq5:836-864` (P1/P2/P4) | **Điểm nghẽn hiệu năng nóng `OnTick()` (Flagship Penta):** Trên MỖI tick (175M tick/năm), EA gọi `QN_SuCestDayKey()` → `TimeTradeServer()+TimeGMT()+2×TimeToStruct()+DST`, 6× `SymbolInfoTick/Double`, 7× vòng lặp `PositionsTotal()`, 3× `OrdersTotal()`, 2× `iTime(H1)` và `BL_NewsRefresh()` ngay trên `OnTick()`. | Kiến trúc Single-Pass Tick Snapshot (`SQnTickSnap`), O(1) hour-cached `QN_SuToUtc`/`QN_SuCestDayKey`, O(1) `QN_BarTimeCached`, cache static specs & `MQL_TESTER`, tách tầng ưu tiên Tier 1→2 trên `OnTick()` và đẩy 100% `BL_NewsRefresh` + UI sang `OnTimer()`. |

### 2.2 HIGH (9 lỗi)

| ID | File:Line (`v1.21`) | Mô tả lỗi | Phương án sửa (`v1.22`) |
|---|---|---|---|
| **H1** | `UbsAtrEngine.mqh:236-242` | **Đóng băng 24h sau cold-start:** Nếu tick #1 chưa đủ lịch sử M5 (`g_dvolReady==false`), `g_ubsaCtxDay` vẫn bị gán bằng `dayNow` với `g_ubsaCtxOk=false` → UBS-ATR nghỉ giao dịch suốt phần còn lại của ngày. | Chỉ gán `g_ubsaCtxDay = dayNow` khi `g_ubsaCtxOk == true`, tự tính lại ngay khi `g_dvolReady` sẵn sàng. |
| **H2** | `ReaperEngine.mqh:343-348` | **Mất 1 giờ H1 sau cold-start:** `g_rpLastH1Bar = h1T` được gán TRƯỚC khi `QN_RpSyncM1()` thành công → nếu M1 chưa tải xong ở tick đầu, Reaper bỏ lỡ cả nến H1. | Chuyển `g_rpLastH1Bar = h1T` xuống SAU `if(!g_rpReady) return;` (kèm throttle 5s khi chờ sync M1). |
| **H3** | `ReaperEngine.mqh:236-288`, `StratUtil.mqh:295-372`, `TitanEngine.mqh:183-194` | **Mất MFE / entry-ATR / `g_titLockArmedTk` sau restart VPS:** Khi restart giữa lệnh đang mở, Reaper mất `g_rpPosMfav`, `QN_SuTrailTick` (Iron/Crypto CTA) mất `g_suTrMfe` và đọc ATR hiện tại thay vì ATR lúc vào, Titan mất cờ `g_titLockArmedTk`. Ngoài ra nếu `BL_ClosePosition` trong `QN_SuTrailTick` lỗi sẽ phải chờ 5 phút. | Khôi phục MFE từ lịch sử M1/M5 kể từ `POSITION_TIME` (chỉ chạy 1 lần khi nhận vị thế cũ `now-posTime > 60/300s`); khôi phục ATR tại bar vào lệnh; gắn `BL_ForceVirtSL` khi `QN_SuTrailTick` close lỗi. |
| **H4** | `TrendEngine.mqh:236-245` | **Sai `g_trRisk` sau restart nếu SL đã về BE:** `QN_TrendSync()` tính risk từ `POSITION_SL` hiện tại thay vì `DEAL_SL` lúc mở lệnh → `rMult` sai lệch khi SL đã dời về BE. | Khôi phục `initSl` từ `HistorySelectByPosition` → `DEAL_SL` trước khi fallback sang `POSITION_SL`. |
| **H5** | `MultiAssetEngine.mqh:170-237` | **Mất cooldown 24h/48h sau restart & hủy tín hiệu khi lỗi transient:** `g_maLastEntry` về 0 khi restart; `g_maLastBar = bar0` gán ngay cả khi `BL_SendMarket` lỗi transient. | Quét lịch sử deal 72h trong `QN_MaInit` (live) để khôi phục `g_maLastEntry`; chỉ khóa `g_maLastBar` khi thành công hoặc lỗi non-transient / vượt 5 lần thử. |
| **H6** | `Exec.mqh:631`, `Exec.mqh:1848` | **Cold-start `g_blLotMax == 0` khóa vĩnh viễn mọi lệnh:** Nếu `SymbolInfoDouble` trả về `0` ở tick đầu startup, `g_blLotMax` giữ nguyên `0` và kẹp mọi lot về `0.0`. | Tách `BL_RefreshStaticSpecs()`, tự thử lại mỗi 1s nếu spec bằng 0; bảo vệ `if(g_blLotMax > 0.0 && lot > g_blLotMax)`. |
| **H7** | `Exec.mqh:1686, 1236, 1796` | **Cảnh báo giả `retcode=3(ERR_3)` & `10013(INVALID)` dưới độ trễ 100ms/Random + lỗi `DONE_PARTIAL` trong `BL_ClosePosition`:** Khi lệnh đóng/khớp trong lúc trễ 100ms, `BL_ModifySLTP`/`BL_DeleteOrder` ghi log lỗi giả; `BL_ClosePosition` không đọc lại `vol` còn dư khi partial close và không tự xoay `type_filling` khi `INVALID_FILL`. | Kiểm tra `!PositionSelectByTicket`/`!OrderSelect` ngay sau `OrderSend` fail; xử lý `POSITION_CLOSED`; đọc lại `vol` mỗi vòng retry (tối đa 3 lần khi `urgent`); tự refresh filling mode khi `INVALID_FILL`. |
| **H8** | `Quantum Neon v1.21.mq5` (FTMO Weekend Holding) | **Giữ lệnh qua cuối tuần trên Preset FTMO:** Kiểm toán deals `v121_prop_ftmo_10k_d100_report.htm` xác nhận `Flagship Penta` giữ vị thế qua **4 cuối tuần** (tối đa 2 vị thế mở; `Personal` 7 cuối tuần; `Trio` 4 cuối tuần) — vi phạm quy tắc FTMO Standard Funded. | Bổ sung `input bool InpWeekendClose = false` (tự động nhận diện giờ đóng cửa thứ 6 qua `SymbolInfoSessionTrade`, bỏ qua crypto 24/7): ngưng vào lệnh trước 30 phút & đóng sạch trước 15 phút. Mặc định `false` (0 ảnh hưởng Personal); kiểm định A/B cho `Prop_FTMO.set`. |
| **H9** | `Exec.mqh` / 13 vị trí | **Hardcode magic span `+ 95` phân tán 13 chỗ & `BL_CoreTickProtect` quét cả `+0..+1`:** Dễ lệch khi bảo trì. | Gom về `#define QN_MAGIC_SPAN 95` + `BL_IsOwnMagic()`; thu hẹp `BL_CoreTickProtect` về `+2..+20`. |

### 2.3 MEDIUM (8 lỗi)

| ID | File:Line (`v1.21`) | Mô tả lỗi | Phương án sửa (`v1.22`) |
|---|---|---|---|
| **M1** | `CoreEngine.mqh:51, 360-380` | `g_chRetrySide` chỉ lưu 1 chiều (`0` hoặc `1`) → nếu cả Buy và Sell cùng lỗi transient trên nến H4 mới, chiều Sell bị bỏ rơi. | Chuyển sang bitmask (`1=buy, 2=sell, 3=both`). |
| **M2** | `TitanEngine.mqh:133, 168-265` | (a) `g_titSeeded=true` gán ngay cả khi H1 chưa đủ nến; (b) sau giờ cắt thứ 6 (`friCut`), Titan đóng vị thế nhưng không chặn mở lệnh mới ngay tick sau. | Chỉ set `g_titSeeded=true` khi đủ `TITAN_N_NEWER+TITAN_N_OLDER+10` nến H1; chặn mở mới sau `friCut` ngày thứ 6. |
| **M3** | `DailyVol.mqh:109-139` | Sau khi mất kết nối nhiều nến M5, `QN_DvolUpdate` chỉ cập nhật nến M5 shift 1 và bỏ sót các nến M5 ở giữa. | Backfill tối đa 500 nến M5 đóng bị bỏ sót khi `curT - g_dvolLastM5 > 300`. |
| **M4** | `Exec.mqh:633-637, 1859` | `g_blLotDigits` chỉ hỗ trợ tối đa 3 chữ số thập phân (lỗi trên broker crypto `step=0.0001`); `BL_LotForOrder` không chặn `riskPct <= 0 || base <= 0` trước khi ép lên `g_blLotMin`. | Tính `g_blLotDigits` động theo `g_blLotStep` (tới 8 chữ số); trả về `0.0` khi `riskPct <= 0 || base <= 0`. |
| **M5** | `ReaperEngine.mqh:269`, `UbsAtrEngine.mqh:204` | Không so sánh với `BL_VirtGetSL(tk)` → gọi lặp lại `BL_ModifySLTP` mỗi tick trong khi Virtual SL đã giữ đúng mức giá đó. | So sánh mục tiêu SL với `effSL = max/min(curSL, virtSL)`. |
| **M6** | `Dash.mqh:358` | `CalcStateHash()` chỉ băm `s.statusKind`, không băm chuỗi `s.status` → chuyển đổi `"NEWS"` ↔ `"LOCKED"` (cùng `statusKind=1`) bị kẹt hiển thị cũ. | Băm thêm `s.status` và `s.lotInfo`. |
| **M7** | `SignalFx.mqh:168-255` | Khi `sig` đổi, cập nhật lại `ObjectSet*` cho toàn bộ HLINE/LABEL/BG/SEG/ARROW dù thuộc tính từng object không đổi. | Bổ sung cache theo slot (Dirty-Flag Diffing) chỉ gọi `ObjectSet*`/`ObjectMove` khi giá trị thực sự đổi. |
| **M8** | `Exec.mqh` / các engine | `BL_MoneyOk()` bị gọi dư thừa sau `BL_LotForOrder()` ở chế độ Risk% (vì `BL_MarginCapLot` đã tính margin cộng dồn cùng chiều); `g_virtDelQueue` có thể tràn nếu >64 slot đóng liên tiếp trước khi flush. | Bỏ gọi `BL_MoneyOk()` dư ở chế độ Risk%; dọn stale `QN_VSL_*` định kỳ trong `OnTimer()`. |

### 2.4 LOW (4 lỗi)

| ID | File:Line (`v1.21`) | Mô tả lỗi | Phương án sửa (`v1.22`) |
|---|---|---|---|
| **L1** | `TrendEngine.mqh:103`, `IronEngine.mqh:90`, `MultiAssetEngine.mqh:70`, `Quantum Neon v1.21.mq5:587` | Partial-init handle/array leak nếu một handle tạo thất bại giữa chừng; `QN_TrendDeinit()` không reset handle về `INVALID_HANDLE`. | Gọi `*Deinit()` trên mọi nhánh `INIT_FAILED`; reset toàn bộ handle về `INVALID_HANDLE`. |
| **L2** | `Dash.mqh:860` | `Clear()` không giải phóng `m_av[]` và `m_avSm[]`. | Gọi `ArrayFree(m_av); ArrayFree(m_avSm);`. |
| **L3** | `ScalpEngine.mqh:1388-1399, 1529`, `CoreEngine.mqh:336` | UBS dùng `NormalizeDouble(..., g_blDigits)` thay vì `BL_NormPrice(...)`; F90 lot dùng `NormalizeDouble(..., 8)` thay vì `g_blLotDigits`. | Chuẩn hóa về `BL_NormPrice(...)` và `g_blLotDigits`. |
| **L4** | `NewsFilter.mqh:79-89`, `Quantum Neon v1.21.mq5:811, 871` | Dead helper `BL_NewsAddWindow`; `HistoryDealSelect` gọi lặp trong `OnTradeTransaction`; `OnChartEvent` xử lý khi UI tắt. | Xóa dead code; gate `OnChartEvent` khi UI tắt; bỏ lặp `HistoryDealSelect`. |

---

## 3. Benchmark Hiệu Năng `OnTick()` & UI (`v1.21` BEFORE vs `v1.22` AFTER)

Đo thực tế trên MT5 Strategy Tester CLI (`Model=4` Real Ticks, `XAUUSD+`, `M15`, `2026.01.02 → 2026.02.01`, **14,476,500 real ticks**, `Flagship Penta` 5 động cơ đồng thời, `$10,000`, `100 ms`) bằng histogram `GetMicrosecondCount()` không cấp phát bộ nhớ (`research/lab/phase8/scripts/v122_bench_latency.py`):

| Phiên bản | Chế độ UI | Số tick | `Avg µs` | `p50 µs` | `p95 µs` | `p99 µs` | `Max µs` *(cold-start)* | Wall time (1 tháng) | `OnTimer` `QN_UpdateDash()` |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **`v1.21` (BEFORE)** | `Dash=OFF, Sig=OFF` | 14,476,500 | `0.696` | `1` | `2` | `2` | `90,316` | `28.52s` | — |
| **`v1.21` (BEFORE)** | `Dash=ON, Sig=ON` | 14,476,500 | `0.687` | `1` | `2` | `2` | `90,403` | `28.45s` | — |
| **`v1.22` (AFTER)** | `Dash=OFF, Sig=OFF` | 14,476,500 | **`0.437` (−37.2%)** | **`0` (<1 µs)** | **`1` (−50%)** | `2` | `90,305` | **`24.57s` (−13.8%)** | **`0.000 µs`** |
| **`v1.22` (AFTER)** | `Dash=ON, Sig=ON` | 14,476,500 | **`0.436` (−36.5%)** | **`0` (<1 µs)** | **`1` (−50%)** | `2` | `92,274` | **`25.43s` (−10.6%)** | **`0.946 µs`** |

**Tốc độ Backtest cả năm 2026 (`175,001,096` real ticks, `Flagship Penta`):**
- `Personal $10k (100ms)`: `212s` (`v1.21`) → **`169s` (`v1.22`, nhanh hơn 20.3%)**.
- `Prop_FTMO $10k (100ms)`: `204s` (`v1.21`) → **`151–156s` (`v1.22`, nhanh hơn 23.5–26.0%)**.
- `Prop_FTMO $10k (Random)`: `210s` (`v1.21`) → **`155s` (`v1.22`, nhanh hơn 26.2%)**.

**Đánh giá tắt Dashboard & Signals trên Live VPS (`InpShowDashboard=false` & `InpShowSignals=false`):**
- Trên đường nóng **`OnTick()`**: **0.000 µs** chênh lệch (`0.437 µs` vs `0.436 µs`) vì 100% Dashboard và Chart Signals đã tách hẳn sang `OnTimer()` (tần suất 1.5s–3.0s, tự hoãn khi có lệnh in-flight / tick burst / Virtual SL sát giá).
- Trên **`OnTimer()` (Live VPS)**: tắt cả 2 cờ giúp bỏ qua 100% `QN_UpdateDash()` (`0.946 µs/lần`), bỏ qua cấp phát BMP/CCanvas (~650 KB RAM) và toàn bộ lệnh GDI/Chart Object (`ChartRedraw`), đạt **`0.000 µs` overhead đồ họa**. Khuyến nghị giữ `true` khi quan sát trên máy cá nhân và có thể đặt `false` trên VPS chạy nhiều chart đồng thời để tiết kiệm CPU/RAM terminal.

---

## 4. Kiểm Chứng Non-Regression MT5 (`Model=4` Real Ticks, `2026.01.02 → 2026.12.24`)

Biên dịch **`Quantum Neon v1.22.mq5`: `0 errors, 0 warnings`**. Toàn bộ log chi tiết lưu tại `research/lab/phase8/results/v122_mt5_verify.txt`.

| Kịch bản | Symbol / Delay | `v1.21` (Trades / Net / PF / EqDD / Warns) | `v1.22` (Trades / Net / PF / EqDD / Warns) | Weekends Held | Wall (`v1.21 → v1.22`) | Kết luận |
|---|---|---|---|---:|---|---|
| `Personal_MaxProfit` `$1k` | `XAUUSD+` `100ms` | `948` / `+$6,745.92` / `2.91` / `8.38%` / `3w` | **`948` / `+$6,745.92` / `2.91` / `8.38%` / `1w`** | 7 | `207s → 170s` | **100% Exact Parity** |
| `Personal_MaxProfit` `$10k` | `XAUUSD+` `100ms` | `948` / `+$45,242.40` / `2.72` / `9.60%` / `3w` | **`948` / `+$45,242.40` / `2.72` / `9.60%` / `1w`** | 7 | `212s → 169s` | **100% Exact Parity** |
| `Personal_MaxProfit` `$10k` | `XAUUSD+` `Random` | `947` / `+$39,339` / `2.29` / `9.41%` / `44w` | **`948` / `+$37,109.20` / `2.25` / `9.42%` / `10w`** | 7 | `167s` | **−77% Warns, 0 Crit** |
| `Prop_FTMO` `$10k` (`wk0`) | `XAUUSD+` `100ms` | `758` / `+$4,064.62` / `3.04` / `2.55%` / `10w` | **`759` / `+$4,086.86` / `3.05` / `2.55%` / `1w`** | 4 | `204s → 156s` | **+0.22% Better, −90% Warns** |
| **`Prop_FTMO` `$10k` (`wk1` ★)** | `XAUUSD+` `100ms` | *(FTMO Standard: 4 weekend breaches)* | **`737` / `+$3,704.69 (+37.05%)` / `2.96` / `2.55%` / `0w`** | **0** | **`151s`** | **0 Weekends, 0/0 Errors, LR 0.99** |
| **`Prop_FTMO` `$10k` (`wk1` ★)** | `XAUUSD+` `Random` | `854` / `+$4,496.16` / `2.53` / `2.87%` / `50w` | **`827` / `+$4,314.81 (+43.15%)` / `2.56` / `2.66%` / `9w`** | **0** | `210s → 155s` | **Better PF/DD, −82% Warns** |
| **`Prop_FTMO` `$25k` (`wk1` ★)** | `XAUUSD+` `100ms` | `758` / `+$10,990.79` / `2.87` / `2.56%` / `10w` | **`737` / `+$9,772.59 (+39.09%)` / `2.74` / `2.48%` / `0w`** | **0** | `205s → 150s` | **Lower EqDD, 0/0 Errors** |
| `Flagship Trio` `$10k` | `XAUUSD+` `100ms` | `472` / `+$16,697` / `3.36` / `6.00%` / `10w` | **`477` / `+$17,072.07` / `3.41` / `6.00%` / `0w`** | 4 | `132s` | **+$375 Better, 0/0 Errors** |
| `Flagship Trio` `$10k` | `XAUUSD+` `Random` | `522` / `+$18,511` / `2.64` / `8.46%` / `17w` | **`526` / `+$18,923.06` / `2.73` / `8.08%` / `8w`** | 6 | `139s` | **Better PF/DD, −53% Warns** |
| `Iron Stops` `$10k` | `XAUUSD+` `100ms` | `84` / `+$2,431.65` / `1.51` / `7.95%` / `0w` | **`84` / `+$2,431.65` / `1.51` / `7.95%` / `0w`** | 14 | `73s` | **100% Exact Parity** |
| `Iron Stops` `$10k` | `XAUUSD+` `Random` | `85` / `+$2,168` / `1.45` / `8.11%` / `0w` | **`85` / `+$2,100.64` / `1.43` / `8.16%` / `0w`** | 14 | `74s` | **Parity, 0/0 Errors** |
| `BTCUSD H4 CTA` `$10k` | `BTCUSD` `100ms` | `45` / `+$528.26` / `1.25` / `8.37%` / `0w` | **`45` / `+$528.26` / `1.25` / `8.37%` / `0w`** | 19 | `39s` | **100% Exact Parity** |
| `BTCUSD H4 CTA` `$10k` | `BTCUSD` `Random` | `45` / `+$515` / `1.24` / `8.41%` / `0w` | **`45` / `+$528.29` / `1.25` / `8.20%` / `0w`** | 19 | `37s` | **Better Parity, 0/0 Errors** |
| *Stress: Guard Breach* | `XAUUSD+` `01/2026` | *(Daily 0.5% / MaxDD 1.5%)* | **`18` trades, `dayLockHits=2`, `stopped=1`, `0/0` err** | 0 | `15s` | **PASS (Flatten + Lock + Stop)** |
| *Smoke: H1 Pivot Scalper* | `XAUUSD+` `01/2026` | *(Verifies `ScalpEngine` µs backoff fix)* | **`33` trades, `+$1,178.63`, PF `1.84`, `0/0` err** | 0 | `17s` | **PASS (0/0 Errors)** |

*(★ `QuantumNeon_Prop_FTMO.set` bật `InpWeekendClose=true` để đạt chuẩn cả FTMO Standard lẫn FTMO Swing (`WeekendsHeld=0`); tài khoản FTMO Swing có thể tùy chọn đặt `InpWeekendClose=false` để lấy thêm `+3.8%`/năm.)*

---

## 5. Vòng 4 — Independent Read-Only Subagent Adversarial Audit

1. **Pass 1 (`AUDIT_SUMMARY: CRITICAL=0 HIGH=0 MEDIUM=4 LOW=3`):**
   Subagent kiểm toán độc lập phát hiện thêm 4 điểm `MEDIUM` và 3 điểm `LOW` tinh vi trên `git diff`:
   - **M-R1 (`StratUtil.mqh`):** `QN_BarTimeCached` cho H4/D1 cache theo bucket 1 giờ → thu hẹp xuống **60 giây** (`(long)now / 60L`) để tự phục hồi ngay khi Live sync lag hoặc broker rollover lệch phút `:00`.
   - **M-R2 (`Quantum Neon v1.22.mq5`):** `OnTimer()` gọi `BL_CoreHeartbeat()` trước khi làm mới `QN_GuardUpdate()` → bổ sung `QN_GuardUpdate(now, eqT)` ngay đầu `OnTimer()`.
   - **M-R3 (`Exec.mqh`):** Luồng Live async chưa xoay `g_blFilling` khi dính `TRADE_RETCODE_INVALID_FILL` → tích hợp `BL_RotateFillingMode()` thẳng vào `BL_NoteRetcode()`.
   - **M-R4 (`StratUtil.mqh`):** `QN_SuObservedOffsetSec()` / `QN_SuServerBaseOffsetSec()` có thể đo lệch `TimeTradeServer - TimeGMT` lúc terminal mất kết nối → kiểm tra `TERMINAL_CONNECTED` và không khóa `lastCalc` khi mất kết nối/lỗi đồng hồ.
   - **L-R5 (`Exec.mqh`):** `BL_ForceVirtSL` và `BL_ShouldDeferTighten` gọi thêm `BL_SnapInvalidate()` khi cập nhật `g_virtSL[slot]`.
   - **L-R6 (`StratUtil.mqh`):** `QN_SuCestDayKey` thu hẹp bucket cache xuống **15 phút** (`(long)serverTime / 900L`) hỗ trợ mọi broker offset phần tư giờ.
   - **L-R7 (`MultiAssetEngine.mqh`):** `QN_MaRestoreCooldown()` chạy lazy qua cờ `g_maCdRestored` trong `QN_MaTick()` cho đến khi `TERMINAL_CONNECTED`.
2. **Pass 2 (`AUDIT_SUMMARY: CRITICAL=0 HIGH=0 MEDIUM=0 LOW=0`):**
   Sau khi vá đủ 7/7 điểm, biên dịch lại **`0 errors, 0 warnings`** và chạy lại benchmark cuối cùng (`0.436–0.437 µs/tick`) + stress tests, subagent đọc trực tiếp mã nguồn đã sửa và xác nhận **7/7 bản vá đạt chuẩn, 0 regression, sẵn sàng Production**.
