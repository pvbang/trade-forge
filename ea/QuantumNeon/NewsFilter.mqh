//+------------------------------------------------------------------+
//| NewsFilter.mqh — Quantum Neon native MT5 Economic Calendar filter|
//| Zero-hardcode currency discovery (SYMBOL_CURRENCY_* matched vs   |
//| CalendarCountries), merged disjoint blackout windows, O(1) tick  |
//| lookup, deferred refresh when trading is busy, Tester-safe no-op.|
//| Blocks ONLY new entries & cancels resting pendings; NEVER blocks |
//| SL/TP protection, trailing stops, Virtual SL, or position exits. |
//+------------------------------------------------------------------+
#ifndef BL_NEWSFILTER_MQH
#define BL_NEWSFILTER_MQH

#define BL_NEWS_MAX_WINS       64
#define BL_NEWS_RAW_MAX       256
#define BL_NEWS_MAX_CCY         4
#define BL_NEWS_REFRESH_SEC   900   // refresh calendar cache every 15 min when idle

struct SBlNewsWin
{
   datetime start;
   datetime end;
   datetime evTime;
   string   title;
};

bool       g_newsEnabled       = true;
int        g_newsImpactMode    = 0;
int        g_newsBeforeSec     = 1800;
int        g_newsAfterSec      = 1800;
string     g_newsCcy[BL_NEWS_MAX_CCY];
int        g_newsCcyCount      = 0;
bool       g_newsCcyReady      = false;
SBlNewsWin g_newsWins[BL_NEWS_MAX_WINS];
int        g_newsWinCount      = 0;
int        g_newsFastIdx       = 0;
datetime   g_newsNextRefresh   = 0;
datetime   g_newsLastLogStart  = 0;
bool       g_newsTesterSkipped = false;
bool       g_newsFailLogged    = false;

void BL_NewsAddCcyCandidate(string ccy, const MqlCalendarCountry &countries[], int ctryCnt)
{
   StringToUpper(ccy);
   StringTrimLeft(ccy);
   StringTrimRight(ccy);
   if(StringLen(ccy) != 3 || g_newsCcyCount >= BL_NEWS_MAX_CCY) return;
   for(int i = 0; i < g_newsCcyCount; i++)
      if(g_newsCcy[i] == ccy) return;
   bool inCal = false;
   for(int i = 0; i < ctryCnt; i++)
   {
      if(countries[i].currency == ccy) { inCal = true; break; }
   }
   if(!inCal) return;
   g_newsCcy[g_newsCcyCount++] = ccy;
}

bool BL_NewsDiscoverCurrencies()
{
   if(g_newsCcyReady && g_newsCcyCount > 0) return true;
   MqlCalendarCountry countries[];
   int cnt = CalendarCountries(countries);
   if(cnt <= 0) return false;
   g_newsCcyCount = 0;
   BL_NewsAddCcyCandidate(SymbolInfoString(_Symbol, SYMBOL_CURRENCY_BASE), countries, cnt);
   BL_NewsAddCcyCandidate(SymbolInfoString(_Symbol, SYMBOL_CURRENCY_PROFIT), countries, cnt);
   BL_NewsAddCcyCandidate(SymbolInfoString(_Symbol, SYMBOL_CURRENCY_MARGIN), countries, cnt);
   if(g_newsCcyCount == 0)
   {
      g_newsCcy[g_newsCcyCount++] = "USD";
      Print("QN NEWS fallback=USD (no direct calendar currency matched symbol)");
   }
   g_newsCcyReady = true;
   return true;
}

void BL_NewsAddWindow(datetime evTime, int beforeSec, int afterSec, string title)
{
   if(evTime <= 0 || g_newsWinCount >= BL_NEWS_MAX_WINS) return;
   datetime s = (datetime)((long)evTime - (long)beforeSec);
   datetime e = (datetime)((long)evTime + (long)afterSec);
   if(e <= s) return;
   g_newsWins[g_newsWinCount].start  = s;
   g_newsWins[g_newsWinCount].end    = e;
   g_newsWins[g_newsWinCount].evTime = evTime;
   g_newsWins[g_newsWinCount].title  = title;
   g_newsWinCount++;
}

