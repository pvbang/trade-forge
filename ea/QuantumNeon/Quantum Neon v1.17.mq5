//+------------------------------------------------------------------+
//| Quantum Neon v1.17.mq5 - Quantum Neon EA v1.17 (XAUUSD, MT5)     |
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
#property version   "1.17"
#property strict
#property description "Quantum Neon v1.17 - lightweight multi-strategy EA with live-scalper execution (350ms server-first trailing, event-driven fill protection, immediate urgent-close retry, deferred GV persistence, zero-stall UI) and native MT5 news filter."

enum ENUM_QN_STRATEGY
{
   QN_STRAT_H1_PIVOT_SCALPER = 0, // H1 Pivot Scalper (default)
   QN_STRAT_TRIPLE_PIVOT     = 1, // Triple Pivot Scalper (H1/M30)
   QN_STRAT_BREAKOUT_MATRIX  = 2, // Breakout Matrix (6 ch + F90)
   QN_STRAT_BREAKOUT_DUO     = 3, // Breakout Duo (2 + 2 F90)
   QN_STRAT_TREND_PULLBACK   = 4, // Trend Pullback ATR (H1/M15)
   QN_STRAT_PIVOT_SWING      = 5, // H1 Pivot Swing (filtered)
   QN_STRAT_TREND_DCA        = 6, // Trend DCA (M15 basket)
   QN_STRAT_UTBOT_DCA        = 7, // UT Bot DCA (chart TF)
   QN_STRAT_IRON_STOPS       = 8, // Iron Stops (M30 schedule)
   QN_STRAT_DEMARK_TD        = 9, // DeMark TD Continuation
   QN_STRAT_MM_SWEEP         = 10, // Market Maker Sweep (3 pools)
   QN_STRAT_PIVOT_LEVELS     = 11, // Pivot & Key Levels (H1)
   QN_STRAT_MR_PULLBACK      = 12, // Pullback Mean-Reversion
   QN_STRAT_COMBO            = 13, // Combo (DeMark+MM+PV+Iron+MR)
   QN_STRAT_ORB              = 14  // Opening Range Breakout
};

enum ENUM_QN_LOT_MODE
{
   QN_LOT_FIXED = 0, // Fixed lot
   QN_LOT_RISK  = 1  // Risk % of equity per trade
};

enum ENUM_QN_NEWS_IMPACT
{
   QN_NEWS_HIGH_ONLY   = 0, // High impact only (CPI, NFP, FOMC, GDP...)
   QN_NEWS_HIGH_MEDIUM = 1  // High + Medium impact
};

