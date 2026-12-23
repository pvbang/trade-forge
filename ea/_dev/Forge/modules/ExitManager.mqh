//+------------------------------------------------------------------+
//| ExitManager.mqh — breakeven, ATR trail, partial TP, time exit    |
//+------------------------------------------------------------------+
#ifndef FORGE_EXIT_MQH
#define FORGE_EXIT_MQH

#include "Common.mqh"
#include "ExecutionEngine.mqh"

class CExitManager
{
private:
   ulong  m_ticket;
   int    m_dir;
   double m_entry;
   double m_initialRisk;     // price distance entry->initial SL
   double m_tp;
   double m_atrAtOpen;
   datetime m_openBarTime;
   datetime m_lastCloseTry;
   bool   m_hasPos;
   bool   m_partialDone;
   bool   m_beDone;
   // parameters
   double m_beTriggerR, m_beOffsetR;
   double m_trailStartR, m_trailAtrMult, m_trailTightenPts;
   double m_partialR, m_partialFrac;
   int    m_maxBars;
   ENUM_TIMEFRAMES m_tf;
   datetime m_lastTrailLock; // not used

public:
   CExitManager()
   {
      m_ticket=0; m_dir=0; m_entry=0; m_initialRisk=0; m_tp=0; m_atrAtOpen=0;
      m_openBarTime=0; m_lastCloseTry=0; m_hasPos=false; m_partialDone=false; m_beDone=false;
      m_beTriggerR=1.0; m_beOffsetR=0.0; m_trailStartR=1.5; m_trailAtrMult=2.0;
      m_trailTightenPts=0.5; m_partialR=0; m_partialFrac=0; m_maxBars=0;
      m_tf=PERIOD_M15;
   }

   void Init(ENUM_TIMEFRAMES tf, double beTriggerR, double beOffsetR, double trailStartR,
             double trailAtrMult, double trailTightenPoints, double partialR, double partialFrac,
             int maxBars)
   {
      m_tf=tf; m_beTriggerR=beTriggerR; m_beOffsetR=beOffsetR; m_trailStartR=trailStartR;
      m_trailAtrMult=trailAtrMult; m_trailTightenPts=trailTightenPoints; m_partialR=partialR;
      m_partialFrac=partialFrac; m_maxBars=maxBars;
   }

   void Register(ulong ticket, int dir, double entry, double sl, double tp, double atr, datetime barTime)
   {
      m_ticket = ticket; m_dir = dir; m_entry = entry; m_initialRisk = MathAbs(entry - sl);
      m_tp = tp; m_atrAtOpen = atr; m_openBarTime = barTime; m_hasPos = true;
      m_partialDone = false; m_beDone = false;
   }

   void Reset()
   {
      m_hasPos = false; m_ticket = 0; m_partialDone = false; m_beDone = false;
   }

   bool HasPosition() const { return m_hasPos; }
   ulong Ticket() const { return m_ticket; }
   double Entry() const { return m_entry; }
   double InitialRisk() const { return m_initialRisk; }
   int Dir() const { return m_dir; }

