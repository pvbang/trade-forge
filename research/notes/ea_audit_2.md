# Audit `ea/` — Batch 2

Nguồn: `D:\coding\ea\trade-forge\ea\` (chỉ đọc, không sửa). Ghi chú: nhiều file dùng `#property strict` kiểu MQL4 (bị bỏ qua/tương thích ở MQL5), không ảnh hưởng logic.

### Account_DD_Statistics_Dashboard_4.mq5
**Mục đích / logic chính**: Indicator (không đặt lệnh) thống kê DD/equity theo ngày/tháng/năm/symbol/magic, dựng lại balance curve từ deal lịch sử, lưu CSV và panel nhiều trang.
**Phần kỹ thuật đáng học**:
- Quét lịch sử một lần khi init, sắp xếp deal, tái tạo curve + thống kê (`Account_DD_Statistics_Dashboard_4.mq5:1338-1384`).
- Quét tăng dần theo `HistoryRescanBufferHours` + chống trùng bằng ticket sorted (`:1386-1423`, `:638-680`).
- Equity sampling có chặn bộ nhớ, ghi bớt nửa cũ ra file (`:1612-1634`).
- Lưu/đọc CSV tách phần equity DD không tái tạo được từ history (`:2037-2074`, `:2328-2396`); tự ghi chú giới hạn "Historical DD là balance DD, không phải equity DD quá khứ" (`:22-23`).
**Lỗi / thiếu sót / rủi ro**:
- `HistorySelect(from=0,...)` toàn bộ lịch sử khi `LoadAllAvailableHistory=true` → rất chậm/tốn RAM trên tài khoản lớn (`:1341-1355`).
- `g_fileDirty` bật mỗi khi maxDD tăng; `SaveAllData` ghi 7 file CSV mỗi `FileSaveIntervalSeconds` (min 5s) → I/O định kỳ (`:1673-1679`, `:2328-2341`, tail OnTimer).
- Offset server→UTC tính 1 lần lúc init từ `TimeGMT()-TimeCurrent()`; DST/đổi offset giữa chạy không cập nhật (`:56-63`, `:426`).
- Max DD ngày chỉ lấy mẫu floating loss mỗi 1s (`EventSetTimer(1)`), không bắt được spike trong giây; `OnTradeTransaction` không được MT5 gọi với indicator (file tự ghi chú, `tail`).
- `g_tickets` giữ toàn bộ ticket trong RAM không prune (`:638-680`).
**Đánh giá dùng lại được / không**: Dùng được làm tham chiếu cho panel subwindow + bucketing ngày + persist CSV; không nên copy phần scan toàn bộ history khi chạy live lâu dài.

### Alox Ventures Algos.mq5
**Mục đích / logic chính**: EA breakout dạng lưới stop-order quanh pivot H1 (9 "strategy" slot magic 1..15) + chế độ Extreme; có news/NFP/fakeout filter, trailing HL, break-even, virtual expiry, prop deltas. Source ghi chú là bản map lại từ `.text` binary.
**Phần kỹ thuật đáng học**:
- Chọn filling theo symbol (`:157`), `RoundVolume` clamp min/max/step + tự suy digits (`:240-250`).
- Risk sizing bằng `OrderCalcProfit` trên SL thực, có `MarginOK` bằng `OrderCalcMargin` (`:252-274`).
- `IsPivot`/`FindLevel` chỉ dùng bar đã đóng (start ≥ newer+1), lọc breach + confirmation fakeout (`:408-502`).
- Pivot stop-order book + chống trùng theo tolerance, chống trùng twin giữa các leg (`:393-405`, `:454-459`, `:505-540`).
- Virtual expiry (xóa order theo `ORDER_TIME_SETUP + lifetimeHours`) và HL trailing chỉ đọc bar đã đóng (`:678-704`, `:723-752`); retcode được log (`:533-539`).
**Lỗi / thiếu sót / rủi ro**:
- Hardcode nặng cho vàng: `Scale() = close/4500` clamp 0.75..1.25 (`:302-313`), `standardTarget=4900`, weights/offsets arrays (`:91-96`), legs table (`:554-562`).
- NFP window suy ra thứ Sáu đầu tháng bằng công thức lịch + giờ cứng 12:40/13:40 (`:288-300`), không đúng khi NFP bị dời.
- `SetupChart` set hàng loạt chart property cứng (`:134-143`); `DrawBrand` đổi Tên quảng cáo (`:112-132`).
- `FindLevel` quét lặp O(depth × bars) mỗi lần scan và cho từng leg (`:463-502`, `:578-610`); `Submit` không kiểm tra `trade.BuyStop` có bị stop-level reject ngoài `gap` chung (`:512-526`).
- `Enabled()` còn nhánh `TwoStrategies` rơi vào default `index<2` (không dùng?) (`:202-229`).
**Đánh giá dùng lại được / không**: Học được pattern sizing/margin/stop-order book/virtual expiry; không nên reuse trực tiếp vì bám vàng + bảng hệ số rời rạc.

