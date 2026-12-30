//+------------------------------------------------------------------+
//| SniperConvexEngine.mqh — Phase 9 Validated Sniper Convex Suite   |
//|  5 Orthogonal Tight-SL + Ultra-Long-TP / Runner Sub-Engines:     |
//|   S1 (magic +84): Core750 High-RR Stop (SL 0.30%, BE@0.8->+0.15, |
//|                   TP 8R, H4 scan, 2500m exp, 4h CD)              |
//|   S3 (magic +85): G-Host H1 Strict Swing 24/12 Stop (SL 0.30%,   |
//|                   BE@1.2->+0.15, TP 10R, 48h exp, 2h CD)         |
//|   S4 (magic +86): Dual H4+D1 Trend Pullback Reclaim (M15 EMA20,  |
//|                   12-20 UTC, hl=1, ATR14/50>=1, Pure 1:8, 1h CD) |
//|   S5 (magic +87): Dynamic Range Bar (0.15*ATR_D1) Donchian 10 +  |
//|                   Dual H4+D1, E3 Ladder (1.5/3.0/6.0R) + M15     |
//|                   Chandelier 3.5*ATR15 Open Runner, 2h CD        |
//|   S6 (magic +88): Dual H4+D1 10-Bar Brk -> Strict 1-Active-Pend  |
//|                   Limit @ EMA20 (SL 0.25%, Pure 1:8, 3h exp,2hCD)|
//|  Modes (v1.25 Enums 0, 7..8):                                    |
//|   Apex Hybrid      : Enum 0 — Flagship Penta + 0.5x SC_MODE_TRIO |
//|   SC_MODE_PENTA (2): Enum 7 — S1+S3+S4+S5+S6 (2.2/day, +1307R)   |
//|   SC_MODE_TRIO  (1): Enum 8 — S1+S3+S5 (6/6 yrs pos even @ 2.0x) |
//+------------------------------------------------------------------+
#ifndef QN_SNIPER_CONVEX_MQH
#define QN_SNIPER_CONVEX_MQH

#include "Exec.mqh"
#include "StratUtil.mqh"

#define SC_MAGIC_S1        84
#define SC_MAGIC_S3        85
#define SC_MAGIC_S4        86
#define SC_MAGIC_S5        87
#define SC_MAGIC_S6        88

#define SC_MODE_TRIO       1
#define SC_MODE_PENTA      2

#define SC_MAX_POS_SUB     2
#define SC_MAX_HOLD_SEC    (7 * 86400)
#define SC_SPREAD_MAX_PCT        0.0006   // Metals/FX/Indices spread guard (0.06% of price — unchanged on XAUUSD)
#define SC_SPREAD_MAX_PCT_CRYPTO 0.0025   // 24/7 Crypto spread guard (0.25% of price; Vantage ETHUSD/BTCUSD compatible)

#define SC_S1_EXP_MIN      2500
#define SC_S3_EXP_MIN      2880
#define SC_S6_EXP_MIN      180

#define SC_CD_S1_SEC       (4 * 3600)
#define SC_CD_S3_SEC       (2 * 3600)
#define SC_CD_S4_SEC       (1 * 3600)
#define SC_CD_S5_SEC       (2 * 3600)
#define SC_CD_S6_SEC       (2 * 3600)

#define SC_RB_RING         16
#define SC_TR_MAX          24

//--- engine state
int      g_scMode          = 0;
double   g_scRiskMult      = 1.0;
bool     g_scCdRestored    = false;
datetime g_scLastEntry[5];           // 0:S1, 1:S3, 2:S4, 3:S5, 4:S6
datetime g_scLastH4Bar     = 0;
datetime g_scLastH1Bar     = 0;
datetime g_scLastM15Bar    = 0;
datetime g_scLastD1Bar     = 0;
datetime g_scLastTrailM15  = 0;
double   g_scCachedAtr15   = 0.0;
datetime g_scS3LastHiT     = 0;
datetime g_scS3LastLoT     = 0;
datetime g_scRbWarmStart   = 0;

//--- indicator handles (8 total, strictly closed shift >= 1)
int      hScEma20H4        = INVALID_HANDLE;
int      hScEma50H4        = INVALID_HANDLE;
int      hScEma20D1        = INVALID_HANDLE;
int      hScEma50D1        = INVALID_HANDLE;
int      hScEma20M15       = INVALID_HANDLE;
int      hScAtr15          = INVALID_HANDLE;
int      hScAtr50M15       = INVALID_HANDLE;
int      hScAtrD1          = INVALID_HANDLE;

//--- S5 Dynamic Range Bar state (O(1) hot path)
double   g_scRbThr         = 0.0;
double   g_scRbO           = 0.0;
double   g_scRbH           = 0.0;
double   g_scRbL           = 0.0;
bool     g_scRbInit        = false;
bool     g_scRbWarm        = false;
double   g_scRbRingH[SC_RB_RING];
double   g_scRbRingL[SC_RB_RING];
double   g_scRbRingC[SC_RB_RING];
int      g_scRbHead        = 0;
int      g_scRbCount       = 0;

//--- lightweight per-position BE / Ladder / Chandelier tracker (restart-safe)
ulong    g_scTrTk[SC_TR_MAX];
double   g_scTrRisk[SC_TR_MAX];
double   g_scTrMfe[SC_TR_MAX];

//--- SignalFx read-only telemetry
int      g_scSigDir        = 0;
double   g_scLastBuyLvl    = 0.0;
double   g_scLastSellLvl   = 0.0;
int      g_scDualBias      = 0;

