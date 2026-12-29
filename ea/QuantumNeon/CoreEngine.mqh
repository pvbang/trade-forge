//+------------------------------------------------------------------+
//| CoreEngine.mqh — BeaverLite core breakout channels + F90 signals |
//| Lightweight port of Gold Beaver 5.58 core engine (Combo Safe /   |
//| GOLD ALL): M15 N-bar high/low breakout stop orders with % SL/TP, |
//| expiry, BE-lock trailing and F90 momentum channels.              |
//+------------------------------------------------------------------+
#ifndef BL_CORE_MQH
#define BL_CORE_MQH

#include "StratUtil.mqh"

#define BL_MAX_CHANNELS  8
#define BL_HILO_CACHE    32

struct BlChanCfg
{
   int    magicOff;
   int    lookback;        // M15 bars for highest/lowest (final, after smoothing scale)
   int    baseLookback;    // original lookback (de-overlap candidate windows)
   double deOverlapStepPct;
   double stepMinPct;
   double extraMinDistPct;
   double slEntryStepPct;
   double slPct;
   double tpPct;
   int    expMinutes;
   int    maxPend;
   int    f90Type;         // 0 plain, 1 F90SignalM15, 2 F90SignalH4
   int    slotIdx;         // reference slot index (comment tag)
   int    condType;        // 0 = trigger on new H4 bar, 1 = trigger on new even H1 bar
   bool   dedupPrice;      // true = skip placing stop if another same-side order/pos exists near entry
   bool   allowSmoothHalve;// false = never halve SL when multiple orders share a price level
   bool   allowDeOverlap;  // false = keep exact lookback (rely on dedupPrice instead of window shift)
};

BlChanCfg g_ch[BL_MAX_CHANNELS];
int       g_chCount = 0;
double    g_chBuyLvl[BL_MAX_CHANNELS];
double    g_chSellLvl[BL_MAX_CHANNELS];
double    g_blSmoothCoeff = 0.0225;
bool      g_blSmoothBit   = true;
bool      g_blSmoothGe2   = false;
bool      g_blDeOverlap   = false;
bool      g_blDeOverlap27 = false;   // mode 27 candidate window set + de-overlap
bool      g_blSpreadInCond = true;   // false -> mode 0 style cond without spread filter
datetime  g_blLastH4Bar   = 0;
datetime  g_blLastEvenH1  = 0;

//--- transient entry retry window per channel (bitmask: 1=buy, 2=sell, 3=both)
datetime  g_chRetryUntil[BL_MAX_CHANNELS];
int       g_chRetryLeft[BL_MAX_CHANNELS];
int       g_chRetrySide[BL_MAX_CHANNELS];   // bitmask: 0 = none, 1 = buy, 2 = sell, 3 = both

//--- highest/lowest M15 cache (per bars+current M15 bar)
datetime g_hiBarT[BL_HILO_CACHE];
int      g_hiBars[BL_HILO_CACHE];
double   g_hiVal[BL_HILO_CACHE];
int      g_hiPos = 0;
datetime g_loBarT[BL_HILO_CACHE];
int      g_loBars[BL_HILO_CACHE];
double   g_loVal[BL_HILO_CACHE];
int      g_loPos = 0;

double BL_HighestM15(int bars)
{
   datetime lastBar = iTime(_Symbol, PERIOD_M15, 0);
   for(int i = 0; i < BL_HILO_CACHE; i++)
      if(g_hiBars[i] == bars && g_hiBarT[i] == lastBar && g_hiVal[i] > 0.0) return g_hiVal[i];
   double h[];
   int got = CopyHigh(_Symbol, PERIOD_M15, 0, bars, h);
   if(got <= 0) return 0.0;
   int idx = ArrayMaximum(h, 0, WHOLE_ARRAY);
   double val = (idx >= 0) ? h[idx] : 0.0;
   g_hiBarT[g_hiPos] = lastBar; g_hiBars[g_hiPos] = bars; g_hiVal[g_hiPos] = val;
   g_hiPos = (g_hiPos + 1) % BL_HILO_CACHE;
   return val;
}

double BL_LowestM15(int bars)
{
   datetime lastBar = iTime(_Symbol, PERIOD_M15, 0);
   for(int i = 0; i < BL_HILO_CACHE; i++)
      if(g_loBars[i] == bars && g_loBarT[i] == lastBar && g_loVal[i] > 0.0) return g_loVal[i];
   double l[];
   int got = CopyLow(_Symbol, PERIOD_M15, 0, bars, l);
   if(got <= 0) return 0.0;
   int idx = ArrayMinimum(l, 0, WHOLE_ARRAY);
   double val = (idx >= 0) ? l[idx] : 0.0;
   g_loBarT[g_loPos] = lastBar; g_loBars[g_loPos] = bars; g_loVal[g_loPos] = val;
   g_loPos = (g_loPos + 1) % BL_HILO_CACHE;
   return val;
}

