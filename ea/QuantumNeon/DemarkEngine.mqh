//+------------------------------------------------------------------+
//| DemarkEngine.mqh — Quantum Neon v1.08 DeMark TD Continuation     |
//| Method: EAFree DeMark Full Suite v1.0 (TD Sequential).           |
//| Multi-timeframe enhanced version (validated 2019-2026 on XAUUSD+ |
//| M5-path simulation + MT5 real ticks; see QUANTUM_NEON.md §9):    |
//|  - evaluates BOTH M30 and H1 closed bars (M30 first at H1        |
//|    boundaries to mirror the merged research stream);             |
//|  - event = TD countdown 13 completion (priority) or perfect      |
//|    setup 9 (9P) on the closed bar;                               |
//|  - only events AGAINST the H4 EMA50/200 trend are taken, and the |
//|    trade is entered WITH the H4 trend (counter-trend exhaustion  |
//|    -> trend continuation);                                       |
//|  - SL = signal close -/+ 2.0*ATR14(signal TF, shift 1);          |
//|    v1.10: TP cap 12R + ratchet chandelier trail from +2R         |
//|    (3.75xATR -> 2.5x at +4R -> 1.8x at +6R), profit floor +0.5R, |
//|    broker TP removed when trail active; up to 3 concurrent;      |
//|    magic = base+76.                                              |
//+------------------------------------------------------------------+
#ifndef QN_DEMARK_MQH
#define QN_DEMARK_MQH

#include "StratUtil.mqh"

#define DM_MAGIC_OFF        76
#define DM_ATR_PERIOD       14
#define DM_LOOKBACK         420
#define DM_SETUP_LEN        9
#define DM_CD_LEN           13
#define DM_CD_MAX_AGE       120
#define DM_SL_ATR_MULT      2.0
#define DM_TP_R             12.0   // far TP cap; removed once trail is active
#define DM_MAX_POS          5      // v1.11: concurrent positions (research: mc5 adds trades)
#define DM_TRAIL_DIST_R     2.0    // v1.11: trail distance in risk units (= 2R, tighter than 3.75xATR)
#define DM_TRAIL_START_R    1.5    // v1.11: activate after +1.5R favourable
#define DM_LOCK_R           0.2    // profit floor once trail active
#define DM_PROB_LO          0.3173 // v1.11 win-probability sizing thresholds (logistic P(hit +2R))
#define DM_PROB_HI          0.3879
#define DM_SPREAD_MAX       150
#define DM_FRESH_SEC        120

int      hDmAtrM30 = INVALID_HANDLE;
int      hDmAtrH1  = INVALID_HANDLE;
int      hDmAtrM15 = INVALID_HANDLE;
int      hDmEma50H4  = INVALID_HANDLE;
int      hDmEma200H4 = INVALID_HANDLE;
int      hDmEma20M30  = INVALID_HANDLE;
int      hDmEma50M30  = INVALID_HANDLE;
int      hDmEma200M30 = INVALID_HANDLE;
int      hDmEma20H1   = INVALID_HANDLE;
int      hDmEma50H1   = INVALID_HANDLE;
int      hDmEma200H1  = INVALID_HANDLE;
int      hDmEma20D1  = INVALID_HANDLE;
int      hDmEma50D1  = INVALID_HANDLE;
datetime g_dmLastM30 = 0;
datetime g_dmLastH1 = 0;
datetime g_dmLastM15 = 0;
datetime g_dmSigBar = 0;
int      g_dmSigDir = 0;
double   g_dmSigSl = 0.0, g_dmSigTp = 0.0;
int      g_dmEvalSide = 0;
int      g_dmTrend = 0;        // H4 EMA50/200 trend: +1 up, -1 down, 0 none
bool     g_dmReady = false;

void QN_DemarReset()
{
   g_dmLastM30 = 0; g_dmLastH1 = 0; g_dmLastM15 = 0;
   g_dmSigBar = 0; g_dmSigDir = 0; g_dmSigSl = 0.0; g_dmSigTp = 0.0;
   g_dmEvalSide = 0; g_dmTrend = 0; g_dmReady = false;
}

