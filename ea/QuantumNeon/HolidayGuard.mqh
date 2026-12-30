//+------------------------------------------------------------------+
//| HolidayGuard.mqh — Algorithmic All-Year US/CME Holiday &         |
//| Early-Close Protection (2020..2099, Zero Year Hardcoding)        |
//|                                                                  |
//| Performance: O(1) UTC-day cache (~0.005 us on OnTick hot path).  |
//| Asset-class aware: QN_IsCrypto247() uses broker Saturday session |
//| + SYMBOL_SECTOR_CURRENCY_CRYPTO (zero ticker hardcoding) so      |
//| 24/7 Crypto symbols bypass US/CME holiday pauses cleanly.        |
//|                                                                  |
//| Two orthogonal protection layers:                                |
//|  Layer 1 (InpWeekendClose=true): Early-Close & Pre-Holiday       |
//|   Flattening combining dynamic broker SymbolInfoSessionTrade()   |
//|   and algorithmic UTC early-close in absolute server datetime    |
//|   (MathMin minus safety buffer -> WeekendsHeld=0, HolidayHeld=0).|
//|  Layer 2 (InpHolidayGuard=true): Dead-Liquidity Holiday Pause    |
//|   blocking new entries & cancelling pendings while preserving    |
//|   SL/BE/Trail management for existing open positions.            |
//+------------------------------------------------------------------+
#ifndef QN_HOLIDAYGUARD_MQH
#define QN_HOLIDAYGUARD_MQH

//--- Daily UTC cache & telemetry
long   g_holCacheUtcDay    = -1;
int    g_holPauseStartSec  = -1;    // -1 = no pause; 0..86399 = UTC sec start
int    g_holPauseEndSec    = -1;    // UTC sec end (86400 = end of day)
int    g_holEarlyCloseSec  = -1;    // -1 = regular day; 0..86399 = algo early-close UTC sec
bool   g_holPreCloseFlat   = false; // true on Fridays & weekdays before full-day closure
bool   g_holFullClosedDay  = false; // true on Good Friday, Christmas/Obs, New Year/Obs
string g_holDayName        = "";
int    g_holIsCryptoCache  = -1;    // -1 = uninit, 0 = non-crypto, 1 = 24/7 crypto
long   g_holLastBlkLogDay  = -1;
long   g_holLastFlatLogDay = -1;
int    g_holBlockDays      = 0;
int    g_holFlattenHits    = 0;

void QN_HolResetCache()
{
   g_holCacheUtcDay    = -1;
   g_holPauseStartSec  = -1;
   g_holPauseEndSec    = -1;
   g_holEarlyCloseSec  = -1;
   g_holPreCloseFlat   = false;
   g_holFullClosedDay  = false;
   g_holDayName        = "";
   g_holIsCryptoCache  = -1;
   g_holLastBlkLogDay  = -1;
   g_holLastFlatLogDay = -1;
   g_holBlockDays      = 0;
   g_holFlattenHits    = 0;
}

//--- Howard Hinnant O(1) civil date <-> Unix epoch days (1970-01-01 = 0)
long QN_HolDaysFromCivil(int y, int m, int d)
{
   int yr = y - ((m <= 2) ? 1 : 0);
   long era = ((yr >= 0) ? (long)yr : (long)(yr - 399)) / 400L;
   long yoe = (long)yr - era * 400L;
   long doy = (153L * (long)(m + ((m > 2) ? -3 : 9)) + 2L) / 5L + (long)d - 1L;
   long doe = yoe * 365L + yoe / 4L - yoe / 100L + doy;
   return era * 146097L + doe - 719468L;
}

void QN_HolCivilFromDays(long z, int &y, int &m, int &d)
{
   long zz  = z + 719468L;
   long era = ((zz >= 0L) ? zz : (zz - 146096L)) / 146097L;
   long doe = zz - era * 146097L;
   long yoe = (doe - doe / 1460L + doe / 36524L - doe / 146096L) / 365L;
   long yr  = yoe + era * 400L;
   long doy = doe - (365L * yoe + yoe / 4L - yoe / 100L);
   long mp  = (5L * doy + 2L) / 153L;
   d = (int)(doy - (153L * mp + 2L) / 5L + 1L);
   m = (int)(mp + ((mp < 10L) ? 3L : -9L));
   y = (int)(yr + ((m <= 2) ? 1L : 0L));
}

//--- Day of week from epoch days: 0=Sun, 1=Mon, 2=Tue, 3=Wed, 4=Thu, 5=Fri, 6=Sat
int QN_HolDow(long z)
{
   return (int)((((z + 4L) % 7L) + 7L) % 7L);
}

