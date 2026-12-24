//+------------------------------------------------------------------+
//| TrendEngine.mqh — Trend Pullback + ATR trail (Forge F1plus)      |
//| Ported from Forge EA (validated v004/v007 config):               |
//|  H1 EMA50/100 bias + strength >=0.8; M15 EMA20 pullback reclaim  |
//|  in 12-20 UTC; ATR(14)/ATR(50)>=1.0; SL swing +/-0.25*ATR;       |
//|  no fixed TP; ATR trail 2.5xATR from +0.5R on closed bars;       |
//|  time exit 96 M15 bars. Single position, magic = base magic.     |
//+------------------------------------------------------------------+
#ifndef QN_TREND_MQH
#define QN_TREND_MQH

#include "Exec.mqh"

#define QN_TR_SESS_START_UTC   12
#define QN_TR_SESS_END_UTC     20
#define QN_TR_SL_BUF_ATR       0.25
#define QN_TR_MAX_EXT_ATR      1.5
#define QN_TR_MIN_ATR_POINTS   100.0
#define QN_TR_ATR_RATIO_MIN    1.0
#define QN_TR_STRENGTH_MIN     0.8
#define QN_TR_TRAIL_START_R    0.5
#define QN_TR_TRAIL_ATR_MULT   2.5
#define QN_TR_TRAIL_TIGHTEN_PTS 20.0
#define QN_TR_MAX_BARS         96
#define QN_TR_SPREAD_MAX       60

int      g_trHAtr = INVALID_HANDLE;
int      g_trHAtrSlow = INVALID_HANDLE;
int      g_trHEmaFast = INVALID_HANDLE;
int      g_trHEmaSlow = INVALID_HANDLE;
int      g_trHHtfFast = INVALID_HANDLE;
int      g_trHHtfSlow = INVALID_HANDLE;
int      g_trHHtfAtr = INVALID_HANDLE;

struct QNTrendCtx
{
   bool     ready;
   datetime barTime;
   double   open, high, low, close, prevHigh, prevLow;
   double   atr, atrSlow, emaFast, emaFastPrev;
   double   htfClose, htfEmaFast, htfEmaSlow, htfEmaFast3, htfAtr;
   int      utcHour;
};

QNTrendCtx g_trCtx;
datetime   g_trLastBar = 0;
datetime   g_trLastSignalBar = 0;
bool       g_trHas = false;
ulong      g_trTicket = 0;
int        g_trDir = 0;
double     g_trEntry = 0.0;
double     g_trRisk = 0.0;
datetime   g_trOpenTime = 0;
datetime   g_trLastCloseTry = 0;
int        g_trPendDir = 0;          // pending market entry after a transient send failure
double     g_trPendSl = 0.0;
datetime   g_trPendBar = 0;
int        g_trPendTries = 0;
datetime   g_trPendLastTry = 0;

//--- UTC conversion (EU DST, server = UTC+2 winter / UTC+3 summer)
datetime QN_LastSundayOfMonth(int year, int month)
{
   MqlDateTime d;
   d.year = year; d.mon = month; d.day = 31; d.hour = 0; d.min = 0; d.sec = 0;
   datetime t = StructToTime(d);
   MqlDateTime d2;
   TimeToStruct(t, d2);
   d2.hour = 0;
   int wd = (int)d2.day_of_week;
   d2.day -= wd;
   return StructToTime(d2);
}

bool QN_IsEuDstUtc(datetime utc)
{
   MqlDateTime d;
   TimeToStruct(utc, d);
   if(d.mon < 3 || d.mon > 10) return false;
   if(d.mon > 3 && d.mon < 10) return true;
   datetime start = QN_LastSundayOfMonth(d.year, 3) + 3600;
   datetime end   = QN_LastSundayOfMonth(d.year, 10) + 3600;
   return (utc >= start && utc < end);
}

datetime QN_ServerToUtc(datetime serverTime)
{
   datetime approx = serverTime - 2 * 3600;
   if(QN_IsEuDstUtc(approx - 3600)) return serverTime - 3 * 3600;
   return serverTime - 2 * 3600;
}

int QN_HourOfDay(datetime t)
{
   MqlDateTime d;
   TimeToStruct(t, d);
   return d.hour;
}