### Arasaka.mq5
**Mục đích / logic chính**: EA XAUUSD 19 "AR" strategy (magic 2077+leg): breakout stop-order quanh swing H1/H4/D1, kênh M15, trailing đa chế độ, news filter tĩnh, daily DD kill-switch, panel Canvas.
**Phần kỹ thuật đáng học**:
- Quản lý vị thế sắp xếp theo (magic, side) ổn định, có virtual target chốt 25% excursion (`:488-559`, `:421-444`).
- `reconcile` sắp xếp pending theo khoảng cách tới giá, dọn order xa nhất trước khi đặt gần, chống twin/overlap và giới hạn margin (`:560-632`).
- `recheckVolume` định kỳ thay order khi balance đổi lot; `clearLevels` theo session close; `propose` tránh trùng giá đã fill (`:637-667`, `:261-294`, `:275-294`).
- Chống slippage fill: siết SL theo giá fill thực (`:537-541`); trailing scale theo `dayOpen/referenceGold` (`:516-557`).
**Lỗi / thiếu sót / rủi ro**:
- Hardcode toàn bộ tham số strategy (swings 9 bộ, channel lookback/distance, news tables 2023-2027) — rất khó generalize/overfit (`:112-205`, `:391-393`); chính comment còn ghi "AR13-15 under verification" (`:405`).
- Giả định vàng: `scale=dayOpen/referenceGold` (`:299`, `:346`, `:522`), `lots()` `NormalizeDouble(...,8)` không theo step digits (`:249-252`).
- `checkCalendar` static table hết hạn sau 2027 và giả định offset NY theo broker tester (`:455-485`); news chỉ bật/tắt theo bảng.
- Panel vẽ lại 1 Hz với Canvas khá nặng (`:754-801`, `:858-859`); `OnTick` sort/reconcile mỗi tick.
- `lots()` dùng `quote.ask` có thể stale/0 nếu chưa `SymbolInfoTick` thành công.
**Đánh giá dùng lại được / không**: Ý tưởng reconcile/twin-guard/virtual target tốt; code bám XAUUSD + bảng tĩnh nên không reuse trực tiếp.

### EA Black Dragon MT5 13.0.mq5
**Mục đích / logic chính**: Grid/martingale 2 chiều (RSI 50 + Stochastic tùy chọn), basket TP/SL/Trailing theo giá trung bình, panel điều khiển, news scrape Investing, overlap đóng cặp đầu/cuối.
**Phần kỹ thuật đáng học**:
- Phát hiện filling đúng thứ tự FOK→IOC→RETURN (`:1022-1023`), `OrderCheck` + retry 3 lần có kiểm retcode (`:339-368`).
- `LimitVolume` tôn trọng `SYMBOL_VOLUME_LIMIT` + đang dùng (`:322-337`).
- Basket average điều chỉnh swap; TP/SL/trail virtual hoặc broker (`:138-178`, `:425-471`).
- Panel state lưu/đọc file (`:507-551`); news gate tách khỏi quản lý lệnh (`:966-1005`).
**Lỗi / thiếu sót / rủi ro**:
- Martingale nhân lot `Martin_=1.5`, tối đa 10 lệnh/mỗi chiều, không giới hạn tổng rủi ro (`:39-45`, `:420-422`).
- `ApplyVirtualExits` trailing chỉ đóng khi giá nằm trong dải `[stop-100pt, stop]`; gap vượt quá 100pt sẽ **không bao giờ** đóng virtual trail (`:434-437`).
- Basket SL lấy từ giá lệnh đầu `items[0].price`, không phải average, lệch khi grid (`:147`).
- `ApplyBrokerStops` không kiểm `SYMBOL_TRADE_STOPS_LEVEL/FREEZE`, chỉ Normalize (`:440-471`); `OpenPosition` bỏ qua kết quả `LimitVolume` < min? (`:339-341`).
- News scrape HTML `investing.com` + scrape giờ từ `worldtimeserver`, phụ thuộc layout web, không bật trong tester (`:932-964`, `:967-969`); cần thêm 2 URL WebRequest.
- `UpdateSignals` tiêu thụ bar khi `CopyBuffer` lỗi (`:371-386`); panel `Sleep(300)` trong sự kiện chart (`:762-783`); `DrawClosedProfit` có thể vẽ tại `closePrice=-1` (`:260-303`, `:694-701`).
**Đánh giá dùng lại được / không**: Có vài helper đáng dùng (LimitVolume, filling detect, basket level); logic martingale + virtual trail lỗi gap nên không khuyến nghị.

### Ghost Scalper By Miền đông nước ấn.mq5
**Mục đích / logic chính**: 4 lane (Ghost A-D) đặt pending stop quanh swing/breakout M15, có signal-source cache, size theo Fixed/Risk%/Risk-per-balance, trailing/BE, news risk reduction, dashboard; code rất lớn kiểu khôi phục/obfuscate, tối ưu cho backtest.
**Phần kỹ thuật đáng học**:
- Chọn filling đúng theo symbol (`Ghost Scalper By Miền đông nước ấn.mq5:1951`, `:2703`); kiểm stop-level trước khi đặt (`:2138`, `:2471`).
- Sizing risk bằng `OrderCalcProfit`, giảm lot theo tin tức (`:2100-2125`); kiểm retcode DONE/PLACED (`:1952-1953`).
- Cache series H1/M15/M5 trong RAM cho tester (`:166-206`), seed-scan cache theo nến M15 (`~2160+`); swing xác nhận không dùng shift 0 (`:1210-1226`, `:1409-1423`).
- Encode `signal_time` vào comment/order map (`:667-671`, `OnTradeTransaction` cuối file); hash map ticket→slot (`:311-346`).
**Lỗi / thiếu sót / rủi ro**:
- **News filter bị tắt trong tester** (`if(... || g_in_tester) return 1.0;`, `:2100-2102`) → backtest không phản ánh live khi bật news.
- Logic cực nặng: ~80 hàm cấu hình switch theo lane, khó bảo trì/kiểm chứng; nhiều cache chỉ bật trong tester (`:165-207`, `~2700 OnInit`) → khác đường code live.
- Nhiều tham số hành vi hardcode theo lane (weekday mask, capacity, cooldown, expiry) (`:644-880`).
- Không đặt SL/TP qua broker mặc định? Pending có SL/TP (`PendingInitialProtection` gọi ở `:1941`); trailing modify không kiểm retcode (`:2464-2495`).
- `Sleep`/sync? chủ yếu OrderSend đồng bộ; không thấy retcode modify check.
**Đánh giá dùng lại được / không**: Tham chiếu tốt cho kỹ thuật tối ưu tester + stop-level + risk sizing; quá khổ và coupling nên không reuse trực tiếp.

