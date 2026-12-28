//+------------------------------------------------------------------+
//| ScalpEngine.mqh — BeaverLite high-frequency scalper engines      |
//|  - HOGGY : 10 H1-pivot breakout slots (queue state machine)      |
//|  - UBS   : 3 pivot-breakout groups (H1/H1/M30) with $ trail      |
//| Ported from Gold Beaver 5.58 (modes 37 / 32). Per-slot magics:    |
//|  Hoggy: base+36..44, base+50 ; UBS: base+78..80                   |
//+------------------------------------------------------------------+
#ifndef BL_SCALP_MQH
#define BL_SCALP_MQH

#include "Exec.mqh"
#include "StratUtil.mqh"

#define SC_HOGGY_SLOTS           10
#define SC_HOGGY_QUEUE           600
#define SC_UBS_GROUPS            3
#define SC_HOGGY_REF_PRICE       2500.0
#define SC_HOGGY_MAX_AT_PRICE    1
#define SC_HOGGY_MAX_SPREAD_FRAC 0.30
#define SC_HOGGY_BLOCK_RETRY_SEC 5   // re-check cadence for a setup blocked by a transient overlap/defer
#define SC_HOGGY_POS_CACHE       32  // O(1) open-position scale/SL/openTime lookup for BL_HoggyTrail

struct SHoggySlotCfg
{
   int    dir;
   double f0;
   double f1;
   double f2;
   int    i0;
   int    i1;
   int    i2;
   int    i3;
   int    i4;
   double f3;
   int    magicOff;
};

struct SHoggyItem
{
   int      state;      // 0 waiting, 1 pending, 2 position, 3 retired
   int      slot;
   double   rawLvl;
   double   entry;
   double   openPrice;
   double   slDist;
   double   tpDist;
   double   itemScale;
   double   itemVolMult;
   long     barIdx;
   ulong    ticket;
   uint     asyncReqId;
   datetime setupTime;
   datetime cooldownUntil;
   bool     movedAway;
   bool     crossedRaw;
   bool     pendingSend;
   datetime lastTry;
   datetime retryAt;    // bounded re-attempt time after a transient block (overlap / defer / min-stop band)
   int      tries;
};

SHoggySlotCfg g_hslots[SC_HOGGY_SLOTS] = {
   {  1, 0.0006259, 1.9, 15.0, 20, 12, 136, 15, 900, 0.0415, 36 },
   {  1, 0.0005007, 2.0, 15.0, 20, 18, 127, 20, 300, 0.0332, 37 },
   {  1, 0.0005665, 2.2, 14.0, 25, 18, 221, 55, 900, 0.0306, 38 },
   {  1, 0.0004576, 2.2, 21.0,  8, 18, 105, 30, 900, 0.0306, 39 },
   {  1, 0.0005388, 2.3, 14.0, 20, 18, 135, 60, 900, 0.0300, 40 },
   { -1, 0.0006390, 1.8, 16.0, 20, 16, 169, 20, 300, 0.0337, 41 },
   { -1, 0.0005158, 2.0, 14.0, 25, 16, 111, 30, 900, 0.0306, 42 },
   { -1, 0.0005356, 2.1, 13.0, 10, 12, 260, 15, 900, 0.0425, 43 },
   { -1, 0.0006350, 1.8, 16.0, 20, 22, 169, 60, 900, 0.0300, 44 },
   { -1, 0.0005158, 2.0, 14.0, 25, 16, 111, 55, 900, 0.0306, 50 }
};

SHoggyItem g_hq[SC_HOGGY_QUEUE];
int        g_hqCount = 0;
bool       g_hoggyInit = false;
long       g_hoggyBarCounter = 100000;
datetime   g_hoggyLastH1Bar = 0;
double     g_hoggyPrevBid = 0.0;
double     g_hoggyPrevAsk = 0.0;
datetime   g_hoggyPrevTickTime = 0;
double     g_hoggyScale = 1.0;
double     g_hoggyVolMult = 1.0;
ulong      g_hpTk[SC_HOGGY_POS_CACHE];
double     g_hpScale[SC_HOGGY_POS_CACHE];
double     g_hpSlDist[SC_HOGGY_POS_CACHE];
datetime   g_hpOpenT[SC_HOGGY_POS_CACHE];

//--- UBS state
ENUM_TIMEFRAMES g_ubsTf[SC_UBS_GROUPS];
int        g_ubsMaxBars[SC_UBS_GROUPS];
double     g_ubsOffset[SC_UBS_GROUPS];
bool       g_ubsScaleTrail[SC_UBS_GROUPS];
ulong      g_ubsPend[6];
double     g_ubsPendPrice[6];
datetime   g_ubsPendSetup[6];
ulong      g_ubsManaged[SC_UBS_GROUPS];
datetime   g_ubsScaleDay = 0;
double     g_ubsScaleVal = 1.0;
datetime   g_ubsNfpDoneDay = 0;
long       g_ubsLastM5Bucket = -1;
bool       g_ubsForceRescan = false;
bool       g_ubsInitDone = false;

datetime   g_nfpDates[128];
int        g_nfpCount = 0;

bool BL_UseHoggy = false;
bool BL_UseUbs   = false;

bool BL_HoggySlotEnabled(int s)
{
   // Slot 9 (magic+50) duplicates slot 6 (only expiry i3 differs).
   // Disabled when InpAllowOverlap=false; enabled when InpAllowOverlap=true for full 10-slot stacking.
   return (s >= 0 && s < SC_HOGGY_SLOTS && (g_blAllowOverlap || s != 9));
}

int BL_HoggySlotForMagic(long magic)
{
   for(int s = 0; s < SC_HOGGY_SLOTS; s++)
      if(magic == g_blMagic + g_hslots[s].magicOff) return s;
   return -1;
}

double BL_HoggyFallbackScale(double refPrice)
{
   double ps = (refPrice > 0.0) ? (refPrice / SC_HOGGY_REF_PRICE) : 1.0;
   return MathMax(10.0 * _Point, ps);
}

// Pure proportional price scale once per H1 bar (0 per-tick cost, symbol-agnostic).
// Preserves Gold Beaver's exact geometric ratio (trailStart < |rawLvl - entry|; f3 un-inflated).
void BL_HoggyRefreshScale(double refPrice)
{
   double priceScale = (refPrice > 0.0) ? (refPrice / SC_HOGGY_REF_PRICE) : 1.0;
   g_hoggyVolMult = 1.0;
   g_hoggyScale   = MathMax(10.0 * _Point, priceScale);
}

// Compute broker-side pending expiration in minutes, capped before broker's Friday cutoff.
// Returns 0 when the expiry would land too close to (or past) the Friday cutoff (caller must not place:
// the min-expiry floor must never push the broker expiration past the cutoff boundary).
int BL_HoggyExpMinutes(datetime now, int i3Hours)
{
   int expMin = i3Hours * 60;
   int friCut = BL_FridayCutoffSec();
   if(friCut <= 0) return MathMax(15, expMin); // 24/7 symbol (e.g. Crypto): no weekend cutoff
   MqlDateTime dt;
   TimeToStruct(now, dt);
   if(dt.day_of_week >= 1 && dt.day_of_week <= 5)
   {
      int daysToFri = 5 - dt.day_of_week;
      int curSecOfDay = dt.hour * 3600 + dt.min * 60 + dt.sec;
      int secToFriCut = daysToFri * 86400 + (friCut - curSecOfDay);
      if(secToFriCut <= 0) return 0;                 // already past Friday cutoff
      if(secToFriCut < expMin * 60)
      {
         int safeMin = (secToFriCut - 60) / 60;      // keep >= 60s margin before the cap
         if(safeMin < 15) return 0;
         expMin = safeMin;
      }
   }
   return MathMax(15, expMin);
}

void BL_HoggyPosCacheSet(ulong tk, double scale, double slDist, datetime openT)
{
   if(tk == 0) return;
   int dst = -1;
   for(int i = 0; i < SC_HOGGY_POS_CACHE; i++)
   {
      if(g_hpTk[i] == tk) { dst = i; break; }
      if(g_hpTk[i] == 0 && dst < 0) dst = i;
   }
   if(dst < 0) dst = 0;
   g_hpTk[dst]     = tk;
   g_hpScale[dst]  = scale;
   g_hpSlDist[dst] = slDist;
   g_hpOpenT[dst]  = openT;
}

void BL_HoggyPosCacheClear(ulong tk)
{
   if(tk == 0) return;
   for(int i = 0; i < SC_HOGGY_POS_CACHE; i++)
      if(g_hpTk[i] == tk) { g_hpTk[i] = 0; g_hpScale[i] = 0.0; g_hpSlDist[i] = 0.0; g_hpOpenT[i] = 0; }
}

bool BL_HoggyPosCacheGet(ulong tk, double &scaleOut, double &slDistOut, datetime &openTOut)
{
   if(tk == 0) return false;
   for(int i = 0; i < SC_HOGGY_POS_CACHE; i++)
   {
      if(g_hpTk[i] == tk)
      {
         scaleOut  = g_hpScale[i];
         slDistOut = g_hpSlDist[i];
         openTOut  = g_hpOpenT[i];
         return true;
      }
   }
   return false;
}