int BL_CountAtSamePrice(bool isBuy, double targetPrice)
{
   return BL_CountSameSideNearPrice(isBuy, targetPrice, 1.0);
}

bool BL_HasNearbyOrder(int side, double targetPrice)
{
   double tol = g_blAllowOverlap ? 1.0 : BL_DefaultOverlapTol(targetPrice);
   return (BL_CountSameSideNearPrice(side == 0, targetPrice, tol) > 0);
}

//--- ATR spike ratio (reference ComputeATRSpikeRatioPct)
double BL_AtrSpikeRatioPct(ENUM_TIMEFRAMES tf, int barsAfter, double divPct)
{
   double sumBase = 0.0;
   for(int b = 2; b < 16; b++)
   {
      double h = iHigh(_Symbol, tf, b - 1);
      double l = iLow(_Symbol, tf, b - 1);
      double c = iClose(_Symbol, tf, b);
      double tr = MathMax(h - l, MathMax(MathAbs(h - c), MathAbs(l - c)));
      sumBase += tr;
   }
   double baseATR14 = sumBase / 14.0;
   int limit = MathMax(3, barsAfter + 2);
   int cnt = 0;
   for(int d = 2; d < limit; d++)
   {
      double s = 0.0;
      for(int k = 0; k < 14; k++)
      {
         int idx = d + k;
         double h = iHigh(_Symbol, tf, idx - 1);
         double l = iLow(_Symbol, tf, idx - 1);
         double c = iClose(_Symbol, tf, idx);
         double tr = MathMax(h - l, MathMax(MathAbs(h - c), MathAbs(l - c)));
         s += tr;
      }
      double atr = s / 14.0;
      if(baseATR14 > atr) cnt++;
   }
   if(divPct == 0.0) return 0.0;
   return ((double)cnt / divPct) * 100.0;
}

bool BL_F90SignalM15()
{
   if(Bars(_Symbol, PERIOD_M15) < 230 || Bars(_Symbol, PERIOD_H4) < 60) return false;
   double sum50 = 0.0, sum200 = 0.0;
   for(int i = 1; i <= 200; i++)
   {
      double c = iClose(_Symbol, PERIOD_M15, i);
      sum200 += c;
      if(i <= 50) sum50 += c;
   }
   double sma50 = sum50 / 50.0;
   double sma200 = sum200 / 200.0;
   double c1 = iClose(_Symbol, PERIOD_M15, 1);
   double dist = (sma200 > 0.0) ? ((c1 - sma200) / sma200 * 100.0) : 0.0;
   double atr  = (Bars(_Symbol, PERIOD_M15) >= 514) ? BL_AtrSpikeRatioPct(PERIOD_M15, 500, 500.0) : 0.0;
   bool bull_ok = (sma50 <= sma200 && dist <= -0.5 && atr <= 65.0);

   double h4c1 = iClose(_Symbol, PERIOD_H4, 1);
   double h4c51 = iClose(_Symbol, PERIOD_H4, 51);
   double h4mom = (h4c51 > 0.0) ? ((h4c1 - h4c51) / h4c51 * 100.0) : 0.0;
   double sumH4 = 0.0;
   for(int i = 1; i <= 50; i++) sumH4 += iClose(_Symbol, PERIOD_H4, i);
   double h4sma = sumH4 / 50.0;
   double h4dist = (h4sma > 0.0) ? ((h4c1 - h4sma) / h4sma * 100.0) : 0.0;
   double h4atr = (Bars(_Symbol, PERIOD_H4) >= 264) ? BL_AtrSpikeRatioPct(PERIOD_H4, 250, 250.0) : 0.0;
   bool bear_ok = (h4atr <= 50.0 && h4mom > 0.5 && h4dist >= 0.4);
   return (bull_ok || bear_ok);
}

