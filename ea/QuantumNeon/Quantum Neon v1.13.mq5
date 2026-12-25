//+------------------------------------------------------------------+
//| Quantum Neon v1.13.mq5 - Quantum Neon EA v1.13 (XAUUSD, MT5)     |
//| Lightweight multi-strategy EA built from Gold Beaver 5.58 core   |
//| signals + Forge Trend-Pullback (F1plus) engine:                  |
//|  - H1 Pivot Scalper (default, best on real ticks + delay)        |
//|  - Triple Pivot Scalper / Breakout Matrix / Breakout Duo + cand. |
//|  - Trend Pullback ATR (Forge F1plus)                             |
//|  - H1 Pivot Swing (filtered pivot breakouts, wide ATR SL/TP)     |
//|  - Trend DCA (trend pullback entries + bounded basket DCA)       |
//|  - UT Bot DCA (v1.04: per-bar UT Bot on chart TF, auto HTF bias) |
//|  - Iron Stops (v1.06: M30 analog-pattern bracket engine)         |
//|  - DeMark TD Continuation (v1.11: M30+H1 TD13/9P vs H4 trend, 2R trail from +1.5R, prob sizing, max 5 pos) |
//|  - Market Maker Sweep (v1.11: 3-pool sweeps + 1.75R trail from +2R, prob sizing, max 5 pos)       |
//|  - Pivot & Key Levels (v1.11: H1 all-level signals + 2R trail from +1.5R, prob sizing, max 8 pos)|
//| Neon CCanvas dashboard (live/visual only, ~1 Hz), fast backtest. |
//+------------------------------------------------------------------+
#property copyright "TradeForge"
#property version   "1.13"
#property strict
#property description "Quantum Neon v1.13 - lightweight multi-strategy EA: H1 Pivot Scalper (default), Triple Pivot, Breakout Matrix/Duo, Trend Pullback ATR, H1 Pivot Swing, Trend DCA, UT Bot DCA, Iron Stops, DeMark TD Continuation, Market Maker Sweep, Pivot & Key Levels."

enum ENUM_QN_STRATEGY
{
   QN_STRAT_H1_PIVOT_SCALPER = 0, // H1 Pivot Scalper - 10 H1-pivot slots (DEFAULT, best on real ticks)
   QN_STRAT_TRIPLE_PIVOT     = 1, // Triple Pivot Scalper - 3 pivot-breakout groups H1/H1/M30
   QN_STRAT_BREAKOUT_MATRIX  = 2, // Breakout Matrix - 6 breakout channels + F90 (high frequency)
   QN_STRAT_BREAKOUT_DUO     = 3, // Breakout Duo - 2 breakout + 2 F90 (low DD, ~1 trade/day)
   QN_STRAT_TREND_PULLBACK   = 4, // Trend Pullback ATR - H1 trend + M15 pullback + ATR trail
   QN_STRAT_PIVOT_SWING      = 5, // H1 Pivot Swing - filtered H1 pivot breakouts, wide ATR SL/TP
   QN_STRAT_TREND_DCA        = 6, // Trend DCA - trend pullback entries + bounded basket DCA
   QN_STRAT_UTBOT_DCA        = 7, // UT Bot DCA - per-bar UT Bot entries on current chart TF, auto higher-TF bias
   QN_STRAT_IRON_STOPS       = 8, // Iron Stops - daily schedule M30, SL 1.5span / TP 4R + BE 2R + late trail, H4 trend
   QN_STRAT_DEMARK_TD        = 9, // DeMark TD Continuation - M30+H1 TD13/9P vs H4 trend, SL 2ATR, ratchet trail
   QN_STRAT_MM_SWEEP         = 10, // Market Maker Sweep - 3-pool sweeps, ratchet trail with profit floor, 3 pos
   QN_STRAT_PIVOT_LEVELS     = 11, // Pivot & Key Levels - H1 all-level signals + ratchet trail, 3 pos
   QN_STRAT_MR_PULLBACK      = 12, // Pullback Mean-Reversion - H4 trend + M15 RSI dip/rally, 3R TP, prob sizing, max 6 pos
   QN_STRAT_COMBO            = 13, // Combo (DeMark + MM + Pivot + Iron + MR Pullback) in one instance
   QN_STRAT_ORB              = 14  // Opening Range Breakout (NY 13:00 UTC H1 range, H4 trend, 3R TP)
};

enum ENUM_QN_LOT_MODE
{
   QN_LOT_FIXED = 0, // Fixed lot
   QN_LOT_RISK  = 1  // Risk % of equity per trade
};

