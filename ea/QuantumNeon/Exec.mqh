//+------------------------------------------------------------------+
//| Exec.mqh — Quantum Neon execution layer (v1.22 hardened live)    |
//| OrderSend / live OrderSendAsync wrappers, single-pass tick snap, |
//| EA-wide position cap, cumulative pending margin + binary-search, |
//| cached trade-session/CLOSEONLY & static specs, retcode circuit   |
//| breakers + live request rate guard, broker-agnostic weekend      |
//| cutoff, stops/freeze guards, crash-safe virtual SL/TP, O(1) ring.|
//+------------------------------------------------------------------+
#ifndef BL_EXEC_MQH
#define BL_EXEC_MQH

#define QN_MAGIC_SPAN     95       // reserved magic offset range [g_blMagic .. g_blMagic + 95]

long   g_blMagic         = 909;
int    g_blMaxSpreadPts  = 300;
int    g_blSlippage      = 50;
int    g_blDigits        = 2;
int    g_blLotDigits     = 2;
double g_blPoint         = 0.01;
double g_blLotStep       = 0.01;
double g_blLotMin        = 0.01;
double g_blLotMax        = 100.0;
double g_blTickSize      = 0.01;
double g_blTickValue     = 1.0;
uint   g_blFilling       = ORDER_FILLING_IOC;
bool   g_blExpSpecified  = false;
bool   g_blIsHedging     = true;
bool   g_blIsTester      = false;
bool   g_blIsVisual      = false;
bool   g_blSpecsReady    = false;
datetime g_blSpecsRetryAt = 0;
bool   g_blMarketGuard   = true;
bool   g_blFixedMode     = true;
double g_blFixedLot      = 0.01;
double g_blRiskPct       = 0.5;
bool   g_blAllowEntries  = true;
int    g_blMaxTotalPos   = 0;      // EA-wide total position cap (0 = unlimited)
bool   g_blAllowOverlap  = false;  // false = block same-side overlapping orders/positions at same price
double g_blMaxSameDirRiskPct = 0.0; // Max same-direction Open(non-BE)+Pending risk % (0 = off)
bool   g_blSameDirTrimDue    = false;
datetime g_blLastSameDirTrim = 0;

//--- Tester-only compliance & load audit telemetry (0 hot-tick overhead)
long   g_blTesterReqDayBkt            = -1;
int    g_blTesterReqDayCnt            = 0;
int    g_blTesterPeakReqDay           = 0;
int    g_blTesterTotalReqs            = 0;
int    g_blTesterMaxSimulPos          = 0;
int    g_blTesterMaxSimulOrd          = 0;
double g_blTesterPeakOpenSameDirPct   = 0.0;
double g_blTesterPeakCommitSameDirPct = 0.0;
int    g_blTesterOppHedgeEntries      = 0;
#define BL_MARGIN_USE     0.95     // max share of free margin orders may commit
#define BL_RC_LOCAL_INVALID_STOPS 900001   // internal: deterministic local geometry pre-check failed (not a server reply)
#define BL_LIVE_MAX_REQ_PER_MIN   45       // live non-urgent request ceiling per minute
#define BL_LIVE_MAX_REQ_PER_DAY   1800     // live non-urgent request ceiling per day (reserves 200+ for urgent exits)
datetime g_blLastMarginLog = 0;

uint      g_blLastRetcode   = 0;   // retcode of the last failed/attempted order request
datetime  g_blLastLogTime   = 0;
uint      g_blLastLogCode   = 0;

//--- live priority signals (read by UI deferral gate in OnTimer)
ulong     g_blLastOrderActUs = 0;
bool      g_blTradeImminent  = false;
bool      g_blTickBurst      = false; // set by tick-rate tracker; read by NewsFilter/MarginTrim/UI

//--- dynamic tick-parameter & stop/freeze level caches
datetime  g_blTickParamTime     = 0;
datetime  g_blLvlCheckTime      = 0;
double    g_blCachedMinStopDist = 0.0;
double    g_blCachedFreezeDist  = 0.0;

//--- cached trade-session intervals per server day + 1s trade-mode check
long                   g_blSessDayKey     = -1;
int                    g_blSessFrom[8];
int                    g_blSessTo[8];
int                    g_blSessCount      = 0;
datetime               g_blSessRetryAfter = 0;
datetime               g_blModeCheckTime  = 0;
ENUM_SYMBOL_TRADE_MODE g_blTradeMode      = SYMBOL_TRADE_MODE_FULL;
datetime               g_blLastTrimTime   = 0;
int                    g_blFriCutoffSec   = -1; // -1 uninit, 0 = 24/7 (no Friday cutoff), >0 = server seconds cutoff
int                    g_blFriCloseSec    = -1; // -1 uninit, 0 = 24/7, >0 = actual Friday session end in server seconds

//--- retcode circuit breakers & live request rate guard
datetime  g_blMarketClosedUntil = 0;
datetime  g_blRateLimitUntil    = 0;
int       g_blRateLimitStreak   = 0;
datetime  g_blRateLimitLastHit  = 0;
datetime  g_blConnCooldownUntil = 0;
datetime  g_blNoMoneyUntil      = 0;
datetime  g_blDisabledUntil     = 0;
long      g_blReqMinBucket      = -1;
int       g_blReqMinCount       = 0;
long      g_blReqDayBucket      = -1;
int       g_blReqDayCount       = 0;
datetime  g_blReqBudgetLogAt    = 0;

//--- single-pass per-tick position/order/risk snapshot (built once in OnTick, invalidated on any mutation)
struct SQnTickSnap
{
   bool     valid;
   bool     dirty;
   datetime now;
   ulong    nowUs;
   MqlTick  tick;
   bool     tickOk;
   bool     newsBlocked;

   int      ownPosTotal;
   int      ownPosBuy;
   int      ownPosSell;
   int      corePosCount;
   int      reaperPosCount;
   int      titanPosCount;
   int      ubsaPosCount;
   int      scPosCount;

   ulong    titanPosTk;
   int      titanPosDir;
   double   titanPosOpen;
   double   titanPosSl;
   double   titanPosTp;

   ulong    ubsaPosTk[3];
   int      ubsaPosDir[3];

   int      ownPendTotal;
   int      ownPendBuy;
   int      ownPendSell;
   int      reaperPendCount;
   int      ubsaPendCount;
   bool     pendReady;

   double   activeRiskR;
   bool     riskCapReached;
   bool     riskReady;
};

SQnTickSnap g_snap;

bool BL_IsOwnMagic(long magic)
{
   return (magic >= g_blMagic && magic <= g_blMagic + QN_MAGIC_SPAN);
}

void BL_SnapInvalidate()
{
   g_snap.dirty     = true;
   g_snap.pendReady = false;
}

void BL_SnapReset()
{
   ZeroMemory(g_snap);
   g_snap.valid = false;
   g_snap.dirty = true;
}

//--- virtual SL/TP slots (throttle micro-tightenings & protect inside stops/freeze)
#define BL_MAX_VIRT                64
#define BL_VIRT_PROMOTE_LIVE_US    350000UL // 350ms server-side SL promotion on Live (caps ~2-3 mod/s)
#define BL_VIRT_PROMOTE_TESTER_SEC 1        // 1 simulated second in Strategy Tester (deterministic)
ulong    g_virtTickets[BL_MAX_VIRT];
double   g_virtSL[BL_MAX_VIRT];
double   g_virtTP[BL_MAX_VIRT];
double   g_virtPersistSL[BL_MAX_VIRT];
double   g_virtPersistTP[BL_MAX_VIRT];
datetime g_virtLastMod[BL_MAX_VIRT];
ulong    g_virtLastModUs[BL_MAX_VIRT];
ulong    g_virtLastCloseTryUs[BL_MAX_VIRT];
bool     g_virtSlotDirty[BL_MAX_VIRT];
bool     g_virtPersistDirty = false;
ulong    g_virtDelQueue[BL_MAX_VIRT];
int      g_virtDelCount    = 0;
int      g_virtActiveCount = 0;
bool     g_virtRestored    = false;
datetime g_virtConnSince   = 0;
datetime g_virtLastSweep   = 0;

//--- small modify/delete-failure backoff in microseconds (150ms fast price-err live / 0 tester, 2s normal)
#define BL_MOD_FAIL_SLOTS 16
ulong    g_modFailTk[BL_MOD_FAIL_SLOTS];
ulong    g_modFailUs[BL_MOD_FAIL_SLOTS];
bool     g_modFailFast[BL_MOD_FAIL_SLOTS];
int      g_modFailPos = 0;

//--- close-failure backoff in microseconds (150ms urgent price-err / 500ms urgent / 1000ms normal)
#define BL_CLOSE_FAIL_SLOTS 32
ulong    g_closeFailTk[BL_CLOSE_FAIL_SLOTS];
ulong    g_closeFailUs[BL_CLOSE_FAIL_SLOTS];
bool     g_closeFailFast[BL_CLOSE_FAIL_SLOTS];
int      g_closeFailPos = 0;

//--- live async in-flight tables (non-blocking OrderSendAsync in live mode)
#define BL_ASYNC_SLOTS             32
#define BL_ASYNC_TIMEOUT_US        3000000UL // 3s hard timeout for pending stop/delete
#define BL_ASYNC_URGENT_TIMEOUT_US 1500000UL // 1.5s faster recovery for urgent close / SLTP modify
#define BL_URGENT_CLOSE_MAX_IMMED  3         // max immediate price-error retries inside OnTradeTransaction

struct SBlAsyncClose { ulong tk; uint reqId; ulong sentUs; bool urgent; int fastRetries; };
struct SBlAsyncMod   { ulong tk; uint reqId; double sl; double tp; double dir; bool deferOnFail; ulong sentUs; };
struct SBlAsyncDel   { ulong tk; uint reqId; ulong sentUs; };
struct SBlAsyncStop  { uint reqId; long magic; bool isBuy; double price; double sl; double vol; ulong sentUs; bool done; bool ok; uint retcode; ulong orderTk; };

SBlAsyncClose g_asyncClose[BL_ASYNC_SLOTS];
SBlAsyncMod   g_asyncMod[BL_ASYNC_SLOTS];
SBlAsyncDel   g_asyncDel[BL_ASYNC_SLOTS];
SBlAsyncStop  g_asyncStop[BL_ASYNC_SLOTS];

//--- O(1) open/closed-position price ring buffers (populated by OnTradeTransaction)
#define BL_CLOSED_RING 64
ulong  g_blOpenPosId[BL_CLOSED_RING];
double g_blOpenPx[BL_CLOSED_RING];
int    g_blOpenHead = 0;
ulong  g_blClosedPosId[BL_CLOSED_RING];
double g_blClosedExitPx[BL_CLOSED_RING];
int    g_blClosedHead = 0;

//--- forward declarations
bool   BL_DeleteOrder(ulong ticket, bool allowAsync = false);
bool   BL_ModifySLTP(ulong ticket, double slIn, double tpIn, bool skipVirtDefer = false, bool allowAsync = false, bool immediateBroker = false);
bool   BL_ClosePosition(ulong ticket, string comment = "", bool allowAsync = false, bool urgent = false, int fastRetry = 0);
void   BL_VirtClearOnRealModify(ulong ticket, double newSL, double newTP, double dir, bool allocIfMissing = true);
void   BL_VirtRestore();
void   BL_VirtFlushPersist();
void   BL_VirtSweepStalePersist(datetime now);
bool   BL_HasActiveVirt();
double BL_VirtGetSL(ulong ticket);
void   BL_ForceVirtSL(ulong ticket, double sl);
bool   BL_NearSessionBoundary(datetime now, int preCloseSec = 300, int postOpenSec = 300);
int    BL_FridayCutoffSec();
bool   BL_WeekendStatus(datetime now, bool &blockEntries, bool &flattenNow);
void   BL_RefreshStaticSpecs();
void   BL_RefreshFillingMode();
bool   BL_TradeCanManage(datetime now);
bool   BL_TradePermissionsOk(bool isEntry = true);
bool   BL_ReqBudgetOk(datetime now, bool urgentExit = false);
void   BL_CountRequest(datetime now);

//--- retcode helpers ------------------------------------------------
string BL_RetcodeName(uint rc)
{
   if(rc == BL_RC_LOCAL_INVALID_STOPS) return "LOCAL_INVALID_STOPS";
   switch(rc)
   {
      case TRADE_RETCODE_REQUOTE:              return "REQUOTE";
      case TRADE_RETCODE_REJECT:               return "REJECT";
      case TRADE_RETCODE_CANCEL:               return "CANCEL";
      case TRADE_RETCODE_PLACED:               return "PLACED";
      case TRADE_RETCODE_DONE:                 return "DONE";
      case TRADE_RETCODE_DONE_PARTIAL:         return "DONE_PARTIAL";
      case TRADE_RETCODE_TIMEOUT:              return "TIMEOUT";
      case TRADE_RETCODE_INVALID:              return "INVALID";
      case TRADE_RETCODE_INVALID_VOLUME:       return "INVALID_VOLUME";
      case TRADE_RETCODE_INVALID_PRICE:        return "INVALID_PRICE";
      case TRADE_RETCODE_INVALID_STOPS:        return "INVALID_STOPS";
      case TRADE_RETCODE_TRADE_DISABLED:       return "TRADE_DISABLED";
      case TRADE_RETCODE_MARKET_CLOSED:        return "MARKET_CLOSED";
      case TRADE_RETCODE_NO_MONEY:             return "NO_MONEY";
      case TRADE_RETCODE_PRICE_CHANGED:        return "PRICE_CHANGED";
      case TRADE_RETCODE_PRICE_OFF:            return "PRICE_OFF";
      case TRADE_RETCODE_INVALID_EXPIRATION:   return "INVALID_EXPIRATION";
      case TRADE_RETCODE_ORDER_CHANGED:        return "ORDER_CHANGED";
      case TRADE_RETCODE_TOO_MANY_REQUESTS:    return "TOO_MANY_REQUESTS";
      case TRADE_RETCODE_NO_CHANGES:           return "NO_CHANGES";
      case TRADE_RETCODE_SERVER_DISABLES_AT:   return "SERVER_DISABLES_AT";
      case TRADE_RETCODE_CLIENT_DISABLES_AT:   return "CLIENT_DISABLES_AT";
      case TRADE_RETCODE_LOCKED:               return "LOCKED";
      case TRADE_RETCODE_FROZEN:               return "FROZEN";
      case TRADE_RETCODE_INVALID_FILL:         return "INVALID_FILL";
      case TRADE_RETCODE_CONNECTION:           return "CONNECTION";
      case TRADE_RETCODE_LIMIT_ORDERS:         return "LIMIT_ORDERS";
      case TRADE_RETCODE_LIMIT_VOLUME:         return "LIMIT_VOLUME";
      case TRADE_RETCODE_POSITION_CLOSED:      return "POSITION_CLOSED";
      case TRADE_RETCODE_INVALID_CLOSE_VOLUME: return "INVALID_CLOSE_VOLUME";
      case TRADE_RETCODE_LIMIT_POSITIONS:      return "LIMIT_POSITIONS";
      case TRADE_RETCODE_REJECT_CANCEL:        return "REJECT_CANCEL";
      case TRADE_RETCODE_LONG_ONLY:            return "LONG_ONLY";
      case TRADE_RETCODE_SHORT_ONLY:           return "SHORT_ONLY";
      case TRADE_RETCODE_CLOSE_ONLY:           return "CLOSE_ONLY";
      case TRADE_RETCODE_FIFO_CLOSE:           return "FIFO_CLOSE";
      case TRADE_RETCODE_HEDGE_PROHIBITED:     return "HEDGE_PROHIBITED";
      case TRADE_RETCODE_INVALID_ORDER:        return "INVALID_ORDER";
      default:                                 return "ERR_" + IntegerToString((int)rc);
   }
}

// Temporary broker-side failures worth retrying on the next opportunity.
// TOO_MANY_REQUESTS (10024) is intentionally EXCLUDED so callers do not burn retry loops
// into a broker rate-limit ban (handled via global exponential cooldown in BL_NoteRetcode).
bool BL_IsTransientRetcode(uint rc)
{
   if(rc == TRADE_RETCODE_REQUOTE || rc == TRADE_RETCODE_PRICE_CHANGED ||
      rc == TRADE_RETCODE_PRICE_OFF || rc == TRADE_RETCODE_TIMEOUT ||
      rc == TRADE_RETCODE_CONNECTION ||
      rc == TRADE_RETCODE_LOCKED || rc == TRADE_RETCODE_FROZEN ||
      rc == TRADE_RETCODE_ORDER_CHANGED ||
      rc == TRADE_RETCODE_INVALID_PRICE || rc == TRADE_RETCODE_INVALID_STOPS) return true;
   return false;
}

// Retryable right now inside the same call (requote/price changed/off quotes).
bool BL_IsImmediateRetryRetcode(uint rc)
{
   return (rc == TRADE_RETCODE_REQUOTE || rc == TRADE_RETCODE_PRICE_CHANGED ||
           rc == TRADE_RETCODE_PRICE_OFF);
}

