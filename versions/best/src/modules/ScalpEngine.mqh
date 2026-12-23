//+------------------------------------------------------------------+
//| ScalpEngine.mqh — high-frequency stop-order breakout scalpers    |
//|  - HOGGY : 10 H1-pivot breakout slots (queue state machine)       |
//|  - UBS   : 3 pivot-breakout groups (H1 / H1 / M30) with $ trail    |
//| Clean rewrite of the Gold Beaver reference logic for Forge:       |
//|  multi pending stop orders + multi positions, fixed $ SL/TP,      |
//|  risk-based lot sizing, shared magic InpMagic, tag comments.      |
//+------------------------------------------------------------------+
#ifndef FORGE_SCALP_MQH
#define FORGE_SCALP_MQH

#include "Common.mqh"
#include "ExecutionEngine.mqh"
#include "RiskSizer.mqh"

#define SC_HOGGY_SLOTS    10
#define SC_HOGGY_QUEUE    600
#define SC_MAX_PEND_RISK  64
#define SC_MAX_FILL_MAP   128
#define SC_MAX_NOTIFY     128
#define SC_UBS_GROUPS     3

//--- Hoggy slot configuration (H1 pivot breakout parameters)
struct SHoggySlotCfg
{
   int    dir;      // +1 buy (pivot high breakout), -1 sell (pivot low breakdown)
   double f0;       // entry offset fraction of pivot level
   double f1;       // stop loss distance ($)
   double f2;       // take profit distance ($)
   int    i0;       // older strict bars
   int    i1;       // newer tie-ok bars
   int    i2;       // max H1 bar age
   int    i3;       // pending expiry (hours)
   int    i4;       // cancel cooldown (seconds)
   double f3;       // trail distance pct of price (%)
};

struct SHoggyItem
{
   int      state;          // 0 waiting, 1 pending, 2 position, 3 retired
   int      slot;
   double   rawLvl;
   double   entry;
   long     barIdx;
   ulong    ticket;         // pending order ticket (state 1) / position ticket (state 2)
   datetime setupTime;
   datetime cooldownUntil;
   bool     movedAway;
   bool     crossedRaw;
};

class CScalpEngine
{
private:
   long              m_magic;
   string            m_prefix;
   bool              m_useHoggy;
   bool              m_useUbs;
   CExecutionEngine *m_exec;
   CRiskSizer       *m_risk;
   double            m_maxSpreadPts;

   //--- pending order risk map (order ticket -> risk money, tag)
   ulong             m_pendTk[SC_MAX_PEND_RISK];
   double            m_pendRisk[SC_MAX_PEND_RISK];
   string            m_pendTag[SC_MAX_PEND_RISK];
   //--- order ticket -> position id fill map
   ulong             m_fillOrd[SC_MAX_FILL_MAP];
   ulong             m_fillPos[SC_MAX_FILL_MAP];
   int               m_fillCount;
   //--- deferred risk-registration notifications (posId, risk, tag)
   ulong             m_notifyPos[SC_MAX_NOTIFY];
   double            m_notifyRisk[SC_MAX_NOTIFY];
   string            m_notifyTag[SC_MAX_NOTIFY];
   int               m_notifyCount;
   int               m_notifyHead;

   //--- Hoggy state
   SHoggySlotCfg     m_hslots[SC_HOGGY_SLOTS];
   SHoggyItem        m_hq[SC_HOGGY_QUEUE];
   int               m_hqCount;
   bool              m_hoggyInit;
   long              m_hoggyBarCounter;
   datetime          m_hoggyLastH1Bar;
   double            m_hoggyPrevBid;
   double            m_hoggyPrevAsk;
   datetime          m_hoggyPrevTickTime;

   //--- UBS state
   ENUM_TIMEFRAMES   m_ubsTf[SC_UBS_GROUPS];
   int               m_ubsMaxBars[SC_UBS_GROUPS];
   double            m_ubsOffset[SC_UBS_GROUPS];
   bool              m_ubsScaleTrail[SC_UBS_GROUPS];
   ulong             m_ubsPend[6];
   double            m_ubsPendPrice[6];
   datetime          m_ubsPendSetup[6];
   ulong             m_ubsManaged[SC_UBS_GROUPS];
   datetime          m_ubsScaleDay;
   double            m_ubsScaleVal;
   datetime          m_ubsNfpDoneDay;
   long              m_ubsLastM5Bucket;
   bool              m_ubsForceRescan;
   bool              m_ubsInitDone;

   //--- NFP calendar (Fridays, server date) used by UBS engine
   datetime          m_nfpDates[128];
   int               m_nfpCount;

   //--- helpers -------------------------------------------------------
   string TagOf(string base, int idx) { return base + IntegerToString(idx); }

