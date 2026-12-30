//+------------------------------------------------------------------+
//| Quantum Neon v1.26.mq5 - Quantum Neon EA v1.26 (Multi-Asset MT5) |
//| Production multi-strategy EA featuring 20 curated engines        |
//| organized into 6 transparent operating groups (Enum 0..19):      |
//|  Group 1 — [HYBRID] High-WR + High-RR (0, default):              |
//|   0: [HYBRID] Apex Hybrid (Penta + 0.5x Sniper Trio) (default)   |
//|  Group 2 — [FLAGSHIP] Intraday High-WR (1..6):                   |
//|   1: [FLAGSHIP] Penta - All-5 High-WR Core                       |
//|   2: [FLAGSHIP] Trio - Core 3-Engine Balanced                    |
//|   3: [FLAGSHIP] ComboSafe Clean (Core 3ch)                       |
//|   4: [FLAGSHIP] HiWR v2 (Core 2ch, Low DD)                       |
//|   5: [FLAGSHIP] Reaper Safe (Multi-Pivot H1)                     |
//|   6: [FLAGSHIP] Titan H1 Breakout (% Price)                      |
//|  Group 3 — [SNIPER] High-R:R Convex (7..8):                      |
//|   7: [SNIPER] Convex Penta (5-Engine High-RR)                    |
//|   8: [SNIPER] Convex Trio (3-Engine Balanced)                    |
//|  Group 4 — [ATR-ADAPT] Volatility-Adaptive (9..10):              |
//|   9: [ATR-ADAPT] UBS-ATR Strict (6/6 Yrs, Low DD)                |
//|  10: [ATR-ADAPT] UBS-ATR Active (Soft250, Zero Drought)          |
//|  Group 5 — [SWING / MULTI] Long-Hold & Multi-Asset (11..15):     |
//|  11: [SWING] Iron Stops (XAU London Close, High-RR)              |
//|  12: [SWING] Trend Pullback ATR (XAU H1/M15)                     |
//|  13: [MULTI] US Index D1 RSI(2) MR (USTEC/US500/US30)            |
//|  14: [MULTI] Crypto H4 Donchian CTA (BTCUSD)                     |
//|  15: [MULTI] Global D1 Donchian CTA (USTEC/BTCUSD)               |
//|  Group 6 — [LEGACY / SCALP!] Legacy & Ultra-Short Scalping(16..19)|
//|  16: [LEGACY] Breakout Duo (2+2 F90)                             |
//|  17: [LEGACY] Breakout Matrix (6ch+F90, High DD)                 |
//|  18: [SCALP!] H1 Pivot Scalper (Avg 1m, Ping <5ms)               |
//|  19: [SCALP!] Triple Pivot Scalper (Avg 47s, Ping <5ms)          |
//| Hardened Live-VPS execution, Algorithmic All-Year HolidayGuard,  |
//| Global BE+-aware PortfolioRiskCap, native MT5 news filter, HUD.  |
//+------------------------------------------------------------------+
#property copyright "TradeForge"
#property version   "1.26"
#property strict
#property description "Quantum Neon v1.26 - Hardened Low-Latency Multi-Asset & Sniper Convex EA (Enum 0 = Apex Hybrid default, 20 curated strategies in 6 groups, Algorithmic All-Year HolidayGuard, Hard Same-Dir Trade-Idea Risk Cap, FTMO CE(S)T Guard, Single-Pass OnTick)."

