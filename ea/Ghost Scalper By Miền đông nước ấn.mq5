
#property strict
#property version   "GHOST SCALP"
#property description"GHOST SCALP"
#property copyright "GHOST SCALP"
#property link      "GHOST SCALP"
#property description "GHOST SCALP"
#property description "GHOST SCALP"

#include <Trade/Trade.mqh>

CTrade g_pending_trade;

enum ENUM_ENTRY_MODE
{
   ENTRY_MODE_ALL=0,   // Ghost A + Ghost B + Ghost C + Ghost D
   ENTRY_MODE_A=1,     // Ghost A only
   ENTRY_MODE_B=2,     // Ghost B only
   ENTRY_MODE_C=3,     // Ghost C only
   ENTRY_MODE_D=4      // Ghost D only
};

enum ENUM_MONEY_MANAGEMENT
{
   MONEY_MANAGEMENT_FIXED=0,    // Fixed Lot
   MONEY_MANAGEMENT_RISK=1,     // Risk %
   MONEY_MANAGEMENT_BALANCE=2   // Risk per Balance
};

enum ENUM_NEWS_REDUCTION
{
   NEWS_REDUCTION_OFF=0,        // OFF
   NEWS_REDUCTION_REDUCE_25=1,  // REDUCE 25%
   NEWS_REDUCTION_REDUCE_50=2   // REDUCE 50%
};

enum ENUM_DASHBOARD_MODE
{
   DASHBOARD_MODE_OFF=0,   // Dashboard disabled
   DASHBOARD_MODE_half=1,  // Compact low-load dashboard
   DASHBOARD_MODE_FULL=2   // Full detailed dashboard
};

input group "=== WEB REQUEST ==="
input string InpWebRequestBackupSource="GHOST SCALP"; // Backup source: add in MT5 WebRequest list if used

input group "=== NEWS FILTER ==="
input bool InpNewsFilter=true;                     // HIGH-impact USD news filter
input int InpNewsMinutesBefore=30;                 // Minutes before HIGH-impact USD news
input int InpNewsMinutesAfter=30;                  // Minutes after HIGH-impact USD news
input ENUM_NEWS_REDUCTION InpNewsRiskReduction=NEWS_REDUCTION_OFF; // News Week Risk Reduction: OFF / -25% / -50%

input group "=== SYSTEM ==="
input long InpMagicGhostA=2101; // Magic Number Ghost A
input long InpMagicGhostB=2102; // Magic Number Ghost B
input long InpMagicGhostC=2103; // Magic Number Ghost C
input long InpMagicGhostD=2104; // Magic Number Ghost D
input ENUM_DASHBOARD_MODE InpDashboardMode=DASHBOARD_MODE_FULL; // Dashboard (OFF = fastest)

input group "=== BACKTEST SPEED ==="
input bool InpFastBacktestMode=true;   // Fast backtest: bar-level breach checks instead of tick scans
input bool InpNewBarEvaluation=false;  // Evaluate lanes only on new evaluation bar (fastest)
input int  InpMaxSearchBars=2048;      // Max bars scanned for swings (lower = faster)
input bool InpVerboseLogs=false;       // [SPEED] Journal logging (OFF = much faster)
input bool InpCacheSeries=true;        // [SPEED] Cache H1/M15/M5 series in RAM (tester)
input bool InpCacheSeedScan=true;      // [SPEED] Cache Ghost B seed scan per M15 bar
input bool InpDisableTimerInTester=true; // [SPEED] Skip 1-second OnTimer reconciliation in tester

input group "=== BRANDING / CHART DISPLAY ==="
input bool   InpShowBrand        = true;              // Show brand panel on chart
input string InpBrandTitle       = "GHOST SCALPER V3.11"; // Panel title
input string InpBrandOwner       = "No One";  // Owner name shown on chart
input string InpTelegramLink     = "GHOST SCALP";    // Telegram group link
input bool   InpShowBigWatermark = true;              // Big centered watermark
input int    InpWatermarkSize    = 34;                // Big watermark font size
input ENUM_BASE_CORNER InpBrandCorner = CORNER_LEFT_UPPER; // Panel corner
input int    InpBrandX           = 12;                // Panel X offset (px)
input int    InpBrandY           = 14;                // Panel Y offset (px)
input color  InpBrandTitleColor  = clrGold;           // Title colour
input color  InpBrandTextColor   = clrWhiteSmoke;     // Text colour
input color  InpBrandLinkColor   = clrDeepSkyBlue;    // Telegram link colour
input color  InpBrandPanelColor  = C'18,20,28';       // Panel background
input color  InpBrandBorderColor = clrGold;           // Panel border
input color  InpWatermarkColor   = C'45,48,60';       // Big watermark colour

input group "=== ENTRY MODE ==="
input ENUM_ENTRY_MODE InpStrategyMode=ENTRY_MODE_ALL; // DEFAULT: Ghost A + B + C + D

input group "=== GHOST A MONEY MANAGEMENT ===="
input ENUM_MONEY_MANAGEMENT InpLotModeGhostA=MONEY_MANAGEMENT_BALANCE; // Ghost A: Fixed Lot / Risk % / Risk per Balance
input double InpFixedLotGhostA=0.01; // Fixed Lot / base lot for Risk per Balance
input double InpRiskGhostA=0.25; // Ghost A Risk (%)
input double InpRiskPerBalanceGhostA=1000.0; // Balance represented by base lot

input group "=== GHOST B MONEY MANAGEMENT ===="
input ENUM_MONEY_MANAGEMENT InpLotModeGhostB=MONEY_MANAGEMENT_BALANCE; // Ghost B: Fixed Lot / Risk % / Risk per Balance
input double InpFixedLotGhostB=0.01; // Fixed Lot / base lot for Risk per Balance
input double InpRiskGhostB=0.25; // Ghost B Risk (%)
input double InpRiskPerBalanceGhostB=1000.0; // Balance represented by base lot

input group "=== GHOST C MONEY MANAGEMENT ===="
input ENUM_MONEY_MANAGEMENT InpLotModeGhostC=MONEY_MANAGEMENT_BALANCE; // Ghost C: Fixed Lot / Risk % / Risk per Balance
input double InpFixedLotGhostC=0.01; // Fixed Lot / base lot for Risk per Balance
input double InpRiskGhostC=0.25; // Ghost C Risk (%)
input double InpRiskPerBalanceGhostC=1000.0; // Balance represented by base lot

input group "=== GHOST D MONEY MANAGEMENT ===="
input ENUM_MONEY_MANAGEMENT InpLotModeGhostD=MONEY_MANAGEMENT_BALANCE; // Ghost D: Fixed Lot / Risk % / Risk per Balance
input double InpFixedLotGhostD=0.01; // Fixed Lot / base lot for Risk per Balance
input double InpRiskGhostD=0.25; // Ghost D Risk (%)
input double InpRiskPerBalanceGhostD=1000.0; // Balance represented by base lot

enum PendingOperationOutcome
{
   PENDING_OPERATION_SUCCESS=0,
   PENDING_OPERATION_ATTEMPTED_FAILURE=1,
   PENDING_OPERATION_DEFERRED_NO_ATTEMPT=2
};
enum PendingCancellationOrigin
{
   PENDING_CANCELLATION_ORIGIN_CLIENT_AGE_EXPIRY=0,
   PENDING_CANCELLATION_ORIGIN_DETERMINISTIC_SESSION_CLEANUP=1,
   PENDING_CANCELLATION_ORIGIN_REPLACEMENT_INVALIDATION_EDGE=2,
   PENDING_CANCELLATION_ORIGIN_SIBLING_ACTIVATION_RECONCILIATION=3,
   PENDING_CANCELLATION_ORIGIN_UNRESOLVED=4
};

//+------------------------------------------------------------------+
//| [SPEED] runtime switches                                          |
//+------------------------------------------------------------------+
bool g_in_tester=false;
bool g_fast_mode=false;
bool g_use_h1_cache=false;
bool g_use_series_cache=false;
bool g_log=false;                 // verbose logging enabled

//+------------------------------------------------------------------+
//| [SPEED] series caches (H1 / M15 / M5)                             |
//| Refreshed at most once per tick, and only when a new bar opened.  |
//+------------------------------------------------------------------+
int      g_series_depth=4096;      // M15 / M5 cache depth
int      g_h1_depth=16384;         // H1 cache depth (same as V3.10)

double   g_h1_high[];  double g_h1_low[];  datetime g_h1_time[];
int      g_h1_count=0; datetime g_h1_refresh_bar=0; bool g_h1_dirty=true;

double   g_m15_high[]; double g_m15_low[]; double g_m15_close[]; datetime g_m15_time[];
int      g_m15_count=0; datetime g_m15_refresh_bar=0; bool g_m15_dirty=true;

double   g_m5_high[];  double g_m5_low[];  double g_m5_close[];  datetime g_m5_time[];
int      g_m5_count=0;  datetime g_m5_refresh_bar=0;  bool g_m5_dirty=true;

void SeriesMarkDirty()
{
   g_h1_dirty=true; g_m15_dirty=true; g_m5_dirty=true;
}

void PendingH1SeriesRefresh()
{
   if(!g_use_h1_cache) return;
   if(!g_h1_dirty && g_h1_count>0) return;
   g_h1_dirty=false;
   const datetime bar0=iTime(_Symbol,PERIOD_H1,0);
   if(bar0==g_h1_refresh_bar && g_h1_count>0) return;
   g_h1_refresh_bar=bar0;
   const int n1=CopyHigh(_Symbol,PERIOD_H1,0,g_h1_depth,g_h1_high);
   const int n2=CopyLow(_Symbol,PERIOD_H1,0,g_h1_depth,g_h1_low);
   const int n3=CopyTime(_Symbol,PERIOD_H1,0,g_h1_depth,g_h1_time);
   g_h1_count=(n1<=0||n2<=0||n3<=0)?0:n1;
   if(n2<g_h1_count) g_h1_count=n2;
   if(n3<g_h1_count) g_h1_count=n3;
}
void M15SeriesRefresh()
{
   if(!g_use_series_cache) return;
   if(!g_m15_dirty && g_m15_count>0) return;
   g_m15_dirty=false;
   const datetime bar0=iTime(_Symbol,PERIOD_M15,0);
   if(bar0==g_m15_refresh_bar && g_m15_count>0) return;
   g_m15_refresh_bar=bar0;
   const int n1=CopyHigh(_Symbol,PERIOD_M15,0,g_series_depth,g_m15_high);
   const int n2=CopyLow(_Symbol,PERIOD_M15,0,g_series_depth,g_m15_low);
   const int n3=CopyTime(_Symbol,PERIOD_M15,0,g_series_depth,g_m15_time);
   const int n4=CopyClose(_Symbol,PERIOD_M15,0,g_series_depth,g_m15_close);
   g_m15_count=(n1<=0||n2<=0||n3<=0||n4<=0)?0:n1;
   if(n2<g_m15_count) g_m15_count=n2;
   if(n3<g_m15_count) g_m15_count=n3;
   if(n4<g_m15_count) g_m15_count=n4;
}
void M5SeriesRefresh()
{
   if(!g_use_series_cache) return;
   if(!g_m5_dirty && g_m5_count>0) return;
   g_m5_dirty=false;
   const datetime bar0=iTime(_Symbol,PERIOD_M5,0);
   if(bar0==g_m5_refresh_bar && g_m5_count>0) return;
   g_m5_refresh_bar=bar0;
   const int n1=CopyHigh(_Symbol,PERIOD_M5,0,g_series_depth,g_m5_high);
   const int n2=CopyLow(_Symbol,PERIOD_M5,0,g_series_depth,g_m5_low);
   const int n3=CopyTime(_Symbol,PERIOD_M5,0,g_series_depth,g_m5_time);
   const int n4=CopyClose(_Symbol,PERIOD_M5,0,g_series_depth,g_m5_close);
   g_m5_count=(n1<=0||n2<=0||n3<=0||n4<=0)?0:n1;
   if(n2<g_m5_count) g_m5_count=n2;
   if(n3<g_m5_count) g_m5_count=n3;
   if(n4<g_m5_count) g_m5_count=n4;
}

double H1High(const int shift)
{
   if(!g_use_h1_cache) return iHigh(_Symbol,PERIOD_H1,shift);
   PendingH1SeriesRefresh();
   const int idx=g_h1_count-1-shift;
   return (idx>=0 && idx<g_h1_count)?g_h1_high[idx]:0.0;
}
double H1Low(const int shift)
{
   if(!g_use_h1_cache) return iLow(_Symbol,PERIOD_H1,shift);
   PendingH1SeriesRefresh();
   const int idx=g_h1_count-1-shift;
   return (idx>=0 && idx<g_h1_count)?g_h1_low[idx]:0.0;
}
datetime H1Time(const int shift)
{
   if(!g_use_h1_cache) return iTime(_Symbol,PERIOD_H1,shift);
   PendingH1SeriesRefresh();
   const int idx=g_h1_count-1-shift;
   return (idx>=0 && idx<g_h1_count)?g_h1_time[idx]:0;
}
int H1Bars()
{
   if(!g_use_h1_cache) return iBars(_Symbol,PERIOD_H1);
   PendingH1SeriesRefresh();
   return g_h1_count;
}
// [SPEED] binary search over cached H1 times replaces iBarShift()
int H1ShiftOfTime(const datetime t)
{
   if(!g_use_h1_cache) return iBarShift(_Symbol,PERIOD_H1,t,true);
   PendingH1SeriesRefresh();
   if(g_h1_count<=0 || t<=0) return -1;
   int lo=0,hi=g_h1_count-1,found=-1;
   while(lo<=hi)
   {
      const int mid=(lo+hi)/2;
      if(g_h1_time[mid]==t){ found=mid; break; }
      if(g_h1_time[mid]<t) lo=mid+1; else hi=mid-1;
   }
   if(found<0) return -1;                 // exact=true semantics
   return g_h1_count-1-found;
}

double SeriesHigh(const ENUM_TIMEFRAMES tf,const int shift)
{
   if(g_use_series_cache)
   {
      if(tf==PERIOD_M15){ M15SeriesRefresh(); const int i=g_m15_count-1-shift; return (i>=0&&i<g_m15_count)?g_m15_high[i]:0.0; }
      if(tf==PERIOD_M5 ){ M5SeriesRefresh();  const int i=g_m5_count-1-shift;  return (i>=0&&i<g_m5_count )?g_m5_high[i] :0.0; }
      if(tf==PERIOD_H1 ) return H1High(shift);
   }
   return iHigh(_Symbol,tf,shift);
}
double SeriesLow(const ENUM_TIMEFRAMES tf,const int shift)
{
   if(g_use_series_cache)
   {
      if(tf==PERIOD_M15){ M15SeriesRefresh(); const int i=g_m15_count-1-shift; return (i>=0&&i<g_m15_count)?g_m15_low[i]:0.0; }
      if(tf==PERIOD_M5 ){ M5SeriesRefresh();  const int i=g_m5_count-1-shift;  return (i>=0&&i<g_m5_count )?g_m5_low[i] :0.0; }
      if(tf==PERIOD_H1 ) return H1Low(shift);
   }
   return iLow(_Symbol,tf,shift);
}
double SeriesClose(const ENUM_TIMEFRAMES tf,const int shift)
{
   if(g_use_series_cache)
   {
      if(tf==PERIOD_M15){ M15SeriesRefresh(); const int i=g_m15_count-1-shift; return (i>=0&&i<g_m15_count)?g_m15_close[i]:0.0; }
      if(tf==PERIOD_M5 ){ M5SeriesRefresh();  const int i=g_m5_count-1-shift;  return (i>=0&&i<g_m5_count )?g_m5_close[i] :0.0; }
   }
   return iClose(_Symbol,tf,shift);
}
datetime SeriesTime(const ENUM_TIMEFRAMES tf,const int shift)
{
   if(g_use_series_cache)
   {
      if(tf==PERIOD_M15){ M15SeriesRefresh(); const int i=g_m15_count-1-shift; return (i>=0&&i<g_m15_count)?g_m15_time[i]:0; }
      if(tf==PERIOD_M5 ){ M5SeriesRefresh();  const int i=g_m5_count-1-shift;  return (i>=0&&i<g_m5_count )?g_m5_time[i] :0; }
      if(tf==PERIOD_H1 ) return H1Time(shift);
   }
   return iTime(_Symbol,tf,shift);
}
int SeriesBars(const ENUM_TIMEFRAMES tf)
{
   if(g_use_series_cache)
   {
      if(tf==PERIOD_M15){ M15SeriesRefresh(); return g_m15_count; }
      if(tf==PERIOD_M5 ){ M5SeriesRefresh();  return g_m5_count;  }
      if(tf==PERIOD_H1 ) return H1Bars();
   }
   return iBars(_Symbol,tf);
}

//+------------------------------------------------------------------+
//| [SPEED] O(1) ticket hash map (replaces 4096-slot linear scans)    |
//+------------------------------------------------------------------+
#define TICKET_MAP_SIZE 16384
#define TICKET_MAP_MASK (TICKET_MAP_SIZE-1)
ulong g_tm_key[TICKET_MAP_SIZE];
int   g_tm_val[TICKET_MAP_SIZE];          // -1 empty, -2 tombstone, >=0 ring slot
int   g_tm_tomb=0;

int TicketHash(const ulong ticket){ return (int)((ticket*(ulong)2654435761)&(ulong)TICKET_MAP_MASK); }
void TicketMapReset()
{
   ArrayInitialize(g_tm_val,-1);
   ArrayInitialize(g_tm_key,0);
   g_tm_tomb=0;
}
int TicketMapGet(const ulong ticket)
{
   if(ticket==0) return -1;
   int i=TicketHash(ticket);
   for(int probe=0;probe<TICKET_MAP_SIZE;probe++)
   {
      const int v=g_tm_val[i];
      if(v==-1) return -1;
      if(v>=0 && g_tm_key[i]==ticket) return v;
      i=(i+1)&TICKET_MAP_MASK;
   }
   return -1;
}
void TicketMapPut(const ulong ticket,const int slot)
{
   if(ticket==0) return;
   int i=TicketHash(ticket); int first_free=-1;
   for(int probe=0;probe<TICKET_MAP_SIZE;probe++)
   {
      const int v=g_tm_val[i];
      if(v==-2 && first_free<0) first_free=i;
      if(v==-1){ const int dst=(first_free>=0)?first_free:i; if(g_tm_val[dst]==-2) g_tm_tomb--; g_tm_key[dst]=ticket; g_tm_val[dst]=slot; return; }
      if(v>=0 && g_tm_key[i]==ticket){ g_tm_val[i]=slot; return; }
      i=(i+1)&TICKET_MAP_MASK;
   }
   if(first_free>=0){ g_tm_key[first_free]=ticket; g_tm_val[first_free]=slot; g_tm_tomb--; }
}
void TicketMapRebuild();                    // defined after the ring arrays exist
void TicketMapErase(const ulong ticket)
{
   if(ticket==0) return;
   int i=TicketHash(ticket);
   for(int probe=0;probe<TICKET_MAP_SIZE;probe++)
   {
      const int v=g_tm_val[i];
      if(v==-1) return;
      if(v>=0 && g_tm_key[i]==ticket)
      {
         g_tm_val[i]=-2; g_tm_key[i]=0; g_tm_tomb++;
         if(g_tm_tomb>TICKET_MAP_SIZE/4) TicketMapRebuild();   // keep probes short forever
         return;
      }
      i=(i+1)&TICKET_MAP_MASK;
   }
}

//+------------------------------------------------------------------+
//| [SPEED] sorted signal-time sets with binary search                |
//| set 0 = "consumed" (mirrors the order->signal ring exactly)       |
//| set 1 = "ineligible" (mirrors the ineligible ring exactly)        |
//+------------------------------------------------------------------+
#define PSET_COUNT 2
#define PSET_LANES 4
#define PSET_CAP   8192
datetime g_pset_time[PSET_COUNT][PSET_LANES][2][PSET_CAP];
int      g_pset_cnt [PSET_COUNT][PSET_LANES][2][PSET_CAP];
int      g_pset_size[PSET_COUNT][PSET_LANES][2];

