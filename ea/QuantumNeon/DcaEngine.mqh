//+------------------------------------------------------------------+
//| DcaEngine.mqh — Trend DCA (new in v1.03)                         |
//| Trend-following basket DCA:                                      |
//|  - bias: H1 + H4 EMA50/200 aligned (DC_BIAS_MODE)                |
//|  - signal: M15 closed-bar pullback to EMA20 + reclaim in trend   |
//|    direction, entry in the 13-20 UTC session when ATR14/ATR50   |
//|    >= 1.2 and trend strength >= 0.5 (DC_SIGNAL_MODE)              |
//|  - entry: market at M15 bar open (no pending, minimal slippage) |
//|  - rescue: add layers while price moves against the basket by    |
//|    0.35 x ATR(M15) from the last entry (max 5 layers, lot x1.5   |
//|    per layer = stronger rescue at better prices)                  |
//|  - every layer shares one basket TP (VWAP + DC_TP_ATR x ATR)     |
//|    and one hard basket SL (worst entry - DC_SL_ATR x ATR),       |
//|    synced to broker on every add (works even if EA is offline)   |
//|  - exits: basket TP/SL (broker + virtual), trend flip, equity    |
//|    stop, time exit, flat before weekend; latched close-all       |
//|  - risk mode sizes the base lot so the full basket at max        |
//|    layers hitting the basket SL risks ~InpRiskPercent of equity  |
//|  - magic = base + 70. Independent of other strategies.           |
//+------------------------------------------------------------------+
#ifndef QN_DCA_MQH
#define QN_DCA_MQH

#include "Exec.mqh"
#include "TrendEngine.mqh"   // read-only reuse: QN_ServerToUtc / QN_HourOfDay

#define DC_MAGIC_OFF          70
#define DC_BIAS_MODE          5      // 1=H1 EMA50/200, 2=M15 EMA50/200, 3=H1+M15, 4=H1 EMA20/50+close, 5=H1+H4 EMA50/200, 6=H1 EMA50/200+close side+slope
#define DC_SIGNAL_MODE        2      // 1=pullback reclaim+prevHigh, 2=pullback reclaim, 3=stoch cross, 4=RSI reclaim, 5=N-bar breakout, 6=engulfing, 7=EMA50 pullback reclaim
#define DC_MAX_LAYERS         5      // max positions per basket (first entry + DCA adds)
#define DC_STEP_ATR           0.35   // grid spacing beyond last entry (x M15 ATR)
#define DC_LOT_MULT           1.5    // lot multiplier per layer (1.0 = additive/equal)
#define DC_TP_ATR             1.0    // basket TP from VWAP (x M15 ATR)
#define DC_SL_ATR             3.0    // hard basket SL beyond worst entry (x M15 ATR)
#define DC_EQ_STOP_PCT        5.0    // close basket if floating loss >= % balance (0 = off)
#define DC_MAX_HOLD_H         24.0   // time exit hours (0 = off)
#define DC_MIN_ATR_POINTS     30.0   // minimum M15 ATR in points (0.30 USD)
#define DC_ATR_RATIO_MIN      1.2    // ATR14/ATR50 floor (0 = off)
#define DC_ATR_RATIO_MAX      0.0    // ATR14/ATR50 ceiling (0 = off)
#define DC_STRENGTH_MIN       0.5    // |H1 close - H1 EMA50| / H1 ATR floor (0 = off)
#define DC_SESS_START_UTC     13     // entry session start (UTC hour, inclusive)
#define DC_SESS_END_UTC       20     // entry session end (UTC hour, exclusive; <=start = off)
#define DC_MAX_EXT_ATR        1.5    // signal: max distance from EMA20 in ATR
#define DC_SPREAD_MAX         80     // spread cap (points) for entry/add
#define DC_FRI_BLOCK_HOUR     19     // no new entries Friday from this server hour
#define DC_FRI_CLOSE_HOUR     21     // close basket Friday from this server hour
#define DC_MARGIN_LEVEL_MIN   250.0  // skip adds when margin level below this (0 = off)
#define DC_STOCH_OS           30.0   // stochastic oversold threshold (mode 3)
#define DC_RSI_PULL           40.0   // RSI pullback threshold (mode 4)
#define DC_RSI_RECLAIM        50.0   // RSI reclaim level (mode 4)
#define DC_BREAKOUT_BARS      12     // breakout lookback bars (mode 5)

//--- UT Bot DCA (QN_STRAT_UTBOT_DCA): per-bar signal on the chart timeframe,
//    auto higher-timeframe bias. Separate parameter set from Trend DCA.
#define UB_ATR_PERIOD         22      // UT Bot ATR period
#define UB_KEY_VALUE          4.0     // UT Bot trailing stop multiplier (x ATR)
#define UB_LOOKBACK           200     // closed bars used to replay the trailing stop
#define UB_SIGNAL_MODE        2       // 1=UT flip bar only, 2=UT regime every closed bar
#define UB_BIAS_MODE          1       // 0=off, 1=auto higher TF EMA50/200, 2=+close side, 3=two higher TFs aligned
#define UB_MAX_LAYERS         5       // max positions per basket
#define UB_STEP_ATR           0.5     // grid spacing beyond last entry (x ATR)
#define UB_LOT_MULT           1.0     // lot multiplier per layer
#define UB_TP_ATR             0.8     // basket TP from VWAP (x ATR)
#define UB_SL_ATR             2.0     // hard basket SL beyond worst entry (x ATR)
#define UB_EQ_STOP_PCT        5.0     // close basket if floating loss >= % balance (0 = off)
#define UB_MAX_HOLD_H         4.0     // time exit hours (0 = off)
#define UB_MIN_ATR_POINTS     20.0    // minimum ATR in points
#define UB_ATR_RATIO_MIN      1.0     // ATR14/ATR50 floor (0 = off)
#define UB_ATR_RATIO_MAX      0.0     // ATR14/ATR50 ceiling (0 = off)
#define UB_STRENGTH_MIN       0.0     // |bias TF close - EMA50| / ATR floor (0 = off)
#define UB_SESS_START_UTC     12      // entry session start (UTC hour, inclusive)
#define UB_SESS_END_UTC       20      // entry session end (UTC hour, exclusive; <=start = off)
#define UB_SPREAD_MAX         50      // spread cap (points)
#define UB_FRI_BLOCK_HOUR     19      // no new entries Friday from this server hour
#define UB_FRI_CLOSE_HOUR     21      // close basket Friday from this server hour
#define UB_MARGIN_LEVEL_MIN   250.0   // skip adds when margin level below this (0 = off)
#define UB_ATR_SOURCE         1       // 0=ATR of signal TF, 1=ATR of auto bias TF (basket grid/TP/SL)

struct QNDcaCtx
{
   bool     ready;
   datetime barTime;
   double   open, high, low, close;
   double   prevOpen, prevHigh, prevLow, prevClose;
   double   atr, atrSlow;
   double   ema20, ema20Prev, ema50, ema200;
   double   h1Ema20, h1Ema50, h1Ema50Prev, h1Ema200, h1Close, h1Atr;
   double   h4Ema50, h4Ema200;
   double   ema50Prev;
   double   stochK, stochD, stochKPrev, stochDPrev;
   double   rsi, rsiPrev, rsiMin, rsiMax;
   double   hhN, llN;
   int      bias;
   bool     ubBuy, ubSell;
   int      ubDir;
   double   ubTs;
};

