//+------------------------------------------------------------------+
//| ReaperEngine.mqh — Reaper Safe Multi-Pivot H1 (Groups 2,3,4,7)   |
//|  - 4 small-account-safe pivot groups (8 Buy/Sell sub-strategies, |
//|    SL90 <= $40.9), hourly H1 scan, no M1/M15 noise exit.         |
//|  - O(N) incremental monotonic stack cache on M1 (~15 ms init,    |
//|    O(60) amortized update per H1 bar).                           |
//|  - Magics: base + 52 .. base + 59 (zero collision with 0..51).   |
//+------------------------------------------------------------------+
#ifndef QN_REAPER_MQH
#define QN_REAPER_MQH

#include "StratUtil.mqh"

#define REAPER_MAGIC_OFF   52
#define REAPER_SUBS        8
#define REAPER_CAP         380000
#define REAPER_KEEP        325000
#define REAPER_POS_MAX     32

struct SReaperSub
{
   int    isBuy;
   double denom;
   double slPts;
   double tpPts;
   double s1Start;
   double s1Off;
   double s2Start;
   double s2Dist;
   double p30;
   int    minAge;
   int    pivWin;
   int    maxLook;
   int    maxPend;
   int    expHrs;
};

SReaperSub g_rpCfg[REAPER_SUBS] = {
   // Grp 2 (Sell/Buy) — magic +52, +53
   { 0, 2005.0, 10.0, 41.0, 2.10, 0.5, 14.0,  5.0, 0.73, 4254, 22307, 301470, 1, 480 },
   { 1, 2005.0, 10.0, 41.0, 2.10, 0.5, 14.0,  5.0, 1.70, 3684, 27548, 150264, 1, 480 },
   // Grp 3 (Sell/Buy) — magic +54, +55
   { 0, 2005.0,  7.0, 33.0, 1.40, 0.5,  4.0,  5.5, 1.20, 2854, 12639,  74520, 1, 432 },
   { 1, 2005.0,  7.0, 33.0, 1.40, 0.5,  4.0,  5.5, 1.30, 2908, 10502,  66240, 1, 432 },
   // Grp 4 (Sell/Buy) — magic +56, +57
   { 0, 1600.0,  8.0, 49.0, 2.10, 0.5, 13.0, 14.0, 1.00, 1861,  3808,  49125, 1, 192 },
   { 1, 1600.0,  8.0, 49.0, 2.10, 0.5, 13.0, 14.0, 0.40, 1879,  3526,  16926, 2, 192 },
   // Grp 7 (Sell/Buy) — magic +58, +59
   { 0, 2600.0, 22.5, 14.5, 1.40, 0.5, 10.0,  5.0, 1.45, 1382,  1476,   8856, 2,  60 },
   { 1, 2600.0, 22.5, 14.5, 1.40, 0.5, 10.0,  5.0, 0.07, 1399,  1520,  20385, 2,  60 }
};

//--- O(N) incremental monotonic stack rolling cache on closed M1 bars (chronological)
double   g_rpHi[];
double   g_rpLo[];
int      g_rpDomHi[];
int      g_rpDomLo[];
int      g_rpStkHi[];
int      g_rpStkLo[];
int      g_rpN          = 0;
int      g_rpTopHi      = 0;
int      g_rpTopLo      = 0;
bool     g_rpReady      = false;
datetime g_rpLastM1Time = 0;
datetime g_rpLastH1Bar  = 0;
datetime g_rpNextSyncTry = 0;

//--- Open position MFE tracker
ulong    g_rpPosTk[REAPER_POS_MAX];
double   g_rpPosMfav[REAPER_POS_MAX];
double   g_rpPosRat[REAPER_POS_MAX];
int      g_rpPosCount   = 0;

int      g_rpSigDir     = 0;
double   g_rpSigSl      = 0.0;
double   g_rpSigTp      = 0.0;
datetime g_rpSigBar     = 0;

void QN_ReaperReset()
{
   g_rpN = 0; g_rpTopHi = 0; g_rpTopLo = 0;
   g_rpReady = false; g_rpLastM1Time = 0; g_rpLastH1Bar = 0; g_rpNextSyncTry = 0;
   g_rpPosCount = 0;
   for(int i = 0; i < REAPER_POS_MAX; i++)
   {
      g_rpPosTk[i] = 0; g_rpPosMfav[i] = 0.0; g_rpPosRat[i] = 0.0;
   }
   g_rpSigDir = 0; g_rpSigSl = 0.0; g_rpSigTp = 0.0; g_rpSigBar = 0;
}