bool BL_F90SignalH4()
{
   if(Bars(_Symbol, PERIOD_M15) < 230) return false;
   double c1 = iClose(_Symbol, PERIOD_M15, 1);
   double c11 = iClose(_Symbol, PERIOD_M15, 11);
   double c51 = iClose(_Symbol, PERIOD_M15, 51);
   double mom10 = (c11 > 0.0) ? ((c1 - c11) / c11 * 100.0) : 0.0;
   double mom50 = (c51 > 0.0) ? ((c1 - c51) / c51 * 100.0) : 0.0;
   double sum200 = 0.0, sumPrev = 0.0;
   for(int i = 1; i <= 200; i++) sum200 += iClose(_Symbol, PERIOD_M15, i);
   for(int i = 21; i <= 220; i++) sumPrev += iClose(_Symbol, PERIOD_M15, i);
   double sma200 = sum200 / 200.0;
   double smaPrev = sumPrev / 200.0;
   double slope = (sma200 > 0.0) ? ((sma200 - smaPrev) / sma200 * 100.0) : 0.0;
   double dist = (sma200 > 0.0) ? ((c1 - sma200) / sma200 * 100.0) : 0.0;
   double atrSpike = (Bars(_Symbol, PERIOD_M15) >= 514) ? BL_AtrSpikeRatioPct(PERIOD_M15, 500, 500.0) : 0.0;
   bool c_a = (mom10 > 0.55 && slope >= 0.058 && slope <= 0.158 && dist >= 1.0);
   bool c_b = (mom10 > 0.456 && slope >= 0.058 && slope <= 0.2 && atrSpike >= 92.0);
   bool c_c = (mom10 > 0.456 && slope >= 0.058 && slope <= 0.2 && mom50 > 1.0);
   return (c_a || c_b || c_c);
}

bool BL_IsNewH4Bar()
{
   datetime t = iTime(_Symbol, PERIOD_H4, 0);
   if(t <= 0) return false;
   if(t != g_blLastH4Bar)
   {
      g_blLastH4Bar = t;
      return true;
   }
   return false;
}

bool BL_IsNewEvenH1Bar()
{
   datetime t = iTime(_Symbol, PERIOD_H1, 0);
   if(t <= 0) return false;
   MqlDateTime dt;
   TimeToStruct(t, dt);
   if((dt.hour & 1) != 0) return false;
   if(t != g_blLastEvenH1)
   {
      g_blLastEvenH1 = t;
      return true;
   }
   return false;
}

//--- dynamic level calculation + de-overlap (only when smoothing>=2 / mode27)
void BL_UpdateLevels(int ci, bool condDeOverlap, double ask, double bid, double &buyOut, double &sellOut)
{
   BlChanCfg cfg = g_ch[ci];
   double buyLvl = BL_HighestM15(cfg.lookback);
   double sellLvl = BL_LowestM15(cfg.lookback);
   if(!condDeOverlap || !g_blDeOverlap || !cfg.allowDeOverlap)
   {
      buyOut = buyLvl; sellOut = sellLvl;
      return;
   }
   long effMagic = g_blMagic + cfg.magicOff;
   int buyPendingCnt = 0, sellPendingCnt = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong t = OrderGetTicket(i);
      if(t == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if(OrderGetInteger(ORDER_MAGIC) != effMagic) continue;
      ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if(ot == ORDER_TYPE_BUY_STOP) buyPendingCnt++;
      else if(ot == ORDER_TYPE_SELL_STOP) sellPendingCnt++;
   }
   int cands[7] = {20, 22, 25, 32, 35, 40, 50};
   int nCands = 7;
   if(g_blDeOverlap27) { cands[3] = 27; nCands = 4; }
   double outBuy = buyLvl, outSell = sellLvl;
   if(buyLvl > 0.0)
   {
      double minAskTrig = ask + ask * cfg.stepMinPct / 100.0;
      double shiftedBuy = buyLvl + buyLvl * cfg.deOverlapStepPct * (double)buyPendingCnt / 100.0;
      if(buyLvl >= minAskTrig && BL_HasNearbyOrder(0, shiftedBuy))
      {
         double bestCand = -1.0, bestDiff = 1e18;
         for(int k = 0; k < nCands; k++)
         {
            int w = (int)MathRound((double)(cands[k] * cfg.baseLookback) / 30.0);
            double cand = BL_HighestM15(w);
            if(cand <= 0.0 || cand < minAskTrig) continue;
            if(BL_HasNearbyOrder(0, cand)) continue;
            double diff = MathAbs(cand - shiftedBuy);
            if(diff < bestDiff) { bestDiff = diff; bestCand = cand; }
         }
         if(bestCand > 0.0)
            outBuy = bestCand / (1.0 + (double)buyPendingCnt * cfg.deOverlapStepPct / 100.0);
      }
   }
   if(sellLvl > 0.0)
   {
      double maxBidTrig = bid - bid * cfg.stepMinPct / 100.0;
      double shiftedSell = sellLvl - sellLvl * cfg.deOverlapStepPct * (double)sellPendingCnt / 100.0;
      if(sellLvl <= maxBidTrig && BL_HasNearbyOrder(1, shiftedSell))
      {
         double bestCand = -1.0, bestDiff = 1e18;
         for(int k = 0; k < nCands; k++)
         {
            int w = (int)MathRound((double)(cands[k] * cfg.baseLookback) / 30.0);
            double cand = BL_LowestM15(w);
            if(cand <= 0.0 || cand > maxBidTrig) continue;
            if(BL_HasNearbyOrder(1, cand)) continue;
            double diff = MathAbs(cand - shiftedSell);
            if(diff < bestDiff) { bestDiff = diff; bestCand = cand; }
         }
         if(bestCand > 0.0)
            outSell = bestCand / (1.0 - (double)sellPendingCnt * cfg.deOverlapStepPct / 100.0);
      }
   }
   buyOut = outBuy; sellOut = outSell;
}

