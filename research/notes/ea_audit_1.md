# Audit EA batch 1 (`ea/`)

Phạm vi: 17 file MQL5 trong `ea/`, chỉ đọc (không sửa `ea/`). Ghi chú chung cho các EA dùng `CTrade`:
hardcode `ORDER_FILLING_FOK` sẽ bị từ chối `retcode 10030` trên broker chỉ cho IOC (điển hình XAUUSD);
không kiểm tra `SYMBOL_TRADE_STOPS_LEVEL` trước khi đặt/modify SL-TP có thể bị `10016 invalid stops`.

---

### EA1_Gold_MultiEMA_ATR.mq5 (`ea/EA1_Gold_MultiEMA_ATR.mq5`)
- **Mục đích / logic chính:** Trend-following XAUUSD: xác nhận trend bằng 3 EMA (21/55/200), vào lệnh khi giá cross EMA21, SL/TP và trailing theo ATR, lọc giờ London–NY.
- **Phần kỹ thuật đáng học:**
  - Auto-lot theo % rủi ro dựa trên SL khoảng cách giá và tick value: `ea/EA1...:255-266`.
  - ATR động cho SL/TP/trailing: `ea/EA1...:170-201`, `ea/EA1...:204-237`.
  - Lọc phiên + thứ trong tuần và kiểm tra quyền trade: `ea/EA1...:132-144`.
  - Signal chỉ dùng nến đã đóng (`close1/close2`, EMA[1]/[2]): `ea/EA1...:151-167`.
- **Lỗi / thiếu sót / rủi ro:**
  - Hardcode `ORDER_FILLING_FOK`: `ea/EA1...:61` (rủi ro 10030 trên broker IOC).
  - Không kiểm tra stops level/freeze level trước khi mở lệnh hoặc trailing: `ea/EA1...:170-184`, `ea/EA1...:222-234`.
  - `NormalizeLot` ép về `minLot` dù vượt risk %, và cố định 2 chữ số thập phân dù `VOLUME_STEP` có thể nhỏ hơn: `ea/EA1...:269-276`.
  - Trailing gọi `PositionModify` mỗi tick không giới hạn tần suất; không xử lý retcode khi thất bại: `ea/EA1...:226-234`.
- **Đánh giá dùng lại được / không:** Dùng lại được khung tính lot theo risk và ATR SL/TP; **không** copy nguyên vì FOK và thiếu check stops level — cần thay bằng `SetTypeFillingBySymbol` + `StopsDist()`.

### EA2_Gold_RSI_BollingerBands.mq5 (`ea/EA2_Gold_RSI_BollingerBands.mq5`)
- **Mục đích / logic chính:** Mean reversion XAUUSD H1: BUY khi nến trước chạm BB Lower nhưng đóng lại trên Lower và RSI < 35; SELL ngược lại; TP theo BB Middle hoặc points.
- **Phần kỹ thuật đáng học:**
  - Signal xác nhận trên nến đã đóng, có điều kiện “đóng cửa phục hồi”: `ea/EA2...:146-163`.
  - TP động theo BB Middle, có fallback nếu TP không hợp lệ: `ea/EA2...:170-176`, `ea/EA2...:194-199`.
  - Breakeven sau N points, có buffer: `ea/EA2...:213-243`.
  - Auto-lot theo SL: `ea/EA2...:261-271`.
- **Lỗi / thiếu sót / rủi ro:**
  - Hardcode FOK: `ea/EA2...:68`.
  - Breakeven/TP không kiểm tra stops level: `ea/EA2...:168-182`, `ea/EA2...:231-240`.
  - `CheckBreakeven` chỉ được gọi ở nhánh tick không phải nến mới (`ea/EA2...:99-105`), và không có check spread/filter trend; vào lệnh ngược trend mạnh.
  - Cùng lỗi `NormalizeLot` ép `minLot` và cố định 2 chữ số: `ea/EA2...:274-281`.
- **Đánh giá dùng lại được / không:** Ý tưởng signal + BB Middle TP + breakeven dùng lại được; code chưa đủ chuẩn để chạy live.

### EA3_Gold_London_Breakout.mq5 (`ea/EA3_Gold_London_Breakout.mq5`)
- **Mục đích / logic chính:** Xác định range phiên Á (00–07 GMT), đặt BuyStop/SellStop phá range khi London mở, SL đối diện range, TP theo R:R, trailing sau khi khớp, hủy pending cuối phiên London.
- **Phần kỹ thuật đáng học:**
  - Tách state ngày/range/pending và reset theo ngày: `ea/EA3...:94-108`.
  - Tính risk cho cả 2 phía và TP theo RR: `ea/EA3...:174-193`.
  - Trailing có bước tối thiểu (`InpTrailStep`) tránh modify liên tục: `ea/EA3...:234-262`.
  - Pending tự hủy cuối phiên và trong `OnDeinit`: `ea/EA3...:154-159`, `ea/EA3...:220-231`.
- **Lỗi / thiếu sót / rủi ro:**
  - Hardcode FOK: `ea/EA3...:70`; không check stops level trước khi đặt pending: `ea/EA3...:165-213`.
  - Range chỉ tích lũy trong lúc EA chạy: `ea/EA3...:115-122`; nếu attach EA sau khi hết phiên Á thì `g_rangeReady` không bao giờ bật trong ngày, và restart giữa phiên Á mất high/low cũ.
  - Đặt `g_pendingSet=true; g_tradedToday=true` dù cả 2 lệnh pending đều có thể thất bại → không retry: `ea/EA3...:196-216`.
  - Pending đặt GTC (`expiration=0`) `ea/EA3...:198,208`; nếu EA restart sau London close hoặc bỏ qua do thứ 6 (`ea/EA3...:110-111` return trước bước hủy), pending cũ không được dọn.
  - Không giới hạn số vị thế cùng lúc — cả BuyStop và SellStop có thể khớp trong sóng quét 2 chiều.
