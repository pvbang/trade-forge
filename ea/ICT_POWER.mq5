//+------------------------------------------------------------------+
//|                                            ICT_POWER.mq5  |
//|  MT5 port of "ICT Power Of Three | Flux Charts" (Pine Script v5)  |
//|  Original (c) fluxchart - Mozilla Public License 2.0             |
//|  https://mozilla.org/MPL/2.0/                                    |
//+------------------------------------------------------------------+
#property copyright "Port of (c) fluxchart - MPL 2.0"
#property version   "1.00"
#property description "ICT Power Of Three: Accumulation -> Manipulation -> Distribution"
#property indicator_chart_window
#property indicator_buffers 0
#property indicator_plots   0

//--- enums
enum ENUM_ALGO_MODE   { ALGO_SMALL_MANIPULATION, // Small Manipulation
                        ALGO_SHORT_ACCUMULATION, // Short Accumulation
                        ALGO_BIG_MANIPULATION }; // Big Manipulation
enum ENUM_BREAKOUT    { BRK_CLOSE, // Close
                        BRK_WICK };// Wick
enum ENUM_TPSL_LAYOUT { LAYOUT_DEFAULT, // Default
                        LAYOUT_ALT };   // Alternative
enum ENUM_TPSL_METHOD { METHOD_DYNAMIC, // Dynamic
                        METHOD_FIXED }; // Fixed
enum ENUM_RISK        { RISK_HIGHEST, RISK_HIGH, RISK_NORMAL, RISK_LOW, RISK_LOWEST };
enum ENUM_DASH_POS    { DASH_TOP_RIGHT,    // Top Right
                        DASH_RIGHT_CENTER, // Right Center
                        DASH_TOP_CENTER }; // Top Center

//--- inputs
input group "General Configuration"
input ENUM_ALGO_MODE   InpAlgoMode  = ALGO_SMALL_MANIPULATION; // Algorithm Mode
input ENUM_BREAKOUT    InpBreakout  = BRK_WICK;                // Breakout Method

input group "TP / SL"
input bool             InpShowTPSL  = true;           // Enabled
input ENUM_TPSL_LAYOUT InpLayout    = LAYOUT_DEFAULT; // TP / SL Layout
input ENUM_TPSL_METHOD InpMethod    = METHOD_DYNAMIC; // TP / SL Method
input ENUM_RISK        InpRisk      = RISK_NORMAL;    // Risk (Dynamic method)
input double           InpTPPercent = 0.3;            // Take Profit % (Fixed)
input double           InpSLPercent = 0.4;            // Stop Loss % (Fixed)

input group "Backtesting Dashboard"
input bool             InpDash      = true;           // Enabled
input ENUM_DASH_POS    InpDashPos   = DASH_TOP_CENTER;// Position
input color            InpDashBg    = C'27,31,43';    // Background

input group "Visuals"
input bool             InpShowZones = true;           // Show Zones
input color            InpAccColor  = C'52,53,39';    // Accumulation zone color
input color            InpManColor  = C'49,28,39';    // Manipulation zone color
input color            InpBuyColor  = C'76,175,80';   // Buy
input color            InpSellColor = C'255,82,82';   // Sell
input color            InpTextColor = clrWhite;       // Text

input group "Alerts"
input bool             InpBuyAlert  = true;           // Buy Signal
input bool             InpSellAlert = true;           // Sell Signal
input bool             InpTPAlert   = true;           // Take-Profit Signal
input bool             InpSLAlert   = true;           // Stop-Loss Signal
input bool             InpPopup     = true;           // Popup alert
input bool             InpPush      = false;          // Push notification

//--- constants (same as Pine)
#define MAX_DIST     4800
#define MAX_PO3      75
#define ATR_LEN      50
#define ACC_EXPAND   0.5
#define RR_RATIO     0.86

//--- state machine
enum ENUM_PO3_STATE
  {
   ST_WAIT_ACC,      // Waiting For Accumulation
   ST_WAIT_ACC_END,  // Waiting For Accumulation End
   ST_WAIT_MANIP,    // Waiting For Manipulation
   ST_WAIT_DIST,     // Waiting For Distribution
   ST_ENTRY,         // Entry Taken
   ST_TP,            // Take Profit
   ST_SL,            // Stop Loss
   ST_DONE           // Done
  };

