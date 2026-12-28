//+------------------------------------------------------------------+
//| StratUtil.mqh — shared clock, entry gates, M5 trail & risk cap   |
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

//--- v1.19: auto-detect broker clock offset to GMT from the terminal clocks.
//    Works for Exness GMT+0, Vantage UTC+2/+3, and other whole/quarter-hour server
//    offsets without assuming a broker name or a DST calendar. Base offset is inferred
//    once from the observed (server - GMT) delta; if the broker shifts for US DST the
//    base is recovered by removing the current DST hour, then re-applied per timestamp.
int QN_SuObservedOffsetSec()
{
   datetime srv = TimeTradeServer();
   datetime gmt = TimeGMT();
   if(srv > 0 && gmt > 0)
   {
      long diff = (long)srv - (long)gmt;
      if(diff > -14 * 3600 && diff < 15 * 3600)
         return (int)(MathRound((double)diff / 900.0) * 900.0);
   }
   return -999999;
}

int g_suTesterBaseOffSec = 7200; // Tester broker base offset: 7200 (Vantage UTC+2/+3 DST) or 0 (Exness UTC+0)

int QN_SuServerBaseOffsetSec()
{
   static datetime lastCalc = 0;
   static int cachedBase = -999999;
   datetime nowSrv = TimeTradeServer();
   // Strategy Tester sets TimeTradeServer()==TimeGMT() (offset 0) regardless of the real
   // broker clock. Use InpTesterGmt (default 7200 Vantage UTC+2/+3 US-DST; 0 for Exness UTC+0).
   // Live terminals are auto-detected from the real server/GMT clocks.
   if(MQLInfoInteger(MQL_TESTER))
      return g_suTesterBaseOffSec;
   if(cachedBase != -999999 && lastCalc > 0 && MathAbs((long)nowSrv - (long)lastCalc) < 1800)
      return cachedBase;
   int obs = QN_SuObservedOffsetSec();
   int base = obs;
   if(obs != -999999)
   {
      MqlDateTime d;
      TimeToStruct(nowSrv, d);
      bool usDstNow = QN_SuIsUSDST(d);
      // Only servers at/above GMT+2 can carry the UTC+2/+3 US-DST shift; GMT+0 is constant.
      if(obs >= 7200 && obs <= 16 * 3600 && usDstNow) base = obs - 3600;
      cachedBase = base;
      lastCalc = nowSrv;
      return base;
   }
   // Fallback only if terminal clocks are unavailable/nonsensical:
   // legacy Vantage-style UTC+2/+3 assumption with US DST.
   MqlDateTime dt;
   TimeToStruct(nowSrv, dt);
   cachedBase = QN_SuIsUSDST(dt) ? 7200 : 7200; // base UTC+2, DST added per timestamp
   base = cachedBase;
   lastCalc = nowSrv;
   return base;
}

int QN_SuOffsetFromBaseSec(datetime serverTime, int baseSec)
{
   if(baseSec <= 0) return baseSec;
   MqlDateTime dt;
   TimeToStruct(serverTime, dt);
   return baseSec + (QN_SuIsUSDST(dt) ? 3600 : 0);
}

int QN_SuServerOffsetSec(datetime serverTime)
{
   int obs = QN_SuObservedOffsetSec();
   if(obs != -999999)
   {
      int base = QN_SuServerBaseOffsetSec();
      if(base != -999999) return QN_SuOffsetFromBaseSec(serverTime, base);
      return obs;
   }
   int base = QN_SuServerBaseOffsetSec();
   return QN_SuOffsetFromBaseSec(serverTime, base);
}

int QN_SuServerOffsetMin(datetime serverTime)
{
   return QN_SuServerOffsetSec(serverTime) / 60;
}

