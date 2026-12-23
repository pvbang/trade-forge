//+------------------------------------------------------------------+
//|                                  VuTruEA_SMC_ICT_PatternSR.mq5    |
//|                Copyright 2026, Đỗ Thành Công - Vũ Trụ EA Forex    |
//|                                            https://t.me/vutruea   |
//+------------------------------------------------------------------+
//| CHIẾN LƯỢC TỔNG HỢP: HỖ TRỢ/KHÁNG CỰ + MÔ HÌNH GIÁ + SMC + ICT    |
//|                                                                  |
//|  D1  : bối cảnh lớn, cấu trúc BOS/CHoCH, S/R dài hạn, mô hình     |
//|  H4  : 19 mô hình giá (18 + Kim cương), hướng ưu tiên, S/R        |
//|  H1  : dealing range Premium/Discount, thanh khoản H1             |
//|  M15 : BSL/SSL, EQH/EQL, PDH/PDL, PWH/PWL, Asian High/Low         |
//|  M5  : Sweep / Retest -> MSS -> Displacement -> hồi FVG/OB        |
//|                                                                  |
//|  Chuỗi xác nhận: Vùng/POI -> quét thanh khoản -> MSS ->           |
//|  displacement -> hồi về FVG/OB -> chấm điểm -> vào lệnh.          |
//|  Chỉ dùng nến đã đóng để xác nhận. Không repaint tín hiệu.        |
//|                                                                  |
//|  CÀI ĐẶT:                                                         |
//|   1. Copy file vào MQL5/Experts/ rồi F7 trong MetaEditor          |
//|   2. Gắn EA lên chart M5 của XAUUSD (hoặc symbol bất kỳ)          |
//|   3. Bật "Algo Trading". Tài khoản Hedging được khuyến nghị.      |
//|   4. Đặt đúng GMT offset máy chủ khi chạy Strategy Tester.        |
//|                                                                  |
//|  CẢNH BÁO: Không có mô hình nào đảm bảo lợi nhuận. Hãy backtest   |
//|  dữ liệu tick chất lượng cao, forward test demo trước khi chạy    |
//|  tiền thật. Điểm số không phải xác suất thắng.                    |
//+------------------------------------------------------------------+
#property copyright "Copyright 2026, Đỗ Thành Công - Vũ Trụ EA Forex"
#property link      "https://t.me/vutruea"
#property version   "1.00"
#property description "SMC + ICT + Hỗ trợ/Kháng cự + Mô hình giá đa khung D1/H4/H1/M15/M5"
#property description "Không cam kết lợi nhuận. Backtest và chạy demo trước khi dùng tiền thật."

#include <Trade\Trade.mqh>

//+------------------------------------------------------------------+
//| ENUMS                                                            |
//+------------------------------------------------------------------+
enum ENUM_CTX_MODE
{
   CTX_STRICT      = 0, // A. Đồng thuận nghiêm ngặt (D1 = H4)
   CTX_H4_MAIN     = 1, // B. H4 là hướng chính, D1 lọc bối cảnh
   CTX_INDEPENDENT = 2  // C. Giao dịch độc lập theo setup
};

enum ENUM_POI_MODE
{
   POI_FVG    = 0, // Chỉ FVG (hoặc IFVG)
   POI_OB     = 1, // Chỉ Order Block
   POI_FVG_OB = 2  // FVG hoặc OB (ưu tiên vùng trùng nhau)
};

enum ENUM_ENTRY_TRIG
{
   TRIG_CLOSE_CONFIRM = 0, // Nến M5 đóng xác nhận tại POI
   TRIG_TOUCH         = 1, // Giá chạm POI (sau khi MSS đã đóng nến)
   TRIG_LIMIT         = 2  // Đặt lệnh Limit sẵn tại POI
};

enum ENUM_LIMIT_LEVEL
{
   LIMIT_EDGE = 0, // Mép POI
   LIMIT_CE   = 1  // 50% POI (CE)
};

enum ENUM_SL_MODE
{
   SL_STRUCTURE = 0, // Theo cấu trúc (ngoài đáy/đỉnh sweep)
   SL_ATR       = 1, // Theo ATR khung thanh khoản
   SL_FIXED     = 2, // Cố định (pip)
   SL_USD       = 3  // Theo USD (dùng lot cố định)
};

enum ENUM_TP_MODE
{
   TP_RR        = 0, // Theo R:R
   TP_LIQUIDITY = 1, // Theo thanh khoản / S-R đối diện
   TP_COMBINED  = 2  // Kết hợp: R:R nhưng ưu tiên thanh khoản gần hơn
};

enum ENUM_TRAIL_MODE
{
   TRAIL_NONE  = 0, // Không trailing
   TRAIL_SWING = 1, // Theo swing khung vào lệnh
   TRAIL_ATR   = 2  // Theo ATR khung vào lệnh
};

enum ENUM_OB_ZONE
{
   OB_BODY = 0, // Thân nến
   OB_WICK = 1  // Toàn bộ High-Low
};

//+------------------------------------------------------------------+
//| INPUTS                                                           |
//+------------------------------------------------------------------+
input group "=== 1. KHUNG THỜI GIAN ==="
input ENUM_TIMEFRAMES InpTF_Context = PERIOD_D1;  // Khung bối cảnh lớn
input ENUM_TIMEFRAMES InpTF_Pattern = PERIOD_H4;  // Khung mô hình chính
input ENUM_TIMEFRAMES InpTF_Confirm = PERIOD_H1;  // Khung xác nhận / dealing range
input ENUM_TIMEFRAMES InpTF_Liq     = PERIOD_M15; // Khung thanh khoản / POI
input ENUM_TIMEFRAMES InpTF_Entry   = PERIOD_M5;  // Khung vào lệnh

input group "=== 2. HƯỚNG & CHẾ ĐỘ D1/H4 ==="
input ENUM_CTX_MODE InpCtxMode     = CTX_H4_MAIN; // Chế độ khi D1/H4 mâu thuẫn
input bool   InpAllowBuy           = true;  // Cho phép BUY
input bool   InpAllowSell          = true;  // Cho phép SELL
input bool   InpAllowCounterAtZone = true;  // Cho phép ngược H4 khi giá ở S/R lớn / Discount-Premium
input double InpCounterRiskMult    = 0.5;   // Hệ số rủi ro khi ngược bối cảnh

input group "=== 3. SWING & CẤU TRÚC ==="
input int    InpSwingHTF = 3;    // Số nến trái/phải xác nhận swing D1/H4/H1
input int    InpSwingLTF = 2;    // Số nến trái/phải xác nhận swing M15/M5
input int    InpBarsHTF  = 300;  // Số nến lịch sử khung lớn
input int    InpBarsLTF  = 500;  // Số nến lịch sử khung nhỏ

input group "=== 4. MÔ HÌNH GIÁ (D1/H4) ==="
input bool   InpUsePatterns      = true;  // Bật module mô hình giá
input bool   InpPatScanD1        = true;  // Quét thêm mô hình trên khung bối cảnh
input bool   InpPat01_Broadening = true;  // 01 Mô hình loa (Broadening)
input bool   InpPat02_Funnel     = true;  // 02 Mô hình phễu (hội tụ - quy ước riêng)
input bool   InpPat03_Cup        = true;  // 03 Cốc / Cốc tay cầm
input bool   InpPat04_InvCup     = true;  // 04 Cốc ngược
input bool   InpPat05_HS         = true;  // 05 Vai - Đầu - Vai
input bool   InpPat06_IHS        = true;  // 06 Vai - Đầu - Vai ngược
input bool   InpPat07_DTop       = true;  // 07 Hai đỉnh
input bool   InpPat08_DBot       = true;  // 08 Hai đáy
input bool   InpPat09_TTop       = true;  // 09 Ba đỉnh
input bool   InpPat10_TBot       = true;  // 10 Ba đáy
input bool   InpPat11_BullFlag   = true;  // 11 Cờ tăng
input bool   InpPat12_BearFlag   = true;  // 12 Cờ giảm
input bool   InpPat13_BullPenn   = true;  // 13 Pennant tăng
input bool   InpPat14_BearPenn   = true;  // 14 Pennant giảm
input bool   InpPat15_AscTri     = true;  // 15 Tam giác tăng
input bool   InpPat16_DescTri    = true;  // 16 Tam giác giảm
input bool   InpPat17_SymTri     = true;  // 17 Tam giác cân
input bool   InpPat18_Wedge      = true;  // 18 Nêm tăng / Nêm giảm
input bool   InpPat19_Diamond    = false; // 19 Kim cương (bổ sung)
input double InpPatTolATR        = 0.5;   // Sai số đỉnh/đáy bằng nhau (x ATR)
input double InpPatMinHeightATR  = 1.0;   // Chiều cao tối thiểu mô hình (x ATR)
input double InpPatFlatATR       = 0.35;  // Ngưỡng cạnh "ngang" (x ATR)
input int    InpPatMinBars       = 10;    // Độ rộng tối thiểu (nến)
input int    InpPatMaxBars       = 150;   // Độ rộng tối đa (nến)
input int    InpPatMaxAgeBars    = 20;    // Hiệu lực sau breakout (nến khung mô hình)
input double InpPoleMinATR       = 2.5;   // Cán cờ tối thiểu (x ATR)
input int    InpPoleMaxBars      = 12;    // Cán cờ dài tối đa (nến)
input int    InpCupMinBars       = 20;    // Cốc: độ rộng tối thiểu (nến)
input double InpCupRoundPct      = 0.25;  // Cốc: tỷ lệ nến nằm ở vùng đáy (độ tròn)

input group "=== 5. HỖ TRỢ / KHÁNG CỰ (D1 + H4) ==="
input double InpSRMergeATR   = 0.6;  // Gộp swing thành vùng (x ATR H4)
input int    InpSRMinTouches = 2;    // Số lần chạm tối thiểu (swing D1 luôn được giữ)
input double InpSRNearATR    = 0.3;  // Coi là "tại vùng" khi cách vùng (x ATR H4)
input int    InpSRMaxZones   = 14;   // Số vùng tối đa giữ lại

input group "=== 6. SMC: THANH KHOẢN, MSS, OB, FVG ==="
input bool   InpUseSweep         = true;  // Kích hoạt setup bằng Liquidity Sweep
input bool   InpLiqPDHL          = true;  // Thanh khoản PDH/PDL
input bool   InpLiqPWHL          = true;  // Thanh khoản PWH/PWL
input bool   InpLiqAsian         = true;  // Thanh khoản Asian High/Low
input bool   InpLiqH1            = true;  // Thanh khoản swing khung xác nhận (H1)
input bool   InpLiqEQ            = true;  // Thanh khoản EQH/EQL
input double InpEQTolATR         = 0.15;  // Sai số EQH/EQL (x ATR M15)
input int    InpLiqSwingCount    = 12;    // Số swing M15 mỗi phía làm thanh khoản
input int    InpSweepReclaimBars = 3;     // Số nến M5 tối đa để quay lại sau khi quét
input double InpSweepMaxATR      = 1.5;   // Độ xuyên tối đa khi quét (x ATR M15)
input int    InpMSSMaxBars       = 24;    // Số nến M5 tối đa chờ MSS sau trigger
input bool   InpRequireDisp      = true;  // Bắt buộc Displacement
input double InpDispBodyATR      = 1.0;   // Displacement: thân nến >= x ATR M5
input double InpDispBodyRatio    = 0.6;   // Displacement: thân / biên độ nến tối thiểu
input bool   InpUseFVG           = true;  // Dùng FVG
input double InpFVGMinATR        = 0.1;   // FVG tối thiểu (x ATR M5)
input bool   InpUseIFVG          = true;  // Dùng IFVG khi không có FVG
input bool   InpUseOB            = true;  // Dùng Order Block
input ENUM_OB_ZONE InpOBZone     = OB_BODY; // Vùng Order Block

input group "=== 7. ICT ==="
input bool   InpUsePD           = true;  // Premium/Discount (cộng điểm)
input bool   InpRequirePD       = false; // Bắt buộc BUY ở Discount / SELL ở Premium
input bool   InpUseOTE          = true;  // OTE (cộng điểm khi trùng POI)
input double InpOTEMin          = 0.62;  // OTE từ (Fibo hồi)
input double InpOTEMax          = 0.79;  // OTE đến (Fibo hồi)
input bool   InpUseKillZone     = true;  // Kill Zone (cộng điểm)
input bool   InpRequireKillZone = false; // Chỉ vào lệnh trong Kill Zone
input string InpKZ_London       = "02:00-05:00"; // London Kill Zone (giờ New York)
input string InpKZ_NewYork      = "07:00-10:00"; // New York Kill Zone (giờ New York)
input string InpAsianSession    = "19:00-00:00"; // Phiên Á lấy Asian High/Low (giờ New York)
input bool   InpUsePO3          = false; // PO3: chỉ nhận sweep Asian/PDH/PDL/PWH/PWL
input bool   InpUseBORetest     = true;  // Kích hoạt setup bằng Breakout-Retest mô hình
input double InpRetestTolATR    = 0.3;   // Sai số retest vùng phá vỡ (x ATR M15)
input bool   InpUseSMT          = false; // SMT Divergence (cộng điểm)
input string InpSMTSymbol       = "XAGUSD"; // Mã so sánh SMT (đúng tên trên broker)
input bool   InpSMTInverse      = false; // Tương quan nghịch (ví dụ DXY)

input group "=== 8. MÚI GIỜ MÁY CHỦ ==="
input bool   InpAutoGMTLive = true;  // Tự tính GMT offset khi chạy live
input int    InpServerGMT   = 0;     // GMT offset máy chủ (dùng trong Tester)
input bool   InpServerUSDST = false; // Máy chủ đổi giờ theo DST Mỹ (+1 giờ mùa hè)

input group "=== 9. VÀO LỆNH & CHẤM ĐIỂM ==="
input ENUM_POI_MODE    InpPOIMode    = POI_FVG_OB;         // Loại POI vào lệnh
input ENUM_ENTRY_TRIG  InpEntryTrig  = TRIG_CLOSE_CONFIRM; // Cách vào lệnh
input ENUM_LIMIT_LEVEL InpLimitLevel = LIMIT_CE;           // Mức đặt lệnh Limit
input int    InpSetupExpiryBars = 36;  // Hết hạn chờ hồi về POI (nến M5)
input double InpCancelRunR      = 2.0; // Hủy setup nếu giá chạy xa (x R) mà chưa hồi
input int    InpMinScore        = 8;   // Điểm tối thiểu để vào lệnh

input group "=== 10. STOP LOSS / TAKE PROFIT ==="
input ENUM_SL_MODE InpSLMode = SL_STRUCTURE; // Kiểu Stop Loss
input double InpSLBufferATR  = 0.2;   // Buffer SL cấu trúc (x ATR M5)
input double InpSL_ATRMult   = 1.5;   // SL theo ATR M15 (hệ số)
input double InpSL_FixedPips = 500;   // SL cố định (pip; vàng 1 pip = 0.01)
input double InpSL_USD       = 50;    // SL theo USD (với lot cố định)
input double InpMinSL_ATR    = 0.3;   // SL tối thiểu (x ATR M15)
input double InpMaxSL_ATR    = 4.0;   // SL tối đa (x ATR M15), vượt thì bỏ qua
input ENUM_TP_MODE InpTPMode = TP_COMBINED; // Kiểu Take Profit
input double InpTP1_R        = 1.0;   // TP1 (R)
input double InpTP2_R        = 2.0;   // TP2 (R)
input double InpTP3_R        = 3.0;   // TP3 (R) - TP cuối
input double InpMinRR        = 2.0;   // R:R tối thiểu tới TP cuối
input double InpMinRoomR     = 1.0;   // Khoảng trống tối thiểu tới S/R đối diện (R)
input double InpPartial1Pct  = 30;    // % khối lượng chốt tại TP1
input double InpPartial2Pct  = 30;    // % khối lượng chốt tại TP2

input group "=== 11. HÒA VỐN & TRAILING ==="
input bool   InpUseBE        = true;  // Dời SL về hòa vốn
input double InpBE_R         = 1.0;   // Dời hòa vốn khi đạt (R)
input double InpBE_LockR     = 0.05;  // Khóa thêm lợi nhuận khi hòa vốn (R)
input ENUM_TRAIL_MODE InpTrailMode = TRAIL_SWING; // Kiểu trailing
input double InpTrailStartR  = 1.5;   // Bắt đầu trailing khi đạt (R)
input double InpTrailATRMult = 1.5;   // Trailing theo ATR M5 (hệ số)

input group "=== 12. QUẢN LÝ VỐN ==="
input bool   InpUseRiskPct       = true;  // Tính lot theo % rủi ro
input double InpRiskPct          = 0.5;   // % rủi ro mỗi lệnh
input double InpFixedLot         = 0.01;  // Lot cố định (khi tắt % rủi ro / SL theo USD)
input double InpMaxLot           = 5.0;   // Lot tối đa
input double InpCommissionPerLot = 0.0;   // Commission khứ hồi mỗi lot (tiền tài khoản)
input int    InpMaxPositions     = 2;     // Số lệnh (kể cả Limit) tối đa
input double InpMaxTotalRiskPct  = 2.0;   // Tổng rủi ro lệnh đang mở tối đa (%)
input double InpMaxDailyLossPct  = 3.0;   // Lỗ tối đa trong ngày (%), 0 = tắt
input double InpMaxWeeklyLossPct = 6.0;   // Lỗ tối đa trong tuần (%), 0 = tắt
input int    InpMaxConsecLoss    = 3;     // Chuỗi thua tối đa, 0 = tắt
input int    InpPauseHours       = 24;    // Tạm dừng sau chuỗi thua (giờ)

