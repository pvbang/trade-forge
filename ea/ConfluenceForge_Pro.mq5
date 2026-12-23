//+------------------------------------------------------------------+
//|                                          ConfluenceForge_Pro.mq5 |
//|        ConfluenceForge Pro - 53-Indicator Confluence Signal Builder|
//|                                 Copyright 2026, ConfluenceForge   |
//+------------------------------------------------------------------+
#property copyright   "Copyright 2026, ConfluenceForge"
#property link        "https://www.mql5.com/en/users/your_login"
#property version     "1.00"
#property description "ConfluenceForge Pro - build your own trading system from 53 indicators."
#property description "Pick 1 Leading trigger, stack any Confirmation filters, read the live dashboard."
#property description "Signals print on closed bars only (no repaint). Includes Supply/Demand, FVG,"
#property description "Market Sessions, PVSRA vector candles, Liquidity zones, Pivots, Fibonacci and more."
#property indicator_chart_window
#property indicator_buffers 32
#property indicator_plots   24

//--- plot 0..4 : moving averages
#property indicator_label1  "MA 1"
#property indicator_type1   DRAW_LINE
#property indicator_color1  C'254,234,74'
#property indicator_width1  2
#property indicator_label2  "MA 2"
#property indicator_type2   DRAW_LINE
#property indicator_color2  C'253,84,87'
#property indicator_width2  2
#property indicator_label3  "MA 3"
#property indicator_type3   DRAW_LINE
#property indicator_color3  clrAqua
#property indicator_width3  2
#property indicator_label4  "MA 4"
#property indicator_type4   DRAW_LINE
#property indicator_color4  clrDodgerBlue
#property indicator_width4  2
#property indicator_label5  "MA 5"
#property indicator_type5   DRAW_LINE
#property indicator_color5  clrWhite
#property indicator_width5  2
//--- plot 5 : range filter
#property indicator_label6  "Range Filter"
#property indicator_type6   DRAW_COLOR_LINE
#property indicator_color6  clrLime,clrRed,clrOrange
#property indicator_width6  2
//--- plot 6,7 : supertrend
#property indicator_label7  "SuperTrend Up"
#property indicator_type7   DRAW_LINE
#property indicator_color7  C'0,200,83'
#property indicator_width7  2
#property indicator_label8  "SuperTrend Down"
#property indicator_type8   DRAW_LINE
#property indicator_color8  C'255,61,61'
#property indicator_width8  2
//--- plot 8 : halftrend
#property indicator_label9  "HalfTrend"
#property indicator_type9   DRAW_COLOR_LINE
#property indicator_color9  C'41,98,255',C'255,61,61'
#property indicator_width9  2
//--- plot 9 : psar
#property indicator_label10 "Parabolic SAR"
#property indicator_type10  DRAW_ARROW
#property indicator_color10 C'120,200,255'
#property indicator_width10 1
//--- plot 10 : vwap
#property indicator_label11 "VWAP"
#property indicator_type11  DRAW_LINE
#property indicator_color11 C'41,98,255'
#property indicator_width11 2
//--- plot 11..13 : bollinger
#property indicator_label12 "BB Upper"
#property indicator_type12  DRAW_LINE
#property indicator_color12 C'41,98,255'
#property indicator_label13 "BB Basis"
#property indicator_type13  DRAW_LINE
#property indicator_color13 C'255,109,0'
#property indicator_label14 "BB Lower"
#property indicator_type14  DRAW_LINE
#property indicator_color14 C'41,98,255'
//--- plot 14,15 : ichimoku lines
#property indicator_label15 "Ichimoku Conversion"
#property indicator_type15  DRAW_LINE
#property indicator_color15 C'41,98,255'
#property indicator_label16 "Ichimoku Base"
#property indicator_type16  DRAW_LINE
#property indicator_color16 C'183,28,28'
//--- plot 16 : ichimoku cloud
#property indicator_label17 "Cloud Span A;Cloud Span B"
#property indicator_type17  DRAW_FILLING
#property indicator_color17 C'24,58,32',C'66,26,26'
//--- plot 17,18 : range detector
#property indicator_label18 "Range Top"
#property indicator_type18  DRAW_LINE
#property indicator_color18 C'33,87,243'
#property indicator_style18 STYLE_DOT
#property indicator_label19 "Range Bottom"
#property indicator_type19  DRAW_LINE
#property indicator_color19 C'33,87,243'
#property indicator_style19 STYLE_DOT
//--- plot 19 : candles (PVSRA / Heikin Ashi)
#property indicator_label20 "Open;High;Low;Close"
#property indicator_type20  DRAW_COLOR_CANDLES
#property indicator_color20 clrLime,clrRed,clrBlue,clrMagenta,C'200,200,200',C'77,77,77',C'38,166,154',C'239,83,80'
//--- plot 20,21 : fractals
#property indicator_label21 "Fractal Up"
#property indicator_type21  DRAW_ARROW
#property indicator_color21 C'0,150,136'
#property indicator_label22 "Fractal Down"
#property indicator_type22  DRAW_ARROW
#property indicator_color22 C'244,67,54'
//--- plot 22,23 : signals
#property indicator_label23 "LONG Signal"
#property indicator_type23  DRAW_ARROW
#property indicator_color23 C'38,194,92'
#property indicator_width23 3
#property indicator_label24 "SHORT Signal"
#property indicator_type24  DRAW_ARROW
#property indicator_color24 C'243,64,64'
#property indicator_width24 3

//+------------------------------------------------------------------+
//| Indicator catalogue                                              |
//+------------------------------------------------------------------+
enum ENUM_CF_IND
  {
   CF_RANGE_FILTER=0, CF_RQK, CF_SUPERTREND, CF_HALFTREND, CF_ICHIMOKU, CF_SUPERICHI, CF_TSI, CF_TDFI,
   CF_TRENDLINE, CF_RANGE_DET, CF_HACOLT, CF_DONCHIAN, CF_STOCH, CF_RSI, CF_ROC, CF_VWAP, CF_CCI,
   CF_EMA2, CF_EMA3, CF_BXT, CF_BBPT, CF_DPO, CF_BBOSC, CF_CHANDELIER, CF_DMI, CF_PSAR, CF_MACD,
   CF_SSL, CF_WAE, CF_CMF, CF_VORTEX, CF_STC, CF_AO, CF_VOLOSC, CF_WOLF, CF_QQE, CF_HULL,
   CF_UTBOT, CF_AROON, CF_WPR, CF_MFI, CF_SQUEEZE, CF_LINREG, CF_KAMA, CF_FISHER,
   CF_EMA_FILTER, CF_RSI_MADIR, CF_RSI_LIMIT, CF_RSI_MALIMIT, CF_MCGINLEY, CF_CHOP, CF_DAMIANI, CF_VOLUME,
   CF_COUNT
  };

enum ENUM_CF_LEAD
  {
   LEAD_RANGE_FILTER=0, // Range Filter
   LEAD_RQK=1,          // Rational Quadratic Kernel (RQK)
   LEAD_SUPERTREND=2,   // SuperTrend
   LEAD_HALFTREND=3,    // Half Trend
   LEAD_ICHIMOKU=4,     // Ichimoku Cloud
   LEAD_SUPERICHI=5,    // SuperIchi
   LEAD_TSI=6,          // True Strength Indicator (TSI)
   LEAD_TDFI=7,         // Trend Direction Force Index (TDFI)
   LEAD_TRENDLINE=8,    // Trendline Breakout
   LEAD_RANGE_DET=9,    // Range Detector (breakout)
   LEAD_HACOLT=10,      // Heiken-Ashi Candlestick Oscillator
   LEAD_DONCHIAN=11,    // Donchian Trend Ribbon
   LEAD_STOCH=12,       // Stochastic
   LEAD_RSI=13,         // RSI
   LEAD_ROC=14,         // Rate of Change (ROC)
   LEAD_VWAP=15,        // VWAP
   LEAD_CCI=16,         // CCI
   LEAD_EMA2=17,        // 2 EMA Cross
   LEAD_EMA3=18,        // 3 EMA Cross
   LEAD_BXT=19,         // B-Xtrender
   LEAD_BBPT=20,        // Bull Bear Power Trend
   LEAD_DPO=21,         // Detrended Price Oscillator (DPO)
   LEAD_BBOSC=22,       // BB Oscillator
   LEAD_CHANDELIER=23,  // Chandelier Exit
   LEAD_DMI=24,         // DMI (ADX)
   LEAD_PSAR=25,        // Parabolic SAR (PSAR)
   LEAD_MACD=26,        // MACD
   LEAD_SSL=27,         // SSL Channel
   LEAD_WAE=28,         // Waddah Attar Explosion
   LEAD_CMF=29,         // Chaikin Money Flow
   LEAD_VORTEX=30,      // Vortex Index
   LEAD_STC=31,         // Schaff Trend Cycle (STC)
   LEAD_AO=32,          // Awesome Oscillator
   LEAD_VOLOSC=33,      // Volatility Oscillator
   LEAD_WOLF=34,        // Wolfpack ID
   LEAD_QQE=35,         // QQE Mod
   LEAD_HULL=36,        // Hull Suite
   LEAD_UTBOT=37,       // UT Bot (ATR Trailing Stop)  [NEW]
   LEAD_AROON=38,       // Aroon  [NEW]
   LEAD_WPR=39,         // Williams %R  [NEW]
   LEAD_MFI=40,         // Money Flow Index (MFI)  [NEW]
   LEAD_SQUEEZE=41,     // Squeeze Momentum  [NEW]
   LEAD_LINREG=42,      // Linear Regression Slope  [NEW]
   LEAD_KAMA=43,        // Kaufman Adaptive MA (KAMA)  [NEW]
   LEAD_FISHER=44       // Fisher Transform  [NEW]
  };

enum ENUM_CF_SIGSTYLE { SIG_ARROWS=0, // Arrows only
                        SIG_LABELS=1, // Labels only
                        SIG_BOTH=2    // Arrows + Labels
                      };
enum ENUM_CF_CORNER   { DC_TL=0, // Top-Left
                        DC_TR=1, // Top-Right
                        DC_BL=2, // Bottom-Left
                        DC_BR=3  // Bottom-Right
                      };
enum ENUM_CF_SIZE     { DS_SMALL=0, // Small
                        DS_NORMAL=1,// Normal
                        DS_LARGE=2  // Large
                      };
enum ENUM_CF_DASHBAR  { DB_CURRENT=0, // Current bar (live)
                        DB_CLOSED=1   // Last closed bar
                      };
enum ENUM_CF_MA       { MA_SMA=0, // SMA
                        MA_EMA=1, // EMA
                        MA_RMA=2, // RMA (Wilder)
                        MA_WMA=3, // WMA
                        MA_HMA=4, // HMA
                        MA_VWMA=5 // VWMA
                      };
enum ENUM_RF_TYPE     { RF_DEFAULT=0, // Default
                        RF_DW=1       // DW (smoothed average change)
                      };
enum ENUM_TSI_TYPE    { TSI_SIGNAL=0, // Signal Cross
                        TSI_ZERO=1    // Zero Line Cross
                      };
enum ENUM_EMA2_MODE   { E2_DEFAULT=0, // Default (on cross bar)
                        E2_LOOKBACK=1 // Lookback confirmation
                      };
enum ENUM_BX_TYPE     { BX_SHORTLONG=0, // Short and Long term trend
                        BX_SHORT=1      // Short term trend
                      };
enum ENUM_BBPT_TYPE   { BBPT_FOLLOW=0,  // Follow Trend
                        BBPT_WITHOUT=1  // Without Trend
                      };
enum ENUM_BBOSC_TYPE  { BBO_ENTER=0, // Entering Lower/Upper Band
                        BBO_EXIT=1   // Exiting Lower/Upper Band
                      };
enum ENUM_AO_TYPE     { AO_ZERO=0,   // Zero Line Cross
                        AO_AC_ZERO=1,// AC Zero Line Cross
                        AO_AC_MOM=2  // AC Momentum Bar
                      };
enum ENUM_ADX_TYPE    { ADX_ONLY=0,  // ADX only
                        ADX_DI=1,    // ADX & +DI -DI
                        ADX_ADV=2    // Advanced
                      };
enum ENUM_DV_TYPE     { DV_SIMPLE=0, // Simple
                        DV_THRESH=1, // Threshold
                        DV_10P=2     // 10p Difference
                      };
enum ENUM_STOCH_TYPE  { STO_CROSS=0, // CrossOver
                        STO_OBOS=1,  // CrossOver in OB & OS levels
                        STO_KD=2     // %K above/below %D
                      };
enum ENUM_RSI_TYPE    { RSI_MACROSS=0, // RSI MA Cross
                        RSI_EXIT=1,    // RSI Exits OB/OS zones
                        RSI_LEVEL=2    // RSI Level
                      };
enum ENUM_MACD_TYPE   { MACD_CROSS=0, // MACD Crossover
                        MACD_ZERO=1   // Zero line crossover
                      };
enum ENUM_VOL_TYPE    { VOL_ABOVE=0, // Volume above MA
                        VOL_SIMPLE=1,// Simple up/down volume
                        VOL_DELTA=2  // Delta
                      };
enum ENUM_QQE_TYPE    { QQE_LINE=0, // Line
                        QQE_BAR=1,  // Bar
                        QQE_BOTH=2  // Line & Bar
                      };
enum ENUM_HULL_MODE   { HULL_HMA=0, // HMA
                        HULL_THMA=1,// THMA
                        HULL_EHMA=2 // EHMA
                      };
enum ENUM_VI_TYPE     { VI_SIMPLE=0, // Simple
                        VI_ADV=1     // Advanced
                      };
enum ENUM_PIV_TYPE    { PV_TRAD=0, // Traditional
                        PV_FIB=1,  // Fibonacci
                        PV_WOOD=2, // Woodie
                        PV_CLAS=3, // Classic
                        PV_CAM=4   // Camarilla
                      };
enum ENUM_PIV_TF      { PVT_AUTO=0, // Auto
                        PVT_D1=1,   // Daily
                        PVT_W1=2,   // Weekly
                        PVT_MN=3    // Monthly
                      };
enum ENUM_VW_ANCHOR   { VW_SESSION=0, // Session (day)
                        VW_WEEK=1,    // Week
                        VW_MONTH=2    // Month
                      };

//+------------------------------------------------------------------+
//| Inputs                                                           |
//+------------------------------------------------------------------+
input group "======== SIGNAL ENGINE ========"
input ENUM_CF_LEAD     InpLeading        = LEAD_RANGE_FILTER; // Leading Indicator (trigger)
input int              InpExpiry         = 3;     // Signal Expiry (candles for confirmations to agree)
input bool             InpAlternate      = true;  // Alternate signals (no LONG after LONG)
input bool             InpCloseOnly      = true;  // Signals on closed bars only (non-repainting)
input int              InpBars           = 3000;  // Bars to calculate & draw
input bool             InpShowSignals    = true;  // Show LONG / SHORT signals
input ENUM_CF_SIGSTYLE InpSigStyle       = SIG_BOTH; // Signal style
input bool             InpShowExpired    = true;  // Mark expired setups (hover = failed filters)
input color            InpLongClr        = C'38,194,92';  // Long colour
input color            InpShortClr       = C'243,64,64';  // Short colour

input group "======== DASHBOARD ========"
input bool             InpShowDash       = true;      // Show dashboard
input ENUM_CF_CORNER   InpDashCorner     = DC_BR;     // Dashboard position
input ENUM_CF_SIZE     InpDashSize       = DS_NORMAL; // Dashboard size
input ENUM_CF_DASHBAR  InpDashBar        = DB_CURRENT;// Dashboard reads
input int              InpDashMarginX    = 12;        // Margin X (px)
input int              InpDashMarginY    = 28;        // Margin Y (px)

input group "======== ALERTS ========"
input bool             InpAlertPopup     = true;   // Popup alert
input bool             InpAlertSound     = false;  // Sound alert
input string           InpAlertSoundFile = "alert.wav"; // Sound file
input bool             InpAlertPush      = false;  // Push notification
input bool             InpAlertEmail     = false;  // Email

input group "======== CONFIRMATION INDICATORS (FILTERS) ========"
input bool InpC_RF       = false; // Range Filter
input bool InpC_RQK      = true;  // Rational Quadratic Kernel (RQK)
input bool InpC_ST       = false; // SuperTrend
input bool InpC_HT       = false; // Half Trend
input bool InpC_ICHI     = false; // Ichimoku Cloud
input bool InpC_SICHI    = false; // SuperIchi
input bool InpC_TSI      = false; // True Strength Indicator (TSI)
input bool InpC_TDFI     = false; // Trend Direction Force Index (TDFI)
input bool InpC_TL       = false; // Trendline Breakout
input bool InpC_RD       = false; // Range Detector (filter: outside active range)
input bool InpC_HACOLT   = false; // Heiken-Ashi Candlestick Oscillator
input bool InpC_DON      = false; // Donchian Trend Ribbon
input bool InpC_STOCH    = false; // Stochastic
input bool InpC_RSI      = false; // RSI
input bool InpC_ROC      = false; // Rate of Change (ROC)
input bool InpC_VWAP     = false; // VWAP
input bool InpC_CCI      = false; // CCI
input bool InpC_EMA2     = false; // 2 EMA Cross
input bool InpC_EMA3     = false; // 3 EMA Cross
input bool InpC_BXT      = false; // B-Xtrender
input bool InpC_BBPT     = false; // Bull Bear Power Trend
input bool InpC_DPO      = false; // Detrended Price Oscillator (DPO)
input bool InpC_BBOSC    = false; // BB Oscillator
input bool InpC_CE       = false; // Chandelier Exit
input bool InpC_DMI      = false; // DMI (ADX)
input bool InpC_PSAR     = false; // Parabolic SAR
input bool InpC_MACD     = false; // MACD
input bool InpC_SSL      = false; // SSL Channel
input bool InpC_WAE      = false; // Waddah Attar Explosion
input bool InpC_CMF      = false; // Chaikin Money Flow
input bool InpC_VI       = false; // Vortex Index
input bool InpC_STC      = false; // Schaff Trend Cycle (STC)
input bool InpC_AO       = false; // Awesome Oscillator
input bool InpC_VO       = false; // Volatility Oscillator
input bool InpC_WOLF     = false; // Wolfpack ID
input bool InpC_QQE      = false; // QQE Mod
input bool InpC_HULL     = false; // Hull Suite
input bool InpC_UTBOT    = false; // UT Bot (ATR Trailing Stop)
input bool InpC_AROON    = false; // Aroon
input bool InpC_WPR      = false; // Williams %R
input bool InpC_MFI      = false; // Money Flow Index (MFI)
input bool InpC_SQZ      = false; // Squeeze Momentum
input bool InpC_LR       = false; // Linear Regression Slope
input bool InpC_KAMA     = false; // Kaufman Adaptive MA (KAMA)
input bool InpC_FISHER   = false; // Fisher Transform
input bool InpC_EMAF     = false; // EMA Filter (price vs EMA)
input bool InpC_RSIMAD   = false; // RSI MA Direction
input bool InpC_RSILIM   = false; // RSI Limit
input bool InpC_RSIMALIM = false; // RSI MA Limit
input bool InpC_MD       = false; // McGinley Dynamic
input bool InpC_CHOP     = false; // Choppiness Index (trend filter)
input bool InpC_DV       = false; // Damiani Volatmeter (volatility filter)
input bool InpC_VOL      = false; // Volume