int PSetFind(const int set,const int lane,const int side,const datetime t)
{
   const int n=g_pset_size[set][lane][side];
   int lo=0,hi=n-1;
   while(lo<=hi)
   {
      const int mid=(lo+hi)>>1;
      const datetime v=g_pset_time[set][lane][side][mid];
      if(v==t) return mid;
      if(v<t) lo=mid+1; else hi=mid-1;
   }
   return -(lo+1);
}
bool PSetHas(const int set,const int lane,const int side,const datetime t)
{
   if(t<=0 || lane<0 || lane>=PSET_LANES) return false;
   return PSetFind(set,lane,side,t)>=0;
}
void PSetAdd(const int set,const int lane,const int side,const datetime t)
{
   if(t<=0 || lane<0 || lane>=PSET_LANES) return;
   const int f=PSetFind(set,lane,side,t);
   if(f>=0){ g_pset_cnt[set][lane][side][f]++; return; }
   const int n=g_pset_size[set][lane][side];
   if(n>=PSET_CAP) return;
   const int ins=-(f+1);
   for(int i=n;i>ins;i--)
   {
      g_pset_time[set][lane][side][i]=g_pset_time[set][lane][side][i-1];
      g_pset_cnt [set][lane][side][i]=g_pset_cnt [set][lane][side][i-1];
   }
   g_pset_time[set][lane][side][ins]=t;
   g_pset_cnt [set][lane][side][ins]=1;
   g_pset_size[set][lane][side]=n+1;
}
void PSetRemove(const int set,const int lane,const int side,const datetime t)
{
   if(t<=0 || lane<0 || lane>=PSET_LANES) return;
   const int f=PSetFind(set,lane,side,t);
   if(f<0) return;
   if(--g_pset_cnt[set][lane][side][f]>0) return;
   const int n=g_pset_size[set][lane][side];
   for(int i=f;i<n-1;i++)
   {
      g_pset_time[set][lane][side][i]=g_pset_time[set][lane][side][i+1];
      g_pset_cnt [set][lane][side][i]=g_pset_cnt [set][lane][side][i+1];
   }
   g_pset_size[set][lane][side]=n-1;
}
void PSetReset()
{
   for(int s=0;s<PSET_COUNT;s++)
      for(int l=0;l<PSET_LANES;l++)
         for(int d=0;d<2;d++)
            g_pset_size[s][l][d]=0;
}
#define PSET_CONSUMED   0
#define PSET_INELIGIBLE 1

//+------------------------------------------------------------------+
//| [SPEED] processed-activation hash set (replaces 4096 linear scan) |
//+------------------------------------------------------------------+
#define ACT_MAP_SIZE 16384
#define ACT_MAP_MASK (ACT_MAP_SIZE-1)
ulong g_am_key[ACT_MAP_SIZE];
char  g_am_state[ACT_MAP_SIZE];           // 0 empty, 1 used, 2 tombstone
int   g_am_tomb=0;
void ActMapRebuild();
void ActMapReset(){ ArrayInitialize(g_am_key,0); ArrayInitialize(g_am_state,0); g_am_tomb=0; }
bool ActMapHas(const ulong ticket)
{
   if(ticket==0) return false;
   int i=TicketHash(ticket);
   for(int probe=0;probe<ACT_MAP_SIZE;probe++)
   {
      if(g_am_state[i]==0) return false;
      if(g_am_state[i]==1 && g_am_key[i]==ticket) return true;
      i=(i+1)&ACT_MAP_MASK;
   }
   return false;
}
void ActMapAdd(const ulong ticket)
{
   if(ticket==0) return;
   int i=TicketHash(ticket); int first_free=-1;
   for(int probe=0;probe<ACT_MAP_SIZE;probe++)
   {
      if(g_am_state[i]==2 && first_free<0) first_free=i;
      if(g_am_state[i]==0){ const int dst=(first_free>=0)?first_free:i; g_am_key[dst]=ticket; g_am_state[dst]=1; return; }
      if(g_am_state[i]==1 && g_am_key[i]==ticket) return;
      i=(i+1)&ACT_MAP_MASK;
   }
   if(first_free>=0){ g_am_key[first_free]=ticket; g_am_state[first_free]=1; }
}
void ActMapErase(const ulong ticket)
{
   if(ticket==0) return;
   int i=TicketHash(ticket);
   for(int probe=0;probe<ACT_MAP_SIZE;probe++)
   {
      if(g_am_state[i]==0) return;
      if(g_am_state[i]==1 && g_am_key[i]==ticket)
      {
         g_am_state[i]=2; g_am_key[i]=0; g_am_tomb++;
         if(g_am_tomb>ACT_MAP_SIZE/4){ ActMapRebuild(); g_am_tomb=0; }
         return;
      }
      i=(i+1)&ACT_MAP_MASK;
   }
}

//+------------------------------------------------------------------+
//| [SPEED] per-tick pending-order snapshot                           |
//| Six helpers used to rescan OrdersTotal() independently; now the   |
//| order list is read once and reused until it actually changes.     |
//+------------------------------------------------------------------+
#define ORD_SNAP_MAX 512
ulong    g_ord_ticket[ORD_SNAP_MAX];
long     g_ord_magic [ORD_SNAP_MAX];
bool     g_ord_buy   [ORD_SNAP_MAX];
double   g_ord_price [ORD_SNAP_MAX];
datetime g_ord_setup [ORD_SNAP_MAX];
datetime g_ord_sig   [ORD_SNAP_MAX];
int      g_ord_count=0;
bool     g_ord_valid=false;

void OrdersSnapshotInvalidate(){ g_ord_valid=false; }

datetime PendingMappedOrderSignal(const ulong ticket);
datetime PendingCommentSignalTime(const string comment);

void OrdersSnapshotBuild()
{
   if(g_ord_valid) return;
   g_ord_count=0;
   const int total=OrdersTotal();
   for(int i=0;i<total && g_ord_count<ORD_SNAP_MAX;i++)
   {
      const ulong ticket=OrderGetTicket(i);
      if(ticket==0) continue;
      const ENUM_ORDER_TYPE type=(ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      g_ord_ticket[g_ord_count]=ticket;
      g_ord_magic [g_ord_count]=OrderGetInteger(ORDER_MAGIC);
      g_ord_buy   [g_ord_count]=(type==ORDER_TYPE_BUY || type==ORDER_TYPE_BUY_LIMIT || type==ORDER_TYPE_BUY_STOP || type==ORDER_TYPE_BUY_STOP_LIMIT);
      g_ord_price [g_ord_count]=OrderGetDouble(ORDER_PRICE_OPEN);
      g_ord_setup [g_ord_count]=(datetime)OrderGetInteger(ORDER_TIME_SETUP);
      datetime sig=PendingMappedOrderSignal(ticket);
      if(sig<=0) sig=PendingCommentSignalTime(OrderGetString(ORDER_COMMENT));
      g_ord_sig   [g_ord_count]=sig;
      g_ord_count++;
   }
   g_ord_valid=true;
}

//+------------------------------------------------------------------+
//| logging (gated)                                                   |
//+------------------------------------------------------------------+
string PendingCancellationOriginName(const PendingCancellationOrigin origin)
{
   switch(origin)
   {
      case PENDING_CANCELLATION_ORIGIN_CLIENT_AGE_EXPIRY: return "CLIENT_AGE_EXPIRY";
      case PENDING_CANCELLATION_ORIGIN_DETERMINISTIC_SESSION_CLEANUP: return "DETERMINISTIC_SESSION_CLEANUP";
      case PENDING_CANCELLATION_ORIGIN_REPLACEMENT_INVALIDATION_EDGE: return "REPLACEMENT_INVALIDATION_EDGE";
      case PENDING_CANCELLATION_ORIGIN_SIBLING_ACTIVATION_RECONCILIATION: return "SIBLING_ACTIVATION_RECONCILIATION";
      default: return "UNRESOLVED";
   }
}
string PendingOperationOutcomeName(const PendingOperationOutcome outcome)
{
   if(outcome==PENDING_OPERATION_SUCCESS) return "COMPLETED_CANCELLATION";
   if(outcome==PENDING_OPERATION_ATTEMPTED_FAILURE) return "ATTEMPTED_FAILURE";
   return "DEFERRED_NO_ATTEMPT";
}
void PendingEmitCancellationDecision(const PendingCancellationOrigin origin,const PendingOperationOutcome outcome,const ulong ticket)
{
   if(!g_log) return; // [SPEED] journal output is extremely slow in the tester
   Print("HOST_CADENCE_CANCELLATION_DECISION_V1 origin=",PendingCancellationOriginName(origin)," dispositions=",PendingOperationOutcomeName(outcome)," ticket=",ticket);
}

//+------------------------------------------------------------------+
//| state                                                             |
//+------------------------------------------------------------------+
int g_pending_deferred_cancellation_origin_mask[16][2];
ulong g_pending_deferred_cancellation_ticket[16][2][4];
void PendingResetDeferredCancellationEdge(const int lane,const bool buy,const PendingCancellationOrigin origin)
{
   const int origin_index=(int)origin; if(origin_index<0 || origin_index>=4) return;
   const int side=buy?0:1; const int bit=1<<origin_index;
   g_pending_deferred_cancellation_origin_mask[lane][side]&=~bit;
   g_pending_deferred_cancellation_ticket[lane][side][origin_index]=0;
}
bool PendingDeferredCancellationEdgeSeen(const int lane,const bool buy,const PendingCancellationOrigin origin,const ulong ticket)
{
   const int origin_index=(int)origin; if(origin_index<0 || origin_index>=4) return false;
   const int side=buy?0:1; const int bit=1<<origin_index;
   if((g_pending_deferred_cancellation_origin_mask[lane][side]&bit)!=0) return g_pending_deferred_cancellation_ticket[lane][side][origin_index]==ticket;
   return false;
}
void PendingRecordDeferredCancellationEdge(const int lane,const bool buy,const PendingCancellationOrigin origin,const ulong ticket)
{
   const int origin_index=(int)origin; if(origin_index<0 || origin_index>=4) return;
   const int side=buy?0:1; const int bit=1<<origin_index;
   g_pending_deferred_cancellation_origin_mask[lane][side]|=bit;
   g_pending_deferred_cancellation_ticket[lane][side][origin_index]=ticket;
}
int g_pending_ineligible_next[16][2];
int g_pending_ineligible_count[16][2];
datetime g_pending_ineligible_signal[16][2][512];
ulong g_pending_client_expiry_host_last_sweep_ms[16];
int g_pending_client_expiry_timer_elapsed_seconds[16];
int g_pending_timer_reconciliation_elapsed_seconds[16];
double g_pending_confirmed_snapshot_price[16][2];
datetime g_pending_confirmed_snapshot_time[16][2];
int g_pending_confirmed_snapshot_counter[16][2];
double g_pending_confirmed_last_placed_pivot[16][2];
datetime g_pending_confirmed_last_placed_time[16][2];
double g_pending_confirmed_last_activated_pivot[16][2];
datetime g_pending_confirmed_last_activated_time[16][2];
datetime g_pending_source_cache_time[16][2][512];
double g_pending_source_cache_pivot[16][2][512];
long g_pending_source_cache_confirmation_key[16][2][512];
int g_pending_source_cache_count[16][2];
datetime g_pending_source_cache_scan_watermark[16][2];
datetime g_pending_runtime_current_confirmation[16][2];
ulong g_pending_order_signal_ticket[4096];
datetime g_pending_order_signal_time[4096];
int g_pending_order_signal_lane[4096];
int g_pending_order_signal_side[4096];
long g_pending_order_signal_episode_id[4096];
int g_pending_order_signal_next=0;
datetime g_pending_post_activation_time[16][2][64];
double g_pending_post_activation_entry[16][2][64];
double g_pending_post_activation_pivot[16][2][64];
ulong g_pending_post_activation_activation_msc[16][2][64];
long g_pending_post_activation_eligible_sequence[16][2][64];
int g_pending_post_activation_count[16][2];
long g_pending_accepted_schedule_sequence[16];
datetime g_pending_accepted_schedule_bar[16];
ulong g_pending_accepted_schedule_tick_msc[16];
ulong g_pending_processed_activation_order[4096];
int g_pending_processed_activation_next=0;
bool g_pending_activation_episode_active[16][2];
long g_pending_activation_episode_id[16][2];
datetime g_pending_activation_episode_source_time[16][2];
double g_pending_activation_episode_source_entry[16][2];
ulong g_pending_activation_episode_live_ticket[16][2];
datetime g_pending_activation_episode_live_time[16][2];
double g_pending_activation_episode_live_entry[16][2];
long g_pending_activation_episode_eligible_sequence[16][2];
long g_pending_activation_episode_confirmation_floor[16][2];
int g_pending_activation_episode_successful_placements[16][2];
long g_pending_activation_episode_next_id=1;
datetime g_pending_armed_archive_time[16][2][512];
double g_pending_armed_archive_pivot[16][2][512];
int g_pending_armed_archive_count[16][2];
datetime g_pending_fresh_runtime_confirmation_time[16][2];
double g_pending_fresh_runtime_confirmation_pivot[16][2];
datetime g_pending_continuity_source_time[16][2];
double g_pending_continuity_source_pivot[16][2];
const bool G_PENDING_EXECUTABLE_ADMITTED=true;
const int G_PENDING_LANE_COUNT=4;
const int G_PENDING_ALL_MODE=0;
int g_pending_timer_base_seconds=0;
const ENUM_TIMEFRAMES G_PENDING_DEFAULT_EVALUATION_TIMEFRAME=PERIOD_M15;
const bool G_PENDING_SCHEDULE_EVERY_TICK=false;
const ENUM_ACCOUNT_INFO_DOUBLE G_PENDING_RISK_BASIS=ACCOUNT_BALANCE;

bool PendingLaneSelected(const int lane)
{
   if(InpStrategyMode==G_PENDING_ALL_MODE) return true;
   switch(lane)
   {
      case 0: return InpStrategyMode==1;
      case 1: return InpStrategyMode==2;
      case 2: return InpStrategyMode==3;
      case 3: return InpStrategyMode==4;
      default: return false;
   }
}
int PendingLaneAllowedWeekdayMask(const int lane)
{
   switch(lane)
   {
      case 0: return 127;
      case 1: return 62;
      case 2: return 127;
      case 3: return 127;
      default: return 127;
   }
}
string PendingSignalComment(const int lane,const bool buy,const datetime signal_time)
{
   return "GS_"+IntegerToString(lane)+(buy?"_B_":"_S_")+IntegerToString((long)signal_time);
}
string PendingLaneOrderComment(const int lane,const bool buy,const datetime signal_time)
{
   switch(lane)
   {
      case 0: return "Ghost A";
      case 1: return "Ghost B";
      case 2: return "Ghost C";
      case 3: return "Ghost D";
      default: return PendingSignalComment(lane,buy,signal_time);
   }
}
ENUM_TIMEFRAMES PendingLaneEvaluationTimeframe(const int lane)
{
   switch(lane)
   {
      case 0: return PERIOD_M15;
      case 1: return PERIOD_M15;
      case 2: return PERIOD_M15;
      case 3: return PERIOD_M15;
      default: return G_PENDING_DEFAULT_EVALUATION_TIMEFRAME;
   }
}
void PendingSignalInventoryConfig(const int lane,int &mode,int &capacity)
{
   mode=0; capacity=1;
   switch(lane)
   {
      case 0: mode=2; capacity=512; return;
      case 1: mode=2; capacity=512; return;
      case 2: mode=1; capacity=512; return;
      case 3: mode=1; capacity=512; return;
      default: return;
   }
}
void PendingSignalSourceSelectionConfig(const int lane,int &mode,int &fallback_depth,bool &reuse_after_activation)
{
   mode=-1; fallback_depth=0; reuse_after_activation=false;
   switch(lane)
   {
      case 0: mode=0; fallback_depth=0; reuse_after_activation=true; return;
      case 1: mode=0; fallback_depth=0; reuse_after_activation=false; return;
      case 2: mode=1; fallback_depth=3; reuse_after_activation=true; return;
      case 3: mode=1; fallback_depth=2; reuse_after_activation=true; return;
      default: return;
   }
}
void PendingSignalSourceCacheConfig(const int lane,const bool buy,int &initial_historical_count,int &maximum_retained_sources)
{
   initial_historical_count=1; maximum_retained_sources=1;
   switch(lane)
   {
      case 0: initial_historical_count=buy?1:1; maximum_retained_sources=1; return;
      case 1: initial_historical_count=buy?1:1; maximum_retained_sources=1; return;
      case 2: initial_historical_count=buy?1:1; maximum_retained_sources=4; return;
      case 3: initial_historical_count=buy?3:1; maximum_retained_sources=3; return;
      default: return;
   }
}
int PendingPostExitCooldownSeconds(const int lane,const bool buy)
{
   switch(lane)
   {
      case 0: return buy?0:0;
      case 1: return buy?300:300;
      case 2: return buy?0:0;
      case 3: return buy?0:0;
      default: return 0;
   }
}
int PendingLaneCapacity(const int lane)
{
   switch(lane)
   {
      case 0: return 2;
      case 1: return 1;
      case 2: return 2;
      case 3: return 2;
      default: return 1;
   }
}
int PendingRuntimeSourceDiscoveryMode(const int lane){ return 1; }
bool PendingCurrentConfirmationAdmissionIndependent(const int lane)
{
   switch(lane)
   {
      case 0: case 1: case 2: case 3: return true;
      default: return false;
   }
}
bool PendingUsesLegacyConfirmationContinuity(const int lane)
{
   switch(lane)
   {
      case 0: return true;
      case 1: return false;
      case 2: return true;
      case 3: return true;
      default: return false;
   }
}
bool PendingUsesConfirmedSeedBreakoutPolicy(const int lane)
{
   switch(lane)
   {
      case 0: return false;
      case 1: return true;
      case 2: return false;
      case 3: return false;
      default: return false;
   }
}
int PendingCachedSourceBreachScope(const int lane,const bool buy)
{
   switch(lane)
   {
      case 0: return 1;
      case 1: return 0;
      case 2: return 1;
      case 3: return 1;
      default: return 0;
   }
}
int PendingCachedSourceBreachBoundary(const int lane,const bool buy)
{
   switch(lane)
   {
      case 0: return 1;
      case 1: return 0;
      case 2: return 1;
      case 3: return 1;
      default: return 0;
   }
}
bool PendingSignalConsumed(const int lane,const bool buy,const datetime signal_time)
{
   if(signal_time<=0) return false;
   const int side=buy?0:1;
   // [SPEED] was: linear scan of 4096 ring slots on every call
   if(PSetHas(PSET_CONSUMED,lane,side,signal_time)) return true;
   for(int i=0;i<g_pending_post_activation_count[lane][side];i++)
      if(g_pending_post_activation_time[lane][side][i]==signal_time) return true;
   return false;
}
double PendingLaneDirectionalOffsetPoints(const int lane,const bool buy)
{
   switch(lane)
   {
      case 0: return buy?-180:180;
      case 1: return buy?-150:190;
      case 2: return buy?-220:220;
      case 3: return buy?-220:125;
      default: return 0.0;
   }
}
int PendingCachedSourceBreachPolicy(const int lane,const bool buy)
{
   switch(lane)
   {
      case 0: return 1;
      case 1: return 0;
      case 2: return 1;
      case 3: return 1;
      default: return 0;
   }
}
int PendingCachedSourceBreachLookback(const int lane,const bool buy)
{
   switch(lane)
   {
      case 0: return 1;
      case 1: return 0;
      case 2: return 0;
      case 3: return buy?1:0;
      default: return 0;
   }
}
int PendingLiveOrderFrontierPolicy(const int lane,const bool buy)
{
   switch(lane)
   {
      case 0: return 1;
      case 1: return 0;
      case 2: return 1;
      case 3: return 0;
      default: return 0;
   }
}
int PendingSignalSelectionPriority(const int lane)
{
   switch(lane)
   {
      case 0: return 0;
      case 1: return 2;
      case 2: return 1;
      case 3: return 3;
      default: return 0;
   }
}
int PendingLaneTimerReconciliationInterval(const int lane)
{
   switch(lane)
   {
      case 0: return 0;
      case 1: return 1;
      case 2: return 0;
      case 3: return 0;
      default: return 0;
   }
}
int PendingLaneCancellationMode(const int lane){ return (lane==1)?1:0; }
int PendingLaneExpirySeconds(const int lane){ return 0; }
int PendingLaneExpiryTransport(const int lane){ return 0; }
double PendingLaneFixedLots(const int lane)
{
   switch(lane)
   {
      case 0: return InpFixedLotGhostA;
      case 1: return InpFixedLotGhostB;
      case 2: return InpFixedLotGhostC;
      case 3: return InpFixedLotGhostD;
      default: return 0.01;
   }
}
double PendingLaneRiskPercent(const int lane)
{
   switch(lane)
   {
      case 0: return InpRiskGhostA;
      case 1: return InpRiskGhostB;
      case 2: return InpRiskGhostC;
      case 3: return InpRiskGhostD;
      default: return 0.0;
   }
}
double PendingLaneRiskPerBalanceAmount(const int lane)
{
   switch(lane)
   {
      case 0: return InpRiskPerBalanceGhostA;
      case 1: return InpRiskPerBalanceGhostB;
      case 2: return InpRiskPerBalanceGhostC;
      case 3: return InpRiskPerBalanceGhostD;
      default: return 1000.0;
   }
}
int PendingEverArmedArchiveCapacity(const int lane)
{
   switch(lane)
   {
      case 0: return 0;
      case 1: return 0;
      case 2: return 4;
      case 3: return 3;
      default: return 0;
   }
}
int PendingCombinedSourceCount(const int lane,const bool buy,const int working_count)
{
   const int side=buy?0:1;
   return working_count+g_pending_armed_archive_count[lane][side];
}
void PendingEverArmedArchiveRemove(const int lane,const bool buy,const datetime signal_time)
{
   if(signal_time<=0) return;
   const int side=buy?0:1;
   const int count=g_pending_armed_archive_count[lane][side];
   for(int i=0;i<count;i++)
   {
      if(g_pending_armed_archive_time[lane][side][i]!=signal_time) continue;
      for(int k=i;k<count-1;k++){ g_pending_armed_archive_time[lane][side][k]=g_pending_armed_archive_time[lane][side][k+1]; g_pending_armed_archive_pivot[lane][side][k]=g_pending_armed_archive_pivot[lane][side][k+1]; }
      g_pending_armed_archive_time[lane][side][count-1]=0; g_pending_armed_archive_pivot[lane][side][count-1]=0.0;
      g_pending_armed_archive_count[lane][side]=count-1;
      return;
   }
}
void PendingEverArmedArchivePush(const int lane,const bool buy,const int capacity,const datetime signal_time,const double pivot)
{
   if(capacity<=0 || signal_time<=0 || pivot<=0.0) return;
   const int side=buy?0:1;
   int count=g_pending_armed_archive_count[lane][side];
   for(int i=0;i<count;i++) if(g_pending_armed_archive_time[lane][side][i]==signal_time){ g_pending_armed_archive_pivot[lane][side][i]=pivot; return; }
   const int upper=MathMin(count,capacity-1);
   for(int i=upper;i>=1;i--){ g_pending_armed_archive_time[lane][side][i]=g_pending_armed_archive_time[lane][side][i-1]; g_pending_armed_archive_pivot[lane][side][i]=g_pending_armed_archive_pivot[lane][side][i-1]; }
   g_pending_armed_archive_time[lane][side][0]=signal_time; g_pending_armed_archive_pivot[lane][side][0]=pivot;
   if(count<capacity) g_pending_armed_archive_count[lane][side]=count+1;
}
void PendingLegacyClearConfirmationContinuityForSignal(const int lane,const bool buy,const datetime signal_time)
{
   const int side=buy?0:1;
   if(g_pending_continuity_source_time[lane][side]==signal_time){ g_pending_continuity_source_time[lane][side]=0; g_pending_continuity_source_pivot[lane][side]=0.0; }
}
void PendingLegacyClearFreshRuntimeConfirmation(const int lane,const bool buy)
{
   const int side=buy?0:1;
   g_pending_fresh_runtime_confirmation_time[lane][side]=0;
   g_pending_fresh_runtime_confirmation_pivot[lane][side]=0.0;
}
void PendingLegacyRememberFreshRuntimeConfirmation(const int lane,const bool buy,const datetime signal_time,const double pivot)
{
   const int side=buy?0:1;
   g_pending_fresh_runtime_confirmation_time[lane][side]=signal_time;
   g_pending_fresh_runtime_confirmation_pivot[lane][side]=pivot;
}
bool PendingSideEnabled(const int lane,const bool buy)
{
   switch(lane)
   {
      case 0: case 1: case 2: case 3: return true;
      default: return false;
   }
}
long PendingLaneMagic(const int lane)
{
   switch(lane)
   {
      case 0: return InpMagicGhostA;
      case 1: return InpMagicGhostB;
      case 2: return InpMagicGhostC;
      case 3: return InpMagicGhostD;
      default: return 0;
   }
}
bool PendingLaneFixedMode(const int lane)
{
   switch(lane)
   {
      case 0: return InpLotModeGhostA==MONEY_MANAGEMENT_FIXED;
      case 1: return InpLotModeGhostB==MONEY_MANAGEMENT_FIXED;
      case 2: return InpLotModeGhostC==MONEY_MANAGEMENT_FIXED;
      case 3: return InpLotModeGhostD==MONEY_MANAGEMENT_FIXED;
      default: return false;
   }
}
bool PendingLaneRiskMode(const int lane)
{
   switch(lane)
   {
      case 0: return InpLotModeGhostA==MONEY_MANAGEMENT_RISK;
      case 1: return InpLotModeGhostB==MONEY_MANAGEMENT_RISK;
      case 2: return InpLotModeGhostC==MONEY_MANAGEMENT_RISK;
      case 3: return InpLotModeGhostD==MONEY_MANAGEMENT_RISK;
      default: return false;
   }
}
bool PendingLaneRiskPerBalanceMode(const int lane)
{
   switch(lane)
   {
      case 0: return InpLotModeGhostA==MONEY_MANAGEMENT_BALANCE;
      case 1: return InpLotModeGhostB==MONEY_MANAGEMENT_BALANCE;
      case 2: return InpLotModeGhostC==MONEY_MANAGEMENT_BALANCE;
      case 3: return InpLotModeGhostD==MONEY_MANAGEMENT_BALANCE;
      default: return false;
   }
}
bool PendingLaneDefersStrategyCancellationWhileBrokerClosed(const int lane)
{
   switch(lane)
   {
      case 0: return false;
      case 1: case 2: case 3: return true;
      default: return false;
   }
}
int PendingLaneClientExpiryEvaluationCadence(const int lane)
{
   switch(lane)
   {
      case 0: return 0;
      case 1: return 3;
      case 2: return 1;
      case 3: return 1;
      default: return 0;
   }
}
int PendingLaneHostMonotonicExpirySampling(const int lane){ return (lane==1)?1:0; }
int PendingLaneClientExpiryTimerIntervalSeconds(const int lane){ return (lane==1)?1:0; }
bool PendingDeleteDistanceEnabled(const int lane){ return (lane==1); }
double PendingDeleteDistancePointMultiplier(const int lane){ return (lane==1)?5.0:0.0; }
double PendingDeleteDistanceTickPointFloorMultiplier(const int lane){ return (lane==1)?2.0:0.0; }
int PendingTimerGreatestCommonDivisor(int left,int right)
{
   if(left<0) left=-left; if(right<0) right=-right;
   while(right!=0){ const int remainder=left%right; left=right; right=remainder; }
   return left;
}
int PendingSelectedTimerBaseSeconds()
{
   int base_seconds=0;
   for(int lane=0;lane<G_PENDING_LANE_COUNT;lane++)
   {
      if(!PendingLaneSelected(lane)) continue;
      const int reconciliation=PendingLaneTimerReconciliationInterval(lane);
      if(reconciliation>0) base_seconds=base_seconds==0?reconciliation:PendingTimerGreatestCommonDivisor(base_seconds,reconciliation);
      if(PendingLaneClientExpiryEvaluationCadence(lane)==2)
      {
         const int expiry_timer=PendingLaneClientExpiryTimerIntervalSeconds(lane);
         if(expiry_timer>0) base_seconds=base_seconds==0?expiry_timer:PendingTimerGreatestCommonDivisor(base_seconds,expiry_timer);
      }
   }
   return base_seconds;
}
bool PendingHostMonotonicClientExpiryDue(const int lane,const ulong host_now_ms)
{
   if(PendingLaneClientExpiryEvaluationCadence(lane)!=3) return false;
   const int interval_seconds=PendingLaneClientExpiryTimerIntervalSeconds(lane);
   if(interval_seconds<=0) return false;
   const ulong interval_ms=(ulong)interval_seconds*1000;
   const ulong last_ms=g_pending_client_expiry_host_last_sweep_ms[lane];
   if(PendingLaneHostMonotonicExpirySampling(lane)==1)
   {
      if(last_ms==0) return true;
      const ulong elapsed_ms=host_now_ms-last_ms;
      if(elapsed_ms<interval_ms) return false;
      return true;
   }
   if(last_ms==0){ g_pending_client_expiry_host_last_sweep_ms[lane]=host_now_ms; return false; }
   const ulong elapsed_ms=host_now_ms-last_ms;
   if(elapsed_ms<interval_ms) return false;
   const ulong elapsed_intervals=elapsed_ms/interval_ms;
   g_pending_client_expiry_host_last_sweep_ms[lane]=last_ms+elapsed_intervals*interval_ms;
   return true;
}
bool PendingLaneCancelSibling(const int lane){ return false; }
bool PendingLaneModifyExisting(const int lane){ return false; }
bool PendingLaneRawPositionModify(const int lane){ return true; }
bool PendingLaneRequiresOpenBrokerTradeSession(const int lane){ return true; }
bool PendingLaneProtectionRequiresOpenSession(const int lane){ return (lane==1); }
bool PendingLaneDailySession(const int lane,int &start_second,int &end_second,bool &cancel_outside)
{
   start_second=0; end_second=0; cancel_outside=false;
   switch(lane)
   {
      case 0: return false;
      case 1: start_second=4500; end_second=80100; cancel_outside=true; return true;
      case 2: return false;
      case 3: return false;
      default: return false;
   }
}
void PendingLaneInitialProtection(const int lane,double &sl_points,double &tp_points)
{
   sl_points=0.0; tp_points=0.0;
   switch(lane)
   {
      case 0: sl_points=500;  tp_points=1500; return;
      case 1: sl_points=500;  tp_points=2500; return;
      case 2: sl_points=1000; tp_points=2500; return;
      case 3: sl_points=800;  tp_points=1700; return;
      default: return;
   }
}
void PendingSwingRule(const int lane,const bool buy,int &left_bars,int &right_bars,int &tie_policy,int &search_bars,int &delay_seconds,double &offset_points)
{
   left_bars=0; right_bars=0; tie_policy=0; search_bars=0; delay_seconds=0; offset_points=0.0;
   switch(lane)
   {
      case 0:
         if(buy){ left_bars=10; right_bars=7; tie_policy=0; search_bars=InpMaxSearchBars; delay_seconds=0; offset_points=-180; }
         else   { left_bars=10; right_bars=7; tie_policy=0; search_bars=InpMaxSearchBars; delay_seconds=0; offset_points=180; }
         return;
      case 1:
         if(buy){ left_bars=13; right_bars=3; tie_policy=1; search_bars=MathMin(168,InpMaxSearchBars); delay_seconds=0; offset_points=-150; }
         else   { left_bars=10; right_bars=4; tie_policy=1; search_bars=MathMin(168,InpMaxSearchBars); delay_seconds=0; offset_points=190; }
         return;
      case 2:
         if(buy){ left_bars=7; right_bars=5; tie_policy=0; search_bars=InpMaxSearchBars; delay_seconds=0; offset_points=-220; }
         else   { left_bars=7; right_bars=5; tie_policy=0; search_bars=InpMaxSearchBars; delay_seconds=0; offset_points=220; }
         return;
      case 3:
         if(buy){ left_bars=26; right_bars=20; tie_policy=0; search_bars=MathMin(168,InpMaxSearchBars); delay_seconds=0; offset_points=-180; }
         else   { left_bars=26; right_bars=20; tie_policy=1; search_bars=MathMin(168,InpMaxSearchBars); delay_seconds=0; offset_points=180; }
         return;
      default: return;
   }
}
int PendingSwingConfirmationBoundary(const int lane,const bool buy){ return 0; }
void PendingTrailingRule(const int lane,const bool buy,const bool take_profit,int &mode,int &activation_evaluation,double &activation,double &distance,double &step)
{
   mode=0; activation_evaluation=0; activation=0.0; distance=0.0; step=0.0;
   switch(lane)
   {
      case 0:
         if(buy && !take_profit){ mode=1; activation_evaluation=0; activation=0; distance=90; step=30; }
         if(!buy && !take_profit){ mode=1; activation_evaluation=1; activation=100; distance=100; step=30; }
         return;
      case 1:
         if(buy && !take_profit){ mode=1; activation_evaluation=0; activation=15; distance=115; step=40; }
         if(!buy && !take_profit){ mode=1; activation_evaluation=1; activation=10; distance=75; step=30; }
         return;
      case 2:
         if(buy && !take_profit){ mode=1; activation_evaluation=0; activation=15; distance=90; step=20; }
         if(!buy && !take_profit){ mode=1; activation_evaluation=0; activation=25; distance=85; step=35; }
         return;
      case 3:
         if(buy && !take_profit){ mode=1; activation_evaluation=0; activation=100; distance=35; step=55; }
         if(!buy && !take_profit){ mode=1; activation_evaluation=0; activation=115; distance=30; step=30; }
         return;
      default: return;
   }
}

//+------------------------------------------------------------------+
//| [SPEED] cached symbol constants (resolved once in OnInit)         |
//+------------------------------------------------------------------+
double g_tick_size=0.0;
double g_vol_min=0.0,g_vol_max=0.0,g_vol_step=0.0;
long   g_filling_mode=0;
void CacheSymbolConstants()
{
   g_tick_size=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
   g_vol_min=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN);
   g_vol_max=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX);
   g_vol_step=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);
   g_filling_mode=SymbolInfoInteger(_Symbol,SYMBOL_FILLING_MODE);
}
double PendingNormalizePrice(const double price)
{
   if(g_tick_size<=0.0) return NormalizeDouble(price,_Digits);
   return NormalizeDouble(MathRound(price/g_tick_size)*g_tick_size,_Digits);
}
double PendingNormalizeVolume(double volume)
{
   if(volume<=0.0 || g_vol_min<=0.0 || g_vol_max<g_vol_min || g_vol_step<=0.0) return 0.0;
   volume=MathMax(g_vol_min,MathMin(g_vol_max,volume));
   return NormalizeDouble(MathMax(g_vol_min,MathMax(MathFloor(volume/g_vol_step+1e-9)*g_vol_step,0.0)),2);
}