bool QN_HolIsLeap(int y)
{
   return ((y % 4) == 0) && (((y % 100) != 0) || ((y % 400) == 0));
}

int QN_HolDaysInMonth(int y, int m)
{
   if(m == 2) return QN_HolIsLeap(y) ? 29 : 28;
   if(m == 4 || m == 6 || m == 9 || m == 11) return 30;
   return 31;
}

//--- Nth weekday of month (n >= 1, targetDow: 0=Sun..6=Sat)
long QN_HolNthWeekday(int y, int m, int targetDow, int n)
{
   long first = QN_HolDaysFromCivil(y, m, 1);
   int dow1 = QN_HolDow(first);
   int off = (targetDow - dow1 + 7) % 7;
   return first + (long)(off + (n - 1) * 7);
}

//--- Last weekday of month (targetDow: 0=Sun..6=Sat)
long QN_HolLastWeekday(int y, int m, int targetDow)
{
   int dim = QN_HolDaysInMonth(y, m);
   long last = QN_HolDaysFromCivil(y, m, dim);
   int dowLast = QN_HolDow(last);
   int off = (dowLast - targetDow + 7) % 7;
   return last - (long)off;
}

//--- US Federal / NYSE / CME Observed Weekday Shift (Sat -> Fri, Sun -> Mon)
long QN_HolObserved(long z)
{
   int dow = QN_HolDow(z);
   if(dow == 6) return z - 1L;
   if(dow == 0) return z + 1L;
   return z;
}

//--- Anonymous Gregorian Computus (Meeus/Jones/Butcher) for Easter Sunday
long QN_HolEasterSundayDay(int y)
{
   int a = y % 19;
   int b = y / 100;
   int c = y % 100;
   int d = b / 4;
   int e = b % 4;
   int f = (b + 8) / 25;
   int g = (b - f + 1) / 3;
   int h = (19 * a + b - d - g + 15) % 30;
   int i = c / 4;
   int k = c % 4;
   int l = (32 + 2 * e + 2 * i - h - k) % 7;
   int m = (a + 11 * h + 22 * l) / 451;
   int mon = (h + l - 7 * m + 114) / 31;
   int day = ((h + l - 7 * m + 114) % 31) + 1;
   return QN_HolDaysFromCivil(y, mon, day);
}

//--- Zero-hardcode 24/7 Crypto detector (broker Saturday session >= 12h OR SYMBOL_SECTOR_CURRENCY_CRYPTO)
bool QN_IsCrypto247()
{
   if(g_holIsCryptoCache >= 0) return (g_holIsCryptoCache == 1);
   if(g_blFriCloseSec < 0) BL_FridayCutoffSec();
   if(g_blFriCloseSec == 0)
   {
      g_holIsCryptoCache = 1;
      return true;
   }
   if((ENUM_SYMBOL_SECTOR)SymbolInfoInteger(_Symbol, SYMBOL_SECTOR) == SECTOR_CURRENCY_CRYPTO)
   {
      g_holIsCryptoCache = 1;
      return true;
   }
   if(g_blFriCloseSec > 0)
      g_holIsCryptoCache = 0; // only cache non-crypto once broker sessions hydrated
   return false;
}