enum ENUM_QN_STRATEGY
{
   QN_STRAT_APEX_HYBRID         = 0,  // [HYBRID] Apex Hybrid (Penta + 0.5x Sniper Trio) (default)
   QN_STRAT_FLAGSHIP_PENTA      = 1,  // [FLAGSHIP] Penta - All-5 High-WR Core
   QN_STRAT_FLAGSHIP_TRIO       = 2,  // [FLAGSHIP] Trio - Core 3-Engine Balanced
   QN_STRAT_COMBO_SAFE          = 3,  // [FLAGSHIP] ComboSafe Clean (Core 3ch)
   QN_STRAT_HIWR_V2             = 4,  // [FLAGSHIP] HiWR v2 (Core 2ch, Low DD)
   QN_STRAT_REAPER_SAFE         = 5,  // [FLAGSHIP] Reaper Safe (Multi-Pivot H1)
   QN_STRAT_TITAN_H1            = 6,  // [FLAGSHIP] Titan H1 Breakout (% Price)
   QN_STRAT_SNIPER_CONVEX_PENTA = 7,  // [SNIPER] Convex Penta (5-Engine High-RR)
   QN_STRAT_SNIPER_CONVEX_TRIO  = 8,  // [SNIPER] Convex Trio (3-Engine Balanced)
   QN_STRAT_UBS_STRICT          = 9,  // [ATR-ADAPT] UBS-ATR Strict (6/6 Yrs, Low DD)
   QN_STRAT_UBS_ACTIVE          = 10, // [ATR-ADAPT] UBS-ATR Active (Soft250, Zero Drought)
   QN_STRAT_IRON_STOPS          = 11, // [SWING] Iron Stops (XAU London Close, High-RR)
   QN_STRAT_TREND_PULLBACK      = 12, // [SWING] Trend Pullback ATR (XAU H1/M15)
   QN_STRAT_IDX_MR_RSI2         = 13, // [MULTI] US Index D1 RSI(2) MR (USTEC/US500/US30)
   QN_STRAT_CRYPTO_H4_CTA       = 14, // [MULTI] Crypto H4 Donchian CTA (BTCUSD)
   QN_STRAT_GLOBAL_D1_CTA       = 15, // [MULTI] Global D1 Donchian CTA (USTEC/BTCUSD)
   QN_STRAT_BREAKOUT_DUO        = 16, // [LEGACY] Breakout Duo (2+2 F90)
   QN_STRAT_BREAKOUT_MATRIX     = 17, // [LEGACY] Breakout Matrix (6ch+F90, High DD)
   QN_STRAT_H1_PIVOT_SCALPER    = 18, // [SCALP!] H1 Pivot Scalper (Avg 1m, Ping <5ms)
   QN_STRAT_TRIPLE_PIVOT        = 19  // [SCALP!] Triple Pivot Scalper (Avg 47s, Ping <5ms)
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

enum ENUM_QN_TESTER_GMT
{
   QN_TESTER_GMT_VANTAGE_DST = 0, // Vantage / IC (UTC+2/+3 US DST)
   QN_TESTER_GMT_UTC0        = 1  // Exness (UTC+0 No DST)
};

input group "=== STRATEGY ==="
input ENUM_QN_STRATEGY InpStrategy = QN_STRAT_APEX_HYBRID; // Strategy
input group "=== LOT & RISK ==="
input ENUM_QN_LOT_MODE InpLotMode = QN_LOT_RISK; // Lot sizing mode
input double InpFixedLot = 0.01; // Fixed lot (Lot mode = Fixed)
input double InpRiskPercent = 1.0; // Risk per trade % (Lot mode = Risk %)
input group "=== PROP FIRM GUARD ==="
input double InpDailyLossPct = 0.0; // Daily loss % (0 = off) - close all & lock until next day
input double InpMaxDrawdownPct = 0.0; // Max loss % from peak equity (0 = off) - close all & stop
input bool InpWeekendClose = false; // Close all & pause entries before weekend (FTMO Standard)
input bool InpHolidayGuard = true; // Algorithmic annual US/CME holiday & early-close guard (0 hardcode)
input group "=== POSITION LIMIT ==="
input int InpMaxTotalPos = 0; // Max total open positions of whole EA at once (0 = unlimited)
input bool InpAllowOverlap = true; // Allow overlapping / same-price stacked orders (false = block stacking)
input double InpPortfolioRiskCap = 0.0; // Max concurrent portfolio risk in R (0 = off)
input bool InpGlobalRiskCap = false; // Share RiskCap across ALL symbols/charts (multi-pair mode)
input double InpMaxSameDirRiskPct = 0.0; // Max same-direction Open(non-BE)+Pending risk % (0 = off, e.g. 0.85 FTMO Funded)
input group "=== NEWS FILTER ==="
input bool InpNewsFilter = true; // Enable native MT5 news filter (pause entries & cancel pendings near news)
input ENUM_QN_NEWS_IMPACT InpNewsImpact = QN_NEWS_HIGH_ONLY; // News impact level
input int InpNewsBeforeMin = 30; // Minutes before news to pause trading
input int InpNewsAfterMin = 30; // Minutes after news to resume trading
input group "=== EXECUTION ==="
input ENUM_QN_TESTER_GMT InpTesterGmt = QN_TESTER_GMT_VANTAGE_DST; // Strategy Tester broker GMT (Live auto-detects)
input int InpMaxSpreadPoints = 300; // Max spread (points)
input int InpSlippagePoints = 50; // Max slippage (points)
input long InpMagic = 909; // Base magic number
input group "=== DASHBOARD ==="
input bool InpShowDashboard = true; // Show dashboard (live & visual tester only)
input bool InpShowSignals = true; // Draw strategy signals on chart (live & visual tester only)

#include "Exec.mqh"
#include "StratUtil.mqh"
#include "CoreEngine.mqh"
#include "ScalpEngine.mqh"
#include "TrendEngine.mqh"
#include "IronEngine.mqh"
#include "UbsAtrEngine.mqh"
#include "TitanEngine.mqh"
#include "ReaperEngine.mqh"
#include "MultiAssetEngine.mqh"
#include "SniperConvexEngine.mqh"
#include "Dash.mqh"
#include "SignalFx.mqh"

CQNDash  g_dash;
bool     g_isTrio    = false;
bool     g_isCore    = false;
bool     g_isReaper  = false;
bool     g_isTitan   = false;
bool     g_isUbsAtr  = false;
bool     g_isTrend   = false;
bool     g_isIron    = false;
bool     g_isMa      = false;
bool     g_isSniper  = false;
datetime g_dayKey = 0;
double   g_dayStartEq = 0.0;
double   g_peakEq = 0.0;
bool     g_lockedDay = false;
bool     g_stopped = false;
bool     g_weekendBlock = false;
bool     g_weekendFlatten = false;
bool     g_holidayBlock = false;
bool     g_holidayFlatten = false;
bool     g_guardLoaded = false;
bool     g_guardDirty = false;
int      g_tradesToday = 0;
int      g_winsToday = 0, g_lossesToday = 0;
double   g_acctClosedPnl = 0.0;   // account-wide closed trade P&L (all symbols/EAs)
double   g_acctNetFunding = 0.0;  // deposits/withdrawals/credit for return % base
double   g_dayMinEq = 0.0;
double   g_worstDailyDdPct = 0.0;
double   g_worstDailyDdUsd = 0.0;
double   g_maxPeakDdPct = 0.0;
int      g_dailyLockHits = 0;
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
   ChartSetInteger(0, CHART_SHOW_TRADE_HISTORY,  false);
   ChartSetInteger(0, CHART_SHOW_TRADE_LEVELS,   false);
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
      ChartSetInteger(0, CHART_SHOW_TRADE_HISTORY, false);
   if((bool)ChartGetInteger(0, CHART_SHOW_TRADE_LEVELS))
      ChartSetInteger(0, CHART_SHOW_TRADE_LEVELS, false);
}

