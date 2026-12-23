//+------------------------------------------------------------------+
//| Quantum Neon v1.01.mq5 - Quantum Neon EA v1.01 (XAUUSD, MT5)     |
//| Lightweight multi-strategy EA built from Gold Beaver 5.58 core   |
//| signals + Forge Trend-Pullback (F1plus) engine:                  |
//|  - H1 Pivot Scalper (default, best on real ticks + delay)        |
//|  - Triple Pivot Scalper / Breakout Matrix / Breakout Duo + cand. |
//|  - Trend Pullback ATR (Forge F1plus)                             |
//| Neon CCanvas dashboard (live/visual only), fast backtest.        |
//+------------------------------------------------------------------+
#property copyright "TradeForge"
#property version   "1.01"
#property strict
#property description "Quantum Neon v1.01 - lightweight multi-strategy EA: H1 Pivot Scalper (default), Triple Pivot, Breakout Matrix/Duo, Trend Pullback ATR."

enum ENUM_QN_STRATEGY
{
   QN_STRAT_BREAKOUT_MATRIX = 0, // Breakout Matrix - 6 breakout channels + F90 (high frequency)
   QN_STRAT_BREAKOUT_DUO    = 1, // Breakout Duo - 2 breakout + 2 F90 (low DD, ~1 trade/day)
   QN_STRAT_H1_PIVOT_SCALPER = 2, // H1 Pivot Scalper - 10 H1-pivot slots (DEFAULT, best on real ticks)
   QN_STRAT_TRIPLE_PIVOT    = 3, // Triple Pivot Scalper - 3 pivot-breakout groups H1/H1/M30
   QN_STRAT_TREND_PULLBACK  = 4  // Trend Pullback ATR - H1 trend + M15 pullback + ATR trail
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
input group "=== DASHBOARD ==="
input bool InpShowDashboard = true; // Show dashboard (live & visual tester)

#include "Exec.mqh"
#include "CoreEngine.mqh"
#include "ScalpEngine.mqh"
#include "TrendEngine.mqh"
#include "Dash.mqh"

CQNDash  g_dash;
bool     g_isCore = false;
bool     g_isTrend = false;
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

//--- neon chart theme (applied once at init; restored on deinit)
bool  g_themeApplied = false;
long  g_origBg = 0, g_origFg = 0, g_origGrid = 0, g_origUp = 0, g_origDn = 0;
long  g_origLine = 0, g_origBull = 0, g_origBear = 0, g_origAsk = 0, g_origBid = 0;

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

