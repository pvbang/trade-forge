//+------------------------------------------------------------------+
//| StratUtil.mqh — shared helpers for indicator-derived strategies  |
//| (DeMark TD, Market Maker sweep, Pivot & Key Levels)              |
//+------------------------------------------------------------------+
#ifndef QN_STRATUTIL_MQH
#define QN_STRATUTIL_MQH

#include "Exec.mqh"

//--- US DST (2nd Sunday March 02:00 -> 1st Sunday November 02:00).
//    Vantage XAUUSD+ server clock is UTC+2 in winter and UTC+3 in summer.
bool QN_SuIsUSDST(const MqlDateTime &dt)
{
   if(dt.mon > 3 && dt.mon < 11) return true;
   if(dt.mon < 3 || dt.mon > 11) return false;
   int y = dt.year, m = dt.mon;
   MqlDateTime first;
   first.year = y; first.mon = m; first.day = 1; first.hour = 0; first.min = 0; first.sec = 0;
   first.day_of_week = 0;
   datetime f = StructToTime(first);
   TimeToStruct(f, first);
   int sun1 = 1 + ((7 - first.day_of_week) % 7);
   int sun = (m == 3) ? (sun1 + 7) : sun1;
   if(dt.day == sun) return (m == 3) ? (dt.hour >= 2) : (dt.hour < 2);
   return (m == 3) ? (dt.day > sun) : (dt.day < sun);
}

int QN_SuServerOffsetMin(datetime serverTime)
{
   MqlDateTime dt;
   TimeToStruct(serverTime, dt);
   return QN_SuIsUSDST(dt) ? 180 : 120;
}

//--- server time -> broker-clock UTC (session clock used by the EAFree guides)
datetime QN_SuToUtc(datetime serverTime)
{
   return (datetime)((long)serverTime - (long)QN_SuServerOffsetMin(serverTime) * 60);
}

int QN_SuUtcHour(datetime serverTime)
{
   MqlDateTime dt;
   TimeToStruct(QN_SuToUtc(serverTime), dt);
   return dt.hour;
}

//--- v1.11 shared feature math (parity with research simlib: SMA-ATR, standard EMA, Wilder RSI)
double QN_SuAtrSma(ENUM_TIMEFRAMES tf, int shift, int period = 14)
{
   MqlRates r[];
   ArraySetAsSeries(r, true);
   int n = CopyRates(_Symbol, tf, shift, period + 1, r);
   if(n < period + 1) return 0.0;
   double sum = 0.0;
   for(int k = 0; k < period; k++)
   {
      double tr = MathMax(r[k].high - r[k].low,
                  MathMax(MathAbs(r[k].high - r[k + 1].close), MathAbs(r[k].low - r[k + 1].close)));
      sum += tr;
   }
   return sum / period;
}

//--- atr(shift) / mean(atr(shift+1..shift+avgLen)) using SMA-ATR
double QN_SuAtrRatio(ENUM_TIMEFRAMES tf, int shift = 1, int period = 14, int avgLen = 50)
{
   MqlRates r[];
   ArraySetAsSeries(r, true);
   int need = period + avgLen;
   int n = CopyRates(_Symbol, tf, shift, need + 1, r);
   if(n < need + 1) return 0.0;
   double tr[];
   ArrayResize(tr, n - 1);
   for(int k = 0; k < n - 1; k++)
      tr[k] = MathMax(r[k].high - r[k].low,
              MathMax(MathAbs(r[k].high - r[k + 1].close), MathAbs(r[k].low - r[k + 1].close)));
   double atr0 = 0.0;
   for(int k = 0; k < period; k++) atr0 += tr[k];
   atr0 /= period;
   double prevSum = 0.0;
   for(int j = 1; j <= avgLen; j++)
   {
      double s = 0.0;
      for(int k = j; k < j + period; k++) s += tr[k];
      prevSum += s / period;
   }
   double prevMean = prevSum / avgLen;
   if(prevMean <= 0.0) return 0.0;
   return atr0 / prevMean;
}

