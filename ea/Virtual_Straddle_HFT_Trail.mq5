//+------------------------------------------------------------------+
//|                                        Virtual_Straddle_HFT.mq5  |
//|  Virtual Buy Stop / Sell Stop straddle, burst entry, points SL/TP + trailing  |
//|  REQUIRES: MT5 HEDGING account (to hold several positions/side)  |
//+------------------------------------------------------------------+
#property copyright "Virtual Straddle HFT"
#property version   "1.00"
#property strict

#include <Trade\Trade.mqh>
CTrade trade;

enum ENUM_LOT_MODE
{
   LOT_FIXED = 0,         // Fixed lot
   LOT_BALANCE_STEP = 1,  // Auto: lot per X balance
   LOT_RISK_PERCENT = 2   // Auto: risk % of balance
};

input group "=== Straddle ==="
input int    TriggerDistancePoints = 40;     // Virtual stop distance (points)
input int    MaxPositions          = 10;     // Max positions opened at once (adjustable)
input int    OrderExpirySeconds    = 10;     // Virtual orders expire & re-place (sec)
input bool   RearmOnlyWhenFlat     = true;   // Place new straddle only when no positions open
input long   MagicNumber           = 777001; // Magic number

input group "=== SL / TP / Trailing (points) ==="
input int    SL_Points            = 200;   // Stop loss (points)   [$2 on 0.01 lot, gold]
input int    TP_Points            = 500;   // Take profit (points) [$5 on 0.01 lot, gold]
input bool   UseTrailing          = true;  // Enable trailing stop
input int    TrailStartPoints     = 50;    // Trailing starts after this profit (points)
input int    TrailDistancePoints  = 50;    // SL kept this far behind price (points)
input int    TrailStepPoints      = 10;    // Min SL improvement per move (points)

input group "=== Lot Size ==="
input ENUM_LOT_MODE LotMode        = LOT_FIXED; // Lot mode
input double FixedLot              = 0.01;   // Fixed lot
input double BalancePerStep        = 1000.0; // Auto: balance step ($)
input double LotPerStep            = 0.01;   // Auto: lot for each step
input double RiskPercent           = 1.0;    // Auto: total risk % (split over all positions)

input group "=== Filters ==="
input int    MaxSpreadPoints       = 30;     // Spread filter (points), 0 = off
input int    MaxSlippagePoints     = 15;     // Reject trigger if price already moved > this (points)
input int    DeviationPoints       = 20;     // Broker max deviation on order (points)

input group "=== Dashboard ==="
input bool   ShowDashboard         = true;
input bool   ShowVirtualLines      = true;
input int    DashX                 = 15;
input int    DashY                 = 25;

//--- state
double   g_buyLvl = 0, g_sellLvl = 0;
ulong    g_stampMs = 0;
ulong    g_blockUntil = 0;
bool     g_armed = false;
string   g_last = "Starting";
int      g_signals = 0, g_rejected = 0;
double   g_pt = 0;
string   PFX = "VSH_";

//+------------------------------------------------------------------+
int OnInit()
{
   g_pt = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   trade.SetExpertMagicNumber(MagicNumber);
   trade.SetDeviationInPoints(DeviationPoints);
   trade.SetTypeFillingBySymbol(_Symbol);
   trade.SetAsyncMode(true);                 // fastest: no waiting for server reply
   EventSetMillisecondTimer(250);            // dashboard runs on timer, not on tick

   if(AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
      Alert("WARNING: Not a hedging account. Multiple positions will be merged into one!");
   return INIT_SUCCEEDED;
}
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   EventKillTimer();
   ObjectsDeleteAll(0, PFX);
   Comment("");
}
//+------------------------------------------------------------------+
//| Helpers                                                           |
//+------------------------------------------------------------------+
double NormLot(double lot)
{
   double mn = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double mx = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double st = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   lot = MathFloor(lot / st + 1e-9) * st;
   return NormalizeDouble(MathMax(mn, MathMin(mx, lot)), 2);
}

