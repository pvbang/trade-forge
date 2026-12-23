#property copyright "Copyright 2025, Nas Hunter"
#property version   "1.60"
#property strict

#include <Trade/Trade.mqh>
#include <Trade/OrderInfo.mqh>

//--- Public Inputs (exact original names, types, defaults, and group layout)
input group "=== Info Panel ===="
input bool   ShowInfoPanel           = true;
input bool   HidePanelDuringBacktest = true;
input int    PanelRefreshSeconds     = 60;

input group "=== Common Trading Inputs ===="
input double GlobalRiskMultiplier    = 1.0;
input double ManualBalance           = 0.0;
input int    A_LotSizeMethod         = 0;          // 0 = Balance Risk %, 1 = Fixed Lot
input string TradeComment            = "NasHunter";
input int    BaseMagicNumber         = 3000;

input group "=== Trailing Stop Throttle ===="
input bool   TSL_UseDelay            = false;
input int    TSL_DelaySeconds        = 5;

input group "=== Trading Filters ===="
input bool   AvoidWeekendTrading     = true;
input bool   CloseOrdersOnWeekend    = true;
input bool   CloseTradesFridayEH     = true;

input group "=== NFP Filter ===="
input bool   NFPFilterOn             = true;
input int    StopBeforeMin           = 30;
input int    StartTradingMin         = 30;
input bool   ClosePendingNFP         = true;
input bool   CloseOpenNFP            = true;
input bool   RestorePendingAfterNFP  = true;

input group "=== Strategy Selection ===="
input bool   A_Order1Enabled         = false;
input bool   A_Order2Enabled         = false;
input bool   A_Order3Enabled         = false;
input bool   A_Order4Enabled         = false;
input bool   A_Order5Enabled         = true;
input bool   A_Order6Enabled         = false;
input bool   A_Order7Enabled         = false;
input bool   A_Order8Enabled         = false;

input group "=== Fixed Lot Size Inputs ===="
input double A_FixedLotSize1         = 0.01;
input double A_FixedLotSize2         = 0.01;
input double A_FixedLotSize3         = 0.01;
input double A_FixedLotSize4         = 0.01;
input double A_FixedLotSize5         = 0.01;
input double A_FixedLotSize6         = 0.01;
input double A_FixedLotSize7         = 0.01;
input double A_FixedLotSize8         = 0.01;

//--- Hardcoded NFP Dates (104 release dates, 2018.01..2026.09 @ 15:30 broker time)
const string g_nfpDateStrings[104] = {
   "2018.01.05","2018.02.02","2018.03.09","2018.04.06","2018.05.04","2018.06.01",
   "2018.07.06","2018.08.03","2018.09.07","2018.10.05","2018.11.02","2018.12.07",
   "2019.01.04","2019.02.01","2019.03.08","2019.04.05","2019.05.03","2019.06.07",
   "2019.07.05","2019.08.02","2019.09.06","2019.10.04","2019.11.01","2019.12.06",
   "2020.01.10","2020.02.07","2020.03.06","2020.04.03","2020.05.08","2020.06.05",
   "2020.07.02","2020.08.07","2020.09.04","2020.10.02","2020.11.06","2020.12.04",
   "2021.01.08","2021.02.05","2021.03.05","2021.04.02","2021.05.07","2021.06.04",
   "2021.07.02","2021.08.06","2021.09.03","2021.10.08","2021.11.05","2021.12.03",
   "2022.01.07","2022.02.04","2022.03.04","2022.04.01","2022.05.06","2022.06.03",
   "2022.07.08","2022.08.05","2022.09.02","2022.10.07","2022.11.04","2022.12.02",
   "2023.01.06","2023.02.03","2023.03.10","2023.04.07","2023.05.05","2023.06.02",
   "2023.07.07","2023.08.04","2023.09.01","2023.10.06","2023.11.03","2023.12.08",
   "2024.01.05","2024.02.02","2024.03.08","2024.04.05","2024.05.03","2024.06.07",
   "2024.07.05","2024.08.02","2024.09.06","2024.10.04","2024.11.01","2024.12.06",
   "2025.01.10","2025.02.07","2025.03.07","2025.04.04","2025.05.02","2025.06.06",
   "2025.07.03","2025.08.01","2025.09.05","2025.11.20","2025.12.16",
   "2026.01.09","2026.02.11","2026.03.06","2026.04.03","2026.05.08","2026.06.05",
   "2026.07.02","2026.08.07","2026.09.04"
};

const string g_panelPrefix    = "NasHunter_Panel_";
const string g_strategyNames[8] = {
   "Strategy 1", "Strategy 2", "Strategy 3", "Strategy 4",
   "Strategy 5", "Strategy 6", "Strategy 7", "Strategy 8"
};
const int    g_tradeStartHour = 1;
const int    g_tradeStopHour  = 22;

struct StrategySpec
{
   bool   enabled;
   int    magic;
   double fixedLot;
   double riskPct;
   double slPct;
   double tslPct;
   double offsetPct;
   double bufferPct;
};

StrategySpec g_specs[8];
CTrade       g_trades[8];
COrderInfo   g_orderInfo;

//--- Indicator handles & trigger guards
int      g_atrHandle14   = INVALID_HANDLE;
int      g_atrHandle50   = INVALID_HANDLE;
datetime g_lastBar1      = 0;
datetime g_lastBar2      = 0;
datetime g_lastBar6      = 0;
datetime g_lastDay3      = 0;
datetime g_lastDay4      = 0;
datetime g_lastDay5      = 0;
datetime g_lastDay7      = 0;
datetime g_lastDay8      = 0;

//--- Trailing stop tracking & throttle state
ulong    g_tslTickets[];
double   g_tslExtremes[];
ulong    g_tslDelayTickets[];
datetime g_tslLastModTime[];

//--- NFP filter & saved pending order state
datetime g_nfpTimes[];
int      g_nfpIdx             = 0;
bool     g_nfpBlocked         = false;
datetime g_activeNfpTime      = 0;
datetime g_nextNfpTime        = 0;
string   g_nfpStatusMsg       = "";
bool     g_pendingSavedForNFP = false;
datetime g_nfpDeleteTime      = 0;

long            g_savedMagic[];
ENUM_ORDER_TYPE g_savedType[];
double          g_savedVol[];
double          g_savedPrice[];
double          g_savedSL[];
double          g_savedTP[];
datetime        g_savedExp[];
string          g_savedComment[];

//--- Panel throttle
datetime g_lastPanelUpdate = 0;

//+------------------------------------------------------------------+
//| General Utility & Formatting Helpers                             |
//+------------------------------------------------------------------+
bool ShouldShowPanel()
{
   return (ShowInfoPanel && (!HidePanelDuringBacktest || MQLInfoInteger(MQL_TESTER) == 0));
}

bool IsWeekend()
{
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   return (dt.day_of_week == 6 || dt.day_of_week == 0);
}

datetime CalcDayMidnight(const MqlDateTime &dt)
{
   MqlDateTime dayStart = dt;
   dayStart.hour = 0;
   dayStart.min  = 0;
   dayStart.sec  = 0;
   return StructToTime(dayStart);
}

double NormPrice(const double price)
{
   return NormalizeDouble(price, (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS));
}

double MinStopDistance()
{
   double point      = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   long   stopsLevel = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   double raw        = (double)stopsLevel * point;
   return (raw > 0.0) ? raw : (10.0 * point);
}

