//+------------------------------------------------------------------+
//| SwingEngine.mqh — H1 Pivot Swing (new in v1.02)                  |
//| Derived from the H1 pivot structure of H1 Pivot Scalper (Hoggy): |
//|  - same 10 H1 pivot definitions (5 resistance / 5 support)       |
//|  - levels queue up while price is away; a pending stop is armed  |
//|    only when price comes within SW_TRIG_ATR of the level         |
//|  - swing adaptation: trend + volatility filters, ATR SL,         |
//|    R-multiple TP, optional ATR trail, Friday pending cancel,     |
//|    time exit.                                                    |
//|  - up to SW_MAX_PENDING pending stops and SW_MAX_POSITIONS open  |
//|    positions, magic = base + 60. Independent of other strategies.|
//+------------------------------------------------------------------+
#ifndef QN_SWING_MQH
#define QN_SWING_MQH

#include "Exec.mqh"
#include "ScalpEngine.mqh"   // pivot slot configs + BL_HoggyIsPivot (read-only reuse)

#define SW_MAGIC_OFF          60
#define SW_MAX_LEVELS         256
#define SW_ENTRY_OFF_ATR      0.10   // pending stop offset beyond pivot level (x H1 ATR)
#define SW_ENTRY_MODE         1      // 0 = beyond level (+SW_ENTRY_OFF_ATR), 1 = Hoggy-style before level (-f0*raw), 2 = before level by ATR
#define SW_ENTRY_PRE_ATR      0.12   // early-entry offset before the level for SW_ENTRY_MODE 2 (x H1 ATR)
#define SW_SL_ATR             2.0    // SL beyond pivot level (x H1 ATR)
#define SW_TP_R               4.0    // TP in R multiples of entry risk
#define SW_TRIG_ATR           1.0    // arm pending when price within this x ATR of entry
#define SW_DEDUP_ATR          0.25   // merge duplicate pending levels within this x ATR
#define SW_MIN_ATR_POINTS     100.0  // minimum H1 ATR in points
#define SW_ATR_RATIO_MIN      0.8    // ATR14/ATR50 floor (avoid dead range)
#define SW_ATR_RATIO_MAX      2.5    // ATR14/ATR50 ceiling (avoid blow-off)
#define SW_SPREAD_MAX         80     // spread cap (points) for arming
#define SW_MAX_PENDING        6      // max simultaneous pending stop orders
#define SW_MAX_POSITIONS      3      // max concurrent open positions
#define SW_PEND_EXP_MIN       1440   // pending stop expiry (minutes, 24 h)
#define SW_MAX_HOLD_H1        96     // time exit after N H1 bars (4 days)
#define SW_TRAIL_ATR          1.5    // ATR trail distance (x H1 ATR), 0 = off
#define SW_TRAIL_START_R      1.0    // start trailing from this R profit (closed bars)
#define SW_TRAIL_TIGHTEN_PTS  50.0   // minimum SL improvement ($)
#define SW_TREND_MODE         4      // 0=off, 1=H1 EMA50/200, 2=+close side, 3=H4 EMA50/200, 4=H1+H4 EMA50/200
#define SW_WEEKEND_FLAT       false  // true = flatten positions before weekend; false = hold positions (pendings cancelled at SW_FRI_CLOSE_HOUR)
#define SW_FRI_BLOCK_HOUR     19     // no new entries Friday from this server hour
#define SW_FRI_CLOSE_HOUR     21     // cancel swing pendings Friday this hour (flatten positions too if SW_WEEKEND_FLAT)

struct SSwingLevel
{
   bool     active;
   int      slot;
   int      dir;
   double   raw;
   long     barIdx;
   int      maxAge;
   int      state;       // 0 waiting, 1 pending order, 2 retired
   ulong    ticket;
   datetime setupTime;
   datetime cooldownUntil;
   int      tries;
   datetime lastTry;
};

SSwingLevel g_swLv[SW_MAX_LEVELS];
long        g_swBarCounter = 100000;
datetime    g_swLastH1Bar = 0;