bool PendingEntryCrossedBarLevel(const bool buy,const double level,const datetime from_time)
{
   PendingH1SeriesRefresh();
   const int bars=H1Bars();
   for(int shift=0;shift<bars;shift++)
   {
      const datetime t=H1Time(shift); if(t<=0 || t<from_time) break;
      if(buy?H1High(shift)>=level:H1Low(shift)<=level) return true;
   }
   return false;
}
bool PendingIsSwing(const bool buy,const int shift,const int left_bars,const int right_bars,const int tie_policy)
{
   const double candidate=buy?H1High(shift):H1Low(shift);
   if(candidate==0.0) return false;
   const bool older_strict=(tie_policy==0 || tie_policy==1);
   const bool newer_strict=(tie_policy==0 || tie_policy==2);
   for(int i=1;i<=left_bars;i++)
   {
      const double neighbor=buy?H1High(shift+i):H1Low(shift+i);
      if(neighbor==0.0 || (buy?(older_strict?neighbor>=candidate:neighbor>candidate):(older_strict?neighbor<=candidate:neighbor<candidate))) return false;
   }
   for(int i=1;i<=right_bars;i++)
   {
      const double neighbor=buy?H1High(shift-i):H1Low(shift-i);
      if(neighbor==0.0 || (buy?(newer_strict?neighbor>=candidate:neighbor>candidate):(newer_strict?neighbor<=candidate:neighbor<candidate))) return false;
   }
   return true;
}
void PendingSourceCacheRemoveAt(const int lane,const bool buy,const int source_index)
{
   const int side=buy?0:1; const int count=g_pending_source_cache_count[lane][side];
   if(source_index<0 || source_index>=count) return;
   for(int i=source_index;i<count-1;i++){ g_pending_source_cache_time[lane][side][i]=g_pending_source_cache_time[lane][side][i+1]; g_pending_source_cache_pivot[lane][side][i]=g_pending_source_cache_pivot[lane][side][i+1]; g_pending_source_cache_confirmation_key[lane][side][i]=g_pending_source_cache_confirmation_key[lane][side][i+1]; }
   const int last=count-1; g_pending_source_cache_time[lane][side][last]=0; g_pending_source_cache_pivot[lane][side][last]=0.0; g_pending_source_cache_confirmation_key[lane][side][last]=0; g_pending_source_cache_count[lane][side]=last;
}
void PendingSourceCacheRemove(const int lane,const bool buy,const datetime signal_time)
{
   if(signal_time<=0) return; const int side=buy?0:1;
   for(int i=0;i<g_pending_source_cache_count[lane][side];i++) if(g_pending_source_cache_time[lane][side][i]==signal_time){ PendingSourceCacheRemoveAt(lane,buy,i); return; }
}
datetime PendingSwingEligibilityTime(const int lane,const bool buy,const datetime pivot_time,const int right_bars);
long PendingStructuralConfirmationKey(const int lane,const bool buy,const datetime signal_time)
{
   if(signal_time<=0) return 0;
   int left_bars,right_bars,tie_policy,search_bars,delay_seconds; double offset_points;
   PendingSwingRule(lane,buy,left_bars,right_bars,tie_policy,search_bars,delay_seconds,offset_points);
   const datetime confirmation_time=PendingSwingEligibilityTime(lane,buy,signal_time,right_bars);
   return confirmation_time<=0?0:(long)confirmation_time;
}
long PendingPostActivationEligibleScheduleSequence(const int lane)
{
   long eligible=g_pending_accepted_schedule_sequence[lane]+1;
   if(G_PENDING_SCHEDULE_EVERY_TICK){ MqlTick tick; if(SymbolInfoTick(_Symbol,tick) && tick.time_msc>0 && (ulong)tick.time_msc>g_pending_accepted_schedule_tick_msc[lane]) eligible++; return eligible; }
   const datetime current_bar=SeriesTime(PendingLaneEvaluationTimeframe(lane),0);
   if(current_bar>g_pending_accepted_schedule_bar[lane]) eligible++;
   return eligible;
}
void PendingAcceptLaneSchedule(const int lane)
{
   MqlTick tick;
   const bool have_tick=SymbolInfoTick(_Symbol,tick) && tick.time_msc>0;
   g_pending_accepted_schedule_sequence[lane]++;
   g_pending_accepted_schedule_bar[lane]=SeriesTime(PendingLaneEvaluationTimeframe(lane),0);
   g_pending_accepted_schedule_tick_msc[lane]=have_tick?(ulong)tick.time_msc:0;
}
bool PendingSignalIneligible(const int lane,const bool buy,const datetime signal_time)
{
   if(signal_time<=0) return false;
   // [SPEED] was: linear scan of up to 512 entries per call
   return PSetHas(PSET_INELIGIBLE,lane,buy?0:1,signal_time);
}
void PendingMarkSignalIneligible(const int lane,const bool buy,const datetime signal_time)
{
   if(signal_time<=0) return;
   PendingLegacyClearConfirmationContinuityForSignal(lane,buy,signal_time);
   PendingSourceCacheRemove(lane,buy,signal_time);
   PendingEverArmedArchiveRemove(lane,buy,signal_time);
   if(PendingSignalIneligible(lane,buy,signal_time)) return;
   int mode,capacity; PendingSignalInventoryConfig(lane,mode,capacity);
   const int side=buy?0:1; const int slot=g_pending_ineligible_next[lane][side]%capacity;
   // mirror ring eviction into the fast set so semantics stay identical
   const datetime evicted=g_pending_ineligible_signal[lane][side][slot];
   if(evicted>0) PSetRemove(PSET_INELIGIBLE,lane,side,evicted);
   g_pending_ineligible_signal[lane][side][slot]=signal_time;
   PSetAdd(PSET_INELIGIBLE,lane,side,signal_time);
   g_pending_ineligible_next[lane][side]=(slot+1)%capacity;
   if(g_pending_ineligible_count[lane][side]<capacity) g_pending_ineligible_count[lane][side]++;
}
datetime PendingH1ConfirmationTime(const datetime pivot_time,const int right_bars)
{
   if(pivot_time<=0 || right_bars<0) return 0;
   const int pivot_shift=H1ShiftOfTime(pivot_time);     // [SPEED] replaces iBarShift()
   const int confirmation_shift=pivot_shift-right_bars-1;
   if(pivot_shift<0 || confirmation_shift<0) return 0;
   return H1Time(confirmation_shift);
}
datetime PendingSwingEligibilityTime(const int lane,const bool buy,const datetime pivot_time,const int right_bars)
{
   if(PendingSwingConfirmationBoundary(lane,buy)==0) return PendingH1ConfirmationTime(pivot_time,right_bars);
   if(pivot_time<=0 || right_bars<0) return 0;
   const int source_seconds=PeriodSeconds(PERIOD_H1);
   const int evaluation_seconds=PeriodSeconds(PendingLaneEvaluationTimeframe(lane));
   if(source_seconds<=0 || evaluation_seconds<=0 || evaluation_seconds>source_seconds) return 0;
   return pivot_time+((right_bars+1)*source_seconds-evaluation_seconds);
}
bool PendingEntryCrossedInTickHistory(const bool buy,const double level,const datetime confirmation_time,const bool pivot_bid_boundary)
{
   if(g_fast_mode) return PendingEntryCrossedBarLevel(buy,level,confirmation_time);
   MqlTick causal_tick;
   if(level<=0.0 || confirmation_time<=0 || !SymbolInfoTick(_Symbol,causal_tick) || causal_tick.time_msc<=0) return true;
   const ulong through_msc=(ulong)causal_tick.time_msc;
   const ulong chunk_width_msc=(ulong)3600000;
   ulong cursor_msc=(ulong)confirmation_time*(ulong)1000;
   if(through_msc<cursor_msc) return true;
   while(cursor_msc<=through_msc)
   {
      const ulong remaining_msc=through_msc-cursor_msc;
      const ulong chunk_end_msc=cursor_msc+(remaining_msc<chunk_width_msc?remaining_msc:chunk_width_msc-(ulong)1);
      MqlTick history_ticks[]; ResetLastError();
      const int copied=CopyTicksRange(_Symbol,history_ticks,COPY_TICKS_ALL,cursor_msc,chunk_end_msc);
      const int copy_error=GetLastError();
      if(copied<0 || copy_error!=0) return true;
      for(int tick_index=0;tick_index<copied;tick_index++)
      {
         const double quote=pivot_bid_boundary?history_ticks[tick_index].bid:(buy?history_ticks[tick_index].ask:history_ticks[tick_index].bid);
         if(quote>0.0 && (buy?quote>=level:quote<=level)) return true;
      }
      if(chunk_end_msc>=through_msc) break;
      cursor_msc=chunk_end_msc+(ulong)1;
   }
   return false;
}
bool PendingContinuationPivotBidCrossedSinceActivation(const bool buy,const double pivot,const ulong activation_time_msc)
{
   if(g_fast_mode) return PendingEntryCrossedBarLevel(buy,pivot,(datetime)(activation_time_msc/1000));
   MqlTick causal_tick;
   if(pivot<=0.0 || activation_time_msc==0) return true;
   if(!SymbolInfoTick(_Symbol,causal_tick)) return true;
   if(causal_tick.time_msc<=0) return true;
   const ulong through_msc=(ulong)causal_tick.time_msc;
   if(through_msc<activation_time_msc) return true;
   const ulong chunk_width_msc=(ulong)3600000; ulong cursor_msc=activation_time_msc;
   while(cursor_msc<=through_msc)
   {
      const ulong remaining_msc=through_msc-cursor_msc;
      const ulong chunk_end_msc=cursor_msc+(remaining_msc<chunk_width_msc?remaining_msc:chunk_width_msc-(ulong)1);
      MqlTick history_ticks[]; ResetLastError();
      const int copied=CopyTicksRange(_Symbol,history_ticks,COPY_TICKS_ALL,cursor_msc,chunk_end_msc);
      if(g_log) PrintFormat("PENDING_CONTINUATION_TICK_SCAN side=%d pivot=%.10f copied=%d",buy?0:1,pivot,copied);
      for(int tick_index=0;tick_index<copied;tick_index++)
      {
         const double bid=history_ticks[tick_index].bid;
         if(bid>0.0 && (buy?bid>=pivot:bid<=pivot)) return true;
      }
      if(chunk_end_msc>=through_msc) break;
      cursor_msc=chunk_end_msc+(ulong)1;
   }
   return false;
}
bool PendingSourceBreachedBeforeAdmission(const int lane,const bool buy,const datetime pivot_time,const double pivot)
{
   if(PendingCachedSourceBreachPolicy(lane,buy)!=1 || PendingCachedSourceBreachLookback(lane,buy)!=1) return false;
   if(PendingCachedSourceBreachScope(lane,buy)==0 && PendingSignalConsumed(lane,buy,pivot_time)) return false;
   int left_bars,right_bars,tie_policy,search_bars,delay_seconds; double offset_points;
   PendingSwingRule(lane,buy,left_bars,right_bars,tie_policy,search_bars,delay_seconds,offset_points);
   const datetime confirmation_time=PendingSwingEligibilityTime(lane,buy,pivot_time,right_bars);
   const bool pivot_bid_boundary=PendingCachedSourceBreachBoundary(lane,buy)==1;
   const double level=pivot_bid_boundary?pivot:PendingNormalizePrice(pivot+offset_points*_Point);
   return PendingEntryCrossedInTickHistory(buy,level,confirmation_time,pivot_bid_boundary);
}
void PendingSourceCacheCompactConsumed(const int lane,const bool buy)
{
   int selection_mode,fallback_depth; bool reuse_after_activation;
   PendingSignalSourceSelectionConfig(lane,selection_mode,fallback_depth,reuse_after_activation);
   if(selection_mode<0 || reuse_after_activation) return;
   const int side=buy?0:1;
   for(int i=g_pending_source_cache_count[lane][side]-1;i>=0;i--)
      if(PendingSignalConsumed(lane,buy,g_pending_source_cache_time[lane][side][i])) PendingSourceCacheRemoveAt(lane,buy,i);
}
void PendingSourceCachePushNewest(const int lane,const bool buy,const int capacity,const datetime signal_time,const double pivot)
{
   if(capacity<=0 || signal_time<=0 || pivot<=0.0) return;
   PendingSourceCacheCompactConsumed(lane,buy);
   if(PendingSignalIneligible(lane,buy,signal_time)) return;
   if(PendingSourceBreachedBeforeAdmission(lane,buy,signal_time,pivot)){ PendingMarkSignalIneligible(lane,buy,signal_time); return; }
   const int side=buy?0:1; int count=g_pending_source_cache_count[lane][side];
   for(int i=0;i<count;i++) if(g_pending_source_cache_time[lane][side][i]==signal_time){ g_pending_source_cache_pivot[lane][side][i]=pivot; if(g_pending_source_cache_confirmation_key[lane][side][i]<=0) g_pending_source_cache_confirmation_key[lane][side][i]=PendingStructuralConfirmationKey(lane,buy,signal_time); return; }
   const int upper=MathMin(count,capacity-1);
   for(int i=upper-1;i>=0;i--){ g_pending_source_cache_time[lane][side][i+1]=g_pending_source_cache_time[lane][side][i]; g_pending_source_cache_pivot[lane][side][i+1]=g_pending_source_cache_pivot[lane][side][i]; g_pending_source_cache_confirmation_key[lane][side][i+1]=g_pending_source_cache_confirmation_key[lane][side][i]; }
   g_pending_source_cache_time[lane][side][0]=signal_time; g_pending_source_cache_pivot[lane][side][0]=pivot; g_pending_source_cache_confirmation_key[lane][side][0]=PendingStructuralConfirmationKey(lane,buy,signal_time);
   if(count<capacity) g_pending_source_cache_count[lane][side]=count+1;
}
int PendingOrderCount(const int lane,const bool buy,ulong &first_ticket,double &first_price,datetime &first_signal);
bool PendingOrderForSignalExists(const int lane,const bool buy,const datetime signal_time,const double entry);