### Hedgehog v1.0 (2).mq5
**Mục đích / logic chính**: EA XAUUSD pivot-breakout nhiều khung (5 nhóm, tối đa 3-5 lệnh mỗi nhóm) + news filter + Friday close + dashboard; file chính gọn, logic nằm ở include.
**Phần kỹ thuật đáng học**:
- Validate tham số đầu vào chặt trong `OnInit` (`Hedgehog v1.0 (2).mq5:66-75`); chuẩn hóa giá trị point/tick/digits (`:81-84`).
- Gọi `ManagePositions` trước khi gate entry, signal theo bar mới (`:100-124`).
**Lỗi / thiếu sót / rủi ro**:
- **Thiếu toàn bộ include**: `SignalSettings.mqh`, `News.mqh`, `Panel.mqh`, `Orders.mqh`, `Positions.mqh` không có trong repo → **không compile được** (`:46`, `:61-64`); các hàm `settings[]`, `BrokerGap()`, `ScanPivot()`, `RecordDeal()` chưa định nghĩa.
- Hardcode bảng `referenceOpen`, `maximumOrders`, `spacing`, `periods`, `lifetimeHours` cho 5 nhóm (`:53-57`); nhận diện vàng bằng substring `XAU/GOLD` (`:77-80`).
- State lưu GlobalVariable theo login+symbol+magic (`:88`), news dùng WebRequest backup (`:37-39`) phụ thuộc URL ngoài.
**Đánh giá dùng lại được / không**: Không dùng được nguyên trạng (viable only nếu có đủ include); chỉ học được skeleton validate/init.

### IChi Mò Ku Signal Indi.mq5
**Mục đích / logic chính**: Indicator tín hiệu Ichimoku nhiều tầng (state machine bull/bear stage 0-3, StrongBuy/Buy/Exit) vẽ mũi tên/label trên nến đã đóng.
**Phần kỹ thuật đáng học**:
- Chỉ xử lý nến đã đóng `i < rates_total - 1`, mỗi nến một lần bằng `g_lastProcessed` (`IChi Mò Ku Signal Indi.mq5:149-154`); reset state khi tính lại từ đầu (`:125-137`).
- State machine 3 giai đoạn + lọc chikou/cloud + đếm entry/exit để không phát tín hiệu trùng (`:160-320`).
**Lỗi / thiếu sót / rủi ro**:
- Off-by-one lag 26: `PriceAbove(..., PER_SHIFT, ...)` dùng `index-period+1` = lag 25; `SpanBShifted(i, PER_SHIFT-1)` cũng 25 (`:167`, `:170-175`, `:393-416`).
- `MidPrice` sai: vòng lặp `k < period-1` bỏ phần tử cuối và công thức `MathAbs(hi - (hi-lo)/2)` không phải midprice (`:339-351`) → `tenkanKijunClose` lệch.
- Sai đơn vị: `Variation` trả về %, `tenkanKijunClose` so `<=0.05` (0.05%) nhưng `IsTrending` so `sensitivity/100 = 0.001` tức 0.001% → `LinesRising/Falling` gần như luôn true (`:215-216`, `:353-374`).
- Offset mũi tên/label theo `price*0.0008` (0.08%) không theo point/tick → xa trên FX, phụ thuộc giá (`:429`, `:446`).
- `g_lastProcessed` không điều chỉnh khi history prepend; có thể bỏ sót 1 bar khi bar mới thêm (`:135-137`).
- Không vẽ cloud (chỉ tín hiệu), không có alert/notify.
**Đánh giá dùng lại được / không**: Chỉ dùng tham khảo state machine Ichimoku; phần tính toán/đơn vị có bug cần sửa.