int         hSwEmaFast = INVALID_HANDLE;
int         hSwEmaSlow = INVALID_HANDLE;
int         hSwAtr = INVALID_HANDLE;
int         hSwAtrSlow = INVALID_HANDLE;
int         hSwEmaFastH4 = INVALID_HANDLE;
int         hSwEmaSlowH4 = INVALID_HANDLE;

// closed H1 bar context, refreshed once per H1 bar (no per-tick CopyBuffer)
double      g_swAtr1 = 0.0;
double      g_swAtrSlow1 = 0.0;
double      g_swClose1 = 0.0;
double      g_swEmaF1 = 0.0;
double      g_swEmaS1 = 0.0;
double      g_swEmaFH4 = 0.0;
double      g_swEmaSH4 = 0.0;
bool        g_swCtxOk = false;

void QN_SwingReset()
{
   for(int i = 0; i < SW_MAX_LEVELS; i++)
   {
      g_swLv[i].active = false; g_swLv[i].slot = 0; g_swLv[i].dir = 0; g_swLv[i].raw = 0.0;
      g_swLv[i].barIdx = 0; g_swLv[i].maxAge = 0; g_swLv[i].state = 2;
      g_swLv[i].ticket = 0; g_swLv[i].setupTime = 0; g_swLv[i].cooldownUntil = 0;
      g_swLv[i].tries = 0; g_swLv[i].lastTry = 0;
   }
   g_swBarCounter = 100000;
   g_swLastH1Bar = 0;
   g_swAtr1 = 0.0; g_swAtrSlow1 = 0.0; g_swClose1 = 0.0; g_swEmaF1 = 0.0; g_swEmaS1 = 0.0;
   g_swEmaFH4 = 0.0; g_swEmaSH4 = 0.0;
   g_swCtxOk = false;
   if(hSwEmaFast != INVALID_HANDLE) { IndicatorRelease(hSwEmaFast); hSwEmaFast = INVALID_HANDLE; }
   if(hSwEmaSlow != INVALID_HANDLE) { IndicatorRelease(hSwEmaSlow); hSwEmaSlow = INVALID_HANDLE; }
   if(hSwAtr != INVALID_HANDLE) { IndicatorRelease(hSwAtr); hSwAtr = INVALID_HANDLE; }
   if(hSwAtrSlow != INVALID_HANDLE) { IndicatorRelease(hSwAtrSlow); hSwAtrSlow = INVALID_HANDLE; }
   hSwEmaFast = iMA(_Symbol, PERIOD_H1, 50, 0, MODE_EMA, PRICE_CLOSE);
   hSwEmaSlow = iMA(_Symbol, PERIOD_H1, 200, 0, MODE_EMA, PRICE_CLOSE);
   hSwAtr     = iATR(_Symbol, PERIOD_H1, 14);
   hSwAtrSlow = iATR(_Symbol, PERIOD_H1, 50);
   if(hSwEmaFastH4 != INVALID_HANDLE) { IndicatorRelease(hSwEmaFastH4); hSwEmaFastH4 = INVALID_HANDLE; }
   if(hSwEmaSlowH4 != INVALID_HANDLE) { IndicatorRelease(hSwEmaSlowH4); hSwEmaSlowH4 = INVALID_HANDLE; }
   hSwEmaFastH4 = iMA(_Symbol, PERIOD_H4, 50, 0, MODE_EMA, PRICE_CLOSE);
   hSwEmaSlowH4 = iMA(_Symbol, PERIOD_H4, 200, 0, MODE_EMA, PRICE_CLOSE);
}

void QN_SwingDeinit()
{
   if(hSwEmaFast != INVALID_HANDLE) { IndicatorRelease(hSwEmaFast); hSwEmaFast = INVALID_HANDLE; }
   if(hSwEmaSlow != INVALID_HANDLE) { IndicatorRelease(hSwEmaSlow); hSwEmaSlow = INVALID_HANDLE; }
   if(hSwAtr != INVALID_HANDLE) { IndicatorRelease(hSwAtr); hSwAtr = INVALID_HANDLE; }
   if(hSwAtrSlow != INVALID_HANDLE) { IndicatorRelease(hSwAtrSlow); hSwAtrSlow = INVALID_HANDLE; }
   if(hSwEmaFastH4 != INVALID_HANDLE) { IndicatorRelease(hSwEmaFastH4); hSwEmaFastH4 = INVALID_HANDLE; }
   if(hSwEmaSlowH4 != INVALID_HANDLE) { IndicatorRelease(hSwEmaSlowH4); hSwEmaSlowH4 = INVALID_HANDLE; }
}