void BL_LogFail(string op, uint rc)
{
   datetime now = TimeCurrent();
   if(rc == g_blLastLogCode && (long)(now - g_blLastLogTime) < 60) return;
   g_blLastLogCode = rc;
   g_blLastLogTime = now;
   PrintFormat("QN EXEC fail op=%s retcode=%u(%s)", op, rc, BL_RetcodeName(rc));
}

void BL_NoteRetcode(uint rc)
{
   g_blLastRetcode = rc;
   datetime now = TimeCurrent();
   if(g_blMarketGuard && rc == TRADE_RETCODE_MARKET_CLOSED)
      g_blMarketClosedUntil = now + 60;
   else if(rc == TRADE_RETCODE_TOO_MANY_REQUESTS)
   {
      if(g_blRateLimitLastHit > 0 && (long)(now - g_blRateLimitLastHit) <= 300)
         g_blRateLimitStreak = MathMin(g_blRateLimitStreak + 1, 3);
      else
         g_blRateLimitStreak = 1;
      g_blRateLimitLastHit = now;
      int pauseSec = (g_blRateLimitStreak == 1) ? 15 : ((g_blRateLimitStreak == 2) ? 30 : 60);
      g_blRateLimitUntil = now + pauseSec;
   }
   else if(rc == TRADE_RETCODE_CONNECTION)
      g_blConnCooldownUntil = now + 5;
   else if(rc == TRADE_RETCODE_NO_MONEY)
      g_blNoMoneyUntil = now + 30;
   else if(rc == TRADE_RETCODE_TRADE_DISABLED || rc == TRADE_RETCODE_SERVER_DISABLES_AT ||
           rc == TRADE_RETCODE_CLIENT_DISABLES_AT)
      g_blDisabledUntil = now + 30;
   else if(rc == TRADE_RETCODE_INVALID_FILL)
   {
      uint f = g_blFilling;
      BL_RotateFillingMode(f);
   }
}

bool BL_InMarketClosedCooldown(datetime now)
{
   return (g_blMarketGuard && g_blMarketClosedUntil > 0 && now < g_blMarketClosedUntil);
}

bool BL_TradePermissionsOk(bool isEntry = true)
{
   if(!g_blIsTester && !TerminalInfoInteger(TERMINAL_CONNECTED))
   {
      g_blLastRetcode = TRADE_RETCODE_CONNECTION;
      return false;
   }
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
   {
      g_blLastRetcode = TRADE_RETCODE_CLIENT_DISABLES_AT;
      return false;
   }
   if(!AccountInfoInteger(ACCOUNT_TRADE_ALLOWED) || !AccountInfoInteger(ACCOUNT_TRADE_EXPERT))
   {
      g_blLastRetcode = TRADE_RETCODE_TRADE_DISABLED;
      return false;
   }
   datetime now = TimeCurrent();
   if(g_blConnCooldownUntil > 0 && now < g_blConnCooldownUntil)
   {
      g_blLastRetcode = TRADE_RETCODE_CONNECTION;
      return false;
   }
   if(isEntry)
   {
      if(g_blNoMoneyUntil > 0 && now < g_blNoMoneyUntil)
      {
         g_blLastRetcode = TRADE_RETCODE_NO_MONEY;
         return false;
      }
      if(g_blDisabledUntil > 0 && now < g_blDisabledUntil)
      {
         g_blLastRetcode = TRADE_RETCODE_TRADE_DISABLED;
         return false;
      }
   }
   return true;
}

bool BL_ReqBudgetOk(datetime now, bool urgentExit = false)
{
   if(g_blRateLimitUntil > 0 && now < g_blRateLimitUntil)
   {
      // Urgent exits wait at most 3s after a TOO_MANY_REQUESTS hit; non-urgent wait full backoff
      if(!urgentExit || (g_blRateLimitLastHit > 0 && (long)(now - g_blRateLimitLastHit) < 3))
      {
         g_blLastRetcode = TRADE_RETCODE_TOO_MANY_REQUESTS;
         return false;
      }
   }
   if(g_blIsTester || urgentExit) return true;
   long minBkt = (long)now / 60;
   if(minBkt != g_blReqMinBucket) { g_blReqMinBucket = minBkt; g_blReqMinCount = 0; }
   long dayBkt = (long)now / 86400;
   if(dayBkt != g_blReqDayBucket) { g_blReqDayBucket = dayBkt; g_blReqDayCount = 0; }
   if(g_blReqMinCount >= BL_LIVE_MAX_REQ_PER_MIN || g_blReqDayCount >= BL_LIVE_MAX_REQ_PER_DAY)
   {
      g_blLastRetcode = TRADE_RETCODE_TOO_MANY_REQUESTS;
      if(g_blReqBudgetLogAt == 0 || (long)(now - g_blReqBudgetLogAt) >= 300)
      {
         g_blReqBudgetLogAt = now;
         PrintFormat("QN EXEC live request budget pause (min=%d/%d day=%d/%d; urgent exits remain active)",
                     g_blReqMinCount, BL_LIVE_MAX_REQ_PER_MIN, g_blReqDayCount, BL_LIVE_MAX_REQ_PER_DAY);
      }
      return false;
   }
   return true;
}

void BL_CountRequest(datetime now)
{
   if(g_blIsTester)
   {
      g_blTesterTotalReqs++;
      long dBkt = (long)now / 86400L;
      if(dBkt != g_blTesterReqDayBkt) { g_blTesterReqDayBkt = dBkt; g_blTesterReqDayCnt = 0; }
      g_blTesterReqDayCnt++;
      if(g_blTesterReqDayCnt > g_blTesterPeakReqDay) g_blTesterPeakReqDay = g_blTesterReqDayCnt;
      return;
   }
   long minBkt = (long)now / 60;
   if(minBkt != g_blReqMinBucket) { g_blReqMinBucket = minBkt; g_blReqMinCount = 0; }
   long dayBkt = (long)now / 86400;
   if(dayBkt != g_blReqDayBucket) { g_blReqDayBucket = dayBkt; g_blReqDayCount = 0; }
   g_blReqMinCount++;
   g_blReqDayCount++;
}

bool BL_InModBackoff(ulong ticket, ulong nowUs)
{
   if(ticket == 0) return false;
   for(int i = 0; i < BL_MOD_FAIL_SLOTS; i++)
   {
      if(g_modFailTk[i] == ticket && g_modFailUs[i] != 0)
      {
         ulong minGapUs = g_modFailFast[i] ? (g_blIsTester ? 0UL : 150000UL) : 2000000UL;
         if(minGapUs > 0 && (nowUs - g_modFailUs[i]) < minGapUs) return true;
      }
   }
   return false;
}
void BL_RecordModFail(ulong ticket, ulong nowUs, bool isPriceErr = false)
{
   g_modFailTk[g_modFailPos]   = ticket;
   g_modFailUs[g_modFailPos]   = nowUs;
   g_modFailFast[g_modFailPos] = isPriceErr;
   g_modFailPos = (g_modFailPos + 1) % BL_MOD_FAIL_SLOTS;
}
void BL_ClearModFail(ulong ticket)
{
   for(int i = 0; i < BL_MOD_FAIL_SLOTS; i++)
      if(g_modFailTk[i] == ticket) { g_modFailTk[i] = 0; g_modFailUs[i] = 0; g_modFailFast[i] = false; }
}

bool BL_InCloseBackoff(ulong ticket, ulong nowUs, bool urgent)
{
   if(ticket == 0) return false;
   for(int i = 0; i < BL_CLOSE_FAIL_SLOTS; i++)
   {
      if(g_closeFailTk[i] == ticket && g_closeFailUs[i] != 0)
      {
         ulong minGapUs = urgent ? (g_closeFailFast[i] ? 150000UL : 500000UL) : 1000000UL;
         if((nowUs - g_closeFailUs[i]) < minGapUs) return true;
      }
   }
   return false;
}
void BL_RecordCloseFail(ulong ticket, ulong nowUs, bool isPriceErr = false)
{
   g_closeFailTk[g_closeFailPos]   = ticket;
   g_closeFailUs[g_closeFailPos]   = nowUs;
   g_closeFailFast[g_closeFailPos] = isPriceErr;
   g_closeFailPos = (g_closeFailPos + 1) % BL_CLOSE_FAIL_SLOTS;
}
void BL_ClearCloseFail(ulong ticket)
{
   for(int i = 0; i < BL_CLOSE_FAIL_SLOTS; i++)
      if(g_closeFailTk[i] == ticket) { g_closeFailTk[i] = 0; g_closeFailUs[i] = 0; g_closeFailFast[i] = false; }
}

//--- open/closed-deal O(1) ring buffer helpers ----------------------
void BL_RecordOpenDeal(ulong posId, double openPx)
{
   if(posId == 0 || openPx <= 0.0) return;
   g_blOpenPosId[g_blOpenHead] = posId;
   g_blOpenPx[g_blOpenHead]    = openPx;
   g_blOpenHead = (g_blOpenHead + 1) % BL_CLOSED_RING;
}

bool BL_LookupOpenPrice(ulong posId, double &openPxOut)
{
   openPxOut = 0.0;
   if(posId == 0) return false;
   for(int i = 0; i < BL_CLOSED_RING; i++)
   {
      int idx = (g_blOpenHead - 1 - i + BL_CLOSED_RING) % BL_CLOSED_RING;
      if(g_blOpenPosId[idx] == posId && g_blOpenPx[idx] > 0.0)
      {
         openPxOut = g_blOpenPx[idx];
         return true;
      }
   }
   return false;
}

void BL_RecordClosedDeal(ulong posId, double exitPx)
{
   if(posId == 0 || exitPx <= 0.0) return;
   g_blClosedPosId[g_blClosedHead]  = posId;
   g_blClosedExitPx[g_blClosedHead] = exitPx;
   g_blClosedHead = (g_blClosedHead + 1) % BL_CLOSED_RING;
}

bool BL_LookupClosedExit(ulong posId, double &exitPxOut)
{
   exitPxOut = 0.0;
   if(posId == 0) return false;
   for(int i = 0; i < BL_CLOSED_RING; i++)
   {
      int idx = (g_blClosedHead - 1 - i + BL_CLOSED_RING) % BL_CLOSED_RING;
      if(g_blClosedPosId[idx] == posId && g_blClosedExitPx[idx] > 0.0)
      {
         exitPxOut = g_blClosedExitPx[idx];
         return true;
      }
   }
   return false;
}

//--- async in-flight helpers ----------------------------------------
bool BL_IsAsyncCloseInFlight(ulong tk, ulong nowUs)
{
   for(int i = 0; i < BL_ASYNC_SLOTS; i++)
   {
      if(g_asyncClose[i].tk == 0) continue;
      if((nowUs - g_asyncClose[i].sentUs) >= BL_ASYNC_URGENT_TIMEOUT_US)
      {
         g_asyncClose[i].tk = 0; g_asyncClose[i].reqId = 0; g_asyncClose[i].sentUs = 0;
         g_asyncClose[i].urgent = false; g_asyncClose[i].fastRetries = 0;
         continue;
      }
      if(g_asyncClose[i].tk == tk) return true;
   }
   return false;
}

void BL_AddAsyncClose(ulong tk, uint reqId, ulong nowUs, bool urgent = false, int fastRetries = 0)
{
   int dst = -1;
   for(int i = 0; i < BL_ASYNC_SLOTS; i++)
   {
      if(g_asyncClose[i].tk == tk) { dst = i; break; }
      if(g_asyncClose[i].tk == 0 && dst < 0) dst = i;
   }
   if(dst < 0) dst = 0;
   g_asyncClose[dst].tk          = tk;
   g_asyncClose[dst].reqId       = reqId;
   g_asyncClose[dst].sentUs      = nowUs;
   g_asyncClose[dst].urgent      = urgent;
   g_asyncClose[dst].fastRetries = fastRetries;
}

void BL_ClearAsyncCloseByTicket(ulong tk)
{
   for(int i = 0; i < BL_ASYNC_SLOTS; i++)
      if(g_asyncClose[i].tk == tk)
      {
         g_asyncClose[i].tk = 0; g_asyncClose[i].reqId = 0; g_asyncClose[i].sentUs = 0;
         g_asyncClose[i].urgent = false; g_asyncClose[i].fastRetries = 0;
      }
}

bool BL_IsAsyncModInFlight(ulong tk, ulong nowUs)
{
   for(int i = 0; i < BL_ASYNC_SLOTS; i++)
   {
      if(g_asyncMod[i].tk == 0) continue;
      if((nowUs - g_asyncMod[i].sentUs) >= BL_ASYNC_URGENT_TIMEOUT_US)
      {
         g_asyncMod[i].tk = 0; g_asyncMod[i].reqId = 0; g_asyncMod[i].sentUs = 0;
         continue;
      }
      if(g_asyncMod[i].tk == tk) return true;
   }
   return false;
}

void BL_AddAsyncMod(ulong tk, uint reqId, double sl, double tp, double dir, bool deferOnFail, ulong nowUs)
{
   int dst = -1;
   for(int i = 0; i < BL_ASYNC_SLOTS; i++)
   {
      if(g_asyncMod[i].tk == tk) { dst = i; break; }
      if(g_asyncMod[i].tk == 0 && dst < 0) dst = i;
   }
   if(dst < 0) dst = 0;
   g_asyncMod[dst].tk          = tk;
   g_asyncMod[dst].reqId       = reqId;
   g_asyncMod[dst].sl          = sl;
   g_asyncMod[dst].tp          = tp;
   g_asyncMod[dst].dir         = dir;
   g_asyncMod[dst].deferOnFail = deferOnFail;
   g_asyncMod[dst].sentUs      = nowUs;
}

bool BL_IsAsyncDelInFlight(ulong tk, ulong nowUs)
{
   for(int i = 0; i < BL_ASYNC_SLOTS; i++)
   {
      if(g_asyncDel[i].tk == 0) continue;
      if((nowUs - g_asyncDel[i].sentUs) >= BL_ASYNC_TIMEOUT_US)
      {
         g_asyncDel[i].tk = 0; g_asyncDel[i].reqId = 0; g_asyncDel[i].sentUs = 0;
         continue;
      }
      if(g_asyncDel[i].tk == tk) return true;
   }
   return false;
}

void BL_AddAsyncDel(ulong tk, uint reqId, ulong nowUs)
{
   int dst = -1;
   for(int i = 0; i < BL_ASYNC_SLOTS; i++)
   {
      if(g_asyncDel[i].tk == tk) { dst = i; break; }
      if(g_asyncDel[i].tk == 0 && dst < 0) dst = i;
   }
   if(dst < 0) dst = 0;
   g_asyncDel[dst].tk     = tk;
   g_asyncDel[dst].reqId  = reqId;
   g_asyncDel[dst].sentUs = nowUs;
}

void BL_AddAsyncStop(uint reqId, long magic, bool isBuy, double price, double sl, double vol, ulong nowUs)
{
   int dst = -1;
   for(int i = 0; i < BL_ASYNC_SLOTS; i++)
   {
      if(g_asyncStop[i].reqId == reqId) { dst = i; break; }
      if(g_asyncStop[i].reqId == 0 && dst < 0) dst = i;
   }
   if(dst < 0) dst = 0;
   g_asyncStop[dst].reqId   = reqId;
   g_asyncStop[dst].magic   = magic;
   g_asyncStop[dst].isBuy   = isBuy;
   g_asyncStop[dst].price   = price;
   g_asyncStop[dst].sl      = sl;
   g_asyncStop[dst].vol     = vol;
   g_asyncStop[dst].sentUs  = nowUs;
   g_asyncStop[dst].done    = false;
   g_asyncStop[dst].ok      = false;
   g_asyncStop[dst].retcode = 0;
   g_asyncStop[dst].orderTk = 0;
}

void BL_ClearAsyncStop(uint reqId)
{
   if(reqId == 0) return;
   for(int i = 0; i < BL_ASYNC_SLOTS; i++)
      if(g_asyncStop[i].reqId == reqId) { g_asyncStop[i].reqId = 0; g_asyncStop[i].done = false; }
}

// Poll async pending-stop placement: 0 = in-flight, 1 = succeeded (orderOut), -1 = failed/timeout
int BL_PollAsyncStop(uint reqId, ulong &orderOut, uint &retcodeOut, ulong nowUs)
{
   orderOut = 0;
   retcodeOut = 0;
   if(reqId == 0) return -1;
   for(int i = 0; i < BL_ASYNC_SLOTS; i++)
   {
      if(g_asyncStop[i].reqId != reqId) continue;
      if(!g_asyncStop[i].done)
      {
         if((nowUs - g_asyncStop[i].sentUs) < BL_ASYNC_TIMEOUT_US) return 0;
         retcodeOut = TRADE_RETCODE_TIMEOUT;
         g_asyncStop[i].reqId = 0;
         return -1;
      }
      int res = g_asyncStop[i].ok ? 1 : -1;
      orderOut   = g_asyncStop[i].orderTk;
      retcodeOut = g_asyncStop[i].retcode;
      g_asyncStop[i].reqId = 0;
      return res;
   }
   retcodeOut = TRADE_RETCODE_TIMEOUT;
   return -1;
}