input group "=== 13. BỘ LỌC ==="
input double InpMaxSpreadPips = 50;    // Spread tối đa (pip)
input bool   InpUseATRFilter  = true;  // Lọc ATR bất thường (M5)
input double InpATRRatioMin   = 0.5;   // ATR14 / ATR100 tối thiểu
input double InpATRRatioMax   = 3.0;   // ATR14 / ATR100 tối đa
input bool   InpUseTimeWindow = false; // Giới hạn giờ giao dịch (giờ máy chủ)
input string InpTradeWindow   = "01:00-23:00"; // Khung giờ cho phép (giờ máy chủ)
input bool   InpUseNews       = true;  // Lọc tin mạnh (lịch kinh tế MT5, chỉ chạy live)
input string InpNewsCurrency  = "USD"; // Tiền tệ lọc tin
input int    InpNewsBeforeMin = 30;    // Ngừng vào lệnh trước tin (phút)
input int    InpNewsAfterMin  = 30;    // Ngừng vào lệnh sau tin (phút)
input bool   InpUseEMAFilter  = false; // Lọc EMA khung xác nhận (tùy chọn)
input int    InpEMAPeriod     = 200;   // Chu kỳ EMA
input bool   InpUseRSIFilter  = false; // Lọc RSI khung vào lệnh (tùy chọn)
input int    InpRSIPeriod     = 14;    // Chu kỳ RSI
input double InpRSIUpper      = 70;    // Không BUY khi RSI trên mức này
input double InpRSILower      = 30;    // Không SELL khi RSI dưới mức này

input group "=== 14. HIỂN THỊ & HỆ THỐNG ==="
input bool   InpShowDashboard = true;        // Hiển thị bảng điều khiển
input bool   InpDrawObjects   = true;        // Vẽ vùng / nhãn lên chart
input bool   InpLogCSV        = false;       // Ghi log CSV (thư mục MQL5/Files)
input long   InpMagic         = 26121101;    // Magic Number
input string InpComment       = "VTE_SMCICT"; // Ghi chú lệnh (ngắn)
input int    InpSlippagePts   = 30;          // Trượt giá tối đa (points)
input bool   InpUseAsync      = false;       // Gửi lệnh async (tự tắt trong Tester)

//+------------------------------------------------------------------+
//| CONSTANTS & MACROS                                               |
//+------------------------------------------------------------------+
#define TFI_CTX  0
#define TFI_PAT  1
#define TFI_CONF 2
#define TFI_LIQ  3
#define TFI_ENT  4

#define TF_D g_tf[TFI_CTX]
#define TF_P g_tf[TFI_PAT]
#define TF_C g_tf[TFI_CONF]
#define TF_L g_tf[TFI_LIQ]
#define TF_E g_tf[TFI_ENT]

#define ST_IDLE  0
#define ST_TRIG  1
#define ST_WAIT  2

#define TRG_SWEEP  1
#define TRG_RETEST 2

#define POIT_FVG  1
#define POIT_IFVG 2
#define POIT_OB   3

//+------------------------------------------------------------------+
//| CLASS: DỮ LIỆU MỘT KHUNG THỜI GIAN                               |
//+------------------------------------------------------------------+
class CTF
{
public:
   ENUM_TIMEFRAMES tf;
   int      swLen;
   int      bars;
   int      atrHandle;
   MqlRates r[];
   int      n;
   double   atr;
   datetime lastBarTime;
   bool     ready;
   double   swPrice[];
   datetime swTime[];
   int      swType[];   // 1 = swing high, -1 = swing low
   int      swBar[];    // index series tại lần cập nhật
   int      nsw;
   int      trend;      // 1 tăng, -1 giảm, 0 chưa rõ
   int      evt;        // 1 BOS tăng, 2 CHoCH tăng, -1 BOS giảm, -2 CHoCH giảm
   double   evtLevel;
   datetime evtTime;

            CTF(void)
   {
      tf = PERIOD_CURRENT; swLen = 2; bars = 300; atrHandle = INVALID_HANDLE;
      n = 0; atr = 0; lastBarTime = 0; ready = false; nsw = 0;
      trend = 0; evt = 0; evtLevel = 0; evtTime = 0;
   }

   bool     Init(ENUM_TIMEFRAMES t, int sl, int b)
   {
      tf = t; swLen = (int)MathMax(1, sl); bars = (int)MathMax(150, b);
      ArraySetAsSeries(r, true);
      atrHandle = iATR(_Symbol, tf, 14);
      return(atrHandle != INVALID_HANDLE);
   }

   void     Release(void)
   {
      if(atrHandle != INVALID_HANDLE) IndicatorRelease(atrHandle);
      atrHandle = INVALID_HANDLE;
   }

   // true = có nến mới và dữ liệu đã được dựng lại
   bool     Update(void)
   {
      datetime bt = iTime(_Symbol, tf, 0);
      if(bt == 0) { ready = false; return(false); }
      if(bt == lastBarTime && ready) return(false);
      int got = CopyRates(_Symbol, tf, 0, bars, r);
      if(got < 120) { ready = false; return(false); }
      n = got;
      double ab[];
      ArraySetAsSeries(ab, true);
      if(CopyBuffer(atrHandle, 0, 1, 1, ab) < 1) { ready = false; return(false); }
      atr = ab[0];
      if(atr <= 0) { ready = false; return(false); }
      BuildSwings();
      BuildStructure();
      lastBarTime = bt;
      ready = true;
      return(true);
   }

   void     AddSwing(double p, datetime t, int ty, int b)
   {
      if(nsw >= ArraySize(swPrice)) return;
      swPrice[nsw] = p; swTime[nsw] = t; swType[nsw] = ty; swBar[nsw] = b;
      nsw++;
   }

   // Swing chỉ từ nến đã đóng, đủ swLen nến bên phải => không repaint
   void     BuildSwings(void)
   {
      nsw = 0;
      ArrayResize(swPrice, n); ArrayResize(swTime, n);
      ArrayResize(swType, n);  ArrayResize(swBar, n);
      for(int i = n - 1 - swLen; i >= swLen + 1; i--)
      {
         bool isH = true, isL = true;
         for(int k = 1; k <= swLen; k++)
         {
            if(r[i].high <= r[i - k].high || r[i].high < r[i + k].high) isH = false;
            if(r[i].low  >= r[i - k].low  || r[i].low  > r[i + k].low)  isL = false;
            if(!isH && !isL) break;
         }
         if(isH) AddSwing(r[i].high, r[i].time,  1, i);
         if(isL) AddSwing(r[i].low,  r[i].time, -1, i);
      }
   }

   // BOS / CHoCH theo giá đóng cửa, swing chỉ được dùng khi đã xác nhận
   void     BuildStructure(void)
   {
      trend = 0; evt = 0; evtLevel = 0; evtTime = 0;
      double lastH = 0, lastL = 0;
      bool   hBroken = true, lBroken = true;
      int    p = 0;
      for(int i = n - 1; i >= 1; i--)
      {
         while(p < nsw && swBar[p] - swLen >= i)
         {
            if(swType[p] == 1) { lastH = swPrice[p]; hBroken = false; }
            else               { lastL = swPrice[p]; lBroken = false; }
            p++;
         }
         double c = r[i].close;
         if(!hBroken && lastH > 0 && c > lastH)
         {
            evt = (trend == -1) ? 2 : 1;
            trend = 1; evtLevel = lastH; evtTime = r[i].time; hBroken = true;
         }
         if(!lBroken && lastL > 0 && c < lastL)
         {
            evt = (trend == 1) ? -2 : -1;
            trend = -1; evtLevel = lastL; evtTime = r[i].time; lBroken = true;
         }
      }
   }

   // Swing gần nhất loại ty có thời gian < before
   int      LastSwingIdx(int ty, datetime before)
   {
      for(int k = nsw - 1; k >= 0; k--)
         if(swType[k] == ty && swTime[k] < before) return(k);
      return(-1);
   }

   int      Shift(datetime t)
   {
      return(iBarShift(_Symbol, tf, t, false));
   }
};

//+------------------------------------------------------------------+
//| STRUCTS                                                          |
//+------------------------------------------------------------------+
struct PatInfo
{
   string   name;
   int      tfi;
   int      dir;
   bool     failed;
   double   level;
   datetime tBreak;
   int      age;
   datetime tA;
   double   pA;
   datetime tB;
   double   pB;
};

struct LiqLvl
{
   double   price;
   int      type;     // 1 = BSL (phía trên), -1 = SSL (phía dưới)
   string   name;
   datetime tForm;
   datetime tBreach;
   int      rank;     // 6 PW, 5 PD, 4 Asian, 3 EQ, 2 H1, 1 M15
};

struct SRZone
{
   double lo;
   double hi;
   int    touches;
   bool   d1;
};

struct Setup
{
   int      state;
   int      dir;
   int      trigType;
   string   trigName;
   double   liqPrice;
   datetime liqForm;
   double   extreme;
   datetime tStart;
   datetime tTrig;
   double   mssLevel;
   datetime tMSS;
   bool     disp;
   bool     smt;
   int      poiType;
   double   poiTop;
   double   poiBot;
   datetime poiTime;
   bool     hasFVG;
   bool     hasOB;
   bool     obOverlap;
   double   obTop;
   double   obBot;
   double   impHi;
   double   impLo;
   int      score;
   string   detail;
   ulong    pendTicket;
   datetime lastTry;
};

//+------------------------------------------------------------------+
//| GLOBALS                                                          |
//+------------------------------------------------------------------+
CTrade   trade;
CTF      g_tf[5];
double   g_myPoint      = 0;
bool     g_asyncEnabled = false;
bool     g_ready        = false;
bool     g_builtHTF     = false;
bool     g_builtLiq     = false;
string   g_prefix       = "VTE_SI_";
string   g_status       = "Khởi động";
int      g_hATR100      = INVALID_HANDLE;
int      g_hEMA         = INVALID_HANDLE;
int      g_hRSI         = INVALID_HANDLE;
datetime g_lastEntryBar = 0;
datetime g_lastDash     = 0;

PatInfo  g_pat[];
int      g_npat = 0;
LiqLvl   g_liq[];
int      g_nliq = 0;
SRZone   g_zone[];
int      g_nz = 0;
Setup    g_set[2];
datetime g_lastPOI[2];
string   g_consumed[];
int      g_nconsumed = 0;

// pivot luân phiên dùng cho nhận diện mô hình
double   g_pvP[];
datetime g_pvT[];
int      g_pvTy[];
int      g_pvB[];
int      g_npv = 0;
double   g_patTol = 0, g_patMinH = 0, g_patFlat = 0, g_patATR = 0;

// thống kê rủi ro
double   g_dayPL = 0, g_weekPL = 0;
int      g_consec = 0;
datetime g_lastLossTime = 0;
bool     g_statsDirty = true;

// lịch tin
datetime g_newsTimes[];
datetime g_newsCache = 0;
bool     g_newsWarned = false;

//+------------------------------------------------------------------+
//| TIỆN ÍCH CHUNG                                                   |
//+------------------------------------------------------------------+
string TFStr(ENUM_TIMEFRAMES tf)
{
   string s = EnumToString(tf);
   return(StringSubstr(s, 7));
}

string TrendStr(int t)
{
   if(t == 1)  return("Tăng");
   if(t == -1) return("Giảm");
   return("Chưa rõ");
}

string EvtStr(int e)
{
   if(e == 1)  return("BOS tăng");
   if(e == 2)  return("CHoCH tăng");
   if(e == -1) return("BOS giảm");
   if(e == -2) return("CHoCH giảm");
   return("-");
}

string Px(double p)
{
   return(DoubleToString(p, _Digits));
}

double Ask() { return(SymbolInfoDouble(_Symbol, SYMBOL_ASK)); }
double Bid() { return(SymbolInfoDouble(_Symbol, SYMBOL_BID)); }

double NormalizeLot(double lot)
{
   double minLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double stepLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(stepLot <= 0) stepLot = 0.01;
   lot = MathFloor(lot / stepLot + 1e-9) * stepLot;
   if(lot > maxLot) lot = maxLot;
   if(lot < minLot) lot = 0;
   int dg = (int)MathMax(0, MathCeil(-MathLog10(stepLot)));
   return(NormalizeDouble(lot, dg));
}

double MinLot()
{
   return(SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN));
}

double StopsDist()
{
   long lvl = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   return((double)(lvl + 2) * _Point);
}

// Lỗ (tiền tài khoản) cho 1 lot khi giá đi từ entry tới sl
double LossPerLot(int dir, double entry, double sl)
{
   double p = 0;
   ENUM_ORDER_TYPE ot = (dir == 1) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   if(OrderCalcProfit(ot, _Symbol, 1.0, entry, sl, p) && p < 0) return(-p);
   double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(ts <= 0) return(0);
   return(MathAbs(entry - sl) / ts * tv);
}

// Tiền trên 1 đơn vị giá cho 1 lot
double MoneyPerPriceUnit(int dir, double entry)
{
   double d = 1000 * _Point;
   double l = LossPerLot(dir, entry, entry - dir * d);
   if(d <= 0) return(0);
   return(l / d);
}

double LineAt(int a, double pa, int b, double pb, int k)
{
   if(a == b) return(pb);
   return(pa + (pb - pa) * (double)(a - k) / (double)(a - b));
}

//+------------------------------------------------------------------+
//| THỜI GIAN: GMT máy chủ, giờ New York (DST Mỹ), cửa sổ giờ        |
//+------------------------------------------------------------------+
datetime NthSunday(int year, int mon, int nth)
{
   MqlDateTime st;
   ZeroMemory(st);
   st.year = year; st.mon = mon; st.day = 1;
   datetime t = StructToTime(st);
   TimeToStruct(t, st);
   int firstSun = 1 + (7 - st.day_of_week) % 7;
   st.day = firstSun + 7 * (nth - 1);
   st.hour = 0; st.min = 0; st.sec = 0;
   return(StructToTime(st));
}

bool IsUSDST(datetime utc)
{
   MqlDateTime d;
   TimeToStruct(utc, d);
   datetime s = NthSunday(d.year, 3, 2) + 7 * 3600;   // 02:00 EST = 07:00 UTC
   datetime e = NthSunday(d.year, 11, 1) + 6 * 3600;  // 02:00 EDT = 06:00 UTC
   return(utc >= s && utc < e);
}

int ServerGMTOffset(datetime serverTime)
{
   if(InpAutoGMTLive && !MQLInfoInteger(MQL_TESTER))
   {
      long diff = (long)TimeTradeServer() - (long)TimeGMT();
      return((int)MathRound((double)diff / 3600.0));
   }
   int off = InpServerGMT;
   if(InpServerUSDST && IsUSDST(serverTime - off * 3600)) off += 1;
   return(off);
}

datetime ToNY(datetime serverTime)
{
   datetime utc = serverTime - ServerGMTOffset(serverTime) * 3600;
   int ny = IsUSDST(utc) ? -4 : -5;
   return(utc + ny * 3600);
}

bool ParseHHMM(string hhmm, int &outMin)
{
   string p[];
   StringTrimLeft(hhmm); StringTrimRight(hhmm);
   if(StringSplit(hhmm, ':', p) != 2) return(false);
   int h = (int)StringToInteger(p[0]);
   int m = (int)StringToInteger(p[1]);
   if(h < 0 || h > 23 || m < 0 || m > 59) return(false);
   outMin = h * 60 + m;
   return(true);
}

bool ParseWindow(string win, int &s, int &e)
{
   string p[];
   if(StringSplit(win, '-', p) != 2) return(false);
   return(ParseHHMM(p[0], s) && ParseHHMM(p[1], e));
}

bool MinuteInWindow(int now, int s, int e)
{
   if(s == e) return(true);
   if(s < e)  return(now >= s && now < e);
   return(now >= s || now < e);
}

bool InNYWindow(datetime serverTime, string win)
{
   int s, e;
   if(!ParseWindow(win, s, e)) return(false);
   MqlDateTime t;
   TimeToStruct(ToNY(serverTime), t);
   return(MinuteInWindow(t.hour * 60 + t.min, s, e));
}

bool InServerWindow(datetime serverTime, string win)
{
   int s, e;
   if(!ParseWindow(win, s, e)) return(true);
   MqlDateTime t;
   TimeToStruct(serverTime, t);
   return(MinuteInWindow(t.hour * 60 + t.min, s, e));
}

bool InKillZone(datetime serverTime)
{
   return(InNYWindow(serverTime, InpKZ_London) || InNYWindow(serverTime, InpKZ_NewYork));
}

string KillZoneName(datetime serverTime)
{
   if(InNYWindow(serverTime, InpKZ_London))  return("London");
   if(InNYWindow(serverTime, InpKZ_NewYork)) return("New York");
   return("Ngoài Kill Zone");
}