bool QN_DemarInit()
{
   QN_DemarReset();
   QN_SuTrailReset();
   if(hDmAtrM30 != INVALID_HANDLE) { IndicatorRelease(hDmAtrM30); hDmAtrM30 = INVALID_HANDLE; }
   if(hDmAtrH1  != INVALID_HANDLE) { IndicatorRelease(hDmAtrH1);  hDmAtrH1  = INVALID_HANDLE; }
   if(hDmAtrM15 != INVALID_HANDLE) { IndicatorRelease(hDmAtrM15); hDmAtrM15 = INVALID_HANDLE; }
   if(hDmEma50H4  != INVALID_HANDLE) { IndicatorRelease(hDmEma50H4);  hDmEma50H4  = INVALID_HANDLE; }
   if(hDmEma200H4 != INVALID_HANDLE) { IndicatorRelease(hDmEma200H4); hDmEma200H4 = INVALID_HANDLE; }
   if(hDmEma20M30 != INVALID_HANDLE) { IndicatorRelease(hDmEma20M30); hDmEma20M30 = INVALID_HANDLE; }
   if(hDmEma50M30 != INVALID_HANDLE) { IndicatorRelease(hDmEma50M30); hDmEma50M30 = INVALID_HANDLE; }
   if(hDmEma200M30 != INVALID_HANDLE) { IndicatorRelease(hDmEma200M30); hDmEma200M30 = INVALID_HANDLE; }
   if(hDmEma20H1 != INVALID_HANDLE) { IndicatorRelease(hDmEma20H1); hDmEma20H1 = INVALID_HANDLE; }
   if(hDmEma50H1 != INVALID_HANDLE) { IndicatorRelease(hDmEma50H1); hDmEma50H1 = INVALID_HANDLE; }
   if(hDmEma200H1 != INVALID_HANDLE) { IndicatorRelease(hDmEma200H1); hDmEma200H1 = INVALID_HANDLE; }
   if(hDmEma20D1 != INVALID_HANDLE) { IndicatorRelease(hDmEma20D1); hDmEma20D1 = INVALID_HANDLE; }
   if(hDmEma50D1 != INVALID_HANDLE) { IndicatorRelease(hDmEma50D1); hDmEma50D1 = INVALID_HANDLE; }
   hDmAtrM30 = iATR(_Symbol, PERIOD_M30, DM_ATR_PERIOD);
   hDmAtrH1  = iATR(_Symbol, PERIOD_H1, DM_ATR_PERIOD);
   hDmAtrM15 = iATR(_Symbol, PERIOD_M15, DM_ATR_PERIOD);
   hDmEma50H4  = iMA(_Symbol, PERIOD_H4, 50, 0, MODE_EMA, PRICE_CLOSE);
   hDmEma200H4 = iMA(_Symbol, PERIOD_H4, 200, 0, MODE_EMA, PRICE_CLOSE);
   hDmEma20M30  = iMA(_Symbol, PERIOD_M30, 20, 0, MODE_EMA, PRICE_CLOSE);
   hDmEma50M30  = iMA(_Symbol, PERIOD_M30, 50, 0, MODE_EMA, PRICE_CLOSE);
   hDmEma200M30 = iMA(_Symbol, PERIOD_M30, 200, 0, MODE_EMA, PRICE_CLOSE);
   hDmEma20H1   = iMA(_Symbol, PERIOD_H1, 20, 0, MODE_EMA, PRICE_CLOSE);
   hDmEma50H1   = iMA(_Symbol, PERIOD_H1, 50, 0, MODE_EMA, PRICE_CLOSE);
   hDmEma200H1  = iMA(_Symbol, PERIOD_H1, 200, 0, MODE_EMA, PRICE_CLOSE);
   hDmEma20D1  = iMA(_Symbol, PERIOD_D1, 20, 0, MODE_EMA, PRICE_CLOSE);
   hDmEma50D1  = iMA(_Symbol, PERIOD_D1, 50, 0, MODE_EMA, PRICE_CLOSE);
   return (hDmAtrM30 != INVALID_HANDLE && hDmAtrH1 != INVALID_HANDLE && hDmAtrM15 != INVALID_HANDLE &&
           hDmEma50H4 != INVALID_HANDLE && hDmEma200H4 != INVALID_HANDLE &&
           hDmEma20M30 != INVALID_HANDLE && hDmEma50M30 != INVALID_HANDLE && hDmEma200M30 != INVALID_HANDLE &&
           hDmEma20H1 != INVALID_HANDLE && hDmEma50H1 != INVALID_HANDLE && hDmEma200H1 != INVALID_HANDLE &&
           hDmEma20D1 != INVALID_HANDLE && hDmEma50D1 != INVALID_HANDLE);
}