struct PO3
  {
   ENUM_PO3_STATE state;
   datetime       startTime;
   double         accTop, accBottom, accEndTop, accEndBottom;
   int            accStartIdx, accEndIdx;
   double         manTop, manBottom;
   int            manStartIdx, manEndIdx;
   int            manDir;      // 1 = bullish, -1 = bearish
   double         slTarget, tpTarget;
   int            entryType;   // 1 = long, -1 = short, 0 = none
   datetime       entryTime, exitTime;
   double         entryPrice, exitPrice;
   int            entryIdx;
   double         entryHigh, entryLow;

   void Init(const datetime t)
     {
      state       = ST_WAIT_ACC;
      startTime   = t;
      accTop = accBottom = accEndTop = accEndBottom = EMPTY_VALUE;
      accStartIdx = -1;  accEndIdx = -1;
      manTop = manBottom = EMPTY_VALUE;
      manStartIdx = -1;  manEndIdx = -1;
      manDir      = 0;
      slTarget = tpTarget = EMPTY_VALUE;
      entryType   = 0;
      entryTime   = 0;   exitTime = 0;
      entryPrice  = EMPTY_VALUE;  exitPrice = EMPTY_VALUE;
      entryIdx    = -1;
      entryHigh   = EMPTY_VALUE;  entryLow = EMPTY_VALUE;
     }
  };

//--- globals
PO3    g_list[];            // chronological: newest = last element
double g_atr[];
int    g_next      = 0;     // next bar index to process
bool   g_alertsOn  = false; // Pine: initRun == false
int    g_accLen    = 40;
double g_accMult   = 5.0;
double g_manMult   = 0.6;
double g_slMult    = 5.0;
int    g_dashW     = 0, g_dashH = 0;

//+------------------------------------------------------------------+
int OnInit()
  {
   g_accLen  = (InpAlgoMode == ALGO_SMALL_MANIPULATION) ? 40 : 11;
   g_accMult = (InpAlgoMode == ALGO_SHORT_ACCUMULATION) ? 2.0 : 5.0;
   g_manMult = (InpAlgoMode == ALGO_SMALL_MANIPULATION) ? 0.6 : 1.0;
   switch(InpRisk)
     {
      case RISK_HIGHEST: g_slMult = 9.5; break;
      case RISK_HIGH:    g_slMult = 6.0; break;
      case RISK_NORMAL:  g_slMult = 5.0; break;
      case RISK_LOW:     g_slMult = 4.0; break;
      case RISK_LOWEST:  g_slMult = 1.5; break;
     }
   IndicatorSetString(INDICATOR_SHORTNAME, "ICT POWER");
   return(INIT_SUCCEEDED);
  }

void OnDeinit(const int reason)
  {
   ObjectsDeleteAll(0, "PO3_");
   ChartRedraw();
  }

//+------------------------------------------------------------------+
//| helpers                                                          |
//+------------------------------------------------------------------+
void Notify(const string what)
  {
   string m = _Symbol + " " + EnumToString((ENUM_TIMEFRAMES)_Period) + " | ICT POWER: " + what;
   if(InpPopup) Alert(m);
   if(InpPush)  SendNotification(m);
  }

double TrueRange(const int j, const double &high[], const double &low[], const double &close[])
  {
   if(j == 0) return high[0] - low[0];
   return MathMax(high[j] - low[j], MathMax(MathAbs(high[j] - close[j-1]), MathAbs(low[j] - close[j-1])));
  }

void MkRect(const string nm, const datetime t1, const double p1, const datetime t2, const double p2, const color c)
  {
   if(ObjectCreate(0, nm, OBJ_RECTANGLE, 0, t1, p1, t2, p2))
     {
      ObjectSetInteger(0, nm, OBJPROP_COLOR, c);
      ObjectSetInteger(0, nm, OBJPROP_FILL, true);
      ObjectSetInteger(0, nm, OBJPROP_BACK, true);
      ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
     }
  }

void MkLine(const string nm, const datetime t1, const double p1, const datetime t2, const double p2, const color c)
  {
   if(ObjectCreate(0, nm, OBJ_TREND, 0, t1, p1, t2, p2))
     {
      ObjectSetInteger(0, nm, OBJPROP_COLOR, c);
      ObjectSetInteger(0, nm, OBJPROP_STYLE, STYLE_DASH);
      ObjectSetInteger(0, nm, OBJPROP_WIDTH, 1);
      ObjectSetInteger(0, nm, OBJPROP_RAY_RIGHT, false);
      ObjectSetInteger(0, nm, OBJPROP_BACK, false);
      ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
     }
  }

