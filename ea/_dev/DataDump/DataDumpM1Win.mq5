//+------------------------------------------------------------------+
//| DataDumpM1Win.mq5 — research-only: dump M1 bars 23:00-01:59 server |
//+------------------------------------------------------------------+
#property copyright "TradeForge research"
#property version   "1.00"
input string InpTag = "xau_m1win";
int h = -1; datetime lastT = 0;
void OnTick()
{
   if(h == -1)
   {
      h = FileOpen(InpTag + ".csv", FILE_WRITE|FILE_CSV|FILE_ANSI|FILE_COMMON, ',');
      if(h == INVALID_HANDLE) { Print("DUMP open fail err=", GetLastError()); return; }
      FileWrite(h, "time", "open", "high", "low", "close", "tick_volume", "spread");
   }
   MqlRates r[];
   if(CopyRates(_Symbol, PERIOD_M1, 0, 2, r) < 2) return;
   if(r[0].time == lastT) return;
   lastT = r[0].time;
   MqlDateTime d; TimeToStruct(r[0].time, d);
   if(d.hour == 23 || d.hour == 0 || d.hour == 1)
      FileWrite(h, TimeToString(r[0].time, TIME_DATE|TIME_SECONDS), DoubleToString(r[0].open, 2),
                DoubleToString(r[0].high, 2), DoubleToString(r[0].low, 2), DoubleToString(r[0].close, 2),
                (long)r[0].tick_volume, (int)r[0].spread);
}
void OnDeinit(const int reason) { if(h != INVALID_HANDLE) FileClose(h); }
