//+------------------------------------------------------------------+
//| SignalEngine_TrendLimit.mqh — F4: HTF trend pullback via resting |
//| limit order at EMA20 (tight structural SL, ATR trailing exit).   |
//+------------------------------------------------------------------+
#ifndef FORGE_SIG_TRENDLIMIT_MQH
#define FORGE_SIG_TRENDLIMIT_MQH

#include "Common.mqh"
#include "RegimeFilter.mqh"

class CSignalTrendLimit
{
private:
   int    m_sessStart, m_sessEnd;
   int    m_slLookback;
   double m_slBufAtr;
   double m_atrRatioMin;
   double m_strengthMin;
   double m_minRiskAtr;
   double m_maxRiskAtr;
   double m_minAtrPoints;
   datetime m_lastSignalBar;

public:
   void Init(int sessStart, int sessEnd, int slLookback, double slBufAtr, double atrRatioMin,
             double strengthMin, double minRiskAtr, double maxRiskAtr, double minAtrPoints)
   {
      m_sessStart = sessStart; m_sessEnd = sessEnd;
      m_slLookback = slLookback; m_slBufAtr = slBufAtr;
      m_atrRatioMin = atrRatioMin; m_strengthMin = strengthMin;
      m_minRiskAtr = minRiskAtr; m_maxRiskAtr = maxRiskAtr;
      m_minAtrPoints = minAtrPoints;
      m_lastSignalBar = 0;
   }

   // Evaluates closed-bar signal; produces a resting limit order request (sig.limitPrice > 0).
   void Signal(const MarketCtx &ctx, SignalInfo &sig)
   {
      sig.valid = false; sig.limitPrice = 0;
      if(!ctx.ready) return;
      if(ctx.barTime == m_lastSignalBar) return;
      if(ctx.isRollover) return;
      if(ctx.utcHour < m_sessStart || ctx.utcHour >= m_sessEnd) return;
      if(ctx.atr <= m_minAtrPoints * _Point) return;
      if(m_atrRatioMin > 0 && ctx.atrSlow > 0 && ctx.atr / ctx.atrSlow < m_atrRatioMin) return;
      if(ctx.htfAtr <= 0) return;

      int bias = 0;
      if(ctx.htfClose > ctx.htfEmaFast && ctx.htfEmaFast > ctx.htfEmaSlow && ctx.htfEmaFast > ctx.htfEmaFast3) bias = 1;
      else if(ctx.htfClose < ctx.htfEmaFast && ctx.htfEmaFast < ctx.htfEmaSlow && ctx.htfEmaFast < ctx.htfEmaFast3) bias = -1;
      if(bias == 0) return;
      if(m_strengthMin > 0 && MathAbs(ctx.htfClose - ctx.htfEmaFast) / ctx.htfAtr < m_strengthMin) return;

      int lb = m_slLookback;
      if(lb < 1) lb = 1;
      if(lb > 16) lb = 16;

      if(bias > 0)
      {
         // whole signal bar must sit above EMA20 -> place BUY LIMIT at EMA20
         if(ctx.low <= ctx.emaFast) return;
         double limit = NormalizePrice(ctx.emaFast, _Digits);
         double swLow = ctx.histLow[0];
         for(int k = 1; k < lb; k++) if(ctx.histLow[k] < swLow) swLow = ctx.histLow[k];
         double sl = NormalizePrice(swLow - m_slBufAtr * ctx.atr, _Digits);
         double risk = limit - sl;
         if(risk <= 0) return;
         if(risk < m_minRiskAtr * ctx.atr) return;
         if(risk > m_maxRiskAtr * ctx.atr) return;
         sig.valid = true; sig.dir = 1; sig.engine = ENG_TRENDLIMIT; sig.tag = "F4L";
         sig.limitPrice = limit; sig.sl = sl; sig.tp = 0;
         m_lastSignalBar = ctx.barTime;
      }
      else
      {
         if(ctx.high >= ctx.emaFast) return;
         double limit = NormalizePrice(ctx.emaFast, _Digits);
         double swHigh = ctx.histHigh[0];
         for(int k = 1; k < lb; k++) if(ctx.histHigh[k] > swHigh) swHigh = ctx.histHigh[k];
         double sl = NormalizePrice(swHigh + m_slBufAtr * ctx.atr, _Digits);
         double risk = sl - limit;
         if(risk <= 0) return;
         if(risk < m_minRiskAtr * ctx.atr) return;
         if(risk > m_maxRiskAtr * ctx.atr) return;
         sig.valid = true; sig.dir = -1; sig.engine = ENG_TRENDLIMIT; sig.tag = "F4S";
         sig.limitPrice = limit; sig.sl = sl; sig.tp = 0;
         m_lastSignalBar = ctx.barTime;
      }
   }
};

#endif