- **Đánh giá dùng lại được / không:** Ý tưởng session-range breakout và quản lý pending theo phiên dùng lại được; phần vào lệnh/restart cần viết lại.

### EA4_Gold_MACD_200EMA.mq5 (`ea/EA4_Gold_MACD_200EMA.mq5`)
- **Mục đích / logic chính:** Trend-following: lọc macro bằng giá > EMA200 + EMA50 > EMA200, vào lệnh khi MACD cross Signal trên nến đóng, histogram cùng chiều; SL/TP theo ATR.
- **Phần kỹ thuật đáng học:**
  - MACD crossover và histogram trên nến đã đóng: `ea/EA4...:170-187`.
  - SL/TP/trailing theo ATR và auto-lot: `ea/EA4...:190-225`, `ea/EA4...:228-261`, `ea/EA4...:279-289`.
  - Lọc phiên/thứ: `ea/EA4...:146-158`.
- **Lỗi / thiếu sót / rủi ro:**
  - Hardcode FOK: `ea/EA4...:72`.
  - Không kiểm tra stops level: `ea/EA4...:194-200`, `ea/EA4...:249-258`.
  - `NormalizeLot` cố định 2 chữ số và ép min lot: `ea/EA4...:292-299`.
  - Không có spread filter; trailing vẫn modify mỗi tick khi giá đi xa.
- **Đánh giá dùng lại được / không:** Tái sử dụng logic lọc trend + MACD closed-bar; cần bổ sung fill mode/stops level/spread trước khi dùng thật.

### EA5_Gold_Stochastic_Scalper.mq5 (`ea/EA5_Gold_Stochastic_Scalper.mq5`)
- **Mục đích / logic chính:** Scalper M15/M30: giá gần pivot S1/S2 hoặc R1/R2, Stochastic cross vùng quá bán/quá mua, lọc EMA21; TP1 chốt 50%, TP2 còn lại, dời BE sau TP1.
- **Phần kỹ thuật đáng học:**
  - Pivot Points ngày hôm trước (D1 shift 1) và refresh theo ngày: `ea/EA5...:149-187`.
  - Signal trên Stoch closed bar + vùng pivot + EMA: `ea/EA5...:223-267`.
  - Partial close 50% + breakeven: `ea/EA5...:326-379`.
  - Auto-lot theo SL: `ea/EA5...:397-407`.
- **Lỗi / thiếu sót / rủi ro:**
  - Hardcode FOK: `ea/EA5...:90`; không check stops level cho entry/BE: `ea/EA5...:270-281`, `ea/EA5...:352-374`.
  - Partial close bị gate bởi `InpMoveBE`: `if(InpMoveBE) CheckPartialAndBreakeven();` → nếu tắt BE thì TP1/partial không bao giờ chạy: `ea/EA5...:131-135`.
  - Mảng theo dõi partial cố định 10 phần tử, không xóa/tái sử dụng ticket đã đóng: `ea/EA5...:77-83`, `ea/EA5...:286-291`, `ea/EA5...:312-317`; sau 10 lệnh sẽ ngừng theo dõi TP1.
  - Lưu `trade.ResultOrder()` để `PositionSelectByTicket`: `ea/EA5...:288`, `ea/EA5...:334`; `trade.ResultDeal()` khai báo nhưng không dùng (`ea/EA5...:283`) → dễ sai ticket trên tài khoản netting.
  - `NormalizeLot` như EA1-4: `ea/EA5...:410-416`; tín hiệu dùng bid/ask hiện tại (intrabar) nên có thể đổi trong nến: `ea/EA5...:225-237`.
- **Đánh giá dùng lại được / không:** Pivot + Stoch + partial-close concept tốt để học; phần tracking partial cần làm bằng position identifier/deal history, không copy nguyên.

### ICT_POWER.mq5 (`ea/ICT_POWER.mq5`)
- **Mục đích / logic chính:** Indicator port từ Pine “ICT Power Of Three”: state machine Accumulation → Manipulation → Distribution → Entry, vẽ vùng, TP/SL dự kiến, dashboard thống kê; **không đặt lệnh**.
- **Phần kỹ thuật đáng học:**
  - State machine tách rõ trạng thái PO3 và entry/TP/SL: `ea/ICT_POWER.mq5:70-115`, `ea/ICT_POWER.mq5:244-412`.
  - Chỉ xử lý nến đã xác nhận (`i <= rates_total-2`), bỏ nến đang chạy: `ea/ICT_POWER.mq5:679-687`.
  - Quản lý vẽ object tái sử dụng theo prefix + xóa object cũ: `ea/ICT_POWER.mq5:460-531`.
  - Dashboard tự vẽ đếm wins/losses/winrate: `ea/ICT_POWER.mq5:568-627`; RMA ATR tính thủ công giống Pine: `ea/ICT_POWER.mq5:661-677`.