bool QN_ReaperInit()
{
   QN_ReaperReset();
   if(ArrayResize(g_rpHi,    REAPER_CAP) < REAPER_CAP) return false;
   if(ArrayResize(g_rpLo,    REAPER_CAP) < REAPER_CAP) return false;
   if(ArrayResize(g_rpDomHi, REAPER_CAP) < REAPER_CAP) return false;
   if(ArrayResize(g_rpDomLo, REAPER_CAP) < REAPER_CAP) return false;
   if(ArrayResize(g_rpStkHi, REAPER_CAP) < REAPER_CAP) return false;
   if(ArrayResize(g_rpStkLo, REAPER_CAP) < REAPER_CAP) return false;
   return true;
}

void QN_ReaperDeinit()
{
   ArrayFree(g_rpHi); ArrayFree(g_rpLo);
   ArrayFree(g_rpDomHi); ArrayFree(g_rpDomLo);
   ArrayFree(g_rpStkHi); ArrayFree(g_rpStkLo);
   g_rpN = 0; g_rpReady = false;
}

void QN_RpRebuildStacks()
{
   g_rpTopHi = 0;
   g_rpTopLo = 0;
   for(int i = 0; i < g_rpN; i++)
   {
      double vh = g_rpHi[i];
      while(g_rpTopHi > 0 && g_rpHi[g_rpStkHi[g_rpTopHi - 1]] <= vh) g_rpTopHi--;
      g_rpDomHi[i] = (g_rpTopHi == 0) ? i : (i - g_rpStkHi[g_rpTopHi - 1] - 1);
      g_rpStkHi[g_rpTopHi++] = i;

      double vl = g_rpLo[i];
      while(g_rpTopLo > 0 && g_rpLo[g_rpStkLo[g_rpTopLo - 1]] >= vl) g_rpTopLo--;
      g_rpDomLo[i] = (g_rpTopLo == 0) ? i : (i - g_rpStkLo[g_rpTopLo - 1] - 1);
      g_rpStkLo[g_rpTopLo++] = i;
   }
}

void QN_RpCompact()
{
   if(g_rpN <= REAPER_KEEP) return;
   int drop = g_rpN - REAPER_KEEP;
   for(int i = 0; i < REAPER_KEEP; i++)
   {
      g_rpHi[i] = g_rpHi[i + drop];
      g_rpLo[i] = g_rpLo[i + drop];
   }
   g_rpN = REAPER_KEEP;
   QN_RpRebuildStacks();
}

void QN_RpPushBar(double vh, double vl)
{
   if(g_rpN >= REAPER_CAP) QN_RpCompact();
   int i = g_rpN++;
   g_rpHi[i] = vh;
   g_rpLo[i] = vl;

   while(g_rpTopHi > 0 && g_rpHi[g_rpStkHi[g_rpTopHi - 1]] <= vh) g_rpTopHi--;
   g_rpDomHi[i] = (g_rpTopHi == 0) ? i : (i - g_rpStkHi[g_rpTopHi - 1] - 1);
   g_rpStkHi[g_rpTopHi++] = i;

   while(g_rpTopLo > 0 && g_rpLo[g_rpStkLo[g_rpTopLo - 1]] >= vl) g_rpTopLo--;
   g_rpDomLo[i] = (g_rpTopLo == 0) ? i : (i - g_rpStkLo[g_rpTopLo - 1] - 1);
   g_rpStkLo[g_rpTopLo++] = i;
}

void QN_RpSyncM1()
{
   if(!g_rpReady)
   {
      int avail = Bars(_Symbol, PERIOD_M1) - 1;
      if(avail < 2000) return;
      int want = MathMin(avail, REAPER_KEEP);
      MqlRates r[];
      ArraySetAsSeries(r, false);
      int got = CopyRates(_Symbol, PERIOD_M1, 1, want, r);
      if(got < 2000) return;
      g_rpN = 0; g_rpTopHi = 0; g_rpTopLo = 0;
      for(int i = 0; i < got; i++)
      {
         g_rpHi[i] = r[i].high;
         g_rpLo[i] = r[i].low;
      }
      g_rpN = got;
      QN_RpRebuildStacks();
      g_rpLastM1Time = r[got - 1].time;
      g_rpReady = true;
      return;
   }

   // Incremental update: fetch only closed M1 bars newer than g_rpLastM1Time
   int fetch = 120;
   MqlRates r[];
   ArraySetAsSeries(r, false);
   int got = CopyRates(_Symbol, PERIOD_M1, 1, fetch, r);
   if(got <= 0) return;
   if(r[0].time > g_rpLastM1Time)
   {
      // Larger gap (e.g., weekend or pause): expand fetch once
      fetch = 2000;
      got = CopyRates(_Symbol, PERIOD_M1, 1, fetch, r);
      if(got <= 0) return;
      if(r[0].time > g_rpLastM1Time)
      {
         // Offline > 33 trading hours: self-heal by re-seeding cleanly
         g_rpReady = false;
         QN_RpSyncM1();
         return;
      }
   }
   for(int i = 0; i < got; i++)
   {
      if(r[i].time <= g_rpLastM1Time) continue;
      QN_RpPushBar(r[i].high, r[i].low);
      g_rpLastM1Time = r[i].time;
   }
}