struct SDcaBasket
{
   int      count;
   int      dir;
   double   lots;
   double   avg;
   double   worst;
   double   lastEntry;
   double   firstLot;
   double   floatPnl;
   datetime openTime;
   ulong    firstTk;
   ulong    lastTk;
};

QNDcaCtx   g_dcCtx;
SDcaBasket g_dcTmp;
double     g_dcUbHist[65];   // UT trailing stop per closed bar (shift 1..64), read-only for chart overlay
int        g_dcUbHistN = 0;

int        hDcEma20 = INVALID_HANDLE;
int        hDcEma50 = INVALID_HANDLE;
int        hDcEma200 = INVALID_HANDLE;
int        hDcAtr = INVALID_HANDLE;
int        hDcAtrSlow = INVALID_HANDLE;
int        hDcH1Ema20 = INVALID_HANDLE;
int        hDcH1Ema50 = INVALID_HANDLE;
int        hDcH1Ema200 = INVALID_HANDLE;
int        hDcH1Atr = INVALID_HANDLE;
int        hDcH4Ema50 = INVALID_HANDLE;
int        hDcH4Ema200 = INVALID_HANDLE;
int        hDcStoch = INVALID_HANDLE;
int        hDcRsi = INVALID_HANDLE;

datetime   g_dcLastBar = 0;
datetime   g_dcCtxRetry = 0;
bool       g_dcHadBasket = false;
bool       g_dcExitLatch = false;
string     g_dcExitReason = "";
double     g_dcTpTarget = 0.0;
double     g_dcSlTarget = 0.0;
bool       g_dcTargetsValid = false;
datetime   g_dcLastSignalBar = 0;
int        g_dcPendDir = 0;
datetime   g_dcPendBar = 0;
datetime   g_dcPendLastTry = 0;
int        g_dcPendTries = 0;
datetime   g_dcAddLastTry = 0;
datetime   g_dcAddCoolUntil = 0;
int        g_dcAddTries = 0;
double     g_dcBasketBalStart = 0.0;
int        g_dcBasketMaxLayer = 0;
bool            g_dcUtBot = false;
ENUM_TIMEFRAMES g_dcSigTf = PERIOD_M15;
ENUM_TIMEFRAMES g_dcBiasTf = PERIOD_H1;
ENUM_TIMEFRAMES g_dcBiasTf2 = PERIOD_H4;

double QN_DcaBuf(int handle, int shift)
{
   double b[1];
   if(handle == INVALID_HANDLE) return 0.0;
   if(CopyBuffer(handle, 0, shift, 1, b) != 1) return 0.0;
   return b[0];
}

//--- active parameter set (Trend DCA DC_* vs UT Bot DCA UB_*) --------
int    QN_DcaMaxLayers()   { return g_dcUtBot ? UB_MAX_LAYERS : DC_MAX_LAYERS; }
double QN_DcaStepAtr()     { return g_dcUtBot ? UB_STEP_ATR : DC_STEP_ATR; }
double QN_DcaLotMult()     { return g_dcUtBot ? UB_LOT_MULT : DC_LOT_MULT; }
double QN_DcaTpAtr()       { return g_dcUtBot ? UB_TP_ATR : DC_TP_ATR; }
double QN_DcaSlAtr()       { return g_dcUtBot ? UB_SL_ATR : DC_SL_ATR; }
double QN_DcaEqStopPct()   { return g_dcUtBot ? UB_EQ_STOP_PCT : DC_EQ_STOP_PCT; }
double QN_DcaMaxHoldH()    { return g_dcUtBot ? UB_MAX_HOLD_H : DC_MAX_HOLD_H; }
double QN_DcaMinAtrPts()   { return g_dcUtBot ? UB_MIN_ATR_POINTS : DC_MIN_ATR_POINTS; }
double QN_DcaAtrRatioMin() { return g_dcUtBot ? UB_ATR_RATIO_MIN : DC_ATR_RATIO_MIN; }
double QN_DcaAtrRatioMax() { return g_dcUtBot ? UB_ATR_RATIO_MAX : DC_ATR_RATIO_MAX; }
double QN_DcaStrengthMin() { return g_dcUtBot ? UB_STRENGTH_MIN : DC_STRENGTH_MIN; }
int    QN_DcaSessStart()   { return g_dcUtBot ? UB_SESS_START_UTC : DC_SESS_START_UTC; }
int    QN_DcaSessEnd()     { return g_dcUtBot ? UB_SESS_END_UTC : DC_SESS_END_UTC; }
int    QN_DcaSpreadMax()   { return g_dcUtBot ? UB_SPREAD_MAX : DC_SPREAD_MAX; }
int    QN_DcaFriBlockHour(){ return g_dcUtBot ? UB_FRI_BLOCK_HOUR : DC_FRI_BLOCK_HOUR; }
int    QN_DcaFriCloseHour(){ return g_dcUtBot ? UB_FRI_CLOSE_HOUR : DC_FRI_CLOSE_HOUR; }
double QN_DcaMarginMin()   { return g_dcUtBot ? UB_MARGIN_LEVEL_MIN : DC_MARGIN_LEVEL_MIN; }

// auto higher-timeframe mapping for UT Bot DCA (current chart timeframe drives it)
ENUM_TIMEFRAMES QN_UbNextBiggerTf(ENUM_TIMEFRAMES tf)
{
   int s = PeriodSeconds(tf);
   if(s <= PeriodSeconds(PERIOD_M1)) return PERIOD_M15;
   if(s <= PeriodSeconds(PERIOD_M5)) return PERIOD_M30;
   if(s <= PeriodSeconds(PERIOD_M15)) return PERIOD_H1;
   if(s <= PeriodSeconds(PERIOD_M30)) return PERIOD_H4;
   if(s <= PeriodSeconds(PERIOD_H1)) return PERIOD_H4;
   if(s <= PeriodSeconds(PERIOD_H4)) return PERIOD_D1;
   if(s <= PeriodSeconds(PERIOD_D1)) return PERIOD_W1;
   return PERIOD_MN1;
}

