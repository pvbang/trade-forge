//+------------------------------------------------------------------+
//| Exec.mqh — Quantum Neon execution layer (v1.02)                  |
//| Raw OrderSend wrappers: pending stops, SL/TP modify, close/cancel |
//| v1.02 hardening: stops/price pre-validation, transient retcode    |
//| retry, per-ticket backoff, throttled failure logs.                |
//+------------------------------------------------------------------+
#ifndef BL_EXEC_MQH
#define BL_EXEC_MQH

long   g_blMagic         = 909;
int    g_blMaxSpreadPts  = 300;
int    g_blSlippage      = 50;
int    g_blDigits        = 2;
int    g_blLotDigits     = 2;
double g_blLotStep       = 0.01;
double g_blLotMin        = 0.01;
double g_blLotMax        = 100.0;
double g_blTickSize      = 0.01;
double g_blTickValue     = 1.0;
uint   g_blFilling       = ORDER_FILLING_IOC;
bool   g_blMarketGuard   = true;
bool   g_blFixedMode     = true;
double g_blFixedLot      = 0.01;
double g_blRiskPct       = 0.5;
bool   g_blAllowEntries  = true;
#define BL_MARGIN_USE     0.95   // max share of free margin one order may use
datetime g_blLastMarginLog = 0;

uint      g_blLastRetcode   = 0;   // retcode of the last failed/attempted order request
datetime  g_blLastLogTime   = 0;
uint      g_blLastLogCode   = 0;

//--- virtual SL/TP slots (throttle small/frequent tightenings, like reference EA)
#define BL_MAX_VIRT 64
ulong    g_virtTickets[BL_MAX_VIRT];
double   g_virtSL[BL_MAX_VIRT];
double   g_virtTP[BL_MAX_VIRT];
datetime g_virtLastMod[BL_MAX_VIRT];
datetime g_virtLastCloseTry[BL_MAX_VIRT];

//--- small modify/delete-failure backoff (avoid request spam in live)
#define BL_MOD_FAIL_SLOTS 16
ulong    g_modFailTk[BL_MOD_FAIL_SLOTS];
datetime g_modFailTime[BL_MOD_FAIL_SLOTS];
int      g_modFailPos = 0;

//--- close-failure backoff (avoid spamming rejected market closes every tick)
#define BL_CLOSE_FAIL_SLOTS 32
ulong    g_closeFailTk[BL_CLOSE_FAIL_SLOTS];
datetime g_closeFailTime[BL_CLOSE_FAIL_SLOTS];
int      g_closeFailPos = 0;

datetime g_blMarketClosedUntil = 0;

//--- retcode helpers ------------------------------------------------
string BL_RetcodeName(uint rc)
{
   switch(rc)
   {
      case TRADE_RETCODE_REQUOTE:            return "REQUOTE";
      case TRADE_RETCODE_REJECT:             return "REJECT";
      case TRADE_RETCODE_CANCEL:             return "CANCEL";
      case TRADE_RETCODE_PLACED:             return "PLACED";
      case TRADE_RETCODE_DONE:               return "DONE";
      case TRADE_RETCODE_DONE_PARTIAL:       return "DONE_PARTIAL";
      case TRADE_RETCODE_TIMEOUT:            return "TIMEOUT";
      case TRADE_RETCODE_INVALID:            return "INVALID";
      case TRADE_RETCODE_INVALID_VOLUME:     return "INVALID_VOLUME";
      case TRADE_RETCODE_INVALID_PRICE:      return "INVALID_PRICE";
      case TRADE_RETCODE_INVALID_STOPS:      return "INVALID_STOPS";
      case TRADE_RETCODE_TRADE_DISABLED:     return "TRADE_DISABLED";
      case TRADE_RETCODE_MARKET_CLOSED:      return "MARKET_CLOSED";
      case TRADE_RETCODE_NO_MONEY:           return "NO_MONEY";
      case TRADE_RETCODE_PRICE_CHANGED:      return "PRICE_CHANGED";
      case TRADE_RETCODE_PRICE_OFF:          return "PRICE_OFF";
      case TRADE_RETCODE_INVALID_EXPIRATION: return "INVALID_EXPIRATION";
      case TRADE_RETCODE_ORDER_CHANGED:      return "ORDER_CHANGED";
      case TRADE_RETCODE_TOO_MANY_REQUESTS:  return "TOO_MANY_REQUESTS";
      case TRADE_RETCODE_NO_CHANGES:         return "NO_CHANGES";
      case TRADE_RETCODE_SERVER_DISABLES_AT: return "SERVER_DISABLES_AT";
      case TRADE_RETCODE_CLIENT_DISABLES_AT: return "CLIENT_DISABLES_AT";
      case TRADE_RETCODE_LOCKED:             return "LOCKED";
      case TRADE_RETCODE_FROZEN:             return "FROZEN";
      case TRADE_RETCODE_INVALID_FILL:       return "INVALID_FILL";
      case TRADE_RETCODE_CONNECTION:         return "CONNECTION";
      case TRADE_RETCODE_LIMIT_ORDERS:       return "LIMIT_ORDERS";
      case TRADE_RETCODE_LIMIT_VOLUME:       return "LIMIT_VOLUME";
      case TRADE_RETCODE_POSITION_CLOSED:    return "POSITION_CLOSED";
      case TRADE_RETCODE_INVALID_CLOSE_VOLUME: return "INVALID_CLOSE_VOLUME";
      case TRADE_RETCODE_LIMIT_POSITIONS:    return "LIMIT_POSITIONS";
      case TRADE_RETCODE_REJECT_CANCEL:      return "REJECT_CANCEL";
      default:                               return "ERR_" + IntegerToString((int)rc);
   }
}