void BL_NewsSortAndMergeBuf(SBlNewsWin &arr[], int &cnt)
{
   if(cnt <= 1) return;
   for(int i = 1; i < cnt; i++)
   {
      SBlNewsWin key = arr[i];
      int j = i - 1;
      while(j >= 0 && arr[j].start > key.start)
      {
         arr[j + 1] = arr[j];
         j--;
      }
      arr[j + 1] = key;
   }
   int w = 0;
   for(int i = 1; i < cnt; i++)
   {
      if(arr[i].start <= arr[w].end)
      {
         if(arr[i].end > arr[w].end)
            arr[w].end = arr[i].end;
      }
      else
      {
         w++;
         if(w != i) arr[w] = arr[i];
      }
   }
   cnt = w + 1;
}

void BL_NewsSortAndMerge()
{
   BL_NewsSortAndMergeBuf(g_newsWins, g_newsWinCount);
   g_newsFastIdx = 0;
}

void BL_NewsRefresh(datetime now, bool force = false)
{
   if(!g_newsEnabled || (g_newsBeforeSec <= 0 && g_newsAfterSec <= 0))
   {
      g_newsWinCount = 0;
      g_newsFastIdx  = 0;
      return;
   }
   if(g_newsTesterSkipped) return;
   if(MQLInfoInteger(MQL_TESTER))
   {
      // MT5 Strategy Tester disables Calendar* functions; probe once then gracefully no-op
      MqlCalendarValue probe[];
      ResetLastError();
      int r = CalendarValueHistory(probe, now, now + 3600);
      if(r < 0)
      {
         g_newsTesterSkipped = true;
         g_newsWinCount = 0;
         Print("QN NEWS native calendar unavailable in Strategy Tester (active on live/demo terminal; Tester no-op)");
         return;
      }
   }
   if(!MQLInfoInteger(MQL_TESTER) && !TerminalInfoInteger(TERMINAL_CONNECTED))
   {
      g_newsNextRefresh = now + 15;
      return;
   }
   if(!force)
   {
      ulong nowUs = GetMicrosecondCount();
      bool overdue = (g_newsNextRefresh > 0 && (long)(now - g_newsNextRefresh) >= 300);
      if(BL_HasAsyncInFlight(nowUs) || g_blTradeImminent || BL_HasActiveVirt() ||
         (g_blLastOrderActUs != 0 && (nowUs - g_blLastOrderActUs) < 2000000UL) ||
         (!overdue && g_blTickBurst))
         return; // defer calendar refresh until trading hot path is idle
   }
   if(!BL_NewsDiscoverCurrencies())
   {
      g_newsNextRefresh = now + 60;
      return;
   }

   datetime tFrom = (datetime)((long)now - (long)g_newsAfterSec - 3600);
   datetime tTo   = (datetime)((long)now + 48L * 3600L);
   ENUM_CALENDAR_EVENT_IMPORTANCE minImp = (g_newsImpactMode == 1)
                                           ? CALENDAR_IMPORTANCE_MODERATE
                                           : CALENDAR_IMPORTANCE_HIGH;

   SBlNewsWin tmpWins[BL_NEWS_RAW_MAX];
   int tmpCnt = 0;
   bool allOk = true;
   for(int c = 0; c < g_newsCcyCount; c++)
   {
      MqlCalendarValue vals[];
      ResetLastError();
      int n = CalendarValueHistory(vals, tFrom, tTo, NULL, g_newsCcy[c]);
      if(n < 0) { allOk = false; continue; }
      for(int j = 0; j < n && tmpCnt < BL_NEWS_RAW_MAX; j++)
      {
         MqlCalendarEvent ev;
         if(!CalendarEventById(vals[j].event_id, ev)) continue;
         if(ev.importance < minImp) continue;
         // Skip holidays and all-day/tentative events without a specific release timestamp
         if(ev.type == CALENDAR_TYPE_HOLIDAY) continue;
         if(ev.time_mode != CALENDAR_TIMEMODE_DATETIME) continue;
         datetime evT = vals[j].time;
         if(evT <= 0) continue;
         tmpWins[tmpCnt].start  = (datetime)((long)evT - (long)g_newsBeforeSec);
         tmpWins[tmpCnt].end    = (datetime)((long)evT + (long)g_newsAfterSec);
         tmpWins[tmpCnt].evTime = evT;
         tmpWins[tmpCnt].title  = g_newsCcy[c] + " " + ev.name;
         tmpCnt++;
      }
   }

   if(!allOk)
   {
      if(!g_newsFailLogged)
      {
         g_newsFailLogged = true;
         PrintFormat("QN NEWS calendar refresh incomplete (err=%d), keeping cache & retrying in 60s", GetLastError());
      }
      g_newsNextRefresh = now + 60;
      return;
   }

   g_newsFailLogged = false;
   BL_NewsSortAndMergeBuf(tmpWins, tmpCnt);
   int copyN = MathMin(tmpCnt, BL_NEWS_MAX_WINS);
   g_newsWinCount = copyN;
   for(int i = 0; i < copyN; i++) g_newsWins[i] = tmpWins[i];
   g_newsFastIdx = 0;
   g_newsNextRefresh = now + BL_NEWS_REFRESH_SEC;
}