   // Verify tracked position still exists; if gone, reset. Re-attach if unknown position exists.
   bool Sync(long magic)
   {
      if(m_hasPos && PositionSelectByTicket(m_ticket)) return true;
      if(m_hasPos && !PositionSelectByTicket(m_ticket))
      {
         Reset();
      }
      // look for any position of this EA/symbol (restart recovery)
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         ulong tk = PositionGetTicket(i);
         if(tk == 0) continue;
         if(PositionGetInteger(POSITION_MAGIC) != magic) continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
         m_ticket = tk;
         m_dir = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? 1 : -1;
         m_entry = PositionGetDouble(POSITION_PRICE_OPEN);
         double sl = PositionGetDouble(POSITION_SL);
         double tp = PositionGetDouble(POSITION_TP);
         m_tp = tp;
         m_initialRisk = MathAbs(m_entry - sl);
         if(m_initialRisk <= 0) m_initialRisk = 1.0 * _Point;
         m_openBarTime = (datetime)PositionGetInteger(POSITION_TIME);
         m_lastCloseTry = 0;
         m_atrAtOpen = 0;
         m_hasPos = true;
         m_partialDone = false; m_beDone = false;
         return true;
      }
      return false;
   }

   // Called every tick. Returns true if position was closed by exit logic.
   bool Manage(CExecutionEngine &exec, long magic, double atrNow, datetime serverNow, double refPrice=0.0, bool doTrail=true)
   {
      if(!Sync(magic)) return false;
      if(!PositionSelectByTicket(m_ticket)) { Reset(); return false; }
      double sl = PositionGetDouble(POSITION_SL);
      double tp = PositionGetDouble(POSITION_TP);
      double price = PositionGetDouble(POSITION_PRICE_CURRENT);
      double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      double cur = (m_dir > 0) ? bid : ask;
      double risk = m_initialRisk;
      if(risk <= 0) { Reset(); return false; }
      double pxForR = (doTrail && refPrice > 0) ? refPrice : cur;
      double profitDist = (m_dir > 0) ? (pxForR - m_entry) : (m_entry - pxForR);
      double rMult = profitDist / risk;

      // Time exit
      if(m_maxBars > 0 && m_openBarTime > 0)
      {
         int barsHeld = (int)((serverNow - m_openBarTime) / PeriodSeconds(m_tf));
         if(barsHeld >= m_maxBars)
         {
            if(m_lastCloseTry != 0 && serverNow - m_lastCloseTry < 60) return false; // rate-limit failed closes (e.g. market closed)
            m_lastCloseTry = serverNow;
            PrintFormat("EXIT time-exit ticket=%I64u bars=%d r=%.2f", m_ticket, barsHeld, rMult);
            bool ok = exec.ClosePosition(m_ticket, "time");
            if(ok || !PositionSelectByTicket(m_ticket)) { Reset(); return true; }
            return false;
         }
      }
      // Partial TP
      if(m_partialR > 0 && m_partialFrac > 0 && !m_partialDone && rMult >= m_partialR)
      {
         double vol = PositionGetDouble(POSITION_VOLUME);
         if(exec.ClosePartial(m_ticket, vol * m_partialFrac))
         {
            m_partialDone = true;
            PrintFormat("EXIT partial ticket=%I64u frac=%.2f r=%.2f", m_ticket, m_partialFrac, rMult);
            if(!PositionSelectByTicket(m_ticket)) { Reset(); return true; }
         }
      }
      // Breakeven
      if(m_beTriggerR > 0 && rMult >= m_beTriggerR && !m_beDone)
      {
         double newSl = (m_dir > 0) ? (m_entry + m_beOffsetR * risk) : (m_entry - m_beOffsetR * risk);
         if((m_dir > 0 && newSl > sl) || (m_dir < 0 && (newSl < sl || sl == 0)))
         {
            if(exec.ModifyPosition(m_ticket, newSl, tp))
            {
               m_beDone = true;
               sl = newSl;
               PrintFormat("EXIT breakeven ticket=%I64u sl=%.2f r=%.2f", m_ticket, sl, rMult);
            }
         }
         else m_beDone = true;
      }
      // ATR trail
      if(doTrail && m_trailStartR > 0 && rMult >= m_trailStartR && atrNow > 0)
      {
         double ref = (refPrice > 0 ? refPrice : cur);
         double newSl = (m_dir > 0) ? (ref - m_trailAtrMult * atrNow) : (ref + m_trailAtrMult * atrNow);
         double tighten = m_trailTightenPts * _Point;
         bool better = (m_dir > 0) ? (newSl > sl + tighten) : (newSl < sl - tighten || sl == 0);
         if(better)
         {
            if(exec.ModifyPosition(m_ticket, newSl, tp))
            {
               sl = newSl;
            }
         }
      }
      return false;
   }
};

#endif