bool QN_TrendInit()
{
   g_trHAtr     = iATR(_Symbol, PERIOD_M15, 14);
   g_trHAtrSlow = iATR(_Symbol, PERIOD_M15, 50);
   g_trHEmaFast = iMA(_Symbol, PERIOD_M15, 20, 0, MODE_EMA, PRICE_CLOSE);
   g_trHEmaSlow = iMA(_Symbol, PERIOD_M15, 50, 0, MODE_EMA, PRICE_CLOSE);
   g_trHHtfFast = iMA(_Symbol, PERIOD_H1, 50, 0, MODE_EMA, PRICE_CLOSE);
   g_trHHtfSlow = iMA(_Symbol, PERIOD_H1, 100, 0, MODE_EMA, PRICE_CLOSE);
   g_trHHtfAtr  = iATR(_Symbol, PERIOD_H1, 14);
   if(g_trHAtr == INVALID_HANDLE || g_trHAtrSlow == INVALID_HANDLE ||
      g_trHEmaFast == INVALID_HANDLE || g_trHEmaSlow == INVALID_HANDLE ||
      g_trHHtfFast == INVALID_HANDLE || g_trHHtfSlow == INVALID_HANDLE ||
      g_trHHtfAtr == INVALID_HANDLE) return false;
   g_trLastBar = 0; g_trLastSignalBar = 0;
   g_trHas = false; g_trTicket = 0; g_trDir = 0; g_trEntry = 0; g_trRisk = 0;
   g_trOpenTime = 0; g_trLastCloseTry = 0;
   g_trPendDir = 0; g_trPendSl = 0.0; g_trPendBar = 0; g_trPendTries = 0; g_trPendLastTry = 0;
   g_trCtx.ready = false;
   return true;
}

void QN_TrendDeinit()
{
   if(g_trHAtr != INVALID_HANDLE) IndicatorRelease(g_trHAtr);
   if(g_trHAtrSlow != INVALID_HANDLE) IndicatorRelease(g_trHAtrSlow);
   if(g_trHEmaFast != INVALID_HANDLE) IndicatorRelease(g_trHEmaFast);
   if(g_trHEmaSlow != INVALID_HANDLE) IndicatorRelease(g_trHEmaSlow);
   if(g_trHHtfFast != INVALID_HANDLE) IndicatorRelease(g_trHHtfFast);
   if(g_trHHtfSlow != INVALID_HANDLE) IndicatorRelease(g_trHHtfSlow);
   if(g_trHHtfAtr != INVALID_HANDLE) IndicatorRelease(g_trHHtfAtr);
}

double QN_Buf(int handle, int shift)
{
   double b[1];
   if(handle == INVALID_HANDLE) return 0.0;
   if(CopyBuffer(handle, 0, shift, 1, b) != 1) return 0.0;
   return b[0];
}

//--- refresh context from closed M15/H1 bars (reference RegimeFilter.Refresh)
bool QN_TrendRefreshCtx()
{
   g_trCtx.ready = false;
   MqlRates r[];
   int n = CopyRates(_Symbol, PERIOD_M15, 1, 250, r);
   if(n < 60) return false;
   g_trCtx.barTime  = r[n - 1].time;
   g_trCtx.open     = r[n - 1].open;
   g_trCtx.high     = r[n - 1].high;
   g_trCtx.low      = r[n - 1].low;
   g_trCtx.close    = r[n - 1].close;
   g_trCtx.prevHigh = r[n - 2].high;
   g_trCtx.prevLow  = r[n - 2].low;

   g_trCtx.atr         = QN_Buf(g_trHAtr, 1);
   g_trCtx.atrSlow     = QN_Buf(g_trHAtrSlow, 1);
   g_trCtx.emaFast     = QN_Buf(g_trHEmaFast, 1);
   g_trCtx.emaFastPrev = QN_Buf(g_trHEmaFast, 2);

   MqlRates h[];
   int nh = CopyRates(_Symbol, PERIOD_H1, 1, 100, h);
   if(nh < 10) return false;
   g_trCtx.htfClose    = h[nh - 1].close;
   g_trCtx.htfEmaFast  = QN_Buf(g_trHHtfFast, 1);
   g_trCtx.htfEmaSlow  = QN_Buf(g_trHHtfSlow, 1);
   g_trCtx.htfEmaFast3 = QN_Buf(g_trHHtfFast, 4);
   g_trCtx.htfAtr      = QN_Buf(g_trHHtfAtr, 1);
   if(g_trCtx.atr <= 0.0 || g_trCtx.htfEmaFast <= 0.0 || g_trCtx.htfEmaSlow <= 0.0) return false;

   datetime serverDecision = g_trCtx.barTime + PeriodSeconds(PERIOD_M15);
   g_trCtx.utcHour = QN_HourOfDay(QN_ServerToUtc(serverDecision));
   g_trCtx.ready = true;
   return true;
}