- **Lỗi / thiếu sót / rủi ro:**
  - Dashboard tính entry chưa có exit là loss: `ea/ICT_POWER.mq5:584-595` → winrate bị lệch so với thực tế.
  - Chỉ tạo setup mới khi setup trước đã exit: `ea/ICT_POWER.mq5:419-422`; nếu giá không chạm TP/SL thì không bao giờ có tín hiệu mới.
  - Mảng `g_list` tăng vô hạn theo thời gian: `ea/ICT_POWER.mq5:426-430`; `g_next = max(0, rates_total-MAX_DIST)` khi full load bỏ qua lịch sử cũ nhưng list vẫn tích lũy về sau.
  - Vào lệnh ngay tại close của nến manipulation (`ST_WAIT_DIST` chạy cùng bar): `ea/ICT_POWER.mq5:292-356`; nếu breakout chỉ là wick (mặc định `BRK_WICK`) thì entry tại close có thể đã hồi lại — cần backtest kỹ.
  - Nến TP và SL cùng chạm trong một bar: TP được set trước rồi SL ghi đè nên SL luôn thắng (mô tả chủ ý ở `ea/ICT_POWER.mq5:358`), nhưng đây là giả định bảo thủ.
- **Đánh giá dùng lại được / không:** Dùng lại được làm indicator/tham chiếu state machine và cách vẽ vùng; không phải EA.

### VuTruEA_SMC_ICT_PatternSR.mq5 (`ea/VuTruEA_SMC_ICT_PatternSR.mq5`)
- **Mục đích / logic chính:** EA đa khung D1/H4/H1/M15/M5 tổng hợp S/R, 19 mẫu hình giá, SMC/ICT (sweep → MSS → displacement → FVG/OB/IFVG), chấm điểm setup, TP từng phần, BE/trailing, giới hạn rủi ro ngày/tuần/chuỗi thua.
- **Phần kỹ thuật đáng học:**
  - `SetTypeFillingBySymbol`, `SetAsyncMode` (tắt trong tester), validate input: `ea/VuTruEA...:2842-2899`.
  - Swing chỉ từ nến đã đóng, đủ `swLen` nến hai bên, tuyên bố non-repaint: `ea/VuTruEA...:342-420`, `ea/VuTruEA...:373-391`.
  - `StopsDist()` lấy stops level + buffer; `ModifySL` chỉ dời SL có lợi và kiểm tra stops level: `ea/VuTruEA...:603-607`, `ea/VuTruEA...:2480-2489`.
  - Quản lý rủi ro tổng: loss ngày/tuần/chuỗi thua tạm dừng, tổng open risk %, max positions kể cả limit: `ea/VuTruEA...:2094-2126`; `CalcLot` + commission + margin cap: `ea/VuTruEA...:2006-2033`.
  - `BuildPlan` kiểm tra SL/TP, R:R, khoảng trống S/R, score, risk limits trước khi gửi: `ea/VuTruEA...:2226-2261`.
  - Lưu plan TP1/TP2/BE theo ticket bằng GlobalVariable, có `CleanOrphanPlans`: `ea/VuTruEA...:755-808`.
  - Partial close an toàn theo `minLot`: `ea/VuTruEA...:2491-2499`; quản lý vị thế theo R: `ea/VuTruEA...:2501-2567`.
  - News filter dùng Calendar API, cache 15 phút, tự bypass trong tester: `ea/VuTruEA...:2131-2168`.
  - Cập nhật thống kê qua `OnTradeTransaction`: `ea/VuTruEA...:2935-2956`.
- **Lỗi / thiếu sót / rủi ro:**
  - News filter bị tắt trong Strategy Tester (`ea/VuTruEA...:2134-2138`) → kết quả backtest không phản ánh live quanh tin.
  - Cảnh báo tài khoản netting sẽ gộp vị thế nhưng vẫn chạy tiếp: `ea/VuTruEA...:2885-2886`; logic partial/plan theo position id có thể lệch trên netting.
  - Async mode (`ea/VuTruEA...:2851-2852`) không thấy xử lý retcode bất đồng bộ rõ ràng; nên để false mặc định.
  - File rất lớn (~2957 dòng) và nhiều module heuristic; chi phí bảo trì/verify cao; `OnTick` gọi `ManagePositions()` mỗi tick nhưng `TryEnter/CheckTouch` có throttle 10s: `ea/VuTruEA...:2461-2474`, `ea/VuTruEA...:2910-2932`.
- **Đánh giá dùng lại được / không:** **Nên dùng làm reference kiến trúc** (order plan, risk guard, stops level, non-repaint data, news filter); không nên copy toàn bộ nếu chỉ cần 1 chiến lược đơn giản.

### ConfluenceForge_Pro.mq5 (`ea/ConfluenceForge_Pro.mq5`)
- **Mục đích / logic chính:** Indicator “signal builder” 53 chỉ báo: chọn 1 leading + nhiều confirmation, có expiry, dashboard, vẽ Supply/Demand, FVG, Pivot, Fib, session, PVSRA, liquidity; mặc định tín hiệu trên nến đã đóng. **Không đặt lệnh**.
- **Phần kỹ thuật đáng học:**
  - Option `InpCloseOnly` mặc định true, loại nến đang chạy khỏi engine tín hiệu: `ea/ConfluenceForge_Pro.mq5:283`, `ea/ConfluenceForge_Pro.mq5:1718-1719`.
  - Kiến trúc modular: `Compute(id)` switch tới từng chỉ báo, cache `g_done`: `ea/ConfluenceForge_Pro.mq5:1633-1690`.
  - Engine confluence có expiry, alternate, trạng thái long/short: `ea/ConfluenceForge_Pro.mq5:1701-1727`.
  - Alert đúng nến vừa đóng (`N-2`) khi có new bar: `ea/ConfluenceForge_Pro.mq5:2371-2384`; session DST helper: `ea/ConfluenceForge_Pro.mq5:1948-1984`.