string BuildOrderComment(const int stratIndex1Based)
{
   return TradeComment + "_S" + IntegerToString(stratIndex1Based);
}

//+------------------------------------------------------------------+
//| Position, Order & Risk Sizing Helpers                            |
//+------------------------------------------------------------------+
int CountPendingOrders(const int magic, const ENUM_ORDER_TYPE type)
{
   int count = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong ticket = OrderGetTicket(i);
      g_orderInfo.Select(ticket);
      if(ticket == 0)
         continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol)
         continue;
      if(OrderGetInteger(ORDER_MAGIC) != (long)magic)
         continue;
      if((ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE) == type)
         count++;
   }
   return count;
}

int CountOpenPositions(const int magic, const ENUM_POSITION_TYPE type)
{
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(PositionGetTicket(i) == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol)
         continue;
      if(PositionGetInteger(POSITION_MAGIC) != (long)magic)
         continue;
      if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) == type)
         count++;
   }
   return count;
}

bool HasPendingOrderNearPrice(const int magic, const ENUM_ORDER_TYPE type,
                              const double targetPrice, const double tolPct)
{
   double tol = (tolPct * targetPrice) / 100.0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong ticket = OrderGetTicket(i);
      g_orderInfo.Select(ticket);
      if(ticket == 0)
         continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol)
         continue;
      if(OrderGetInteger(ORDER_MAGIC) != (long)magic)
         continue;
      if((ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE) != type)
         continue;
      if(MathAbs(OrderGetDouble(ORDER_PRICE_OPEN) - targetPrice) <= tol)
         return true;
   }
   return false;
}

ulong FindFirstPendingOrder(const int magic, const ENUM_ORDER_TYPE type)
{
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong ticket = OrderGetTicket(i);
      g_orderInfo.Select(ticket);
      if(ticket == 0)
         continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol)
         continue;
      if(OrderGetInteger(ORDER_MAGIC) != (long)magic)
         continue;
      if((ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE) == type)
         return ticket;
   }
   return 0;
}

void DeletePendingOrdersByMagic(const int stratIdx)
{
   int magic = g_specs[stratIdx].magic;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong ticket = OrderGetTicket(i);
      g_orderInfo.Select(ticket);
      if(ticket == 0)
         continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol)
         continue;
      if(OrderGetInteger(ORDER_MAGIC) == (long)magic)
         g_trades[stratIdx].OrderDelete(ticket);
   }
}

void DeleteAllEAPendingOrders()
{
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong ticket = OrderGetTicket(i);
      g_orderInfo.Select(ticket);
      if(ticket == 0)
         continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol)
         continue;
      long magic = OrderGetInteger(ORDER_MAGIC);
      for(int k = 0; k < 8; k++)
      {
         if(magic == (long)g_specs[k].magic)
         {
            g_trades[k].OrderDelete(ticket);
            break;
         }
      }
   }
}

void CloseAllEAPositions()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(PositionGetTicket(i) == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol)
         continue;
      long magic = PositionGetInteger(POSITION_MAGIC);
      for(int k = 0; k < 8; k++)
      {
         if(magic == (long)g_specs[k].magic)
         {
            g_trades[k].PositionClose((ulong)PositionGetInteger(POSITION_TICKET));
            break;
         }
      }
   }
}

double EstimateRequiredMargin(const double lots, const double price)
{
   double contractSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_CONTRACT_SIZE);
   if(contractSize <= 0.0)
      contractSize = 100000.0;
   long   lev          = AccountInfoInteger(ACCOUNT_LEVERAGE);
   double leverage     = (lev > 0) ? (double)lev : 30.0;
   double initMargin   = SymbolInfoDouble(_Symbol, SYMBOL_MARGIN_INITIAL);
   double marginFactor = (initMargin > 0.0) ? initMargin : 1.0;
   return ((contractSize * lots * price) / leverage) * marginFactor;
}

bool HasSufficientFreeMargin(const double requiredMargin)
{
   double freeMargin = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   if(freeMargin <= 0.0)
      return false;
   double req = requiredMargin;
   if(req <= 0.0)
      req = MathMax(0.01 * AccountInfoDouble(ACCOUNT_BALANCE), 10.0);
   return (freeMargin >= req);
}

double CalcLotSize(const double riskDist, const int stratIdx)
{
   double volStep  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double volMin   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double volMax   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double volLimit = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_LIMIT);

   if(A_LotSizeMethod == 1)
   {
      if(volStep == 0.0)
         return 0.0;
      double v = g_specs[stratIdx].fixedLot;
      if(volLimit != 0.0) v = MathMin(v, volLimit);
      if(volMax   != 0.0) v = MathMin(v, volMax);
      if(volMin   != 0.0) v = MathMax(v, volMin);
      double steps = MathRound(v / volStep);
      return NormalizeDouble(volStep * steps, 2);
   }

   double bal      = (ManualBalance > 0.0) ? ManualBalance : AccountInfoDouble(ACCOUNT_BALANCE);
   double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double tickVal  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   if(tickSize == 0.0)
      return 0.0;

   double riskPerStep = (riskDist / tickSize) * tickVal * volStep;
   if(riskPerStep == 0.0)
      return 0.0;

   double riskMoney = (g_specs[stratIdx].riskPct * GlobalRiskMultiplier * bal) / 100.0;
   double steps     = MathFloor(riskMoney / riskPerStep);
   double lots      = volStep * steps;
   if(volLimit != 0.0) lots = MathMin(lots, volLimit);
   if(volMax   != 0.0) lots = MathMin(lots, volMax);
   if(volMin   != 0.0) lots = MathMax(lots, volMin);
   return NormalizeDouble(lots, 2);
}

//+------------------------------------------------------------------+
//| Trailing Stop Tracking & Throttle Helpers                        |
//+------------------------------------------------------------------+
double GetTrackedExtreme(const ulong ticket, const double fallbackPrice)
{
   int sz = ArraySize(g_tslTickets);
   for(int i = 0; i < sz; i++)
      if(g_tslTickets[i] == ticket)
         return g_tslExtremes[i];
   return fallbackPrice;
}

void UpdateTrackedExtreme(const ulong ticket, const double val)
{
   int sz = ArraySize(g_tslTickets);
   for(int i = 0; i < sz; i++)
   {
      if(g_tslTickets[i] == ticket)
      {
         g_tslExtremes[i] = val;
         return;
      }
   }
   ArrayResize(g_tslTickets,  sz + 1);
   ArrayResize(g_tslExtremes, sz + 1);
   g_tslTickets[sz]  = ticket;
   g_tslExtremes[sz] = val;
}

bool CanModifyTSL(const ulong ticket)
{
   if(!TSL_UseDelay || TSL_DelaySeconds <= 0)
      return true;
   int sz = ArraySize(g_tslDelayTickets);
   for(int i = 0; i < sz; i++)
      if(g_tslDelayTickets[i] == ticket)
         return ((TimeCurrent() - g_tslLastModTime[i]) >= (long)TSL_DelaySeconds);
   return true;
}

