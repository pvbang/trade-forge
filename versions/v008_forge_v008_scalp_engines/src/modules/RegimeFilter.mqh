//+------------------------------------------------------------------+
//| RegimeFilter.mqh — market context on closed bars (no lookahead)  |
//+------------------------------------------------------------------+
#ifndef FORGE_REGIME_MQH
#define FORGE_REGIME_MQH

#include "Common.mqh"

struct MarketCtx
{
   bool     ready;
   // last closed signal-TF bar
   datetime barTime;
   double   open, high, low, close;
   double   prevHigh, prevLow, prevClose;
   double   histHigh[16];   // histHigh[0] = last closed bar high, [1] previous...
   double   histLow[16];
   double   atr;            // signal TF ATR (closed bar)
   double   atrPrev;        // previous bar ATR (slope check)
   double   atrSlow;        // slow ATR (regime volatility baseline)
   double   emaFast, emaSlow;
   double   emaFastPrev, emaSlowPrev;
   // HTF context (H1 last closed)
   double   htfEmaFast, htfEmaSlow, htfClose, htfAtr;
   double   htfEmaFast3;    // 3 bars ago
   // Daily levels
   double   pdh, pdl, d1Atr;
   // Session context (UTC)
   datetime utcNow;
   int      utcHour;
   bool     isAsian, isLondon, isOverlap, isNY, isRollover;
   // Asian range for current UTC day (valid after 07:00 UTC)
   double   asianHigh, asianLow;
   bool     asianValid;
};

class CRegimeFilter
{
private:
   ENUM_TIMEFRAMES m_tf;
   ENUM_TIMEFRAMES m_htf;
   int m_hAtr, m_hAtrSlow, m_hEmaFast, m_hEmaSlow, m_hHtfFast, m_hHtfSlow, m_hHtfAtr;
   int m_tzMode;

   double BufLast(int handle)
   {
      double b[2];
      if(handle == INVALID_HANDLE) return 0;
      if(CopyBuffer(handle, 0, 1, 1, b) != 1) return 0;
      return b[0];
   }
   double BufShift(int handle, int shift)
   {
      double b[1];
      if(handle == INVALID_HANDLE) return 0;
      if(CopyBuffer(handle, 0, shift, 1, b) != 1) return 0;
      return b[0];
   }

public:
   bool Init(ENUM_TIMEFRAMES tf, ENUM_TIMEFRAMES htf, int atrP, int atrSlowP, int emaFastP, int emaSlowP,
             int htfFastP, int htfSlowP, int htfAtrP, int tzMode)
   {
      m_tf = tf; m_htf = htf; m_tzMode = tzMode;
      m_hAtr     = iATR(_Symbol, tf, atrP);
      m_hAtrSlow = iATR(_Symbol, tf, atrSlowP);
      m_hEmaFast = iMA(_Symbol, tf, emaFastP, 0, MODE_EMA, PRICE_CLOSE);
      m_hEmaSlow = iMA(_Symbol, tf, emaSlowP, 0, MODE_EMA, PRICE_CLOSE);
      m_hHtfFast = iMA(_Symbol, htf, htfFastP, 0, MODE_EMA, PRICE_CLOSE);
      m_hHtfSlow = iMA(_Symbol, htf, htfSlowP, 0, MODE_EMA, PRICE_CLOSE);
      m_hHtfAtr  = iATR(_Symbol, htf, htfAtrP);
      if(m_hAtr == INVALID_HANDLE || m_hAtrSlow == INVALID_HANDLE || m_hEmaFast == INVALID_HANDLE || m_hEmaSlow == INVALID_HANDLE ||
         m_hHtfFast == INVALID_HANDLE || m_hHtfSlow == INVALID_HANDLE || m_hHtfAtr == INVALID_HANDLE)
         return false;
      return true;
   }

   void Deinit()
   {
      if(m_hAtr != INVALID_HANDLE) IndicatorRelease(m_hAtr);
      if(m_hAtrSlow != INVALID_HANDLE) IndicatorRelease(m_hAtrSlow);
      if(m_hEmaFast != INVALID_HANDLE) IndicatorRelease(m_hEmaFast);
      if(m_hEmaSlow != INVALID_HANDLE) IndicatorRelease(m_hEmaSlow);
      if(m_hHtfFast != INVALID_HANDLE) IndicatorRelease(m_hHtfFast);
      if(m_hHtfSlow != INVALID_HANDLE) IndicatorRelease(m_hHtfSlow);
      if(m_hHtfAtr != INVALID_HANDLE) IndicatorRelease(m_hHtfAtr);
   }

   ENUM_TIMEFRAMES TF() const { return m_tf; }
   ENUM_TIMEFRAMES HTF() const { return m_htf; }
   int TZMode() const { return m_tzMode; }