//--- BE-lock trail per channel position (reference CoreTrailBuy/Sell)
void BL_CoreTrailBuy(const BlChanCfg &cfg, ulong ticket)
{
   if(!PositionSelectByTicket(ticket)) return;
   if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != POSITION_TYPE_BUY) return;
   double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
   double curSL     = PositionGetDouble(POSITION_SL);
   double curTP     = PositionGetDouble(POSITION_TP);
   if(openPrice <= 0.0) return;
   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk)) return;
   if(tk.bid <= openPrice * (1.0 + 0.15 / 100.0)) return;
   if(curSL > 0.0 && curSL >= openPrice - 1e-9) return;
   if(openPrice >= tk.bid * (1.0 - 5.0 * g_blSmoothCoeff / 100.0)) return;
   double lockPct = MathMax(g_blSmoothCoeff, 0.02);
   double candSL = BL_NormPrice(openPrice * (1.0 + lockPct / 100.0));
   if(curSL > 0.0 && candSL <= curSL + 1e-9) return;
   BL_ModifySLTP(ticket, candSL, curTP, false, true, true);
}

void BL_CoreTrailSell(const BlChanCfg &cfg, ulong ticket)
{
   if(!PositionSelectByTicket(ticket)) return;
   if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != POSITION_TYPE_SELL) return;
   double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
   double curSL     = PositionGetDouble(POSITION_SL);
   double curTP     = PositionGetDouble(POSITION_TP);
   if(openPrice <= 0.0) return;
   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk)) return;
   if(tk.ask >= openPrice * (1.0 - 0.15 / 100.0)) return;
   if(curSL > 0.0 && curSL <= openPrice + 1e-9) return;
   if(openPrice <= tk.ask * (1.0 + 5.0 * g_blSmoothCoeff / 100.0)) return;
   double lockPct = MathMax(g_blSmoothCoeff, 0.02);
   double candSL = BL_NormPrice(openPrice * (1.0 - lockPct / 100.0));
   if(curSL > 0.0 && candSL >= curSL - 1e-9) return;
   BL_ModifySLTP(ticket, candSL, curTP, false, true, true);
}

//--- place a core stop order (reference CorePlaceStopOrder)
bool BL_CorePlaceStop(int ci, bool isBuy, double entryPrice, int cntPendingStop, const MqlTick &tk)
{
   BlChanCfg cfg = g_ch[ci];
   datetime now = TimeCurrent();
   if(!BL_TradeSessionOpen(now)) return false;
   if(BL_InMarketClosedCooldown(now)) return false;
   if(!BL_TotalPosAllows(0)) return false;
   if(!QN_RiskCapAllows(1.0)) return false;
   double normEntry = BL_NormPrice(entryPrice);
   if((!g_blAllowOverlap || cfg.dedupPrice) &&
      BL_CountSameSideNearPrice(isBuy, normEntry, BL_DefaultOverlapTol(normEntry)) >= 1)
   {
      g_blLastRetcode = TRADE_RETCODE_REJECT;
      return false;
   }

   double lots = BL_LotForOrder(isBuy ? 1 : -1, entryPrice,
                                isBuy ? entryPrice * (1.0 - cfg.slPct / 100.0) : entryPrice * (1.0 + cfg.slPct / 100.0),
                                g_blFixedMode, g_blFixedLot, g_blRiskPct);
   if(lots <= 0.0) return false;
   bool needMoneyCheck = g_blFixedMode;
   if(cfg.f90Type > 0 && cntPendingStop > 0)
   {
      double steps = MathFloor(lots * 1.5 / g_blLotStep + 1e-9);
      lots = NormalizeDouble(MathMax(g_blLotMin, steps * g_blLotStep), g_blLotDigits);
      if(g_blLotMax > 0.0 && lots > g_blLotMax) lots = g_blLotMax;
      needMoneyCheck = true;
   }
   if(!g_blFixedMode && needMoneyCheck) lots = BL_MarginCapLot(isBuy, entryPrice, lots);
   double symVmin = g_blLotMin, symVmax = g_blLotMax;
   if(lots <= 0.0 || (symVmin > 0.0 && lots < symVmin) || (symVmax > 0.0 && lots > symVmax)) return false;
   if(g_blFixedMode && !BL_MoneyOk(isBuy, lots, entryPrice)) return false;

   double spread = tk.ask - tk.bid;
   double effSlPct = cfg.slPct;
   if(g_blSmoothBit && cfg.allowSmoothHalve && BL_CountAtSamePrice(isBuy, entryPrice) >= 2)
      effSlPct *= 0.5;
   double sl = 0.0, tp = 0.0;
   if(isBuy)
   {
      if(effSlPct > 0.0) sl = BL_NormPrice(entryPrice - spread - entryPrice * effSlPct / 100.0);
      if(cfg.tpPct > 0.0) tp = BL_NormPrice(entryPrice + entryPrice * cfg.tpPct / 100.0);
   }
   else
   {
      if(effSlPct > 0.0) sl = BL_NormPrice(entryPrice + spread + entryPrice * effSlPct / 100.0);
      if(cfg.tpPct > 0.0) tp = BL_NormPrice(entryPrice - entryPrice * cfg.tpPct / 100.0);
   }
   string comment = "BL|C" + IntegerToString(ci);
   ulong ord = 0;
   if(!BL_SendStop(isBuy, lots, entryPrice, sl, tp, g_blMagic + cfg.magicOff, comment, cfg.expMinutes, ord))
      return false;
   return true;
}