// Temporary broker-side failures worth retrying on the next opportunity.
bool BL_IsTransientRetcode(uint rc)
{
   if(rc == TRADE_RETCODE_REQUOTE || rc == TRADE_RETCODE_PRICE_CHANGED ||
      rc == TRADE_RETCODE_PRICE_OFF || rc == TRADE_RETCODE_TIMEOUT ||
      rc == TRADE_RETCODE_CONNECTION || rc == TRADE_RETCODE_TOO_MANY_REQUESTS ||
      rc == TRADE_RETCODE_LOCKED || rc == TRADE_RETCODE_FROZEN ||
      rc == TRADE_RETCODE_ORDER_CHANGED) return true;
   return false;
}

// Retryable right now inside the same call (requote/price changed/off quotes).
bool BL_IsImmediateRetryRetcode(uint rc)
{
   return (rc == TRADE_RETCODE_REQUOTE || rc == TRADE_RETCODE_PRICE_CHANGED ||
           rc == TRADE_RETCODE_PRICE_OFF);
}

void BL_LogFail(string op, uint rc)
{
   datetime now = TimeCurrent();
   if(rc == g_blLastLogCode && (long)(now - g_blLastLogTime) < 60) return;
   g_blLastLogCode = rc;
   g_blLastLogTime = now;
   PrintFormat("QN EXEC fail op=%s retcode=%u(%s)", op, rc, BL_RetcodeName(rc));
}

void BL_NoteRetcode(uint rc)
{
   g_blLastRetcode = rc;
   if(g_blMarketGuard && rc == TRADE_RETCODE_MARKET_CLOSED)
      g_blMarketClosedUntil = TimeCurrent() + 60;
}

bool BL_InMarketClosedCooldown(datetime now)
{
   return (g_blMarketGuard && g_blMarketClosedUntil > 0 && now < g_blMarketClosedUntil);
}

bool BL_InModBackoff(ulong ticket, datetime now)
{
   for(int i = 0; i < BL_MOD_FAIL_SLOTS; i++)
      if(g_modFailTk[i] == ticket && ticket != 0 && (long)(now - g_modFailTime[i]) < 2) return true;
   return false;
}
void BL_RecordModFail(ulong ticket, datetime now)
{
   g_modFailTk[g_modFailPos] = ticket;
   g_modFailTime[g_modFailPos] = now;
   g_modFailPos = (g_modFailPos + 1) % BL_MOD_FAIL_SLOTS;
}
void BL_ClearModFail(ulong ticket)
{
   for(int i = 0; i < BL_MOD_FAIL_SLOTS; i++)
      if(g_modFailTk[i] == ticket) { g_modFailTk[i] = 0; g_modFailTime[i] = 0; }
}