void MkText(const string nm, const datetime t, const double p, const string txt, const color c,
            const ENUM_ANCHOR_POINT anchor, const int size = 8)
  {
   if(ObjectCreate(0, nm, OBJ_TEXT, 0, t, p))
     {
      ObjectSetString(0, nm, OBJPROP_TEXT, txt);
      ObjectSetString(0, nm, OBJPROP_FONT, "Arial");
      ObjectSetInteger(0, nm, OBJPROP_FONTSIZE, size);
      ObjectSetInteger(0, nm, OBJPROP_COLOR, c);
      ObjectSetInteger(0, nm, OBJPROP_ANCHOR, anchor);
      ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
     }
  }

void MkArrow(const string nm, const datetime t, const double p, const int code, const color c,
             const ENUM_ARROW_ANCHOR anchor)
  {
   if(ObjectCreate(0, nm, OBJ_ARROW, 0, t, p))
     {
      ObjectSetInteger(0, nm, OBJPROP_ARROWCODE, code);
      ObjectSetInteger(0, nm, OBJPROP_COLOR, c);
      ObjectSetInteger(0, nm, OBJPROP_ANCHOR, anchor);
      ObjectSetInteger(0, nm, OBJPROP_WIDTH, 1);
      ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
     }
  }

// Pine plotshape equivalent (SL circle / TP cross) drawn once at the exit bar
void DrawExitMarker(const datetime t, const double barHigh, const double barLow, const bool above,
                    const int code, const color clr, const string txt, const double atr)
  {
   string nm = "PO3_S_" + IntegerToString((long)t) + "_" + txt;
   double off = (atr == EMPTY_VALUE ? 0.0 : atr * 0.6);
   if(above)
     {
      MkArrow(nm, t, barHigh, code, clr, ANCHOR_BOTTOM);
      MkText(nm + "_t", t, barHigh + off, txt, InpTextColor, ANCHOR_LOWER, 7);
     }
   else
     {
      MkArrow(nm, t, barLow, code, clr, ANCHOR_TOP);
      MkText(nm + "_t", t, barLow - off, txt, InpTextColor, ANCHOR_UPPER, 7);
     }
  }