//--- single indicator-buffer value at shift (0 if unavailable)
double QN_SuBuf1(int handle, int shift = 1)
{
   if(handle == INVALID_HANDLE) return 0.0;
   double b[1];
   if(CopyBuffer(handle, 0, shift, 1, b) != 1) return 0.0;
   return b[0];
}

double QN_SuClamp(double x, double lo, double hi)
{
   if(x < lo) return lo;
   if(x > hi) return hi;
   return x;
}

double QN_SuSig(double z)
{
   if(z > 20.0) z = 20.0;
   if(z < -20.0) z = -20.0;
   return 1.0 / (1.0 + MathExp(-z));
}

//--- v1.11 win-probability -> risk/lot multiplier: low tercile 0.5x, mid 1.0x, top 2.0x
#define QN_PROB_MULT_LO   0.5
#define QN_PROB_MULT_MID  1.0
#define QN_PROB_MULT_HI   2.0

double QN_SuProbMult(double p, double pLo, double pHi)
{
   if(pLo <= 0.0 || pHi <= pLo) return QN_PROB_MULT_MID;
   if(p <= pLo) return QN_PROB_MULT_LO;
   if(p >= pHi) return QN_PROB_MULT_HI;
   return QN_PROB_MULT_MID;
}

int QN_SuPosCount(long magic)
{
   int cnt = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != magic) continue;
      cnt++;
   }
   return cnt;
}

//--- v1.12 combo mode: shared exposure caps + per-strategy position limits (set from EA inputs)
bool     g_qnComboMode = false;
int      g_qnComboMaxTotal = 10;   // 0 = unlimited
int      g_qnComboMaxDir = 0;      // 0 = off (default: profit priority)
int      g_qnMaxPosDM = 5;
int      g_qnMaxPosMM = 5;
int      g_qnMaxPosPV = 8;
int      g_qnMaxPosIron = 3;
int      g_qnMaxPosMR = 6;
int      g_qnMaxPosORB = 3;

int QN_SuAllPosCount(int dir = 0)
{
   int cnt = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      long m = PositionGetInteger(POSITION_MAGIC);
      if(m < g_blMagic || m > g_blMagic + 80) continue;
      if(dir != 0)
      {
         bool isBuy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
         if((dir > 0) != isBuy) continue;
      }
      cnt++;
   }
   return cnt;
}

bool QN_SuComboAllows()
{
   if(!g_qnComboMode || g_qnComboMaxTotal <= 0) return true;
   return (QN_SuAllPosCount(0) < g_qnComboMaxTotal);
}

bool QN_SuComboDirAllows(int side)
{
   if(!g_qnComboMode || g_qnComboMaxDir <= 0) return true;
   return (QN_SuAllPosCount(side) < g_qnComboMaxDir);
}

//--- shared entry gate: up to maxPos concurrent positions, strategy guards + spread/session checks
bool QN_SuEntryAllowed(long magic, int spreadMax, datetime now, int maxPos = 1)
{
   if(!g_blAllowEntries) return false;
   if(!BL_TradeSessionOpen(now) || BL_InMarketClosedCooldown(now)) return false;
   if(!BL_SpreadOk()) return false;
   if(SymbolInfoInteger(_Symbol, SYMBOL_SPREAD) > spreadMax) return false;
   if(!QN_SuComboAllows()) return false;
   if(QN_SuPosCount(magic) >= maxPos) return false;
   return true;
}

//--- v1.11 probability-scaled lot sizing (fixed-lot mode falls back to base lot when scaled < min lot)
double QN_SuScaledLots(int side, double entry, double sl, double riskMult = 1.0)
{
   if(riskMult <= 0.0) riskMult = 1.0;
   if(g_blFixedMode)
   {
      double l = BL_LotForOrder(side, entry, sl, true, g_blFixedLot * riskMult, g_blRiskPct);
      if(l <= 0.0) l = BL_LotForOrder(side, entry, sl, true, g_blFixedLot, g_blRiskPct);
      return l;
   }
   return BL_LotForOrder(side, entry, sl, false, g_blFixedLot, g_blRiskPct * riskMult);
}