   bool IsTradeSessionOpenNow(datetime now)
   {
      if(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE) != SYMBOL_TRADE_MODE_FULL) return false;
      MqlDateTime dt;
      TimeToStruct(now, dt);
      int secOfDay = dt.hour * 3600 + dt.min * 60 + dt.sec;
      datetime sFrom = 0, sTo = 0;
      for(uint idx = 0; idx < 8; idx++)
      {
         if(!SymbolInfoSessionTrade(_Symbol, (ENUM_DAY_OF_WEEK)dt.day_of_week, idx, sFrom, sTo)) return false;
         if(secOfDay >= (int)sFrom && secOfDay < (int)sTo) return true;
      }
      return false;
   }

   bool SpreadBelowMax()
   {
      if(m_maxSpreadPts <= 0) return true;
      long spr = SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
      double pt = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
      if(pt > 0.0 && pt < 0.01) return ((double)spr * pt <= m_maxSpreadPts * 0.01 + 1e-9);
      return (spr <= m_maxSpreadPts);
   }

   // Parse position/order comment "PREFIX|TAG<idx>" -> idx (or -1)
   int ParseTag(string comment, string base)
   {
      int p = StringFind(comment, "|");
      string after = (p >= 0) ? StringSubstr(comment, p + 1) : comment;
      if(StringFind(after, base) != 0) return -1;
      string numS = StringSubstr(after, StringLen(base));
      if(StringLen(numS) <= 0) return -1;
      return (int)StringToInteger(numS);
   }

   //--- pending risk map ---------------------------------------------
   void AddPendingRisk(ulong tk, double risk, string tag)
   {
      if(tk == 0) return;
      for(int i = 0; i < SC_MAX_PEND_RISK; i++)
      {
         if(m_pendTk[i] == 0 || m_pendTk[i] == tk)
         {
            m_pendTk[i] = tk; m_pendRisk[i] = risk; m_pendTag[i] = tag;
            return;
         }
      }
   }

   void RemovePendingRisk(ulong tk)
   {
      if(tk == 0) return;
      for(int i = 0; i < SC_MAX_PEND_RISK; i++)
      {
         if(m_pendTk[i] == tk) { m_pendTk[i] = 0; m_pendRisk[i] = 0; m_pendTag[i] = ""; }
      }
   }

   bool TakePendingRisk(ulong tk, double &riskOut, string &tagOut)
   {
      if(tk == 0) return false;
      for(int i = 0; i < SC_MAX_PEND_RISK; i++)
      {
         if(m_pendTk[i] == tk)
         {
            riskOut = m_pendRisk[i]; tagOut = m_pendTag[i];
            m_pendTk[i] = 0; m_pendRisk[i] = 0; m_pendTag[i] = "";
            return true;
         }
      }
      return false;
   }

   void QueueNotify(ulong posId, double risk, string tag)
   {
      if(m_notifyCount - m_notifyHead >= SC_MAX_NOTIFY) return;
      int idx = m_notifyCount % SC_MAX_NOTIFY;
      m_notifyPos[idx] = posId; m_notifyRisk[idx] = risk; m_notifyTag[idx] = tag;
      m_notifyCount++;
   }

   bool PopNotify(ulong &posId, double &risk, string &tag)
   {
      if(m_notifyHead >= m_notifyCount) return false;
      int idx = m_notifyHead % SC_MAX_NOTIFY;
      posId = m_notifyPos[idx]; risk = m_notifyRisk[idx]; tag = m_notifyTag[idx];
      m_notifyHead++;
      return true;
   }

   void RecordFill(ulong ord, ulong pos)
   {
      int idx = m_fillCount % SC_MAX_FILL_MAP;
      m_fillOrd[idx] = ord; m_fillPos[idx] = pos; m_fillCount++;
   }

   ulong FillPosForOrder(ulong ord)
   {
      int n = MathMin(m_fillCount, SC_MAX_FILL_MAP);
      for(int k = 0; k < n; k++)
      {
         int i = (m_fillCount - 1 - k) % SC_MAX_FILL_MAP;
         if(i < 0) i += SC_MAX_FILL_MAP;
         if(m_fillOrd[i] == ord) return m_fillPos[i];
      }
      return 0;
   }

   double OrderRiskFromStops(double vol, double openPrice, double slPrice)
   {
      double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
      double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
      if(tickSize <= 0 || tickValue <= 0 || slPrice <= 0) return 0;
      double dist = MathAbs(openPrice - slPrice);
      return vol * (dist / tickSize) * tickValue;
   }

   // Total OPEN risk cap (open positions + the candidate trade). Pending stop orders are
   // governed by the engine slot tables (UBS 6 slots / Hoggy queue), like the reference EA.
   bool RiskBudgetOk(double riskMoney, double maxTotalRiskPct, double openRiskMoney, double equity)
   {
      if(maxTotalRiskPct <= 0) return true;
      if(equity <= 0) return false;
      double total = openRiskMoney + riskMoney;
      return (100.0 * total / equity) <= maxTotalRiskPct + 1e-9;
   }

   //--- Hoggy helpers -------------------------------------------------
   bool HoggyIsPivot(int sIdx, int bar)
   {
      int nOlder = m_hslots[sIdx].i0;
      int nNewer = m_hslots[sIdx].i1;
      bool lookHigh = (m_hslots[sIdx].dir > 0);
      if(Bars(_Symbol, PERIOD_H1) < bar + nOlder + 2) return false;
      double val = lookHigh ? iHigh(_Symbol, PERIOD_H1, bar) : iLow(_Symbol, PERIOD_H1, bar);
      if(val <= 0.0) return false;
      for(int k = MathMax(1, bar - nNewer); k <= bar - 1; k++)
      {
         double c = lookHigh ? iHigh(_Symbol, PERIOD_H1, k) : iLow(_Symbol, PERIOD_H1, k);
         if(lookHigh ? (c >= val) : (c <= val)) return false;
      }
      for(int k = bar + 1; k <= bar + nOlder; k++)
      {
         double c = lookHigh ? iHigh(_Symbol, PERIOD_H1, k) : iLow(_Symbol, PERIOD_H1, k);
         if(lookHigh ? (c > val) : (c < val)) return false;
      }
      return true;
   }

   void HoggyEnqueue(int slotIdx, double rawLvl, long itemBarIdx)
   {
      for(int k = 0; k < m_hqCount; k++)
         if(m_hq[k].state != 3 && m_hq[k].slot == slotIdx && m_hq[k].barIdx == itemBarIdx) return;
      int dst = -1;
      for(int k = 0; k < m_hqCount; k++)
         if(m_hq[k].state == 3) { dst = k; break; }
      if(dst < 0)
      {
         if(m_hqCount >= SC_HOGGY_QUEUE) return;
         dst = m_hqCount++;
      }
      double entry = MathRound(rawLvl * (1.0 - (double)m_hslots[slotIdx].dir * m_hslots[slotIdx].f0) * 100.0) / 100.0;
      m_hq[dst].state = 0;
      m_hq[dst].slot = slotIdx;
      m_hq[dst].rawLvl = rawLvl;
      m_hq[dst].entry = entry;
      m_hq[dst].barIdx = itemBarIdx;
      m_hq[dst].ticket = 0;
      m_hq[dst].setupTime = 0;
      m_hq[dst].cooldownUntil = 0;
      m_hq[dst].movedAway = false;
      m_hq[dst].crossedRaw = false;
   }

   bool ClosedMoveOver1Pt(ulong posId, double dir, datetime now)
   {
      if(posId == 0) return false;
      if(!HistorySelectByPosition((long)posId))
      {
         if(!HistorySelect(now - 30 * 86400, now + 60)) return false;
      }
      double entryPx = 0.0, exitPx = 0.0;
      int tot = HistoryDealsTotal();
      for(int di = 0; di < tot; di++)
      {
         ulong dtk = HistoryDealGetTicket(di);
         if(dtk == 0) continue;
         if((ulong)HistoryDealGetInteger(dtk, DEAL_POSITION_ID) != posId) continue;
         long de = HistoryDealGetInteger(dtk, DEAL_ENTRY);
         if(de == DEAL_ENTRY_IN) entryPx = HistoryDealGetDouble(dtk, DEAL_PRICE);
         else if(de == DEAL_ENTRY_OUT || de == DEAL_ENTRY_INOUT) exitPx = HistoryDealGetDouble(dtk, DEAL_PRICE);
      }
      return (entryPx > 0.0 && exitPx > 0.0 && (exitPx - entryPx) * dir > 1.0);
   }

   void HoggyTrail(double bid, double ask, int digits)
   {
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         ulong tk = PositionGetTicket(i);
         if(tk == 0) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
         string cm = PositionGetString(POSITION_COMMENT);
         int s = ParseTag(cm, "HOG");
         if(s < 0 || s >= SC_HOGGY_SLOTS) continue;
         bool isBuy = ((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
         double dir = isBuy ? 1.0 : -1.0;
         double open = PositionGetDouble(POSITION_PRICE_OPEN);
         double curSL = PositionGetDouble(POSITION_SL);
         double curTP = PositionGetDouble(POSITION_TP);
         double curPx = isBuy ? bid : ask;
         double move = (curPx - open) * dir;
         if(move >= 1.0 - 1e-9)
         {
            double lockMove = MathMax(0.5 * move, move - open * (m_hslots[s].f3 / 100.0));
            double candSL = NormalizeDouble(open + dir * lockMove, digits);
            if(curSL <= 0.0 || (candSL - curSL) * dir > 1e-9)
               m_exec.ModifyPosition(tk, candSL, curTP);
         }
      }
   }

   void HoggyReconcilePending()
   {
      for(int i = OrdersTotal() - 1; i >= 0; i--)
      {
         ulong tk = OrderGetTicket(i);
         if(tk == 0) continue;
         if(OrderGetInteger(ORDER_MAGIC) != m_magic) continue;
         if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
         long ot = OrderGetInteger(ORDER_TYPE);
         if(ot != ORDER_TYPE_BUY_STOP && ot != ORDER_TYPE_SELL_STOP) continue;
         string cm = OrderGetString(ORDER_COMMENT);
         int s = ParseTag(cm, "HOG");
         if(s < 0 || s >= SC_HOGGY_SLOTS) continue;
         bool known = false;
         for(int k = 0; k < m_hqCount; k++)
            if(m_hq[k].state == 1 && m_hq[k].ticket == tk) { known = true; break; }
         if(known) continue;
         if(m_hqCount >= SC_HOGGY_QUEUE) continue;
         int dst = m_hqCount++;
         double p = OrderGetDouble(ORDER_PRICE_OPEN);
         m_hq[dst].state = 1;
         m_hq[dst].slot = s;
         m_hq[dst].rawLvl = p;
         m_hq[dst].entry = p;
         m_hq[dst].barIdx = 0;
         m_hq[dst].ticket = tk;
         m_hq[dst].setupTime = (datetime)OrderGetInteger(ORDER_TIME_SETUP);
         m_hq[dst].cooldownUntil = 0;
         m_hq[dst].movedAway = false;
         m_hq[dst].crossedRaw = false;
         double r = OrderRiskFromStops(OrderGetDouble(ORDER_VOLUME_CURRENT), p, OrderGetDouble(ORDER_SL));
         AddPendingRisk(tk, r, TagOf("HOG", s));
      }
   }

   void HoggyInit(double bid, double ask, datetime now)
   {
      m_hoggyInit = true;
      m_hoggyBarCounter = 100000;
      datetime h1Bar = iTime(_Symbol, PERIOD_H1, 0);
      m_hoggyLastH1Bar = h1Bar;
      for(int s = 0; s < SC_HOGGY_SLOTS; s++)
      {
         bool lookHigh = (m_hslots[s].dir > 0);
         for(int b = m_hslots[s].i2; b >= m_hslots[s].i1 + 1; b--)
         {
            if(!HoggyIsPivot(s, b)) continue;
            double lvl = lookHigh ? iHigh(_Symbol, PERIOD_H1, b) : iLow(_Symbol, PERIOD_H1, b);
            bool broken = false;
            for(int c = b - m_hslots[s].i1 - 1; c >= 0; c--)
            {
               double v = lookHigh ? iHigh(_Symbol, PERIOD_H1, c) : iLow(_Symbol, PERIOD_H1, c);
               if(lookHigh ? (v > lvl) : (v < lvl)) { broken = true; break; }
            }
            if(!broken) HoggyEnqueue(s, lvl, m_hoggyBarCounter - b);
         }
      }
      HoggyReconcilePending();
      m_hoggyPrevBid = bid;
      m_hoggyPrevAsk = ask;
      m_hoggyPrevTickTime = now;
   }

   void HoggyTick(datetime now, bool allowEntries, double riskPct, double maxTotalRiskPct, double openRiskMoney, double equity)
   {
      double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      if(bid <= 0.0 || ask <= 0.0) return;
      int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);

      // 1. every-tick trailing on open Hoggy positions
      HoggyTrail(bid, ask, digits);

      // 2. init backfill / new H1 bar pivot enqueue
      datetime h1Bar = iTime(_Symbol, PERIOD_H1, 0);
      if(h1Bar <= 0) return;
      if(!m_hoggyInit)
      {
         HoggyInit(bid, ask, now);
         return;
      }
      if(h1Bar != m_hoggyLastH1Bar)
      {
         m_hoggyLastH1Bar = h1Bar;
         m_hoggyBarCounter++;
         for(int s = 0; s < SC_HOGGY_SLOTS; s++)
         {
            int b = m_hslots[s].i1 + 1;
            if(HoggyIsPivot(s, b))
            {
               double lvl = (m_hslots[s].dir > 0) ? iHigh(_Symbol, PERIOD_H1, b) : iLow(_Symbol, PERIOD_H1, b);
               HoggyEnqueue(s, lvl, m_hoggyBarCounter - b);
            }
         }
         for(int k = 0; k < m_hqCount; k++)
         {
            if(m_hq[k].state == 0)
            {
               int s = m_hq[k].slot;
               if((m_hoggyBarCounter - m_hq[k].barIdx) > m_hslots[s].i2) m_hq[k].state = 3;
            }
         }
      }

      MqlDateTime dt;
      TimeToStruct(now, dt);
      bool canPlace = (allowEntries && IsTradeSessionOpenNow(now) && SpreadBelowMax());

      // 3. queue state machine
      for(int k = 0; k < m_hqCount; k++)
      {
         int st = m_hq[k].state;
         if(st == 3) continue;
         int s = m_hq[k].slot;
         bool isBuy = (m_hslots[s].dir > 0);
         double dir = isBuy ? 1.0 : -1.0;
         int i4Sec = m_hslots[s].i4;

         if(st == 1)
         {
            ulong tk = m_hq[k].ticket;
            datetime alignedCd = (datetime)((((long)now / i4Sec) + 1) * i4Sec);
            if(OrderSelect(tk))
            {
               bool expTimeHit = ((long)(now - m_hq[k].setupTime) >= (long)m_hslots[s].i3 * 3600);
               bool friLate = (dt.day_of_week == 5 && dt.hour >= 22);
               if(expTimeHit || friLate)
               {
                  if(IsTradeSessionOpenNow(now) && m_exec.CancelOrder(tk))
                  {
                     RemovePendingRisk(tk);
                     m_hq[k].state = 0;
                     m_hq[k].cooldownUntil = alignedCd;
                  }
               }
               continue;
            }

            // order disappeared -> check fill
            ulong posTk = 0;
            if(PositionSelectByTicket(tk)) posTk = tk;
            else
            {
               ulong mapped = FillPosForOrder(tk);
               if(mapped != 0 && PositionSelectByTicket(mapped)) posTk = mapped;
               else
               {
                  for(int pi = PositionsTotal() - 1; pi >= 0; pi--)
                  {
                     ulong ptk = PositionGetTicket(pi);
                     if(ptk == 0) continue;
                     if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;
                     if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
                     if(ParseTag(PositionGetString(POSITION_COMMENT), "HOG") != s) continue;
                     bool claimed = false;
                     for(int q = 0; q < m_hqCount; q++)
                        if(q != k && m_hq[q].state == 2 && m_hq[q].ticket == ptk) { claimed = true; break; }
                     if(!claimed) { posTk = ptk; break; }
                  }
               }
            }
            if(posTk != 0)
            {
               double nRisk = 0.0; string nTag = "";
               bool freshRisk = TakePendingRisk(tk, nRisk, nTag);
               if(freshRisk)
               {
                  RecordFill(tk, posTk);
                  QueueNotify(posTk, nRisk, nTag);
               }
               m_hq[k].ticket = posTk;
               m_hq[k].state = 2;
               if(isBuy ? (bid > m_hq[k].rawLvl) : (bid < m_hq[k].rawLvl)) m_hq[k].crossedRaw = true;
            }
            else
            {
               RemovePendingRisk(tk);
               bool wasFilled = false;
               if(HistoryOrderSelect(tk))
                  wasFilled = (HistoryOrderGetInteger(tk, ORDER_STATE) == ORDER_STATE_FILLED);
               if(wasFilled)
               {
                  if(isBuy ? (bid > m_hq[k].rawLvl) : (bid < m_hq[k].rawLvl)) m_hq[k].crossedRaw = true;
                  if(m_hq[k].crossedRaw || ClosedMoveOver1Pt(tk, dir, now)) m_hq[k].state = 3;
                  else { m_hq[k].state = 0; m_hq[k].cooldownUntil = alignedCd; }
               }
               else
               {
                  m_hq[k].state = 0;
                  m_hq[k].cooldownUntil = alignedCd;
               }
            }
            continue;
         }

         if(st == 2)
         {
            ulong tk = m_hq[k].ticket;
            if(PositionSelectByTicket(tk))
            {
               if(isBuy ? (bid > m_hq[k].rawLvl) : (bid < m_hq[k].rawLvl)) m_hq[k].crossedRaw = true;
            }
            else
            {
               bool retire = m_hq[k].crossedRaw || ClosedMoveOver1Pt(tk, dir, now);
               if(retire) m_hq[k].state = 3;
               else
               {
                  m_hq[k].state = 0;
                  m_hq[k].cooldownUntil = (datetime)((((long)now / i4Sec) + 1) * i4Sec);
               }
            }
            continue;
         }

         // st == 0: waiting
         if(isBuy ? (bid > m_hq[k].rawLvl) : (bid < m_hq[k].rawLvl)) { m_hq[k].state = 3; continue; }
         if(!canPlace) continue;
         if(now < m_hq[k].cooldownUntil) continue;
         if(dt.day_of_week == 5 && dt.hour > 21) continue;

         double entry = NormalizeDouble(m_hq[k].entry, digits);
         double mkt = isBuy ? ask : bid;
         double gap = (entry - mkt) * dir;
         if(gap <= 0.0) continue;
         if(gap > 6.75) { m_hq[k].movedAway = true; continue; }
         double prevMkt = isBuy ? m_hoggyPrevAsk : m_hoggyPrevBid;
         double prevGap = (entry - prevMkt) * dir;
         bool crossedIn = (m_hq[k].movedAway && m_hoggyPrevAsk > 0.0 && prevGap > 6.75);
         bool newI4Bar = (m_hoggyPrevTickTime > 0 && ((long)now / i4Sec) != ((long)m_hoggyPrevTickTime / i4Sec));
         if(!crossedIn && !newI4Bar) continue;

         double sl = NormalizeDouble(entry - dir * m_hslots[s].f1, digits);
         double tp = NormalizeDouble(entry + dir * m_hslots[s].f2, digits);
         double riskMoney = 0.0;
         int sigDir = isBuy ? 1 : -1;
         double lot = m_risk.CalcLot(sigDir, entry, sl, riskPct, riskMoney);
         if(lot <= 0) continue;
         if(!RiskBudgetOk(riskMoney, maxTotalRiskPct, openRiskMoney, equity)) continue;
         string tag = TagOf("HOG", s);
         ulong ord = m_exec.PlaceStop(sigDir, lot, entry, sl, tp, tag);
         if(ord != 0)
         {
            m_hq[k].ticket = ord;
            m_hq[k].setupTime = now;
            m_hq[k].state = 1;
            AddPendingRisk(ord, riskMoney, tag);
         }
      }

      m_hoggyPrevBid = bid;
      m_hoggyPrevAsk = ask;
      m_hoggyPrevTickTime = now;
   }

   //--- UBS helpers ---------------------------------------------------
   void InitNfpDates()
   {
      if(m_nfpCount > 0) return;
      const string raw =
         "2020.01.10 2020.02.07 2020.03.06 2020.04.03 2020.05.08 2020.06.05 2020.07.02 2020.08.07 2020.09.04 2020.10.02 2020.11.06 2020.12.04 "
         "2021.01.08 2021.02.05 2021.03.05 2021.05.07 2021.06.04 2021.07.02 2021.08.06 2021.09.03 2021.10.08 2021.11.05 2021.12.03 "
         "2022.01.07 2022.02.04 2022.03.04 2022.04.01 2022.05.06 2022.06.03 2022.07.08 2022.08.05 2022.09.02 2022.10.07 2022.11.04 2022.12.02 "
         "2023.01.06 2023.02.03 2023.03.10 2023.05.05 2023.06.02 2023.07.07 2023.08.04 2023.09.01 2023.10.06 2023.11.03 2023.12.08 "
         "2024.01.05 2024.02.02 2024.03.08 2024.04.05 2024.05.03 2024.06.07 2024.07.05 2024.08.02 2024.09.06 2024.10.04 2024.11.01 2024.12.06 "
         "2025.01.10 2025.02.07 2025.03.07 2025.04.04 2025.05.02 2025.06.06 2025.07.03 2025.08.01 2025.09.05 2025.10.03 2025.11.07 2025.12.16 "
         "2026.01.09 2026.02.06 2026.03.06 2026.05.08 2026.06.05 2026.07.02 2026.08.07 2026.09.04 2026.10.02";
      string parts[];
      int n = StringSplit(raw, ' ', parts);
      m_nfpCount = 0;
      for(int i = 0; i < n && i < 128; i++)
      {
         datetime t = StringToTime(parts[i] + " 00:00");
         if(t > 0) { m_nfpDates[m_nfpCount] = t; m_nfpCount++; }
      }
   }

   bool IsNfpDay(datetime t)
   {
      InitNfpDates();
      MqlDateTime dt;
      if(!TimeToStruct(t, dt)) return false;
      datetime dayStart = (datetime)((long)(t / 86400) * 86400);
      if(dayStart <= D'2026.10.02')
      {
         for(int i = 0; i < m_nfpCount; i++)
            if(m_nfpDates[i] == dayStart) return true;
         return false;
      }
      return (dt.day_of_week == 5 && dt.day < 8);
   }

   double UbsDailyScale(datetime posOpenTime)
   {
      datetime dayStart = (datetime)((long)(posOpenTime / 86400) * 86400);
      if(dayStart == m_ubsScaleDay && m_ubsScaleDay > 0) return m_ubsScaleVal;
      double scale = 1.0;
      int sh = iBarShift(_Symbol, PERIOD_D1, dayStart, false);
      if(sh >= 0)
      {
         datetime barT = iTime(_Symbol, PERIOD_D1, sh);
         int startBar = sh + ((dayStart <= barT) ? 1 : 0);
         double ranges[];
         ArrayResize(ranges, 60);
         int cnt = 0;
         for(int k = 0; k < 60; k++)
         {
            double h = iHigh(_Symbol, PERIOD_D1, startBar + k);
            double l = iLow(_Symbol, PERIOD_D1, startBar + k);
            if(h <= 0.0 || l <= 0.0) break;
            ranges[cnt++] = h - l;
         }
         if(cnt >= 20)
         {
            double prevRange = ranges[0];
            ArrayResize(ranges, cnt);
            ArraySort(ranges);
            double med = ((cnt & 1) != 0) ? ranges[cnt / 2] : (0.5 * (ranges[cnt / 2 - 1] + ranges[cnt / 2]));
            if(med > 0.0) scale = MathMax(0.5, MathMin(2.0, prevRange / med));
         }
      }
      m_ubsScaleDay = dayStart;
      m_ubsScaleVal = scale;
      return scale;
   }

   double UbsFindPivot(bool lookHigh, double refBid, ENUM_TIMEFRAMES tf, int maxBars)
   {
      if(Bars(_Symbol, tf) < maxBars + 22) return -1.0;
      for(int b = 2; b <= maxBars; b++)
      {
         double val = lookHigh ? iHigh(_Symbol, tf, b) : iLow(_Symbol, tf, b);
         double adj = lookHigh ? iHigh(_Symbol, tf, b - 1) : iLow(_Symbol, tf, b - 1);
         if(lookHigh ? (val <= adj) : (val >= adj)) continue;

         bool ok = true;
         for(int k = b + 1; k <= b + 20; k++)
         {
            double w = lookHigh ? iHigh(_Symbol, tf, k) : iLow(_Symbol, tf, k);
            if(lookHigh ? (w >= val) : (w <= val)) { ok = false; break; }
         }
         if(!ok) continue;
         for(int k = 0; k < b; k++)
         {
            double c = lookHigh ? iHigh(_Symbol, tf, k) : iLow(_Symbol, tf, k);
            if(lookHigh ? (c > val + 1e-9) : (c < val - 1e-9)) { ok = false; break; }
         }
         if(!ok) continue;

         double gap = lookHigh ? (val - refBid) : (refBid - val);
         if(gap < 20.0 - 1e-9) return -1.0;
         return val;
      }
      return -1.0;
   }

   void UbsReconcile()
   {
      m_ubsInitDone = true;
      for(int i = 0; i < 6; i++) { m_ubsPend[i] = 0; m_ubsPendPrice[i] = 0.0; m_ubsPendSetup[i] = 0; }
      for(int g = 0; g < SC_UBS_GROUPS; g++) m_ubsManaged[g] = 0;
      for(int i = OrdersTotal() - 1; i >= 0; i--)
      {
         ulong tk = OrderGetTicket(i);
         if(tk == 0) continue;
         if(OrderGetInteger(ORDER_MAGIC) != m_magic) continue;
         if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
         string cm = OrderGetString(ORDER_COMMENT);
         int grp = ParseTag(cm, "UBS");
         if(grp < 0 || grp >= SC_UBS_GROUPS) continue;
         long ot = OrderGetInteger(ORDER_TYPE);
         int side = (ot == ORDER_TYPE_BUY_STOP || ot == ORDER_TYPE_BUY_LIMIT) ? 0 : 1;
         int slot = grp * 2 + side;
         double p = OrderGetDouble(ORDER_PRICE_OPEN);
         m_ubsPend[slot] = tk;
         m_ubsPendPrice[slot] = p;
         m_ubsPendSetup[slot] = (datetime)OrderGetInteger(ORDER_TIME_SETUP);
         double r = OrderRiskFromStops(OrderGetDouble(ORDER_VOLUME_CURRENT), p, OrderGetDouble(ORDER_SL));
         AddPendingRisk(tk, r, TagOf("UBS", grp));
      }
   }

   void UbsManagePositions(double bid, double ask, int digits)
   {
      ulong tks[64];
      int cnt = 0;
      for(int i = PositionsTotal() - 1; i >= 0 && cnt < 64; i--)
      {
         ulong tk = PositionGetTicket(i);
         if(tk == 0) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
         int grp = ParseTag(PositionGetString(POSITION_COMMENT), "UBS");
         if(grp < 0) continue;
         tks[cnt++] = tk;
      }
      for(int i = 0; i < cnt; i++)
      {
         ulong tk = tks[i];
         if(!PositionSelectByTicket(tk)) continue;
         int grp = ParseTag(PositionGetString(POSITION_COMMENT), "UBS");
         if(grp < 0 || grp >= SC_UBS_GROUPS) continue;
         bool isBuy = ((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
         double open = PositionGetDouble(POSITION_PRICE_OPEN);
         double curSL = PositionGetDouble(POSITION_SL);
         double curTP = PositionGetDouble(POSITION_TP);
         datetime openT = (datetime)PositionGetInteger(POSITION_TIME);

         // first-seen SL floor vs market
         if(m_ubsManaged[grp] != tk)
         {
            m_ubsManaged[grp] = tk;
            bool needInitSL = (curSL <= 0.0) || (isBuy ? (curSL < bid - 3.0) : (curSL > ask + 3.0));
            if(needInitSL)
            {
               double initSL = NormalizeDouble(isBuy ? (bid - 3.0) : (ask + 3.0), digits);
               if(m_exec.ModifyPosition(tk, initSL, curTP)) curSL = initSL;
            }
         }

         // emergency exit at 3.0 adverse
         if(isBuy ? (bid <= open - 3.0 + 1e-9) : (ask >= open + 3.0 - 1e-9))
         {
            m_exec.ClosePosition(tk, "ubs-stop");
            continue;
         }

         // trail at +0.8 profit
         double profit = isBuy ? (bid - open) : (open - ask);
         if(profit >= 0.8 - 1e-9)
         {
            double scale = m_ubsScaleTrail[grp] ? UbsDailyScale(openT) : 1.0;
            double candSL = NormalizeDouble(isBuy ? (bid - 0.8 * scale) : (ask + 0.8 * scale), digits);
            bool better = (curSL <= 0.0) || (isBuy ? (candSL > curSL + 0.004 - 1e-9) : (candSL < curSL - 0.004 + 1e-9));
            if(better) m_exec.ModifyPosition(tk, candSL, curTP);
         }
      }
   }

   void UbsFlattenAll()
   {
      for(int s = 0; s < 6; s++)
      {
         if(m_ubsPend[s] != 0)
         {
            if(m_exec.CancelOrder(m_ubsPend[s])) RemovePendingRisk(m_ubsPend[s]);
            m_ubsPend[s] = 0;
         }
      }
      // sweep any leftover UBS pending orders by tag
      for(int i = OrdersTotal() - 1; i >= 0; i--)
      {
         ulong tk = OrderGetTicket(i);
         if(tk == 0) continue;
         if(OrderGetInteger(ORDER_MAGIC) != m_magic) continue;
         if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
         if(ParseTag(OrderGetString(ORDER_COMMENT), "UBS") < 0) continue;
         if(m_exec.CancelOrder(tk)) RemovePendingRisk(tk);
      }
      ulong tks[64];
      int cnt = 0;
      for(int i = PositionsTotal() - 1; i >= 0 && cnt < 64; i--)
      {
         ulong tk = PositionGetTicket(i);
         if(tk == 0) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
         if(ParseTag(PositionGetString(POSITION_COMMENT), "UBS") < 0) continue;
         tks[cnt++] = tk;
      }
      for(int i = 0; i < cnt; i++) m_exec.ClosePosition(tks[i], "ubs-nfp");
   }

   void UbsTick(datetime now, bool allowEntries, double riskPct, double maxTotalRiskPct, double openRiskMoney, double equity)
   {
      if(((long)now % 86400) < 3720) return;   // 01:02 server daily gate
      double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      if(bid <= 0.0 || ask <= 0.0) return;
      int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
      if(!m_ubsInitDone) UbsReconcile();

      // NFP Friday [14:40:00, 16:00:00] server: flatten UBS pending + open
      int todSec = (int)((long)now % 86400);
      datetime dayStart = (datetime)((long)(now / 86400) * 86400);
      if(todSec >= 52800 && todSec <= 57600 && IsNfpDay(now))
      {
         if(m_ubsNfpDoneDay != dayStart)
         {
            m_ubsNfpDoneDay = dayStart;
            UbsFlattenAll();
         }
         return;
      }
      if(m_ubsNfpDoneDay != 0)
      {
         m_ubsNfpDoneDay = 0;
         m_ubsForceRescan = true;
      }

      UbsManagePositions(bid, ask, digits);

      // reconcile tracked pending orders: filled -> register risk via fill notification
      for(int slot = 0; slot < 6; slot++)
      {
         ulong ptkOrd = m_ubsPend[slot];
         if(ptkOrd == 0) continue;
         if(OrderSelect(ptkOrd)) continue;
         bool filled = false;
         if(HistoryOrderSelect(ptkOrd))
            filled = (HistoryOrderGetInteger(ptkOrd, ORDER_STATE) == ORDER_STATE_FILLED);
         double nRisk = 0.0; string nTag = "";
         bool freshRisk = TakePendingRisk(ptkOrd, nRisk, nTag);
         if(filled && freshRisk)
         {
            int grp = slot / 2;
            ulong posTk = 0;
            for(int pi = PositionsTotal() - 1; pi >= 0; pi--)
            {
               ulong t = PositionGetTicket(pi);
               if(t == 0) continue;
               if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;
               if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
               if(ParseTag(PositionGetString(POSITION_COMMENT), "UBS") != grp) continue;
               posTk = t; break;
            }
            if(posTk != 0)
            {
               RecordFill(ptkOrd, posTk);
               QueueNotify(posTk, nRisk, nTag);
            }
         }
         m_ubsPend[slot] = 0;
      }

      // expire tracked pending orders (>= 205h)
      for(int slot = 0; slot < 6; slot++)
      {
         ulong tk = m_ubsPend[slot];
         if(tk == 0) continue;
         if(!OrderSelect(tk)) { m_ubsPend[slot] = 0; continue; }
         if((long)(now - m_ubsPendSetup[slot]) >= 738000)
         {
            if(m_exec.CancelOrder(tk)) { RemovePendingRisk(tk); m_ubsPend[slot] = 0; }
         }
      }

      // 5-minute scan gate
      long m5Bucket = (long)now / 300;
      bool m5Due = (m5Bucket != m_ubsLastM5Bucket) || m_ubsForceRescan;
      m_ubsLastM5Bucket = m5Bucket;
      if(!m5Due) return;
      m_ubsForceRescan = false;

      if(!allowEntries || !IsTradeSessionOpenNow(now) || !SpreadBelowMax()) return;

      bool grpHasOpen[SC_UBS_GROUPS];
      for(int g = 0; g < SC_UBS_GROUPS; g++) grpHasOpen[g] = false;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         ulong tk = PositionGetTicket(i);
         if(tk == 0) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
         int grp = ParseTag(PositionGetString(POSITION_COMMENT), "UBS");
         if(grp >= 0 && grp < SC_UBS_GROUPS) grpHasOpen[grp] = true;
      }

      double h1PivBuy = -2.0, h1PivSell = -2.0;
      for(int grp = 0; grp < SC_UBS_GROUPS; grp++)
      {
         if(grpHasOpen[grp]) continue;
         double pivBuy = -1.0, pivSell = -1.0;
         if(grp == 0 || grp == 1)
         {
            if(h1PivBuy < -1.5)
            {
               h1PivBuy  = UbsFindPivot(true, bid, PERIOD_H1, m_ubsMaxBars[grp]);
               h1PivSell = UbsFindPivot(false, bid, PERIOD_H1, m_ubsMaxBars[grp]);
            }
            pivBuy = h1PivBuy;
            pivSell = h1PivSell;
         }
         else
         {
            pivBuy  = UbsFindPivot(true, bid, m_ubsTf[grp], m_ubsMaxBars[grp]);
            pivSell = UbsFindPivot(false, bid, m_ubsTf[grp], m_ubsMaxBars[grp]);
         }
         double offset = m_ubsOffset[grp];
         for(int d = 0; d < 2; d++)
         {
            bool isBuy = (d == 0);
            double piv = isBuy ? pivBuy : pivSell;
            if(piv <= 0.0) continue;
            int slot = grp * 2 + d;
            double entry = NormalizeDouble(piv + (isBuy ? -offset : offset), digits);
            if(m_ubsPend[slot] != 0)
            {
               if(MathAbs(m_ubsPendPrice[slot] - entry) < 0.005) continue;
               if(!m_exec.CancelOrder(m_ubsPend[slot])) continue;
               RemovePendingRisk(m_ubsPend[slot]);
               m_ubsPend[slot] = 0;
            }
            double sl = NormalizeDouble(entry + (isBuy ? -3.0 : 3.0), digits);
            double tp = NormalizeDouble(entry + (isBuy ? 10.0 : -10.0), digits);
            double riskMoney = 0.0;
            int sigDir = isBuy ? 1 : -1;
            double lot = m_risk.CalcLot(sigDir, entry, sl, riskPct, riskMoney);
            if(lot <= 0) continue;
            if(!RiskBudgetOk(riskMoney, maxTotalRiskPct, openRiskMoney, equity)) continue;
            string tag = TagOf("UBS", grp);
            ulong ord = m_exec.PlaceStop(sigDir, lot, entry, sl, tp, tag);
            if(ord != 0)
            {
               m_ubsPend[slot] = ord;
               m_ubsPendPrice[slot] = entry;
               m_ubsPendSetup[slot] = now;
               AddPendingRisk(ord, riskMoney, tag);
            }
         }
      }
   }

public:
   CScalpEngine()
   {
      m_magic = 0; m_prefix = "Forge"; m_useHoggy = false; m_useUbs = false;
      m_exec = NULL; m_risk = NULL; m_maxSpreadPts = 300.0;
      m_fillCount = 0; m_notifyCount = 0; m_notifyHead = 0;
      m_hqCount = 0; m_hoggyInit = false; m_hoggyBarCounter = 100000;
      m_hoggyLastH1Bar = 0; m_hoggyPrevBid = 0; m_hoggyPrevAsk = 0; m_hoggyPrevTickTime = 0;
      m_ubsScaleDay = 0; m_ubsScaleVal = 1.0; m_ubsNfpDoneDay = 0;
      m_ubsLastM5Bucket = -1; m_ubsForceRescan = false; m_ubsInitDone = false;
      m_nfpCount = 0;
      for(int i = 0; i < SC_MAX_PEND_RISK; i++) { m_pendTk[i] = 0; m_pendRisk[i] = 0; m_pendTag[i] = ""; }
      for(int i = 0; i < SC_MAX_FILL_MAP; i++) { m_fillOrd[i] = 0; m_fillPos[i] = 0; }
      for(int i = 0; i < SC_MAX_NOTIFY; i++) { m_notifyPos[i] = 0; m_notifyRisk[i] = 0; m_notifyTag[i] = ""; }
      for(int i = 0; i < 6; i++) { m_ubsPend[i] = 0; m_ubsPendPrice[i] = 0; m_ubsPendSetup[i] = 0; }
      for(int g = 0; g < SC_UBS_GROUPS; g++)
      {
         m_ubsTf[g] = PERIOD_H1; m_ubsMaxBars[g] = 50; m_ubsOffset[g] = 1.0; m_ubsScaleTrail[g] = false;
         m_ubsManaged[g] = 0;
      }
   }

   void Init(long magic, int slippage, string prefix, CExecutionEngine *exec, CRiskSizer *risk,
             bool useHoggy, bool useUbs)
   {
      m_magic = magic; m_prefix = prefix; m_useHoggy = useHoggy; m_useUbs = useUbs;
      m_exec = exec; m_risk = risk;
      m_maxSpreadPts = 300.0;   // scalper spread cap (matches reference engine)

      //--- Hoggy slot table (10 slots: 5 buy pivots, 5 sell pivots)
      SHoggySlotCfg hs[SC_HOGGY_SLOTS] = {
         {  1, 0.0006259, 1.9, 15.0, 20, 12, 136, 15, 900, 0.0415 },
         {  1, 0.0005007, 2.0, 15.0, 20, 18, 127, 20, 300, 0.0332 },
         {  1, 0.0005665, 2.2, 14.0, 25, 18, 221, 55, 900, 0.0306 },
         {  1, 0.0004576, 2.2, 21.0,  8, 18, 105, 30, 900, 0.0306 },
         {  1, 0.0005388, 2.3, 14.0, 20, 18, 135, 60, 900, 0.0300 },
         { -1, 0.0006390, 1.8, 16.0, 20, 16, 169, 20, 300, 0.0337 },
         { -1, 0.0005158, 2.0, 14.0, 25, 16, 111, 30, 900, 0.0306 },
         { -1, 0.0005356, 2.1, 13.0, 10, 12, 260, 15, 900, 0.0425 },
         { -1, 0.0006350, 1.8, 16.0, 20, 22, 169, 60, 900, 0.0300 },
         { -1, 0.0005158, 2.0, 14.0, 25, 16, 111, 55, 900, 0.0306 }
      };
      for(int i = 0; i < SC_HOGGY_SLOTS; i++) m_hslots[i] = hs[i];
      for(int i = 0; i < SC_HOGGY_QUEUE; i++)
      {
         m_hq[i].state = 3; m_hq[i].slot = 0; m_hq[i].rawLvl = 0; m_hq[i].entry = 0; m_hq[i].barIdx = 0;
         m_hq[i].ticket = 0; m_hq[i].setupTime = 0; m_hq[i].cooldownUntil = 0;
         m_hq[i].movedAway = false; m_hq[i].crossedRaw = false;
      }
      m_hqCount = 0;

      //--- UBS groups (Scalp C Plus variant: 3 groups, scaled trail on H1 groups)
      m_ubsTf[0] = PERIOD_H1;  m_ubsMaxBars[0] = 50;  m_ubsOffset[0] = 2.0; m_ubsScaleTrail[0] = true;
      m_ubsTf[1] = PERIOD_H1;  m_ubsMaxBars[1] = 50;  m_ubsOffset[1] = 1.0; m_ubsScaleTrail[1] = true;
      m_ubsTf[2] = PERIOD_M30; m_ubsMaxBars[2] = 100; m_ubsOffset[2] = 1.0; m_ubsScaleTrail[2] = false;
   }

   bool Active() const { return (m_useHoggy || m_useUbs); }

   double PendingRisk()
   {
      double total = 0.0;
      for(int i = 0; i < SC_MAX_PEND_RISK; i++)
         if(m_pendTk[i] != 0) total += m_pendRisk[i];
      return total;
   }

   int PendingCount()
   {
      int c = 0;
      for(int i = 0; i < SC_MAX_PEND_RISK; i++) if(m_pendTk[i] != 0) c++;
      return c;
   }

   // Called from OnTradeTransaction when a deal-in arrives: match our pending order ticket.
   // Deferred fill notifications generated by the engines (call every tick and register risk).
   bool PopFillNotify(ulong &posId, double &risk, string &tag) { return PopNotify(posId, risk, tag); }

   bool HandleFill(ulong orderTicket, ulong posId, double &riskMoneyOut, string &tagOut)
   {
      if(!TakePendingRisk(orderTicket, riskMoneyOut, tagOut)) return false;
      RecordFill(orderTicket, posId);
      return true;
   }

   void OnFlatten()
   {
      for(int i = 0; i < SC_MAX_PEND_RISK; i++) { m_pendTk[i] = 0; m_pendRisk[i] = 0; m_pendTag[i] = ""; }
      for(int i = 0; i < 6; i++) m_ubsPend[i] = 0;
      for(int k = 0; k < m_hqCount; k++)
         if(m_hq[k].state == 1) { m_hq[k].state = 0; m_hq[k].ticket = 0; }
   }

   void OnTick(datetime now, bool allowEntries, double riskPct, double maxTotalRiskPct, double openRiskMoney, double equity)
   {
      if(m_useHoggy) HoggyTick(now, allowEntries, riskPct, maxTotalRiskPct, openRiskMoney, equity);
      if(m_useUbs)   UbsTick(now, allowEntries, riskPct, maxTotalRiskPct, openRiskMoney, equity);
   }
};

#endif
