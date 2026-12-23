//+------------------------------------------------------------------+
//| Common.mqh — shared enums, structs, time helpers (Forge)         |
//+------------------------------------------------------------------+
#ifndef FORGE_COMMON_MQH
#define FORGE_COMMON_MQH

enum ENUM_ENGINE
{
   ENG_NONE  = 0,
   ENG_TREND = 1,
   ENG_SWEEP = 2,
   ENG_ORB   = 3,
   ENG_TRENDLIMIT = 4
};

struct SignalInfo
{
   bool        valid;
   int         dir;        // +1 buy, -1 sell
   ENUM_ENGINE engine;
   double      sl;
   double      tp;
   string      tag;
   double      limitPrice;   // >0 for pending limit entries
   SignalInfo() { valid=false; dir=0; engine=ENG_NONE; sl=0; tp=0; tag=""; limitPrice=0; }
};

//--- EU DST (last Sunday March 01:00 UTC -> last Sunday October 01:00 UTC)
datetime LastSundayOfMonth(int year, int month)
{
   MqlDateTime dt;
   dt.year=year; dt.mon=month; dt.day=31; dt.hour=0; dt.min=0; dt.sec=0;
   datetime t = StructToTime(dt);
   MqlDateTime d2; TimeToStruct(t, d2);
   d2.hour=0;
   // weekday: 0=Sunday
   int wd = (int)d2.day_of_week;
   int back = wd; // days since Sunday
   d2.day -= back;
   return StructToTime(d2);
}

bool IsEuDstUtc(datetime utc)
{
   MqlDateTime d; TimeToStruct(utc, d);
   if(d.mon < 3 || d.mon > 10) return false;
   if(d.mon > 3 && d.mon < 10) return true;
   datetime start = LastSundayOfMonth(d.year, 3) + 3600; // 01:00 UTC
   datetime end   = LastSundayOfMonth(d.year, 10) + 3600;
   return (utc >= start && utc < end);
}

//--- Convert broker server time to UTC. Vantage-style server = UTC+2 winter / UTC+3 summer.
datetime ServerToUtc(datetime serverTime, int mode)
{
   if(mode == 0) return serverTime - 2*3600;            // fixed UTC+2
   if(mode == 1) return serverTime - 3*3600;            // fixed UTC+3
   datetime approx = serverTime - 2*3600;
   if(IsEuDstUtc(approx - 3600)) return serverTime - 3*3600;
   return serverTime - 2*3600;
}

int HourOfDay(datetime t)
{
   MqlDateTime d; TimeToStruct(t, d);
   return d.hour;
}

string EngineName(ENUM_ENGINE e)
{
   switch(e)
   {
      case ENG_TREND: return "TREND";
      case ENG_SWEEP: return "SWEEP";
      case ENG_ORB:   return "ORB";
      case ENG_TRENDLIMIT: return "TRENDLIMIT";
   }
   return "NONE";
}

double NormalizePrice(double p, int digits) { return NormalizeDouble(p, digits); }

int DayOfWeek(datetime t)
{
   MqlDateTime d; TimeToStruct(t, d);
   return (int)d.day_of_week;
}

#endif
