//+------------------------------------------------------------------+
//| UbsAtrEngine.mqh — ATR-Normalized UBS Breakout (Strict & Active) |
//|  - 3 pivot groups (H1 off 0.02222, H1 off 0.01111, M30 0.01111), |
//|    unbroken pivots with gap >= 0.50*ATR14(prev UTC D1).          |
//|  - Pending stop at pivot -/+ offset*ATR; SL=0.25*ATR, TP=0.20*ATR|
//|    expiry 738000 s; tick trail from +0.06*ATR (SL=px -/+ 0.06).  |
//|  - Strict mode: ATR_D1 >= median250. Active mode: Soft250 (0.4x  |
//|    below median250 when ATR/spread >= 100). Magics: base+30..32. |
//+------------------------------------------------------------------+
#ifndef QN_UBSATR_MQH
#define QN_UBSATR_MQH

#include "StratUtil.mqh"
#include "DailyVol.mqh"

#define UBSA_GROUPS        3
#define UBSA_MAGIC_OFF     30
#define UBSA_SL_FRAC       0.25
#define UBSA_TP_FRAC       0.20
#define UBSA_TRAIL_FRAC    0.06
#define UBSA_GAP_FRAC      0.50
#define UBSA_OFF0          0.0222222222
#define UBSA_OFF1          0.0111111111
#define UBSA_EXPIRE_SEC    738000

ulong    g_ubsaPend[6];
double   g_ubsaPendPrice[6];
datetime g_ubsaPendSetup[6];
double   g_ubsaPendAtr[6];
double   g_ubsaGrpAtr[UBSA_GROUPS];
double   g_ubsaPosAtr[UBSA_GROUPS];
ulong    g_ubsaManaged[UBSA_GROUPS];
ulong    g_ubsaPosTk[UBSA_GROUPS];
int      g_ubsaPosDir[UBSA_GROUPS];
long     g_ubsaLastM5Bucket = -1;
bool     g_ubsaInitDone = false;
bool     g_ubsaForceRescan = false;
int      g_ubsaSigDir = 0;
double   g_ubsaSigSl = 0.0, g_ubsaSigTp = 0.0;
datetime g_ubsaSigBar = 0;
long     g_ubsaCtxDay = -1;
long     g_ubsaCtxHourChk = -1;
double   g_ubsaCtxAtr = 0.0, g_ubsaCtxMed = 0.0;
bool     g_ubsaCtxOk = false;

ENUM_TIMEFRAMES QN_UbsaTF(int g) { return (g == 2) ? PERIOD_M30 : PERIOD_H1; }
int QN_UbsaMaxBars(int g) { return (g == 2) ? 100 : 50; }
double QN_UbsaOffset(int g) { return (g == 0) ? UBSA_OFF0 : UBSA_OFF1; }

void QN_UbsaReset()
{
   for(int i = 0; i < 6; i++)
   {
      g_ubsaPend[i] = 0; g_ubsaPendPrice[i] = 0.0; g_ubsaPendSetup[i] = 0;
      g_ubsaPendAtr[i] = 0.0;
   }
   for(int g = 0; g < UBSA_GROUPS; g++)
   {
      g_ubsaGrpAtr[g] = 0.0; g_ubsaPosAtr[g] = 0.0; g_ubsaManaged[g] = 0;
   }
   g_ubsaLastM5Bucket = -1; g_ubsaInitDone = false; g_ubsaForceRescan = false;
   g_ubsaCtxDay = -1; g_ubsaCtxHourChk = -1; g_ubsaCtxAtr = 0.0; g_ubsaCtxMed = 0.0; g_ubsaCtxOk = false;
   g_ubsaSigDir = 0; g_ubsaSigSl = 0.0; g_ubsaSigTp = 0.0; g_ubsaSigBar = 0;
}

bool QN_UbsaInit() { QN_UbsaReset(); return true; }
void QN_UbsaDeinit() {}