input group "=== STRATEGY ==="
input ENUM_QN_STRATEGY InpStrategy = QN_STRAT_H1_PIVOT_SCALPER; // Strategy
input group "=== LOT & RISK ==="
input ENUM_QN_LOT_MODE InpLotMode = QN_LOT_RISK; // Lot sizing mode
input double InpFixedLot = 0.01; // Fixed lot (Lot mode = Fixed)
input double InpRiskPercent = 0.5; // Risk per trade % (Lot mode = Risk %)
input double InpDailyLossPct = 0.0; // Daily loss stop % (0 = off)
input double InpMaxDrawdownPct = 0.0; // Max equity drawdown stop % (0 = off)
input group "=== EXECUTION ==="
input int InpMaxSpreadPoints = 300; // Max spread (points)
input int InpSlippagePoints = 50; // Max slippage (points)
input long InpMagic = 909; // Base magic number
input group "=== POSITION LIMITS ==="
input int InpComboMaxTotal = 0; // Combo: max total open positions (0 = unlimited, default uncapped)
input int InpComboMaxDir = 0; // Combo: max open positions per direction (0 = off)
input int InpMaxPosDM = 999; // DeMark TD (M30+M15+H1): max open positions (999 = uncapped)
input int InpMaxPosMM = 999; // Market Maker: max open positions (999 = uncapped)
input int InpMaxPosPivot = 999; // Pivot & Key Levels (H1+M30): max open positions (999 = uncapped)
input int InpMaxPosIron = 999; // Iron Stops: max open positions (999 = uncapped)
input int InpMaxPosMR = 999; // Pullback Mean-Reversion: max open positions (999 = uncapped)
input int InpMaxPosORB = 999; // Opening Range Breakout: max open positions (999 = uncapped)
input group "=== DASHBOARD ==="
input bool InpShowDashboard = true; // Show dashboard (live & visual tester only)
input bool InpShowSignals = true; // Draw strategy signals on chart (live & visual tester only)

#include "Exec.mqh"
#include "CoreEngine.mqh"
#include "ScalpEngine.mqh"
#include "TrendEngine.mqh"
#include "SwingEngine.mqh"
#include "DcaEngine.mqh"
#include "IronEngine.mqh"
#include "DemarkEngine.mqh"
#include "MakerEngine.mqh"
#include "PivotEngine.mqh"
#include "MeanRevEngine.mqh"
#include "OrbEngine.mqh"
#include "Dash.mqh"
#include "SignalFx.mqh"

CQNDash  g_dash;
bool     g_isCore = false;
bool     g_isTrend = false;
bool     g_isSwing = false;
bool     g_isDca = false;
bool     g_isIron = false;
bool     g_isDemark = false;
bool     g_isMaker = false;
bool     g_isPivot = false;
bool     g_isMR = false;
bool     g_isCombo = false;
bool     g_isOrb = false;
long     g_last15Bucket = -1;
datetime g_dayKey = 0;
double   g_dayStartEq = 0.0;
double   g_peakEq = 0.0;
bool     g_lockedDay = false;
bool     g_stopped = false;
int      g_tradesToday = 0;
double   g_dayMinEq = 0.0;
double   g_worstDailyDdPct = 0.0;
double   g_maxPeakDdPct = 0.0;
bool     g_dashAllowed = false;
ulong    g_lastDashUs = 0;   // real-time (microseconds) of last successful HUD repaint
ulong    g_lastDashTryUs = 0;
datetime g_coreHbNext = 0;
#define QN_DASH_TIMER_SEC 1
#define QN_CORE_HB_SEC    15
#define QN_DASH_MIN_REPAINT_US 900000UL   // ~1 Hz HUD refresh in real time (live & visual tester)

//--- neon chart theme (applied once at init; restored on deinit)
bool  g_themeApplied = false;
long  g_origBg = 0, g_origFg = 0, g_origGrid = 0, g_origUp = 0, g_origDn = 0;
long  g_origLine = 0, g_origBull = 0, g_origBear = 0, g_origAsk = 0, g_origBid = 0;
long  g_origLast = 0, g_origStop = 0, g_origVol = 0;
long  g_origShowAsk = 1, g_origShowBid = 1, g_origShowOhlc = 1, g_origShowPsep = 1;
long  g_origShowHist = 1, g_origShowLevels = 1, g_origShowGrid = 1, g_origShowDescr = 0;

#define QN_WM_MAIN "QN_WM_MAIN"
#define QN_WM_SUB  "QN_WM_SUB"

// RGB (0xRRGGBB) -> MQL5 color (0x00BBGGRR)
color QN_Rgb(uint rgb)
{
   return (color)(((rgb >> 16) & 0xFF) | (rgb & 0xFF00) | ((rgb & 0xFF) << 16));
}

