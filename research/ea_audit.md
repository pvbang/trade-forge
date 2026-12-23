# EA Audit — kiểm toán source WIP trong `ea/`

Nguyên tắc: `ea/` read-only; mọi phát hiện kèm `file:line`. Tổng hợp 2 lô audit.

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


---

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