void BL_HoggyReset()
{
   g_hqCount = 0;
   g_hoggyInit = false;
   g_hoggyBarCounter = 100000;
   g_hoggyLastH1Bar = 0;
   g_hoggyPrevBid = 0.0; g_hoggyPrevAsk = 0.0; g_hoggyPrevTickTime = 0;
   g_hoggyScale = 1.0; g_hoggyVolMult = 1.0;
   for(int i = 0; i < SC_HOGGY_POS_CACHE; i++)
      { g_hpTk[i] = 0; g_hpScale[i] = 0.0; g_hpSlDist[i] = 0.0; g_hpOpenT[i] = 0; }
   for(int i = 0; i < SC_HOGGY_QUEUE; i++)
   {
      g_hq[i].state = 3; g_hq[i].openPrice = 0.0; g_hq[i].slDist = 0.0; g_hq[i].tpDist = 0.0;
      g_hq[i].itemScale = 0.0; g_hq[i].itemVolMult = 1.0; g_hq[i].asyncReqId = 0; g_hq[i].pendingSend = false;
      g_hq[i].retryAt = 0;
   }
}

void BL_UbsReset()
{
   for(int i = 0; i < 6; i++) { g_ubsPend[i] = 0; g_ubsPendPrice[i] = 0.0; g_ubsPendSetup[i] = 0; }
   for(int g = 0; g < SC_UBS_GROUPS; g++) g_ubsManaged[g] = 0;
   g_ubsScaleDay = 0; g_ubsScaleVal = 1.0; g_ubsNfpDoneDay = 0;
   g_ubsLastM5Bucket = -1; g_ubsForceRescan = false; g_ubsInitDone = false;
   g_ubsTf[0] = PERIOD_H1;  g_ubsMaxBars[0] = 50;  g_ubsOffset[0] = 2.0; g_ubsScaleTrail[0] = true;
   g_ubsTf[1] = PERIOD_H1;  g_ubsMaxBars[1] = 50;  g_ubsOffset[1] = 1.0; g_ubsScaleTrail[1] = true;
   g_ubsTf[2] = PERIOD_M30; g_ubsMaxBars[2] = 100; g_ubsOffset[2] = 1.0; g_ubsScaleTrail[2] = false;
}

//--- Hoggy helpers -------------------------------------------------
bool BL_HoggyIsPivot(int sIdx, int bar)
{
   int nOlder = g_hslots[sIdx].i0;
   int nNewer = g_hslots[sIdx].i1;
   bool lookHigh = (g_hslots[sIdx].dir > 0);
   if(Bars(_Symbol, PERIOD_H1) < bar + nOlder + 2) return false;
   double val = lookHigh ? iHigh(_Symbol, PERIOD_H1, bar) : iLow(_Symbol, PERIOD_H1, bar);
   if(val <= 0.0) return false;
   for(int k = MathMax(1, bar - nNewer); k <= bar - 1; k++)
   {
      double c = lookHigh ? iHigh(_Symbol, PERIOD_H1, k) : iLow(_Symbol, PERIOD_H1, k);
      if(lookHigh ? (c >= val) : (c <= val)) return false;
   }
   for(int k = bar + 1; k <= bar + nOlder; k++)
   {
      double c = lookHigh ? iHigh(_Symbol, PERIOD_H1, k) : iLow(_Symbol, PERIOD_H1, k);
      if(lookHigh ? (c > val) : (c < val)) return false;
   }
   return true;
}

// Fast array-backed pivot check for BL_HoggyInit backfill (avoids tens of thousands of iHigh/iLow calls)
bool BL_HoggyIsPivotArr(int sIdx, int bar, const double &arr[], int arrLen)
{
   int nOlder = g_hslots[sIdx].i0;
   int nNewer = g_hslots[sIdx].i1;
   bool lookHigh = (g_hslots[sIdx].dir > 0);
   if(bar < 1 || bar + nOlder >= arrLen) return false;
   double val = arr[bar];
   if(val <= 0.0) return false;
   for(int k = MathMax(1, bar - nNewer); k <= bar - 1; k++)
   {
      double c = arr[k];
      if(lookHigh ? (c >= val) : (c <= val)) return false;
   }
   for(int k = bar + 1; k <= bar + nOlder; k++)
   {
      double c = arr[k];
      if(lookHigh ? (c > val) : (c < val)) return false;
   }
   return true;
}

void BL_HoggyEnqueue(int slotIdx, double rawLvl, long itemBarIdx)
{
   for(int k = 0; k < g_hqCount; k++)
      if(g_hq[k].state != 3 && g_hq[k].slot == slotIdx && g_hq[k].barIdx == itemBarIdx) return;
   int dst = -1;
   for(int k = 0; k < g_hqCount; k++)
      if(g_hq[k].state == 3) { dst = k; break; }
   if(dst < 0)
   {
      if(g_hqCount >= SC_HOGGY_QUEUE) return;
      dst = g_hqCount++;
   }
   double entry = BL_NormPrice(rawLvl * (1.0 - (double)g_hslots[slotIdx].dir * g_hslots[slotIdx].f0));
   g_hq[dst].state         = 0;
   g_hq[dst].slot          = slotIdx;
   g_hq[dst].rawLvl        = rawLvl;
   g_hq[dst].entry         = entry;
   g_hq[dst].openPrice     = 0.0;
   g_hq[dst].slDist        = 0.0;
   g_hq[dst].tpDist        = 0.0;
   g_hq[dst].itemScale     = 0.0;
   g_hq[dst].itemVolMult   = 1.0;
   g_hq[dst].barIdx        = itemBarIdx;
   g_hq[dst].ticket        = 0;
   g_hq[dst].asyncReqId    = 0;
   g_hq[dst].setupTime     = 0;
   g_hq[dst].cooldownUntil = 0;
   g_hq[dst].movedAway     = false;
   g_hq[dst].crossedRaw    = false;
   g_hq[dst].pendingSend   = false;
   g_hq[dst].lastTry       = 0;
   g_hq[dst].retryAt       = 0;
   g_hq[dst].tries         = 0;
}

void BL_HoggyCompactQueue()
{
   int w = 0;
   for(int r = 0; r < g_hqCount; r++)
   {
      if(g_hq[r].state == 3) continue;
      if(w != r) g_hq[w] = g_hq[r];
      w++;
   }
   for(int i = w; i < g_hqCount; i++) g_hq[i].state = 3;
   g_hqCount = w;
}

// O(1) closed-move check via OnTradeTransaction open/closed ring buffers; narrow fallback ONLY HistorySelectByPosition
// (NEVER calls 30-day HistorySelect inside OnTick).
bool BL_ClosedMoveOverThresh(ulong posId, double openPxHint, double dir, double thresh)
{
   if(posId == 0) return false;
   if(openPxHint <= 0.0) BL_LookupOpenPrice(posId, openPxHint);
   double exitPx = 0.0;
   if(openPxHint > 0.0 && BL_LookupClosedExit(posId, exitPx))
      return ((exitPx - openPxHint) * dir > thresh);
   if(!HistorySelectByPosition((long)posId)) return false;
   double entryPx = openPxHint;
   exitPx = 0.0;
   int tot = HistoryDealsTotal();
   for(int di = 0; di < tot; di++)
   {
      ulong dtk = HistoryDealGetTicket(di);
      if(dtk == 0) continue;
      if((ulong)HistoryDealGetInteger(dtk, DEAL_POSITION_ID) != posId) continue;
      long de = HistoryDealGetInteger(dtk, DEAL_ENTRY);
      if(de == DEAL_ENTRY_IN && entryPx <= 0.0) entryPx = HistoryDealGetDouble(dtk, DEAL_PRICE);
      else if(de == DEAL_ENTRY_OUT || de == DEAL_ENTRY_OUT_BY || de == DEAL_ENTRY_INOUT)
         exitPx = HistoryDealGetDouble(dtk, DEAL_PRICE);
   }
   return (entryPx > 0.0 && exitPx > 0.0 && (exitPx - entryPx) * dir > thresh);
}

