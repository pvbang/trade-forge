//+------------------------------------------------------------------+
//| SignalEngine_LiquiditySweep.mqh — sweep & reject of key liquidity |
//+------------------------------------------------------------------+
#ifndef FORGE_SIG_SWEEP_MQH
#define FORGE_SIG_SWEEP_MQH

#include "Common.mqh"
#include "RegimeFilter.mqh"

class CSignalLiquiditySweep
{
private:
   int    m_sessStart, m_sessEnd;
   double m_slBufAtr;
   double m_rr;
   double m_minWickRatio;
   double m_minAtrPoints;
   int    m_levelMode;      // 0 = Asian range, 1 = PDH/PDL, 2 = both
   int    m_day;
   bool   m_aHighSwept, m_aLowSwept, m_pHighSwept, m_pLowSwept;
   bool   m_needReclaim;
   bool   m_confirmDir;

public:
   void Init(int sessStart, int sessEnd, double slBufAtr, double rr, double minWickRatio,
             double minAtrPoints, int levelMode, bool needReclaim, bool confirmDir)
   {
      m_sessStart=sessStart; m_sessEnd=sessEnd; m_slBufAtr=slBufAtr; m_rr=rr;
      m_minWickRatio=minWickRatio; m_minAtrPoints=minAtrPoints; m_levelMode=levelMode;
      m_needReclaim=needReclaim; m_confirmDir=confirmDir;
      m_day = -1; m_aHighSwept=m_aLowSwept=m_pHighSwept=m_pLowSwept=false;
   }

   void ResetDay(int day)
   {
      if(day != m_day)
      {
         m_day = day; m_aHighSwept=m_aLowSwept=m_pHighSwept=m_pLowSwept=false;
      }
   }

   void Signal(const MarketCtx &ctx, SignalInfo &sig)
   {
      sig.valid = false;
      if(!ctx.ready) return;
      if(ctx.isRollover) return;
      if(ctx.utcHour < m_sessStart || ctx.utcHour >= m_sessEnd) return;
      if(ctx.atr <= m_minAtrPoints * _Point) return;

      int utcDay = (int)(ctx.utcNow / 86400);
      // do not reset flags for the same UTC day; new day resets
      if(utcDay != m_day) { m_day = utcDay; m_aHighSwept=m_aLowSwept=m_pHighSwept=m_pLowSwept=false; }

      double range = ctx.high - ctx.low;
      if(range <= 0) return;
      double upperWick = ctx.high - MathMax(ctx.open, ctx.close);
      double lowerWick = MathMin(ctx.open, ctx.close) - ctx.low;
      double body = MathAbs(ctx.close - ctx.open);

      // --- Asian range levels
      if((m_levelMode == 0 || m_levelMode == 2) && ctx.asianValid)
      {
         if(!m_aHighSwept && ctx.high > ctx.asianHigh)
         {
            m_aHighSwept = true;
            bool reject = (ctx.close < ctx.asianHigh) && (upperWick / range >= m_minWickRatio);
            if(!m_needReclaim) reject = (ctx.close < ctx.asianHigh);
            if(reject && (!m_confirmDir || ctx.close < ctx.open))
            {
               sig.valid = true; sig.dir = -1; sig.engine = ENG_SWEEP; sig.tag = "F2A";
               sig.sl = ctx.high + m_slBufAtr * ctx.atr; sig.tp = 0;
               return;
            }
         }
         if(!m_aLowSwept && ctx.low < ctx.asianLow)
         {
            m_aLowSwept = true;
            bool reject = (ctx.close > ctx.asianLow) && (lowerWick / range >= m_minWickRatio);
            if(!m_needReclaim) reject = (ctx.close > ctx.asianLow);
            if(reject && (!m_confirmDir || ctx.close > ctx.open))
            {
               sig.valid = true; sig.dir = 1; sig.engine = ENG_SWEEP; sig.tag = "F2A";
               sig.sl = ctx.low - m_slBufAtr * ctx.atr; sig.tp = 0;
               return;
            }
         }
      }
      // --- Previous day high/low
      if((m_levelMode == 1 || m_levelMode == 2) && ctx.pdh > 0 && ctx.pdl > 0)
      {
         if(!m_pHighSwept && ctx.high > ctx.pdh)
         {
            m_pHighSwept = true;
            bool reject = (ctx.close < ctx.pdh) && (upperWick / range >= m_minWickRatio);
            if(!m_needReclaim) reject = (ctx.close < ctx.pdh);
            if(reject && (!m_confirmDir || ctx.close < ctx.open))
            {
               sig.valid = true; sig.dir = -1; sig.engine = ENG_SWEEP; sig.tag = "F2B";
               sig.sl = ctx.high + m_slBufAtr * ctx.atr; sig.tp = 0;
               return;
            }
         }
         if(!m_pLowSwept && ctx.low < ctx.pdl)
         {
            m_pLowSwept = true;
            bool reject = (ctx.close > ctx.pdl) && (lowerWick / range >= m_minWickRatio);
            if(!m_needReclaim) reject = (ctx.close > ctx.pdl);
            if(reject && (!m_confirmDir || ctx.close > ctx.open))
            {
               sig.valid = true; sig.dir = 1; sig.engine = ENG_SWEEP; sig.tag = "F2B";
               sig.sl = ctx.low - m_slBufAtr * ctx.atr; sig.tp = 0;
               return;
            }
         }
      }
   }
   double RR() const { return m_rr; }
};

#endif
