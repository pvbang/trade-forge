//+------------------------------------------------------------------+
//|                                              IchimokuSignals.mq5 |
//|                         Ichimoku multi-stage trend signal tool   |
//+------------------------------------------------------------------+
#property version   "1.00"
#property indicator_chart_window
#property indicator_buffers 1
#property indicator_plots   0

//--- Hiển thị tín hiệu
input bool   InpShowStrongBuy    = true;    // Hiện Strong Buy
input bool   InpShowStrongSell   = true;    // Hiện Strong Sell
input bool   InpShowBuy          = true;    // Hiện Buy
input bool   InpShowSell         = true;    // Hiện Sell
input bool   InpShowExit         = false;   // Hiện tín hiệu Exit
input bool   InpStrongNeedsTrend = false;   // Strong cần thêm điều kiện xu hướng

input group "=== CÀI ĐẶT HIỂN THỊ ==="
input bool   InpUseArrows        = true;    // Dùng mũi tên thay cho chữ
input int    InpBuyArrow         = 233;     // Mã mũi tên Buy
input int    InpStrongBuyArrow   = 241;     // Mã mũi tên Strong Buy
input int    InpSellArrow        = 234;     // Mã mũi tên Sell
input int    InpStrongSellArrow  = 242;     // Mã mũi tên Strong Sell
input int    InpArrowSize        = 2;       // Kích thước mũi tên
input color  InpBuyColor         = clrLime;     // Màu Buy
input color  InpStrongBuyColor   = clrGreen;    // Màu Strong Buy
input color  InpSellColor        = clrRed;      // Màu Sell
input color  InpStrongSellColor  = clrDarkRed;  // Màu Strong Sell

input group "=== CÀI ĐẶT ICHIMOKU ==="
input double InpShortSens        = 0.1;     // Độ nhạy ngắn hạn
input double InpLongSens         = 0.1;     // Độ nhạy trung/dài hạn
input int    InpShortAgility     = 1;       // Số nến xác nhận ngắn hạn
input int    InpMidAgility       = 1;       // Số nến xác nhận trung hạn
input int    InpLongAgility      = 1;       // Số nến xác nhận dài hạn

//--- Chu kỳ Ichimoku
const int    PER_TENKAN = 9;
const int    PER_KIJUN  = 26;
const int    PER_SENKOU = 52;
const int    PER_SHIFT  = 26;

const string OBJ_PREFIX = "ICHS_";

//--- Buffer và mảng tính toán (tất cả đánh chỉ số tăng dần theo thời gian)
double g_signal[];
double g_tenkan[];
double g_kijun[];
double g_spanA[];
double g_spanB[];

//--- Trạng thái
int g_bullStage      = 0;
int g_bearStage      = 0;
int g_buyCount       = 0;
int g_buyExitCount   = 0;
int g_sellCount      = 0;
int g_sellExitCount  = 0;
int g_lastProcessed  = -1;

//+------------------------------------------------------------------+
void ResetState()
{
   g_bullStage     = 0;
   g_bearStage     = 0;
   g_buyCount      = 0;
   g_buyExitCount  = 0;
   g_sellCount     = 0;
   g_sellExitCount = 0;
   g_lastProcessed = -1;
}

//+------------------------------------------------------------------+
int OnInit()
{
   SetIndexBuffer(0, g_signal, INDICATOR_DATA);
   ArraySetAsSeries(g_signal, false);
   PlotIndexSetDouble(0, PLOT_EMPTY_VALUE, 0.0);

   ArraySetAsSeries(g_tenkan, false);
   ArraySetAsSeries(g_kijun,  false);
   ArraySetAsSeries(g_spanA,  false);
   ArraySetAsSeries(g_spanB,  false);

   ResetState();
   ClearObjects();
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   ClearObjects();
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
   const int firstBar = PER_SENKOU + PER_SHIFT;
   if(rates_total < firstBar + 2)
      return(0);

   ArraySetAsSeries(time,  false);
   ArraySetAsSeries(open,  false);
   ArraySetAsSeries(high,  false);
   ArraySetAsSeries(low,   false);
   ArraySetAsSeries(close, false);

   ArrayResize(g_tenkan, rates_total);
   ArrayResize(g_kijun,  rates_total);
   ArrayResize(g_spanA,  rates_total);
   ArrayResize(g_spanB,  rates_total);

   int lineStart;
   int sigStart;
   if(prev_calculated == 0)
   {
      ResetState();
      ClearObjects();
      ArrayInitialize(g_signal, 0.0);
      lineStart = PER_SENKOU;
      sigStart  = firstBar;
   }
   else
   {
      lineStart = MathMax(prev_calculated - 1, PER_SENKOU);
      sigStart  = MathMax(g_lastProcessed + 1, firstBar);
   }

   //--- Đường Ichimoku
   for(int i = lineStart; i < rates_total; i++)
   {
      g_tenkan[i] = MidChannel(high, low, i, PER_TENKAN);
      g_kijun[i]  = MidChannel(high, low, i, PER_KIJUN);
      g_spanA[i]  = (g_tenkan[i] + g_kijun[i]) / 2.0;
      g_spanB[i]  = MidChannel(high, low, i, PER_SENKOU);
      g_signal[i] = 0.0;
   }

   //--- Chỉ xử lý nến đã đóng, mỗi nến đúng một lần
   for(int i = sigStart; i < rates_total - 1; i++)
   {
      ProcessBar(i, time, open, high, low, close);
      g_lastProcessed = i;
   }

   return(rates_total);
}