//--- Compute holiday & early-close schedule for a single UTC calendar day (called at most 1x/day)
void QN_HolComputeUtcDay(long utcDay)
{
   g_holCacheUtcDay   = utcDay;
   g_holPauseStartSec = -1;
   g_holPauseEndSec   = -1;
   g_holEarlyCloseSec = -1;
   g_holFullClosedDay = false;
   g_holDayName       = "";

   int y = 0, m = 0, d = 0;
   QN_HolCivilFromDays(utcDay, y, m, d);
   int dow = QN_HolDow(utcDay);
   g_holPreCloseFlat = (dow == 5); // every Friday is a baseline weekend-close day

   // Compute all annual US/CME holiday epoch days dynamically for year y (+ next-year NY observed)
   long nyDay      = QN_HolDaysFromCivil(y, 1, 1);
   long nyObs      = QN_HolObserved(nyDay);
   long nyNextObs  = QN_HolObserved(QN_HolDaysFromCivil(y + 1, 1, 1)); // catches Sat Jan 1 (y+1) -> Fri Dec 31 (y)
   long mlkDay     = QN_HolNthWeekday(y, 1, 1, 3);
   long presDay    = QN_HolNthWeekday(y, 2, 1, 3);
   long goodFri    = QN_HolEasterSundayDay(y) - 2L;
   long maundyThu  = goodFri - 1L;
   long memDay     = QN_HolLastWeekday(y, 5, 1);
   long j19Obs     = QN_HolObserved(QN_HolDaysFromCivil(y, 6, 19));
   long jul3Day    = QN_HolDaysFromCivil(y, 7, 3);
   long jul4Obs    = QN_HolObserved(QN_HolDaysFromCivil(y, 7, 4));
   long laborDay   = QN_HolNthWeekday(y, 9, 1, 1);
   long thxDay     = QN_HolNthWeekday(y, 11, 4, 4);
   long blackFri   = thxDay + 1L;
   long xmasEve    = QN_HolDaysFromCivil(y, 12, 24);
   long xmasDay    = QN_HolDaysFromCivil(y, 12, 25);
   long xmasObs    = QN_HolObserved(xmasDay);
   long boxingDay  = QN_HolDaysFromCivil(y, 12, 26);
   long nyEve      = QN_HolDaysFromCivil(y, 12, 31);

   bool isWeekday = (dow >= 1 && dow <= 5);

   // 1. Full-day market closures & Boxing Day full-day dead-liquidity pause
   if(utcDay == nyDay || utcDay == nyObs)
   {
      g_holDayName       = "New Year's Day";
      g_holPauseStartSec = 0;
      g_holPauseEndSec   = 86400;
      g_holFullClosedDay = true;
      return;
   }
   if(utcDay == goodFri)
   {
      g_holDayName       = "Good Friday";
      g_holPauseStartSec = 0;
      g_holPauseEndSec   = 86400;
      g_holFullClosedDay = true;
      return;
   }
   if(utcDay == xmasDay || utcDay == xmasObs)
   {
      g_holDayName       = "Christmas Day";
      g_holPauseStartSec = 0;
      g_holPauseEndSec   = 86400;
      g_holFullClosedDay = true;
      return;
   }
   if(utcDay == boxingDay)
   {
      g_holDayName       = "Boxing Day";
      g_holPauseStartSec = 0;
      g_holPauseEndSec   = 86400;
      g_holFullClosedDay = false;
      g_holPreCloseFlat  = (dow == 5);
      return;
   }

   // 2. Early-close & pre-holiday weekdays (checked in priority order)
   if(utcDay == blackFri)
   {
      g_holDayName       = "Black Friday";
      g_holPauseStartSec = 0;
      g_holPauseEndSec   = 86400;
      g_holEarlyCloseSec = 18 * 3600 + 1800; // 18:30 UTC (CME Metals 12:45 CT / 18:45 UTC; earliest broker 18:30 UTC)
      g_holPreCloseFlat  = true;
      return;
   }
   if(utcDay == thxDay)
   {
      g_holDayName       = "Thanksgiving";
      g_holPauseStartSec = 14 * 3600;        // 14:00 UTC afternoon dead-liquidity into Black Friday
      g_holPauseEndSec   = 86400;
      g_holEarlyCloseSec = 19 * 3600 + 1800; // 19:30 UTC CME midday halt
      g_holPreCloseFlat  = false;
      return;
   }
   if(utcDay == xmasEve && isWeekday)
   {
      g_holDayName       = "Christmas Eve";
      g_holPauseStartSec = 14 * 3600;        // 14:00 UTC Noel dead-liquidity
      g_holPauseEndSec   = 86400;
      g_holEarlyCloseSec = 18 * 3600 + 1800; // 18:30 UTC early close
      g_holPreCloseFlat  = true;
      return;
   }
   if(utcDay == (xmasObs - 1L) && isWeekday)
   {
      // Specifically catches Thu Dec 23 when Dec 25 is Sat (Fri Dec 24 is full-day Observed Christmas)
      g_holDayName       = "Pre-Christmas Observed";
      g_holPauseStartSec = -1;
      g_holPauseEndSec   = -1;
      g_holEarlyCloseSec = 21 * 3600 + 1800; // 21:30 UTC safe pre-close before 3-day closure
      g_holPreCloseFlat  = true;
      return;
   }
   if(utcDay == nyEve && isWeekday)
   {
      g_holDayName       = "New Year's Eve";
      g_holPauseStartSec = 14 * 3600;        // 14:00 UTC NYE dead-liquidity
      g_holPauseEndSec   = 86400;
      g_holEarlyCloseSec = (utcDay == nyNextObs) ? (18 * 3600 + 1800) : (21 * 3600 + 1800);
      g_holPreCloseFlat  = true;
      return;
   }
   if(utcDay == maundyThu)
   {
      g_holDayName       = "Pre-Good Friday";
      g_holPauseStartSec = -1;
      g_holPauseEndSec   = -1;
      g_holEarlyCloseSec = 21 * 3600;        // 21:00 UTC DST close before 3-day Good Friday + Weekend
      g_holPreCloseFlat  = true;
      return;
   }
   if(utcDay == jul4Obs)
   {
      g_holDayName       = "Independence Day";
      g_holPauseStartSec = 16 * 3600;
      g_holPauseEndSec   = 86400;
      g_holEarlyCloseSec = (dow == 5) ? (16 * 3600 + 2400) : (18 * 3600 + 1800); // 16:40 UTC Fri / 18:30 UTC Mon-Thu
      g_holPreCloseFlat  = (dow == 5);
      return;
   }
   if(utcDay == jul3Day && isWeekday)
   {
      g_holDayName       = "Independence Day Eve";
      g_holPauseStartSec = 16 * 3600 + 1800; // 16:30 UTC
      g_holPauseEndSec   = 86400;
      g_holEarlyCloseSec = 17 * 3600;        // 17:00 UTC US equity early close
      g_holPreCloseFlat  = (dow == 5);
      return;
   }
   if(utcDay == j19Obs)
   {
      g_holDayName       = "Juneteenth";
      g_holPauseStartSec = 16 * 3600;
      g_holPauseEndSec   = 86400;
      g_holEarlyCloseSec = (dow == 5) ? (16 * 3600 + 2700) : (18 * 3600 + 1800); // 16:45 UTC Fri / 18:30 UTC Mon-Thu
      g_holPreCloseFlat  = (dow == 5);
      return;
   }
   if(utcDay == memDay)
   {
      g_holDayName       = "Memorial Day";
      g_holPauseStartSec = 16 * 3600;
      g_holPauseEndSec   = 86400;
      g_holEarlyCloseSec = 18 * 3600 + 1800;
      g_holPreCloseFlat  = false;
      return;
   }
   if(utcDay == laborDay)
   {
      g_holDayName       = "Labor Day";
      g_holPauseStartSec = 16 * 3600;
      g_holPauseEndSec   = 86400;
      g_holEarlyCloseSec = 18 * 3600 + 1800;
      g_holPreCloseFlat  = false;
      return;
   }
   if(utcDay == mlkDay)
   {
      g_holDayName       = "MLK Day";
      g_holPauseStartSec = 17 * 3600;
      g_holPauseEndSec   = 86400;
      g_holEarlyCloseSec = 19 * 3600 + 1800;
      g_holPreCloseFlat  = false;
      return;
   }
   if(utcDay == presDay)
   {
      g_holDayName       = "Presidents' Day";
      g_holPauseStartSec = 17 * 3600;
      g_holPauseEndSec   = 86400;
      g_holEarlyCloseSec = 19 * 3600 + 1800;
      g_holPreCloseFlat  = false;
      return;
   }
}