void MarkTSLModified(const ulong ticket)
{
   if(!TSL_UseDelay)
      return;
   int sz = ArraySize(g_tslDelayTickets);
   for(int i = 0; i < sz; i++)
   {
      if(g_tslDelayTickets[i] == ticket)
      {
         g_tslLastModTime[i] = TimeCurrent();
         return;
      }
   }
   ArrayResize(g_tslDelayTickets, sz + 1);
   ArrayResize(g_tslLastModTime,  sz + 1);
   g_tslDelayTickets[sz] = ticket;
   g_tslLastModTime[sz]  = TimeCurrent();
}

void CleanStaleTSLArrays()
{
   for(int i = ArraySize(g_tslTickets) - 1; i >= 0; i--)
   {
      if(!PositionSelectByTicket(g_tslTickets[i]))
      {
         int sz = ArraySize(g_tslTickets);
         for(int j = i; j < sz - 1; j++)
         {
            g_tslTickets[j]  = g_tslTickets[j + 1];
            g_tslExtremes[j] = g_tslExtremes[j + 1];
         }
         ArrayResize(g_tslTickets,  sz - 1);
         ArrayResize(g_tslExtremes, sz - 1);
      }
   }

   for(int i = ArraySize(g_tslDelayTickets) - 1; i >= 0; i--)
   {
      if(!PositionSelectByTicket(g_tslDelayTickets[i]))
      {
         int sz = ArraySize(g_tslDelayTickets);
         for(int j = i; j < sz - 1; j++)
         {
            g_tslDelayTickets[j] = g_tslDelayTickets[j + 1];
            g_tslLastModTime[j]  = g_tslLastModTime[j + 1];
         }
         ArrayResize(g_tslDelayTickets, sz - 1);
         ArrayResize(g_tslLastModTime,  sz - 1);
      }
   }
}

void RunTrailingStops()
{
   double point  = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   int    digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);

   for(int k = 0; k < 8; k++)
   {
      double trailPct = g_specs[k].tslPct;
      if(trailPct == 0.0)
         continue;

      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         if(PositionGetTicket(i) == 0)
            continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol)
            continue;
         if(PositionGetInteger(POSITION_MAGIC) != (long)g_specs[k].magic)
            continue;

         ulong  ticket    = (ulong)PositionGetInteger(POSITION_TICKET);
         double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
         double tp        = PositionGetDouble(POSITION_TP);
         double curSL     = PositionGetDouble(POSITION_SL);
         long   posType   = PositionGetInteger(POSITION_TYPE);
         double newSL     = 0.0;

         if(posType == POSITION_TYPE_SELL)
         {
            double low0 = iLow(_Symbol, PERIOD_M1, 0);
            double low1 = iLow(_Symbol, PERIOD_M1, 1);
            if(low0 <= 0.0 || low1 <= 0.0)
               continue;

            double minLow  = MathMin(low0, low1);
            double tracked = GetTrackedExtreme(ticket, openPrice);
            if(tracked > minLow)
            {
               UpdateTrackedExtreme(ticket, minLow);
               tracked = minLow;
            }
            newSL = NormalizeDouble(tracked + (trailPct * tracked) / 100.0, digits);
            if(newSL == 0.0)
               continue;
            if(curSL != 0.0 && (curSL - newSL) < point)
               continue;
         }
         else if(posType == POSITION_TYPE_BUY)
         {
            double high0 = iHigh(_Symbol, PERIOD_M1, 0);
            double high1 = iHigh(_Symbol, PERIOD_M1, 1);
            if(high0 <= 0.0 || high1 <= 0.0)
               continue;

            double maxHigh = MathMax(high0, high1);
            double tracked = GetTrackedExtreme(ticket, openPrice);
            if(maxHigh > tracked)
            {
               UpdateTrackedExtreme(ticket, maxHigh);
               tracked = maxHigh;
            }
            newSL = NormalizeDouble((trailPct * tracked) / (-100.0) + tracked, digits);
            if(newSL <= curSL)
               continue;
            if((newSL - curSL) < point)
               continue;
         }
         else
            continue;

         if(!CanModifyTSL(ticket))
            continue;
         MarkTSLModified(ticket);
         g_trades[k].PositionModify(ticket, newSL, tp);
      }
   }
}

//+------------------------------------------------------------------+
//| UI Panel Creation, Formatting & Update                           |
//+------------------------------------------------------------------+
void CreateOrSetLabel(const string name, const int x, const int y, const string text,
                      const color clr, const int fontSize, const bool isTitleFont)
{
   if(ObjectFind(0, name) < 0)
   {
      ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0.0);
      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
      ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, name, OBJPROP_BACK, false);
   }
   ObjectSetString(0, name, OBJPROP_FONT, isTitleFont ? "Arial Bold Italic" : "Consolas");
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, fontSize);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
}

void CreatePanel()
{
   int xBase   = 10;
   int yBase   = 20;
   int rowH    = 19;
   int fsTitle = 16;
   int fsHdr   = 10;
   int fsTot   = 10;
   int fsRow   = 10;
   int colStat = 100;
   int colPnl  = 70;
   int bgW     = colStat + colPnl + 75 + 20; // 265
   int bgH     = (rowH * 5) * 3 + 10 + 18;   // 295 + 18px bottom band for Telegram handle

   string bgName = g_panelPrefix + "BG";
   if(ObjectFind(0, bgName) < 0)
   {
      ObjectCreate(0, bgName, OBJ_RECTANGLE_LABEL, 0, 0, 0.0);
      ObjectSetInteger(0, bgName, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, bgName, OBJPROP_XDISTANCE, 4);
      ObjectSetInteger(0, bgName, OBJPROP_YDISTANCE, 14);
      ObjectSetInteger(0, bgName, OBJPROP_XSIZE, bgW);
      ObjectSetInteger(0, bgName, OBJPROP_YSIZE, bgH);
      ObjectSetInteger(0, bgName, OBJPROP_BGCOLOR, clrBlack);
      ObjectSetInteger(0, bgName, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, bgName, OBJPROP_COLOR, clrDeepSkyBlue);
      ObjectSetInteger(0, bgName, OBJPROP_STYLE, STYLE_SOLID);
      ObjectSetInteger(0, bgName, OBJPROP_WIDTH, 1);
      ObjectSetInteger(0, bgName, OBJPROP_BACK, false);
      ObjectSetInteger(0, bgName, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, bgName, OBJPROP_HIDDEN, true);
   }

   CreateOrSetLabel(g_panelPrefix + "Title",    xBase, yBase,           "NAS HUNTER",    clrWhiteSmoke, fsTitle, true);
   CreateOrSetLabel(g_panelPrefix + "NFP_Name", xBase, rowH * 2 + yBase,"UPCOMING NFP:", clrWhiteSmoke, fsRow,   false);
   CreateOrSetLabel(g_panelPrefix + "NFP_Next", xBase, rowH * 3 + yBase,"...",           clrWhiteSmoke, fsRow,   false);
   CreateOrSetLabel(g_panelPrefix + "H_Name",   xBase,                  rowH * 5 + yBase, "Strategies", clrWhiteSmoke, fsHdr, false);
   CreateOrSetLabel(g_panelPrefix + "H_Status", xBase + colStat,        rowH * 5 + yBase, "Status",     clrWhiteSmoke, fsHdr, false);
   CreateOrSetLabel(g_panelPrefix + "H_PnL",    xBase + colStat + colPnl,rowH * 5 + yBase,"PnL",        clrWhiteSmoke, fsHdr, false);

   int rowY = rowH * 6; // 114
   for(int i = 0; i < 8; i++)
   {
      int y = rowY + (i * rowH) + yBase;
      string idx = IntegerToString(i);
      CreateOrSetLabel(g_panelPrefix + "Name"   + idx, xBase,                   y, g_strategyNames[i], clrWhiteSmoke, fsRow, false);
      CreateOrSetLabel(g_panelPrefix + "Status" + idx, xBase + colStat,         y, "...",              clrSilver,     fsRow, false);
      CreateOrSetLabel(g_panelPrefix + "PnL"    + idx, xBase + colStat + colPnl,y, "...",              clrWhiteSmoke, fsRow, false);
   }

   int totY = (rowH * 16 - rowH * 2) + yBase; // 286
   CreateOrSetLabel(g_panelPrefix + "TotalName", xBase,                    totY,      "TOTAL", clrWhiteSmoke, fsTot, false);
   CreateOrSetLabel(g_panelPrefix + "TotalPnL",  xBase + colStat + colPnl, totY,      "...",   clrWhiteSmoke, fsTot, false);
   CreateOrSetLabel(g_panelPrefix + "Telegram",  xBase,                    totY + 19, "@REALSHARPCODE @OFFICIALSHARPCODE", clrDeepSkyBlue, 8, false);
   ChartRedraw(0);
}

