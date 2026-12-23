//+------------------------------------------------------------------+
//|                                    DailyDD_Profit_Tracker.mq5    |
//|  Daily Drawdown & Profit Tracker - Lightweight Panel Indicator   |
//|                                                                    |
//|  - Tinh tong lot da giao dich moi ngay (tu lich su deal)          |
//|  - Tinh profit closed moi ngay (tu lich su deal)                  |
//|  - Theo doi floating loss cao nhat trong ngay -> Max Drawdown      |
//|  - Reset moc theo 00:00 UTC                                       |
//|  - Luu Max DD qua GlobalVariable de khong mat khi reload           |
//+------------------------------------------------------------------+
#property indicator_separate_window
#property indicator_buffers 1
#property indicator_plots   1
#property indicator_label1  "DDTRK"
#property indicator_type1   DRAW_NONE
#property strict

//--- Inputs
input int      InpDaysToShow      = 30;      // So ngay hien thi
input int      InpFontSize        = 9;       // Co chu
input string   InpFontName        = "Courier New"; // Font (monospace, dam bao thang cot)
input int      InpX               = 15;      // Vi tri X
input int      InpY               = 20;      // Vi tri Y
input color    InpColorHeader     = clrWhite;
input color    InpColorProfit     = clrDodgerBlue;
input color    InpColorLoss       = clrLightCoral;
input color    InpColorNeutral    = clrSilver;
input color    InpColorDD         = clrDeepSkyBlue;
input color    InpColorFooter     = clrDeepSkyBlue;
input color    InpBgColor         = clrBlack;
input string   InpGVPrefix        = "DDTRK_"; // Prefix GlobalVariable (doi neu chay nhieu chart)

//--- Object names
#define OBJ_PREFIX "DDTRK_"

//--- Cau truc du lieu 1 ngay
struct DayData
  {
   datetime dayStart;   // 00:00 UTC cua ngay do
   double   lot;        // Tong lot da giao dich
   double   profit;     // Tong profit closed
   double   maxDD;       // Max floating drawdown (so am hoac 0)
   bool     hasData;
  };

DayData g_days[];
datetime g_lastCalcDay = 0;
int      g_broker_gmt_offset_sec = 0; // chenh lech server time vs UTC (tinh bang giay), ước lượng
double   g_dummyBuffer[];             // buffer bat buoc de MT5 tao duoc subwindow rieng
int      g_subwin = -1;               // chi so subwindow cua indicator nay

//+------------------------------------------------------------------+
//| Lay so giay lech giua gio server va UTC (uoc tinh dua tren        |
//| TimeGMT() va TimeCurrent())                                       |
//+------------------------------------------------------------------+
int GetServerToUTCOffset()
  {
   // TimeGMT() tra ve gio UTC hien tai (theo may local nhung da bu tru),
   // TimeCurrent() tra ve gio server (broker time)
   datetime utcNow    = TimeGMT();
   datetime srvNow     = TimeCurrent();
   return (int)(srvNow - utcNow);
  }

//+------------------------------------------------------------------+
//| Chuyen thoi diem server -> "ngay UTC" (00:00 UTC) tuong ung        |
//+------------------------------------------------------------------+
datetime ServerTimeToUTCDayStart(datetime serverTime)
  {
   datetime utcTime = serverTime - g_broker_gmt_offset_sec;
   return (datetime)(utcTime - (utcTime % 86400));
  }

//+------------------------------------------------------------------+
//| Chuyen "ngay UTC" (00:00 UTC) -> khoang thoi gian server tuong    |
//| ung [start,end) de HistorySelect cho dung deal trong ngay UTC do  |
//+------------------------------------------------------------------+
void UTCDayToServerRange(datetime utcDayStart, datetime &srvFrom, datetime &srvTo)
  {
   srvFrom = utcDayStart + g_broker_gmt_offset_sec;
   srvTo   = srvFrom + 86400;
  }

//+------------------------------------------------------------------+
//| Format ngay dang "DD - Th.M"                                      |
//+------------------------------------------------------------------+
string FormatDayLabel(datetime utcDayStart)
  {
   MqlDateTime dt;
   TimeToStruct(utcDayStart, dt);
   return StringFormat("%02d - Th.%d", dt.day, dt.mon);
  }