void QN_DemarDeinit()
{
   if(hDmAtrM30 != INVALID_HANDLE) { IndicatorRelease(hDmAtrM30); hDmAtrM30 = INVALID_HANDLE; }
   if(hDmAtrH1  != INVALID_HANDLE) { IndicatorRelease(hDmAtrH1);  hDmAtrH1  = INVALID_HANDLE; }
   if(hDmAtrM15 != INVALID_HANDLE) { IndicatorRelease(hDmAtrM15); hDmAtrM15 = INVALID_HANDLE; }
   if(hDmEma50H4  != INVALID_HANDLE) { IndicatorRelease(hDmEma50H4);  hDmEma50H4  = INVALID_HANDLE; }
   if(hDmEma200H4 != INVALID_HANDLE) { IndicatorRelease(hDmEma200H4); hDmEma200H4 = INVALID_HANDLE; }
   if(hDmEma20M30 != INVALID_HANDLE) { IndicatorRelease(hDmEma20M30); hDmEma20M30 = INVALID_HANDLE; }
   if(hDmEma50M30 != INVALID_HANDLE) { IndicatorRelease(hDmEma50M30); hDmEma50M30 = INVALID_HANDLE; }
   if(hDmEma200M30 != INVALID_HANDLE) { IndicatorRelease(hDmEma200M30); hDmEma200M30 = INVALID_HANDLE; }
   if(hDmEma20H1 != INVALID_HANDLE) { IndicatorRelease(hDmEma20H1); hDmEma20H1 = INVALID_HANDLE; }
   if(hDmEma50H1 != INVALID_HANDLE) { IndicatorRelease(hDmEma50H1); hDmEma50H1 = INVALID_HANDLE; }
   if(hDmEma200H1 != INVALID_HANDLE) { IndicatorRelease(hDmEma200H1); hDmEma200H1 = INVALID_HANDLE; }
   if(hDmEma20D1 != INVALID_HANDLE) { IndicatorRelease(hDmEma20D1); hDmEma20D1 = INVALID_HANDLE; }
   if(hDmEma50D1 != INVALID_HANDLE) { IndicatorRelease(hDmEma50D1); hDmEma50D1 = INVALID_HANDLE; }
}

//--- v1.11 logistic win-probability multiplier P(reach +2R before SL, 48h) from signal-bar features
double QN_DemarProbMult(int side, ENUM_TIMEFRAMES tf, double atrVal,
                        double o1, double h1, double l1, double c1)
{
   double atrS = QN_SuAtrSma(tf, 1, DM_ATR_PERIOD);
   if(atrS <= 0.0) atrS = atrVal;
   if(atrS <= 0.0) return 1.0;
   int h20, h50, h200;
   if(tf == PERIOD_M30) { h20 = hDmEma20M30; h50 = hDmEma50M30; h200 = hDmEma200M30; }
   else                 { h20 = hDmEma20H1;  h50 = hDmEma50H1;  h200 = hDmEma200H1; }
   double e20 = QN_SuBuf1(h20), e50 = QN_SuBuf1(h50), e200 = QN_SuBuf1(h200);
   double pdh = iHigh(_Symbol, PERIOD_D1, 1);
   double pdl = iLow(_Symbol, PERIOD_D1, 1);
   if(e20 <= 0.0 || e50 <= 0.0 || e200 <= 0.0 || pdh <= 0.0 || pdl <= 0.0 || pdh <= pdl) return 1.0;
   double f_sep200 = QN_SuClamp(side * (e50 - e200) / atrS, -6.7040, 9.5805);
   double f_sep    = QN_SuClamp(side * (e20 - e50) / atrS, -2.8068, 3.3364);
   double f_d50    = QN_SuClamp(side * (c1 - e50) / atrS, -3.1100, 6.6985);
   double room     = QN_SuClamp(((side > 0) ? (pdh - c1) : (c1 - pdl)) / atrS, -6.5809, 13.5756);
   double f_wick   = QN_SuClamp(side * ((h1 - MathMax(o1, c1)) - (MathMin(o1, c1) - l1)) / atrS, -0.9590, 1.1988);
   double z = -0.80923 + 0.021501 * f_sep200 + 0.088306 * f_sep + 0.040898 * f_d50 + 0.021983 * room - 0.210531 * f_wick;
   return QN_SuProbMult(QN_SuSig(z), DM_PROB_LO, DM_PROB_HI);
}

