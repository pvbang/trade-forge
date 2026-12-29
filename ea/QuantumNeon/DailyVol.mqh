//+------------------------------------------------------------------+
//| DailyVol.mqh — UTC daily volatility aggregation from M5 history  |
//| Used by UbsAtrEngine.mqh: incrementally builds causal UTC D1     |
//| OHLC bars (zero lookahead) and exposes previous-closed-day       |
//| ATR14 alongside its trailing 250-day median.                     |
//+------------------------------------------------------------------+
#ifndef QN_DAILYVOL_MQH
#define QN_DAILYVOL_MQH

#include "StratUtil.mqh"

#define QN_DVOL_MAX       700
#define QN_DVOL_M5_LOAD   90000

long     g_dvolKey[QN_DVOL_MAX];
double   g_dvolH[QN_DVOL_MAX], g_dvolL[QN_DVOL_MAX], g_dvolC[QN_DVOL_MAX];
int      g_dvolCnt[QN_DVOL_MAX];
int      g_dvolN = 0;
bool     g_dvolReady = false;
datetime g_dvolLastM5 = 0;
datetime g_dvolLastInitTry = 0;
int      g_dvolInitTries = 0;
long     g_dvolBucket = -1;
int      g_dvolBaseOff = 0;

int QN_DvolOffAt(datetime serverTime, int base)
{
   MqlDateTime d;
   TimeToStruct(serverTime, d);
   if(d.mon >= 4 && d.mon <= 10) return (base > 0) ? (base + 3600) : base;
   if(d.mon <= 2 || d.mon >= 12) return base;
   return QN_SuOffsetFromBaseSec(serverTime, base);
}

void QN_DvolAppend(long key, double h, double l, double c)
{
   if(g_dvolN >= QN_DVOL_MAX - 2)
   {
      int drop = 200;
      for(int i = 0; i < g_dvolN - drop; i++)
      {
         g_dvolKey[i] = g_dvolKey[i + drop];
         g_dvolH[i]   = g_dvolH[i + drop];
         g_dvolL[i]   = g_dvolL[i + drop];
         g_dvolC[i]   = g_dvolC[i + drop];
         g_dvolCnt[i] = g_dvolCnt[i + drop];
      }
      g_dvolN -= drop;
   }
   int i = g_dvolN;
   g_dvolKey[i] = key;
   g_dvolH[i] = h; g_dvolL[i] = l; g_dvolC[i] = c; g_dvolCnt[i] = 1;
   g_dvolN++;
}

void QN_DvolInit()
{
   if(g_dvolReady) return;
   datetime curTryT = iTime(_Symbol, PERIOD_M5, 0);
   if(curTryT <= 0 || curTryT == g_dvolLastInitTry) return;   // wait for M5 sync; retry at most once per new M5 bar
   g_dvolLastInitTry = curTryT;
   g_dvolInitTries++;
   g_dvolBaseOff = QN_SuServerBaseOffsetSec();
   MqlRates r[];
   int n = CopyRates(_Symbol, PERIOD_M5, 0, QN_DVOL_M5_LOAD, r);
   if(n < 500) return;   // wait for minimal M5 history before aggregating UTC days
   g_dvolN = 0;
   for(int i = 0; i < n; i++)
   {
      int off = QN_DvolOffAt(r[i].time, g_dvolBaseOff);
      long utcT = (long)r[i].time - (long)off;
      long key = utcT / 86400;
      if(g_dvolN > 0 && key == g_dvolKey[g_dvolN - 1])
      {
         int j = g_dvolN - 1;
         if(r[i].high > g_dvolH[j]) g_dvolH[j] = r[i].high;
         if(r[i].low  < g_dvolL[j]) g_dvolL[j] = r[i].low;
         g_dvolC[j] = r[i].close;
         g_dvolCnt[j]++;
      }
      else
         QN_DvolAppend(key, r[i].high, r[i].low, r[i].close);
   }
   // Require >=200 UTC days so 250-day trailing median never locks on cold-start partial history;
   // allow >=30-day fallback only after 10 M5 retries when broker history itself is shorter than 90k bars.
   bool shortHistFallback = (n < QN_DVOL_M5_LOAD && g_dvolInitTries >= 10 && g_dvolN >= 30);
   if(g_dvolN < 200 && !shortHistFallback) { g_dvolN = 0; return; }
   g_dvolLastM5 = iTime(_Symbol, PERIOD_M5, 0);
   g_dvolReady = true;
}