bool BL_HoggyTrail(const MqlTick &tk, datetime now)
{
   bool sentSync = false;
   bool isTester = (MQLInfoInteger(MQL_TESTER) != 0);
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong posTk = PositionGetTicket(i);
      if(posTk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      int s = BL_HoggySlotForMagic(PositionGetInteger(POSITION_MAGIC));
      if(s < 0) continue;
      bool isBuy = ((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      double dir = isBuy ? 1.0 : -1.0;
      double open = PositionGetDouble(POSITION_PRICE_OPEN);
      double curSL = PositionGetDouble(POSITION_SL);
      double curTP = PositionGetDouble(POSITION_TP);
      double curPx = isBuy ? tk.bid : tk.ask;
      if(open <= 0.0 || curPx <= 0.0) continue;

      double scale = 0.0, posSlDist = 0.0;
      datetime posOpenT = 0;
      if(!BL_HoggyPosCacheGet(posTk, scale, posSlDist, posOpenT))
      {
         scale    = (g_hoggyScale > 0.0) ? g_hoggyScale : BL_HoggyFallbackScale(open);
         posSlDist = g_hslots[s].f1 * scale;
         posOpenT = (datetime)PositionGetInteger(POSITION_TIME);
         for(int k = 0; k < g_hqCount; k++)
         {
            if(g_hq[k].state == 2 && g_hq[k].ticket == posTk)
            {
               if(g_hq[k].itemScale > 0.0) scale = g_hq[k].itemScale;
               if(g_hq[k].slDist > 0.0)    posSlDist = g_hq[k].slDist;
               break;
            }
         }
         BL_HoggyPosCacheSet(posTk, scale, posSlDist, posOpenT);
      }
      if(scale <= 0.0) scale = (g_hoggyScale > 0.0) ? g_hoggyScale : BL_HoggyFallbackScale(open);

      double trailStart = 1.0 * scale;
      double move = (curPx - open) * dir;
      // High-priority scalp zone: defer HUD/SignalFx whenever position is freshly filled,
      // approaching/in trailing, moving toward SL, or under a live tick burst.
      if(move >= 0.4 * trailStart || (posSlDist > 0.0 && move <= -0.4 * posSlDist) ||
         (posOpenT > 0 && (long)(now - posOpenT) < 10) || g_blTickBurst)
         g_blTradeImminent = true;

      if(move >= trailStart - 1e-9)
      {
         double lockMove = MathMax(0.5 * move, move - open * (g_hslots[s].f3 / 100.0));
         double candSL = BL_NormPrice(open + dir * lockMove);
         double virtSL = BL_VirtGetSL(posTk);
         double effSL  = curSL;
         if(virtSL > 0.0 && (effSL <= 0.0 || (virtSL - effSL) * dir > 1e-9)) effSL = virtSL;
         if(effSL <= 0.0 || (candSL - effSL) * dir > 1e-9)
         {
            if(BL_ModifySLTP(posTk, candSL, curTP, false, true) && isTester)
               sentSync = true;
         }
      }
   }
   return sentSync;
}

void BL_HoggyReconcilePending()
{
   double matchTol = MathMax(5.0 * _Point, 0.25 * g_hoggyScale);
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      int s = BL_HoggySlotForMagic(OrderGetInteger(ORDER_MAGIC));
      if(s < 0) continue;
      long ot = OrderGetInteger(ORDER_TYPE);
      if(ot != ORDER_TYPE_BUY_STOP && ot != ORDER_TYPE_SELL_STOP) continue;
      bool known = false;
      for(int k = 0; k < g_hqCount; k++)
         if(g_hq[k].state == 1 && g_hq[k].ticket == tk) { known = true; break; }
      if(known) continue;

      double p   = OrderGetDouble(ORDER_PRICE_OPEN);
      double sl  = OrderGetDouble(ORDER_SL);
      double tp  = OrderGetDouble(ORDER_TP);
      double dir = (g_hslots[s].dir > 0) ? 1.0 : -1.0;
      double denom = 1.0 - dir * g_hslots[s].f0;
      double raw = (denom > 0.0) ? BL_NormPrice(p / denom) : p;
      double slDist = (sl > 0.0) ? MathAbs(p - sl) : (g_hslots[s].f1 * g_hoggyScale);
      double tpDist = (tp > 0.0) ? MathAbs(tp - p) : (g_hslots[s].f2 * g_hoggyScale);

      // Upgrade matching backfilled waiting item in-place to avoid duplicate queue entries
      int dst = -1;
      for(int k = 0; k < g_hqCount; k++)
      {
         if(g_hq[k].state == 0 && g_hq[k].slot == s && MathAbs(g_hq[k].entry - p) <= matchTol)
         { dst = k; break; }
      }
      if(dst < 0)
      {
         for(int k = 0; k < g_hqCount; k++)
            if(g_hq[k].state == 3) { dst = k; break; }
         if(dst < 0)
         {
            if(g_hqCount >= SC_HOGGY_QUEUE) continue;
            dst = g_hqCount++;
         }
         g_hq[dst].slot   = s;
         g_hq[dst].rawLvl = raw;
         g_hq[dst].entry  = p;
         g_hq[dst].barIdx = g_hoggyBarCounter;
      }
      g_hq[dst].state         = 1;
      g_hq[dst].openPrice     = 0.0;
      g_hq[dst].slDist        = slDist;
      g_hq[dst].tpDist        = tpDist;
      g_hq[dst].itemScale     = g_hoggyScale;
      g_hq[dst].itemVolMult   = g_hoggyVolMult;
      g_hq[dst].ticket        = tk;
      g_hq[dst].asyncReqId    = 0;
      g_hq[dst].setupTime     = (datetime)OrderGetInteger(ORDER_TIME_SETUP);
      g_hq[dst].cooldownUntil = 0;
      g_hq[dst].movedAway     = false;
      g_hq[dst].crossedRaw    = false;
      g_hq[dst].pendingSend   = false;
      g_hq[dst].lastTry       = 0;
      g_hq[dst].retryAt       = 0;
      g_hq[dst].tries         = 0;
   }
}

void BL_HoggyReconcilePositions()
{
   double matchTol = MathMax(5.0 * _Point, 0.50 * g_hoggyScale);
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      int s = BL_HoggySlotForMagic(PositionGetInteger(POSITION_MAGIC));
      if(s < 0) continue;
      bool known = false;
      for(int k = 0; k < g_hqCount; k++)
         if(g_hq[k].state == 2 && g_hq[k].ticket == tk) { known = true; break; }
      if(known) continue;

      double openPx = PositionGetDouble(POSITION_PRICE_OPEN);
      double curSL  = PositionGetDouble(POSITION_SL);
      double curTP  = PositionGetDouble(POSITION_TP);
      double dir    = (g_hslots[s].dir > 0) ? 1.0 : -1.0;
      double denom  = 1.0 - dir * g_hslots[s].f0;
      double raw    = (denom > 0.0) ? BL_NormPrice(openPx / denom) : openPx;
      double scale  = (g_hoggyScale > 0.0) ? g_hoggyScale : BL_HoggyFallbackScale(openPx);
      double slDist = (curSL > 0.0 && (openPx - curSL) * dir > 0.0) ? MathAbs(openPx - curSL) : (g_hslots[s].f1 * scale);
      double tpDist = (curTP > 0.0 && (curTP - openPx) * dir > 0.0) ? MathAbs(curTP - openPx) : (g_hslots[s].f2 * scale);

      int dst = -1;
      double posMatchTol = MathMax(matchTol, slDist);
      double bestDist = 1e18;
      for(int k = 0; k < g_hqCount; k++)
      {
         if(g_hq[k].state == 0 && g_hq[k].slot == s)
         {
            double d = MathAbs(g_hq[k].entry - openPx);
            if(d <= posMatchTol && d < bestDist) { bestDist = d; dst = k; }
         }
      }
      if(dst < 0)
      {
         for(int k = 0; k < g_hqCount; k++)
            if(g_hq[k].state == 3) { dst = k; break; }
         if(dst < 0)
         {
            if(g_hqCount >= SC_HOGGY_QUEUE) continue;
            dst = g_hqCount++;
         }
         g_hq[dst].slot   = s;
         g_hq[dst].rawLvl = raw;
         g_hq[dst].entry  = openPx;
         g_hq[dst].barIdx = g_hoggyBarCounter;
      }
      g_hq[dst].state         = 2;
      g_hq[dst].openPrice     = openPx;
      g_hq[dst].slDist        = slDist;
      g_hq[dst].tpDist        = tpDist;
      g_hq[dst].itemScale     = scale;
      g_hq[dst].itemVolMult   = g_hoggyVolMult;
      g_hq[dst].ticket        = tk;
      g_hq[dst].asyncReqId    = 0;
      g_hq[dst].setupTime     = (datetime)PositionGetInteger(POSITION_TIME);
      g_hq[dst].cooldownUntil = 0;
      g_hq[dst].movedAway     = false;
      g_hq[dst].crossedRaw    = false;
      g_hq[dst].pendingSend   = false;
      g_hq[dst].lastTry       = 0;
      g_hq[dst].retryAt       = 0;
      g_hq[dst].tries         = 0;
      BL_HoggyPosCacheSet(tk, scale, slDist, g_hq[dst].setupTime);
   }
}

void BL_HoggyInit(double bid, double ask, datetime now)
{
   g_hoggyInit = true;
   g_hoggyBarCounter = 100000;
   datetime h1Bar = iTime(_Symbol, PERIOD_H1, 0);
   g_hoggyLastH1Bar = h1Bar;
   BL_HoggyRefreshScale(bid);

   // Single CopyHigh/CopyLow for fast O(1) array-backed backfill
   int needBars = 290;
   double hArr[], lArr[];
   ArraySetAsSeries(hArr, true);
   ArraySetAsSeries(lArr, true);
   int nh = CopyHigh(_Symbol, PERIOD_H1, 0, needBars, hArr);
   int nl = CopyLow(_Symbol, PERIOD_H1, 0, needBars, lArr);
   int nAvail = MathMin(nh, nl);

   for(int s = 0; s < SC_HOGGY_SLOTS; s++)
   {
      if(!BL_HoggySlotEnabled(s)) continue;
      bool lookHigh = (g_hslots[s].dir > 0);
      int maxB = MathMin(g_hslots[s].i2, nAvail - g_hslots[s].i0 - 1);
      for(int b = maxB; b >= g_hslots[s].i1 + 1; b--)
      {
         bool isPiv = lookHigh ? BL_HoggyIsPivotArr(s, b, hArr, nAvail) : BL_HoggyIsPivotArr(s, b, lArr, nAvail);
         if(!isPiv) continue;
         double lvl = lookHigh ? hArr[b] : lArr[b];
         bool broken = false;
         for(int c = b - g_hslots[s].i1 - 1; c >= 0; c--)
         {
            double v = lookHigh ? hArr[c] : lArr[c];
            if(lookHigh ? (v > lvl) : (v < lvl)) { broken = true; break; }
         }
         if(!broken) BL_HoggyEnqueue(s, lvl, g_hoggyBarCounter - b);
      }
   }
   BL_HoggyReconcilePending();
   BL_HoggyReconcilePositions();
   g_hoggyPrevBid = bid;
   g_hoggyPrevAsk = ask;
   g_hoggyPrevTickTime = now;
}