string FormatCurrency(const double value)
{
   string curr = AccountInfoString(ACCOUNT_CURRENCY);
   string sym;
   if(curr == "USD")      sym = "$";
   else if(curr == "EUR") sym = "€";
   else if(curr == "GBP") sym = "£";
   else if(curr == "JPY") sym = "¥";
   else if(curr == "AUD") sym = "A$";
   else if(curr == "CAD") sym = "C$";
   else if(curr == "CHF") sym = "CHF ";
   else if(curr == "NZD") sym = "NZ$";
   else if(curr == "CNY") sym = "¥";
   else if(curr == "HKD") sym = "HK$";
   else if(curr == "SGD") sym = "S$";
   else if(curr == "ZAR") sym = "R";
   else if(curr == "INR") sym = "₹";
   else                   sym = curr + " ";

   if(value < 0.0)
      return "-" + sym + DoubleToString(MathAbs(value), 2);
   string prefix = (value > 0.0) ? "+" : "";
   return prefix + sym + DoubleToString(value, 2);
}

void UpdatePanel()
{
   datetime now = TimeCurrent();
   if(PanelRefreshSeconds > 0 && (now - g_lastPanelUpdate) < PanelRefreshSeconds)
      return;
   g_lastPanelUpdate = now;

   double totalPnL = 0.0;
   for(int i = 0; i < 8; i++)
   {
      string idxStr    = IntegerToString(i);
      string statusObj = g_panelPrefix + "Status" + idxStr;
      string pnlObj    = g_panelPrefix + "PnL"    + idxStr;

      ObjectSetString(0, statusObj, OBJPROP_TEXT, g_specs[i].enabled ? "ON" : "OFF");
      ObjectSetInteger(0, statusObj, OBJPROP_COLOR, g_specs[i].enabled ? clrDeepSkyBlue : clrSilver);

      double rowPnL = 0.0;
      HistorySelect(0, TimeCurrent());
      int deals = HistoryDealsTotal();
      for(int k = 0; k < deals; k++)
      {
         ulong ticket = HistoryDealGetTicket(k);
         if(ticket == 0) continue;
         if(HistoryDealGetString(ticket, DEAL_SYMBOL) != _Symbol) continue;
         if((int)HistoryDealGetInteger(ticket, DEAL_MAGIC) != g_specs[i].magic) continue;
         if(HistoryDealGetInteger(ticket, DEAL_ENTRY) == DEAL_ENTRY_IN) continue;
         rowPnL += HistoryDealGetDouble(ticket, DEAL_PROFIT)
                 + HistoryDealGetDouble(ticket, DEAL_SWAP)
                 + HistoryDealGetDouble(ticket, DEAL_COMMISSION);
      }

      for(int p = PositionsTotal() - 1; p >= 0; p--)
      {
         if(PositionGetTicket(p) == 0) continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != (long)g_specs[i].magic) continue;
         rowPnL += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      }

      totalPnL += rowPnL;
      ObjectSetString(0, pnlObj, OBJPROP_TEXT, FormatCurrency(rowPnL));
      ObjectSetInteger(0, pnlObj, OBJPROP_COLOR, (rowPnL >= 0.0) ? clrDeepSkyBlue : clrSilver);
   }

   string nfpStatusObj = g_panelPrefix + "NFP_Status";
   string nfpNextObj   = g_panelPrefix + "NFP_Next";
   if(NFPFilterOn)
   {
      ObjectSetString(0, nfpStatusObj, OBJPROP_TEXT, g_nfpBlocked ? "BLOCKED" : "ON");
      ObjectSetInteger(0, nfpStatusObj, OBJPROP_COLOR, g_nfpBlocked ? clrSilver : clrDeepSkyBlue);

      string nextStr = (g_nextNfpTime > 0) ? TimeToString(g_nextNfpTime, TIME_DATE | TIME_MINUTES) : "-";
      ObjectSetString(0, nfpNextObj, OBJPROP_TEXT, nextStr);
      ObjectSetInteger(0, nfpNextObj, OBJPROP_COLOR, g_nfpBlocked ? clrSilver : clrWhiteSmoke);
   }
   else
   {
      ObjectSetString(0, nfpStatusObj, OBJPROP_TEXT, "OFF");
      ObjectSetInteger(0, nfpStatusObj, OBJPROP_COLOR, clrSilver);
      ObjectSetString(0, nfpNextObj, OBJPROP_TEXT, "-");
      ObjectSetInteger(0, nfpNextObj, OBJPROP_COLOR, clrWhiteSmoke);
   }

   ObjectSetString(0, g_panelPrefix + "TotalPnL", OBJPROP_TEXT, FormatCurrency(totalPnL));
   ObjectSetInteger(0, g_panelPrefix + "TotalPnL", OBJPROP_COLOR, (totalPnL >= 0.0) ? clrDeepSkyBlue : clrSilver);
   ChartRedraw(0);
}

//+------------------------------------------------------------------+
//| NFP Filter & Post-NFP Pending Order Restore                      |
//+------------------------------------------------------------------+
void SnapshotPendingForNFP()
{
   g_nfpDeleteTime = TimeCurrent();
   ArrayResize(g_savedMagic,   0);
   ArrayResize(g_savedType,    0);
   ArrayResize(g_savedPrice,   0);
   ArrayResize(g_savedSL,      0);
   ArrayResize(g_savedTP,      0);
   ArrayResize(g_savedVol,     0);
   ArrayResize(g_savedExp,     0);
   ArrayResize(g_savedComment, 0);

   int ordTotal = OrdersTotal();
   for(int i = 0; i < ordTotal; i++)
   {
      if(OrderGetTicket(i) == 0)
         continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol)
         continue;

      ENUM_ORDER_TYPE otype = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if(otype != ORDER_TYPE_BUY_STOP && otype != ORDER_TYPE_SELL_STOP)
         continue;

      long omagic = OrderGetInteger(ORDER_MAGIC);
      if(omagic == (long)g_specs[5].magic) // Strategy 6 excluded
         continue;

      int idx = ArraySize(g_savedMagic);
      ArrayResize(g_savedMagic,   idx + 1);
      ArrayResize(g_savedType,    idx + 1);
      ArrayResize(g_savedPrice,   idx + 1);
      ArrayResize(g_savedSL,      idx + 1);
      ArrayResize(g_savedTP,      idx + 1);
      ArrayResize(g_savedVol,     idx + 1);
      ArrayResize(g_savedExp,     idx + 1);
      ArrayResize(g_savedComment, idx + 1);

      g_savedMagic[idx]   = omagic;
      g_savedType[idx]    = otype;
      g_savedPrice[idx]   = OrderGetDouble(ORDER_PRICE_OPEN);
      g_savedSL[idx]      = OrderGetDouble(ORDER_SL);
      g_savedTP[idx]      = OrderGetDouble(ORDER_TP);
      g_savedVol[idx]     = OrderGetDouble(ORDER_VOLUME_INITIAL);
      g_savedExp[idx]     = (datetime)OrderGetInteger(ORDER_TIME_EXPIRATION);
      g_savedComment[idx] = OrderGetString(ORDER_COMMENT);
   }
   g_pendingSavedForNFP = true;
}

