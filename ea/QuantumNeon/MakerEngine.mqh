//+------------------------------------------------------------------+
//| MakerEngine.mqh — Quantum Neon v1.09 Market Maker Sweep          |
//| Method: EAFree Market Maker Full Suite v1.0 (Market Maker Method)|
//| Multi-timeframe / multi-pool enhanced version (2019-2026 M5-path |
//| research + MT5 real ticks; see QUANTUM_NEON.md §9):              |
//|  - pool 1 (H1, UTC 07-20): sweep of previous UTC-day high/low    |
//|    (PDH/PDL) by >= 0.5*ATR14(H1), close back inside prior range  |
//|    with rejection body, in direction of H4 EMA50/200;            |
//|    SL = sweep bar extreme -/+ 0.25*ATR, TP cap = 12R.            |
//|  - pool 2 (M30, UTC 12-20): sweep of London-session high/low     |
//|    (07:00-12:00 UTC of same UTC day) by >= 0.1*ATR14(M30), close  |
//|    back inside London range, in direction of triple trend        |
//|    alignment (D1 EMA20/50 == H4 EMA50/200 == H1 EMA50/200);      |
//|    SL = swept level -/+ 0.25*ATR, TP cap = 12R.                  |
//|  - pool 3 (H1, UTC 12-20): same London sweep on H1;              |
//|    SL = sweep bar extreme -/+ 0.25*ATR, TP cap = 12R.            |
//|  - v1.10 management: after +2R, ratchet chandelier trail 3.75x  |
//|    ATR14(signal TF) -> 2.5x at +5R -> 1.5x at +8R, profit floor  |
//|    +0.5R, broker TP removed once trail is active; up to 3        |
//|    concurrent positions (2019-2026: avgR 0.294, WR 36.9%,        |
//|    8/8 positive years).                                          |
//+------------------------------------------------------------------+
#ifndef QN_MAKER_MQH
#define QN_MAKER_MQH

#include "StratUtil.mqh"

#define MM_MAGIC_OFF        77
#define MM_ATR_PERIOD       14
#define MM_DAY_K            0.50
#define MM_LON_K            0.10
#define MM_UTC_DAY_START    7
#define MM_UTC_DAY_END      20
#define MM_UTC_LON_START    12
#define MM_UTC_LON_END      20
#define MM_SL_BUF_ATR       0.25
#define MM_TP_DAY_R         12.0   // far cap only (trailing lets winners run)
#define MM_TP_LON30_R       12.0
#define MM_TP_LON1_R        12.0
#define MM_TRAIL_DIST_R     1.75   // v1.11: trail distance in risk units (was 3.75xATR ~ 3.3R)
#define MM_TRAIL_START_R    2.0    // activate after +2R favourable
#define MM_BE_R             0.0    // 0 = no breakeven (tested: trailing-only better)
#define MM_MAX_POS          5      // v1.11: concurrent positions
#define MM_LOCK_R           0.4    // profit floor once trail active
#define MM_PROB_LO          0.3196 // v1.11 win-probability sizing thresholds
#define MM_PROB_HI          0.4023
#define MM_SPREAD_MAX       150
#define MM_FRESH_SEC        120

int      hMmAtrH1 = INVALID_HANDLE;
int      hMmAtrM30 = INVALID_HANDLE;
int      hMmEma50H4 = INVALID_HANDLE;
int      hMmEma200H4 = INVALID_HANDLE;
int      hMmEma20D1 = INVALID_HANDLE;
int      hMmEma50D1 = INVALID_HANDLE;
int      hMmEma50H1 = INVALID_HANDLE;
int      hMmEma200H1 = INVALID_HANDLE;
int      hMmEma20H1 = INVALID_HANDLE;
int      hMmEma20M30 = INVALID_HANDLE;
int      hMmEma50M30 = INVALID_HANDLE;
int      hMmEma200M30 = INVALID_HANDLE;
int      hMmRsiH1 = INVALID_HANDLE;
int      hMmRsiM30 = INVALID_HANDLE;
datetime g_mmLastM30 = 0;
datetime g_mmLastH1 = 0;
datetime g_mmSigBar = 0;
int      g_mmSigDir = 0;
double   g_mmSigSl = 0.0, g_mmSigTp = 0.0;
int      g_mmEvalSide = 0;
int      g_mmTrend = 0;
bool     g_mmReady = false;
// day-level caches (UTC calendar day of the signal bar)
long     g_mmPrevKey = -1;
bool     g_mmPrevOk = false;
double   g_mmPdh = 0.0, g_mmPdl = 0.0;
long     g_mmLonKey = -1;
bool     g_mmLonOk = false;
double   g_mmLh = 0.0, g_mmLl = 0.0;