- **Lỗi / thiếu sót / rủi ro:**
  - Hiệu năng: mỗi tick cách 300ms (kể cả không có nến mới) vẫn copy toàn bộ dữ liệu `InpBars+WARMUP` và chạy lại toàn bộ indicator/engine: `ea/ConfluenceForge_Pro.mq5:2298-2325` (với `InpBars=3000`, `WARMUP=700`).
  - `CF_RANGE_DET` được coi là thỏa cho cả LONG và SHORT bất kể `L/S`: `ea/ConfluenceForge_Pro.mq5:1695-1696` — có thể làm filter này vô hiệu theo hướng.
  - Alert in giá hiện tại `g_c[N-1]` thay vì giá close của nến tín hiệu `N-2`: `ea/ConfluenceForge_Pro.mq5:2284-2290`.
  - Nếu tắt `InpCloseOnly`, tín hiệu trên nến đang chạy có thể thay đổi/repaint (`ea/ConfluenceForge_Pro.mq5:1718-1719`, `ea/ConfluenceForge_Pro.mq5:2385-2389`).
  - Không phải EA, không có quản lý lệnh/rủi ro; chỉ alert.
- **Đánh giá dùng lại được / không:** Dùng lại được framework signal engine + dashboard + bộ tính indicator; cần tối ưu incremental thay vì full recompute mỗi 300ms.

### PRO_ONE_V4.mq5 (`ea/PRO_ONE_V4.mq5`)
- **Mục đích / logic chính:** EA decompile kiểu martingale DCA đảo chiều: vào lệnh theo nến trước (bull/bear), khi ngược giá thì đặt pending/đảo chiều với lot ×3, dùng “profit protection” đóng các lệnh lỗ khi tổng lãi đạt ngưỡng, sau đó trailing SL.
- **Phần kỹ thuật đáng học:**
  - Gộp thông tin vị thế để tính tổng lãi và số lệnh lỗ: `ea/PRO_ONE_V4.mq5:140-151`.
  - Chốt lệnh lỗ khi tổng lãi đạt `InpTargetProfitUSD` (basket exit): `ea/PRO_ONE_V4.mq5:152-163`.
  - Trailing SL chỉ dời theo hướng có lợi và chỉ khi đã qua giá mở: `ea/PRO_ONE_V4.mq5:178-190`.
- **Lỗi / thiếu sót / rủi ro:**
  - Martingale ×3 (`InpLotMultiplier=3`) với max lot 50, không có SL cho bất kỳ lệnh nào: `ea/PRO_ONE_V4.mq5:116-135`, `ea/PRO_ONE_V4.mq5:48-50`, `ea/PRO_ONE_V4.mq5:127-132` → rủi ro cháy tài khoản.
  - Không gọi `SetTypeFilling`/`SetTypeFillingBySymbol`; chỉ set magic/deviation trong `OpenMarket`: `ea/PRO_ONE_V4.mq5:38-51` → rủi ro FOK mặc định (10030).
  - Hardcode ngày hết hạn `"2099.03.04"` và tự khóa khi hết hạn: `ea/PRO_ONE_V4.mq5:26`, `ea/PRO_ONE_V4.mq5:55-64`.
  - Đọc property double bằng cast số thô `(ENUM_POSITION_PROPERTY_DOUBLE)8`: `ea/PRO_ONE_V4.mq5:148` — phụ thuộc thứ tự enum, khó bảo trì/dễ sai.
  - `DeletePendingOrders` chỉ lọc magic, không lọc symbol: `ea/PRO_ONE_V4.mq5:28-36`; không kiểm tra stops level/freeze; không có OnInit/OnDeinit.
  - Không có chặn thua lỗ theo equity; “profit protection” chỉ đóng lệnh lỗ khi đã có lãi tổng.
- **Đánh giá dùng lại được / không:** **Không dùng lại**; chỉ tham khảo ý tưởng basket profit lock, còn lại là code decompile rủi ro cao.

### PROTOTYPE_AI.mq5 (`ea/PROTOTYPE_AI.mq5`)
- **Mục đích / logic chính:** EA AI/ML cho XAUUSD M15 dùng ONNX classifiers/filters, đặc trưng giá (wave/regression/pattern), quản lý SL theo ATR, trailing/price boundary và chế độ position sizing nhiều kiểu; có license hết hạn 2027-01-01.
- **Phần kỹ thuật đáng học:**
  - License expiry dùng `TimeTradeServer()` fallback `TimeCurrent`, `ExpertRemove` khi hết hạn: `ea/PROTOTYPE_AI.mq5:7-39`.
  - ONNX embedded resources + shape input/output: `ea/PROTOTYPE_AI.mq5:116-123`, `ea/PROTOTYPE_AI.mq5:799-830`.
  - Feature/signal chỉ lấy nến đã đóng (`CopyRates(...,1,...)`, `CopyBuffer(...,1,1)`): `ea/PROTOTYPE_AI.mq5:135-149`, `ea/PROTOTYPE_AI.mq5:200-201`.
  - Validate stops level, spread, freeze level, margin; `SetTypeFillingBySymbol`: `ea/PROTOTYPE_AI.mq5:940-950`, `ea/PROTOTYPE_AI.mq5:958-982`, `ea/PROTOTYPE_AI.mq5:1058`.
  - Lot sizing đa chế độ: fixed, fixed-risk qua `OrderCalcProfit`, fixed-margin `MaxLotCheck`, giảm lot sau chuỗi thua: `ea/PROTOTYPE_AI.mq5:891-929`.
  - `OnTick` chỉ xử lý khi có nến mới: `ea/PROTOTYPE_AI.mq5:1064-1071`.
  - Custom `OnTester`: `ea/PROTOTYPE_AI.mq5:1078-1084`.
