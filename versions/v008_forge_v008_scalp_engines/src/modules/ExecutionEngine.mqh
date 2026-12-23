//+------------------------------------------------------------------+
//| ExecutionEngine.mqh — dynamic filling mode, retries, safe sizing |
//+------------------------------------------------------------------+
#ifndef FORGE_EXECUTION_MQH
#define FORGE_EXECUTION_MQH

#include <Trade\Trade.mqh>
#include <Trade\SymbolInfo.mqh>
#include "Common.mqh"

class CExecutionEngine
{
private:
   CTrade   m_trade;
   long     m_magic;
   ulong    m_filling;
   int      m_slippage;
   string   m_prefix;
   int      m_logCount;
   int      m_stopLogCount;

   ulong DetectFilling()
   {
      long mode = SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE);
      if((mode & SYMBOL_FILLING_IOC) != 0) return ORDER_FILLING_IOC;
      if((mode & SYMBOL_FILLING_FOK) != 0) return ORDER_FILLING_FOK;
      return ORDER_FILLING_RETURN;
   }

   bool IsRetryable(uint rc)
   {
      return (rc == TRADE_RETCODE_REQUOTE || rc == TRADE_RETCODE_PRICE_CHANGED ||
              rc == TRADE_RETCODE_PRICE_OFF || rc == TRADE_RETCODE_TIMEOUT ||
              rc == TRADE_RETCODE_CONNECTION || rc == TRADE_RETCODE_TOO_MANY_REQUESTS);
   }