void QN_ApplyChartTheme()
{
   if(MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE)) return;
   g_origBg   = ChartGetInteger(0, CHART_COLOR_BACKGROUND);
   g_origFg   = ChartGetInteger(0, CHART_COLOR_FOREGROUND);
   g_origGrid = ChartGetInteger(0, CHART_COLOR_GRID);
   g_origUp   = ChartGetInteger(0, CHART_COLOR_CHART_UP);
   g_origDn   = ChartGetInteger(0, CHART_COLOR_CHART_DOWN);
   g_origLine = ChartGetInteger(0, CHART_COLOR_CHART_LINE);
   g_origBull = ChartGetInteger(0, CHART_COLOR_CANDLE_BULL);
   g_origBear = ChartGetInteger(0, CHART_COLOR_CANDLE_BEAR);
   g_origAsk  = ChartGetInteger(0, CHART_COLOR_ASK);
   g_origBid  = ChartGetInteger(0, CHART_COLOR_BID);
   g_origLast = ChartGetInteger(0, CHART_COLOR_LAST);
   g_origStop = ChartGetInteger(0, CHART_COLOR_STOP_LEVEL);
   g_origVol  = ChartGetInteger(0, CHART_COLOR_VOLUME);
   g_origShowAsk   = ChartGetInteger(0, CHART_SHOW_ASK_LINE);
   g_origShowBid   = ChartGetInteger(0, CHART_SHOW_BID_LINE);
   g_origShowOhlc  = ChartGetInteger(0, CHART_SHOW_OHLC);
   g_origShowPsep  = ChartGetInteger(0, CHART_SHOW_PERIOD_SEP);
   g_origShowHist  = ChartGetInteger(0, CHART_SHOW_TRADE_HISTORY);
   g_origShowLevels = ChartGetInteger(0, CHART_SHOW_TRADE_LEVELS);
   g_origShowGrid  = ChartGetInteger(0, CHART_SHOW_GRID);
   g_origShowDescr = ChartGetInteger(0, CHART_SHOW_OBJECT_DESCR);

   // Deep slate canvas, soft grid, refined teal/rose candles, cyan/pink quotes
   ChartSetInteger(0, CHART_COLOR_BACKGROUND,    QN_Rgb(0x0A0E18));
   ChartSetInteger(0, CHART_COLOR_FOREGROUND,    QN_Rgb(0x8794AE));
   ChartSetInteger(0, CHART_COLOR_GRID,          QN_Rgb(0x131A2A));
   ChartSetInteger(0, CHART_COLOR_CHART_UP,      QN_Rgb(0x2DD4A8));
   ChartSetInteger(0, CHART_COLOR_CHART_DOWN,    QN_Rgb(0xFB7185));
   ChartSetInteger(0, CHART_COLOR_CHART_LINE,    QN_Rgb(0x22D3EE));
   ChartSetInteger(0, CHART_COLOR_CANDLE_BULL,   QN_Rgb(0x0E9C7F));
   ChartSetInteger(0, CHART_COLOR_CANDLE_BEAR,   QN_Rgb(0xC8475F));
   ChartSetInteger(0, CHART_COLOR_ASK,           QN_Rgb(0xF472B6));
   ChartSetInteger(0, CHART_COLOR_BID,           QN_Rgb(0x22D3EE));
   ChartSetInteger(0, CHART_COLOR_LAST,          QN_Rgb(0xE2E8F0));
   ChartSetInteger(0, CHART_COLOR_STOP_LEVEL,    QN_Rgb(0xF59E0B));
   ChartSetInteger(0, CHART_COLOR_VOLUME,        QN_Rgb(0x1B2438));

   ChartSetInteger(0, CHART_SHOW_GRID,           true);
   ChartSetInteger(0, CHART_SHOW_OHLC,           true);
   ChartSetInteger(0, CHART_SHOW_PERIOD_SEP,     false);
   ChartSetInteger(0, CHART_SHOW_ASK_LINE,       true);
   ChartSetInteger(0, CHART_SHOW_BID_LINE,       true);
   ChartSetInteger(0, CHART_SHOW_TRADE_HISTORY,  false); // built-in markers draw above the HUD
   ChartSetInteger(0, CHART_SHOW_TRADE_LEVELS,   false); // overlay draws clean levels instead
   ChartSetInteger(0, CHART_SHOW_OBJECT_DESCR,   false);
   ChartRedraw(0);
   g_themeApplied = true;
}