// Unified post-fill handler (called from OnTradeTransaction DEAL_ENTRY_IN, state 1->2, AND async-timeout recovery):
// records fillPx, caches O(1) pos metadata, restores missing ECN SL/TP, caps adverse slippage >25% SL immediately.
void BL_HoggyOnFill(int k, ulong posTk, double bid, double ask)
{
   int s = g_hq[k].slot;
   bool isBuy = (g_hslots[s].dir > 0);
   double dir = isBuy ? 1.0 : -1.0;
   g_hq[k].ticket = posTk;
   g_hq[k].state  = 2;
   g_hq[k].retryAt = 0;
   if(PositionSelectByTicket(posTk))
   {
      double fillPx = PositionGetDouble(POSITION_PRICE_OPEN);
      double curSL  = PositionGetDouble(POSITION_SL);
      double curTP  = PositionGetDouble(POSITION_TP);
      datetime openT = (datetime)PositionGetInteger(POSITION_TIME);
      g_hq[k].openPrice = fillPx;
      double posScale = (g_hq[k].itemScale > 0.0) ? g_hq[k].itemScale :
                        ((g_hoggyScale > 0.0) ? g_hoggyScale : BL_HoggyFallbackScale(fillPx));
      double slD = (g_hq[k].slDist > 0.0) ? g_hq[k].slDist : (g_hslots[s].f1 * posScale);
      BL_HoggyPosCacheSet(posTk, posScale, slD, openT);
      if(slD > 0.0 && fillPx > 0.0)
      {
         // Restore TP too when the broker stripped both SL/TP on the stop fill (ECN-style)
         double useTP = curTP;
         if(useTP <= 0.0 && g_hq[k].tpDist > 0.0)
            useTP = BL_NormPrice(fillPx + dir * g_hq[k].tpDist);
         bool tpMissing = (useTP > 0.0 && curTP <= 0.0);
         double advSlip = (fillPx - g_hq[k].entry) * dir;
         if(advSlip > 0.25 * slD)
         {
            double newSL = BL_NormPrice(fillPx - dir * slD);
            bool pastNewSL = isBuy ? (bid <= newSL + 1e-9) : (ask >= newSL - 1e-9);
            if(pastNewSL)
            {
               // Arm Virtual SL FIRST so BL_VirtManage guarantees retry if async close fails
               BL_ForceVirtSL(posTk, newSL);
               BL_ClosePosition(posTk, "BL|slip-stop", true, true);
            }
            else if(curSL <= 0.0 || (newSL - curSL) * dir > 1e-9)
               BL_ModifySLTP(posTk, newSL, useTP, false, true, true);
            else if(tpMissing)
               BL_ModifySLTP(posTk, curSL, useTP, false, true, true);
         }
         else if(curSL <= 0.0)
         {
            // ECN safety net: restore initial SL if broker stripped SL on stop fill
            double initSL = BL_NormPrice(fillPx - dir * slD);
            bool pastInit = isBuy ? (bid <= initSL + 1e-9) : (ask >= initSL - 1e-9);
            if(pastInit) { BL_ForceVirtSL(posTk, initSL); BL_ClosePosition(posTk, "BL|slip-stop", true, true); }
            else BL_ModifySLTP(posTk, initSL, useTP, false, true, true);
         }
         else if(tpMissing)
            BL_ModifySLTP(posTk, curSL, useTP, false, true, true);
      }
   }
   if(isBuy ? (bid > g_hq[k].rawLvl) : (bid < g_hq[k].rawLvl)) g_hq[k].crossedRaw = true;
}

// Zero-tick-delay fill handler invoked directly from OnTradeTransaction(DEAL_ENTRY_IN).
// Protects filled positions immediately (slippage SL cap, ECN restore, instant trail check,
// and cancels any residual partial-fill pending on ORDER_FILLING_RETURN brokers).
void BL_HoggyOnFillDeal(ulong dealTk)
{
   if(!BL_UseHoggy || !g_hoggyInit) return;
   ulong  posId  = (ulong)HistoryDealGetInteger(dealTk, DEAL_POSITION_ID);
   ulong  ordTk  = (ulong)HistoryDealGetInteger(dealTk, DEAL_ORDER);
   long   magic  = HistoryDealGetInteger(dealTk, DEAL_MAGIC);
   double fillPx = HistoryDealGetDouble(dealTk, DEAL_PRICE);
   if(posId == 0) return;
   int s = BL_HoggySlotForMagic(magic);
   if(s < 0) return;

   int matchIdx = -1;
   for(int k = 0; k < g_hqCount; k++)
   {
      if(g_hq[k].state == 2 && g_hq[k].ticket == posId) return; // already transitioned (idempotent)
      if(g_hq[k].state == 1 && ordTk != 0 && g_hq[k].ticket == ordTk) { matchIdx = k; break; }
   }
   if(matchIdx < 0)
   {
      // Fast-fill can arrive before async TRADE_TRANSACTION_REQUEST clears asyncReqId
      double tol = 2.5 * ((g_hoggyScale > 0.0) ? g_hoggyScale : BL_HoggyFallbackScale(fillPx));
      double bestD = 1e18;
      for(int k = 0; k < g_hqCount; k++)
      {
         if(g_hq[k].state == 0 && g_hq[k].asyncReqId != 0 && g_hq[k].slot == s)
         {
            double d = MathAbs(g_hq[k].entry - fillPx);
            double maxD = MathMax(g_hq[k].slDist, tol);
            if(d <= maxD && d < bestD) { bestD = d; matchIdx = k; }
         }
      }
   }
   if(matchIdx < 0) return;
   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk) || tk.bid <= 0.0 || tk.ask <= 0.0) return;
   if(g_hq[matchIdx].asyncReqId != 0)
   {
      BL_ClearAsyncStop(g_hq[matchIdx].asyncReqId);
      g_hq[matchIdx].asyncReqId = 0;
      g_hq[matchIdx].setupTime  = TimeCurrent();
   }
   // Cancel partial-fill remainder if broker kept an open pending stub (ORDER_FILLING_RETURN)
   if(ordTk != 0 && OrderSelect(ordTk)) BL_DeleteOrder(ordTk, true);

   g_blTradeImminent = true;
   BL_HoggyOnFill(matchIdx, posId, tk.bid, tk.ask);
   BL_HoggyTrail(tk, TimeCurrent());
}