void QN_DcaReleaseHandles()
{
   if(hDcEma20 != INVALID_HANDLE) { IndicatorRelease(hDcEma20); hDcEma20 = INVALID_HANDLE; }
   if(hDcEma50 != INVALID_HANDLE) { IndicatorRelease(hDcEma50); hDcEma50 = INVALID_HANDLE; }
   if(hDcEma200 != INVALID_HANDLE) { IndicatorRelease(hDcEma200); hDcEma200 = INVALID_HANDLE; }
   if(hDcAtr != INVALID_HANDLE) { IndicatorRelease(hDcAtr); hDcAtr = INVALID_HANDLE; }
   if(hDcAtrSlow != INVALID_HANDLE) { IndicatorRelease(hDcAtrSlow); hDcAtrSlow = INVALID_HANDLE; }
   if(hDcH1Ema20 != INVALID_HANDLE) { IndicatorRelease(hDcH1Ema20); hDcH1Ema20 = INVALID_HANDLE; }
   if(hDcH1Ema50 != INVALID_HANDLE) { IndicatorRelease(hDcH1Ema50); hDcH1Ema50 = INVALID_HANDLE; }
   if(hDcH1Ema200 != INVALID_HANDLE) { IndicatorRelease(hDcH1Ema200); hDcH1Ema200 = INVALID_HANDLE; }
   if(hDcH1Atr != INVALID_HANDLE) { IndicatorRelease(hDcH1Atr); hDcH1Atr = INVALID_HANDLE; }
   if(hDcH4Ema50 != INVALID_HANDLE) { IndicatorRelease(hDcH4Ema50); hDcH4Ema50 = INVALID_HANDLE; }
   if(hDcH4Ema200 != INVALID_HANDLE) { IndicatorRelease(hDcH4Ema200); hDcH4Ema200 = INVALID_HANDLE; }
   if(hDcStoch != INVALID_HANDLE) { IndicatorRelease(hDcStoch); hDcStoch = INVALID_HANDLE; }
   if(hDcRsi != INVALID_HANDLE) { IndicatorRelease(hDcRsi); hDcRsi = INVALID_HANDLE; }
}

void QN_DcaClearPend()
{
   g_dcPendDir = 0; g_dcPendBar = 0; g_dcPendLastTry = 0; g_dcPendTries = 0;
}

bool QN_DcaInit(bool utbot = false)
{
   QN_DcaReleaseHandles();
   g_dcUtBot = utbot;
   g_dcSigTf = g_dcUtBot ? (ENUM_TIMEFRAMES)_Period : PERIOD_M15;
   if(g_dcUtBot)
   {
      g_dcBiasTf = QN_UbNextBiggerTf(g_dcSigTf);
      g_dcBiasTf2 = QN_UbNextBiggerTf(g_dcBiasTf);
   }
   else
   {
      g_dcBiasTf = PERIOD_H1;
      g_dcBiasTf2 = PERIOD_H4;
   }
   ENUM_TIMEFRAMES atrTf = g_dcSigTf;
   if(g_dcUtBot && UB_ATR_SOURCE == 1) atrTf = g_dcBiasTf;
   hDcEma20    = iMA(_Symbol, g_dcSigTf, 20, 0, MODE_EMA, PRICE_CLOSE);
   hDcEma50    = iMA(_Symbol, g_dcSigTf, 50, 0, MODE_EMA, PRICE_CLOSE);
   hDcEma200   = iMA(_Symbol, g_dcSigTf, 200, 0, MODE_EMA, PRICE_CLOSE);
   hDcAtr      = iATR(_Symbol, atrTf, 14);
   hDcAtrSlow  = iATR(_Symbol, atrTf, 50);
   hDcH1Ema20  = iMA(_Symbol, g_dcBiasTf, 20, 0, MODE_EMA, PRICE_CLOSE);
   hDcH1Ema50  = iMA(_Symbol, g_dcBiasTf, 50, 0, MODE_EMA, PRICE_CLOSE);
   hDcH1Ema200 = iMA(_Symbol, g_dcBiasTf, 200, 0, MODE_EMA, PRICE_CLOSE);
   hDcH1Atr    = iATR(_Symbol, g_dcBiasTf, 14);
   hDcH4Ema50  = iMA(_Symbol, g_dcBiasTf2, 50, 0, MODE_EMA, PRICE_CLOSE);
   hDcH4Ema200 = iMA(_Symbol, g_dcBiasTf2, 200, 0, MODE_EMA, PRICE_CLOSE);
   hDcStoch    = iStochastic(_Symbol, g_dcSigTf, 14, 3, 3, MODE_SMA, STO_LOWHIGH);
   hDcRsi      = iRSI(_Symbol, g_dcSigTf, 14, PRICE_CLOSE);
   if(hDcEma20 == INVALID_HANDLE || hDcEma50 == INVALID_HANDLE || hDcEma200 == INVALID_HANDLE ||
      hDcAtr == INVALID_HANDLE || hDcAtrSlow == INVALID_HANDLE ||
      hDcH1Ema20 == INVALID_HANDLE || hDcH1Ema50 == INVALID_HANDLE || hDcH1Ema200 == INVALID_HANDLE ||
      hDcH1Atr == INVALID_HANDLE || hDcH4Ema50 == INVALID_HANDLE || hDcH4Ema200 == INVALID_HANDLE ||
      hDcStoch == INVALID_HANDLE || hDcRsi == INVALID_HANDLE) return false;

   g_dcCtx.ready = false;
   g_dcLastBar = 0;
   g_dcCtxRetry = 0;
   g_dcHadBasket = false;
   g_dcExitLatch = false;
   g_dcExitReason = "";
   g_dcTpTarget = 0.0;
   g_dcSlTarget = 0.0;
   g_dcTargetsValid = false;
   g_dcLastSignalBar = 0;
   QN_DcaClearPend();
   g_dcAddLastTry = 0; g_dcAddCoolUntil = 0; g_dcAddTries = 0;
   g_dcBasketBalStart = 0.0; g_dcBasketMaxLayer = 0;
   if(g_dcUtBot)
      PrintFormat("QN UTBOT tf=%s biasTf=%s biasTf2=%s atrSource=%d", EnumToString(g_dcSigTf),
                  EnumToString(g_dcBiasTf), EnumToString(g_dcBiasTf2), UB_ATR_SOURCE);
   return true;
}

void QN_DcaDeinit()
{
   QN_DcaReleaseHandles();
}

//--- UT Bot trailing stop replay on closed bars of the signal TF ----
void QN_DcaComputeUtBot()
{
   g_dcCtx.ubBuy = false; g_dcCtx.ubSell = false; g_dcCtx.ubDir = 0; g_dcCtx.ubTs = 0.0;
   ArrayInitialize(g_dcUbHist, 0.0);
   g_dcUbHistN = 0;
   MqlRates u[];
   int n = CopyRates(_Symbol, g_dcSigTf, 1, UB_LOOKBACK, u);
   if(n < UB_ATR_PERIOD + 5) return;
   double atrv[];
   ArrayResize(atrv, n);
   ArrayInitialize(atrv, 0.0);
   double atr = 0.0;
   int cnt = 0;
   for(int i = 1; i < n; i++)
   {
      double tr = MathMax(u[i].high, u[i - 1].close) - MathMin(u[i].low, u[i - 1].close);
      if(cnt < UB_ATR_PERIOD)
      {
         atr += tr;
         cnt++;
         if(cnt == UB_ATR_PERIOD) atr /= (double)UB_ATR_PERIOD;
      }
      else atr = (atr * (UB_ATR_PERIOD - 1) + tr) / (double)UB_ATR_PERIOD;
      atrv[i] = atr;
   }
   double ts = u[0].close;
   for(int i = 1; i < n; i++)
   {
      double c = u[i].close;
      double c1 = u[i - 1].close;
      double loss = UB_KEY_VALUE * atrv[i];
      if(loss <= 0.0) loss = _Point;
      double tsPrev = ts;
      if(c > tsPrev && c1 > tsPrev) ts = MathMax(tsPrev, c - loss);
      else if(c < tsPrev && c1 < tsPrev) ts = MathMin(tsPrev, c + loss);
      else if(c > tsPrev) ts = c - loss;
      else ts = c + loss;
      int shift = n - i;
      if(shift >= 1 && shift <= 64)
      {
         g_dcUbHist[shift] = ts;
         if(shift > g_dcUbHistN) g_dcUbHistN = shift;
      }
      if(i == n - 1)
      {
         g_dcCtx.ubTs = ts;
         g_dcCtx.ubBuy = (c > ts && c1 <= tsPrev);
         g_dcCtx.ubSell = (c < ts && c1 >= tsPrev);
         g_dcCtx.ubDir = (c > ts) ? 1 : ((c < ts) ? -1 : 0);
      }
   }
}