//--- signal (reference CSignalTrendPullback::Signal). Returns +1/-1 and out SL.
int QN_TrendSignal(double &slOut)
{
   slOut = 0.0;
   if(!g_trCtx.ready) return 0;
   if(g_trCtx.barTime == g_trLastSignalBar) return 0;
   if(g_trCtx.utcHour >= 21) return 0;   // rollover
   if(g_trCtx.utcHour < QN_TR_SESS_START_UTC || g_trCtx.utcHour >= QN_TR_SESS_END_UTC) return 0;
   if(g_trCtx.atr <= QN_TR_MIN_ATR_POINTS * _Point) return 0;
   if(g_trCtx.atrSlow > 0.0 && g_trCtx.atr / g_trCtx.atrSlow < QN_TR_ATR_RATIO_MIN) return 0;

   int bias = 0;
   if(g_trCtx.htfClose > g_trCtx.htfEmaFast && g_trCtx.htfEmaFast > g_trCtx.htfEmaSlow &&
      g_trCtx.htfEmaFast > g_trCtx.htfEmaFast3) bias = 1;
   else if(g_trCtx.htfClose < g_trCtx.htfEmaFast && g_trCtx.htfEmaFast < g_trCtx.htfEmaSlow &&
           g_trCtx.htfEmaFast < g_trCtx.htfEmaFast3) bias = -1;
   if(bias != 0 && g_trCtx.htfAtr > 0.0)
   {
      if(MathAbs(g_trCtx.htfClose - g_trCtx.htfEmaFast) / g_trCtx.htfAtr < QN_TR_STRENGTH_MIN) bias = 0;
   }
   if(bias == 0) return 0;

   if(bias > 0)
   {
      bool touch = (g_trCtx.prevLow <= g_trCtx.emaFastPrev);
      bool reclaim = (g_trCtx.close > g_trCtx.open && g_trCtx.close > g_trCtx.emaFast);
      bool notExtended = (g_trCtx.close - g_trCtx.emaFast) <= QN_TR_MAX_EXT_ATR * g_trCtx.atr;
      bool reclaimHigh = g_trCtx.close > g_trCtx.prevHigh;
      if(touch && reclaim && notExtended && reclaimHigh)
      {
         double swingLow = MathMin(g_trCtx.low, g_trCtx.prevLow);
         slOut = swingLow - QN_TR_SL_BUF_ATR * g_trCtx.atr;
         return 1;
      }
   }
   else
   {
      bool touch = (g_trCtx.prevHigh >= g_trCtx.emaFastPrev);
      bool reclaim = (g_trCtx.close < g_trCtx.open && g_trCtx.close < g_trCtx.emaFast);
      bool notExtended = (g_trCtx.emaFast - g_trCtx.close) <= QN_TR_MAX_EXT_ATR * g_trCtx.atr;
      bool reclaimLow = g_trCtx.close < g_trCtx.prevLow;
      if(touch && reclaim && notExtended && reclaimLow)
      {
         double swingHigh = MathMax(g_trCtx.high, g_trCtx.prevHigh);
         slOut = swingHigh + QN_TR_SL_BUF_ATR * g_trCtx.atr;
         return -1;
      }
   }
   return 0;
}