- **Lỗi / thiếu sót / rủi ro:**
  - TP Buy đặt `200000.0`, Sell đặt `0.0` → thực tế không có TP, phụ thuộc hoàn toàn trailing/exit: `ea/PROTOTYPE_AI.mq5:938-939`.
  - Auto GMT `DetectGMT()` được gọi nhưng kết quả bị bỏ, `InpGMT` không ảnh hưởng logic: `ea/PROTOTYPE_AI.mq5:1061`.
  - Bảng weights/threshold/indices hardcode rất lớn và khó kiểm chứng (mô hình đóng gói): `ea/PROTOTYPE_AI.mq5:86-95`, `ea/PROTOTYPE_AI.mq5:201`, `ea/PROTOTYPE_AI.mq5:1472-1498`.
  - `SYMBOL_VOLUME_LIMIT` đếm cả position/pending không lọc magic: `ea/PROTOTYPE_AI.mq5:916-925`.
  - Special-case chỉnh point theo `"XAU"` trong symbol và digits: `ea/PROTOTYPE_AI.mq5:1052-1055` — không stack-agnostic.
  - License cứng đến 2027-01-01, sau đó EA tự remove (`ea/PROTOTYPE_AI.mq5:7`, `ea/PROTOTYPE_AI.mq5:24-38`).
- **Đánh giá dùng lại được / không:** Dùng lại được các pattern order validation/risk sizing/ONNX; phần chiến lược ML là hộp đen, không nên dùng như black-box giao dịch thật khi chưa verify.

### TwisterPro.mq5 (`ea/TwisterPro.mq5`)
- **Mục đích / logic chính:** File chứa toàn bộ MQL5 Standard Library (dòng 1–~8616) + EA scalper M15 đặt BuyStop/SellStop tại swing chưa bị chạm, lọc trend EMA/ATR, risk-based lot, trailing, HUD panel; **chỉ chạy trong Strategy Tester**.
- **Phần kỹ thuật đáng học:**
  - Risk-based lot + giới hạn margin 90% + normalize theo step/min/max: `ea/TwisterPro.mq5:8718-8738`.
  - `StopGuard` gộp stops level + freeze level: `ea/TwisterPro.mq5:8741`.
  - Trailing có stop/freeze guard và chống modify trùng: `ea/TwisterPro.mq5:8742-8755`.
  - Pending có expiry (`ORDER_TIME_SPECIFIED`), kiểm tra margin/stops trước khi gửi: `ea/TwisterPro.mq5:8804-8828`.
  - Signal candle dùng nến M15 đã đóng, có volume filter: `ea/TwisterPro.mq5:8765-8774`.
  - Quản lý thống kê theo deal + cooldown sau SL: `ea/TwisterPro.mq5:8851-8878`.
  - HUD Canvas và P&L labels trên chart (tham khảo UI): `ea/TwisterPro.mq5:8960-9075`.
- **Lỗi / thiếu sót / rủi ro:**
  - **Không thể trade live:** `OnTick` return ngay nếu `!testing` (`ea/TwisterPro.mq5:8830-8831`), `OnInit` chỉ tạo indicator/khởi tạo trade trong `if(testing)` (`ea/TwisterPro.mq5:8884-8892`), panel hiển thị “VIEW ONLY” (`ea/TwisterPro.mq5:8969`).
  - Không gọi `SetTypeFillingBySymbol` trong `OnInit` (`ea/TwisterPro.mq5:8891`); `CTrade` mặc định `ORDER_FILLING_FOK` (`ea/TwisterPro.mq5:1674`).
  - Hardcode broker profiles (Exness ×10, offset/mult) và holiday 2025–2027: `ea/TwisterPro.mq5:8669-8694`; giới hạn 17 entries/ngày: `ea/TwisterPro.mq5:8846`.
  - File nhồi lại toàn bộ thư viện chuẩn (~8.6k dòng) làm phình source và dễ xung đột phiên bản: `ea/TwisterPro.mq5:1-8616`.
  - `OpenPanel`/UI chỉ chạy visual; ít ảnh hưởng logic trade nhưng tăng nợ kỹ thuật.
- **Đánh giá dùng lại được / không:** Dùng lại được các helper sizing/guard/expiry/UI; **không dùng trực tiếp** vì bị khóa live-only-tester và phụ thuộc broker-specific.

### Goldfarm1.mq5 (`ea/Goldfarm1.mq5`)
- **Mục đích / logic chính:** EA grid/DCA nhiều tầng cho XAUUSD: 10 nhóm lot, DCA theo khoảng cách pips, hedge ngược chiều từ lệnh thứ N, sniper pruning (đóng winner bù loser), trailing theo money, cycle close theo lợi nhuận, equity SL.
- **Phần kỹ thuật đáng học:**
  - `SetTypeFillingBySymbol(_Symbol)` đúng chuẩn broker: `ea/Goldfarm1.mq5:281`.
  - Auto lot theo tầng và normalize step/min/max: `ea/Goldfarm1.mq5:234-254`.
  - Lọc spread trước khi vào lệnh: `ea/Goldfarm1.mq5:616-617`.
  - Cooldown sau khi clear cycle: `ea/Goldfarm1.mq5:602-607`.
  - Emergency money SL toàn cycle: `ea/Goldfarm1.mq5:592-600`.
  - Dashboard trạng thái basket/hedge/trailing: `ea/Goldfarm1.mq5:803-822`.
