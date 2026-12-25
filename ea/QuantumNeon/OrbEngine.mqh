//+------------------------------------------------------------------+
//| OrbEngine.mqh — Quantum Neon v1.13 Opening Range Breakout (NY)   |
//| Knowledge-base "one-candle / opening range" rule, H1:            |
//|  - range = high/low of the 13:00 UTC H1 bar (NY opening hour);  |
//|  - within 14..20 UTC H1 bar close beyond range +/- 0.05*ATR(H1)  |
//|    (prev close inside), in H4 EMA50/200 trend direction, first   |
//|    breakout per direction per day;                               |
//|  - SL = opposite side of range -/+ 0.2*ATR; TP = 3R;             |
//|    9h time exit; max 3 positions; magic = base + 73.             |
//+------------------------------------------------------------------+
#ifndef QN_ORB_MQH
#define QN_ORB_MQH

#include "StratUtil.mqh"

#define ORB_MAGIC_OFF     73
#define ORB_ATR_PERIOD    14
#define ORB_SESS_HOUR     13
#define ORB_END_HOUR      21
#define ORB_BRK_BUF_ATR   0.05
#define ORB_SL_BUF_ATR    0.2
#define ORB_TP_R          3.0
#define ORB_MAX_HOLD_SEC  32400
#define ORB_SPREAD_MAX    150
#define ORB_FRESH_SEC     120

int      hOrbAtr = INVALID_HANDLE;
int      hOrbEma50H4 = INVALID_HANDLE;
int      hOrbEma200H4 = INVALID_HANDLE;
datetime g_orbLastH1 = 0;
datetime g_orbLastM15 = 0;
datetime g_orbSigBar = 0;
long     g_orbRangeKey = -1;
double   g_orbRh = 0.0, g_orbRl = 0.0;
long     g_orbDoneBuyKey = -1, g_orbDoneSellKey = -1;
int      g_orbSigDir = 0, g_orbEvalSide = 0, g_orbTrend = 0;
double   g_orbSigSl = 0.0, g_orbSigTp = 0.0;
bool     g_orbReady = false;

void QN_OrbReset()
{
   g_orbLastH1 = 0; g_orbLastM15 = 0; g_orbSigBar = 0;
   g_orbRangeKey = -1; g_orbRh = 0.0; g_orbRl = 0.0;
   g_orbDoneBuyKey = -1; g_orbDoneSellKey = -1;
   g_orbSigDir = 0; g_orbEvalSide = 0; g_orbTrend = 0;
   g_orbSigSl = 0.0; g_orbSigTp = 0.0; g_orbReady = false;
}

bool QN_OrbInit()
{
   QN_OrbReset();
   if(hOrbAtr != INVALID_HANDLE) { IndicatorRelease(hOrbAtr); hOrbAtr = INVALID_HANDLE; }
   if(hOrbEma50H4 != INVALID_HANDLE) { IndicatorRelease(hOrbEma50H4); hOrbEma50H4 = INVALID_HANDLE; }
   if(hOrbEma200H4 != INVALID_HANDLE) { IndicatorRelease(hOrbEma200H4); hOrbEma200H4 = INVALID_HANDLE; }
   hOrbAtr = iATR(_Symbol, PERIOD_H1, ORB_ATR_PERIOD);
   hOrbEma50H4 = iMA(_Symbol, PERIOD_H4, 50, 0, MODE_EMA, PRICE_CLOSE);
   hOrbEma200H4 = iMA(_Symbol, PERIOD_H4, 200, 0, MODE_EMA, PRICE_CLOSE);
   return (hOrbAtr != INVALID_HANDLE && hOrbEma50H4 != INVALID_HANDLE && hOrbEma200H4 != INVALID_HANDLE);
}

void QN_OrbDeinit()
{
   if(hOrbAtr != INVALID_HANDLE) { IndicatorRelease(hOrbAtr); hOrbAtr = INVALID_HANDLE; }
   if(hOrbEma50H4 != INVALID_HANDLE) { IndicatorRelease(hOrbEma50H4); hOrbEma50H4 = INVALID_HANDLE; }
   if(hOrbEma200H4 != INVALID_HANDLE) { IndicatorRelease(hOrbEma200H4); hOrbEma200H4 = INVALID_HANDLE; }
}

