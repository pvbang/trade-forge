//+------------------------------------------------------------------+
//|                                Gold Beaver_5.58_HandMapped.mq5   |
//| Clean-room reconstruction of Gold Beaver 5.58 (Strategy Parity)  |
//| Bitmap dashboard, strategy rankings and equity curves            |
//+------------------------------------------------------------------+
#property copyright "Clean-Room Reconstruction (Gold Beaver 5.58)"
#property version   "5.58"
#property strict

#include <Trade\Trade.mqh>
#include <Generic\HashMap.mqh>

//--- EA Inputs (23 exact inputs in exact binary declaration order)
input int    Mode               = 38;     // Trading Mode (0..38)
input int    InpBaseMagic       = 909;   // Base Magic Number
input bool   InpSyncOnAttach    = true;  // Sync/recover positions on attach
input bool   InpStaleSweep      = true;  // Sweep stale pending orders
input bool   InpUseFixedLot     = false; // Use Fixed Lot
input double InpFixedLot        = 0.01;  // Fixed Lot Size
input double Inp_Lot_Percent    = 11.6;  // Dynamic Lot Risk %
input int    InpMaxAtPrice      = 0;     // Max orders/positions at same price (0=off)
input int    InpMaxSpreadPoints = 300;   // Max Spread (points)
input double InpPropDailyLoss   = 0.0;   // PropGuard Daily Loss Limit (%)
input double InpPropMaxLoss     = 0.0;   // PropGuard Max Loss Limit (%)
input double InpPropMaxDD       = 0.0;   // PropGuard Max DD from Peak (%)
input double InpPropMaxDDBal    = 0.0;   // PropGuard Max DD from Balance (%)
input bool   InpPropCloseAll    = true;  // Close open trades when PropGuard triggers
input bool   InpPropFTMO        = false; // FTMO PropGuard profile
input bool   InpPropRandom      = false; // Randomize lot & entry price slightly
input int    InpSmoothing       = 6;     // Smoothing (0..5, 6=Auto)
input bool   InpShowPanel       = true;  // Show the Gold Beaver dashboard
input int    InpChartTheme      = 1;     // Chart Panel Theme (1..11)
input bool   InpShowLogs        = false; // Show detailed diagnostic logs
input bool   InpBeOnTick        = true;  // Manage BE/Trailing on every tick
input bool   InpSimSelfCheck    = false; // Run the historical strategy self-check
input int    InpSimCheckDays    = 30;    // Historical self-check window in days

#include "GoldBeaverStrategy.mqh"
#include "GoldBeaverPanel.mqh"
#include "GoldBeaverTesterExport.mqh"

int OnInit()
{
   captureTester=MQLInfoInteger(MQL_TESTER)!=0;
   exportStart=TimeCurrent();
   activeStrategy.InitStrategy(Mode);
   EventSetTimer(15);
   if(PanelEnabled())
      UpdatePanel();
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Expert Deinitialization                                          |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   int unusedReason = reason;
   if(unusedReason < 0) return;
   EventKillTimer();
   DestroyPanel();
   ChartRedraw(0);
}

//+------------------------------------------------------------------+
//| Timer Event (*fu905 -> *fu6436: Trimmer, Validation, Core, UI)  |
//+------------------------------------------------------------------+
void OnTimer()
{
   activeStrategy.StrategyTimer();
   if(PanelEnabled()) UpdatePanel();
}

//+------------------------------------------------------------------+
//| Trade Transaction Listener                                       |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
{
   if(request.action == TRADE_ACTION_REMOVE && result.retcode == 0) { /* keep strict compiler happy */ }
   if(trans.type == TRADE_TRANSACTION_ORDER_DELETE && trans.order > 0)
      activeStrategy.RecordClosedTicket(trans.order);
}

//+------------------------------------------------------------------+
//| Expert Tick Function (*fu904: Trimmer, VirtSLTP, Secondary Eng.) |
//+------------------------------------------------------------------+
void OnTick()
{
   SampleEquity();
   activeStrategy.StrategyTick();
   if(PanelEnabled() && GetTickCount64() - g_panelPaintTime >= 1000)
      UpdatePanel();
}

//+------------------------------------------------------------------+
//| Custom Optimization Criterion                                    |
//+------------------------------------------------------------------+

double OnTester()
{
   if(InpSimSelfCheck) RunRankSelfCheck();
   if(!HistorySelect(0, TimeCurrent()))
      return 0.0;
   const int total = HistoryDealsTotal();
   CHashMap<ulong,int> positionIndex;
   STesterPosition rows[];
   int used = 0;
   if(ArrayResize(rows, total) != total)
      return 0.0;
   for(int i = 0; i < total; i++)
   {
      ulong deal = HistoryDealGetTicket(i);
      if(deal == 0 || HistoryDealGetString(deal, DEAL_SYMBOL) != _Symbol) continue;
      ENUM_DEAL_TYPE side = (ENUM_DEAL_TYPE)HistoryDealGetInteger(deal, DEAL_TYPE);
      if(side != DEAL_TYPE_BUY && side != DEAL_TYPE_SELL) continue;
      ulong position = (ulong)HistoryDealGetInteger(deal, DEAL_POSITION_ID);
      int idx;
      if(!positionIndex.TryGetValue(position, idx))
      {
         idx = used++;
         ZeroMemory(rows[idx]);
         if(!positionIndex.Add(position, idx)) return 0.0;
      }
      ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(deal, DEAL_ENTRY);
      if(entry == DEAL_ENTRY_IN)
      {
         rows[idx].opened=(datetime)HistoryDealGetInteger(deal,DEAL_TIME);
         rows[idx].id=position;
         rows[idx].magic=HistoryDealGetInteger(deal,DEAL_MAGIC);
         rows[idx].isSell = (side == DEAL_TYPE_SELL);
         rows[idx].openPrice = HistoryDealGetDouble(deal, DEAL_PRICE);
         rows[idx].volume = HistoryDealGetDouble(deal, DEAL_VOLUME);
      }
      else if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_OUT_BY)
      {
         rows[idx].closed=(datetime)HistoryDealGetInteger(deal,DEAL_TIME);
         rows[idx].reason=HistoryDealGetInteger(deal,DEAL_REASON);
         rows[idx].closePrice = HistoryDealGetDouble(deal, DEAL_PRICE);
      }
      else
         continue;
      rows[idx].swap += HistoryDealGetDouble(deal, DEAL_SWAP);
      rows[idx].commission += HistoryDealGetDouble(deal, DEAL_COMMISSION);
   }

   double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double valuePerUnit = tickSize > 0.0 ? SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE) / tickSize : 100.0;
   double result = 0.0;
   for(int i = 0; i < used; i++)
   {
      if(rows[i].openPrice <= 0.0 || rows[i].volume <= 0.0) continue;
      double move = (rows[i].closePrice - rows[i].openPrice) * (rows[i].isSell ? -1.0 : 1.0);
      double commission = rows[i].commission;
      double estimatedFee = -5.5 * rows[i].volume;
      if(commission > 0.0 || MathAbs(commission) > 5.0 * MathAbs(estimatedFee))
         commission = estimatedFee;
      rows[i].commission=commission;
      result += rows[i].swap + valuePerUnit * (move * rows[i].volume) + commission;
   }
   ExportTester(rows,used,valuePerUnit);
   return result;
}
//+------------------------------------------------------------------+