- **Lỗi / thiếu sót / rủi ro:**
  - **Bảo mật:** hardcode license key trong source: `ea/Goldfarm1.mq5:23`; log account login: `ea/Goldfarm1.mq5:300`.
  - Không có SL cho lệnh đầu, DCA và hedge (`sl=0.0`): `ea/Goldfarm1.mq5:649-651`, `ea/Goldfarm1.mq5:689-711`, `ea/Goldfarm1.mq5:738-740`.
  - `CloseAllPositions(0)` đóng mọi vị thế cùng symbol bất kể magic (kể cả lệnh tay/EA khác): `ea/Goldfarm1.mq5:360-372`, được gọi ở `ea/Goldfarm1.mq5:586`, `ea/Goldfarm1.mq5:597`.
  - Hedge DCA `h_lot = last_lot * InpHedgeDCAMult` không normalize step/min/max: `ea/Goldfarm1.mq5:768-771`, `ea/Goldfarm1.mq5:789-792`.
  - `InpSideMode == 0` (“Both”) luôn mở BUY starter: `ea/Goldfarm1.mq5:625-632`; `main_type` lấy theo phần tử cuối cùng thu được (`ea/Goldfarm1.mq5:347`) → basket trộn chiều có thể xử lý sai.
  - `InpUseNewsFilter` khai báo nhưng không được dùng; MACD/ATR/ADX handle được tạo nhưng không dùng trong `CheckEntryFilter` (chỉ RSI/EMA): `ea/Goldfarm1.mq5:188-196`, `ea/Goldfarm1.mq5:291-296`, `ea/Goldfarm1.mq5:378-430`.
  - Filter đọc `buf[0]` (nến đang chạy) nên tín hiệu có thể thay đổi trong nến: `ea/Goldfarm1.mq5:388-391`, `ea/Goldfarm1.mq5:401-404`, `ea/Goldfarm1.mq5:423-426`.
  - Trailing profit tính `pip_profit` bằng công thức xấp xỉ `profit/(volume*100)` và ngưỡng launch trộn đơn vị giá/USD: `ea/Goldfarm1.mq5:521-524`.
  - Không check stops level, grid + hedge không giới hạn rủi ro thực tế.
- **Đánh giá dùng lại được / không:** Không nên dùng nguyên; chỉ tham khảo dashboard/cooldown/emergency SL và cách normalize lot.

### My AI Gold.mq5 (`ea/My AI Gold.mq5`)
- **Mục đích / logic chính:** EA decompile (manual mapping từ OBJ) cho XAUUSD: tín hiệu CCI H1 vượt ±100 theo giờ, so khớp bảng 713 pattern CCI đa khung (M15/M30/H1/H4/D1), lọc giờ theo GMT, spread, lịch tin US, đóng trước cuối tuần, trailing SL, phục hồi volume sau chuỗi thua.
- **Phần kỹ thuật đáng học:**
  - Tự suy server GMT offset live/tester từ chuyển weekend H1: `ea/My AI Gold.mq5:375-418`.
  - Time filter hỗ trợ giờ qua đêm: `ea/My AI Gold.mq5:428-444`; weekly close theo session hoặc giờ cấu hình: `ea/My AI Gold.mq5:471-484`.
  - News filter Calendar API với cache theo phút: `ea/My AI Gold.mq5:486-531`.
  - Check stops level, margin, volume limit/step min/max trước khi gửi: `ea/My AI Gold.mq5:577-632`, `ea/My AI Gold.mq5:649-671`.
  - Trailing SL theo `TrailStart`, `TrailFrom`, `TrailStep`: `ea/My AI Gold.mq5:699-738`.
  - Chỉ evaluate signal một lần mỗi nến H1: `ea/My AI Gold.mq5:1606-1610`.
  - Panel Canvas + nén skin BGRA nhúng trong source: `ea/My AI Gold.mq5:356-372`, `ea/My AI Gold.mq5:1629-1635`.
- **Lỗi / thiếu sót / rủi ro:**
  - `MatchPattern` dùng CCI shift 0 (nến đang chạy) cho cả 5 khung → feature thay đổi/repaint trong nến: `ea/My AI Gold.mq5:1472-1498`.
  - Không set filling mode; `CTrade` tạo local nhiều nơi với mặc định FOK: `ea/My AI Gold.mq5:638`, `ea/My AI Gold.mq5:691`, `ea/My AI Gold.mq5:706` (rủi ro 10030).
  - `Sleep(18000)` sau lỗi gửi lệnh, lặp 3 lần (block terminal tới 54 giây): `ea/My AI Gold.mq5:674-679`.
  - Hardcode bỏ qua ngày `day_of_year` 245–247 mọi năm và `year<2016`: `ea/My AI Gold.mq5:1552-1555`.
  - “Tester probe” tự mở/đóng lệnh thử trong tester mỗi lần chạy: `ea/My AI Gold.mq5:1558-1563`.
  - Recovery volume có thể martingale theo `Rcof` và quét toàn bộ history mỗi lần tính: `ea/My AI Gold.mq5:541-575`, `ea/My AI Gold.mq5:583-594`; cap max lot nhưng không cap rủi ro theo equity.
  - `StringFind("JPY", AccountInfoString(ACCOUNT_CURRENCY))` đảo thứ tự text/search (chỉ đúng khi currency đúng là “JPY”): `ea/My AI Gold.mq5:589`.
  - `MarketSession()` chỉ xét session index 0: `ea/My AI Gold.mq5:459-469`; bảng pattern/skip row là dữ liệu decompile khó kiểm chứng: `ea/My AI Gold.mq5:753-1468`, `ea/My AI Gold.mq5:1505-1508`.
