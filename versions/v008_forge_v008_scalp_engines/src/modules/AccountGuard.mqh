//+------------------------------------------------------------------+
//| AccountGuard.mqh — FTMO-style daily/overall equity protection    |
//+------------------------------------------------------------------+
#ifndef FORGE_GUARD_MQH
#define FORGE_GUARD_MQH

#include "Common.mqh"

class CAccountGuard
{
private:
   long     m_magic;
   double   m_dailySoft, m_dailyHard, m_maxOverall, m_profitTarget, m_consistencyCap;
   int      m_resetHourServer;
   string   m_dayKey;
   double   m_dayStartEquity;
   double   m_initialBalance;
   bool     m_initialized;
   bool     m_lockedDay;
   bool     m_hardFlattened;
   bool     m_stopped;
   bool     m_targetReached;
   double   m_minDailyEquity;
   double   m_peakEquity;
   double   m_worstDailyDdPct;
   double   m_maxEquityDdPct;
   int      m_tradesToday;

   string GvName(string suffix) { return StringFormat("FG_%I64d_%s", m_magic, suffix); }

   string DayKeyOf(datetime serverTime)
   {
      datetime shifted = serverTime - m_resetHourServer * 3600;
      MqlDateTime d; TimeToStruct(shifted, d);
      return StringFormat("%04d.%02d.%02d", d.year, d.mon, d.day);
   }

public:
   CAccountGuard()
   {
      m_magic=0; m_dailySoft=3.5; m_dailyHard=4.0; m_maxOverall=7.5; m_profitTarget=0;
      m_consistencyCap=0; m_resetHourServer=0; m_dayKey=""; m_dayStartEquity=0;
      m_initialBalance=0; m_initialized=false; m_lockedDay=false; m_hardFlattened=false;
      m_stopped=false; m_targetReached=false; m_minDailyEquity=0; m_peakEquity=0;
      m_worstDailyDdPct=0; m_maxEquityDdPct=0; m_tradesToday=0;
   }

   void Init(long magic, double dailySoft, double dailyHard, double maxOverall, double profitTarget,
             double consistencyCap, int resetHourServer)
   {
      m_magic=magic; m_dailySoft=dailySoft; m_dailyHard=dailyHard; m_maxOverall=maxOverall;
      m_profitTarget=profitTarget; m_consistencyCap=consistencyCap; m_resetHourServer=resetHourServer;
   }

   // Load persisted state (after restart). initialBalance: account balance baseline at first ever start.
   void Restore(datetime serverTime, double equity, double balance, bool persist)
   {
      double eq = equity;
      if(persist)
      {
         string gvInit = GvName("INITBAL");
         if(GlobalVariableCheck(gvInit)) m_initialBalance = GlobalVariableGet(gvInit);
         else { m_initialBalance = balance; GlobalVariableSet(gvInit, m_initialBalance); }
         string gvDay = GvName("DAYKEY");
         string gvEq  = GvName("DAYEQ");
         string gvMin = GvName("DAYMIN");
         string gvSt  = GvName("STOPPED");
         string gvTgt = GvName("TARGET");
         string gvPeak = GvName("PEAK");
         if(GlobalVariableCheck(gvPeak)) m_peakEquity = GlobalVariableGet(gvPeak); else m_peakEquity = eq;
         if(GlobalVariableCheck(gvSt)) m_stopped = (GlobalVariableGet(gvSt) > 0.5);
         if(GlobalVariableCheck(gvTgt)) m_targetReached = (GlobalVariableGet(gvTgt) > 0.5);
         string key = DayKeyOf(serverTime);
         bool sameDay = false;
         if(GlobalVariableCheck(gvDay))
         {
            // day key stored as numeric yyyymmdd
            long saved = (long)GlobalVariableGet(gvDay);
            long cur = (long)StringToInteger(StringSubstr(key,0,4)+StringSubstr(key,5,2)+StringSubstr(key,8,2));
            sameDay = (saved == cur);
         }
         if(sameDay && GlobalVariableCheck(gvEq))
         {
            m_dayKey = key;
            m_dayStartEquity = GlobalVariableGet(gvEq);
            m_minDailyEquity = GlobalVariableCheck(gvMin) ? GlobalVariableGet(gvMin) : eq;
            m_hardFlattened = false;
            m_lockedDay = false;
         }
         else
         {
            m_dayKey = key;
            m_dayStartEquity = eq;
            m_minDailyEquity = eq;
            m_hardFlattened = false;
            m_lockedDay = false;
            GlobalVariableSet(gvDay, (double)StringToInteger(StringSubstr(key,0,4)+StringSubstr(key,5,2)+StringSubstr(key,8,2)));
            GlobalVariableSet(gvEq, eq);
            GlobalVariableSet(gvMin, eq);
         }
      }
      else
      {
         m_initialBalance = balance;
         m_peakEquity = eq;
         m_dayKey = DayKeyOf(serverTime);
         m_dayStartEquity = eq;
         m_minDailyEquity = eq;
      }
      if(m_peakEquity < eq) m_peakEquity = eq;
      m_initialized = true;
   }