//+------------------------------------------------------------------+
//| LOG                                                              |
//+------------------------------------------------------------------+
void Log(string msg)
{
   g_status = msg;
   Print("[VTE SMC-ICT] ", msg);
   if(!InpLogCSV) return;
   string fn = "VTE_SMCICT_" + _Symbol + "_" + IntegerToString(InpMagic) + ".csv";
   int h = FileOpen(fn, FILE_READ | FILE_WRITE | FILE_TXT | FILE_SHARE_READ);
   if(h == INVALID_HANDLE) return;
   FileSeek(h, 0, SEEK_END);
   FileWriteString(h, TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS) + ";" + msg + "\r\n");
   FileClose(h);
}

//+------------------------------------------------------------------+
//| GLOBAL VARIABLES: lưu kế hoạch TP1/TP2 của từng lệnh             |
//+------------------------------------------------------------------+
string PlanKey(long id)
{
   return(g_prefix + IntegerToString(InpMagic) + "_" + IntegerToString(id) + "_");
}

double GVGet(string name)
{
   if(GlobalVariableCheck(name)) return(GlobalVariableGet(name));
   return(0);
}

void SavePlan(long id, double tp1, double tp2, double risk, double vol)
{
   string k = PlanKey(id);
   GlobalVariableSet(k + "t1", tp1);
   GlobalVariableSet(k + "t2", tp2);
   GlobalVariableSet(k + "r",  risk);
   GlobalVariableSet(k + "v",  vol);
   GlobalVariableSet(k + "st", 0);
}

void DelPlan(long id)
{
   GlobalVariablesDeleteAll(PlanKey(id));
}

bool PositionExistsById(long id)
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetInteger(POSITION_IDENTIFIER) == id) return(true);
   }
   return(false);
}

void CleanOrphanPlans()
{
   string pre = g_prefix + IntegerToString(InpMagic) + "_";
   int plen = StringLen(pre);
   for(int i = GlobalVariablesTotal() - 1; i >= 0; i--)
   {
      string nm = GlobalVariableName(i);
      if(StringFind(nm, pre) != 0) continue;
      string rest = StringSubstr(nm, plen);
      int us = StringFind(rest, "_");
      if(us <= 0) continue;
      long id = StringToInteger(StringSubstr(rest, 0, us));
      if(PositionExistsById(id)) continue;
      if(OrderSelect((ulong)id)) continue;
      GlobalVariableDel(nm);
   }
}

//+------------------------------------------------------------------+
//| VẼ ĐỐI TƯỢNG                                                     |
//+------------------------------------------------------------------+
void DrawRect(string name, datetime t1, double p1, datetime t2, double p2, color c)
{
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_RECTANGLE, 0, t1, p1, t2, p2);
   else
   {
      ObjectMove(0, name, 0, t1, p1);
      ObjectMove(0, name, 1, t2, p2);
   }
   ObjectSetInteger(0, name, OBJPROP_COLOR, c);
   ObjectSetInteger(0, name, OBJPROP_FILL, true);
   ObjectSetInteger(0, name, OBJPROP_BACK, true);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
}

void DrawLine(string name, datetime t1, double p1, datetime t2, double p2, color c, int style, int width)
{
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_TREND, 0, t1, p1, t2, p2);
   else
   {
      ObjectMove(0, name, 0, t1, p1);
      ObjectMove(0, name, 1, t2, p2);
   }
   ObjectSetInteger(0, name, OBJPROP_COLOR, c);
   ObjectSetInteger(0, name, OBJPROP_STYLE, style);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, width);
   ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
}

void DrawText(string name, datetime t, double p, string text, color c, int size)
{
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_TEXT, 0, t, p);
   else
      ObjectMove(0, name, 0, t, p);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetString(0, name, OBJPROP_FONT, "Arial");
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, size);
   ObjectSetInteger(0, name, OBJPROP_COLOR, c);
   ObjectSetInteger(0, name, OBJPROP_ANCHOR, ANCHOR_LEFT_LOWER);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
}

void DrawArrow(string name, datetime t, double p, int code, color c)
{
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_ARROW, 0, t, p);
   else
      ObjectMove(0, name, 0, t, p);
   ObjectSetInteger(0, name, OBJPROP_ARROWCODE, code);
   ObjectSetInteger(0, name, OBJPROP_COLOR, c);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, 2);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
}

//+------------------------------------------------------------------+
//| MÔ HÌNH GIÁ: pivot luân phiên + 19 mẫu hình                       |
//+------------------------------------------------------------------+
void BuildPivots(CTF &d)
{
   g_npv = 0;
   ArrayResize(g_pvP, d.nsw + 1);
   ArrayResize(g_pvT, d.nsw + 1);
   ArrayResize(g_pvTy, d.nsw + 1);
   ArrayResize(g_pvB, d.nsw + 1);
   for(int k = 0; k < d.nsw; k++)
   {
      int    ty = d.swType[k];
      double p  = d.swPrice[k];
      if(g_npv > 0 && g_pvTy[g_npv - 1] == ty)
      {
         bool more = (ty == 1) ? (p > g_pvP[g_npv - 1]) : (p < g_pvP[g_npv - 1]);
         if(more)
         {
            g_pvP[g_npv - 1] = p; g_pvT[g_npv - 1] = d.swTime[k]; g_pvB[g_npv - 1] = d.swBar[k];
         }
         continue;
      }
      g_pvP[g_npv] = p; g_pvT[g_npv] = d.swTime[k]; g_pvTy[g_npv] = ty; g_pvB[g_npv] = d.swBar[k];
      g_npv++;
   }
}

bool HasPattern(string name, int tfi)
{
   for(int i = 0; i < g_npat; i++)
      if(g_pat[i].tfi == tfi && g_pat[i].name == name) return(true);
   return(false);
}

void AddPattern(string name, int tfi, int dir, bool failed, double level, datetime tBreak, int age,
                datetime tA, double pA, datetime tB, double pB)
{
   if(HasPattern(name, tfi)) return;
   ArrayResize(g_pat, g_npat + 1);
   g_pat[g_npat].name   = name;
   g_pat[g_npat].tfi    = tfi;
   g_pat[g_npat].dir    = dir;
   g_pat[g_npat].failed = failed;
   g_pat[g_npat].level  = level;
   g_pat[g_npat].tBreak = tBreak;
   g_pat[g_npat].age    = age;
   g_pat[g_npat].tA = tA; g_pat[g_npat].pA = pA;
   g_pat[g_npat].tB = tB; g_pat[g_npat].pB = pB;
   g_npat++;
}

bool PivotsAlternate(int e, int count, int lastType)
{
   if(e - (count - 1) < 0) return(false);
   for(int j = 0; j < count; j++)
   {
      int want = (j % 2 == 0) ? lastType : -lastType;
      if(g_pvTy[e - j] != want) return(false);
   }
   return(true);
}

// Phá vỡ đường ngang 'neck' theo hướng -ty; vô hiệu nếu vượt cực trị 'ext'
void ConfirmHorizontal(CTF &d, int tfi, string nm, int ty, int e, int startPivot, double neck, double ext)
{
   for(int k = g_pvB[e] - 1; k >= 1; k--)
   {
      if(g_pvB[e] - k > InpPatMaxBars) return;
      if(ty == 1  && d.r[k].high > ext + g_patTol) return;
      if(ty == -1 && d.r[k].low  < ext - g_patTol) return;
      if(ty * (neck - d.r[k].close) > 0)
      {
         if(k <= InpPatMaxAgeBars)
            AddPattern(nm, tfi, -ty, false, neck, d.r[k].time, k,
                       g_pvT[startPivot], neck, d.r[k].time, neck);
         return;
      }
   }
}

// 07/08: Hai đỉnh (ty=1) / Hai đáy (ty=-1)
void PatDouble(CTF &d, int tfi, int e, int ty)
{
   if(!PivotsAlternate(e, 3, ty)) return;
   string nm = (ty == 1) ? "Hai đỉnh" : "Hai đáy";
   if(HasPattern(nm, tfi)) return;
   double p1 = g_pvP[e - 2], p2 = g_pvP[e], mid = g_pvP[e - 1];
   if(MathAbs(p1 - p2) > g_patTol) return;
   if(ty * (p1 - mid) < g_patMinH || ty * (p2 - mid) < g_patMinH) return;
   int span = g_pvB[e - 2] - g_pvB[e];
   if(span < InpPatMinBars || span > InpPatMaxBars) return;
   double ext = (ty == 1) ? MathMax(p1, p2) : MathMin(p1, p2);
   ConfirmHorizontal(d, tfi, nm, ty, e, e - 2, mid, ext);
}

// 09/10: Ba đỉnh / Ba đáy
void PatTriple(CTF &d, int tfi, int e, int ty)
{
   if(!PivotsAlternate(e, 5, ty)) return;
   string nm = (ty == 1) ? "Ba đỉnh" : "Ba đáy";
   if(HasPattern(nm, tfi)) return;
   double a = g_pvP[e - 4], b = g_pvP[e - 2], c = g_pvP[e];
   double mx = MathMax(a, MathMax(b, c)), mn = MathMin(a, MathMin(b, c));
   if(mx - mn > g_patTol) return;
   double m1 = g_pvP[e - 3], m2 = g_pvP[e - 1];
   double neck = (ty == 1) ? MathMin(m1, m2) : MathMax(m1, m2);
   double ext  = (ty == 1) ? mx : mn;
   if(ty * (((ty == 1) ? mn : mx) - neck) < g_patMinH) return;
   int span = g_pvB[e - 4] - g_pvB[e];
   if(span < InpPatMinBars || span > InpPatMaxBars) return;
   ConfirmHorizontal(d, tfi, nm, ty, e, e - 4, neck, ext);
}

// 05/06: Vai - Đầu - Vai (ty=1) / ngược (ty=-1), neckline nghiêng
void PatHS(CTF &d, int tfi, int e, int ty)
{
   if(!PivotsAlternate(e, 5, ty)) return;
   string nm = (ty == 1) ? "Vai-Đầu-Vai" : "Vai-Đầu-Vai ngược";
   if(HasPattern(nm, tfi)) return;
   double ls = g_pvP[e - 4], hd = g_pvP[e - 2], rs = g_pvP[e];
   if(ty * (hd - ls) < g_patTol || ty * (hd - rs) < g_patTol) return;
   if(MathAbs(ls - rs) > 2.0 * g_patTol) return;
   int    b1 = g_pvB[e - 3], b2 = g_pvB[e - 1];
   double n1 = g_pvP[e - 3], n2 = g_pvP[e - 1];
   double neckHd = LineAt(b1, n1, b2, n2, g_pvB[e - 2]);
   if(ty * (hd - neckHd) < g_patMinH) return;
   int span = g_pvB[e - 4] - g_pvB[e];
   if(span < InpPatMinBars || span > InpPatMaxBars) return;
   for(int k = g_pvB[e] - 1; k >= 1; k--)
   {
      if(g_pvB[e] - k > InpPatMaxBars) return;
      if(ty == 1  && d.r[k].high > hd) return;
      if(ty == -1 && d.r[k].low  < hd) return;
      double nk = LineAt(b1, n1, b2, n2, k);
      if(ty * (nk - d.r[k].close) > 0)
      {
         if(k <= InpPatMaxAgeBars)
            AddPattern(nm, tfi, -ty, false, nk, d.r[k].time, k, g_pvT[e - 3], n1, d.r[k].time, nk);
         return;
      }
   }
}

// Lấy 2 đỉnh + 2 đáy trong 4 pivot bắt đầu từ j0
bool GetLines(int j0, int &ha, double &Ha, int &hb, double &Hb, int &la, double &La, int &lb, double &Lb)
{
   if(j0 < 0 || j0 + 3 >= g_npv) return(false);
   int hi[2], lo[2];
   int nh = 0, nl = 0;
   for(int j = j0; j <= j0 + 3; j++)
   {
      if(g_pvTy[j] == 1 && nh < 2)       { hi[nh] = j; nh++; }
      else if(g_pvTy[j] == -1 && nl < 2) { lo[nl] = j; nl++; }
   }
   if(nh < 2 || nl < 2) return(false);
   ha = g_pvB[hi[0]]; Ha = g_pvP[hi[0]]; hb = g_pvB[hi[1]]; Hb = g_pvP[hi[1]];
   la = g_pvB[lo[0]]; La = g_pvP[lo[0]]; lb = g_pvB[lo[1]]; Lb = g_pvP[lo[1]];
   return(true);
}

// Tìm breakout khỏi kênh 2 đường; expDir = hướng kỳ vọng (0 = trung tính)
void ConfirmLines(CTF &d, int tfi, string nm, int expDir, int endB, int span,
                  int ha, double Ha, int hb, double Hb, int la, double La, int lb, double Lb)
{
   for(int k = endB - 1; k >= 1; k--)
   {
      if(endB - k > span) return;
      double up = LineAt(ha, Ha, hb, Hb, k);
      double dn = LineAt(la, La, lb, Lb, k);
      if(up <= dn) return;   // đã qua điểm hội tụ
      int    bd  = 0;
      double lvl = 0;
      if(d.r[k].close > up)      { bd = 1;  lvl = up; }
      else if(d.r[k].close < dn) { bd = -1; lvl = dn; }
      if(bd == 0) continue;
      if(k > InpPatMaxAgeBars) return;
      bool failed = (expDir != 0 && bd != expDir);
      if(bd == 1)
         AddPattern(nm, tfi, bd, failed, lvl, d.r[k].time, k, d.r[ha].time, Ha, d.r[k].time, lvl);
      else
         AddPattern(nm, tfi, bd, failed, lvl, d.r[k].time, k, d.r[la].time, La, d.r[k].time, lvl);
      return;
   }
}

// 01, 02, 11-18: loa, phễu, cờ, pennant, tam giác, nêm
void PatLines(CTF &d, int tfi, int e)
{
   if(e < 3) return;
   int ha, hb, la, lb;
   double Ha, Hb, La, Lb;
   if(!GetLines(e - 3, ha, Ha, hb, Hb, la, La, lb, Lb)) return;
   int startB = g_pvB[e - 3], endB = g_pvB[e];
   int span = startB - endB;
   if(span < InpPatMinBars / 2 || span > InpPatMaxBars) return;
   double dH = Hb - Ha, dL = Lb - La;
   double w1 = LineAt(ha, Ha, hb, Hb, startB) - LineAt(la, La, lb, Lb, startB);
   double w2 = LineAt(ha, Ha, hb, Hb, endB)   - LineAt(la, La, lb, Lb, endB);
   if(w1 <= 0 || w2 <= 0) return;
   double fl = g_patFlat;
   bool conv = (w2 < w1 * 0.85);
   bool divg = (w2 > w1 * 1.15);
   bool upF  = MathAbs(dH) <= fl, loF = MathAbs(dL) <= fl;
   bool upUp = dH > fl, upDn = dH < -fl, loUp = dL > fl, loDn = dL < -fl;

   // Cán cờ trước vùng tích lũy
   int    pole  = 0;
   double poleH = 0;
   if(e - 4 >= 0)
   {
      int pj = e - 4, first = e - 3;
      int pb = g_pvB[pj] - g_pvB[first];
      if(g_pvTy[pj] == -1 && g_pvTy[first] == 1)
      {
         double h = g_pvP[first] - g_pvP[pj];
         if(h >= InpPoleMinATR * g_patATR && pb <= InpPoleMaxBars) { pole = 1; poleH = h; }
      }
      if(g_pvTy[pj] == 1 && g_pvTy[first] == -1)
      {
         double h = g_pvP[pj] - g_pvP[first];
         if(h >= InpPoleMinATR * g_patATR && pb <= InpPoleMaxBars) { pole = -1; poleH = h; }
      }
   }

   string nm = "";
   int    expDir = 0;
   if(pole != 0 && MathMax(w1, w2) <= 0.5 * poleH)
   {
      bool parallel = (!conv && !divg);
      if(pole == 1)
      {
         if(conv && InpPat13_BullPenn)                                   { nm = "Pennant tăng"; expDir = 1; }
         else if(parallel && dH <= fl && dL <= fl && InpPat11_BullFlag)  { nm = "Cờ tăng";      expDir = 1; }
      }
      else
      {
         if(conv && InpPat14_BearPenn)                                   { nm = "Pennant giảm"; expDir = -1; }
         else if(parallel && dH >= -fl && dL >= -fl && InpPat12_BearFlag){ nm = "Cờ giảm";      expDir = -1; }
      }
   }
   if(nm == "")
   {
      if(span < InpPatMinBars) return;
      if(MathMax(w1, w2) < g_patMinH) return;
      if(divg && upUp && loDn && InpPat01_Broadening)  { nm = "Mô hình loa";   expDir = 0; }
      else if(conv && upF && loUp && InpPat15_AscTri)  { nm = "Tam giác tăng"; expDir = 1; }
      else if(conv && loF && upDn && InpPat16_DescTri) { nm = "Tam giác giảm"; expDir = -1; }
      else if(conv && upDn && loUp && InpPat17_SymTri) { nm = "Tam giác cân";  expDir = 0; }
      else if(conv && upUp && loUp && InpPat18_Wedge)  { nm = "Nêm tăng";      expDir = -1; }
      else if(conv && upDn && loDn && InpPat18_Wedge)  { nm = "Nêm giảm";      expDir = 1; }
      else if(conv && InpPat02_Funnel)                 { nm = "Phễu (hội tụ)"; expDir = 0; }
   }
   if(nm == "" || HasPattern(nm, tfi)) return;
   ConfirmLines(d, tfi, nm, expDir, endB, span, ha, Ha, hb, Hb, la, La, lb, Lb);
}

