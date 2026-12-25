//+------------------------------------------------------------------+
//| PivotEngine.mqh — Quantum Neon v1.09 Pivot & Key Levels          |
//| Method: EAFree Pivot & Key Levels Full Suite v1.0 (Classic daily |
//| pivots + key levels + round numbers; rejection & breakout).      |
//| Multi-timeframe / all-level enhanced version (2019-2026 M5-path  |
//| research + MT5 real ticks; see QUANTUM_NEON.md §9):              |
//|  - H1 closed-bar signals; all UTC sessions;                      |
//|  - levels from last closed D1: PDH, PDL, PWH, PWL, round 25/50/  |
//|    100 grid around PDC, Classic S1/R1/S2/R2/S3/R3/P;             |
//|  - triple trend alignment (D1 EMA20/50 == H4 EMA50/200 ==        |
//|    H1 EMA50/200) must match trade side;                          |
//|  - body filter: |close-open| >= 0.40 * (high-low) of signal bar; |
//|  - priority: all breakout rules first (close beyond level by     |
//|    0.15*ATR with prev close on the other side within 0.05*ATR),  |
//|    then all rejection rules (wick touches level within 0.10*ATR |
//|    and close returns on the original side with matching body);   |
//|    first qualifying level in list order wins;                    |
//|  - v1.10: SL = close -/+ 1.25*ATR14(H1); TP cap 12R (removed   |
//|    once ratchet trail active from +2R: 3.5xATR -> 2.5x at +3R  |
//|    -> 1.5x at +5R, profit floor +0.3R); up to 3 concurrent;     |
//|    magic = base+71.                                              |
//+------------------------------------------------------------------+
#ifndef QN_PIVOT_MQH
#define QN_PIVOT_MQH

#include "StratUtil.mqh"

#define PV_MAGIC_OFF        71
#define PV_ATR_PERIOD       14
#define PV_TOL_ATR          0.10      // rejection touch tolerance
#define PV_BRK_BUF_ATR      0.15      // breakout close buffer beyond level
#define PV_BRK_PREV_ATR     0.05      // previous close proximity to level
#define PV_MIN_BODY         0.40      // body / range floor
#define PV_SL_ATR_MULT      1.25   // v1.09 (was 1.5)
#define PV_TP_BRK_R         12.0   // far cap (removed once trail active)
#define PV_TP_REJ_R         12.0
#define PV_MAX_POS          8      // v1.11: concurrent positions (research: mc8 captures 98% of signals)
#define PV_TRAIL_DIST_R     2.0    // v1.11: trail distance in risk units (tighter than 3.5xATR)
#define PV_TRAIL_START_R    1.5    // v1.11: activate after +1.5R favourable
#define PV_LOCK_R           0.2    // profit floor once trail active
#define PV_PROB_LO          0.3151 // v1.11 win-probability sizing thresholds
#define PV_PROB_HI          0.3930
#define PV_SPREAD_MAX       150
#define PV_FRESH_SEC        120
#define PV_LEVELS           17

int      hPvAtr = INVALID_HANDLE;
int      hPvAtrM30 = INVALID_HANDLE;
int      hPvRsi = INVALID_HANDLE;
int      hPvEma20D1 = INVALID_HANDLE;
int      hPvEma50D1 = INVALID_HANDLE;
int      hPvEma50H4 = INVALID_HANDLE;
int      hPvEma200H4 = INVALID_HANDLE;
int      hPvEma50H1 = INVALID_HANDLE;
int      hPvEma200H1 = INVALID_HANDLE;
datetime g_pvLastH1 = 0;
datetime g_pvLastM30 = 0;
datetime g_pvSigBar = 0;
int      g_pvSigDir = 0;
double   g_pvSigSl = 0.0, g_pvSigTp = 0.0;
int      g_pvEvalSide = 0;
int      g_pvTrend = 0;
string   g_pvEvalName = "";
double   g_pvLevel = 0.0;
bool     g_pvReady = false;
double   g_pvP = 0.0, g_pvS1 = 0.0, g_pvR1 = 0.0;
double   g_pvPdh = 0.0, g_pvPdl = 0.0, g_pvPdc = 0.0, g_pvPwh = 0.0, g_pvPwl = 0.0;

void QN_PivotReset()
{
   g_pvLastH1 = 0; g_pvLastM30 = 0;
   g_pvSigBar = 0; g_pvSigDir = 0; g_pvSigSl = 0.0; g_pvSigTp = 0.0;
   g_pvEvalSide = 0; g_pvTrend = 0; g_pvEvalName = ""; g_pvLevel = 0.0; g_pvReady = false;
   g_pvP = 0.0; g_pvS1 = 0.0; g_pvR1 = 0.0;
   g_pvPdh = 0.0; g_pvPdl = 0.0; g_pvPdc = 0.0; g_pvPwh = 0.0; g_pvPwl = 0.0;
}