//+------------------------------------------------------------------+
void ProcessBar(const int i,
                const datetime &time[],
                const double &open[],
                const double &high[],
                const double &low[],
                const double &close[])
{
   const double spanBLag = SpanBShifted(i, PER_SHIFT - 1);

   //--- Điều kiện tăng
   bool closeAboveCloud = PriceAbove(close[i], g_spanA, PER_SHIFT, i) &&
                          PriceAbove(close[i], g_spanB, PER_SHIFT, i);
   bool crossUp         = LineCross(g_tenkan, g_kijun, i);
   bool tenkanAboveKijun= g_tenkan[i] >= g_kijun[i];
   bool lagAboveCandles = PriceAbove(close[i], open, PER_SHIFT, i) &&
                          PriceAbove(open[i], close, PER_SHIFT, i);
   bool lagAboveLines   = PriceAbove(close[i], g_kijun, PER_SHIFT, i) &&
                          PriceAbove(close[i], g_tenkan, PER_SHIFT, i);
   bool tenkanUp        = LinesRising(g_tenkan, i, InpShortAgility, InpShortSens);
   bool kijunUp         = LinesRising(g_kijun,  i, InpMidAgility,   InpLongSens);
   bool spanAUp         = LinesRising(g_spanA,  i, InpLongAgility,  InpLongSens);
   bool spanBUp         = LinesRising(g_spanB,  i, InpLongAgility,  InpLongSens);
   bool cloudUp         = g_spanA[i] > g_spanB[i];
   bool cloudBullish    = g_spanA[i] > spanBLag;
   bool bullCandle      = open[i] < close[i] && PrevValue(close, i, 1) < close[i];

   //--- Điều kiện giảm
   bool closeBelowCloud = PriceBelow(close[i], g_spanA, PER_SHIFT, i) &&
                          PriceBelow(close[i], g_spanB, PER_SHIFT, i);
   bool crossDown       = LineCross(g_kijun, g_tenkan, i);
   bool tenkanBelowKijun= g_tenkan[i] <= g_kijun[i];
   bool lagBelowCandles = PriceBelow(close[i], open, PER_SHIFT, i) &&
                          PriceBelow(open[i], close, PER_SHIFT, i);
   bool lagBelowLines   = PriceBelow(close[i], g_kijun, PER_SHIFT, i) &&
                          PriceBelow(close[i], g_tenkan, PER_SHIFT, i);
   bool tenkanDown      = LinesFalling(g_tenkan, i, InpShortAgility, InpShortSens);
   bool kijunDown       = LinesFalling(g_kijun,  i, InpMidAgility,   InpLongSens);
   bool spanADown       = LinesFalling(g_spanA,  i, InpLongAgility,  InpLongSens);
   bool spanBDown       = LinesFalling(g_spanB,  i, InpLongAgility,  InpLongSens);
   bool cloudDown       = g_spanA[i] < g_spanB[i];
   bool cloudBearish    = g_spanA[i] < spanBLag;
   bool bearCandle      = open[i] > close[i] && PrevValue(close, i, 1) > close[i];

   //--- Điều kiện chính
   bool bullish = (spanAUp || spanBUp) && kijunUp && tenkanUp && closeAboveCloud &&
                  tenkanAboveKijun && lagAboveCandles && lagAboveLines &&
                  cloudUp && cloudBullish && bullCandle;

   bool bearish = (spanADown || spanBDown) && kijunDown && tenkanDown && closeBelowCloud &&
                  tenkanBelowKijun && lagBelowCandles && lagBelowLines &&
                  cloudDown && cloudBearish && bearCandle;

   bool exitBull = (PrevValue(close, i, 1) < g_kijun[i] && close[i] < g_kijun[i]) || crossDown;
   bool exitBear = (PrevValue(close, i, 1) > g_kijun[i] && close[i] > g_kijun[i]) || crossUp;

   bool tenkanKijunClose = MathAbs(Variation(MidPrice(high, low, i, PER_TENKAN),
                                             MidPrice(high, low, i, PER_KIJUN))) <= 0.05;

   //--- Máy trạng thái tăng
   if(crossUp && !lagAboveCandles && close[i] < spanBLag && g_bullStage == 0 && tenkanKijunClose)
      g_bullStage = 1;
   else if(crossDown && g_bullStage > 0)
      g_bullStage = 0;

   if(tenkanAboveKijun && lagAboveCandles && close[i] < spanBLag && g_bullStage == 1)
      g_bullStage = 2;
   else if((lagBelowCandles || lagBelowLines) && g_bullStage > 1)
      g_bullStage = 1;

   if(tenkanAboveKijun && lagAboveCandles && close[i] > spanBLag && g_bullStage == 2)
      g_bullStage = 3;
   else if(!(close[i] > SpanBShifted(i, PER_SHIFT + 1)) && g_bullStage > 2)
      g_bullStage = 2;

   //--- Máy trạng thái giảm
   if(crossDown && close[i] > spanBLag && !lagBelowCandles && g_bearStage == 0 && tenkanKijunClose)
      g_bearStage = 1;
   else if(crossUp && g_bearStage > 0)
      g_bearStage = 0;

   if(tenkanBelowKijun && lagBelowCandles && close[i] > spanBLag && g_bearStage == 1)
      g_bearStage = 2;
   else if((lagAboveCandles || lagAboveLines) && g_bearStage > 1)
      g_bearStage = 1;

   if(tenkanBelowKijun && lagBelowCandles && close[i] < spanBLag && g_bearStage == 2)
      g_bearStage = 3;
   else if(!(close[i] < SpanBShifted(i, PER_SHIFT + 1)) && g_bearStage > 2)
      g_bearStage = 2;

   //--- Tổ hợp tín hiệu
   bool strongBull = InpStrongNeedsTrend ? (g_bullStage >= 3 && bullish) : (g_bullStage >= 3);
   bool strongBear = InpStrongNeedsTrend ? (g_bearStage >= 3 && bearish) : (g_bearStage >= 3);
   bool normalBull = bullish && g_bullStage < 3;
   bool normalBear = bearish && g_bearStage < 3;

   bool canShowBull = g_buyCount  <= g_buyExitCount;
   bool canShowBear = g_sellCount <= g_sellExitCount;
   bool doExitBull  = (InpShowStrongBuy  || InpShowBuy)  && exitBull && g_buyCount  > g_buyExitCount;
   bool doExitBear  = (InpShowStrongSell || InpShowSell) && exitBear && g_sellCount > g_sellExitCount;

   //--- Strong Buy
   if(InpShowStrongBuy && strongBull && canShowBull)
   {
      g_signal[i] = 2.0;
      if(InpUseArrows) DrawArrow(time[i], low[i], "StrongBuy", InpStrongBuyColor, InpStrongBuyArrow, true);
      else             DrawLabel(time[i], low[i], "Strong Entry", InpStrongBuyColor, true);
      g_buyCount++;
      g_bullStage = 0;
   }

   //--- Buy
   if(InpShowBuy && normalBull && canShowBull)
   {
      g_signal[i] = 1.0;
      if(InpUseArrows) DrawArrow(time[i], low[i], "Buy", InpBuyColor, InpBuyArrow, true);
      else             DrawLabel(time[i], low[i], "Entry", InpBuyColor, true);
      g_buyCount++;
   }

   //--- Exit Buy
   if(doExitBull)
   {
      if(InpShowExit)
      {
         if(InpUseArrows) DrawArrow(time[i], low[i], "ExitBuy", clrYellow, 251, true);
         else             DrawLabel(time[i], low[i], "Exit", clrYellow, true);
      }
      g_buyExitCount++;
   }

   //--- Strong Sell
   if(InpShowStrongSell && strongBear && canShowBear)
   {
      g_signal[i] = -2.0;
      if(InpUseArrows) DrawArrow(time[i], high[i], "StrongSell", InpStrongSellColor, InpStrongSellArrow, false);
      else             DrawLabel(time[i], high[i], "Strong Entry", InpStrongSellColor, false);
      g_sellCount++;
      g_bearStage = 0;
   }

   //--- Sell
   if(InpShowSell && normalBear && canShowBear)
   {
      g_signal[i] = -1.0;
      if(InpUseArrows) DrawArrow(time[i], high[i], "Sell", InpSellColor, InpSellArrow, false);
      else             DrawLabel(time[i], high[i], "Entry", InpSellColor, false);
      g_sellCount++;
   }

   //--- Exit Sell
   if(doExitBear)
   {
      if(InpShowExit)
      {
         if(InpUseArrows) DrawArrow(time[i], high[i], "ExitSell", clrYellow, 252, false);
         else             DrawLabel(time[i], high[i], "Exit", clrYellow, false);
      }
      g_sellExitCount++;
   }
}