//+------------------------------------------------------------------+
//| Core logic for ONE confirmed bar (Pine: barstate.isconfirmed)    |
//+------------------------------------------------------------------+
void StepPO3(PO3 &p, const int i, const datetime &time[], const double &high[],
             const double &low[], const double &close[])
  {
   const double a     = g_atr[i];
   const bool   atrOk = (a != EMPTY_VALUE);

   // ta.highest / ta.lowest over accumulationLength (includes current bar)
   const bool hlOk = (i >= g_accLen - 1);
   double hh = 0, ll = 0;
   if(hlOk)
     {
      hh = high[i];
      ll = low[i];
      for(int j = i - g_accLen + 1; j < i; j++)
        {
         if(high[j] > hh) hh = high[j];
         if(low[j]  < ll) ll = low[j];
        }
     }

   const double highB = (InpBreakout == BRK_WICK) ? high[i] : close[i];
   const double lowB  = (InpBreakout == BRK_WICK) ? low[i]  : close[i];

   // ---- Find Accumulation
   if(p.state == ST_WAIT_ACC)
     {
      if(hlOk && atrOk && (hh - ll) <= a * g_accMult)
        {
         p.state       = ST_WAIT_ACC_END;
         p.accStartIdx = i - g_accLen;
         p.accEndIdx   = i;
         p.accTop      = hh + a * ACC_EXPAND;
         p.accBottom   = ll - a * ACC_EXPAND;
        }
     }
   if(p.state == ST_WAIT_ACC_END)
     {
      if(highB > p.accTop || lowB < p.accBottom)
        {
         p.state         = ST_WAIT_MANIP;
         p.accEndTop     = highB;
         p.accEndBottom  = lowB;
        }
      else
         p.accEndIdx = i;
     }

   // ---- Find Manipulation
   if(p.state == ST_WAIT_MANIP)
     {
      if(i > p.accEndIdx && atrOk)
        {
         if(highB > p.accTop + a * g_manMult)
           {
            p.state         = ST_WAIT_DIST;
            p.manDir        = 1;
            p.manStartIdx   = p.accEndIdx;
            p.manEndIdx     = i;
            p.manTop        = highB;
            p.manBottom     = p.accEndBottom;
           }
         else if(lowB < p.accBottom - a * g_manMult)
           {
            p.state         = ST_WAIT_DIST;
            p.manDir        = -1;
            p.manStartIdx   = p.accEndIdx;
            p.manEndIdx     = i;
            p.manTop        = p.accEndTop;
            p.manBottom     = lowB;
           }
        }
     }

   // ---- Distribution -> Entry
   if(p.state == ST_WAIT_DIST)
     {
      p.state      = ST_ENTRY;
      p.entryTime  = time[i];
      p.entryIdx   = i;
      p.entryPrice = close[i];
      p.entryHigh  = high[i];
      p.entryLow   = low[i];
      if(p.manDir == -1) // Bearish manipulation -> Long
        {
         p.entryType = 1;
         if(g_alertsOn && InpBuyAlert) Notify("Buy Signal");
         if(InpMethod == METHOD_FIXED)
           {
            p.slTarget = p.entryPrice * (1.0 - InpSLPercent / 100.0);
            p.tpTarget = p.entryPrice * (1.0 + InpTPPercent / 100.0);
           }
         else
           {
            p.slTarget = p.entryPrice - a * g_slMult;
            p.tpTarget = p.entryPrice + MathAbs(p.entryPrice - p.slTarget) * RR_RATIO;
           }
        }
      else               // Bullish manipulation -> Short
        {
         p.entryType = -1;
         if(g_alertsOn && InpSellAlert) Notify("Sell Signal");
         if(InpMethod == METHOD_FIXED)
           {
            p.slTarget = p.entryPrice * (1.0 + InpSLPercent / 100.0);
            p.tpTarget = p.entryPrice * (1.0 - InpTPPercent / 100.0);
           }
         else
           {
            p.slTarget = p.entryPrice + a * g_slMult;
            p.tpTarget = p.entryPrice - MathAbs(p.entryPrice - p.slTarget) * RR_RATIO;
           }
        }
     }

   // ---- Entry Taken: check TP / SL (SL is evaluated after TP, so it wins if both hit)
   if(p.state == ST_ENTRY && time[i] > p.entryTime)
     {
      if(InpMethod == METHOD_FIXED)
        {
         // Take Profit
         if(p.entryType == 1 && ((high[i] / p.entryPrice) - 1.0) * 100.0 >= InpTPPercent)
           {
            p.exitPrice = p.entryPrice * (1.0 + InpTPPercent / 100.0);
            p.exitTime  = time[i];
            p.state     = ST_TP;
           }
         if(p.entryType == -1 && ((low[i] / p.entryPrice) - 1.0) * 100.0 <= -InpTPPercent)
           {
            p.exitPrice = p.entryPrice * (1.0 - InpTPPercent / 100.0);
            p.exitTime  = time[i];
            p.state     = ST_TP;
           }
         // Stop Loss
         if(p.entryType == 1 && ((low[i] / p.entryPrice) - 1.0) * 100.0 <= -InpSLPercent)
           {
            p.exitPrice = p.entryPrice * (1.0 - InpSLPercent / 100.0);
            p.exitTime  = time[i];
            p.state     = ST_SL;
           }
         if(p.entryType == -1 && ((high[i] / p.entryPrice) - 1.0) * 100.0 >= InpSLPercent)
           {
            p.exitPrice = p.entryPrice * (1.0 + InpSLPercent / 100.0);
            p.exitTime  = time[i];
            p.state     = ST_SL;
           }
        }
      else
        {
         // Take Profit
         if(p.entryType == 1 && high[i] >= p.tpTarget)
           {
            p.exitPrice = p.tpTarget;  p.exitTime = time[i];  p.state = ST_TP;
           }
         if(p.entryType == -1 && low[i] <= p.tpTarget)
           {
            p.exitPrice = p.tpTarget;  p.exitTime = time[i];  p.state = ST_TP;
           }
         // Stop Loss
         if(p.entryType == 1 && low[i] <= p.slTarget)
           {
            p.exitPrice = p.slTarget;  p.exitTime = time[i];  p.state = ST_SL;
           }
         if(p.entryType == -1 && high[i] >= p.slTarget)
           {
            p.exitPrice = p.slTarget;  p.exitTime = time[i];  p.state = ST_SL;
           }
        }
     }
  }