// 19: Kim cương - 4 pivot đầu mở rộng, 4 pivot cuối thu hẹp
void PatDiamond(CTF &d, int tfi, int e)
{
   if(!InpPat19_Diamond || e < 5) return;
   if(HasPattern("Kim cương", tfi)) return;
   int ha, hb, la, lb;
   double Ha, Hb, La, Lb;
   if(!GetLines(e - 5, ha, Ha, hb, Hb, la, La, lb, Lb)) return;
   if(!(Hb - Ha > g_patFlat && Lb - La < -g_patFlat)) return;
   if(!GetLines(e - 3, ha, Ha, hb, Hb, la, La, lb, Lb)) return;
   if(!(Hb - Ha < -g_patFlat && Lb - La > g_patFlat)) return;
   int span = g_pvB[e - 5] - g_pvB[e];
   if(span < InpPatMinBars || span > InpPatMaxBars) return;
   ConfirmLines(d, tfi, "Kim cương", 0, g_pvB[e], span, ha, Ha, hb, Hb, la, La, lb, Lb);
}

// 03/04: Cốc - Cốc tay cầm (ty=1) / Cốc ngược (ty=-1)
void PatCup(CTF &d, int tfi, int e, int ty)
{
   if(ty == 1 && !InpPat03_Cup) return;
   if(ty == -1 && !InpPat04_InvCup) return;
   int    rR = -1;
   bool   handle = false;
   double hP = 0;
   int    hB = 0;
   if(g_pvTy[e] == ty) rR = e;
   else if(e >= 1 && g_pvTy[e] == -ty && g_pvTy[e - 1] == ty)
   {
      rR = e - 1; handle = true; hP = g_pvP[e]; hB = g_pvB[e];
   }
   if(rR < 2) return;
   for(int lR = rR - 2; lR >= MathMax(0, rR - 8); lR -= 2)
   {
      if(g_pvTy[lR] != ty) continue;
      double pL = g_pvP[lR], pR = g_pvP[rR];
      if(MathAbs(pL - pR) > 2.0 * g_patTol) continue;
      int bL = g_pvB[lR], bR = g_pvB[rR];
      int span = bL - bR;
      if(span < InpCupMinBars || span > InpPatMaxBars) continue;
      double rim   = (ty == 1) ? MathMax(pL, pR) : MathMin(pL, pR);
      double rimIn = (ty == 1) ? MathMin(pL, pR) : MathMax(pL, pR);
      double bot   = (ty == 1) ? DBL_MAX : -DBL_MAX;
      int    botB  = -1;
      bool   ok    = true;
      for(int k = bL - 1; k > bR; k--)
      {
         if(ty == 1)
         {
            if(d.r[k].high > rimIn + 0.5 * g_patTol) { ok = false; break; }
            if(d.r[k].low < bot) { bot = d.r[k].low; botB = k; }
         }
         else
         {
            if(d.r[k].low < rimIn - 0.5 * g_patTol) { ok = false; break; }
            if(d.r[k].high > bot) { bot = d.r[k].high; botB = k; }
         }
      }
      if(!ok || botB < 0) continue;
      double depth = MathAbs(rimIn - bot);
      if(depth < 1.5 * g_patMinH) continue;
      double pos = (double)(bL - botB) / (double)span;
      if(pos < 0.2 || pos > 0.8) continue;
      int cnt = 0;
      for(int k = bL - 1; k > bR; k--)
      {
         double v = (ty == 1) ? d.r[k].low : d.r[k].high;
         if(MathAbs(v - bot) <= depth * 0.33) cnt++;
      }
      if((double)cnt / (double)MathMax(1, span - 1) < InpCupRoundPct) continue;
      bool useHandle = false;
      if(handle)
      {
         double hd = ty * (pR - hP);
         if(hd > 0 && hd <= 0.5 * depth) useHandle = true;
      }
      string nm = (ty == 1) ? (useHandle ? "Cốc tay cầm" : "Mô hình cốc") : "Cốc ngược";
      if(HasPattern(nm, tfi)) return;
      int startK = useHandle ? hB - 1 : bR - 1;
      for(int k = startK; k >= 1; k--)
      {
         if(bR - k > span) break;
         if(useHandle && ty == 1  && d.r[k].low  < hP) break;
         if(useHandle && ty == -1 && d.r[k].high > hP) break;
         if(ty * (d.r[k].close - rim) > 0)
         {
            if(k <= InpPatMaxAgeBars)
               AddPattern(nm, tfi, ty, false, rim, d.r[k].time, k, d.r[bL].time, rim, d.r[k].time, rim);
            return;
         }
      }
      return;
   }
}

void DetectPatterns(CTF &d, int tfi)
{
   BuildPivots(d);
   int m = g_npv;
   if(m < 4) return;
   g_patATR  = d.atr;
   g_patTol  = InpPatTolATR * d.atr;
   g_patMinH = InpPatMinHeightATR * d.atr;
   g_patFlat = InpPatFlatATR * d.atr;
   for(int e = m - 1; e >= MathMax(2, m - 3); e--)
   {
      if(InpPat07_DTop) PatDouble(d, tfi, e, 1);
      if(InpPat08_DBot) PatDouble(d, tfi, e, -1);
      if(InpPat09_TTop) PatTriple(d, tfi, e, 1);
      if(InpPat10_TBot) PatTriple(d, tfi, e, -1);
      if(InpPat05_HS)   PatHS(d, tfi, e, 1);
      if(InpPat06_IHS)  PatHS(d, tfi, e, -1);
      PatLines(d, tfi, e);
      PatDiamond(d, tfi, e);
      PatCup(d, tfi, e, 1);
      PatCup(d, tfi, e, -1);
   }
}

void ScanPatterns()
{
   g_npat = 0;
   ArrayResize(g_pat, 0);
   if(!InpUsePatterns) return;
   DetectPatterns(TF_P, TFI_PAT);
   if(InpPatScanD1) DetectPatterns(TF_D, TFI_CTX);
   for(int i = 0; i < g_npat; i++)
   {
      string lk = "LOG|" + g_pat[i].name + "|" + IntegerToString(g_pat[i].tfi) + "|" + IntegerToString((long)g_pat[i].tBreak);
      if(IsConsumed(lk)) continue;
      Consume(lk);
      Log(StringFormat("Mô hình %s %s xác nhận %s%s | mức %s | %d nến trước",
          g_pat[i].name, TFStr(g_tf[g_pat[i].tfi].tf), g_pat[i].dir == 1 ? "TĂNG" : "GIẢM",
          g_pat[i].failed ? " (mô hình thất bại)" : "", Px(g_pat[i].level), g_pat[i].age));
   }
}

// 2 điểm nếu mô hình cùng hướng đã xác nhận, 1 điểm nếu là mô hình ngược hướng bị thất bại
int PatternScore(int dir, string &nm)
{
   int best = 0;
   nm = "";
   for(int i = 0; i < g_npat; i++)
   {
      if(g_pat[i].dir != dir) continue;
      int s = g_pat[i].failed ? 1 : 2;
      if(s > best) { best = s; nm = g_pat[i].name + " " + TFStr(g_tf[g_pat[i].tfi].tf); }
   }
   return(best);
}

//+------------------------------------------------------------------+
//| HỖ TRỢ / KHÁNG CỰ: gộp swing D1 + H4 thành vùng                   |
//+------------------------------------------------------------------+
void BuildSRZones()
{
   g_nz = 0;
   ArrayResize(g_zone, 0);
   int    cap = TF_D.nsw + TF_P.nsw;
   if(cap <= 0) return;
   double pr[];
   bool   fd[];
   ArrayResize(pr, cap);
   ArrayResize(fd, cap);
   int np = 0;
   for(int k = 0; k < TF_D.nsw; k++) { pr[np] = TF_D.swPrice[k]; fd[np] = true;  np++; }
   for(int k = 0; k < TF_P.nsw; k++) { pr[np] = TF_P.swPrice[k]; fd[np] = false; np++; }
   // sắp xếp tăng dần (insertion sort)
   for(int i = 1; i < np; i++)
   {
      double v = pr[i];
      bool   f = fd[i];
      int    j = i - 1;
      while(j >= 0 && pr[j] > v) { pr[j + 1] = pr[j]; fd[j + 1] = fd[j]; j--; }
      pr[j + 1] = v; fd[j + 1] = f;
   }
   double atr   = TF_P.atr;
   double merge = InpSRMergeATR * atr;
   double pad   = 0.1 * atr;
   SRZone tmp[];
   int    nt = 0;
   ArrayResize(tmp, np);
   int i0 = 0;
   while(i0 < np)
   {
      double lo = pr[i0], hi = pr[i0];
      int    t  = 1;
      bool   d1 = fd[i0];
      int    i1 = i0 + 1;
      while(i1 < np && pr[i1] - hi <= merge && pr[i1] - lo <= 2.0 * merge)
      {
         hi = pr[i1]; t++;
         if(fd[i1]) d1 = true;
         i1++;
      }
      if(t >= InpSRMinTouches || d1)
      {
         tmp[nt].lo = lo - pad; tmp[nt].hi = hi + pad; tmp[nt].touches = t; tmp[nt].d1 = d1;
         nt++;
      }
      i0 = i1;
   }
   // giữ các vùng gần giá nhất
   double px = TF_E.ready ? TF_E.r[1].close : Bid();
   bool   used[];
   ArrayResize(used, nt);
   ArrayInitialize(used, false);
   int keep = (int)MathMin(nt, InpSRMaxZones);
   ArrayResize(g_zone, keep);
   for(int c = 0; c < keep; c++)
   {
      int    best = -1;
      double bd   = DBL_MAX;
      for(int z = 0; z < nt; z++)
      {
         if(used[z]) continue;
         double dist = 0;
         if(px < tmp[z].lo)      dist = tmp[z].lo - px;
         else if(px > tmp[z].hi) dist = px - tmp[z].hi;
         if(dist < bd) { bd = dist; best = z; }
      }
      if(best < 0) break;
      used[best] = true;
      g_zone[g_nz].lo = tmp[best].lo; g_zone[g_nz].hi = tmp[best].hi;
      g_zone[g_nz].touches = tmp[best].touches; g_zone[g_nz].d1 = tmp[best].d1;
      g_nz++;
   }
}

bool IsAtSR(double price)
{
   double near = InpSRNearATR * TF_P.atr;
   for(int z = 0; z < g_nz; z++)
      if(price >= g_zone[z].lo - near && price <= g_zone[z].hi + near) return(true);
   return(false);
}

// Khoảng cách tới vùng S/R đối diện gần nhất (0 = không có)
double RoomToOppSR(int dir, double entry)
{
   double best = 0;
   for(int z = 0; z < g_nz; z++)
   {
      if(dir == 1 && g_zone[z].lo > entry)
      {
         double d = g_zone[z].lo - entry;
         if(best == 0 || d < best) best = d;
      }
      if(dir == -1 && g_zone[z].hi < entry)
      {
         double d = entry - g_zone[z].hi;
         if(best == 0 || d < best) best = d;
      }
   }
   return(best);
}

//+------------------------------------------------------------------+
//| THANH KHOẢN: BSL / SSL / EQ / PDH-PDL / PWH-PWL / Asian           |
//+------------------------------------------------------------------+
bool GetAsianRange(double &hi, double &lo, datetime &tEnd)
{
   hi = -DBL_MAX; lo = DBL_MAX; tEnd = 0;
   int  state = 0;   // 0 bỏ phiên đang chạy, 1 tìm phiên, 2 đang gom
   for(int k = 1; k < TF_L.n; k++)
   {
      bool in = InNYWindow(TF_L.r[k].time, InpAsianSession);
      if(state == 0) { if(!in) state = 1; continue; }
      if(state == 1)
      {
         if(in)
         {
            state = 2;
            tEnd = TF_L.r[k].time + PeriodSeconds(TF_L.tf);
            hi = TF_L.r[k].high; lo = TF_L.r[k].low;
         }
         continue;
      }
      if(state == 2)
      {
         if(!in) return(hi > lo);
         hi = MathMax(hi, TF_L.r[k].high);
         lo = MathMin(lo, TF_L.r[k].low);
      }
   }
   return(state == 2 && hi > lo);
}

void AddLiq(double p, int ty, string nm, datetime tForm, int rank, bool inclusive)
{
   if(p <= 0) return;
   datetime breach = 0;
   int b = iBarShift(_Symbol, TF_L.tf, tForm, false);
   if(b < 0) return;
   if(b > TF_L.n - 1) b = TF_L.n - 1;
   int kStart = inclusive ? b : b - 1;
   for(int k = kStart; k >= 1; k--)
   {
      if(TF_L.r[k].time < tForm) continue;
      if(ty == -1 && TF_L.r[k].low  < p) { breach = TF_L.r[k].time; break; }
      if(ty == 1  && TF_L.r[k].high > p) { breach = TF_L.r[k].time; break; }
   }
   // bỏ các mức đã bị phá quá 1 ngày
   if(breach != 0 && breach < TF_L.r[1].time - 86400) return;
   ArrayResize(g_liq, g_nliq + 1);
   g_liq[g_nliq].price = p;
   g_liq[g_nliq].type = ty;
   g_liq[g_nliq].name = nm;
   g_liq[g_nliq].tForm = tForm;
   g_liq[g_nliq].tBreach = breach;
   g_liq[g_nliq].rank = rank;
   g_nliq++;
}

void BuildLiquidity()
{
   g_nliq = 0;
   ArrayResize(g_liq, 0);
   // Swing M15 + EQH/EQL
   for(int side = -1; side <= 1; side += 2)
   {
      int      cnt = 0;
      double   prevP = 0;
      datetime prevT = 0;
      for(int k = TF_L.nsw - 1; k >= 0 && cnt < InpLiqSwingCount; k--)
      {
         if(TF_L.swType[k] != side) continue;
         double p = TF_L.swPrice[k];
         AddLiq(p, side, side == 1 ? "BSL " + TFStr(TF_L.tf) : "SSL " + TFStr(TF_L.tf), TF_L.swTime[k], 1, false);
         if(InpLiqEQ && cnt > 0 && MathAbs(p - prevP) <= InpEQTolATR * TF_L.atr)
         {
            double eq = (side == 1) ? MathMax(p, prevP) : MathMin(p, prevP);
            AddLiq(eq, side, side == 1 ? "EQH" : "EQL", MathMax(prevT, TF_L.swTime[k]), 3, false);
         }
         prevP = p; prevT = TF_L.swTime[k];
         cnt++;
      }
   }
   // Swing khung xác nhận (H1)
   if(InpLiqH1)
   {
      for(int side = -1; side <= 1; side += 2)
      {
         int cnt = 0;
         for(int k = TF_C.nsw - 1; k >= 0 && cnt < 6; k--)
         {
            if(TF_C.swType[k] != side) continue;
            AddLiq(TF_C.swPrice[k], side, side == 1 ? "BSL " + TFStr(TF_C.tf) : "SSL " + TFStr(TF_C.tf),
                   TF_C.swTime[k], 2, false);
            cnt++;
         }
      }
   }
   if(InpLiqPDHL)
   {
      datetime t0 = iTime(_Symbol, PERIOD_D1, 0);
      AddLiq(iHigh(_Symbol, PERIOD_D1, 1), 1,  "PDH", t0, 5, true);
      AddLiq(iLow(_Symbol, PERIOD_D1, 1),  -1, "PDL", t0, 5, true);
   }
   if(InpLiqPWHL)
   {
      datetime w0 = iTime(_Symbol, PERIOD_W1, 0);
      AddLiq(iHigh(_Symbol, PERIOD_W1, 1), 1,  "PWH", w0, 6, true);
      AddLiq(iLow(_Symbol, PERIOD_W1, 1),  -1, "PWL", w0, 6, true);
   }
   if(InpLiqAsian)
   {
      double ah, al;
      datetime te;
      if(GetAsianRange(ah, al, te))
      {
         AddLiq(ah, 1,  "Asian High", te, 4, true);
         AddLiq(al, -1, "Asian Low",  te, 4, true);
      }
   }
}

string LiqKey(int i)
{
   return(DoubleToString(g_liq[i].price, _Digits) + "|" + IntegerToString((long)g_liq[i].tForm) + "|" + IntegerToString(g_liq[i].type));
}

bool IsConsumed(string key)
{
   for(int i = 0; i < g_nconsumed; i++)
      if(g_consumed[i] == key) return(true);
   return(false);
}

void Consume(string key)
{
   if(IsConsumed(key)) return;
   if(g_nconsumed >= 200)
   {
      for(int i = 1; i < g_nconsumed; i++) g_consumed[i - 1] = g_consumed[i];
      g_nconsumed--;
   }
   ArrayResize(g_consumed, g_nconsumed + 1);
   g_consumed[g_nconsumed] = key;
   g_nconsumed++;
}

// Mức thanh khoản gần nhất phía trước theo hướng dir (để hiển thị)
int NearestLiq(int side, double px)
{
   int    best = -1;
   double bd   = DBL_MAX;
   for(int i = 0; i < g_nliq; i++)
   {
      if(g_liq[i].type != side || g_liq[i].tBreach != 0) continue;
      double d = side * (g_liq[i].price - px);
      if(d > 0 && d < bd) { bd = d; best = i; }
   }
   return(best);
}