   ChartSetInteger(0, CHART_COLOR_BACKGROUND, QN_Rgb(0x070B1C));
   ChartSetInteger(0, CHART_COLOR_FOREGROUND, QN_Rgb(0x9FB2E8));
   ChartSetInteger(0, CHART_COLOR_GRID, QN_Rgb(0x101A3C));
   ChartSetInteger(0, CHART_COLOR_CHART_UP, QN_Rgb(0x00E5A0));
   ChartSetInteger(0, CHART_COLOR_CHART_DOWN, QN_Rgb(0xFF4D7A));
   ChartSetInteger(0, CHART_COLOR_CHART_LINE, QN_Rgb(0x00E5FF));
   ChartSetInteger(0, CHART_COLOR_CANDLE_BULL, QN_Rgb(0x00E5A0));
   ChartSetInteger(0, CHART_COLOR_CANDLE_BEAR, QN_Rgb(0xFF4D7A));
   ChartSetInteger(0, CHART_COLOR_ASK, QN_Rgb(0xFF4FD8));
   ChartSetInteger(0, CHART_COLOR_BID, QN_Rgb(0x00E5FF));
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
   ChartRedraw(0);
   g_themeApplied = false;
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
   }
   return "?";
}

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
      QN_FlattenAll("guard");
   }
   if(InpMaxDrawdownPct > 0.0 && ddPeak >= InpMaxDrawdownPct && !g_stopped)
   {
      g_stopped = true;
      g_lastDashUs = 0;
      PrintFormat("QN GUARD max drawdown %.2f%% >= %.2f%% -> flatten & stop", ddPeak, InpMaxDrawdownPct);
      QN_FlattenAll("guard");
   }
   g_blAllowEntries = !(g_lockedDay || g_stopped);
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
   st.serverTime = now;
   st.dailyLimit = InpDailyLossPct;
   st.overallLimit = InpMaxDrawdownPct;
   st.worstDailyDD = g_worstDailyDdPct;
   st.maxPeakDD = g_maxPeakDdPct;
   st.status = "LIVE"; st.statusKind = 0;
   if(g_stopped) { st.status = "STOPPED"; st.statusKind = 2; }
   else if(g_lockedDay) { st.status = "LOCKED"; st.statusKind = 1; }
   g_dash.SetState(st);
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
   g_blAllowEntries = true;

   g_isCore = false;
   g_isTrend = false;
   BL_UseHoggy = false;
   BL_UseUbs = false;
   switch(InpStrategy)
   {
      case QN_STRAT_BREAKOUT_MATRIX:   BL_SetupGoldAll(); g_isCore = true; break;
      case QN_STRAT_BREAKOUT_DUO:      BL_SetupComboSafe(); g_isCore = true; break;
      case QN_STRAT_H1_PIVOT_SCALPER:  BL_UseHoggy = true; BL_HoggyReset(); break;
      case QN_STRAT_TRIPLE_PIVOT:      BL_UseUbs = true; BL_UbsReset(); break;
      case QN_STRAT_TREND_PULLBACK:    g_isTrend = true; if(!QN_TrendInit()) { Print("QN_INIT_FAIL trend handles"); return INIT_FAILED; } break;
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
   if(InpShowDashboard) QN_ApplyChartTheme();
   // Timer 15s (same cadence as reference Gold Beaver core heartbeat).
   // Non-visual backtest of scalper/trend modes: no timer at all (no HUD, no heartbeat needed).
   if(g_isCore || g_dashAllowed) EventSetTimer(15);
   PrintFormat("QN_INIT version=1.01 strategy=%s lotMode=%s fixedLot=%.2f risk=%.2f%% maxSpread=%d magic=%I64d channels=%d",
               EnumToString(InpStrategy), EnumToString(InpLotMode), InpFixedLot, InpRiskPercent,
               InpMaxSpreadPoints, InpMagic, g_chCount);
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   if(g_isTrend) QN_TrendDeinit();
   g_dash.Clear();
   QN_RestoreChartTheme();
   ChartRedraw(0);
}

//--- Timer (15s, same cadence as the reference Gold Beaver core heartbeat):
//    core heartbeat + HUD repaint throttled by REAL elapsed time (max once per 60s).
//    Notes:
//     - HUD is never touched in OnTick.
//     - In the Strategy Tester simulated time can run 100x+ faster than real time,
//       so server/simulated time is NOT used to throttle the HUD; GetMicrosecondCount()
//       was verified to advance in real time inside the tester (GetTickCount64 is frozen).
//     - In non-visual backtest the HUD is fully skipped and non-core modes have no timer.
void OnTimer()
{
   if(g_isCore) BL_CoreHeartbeat();
   if(!g_dashAllowed) return;
   ulong nowUs = GetMicrosecondCount();
   if(g_dash.CanvasReady())
   {
      if((nowUs - g_lastDashUs) < 60000000UL) return;   // repaint at most once per 60 s (real time)
   }
   else
   {
      // Canvas creation not yet successful (e.g. chart still initializing at test start):
      // retry at most once per 1 s real time, do NOT consume the 60 s budget on failure.
      if(g_lastDashTryUs != 0 && (nowUs - g_lastDashTryUs) < 1000000UL) return;
   }
   g_lastDashTryUs = nowUs;
   QN_UpdateDash(TimeCurrent(), AccountInfoDouble(ACCOUNT_EQUITY));
   g_dash.Render();
   if(g_dash.CanvasReady()) g_lastDashUs = nowUs;
}

//--- Minimize / expand button on the HUD
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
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

   if(g_isTrend)
   {
      QN_TrendOnTick(now);
   }
   else if(g_isCore)
   {
      BL_CoreTickProtect();
   }
   else
   {
      BL_ScalpTick(now);
   }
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
}