void QN_OrbTick(datetime now)
{
   long magic = g_blMagic + ORB_MAGIC_OFF;
   datetime m15 = iTime(_Symbol, PERIOD_M15, 0);
   if(m15 > 0 && m15 != g_orbLastM15)
   {
      g_orbLastM15 = m15;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         ulong tk = PositionGetTicket(i);
         if(tk == 0) continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != magic) continue;
         datetime pt = (datetime)PositionGetInteger(POSITION_TIME);
         if((long)(now - pt) >= (long)ORB_MAX_HOLD_SEC) BL_ClosePosition(tk, "QN|orb-time");
      }
   }
   datetime b1 = iTime(_Symbol, PERIOD_H1, 0);
   if(b1 <= 0 || b1 == g_orbLastH1) return;
   g_orbLastH1 = b1;
   g_orbReady = true;
   g_orbEvalSide = 0;
   datetime sigTime = iTime(_Symbol, PERIOD_H1, 1);
   if(sigTime <= 0) return;
   int uh = QN_SuUtcHour(sigTime);
   double o1 = iOpen(_Symbol, PERIOD_H1, 1);
   double h1 = iHigh(_Symbol, PERIOD_H1, 1);
   double l1 = iLow(_Symbol, PERIOD_H1, 1);
   double c1 = iClose(_Symbol, PERIOD_H1, 1);
   double cp = iClose(_Symbol, PERIOD_H1, 2);
   if(o1 <= 0.0 || h1 <= l1 || c1 <= 0.0 || cp <= 0.0) return;
   double atrS = QN_SuAtrSma(PERIOD_H1, 1, ORB_ATR_PERIOD);
   if(atrS <= 0.0) return;
   long dayKey = (long)QN_SuToUtc(sigTime) / 86400;
   if(uh == ORB_SESS_HOUR) { g_orbRangeKey = dayKey; g_orbRh = h1; g_orbRl = l1; return; }
   if(uh <= ORB_SESS_HOUR || uh >= ORB_END_HOUR) return;
   if(g_orbRangeKey != dayKey || g_orbRh <= g_orbRl) return;
   g_orbTrend = QN_SuEmaTrend(hOrbEma50H4, hOrbEma200H4);
   int trend = g_orbTrend;
   if(trend == 0) return;
   double buf = ORB_BRK_BUF_ATR * atrS;
   int side = 0;
   if(trend == 1 && c1 > g_orbRh + buf && cp <= g_orbRh + buf && g_orbDoneBuyKey != dayKey)
   { side = 1; g_orbDoneBuyKey = dayKey; }
   else if(trend == -1 && c1 < g_orbRl - buf && cp >= g_orbRl - buf && g_orbDoneSellKey != dayKey)
   { side = -1; g_orbDoneSellKey = dayKey; }
   if(side == 0) return;
   double sl = (side > 0) ? (g_orbRl - ORB_SL_BUF_ATR * atrS) : (g_orbRh + ORB_SL_BUF_ATR * atrS);
   double risk = MathAbs(c1 - sl);
   if(risk < 0.3 * atrS || risk > 5.0 * atrS) return;
   g_orbEvalSide = side;
   g_orbSigBar = sigTime; g_orbSigDir = side;
   g_orbSigSl = NormalizeDouble(sl, g_blDigits);
   g_orbSigTp = NormalizeDouble(c1 + (double)side * ORB_TP_R * risk, g_blDigits);
   bool fresh = ((long)(now - b1) <= (long)ORB_FRESH_SEC);
   if(!fresh) return;
   if(!QN_SuEntryAllowed(magic, ORB_SPREAD_MAX, now, g_qnMaxPosORB)) return;
   double slOut = 0.0, tpOut = 0.0;
   if(QN_SuSendBracketSL(side, sl, ORB_TP_R, magic, "QN|ORB", slOut, tpOut, 1.0))
   { g_orbSigSl = slOut; g_orbSigTp = tpOut; g_orbSigBar = sigTime; g_orbSigDir = side; }
}

#endif