void PendingRefreshSignalSourceCache(const int lane,const bool buy)
{
   int selection_mode,fallback_depth; bool reuse_after_activation;
   PendingSignalSourceSelectionConfig(lane,selection_mode,fallback_depth,reuse_after_activation);
   if(selection_mode<0) return;
   const int side=buy?0:1;

   // [SPEED] fast exit: in runtime discovery mode 1 nothing can change inside one H1 bar
   const datetime newest_confirmed_bar_quick=g_pending_source_cache_scan_watermark[lane][side];
   int initial_historical_count,maximum_retained_sources;
   PendingSignalSourceCacheConfig(lane,buy,initial_historical_count,maximum_retained_sources);
   int left_bars,right_bars,tie_policy,search_bars,delay_seconds; double offset_points;
   PendingSwingRule(lane,buy,left_bars,right_bars,tie_policy,search_bars,delay_seconds,offset_points);
   const int available=H1Bars();
   const int first_shift=right_bars+(PendingSwingConfirmationBoundary(lane,buy)==1?0:1);
   const int last_shift=MathMin(search_bars,available-left_bars-1);
   const datetime newest_confirmed_bar=H1Time(first_shift);
   if(newest_confirmed_bar_quick!=0 && PendingRuntimeSourceDiscoveryMode(lane)==1 && newest_confirmed_bar<=newest_confirmed_bar_quick) return;

   if(g_pending_source_cache_scan_watermark[lane][side]==0)
   {
      int structural_source_count=0; int retained_source_count=0;
      for(int shift=first_shift;shift<=last_shift && structural_source_count<initial_historical_count;shift++)
      {
         if(!PendingIsSwing(buy,shift,left_bars,right_bars,tie_policy)) continue;
         structural_source_count++;
         const datetime candidate_time=H1Time(shift);
         if(PendingSignalIneligible(lane,buy,candidate_time) || (PendingSignalConsumed(lane,buy,candidate_time) && !reuse_after_activation)) continue;
         const double candidate_pivot=buy?H1High(shift):H1Low(shift);
         if(PendingSourceBreachedBeforeAdmission(lane,buy,candidate_time,candidate_pivot)){ PendingMarkSignalIneligible(lane,buy,candidate_time); continue; }
         g_pending_source_cache_time[lane][side][retained_source_count]=candidate_time;
         g_pending_source_cache_pivot[lane][side][retained_source_count]=candidate_pivot;
         g_pending_source_cache_confirmation_key[lane][side][retained_source_count]=PendingStructuralConfirmationKey(lane,buy,candidate_time);
         retained_source_count++;
      }
      g_pending_source_cache_count[lane][side]=retained_source_count;
      g_pending_source_cache_scan_watermark[lane][side]=newest_confirmed_bar;
      return;
   }
   if(PendingRuntimeSourceDiscoveryMode(lane)==1)
   {
      if(newest_confirmed_bar<=g_pending_source_cache_scan_watermark[lane][side]) return;
      g_pending_source_cache_scan_watermark[lane][side]=newest_confirmed_bar;
      if(!PendingCurrentConfirmationAdmissionIndependent(lane))
      {
         g_pending_runtime_current_confirmation[lane][side]=0;
         ulong live_ticket; double live_price; datetime live_signal;
         if(PendingOrderCount(lane,buy,live_ticket,live_price,live_signal)>0) return;
      }
      if(first_shift<=last_shift && PendingIsSwing(buy,first_shift,left_bars,right_bars,tie_policy))
      {
         PendingSourceCachePushNewest(lane,buy,maximum_retained_sources,newest_confirmed_bar,buy?H1High(first_shift):H1Low(first_shift));
         if(!PendingSignalIneligible(lane,buy,newest_confirmed_bar)) g_pending_runtime_current_confirmation[lane][side]=newest_confirmed_bar;
      }
      return;
   }
   datetime new_time[512]; double new_pivot[512]; int new_count=0;
   for(int shift=first_shift;shift<=last_shift && new_count<512;shift++)
   {
      const datetime candidate_time=H1Time(shift);
      if(candidate_time<=g_pending_source_cache_scan_watermark[lane][side]) break;
      if(!PendingIsSwing(buy,shift,left_bars,right_bars,tie_policy)) continue;
      new_time[new_count]=candidate_time;
      new_pivot[new_count]=buy?H1High(shift):H1Low(shift);
      new_count++;
   }
   for(int i=new_count-1;i>=0;i--) PendingSourceCachePushNewest(lane,buy,maximum_retained_sources,new_time[i],new_pivot[i]);
   if(PendingUsesLegacyConfirmationContinuity(lane) && new_count>0)
   {
      PendingLegacyClearFreshRuntimeConfirmation(lane,buy);
      for(int i=0;i<new_count;i++) if(!PendingSignalIneligible(lane,buy,new_time[i]) && !PendingSignalConsumed(lane,buy,new_time[i])){ PendingLegacyRememberFreshRuntimeConfirmation(lane,buy,new_time[i],new_pivot[i]); break; }
   }
   if(newest_confirmed_bar>0) g_pending_source_cache_scan_watermark[lane][side]=newest_confirmed_bar;
}
void PendingDiscardUnplacedCurrentConfirmation(const int lane,const bool buy,const datetime signal_time)
{
   const int side=buy?0:1;
   if(PendingRuntimeSourceDiscoveryMode(lane)==1 && signal_time>0 && g_pending_runtime_current_confirmation[lane][side]==signal_time){ PendingSourceCacheRemove(lane,buy,signal_time); g_pending_runtime_current_confirmation[lane][side]=0; }
}
void PendingAcceptCurrentConfirmation(const int lane,const bool buy,const datetime signal_time)
{
   const int side=buy?0:1; if(g_pending_runtime_current_confirmation[lane][side]==signal_time) g_pending_runtime_current_confirmation[lane][side]=0;
}
bool PendingIsAdmissionIndependentCurrentConfirmation(const int lane,const bool buy,const datetime signal_time)
{
   const int side=buy?0:1;
   return PendingCurrentConfirmationAdmissionIndependent(lane) && PendingRuntimeSourceDiscoveryMode(lane)==1 && signal_time>0 && g_pending_runtime_current_confirmation[lane][side]==signal_time;
}
int PendingCurrentConfirmationReadyDisposition(const int lane,const bool buy,const int block_reason){ return block_reason!=0?1:0; }
void PendingApplyCurrentConfirmationReadyDisposition(const int lane,const bool buy,const datetime signal_time,const int block_reason)
{
   if(!PendingIsAdmissionIndependentCurrentConfirmation(lane,buy,signal_time)) return;
   if(PendingCurrentConfirmationReadyDisposition(lane,buy,block_reason)==1) PendingDiscardUnplacedCurrentConfirmation(lane,buy,signal_time);
}
bool PendingSourceCrossedNow(const int lane,const bool buy,const double pivot,const double offset_points,const MqlTick &tick)
{
   const bool pivot_bid_boundary=PendingCachedSourceBreachBoundary(lane,buy)==1;
   const double level=pivot_bid_boundary?pivot:PendingNormalizePrice(pivot+offset_points*_Point);
   const double quote=pivot_bid_boundary?tick.bid:(buy?tick.ask:tick.bid);
   return quote>0.0 && (buy?quote>=level:quote<=level);
}
void PendingPruneBreachedCachedSources(const int lane,const bool buy,const double offset_points,const MqlTick &tick)
{
   if(PendingCachedSourceBreachPolicy(lane,buy)!=1) return;
   const int side=buy?0:1;
   if(g_pending_source_cache_count[lane][side]==0 && g_pending_armed_archive_count[lane][side]==0 &&
      g_pending_continuity_source_time[lane][side]<=0) return;                 // [SPEED] early-out
   const bool expanded_scope=PendingCachedSourceBreachScope(lane,buy)==1;
   for(int i=g_pending_source_cache_count[lane][side]-1;i>=0;i--)
   {
      const datetime pivot_time=g_pending_source_cache_time[lane][side][i];
      const double pivot=g_pending_source_cache_pivot[lane][side][i];
      if(!PendingSourceCrossedNow(lane,buy,pivot,offset_points,tick)) continue;
      if(!expanded_scope && PendingSignalConsumed(lane,buy,pivot_time)) continue;
      const double entry=PendingNormalizePrice(pivot+offset_points*_Point);
      if(!expanded_scope && PendingOrderForSignalExists(lane,buy,pivot_time,entry)) continue;
      PendingMarkSignalIneligible(lane,buy,pivot_time);
   }
   if(!expanded_scope) return;
   for(int i=g_pending_armed_archive_count[lane][side]-1;i>=0;i--)
   {
      const datetime pivot_time=g_pending_armed_archive_time[lane][side][i];
      const double pivot=g_pending_armed_archive_pivot[lane][side][i];
      if(PendingSourceCrossedNow(lane,buy,pivot,offset_points,tick)) PendingMarkSignalIneligible(lane,buy,pivot_time);
   }
   if(PendingUsesLegacyConfirmationContinuity(lane))
   {
      const datetime continuity_time=g_pending_continuity_source_time[lane][side];
      const double continuity_pivot=g_pending_continuity_source_pivot[lane][side];
      if(continuity_time>0 && continuity_pivot>0.0 && PendingSourceCrossedNow(lane,buy,continuity_pivot,offset_points,tick)) PendingMarkSignalIneligible(lane,buy,continuity_time);
   }
}
void PendingPruneLaneBreachedSources(const int lane,const MqlTick &tick)
{
   if(PendingUsesConfirmedSeedBreakoutPolicy(lane)) return;
   int left_bars,right_bars,tie_policy,search_bars,delay_seconds; double offset_points;
   if(PendingSideEnabled(lane,true))
   {
      PendingSwingRule(lane,true,left_bars,right_bars,tie_policy,search_bars,delay_seconds,offset_points);
      PendingPruneBreachedCachedSources(lane,true,offset_points,tick);
   }
   if(PendingSideEnabled(lane,false))
   {
      PendingSwingRule(lane,false,left_bars,right_bars,tie_policy,search_bars,delay_seconds,offset_points);
      PendingPruneBreachedCachedSources(lane,false,offset_points,tick);
   }
}
bool PendingEverArmedArchiveContains(const int lane,const bool buy,const datetime signal_time)
{
   if(signal_time<=0) return false; const int side=buy?0:1;
   for(int i=0;i<g_pending_armed_archive_count[lane][side];i++) if(g_pending_armed_archive_time[lane][side][i]==signal_time) return true;
   return false;
}
bool PendingCombinedSourceAt(const int lane,const bool buy,const int working_count,const int pool_index,datetime &pivot_time,double &pivot)
{
   const int side=buy?0:1;
   if(pool_index<working_count){ pivot_time=g_pending_source_cache_time[lane][side][pool_index]; pivot=g_pending_source_cache_pivot[lane][side][pool_index]; return pivot_time>0 && pivot>0.0; }
   int archive_pool_index=working_count;
   for(int archive_index=0;archive_index<g_pending_armed_archive_count[lane][side];archive_index++)
   {
      const datetime archive_time=g_pending_armed_archive_time[lane][side][archive_index]; bool duplicate=false;
      for(int w=0;w<working_count;w++) if(g_pending_source_cache_time[lane][side][w]==archive_time){ duplicate=true; break; }
      if(duplicate) continue;
      if(pool_index==archive_pool_index){ pivot_time=archive_time; pivot=g_pending_armed_archive_pivot[lane][side][archive_index]; return pivot_time>0 && pivot>0.0; }
      archive_pool_index++;
   }
   return false;
}
bool PendingEntryBrokerValid(const bool buy,const double entry,const MqlTick &tick);