input group "======== SWITCH BOARD (OVERLAYS) ========"
input bool InpSw_MA       = false; // Moving Averages
input bool InpSw_SD       = true;  // Supply / Demand zones
input bool InpSw_PSAR     = false; // Parabolic SAR
input bool InpSw_ICHI     = false; // Ichimoku Cloud
input bool InpSw_HA       = false; // Heikin-Ashi candles
input bool InpSw_FIB      = false; // Auto Fibonacci
input bool InpSw_RD       = false; // Range Detector
input bool InpSw_VWAP     = false; // VWAP
input bool InpSw_BB       = false; // Bollinger Bands
input bool InpSw_ST       = false; // SuperTrend
input bool InpSw_HT       = false; // Half Trend
input bool InpSw_RF       = false; // Range Filter
input bool InpSw_PVSRA    = true;  // PVSRA vector candles
input bool InpSw_LZ       = false; // Liquidity zones (vector candle zones)
input bool InpSw_FVG      = false; // Fair Value Gaps
input bool InpSw_PIV      = false; // Pivot levels
input bool InpSw_FRACTAL  = false; // Fractals
input bool InpSw_SESS     = true;  // Market sessions
input bool InpApplyTheme  = true;  // Apply ConfluenceForge dark chart theme

input group "======== MOVING AVERAGES ========"
input bool       InpMA1On=true;  // MA1 On
input int InpMA1Len=5;  // MA1 Len
input ENUM_CF_MA InpMA1Type=MA_EMA;  // MA1 Type
input bool       InpMA2On=true;  // MA2 On
input int InpMA2Len=13;  // MA2 Len
input ENUM_CF_MA InpMA2Type=MA_EMA;  // MA2 Type
input bool       InpMA3On=false;  // MA3 On
input int InpMA3Len=20;  // MA3 Len
input ENUM_CF_MA InpMA3Type=MA_EMA;  // MA3 Type
input bool       InpMA4On=true;  // MA4 On
input int InpMA4Len=50;  // MA4 Len
input ENUM_CF_MA InpMA4Type=MA_EMA;  // MA4 Type
input bool       InpMA5On=true;  // MA5 On
input int InpMA5Len=200;  // MA5 Len
input ENUM_CF_MA InpMA5Type=MA_EMA;  // MA5 Type

input group "======== RANGE FILTER ========"
input ENUM_RF_TYPE InpRFType   = RF_DEFAULT; // Type
input int          InpRFPer    = 100;  // Period
input double       InpRFMult   = 3.0;  // Multiplier
input double       InpRFDWQty  = 2.618;// DW range size
input int          InpRFDWPer  = 14;   // DW range period
input int          InpRFDWSm   = 27;   // DW smoothing period

input group "======== RATIONAL QUADRATIC KERNEL ========"
input double InpRQKLook   = 8.0;  // Lookback window
input double InpRQKWeight = 8.0;  // Relative weighting
input int    InpRQKStart  = 25;   // Start regression at bar

input group "======== SUPERTREND ========"
input int    InpSTPer  = 10;   // ATR period
input double InpSTMult = 3.0;  // ATR multiplier
input bool   InpSTWilder = true; // Wilder ATR (false = SMA of TR)

input group "======== HALF TREND ========"
input int    InpHTAmp = 2; // Amplitude
input double InpHTDev = 2; // Channel deviation

input group "======== ICHIMOKU / SUPERICHI ========"
input int    InpIchiConv = 9;  // Conversion line
input int    InpIchiBase = 26; // Base line
input int    InpIchiSpanB= 52; // Leading span B
input int    InpIchiDisp = 26; // Displacement
input int    InpSITenkan = 9;  // SITenkan
input double InpSITenkanM = 2.0;  // SITenkan M
input int    InpSIKijun  = 26;  // SIKijun
input double InpSIKijunM  = 4.0;  // SIKijun M
input int    InpSISpanB  = 52;  // SISpan B
input double InpSISpanBM  = 6.0;  // SISpan BM

input group "======== TSI / TDFI / TRENDLINE ========"
input int           InpTSILong=25;  // TSILong
input int InpTSIShort=13;  // TSIShort
input int InpTSISig=13;  // TSISig
input ENUM_TSI_TYPE InpTSIType=TSI_SIGNAL;  // TSIType
input int    InpTDFILook = 13;  // TDFILook
input int InpTDFIMma=13;  // TDFIMma
input int InpTDFISmma=13;  // TDFISmma
input int InpTDFIN=3;  // TDFIN
input double InpTDFIHigh = 0.05;  // TDFIHigh
input double InpTDFILow = -0.05;  // TDFILow
input int    InpTLLen = 14;  // TLLen
input double InpTLSlope = 1.0;  // TLSlope

input group "======== RANGE DETECTOR / HACOLT / DONCHIAN ========"
input int    InpRDLen=20;  // RDLen
input double InpRDMult=1.0;  // RDMult
input int InpRDAtr=500;  // RDAtr
input int    InpHATema=55;  // HATema
input int InpHAEma=60;  // HAEma
input double InpHACandle=1.1;  // HACandle
input int    InpDonLen=15;  // Don Len

input group "======== STOCHASTIC / RSI / ROC / CCI ========"
input int             InpStoLen=14;  // Sto Len
input int InpStoK=3;  // Sto K
input int InpStoD=3;  // Sto D
input int InpStoOB=80;  // Sto OB
input int InpStoOS=20;  // Sto OS
input ENUM_STOCH_TYPE InpStoType=STO_CROSS;  // Sto Type
input int             InpRSILen=14;  // RSILen
input int InpRSIMaLen=14;  // RSIMa Len
input ENUM_CF_MA InpRSIMaType=MA_SMA;  // RSIMa Type
input ENUM_RSI_TYPE   InpRSIType=RSI_MACROSS;  // RSIType
input int             InpRSIOB=80;  // RSIOB
input int InpRSIOS=20;  // RSIOS
input int InpRSIMid=50;  // RSIMid
input int             InpRSILimUp=40;  // RSILim Up
input int InpRSILimDn=60;  // RSILim Dn
input int InpRSIMaLimUp=40;  // RSIMa Lim Up
input int InpRSIMaLimDn=60;  // RSIMa Lim Dn
input int             InpROCLen=9;  // ROCLen
input int             InpCCILen=20;  // CCILen
input int InpCCIUp=100;  // CCIUp
input int InpCCIDn=-100;  // CCIDn

input group "======== VWAP / EMA CROSS ========"
input ENUM_VW_ANCHOR InpVWAnchor=VW_SESSION;  // VWAnchor
input int            InpE2Fast=50;  // E2 Fast
input int InpE2Slow=200;  // E2 Slow
input ENUM_EMA2_MODE InpE2Mode=E2_DEFAULT;  // E2 Mode
input int InpE2Look=3;  // E2 Look
input int            InpE3a=9;  // E3a
input int InpE3b=21;  // E3b
input int InpE3c=55;  // E3c
input int            InpEMAFLen=200; // EMA filter period

input group "======== B-XTRENDER / BBPT / DPO / BB OSC ========"
input int            InpBXs1=5;  // BXs1
input int InpBXs2=20;  // BXs2
input int InpBXs3=15;  // BXs3
input int InpBXl1=5;  // BXl1
input int InpBXl2=10;  // BXl2
input ENUM_BX_TYPE   InpBXType=BX_SHORTLONG;  // BXType
input ENUM_BBPT_TYPE InpBBPTType=BBPT_FOLLOW;  // BBPTType
input int            InpDPOLen=10;  // DPOLen
input int            InpBBOLen=20;  // BBOLen
input double InpBBOMult=2.0;  // BBOMult
input int InpBBOTrig=4;  // BBOTrig
input ENUM_BBOSC_TYPE InpBBOType=BBO_ENTER;  // BBOType

input group "======== CHANDELIER / DMI / PSAR / MACD / SSL ========"
input int           InpCELen=22;  // CELen
input double InpCEMult=3.0;  // CEMult
input bool InpCEClose=true;  // CEClose
input int           InpADXLen=5;  // ADXLen
input int InpADXKey=20;  // ADXKey
input int InpDILen=10;  // DILen
input ENUM_ADX_TYPE InpADXType=ADX_DI;  // ADXType
input double        InpSARStart=0.02;  // SARStart
input double InpSARInc=0.02;  // SARInc
input double InpSARMax=0.2;  // SARMax
input int           InpMACDFast=12;  // MACDFast
input int InpMACDSlow=26;  // MACDSlow
input int InpMACDSig=9;  // MACDSig
input ENUM_MACD_TYPE InpMACDType=MACD_CROSS;  // MACDType
input int           InpSSLLen=10;  // SSLLen

input group "======== WAE / CMF / VORTEX / STC / AO / VO / WOLF ========"
input int          InpWAESens=150;  // WAESens
input int InpWAEFast=20;  // WAEFast
input int InpWAESlow=40;  // WAESlow
input int InpWAEBB=20;  // WAEBB
input double InpWAEMult=2.0;  // WAEMult
input int          InpCMFLen=20;  // CMFLen
input int          InpVILen=14;  // VILen
input double InpVIUp=1.1;  // VIUp
input double InpVILo=0.9;  // VILo
input ENUM_VI_TYPE InpVIType=VI_SIMPLE;  // VIType
input int          InpSTCFast=23;  // STCFast
input int InpSTCSlow=50;  // STCSlow
input int InpSTCCycle=10;  // STCCycle
input int InpSTCD1=3;  // STCD1
input int InpSTCD2=3;  // STCD2
input int InpSTCUp=75;  // STCUp
input int InpSTCLo=25;  // STCLo
input ENUM_AO_TYPE InpAOType=AO_ZERO;  // AOType
input int          InpVOLen=100;  // VOLen
input int          InpWolfFast=3;  // Wolf Fast
input int InpWolfSlow=8;  // Wolf Slow

input group "======== QQE MOD / HULL ========"
input int            InpQQERsi=6;  // QQERsi
input int InpQQESF=5;  // QQESF
input double InpQQEF1=3.0;  // QQEF1
input double InpQQEF2=1.61;  // QQEF2
input int InpQQEThr=3;  // QQEThr
input int            InpQQEBBLen=50;  // QQEBBLen
input double InpQQEBBMult=0.35;  // QQEBBMult
input ENUM_QQE_TYPE InpQQEType=QQE_LINE;  // QQEType
input ENUM_HULL_MODE InpHullMode=HULL_HMA;  // Hull Mode
input int InpHullLen=55;  // Hull Len

input group "======== NEW: UT BOT / AROON / W%R / MFI / SQUEEZE / LINREG / KAMA / FISHER ========"
input double InpUTKey=1.0;  // UTKey
input int InpUTAtr=10;  // UTAtr
input int    InpAroonLen=14;  // Aroon Len
input int    InpWPRLen=14;  // WPRLen
input int    InpMFILen=14;  // MFILen
input int    InpSQZLen=20;  // SQZLen
input double InpSQZBB=2.0;  // SQZBB
input double InpSQZKC=1.5;  // SQZKC
input int    InpLRLen=20;  // LRLen
input int    InpKAMALen=10;  // KAMALen
input int InpKAMAFast=2;  // KAMAFast
input int InpKAMASlow=30;  // KAMASlow
input int    InpFisherLen=9;  // Fisher Len

input group "======== McGINLEY / CHOP / DAMIANI / VOLUME ========"
input int           InpMDLen=14;  // MDLen
input int           InpChopLen=14;  // Chop Len
input double InpChopLim=61.8;  // Chop Lim
input int           InpDVVisAtr=13;  // DVVis Atr
input int InpDVVisStd=20;  // DVVis Std
input int InpDVSedAtr=40;  // DVSed Atr
input int InpDVSedStd=100;  // DVSed Std
input double InpDVThr=1.4;  // DVThr
input bool InpDVLag=true;  // DVLag
input ENUM_DV_TYPE  InpDVType=DV_SIMPLE;  // DVType
input ENUM_VOL_TYPE InpVolType=VOL_ABOVE;  // Vol Type
input int InpVolMA=20;  // Vol MA

input group "======== SUPPLY / DEMAND ========"
input int    InpSDSwing=10;    // Swing high/low length
input int    InpSDHistory=20;  // Zones to keep
input double InpSDWidth=2.5;   // Zone width (ATR x 0.1)
input color  InpSupplyClr=C'62,64,72';  // Supply colour
input color  InpDemandClr=C'0,104,104'; // Demand colour
input bool   InpSDShowBOS=true; // Show broken zones (BOS)

input group "======== FAIR VALUE GAP ========"
input int    InpFVGDays=7;     // Days lookback
input bool   InpFVGCE=false;   // Remove on CE (50%) instead of full fill
input color  InpFVGUpClr=C'16,40,70';   // Bullish FVG
input color  InpFVGDnClr=C'70,44,14';   // Bearish FVG

input group "======== PIVOTS / FIBONACCI / FRACTALS ========"
input ENUM_PIV_TYPE InpPivType=PV_TRAD;  // Piv Type
input ENUM_PIV_TF InpPivTF=PVT_AUTO;  // Piv TF
input int InpPivBack=1;  // Piv Back
input color         InpPivClr=C'251,140,0';  // Piv Clr
input int           InpFibDepth=10;  // Fib Depth
input double InpFibDevAtr=3.0;  // Fib Dev Atr
input string        InpFibLevels="0,0.236,0.382,0.5,0.618,0.786,1"; // Fibonacci levels
input int           InpFractalN=2;  // Fractal N

input group "======== PVSRA / LIQUIDITY ZONES ========"
input color InpPV200Bull=clrLime;  // PV200 Bull
input color InpPV200Bear=clrRed;  // PV200 Bear
input color InpPV150Bull=clrBlue;  // PV150 Bull
input color InpPV150Bear=clrMagenta;  // PV150 Bear
input color InpPVNormBull=C'200,200,200';  // PVNorm Bull
input color InpPVNormBear=C'77,77,77';  // PVNorm Bear
input int   InpLZMax=100; // Max liquidity zones

input group "======== MARKET SESSIONS (UTC, DST aware) ========"
input int   InpGMTOffset=99;   // Broker GMT offset in hours (99 = auto)
input int   InpSessDays=5;     // Days to draw
input bool  InpSessLondon=true;  // Sess London
input bool InpSessNY=true;  // Sess NY
input bool InpSessTokyo=true;  // Sess Tokyo
input bool  InpSessHK=false;  // Sess HK
input bool InpSessSydney=false;  // Sess Sydney
input bool InpSessEUB=false;  // Sess EUB
input bool InpSessUSB=false;  // Sess USB

//+------------------------------------------------------------------+
//| Buffers                                                          |
//+------------------------------------------------------------------+
double bMA1[],bMA2[],bMA3[],bMA4[],bMA5[],bRF[],bRFc[],bSTu[],bSTd[],bHT[],bHTc[],bSAR[],bVW[];
double bBBu[],bBBm[],bBBl[],bTK[],bKJ[],bSA[],bSB[],bRDt[],bRDb[],bCO[],bCH[],bCL[],bCC[],bCc[];
double bFU[],bFD[],bLong[],bShort[],bSig[];

//+------------------------------------------------------------------+
//| Working data                                                     |
//+------------------------------------------------------------------+
#define PFX "CFP_"
#define WARMUP 700
struct SigArr { char L[]; char S[]; };
SigArr   g_sig[CF_COUNT];
bool     g_done[CF_COUNT];
bool     g_use[CF_COUNT];
int      g_lead=0;
int      g_conf[]; int g_nconf=0;

int      N=0, g_base=0, g_drawFrom=0;
double   g_o[],g_h[],g_l[],g_c[],g_v[],g_hl2[],g_hlc3[],g_tr[],g_atr14[];
datetime g_t[];
int      g_dir[];         // +1 long signal, -1 short signal
int      g_expired[];     // +1 expired long setup, -1 expired short setup

// overlay results
double g_rf[],g_rfc[],g_stu[],g_std[],g_ht[],g_htc[],g_sar[],g_vwap[],g_bbu[],g_bbm[],g_bbl[];
double g_tk[],g_kj[],g_sa[],g_sb[],g_rdt[],g_rdb[];
int    g_va[];
struct RDBox { int l; int r; double top; double bot; int os; };
RDBox  g_rdBoxes[]; int g_nRD=0;

int      g_lastRates=0;
uint     g_lastMs=0;
datetime g_lastAlert=0;
long     g_chartBg=0, g_chartFg=0, g_chartGrid=0, g_chartUp=0, g_chartDn=0, g_chartBull=0, g_chartBear=0, g_chartLine=0, g_foreground=0;
bool     g_themeSaved=false;

//+------------------------------------------------------------------+
string IndName(const int id)
  {
   switch(id)
     {
      case CF_RANGE_FILTER: return("Range Filter");
      case CF_RQK:          return("Rational Quadratic Kernel (RQK)");
      case CF_SUPERTREND:   return("SuperTrend");
      case CF_HALFTREND:    return("Half Trend");
      case CF_ICHIMOKU:     return("Ichimoku Cloud");
      case CF_SUPERICHI:    return("SuperIchi");
      case CF_TSI:          return("True Strength Indicator (TSI)");
      case CF_TDFI:         return("Trend Direction Force Index");
      case CF_TRENDLINE:    return("Trendline Breakout");
      case CF_RANGE_DET:    return("Range Detector");
      case CF_HACOLT:       return("Heiken-Ashi Candle Oscillator");
      case CF_DONCHIAN:     return("Donchian Trend Ribbon");
      case CF_STOCH:        return("Stochastic");
      case CF_RSI:          return("RSI");
      case CF_ROC:          return("Rate of Change (ROC)");
      case CF_VWAP:         return("VWAP");
      case CF_CCI:          return("CCI");
      case CF_EMA2:         return("2 EMA Cross ("+IntegerToString(InpE2Fast)+","+IntegerToString(InpE2Slow)+")");
      case CF_EMA3:         return("3 EMA Cross ("+IntegerToString(InpE3a)+","+IntegerToString(InpE3b)+","+IntegerToString(InpE3c)+")");
      case CF_BXT:          return("B-Xtrender");
      case CF_BBPT:         return("Bull Bear Power Trend");
      case CF_DPO:          return("Detrended Price Oscillator");
      case CF_BBOSC:        return("BB Oscillator");
      case CF_CHANDELIER:   return("Chandelier Exit");
      case CF_DMI:          return("DMI (ADX)");
      case CF_PSAR:         return("Parabolic SAR");
      case CF_MACD:         return("MACD");
      case CF_SSL:          return("SSL Channel");
      case CF_WAE:          return("Waddah Attar Explosion");
      case CF_CMF:          return("Chaikin Money Flow");
      case CF_VORTEX:       return("Vortex Index");
      case CF_STC:          return("Schaff Trend Cycle (STC)");
      case CF_AO:           return("Awesome Oscillator");
      case CF_VOLOSC:       return("Volatility Oscillator");
      case CF_WOLF:         return("Wolfpack ID");
      case CF_QQE:          return("QQE Mod");
      case CF_HULL:         return("Hull Suite");
      case CF_UTBOT:        return("UT Bot (ATR Trail)");
      case CF_AROON:        return("Aroon");
      case CF_WPR:          return("Williams %R");
      case CF_MFI:          return("Money Flow Index (MFI)");
      case CF_SQUEEZE:      return("Squeeze Momentum");
      case CF_LINREG:       return("Linear Regression Slope");
      case CF_KAMA:         return("Kaufman Adaptive MA");
      case CF_FISHER:       return("Fisher Transform");
      case CF_EMA_FILTER:   return("EMA Filter ("+IntegerToString(InpEMAFLen)+")");
      case CF_RSI_MADIR:    return("RSI MA Direction");
      case CF_RSI_LIMIT:    return("RSI Limit");
      case CF_RSI_MALIMIT:  return("RSI MA Limit");
      case CF_MCGINLEY:     return("McGinley Dynamic");
      case CF_CHOP:         return("Choppiness Index");
      case CF_DAMIANI:      return("Damiani Volatmeter");
      case CF_VOLUME:       return("Volume");
     }
   return("?");
  }