//--- context: closed signal-TF bars + higher-TF bias (once per bar) --
void QN_DcaRefreshCtx()
{
   g_dcCtx.ready = false;
   MqlRates r[];
   int n = CopyRates(_Symbol, g_dcSigTf, 1, 64, r);
   if(n < 30) return;
   int cur = n - 1;
   int prv = n - 2;
   g_dcCtx.barTime   = r[cur].time;
   g_dcCtx.open      = r[cur].open;
   g_dcCtx.high      = r[cur].high;
   g_dcCtx.low       = r[cur].low;
   g_dcCtx.close     = r[cur].close;
   g_dcCtx.prevOpen  = r[prv].open;
   g_dcCtx.prevHigh  = r[prv].high;
   g_dcCtx.prevLow   = r[prv].low;
   g_dcCtx.prevClose = r[prv].close;

   g_dcCtx.atr      = QN_DcaBuf(hDcAtr, 1);
   g_dcCtx.atrSlow  = QN_DcaBuf(hDcAtrSlow, 1);
   g_dcCtx.ema20    = QN_DcaBuf(hDcEma20, 1);
   g_dcCtx.ema20Prev = QN_DcaBuf(hDcEma20, 2);
   g_dcCtx.ema50    = QN_DcaBuf(hDcEma50, 1);
   g_dcCtx.ema50Prev = QN_DcaBuf(hDcEma50, 2);
   g_dcCtx.ema200   = QN_DcaBuf(hDcEma200, 1);
   g_dcCtx.h1Ema20  = QN_DcaBuf(hDcH1Ema20, 1);
   g_dcCtx.h1Ema50  = QN_DcaBuf(hDcH1Ema50, 1);
   g_dcCtx.h1Ema50Prev = QN_DcaBuf(hDcH1Ema50, 4);
   g_dcCtx.h1Ema200 = QN_DcaBuf(hDcH1Ema200, 1);
   g_dcCtx.h1Atr    = QN_DcaBuf(hDcH1Atr, 1);
   g_dcCtx.h4Ema50  = QN_DcaBuf(hDcH4Ema50, 1);
   g_dcCtx.h4Ema200 = QN_DcaBuf(hDcH4Ema200, 1);
   g_dcCtx.h1Close  = iClose(_Symbol, g_dcBiasTf, 1);

   double kb[], db[];
   ArraySetAsSeries(kb, true);
   ArraySetAsSeries(db, true);
   g_dcCtx.stochK = 0.0; g_dcCtx.stochKPrev = 0.0;
   g_dcCtx.stochD = 0.0; g_dcCtx.stochDPrev = 0.0;
   if(CopyBuffer(hDcStoch, 0, 1, 3, kb) == 3)
   {
      g_dcCtx.stochK = kb[0];
      g_dcCtx.stochKPrev = kb[1];
   }
   if(CopyBuffer(hDcStoch, 1, 1, 3, db) == 3)
   {
      g_dcCtx.stochD = db[0];
      g_dcCtx.stochDPrev = db[1];
   }

   double rb[];
   ArraySetAsSeries(rb, true);
   g_dcCtx.rsi = 0.0; g_dcCtx.rsiPrev = 0.0; g_dcCtx.rsiMin = 0.0; g_dcCtx.rsiMax = 0.0;
   if(CopyBuffer(hDcRsi, 0, 1, 8, rb) == 8)
   {
      g_dcCtx.rsi = rb[0];
      g_dcCtx.rsiPrev = rb[1];
      g_dcCtx.rsiMin = rb[0];
      g_dcCtx.rsiMax = rb[0];
      for(int i = 1; i < 8; i++)
      {
         if(rb[i] < g_dcCtx.rsiMin) g_dcCtx.rsiMin = rb[i];
         if(rb[i] > g_dcCtx.rsiMax) g_dcCtx.rsiMax = rb[i];
      }
   }

   int nb = MathMin(DC_BREAKOUT_BARS, n - 2);
   g_dcCtx.hhN = 0.0; g_dcCtx.llN = 0.0;
   for(int i = 0; i < nb; i++)
   {
      int idx = n - 2 - i;
      if(i == 0) { g_dcCtx.hhN = r[idx].high; g_dcCtx.llN = r[idx].low; }
      else
      {
         if(r[idx].high > g_dcCtx.hhN) g_dcCtx.hhN = r[idx].high;
         if(r[idx].low < g_dcCtx.llN) g_dcCtx.llN = r[idx].low;
      }
   }

   g_dcCtx.ubBuy = false; g_dcCtx.ubSell = false; g_dcCtx.ubDir = 0; g_dcCtx.ubTs = 0.0;
   if(g_dcUtBot) QN_DcaComputeUtBot();

   g_dcCtx.bias = 0;
   if(g_dcUtBot)
   {
      if(UB_BIAS_MODE > 0)
      {
         int a = 0;
         if(g_dcCtx.h1Ema50 > 0.0 && g_dcCtx.h1Ema200 > 0.0)
            a = (g_dcCtx.h1Ema50 > g_dcCtx.h1Ema200) ? 1 : -1;
         if(UB_BIAS_MODE == 2 && a != 0 && g_dcCtx.h1Close > 0.0 && g_dcCtx.h1Ema50 > 0.0)
         {
            if(a > 0 && !(g_dcCtx.h1Close > g_dcCtx.h1Ema50)) a = 0;
            if(a < 0 && !(g_dcCtx.h1Close < g_dcCtx.h1Ema50)) a = 0;
         }
         if(UB_BIAS_MODE == 3)
         {
            int b = 0;
            if(g_dcCtx.h4Ema50 > 0.0 && g_dcCtx.h4Ema200 > 0.0)
               b = (g_dcCtx.h4Ema50 > g_dcCtx.h4Ema200) ? 1 : -1;
            if(b == 0 || b != a) a = 0;
         }
         g_dcCtx.bias = a;
      }
   }
   else if(DC_BIAS_MODE == 1)
   {
      if(g_dcCtx.h1Ema50 > 0.0 && g_dcCtx.h1Ema200 > 0.0)
         g_dcCtx.bias = (g_dcCtx.h1Ema50 > g_dcCtx.h1Ema200) ? 1 : -1;
   }
   else if(DC_BIAS_MODE == 2)
   {
      if(g_dcCtx.ema50 > 0.0 && g_dcCtx.ema200 > 0.0)
         g_dcCtx.bias = (g_dcCtx.ema50 > g_dcCtx.ema200) ? 1 : -1;
   }
   else if(DC_BIAS_MODE == 3)
   {
      int a = 0;
      if(g_dcCtx.h1Ema50 > 0.0 && g_dcCtx.h1Ema200 > 0.0)
         a = (g_dcCtx.h1Ema50 > g_dcCtx.h1Ema200) ? 1 : -1;
      int b = 0;
      if(g_dcCtx.ema50 > 0.0 && g_dcCtx.ema200 > 0.0)
         b = (g_dcCtx.ema50 > g_dcCtx.ema200) ? 1 : -1;
      if(a != 0 && a == b) g_dcCtx.bias = a;
   }
   else if(DC_BIAS_MODE == 4)
   {
      if(g_dcCtx.h1Ema20 > 0.0 && g_dcCtx.h1Ema50 > 0.0 && g_dcCtx.h1Close > 0.0)
      {
         if(g_dcCtx.h1Ema20 > g_dcCtx.h1Ema50 && g_dcCtx.h1Close > g_dcCtx.h1Ema50) g_dcCtx.bias = 1;
         else if(g_dcCtx.h1Ema20 < g_dcCtx.h1Ema50 && g_dcCtx.h1Close < g_dcCtx.h1Ema50) g_dcCtx.bias = -1;
      }
   }
   else if(DC_BIAS_MODE == 5)
   {
      if(g_dcCtx.h1Ema50 > 0.0 && g_dcCtx.h1Ema200 > 0.0 && g_dcCtx.h4Ema50 > 0.0 && g_dcCtx.h4Ema200 > 0.0)
      {
         int a = (g_dcCtx.h1Ema50 > g_dcCtx.h1Ema200) ? 1 : -1;
         int b = (g_dcCtx.h4Ema50 > g_dcCtx.h4Ema200) ? 1 : -1;
         if(a == b) g_dcCtx.bias = a;
      }
   }
   else if(DC_BIAS_MODE == 6)
   {
      if(g_dcCtx.h1Ema50 > 0.0 && g_dcCtx.h1Ema200 > 0.0 && g_dcCtx.h1Ema50Prev > 0.0 &&
         g_dcCtx.h1Close > 0.0 && g_dcCtx.h1Ema50 > g_dcCtx.h1Ema200 &&
         g_dcCtx.h1Close > g_dcCtx.h1Ema50 && g_dcCtx.h1Ema50 > g_dcCtx.h1Ema50Prev) g_dcCtx.bias = 1;
      else if(g_dcCtx.h1Ema50 > 0.0 && g_dcCtx.h1Ema200 > 0.0 && g_dcCtx.h1Ema50Prev > 0.0 &&
         g_dcCtx.h1Close > 0.0 && g_dcCtx.h1Ema50 < g_dcCtx.h1Ema200 &&
         g_dcCtx.h1Close < g_dcCtx.h1Ema50 && g_dcCtx.h1Ema50 < g_dcCtx.h1Ema50Prev) g_dcCtx.bias = -1;
   }
   g_dcCtx.ready = (g_dcCtx.atr > 0.0 && g_dcCtx.ema20 > 0.0 && g_dcCtx.close > 0.0);
}