//+------------------------------------------------------------------+
//| Tinh lot + profit closed trong 1 ngay UTC tu lich su deal          |
//+------------------------------------------------------------------+
void CalcDayFromHistory(datetime utcDayStart, double &lot, double &profit)
  {
   lot = 0.0;
   profit = 0.0;

   datetime srvFrom, srvTo;
   UTCDayToServerRange(utcDayStart, srvFrom, srvTo);

   if(!HistorySelect(srvFrom, srvTo))
      return;

   int total = HistoryDealsTotal();
   for(int i = 0; i < total; i++)
     {
      ulong ticket = HistoryDealGetTicket(i);
      if(ticket == 0)
         continue;

      long entry = HistoryDealGetInteger(ticket, DEAL_ENTRY);
      long dealType = HistoryDealGetInteger(ticket, DEAL_TYPE);

      // Chi tinh deal mua/ban thuc su (loai bo balance, credit, v.v.)
      if(dealType != DEAL_TYPE_BUY && dealType != DEAL_TYPE_SELL)
         continue;

      double vol = HistoryDealGetDouble(ticket, DEAL_VOLUME);
      double p   = HistoryDealGetDouble(ticket, DEAL_PROFIT)
                   + HistoryDealGetDouble(ticket, DEAL_SWAP)
                   + HistoryDealGetDouble(ticket, DEAL_COMMISSION);

      // Lot "da giao dich" tinh theo lenh vao (DEAL_ENTRY_IN) de khong bi
      // cong x2 khi DCA/close nhieu lan
      if(entry == DEAL_ENTRY_IN)
         lot += vol;

      // Profit closed cong tat ca deal co P/L (ca IN neu co phi, va OUT)
      profit += p;
     }
  }

//+------------------------------------------------------------------+
//| Tinh floating loss hien tai (tong loi nhuan chua dong cua tat ca   |
//| lenh dang mo). Tra ve so <=0 (0 neu dang lai hoac hoa)             |
//+------------------------------------------------------------------+
double GetCurrentFloatingLoss()
  {
   double floatingPL = 0.0;
   int total = PositionsTotal();
   for(int i = 0; i < total; i++)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0)
         continue;
      if(!PositionSelectByTicket(ticket))
         continue;
      floatingPL += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
     }
   if(floatingPL > 0)
      return 0.0;
   return floatingPL; // <= 0
  }

//+------------------------------------------------------------------+
//| GlobalVariable key cho max DD cua 1 ngay                          |
//+------------------------------------------------------------------+
string GVKeyForDay(datetime utcDayStart)
  {
   MqlDateTime dt;
   TimeToStruct(utcDayStart, dt);
   return StringFormat("%s%s_%04d%02d%02d_maxdd", InpGVPrefix, _Symbol, dt.year, dt.mon, dt.day);
  }

//+------------------------------------------------------------------+
//| Doc max DD da luu cua 1 ngay tu GlobalVariable (0 neu chua co)     |
//+------------------------------------------------------------------+
double LoadMaxDD(datetime utcDayStart)
  {
   string key = GVKeyForDay(utcDayStart);
   if(GlobalVariableCheck(key))
      return GlobalVariableGet(key);
   return 0.0;
  }

//+------------------------------------------------------------------+
//| Luu max DD cua 1 ngay vao GlobalVariable                          |
//+------------------------------------------------------------------+
void SaveMaxDD(datetime utcDayStart, double value)
  {
   string key = GVKeyForDay(utcDayStart);
   GlobalVariableSet(key, value);
  }

//+------------------------------------------------------------------+
//| Cap nhat mang g_days: dam bao co InpDaysToShow ngay gan nhat        |
//+------------------------------------------------------------------+
void EnsureDaysArray()
  {
   int n = MathMax(1, InpDaysToShow);
   if(ArraySize(g_days) != n)
      ArrayResize(g_days, n);

   datetime todayUTC = ServerTimeToUTCDayStart(TimeCurrent());

   for(int i = 0; i < n; i++)
     {
      datetime d = todayUTC - i * 86400;
      g_days[i].dayStart = d;
      g_days[i].hasData  = true;
     }
  }

//+------------------------------------------------------------------+
//| Cap nhat toan bo du lieu (lot/profit tu history, maxDD tu GV)      |
//| goi khi khoi tao hoac sang ngay moi                                |
//+------------------------------------------------------------------+
void RefreshAllDays()
  {
   EnsureDaysArray();
   for(int i = 0; i < ArraySize(g_days); i++)
     {
      double lot, profit;
      CalcDayFromHistory(g_days[i].dayStart, lot, profit);
      g_days[i].lot    = lot;
      g_days[i].profit = profit;
      g_days[i].maxDD  = LoadMaxDD(g_days[i].dayStart);
     }
  }