long QN_ScMagic(int idx)
{
   return g_blMagic + (SC_MAGIC_S1 + idx);
}

int QN_ScCdSec(int idx)
{
   if(idx == 0) return SC_CD_S1_SEC;
   if(idx == 1) return SC_CD_S3_SEC;
   if(idx == 2) return SC_CD_S4_SEC;
   if(idx == 3) return SC_CD_S5_SEC;
   return SC_CD_S6_SEC;
}

string QN_ScComment(string tag)
{
   return ((g_scRiskMult < 0.99) ? "QN|SCH_" : "QN|SC_") + tag;
}

double QN_ScMinSlDist(double refPrice, const MqlTick &tk)
{
   double spr = MathMax(0.0, tk.ask - tk.bid);
   double d1  = 15.0 * spr;
   double d2  = refPrice * 0.0008;
   double d3  = BL_MinStopDistance() * 2.0;
   double m   = MathMax(MathMax(d1, d2), d3);
   return MathMax(m, 10.0 * _Point);
}

void QN_ScDeinit()
{
   if(hScEma20H4  != INVALID_HANDLE) { IndicatorRelease(hScEma20H4);  hScEma20H4  = INVALID_HANDLE; }
   if(hScEma50H4  != INVALID_HANDLE) { IndicatorRelease(hScEma50H4);  hScEma50H4  = INVALID_HANDLE; }
   if(hScEma20D1  != INVALID_HANDLE) { IndicatorRelease(hScEma20D1);  hScEma20D1  = INVALID_HANDLE; }
   if(hScEma50D1  != INVALID_HANDLE) { IndicatorRelease(hScEma50D1);  hScEma50D1  = INVALID_HANDLE; }
   if(hScEma20M15 != INVALID_HANDLE) { IndicatorRelease(hScEma20M15); hScEma20M15 = INVALID_HANDLE; }
   if(hScAtr15    != INVALID_HANDLE) { IndicatorRelease(hScAtr15);    hScAtr15    = INVALID_HANDLE; }
   if(hScAtr50M15 != INVALID_HANDLE) { IndicatorRelease(hScAtr50M15); hScAtr50M15 = INVALID_HANDLE; }
   if(hScAtrD1    != INVALID_HANDLE) { IndicatorRelease(hScAtrD1);    hScAtrD1    = INVALID_HANDLE; }
}

void QN_ScResetState()
{
   for(int i = 0; i < 5; i++) g_scLastEntry[i] = 0;
   g_scCdRestored   = g_blIsTester;
   g_scLastH4Bar    = 0;
   g_scLastH1Bar    = 0;
   g_scLastM15Bar   = 0;
   g_scLastD1Bar    = 0;
   g_scLastTrailM15 = 0;
   g_scCachedAtr15  = 0.0;
   g_scS3LastHiT    = 0;
   g_scS3LastLoT    = 0;
   g_scRbWarmStart  = 0;
   g_scRbThr        = 0.0;
   g_scRbO          = 0.0;
   g_scRbH          = 0.0;
   g_scRbL          = 0.0;
   g_scRbInit       = false;
   g_scRbWarm       = false;
   g_scRbHead       = 0;
   g_scRbCount      = 0;
   for(int i = 0; i < SC_RB_RING; i++) { g_scRbRingH[i] = 0.0; g_scRbRingL[i] = 0.0; g_scRbRingC[i] = 0.0; }
   for(int i = 0; i < SC_TR_MAX; i++)  { g_scTrTk[i] = 0; g_scTrRisk[i] = 0.0; g_scTrMfe[i] = 0.0; }
   g_scSigDir       = 0;
   g_scLastBuyLvl   = 0.0;
   g_scLastSellLvl  = 0.0;
   g_scDualBias     = 0;
}

void QN_ScRestoreCooldowns()
{
   if(g_scCdRestored) return;
   if(g_blIsTester) { g_scCdRestored = true; return; }
   if(!TerminalInfoInteger(TERMINAL_CONNECTED) || AccountInfoInteger(ACCOUNT_LOGIN) <= 0) return;
   datetime tNow = TimeCurrent();
   if(tNow <= 72 * 3600) return;
   g_scCdRestored = true;
   if(HistorySelect(tNow - 72 * 3600, tNow))
   {
      int nd = HistoryDealsTotal();
      for(int i = nd - 1; i >= 0; i--)
      {
         ulong dtk = HistoryDealGetTicket(i);
         if(dtk == 0) continue;
         if(HistoryDealGetString(dtk, DEAL_SYMBOL) != _Symbol) continue;
         long off = HistoryDealGetInteger(dtk, DEAL_MAGIC) - g_blMagic;
         if(off < SC_MAGIC_S1 || off > SC_MAGIC_S6) continue;
         if((ENUM_DEAL_ENTRY)HistoryDealGetInteger(dtk, DEAL_ENTRY) != DEAL_ENTRY_IN) continue;
         int idx = (int)(off - SC_MAGIC_S1);
         datetime dt = (datetime)HistoryDealGetInteger(dtk, DEAL_TIME);
         if(dt > g_scLastEntry[idx]) g_scLastEntry[idx] = dt;
      }
   }
}

void QN_ScOnFillDeal(const ulong deal)
{
   if(!HistoryDealSelect(deal)) return;
   long off = HistoryDealGetInteger(deal, DEAL_MAGIC) - g_blMagic;
   if(off < SC_MAGIC_S1 || off > SC_MAGIC_S6) return;
   int idx = (int)(off - SC_MAGIC_S1);
   datetime dt = (datetime)HistoryDealGetInteger(deal, DEAL_TIME);
   if(dt > g_scLastEntry[idx]) g_scLastEntry[idx] = dt;
}