double QN_SwBuf(int handle, int shift)
{
   double b[1];
   if(handle == INVALID_HANDLE) return 0.0;
   if(CopyBuffer(handle, 0, shift, 1, b) != 1) return 0.0;
   return b[0];
}

void QN_SwingRefreshCtx()
{
   g_swAtr1 = QN_SwBuf(hSwAtr, 1);
   g_swAtrSlow1 = QN_SwBuf(hSwAtrSlow, 1);
   g_swEmaF1 = QN_SwBuf(hSwEmaFast, 1);
   g_swEmaS1 = QN_SwBuf(hSwEmaSlow, 1);
   g_swEmaFH4 = QN_SwBuf(hSwEmaFastH4, 1);
   g_swEmaSH4 = QN_SwBuf(hSwEmaSlowH4, 1);
   g_swClose1 = iClose(_Symbol, PERIOD_H1, 1);
   g_swCtxOk = (g_swAtr1 > 0.0 && g_swClose1 > 0.0);
}

int QN_SwingPosCount()
{
   int cnt = 0;
   long magic = g_blMagic + SW_MAGIC_OFF;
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

int QN_SwingPendCount()
{
   int cnt = 0;
   for(int i = 0; i < SW_MAX_LEVELS; i++)
      if(g_swLv[i].active && g_swLv[i].state == 1) cnt++;
   return cnt;
}

//--- filters (H1 closed bar) ----------------------------------------
bool QN_SwingVolOk()
{
   if(g_swAtr1 <= SW_MIN_ATR_POINTS * _Point) return false;
   if(g_swAtrSlow1 > 0.0)
   {
      double ratio = g_swAtr1 / g_swAtrSlow1;
      if(ratio < SW_ATR_RATIO_MIN || ratio > SW_ATR_RATIO_MAX) return false;
   }
   return true;
}

bool QN_SwingTrendOk(int dir)
{
   if(SW_TREND_MODE <= 0) return true;
   if(SW_TREND_MODE == 1 || SW_TREND_MODE == 2 || SW_TREND_MODE == 4)
   {
      double ef = g_swEmaF1, es = g_swEmaS1;
      if(ef <= 0.0 || es <= 0.0) return false;
      if(dir > 0)
      {
         if(!(ef > es)) return false;
         if(SW_TREND_MODE == 2 && !(g_swClose1 > ef)) return false;
      }
      else
      {
         if(!(ef < es)) return false;
         if(SW_TREND_MODE == 2 && !(g_swClose1 < ef)) return false;
      }
   }
   if(SW_TREND_MODE == 3 || SW_TREND_MODE == 4)
   {
      double hf = g_swEmaFH4, hs = g_swEmaSH4;
      if(hf <= 0.0 || hs <= 0.0) return false;
      if(dir > 0 ? !(hf > hs) : !(hf < hs)) return false;
   }
   return true;
}

bool QN_SwingEntryAllowedNow(datetime now)
{
   if(!g_blAllowEntries) return false;
   if(BL_NewsBlocked(now)) return false;
   if(!BL_TradeSessionOpen(now) || BL_InMarketClosedCooldown(now)) return false;
   if(!BL_SpreadOk()) return false;
   if(SymbolInfoInteger(_Symbol, SYMBOL_SPREAD) > SW_SPREAD_MAX) return false;
   MqlDateTime dt;
   TimeToStruct(now, dt);
   if(SW_WEEKEND_FLAT && dt.day_of_week == 5 && dt.hour >= SW_FRI_BLOCK_HOUR) return false;
   return true;
}

//--- level queue ----------------------------------------------------
void QN_SwingEnqueue(int s, double raw, long barIdx)
{
   for(int i = 0; i < SW_MAX_LEVELS; i++)
   {
      if(!g_swLv[i].active) continue;
      if(g_swLv[i].slot == s && g_swLv[i].barIdx == barIdx) return;
   }
   int dst = -1;
   for(int i = 0; i < SW_MAX_LEVELS; i++)
      if(!g_swLv[i].active) { dst = i; break; }
   if(dst < 0) return;
   g_swLv[dst].active = true;
   g_swLv[dst].slot = s;
   g_swLv[dst].dir = g_hslots[s].dir;
   g_swLv[dst].raw = raw;
   g_swLv[dst].barIdx = barIdx;
   g_swLv[dst].maxAge = g_hslots[s].i2;
   g_swLv[dst].state = 0;
   g_swLv[dst].ticket = 0;
   g_swLv[dst].setupTime = 0;
   g_swLv[dst].cooldownUntil = 0;
   g_swLv[dst].tries = 0;
   g_swLv[dst].lastTry = 0;
}

void QN_SwingBackfill()
{
   for(int s = 0; s < SC_HOGGY_SLOTS; s++)
   {
      bool lookHigh = (g_hslots[s].dir > 0);
      for(int b = g_hslots[s].i2; b >= g_hslots[s].i1 + 1; b--)
      {
         if(!BL_HoggyIsPivot(s, b)) continue;
         double lvl = lookHigh ? iHigh(_Symbol, PERIOD_H1, b) : iLow(_Symbol, PERIOD_H1, b);
         bool broken = false;
         for(int c = b - g_hslots[s].i1 - 1; c >= 0; c--)
         {
            double v = lookHigh ? iHigh(_Symbol, PERIOD_H1, c) : iLow(_Symbol, PERIOD_H1, c);
            if(lookHigh ? (v > lvl) : (v < lvl)) { broken = true; break; }
         }
         if(!broken) QN_SwingEnqueue(s, lvl, g_swBarCounter - b);
      }
   }
}

bool QN_SwingHasNearPend(int dir, double raw, double dedup)
{
   for(int i = 0; i < SW_MAX_LEVELS; i++)
   {
      if(!g_swLv[i].active || g_swLv[i].state != 1) continue;
      if(g_swLv[i].dir != dir) continue;
      if(MathAbs(g_swLv[i].raw - raw) <= dedup) return true;
   }
   return false;
}

//--- arm a pending stop when price is close to the level ------------
bool QN_SwingArmLevel(int i, const MqlTick &tk, datetime now)
{
   if(g_blAllowEntries == false) return false;
   if(!QN_SwingVolOk()) return false;
   int s = g_swLv[i].slot;
   int dir = g_swLv[i].dir;
   bool isBuy = (dir > 0);
   if(!QN_SwingTrendOk(dir)) return false;

   double atrNow = g_swAtr1;
   double lvl = g_swLv[i].raw;
   double entry;
   if(SW_ENTRY_MODE == 1) entry = NormalizeDouble(lvl * (1.0 - (double)dir * g_hslots[s].f0), g_blDigits);
   else if(SW_ENTRY_MODE == 2) entry = NormalizeDouble(lvl - dir * SW_ENTRY_PRE_ATR * atrNow, g_blDigits);
   else entry = NormalizeDouble(lvl + dir * SW_ENTRY_OFF_ATR * atrNow, g_blDigits);
   double mkt = isBuy ? tk.ask : tk.bid;
   double gap = (entry - mkt) * dir;
   if(gap <= 0.0) return false;                   // already broken through
   if(gap > SW_TRIG_ATR * atrNow) return false;   // still far from the level
   if(!g_blAllowOverlap)
   {
      if(QN_SwingHasNearPend(dir, lvl, SW_DEDUP_ATR * atrNow)) return false;
      if(BL_CountSameSideNearPrice(isBuy, entry, BL_DefaultOverlapTol(entry)) >= 1) return false;
   }

   double sl = NormalizeDouble(lvl - dir * SW_SL_ATR * atrNow, g_blDigits);
   double risk = MathAbs(entry - sl);
   if(risk <= 0.0) return false;
   double tp = NormalizeDouble(entry + dir * SW_TP_R * risk, g_blDigits);

   double lots = BL_LotForOrder(dir, entry, sl, g_blFixedMode, g_blFixedLot, g_blRiskPct);
   if(lots <= 0.0) return false;
   if(!BL_MoneyOk(isBuy, lots, entry)) return false;

   ulong ord = 0;
   g_swLv[i].lastTry = now;
   if(BL_SendStop(isBuy, lots, entry, sl, tp, g_blMagic + SW_MAGIC_OFF, "QN|SWING", SW_PEND_EXP_MIN, ord) && ord != 0)
   {
      g_swLv[i].ticket = ord;
      g_swLv[i].setupTime = now;
      g_swLv[i].state = 1;
      g_swLv[i].tries = 0;
      return true;
   }
   if(BL_IsTransientRetcode(g_blLastRetcode) && g_swLv[i].tries < 4)
   {
      g_swLv[i].tries++;
   }
   else
   {
      // permanent refusal: wait for the next cooldown bucket before retrying
      int i4Sec = MathMax(60, g_hslots[s].i4);
      g_swLv[i].cooldownUntil = (datetime)((((long)now / i4Sec) + 1) * i4Sec);
      g_swLv[i].tries = 0;
   }
   return false;
}

void QN_SwingManageLevels(datetime now, bool newH1)
{
   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk)) return;
   double bid = tk.bid, ask = tk.ask;
   if(bid <= 0.0 || ask <= 0.0) return;
   if(!g_swCtxOk) return;

   int posCnt = QN_SwingPosCount();
   int pendCnt = QN_SwingPendCount();
   MqlDateTime dt;
   TimeToStruct(now, dt);
   bool friLate = (dt.day_of_week == 5 && dt.hour >= 22);
   bool friLateCancel = (dt.day_of_week == 5 && dt.hour >= SW_FRI_CLOSE_HOUR);
   bool weekendFlat = (SW_WEEKEND_FLAT && dt.day_of_week == 5 && dt.hour >= SW_FRI_CLOSE_HOUR);
   bool canPlace = QN_SwingEntryAllowedNow(now);

   for(int i = 0; i < SW_MAX_LEVELS; i++)
   {
      if(!g_swLv[i].active) continue;
      int dir = g_swLv[i].dir;
      double raw = g_swLv[i].raw;

      if(g_swLv[i].state == 0)
      {
         // retire once price has crossed the raw level without a pending order
         if(dir > 0 ? (bid > raw) : (bid < raw)) { g_swLv[i].active = false; continue; }
         if(!canPlace || posCnt >= SW_MAX_POSITIONS || pendCnt >= SW_MAX_PENDING) continue;
         if(now < g_swLv[i].cooldownUntil) continue;
         if(g_swLv[i].tries > 0 && (long)(now - g_swLv[i].lastTry) < 1) continue;
         if(QN_SwingArmLevel(i, tk, now)) pendCnt++;
         continue;
      }

      if(g_swLv[i].state == 1)
      {
         ulong ptk = g_swLv[i].ticket;
         if(OrderSelect(ptk))
         {
            bool trendBad = (newH1 && !QN_SwingTrendOk(dir));
            bool newsBlk  = BL_NewsBlocked(now);
            if(weekendFlat || friLateCancel || friLate || posCnt >= SW_MAX_POSITIONS || trendBad || !g_blAllowEntries || newsBlk)
            {
               int i4Sec = MathMax(60, g_hslots[g_swLv[i].slot].i4);
               datetime alignedCd = (datetime)((((long)now / i4Sec) + 1) * i4Sec);
               datetime targetCd  = newsBlk ? MathMax(BL_NewsBlockUntil(now), alignedCd) : alignedCd;
               if(targetCd > g_swLv[i].cooldownUntil) g_swLv[i].cooldownUntil = targetCd;
               if(BL_DeleteOrder(ptk, true))
               {
                  g_swLv[i].state = 0;
                  g_swLv[i].ticket = 0;
               }
            }
            continue;
         }
         // order gone: if cancelled (e.g. live async news/weekend/trend delete), return to waiting with cooldown
         bool wasCanceled = (HistoryOrderSelect(ptk) &&
                             HistoryOrderGetInteger(ptk, ORDER_STATE) == ORDER_STATE_CANCELED);
         if(wasCanceled)
         {
            g_swLv[i].state = 0;
            g_swLv[i].ticket = 0;
         }
         else
            g_swLv[i].active = false;
         continue;
      }
   }
}