bool BL_InCloseBackoff(ulong ticket, datetime now)
{
   for(int i = 0; i < BL_CLOSE_FAIL_SLOTS; i++)
      if(g_closeFailTk[i] == ticket && ticket != 0 && (long)(now - g_closeFailTime[i]) < 1) return true;
   return false;
}
void BL_RecordCloseFail(ulong ticket, datetime now)
{
   g_closeFailTk[g_closeFailPos] = ticket;
   g_closeFailTime[g_closeFailPos] = now;
   g_closeFailPos = (g_closeFailPos + 1) % BL_CLOSE_FAIL_SLOTS;
}
void BL_ClearCloseFail(ulong ticket)
{
   for(int i = 0; i < BL_CLOSE_FAIL_SLOTS; i++)
      if(g_closeFailTk[i] == ticket) { g_closeFailTk[i] = 0; g_closeFailTime[i] = 0; }
}

void BL_ExecInit()
{
   g_blDigits  = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   g_blLotStep = (step > 0.0 ? step : 0.01);
   g_blLotMin  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   g_blLotMax  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   g_blLotDigits = 2;
   if(step >= 1.0 - 1e-9) g_blLotDigits = 0;
   else if(step >= 0.1 - 1e-9) g_blLotDigits = 1;
   else if(step > 0.0 && step < 0.01 - 1e-9) g_blLotDigits = 3;
   long fm = SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE);
   if((fm & SYMBOL_FILLING_IOC) != 0) g_blFilling = ORDER_FILLING_IOC;
   else if((fm & SYMBOL_FILLING_FOK) != 0) g_blFilling = ORDER_FILLING_FOK;
   else g_blFilling = ORDER_FILLING_RETURN;
   g_blTickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   g_blTickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   if(g_blTickSize <= 0.0) g_blTickSize = _Point;
   g_blLastRetcode = 0;
   g_blLastLogTime = 0; g_blLastLogCode = 0;
   g_blMarketClosedUntil = 0;
   g_blLastLogTime = 0; g_blLastLogCode = 0;
   for(int i = 0; i < BL_MAX_VIRT; i++)
   {
      g_virtTickets[i] = 0; g_virtSL[i] = 0.0; g_virtTP[i] = 0.0;
      g_virtLastMod[i] = 0; g_virtLastCloseTry[i] = 0;
   }
   for(int i = 0; i < BL_MOD_FAIL_SLOTS; i++) { g_modFailTk[i] = 0; g_modFailTime[i] = 0; }
   for(int i = 0; i < BL_CLOSE_FAIL_SLOTS; i++) { g_closeFailTk[i] = 0; g_closeFailTime[i] = 0; }
   g_modFailPos = 0; g_closeFailPos = 0;
}

double BL_NormLot(double lots)
{
   if(g_blLotStep <= 0.0) return lots;
   lots = MathFloor(lots / g_blLotStep + 1e-9) * g_blLotStep;
   lots = NormalizeDouble(lots, g_blLotDigits);
   if(lots < g_blLotMin) return 0.0;
   if(lots > g_blLotMax) lots = g_blLotMax;
   return lots;
}

bool BL_TradeSessionOpen(datetime now)
{
   if(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE) != SYMBOL_TRADE_MODE_FULL) return false;
   MqlDateTime dt;
   TimeToStruct(now, dt);
   int sec = dt.hour * 3600 + dt.min * 60 + dt.sec;
   datetime sFrom = 0, sTo = 0;
   for(uint i = 0; i < 8; i++)
   {
      if(!SymbolInfoSessionTrade(_Symbol, (ENUM_DAY_OF_WEEK)dt.day_of_week, i, sFrom, sTo)) return false;
      if(sec >= (int)sFrom && sec < (int)sTo) return true;
   }
   return false;
}

bool BL_SpreadOk()
{
   if(g_blMaxSpreadPts <= 0) return true;
   return (SymbolInfoInteger(_Symbol, SYMBOL_SPREAD) <= g_blMaxSpreadPts);
}

double BL_MinStopDistance()
{
   long lvl = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   if(lvl <= 0) return 0.0;
   return (double)lvl * _Point;
}

// Pending stop price must be on the far side of the market by the stops level
// (strictly beyond Ask for buy stops / below Bid for sell stops, as the broker requires).
bool BL_PendingStopPriceOk(bool isBuy, double price, const MqlTick &tk)
{
   if(tk.ask <= 0.0 || tk.bid <= 0.0) return false;
   double d = BL_MinStopDistance();
   if(isBuy)  return (price > tk.ask + d + 1e-9);
   return (price < tk.bid - d - 1e-9);
}