//+------------------------------------------------------------------+
//| BỐI CẢNH, PREMIUM/DISCOUNT, OTE, SMT                             |
//+------------------------------------------------------------------+
bool DealingRange(double &hi, double &lo)
{
   int ih = TF_C.LastSwingIdx(1,  TF_C.r[0].time + 1);
   int il = TF_C.LastSwingIdx(-1, TF_C.r[0].time + 1);
   if(ih < 0 || il < 0) return(false);
   hi = TF_C.swPrice[ih];
   lo = TF_C.swPrice[il];
   return(hi > lo);
}

bool InPD(int dir, double price)
{
   double hi, lo;
   if(!DealingRange(hi, lo)) return(false);
   double eq = (hi + lo) / 2.0;
   return(dir == 1 ? price < eq : price > eq);
}

bool ContextAllowed(int dir, double price, double &rm, string &why)
{
   rm = 1.0;
   int d1 = TF_D.trend, h4 = TF_P.trend;
   bool atZone = IsAtSR(price) || InPD(dir, price);
   if(InpCtxMode == CTX_STRICT)
   {
      if(d1 == dir && h4 == dir) return(true);
      why = "D1/H4 chưa đồng thuận";
      return(false);
   }
   if(InpCtxMode == CTX_H4_MAIN)
   {
      if(h4 == dir)
      {
         if(d1 == -dir) rm *= InpCounterRiskMult;
         return(true);
      }
      if(InpAllowCounterAtZone && atZone)
      {
         rm *= InpCounterRiskMult;
         return(true);
      }
      why = "Ngược hướng H4, giá không ở S/R lớn";
      return(false);
   }
   if(h4 == -dir || d1 == -dir) rm *= InpCounterRiskMult;
   return(true);
}

bool OTEOverlap(Setup &s, int dir)
{
   double rng = s.impHi - s.impLo;
   if(rng <= 0) return(false);
   double a, b;
   if(dir == 1) { a = s.impHi - InpOTEMax * rng; b = s.impHi - InpOTEMin * rng; }
   else         { a = s.impLo + InpOTEMin * rng; b = s.impLo + InpOTEMax * rng; }
   return(s.poiBot <= b && s.poiTop >= a);
}

bool CheckSMT(Setup &s, int dir)
{
   if(!InpUseSMT || s.trigType != TRG_SWEEP || s.liqForm == 0) return(false);
   string s2 = InpSMTSymbol;
   if(s2 == "" || s2 == _Symbol) return(false);
   ENUM_TIMEFRAMES tf = TF_L.tf;
   int b1 = iBarShift(s2, tf, s.liqForm, false);
   int bS = iBarShift(s2, tf, s.tStart, false);
   int bE = iBarShift(s2, tf, s.tTrig, false);
   if(b1 < 1 || bS < 0 || bE < 0 || b1 <= bS) return(false);
   bool wantLow = ((dir == 1) != InpSMTInverse);
   double ref = wantLow ? DBL_MAX : -DBL_MAX;
   double cur = wantLow ? DBL_MAX : -DBL_MAX;
   for(int k = b1 - 1; k <= b1 + 1; k++)
   {
      if(wantLow) ref = MathMin(ref, iLow(s2, tf, k));
      else        ref = MathMax(ref, iHigh(s2, tf, k));
   }
   for(int k = bE; k <= bS; k++)
   {
      if(wantLow) cur = MathMin(cur, iLow(s2, tf, k));
      else        cur = MathMax(cur, iHigh(s2, tf, k));
   }
   if(ref <= 0 || cur <= 0 || ref == DBL_MAX || cur == DBL_MAX) return(false);
   return(wantLow ? (cur > ref) : (cur < ref));
}

//+------------------------------------------------------------------+
//| SETUP: reset                                                     |
//+------------------------------------------------------------------+
void ResetSetup(Setup &s, int dir, string why)
{
   if(s.pendTicket > 0 && OrderSelect(s.pendTicket))
   {
      if(trade.OrderDelete(s.pendTicket)) DelPlan((long)s.pendTicket);
   }
   if(why != "" && s.state != ST_IDLE)
      Log(StringFormat("Setup %s hủy: %s", dir == 1 ? "BUY" : "SELL", why));
   s.state = ST_IDLE; s.dir = dir; s.trigType = 0; s.trigName = "";
   s.liqPrice = 0; s.liqForm = 0; s.extreme = 0; s.tStart = 0; s.tTrig = 0;
   s.mssLevel = 0; s.tMSS = 0; s.disp = false; s.smt = false;
   s.poiType = 0; s.poiTop = 0; s.poiBot = 0; s.poiTime = 0;
   s.hasFVG = false; s.hasOB = false; s.obOverlap = false; s.obTop = 0; s.obBot = 0;
   s.impHi = 0; s.impLo = 0; s.score = 0; s.detail = ""; s.pendTicket = 0; s.lastTry = 0;
   if(InpDrawObjects) ObjectsDeleteAll(0, g_prefix + "S" + IntegerToString(dir == 1 ? 0 : 1) + "_");
}

//+------------------------------------------------------------------+
//| TRIGGER 1: LIQUIDITY SWEEP trên nến M5 đã đóng                    |
//+------------------------------------------------------------------+
bool DetectSweep(int dir, Setup &s)
{
   double atrL = TF_L.atr;
   int    best = -1, bestRank = -1, bestK = 0;
   double bestExt = 0;
   for(int i = 0; i < g_nliq; i++)
   {
      if(g_liq[i].type != -dir) continue;
      if(InpUsePO3 && g_liq[i].rank < 4) continue;
      if(IsConsumed(LiqKey(i))) continue;
      double lv = g_liq[i].price;
      if(dir == 1  && TF_E.r[1].close <= lv) continue;
      if(dir == -1 && TF_E.r[1].close >= lv) continue;
      int    kHit = -1;
      double ext  = lv;
      for(int k = 1; k <= InpSweepReclaimBars && k < TF_E.n - 1; k++)
      {
         if(dir == 1  && TF_E.r[k].low  < lv) { kHit = k; ext = MathMin(ext, TF_E.r[k].low); }
         if(dir == -1 && TF_E.r[k].high > lv) { kHit = k; ext = MathMax(ext, TF_E.r[k].high); }
      }
      if(kHit < 0) continue;
      // reclaim phải vừa xảy ra ở nến 1
      bool reclaimNow = (dir == 1) ? (TF_E.r[1].low < lv || TF_E.r[2].close < lv)
                                   : (TF_E.r[1].high > lv || TF_E.r[2].close > lv);
      if(!reclaimNow) continue;
      if(MathAbs(ext - lv) > InpSweepMaxATR * atrL) continue;
      datetime wStart = TF_E.r[kHit].time;
      if(g_liq[i].tForm >= wStart) continue;
      if(g_liq[i].tBreach != 0 && g_liq[i].tBreach < wStart - PeriodSeconds(TF_L.tf)) continue;
      if(g_liq[i].rank > bestRank || (g_liq[i].rank == bestRank && dir * (bestExt - ext) > 0))
      {
         best = i; bestRank = g_liq[i].rank; bestExt = ext; bestK = kHit;
      }
   }
   if(best < 0) return(false);
   s.dir      = dir;
   s.trigType = TRG_SWEEP;
   s.trigName = "Sweep " + g_liq[best].name;
   s.liqPrice = g_liq[best].price;
   s.liqForm  = (g_liq[best].rank <= 3) ? g_liq[best].tForm : 0;
   s.extreme  = bestExt;
   s.tStart   = TF_E.r[bestK].time;
   s.tTrig    = TF_E.r[1].time;
   Consume(LiqKey(best));
   return(true);
}

//+------------------------------------------------------------------+
//| TRIGGER 2: BREAKOUT - RETEST vùng phá vỡ của mô hình             |
//+------------------------------------------------------------------+
bool DetectRetest(int dir, Setup &s)
{
   double atrL = TF_L.atr;
   double tol  = InpRetestTolATR * atrL;
   for(int i = 0; i < g_npat; i++)
   {
      if(g_pat[i].dir != dir) continue;
      string key = "PAT|" + g_pat[i].name + "|" + IntegerToString(g_pat[i].tfi) + "|" + IntegerToString((long)g_pat[i].tBreak);
      if(IsConsumed(key)) continue;
      if(TF_E.r[1].time < g_pat[i].tBreak + PeriodSeconds(g_tf[g_pat[i].tfi].tf)) continue;
      double lv = g_pat[i].level;
      bool ok = false;
      if(dir == 1)
         ok = (TF_E.r[1].low <= lv + tol && TF_E.r[1].low >= lv - InpSweepMaxATR * atrL && TF_E.r[1].close > lv);
      else
         ok = (TF_E.r[1].high >= lv - tol && TF_E.r[1].high <= lv + InpSweepMaxATR * atrL && TF_E.r[1].close < lv);
      if(!ok) continue;
      s.dir      = dir;
      s.trigType = TRG_RETEST;
      s.trigName = "Retest " + g_pat[i].name + " " + TFStr(g_tf[g_pat[i].tfi].tf);
      s.liqPrice = lv;
      s.liqForm  = 0;
      s.extreme  = (dir == 1) ? TF_E.r[1].low : TF_E.r[1].high;
      s.tStart   = TF_E.r[1].time;
      s.tTrig    = TF_E.r[1].time;
      Consume(key);
      return(true);
   }
   return(false);
}

//+------------------------------------------------------------------+
//| POI: Displacement + FVG / IFVG / OB trong nhịp sweep -> MSS       |
//+------------------------------------------------------------------+
bool BuildPOI(Setup &s, int dir)
{
   double atr = TF_E.atr;
   int kS = TF_E.Shift(s.tStart);
   if(kS < 2) kS = 2;
   if(kS > TF_E.n - 12) return(false);

   // nhịp impulse
   s.impHi = -DBL_MAX; s.impLo = DBL_MAX;
   for(int k = kS; k >= 1; k--)
   {
      s.impHi = MathMax(s.impHi, TF_E.r[k].high);
      s.impLo = MathMin(s.impLo, TF_E.r[k].low);
   }
   if(dir == 1) s.impLo = s.extreme; else s.impHi = s.extreme;

   // displacement
   s.disp = false;
   int dispBar = -1;
   for(int k = kS; k >= 1; k--)
   {
      double o = TF_E.r[k].open, c = TF_E.r[k].close, h = TF_E.r[k].high, l = TF_E.r[k].low;
      double rng = h - l;
      if(rng <= 0) continue;
      double body = MathAbs(c - o);
      bool   dok  = (dir == 1) ? (c > o) : (c < o);
      double cpos = (dir == 1) ? (c - l) / rng : (h - c) / rng;
      if(dok && body >= InpDispBodyATR * atr && body / rng >= InpDispBodyRatio && cpos >= 0.7)
      {
         s.disp = true;
         if(dispBar < 0) dispBar = k;
      }
   }
   if(InpRequireDisp && !s.disp) return(false);

   double c1 = TF_E.r[1].close;

   // FVG trong nhịp
   s.hasFVG = false;
   double fT = 0, fB = 0, bestSz = 0;
   datetime fTime = 0;
   int fType = 0;
   if(InpUseFVG)
   {
      for(int i = kS - 2; i >= 1; i--)
      {
         double top, bot;
         if(dir == 1)
         {
            if(!(TF_E.r[i + 2].high < TF_E.r[i].low)) continue;
            bot = TF_E.r[i + 2].high; top = TF_E.r[i].low;
         }
         else
         {
            if(!(TF_E.r[i + 2].low > TF_E.r[i].high)) continue;
            top = TF_E.r[i + 2].low; bot = TF_E.r[i].high;
         }
         double sz = top - bot;
         if(sz < InpFVGMinATR * atr) continue;
         bool filled = false;
         for(int j = i - 1; j >= 1; j--)
         {
            if(dir == 1  && TF_E.r[j].low  <= bot) { filled = true; break; }
            if(dir == -1 && TF_E.r[j].high >= top) { filled = true; break; }
         }
         if(filled) continue;
         if(sz > bestSz) { bestSz = sz; fT = top; fB = bot; fTime = TF_E.r[i + 1].time; fType = POIT_FVG; }
      }
   }
   // IFVG: FVG ngược chiều bị đóng xuyên qua trong nhịp
   if(fType == 0 && InpUseIFVG)
   {
      for(int i = (int)MathMin(kS + 10, TF_E.n - 3); i >= 1; i--)
      {
         double top, bot;
         if(dir == 1)
         {
            if(!(TF_E.r[i + 2].low > TF_E.r[i].high)) continue;
            top = TF_E.r[i + 2].low; bot = TF_E.r[i].high;
         }
         else
         {
            if(!(TF_E.r[i + 2].high < TF_E.r[i].low)) continue;
            bot = TF_E.r[i + 2].high; top = TF_E.r[i].low;
         }
         if(top - bot < InpFVGMinATR * atr) continue;
         bool inverted = false;
         for(int j = (int)MathMin(i - 1, kS); j >= 1; j--)
         {
            if(dir == 1  && TF_E.r[j].close > top) { inverted = true; break; }
            if(dir == -1 && TF_E.r[j].close < bot) { inverted = true; break; }
         }
         if(!inverted) continue;
         if(dir == 1 && c1 <= top) continue;
         if(dir == -1 && c1 >= bot) continue;
         fT = top; fB = bot; fTime = TF_E.r[i + 1].time; fType = POIT_IFVG;
         break;
      }
   }
   s.hasFVG = (fType != 0);

   // Order Block: nến ngược chiều cuối cùng trước displacement
   s.hasOB = false;
   datetime obTime = 0;
   if(InpUseOB)
   {
      int from = (dispBar > 0) ? dispBar + 1 : kS;
      for(int k = from; k <= MathMin(kS + 5, TF_E.n - 2); k++)
      {
         double o = TF_E.r[k].open, c = TF_E.r[k].close;
         bool opp = (dir == 1) ? (c < o) : (c > o);
         if(!opp) continue;
         double top = (InpOBZone == OB_BODY) ? MathMax(o, c) : TF_E.r[k].high;
         double bot = (InpOBZone == OB_BODY) ? MathMin(o, c) : TF_E.r[k].low;
         bool broken = false;
         for(int j = k - 1; j >= 1; j--)
         {
            if(dir == 1  && TF_E.r[j].close < bot) { broken = true; break; }
            if(dir == -1 && TF_E.r[j].close > top) { broken = true; break; }
         }
         if(broken) break;
         s.obTop = top; s.obBot = bot; s.hasOB = true;
         obTime = TF_E.r[k].time;
         break;
      }
   }
   s.obOverlap = (s.hasFVG && s.hasOB && s.obBot <= fT && s.obTop >= fB);

   // chọn POI
   s.poiType = 0;
   if(InpPOIMode == POI_FVG)
   {
      if(s.hasFVG) { s.poiType = fType; s.poiTop = fT; s.poiBot = fB; }
   }
   else if(InpPOIMode == POI_OB)
   {
      if(s.hasOB) { s.poiType = POIT_OB; s.poiTop = s.obTop; s.poiBot = s.obBot; }
   }
   else
   {
      if(s.hasFVG)     { s.poiType = fType;   s.poiTop = fT;      s.poiBot = fB; }
      else if(s.hasOB) { s.poiType = POIT_OB; s.poiTop = s.obTop; s.poiBot = s.obBot; }
   }
   if(s.poiType == 0) return(false);
   s.poiTime = (s.poiType == POIT_OB) ? obTime : fTime;

   // POI phải nằm giữa cực trị sweep và giá hiện tại
   if(dir == 1  && !(s.poiTop < c1 && s.poiTop > s.extreme)) return(false);
   if(dir == -1 && !(s.poiBot > c1 && s.poiBot < s.extreme)) return(false);
   if(dir == 1)  s.poiBot = MathMax(s.poiBot, s.extreme);
   if(dir == -1) s.poiTop = MathMin(s.poiTop, s.extreme);

   int si = (dir == 1) ? 0 : 1;
   if(s.poiTime != 0 && s.poiTime == g_lastPOI[si]) return(false);
   return(true);
}

//+------------------------------------------------------------------+
//| CHẤM ĐIỂM (không cộng trùng cùng một sự kiện)                    |
//+------------------------------------------------------------------+
int CalcScore(Setup &s, int dir, string &det)
{
   int sc = 0;
   det = "";
   double ce = (s.poiTop + s.poiBot) / 2.0;
   if(IsAtSR(s.extreme) || IsAtSR(ce)) { sc += 2; det += "S/R+2 "; }
   string pn = "";
   int ps = InpUsePatterns ? PatternScore(dir, pn) : 0;
   if(ps > 0) { sc += ps; det += "MôHình(" + pn + ")+" + IntegerToString(ps) + " "; }
   if(InpUsePD && InPD(dir, ce)) { sc += 1; det += (dir == 1 ? "Discount+1 " : "Premium+1 "); }
   if(s.trigType == TRG_SWEEP) { sc += 2; det += "Sweep+2 "; }
   else                        { sc += 2; det += "BO-Retest+2 "; }
   sc += 2; det += "MSS+2 ";
   if(s.disp) { sc += 2; det += "Disp+2 "; }
   if(s.poiType == POIT_FVG)       { sc += 2; det += "FVG+2 "; }
   else if(s.poiType == POIT_IFVG) { sc += 1; det += "IFVG+1 "; }
   if(s.hasOB && (s.obOverlap || IsAtSR((s.obTop + s.obBot) / 2.0))) { sc += 2; det += "OB+2 "; }
   if(InpUseKillZone && InKillZone(TimeCurrent())) { sc += 1; det += "KZ+1 "; }
   if(s.smt) { sc += 1; det += "SMT+1 "; }
   if(InpUseOTE && OTEOverlap(s, dir)) { sc += 1; det += "OTE+1 "; }
   return(sc);
}