bool BL_HasAsyncInFlight(ulong nowUs)
{
   bool any = false;
   for(int i = 0; i < BL_ASYNC_SLOTS; i++)
   {
      if(g_asyncClose[i].tk != 0)
      {
         if((nowUs - g_asyncClose[i].sentUs) >= BL_ASYNC_URGENT_TIMEOUT_US)
            { g_asyncClose[i].tk = 0; g_asyncClose[i].reqId = 0; g_asyncClose[i].sentUs = 0; g_asyncClose[i].urgent = false; g_asyncClose[i].fastRetries = 0; }
         else any = true;
      }
      if(g_asyncMod[i].tk != 0)
      {
         if((nowUs - g_asyncMod[i].sentUs) >= BL_ASYNC_URGENT_TIMEOUT_US)
            { g_asyncMod[i].tk = 0; g_asyncMod[i].reqId = 0; g_asyncMod[i].sentUs = 0; }
         else any = true;
      }
      if(g_asyncDel[i].tk != 0)
      {
         if((nowUs - g_asyncDel[i].sentUs) >= BL_ASYNC_TIMEOUT_US)
            { g_asyncDel[i].tk = 0; g_asyncDel[i].reqId = 0; g_asyncDel[i].sentUs = 0; }
         else any = true;
      }
      if(g_asyncStop[i].reqId != 0 && !g_asyncStop[i].done)
      {
         if((nowUs - g_asyncStop[i].sentUs) >= BL_ASYNC_TIMEOUT_US)
         {
            g_asyncStop[i].done = true; g_asyncStop[i].ok = false;
            g_asyncStop[i].retcode = TRADE_RETCODE_TIMEOUT;
         }
         else any = true;
      }
   }
   return any;
}

//--- dynamic tick parameters & symbol-agnostic price rounding -------
bool BL_GetTickParams(double &tickSize, double &tickValLoss)
{
   datetime now = TimeCurrent();
   if(g_blTickSize <= 0.0 || g_blTickValue <= 0.0 || g_blTickParamTime == 0 || (long)(now - g_blTickParamTime) >= 60)
   {
      double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
      if(ts <= 0.0) ts = _Point;
      double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE_LOSS);
      if(tv <= 0.0) tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
      if(ts > 0.0) g_blTickSize = ts;
      if(tv > 0.0) g_blTickValue = tv;
      if(g_blTickSize > 0.0 && g_blTickValue > 0.0) g_blTickParamTime = now;
   }
   tickSize    = g_blTickSize;
   tickValLoss = g_blTickValue;
   return (tickSize > 0.0 && tickValLoss > 0.0);
}

double BL_NormPrice(double price)
{
   if(price <= 0.0) return 0.0;
   double ts = (g_blTickSize > 0.0) ? g_blTickSize : _Point;
   if(ts > 0.0) price = MathRound(price / ts) * ts;
   return NormalizeDouble(price, g_blDigits);
}

//--- EA-wide position & pending counts / cap (O(1) via g_snap when valid & clean) ---
int BL_AllPosCount(int dir = 0)
{
   if(g_snap.valid && !g_snap.dirty)
   {
      if(dir > 0) return g_snap.ownPosBuy;
      if(dir < 0) return g_snap.ownPosSell;
      return g_snap.ownPosTotal;
   }
   int cnt = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(!BL_IsOwnMagic(PositionGetInteger(POSITION_MAGIC))) continue;
      if(dir != 0)
      {
         bool isBuy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
         if((dir > 0) != isBuy) continue;
      }
      cnt++;
   }
   return cnt;
}

int BL_AllPendingCount(int dir = 0)
{
   if(g_snap.valid && !g_snap.dirty && g_snap.pendReady)
   {
      if(dir > 0) return g_snap.ownPendBuy;
      if(dir < 0) return g_snap.ownPendSell;
      return g_snap.ownPendTotal;
   }
   int cnt = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(!BL_IsOwnMagic(OrderGetInteger(ORDER_MAGIC))) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      bool isBuy  = (ot == ORDER_TYPE_BUY_STOP  || ot == ORDER_TYPE_BUY_LIMIT);
      bool isSell = (ot == ORDER_TYPE_SELL_STOP || ot == ORDER_TYPE_SELL_LIMIT);
      if(!isBuy && !isSell) continue;
      if(dir != 0 && ((dir > 0) != isBuy)) continue;
      cnt++;
   }
   for(int i = 0; i < BL_ASYNC_SLOTS; i++)
   {
      if(g_asyncStop[i].reqId == 0 || g_asyncStop[i].done) continue;
      if(dir != 0 && ((dir > 0) != g_asyncStop[i].isBuy)) continue;
      cnt++;
   }
   return cnt;
}

bool BL_TotalPosAllows(int pendingDir = 0)
{
   if(g_blMaxTotalPos <= 0) return true;
   int openCnt = BL_AllPosCount(0);
   if(openCnt >= g_blMaxTotalPos) return false;
   if(pendingDir != 0 && (openCnt + BL_AllPendingCount(pendingDir)) >= g_blMaxTotalPos)
      return false;
   return true;
}

void BL_RefreshFillingMode()
{
   long fm = SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE);
   if((fm & SYMBOL_FILLING_IOC) != 0) g_blFilling = ORDER_FILLING_IOC;
   else if((fm & SYMBOL_FILLING_FOK) != 0) g_blFilling = ORDER_FILLING_FOK;
   else g_blFilling = ORDER_FILLING_RETURN;
}

bool BL_RotateFillingMode(uint &fillInOut)
{
   long fm = SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE);
   uint order[3] = { ORDER_FILLING_IOC, ORDER_FILLING_FOK, ORDER_FILLING_RETURN };
   int cur = -1;
   for(int i = 0; i < 3; i++) if(order[i] == fillInOut) { cur = i; break; }
   for(int k = 1; k <= 2; k++)
   {
      uint cand = order[(cur + k) % 3];
      if(cand == ORDER_FILLING_IOC && (fm & SYMBOL_FILLING_IOC) == 0) continue;
      if(cand == ORDER_FILLING_FOK && (fm & SYMBOL_FILLING_FOK) == 0) continue;
      fillInOut = cand;
      g_blFilling = cand;
      return true;
   }
   return false;
}

void BL_RefreshStaticSpecs()
{
   int dig = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   if(dig >= 0) g_blDigits = dig;
   double pt = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   g_blPoint = (pt > 0.0) ? pt : _Point;
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(step > 0.0) g_blLotStep = step;
   double vmin = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   if(vmin > 0.0) g_blLotMin = vmin;
   double vmax = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   if(vmax > 0.0) g_blLotMax = vmax;
   // Dynamically derive lot decimals for any broker step (0.01, 0.001, 0.0001, 0.05, 1.0...)
   int ld = 0;
   double s = g_blLotStep;
   while(ld < 8 && s > 0.0 && MathAbs(s - MathRound(s)) > 1e-7) { s *= 10.0; ld++; }
   g_blLotDigits = ld;
   BL_RefreshFillingMode();
   g_blExpSpecified = ((SymbolInfoInteger(_Symbol, SYMBOL_EXPIRATION_MODE) & SYMBOL_EXPIRATION_SPECIFIED) != 0);
   g_blIsHedging    = ((ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE) == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING);
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(ts > 0.0) g_blTickSize = ts;
   else if(g_blTickSize <= 0.0) g_blTickSize = g_blPoint;
   double tvLoss = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE_LOSS);
   double tv = (tvLoss > 0.0) ? tvLoss : SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   if(tv > 0.0) { g_blTickValue = tv; g_blTickParamTime = TimeCurrent(); }
   g_blSpecsReady = (vmin > 0.0 && vmax > 0.0 && step > 0.0 && ts > 0.0);
}

void BL_ExecInit()
{
   g_blIsTester = (MQLInfoInteger(MQL_TESTER) != 0);
   g_blIsVisual = (MQLInfoInteger(MQL_VISUAL_MODE) != 0);
   g_blSpecsReady = false;
   g_blSpecsRetryAt = 0;
   g_blLotStep = 0.01; g_blLotMin = 0.01; g_blLotMax = 100.0;
   g_blTickSize = _Point; g_blTickValue = 0.0; g_blTickParamTime = 0;
   BL_RefreshStaticSpecs();

   g_blLastRetcode       = 0;
   g_blLastLogTime       = 0;
   g_blLastLogCode       = 0;
   g_blMarketClosedUntil = 0;
   g_blRateLimitUntil    = 0;
   g_blRateLimitStreak   = 0;
   g_blRateLimitLastHit  = 0;
   g_blConnCooldownUntil = 0;
   g_blNoMoneyUntil      = 0;
   g_blDisabledUntil     = 0;
   g_blReqMinBucket      = -1; g_blReqMinCount = 0;
   g_blReqDayBucket      = -1; g_blReqDayCount = 0;
   g_blReqBudgetLogAt    = 0;
   g_blLastMarginLog     = 0;
   g_blLastOrderActUs    = 0;
   g_blTradeImminent     = false;
   g_blTickBurst         = false;

   g_blLvlCheckTime      = 0;
   g_blCachedMinStopDist = 0.0;
   g_blCachedFreezeDist  = 0.0;
   g_blSessDayKey     = -1;
   g_blSessCount      = 0;
   g_blSessRetryAfter = 0;
   g_blModeCheckTime  = 0;
   g_blTradeMode      = SYMBOL_TRADE_MODE_FULL;
   g_blLastTrimTime   = 0;
   g_blSameDirTrimDue = false;
   g_blLastSameDirTrim = 0;
   g_blTesterReqDayBkt            = -1;
   g_blTesterReqDayCnt            = 0;
   g_blTesterPeakReqDay           = 0;
   g_blTesterTotalReqs            = 0;
   g_blTesterMaxSimulPos          = 0;
   g_blTesterMaxSimulOrd          = 0;
   g_blTesterPeakOpenSameDirPct   = 0.0;
   g_blTesterPeakCommitSameDirPct = 0.0;
   g_blTesterOppHedgeEntries      = 0;
   g_blFriCutoffSec   = -1;
   g_blFriCloseSec    = -1;
   BL_SnapReset();

   g_virtActiveCount  = 0;
   g_virtPersistDirty = false;
   g_virtDelCount     = 0;
   g_virtRestored     = g_blIsTester;
   g_virtConnSince    = 0;
   g_virtLastSweep    = 0;
   for(int i = 0; i < BL_MAX_VIRT; i++)
   {
      g_virtTickets[i] = 0; g_virtSL[i] = 0.0; g_virtTP[i] = 0.0;
      g_virtPersistSL[i] = 0.0; g_virtPersistTP[i] = 0.0;
      g_virtLastMod[i] = 0; g_virtLastModUs[i] = 0; g_virtLastCloseTryUs[i] = 0;
      g_virtSlotDirty[i] = false; g_virtDelQueue[i] = 0;
   }
   for(int i = 0; i < BL_MOD_FAIL_SLOTS; i++) { g_modFailTk[i] = 0; g_modFailUs[i] = 0; g_modFailFast[i] = false; }
   for(int i = 0; i < BL_CLOSE_FAIL_SLOTS; i++) { g_closeFailTk[i] = 0; g_closeFailUs[i] = 0; g_closeFailFast[i] = false; }
   g_modFailPos = 0; g_closeFailPos = 0;

   for(int i = 0; i < BL_ASYNC_SLOTS; i++)
   {
      g_asyncClose[i].tk = 0; g_asyncClose[i].reqId = 0; g_asyncClose[i].sentUs = 0;
      g_asyncClose[i].urgent = false; g_asyncClose[i].fastRetries = 0;
      g_asyncMod[i].tk   = 0; g_asyncMod[i].reqId   = 0; g_asyncMod[i].sentUs   = 0;
      g_asyncMod[i].sl   = 0.0; g_asyncMod[i].tp    = 0.0; g_asyncMod[i].dir    = 0.0;
      g_asyncMod[i].deferOnFail = false;
      g_asyncDel[i].tk   = 0; g_asyncDel[i].reqId   = 0; g_asyncDel[i].sentUs   = 0;
      g_asyncStop[i].reqId = 0; g_asyncStop[i].magic = 0; g_asyncStop[i].isBuy = false;
      g_asyncStop[i].price = 0.0; g_asyncStop[i].sl = 0.0; g_asyncStop[i].vol = 0.0; g_asyncStop[i].sentUs = 0;
      g_asyncStop[i].done = false; g_asyncStop[i].ok = false; g_asyncStop[i].retcode = 0; g_asyncStop[i].orderTk = 0;
   }
   for(int i = 0; i < BL_CLOSED_RING; i++)
   {
      g_blOpenPosId[i] = 0; g_blOpenPx[i] = 0.0;
      g_blClosedPosId[i] = 0; g_blClosedExitPx[i] = 0.0;
   }
   g_blOpenHead = 0; g_blClosedHead = 0;

   if(!g_virtRestored) BL_VirtRestore();
}

double BL_NormLot(double lots)
{
   if(!g_blSpecsReady) BL_RefreshStaticSpecs();
   if(g_blLotStep <= 0.0) return lots;
   lots = MathFloor(lots / g_blLotStep + 1e-9) * g_blLotStep;
   lots = NormalizeDouble(lots, g_blLotDigits);
   if(lots < g_blLotMin) return 0.0;
   if(g_blLotMax > 0.0 && lots > g_blLotMax) lots = g_blLotMax;
   return lots;
}

//--- cached trade-session check (0 SymbolInfoSessionTrade calls per tick)
bool BL_TradeSessionActive(datetime now)
{
   if(now != g_blModeCheckTime)
   {
      g_blModeCheckTime = now;
      g_blTradeMode = (ENUM_SYMBOL_TRADE_MODE)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE);
   }
   long dayKey = (long)now / 86400;
   if(dayKey != g_blSessDayKey)
   {
      if(g_blSessRetryAfter != 0 && now < g_blSessRetryAfter) return false;
      g_blSessCount = 0;
      MqlDateTime dt;
      TimeToStruct(now, dt);
      datetime sFrom = 0, sTo = 0;
      for(uint i = 0; i < 8; i++)
      {
         if(!SymbolInfoSessionTrade(_Symbol, (ENUM_DAY_OF_WEEK)dt.day_of_week, i, sFrom, sTo)) break;
         g_blSessFrom[g_blSessCount] = (int)sFrom;
         g_blSessTo[g_blSessCount]   = (int)sTo;
         g_blSessCount++;
      }
      // Do not lock an empty session for 24h on a weekday (transient startup symbol-sync gap)
      if(g_blSessCount == 0 && dt.day_of_week >= 1 && dt.day_of_week <= 5)
      {
         g_blSessDayKey     = -1;
         g_blSessRetryAfter = now + 15;
         return false;
      }
      g_blSessDayKey     = dayKey;
      g_blSessRetryAfter = 0;
   }
   int sec = (int)((long)now % 86400);
   for(int i = 0; i < g_blSessCount; i++)
      if(sec >= g_blSessFrom[i] && sec < g_blSessTo[i]) return true;
   return false;
}

bool BL_TradeSessionOpen(datetime now)
{
   if(!BL_TradeSessionActive(now)) return false;
   return (g_blTradeMode == SYMBOL_TRADE_MODE_FULL);
}

// Returns broker's latest trade-session end (server seconds-of-day) for today's server day (O(1) cached).
int BL_TodaySessionCloseSec(datetime now)
{
   BL_TradeSessionActive(now);
   int maxTo = 0;
   for(int i = 0; i < g_blSessCount; i++)
      if(g_blSessTo[i] > maxTo) maxTo = g_blSessTo[i];
   return maxTo;
}

// Allows exits, pending cancellation & SL/TP protection even when broker sets CLOSEONLY mode.
bool BL_TradeCanManage(datetime now)
{
   if(!BL_TradeSessionActive(now)) return false;
   return (g_blTradeMode != SYMBOL_TRADE_MODE_DISABLED);
}

// Broker-agnostic rollover boundary detector reusing cached daily SymbolInfoSessionTrade intervals.
// Returns false on continuous 24/7 symbols (e.g., Crypto [0..86400]); true near daily close/reopen.
bool BL_NearSessionBoundary(datetime now, int preCloseSec = 300, int postOpenSec = 300)
{
   if(!BL_TradeSessionOpen(now)) return true;
   if(g_blSessCount <= 0) return false;
   if(g_blSessCount == 1 && g_blSessFrom[0] == 0 && g_blSessTo[0] >= 86400) return false;
   int sec = (int)((long)now % 86400);
   bool hasDailyBreak = (g_blSessFrom[0] > 0 || g_blSessTo[g_blSessCount - 1] < 86340 || g_blSessCount > 1);
   if(!hasDailyBreak) return false;
   for(int i = 0; i < g_blSessCount; i++)
   {
      if(g_blSessFrom[i] > 0 && sec >= g_blSessFrom[i] && sec < g_blSessFrom[i] + postOpenSec)
         return true;
      if(g_blSessTo[i] < 86400 && sec >= g_blSessTo[i] - preCloseSec && sec <= g_blSessTo[i])
         return true;
   }
   return false;
}