void BL_HoggyTick(datetime now)
{
   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk) || tk.bid <= 0.0 || tk.ask <= 0.0) return;

   // 1. Protect open positions FIRST; refresh tick if any order request went out.
   // On the first tick after attach/restart (before BL_HoggyInit) derive the price scale now
   // so the trail never runs with the reset default 1.0 on non-$2500 symbols.
   if(!g_hoggyInit) BL_HoggyRefreshScale(tk.bid);
   if(BL_HoggyTrail(tk, now))
   {
      if(!SymbolInfoTick(_Symbol, tk) || tk.bid <= 0.0 || tk.ask <= 0.0) return;
   }
   double bid = tk.bid;
   double ask = tk.ask;

   datetime h1Bar = iTime(_Symbol, PERIOD_H1, 0);
   if(h1Bar <= 0) return;
   if(!g_hoggyInit)
   {
      BL_HoggyInit(bid, ask, now);
      return;
   }
   if(h1Bar != g_hoggyLastH1Bar)
   {
      g_hoggyLastH1Bar = h1Bar;
      g_hoggyBarCounter++;
      BL_HoggyRefreshScale(bid);
      // One CopyHigh/CopyLow per H1 bar (64 bars covers max i1+1+i0 = 44) instead of hundreds of iHigh/iLow calls
      double hArr[], lArr[];
      ArraySetAsSeries(hArr, true);
      ArraySetAsSeries(lArr, true);
      int nh = CopyHigh(_Symbol, PERIOD_H1, 0, 64, hArr);
      int nl = CopyLow(_Symbol, PERIOD_H1, 0, 64, lArr);
      int nAh = MathMin(nh, nl);
      for(int s = 0; s < SC_HOGGY_SLOTS; s++)
      {
         if(!BL_HoggySlotEnabled(s)) continue;
         int b = g_hslots[s].i1 + 1;
         bool lookHigh = (g_hslots[s].dir > 0);
         bool isPiv = lookHigh ? BL_HoggyIsPivotArr(s, b, hArr, nAh) : BL_HoggyIsPivotArr(s, b, lArr, nAh);
         if(!isPiv) continue;
         double lvl = lookHigh ? hArr[b] : lArr[b];
         BL_HoggyEnqueue(s, lvl, g_hoggyBarCounter - b);
      }
      for(int k = 0; k < g_hqCount; k++)
      {
         if(g_hq[k].state == 0 && g_hq[k].asyncReqId == 0)
         {
            int s = g_hq[k].slot;
            if((g_hoggyBarCounter - g_hq[k].barIdx) > g_hslots[s].i2) g_hq[k].state = 3;
         }
      }
      BL_HoggyCompactQueue();
   }

   double scale    = (g_hoggyScale > 0.0) ? g_hoggyScale : BL_HoggyFallbackScale(bid);
   double armGap   = 6.75 * scale;
   double dedupTol = 1.0 * scale;
   double spreadPx = ask - bid;
   double minStopD = BL_MinStopDistance();

   MqlDateTime dt;
   TimeToStruct(now, dt);
   int  friCut      = BL_FridayCutoffSec();
   int  curSecOfDay = dt.hour * 3600 + dt.min * 60 + dt.sec;
   bool nearRoll   = BL_NearSessionBoundary(now, 300, 300);
   bool newsBlk    = BL_NewsBlocked(now);
   bool riskCapBlk = QN_RiskCapReached();
   bool canPlace   = (g_blAllowEntries && !nearRoll && !newsBlk && !riskCapBlk && QN_RiskCapAllows(1.0) &&
                      BL_TradeSessionOpen(now) && BL_SpreadOk() && !BL_InMarketClosedCooldown(now));
   bool isTester = (MQLInfoInteger(MQL_TESTER) != 0);
   ulong nowUs   = GetMicrosecondCount();
   int  sentStopsThisTick = 0;
   // Lazy per-tick book snapshot (avoids repeated PositionsTotal/OrdersTotal scans across eligible items)
   bool snapReady = false;
   int  snapOpenTotal = 0, snapPosBuy = 0, snapPosSell = 0, snapPendBuy = 0, snapPendSell = 0;

   for(int k = 0; k < g_hqCount; k++)
   {
      int st = g_hq[k].state;
      if(st == 3) continue;
      int s = g_hq[k].slot;
      bool isBuy = (g_hslots[s].dir > 0);
      double dir = isBuy ? 1.0 : -1.0;
      int i4Sec = g_hslots[s].i4;
      double itemScale = (g_hq[k].itemScale > 0.0) ? g_hq[k].itemScale : scale;

      // Live async pending-stop completion polling (non-blocking)
      if(g_hq[k].asyncReqId != 0)
      {
         ulong ordOut = 0;
         uint rcOut = 0;
         int poll = BL_PollAsyncStop(g_hq[k].asyncReqId, ordOut, rcOut, nowUs);
         if(poll == 0)
         {
            g_blTradeImminent = true;
            continue;
         }
         g_hq[k].asyncReqId = 0;
         if(poll == 1 && ordOut != 0)
         {
            g_hq[k].ticket    = ordOut;
            g_hq[k].setupTime = now;
            g_hq[k].state     = 1;
            g_hq[k].tries     = 0;
            st = 1; // fall through into state == 1 in case order already filled
         }
         else
         {
            // On timeout, reconcile against open orders AND positions before assuming failure
            ulong foundOrd = 0;
            ulong foundPos = 0;
            if(rcOut == TRADE_RETCODE_TIMEOUT)
            {
               long wantMagic = g_blMagic + g_hslots[s].magicOff;
               for(int oi = OrdersTotal() - 1; oi >= 0; oi--)
               {
                  ulong otk = OrderGetTicket(oi);
                  if(otk == 0 || OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
                  if(OrderGetInteger(ORDER_MAGIC) != wantMagic) continue;
                  if(MathAbs(OrderGetDouble(ORDER_PRICE_OPEN) - g_hq[k].entry) <= 5.0 * _Point)
                  { foundOrd = otk; break; }
               }
               if(foundOrd == 0)
               {
                  double posTol = MathMax(g_hq[k].slDist, 5.0 * _Point);
                  for(int pi = PositionsTotal() - 1; pi >= 0; pi--)
                  {
                     ulong ptk = PositionGetTicket(pi);
                     if(ptk == 0 || PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
                     if(PositionGetInteger(POSITION_MAGIC) != wantMagic) continue;
                     bool claimed = false;
                     for(int q = 0; q < g_hqCount; q++)
                        if(q != k && g_hq[q].state == 2 && g_hq[q].ticket == ptk) { claimed = true; break; }
                     if(claimed) continue;
                     if(MathAbs(PositionGetDouble(POSITION_PRICE_OPEN) - g_hq[k].entry) <= posTol)
                     { foundPos = ptk; break; }
                  }
               }
            }
            if(foundOrd != 0)
            {
               g_hq[k].ticket = foundOrd; g_hq[k].setupTime = now; g_hq[k].state = 1; g_hq[k].tries = 0;
               st = 1;
            }
            else if(foundPos != 0)
            {
               g_hq[k].setupTime = now; g_hq[k].tries = 0;
               BL_HoggyOnFill(k, foundPos, bid, ask);
               st = 2;
            }
            else
            {
               g_hq[k].lastTry = now;
               if(BL_IsTransientRetcode(rcOut)) g_hq[k].tries++;
               else g_hq[k].tries = 0;
               continue;
            }
         }
      }

      if(st == 1)
      {
         ulong ordTk = g_hq[k].ticket;
         datetime alignedCd = (datetime)((((long)now / i4Sec) + 1) * i4Sec);
         if(OrderSelect(ordTk))
         {
            double mkt = isBuy ? ask : bid;
            double distToEntry = (g_hq[k].entry - mkt) * dir;
            double nearBand = MathMax(1.5 * g_hq[k].slDist, 2.5 * itemScale);
            if(MathAbs(distToEntry) <= nearBand) g_blTradeImminent = true;

            bool expTimeHit  = ((long)(now - g_hq[k].setupTime) >= (long)g_hslots[s].i3 * 3600);
            bool friLate     = (friCut > 0 && dt.day_of_week == 5 && curSecOfDay >= friCut);
            bool spreadSpike = (g_hq[k].slDist > 0.0 &&
                                ((spreadPx > 0.65 * g_hq[k].slDist) ||
                                 (spreadPx > 0.40 * g_hq[k].slDist &&
                                  distToEntry <= MathMax(4.0 * spreadPx, 1.5 * g_hq[k].slDist))));
            if(expTimeHit || friLate || nearRoll || spreadSpike || newsBlk || riskCapBlk)
            {
               datetime targetCd = alignedCd;
               if(newsBlk) targetCd = MathMax(BL_NewsBlockUntil(now), alignedCd);
               else if(nearRoll || spreadSpike || riskCapBlk) targetCd = MathMax(now + 300, alignedCd);
               // Preserve target cooldown BEFORE async delete so live tick-2 transition honors it
               if(targetCd > g_hq[k].cooldownUntil) g_hq[k].cooldownUntil = targetCd;
               if(BL_TradeSessionOpen(now) && BL_DeleteOrder(ordTk, true))
               {
                  snapReady = false;
                  // If the order vanished because it filled (not cancelled), keep state 1 so the
                  // fill-detection path adopts the position on the next tick. Hedging position
                  // tickets equal the opening order ticket; history state is the netting fallback.
                  bool goneFilled = PositionSelectByTicket(ordTk) ||
                                    (HistoryOrderSelect(ordTk) &&
                                     HistoryOrderGetInteger(ordTk, ORDER_STATE) == ORDER_STATE_FILLED);
                  if(!goneFilled)
                  {
                     g_hq[k].state = 0;
                     g_hq[k].tries = 0;
                     g_hq[k].pendingSend = false;
                     g_hq[k].retryAt = 0;
                  }
               }
            }
            continue;
         }
         long histState = -1;
         if(HistoryOrderSelect(ordTk)) histState = HistoryOrderGetInteger(ordTk, ORDER_STATE);
         bool definitelyNotFilled = (histState == ORDER_STATE_CANCELED ||
                                     histState == ORDER_STATE_EXPIRED ||
                                     histState == ORDER_STATE_REJECTED);
         ulong posTk = 0;
         if(PositionSelectByTicket(ordTk)) posTk = ordTk;
         else if(!definitelyNotFilled)
         {
            for(int pi = PositionsTotal() - 1; pi >= 0; pi--)
            {
               ulong ptk = PositionGetTicket(pi);
               if(ptk == 0) continue;
               if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
               if(PositionGetInteger(POSITION_MAGIC) != g_blMagic + g_hslots[s].magicOff) continue;
               bool claimed = false;
               for(int q = 0; q < g_hqCount; q++)
                  if(q != k && g_hq[q].state == 2 && g_hq[q].ticket == ptk) { claimed = true; break; }
               if(!claimed) { posTk = ptk; break; }
            }
         }
         if(posTk != 0)
         {
            BL_HoggyOnFill(k, posTk, bid, ask);
         }
         else
         {
            bool wasFilled = (histState == ORDER_STATE_FILLED || histState == ORDER_STATE_PARTIAL);
            if(wasFilled)
            {
               if(isBuy ? (bid > g_hq[k].rawLvl) : (bid < g_hq[k].rawLvl)) g_hq[k].crossedRaw = true;
               double retireThresh = 1.0 * itemScale;
               if(g_hq[k].crossedRaw || BL_ClosedMoveOverThresh(ordTk, g_hq[k].openPrice, dir, retireThresh))
                  g_hq[k].state = 3;
               else
               {
                  g_hq[k].state = 0;
                  g_hq[k].cooldownUntil = MathMax(g_hq[k].cooldownUntil, alignedCd);
                  g_hq[k].tries = 0; g_hq[k].pendingSend = false; g_hq[k].retryAt = 0;
               }
            }
            else
            {
               g_hq[k].state = 0;
               g_hq[k].cooldownUntil = MathMax(g_hq[k].cooldownUntil, alignedCd);
               g_hq[k].tries = 0;
               g_hq[k].pendingSend = false;
               g_hq[k].retryAt = 0;
            }
         }
         continue;
      }

      if(st == 2)
      {
         ulong posTk = g_hq[k].ticket;
         if(PositionSelectByTicket(posTk))
         {
            if(g_hq[k].openPrice <= 0.0) g_hq[k].openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
            if(isBuy ? (bid > g_hq[k].rawLvl) : (bid < g_hq[k].rawLvl)) g_hq[k].crossedRaw = true;
            // Self-heal protection stripped by ECN-style fill or a ModifySLTP that failed in OnFill:
            // retry restoring missing SL/TP while the position is open (BL_ModifySLTP backoff throttles).
            double curSL = PositionGetDouble(POSITION_SL);
            double curTP = PositionGetDouble(POSITION_TP);
            bool needSL = (curSL <= 0.0 && g_hq[k].slDist > 0.0);
            bool needTP = (curTP <= 0.0 && g_hq[k].tpDist > 0.0);
            double openPx = PositionGetDouble(POSITION_PRICE_OPEN);
            if((needSL || needTP) && openPx > 0.0)
            {
               double wantSL = needSL ? BL_NormPrice(openPx - dir * g_hq[k].slDist) : curSL;
               double wantTP = needTP ? BL_NormPrice(openPx + dir * g_hq[k].tpDist) : curTP;
               bool slPast = needSL && (isBuy ? (bid <= wantSL + 1e-9) : (ask >= wantSL - 1e-9));
               if(slPast)
               {
                  BL_ForceVirtSL(posTk, wantSL);
                  BL_ClosePosition(posTk, "BL|slip-stop", true, true);
               }
               else BL_ModifySLTP(posTk, wantSL, wantTP, false, true, true);
            }
         }
         else
         {
            BL_HoggyPosCacheClear(posTk);
            double retireThresh = 1.0 * itemScale;
            bool retire = g_hq[k].crossedRaw || BL_ClosedMoveOverThresh(posTk, g_hq[k].openPrice, dir, retireThresh);
            if(retire) g_hq[k].state = 3;
            else
            {
               g_hq[k].state = 0;
               g_hq[k].cooldownUntil = (datetime)((((long)now / i4Sec) + 1) * i4Sec);
               g_hq[k].tries = 0;
               g_hq[k].pendingSend = false;
               g_hq[k].retryAt = 0;
            }
         }
         continue;
      }

      // st == 0 waiting
      if(!BL_HoggySlotEnabled(s)) { g_hq[k].state = 3; continue; }
      if(isBuy ? (bid > g_hq[k].rawLvl) : (bid < g_hq[k].rawLvl)) { g_hq[k].state = 3; continue; }
      if(!canPlace)
      {
         // Blocked by news/rollover/spread/session: remember to re-attempt shortly after the block lifts
         if(g_hq[k].retryAt == 0) g_hq[k].retryAt = now + SC_HOGGY_BLOCK_RETRY_SEC;
         continue;
      }
      if(now < g_hq[k].cooldownUntil) continue;
      if(friCut > 0 && dt.day_of_week == 5 && curSecOfDay >= friCut) continue;

      double entry = BL_NormPrice(g_hq[k].entry);
      double mkt = isBuy ? ask : bid;
      double gap = (entry - mkt) * dir;
      if(gap <= 0.0) { g_hq[k].pendingSend = false; g_hq[k].retryAt = 0; continue; }
      if(gap > armGap) { g_hq[k].movedAway = true; g_hq[k].pendingSend = false; g_hq[k].retryAt = 0; continue; }

      double prevMkt = isBuy ? g_hoggyPrevAsk : g_hoggyPrevBid;
      double prevGap = (entry - prevMkt) * dir;
      bool crossedIn = (g_hq[k].movedAway && g_hoggyPrevAsk > 0.0 && prevGap > armGap);
      bool newI4Bar  = (g_hoggyPrevTickTime > 0 && ((long)now / i4Sec) != ((long)g_hoggyPrevTickTime / i4Sec));
      bool retryDue  = (g_hq[k].tries > 0 && g_hq[k].tries < 5 && (long)(now - g_hq[k].lastTry) >= 1);
      bool blockDue  = (g_hq[k].retryAt > 0 && now >= g_hq[k].retryAt);
      if(!crossedIn && !newI4Bar && !retryDue && !blockDue && !g_hq[k].pendingSend) continue;
      if(blockDue) g_hq[k].retryAt = 0;
      // A pending stop must sit beyond the broker stops level; otherwise wait here for price to move away
      // instead of sending a request that the server rejects as INVALID_STOPS/INVALID_PRICE.
      if(gap <= minStopD + 1e-9) { g_hq[k].pendingSend = true; continue; }

      // Live per-tick cap: limit to 1 placement dispatch per tick
      if(!isTester && sentStopsThisTick >= 1)
      {
         g_hq[k].pendingSend = true;
         g_blTradeImminent = true;
         continue;
      }

      // Build lazy per-tick book snapshot once (only when an item is actually ready to arm)
      if(!snapReady)
      {
         snapPosBuy = BL_AllPosCount(1);
         snapPosSell = BL_AllPosCount(-1);
         snapOpenTotal = snapPosBuy + snapPosSell;
         snapPendBuy = BL_AllPendingCount(1);
         snapPendSell = BL_AllPendingCount(-1);
         snapReady = true;
      }

      // Netting account guard: allow at most 1 active order/position per direction
      int dirPos  = isBuy ? snapPosBuy  : snapPosSell;
      int dirPend = isBuy ? snapPendBuy : snapPendSell;
      if(!g_blIsHedging && (dirPos > 0 || dirPend > 0))
      {
         g_hq[k].pendingSend = false;
         g_hq[k].retryAt = now + SC_HOGGY_BLOCK_RETRY_SEC;
         continue;
      }

      if(g_blMaxTotalPos > 0 && (snapOpenTotal >= g_blMaxTotalPos || (snapOpenTotal + dirPend) >= g_blMaxTotalPos))
      {
         g_hq[k].pendingSend = false;
         g_hq[k].retryAt = now + SC_HOGGY_BLOCK_RETRY_SEC;
         continue;
      }

      double slDist = MathMax(g_hslots[s].f1 * scale, minStopD + 2.0 * spreadPx);
      double tpDist = g_hslots[s].f2 * scale;
      // Relative spread guard: never enter if spread alone exceeds 30% of SL distance
      if(spreadPx > SC_HOGGY_MAX_SPREAD_FRAC * slDist)
      {
         g_hq[k].pendingSend = false;
         g_hq[k].retryAt = now + SC_HOGGY_BLOCK_RETRY_SEC;
         continue;
      }

      // Non-overlap Best-Slot Priority & Pending Upgrade (eliminates i1=12 Slot-0/7 FIFO monopoly)
      if(!g_blAllowOverlap)
      {
         bool deferToBetter = false;
         for(int q = 0; q < g_hqCount; q++)
         {
            if(q == k || g_hq[q].state != 0 || g_hq[q].asyncReqId != 0) continue;
            int sq = g_hq[q].slot;
            if(!BL_HoggySlotEnabled(sq) || g_hslots[sq].dir != g_hslots[s].dir) continue;
            if(MathAbs(g_hq[q].entry - entry) > dedupTol) continue;
            if(now < g_hq[q].cooldownUntil) continue;
            double qGap = (g_hq[q].entry - mkt) * dir;
            if(qGap <= minStopD + 1e-9 || qGap > armGap) continue;
            double qSlDist = MathMax(g_hslots[sq].f1 * scale, minStopD + 2.0 * spreadPx);
            if(spreadPx > SC_HOGGY_MAX_SPREAD_FRAC * qSlDist) continue;
            // Only defer if the better slot is actually eligible to trigger on this tick
            double qPrevGap = (g_hq[q].entry - prevMkt) * dir;
            int qI4 = g_hslots[sq].i4;
            bool qReady = (g_hq[q].movedAway && g_hoggyPrevAsk > 0.0 && qPrevGap > armGap) ||
                          (g_hoggyPrevTickTime > 0 && ((long)now / qI4) != ((long)g_hoggyPrevTickTime / qI4)) ||
                          (g_hq[q].tries > 0 && g_hq[q].tries < 5 && (long)(now - g_hq[q].lastTry) >= 1) ||
                          (g_hq[q].retryAt > 0 && now >= g_hq[q].retryAt) ||
                          g_hq[q].pendingSend;
            if(!qReady) continue;
            // Prefer closer-to-pivot entry (smaller f0), tie-break by stronger confirmation (larger i1)
            bool qBetter = (g_hslots[sq].f0 < g_hslots[s].f0 - 1e-7) ||
                           (MathAbs(g_hslots[sq].f0 - g_hslots[s].f0) <= 1e-7 && g_hslots[sq].i1 > g_hslots[s].i1);
            if(qBetter) { deferToBetter = true; break; }
         }
         if(deferToBetter)
         {
            g_hq[k].pendingSend = false;
            g_hq[k].retryAt = now + SC_HOGGY_BLOCK_RETRY_SEC;
            continue;
         }

         int nearCnt = BL_CountSameSideNearPrice(isBuy, entry, dedupTol);
         if(nearCnt >= SC_HOGGY_MAX_AT_PRICE)
         {
            // If blocked ONLY by an unfilled weaker pending (smaller i1 & larger f0), upgrade it cleanly
            int weakIdx = -1;
            if(nearCnt == 1)
            {
               for(int q = 0; q < g_hqCount; q++)
               {
                  if(q == k || g_hq[q].state != 1 || g_hq[q].ticket == 0) continue;
                  int sq = g_hq[q].slot;
                  if(g_hslots[sq].dir != g_hslots[s].dir) continue;
                  if(MathAbs(g_hq[q].entry - entry) > dedupTol) continue;
                  bool kStronger = (g_hslots[s].i1 > g_hslots[sq].i1 && g_hslots[s].f0 < g_hslots[sq].f0 - 1e-7);
                  if(kStronger && ((g_hq[q].entry - mkt) * dir > 3.0 * spreadPx + minStopD))
                  { weakIdx = q; break; }
               }
            }
            bool weakAdvance = false;
            if(weakIdx >= 0 && OrderSelect(g_hq[weakIdx].ticket))
            {
               ulong delTk = g_hq[weakIdx].ticket;
               bool delInFlight = (!isTester && BL_IsAsyncDelInFlight(delTk, nowUs));
               bool delBackoff  = BL_InModBackoff(delTk, now);
               if(delInFlight)
               {
                  // Async delete still travelling: re-check on the next tick, don't sleep the slot
                  weakAdvance = true;
               }
               else if(!delBackoff)
               {
                  bool delOk = BL_DeleteOrder(delTk, true);
                  bool delQueued = (!isTester && BL_IsAsyncDelInFlight(delTk, nowUs));
                  if(delOk)
                  {
                     // BL_DeleteOrder also returns true when the order vanished: make sure it was cancelled,
                     // not filled. If it filled, keep state 1 so the fill path adopts the position next tick.
                     bool weakFilled = PositionSelectByTicket(delTk) ||
                                       (HistoryOrderSelect(delTk) &&
                                        HistoryOrderGetInteger(delTk, ORDER_STATE) == ORDER_STATE_FILLED);
                     if(!weakFilled)
                     {
                        g_hq[weakIdx].state = 0;
                        g_hq[weakIdx].cooldownUntil = (datetime)((((long)now / g_hslots[g_hq[weakIdx].slot].i4) + 1) * g_hslots[g_hq[weakIdx].slot].i4);
                        g_hq[weakIdx].tries = 0;
                        g_hq[weakIdx].pendingSend = false;
                        g_hq[weakIdx].retryAt = 0;
                     }
                     sentStopsThisTick++;
                     snapReady = false;
                     weakAdvance = true;
                  }
                  else if(delQueued)
                  {
                     sentStopsThisTick++;
                     snapReady = false;
                     weakAdvance = true;
                  }
               }
            }
            if(weakAdvance) g_hq[k].pendingSend = true; // place stronger slot once weak pending is gone
            else
            {
               g_hq[k].pendingSend = false;
               g_hq[k].retryAt = now + SC_HOGGY_BLOCK_RETRY_SEC;
            }
            continue;
         }
      }
      g_blTradeImminent = true;

      double sl = BL_NormPrice(entry - dir * slDist);
      double tp = BL_NormPrice(entry + dir * tpDist);
      double lots = BL_LotForOrder(isBuy ? 1 : -1, entry, sl, g_blFixedMode, g_blFixedLot, g_blRiskPct);
      if(lots <= 0.0)
      {
         g_hq[k].pendingSend = false;
         g_hq[k].retryAt = now + SC_HOGGY_BLOCK_RETRY_SEC;
         continue;
      }
      // Risk mode already validated cumulative same-side margin inside BL_MarginCapLot
      if(g_blFixedMode && !BL_MoneyOk(isBuy, lots, entry))
      {
         g_hq[k].pendingSend = false;
         g_hq[k].retryAt = now + SC_HOGGY_BLOCK_RETRY_SEC;
         continue;
      }

      int expMin = BL_HoggyExpMinutes(now, g_hslots[s].i3);
      // Too close to the Friday 22:00 expiry cap: do not send a broker expiry past the cap
      if(expMin <= 0) { g_hq[k].pendingSend = false; g_hq[k].retryAt = 0; continue; }
      ulong ord = 0;
      uint reqId = 0;
      if(BL_SendStopAsync(isBuy, lots, entry, sl, tp, g_blMagic + g_hslots[s].magicOff,
                          "BL|HOG" + IntegerToString(s), expMin, ord, reqId, dedupTol, true))
      {
         g_hq[k].openPrice   = 0.0;
         g_hq[k].slDist      = slDist;
         g_hq[k].tpDist      = tpDist;
         g_hq[k].itemScale   = scale;
         g_hq[k].itemVolMult = 1.0;
         g_hq[k].tries       = 0;
         g_hq[k].pendingSend = false;
         g_hq[k].retryAt     = 0;
         if(reqId != 0)
         {
            g_hq[k].asyncReqId = reqId;
         }
         else if(ord != 0)
         {
            g_hq[k].ticket    = ord;
            g_hq[k].setupTime = now;
            g_hq[k].state     = 1;
         }
         sentStopsThisTick++;
         snapReady = false;
      }
      else
      {
         g_hq[k].lastTry     = now;
         g_hq[k].pendingSend = false;
         g_hq[k].retryAt     = 0;
         if(BL_IsTransientRetcode(g_blLastRetcode)) g_hq[k].tries++;
         else g_hq[k].tries = 0;
      }
   }

   while(g_hqCount > 0 && g_hq[g_hqCount - 1].state == 3) g_hqCount--;

   g_hoggyPrevBid = bid;
   g_hoggyPrevAsk = ask;
   g_hoggyPrevTickTime = now;
}

//--- UBS helpers ----------------------------------------------------
void BL_InitNfpDates()
{
   if(g_nfpCount > 0) return;
   const string raw =
      "2020.01.10 2020.02.07 2020.03.06 2020.04.03 2020.05.08 2020.06.05 2020.07.02 2020.08.07 2020.09.04 2020.10.02 2020.11.06 2020.12.04 "
      "2021.01.08 2021.02.05 2021.03.05 2021.05.07 2021.06.04 2021.07.02 2021.08.06 2021.09.03 2021.10.08 2021.11.05 2021.12.03 "
      "2022.01.07 2022.02.04 2022.03.04 2022.04.01 2022.05.06 2022.06.03 2022.07.08 2022.08.05 2022.09.02 2022.10.07 2022.11.04 2022.12.02 "
      "2023.01.06 2023.02.03 2023.03.10 2023.05.05 2023.06.02 2023.07.07 2023.08.04 2023.09.01 2023.10.06 2023.11.03 2023.12.08 "
      "2024.01.05 2024.02.02 2024.03.08 2024.04.05 2024.05.03 2024.06.07 2024.07.05 2024.08.02 2024.09.06 2024.10.04 2024.11.01 2024.12.06 "
      "2025.01.10 2025.02.07 2025.03.07 2025.04.04 2025.05.02 2025.06.06 2025.07.03 2025.08.01 2025.09.05 2025.10.03 2025.11.07 2025.12.16 "
      "2026.01.09 2026.02.06 2026.03.06 2026.05.08 2026.06.05 2026.07.02 2026.08.07 2026.09.04 2026.10.02";
   string parts[];
   int n = StringSplit(raw, ' ', parts);
   g_nfpCount = 0;
   for(int i = 0; i < n && i < 128; i++)
   {
      datetime t = StringToTime(parts[i] + " 00:00");
      if(t > 0) { g_nfpDates[g_nfpCount] = t; g_nfpCount++; }
   }
}

bool BL_IsNfpDay(datetime t)
{
   BL_InitNfpDates();
   MqlDateTime dt;
   if(!TimeToStruct(t, dt)) return false;
   datetime dayStart = (datetime)((long)(t / 86400) * 86400);
   if(dayStart <= D'2026.10.02')
   {
      for(int i = 0; i < g_nfpCount; i++)
         if(g_nfpDates[i] == dayStart) return true;
      return false;
   }
   return (dt.day_of_week == 5 && dt.day < 8);
}

double BL_UbsDailyScale(datetime posOpenTime)
{
   datetime dayStart = (datetime)((long)(posOpenTime / 86400) * 86400);
   if(dayStart == g_ubsScaleDay && g_ubsScaleDay > 0) return g_ubsScaleVal;
   double scale = 1.0;
   int sh = iBarShift(_Symbol, PERIOD_D1, dayStart, false);
   if(sh >= 0)
   {
      datetime barT = iTime(_Symbol, PERIOD_D1, sh);
      int startBar = sh + ((dayStart <= barT) ? 1 : 0);
      double ranges[];
      ArrayResize(ranges, 60);
      int cnt = 0;
      for(int k = 0; k < 60; k++)
      {
         double h = iHigh(_Symbol, PERIOD_D1, startBar + k);
         double l = iLow(_Symbol, PERIOD_D1, startBar + k);
         if(h <= 0.0 || l <= 0.0) break;
         ranges[cnt++] = h - l;
      }
      if(cnt >= 20)
      {
         double prevRange = ranges[0];
         ArrayResize(ranges, cnt);
         ArraySort(ranges);
         double med = ((cnt & 1) != 0) ? ranges[cnt / 2] : (0.5 * (ranges[cnt / 2 - 1] + ranges[cnt / 2]));
         if(med > 0.0) scale = MathMax(0.5, MathMin(2.0, prevRange / med));
      }
   }
   g_ubsScaleDay = dayStart;
   g_ubsScaleVal = scale;
   return scale;
}

double BL_UbsFindPivot(bool lookHigh, double refBid, ENUM_TIMEFRAMES tf, int maxBars)
{
   if(Bars(_Symbol, tf) < maxBars + 22) return -1.0;
   for(int b = 2; b <= maxBars; b++)
   {
      double val = lookHigh ? iHigh(_Symbol, tf, b) : iLow(_Symbol, tf, b);
      double adj = lookHigh ? iHigh(_Symbol, tf, b - 1) : iLow(_Symbol, tf, b - 1);
      if(lookHigh ? (val <= adj) : (val >= adj)) continue;
      bool ok = true;
      for(int k = b + 1; k <= b + 20; k++)
      {
         double w = lookHigh ? iHigh(_Symbol, tf, k) : iLow(_Symbol, tf, k);
         if(lookHigh ? (w >= val) : (w <= val)) { ok = false; break; }
      }
      if(!ok) continue;
      for(int k = 0; k < b; k++)
      {
         double c = lookHigh ? iHigh(_Symbol, tf, k) : iLow(_Symbol, tf, k);
         if(lookHigh ? (c > val + 1e-9) : (c < val - 1e-9)) { ok = false; break; }
      }
      if(!ok) continue;
      double gap = lookHigh ? (val - refBid) : (refBid - val);
      if(gap < 20.0 - 1e-9) return -1.0;
      return val;
   }
   return -1.0;
}

void BL_UbsReconcile()
{
   g_ubsInitDone = true;
   for(int i = 0; i < 6; i++) { g_ubsPend[i] = 0; g_ubsPendPrice[i] = 0.0; g_ubsPendSetup[i] = 0; }
   for(int g = 0; g < SC_UBS_GROUPS; g++) g_ubsManaged[g] = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      long off = OrderGetInteger(ORDER_MAGIC) - (g_blMagic + 78);
      if(off < 0 || off >= SC_UBS_GROUPS) continue;
      int grp = (int)off;
      ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      int side = (ot == ORDER_TYPE_BUY_STOP || ot == ORDER_TYPE_BUY_LIMIT) ? 0 : 1;
      int slot = grp * 2 + side;
      g_ubsPend[slot] = tk;
      g_ubsPendPrice[slot] = OrderGetDouble(ORDER_PRICE_OPEN);
      g_ubsPendSetup[slot] = (datetime)OrderGetInteger(ORDER_TIME_SETUP);
   }
}

