//+------------------------------------------------------------------+
//| Smoke.mq5 — Phase 0 pipeline smoke test EA                       |
//| Logs symbol contract specs, opens 1 test trade per run with      |
//| dynamic filling mode detection, writes telemetry CSV.            |
//+------------------------------------------------------------------+
#property copyright "TradeForge"
#property version   "1.00"

#include <Trade\Trade.mqh>
#include <Trade\SymbolInfo.mqh>

input int    InpMagic        = 990001;
input double InpLot          = 0.01;
input int    InpSLPoints     = 5000;   // 50 USD on 2-digit gold
input int    InpTPPoints     = 5000;
input string InpTag          = "smoke";

CTrade   trade;
ulong    g_fill = ORDER_FILLING_IOC;
bool     g_done = false;
datetime g_lastBar = 0;
int      g_bars = 0;

ulong DetectFilling()
{
   long mode = SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE);
   if((mode & SYMBOL_FILLING_IOC) != 0) return ORDER_FILLING_IOC;
   if((mode & SYMBOL_FILLING_FOK) != 0) return ORDER_FILLING_FOK;
   return ORDER_FILLING_RETURN;
}

int OnInit()
{
   g_fill = DetectFilling();
   PrintFormat("SMOKE_INIT symbol=%s digits=%d point=%.5f tick_size=%.5f tick_value=%.5f contract=%.2f vol_min=%.2f vol_max=%.2f vol_step=%.3f stops=%d freeze=%d spread=%d filling_mode=%d chosen_fill=%I64u",
      _Symbol, _Digits, _Point,
      SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE),
      SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE),
      SymbolInfoDouble(_Symbol, SYMBOL_TRADE_CONTRACT_SIZE),
      SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN),
      SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX),
      SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP),
      (int)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL),
      (int)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL),
      (int)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD),
      (int)SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE),
      g_fill);
   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(50);
   trade.SetTypeFilling((ENUM_ORDER_TYPE_FILLING)g_fill);
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   PrintFormat("SMOKE_DEINIT reason=%d", reason);
}

void OnTick()
{
   datetime bt = iTime(_Symbol, PERIOD_CURRENT, 0);
   if(bt != g_lastBar) { g_lastBar = bt; g_bars++; }
   if(!g_done && g_bars >= 2 && PositionsTotal() == 0)
   {
      g_done = true;
      double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      double sl  = ask - InpSLPoints * _Point;
      double tp  = ask + InpTPPoints * _Point;
      bool ok = trade.Buy(InpLot, _Symbol, 0.0, NormalizeDouble(sl, _Digits), NormalizeDouble(tp, _Digits), InpTag);
      PrintFormat("SMOKE_ORDER ok=%d retcode=%d comment=%s ask=%.2f sl=%.2f tp=%.2f time=%s",
         ok, trade.ResultRetcode(), trade.ResultComment(), ask, sl, tp, TimeToString(bt, TIME_DATE|TIME_MINUTES));
   }
}