//--- market entry bracketed from the signal bar close / ATR:
//    SL = signalClose - side*slMult*atr ; TP = fill + side*tpR*|fill - SL|
bool QN_SuSendBracket(int side, double sigClose, double atrVal, double slMult, double tpR,
                      long magic, string comment, double &slOut, double &tpOut, double riskMult = 1.0)
{
   slOut = 0.0; tpOut = 0.0;
   if(side == 0 || atrVal <= 0.0 || sigClose <= 0.0) return false;
   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk)) return false;
   double entryPx = (side > 0) ? tk.ask : tk.bid;
   if(entryPx <= 0.0) return false;
   double sl = sigClose - (double)side * slMult * atrVal;
   if((side > 0 && sl >= entryPx) || (side < 0 && sl <= entryPx)) return false;
   double risk = MathAbs(entryPx - sl);
   if(risk <= 0.0) return false;
   double tp = entryPx + (double)side * tpR * risk;
   if(!QN_SuComboDirAllows(side)) return false;
   if(riskMult <= 0.0) riskMult = 1.0;
   double lots = QN_SuScaledLots(side, entryPx, sl, riskMult);
   if(lots <= 0.0) return false;
   if(!BL_MoneyOk(side > 0, lots, entryPx)) return false;
   ulong pos = 0;
   if(!BL_SendMarket(side > 0, lots, sl, tp, magic, comment, pos)) return false;
   slOut = NormalizeDouble(sl, g_blDigits);
   tpOut = NormalizeDouble(tp, g_blDigits);
   return true;
}

//--- previous completed week high/low (server calendar week, Mon-Sun) from D1 bars
bool QN_SuPrevWeekHL(datetime refServerTime, double &pwh, double &pwl)
{
   pwh = 0.0; pwl = 0.0;
   MqlDateTime dt;
   TimeToStruct(refServerTime, dt);
   int dow = dt.day_of_week;                 // 0=Sun, 1=Mon ... 6=Sat
   int daysSinceMon = (dow == 0) ? 6 : (dow - 1);
   datetime refDay = (datetime)((long)refServerTime / 86400 * 86400);
   datetime weekStart = (datetime)((long)refDay - (long)daysSinceMon * 86400);
   datetime prevStart = (datetime)((long)weekStart - 7 * 86400);
   bool any = false;
   double hi = 0.0, lo = 0.0;
   for(int k = 1; k <= 30; k++)
   {
      datetime t = iTime(_Symbol, PERIOD_D1, k);
      if(t <= 0) break;
      if(t >= weekStart) continue;
      if(t < prevStart) break;
      double h = iHigh(_Symbol, PERIOD_D1, k);
      double l = iLow(_Symbol, PERIOD_D1, k);
      if(h <= 0.0 || l <= 0.0) continue;
      if(!any) { hi = h; lo = l; any = true; }
      else { if(h > hi) hi = h; if(l < lo) lo = l; }
   }
   if(!any) return false;
   pwh = hi; pwl = lo;
   return true;
}

//--- EMA trend helper: sign of fast EMA vs slow EMA at last closed bar (shift 1)
int QN_SuEmaTrend(int hFast, int hSlow)
{
   if(hFast == INVALID_HANDLE || hSlow == INVALID_HANDLE) return 0;
   double a[1], b[1];
   if(CopyBuffer(hFast, 0, 1, 1, a) != 1) return 0;
   if(CopyBuffer(hSlow, 0, 1, 1, b) != 1) return 0;
   if(a[0] > b[0]) return 1;
   if(a[0] < b[0]) return -1;
   return 0;
}