void QN_MakerReset()
{
   g_mmLastM30 = 0; g_mmLastH1 = 0;
   g_mmSigBar = 0; g_mmSigDir = 0; g_mmSigSl = 0.0; g_mmSigTp = 0.0;
   g_mmEvalSide = 0; g_mmTrend = 0; g_mmReady = false;
   g_mmPrevKey = -1; g_mmPrevOk = false; g_mmPdh = 0.0; g_mmPdl = 0.0;
   g_mmLonKey = -1; g_mmLonOk = false; g_mmLh = 0.0; g_mmLl = 0.0;
}

bool QN_MakerInit()
{
   QN_MakerReset();
   QN_SuTrailReset();
   hMmAtrH1 = iATR(_Symbol, PERIOD_H1, MM_ATR_PERIOD);
   hMmAtrM30 = iATR(_Symbol, PERIOD_M30, MM_ATR_PERIOD);
   hMmEma50H4 = iMA(_Symbol, PERIOD_H4, 50, 0, MODE_EMA, PRICE_CLOSE);
   hMmEma200H4 = iMA(_Symbol, PERIOD_H4, 200, 0, MODE_EMA, PRICE_CLOSE);
   hMmEma20D1 = iMA(_Symbol, PERIOD_D1, 20, 0, MODE_EMA, PRICE_CLOSE);
   hMmEma50D1 = iMA(_Symbol, PERIOD_D1, 50, 0, MODE_EMA, PRICE_CLOSE);
   hMmEma50H1 = iMA(_Symbol, PERIOD_H1, 50, 0, MODE_EMA, PRICE_CLOSE);
   hMmEma200H1 = iMA(_Symbol, PERIOD_H1, 200, 0, MODE_EMA, PRICE_CLOSE);
   hMmEma20H1 = iMA(_Symbol, PERIOD_H1, 20, 0, MODE_EMA, PRICE_CLOSE);
   hMmEma20M30 = iMA(_Symbol, PERIOD_M30, 20, 0, MODE_EMA, PRICE_CLOSE);
   hMmEma50M30 = iMA(_Symbol, PERIOD_M30, 50, 0, MODE_EMA, PRICE_CLOSE);
   hMmEma200M30 = iMA(_Symbol, PERIOD_M30, 200, 0, MODE_EMA, PRICE_CLOSE);
   hMmRsiH1 = iRSI(_Symbol, PERIOD_H1, 14, PRICE_CLOSE);
   hMmRsiM30 = iRSI(_Symbol, PERIOD_M30, 14, PRICE_CLOSE);
   return (hMmAtrH1 != INVALID_HANDLE && hMmAtrM30 != INVALID_HANDLE &&
           hMmEma50H4 != INVALID_HANDLE && hMmEma200H4 != INVALID_HANDLE &&
           hMmEma20D1 != INVALID_HANDLE && hMmEma50D1 != INVALID_HANDLE &&
           hMmEma50H1 != INVALID_HANDLE && hMmEma200H1 != INVALID_HANDLE &&
           hMmEma20H1 != INVALID_HANDLE && hMmEma20M30 != INVALID_HANDLE &&
           hMmEma50M30 != INVALID_HANDLE && hMmEma200M30 != INVALID_HANDLE &&
           hMmRsiH1 != INVALID_HANDLE && hMmRsiM30 != INVALID_HANDLE);
}