### Lizard_1.85.mq5
**Mục đích / logic chính**: Port MQL4→MQL5 (shim `MQL4_*`, biến obfuscate `g_*_do_*`) của EA breakout H1 6 zone A1-A3/B1-B3, news/NFP offline, trailing, preset, dashboard; cùng họ với Alox/Arasaka.
**Phần kỹ thuật đáng học**:
- Shim tương thích MQL4 (`MarketInfo`, `OrderSelect`, `OrderSend/Close/Modify`) gói gọn trong 1 file (`Lizard_1.85.mq5:1-60`, `:197-600`); `__Mql5OrderSendRaw` chọn filling IOC/FOK/RETURN (`:369-372`, `:461-495`).
- `LizardRiskLots` risk bằng `OrderCalcProfit`, có margin/step/min/max (`:2030-2067`); TP/exits scale theo `previous_daily_open/2000` (`:2023-2028`, `:2069-2090`).
- `LizardManageOpenPositions` BE/trail 2 giai đoạn, epsilon chống modify lặp (`:2106-2170`); `OnTick` (2172) thứ tự manage → clear pending → enforce session.
**Lỗi / thiếu sót / rủi ro**:
- Decompile/obfuscate nặng (`g_223_do_1AC4_si99`, `g_100_do_230`...) khó audit; phần lớn logic cũ còn dead/disabled (`:2089-2100`).
- Hardcode vàng/scale `2000`, TP points theo magic suffix 8,9,12..15 (`:2069-2085`); hardcode pips conversion theo digits (`:1745-1760`).
- Lot rounding hardcode 1 hoặc 2 chữ số theo `LOTSTEP`, bỏ step 0.001/khác (`:1768-1775`, `:2046-2067`); formula risk cũ `*0.1` lạ (`:4170-4215`).
- Shim MQL4 `OrderSend` gọi `__Mql5OrderSendRaw` cần kiểm edge (partial fill, hedging/netting, history) — code dài nhưng không có test.
**Đánh giá dùng lại được / không**: Có thể học pattern compat MQL4-on-MQL5 và exit management; core bị obfuscate + hardcode nên không reuse.

### MoonDog EA MT5 4.40.mq5
**Mục đích / logic chính**: EA đa module (Nova/Apex/Zenith/Pulse/Eclipse/Orbit/Halo/Titan/Comet) "MQLume", lọc entry bằng 2 model ONNX embedded, có learning/candidate CSV log, virtual MoonLock profit protection, partial TP, pending geometry, execution lanes/retry; bản clean-room/khôi phục.
**Phần kỹ thuật đáng học**:
- ONNX từ buffer + probe input kiểm định output kỳ vọng trước khi bật model (`MoonDog EA MT5 4.40.mq5:3127-3168`); aggregate 9 output mean/dev (`:3105-3125`).
- Feature chỉ đọc **bar đã đóng** theo `signalTime` bằng `MQLumeClosedBarShift` (`:3171-3235`) → tránh lookahead.
- Chọn filling theo execution mode + flags, ép RETURN→INVALID_FILL khi market execution (`:5446-5464`, `:5534-5544`); kiểm stops+freeze+spread cho stop distance (`:5474-5482`); retry theo retcode (`:4793-4804`).
- Validation trade nhỏ (min lot, SL an toàn) rồi đóng để xác nhận broker chấp nhận trade (`:5485-5560`, `:12958-12999`, gọi trong tick `:13012`).
- Lưu peak virtual stop qua GlobalVariable/key versioned, comment format `@MQLume ...` parse để nhận diện module/TP (`:4542-4588`, cuối file `StrategyOrderComment`).
- Panel bitmap resource embedded, candidate/learning CSV logging (`:3763+`).
**Lỗi / thiếu sót / rủi ro**:
- Cực lớn (13.307 dòng), rất nhiều state GlobalVariable/key versioned; khó kiểm chứng toàn bộ.
- Hardcode kỳ vọng output ONNX (`0.44308578`, `0.45247273`, ...) → model đổi là fail init (`:3157-3160`).
- **Tự mở/đóng 1 lệnh thật** lúc khởi động live để validation (`:12958-12999`) — gây trade ngoài chiến lược, có thể bị tính phí/spread; cần tắt nếu broker không cho.
- `OnnxCreateFromBuffer` dùng `ONNX_USE_CPU_ONLY` (`:3131-3133`); backtest CPU chậm; `#ifdef MQLUME_BACKTEST_DEMO` chặn live (`:13165-13174`).
- Comment parsing danh sách `@MQLume ...` cứng (`MQLumeIsStrategyCommentCore` cuối file); broker alignment riêng FP Markets (`:617-644`).
**Đánh giá dùng lại được / không**: Học rất tốt về closed-bar feature, filling/stops check, retry, validation trade (nhưng cần opt-out); không nên copy nguyên khối.

### Nas Hunter.mq5
**Mục đích / logic chính**: EA 8 strategy breakout / narrow-range / swing (ATR bands, daily levels), risk sizing theo %, trailing M1, NFP filter với bảng ngày cứng, panel.
**Phần kỹ thuật đáng học**:
- `NormPrice`, `MinStopDistance` fallback 10 point khi stopsLevel=0 (`Nas Hunter.mq5:168-180`); kiểm khoảng cách stop trước khi đặt pending (`:965-995`).
- `CalcLotSize` risk theo tick value/size/volume step, clamp min/max/limit (`:344-382`); `HasSufficientFreeMargin` (`~330`).
- Lưu/khôi phục pending qua NFP (`:760-850`); trailing throttle theo thời gian (`:413-441`).
**Lỗi / thiếu sót / rủi ro**:
- **Hardcode `SetTypeFilling(ORDER_FILLING_FOK)`** cho cả 8 CTrade (`:1366`) → broker chỉ hỗ trợ IOC sẽ reject retcode 10030; nên phát hiện `SYMBOL_FILLING_MODE`.
- Hardcode risk%/SL%/TSL% cho 8 strategy (`:1349-1353`) không expose input; NFP dates cứng đến 2026.09 (`:62-...`, `:1397-1400`).
- Trailing đọc `iHigh/iLow(...,0)` nến M1 đang hình thành (`:505-537`) → đổi trong bar; không kiểm stops-level khi `PositionModify` (`:549`).
- `TryPlaceStopOrder` không kiểm kết quả/retcode của `OrderOpen` (`:990-993`); không có biến `CloseTradesFridayEH` dùng? (input `:29`).
**Đánh giá dùng lại được / không**: Học được sizing + stop-distance + throttle; không reuse do FOK cứng + tham số ẩn.