//--- Replay TD setup + countdown over closed bars of tf; return event side on the
//    most recent closed bar: cd13 takes priority over perfect setup-9 (9P).
int QN_DemarSignalTf(ENUM_TIMEFRAMES tf)
{
   MqlRates r[];
   ArraySetAsSeries(r, true);
   int n = CopyRates(_Symbol, tf, 1, DM_LOOKBACK, r);
   if(n < 40) return 0;
   double c[], h[], l[];
   ArrayResize(c, n); ArrayResize(h, n); ArrayResize(l, n);
   for(int k = 0; k < n; k++)
   {
      int src = n - 1 - k;
      c[k] = r[src].close; h[k] = r[src].high; l[k] = r[src].low;
   }
   int bc = 0, sc = 0;
   int bcd = 0, scd = 0;
   int bcdAge = 999, scdAge = 999;
   int cd13Side = 0;
   int s9pSide = 0;
   for(int i = 4; i < n; i++)
   {
      if(c[i] < c[i - 4]) { bc++; sc = 0; }
      else if(c[i] > c[i - 4]) { sc++; bc = 0; }
      else { bc = 0; sc = 0; }
      bool b9 = (bc >= DM_SETUP_LEN);
      bool s9 = (sc >= DM_SETUP_LEN);
      if(b9)
      {
         if(i == n - 1 && l[i] <= l[i - 2] && l[i] <= l[i - 3]) s9pSide = 1;
         bcd = 0; bcdAge = 0;
         scd = 0; scdAge = 999;
         bc = 0;
      }
      if(s9)
      {
         if(i == n - 1 && h[i] >= h[i - 2] && h[i] >= h[i - 3]) s9pSide = -1;
         scd = 0; scdAge = 0;
         bcd = 0; bcdAge = 999;
         sc = 0;
      }
      if(bcdAge < 900)
      {
         bcdAge++;
         if(bcdAge > DM_CD_MAX_AGE) { bcd = 0; bcdAge = 999; }
         else if(c[i] <= l[i - 2])
         {
            bcd++;
            if(bcd >= DM_CD_LEN)
            {
               if(i == n - 1) cd13Side = 1;
               bcd = 0; bcdAge = 999;
            }
         }
      }
      if(scdAge < 900)
      {
         scdAge++;
         if(scdAge > DM_CD_MAX_AGE) { scd = 0; scdAge = 999; }
         else if(c[i] >= h[i - 2])
         {
            scd++;
            if(scd >= DM_CD_LEN)
            {
               if(i == n - 1) cd13Side = -1;
               scd = 0; scdAge = 999;
            }
         }
      }
   }
   if(cd13Side != 0) return cd13Side;
   return s9pSide;
}