// Broker-timezone & asset-class agnostic Friday cutoff in server seconds.
// Returns 0 on true 24/7 symbols (Saturday trading >= 12h, e.g. Crypto);
// otherwise returns <= 22:00 server time and at least 1h before actual Friday close (always >= 60).
int BL_FridayCutoffSec()
{
   if(g_blFriCutoffSec >= 0) return g_blFriCutoffSec;
   datetime sFrom = 0, sTo = 0;
   int satDur = 0;
   for(uint i = 0; i < 8; i++)
   {
      if(!SymbolInfoSessionTrade(_Symbol, SATURDAY, i, sFrom, sTo)) break;
      if(sTo > sFrom) satDur += (int)(sTo - sFrom);
   }
   if(satDur >= 12 * 3600)
   {
      g_blFriCutoffSec = 0;
      g_blFriCloseSec  = 0;
      return 0;
   }
   int maxFriTo = 0;
   for(uint i = 0; i < 8; i++)
   {
      if(!SymbolInfoSessionTrade(_Symbol, FRIDAY, i, sFrom, sTo)) break;
      if((int)sTo > maxFriTo) maxFriTo = (int)sTo;
   }
   if(maxFriTo <= 0) return 22 * 3600; // startup symbol-sync gap: do not cache yet
   g_blFriCloseSec = maxFriTo;
   int cutoff = MathMin(22 * 3600, maxFriTo - 3600);
   if(cutoff < 3600) cutoff = MathMax(60, maxFriTo - 1800);
   g_blFriCutoffSec = cutoff;
   return cutoff;
}

// Broker-agnostic Friday pre-close status for FTMO Standard weekend-holding compliance.
// Automatically returns (false, false) on 24/7 symbols (e.g. BTCUSD where Saturday trades >= 12h).
bool BL_WeekendStatus(datetime now, bool &blockEntries, bool &flattenNow)
{
   blockEntries = false;
   flattenNow   = false;
   if(g_blFriCloseSec < 0) BL_FridayCutoffSec();
   if(g_blFriCloseSec <= 0) return false; // 24/7 symbol or not yet synced
   // Fast O(1) day-of-week from Unix epoch (1970-01-01 = Thursday = 4; Friday = 5)
   int dow = (int)((((long)now / 86400L) + 4L) % 7L);
   if(dow != 5) return false;
   int sec = (int)((long)now % 86400L);
   int blockFrom   = MathMax(60, g_blFriCloseSec - 1800); // pause new entries 30 min before Friday close
   int flattenFrom = MathMax(60, g_blFriCloseSec - 900);  // flatten all positions/pendings 15 min before close
   if(sec >= blockFrom)   blockEntries = true;
   if(sec >= flattenFrom) flattenNow   = true;
   return blockEntries;
}

bool BL_SpreadOk()
{
   if(g_blMaxSpreadPts <= 0) return true;
   return (SymbolInfoInteger(_Symbol, SYMBOL_SPREAD) <= g_blMaxSpreadPts);
}

void BL_RefreshStopLevels(datetime now)
{
   if(now == g_blLvlCheckTime && g_blLvlCheckTime != 0) return;
   g_blLvlCheckTime = now;
   long slvl = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   long flvl = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL);
   g_blCachedMinStopDist = (slvl > 0) ? ((double)slvl * g_blPoint) : 0.0;
   g_blCachedFreezeDist  = (flvl > 0) ? ((double)flvl * g_blPoint) : 0.0;
}

double BL_MinStopDistance()
{
   BL_RefreshStopLevels(TimeCurrent());
   return g_blCachedMinStopDist;
}

double BL_FreezeDistance()
{
   BL_RefreshStopLevels(TimeCurrent());
   return g_blCachedFreezeDist;
}

// True when current server SL or TP is inside broker freeze distance (modifying would be rejected FROZEN).
bool BL_IsPositionFrozen(ulong ticket, const MqlTick &tk)
{
   double freezeDist = BL_FreezeDistance();
   if(freezeDist <= 0.0) return false;
   if(!PositionSelectByTicket(ticket)) return false;
   bool isBuy = ((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
   double mkt = isBuy ? tk.bid : tk.ask;
   if(mkt <= 0.0) return false;
   double sl = PositionGetDouble(POSITION_SL);
   double tp = PositionGetDouble(POSITION_TP);
   if(sl > 0.0 && MathAbs(mkt - sl) <= freezeDist) return true;
   if(tp > 0.0 && MathAbs(mkt - tp) <= freezeDist) return true;
   return false;
}

// Pending stop price must be on the far side of the market by the stops level.
bool BL_PendingStopPriceOk(bool isBuy, double price, const MqlTick &tk)
{
   if(tk.ask <= 0.0 || tk.bid <= 0.0) return false;
   double d = BL_MinStopDistance();
   if(isBuy)  return (price > tk.ask + d + 1e-9);
   return (price < tk.bid - d - 1e-9);
}

// Pending limit price must sit strictly on the passive side of the market by the stops level.
bool BL_PendingLimitPriceOk(bool isBuy, double price, const MqlTick &tk)
{
   if(tk.ask <= 0.0 || tk.bid <= 0.0) return false;
   double d = BL_MinStopDistance();
   if(isBuy)  return (price < tk.ask - d - 1e-9 && price < tk.bid);
   return (price > tk.bid + d + 1e-9 && price > tk.ask);
}

// SL/TP sanity relative to an entry price (pending order price or current market).
bool BL_ProtectionOk(bool isBuy, double entry, double sl, double tp, double minDist)
{
   if(entry <= 0.0) return false;
   if(sl > 0.0)
   {
      if(isBuy && !(sl <= entry - minDist + 1e-9 && sl < entry - 1e-9)) return false;
      if(!isBuy && !(sl >= entry + minDist - 1e-9 && sl > entry + 1e-9)) return false;
   }
   if(tp > 0.0)
   {
      if(isBuy && !(tp >= entry + minDist - 1e-9 && tp > entry + 1e-9)) return false;
      if(!isBuy && !(tp <= entry - minDist + 1e-9 && tp < entry - 1e-9)) return false;
   }
   return true;
}

// Symbol-agnostic default overlap tolerance (~$1.00 @ $2500 gold, ~$1.80 @ $4500 gold, ~4.4 pips @ EURUSD 1.10)
double BL_DefaultOverlapTol(double refPrice)
{
   double t = (refPrice > 0.0) ? (refPrice * 0.0004) : 1.0;
   return MathMax(10.0 * _Point, t);
}

// Shared same-side pending + open-position counter within tolerance of targetPrice.
int BL_CountSameSideNearPrice(bool isBuy, double targetPrice, double tol)
{
   int cnt = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong t = OrderGetTicket(i);
      if(t == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if(!BL_IsOwnMagic(OrderGetInteger(ORDER_MAGIC))) continue;
      ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if(isBuy) { if(ot != ORDER_TYPE_BUY_LIMIT && ot != ORDER_TYPE_BUY_STOP) continue; }
      else      { if(ot != ORDER_TYPE_SELL_LIMIT && ot != ORDER_TYPE_SELL_STOP) continue; }
      double op = OrderGetDouble(ORDER_PRICE_OPEN);
      if(op <= 0.0) op = OrderGetDouble(ORDER_PRICE_CURRENT);
      if(MathAbs(op - targetPrice) <= tol) cnt++;
   }
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(!BL_IsOwnMagic(PositionGetInteger(POSITION_MAGIC))) continue;
      ENUM_POSITION_TYPE pt = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      if((pt == POSITION_TYPE_BUY) != isBuy) continue;
      if(MathAbs(PositionGetDouble(POSITION_PRICE_OPEN) - targetPrice) <= tol) cnt++;
   }
   for(int i = 0; i < BL_ASYNC_SLOTS; i++)
   {
      if(g_asyncStop[i].reqId == 0 || g_asyncStop[i].done) continue;
      if(g_asyncStop[i].isBuy != isBuy) continue;
      if(MathAbs(g_asyncStop[i].price - targetPrice) <= tol) cnt++;
   }
   return cnt;
}

//--- cumulative margin already committed by resting same-side pending orders of this EA
double BL_SameSidePendingMargin(bool isBuy)
{
   ENUM_ORDER_TYPE calcType = isBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double sum = 0.0;
   int tot = OrdersTotal();
   for(int i = tot - 1; i >= 0; i--)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if(!BL_IsOwnMagic(OrderGetInteger(ORDER_MAGIC))) continue;
      ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      bool match = isBuy ? (ot == ORDER_TYPE_BUY_STOP || ot == ORDER_TYPE_BUY_LIMIT)
                         : (ot == ORDER_TYPE_SELL_STOP || ot == ORDER_TYPE_SELL_LIMIT);
      if(!match) continue;
      double vol = OrderGetDouble(ORDER_VOLUME_CURRENT);
      double pr  = OrderGetDouble(ORDER_PRICE_OPEN);
      if(pr <= 0.0) pr = OrderGetDouble(ORDER_PRICE_CURRENT);
      double m = 0.0;
      if(vol > 0.0 && pr > 0.0 && OrderCalcMargin(calcType, _Symbol, vol, pr, m) && m > 0.0)
         sum += m;
   }
   for(int i = 0; i < BL_ASYNC_SLOTS; i++)
   {
      if(g_asyncStop[i].reqId == 0 || g_asyncStop[i].done) continue;
      if(g_asyncStop[i].isBuy != isBuy) continue;
      double m = 0.0;
      if(g_asyncStop[i].vol > 0.0 && g_asyncStop[i].price > 0.0 &&
         OrderCalcMargin(calcType, _Symbol, g_asyncStop[i].vol, g_asyncStop[i].price, m) && m > 0.0)
         sum += m;
   }
   return sum;
}

//--- cumulative margin check: existing same-side pending + new order <= 95% free margin
bool BL_MoneyOk(bool isBuy, double lots, double price)
{
   ENUM_ORDER_TYPE ot = isBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double margin = 0.0;
   if(!OrderCalcMargin(ot, _Symbol, lots, price, margin)) return false;
   double freeMargin = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   double committed  = BL_SameSidePendingMargin(isBuy) + margin;
   return (committed <= freeMargin * BL_MARGIN_USE);
}

//--- largest volume <= lotsWanted fitting remaining free-margin budget (binary search, <=20 calls)
double BL_MarginCapLot(bool isBuy, double price, double lotsWanted)
{
   if(lotsWanted <= 0.0 || price <= 0.0 || g_blLotStep <= 0.0) return 0.0;
   double maxVol = (g_blLotMax > 0.0) ? g_blLotMax : lotsWanted;
   double lot = MathMin(lotsWanted, maxVol);
   lot = MathFloor(lot / g_blLotStep + 1e-9) * g_blLotStep;
   lot = NormalizeDouble(lot, g_blLotDigits);
   if(lot < g_blLotMin) lot = g_blLotMin;
   if(lot > maxVol) lot = maxVol;
   if(lot <= 0.0) return 0.0;

   ENUM_ORDER_TYPE ot = isBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double budget = AccountInfoDouble(ACCOUNT_MARGIN_FREE) * BL_MARGIN_USE - BL_SameSidePendingMargin(isBuy);
   if(budget <= 0.0) return 0.0;

   double margin = 0.0;
   if(!OrderCalcMargin(ot, _Symbol, lot, price, margin)) return 0.0;
   if(margin <= budget) return lot;
   if(margin <= 0.0) return 0.0;

   // Check minimum lot first
   double mMin = 0.0;
   if(!OrderCalcMargin(ot, _Symbol, g_blLotMin, price, mMin) || mMin > budget) return 0.0;

   // Fast proportional estimate
   double est = MathFloor((lot * (budget / margin)) / g_blLotStep + 1e-9) * g_blLotStep;
   est = NormalizeDouble(MathMax(g_blLotMin, MathMin(lot, est)), g_blLotDigits);
   double mEst = 0.0;
   double best = g_blLotMin;
   long loSteps = (long)MathRound(g_blLotMin / g_blLotStep);
   long hiSteps = (long)MathRound(lot / g_blLotStep) - 1;
   if(OrderCalcMargin(ot, _Symbol, est, price, mEst))
   {
      long estSteps = (long)MathRound(est / g_blLotStep);
      if(mEst <= budget) { best = est; loSteps = estSteps + 1; }
      else               { hiSteps = estSteps - 1; }
   }
   // Binary search over remaining step range (<= 20 iterations even for 1000+ lots)
   while(loSteps <= hiSteps)
   {
      long mid = loSteps + ((hiSteps - loSteps) / 2);
      double cand = NormalizeDouble((double)mid * g_blLotStep, g_blLotDigits);
      if(cand < g_blLotMin) { loSteps = mid + 1; continue; }
      double mMid = 0.0;
      if(OrderCalcMargin(ot, _Symbol, cand, price, mMid) && mMid <= budget)
      {
         best = cand;
         loSteps = mid + 1;
      }
      else
      {
         hiSteps = mid - 1;
      }
   }
   datetime now = TimeCurrent();
   if(g_blLastMarginLog == 0 || (long)(now - g_blLastMarginLog) >= 600)
   {
      g_blLastMarginLog = now;
      PrintFormat("QN RISK margin cap lots=%.2f (wanted lot=%.2f, price=%.2f, freeMargin=%.2f)",
                  best, lotsWanted, price, AccountInfoDouble(ACCOUNT_MARGIN_FREE));
   }
   return best;
}

//--- trim largest resting pending orders when same-side pending margin exceeds 95% free margin
void BL_TrimExcessPendingMargin(datetime now)
{
   if(OrdersTotal() <= 0) return;
   if(g_blLastTrimTime != 0 && (long)(now - g_blLastTrimTime) < 5) return;
   // Defer during imminent trades or tick bursts (30s anti-starvation ceiling)
   if((g_blTradeImminent || g_blTickBurst) && g_blLastTrimTime != 0 && (long)(now - g_blLastTrimTime) < 30) return;
   if(!BL_TradeCanManage(now) || BL_InMarketClosedCooldown(now)) return;
   g_blLastTrimTime = now;

   double marginCap = AccountInfoDouble(ACCOUNT_MARGIN_FREE) * BL_MARGIN_USE;
   for(int sidePass = 0; sidePass < 2; sidePass++)
   {
      bool isBuy = (sidePass == 0);
      ENUM_ORDER_TYPE calcType = isBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      for(int iter = 0; iter < 4; iter++)
      {
         double totalSideMargin = 0.0;
         double maxSingleMargin = 0.0;
         ulong  worstTicket = 0;
         for(int i = OrdersTotal() - 1; i >= 0; i--)
         {
            ulong tk = OrderGetTicket(i);
            if(tk == 0) continue;
            if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
            if(!BL_IsOwnMagic(OrderGetInteger(ORDER_MAGIC))) continue;
            ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
            bool match = isBuy ? (ot == ORDER_TYPE_BUY_LIMIT || ot == ORDER_TYPE_BUY_STOP)
                               : (ot == ORDER_TYPE_SELL_LIMIT || ot == ORDER_TYPE_SELL_STOP);
            if(!match) continue;
            double vol = OrderGetDouble(ORDER_VOLUME_CURRENT);
            double pr  = OrderGetDouble(ORDER_PRICE_OPEN);
            if(pr <= 0.0) pr = OrderGetDouble(ORDER_PRICE_CURRENT);
            double m = 0.0;
            if(vol > 0.0 && pr > 0.0 && OrderCalcMargin(calcType, _Symbol, vol, pr, m) && m > 0.0)
            {
               totalSideMargin += m;
               if(m > maxSingleMargin) { maxSingleMargin = m; worstTicket = tk; }
            }
         }
         if(worstTicket == 0 || marginCap >= totalSideMargin) break;
         BL_DeleteOrder(worstTicket, true);
         if(!g_blIsTester) break; // async delete queued; re-check next pass
      }
   }
}

//--- v1.26 hard same-direction Trade-Idea risk guard (Open non-BE+ + Pending <= g_blMaxSameDirRiskPct)
double BL_RiskBaseEquity()
{
   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   double eq  = AccountInfoDouble(ACCOUNT_EQUITY);
   double base = (bal > 0.0 && eq > 0.0) ? MathMin(bal, eq) : MathMax(bal, eq);
   return (base > 0.0) ? base : 0.0;
}

double BL_CalcOrderRiskPct(bool isBuy, double entry, double sl, double vol, double base)
{
   if(vol <= 0.0 || base <= 0.0 || entry <= 0.0) return 0.0;
   if(sl <= 0.0) return MathMax(g_blRiskPct, 1.0); // conservative fallback for unprotected order
   double downDist = isBuy ? (entry - sl) : (sl - entry);
   if(downDist <= 1e-9) return 0.0; // locked at BE+ or better -> zero downside risk
   double ts = 0.0, tv = 0.0;
   if(!BL_GetTickParams(ts, tv)) return MathMax(g_blRiskPct, 1.0);
   double riskUsd = vol * (downDist / ts) * tv;
   return 100.0 * riskUsd / base;
}