### NYX Liquidity Reactor Full.mq5
**Mục đích / logic chính**: EA structure/liquidity sweep M15: pivot 3 bar, break close, sweep-confirm, bias theo MA 3 ngày vs 100 ngày, 1 lệnh/symbol, trailing + prop limit + news JSON + panel Canvas tự viết.
**Phần kỹ thuật đáng học**:
- `FillingMode()` ưu tiên FOK→IOC→RETURN, có comment giải thích retcode 10030 (`NYX Liquidity Reactor Full.mq5:53-64`).
- `OrderVolume` quy đổi yen, hạn chế theo margin free 90% và volume limit (`:72-115`).
- `ComputeStructure`/`SweptLevel`/`Pivot` xử lý swing từ oldest→newest, chỉ confirm bằng nến đã đóng, signal tại `n-2` (`:312-400`, `:401-509`); entry cần break + trong 45s/8 tick (`:488-498`).
- Trailing có kiểm `SYMBOL_TRADE_STOPS_LEVEL` cho cả SL mới và TP (`:265-310`); `EnforceDrawdown` đóng qua raw OrderSend + log retcode (`:139-166`).
- Panel Canvas tự chứa class CCanvas rút gọn (`:510+`, `:1151`).
**Lỗi / thiếu sót / rủi ro**:
- `Enter` đặt SL/TP **không NormalizeDouble, không kiểm stops-level** (`:216-247`) → broker reject nếu SL quá gần hoặc digits lệch.
- News JSON parse bằng StringFind; **không chuyển múi giờ ISO sang giờ server** (cắt 19 ký tự đầu, `-05:00` bị bỏ), `StringFind(watch_pairs_csv,country)` có thể match nhầm; lỗi WebRequest im lặng `newsBlocked=false` (`:178-215`).
- `EnforceDrawdown`: `dd_limit_total_pct` so với balance hiện tại (không phải peak), và chỉ đóng vị thế cùng symbol/magic; không kiểm retcode đóng (`:139-166`).
- `OrderVolume` factors array cứng `{1,3,4,6,19}`/yen/{...,14}, risk_level_mode ngoài 0..4 rơi về 0.01 (`:72-100`).
- `DayCapReached` tính cả deal mở trong ngày là đã có trade → giới hạn 1 lệnh/ngày khi bật prop limits (có thể chủ ý, `:120-138`).
**Đánh giá dùng lại được / không**: Học tốt cho liquidity sweep logic + trailing stops-level; cần sửa news timezone và SL validation nếu dùng.

### SendSignal.mq5
**Mục đích / logic chính**: Công cụ (không giao dịch) gửi screenshot chart mới mỗi nến đóng lên Telegram, nhận lệnh `/chart`, `/nextchart`, `/<SYMBOL><TF>` qua `getUpdates`.
**Phần kỹ thuật đáng học**:
- WebRequest poll getUpdates + offset `lastUpdateId+1`, lọc đúng ChatID (`SendSignal.mq5:298-427`); parse thủ công update block.
- Parse lệnh symbol+timeframe bằng suffix list dài trước M1 (`:158-213`); tự `ChartOpen` nếu chưa có (`:219-251`).
- Upload multipart `sendPhoto` bằng WebRequest (`:629-698`); URLEncode UTF-8 tiếng Việt tự viết (`:569-607`).
- Sửa tên file an toàn, kiểm file tồn tại + size (`:463-497`).
**Lỗi / thiếu sót / rủi ro**:
- Token/chatID nằm plaintext trong input (`:24-25`); token nằm trong URL WebRequest → dễ lộ trong log/terminal.
- `Sleep(800)`/`Sleep(300)`/`Sleep(500)` trong callback (`:246`, `:478`, `:288`) → block terminal, không dùng được trong tester.
- JSON parse substring thô: `chatMatch` chỉ tìm `"id":<chat>` trong block có thể trùng user/forward; không xử lý escape/UTF-8 text (`:315-348`).
- Không giới hạn tần suất lệnh Telegram; `SendScreenshotNow` ghi đè ảnh theo timestamp giây (`:466`); `SaveScreenshot` trả về tên trong `MQL5\Files`, phụ thuộc sandbox.
- `GetUpdates` offset không lưu; restart lấy lại bỏ qua bằng 1 lần gọi nhưng không set offset thực tế (`:80-81`).
**Đánh giá dùng lại được / không**: Dùng được cho tiện ích Telegram/chụp ảnh (học pattern multipart + command parser); cần bảo mật token + bỏ Sleep khi production.

