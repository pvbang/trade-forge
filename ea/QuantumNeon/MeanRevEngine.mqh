//+------------------------------------------------------------------+
//| MeanRevEngine.mqh — Quantum Neon v1.12 Pullback Mean-Reversion   |
//| Research-validated (2019-2026 M5-path + MT5 real ticks, §9.9):   |
//|  - H4 EMA50/200 trend defines direction; M15 closed-bar signals: |
//|    buy when H4 trend up and M15 RSI14 < 35 with close > EMA200,  |
//|    sell when H4 trend down and M15 RSI14 > 65 with close < EMA200|
//|    (buy-the-dip / sell-the-rally mean reversion with the trend). |
//|  - SL = prior 6 M15 swing low/high -/+ 0.2*ATR14(M15, SMA);      |
//|    risk must be in [0.4, 6.0] * ATR; TP = 3R; time exit 48h.     |
//|  - logistic win-probability sizing (4 signal features) 0.5/1/2x. |
//|  - max 6 concurrent positions; magic = base + 72.                |
//+------------------------------------------------------------------+
#ifndef QN_MEANREV_MQH
#define QN_MEANREV_MQH

#include "StratUtil.mqh"

#define MR_MAGIC_OFF        72
#define MR_ATR_PERIOD       14
#define MR_RSI_PERIOD       14
#define MR_RSI_LO           35.0
#define MR_SL_BUF           0.2
#define MR_TP_R             3.0
#define MR_MAX_POS          6
#define MR_MAX_HOLD_SEC     172800   // 48h time exit
#define MR_SPREAD_MAX       150
#define MR_FRESH_SEC        120
#define MR_PROB_LO          0.1022   // q20/q80 of clipped logistic model P(hit +2R)
#define MR_PROB_HI          0.2559

int      hMrAtrM15 = INVALID_HANDLE;
int      hMrRsiM15 = INVALID_HANDLE;
int      hMrEma20M15 = INVALID_HANDLE;
int      hMrEma50M15 = INVALID_HANDLE;
int      hMrEma200M15 = INVALID_HANDLE;
int      hMrEma50H4 = INVALID_HANDLE;
int      hMrEma200H4 = INVALID_HANDLE;
datetime g_mrLastM15 = 0;
datetime g_mrSigBar = 0;
int      g_mrSigDir = 0;
double   g_mrSigSl = 0.0, g_mrSigTp = 0.0;
int      g_mrEvalSide = 0;
int      g_mrTrend = 0;
bool     g_mrReady = false;

void QN_MrReset()
{
   g_mrLastM15 = 0; g_mrSigBar = 0; g_mrSigDir = 0; g_mrSigSl = 0.0; g_mrSigTp = 0.0;
   g_mrEvalSide = 0; g_mrTrend = 0; g_mrReady = false;
}