double CalcLot()
{
   double lot = FixedLot;
   if(LotMode == LOT_BALANCE_STEP)
      lot = MathFloor(AccountInfoDouble(ACCOUNT_BALANCE) / BalancePerStep) * LotPerStep;
   else if(LotMode == LOT_RISK_PERCENT)
   {
      int n = MathMax(1, MaxPositions);
      double riskPerPos = AccountInfoDouble(ACCOUNT_BALANCE) * RiskPercent / 100.0 / n;
      // loss per 1.0 lot at SL
      double lossPerLot = PointsToMoney(SL_Points, 1.0);
      if(lossPerLot > 0) lot = riskPerPos / lossPerLot;
   }
   return NormLot(lot);
}

// money value of N points for a given lot (risk calc + dashboard)
double PointsToMoney(double points, double lot)
{
   double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(ts <= 0) return 0;
   return points * g_pt / ts * tv * lot;
}

int CountPos()
{
   int c = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(PositionGetSymbol(i) == _Symbol && PositionGetInteger(POSITION_MAGIC) == MagicNumber) c++;
   }
   return c;
}

double FloatingPL()
{
   double p = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
      if(PositionGetSymbol(i) == _Symbol && PositionGetInteger(POSITION_MAGIC) == MagicNumber)
         p += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
   return p;
}

int SpreadPts() { return (int)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD); }
bool SpreadOK() { return (MaxSpreadPoints <= 0 || SpreadPts() <= MaxSpreadPoints); }

//+------------------------------------------------------------------+
//| Virtual orders                                                    |
//+------------------------------------------------------------------+
void PlaceVirtual()
{
   if(!SpreadOK()) { g_armed = false; g_last = "Spread too high - waiting"; return; }
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   g_buyLvl  = NormalizeDouble(ask + TriggerDistancePoints * g_pt, _Digits);
   g_sellLvl = NormalizeDouble(bid - TriggerDistancePoints * g_pt, _Digits);
   g_stampMs = GetTickCount64();
   g_armed   = true;
   g_last    = "Virtual orders placed";
}

void CancelVirtual(string why)
{
   g_armed = false;
   g_last = why;
}

//+------------------------------------------------------------------+
//| Burst entry: all positions sent in one tight loop                 |
//+------------------------------------------------------------------+
void Fire(bool isBuy)
{
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double price = isBuy ? ask : bid;

   // slippage filter: price already ran past the virtual level?
   double slipPts = isBuy ? (ask - g_buyLvl) / g_pt : (g_sellLvl - bid) / g_pt;
   if(MaxSlippagePoints > 0 && slipPts > MaxSlippagePoints)
   {
      g_rejected++;
      CancelVirtual("REJECTED: slippage " + DoubleToString(slipPts, 0) + " pts");
      g_blockUntil = GetTickCount64() + 1000;
      return;
   }
   if(!SpreadOK())
   {
      g_rejected++;
      CancelVirtual("REJECTED: spread " + IntegerToString(SpreadPts()));
      g_blockUntil = GetTickCount64() + 1000;
      return;
   }

   // delete opposite virtual order immediately (one signal = one burst)
   CancelVirtual(isBuy ? "BUY triggered - SELL deleted" : "SELL triggered - BUY deleted");

   double lot = CalcLot();
   int n = MaxPositions;
   if(!RearmOnlyWhenFlat) n -= CountPos();

   // margin check
   double margin = 0;
   ENUM_ORDER_TYPE ot = isBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   if(OrderCalcMargin(ot, _Symbol, lot, price, margin) && margin > 0)
   {
      int fm = (int)MathFloor(AccountInfoDouble(ACCOUNT_MARGIN_FREE) * 0.95 / margin);
      n = MathMin(n, fm);
   }
   if(n <= 0) { g_last = "No margin / max reached"; g_blockUntil = GetTickCount64() + 1000; return; }

   // SL / TP in points, respecting broker stop level
   double slD = SL_Points * g_pt;
   double tpD = TP_Points * g_pt;
   double minD = (MathMax(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL),
                          SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL)) + 2) * g_pt;
   if(slD > 0) slD = MathMax(slD, minD);
   if(tpD > 0) tpD = MathMax(tpD, minD);

   double sl = 0, tp = 0;
   if(slD > 0) sl = NormalizeDouble(isBuy ? price - slD : price + slD, _Digits);
   if(tpD > 0) tp = NormalizeDouble(isBuy ? price + tpD : price - tpD, _Digits);

   g_blockUntil = GetTickCount64() + 1500;   // prevent double-fire while async orders settle
   g_signals++;

   for(int i = 0; i < n; i++)
   {
      if(isBuy) trade.Buy(lot, _Symbol, price, sl, tp, "VSH");
      else      trade.Sell(lot, _Symbol, price, sl, tp, "VSH");
   }
   g_last = (isBuy ? "BUY x" : "SELL x") + IntegerToString(n) + " @ " + DoubleToString(price, _Digits);
}