//+------------------------------------------------------------------+
//| Math helpers (chronological arrays, length N)                    |
//+------------------------------------------------------------------+
void Rs(double &a[]) { ArrayResize(a,N); ArrayInitialize(a,0.0); }

void Ema(const double &s[],const int len,double &o[])
  {
   ArrayResize(o,N); if(N==0) return;
   double a=2.0/(MathMax(len,1)+1.0); o[0]=s[0];
   for(int i=1;i<N;i++) o[i]=a*s[i]+(1.0-a)*o[i-1];
  }
void Rma(const double &s[],const int len,double &o[])
  {
   ArrayResize(o,N); if(N==0) return;
   double a=1.0/MathMax(len,1); o[0]=s[0];
   for(int i=1;i<N;i++) o[i]=a*s[i]+(1.0-a)*o[i-1];
  }
void Sma(const double &s[],const int len,double &o[])
  {
   ArrayResize(o,N); double sum=0; int L=MathMax(len,1);
   for(int i=0;i<N;i++) { sum+=s[i]; if(i>=L) sum-=s[i-L]; o[i]=sum/MathMin(i+1,L); }
  }
void SumA(const double &s[],const int len,double &o[])
  {
   ArrayResize(o,N); double sum=0; int L=MathMax(len,1);
   for(int i=0;i<N;i++) { sum+=s[i]; if(i>=L) sum-=s[i-L]; o[i]=sum; }
  }
void Wma(const double &s[],const int len,double &o[])
  {
   ArrayResize(o,N); int L=MathMax(len,1);
   for(int i=0;i<N;i++)
     {
      double num=0,den=0;
      for(int k=0;k<L && i-k>=0;k++) { double w=L-k; num+=s[i-k]*w; den+=w; }
      o[i]=(den>0?num/den:s[i]);
     }
  }
void Vwma(const double &s[],const int len,double &o[])
  {
   double sv[],a[],b[]; Rs(sv);
   for(int i=0;i<N;i++) sv[i]=s[i]*g_v[i];
   SumA(sv,len,a); SumA(g_v,len,b); ArrayResize(o,N);
   for(int i=0;i<N;i++) o[i]=(b[i]>0?a[i]/b[i]:s[i]);
  }
void Hma(const double &s[],const int len,double &o[])
  {
   double a[],b[],d[]; int L=MathMax(len,2);
   Wma(s,L/2,a); Wma(s,L,b); Rs(d);
   for(int i=0;i<N;i++) d[i]=2*a[i]-b[i];
   Wma(d,(int)MathRound(MathSqrt(L)),o);
  }
void Ehma(const double &s[],const int len,double &o[])
  {
   double a[],b[],d[]; int L=MathMax(len,2);
   Ema(s,L/2,a); Ema(s,L,b); Rs(d);
   for(int i=0;i<N;i++) d[i]=2*a[i]-b[i];
   Ema(d,(int)MathRound(MathSqrt(L)),o);
  }
void Thma(const double &s[],const int len,double &o[])
  {
   double a[],b[],c[],d[]; int L=MathMax(len,3);
   Wma(s,L/3,a); Wma(s,L/2,b); Wma(s,L,c); Rs(d);
   for(int i=0;i<N;i++) d[i]=a[i]*3-b[i]-c[i];
   Wma(d,L,o);
  }
void Tema(const double &s[],const int len,double &o[])
  {
   double e1[],e2[],e3[]; Ema(s,len,e1); Ema(e1,len,e2); Ema(e2,len,e3); ArrayResize(o,N);
   for(int i=0;i<N;i++) o[i]=3*e1[i]-3*e2[i]+e3[i];
  }
void MaT(const double &s[],const int len,const int type,double &o[])
  {
   switch(type)
     {
      case MA_SMA: Sma(s,len,o); break;
      case MA_EMA: Ema(s,len,o); break;
      case MA_RMA: Rma(s,len,o); break;
      case MA_WMA: Wma(s,len,o); break;
      case MA_HMA: Hma(s,len,o); break;
      default:     Vwma(s,len,o); break;
     }
  }
void Stdev(const double &s[],const int len,double &o[])
  {
   ArrayResize(o,N); double sum=0,sq=0; int L=MathMax(len,1);
   for(int i=0;i<N;i++)
     {
      sum+=s[i]; sq+=s[i]*s[i];
      if(i>=L) { sum-=s[i-L]; sq-=s[i-L]*s[i-L]; }
      int n=MathMin(i+1,L); double m=sum/n; double v=sq/n-m*m;
      o[i]=(v>0?MathSqrt(v):0);
     }
  }
void Highest(const double &s[],const int len,double &o[])
  {
   ArrayResize(o,N); int L=MathMax(len,1);
   for(int i=0;i<N;i++) { double m=s[i]; for(int k=1;k<L && i-k>=0;k++) if(s[i-k]>m) m=s[i-k]; o[i]=m; }
  }
void Lowest(const double &s[],const int len,double &o[])
  {
   ArrayResize(o,N); int L=MathMax(len,1);
   for(int i=0;i<N;i++) { double m=s[i]; for(int k=1;k<L && i-k>=0;k++) if(s[i-k]<m) m=s[i-k]; o[i]=m; }
  }
void Atr(const int len,double &o[]) { Rma(g_tr,len,o); }
void RsiA(const double &s[],const int len,double &o[])
  {
   double up[],dn[],ru[],rd[]; Rs(up); Rs(dn);
   for(int i=1;i<N;i++) { double ch=s[i]-s[i-1]; up[i]=MathMax(ch,0); dn[i]=-MathMin(ch,0); }
   Rma(up,len,ru); Rma(dn,len,rd); ArrayResize(o,N);
   for(int i=0;i<N;i++) o[i]=(rd[i]==0?100.0:(ru[i]==0?0.0:100.0-100.0/(1.0+ru[i]/rd[i])));
  }
void StochS(const double &s[],const double &hi[],const double &lo[],const int len,double &o[])
  {
   double hh[],ll[]; Highest(hi,len,hh); Lowest(lo,len,ll); ArrayResize(o,N);
   for(int i=0;i<N;i++) { double r=hh[i]-ll[i]; o[i]=(r>0?100.0*(s[i]-ll[i])/r:(i>0?o[i-1]:50.0)); }
  }
double LinRegAt(const double &s[],const int i,const int len)
  {
   int L=MathMin(len,i+1); if(L<2) return(s[i]);
   double sx=0,sy=0,sxy=0,sxx=0;
   for(int k=0;k<L;k++) { double x=k; double y=s[i-L+1+k]; sx+=x; sy+=y; sxy+=x*y; sxx+=x*x; }
   double den=L*sxx-sx*sx; if(den==0) return(s[i]);
   double b=(L*sxy-sx*sy)/den; double a=(sy-b*sx)/L;
   return(a+b*(L-1));
  }
double LinSlopeAt(const double &s[],const int i,const int len)
  {
   int L=MathMin(len,i+1); if(L<2) return(0);
   double sx=0,sy=0,sxy=0,sxx=0;
   for(int k=0;k<L;k++) { double x=k; double y=s[i-L+1+k]; sx+=x; sy+=y; sxy+=x*y; sxx+=x*x; }
   double den=L*sxx-sx*sx; return(den==0?0:(L*sxy-sx*sy)/den);
  }
bool CrossOver(const double &a[],const double &b[],const int i)  { return(i>0 && a[i]>b[i] && a[i-1]<=b[i-1]); }
bool CrossUnder(const double &a[],const double &b[],const int i) { return(i>0 && a[i]<b[i] && a[i-1]>=b[i-1]); }
bool PivotHigh(const double &a[],const int p,const int left,const int right)
  {
   if(p-left<0 || p+right>=N) return(false);
   double v=a[p];
   for(int k=1;k<=left;k++)  if(a[p-k]>=v) return(false);
   for(int k=1;k<=right;k++) if(a[p+k]>v)  return(false);
   return(true);
  }
bool PivotLow(const double &a[],const int p,const int left,const int right)
  {
   if(p-left<0 || p+right>=N) return(false);
   double v=a[p];
   for(int k=1;k<=left;k++)  if(a[p-k]<=v) return(false);
   for(int k=1;k<=right;k++) if(a[p+k]<v)  return(false);
   return(true);
  }
void Prep(const int id)
  {
   ArrayResize(g_sig[id].L,N); ArrayResize(g_sig[id].S,N);
   ArrayInitialize(g_sig[id].L,(char)0); ArrayInitialize(g_sig[id].S,(char)0);
   g_done[id]=true;
  }
void SS(const int id,const int i,const bool l,const bool s) { g_sig[id].L[i]=(char)(l?1:0); g_sig[id].S[i]=(char)(s?1:0); }

//+------------------------------------------------------------------+
//| Indicator calculations                                           |
//+------------------------------------------------------------------+
void CalcRangeFilter()
  {
   int id=CF_RANGE_FILTER; Prep(id); Rs(g_rf); Rs(g_rfc);
   if(InpRFType==RF_DEFAULT)
     {
      double ad[],e1[],sm[]; Rs(ad);
      for(int i=1;i<N;i++) ad[i]=MathAbs(g_c[i]-g_c[i-1]);
      Ema(ad,InpRFPer,e1); Ema(e1,InpRFPer*2-1,sm);
      int up=0,dn=0;
      for(int i=0;i<N;i++)
        {
         double r=sm[i]*InpRFMult, x=g_c[i], p=(i>0?g_rf[i-1]:x);
         if(x>p) g_rf[i]=(x-r<p?p:x-r); else g_rf[i]=(x+r>p?p:x+r);
         if(i>0) { if(g_rf[i]>g_rf[i-1]) { up++; dn=0; } else if(g_rf[i]<g_rf[i-1]) { dn++; up=0; } }
         g_rfc[i]=(up>0?0:(dn>0?1:2));
         SS(id,i,x>g_rf[i] && up>0, x<g_rf[i] && dn>0);
        }
     }
   else
     {
      double ad[],ac[],sm[]; Rs(ad);
      for(int i=1;i<N;i++) ad[i]=MathAbs(g_c[i]-g_c[i-1]);
      Ema(ad,InpRFDWPer,ac); Ema(ac,InpRFDWSm,sm);
      int dir=0;
      for(int i=0;i<N;i++)
        {
         double r=sm[i]*InpRFDWQty, p=(i>0?g_rf[i-1]:g_c[i]);
         g_rf[i]=p;
         if(g_c[i]-r>p) g_rf[i]=g_c[i]-r;
         if(g_c[i]+r<p) g_rf[i]=g_c[i]+r;
         if(i>0) { if(g_rf[i]>g_rf[i-1]) dir=1; else if(g_rf[i]<g_rf[i-1]) dir=-1; }
         g_rfc[i]=(dir==1?0:(dir==-1?1:2));
         SS(id,i,dir==1,dir==-1);
        }
     }
  }

void CalcRQK()
  {
   int id=CF_RQK; Prep(id); double y[]; Rs(y);
   double h=InpRQKLook, r=InpRQKWeight; int span=1+InpRQKStart;
   double w[]; ArrayResize(w,span+1);
   for(int j=0;j<=span;j++) w[j]=MathPow(1.0+(j*j)/(h*h*2.0*r),-r);
   for(int i=0;i<N;i++)
     {
      double cw=0,cu=0;
      for(int j=0;j<=span && i-j>=0;j++) { cw+=g_c[i-j]*w[j]; cu+=w[j]; }
      y[i]=(cu>0?cw/cu:g_c[i]);
      if(i>0) SS(id,i,y[i-1]<y[i],y[i-1]>y[i]);
     }
  }

void CalcSupertrend()
  {
   int id=CF_SUPERTREND; Prep(id); Rs(g_stu); Rs(g_std);
   double atr[]; if(InpSTWilder) Atr(InpSTPer,atr); else Sma(g_tr,InpSTPer,atr);
   double up=0,dn=0,pu=0,pd=0; int tr=1;
   for(int i=0;i<N;i++)
     {
      up=g_hl2[i]-InpSTMult*atr[i]; dn=g_hl2[i]+InpSTMult*atr[i];
      double up1=(i>0?pu:up), dn1=(i>0?pd:dn);
      if(i>0 && g_c[i-1]>up1) up=MathMax(up,up1);
      if(i>0 && g_c[i-1]<dn1) dn=MathMin(dn,dn1);
      if(tr==-1 && g_c[i]>dn1) tr=1; else if(tr==1 && g_c[i]<up1) tr=-1;
      g_stu[i]=(tr==1?up:EMPTY_VALUE); g_std[i]=(tr==-1?dn:EMPTY_VALUE);
      pu=up; pd=dn;
      SS(id,i,tr==1,tr!=1);
     }
  }

void CalcHalfTrend()
  {
   int id=CF_HALFTREND; Prep(id); Rs(g_ht); Rs(g_htc);
   double atr[],hma[],lma[],hp[],lp[]; Atr(100,atr); Sma(g_h,InpHTAmp,hma); Sma(g_l,InpHTAmp,lma);
   Highest(g_h,InpHTAmp,hp); Lowest(g_l,InpHTAmp,lp);
   int trend=0,next=0,prevTrend=0; double maxLow=g_l[0],minHigh=g_h[0],up=0,dn=0,pUp=0,pDn=0;
   for(int i=0;i<N;i++)
     {
      double pl=(i>0?g_l[i-1]:g_l[i]), ph=(i>0?g_h[i-1]:g_h[i]);
      if(next==1)
        {
         maxLow=MathMax(lp[i],maxLow);
         if(hma[i]<maxLow && g_c[i]<pl) { trend=1; next=0; minHigh=hp[i]; }
        }
      else
        {
         minHigh=MathMin(hp[i],minHigh);
         if(lma[i]>minHigh && g_c[i]>ph) { trend=0; next=1; maxLow=lp[i]; }
        }
      if(trend==0) { if(i>0 && prevTrend!=0) up=pDn; else up=(pUp==0?maxLow:MathMax(maxLow,pUp)); }
      else         { if(i>0 && prevTrend!=1) dn=pUp; else dn=(pDn==0?minHigh:MathMin(minHigh,pDn)); }
      g_ht[i]=(trend==0?up:dn); g_htc[i]=(trend==0?0:1);
      pUp=up; pDn=dn; prevTrend=trend;
      SS(id,i,trend==0,trend!=0);
     }
  }

void Donch(const int len,double &o[])
  {
   double hh[],ll[]; Highest(g_h,len,hh); Lowest(g_l,len,ll); ArrayResize(o,N);
   for(int i=0;i<N;i++) o[i]=(hh[i]+ll[i])/2.0;
  }
void CalcIchimoku()
  {
   int id=CF_ICHIMOKU; Prep(id);
   Donch(InpIchiConv,g_tk); Donch(InpIchiBase,g_kj); Donch(InpIchiSpanB,g_sb); Rs(g_sa);
   for(int i=0;i<N;i++) g_sa[i]=(g_tk[i]+g_kj[i])/2.0;
   int d=InpIchiDisp-1;
   for(int i=50;i<N;i++)
     {
      if(i-d<0) continue;
      bool l=g_tk[i]>g_kj[i] && g_sa[i]>g_sb[i] && g_c[i]>g_sa[i-d] && g_c[i]>g_sb[i-d] && g_c[i]>g_sa[i-50] && g_c[i]>g_sb[i-50];
      bool s=g_tk[i]<g_kj[i] && g_sa[i]<g_sb[i] && g_c[i]<g_sa[i-d] && g_c[i]<g_sb[i-d] && g_c[i]<g_sb[i-50] && g_c[i]<g_sa[i-50];
      SS(id,i,l,s);
     }
  }
void SIAvg(const int len,const double mult,double &o[])
  {
   double atr[]; Atr(len,atr); ArrayResize(o,N);
   double upper=0,lower=0,mx=0,mn=0,pspt=0; int os=0;
   for(int i=0;i<N;i++)
     {
      double a=atr[i]*mult, up=g_hl2[i]+a, dn=g_hl2[i]-a;
      double nu=(i>0 && g_c[i-1]<upper)?MathMin(up,upper):up;
      double nl=(i>0 && g_c[i-1]>lower)?MathMax(dn,lower):dn;
      upper=nu; lower=nl;
      os=(g_c[i]>upper?1:(g_c[i]<lower?0:os));
      double spt=(os==1?lower:upper);
      bool cr=(i>0 && ((g_c[i]>spt && g_c[i-1]<=pspt) || (g_c[i]<spt && g_c[i-1]>=pspt)));
      if(i==0) { mx=g_c[i]; mn=g_c[i]; }
      double nmx=cr?MathMax(g_c[i],mx):(os==1?MathMax(g_c[i],mx):spt);
      double nmn=cr?MathMin(g_c[i],mn):(os==0?MathMin(g_c[i],mn):spt);
      mx=nmx; mn=nmn; pspt=spt;
      o[i]=(mx+mn)/2.0;
     }
  }
void CalcSuperIchi()
  {
   int id=CF_SUPERICHI; Prep(id);
   double tk[],kj[],sb[],sa[]; SIAvg(InpSITenkan,InpSITenkanM,tk); SIAvg(InpSIKijun,InpSIKijunM,kj); SIAvg(InpSISpanB,InpSISpanBM,sb); Rs(sa);
   for(int i=0;i<N;i++) sa[i]=(tk[i]+kj[i])/2.0;
   int d=InpIchiDisp-1;
   for(int i=50;i<N;i++)
     {
      if(i-d<0) continue;
      bool l=tk[i]>kj[i] && sa[i]>sb[i] && g_c[i]>sa[i-d] && g_c[i]>sb[i-d] && g_c[i]>sa[i-50] && g_c[i]>sb[i-50];
      bool s=tk[i]<kj[i] && sa[i]<sb[i] && g_c[i]<sa[i-d] && g_c[i]<sb[i-d] && g_c[i]<sb[i-50] && g_c[i]<sa[i-50];
      SS(id,i,l,s);
     }
  }
void CalcTSI()
  {
   int id=CF_TSI; Prep(id);
   double pc[],apc[],a1[],a2[],b1[],b2[],tsi[],sig[]; Rs(pc); Rs(apc);
   for(int i=1;i<N;i++) { pc[i]=g_c[i]-g_c[i-1]; apc[i]=MathAbs(pc[i]); }
   Ema(pc,InpTSILong,a1); Ema(a1,InpTSIShort,a2); Ema(apc,InpTSILong,b1); Ema(b1,InpTSIShort,b2); Rs(tsi);
   for(int i=0;i<N;i++) tsi[i]=(b2[i]!=0?100.0*a2[i]/b2[i]:0);
   Ema(tsi,InpTSISig,sig);
   for(int i=1;i<N;i++)
     {
      if(InpTSIType==TSI_SIGNAL) SS(id,i,tsi[i]>sig[i],tsi[i]<sig[i]);
      else SS(id,i,tsi[i]>sig[i] && tsi[i]>0,tsi[i]<sig[i] && tsi[i]<0);
     }
  }