void ProcessBar(const int i, const datetime &time[], const double &high[],
                const double &low[], const double &close[])
  {
   int n = ArraySize(g_list);

   // Don't start a new PO3 while the previous one has not exited yet
   bool createNew = true;
   if(n > 0 && g_list[n-1].exitPrice == EMPTY_VALUE)
      createNew = false;

   if(createNew)
     {
      PO3 np;
      np.Init(time[i]);
      ArrayResize(g_list, n + 1, 256);
      g_list[n] = np;
      n++;
     }

   StepPO3(g_list[n-1], i, time, high, low, close);

   // ---- "Render PO3" part of the Pine script (SL / TP markers + alerts)
   const int k = n - 1;
   if(g_list[k].state == ST_SL)
     {
      if(g_alertsOn && InpSLAlert) Notify("Stop-Loss Signal");
      if(g_list[k].entryType == 1)
         DrawExitMarker(time[i], high[i], low[i], false, 159, clrRed, "SL", g_atr[i]);
      else
         DrawExitMarker(time[i], high[i], low[i], true,  159, clrRed, "SL", g_atr[i]);
      g_list[k].state = ST_DONE;
     }
   else if(g_list[k].state == ST_TP)
     {
      if(g_alertsOn && InpTPAlert) Notify("Take-Profit Signal");
      if(g_list[k].entryType == 1)
         DrawExitMarker(time[i], high[i], low[i], true,  251, clrDodgerBlue, "TP", g_atr[i]);
      else
         DrawExitMarker(time[i], high[i], low[i], false, 251, clrDodgerBlue, "TP", g_atr[i]);
      g_list[k].state = ST_DONE;
     }
  }

//+------------------------------------------------------------------+
//| Redraw zones / labels / TP-SL lines (last MAX_PO3+1 setups)      |
//+------------------------------------------------------------------+
void RedrawPO3(const datetime &time[], const int total)
  {
   ObjectsDeleteAll(0, "PO3_R_");
   const int n = ArraySize(g_list);
   if(n == 0) return;

   const int last = total - 1;
   double aLast = g_atr[last];
   if(aLast == EMPTY_VALUE) aLast = 0.0;
   const datetime futureT = time[last] + (datetime)(15 * PeriodSeconds());
   const int cnt = MathMin(MAX_PO3 + 1, n);

   for(int c = 0; c < cnt; c++)
     {
      const int    k  = n - 1 - c;
      const string id = IntegerToString(k);

      if(InpShowZones)
        {
         if(g_list[k].accEndIdx >= 0 && last - g_list[k].accStartIdx < MAX_DIST)
            MkRect("PO3_R_acc_" + id, time[MathMax(0, g_list[k].accStartIdx)], g_list[k].accTop,
                   time[g_list[k].accEndIdx], g_list[k].accBottom, InpAccColor);
         if(g_list[k].manEndIdx >= 0 && last - g_list[k].manStartIdx < MAX_DIST)
            MkRect("PO3_R_man_" + id, time[g_list[k].manStartIdx], g_list[k].manTop,
                   time[g_list[k].manEndIdx], g_list[k].manBottom, InpManColor);
        }

      if(g_list[k].entryType == 0) continue;

      // Entry label
      const double ea = (g_atr[g_list[k].entryIdx] == EMPTY_VALUE ? 0.0 : g_atr[g_list[k].entryIdx]);
      if(g_list[k].entryType == 1)
        {
         MkArrow("PO3_R_buyA_" + id, g_list[k].entryTime, g_list[k].entryLow, 233, InpBuyColor, ANCHOR_TOP);
         MkText("PO3_R_buyT_" + id, g_list[k].entryTime, g_list[k].entryLow - ea * 0.8, "Buy",
                InpBuyColor, ANCHOR_UPPER, 9);
        }
      else
        {
         MkArrow("PO3_R_selA_" + id, g_list[k].entryTime, g_list[k].entryHigh, 234, InpSellColor, ANCHOR_BOTTOM);
         MkText("PO3_R_selT_" + id, g_list[k].entryTime, g_list[k].entryHigh + ea * 0.8, "Sell",
                InpSellColor, ANCHOR_LOWER, 9);
        }

      if(!InpShowTPSL) continue;

      const datetime endT = (g_list[k].exitTime != 0 ? g_list[k].exitTime : futureT);
      const double   tp   = g_list[k].tpTarget;
      const double   sl   = g_list[k].slTarget;

      if(InpLayout == LAYOUT_ALT)
        {
         const double off = aLast / 3.0;
         MkRect("PO3_R_tpB_" + id, g_list[k].entryTime, tp + off, endT, tp - off, InpBuyColor);
         MkRect("PO3_R_slB_" + id, g_list[k].entryTime, sl + off, endT, sl - off, InpSellColor);
         MkText("PO3_R_tpT_" + id, g_list[k].entryTime, tp,
                "TAKE PROFIT (" + DoubleToString(tp, _Digits) + ")", InpTextColor, ANCHOR_LEFT, 8);
         MkText("PO3_R_slT_" + id, g_list[k].entryTime, sl,
                "STOP LOSS (" + DoubleToString(sl, _Digits) + ")", InpTextColor, ANCHOR_LEFT, 8);
        }
      else
        {
         MkLine("PO3_R_tpV_" + id, g_list[k].entryTime, g_list[k].entryPrice, g_list[k].entryTime, tp, InpBuyColor);
         MkLine("PO3_R_tpH_" + id, g_list[k].entryTime, tp, endT, tp, InpBuyColor);
         MkText("PO3_R_tpL_" + id, endT, tp, "TP", InpBuyColor, ANCHOR_RIGHT_LOWER, 8);

         MkLine("PO3_R_slV_" + id, g_list[k].entryTime, g_list[k].entryPrice, g_list[k].entryTime, sl, InpSellColor);
         MkLine("PO3_R_slH_" + id, g_list[k].entryTime, sl, endT, sl, InpSellColor);
         MkText("PO3_R_slL_" + id, endT, sl, "SL", InpSellColor, ANCHOR_RIGHT_UPPER, 8);
        }
     }
  }