// SL/TP sanity relative to an entry price (pending order price or current market).
bool BL_ProtectionOk(bool isBuy, double entry, double sl, double tp, double minDist)
{
   if(entry <= 0.0) return false;
   if(sl > 0.0)
   {
      if(isBuy && !(sl <= entry - minDist + 1e-9 && sl < entry - 1e-9)) return false;
      if(!isBuy && !(sl >= entry + minDist - 1e-9 && sl > entry + 1e-9)) return false;
   }
   if(tp > 0.0)
   {
      if(isBuy && !(tp >= entry + minDist - 1e-9 && tp > entry + 1e-9)) return false;
      if(!isBuy && !(tp <= entry - minDist + 1e-9 && tp < entry - 1e-9)) return false;
   }
   return true;
}

//--- margin check (simplified): required margin must fit free margin
bool BL_MoneyOk(bool isBuy, double lots, double price)
{
   ENUM_ORDER_TYPE ot = isBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double margin = 0.0;
   if(!OrderCalcMargin(ot, _Symbol, lots, price, margin)) return false;
   double freeMargin = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   return (margin <= freeMargin * BL_MARGIN_USE);
}

//--- largest volume <= lotsWanted that fits free margin (same budget as BL_MoneyOk).
//    Risk-mode sizing uses this to cap size on margin-constrained accounts instead
//    of dropping the signal; returns 0 only when even one lot step cannot fit.
double BL_MarginCapLot(bool isBuy, double price, double lotsWanted)
{
   if(lotsWanted <= 0.0 || price <= 0.0 || g_blLotStep <= 0.0) return 0.0;
   double maxVol = (g_blLotMax > 0.0) ? g_blLotMax : lotsWanted;
   double lot = MathMin(lotsWanted, maxVol);
   lot = MathFloor(lot / g_blLotStep + 1e-9) * g_blLotStep;
   lot = NormalizeDouble(lot, g_blLotDigits);
   if(lot < g_blLotMin) lot = g_blLotMin;
   if(lot > maxVol) lot = maxVol;
   if(lot <= 0.0) return 0.0;

   ENUM_ORDER_TYPE ot = isBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double budget = AccountInfoDouble(ACCOUNT_MARGIN_FREE) * BL_MARGIN_USE;
   if(budget <= 0.0) return 0.0;

   double margin = 0.0;
   if(!OrderCalcMargin(ot, _Symbol, lot, price, margin)) return 0.0;
   if(margin <= budget) return lot;
   if(margin <= 0.0) return 0.0;

   // Scale down to the margin budget, then step down until OrderCalcMargin confirms it.
   double scaled = lot * (budget / margin);
   scaled = MathFloor(scaled / g_blLotStep + 1e-9) * g_blLotStep;
   scaled = NormalizeDouble(scaled, g_blLotDigits);
   int guard = 0;
   while(scaled >= g_blLotMin - 1e-9 && guard++ < 100000)
   {
      double cand = (scaled < g_blLotMin) ? g_blLotMin : scaled;
      double m2 = 0.0;
      if(OrderCalcMargin(ot, _Symbol, cand, price, m2) && m2 <= budget)
      {
         datetime now = TimeCurrent();
         if(g_blLastMarginLog == 0 || (long)(now - g_blLastMarginLog) >= 600)
         {
            g_blLastMarginLog = now;
            PrintFormat("QN RISK margin cap lots=%.2f (wanted lot=%.2f, price=%.2f, freeMargin=%.2f)",
                        cand, lotsWanted, price, AccountInfoDouble(ACCOUNT_MARGIN_FREE));
         }
         return cand;
      }
      scaled = NormalizeDouble(scaled - g_blLotStep, g_blLotDigits);
   }
   return 0.0;
}