//+------------------------------------------------------------------+
//| Hàm tính toán                                                     |
//+------------------------------------------------------------------+
double MidChannel(const double &high[], const double &low[], int index, int period)
{
   if(index < period - 1) return(0.0);

   double hi = high[index];
   double lo = low[index];
   for(int k = 1; k < period; k++)
   {
      if(high[index - k] > hi) hi = high[index - k];
      if(low[index - k]  < lo) lo = low[index - k];
   }
   return((hi + lo) / 2.0);
}

double MidPrice(const double &high[], const double &low[], int index, int period)
{
   if(index < period - 1) return(0.0);

   double hi = high[index];
   double lo = low[index];
   for(int k = 1; k < period - 1; k++)
   {
      if(high[index - k] > hi) hi = high[index - k];
      if(low[index - k]  < lo) lo = low[index - k];
   }
   return(MathAbs(hi - (MathAbs(hi - lo) / 2.0)));
}

double Variation(double a, double b)
{
   double den = (a + b) / 2.0;
   if(den == 0.0) return(0.0);
   return(((a - b) / den) * 100.0);
}

bool IsTrending(double a, double b, double sensitivity)
{
   return(Variation(a, b) > (sensitivity / 100.0));
}

bool LinesRising(const double &line[], int index, int agility, double sensitivity)
{
   if(index < agility + 1) return(false);

   int cnt = 0;
   for(int k = 0; k < agility; k++)
      if(IsTrending(line[index - k], line[index - k - 1], sensitivity))
         cnt++;
   return(cnt >= agility);
}