void QN_MakerDeinit()
{
   if(hMmAtrH1 != INVALID_HANDLE) { IndicatorRelease(hMmAtrH1); hMmAtrH1 = INVALID_HANDLE; }
   if(hMmAtrM30 != INVALID_HANDLE) { IndicatorRelease(hMmAtrM30); hMmAtrM30 = INVALID_HANDLE; }
   if(hMmEma50H4 != INVALID_HANDLE) { IndicatorRelease(hMmEma50H4); hMmEma50H4 = INVALID_HANDLE; }
   if(hMmEma200H4 != INVALID_HANDLE) { IndicatorRelease(hMmEma200H4); hMmEma200H4 = INVALID_HANDLE; }
   if(hMmEma20D1 != INVALID_HANDLE) { IndicatorRelease(hMmEma20D1); hMmEma20D1 = INVALID_HANDLE; }
   if(hMmEma50D1 != INVALID_HANDLE) { IndicatorRelease(hMmEma50D1); hMmEma50D1 = INVALID_HANDLE; }
   if(hMmEma50H1 != INVALID_HANDLE) { IndicatorRelease(hMmEma50H1); hMmEma50H1 = INVALID_HANDLE; }
   if(hMmEma200H1 != INVALID_HANDLE) { IndicatorRelease(hMmEma200H1); hMmEma200H1 = INVALID_HANDLE; }
   if(hMmEma20H1 != INVALID_HANDLE) { IndicatorRelease(hMmEma20H1); hMmEma20H1 = INVALID_HANDLE; }
   if(hMmEma20M30 != INVALID_HANDLE) { IndicatorRelease(hMmEma20M30); hMmEma20M30 = INVALID_HANDLE; }
   if(hMmEma50M30 != INVALID_HANDLE) { IndicatorRelease(hMmEma50M30); hMmEma50M30 = INVALID_HANDLE; }
   if(hMmEma200M30 != INVALID_HANDLE) { IndicatorRelease(hMmEma200M30); hMmEma200M30 = INVALID_HANDLE; }
   if(hMmRsiH1 != INVALID_HANDLE) { IndicatorRelease(hMmRsiH1); hMmRsiH1 = INVALID_HANDLE; }
   if(hMmRsiM30 != INVALID_HANDLE) { IndicatorRelease(hMmRsiM30); hMmRsiM30 = INVALID_HANDLE; }
}

//--- v1.11 logistic win-probability multiplier P(reach +2R before SL, 48h)
double QN_MakerProbMult(ENUM_TIMEFRAMES tf, int side, double atrVal, double slPrice,
                        double o1, double h1, double l1, double c1)
{
   double atrS = QN_SuAtrSma(tf, 1, MM_ATR_PERIOD);
   if(atrS <= 0.0) atrS = atrVal;
   if(atrS <= 0.0 || c1 <= 0.0) return 1.0;
   int h20, h50, h200, hRsi;
   if(tf == PERIOD_M30) { h20 = hMmEma20M30; h50 = hMmEma50M30; h200 = hMmEma200M30; hRsi = hMmRsiM30; }
   else                 { h20 = hMmEma20H1;  h50 = hMmEma50H1;  h200 = hMmEma200H1;  hRsi = hMmRsiH1; }
   double e20 = QN_SuBuf1(h20), e50 = QN_SuBuf1(h50), e200 = QN_SuBuf1(h200), rsi = QN_SuBuf1(hRsi);
   double pdh = iHigh(_Symbol, PERIOD_D1, 1);
   double pdl = iLow(_Symbol, PERIOD_D1, 1);
   if(e20 <= 0.0 || e50 <= 0.0 || e200 <= 0.0 || rsi <= 0.0 || pdh <= 0.0 || pdl <= 0.0 || pdh <= pdl) return 1.0;
   double rng = h1 - l1;
   if(rng <= 1e-9) rng = atrS * 0.001;
   double f_bodyf = QN_SuClamp(MathAbs(c1 - o1) / rng, 0.0141, 0.9506);
   double f_wick = QN_SuClamp(side * ((h1 - MathMax(o1, c1)) - (MathMin(o1, c1) - l1)) / atrS, -1.7660, 1.0520);
   double risk_atr = QN_SuClamp(MathAbs(c1 - slPrice) / atrS, 0.2709, 3.4526);
   double f_sep200 = QN_SuClamp(side * (e50 - e200) / atrS, -4.2729, 8.1844);
   double f_d20 = QN_SuClamp(side * (c1 - e20) / atrS, -2.0111, 1.5870);
   double f_rsi = QN_SuClamp(side * (rsi - 50.0) / 50.0, -0.3880, 0.3061);
   double ratio = QN_SuAtrRatio(tf, 1, MM_ATR_PERIOD, 50);
   double f_aratio = QN_SuClamp((ratio > 0.0) ? ratio : 1.0, 0.6190, 2.0291);
   double room = QN_SuClamp(((side > 0) ? (pdh - c1) : (c1 - pdl)) / atrS, -3.2514, 11.5085);
   double z = -0.92216 + 0.405059 * f_bodyf + 0.138488 * f_wick - 0.168338 * risk_atr
              + 0.043636 * f_sep200 - 0.339546 * f_d20 + 2.074348 * f_rsi
              + 0.110570 * f_aratio + 0.057203 * room;
   return QN_SuProbMult(QN_SuSig(z), MM_PROB_LO, MM_PROB_HI);
}