bool QN_PivotInit()
{
   QN_PivotReset();
   QN_SuTrailReset();
   hPvAtr = iATR(_Symbol, PERIOD_H1, PV_ATR_PERIOD);
   hPvAtrM30 = iATR(_Symbol, PERIOD_M30, PV_ATR_PERIOD);
   hPvRsi = iRSI(_Symbol, PERIOD_H1, 14, PRICE_CLOSE);
   hPvEma20D1 = iMA(_Symbol, PERIOD_D1, 20, 0, MODE_EMA, PRICE_CLOSE);
   hPvEma50D1 = iMA(_Symbol, PERIOD_D1, 50, 0, MODE_EMA, PRICE_CLOSE);
   hPvEma50H4 = iMA(_Symbol, PERIOD_H4, 50, 0, MODE_EMA, PRICE_CLOSE);
   hPvEma200H4 = iMA(_Symbol, PERIOD_H4, 200, 0, MODE_EMA, PRICE_CLOSE);
   hPvEma50H1 = iMA(_Symbol, PERIOD_H1, 50, 0, MODE_EMA, PRICE_CLOSE);
   hPvEma200H1 = iMA(_Symbol, PERIOD_H1, 200, 0, MODE_EMA, PRICE_CLOSE);
   return (hPvAtr != INVALID_HANDLE && hPvAtrM30 != INVALID_HANDLE && hPvRsi != INVALID_HANDLE && hPvEma20D1 != INVALID_HANDLE && hPvEma50D1 != INVALID_HANDLE &&
           hPvEma50H4 != INVALID_HANDLE && hPvEma200H4 != INVALID_HANDLE &&
           hPvEma50H1 != INVALID_HANDLE && hPvEma200H1 != INVALID_HANDLE);
}

void QN_PivotDeinit()
{
   if(hPvAtr != INVALID_HANDLE) { IndicatorRelease(hPvAtr); hPvAtr = INVALID_HANDLE; }
   if(hPvAtrM30 != INVALID_HANDLE) { IndicatorRelease(hPvAtrM30); hPvAtrM30 = INVALID_HANDLE; }
   if(hPvRsi != INVALID_HANDLE) { IndicatorRelease(hPvRsi); hPvRsi = INVALID_HANDLE; }
   if(hPvEma20D1 != INVALID_HANDLE) { IndicatorRelease(hPvEma20D1); hPvEma20D1 = INVALID_HANDLE; }
   if(hPvEma50D1 != INVALID_HANDLE) { IndicatorRelease(hPvEma50D1); hPvEma50D1 = INVALID_HANDLE; }
   if(hPvEma50H4 != INVALID_HANDLE) { IndicatorRelease(hPvEma50H4); hPvEma50H4 = INVALID_HANDLE; }
   if(hPvEma200H4 != INVALID_HANDLE) { IndicatorRelease(hPvEma200H4); hPvEma200H4 = INVALID_HANDLE; }
   if(hPvEma50H1 != INVALID_HANDLE) { IndicatorRelease(hPvEma50H1); hPvEma50H1 = INVALID_HANDLE; }
   if(hPvEma200H1 != INVALID_HANDLE) { IndicatorRelease(hPvEma200H1); hPvEma200H1 = INVALID_HANDLE; }
}

int QN_PivotTrendAll3()
{
   int d1 = QN_SuEmaTrend(hPvEma20D1, hPvEma50D1);
   if(d1 == 0) return 0;
   int h4 = QN_SuEmaTrend(hPvEma50H4, hPvEma200H4);
   if(h4 != d1) return 0;
   int h1 = QN_SuEmaTrend(hPvEma50H1, hPvEma200H1);
   if(h1 != d1) return 0;
   return d1;
}