bool PendingCachedSourceAdmissionReady(const int lane,const bool buy,const datetime pivot_time,const double pivot,const int selection_mode,const bool reuse_after_activation,const bool require_consumed,const int right_bars,const int delay_seconds,const double offset_points,const bool have_tick,const MqlTick &tick,double &candidate_level,bool &candidate_covered)
{
   const bool consumed=PendingSignalConsumed(lane,buy,pivot_time);
   if(consumed!=require_consumed || (consumed && !reuse_after_activation)) return false;
   const datetime confirmation_time=PendingSwingEligibilityTime(lane,buy,pivot_time,right_bars);
   if(confirmation_time<=0 || TimeCurrent()<(confirmation_time+delay_seconds)) return false;
   candidate_level=PendingNormalizePrice(pivot+offset_points*_Point);
   if(!have_tick) return false;
   if(!PendingEntryBrokerValid(buy,candidate_level,tick) && !PendingIsAdmissionIndependentCurrentConfirmation(lane,buy,pivot_time)) return false;
   if(PendingOrderForSignalExists(lane,buy,pivot_time,candidate_level))
   {
      candidate_covered=true; ulong live_ticket; double live_price; datetime live_signal;
      const int live_count=PendingOrderCount(lane,buy,live_ticket,live_price,live_signal);
      if(selection_mode==-1 && live_count<PendingLaneCapacity(lane)) return false;
   }
   return true;
}
bool PendingFindCachedSwing(const int lane,const bool buy,double &level,datetime &signal_time,bool &covered_by_live_order)
{
   int selection_mode,fallback_depth; bool reuse_after_activation;
   PendingSignalSourceSelectionConfig(lane,selection_mode,fallback_depth,reuse_after_activation);
   PendingRefreshSignalSourceCache(lane,buy);
   int left_bars,right_bars,tie_policy,search_bars,delay_seconds; double offset_points;
   PendingSwingRule(lane,buy,left_bars,right_bars,tie_policy,search_bars,delay_seconds,offset_points);
   MqlTick tick; const bool have_tick=SymbolInfoTick(_Symbol,tick);
   if(have_tick) PendingPruneBreachedCachedSources(lane,buy,offset_points,tick);
   const int side=buy?0:1;
   const int working_count=MathMin(g_pending_source_cache_count[lane][side],fallback_depth+1);
   const int count=PendingEverArmedArchiveCapacity(lane)>0?PendingCombinedSourceCount(lane,buy,working_count):working_count;
   const int priority=PendingSignalSelectionPriority(lane);
   const datetime now_time=TimeCurrent();
   if(PendingUsesLegacyConfirmationContinuity(lane) && priority==-7 && PendingEverArmedArchiveCapacity(lane)<=0)
   {
      const datetime fresh_time=g_pending_fresh_runtime_confirmation_time[lane][side];
      const double fresh_pivot=g_pending_fresh_runtime_confirmation_pivot[lane][side];
      if(fresh_time>0)
      {
         if(fresh_pivot<=0.0 || PendingSignalIneligible(lane,buy,fresh_time) || PendingSignalConsumed(lane,buy,fresh_time)) PendingLegacyClearFreshRuntimeConfirmation(lane,buy);
         else
         {
            const datetime confirmation_time=PendingSwingEligibilityTime(lane,buy,fresh_time,right_bars);
            if(confirmation_time>0 && now_time>=confirmation_time+delay_seconds)
            {
               const double candidate_level=PendingNormalizePrice(fresh_pivot+offset_points*_Point);
               const bool candidate_covered=PendingOrderForSignalExists(lane,buy,fresh_time,candidate_level);
               level=candidate_level; signal_time=fresh_time; covered_by_live_order=candidate_covered; return true;
            }
         }
      }
      const datetime continuity_time=g_pending_continuity_source_time[lane][side];
      const double continuity_pivot=g_pending_continuity_source_pivot[lane][side];
      if(continuity_time>0 && continuity_pivot>0.0)
      {
         if(PendingSignalIneligible(lane,buy,continuity_time)) PendingLegacyClearConfirmationContinuityForSignal(lane,buy,continuity_time);
         else
         {
            const datetime confirmation_time=PendingSwingEligibilityTime(lane,buy,continuity_time,right_bars);
            const double candidate_level=PendingNormalizePrice(continuity_pivot+offset_points*_Point);
            if(confirmation_time>0 && now_time>=confirmation_time+delay_seconds && have_tick && PendingEntryBrokerValid(buy,candidate_level,tick))
            {
               const bool candidate_covered=PendingOrderForSignalExists(lane,buy,continuity_time,candidate_level);
               level=candidate_level; signal_time=continuity_time; covered_by_live_order=candidate_covered; return true;
            }
         }
      }
   }
   const int passes=(reuse_after_activation && priority>=-1 && priority<=3)?2:1;
   for(int pass=0;pass<passes;pass++)
   {
      const bool choose_closest=(priority==2 || (priority==3 && pass==1) || priority==4);
      bool closest_found=false; double closest_level=0.0; datetime closest_signal_time=0; bool closest_covered=false; double closest_distance=0.0;
      for(int source_index=0;source_index<count;source_index++)
      {
         datetime pivot_time; double pivot;
         if(PendingEverArmedArchiveCapacity(lane)>0){ if(!PendingCombinedSourceAt(lane,buy,working_count,source_index,pivot_time,pivot)) continue; }
         else { pivot_time=g_pending_source_cache_time[lane][side][source_index]; pivot=g_pending_source_cache_pivot[lane][side][source_index]; if(pivot_time<=0 || pivot<=0.0) continue; }
         if(PendingSignalIneligible(lane,buy,pivot_time)){ if(selection_mode==-1) continue; level=0.0; signal_time=0; return false; }
         const bool consumed=PendingSignalConsumed(lane,buy,pivot_time);
         if(consumed && !reuse_after_activation){ if(selection_mode==-1) continue; level=0.0; signal_time=0; return false; }
         if(reuse_after_activation && priority>=-1 && priority<=3 && ((pass==0 && consumed) || (pass==1 && !consumed))) continue;
         const datetime confirmation_time=PendingSwingEligibilityTime(lane,buy,pivot_time,right_bars);
         if(confirmation_time<=0 || now_time<confirmation_time+delay_seconds){ if(selection_mode==-1) continue; level=0.0; signal_time=0; return false; }
         const double candidate_level=PendingNormalizePrice(pivot+offset_points*_Point);
         if(!have_tick || !PendingEntryBrokerValid(buy,candidate_level,tick))
         {
            if(PendingIsAdmissionIndependentCurrentConfirmation(lane,buy,pivot_time)){ level=candidate_level; signal_time=pivot_time; return true; }
            if(selection_mode==-1) continue;
            level=candidate_level; signal_time=pivot_time;
            return false;
         }
         bool candidate_covered=false;
         if(PendingOrderForSignalExists(lane,buy,pivot_time,candidate_level))
         {
            candidate_covered=true;
            ulong live_ticket; double live_price; datetime live_signal;
            const int live_count=PendingOrderCount(lane,buy,live_ticket,live_price,live_signal);
            if(selection_mode==-1 && live_count<PendingLaneCapacity(lane)) continue;
         }
         if(choose_closest)
         {
            const double candidate_distance=buy?(candidate_level-tick.ask):(tick.bid-candidate_level);
            if(!closest_found || candidate_distance<closest_distance-0.5*_Point){ closest_found=true; closest_distance=candidate_distance; closest_level=candidate_level; closest_signal_time=pivot_time; closest_covered=candidate_covered; }
            continue;
         }
         level=candidate_level; signal_time=pivot_time; covered_by_live_order=candidate_covered;
         return level>0.0 && signal_time>0;
      }
      if(choose_closest && closest_found){ level=closest_level; signal_time=closest_signal_time; covered_by_live_order=closest_covered; return true; }
   }
   level=0.0; signal_time=0; return false;
}
bool PendingFindSwing(const int lane,const bool buy,double &level,datetime &signal_time,bool &covered_by_live_order)
{
   covered_by_live_order=false;
   int selection_mode,fallback_depth; bool reuse_after_activation;
   PendingSignalSourceSelectionConfig(lane,selection_mode,fallback_depth,reuse_after_activation);
   if(selection_mode>=0) return PendingFindCachedSwing(lane,buy,level,signal_time,covered_by_live_order);
   int left_bars,right_bars,tie_policy,search_bars,delay_seconds; double offset_points;
   PendingSwingRule(lane,buy,left_bars,right_bars,tie_policy,search_bars,delay_seconds,offset_points);
   int inventory_mode,inventory_capacity; PendingSignalInventoryConfig(lane,inventory_mode,inventory_capacity);
   const int available=H1Bars();
   const int first_shift=right_bars+(PendingSwingConfirmationBoundary(lane,buy)==1?0:1);
   const int last_shift=MathMin(search_bars,available-left_bars-1);
   MqlTick tick; const bool have_tick=SymbolInfoTick(_Symbol,tick);
   const datetime now_time=TimeCurrent();
   for(int shift=first_shift;shift<=last_shift;shift++)
   {
      if(!PendingIsSwing(buy,shift,left_bars,right_bars,tie_policy)) continue;
      const datetime pivot_time=H1Time(shift);
      if(PendingSignalConsumed(lane,buy,pivot_time)){ if(inventory_mode==2){ level=0.0; signal_time=0; return false; } continue; }
      if(PendingSignalIneligible(lane,buy,pivot_time)) continue;
      const double pivot=buy?H1High(shift):H1Low(shift);
      const datetime confirmation_time=PendingSwingEligibilityTime(lane,buy,pivot_time,right_bars);
      if(confirmation_time<=0 || now_time<confirmation_time+delay_seconds) continue;
      const double candidate_level=PendingNormalizePrice(pivot+offset_points*_Point);
      if(have_tick && !PendingEntryBrokerValid(buy,candidate_level,tick)) continue;
      const bool candidate_covered=PendingOrderForSignalExists(lane,buy,pivot_time,candidate_level);
      level=candidate_level; signal_time=pivot_time; covered_by_live_order=candidate_covered;
      return level>0.0 && signal_time>0;
   }
   level=0.0; signal_time=0; return false;
}

//+------------------------------------------------------------------+
//| order / signal mapping (now O(1))                                 |
//+------------------------------------------------------------------+
// [SPEED] rebuild the hash tables from their ring buffers, dropping tombstones
void TicketMapRebuild()
{
   ArrayInitialize(g_tm_val,-1);
   ArrayInitialize(g_tm_key,0);
   g_tm_tomb=0;
   for(int slot=0;slot<4096;slot++)
   {
      const ulong ticket=g_pending_order_signal_ticket[slot];
      if(ticket==0) continue;
      int i=TicketHash(ticket);
      for(int probe=0;probe<TICKET_MAP_SIZE;probe++)
      {
         if(g_tm_val[i]==-1){ g_tm_key[i]=ticket; g_tm_val[i]=slot; break; }
         if(g_tm_key[i]==ticket){ g_tm_val[i]=slot; break; }
         i=(i+1)&TICKET_MAP_MASK;
      }
   }
}
void ActMapRebuild()
{
   ArrayInitialize(g_am_key,0);
   ArrayInitialize(g_am_state,0);
   for(int slot=0;slot<4096;slot++)
   {
      const ulong ticket=g_pending_processed_activation_order[slot];
      if(ticket==0) continue;
      int i=TicketHash(ticket);
      for(int probe=0;probe<ACT_MAP_SIZE;probe++)
      {
         if(g_am_state[i]==0){ g_am_key[i]=ticket; g_am_state[i]=1; break; }
         if(g_am_state[i]==1 && g_am_key[i]==ticket) break;
         i=(i+1)&ACT_MAP_MASK;
      }
   }
}
datetime PendingMappedOrderSignal(const ulong ticket)
{
   if(ticket==0) return 0;
   const int slot=TicketMapGet(ticket);
   return (slot>=0)?g_pending_order_signal_time[slot]:0;
}
datetime PendingCommentSignalTime(const string comment)
{
   int at=StringFind(comment,"_B_");
   if(at<0) at=StringFind(comment,"_S_");
   if(at<0) return 0;
   return (datetime)StringToInteger(StringSubstr(comment,at+3));
}
void PendingOrderSignalClearSlot(const int slot)
{
   if(slot<0 || slot>=4096) return;
   const ulong old=g_pending_order_signal_ticket[slot];
   if(old==0) return;
   TicketMapErase(old);
   PSetRemove(PSET_CONSUMED,g_pending_order_signal_lane[slot],g_pending_order_signal_side[slot],g_pending_order_signal_time[slot]);
   g_pending_order_signal_ticket[slot]=0;
}
void PendingRememberOrderSignal(const ulong ticket,const int lane,const bool buy,const datetime signal_time)
{
   if(ticket==0) return;
   const int existing=TicketMapGet(ticket);
   if(existing>=0) PendingOrderSignalClearSlot(existing);
   const int slot=g_pending_order_signal_next%4096;
   PendingOrderSignalClearSlot(slot);                 // mirror ring eviction
   const int side=buy?0:1;
   g_pending_order_signal_ticket[slot]=ticket;
   g_pending_order_signal_time[slot]=signal_time;
   g_pending_order_signal_lane[slot]=lane;
   g_pending_order_signal_side[slot]=side;
   g_pending_order_signal_episode_id[slot]=g_pending_activation_episode_id[lane][side];
   TicketMapPut(ticket,slot);
   PSetAdd(PSET_CONSUMED,lane,side,signal_time);
   g_pending_order_signal_next=(slot+1)%4096;
}
void PendingForgetOrderSignal(const ulong ticket)
{
   const int slot=TicketMapGet(ticket);
   if(slot>=0) PendingOrderSignalClearSlot(slot);
}
bool PendingActivationOrderAlreadyProcessed(const ulong ticket){ return ActMapHas(ticket); }
void PendingRememberProcessedActivation(const ulong ticket)
{
   if(ticket==0) return;
   const int slot=g_pending_processed_activation_next%4096;
   const ulong evicted=g_pending_processed_activation_order[slot];
   if(evicted!=0) ActMapErase(evicted);
   g_pending_processed_activation_order[slot]=ticket;
   ActMapAdd(ticket);
   g_pending_processed_activation_next=(slot+1)%4096;
}
void PendingForgetActivationEpisodeLiveOrder(const int lane,const bool buy,const ulong ticket)
{
   const int side=buy?0:1;
   if(g_pending_activation_episode_live_ticket[lane][side]==ticket)
   {
      g_pending_activation_episode_live_ticket[lane][side]=0;
      g_pending_activation_episode_live_time[lane][side]=0;
      g_pending_activation_episode_live_entry[lane][side]=0.0;
   }
}
bool PendingLaneRequiresActivationTransitionGuard(const int lane){ return false; }
bool PendingMappedOrderTransitionPending(const int lane,const bool buy)
{
   if(!PendingLaneRequiresActivationTransitionGuard(lane)) return false;   // [SPEED] guard
   const int side=buy?0:1;
   OrdersSnapshotBuild();
   for(int map_index=0;map_index<4096;map_index++)
   {
      const ulong mapped_ticket=g_pending_order_signal_ticket[map_index];
      if(mapped_ticket==0 || g_pending_order_signal_lane[map_index]!=lane || g_pending_order_signal_side[map_index]!=side) continue;
      bool live=false;
      for(int i=0;i<g_ord_count;i++) if(g_ord_ticket[i]==mapped_ticket){ live=true; break; }
      if(!live) continue;
      if(HistoryOrderSelect(mapped_ticket))
      {
         const ENUM_ORDER_STATE state=(ENUM_ORDER_STATE)HistoryOrderGetInteger(mapped_ticket,ORDER_STATE);
         if(state==ORDER_STATE_CANCELED || state==ORDER_STATE_EXPIRED || state==ORDER_STATE_REJECTED || PendingActivationOrderAlreadyProcessed(mapped_ticket))
         { PendingForgetActivationEpisodeLiveOrder(lane,buy,mapped_ticket); PendingForgetOrderSignal(mapped_ticket); continue; }
      }
      return true;
   }
   return false;
}
// [SPEED] all order queries below read the per-tick snapshot
int PendingOrderCount(const int lane,const bool buy,ulong &first_ticket,double &first_price,datetime &first_signal)
{
   OrdersSnapshotBuild();
   const long magic=PendingLaneMagic(lane);
   int count=0; first_ticket=0; first_price=0.0; first_signal=0;
   for(int i=g_ord_count-1;i>=0;i--)
   {
      if(g_ord_magic[i]!=magic || g_ord_buy[i]!=buy) continue;
      count++;
      if(first_ticket==0){ first_ticket=g_ord_ticket[i]; first_price=g_ord_price[i]; first_signal=g_ord_sig[i]; }
   }
   return count;
}
bool PendingOrderForSignalExists(const int lane,const bool buy,const datetime signal_time,const double entry)
{
   OrdersSnapshotBuild();
   const long magic=PendingLaneMagic(lane);
   for(int i=g_ord_count-1;i>=0;i--)
   {
      if(g_ord_magic[i]!=magic || g_ord_buy[i]!=buy) continue;
      const datetime known=g_ord_sig[i];
      if(known==signal_time || (known<=0 && MathAbs(g_ord_price[i]-entry)<=0.5*_Point)) return true;
   }
   return false;
}
bool PendingEntryPassesLiveOrderFrontier(const int lane,const bool buy,const double entry)
{
   if(PendingLiveOrderFrontierPolicy(lane,buy)!=1) return true;
   OrdersSnapshotBuild();
   const long magic=PendingLaneMagic(lane);
   bool found=false; double closest_price=0.0;
   for(int i=g_ord_count-1;i>=0;i--)
   {
      if(g_ord_magic[i]!=magic || g_ord_buy[i]!=buy) continue;
      const double price=g_ord_price[i];
      if(!found || (buy?price<closest_price:price>closest_price)){ found=true; closest_price=price; }
   }
   if(!found) return true;
   return buy?entry<closest_price-0.5*_Point:entry>closest_price+0.5*_Point;
}
bool PendingBrokerTradeSessionOpen(const datetime now)
{
   if(TerminalInfoInteger(TERMINAL_CONNECTED)!=1) return false;
   const ENUM_SYMBOL_TRADE_MODE mode=(ENUM_SYMBOL_TRADE_MODE)SymbolInfoInteger(_Symbol,SYMBOL_TRADE_MODE);
   return mode==SYMBOL_TRADE_MODE_FULL || mode==SYMBOL_TRADE_MODE_LONGONLY || mode==SYMBOL_TRADE_MODE_SHORTONLY || mode==SYMBOL_TRADE_MODE_CLOSEONLY;
}
bool PendingLaneOrderSubmissionAllowed(const int lane,const datetime now)
{
   if(TerminalInfoInteger(TERMINAL_CONNECTED)!=1) return false;
   if(PendingLaneRequiresOpenBrokerTradeSession(lane) && !PendingBrokerTradeSessionOpen(now)) return false;
   return true;
}
bool PendingPlacementBlockedByPosition(const int lane,const bool buy)
{
   const long magic=PendingLaneMagic(lane);
   for(int i=PositionsTotal()-1;i>=0;i--)
   {
      const ulong ticket=PositionGetTicket(i);
      if(ticket==0) continue;
      if(PositionGetInteger(POSITION_MAGIC)!=magic) continue;
      const bool position_buy=PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY;
      if(position_buy==buy) return true;
   }
   return false;
}
datetime g_pending_post_exit_time[16][2];
bool PendingPostExitCooldownActive(const int lane,const bool buy,const datetime now)
{
   const int cooldown=PendingPostExitCooldownSeconds(lane,buy);
   if(cooldown<=0) return false;
   const int side=buy?0:1;
   return g_pending_post_exit_time[lane][side]>0 && (now-g_pending_post_exit_time[lane][side])<cooldown;
}
bool PendingPostExitCooldownRecordExit(const ulong deal,const long magic,const ENUM_DEAL_TYPE deal_type,const ENUM_DEAL_ENTRY deal_entry)
{
   if(deal==0 || !HistoryDealSelect(deal)) return false;
   if(deal_entry!=DEAL_ENTRY_OUT) return false;
   if(deal_type!=DEAL_TYPE_BUY && deal_type!=DEAL_TYPE_SELL) return false;
   for(int lane=0;lane<G_PENDING_LANE_COUNT;lane++)
   {
      if(!PendingLaneSelected(lane) || PendingLaneMagic(lane)!=magic) continue;
      g_pending_post_exit_time[lane][(deal_type==DEAL_TYPE_BUY)?0:1]=TimeCurrent();
      return true;
   }
   return false;
}
void PendingInitialProtection(const int lane,const bool buy,const double entry,double &sl,double &tp);
double PendingLaneVolume(const int lane,const bool buy,const double entry,const double sl);
void PendingOrderTime(const int lane,const datetime now,ENUM_ORDER_TYPE_TIME &type_time,datetime &expiration);