   // Refresh context from CLOSED bars only. Call at start of each new signal-TF bar.
   bool Refresh(MarketCtx &ctx)
   {
      ctx.ready = false;
      MqlRates r[];
      if(CopyRates(_Symbol, m_tf, 1, 250, r) < 60) return false;
      int n = ArraySize(r);
      ctx.barTime   = r[n-1].time;
      ctx.open      = r[n-1].open;
      ctx.high      = r[n-1].high;
      ctx.low       = r[n-1].low;
      ctx.close     = r[n-1].close;
      ctx.prevHigh  = r[n-2].high;
      ctx.prevLow   = r[n-2].low;
      ctx.prevClose = r[n-2].close;
      for(int hk = 0; hk < 16; hk++)
      {
         if(n-1-hk >= 0) { ctx.histHigh[hk] = r[n-1-hk].high; ctx.histLow[hk] = r[n-1-hk].low; }
         else { ctx.histHigh[hk] = r[0].high; ctx.histLow[hk] = r[0].low; }
      }

      ctx.atr           = BufShift(m_hAtr, 1);
      ctx.atrPrev       = BufShift(m_hAtr, 2);
      ctx.atrSlow       = BufShift(m_hAtrSlow, 1);
      ctx.emaFast       = BufShift(m_hEmaFast, 1);
      ctx.emaFastPrev   = BufShift(m_hEmaFast, 2);
      ctx.emaSlow       = BufShift(m_hEmaSlow, 1);
      ctx.emaSlowPrev   = BufShift(m_hEmaSlow, 2);

      MqlRates h[];
      if(CopyRates(_Symbol, m_htf, 1, 100, h) < 10) return false;
      int nh = ArraySize(h);
      ctx.htfClose = h[nh-1].close;
      ctx.htfEmaFast = BufShift(m_hHtfFast, 1);
      ctx.htfEmaSlow = BufShift(m_hHtfSlow, 1);
      ctx.htfEmaFast3 = BufShift(m_hHtfFast, 4);
      ctx.htfAtr = BufShift(m_hHtfAtr, 1);
      if(ctx.atr <= 0 || ctx.htfEmaFast <= 0 || ctx.htfEmaSlow <= 0) return false;

      // Daily levels from completed D1 bars (shift 1 = yesterday)
      MqlRates d[];
      if(CopyRates(_Symbol, PERIOD_D1, 1, 20, d) >= 2)
      {
         int nd = ArraySize(d);
         ctx.pdh = d[nd-1].high;
         ctx.pdl = d[nd-1].low;
         double trSum = 0;
         for(int i = nd-1; i >= MathMax(0, nd-15); i--)
         {
            double tr = d[i].high - d[i].low;
            if(i > 0)
            {
               tr = MathMax(tr, MathMax(MathAbs(d[i].high - d[i-1].close), MathAbs(d[i].low - d[i-1].close)));
            }
            trSum += tr;
         }
         ctx.d1Atr = trSum / 14.0;
      }
      else { ctx.pdh = 0; ctx.pdl = 0; ctx.d1Atr = 0; }

      // Session context from bar close time in UTC.
      // Bar close time = barTime + tf seconds; approximate decision time = barTime + tf.
      datetime serverDecisionTime = ctx.barTime + PeriodSeconds(m_tf);
      ctx.utcNow = ServerToUtc(serverDecisionTime, m_tzMode);
      ctx.utcHour = HourOfDay(ctx.utcNow);
      ctx.isAsian    = (ctx.utcHour >= 0 && ctx.utcHour < 7);
      ctx.isLondon   = (ctx.utcHour >= 7 && ctx.utcHour < 12);
      ctx.isOverlap  = (ctx.utcHour >= 12 && ctx.utcHour < 16);
      ctx.isNY       = (ctx.utcHour >= 16 && ctx.utcHour < 21);
      ctx.isRollover = (ctx.utcHour >= 21);

      // Asian range of current UTC day: bars whose CLOSE time <= 07:00 UTC of same UTC day.
      ctx.asianHigh = 0; ctx.asianLow = 0; ctx.asianValid = false;
      MqlDateTime ud; TimeToStruct(ctx.utcNow, ud);
      datetime utcDayStart = ctx.utcNow - (ud.hour*3600 + ud.min*60 + ud.sec);
      datetime utcAsianEnd = utcDayStart + 7*3600;
      double ah = -1e18, al = 1e18; int cnt = 0;
      for(int i = n-1; i >= 0; i--)
      {
         datetime barCloseUtc = ServerToUtc(r[i].time + PeriodSeconds(m_tf), m_tzMode);
         if(barCloseUtc >= utcDayStart && barCloseUtc <= utcAsianEnd)
         {
            ah = MathMax(ah, r[i].high);
            al = MathMin(al, r[i].low);
            cnt++;
         }
         if(barCloseUtc < utcDayStart) break;
      }
      if(cnt >= 8)
      {
         ctx.asianHigh = ah; ctx.asianLow = al; ctx.asianValid = true;
      }
      // time zone of ctx: make asian valid only after 07:00 UTC
      if(ctx.utcHour < 7) ctx.asianValid = false;

      ctx.ready = true;
      return true;
   }
};

#endif