void CalcTDFI()
  {
   int id=CF_TDFI; Prep(id);
   double p[],mma[],smma[],tdf[],atdf[],hh[]; Rs(p);
   for(int i=0;i<N;i++) p[i]=g_c[i]*1000.0;
   Ema(p,InpTDFIMma,mma); Ema(mma,InpTDFISmma,smma); Rs(tdf); Rs(atdf);
   for(int i=1;i<N;i++)
     {
      double im=mma[i]-mma[i-1], is=smma[i]-smma[i-1], dv=MathAbs(mma[i]-smma[i]), av=(im+is)/2.0;
      tdf[i]=dv*MathPow(av,InpTDFIN); atdf[i]=MathAbs(tdf[i]);
     }
   Highest(atdf,InpTDFILook*InpTDFIN,hh);
   for(int i=1;i<N;i++) { double s=(hh[i]>0?tdf[i]/hh[i]:0); SS(id,i,s>InpTDFIHigh,s<InpTDFILow); }
  }
void CalcTrendline()
  {
   int id=CF_TRENDLINE; Prep(id);
   double atr[]; Atr(InpTLLen,atr);
   int L=InpTLLen; double upper=0,lower=0,sph=0,spl=0; int upos[],dnos[]; ArrayResize(upos,N); ArrayResize(dnos,N);
   int uo=0,dno=0;
   for(int i=0;i<N;i++)
     {
      double slope=atr[i]/L*InpTLSlope;
      int p=i-L; bool ph=(p>=0 && PivotHigh(g_h,p,L,L)); bool pl=(p>=0 && PivotLow(g_l,p,L,L));
      if(ph) sph=slope; if(pl) spl=slope;
      upper=ph?g_h[p]:upper-sph; lower=pl?g_l[p]:lower+spl;
      uo=ph?0:(g_c[i]>upper-sph*L?1:uo);
      dno=pl?0:(g_c[i]<lower+spl*L?1:dno);
      upos[i]=uo; dnos[i]=dno;
      int e=MathMax(InpExpiry,1);
      if(i-e>=0) SS(id,i,upos[i]>upos[i-e],dnos[i]>dnos[i-e]);
     }
  }
void CalcRangeDet()
  {
   int id=CF_RANGE_DET; Prep(id); Rs(g_rdt); Rs(g_rdb); g_nRD=0; ArrayResize(g_rdBoxes,0);
   double atr[],ma[]; Atr(InpRDAtr,atr); Sma(g_c,InpRDLen,ma);
   int prevCount=-1; double rmax=EMPTY_VALUE,rmin=EMPTY_VALUE;
   int cur=-1;
   for(int i=0;i<N;i++)
     {
      double a=atr[i]*InpRDMult; int cnt=0;
      for(int k=0;k<InpRDLen;k++) { if(i-k<0) { cnt++; continue; } if(MathAbs(g_c[i-k]-ma[i])>a) cnt++; }
      if(cnt==0 && prevCount!=0)
        {
         if(cur>=0 && i-InpRDLen<=g_rdBoxes[cur].r)
           {
            rmax=MathMax(ma[i]+a,g_rdBoxes[cur].top); rmin=MathMin(ma[i]-a,g_rdBoxes[cur].bot);
            g_rdBoxes[cur].top=rmax; g_rdBoxes[cur].bot=rmin; g_rdBoxes[cur].r=i; g_rdBoxes[cur].os=0;
           }
         else
           {
            rmax=ma[i]+a; rmin=ma[i]-a;
            ArrayResize(g_rdBoxes,g_nRD+1); cur=g_nRD; g_nRD++;
            g_rdBoxes[cur].l=MathMax(0,i-InpRDLen); g_rdBoxes[cur].r=i; g_rdBoxes[cur].top=rmax; g_rdBoxes[cur].bot=rmin; g_rdBoxes[cur].os=0;
           }
        }
      else if(cnt==0 && cur>=0) g_rdBoxes[cur].r=i;
      if(cur>=0) { if(g_c[i]>g_rdBoxes[cur].top) g_rdBoxes[cur].os=1; else if(g_c[i]<g_rdBoxes[cur].bot) g_rdBoxes[cur].os=-1; }
      prevCount=cnt;
      g_rdt[i]=rmax; g_rdb[i]=rmin;
      if(rmax!=EMPTY_VALUE) SS(id,i,g_c[i]>rmax,g_c[i]<rmin);
     }
  }
void CalcHACOLT()
  {
   int id=CF_HACOLT; Prep(id);
   double hao[],hac[],th[],tl[],tth[],ttl[],hs[],ls[],ema[];
   Rs(hao); Rs(hac);
   for(int i=0;i<N;i++)
     {
      hao[i]=((i>0?hao[i-1]:g_hl2[i])+g_hl2[i])/2.0;
      hac[i]=(hao[i]+MathMax(g_h[i],hao[i])+MathMin(g_l[i],hao[i])+g_hl2[i])/4.0;
     }
   Tema(hac,InpHATema,th); Tema(g_hl2,InpHATema,tl); Tema(th,InpHATema,tth); Tema(tl,InpHATema,ttl); Rs(hs); Rs(ls);
   for(int i=0;i<N;i++) { hs[i]=2*th[i]-tth[i]; ls[i]=2*tl[i]-ttl[i]; }
   Ema(g_c,InpHAEma,ema);
   bool kn1p=false,ka1p=false,kn2p=false,ka2p=false,utrp=false,dtrp=false,upwo=false,neu=false;
   for(int i=1;i<N;i++)
     {
      bool sc=MathAbs(g_c[i]-g_o[i])<((g_h[i]-g_l[i])*InpHACandle);
      bool kn1=(hac[i]>=hao[i] && hac[i-1]>=hao[i-1]) || g_c[i]>=hac[i] || g_h[i]>g_h[i-1] || g_l[i]>g_l[i-1] || ls[i]>=hs[i];
      bool ka1=kn1 || (kn1p && g_c[i]>=g_o[i]) || g_c[i]>=g_c[i-1];
      bool k13=sc && g_h[i]>=g_l[i-1];
      bool utr=ka1 || (ka1p && k13);
      bool kn2=(hac[i]<hao[i] && hac[i-1]<hao[i-1]) || ls[i]<hs[i];
      bool k23=sc && g_l[i]<=g_h[i-1];
      bool ka2=kn2 || (kn2p && g_c[i]<g_o[i]) || g_c[i]<g_c[i-1];
      bool dtr=ka2 || (ka2p && k23);
      bool upw=dtr && dtrp && utr;
      bool dnw=utr && utrp && dtr;
      upwo=(upw!=dnw)?upw:upwo;
      bool buy=upw || (!dnw && upwo);
      bool lts=g_c[i]<ema[i];
      neu=buy || (lts?false:neu);
      int v=buy?1:(neu?0:-1);
      SS(id,i,v>0,v<0);
      kn1p=kn1; ka1p=ka1; kn2p=kn2; ka2p=ka2; utrp=utr; dtrp=dtr;
     }
  }
void CalcDonchian()
  {
   int id=CF_DONCHIAN; Prep(id); double hh[],ll[]; Highest(g_h,InpDonLen,hh); Lowest(g_l,InpDonLen,ll);
   int tr=0;
   for(int i=1;i<N;i++) { tr=(g_c[i]>hh[i-1]?1:(g_c[i]<ll[i-1]?-1:tr)); SS(id,i,tr==1,tr==-1); }
  }
void CalcStoch()
  {
   int id=CF_STOCH; Prep(id); double st[],k[],d[]; StochS(g_c,g_h,g_l,InpStoLen,st); Sma(st,InpStoK,k); Sma(k,InpStoD,d);
   for(int i=1;i<N;i++)
     {
      bool l=false,s=false;
      if(InpStoType==STO_CROSS) { l=k[i-1]<d[i-1] && k[i]>d[i]; s=k[i-1]>d[i-1] && k[i]<d[i]; }
      else if(InpStoType==STO_OBOS) { l=k[i-1]<d[i-1] && k[i-1]<InpStoOS && k[i]>d[i] && k[i]>InpStoOS; s=k[i-1]>d[i-1] && k[i-1]>InpStoOB && k[i]<d[i] && k[i]<InpStoOB; }
      else { l=k[i]>d[i]; s=k[i]<d[i]; }
      SS(id,i,l,s);
     }
  }
void CalcRSIFamily()
  {
   Prep(CF_RSI); Prep(CF_RSI_MADIR); Prep(CF_RSI_LIMIT); Prep(CF_RSI_MALIMIT);
   double rsi[],rma[]; RsiA(g_c,InpRSILen,rsi); MaT(rsi,InpRSIMaLen,InpRSIMaType,rma);
   for(int i=1;i<N;i++)
     {
      bool l=false,s=false;
      if(InpRSIType==RSI_MACROSS) { l=rsi[i]>rma[i]; s=rsi[i]<rma[i]; }
      else if(InpRSIType==RSI_EXIT) { l=rsi[i]>InpRSIOS && rsi[i-1]<InpRSIOS; s=rsi[i]<InpRSIOB && rsi[i-1]>InpRSIOB; }
      else { l=rsi[i]>InpRSIMid; s=rsi[i]<InpRSIMid; }
      SS(CF_RSI,i,l,s);
      SS(CF_RSI_MADIR,i,rma[i]>=rma[i-1],rma[i]<=rma[i-1]);
      SS(CF_RSI_LIMIT,i,rsi[i]>=InpRSILimUp,rsi[i]<=InpRSILimDn);
      SS(CF_RSI_MALIMIT,i,rma[i]>=InpRSIMaLimUp,rma[i]<=InpRSIMaLimDn);
     }
  }
void CalcROC()
  {
   int id=CF_ROC; Prep(id);
   for(int i=InpROCLen;i<N;i++) { double r=(g_c[i-InpROCLen]!=0?100.0*(g_c[i]-g_c[i-InpROCLen])/g_c[i-InpROCLen]:0); SS(id,i,r>0,r<0); }
  }
int AnchorKey(const datetime t)
  {
   MqlDateTime d; TimeToStruct(t,d);
   if(InpVWAnchor==VW_SESSION) return(d.year*1000+d.day_of_year);
   if(InpVWAnchor==VW_MONTH)   return(d.year*100+d.mon);
   return((int)((t-259200)/604800)); // weeks starting Monday
  }
void CalcVWAP()
  {
   int id=CF_VWAP; Prep(id); Rs(g_vwap);
   double spv=0,sv=0; int key=-1;
   for(int i=0;i<N;i++)
     {
      int k=AnchorKey(g_t[i]); if(k!=key) { spv=0; sv=0; key=k; }
      spv+=g_hlc3[i]*g_v[i]; sv+=g_v[i];
      g_vwap[i]=(sv>0?spv/sv:g_hlc3[i]);
      SS(id,i,g_c[i]>g_vwap[i],g_c[i]<g_vwap[i]);
     }
  }
void CalcCCI()
  {
   int id=CF_CCI; Prep(id); double ma[]; Sma(g_hlc3,InpCCILen,ma);
   for(int i=InpCCILen;i<N;i++)
     {
      double md=0; for(int k=0;k<InpCCILen;k++) md+=MathAbs(g_hlc3[i-k]-ma[i]); md/=InpCCILen;
      double cci=(md>0?(g_hlc3[i]-ma[i])/(0.015*md):0);
      SS(id,i,cci>InpCCIUp,cci<InpCCIDn);
     }
  }
void CalcEMA2()
  {
   int id=CF_EMA2; Prep(id); double f[],s[]; Ema(g_c,InpE2Fast,f); Ema(g_c,InpE2Slow,s);
   int lb=MathMax(InpE2Look,1);
   for(int i=1;i<N;i++)
     {
      if(InpE2Mode==E2_DEFAULT) { SS(id,i,CrossOver(f,s,i),CrossUnder(f,s,i)); continue; }
      int j=i-lb; if(j<1) continue;
      bool cu=f[j]>s[j] && f[j-1]<=s[j-1], cd=f[j]<s[j] && f[j-1]>=s[j-1];
      bool none=true;
      for(int k=j+1;k<=i;k++) if((f[k]>s[k] && f[k-1]<=s[k-1]) || (f[k]<s[k] && f[k-1]>=s[k-1])) { none=false; break; }
      SS(id,i,cu && none && f[i]>s[i],cd && none && f[i]<s[i]);
     }
  }
void CalcEMA3()
  {
   int id=CF_EMA3; Prep(id); double a[],b[],c[]; Ema(g_c,InpE3a,a); Ema(g_c,InpE3b,b); Ema(g_c,InpE3c,c);
   for(int i=0;i<N;i++) SS(id,i,a[i]>b[i] && a[i]>c[i] && b[i]>c[i],a[i]<b[i] && a[i]<c[i] && b[i]<c[i]);
  }
void T3(const double &s[],const int len,double &o[])
  {
   double e1[],e2[],e3[],e4[],e5[],e6[];
   Ema(s,len,e1); Ema(e1,len,e2); Ema(e2,len,e3); Ema(e3,len,e4); Ema(e4,len,e5); Ema(e5,len,e6);
   double b=0.7, c1=-b*b*b, c2=3*b*b+3*b*b*b, c3=-6*b*b-3*b-3*b*b*b, c4=1+3*b+b*b*b+3*b*b;
   ArrayResize(o,N); for(int i=0;i<N;i++) o[i]=c1*e6[i]+c2*e5[i]+c3*e4[i]+c4*e3[i];
  }
void CalcBXT()
  {
   int id=CF_BXT; Prep(id);
   double e1[],e2[],d[],sx[],msx[],e3[],lx[]; Ema(g_c,InpBXs1,e1); Ema(g_c,InpBXs2,e2); Rs(d);
   for(int i=0;i<N;i++) d[i]=e1[i]-e2[i];
   RsiA(d,InpBXs3,sx); for(int i=0;i<N;i++) sx[i]-=50; T3(sx,5,msx);
   Ema(g_c,InpBXl1,e3); RsiA(e3,InpBXl2,lx); for(int i=0;i<N;i++) lx[i]-=50;
   for(int i=1;i<N;i++)
     {
      if(InpBXType==BX_SHORT) SS(id,i,msx[i]>msx[i-1],msx[i]<msx[i-1]);
      else SS(id,i,msx[i]>msx[i-1] && lx[i]>0 && lx[i]>lx[i-1] && sx[i]>sx[i-1] && sx[i]>0,
                   msx[i]<msx[i-1] && lx[i]<0 && lx[i]<lx[i-1] && sx[i]<sx[i-1] && sx[i]<0);
     }
  }
void CalcBBPT()
  {
   int id=CF_BBPT; Prep(id); double ll[],hh[],atr[]; Lowest(g_l,50,ll); Highest(g_h,50,hh); Atr(5,atr);
   for(int i=1;i<N;i++)
     {
      if(atr[i]<=0) continue;
      double bull=(g_c[i]-ll[i])/atr[i], bear=(hh[i]-g_c[i])/atr[i], tr=bull-bear;
      double bh=(bull<2?bull-2:0), brh=(-bear>-2?-bear+2:0);
      if(InpBBPTType==BBPT_FOLLOW) SS(id,i,brh>0 && tr>=2,bh<0 && tr<=-2); else SS(id,i,brh>0,bh<0);
     }
  }
void CalcDPO()
  {
   int id=CF_DPO; Prep(id); double ma[]; Sma(g_c,InpDPOLen,ma); int bb=InpDPOLen/2+1;
   for(int i=bb;i<N;i++) { double d=g_c[i]-ma[i-bb]; SS(id,i,d>0,d<0); }
  }
void CalcBBOsc()
  {
   int id=CF_BBOSC; Prep(id);
   double b[],sd[],up[],lp[],bp[],us[],ls[],bs[],d1[],j[],d2[];
   Sma(g_c,InpBBOLen,b); Stdev(g_c,InpBBOLen,sd); Rs(up); Rs(lp); Rs(bp);
   for(int i=0;i<N;i++)
     {
      double u=b[i]+InpBBOMult*sd[i], l=b[i]-InpBBOMult*sd[i];
      up[i]=(u-g_c[i])/(u+g_c[i]/2.0); lp[i]=(l-g_c[i])/(l+g_c[i]/2.0); bp[i]=(b[i]-g_c[i])/(b[i]+g_c[i]/2.0);
     }
   Wma(up,6,us); Wma(lp,6,ls); Wma(bp,6,bs); Sma(bs,2,d1); Rs(j);
   for(int i=0;i<N;i++) j[i]=-(bs[i]+d1[i]);
   Sma(j,InpBBOTrig,d2);
   int cyc=0;
   for(int i=1;i<N;i++)
     {
      if(CrossOver(j,us,i)) cyc=1; else if(CrossUnder(j,ls,i)) cyc=-1;
      if(InpBBOType==BBO_ENTER) SS(id,i,j[i]>d2[i] && j[i]>=ls[i] && cyc==-1,j[i]<d2[i] && j[i]<=us[i] && cyc==1);
      else SS(id,i,j[i]>d2[i] && j[i]>us[i],j[i]<d2[i] && j[i]<ls[i]);
     }
  }
void CalcChandelier()
  {
   int id=CF_CHANDELIER; Prep(id); double atr[],hh[],ll[]; Atr(InpCELen,atr);
   if(InpCEClose) { Highest(g_c,InpCELen,hh); Lowest(g_c,InpCELen,ll); } else { Highest(g_h,InpCELen,hh); Lowest(g_l,InpCELen,ll); }
   double lsP=0,ssP=0; int dir=1;
   for(int i=0;i<N;i++)
     {
      double a=InpCEMult*atr[i], ls=hh[i]-a, ss=ll[i]+a;
      double lsp=(i>0?lsP:ls), ssp=(i>0?ssP:ss);
      if(i>0 && g_c[i-1]>lsp) ls=MathMax(ls,lsp);
      if(i>0 && g_c[i-1]<ssp) ss=MathMin(ss,ssp);
      dir=(g_c[i]>ssp?1:(g_c[i]<lsp?-1:dir));
      lsP=ls; ssP=ss;
      SS(id,i,dir==1,dir==-1);
     }
  }