void QN_RestoreChartTheme()
{
   if(!g_themeApplied) return;
   ChartSetInteger(0, CHART_COLOR_BACKGROUND, (color)g_origBg);
   ChartSetInteger(0, CHART_COLOR_FOREGROUND, (color)g_origFg);
   ChartSetInteger(0, CHART_COLOR_GRID, (color)g_origGrid);
   ChartSetInteger(0, CHART_COLOR_CHART_UP, (color)g_origUp);
   ChartSetInteger(0, CHART_COLOR_CHART_DOWN, (color)g_origDn);
   ChartSetInteger(0, CHART_COLOR_CHART_LINE, (color)g_origLine);
   ChartSetInteger(0, CHART_COLOR_CANDLE_BULL, (color)g_origBull);
   ChartSetInteger(0, CHART_COLOR_CANDLE_BEAR, (color)g_origBear);
   ChartSetInteger(0, CHART_COLOR_ASK, (color)g_origAsk);
   ChartSetInteger(0, CHART_COLOR_BID, (color)g_origBid);
   ChartSetInteger(0, CHART_COLOR_LAST, (color)g_origLast);
   ChartSetInteger(0, CHART_COLOR_STOP_LEVEL, (color)g_origStop);
   ChartSetInteger(0, CHART_COLOR_VOLUME, (color)g_origVol);
   ChartSetInteger(0, CHART_SHOW_ASK_LINE, (bool)g_origShowAsk);
   ChartSetInteger(0, CHART_SHOW_BID_LINE, (bool)g_origShowBid);
   ChartSetInteger(0, CHART_SHOW_OHLC, (bool)g_origShowOhlc);
   ChartSetInteger(0, CHART_SHOW_PERIOD_SEP, (bool)g_origShowPsep);
   ChartSetInteger(0, CHART_SHOW_TRADE_HISTORY, (bool)g_origShowHist);
   ChartSetInteger(0, CHART_SHOW_TRADE_LEVELS, (bool)g_origShowLevels);
   ChartSetInteger(0, CHART_SHOW_GRID, (bool)g_origShowGrid);
   ChartSetInteger(0, CHART_SHOW_OBJECT_DESCR, (bool)g_origShowDescr);
   ChartRedraw(0);
   g_themeApplied = false;
}

//--- faint watermark behind candles (symbol + timeframe + wordmark)
string QN_TfShort()
{
   string p = EnumToString(Period());
   StringReplace(p, "PERIOD_", "");
   return p;
}

void QN_WatermarkCreate()
{
   string mainTxt = _Symbol + "  " + QN_TfShort();
   if(ObjectFind(0, QN_WM_MAIN) < 0)
   {
      ObjectCreate(0, QN_WM_MAIN, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, QN_WM_MAIN, OBJPROP_CORNER, CORNER_RIGHT_LOWER);
      ObjectSetInteger(0, QN_WM_MAIN, OBJPROP_XDISTANCE, 380);
      ObjectSetInteger(0, QN_WM_MAIN, OBJPROP_YDISTANCE, 220);
      ObjectSetString(0, QN_WM_MAIN, OBJPROP_FONT, "Segoe UI Light");
      ObjectSetInteger(0, QN_WM_MAIN, OBJPROP_FONTSIZE, 26);
      ObjectSetInteger(0, QN_WM_MAIN, OBJPROP_COLOR, QN_Rgb(0x1A243B));
      ObjectSetString(0, QN_WM_MAIN, OBJPROP_TEXT, mainTxt);
      ObjectSetInteger(0, QN_WM_MAIN, OBJPROP_BACK, true);
      ObjectSetInteger(0, QN_WM_MAIN, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, QN_WM_MAIN, OBJPROP_HIDDEN, true);
      ObjectSetString(0, QN_WM_MAIN, OBJPROP_TOOLTIP, "\n");
   }
   else ObjectSetString(0, QN_WM_MAIN, OBJPROP_TEXT, mainTxt);

   if(ObjectFind(0, QN_WM_SUB) < 0)
   {
      ObjectCreate(0, QN_WM_SUB, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, QN_WM_SUB, OBJPROP_CORNER, CORNER_RIGHT_LOWER);
      ObjectSetInteger(0, QN_WM_SUB, OBJPROP_XDISTANCE, 380);
      ObjectSetInteger(0, QN_WM_SUB, OBJPROP_YDISTANCE, 195);
      ObjectSetString(0, QN_WM_SUB, OBJPROP_FONT, "Segoe UI Semibold");
      ObjectSetInteger(0, QN_WM_SUB, OBJPROP_FONTSIZE, 9);
      ObjectSetInteger(0, QN_WM_SUB, OBJPROP_COLOR, QN_Rgb(0x172036));
      ObjectSetString(0, QN_WM_SUB, OBJPROP_TEXT, "Q U A N T U M   N E O N");
      ObjectSetInteger(0, QN_WM_SUB, OBJPROP_BACK, true);
      ObjectSetInteger(0, QN_WM_SUB, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, QN_WM_SUB, OBJPROP_HIDDEN, true);
      ObjectSetString(0, QN_WM_SUB, OBJPROP_TOOLTIP, "\n");
   }
}