//--- place pending stop order (price/levels already normalized by caller)
bool BL_SendStop(bool isBuy, double lots, double price, double sl, double tp, long magic,
                 string comment, int expMinutes, ulong &orderOut)
{
   orderOut = 0;
   if(lots <= 0.0) return false;
   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk)) return false;
   if(!BL_PendingStopPriceOk(isBuy, price, tk))
   {
      g_blLastRetcode = TRADE_RETCODE_INVALID_STOPS;
      return false;   // would be rejected anyway; skip without spamming the server
   }
   if(!BL_ProtectionOk(isBuy, price, sl, tp, BL_MinStopDistance()))
   {
      g_blLastRetcode = TRADE_RETCODE_INVALID_STOPS;
      return false;
   }
   int maxOrd = (int)AccountInfoInteger(ACCOUNT_LIMIT_ORDERS);
   if(maxOrd > 0 && (OrdersTotal() + PositionsTotal()) >= maxOrd)
   {
      g_blLastRetcode = TRADE_RETCODE_LIMIT_ORDERS;
      return false;
   }
   MqlTradeRequest req;
   MqlTradeResult  res;
   ZeroMemory(req);
   ZeroMemory(res);
   req.action     = TRADE_ACTION_PENDING;
   req.symbol     = _Symbol;
   req.volume     = lots;
   req.type       = isBuy ? ORDER_TYPE_BUY_STOP : ORDER_TYPE_SELL_STOP;
   req.price      = NormalizeDouble(price, g_blDigits);
   req.sl         = (sl > 0.0) ? NormalizeDouble(sl, g_blDigits) : 0.0;
   req.tp         = (tp > 0.0) ? NormalizeDouble(tp, g_blDigits) : 0.0;
   req.magic      = magic;
   req.comment    = comment;
   req.deviation  = 9000;
   req.type_filling = (ENUM_ORDER_TYPE_FILLING)g_blFilling;
   if(expMinutes > 0)
   {
      req.type_time  = ORDER_TIME_SPECIFIED;
      req.expiration = (datetime)((long)TimeCurrent() + (long)expMinutes * 60);
   }
   else
      req.type_time  = ORDER_TIME_GTC;
   bool ok = OrderSend(req, res);
   if(ok && (res.retcode == TRADE_RETCODE_DONE || res.retcode == TRADE_RETCODE_PLACED || res.retcode == TRADE_RETCODE_DONE_PARTIAL))
   {
      g_blLastRetcode = res.retcode;
      orderOut = res.order;
      return true;
   }
   g_blLastRetcode = res.retcode;
   BL_NoteRetcode(res.retcode);
   BL_LogFail("stop", res.retcode);
   return false;
}

//--- place market order (one immediate re-quote retry on transient failure)
bool BL_SendMarket(bool isBuy, double lots, double sl, double tp, long magic, string comment, ulong &posOut)
{
   posOut = 0;
   if(lots <= 0.0) return false;
   double minDist = BL_MinStopDistance();
   for(int attempt = 1; attempt <= 2; attempt++)
   {
      MqlTick tk;
      if(!SymbolInfoTick(_Symbol, tk)) return false;
      double price = isBuy ? tk.ask : tk.bid;
      if(price <= 0.0) return false;
      if(!BL_ProtectionOk(isBuy, price, sl, tp, minDist))
      {
         g_blLastRetcode = TRADE_RETCODE_INVALID_STOPS;
         return false;   // too close for broker stops level; retrying won't help
      }
      MqlTradeRequest req;
      MqlTradeResult  res;
      ZeroMemory(req);
      ZeroMemory(res);
      req.action     = TRADE_ACTION_DEAL;
      req.symbol     = _Symbol;
      req.volume     = lots;
      req.type       = isBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      req.price      = price;
      req.sl         = (sl > 0.0) ? NormalizeDouble(sl, g_blDigits) : 0.0;
      req.tp         = (tp > 0.0) ? NormalizeDouble(tp, g_blDigits) : 0.0;
      req.magic      = magic;
      req.comment    = comment;
      req.deviation  = g_blSlippage;
      req.type_filling = (ENUM_ORDER_TYPE_FILLING)g_blFilling;
      bool ok = OrderSend(req, res);
      if(ok && (res.retcode == TRADE_RETCODE_DONE || res.retcode == TRADE_RETCODE_DONE_PARTIAL))
      {
         g_blLastRetcode = res.retcode;
         posOut = res.order;
         return true;
      }
      g_blLastRetcode = res.retcode;
      BL_NoteRetcode(res.retcode);
      if(attempt < 2 && BL_IsImmediateRetryRetcode(res.retcode)) continue;
      BL_LogFail("market", res.retcode);
      return false;
   }
   return false;
}