### The Invincible.mq5
**Mục đích / logic chính**: EA "NN" dùng bảng 666 mẫu CCI 8 chiều làm nearest-neighbor, lọc ZigZag và Bollinger bands, sizing theo riskk/percent/balance, "Recovery" (thực tế no-op), trailing, panel ảnh lớn embedded.
**Phần kỹ thuật đáng học**:
- `CalculateLot` nhiều chế độ + normalize min/max (`The Invincible.mq5:2511-2588`); `CheckStops` + `CheckStopOutRisk` dự đoán margin sau SL trước khi vào (`:2589-2676`).
- `ConfigureTradeObject` chọn filling đúng FOK/IOC/RETURN (`:2677-2688`); trailing chỉ modify nếu `CheckStops` ok (`:3010-3060`).
- Panel ảnh tách khỏi strategy, xử lý ở phần đầu file.
**Lỗi / thiếu sót / rủi ro**:
- **Repaint/zigzag**: `CheckZigZag` copy buffer ZigZag từ shift 0 (gồm nến đang chạy) và đọc 1000 bar; ZigZag vẽ lại leg cuối (`:2744-2787`, resource `:6`) → lookahead khi backtest.
- `EvaluateNN` lấy CCI shift 0 cho cả 5 khung (M15/M30/H1/H4/D1) — giá trị đang hình thành, không deterministic (`:2858-2870`); gọi mỗi nến M30 nhưng feature shift 0 chưa đóng (`:3085-3112`).
- `RiskSetting`/`Recovery` gần như dead: khối Recovery tính toán xong rồi `raw*=1.0` (`:2535-2580`, đặc biệt `:2579`); `Den` hardcode 150..3000 (`:2519-2531`).
- Hardcode TP/SL points theo mode 0 (`1750/2500`, `:2793-2805`) và scale `digits==2||4 ? 1 : 10` (`:2801`).
- Tester hack mở rồi đóng lệnh thật khi `_Digits>=4` trong OnTick (`:2987-2991`); `CheckZigZag` đọc `g_zz_pivots[k]` vòng tới 34 khi `n` có thể <3/34 (chưa kiểm bounds, `:2770-2780`).
**Đánh giá dùng lại được / không**: Không nên reuse logic NN/ZigZag; chỉ tham khảo CheckStopOutRisk/CheckStops và ConfigureTradeObject.

### TopBottomEA.mq5
**Mục đích / logic chính**: EA MQL4 decompile (biến `qword_...`) chạy MQL5 bằng lớp shim `DFCC`; strategy Bollinger(20,2) width + WPR + band extreme, 1 lệnh, SL preset theo cặp, close theo WPR/profit/trailing; có bảng tham số cứng cho GBPCAD/EURSGD/GBPCHF/CHFSGD/GBPSGD.
**Phần kỹ thuật đáng học**:
- Shim MQL4→MQL5 đầy đủ (OrderSend/OrderSelect/OrderClose/iBands/iWPR...) và phát hiện filling trong shim (`TopBottomEA.mq5:1193+`, `:1896-1915`; bản UTF-16).
- Detect: retcode DONE/PLACED/DONE_PARTIAL, xử lý partial fill (`:1937-2005`); `MathFloor(volume/lotstep)` kiểu MQL4 (`:1849`).
**Lỗi / thiếu sót / rủi ro**:
- Code decompile khó đọc, hardcode `StringFind(Symbol(),"GBPCAD")...` presets (`:400-540`); magic/per-symbol parameters cố định.
- Entry nằm trong `if (DFCC::IsTesting() == 1)` (`:574`) → đáng nghi logic chỉ chạy/ưu tiên tester; điều kiện entry dùng `iBands(...,0)`, `iWPR(...,0)` shift 0 (nến đang chạy) (`:554-560`) → tín hiệu đổi trong bar.
- Retry `OrderSend` tối đa 10 lần ngay trong cùng tick (`:623-643`, `:678-696`...); TP thường = 0, đóng chủ động bằng WPR/điểm profit (`:937-1050`).
- Không kiểm stops-level/freeze trước khi đặt SL từ preset (trừ shim normalize), không có news/session filter ngoài giờ; `TesterHideIndicators` bật tắt mỗi tick.
**Đánh giá dùng lại được / không**: Không reuse; chỉ nên đọc shim DFCC nếu cần port MQL4.

### uBot.mq5
**Mục đích / logic chính**: Indicator (không phải EA) vẽ arrow Supertrend/ATR trailing stop (fxcodebase), có notifications, tùy chọn arrow trên nến hiện tại/đã đóng.
**Phần kỹ thuật đáng học**:
- Công thức trailing stop ATR (`uBot.mq5:151-175`); `CNewCandle` phát hiện nến mới bằng `iBars` (`:74-103`).
- Chuyển index chrono→series shift cho ATR `iBars - i - 1` (`:250-258`).
**Lỗi / thiếu sót / rủi ro**:
- **Off-by-one/lookahead do `s`**: default `s=curr=-1`, `ArrowUp[i - s] = low[i - s]` tức ghi vào `i+1` (bar tương lai) và dùng `low[i+1]`; ở `i=rates_total-1` ghi vượt mảng (`:48-60`, `:166-173`). Khi `s=prev(0)` arrow ghi tại chính bar i (nến hiện tại/đã xử lý) chứ không phải bar trước.
- `start=100` cứng, nếu `rates_total<=100` không tính; `prev_calculated` tính lại 1 bar cuối (`:148-149`) → repaint stop/arrow.
- `xATRTrailingStop[i-1]` ở bar đầu (i=start) chưa khởi tạo = 0 → giá trị sai vài bar đầu; không kiểm `ATR()` trả -1 (`:153-161`, `:257`).
- Không `ArraySetAsSeries` cho buffer nhưng logic trộn với `newCandle`/`ArrowUp[1-s]`; notifications kiểm `ArrowUp[1-s]` dễ lệch (`:176-177`).
**Đánh giá dùng lại được / không**: Chỉ dùng ý tưởng công thức Supertrend; phần buffer/arrow lỗi nên không copy.