void RestoreSavedNFPOrders()
{
   int cnt = ArraySize(g_savedMagic);
   for(int i = 0; i < cnt; i++)
   {
      long            sMagic   = g_savedMagic[i];
      ENUM_ORDER_TYPE sType    = g_savedType[i];
      double          sPrice   = g_savedPrice[i];
      double          sSL      = g_savedSL[i];
      double          sTP      = g_savedTP[i];
      double          sVol     = g_savedVol[i];
      datetime        sExp     = g_savedExp[i];
      string          sComment = g_savedComment[i];

      if(sExp != 0 && sExp <= TimeCurrent())
         continue;

      double ask     = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      double bid     = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      double minDist = MinStopDistance();

      if(sType == ORDER_TYPE_BUY_STOP && ask + minDist >= sPrice)
         continue;
      if(sType == ORDER_TYPE_SELL_STOP && sPrice >= bid - minDist)
         continue;

      if(g_nfpDeleteTime > 0)
      {
         int shift      = iBarShift(_Symbol, PERIOD_M1, g_nfpDeleteTime, true);
         int startCount = (shift <= 0 ? 0 : shift) + 1;
         int hiIdx      = iHighest(_Symbol, PERIOD_M1, MODE_HIGH, startCount, 0);
         int loIdx      = iLowest(_Symbol, PERIOD_M1, MODE_LOW,   startCount, 0);
         if(hiIdx >= 0 && loIdx >= 0)
         {
            double barHigh = iHigh(_Symbol, PERIOD_M1, hiIdx);
            double barLow  = iLow(_Symbol,  PERIOD_M1, loIdx);
            if(barHigh > 0.0 && barLow > 0.0)
            {
               if(sType == ORDER_TYPE_BUY_STOP  && barHigh >= sPrice) continue;
               if(sType == ORDER_TYPE_SELL_STOP && sPrice  >= barLow) continue;
            }
         }
      }

      if(HasPendingOrderNearPrice((int)sMagic, sType, sPrice, 0.01))
         continue;

      int stratIdx = -1;
      for(int k = 0; k < 8; k++)
      {
         if(sMagic == (long)g_specs[k].magic)
         {
            stratIdx = k;
            break;
         }
      }
      if(stratIdx < 0 || sVol <= 0.0)
         continue;

      if(!HasSufficientFreeMargin(EstimateRequiredMargin(sVol, sPrice)))
         continue;

      g_trades[stratIdx].OrderOpen(_Symbol, sType, sVol, 0.0,
                                   NormPrice(sPrice), NormPrice(sSL), NormPrice(sTP),
                                   ORDER_TIME_SPECIFIED, sExp, sComment);
   }

   ArrayResize(g_savedMagic,   0);
   ArrayResize(g_savedType,    0);
   ArrayResize(g_savedPrice,   0);
   ArrayResize(g_savedSL,      0);
   ArrayResize(g_savedTP,      0);
   ArrayResize(g_savedVol,     0);
   ArrayResize(g_savedExp,     0);
   ArrayResize(g_savedComment, 0);
   g_pendingSavedForNFP = false;
   g_nfpDeleteTime      = 0;
}

bool CheckAndHandleNFPBlock()
{
   if(!NFPFilterOn)
      return false;

   bool     blocked = false;
   datetime now     = TimeCurrent();

   if(MQLInfoInteger(MQL_TESTER) != 0)
   {
      if(g_nfpBlocked && (now - g_activeNfpTime) < PeriodSeconds(PERIOD_M1) * StartTradingMin)
      {
         blocked = true;
      }
      else
      {
         g_nfpBlocked = false;
         int sz = ArraySize(g_nfpTimes);
         while(g_nfpIdx < sz && g_nfpTimes[g_nfpIdx] < now)
            g_nfpIdx++;
         if(g_nfpIdx < sz)
         {
            datetime nfpTime = g_nfpTimes[g_nfpIdx];
            g_nextNfpTime = nfpTime;
            if((nfpTime - now) < PeriodSeconds(PERIOD_M1) * StopBeforeMin)
            {
               g_activeNfpTime = nfpTime;
               g_nfpBlocked    = true;
               if(g_nfpStatusMsg == "" || g_nfpStatusMsg == "Printed")
                  g_nfpStatusMsg = "Trading disabled - upcoming NFP (hardcoded): "
                                 + TimeToString(nfpTime, TIME_DATE | TIME_MINUTES);
               blocked = true;
            }
         }
      }
   }
   else
   {
      if(g_nfpBlocked && (now - g_activeNfpTime) < PeriodSeconds(PERIOD_M1) * StartTradingMin)
      {
         blocked = true;
      }
      else
      {
         g_nfpBlocked = false;
         MqlCalendarValue values[];
         int total = CalendarValueHistory(values, now, now + 100 * PeriodSeconds(PERIOD_D1), NULL, NULL);
         for(int i = 0; i < total; i++)
         {
            MqlCalendarEvent ev;
            CalendarEventById(values[i].event_id, ev);
            if(ev.importance != CALENDAR_IMPORTANCE_HIGH)
               continue;

            MqlCalendarCountry country;
            CalendarCountryById(ev.country_id, country);
            if(StringFind(country.currency, "USD") < 0)
               continue;
            if(StringFind(ev.name, "Nonfarm Payrolls") < 0)
               continue;

            datetime evTime = values[i].time;
            g_nextNfpTime = evTime;
            if((evTime - now) >= PeriodSeconds(PERIOD_M1) * StopBeforeMin)
               break;

            g_activeNfpTime = evTime;
            g_nfpBlocked    = true;
            if(g_nfpStatusMsg == "" || g_nfpStatusMsg == "Printed")
               g_nfpStatusMsg = "Trading disabled - upcoming NFP: " + ev.name;
            blocked = true;
            break;
         }
      }
   }

   if(!blocked)
      return false;

   if(RestorePendingAfterNFP && ClosePendingNFP && !g_pendingSavedForNFP)
      SnapshotPendingForNFP();

   if(ClosePendingNFP)
      DeleteAllEAPendingOrders();
   if(CloseOpenNFP)
      CloseAllEAPositions();

   if(g_nfpStatusMsg != "Printed")
      g_nfpStatusMsg = "Printed";
   return true;
}