//+------------------------------------------------------------------+
//| Backtesting dashboard                                            |
//+------------------------------------------------------------------+
void MkCell(const string nm, const int x, const int y, const int w, const int h,
            const string txt)
  {
   if(ObjectCreate(0, nm, OBJ_RECTANGLE_LABEL, 0, 0, 0))
     {
      ObjectSetInteger(0, nm, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, nm, OBJPROP_XDISTANCE, x);
      ObjectSetInteger(0, nm, OBJPROP_YDISTANCE, y);
      ObjectSetInteger(0, nm, OBJPROP_XSIZE, w);
      ObjectSetInteger(0, nm, OBJPROP_YSIZE, h);
      ObjectSetInteger(0, nm, OBJPROP_BGCOLOR, InpDashBg);
      ObjectSetInteger(0, nm, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, nm, OBJPROP_COLOR, clrBlack);
      ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
     }
   string lb = nm + "_t";
   if(ObjectCreate(0, lb, OBJ_LABEL, 0, 0, 0))
     {
      ObjectSetInteger(0, lb, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, lb, OBJPROP_ANCHOR, ANCHOR_CENTER);
      ObjectSetInteger(0, lb, OBJPROP_XDISTANCE, x + w / 2);
      ObjectSetInteger(0, lb, OBJPROP_YDISTANCE, y + h / 2);
      ObjectSetString(0, lb, OBJPROP_TEXT, txt);
      ObjectSetString(0, lb, OBJPROP_FONT, "Arial");
      ObjectSetInteger(0, lb, OBJPROP_FONTSIZE, 9);
      ObjectSetInteger(0, lb, OBJPROP_COLOR, clrWhite);
      ObjectSetInteger(0, lb, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, lb, OBJPROP_HIDDEN, true);
     }
  }