//+------------------------------------------------------------------+
//| Trailing stop (points)                                            |
//+------------------------------------------------------------------+
void ManagePositions()
{
   if(!UseTrailing || TrailStartPoints <= 0) return;
   double minD = (SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) + 2) * g_pt;
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(PositionGetSymbol(i) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;

      long   type  = PositionGetInteger(POSITION_TYPE);
      double open  = PositionGetDouble(POSITION_PRICE_OPEN);
      double curSL = PositionGetDouble(POSITION_SL);
      double tp    = PositionGetDouble(POSITION_TP);
      double newSL;

      if(type == POSITION_TYPE_BUY)
      {
         if((bid - open) / g_pt < TrailStartPoints) continue;
         newSL = NormalizeDouble(bid - TrailDistancePoints * g_pt, _Digits);
         if(curSL != 0 && newSL <= curSL + TrailStepPoints * g_pt) continue;
         if(bid - newSL < minD) continue;
      }
      else
      {
         if((open - ask) / g_pt < TrailStartPoints) continue;
         newSL = NormalizeDouble(ask + TrailDistancePoints * g_pt, _Digits);
         if(curSL != 0 && newSL >= curSL - TrailStepPoints * g_pt) continue;
         if(newSL - ask < minD) continue;
      }
      trade.PositionModify(PositionGetInteger(POSITION_TICKET), newSL, tp);
   }
}

//+------------------------------------------------------------------+
void OnTick()
{
   ManagePositions();

   ulong now = GetTickCount64();
   if(now < g_blockUntil) return;

   if(RearmOnlyWhenFlat && CountPos() > 0) { g_armed = false; g_last = "Trade active - waiting to close"; return; }
   if(!RearmOnlyWhenFlat && CountPos() >= MaxPositions) { g_armed = false; return; }

   // expire & re-place every N seconds
   if(!g_armed || (now - g_stampMs) >= (ulong)OrderExpirySeconds * 1000)
   {
      PlaceVirtual();
      return;
   }

   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);

   if(ask >= g_buyLvl)       Fire(true);
   else if(bid <= g_sellLvl) Fire(false);
}

//+------------------------------------------------------------------+
void OnTimer() { if(ShowDashboard) DrawDashboard(); }

//+------------------------------------------------------------------+
//| Dashboard                                                         |
//+------------------------------------------------------------------+
void Label(string name, string text, int x, int y, color clr, int size = 9)
{
   string n = PFX + name;
   if(ObjectFind(0, n) < 0)
   {
      ObjectCreate(0, n, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
      ObjectSetString(0, n, OBJPROP_FONT, "Consolas");
   }
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, n, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, size);
   ObjectSetString(0, n, OBJPROP_TEXT, text);
}

void HLine(string name, double price, color clr)
{
   string n = PFX + name;
   if(ObjectFind(0, n) < 0)
   {
      ObjectCreate(0, n, OBJ_HLINE, 0, 0, price);
      ObjectSetInteger(0, n, OBJPROP_STYLE, STYLE_DASH);
      ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   }
   ObjectSetDouble(0, n, OBJPROP_PRICE, price);
   ObjectSetInteger(0, n, OBJPROP_COLOR, clr);
}