void CalcDMI()
  {
   int id=CF_DMI; Prep(id);
   double pdm[],mdm[],trr[],rp[],rm[],dx[],adx[]; Rs(pdm); Rs(mdm);
   for(int i=1;i<N;i++)
     {
      double up=g_h[i]-g_h[i-1], dn=g_l[i-1]-g_l[i];
      pdm[i]=(up>dn && up>0?up:0); mdm[i]=(dn>up && dn>0?dn:0);
     }
   Rma(g_tr,InpDILen,trr); Rma(pdm,InpDILen,rp); Rma(mdm,InpDILen,rm); Rs(dx);
   double plus[],minus[]; Rs(plus); Rs(minus);
   for(int i=0;i<N;i++)
     {
      plus[i]=(trr[i]>0?100*rp[i]/trr[i]:0); minus[i]=(trr[i]>0?100*rm[i]/trr[i]:0);
      double s=plus[i]+minus[i]; dx[i]=MathAbs(plus[i]-minus[i])/(s==0?1:s);
     }
   Rma(dx,InpADXLen,adx); for(int i=0;i<N;i++) adx[i]*=100;
   int cyc=0;
   for(int i=1;i<N;i++)
     {
      if(adx[i]>InpADXKey && adx[i-1]<=InpADXKey) cyc=1; else if(adx[i]<InpADXKey && adx[i-1]>=InpADXKey) cyc=-1;
      bool l=false,s=false;
      if(InpADXType==ADX_ONLY) { l=adx[i]>InpADXKey; s=l; }
      else if(InpADXType==ADX_DI) { l=plus[i]>minus[i] && adx[i]>=InpADXKey; s=plus[i]<minus[i] && adx[i]>=InpADXKey; }
      else
        {
         if(cyc==-1) { l=plus[i]>minus[i] && adx[i]>=InpADXKey && plus[i]-minus[i]>1; s=plus[i]<minus[i] && adx[i]>=InpADXKey && minus[i]-plus[i]>1; }
         else if(cyc==1)
           {
            l=plus[i]>minus[i] && adx[i]>=InpADXKey && adx[i]<55 && (adx[i]>adx[i-1] || (plus[i]>plus[i-1] && minus[i]<minus[i-1])) && plus[i]-minus[i]>1;
            s=plus[i]<minus[i] && adx[i]>=InpADXKey && adx[i]<55 && (adx[i]>adx[i-1] || (plus[i]<plus[i-1] && minus[i]>minus[i-1])) && minus[i]-plus[i]>1;
           }
        }
      SS(id,i,l,s);
     }
  }
void CalcPSAR()
  {
   int id=CF_PSAR; Prep(id); Rs(g_sar);
   bool up=true; double sar=g_l[0], ep=g_h[0], af=InpSARStart; g_sar[0]=sar;
   for(int i=1;i<N;i++)
     {
      sar=sar+af*(ep-sar);
      if(up)
        {
         sar=MathMin(sar,g_l[i-1]); if(i>1) sar=MathMin(sar,g_l[i-2]);
         if(g_l[i]<sar) { up=false; sar=ep; ep=g_l[i]; af=InpSARStart; }
         else if(g_h[i]>ep) { ep=g_h[i]; af=MathMin(af+InpSARInc,InpSARMax); }
        }
      else
        {
         sar=MathMax(sar,g_h[i-1]); if(i>1) sar=MathMax(sar,g_h[i-2]);
         if(g_h[i]>sar) { up=true; sar=ep; ep=g_h[i]; af=InpSARStart; }
         else if(g_l[i]<ep) { ep=g_l[i]; af=MathMin(af+InpSARInc,InpSARMax); }
        }
      g_sar[i]=sar; SS(id,i,sar<g_c[i],sar>g_c[i]);
     }
  }
void CalcMACD()
  {
   int id=CF_MACD; Prep(id); double f[],s[],m[],sg[]; Ema(g_c,InpMACDFast,f); Ema(g_c,InpMACDSlow,s); Rs(m);
   for(int i=0;i<N;i++) m[i]=f[i]-s[i];
   Ema(m,InpMACDSig,sg);
   for(int i=0;i<N;i++)
     {
      if(InpMACDType==MACD_CROSS) SS(id,i,m[i]>sg[i],m[i]<sg[i]);
      else SS(id,i,m[i]>sg[i] && m[i]>0,m[i]<sg[i] && m[i]<0);
     }
  }
void CalcSSL()
  {
   int id=CF_SSL; Prep(id); double sh[],sl[]; Sma(g_h,InpSSLLen,sh); Sma(g_l,InpSSLLen,sl); int hlv=0;
   for(int i=0;i<N;i++) { hlv=(g_c[i]>sh[i]?1:(g_c[i]<sl[i]?-1:hlv)); SS(id,i,hlv>0,hlv<0); }
  }
void CalcWAE()
  {
   int id=CF_WAE; Prep(id);
   double dz[],f[],s[],m[],b[],sd[]; Rma(g_tr,100,dz); Ema(g_c,InpWAEFast,f); Ema(g_c,InpWAESlow,s); Rs(m);
   for(int i=0;i<N;i++) m[i]=f[i]-s[i];
   Sma(g_c,InpWAEBB,b); Stdev(g_c,InpWAEBB,sd);
   for(int i=1;i<N;i++)
     {
      double dead=dz[i]*3.7, t1=(m[i]-m[i-1])*InpWAESens, e1=2*InpWAEMult*sd[i];
      double tu=(t1>=0?t1:0), td=(t1<0?-t1:0);
      SS(id,i,tu>0 && tu>e1 && e1>dead && tu>dead,td>0 && td>e1 && e1>dead && td>dead);
     }
  }
void CalcCMF()
  {
   int id=CF_CMF; Prep(id); double ad[],sa[],sv[]; Rs(ad);
   for(int i=0;i<N;i++) { double r=g_h[i]-g_l[i]; ad[i]=(r==0?0:(2*g_c[i]-g_l[i]-g_h[i])/r*g_v[i]); }
   SumA(ad,InpCMFLen,sa); SumA(g_v,InpCMFLen,sv);
   for(int i=0;i<N;i++) { double mf=(sv[i]>0?sa[i]/sv[i]:0); SS(id,i,mf>0,mf<0); }
  }
void CalcVortex()
  {
   int id=CF_VORTEX; Prep(id); double vp[],vm[],sp[],sm[],st[]; Rs(vp); Rs(vm);
   for(int i=1;i<N;i++) { vp[i]=MathAbs(g_h[i]-g_l[i-1]); vm[i]=MathAbs(g_l[i]-g_h[i-1]); }
   SumA(vp,InpVILen,sp); SumA(vm,InpVILen,sm); SumA(g_tr,InpVILen,st);
   double pvip=0,pvim=0;
   for(int i=1;i<N;i++)
     {
      double vip=(st[i]>0?sp[i]/st[i]:0), vim=(st[i]>0?sm[i]/st[i]:0);
      if(InpVIType==VI_SIMPLE) SS(id,i,vip>vim,vip<vim);
      else SS(id,i,vip>vim && vip>InpVIUp && vip>pvip && vim<pvim && pvim<=InpVILo && pvip>=InpVIUp,
                   vip<vim && vim>InpVIUp && vim>pvim && vip<pvip && pvip<=InpVILo && pvim>=InpVIUp);
      pvip=vip; pvim=vim;
     }
  }
void CalcSTC()
  {
   int id=CF_STC; Prep(id); double f[],s[],m[],k[],d[],kd[],stc[]; Ema(g_c,InpSTCFast,f); Ema(g_c,InpSTCSlow,s); Rs(m);
   for(int i=0;i<N;i++) m[i]=f[i]-s[i];
   StochS(m,m,m,InpSTCCycle,k); Ema(k,InpSTCD1,d); StochS(d,d,d,InpSTCCycle,kd); Ema(kd,InpSTCD2,stc);
   for(int i=0;i<N;i++) { double v=MathMax(MathMin(stc[i],100),0); SS(id,i,v>=InpSTCUp,v<=InpSTCLo); }
  }
void CalcAO()
  {
   int id=CF_AO; Prep(id); double a[],b[],ao[],ac[],sac[]; Sma(g_hl2,5,a); Sma(g_hl2,34,b); Rs(ao);
   for(int i=0;i<N;i++) ao[i]=a[i]-b[i];
   Sma(ao,5,sac); Rs(ac); for(int i=0;i<N;i++) ac[i]=ao[i]-sac[i];
   for(int i=1;i<N;i++)
     {
      if(InpAOType==AO_AC_ZERO) SS(id,i,ac[i]>ac[i-1] && ac[i]>0,ac[i]<ac[i-1] && ac[i]<0);
      else if(InpAOType==AO_AC_MOM) SS(id,i,ac[i]>ac[i-1],ac[i]<ac[i-1]);
      else SS(id,i,ao[i]>0,ao[i]<0);
     }
  }
void CalcVolOsc()
  {
   int id=CF_VOLOSC; Prep(id); double sp[],sd[]; Rs(sp);
   for(int i=0;i<N;i++) sp[i]=g_c[i]-g_o[i];
   Stdev(sp,InpVOLen,sd);
   for(int i=0;i<N;i++) SS(id,i,sp[i]>sd[i],sp[i]<-sd[i]);
  }
void CalcWolf()
  {
   int id=CF_WOLF; Prep(id); double a[],b[]; Ema(g_c,InpWolfFast,a); Ema(g_c,InpWolfSlow,b);
   for(int i=0;i<N;i++) SS(id,i,a[i]-b[i]>0,a[i]-b[i]<0);
  }
void QQECore(const double factor,double &rsima[],double &tl[])
  {
   double rsi[],atrr[],ma1[],dar[]; RsiA(g_c,InpQQERsi,rsi); Ema(rsi,InpQQESF,rsima); Rs(atrr);
   for(int i=1;i<N;i++) atrr[i]=MathAbs(rsima[i-1]-rsima[i]);
   int wp=InpQQERsi*2-1; Ema(atrr,wp,ma1); Ema(ma1,wp,dar);
   double lb[],sb[]; Rs(lb); Rs(sb); Rs(tl); int tr=1;
   for(int i=0;i<N;i++)
     {
      double d=dar[i]*factor, ns=rsima[i]+d, nl=rsima[i]-d;
      if(i==0) { lb[i]=nl; sb[i]=ns; tl[i]=nl; continue; }
      lb[i]=(rsima[i-1]>lb[i-1] && rsima[i]>lb[i-1])?MathMax(lb[i-1],nl):nl;
      sb[i]=(rsima[i-1]<sb[i-1] && rsima[i]<sb[i-1])?MathMin(sb[i-1],ns):ns;
      if(i>=2)
        {
         bool crS=(rsima[i]>sb[i-1] && rsima[i-1]<=sb[i-2]) || (rsima[i]<sb[i-1] && rsima[i-1]>=sb[i-2]);
         bool crL=(lb[i-1]>rsima[i] && lb[i-2]<=rsima[i-1]) || (lb[i-1]<rsima[i] && lb[i-2]>=rsima[i-1]);
         tr=crS?1:(crL?-1:tr);
        }
      tl[i]=(tr==1?lb[i]:sb[i]);
     }
  }
void CalcQQE()
  {
   int id=CF_QQE; Prep(id);
   double r1[],t1[],r2[],t2[],x[],bas[],sd[]; QQECore(InpQQEF1,r1,t1); QQECore(InpQQEF2,r2,t2); Rs(x);
   for(int i=0;i<N;i++) x[i]=t1[i]-50;
   Sma(x,InpQQEBBLen,bas); Stdev(x,InpQQEBBLen,sd);
   for(int i=0;i<N;i++)
     {
      double up=bas[i]+InpQQEBBMult*sd[i], lo=bas[i]-InpQQEBBMult*sd[i];
      double line=t2[i]-50;
      bool g=(r2[i]-50>InpQQEThr) && (r1[i]-50>up), rr=(r2[i]-50<-InpQQEThr) && (r1[i]-50<lo);
      if(InpQQEType==QQE_LINE) SS(id,i,line>0,line<0);
      else if(InpQQEType==QQE_BAR) SS(id,i,r2[i]-50>0 && g,r2[i]-50<0 && rr);
      else SS(id,i,r2[i]-50>0 && g && line>0,r2[i]-50<0 && rr && line<0);
     }
  }
void CalcHull()
  {
   int id=CF_HULL; Prep(id); double h[];
   if(InpHullMode==HULL_HMA) Hma(g_c,InpHullLen,h); else if(InpHullMode==HULL_EHMA) Ehma(g_c,InpHullLen,h); else Thma(g_c,InpHullLen/2,h);
   for(int i=2;i<N;i++) SS(id,i,h[i]>h[i-2],h[i]<h[i-2]);
  }
void CalcUTBot()
  {
   int id=CF_UTBOT; Prep(id); double atr[]; Atr(InpUTAtr,atr); double ts=g_c[0];
   for(int i=1;i<N;i++)
     {
      double nl=InpUTKey*atr[i], s=g_c[i], s1=g_c[i-1], p=ts;
      if(s>p && s1>p) ts=MathMax(p,s-nl); else if(s<p && s1<p) ts=MathMin(p,s+nl); else ts=(s>p?s-nl:s+nl);
      SS(id,i,s>ts,s<ts);
     }
  }
void CalcAroon()
  {
   int id=CF_AROON; Prep(id); int L=InpAroonLen;
   for(int i=L;i<N;i++)
     {
      int hb=0,lb=0; double hv=g_h[i],lv=g_l[i];
      for(int k=1;k<=L;k++) { if(g_h[i-k]>hv) { hv=g_h[i-k]; hb=k; } if(g_l[i-k]<lv) { lv=g_l[i-k]; lb=k; } }
      double au=100.0*(L-hb)/L, ad=100.0*(L-lb)/L;
      SS(id,i,au>ad && au>=50,ad>au && ad>=50);
     }
  }
void CalcWPR()
  {
   int id=CF_WPR; Prep(id); double hh[],ll[]; Highest(g_h,InpWPRLen,hh); Lowest(g_l,InpWPRLen,ll);
   for(int i=0;i<N;i++) { double r=hh[i]-ll[i]; double w=(r>0?-100.0*(hh[i]-g_c[i])/r:-50); SS(id,i,w>-50,w<-50); }
  }
void CalcMFI()
  {
   int id=CF_MFI; Prep(id); double pf[],nf[],sp[],sn[]; Rs(pf); Rs(nf);
   for(int i=1;i<N;i++) { double mf=g_hlc3[i]*g_v[i]; if(g_hlc3[i]>g_hlc3[i-1]) pf[i]=mf; else if(g_hlc3[i]<g_hlc3[i-1]) nf[i]=mf; }
   SumA(pf,InpMFILen,sp); SumA(nf,InpMFILen,sn);
   for(int i=1;i<N;i++) { double m=(sn[i]>0?100.0-100.0/(1.0+sp[i]/sn[i]):100); SS(id,i,m>50,m<50); }
  }
void CalcSqueeze()
  {
   int id=CF_SQUEEZE; Prep(id); int L=InpSQZLen;
   double b[],sd[],rm[],hh[],ll[],x[]; Sma(g_c,L,b); Stdev(g_c,L,sd); Sma(g_tr,L,rm); Highest(g_h,L,hh); Lowest(g_l,L,ll); Rs(x);
   for(int i=0;i<N;i++) x[i]=g_c[i]-((hh[i]+ll[i])/2.0+b[i])/2.0;
   double pv=0;
   for(int i=0;i<N;i++)
     {
      double ubb=b[i]+InpSQZBB*sd[i], lbb=b[i]-InpSQZBB*sd[i], ukc=b[i]+InpSQZKC*rm[i], lkc=b[i]-InpSQZKC*rm[i];
      bool on=(lbb>lkc && ubb<ukc);
      double v=LinRegAt(x,i,L);
      SS(id,i,!on && v>0 && v>pv,!on && v<0 && v<pv); pv=v;
     }
  }
void CalcLinReg()
  {
   int id=CF_LINREG; Prep(id);
   for(int i=1;i<N;i++) { double s=LinSlopeAt(g_c,i,InpLRLen); SS(id,i,s>0,s<0); }
  }
void CalcKAMA()
  {
   int id=CF_KAMA; Prep(id); int L=InpKAMALen; double k=g_c[0], pk=k;
   double fs=2.0/(InpKAMAFast+1), ss=2.0/(InpKAMASlow+1);
   for(int i=1;i<N;i++)
     {
      pk=k;
      if(i>=L)
        {
         double ch=MathAbs(g_c[i]-g_c[i-L]), vol=0; for(int j=0;j<L;j++) vol+=MathAbs(g_c[i-j]-g_c[i-j-1]);
         double er=(vol>0?ch/vol:0), sc=MathPow(er*(fs-ss)+ss,2);
         k=pk+sc*(g_c[i]-pk);
        }
      else k=g_c[i];
      SS(id,i,g_c[i]>k && k>pk,g_c[i]<k && k<pk);
     }
  }
void CalcFisher()
  {
   int id=CF_FISHER; Prep(id); double hh[],ll[]; Highest(g_hl2,InpFisherLen,hh); Lowest(g_hl2,InpFisherLen,ll);
   double val=0,fish=0,pf=0;
   for(int i=0;i<N;i++)
     {
      double r=hh[i]-ll[i]; double x=(r>0?(g_hl2[i]-ll[i])/r-0.5:0);
      val=0.66*x+0.67*val; if(val>0.999) val=0.999; if(val<-0.999) val=-0.999;
      pf=fish; fish=0.5*MathLog((1+val)/(1-val))+0.5*pf;
      if(i>0) SS(id,i,fish>pf,fish<pf);
     }
  }
void CalcEMAFilter()
  {
   int id=CF_EMA_FILTER; Prep(id); double e[]; Ema(g_c,InpEMAFLen,e);
   for(int i=0;i<N;i++) SS(id,i,g_c[i]>e[i],g_c[i]<e[i]);
  }
void CalcMcGinley()
  {
   int id=CF_MCGINLEY; Prep(id); double e[]; Ema(g_c,InpMDLen,e); double mg=0;
   for(int i=0;i<N;i++)
     {
      if(i<InpMDLen || mg==0) mg=e[i];
      else { double ratio=g_c[i]/mg; mg=mg+(g_c[i]-mg)/(InpMDLen*MathPow(ratio,4)); }
      SS(id,i,g_c[i]>mg,g_c[i]<mg);
     }
  }
void CalcChop()
  {
   int id=CF_CHOP; Prep(id); double st[],hh[],ll[]; SumA(g_tr,InpChopLen,st); Highest(g_h,InpChopLen,hh); Lowest(g_l,InpChopLen,ll);
   for(int i=InpChopLen;i<N;i++)
     {
      double r=hh[i]-ll[i]; if(r<=0) continue;
      double ci=100.0*MathLog10(st[i]/r)/MathLog10(InpChopLen);
      SS(id,i,ci<InpChopLim,ci<InpChopLim);
     }
  }
void CalcDamiani()
  {
   int id=CF_DAMIANI; Prep(id); double a1[],a2[],s1[],s2[],vol[]; Atr(InpDVVisAtr,a1); Atr(InpDVSedAtr,a2); Stdev(g_c,InpDVVisStd,s1); Stdev(g_c,InpDVSedStd,s2); Rs(vol);
   for(int i=0;i<N;i++)
     {
      double base=(a2[i]>0?a1[i]/a2[i]:0);
      vol[i]=InpDVLag?base+0.5*((i>=1?vol[i-1]:0)-(i>=3?vol[i-3]:0)):base;
      double anti=(s2[i]>0?s1[i]/s2[i]:0), t=InpDVThr-anti;
      bool up=false;
      if(InpDVType==DV_THRESH) up=vol[i]>t && vol[i]>=1.1; else if(InpDVType==DV_10P) up=vol[i]>t && vol[i]-t>=0.1; else up=vol[i]>t;
      SS(id,i,up,up);
     }
  }
void CalcVolume()
  {
   int id=CF_VOLUME; Prep(id); double ma[]; Sma(g_v,InpVolMA,ma);
   double pu=0,pd=0,pdl=0;
   for(int i=1;i<N;i++)
     {
      double u=0,d=0;
      if(g_c[i]>g_o[i]) u=g_v[i]; else if(g_c[i]<g_o[i]) d=-g_v[i]; else if(g_c[i]>=g_c[i-1]) u=g_v[i]; else d=-g_v[i];
      double dl=u+d;
      if(InpVolType==VOL_ABOVE) { bool a=g_v[i]>ma[i]; SS(id,i,a,a); }
      else if(InpVolType==VOL_DELTA) SS(id,i,dl>0 && dl>pdl,dl<0 && dl<pdl);
      else SS(id,i,u>pu,d<pd);
      pu=u; pd=d; pdl=dl;
     }
  }