//+------------------------------------------------------------------+
//| SL / TP                                                          |
//+------------------------------------------------------------------+
double CalcSL(Setup &s, int dir, double entry)
{
   double atrL = TF_L.atr;
   double spr  = Ask() - Bid();
   if(InpSLMode == SL_STRUCTURE)
   {
      double buf = InpSLBufferATR * TF_E.atr;
      return(dir == 1 ? s.extreme - buf : s.extreme + buf + spr);
   }
   if(InpSLMode == SL_ATR)   return(entry - dir * InpSL_ATRMult * atrL);
   if(InpSLMode == SL_FIXED) return(entry - dir * InpSL_FixedPips * g_myPoint);
   double lot = NormalizeLot(InpFixedLot);
   if(lot <= 0) lot = MinLot();
   double mpu = MoneyPerPriceUnit(dir, entry) * lot;
   if(mpu <= 0) return(0);
   return(entry - dir * InpSL_USD / mpu);
}

void CalcTP(int dir, double entry, double risk, double &tp1, double &tp2, double &tp3)
{
   double rr[3];
   rr[0] = entry + dir * InpTP1_R * risk;
   rr[1] = entry + dir * InpTP2_R * risk;
   rr[2] = entry + dir * InpTP3_R * risk;
   // mục tiêu: thanh khoản chưa bị lấy (rank >= 2) + mép vùng S/R đối diện
   double tg[];
   int nt = 0;
   ArrayResize(tg, g_nliq + g_nz);
   for(int i = 0; i < g_nliq; i++)
   {
      if(g_liq[i].type != dir || g_liq[i].tBreach != 0 || g_liq[i].rank < 2) continue;
      if(dir * (g_liq[i].price - entry) < 0.3 * risk) continue;
      tg[nt] = g_liq[i].price; nt++;
   }
   for(int z = 0; z < g_nz; z++)
   {
      double edge = (dir == 1) ? g_zone[z].lo : g_zone[z].hi;
      if(dir * (edge - entry) < 0.3 * risk) continue;
      tg[nt] = edge; nt++;
   }
   // sắp xếp theo khoảng cách tăng dần
   for(int i = 1; i < nt; i++)
   {
      double v = tg[i];
      int j = i - 1;
      while(j >= 0 && dir * (tg[j] - v) > 0) { tg[j + 1] = tg[j]; j--; }
      tg[j + 1] = v;
   }
   double out[3];
   if(InpTPMode == TP_RR)
   {
      out[0] = rr[0]; out[1] = rr[1]; out[2] = rr[2];
   }
   else if(InpTPMode == TP_LIQUIDITY)
   {
      for(int q = 0; q < 3; q++) out[q] = (q < nt) ? tg[q] : rr[q];
   }
   else
   {
      double prev = entry;
      int    ti   = 0;
      for(int q = 0; q < 3; q++)
      {
         out[q] = rr[q];
         while(ti < nt && dir * (tg[ti] - prev) < 0.3 * risk) ti++;
         if(ti < nt && dir * (tg[ti] - rr[q]) < 0) { out[q] = tg[ti]; ti++; }
         prev = out[q];
      }
   }
   if(dir * (out[1] - out[0]) < 0) out[1] = out[0];
   if(dir * (out[2] - out[1]) < 0) out[2] = out[1];
   tp1 = NormalizeDouble(out[0], _Digits);
   tp2 = NormalizeDouble(out[1], _Digits);
   tp3 = NormalizeDouble(out[2], _Digits);
}

//+------------------------------------------------------------------+
//| LOT & GIỚI HẠN RỦI RO                                            |
//+------------------------------------------------------------------+
double CalcLot(int dir, double entry, double sl, double rm)
{
   double lot;
   double lpl = LossPerLot(dir, entry, sl) + InpCommissionPerLot;
   if(!InpUseRiskPct || InpSLMode == SL_USD)
   {
      lot = NormalizeLot(InpFixedLot * ((InpSLMode == SL_USD) ? 1.0 : rm));
      if(lot <= 0) lot = MinLot();
   }
   else
   {
      if(lpl <= 0) return(0);
      double riskMoney = AccountInfoDouble(ACCOUNT_BALANCE) * InpRiskPct / 100.0 * rm;
      lot = NormalizeLot(MathMin(riskMoney / lpl, InpMaxLot));
      if(lot <= 0)
      {
         if(MinLot() * lpl > riskMoney * 1.5) return(0);   // lot nhỏ nhất vẫn quá rủi ro
         lot = MinLot();
      }
   }
   lot = MathMin(lot, InpMaxLot);
   double margin = 0;
   ENUM_ORDER_TYPE ot = (dir == 1) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double fm = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   if(OrderCalcMargin(ot, _Symbol, lot, entry, margin) && margin > fm * 0.9 && margin > 0)
      lot = NormalizeLot(lot * fm * 0.9 / margin);
   return(lot);
}

int CountMine(bool includeOrders)
{
   int n = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      n++;
   }
   if(includeOrders)
   {
      for(int i = OrdersTotal() - 1; i >= 0; i--)
      {
         ulong tk = OrderGetTicket(i);
         if(tk == 0) continue;
         if(OrderGetInteger(ORDER_MAGIC) != InpMagic) continue;
         if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
         n++;
      }
   }
   return(n);
}

double OpenRiskMoney()
{
   double tot = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      double sl = PositionGetDouble(POSITION_SL);
      double op = PositionGetDouble(POSITION_PRICE_OPEN);
      double v  = PositionGetDouble(POSITION_VOLUME);
      int    d  = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? 1 : -1;
      if(sl <= 0) { tot += AccountInfoDouble(ACCOUNT_BALANCE) * InpRiskPct / 100.0; continue; }
      if(d * (sl - op) >= 0) continue;   // SL đã ở vùng có lời
      tot += LossPerLot(d, op, sl) * v;
   }
   return(tot);
}

double FloatingPL()
{
   double f = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      f += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
   }
   return(f);
}

bool LossLimitsHit(string &why)
{
   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   double fl  = FloatingPL();
   if(InpMaxDailyLossPct > 0)
   {
      double base = bal - g_dayPL;
      if(base > 0 && (g_dayPL + fl) <= -InpMaxDailyLossPct / 100.0 * base)
      { why = "Đã chạm giới hạn lỗ ngày"; return(true); }
   }
   if(InpMaxWeeklyLossPct > 0)
   {
      double base = bal - g_weekPL;
      if(base > 0 && (g_weekPL + fl) <= -InpMaxWeeklyLossPct / 100.0 * base)
      { why = "Đã chạm giới hạn lỗ tuần"; return(true); }
   }
   if(InpMaxConsecLoss > 0 && g_consec >= InpMaxConsecLoss &&
      TimeCurrent() < g_lastLossTime + InpPauseHours * 3600)
   { why = StringFormat("Tạm dừng sau %d lệnh thua liên tiếp", g_consec); return(true); }
   return(false);
}

bool RiskLimitsOK(int dir, double lot, double entry, double sl, string &why)
{
   if(CountMine(true) >= InpMaxPositions) { why = "Đã đủ số lệnh tối đa"; return(false); }
   if(LossLimitsHit(why)) return(false);
   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   if(bal <= 0) { why = "Balance không hợp lệ"; return(false); }
   double newRisk = (LossPerLot(dir, entry, sl) + InpCommissionPerLot) * lot;
   if((OpenRiskMoney() + newRisk) / bal * 100.0 > InpMaxTotalRiskPct)
   { why = "Vượt tổng rủi ro cho phép"; return(false); }
   return(true);
}

//+------------------------------------------------------------------+
//| BỘ LỌC TẠM THỜI (không hủy setup, chỉ chờ)                        |
//+------------------------------------------------------------------+
bool NewsBlocked(string &why)
{
   if(!InpUseNews) return(false);
   if(MQLInfoInteger(MQL_TESTER))
   {
      if(!g_newsWarned) { Print("[VTE SMC-ICT] Lọc tin không khả dụng trong Strategy Tester - bỏ qua."); g_newsWarned = true; }
      return(false);
   }
   datetime now = TimeTradeServer();
   if(now - g_newsCache > 900)
   {
      g_newsCache = now;
      ArrayResize(g_newsTimes, 0);
      MqlCalendarValue vals[];
      if(CalendarValueHistory(vals, now - 86400, now + 86400, NULL, InpNewsCurrency))
      {
         int cnt = 0;
         for(int i = 0; i < ArraySize(vals); i++)
         {
            MqlCalendarEvent ev;
            if(!CalendarEventById(vals[i].event_id, ev)) continue;
            if(ev.importance != CALENDAR_IMPORTANCE_HIGH) continue;
            ArrayResize(g_newsTimes, cnt + 1);
            g_newsTimes[cnt] = vals[i].time;
            cnt++;
         }
      }
   }
   for(int i = 0; i < ArraySize(g_newsTimes); i++)
   {
      if(now >= g_newsTimes[i] - InpNewsBeforeMin * 60 && now <= g_newsTimes[i] + InpNewsAfterMin * 60)
      {
         why = "Tin mạnh " + InpNewsCurrency + " lúc " + TimeToString(g_newsTimes[i], TIME_MINUTES);
         return(true);
      }
   }
   return(false);
}

double ATRRatio()
{
   if(g_hATR100 == INVALID_HANDLE) return(1.0);
   double b[];
   ArraySetAsSeries(b, true);
   if(CopyBuffer(g_hATR100, 0, 1, 1, b) < 1 || b[0] <= 0) return(1.0);
   return(TF_E.atr / b[0]);
}

bool FiltersOK(int dir, string &why)
{
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
   { why = "Algo Trading đang tắt"; return(false); }
   long tm = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE);
   if(tm == SYMBOL_TRADE_MODE_DISABLED || tm == SYMBOL_TRADE_MODE_CLOSEONLY)
   { why = "Symbol không cho mở lệnh"; return(false); }
   if(dir == 1 && tm == SYMBOL_TRADE_MODE_SHORTONLY) { why = "Symbol chỉ cho SELL"; return(false); }
   if(dir == -1 && tm == SYMBOL_TRADE_MODE_LONGONLY) { why = "Symbol chỉ cho BUY"; return(false); }
   double spr = (Ask() - Bid()) / g_myPoint;
   if(spr > InpMaxSpreadPips) { why = StringFormat("Spread cao %.1f pip", spr); return(false); }
   if(InpUseATRFilter)
   {
      double r = ATRRatio();
      if(r < InpATRRatioMin) { why = StringFormat("ATR quá thấp (%.2f)", r); return(false); }
      if(r > InpATRRatioMax) { why = StringFormat("ATR bất thường (%.2f)", r); return(false); }
   }
   if(InpUseTimeWindow && !InServerWindow(TimeCurrent(), InpTradeWindow))
   { why = "Ngoài khung giờ cho phép"; return(false); }
   if(NewsBlocked(why)) return(false);
   if(InpUseEMAFilter && g_hEMA != INVALID_HANDLE)
   {
      double e[];
      ArraySetAsSeries(e, true);
      if(CopyBuffer(g_hEMA, 0, 1, 1, e) == 1)
      {
         double c = TF_C.r[1].close;
         if(dir == 1 && c < e[0])  { why = "Dưới EMA khung xác nhận"; return(false); }
         if(dir == -1 && c > e[0]) { why = "Trên EMA khung xác nhận"; return(false); }
      }
   }
   if(InpUseRSIFilter && g_hRSI != INVALID_HANDLE)
   {
      double rs[];
      ArraySetAsSeries(rs, true);
      if(CopyBuffer(g_hRSI, 0, 1, 1, rs) == 1)
      {
         if(dir == 1 && rs[0] > InpRSIUpper)  { why = "RSI quá mua"; return(false); }
         if(dir == -1 && rs[0] < InpRSILower) { why = "RSI quá bán"; return(false); }
      }
   }
   return(true);
}

//+------------------------------------------------------------------+
//| KẾ HOẠCH LỆNH: 1 = OK, 0 = chờ (lọc tạm thời), -1 = hủy setup     |
//+------------------------------------------------------------------+
int BuildPlan(Setup &s, int dir, double entry, double &sl, double &tp1, double &tp2, double &tp3,
              double &lot, string &why)
{
   if(!FiltersOK(dir, why)) return(0);
   if(InpRequireKillZone && !InKillZone(TimeCurrent())) { why = "Ngoài Kill Zone"; return(0); }
   double rm = 1.0;
   if(!ContextAllowed(dir, s.extreme, rm, why)) return(-1);
   double ce = (s.poiTop + s.poiBot) / 2.0;
   if(InpRequirePD && !InPD(dir, ce)) { why = (dir == 1) ? "POI không ở Discount" : "POI không ở Premium"; return(-1); }

   sl = CalcSL(s, dir, entry);
   if(sl <= 0) { why = "Không tính được SL"; return(-1); }
   double risk = dir * (entry - sl);
   if(risk <= 0) { why = "SL sai phía (giá đã vượt vùng vô hiệu)"; return(-1); }
   double atrL = TF_L.atr;
   if(risk < InpMinSL_ATR * atrL) { risk = InpMinSL_ATR * atrL; sl = entry - dir * risk; }
   if(risk < StopsDist() + (Ask() - Bid())) { risk = StopsDist() + (Ask() - Bid()); sl = entry - dir * risk; }
   if(risk > InpMaxSL_ATR * atrL) { why = "SL quá lớn so với ATR"; return(-1); }
   sl = NormalizeDouble(sl, _Digits);

   CalcTP(dir, entry, risk, tp1, tp2, tp3);
   double rr = dir * (tp3 - entry) / risk;
   if(rr < InpMinRR - 1e-6) { why = StringFormat("R:R thấp (%.2f)", rr); return(-1); }
   double room = RoomToOppSR(dir, entry);
   if(room > 0 && room < InpMinRoomR * risk) { why = "Không đủ khoảng trống tới S/R đối diện"; return(-1); }

   string det;
   s.score  = CalcScore(s, dir, det);
   s.detail = det;
   if(s.score < InpMinScore) { why = StringFormat("Điểm %d < %d", s.score, InpMinScore); return(-1); }

   lot = CalcLot(dir, entry, sl, rm);
   if(lot <= 0) { why = "Lot nhỏ nhất vẫn vượt rủi ro / không đủ margin"; return(-1); }
   if(!RiskLimitsOK(dir, lot, entry, sl, why)) return(0);
   return(1);
}

string OrderCmt(int dir, int score)
{
   string c = StringFormat("%s %s S%d", InpComment, dir == 1 ? "B" : "S", score);
   return(StringSubstr(c, 0, 31));
}

bool RetcodeOK(uint rc)
{
   return(rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL || rc == TRADE_RETCODE_PLACED);
}

//+------------------------------------------------------------------+
//| VÀO LỆNH THỊ TRƯỜNG                                              |
//+------------------------------------------------------------------+
void TryEnter(Setup &s, int dir)
{
   s.lastTry = TimeCurrent();
   double entry = (dir == 1) ? Ask() : Bid();
   double sl, tp1, tp2, tp3, lot;
   string why = "";
   int r = BuildPlan(s, dir, entry, sl, tp1, tp2, tp3, lot, why);
   if(r == 0) { g_status = "Setup " + (dir == 1 ? "BUY" : "SELL") + " chờ: " + why; return; }
   if(r < 0)  { ResetSetup(s, dir, why); return; }

   int si = (dir == 1) ? 0 : 1;
   g_lastPOI[si] = s.poiTime;
   bool ok;
   if(dir == 1) ok = trade.Buy(lot, _Symbol, entry, sl, tp3, OrderCmt(dir, s.score));
   else         ok = trade.Sell(lot, _Symbol, entry, sl, tp3, OrderCmt(dir, s.score));
   uint rc = trade.ResultRetcode();
   if(ok && RetcodeOK(rc))
   {
      long id = (long)trade.ResultOrder();
      double risk = MathAbs(entry - sl);
      SavePlan(id, tp1, tp2, risk, lot);
      Log(StringFormat("MỞ %s %.2f lot @%s SL %s TP1 %s TP2 %s TP3 %s | %s | Điểm %d: %s",
          dir == 1 ? "BUY" : "SELL", lot, Px(entry), Px(sl), Px(tp1), Px(tp2), Px(tp3),
          s.trigName, s.score, s.detail));
   }
   else
   {
      // Không gửi lại tự động: tránh lặp lệnh khi lỗi / timeout
      Log(StringFormat("Lệnh %s thất bại: retcode %u (%s) - không gửi lại", dir == 1 ? "BUY" : "SELL",
          rc, trade.ResultRetcodeDescription()));
   }
   ResetSetup(s, dir, "");
}

