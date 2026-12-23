//+------------------------------------------------------------------+
//| Telemetry.mqh — daily equity CSV, trade CSV, OnTester score      |
//+------------------------------------------------------------------+
#ifndef FORGE_TELEM_MQH
#define FORGE_TELEM_MQH

#include "Common.mqh"
#include "AccountGuard.mqh"

class CTelemetry
{
private:
   bool     m_enabled;
   int      m_dayHandle;
   int      m_tradeHandle;
   string   m_dayKey;
   double   m_dayStartEq;
   double   m_dayMinEq;
   int      m_dayTrades;
   int      m_tradesClosed;
   bool     m_useCommon;
   string   m_prefix;
   bool     m_headerWritten;

public:
   CTelemetry()
   {
      m_enabled=false; m_dayHandle=INVALID_HANDLE; m_tradeHandle=INVALID_HANDLE;
      m_dayKey=""; m_dayStartEq=0; m_dayMinEq=0; m_dayTrades=0; m_tradesClosed=0;
      m_useCommon=true; m_prefix="Forge"; m_headerWritten=false;
   }

   void Init(bool enabled, bool useCommon, string prefix)
   {
      m_enabled = enabled; m_useCommon = useCommon; m_prefix = prefix;
      m_dayHandle = INVALID_HANDLE; m_tradeHandle = INVALID_HANDLE; m_headerWritten=false;
      if(!enabled) return;
      int flags = FILE_WRITE | FILE_CSV | FILE_ANSI;
      if(useCommon) flags |= FILE_COMMON;
      m_dayHandle = FileOpen(prefix + "_telemetry.csv", flags, ',');
      m_tradeHandle = FileOpen(prefix + "_trades.csv", flags, ',');
      if(m_dayHandle != INVALID_HANDLE)
         FileWrite(m_dayHandle, "date", "start_equity", "end_equity", "min_equity", "daily_dd_pct", "trades");
      if(m_tradeHandle != INVALID_HANDLE)
         FileWrite(m_tradeHandle, "open_time", "close_time", "engine", "side", "volume", "open_price",
                   "close_price", "profit", "commission", "swap", "net", "R");
      m_headerWritten = true;
   }

   void Close()
   {
      if(!m_enabled) return;
      if(m_dayHandle != INVALID_HANDLE) { FileFlush(m_dayHandle); FileClose(m_dayHandle); m_dayHandle = INVALID_HANDLE; }
      if(m_tradeHandle != INVALID_HANDLE) { FileFlush(m_tradeHandle); FileClose(m_tradeHandle); m_tradeHandle = INVALID_HANDLE; }
   }

   string DayKey(datetime serverTime, int resetHour)
   {
      datetime shifted = serverTime - resetHour * 3600;
      MqlDateTime d; TimeToStruct(shifted, d);
      return StringFormat("%04d.%02d.%02d", d.year, d.mon, d.day);
   }

   void OnTickUpdate(datetime serverTime, double equity, int resetHour)
   {
      if(!m_enabled) return;
      string key = DayKey(serverTime, resetHour);
      if(key != m_dayKey)
      {
         FlushDay();
         m_dayKey = key;
         m_dayStartEq = equity;
         m_dayMinEq = equity;
         m_dayTrades = 0;
      }
      if(equity < m_dayMinEq) m_dayMinEq = equity;
   }

   void CountTradeClosed() { m_dayTrades++; m_tradesClosed++; }

   void FlushDay()
   {
      if(m_dayKey == "" || m_dayHandle == INVALID_HANDLE) return;
      double dd = 0;
      if(m_dayStartEq > 0)
      {
         dd = 100.0 * (m_dayStartEq - m_dayMinEq) / m_dayStartEq;
         if(dd < 0) dd = 0;
      }
      double endEq = AccountInfoDouble(ACCOUNT_EQUITY);
      FileWrite(m_dayHandle, m_dayKey, DoubleToString(m_dayStartEq, 2), DoubleToString(endEq, 2),
                DoubleToString(m_dayMinEq, 2), DoubleToString(dd, 4), m_dayTrades);
      FileFlush(m_dayHandle);
      m_dayKey = "";
   }

   // called when a position closes
   void LogTrade(datetime openTime, datetime closeTime, string engine, string side, double volume,
                 double openPrice, double closePrice, double profit, double commission, double swap,
                 double net, double rMultiple)
   {
      if(!m_enabled || m_tradeHandle == INVALID_HANDLE) return;
      FileWrite(m_tradeHandle, TimeToString(openTime, TIME_DATE|TIME_SECONDS),
                TimeToString(closeTime, TIME_DATE|TIME_SECONDS), engine, side,
                DoubleToString(volume, 2), DoubleToString(openPrice, 2), DoubleToString(closePrice, 2),
                DoubleToString(profit, 2), DoubleToString(commission, 2), DoubleToString(swap, 2),
                DoubleToString(net, 2), DoubleToString(rMultiple, 3));
      FileFlush(m_tradeHandle);
   }

   int TradesClosed() const { return m_tradesClosed; }
};

// Composite OnTester score: reward net profit/DD/PF, penalize tiny samples and excessive DD.
double ForgeOnTesterScore(double dailyHardPct, double maxOverallPct)
{
   double profit = TesterStatistics(STAT_PROFIT);
   double dd = TesterStatistics(STAT_EQUITY_DDREL_PERCENT);
   double pf = TesterStatistics(STAT_PROFIT_FACTOR);
   double trades = TesterStatistics(STAT_TRADES);
   double rf = TesterStatistics(STAT_RECOVERY_FACTOR);
   if(trades < 30) return -1000 + trades;
   double score = profit;
   if(dd > 0) score = profit * (pf > 0 ? pf : 0) / (dd + 1.0);
   if(dd > dailyHardPct * 2.5) score -= 10000;
   if(!MathIsValidNumber(score)) score = 0;
   return score;
}

#endif