void QN_UbsaScanPos()
{
   if(g_snap.valid && !g_snap.dirty)
   {
      for(int g = 0; g < UBSA_GROUPS; g++)
      {
         g_ubsaPosTk[g]  = g_snap.ubsaPosTk[g];
         g_ubsaPosDir[g] = g_snap.ubsaPosDir[g];
      }
      return;
   }
   for(int g = 0; g < UBSA_GROUPS; g++) { g_ubsaPosTk[g] = 0; g_ubsaPosDir[g] = 0; }
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      int off = (int)(PositionGetInteger(POSITION_MAGIC) - g_blMagic);
      if(off < UBSA_MAGIC_OFF || off > UBSA_MAGIC_OFF + UBSA_GROUPS - 1) continue;
      int g = off - UBSA_MAGIC_OFF;
      if(g_ubsaPosTk[g] != 0) continue;
      g_ubsaPosTk[g] = tk;
      g_ubsaPosDir[g] = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? 1 : -1;
   }
}

void QN_UbsaReconcile(datetime now)
{
   g_ubsaInitDone = true;
   for(int i = 0; i < 6; i++) { g_ubsaPend[i] = 0; g_ubsaPendPrice[i] = 0.0; g_ubsaPendSetup[i] = 0; g_ubsaPendAtr[i] = 0.0; }
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      long off = OrderGetInteger(ORDER_MAGIC) - g_blMagic;
      if(off < UBSA_MAGIC_OFF || off > UBSA_MAGIC_OFF + UBSA_GROUPS - 1) continue;
      int grp = (int)(off - UBSA_MAGIC_OFF);
      ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      int side = (ot == ORDER_TYPE_BUY_STOP || ot == ORDER_TYPE_BUY_LIMIT) ? 0 : 1;
      int slot = grp * 2 + side;
      g_ubsaPend[slot] = tk;
      g_ubsaPendPrice[slot] = OrderGetDouble(ORDER_PRICE_OPEN);
      g_ubsaPendSetup[slot] = (datetime)OrderGetInteger(ORDER_TIME_SETUP);
   }
}

double QN_UbsaFindPivot(bool lookHigh, double refBid, ENUM_TIMEFRAMES tf, int maxBars, double gapMin)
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
      for(int k = 1; k < b; k++)
      {
         double c = lookHigh ? iHigh(_Symbol, tf, k) : iLow(_Symbol, tf, k);
         if(lookHigh ? (c > val + 1e-9) : (c < val - 1e-9)) { ok = false; break; }
      }
      if(!ok) continue;
      double gap = lookHigh ? (val - refBid) : (refBid - val);
      if(gap < gapMin - 1e-9) return -1.0;
      return val;
   }
   return -1.0;
}