//--- track the outcome of a channel entry attempt (bitmask side: 1=buy, 2=sell)
void BL_CoreTrackAttempt(int ci, int sideBit, bool sent, bool isRetry)
{
   if(sent)
   {
      g_chRetrySide[ci] &= (~sideBit);
      if(g_chRetrySide[ci] == 0) g_chRetryLeft[ci] = 0;
      return;
   }
   bool transient = BL_IsTransientRetcode(g_blLastRetcode);
   if(!isRetry)
   {
      if(transient)
      {
         g_chRetrySide[ci] |= sideBit;
         if(g_chRetryLeft[ci] <= 0) g_chRetryLeft[ci] = 3;
         g_chRetryUntil[ci] = TimeCurrent() + 45;
      }
   }
   else
   {
      if(transient && g_chRetryLeft[ci] > 0) g_chRetryLeft[ci]--;
      else g_chRetrySide[ci] &= (~sideBit);
      if(g_chRetryLeft[ci] <= 0) g_chRetrySide[ci] = 0;
   }
}

//--- manage one channel (positions trail + pending sweep + entries)
//    retryMask: 0 = normal decision, bitmask (1=buy, 2=sell, 3=both) = retry only failed sides
void BL_ExecChannel(int ci, bool condEntry, const MqlTick &tk, int retryMask = 0)
{
   BlChanCfg cfg = g_ch[ci];
   long magic = g_blMagic + cfg.magicOff;
   int cntBuyPos = 0, cntSellPos = 0, cntBuyStop = 0, cntSellStop = 0;

   // 1. trailing of open positions
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != magic) continue;
      ENUM_POSITION_TYPE pt = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      if(pt == POSITION_TYPE_BUY)       { cntBuyPos++;  BL_CoreTrailBuy(cfg, ticket); }
      else if(pt == POSITION_TYPE_SELL) { cntSellPos++; BL_CoreTrailSell(cfg, ticket); }
   }

   // 2. pending sweep + counts (also cancel resting pendings during high-impact news or risk-cap)
   datetime now = TimeCurrent();
   ulong nowUs = GetMicrosecondCount();
   bool newsBlk = BL_NewsBlocked(now);
   bool riskBlk = QN_RiskCapReached();
   long expDurSec = (long)cfg.expMinutes * 60 + 60;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong ticket = OrderGetTicket(i);
      if(ticket == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if(OrderGetInteger(ORDER_MAGIC) != magic) continue;
      ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      datetime tSetup = (datetime)OrderGetInteger(ORDER_TIME_SETUP);
      if((int)ot >= 2 && (int)ot <= 5)
      {
         datetime tExp = (datetime)OrderGetInteger(ORDER_TIME_EXPIRATION);
         bool expired = (tExp > 0) ? (now >= tExp + 60) : (tExp == 0 && now >= tSetup + expDurSec);
         if((expired || newsBlk || riskBlk) && !BL_InMarketClosedCooldown(now))
         {
            // On Live, async delete returns false while queued; exclude in-flight removals from pending count
            if(BL_DeleteOrder(ticket, true) || (!g_blIsTester && BL_IsAsyncDelInFlight(ticket, nowUs))) continue;
         }
      }
      if(ot == ORDER_TYPE_BUY_STOP) cntBuyStop++;
      else if(ot == ORDER_TYPE_SELL_STOP) cntSellStop++;
   }

   if(!condEntry || newsBlk || riskBlk) return;
   double buyLevel = g_chBuyLvl[ci];
   double sellLevel = g_chSellLvl[ci];
   if(buyLevel <= 0.0 || sellLevel <= 0.0) return;

   int positionWeight = 2;
   bool allowBuy  = (cfg.maxPend > 0) ? ((cntBuyStop  + positionWeight * cntBuyPos)  < cfg.maxPend) : (cntBuyStop  <= 0);
   bool allowSell = (cfg.maxPend > 0) ? ((cntSellStop + positionWeight * cntSellPos) < cfg.maxPend) : (cntSellStop <= 0);

   bool isRetry = (retryMask != 0);
   if(allowBuy && (!isRetry || (retryMask & 1) != 0))
   {
      double thresh = tk.ask + tk.ask * cfg.slEntryStepPct / 100.0;
      if(buyLevel >= thresh)
      {
         double entry = buyLevel + buyLevel * cfg.extraMinDistPct * (double)cntBuyStop / 100.0;
         bool sent = BL_CorePlaceStop(ci, true, entry, cntBuyStop, tk);
         BL_CoreTrackAttempt(ci, 1, sent, isRetry);
      }
      else if(isRetry) { g_chRetrySide[ci] &= (~1); if(g_chRetrySide[ci] == 0) g_chRetryLeft[ci] = 0; }
   }
   if(allowSell && (!isRetry || (retryMask & 2) != 0))
   {
      double thresh = tk.bid - tk.bid * cfg.slEntryStepPct / 100.0;
      if(sellLevel <= thresh)
      {
         double entry = sellLevel - sellLevel * cfg.extraMinDistPct * (double)cntSellStop / 100.0;
         bool sent = BL_CorePlaceStop(ci, false, entry, cntSellStop, tk);
         BL_CoreTrackAttempt(ci, 2, sent, isRetry);
      }
      else if(isRetry) { g_chRetrySide[ci] &= (~2); if(g_chRetrySide[ci] == 0) g_chRetryLeft[ci] = 0; }
   }
}