input group "=== STRATEGY ==="
input ENUM_QN_STRATEGY InpStrategy = QN_STRAT_H1_PIVOT_SCALPER; // Strategy
input group "=== LOT & RISK ==="
input ENUM_QN_LOT_MODE InpLotMode = QN_LOT_RISK; // Lot sizing mode
input double InpFixedLot = 0.01; // Fixed lot (Lot mode = Fixed)
input double InpRiskPercent = 0.5; // Risk per trade % (Lot mode = Risk %)
input group "=== PROP FIRM GUARD ==="
input double InpDailyLossPct = 0.0; // Daily loss % (0 = off) - close all & lock until next day
input double InpMaxDrawdownPct = 0.0; // Max loss % from peak equity (0 = off) - close all & stop
input group "=== POSITION LIMIT ==="
input int InpMaxTotalPos = 0; // Max total open positions of whole EA at once (0 = unlimited)
input bool InpAllowOverlap = false; // Allow overlapping / same-price stacked orders (false = block stacking)
input group "=== NEWS FILTER ==="
input bool InpNewsFilter = true; // Enable native MT5 news filter (pause entries & cancel pendings near news)
input ENUM_QN_NEWS_IMPACT InpNewsImpact = QN_NEWS_HIGH_ONLY; // News impact level
input int InpNewsBeforeMin = 30; // Minutes before news to pause trading
input int InpNewsAfterMin = 30; // Minutes after news to resume trading
input group "=== EXECUTION ==="
input int InpMaxSpreadPoints = 300; // Max spread (points)
input int InpSlippagePoints = 50; // Max slippage (points)
input long InpMagic = 909; // Base magic number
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
bool     g_guardLoaded = false;
bool     g_guardDirty = false;
int      g_tradesToday = 0;
int      g_winsToday = 0, g_lossesToday = 0;
double   g_acctClosedPnl = 0.0;   // account-wide closed trade P&L (all symbols/EAs)
double   g_acctNetFunding = 0.0;  // deposits/withdrawals/credit for return % base
double   g_dayMinEq = 0.0;
double   g_worstDailyDdPct = 0.0;
double   g_maxPeakDdPct = 0.0;
bool     g_dashAllowed = false;
bool     g_dashForceRender = false;
bool     g_uiTurnDash  = false;
ulong    g_lastDashUs = 0;   // real-time (microseconds) of last successful HUD repaint
ulong    g_lastDashTryUs = 0;
ulong    g_lastFxUs = 0;
ulong    g_lastTickUs = 0;
ulong    g_tickSecStartUs = 0;
int      g_ticksCurSec = 0;
int      g_ticksLastSec = 0;
datetime g_coreHbNext = 0;
#define QN_DASH_TIMER_SEC       1
#define QN_CORE_HB_SEC          15
#define QN_DASH_MIN_REPAINT_US  900000UL    // ~1 Hz HUD refresh in Visual Tester
#define QN_UI_LIVE_FLAT_US      1500000UL   // 1.5 s calm refresh when flat in live
#define QN_UI_LIVE_OPEN_US      3000000UL   // 3.0 s minimal refresh when exposure open in live
#define QN_UI_POST_ORDER_US     2000000UL   // 2.0 s UI pause after any order/deal activity
#define QN_UI_MAX_DEFER_US      15000000UL  // 15 s anti-starvation ceiling (only when no order in flight)

//--- neon chart theme (applied once at init; restored on deinit)
bool  g_themeApplied = false;
long  g_origBg = 0, g_origFg = 0, g_origGrid = 0, g_origUp = 0, g_origDn = 0;
long  g_origLine = 0, g_origBull = 0, g_origBear = 0, g_origAsk = 0, g_origBid = 0;
long  g_origLast = 0, g_origStop = 0, g_origVol = 0;
long  g_origShowAsk = 1, g_origShowBid = 1, g_origShowOhlc = 1, g_origShowPsep = 1;
long  g_origShowHist = 1, g_origShowLevels = 1, g_origShowGrid = 1, g_origShowDescr = 0;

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

   // Deep slate canvas, soft grid, classic green/red candles (border = body), cyan/pink quotes
   ChartSetInteger(0, CHART_COLOR_BACKGROUND,    QN_Rgb(0x0A0E18));
   ChartSetInteger(0, CHART_COLOR_FOREGROUND,    QN_Rgb(0x8794AE));
   ChartSetInteger(0, CHART_COLOR_GRID,          QN_Rgb(0x131A2A));
   ChartSetInteger(0, CHART_COLOR_CHART_UP,      QN_Rgb(0x22C55E));
   ChartSetInteger(0, CHART_COLOR_CHART_DOWN,    QN_Rgb(0xEF4444));
   ChartSetInteger(0, CHART_COLOR_CHART_LINE,    QN_Rgb(0x22D3EE));
   ChartSetInteger(0, CHART_COLOR_CANDLE_BULL,   QN_Rgb(0x22C55E));
   ChartSetInteger(0, CHART_COLOR_CANDLE_BEAR,   QN_Rgb(0xEF4444));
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
      BL_DeleteOrder(tk, true);
   }
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      long m = PositionGetInteger(POSITION_MAGIC);
      if(m < InpMagic || m > InpMagic + 80) continue;
      BL_ClosePosition(tk, "QN|" + reason, true, true);
   }
}