void QN_UbsaManage(double bid, double ask, double atrD1)
{
   if(g_ubsaPosTk[0] == 0 && g_ubsaPosTk[1] == 0 && g_ubsaPosTk[2] == 0 &&
      g_ubsaManaged[0] == 0 && g_ubsaManaged[1] == 0 && g_ubsaManaged[2] == 0) return;
   for(int g = 0; g < UBSA_GROUPS; g++)
   {
      long magic = g_blMagic + UBSA_MAGIC_OFF + g;
      int dir = g_ubsaPosDir[g];
      ulong tk = g_ubsaPosTk[g];
      if(tk == 0)
      {
         g_ubsaManaged[g] = 0;
         g_ubsaPosAtr[g] = 0.0;
         continue;
      }
      bool firstSeen = (g_ubsaManaged[g] != tk);
      if(firstSeen)
      {
         g_ubsaManaged[g] = tk;
         // ATR snapshot of the filled side's pending creation (fallback opening deal SL, group, current ATR)
         int fslot = g * 2 + ((dir > 0) ? 0 : 1);
         double atf = g_ubsaPendAtr[fslot];
         if(atf <= 0.0) atf = g_ubsaPendAtr[g * 2 + ((dir > 0) ? 1 : 0)];
         if(atf <= 0.0) atf = g_ubsaGrpAtr[g];
         if(atf <= 0.0 && PositionSelectByTicket(tk))
         {
            // Crash/restart recovery: reconstruct entry-day ATR from opening deal's initial SL
            double entry0 = PositionGetDouble(POSITION_PRICE_OPEN);
            if(entry0 > 0.0 && HistorySelectByPosition((long)tk))
            {
               int nd = HistoryDealsTotal();
               for(int di = 0; di < nd; di++)
               {
                  ulong dtk = HistoryDealGetTicket(di);
                  if(dtk == 0) continue;
                  if((ENUM_DEAL_ENTRY)HistoryDealGetInteger(dtk, DEAL_ENTRY) == DEAL_ENTRY_IN)
                  {
                     double dsl = HistoryDealGetDouble(dtk, DEAL_SL);
                     if(dsl > 0.0 && MathAbs(entry0 - dsl) > 1e-9)
                     {
                        atf = MathAbs(entry0 - dsl) / UBSA_SL_FRAC;
                        break;
                     }
                  }
               }
            }
         }
         if(atf <= 0.0) atf = atrD1;
         g_ubsaPosAtr[g] = atf;
         // cancel sibling/remaining pending orders of this group (one position per group)
         for(int k = 0; k < 2; k++)
         {
            int slot = g * 2 + k;
            if(g_ubsaPend[slot] != 0)
            {
               if(OrderSelect(g_ubsaPend[slot])) { if(!BL_DeleteOrder(g_ubsaPend[slot], true)) { /* retry next tick */ } else g_ubsaPend[slot] = 0; }
               else g_ubsaPend[slot] = 0;
            }
         }
         for(int i = OrdersTotal() - 1; i >= 0; i--)
         {
            ulong ot = OrderGetTicket(i);
            if(ot == 0) continue;
            if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
            if(OrderGetInteger(ORDER_MAGIC) != magic) continue;
            BL_DeleteOrder(ot, true);
         }
         if(atf > 0.0)
         {
            if(!PositionSelectByTicket(tk)) continue;
            double entry = PositionGetDouble(POSITION_PRICE_OPEN);
            double curSL = PositionGetDouble(POSITION_SL);
            double curTP = PositionGetDouble(POSITION_TP);
            double wantSL = BL_NormPrice(entry - (double)dir * UBSA_SL_FRAC * atf);
            double wantTP = BL_NormPrice(entry + (double)dir * UBSA_TP_FRAC * atf);
            // NEVER widen an already BE+ or tighter trailed SL on VPS restart!
            bool slAlreadyBetter = (curSL > 0.0 &&
               ((dir > 0 && (curSL >= entry - 1e-9 || curSL > wantSL + 0.5 * g_blTickSize)) ||
                (dir < 0 && (curSL <= entry + 1e-9 || curSL < wantSL - 0.5 * g_blTickSize))));
            double applySL = slAlreadyBetter ? curSL : wantSL;
            if(MathAbs(curSL - applySL) > 0.5 * g_blTickSize || MathAbs(curTP - wantTP) > 0.5 * g_blTickSize)
               BL_ModifySLTP(tk, applySL, wantTP, false, true, true);
         }
      }
      if(!PositionSelectByTicket(tk)) continue;
      double entry = PositionGetDouble(POSITION_PRICE_OPEN);
      double curSL = PositionGetDouble(POSITION_SL);
      double curTP = PositionGetDouble(POSITION_TP);
      double atf = g_ubsaPosAtr[g];
      if(atf <= 0.0) continue;
      if(curSL <= 0.0)
      {
         double wantSL = BL_NormPrice(entry - (double)dir * UBSA_SL_FRAC * atf);
         double wantTP = (curTP > 0.0) ? curTP : BL_NormPrice(entry + (double)dir * UBSA_TP_FRAC * atf);
         BL_ModifySLTP(tk, wantSL, wantTP, false, true, true);
      }
      double profit = (dir > 0) ? (bid - entry) : (entry - ask);
      if(profit >= UBSA_TRAIL_FRAC * atf - 1e-9)
      {
         double cand = BL_NormPrice((dir > 0) ? (bid - UBSA_TRAIL_FRAC * atf) : (ask + UBSA_TRAIL_FRAC * atf));
         double vsl = BL_VirtGetSL(tk);
         double effSL = curSL;
         if(vsl > 0.0 && (effSL <= 0.0 || (dir > 0 ? (vsl > effSL) : (vsl < effSL)))) effSL = vsl;
         bool better = (effSL <= 0.0) ||
                       ((dir > 0) && (cand > effSL + 0.4 * g_blTickSize - 1e-9)) ||
                       ((dir < 0) && (cand < effSL - 0.4 * g_blTickSize + 1e-9));
         if(better)
         {
            bool isBeCross = (curSL <= 0.0 || (dir > 0 ? curSL < entry - 1e-9 : curSL > entry + 1e-9)) &&
                             (dir > 0 ? cand >= entry - 1e-9 : cand <= entry + 1e-9);
            BL_ModifySLTP(tk, cand, curTP, false, true, isBeCross);
         }
      }
   }
}