void QN_WatermarkPosition()
{
   if(ObjectFind(0, QN_WM_MAIN) < 0) return;
   int cw = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
   int ch = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS);
   if(cw < 300 || ch < 200) return;
   int xd = (int)(cw * 0.27);
   int yd = (int)(ch * 0.30);
   ObjectSetInteger(0, QN_WM_MAIN, OBJPROP_XDISTANCE, xd);
   ObjectSetInteger(0, QN_WM_MAIN, OBJPROP_YDISTANCE, yd);
   ObjectSetInteger(0, QN_WM_SUB, OBJPROP_XDISTANCE, xd);
   ObjectSetInteger(0, QN_WM_SUB, OBJPROP_YDISTANCE, yd - 24);
}

void QN_EnforceChartLook()
{
   if(!g_themeApplied) return;
   if((bool)ChartGetInteger(0, CHART_SHOW_TRADE_HISTORY))
   {
      ChartSetInteger(0, CHART_SHOW_TRADE_HISTORY, false);
   }
   if((bool)ChartGetInteger(0, CHART_SHOW_TRADE_LEVELS))
   {
      ChartSetInteger(0, CHART_SHOW_TRADE_LEVELS, false);
   }
}

void QN_WatermarkRemove()
{
   if(ObjectFind(0, QN_WM_MAIN) >= 0) ObjectDelete(0, QN_WM_MAIN);
   if(ObjectFind(0, QN_WM_SUB) >= 0) ObjectDelete(0, QN_WM_SUB);
}

string QN_StrategyName()
{
   switch(InpStrategy)
   {
      case QN_STRAT_BREAKOUT_MATRIX:  return "Breakout Matrix";
      case QN_STRAT_BREAKOUT_DUO:     return "Breakout Duo";
      case QN_STRAT_H1_PIVOT_SCALPER: return "H1 Pivot Scalper";
      case QN_STRAT_TRIPLE_PIVOT:     return "Triple Pivot Scalper";
      case QN_STRAT_TREND_PULLBACK:   return "Trend Pullback ATR";
      case QN_STRAT_PIVOT_SWING:      return "H1 Pivot Swing";
      case QN_STRAT_TREND_DCA:        return "Trend DCA";
      case QN_STRAT_UTBOT_DCA:        return "UT Bot DCA";
      case QN_STRAT_IRON_STOPS:       return "Iron Stops";
      case QN_STRAT_DEMARK_TD:        return "DeMark TD Continuation";
      case QN_STRAT_MM_SWEEP:         return "Market Maker Sweep";
      case QN_STRAT_PIVOT_LEVELS:     return "Pivot & Key Levels";
      case QN_STRAT_MR_PULLBACK:      return "Pullback Mean-Reversion";
      case QN_STRAT_COMBO:            return "Combo (All 5 Strategies)";
      case QN_STRAT_ORB:              return "Opening Range Breakout";
   }
   return "?";
}

bool QN_HasExposure()
{
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      long m = OrderGetInteger(ORDER_MAGIC);
      if(m >= InpMagic && m <= InpMagic + 80) return true;
   }
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      long m = PositionGetInteger(POSITION_MAGIC);
      if(m >= InpMagic && m <= InpMagic + 80) return true;
   }
   return false;
}

//--- cancel every pending order and close every position owned by this EA.
//    Safe to call repeatedly: Exec.mqh applies per-ticket backoff on failures,
//    so a guard-triggered flatten keeps retrying until the book is flat.
void QN_FlattenAll(string reason)
{
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      long m = OrderGetInteger(ORDER_MAGIC);
      if(m < InpMagic || m > InpMagic + 80) continue;
      BL_DeleteOrder(tk);
   }
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      long m = PositionGetInteger(POSITION_MAGIC);
      if(m < InpMagic || m > InpMagic + 80) continue;
      BL_ClosePosition(tk, "QN|" + reason);
   }
}

void QN_GuardUpdate(datetime now, double equity)
{
   datetime dk = (datetime)((long)now / 86400 * 86400);
   if(dk != g_dayKey)
   {
      g_dayKey = dk;
      g_dayStartEq = equity;
      g_dayMinEq = equity;
      g_lockedDay = false;
      g_tradesToday = 0;
   }
   if(equity > g_peakEq) g_peakEq = equity;
   if(equity < g_dayMinEq || g_dayMinEq <= 0.0) g_dayMinEq = equity;
   double dailyLoss = (g_dayStartEq > 0.0) ? 100.0 * (g_dayStartEq - equity) / g_dayStartEq : 0.0;
   double dailyDdNow = (g_dayStartEq > 0.0) ? 100.0 * (g_dayStartEq - g_dayMinEq) / g_dayStartEq : 0.0;
   if(dailyDdNow > g_worstDailyDdPct) g_worstDailyDdPct = dailyDdNow;
   double ddPeak = (g_peakEq > 0.0) ? 100.0 * (g_peakEq - equity) / g_peakEq : 0.0;
   if(ddPeak > g_maxPeakDdPct) g_maxPeakDdPct = ddPeak;
   if(InpDailyLossPct > 0.0 && dailyLoss >= InpDailyLossPct && !g_lockedDay)
   {
      g_lockedDay = true;
      g_lastDashUs = 0;
      PrintFormat("QN GUARD daily loss %.2f%% >= %.2f%% -> flatten & lock day", dailyLoss, InpDailyLossPct);
   }
   if(InpMaxDrawdownPct > 0.0 && ddPeak >= InpMaxDrawdownPct && !g_stopped)
   {
      g_stopped = true;
      g_lastDashUs = 0;
      PrintFormat("QN GUARD max drawdown %.2f%% >= %.2f%% -> flatten & stop", ddPeak, InpMaxDrawdownPct);
   }
   g_blAllowEntries = !(g_lockedDay || g_stopped);
   if(g_blAllowEntries == false && QN_HasExposure()) QN_FlattenAll("guard");
}

