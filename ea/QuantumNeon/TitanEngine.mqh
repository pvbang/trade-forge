//+------------------------------------------------------------------+
//| TitanEngine.mqh — Scale-Invariant Titan H1 Breakout (% Price)    |
//|  - Causal H1 pivot (24 newer, 26 older closed bars), 64-slot     |
//|    level queue with 141h expiry, retired if crossed.             |
//|  - Scale-invariant % of price SL (0.50%), TP (0.33%), front-run  |
//|    (0.052%), M1-close profit lock (+0.13% -> +0.0335%).          |
//|  - US-DST Friday pre-close flatten (20:55/21:55 UTC); magic +51. |
//+------------------------------------------------------------------+
#ifndef QN_TITAN_MQH
#define QN_TITAN_MQH

#include "StratUtil.mqh"

#define TITAN_MAGIC_OFF    51
#define TITAN_SLOTS        64
#define TITAN_N_NEWER      24
#define TITAN_N_OLDER      26
#define TITAN_EXP_SEC      (141 * 3600)
#define TITAN_SL_PCT       0.0050
#define TITAN_TP_PCT       0.0033
#define TITAN_FR_PCT       0.00052
#define TITAN_LOCK_ARM     0.0013
#define TITAN_LOCK_OFF     0.000335

bool     g_titUsed[TITAN_SLOTS];
double   g_titLvl[TITAN_SLOTS];
int      g_titDir[TITAN_SLOTS];
datetime g_titExp[TITAN_SLOTS];
datetime g_titTrigT[TITAN_SLOTS];

datetime g_titLastH1Bar   = 0;
long     g_titLastM1Bkt   = -1;
bool     g_titSeeded      = false;
double   g_titPrevBid     = 0.0;
double   g_titPrevAsk     = 0.0;
ulong    g_titLockArmedTk = 0;
ulong    g_titLockDoneTk  = 0;

int      g_titSigDir      = 0;
double   g_titSigSl       = 0.0;
double   g_titSigTp       = 0.0;
datetime g_titSigBar      = 0;

void QN_TitanReset()
{
   for(int i = 0; i < TITAN_SLOTS; i++)
   {
      g_titUsed[i] = false; g_titLvl[i] = 0.0; g_titDir[i] = 0;
      g_titExp[i] = 0; g_titTrigT[i] = 0;
   }
   g_titLastH1Bar = 0;
   g_titLastM1Bkt = -1;
   g_titSeeded = false;
   g_titPrevBid = 0.0;
   g_titPrevAsk = 0.0;
   g_titLockArmedTk = 0;
   g_titLockDoneTk = 0;
   g_titSigDir = 0; g_titSigSl = 0.0; g_titSigTp = 0.0; g_titSigBar = 0;
}

bool QN_TitanInit() { QN_TitanReset(); return true; }
void QN_TitanDeinit() {}

void QN_TitanInsertSlot(double lvl, int dir, datetime expT, datetime now)
{
   int dst = -1;
   datetime oldExp = (datetime)0x7FFFFFFFFFFFFFFF;
   int oldIdx = 0;
   for(int k = 0; k < TITAN_SLOTS; k++)
   {
      if(g_titUsed[k] && now >= g_titExp[k]) g_titUsed[k] = false;
      if(g_titUsed[k])
      {
         if(g_titDir[k] == dir && MathAbs(g_titLvl[k] - lvl) < 1e-6) return;
         if(g_titExp[k] < oldExp) { oldExp = g_titExp[k]; oldIdx = k; }
      }
      else if(dst < 0) dst = k;
   }
   if(dst < 0) dst = oldIdx;
   g_titUsed[dst] = true;
   g_titLvl[dst] = lvl;
   g_titDir[dst] = dir;
   g_titExp[dst] = expT;
   g_titTrigT[dst] = 0;
}