void BL_SameDirRiskBreakdown(bool isBuy, double base,
                             double &openRiskPct, double &pendRiskPct,
                             int &openCnt, int &pendCnt)
{
   openRiskPct = 0.0; pendRiskPct = 0.0; openCnt = 0; pendCnt = 0;
   if(base <= 0.0) return;

   int pTot = PositionsTotal();
   for(int i = pTot - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(!BL_IsOwnMagic(PositionGetInteger(POSITION_MAGIC))) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      bool posBuy = ((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      if(posBuy != isBuy) continue;
      openCnt++;
      double openPx = PositionGetDouble(POSITION_PRICE_OPEN);
      double sl     = PositionGetDouble(POSITION_SL);
      double vsl    = BL_VirtGetSL(tk);
      double effSl  = sl;
      if(vsl > 0.0 && (effSl <= 0.0 || (isBuy ? (vsl > effSl) : (vsl < effSl))))
         effSl = vsl;
      double vol = PositionGetDouble(POSITION_VOLUME);
      openRiskPct += BL_CalcOrderRiskPct(isBuy, openPx, effSl, vol, base);
   }

   int oTot = OrdersTotal();
   for(int i = oTot - 1; i >= 0; i--)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(!BL_IsOwnMagic(OrderGetInteger(ORDER_MAGIC))) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      bool match = isBuy ? (ot == ORDER_TYPE_BUY_STOP || ot == ORDER_TYPE_BUY_LIMIT)
                         : (ot == ORDER_TYPE_SELL_STOP || ot == ORDER_TYPE_SELL_LIMIT);
      if(!match) continue;
      pendCnt++;
      double op  = OrderGetDouble(ORDER_PRICE_OPEN);
      if(op <= 0.0) op = OrderGetDouble(ORDER_PRICE_CURRENT);
      double osl = OrderGetDouble(ORDER_SL);
      double vol = OrderGetDouble(ORDER_VOLUME_CURRENT);
      pendRiskPct += BL_CalcOrderRiskPct(isBuy, op, osl, vol, base);
   }

   for(int i = 0; i < BL_ASYNC_SLOTS; i++)
   {
      if(g_asyncStop[i].reqId == 0 || g_asyncStop[i].done) continue;
      if(g_asyncStop[i].isBuy != isBuy) continue;
      pendCnt++;
      pendRiskPct += BL_CalcOrderRiskPct(isBuy, g_asyncStop[i].price, g_asyncStop[i].sl, g_asyncStop[i].vol, base);
   }
}

bool BL_EnforceSameDirRisk(bool isBuy, double entry, double sl, double &lots)
{
   if(g_blMaxSameDirRiskPct <= 0.0) return true;
   if(lots <= 0.0) return false;
   double base = BL_RiskBaseEquity();
   if(base <= 0.0) return false;
   double openPct = 0.0, pendPct = 0.0;
   int oc = 0, pc = 0;
   BL_SameDirRiskBreakdown(isBuy, base, openPct, pendPct, oc, pc);
   double remaining = g_blMaxSameDirRiskPct - (openPct + pendPct);
   if(remaining <= 1e-6)
   {
      g_blLastRetcode = TRADE_RETCODE_REJECT;
      return false;
   }
   double reqRisk = BL_CalcOrderRiskPct(isBuy, entry, sl, lots, base);
   if(reqRisk <= remaining + 1e-9) return true;

   // Auto-trim lot to fit remaining directional risk budget (blocks dust < 25% of intended risk)
   if(sl <= 0.0)
   {
      g_blLastRetcode = TRADE_RETCODE_REJECT;
      return false;
   }
   double downDist = isBuy ? (entry - sl) : (sl - entry);
   if(downDist <= 1e-9) return true;
   double ts = 0.0, tv = 0.0;
   if(!BL_GetTickParams(ts, tv))
   {
      g_blLastRetcode = TRADE_RETCODE_REJECT;
      return false;
   }
   double lossPerLot = (downDist / ts) * tv;
   if(lossPerLot <= 0.0)
   {
      g_blLastRetcode = TRADE_RETCODE_REJECT;
      return false;
   }
   double maxMoney = base * remaining / 100.0;
   double trimmed = MathFloor((maxMoney / lossPerLot) / g_blLotStep + 1e-9) * g_blLotStep;
   trimmed = NormalizeDouble(trimmed, g_blLotDigits);
   if(trimmed < g_blLotMin)
   {
      g_blLastRetcode = TRADE_RETCODE_REJECT;
      return false;
   }
   double trimRisk = BL_CalcOrderRiskPct(isBuy, entry, sl, trimmed, base);
   if(trimRisk > remaining + 1e-6 || trimRisk < 0.25 * reqRisk)
   {
      g_blLastRetcode = TRADE_RETCODE_REJECT;
      return false;
   }
   lots = trimmed;
   return true;
}

void BL_TrimExcessSameDirRiskPendings(datetime now)
{
   if(g_blMaxSameDirRiskPct <= 0.0 || OrdersTotal() <= 0) return;
   if(!g_blSameDirTrimDue && g_blLastSameDirTrim != 0 && (long)(now - g_blLastSameDirTrim) < 5) return;
   if(!BL_TradeCanManage(now) || BL_InMarketClosedCooldown(now)) return;
   g_blSameDirTrimDue  = false;
   g_blLastSameDirTrim = now;

   double base = BL_RiskBaseEquity();
   if(base <= 0.0) return;
   MqlTick tk;
   if(g_snap.valid && !g_snap.dirty && g_snap.tickOk) tk = g_snap.tick;
   else if(!SymbolInfoTick(_Symbol, tk)) return;

   for(int sidePass = 0; sidePass < 2; sidePass++)
   {
      bool isBuy = (sidePass == 0);
      double mktPx = isBuy ? tk.ask : tk.bid;
      for(int iter = 0; iter < 8; iter++)
      {
         double openPct = 0.0, pendPct = 0.0;
         int oc = 0, pc = 0;
         BL_SameDirRiskBreakdown(isBuy, base, openPct, pendPct, oc, pc);
         if(pendPct <= 0.0 || (openPct + pendPct) <= g_blMaxSameDirRiskPct + 1e-6) break;

         ulong worstTk = 0;
         double maxDist = -1.0;
         for(int i = OrdersTotal() - 1; i >= 0; i--)
         {
            ulong otk = OrderGetTicket(i);
            if(otk == 0) continue;
            if(!BL_IsOwnMagic(OrderGetInteger(ORDER_MAGIC))) continue;
            if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
            ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
            bool match = isBuy ? (ot == ORDER_TYPE_BUY_STOP || ot == ORDER_TYPE_BUY_LIMIT)
                               : (ot == ORDER_TYPE_SELL_STOP || ot == ORDER_TYPE_SELL_LIMIT);
            if(!match) continue;
            double op = OrderGetDouble(ORDER_PRICE_OPEN);
            if(op <= 0.0) op = OrderGetDouble(ORDER_PRICE_CURRENT);
            double d = MathAbs(op - mktPx);
            if(d > maxDist) { maxDist = d; worstTk = otk; }
         }
         if(worstTk == 0) break;
         BL_DeleteOrder(worstTk, true);
         if(!g_blIsTester) break;
      }
   }
}

void BL_TesterSampleAudit(bool isFillIn)
{
   if(!g_blIsTester) return;
   double base = BL_RiskBaseEquity();
   if(base <= 0.0) return;
   double ob = 0.0, pb = 0.0, os = 0.0, ps = 0.0;
   int obc = 0, pbc = 0, osc = 0, psc = 0;
   BL_SameDirRiskBreakdown(true,  base, ob, pb, obc, pbc);
   BL_SameDirRiskBreakdown(false, base, os, ps, osc, psc);
   double maxOpen   = MathMax(ob, os);
   double maxCommit = MathMax(ob + pb, os + ps);
   if(maxOpen   > g_blTesterPeakOpenSameDirPct)   g_blTesterPeakOpenSameDirPct   = maxOpen;
   if(maxCommit > g_blTesterPeakCommitSameDirPct) g_blTesterPeakCommitSameDirPct = maxCommit;
   int simulPos = obc + osc;
   int simulOrd = simulPos + pbc + psc;
   if(simulPos > g_blTesterMaxSimulPos) g_blTesterMaxSimulPos = simulPos;
   if(simulOrd > g_blTesterMaxSimulOrd) g_blTesterMaxSimulOrd = simulOrd;
   if(isFillIn && obc > 0 && osc > 0) g_blTesterOppHedgeEntries++;
}

#include "NewsFilter.mqh"

//--- validate & build pending stop request (shared by sync BL_SendStop & live BL_SendStopAsync)
bool BL_PrepareStopRequest(bool isBuy, double lots, double price, double sl, double tp, long magic,
                           string comment, int expMinutes, double overlapTol, bool prechecked,
                           MqlTradeRequest &req)
{
   ZeroMemory(req);
   if(lots <= 0.0) return false;
   if(!g_blAllowEntries)
   {
      g_blLastRetcode = TRADE_RETCODE_TRADE_DISABLED;
      return false;
   }
   if(!BL_TradePermissionsOk(true)) return false;
   datetime now = TimeCurrent();
   if(!BL_ReqBudgetOk(now, false)) return false;
   if(BL_NewsBlocked(now))
   {
      g_blLastRetcode = TRADE_RETCODE_TRADE_DISABLED;
      return false;
   }
   if(!prechecked && !BL_TotalPosAllows(isBuy ? 1 : -1))
   {
      g_blLastRetcode = TRADE_RETCODE_LIMIT_POSITIONS;
      return false;
   }
   // Netting account guard: prevent multi-slot pending stops from merging into one blended position
   if(!g_blIsHedging && (BL_AllPosCount(isBuy ? 1 : -1) > 0 || BL_AllPendingCount(isBuy ? 1 : -1) > 0))
   {
      g_blLastRetcode = TRADE_RETCODE_LIMIT_POSITIONS;
      return false;
   }
   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk)) return false;
   double normPx = BL_NormPrice(price);
   if(!prechecked && !g_blAllowOverlap)
   {
      double oTol = (overlapTol > 0.0) ? overlapTol : BL_DefaultOverlapTol(normPx);
      if(BL_CountSameSideNearPrice(isBuy, normPx, oTol) >= 1)
      {
         g_blLastRetcode = TRADE_RETCODE_REJECT;
         return false;
      }
   }
   double normSl = (sl > 0.0) ? BL_NormPrice(sl) : 0.0;
   double normTp = (tp > 0.0) ? BL_NormPrice(tp) : 0.0;
   if(!BL_PendingStopPriceOk(isBuy, normPx, tk))
   {
      g_blLastRetcode = TRADE_RETCODE_INVALID_STOPS;
      return false;
   }
   if(!BL_ProtectionOk(isBuy, normPx, normSl, normTp, BL_MinStopDistance()))
   {
      // Geometry is deterministic (entry/SL/TP vs min stop distance, independent of live price)
      g_blLastRetcode = BL_RC_LOCAL_INVALID_STOPS;
      return false;
   }
   int maxOrd = (int)AccountInfoInteger(ACCOUNT_LIMIT_ORDERS);
   if(maxOrd > 0 && (OrdersTotal() + PositionsTotal()) >= maxOrd)
   {
      g_blLastRetcode = TRADE_RETCODE_LIMIT_ORDERS;
      return false;
   }
   if(!BL_EnforceSameDirRisk(isBuy, normPx, normSl, lots))
      return false;
   req.action       = TRADE_ACTION_PENDING;
   req.symbol       = _Symbol;
   req.volume       = lots;
   req.type         = isBuy ? ORDER_TYPE_BUY_STOP : ORDER_TYPE_SELL_STOP;
   req.price        = normPx;
   req.sl           = normSl;
   req.tp           = normTp;
   req.magic        = magic;
   req.comment      = comment;
   req.deviation    = (uint)MathMax(0, g_blSlippage);
   req.type_filling = (ENUM_ORDER_TYPE_FILLING)g_blFilling;
   if(expMinutes > 0 && g_blExpSpecified)
   {
      req.type_time  = ORDER_TIME_SPECIFIED;
      req.expiration = (datetime)((long)TimeCurrent() + (long)MathMax(expMinutes, 15) * 60);
   }
   else
      req.type_time  = ORDER_TIME_GTC;
   return true;
}

//--- place pending stop order (synchronous)
bool BL_SendStop(bool isBuy, double lots, double price, double sl, double tp, long magic,
                 string comment, int expMinutes, ulong &orderOut, double overlapTol = 0.0,
                 bool prechecked = false)
{
   orderOut = 0;
   MqlTradeRequest req;
   MqlTradeResult  res;
   ZeroMemory(res);
   if(!BL_PrepareStopRequest(isBuy, lots, price, sl, tp, magic, comment, expMinutes, overlapTol, prechecked, req))
      return false;
   g_blLastOrderActUs = GetMicrosecondCount();
   BL_CountRequest(TimeCurrent());
   bool ok = OrderSend(req, res);
   if(!ok && res.retcode == TRADE_RETCODE_INVALID_FILL)
   {
      uint fillTry = (uint)req.type_filling;
      if(BL_RotateFillingMode(fillTry))
      {
         req.type_filling = (ENUM_ORDER_TYPE_FILLING)fillTry;
         ZeroMemory(res);
         BL_CountRequest(TimeCurrent());
         ok = OrderSend(req, res);
      }
   }
   if(ok && (res.retcode == TRADE_RETCODE_DONE || res.retcode == TRADE_RETCODE_PLACED || res.retcode == TRADE_RETCODE_DONE_PARTIAL))
   {
      g_blLastRetcode = res.retcode;
      orderOut = res.order;
      BL_SnapInvalidate();
      BL_TesterSampleAudit(false);
      return true;
   }
   g_blLastRetcode = res.retcode;
   BL_NoteRetcode(res.retcode);
   BL_LogFail("stop", res.retcode);
   return false;
}

//--- place pending stop order (non-blocking OrderSendAsync in live; deterministic sync in Tester)
bool BL_SendStopAsync(bool isBuy, double lots, double price, double sl, double tp, long magic,
                      string comment, int expMinutes, ulong &orderOut, uint &reqIdOut,
                      double overlapTol = 0.0, bool prechecked = false)
{
   orderOut = 0;
   reqIdOut = 0;
   if(g_blIsTester)
      return BL_SendStop(isBuy, lots, price, sl, tp, magic, comment, expMinutes, orderOut, overlapTol, prechecked);
   MqlTradeRequest req;
   MqlTradeResult  res;
   ZeroMemory(res);
   if(!BL_PrepareStopRequest(isBuy, lots, price, sl, tp, magic, comment, expMinutes, overlapTol, prechecked, req))
      return false;
   ulong nowUs = GetMicrosecondCount();
   g_blLastOrderActUs = nowUs;
   BL_CountRequest(TimeCurrent());
   bool ok = OrderSendAsync(req, res);
   if(ok && (res.retcode == TRADE_RETCODE_PLACED || res.retcode == TRADE_RETCODE_DONE))
   {
      g_blLastRetcode = res.retcode;
      reqIdOut = res.request_id;
      BL_AddAsyncStop(reqIdOut, magic, isBuy, req.price, req.sl, req.volume, nowUs);
      BL_SnapInvalidate();
      return true;
   }
   g_blLastRetcode = res.retcode;
   BL_NoteRetcode(res.retcode);
   BL_LogFail("stop_async", res.retcode);
   return false;
}