bool LinesFalling(const double &line[], int index, int agility, double sensitivity)
{
   if(index < agility + 1) return(false);

   int cnt = 0;
   for(int k = 0; k < agility; k++)
      if(IsTrending(line[index - k - 1], line[index - k], sensitivity))
         cnt++;
   return(cnt >= agility);
}

bool LineCross(const double &a[], const double &b[], int index)
{
   if(index <= 0) return(false);
   return(a[index - 1] <= b[index - 1] && a[index] > b[index]);
}

bool PriceAbove(double price, const double &line[], int period, int index)
{
   if(index < period - 1) return(false);
   return(price > line[index - period + 1]);
}

bool PriceBelow(double price, const double &line[], int period, int index)
{
   if(index < period - 1) return(false);
   return(price < line[index - period + 1]);
}

double PrevValue(const double &arr[], int index, int shift)
{
   if(index - shift < 0) return(arr[index]);
   return(arr[index - shift]);
}

double SpanBShifted(int index, int shift)
{
   int t = index - shift;
   if(t < 0 || t >= ArraySize(g_spanB)) return(g_spanB[index]);
   return(g_spanB[t]);
}

//+------------------------------------------------------------------+
//| Vẽ đối tượng                                                      |
//+------------------------------------------------------------------+
string ObjName(string tag, datetime t)
{
   return(OBJ_PREFIX + tag + "_" + IntegerToString((long)t));
}

void DrawArrow(datetime t, double price, string tag, color clr, int code, bool up)
{
   string name = ObjName(tag, t);
   double p    = up ? price - price * 0.0008 : price + price * 0.0008;

   if(ObjectFind(0, name) >= 0) ObjectDelete(0, name);
   if(!ObjectCreate(0, name, OBJ_ARROW, 0, t, p))
      return;

   ObjectSetInteger(0, name, OBJPROP_ARROWCODE, code);
   ObjectSetInteger(0, name, OBJPROP_COLOR,     clr);
   ObjectSetInteger(0, name, OBJPROP_WIDTH,     InpArrowSize);
   ObjectSetInteger(0, name, OBJPROP_ANCHOR,    up ? ANCHOR_TOP : ANCHOR_BOTTOM);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE,false);
   ObjectSetString (0, name, OBJPROP_TEXT,      tag);
}

void DrawLabel(datetime t, double price, string text, color clr, bool up)
{
   string name = ObjName(text, t);
   double p    = up ? price - price * 0.0008 : price + price * 0.0008;

   if(ObjectFind(0, name) >= 0) ObjectDelete(0, name);
   if(!ObjectCreate(0, name, OBJ_TEXT, 0, t, p))
      return;

   ObjectSetString (0, name, OBJPROP_TEXT,     text);
   ObjectSetInteger(0, name, OBJPROP_COLOR,    clr);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 8);
   ObjectSetInteger(0, name, OBJPROP_ANCHOR,   up ? ANCHOR_TOP : ANCHOR_BOTTOM);
   ObjectSetString (0, name, OBJPROP_FONT,     "Arial Bold");
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE,false);
}

void ClearObjects()
{
   ObjectsDeleteAll(0, OBJ_PREFIX);
}
//+------------------------------------------------------------------+