string QN_StrategyName()
{
   switch(InpStrategy)
   {
      // Group 1 — [HYBRID] High-WR + High-RR (0, default)
      case QN_STRAT_APEX_HYBRID:         return "Apex Hybrid";
      // Group 2 — [FLAGSHIP] Intraday High-WR (1..6)
      case QN_STRAT_FLAGSHIP_PENTA:      return "Flagship Penta";
      case QN_STRAT_FLAGSHIP_TRIO:       return "Flagship Trio";
      case QN_STRAT_COMBO_SAFE:          return "ComboSafe Clean";
      case QN_STRAT_HIWR_V2:             return "HiWR v2";
      case QN_STRAT_REAPER_SAFE:         return "Reaper Safe";
      case QN_STRAT_TITAN_H1:            return "Titan H1 Breakout";
      // Group 3 — [SNIPER] High-R:R Convex (7..8)
      case QN_STRAT_SNIPER_CONVEX_PENTA: return "Sniper Convex Penta";
      case QN_STRAT_SNIPER_CONVEX_TRIO:  return "Sniper Convex Trio";
      // Group 4 — [ATR-ADAPT] Volatility-Adaptive (9..10)
      case QN_STRAT_UBS_STRICT:          return "UBS-ATR Strict";
      case QN_STRAT_UBS_ACTIVE:          return "UBS-ATR Active";
      // Group 5 — [SWING / MULTI] Long-Hold & Multi-Asset (11..15)
      case QN_STRAT_IRON_STOPS:          return "Iron Stops";
      case QN_STRAT_TREND_PULLBACK:      return "Trend Pullback ATR";
      case QN_STRAT_IDX_MR_RSI2:         return "US Index D1 RSI(2) MR";
      case QN_STRAT_CRYPTO_H4_CTA:       return "Crypto H4 Donchian CTA";
      case QN_STRAT_GLOBAL_D1_CTA:       return "Global D1 Donchian CTA";
      // Group 6 — [LEGACY / SCALP!] Legacy & Ultra-Short Scalping (16..19)
      case QN_STRAT_BREAKOUT_DUO:        return "Breakout Duo";
      case QN_STRAT_BREAKOUT_MATRIX:     return "Breakout Matrix";
      case QN_STRAT_H1_PIVOT_SCALPER:    return "H1 Pivot Scalper";
      case QN_STRAT_TRIPLE_PIVOT:        return "Triple Pivot Scalper";
   }
   return "?";
}

bool QN_HasExposure()
{
   if(g_snap.valid && !g_snap.dirty && g_snap.ownPosTotal > 0) return true;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(!BL_IsOwnMagic(OrderGetInteger(ORDER_MAGIC))) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      return true;
   }
   if(g_snap.valid && !g_snap.dirty) return false;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(!BL_IsOwnMagic(PositionGetInteger(POSITION_MAGIC))) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      return true;
   }
   return false;
}