//--- validate & build pending limit request (mirrors BL_PrepareStopRequest with passive-side price check)
bool BL_PrepareLimitRequest(bool isBuy, double lots, double price, double sl, double tp, long magic,
                            string comment, int expMinutes, double overlapTol, bool prechecked,
                            MqlTradeRequest &req)
{
   ZeroMemory(req);
   if(lots <= 0.0) return false;
   if(!g_blAllowEntries)
   {
      g_blLastRetcode = TRADE_RETCODE_TRADE_DISABLED;
      return false;
   }
   if(!BL_TradePermissionsOk(true)) return false;
   datetime now = TimeCurrent();
   if(!BL_ReqBudgetOk(now, false)) return false;
   if(BL_NewsBlocked(now))
   {
      g_blLastRetcode = TRADE_RETCODE_TRADE_DISABLED;
      return false;
   }
   if(!prechecked && !BL_TotalPosAllows(isBuy ? 1 : -1))
   {
      g_blLastRetcode = TRADE_RETCODE_LIMIT_POSITIONS;
      return false;
   }
   if(!g_blIsHedging && (BL_AllPosCount(isBuy ? 1 : -1) > 0 || BL_AllPendingCount(isBuy ? 1 : -1) > 0))
   {
      g_blLastRetcode = TRADE_RETCODE_LIMIT_POSITIONS;
      return false;
   }
   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk)) return false;
   double normPx = BL_NormPrice(price);
   if(!prechecked && !g_blAllowOverlap)
   {
      double oTol = (overlapTol > 0.0) ? overlapTol : BL_DefaultOverlapTol(normPx);
      if(BL_CountSameSideNearPrice(isBuy, normPx, oTol) >= 1)
      {
         g_blLastRetcode = TRADE_RETCODE_REJECT;
         return false;
      }
   }
   double normSl = (sl > 0.0) ? BL_NormPrice(sl) : 0.0;
   double normTp = (tp > 0.0) ? BL_NormPrice(tp) : 0.0;
   if(!BL_PendingLimitPriceOk(isBuy, normPx, tk))
   {
      g_blLastRetcode = TRADE_RETCODE_INVALID_STOPS;
      return false;
   }
   if(!BL_ProtectionOk(isBuy, normPx, normSl, normTp, BL_MinStopDistance()))
   {
      g_blLastRetcode = BL_RC_LOCAL_INVALID_STOPS;
      return false;
   }
   int maxOrd = (int)AccountInfoInteger(ACCOUNT_LIMIT_ORDERS);
   if(maxOrd > 0 && (OrdersTotal() + PositionsTotal()) >= maxOrd)
   {
      g_blLastRetcode = TRADE_RETCODE_LIMIT_ORDERS;
      return false;
   }
   if(!BL_EnforceSameDirRisk(isBuy, normPx, normSl, lots))
      return false;
   req.action       = TRADE_ACTION_PENDING;
   req.symbol       = _Symbol;
   req.volume       = lots;
   req.type         = isBuy ? ORDER_TYPE_BUY_LIMIT : ORDER_TYPE_SELL_LIMIT;
   req.price        = normPx;
   req.sl           = normSl;
   req.tp           = normTp;
   req.magic        = magic;
   req.comment      = comment;
   req.deviation    = (uint)MathMax(0, g_blSlippage);
   req.type_filling = (ENUM_ORDER_TYPE_FILLING)g_blFilling;
   if(expMinutes > 0 && g_blExpSpecified)
   {
      req.type_time  = ORDER_TIME_SPECIFIED;
      req.expiration = (datetime)((long)TimeCurrent() + (long)MathMax(expMinutes, 15) * 60);
   }
   else
      req.type_time  = ORDER_TIME_GTC;
   return true;
}

//--- place pending limit order (synchronous)
bool BL_SendLimit(bool isBuy, double lots, double price, double sl, double tp, long magic,
                  string comment, int expMinutes, ulong &orderOut, double overlapTol = 0.0,
                  bool prechecked = false)
{
   orderOut = 0;
   MqlTradeRequest req;
   MqlTradeResult  res;
   ZeroMemory(res);
   if(!BL_PrepareLimitRequest(isBuy, lots, price, sl, tp, magic, comment, expMinutes, overlapTol, prechecked, req))
      return false;
   g_blLastOrderActUs = GetMicrosecondCount();
   BL_CountRequest(TimeCurrent());
   bool ok = OrderSend(req, res);
   if(!ok && res.retcode == TRADE_RETCODE_INVALID_FILL)
   {
      uint fillTry = (uint)req.type_filling;
      if(BL_RotateFillingMode(fillTry))
      {
         req.type_filling = (ENUM_ORDER_TYPE_FILLING)fillTry;
         ZeroMemory(res);
         BL_CountRequest(TimeCurrent());
         ok = OrderSend(req, res);
      }
   }
   if(ok && (res.retcode == TRADE_RETCODE_DONE || res.retcode == TRADE_RETCODE_PLACED || res.retcode == TRADE_RETCODE_DONE_PARTIAL))
   {
      g_blLastRetcode = res.retcode;
      orderOut = res.order;
      BL_SnapInvalidate();
      BL_TesterSampleAudit(false);
      return true;
   }
   g_blLastRetcode = res.retcode;
   BL_NoteRetcode(res.retcode);
   BL_LogFail("limit", res.retcode);
   return false;
}

//--- place market order (one immediate re-quote retry on transient failure)
bool BL_SendMarket(bool isBuy, double lots, double sl, double tp, long magic, string comment,
                   ulong &posOut, bool bypassOverlap = false, double overlapTol = 0.0)
{
   posOut = 0;
   if(lots <= 0.0) return false;
   if(!g_blAllowEntries)
   {
      g_blLastRetcode = TRADE_RETCODE_TRADE_DISABLED;
      return false;
   }
   if(!BL_TradePermissionsOk(true)) return false;
   datetime now = TimeCurrent();
   if(!BL_ReqBudgetOk(now, false)) return false;
   if(BL_NewsBlocked(now))
   {
      g_blLastRetcode = TRADE_RETCODE_TRADE_DISABLED;
      return false;
   }
   if(!BL_TotalPosAllows(0))
   {
      g_blLastRetcode = TRADE_RETCODE_LIMIT_POSITIONS;
      return false;
   }
   if(!g_blIsHedging && !bypassOverlap && BL_AllPosCount(isBuy ? 1 : -1) > 0)
   {
      g_blLastRetcode = TRADE_RETCODE_LIMIT_POSITIONS;
      return false;
   }
   double minDist = BL_MinStopDistance();
   double normSl = (sl > 0.0) ? BL_NormPrice(sl) : 0.0;
   double normTp = (tp > 0.0) ? BL_NormPrice(tp) : 0.0;
   for(int attempt = 1; attempt <= 2; attempt++)
   {
      MqlTick tk;
      if(!SymbolInfoTick(_Symbol, tk)) return false;
      double price = isBuy ? tk.ask : tk.bid;
      if(price <= 0.0) return false;
      if(!g_blAllowOverlap && !bypassOverlap)
      {
         double oTol = (overlapTol > 0.0) ? overlapTol : BL_DefaultOverlapTol(price);
         if(BL_CountSameSideNearPrice(isBuy, price, oTol) >= 1)
         {
            g_blLastRetcode = TRADE_RETCODE_REJECT;
            return false;
         }
      }
      if(!BL_ProtectionOk(isBuy, price, normSl, normTp, minDist))
      {
         g_blLastRetcode = TRADE_RETCODE_INVALID_STOPS;
         return false;
      }
      double sendLots = lots;
      if(!BL_EnforceSameDirRisk(isBuy, price, normSl, sendLots))
         return false;
      MqlTradeRequest req;
      MqlTradeResult  res;
      ZeroMemory(req);
      ZeroMemory(res);
      req.action       = TRADE_ACTION_DEAL;
      req.symbol       = _Symbol;
      req.volume       = sendLots;
      req.type         = isBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      req.price        = price;
      req.sl           = normSl;
      req.tp           = normTp;
      req.magic        = magic;
      req.comment      = comment;
      req.deviation    = (uint)MathMax(0, g_blSlippage);
      req.type_filling = (ENUM_ORDER_TYPE_FILLING)g_blFilling;
      g_blLastOrderActUs = GetMicrosecondCount();
      BL_CountRequest(TimeCurrent());
      bool ok = OrderSend(req, res);
      if(!ok && res.retcode == TRADE_RETCODE_INVALID_FILL)
      {
         uint fillTry = (uint)req.type_filling;
         if(BL_RotateFillingMode(fillTry))
         {
            req.type_filling = (ENUM_ORDER_TYPE_FILLING)fillTry;
            ZeroMemory(res);
            BL_CountRequest(TimeCurrent());
            ok = OrderSend(req, res);
         }
      }
      if(ok && (res.retcode == TRADE_RETCODE_DONE || res.retcode == TRADE_RETCODE_DONE_PARTIAL))
      {
         g_blLastRetcode = res.retcode;
         posOut = res.order;
         BL_SnapInvalidate();
         BL_TesterSampleAudit(false);
         return true;
      }
      g_blLastRetcode = res.retcode;
      BL_NoteRetcode(res.retcode);
      if(attempt < 2 && BL_IsImmediateRetryRetcode(res.retcode)) continue;
      BL_LogFail("market", res.retcode);
      return false;
   }
   return false;
}

bool BL_DeleteOrder(ulong ticket, bool allowAsync = false)
{
   if(ticket == 0) return false;
   ulong nowUs = GetMicrosecondCount();
   if(BL_InModBackoff(ticket, nowUs)) return false;
   if(!OrderSelect(ticket)) return true;   // already gone (filled / expired / deleted)
   if(!BL_TradePermissionsOk(false)) return false;
   datetime now = TimeCurrent();
   if(!BL_ReqBudgetOk(now, true)) return false;
   bool liveAsync = (allowAsync && !g_blIsTester);
   if(liveAsync && BL_IsAsyncDelInFlight(ticket, nowUs)) return false;

   MqlTradeRequest req;
   MqlTradeResult  res;
   ZeroMemory(req);
   ZeroMemory(res);
   req.action = TRADE_ACTION_REMOVE;
   req.order  = ticket;
   g_blLastOrderActUs = nowUs;
   BL_CountRequest(now);

   if(liveAsync)
   {
      bool ok = OrderSendAsync(req, res);
      if(ok && (res.retcode == TRADE_RETCODE_PLACED || res.retcode == TRADE_RETCODE_DONE))
      {
         BL_AddAsyncDel(ticket, res.request_id, nowUs);
         g_blLastRetcode = res.retcode;
         BL_SnapInvalidate();
         return false; // queued async; caller observes !OrderSelect(ticket) on next tick
      }
      if(!OrderSelect(ticket))
      {
         BL_ClearModFail(ticket);
         BL_SnapInvalidate();
         return true;
      }
      g_blLastRetcode = res.retcode;
      BL_RecordModFail(ticket, nowUs, BL_IsImmediateRetryRetcode(res.retcode));
      BL_NoteRetcode(res.retcode);
      BL_LogFail("remove_async", res.retcode);
      return false;
   }

   bool ok = OrderSend(req, res);
   if(ok && (res.retcode == TRADE_RETCODE_DONE || res.retcode == TRADE_RETCODE_PLACED))
   {
      BL_ClearModFail(ticket);
      g_blLastRetcode = res.retcode;
      BL_SnapInvalidate();
      return true;
   }
   // If order filled/expired during execution delay (e.g. 10013 INVALID), treat cleanly without false error
   if(!OrderSelect(ticket))
   {
      BL_ClearModFail(ticket);
      BL_SnapInvalidate();
      return true;
   }
   g_blLastRetcode = res.retcode;
   BL_RecordModFail(ticket, nowUs, BL_IsImmediateRetryRetcode(res.retcode));
   BL_NoteRetcode(res.retcode);
   BL_LogFail("remove", res.retcode);
   return false;
}

//--- virtual SL/TP helpers (price-scaled step + live persistence) ---
double BL_VirtMinStep(double refPrice)
{
   double s = (refPrice > 0.0) ? (refPrice * 0.00012) : 0.3;
   return MathMax(3.0 * _Point, s);
}

bool BL_HasActiveVirt()
{
   if(g_virtActiveCount <= 0) return false;
   for(int i = 0; i < BL_MAX_VIRT; i++)
      if(g_virtTickets[i] != 0 && (g_virtSL[i] > 0.0 || g_virtTP[i] > 0.0)) return true;
   return false;
}

string BL_VirtSlKey(ulong tk) { return StringFormat("QN_VSL_%I64u", tk); }
string BL_VirtTpKey(ulong tk) { return StringFormat("QN_VTP_%I64u", tk); }

void BL_VirtPersist(ulong tk, double sl, double tp, int slot = -1)
{
   if(tk == 0 || MQLInfoInteger(MQL_TESTER)) return;
   if(slot < 0)
   {
      for(int i = 0; i < BL_MAX_VIRT; i++)
         if(g_virtTickets[i] == tk) { slot = i; break; }
   }
   double minDelta = MathMax(5.0 * _Point, 0.25 * BL_VirtMinStep(sl > 0.0 ? sl : tp));
   bool doSl = true, doTp = true;
   if(slot >= 0 && slot < BL_MAX_VIRT)
   {
      if(sl > 0.0 && g_virtPersistSL[slot] > 0.0 && MathAbs(sl - g_virtPersistSL[slot]) < minDelta) doSl = false;
      if(sl <= 0.0 && g_virtPersistSL[slot] <= 0.0) doSl = false;
      if(tp > 0.0 && g_virtPersistTP[slot] > 0.0 && MathAbs(tp - g_virtPersistTP[slot]) < minDelta) doTp = false;
      if(tp <= 0.0 && g_virtPersistTP[slot] <= 0.0) doTp = false;
   }
   if(doSl)
   {
      string kSl = BL_VirtSlKey(tk);
      if(sl > 0.0) GlobalVariableSet(kSl, sl);
      else if(GlobalVariableCheck(kSl)) GlobalVariableDel(kSl);
      if(slot >= 0 && slot < BL_MAX_VIRT) g_virtPersistSL[slot] = sl;
   }
   if(doTp)
   {
      string kTp = BL_VirtTpKey(tk);
      if(tp > 0.0) GlobalVariableSet(kTp, tp);
      else if(GlobalVariableCheck(kTp)) GlobalVariableDel(kTp);
      if(slot >= 0 && slot < BL_MAX_VIRT) g_virtPersistTP[slot] = tp;
   }
}

void BL_VirtClearPersist(ulong tk)
{
   if(tk == 0 || MQLInfoInteger(MQL_TESTER)) return;
   string kSl = BL_VirtSlKey(tk);
   string kTp = BL_VirtTpKey(tk);
   if(GlobalVariableCheck(kSl)) GlobalVariableDel(kSl);
   if(GlobalVariableCheck(kTp)) GlobalVariableDel(kTp);
}

double BL_VirtGetSL(ulong ticket)
{
   if(ticket == 0 || g_virtActiveCount <= 0) return 0.0;
   for(int i = 0; i < BL_MAX_VIRT; i++)
      if(g_virtTickets[i] == ticket) return g_virtSL[i];
   return 0.0;
}

void BL_VirtMarkDirty(int slot)
{
   if(MQLInfoInteger(MQL_TESTER)) return;
   if(slot >= 0 && slot < BL_MAX_VIRT)
   {
      g_virtSlotDirty[slot] = true;
      g_virtPersistDirty    = true;
   }
}

void BL_VirtFlushPersist()
{
   if(g_blIsTester || !g_virtPersistDirty) return;
   bool wroteAny = (g_virtDelCount > 0);
   for(int d = 0; d < g_virtDelCount; d++)
   {
      ulong dtk = g_virtDelQueue[d];
      if(dtk == 0) continue;
      bool stillActive = false;
      for(int k = 0; k < BL_MAX_VIRT; k++)
         if(g_virtTickets[k] == dtk) { stillActive = true; break; }
      if(!stillActive) BL_VirtClearPersist(dtk);
   }
   g_virtDelCount = 0;
   for(int i = 0; i < BL_MAX_VIRT; i++)
   {
      if(!g_virtSlotDirty[i]) continue;
      g_virtSlotDirty[i] = false;
      if(g_virtTickets[i] != 0)
      {
         BL_VirtPersist(g_virtTickets[i], g_virtSL[i], g_virtTP[i], i);
         wroteAny = true;
      }
   }
   g_virtPersistDirty = false;
   if(wroteAny) GlobalVariablesFlush();
}

bool BL_VirtPromoteTimeReady(int slot, datetime now, ulong nowUs)
{
   if(g_blIsTester)
      return (g_virtLastMod[slot] == 0 || (long)(now - g_virtLastMod[slot]) >= BL_VIRT_PROMOTE_TESTER_SEC);
   return (g_virtLastModUs[slot] == 0 || (nowUs - g_virtLastModUs[slot]) >= BL_VIRT_PROMOTE_LIVE_US);
}