//--- Check if closed H1 bar at `shift` (relative to current forming bar 0) is a causal 24/26 pivot
void QN_TitanCheckShift(int shift, datetime now, bool verifyUnbroken)
{
   if(shift < TITAN_N_NEWER + 1) return;
   if(Bars(_Symbol, PERIOD_H1) <= shift + TITAN_N_OLDER + 2) return;
   datetime pivT = iTime(_Symbol, PERIOD_H1, shift);
   if(pivT <= 0) return;
   datetime expT = pivT + TITAN_EXP_SEC;
   if(now >= expT) return;

   double vh = iHigh(_Symbol, PERIOD_H1, shift);
   double vl = iLow(_Symbol, PERIOD_H1, shift);
   if(vh <= 0.0 || vl <= 0.0) return;

   bool hiOk = true;
   for(int k = shift - TITAN_N_NEWER; k < shift; k++)
      if(iHigh(_Symbol, PERIOD_H1, k) >= vh) { hiOk = false; break; }
   if(hiOk)
   {
      for(int k = shift + 1; k <= shift + TITAN_N_OLDER; k++)
         if(iHigh(_Symbol, PERIOD_H1, k) >= vh) { hiOk = false; break; }
   }
   if(hiOk && verifyUnbroken)
   {
      for(int k = 1; k < shift - TITAN_N_NEWER; k++)
         if(iHigh(_Symbol, PERIOD_H1, k) > vh) { hiOk = false; break; }
   }
   if(hiOk) QN_TitanInsertSlot(vh, 1, expT, now);

   bool loOk = true;
   for(int k = shift - TITAN_N_NEWER; k < shift; k++)
      if(iLow(_Symbol, PERIOD_H1, k) <= vl) { loOk = false; break; }
   if(loOk)
   {
      for(int k = shift + 1; k <= shift + TITAN_N_OLDER; k++)
         if(iLow(_Symbol, PERIOD_H1, k) <= vl) { loOk = false; break; }
   }
   if(loOk && verifyUnbroken)
   {
      for(int k = 1; k < shift - TITAN_N_NEWER; k++)
         if(iLow(_Symbol, PERIOD_H1, k) < vl) { loOk = false; break; }
   }
   if(loOk) QN_TitanInsertSlot(vl, -1, expT, now);
}

void QN_TitanSeedHistory(datetime now)
{
   g_titSeeded = true;
   int maxS = MathMin(140, Bars(_Symbol, PERIOD_H1) - TITAN_N_OLDER - 3);
   for(int s = maxS; s >= TITAN_N_NEWER + 1; s--)
      QN_TitanCheckShift(s, now, true);
}