void QN_SwingManagePositions(datetime now, bool newH1)
{
   long magic = g_blMagic + SW_MAGIC_OFF;
   MqlDateTime dt;
   TimeToStruct(now, dt);
   bool weekendFlat = (SW_WEEKEND_FLAT && dt.day_of_week == 5 && dt.hour >= SW_FRI_CLOSE_HOUR);

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != magic) continue;

      if(weekendFlat)
      {
         BL_ClosePosition(tk, "QN|swing-weekend");
         continue;
      }

      datetime openTime = (datetime)PositionGetInteger(POSITION_TIME);
      if((long)(now - openTime) >= (long)SW_MAX_HOLD_H1 * 3600)
      {
         BL_ClosePosition(tk, "QN|swing-time");
         continue;
      }

      if(newH1 && SW_TRAIL_ATR > 0.0)
      {
         bool isBuy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
         double entry = PositionGetDouble(POSITION_PRICE_OPEN);
         double sl = PositionGetDouble(POSITION_SL);
         double tp = PositionGetDouble(POSITION_TP);
         double close1 = g_swClose1;
         double atr = g_swAtr1;
         if(close1 <= 0.0 || atr <= 0.0 || entry <= 0.0) continue;
         double risk = (tp > 0.0) ? (MathAbs(tp - entry) / SW_TP_R) : MathAbs(entry - sl);
         if(risk <= 0.0) continue;
         double profitDist = isBuy ? (close1 - entry) : (entry - close1);
         if(profitDist < SW_TRAIL_START_R * risk) continue;
         double newSL = isBuy ? (close1 - SW_TRAIL_ATR * atr) : (close1 + SW_TRAIL_ATR * atr);
         double tighten = SW_TRAIL_TIGHTEN_PTS * _Point;
         bool better = isBuy ? (sl <= 0.0 || newSL > sl + tighten)
                             : (sl <= 0.0 || newSL < sl - tighten);
         if(better) BL_ModifySLTP(tk, newSL, tp);
      }
   }
}