//--- 15-second heartbeat: entries on new H4 bar + management (reference RunCoreDispatch)
void BL_CoreHeartbeat()
{
   datetime now = TimeCurrent();
   if(!BL_TradeSessionOpen(now)) return;
   MqlDateTime dt;
   TimeToStruct(now, dt);
   if(dt.day_of_year < 4 || (dt.hour == 0 && dt.min < 3)) return;
   if(Bars(_Symbol, PERIOD_M15) < 1500) return;

   bool newH4 = BL_IsNewH4Bar();
   bool sprOk = BL_SpreadOk();
   bool allow = (g_blAllowEntries && !BL_NewsBlocked(now));
   bool condC  = (allow && newH4 && sprOk);
   bool condM0 = (allow && newH4 && !g_blSpreadInCond) ? (allow && newH4) : condC;
   if(!g_blSpreadInCond) condM0 = (allow && newH4);

   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk)) return;

   // signals computed at most once per heartbeat
   int f90m15 = -1, f90h4 = -1;
   int evenH1 = -1;
   for(int ci = 0; ci < g_chCount; ci++)
   {
      bool fresh = condM0;
      if(g_ch[ci].condType == 1)
      {
         if(evenH1 < 0) evenH1 = (allow && sprOk && BL_IsNewEvenH1Bar()) ? 1 : 0;
         fresh = (evenH1 == 1);
      }
      else if(g_ch[ci].f90Type == 1)
      {
         if(condC)
         {
            if(f90m15 < 0) f90m15 = BL_F90SignalM15() ? 1 : 0;
            fresh = (f90m15 == 1);
         }
         else fresh = false;
      }
      else if(g_ch[ci].f90Type == 2)
      {
         if(condC)
         {
            if(f90h4 < 0) f90h4 = BL_F90SignalH4() ? 1 : 0;
            fresh = (f90h4 == 1);
         }
         else fresh = false;
      }
      if(fresh)
      {
         // a new bar opportunity supersedes any stale retry state
         g_chRetryLeft[ci] = 0; g_chRetrySide[ci] = 0;
      }
      else if(g_chRetryLeft[ci] > 0 && now > g_chRetryUntil[ci])
      {
         g_chRetryLeft[ci] = 0; g_chRetrySide[ci] = 0;
      }
      int retryMask = 0;
      bool condEntry = fresh;
      if(!fresh && g_chRetryLeft[ci] > 0 && g_chRetrySide[ci] != 0 && now <= g_chRetryUntil[ci] && g_blAllowEntries)
      {
         condEntry = true;
         retryMask = g_chRetrySide[ci];
      }
      double buyLvl = 0.0, sellLvl = 0.0;
      BL_UpdateLevels(ci, condEntry, tk.ask, tk.bid, buyLvl, sellLvl);
      g_chBuyLvl[ci] = buyLvl;
      g_chSellLvl[ci] = sellLvl;
      BL_ExecChannel(ci, condEntry, tk, retryMask);
   }
}