bool QN_ScInit(int mode, double riskMult = 1.0)
{
   QN_ScDeinit();
   QN_ScResetState();
   g_scMode     = mode;
   g_scRiskMult = (riskMult > 0.0) ? riskMult : 1.0;

   hScEma20H4  = iMA(_Symbol, PERIOD_H4,  20, 0, MODE_EMA, PRICE_CLOSE);
   hScEma50H4  = iMA(_Symbol, PERIOD_H4,  50, 0, MODE_EMA, PRICE_CLOSE);
   hScEma20D1  = iMA(_Symbol, PERIOD_D1,  20, 0, MODE_EMA, PRICE_CLOSE);
   hScEma50D1  = iMA(_Symbol, PERIOD_D1,  50, 0, MODE_EMA, PRICE_CLOSE);
   hScAtr15    = iATR(_Symbol, PERIOD_M15, 14);
   hScAtrD1    = iATR(_Symbol, PERIOD_D1,  14);
   bool ok = (hScEma20H4 != INVALID_HANDLE && hScEma50H4 != INVALID_HANDLE &&
              hScEma20D1 != INVALID_HANDLE && hScEma50D1 != INVALID_HANDLE &&
              hScAtr15   != INVALID_HANDLE && hScAtrD1   != INVALID_HANDLE);
   if(mode == SC_MODE_PENTA)
   {
      hScEma20M15 = iMA(_Symbol, PERIOD_M15, 20, 0, MODE_EMA, PRICE_CLOSE);
      hScAtr50M15 = iATR(_Symbol, PERIOD_M15, 50);
      ok = ok && (hScEma20M15 != INVALID_HANDLE && hScAtr50M15 != INVALID_HANDLE);
   }
   if(!ok) { QN_ScDeinit(); return false; }
   QN_ScRestoreCooldowns();
   return true;
}

//--- Dual H4+D1 EMA(20/50) trend alignment (strictly closed shift 1)
int QN_ScDualTrendDir()
{
   double f4[1], s4[1], fd[1], sd[1];
   if(CopyBuffer(hScEma20H4, 0, 1, 1, f4) != 1) return 0;
   if(CopyBuffer(hScEma50H4, 0, 1, 1, s4) != 1) return 0;
   if(CopyBuffer(hScEma20D1, 0, 1, 1, fd) != 1) return 0;
   if(CopyBuffer(hScEma50D1, 0, 1, 1, sd) != 1) return 0;
   int d4 = (f4[0] > s4[0]) ? 1 : ((f4[0] < s4[0]) ? -1 : 0);
   int dd = (fd[0] > sd[0]) ? 1 : ((fd[0] < sd[0]) ? -1 : 0);
   g_scDualBias = (d4 != 0 && d4 == dd) ? d4 : 0;
   return g_scDualBias;
}

bool QN_ScEntryAllowed(int idx, double refPrice, datetime now, const MqlTick &tk)
{
   if(!g_blAllowEntries) return false;
   if(BL_NewsBlocked(now)) return false;
   if(!BL_TradeSessionOpen(now) || BL_InMarketClosedCooldown(now)) return false;
   if(!BL_SpreadOk()) return false;
   if(refPrice <= 0.0 || tk.ask <= 0.0 || tk.bid <= 0.0) return false;
   double maxSprPct = QN_IsCrypto247() ? SC_SPREAD_MAX_PCT_CRYPTO : SC_SPREAD_MAX_PCT;
   if((tk.ask - tk.bid) > refPrice * maxSprPct) return false;
   if(!QN_SuTotalPosAllows()) return false;
   long mg = QN_ScMagic(idx);
   if(QN_SuPosCount(mg) >= SC_MAX_POS_SUB) return false;
   if(g_scLastEntry[idx] > 0 && (long)(now - g_scLastEntry[idx]) < QN_ScCdSec(idx)) return false;
   if(!QN_RiskCapAllows(g_scRiskMult)) return false;
   return true;
}

//--- delete expired GTC pending orders for a sub-engine & optionally check if an active pending exists
int QN_ScCountAndPurgePendings(long magic, int sideFilter, int expSec, datetime now,
                               ulong &firstTk, double &firstPx)
{
   firstTk = 0; firstPx = 0.0;
   int cnt = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(OrderGetInteger(ORDER_MAGIC) != magic) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      int dir = (ot == ORDER_TYPE_BUY_STOP || ot == ORDER_TYPE_BUY_LIMIT) ? 1 :
                ((ot == ORDER_TYPE_SELL_STOP || ot == ORDER_TYPE_SELL_LIMIT) ? -1 : 0);
      if(dir == 0) continue;
      if(sideFilter != 0 && dir != sideFilter) continue;
      datetime setupT = (datetime)OrderGetInteger(ORDER_TIME_SETUP);
      if(expSec > 0 && setupT > 0 && (long)(now - setupT) >= (long)expSec)
      {
         BL_DeleteOrder(tk, true);
         continue;
      }
      cnt++;
      if(firstTk == 0) { firstTk = tk; firstPx = OrderGetDouble(ORDER_PRICE_OPEN); }
   }
   return cnt;
}

//--- S5 Range Bar helpers (push closed bar + M1 warmup)
void QN_ScRbPush(double bh, double bl, double bc)
{
   g_scRbRingH[g_scRbHead] = bh;
   g_scRbRingL[g_scRbHead] = bl;
   g_scRbRingC[g_scRbHead] = bc;
   g_scRbHead = (g_scRbHead + 1) % SC_RB_RING;
   if(g_scRbCount < SC_RB_RING) g_scRbCount++;
}