void Compute(const int id)
  {
   if(id<0 || id>=CF_COUNT || g_done[id]) return;
   switch(id)
     {
      case CF_RANGE_FILTER: CalcRangeFilter(); break;
      case CF_RQK:          CalcRQK(); break;
      case CF_SUPERTREND:   CalcSupertrend(); break;
      case CF_HALFTREND:    CalcHalfTrend(); break;
      case CF_ICHIMOKU:     CalcIchimoku(); break;
      case CF_SUPERICHI:    CalcSuperIchi(); break;
      case CF_TSI:          CalcTSI(); break;
      case CF_TDFI:         CalcTDFI(); break;
      case CF_TRENDLINE:    CalcTrendline(); break;
      case CF_RANGE_DET:    CalcRangeDet(); break;
      case CF_HACOLT:       CalcHACOLT(); break;
      case CF_DONCHIAN:     CalcDonchian(); break;
      case CF_STOCH:        CalcStoch(); break;
      case CF_RSI: case CF_RSI_MADIR: case CF_RSI_LIMIT: case CF_RSI_MALIMIT: CalcRSIFamily(); break;
      case CF_ROC:          CalcROC(); break;
      case CF_VWAP:         CalcVWAP(); break;
      case CF_CCI:          CalcCCI(); break;
      case CF_EMA2:         CalcEMA2(); break;
      case CF_EMA3:         CalcEMA3(); break;
      case CF_BXT:          CalcBXT(); break;
      case CF_BBPT:         CalcBBPT(); break;
      case CF_DPO:          CalcDPO(); break;
      case CF_BBOSC:        CalcBBOsc(); break;
      case CF_CHANDELIER:   CalcChandelier(); break;
      case CF_DMI:          CalcDMI(); break;
      case CF_PSAR:         CalcPSAR(); break;
      case CF_MACD:         CalcMACD(); break;
      case CF_SSL:          CalcSSL(); break;
      case CF_WAE:          CalcWAE(); break;
      case CF_CMF:          CalcCMF(); break;
      case CF_VORTEX:       CalcVortex(); break;
      case CF_STC:          CalcSTC(); break;
      case CF_AO:           CalcAO(); break;
      case CF_VOLOSC:       CalcVolOsc(); break;
      case CF_WOLF:         CalcWolf(); break;
      case CF_QQE:          CalcQQE(); break;
      case CF_HULL:         CalcHull(); break;
      case CF_UTBOT:        CalcUTBot(); break;
      case CF_AROON:        CalcAroon(); break;
      case CF_WPR:          CalcWPR(); break;
      case CF_MFI:          CalcMFI(); break;
      case CF_SQUEEZE:      CalcSqueeze(); break;
      case CF_LINREG:       CalcLinReg(); break;
      case CF_KAMA:         CalcKAMA(); break;
      case CF_FISHER:       CalcFisher(); break;
      case CF_EMA_FILTER:   CalcEMAFilter(); break;
      case CF_MCGINLEY:     CalcMcGinley(); break;
      case CF_CHOP:         CalcChop(); break;
      case CF_DAMIANI:      CalcDamiani(); break;
      case CF_VOLUME:       CalcVolume(); break;
     }
   g_done[id]=true;
  }

//+------------------------------------------------------------------+
//| Confirmation value helpers                                       |
//+------------------------------------------------------------------+
bool ConfL(const int id,const int i) { if(id==CF_RANGE_DET) return(g_sig[id].L[i]!=0 || g_sig[id].S[i]!=0); return(g_sig[id].L[i]!=0); }
bool ConfS(const int id,const int i) { if(id==CF_RANGE_DET) return(g_sig[id].L[i]!=0 || g_sig[id].S[i]!=0); return(g_sig[id].S[i]!=0); }

//+------------------------------------------------------------------+
//| Signal engine                                                    |
//+------------------------------------------------------------------+
void RunEngine()
  {
   ArrayResize(g_dir,N); ArrayInitialize(g_dir,0); ArrayResize(g_expired,N); ArrayInitialize(g_expired,0);
   int cntL=0,cntS=0,state=0; bool pEL=false,pES=false,firedL=false,firedS=false;
   int e=MathMax(InpExpiry,1);
   for(int i=1;i<N;i++)
     {
      bool lL=g_sig[g_lead].L[i]!=0, lS=g_sig[g_lead].S[i]!=0;
      cntL=lL?cntL+1:0; cntS=lS?cntS+1:0;
      if(cntL==0) firedL=false; if(cntS==0) firedS=false;
      bool cL=lL, cS=lS;
      for(int c=0;c<g_nconf && (cL || cS);c++) { int id=g_conf[c]; if(cL && !ConfL(id,i)) cL=false; if(cS && !ConfS(id,i)) cS=false; }
      bool eL=cL && cntL<=e, eS=cS && cntS<=e;
      bool sL=false,sS=false;
      if(InpAlternate) { sL=eL && state!=1; sS=!sL && eS && state!=-1; }
      else { sL=eL && !pEL; sS=!sL && eS && !pES; }
      state=eL?1:(eS?-1:state);
      bool allow=!(InpCloseOnly && i==N-1);
      if(allow) { if(sL) { g_dir[i]=1; firedL=true; } else if(sS) { g_dir[i]=-1; firedS=true; } }
      if(allow && InpShowExpired)
        {
         if(cntL==e+1 && !firedL && (!InpAlternate || state!=1)) g_expired[i]=1;
         if(cntS==e+1 && !firedS && (!InpAlternate || state!=-1)) g_expired[i]=-1;
        }
      pEL=eL; pES=eS;
     }
  }

//+------------------------------------------------------------------+
//| Object helpers                                                   |
//+------------------------------------------------------------------+
void ORect(const string n,datetime t1,double p1,datetime t2,double p2,color c,bool back=true)
  {
   if(ObjectFind(0,n)<0) ObjectCreate(0,n,OBJ_RECTANGLE,0,t1,p1,t2,p2);
   ObjectSetInteger(0,n,OBJPROP_TIME,0,t1); ObjectSetDouble(0,n,OBJPROP_PRICE,0,p1);
   ObjectSetInteger(0,n,OBJPROP_TIME,1,t2); ObjectSetDouble(0,n,OBJPROP_PRICE,1,p2);
   ObjectSetInteger(0,n,OBJPROP_COLOR,c); ObjectSetInteger(0,n,OBJPROP_FILL,true); ObjectSetInteger(0,n,OBJPROP_BACK,back);
   ObjectSetInteger(0,n,OBJPROP_SELECTABLE,false); ObjectSetInteger(0,n,OBJPROP_HIDDEN,true);
  }
void OLine(const string n,datetime t1,double p1,datetime t2,double p2,color c,ENUM_LINE_STYLE st=STYLE_SOLID,int w=1)
  {
   if(ObjectFind(0,n)<0) ObjectCreate(0,n,OBJ_TREND,0,t1,p1,t2,p2);
   ObjectSetInteger(0,n,OBJPROP_TIME,0,t1); ObjectSetDouble(0,n,OBJPROP_PRICE,0,p1);
   ObjectSetInteger(0,n,OBJPROP_TIME,1,t2); ObjectSetDouble(0,n,OBJPROP_PRICE,1,p2);
   ObjectSetInteger(0,n,OBJPROP_COLOR,c); ObjectSetInteger(0,n,OBJPROP_STYLE,st); ObjectSetInteger(0,n,OBJPROP_WIDTH,w);
   ObjectSetInteger(0,n,OBJPROP_RAY_RIGHT,false); ObjectSetInteger(0,n,OBJPROP_BACK,true);
   ObjectSetInteger(0,n,OBJPROP_SELECTABLE,false); ObjectSetInteger(0,n,OBJPROP_HIDDEN,true);
  }
void OText(const string n,datetime t,double p,const string txt,color c,int fs,ENUM_ANCHOR_POINT a,const string font="Segoe UI Semibold",const string tip="")
  {
   if(ObjectFind(0,n)<0) ObjectCreate(0,n,OBJ_TEXT,0,t,p);
   ObjectSetInteger(0,n,OBJPROP_TIME,0,t); ObjectSetDouble(0,n,OBJPROP_PRICE,0,p);
   ObjectSetString(0,n,OBJPROP_TEXT,txt); ObjectSetString(0,n,OBJPROP_FONT,font); ObjectSetInteger(0,n,OBJPROP_FONTSIZE,fs);
   ObjectSetInteger(0,n,OBJPROP_COLOR,c); ObjectSetInteger(0,n,OBJPROP_ANCHOR,a); ObjectSetInteger(0,n,OBJPROP_BACK,false);
   ObjectSetInteger(0,n,OBJPROP_SELECTABLE,false); ObjectSetInteger(0,n,OBJPROP_HIDDEN,true);
   ObjectSetString(0,n,OBJPROP_TOOLTIP,(tip==""?"\n":tip));
  }
datetime RightEdge(const int bars) { return(g_t[N-1]+(datetime)(PeriodSeconds()*bars)); }

//+------------------------------------------------------------------+
//| Supply & Demand                                                  |
//+------------------------------------------------------------------+
struct SDZone { int i1; double top; double bot; bool supply; bool alive; int iBreak; };
void DrawSupplyDemand()
  {
   ObjectsDeleteAll(0,PFX+"SD_");
   double atr[]; Atr(50,atr);
   SDZone z[]; int nz=0; int L=InpSDSwing;
   for(int i=L;i<N;i++)
     {
      int p=i-L;
      bool sh=PivotHigh(g_h,p,L,L), sl=(!sh && PivotLow(g_l,p,L,L));
      if(sh || sl)
        {
         double buf=atr[i]*(InpSDWidth/10.0); double top,bot;
         if(sh) { top=g_h[p]; bot=top-buf; } else { bot=g_l[p]; top=bot+buf; }
         double poi=(top+bot)/2.0; bool ok=true;
         for(int k=0;k<nz;k++) if(z[k].alive && z[k].supply==sh) { double m=(z[k].top+z[k].bot)/2.0; if(poi>=m-atr[i]*2 && poi<=m+atr[i]*2) { ok=false; break; } }
         if(ok)
           {
            int alive=0; int oldest=-1;
            for(int k=0;k<nz;k++) if(z[k].alive && z[k].supply==sh) { alive++; if(oldest<0) oldest=k; }
            if(alive>=InpSDHistory && oldest>=0) { z[oldest].alive=false; z[oldest].iBreak=-2; }
            ArrayResize(z,nz+1); z[nz].i1=p; z[nz].top=top; z[nz].bot=bot; z[nz].supply=sh; z[nz].alive=true; z[nz].iBreak=-1; nz++;
           }
        }
      for(int k=0;k<nz;k++)
        {
         if(!z[k].alive) continue;
         if(z[k].supply && g_c[i]>=z[k].top) { z[k].alive=false; z[k].iBreak=i; }
         else if(!z[k].supply && g_c[i]<=z[k].bot) { z[k].alive=false; z[k].iBreak=i; }
        }
     }
   datetime re=RightEdge(40); int bosShown=0;
   for(int k=nz-1;k>=0;k--)
     {
      if(z[k].i1<g_drawFrom && !z[k].alive) continue;
      string n=PFX+"SD_"+IntegerToString(k);
      datetime t1=g_t[MathMax(z[k].i1,0)];
      if(z[k].alive)
        {
         color c=z[k].supply?InpSupplyClr:InpDemandClr;
         ORect(n+"_b",t1,z[k].top,re,z[k].bot,c);
         double mid=(z[k].top+z[k].bot)/2.0;
         OLine(n+"_p",t1,mid,re,mid,C'150,150,150',STYLE_DOT,1);
         OText(n+"_t",(datetime)(t1+(re-t1)/2),mid,z[k].supply?"SUPPLY":"DEMAND",clrWhite,7,ANCHOR_CENTER);
         OText(n+"_poi",t1,mid,"  POI",C'220,220,220',7,ANCHOR_LEFT);
        }
      else if(InpSDShowBOS && z[k].iBreak>=0 && bosShown<5)
        {
         double mid=(z[k].top+z[k].bot)/2.0;
         OLine(n+"_bos",t1,mid,g_t[z[k].iBreak],mid,C'200,200,200',STYLE_SOLID,1);
         OText(n+"_bt",(datetime)(t1+(g_t[z[k].iBreak]-t1)/2),mid,"BOS",C'200,200,200',7,ANCHOR_LOWER);
         bosShown++;
        }
     }
  }

//+------------------------------------------------------------------+
//| Fair Value Gaps                                                  |
//+------------------------------------------------------------------+
void DrawFVG()
  {
   ObjectsDeleteAll(0,PFX+"FVG_");
   datetime lim=g_t[N-1]-(datetime)(InpFVGDays*86400);
   int shownU=0,shownD=0; datetime re=RightEdge(10);
   for(int i=N-1;i>=3;i--)
     {
      if(g_t[i]<lim) break;
      // bullish gap between bar i-3 high and bar i-1 low
      if(g_h[i-3]<g_l[i-1] && shownU<12)
        {
         double top=g_l[i-1], bot=g_h[i-3], ce=(top+bot)/2.0, lv=InpFVGCE?ce:bot; bool filled=false;
         for(int j=i;j<N;j++) if(g_l[j]<lv) { filled=true; break; }
         if(!filled) { string n=PFX+"FVG_U"+IntegerToString(i); ORect(n,g_t[i-3],top,re,bot,InpFVGUpClr); OLine(n+"c",g_t[i-3],ce,re,ce,C'90,120,160',STYLE_DOT); shownU++; }
        }
      if(g_l[i-3]>g_h[i-1] && shownD<12)
        {
         double top=g_l[i-3], bot=g_h[i-1], ce=(top+bot)/2.0, lv=InpFVGCE?ce:top; bool filled=false;
         for(int j=i;j<N;j++) if(g_h[j]>lv) { filled=true; break; }
         if(!filled) { string n=PFX+"FVG_D"+IntegerToString(i); ORect(n,g_t[i-3],top,re,bot,InpFVGDnClr); OLine(n+"c",g_t[i-3],ce,re,ce,C'160,120,70',STYLE_DOT); shownD++; }
        }
     }
  }

//+------------------------------------------------------------------+
//| Pivots                                                           |
//+------------------------------------------------------------------+
void DrawPivots()
  {
   ObjectsDeleteAll(0,PFX+"PV_");
   ENUM_TIMEFRAMES tf=PERIOD_D1;
   if(InpPivTF==PVT_D1) tf=PERIOD_D1; else if(InpPivTF==PVT_W1) tf=PERIOD_W1; else if(InpPivTF==PVT_MN) tf=PERIOD_MN1;
   else { int ps=PeriodSeconds(); if(ps<=900) tf=PERIOD_D1; else if(ps<86400) tf=PERIOD_W1; else tf=PERIOD_MN1; }
   string nm[11]={"P","R1","S1","R2","S2","R3","S3","R4","S4","R5","S5"};
   for(int p=0;p<InpPivBack;p++)
     {
      datetime ts=iTime(_Symbol,tf,p); if(ts==0) continue;
      double pH=iHigh(_Symbol,tf,p+1), pL=iLow(_Symbol,tf,p+1), pC=iClose(_Symbol,tf,p+1), pO=iOpen(_Symbol,tf,p);
      if(pH==0 || pL==0) continue;
      double v[11]; for(int k=0;k<11;k++) v[k]=EMPTY_VALUE;
      double r=pH-pL, P=(pH+pL+pC)/3.0;
      if(InpPivType==PV_TRAD) { v[0]=P; v[1]=2*P-pL; v[2]=2*P-pH; v[3]=P+r; v[4]=P-r; v[5]=P*2+(pH-2*pL); v[6]=P*2-(2*pH-pL); v[7]=P*3+(pH-3*pL); v[8]=P*3-(3*pH-pL); v[9]=P*4+(pH-4*pL); v[10]=P*4-(4*pH-pL); }
      else if(InpPivType==PV_FIB) { v[0]=P; v[1]=P+0.382*r; v[2]=P-0.382*r; v[3]=P+0.618*r; v[4]=P-0.618*r; v[5]=P+r; v[6]=P-r; }
      else if(InpPivType==PV_WOOD) { P=(pH+pL+2*pO)/4.0; v[0]=P; v[1]=2*P-pL; v[2]=2*P-pH; v[3]=P+r; v[4]=P-r; v[5]=pH+2*(P-pL); v[6]=pL-2*(pH-P); v[7]=v[5]+r; v[8]=v[6]-r; }
      else if(InpPivType==PV_CLAS) { v[0]=P; v[1]=2*P-pL; v[2]=2*P-pH; v[3]=P+r; v[4]=P-r; v[5]=P+2*r; v[6]=P-2*r; v[7]=P+3*r; v[8]=P-3*r; }
      else { v[0]=P; v[1]=pC+r*1.1/12; v[2]=pC-r*1.1/12; v[3]=pC+r*1.1/6; v[4]=pC-r*1.1/6; v[5]=pC+r*1.1/4; v[6]=pC-r*1.1/4; v[7]=pC+r*1.1/2; v[8]=pC-r*1.1/2; if(pL>0) { v[9]=(pH/pL)*pC; v[10]=pC-(v[9]-pC); } }
      datetime te=ts+(datetime)PeriodSeconds(tf);
      for(int k=0;k<11;k++)
        {
         if(v[k]==EMPTY_VALUE) continue;
         string n=PFX+"PV_"+IntegerToString(p)+"_"+nm[k];
         OLine(n,ts,v[k],te,v[k],InpPivClr,k==0?STYLE_SOLID:STYLE_DASH,1);
         OText(n+"t",ts,v[k],nm[k]+" ("+DoubleToString(v[k],_Digits)+")  ",InpPivClr,7,ANCHOR_RIGHT);
        }
     }
  }

//+------------------------------------------------------------------+
//| Auto Fibonacci                                                   |
//+------------------------------------------------------------------+
void DrawFib()
  {
   ObjectsDeleteAll(0,PFX+"FIB_");
   double atr[]; Atr(10,atr); int d=MathMax(InpFibDepth/2,2);
   int pi[]; double pp[]; int pt[]; int np=0;
   for(int i=d;i<N-d;i++)
     {
      bool ph=PivotHigh(g_h,i,d,d), pl=PivotLow(g_l,i,d,d);
      if(!ph && !pl) continue;
      int type=ph?1:-1; double price=ph?g_h[i]:g_l[i];
      if(np>0 && pt[np-1]==type)
        {
         if((type==1 && price>pp[np-1]) || (type==-1 && price<pp[np-1])) { pi[np-1]=i; pp[np-1]=price; }
         continue;
        }
      if(np>0 && MathAbs(price-pp[np-1])<InpFibDevAtr*atr[i]) continue;
      ArrayResize(pi,np+1); ArrayResize(pp,np+1); ArrayResize(pt,np+1); pi[np]=i; pp[np]=price; pt[np]=type; np++;
     }
   if(np<2) return;
   double sP=pp[np-2], eP=pp[np-1]; datetime sT=g_t[pi[np-2]]; datetime re=RightEdge(25);
   OLine(PFX+"FIB_leg",sT,sP,g_t[pi[np-1]],eP,C'130,130,130',STYLE_DASH,1);
   string parts[]; int cnt=StringSplit(InpFibLevels,',',parts);
   color cols[8]={C'120,123,134',C'244,67,54',C'129,199,132',C'76,175,80',C'0,150,136',C'100,181,246',C'120,123,134',C'41,98,255'};
   for(int k=0;k<cnt;k++)
     {
      double m=StringToDouble(parts[k]); double lvl=eP+(sP-eP)*m;
      color c=cols[k%8]; string n=PFX+"FIB_"+IntegerToString(k);
      OLine(n,sT,lvl,re,lvl,c,STYLE_SOLID,1);
      OText(n+"t",sT,lvl,DoubleToString(m,3)+" ("+DoubleToString(lvl,_Digits)+")  ",c,7,ANCHOR_RIGHT);
     }
  }