double QN_DealNet(const ulong deal)
{
   return HistoryDealGetDouble(deal, DEAL_PROFIT) + HistoryDealGetDouble(deal, DEAL_SWAP)
        + HistoryDealGetDouble(deal, DEAL_COMMISSION) + HistoryDealGetDouble(deal, DEAL_FEE);
}

// Initial scan of account history so TOTAL P&L covers every trade on the account
// (not just the current session/EA). Runs once at init only when the HUD is live.
void QN_AccountPnlInit()
{
   g_acctClosedPnl = 0.0;
   g_acctNetFunding = 0.0;
   if(!HistorySelect(0, TimeCurrent())) return;
   int total = HistoryDealsTotal();
   for(int i = 0; i < total; i++)
   {
      ulong d = HistoryDealGetTicket(i);
      if(d == 0) continue;
      ENUM_DEAL_TYPE dt = (ENUM_DEAL_TYPE)HistoryDealGetInteger(d, DEAL_TYPE);
      if(dt == DEAL_TYPE_BUY || dt == DEAL_TYPE_SELL)
         g_acctClosedPnl += QN_DealNet(d);
      else if(dt == DEAL_TYPE_BALANCE || dt == DEAL_TYPE_CREDIT || dt == DEAL_TYPE_BONUS)
         g_acctNetFunding += HistoryDealGetDouble(d, DEAL_PROFIT);
   }
}

void QN_AccountPnlOnDeal(const ulong deal)
{
   if(!HistoryDealSelect(deal)) return;
   ENUM_DEAL_TYPE dt = (ENUM_DEAL_TYPE)HistoryDealGetInteger(deal, DEAL_TYPE);
   if(dt == DEAL_TYPE_BUY || dt == DEAL_TYPE_SELL)
      g_acctClosedPnl += QN_DealNet(deal);
   else if(dt == DEAL_TYPE_BALANCE || dt == DEAL_TYPE_CREDIT || dt == DEAL_TYPE_BONUS)
      g_acctNetFunding += HistoryDealGetDouble(deal, DEAL_PROFIT);
}

//--- live Prop-Firm Guard persistence across VPS/terminal restarts (skipped in Tester)
string QN_GuardKey(string suffix)
{
   return StringFormat("QN_PG_%I64d_%I64d_%s", AccountInfoInteger(ACCOUNT_LOGIN), InpMagic, suffix);
}

void QN_GuardSave()
{
   if(MQLInfoInteger(MQL_TESTER)) return;
   if(InpDailyLossPct <= 0.0 && InpMaxDrawdownPct <= 0.0) return;
   GlobalVariableSet(QN_GuardKey("DK"), (double)g_dayKey);
   GlobalVariableSet(QN_GuardKey("DS"), g_dayStartEq);
   GlobalVariableSet(QN_GuardKey("PK"), g_peakEq);
   GlobalVariableSet(QN_GuardKey("LK"), g_lockedDay ? 1.0 : 0.0);
   GlobalVariableSet(QN_GuardKey("ST"), g_stopped ? 1.0 : 0.0);
}

void QN_GuardLoad(datetime now, double equity)
{
   if(MQLInfoInteger(MQL_TESTER)) { g_guardLoaded = true; return; }
   if(InpDailyLossPct <= 0.0 && InpMaxDrawdownPct <= 0.0) { g_guardLoaded = true; return; }
   if(!TerminalInfoInteger(TERMINAL_CONNECTED)) return;
   g_guardLoaded = true;
   string kDk = QN_GuardKey("DK");
   string kDs = QN_GuardKey("DS");
   string kPk = QN_GuardKey("PK");
   string kLk = QN_GuardKey("LK");
   string kSt = QN_GuardKey("ST");
   datetime todayKey = (datetime)((long)now / 86400 * 86400);
   if(GlobalVariableCheck(kPk))
   {
      double savedPk = GlobalVariableGet(kPk);
      if(savedPk > g_peakEq) g_peakEq = savedPk;
   }
   if(GlobalVariableCheck(kSt) && GlobalVariableGet(kSt) >= 0.5)
      g_stopped = true;
   if(GlobalVariableCheck(kDk) && (datetime)GlobalVariableGet(kDk) == todayKey)
   {
      g_dayKey = todayKey;
      if(GlobalVariableCheck(kDs))
      {
         double savedDs = GlobalVariableGet(kDs);
         if(savedDs > 0.0) { g_dayStartEq = savedDs; g_dayMinEq = MathMin(savedDs, equity); }
      }
      if(GlobalVariableCheck(kLk) && GlobalVariableGet(kLk) >= 0.5)
         g_lockedDay = true;
   }
   g_blAllowEntries = !(g_lockedDay || g_stopped);
}