bool PendingPlaceLaneSideAt(const int lane,const bool buy,const datetime now,const double level,const datetime signal_time)
{
   if(!G_PENDING_EXECUTABLE_ADMITTED) return false;
   ulong live_ticket; double live_price; datetime live_signal;
   if(PendingOrderCount(lane,buy,live_ticket,live_price,live_signal)>=PendingLaneCapacity(lane)) return false;
   if(!PendingEntryPassesLiveOrderFrontier(lane,buy,level)) return false;
   MqlTick tick; if(!SymbolInfoTick(_Symbol,tick)) return false;
   if(!PendingEntryBrokerValid(buy,level,tick)) return false;
   double sl=0.0,tp=0.0; PendingInitialProtection(lane,buy,level,sl,tp);
   const double volume=PendingLaneVolume(lane,buy,level,sl);
   if(volume<=0.0) return false;
   ENUM_ORDER_TYPE_TIME type_time; datetime expiration; PendingOrderTime(lane,now,type_time,expiration);
   MqlTradeRequest request; MqlTradeResult result; ZeroMemory(request); ZeroMemory(result);
   request.action=TRADE_ACTION_PENDING;
   request.symbol=_Symbol;
   request.volume=volume;
   const bool stop_side=buy?(level>tick.ask):(level<tick.bid);
   request.type=buy?(stop_side?ORDER_TYPE_BUY_STOP:ORDER_TYPE_BUY_LIMIT):(stop_side?ORDER_TYPE_SELL_STOP:ORDER_TYPE_SELL_LIMIT);
   request.price=level;
   request.sl=sl;
   request.tp=tp;
   request.magic=PendingLaneMagic(lane);
   request.comment=PendingLaneOrderComment(lane,buy,signal_time);
   request.type_time=type_time;
   request.expiration=(type_time==ORDER_TIME_SPECIFIED)?expiration:0;
   request.type_filling=((g_filling_mode&SYMBOL_FILLING_FOK)!=0)?ORDER_FILLING_FOK:(((g_filling_mode&SYMBOL_FILLING_IOC)!=0)?ORDER_FILLING_IOC:ORDER_FILLING_RETURN);
   if(!OrderSend(request,result)) return false;
   if(result.retcode!=TRADE_RETCODE_DONE && result.retcode!=TRADE_RETCODE_PLACED) return false;
   PendingRememberOrderSignal(result.order,lane,buy,signal_time);
   OrdersSnapshotInvalidate();
   return true;
}
bool PendingPlaceLaneSide(const int lane,const bool buy,const datetime now)
{
   double level=0.0; datetime signal_time=0; bool covered_by_live_order=false;
   if(!PendingFindSwing(lane,buy,level,signal_time,covered_by_live_order)) return false;
   if(level<=0.0 || signal_time<=0 || covered_by_live_order) return false;
   return PendingPlaceLaneSideAt(lane,buy,now,level,signal_time);
}
void PendingCancelLaneOrder(const int lane,const bool buy,const ulong ticket,const PendingCancellationOrigin origin)
{
   if(!PendingLaneOrderSubmissionAllowed(lane,TimeCurrent()) && PendingLaneDefersStrategyCancellationWhileBrokerClosed(lane))
   {
      if(!PendingDeferredCancellationEdgeSeen(lane,buy,origin,ticket)) PendingRecordDeferredCancellationEdge(lane,buy,origin,ticket);
      PendingEmitCancellationDecision(origin,PENDING_OPERATION_DEFERRED_NO_ATTEMPT,ticket);
      return;
   }
   if(g_pending_trade.OrderDelete(ticket)) PendingEmitCancellationDecision(origin,PENDING_OPERATION_SUCCESS,ticket);
   else PendingEmitCancellationDecision(origin,PENDING_OPERATION_ATTEMPTED_FAILURE,ticket);
   PendingForgetOrderSignal(ticket);
   OrdersSnapshotInvalidate();
}
void PendingDeleteLaneSide(const int lane,const bool buy,const PendingCancellationOrigin origin)
{
   OrdersSnapshotBuild();
   const long magic=PendingLaneMagic(lane);
   ulong victims[ORD_SNAP_MAX]; int victim_count=0;
   for(int i=g_ord_count-1;i>=0;i--)
      if(g_ord_magic[i]==magic && g_ord_buy[i]==buy) victims[victim_count++]=g_ord_ticket[i];
   for(int i=0;i<victim_count;i++) PendingCancelLaneOrder(lane,buy,victims[i],origin);
}
void PendingExpireLaneSide(const int lane,const bool buy,const datetime now)
{
   const int expiry=PendingLaneExpirySeconds(lane);
   if(expiry<=0) return;                               // [SPEED] early-out (all lanes = 0)
   OrdersSnapshotBuild();
   const long magic=PendingLaneMagic(lane);
   ulong victims[ORD_SNAP_MAX]; int victim_count=0;
   for(int i=g_ord_count-1;i>=0;i--)
   {
      if(g_ord_magic[i]!=magic || g_ord_buy[i]!=buy) continue;
      if((now-g_ord_setup[i])<expiry) continue;
      victims[victim_count++]=g_ord_ticket[i];
   }
   for(int i=0;i<victim_count;i++)
   {
      const ulong ticket=victims[i];
      if(!PendingLaneOrderSubmissionAllowed(lane,now) && PendingLaneDefersStrategyCancellationWhileBrokerClosed(lane))
      {
         if(!PendingDeferredCancellationEdgeSeen(lane,buy,PENDING_CANCELLATION_ORIGIN_CLIENT_AGE_EXPIRY,ticket)) PendingRecordDeferredCancellationEdge(lane,buy,PENDING_CANCELLATION_ORIGIN_CLIENT_AGE_EXPIRY,ticket);
         continue;
      }
      if(g_pending_trade.OrderDelete(ticket)) PendingEmitCancellationDecision(PENDING_CANCELLATION_ORIGIN_CLIENT_AGE_EXPIRY,PENDING_OPERATION_SUCCESS,ticket);
      PendingForgetOrderSignal(ticket);
      OrdersSnapshotInvalidate();
   }
}
void PendingEvaluateLaneSide(const int lane,const bool buy,const datetime now);
void PendingEvaluateConfirmedSeedBreakoutLane(const int lane,const datetime now);

void PendingReconcileTimerLane(const int lane,const datetime now)
{
   if(PendingUsesConfirmedSeedBreakoutPolicy(lane)) PendingEvaluateConfirmedSeedBreakoutLane(lane,now);
   else { PendingEvaluateLaneSide(lane,true,now); PendingEvaluateLaneSide(lane,false,now); }
}
bool PendingLaneSessionOpen(const int lane,const datetime now,bool &cancel_outside)
{
   cancel_outside=false;
   MqlDateTime broker; TimeToStruct(now,broker);
   int start_second,end_second; bool session_cancel_outside;
   if(PendingLaneDailySession(lane,start_second,end_second,session_cancel_outside))
   {
      const int second_of_day=broker.hour*3600+broker.min*60+broker.sec;
      const bool inside=(start_second<end_second)?(second_of_day>=start_second && second_of_day<end_second):(second_of_day>=start_second || second_of_day<end_second);
      cancel_outside=session_cancel_outside && !inside;
      return inside;
   }
   const int weekday_mask=PendingLaneAllowedWeekdayMask(lane);
   return (weekday_mask & (1<<broker.day_of_week))!=0;
}
void PendingEnforceLaneSession(const int lane,const datetime now)
{
   bool cancel_outside;
   if(!PendingLaneSessionOpen(lane,now,cancel_outside))
   {
      PendingResetDeferredCancellationEdge(lane,true,PENDING_CANCELLATION_ORIGIN_DETERMINISTIC_SESSION_CLEANUP);
      PendingResetDeferredCancellationEdge(lane,false,PENDING_CANCELLATION_ORIGIN_DETERMINISTIC_SESSION_CLEANUP);
      return;
   }
   if(cancel_outside)
   {
      PendingDeleteLaneSide(lane,true,PENDING_CANCELLATION_ORIGIN_DETERMINISTIC_SESSION_CLEANUP);
      PendingDeleteLaneSide(lane,false,PENDING_CANCELLATION_ORIGIN_DETERMINISTIC_SESSION_CLEANUP);
   }
}
void PendingInitialProtection(const int lane,const bool buy,const double entry,double &sl,double &tp)
{
   double sl_points,tp_points; PendingLaneInitialProtection(lane,sl_points,tp_points);
   const double side=buy?1.0:-1.0;
   sl=PendingNormalizePrice(entry-side*sl_points*_Point);
   tp=PendingNormalizePrice(entry+side*tp_points*_Point);
}

//+------------------------------------------------------------------+
//| news filter (never active in tester)                              |
//+------------------------------------------------------------------+
datetime g_news_last_fetch=0;
bool g_news_window_active=false;
void NewsRefresh(const datetime now)
{
   if(!InpNewsFilter || g_in_tester){ g_news_window_active=false; return; }
   if(g_news_last_fetch!=0 && (now-g_news_last_fetch)<300) return;
   g_news_last_fetch=now;
   g_news_window_active=false;
   string url=InpWebRequestBackupSource;
   if(StringFind(url,"ff_calendar_thisweek.xml")<0) url+="/ff_calendar_thisweek.xml";
   char req[]; char res[]; string headers="User-Agent: MetaTrader 5\r\n";
   ResetLastError();
   const int code=WebRequest("GET",url,headers,5000,req,res,headers);
   if(code==-1 || ArraySize(res)==0) return;
   const string xml=CharArrayToString(res,0,WHOLE_ARRAY,CP_UTF8);
   int start=0;
   while(true)
   {
      const int ev=StringFind(xml,"<event ",start);
      if(ev<0) break;
      const int close=StringFind(xml,">",ev);
      if(close<0) break;
      const string tag=StringSubstr(xml,ev,close-ev);
      start=close+1;
      if(StringFind(tag,"impact=\"High\"")<0 || StringFind(tag,"currency=\"USD\"")<0) continue;
      const int dpos=StringFind(tag,"date=\"");
      if(dpos<0) continue;
      string ds=StringSubstr(tag,dpos+6);
      const int dend=StringFind(ds,"\"");
      if(dend<0) continue;
      ds=StringSubstr(ds,0,dend);
      StringReplace(ds,"T"," "); StringReplace(ds,"-",".");
      const datetime event_time=StringToTime(ds);
      if(event_time<=0) continue;
      const int diff=(int)(event_time-now);
      if(diff<=InpNewsMinutesBefore*60 && diff>=-InpNewsMinutesAfter*60){ g_news_window_active=true; return; }
   }
}
double NewsRiskMultiplier(const datetime now)
{
   if(!InpNewsFilter || g_in_tester) return 1.0;      // [SPEED] zero cost in tester
   NewsRefresh(now);
   if(!g_news_window_active) return 1.0;
   if(InpNewsRiskReduction==NEWS_REDUCTION_REDUCE_25) return 0.75;
   if(InpNewsRiskReduction==NEWS_REDUCTION_REDUCE_50) return 0.50;
   return 1.0;
}
double PendingLaneVolume(const int lane,const bool buy,const double entry,const double sl)
{
   const double news_mult=NewsRiskMultiplier(TimeCurrent());
   if(PendingLaneFixedMode(lane)) return PendingNormalizeVolume(PendingLaneFixedLots(lane)*news_mult);
   if(PendingLaneRiskPerBalanceMode(lane))
   {
      const double basis=AccountInfoDouble(G_PENDING_RISK_BASIS);
      double rpb=PendingLaneRiskPerBalanceAmount(lane);
      if(rpb<=0.0) rpb=1000.0;
      return PendingNormalizeVolume((basis/rpb)*PendingLaneFixedLots(lane)*news_mult);
   }
   if(!PendingLaneRiskMode(lane)) return 0.0;
   const double basis=AccountInfoDouble(G_PENDING_RISK_BASIS);
   const double risk_money=basis*PendingLaneRiskPercent(lane)/100.0;
   double loss_per_lot=0.0;
   if(risk_money<=0.0 || !OrderCalcProfit(buy?ORDER_TYPE_BUY:ORDER_TYPE_SELL,_Symbol,1.0,entry,sl,loss_per_lot)) return 0.0;
   loss_per_lot=MathAbs(loss_per_lot);
   return loss_per_lot>0.0?PendingNormalizeVolume(risk_money/loss_per_lot*news_mult):0.0;
}
void PendingOrderTime(const int lane,const datetime now,ENUM_ORDER_TYPE_TIME &type_time,datetime &expiration)
{
   const int expiry=PendingLaneExpirySeconds(lane);
   const int expiry_transport=PendingLaneExpiryTransport(lane);
   const bool server_expiry=(expiry>0 && (expiry_transport==1 || ((expiry_transport==0 && PendingLaneCancellationMode(lane)==0))));
   type_time=server_expiry?ORDER_TIME_SPECIFIED:ORDER_TIME_GTC;
   expiration=server_expiry?now+expiry:0;
}
bool PendingEntryBrokerValid(const bool buy,const double entry,const MqlTick &tick)
{
   const double minimum=((double)SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL))*_Point;
   const bool stop_ok=buy?entry>=tick.ask+minimum:entry<=tick.bid-minimum;
   const bool limit_ok=buy?entry<=tick.ask-minimum:entry>=tick.bid+minimum;
   return stop_ok||limit_ok;
}

//+------------------------------------------------------------------+
//| Confirmed Seed Breakout subsystem (Ghost B)                       |
//| [SPEED] THE main hotspot: the seed scan used to run up to 3x per  |
//| tick over ~2048 M15 bars x 10 neighbours. It only depends on      |
//| CLOSED bars (shift >= 1), so it is now computed once per M15 bar. |
//+------------------------------------------------------------------+
double g_pending_confirmed_working_price[16][2];
datetime g_pending_confirmed_working_time[16][2];
datetime g_pending_last_schedule_bar[16];

datetime g_seed_cache_bar[16][2];
bool     g_seed_cache_found[16][2];
double   g_seed_cache_value[16][2];
datetime g_seed_cache_time[16][2];

