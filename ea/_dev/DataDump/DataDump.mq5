//+------------------------------------------------------------------+
//| DataDump.mq5 — research-only: incremental OHLC dump to CSV       |
//+------------------------------------------------------------------+
#property copyright "TradeForge research"
#property version   "1.10"
input string InpTag = "xau";
input bool   InpD1  = true;
input bool   InpH1  = true;
input bool   InpM15 = true;
input bool   InpM5  = false;

int hD1=-1, hH1=-1, hM15=-1, hM5=-1;
datetime tD1=0, tH1=0, tM15=0, tM5=0;

int OpenCsv(string fname)
{
   int h = FileOpen(fname, FILE_WRITE|FILE_CSV|FILE_ANSI|FILE_COMMON, ',');
   if(h == INVALID_HANDLE) { Print("DUMP open fail ", fname, " err=", GetLastError()); return INVALID_HANDLE; }
   FileWrite(h, "time", "open", "high", "low", "close", "tick_volume", "spread");
   return h;
}

void DumpOne(int h, ENUM_TIMEFRAMES tf, datetime &lastT)
{
   if(h == INVALID_HANDLE) return;
   MqlRates r[];
   if(CopyRates(_Symbol, tf, 0, 2, r) < 2) return;
   // CopyRates(start=0,count=2) ascending: r[0]=last closed (shift1), r[1]=forming (shift0)
   if(r[0].time == lastT) return;
   lastT = r[0].time;
   FileWrite(h, TimeToString(r[0].time, TIME_DATE|TIME_SECONDS), DoubleToString(r[0].open, 2),
             DoubleToString(r[0].high, 2), DoubleToString(r[0].low, 2), DoubleToString(r[0].close, 2),
             (long)r[0].tick_volume, (int)r[0].spread);
}

void OnTick()
{
   static bool init = false;
   if(!init)
   {
      init = true;
      if(InpD1)  hD1  = OpenCsv(InpTag + "_D1.csv");
      if(InpH1)  hH1  = OpenCsv(InpTag + "_H1.csv");
      if(InpM15) hM15 = OpenCsv(InpTag + "_M15.csv");
      if(InpM5)  hM5  = OpenCsv(InpTag + "_M5.csv");
   }
   if(InpD1)  DumpOne(hD1, PERIOD_D1, tD1);
   if(InpH1)  DumpOne(hH1, PERIOD_H1, tH1);
   if(InpM15) DumpOne(hM15, PERIOD_M15, tM15);
   if(InpM5)  DumpOne(hM5, PERIOD_M5, tM5);
}

void OnDeinit(const int reason)
{
   if(hD1 != INVALID_HANDLE) FileClose(hD1);
   if(hH1 != INVALID_HANDLE) FileClose(hH1);
   if(hM15 != INVALID_HANDLE) FileClose(hM15);
   if(hM5 != INVALID_HANDLE) FileClose(hM5);
}