//--- signal on the last closed M15 bar ------------------------------
int QN_DcaSignal()
{
   if(!g_dcCtx.ready) return 0;
   if(g_dcUtBot)
   {
      int raw = 0;
      if(UB_SIGNAL_MODE == 1) raw = g_dcCtx.ubBuy ? 1 : (g_dcCtx.ubSell ? -1 : 0);
      else raw = g_dcCtx.ubDir;
      if(raw == 0) return 0;
      if(UB_BIAS_MODE > 0 && raw != g_dcCtx.bias) return 0;
      return raw;
   }
   int bias = g_dcCtx.bias;
   if(bias == 0) return 0;

   if(DC_SIGNAL_MODE == 1 || DC_SIGNAL_MODE == 2)
   {
      if(bias > 0)
      {
         bool touch = (g_dcCtx.prevLow <= g_dcCtx.ema20Prev);
         bool reclaim = (g_dcCtx.close > g_dcCtx.open && g_dcCtx.close > g_dcCtx.ema20);
         bool notExt = (g_dcCtx.close - g_dcCtx.ema20) <= DC_MAX_EXT_ATR * g_dcCtx.atr;
         bool confirm = (DC_SIGNAL_MODE == 1) ? (g_dcCtx.close > g_dcCtx.prevHigh) : true;
         if(touch && reclaim && notExt && confirm) return 1;
      }
      else
      {
         bool touch = (g_dcCtx.prevHigh >= g_dcCtx.ema20Prev);
         bool reclaim = (g_dcCtx.close < g_dcCtx.open && g_dcCtx.close < g_dcCtx.ema20);
         bool notExt = (g_dcCtx.ema20 - g_dcCtx.close) <= DC_MAX_EXT_ATR * g_dcCtx.atr;
         bool confirm = (DC_SIGNAL_MODE == 1) ? (g_dcCtx.close < g_dcCtx.prevLow) : true;
         if(touch && reclaim && notExt && confirm) return -1;
      }
   }
   else if(DC_SIGNAL_MODE == 3)
   {
      if(bias > 0 && g_dcCtx.stochK > g_dcCtx.stochD &&
         g_dcCtx.stochKPrev <= g_dcCtx.stochDPrev && g_dcCtx.stochKPrev <= DC_STOCH_OS) return 1;
      if(bias < 0 && g_dcCtx.stochK < g_dcCtx.stochD &&
         g_dcCtx.stochKPrev >= g_dcCtx.stochDPrev && g_dcCtx.stochKPrev >= 100.0 - DC_STOCH_OS) return -1;
   }
   else if(DC_SIGNAL_MODE == 4)
   {
      if(bias > 0 && g_dcCtx.rsi > 0.0 && g_dcCtx.rsiPrev < DC_RSI_RECLAIM &&
         g_dcCtx.rsi >= DC_RSI_RECLAIM && g_dcCtx.rsiMin <= DC_RSI_PULL) return 1;
      if(bias < 0 && g_dcCtx.rsi > 0.0 && g_dcCtx.rsiPrev > DC_RSI_RECLAIM &&
         g_dcCtx.rsi <= DC_RSI_RECLAIM && g_dcCtx.rsiMax >= 100.0 - DC_RSI_PULL) return -1;
   }
   else if(DC_SIGNAL_MODE == 5)
   {
      if(bias > 0 && g_dcCtx.hhN > 0.0 && g_dcCtx.close > g_dcCtx.hhN) return 1;
      if(bias < 0 && g_dcCtx.llN > 0.0 && g_dcCtx.close < g_dcCtx.llN) return -1;
   }
   else if(DC_SIGNAL_MODE == 6)
   {
      if(bias > 0 && g_dcCtx.prevClose < g_dcCtx.prevOpen && g_dcCtx.close > g_dcCtx.open &&
         g_dcCtx.close > g_dcCtx.prevHigh) return 1;
      if(bias < 0 && g_dcCtx.prevClose > g_dcCtx.prevOpen && g_dcCtx.close < g_dcCtx.open &&
         g_dcCtx.close < g_dcCtx.prevLow) return -1;
   }
   else if(DC_SIGNAL_MODE == 7)
   {
      if(bias > 0 && g_dcCtx.ema50 > 0.0 && g_dcCtx.ema50Prev > 0.0)
      {
         bool touch = (g_dcCtx.prevLow <= g_dcCtx.ema50Prev);
         bool reclaim = (g_dcCtx.close > g_dcCtx.open && g_dcCtx.close > g_dcCtx.ema50);
         bool notExt = (g_dcCtx.close - g_dcCtx.ema50) <= DC_MAX_EXT_ATR * g_dcCtx.atr;
         if(touch && reclaim && notExt && g_dcCtx.close > g_dcCtx.prevHigh) return 1;
      }
      if(bias < 0 && g_dcCtx.ema50 > 0.0 && g_dcCtx.ema50Prev > 0.0)
      {
         bool touch = (g_dcCtx.prevHigh >= g_dcCtx.ema50Prev);
         bool reclaim = (g_dcCtx.close < g_dcCtx.open && g_dcCtx.close < g_dcCtx.ema50);
         bool notExt = (g_dcCtx.ema50 - g_dcCtx.close) <= DC_MAX_EXT_ATR * g_dcCtx.atr;
         if(touch && reclaim && notExt && g_dcCtx.close < g_dcCtx.prevLow) return -1;
      }
   }
   return 0;
}