bool QN_MrInit()
{
   QN_MrReset();
   QN_SuTrailReset();
   if(hMrAtrM15 != INVALID_HANDLE) { IndicatorRelease(hMrAtrM15); hMrAtrM15 = INVALID_HANDLE; }
   if(hMrRsiM15 != INVALID_HANDLE) { IndicatorRelease(hMrRsiM15); hMrRsiM15 = INVALID_HANDLE; }
   if(hMrEma20M15 != INVALID_HANDLE) { IndicatorRelease(hMrEma20M15); hMrEma20M15 = INVALID_HANDLE; }
   if(hMrEma50M15 != INVALID_HANDLE) { IndicatorRelease(hMrEma50M15); hMrEma50M15 = INVALID_HANDLE; }
   if(hMrEma200M15 != INVALID_HANDLE) { IndicatorRelease(hMrEma200M15); hMrEma200M15 = INVALID_HANDLE; }
   if(hMrEma50H4 != INVALID_HANDLE) { IndicatorRelease(hMrEma50H4); hMrEma50H4 = INVALID_HANDLE; }
   if(hMrEma200H4 != INVALID_HANDLE) { IndicatorRelease(hMrEma200H4); hMrEma200H4 = INVALID_HANDLE; }
   hMrAtrM15 = iATR(_Symbol, PERIOD_M15, MR_ATR_PERIOD);
   hMrRsiM15 = iRSI(_Symbol, PERIOD_M15, MR_RSI_PERIOD, PRICE_CLOSE);
   hMrEma20M15 = iMA(_Symbol, PERIOD_M15, 20, 0, MODE_EMA, PRICE_CLOSE);
   hMrEma50M15 = iMA(_Symbol, PERIOD_M15, 50, 0, MODE_EMA, PRICE_CLOSE);
   hMrEma200M15 = iMA(_Symbol, PERIOD_M15, 200, 0, MODE_EMA, PRICE_CLOSE);
   hMrEma50H4 = iMA(_Symbol, PERIOD_H4, 50, 0, MODE_EMA, PRICE_CLOSE);
   hMrEma200H4 = iMA(_Symbol, PERIOD_H4, 200, 0, MODE_EMA, PRICE_CLOSE);
   return (hMrAtrM15 != INVALID_HANDLE && hMrRsiM15 != INVALID_HANDLE &&
           hMrEma20M15 != INVALID_HANDLE && hMrEma50M15 != INVALID_HANDLE && hMrEma200M15 != INVALID_HANDLE &&
           hMrEma50H4 != INVALID_HANDLE && hMrEma200H4 != INVALID_HANDLE);
}

void QN_MrDeinit()
{
   if(hMrAtrM15 != INVALID_HANDLE) { IndicatorRelease(hMrAtrM15); hMrAtrM15 = INVALID_HANDLE; }
   if(hMrRsiM15 != INVALID_HANDLE) { IndicatorRelease(hMrRsiM15); hMrRsiM15 = INVALID_HANDLE; }
   if(hMrEma20M15 != INVALID_HANDLE) { IndicatorRelease(hMrEma20M15); hMrEma20M15 = INVALID_HANDLE; }
   if(hMrEma50M15 != INVALID_HANDLE) { IndicatorRelease(hMrEma50M15); hMrEma50M15 = INVALID_HANDLE; }
   if(hMrEma200M15 != INVALID_HANDLE) { IndicatorRelease(hMrEma200M15); hMrEma200M15 = INVALID_HANDLE; }
   if(hMrEma50H4 != INVALID_HANDLE) { IndicatorRelease(hMrEma50H4); hMrEma50H4 = INVALID_HANDLE; }
   if(hMrEma200H4 != INVALID_HANDLE) { IndicatorRelease(hMrEma200H4); hMrEma200H4 = INVALID_HANDLE; }
}

//--- v1.12 logistic win-probability multiplier P(reach +2R before SL, 48h)
double QN_MrProbMult(int side, double rsi, double e20, double e50, double e200,
                     double atrS, double o1, double h1, double l1, double c1)
{
   if(atrS <= 0.0 || rsi <= 0.0 || e20 <= 0.0 || e50 <= 0.0 || e200 <= 0.0) return 1.0;
   double f_rsi = QN_SuClamp(side * (rsi - 50.0) / 50.0, -0.5645, -0.3011);
   double f_d20 = QN_SuClamp(side * (c1 - e20) / atrS, -3.8565, -1.1747);
   double f_sep200 = QN_SuClamp(side * (e50 - e200) / atrS, 1.7633, 11.6922);
   double f_wick = QN_SuClamp(side * ((h1 - MathMax(o1, c1)) - (MathMin(o1, c1) - l1)) / atrS, -1.3255, 0.9605);
   double z = -1.21401 - 6.652133 * f_rsi + 1.482338 * f_d20 + 0.08302 * f_sep200 + 0.327359 * f_wick;
   return QN_SuProbMult(QN_SuSig(z), MR_PROB_LO, MR_PROB_HI);
}