void QN_UpdateDash(datetime now, double equity)
{
   QNDashState st;
   st.valid = true;
   st.strategy = QN_StrategyName();
   st.equity = equity;
   st.balance = AccountInfoDouble(ACCOUNT_BALANCE);
   st.dayPnlUsd = equity - g_dayStartEq;
   st.dayPnlPct = (g_dayStartEq > 0.0) ? 100.0 * st.dayPnlUsd / g_dayStartEq : 0.0;
   st.ddTodayPct = (g_dayStartEq > 0.0) ? 100.0 * (g_dayStartEq - equity) / g_dayStartEq : 0.0;
   if(st.ddTodayPct < 0.0) st.ddTodayPct = 0.0;
   int posCnt = 0, pendCnt = 0;
   double floatPnl = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      long m = PositionGetInteger(POSITION_MAGIC);
      if(m < InpMagic || m > InpMagic + 80) continue;
      posCnt++;
      floatPnl += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
   }
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      long m = OrderGetInteger(ORDER_MAGIC);
      if(m < InpMagic || m > InpMagic + 80) continue;
      pendCnt++;
   }
   st.posCount = posCnt;
   st.pendCount = pendCnt;
   st.floatPnl = floatPnl;
   st.tradesToday = g_tradesToday;
   st.spreadPts = (double)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
   st.lotInfo = (InpLotMode == QN_LOT_FIXED) ? StringFormat("fixed %.2f lot", InpFixedLot)
                                             : StringFormat("risk %.2f%%/trade", InpRiskPercent);
   st.currency = AccountInfoString(ACCOUNT_CURRENCY);
   st.serverTime = now;
   st.dailyLimit = InpDailyLossPct;
   st.overallLimit = InpMaxDrawdownPct;
   st.worstDailyDD = g_worstDailyDdPct;
   st.maxPeakDD = g_maxPeakDdPct;
   st.status = "LIVE"; st.statusKind = 0;
   if(g_stopped) { st.status = "STOPPED"; st.statusKind = 2; }
   else if(g_lockedDay) { st.status = "LOCKED"; st.statusKind = 1; }
   g_dash.SetState(st);
   g_dash.PushEquity(equity);
}