### Virtual_Straddle_HFT_Trail.mq5
**Mục đích / logic chính**: EA virtual straddle: đặt buy-stop/sell-stop ảo cách giá `TriggerDistance` point, khi chạm thì burst nhiều market order cùng lúc (hedging), SL/TP point + trailing + panel.
**Phần kỹ thuật đáng học**:
- Chọn filling theo symbol (`Virtual_Straddle_HFT_Trail.mq5:69`), margin pre-check bằng `OrderCalcMargin` giới hạn 95% free margin (`:197-205`).
- Tính SL/TP tôn trọng `SYMBOL_TRADE_STOPS_LEVEL/FREEZE_LEVEL` (`:207-217`); slippage filter + spread filter trước khi fire (`:173-188`).
- `NormLot` step rounding; risk % chia đều trên `MaxPositions` bằng `PointsToMoney` (`:87-119`); trailing kiểm stops-level + step (`:233-267`).
- Re-arm theo thời gian và chỉ re-arm khi flat (`:270-292`).
**Lỗi / thiếu sót / rủi ro**:
- **`SetAsyncMode(true)`** (`:70`) + gửi vòng lặp `n` lệnh nhưng **không kiểm retcode/kết quả từng lệnh** (`:222-227`) → lệnh fail (margin/price/stop) im lặng, không biết đã vào bao nhiêu.
- Market order với giá truyền explicit + async dễ bị requote/reject; không `OrderCheck`.
- SL/TP tính 1 lần từ giá lúc fire; burst nhiều lệnh có thể khớp giá khác nhau nhưng dùng chung `price` (`:215-225`).
- `MaxSpreadPoints` dùng `SYMBOL_SPREAD` (integer points) thay vì ask-bid realtime (`:140`); `CountPos`/`FloatingPL` quét toàn bộ positions mỗi tick (`:121-138`).
- Không có xử lý netting (đã cảnh báo), không giới hạn tổng rủi ro ngoài margin.
**Đánh giá dùng lại được / không**: Có helper risk/stops-level đáng học; execution async không kiểm retcode nên không dùng production.

### TradeInfo.mq5
**Mục đích / logic chính**: Indicator panel (subwindow) hiển thị 30 ngày gần nhất: Max DD (floating loss đã lưu qua GlobalVariable), profit closed, tổng lot; reset theo ngày UTC.
**Phần kỹ thuật đáng học**:
- Chuyển đổi ngày UTC↔server time range để `HistorySelect` đúng ngày (`TradeInfo.mq5:56-82`); lưu maxDD ngày vào GlobalVariable theo symbol+ngày (`:162-187`).
- Chỉ tạo 1 label/dòng, re-create nếu subwindow đổi, căn cột monospace bằng format chung (`:265-350`, `:371-395`).
- Dedup lot chỉ tính `DEAL_ENTRY_IN`, profit cộng cả swap/commission (`:109-134`).
**Lỗi / thiếu sót / rủi ro**:
- `RefreshAllDays` + `UpdateToday` gọi `HistorySelect` cho **từng ngày** mỗi giây (`OnTimer` 1s), 30 ngày × mỗi giây → rất nặng (`:212-260`, `:431`, `:447-451`, `:248`).
- Max DD chỉ là floating loss snapshot mỗi 1s, không tính closed loss và không phải peak-to-trough (`:141-157`, `:252-259`).
- `g_broker_gmt_offset_sec` tính 1 lần lúc init, không cập nhật DST (`:426`); `g_days[i].hasData` luôn true (`:204`).
- `GetCurrentFloatingLoss` gộp mọi position (không lọc magic/symbol) (`:141-157`); panel vẽ lại mỗi giây dù data không đổi (`:447-451`).
**Đánh giá dùng lại được / không**: Học pattern panel subwindow + GlobalVariable persistence; phần timer/history scan cần tối ưu lại nếu dùng.

### ToTheMoon EA MT5 (folder)
**Mục đích / logic chính**: Chỉ có file binary `ToTheMoon_MT5_3.60.ex5` (247.912 bytes) — không có source.
**Phần kỹ thuật đáng học**: Không audit được (closed-source).
**Lỗi / thiếu sót / rủi ro**: Không xác minh được logic/lookahead/filling; chạy live/backtest là hộp đen, không sửa được.
**Đánh giá dùng lại được / không**: Không (chỉ dùng tham chiếu black-box qua backtest nếu cần).

### The Gold_Reaper MT5 EA MT5 (folder)
**Mục đích / logic chính**: Folder chỉ chứa `The Gold_Reaper MT5_v4.6.ex5` (218.000 bytes) + ngoài `ea/` còn `The Gold Reaper MT5 v4.3.ex5`.
**Phần kỹ thuật đáng học**: Không audit được (closed-source).
**Lỗi / thiếu sót / rủi ro**: Không xác minh được; không có `.mq5`/`.mqh`.
**Đánh giá dùng lại được / không**: Không.

### DeMark_Indicator_MT5 (folder)
**Mục đích / logic chính**: Folder gồm `EAFree_DeMark_FullSuite_v1.0.ex5` (163.802 bytes) + `EAFree_DeMark_FullSuite_Huong_Dan_v1.0.pdf` (tài liệu hướng dẫn).
**Phần kỹ thuật đáng học**: Không đọc được source; PDF có thể tham khảo rule DeMark nếu cần (chưa trích xuất nội dung).
**Lỗi / thiếu sót / rủi ro**: Closed-source `.ex5`; không kiểm được lookahead/filling/risk.
**Đánh giá dùng lại được / không**: Không reuse code; chỉ dùng thử chiến lược.