//+------------------------------------------------------------------+
//| Shared Strategy Order Placement Helper                           |
//+------------------------------------------------------------------+
void TryPlaceStopOrder(const int stratIdx, const ENUM_ORDER_TYPE type,
                       const double entry, const double sl, const datetime exp)
{
   double bufPct = g_specs[stratIdx].bufferPct;
   double ask    = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid    = SymbolInfoDouble(_Symbol, SYMBOL_BID);

   if(type == ORDER_TYPE_BUY_STOP)
   {
      if(ask > entry - (bufPct * entry / 100.0))
         return;
      if(ask + MinStopDistance() >= entry)
         return;
   }
   else
   {
      if(entry + (bufPct * entry / 100.0) > bid)
         return;
      if(entry >= bid - MinStopDistance())
         return;
   }

   double normEntry = NormPrice(entry);
   double normSL    = NormPrice(sl);
   double riskDist  = (type == ORDER_TYPE_BUY_STOP) ? (entry - sl) : (sl - entry);
   if(riskDist <= 0.0)
      return;

   double lots = CalcLotSize(riskDist, stratIdx);
   if(!HasSufficientFreeMargin(EstimateRequiredMargin(lots, entry)))
      return;

   if(lots <= 0.0)
      return;

   g_trades[stratIdx].OrderOpen(_Symbol, type, lots, 0.0,
                                normEntry, normSL, NormPrice(0.0),
                                ORDER_TIME_SPECIFIED, exp, BuildOrderComment(stratIdx + 1));
}

//+------------------------------------------------------------------+
//| Individual Strategy Engines (Strategies 1..8)                    |
//+------------------------------------------------------------------+
void RunSwingBreakout(const int stratIdx, const ENUM_TIMEFRAMES tf, datetime &lastBar, const bool inSession)
{
   if(!g_specs[stratIdx].enabled)
      return;

   datetime bar0 = iTime(_Symbol, tf, 0);
   if(lastBar == bar0)
      return;
   lastBar = bar0;
   if(!inSession)
      return;

   int magic     = g_specs[stratIdx].magic;
   int buyTotal  = CountPendingOrders(magic, ORDER_TYPE_BUY_STOP)  + CountOpenPositions(magic, POSITION_TYPE_BUY);
   int sellTotal = CountPendingOrders(magic, ORDER_TYPE_SELL_STOP) + CountOpenPositions(magic, POSITION_TYPE_SELL);
   datetime exp  = bar0 + 300 * PeriodSeconds(tf);
   double offPct = g_specs[stratIdx].offsetPct;
   double bufPct = g_specs[stratIdx].bufferPct;
   double slPct  = g_specs[stratIdx].slPct;

   if(buyTotal < 1)
   {
      double swingHigh = 0.0;
      double maxH      = 0.0;
      for(int shift = 0; shift < 200; shift++)
      {
         double h = iHigh(_Symbol, tf, shift);
         if(shift > 100 && iHighest(_Symbol, tf, MODE_HIGH, 201, shift - 100) == shift && h > maxH)
         {
            swingHigh = h;
            break;
         }
         maxH = MathMax(h, maxH);
      }
      if(swingHigh > 0.0)
      {
         double entry = swingHigh - (offPct * swingHigh / 100.0);
         if(!HasPendingOrderNearPrice(magic, ORDER_TYPE_BUY_STOP, entry, bufPct))
            TryPlaceStopOrder(stratIdx, ORDER_TYPE_BUY_STOP, entry, entry * (1.0 - slPct / 100.0), exp);
      }
   }

   if(sellTotal < 1)
   {
      double swingLow = DBL_MAX;
      double minL     = DBL_MAX;
      for(int shift = 0; shift < 200; shift++)
      {
         double l = iLow(_Symbol, tf, shift);
         if(shift > 100 && iLowest(_Symbol, tf, MODE_LOW, 201, shift - 100) == shift && l < minL)
         {
            swingLow = l;
            break;
         }
         minL = MathMin(l, minL);
      }
      if(swingLow > 0.0 && swingLow < DBL_MAX)
      {
         double entry = swingLow + (offPct * swingLow / 100.0);
         if(!HasPendingOrderNearPrice(magic, ORDER_TYPE_SELL_STOP, entry, bufPct))
            TryPlaceStopOrder(stratIdx, ORDER_TYPE_SELL_STOP, entry, entry * (1.0 + slPct / 100.0), exp);
      }
   }
}

void RunPrevBarBreakout(const int stratIdx, const ENUM_TIMEFRAMES tf, datetime &lastDay,
                        const MqlDateTime &dt, const datetime dayMidnight, const bool inSession)
{
   if(!g_specs[stratIdx].enabled || !inSession)
      return;
   if(dt.hour < 1 || (dt.hour == 1 && dt.min < 5))
      return;
   if(lastDay == dayMidnight)
      return;

   DeletePendingOrdersByMagic(stratIdx);

   double prevHigh = iHigh(_Symbol, tf, 1);
   double prevLow  = iLow(_Symbol, tf, 1);
   if(prevHigh <= 0.0 || prevLow <= 0.0)
      return;

   double curHigh = iHigh(_Symbol, tf, 0);
   double curLow  = iLow(_Symbol, tf, 0);
   datetime exp   = dayMidnight + 86400 + 3600 + 300;
   int magic      = g_specs[stratIdx].magic;
   double offPct  = g_specs[stratIdx].offsetPct;
   double bufPct  = g_specs[stratIdx].bufferPct;
   double slPct   = g_specs[stratIdx].slPct;

   int buyTotal  = CountPendingOrders(magic, ORDER_TYPE_BUY_STOP)  + CountOpenPositions(magic, POSITION_TYPE_BUY);
   int sellTotal = CountPendingOrders(magic, ORDER_TYPE_SELL_STOP) + CountOpenPositions(magic, POSITION_TYPE_SELL);

   if(prevHigh > curHigh && buyTotal < 1)
   {
      double entry = prevHigh - (offPct * prevHigh / 100.0);
      if(!HasPendingOrderNearPrice(magic, ORDER_TYPE_BUY_STOP, entry, bufPct))
         TryPlaceStopOrder(stratIdx, ORDER_TYPE_BUY_STOP, entry, entry * (1.0 - slPct / 100.0), exp);
   }

   if(curLow > prevLow && sellTotal < 1)
   {
      double entry = prevLow + (offPct * prevLow / 100.0);
      if(!HasPendingOrderNearPrice(magic, ORDER_TYPE_SELL_STOP, entry, bufPct))
         TryPlaceStopOrder(stratIdx, ORDER_TYPE_SELL_STOP, entry, entry * (1.0 + slPct / 100.0), exp);
   }

   lastDay = dayMidnight;
}