long QN_MakerUtcDayKey(datetime serverTime)
{
   datetime u = QN_SuToUtc(serverTime);
   return (long)u / 86400 * 86400;
}

//--- previous UTC calendar day (with data) high/low from H1 bars
bool QN_MakerLoadPrevDay(datetime sigTime)
{
   long dayKey = QN_MakerUtcDayKey(sigTime);
   if(dayKey == g_mmPrevKey) return g_mmPrevOk;
   g_mmPrevKey = dayKey; g_mmPrevOk = false; g_mmPdh = 0.0; g_mmPdl = 0.0;
   MqlRates r[];
   ArraySetAsSeries(r, true);
   int n = CopyRates(_Symbol, PERIOD_H1, 1, 240, r);
   if(n <= 0) return false;
   long prevDay = -1;
   for(int k = 0; k < n; k++)
   {
      long dk = QN_MakerUtcDayKey(r[k].time);
      if(dk >= dayKey) continue;
      if(dk > prevDay) prevDay = dk;
   }
   if(prevDay < 0) return false;
   bool any = false; double hi = 0.0, lo = 0.0;
   for(int k = 0; k < n; k++)
   {
      if(QN_MakerUtcDayKey(r[k].time) != prevDay) continue;
      if(!any) { hi = r[k].high; lo = r[k].low; any = true; }
      else { if(r[k].high > hi) hi = r[k].high; if(r[k].low < lo) lo = r[k].low; }
   }
   if(!any) return false;
   g_mmPdh = hi; g_mmPdl = lo; g_mmPrevOk = true;
   return true;
}

//--- London session (07:00-12:00 UTC of the signal bar's UTC day) high/low from H1 bars
bool QN_MakerLoadLondon(datetime sigTime)
{
   long dayKey = QN_MakerUtcDayKey(sigTime);
   if(dayKey == g_mmLonKey) return g_mmLonOk;
   g_mmLonKey = dayKey; g_mmLonOk = false; g_mmLh = 0.0; g_mmLl = 0.0;
   MqlRates r[];
   ArraySetAsSeries(r, true);
   int n = CopyRates(_Symbol, PERIOD_H1, 1, 240, r);
   if(n <= 0) return false;
   bool any = false; double hi = 0.0, lo = 0.0;
   for(int k = 0; k < n; k++)
   {
      if(QN_MakerUtcDayKey(r[k].time) != dayKey) continue;
      int hh = QN_SuUtcHour(r[k].time);
      if(hh < 7 || hh >= 12) continue;
      if(!any) { hi = r[k].high; lo = r[k].low; any = true; }
      else { if(r[k].high > hi) hi = r[k].high; if(r[k].low < lo) lo = r[k].low; }
   }
   if(!any) return false;
   g_mmLh = hi; g_mmLl = lo; g_mmLonOk = true;
   return true;
}

int QN_MakerTrendAll3()
{
   int d1 = QN_SuEmaTrend(hMmEma20D1, hMmEma50D1);
   if(d1 == 0) return 0;
   int h4 = QN_SuEmaTrend(hMmEma50H4, hMmEma200H4);
   if(h4 != d1) return 0;
   int h1 = QN_SuEmaTrend(hMmEma50H1, hMmEma200H1);
   if(h1 != d1) return 0;
   return d1;
}