void QN_GuardUpdate(datetime now, double equity)
{
   if(!g_guardLoaded)
   {
      QN_GuardLoad(now, equity);
      if(!g_guardLoaded) return; // wait for broker connection before initializing/overwriting GVs
   }
   bool urgentSave = false;
   datetime dk = (datetime)((long)now / 86400 * 86400);
   if(dk != g_dayKey)
   {
      g_dayKey = dk;
      g_dayStartEq = equity;
      g_dayMinEq = equity;
      g_lockedDay = false;
      g_tradesToday = 0;
      g_winsToday = 0;
      g_lossesToday = 0;
      urgentSave = true;
   }
   if(equity > g_peakEq)
   {
      if(g_peakEq <= 0.0 || (equity - g_peakEq) / g_peakEq >= 0.001) g_guardDirty = true;
      g_peakEq = equity;
   }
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
      urgentSave = true;
      PrintFormat("QN GUARD daily loss %.2f%% >= %.2f%% -> flatten & lock day", dailyLoss, InpDailyLossPct);
   }
   if(InpMaxDrawdownPct > 0.0 && ddPeak >= InpMaxDrawdownPct && !g_stopped)
   {
      g_stopped = true;
      g_lastDashUs = 0;
      urgentSave = true;
      PrintFormat("QN GUARD max drawdown %.2f%% >= %.2f%% -> flatten & stop", ddPeak, InpMaxDrawdownPct);
   }
   if(urgentSave) { QN_GuardSave(); g_guardDirty = false; }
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
   // Account-wide total P&L: all closed trades (any symbol/EA) + current floating P&L
   st.totalPnlUsd = g_acctClosedPnl + (equity - st.balance);
   double refCap = g_acctNetFunding;
   if(refCap <= 0.0) refCap = equity - st.totalPnlUsd;
   st.totalPnlPct = (refCap > 0.0) ? 100.0 * st.totalPnlUsd / refCap : 0.0;
   st.freeMargin = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   st.winsToday = g_winsToday;
   st.lossesToday = g_lossesToday;
   int posCnt = 0, pendCnt = 0;
   double floatPnl = 0.0, openLots = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      long m = PositionGetInteger(POSITION_MAGIC);
      if(m < InpMagic || m > InpMagic + 80) continue;
      posCnt++;
      floatPnl += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      openLots += PositionGetDouble(POSITION_VOLUME);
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
   st.openLots = openLots;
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
   else if(BL_NewsBlocked(now)) { st.status = "NEWS"; st.statusKind = 1; }
   g_dash.SetState(st);
   g_dash.PushEquity(equity);
}