//--- bracket entry from an explicit structural SL price; TP = tpR * |fill - SL|
bool QN_SuSendBracketSL(int side, double slPrice, double tpR, long magic, string comment,
                        double &slOut, double &tpOut, double riskMult = 1.0)
{
   slOut = 0.0; tpOut = 0.0;
   if(side == 0 || slPrice <= 0.0 || tpR <= 0.0) return false;
   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk)) return false;
   double entryPx = (side > 0) ? tk.ask : tk.bid;
   if(entryPx <= 0.0) return false;
   if((side > 0 && slPrice >= entryPx) || (side < 0 && slPrice <= entryPx)) return false;
   double risk = MathAbs(entryPx - slPrice);
   if(risk <= 0.0) return false;
   double tp = entryPx + (double)side * tpR * risk;
   if(!QN_SuComboDirAllows(side)) return false;
   if(riskMult <= 0.0) riskMult = 1.0;
   double lots = QN_SuScaledLots(side, entryPx, slPrice, riskMult);
   if(lots <= 0.0) return false;
   if(!BL_MoneyOk(side > 0, lots, entryPx)) return false;
   ulong pos = 0;
   if(!BL_SendMarket(side > 0, lots, slPrice, tp, magic, comment, pos)) return false;
   slOut = NormalizeDouble(slPrice, g_blDigits);
   tpOut = NormalizeDouble(tp, g_blDigits);
   return true;
}


//+------------------------------------------------------------------+
//| v1.09 shared trade management: M5-bar-close trailing stop and    |
//| breakeven (research-verified on XAUUSD+ M5 path 2019-2026).      |
//|  - processes positions of one magic once per NEW M5 bar, using   |
//|    the just-closed M5 bar high/low (same as the Python M5-path   |
//|    backtester); modifications happen at the M5 bar open.         |
//|  - risk unit = |entry - initial SL| recovered from the opening   |
//|    deal (DEAL_SL), so trailing/BE survive EA restarts.           |
//|  - atrVal = ATR14(signal TF, shift 1) sampled when the position  |
//|    is first seen (right after entry it is the signal-bar ATR).   |
//|  - BE: once favourable extreme reaches entry +/- beR*risk, move  |
//|    SL to entry. Trail: once fav reaches entry +/- startR*risk,   |
//|    SL = MFE -/+ trailMult*atrVal (chandelier).                   |
//+------------------------------------------------------------------+
#define QN_SU_TR_MAX 32
ulong    g_suTrTicket[QN_SU_TR_MAX];
double   g_suTrRisk[QN_SU_TR_MAX];
double   g_suTrAtr[QN_SU_TR_MAX];
double   g_suTrMfe[QN_SU_TR_MAX];
bool     g_suTrActive[QN_SU_TR_MAX];
bool     g_suTrBeDone[QN_SU_TR_MAX];
bool     g_suTrTpCleared[QN_SU_TR_MAX];
//--- v1.12: per-magic last-M5 gate so Combo mode can trail several engines in one tick
#define QN_SU_TR_MAGICS 16
long     g_suTrMagics[QN_SU_TR_MAGICS];
datetime g_suTrLastM5[QN_SU_TR_MAGICS];

void QN_SuTrailReset()
{
   for(int i = 0; i < QN_SU_TR_MAX; i++)
   {
      g_suTrTicket[i] = 0; g_suTrRisk[i] = 0.0; g_suTrAtr[i] = 0.0; g_suTrMfe[i] = 0.0;
      g_suTrActive[i] = false; g_suTrBeDone[i] = false; g_suTrTpCleared[i] = false;
   }
   for(int k = 0; k < QN_SU_TR_MAGICS; k++) { g_suTrMagics[k] = 0; g_suTrLastM5[k] = 0; }
}