//--- v1.11 logistic win-probability multiplier P(reach +2R before SL, 48h)
double QN_PivotProbMult(int side, double atrS, double c1, double pdh, double pdl,
                        double rsi, bool isBrk, string nm, int utcHour)
{
   if(atrS <= 0.0 || pdh <= pdl || rsi <= 0.0 || c1 <= 0.0) return 1.0;
   double f_posday = QN_SuClamp(side * ((c1 - pdl) / (pdh - pdl) - 0.5) * 2.0, -2.1855, 3.6736);
   double room = QN_SuClamp(((side > 0) ? (pdh - c1) : (c1 - pdl)) / atrS, -4.7559, 8.1148);
   double f_rsi = QN_SuClamp(side * (rsi - 50.0) / 50.0, -0.3839, 0.6668);
   double atrp = QN_SuClamp(atrS / c1 * 100.0, 0.1088, 0.8244);
   double is_brk = isBrk ? 1.0 : 0.0;
   double g_day = (nm == "PDH" || nm == "PDL") ? 1.0 : 0.0;
   double g_week = (nm == "PWH" || nm == "PWL") ? 1.0 : 0.0;
   double g_round = (nm == "R25" || nm == "R50" || nm == "R100") ? 1.0 : 0.0;
   int sess = (utcHour < 7) ? 0 : ((utcHour < 12) ? 1 : ((utcHour < 21) ? 2 : 3));
   double z = -0.36703 + 0.157651 * f_posday - 0.022653 * room - 0.445963 * f_rsi
              - 0.810437 * atrp - 0.011772 * is_brk + 0.011312 * g_day + 0.259801 * g_week
              - 0.109863 * g_round + 0.018213 * (double)sess;
   return QN_SuProbMult(QN_SuSig(z), PV_PROB_LO, PV_PROB_HI);
}