int OnInit()
{
   g_blMagic = InpMagic;
   g_blMaxSpreadPts = InpMaxSpreadPoints;
   g_blSlippage = InpSlippagePoints;
   BL_ExecInit();
   g_blFixedMode = (InpLotMode == QN_LOT_FIXED);
   g_blFixedLot = InpFixedLot;
   g_blRiskPct = InpRiskPercent;
   g_qnComboMaxTotal = MathMax(0, InpComboMaxTotal);
   g_qnComboMaxDir = MathMax(0, InpComboMaxDir);
   g_qnMaxPosDM = MathMax(1, InpMaxPosDM);
   g_qnMaxPosMM = MathMax(1, InpMaxPosMM);
   g_qnMaxPosPV = MathMax(1, InpMaxPosPivot);
   g_qnMaxPosIron = MathMax(1, InpMaxPosIron);
   g_qnMaxPosMR = MathMax(1, InpMaxPosMR);
   g_qnMaxPosORB = MathMax(1, InpMaxPosORB);
   g_blAllowEntries = true;

   g_isCore = false;
   g_isTrend = false;
   g_isSwing = false;
   g_isDca = false;
   g_isIron = false;
   g_isDemark = false;
   g_isMaker = false;
   g_isPivot = false;
   g_isMR = false;
   g_isCombo = false;
   g_isOrb = false;
   g_qnComboMode = false;
   BL_UseHoggy = false;
   BL_UseUbs = false;
   switch(InpStrategy)
   {
      case QN_STRAT_BREAKOUT_MATRIX:   BL_SetupGoldAll(); g_isCore = true; break;
      case QN_STRAT_BREAKOUT_DUO:      BL_SetupComboSafe(); g_isCore = true; break;
      case QN_STRAT_H1_PIVOT_SCALPER:  BL_UseHoggy = true; BL_HoggyReset(); break;
      case QN_STRAT_TRIPLE_PIVOT:      BL_UseUbs = true; BL_UbsReset(); break;
      case QN_STRAT_TREND_PULLBACK:    g_isTrend = true; if(!QN_TrendInit()) { Print("QN_INIT_FAIL trend handles"); return INIT_FAILED; } break;
      case QN_STRAT_PIVOT_SWING:       g_isSwing = true; QN_SwingReset(); break;
      case QN_STRAT_TREND_DCA:         g_isDca = true; if(!QN_DcaInit(false)) { Print("QN_INIT_FAIL dca handles"); return INIT_FAILED; } break;
      case QN_STRAT_UTBOT_DCA:         g_isDca = true; if(!QN_DcaInit(true)) { Print("QN_INIT_FAIL utbot dca handles"); return INIT_FAILED; } break;
      case QN_STRAT_IRON_STOPS:        g_isIron = true; if(!QN_IronInit()) { Print("QN_INIT_FAIL iron init"); return INIT_FAILED; } break;
      case QN_STRAT_DEMARK_TD:         g_isDemark = true; if(!QN_DemarInit()) { Print("QN_INIT_FAIL demark init"); return INIT_FAILED; } break;
      case QN_STRAT_MM_SWEEP:          g_isMaker = true; if(!QN_MakerInit()) { Print("QN_INIT_FAIL maker init"); return INIT_FAILED; } break;
      case QN_STRAT_PIVOT_LEVELS:      g_isPivot = true; if(!QN_PivotInit()) { Print("QN_INIT_FAIL pivot init"); return INIT_FAILED; } break;
      case QN_STRAT_MR_PULLBACK:       g_isMR = true; if(!QN_MrInit()) { Print("QN_INIT_FAIL mr init"); return INIT_FAILED; } break;
      case QN_STRAT_ORB:               g_isOrb = true; if(!QN_OrbInit()) { Print("QN_INIT_FAIL orb init"); return INIT_FAILED; } break;
      case QN_STRAT_COMBO:
      {
         g_isCombo = true; g_isDemark = true; g_isMaker = true; g_isPivot = true; g_isIron = true; g_isMR = true;
         if(!QN_DemarInit() || !QN_MakerInit() || !QN_PivotInit() || !QN_IronInit() || !QN_MrInit())
         { Print("QN_INIT_FAIL combo init"); return INIT_FAILED; }
         g_qnComboMode = true;
         break;
      }
   }
   g_dayKey = 0;
   g_peakEq = AccountInfoDouble(ACCOUNT_EQUITY);
   g_dayStartEq = g_peakEq;
   g_lockedDay = false;
   g_stopped = false;
   g_tradesToday = 0;
   g_dayMinEq = 0.0;
   g_worstDailyDdPct = 0.0;
   g_maxPeakDdPct = 0.0;
   g_last15Bucket = -1;
   g_dash.Init(InpShowDashboard);
   g_dashAllowed = InpShowDashboard && CQNDash::AllowedNow();
   g_lastDashUs = 0;
   if(InpShowDashboard || InpShowSignals)
   {
      QN_ApplyChartTheme();
      if(g_themeApplied)
      {
         QN_WatermarkCreate();
         QN_WatermarkPosition();
      }
   }
   QN_FxInit(InpShowSignals);
   g_coreHbNext = TimeCurrent() + QN_CORE_HB_SEC;
   // Live / visual tester: 1 s timer drives the HUD (repaint gated to ~1 Hz real time
   // in OnTimer; no HUD work in OnTick). Non-visual core backtest keeps the original
   // 15 s timer for the core heartbeat; non-visual scalper/trend/swing modes have no timer.
   if(g_dashAllowed || (InpShowSignals && CQNDash::AllowedNow())) EventSetTimer(QN_DASH_TIMER_SEC);
   else if(g_isCore) EventSetTimer(QN_CORE_HB_SEC);
   PrintFormat("QN_INIT version=1.13 strategy=%s lotMode=%s fixedLot=%.2f risk=%.2f%% maxSpread=%d magic=%I64d channels=%d",
               EnumToString(InpStrategy), EnumToString(InpLotMode), InpFixedLot, InpRiskPercent,
               InpMaxSpreadPoints, InpMagic, g_chCount);
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   if(g_isTrend) QN_TrendDeinit();
   if(g_isSwing) QN_SwingDeinit();
   if(g_isDca) QN_DcaDeinit();
   if(g_isIron) QN_IronDeinit();
   if(g_isDemark) QN_DemarDeinit();
   if(g_isMaker) QN_MakerDeinit();
   if(g_isPivot) QN_PivotDeinit();
   if(g_isMR) QN_MrDeinit();
   if(g_isOrb) QN_OrbDeinit();
   g_qnComboMode = false;
   g_dash.Clear();
   QN_FxDeinit();
   QN_WatermarkRemove();
   QN_RestoreChartTheme();
   ChartRedraw(0);
}