void QN_FlattenAll(string reason)
{
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if(!BL_IsOwnMagic(OrderGetInteger(ORDER_MAGIC))) continue;
      BL_DeleteOrder(tk, true);
   }
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(!BL_IsOwnMagic(PositionGetInteger(POSITION_MAGIC))) continue;
      BL_ClosePosition(tk, "QN|" + reason, true, true);
   }
}

void QN_CancelAllPendings(string reason)
{
   if(OrdersTotal() <= 0) return;
   datetime now = (g_snap.valid && !g_snap.dirty) ? g_snap.now : TimeCurrent();
   if(!BL_TradeCanManage(now) || BL_InMarketClosedCooldown(now)) return;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if(!BL_IsOwnMagic(OrderGetInteger(ORDER_MAGIC))) continue;
      ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if(ot != ORDER_TYPE_BUY_STOP && ot != ORDER_TYPE_SELL_STOP &&
         ot != ORDER_TYPE_BUY_LIMIT && ot != ORDER_TYPE_SELL_LIMIT) continue;
      BL_DeleteOrder(tk, true);
   }
}

double QN_DealNet(const ulong deal)
{
   return HistoryDealGetDouble(deal, DEAL_PROFIT) + HistoryDealGetDouble(deal, DEAL_SWAP)
        + HistoryDealGetDouble(deal, DEAL_COMMISSION) + HistoryDealGetDouble(deal, DEAL_FEE);
}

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

void QN_GuardSave(bool flushDisk = false)
{
   if(g_blIsTester) return;
   if(InpDailyLossPct <= 0.0 && InpMaxDrawdownPct <= 0.0) return;
   GlobalVariableSet(QN_GuardKey("DK"), (double)g_dayKey);
   GlobalVariableSet(QN_GuardKey("DS"), g_dayStartEq);
   GlobalVariableSet(QN_GuardKey("PK"), g_peakEq);
   GlobalVariableSet(QN_GuardKey("LK"), g_lockedDay ? 1.0 : 0.0);
   GlobalVariableSet(QN_GuardKey("ST"), g_stopped ? 1.0 : 0.0);
   if(flushDisk) GlobalVariablesFlush();
}

void QN_GuardLoad(datetime now, double equity)
{
   if(g_blIsTester) { g_guardLoaded = true; return; }
   if(InpDailyLossPct <= 0.0 && InpMaxDrawdownPct <= 0.0) { g_guardLoaded = true; return; }
   // Fail-closed until terminal is connected AND account/clock hydrated (prevents wiping lock on cold boot)
   if(!TerminalInfoInteger(TERMINAL_CONNECTED) || AccountInfoInteger(ACCOUNT_LOGIN) <= 0 ||
      now <= 0 || equity <= 0.0) return;
   g_guardLoaded = true;
   string kDk = QN_GuardKey("DK");
   string kDs = QN_GuardKey("DS");
   string kPk = QN_GuardKey("PK");
   string kLk = QN_GuardKey("LK");
   string kSt = QN_GuardKey("ST");
   datetime todayKey = QN_SuCestDayKey(now);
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
   g_blAllowEntries = !(g_lockedDay || g_stopped || g_weekendBlock || g_holidayBlock);
}