void QN_MakerTry(ENUM_TIMEFRAMES tf, int side, double slPrice, double tpR, double atrVal,
                 double o1, double h1, double l1, double sigClose, datetime sigTime,
                 datetime now, bool fresh, long magic, string comment)
{
   if(side == 0 || slPrice <= 0.0) return;
   g_mmEvalSide = side;
   g_mmSigBar = sigTime; g_mmSigDir = side;
   g_mmSigSl = NormalizeDouble(slPrice, g_blDigits);
   double hypRisk = MathAbs(sigClose - slPrice);
   g_mmSigTp = NormalizeDouble(sigClose + (double)side * tpR * hypRisk, g_blDigits);
   if(!fresh) return;
   if(!QN_SuEntryAllowed(magic, MM_SPREAD_MAX, now, g_qnMaxPosMM)) return;
   double rm = QN_MakerProbMult(tf, side, atrVal, slPrice, o1, h1, l1, sigClose);
   double slOut = 0.0, tpOut = 0.0;
   if(QN_SuSendBracketSL(side, slPrice, tpR, magic, comment, slOut, tpOut, rm))
   {
      g_mmSigSl = slOut; g_mmSigTp = tpOut;
      g_mmSigBar = sigTime; g_mmSigDir = side;
   }
}

//--- pool 1: H1 sweep of previous UTC-day high/low, UTC 07-20, H4 trend
void QN_MakerEvalH1Day(datetime bar0, datetime now)
{
   bool fresh = ((long)(now - bar0) <= (long)MM_FRESH_SEC);
   datetime sigTime = iTime(_Symbol, PERIOD_H1, 1);
   if(sigTime <= 0) return;
   int uh = QN_SuUtcHour(sigTime);
   if(uh < MM_UTC_DAY_START || uh >= MM_UTC_DAY_END) return;
   int trend = QN_SuEmaTrend(hMmEma50H4, hMmEma200H4);
   if(trend == 0) return;
   if(!QN_MakerLoadPrevDay(sigTime)) return;
   double atrArr[1];
   if(CopyBuffer(hMmAtrH1, 0, 1, 1, atrArr) != 1 || atrArr[0] <= 0.0) return;
   double atrVal = atrArr[0];
   double o1 = iOpen(_Symbol, PERIOD_H1, 1);
   double h1 = iHigh(_Symbol, PERIOD_H1, 1);
   double l1 = iLow(_Symbol, PERIOD_H1, 1);
   double c1 = iClose(_Symbol, PERIOD_H1, 1);
   if(c1 <= 0.0 || o1 <= 0.0) return;
   int side = 0;
   if(l1 <= g_mmPdl - MM_DAY_K * atrVal && c1 > g_mmPdl && c1 <= g_mmPdh && c1 > o1) side = 1;
   else if(h1 >= g_mmPdh + MM_DAY_K * atrVal && c1 < g_mmPdh && c1 >= g_mmPdl && c1 < o1) side = -1;
   if(side == 0 || side != trend) return;
   g_mmTrend = trend;
   double sl = (side > 0) ? (l1 - MM_SL_BUF_ATR * atrVal) : (h1 + MM_SL_BUF_ATR * atrVal);
   QN_MakerTry(PERIOD_H1, side, sl, MM_TP_DAY_R, atrVal, o1, h1, l1, c1, sigTime, now, fresh, g_blMagic + MM_MAGIC_OFF, "QN|MMD");
}