void BL_UbsManagePositions(double bid, double ask)
{
   ulong tks[64];
   int cnt = 0;
   for(int i = PositionsTotal() - 1; i >= 0 && cnt < 64; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      long off = PositionGetInteger(POSITION_MAGIC) - (g_blMagic + 78);
      if(off < 0 || off >= SC_UBS_GROUPS) continue;
      tks[cnt++] = tk;
   }
   for(int i = 0; i < cnt; i++)
   {
      ulong tk = tks[i];
      if(!PositionSelectByTicket(tk)) continue;
      int grp = (int)(PositionGetInteger(POSITION_MAGIC) - (g_blMagic + 78));
      if(grp < 0 || grp >= SC_UBS_GROUPS) continue;
      bool isBuy = ((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      double open = PositionGetDouble(POSITION_PRICE_OPEN);
      double curSL = PositionGetDouble(POSITION_SL);
      double curTP = PositionGetDouble(POSITION_TP);
      datetime openT = (datetime)PositionGetInteger(POSITION_TIME);

      bool firstSeen = (g_ubsManaged[grp] != tk);
      if(firstSeen) g_ubsManaged[grp] = tk;
      // Initial SL: one-shot floor on first sight (as reference) + retry while SL missing.
      bool needInitSL = (curSL <= 0.0) ||
                        (firstSeen && (isBuy ? (curSL < bid - 3.0) : (curSL > ask + 3.0)));
      if(needInitSL)
      {
         double initSL = NormalizeDouble(isBuy ? (bid - 3.0) : (ask + 3.0), g_blDigits);
         if(BL_ModifySLTP(tk, initSL, curTP)) curSL = initSL;
      }
      if(isBuy ? (bid <= open - 3.0 + 1e-9) : (ask >= open + 3.0 - 1e-9))
      {
         BL_ClosePosition(tk, "BL|ubs-stop", true, true);
         continue;
      }
      double profit = isBuy ? (bid - open) : (open - ask);
      if(profit >= 0.8 - 1e-9)
      {
         double scale = g_ubsScaleTrail[grp] ? BL_UbsDailyScale(openT) : 1.0;
         double candSL = NormalizeDouble(isBuy ? (bid - 0.8 * scale) : (ask + 0.8 * scale), g_blDigits);
         bool better = (curSL <= 0.0) || (isBuy ? (candSL > curSL + 0.004 - 1e-9) : (candSL < curSL - 0.004 + 1e-9));
         if(better) BL_ModifySLTP(tk, candSL, curTP);
      }
   }
}

void BL_UbsFlattenAll()
{
   for(int s = 0; s < 6; s++)
   {
      if(g_ubsPend[s] != 0) { if(BL_DeleteOrder(g_ubsPend[s], true)) g_ubsPend[s] = 0; }
   }
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      long off = OrderGetInteger(ORDER_MAGIC) - (g_blMagic + 78);
      if(off < 0 || off >= SC_UBS_GROUPS) continue;
      BL_DeleteOrder(tk, true);
   }
   ulong tks[64];
   int cnt = 0;
   for(int i = PositionsTotal() - 1; i >= 0 && cnt < 64; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      long off = PositionGetInteger(POSITION_MAGIC) - (g_blMagic + 78);
      if(off < 0 || off >= SC_UBS_GROUPS) continue;
      tks[cnt++] = tk;
   }
   for(int i = 0; i < cnt; i++) BL_ClosePosition(tks[i], "BL|ubs-nfp", true, true);
}

void BL_UbsTick(datetime now)
{
   if(((long)now % 86400) < 3720) return;
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   if(bid <= 0.0 || ask <= 0.0) return;
   if(!g_ubsInitDone) BL_UbsReconcile();

   int todSec = (int)((long)now % 86400);
   datetime dayStart = (datetime)((long)(now / 86400) * 86400);
   if(todSec >= 52800 && todSec <= 57600 && BL_IsNfpDay(now))
   {
      // Flatten repeatedly until every UBS pending/position is really gone
      // (Exec.mqh backoff prevents request spam if the broker refuses).
      if(g_ubsNfpDoneDay != dayStart) g_ubsNfpDoneDay = dayStart;
      BL_UbsFlattenAll();
      return;
   }
   if(g_ubsNfpDoneDay != 0)
   {
      g_ubsNfpDoneDay = 0;
      g_ubsForceRescan = true;
   }

   BL_UbsManagePositions(bid, ask);

   bool ubsNewsBlk = BL_NewsBlocked(now);
   bool ubsCapBlk  = QN_RiskCapReached();
   for(int slot = 0; slot < 6; slot++)
   {
      ulong tk = g_ubsPend[slot];
      if(tk == 0) continue;
      if(!OrderSelect(tk)) { g_ubsPend[slot] = 0; continue; }
      if(ubsNewsBlk || ubsCapBlk || (long)(now - g_ubsPendSetup[slot]) >= 738000)
      {
         if(BL_DeleteOrder(tk, true)) g_ubsPend[slot] = 0;
      }
   }

   long m5Bucket = (long)now / 300;
   bool m5Due = (m5Bucket != g_ubsLastM5Bucket) || g_ubsForceRescan;
   g_ubsLastM5Bucket = m5Bucket;
   if(!m5Due) return;
   g_ubsForceRescan = false;

   if(!g_blAllowEntries || ubsNewsBlk || ubsCapBlk || !QN_RiskCapAllows(1.0) || !BL_TradeSessionOpen(now) || !BL_SpreadOk()) return;

   bool grpHasOpen[SC_UBS_GROUPS];
   for(int g = 0; g < SC_UBS_GROUPS; g++) grpHasOpen[g] = false;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      long off = PositionGetInteger(POSITION_MAGIC) - (g_blMagic + 78);
      if(off >= 0 && off < SC_UBS_GROUPS) grpHasOpen[(int)off] = true;
   }

   double h1PivBuy = -2.0, h1PivSell = -2.0;
   for(int grp = 0; grp < SC_UBS_GROUPS; grp++)
   {
      if(grpHasOpen[grp]) continue;
      double pivBuy = -1.0, pivSell = -1.0;
      if(grp == 0 || grp == 1)
      {
         if(h1PivBuy < -1.5)
         {
            h1PivBuy  = BL_UbsFindPivot(true, bid, PERIOD_H1, g_ubsMaxBars[grp]);
            h1PivSell = BL_UbsFindPivot(false, bid, PERIOD_H1, g_ubsMaxBars[grp]);
         }
         pivBuy = h1PivBuy;
         pivSell = h1PivSell;
      }
      else
      {
         pivBuy  = BL_UbsFindPivot(true, bid, g_ubsTf[grp], g_ubsMaxBars[grp]);
         pivSell = BL_UbsFindPivot(false, bid, g_ubsTf[grp], g_ubsMaxBars[grp]);
      }
      double offset = g_ubsOffset[grp];
      for(int d = 0; d < 2; d++)
      {
         bool isBuy = (d == 0);
         double piv = isBuy ? pivBuy : pivSell;
         if(piv <= 0.0) continue;
         int slot = grp * 2 + d;
         double entry = NormalizeDouble(piv + (isBuy ? -offset : offset), g_blDigits);
         if(g_ubsPend[slot] != 0)
         {
            if(MathAbs(g_ubsPendPrice[slot] - entry) < 0.005) continue;
            if(!BL_DeleteOrder(g_ubsPend[slot])) continue;
            g_ubsPend[slot] = 0;
         }
         if(!BL_TotalPosAllows(isBuy ? 1 : -1)) continue;
         if(!g_blAllowOverlap && BL_CountSameSideNearPrice(isBuy, entry, BL_DefaultOverlapTol(entry)) >= 1) continue;
         double sl = NormalizeDouble(entry + (isBuy ? -3.0 : 3.0), g_blDigits);
         double tp = NormalizeDouble(entry + (isBuy ? 10.0 : -10.0), g_blDigits);
         double lots = BL_LotForOrder(isBuy ? 1 : -1, entry, sl, g_blFixedMode, g_blFixedLot, g_blRiskPct);
         if(lots <= 0.0) continue;
         if(g_blFixedMode && !BL_MoneyOk(isBuy, lots, entry)) continue;
         ulong ord = 0;
         if(BL_SendStop(isBuy, lots, entry, sl, tp, g_blMagic + 78 + grp, "BL|UBS" + IntegerToString(grp), 0, ord) && ord != 0)
         {
            g_ubsPend[slot] = ord;
            g_ubsPendPrice[slot] = entry;
            g_ubsPendSetup[slot] = now;
         }
      }
   }
}

void BL_ScalpTick(datetime now)
{
   if(BL_UseHoggy) BL_HoggyTick(now);
   if(BL_UseUbs)   BL_UbsTick(now);
}

#endif