bool QN_DcaVolOk()
{
   if(!g_dcCtx.ready) return false;
   if(g_dcCtx.atr <= QN_DcaMinAtrPts() * _Point) return false;
   if(g_dcCtx.atrSlow > 0.0)
   {
      double ratio = g_dcCtx.atr / g_dcCtx.atrSlow;
      if(QN_DcaAtrRatioMin() > 0.0 && ratio < QN_DcaAtrRatioMin()) return false;
      if(QN_DcaAtrRatioMax() > 0.0 && ratio > QN_DcaAtrRatioMax()) return false;
   }
   if(QN_DcaStrengthMin() > 0.0)
   {
      if(g_dcCtx.h1Atr <= 0.0 || g_dcCtx.h1Ema50 <= 0.0 || g_dcCtx.h1Close <= 0.0) return false;
      if(MathAbs(g_dcCtx.h1Close - g_dcCtx.h1Ema50) / g_dcCtx.h1Atr < QN_DcaStrengthMin()) return false;
   }
   return true;
}

bool QN_DcaEntryAllowedNow(datetime now)
{
   if(!g_blAllowEntries) return false;
   if(BL_NewsBlocked(now)) return false;
   if(!BL_TradeSessionOpen(now) || BL_InMarketClosedCooldown(now)) return false;
   if(!BL_SpreadOk()) return false;
   if(SymbolInfoInteger(_Symbol, SYMBOL_SPREAD) > QN_DcaSpreadMax()) return false;
   MqlDateTime dt;
   TimeToStruct(now, dt);
   if(dt.day_of_week == 0 || dt.day_of_week == 6) return false;
   if(dt.day_of_week == 5 && dt.hour >= QN_DcaFriBlockHour()) return false;
   if(QN_DcaSessEnd() > QN_DcaSessStart())
   {
      int uh = QN_HourOfDay(QN_ServerToUtc(now));
      if(uh < QN_DcaSessStart() || uh >= QN_DcaSessEnd()) return false;
   }
   return true;
}

bool QN_DcaFriClose(datetime now)
{
   MqlDateTime dt;
   TimeToStruct(now, dt);
   return (dt.day_of_week == 5 && dt.hour >= QN_DcaFriCloseHour());
}

bool QN_DcaMarginLevelOk()
{
   if(QN_DcaMarginMin() <= 0.0) return true;
   double ml = AccountInfoDouble(ACCOUNT_MARGIN_LEVEL);
   if(ml <= 0.0) return true;
   return (ml >= QN_DcaMarginMin());
}

//--- basket TP/SL prices --------------------------------------------
double QN_DcaTpPrice(int dir, double avg, double atr)
{
   return NormalizeDouble(avg + (double)dir * QN_DcaTpAtr() * atr, g_blDigits);
}

double QN_DcaSlPrice(int dir, double worst, double atr)
{
   return NormalizeDouble(worst - (double)dir * QN_DcaSlAtr() * atr, g_blDigits);
}

//--- lot sizing: base layer sized so full basket at max layers hitting
//    the basket SL loses ~InpRiskPercent of equity (risk mode) --------
double QN_DcaBaseLot(double atr, int dir, double price)
{
   if(g_blFixedMode) return BL_NormLot(g_blFixedLot);
   double ts = 0.0, tv = 0.0;
   if(atr <= 0.0 || !BL_GetTickParams(ts, tv)) return 0.0;
   int maxL = QN_DcaMaxLayers();
   double stepA = QN_DcaStepAtr();
   double slA = QN_DcaSlAtr();
   double mult = QN_DcaLotMult();
   double sumFactor = 0.0;
   double mu = 1.0;
   for(int j = 0; j < maxL; j++)
   {
      sumFactor += mu * ((double)(maxL - 1 - j) * stepA + slA);
      mu *= mult;
   }
   if(sumFactor <= 0.0) return 0.0;
   double lossPerLot = (atr / ts) * tv * sumFactor;
   if(lossPerLot <= 0.0) return 0.0;
   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   double eq  = AccountInfoDouble(ACCOUNT_EQUITY);
   double base = MathMin(bal, eq);
   if(base <= 0.0) base = eq;
   double riskMoney = base * g_blRiskPct / 100.0;
   double lot = riskMoney / lossPerLot;
   lot = MathFloor(lot / g_blLotStep + 1e-9) * g_blLotStep;
   lot = NormalizeDouble(lot, g_blLotDigits);
   if(lot < g_blLotMin) lot = g_blLotMin;
   if(lot > g_blLotMax) lot = g_blLotMax;
   return BL_MarginCapLot(dir > 0, price, lot);
}

double QN_DcaLayerLot(int idx, double baseLot)
{
   if(baseLot <= 0.0) return 0.0;
   double lot = baseLot * MathPow(QN_DcaLotMult(), (double)idx);
   if(g_blLotStep > 0.0)
   {
      lot = MathRound(lot / g_blLotStep) * g_blLotStep;
      lot = NormalizeDouble(lot, g_blLotDigits);
   }
   if(lot < g_blLotMin) lot = g_blLotMin;
   if(lot > g_blLotMax) lot = g_blLotMax;
   return lot;
}