void PendingConfirmedSeedBreakoutConfig(const int lane,const bool buy,ENUM_TIMEFRAMES &primary_timeframe,ENUM_TIMEFRAMES &secondary_timeframe,int &seed_left,int &full_right,int &full_current,int &seed_tie,int &full_tie,int &secondary_left,int &secondary_right,int &secondary_boundary,int &primary_history_reserve,int &secondary_first_shift,int &secondary_history_reserve,int &secondary_minimum_count,int &secondary_minimum_age,double &primary_tolerance_points,int &secondary_reference_shift)
{
   primary_timeframe=PERIOD_M15; secondary_timeframe=PERIOD_M5;
   seed_left=10; full_right=3; full_current=1; seed_tie=1; full_tie=1;
   secondary_left=5; secondary_right=3; secondary_boundary=0;
   primary_history_reserve=50; secondary_first_shift=1; secondary_history_reserve=100;
   secondary_minimum_count=3; secondary_minimum_age=300;
   primary_tolerance_points=5.0; secondary_reference_shift=1;
}
double PendingConfirmedSeedBreakoutPrimaryValue(const bool buy,const ENUM_TIMEFRAMES timeframe,const int shift)
{
   return buy?SeriesHigh(timeframe,shift):SeriesLow(timeframe,shift);
}
datetime PendingConfirmedSeedBreakoutPrimaryTime(const ENUM_TIMEFRAMES timeframe,const int shift)
{
   return SeriesTime(timeframe,shift);
}
bool PendingConfirmedSeedBreakoutTieReject(const bool buy,const double neighbor,const double candidate,const int tie_policy,const bool older)
{
   const bool strict=older?(tie_policy==0 || tie_policy==1):(tie_policy==0 || tie_policy==2);
   return buy?(strict?neighbor>=candidate:neighbor>candidate):(strict?neighbor<=candidate:neighbor<candidate);
}
bool PendingConfirmedSeedBreakoutSecondaryReject(const bool buy,const double neighbor,const double candidate,const int boundary,const bool newer)
{
   const bool strict=newer?(boundary==0):(boundary!=0);
   return buy?(strict?neighbor>=candidate:neighbor>candidate):(strict?neighbor<=candidate:neighbor<candidate);
}
bool PendingConfirmedSeedBreakoutLeftOnly(const bool buy,const ENUM_TIMEFRAMES timeframe,const int shift,const int seed_left,const int seed_tie)
{
   const double candidate=PendingConfirmedSeedBreakoutPrimaryValue(buy,timeframe,shift);
   if(candidate<=0.0) return false;
   for(int i=1;i<=seed_left;i++)
   {
      const double neighbor=PendingConfirmedSeedBreakoutPrimaryValue(buy,timeframe,shift+i);
      if(neighbor<=0.0 || PendingConfirmedSeedBreakoutTieReject(buy,neighbor,candidate,seed_tie,true)) return false;
   }
   return true;
}
bool PendingConfirmedSeedBreakoutFirst(const int lane,const bool buy,double &candidate,datetime &candidate_time)
{
   ENUM_TIMEFRAMES primary_timeframe,secondary_timeframe;
   int seed_left,full_right,full_current,seed_tie,full_tie,secondary_left,secondary_right,secondary_boundary,primary_history_reserve,secondary_first_shift,secondary_history_reserve,secondary_minimum_count,secondary_minimum_age,secondary_reference_shift;
   double primary_tolerance_points;
   PendingConfirmedSeedBreakoutConfig(lane,buy,primary_timeframe,secondary_timeframe,seed_left,full_right,full_current,seed_tie,full_tie,secondary_left,secondary_right,secondary_boundary,primary_history_reserve,secondary_first_shift,secondary_history_reserve,secondary_minimum_count,secondary_minimum_age,primary_tolerance_points,secondary_reference_shift);

   const int side=buy?0:1;
   const datetime bar_key=SeriesTime(primary_timeframe,0);
   // [SPEED] per-bar memoisation of the whole scan
   if(InpCacheSeedScan && bar_key>0 && g_seed_cache_bar[lane][side]==bar_key)
   {
      candidate=g_seed_cache_value[lane][side];
      candidate_time=g_seed_cache_time[lane][side];
      return g_seed_cache_found[lane][side];
   }
   bool found=false; candidate=0.0; candidate_time=0;
   const int available=SeriesBars(primary_timeframe);
   const int usable=available-seed_left-primary_history_reserve;
   if(usable>=1)
   {
      const int last_shift=MathMin(usable,InpMaxSearchBars);
      for(int shift=1;shift<=last_shift;shift++)
      {
         if(!PendingConfirmedSeedBreakoutLeftOnly(buy,primary_timeframe,shift,seed_left,seed_tie)) continue;
         candidate=PendingConfirmedSeedBreakoutPrimaryValue(buy,primary_timeframe,shift);
         candidate_time=PendingConfirmedSeedBreakoutPrimaryTime(primary_timeframe,shift);
         found=(candidate>0.0 && candidate_time>0);
         break;
      }
   }
   if(!found){ candidate=0.0; candidate_time=0; }
   if(InpCacheSeedScan && bar_key>0)
   {
      g_seed_cache_bar[lane][side]=bar_key;
      g_seed_cache_found[lane][side]=found;
      g_seed_cache_value[lane][side]=candidate;
      g_seed_cache_time[lane][side]=candidate_time;
   }
   return found;
}
bool PendingConfirmedSeedBreakoutFullMatches(const int lane,const bool buy,const double first_value,const datetime first_time)
{
   ENUM_TIMEFRAMES primary_timeframe,secondary_timeframe;
   int seed_left,full_right,full_current,seed_tie,full_tie,secondary_left,secondary_right,secondary_boundary,primary_history_reserve,secondary_first_shift,secondary_history_reserve,secondary_minimum_count,secondary_minimum_age,secondary_reference_shift;
   double primary_tolerance_points;
   PendingConfirmedSeedBreakoutConfig(lane,buy,primary_timeframe,secondary_timeframe,seed_left,full_right,full_current,seed_tie,full_tie,secondary_left,secondary_right,secondary_boundary,primary_history_reserve,secondary_first_shift,secondary_history_reserve,secondary_minimum_count,secondary_minimum_age,primary_tolerance_points,secondary_reference_shift);
   const int available=SeriesBars(primary_timeframe);
   const int usable=available-seed_left-primary_history_reserve;
   const int first_shift=full_current?full_right:full_right+1;
   if(usable<first_shift) return false;
   const int last_shift=MathMin(usable,InpMaxSearchBars);
   for(int shift=first_shift;shift<=last_shift;shift++)
   {
      const double full_value=PendingConfirmedSeedBreakoutPrimaryValue(buy,primary_timeframe,shift);
      if(full_value<=0.0) continue;
      bool valid=true;
      for(int i=1;i<=seed_left;i++){ const double older=PendingConfirmedSeedBreakoutPrimaryValue(buy,primary_timeframe,shift+i); if(older<=0.0 || PendingConfirmedSeedBreakoutTieReject(buy,older,full_value,seed_tie,true)){ valid=false; break; } }
      if(!valid) continue;
      for(int i=1;i<=full_right;i++){ const double newer=PendingConfirmedSeedBreakoutPrimaryValue(buy,primary_timeframe,shift-i); if(newer<=0.0 || PendingConfirmedSeedBreakoutTieReject(buy,newer,full_value,full_tie,false)){ valid=false; break; } }
      if(!valid) continue;
      const datetime full_time=PendingConfirmedSeedBreakoutPrimaryTime(primary_timeframe,shift);
      return full_time>0 && full_time!=first_time && MathAbs(full_value-first_value)<=primary_tolerance_points*_Point;
   }
   return false;
}
bool PendingConfirmedSeedBreakoutSecondaryAlternative(const int lane,const bool buy,const datetime first_time,const datetime now)
{
   ENUM_TIMEFRAMES primary_timeframe,secondary_timeframe;
   int seed_left,full_right,full_current,seed_tie,full_tie,secondary_left,secondary_right,secondary_boundary,primary_history_reserve,secondary_first_shift,secondary_history_reserve,secondary_minimum_count,secondary_minimum_age,secondary_reference_shift;
   double primary_tolerance_points;
   PendingConfirmedSeedBreakoutConfig(lane,buy,primary_timeframe,secondary_timeframe,seed_left,full_right,full_current,seed_tie,full_tie,secondary_left,secondary_right,secondary_boundary,primary_history_reserve,secondary_first_shift,secondary_history_reserve,secondary_minimum_count,secondary_minimum_age,primary_tolerance_points,secondary_reference_shift);
   const int count=SeriesBars(secondary_timeframe);
   if(count<=secondary_minimum_count || now<first_time+secondary_minimum_age) return false;
   const int limit=MathMin(count-secondary_history_reserve,count-1);
   for(int q=secondary_first_shift;q<limit;q++)
   {
      const datetime q_time=SeriesTime(secondary_timeframe,q);
      if(q_time<first_time+secondary_minimum_age) break;
      const double value=PendingConfirmedSeedBreakoutPrimaryValue(buy,secondary_timeframe,q);
      if(value<=0.0) continue;
      bool pattern=true;
      for(int i=1;i<=secondary_left;i++){ const double older=PendingConfirmedSeedBreakoutPrimaryValue(buy,secondary_timeframe,q+i); if(older<=0.0 || PendingConfirmedSeedBreakoutSecondaryReject(buy,older,value,secondary_boundary,false)){ pattern=false; break; } }
      if(!pattern) continue;
      for(int i=1;i<=secondary_right;i++){ const double newer=PendingConfirmedSeedBreakoutPrimaryValue(buy,secondary_timeframe,q-i); if(newer<=0.0 || PendingConfirmedSeedBreakoutSecondaryReject(buy,newer,value,secondary_boundary,true)){ pattern=false; break; } }
      if(!pattern) continue;
      const double reference=SeriesClose(secondary_timeframe,secondary_reference_shift);
      if(reference<=0.0) return false;
      return buy?reference>value:reference<value;
   }
   return false;
}
void PendingConfirmedSeedBreakoutUpdate(const int lane,const bool buy,const datetime now)
{
   const int side=buy?0:1;
   double candidate=0.0; datetime candidate_time=0;
   if(!PendingConfirmedSeedBreakoutFirst(lane,buy,candidate,candidate_time)){ g_pending_confirmed_working_price[lane][side]=0.0; g_pending_confirmed_working_time[lane][side]=0; return; }
   g_pending_confirmed_working_price[lane][side]=candidate;
   g_pending_confirmed_working_time[lane][side]=candidate_time;
}
void PendingConfirmedSeedBreakoutPreUpdate(const int lane,const bool buy,const datetime now)
{
   if(!PendingSideEnabled(lane,buy)) return;
   const int side=buy?0:1;
   if(g_pending_confirmed_working_price[lane][side]<=0.0 || g_pending_confirmed_working_time[lane][side]<=0) return;
   PendingConfirmedSeedBreakoutUpdate(lane,buy,now);
}
void PendingConfirmedSeedBreakoutPostInvalidate(const int lane,const bool buy,const datetime now)
{
   const int side=buy?0:1;
   g_pending_confirmed_working_price[lane][side]=0.0;
   g_pending_confirmed_working_time[lane][side]=0;
}
void PendingConfirmedSeedBreakoutRecordPlacement(const int lane,const bool buy,const bool send_result)
{
   if(!send_result) return;
   const int side=buy?0:1;
   const double raw_pivot=g_pending_confirmed_working_price[lane][side];
   const datetime raw_time=g_pending_confirmed_working_time[lane][side];
   if(raw_pivot<=0.0 || raw_time<=0) return;
   g_pending_confirmed_last_placed_pivot[lane][side]=raw_pivot;
   g_pending_confirmed_last_placed_time[lane][side]=raw_time;
   g_pending_confirmed_snapshot_price[lane][side]=raw_pivot;
   g_pending_confirmed_snapshot_time[lane][side]=raw_time;
   g_pending_confirmed_snapshot_counter[lane][side]++;
}
void PendingConfirmedSeedBreakoutRecordActivation(const int lane,const bool buy,const datetime event_time)
{
   if(!PendingUsesConfirmedSeedBreakoutPolicy(lane)) return;
   const int side=buy?0:1;
   g_pending_confirmed_last_activated_pivot[lane][side]=g_pending_confirmed_last_placed_pivot[lane][side];
   g_pending_confirmed_last_activated_time[lane][side]=event_time;
}
bool PendingConfirmedSeedBreakoutEvaluateSide(const int lane,const bool buy,const datetime now)
{
   if(!PendingSideEnabled(lane,buy)) return false;
   bool cancel_outside; if(!PendingLaneSessionOpen(lane,now,cancel_outside)) return true;
   PendingConfirmedSeedBreakoutPostInvalidate(lane,buy,now);
   ulong ticket; double current_price; datetime current_signal;
   const int count=PendingOrderCount(lane,buy,ticket,current_price,current_signal);
   if(count>0) return true;
   if(PendingPlacementBlockedByPosition(lane,buy)) return true;
   if(PendingPostExitCooldownActive(lane,buy,now)) return true;
   const int side=buy?0:1;
   if(g_pending_confirmed_working_price[lane][side]<=0.0 || g_pending_confirmed_working_time[lane][side]<=0) PendingConfirmedSeedBreakoutUpdate(lane,buy,now);
   if(g_pending_confirmed_working_price[lane][side]<=0.0 || g_pending_confirmed_working_time[lane][side]<=0) return false;
   const double raw_pivot=g_pending_confirmed_working_price[lane][side];
   const datetime signal_time=g_pending_confirmed_working_time[lane][side];
   if(g_pending_confirmed_last_activated_time[lane][side]>0 && MathAbs(raw_pivot-g_pending_confirmed_last_activated_pivot[lane][side])<=0.5*_Point && signal_time==g_pending_confirmed_last_activated_time[lane][side]) return false;
   int left_bars,right_bars,tie_policy,search_bars,delay_seconds; double offset_points;
   PendingSwingRule(lane,buy,left_bars,right_bars,tie_policy,search_bars,delay_seconds,offset_points);
   const double entry=PendingNormalizePrice(raw_pivot+offset_points*_Point);
   if(PendingOrderForSignalExists(lane,buy,signal_time,entry)) return true;
   if(count>=PendingLaneCapacity(lane) || !PendingLaneOrderSubmissionAllowed(lane,now)) return true;
   const bool sent=PendingPlaceLaneSideAt(lane,buy,now,entry,signal_time);
   PendingConfirmedSeedBreakoutRecordPlacement(lane,buy,sent);
   return sent;
}
void PendingEvaluateConfirmedSeedBreakoutLane(const int lane,const datetime now)
{
   if(!PendingUsesConfirmedSeedBreakoutPolicy(lane)) return;
   bool cancel_outside; if(!PendingLaneSessionOpen(lane,now,cancel_outside)) return;   // [SPEED] cheap gate first
   PendingConfirmedSeedBreakoutPreUpdate(lane,true,now);
   PendingConfirmedSeedBreakoutPreUpdate(lane,false,now);
   PendingConfirmedSeedBreakoutEvaluateSide(lane,true,now);
   PendingConfirmedSeedBreakoutEvaluateSide(lane,false,now);
}
void PendingEvaluatePostActivationContinuation(const int lane,const bool buy,const datetime now)
{
   const int side=buy?0:1;
   for(int i=0;i<g_pending_post_activation_count[lane][side];i++)
   {
      const double pivot=g_pending_post_activation_pivot[lane][side][i];
      const ulong activation_msc=g_pending_post_activation_activation_msc[lane][side][i];
      if(pivot<=0.0 || activation_msc==0) continue;
      if(PendingContinuationPivotBidCrossedSinceActivation(buy,pivot,activation_msc)) g_pending_post_activation_pivot[lane][side][i]=0.0;
   }
}
void PendingEvaluateActivationEpisode(const int lane,const bool buy,const datetime now)
{
   const int side=buy?0:1;
   if(!g_pending_activation_episode_active[lane][side]) return;
   if(g_pending_activation_episode_live_ticket[lane][side]==0) g_pending_activation_episode_active[lane][side]=false;
}
void PendingEvaluateLaneSide(const int lane,const bool buy,const datetime now)
{
   if(!PendingSideEnabled(lane,buy)) return;
   if(PendingPostExitCooldownActive(lane,buy,now)){ PendingRefreshSignalSourceCache(lane,buy); return; }
   if(PendingLaneRequiresActivationTransitionGuard(lane) && PendingMappedOrderTransitionPending(lane,buy)) return;
   if(PendingPlacementBlockedByPosition(lane,buy)) return;
   PendingEvaluateActivationEpisode(lane,buy,now);
   bool cancel_outside; const bool lane_session_open=PendingLaneSessionOpen(lane,now,cancel_outside);
   if(!lane_session_open) return;
   int selection_mode,fallback_depth; bool reuse_after_activation;
   PendingSignalSourceSelectionConfig(lane,selection_mode,fallback_depth,reuse_after_activation);
   if(selection_mode<0) return;
   PendingRefreshSignalSourceCache(lane,buy);
   int left_bars,right_bars,tie_policy,search_bars,delay_seconds; double offset_points;
   PendingSwingRule(lane,buy,left_bars,right_bars,tie_policy,search_bars,delay_seconds,offset_points);
   const int side=buy?0:1;
   const int capacity=PendingLaneCapacity(lane);

   // replacement invalidation: cancel pendings whose swing source is gone
   {
      OrdersSnapshotBuild();
      const long magic=PendingLaneMagic(lane);
      ulong victims[ORD_SNAP_MAX]; int victim_count=0;
      for(int i=g_ord_count-1;i>=0;i--)
      {
         if(g_ord_magic[i]!=magic || g_ord_buy[i]!=buy) continue;
         const datetime sig=g_ord_sig[i];
         bool in_cache=false;
         for(int k=0;k<g_pending_source_cache_count[lane][side];k++) if(g_pending_source_cache_time[lane][side][k]==sig){ in_cache=true; break; }
         if(sig<=0 || !in_cache || PendingSignalIneligible(lane,buy,sig)) victims[victim_count++]=g_ord_ticket[i];
      }
      for(int i=0;i<victim_count;i++) PendingCancelLaneOrder(lane,buy,victims[i],PENDING_CANCELLATION_ORIGIN_REPLACEMENT_INVALIDATION_EDGE);
   }

   // one pending per eligible cached source, up to lane capacity, closest-to-market first
   MqlTick market_tick; const bool have_market=SymbolInfoTick(_Symbol,market_tick);
   ulong live_ticket; double live_price; datetime live_signal;
   int live_count=PendingOrderCount(lane,buy,live_ticket,live_price,live_signal);
   if(live_count>=capacity) return;                           // [SPEED] early-out
   int used_index[32]; int used_count=0;
   while(live_count<capacity && used_count<32)
   {
      int best_k=-1; double best_distance=DBL_MAX; datetime best_sig=0; double best_level=0.0;
      for(int k=0;k<g_pending_source_cache_count[lane][side];k++)
      {
         bool already_used=false; for(int u=0;u<used_count;u++) if(used_index[u]==k){ already_used=true; break; }
         if(already_used) continue;
         const datetime sig=g_pending_source_cache_time[lane][side][k];
         const double pivot=g_pending_source_cache_pivot[lane][side][k];
         if(sig<=0 || pivot<=0.0) continue;
         if(PendingSignalIneligible(lane,buy,sig)) continue;
         if(PendingSignalConsumed(lane,buy,sig)) continue;
         const datetime confirmation_time=PendingSwingEligibilityTime(lane,buy,sig,right_bars);
         if(confirmation_time<=0 || now<confirmation_time+delay_seconds) continue;
         if(PendingOrderForSignalExists(lane,buy,sig,pivot)) continue;
         const double level=PendingNormalizePrice(pivot+offset_points*_Point);
         if(have_market){ const double ref=buy?market_tick.ask:market_tick.bid; const double distance=MathAbs(level-ref); if(distance>=best_distance) continue; best_distance=distance; }
         best_k=k; best_sig=sig; best_level=level;
      }
      if(best_k<0) break;
      used_index[used_count++]=best_k;
      if(!PendingEntryPassesLiveOrderFrontier(lane,buy,best_level)) continue;
      if(PendingPlacementBlockedByPosition(lane,buy)) continue;
      if(!PendingLaneOrderSubmissionAllowed(lane,now)) continue;
      if(PendingPlaceLaneSideAt(lane,buy,now,best_level,best_sig)) live_count++;
   }
}
bool PendingTrailingActivationReached(const bool buy,const double side_price,const double open,const double activation,const int activation_evaluation)
{
   if(activation<=0.0) return true;
   const double profit_points=(buy?(side_price-open):(open-side_price))/_Point;
   return profit_points>=activation;
}
void PendingModifyPositionM(const ulong ticket,const int lane,const double next_sl,const double next_tp)
{
   if(!PendingLaneRawPositionModify(lane)) return;
   if(!PositionSelectByTicket(ticket)) return;
   g_pending_trade.PositionModify(ticket,next_sl,next_tp);
}
bool PendingPositionMatchesLane(const int lane)
{
   return PositionGetInteger(POSITION_MAGIC)==PendingLaneMagic(lane);
}
void PendingApplyTrailing(const ulong ticket,const int lane,const bool buy,const MqlTick &tick)
{
   if(!PositionSelectByTicket(ticket)) return;
   const double current_sl=PositionGetDouble(POSITION_SL);
   const double current_tp=PositionGetDouble(POSITION_TP);
   const double open=PositionGetDouble(POSITION_PRICE_OPEN);
   const double side_price=buy?tick.bid:tick.ask;
   const double broker_min=((double)SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL))*_Point;
   double next_sl=current_sl,next_tp=current_tp;
   int mode,activation_evaluation; double activation,distance,step;
   PendingTrailingRule(lane,buy,false,mode,activation_evaluation,activation,distance,step);
   if(mode==1 && PendingTrailingActivationReached(buy,side_price,open,activation,activation_evaluation))
   {
      const double candidate=PendingNormalizePrice(side_price+(buy?-1.0:1.0)*distance*_Point);
      const bool improves=buy?(current_sl==0.0 || candidate>current_sl+step*_Point):(current_sl==0.0 || candidate<current_sl-step*_Point);
      const bool broker_valid=buy?candidate<=tick.bid-broker_min:candidate>=tick.ask+broker_min;
      if(improves && broker_valid) next_sl=candidate;
   }
   PendingTrailingRule(lane,buy,true,mode,activation_evaluation,activation,distance,step);
   if(mode==1 && PendingTrailingActivationReached(buy,side_price,open,activation,activation_evaluation))
   {
      const double candidate=PendingNormalizePrice(side_price+(buy?1.0:-1.0)*distance*_Point);
      const bool improves=buy?(current_tp==0.0 || candidate<current_tp-step*_Point):(current_tp==0.0 || candidate>current_tp+step*_Point);
      const bool broker_valid=buy?candidate>=tick.ask+broker_min:candidate<=tick.bid-broker_min;
      if(improves && broker_valid) next_tp=candidate;
   }
   if(next_sl!=current_sl || next_tp!=current_tp) PendingModifyPositionM(ticket,lane,next_sl,next_tp);
}
void PendingManagePositions()
{
   const int total=PositionsTotal();
   if(total<=0) return;                                 // [SPEED] early-out
   MqlTick tick; if(!SymbolInfoTick(_Symbol,tick)) return;
   for(int i=total-1;i>=0;i--)
   {
      const ulong ticket=PositionGetTicket(i);
      if(ticket==0) continue;
      for(int lane=0;lane<G_PENDING_LANE_COUNT;lane++)
      {
         if(!PendingPositionMatchesLane(lane)) continue;
         const bool buy=(ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY;
         if(PendingLaneCancelSibling(lane)) PendingDeleteLaneSide(lane,!buy,PENDING_CANCELLATION_ORIGIN_SIBLING_ACTIVATION_RECONCILIATION);
         if(PendingLaneProtectionRequiresOpenSession(lane)){ bool protection_cancel_outside; if(!PendingLaneSessionOpen(lane,TimeCurrent(),protection_cancel_outside)) break; }
         PendingApplyTrailing(ticket,lane,buy,tick);
         break;
      }
   }
}
bool PendingLaneScheduleDue(const int lane)
{
   if(G_PENDING_SCHEDULE_EVERY_TICK) return true;
   const ENUM_TIMEFRAMES timeframe=PendingLaneEvaluationTimeframe(lane);
   const datetime bar=SeriesTime(timeframe,0);
   if(bar<=0 || bar==g_pending_last_schedule_bar[lane]) return false;
   g_pending_last_schedule_bar[lane]=bar; return true;
}

//+------------------------------------------------------------------+
//| BRAND / CHART DISPLAY                                             |
//| Owner + Telegram panel, big watermark, live account line.         |
//| [SPEED] completely skipped in non-visual backtests (zero objects, |
//| zero ChartRedraw), and throttled to 1 refresh per second live.    |
//+------------------------------------------------------------------+
string wm_prefix="GS_BRAND_";
bool   g_visual_mode=false;
int    g_brand_last_w=0,g_brand_last_h=0;

bool BrandEnabled()
{
   if(!InpShowBrand) return false;
   if(InpDashboardMode==DASHBOARD_MODE_OFF) return false;
   if(g_in_tester && !g_visual_mode) return false;   // no drawing in fast backtests
   return true;
}
string BrandTelegramUrl()
{
   string url=InpTelegramLink;
   if(StringFind(url,"http")!=0) url="https://"+url;
   return url;
}
void CreateWatermarkLabel(const string name,const string text,const int x,const int y,const color clr,const int font_size,const string font="Arial Bold",const ENUM_BASE_CORNER corner=CORNER_LEFT_UPPER,const ENUM_ANCHOR_POINT anchor=ANCHOR_LEFT_UPPER)
{
   if(ObjectFind(0,name)<0 && !ObjectCreate(0,name,OBJ_LABEL,0,0,0)) return;
   ObjectSetInteger(0,name,OBJPROP_CORNER,corner);
   ObjectSetInteger(0,name,OBJPROP_ANCHOR,anchor);
   ObjectSetInteger(0,name,OBJPROP_XDISTANCE,x);
   ObjectSetInteger(0,name,OBJPROP_YDISTANCE,y);
   ObjectSetString(0,name,OBJPROP_TEXT,text);
   ObjectSetString(0,name,OBJPROP_FONT,font);
   ObjectSetInteger(0,name,OBJPROP_FONTSIZE,font_size);
   ObjectSetInteger(0,name,OBJPROP_COLOR,clr);
   ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,name,OBJPROP_SELECTED,false);
   ObjectSetInteger(0,name,OBJPROP_HIDDEN,true);
   ObjectSetInteger(0,name,OBJPROP_BACK,false);
   ObjectSetInteger(0,name,OBJPROP_ZORDER,10);
}
void CreateBrandPanel(const string name,const int x,const int y,const int width,const int height)
{
   if(ObjectFind(0,name)<0 && !ObjectCreate(0,name,OBJ_RECTANGLE_LABEL,0,0,0)) return;
   ObjectSetInteger(0,name,OBJPROP_CORNER,InpBrandCorner);
   ObjectSetInteger(0,name,OBJPROP_XDISTANCE,x);
   ObjectSetInteger(0,name,OBJPROP_YDISTANCE,y);
   ObjectSetInteger(0,name,OBJPROP_XSIZE,width);
   ObjectSetInteger(0,name,OBJPROP_YSIZE,height);
   ObjectSetInteger(0,name,OBJPROP_BGCOLOR,InpBrandPanelColor);
   ObjectSetInteger(0,name,OBJPROP_BORDER_TYPE,BORDER_FLAT);
   ObjectSetInteger(0,name,OBJPROP_COLOR,InpBrandBorderColor);
   ObjectSetInteger(0,name,OBJPROP_WIDTH,1);
   ObjectSetInteger(0,name,OBJPROP_BACK,false);
   ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,name,OBJPROP_SELECTED,false);
   ObjectSetInteger(0,name,OBJPROP_HIDDEN,true);
   ObjectSetInteger(0,name,OBJPROP_ZORDER,0);
}
void CleanupWatermark(){ ObjectsDeleteAll(0,wm_prefix); }