//--- every-tick BE-arm protection for core channel positions (O(1) skip when corePosCount == 0)
void BL_CoreTickProtect()
{
   if(g_snap.valid && !g_snap.dirty && g_snap.corePosCount == 0) return;
   MqlTick tick;
   if(g_snap.valid && !g_snap.dirty && g_snap.tickOk) tick = g_snap.tick;
   else if(!SymbolInfoTick(_Symbol, tick)) return;
   if(tick.bid <= 0.0 || tick.ask <= 0.0) return;
   ulong nowUs        = (g_snap.valid && !g_snap.dirty) ? g_snap.nowUs : GetMicrosecondCount();
   double lockPct     = MathMax(g_blSmoothCoeff, 0.02);
   double armBuy      = tick.bid * (1.0 - 5.0 * g_blSmoothCoeff / 100.0);
   double armSell     = tick.ask * (1.0 + 5.0 * g_blSmoothCoeff / 100.0);
   long beMagicLo = g_blMagic + 2;
   long beMagicHi = g_blMagic + 20;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      long mg = PositionGetInteger(POSITION_MAGIC);
      if(mg < beMagicLo || mg > beMagicHi) continue;
      if(BL_InModBackoff(tk, nowUs) || (!g_blIsTester && BL_IsAsyncModInFlight(tk, nowUs))) continue;
      ENUM_POSITION_TYPE ptype = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      double openPr = PositionGetDouble(POSITION_PRICE_OPEN);
      double curSL  = PositionGetDouble(POSITION_SL);
      double curTP  = PositionGetDouble(POSITION_TP);
      if(openPr <= 0.0) continue;
      if(ptype == POSITION_TYPE_BUY)
      {
         if((curSL <= 0.0 || curSL < openPr - 1e-9) && openPr < armBuy)
         {
            double desiredSL = BL_NormPrice(openPr * (1.0 + lockPct / 100.0));
            if(curSL <= 0.0 || desiredSL > curSL + 1e-9)
               BL_ModifySLTP(tk, desiredSL, curTP, false, true, true);
         }
      }
      else if(ptype == POSITION_TYPE_SELL)
      {
         if((curSL <= 0.0 || curSL > openPr + 1e-9) && openPr > armSell)
         {
            double desiredSL = BL_NormPrice(openPr * (1.0 - lockPct / 100.0));
            if(curSL <= 0.0 || desiredSL < curSL - 1e-9)
               BL_ModifySLTP(tk, desiredSL, curTP, false, true, true);
         }
      }
   }
}

void BL_AddChannel(int magicOff, int baseLookback, int lookback, double slPct, double tpPct,
                   int expMinutes, int maxPend, int f90Type, double extraMinDistPct,
                   double slEntryStepPct, double stepPct, double stepMinPct, int condType = 0,
                   bool dedupPrice = false, bool allowSmoothHalve = true, bool allowDeOverlap = true)
{
   if(g_chCount >= BL_MAX_CHANNELS) return;
   int i = g_chCount++;
   g_ch[i].condType = condType;
   g_ch[i].magicOff = magicOff;
   g_ch[i].baseLookback = baseLookback;
   g_ch[i].lookback = lookback;
   g_ch[i].deOverlapStepPct = stepPct;
   g_ch[i].stepMinPct = stepMinPct;
   g_ch[i].extraMinDistPct = extraMinDistPct;
   g_ch[i].slEntryStepPct = slEntryStepPct;
   g_ch[i].slPct = slPct;
   g_ch[i].tpPct = tpPct;
   g_ch[i].expMinutes = expMinutes;
   g_ch[i].maxPend = maxPend;
   g_ch[i].f90Type = f90Type;
   g_ch[i].slotIdx = i;
   g_ch[i].dedupPrice = dedupPrice;
   g_ch[i].allowSmoothHalve = allowSmoothHalve;
   g_ch[i].allowDeOverlap = allowDeOverlap;
   g_chBuyLvl[i] = 0.0;
   g_chSellLvl[i] = 0.0;
   g_chRetryUntil[i] = 0;
   g_chRetryLeft[i] = 0;
   g_chRetrySide[i] = 0;
}

//--- strategy channel presets -------------------------------------------------
// NOTE: lookbacks below already include the reference "auto smoothing" scaling
// (mode 15/24/27/30 (smooth>=2 or mode 27): specific channels x22/30 or x32/30).
// Format: BL_AddChannel(magicOff, baseLookback, lookback, slPct, tpPct, expMinutes,
//                      maxPend, f90Type, extraMinDistPct, slEntryStepPct, stepPct, stepMinPct, condType)
void BL_SetupReset()
{
   g_chCount = 0;
   for(int i = 0; i < BL_MAX_CHANNELS; i++)
   {
      g_chRetryUntil[i] = 0; g_chRetryLeft[i] = 0; g_chRetrySide[i] = 0;
   }
   g_blSmoothCoeff = 0.0225; g_blSmoothBit = false; g_blSmoothGe2 = false;
   g_blDeOverlap = false; g_blDeOverlap27 = false; g_blSpreadInCond = true;
}