- **Đánh giá dùng lại được / không:** Chỉ tham khảo các helper thời gian/news/stop; **không dùng** phần pattern/OBJ mapping và code decompile này cho live.

### FirstFVG-Final.mq5 (`ea/FirstFVG-Final.mq5`)
- **Mục đích / logic chính:** Indicator đưa alert chiến lược “First Candle Rule” (ICT/SMC): lấy range nến đầu phiên NY 9:30–10:00, chờ sweep high/low, tìm FVG 3 nến, đặt limit ảo tại FVG, alert khi khớp/BE. **Không đặt lệnh thật**.
- **Phần kỹ thuật đáng học:**
  - Tính giờ phiên server theo DST Mỹ (chỉnh theo `Broker_Server_GMT_Offset`): `ea/FirstFVG-Final.mq5:252-270`.
  - Vẽ box range/killzone/SL/TP/entry/BE trực quan: `ea/FirstFVG-Final.mq5:165-222`.
  - Alert có lọc new bar, popup/push/email: `ea/FirstFVG-Final.mq5:224-242`.
  - Tách logic sweep, FVG, pending, trigger: `ea/FirstFVG-Final.mq5:106-135`.
- **Lỗi / thiếu sót / rủi ro:**
  - **Live/backtest divergence & lookahead ngay trong range:** `SetFirstCandleRange` chạy khi gặp bar đầu phiên (`ea/FirstFVG-Final.mq5:96-99`) nhưng loop gom tất cả nến đến `start+30 phút` (`ea/FirstFVG-Final.mq5:153-163`). Trên live lúc mới mở nến chỉ có bar hiện tại nên range bị đóng băng theo high/low tick đầu tiên; trong backtest lại có đủ 30 phút tương lai.
  - Nếu attach sau giờ bắt đầu phiên, range không bao giờ được set trong ngày: `ea/FirstFVG-Final.mq5:96-99`.
  - `OnCalculate` xử lý cả nến đang chạy `i = rates_total-1` (`ea/FirstFVG-Final.mq5:82-85`); trigger dùng `high[i]/low[i]` của nến chưa đóng (`ea/FirstFVG-Final.mq5:129-134`), `ProcessTrade` ghi `time[i]` hiện tại → alert/trạng thái có thể repaint; `IsNewBar()` chỉ gate alert, không gate logic.
  - Alert ghi “nếu giá đi qua Breakeven rồi quay lại cắn limit thì bỏ lệnh” nhưng code không hề hủy pending khi giá chạm BE: `ea/FirstFVG-Final.mq5:129-133`, `ea/FirstFVG-Final.mq5:229-232`.
  - Alert BE chỉ kiểm tra high/low sau khi có active signal, không kiểm tra SL có bị chạm trước hay không: `ea/FirstFVG-Final.mq5:137-141`.
  - `prev_calculated - 3` xử lý lại 3 nến cũ mỗi lần tính lại nhưng state chỉ reset theo ngày: `ea/FirstFVG-Final.mq5:82`, `ea/FirstFVG-Final.mq5:90-94` — có thể lặp/khôi phục trạng thái không đúng.
  - GMT offset broker nhập tay: `ea/FirstFVG-Final.mq5:14`; không có quản lý lệnh/SL thật.
- **Đánh giá dùng lại được / không:** Dùng lại được ý tưởng session DST + visualization + alert framework; **không** tin logic live do bug range; cần sửa thành cập nhật range rolling theo 30 phút và chỉ xử lý nến đóng.

### ICT London sweep - Final.mq5 (`ea/ICT London sweep - Final.mq5`)
- **Mục đích / logic chính:** Indicator alert chiến lược ICT: tính range phiên Á, trong London tìm sweep high/low Á, chờ FVG đối chiều để đặt limit ảo tại FVG, SL ngoài extreme London, TP theo RR, alert khớp/BE. **Không đặt lệnh thật**.
- **Phần kỹ thuật đáng học:**
  - `SetAsiaRange` quét lại nến đã có trong ngày theo giờ Á, nên attach trễ vẫn lấy được range (khác FVG): `ea/ICT London sweep - Final.mq5:141-151`.
  - Tách state theo ngày (sweep/pending/active): `ea/ICT London sweep - Final.mq5:134-139`.
  - Tính giờ London/Asia theo NY + DST: `ea/ICT London sweep - Final.mq5:239-254`.
  - Alert popup/push/mail và vẽ box session/trade: `ea/ICT London sweep - Final.mq5:189-229`.