public:
   CExecutionEngine() { m_magic=0; m_filling=ORDER_FILLING_IOC; m_slippage=40; m_prefix="Forge"; m_logCount=0; m_stopLogCount=0; }
   void Init(long magic, int slippage, string prefix)
   {
      m_magic = magic; m_slippage = slippage; m_prefix = prefix;
      m_filling = DetectFilling();
      m_trade.SetExpertMagicNumber(m_magic);
      m_trade.SetDeviationInPoints(m_slippage);
      m_trade.SetTypeFilling((ENUM_ORDER_TYPE_FILLING)m_filling);
      m_trade.SetAsyncMode(false);
   }
   ulong Filling() const { return m_filling; }
   long  Magic() const { return m_magic; }
   CTrade *Trade() { return &m_trade; }

   // Validate broker constraints. Returns true if stops acceptable.
   bool CheckStops(int dir, double price, double sl, double tp, string &why)
   {
      why = "";
      long stopsLevel = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
      double minDist = (double)stopsLevel * _Point;
      if(dir > 0)
      {
         if(sl >= price - minDist) { why = StringFormat("SL too close (%.2f)", price-sl); return false; }
         if(tp > 0 && tp <= price + minDist) { why = StringFormat("TP too close (%.2f)", tp-price); return false; }
      }
      else
      {
         if(sl <= price + minDist) { why = StringFormat("SL too close (%.2f)", sl-price); return false; }
         if(tp > 0 && tp >= price - minDist) { why = StringFormat("TP too close (%.2f)", price-tp); return false; }
      }
      return true;
   }

   // Open market position with SL/TP. Returns position ticket (0 on failure).
   ulong OpenPosition(int dir, double lot, double sl, double tp, string comment)
   {
      if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)) return 0;
      double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      double price = (dir > 0 ? ask : bid);
      sl = NormalizePrice(sl, _Digits);
      tp = NormalizePrice(tp, _Digits);
      string why;
      if(!CheckStops(dir, price, sl, tp, why))
      {
         if(m_logCount < 50) { PrintFormat("EXEC skip order: %s", why); m_logCount++; }
         return 0;
      }
      string fullComment = m_prefix + "|" + comment;
      for(int attempt = 0; attempt < 3; attempt++)
      {
         bool ok = (dir > 0) ? m_trade.Buy(lot, _Symbol, 0.0, sl, tp, fullComment)
                             : m_trade.Sell(lot, _Symbol, 0.0, sl, tp, fullComment);
         uint rc = m_trade.ResultRetcode();
         if(ok && (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL || rc == TRADE_RETCODE_PLACED))
         {
            ulong deal = m_trade.ResultDeal();
            long posId = 0;
            if(deal > 0 && HistoryDealSelect(deal))
               posId = HistoryDealGetInteger(deal, DEAL_POSITION_ID);
            PrintFormat("EXEC open %s lot=%.2f price=%.2f sl=%.2f tp=%.2f rc=%u pos=%I64d comment=%s",
                        dir>0?"BUY":"SELL", lot, price, sl, tp, rc, posId, fullComment);
            return (ulong)posId;
         }
         PrintFormat("EXEC open FAIL dir=%d lot=%.2f rc=%u (%s) attempt=%d", dir, lot, rc, m_trade.ResultRetcodeDescription(), attempt+1);
         if(!IsRetryable(rc)) break;
         Sleep(80);
      }
      return 0;
   }

   // Modify SL/TP of existing position; avoids redundant modifies.
   bool ModifyPosition(ulong ticket, double sl, double tp)
   {
      if(!PositionSelectByTicket(ticket)) return false;
      double curSl = PositionGetDouble(POSITION_SL);
      double curTp = PositionGetDouble(POSITION_TP);
      sl = NormalizePrice(sl, _Digits);
      tp = NormalizePrice(tp, _Digits);
      double eps = _Point * 2;
      if(MathAbs(curSl - sl) < eps && MathAbs(curTp - tp) < eps) return true;
      double price = PositionGetDouble(POSITION_PRICE_CURRENT);
      int dir = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? 1 : -1;
      // broker may reject stops too close to current price; clamp
      long stopsLevel = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
      double minDist = (double)stopsLevel * _Point;
      if(dir > 0 && sl > price - minDist) sl = NormalizePrice(price - minDist, _Digits);
      if(dir < 0 && sl < price + minDist) sl = NormalizePrice(price + minDist, _Digits);
      for(int attempt = 0; attempt < 2; attempt++)
      {
         if(m_trade.PositionModify(ticket, sl, tp)) return true;
         uint rc = m_trade.ResultRetcode();
         if(!IsRetryable(rc)) break;
         Sleep(50);
      }
      return false;
   }

   // Place pending limit order. Returns order ticket (0 on failure).
   ulong PlaceLimit(int dir, double lot, double price, double sl, string comment)
   {
      if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)) return 0;
      price = NormalizePrice(price, _Digits);
      sl = NormalizePrice(sl, _Digits);
      double curAsk = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      double curBid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      long stopsLevel = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
      double minDist = (double)stopsLevel * _Point;
      if(dir > 0)
      {
         if(price >= curAsk - minDist) return 0;            // buy limit must sit below market
         if(sl >= price - minDist) return 0;                 // SL must sit below limit
      }
      else
      {
         if(price <= curBid + minDist) return 0;            // sell limit must sit above market
         if(sl <= price + minDist) return 0;                 // SL must sit above limit
      }
      string fullComment = m_prefix + "|" + comment;
      for(int attempt = 0; attempt < 2; attempt++)
      {
         bool ok = false;
         if(dir > 0)
            ok = m_trade.BuyLimit(lot, price, _Symbol, sl, 0.0, ORDER_TIME_GTC, 0, fullComment);
         else
            ok = m_trade.SellLimit(lot, price, _Symbol, sl, 0.0, ORDER_TIME_GTC, 0, fullComment);
         uint rc = m_trade.ResultRetcode();
         if(ok && (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_PLACED))
         {
            ulong ord = m_trade.ResultOrder();
            PrintFormat("EXEC place-limit %s lot=%.2f price=%.2f sl=%.2f rc=%u order=%I64u comment=%s",
                        dir>0?"BUYLIMIT":"SELLLIMIT", lot, price, sl, rc, ord, fullComment);
            return ord;
         }
         PrintFormat("EXEC place-limit FAIL dir=%d lot=%.2f price=%.2f sl=%.2f rc=%u (%s)", dir, lot, price, sl, rc, m_trade.ResultRetcodeDescription());
         if(!IsRetryable(rc)) break;
         Sleep(50);
      }
      return 0;
   }

   // Place pending stop order (buy stop / sell stop) with SL/TP. Returns order ticket (0 on failure).
   ulong PlaceStop(int dir, double lot, double price, double sl, double tp, string comment)
   {
      if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)) return 0;
      price = NormalizePrice(price, _Digits);
      sl = NormalizePrice(sl, _Digits);
      tp = NormalizePrice(tp, _Digits);
      double curAsk = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      double curBid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      long stopsLevel = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
      double minDist = (double)stopsLevel * _Point;
      if(dir > 0)
      {
         if(price <= curAsk + minDist) return 0;            // buy stop must sit above market
         if(sl >= price - minDist) return 0;                 // SL must sit below entry
         if(tp > 0 && tp <= price + minDist) return 0;       // TP must sit above entry
      }
      else
      {
         if(price >= curBid - minDist) return 0;            // sell stop must sit below market
         if(sl <= price + minDist) return 0;
         if(tp > 0 && tp >= price - minDist) return 0;
      }
      string fullComment = m_prefix + "|" + comment;
      for(int attempt = 0; attempt < 2; attempt++)
      {
         bool ok = false;
         if(dir > 0)
            ok = m_trade.BuyStop(lot, price, _Symbol, sl, tp, ORDER_TIME_GTC, 0, fullComment);
         else
            ok = m_trade.SellStop(lot, price, _Symbol, sl, tp, ORDER_TIME_GTC, 0, fullComment);
         uint rc = m_trade.ResultRetcode();
         if(ok && (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_PLACED))
         {
            ulong ord = m_trade.ResultOrder();
            if(m_stopLogCount < 100)
            {
               PrintFormat("EXEC place-stop %s lot=%.2f price=%.2f sl=%.2f tp=%.2f rc=%u order=%I64u comment=%s",
                           dir>0?"BUYSTOP":"SELLSTOP", lot, price, sl, tp, rc, ord, fullComment);
               m_stopLogCount++;
            }
            return ord;
         }
         if(m_logCount < 200)
         {
            PrintFormat("EXEC place-stop FAIL dir=%d lot=%.2f price=%.2f sl=%.2f tp=%.2f rc=%u (%s)",
                        dir, lot, price, sl, tp, rc, m_trade.ResultRetcodeDescription());
            m_logCount++;
         }
         if(!IsRetryable(rc)) break;
         Sleep(50);
      }
      return 0;
   }

   bool CancelOrder(ulong ticket)
   {
      if(ticket == 0) return false;
      if(!OrderSelect(ticket)) return true; // already gone
      for(int attempt = 0; attempt < 2; attempt++)
      {
         if(m_trade.OrderDelete(ticket)) return true;
         uint rc = m_trade.ResultRetcode();
         if(!IsRetryable(rc)) break;
         Sleep(40);
      }
      return false;
   }

   void CancelAllPending(long magic)
   {
      for(int i = OrdersTotal() - 1; i >= 0; i--)
      {
         ulong tk = OrderGetTicket(i);
         if(tk == 0) continue;
         if(OrderGetInteger(ORDER_MAGIC) != magic) continue;
         if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
         long ot = OrderGetInteger(ORDER_TYPE);
         if(ot == ORDER_TYPE_BUY_LIMIT || ot == ORDER_TYPE_SELL_LIMIT || ot == ORDER_TYPE_BUY_STOP || ot == ORDER_TYPE_SELL_STOP)
            CancelOrder(tk);
      }
   }

   bool ClosePosition(ulong ticket, string reason="")
   {
      if(!PositionSelectByTicket(ticket)) return true;
      double vol = PositionGetDouble(POSITION_VOLUME);
      if(vol <= 0) return true;
      for(int attempt = 0; attempt < 3; attempt++)
      {
         bool ok = m_trade.PositionClose(ticket, (ulong)m_slippage);
         uint rc = m_trade.ResultRetcode();
         if(ok && (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL)) return true;
         if(!PositionSelectByTicket(ticket)) return true;
         if(!IsRetryable(rc)) break;
         Sleep(60);
      }
      PrintFormat("EXEC close FAIL ticket=%I64u reason=%s", ticket, reason);
      return false;
   }

   void CloseAll(long magic, string reason)
   {
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         ulong tk = PositionGetTicket(i);
         if(tk == 0) continue;
         if(PositionGetInteger(POSITION_MAGIC) != magic) continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
         ClosePosition(tk, reason);
      }
   }

   // Partial close by volume
   bool ClosePartial(ulong ticket, double volume)
   {
      if(!PositionSelectByTicket(ticket)) return false;
      double vol = PositionGetDouble(POSITION_VOLUME);
      double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
      double minv = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
      volume = MathFloor(volume / step) * step;
      if(volume < minv || vol - volume < minv) return false;
      return m_trade.PositionClosePartial(ticket, NormalizeDouble(volume, 2));
   }
};

#endif