double QN_ScRbAt(int backIdx, int field) // backIdx=0 is most recent closed bar
{
   int pos = (g_scRbHead - 1 - backIdx + SC_RB_RING * 4) % SC_RB_RING;
   if(field == 0) return g_scRbRingH[pos];
   if(field == 1) return g_scRbRingL[pos];
   return g_scRbRingC[pos];
}

void QN_ScRbRefreshThr(datetime now, const MqlTick &tk)
{
   datetime d1 = QN_BarTimeCached(PERIOD_D1, now);
   if(d1 > 0 && d1 == g_scLastD1Bar && g_scRbThr > 0.0) return;
   double atrD[1];
   if(CopyBuffer(hScAtrD1, 0, 1, 1, atrD) == 1 && atrD[0] > 0.0)
   {
      double mid = 0.5 * (tk.bid + tk.ask);
      double minSl = QN_ScMinSlDist(mid, tk);
      g_scRbThr = MathMax(minSl, 0.15 * atrD[0]);
      if(d1 > 0) g_scLastD1Bar = d1;
   }
}

void QN_ScRbWarmup(datetime now, const MqlTick &tk)
{
   if(g_scRbWarm) return;
   QN_ScRbRefreshThr(now, tk);
   if(g_scRbThr <= 0.0) return;
   MqlRates r[];
   ArraySetAsSeries(r, false); // chronological: r[0] oldest -> r[n-1] newest closed M1 bar
   int n = CopyRates(_Symbol, PERIOD_M1, 1, 1440, r);
   if(n <= 0)
   {
      if(!g_blIsTester)
      {
         if(g_scRbWarmStart == 0) g_scRbWarmStart = now;
         if((long)(now - g_scRbWarmStart) < 30) return; // retry up to 30s on live cold boot
      }
      double mid = 0.5 * (tk.bid + tk.ask);
      g_scRbO = mid; g_scRbH = mid; g_scRbL = mid;
      g_scRbInit = true; g_scRbWarm = true;
      return;
   }
   double o = r[0].open, h = o, l = o;
   double pts[4];
   for(int i = 0; i < n; i++)
   {
      pts[0] = r[i].open;
      if(r[i].close >= r[i].open) { pts[1] = r[i].low;  pts[2] = r[i].high; }
      else                        { pts[1] = r[i].high; pts[2] = r[i].low;  }
      pts[3] = r[i].close;
      for(int p = 0; p < 4; p++)
      {
         double v = pts[p];
         if(v > h) h = v;
         if(v < l) l = v;
         if((h - l) >= g_scRbThr)
         {
            QN_ScRbPush(h, l, v);
            o = v; h = v; l = v;
         }
      }
   }
   g_scRbO = o; g_scRbH = h; g_scRbL = l;
   g_scRbInit = true;
   g_scRbWarm = true;
}

//--- S5 tick-by-tick Range Bar update & breakout entry (O(1) hot path)
void QN_ScS5Tick(datetime now, const MqlTick &tk)
{
   if(!g_scRbWarm) QN_ScRbWarmup(now, tk);
   QN_ScRbRefreshThr(now, tk);
   if(g_scRbThr <= 0.0) return;

   double mid = 0.5 * (tk.bid + tk.ask);
   if(!g_scRbInit) { g_scRbO = mid; g_scRbH = mid; g_scRbL = mid; g_scRbInit = true; return; }
   if(mid > g_scRbH) g_scRbH = mid;
   if(mid < g_scRbL) g_scRbL = mid;
   if((g_scRbH - g_scRbL) < g_scRbThr) return;

   // Range bar just closed! Evaluate Donchian 10 against prev 10 closed bars BEFORE pushing
   double curH = g_scRbH, curL = g_scRbL, curC = mid;
   int side = 0;
   if(g_scRbCount >= 10)
   {
      double hh = QN_ScRbAt(0, 0), ll = QN_ScRbAt(0, 1);
      for(int k = 1; k < 10; k++)
      {
         double hk = QN_ScRbAt(k, 0);
         double lk = QN_ScRbAt(k, 1);
         if(hk > hh) hh = hk;
         if(lk < ll) ll = lk;
      }
      if(curC > hh) side = 1;
      else if(curC < ll) side = -1;
   }
   // Compute 2-bar swing extreme including current bar & prev 2 closed bars
   double swL = curL, swH = curH;
   int nPrev = MathMin(g_scRbCount, 2);
   for(int k = 0; k < nPrev; k++)
   {
      double lk = QN_ScRbAt(k, 1);
      double hk = QN_ScRbAt(k, 0);
      if(lk < swL) swL = lk;
      if(hk > swH) swH = hk;
   }
   QN_ScRbPush(curH, curL, curC);
   g_scRbO = mid; g_scRbH = mid; g_scRbL = mid;

   if(side == 0) return;
   if(QN_SuUtcHour(now) >= 21) return;
   int bias = QN_ScDualTrendDir();
   if(bias != side) return;
   if(!QN_ScEntryAllowed(3, curC, now, tk)) return;

   double spr = MathMax(0.0, tk.ask - tk.bid);
   double buf = MathMax(2.0 * spr, curC * 0.00018);
   double entryPx = (side > 0) ? tk.ask : tk.bid;
   double slPx = (side > 0) ? (swL - buf) : (swH + buf);
   double slDist = MathAbs(entryPx - slPx);
   double minSl = QN_ScMinSlDist(curC, tk);
   if(slDist < minSl || slDist > curC * 0.0050) return;

   double lots = QN_SuScaledLots(side, entryPx, slPx, g_scRiskMult);
   if(lots <= 0.0) return;
   if(g_blFixedMode && !BL_MoneyOk(side > 0, lots, entryPx)) return;
   ulong pos = 0;
   if(BL_SendMarket(side > 0, lots, slPx, 0.0, QN_ScMagic(3), QN_ScComment("S5_RB"), pos))
   {
      g_scLastEntry[3] = now;
      g_scSigDir = side;
   }
}