//--- basket scan (restart-safe: rebuilt from open positions) --------
void QN_DcaScan(SDcaBasket &b)
{
   b.count = 0; b.dir = 0; b.lots = 0.0; b.avg = 0.0; b.worst = 0.0;
   b.lastEntry = 0.0; b.firstLot = 0.0; b.floatPnl = 0.0;
   b.openTime = 0; b.firstTk = 0; b.lastTk = 0;
   long magic = g_blMagic + DC_MAGIC_OFF;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != magic) continue;
      bool isBuy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      int dir = isBuy ? 1 : -1;
      double vol = PositionGetDouble(POSITION_VOLUME);
      double price = PositionGetDouble(POSITION_PRICE_OPEN);
      datetime ot = (datetime)PositionGetInteger(POSITION_TIME);
      double pnl = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      if(b.count == 0)
      {
         b.dir = dir;
         b.worst = price;
      }
      else
      {
         if(dir != b.dir) continue;
         b.worst = isBuy ? MathMin(b.worst, price) : MathMax(b.worst, price);
      }
      b.count++;
      b.lots += vol;
      b.avg += vol * price;
      b.floatPnl += pnl;
      if(ot > 0 && (b.openTime == 0 || ot < b.openTime)) b.openTime = ot;
      if(b.firstTk == 0 || tk < b.firstTk) { b.firstTk = tk; b.firstLot = vol; }
      if(tk > b.lastTk) { b.lastTk = tk; b.lastEntry = price; }
   }
   if(b.lots > 0.0) b.avg /= b.lots;
   else b.avg = 0.0;
}

void QN_DcaCloseAll(string reason)
{
   long magic = g_blMagic + DC_MAGIC_OFF;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != magic) continue;
      BL_ClosePosition(tk, "QN|dca-" + reason, true, true);
   }
}

void QN_DcaSyncTargets()
{
   if(g_dcTpTarget <= 0.0 || g_dcSlTarget <= 0.0) return;
   long magic = g_blMagic + DC_MAGIC_OFF;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != magic) continue;
      double curSL = PositionGetDouble(POSITION_SL);
      double curTP = PositionGetDouble(POSITION_TP);
      if(MathAbs(curSL - g_dcSlTarget) <= 0.5 * _Point &&
         MathAbs(curTP - g_dcTpTarget) <= 0.5 * _Point) continue;
      BL_ModifySLTP(tk, g_dcSlTarget, g_dcTpTarget, true);
   }
}

void QN_DcaResyncTargets()
{
   SDcaBasket nb;
   QN_DcaScan(nb);
   if(nb.count <= 0) return;
   if(!g_dcCtx.ready || g_dcCtx.atr <= 0.0) return;
   g_dcTpTarget = QN_DcaTpPrice(nb.dir, nb.avg, g_dcCtx.atr);
   g_dcSlTarget = QN_DcaSlPrice(nb.dir, nb.worst, g_dcCtx.atr);
   g_dcTargetsValid = true;
   QN_DcaSyncTargets();
}

//--- send first layer (same-bar transient retry) --------------------
void QN_DcaSendEntry(datetime now, int dir, datetime barTime)
{
   if(!g_blAllowEntries || !QN_DcaEntryAllowedNow(now) || !g_dcCtx.ready || !QN_DcaVolOk())
   {
      QN_DcaClearPend();
      return;
   }
   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk)) return;
   double atr = g_dcCtx.atr;
   double entry = (dir > 0) ? tk.ask : tk.bid;
   if(entry <= 0.0) return;
   double tp = QN_DcaTpPrice(dir, entry, atr);
   double sl = QN_DcaSlPrice(dir, entry, atr);
   if(!BL_ProtectionOk(dir > 0, entry, sl, tp, BL_MinStopDistance()))
   {
      QN_DcaClearPend();
      return;
   }
   double lot = QN_DcaBaseLot(atr, dir, entry);
   if(lot <= 0.0 || !BL_MoneyOk(dir > 0, lot, entry))
   {
      QN_DcaClearPend();
      return;
   }
   g_dcPendLastTry = now;
   double balBefore = AccountInfoDouble(ACCOUNT_BALANCE);
   ulong posOut = 0;
   if(!BL_SendMarket(dir > 0, lot, sl, tp, g_blMagic + DC_MAGIC_OFF, "QN|DCA", posOut))
   {
      if(BL_IsTransientRetcode(g_blLastRetcode) && g_dcPendTries + 1 < 6)
      {
         g_dcPendDir = dir;
         g_dcPendBar = barTime;
         g_dcPendTries++;
         return;
      }
      QN_DcaClearPend();
      return;
   }
   QN_DcaClearPend();
   g_dcLastSignalBar = barTime;
   g_dcExitLatch = false;
   g_dcExitReason = "";
   g_dcTargetsValid = false;
   g_dcBasketBalStart = balBefore;
   g_dcBasketMaxLayer = 1;
   PrintFormat("QN DCA entry dir=%d lots=%.2f atr=%.2f price=%.2f tp=%.2f sl=%.2f bias=%d",
               dir, lot, atr, entry, tp, sl, g_dcCtx.bias);
   QN_DcaResyncTargets();
}

void QN_DcaTryEntry(datetime now, const MqlTick &tk)
{
   if(!g_blAllowEntries || !g_dcCtx.ready) return;
   int dir = QN_DcaSignal();
   if(dir == 0) return;
   g_dcLastSignalBar = g_dcCtx.barTime;
   if(!QN_DcaEntryAllowedNow(now) || !QN_DcaVolOk()) return;
   double atr = g_dcCtx.atr;
   double entry = (dir > 0) ? tk.ask : tk.bid;
   double tp = QN_DcaTpPrice(dir, entry, atr);
   double sl = QN_DcaSlPrice(dir, entry, atr);
   if(!BL_ProtectionOk(dir > 0, entry, sl, tp, BL_MinStopDistance())) return;
   double lot = QN_DcaBaseLot(atr, dir, entry);
   if(lot <= 0.0 || !BL_MoneyOk(dir > 0, lot, entry)) return;
   g_dcPendDir = dir;
   g_dcPendBar = g_dcCtx.barTime;
   g_dcPendTries = 0;
   QN_DcaSendEntry(now, dir, g_dcCtx.barTime);
}