void QN_GuardUpdate(datetime now, double equity)
{
   if(!g_guardLoaded)
   {
      QN_GuardLoad(now, equity);
      if(!g_guardLoaded) { g_blAllowEntries = false; return; }
   }
   bool urgentSave = false;
   datetime dk = QN_SuCestDayKey(now);
   if(dk != g_dayKey)
   {
      g_dayKey = dk;
      double bal = AccountInfoDouble(ACCOUNT_BALANCE);
      g_dayStartEq = MathMax(bal, equity);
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
   if(equity < g_dayMinEq || g_dayMinEq <= 0.0)
   {
      bool newLow = (g_dayMinEq > 0.0 && equity < g_dayMinEq);
      g_dayMinEq = equity;
      if(g_blIsTester && newLow && g_snap.valid && !g_snap.dirty && g_snap.ownPosTotal > 0)
         BL_TesterSampleAudit(false);
   }
   double dailyLoss = (g_dayStartEq > 0.0) ? 100.0 * (g_dayStartEq - equity) / g_dayStartEq : 0.0;
   double dailyDdNow = (g_dayStartEq > 0.0) ? 100.0 * (g_dayStartEq - g_dayMinEq) / g_dayStartEq : 0.0;
   if(dailyDdNow > g_worstDailyDdPct) g_worstDailyDdPct = dailyDdNow;
   double dailyDdUsd = (g_dayStartEq > 0.0) ? MathMax(0.0, g_dayStartEq - g_dayMinEq) : 0.0;
   if(dailyDdUsd > g_worstDailyDdUsd) g_worstDailyDdUsd = dailyDdUsd;
   double ddPeak = (g_peakEq > 0.0) ? 100.0 * (g_peakEq - equity) / g_peakEq : 0.0;
   if(ddPeak > g_maxPeakDdPct) g_maxPeakDdPct = ddPeak;
   if(InpDailyLossPct > 0.0 && dailyLoss >= InpDailyLossPct && !g_lockedDay)
   {
      g_lockedDay = true;
      g_dailyLockHits++;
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
   if(urgentSave) { QN_GuardSave(true); g_guardDirty = false; }

   g_weekendBlock   = false;
   g_weekendFlatten = false;
   g_holidayBlock   = false;
   g_holidayFlatten = false;
   QN_HolEvaluate(now, InpHolidayGuard, InpWeekendClose, g_holidayBlock, g_holidayFlatten, g_weekendBlock, g_weekendFlatten);

   g_blAllowEntries = !(g_lockedDay || g_stopped || g_weekendBlock || g_holidayBlock);
   if((g_lockedDay || g_stopped) && QN_HasExposure()) QN_FlattenAll("guard");
   else if((g_weekendFlatten || g_holidayFlatten) && QN_HasExposure()) QN_FlattenAll(g_holidayFlatten ? "holiday" : "weekend");
   else if((g_weekendBlock || g_holidayBlock) && OrdersTotal() > 0) QN_CancelAllPendings(g_holidayBlock ? "holiday" : "weekend");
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
      if(!BL_IsOwnMagic(PositionGetInteger(POSITION_MAGIC))) continue;
      posCnt++;
      floatPnl += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      openLots += PositionGetDouble(POSITION_VOLUME);
   }
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if(!BL_IsOwnMagic(OrderGetInteger(ORDER_MAGIC))) continue;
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
   else if(g_weekendBlock) { st.status = "WKND"; st.statusKind = 1; }
   else if(g_holidayBlock) { st.status = "HOLIDAY"; st.statusKind = 1; }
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
   QN_SuResetClockCaches();
   BL_NewsInit(InpNewsFilter, (int)InpNewsImpact, InpNewsBeforeMin, InpNewsAfterMin);
   g_blFixedMode = (InpLotMode == QN_LOT_FIXED);
   g_blFixedLot = InpFixedLot;
   g_blRiskPct = InpRiskPercent;
   g_blMaxTotalPos = MathMax(0, InpMaxTotalPos);
   g_blAllowOverlap = InpAllowOverlap;
   g_blMaxSameDirRiskPct = MathMax(0.0, InpMaxSameDirRiskPct);
   // Fail-closed until Prop-Firm Guard state loads on live accounts
   g_blAllowEntries = (g_blIsTester || (InpDailyLossPct <= 0.0 && InpMaxDrawdownPct <= 0.0));

   g_isTrio   = false;
   g_isCore   = false;
   g_isReaper = false;
   g_isTitan  = false;
   g_isUbsAtr = false;
   g_isTrend  = false;
   g_isIron   = false;
   g_isMa     = false;
   g_isSniper = false;
   g_ubsaActiveMode = false;
   g_suTesterBaseOffSec = (InpTesterGmt == QN_TESTER_GMT_UTC0) ? 0 : 7200;
   g_qnRiskCapR = MathMax(0.0, InpPortfolioRiskCap);
   g_qnGlobalRiskCap = InpGlobalRiskCap;
   BL_UseHoggy = false;
   BL_UseUbs = false;

   switch(InpStrategy)
   {
      //--- Group 1: [HYBRID] High-WR + High-RR (0, default)
      case QN_STRAT_APEX_HYBRID:
         g_isTrio = true; g_isCore = true; g_isReaper = true; g_isTitan = true; g_isUbsAtr = true; g_isSniper = true;
         g_ubsaActiveMode = false;
         BL_SetupSuperCore();
         if(!QN_ReaperInit() || !QN_TitanInit() || !QN_UbsaInit() || !QN_ScInit(SC_MODE_TRIO, 0.50))
         { QN_ReaperDeinit(); QN_TitanDeinit(); QN_UbsaDeinit(); QN_ScDeinit(); Print("QN_INIT_FAIL apex hybrid init"); return INIT_FAILED; }
         break;

      //--- Group 2: [FLAGSHIP] Intraday High-WR (1..6)
      case QN_STRAT_FLAGSHIP_PENTA:
         g_isTrio = true; g_isCore = true; g_isReaper = true; g_isTitan = true; g_isUbsAtr = true;
         g_ubsaActiveMode = false; // UBS-ATR Strict inside Penta: 6/6 yrs pos even @ Stress 2x, 0 drought via Core+Reaper+Titan
         BL_SetupSuperCore();
         if(!QN_ReaperInit() || !QN_TitanInit() || !QN_UbsaInit())
         { QN_ReaperDeinit(); QN_TitanDeinit(); QN_UbsaDeinit(); Print("QN_INIT_FAIL flagship penta init"); return INIT_FAILED; }
         break;
      case QN_STRAT_FLAGSHIP_TRIO:
         g_isTrio = true; g_isCore = true; g_isReaper = true; g_isTitan = true;
         BL_SetupComboSafeClean();
         if(!QN_ReaperInit() || !QN_TitanInit())
         { QN_ReaperDeinit(); QN_TitanDeinit(); Print("QN_INIT_FAIL flagship trio init"); return INIT_FAILED; }
         break;
      case QN_STRAT_COMBO_SAFE:
         g_isCore = true;
         BL_SetupComboSafeClean();
         break;
      case QN_STRAT_HIWR_V2:
         g_isCore = true;
         BL_SetupHiWRv2();
         break;
      case QN_STRAT_REAPER_SAFE:
         g_isReaper = true;
         if(!QN_ReaperInit()) { Print("QN_INIT_FAIL reaper init"); return INIT_FAILED; }
         break;
      case QN_STRAT_TITAN_H1:
         g_isTitan = true;
         if(!QN_TitanInit()) { Print("QN_INIT_FAIL titan init"); return INIT_FAILED; }
         break;

      //--- Group 3: [SNIPER] High-R:R Convex (7..8)
      case QN_STRAT_SNIPER_CONVEX_PENTA:
         g_isSniper = true;
         if(!QN_ScInit(SC_MODE_PENTA, 1.0)) { Print("QN_INIT_FAIL sniper convex penta init"); return INIT_FAILED; }
         break;
      case QN_STRAT_SNIPER_CONVEX_TRIO:
         g_isSniper = true;
         if(!QN_ScInit(SC_MODE_TRIO, 1.0)) { Print("QN_INIT_FAIL sniper convex trio init"); return INIT_FAILED; }
         break;

      //--- Group 4: [ATR-ADAPT] Volatility-Adaptive (9..10)
      case QN_STRAT_UBS_STRICT:
         g_isUbsAtr = true; g_ubsaActiveMode = false;
         if(!QN_UbsaInit()) { Print("QN_INIT_FAIL ubs-strict init"); return INIT_FAILED; }
         break;
      case QN_STRAT_UBS_ACTIVE:
         g_isUbsAtr = true; g_ubsaActiveMode = true;
         if(!QN_UbsaInit()) { Print("QN_INIT_FAIL ubs-active init"); return INIT_FAILED; }
         break;

      //--- Group 5: [SWING / MULTI] Long-Hold & Multi-Asset (11..15)
      case QN_STRAT_IRON_STOPS:
         g_isIron = true;
         if(!QN_IronInit()) { Print("QN_INIT_FAIL iron init"); return INIT_FAILED; }
         break;
      case QN_STRAT_TREND_PULLBACK:
         g_isTrend = true;
         if(!QN_TrendInit()) { Print("QN_INIT_FAIL trend handles"); return INIT_FAILED; }
         break;
      case QN_STRAT_IDX_MR_RSI2:
         g_isMa = true;
         if(!QN_MaInit(MA_MODE_IDX_MR_RSI2)) { Print("QN_INIT_FAIL idx mr init"); return INIT_FAILED; }
         break;
      case QN_STRAT_CRYPTO_H4_CTA:
         g_isMa = true;
         if(!QN_MaInit(MA_MODE_CRYPTO_H4_CTA)) { Print("QN_INIT_FAIL crypto h4 cta init"); return INIT_FAILED; }
         break;
      case QN_STRAT_GLOBAL_D1_CTA:
         g_isMa = true;
         if(!QN_MaInit(MA_MODE_GLOBAL_D1_CTA)) { Print("QN_INIT_FAIL global d1 cta init"); return INIT_FAILED; }
         break;

      //--- Group 6: [LEGACY / SCALP!] Legacy & Ultra-Short Scalping (16..19)
      case QN_STRAT_BREAKOUT_DUO:
         g_isCore = true;
         BL_SetupComboSafe();
         break;
      case QN_STRAT_BREAKOUT_MATRIX:
         g_isCore = true;
         BL_SetupGoldAll();
         break;
      case QN_STRAT_H1_PIVOT_SCALPER:
         BL_UseHoggy = true; BL_HoggyReset();
         break;
      case QN_STRAT_TRIPLE_PIVOT:
         BL_UseUbs = true; BL_UbsReset();
         break;
   }

   g_dayKey = 0;
   g_peakEq = AccountInfoDouble(ACCOUNT_EQUITY);
   g_dayStartEq = MathMax(AccountInfoDouble(ACCOUNT_BALANCE), g_peakEq);
   g_dayMinEq = g_peakEq;
   g_lockedDay = false;
   g_stopped = false;
   g_weekendBlock = false;
   g_weekendFlatten = false;
   g_holidayBlock = false;
   g_holidayFlatten = false;
   g_guardLoaded = false;
   g_guardDirty = false;
   g_dashForceRender = false;
   QN_GuardLoad(TimeCurrent(), g_peakEq);
   g_tradesToday = 0;
   g_winsToday = 0;
   g_lossesToday = 0;
   g_worstDailyDdPct = 0.0;
   g_worstDailyDdUsd = 0.0;
   g_maxPeakDdPct = 0.0;
   g_dailyLockHits = 0;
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

   if(!g_blIsTester) EventSetTimer(QN_DASH_TIMER_SEC);
   else if(g_dashAllowed || (InpShowSignals && CQNDash::AllowedNow())) EventSetTimer(QN_DASH_TIMER_SEC);
   else if(g_isCore || InpWeekendClose || InpHolidayGuard) EventSetTimer(QN_CORE_HB_SEC);

   PrintFormat("QN_INIT version=1.26 strategy=%s lotMode=%s fixedLot=%.2f risk=%.2f%% riskCap=%.1fR(global=%d) sameDirCap=%.2f%% wkndClose=%d holGuard=%d maxSpread=%d magic=%I64d channels=%d allowOverlap=%d hedging=%d news=%d(%d/%dm)",
               EnumToString(InpStrategy), EnumToString(InpLotMode), InpFixedLot, InpRiskPercent,
               g_qnRiskCapR, InpGlobalRiskCap ? 1 : 0, g_blMaxSameDirRiskPct, InpWeekendClose ? 1 : 0, InpHolidayGuard ? 1 : 0, InpMaxSpreadPoints, InpMagic, g_chCount, InpAllowOverlap ? 1 : 0,
               g_blIsHedging ? 1 : 0, InpNewsFilter ? 1 : 0, InpNewsBeforeMin, InpNewsAfterMin);
   if(!g_blIsHedging && (BL_UseHoggy || BL_UseUbs || g_isCore || g_isTrio || g_isReaper || g_isUbsAtr || g_isSniper))
      Print("QN WARN Netting account detected: multi-slot strategies require Hedging for independent per-slot SL/trailing; limiting to 1 active order/position per direction.");
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   if(g_blIsTester)
      PrintFormat("QN_TESTER_GUARD worstDailyEqDD=%.2f%% ($%.2f) maxPeakEqDD=%.2f%% dayLockHits=%d stopped=%d holBlkDays=%d holFlats=%d peakReqDay=%d totalReqs=%d maxSimulOrd=%d peakOpenSameDir=%.2f%% peakCommitSameDir=%.2f%% oppHedgeEntries=%d",
                  g_worstDailyDdPct, g_worstDailyDdUsd, g_maxPeakDdPct, g_dailyLockHits, g_stopped ? 1 : 0,
                  g_holBlockDays, g_holFlattenHits, g_blTesterPeakReqDay, g_blTesterTotalReqs,
                  g_blTesterMaxSimulOrd, g_blTesterPeakOpenSameDirPct, g_blTesterPeakCommitSameDirPct, g_blTesterOppHedgeEntries);
   EventKillTimer();
   BL_VirtFlushPersist();
   if(g_guardDirty) { QN_GuardSave(true); g_guardDirty = false; }
   if(g_isTrend)  QN_TrendDeinit();
   if(g_isIron)   QN_IronDeinit();
   if(g_isMa)     QN_MaDeinit();
   if(g_isSniper) QN_ScDeinit();
   if(g_isUbsAtr) QN_UbsaDeinit();
   if(g_isTitan)  QN_TitanDeinit();
   if(g_isReaper) QN_ReaperDeinit();
   bool hadUi = (g_dashAllowed || g_fxActive || g_themeApplied);
   g_dash.Clear();
   QN_FxDeinit();
   QN_RestoreChartTheme();
   if(hadUi) ChartRedraw(0);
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

void OnTimer()
{
   BL_SnapInvalidate();
   datetime now = TimeCurrent();
   if(!g_blSpecsReady && now >= g_blSpecsRetryAt) { g_blSpecsRetryAt = now + 1; BL_RefreshStaticSpecs(); }
   // Keep Prop-Firm Guard & Weekend Close state fresh even during quiet-tick seconds before CoreHeartbeat
   if(now > 0)
   {
      double eqT = AccountInfoDouble(ACCOUNT_EQUITY);
      if(eqT > 0.0) QN_GuardUpdate(now, eqT);
   }
   if(g_isCore)
   {
      if(g_blIsTester && !g_dashAllowed && !g_fxActive) BL_CoreHeartbeat();
      else if(now >= g_coreHbNext)
      {
         g_coreHbNext = now + QN_CORE_HB_SEC;
         BL_CoreHeartbeat();
      }
   }
   // Ensure Guard / Holiday / Weekend flatten & pending cancellation complete even during quiet-tick seconds
   if((g_lockedDay || g_stopped) && QN_HasExposure()) QN_FlattenAll("guard");
   else if((g_weekendFlatten || g_holidayFlatten) && QN_HasExposure()) QN_FlattenAll(g_holidayFlatten ? "holiday" : "weekend");
   else if((g_weekendBlock || g_holidayBlock) && OrdersTotal() > 0) QN_CancelAllPendings(g_holidayBlock ? "holiday" : "weekend");

   ulong nowUs = GetMicrosecondCount();
   QN_TickRateUpdate(nowUs, false);
   if(g_lastTickUs != 0 && (nowUs - g_lastTickUs) >= 1500000UL) g_blTradeImminent = false;
   if(!BL_HasAsyncInFlight(nowUs) && !g_blTradeImminent && !g_blTickBurst)
   {
      if(g_virtPersistDirty) BL_VirtFlushPersist();
      if(g_guardDirty) { QN_GuardSave(false); g_guardDirty = false; }
      BL_VirtSweepStalePersist(now);
   }
   // NewsFilter calendar refresh runs STRICTLY on OnTimer (never on OnTick hot path)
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

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(!g_fxActive && !g_dashAllowed) return;
   if(id == CHARTEVENT_CHART_CHANGE)
   {
      if(g_fxActive) g_fxChartDirty = true;
      return;
   }
   if(id != CHARTEVENT_OBJECT_CLICK) return;
   if(!g_dashAllowed) return;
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
   // === TIER 1: Single-Pass Snapshot -> Guard -> Virtual SL -> Position Protection -> Tick Triggers ===
   ulong nowUs = GetMicrosecondCount();
   g_lastTickUs = nowUs;
   QN_TickRateUpdate(nowUs, true);
   g_blTradeImminent = false;

   datetime now = TimeCurrent();
   if(!g_blSpecsReady && now >= g_blSpecsRetryAt) { g_blSpecsRetryAt = now + 1; BL_RefreshStaticSpecs(); }
   QN_SnapBuild(now, nowUs);

   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   QN_GuardUpdate(now, equity);
   BL_VirtManage();

   // Immediate price-sensitive protection first (O(1) skip when engine has 0 open positions)
   if(g_isCore)   BL_CoreTickProtect();
   if(g_isReaper) QN_ReaperManage(now);
   if(g_isTitan)  QN_TitanTick(now);
   if(g_isUbsAtr) QN_UbsaTick(now);
   if(g_isSniper) QN_ScTickProtect(now);
   if(BL_UseHoggy || BL_UseUbs) BL_ScalpTick(now);

   // === TIER 2: Bar-Gated Scans & Non-Blocking Housekeeping (UI & NewsRefresh strictly in OnTimer) ===
   if(g_isReaper) QN_ReaperScan(now);
   if(g_isTrend)  QN_TrendOnTick(now);
   if(g_isIron)   QN_IronTick(now);
   if(g_isMa)     QN_MaTick(now);
   if(g_isSniper) QN_ScScan(now);

   // Cancel resting pendings immediately whenever ActiveRiskR >= InpPortfolioRiskCap
   // (Hoggy handles riskCapBlk inside BL_HoggyTick so setups cool down cleanly).
   if(!BL_UseHoggy) QN_CancelPendingsAtRiskCap(now);
   BL_TrimExcessSameDirRiskPendings(now);

   BL_TrimExcessPendingMargin(now);

   // Invalidate tick snapshot before exiting OnTick so OnTimer never reads stale data
   BL_SnapInvalidate();
}

void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
{
   BL_OnTradeTransaction(trans, request, result);
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD) return;
   if(!HistoryDealSelect(trans.deal)) return;
   if(g_dashAllowed) QN_AccountPnlOnDeal(trans.deal);
   if(HistoryDealGetString(trans.deal, DEAL_SYMBOL) != _Symbol) return;
   long magic = HistoryDealGetInteger(trans.deal, DEAL_MAGIC);
   if(!BL_IsOwnMagic(magic)) return;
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
      if(g_isSniper)  QN_ScOnFillDeal(trans.deal);
      if(g_fxActive) QN_FxOnDeal(trans.deal);
   }
}