//--- TIER 1: Fast O(1) position protection (BE+0.15R for S1/S3, E3 Ladder + M15 Chandelier for S5, 7d max hold)
void QN_ScTickProtect(datetime now)
{
   if(!g_scCdRestored) QN_ScRestoreCooldowns();
   MqlTick tk;
   if(g_snap.valid && !g_snap.dirty && g_snap.tickOk) tk = g_snap.tick;
   else if(!SymbolInfoTick(_Symbol, tk) || tk.bid <= 0.0 || tk.ask <= 0.0) return;

   // S5 tick-level Range Bar update (5 scalar ops on hot ticks)
   QN_ScS5Tick(now, tk);

   // O(1) skip position management whenever no Sniper Convex positions are open
   if(g_snap.valid && !g_snap.dirty && g_snap.scPosCount == 0) return;

   datetime m15Bar = QN_BarTimeCached(PERIOD_M15, now);
   if(m15Bar > 0 && m15Bar != g_scLastTrailM15)
   {
      double ab[1];
      if(CopyBuffer(hScAtr15, 0, 1, 1, ab) == 1 && ab[0] > 0.0)
      {
         g_scCachedAtr15  = ab[0];
         g_scLastTrailM15 = m15Bar;
      }
   }
   double atr15 = g_scCachedAtr15;

   double minDist = BL_MinStopDistance();
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tkt = PositionGetTicket(i);
      if(tkt == 0) continue;
      long off = PositionGetInteger(POSITION_MAGIC) - g_blMagic;
      if(off < SC_MAGIC_S1 || off > SC_MAGIC_S6) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;

      datetime posTime = (datetime)PositionGetInteger(POSITION_TIME);
      if(posTime > 0 && (long)(now - posTime) >= SC_MAX_HOLD_SEC)
      {
         BL_ClosePosition(tkt, "QN|SC_MAXHOLD", true, false);
         continue;
      }

      // S4 (+86) and S6 (+88) are Pure Set-and-Forget 1:8 TP (no BE or trail)
      if(off == SC_MAGIC_S4 || off == SC_MAGIC_S6) continue;

      bool isBuy = ((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      int dir = isBuy ? 1 : -1;
      double entry = PositionGetDouble(POSITION_PRICE_OPEN);
      double curSL = PositionGetDouble(POSITION_SL);
      double curTP = PositionGetDouble(POSITION_TP);
      if(entry <= 0.0) continue;

      // Locate or allocate tracker slot (with crash/restart DEAL_SL + M5 MFE recovery)
      int slot = -1;
      for(int s = 0; s < SC_TR_MAX; s++) if(g_scTrTk[s] == tkt) { slot = s; break; }
      if(slot < 0)
      {
         for(int s2 = 0; s2 < SC_TR_MAX; s2++) if(g_scTrTk[s2] == 0) { slot = s2; break; }
         if(slot < 0) continue;
         double initSl = 0.0;
         if(HistorySelectByPosition((long)tkt))
         {
            int nd = HistoryDealsTotal();
            for(int d = 0; d < nd; d++)
            {
               ulong dtk = HistoryDealGetTicket(d);
               if(dtk == 0) continue;
               if((ENUM_DEAL_ENTRY)HistoryDealGetInteger(dtk, DEAL_ENTRY) == DEAL_ENTRY_IN)
               {
                  double dsl = HistoryDealGetDouble(dtk, DEAL_SL);
                  if(dsl > 0.0) { initSl = dsl; break; }
               }
            }
         }
         double risk = 0.0;
         if(initSl > 0.0) risk = MathAbs(entry - initSl);
         else if(curSL > 0.0 && MathAbs(curSL - entry) > 1e-9) risk = MathAbs(entry - curSL);
         else risk = entry * 0.0030;

         double recMfe = entry;
         datetime m5t = iTime(_Symbol, PERIOD_M5, 1);
         if(posTime > 0 && (long)(now - posTime) > 300 && m5t >= posTime)
         {
            if(isBuy)
            {
               double hh[];
               int ng = CopyHigh(_Symbol, PERIOD_M5, posTime, m5t, hh);
               for(int j = 0; j < ng; j++) if(hh[j] > recMfe) recMfe = hh[j];
            }
            else
            {
               double ll[];
               int ng = CopyLow(_Symbol, PERIOD_M5, posTime, m5t, ll);
               for(int j = 0; j < ng; j++) if(ll[j] > 0.0 && ll[j] < recMfe) recMfe = ll[j];
            }
         }
         g_scTrTk[slot]   = tkt;
         g_scTrRisk[slot] = risk;
         g_scTrMfe[slot]  = recMfe;
      }

      double risk = g_scTrRisk[slot];
      if(risk <= 1e-9) continue;
      double curPx = isBuy ? tk.bid : tk.ask;
      if(isBuy) { if(curPx > g_scTrMfe[slot]) g_scTrMfe[slot] = curPx; }
      else      { if(curPx < g_scTrMfe[slot]) g_scTrMfe[slot] = curPx; }
      double mfeR = (g_scTrMfe[slot] - entry) * dir / risk;

      // Idempotent target SL computation from mfeR (never permanently skips BE/Ladder on transient fail)
      double vsl = BL_VirtGetSL(tkt);
      double effSL = curSL;
      if(vsl > 0.0 && (effSL <= 0.0 || (isBuy ? (vsl > effSL) : (vsl < effSL))))
         effSL = vsl;

      double wantSL = effSL;
      bool   isStepUpgrade = false;
      if(off == SC_MAGIC_S1)
      {
         if(mfeR >= 0.80)
         {
            double c = entry + dir * 0.15 * risk;
            if((isBuy && c > wantSL) || (!isBuy && (wantSL <= 0.0 || c < wantSL))) { wantSL = c; isStepUpgrade = true; }
         }
      }
      else if(off == SC_MAGIC_S3)
      {
         if(mfeR >= 1.20)
         {
            double c = entry + dir * 0.15 * risk;
            if((isBuy && c > wantSL) || (!isBuy && (wantSL <= 0.0 || c < wantSL))) { wantSL = c; isStepUpgrade = true; }
         }
      }
      else if(off == SC_MAGIC_S5)
      {
         if(mfeR >= 1.50)
         {
            double c = entry + dir * 0.15 * risk;
            if((isBuy && c > wantSL) || (!isBuy && (wantSL <= 0.0 || c < wantSL))) { wantSL = c; isStepUpgrade = true; }
         }
         if(mfeR >= 3.00)
         {
            double c = entry + dir * 1.00 * risk;
            if((isBuy && c > wantSL) || (!isBuy && (wantSL <= 0.0 || c < wantSL))) { wantSL = c; isStepUpgrade = true; }
         }
         if(mfeR >= 6.00)
         {
            double c = entry + dir * 3.00 * risk;
            if((isBuy && c > wantSL) || (!isBuy && (wantSL <= 0.0 || c < wantSL))) { wantSL = c; isStepUpgrade = true; }
         }
         if(atr15 > 0.0 && mfeR >= 2.50)
         {
            double c = g_scTrMfe[slot] - dir * 3.50 * atr15;
            if((isBuy && c > wantSL) || (!isBuy && (wantSL <= 0.0 || c < wantSL))) { wantSL = c; isStepUpgrade = false; }
         }
      }

      if(wantSL > 0.0)
      {
         double normSL = BL_NormPrice(wantSL);
         double eps = MathMax(2.0 * _Point, g_blTickSize);
         bool better = isBuy ? (effSL <= 0.0 || normSL > effSL + eps)
                             : (effSL <= 0.0 || normSL < effSL - eps);
         if(better)
         {
            bool okDist = isBuy ? (normSL <= tk.bid - minDist - _Point)
                                : (normSL >= tk.ask + minDist + _Point);
            if(okDist && !BL_IsPositionFrozen(tkt, tk))
            {
               if(!BL_ModifySLTP(tkt, normSL, curTP, false, true, isStepUpgrade))
                  BL_ForceVirtSL(tkt, normSL);
            }
            else
               BL_ForceVirtSL(tkt, normSL);
         }
      }
   }

   // Garbage-collect closed tickets
   for(int s = 0; s < SC_TR_MAX; s++)
   {
      if(g_scTrTk[s] != 0 && !PositionSelectByTicket(g_scTrTk[s]))
      {
         g_scTrTk[s] = 0; g_scTrRisk[s] = 0.0; g_scTrMfe[s] = 0.0;
      }
   }
}

//--- S1: Core750 High-RR Stop (H4 scan)
void QN_ScScanS1(datetime now, const MqlTick &tk)
{
   datetime h4 = QN_BarTimeCached(PERIOD_H4, now);
   if(h4 <= 0 || h4 == g_scLastH4Bar) return;

   double hh[], ll[];
   if(CopyHigh(_Symbol, PERIOD_M15, 1, 750, hh) < 750) return;
   if(CopyLow(_Symbol,  PERIOD_M15, 1, 750, ll) < 750) return;
   g_scLastH4Bar = h4;

   long mg = QN_ScMagic(0);
   ulong bTk = 0, sTk = 0; double bPx = 0.0, sPx = 0.0;
   QN_ScCountAndPurgePendings(mg,  1, SC_S1_EXP_MIN * 60, now, bTk, bPx);
   QN_ScCountAndPurgePendings(mg, -1, SC_S1_EXP_MIN * 60, now, sTk, sPx);

   double buyLvl = hh[0], sellLvl = ll[0];
   for(int i = 1; i < 750; i++)
   {
      if(hh[i] > buyLvl)  buyLvl  = hh[i];
      if(ll[i] < sellLvl) sellLvl = ll[i];
   }
   g_scLastBuyLvl = buyLvl; g_scLastSellLvl = sellLvl;

   double op = iOpen(_Symbol, PERIOD_H4, 0);
   if(op <= 0.0) op = 0.5 * (tk.bid + tk.ask);
   double md = op * 0.0005;
   double minSl = QN_ScMinSlDist(op, tk);

   if(!QN_ScEntryAllowed(0, op, now, tk)) return;

   if(buyLvl >= op + md)
   {
      bool needNew = (bTk == 0 || MathAbs(bPx - buyLvl) > buyLvl * 0.0001);
      if(needNew)
      {
         double slDist = MathMax(minSl, buyLvl * 0.0030);
         double sl = buyLvl - slDist;
         double tp = buyLvl + 8.0 * slDist;
         double lots = QN_SuScaledLots(1, buyLvl, sl, g_scRiskMult);
         if(lots > 0.0 && (!g_blFixedMode || BL_MoneyOk(true, lots, buyLvl)))
         {
            if(bTk > 0) BL_DeleteOrder(bTk, false);
            ulong ord = 0;
            BL_SendStop(true, lots, buyLvl, sl, tp, mg, QN_ScComment("S1_B"), SC_S1_EXP_MIN, ord);
         }
      }
   }
   if(sellLvl <= op - md)
   {
      bool needNew = (sTk == 0 || MathAbs(sPx - sellLvl) > sellLvl * 0.0001);
      if(needNew)
      {
         double slDist = MathMax(minSl, sellLvl * 0.0030);
         double sl = sellLvl + slDist;
         double tp = sellLvl - 8.0 * slDist;
         double lots = QN_SuScaledLots(-1, sellLvl, sl, g_scRiskMult);
         if(lots > 0.0 && (!g_blFixedMode || BL_MoneyOk(false, lots, sellLvl)))
         {
            if(sTk > 0) BL_DeleteOrder(sTk, false);
            ulong ord = 0;
            BL_SendStop(false, lots, sellLvl, sl, tp, mg, QN_ScComment("S1_S"), SC_S1_EXP_MIN, ord);
         }
      }
   }
}

//--- S3: G-Host H1 Strict Swing 24/12 Stop (H1 scan)
void QN_ScScanS3(datetime now, const MqlTick &tk)
{
   datetime h1 = QN_BarTimeCached(PERIOD_H1, now);
   if(h1 <= 0 || h1 == g_scLastH1Bar) return;

   // Strictly closed H1 bars shift 1..37: index 12 is shift=13 (12 newer: 0..11, 24 older: 13..36)
   double hh[], ll[];
   ArraySetAsSeries(hh, true);
   ArraySetAsSeries(ll, true);
   if(CopyHigh(_Symbol, PERIOD_H1, 1, 37, hh) < 37) return;
   if(CopyLow(_Symbol,  PERIOD_H1, 1, 37, ll) < 37) return;
   double c1 = iClose(_Symbol, PERIOD_H1, 1);
   datetime pivT = iTime(_Symbol, PERIOD_H1, 13);
   if(c1 <= 0.0 || pivT <= 0) return;
   g_scLastH1Bar = h1;

   long mg = QN_ScMagic(1);
   ulong bTk = 0, sTk = 0; double bPx = 0.0, sPx = 0.0;
   QN_ScCountAndPurgePendings(mg,  1, SC_S3_EXP_MIN * 60, now, bTk, bPx);
   QN_ScCountAndPurgePendings(mg, -1, SC_S3_EXP_MIN * 60, now, sTk, sPx);

   double vh = hh[12], vl = ll[12];
   bool isHi = true, isLo = true;
   for(int k = 0; k < 37; k++)
   {
      if(k == 12) continue;
      if(hh[k] >= vh) isHi = false;
      if(ll[k] <= vl) isLo = false;
      if(!isHi && !isLo) break;
   }
   if(!isHi && !isLo) return;
   if(!QN_ScEntryAllowed(1, c1, now, tk)) return;

   double minSl = QN_ScMinSlDist(c1, tk);
   double slDist = MathMax(minSl, c1 * 0.0030);
   if(isHi && pivT != g_scS3LastHiT && vh > c1 * 1.0004)
   {
      g_scS3LastHiT = pivT;
      double sl = vh - slDist;
      double tp = vh + 10.0 * slDist;
      double lots = QN_SuScaledLots(1, vh, sl, g_scRiskMult);
      if(lots > 0.0 && (!g_blFixedMode || BL_MoneyOk(true, lots, vh)))
      {
         if(bTk > 0) BL_DeleteOrder(bTk, false);
         ulong ord = 0;
         BL_SendStop(true, lots, vh, sl, tp, mg, QN_ScComment("S3_B"), SC_S3_EXP_MIN, ord);
      }
   }
   if(isLo && pivT != g_scS3LastLoT && vl < c1 * 0.9996)
   {
      g_scS3LastLoT = pivT;
      double sl = vl + slDist;
      double tp = vl - 10.0 * slDist;
      double lots = QN_SuScaledLots(-1, vl, sl, g_scRiskMult);
      if(lots > 0.0 && (!g_blFixedMode || BL_MoneyOk(false, lots, vl)))
      {
         if(sTk > 0) BL_DeleteOrder(sTk, false);
         ulong ord = 0;
         BL_SendStop(false, lots, vl, sl, tp, mg, QN_ScComment("S3_S"), SC_S3_EXP_MIN, ord);
      }
   }
}

//--- S4 (TrendPB Pure 1:8) & S6 (Strict 1-Active-Pending Limit @ EMA20 Pure 1:8) on M15 bar close
void QN_ScScanM15Penta(datetime now, const MqlTick &tk)
{
   datetime m15 = QN_BarTimeCached(PERIOD_M15, now);
   if(m15 <= 0 || m15 == g_scLastM15Bar) return;

   MqlRates r[];
   ArraySetAsSeries(r, true);
   if(CopyRates(_Symbol, PERIOD_M15, 1, 11, r) < 11) return;
   double e20[];
   ArraySetAsSeries(e20, true);
   if(CopyBuffer(hScEma20M15, 0, 1, 2, e20) != 2) return;
   double a14[1], a50[1];
   if(CopyBuffer(hScAtr15,    0, 1, 1, a14) != 1 || a14[0] <= 0.0) return;
   if(CopyBuffer(hScAtr50M15, 0, 1, 1, a50) != 1 || a50[0] <= 0.0) return;
   g_scLastM15Bar = m15;

   long mg6 = QN_ScMagic(4);
   ulong p6Tk = 0; double p6Px = 0.0;
   int p6Cnt = QN_ScCountAndPurgePendings(mg6, 0, SC_S6_EXP_MIN * 60, now, p6Tk, p6Px);

   int uh = QN_SuUtcHour(now);
   if(uh >= 21) return;
   int bias = QN_ScDualTrendDir();
   if(bias == 0) return;

   double c1 = r[0].close;
   double minSl = QN_ScMinSlDist(c1, tk);

   //--- S4: Dual H4+D1 Trend Pullback Reclaim (12-20 UTC, ATR14>=ATR50, hl=1, Pure 1:8)
   if(uh >= 12 && uh < 20 && (a14[0] / a50[0]) >= 1.0 && QN_ScEntryAllowed(2, c1, now, tk))
   {
      bool trig = false;
      double slDist = 0.0;
      if(bias > 0)
      {
         bool touch   = (r[1].low <= e20[1]);
         bool reclaim = (r[0].close > r[0].open && r[0].close > e20[0]);
         bool notext  = ((r[0].close - e20[0]) <= 1.5 * a14[0]);
         bool rechl   = (r[0].close > r[1].high);
         if(touch && reclaim && notext && rechl)
         {
            double swSl = MathMin(r[0].low, r[1].low) - 0.25 * a14[0];
            slDist = c1 - swSl;
            if(slDist < minSl) slDist = minSl;
            if(slDist <= c1 * 0.0045) trig = true;
         }
      }
      else
      {
         bool touch   = (r[1].high >= e20[1]);
         bool reclaim = (r[0].close < r[0].open && r[0].close < e20[0]);
         bool notext  = ((e20[0] - r[0].close) <= 1.5 * a14[0]);
         bool rechl   = (r[0].close < r[1].low);
         if(touch && reclaim && notext && rechl)
         {
            double swSl = MathMax(r[0].high, r[1].high) + 0.25 * a14[0];
            slDist = swSl - c1;
            if(slDist < minSl) slDist = minSl;
            if(slDist <= c1 * 0.0045) trig = true;
         }
      }
      if(trig && slDist > 0.0)
      {
         double entryPx = (bias > 0) ? tk.ask : tk.bid;
         double sl = entryPx - (double)bias * slDist;
         double tp = entryPx + (double)bias * 8.0 * slDist;
         double lots = QN_SuScaledLots(bias, entryPx, sl, g_scRiskMult);
         if(lots > 0.0 && (!g_blFixedMode || BL_MoneyOk(bias > 0, lots, entryPx)))
         {
            ulong pos = 0;
            if(BL_SendMarket(bias > 0, lots, sl, tp, QN_ScMagic(2), QN_ScComment("S4_TR"), pos))
            {
               g_scLastEntry[2] = now;
               g_scSigDir = bias;
            }
         }
      }
   }

   //--- S6: Dual H4+D1 10-Bar Breakout -> Strict 1-Active-Pending Limit @ EMA20 (Keep until fill/exp)
   if(p6Cnt == 0 && QN_ScEntryAllowed(4, c1, now, tk))
   {
      double hh10 = r[1].high, ll10 = r[1].low;
      for(int k = 2; k <= 10; k++)
      {
         if(r[k].high > hh10) hh10 = r[k].high;
         if(r[k].low  < ll10) ll10 = r[k].low;
      }
      double limPx = e20[0];
      double slDist = MathMax(minSl, c1 * 0.0025);
      if(bias > 0 && c1 > hh10 && c1 > limPx)
      {
         double sl = limPx - slDist;
         double tp = limPx + 8.0 * slDist;
         double lots = QN_SuScaledLots(1, limPx, sl, g_scRiskMult);
         ulong ord = 0;
         if(lots > 0.0 && (!g_blFixedMode || BL_MoneyOk(true, lots, limPx)))
            BL_SendLimit(true, lots, limPx, sl, tp, mg6, QN_ScComment("S6_LB"), SC_S6_EXP_MIN, ord);
      }
      else if(bias < 0 && c1 < ll10 && c1 < limPx)
      {
         double sl = limPx + slDist;
         double tp = limPx - 8.0 * slDist;
         double lots = QN_SuScaledLots(-1, limPx, sl, g_scRiskMult);
         ulong ord = 0;
         if(lots > 0.0 && (!g_blFixedMode || BL_MoneyOk(false, lots, limPx)))
            BL_SendLimit(false, lots, limPx, sl, tp, mg6, QN_ScComment("S6_LS"), SC_S6_EXP_MIN, ord);
      }
   }
}

//--- TIER 2: Bar-gated scans (H4 for S1, H1 for S3, M15 for S4/S6)
void QN_ScScan(datetime now)
{
   if(!g_scCdRestored) QN_ScRestoreCooldowns();
   MqlTick tk;
   if(g_snap.valid && !g_snap.dirty && g_snap.tickOk) tk = g_snap.tick;
   else if(!SymbolInfoTick(_Symbol, tk) || tk.bid <= 0.0 || tk.ask <= 0.0) return;

   QN_ScScanS1(now, tk);
   QN_ScScanS3(now, tk);
   if(g_scMode == SC_MODE_PENTA)
      QN_ScScanM15Penta(now, tk);
}

#endif
