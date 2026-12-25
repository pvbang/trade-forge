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
//|    TP = 4R from fill; one position at a time; magic = base+76.   |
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
#define DM_TP_R             4.0
#define DM_SPREAD_MAX       150
#define DM_FRESH_SEC        120

int      hDmAtrM30 = INVALID_HANDLE;
int      hDmAtrH1  = INVALID_HANDLE;
int      hDmEma50H4  = INVALID_HANDLE;
int      hDmEma200H4 = INVALID_HANDLE;
datetime g_dmLastM30 = 0;
datetime g_dmLastH1 = 0;
datetime g_dmSigBar = 0;
int      g_dmSigDir = 0;
double   g_dmSigSl = 0.0, g_dmSigTp = 0.0;
int      g_dmEvalSide = 0;
int      g_dmTrend = 0;        // H4 EMA50/200 trend: +1 up, -1 down, 0 none
bool     g_dmReady = false;

void QN_DemarReset()
{
   g_dmLastM30 = 0; g_dmLastH1 = 0;
   g_dmSigBar = 0; g_dmSigDir = 0; g_dmSigSl = 0.0; g_dmSigTp = 0.0;
   g_dmEvalSide = 0; g_dmTrend = 0; g_dmReady = false;
}

bool QN_DemarInit()
{
   QN_DemarReset();
   if(hDmAtrM30 != INVALID_HANDLE) { IndicatorRelease(hDmAtrM30); hDmAtrM30 = INVALID_HANDLE; }
   if(hDmAtrH1  != INVALID_HANDLE) { IndicatorRelease(hDmAtrH1);  hDmAtrH1  = INVALID_HANDLE; }
   if(hDmEma50H4  != INVALID_HANDLE) { IndicatorRelease(hDmEma50H4);  hDmEma50H4  = INVALID_HANDLE; }
   if(hDmEma200H4 != INVALID_HANDLE) { IndicatorRelease(hDmEma200H4); hDmEma200H4 = INVALID_HANDLE; }
   hDmAtrM30 = iATR(_Symbol, PERIOD_M30, DM_ATR_PERIOD);
   hDmAtrH1  = iATR(_Symbol, PERIOD_H1, DM_ATR_PERIOD);
   hDmEma50H4  = iMA(_Symbol, PERIOD_H4, 50, 0, MODE_EMA, PRICE_CLOSE);
   hDmEma200H4 = iMA(_Symbol, PERIOD_H4, 200, 0, MODE_EMA, PRICE_CLOSE);
   return (hDmAtrM30 != INVALID_HANDLE && hDmAtrH1 != INVALID_HANDLE &&
           hDmEma50H4 != INVALID_HANDLE && hDmEma200H4 != INVALID_HANDLE);
}

void QN_DemarDeinit()
{
   if(hDmAtrM30 != INVALID_HANDLE) { IndicatorRelease(hDmAtrM30); hDmAtrM30 = INVALID_HANDLE; }
   if(hDmAtrH1  != INVALID_HANDLE) { IndicatorRelease(hDmAtrH1);  hDmAtrH1  = INVALID_HANDLE; }
   if(hDmEma50H4  != INVALID_HANDLE) { IndicatorRelease(hDmEma50H4);  hDmEma50H4  = INVALID_HANDLE; }
   if(hDmEma200H4 != INVALID_HANDLE) { IndicatorRelease(hDmEma200H4); hDmEma200H4 = INVALID_HANDLE; }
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
      if(orig == 0 || g_dmTrend == 0 || orig != -g_dmTrend) return;
      int side = g_dmTrend;
      g_dmEvalSide = side;
      double atrArr[1];
      if(CopyBuffer(hAtr, 0, 1, 1, atrArr) != 1 || atrArr[0] <= 0.0) return;
      double atrVal = atrArr[0];
      double sigClose = iClose(_Symbol, PERIOD_M30, 1);
      if(sigClose <= 0.0) return;
      datetime sigTime = iTime(_Symbol, PERIOD_M30, 1);
      double sigSl = sigClose - (double)side * DM_SL_ATR_MULT * atrVal;
      double sigTp = sigClose + (double)side * DM_TP_R * DM_SL_ATR_MULT * atrVal;
      g_dmSigBar = sigTime; g_dmSigDir = side;
      g_dmSigSl = NormalizeDouble(sigSl, g_blDigits);
      g_dmSigTp = NormalizeDouble(sigTp, g_blDigits);
      if(!fresh) return;
      long magic = g_blMagic + DM_MAGIC_OFF;
      if(!QN_SuEntryAllowed(magic, DM_SPREAD_MAX, now)) return;
      double slOut = 0.0, tpOut = 0.0;
      if(QN_SuSendBracketSL(side, sigSl, DM_TP_R, magic, "QN|DM13", slOut, tpOut))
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
      if(sigClose <= 0.0) return;
      datetime sigTime = iTime(_Symbol, PERIOD_H1, 1);
      double sigSl = sigClose - (double)side * DM_SL_ATR_MULT * atrVal;
      double sigTp = sigClose + (double)side * DM_TP_R * DM_SL_ATR_MULT * atrVal;
      g_dmSigBar = sigTime; g_dmSigDir = side;
      g_dmSigSl = NormalizeDouble(sigSl, g_blDigits);
      g_dmSigTp = NormalizeDouble(sigTp, g_blDigits);
      if(!fresh) return;
      long magic = g_blMagic + DM_MAGIC_OFF;
      if(!QN_SuEntryAllowed(magic, DM_SPREAD_MAX, now)) return;
      double slOut = 0.0, tpOut = 0.0;
      if(QN_SuSendBracketSL(side, sigSl, DM_TP_R, magic, "QN|DM13", slOut, tpOut))
      {
         g_dmSigSl = slOut; g_dmSigTp = tpOut;
         g_dmSigBar = sigTime; g_dmSigDir = side;
      }
   }
}

void QN_DemarTick(datetime now)
{
   datetime b30 = iTime(_Symbol, PERIOD_M30, 0);
   datetime b1  = iTime(_Symbol, PERIOD_H1, 0);
   if(b30 <= 0 || b1 <= 0) return;
   bool new30 = (b30 != g_dmLastM30);
   bool new1  = (b1 != g_dmLastH1);
   if(!new30 && !new1) return;
   if(new30) g_dmLastM30 = b30;
   if(new1)  g_dmLastH1  = b1;
   g_dmReady = true;
   g_dmTrend = QN_SuEmaTrend(hDmEma50H4, hDmEma200H4);
   if(new30) { g_dmEvalSide = 0; QN_DemarEval(PERIOD_M30, hDmAtrM30, b30, now); }
   if(new1)  { if(!new30) g_dmEvalSide = 0; QN_DemarEval(PERIOD_H1, hDmAtrH1, b1, now); }
}

#endif