bool BL_DeleteOrder(ulong ticket)
{
   if(ticket == 0) return false;
   datetime now = TimeCurrent();
   if(BL_InModBackoff(ticket, now)) return false;
   if(!OrderSelect(ticket)) return true;   // already gone (filled / expired / deleted)
   MqlTradeRequest req;
   MqlTradeResult  res;
   ZeroMemory(req);
   ZeroMemory(res);
   req.action = TRADE_ACTION_REMOVE;
   req.order  = ticket;
   bool ok = OrderSend(req, res);
   if(ok && (res.retcode == TRADE_RETCODE_DONE || res.retcode == TRADE_RETCODE_PLACED))
   {
      BL_ClearModFail(ticket);
      g_blLastRetcode = res.retcode;
      return true;
   }
   g_blLastRetcode = res.retcode;
   BL_RecordModFail(ticket, now);
   BL_NoteRetcode(res.retcode);
   BL_LogFail("remove", res.retcode);
   return false;
}

//--- virtual SL/TP slot helpers (reference ShouldDeferTightenToVirt / ManageVirtSLTPAndBE)
int BL_VirtSlot(ulong ticket)
{
   if(ticket == 0) return -1;
   for(int i = 0; i < BL_MAX_VIRT; i++)
      if(g_virtTickets[i] == ticket) return i;
   for(int i = 0; i < BL_MAX_VIRT; i++)
   {
      if(g_virtTickets[i] == 0)
      {
         g_virtTickets[i] = ticket;
         g_virtSL[i] = 0.0; g_virtTP[i] = 0.0;
         g_virtLastMod[i] = 0; g_virtLastCloseTry[i] = 0;
         return i;
      }
   }
   return -1;
}

void BL_VirtClearOnRealModify(ulong ticket, double newSL, double newTP, double dir)
{
   int i = BL_VirtSlot(ticket);
   if(i < 0) return;
   g_virtLastMod[i] = TimeCurrent();
   if(newSL > 0.0 && g_virtSL[i] > 0.0 && (newSL - g_virtSL[i]) * dir >= -1e-9) g_virtSL[i] = 0.0;
   if(newTP > 0.0 && g_virtTP[i] > 0.0 && (g_virtTP[i] - newTP) * dir >= -1e-9) g_virtTP[i] = 0.0;
}

