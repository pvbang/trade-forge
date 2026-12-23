//+------------------------------------------------------------------+
//| SignalEngine_Orb.mqh — London opening range breakout             |
//+------------------------------------------------------------------+
#ifndef FORGE_SIG_ORB_MQH
#define FORGE_SIG_ORB_MQH

#include "Common.mqh"
#include "RegimeFilter.mqh"

class CSignalOrb
{
private:
   int    m_orStartUtc;     // hour UTC (e.g. 7)
   int    m_orMinutes;      // range window minutes (e.g. 30)
   int    m_breakEndUtc;    // last UTC hour for breakout entries (e.g. 12)
   double m_slBufAtr;
   double m_rr;
   double m_minRangeAtr;
   double m_maxRangeAtr;
   double m_breakBufferAtr;
   double m_minAtrPoints;
   int    m_day;
   double m_orHigh, m_orLow;
   bool   m_orSet, m_longDone, m_shortDone;

public:
   void Init(int orStartUtc, int orMinutes, int breakEndUtc, double slBufAtr, double rr,
             double minRangeAtr, double maxRangeAtr, double breakBufferAtr, double minAtrPoints)
   {
      m_orStartUtc=orStartUtc; m_orMinutes=orMinutes; m_breakEndUtc=breakEndUtc;
      m_slBufAtr=slBufAtr; m_rr=rr; m_minRangeAtr=minRangeAtr; m_maxRangeAtr=maxRangeAtr;
      m_breakBufferAtr=breakBufferAtr; m_minAtrPoints=minAtrPoints;
      m_day=-1; m_orHigh=0; m_orLow=0; m_orSet=false; m_longDone=false; m_shortDone=false;
   }

   void Signal(const MarketCtx &ctx, SignalInfo &sig)
   {
      sig.valid = false;
      if(!ctx.ready) return;
      if(ctx.atr <= m_minAtrPoints * _Point) return;

      MqlDateTime ud; TimeToStruct(ctx.utcNow, ud);
      int utcDay = (int)(ctx.utcNow / 86400);
      if(utcDay != m_day)
      {
         m_day = utcDay; m_orHigh = -1e18; m_orLow = 1e18; m_orSet = false;
         m_longDone = false; m_shortDone = false;
      }
      int minuteOfDay = ud.hour * 60 + ud.min;
      int orStart = m_orStartUtc * 60;
      int orEnd = orStart + m_orMinutes;

      // ctx.utcNow = decision time = close time of the last closed signal-TF bar.
      if(minuteOfDay > orStart && minuteOfDay <= orEnd)
      {
         m_orHigh = MathMax(m_orHigh, ctx.high);
         m_orLow  = MathMin(m_orLow,  ctx.low);
         m_orSet = true;
         return;
      }
      if(minuteOfDay > orEnd && minuteOfDay < m_breakEndUtc * 60 && m_orSet && m_orHigh > m_orLow)
      {
         double orRange = m_orHigh - m_orLow;
         if(orRange < m_minRangeAtr * ctx.atr || orRange > m_maxRangeAtr * ctx.atr) return;
         double buf = m_breakBufferAtr * ctx.atr;
         if(!m_longDone && ctx.close > m_orHigh + buf && ctx.close > ctx.open)
         {
            m_longDone = true;
            sig.valid = true; sig.dir = 1; sig.engine = ENG_ORB; sig.tag = "F3";
            sig.sl = m_orLow - m_slBufAtr * ctx.atr; sig.tp = 0;
            return;
         }
         if(!m_shortDone && ctx.close < m_orLow - buf && ctx.close < ctx.open)
         {
            m_shortDone = true;
            sig.valid = true; sig.dir = -1; sig.engine = ENG_ORB; sig.tag = "F3";
            sig.sl = m_orHigh + m_slBufAtr * ctx.atr; sig.tp = 0;
            return;
         }
      }
   }
   double RR() const { return m_rr; }
};

#endif