double QN_RpScanSub(int s, double m1Open, double &ratioOut)
{
   SReaperSub cfg = g_rpCfg[s];
   ratioOut = (cfg.denom > 0.0) ? (m1Open / cfg.denom) : 1.0;
   if(g_rpN <= cfg.minAge) return -1.0;
   int maxSc = MathMin(g_rpN, cfg.maxLook);
   bool isBuy = (cfg.isBuy == 1);
   double runExt = isBuy ? -1e18 : 1e18;
   for(int age = 1; age <= maxSc; age++)
   {
      int idx = g_rpN - age;
      double v = isBuy ? g_rpHi[idx] : g_rpLo[idx];
      if(isBuy)
      {
         if(v <= runExt) continue;
         runExt = v;
      }
      else
      {
         if(v >= runExt) continue;
         runExt = v;
      }
      if(age < cfg.minAge) continue;
      double rawE = isBuy ? (v - cfg.p30 * ratioOut) : (v + cfg.p30 * ratioOut);
      double entry = BL_NormPrice(rawE);
      if(isBuy)
      {
         if(entry <= m1Open) continue;
         if(g_rpDomHi[idx] >= cfg.pivWin) return entry;
      }
      else
      {
         if(entry >= m1Open) continue;
         if(g_rpDomLo[idx] >= cfg.pivWin) return entry;
      }
   }
   return -1.0;
}