//--- v1.10 shared M5-bar-close trade management:
//    - BE at +beR*risk (SL -> entry)
//    - trailing chandelier from fav >= +startR*risk: SL = MFE -/+ trailMult*ATR;
//      multi-tier ratchet: when MFE_R >= tier1R use tier1Mult, >= tier2R use tier2Mult
//    - lockR: once trail is active SL never below entry + lockR*risk (profit floor)
//    - removeTpOnTrail: on trail activation remove broker TP (tp=0) so trail runs freely
//    - optional alt ATR handle for positions whose comment contains altTag
void QN_SuTrailTick(long magic, bool useTrail, double trailMult, double startR,
                    bool useBE, double beR, int hAtrMain,
                    int hAtrAlt = INVALID_HANDLE, string altTag = "",
                    double lockR = 0.0, bool removeTpOnTrail = false,
                    double tier1R = 0.0, double tier1Mult = 0.0,
                    double tier2R = 0.0, double tier2Mult = 0.0,
                    double distR = 0.0, double capR = 0.0)
{
   datetime m5 = iTime(_Symbol, PERIOD_M5, 0);
   if(m5 <= 0) return;
   int mi = -1;
   for(int k = 0; k < QN_SU_TR_MAGICS; k++)
   {
      if(g_suTrMagics[k] == magic) { mi = k; break; }
      if(g_suTrMagics[k] == 0 && mi < 0) mi = k;
   }
   if(mi < 0) return;
   if(g_suTrMagics[mi] == 0) g_suTrMagics[mi] = magic;
   if(g_suTrLastM5[mi] == m5) return;
   g_suTrLastM5[mi] = m5;
   datetime barTime = iTime(_Symbol, PERIOD_M5, 1);
   double hi1 = iHigh(_Symbol, PERIOD_M5, 1);
   double lo1 = iLow(_Symbol, PERIOD_M5, 1);
   if(barTime <= 0 || hi1 <= 0.0 || lo1 <= 0.0) return;
   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk)) return;
   double minDist = BL_MinStopDistance();
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tkt = PositionGetTicket(i);
      if(tkt == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != magic) continue;
      bool isBuy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      int dir = isBuy ? 1 : -1;
      double entry = PositionGetDouble(POSITION_PRICE_OPEN);
      double curSL = PositionGetDouble(POSITION_SL);
      double curTP = PositionGetDouble(POSITION_TP);
      datetime posTime = (datetime)PositionGetInteger(POSITION_TIME);
      if(entry <= 0.0) continue;
      int slot = -1;
      for(int s = 0; s < QN_SU_TR_MAX; s++) if(g_suTrTicket[s] == tkt) { slot = s; break; }
      if(slot < 0)
      {
         for(int s2 = 0; s2 < QN_SU_TR_MAX; s2++) if(g_suTrTicket[s2] == 0) { slot = s2; break; }
         if(slot < 0) continue;
         double initSl = 0.0;
         if(HistorySelectByPosition((long)tkt))
         {
            int nd = HistoryDealsTotal();
            for(int d = 0; d < nd; d++)
            {
               ulong dtk = HistoryDealGetTicket(d);
               if(dtk == 0) continue;
               if((ENUM_DEAL_ENTRY)HistoryDealGetInteger(dtk, DEAL_ENTRY) == DEAL_ENTRY_IN)
               {
                  double dsl = HistoryDealGetDouble(dtk, DEAL_SL);
                  if(dsl > 0.0) { initSl = dsl; break; }
               }
            }
         }
         double risk = 0.0;
         if(initSl > 0.0) risk = MathAbs(entry - initSl);
         else if(curSL > 0.0 && MathAbs(curSL - entry) > 1e-9) risk = MathAbs(entry - curSL);
         double atrVal = 0.0;
         int hUse = hAtrMain;
         if(altTag != "" && hAtrAlt != INVALID_HANDLE && StringFind(PositionGetString(POSITION_COMMENT), altTag) >= 0) hUse = hAtrAlt;
         if(hUse != INVALID_HANDLE)
         {
            double ab[1];
            if(CopyBuffer(hUse, 0, 1, 1, ab) == 1) atrVal = ab[0];
         }
         g_suTrTicket[slot] = tkt;
         g_suTrRisk[slot] = risk;
         g_suTrAtr[slot] = atrVal;
         g_suTrMfe[slot] = entry;
         g_suTrActive[slot] = (curSL > 0.0 && (curSL - entry) * dir > 1e-9);
         g_suTrBeDone[slot] = (curSL > 0.0 && (curSL - entry) * dir >= -1e-9);
         g_suTrTpCleared[slot] = (curTP <= 0.0);
      }
      if(barTime < posTime) continue;
      double riskS = g_suTrRisk[slot];
      if(riskS <= 0.0) continue;
      double mfe = g_suTrMfe[slot];
      if(isBuy) { if(hi1 > mfe) mfe = hi1; } else { if(lo1 < mfe) mfe = lo1; }
      g_suTrMfe[slot] = mfe;
      double fav = isBuy ? hi1 : lo1;
      double mfeR = (mfe - entry) * dir / riskS;
      if(useBE && !g_suTrBeDone[slot])
      {
         bool reached = isBuy ? (fav >= entry + beR * riskS) : (fav <= entry - beR * riskS);
         if(reached)
         {
            double cand = entry;
            bool better = isBuy ? (curSL <= 0.0 || cand > curSL + 1e-9) : (curSL <= 0.0 || cand < curSL - 1e-9);
            if(!better) g_suTrBeDone[slot] = true;
            else
            {
               bool okDist = isBuy ? (cand <= tk.bid - minDist - _Point) : (cand >= tk.ask + minDist + _Point);
               if(okDist && BL_ModifySLTP(tkt, cand, curTP, true)) { curSL = cand; g_suTrBeDone[slot] = true; }
            }
         }
      }
      if(useTrail)
      {
         if(!g_suTrActive[slot])
         {
            bool reached = isBuy ? (fav >= entry + startR * riskS) : (fav <= entry - startR * riskS);
            if(reached) g_suTrActive[slot] = true;
         }
         double atv = g_suTrAtr[slot];
         bool closedNow = false;
         if(g_suTrActive[slot] && (atv > 0.0 || distR > 0.0))
         {
            double dist = 0.0;
            if(distR > 0.0)
            {
               // v1.11: risk-unit fixed trail distance (tighter than raw ATR for wide-SL setups)
               dist = distR * riskS;
            }
            else
            {
               double mult = trailMult;
               if(tier1R > 0.0 && tier1Mult > 0.0 && mfeR >= tier1R) mult = tier1Mult;
               if(tier2R > 0.0 && tier2Mult > 0.0 && mfeR >= tier2R) mult = tier2Mult;
               dist = mult * atv;
            }
            if(capR > 0.0 && dist > capR * riskS) dist = capR * riskS;
            double cand = isBuy ? (mfe - dist) : (mfe + dist);
            if(lockR > 0.0)
            {
               double floorPx = entry + dir * lockR * riskS;
               if(isBuy) cand = MathMax(cand, floorPx);
               else cand = MathMin(cand, floorPx);
            }
            double eps = (atv > 0.0 ? 0.01 * atv : 0.01 * riskS);
            bool better = isBuy ? (curSL <= 0.0 || cand > curSL + eps) : (curSL <= 0.0 || cand < curSL - eps);
            if(better)
            {
               bool okDist = isBuy ? (cand <= tk.bid - minDist - _Point) : (cand >= tk.ask + minDist + _Point);
               if(okDist)
               {
                  if(BL_ModifySLTP(tkt, cand, curTP, true)) curSL = cand;
               }
               else
               {
                  // price already at/beyond the trail or lock floor: exit at market (no TP removal needed)
                  if(BL_ClosePosition(tkt, "QN|trail-stop")) closedNow = true;
               }
            }
         }
         // v1.11 fix: remove broker TP only AFTER the trail SL is in place (or position closed)
         if(!closedNow && g_suTrActive[slot] && (atv > 0.0 || distR > 0.0) &&
            removeTpOnTrail && !g_suTrTpCleared[slot] && curTP > 0.0)
         {
            if(BL_ModifySLTP(tkt, curSL, 0.0, true)) { curTP = 0.0; g_suTrTpCleared[slot] = true; }
         }
         if(closedNow) continue;
      }
   }
   for(int s = 0; s < QN_SU_TR_MAX; s++)
   {
      ulong t = g_suTrTicket[s];
      if(t == 0) continue;
      if(!PositionSelectByTicket(t))
      {
         g_suTrTicket[s] = 0; g_suTrRisk[s] = 0.0; g_suTrAtr[s] = 0.0; g_suTrMfe[s] = 0.0;
         g_suTrActive[s] = false; g_suTrBeDone[s] = false; g_suTrTpCleared[s] = false;
      }
   }
}

#endif