int OnInit()
{
   g_blMagic = InpMagic;
   g_blMaxSpreadPts = InpMaxSpreadPoints;
   g_blSlippage = InpSlippagePoints;
   BL_ExecInit();
   BL_NewsInit(InpNewsFilter, (int)InpNewsImpact, InpNewsBeforeMin, InpNewsAfterMin);
   g_blFixedMode = (InpLotMode == QN_LOT_FIXED);
   g_blFixedLot = InpFixedLot;
   g_blRiskPct = InpRiskPercent;
   g_blMaxTotalPos = MathMax(0, InpMaxTotalPos);
   g_blAllowOverlap = InpAllowOverlap;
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
         break;
      }
   }
   g_dayKey = 0;
   g_peakEq = AccountInfoDouble(ACCOUNT_EQUITY);
   g_dayStartEq = g_peakEq;
   g_dayMinEq = g_peakEq;
   g_lockedDay = false;
   g_stopped = false;
   g_guardLoaded = false;
   g_guardDirty = false;
   g_dashForceRender = false;
   QN_GuardLoad(TimeCurrent(), g_peakEq);
   g_tradesToday = 0;
   g_winsToday = 0;
   g_lossesToday = 0;
   g_worstDailyDdPct = 0.0;
   g_maxPeakDdPct = 0.0;
   g_last15Bucket = -1;
   g_dash.Init(InpShowDashboard);
   g_dashAllowed = InpShowDashboard && CQNDash::AllowedNow();
   if(g_dashAllowed) QN_AccountPnlInit();
   g_lastDashUs = 0;
   g_lastDashTryUs = 0;
   g_lastFxUs = 0;
   g_lastTickUs = 0;
   g_tickSecStartUs = 0;
   g_ticksCurSec = 0;
   g_ticksLastSec = 0;
   if(InpShowDashboard || InpShowSignals) QN_ApplyChartTheme();
   QN_FxInit(InpShowSignals);
   g_coreHbNext = TimeCurrent() + QN_CORE_HB_SEC;
   // Live: always run lightweight 1 s maintenance timer (even when UI off) so deferred
   // Virtual-SL/Guard persistence, staleness clears, and idle News refreshes run off OnTick.
   // Visual tester: 1 s timer drives HUD/Signals. Non-visual tester: 15 s core heartbeat only.
   if(!MQLInfoInteger(MQL_TESTER)) EventSetTimer(QN_DASH_TIMER_SEC);
   else if(g_dashAllowed || (InpShowSignals && CQNDash::AllowedNow())) EventSetTimer(QN_DASH_TIMER_SEC);
   else if(g_isCore) EventSetTimer(QN_CORE_HB_SEC);
   PrintFormat("QN_INIT version=1.17 strategy=%s lotMode=%s fixedLot=%.2f risk=%.2f%% maxSpread=%d magic=%I64d channels=%d allowOverlap=%d hedging=%d news=%d(%d/%dm)",
               EnumToString(InpStrategy), EnumToString(InpLotMode), InpFixedLot, InpRiskPercent,
               InpMaxSpreadPoints, InpMagic, g_chCount, InpAllowOverlap ? 1 : 0, g_blIsHedging ? 1 : 0,
               InpNewsFilter ? 1 : 0, InpNewsBeforeMin, InpNewsAfterMin);
   if(!g_blIsHedging && (BL_UseHoggy || BL_UseUbs || g_isCore || g_isCombo))
      Print("QN WARN Netting account detected: multi-slot strategies require Hedging for independent per-slot SL/trailing; limiting to 1 active order/position per direction.");
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   BL_VirtFlushPersist();
   if(g_guardDirty) { QN_GuardSave(); g_guardDirty = false; }
   if(g_isTrend) QN_TrendDeinit();
   if(g_isSwing) QN_SwingDeinit();
   if(g_isDca) QN_DcaDeinit();
   if(g_isIron) QN_IronDeinit();
   if(g_isDemark) QN_DemarDeinit();
   if(g_isMaker) QN_MakerDeinit();
   if(g_isPivot) QN_PivotDeinit();
   if(g_isMR) QN_MrDeinit();
   if(g_isOrb) QN_OrbDeinit();
   g_dash.Clear();
   QN_FxDeinit();
   QN_RestoreChartTheme();
   ChartRedraw(0);
}