//--- DCA add layer ---------------------------------------------------
void QN_DcaTryAdd(datetime now, const SDcaBasket &b, const MqlTick &tk)
{
   if(b.count >= QN_DcaMaxLayers()) return;
   if(!g_blAllowEntries || !g_dcCtx.ready) return;
   if(!QN_DcaEntryAllowedNow(now) || !QN_DcaVolOk()) return;
   if(g_dcCtx.bias != b.dir) return;
   // UT Bot DCA: rescue layers only while the UT signal regime still agrees with the
   // basket direction (trend + signal aligned; no blind counter-trend averaging).
   if(g_dcUtBot && g_dcCtx.ubDir != b.dir) return;
   double atr = g_dcCtx.atr;
   if(atr <= 0.0) return;
   double mkt = (b.dir > 0) ? tk.ask : tk.bid;
   if(mkt <= 0.0) return;
   double adverse = (b.dir > 0) ? (b.lastEntry - mkt) : (mkt - b.lastEntry);
   if(adverse < QN_DcaStepAtr() * atr)
   {
      g_dcAddTries = 0;
      return;
   }
   if(now < g_dcAddCoolUntil) return;
   if(g_dcAddLastTry != 0 && (long)(now - g_dcAddLastTry) < 1) return;
   if(!QN_DcaMarginLevelOk()) return;

   int idx = b.count;
   double lot = QN_DcaLayerLot(idx, b.firstLot);
   if(lot <= 0.0) return;
   double newVol = b.lots + lot;
   if(newVol <= 0.0) return;
   double newAvg = (b.avg * b.lots + mkt * lot) / newVol;
   double newWorst = (b.dir > 0) ? MathMin(b.worst, mkt) : MathMax(b.worst, mkt);
   double newTp = QN_DcaTpPrice(b.dir, newAvg, atr);
   double newSl = QN_DcaSlPrice(b.dir, newWorst, atr);
   if(!BL_ProtectionOk(b.dir > 0, mkt, newSl, newTp, BL_MinStopDistance())) return;
   if(!BL_MoneyOk(b.dir > 0, lot, mkt)) return;

   g_dcAddLastTry = now;
   ulong posOut = 0;
   if(BL_SendMarket(b.dir > 0, lot, newSl, newTp, g_blMagic + DC_MAGIC_OFF, "QN|DCA", posOut, true))
   {
      g_dcAddTries = 0;
      g_dcAddCoolUntil = 0;
      if(idx + 1 > g_dcBasketMaxLayer) g_dcBasketMaxLayer = idx + 1;
      PrintFormat("QN DCA add layer=%d dir=%d lots=%.2f atr=%.2f price=%.2f newAvg=%.2f tp=%.2f sl=%.2f",
                  idx + 1, b.dir, lot, atr, mkt, newAvg, newTp, newSl);
      QN_DcaResyncTargets();
      return;
   }
   if(BL_IsTransientRetcode(g_blLastRetcode) && g_dcAddTries < 4)
   {
      g_dcAddTries++;
      return;
   }
   g_dcAddTries = 0;
   g_dcAddCoolUntil = now + 30;
}

//--- main tick -------------------------------------------------------
void QN_DcaTick(datetime now)
{
   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk)) return;
   if(tk.bid <= 0.0 || tk.ask <= 0.0) return;

   datetime bar0 = iTime(_Symbol, g_dcSigTf, 0);
   if(bar0 <= 0) return;
   bool first = (g_dcLastBar == 0);
   bool newBar = (bar0 != g_dcLastBar);
   if(newBar)
   {
      g_dcLastBar = bar0;
      QN_DcaRefreshCtx();
      g_dcAddTries = 0;
      if(first && g_dcCtx.ready) g_dcLastSignalBar = g_dcCtx.barTime;
   }
   else if(!g_dcCtx.ready && (long)(now - g_dcCtxRetry) >= 1)
   {
      g_dcCtxRetry = now;
      QN_DcaRefreshCtx();
   }

   SDcaBasket b;
   QN_DcaScan(b);

   if(b.count == 0)
   {
      if(g_dcHadBasket)
      {
         double net = (g_dcBasketBalStart > 0.0) ? (AccountInfoDouble(ACCOUNT_BALANCE) - g_dcBasketBalStart) : 0.0;
         string why = (g_dcExitReason != "") ? g_dcExitReason : "broker";
         PrintFormat("QN DCA basket flat at %s reason=%s maxLayers=%d net=%.2f",
                     TimeToString(now, TIME_DATE | TIME_MINUTES | TIME_SECONDS), why, g_dcBasketMaxLayer, net);
         g_dcHadBasket = false;
         g_dcBasketBalStart = 0.0;
         g_dcBasketMaxLayer = 0;
      }
      g_dcExitLatch = false;
      g_dcExitReason = "";
      g_dcTargetsValid = false;
      g_dcTpTarget = 0.0;
      g_dcSlTarget = 0.0;

      if(g_dcPendDir != 0)
      {
         if(g_dcCtx.ready && g_dcCtx.barTime == g_dcPendBar)
         {
            if((long)(now - g_dcPendLastTry) >= 1)
               QN_DcaSendEntry(now, g_dcPendDir, g_dcPendBar);
         }
         else QN_DcaClearPend();
      }
      if(newBar && g_dcPendDir == 0 && g_dcCtx.ready && g_dcCtx.barTime != g_dcLastSignalBar)
         QN_DcaTryEntry(now, tk);
      return;
   }

   if(!g_dcHadBasket && g_dcBasketBalStart <= 0.0)
   {
      g_dcBasketBalStart = AccountInfoDouble(ACCOUNT_BALANCE);
      if(b.count > g_dcBasketMaxLayer) g_dcBasketMaxLayer = b.count;
   }
   g_dcHadBasket = true;
   if(g_dcPendDir != 0) QN_DcaClearPend();

   if(!g_dcTargetsValid || g_dcTpTarget <= 0.0 || g_dcSlTarget <= 0.0)
   {
      if(g_dcCtx.ready && g_dcCtx.atr > 0.0)
      {
         g_dcTpTarget = QN_DcaTpPrice(b.dir, b.avg, g_dcCtx.atr);
         g_dcSlTarget = QN_DcaSlPrice(b.dir, b.worst, g_dcCtx.atr);
         g_dcTargetsValid = true;
      }
   }

   if(!g_dcExitLatch)
   {
      string reason = "";
      if(g_dcTargetsValid)
      {
         double mktClose = (b.dir > 0) ? tk.bid : tk.ask;
         if(b.dir > 0 ? (mktClose >= g_dcTpTarget) : (mktClose <= g_dcTpTarget)) reason = "tp";
         else if(b.dir > 0 ? (mktClose <= g_dcSlTarget) : (mktClose >= g_dcSlTarget)) reason = "sl";
      }
      if(reason == "" && QN_DcaEqStopPct() > 0.0)
      {
         double bal = AccountInfoDouble(ACCOUNT_BALANCE);
         if(bal > 0.0 && b.floatPnl <= -bal * QN_DcaEqStopPct() / 100.0) reason = "eqstop";
      }
      if(reason == "" && QN_DcaMaxHoldH() > 0.0 && b.openTime > 0 &&
         (long)(now - b.openTime) >= (long)(QN_DcaMaxHoldH() * 3600.0)) reason = "time";
      if(reason == "" && QN_DcaFriClose(now)) reason = "weekend";
      if(reason == "" && newBar && g_dcCtx.ready && g_dcCtx.bias != b.dir) reason = "trendflip";
      if(reason != "")
      {
         g_dcExitLatch = true;
         g_dcExitReason = reason;
         PrintFormat("QN DCA exit trigger reason=%s dir=%d layers=%d lots=%.2f avg=%.2f pnl=%.2f",
                     reason, b.dir, b.count, b.lots, b.avg, b.floatPnl);
      }
   }
   if(g_dcExitLatch)
   {
      QN_DcaCloseAll(g_dcExitReason);
      return;
   }

   if(g_dcTargetsValid) QN_DcaSyncTargets();
   QN_DcaTryAdd(now, b, tk);
}

#endif