bool BL_ShouldDeferTighten(ulong ticket, double sl, double tp)
{
   if(!PositionSelectByTicket(ticket)) return false;
   bool isBuy = ((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
   double dir = isBuy ? 1.0 : -1.0;
   double curSL = PositionGetDouble(POSITION_SL);
   double curTP = PositionGetDouble(POSITION_TP);
   bool widenOrInitSL = (sl > 0.0 && (curSL <= 0.0 || (sl - curSL) * dir < -1e-9)) || (sl <= 0.0 && curSL > 0.0);
   bool widenOrInitTP = (tp > 0.0 && (curTP <= 0.0 || (tp - curTP) * dir > 1e-9)) || (tp <= 0.0 && curTP > 0.0);
   if(widenOrInitSL || widenOrInitTP) return false;
   bool tightSL = (sl > 0.0 && (sl - curSL) * dir > 1e-9);
   bool tightTP = (tp > 0.0 && (curTP - tp) * dir > 1e-9);
   if(!tightSL && !tightTP) return false;
   double slStep = tightSL ? ((sl - curSL) * dir) : 0.0;
   double tpStep = tightTP ? ((curTP - tp) * dir) : 0.0;
   int slot = BL_VirtSlot(ticket);
   if(slot < 0) return false;
   datetime now = TimeCurrent();
   if(MathMax(slStep, tpStep) >= 0.3 - 1e-9 && (long)(now - g_virtLastMod[slot]) >= 10)
      return false;
   if(tightSL && (g_virtSL[slot] <= 0.0 || (sl - g_virtSL[slot]) * dir > 0.0)) g_virtSL[slot] = sl;
   if(tightTP && (g_virtTP[slot] <= 0.0 || (g_virtTP[slot] - tp) * dir > 0.0)) g_virtTP[slot] = tp;
   return true;
}

//--- modify position SL/TP (stops-level guard + virtual deferral like the reference EA)
bool BL_ModifySLTP(ulong ticket, double slIn, double tpIn, bool skipVirtDefer = false)
{
   if(ticket == 0) return false;
   if(!PositionSelectByTicket(ticket)) return false;
   double sl = (slIn > 0.0) ? NormalizeDouble(slIn, g_blDigits) : 0.0;
   double tp = (tpIn > 0.0) ? NormalizeDouble(tpIn, g_blDigits) : 0.0;
   double curSL = NormalizeDouble(PositionGetDouble(POSITION_SL), g_blDigits);
   double curTP = NormalizeDouble(PositionGetDouble(POSITION_TP), g_blDigits);
   if(MathAbs(curSL - sl) < 1e-9 && MathAbs(curTP - tp) < 1e-9) return true;
   datetime now = TimeCurrent();
   if(!BL_TradeSessionOpen(now)) return false;
   if(BL_InMarketClosedCooldown(now)) return false;
   if(BL_InModBackoff(ticket, now)) return false;

   bool isBuy = ((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double minDist = BL_MinStopDistance();
   if(g_blMarketGuard)
   {
      if(sl > 0.0)
      {
         if(isBuy && sl >= bid - minDist) return false;
         if(!isBuy && sl <= ask + minDist) return false;
      }
      if(tp > 0.0)
      {
         if(isBuy && tp <= bid + minDist) return false;
         if(!isBuy && tp >= ask - minDist) return false;
      }
   }
   if(!skipVirtDefer && BL_ShouldDeferTighten(ticket, sl, tp)) return true;

   MqlTradeRequest req;
   MqlTradeResult  res;
   ZeroMemory(req);
   ZeroMemory(res);
   req.action   = TRADE_ACTION_SLTP;
   req.position = ticket;
   req.symbol   = _Symbol;
   req.sl       = sl;
   req.tp       = tp;
   req.magic    = (long)PositionGetInteger(POSITION_MAGIC);
   bool ok = OrderSend(req, res);
   if(ok && (res.retcode == TRADE_RETCODE_DONE || res.retcode == TRADE_RETCODE_PLACED || res.retcode == TRADE_RETCODE_NO_CHANGES))
   {
      g_blLastRetcode = res.retcode;
      BL_ClearModFail(ticket);
      BL_VirtClearOnRealModify(ticket, sl, tp, isBuy ? 1.0 : -1.0);
      return true;
   }
   g_blLastRetcode = res.retcode;
   BL_RecordModFail(ticket, now);
   BL_NoteRetcode(res.retcode);
   BL_LogFail("modify", res.retcode);
   return false;
}

//--- every-tick virtual SL/TP execution & promotion (reference ManageVirtSLTPAndBE part 1)
void BL_VirtManage()
{
   datetime now = TimeCurrent();
   MqlTick tick;
   if(!SymbolInfoTick(_Symbol, tick)) return;
   for(int i = 0; i < BL_MAX_VIRT; i++)
   {
      ulong tk = g_virtTickets[i];
      if(tk == 0) continue;
      if(!PositionSelectByTicket(tk))
      {
         g_virtTickets[i] = 0; g_virtSL[i] = 0.0; g_virtTP[i] = 0.0;
         continue;
      }
      if(g_virtSL[i] <= 0.0 && g_virtTP[i] <= 0.0) continue;
      bool isBuy = ((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      double dirMult = isBuy ? 1.0 : -1.0;
      double mktPrice = isBuy ? tick.bid : tick.ask;
      double realSL = PositionGetDouble(POSITION_SL);
      double realTP = PositionGetDouble(POSITION_TP);
      if(g_virtSL[i] > 0.0 && realSL > 0.0 && dirMult * (realSL - g_virtSL[i]) >= -1e-9) g_virtSL[i] = 0.0;
      if(g_virtTP[i] > 0.0 && realTP > 0.0 && dirMult * (g_virtTP[i] - realTP) >= -1e-9) g_virtTP[i] = 0.0;
      bool hitSL = (g_virtSL[i] > 0.0 && dirMult * (mktPrice - g_virtSL[i]) <= 0.0);
      bool hitTP = (g_virtTP[i] > 0.0 && dirMult * (mktPrice - g_virtTP[i]) >= 0.0);
      if(hitSL || hitTP)
      {
         if((long)(now - g_virtLastCloseTry[i]) >= 2)
         {
            g_virtLastCloseTry[i] = now;
            if(BL_ClosePosition(tk, "BL|virt"))
            {
               g_virtTickets[i] = 0; g_virtSL[i] = 0.0; g_virtTP[i] = 0.0;
            }
         }
         continue;
      }
      if(g_virtSL[i] > 0.0 || g_virtTP[i] > 0.0)
      {
         double slGap = (g_virtSL[i] > 0.0) ? ((realSL > 0.0) ? dirMult * (g_virtSL[i] - realSL) : 1e9) : 0.0;
         double tpGap = (g_virtTP[i] > 0.0) ? ((realTP > 0.0) ? dirMult * (realTP - g_virtTP[i]) : 1e9) : 0.0;
         if(MathMax(slGap, tpGap) >= 0.3 - 1e-9 && (long)(now - g_virtLastMod[i]) >= 10 &&
            !BL_InMarketClosedCooldown(now) && BL_TradeSessionOpen(now))
         {
            double newSL = (g_virtSL[i] > 0.0) ? NormalizeDouble(g_virtSL[i], g_blDigits) : realSL;
            double newTP = (g_virtTP[i] > 0.0) ? NormalizeDouble(g_virtTP[i], g_blDigits) : realTP;
            BL_ModifySLTP(tk, newSL, newTP, true);
         }
      }
   }
}

//--- close position: transient re-quote retry, partial-close verification, per-ticket backoff
bool BL_ClosePosition(ulong ticket, string comment = "")
{
   if(ticket == 0) return false;
   if(!PositionSelectByTicket(ticket)) return true;
   double vol = PositionGetDouble(POSITION_VOLUME);
   if(vol <= 0.0) return true;
   datetime now = TimeCurrent();
   if(BL_InCloseBackoff(ticket, now)) return false;
   bool isBuy = ((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
   long magic = PositionGetInteger(POSITION_MAGIC);
   uint rc = 0;
   for(int attempt = 1; attempt <= 2; attempt++)
   {
      if(!PositionSelectByTicket(ticket)) return true;
      MqlTick tk;
      if(!SymbolInfoTick(_Symbol, tk)) return false;
      double price = isBuy ? tk.bid : tk.ask;
      if(price <= 0.0) return false;
      MqlTradeRequest req;
      MqlTradeResult  res;
      ZeroMemory(req);
      ZeroMemory(res);
      req.action     = TRADE_ACTION_DEAL;
      req.position   = ticket;
      req.symbol     = _Symbol;
      req.volume     = vol;
      req.type       = isBuy ? ORDER_TYPE_SELL : ORDER_TYPE_BUY;
      req.price      = price;
      req.deviation  = g_blSlippage;
      req.magic      = magic;
      req.comment    = comment;
      req.type_filling = (ENUM_ORDER_TYPE_FILLING)g_blFilling;
      bool ok = OrderSend(req, res);
      rc = res.retcode;
      if(ok && (res.retcode == TRADE_RETCODE_DONE || res.retcode == TRADE_RETCODE_DONE_PARTIAL))
      {
         g_blLastRetcode = res.retcode;
         BL_ClearCloseFail(ticket);
         // Partial close (IOC remainder cancelled): report not-yet-flat so callers retry.
         if(PositionSelectByTicket(ticket)) return false;
         return true;
      }
      g_blLastRetcode = res.retcode;
      BL_NoteRetcode(res.retcode);
      if(attempt < 2 && BL_IsImmediateRetryRetcode(res.retcode)) continue;
      break;
   }
   if(!PositionSelectByTicket(ticket)) return true;
   BL_RecordCloseFail(ticket, now);
   BL_LogFail("close", rc);
   return false;
}

//--- lot sizing: fixed lot or % equity risk from SL distance
double BL_LotForOrder(int dir, double entry, double sl, bool fixedMode, double fixedLot, double riskPct)
{
   if(fixedMode) return BL_NormLot(fixedLot);
   double dist = MathAbs(entry - sl);
   if(dist <= 0.0 || g_blTickSize <= 0.0 || g_blTickValue <= 0.0) return 0.0;
   double lossPerLot = (dist / g_blTickSize) * g_blTickValue;
   if(lossPerLot <= 0.0) return 0.0;
   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   double eq  = AccountInfoDouble(ACCOUNT_EQUITY);
   double base = MathMin(bal, eq);
   if(base <= 0.0) base = eq;
   double riskMoney = base * riskPct / 100.0;
   double lot = riskMoney / lossPerLot;
   lot = MathFloor(lot / g_blLotStep + 1e-9) * g_blLotStep;
   lot = NormalizeDouble(lot, g_blLotDigits);
   if(lot < g_blLotMin) lot = g_blLotMin;   // clamp to broker min (like Gold Beaver auto-MM)
   if(lot > g_blLotMax) lot = g_blLotMax;
   // risk mode: margin-cap the size so a high risk% shrinks to what margin supports
   // instead of silently skipping every entry on small accounts / low leverage
   return BL_MarginCapLot(dir > 0, entry, lot);
}

#endif