void QN_DvolUpdate(datetime now)
{
   if(!g_dvolReady)
   {
      QN_DvolInit();
      if(!g_dvolReady) return;
   }
   long b = (long)now / 300;
   if(b == g_dvolBucket) return;      // O(1) per tick; work only on a new M5 bar
   g_dvolBucket = b;
   datetime curT = iTime(_Symbol, PERIOD_M5, 0);
   if(curT <= 0) return;
   g_dvolBaseOff = QN_SuServerBaseOffsetSec();
   int offNow = QN_DvolOffAt(curT, g_dvolBaseOff);
   long keyNow = ((long)curT - (long)offNow) / 86400;
   if(curT != g_dvolLastM5)
   {
      long gapBars = (g_dvolLastM5 > 0 && curT > g_dvolLastM5) ? ((long)(curT - g_dvolLastM5) / 300L) : 1L;
      if(gapBars > 1L)
      {
         // Reconnect/gap self-heal: backfill missed closed M5 bars in chronological order (capped at 500)
         int want = (int)MathMin(gapBars + 2L, 500L);
         MqlRates mr[];
         ArraySetAsSeries(mr, false);
         int got = CopyRates(_Symbol, PERIOD_M5, 1, want, mr);
         for(int i = 0; i < got; i++)
         {
            if(mr[i].time < g_dvolLastM5) continue;
            int offM = QN_DvolOffAt(mr[i].time, g_dvolBaseOff);
            long keyM = ((long)mr[i].time - (long)offM) / 86400;
            if(g_dvolN > 0 && g_dvolKey[g_dvolN - 1] == keyM)
            {
               int jm = g_dvolN - 1;
               if(mr[i].high > g_dvolH[jm]) g_dvolH[jm] = mr[i].high;
               if(mr[i].low  < g_dvolL[jm]) g_dvolL[jm] = mr[i].low;
               g_dvolC[jm] = mr[i].close;
               g_dvolCnt[jm]++;
            }
            else
               QN_DvolAppend(keyM, mr[i].high, mr[i].low, mr[i].close);
         }
      }
      else
      {
         datetime pT = iTime(_Symbol, PERIOD_M5, 1);
         if(pT > 0 && g_dvolN > 0)
         {
            int offP = QN_DvolOffAt(pT, g_dvolBaseOff);
            long keyP = ((long)pT - (long)offP) / 86400;
            double pH = iHigh(_Symbol, PERIOD_M5, 1), pL = iLow(_Symbol, PERIOD_M5, 1);
            double pC = iClose(_Symbol, PERIOD_M5, 1);
            int jp = g_dvolN - 1;
            if(g_dvolKey[jp] == keyP)
            {
               if(pH > g_dvolH[jp]) g_dvolH[jp] = pH;
               if(pL < g_dvolL[jp]) g_dvolL[jp] = pL;
               g_dvolC[jp] = pC;
            }
         }
      }
      if(g_dvolN == 0 || keyNow != g_dvolKey[g_dvolN - 1])
         QN_DvolAppend(keyNow, iHigh(_Symbol, PERIOD_M5, 0), iLow(_Symbol, PERIOD_M5, 0), iClose(_Symbol, PERIOD_M5, 0));
      else
      {
         int j = g_dvolN - 1;
         double h0 = iHigh(_Symbol, PERIOD_M5, 0), l0 = iLow(_Symbol, PERIOD_M5, 0), c0 = iClose(_Symbol, PERIOD_M5, 0);
         if(h0 > g_dvolH[j]) g_dvolH[j] = h0;
         if(l0 < g_dvolL[j]) g_dvolL[j] = l0;
         g_dvolC[j] = c0;
         g_dvolCnt[j]++;
      }
      g_dvolLastM5 = curT;
   }
}

//--- last completed UTC day index (current forming day is the last array element)
int QN_DvolLastClosedIdx()
{
   return (g_dvolN >= 2) ? (g_dvolN - 2) : -1;
}

//--- ATR14 (simple TR mean, research parity) ending at raw day index `idx`
double QN_DvolRawAtr14(int idx)
{
   if(idx < 14) return 0.0;
   double sum = 0.0;
   for(int k = idx - 13; k <= idx; k++)
   {
      double pc = g_dvolC[k - 1];
      double tr = MathMax(g_dvolH[k] - g_dvolL[k],
                  MathMax(MathAbs(g_dvolH[k] - pc), MathAbs(g_dvolL[k] - pc)));
      sum += tr;
   }
   return sum / 14.0;
}

//--- prev-closed-day ATR14 and causal median of prior 250 daily ATR values
bool QN_DvolAtrCtx(double &atrOut, double &medOut)
{
   atrOut = 0.0; medOut = 0.0;
   int idx = QN_DvolLastClosedIdx();
   if(idx < 14) return false;
   atrOut = QN_DvolRawAtr14(idx);
   if(atrOut <= 0.0) return false;
   double vals[];
   int maxN = MathMin(250, idx - 14);
   int cnt = 0;
   ArrayResize(vals, maxN);
   for(int k = MathMax(14, idx - 250); k < idx; k++)
   {
      vals[cnt] = QN_DvolRawAtr14(k);
      if(vals[cnt] > 0.0) cnt++;
   }
   if(cnt < 20) { medOut = atrOut; return true; }
   ArrayResize(vals, cnt);
   ArraySort(vals);
   medOut = (cnt % 2 == 1) ? vals[cnt / 2] : 0.5 * (vals[cnt / 2 - 1] + vals[cnt / 2]);
   return true;
}

//--- convenience helper: previous-closed-day UTC ATR14 (0 if unavailable)
double QN_DvolAtr14()
{
   int idx = QN_DvolLastClosedIdx();
   if(idx < 14) return 0.0;
   return QN_DvolRawAtr14(idx);
}

#endif