void RunInsideBarDaily(const MqlDateTime &dt, const datetime dayMidnight, const bool inSession)
{
   const int stratIdx = 4; // Strategy 5
   if(!g_specs[stratIdx].enabled || !inSession)
      return;
   if(dt.hour < 1 || (dt.hour == 1 && dt.min < 10))
      return;
   if(g_lastDay5 == dayMidnight)
      return;

   DeletePendingOrdersByMagic(stratIdx);

   double h1 = iHigh(_Symbol, PERIOD_D1, 1);
   double l1 = iLow(_Symbol,  PERIOD_D1, 1);
   double h2 = iHigh(_Symbol, PERIOD_D1, 2);
   double l2 = iLow(_Symbol,  PERIOD_D1, 2);
   if(h1 <= 0.0 || l1 <= 0.0 || h2 <= 0.0 || l2 <= 0.0)
      return;

   if(h2 > h1 && l1 > l2)
   {
      datetime exp   = dayMidnight + 86400 + 3600 + 600;
      double h0      = iHigh(_Symbol, PERIOD_D1, 0);
      double l0      = iLow(_Symbol,  PERIOD_D1, 0);
      int    magic   = g_specs[stratIdx].magic;
      double offPct  = g_specs[stratIdx].offsetPct;
      double bufPct  = g_specs[stratIdx].bufferPct;
      double slPct   = g_specs[stratIdx].slPct;

      int buyTotal  = CountPendingOrders(magic, ORDER_TYPE_BUY_STOP)  + CountOpenPositions(magic, POSITION_TYPE_BUY);
      int sellTotal = CountPendingOrders(magic, ORDER_TYPE_SELL_STOP) + CountOpenPositions(magic, POSITION_TYPE_SELL);

      if(buyTotal < 1 && h2 > h0)
      {
         double entry = h2 + (offPct * h2 / 100.0);
         if(!HasPendingOrderNearPrice(magic, ORDER_TYPE_BUY_STOP, entry, bufPct))
            TryPlaceStopOrder(stratIdx, ORDER_TYPE_BUY_STOP, entry,
                              (slPct > 0.0) ? entry * (1.0 - slPct / 100.0) : l2, exp);
      }
      if(sellTotal < 1 && l0 > l2)
      {
         double entry = l2 - (offPct * l2 / 100.0);
         if(!HasPendingOrderNearPrice(magic, ORDER_TYPE_SELL_STOP, entry, bufPct))
            TryPlaceStopOrder(stratIdx, ORDER_TYPE_SELL_STOP, entry,
                              (slPct > 0.0) ? entry * (1.0 + slPct / 100.0) : h2, exp);
      }
   }

   g_lastDay5 = dayMidnight;
}

void ModifyStrat6PendingOrder(const ulong ticket, const double newPrice, const double newSL, const datetime exp)
{
   if(!g_orderInfo.Select(ticket))
      return;

   double point    = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   double curPrice = OrderGetDouble(ORDER_PRICE_OPEN);
   double curSL    = OrderGetDouble(ORDER_SL);
   double curTP    = OrderGetDouble(ORDER_TP);
   if(point > MathAbs(curPrice - newPrice) &&
      point > MathAbs(curSL - newSL) &&
      point > MathAbs(curTP))
      return;

   g_trades[5].OrderModify(ticket, NormPrice(newPrice), NormPrice(newSL), NormPrice(0.0), ORDER_TIME_SPECIFIED, exp);
}

void RunAtrChannelBreakout(const bool inSession)
{
   const int stratIdx = 5; // Strategy 6
   if(!g_specs[stratIdx].enabled || !inSession || g_atrHandle14 == INVALID_HANDLE)
      return;

   datetime bar0 = iTime(_Symbol, PERIOD_H1, 0);
   if(g_lastBar6 == bar0)
      return;
   g_lastBar6 = bar0;

   double atrBuf[];
   if(CopyBuffer(g_atrHandle14, 0, 0, 3, atrBuf) < 2)
      return;
   double atr = atrBuf[1];
   if(atr <= 0.0)
      return;

   double close1 = iClose(_Symbol, PERIOD_H1, 1);
   if(close1 <= 0.0)
      return;

   double band      = atr * 4.0;
   double buyEntry  = close1 + band;
   double sellEntry = close1 - band;
   double slPct     = g_specs[stratIdx].slPct;
   double bufPct    = g_specs[stratIdx].bufferPct;
   double buySL     = buyEntry  - (slPct * buyEntry  / 100.0);
   double sellSL    = sellEntry + (slPct * sellEntry / 100.0);
   datetime exp     = bar0 + 300 * PeriodSeconds(PERIOD_H1);
   int magic        = g_specs[stratIdx].magic;

   double ask     = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid     = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double minDist = MinStopDistance();

   ulong buyTicket = FindFirstPendingOrder(magic, ORDER_TYPE_BUY_STOP);
   if(buyTicket != 0)
   {
      if(ask <= buyEntry - (bufPct * buyEntry / 100.0) && (ask + minDist) < buyEntry)
         ModifyStrat6PendingOrder(buyTicket, buyEntry, buySL, exp);
      else
         g_trades[stratIdx].OrderDelete(buyTicket);
   }
   else
   {
      int buyTotal = CountPendingOrders(magic, ORDER_TYPE_BUY_STOP) + CountOpenPositions(magic, POSITION_TYPE_BUY);
      if(buyTotal < 1)
         TryPlaceStopOrder(stratIdx, ORDER_TYPE_BUY_STOP, buyEntry, buySL, exp);
   }

   ulong sellTicket = FindFirstPendingOrder(magic, ORDER_TYPE_SELL_STOP);
   if(sellTicket != 0)
   {
      if(bid >= sellEntry + (bufPct * sellEntry / 100.0) && sellEntry < (bid - minDist))
         ModifyStrat6PendingOrder(sellTicket, sellEntry, sellSL, exp);
      else
         g_trades[stratIdx].OrderDelete(sellTicket);
   }
   else
   {
      int sellTotal = CountPendingOrders(magic, ORDER_TYPE_SELL_STOP) + CountOpenPositions(magic, POSITION_TYPE_SELL);
      if(sellTotal < 1)
         TryPlaceStopOrder(stratIdx, ORDER_TYPE_SELL_STOP, sellEntry, sellSL, exp);
   }
}

void RunNarrowRangeBreakout(const int stratIdx, const ENUM_TIMEFRAMES tf, const int barCount,
                            datetime &lastDay, const MqlDateTime &dt, const datetime dayMidnight, const bool inSession)
{
   if(!g_specs[stratIdx].enabled || !inSession)
      return;
   if(dt.hour < 1 || (dt.hour == 1 && dt.min < 5))
      return;
   if(lastDay == dayMidnight)
      return;

   DeletePendingOrdersByMagic(stratIdx);

   double barHigh = iHigh(_Symbol, tf, 1);
   double barLow  = iLow(_Symbol,  tf, 1);
   if(barHigh <= 0.0 || barLow <= 0.0)
   {
      lastDay = dayMidnight;
      return;
   }

   double range1 = barHigh - barLow;
   for(int k = 2; k <= barCount; k++)
   {
      double hk = iHigh(_Symbol, tf, k);
      double lk = iLow(_Symbol,  tf, k);
      if(hk <= 0.0 || lk <= 0.0 || range1 > (hk - lk))
      {
         lastDay = dayMidnight;
         return;
      }
   }

   datetime exp   = dayMidnight + 86400 + 3600 + 300;
   double h0      = iHigh(_Symbol, tf, 0);
   double l0      = iLow(_Symbol,  tf, 0);
   int    magic   = g_specs[stratIdx].magic;
   double offPct  = g_specs[stratIdx].offsetPct;
   double bufPct  = g_specs[stratIdx].bufferPct;
   double slPct   = g_specs[stratIdx].slPct;

   int buyTotal  = CountPendingOrders(magic, ORDER_TYPE_BUY_STOP)  + CountOpenPositions(magic, POSITION_TYPE_BUY);
   int sellTotal = CountPendingOrders(magic, ORDER_TYPE_SELL_STOP) + CountOpenPositions(magic, POSITION_TYPE_SELL);

   if(buyTotal < 1 && barHigh > h0)
   {
      double entry = barHigh + (offPct * barHigh / 100.0);
      if(!HasPendingOrderNearPrice(magic, ORDER_TYPE_BUY_STOP, entry, bufPct))
         TryPlaceStopOrder(stratIdx, ORDER_TYPE_BUY_STOP, entry,
                           (slPct > 0.0) ? entry * (1.0 - slPct / 100.0) : barLow, exp);
   }

   if(sellTotal < 1 && l0 > barLow)
   {
      double entry = barLow - (offPct * barLow / 100.0);
      if(!HasPendingOrderNearPrice(magic, ORDER_TYPE_SELL_STOP, entry, bufPct))
         TryPlaceStopOrder(stratIdx, ORDER_TYPE_SELL_STOP, entry,
                           (slPct > 0.0) ? entry * (1.0 + slPct / 100.0) : barHigh, exp);
   }

   lastDay = dayMidnight;
}