   // Update on every tick. Returns via out flags.
   void Update(datetime serverTime, double equity, double balance, bool persist,
               bool &canOpenNew, bool &mustFlattenAll, bool &stopEa)
   {
      string key = DayKeyOf(serverTime);
      if(key != m_dayKey)
      {
         // finalize previous day stats
         if(m_dayStartEquity > 0)
         {
            double dd = 100.0 * (m_dayStartEquity - m_minDailyEquity) / m_dayStartEquity;
            if(dd > m_worstDailyDdPct) m_worstDailyDdPct = dd;
         }
         m_dayKey = key;
         m_dayStartEquity = equity;
         m_minDailyEquity = equity;
         m_lockedDay = false;
         m_hardFlattened = false;
         m_tradesToday = 0;
         if(persist)
         {
            GlobalVariableSet(GvName("DAYKEY"), (double)StringToInteger(StringSubstr(key,0,4)+StringSubstr(key,5,2)+StringSubstr(key,8,2)));
            GlobalVariableSet(GvName("DAYEQ"), equity);
            GlobalVariableSet(GvName("DAYMIN"), equity);
         }
      }
      if(equity < m_minDailyEquity)
      {
         m_minDailyEquity = equity;
         if(persist) GlobalVariableSet(GvName("DAYMIN"), equity);
      }
      if(equity > m_peakEquity)
      {
         m_peakEquity = equity;
         if(persist) GlobalVariableSet(GvName("PEAK"), m_peakEquity);
      }
      double ddPeakPct = (m_peakEquity > 0) ? 100.0 * (m_peakEquity - equity) / m_peakEquity : 0;
      if(ddPeakPct > m_maxEquityDdPct) m_maxEquityDdPct = ddPeakPct;

      double dailyLossPct = (m_dayStartEquity > 0) ? 100.0 * (m_dayStartEquity - equity) / m_dayStartEquity : 0;
      double overallLossPct = (m_initialBalance > 0) ? 100.0 * (m_initialBalance - equity) / m_initialBalance : 0;

      mustFlattenAll = false;
      stopEa = m_stopped;
      if(m_dailyHard > 0 && dailyLossPct >= m_dailyHard && !m_hardFlattened)
      {
         m_hardFlattened = true;
         m_lockedDay = true;
         mustFlattenAll = true;
         PrintFormat("GUARD DAILY HARD STOP: dailyLoss=%.2f%% equity=%.2f dayStart=%.2f", dailyLossPct, equity, m_dayStartEquity);
      }
      if(m_dailySoft > 0 && dailyLossPct >= m_dailySoft && !m_lockedDay)
      {
         m_lockedDay = true;
         PrintFormat("GUARD DAILY SOFT STOP: dailyLoss=%.2f%%", dailyLossPct);
      }
      if(m_maxOverall > 0 && overallLossPct >= m_maxOverall && !m_stopped)
      {
         m_stopped = true;
         mustFlattenAll = true;
         stopEa = true;
         if(persist) GlobalVariableSet(GvName("STOPPED"), 1.0);
         PrintFormat("GUARD OVERALL STOP: overallLoss=%.2f%% equity=%.2f initBal=%.2f", overallLossPct, equity, m_initialBalance);
      }
      if(m_profitTarget > 0 && !m_targetReached)
      {
         double profitPct = (m_initialBalance > 0) ? 100.0 * (equity - m_initialBalance) / m_initialBalance : 0;
         if(profitPct >= m_profitTarget)
         {
            m_targetReached = true;
            m_lockedDay = true;
            mustFlattenAll = true;
            if(persist) GlobalVariableSet(GvName("TARGET"), 1.0);
            PrintFormat("GUARD PROFIT TARGET REACHED: +%.2f%% -> locked", profitPct);
         }
      }
      if(m_hardFlattened || m_targetReached) mustFlattenAll = true;

      canOpenNew = !(m_stopped || m_lockedDay || m_hardFlattened || m_targetReached);
      if(m_consistencyCap > 0 && equity > 0)
      {
         double dayProfitPct = (m_initialBalance > 0) ? 100.0 * (equity - m_dayStartEquity) / m_initialBalance : 0;
         if(dayProfitPct >= m_consistencyCap) canOpenNew = false;
      }
   }
   void AddTrade() { m_tradesToday++; }

   double DayStartEquity() const { return m_dayStartEquity; }
   double MinDailyEquity() const { return m_minDailyEquity; }
   double InitialBalance() const { return m_initialBalance; }
   double WorstDailyDdPct() const { return m_worstDailyDdPct; }
   double MaxEquityDdPct() const { return m_maxEquityDdPct; }
   bool   Stopped() const { return m_stopped; }
   bool   TargetReached() const { return m_targetReached; }
   bool   LockedDay() const { return m_lockedDay; }
   bool   HardFlattened() const { return m_hardFlattened; }
   double PeakEquity() const { return m_peakEquity; }
   int    TradesToday() const { return m_tradesToday; }
};

#endif