//+------------------------------------------------------------------+
//| LỆNH LIMIT TẠI POI                                               |
//+------------------------------------------------------------------+
void PlaceLimit(Setup &s, int dir)
{
   double lvl = (InpLimitLevel == LIMIT_EDGE) ? ((dir == 1) ? s.poiTop : s.poiBot)
                                              : (s.poiTop + s.poiBot) / 2.0;
   lvl = NormalizeDouble(lvl, _Digits);
   double mkt = (dir == 1) ? Ask() : Bid();
   if(dir * (mkt - lvl) <= StopsDist())   // giá đã ở trong POI
   {
      TryEnter(s, dir);
      return;
   }
   double sl, tp1, tp2, tp3, lot;
   string why = "";
   int r = BuildPlan(s, dir, lvl, sl, tp1, tp2, tp3, lot, why);
   if(r == 0) { g_status = "Limit " + (dir == 1 ? "BUY" : "SELL") + " chờ: " + why; return; }
   if(r < 0)  { ResetSetup(s, dir, why); return; }
   bool ok;
   if(dir == 1) ok = trade.BuyLimit(lot, lvl, _Symbol, sl, tp3, ORDER_TIME_GTC, 0, OrderCmt(dir, s.score));
   else         ok = trade.SellLimit(lot, lvl, _Symbol, sl, tp3, ORDER_TIME_GTC, 0, OrderCmt(dir, s.score));
   uint rc = trade.ResultRetcode();
   int si = (dir == 1) ? 0 : 1;
   g_lastPOI[si] = s.poiTime;
   if(ok && RetcodeOK(rc))
   {
      s.pendTicket = trade.ResultOrder();
      SavePlan((long)s.pendTicket, tp1, tp2, MathAbs(lvl - sl), lot);
      Log(StringFormat("ĐẶT %s LIMIT %.2f lot @%s SL %s TP3 %s | %s | Điểm %d: %s",
          dir == 1 ? "BUY" : "SELL", lot, Px(lvl), Px(sl), Px(tp3), s.trigName, s.score, s.detail));
   }
   else
   {
      Log(StringFormat("Đặt Limit thất bại: retcode %u (%s)", rc, trade.ResultRetcodeDescription()));
      ResetSetup(s, dir, "");
   }
}

//+------------------------------------------------------------------+
//| MÁY TRẠNG THÁI SETUP - chạy mỗi nến M5 đã đóng                    |
//+------------------------------------------------------------------+
double ExtremeSince(int dir, datetime t)
{
   int k0 = TF_E.Shift(t);
   if(k0 < 1) return(0);
   double v = (dir == 1) ? -DBL_MAX : DBL_MAX;
   for(int k = k0; k >= 1; k--)
      v = (dir == 1) ? MathMax(v, TF_E.r[k].high) : MathMin(v, TF_E.r[k].low);
   return(v);
}

void ProcessSetup(Setup &s, int dir)
{
   if((dir == 1 && !InpAllowBuy) || (dir == -1 && !InpAllowSell))
   {
      if(s.state != ST_IDLE) ResetSetup(s, dir, "hướng bị tắt");
      return;
   }
   double c1 = TF_E.r[1].close;

   //--- IDLE: tìm trigger
   if(s.state == ST_IDLE)
   {
      bool trig = false;
      if(InpUseSweep) trig = DetectSweep(dir, s);
      if(!trig && InpUseBORetest && InpUsePatterns) trig = DetectRetest(dir, s);
      if(!trig) return;
      double rm = 1.0;
      string why = "";
      if(!ContextAllowed(dir, s.extreme, rm, why))
      {
         Log(StringFormat("Bỏ qua %s (%s): %s", s.trigName, dir == 1 ? "BUY" : "SELL", why));
         ResetSetup(s, dir, "");
         return;
      }
      int idx = TF_E.LastSwingIdx(dir == 1 ? 1 : -1, s.tStart);
      if(idx < 0) { ResetSetup(s, dir, ""); return; }
      s.mssLevel = TF_E.swPrice[idx];
      if(dir * (s.mssLevel - s.extreme) <= 0) { ResetSetup(s, dir, ""); return; }
      s.smt   = CheckSMT(s, dir);
      s.state = ST_TRIG;
      Log(StringFormat("%s %s tại %s | chờ MSS qua %s", dir == 1 ? "BUY" : "SELL", s.trigName,
          Px(s.extreme), Px(s.mssLevel)));
   }

   //--- TRIG: chờ MSS (nến đóng phá swing ngược hướng gần nhất)
   if(s.state == ST_TRIG)
   {
      if(dir == 1)  s.extreme = MathMin(s.extreme, TF_E.r[1].low);
      else          s.extreme = MathMax(s.extreme, TF_E.r[1].high);
      if(dir * (c1 - s.liqPrice) < 0 && TF_E.r[1].time > s.tTrig)
      { ResetSetup(s, dir, "đóng cửa ngược qua vùng vừa quét (không reclaim)"); return; }
      if(MathAbs(s.extreme - s.liqPrice) > InpSweepMaxATR * TF_L.atr * 1.5)
      { ResetSetup(s, dir, "xuyên quá sâu - có thể là breakout"); return; }
      if(TF_E.Shift(s.tTrig) - 1 > InpMSSMaxBars)
      { ResetSetup(s, dir, "quá thời gian chờ MSS"); return; }
      if(dir * (c1 - s.mssLevel) > 0)
      {
         s.tMSS = TF_E.r[1].time;
         if(!BuildPOI(s, dir)) { ResetSetup(s, dir, "MSS nhưng không có displacement/POI hợp lệ"); return; }
         string det;
         s.score = CalcScore(s, dir, det);
         s.detail = det;
         s.state = ST_WAIT;
         string pt = (s.poiType == POIT_FVG) ? "FVG" : (s.poiType == POIT_IFVG ? "IFVG" : "OB");
         Log(StringFormat("MSS %s xác nhận @%s | POI %s [%s - %s] | điểm sơ bộ %d: %s",
             dir == 1 ? "tăng" : "giảm", Px(c1), pt, Px(s.poiBot), Px(s.poiTop), s.score, det));
         if(InpEntryTrig == TRIG_LIMIT) PlaceLimit(s, dir);
      }
      return;
   }

   //--- WAIT: chờ giá hồi về POI
   if(s.state == ST_WAIT)
   {
      if(dir * (c1 - s.extreme) < 0) { ResetSetup(s, dir, "đóng cửa qua điểm vô hiệu"); return; }
      if(TF_E.Shift(s.tMSS) - 1 > InpSetupExpiryBars) { ResetSetup(s, dir, "hết hạn chờ hồi POI"); return; }
      bool pending = (s.pendTicket > 0 && OrderSelect(s.pendTicket));
      if(s.pendTicket > 0 && !pending)
      {
         if(PositionExistsById((long)s.pendTicket))
            Log(StringFormat("Limit %s đã khớp (ticket %I64u)", dir == 1 ? "BUY" : "SELL", s.pendTicket));
         s.pendTicket = 0;
         ResetSetup(s, dir, "");
         return;
      }
      double edge = (dir == 1) ? s.poiTop : s.poiBot;
      double run  = (dir == 1) ? ExtremeSince(1, s.tMSS) - edge : edge - ExtremeSince(-1, s.tMSS);
      double rEst = MathAbs(edge - s.extreme);
      if(rEst > 0 && run >= InpCancelRunR * rEst) { ResetSetup(s, dir, "giá chạy xa, không hồi - không đuổi giá"); return; }

      if(InpEntryTrig == TRIG_LIMIT)
      {
         if(s.pendTicket == 0) PlaceLimit(s, dir);
         return;
      }
      if(InpEntryTrig == TRIG_CLOSE_CONFIRM)
      {
         bool conf;
         if(dir == 1)
            conf = (TF_E.r[1].low <= s.poiTop && c1 >= s.poiBot && c1 > TF_E.r[1].open);
         else
            conf = (TF_E.r[1].high >= s.poiBot && c1 <= s.poiTop && c1 < TF_E.r[1].open);
         if(conf) TryEnter(s, dir);
      }
   }
}

// Chế độ chạm POI: kiểm tra theo tick
void CheckTouch(Setup &s, int dir)
{
   if(s.state != ST_WAIT) return;
   if(TimeCurrent() - s.lastTry < 10) return;
   if(dir == 1)
   {
      double a = Ask();
      if(a <= s.poiTop && Bid() > s.extreme) TryEnter(s, dir);
   }
   else
   {
      double b = Bid();
      if(b >= s.poiBot && Ask() < s.extreme) TryEnter(s, dir);
   }
}

//+------------------------------------------------------------------+
//| QUẢN LÝ LỆNH: chốt từng phần, hòa vốn, trailing                   |
//+------------------------------------------------------------------+
void ModifySL(ulong tk, int dir, double newSL, double curSL, double tp)
{
   newSL = NormalizeDouble(newSL, _Digits);
   if(curSL > 0 && dir * (newSL - curSL) <= _Point) return;   // chỉ dời theo hướng có lợi
   double minD = StopsDist();
   if(dir == 1  && newSL > Bid() - minD) return;
   if(dir == -1 && newSL < Ask() + minD) return;
   if(!trade.PositionModify(tk, newSL, tp))
      Print("[VTE SMC-ICT] Sửa SL thất bại: ", trade.ResultRetcode(), " ", trade.ResultRetcodeDescription());
}

void PartialClose(ulong tk, double volNow, double v0, double pct, string tag)
{
   double minL = MinLot();
   double cv = NormalizeLot(v0 * pct / 100.0);
   if(cv <= 0 || cv < minL) return;
   if(volNow - cv < minL - 1e-9) return;
   if(trade.PositionClosePartial(tk, cv))
      Log(StringFormat("Chốt %s: đóng %.2f lot (ticket %I64u)", tag, cv, tk));
}

void ManagePositions()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      long   id  = PositionGetInteger(POSITION_IDENTIFIER);
      int    dir = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? 1 : -1;
      double op  = PositionGetDouble(POSITION_PRICE_OPEN);
      double sl  = PositionGetDouble(POSITION_SL);
      double tp  = PositionGetDouble(POSITION_TP);
      double vol = PositionGetDouble(POSITION_VOLUME);
      string k   = PlanKey(id);
      double risk = GVGet(k + "r");
      double tp1  = GVGet(k + "t1");
      double tp2  = GVGet(k + "t2");
      double v0   = GVGet(k + "v");
      int    st   = (int)GVGet(k + "st");
      if(risk <= 0)
      {
         if(sl <= 0) continue;
         risk = MathAbs(op - sl);
         if(risk <= 0) continue;
      }
      if(v0 <= 0) v0 = vol;
      double cur  = (dir == 1) ? Bid() : Ask();
      double rNow = dir * (cur - op) / risk;

      // TP1
      if(st < 1 && tp1 > 0 && dir * (cur - tp1) >= 0)
      {
         PartialClose(tk, vol, v0, InpPartial1Pct, "TP1");
         GlobalVariableSet(k + "st", 1);
         st = 1;
         if(InpUseBE) ModifySL(tk, dir, op + dir * InpBE_LockR * risk, sl, tp);
         continue;   // dữ liệu vị thế đã đổi, xử lý tiếp ở tick sau
      }
      // TP2
      if(st < 2 && tp2 > 0 && dir * (cur - tp2) >= 0 && dir * (tp - tp2) > _Point)
      {
         PartialClose(tk, vol, v0, InpPartial2Pct, "TP2");
         GlobalVariableSet(k + "st", 2);
         continue;
      }
      // Hòa vốn
      if(InpUseBE && rNow >= InpBE_R)
      {
         double be = op + dir * InpBE_LockR * risk;
         if(sl <= 0 || dir * (be - sl) > _Point) { ModifySL(tk, dir, be, sl, tp); continue; }
      }
      // Trailing
      if(InpTrailMode != TRAIL_NONE && rNow >= InpTrailStartR && TF_E.ready)
      {
         double nsl = 0;
         if(InpTrailMode == TRAIL_ATR)
            nsl = cur - dir * InpTrailATRMult * TF_E.atr;
         else
         {
            int idx = TF_E.LastSwingIdx(dir == 1 ? -1 : 1, TimeCurrent() + 1);
            if(idx >= 0) nsl = TF_E.swPrice[idx] - dir * InpSLBufferATR * TF_E.atr;
         }
         if(nsl > 0 && dir * (nsl - op) > 0) ModifySL(tk, dir, nsl, sl, tp);
      }
   }
}

//+------------------------------------------------------------------+
//| THỐNG KÊ RỦI RO: P/L ngày, tuần, chuỗi thua                       |
//+------------------------------------------------------------------+
void UpdateRiskStats()
{
   g_statsDirty = false;
   datetime now       = TimeCurrent();
   datetime dayStart  = iTime(_Symbol, PERIOD_D1, 0);
   datetime weekStart = iTime(_Symbol, PERIOD_W1, 0);
   if(!HistorySelect(now - 35 * 86400, now + 3600)) return;
   int total = HistoryDealsTotal();
   g_dayPL = 0; g_weekPL = 0;
   long     ids[];
   double   net[];
   datetime lastOut[];
   int np = 0;
   for(int i = 0; i < total; i++)
   {
      ulong d = HistoryDealGetTicket(i);
      if(d == 0) continue;
      if(HistoryDealGetInteger(d, DEAL_MAGIC) != InpMagic) continue;
      if(HistoryDealGetString(d, DEAL_SYMBOL) != _Symbol) continue;
      long     en = HistoryDealGetInteger(d, DEAL_ENTRY);
      double   pl = HistoryDealGetDouble(d, DEAL_PROFIT) + HistoryDealGetDouble(d, DEAL_SWAP) +
                    HistoryDealGetDouble(d, DEAL_COMMISSION);
      datetime t  = (datetime)HistoryDealGetInteger(d, DEAL_TIME);
      if(t >= dayStart)  g_dayPL  += pl;
      if(t >= weekStart) g_weekPL += pl;
      long pid = HistoryDealGetInteger(d, DEAL_POSITION_ID);
      int  ix  = -1;
      for(int j = 0; j < np; j++) if(ids[j] == pid) { ix = j; break; }
      if(ix < 0)
      {
         ArrayResize(ids, np + 1); ArrayResize(net, np + 1); ArrayResize(lastOut, np + 1);
         ids[np] = pid; net[np] = 0; lastOut[np] = 0; ix = np; np++;
      }
      net[ix] += pl;
      if(en == DEAL_ENTRY_OUT || en == DEAL_ENTRY_OUT_BY) lastOut[ix] = t;
   }
   // đếm chuỗi thua từ vị thế đóng gần nhất
   g_consec = 0; g_lastLossTime = 0;
   bool used[];
   ArrayResize(used, np);
   ArrayInitialize(used, false);
   while(true)
   {
      int best = -1;
      for(int j = 0; j < np; j++)
      {
         if(used[j] || lastOut[j] == 0) continue;
         if(PositionExistsById(ids[j])) continue;
         if(best < 0 || lastOut[j] > lastOut[best]) best = j;
      }
      if(best < 0) break;
      used[best] = true;
      if(net[best] < 0)
      {
         g_consec++;
         if(g_lastLossTime == 0) g_lastLossTime = lastOut[best];
      }
      else break;
   }
}

//+------------------------------------------------------------------+
//| VẼ: S/R, mô hình, thanh khoản, setup                              |
//+------------------------------------------------------------------+
void DrawHTF()
{
   if(!InpDrawObjects) return;
   ObjectsDeleteAll(0, g_prefix + "Z");
   ObjectsDeleteAll(0, g_prefix + "P");
   int b0 = (int)MathMin(120, TF_P.n - 1);
   datetime t1 = TF_P.r[b0].time;
   datetime t2 = TimeCurrent() + PeriodSeconds(TF_P.tf) * 6;
   for(int z = 0; z < g_nz; z++)
   {
      color c = g_zone[z].d1 ? C'70,60,25' : C'40,48,70';
      DrawRect(g_prefix + "Z" + IntegerToString(z), t1, g_zone[z].hi, t2, g_zone[z].lo, c);
      DrawText(g_prefix + "ZT" + IntegerToString(z), t1, g_zone[z].hi,
               StringFormat("S/R %s x%d", g_zone[z].d1 ? "D1+H4" : "H4", g_zone[z].touches), clrSilver, 7);
   }
   for(int i = 0; i < g_npat; i++)
   {
      color c = (g_pat[i].dir == 1) ? clrDodgerBlue : clrOrangeRed;
      DrawLine(g_prefix + "PL" + IntegerToString(i), g_pat[i].tA, g_pat[i].pA, g_pat[i].tB, g_pat[i].pB, c, STYLE_DASH, 2);
      DrawText(g_prefix + "PT" + IntegerToString(i), g_pat[i].tB, g_pat[i].pB,
               g_pat[i].name + " " + TFStr(g_tf[g_pat[i].tfi].tf) + (g_pat[i].failed ? " (thất bại)" : ""), c, 8);
   }
}