void DrawDashboard()
{
   string bg = PFX + "bg";
   if(ObjectFind(0, bg) < 0)
   {
      ObjectCreate(0, bg, OBJ_RECTANGLE_LABEL, 0, 0, 0);
      ObjectSetInteger(0, bg, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, bg, OBJPROP_BGCOLOR, C'20,24,32');
      ObjectSetInteger(0, bg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, bg, OBJPROP_COLOR, clrDimGray);
      ObjectSetInteger(0, bg, OBJPROP_SELECTABLE, false);
   }
   ObjectSetInteger(0, bg, OBJPROP_XDISTANCE, DashX - 8);
   ObjectSetInteger(0, bg, OBJPROP_YDISTANCE, DashY - 8);
   ObjectSetInteger(0, bg, OBJPROP_XSIZE, 290);
   ObjectSetInteger(0, bg, OBJPROP_YSIZE, 300);

   double lot = CalcLot();
   int    sp  = SpreadPts();
   int    left = g_armed ? (int)MathMax(0, OrderExpirySeconds - (long)((GetTickCount64() - g_stampMs) / 1000)) : 0;
   double slPts = SL_Points;
   double tpPts = TP_Points;
      double pl = FloatingPL();

   int y = DashY, dy = 18;
   Label("t",  "VIRTUAL STRADDLE HFT", DashX, y, clrGold, 11); y += dy + 4;
   Label("l1", "Symbol    : " + _Symbol, DashX, y, clrWhite); y += dy;
   Label("l2", "Spread    : " + IntegerToString(sp) + " / " + IntegerToString(MaxSpreadPoints) +
               (SpreadOK() ? "  OK" : "  HIGH"), DashX, y, SpreadOK() ? clrLime : clrTomato); y += dy;
   Label("l3", "Status    : " + (g_armed ? "ARMED" : "IDLE") + "  (" + IntegerToString(left) + "s)",
               DashX, y, g_armed ? clrDeepSkyBlue : clrSilver); y += dy;
   Label("l4", "Virt BUY  : " + (g_armed ? DoubleToString(g_buyLvl, _Digits) : "-"), DashX, y, clrLime); y += dy;
   Label("l5", "Virt SELL : " + (g_armed ? DoubleToString(g_sellLvl, _Digits) : "-"), DashX, y, clrTomato); y += dy;
   Label("l6", "Lot       : " + DoubleToString(lot, 2) + "  x" + IntegerToString(MaxPositions), DashX, y, clrWhite); y += dy;
   Label("l7", "SL        : " + DoubleToString(slPts, 0) + " pts  ($" + DoubleToString(PointsToMoney(SL_Points, lot), 2) + ")", DashX, y, clrWhite); y += dy;
   Label("l8", "TP        : " + DoubleToString(tpPts, 0) + " pts  ($" + DoubleToString(PointsToMoney(TP_Points, lot), 2) + ")", DashX, y, clrWhite); y += dy;
   Label("l9", "Trail     : " + (UseTrailing ? (IntegerToString(TrailStartPoints) + " / " + IntegerToString(TrailDistancePoints) + " / " + IntegerToString(TrailStepPoints)) : "OFF") + " pts", DashX, y, clrWhite); y += dy;
   Label("l10","Positions : " + IntegerToString(CountPos()), DashX, y, clrWhite); y += dy;
   Label("l11","Float P/L : " + DoubleToString(pl, 2), DashX, y, pl >= 0 ? clrLime : clrTomato); y += dy;
   Label("l12","Signals   : " + IntegerToString(g_signals) + "   Rejected: " + IntegerToString(g_rejected), DashX, y, clrWhite); y += dy;
   Label("l13","Last      : " + g_last, DashX, y, clrKhaki, 8);

   if(ShowVirtualLines)
   {
      if(g_armed) { HLine("vb", g_buyLvl, clrLime); HLine("vs", g_sellLvl, clrTomato); }
      else { ObjectDelete(0, PFX + "vb"); ObjectDelete(0, PFX + "vs"); }
   }
   ChartRedraw(0);
}
//+------------------------------------------------------------------+