void ExecuteStrategies()
{
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   int  hour        = dt.hour;
   datetime dayMid  = CalcDayMidnight(dt);
   bool inSession   = (hour >= g_tradeStartHour) && (g_tradeStopHour == 0 || hour < g_tradeStopHour);
   if(AvoidWeekendTrading && IsWeekend())
      inSession = false;

   if(AvoidWeekendTrading && IsWeekend())
   {
      if(CloseOrdersOnWeekend)
         DeleteAllEAPendingOrders();
   }
   else if(hour < g_tradeStartHour)
   {
      DeleteAllEAPendingOrders();
   }
   else if(g_tradeStopHour != 0 && hour >= g_tradeStopHour)
   {
      DeleteAllEAPendingOrders();
      if(CloseTradesFridayEH && dt.day_of_week == 5)
         CloseAllEAPositions();
   }

   RunSwingBreakout(0, PERIOD_M5,  g_lastBar1, inSession);                // Strategy 1
   RunSwingBreakout(1, PERIOD_M12, g_lastBar2, inSession);                // Strategy 2
   RunPrevBarBreakout(2, PERIOD_D1, g_lastDay3, dt, dayMid, inSession);   // Strategy 3
   RunPrevBarBreakout(3, PERIOD_W1, g_lastDay4, dt, dayMid, inSession);   // Strategy 4
   RunInsideBarDaily(dt, dayMid, inSession);                              // Strategy 5
   RunAtrChannelBreakout(inSession);                                      // Strategy 6
   RunNarrowRangeBreakout(6, PERIOD_D1, 7, g_lastDay7, dt, dayMid, inSession); // Strategy 7 (NR7)
   RunNarrowRangeBreakout(7, PERIOD_W1, 4, g_lastDay8, dt, dayMid, inSession); // Strategy 8 (NR4)
}

//+------------------------------------------------------------------+
//| Expert Lifecycle Events                                          |
//+------------------------------------------------------------------+
int OnInit()
{
   const bool   enabled[8]  = {A_Order1Enabled, A_Order2Enabled, A_Order3Enabled, A_Order4Enabled,
                               A_Order5Enabled, A_Order6Enabled, A_Order7Enabled, A_Order8Enabled};
   const double fixedLot[8] = {A_FixedLotSize1, A_FixedLotSize2, A_FixedLotSize3, A_FixedLotSize4,
                               A_FixedLotSize5, A_FixedLotSize6, A_FixedLotSize7, A_FixedLotSize8};
   const double riskPct[8]  = {0.64, 0.38, 1.0, 0.29, 0.21, 0.45, 0.25, 0.17};
   const double slPct[8]    = {0.15, 0.15, 0.15, 0.40, 0.15, 0.15, 0.15, 0.15};
   const double offPct[8]   = {0.01, 0.01, 0.01, 0.01, 0.01, 0.00, 0.01, 0.01};

   for(int i = 0; i < 8; i++)
   {
      g_specs[i].enabled   = enabled[i];
      g_specs[i].magic     = BaseMagicNumber + i + 1;
      g_specs[i].fixedLot  = fixedLot[i];
      g_specs[i].riskPct   = riskPct[i];
      g_specs[i].slPct     = slPct[i];
      g_specs[i].tslPct    = slPct[i];
      g_specs[i].offsetPct = offPct[i];
      g_specs[i].bufferPct = 0.01;

      g_trades[i].SetExpertMagicNumber(g_specs[i].magic);
      g_trades[i].SetDeviationInPoints(10);
      g_trades[i].SetTypeFilling(ORDER_FILLING_FOK);
      g_trades[i].SetMarginMode();
      g_trades[i].LogLevel(MQLInfoInteger(MQL_OPTIMIZATION) ? LOG_LEVEL_NO
                           : (MQLInfoInteger(MQL_TESTER) ? LOG_LEVEL_ALL : LOG_LEVEL_ERRORS));
   }

   if(A_Order6Enabled)
   {
      g_atrHandle14 = iATR(NULL, PERIOD_H1, 14);
      g_atrHandle50 = iATR(NULL, PERIOD_H1, 50);
   }

   TesterHideIndicators(true);
   ChartSetInteger(0, CHART_MODE, CHART_CANDLES);
   ChartSetInteger(0, CHART_SHOW_GRID, false);
   ChartRedraw(0);

   ArrayResize(g_nfpTimes, 104);
   for(int i = 0; i < 104; i++)
      g_nfpTimes[i] = StringToTime(g_nfpDateStrings[i]) + 54000 + 1800; // 15:30

   g_lastBar1 = 0; g_lastBar2 = 0; g_lastBar6 = 0;
   g_lastDay3 = 0; g_lastDay4 = 0; g_lastDay5 = 0; g_lastDay7 = 0; g_lastDay8 = 0;
   g_nfpIdx   = 0;
   g_nfpBlocked         = false;
   g_activeNfpTime      = 0;
   g_nextNfpTime        = 0;
   g_nfpStatusMsg       = "";
   g_pendingSavedForNFP = false;
   g_nfpDeleteTime      = 0;
   g_lastPanelUpdate    = 0;

   ArrayResize(g_tslTickets,      0);
   ArrayResize(g_tslExtremes,     0);
   ArrayResize(g_tslDelayTickets, 0);
   ArrayResize(g_tslLastModTime,  0);

   if(ShouldShowPanel())
      CreatePanel();

   if(!SymbolSelect(_Symbol, true))
      return INIT_FAILED;

   return INIT_SUCCEEDED;
}

void OnTick()
{
   CleanStaleTSLArrays();
   RunTrailingStops();

   if(ShouldShowPanel())
      UpdatePanel();

   if(CheckAndHandleNFPBlock())
      return;

   if(g_nfpStatusMsg != "")
      g_nfpStatusMsg = "";

   if(RestorePendingAfterNFP && g_pendingSavedForNFP)
      RestoreSavedNFPOrders();

   ExecuteStrategies();
}

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(id == CHARTEVENT_CHART_CHANGE && ShouldShowPanel())
      UpdatePanel();
}

void OnDeinit(const int reason)
{
   if(g_atrHandle14 != INVALID_HANDLE) IndicatorRelease(g_atrHandle14);
   if(g_atrHandle50 != INVALID_HANDLE) IndicatorRelease(g_atrHandle50);
   ObjectsDeleteAll(0, g_panelPrefix, -1, -1);
   ChartRedraw(0);
}
//+------------------------------------------------------------------+