void QN_SwingTick(datetime now)
{
   datetime h1Bar = iTime(_Symbol, PERIOD_H1, 0);
   if(h1Bar <= 0) return;
   bool first = (g_swLastH1Bar == 0);
   if(first)
   {
      g_swLastH1Bar = h1Bar;
      g_swBarCounter = 100000;
      QN_SwingRefreshCtx();
      QN_SwingBackfill();
   }
   bool newH1 = (!first && h1Bar != g_swLastH1Bar);
   if(newH1)
   {
      g_swLastH1Bar = h1Bar;
      g_swBarCounter++;
      QN_SwingRefreshCtx();
      for(int s = 0; s < SC_HOGGY_SLOTS; s++)
      {
         int b = g_hslots[s].i1 + 1;
         if(!BL_HoggyIsPivot(s, b)) continue;
         bool lookHigh = (g_hslots[s].dir > 0);
         double lvl = lookHigh ? iHigh(_Symbol, PERIOD_H1, b) : iLow(_Symbol, PERIOD_H1, b);
         QN_SwingEnqueue(s, lvl, g_swBarCounter - b);
      }
      for(int i = 0; i < SW_MAX_LEVELS; i++)
      {
         if(!g_swLv[i].active) continue;
         if((g_swBarCounter - g_swLv[i].barIdx) > g_swLv[i].maxAge) g_swLv[i].active = false;
      }
   }
   if(!g_swCtxOk) QN_SwingRefreshCtx();

   QN_SwingManagePositions(now, newH1);
   QN_SwingManageLevels(now, newH1);
}

#endif