### PivotLevels_Indicator_MT5 (folder)
**Mục đích / logic chính**: Folder gồm `EAFree_PivotLevels_FullSuite_v1.0.ex5` (174.272 bytes) + `HDSD.pdf`.
**Phần kỹ thuật đáng học**: Không có source; chỉ có binary indicator/EA + PDF hướng dẫn.
**Lỗi / thiếu sót / rủi ro**: Closed-source; không audit được.
**Đánh giá dùng lại được / không**: Không.

### Gold Beaver 5.58 HandMapped/
**Mục đích / logic chính**: Bản clean-room/khôi phục "Gold Beaver 5.58" bằng bản đồ tay: `Gold Beaver_5.58_HandMapped.mq5` (input giữ đúng thứ tự binary) include `GoldBeaverStrategy.mqh` (5.245 dòng, đa engine theo mode 0..38), `GoldBeaverPanel.mqh`, `GoldBeaverEnvironment.mqh` (lớp trừu tượng paper/broker), `GoldBeaverReplay*.mqh`, `GoldBeaverTesterExport.mqh`, theme/rank/self-check; thư mục `assets/` (logo). Panel thứ tự file: `GoldBeaverCardData.mqh`, `GoldBeaverChartTheme.mqh`, `GoldBeaverRank*.mqh`, `GoldBeaverSelfCheck.mqh`.
**Phần kỹ thuật đáng học**:
- Tách `CBeaverEnvironment` để strategy chạy trên broker thật hoặc `BeaverReplay` (paper/self-check) qua cùng interface (`GoldBeaverEnvironment.mqh:5-55`).
- `Gold Beaver_5.58_HandMapped.mq5:101-164`: `OnTester` tự dựng record từ history deal để tính custom optimize criterion + export CSV; `OnTimer` dispatch strategy/panel (`:68-72`).
- `GoldBeaverStrategy.mqh`: multi-engine dispatch theo mode (`InitStrategy` `:5085-5170`, `StrategyTimer` `:5171-5190`, `StrategyTick` `:5192-5245`); prop-guard nhiều limit DD/ngày/FTMO + lưu GlobalVariable (`:1456-1717`); virtual SL/TP 64 slot + promote sang broker SL khi an toàn (`:1718-1851`); kiểm margin từng pending + equity (`CheckMoneyForTrade` `:1247-1323`).
- `CorePlaceStopOrder` chọn IOC trước FOK, hỗ trợ expiry server, kiểm min stop distance (`:2348-2436`, `:2281-2289`); `CoreModifyPositionSLTP` có stops/freeze guard, backoff, cooldown (`:1324-1382`).
- `RoundLot`, `GetAdjustedBalance` (scale contract/quote currency về tài khoản) (`:925-974`); self-check và rank/equity curve panel riêng (`GoldBeaverPanel.mqh`, `GoldBeaverRankView.mqh`).
**Lỗi / thiếu sót / rủi ro**:
- Hardcode rất nhiều magic offset/slot/mode map (`MAX_CORE_SLOTS 53`, `REAPER_MIN_SLOTS 1440`, bảng `CORE_*`), comment `*fu...` từng đoạn binary — khó audit (`:1-13`, `:5085-5150`).
- `RoundLot` luôn `NormalizeDouble(...,2)`, sai với step 0.001 (`:925-940`); `ApplyPropRandomLot` cũng 2 digits (`:975-990`).
- `ReaperParseRatio` parse tỷ lệ lot từ **comment** order (`:4588-4605`, `:4628`) → phụ thuộc broker cắt/đổi comment, dễ vỡ khi comment bị truncate.
- `GetAdjustedBalance` giả định contract size/100 và quy đổi quote→account bằng tick value/cs (`:943-974`) — có thể sai với symbol ký quỹ đặc biệt.
- SL/TP tính theo % giá (tốt cho gold scaling) nhưng nhiều chỗ giả định gold/XAU (`IsXauOrGoldSymbol` `:915-924`, `referenceGold`); `req.deviation=9000` rất lớn (`~2426`); `PendingMarginTrimmer`/slot logic phức tạp dễ race với order thật.
- `InpSimSelfCheck` dùng replay riêng (`GoldBeaverSelfCheck.mqh`, `GoldBeaverReplayBroker.mqh`) — không kiểm được parity tuyệt đối với broker thật.
**Đánh giá dùng lại được / không**: Tốt để học kiến trúc environment-abstraction, prop guard, virtual SL promote, margin/volume guards; không nên copy nguyên khối hardcode/binary map.

### .ex5-only items (khác trong `ea/`)
- `Iron Stops v1.18.ex5` (327.740 bytes): closed-source, không audit được.
- `Lizard_1.72.ex5` (136.986 bytes) — bản cũ binary; đã có `Lizard_1.85.mq5` ở trên. Closed-source.
- `Sharkyra_1.1.ex5` (469.308 bytes), `Sharkyra_1.2.ex5` (472.312 bytes): closed-source.
- `The Gold Reaper MT5 v4.3.ex5` (197.002 bytes): closed-source (v4.6 nằm trong folder riêng).
- Các folder `.ex5`-only đã liệt kê ở trên: DeMark, PivotLevels, ToTheMoon, Gold_Reaper v4.6.
**Lỗi / thiếu sót / rủi ro**: Không thể kiểm tra lookahead, filling, SL/TP, martingale hay licensing; coi như hộp đen, chỉ đánh giá qua backtest/live với rủi ro cao.
**Đánh giá dùng lại được / không**: Không (không có source để học/reuse).