void QN_PivotEvalTf(ENUM_TIMEFRAMES tf, int hAtr, datetime bar0, datetime now)
{
   g_pvReady = true;
   g_pvEvalSide = 0;
   g_pvEvalName = "";
   g_pvLevel = 0.0;
   bool fresh = ((long)(now - bar0) <= (long)PV_FRESH_SEC);
   g_pvTrend = QN_PivotTrendAll3();
   if(g_pvTrend == 0) return;
   datetime sigTime = iTime(_Symbol, tf, 1);
   if(sigTime <= 0) return;
   // daily / weekly key levels from last closed D1 bars
   double pdh = iHigh(_Symbol, PERIOD_D1, 1);
   double pdl = iLow(_Symbol, PERIOD_D1, 1);
   double pdc = iClose(_Symbol, PERIOD_D1, 1);
   if(pdh <= 0.0 || pdl <= 0.0 || pdc <= 0.0) return;
   double pwh = 0.0, pwl = 0.0;
   bool hasWH = QN_SuPrevWeekHL(sigTime, pwh, pwl);
   g_pvPdh = pdh; g_pvPdl = pdl; g_pvPdc = pdc;
   g_pvP = (pdh + pdl + pdc) / 3.0;
   g_pvS1 = 2.0 * g_pvP - pdh;
   g_pvR1 = 2.0 * g_pvP - pdl;
   g_pvPwh = hasWH ? pwh : 0.0;
   g_pvPwl = hasWH ? pwl : 0.0;
   double p = g_pvP;
   double s2 = p - (pdh - pdl);
   double r2 = p + (pdh - pdl);
   double s3 = pdl - 2.0 * (pdh - p);
   double r3 = pdh + 2.0 * (p - pdl);
   double atrArr[1];
   if(CopyBuffer(hPvAtr, 0, 1, 1, atrArr) != 1 || atrArr[0] <= 0.0) return;
   double atrVal = atrArr[0];
   double o1 = iOpen(_Symbol, tf, 1);
   double h1 = iHigh(_Symbol, tf, 1);
   double l1 = iLow(_Symbol, tf, 1);
   double c1 = iClose(_Symbol, tf, 1);
   double c2 = iClose(_Symbol, tf, 2);
   if(c1 <= 0.0 || o1 <= 0.0 || c2 <= 0.0 || h1 <= l1) return;
   double rng = h1 - l1;
   bool bodyOk = (MathAbs(c1 - o1) >= PV_MIN_BODY * rng);
   if(!bodyOk) return;
   // levels in fixed priority order: PDH, PDL, PWH, PWL, round grid, S/R/P
   double vals[PV_LEVELS];
   string names[PV_LEVELS];
   vals[0] = pdh; names[0] = "PDH";
   vals[1] = pdl; names[1] = "PDL";
   vals[2] = g_pvPwh; names[2] = "PWH";
   vals[3] = g_pvPwl; names[3] = "PWL";
   vals[4] = MathFloor(pdc / 25.0) * 25.0;  names[4] = "R25";
   vals[5] = MathCeil(pdc / 25.0) * 25.0;   names[5] = "R25";
   vals[6] = MathFloor(pdc / 50.0) * 50.0;  names[6] = "R50";
   vals[7] = MathCeil(pdc / 50.0) * 50.0;   names[7] = "R50";
   vals[8] = MathFloor(pdc / 100.0) * 100.0; names[8] = "R100";
   vals[9] = MathCeil(pdc / 100.0) * 100.0;  names[9] = "R100";
   vals[10] = g_pvS1; names[10] = "S1";
   vals[11] = g_pvR1; names[11] = "R1";
   vals[12] = s2; names[12] = "S2";
   vals[13] = r2; names[13] = "R2";
   vals[14] = s3; names[14] = "S3";
   vals[15] = r3; names[15] = "R3";
   vals[16] = p;  names[16] = "P";
   int side = 0; string nm = ""; bool isBrk = false; double chosen = 0.0;
   // 1) breakout rules (all levels first)
   double brkBuf = PV_BRK_BUF_ATR * atrVal;
   double prevBuf = PV_BRK_PREV_ATR * atrVal;
   for(int k = 0; k < PV_LEVELS; k++)
   {
      double L = vals[k];
      if(!MathIsValidNumber(L) || L <= 0.0) continue;
      bool buy = (c1 > L + brkBuf) && (c2 <= L + prevBuf);
      bool sell = (c1 < L - brkBuf) && (c2 >= L - prevBuf);
      if(buy)
      {
         if(g_pvTrend == 1) { side = 1; nm = names[k]; isBrk = true; chosen = L; break; }
         continue;
      }
      if(sell)
      {
         if(g_pvTrend == -1) { side = -1; nm = names[k]; isBrk = true; chosen = L; break; }
         continue;
      }
   }
   // 2) rejection rules (all levels) if no breakout
   if(side == 0)
   {
      double tol = PV_TOL_ATR * atrVal;
      for(int k = 0; k < PV_LEVELS; k++)
      {
         double L = vals[k];
         if(!MathIsValidNumber(L) || L <= 0.0) continue;
         bool buy = (l1 <= L + tol) && (c1 > L) && (c1 > o1);
         bool sell = (h1 >= L - tol) && (c1 < L) && (c1 < o1);
         if(buy)
         {
            if(g_pvTrend == 1) { side = 1; nm = names[k]; isBrk = false; chosen = L; break; }
            continue;
         }
         if(sell)
         {
            if(g_pvTrend == -1) { side = -1; nm = names[k]; isBrk = false; chosen = L; break; }
            continue;
         }
      }
   }
   if(side == 0) return;
   g_pvEvalSide = side;
   g_pvEvalName = nm + (isBrk ? " BRK" : " REJ");
   g_pvLevel = chosen;
   double tpR = isBrk ? PV_TP_BRK_R : PV_TP_REJ_R;
   double sl = c1 - (double)side * PV_SL_ATR_MULT * atrVal;
   double hypRisk = MathAbs(c1 - sl);
   g_pvSigBar = sigTime; g_pvSigDir = side;
   g_pvSigSl = NormalizeDouble(sl, g_blDigits);
   g_pvSigTp = NormalizeDouble(c1 + (double)side * tpR * hypRisk, g_blDigits);
   if(!fresh) return;
   long magic = g_blMagic + PV_MAGIC_OFF;
   if(!QN_SuEntryAllowed(magic, PV_SPREAD_MAX, now, g_qnMaxPosPV)) return;
   double rm = 1.0;
   if(tf == PERIOD_H1)
   {
      double atrS = QN_SuAtrSma(PERIOD_H1, 1, PV_ATR_PERIOD);
      double rsi = QN_SuBuf1(hPvRsi, 1);
      rm = QN_PivotProbMult(side, atrS, c1, pdh, pdl, rsi, isBrk, nm, QN_SuUtcHour(bar0));
   }
   double slOut = 0.0, tpOut = 0.0;
   if(QN_SuSendBracketSL(side, sl, tpR, magic, ((tf == PERIOD_M30) ? "QN|PIVM30" : "QN|PIV"), slOut, tpOut, rm))
   {
      g_pvSigSl = slOut; g_pvSigTp = tpOut;
      g_pvSigBar = sigTime; g_pvSigDir = side;
   }
}

void QN_PivotTick(datetime now)
{
   QN_SuTrailTick(g_blMagic + PV_MAGIC_OFF, true, 0.0, PV_TRAIL_START_R, false, 0.0,
                  hPvAtr, INVALID_HANDLE, "", PV_LOCK_R, true,
                  0.0, 0.0, 0.0, 0.0, PV_TRAIL_DIST_R, 0.0);
   datetime b30 = iTime(_Symbol, PERIOD_M30, 0);
   datetime b1  = iTime(_Symbol, PERIOD_H1, 0);
   if(b30 <= 0 || b1 <= 0) return;
   bool new30 = (b30 != g_pvLastM30);
   bool new1  = (b1 != g_pvLastH1);
   if(!new30 && !new1) return;
   if(new30) g_pvLastM30 = b30;
   if(new1)  g_pvLastH1 = b1;
   g_pvReady = true;
   if(new30) QN_PivotEvalTf(PERIOD_M30, hPvAtrM30, b30, now);
   if(new1)  QN_PivotEvalTf(PERIOD_H1, hPvAtr, b1, now);
}

#endif