//+------------------------------------------------------------------+
//| PVSRA                                                            |
//+------------------------------------------------------------------+
void CalcPVSRA()
  {
   ArrayResize(g_va,N); ArrayInitialize(g_va,0);
   for(int i=10;i<N;i++)
     {
      double av=0,hv=0;
      for(int k=1;k<=10;k++) { av+=g_v[i-k]; double v2=g_v[i-k]*(g_h[i-k]-g_l[i-k]); if(v2>hv) hv=v2; }
      av/=10.0; double val2=g_v[i]*(g_h[i]-g_l[i]);
      g_va[i]=(g_v[i]>=av*2 || val2>=hv)?1:(g_v[i]>=av*1.5?2:0);
     }
  }
void DrawLiquidityZones()
  {
   ObjectsDeleteAll(0,PFX+"LZ_");
   int shown=0; datetime re=RightEdge(10);
   for(int i=N-2;i>=g_drawFrom && shown<InpLZMax;i--)
     {
      if(g_va[i]==0) continue;
      double top=MathMax(g_o[i],g_c[i]), bot=MathMin(g_o[i],g_c[i]); if(top-bot<=0) continue;
      bool cleared=false;
      for(int j=i+1;j<N;j++) if(g_h[j]>=top && g_l[j]<=bot) { cleared=true; break; }
      if(cleared) continue;
      bool bull=g_c[i]>g_o[i];
      color c=(g_va[i]==1?(bull?C'20,70,20':C'80,20,20'):(bull?C'20,30,80':C'70,20,70'));
      ORect(PFX+"LZ_"+IntegerToString(i),g_t[i],top,re,bot,c); shown++;
     }
  }

//+------------------------------------------------------------------+
//| Market sessions                                                  |
//+------------------------------------------------------------------+
datetime NthSunday(const int y,const int mon,const int nth)
  {
   MqlDateTime d; d.year=y; d.mon=mon; d.day=1; d.hour=0; d.min=0; d.sec=0;
   if(nth>0)
     {
      datetime t=StructToTime(d); MqlDateTime x; TimeToStruct(t,x);
      int add=(7-x.day_of_week)%7; return(t+(datetime)((add+7*(nth-1))*86400));
     }
   int nm=mon+1, ny=y; if(nm>12) { nm=1; ny++; }
   d.year=ny; d.mon=nm; datetime t=StructToTime(d)-86400; MqlDateTime x; TimeToStruct(t,x);
   return(t-(datetime)(x.day_of_week*86400));
  }
bool UkDST(const datetime u) { MqlDateTime d; TimeToStruct(u,d); return(u>=NthSunday(d.year,3,-1)+3600 && u<NthSunday(d.year,10,-1)+3600); }
bool UsDST(const datetime u) { MqlDateTime d; TimeToStruct(u,d); return(u>=NthSunday(d.year,3,2)+7*3600 && u<NthSunday(d.year,11,1)+6*3600); }
bool SydDST(const datetime u){ MqlDateTime d; TimeToStruct(u,d); return(u<NthSunday(d.year,4,1) || u>=NthSunday(d.year,10,1)); }
int GmtOffsetSec()
  {
   if(InpGMTOffset!=99) return(InpGMTOffset*3600);
   long diff=(long)(TimeTradeServer()-TimeGMT());
   return((int)(MathRound(diff/1800.0)*1800));
  }
void DrawOneSession(const string tag,const string label,const int sh,const int sm,const int eh,const int em,const int dstType,const color box,const color txt,const datetime dayUtc,const int off)
  {
   bool dst=(dstType==1?UkDST(dayUtc):(dstType==2?UsDST(dayUtc):(dstType==3?SydDST(dayUtc):false)));
   datetime su=dayUtc+(datetime)(sh*3600+sm*60), eu=dayUtc+(datetime)(eh*3600+em*60);
   if(eu<=su) eu+=86400;
   if(dst) { su-=3600; eu-=3600; }
   datetime ss=su+off, es=eu+off;
   double hi=-DBL_MAX, lo=DBL_MAX; int first=-1;
   for(int i=N-1;i>=0;i--) { if(g_t[i]<ss) break; if(g_t[i]<es) { hi=MathMax(hi,g_h[i]); lo=MathMin(lo,g_l[i]); first=i; } }
   if(first<0) return;
   string n=PFX+"SS_"+tag+IntegerToString((long)dayUtc);
   ORect(n,ss,hi,es,lo,box);
   OLine(n+"h",ss,hi,es,hi,txt,STYLE_DASH,1); OLine(n+"l",ss,lo,es,lo,txt,STYLE_DASH,1);
   OText(n+"t",ss,hi,label,txt,8,ANCHOR_LEFT_LOWER,"Segoe UI");
  }
void DrawSessions()
  {
   ObjectsDeleteAll(0,PFX+"SS_");
   if(PeriodSeconds()>3600) return;
   int off=GmtOffsetSec();
   datetime lastUtc=g_t[N-1]-off; datetime day0=(datetime)((long)lastUtc-((long)lastUtc%86400));
   for(int d=0;d<InpSessDays+1;d++)
     {
      datetime du=day0-(datetime)(d*86400); MqlDateTime x; TimeToStruct(du,x);
      if(x.day_of_week==0 || x.day_of_week==6) continue;
      if(InpSessSydney) DrawOneSession("SYD","Sydney",22,0,6,0,3,C'18,48,34',C'37,228,123',du-86400,off);
      if(InpSessTokyo)  DrawOneSession("TKY","Tokyo",0,0,6,0,0,C'24,44,26',C'80,174,85',du,off);
      if(InpSessHK)     DrawOneSession("HK","Hong Kong",1,30,8,0,0,C'40,40,18',C'180,178,40',du,off);
      if(InpSessLondon) DrawOneSession("LDN","London",8,0,16,30,1,C'36,38,44',C'120,123,134',du,off);
      if(InpSessEUB)    DrawOneSession("EUB","EU Brinks",8,0,9,0,1,C'54,54,54',C'200,200,200',du,off);
      if(InpSessUSB)    DrawOneSession("USB","US Brinks",14,0,15,0,2,C'54,54,54',C'200,200,200',du,off);
      if(InpSessNY)     DrawOneSession("NY","New York",14,30,21,0,2,C'52,26,30',C'253,84,87',du,off);
     }
  }

//+------------------------------------------------------------------+
//| Range detector boxes                                             |
//+------------------------------------------------------------------+
void DrawRangeBoxes()
  {
   ObjectsDeleteAll(0,PFX+"RD_");
   for(int k=MathMax(0,g_nRD-30);k<g_nRD;k++)
     {
      if(g_rdBoxes[k].r<g_drawFrom) continue;
      color c=(g_rdBoxes[k].os==1?C'8,70,60':(g_rdBoxes[k].os==-1?C'80,24,30':C'22,40,90'));
      ORect(PFX+"RD_"+IntegerToString(k),g_t[g_rdBoxes[k].l],g_rdBoxes[k].top,g_t[g_rdBoxes[k].r],g_rdBoxes[k].bot,c);
     }
  }

//+------------------------------------------------------------------+
//| Signal labels & expired markers                                  |
//+------------------------------------------------------------------+
string FailedList(const int i,const bool longSide)
  {
   string s="";
   for(int c=0;c<g_nconf;c++) { int id=g_conf[c]; bool ok=longSide?ConfL(id,i):ConfS(id,i); if(!ok) s+=IndName(id)+"\n"; }
   return(s==""?"(none)":s);
  }
void DrawSignalObjects()
  {
   ObjectsDeleteAll(0,PFX+"SG_"); ObjectsDeleteAll(0,PFX+"EX_");
   if(!InpShowSignals) return;
   for(int i=g_drawFrom;i<N;i++)
     {
      double a=g_atr14[i];
      if(g_dir[i]!=0 && InpSigStyle!=SIG_ARROWS)
        {
         bool L=(g_dir[i]==1);
         string tip=(L?"LONG":"SHORT")+" | "+IndName(g_lead)+" + "+IntegerToString(g_nconf)+" confirmation(s)";
         OText(PFX+"SG_"+IntegerToString(i),g_t[i],L?g_l[i]-a*(InpSigStyle==SIG_BOTH?1.1:0.4):g_h[i]+a*(InpSigStyle==SIG_BOTH?1.1:0.4),
               L?"LONG":"SHORT",L?InpLongClr:InpShortClr,9,L?ANCHOR_UPPER:ANCHOR_LOWER,"Segoe UI Black",tip);
        }
      if(g_expired[i]!=0 && InpShowExpired)
        {
         bool L=(g_expired[i]==1);
         string tip=(L?"Expired LONG setup - failed: \n":"Expired SHORT setup - failed: \n")+FailedList(i,L);
         OText(PFX+"EX_"+IntegerToString(i),g_t[i],L?g_h[i]+a*0.35:g_l[i]-a*0.35,"x",C'150,100,110',8,L?ANCHOR_LOWER:ANCHOR_UPPER,"Segoe UI Black",tip);
        }
     }
  }

//+------------------------------------------------------------------+
//| Dashboard                                                        |
//+------------------------------------------------------------------+
void DCell(const string n,int x,int y,int w,int h,color bg,color br)
  {
   if(ObjectFind(0,n)<0) ObjectCreate(0,n,OBJ_RECTANGLE_LABEL,0,0,0);
   ObjectSetInteger(0,n,OBJPROP_CORNER,CORNER_LEFT_UPPER); ObjectSetInteger(0,n,OBJPROP_XDISTANCE,x); ObjectSetInteger(0,n,OBJPROP_YDISTANCE,y);
   ObjectSetInteger(0,n,OBJPROP_XSIZE,w); ObjectSetInteger(0,n,OBJPROP_YSIZE,h); ObjectSetInteger(0,n,OBJPROP_BGCOLOR,bg);
   ObjectSetInteger(0,n,OBJPROP_BORDER_TYPE,BORDER_FLAT); ObjectSetInteger(0,n,OBJPROP_COLOR,br); ObjectSetInteger(0,n,OBJPROP_BACK,false);
   ObjectSetInteger(0,n,OBJPROP_SELECTABLE,false); ObjectSetInteger(0,n,OBJPROP_HIDDEN,true); ObjectSetInteger(0,n,OBJPROP_ZORDER,10);
  }
void DText(const string n,int x,int y,const string t,color c,int fs,const string font,ENUM_ANCHOR_POINT a=ANCHOR_LEFT)
  {
   if(ObjectFind(0,n)<0) ObjectCreate(0,n,OBJ_LABEL,0,0,0);
   ObjectSetInteger(0,n,OBJPROP_CORNER,CORNER_LEFT_UPPER); ObjectSetInteger(0,n,OBJPROP_XDISTANCE,x); ObjectSetInteger(0,n,OBJPROP_YDISTANCE,y);
   ObjectSetInteger(0,n,OBJPROP_ANCHOR,a); ObjectSetString(0,n,OBJPROP_TEXT,t); ObjectSetString(0,n,OBJPROP_FONT,font);
   ObjectSetInteger(0,n,OBJPROP_FONTSIZE,fs); ObjectSetInteger(0,n,OBJPROP_COLOR,c); ObjectSetInteger(0,n,OBJPROP_BACK,false);
   ObjectSetInteger(0,n,OBJPROP_SELECTABLE,false); ObjectSetInteger(0,n,OBJPROP_HIDDEN,true); ObjectSetInteger(0,n,OBJPROP_ZORDER,11);
  }
void DMark(const string n,int x,int y,bool ok,int fs)
  {
   DText(n,x,y,ok?CharToString((uchar)252):CharToString((uchar)251),ok?C'156,124,240':C'255,77,141',fs+2,"Wingdings",ANCHOR_CENTER);
  }
void DrawDashboard()
  {
   if(!InpShowDash) { ObjectsDeleteAll(0,PFX+"DB_"); return; }
   int fs=(InpDashSize==DS_SMALL?8:(InpDashSize==DS_LARGE?11:9));
   int rh=(InpDashSize==DS_SMALL?22:(InpDashSize==DS_LARGE?32:26));
   int w0=(InpDashSize==DS_SMALL?210:(InpDashSize==DS_LARGE?300:250)), w1=(InpDashSize==DS_SMALL?44:(InpDashSize==DS_LARGE?66:54));
   int rows=4+MathMax(g_nconf,1)+1;
   int W=w0+2*w1, H=rows*rh;
   int cw=(int)ChartGetInteger(0,CHART_WIDTH_IN_PIXELS), ch=(int)ChartGetInteger(0,CHART_HEIGHT_IN_PIXELS);
   int x0=(InpDashCorner==DC_TL || InpDashCorner==DC_BL)?InpDashMarginX:cw-W-InpDashMarginX-50;
   int y0=(InpDashCorner==DC_TL || InpDashCorner==DC_TR)?InpDashMarginY:ch-H-InpDashMarginY;
   ObjectsDeleteAll(0,PFX+"DB_");
   int b=(InpDashBar==DB_CLOSED?N-2:N-1); if(b<1) return;
   color tbg=C'42,46,57', hdr=C'68,68,67', brd=C'77,71,71', tx=clrWhite;
   string pf=PFX+"DB_";
   DCell(pf+"bg",x0-1,y0-1,W+2,H+2,tbg,brd);
   int y=y0;
   DCell(pf+"r0c0",x0,y,w0,rh,tbg,brd); DText(pf+"r0t",x0+8,y+rh/2,"CONFLUENCEFORGE PRO",C'150,155,170',fs-1,"Segoe UI Semibold");
   DCell(pf+"r0c1",x0+w0,y,w1,rh,C'61,189,72',brd); DText(pf+"r0t1",x0+w0+w1/2,y+rh/2,"Long",tx,fs,"Segoe UI Semibold",ANCHOR_CENTER);
   DCell(pf+"r0c2",x0+w0+w1,y,w1,rh,C'243,77,77',brd); DText(pf+"r0t2",x0+w0+w1+w1/2,y+rh/2,"Short",tx,fs,"Segoe UI Semibold",ANCHOR_CENTER);
   y+=rh;
   DCell(pf+"r1",x0,y,W,rh,hdr,brd); DText(pf+"r1t",x0+8,y+rh/2,"Leading Indicator",tx,fs,"Segoe UI Semibold"); y+=rh;
   DCell(pf+"r2",x0,y,W,rh,tbg,brd); DText(pf+"r2t",x0+8,y+rh/2,IndName(g_lead),tx,fs,"Segoe UI");
   DMark(pf+"r2a",x0+w0+w1/2,y+rh/2,g_sig[g_lead].L[b]!=0,fs); DMark(pf+"r2b",x0+w0+w1+w1/2,y+rh/2,g_sig[g_lead].S[b]!=0,fs); y+=rh;
   DCell(pf+"r3",x0,y,W,rh,hdr,brd); DText(pf+"r3t",x0+8,y+rh/2,"Confirmation Indicators",tx,fs,"Segoe UI Semibold"); y+=rh;
   int okL=0,okS=0;
   if(g_nconf==0) { DCell(pf+"c0",x0,y,W,rh,tbg,brd); DText(pf+"c0t",x0+8,y+rh/2,"None selected",C'170,170,170',fs,"Segoe UI"); y+=rh; }
   for(int c=0;c<g_nconf;c++)
     {
      int id=g_conf[c]; bool l=ConfL(id,b), s=ConfS(id,b); if(l) okL++; if(s) okS++;
      string n=pf+"c"+IntegerToString(c);
      DCell(n,x0,y,W,rh,tbg,brd); DText(n+"t",x0+8,y+rh/2,IndName(id),tx,fs,"Segoe UI");
      DMark(n+"a",x0+w0+w1/2,y+rh/2,l,fs); DMark(n+"b",x0+w0+w1+w1/2,y+rh/2,s,fs);
      y+=rh;
     }
   // footer: last signal
   int last=-1; for(int i=N-1;i>=0;i--) if(g_dir[i]!=0) { last=i; break; }
   string ft="No signal yet"; color fc=C'170,170,170';
   if(last>=0) { int ago=N-1-last; ft=(g_dir[last]==1?"LAST: LONG  ":"LAST: SHORT  ")+IntegerToString(ago)+" bar(s) ago  @ "+DoubleToString(g_c[last],_Digits); fc=(g_dir[last]==1?InpLongClr:InpShortClr); }
   DCell(pf+"ft",x0,y,w0,rh,C'30,33,41',brd); DText(pf+"ftt",x0+8,y+rh/2,ft,fc,fs-1,"Segoe UI Semibold");
   DCell(pf+"fs1",x0+w0,y,w1,rh,C'30,33,41',brd); DText(pf+"fs1t",x0+w0+w1/2,y+rh/2,IntegerToString(okL)+"/"+IntegerToString(g_nconf),C'61,189,72',fs-1,"Segoe UI Semibold",ANCHOR_CENTER);
   DCell(pf+"fs2",x0+w0+w1,y,w1,rh,C'30,33,41',brd); DText(pf+"fs2t",x0+w0+w1+w1/2,y+rh/2,IntegerToString(okS)+"/"+IntegerToString(g_nconf),C'243,77,77',fs-1,"Segoe UI Semibold",ANCHOR_CENTER);
  }

//+------------------------------------------------------------------+
//| Theme                                                            |
//+------------------------------------------------------------------+
void ApplyTheme()
  {
   g_chartBg=ChartGetInteger(0,CHART_COLOR_BACKGROUND); g_chartFg=ChartGetInteger(0,CHART_COLOR_FOREGROUND); g_chartGrid=ChartGetInteger(0,CHART_SHOW_GRID);
   g_chartUp=ChartGetInteger(0,CHART_COLOR_CHART_UP); g_chartDn=ChartGetInteger(0,CHART_COLOR_CHART_DOWN); g_chartBull=ChartGetInteger(0,CHART_COLOR_CANDLE_BULL);
   g_chartBear=ChartGetInteger(0,CHART_COLOR_CANDLE_BEAR); g_chartLine=ChartGetInteger(0,CHART_COLOR_CHART_LINE); g_foreground=ChartGetInteger(0,CHART_FOREGROUND);
   g_themeSaved=true;
   if(InpApplyTheme)
     {
      ChartSetInteger(0,CHART_COLOR_BACKGROUND,C'16,16,16'); ChartSetInteger(0,CHART_COLOR_FOREGROUND,C'180,180,180'); ChartSetInteger(0,CHART_SHOW_GRID,false);
      ChartSetInteger(0,CHART_COLOR_CHART_UP,C'200,200,200'); ChartSetInteger(0,CHART_COLOR_CHART_DOWN,C'110,110,110');
      ChartSetInteger(0,CHART_COLOR_CANDLE_BULL,C'200,200,200'); ChartSetInteger(0,CHART_COLOR_CANDLE_BEAR,C'77,77,77'); ChartSetInteger(0,CHART_COLOR_CHART_LINE,C'200,200,200');
     }
   ChartSetInteger(0,CHART_FOREGROUND,false);
  }