//--- risk-based lot sizing compatible with Forge RiskSizer (reject below min, margin cap 80%)
double QN_TrendLot(int dir, double entry, double sl)
{
   if(g_blFixedMode) return BL_NormLot(g_blFixedLot);
   double dist = MathAbs(entry - sl);
   if(dist <= 0.0 || g_blTickSize <= 0.0 || g_blTickValue <= 0.0) return 0.0;
   double lossPerLot = (dist / g_blTickSize) * g_blTickValue;
   if(lossPerLot <= 0.0) return 0.0;
   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   double eq  = AccountInfoDouble(ACCOUNT_EQUITY);
   double base = MathMin(bal, eq);
   if(base <= 0.0) base = eq;
   double riskMoney = base * g_blRiskPct / 100.0;
   double lot = riskMoney / lossPerLot;
   lot = MathFloor(lot / g_blLotStep + 1e-9) * g_blLotStep;
   lot = NormalizeDouble(lot, g_blLotDigits);
   if(lot < g_blLotMin) return 0.0;
   if(lot > g_blLotMax) lot = g_blLotMax;
   double margin = 0.0;
   ENUM_ORDER_TYPE ot = (dir > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double price = (dir > 0) ? SymbolInfoDouble(_Symbol, SYMBOL_ASK) : SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(!OrderCalcMargin(ot, _Symbol, lot, price, margin)) return 0.0;
   double freeMargin = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   if(margin > freeMargin * 0.8)
   {
      if(margin <= 0.0) return 0.0;
      lot = MathFloor(lot * (freeMargin * 0.8 / margin) / g_blLotStep) * g_blLotStep;
      lot = NormalizeDouble(lot, g_blLotDigits);
      if(lot < g_blLotMin) return 0.0;
   }
   return lot;
}

void QN_TrendClearState()
{
   g_trHas = false; g_trTicket = 0; g_trDir = 0; g_trEntry = 0.0; g_trRisk = 0.0;
   g_trOpenTime = 0; g_trLastCloseTry = 0;
}

void QN_TrendSync()
{
   if(g_trHas && g_trTicket != 0 && PositionSelectByTicket(g_trTicket)) return;
   // look for a position of the trend engine (magic = base magic)
   QN_TrendClearState();
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != g_blMagic) continue;
      g_trHas = true;
      g_trTicket = tk;
      g_trDir = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? 1 : -1;
      g_trEntry = PositionGetDouble(POSITION_PRICE_OPEN);
      double sl = PositionGetDouble(POSITION_SL);
      g_trRisk = MathAbs(g_trEntry - sl);
      g_trOpenTime = (datetime)PositionGetInteger(POSITION_TIME);
      if(g_trRisk <= 0.0) g_trRisk = 1.0 * _Point;
      break;
   }
}

//--- manage open position: time exit + ATR trail on closed bars (reference ExitManager)
void QN_TrendManage(datetime now, bool newBar)
{
   QN_TrendSync();
   if(!g_trHas) return;
   if(!PositionSelectByTicket(g_trTicket)) { QN_TrendClearState(); return; }
   double sl = PositionGetDouble(POSITION_SL);
   double tp = PositionGetDouble(POSITION_TP);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double cur = (g_trDir > 0) ? bid : ask;
   if(g_trRisk <= 0.0) { QN_TrendClearState(); return; }

   double ref = (newBar && g_trCtx.close > 0.0) ? g_trCtx.close : cur;
   double profitDist = (g_trDir > 0) ? (ref - g_trEntry) : (g_trEntry - ref);
   double rMult = profitDist / g_trRisk;

   // time exit after 96 M15 bars
   if(g_trOpenTime > 0)
   {
      int barsHeld = (int)((now - g_trOpenTime) / PeriodSeconds(PERIOD_M15));
      if(barsHeld >= QN_TR_MAX_BARS)
      {
         if(g_trLastCloseTry != 0 && now - g_trLastCloseTry < 5) return;
         g_trLastCloseTry = now;
         if(BL_ClosePosition(g_trTicket, "QN|trend-time")) QN_TrendClearState();
         return;
      }
   }

   // ATR trail (bar close, from +0.5R)
   if(newBar && rMult >= QN_TR_TRAIL_START_R && g_trCtx.atr > 0.0)
   {
      double newSl = (g_trDir > 0) ? (ref - QN_TR_TRAIL_ATR_MULT * g_trCtx.atr)
                                   : (ref + QN_TR_TRAIL_ATR_MULT * g_trCtx.atr);
      double tighten = QN_TR_TRAIL_TIGHTEN_PTS * _Point;
      bool better = (g_trDir > 0) ? (newSl > sl + tighten) : (newSl < sl - tighten || sl == 0.0);
      if(better) BL_ModifySLTP(g_trTicket, newSl, tp, true);
   }
}

void QN_TrendClearPending()
{
   g_trPendDir = 0; g_trPendSl = 0.0; g_trPendBar = 0; g_trPendTries = 0; g_trPendLastTry = 0;
}