void QN_UbsaTick(datetime now)
{
   QN_DvolUpdate(now);
   double bid = 0.0, ask = 0.0;
   if(g_snap.valid && !g_snap.dirty && g_snap.tickOk)
   {
      bid = g_snap.tick.bid; ask = g_snap.tick.ask;
   }
   else
   {
      bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   }
   if(bid <= 0.0 || ask <= 0.0) return;
   if(!g_ubsaInitDone) QN_UbsaReconcile(now);
   long hChk = (long)now / 3600L;
   if(hChk != g_ubsaCtxHourChk || (!g_ubsaCtxOk && g_dvolReady))
   {
      g_ubsaCtxHourChk = hChk;
      datetime utcNow = QN_SuToUtc(now);
      long dayNow = (long)utcNow / 86400;
      // Fix cold-start 24h freeze: only cache g_ubsaCtxDay once QN_DvolAtrCtx succeeds
      if(dayNow != g_ubsaCtxDay || (!g_ubsaCtxOk && g_dvolReady))
      {
         g_ubsaCtxAtr = 0.0; g_ubsaCtxMed = 0.0;
         g_ubsaCtxOk = QN_DvolAtrCtx(g_ubsaCtxAtr, g_ubsaCtxMed);
         if(g_ubsaCtxOk) g_ubsaCtxDay = dayNow;
      }
   }
   double atrD1 = g_ubsaCtxAtr;
   bool highVol = (g_ubsaCtxOk && atrD1 > 0.0 && g_ubsaCtxMed > 0.0 && atrD1 >= g_ubsaCtxMed - 1e-12);
   bool gateOk = highVol;
   double riskMult = 1.0;
   if(g_ubsaActiveMode && g_ubsaCtxOk && atrD1 > 0.0)
   {
      if(highVol)
      {
         gateOk = true;
         riskMult = 1.00;
      }
      else
      {
         double spr = ask - bid;
         if(spr > 0.0 && (atrD1 / spr) >= 100.0)
         {
            gateOk = true;
            riskMult = 0.40;
         }
      }
   }

   QN_UbsaScanPos();
   QN_UbsaManage(bid, ask, atrD1);

   bool newsBlk = (g_snap.valid && !g_snap.dirty) ? g_snap.newsBlocked : BL_NewsBlocked(now);
   bool capBlk  = QN_RiskCapReached();
   if(newsBlk || capBlk)
   {
      for(int slot = 0; slot < 6; slot++)
      {
         ulong tkp = g_ubsaPend[slot];
         if(tkp == 0) continue;
         if(!OrderSelect(tkp)) { g_ubsaPend[slot] = 0; continue; }
         if(BL_DeleteOrder(tkp, true)) g_ubsaPend[slot] = 0;
      }
   }

   long m5Bucket = (long)now / 300;
   bool m5Due = (m5Bucket != g_ubsaLastM5Bucket) || g_ubsaForceRescan;
   g_ubsaLastM5Bucket = m5Bucket;
   if(!m5Due) return;
   g_ubsaForceRescan = false;
   ulong nowUs = (g_snap.valid && !g_snap.dirty) ? g_snap.nowUs : GetMicrosecondCount();
   // expire pending orders at M5 scan (research checks expiry only on scan timestamps)
   for(int slot = 0; slot < 6; slot++)
   {
      ulong tkp = g_ubsaPend[slot];
      if(tkp == 0) continue;
      if(!OrderSelect(tkp)) { g_ubsaPend[slot] = 0; continue; }
      if((long)(now - g_ubsaPendSetup[slot]) >= UBSA_EXPIRE_SEC)
      {
         if(BL_DeleteOrder(tkp, true)) g_ubsaPend[slot] = 0;
      }
   }
   // retry sibling cancellation while a group has an open position
   for(int g = 0; g < UBSA_GROUPS; g++)
   {
      if(g_ubsaPosTk[g] == 0) continue;
      for(int k = 0; k < 2; k++)
      {
         int sl = g * 2 + k;
         if(g_ubsaPend[sl] == 0) continue;
         if(!OrderSelect(g_ubsaPend[sl])) { g_ubsaPend[sl] = 0; continue; }
         if(BL_DeleteOrder(g_ubsaPend[sl], true)) g_ubsaPend[sl] = 0;
      }
   }
   if(!gateOk || atrD1 <= 0.0) return;
   if(!g_blAllowEntries || !BL_TradeSessionOpen(now) || !BL_SpreadOk()) return;

   bool grpHasOpen[UBSA_GROUPS];
   for(int g = 0; g < UBSA_GROUPS; g++) grpHasOpen[g] = (g_ubsaPosTk[g] != 0);
   double gapMin = UBSA_GAP_FRAC * atrD1;
   for(int grp = 0; grp < UBSA_GROUPS; grp++)
   {
      if(grpHasOpen[grp]) continue;
      ENUM_TIMEFRAMES tf = QN_UbsaTF(grp);
      int maxBars = QN_UbsaMaxBars(grp);
      double pivBuy  = QN_UbsaFindPivot(true,  bid, tf, maxBars, gapMin);
      double pivSell = QN_UbsaFindPivot(false, bid, tf, maxBars, gapMin);
      double off = QN_UbsaOffset(grp) * atrD1;
      long magic = g_blMagic + UBSA_MAGIC_OFF + grp;
      for(int d = 0; d < 2; d++)
      {
         bool isBuy = (d == 0);
         double piv = isBuy ? pivBuy : pivSell;
         if(piv <= 0.0) continue;
         int slot = grp * 2 + d;
         double entry = BL_NormPrice(piv + (isBuy ? -off : off));
         if(entry <= 0.0) continue;
         if(g_ubsaPend[slot] != 0)
         {
            if(MathAbs(g_ubsaPendPrice[slot] - entry) < 0.5 * g_blTickSize) continue;
            ulong oldTk = g_ubsaPend[slot];
            if(!BL_DeleteOrder(oldTk, true))
            {
               // On Live, async delete was queued -> rescan as soon as deletion settles instead of losing 5 min
               if(!g_blIsTester && BL_IsAsyncDelInFlight(oldTk, nowUs)) g_ubsaForceRescan = true;
               continue;
            }
            g_ubsaPend[slot] = 0;
         }
         // pending stop must be on the valid side at the scan (research e > ask for buy, e < bid for sell)
         if(isBuy ? (entry <= ask + 1e-9) : (entry >= bid - 1e-9)) continue;
         if(!QN_SuEntryAllowed(magic, 1000000, now, 1)) continue;
         if(!QN_RiskCapAllows(riskMult)) continue;
         double sl = BL_NormPrice(isBuy ? (entry - UBSA_SL_FRAC * atrD1) : (entry + UBSA_SL_FRAC * atrD1));
         double tp = BL_NormPrice(isBuy ? (entry + UBSA_TP_FRAC * atrD1) : (entry - UBSA_TP_FRAC * atrD1));
         double lots = BL_LotForOrder(isBuy ? 1 : -1, entry, sl, g_blFixedMode, g_blFixedLot, g_blRiskPct * riskMult);
         if(lots <= 0.0) continue;
         if(g_blFixedMode && !BL_MoneyOk(isBuy, lots, entry)) continue;
         ulong ord = 0;
         string cmt = "QN|UBSA" + IntegerToString(grp) + ((riskMult < 0.99) ? "S" : "");
         if(BL_SendStop(isBuy, lots, entry, sl, tp, magic, cmt, 0, ord) && ord != 0)
         {
            g_ubsaPend[slot] = ord;
            g_ubsaPendPrice[slot] = entry;
            g_ubsaPendSetup[slot] = now;
            g_ubsaPendAtr[slot] = atrD1;
            g_ubsaGrpAtr[grp] = atrD1;
            g_ubsaSigDir = isBuy ? 1 : -1;
            g_ubsaSigSl = sl; g_ubsaSigTp = tp; g_ubsaSigBar = now;
         }
      }
   }
}

#endif