void QN_MrTick(datetime now)
{
   datetime m15 = iTime(_Symbol, PERIOD_M15, 0);
   if(m15 <= 0) return;
   if(m15 == g_mrLastM15) return;
   g_mrLastM15 = m15;
   long magic = g_blMagic + MR_MAGIC_OFF;
   // 48h time exit
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != magic) continue;
      datetime pt = (datetime)PositionGetInteger(POSITION_TIME);
      if((long)(now - pt) >= (long)MR_MAX_HOLD_SEC) BL_ClosePosition(tk, "QN|mr-time");
   }
   g_mrReady = true;
   g_mrEvalSide = 0;
   g_mrTrend = QN_SuEmaTrend(hMrEma50H4, hMrEma200H4);
   if(g_mrTrend == 0) return;
   double o1 = iOpen(_Symbol, PERIOD_M15, 1);
   double h1 = iHigh(_Symbol, PERIOD_M15, 1);
   double l1 = iLow(_Symbol, PERIOD_M15, 1);
   double c1 = iClose(_Symbol, PERIOD_M15, 1);
   if(o1 <= 0.0 || c1 <= 0.0 || h1 <= l1) return;
   double atrS = QN_SuAtrSma(PERIOD_M15, 1, MR_ATR_PERIOD);
   double rsi = QN_SuBuf1(hMrRsiM15, 1);
   double e20 = QN_SuBuf1(hMrEma20M15, 1);
   double e50 = QN_SuBuf1(hMrEma50M15, 1);
   double e200 = QN_SuBuf1(hMrEma200M15, 1);
   if(atrS <= 0.0 || rsi <= 0.0 || e20 <= 0.0 || e50 <= 0.0 || e200 <= 0.0) return;
   int side = 0;
   if(g_mrTrend == 1 && rsi < MR_RSI_LO && c1 > e200) side = 1;
   else if(g_mrTrend == -1 && rsi > (100.0 - MR_RSI_LO) && c1 < e200) side = -1;
   if(side == 0) return;
   double swH = 0.0, swL = 0.0;
   for(int k = 2; k <= 7; k++)
   {
      double hh = iHigh(_Symbol, PERIOD_M15, k);
      double ll = iLow(_Symbol, PERIOD_M15, k);
      if(hh <= 0.0 || ll <= 0.0) return;
      if(k == 2) { swH = hh; swL = ll; }
      else { if(hh > swH) swH = hh; if(ll < swL) swL = ll; }
   }
   double sl = (side > 0) ? (swL - MR_SL_BUF * atrS) : (swH + MR_SL_BUF * atrS);
   double risk = MathAbs(c1 - sl);
   if(risk < 0.4 * atrS || risk > 6.0 * atrS) return;
   g_mrEvalSide = side;
   datetime sigTime = iTime(_Symbol, PERIOD_M15, 1);
   g_mrSigBar = sigTime; g_mrSigDir = side;
   g_mrSigSl = NormalizeDouble(sl, g_blDigits);
   g_mrSigTp = NormalizeDouble(c1 + (double)side * MR_TP_R * risk, g_blDigits);
   bool fresh = ((long)(now - m15) <= (long)MR_FRESH_SEC);
   if(!fresh) return;
   if(!QN_SuEntryAllowed(magic, MR_SPREAD_MAX, now, g_qnMaxPosMR)) return;
   double rm = QN_MrProbMult(side, rsi, e20, e50, e200, atrS, o1, h1, l1, c1);
   double slOut = 0.0, tpOut = 0.0;
   if(QN_SuSendBracketSL(side, sl, MR_TP_R, magic, "QN|MRPB", slOut, tpOut, rm))
   {
      g_mrSigSl = slOut; g_mrSigTp = tpOut;
      g_mrSigBar = sigTime; g_mrSigDir = side;
   }
}

#endif