//--- evaluate one timeframe's just-closed bar
void QN_DemarEval(ENUM_TIMEFRAMES tf, int hAtr, datetime bar0, datetime now)
{
   if(tf == PERIOD_M30)
   {
      bool fresh = ((long)(now - bar0) <= (long)DM_FRESH_SEC);
      int orig = QN_DemarSignalTf(PERIOD_M30);
      if(orig == 0) return;
      // v1.13: M30 DeMark uses D1 EMA20/50 trend filter (tested fixed-lot 2019-2026: better every year vs H4)
      int trendM30 = QN_SuEmaTrend(hDmEma20D1, hDmEma50D1);
      if(trendM30 == 0 || orig != -trendM30) return;
      int side = trendM30;
      g_dmEvalSide = side;
      double atrArr[1];
      if(CopyBuffer(hAtr, 0, 1, 1, atrArr) != 1 || atrArr[0] <= 0.0) return;
      double atrVal = atrArr[0];
      double sigClose = iClose(_Symbol, PERIOD_M30, 1);
      double o1 = iOpen(_Symbol, PERIOD_M30, 1);
      double h1 = iHigh(_Symbol, PERIOD_M30, 1);
      double l1 = iLow(_Symbol, PERIOD_M30, 1);
      if(sigClose <= 0.0 || o1 <= 0.0) return;
      datetime sigTime = iTime(_Symbol, PERIOD_M30, 1);
      double sigSl = sigClose - (double)side * DM_SL_ATR_MULT * atrVal;
      double sigTp = sigClose + (double)side * DM_TP_R * DM_SL_ATR_MULT * atrVal;
      g_dmSigBar = sigTime; g_dmSigDir = side;
      g_dmSigSl = NormalizeDouble(sigSl, g_blDigits);
      g_dmSigTp = NormalizeDouble(sigTp, g_blDigits);
      if(!fresh) return;
      long magic = g_blMagic + DM_MAGIC_OFF;
      if(!QN_SuEntryAllowed(magic, DM_SPREAD_MAX, now, g_qnMaxPosDM)) return;
      double rm = QN_DemarProbMult(side, PERIOD_M30, atrVal, o1, h1, l1, sigClose);
      double slOut = 0.0, tpOut = 0.0;
      if(QN_SuSendBracketSL(side, sigSl, DM_TP_R, magic, "QN|DM13M", slOut, tpOut, rm))
      {
         g_dmSigSl = slOut; g_dmSigTp = tpOut;
         g_dmSigBar = sigTime; g_dmSigDir = side;
      }
   }
   else if(tf == PERIOD_H1)
   {
      bool fresh = ((long)(now - bar0) <= (long)DM_FRESH_SEC);
      int orig = QN_DemarSignalTf(PERIOD_H1);
      if(orig == 0 || g_dmTrend == 0 || orig != -g_dmTrend) return;
      int side = g_dmTrend;
      g_dmEvalSide = side;
      double atrArr[1];
      if(CopyBuffer(hAtr, 0, 1, 1, atrArr) != 1 || atrArr[0] <= 0.0) return;
      double atrVal = atrArr[0];
      double sigClose = iClose(_Symbol, PERIOD_H1, 1);
      double o1 = iOpen(_Symbol, PERIOD_H1, 1);
      double h1 = iHigh(_Symbol, PERIOD_H1, 1);
      double l1 = iLow(_Symbol, PERIOD_H1, 1);
      if(sigClose <= 0.0 || o1 <= 0.0) return;
      datetime sigTime = iTime(_Symbol, PERIOD_H1, 1);
      double sigSl = sigClose - (double)side * DM_SL_ATR_MULT * atrVal;
      double sigTp = sigClose + (double)side * DM_TP_R * DM_SL_ATR_MULT * atrVal;
      g_dmSigBar = sigTime; g_dmSigDir = side;
      g_dmSigSl = NormalizeDouble(sigSl, g_blDigits);
      g_dmSigTp = NormalizeDouble(sigTp, g_blDigits);
      if(!fresh) return;
      long magic = g_blMagic + DM_MAGIC_OFF;
      if(!QN_SuEntryAllowed(magic, DM_SPREAD_MAX, now, g_qnMaxPosDM)) return;
      double rm = QN_DemarProbMult(side, PERIOD_H1, atrVal, o1, h1, l1, sigClose);
      double slOut = 0.0, tpOut = 0.0;
      if(QN_SuSendBracketSL(side, sigSl, DM_TP_R, magic, "QN|DM13H", slOut, tpOut, rm))
      {
         g_dmSigSl = slOut; g_dmSigTp = tpOut;
         g_dmSigBar = sigTime; g_dmSigDir = side;
      }
   }
   else if(tf == PERIOD_M15)
   {
      bool fresh = ((long)(now - bar0) <= (long)DM_FRESH_SEC);
      int orig = QN_DemarSignalTf(PERIOD_M15);
      if(orig == 0 || g_dmTrend == 0 || orig != -g_dmTrend) return;
      int side = g_dmTrend;
      g_dmEvalSide = side;
      double atrArr[1];
      if(CopyBuffer(hAtr, 0, 1, 1, atrArr) != 1 || atrArr[0] <= 0.0) return;
      double atrVal = atrArr[0];
      double sigClose = iClose(_Symbol, PERIOD_M15, 1);
      double o1 = iOpen(_Symbol, PERIOD_M15, 1);
      double h1 = iHigh(_Symbol, PERIOD_M15, 1);
      double l1 = iLow(_Symbol, PERIOD_M15, 1);
      if(sigClose <= 0.0 || o1 <= 0.0) return;
      datetime sigTime = iTime(_Symbol, PERIOD_M15, 1);
      double sigSl = sigClose - (double)side * DM_SL_ATR_MULT * atrVal;
      double sigTp = sigClose + (double)side * DM_TP_R * DM_SL_ATR_MULT * atrVal;
      g_dmSigBar = sigTime; g_dmSigDir = side;
      g_dmSigSl = NormalizeDouble(sigSl, g_blDigits);
      g_dmSigTp = NormalizeDouble(sigTp, g_blDigits);
      if(!fresh) return;
      long magic = g_blMagic + DM_MAGIC_OFF;
      if(!QN_SuEntryAllowed(magic, DM_SPREAD_MAX, now, g_qnMaxPosDM)) return;
      double rm = QN_DemarProbMult(side, PERIOD_M15, atrVal, o1, h1, l1, sigClose);
      double slOut = 0.0, tpOut = 0.0;
      if(QN_SuSendBracketSL(side, sigSl, DM_TP_R, magic, "QN|DM13F", slOut, tpOut, rm))
      {
         g_dmSigSl = slOut; g_dmSigTp = tpOut;
         g_dmSigBar = sigTime; g_dmSigDir = side;
      }
   }
}