void RestoreTheme()
  {
   if(!g_themeSaved) return;
   if(InpApplyTheme)
     {
      ChartSetInteger(0,CHART_COLOR_BACKGROUND,g_chartBg); ChartSetInteger(0,CHART_COLOR_FOREGROUND,g_chartFg); ChartSetInteger(0,CHART_SHOW_GRID,g_chartGrid);
      ChartSetInteger(0,CHART_COLOR_CHART_UP,g_chartUp); ChartSetInteger(0,CHART_COLOR_CHART_DOWN,g_chartDn); ChartSetInteger(0,CHART_COLOR_CANDLE_BULL,g_chartBull);
      ChartSetInteger(0,CHART_COLOR_CANDLE_BEAR,g_chartBear); ChartSetInteger(0,CHART_COLOR_CHART_LINE,g_chartLine);
     }
   ChartSetInteger(0,CHART_FOREGROUND,g_foreground);
  }

//+------------------------------------------------------------------+
//| Init                                                             |
//+------------------------------------------------------------------+
void BindBuffer(const int idx,double &buf[],ENUM_INDEXBUFFER_TYPE type)
  {
   SetIndexBuffer(idx,buf,type); ArraySetAsSeries(buf,false);
  }
void PlotOn(const int plot,const bool on)
  {
   PlotIndexSetDouble(plot,PLOT_EMPTY_VALUE,EMPTY_VALUE);
   PlotIndexSetInteger(plot,PLOT_SHOW_DATA,on);
   if(!on) PlotIndexSetInteger(plot,PLOT_DRAW_TYPE,DRAW_NONE);
  }
int OnInit()
  {
   if(InpExpiry<1 || InpExpiry>50 || InpBars<200 || InpRFPer<1 || InpRFMult<=0 || InpSTPer<1 || InpRQKLook<3 || InpSDSwing<1 || InpSDHistory<1 || InpFractalN<1)
     { Print("ConfluenceForge Pro: invalid input parameters - check Expiry (1-50), Bars (>=200) and periods (>=1)."); return(INIT_PARAMETERS_INCORRECT); }

   BindBuffer(0,bMA1,INDICATOR_DATA); BindBuffer(1,bMA2,INDICATOR_DATA); BindBuffer(2,bMA3,INDICATOR_DATA); BindBuffer(3,bMA4,INDICATOR_DATA); BindBuffer(4,bMA5,INDICATOR_DATA);
   BindBuffer(5,bRF,INDICATOR_DATA); BindBuffer(6,bRFc,INDICATOR_COLOR_INDEX);
   BindBuffer(7,bSTu,INDICATOR_DATA); BindBuffer(8,bSTd,INDICATOR_DATA);
   BindBuffer(9,bHT,INDICATOR_DATA); BindBuffer(10,bHTc,INDICATOR_COLOR_INDEX);
   BindBuffer(11,bSAR,INDICATOR_DATA); BindBuffer(12,bVW,INDICATOR_DATA);
   BindBuffer(13,bBBu,INDICATOR_DATA); BindBuffer(14,bBBm,INDICATOR_DATA); BindBuffer(15,bBBl,INDICATOR_DATA);
   BindBuffer(16,bTK,INDICATOR_DATA); BindBuffer(17,bKJ,INDICATOR_DATA); BindBuffer(18,bSA,INDICATOR_DATA); BindBuffer(19,bSB,INDICATOR_DATA);
   BindBuffer(20,bRDt,INDICATOR_DATA); BindBuffer(21,bRDb,INDICATOR_DATA);
   BindBuffer(22,bCO,INDICATOR_DATA); BindBuffer(23,bCH,INDICATOR_DATA); BindBuffer(24,bCL,INDICATOR_DATA); BindBuffer(25,bCC,INDICATOR_DATA); BindBuffer(26,bCc,INDICATOR_COLOR_INDEX);
   BindBuffer(27,bFU,INDICATOR_DATA); BindBuffer(28,bFD,INDICATOR_DATA);
   BindBuffer(29,bLong,INDICATOR_DATA); BindBuffer(30,bShort,INDICATOR_DATA);
   BindBuffer(31,bSig,INDICATOR_CALCULATIONS);

   PlotOn(0,InpSw_MA && InpMA1On); PlotOn(1,InpSw_MA && InpMA2On); PlotOn(2,InpSw_MA && InpMA3On); PlotOn(3,InpSw_MA && InpMA4On); PlotOn(4,InpSw_MA && InpMA5On);
   PlotOn(5,InpSw_RF); PlotOn(6,InpSw_ST); PlotOn(7,InpSw_ST); PlotOn(8,InpSw_HT); PlotOn(9,InpSw_PSAR); PlotOn(10,InpSw_VWAP);
   PlotOn(11,InpSw_BB); PlotOn(12,InpSw_BB); PlotOn(13,InpSw_BB); PlotOn(14,InpSw_ICHI); PlotOn(15,InpSw_ICHI); PlotOn(16,InpSw_ICHI);
   PlotOn(17,InpSw_RD); PlotOn(18,InpSw_RD); PlotOn(19,InpSw_PVSRA || InpSw_HA); PlotOn(20,InpSw_FRACTAL); PlotOn(21,InpSw_FRACTAL);
   PlotOn(22,InpShowSignals && InpSigStyle!=SIG_LABELS); PlotOn(23,InpShowSignals && InpSigStyle!=SIG_LABELS);
   PlotIndexSetInteger(16,PLOT_SHIFT,InpIchiDisp-1);
   PlotIndexSetInteger(9,PLOT_ARROW,159);
   PlotIndexSetInteger(20,PLOT_ARROW,217); PlotIndexSetInteger(20,PLOT_ARROW_SHIFT,-10);
   PlotIndexSetInteger(21,PLOT_ARROW,218); PlotIndexSetInteger(21,PLOT_ARROW_SHIFT,10);
   PlotIndexSetInteger(22,PLOT_ARROW,233); PlotIndexSetInteger(22,PLOT_ARROW_SHIFT,12);
   PlotIndexSetInteger(23,PLOT_ARROW,234); PlotIndexSetInteger(23,PLOT_ARROW_SHIFT,-12);
   PlotIndexSetInteger(22,PLOT_LINE_COLOR,InpLongClr); PlotIndexSetInteger(23,PLOT_LINE_COLOR,InpShortClr);
   PlotIndexSetInteger(19,PLOT_LINE_COLOR,0,InpPV200Bull); PlotIndexSetInteger(19,PLOT_LINE_COLOR,1,InpPV200Bear);
   PlotIndexSetInteger(19,PLOT_LINE_COLOR,2,InpPV150Bull); PlotIndexSetInteger(19,PLOT_LINE_COLOR,3,InpPV150Bear);
   PlotIndexSetInteger(19,PLOT_LINE_COLOR,4,InpPVNormBull); PlotIndexSetInteger(19,PLOT_LINE_COLOR,5,InpPVNormBear);

   g_lead=(int)InpLeading;
   bool u[CF_COUNT];
   u[0]=InpC_RF;
   u[1]=InpC_RQK;
   u[2]=InpC_ST;
   u[3]=InpC_HT;
   u[4]=InpC_ICHI;
   u[5]=InpC_SICHI;
   u[6]=InpC_TSI;
   u[7]=InpC_TDFI;
   u[8]=InpC_TL;
   u[9]=InpC_RD;
   u[10]=InpC_HACOLT;
   u[11]=InpC_DON;
   u[12]=InpC_STOCH;
   u[13]=InpC_RSI;
   u[14]=InpC_ROC;
   u[15]=InpC_VWAP;
   u[16]=InpC_CCI;
   u[17]=InpC_EMA2;
   u[18]=InpC_EMA3;
   u[19]=InpC_BXT;
   u[20]=InpC_BBPT;
   u[21]=InpC_DPO;
   u[22]=InpC_BBOSC;
   u[23]=InpC_CE;
   u[24]=InpC_DMI;
   u[25]=InpC_PSAR;
   u[26]=InpC_MACD;
   u[27]=InpC_SSL;
   u[28]=InpC_WAE;
   u[29]=InpC_CMF;
   u[30]=InpC_VI;
   u[31]=InpC_STC;
   u[32]=InpC_AO;
   u[33]=InpC_VO;
   u[34]=InpC_WOLF;
   u[35]=InpC_QQE;
   u[36]=InpC_HULL;
   u[37]=InpC_UTBOT;
   u[38]=InpC_AROON;
   u[39]=InpC_WPR;
   u[40]=InpC_MFI;
   u[41]=InpC_SQZ;
   u[42]=InpC_LR;
   u[43]=InpC_KAMA;
   u[44]=InpC_FISHER;
   u[45]=InpC_EMAF;
   u[46]=InpC_RSIMAD;
   u[47]=InpC_RSILIM;
   u[48]=InpC_RSIMALIM;
   u[49]=InpC_MD;
   u[50]=InpC_CHOP;
   u[51]=InpC_DV;
   u[52]=InpC_VOL;

   g_nconf=0; ArrayResize(g_conf,0);
   for(int k=0;k<CF_COUNT;k++) { g_use[k]=u[k]; if(u[k]) { ArrayResize(g_conf,g_nconf+1); g_conf[g_nconf]=k; g_nconf++; } }

   IndicatorSetString(INDICATOR_SHORTNAME,"ConfluenceForge Pro ["+IndName(g_lead)+" +"+IntegerToString(g_nconf)+"]");
   IndicatorSetInteger(INDICATOR_DIGITS,_Digits);
   ApplyTheme();
   g_lastRates=0;
   return(INIT_SUCCEEDED);
  }

void OnDeinit(const int reason)
  {
   ObjectsDeleteAll(0,PFX);
   RestoreTheme();
   ChartRedraw();
  }

//+------------------------------------------------------------------+
//| Main loop                                                        |
//+------------------------------------------------------------------+
void ClearRange(const int from,const int to)
  {
   for(int i=from;i<to;i++)
     {
      bMA1[i]=bMA2[i]=bMA3[i]=bMA4[i]=bMA5[i]=EMPTY_VALUE; bRF[i]=EMPTY_VALUE; bRFc[i]=0; bSTu[i]=bSTd[i]=EMPTY_VALUE; bHT[i]=EMPTY_VALUE; bHTc[i]=0;
      bSAR[i]=bVW[i]=bBBu[i]=bBBm[i]=bBBl[i]=bTK[i]=bKJ[i]=bSA[i]=bSB[i]=bRDt[i]=bRDb[i]=EMPTY_VALUE;
      bCO[i]=bCH[i]=bCL[i]=bCC[i]=EMPTY_VALUE; bCc[i]=0; bFU[i]=bFD[i]=bLong[i]=bShort[i]=EMPTY_VALUE; bSig[i]=0;
     }
  }
void FillMA(double &buf[],const bool on,const int len,const ENUM_CF_MA type)
  {
   if(!(InpSw_MA && on)) return;
   double m[]; MaT(g_c,len,(int)type,m);
   for(int k=g_drawFrom;k<N;k++) buf[g_base+k]=m[k];
  }
void SendAlert(const int dir,const datetime t)
  {
   string msg="ConfluenceForge Pro | "+_Symbol+" "+EnumToString((ENUM_TIMEFRAMES)_Period)+" | "+(dir==1?"LONG":"SHORT")+" signal @ "+DoubleToString(g_c[N-1],_Digits);
   if(InpAlertPopup) Alert(msg);
   if(InpAlertSound) PlaySound(InpAlertSoundFile);
   if(InpAlertPush)  SendNotification(msg);
   if(InpAlertEmail) SendMail("ConfluenceForge Pro signal",msg);
  }

int OnCalculate(const int rates_total,const int prev_calculated,const datetime &time[],const double &open[],const double &high[],const double &low[],
                const double &close[],const long &tick_volume[],const long &volume[],const int &spread[])
  {
   if(rates_total<120) return(0);
   ArraySetAsSeries(time,false); ArraySetAsSeries(open,false); ArraySetAsSeries(high,false); ArraySetAsSeries(low,false); ArraySetAsSeries(close,false); ArraySetAsSeries(tick_volume,false);
   bool newBar=(rates_total!=g_lastRates) || prev_calculated==0;
   uint now=GetTickCount();
   if(!newBar && (now-g_lastMs)<300) return(rates_total);
   g_lastMs=now;
   if(prev_calculated==0) ClearRange(0,rates_total);

   g_base=MathMax(0,rates_total-InpBars-WARMUP); N=rates_total-g_base; g_drawFrom=MathMax(0,N-InpBars);
   ArrayResize(g_o,N); ArrayResize(g_h,N); ArrayResize(g_l,N); ArrayResize(g_c,N); ArrayResize(g_v,N); ArrayResize(g_t,N);
   ArrayResize(g_hl2,N); ArrayResize(g_hlc3,N); ArrayResize(g_tr,N);
   for(int k=0;k<N;k++)
     {
      int i=g_base+k; g_o[k]=open[i]; g_h[k]=high[i]; g_l[k]=low[i]; g_c[k]=close[i]; g_v[k]=(double)tick_volume[i]; g_t[k]=time[i];
      g_hl2[k]=(g_h[k]+g_l[k])/2.0; g_hlc3[k]=(g_h[k]+g_l[k]+g_c[k])/3.0;
      g_tr[k]=(k==0?g_h[k]-g_l[k]:MathMax(g_h[k],g_c[k-1])-MathMin(g_l[k],g_c[k-1]));
     }
   Atr(14,g_atr14);
   ArrayInitialize(g_done,false);

   Compute(g_lead);
   for(int c=0;c<g_nconf;c++) Compute(g_conf[c]);
   if(InpSw_RF) Compute(CF_RANGE_FILTER);
   if(InpSw_ST) Compute(CF_SUPERTREND);
   if(InpSw_HT) Compute(CF_HALFTREND);
   if(InpSw_ICHI) Compute(CF_ICHIMOKU);
   if(InpSw_PSAR) Compute(CF_PSAR);
   if(InpSw_VWAP) Compute(CF_VWAP);
   if(InpSw_RD) Compute(CF_RANGE_DET);
   RunEngine();

   int from=g_base+g_drawFrom; ClearRange(from,rates_total);
   FillMA(bMA1,InpMA1On,InpMA1Len,InpMA1Type); FillMA(bMA2,InpMA2On,InpMA2Len,InpMA2Type); FillMA(bMA3,InpMA3On,InpMA3Len,InpMA3Type);
   FillMA(bMA4,InpMA4On,InpMA4Len,InpMA4Type); FillMA(bMA5,InpMA5On,InpMA5Len,InpMA5Type);
   double bbm[],bbs[];
   if(InpSw_BB) { Sma(g_c,20,bbm); Stdev(g_c,20,bbs); }
   bool candles=(InpSw_PVSRA || InpSw_HA);
   if(InpSw_PVSRA || InpSw_LZ) CalcPVSRA();
   double hao=g_o[0], hac=g_c[0];
   for(int k=0;k<N;k++)
     {
      double pho=hao, phc=hac; hac=(g_o[k]+g_h[k]+g_l[k]+g_c[k])/4.0; hao=(k==0?(g_o[k]+g_c[k])/2.0:(pho+phc)/2.0);
      if(k<g_drawFrom) continue;
      int i=g_base+k;
      if(InpSw_RF) { bRF[i]=g_rf[k]; bRFc[i]=g_rfc[k]; }
      if(InpSw_ST) { bSTu[i]=g_stu[k]; bSTd[i]=g_std[k]; }
      if(InpSw_HT) { bHT[i]=g_ht[k]; bHTc[i]=g_htc[k]; }
      if(InpSw_PSAR) bSAR[i]=g_sar[k];
      if(InpSw_VWAP) bVW[i]=g_vwap[k];
      if(InpSw_BB) { bBBm[i]=bbm[k]; bBBu[i]=bbm[k]+2*bbs[k]; bBBl[i]=bbm[k]-2*bbs[k]; }
      if(InpSw_ICHI) { bTK[i]=g_tk[k]; bKJ[i]=g_kj[k]; bSA[i]=g_sa[k]; bSB[i]=g_sb[k]; }
      if(InpSw_RD) { bRDt[i]=g_rdt[k]; bRDb[i]=g_rdb[k]; }
      if(candles)
        {
         if(InpSw_HA) { bCO[i]=hao; bCC[i]=hac; bCH[i]=MathMax(g_h[k],MathMax(hao,hac)); bCL[i]=MathMin(g_l[k],MathMin(hao,hac)); bCc[i]=(hac>=hao?6:7); }
         else
           {
            bCO[i]=g_o[k]; bCH[i]=g_h[k]; bCL[i]=g_l[k]; bCC[i]=g_c[k]; bool bull=g_c[k]>g_o[k];
            bCc[i]=(g_va[k]==1?(bull?0:1):(g_va[k]==2?(bull?2:3):(bull?4:5)));
           }
        }
      if(InpSw_FRACTAL && k-InpFractalN>=0)
        {
         int p=k-InpFractalN;
         if(PivotHigh(g_h,p,InpFractalN,InpFractalN)) bFU[g_base+p]=g_h[p];
         if(PivotLow(g_l,p,InpFractalN,InpFractalN))  bFD[g_base+p]=g_l[p];
        }
      if(InpShowSignals)
        {
         if(g_dir[k]==1)  bLong[i]=g_l[k]-g_atr14[k]*0.15;
         if(g_dir[k]==-1) bShort[i]=g_h[k]+g_atr14[k]*0.15;
        }
      bSig[i]=g_dir[k];
     }

   if(newBar)
     {
      if(InpSw_SD) DrawSupplyDemand(); else ObjectsDeleteAll(0,PFX+"SD_");
      if(InpSw_FVG) DrawFVG(); else ObjectsDeleteAll(0,PFX+"FVG_");
      if(InpSw_PIV) DrawPivots(); else ObjectsDeleteAll(0,PFX+"PV_");
      if(InpSw_FIB) DrawFib(); else ObjectsDeleteAll(0,PFX+"FIB_");
      if(InpSw_LZ) DrawLiquidityZones(); else ObjectsDeleteAll(0,PFX+"LZ_");
      if(InpSw_SESS) DrawSessions(); else ObjectsDeleteAll(0,PFX+"SS_");
      if(InpSw_RD) DrawRangeBoxes(); else ObjectsDeleteAll(0,PFX+"RD_");
      DrawSignalObjects();
      // alert on the bar that just closed
      int ab=(InpCloseOnly?N-2:N-1);
      if(ab>0 && g_dir[ab]!=0 && g_t[ab]!=g_lastAlert && prev_calculated>0) { g_lastAlert=g_t[ab]; SendAlert(g_dir[ab],g_t[ab]); }
     }
   else if(!InpCloseOnly)
     {
      DrawSignalObjects();
      if(g_dir[N-1]!=0 && g_t[N-1]!=g_lastAlert) { g_lastAlert=g_t[N-1]; SendAlert(g_dir[N-1],g_t[N-1]); }
     }
   DrawDashboard();
   g_lastRates=rates_total;
   return(rates_total);
  }

void OnChartEvent(const int id,const long &lparam,const double &dparam,const string &sparam)
  {
   if(id==CHARTEVENT_CHART_CHANGE && N>2) { DrawDashboard(); ChartRedraw(); }
  }
//+------------------------------------------------------------------+