void DrawLiq()
{
   if(!InpDrawObjects) return;
   ObjectsDeleteAll(0, g_prefix + "L");
   datetime t2 = TimeCurrent() + PeriodSeconds(TF_L.tf) * 8;
   for(int i = 0; i < g_nliq; i++)
   {
      if(g_liq[i].tBreach != 0 || g_liq[i].rank < 2) continue;
      color c = (g_liq[i].type == 1) ? clrMediumSeaGreen : clrIndianRed;
      DrawLine(g_prefix + "L" + IntegerToString(i), g_liq[i].tForm, g_liq[i].price, t2, g_liq[i].price, c, STYLE_DOT, 1);
      DrawText(g_prefix + "LT" + IntegerToString(i), t2, g_liq[i].price, g_liq[i].name, c, 7);
   }
}

void DrawSetups()
{
   if(!InpDrawObjects) return;
   for(int si = 0; si < 2; si++)
   {
      int dir = (si == 0) ? 1 : -1;
      string pre = g_prefix + "S" + IntegerToString(si) + "_";
      if(g_set[si].state == ST_IDLE) continue;
      color c = (dir == 1) ? clrLime : clrRed;
      DrawArrow(pre + "SW", g_set[si].tTrig, g_set[si].extreme, dir == 1 ? 233 : 234, c);
      DrawLine(pre + "MSS", g_set[si].tStart, g_set[si].mssLevel, TimeCurrent() + PeriodSeconds(TF_E.tf) * 5,
               g_set[si].mssLevel, c, STYLE_DASHDOT, 1);
      if(g_set[si].state == ST_WAIT)
      {
         color pc = (dir == 1) ? C'20,80,40' : C'90,25,25';
         DrawRect(pre + "POI", g_set[si].poiTime, g_set[si].poiTop,
                  TimeCurrent() + PeriodSeconds(TF_E.tf) * 10, g_set[si].poiBot, pc);
      }
   }
}

//+------------------------------------------------------------------+
//| DASHBOARD                                                        |
//+------------------------------------------------------------------+
void DashLine(int row, string text, color c)
{
   string nm = g_prefix + "DB_L" + IntegerToString(row);
   if(ObjectFind(0, nm) < 0)
   {
      ObjectCreate(0, nm, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, nm, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, nm, OBJPROP_XDISTANCE, 16);
      ObjectSetInteger(0, nm, OBJPROP_YDISTANCE, 30 + row * 17);
      ObjectSetString(0, nm, OBJPROP_FONT, "Segoe UI");
      ObjectSetInteger(0, nm, OBJPROP_FONTSIZE, 9);
      ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
   }
   ObjectSetString(0, nm, OBJPROP_TEXT, text);
   ObjectSetInteger(0, nm, OBJPROP_COLOR, c);
}

string SetupText(int si)
{
   string side = (si == 0) ? "BUY " : "SELL";
   if(g_set[si].state == ST_IDLE) return("Setup " + side + ": chờ sweep / retest");
   if(g_set[si].state == ST_TRIG)
      return(StringFormat("Setup %s: %s, chờ MSS qua %s", side, g_set[si].trigName, Px(g_set[si].mssLevel)));
   string pt = (g_set[si].poiType == POIT_FVG) ? "FVG" : (g_set[si].poiType == POIT_IFVG ? "IFVG" : "OB");
   return(StringFormat("Setup %s: chờ hồi %s [%s-%s] | điểm %d%s", side, pt, Px(g_set[si].poiBot),
          Px(g_set[si].poiTop), g_set[si].score, g_set[si].pendTicket > 0 ? " | Limit đã đặt" : ""));
}

void DrawDashboard()
{
   if(!InpShowDashboard) return;
   g_lastDash = TimeLocal();
   int rows = 17;
   string bg = g_prefix + "DB_BG";
   if(ObjectFind(0, bg) < 0)
   {
      ObjectCreate(0, bg, OBJ_RECTANGLE_LABEL, 0, 0, 0);
      ObjectSetInteger(0, bg, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, bg, OBJPROP_XDISTANCE, 8);
      ObjectSetInteger(0, bg, OBJPROP_YDISTANCE, 24);
      ObjectSetInteger(0, bg, OBJPROP_XSIZE, 470);
      ObjectSetInteger(0, bg, OBJPROP_YSIZE, rows * 17 + 14);
      ObjectSetInteger(0, bg, OBJPROP_BGCOLOR, C'16,20,32');
      ObjectSetInteger(0, bg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, bg, OBJPROP_COLOR, C'70,90,140');
      ObjectSetInteger(0, bg, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, bg, OBJPROP_HIDDEN, true);
   }
   double spr = (Ask() - Bid()) / g_myPoint;
   int r = 0;
   DashLine(r++, "VŨ TRỤ EA | SMC + ICT + S/R + MÔ HÌNH GIÁ", clrGold);
   DashLine(r++, StringFormat("%s | Magic %I64d | Spread %.1f pip | %s", _Symbol, InpMagic, spr,
            g_ready ? "Dữ liệu OK" : "Đang tải dữ liệu"), clrSilver);
   if(!g_ready) { DashLine(r++, g_status, clrTomato); return; }
   DashLine(r++, StringFormat("%s: %s (%s) | %s: %s (%s)", TFStr(TF_D.tf), TrendStr(TF_D.trend), EvtStr(TF_D.evt),
            TFStr(TF_P.tf), TrendStr(TF_P.trend), EvtStr(TF_P.evt)), clrWhite);
   DashLine(r++, StringFormat("%s: %s | %s: %s | %s: %s", TFStr(TF_C.tf), TrendStr(TF_C.trend),
            TFStr(TF_L.tf), TrendStr(TF_L.trend), TFStr(TF_E.tf), TrendStr(TF_E.trend)), clrWhite);
   string modeTxt = (InpCtxMode == CTX_STRICT) ? "A-Nghiêm ngặt" : (InpCtxMode == CTX_H4_MAIN ? "B-H4 chính" : "C-Độc lập");
   int prefer = TF_P.trend;
   if(InpCtxMode == CTX_STRICT && TF_D.trend != TF_P.trend) prefer = 0;
   DashLine(r++, StringFormat("Hướng ưu tiên: %s | Chế độ %s", prefer == 1 ? "BUY" : (prefer == -1 ? "SELL" : "Đứng ngoài / chờ"), modeTxt),
            prefer == 1 ? clrLime : (prefer == -1 ? clrTomato : clrSilver));
   string pt1 = "Mô hình: chưa có mô hình xác nhận còn hiệu lực", pt2 = " ";
   if(g_npat > 0)
   {
      pt1 = "Mô hình:";
      pt2 = "   ";
      for(int i = 0; i < g_npat && i < 4; i++)
      {
         string one = StringFormat(" %s %s %s%s", g_pat[i].name, TFStr(g_tf[g_pat[i].tfi].tf),
                      g_pat[i].dir == 1 ? "Tăng" : "Giảm", g_pat[i].failed ? " (thất bại)" : "");
         if(i < 2) pt1 += (i > 0 ? " |" : "") + one;
         else      pt2 += (i > 2 ? " |" : "") + one;
      }
   }
   DashLine(r++, pt1, clrDeepSkyBlue);
   DashLine(r++, pt2, clrDeepSkyBlue);
   double px = Bid();
   double sup = 0, res = 0;
   for(int z = 0; z < g_nz; z++)
   {
      if(g_zone[z].hi < px && (sup == 0 || g_zone[z].hi > sup)) sup = g_zone[z].hi;
      if(g_zone[z].lo > px && (res == 0 || g_zone[z].lo < res)) res = g_zone[z].lo;
   }
   DashLine(r++, StringFormat("S/R gần: Hỗ trợ %s | Kháng cự %s | Vùng: %d", sup > 0 ? Px(sup) : "-", res > 0 ? Px(res) : "-", g_nz), clrWhite);
   int ib = NearestLiq(1, px), is = NearestLiq(-1, px);
   DashLine(r++, StringFormat("BSL gần: %s | SSL gần: %s",
            ib >= 0 ? Px(g_liq[ib].price) + " (" + g_liq[ib].name + ")" : "-",
            is >= 0 ? Px(g_liq[is].price) + " (" + g_liq[is].name + ")" : "-"), clrWhite);
   double dh, dl;
   string pdTxt = "Dealing range: -";
   if(DealingRange(dh, dl))
   {
      double eq = (dh + dl) / 2.0;
      pdTxt = StringFormat("Dealing range %s: %s - %s | EQ %s | Giá ở %s", TFStr(TF_C.tf), Px(dl), Px(dh), Px(eq),
              px > eq ? "Premium" : "Discount");
   }
   DashLine(r++, pdTxt, clrWhite);
   DashLine(r++, "Phiên: " + KillZoneName(TimeCurrent()), InKillZone(TimeCurrent()) ? clrLime : clrSilver);
   DashLine(r++, SetupText(0), g_set[0].state == ST_IDLE ? clrSilver : clrLime);
   DashLine(r++, SetupText(1), g_set[1].state == ST_IDLE ? clrSilver : clrTomato);
   string fw = "";
   bool fo = FiltersOK(0, fw);
   DashLine(r++, "Bộ lọc: " + (fo ? "OK" : fw), fo ? clrLime : clrOrange);
   string lw = "";
   bool lh = LossLimitsHit(lw);
   DashLine(r++, StringFormat("Lệnh %d/%d | P/L ngày %.2f | tuần %.2f | Chuỗi thua %d%s", CountMine(true), InpMaxPositions,
            g_dayPL + FloatingPL(), g_weekPL + FloatingPL(), g_consec, lh ? " | " + lw : ""), lh ? clrTomato : clrWhite);
   DashLine(r++, StringSubstr(g_status, 0, 95), clrKhaki);
}

//+------------------------------------------------------------------+
//| CẬP NHẬT DỮ LIỆU ĐA KHUNG                                        |
//+------------------------------------------------------------------+
bool UpdateAll()
{
   bool ch[5];
   for(int i = 0; i < 5; i++)
   {
      ch[i] = g_tf[i].Update();
      if(!g_tf[i].ready) { g_ready = false; g_status = "Chờ dữ liệu " + TFStr(g_tf[i].tf); return(false); }
   }
   if(ch[TFI_CTX] || ch[TFI_PAT] || !g_builtHTF)
   {
      BuildSRZones();
      ScanPatterns();
      g_builtHTF = true;
      DrawHTF();
   }
   if(ch[TFI_LIQ] || ch[TFI_CONF] || ch[TFI_CTX] || !g_builtLiq)
   {
      BuildLiquidity();
      g_builtLiq = true;
      DrawLiq();
   }
   g_ready = true;
   return(true);
}

//+------------------------------------------------------------------+
//| SỰ KIỆN MT5                                                      |
//+------------------------------------------------------------------+
int OnInit()
{
   g_myPoint = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   if(digits == 3 || digits == 5) g_myPoint *= 10;

   trade.SetExpertMagicNumber((ulong)InpMagic);
   trade.SetDeviationInPoints(InpSlippagePts);
   trade.SetTypeFillingBySymbol(_Symbol);
   g_asyncEnabled = (InpUseAsync && !MQLInfoInteger(MQL_TESTER));
   trade.SetAsyncMode(g_asyncEnabled);

   if(InpTP1_R <= 0 || InpTP2_R < InpTP1_R || InpTP3_R < InpTP2_R)
   { Print("Lỗi: TP1 <= TP2 <= TP3 (R) và phải > 0"); return(INIT_PARAMETERS_INCORRECT); }
   if(InpPartial1Pct + InpPartial2Pct >= 100)
   { Print("Lỗi: tổng % chốt TP1 + TP2 phải < 100"); return(INIT_PARAMETERS_INCORRECT); }
   if(InpOTEMin >= InpOTEMax) { Print("Lỗi: OTE từ phải nhỏ hơn OTE đến"); return(INIT_PARAMETERS_INCORRECT); }
   if(PeriodSeconds(InpTF_Entry) > PeriodSeconds(InpTF_Liq) || PeriodSeconds(InpTF_Liq) > PeriodSeconds(InpTF_Confirm) ||
      PeriodSeconds(InpTF_Confirm) > PeriodSeconds(InpTF_Pattern) || PeriodSeconds(InpTF_Pattern) > PeriodSeconds(InpTF_Context))
      Print("Cảnh báo: thứ tự khung thời gian không giảm dần (D1 > H4 > H1 > M15 > M5).");

   if(!g_tf[TFI_CTX].Init(InpTF_Context, InpSwingHTF, InpBarsHTF) ||
      !g_tf[TFI_PAT].Init(InpTF_Pattern, InpSwingHTF, InpBarsHTF) ||
      !g_tf[TFI_CONF].Init(InpTF_Confirm, InpSwingHTF, InpBarsHTF) ||
      !g_tf[TFI_LIQ].Init(InpTF_Liq, InpSwingLTF, InpBarsLTF) ||
      !g_tf[TFI_ENT].Init(InpTF_Entry, InpSwingLTF, InpBarsLTF))
   { Print("Lỗi: không tạo được ATR handle cho khung thời gian."); return(INIT_FAILED); }

   g_hATR100 = iATR(_Symbol, InpTF_Entry, 100);
   if(g_hATR100 == INVALID_HANDLE) { Print("Lỗi: không tạo được ATR100"); return(INIT_FAILED); }
   if(InpUseEMAFilter)
   {
      g_hEMA = iMA(_Symbol, InpTF_Confirm, InpEMAPeriod, 0, MODE_EMA, PRICE_CLOSE);
      if(g_hEMA == INVALID_HANDLE) { Print("Lỗi: không tạo được EMA"); return(INIT_FAILED); }
   }
   if(InpUseRSIFilter)
   {
      g_hRSI = iRSI(_Symbol, InpTF_Entry, InpRSIPeriod, PRICE_CLOSE);
      if(g_hRSI == INVALID_HANDLE) { Print("Lỗi: không tạo được RSI"); return(INIT_FAILED); }
   }
   if(InpUseSMT && InpSMTSymbol != "" && !SymbolSelect(InpSMTSymbol, true))
      Print("Cảnh báo: không tìm thấy mã SMT ", InpSMTSymbol, " - SMT sẽ không cộng điểm.");

   if(AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
      Print("Cảnh báo: tài khoản không phải Hedging. EA vẫn chạy nhưng các lệnh cùng symbol sẽ gộp vị thế.");

   ResetSetup(g_set[0], 1, "");
   ResetSetup(g_set[1], -1, "");
   g_lastPOI[0] = 0; g_lastPOI[1] = 0;
   CleanOrphanPlans();
   g_statsDirty = true;

   Print(StringFormat("[VTE SMC-ICT] Khởi động | %s | myPoint %s | Async %s | Khung %s/%s/%s/%s/%s",
         _Symbol, DoubleToString(g_myPoint, _Digits), g_asyncEnabled ? "bật" : "tắt",
         TFStr(InpTF_Context), TFStr(InpTF_Pattern), TFStr(InpTF_Confirm), TFStr(InpTF_Liq), TFStr(InpTF_Entry)));
   if(InpShowDashboard) DrawDashboard();
   return(INIT_SUCCEEDED);
}

void OnDeinit(const int reason)
{
   for(int i = 0; i < 5; i++) g_tf[i].Release();
   if(g_hATR100 != INVALID_HANDLE) IndicatorRelease(g_hATR100);
   if(g_hEMA != INVALID_HANDLE)    IndicatorRelease(g_hEMA);
   if(g_hRSI != INVALID_HANDLE)    IndicatorRelease(g_hRSI);
   ObjectsDeleteAll(0, g_prefix);
}

void OnTick()
{
   ManagePositions();

   datetime eb = iTime(_Symbol, InpTF_Entry, 0);
   bool newBar = (eb != 0 && eb != g_lastEntryBar);
   if(newBar)
   {
      if(UpdateAll())
      {
         g_lastEntryBar = eb;
         UpdateRiskStats();
         ProcessSetup(g_set[0], 1);
         ProcessSetup(g_set[1], -1);
         DrawSetups();
      }
   }
   if(g_ready && InpEntryTrig == TRIG_TOUCH)
   {
      CheckTouch(g_set[0], 1);
      CheckTouch(g_set[1], -1);
   }
   if(InpShowDashboard && (newBar || TimeLocal() - g_lastDash >= 2)) DrawDashboard();
}

void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
{
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD) return;
   if(!HistoryDealSelect(trans.deal)) return;
   if(HistoryDealGetInteger(trans.deal, DEAL_MAGIC) != InpMagic) return;
   if(HistoryDealGetString(trans.deal, DEAL_SYMBOL) != _Symbol) return;
   g_statsDirty = true;
   long en = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
   if(en != DEAL_ENTRY_OUT && en != DEAL_ENTRY_OUT_BY) return;
   long   pid    = HistoryDealGetInteger(trans.deal, DEAL_POSITION_ID);
   long   reason = HistoryDealGetInteger(trans.deal, DEAL_REASON);
   double pl     = HistoryDealGetDouble(trans.deal, DEAL_PROFIT) + HistoryDealGetDouble(trans.deal, DEAL_SWAP) +
                   HistoryDealGetDouble(trans.deal, DEAL_COMMISSION);
   string why = (reason == DEAL_REASON_SL) ? "Stop Loss" : (reason == DEAL_REASON_TP ? "Take Profit" : "đóng bởi EA/tay");
   if(!PositionExistsById(pid))
   {
      DelPlan(pid);
      Log(StringFormat("ĐÓNG vị thế #%I64d - %s | P/L deal cuối %.2f", pid, why, pl));
   }
}
//+------------------------------------------------------------------+