void QN_TickRateUpdate(ulong nowUs, bool isTick)
{
   if(g_tickSecStartUs == 0)
   {
      g_tickSecStartUs = nowUs;
      g_ticksCurSec = isTick ? 1 : 0;
      g_ticksLastSec = 0;
      return;
   }
   ulong elapsed = nowUs - g_tickSecStartUs;
   if(elapsed >= 2000000UL)
   {
      g_ticksLastSec = 0;
      g_ticksCurSec = isTick ? 1 : 0;
      g_tickSecStartUs = nowUs;
   }
   else if(elapsed >= 1000000UL)
   {
      g_ticksLastSec = g_ticksCurSec;
      g_ticksCurSec = isTick ? 1 : 0;
      g_tickSecStartUs = nowUs;
   }
   else if(isTick)
   {
      g_ticksCurSec++;
   }
   g_blTickBurst = (g_ticksCurSec >= 10 || g_ticksLastSec >= 15);
}

// Trading-priority UI gate: skip ALL HUD/SignalFx work in live mode whenever orders are
// in-flight, recently executed, imminently triggering, Virtual SL active, or during tick bursts.
// Hard deferrals (in-flight, post-order, trade imminent, active Virtual SL) are NEVER bypassed.
bool QN_UiShouldDefer(ulong nowUs)
{
   if(MQLInfoInteger(MQL_TESTER)) return false;
   if(BL_HasAsyncInFlight(nowUs)) return true;
   if(g_blLastOrderActUs != 0 && (nowUs - g_blLastOrderActUs) < QN_UI_POST_ORDER_US) return true;
   if(g_blTradeImminent || BL_HasActiveVirt()) return true;
   bool softBusy = (g_ticksCurSec >= 15 || g_ticksLastSec >= 20);
   if(!softBusy) return false;
   if(g_dashAllowed && !g_dash.CanvasReady()) return false;
   ulong lastUiUs = MathMax(g_lastDashUs, g_lastFxUs);
   if(lastUiUs != 0 && (nowUs - lastUiUs) >= QN_UI_MAX_DEFER_US) return false;
   return true;
}

//--- Timer (1 s when HUD/Signals visible: live & visual tester; 15 s for non-visual core).
//    - Core heartbeat ALWAYS runs on schedule (trading logic, never deferred).
//    - HUD & SignalFx run ONLY here (ZERO UI work in OnTick) and yield completely whenever
//      trading is busy, imminent, or bursting; alternate when exposure is open to halve stall.
void OnTimer()
{
   datetime now = TimeCurrent();
   if(g_isCore)
   {
      if(MQLInfoInteger(MQL_TESTER) && !g_dashAllowed && !g_fxActive) BL_CoreHeartbeat();
      else if(now >= g_coreHbNext)
      {
         g_coreHbNext = now + QN_CORE_HB_SEC;
         BL_CoreHeartbeat();
      }
   }
   ulong nowUs = GetMicrosecondCount();
   QN_TickRateUpdate(nowUs, false);
   if(g_lastTickUs != 0 && (nowUs - g_lastTickUs) >= 1500000UL) g_blTradeImminent = false;
   if(!BL_HasAsyncInFlight(nowUs) && !g_blTradeImminent && !g_blTickBurst)
   {
      if(g_virtPersistDirty) BL_VirtFlushPersist();
      if(g_guardDirty) { QN_GuardSave(); g_guardDirty = false; }
   }
   if(g_newsEnabled && !g_newsTesterSkipped && now >= g_newsNextRefresh) BL_NewsRefresh(now, false);
   if(!g_dashAllowed && !g_fxActive) return;
   if(QN_UiShouldDefer(nowUs)) return;

   if(g_themeApplied) QN_EnforceChartLook();

   if(g_dashForceRender)
   {
      g_dashForceRender = false;
      if(g_dashAllowed)
      {
         QN_UpdateDash(now, AccountInfoDouble(ACCOUNT_EQUITY));
         g_dash.Render(true);
         g_lastDashUs = nowUs;
      }
      if(g_fxActive) { QN_FxRefresh(true); g_lastFxUs = nowUs; }
      ChartRedraw(0);
      return;
   }

   bool isLive = !MQLInfoInteger(MQL_TESTER);
   bool hasExp = isLive ? QN_HasExposure() : false;
   ulong minGapUs = QN_DASH_MIN_REPAINT_US;
   if(isLive) minGapUs = hasExp ? QN_UI_LIVE_OPEN_US : QN_UI_LIVE_FLAT_US;

   bool runFx   = (!hasExp || !g_dashAllowed || !g_uiTurnDash);
   bool runDash = (!hasExp || !g_fxActive    ||  g_uiTurnDash);
   if(hasExp && g_dashAllowed && g_fxActive) g_uiTurnDash = !g_uiTurnDash;

   bool fxDirty = false;
   if(runFx && g_fxActive && (g_fxChartDirty || g_lastFxUs == 0 || (nowUs - g_lastFxUs) >= minGapUs))
   {
      fxDirty = QN_FxRefresh(g_fxChartDirty);
      g_lastFxUs = nowUs;
   }

   bool dashDirty = false;
   if(runDash && g_dashAllowed)
   {
      bool dashDue = false;
      if(g_dash.CanvasReady())
         dashDue = (g_lastDashUs == 0 || (nowUs - g_lastDashUs) >= minGapUs);
      else
         dashDue = (g_lastDashTryUs == 0 || (nowUs - g_lastDashTryUs) >= 1000000UL);

      if(dashDue)
      {
         g_lastDashTryUs = nowUs;
         QN_UpdateDash(now, AccountInfoDouble(ACCOUNT_EQUITY));
         dashDirty = g_dash.Render(false);
         if(g_dash.CanvasReady()) g_lastDashUs = nowUs;
      }
   }
   if(dashDirty || fxDirty) ChartRedraw(0);
}