void DrawDashboard(const bool force)
  {
   const int cw = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
   const int ch = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS);
   if(!force && cw == g_dashW && ch == g_dashH) return;
   g_dashW = cw;  g_dashH = ch;

   ObjectsDeleteAll(0, "PO3_D_");
   if(!InpDash) return;

   // Stats (identical to Pine: an entry without exit counts as unsuccessful)
   double total = 0.0;
   int wins = 0, losses = 0;
   const int n = ArraySize(g_list);
   for(int k = 0; k < n; k++)
     {
      if(g_list[k].entryPrice == EMPTY_VALUE) continue;
      bool ok = false;
      if(g_list[k].exitPrice != EMPTY_VALUE)
        {
         const double d = MathAbs(g_list[k].entryPrice - g_list[k].exitPrice) / g_list[k].exitPrice * 100.0;
         if((g_list[k].entryType == 1 && g_list[k].exitPrice > g_list[k].entryPrice) ||
            (g_list[k].entryType == -1 && g_list[k].exitPrice < g_list[k].entryPrice))
           { total += d; ok = true; }
         else
           { total -= d; ok = false; }
        }
      if(ok) wins++; else losses++;
     }
   const int trades = wins + losses;

   const int w1 = 120, w2 = 90, rh = 20, rows = 7;
   const int tw = w1 + w2, th = rows * rh;
   int x = 5, y = 5;
   switch(InpDashPos)
     {
      case DASH_TOP_RIGHT:    x = cw - tw - 5;         y = 5;              break;
      case DASH_RIGHT_CENTER: x = cw - tw - 5;         y = (ch - th) / 2;  break;
      case DASH_TOP_CENTER:   x = (cw - tw) / 2;       y = 5;              break;
     }
   if(x < 0) x = 0;
   if(y < 0) y = 0;

   MkCell("PO3_D_h", x, y, tw, rh, "ICT POWER Backtesting");

   string lbl[6] = {"Total Entries", "Wins", "Losses", "Winrate", "Average Profit", "Total Profit"};
   string val[6];
   val[0] = IntegerToString(trades);
   val[1] = IntegerToString(wins);
   val[2] = IntegerToString(losses);
   val[3] = (trades > 0 ? DoubleToString(100.0 * wins / trades, 2) : "0") + "%";
   val[4] = (trades > 0 ? DoubleToString(total / trades, 2) : "0") + "%";
   val[5] = DoubleToString(total, 2) + "%";

   for(int r = 0; r < 6; r++)
     {
      MkCell("PO3_D_a" + IntegerToString(r), x,      y + (r + 1) * rh, w1, rh, lbl[r]);
      MkCell("PO3_D_b" + IntegerToString(r), x + w1, y + (r + 1) * rh, w2, rh, val[r]);
     }
  }

//+------------------------------------------------------------------+
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
  {
   if(id == CHARTEVENT_CHART_CHANGE)
      DrawDashboard(false);
  }

//+------------------------------------------------------------------+
int OnCalculate(const int rates_total,
                const int prev_calculated,
                const datetime &time[],
                const double &open[],
                const double &high[],
                const double &low[],
                const double &close[],
                const long &tick_volume[],
                const long &volume[],
                const int &spread[])
  {
   if(rates_total < ATR_LEN + 2)
      return(0);

   const bool full = (prev_calculated == 0);

   if(full)
     {
      ObjectsDeleteAll(0, "PO3_");
      ArrayResize(g_list, 0);
      g_alertsOn = false;
      g_next     = MathMax(0, rates_total - MAX_DIST);
     }

   // ---- ATR (Pine ta.atr = RMA of true range)
   ArrayResize(g_atr, rates_total, 1000);
   const int i0 = full ? 0 : MathMax(0, prev_calculated - 1);
   for(int i = i0; i < rates_total; i++)
     {
      if(i < ATR_LEN - 1)
         g_atr[i] = EMPTY_VALUE;
      else if(i == ATR_LEN - 1)
        {
         double s = 0.0;
         for(int j = 0; j <= i; j++)
            s += TrueRange(j, high, low, close);
         g_atr[i] = s / ATR_LEN;
        }
      else
         g_atr[i] = (g_atr[i-1] * (ATR_LEN - 1) + TrueRange(i, high, low, close)) / ATR_LEN;
     }

   // ---- process every newly confirmed bar (the forming bar rates_total-1 is skipped)
   bool processed = false;
   for(int i = g_next; i <= rates_total - 2; i++)
     {
      ProcessBar(i, time, high, low, close);
      processed = true;
     }
   if(rates_total - 1 > g_next)
      g_next = rates_total - 1;

   if(full || processed)
     {
      RedrawPO3(time, rates_total);
      DrawDashboard(true);
      ChartRedraw();
     }

   g_alertsOn = true; // alerts only fire for bars confirmed after the initial history run
   return(rates_total);
  }
//+------------------------------------------------------------------+