//+------------------------------------------------------------------+
//| Cap nhat rieng ngay hom nay: lot/profit tu history, maxDD tu       |
//| floating loss hien tai (so sanh va luu neu xau hon)                |
//+------------------------------------------------------------------+
void UpdateToday()
  {
   if(ArraySize(g_days) == 0)
      EnsureDaysArray();

   datetime todayUTC = ServerTimeToUTCDayStart(TimeCurrent());

   // Neu sang ngay moi -> refresh lai toan bo mang
   if(todayUTC != g_lastCalcDay)
     {
      g_lastCalcDay = todayUTC;
      RefreshAllDays();
     }

   if(ArraySize(g_days) == 0)
      return;

   // g_days[0] luon la hom nay
   double lot, profit;
   CalcDayFromHistory(g_days[0].dayStart, lot, profit);
   g_days[0].lot    = lot;
   g_days[0].profit = profit;

   double floatingLoss = GetCurrentFloatingLoss();
   double savedDD = LoadMaxDD(g_days[0].dayStart);
   if(floatingLoss < savedDD) // am hon -> te hon -> cap nhat
     {
      SaveMaxDD(g_days[0].dayStart, floatingLoss);
      savedDD = floatingLoss;
     }
   g_days[0].maxDD = savedDD;
  }

//+------------------------------------------------------------------+
//| Ve panel bang 1 label duy nhat (nhe nhat, it object nhat)          |
//+------------------------------------------------------------------+
void DrawPanel()
  {
   int foundWin = ChartWindowFind(0, "DDTRK");
   if(foundWin >= 0)
      g_subwin = foundWin;
   if(g_subwin < 0)
      g_subwin = 0; // fallback tam thoi, se tim lai o lan ve sau

   // Xay dung danh sach cac dong (text + mau rieng cho tung dong), vi
   // OBJ_LABEL khong ho tro \n nen moi dong la 1 object rieng
   string lineText[];
   color  lineColor[];
   int    lineGap[]; // khoang trong THEM VAO truoc dong nay (px), 0 = binh thuong
   ArrayResize(lineText, 0);
   ArrayResize(lineColor, 0);
   ArrayResize(lineGap, 0);

   // Dinh nghia 1 format chung cho ca header va data de dam bao thang cot
   // tuyet doi (khong go tay 2 chuoi rieng biet de tranh lech)
   string rowFmt = "%-18s|  %13s |  %13s |  %8s";

   AddLine(lineText, lineColor, lineGap, "Trade Info", InpColorHeader, 0);
   AddLine(lineText, lineColor, lineGap,
           StringFormat(rowFmt, "Date", "Max DD (USD)", "Profit (USD)", "Lot Size"),
           InpColorHeader, 0);
   AddLine(lineText, lineColor, lineGap, "---------------------------------------------------------------", InpColorHeader, 0);

   double totalProfit = 0.0;

   for(int i = 0; i < ArraySize(g_days); i++)
     {
      // Cot ngay co do rong co dinh (9 ky tu ngay + 1 space + 8 ky tu marker
      // = 18 ky tu), giong het do rong cot "Date" o header -> luon thang hang
      string dateBase   = FormatDayLabel(g_days[i].dayStart); // vd "08 - Th.8"
      string todayMark  = (i == 0) ? "(Today)" : "";
      string dateField  = StringFormat("%-9s %-8s", dateBase, todayMark);

      totalProfit += g_days[i].profit;

      string ddStr     = StringFormat("%.2f", g_days[i].maxDD);
      string profitStr = StringFormat("%s%.2f", (g_days[i].profit >= 0 ? "+" : ""), g_days[i].profit);
      string lotStr    = StringFormat("%.2f", g_days[i].lot);

      color rowColor = (g_days[i].profit > 0) ? InpColorProfit
                        : (g_days[i].profit < 0) ? InpColorLoss
                        : InpColorNeutral;

      AddLine(lineText, lineColor, lineGap,
              StringFormat(rowFmt, dateField, ddStr, profitStr, lotStr),
              rowColor, 0);
     }

   color totalColor = (totalProfit > 0) ? InpColorProfit
                       : (totalProfit < 0) ? InpColorLoss
                       : InpColorNeutral;

   // Khoang cach xa hon truoc Total Profit (gap them = 1 dong ruoi)
   AddLine(lineText, lineColor, lineGap, StringFormat("Total Profit: %s%.2f", (totalProfit >= 0 ? "+" : ""), totalProfit), totalColor, (InpFontSize + 5) * 3 / 2);
   AddLine(lineText, lineColor, lineGap, StringFormat("Total Days: %d", ArraySize(g_days)), InpColorFooter, 0);

   int lineHeight = InpFontSize + 5;
   int y = InpY;

   for(int i = 0; i < ArraySize(lineText); i++)
     {
      if(i > 0)
         y += lineHeight + lineGap[i];

      string name = OBJ_PREFIX + "line_" + IntegerToString(i);
      EnsureLabel(name, g_subwin, InpX, y);
      ObjectSetString(0, name, OBJPROP_TEXT, lineText[i]);
      ObjectSetInteger(0, name, OBJPROP_COLOR, lineColor[i]);
     }

   // Xoa cac label thua tu lan ve truoc (neu InpDaysToShow giam xuong)
   int idx = ArraySize(lineText);
   while(true)
     {
      string leftover = OBJ_PREFIX + "line_" + IntegerToString(idx);
      if(ObjectFind(0, leftover) < 0)
         break;
      ObjectDelete(0, leftover);
      idx++;
     }

   ChartRedraw(0);
  }