void QN_RpManagePositions(double bid, double ask, datetime now)
{
   if(g_snap.valid && !g_snap.dirty && g_snap.reaperPosCount == 0 && g_rpPosCount == 0) return;
   long magicLo = g_blMagic + REAPER_MAGIC_OFF;
   long magicHi = magicLo + REAPER_SUBS - 1;
   if(!g_snap.valid || g_snap.dirty || g_snap.reaperPosCount > 0)
   {
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         ulong tk = PositionGetTicket(i);
         if(tk == 0) continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
         long mg = PositionGetInteger(POSITION_MAGIC);
         if(mg < magicLo || mg > magicHi) continue;
         int s = (int)(mg - magicLo);
         SReaperSub cfg = g_rpCfg[s];
         bool isBuy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
         int sd = isBuy ? 1 : -1;
         double entry = PositionGetDouble(POSITION_PRICE_OPEN);
         double curSl = PositionGetDouble(POSITION_SL);
         double curTp = PositionGetDouble(POSITION_TP);
         if(entry <= 0.0) continue;

         int slot = -1;
         for(int k = 0; k < REAPER_POS_MAX; k++) if(g_rpPosTk[k] == tk) { slot = k; break; }
         if(slot < 0)
         {
            for(int k = 0; k < REAPER_POS_MAX; k++) if(g_rpPosTk[k] == 0) { slot = k; break; }
            if(slot < 0) continue;
            g_rpPosTk[slot] = tk;
            double rat0 = (cfg.denom > 0.0) ? (entry / cfg.denom) : 1.0;
            g_rpPosRat[slot] = rat0;
            double recMfav = 0.0;
            // Crash/restart recovery: reconstruct MFE from M1 history & broker SL if position is older than 60s
            datetime posTime = (datetime)PositionGetInteger(POSITION_TIME);
            if(posTime > 0 && (long)(now - posTime) > 60)
            {
               if(isBuy)
               {
                  double hh[];
                  int ng = CopyHigh(_Symbol, PERIOD_M1, posTime, now, hh);
                  for(int j = 0; j < ng; j++) if((hh[j] - entry) > recMfav) recMfav = hh[j] - entry;
               }
               else
               {
                  double ll[];
                  int ng = CopyLow(_Symbol, PERIOD_M1, posTime, now, ll);
                  for(int j = 0; j < ng; j++) if(ll[j] > 0.0 && (entry - ll[j]) > recMfav) recMfav = entry - ll[j];
               }
               if(curSl > 0.0 && (curSl - entry) * (double)sd > cfg.s1Off * rat0 + 1e-6)
               {
                  double slImplied = (curSl - entry) * (double)sd + cfg.s2Dist * rat0;
                  if(slImplied > recMfav) recMfav = slImplied;
               }
            }
            g_rpPosMfav[slot] = recMfav;
            g_rpPosCount++;
         }

         double curPx = isBuy ? bid : ask;
         double fav = (curPx - entry) * (double)sd;
         if(fav > g_rpPosMfav[slot]) g_rpPosMfav[slot] = fav;
         double mfav = g_rpPosMfav[slot];
         double rat = g_rpPosRat[slot];

         // Compare against effective SL (max of broker SL & Virtual SL) to avoid redundant modify calls
         double vsl = BL_VirtGetSL(tk);
         double effSl = curSl;
         if(vsl > 0.0 && (effSl <= 0.0 || (vsl - effSl) * (double)sd > 1e-9)) effSl = vsl;

         double wantSl = effSl;
         bool changed = false;
         bool isBeStep = false;
         double eps = MathMax(0.5 * g_blTickSize, 1e-9);

         // Stage 1 BE
         if(mfav >= cfg.s1Start * rat)
         {
            double candBe = BL_NormPrice(entry + (double)sd * cfg.s1Off * rat);
            if(wantSl <= 0.0 || (candBe - wantSl) * (double)sd > eps)
            {
               wantSl = candBe;
               changed = true;
               if(curSl <= 0.0 || (curSl - entry) * (double)sd < -1e-9) isBeStep = true;
            }
         }
         // Stage 2 Trail
         if(mfav >= cfg.s2Start * rat)
         {
            double candTr = BL_NormPrice(entry + (double)sd * (mfav - cfg.s2Dist * rat));
            if((wantSl <= 0.0 || (candTr - wantSl) * (double)sd > eps) && (curPx - candTr) * (double)sd > 0.0)
            {
               wantSl = candTr;
               changed = true;
            }
         }
         if(changed) BL_ModifySLTP(tk, wantSl, curTp, false, true, isBeStep);
      }
   }

   // Clean up closed ticket slots only when tracked count > 0
   if(g_rpPosCount > 0)
   {
      for(int k = 0; k < REAPER_POS_MAX; k++)
      {
         if(g_rpPosTk[k] != 0 && !PositionSelectByTicket(g_rpPosTk[k]))
         {
            g_rpPosTk[k] = 0; g_rpPosMfav[k] = 0.0; g_rpPosRat[k] = 0.0;
            if(g_rpPosCount > 0) g_rpPosCount--;
         }
      }
   }
}

void QN_ReaperManage(datetime now)
{
   if(!g_snap.valid || g_snap.dirty)
   {
      MqlTick tk;
      if(!SymbolInfoTick(_Symbol, tk) || tk.bid <= 0.0 || tk.ask <= 0.0) return;
      QN_RpManagePositions(tk.bid, tk.ask, now);
      return;
   }
   if(!g_snap.tickOk) return;
   QN_RpManagePositions(g_snap.tick.bid, g_snap.tick.ask, now);
}