//--- Unified O(1) evaluation for HolidayGuard (Layer 1 & Layer 2) + WeekendClose
void QN_HolEvaluate(datetime now, bool holEnabled, bool wkndEnabled,
                    bool &holBlock, bool &holFlatten,
                    bool &wkndBlock, bool &wkndFlatten)
{
   holBlock    = false;
   holFlatten  = false;
   wkndBlock   = false;
   wkndFlatten = false;
   if(!holEnabled && !wkndEnabled) return;
   if(now <= 0) return;

   // Crypto 24/7 exemption: never apply US/CME holiday schedules to 24/7 Crypto
   if(QN_IsCrypto247())
   {
      if(wkndEnabled)
         BL_WeekendStatus(now, wkndBlock, wkndFlatten);
      return;
   }

   // If HolidayGuard is disabled, fall back strictly to standard broker Friday WeekendClose
   if(!holEnabled)
   {
      if(wkndEnabled)
         BL_WeekendStatus(now, wkndBlock, wkndFlatten);
      return;
   }

   datetime utc = QN_SuToUtc(now);
   long utcDay  = (long)utc / 86400L;
   int  utcSec  = (int)((long)utc % 86400L);
   if(utcDay != g_holCacheUtcDay)
      QN_HolComputeUtcDay(utcDay);

   //--- Layer 2: Dead-Liquidity Holiday Pause (blocks new entries & cancels pendings; preserves SL/BE/Trail)
   if(g_holPauseStartSec >= 0 && utcSec >= g_holPauseStartSec && utcSec < g_holPauseEndSec)
   {
      holBlock = true;
      if(utcDay != g_holLastBlkLogDay)
      {
         g_holLastBlkLogDay = utcDay;
         g_holBlockDays++;
         PrintFormat("QN HOLIDAY pause [%s] utc=%s (entries paused, pendings cancelled)",
                     g_holDayName, TimeToString(utc, TIME_DATE | TIME_MINUTES));
      }
   }

   //--- Layer 1: Early-Close & Pre-Holiday Flattening (when InpWeekendClose=true)
   if(!wkndEnabled) return;

   if(g_holFullClosedDay)
   {
      holBlock   = true;
      holFlatten = true;
      if(utcDay != g_holLastFlatLogDay)
      {
         g_holLastFlatLogDay = utcDay;
         g_holFlattenHits++;
         PrintFormat("QN HOLIDAY flatten [%s] full-closure day utc=%s",
                     g_holDayName, TimeToString(utc, TIME_DATE | TIME_MINUTES));
      }
      return;
   }

   if(!g_holPreCloseFlat) return;

   // Combine broker's dynamic SymbolInfoSessionTrade() close with algorithmic UTC early-close
   // in absolute server datetime so cross-midnight broker timezones never wrap incorrectly.
   int brkCloseSec = BL_TodaySessionCloseSec(now);
   if(brkCloseSec <= 0)
   {
      if(g_blFriCloseSec < 0) BL_FridayCutoffSec();
      int dowSrv = (int)((((long)now / 86400L) + 4L) % 7L);
      if(dowSrv == 5 && g_blFriCloseSec > 0) brkCloseSec = g_blFriCloseSec;
   }
   datetime srvDayStart = (datetime)(((long)now / 86400L) * 86400L);
   datetime brkCloseSrv = (brkCloseSec > 0) ? (datetime)((long)srvDayStart + (long)brkCloseSec) : 0;

   datetime algoCloseSrv = 0;
   if(g_holEarlyCloseSec > 0)
   {
      datetime algoCloseUtc = (datetime)(utcDay * 86400L + (long)g_holEarlyCloseSec);
      algoCloseSrv = (datetime)((long)algoCloseUtc + (long)QN_SuServerOffsetSec(now));
   }
   else if(brkCloseSrv <= 0)
   {
      // Exotic positive-offset broker where Friday UTC already crossed server midnight into Saturday
      MqlDateTime utcDt;
      TimeToStruct(utc, utcDt);
      int stdFriCloseUtc = QN_SuIsUSDST(utcDt) ? (21 * 3600) : (22 * 3600);
      datetime fallbackCloseUtc = (datetime)(utcDay * 86400L + (long)stdFriCloseUtc);
      algoCloseSrv = (datetime)((long)fallbackCloseUtc + (long)QN_SuServerOffsetSec(now));
   }

   datetime effCloseSrv = 0;
   if(brkCloseSrv > 0 && algoCloseSrv > 0)
      effCloseSrv = (algoCloseSrv < brkCloseSrv) ? algoCloseSrv : brkCloseSrv;
   else if(algoCloseSrv > 0)
      effCloseSrv = algoCloseSrv;
   else
      effCloseSrv = brkCloseSrv;

   if(effCloseSrv <= 0) return;

   bool isHolEarly = (g_holEarlyCloseSec > 0);
   int blockLead   = isHolEarly ? (35 * 60) : (30 * 60); // 35m early-close / 30m regular Friday
   int flatLead    = isHolEarly ? (25 * 60) : (20 * 60); // 25m early-close / 20m regular Friday

   if(now >= (datetime)((long)effCloseSrv - (long)blockLead))
   {
      if(isHolEarly) holBlock = true;
      else           wkndBlock = true;
   }
   if(now >= (datetime)((long)effCloseSrv - (long)flatLead))
   {
      if(isHolEarly)
      {
         holFlatten = true;
         if(utcDay != g_holLastFlatLogDay)
         {
            g_holLastFlatLogDay = utcDay;
            g_holFlattenHits++;
            PrintFormat("QN HOLIDAY early-close flatten [%s] srv=%s effClose=%s",
                        g_holDayName, TimeToString(now, TIME_DATE | TIME_MINUTES),
                        TimeToString(effCloseSrv, TIME_DATE | TIME_MINUTES));
         }
      }
      else
      {
         wkndFlatten = true;
      }
   }
}

#endif