void BrandDrawCenterWatermark()
{
   const string name=wm_prefix+"WM";
   if(!InpShowBigWatermark || InpDashboardMode!=DASHBOARD_MODE_FULL){ ObjectDelete(0,name); return; }
   const int w=(int)ChartGetInteger(0,CHART_WIDTH_IN_PIXELS);
   const int h=(int)ChartGetInteger(0,CHART_HEIGHT_IN_PIXELS);
   CreateWatermarkLabel(name,InpBrandOwner,w/2,h/2,InpWatermarkColor,InpWatermarkSize,"Arial Black",CORNER_LEFT_UPPER,ANCHOR_CENTER);
   ObjectSetInteger(0,name,OBJPROP_BACK,true);          // behind the candles
   ObjectSetInteger(0,name,OBJPROP_ZORDER,0);
   const string sub=wm_prefix+"WM2";
   CreateWatermarkLabel(sub,BrandTelegramUrl(),w/2,h/2+(InpWatermarkSize+10),InpWatermarkColor,(int)MathMax(9,InpWatermarkSize/2.6),"Arial",CORNER_LEFT_UPPER,ANCHOR_CENTER);
   ObjectSetInteger(0,sub,OBJPROP_BACK,true);
   g_brand_last_w=w; g_brand_last_h=h;
}
void DrawWatermark()
{
   if(!BrandEnabled()){ CleanupWatermark(); return; }
   const bool full=(InpDashboardMode==DASHBOARD_MODE_FULL);
   const int x=InpBrandX, y=InpBrandY;
   const int width=268;
   const int height=full?126:74;

   CreateBrandPanel(wm_prefix+"BG",x,y,width,height);
   // gold accent bar under the title
   const string bar=wm_prefix+"BAR";
   if(ObjectFind(0,bar)<0) ObjectCreate(0,bar,OBJ_RECTANGLE_LABEL,0,0,0);
   ObjectSetInteger(0,bar,OBJPROP_CORNER,InpBrandCorner);
   ObjectSetInteger(0,bar,OBJPROP_XDISTANCE,x+10);
   ObjectSetInteger(0,bar,OBJPROP_YDISTANCE,y+28);
   ObjectSetInteger(0,bar,OBJPROP_XSIZE,width-20);
   ObjectSetInteger(0,bar,OBJPROP_YSIZE,2);
   ObjectSetInteger(0,bar,OBJPROP_BGCOLOR,InpBrandBorderColor);
   ObjectSetInteger(0,bar,OBJPROP_BORDER_TYPE,BORDER_FLAT);
   ObjectSetInteger(0,bar,OBJPROP_COLOR,InpBrandBorderColor);
   ObjectSetInteger(0,bar,OBJPROP_HIDDEN,true);
   ObjectSetInteger(0,bar,OBJPROP_SELECTABLE,false);

   CreateWatermarkLabel(wm_prefix+"L0",InpBrandTitle,x+10,y+8,InpBrandTitleColor,10,"Arial Black",InpBrandCorner);
   CreateWatermarkLabel(wm_prefix+"L1","Owner:  "+InpBrandOwner,x+10,y+36,InpBrandTextColor,9,"Arial Bold",InpBrandCorner);
   CreateWatermarkLabel(wm_prefix+"L2","Telegram:  "+InpTelegramLink,x+10,y+54,InpBrandLinkColor,9,"Arial Bold",InpBrandCorner);
   ObjectSetInteger(0,wm_prefix+"L2",OBJPROP_ZORDER,100);   // clickable -> shows the full link
   if(full)
   {
      CreateWatermarkLabel(wm_prefix+"L3","",x+10,y+76,InpBrandTextColor,8,"Arial",InpBrandCorner);
      CreateWatermarkLabel(wm_prefix+"L4","",x+10,y+92,InpBrandTextColor,8,"Arial",InpBrandCorner);
      CreateWatermarkLabel(wm_prefix+"L5","",x+10,y+108,InpBrandTextColor,8,"Arial",InpBrandCorner);
   }
   else
   {
      ObjectDelete(0,wm_prefix+"L3"); ObjectDelete(0,wm_prefix+"L4"); ObjectDelete(0,wm_prefix+"L5");
   }
   BrandDrawCenterWatermark();
   UpdateWatermark();
}
string BrandActiveLanes()
{
   string lanes="";
   if(PendingLaneSelected(0)) lanes+="A ";
   if(PendingLaneSelected(1)) lanes+="B ";
   if(PendingLaneSelected(2)) lanes+="C ";
   if(PendingLaneSelected(3)) lanes+="D ";
   return (lanes=="")?"-":lanes;
}
// [SPEED] refresh at most once per second instead of once per tick
datetime g_wm_last_update=0;
void UpdateWatermark()
{
   if(!BrandEnabled()) return;
   const datetime now=TimeCurrent();
   if(now==g_wm_last_update) return;
   g_wm_last_update=now;
   if(ObjectFind(0,wm_prefix+"L0")<0){ DrawWatermark(); return; }
   if(InpDashboardMode==DASHBOARD_MODE_FULL)
   {
      ObjectSetString(0,wm_prefix+"L3",OBJPROP_TEXT,_Symbol+"  "+EnumToString((ENUM_TIMEFRAMES)Period())+"   Lanes: "+BrandActiveLanes());
      ObjectSetString(0,wm_prefix+"L4",OBJPROP_TEXT,"Balance "+DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE),2)+"   Equity "+DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY),2));
      ObjectSetString(0,wm_prefix+"L5",OBJPROP_TEXT,"Login "+IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN))+"   "+TimeToString(now,TIME_DATE|TIME_MINUTES));
   }
   ChartRedraw(0);
}
//+------------------------------------------------------------------+
//| keep the watermark centred when the chart is resized,             |
//| and show the full Telegram URL when the link line is clicked      |
//+------------------------------------------------------------------+
void OnChartEvent(const int id,const long &lparam,const double &dparam,const string &sparam)
{
   if(!BrandEnabled()) return;
   if(id==CHARTEVENT_CHART_CHANGE)
   {
      const int w=(int)ChartGetInteger(0,CHART_WIDTH_IN_PIXELS);
      const int h=(int)ChartGetInteger(0,CHART_HEIGHT_IN_PIXELS);
      if(w!=g_brand_last_w || h!=g_brand_last_h){ BrandDrawCenterWatermark(); ChartRedraw(0); }
      return;
   }
   if(id==CHARTEVENT_OBJECT_CLICK && sparam==wm_prefix+"L2")
   {
      Print("Telegram group: ",BrandTelegramUrl()," | Owner: ",InpBrandOwner);
      Alert("Owner: ",InpBrandOwner,"\nTelegram: ",BrandTelegramUrl());
   }
}
//+------------------------------------------------------------------+
//| lifecycle                                                         |
//+------------------------------------------------------------------+
int OnInit()
{
   if(!G_PENDING_EXECUTABLE_ADMITTED){ Print("MULTI_LANE_PENDING_TYPED_IR_EXECUTION_DENIED"); return INIT_FAILED; }
   g_in_tester=(bool)MQLInfoInteger(MQL_TESTER);
   g_visual_mode=(bool)MQLInfoInteger(MQL_VISUAL_MODE);
   g_fast_mode=g_in_tester && InpFastBacktestMode;
   g_use_h1_cache=g_in_tester && InpCacheSeries;
   g_use_series_cache=g_in_tester && InpCacheSeries;
   g_log=InpVerboseLogs;
   g_series_depth=MathMax(InpMaxSearchBars+1024,4096);
   g_h1_depth=MathMax(InpMaxSearchBars+1024,16384);

   CacheSymbolConstants();
   TicketMapReset();
   ActMapReset();
   PSetReset();
   OrdersSnapshotInvalidate();
   SeriesMarkDirty();

   g_pending_trade.SetTypeFillingBySymbol(_Symbol);
   if(g_log) g_pending_trade.LogLevel(LOG_LEVEL_ERRORS);
   else      g_pending_trade.LogLevel(LOG_LEVEL_NO);   // [SPEED] silence CTrade journal spam

   for(int lane=0;lane<G_PENDING_LANE_COUNT;lane++)
      if(PendingLaneSelected(lane) && !PendingUsesConfirmedSeedBreakoutPolicy(lane))
      {
         if(PendingSideEnabled(lane,true))  PendingRefreshSignalSourceCache(lane,true);
         if(PendingSideEnabled(lane,false)) PendingRefreshSignalSourceCache(lane,false);
      }
   if(!G_PENDING_SCHEDULE_EVERY_TICK)
      for(int lane=0;lane<G_PENDING_LANE_COUNT;lane++) g_pending_last_schedule_bar[lane]=SeriesTime(PendingLaneEvaluationTimeframe(lane),0);
   MqlTick initial_schedule_tick;
   const bool have_initial_schedule_tick=SymbolInfoTick(_Symbol,initial_schedule_tick) && initial_schedule_tick.time_msc>0;
   for(int lane=0;lane<G_PENDING_LANE_COUNT;lane++)
   {
      g_pending_accepted_schedule_bar[lane]=SeriesTime(PendingLaneEvaluationTimeframe(lane),0);
      if(have_initial_schedule_tick) g_pending_accepted_schedule_tick_msc[lane]=(ulong)initial_schedule_tick.time_msc;
   }
   g_pending_timer_base_seconds=PendingSelectedTimerBaseSeconds();
   // [SPEED] the 1-second timer reconciliation is pure overhead in the tester:
   // OnTick already reconciles every lane on every tick.
   if(g_in_tester && InpDisableTimerInTester) g_pending_timer_base_seconds=0;
   if(g_pending_timer_base_seconds>0 && !EventSetTimer(g_pending_timer_base_seconds)) return INIT_FAILED;
   DrawWatermark();
   return INIT_SUCCEEDED;
}
void OnDeinit(const int reason)
{
   CleanupWatermark();
   if(g_pending_timer_base_seconds>0) EventKillTimer();
}
void OnTick()
{
   // [SPEED] one series refresh + one order snapshot per tick
   SeriesMarkDirty();
   OrdersSnapshotInvalidate();
   UpdateWatermark();
   if(!G_PENDING_EXECUTABLE_ADMITTED) return;
   const datetime now=TimeCurrent();
   const ulong host_now_ms=GetTickCount64();
   bool host_monotonic_expiry_due[16];
   for(int lane=0;lane<G_PENDING_LANE_COUNT;lane++)
      host_monotonic_expiry_due[lane]=PendingLaneSelected(lane) && PendingLaneClientExpiryEvaluationCadence(lane)==3 && PendingLaneHostMonotonicExpirySampling(lane)==0 && PendingHostMonotonicClientExpiryDue(lane,host_now_ms);
   MqlTick source_tick;
   if(SymbolInfoTick(_Symbol,source_tick))
      for(int lane=0;lane<G_PENDING_LANE_COUNT;lane++)
         if(PendingLaneSelected(lane) && !PendingUsesConfirmedSeedBreakoutPolicy(lane)) PendingPruneLaneBreachedSources(lane,source_tick);
   PendingManagePositions();
   for(int lane=0;lane<G_PENDING_LANE_COUNT;lane++)
   {
      if(!PendingLaneSelected(lane)) continue;
      PendingEnforceLaneSession(lane,now);
      bool cancel_outside; const bool lane_session_open=PendingLaneSessionOpen(lane,now,cancel_outside);
      const int expiry_cadence=PendingLaneClientExpiryEvaluationCadence(lane);
      if(lane_session_open && expiry_cadence==3 && PendingLaneHostMonotonicExpirySampling(lane)==1 && PendingHostMonotonicClientExpiryDue(lane,host_now_ms)){ PendingExpireLaneSide(lane,true,now); PendingExpireLaneSide(lane,false,now); }
      if(lane_session_open && (expiry_cadence==0 || (expiry_cadence==3 && PendingLaneHostMonotonicExpirySampling(lane)==0 && host_monotonic_expiry_due[lane]))){ PendingExpireLaneSide(lane,true,now); PendingExpireLaneSide(lane,false,now); }
   }
   for(int lane=0;lane<G_PENDING_LANE_COUNT;lane++)
   {
      if(!PendingLaneSelected(lane)) continue;
      if(InpNewBarEvaluation && !PendingLaneScheduleDue(lane)) continue;
      bool cancel_outside; const bool lane_session_open=PendingLaneSessionOpen(lane,now,cancel_outside);
      const int expiry_cadence=PendingLaneClientExpiryEvaluationCadence(lane);
      if(lane_session_open && expiry_cadence==1){ PendingExpireLaneSide(lane,true,now); PendingExpireLaneSide(lane,false,now); }
      if(PendingUsesConfirmedSeedBreakoutPolicy(lane)) PendingEvaluateConfirmedSeedBreakoutLane(lane,now);
      else { PendingEvaluateLaneSide(lane,true,now); PendingEvaluateLaneSide(lane,false,now); }
   }
}
void OnTimer()
{
   SeriesMarkDirty();
   OrdersSnapshotInvalidate();
   UpdateWatermark();
   if(!G_PENDING_EXECUTABLE_ADMITTED || g_pending_timer_base_seconds<=0) return;
   const datetime now=TimeCurrent();
   for(int lane=0;lane<G_PENDING_LANE_COUNT;lane++)
   {
      if(!PendingLaneSelected(lane)) continue;
      if(PendingLaneClientExpiryEvaluationCadence(lane)==2)
      {
         const int expiry_interval=PendingLaneClientExpiryTimerIntervalSeconds(lane);
         if(expiry_interval>0) g_pending_client_expiry_timer_elapsed_seconds[lane]+=g_pending_timer_base_seconds;
         if(expiry_interval>0 && g_pending_client_expiry_timer_elapsed_seconds[lane]>=expiry_interval)
         {
            g_pending_client_expiry_timer_elapsed_seconds[lane]%=expiry_interval;
            bool cancel_outside; const bool lane_session_open=PendingLaneSessionOpen(lane,now,cancel_outside);
            if(lane_session_open){ PendingExpireLaneSide(lane,true,now); PendingExpireLaneSide(lane,false,now); }
         }
      }
      const int interval=PendingLaneTimerReconciliationInterval(lane);
      if(interval>0) g_pending_timer_reconciliation_elapsed_seconds[lane]+=g_pending_timer_base_seconds;
      if(interval>0 && g_pending_timer_reconciliation_elapsed_seconds[lane]>=interval){ g_pending_timer_reconciliation_elapsed_seconds[lane]%=interval; PendingReconcileTimerLane(lane,now); }
   }
}
void OnTradeTransaction(const MqlTradeTransaction &transaction,const MqlTradeRequest &request,const MqlTradeResult &result)
{
   OrdersSnapshotInvalidate();
   if(transaction.type!=TRADE_TRANSACTION_DEAL_ADD || transaction.deal==0 || !HistoryDealSelect(transaction.deal)) return;
   const ENUM_DEAL_ENTRY deal_entry=(ENUM_DEAL_ENTRY)HistoryDealGetInteger(transaction.deal,DEAL_ENTRY);
   const long magic=HistoryDealGetInteger(transaction.deal,DEAL_MAGIC);
   const ENUM_DEAL_TYPE deal_type=(ENUM_DEAL_TYPE)HistoryDealGetInteger(transaction.deal,DEAL_TYPE);
   if(deal_type!=DEAL_TYPE_BUY && deal_type!=DEAL_TYPE_SELL) return;
   if(PendingPostExitCooldownRecordExit(transaction.deal,magic,deal_type,deal_entry)) return;
   if(deal_entry!=DEAL_ENTRY_IN) return;
   if(HistoryDealGetString(transaction.deal,DEAL_SYMBOL)!=_Symbol) return;
   {
      const datetime activation_event_time=(datetime)HistoryDealGetInteger(transaction.deal,DEAL_TIME); bool handled=false;
      for(int lane=0;lane<G_PENDING_LANE_COUNT;lane++)
         if(PendingLaneSelected(lane) && PendingLaneMagic(lane)==magic && PendingUsesConfirmedSeedBreakoutPolicy(lane)){ PendingConfirmedSeedBreakoutRecordActivation(lane,deal_type==DEAL_TYPE_BUY,activation_event_time); handled=true; }
      if(handled){ if(transaction.order>0) PendingForgetOrderSignal(transaction.order); return; }
   }
   if(transaction.order==0 || !HistoryOrderSelect(transaction.order)) return;
   datetime signal_time=PendingMappedOrderSignal(transaction.order);
   if(signal_time<=0) signal_time=PendingCommentSignalTime(HistoryOrderGetString(transaction.order,ORDER_COMMENT));
   if(signal_time<=0) return;
   const double activated_entry=HistoryOrderGetDouble(transaction.order,ORDER_PRICE_OPEN);
   for(int lane=0;lane<G_PENDING_LANE_COUNT;lane++)
   {
      if(!PendingLaneSelected(lane) || PendingLaneMagic(lane)!=magic) continue;
      const bool buy=(deal_type==DEAL_TYPE_BUY);
      const int side=buy?0:1;
      if(g_pending_post_activation_count[lane][side]<64)
      {
         const int slot=g_pending_post_activation_count[lane][side]++;
         g_pending_post_activation_time[lane][side][slot]=signal_time;
         g_pending_post_activation_entry[lane][side][slot]=activated_entry;
         g_pending_post_activation_pivot[lane][side][slot]=activated_entry;
         g_pending_post_activation_activation_msc[lane][side][slot]=GetTickCount64();
         g_pending_post_activation_eligible_sequence[lane][side][slot]=PendingPostActivationEligibleScheduleSequence(lane);
      }
      PendingRememberProcessedActivation(transaction.order);
      g_pending_activation_episode_active[lane][side]=true;
      g_pending_activation_episode_id[lane][side]=g_pending_activation_episode_next_id++;
      g_pending_activation_episode_source_time[lane][side]=signal_time;
      g_pending_activation_episode_source_entry[lane][side]=activated_entry;
      g_pending_activation_episode_live_ticket[lane][side]=(transaction.deal>0)?(ulong)HistoryDealGetInteger(transaction.deal,DEAL_POSITION_ID):0;
      g_pending_activation_episode_live_time[lane][side]=TimeCurrent();
      g_pending_activation_episode_live_entry[lane][side]=activated_entry;
      PendingAcceptCurrentConfirmation(lane,buy,signal_time);
      break;
   }
}
//+------------------------------------------------------------------+
//| End of optimized build                                            |
//+------------------------------------------------------------------+