//--- Timer (1 s when HUD is visible: live & visual tester; 15 s for non-visual core).
//    - Core heartbeat keeps its ~15 s cadence (sim/time clock).
//    - HUD repaint is gated by REAL elapsed time (~1 Hz, min 900 ms): simulated time in a
//      visual backtest runs 100x+ faster than real time, so gating on server time would
//      repaint at hundreds of Hz and lag the tester. GetMicrosecondCount() advances in real
//      time inside the Strategy Tester (GetTickCount64 is frozen there).
//    - HUD is never touched in OnTick. In non-visual backtest the HUD is fully skipped.
void OnTimer()
{
   datetime now = TimeCurrent();
   if(g_themeApplied) { QN_WatermarkPosition(); QN_EnforceChartLook(); }
   if(!g_dashAllowed) QN_FxRefresh();
   if(g_isCore)
   {
      if(!g_dashAllowed) BL_CoreHeartbeat();
      else if(now >= g_coreHbNext)
      {
         g_coreHbNext = now + QN_CORE_HB_SEC;
         BL_CoreHeartbeat();
      }
   }
   if(!g_dashAllowed) return;
   ulong nowUs = GetMicrosecondCount();
   QN_FxRefresh();
   if(g_dash.CanvasReady())
   {
      if(g_lastDashUs != 0 && (nowUs - g_lastDashUs) < QN_DASH_MIN_REPAINT_US) return;
   }
   else
   {
      // Canvas creation not yet successful (e.g. chart still initializing at test start):
      // retry at most once per 1 s real time, do not consume the repaint budget on failure.
      if(g_lastDashTryUs != 0 && (nowUs - g_lastDashTryUs) < 1000000UL) return;
   }
   g_lastDashTryUs = nowUs;
   QN_UpdateDash(now, AccountInfoDouble(ACCOUNT_EQUITY));
   g_dash.Render();
   if(g_dash.CanvasReady()) g_lastDashUs = nowUs;
}

//--- Minimize / expand button on the HUD
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(id == CHARTEVENT_CHART_CHANGE)
   {
      if(g_themeApplied) { QN_WatermarkPosition(); QN_EnforceChartLook(); ChartRedraw(0); }
      QN_FxRefresh();
      return;
   }
   if(id != CHARTEVENT_OBJECT_CLICK) return;
   if(!g_dash.Enabled() || !CQNDash::AllowedNow()) return;
   if(g_dash.HandleButtonClick(sparam))
   {
      QN_UpdateDash(TimeCurrent(), AccountInfoDouble(ACCOUNT_EQUITY));
      g_dash.Render();
      g_lastDashUs = GetMicrosecondCount();
   }
}

void OnTick()
{
   datetime now = TimeCurrent();
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   QN_GuardUpdate(now, equity);
   BL_VirtManage();

   if(g_isCombo)
   {
      QN_DemarTick(now);
      QN_MakerTick(now);
      QN_PivotTick(now);
      QN_IronTick(now);
      QN_MrTick(now);
   }
   else if(g_isTrend)
   {
      QN_TrendOnTick(now);
   }
   else if(g_isCore)
   {
      BL_CoreTickProtect();
   }
   else if(g_isSwing)
   {
      QN_SwingTick(now);
   }
   else if(g_isDca)
   {
      QN_DcaTick(now);
   }
   else if(g_isIron)
   {
      QN_IronTick(now);
   }
   else if(g_isDemark)
   {
      QN_DemarTick(now);
   }
   else if(g_isMaker)
   {
      QN_MakerTick(now);
   }
   else if(g_isPivot)
   {
      QN_PivotTick(now);
   }
   else if(g_isMR)
   {
      QN_MrTick(now);
   }
   else if(g_isOrb)
   {
      QN_OrbTick(now);
   }
   else
   {
      BL_ScalpTick(now);
   }
   // UI/signal overlay last: throttled, never blocks or alters trading logic
   QN_FxRefresh();
}

void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
{
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD) return;
   if(!HistoryDealSelect(trans.deal)) return;
   long magic = HistoryDealGetInteger(trans.deal, DEAL_MAGIC);
   if(magic < InpMagic || magic > InpMagic + 80) return;
   long entry = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
   if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_OUT_BY || entry == DEAL_ENTRY_INOUT)
      g_tradesToday++;
   else if(entry == DEAL_ENTRY_IN)
      QN_FxOnDeal(trans.deal);
}