//--- server time -> UTC (session clock used by all engines)
datetime QN_SuToUtc(datetime serverTime)
{
   return (datetime)((long)serverTime - (long)QN_SuServerOffsetSec(serverTime));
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

//--- v1.13: EA-wide total-position cap delegates to Exec.mqh (g_blMaxTotalPos)
int QN_SuAllPosCount(int dir = 0)
{
   return BL_AllPosCount(dir);
}

bool QN_SuTotalPosAllows()
{
   return BL_TotalPosAllows(0);
}

//--- shared entry gate: up to maxPos concurrent positions, strategy guards + spread/session checks
bool QN_SuEntryAllowed(long magic, int spreadMax, datetime now, int maxPos = 1)
{
   if(!g_blAllowEntries) return false;
   if(BL_NewsBlocked(now)) return false;
   if(!BL_TradeSessionOpen(now) || BL_InMarketClosedCooldown(now)) return false;
   if(!BL_SpreadOk()) return false;
   if(SymbolInfoInteger(_Symbol, SYMBOL_SPREAD) > spreadMax) return false;
   if(!QN_SuTotalPosAllows()) return false;
   if(maxPos > 0 && QN_SuPosCount(magic) >= maxPos) return false;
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
            double cand = BL_NormPrice(entry);
            bool better = isBuy ? (curSL <= 0.0 || cand > curSL + 1e-9) : (curSL <= 0.0 || cand < curSL - 1e-9);
            if(!better) g_suTrBeDone[slot] = true;
            else
            {
               bool okDist = isBuy ? (cand <= tk.bid - minDist - _Point) : (cand >= tk.ask + minDist + _Point);
               if(okDist && !BL_IsPositionFrozen(tkt, tk) && BL_ModifySLTP(tkt, cand, curTP, true))
               { curSL = cand; g_suTrBeDone[slot] = true; }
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
            cand = BL_NormPrice(cand);
            double eps = (atv > 0.0 ? 0.01 * atv : 0.01 * riskS);
            bool better = isBuy ? (curSL <= 0.0 || cand > curSL + eps) : (curSL <= 0.0 || cand < curSL - eps);
            if(better)
            {
               bool okDist = isBuy ? (cand <= tk.bid - minDist - _Point) : (cand >= tk.ask + minDist + _Point);
               if(okDist)
               {
                  if(!BL_IsPositionFrozen(tkt, tk) && BL_ModifySLTP(tkt, cand, curTP, true)) curSL = cand;
               }
               else
               {
                  // price already at/beyond the trail or lock floor: exit at market (no TP removal needed)
                  if(BL_ClosePosition(tkt, "QN|trail-stop", false, true)) closedNow = true;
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

//+------------------------------------------------------------------+
//| v1.19 universal portfolio open-risk cap (BE+ aware)              |
//|  - Excludes open positions whose broker SL is already at BE+     |
//|    (Buy: SL >= openPx; Sell: SL <= openPx) since downside = 0R.  |
//|  - Cancels resting pending orders whenever ActiveRiskR >= cap    |
//|    to prevent simultaneous pending-cluster fills breaching cap.  |
//+------------------------------------------------------------------+
double g_qnRiskCapR     = 0.0;   // 0 = off; Flagship Trio default = 3.0R
bool   g_ubsaActiveMode = false; // true = UBS-ATR Active (Soft250), false = Strict

bool QN_PosIsBreakEvenPlus(bool isBuy, double openPx, double sl)
{
   if(openPx <= 0.0 || sl <= 0.0) return false;
   return isBuy ? (sl >= openPx - 1e-9) : (sl <= openPx + 1e-9);
}

double QN_ActiveRiskR()
{
   double sum = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      long magic = PositionGetInteger(POSITION_MAGIC);
      long off = magic - g_blMagic;
      if(off < 0 || off > 80) continue;
      bool isBuy = ((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      double openPx = PositionGetDouble(POSITION_PRICE_OPEN);
      double sl     = PositionGetDouble(POSITION_SL);
      if(QN_PosIsBreakEvenPlus(isBuy, openPx, sl)) continue;
      sum += 1.0;
   }
   return sum;
}

bool QN_RiskCapAllows(double addRiskR = 1.0)
{
   if(g_qnRiskCapR <= 0.0) return true;
   return (QN_ActiveRiskR() + addRiskR <= g_qnRiskCapR + 1e-9);
}

bool QN_RiskCapReached()
{
   if(g_qnRiskCapR <= 0.0) return false;
   return (QN_ActiveRiskR() >= g_qnRiskCapR - 1e-9);
}

void QN_CancelPendingsAtRiskCap(datetime now)
{
   if(g_qnRiskCapR <= 0.0 || !QN_RiskCapReached()) return;
   if(!BL_TradeSessionOpen(now) || BL_InMarketClosedCooldown(now)) return;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong otk = OrderGetTicket(i);
      if(otk == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      long off = OrderGetInteger(ORDER_MAGIC) - g_blMagic;
      if(off < 0 || off > 80) continue;
      ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if(ot != ORDER_TYPE_BUY_STOP && ot != ORDER_TYPE_SELL_STOP &&
         ot != ORDER_TYPE_BUY_LIMIT && ot != ORDER_TYPE_SELL_LIMIT) continue;
      BL_DeleteOrder(otk, true);
   }
}

#endif