// Mode 15 "Combo Safe" (legacy Enum 3)
void BL_SetupComboSafe()
{
   BL_SetupReset();
   g_blSmoothBit = true; g_blSmoothGe2 = true; g_blDeOverlap = true;
   BL_AddChannel(3, 1500, 1100, 0.50, 0.40, 10000, 2, 0, 0.005, 0.30, 0.005, 0.30);
   BL_AddChannel(4, 1500, 1600, 0.85, 4.00, 15000, 1, 0, 0.005, 0.30, 0.005, 0.30);
   BL_AddChannel(10, 1500, 1500, 0.90, 0.50, 10000, 2, 1, 0.005, 0.30, 0.005, 0.30);
   BL_AddChannel(11, 1500, 1500, 0.90, 0.50, 10000, 2, 2, 0.005, 0.30, 0.005, 0.30);
}

// ComboSafe Clean (drops dead F90H4 channel 11; 6/6 yrs pos at Stress 2.0x)
void BL_SetupComboSafeClean()
{
   BL_SetupReset();
   g_blSmoothBit = true; g_blSmoothGe2 = true; g_blDeOverlap = true;
   BL_AddChannel(3, 1500, 1100, 0.50, 0.40, 10000, 2, 0, 0.005, 0.30, 0.005, 0.30);
   BL_AddChannel(4, 1500, 1600, 0.85, 4.00, 15000, 1, 0, 0.005, 0.30, 0.005, 0.30);
   BL_AddChannel(10, 1500, 1500, 0.90, 0.50, 10000, 2, 1, 0.005, 0.30, 0.005, 0.30);
}

// HiWR v2 (2 channels, SL90 $24.8, MaxDD 8.9R, MaxCL 4)
void BL_SetupHiWRv2()
{
   BL_SetupReset();
   g_blSmoothCoeff = 0.0225;
   BL_AddChannel(12, 1500, 1500, 0.50, 1.50, 5000, 1, 0,  0.005, 0.30,  0.005, 0.30);
   BL_AddChannel(13,  500,  500, 0.50, 0.40, 5000, 1, 0, -0.006, 0.20, -0.006, 0.20);
}

// SuperCore (ComboSafe Clean 3ch + deduplicated HiWR v2 500-bar channel; drops 96.5%-dup HW_1500)
void BL_SetupSuperCore()
{
   BL_SetupReset();
   g_blSmoothBit = true; g_blSmoothGe2 = true; g_blDeOverlap = true;
   BL_AddChannel( 3, 1500, 1100, 0.50, 0.40, 10000, 2, 0,  0.005, 0.30,  0.005, 0.30);
   BL_AddChannel( 4, 1500, 1600, 0.85, 4.00, 15000, 1, 0,  0.005, 0.30,  0.005, 0.30);
   BL_AddChannel(10, 1500, 1500, 0.90, 0.50, 10000, 2, 1,  0.005, 0.30,  0.005, 0.30);
   BL_AddChannel(13,  500,  500, 0.50, 0.40,  5000, 1, 0, -0.006, 0.20, -0.006, 0.20, 0, true, false, false);
}

// Mode 13 "GOLD ALL"
void BL_SetupGoldAll()
{
   BL_SetupReset();
   BL_AddChannel(2, 750, 750, 0.10, 2.0, 5000, 1, 0, -0.006, 0.20, -0.006, 0.20);
   BL_AddChannel(3, 1500, 1500, 0.50, 1.5, 5000, 1, 0, 0.005, 0.30, 0.005, 0.30);
   BL_AddChannel(4, 500, 500, 0.50, 0.4, 5000, 1, 0, -0.006, 0.20, -0.006, 0.20);
   BL_AddChannel(5, 1500, 1500, 0.85, 4.0, 15000, 1, 0, 0.005, 0.30, 0.005, 0.30);
   BL_AddChannel(12, 1500, 1500, 0.85, 5.0, 5000, 1, 0, 0.005, 0.30, 0.005, 0.30);
   BL_AddChannel(13, 1500, 1500, 0.50, 0.4, 10000, 2, 0, 0.005, 0.30, 0.005, 0.30);
   BL_AddChannel(16, 1500, 1500, 0.90, 0.5, 10000, 2, 1, 0.005, 0.30, 0.005, 0.30);
}

#endif