//--- Minimize / expand button on the HUD; defer chart-change redraws to OnTimer
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(id == CHARTEVENT_CHART_CHANGE)
   {
      g_fxChartDirty = true;
      return;
   }
   if(id != CHARTEVENT_OBJECT_CLICK) return;
   if(!g_dash.Enabled() || !CQNDash::AllowedNow()) return;
   if(g_dash.HandleButtonClick(sparam))
   {
      ulong nowUs = GetMicrosecondCount();
      if(QN_UiShouldDefer(nowUs))
      {
         g_dashForceRender = true;
         return;
      }
      QN_UpdateDash(TimeCurrent(), AccountInfoDouble(ACCOUNT_EQUITY));
      g_dash.Render(true);
      g_lastDashUs = nowUs;
      if(g_fxActive) { QN_FxRefresh(true); g_lastFxUs = nowUs; }
      ChartRedraw(0);
   }
}

void OnTick()
{
   ulong nowUs = GetMicrosecondCount();
   g_lastTickUs = nowUs;
   QN_TickRateUpdate(nowUs, true);
   g_blTradeImminent = false;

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
   // Non-urgent pending-margin trimming & news refresh AFTER all strategy & protection logic
   BL_TrimExcessPendingMargin(now);
   if(g_newsEnabled && !g_newsTesterSkipped && now >= g_newsNextRefresh)
      BL_NewsRefresh(now, false);
}

void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
{
   BL_OnTradeTransaction(trans, request, result);
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD) return;
   if(!HistoryDealSelect(trans.deal)) return;
   if(g_dashAllowed) QN_AccountPnlOnDeal(trans.deal);
   if(HistoryDealGetString(trans.deal, DEAL_SYMBOL) != _Symbol) return;
   long magic = HistoryDealGetInteger(trans.deal, DEAL_MAGIC);
   if(magic < InpMagic || magic > InpMagic + 80) return;
   long entry = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
   if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_OUT_BY || entry == DEAL_ENTRY_INOUT)
   {
      g_tradesToday++;
      if(g_dashAllowed)
      {
         double netPnl = QN_DealNet(trans.deal);
         if(netPnl >= 0.0) g_winsToday++; else g_lossesToday++;
      }
   }
   else if(entry == DEAL_ENTRY_IN)
   {
      if(BL_UseHoggy) BL_HoggyOnFillDeal(trans.deal);
      QN_FxOnDeal(trans.deal);
   }
}