void QN_ReaperScan(datetime now)
{
   double bid = 0.0, ask = 0.0;
   if(g_snap.valid && !g_snap.dirty && g_snap.tickOk)
   {
      bid = g_snap.tick.bid; ask = g_snap.tick.ask;
   }
   else
   {
      MqlTick tk;
      if(!SymbolInfoTick(_Symbol, tk) || tk.bid <= 0.0 || tk.ask <= 0.0) return;
      bid = tk.bid; ask = tk.ask;
   }

   bool newsBlk = (g_snap.valid && !g_snap.dirty) ? g_snap.newsBlocked : BL_NewsBlocked(now);
   bool capBlk  = QN_RiskCapReached();
   if((newsBlk || capBlk) && OrdersTotal() > 0)
   {
      long mLo = g_blMagic + REAPER_MAGIC_OFF;
      long mHi = mLo + REAPER_SUBS - 1;
      for(int i = OrdersTotal() - 1; i >= 0; i--)
      {
         ulong otk = OrderGetTicket(i);
         if(otk == 0) continue;
         if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
         long mg = OrderGetInteger(ORDER_MAGIC);
         if(mg >= mLo && mg <= mHi) BL_DeleteOrder(otk, true);
      }
   }

   datetime h1T = QN_BarTimeCached(PERIOD_H1, now);
   if(h1T <= 0 || h1T == g_rpLastH1Bar) return;

   if(!g_rpReady)
   {
      if(g_rpNextSyncTry > 0 && now < g_rpNextSyncTry) return;
      g_rpNextSyncTry = now + 5;
      QN_RpSyncM1();
      if(!g_rpReady) return; // keep g_rpLastH1Bar unchanged so scan runs as soon as M1 history syncs
   }
   else
   {
      QN_RpSyncM1();
   }
   g_rpLastH1Bar = h1T;

   double m1Open = iOpen(_Symbol, PERIOD_M1, 0);
   if(m1Open <= 0.0) m1Open = bid;
   ulong nowUs = (g_snap.valid && !g_snap.dirty) ? g_snap.nowUs : GetMicrosecondCount();

   for(int s = 0; s < REAPER_SUBS; s++)
   {
      SReaperSub cfg = g_rpCfg[s];
      long magic = g_blMagic + REAPER_MAGIC_OFF + s;
      bool isBuy = (cfg.isBuy == 1);
      int sd = isBuy ? 1 : -1;
      long expSec = (long)cfg.expHrs * 3600;

      // 1. Expire old pendings & cancel on news
      for(int i = OrdersTotal() - 1; i >= 0; i--)
      {
         ulong otk = OrderGetTicket(i);
         if(otk == 0) continue;
         if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
         if(OrderGetInteger(ORDER_MAGIC) != magic) continue;
         datetime tSetup = (datetime)OrderGetInteger(ORDER_TIME_SETUP);
         if(newsBlk || (long)(now - tSetup) >= expSec)
            BL_DeleteOrder(otk, true);
      }

      if(newsBlk || capBlk) continue;
      if(!QN_SuEntryAllowed(magic, g_blMaxSpreadPts, now, 2)) continue;
      if(!QN_RiskCapAllows(1.0)) continue;

      double ratio = 1.0;
      double entry = QN_RpScanSub(s, m1Open, ratio);
      if(entry <= 0.0) continue;
      if(isBuy ? (entry <= ask) : (entry >= bid)) continue;

      // Dedup within max(tickSize, $0.15) for this sub-strategy
      double dedupGap = MathMax(g_blTickSize, 0.15);
      bool dup = false;
      for(int i = OrdersTotal() - 1; i >= 0; i--)
      {
         ulong otk = OrderGetTicket(i);
         if(otk == 0) continue;
         if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
         if(OrderGetInteger(ORDER_MAGIC) != magic) continue;
         if(MathAbs(OrderGetDouble(ORDER_PRICE_OPEN) - entry) < dedupGap) { dup = true; break; }
      }
      if(dup) continue;

      double sl = BL_NormPrice(entry - (double)sd * cfg.slPts * ratio);
      double tp = BL_NormPrice(entry + (double)sd * cfg.tpPts * ratio);
      double lots = BL_LotForOrder(sd, entry, sl, g_blFixedMode, g_blFixedLot, g_blRiskPct);
      if(lots <= 0.0 || (g_blFixedMode && !BL_MoneyOk(isBuy, lots, entry))) continue;

      ulong ord = 0;
      if(BL_SendStop(isBuy, lots, entry, sl, tp, magic, "QN|RP" + IntegerToString(s), cfg.expHrs * 60, ord) && ord != 0)
      {
         g_rpSigDir = sd; g_rpSigSl = sl; g_rpSigTp = tp; g_rpSigBar = now;
         // Trim furthest pending when active pendings for this sub-strategy exceed maxPend
         while(true)
         {
            int cnt = 0;
            ulong worstTk = 0;
            double worstPx = 0.0;
            for(int i = OrdersTotal() - 1; i >= 0; i--)
            {
               ulong otk = OrderGetTicket(i);
               if(otk == 0) continue;
               if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
               if(OrderGetInteger(ORDER_MAGIC) != magic) continue;
               if(!g_blIsTester && BL_IsAsyncDelInFlight(otk, nowUs)) continue;
               cnt++;
               double opx = OrderGetDouble(ORDER_PRICE_OPEN);
               if(worstTk == 0 || (isBuy ? (opx > worstPx) : (opx < worstPx)))
               {
                  worstTk = otk;
                  worstPx = opx;
               }
            }
            if(cnt <= cfg.maxPend || worstTk == 0) break;
            if(!BL_DeleteOrder(worstTk, true) && !(!g_blIsTester && BL_IsAsyncDelInFlight(worstTk, nowUs))) break;
         }
      }
   }
}

void QN_ReaperTick(datetime now)
{
   QN_ReaperManage(now);
   QN_ReaperScan(now);
}

#endif