- **Lỗi / thiếu sót / rủi ro:**
  - Cùng lỗi xử lý nến đang chạy `i=rates_total-1` (`ea/ICT London sweep - Final.mq5:76-79`); trigger dùng high/low nến chưa đóng (`ea/ICT London sweep - Final.mq5:116-121`) → có thể repaint.
  - Alert BE không kiểm tra SL có bị chạm trước và không hủy pending sau BE dù text hướng dẫn: `ea/ICT London sweep - Final.mq5:116-129`, `ea/ICT London sweep - Final.mq5:194`.
  - `prev_calculated - 3` xử lý lại 3 nến cũ với state không reset theo bar: `ea/ICT London sweep - Final.mq5:76`, `ea/ICT London sweep - Final.mq5:79-87`.
  - `SetAsiaRange` dùng `barTime.day != current_day` để break, không kiểm tra tháng/năm: `ea/ICT London sweep - Final.mq5:144-146` (chỉ ảnh hưởng boundary hiếm).
  - Broker GMT offset nhập tay: `ea/ICT London sweep - Final.mq5:14`; không quản lý lệnh thực.
- **Đánh giá dùng lại được / không:** Tái sử dụng concept session/sweep/FVG và visual; cần sửa non-repaint + hủy pending/BE + SL tracking nếu muốn làm EA.

### Smart_Money_Order_Block_Choc.mq5 (`ea/Smart_Money_Order_Block_Choc.mq5`)
- **Mục đích / logic chính:** EA (UTF-16) trade Order Block ANN/SMC theo xác nhận taper/engulf trên khung nhỏ, đặt BuyStop/SellStop grid quanh giá, quản lý equity stop/BE/trailing và gắn SL/TP muộn cho vị thế mới.
- **Phần kỹ thuật đáng học:**
  - Ý tưởng equity manager (money SL/equity BE/trail) và panel chart: `ea/Smart_Money...:271-363`, `ea/Smart_Money...:1783-1864`.
  - Tách bước add SL/TP/BE/trailing cho vị thế: `ea/Smart_Money...:503-660`.
  - Signal dùng nến khung nhỏ đã đóng (`shift 1`) + thân nến engulf: `ea/Smart_Money...:420-475`.
  - Có helper kiểm tra filling type (nhưng không dùng): `ea/Smart_Money...:1857-1864`.
- **Lỗi / thiếu sót / rủi ro:**
  - `OnInit` không gọi `m_symbol.Name(_Symbol)/Refresh()`, không set magic/filling cho `m_trade` (`ea/Smart_Money...:79-92`); nhưng `PendCond` dùng `m_symbol.Name()` trong BuyStop/SellStop (`ea/Smart_Money...:404,412`) và `m_symbol.StopsLevel()` (`ea/Smart_Money...:385-387`) → kiểm tra stops level có thể vô hiệu.
  - `OnTick` lấy `PositionGetString(POSITION_SYMBOL)` khi chưa select position: `ea/Smart_Money...:112`; dùng giá trị này để tính digits/spread → có thể rỗng/sai.
  - Pending BuyStop/SellStop đặt không SL/TP: `ea/Smart_Money...:403-412`; SL/TP chỉ được gắn nếu `PositionGetInteger(POSITION_TIME) > TimeCurrent()-PositionOpenWithin` (mặc định 300 giây): `ea/Smart_Money...:510-517`, `ea/Smart_Money...:558-565` → sau 5 phút hoặc EA restart, lệnh có thể không bao giờ có SL/TP.
  - Bug công thức TP phía SELL dùng nhầm `InpStopLossPoints`: `ea/Smart_Money...:534`.
  - `CheckTradingTime()` chỉ bật/tắt khi chuỗi `HH:MM` trùng chính xác Start/End: `ea/Smart_Money...:481-495`, `ea/Smart_Money...:383`; nếu EA khởi động trong khung giờ hoặc lỡ phút thì `TradingIsAllowed` kẹt false, pending bị xóa.
  - `ClosePositions()` không lọc magic, đóng mọi position cùng symbol: `ea/Smart_Money...:1743-1756`; `DeletePendingOrder` không lọc magic: `ea/Smart_Money...:785-805`.
  - `CalculateTotalProfit()` cộng `AccountInfoDouble(ACCOUNT_COMMISSION_BLOCKED)` cho mỗi position: `ea/Smart_Money...:1759-1778`.
  - `OrderTest` hardcode mở cả Buy+Sell 0.1 trong tester: `ea/Smart_Money...:364-369`.
  - Không set filling mode rõ ràng, không có giới hạn thua theo % balance (equity SL scale thô theo `Lots`): `ea/Smart_Money...:271-281`.
- **Đánh giá dùng lại được / không:** **Không dùng lại** (rất nhiều bug tiền/lệnh); nếu cần học có thể tham khảo ý tưởng equity trail, nhưng phải viết mới hoàn toàn.

### News_Stopper_MT5_TiengViet.mq5 (`ea/News_Stopper_MT5_TiengViet.mq5`)
- **Mục đích / logic chính:** Không phải mã MQL5. File là trang HTML đã lưu từ web (`<!DOCTYPE html>`, title “App unavailable in region | Claude by Anthropic”), kích thước ~464 KB, không có `OnInit/OnTick/#property/input` MQL5 nào.
- **Phần kỹ thuật đáng học:** Không có.
- **Lỗi / thiếu sót / rủi ro:** Nội dung là HTML/CSS/JS của trang Claude (có thể bị chặn vùng), không compile được trong MetaEditor; không thể xem là source EA News Stopper: `ea/News_Stopper_MT5_TiengViet.mq5:1` (và toàn bộ file đến dòng 3085).
- **Đánh giá dùng lại được / không:** **Loại bỏ**; cần tải lại đúng file `.mq5` từ nguồn gốc (hoặc tìm bản mã nguồn khác) trước khi audit.