void BL_NewsInit(bool enabled, int impactMode, int beforeMin, int afterMin)
{
   g_newsEnabled       = enabled;
   g_newsImpactMode    = impactMode;
   g_newsBeforeSec     = MathMax(0, beforeMin) * 60;
   g_newsAfterSec      = MathMax(0, afterMin) * 60;
   g_newsCcyCount      = 0;
   g_newsCcyReady      = false;
   g_newsWinCount      = 0;
   g_newsFastIdx       = 0;
   g_newsNextRefresh   = 0;
   g_newsLastLogStart  = 0;
   g_newsTesterSkipped = false;
   g_newsFailLogged    = false;
   if(g_newsEnabled && (g_newsBeforeSec > 0 || g_newsAfterSec > 0))
      BL_NewsRefresh(TimeCurrent(), true);
}

int BL_NewsFindActiveIdx(datetime now)
{
   if(!g_newsEnabled || (g_newsBeforeSec <= 0 && g_newsAfterSec <= 0)) return -1;
   if(g_newsWinCount <= 0) return -1;
   if(g_newsFastIdx < 0 || g_newsFastIdx >= g_newsWinCount) g_newsFastIdx = 0;
   while(g_newsFastIdx < g_newsWinCount && g_newsWins[g_newsFastIdx].end <= now)
      g_newsFastIdx++;
   if(g_newsFastIdx < g_newsWinCount && now >= g_newsWins[g_newsFastIdx].start && now < g_newsWins[g_newsFastIdx].end)
      return g_newsFastIdx;
   // Fallback scan if clock jumped backward (rare)
   if(g_newsFastIdx > 0 && now < g_newsWins[g_newsFastIdx - 1].end)
   {
      for(int i = 0; i < g_newsWinCount; i++)
      {
         if(now >= g_newsWins[i].start && now < g_newsWins[i].end)
         {
            g_newsFastIdx = i;
            return i;
         }
      }
   }
   return -1;
}

bool BL_NewsBlocked(datetime now)
{
   int idx = BL_NewsFindActiveIdx(now);
   if(idx < 0) return false;
   if(g_newsWins[idx].start != g_newsLastLogStart)
   {
      g_newsLastLogStart = g_newsWins[idx].start;
      PrintFormat("QN NEWS pause: %s (%s..%s)",
                  g_newsWins[idx].title,
                  TimeToString(g_newsWins[idx].start, TIME_MINUTES),
                  TimeToString(g_newsWins[idx].end, TIME_MINUTES));
   }
   return true;
}

datetime BL_NewsBlockUntil(datetime now)
{
   int idx = BL_NewsFindActiveIdx(now);
   if(idx < 0) return 0;
   return g_newsWins[idx].end;
}

string BL_NewsActiveTitle(datetime now)
{
   int idx = BL_NewsFindActiveIdx(now);
   if(idx < 0) return "";
   return g_newsWins[idx].title;
}

#endif