void BL_ForceVirtSL(ulong ticket, double sl)
{
   if(ticket == 0 || sl <= 0.0) return;
   if(!PositionSelectByTicket(ticket)) return;
   bool isBuy = ((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
   double dir = isBuy ? 1.0 : -1.0;
   double normSl = BL_NormPrice(sl);
   int slot = BL_VirtSlot(ticket);
   if(slot < 0) return;
   if(g_virtSL[slot] <= 0.0 || (normSl - g_virtSL[slot]) * dir > 1e-9)
   {
      g_virtSL[slot] = normSl;
      BL_VirtMarkDirty(slot);
      BL_SnapInvalidate();
   }
}

int BL_VirtSlot(ulong ticket)
{
   if(ticket == 0) return -1;
   for(int i = 0; i < BL_MAX_VIRT; i++)
      if(g_virtTickets[i] == ticket) return i;
   for(int i = 0; i < BL_MAX_VIRT; i++)
   {
      if(g_virtTickets[i] == 0)
      {
         g_virtTickets[i] = ticket;
         g_virtSL[i] = 0.0; g_virtTP[i] = 0.0;
         g_virtPersistSL[i] = 0.0; g_virtPersistTP[i] = 0.0;
         g_virtLastMod[i] = 0; g_virtLastModUs[i] = 0; g_virtLastCloseTryUs[i] = 0;
         g_virtSlotDirty[i] = false;
         g_virtActiveCount++;
         return i;
      }
   }
   return -1;
}

void BL_VirtClearSlot(int i)
{
   if(i < 0 || i >= BL_MAX_VIRT) return;
   ulong tk = g_virtTickets[i];
   if(tk != 0)
   {
      if(!MQLInfoInteger(MQL_TESTER) && (g_virtPersistSL[i] > 0.0 || g_virtPersistTP[i] > 0.0) && g_virtDelCount < BL_MAX_VIRT)
      {
         g_virtDelQueue[g_virtDelCount++] = tk;
         g_virtPersistDirty = true;
      }
      g_virtTickets[i] = 0;
      if(g_virtActiveCount > 0) g_virtActiveCount--;
   }
   g_virtSL[i] = 0.0;
   g_virtTP[i] = 0.0;
   g_virtPersistSL[i] = 0.0;
   g_virtPersistTP[i] = 0.0;
   g_virtLastMod[i] = 0;
   g_virtLastModUs[i] = 0;
   g_virtLastCloseTryUs[i] = 0;
   g_virtSlotDirty[i] = false;
}

void BL_VirtRestore()
{
   if(g_blIsTester || g_virtRestored) return;
   if(!TerminalInfoInteger(TERMINAL_CONNECTED) || AccountInfoInteger(ACCOUNT_LOGIN) <= 0 ||
      SymbolInfoDouble(_Symbol, SYMBOL_BID) <= 0.0) return; // wait until broker positions hydrate
   g_virtRestored = true;
   if(g_virtConnSince == 0) g_virtConnSince = TimeCurrent();
   // Restore Virtual SL/TP for currently open positions owned by this EA
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(!BL_IsOwnMagic(PositionGetInteger(POSITION_MAGIC))) continue;
      string kSl = BL_VirtSlKey(tk);
      string kTp = BL_VirtTpKey(tk);
      double vsl = GlobalVariableCheck(kSl) ? GlobalVariableGet(kSl) : 0.0;
      double vtp = GlobalVariableCheck(kTp) ? GlobalVariableGet(kTp) : 0.0;
      if(vsl <= 0.0 && vtp <= 0.0) continue;
      int slot = BL_VirtSlot(tk);
      if(slot >= 0) { g_virtSL[slot] = vsl; g_virtTP[slot] = vtp; g_virtPersistSL[slot] = vsl; g_virtPersistTP[slot] = vtp; }
   }
}

// Deferred stale-key sweep called from OnTimer ONLY after >= 15s connected (prevents deleting valid keys during login sync)
void BL_VirtSweepStalePersist(datetime now)
{
   if(g_blIsTester || !g_virtRestored) return;
   if(!TerminalInfoInteger(TERMINAL_CONNECTED) || AccountInfoInteger(ACCOUNT_LOGIN) <= 0) return;
   if(g_virtConnSince == 0) { g_virtConnSince = now; return; }
   if((long)(now - g_virtConnSince) < 15) return;
   if(g_virtLastSweep != 0 && (long)(now - g_virtLastSweep) < 600) return;
   g_virtLastSweep = now;
   for(int i = GlobalVariablesTotal() - 1; i >= 0; i--)
   {
      string nm = GlobalVariableName(i);
      if(StringFind(nm, "QN_VSL_") != 0 && StringFind(nm, "QN_VTP_") != 0) continue;
      ulong tk = (ulong)StringToInteger(StringSubstr(nm, 7));
      if(tk == 0 || !PositionSelectByTicket(tk)) GlobalVariableDel(nm);
   }
}

void BL_VirtClearOnRealModify(ulong ticket, double newSL, double newTP, double dir, bool allocIfMissing = true)
{
   int i = -1;
   for(int k = 0; k < BL_MAX_VIRT; k++)
      if(g_virtTickets[k] == ticket) { i = k; break; }
   if(i < 0)
   {
      if(!allocIfMissing) return;
      i = BL_VirtSlot(ticket);
      if(i < 0) return;
   }
   g_virtLastMod[i]   = TimeCurrent();
   g_virtLastModUs[i] = GetMicrosecondCount();
   bool changed = false;
   if(newSL > 0.0 && g_virtSL[i] > 0.0 && (newSL - g_virtSL[i]) * dir >= -1e-9) { g_virtSL[i] = 0.0; changed = true; }
   if(newTP > 0.0 && g_virtTP[i] > 0.0 && (g_virtTP[i] - newTP) * dir >= -1e-9) { g_virtTP[i] = 0.0; changed = true; }
   if(changed) BL_VirtMarkDirty(i);
}

bool BL_ShouldDeferTighten(ulong ticket, double sl, double tp, bool forceVirt = false, bool immediateBroker = false)
{
   if(!PositionSelectByTicket(ticket)) return false;
   bool isBuy = ((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
   double dir = isBuy ? 1.0 : -1.0;
   double openPx = PositionGetDouble(POSITION_PRICE_OPEN);
   double curSL  = PositionGetDouble(POSITION_SL);
   double curTP  = PositionGetDouble(POSITION_TP);
   bool widenOrInitSL = (sl > 0.0 && (curSL <= 0.0 || (sl - curSL) * dir < -1e-9)) || (sl <= 0.0 && curSL > 0.0);
   bool widenOrInitTP = (tp > 0.0 && (curTP <= 0.0 || (tp - curTP) * dir > 1e-9)) || (tp <= 0.0 && curTP > 0.0);
   if(widenOrInitSL || widenOrInitTP) return false;
   bool tightSL = (sl > 0.0 && (sl - curSL) * dir > 1e-9);
   bool tightTP = (tp > 0.0 && (curTP - tp) * dir > 1e-9);
   if(!tightSL && !tightTP) return false;
   double slStep = tightSL ? ((sl - curSL) * dir) : 0.0;
   double tpStep = tightTP ? ((curTP - tp) * dir) : 0.0;
   int slot = BL_VirtSlot(ticket);
   if(slot < 0) return false;
   datetime now   = TimeCurrent();
   ulong    nowUs = GetMicrosecondCount();
   double minStep = BL_VirtMinStep(openPx);
   double stepMag = MathMax(slStep, tpStep);
   if(!forceVirt)
   {
      if(immediateBroker) return false;
      if(stepMag >= 2.0 * minStep - 1e-9) return false;
      if(stepMag >= minStep - 1e-9 && BL_VirtPromoteTimeReady(slot, now, nowUs)) return false;
   }
   bool changed = false;
   if(tightSL && (g_virtSL[slot] <= 0.0 || (sl - g_virtSL[slot]) * dir > 1e-9))
   {
      g_virtSL[slot] = sl;
      changed = true;
      BL_SnapInvalidate();
   }
   if(tightTP && (g_virtTP[slot] <= 0.0 || (g_virtTP[slot] - tp) * dir > 1e-9))
   {
      g_virtTP[slot] = tp;
      changed = true;
   }
   if(changed) BL_VirtMarkDirty(slot);
   return true;
}

//--- modify position SL/TP: stops/freeze-safe + force-virt fallback + live async
bool BL_ModifySLTP(ulong ticket, double slIn, double tpIn, bool skipVirtDefer = false, bool allowAsync = false, bool immediateBroker = false)
{
   if(ticket == 0) return false;
   if(!PositionSelectByTicket(ticket)) return false;
   double sl = (slIn > 0.0) ? BL_NormPrice(slIn) : 0.0;
   double tp = (tpIn > 0.0) ? BL_NormPrice(tpIn) : 0.0;
   double curSL = NormalizeDouble(PositionGetDouble(POSITION_SL), g_blDigits);
   double curTP = NormalizeDouble(PositionGetDouble(POSITION_TP), g_blDigits);
   if(MathAbs(curSL - sl) < 1e-9 && MathAbs(curTP - tp) < 1e-9) return true;
   datetime now = TimeCurrent();
   if(!BL_TradeCanManage(now)) return false;
   if(BL_InMarketClosedCooldown(now)) return false;
   if(!BL_TradePermissionsOk(false)) return false;
   // Urgent protection (initial SL, BE-arm, immediateBroker) bypasses soft live budget
   bool isUrgentMod = (immediateBroker || curSL <= 0.0);
   if(!BL_ReqBudgetOk(now, isUrgentMod)) return false;

   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk) || tk.bid <= 0.0 || tk.ask <= 0.0) return false;
   bool isBuy = ((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
   double dir = isBuy ? 1.0 : -1.0;

   // Never accept SL/TP on the wrong side of current market price.
   // If tightening SL already crossed market in the microsecond before this call, arm Virtual SL
   // so BL_VirtManage closes on next tick instead of dropping the profit lock!
   bool slPastMarket = (sl > 0.0) && (isBuy ? (sl >= tk.bid - 1e-9) : (sl <= tk.ask + 1e-9));
   bool tpPastMarket = (tp > 0.0) && (isBuy ? (tp <= tk.bid + 1e-9) : (tp >= tk.ask - 1e-9));
   if(slPastMarket)
   {
      if(!skipVirtDefer && (curSL <= 0.0 || (sl - curSL) * dir > 1e-9))
         BL_ForceVirtSL(ticket, sl);
      return false;
   }
   if(tpPastMarket) return false;

   double minDist = BL_MinStopDistance();
   bool stopsBlocked = false;
   if(g_blMarketGuard && minDist > 0.0)
   {
      if(sl > 0.0 && (isBuy ? (sl >= tk.bid - minDist) : (sl <= tk.ask + minDist))) stopsBlocked = true;
      if(tp > 0.0 && (isBuy ? (tp <= tk.bid + minDist) : (tp >= tk.ask - minDist))) stopsBlocked = true;
   }
   bool frozen     = BL_IsPositionFrozen(ticket, tk);
   ulong nowUs     = GetMicrosecondCount();
   bool modBackoff = BL_InModBackoff(ticket, nowUs);
   bool liveAsync  = (allowAsync && !g_blIsTester);
   bool inFlight   = (!g_blIsTester && BL_IsAsyncModInFlight(ticket, nowUs));
   bool forceVirt  = (stopsBlocked || frozen || modBackoff || inFlight);

   // CRITICAL: defer tightenings to Virtual SL BEFORE returning false on stops/freeze/backoff
   if(!skipVirtDefer && BL_ShouldDeferTighten(ticket, sl, tp, forceVirt, immediateBroker)) return true;
   if(forceVirt) return false;

   MqlTradeRequest req;
   MqlTradeResult  res;
   ZeroMemory(req);
   ZeroMemory(res);
   req.action   = TRADE_ACTION_SLTP;
   req.position = ticket;
   req.symbol   = _Symbol;
   req.sl       = sl;
   req.tp       = tp;
   req.magic    = (long)PositionGetInteger(POSITION_MAGIC);
   g_blLastOrderActUs = nowUs;
   BL_CountRequest(now);

   if(liveAsync)
   {
      bool ok = OrderSendAsync(req, res);
      if(ok && (res.retcode == TRADE_RETCODE_PLACED || res.retcode == TRADE_RETCODE_DONE))
      {
         g_blLastRetcode = res.retcode;
         BL_AddAsyncMod(ticket, res.request_id, sl, tp, dir, !skipVirtDefer, nowUs);
         // Parallel client-side Virtual-SL safety net while async modify is in flight:
         // if price whipsaws back before broker processes SLTP, BL_VirtManage closes on next tick
         // instead of waiting for 10016 INVALID_STOPS round-trip (cuts exit lag from 2x RTT to 1x RTT).
         if(!skipVirtDefer && sl > 0.0 && (curSL <= 0.0 || (sl - curSL) * dir > 1e-9))
            BL_ForceVirtSL(ticket, sl);
         BL_SnapInvalidate();
         return true;
      }
      if(!PositionSelectByTicket(ticket))
      {
         BL_ClearModFail(ticket);
         BL_SnapInvalidate();
         return true;
      }
      g_blLastRetcode = res.retcode;
      BL_RecordModFail(ticket, nowUs, BL_IsImmediateRetryRetcode(res.retcode));
      BL_NoteRetcode(res.retcode);
      BL_LogFail("modify_async", res.retcode);
      if(!skipVirtDefer) BL_ShouldDeferTighten(ticket, sl, tp, true);
      return false;
   }

   uint lastRc = 0;
   for(int attempt = 1; attempt <= 2; attempt++)
   {
      if(attempt == 2)
      {
         if(!PositionSelectByTicket(ticket)) return true;
         if(!SymbolInfoTick(_Symbol, tk) || tk.bid <= 0.0 || tk.ask <= 0.0) break;
         if((sl > 0.0) && (isBuy ? (sl >= tk.bid - 1e-9) : (sl <= tk.ask + 1e-9)))
         {
            if(!skipVirtDefer && (curSL <= 0.0 || (sl - curSL) * dir > 1e-9)) BL_ForceVirtSL(ticket, sl);
            break;
         }
         if((tp > 0.0) && (isBuy ? (tp <= tk.bid + 1e-9) : (tp >= tk.ask - 1e-9))) break;
         double md2 = BL_MinStopDistance();
         if(g_blMarketGuard && md2 > 0.0)
         {
            if(sl > 0.0 && (isBuy ? (sl >= tk.bid - md2) : (sl <= tk.ask + md2))) break;
            if(tp > 0.0 && (isBuy ? (tp <= tk.bid + md2) : (tp >= tk.ask - md2))) break;
         }
         if(BL_IsPositionFrozen(ticket, tk)) break;
         BL_CountRequest(TimeCurrent());
      }
      ZeroMemory(res);
      g_blLastOrderActUs = GetMicrosecondCount();
      bool ok = OrderSend(req, res);
      lastRc = res.retcode;
      if(ok && (res.retcode == TRADE_RETCODE_DONE || res.retcode == TRADE_RETCODE_PLACED || res.retcode == TRADE_RETCODE_NO_CHANGES))
      {
         g_blLastRetcode = res.retcode;
         BL_ClearModFail(ticket);
         BL_VirtClearOnRealModify(ticket, sl, tp, dir, !skipVirtDefer);
         BL_SnapInvalidate();
         return true;
      }
      // If position closed during execution delay (e.g. Tester retcode=3 / POSITION_CLOSED), exit cleanly
      if(res.retcode == TRADE_RETCODE_POSITION_CLOSED || !PositionSelectByTicket(ticket))
      {
         BL_ClearModFail(ticket);
         BL_SnapInvalidate();
         return true;
      }
      g_blLastRetcode = res.retcode;
      BL_NoteRetcode(res.retcode);
      if(attempt < 2 && BL_IsImmediateRetryRetcode(res.retcode)) continue;
      break;
   }
   BL_RecordModFail(ticket, GetMicrosecondCount(), BL_IsImmediateRetryRetcode(lastRc));
   BL_LogFail("modify", lastRc);
   if(!skipVirtDefer) BL_ShouldDeferTighten(ticket, sl, tp, true);
   return false;
}

//--- every-tick virtual SL/TP execution & real-SL promotion ---------
void BL_VirtManage()
{
   if(!g_virtRestored) BL_VirtRestore();
   if(g_virtActiveCount <= 0) return;
   datetime now = (g_snap.valid && !g_snap.dirty) ? g_snap.now : TimeCurrent();
   ulong nowUs  = (g_snap.valid && !g_snap.dirty) ? g_snap.nowUs : GetMicrosecondCount();
   MqlTick tick;
   if(g_snap.valid && !g_snap.dirty && g_snap.tickOk) tick = g_snap.tick;
   else if(!SymbolInfoTick(_Symbol, tick)) return;
   for(int i = 0; i < BL_MAX_VIRT; i++)
   {
      ulong tk = g_virtTickets[i];
      if(tk == 0) continue;
      if(!PositionSelectByTicket(tk))
      {
         BL_VirtClearSlot(i);
         continue;
      }
      if(g_virtSL[i] <= 0.0 && g_virtTP[i] <= 0.0) continue;
      bool isBuy = ((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      double dirMult = isBuy ? 1.0 : -1.0;
      double mktPrice = isBuy ? tick.bid : tick.ask;
      double realSL = PositionGetDouble(POSITION_SL);
      double realTP = PositionGetDouble(POSITION_TP);
      bool clearedAny = false;
      if(g_virtSL[i] > 0.0 && realSL > 0.0 && dirMult * (realSL - g_virtSL[i]) >= -1e-9) { g_virtSL[i] = 0.0; clearedAny = true; }
      if(g_virtTP[i] > 0.0 && realTP > 0.0 && dirMult * (g_virtTP[i] - realTP) >= -1e-9) { g_virtTP[i] = 0.0; clearedAny = true; }
      if(clearedAny) BL_VirtMarkDirty(i);

      double minStep = BL_VirtMinStep(mktPrice);
      if((g_virtSL[i] > 0.0 && MathAbs(mktPrice - g_virtSL[i]) <= 1.5 * minStep) ||
         (g_virtTP[i] > 0.0 && MathAbs(mktPrice - g_virtTP[i]) <= 1.5 * minStep))
         g_blTradeImminent = true;

      bool hitSL = (g_virtSL[i] > 0.0 && dirMult * (mktPrice - g_virtSL[i]) <= 0.0);
      bool hitTP = (g_virtTP[i] > 0.0 && dirMult * (mktPrice - g_virtTP[i]) >= 0.0);
      if(hitSL || hitTP)
      {
         g_blTradeImminent = true;
         if(!BL_InMarketClosedCooldown(now) &&
            (g_virtLastCloseTryUs[i] == 0 || (nowUs - g_virtLastCloseTryUs[i]) >= 50000UL))
         {
            g_virtLastCloseTryUs[i] = nowUs;
            BL_ClosePosition(tk, "BL|virt", true, true);
            if(!PositionSelectByTicket(tk)) BL_VirtClearSlot(i);
         }
         continue;
      }
      if(g_virtSL[i] > 0.0 || g_virtTP[i] > 0.0)
      {
         double slGap = (g_virtSL[i] > 0.0) ? ((realSL > 0.0) ? dirMult * (g_virtSL[i] - realSL) : 1e9) : 0.0;
         double tpGap = (g_virtTP[i] > 0.0) ? ((realTP > 0.0) ? dirMult * (realTP - g_virtTP[i]) : 1e9) : 0.0;
         double gapMag = MathMax(slGap, tpGap);
         bool promoteReady = (gapMag >= 2.0 * minStep - 1e-9) ||
                             (gapMag >= minStep - 1e-9 && BL_VirtPromoteTimeReady(i, now, nowUs));
         if(promoteReady &&
            !BL_InMarketClosedCooldown(now) && BL_TradeCanManage(now) && !BL_IsPositionFrozen(tk, tick) &&
            !BL_InModBackoff(tk, nowUs) && (g_blIsTester || !BL_IsAsyncModInFlight(tk, nowUs)))
         {
            double newSL = (g_virtSL[i] > 0.0) ? BL_NormPrice(g_virtSL[i]) : realSL;
            double newTP = (g_virtTP[i] > 0.0) ? BL_NormPrice(g_virtTP[i]) : realTP;
            BL_ModifySLTP(tk, newSL, newTP, true, true);
         }
      }
   }
}

// Symbol-agnostic urgent-close tolerance: ~3 bps of price (≈$0.75–1.20 @ $2,500–4,000 gold, ≈3.3 pips
// @ EURUSD 1.10), floored by the user slippage input (default 50 pts = 5 pips on 5-digit FX). Replaces
// the hardcoded 150 points (which meant $1.50 on gold but 15 pips on 5-digit FX / only $1.50 on BTC).
uint BL_UrgentDeviation(double price)
{
   double pts = 0.0;
   if(price > 0.0 && g_blPoint > 0.0) pts = MathCeil(price * 0.0003 / g_blPoint);
   return (uint)MathMax(1.0, MathMax((double)MathMax(0, g_blSlippage), pts));
}

//--- close position: live async option, urgent deviation, partial-close verification, us backoff
bool BL_ClosePosition(ulong ticket, string comment = "", bool allowAsync = false, bool urgent = false, int fastRetry = 0)
{
   if(ticket == 0) return false;
   datetime now = TimeCurrent();
   if(BL_InMarketClosedCooldown(now)) return false;
   if(!BL_TradePermissionsOk(false)) return false;
   if(!BL_ReqBudgetOk(now, true)) return false;
   if(!PositionSelectByTicket(ticket)) return true;
   double vol = PositionGetDouble(POSITION_VOLUME);
   if(vol <= 0.0) return true;
   ulong nowUs = GetMicrosecondCount();
   if(fastRetry <= 0 && BL_InCloseBackoff(ticket, nowUs, urgent)) return false;

   bool isBuy = ((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
   long magic = PositionGetInteger(POSITION_MAGIC);
   bool liveAsync = (allowAsync && !g_blIsTester);

   if(liveAsync)
   {
      if(BL_IsAsyncCloseInFlight(ticket, nowUs)) return false;
      MqlTick tk;
      if(!SymbolInfoTick(_Symbol, tk)) return false;
      double price = isBuy ? tk.bid : tk.ask;
      if(price <= 0.0) return false;
      uint dev = urgent ? BL_UrgentDeviation(price) : (uint)MathMax(0, g_blSlippage);
      MqlTradeRequest req;
      MqlTradeResult  res;
      ZeroMemory(req);
      ZeroMemory(res);
      req.action       = TRADE_ACTION_DEAL;
      req.position     = ticket;
      req.symbol       = _Symbol;
      req.volume       = vol;
      req.type         = isBuy ? ORDER_TYPE_SELL : ORDER_TYPE_BUY;
      req.price        = price;
      req.deviation    = dev;
      req.magic        = magic;
      req.comment      = comment;
      req.type_filling = (ENUM_ORDER_TYPE_FILLING)g_blFilling;
      g_blLastOrderActUs = nowUs;
      BL_CountRequest(now);
      bool ok = OrderSendAsync(req, res);
      if(ok && (res.retcode == TRADE_RETCODE_PLACED || res.retcode == TRADE_RETCODE_DONE))
      {
         g_blLastRetcode = res.retcode;
         BL_AddAsyncClose(ticket, res.request_id, nowUs, urgent, fastRetry);
         BL_SnapInvalidate();
         return false; // queued async; caller verifies !PositionSelectByTicket next tick
      }
      if(res.retcode == TRADE_RETCODE_POSITION_CLOSED || !PositionSelectByTicket(ticket))
      {
         BL_ClearCloseFail(ticket);
         BL_SnapInvalidate();
         return true;
      }
      g_blLastRetcode = res.retcode;
      BL_NoteRetcode(res.retcode);
      BL_RecordCloseFail(ticket, nowUs, BL_IsImmediateRetryRetcode(res.retcode));
      BL_LogFail("close_async", res.retcode);
      return false;
   }

   uint rc = 0;
   int maxAttempts = urgent ? 3 : 2;
   for(int attempt = 1; attempt <= maxAttempts; attempt++)
   {
      if(!PositionSelectByTicket(ticket)) { BL_ClearCloseFail(ticket); BL_SnapInvalidate(); return true; }
      vol = PositionGetDouble(POSITION_VOLUME);
      if(vol <= 0.0) { BL_ClearCloseFail(ticket); BL_SnapInvalidate(); return true; }
      MqlTick tk;
      if(!SymbolInfoTick(_Symbol, tk)) return false;
      double price = isBuy ? tk.bid : tk.ask;
      if(price <= 0.0) return false;
      uint dev = urgent ? BL_UrgentDeviation(price) : (uint)MathMax(0, g_blSlippage);
      MqlTradeRequest req;
      MqlTradeResult  res;
      ZeroMemory(req);
      ZeroMemory(res);
      req.action       = TRADE_ACTION_DEAL;
      req.position     = ticket;
      req.symbol       = _Symbol;
      req.volume       = vol;
      req.type         = isBuy ? ORDER_TYPE_SELL : ORDER_TYPE_BUY;
      req.price        = price;
      req.deviation    = dev;
      req.magic        = magic;
      req.comment      = comment;
      req.type_filling = (ENUM_ORDER_TYPE_FILLING)g_blFilling;
      g_blLastOrderActUs = GetMicrosecondCount();
      BL_CountRequest(TimeCurrent());
      bool ok = OrderSend(req, res);
      if(!ok && res.retcode == TRADE_RETCODE_INVALID_FILL)
      {
         uint fillTry = (uint)req.type_filling;
         if(BL_RotateFillingMode(fillTry))
         {
            req.type_filling = (ENUM_ORDER_TYPE_FILLING)fillTry;
            ZeroMemory(res);
            BL_CountRequest(TimeCurrent());
            ok = OrderSend(req, res);
         }
      }
      rc = res.retcode;
      if(res.retcode == TRADE_RETCODE_POSITION_CLOSED)
      {
         g_blLastRetcode = res.retcode;
         BL_ClearCloseFail(ticket);
         BL_SnapInvalidate();
         return true;
      }
      if(ok && (res.retcode == TRADE_RETCODE_DONE || res.retcode == TRADE_RETCODE_DONE_PARTIAL))
      {
         g_blLastRetcode = res.retcode;
         BL_ClearCloseFail(ticket);
         BL_SnapInvalidate();
         if(!PositionSelectByTicket(ticket)) return true;
         if(attempt < maxAttempts) continue; // immediately close partial remainder
         return false;
      }
      g_blLastRetcode = res.retcode;
      BL_NoteRetcode(res.retcode);
      if(attempt < maxAttempts && BL_IsImmediateRetryRetcode(res.retcode)) continue;
      break;
   }
   if(!PositionSelectByTicket(ticket)) { BL_ClearCloseFail(ticket); BL_SnapInvalidate(); return true; }
   BL_RecordCloseFail(ticket, GetMicrosecondCount(), BL_IsImmediateRetryRetcode(rc));
   BL_LogFail("close", rc);
   return false;
}

//--- lot sizing: fixed lot or % equity risk from SL distance (dynamic TICK_VALUE_LOSS)
double BL_LotForOrder(int dir, double entry, double sl, bool fixedMode, double fixedLot, double riskPct)
{
   if(!g_blSpecsReady) BL_RefreshStaticSpecs();
   if(fixedMode) return BL_NormLot(fixedLot);
   if(riskPct <= 0.0) return 0.0;
   double dist = MathAbs(entry - sl);
   double ts = 0.0, tv = 0.0;
   if(dist <= 0.0 || !BL_GetTickParams(ts, tv)) return 0.0;
   double lossPerLot = (dist / ts) * tv;
   if(lossPerLot <= 0.0) return 0.0;
   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   double eq  = AccountInfoDouble(ACCOUNT_EQUITY);
   double base = MathMin(bal, eq);
   if(base <= 0.0) base = eq;
   if(base <= 0.0) return 0.0;
   double riskMoney = base * riskPct / 100.0;
   double lot = riskMoney / lossPerLot;
   lot = MathFloor(lot / g_blLotStep + 1e-9) * g_blLotStep;
   lot = NormalizeDouble(lot, g_blLotDigits);
   if(lot < g_blLotMin) lot = g_blLotMin;
   if(g_blLotMax > 0.0 && lot > g_blLotMax) lot = g_blLotMax;
   return BL_MarginCapLot(dir > 0, entry, lot);
}

//--- trade transaction hook: async completion + O(1) closed-deal exit cache
void BL_OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
{
   if(trans.type == TRADE_TRANSACTION_DEAL_ADD)
   {
      BL_SnapInvalidate();
      if(HistoryDealSelect(trans.deal))
      {
         if(HistoryDealGetString(trans.deal, DEAL_SYMBOL) == _Symbol)
         {
            if(BL_IsOwnMagic(HistoryDealGetInteger(trans.deal, DEAL_MAGIC)))
            {
               g_blLastOrderActUs = GetMicrosecondCount();
               long de = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
               if(de == DEAL_ENTRY_IN)
               {
                  ulong posId  = (ulong)HistoryDealGetInteger(trans.deal, DEAL_POSITION_ID);
                  double inPx  = HistoryDealGetDouble(trans.deal, DEAL_PRICE);
                  BL_RecordOpenDeal(posId, inPx);
                  g_blSameDirTrimDue = true;
                  BL_TesterSampleAudit(true);
               }
               else if(de == DEAL_ENTRY_OUT || de == DEAL_ENTRY_OUT_BY || de == DEAL_ENTRY_INOUT)
               {
                  ulong posId  = (ulong)HistoryDealGetInteger(trans.deal, DEAL_POSITION_ID);
                  double exPx  = HistoryDealGetDouble(trans.deal, DEAL_PRICE);
                  BL_RecordClosedDeal(posId, exPx);
                  // Keep async-close slot intact on partial close so TRADE_TRANSACTION_REQUEST can immediately close remainder
                  if(!PositionSelectByTicket(posId)) BL_ClearAsyncCloseByTicket(posId);
               }
            }
         }
      }
      return;
   }
   if(trans.type != TRADE_TRANSACTION_REQUEST) return;
   uint rid = result.request_id;
   if(rid == 0) return;

   for(int i = 0; i < BL_ASYNC_SLOTS; i++)
   {
      if(g_asyncClose[i].tk != 0 && g_asyncClose[i].reqId == rid)
      {
         ulong tk        = g_asyncClose[i].tk;
         bool  wasUrgent = g_asyncClose[i].urgent;
         int   retries   = g_asyncClose[i].fastRetries;
         g_asyncClose[i].tk = 0; g_asyncClose[i].reqId = 0; g_asyncClose[i].sentUs = 0;
         g_asyncClose[i].urgent = false; g_asyncClose[i].fastRetries = 0;
         if(result.retcode == TRADE_RETCODE_DONE || result.retcode == TRADE_RETCODE_POSITION_CLOSED)
         {
            BL_ClearCloseFail(tk);
         }
         else if(result.retcode == TRADE_RETCODE_DONE_PARTIAL)
         {
            BL_ClearCloseFail(tk);
            if(wasUrgent && retries < BL_URGENT_CLOSE_MAX_IMMED &&
               !BL_InMarketClosedCooldown(TimeCurrent()) && PositionSelectByTicket(tk))
               BL_ClosePosition(tk, "BL|partial-close", true, true, retries + 1);
         }
         else
         {
            BL_NoteRetcode(result.retcode);
            if(wasUrgent && BL_IsImmediateRetryRetcode(result.retcode) &&
               retries < BL_URGENT_CLOSE_MAX_IMMED &&
               !BL_InMarketClosedCooldown(TimeCurrent()) && PositionSelectByTicket(tk))
            {
               BL_ClosePosition(tk, "BL|urgent-retry", true, true, retries + 1);
            }
            else
            {
               // 150ms fast backoff on immediate price errors (REQUOTE/PRICE_CHANGED/PRICE_OFF), 500ms otherwise
               BL_RecordCloseFail(tk, GetMicrosecondCount(), BL_IsImmediateRetryRetcode(result.retcode));
               BL_LogFail("close_async", result.retcode);
            }
         }
         return;
      }
   }
   for(int i = 0; i < BL_ASYNC_SLOTS; i++)
   {
      if(g_asyncMod[i].tk != 0 && g_asyncMod[i].reqId == rid)
      {
         ulong tk        = g_asyncMod[i].tk;
         double sl       = g_asyncMod[i].sl;
         double tp       = g_asyncMod[i].tp;
         double d        = g_asyncMod[i].dir;
         bool deferFail  = g_asyncMod[i].deferOnFail;
         g_asyncMod[i].tk = 0; g_asyncMod[i].reqId = 0; g_asyncMod[i].sentUs = 0;
         g_asyncMod[i].deferOnFail = false;
         if(result.retcode == TRADE_RETCODE_DONE || result.retcode == TRADE_RETCODE_PLACED ||
            result.retcode == TRADE_RETCODE_NO_CHANGES)
         {
            BL_ClearModFail(tk);
            BL_VirtClearOnRealModify(tk, sl, tp, d, deferFail);
         }
         else
         {
            BL_RecordModFail(tk, GetMicrosecondCount(), BL_IsImmediateRetryRetcode(result.retcode));
            BL_NoteRetcode(result.retcode);
            BL_LogFail("modify_async", result.retcode);
            if(deferFail) BL_ShouldDeferTighten(tk, sl, tp, true);
         }
         return;
      }
   }
   for(int i = 0; i < BL_ASYNC_SLOTS; i++)
   {
      if(g_asyncDel[i].tk != 0 && g_asyncDel[i].reqId == rid)
      {
         ulong tk = g_asyncDel[i].tk;
         g_asyncDel[i].tk = 0; g_asyncDel[i].reqId = 0; g_asyncDel[i].sentUs = 0;
         if(result.retcode == TRADE_RETCODE_DONE || result.retcode == TRADE_RETCODE_PLACED)
            BL_ClearModFail(tk);
         else
         {
            BL_RecordModFail(tk, GetMicrosecondCount(), BL_IsImmediateRetryRetcode(result.retcode));
            BL_NoteRetcode(result.retcode);
            BL_LogFail("remove_async", result.retcode);
         }
         return;
      }
   }
   for(int i = 0; i < BL_ASYNC_SLOTS; i++)
   {
      if(g_asyncStop[i].reqId != 0 && g_asyncStop[i].reqId == rid)
      {
         g_asyncStop[i].done    = true;
         g_asyncStop[i].retcode = result.retcode;
         g_asyncStop[i].orderTk = result.order;
         g_asyncStop[i].ok      = (result.retcode == TRADE_RETCODE_DONE ||
                                   result.retcode == TRADE_RETCODE_PLACED ||
                                   result.retcode == TRADE_RETCODE_DONE_PARTIAL);
         if(!g_asyncStop[i].ok)
         {
            BL_NoteRetcode(result.retcode);
            BL_LogFail("stop_async", result.retcode);
         }
         return;
      }
   }
}

#endif
