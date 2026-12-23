//+------------------------------------------------------------------+
//| SignalEngine_TrendPullback.mqh — HTF trend + LTF pullback        |
//+------------------------------------------------------------------+
#ifndef FORGE_SIG_TREND_MQH
#define FORGE_SIG_TREND_MQH

#include "Common.mqh"
#include "RegimeFilter.mqh"

class CSignalTrendPullback
{
private:
   int    m_sessStart, m_sessEnd;
   double m_slBufAtr;
   double m_rr;
   double m_maxExtAtr;
   double m_minAtrPoints;
   int    m_useHtfBias;
   double m_atrRatioMin;
   double m_strengthMin;
   datetime m_lastSignalBar;

public:
   void Init(int sessStart, int sessEnd, double slBufAtr, double rr, double maxExtAtr,
             double minAtrPoints, int useHtfBias, double atrRatioMin=0.0, double strengthMin=0.0)
   {
      m_sessStart=sessStart; m_sessEnd=sessEnd; m_slBufAtr=slBufAtr; m_rr=rr;
      m_maxExtAtr=maxExtAtr; m_minAtrPoints=minAtrPoints; m_useHtfBias=useHtfBias;
      m_atrRatioMin=atrRatioMin; m_strengthMin=strengthMin;
      m_lastSignalBar = 0;
   }

   void Signal(const MarketCtx &ctx, SignalInfo &sig)
   {
      sig.valid = false;
      if(!ctx.ready) return;
      if(ctx.barTime == m_lastSignalBar) return;
      if(ctx.isRollover) return;
      // session window (UTC hours)
      if(m_sessStart < m_sessEnd)
      {
         if(ctx.utcHour < m_sessStart || ctx.utcHour >= m_sessEnd) return;
      }
      if(ctx.atr <= m_minAtrPoints * _Point) return;
      if(m_atrRatioMin > 0 && ctx.atrSlow > 0 && ctx.atr / ctx.atrSlow < m_atrRatioMin) return;

      int bias = 0;
      if(m_useHtfBias)
      {
         if(ctx.htfClose > ctx.htfEmaFast && ctx.htfEmaFast > ctx.htfEmaSlow && ctx.htfEmaFast > ctx.htfEmaFast3) bias = 1;
         else if(ctx.htfClose < ctx.htfEmaFast && ctx.htfEmaFast < ctx.htfEmaSlow && ctx.htfEmaFast < ctx.htfEmaFast3) bias = -1;
         if(bias != 0 && m_strengthMin > 0 && ctx.htfAtr > 0)
         {
            if(MathAbs(ctx.htfClose - ctx.htfEmaFast) / ctx.htfAtr < m_strengthMin) bias = 0;
         }
      }
      else bias = (ctx.emaFast > ctx.emaSlow ? 1 : (ctx.emaFast < ctx.emaSlow ? -1 : 0));
      if(bias == 0) return;

      if(bias > 0)
      {
         // pullback touched fast EMA on previous bar, current bar bullish reclaim
         bool touch = (ctx.prevLow <= ctx.emaFastPrev);
         bool reclaim = (ctx.close > ctx.open && ctx.close > ctx.emaFast);
         bool notExtended = (ctx.close - ctx.emaFast) <= m_maxExtAtr * ctx.atr;
         bool reclaimHigh = ctx.close > ctx.prevHigh;
         if(touch && reclaim && notExtended && reclaimHigh)
         {
            double swingLow = MathMin(ctx.low, ctx.prevLow);
            sig.valid = true; sig.dir = 1; sig.engine = ENG_TREND; sig.tag = "F1";
            sig.sl = swingLow - m_slBufAtr * ctx.atr;
            sig.tp = 0; // main computes TP from RR
            m_lastSignalBar = ctx.barTime;
         }
      }
      else
      {
         bool touch = (ctx.prevHigh >= ctx.emaFastPrev);
         bool reclaim = (ctx.close < ctx.open && ctx.close < ctx.emaFast);
         bool notExtended = (ctx.emaFast - ctx.close) <= m_maxExtAtr * ctx.atr;
         bool reclaimLow = ctx.close < ctx.prevLow;
         if(touch && reclaim && notExtended && reclaimLow)
         {
            double swingHigh = MathMax(ctx.high, ctx.prevHigh);
            sig.valid = true; sig.dir = -1; sig.engine = ENG_TREND; sig.tag = "F1";
            sig.sl = swingHigh + m_slBufAtr * ctx.atr;
            sig.tp = 0;
            m_lastSignalBar = ctx.barTime;
         }
      }
   }
   double RR() const { return m_rr; }
};

#endif