//+------------------------------------------------------------------+
//| Them 1 dong text vao mang lines (helper de code DrawPanel gon)     |
//+------------------------------------------------------------------+
void AddLine(string &lines[], color &colors[], int &gaps[], string text, color clr, int extraGap)
  {
   int n = ArraySize(lines);
   ArrayResize(lines, n + 1);
   ArrayResize(colors, n + 1);
   ArrayResize(gaps, n + 1);
   lines[n]  = text;
   colors[n] = clr;
   gaps[n]   = extraGap;
  }

//+------------------------------------------------------------------+
//| Dam bao ton tai 1 OBJ_LABEL dung subwindow + vi tri, tao neu chua  |
//| co hoac sai window                                                 |
//+------------------------------------------------------------------+
void EnsureLabel(string name, int subwin, int x, int y)
  {
   long curWin = ObjectFind(0, name);
   bool exists = (curWin >= 0);

   if(exists && curWin != subwin)
     {
      ObjectDelete(0, name);
      exists = false;
     }

   if(!exists)
     {
      ObjectCreate(0, name, OBJ_LABEL, subwin, 0, 0);
      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_BACK, false);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
      ObjectSetString(0, name, OBJPROP_FONT, InpFontName);
      ObjectSetInteger(0, name, OBJPROP_FONTSIZE, InpFontSize);
     }

   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
  }

//+------------------------------------------------------------------+
//| Xoa object khi go indicator                                       |
//+------------------------------------------------------------------+
void RemovePanel()
  {
   int idx = 0;
   while(true)
     {
      string name = OBJ_PREFIX + "line_" + IntegerToString(idx);
      if(ObjectFind(0, name) < 0)
         break;
      ObjectDelete(0, name);
      idx++;
     }
   ChartRedraw(0);
  }

//+------------------------------------------------------------------+
//| Custom indicator initialization function                          |
//+------------------------------------------------------------------+
int OnInit()
  {
   SetIndexBuffer(0, g_dummyBuffer, INDICATOR_DATA);
   ArraySetAsSeries(g_dummyBuffer, true);
   PlotIndexSetInteger(0, PLOT_DRAW_TYPE, DRAW_NONE);
   PlotIndexSetInteger(0, PLOT_SHOW_DATA, false);

   IndicatorSetString(INDICATOR_SHORTNAME, "DDTRK");

   g_broker_gmt_offset_sec = GetServerToUTCOffset();
   g_lastCalcDay = ServerTimeToUTCDayStart(TimeCurrent());
   g_subwin = -1; // se duoc ChartWindowFind lai trong DrawPanel sau khi window tao xong
   RefreshAllDays();
   UpdateToday();
   EventSetTimer(1); // cap nhat moi 1 giay de bat floating loss kip thoi
   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
//| Custom indicator deinitialization function                        |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   EventKillTimer();
   RemovePanel();
  }

//+------------------------------------------------------------------+
//| Timer: theo doi floating loss lien tuc ke ca khi khong co tick moi |
//+------------------------------------------------------------------+
void OnTimer()
  {
   UpdateToday();
   DrawPanel();
  }

//+------------------------------------------------------------------+
//| Custom indicator iteration function                                |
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
   UpdateToday();
   DrawPanel();
   return(rates_total);
  }
//+------------------------------------------------------------------+