//--- pool 2: M30 sweep of London range, UTC 12-20, triple trend alignment
void QN_MakerEvalM30Lon(datetime bar0, datetime now)
{
   bool fresh = ((long)(now - bar0) <= (long)MM_FRESH_SEC);
   datetime sigTime = iTime(_Symbol, PERIOD_M30, 1);
   if(sigTime <= 0) return;
   int uh = QN_SuUtcHour(sigTime);
   if(uh < MM_UTC_LON_START || uh >= MM_UTC_LON_END) return;
   int trend = QN_MakerTrendAll3();
   if(trend == 0) return;
   if(!QN_MakerLoadLondon(sigTime)) return;
   double atrArr[1];
   if(CopyBuffer(hMmAtrM30, 0, 1, 1, atrArr) != 1 || atrArr[0] <= 0.0) return;
   double atrVal = atrArr[0];
   double o1 = iOpen(_Symbol, PERIOD_M30, 1);
   double h1 = iHigh(_Symbol, PERIOD_M30, 1);
   double l1 = iLow(_Symbol, PERIOD_M30, 1);
   double c1 = iClose(_Symbol, PERIOD_M30, 1);
   if(c1 <= 0.0 || o1 <= 0.0) return;
   int side = 0;
   if(l1 <= g_mmLl - MM_LON_K * atrVal && c1 > g_mmLl && c1 <= g_mmLh && c1 > o1) side = 1;
   else if(h1 >= g_mmLh + MM_LON_K * atrVal && c1 < g_mmLh && c1 >= g_mmLl && c1 < o1) side = -1;
   if(side == 0 || side != trend) return;
   g_mmTrend = trend;
   double sl = (side > 0) ? (g_mmLl - MM_SL_BUF_ATR * atrVal) : (g_mmLh + MM_SL_BUF_ATR * atrVal);
   QN_MakerTry(PERIOD_M30, side, sl, MM_TP_LON30_R, atrVal, o1, h1, l1, c1, sigTime, now, fresh, g_blMagic + MM_MAGIC_OFF, "QN|MML30");
}

//--- pool 3: H1 sweep of London range, UTC 12-20, triple trend alignment
void QN_MakerEvalH1Lon(datetime bar0, datetime now)
{
   bool fresh = ((long)(now - bar0) <= (long)MM_FRESH_SEC);
   datetime sigTime = iTime(_Symbol, PERIOD_H1, 1);
   if(sigTime <= 0) return;
   int uh = QN_SuUtcHour(sigTime);
   if(uh < MM_UTC_LON_START || uh >= MM_UTC_LON_END) return;
   int trend = QN_MakerTrendAll3();
   if(trend == 0) return;
   if(!QN_MakerLoadLondon(sigTime)) return;
   double atrArr[1];
   if(CopyBuffer(hMmAtrH1, 0, 1, 1, atrArr) != 1 || atrArr[0] <= 0.0) return;
   double atrVal = atrArr[0];
   double o1 = iOpen(_Symbol, PERIOD_H1, 1);
   double h1 = iHigh(_Symbol, PERIOD_H1, 1);
   double l1 = iLow(_Symbol, PERIOD_H1, 1);
   double c1 = iClose(_Symbol, PERIOD_H1, 1);
   if(c1 <= 0.0 || o1 <= 0.0) return;
   int side = 0;
   if(l1 <= g_mmLl - MM_LON_K * atrVal && c1 > g_mmLl && c1 <= g_mmLh && c1 > o1) side = 1;
   else if(h1 >= g_mmLh + MM_LON_K * atrVal && c1 < g_mmLh && c1 >= g_mmLl && c1 < o1) side = -1;
   if(side == 0 || side != trend) return;
   g_mmTrend = trend;
   double sl = (side > 0) ? (l1 - MM_SL_BUF_ATR * atrVal) : (h1 + MM_SL_BUF_ATR * atrVal);
   QN_MakerTry(PERIOD_H1, side, sl, MM_TP_LON1_R, atrVal, o1, h1, l1, c1, sigTime, now, fresh, g_blMagic + MM_MAGIC_OFF, "QN|MML1");
}

void QN_MakerTick(datetime now)
{
   QN_SuTrailTick(g_blMagic + MM_MAGIC_OFF, true, 0.0, MM_TRAIL_START_R, false, 0.0,
                  hMmAtrH1, hMmAtrM30, "MML30", MM_LOCK_R, true,
                  0.0, 0.0, 0.0, 0.0, MM_TRAIL_DIST_R, 0.0);
   datetime b30 = iTime(_Symbol, PERIOD_M30, 0);
   datetime b1  = iTime(_Symbol, PERIOD_H1, 0);
   if(b30 <= 0 || b1 <= 0) return;
   bool new30 = (b30 != g_mmLastM30);
   bool new1  = (b1 != g_mmLastH1);
   if(!new30 && !new1) return;
   if(new30) g_mmLastM30 = b30;
   if(new1)  g_mmLastH1  = b1;
   g_mmReady = true;
   g_mmEvalSide = 0;
   if(new1)  QN_MakerEvalH1Day(b1, now);
   if(new30) QN_MakerEvalM30Lon(b30, now);
   if(new1)  QN_MakerEvalH1Lon(b1, now);
}

#endif