//--- send the market entry for a signal; transient failures are retried within the same bar
bool QN_TrendTrySend(datetime now, int dir, double sl, datetime barTime)
{
   if(g_trHas) { QN_TrendClearPending(); return false; }
   long spread = SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
   int spreadLimit = (int)MathMin((double)g_blMaxSpreadPts, (double)QN_TR_SPREAD_MAX);
   if(spread > spreadLimit) { QN_TrendClearPending(); return false; }
   MqlDateTime ud;
   TimeToStruct(QN_ServerToUtc(now), ud);
   if(ud.day_of_week == 0 || ud.day_of_week == 6) { QN_TrendClearPending(); return false; }

   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double entry = (dir > 0) ? ask : bid;
   if(entry <= 0.0) return false;
   if(dir > 0 && sl >= entry - BL_MinStopDistance()) { QN_TrendClearPending(); return false; }
   if(dir < 0 && sl <= entry + BL_MinStopDistance()) { QN_TrendClearPending(); return false; }
   double lot = QN_TrendLot(dir, entry, sl);
   if(lot <= 0.0) { QN_TrendClearPending(); return false; }

   g_trPendLastTry = now;
   ulong posOut = 0;
   if(!BL_SendMarket(dir > 0, lot, sl, 0.0, g_blMagic, "QN|TREND", posOut))
   {
      bool transient = BL_IsTransientRetcode(g_blLastRetcode);
      if(transient && g_trPendTries + 1 < 6)
      {
         g_trPendDir = dir; g_trPendSl = sl; g_trPendBar = barTime;
         g_trPendTries++;
         return false;   // retry on following ticks inside the same signal bar
      }
      QN_TrendClearPending();
      return false;
   }
   QN_TrendClearPending();
   g_trLastSignalBar = barTime;
   // adopt the newly opened position
   bool adopted = false;
   if(posOut != 0 && PositionSelectByTicket(posOut))
   {
      g_trHas = true; g_trTicket = posOut; g_trDir = dir;
      g_trEntry = PositionGetDouble(POSITION_PRICE_OPEN);
      g_trRisk = MathAbs(g_trEntry - sl);
      if(g_trRisk <= 0.0) g_trRisk = MathAbs(entry - sl);
      g_trOpenTime = barTime + PeriodSeconds(PERIOD_M15);
      g_trLastCloseTry = 0;
      adopted = true;
   }
   if(!adopted)
   {
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         ulong tk = PositionGetTicket(i);
         if(tk == 0) continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != g_blMagic) continue;
         if(g_trHas && g_trTicket == tk) continue;
         g_trHas = true; g_trTicket = tk; g_trDir = dir;
         g_trEntry = PositionGetDouble(POSITION_PRICE_OPEN);
         g_trRisk = MathAbs(g_trEntry - sl);
         if(g_trRisk <= 0.0) g_trRisk = MathAbs(entry - sl);
         g_trOpenTime = barTime + PeriodSeconds(PERIOD_M15);
         g_trLastCloseTry = 0;
         break;
      }
   }
   return true;
}

void QN_TrendTryEntry(datetime now)
{
   if(g_trHas) { QN_TrendClearPending(); return; }
   if(!g_trCtx.ready) return;
   double sl = 0.0;
   int dir = QN_TrendSignal(sl);
   if(dir == 0) return;
   g_trPendDir = dir; g_trPendSl = sl; g_trPendBar = g_trCtx.barTime; g_trPendTries = 0;
   QN_TrendTrySend(now, dir, sl, g_trCtx.barTime);
}

void QN_TrendOnTick(datetime now)
{
   datetime bar0 = iTime(_Symbol, PERIOD_M15, 0);
   bool newBar = (bar0 > 0 && bar0 != g_trLastBar);
   if(newBar)
   {
      g_trLastBar = bar0;
      QN_TrendRefreshCtx();
   }
   QN_TrendManage(now, newBar);
   if(g_trHas) { QN_TrendClearPending(); return; }
   if(newBar)
   {
      if(g_trPendBar != 0 && g_trPendBar != g_trCtx.barTime) QN_TrendClearPending();
      if(g_trCtx.ready) QN_TrendTryEntry(now);
      return;
   }
   // Same-bar retry after a transient broker failure (max ~5 extra attempts, 1 s apart)
   if(g_trPendDir != 0 && g_trCtx.barTime == g_trPendBar &&
      (long)(now - g_trPendLastTry) >= 1)
      QN_TrendTrySend(now, g_trPendDir, g_trPendSl, g_trPendBar);
}

#endif