void QN_TitanTick(datetime now)
{
   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk)) return;
   double bid = tk.bid, ask = tk.ask;
   if(bid <= 0.0 || ask <= 0.0) return;

   datetime h1T = iTime(_Symbol, PERIOD_H1, 0);
   if(h1T > 0 && h1T != g_titLastH1Bar)
   {
      g_titLastH1Bar = h1T;
      if(!g_titSeeded) QN_TitanSeedHistory(now);
      else QN_TitanCheckShift(TITAN_N_NEWER + 1, now, false);
   }

   long magic = g_blMagic + TITAN_MAGIC_OFF;
   ulong posTk = 0;
   int posDir = 0;
   double posOpen = 0.0, posSl = 0.0, posTp = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != magic) continue;
      posTk = t;
      posDir = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? 1 : -1;
      posOpen = PositionGetDouble(POSITION_PRICE_OPEN);
      posSl = PositionGetDouble(POSITION_SL);
      posTp = PositionGetDouble(POSITION_TP);
      break;
   }

   long m1Bkt = (long)now / 60;
   bool newM1 = (g_titLastM1Bkt >= 0 && m1Bkt != g_titLastM1Bkt);
   g_titLastM1Bkt = m1Bkt;

   //--- Manage open Titan position (Friday 22:57 UTC close + M1-close profit lock)
   if(posTk != 0)
   {
      MqlDateTime udt;
      TimeToStruct(QN_SuToUtc(now), udt);
      int todSec = udt.hour * 3600 + udt.min * 60 + udt.sec;
      // Friday pre-close flatten: 20:55 UTC in US DST (summer), 21:55 UTC in winter (~22:55 UTC+2/+3)
      int friCut = QN_SuIsUSDST(udt) ? (20 * 3600 + 55 * 60) : (21 * 3600 + 55 * 60);
      if(udt.day_of_week == 5 && todSec >= friCut)
      {
         BL_ClosePosition(posTk, "QN|TIT_FRI", false, true);
      }
      else if(posOpen > 0.0)
      {
         if(newM1 && g_titLockArmedTk != posTk && g_titPrevBid > 0.0)
         {
            double fav = (posDir > 0) ? (g_titPrevBid - posOpen) : (posOpen - g_titPrevAsk);
            if(fav >= posOpen * TITAN_LOCK_ARM) g_titLockArmedTk = posTk;
         }
         if(g_titLockArmedTk == posTk && g_titLockDoneTk != posTk)
         {
            double cand = BL_NormPrice(posOpen + (double)posDir * posOpen * TITAN_LOCK_OFF);
            bool alreadyLocked = (posSl > 0.0) && ((posDir > 0) ? (posSl >= cand - 1e-9) : (posSl <= cand + 1e-9));
            if(alreadyLocked)
               g_titLockDoneTk = posTk;
            else
               BL_ModifySLTP(posTk, cand, posTp, false, true, true);
         }
      }
   }
   else
   {
      g_titLockArmedTk = 0;
      g_titLockDoneTk = 0;
   }

   //--- Scan 64 pivot slots for tick crossover trigger
   if(g_titPrevBid > 0.0)
   {
      for(int k = 0; k < TITAN_SLOTS; k++)
      {
         if(!g_titUsed[k]) continue;
         if(now >= g_titExp[k]) { g_titUsed[k] = false; continue; }
         double lvl = g_titLvl[k];
         int dr = g_titDir[k];
         if(dr > 0)
         {
            if(g_titPrevBid > lvl) { g_titUsed[k] = false; continue; }
            double trig = lvl * (1.0 - TITAN_FR_PCT);
            if(bid >= trig && g_titPrevBid < trig && posTk == 0 && (long)(now - g_titTrigT[k]) >= 60)
            {
               g_titTrigT[k] = now;
               if(QN_SuEntryAllowed(magic, g_blMaxSpreadPts, now, 1) && QN_RiskCapAllows(1.0))
               {
                  double sl = BL_NormPrice(ask - lvl * TITAN_SL_PCT);
                  double tp = BL_NormPrice(ask + lvl * TITAN_TP_PCT);
                  double lots = BL_LotForOrder(1, ask, sl, g_blFixedMode, g_blFixedLot, g_blRiskPct);
                  if(lots > 0.0 && BL_MoneyOk(true, lots, ask))
                  {
                     ulong outPos = 0;
                     if(BL_SendMarket(true, lots, sl, tp, magic, "QN|TIT", outPos))
                     {
                        posTk = (outPos != 0) ? outPos : 1;
                        g_titSigDir = 1; g_titSigSl = sl; g_titSigTp = tp; g_titSigBar = now;
                     }
                  }
               }
            }
         }
         else
         {
            if(g_titPrevBid < lvl) { g_titUsed[k] = false; continue; }
            double trig = lvl * (1.0 + TITAN_FR_PCT);
            if(bid <= trig && g_titPrevBid > trig && posTk == 0 && (long)(now - g_titTrigT[k]) >= 60)
            {
               g_titTrigT[k] = now;
               if(QN_SuEntryAllowed(magic, g_blMaxSpreadPts, now, 1) && QN_RiskCapAllows(1.0))
               {
                  double sl = BL_NormPrice(bid + lvl * TITAN_SL_PCT);
                  double tp = BL_NormPrice(bid - lvl * TITAN_TP_PCT);
                  double lots = BL_LotForOrder(-1, bid, sl, g_blFixedMode, g_blFixedLot, g_blRiskPct);
                  if(lots > 0.0 && BL_MoneyOk(false, lots, bid))
                  {
                     ulong outPos = 0;
                     if(BL_SendMarket(false, lots, sl, tp, magic, "QN|TIT", outPos))
                     {
                        posTk = (outPos != 0) ? outPos : 1;
                        g_titSigDir = -1; g_titSigSl = sl; g_titSigTp = tp; g_titSigBar = now;
                     }
                  }
               }
            }
         }
      }
   }

   g_titPrevBid = bid;
   g_titPrevAsk = ask;
}

#endif