void QN_DemarTick(datetime now)
{
   QN_SuTrailTick(g_blMagic + DM_MAGIC_OFF, true, 0.0, DM_TRAIL_START_R, false, 0.0,
                  hDmAtrM30, hDmAtrH1, "DM13H", DM_LOCK_R, true,
                  0.0, 0.0, 0.0, 0.0, DM_TRAIL_DIST_R, 0.0);
   datetime b30 = iTime(_Symbol, PERIOD_M30, 0);
   datetime b1  = iTime(_Symbol, PERIOD_H1, 0);
   datetime b15 = iTime(_Symbol, PERIOD_M15, 0);
   if(b30 <= 0 || b1 <= 0 || b15 <= 0) return;
   bool new30 = (b30 != g_dmLastM30);
   bool new1  = (b1 != g_dmLastH1);
   bool new15 = (b15 != g_dmLastM15);
   if(!new30 && !new1 && !new15) return;
   if(new30) g_dmLastM30 = b30;
   if(new1)  g_dmLastH1  = b1;
   if(new15) g_dmLastM15 = b15;
   g_dmReady = true;
   g_dmTrend = QN_SuEmaTrend(hDmEma50H4, hDmEma200H4);
   if(new30) { g_dmEvalSide = 0; QN_DemarEval(PERIOD_M30, hDmAtrM30, b30, now); }
   if(new1)  { if(!new30) g_dmEvalSide = 0; QN_DemarEval(PERIOD_H1, hDmAtrH1, b1, now); }
   if(new15) { if(!new30 && !new1) g_dmEvalSide = 0; QN_DemarEval(PERIOD_M15, hDmAtrM15, b15, now); }
}

#endif
