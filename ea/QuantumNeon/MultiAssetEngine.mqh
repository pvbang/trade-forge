//+------------------------------------------------------------------+
//| MultiAssetEngine.mqh — Phase 8 Validated Non-XAU Multi-Asset     |
//| Engines (v1.21):                                                 |
//|  1) Enum 13 (magic base+81): US Index D1 RSI(2) MR               |
//|     Long-only D1 Close > EMA200 & Wilder RSI(2) <= 10 (shift 1)  |
//|     SL = 2.0*ATR14(D1), TP = 1.5R (3.0*ATR14), NO BE, 5d hold    |
//|     Validated on USTEC/US500/US30 (95-98% Stress-2x PF retention,|
//|     100% 2D Plateau, PASS Lookahead, ~0.00 corr with XAU Trio).  |
//|  2) Enum 14 (magic base+82): Crypto H4 Donchian(40) CTA          |
//|     24/7 H4 Close[1] > max(High[2..41]) / < min(Low[2..41])      |
//|     SL = 2.5*ATR14(H4), NO TP cap, BE +1.0R, Chandelier 2.5*ATR  |
//|     from +1.0R, 24h entry cooldown. Validated on BTCUSD (6/6     |
//|     positive years even at 2.0x stress, 100% Plateau, PASS LA).  |
//|  3) Enum 15 (magic base+83): Global D1 Donchian(20) CTA          |
//|     D1 Close[1] > max(High[2..21]) / < min(Low[2..21])           |
//|     SL = 2.0*ATR14(D1), NO TP cap, BE +1.0R, Chandelier 2.5*ATR  |
//|     from +1.0R, 48h entry cooldown. Validated on USTEC/BTCUSD.   |
//+------------------------------------------------------------------+
#ifndef QN_MULTIASSET_MQH
#define QN_MULTIASSET_MQH

#include "Exec.mqh"
#include "StratUtil.mqh"

#define MA_IDX_MR_MAGIC_OFF    81
#define MA_CRYPTO_H4_MAGIC_OFF 82
#define MA_GLOBAL_D1_MAGIC_OFF 83

#define MA_MODE_IDX_MR_RSI2    1
#define MA_MODE_CRYPTO_H4_CTA  2
#define MA_MODE_GLOBAL_D1_CTA  3

#define MA_SPREAD_MAX_ATR      0.15   // symbol-agnostic spread guard: spread <= 15% of signal-TF ATR14
#define MA_IDX_MR_MAX_HOLD_SEC (5 * 86400)
#define MA_H4_CD_SEC           (24 * 3600)
#define MA_D1_CD_SEC           (48 * 3600)
#define MA_D1_RETRY_SEC        7200   // 2h retry window covers CME 1h daily break + rollover spread spike
#define MA_H4_RETRY_SEC        900    // allow retrying transient rollover spread/session blocks in 1st 15m

int      g_maMode      = 0;
datetime g_maLastBar   = 0;
datetime g_maLastEntry = 0;
bool     g_maCdRestored= false;
int      g_maRetries   = 0;
datetime g_maNextTry   = 0;
int      hMaEma200D1   = INVALID_HANDLE;
int      hMaRsi2D1     = INVALID_HANDLE;
int      hMaAtrD1      = INVALID_HANDLE;
int      hMaAtrH4      = INVALID_HANDLE;

//--- lightweight status for SignalFx chip
int      g_maSigDir    = 0;
double   g_maLastLevel = 0.0;

long QN_MaMagic()
{
   if(g_maMode == MA_MODE_IDX_MR_RSI2)   return g_blMagic + MA_IDX_MR_MAGIC_OFF;
   if(g_maMode == MA_MODE_CRYPTO_H4_CTA) return g_blMagic + MA_CRYPTO_H4_MAGIC_OFF;
   return g_blMagic + MA_GLOBAL_D1_MAGIC_OFF;
}

void QN_MaDeinit()
{
   if(hMaEma200D1 != INVALID_HANDLE) { IndicatorRelease(hMaEma200D1); hMaEma200D1 = INVALID_HANDLE; }
   if(hMaRsi2D1   != INVALID_HANDLE) { IndicatorRelease(hMaRsi2D1);   hMaRsi2D1   = INVALID_HANDLE; }
   if(hMaAtrD1    != INVALID_HANDLE) { IndicatorRelease(hMaAtrD1);    hMaAtrD1    = INVALID_HANDLE; }
   if(hMaAtrH4    != INVALID_HANDLE) { IndicatorRelease(hMaAtrH4);    hMaAtrH4    = INVALID_HANDLE; }
}

void QN_MaRestoreCooldown()
{
   if(g_maCdRestored) return;
   if(g_blIsTester) { g_maCdRestored = true; return; }
   if(!TerminalInfoInteger(TERMINAL_CONNECTED) || AccountInfoInteger(ACCOUNT_LOGIN) <= 0) return;
   datetime tNow = TimeCurrent();
   if(tNow <= 72 * 3600) return;
   g_maCdRestored = true;
   long mg = QN_MaMagic();
   if(HistorySelect(tNow - 72 * 3600, tNow))
   {
      int nd = HistoryDealsTotal();
      for(int i = nd - 1; i >= 0; i--)
      {
         ulong dtk = HistoryDealGetTicket(i);
         if(dtk == 0) continue;
         if(HistoryDealGetString(dtk, DEAL_SYMBOL) != _Symbol) continue;
         if(HistoryDealGetInteger(dtk, DEAL_MAGIC) != mg) continue;
         if((ENUM_DEAL_ENTRY)HistoryDealGetInteger(dtk, DEAL_ENTRY) == DEAL_ENTRY_IN)
         {
            datetime dt = (datetime)HistoryDealGetInteger(dtk, DEAL_TIME);
            if(dt > g_maLastEntry) g_maLastEntry = dt;
            break;
         }
      }
   }
}

bool QN_MaInit(int mode)
{
   QN_MaDeinit();
   QN_SuTrailReset();
   g_maMode = mode;
   g_maLastBar = 0;
   g_maLastEntry = 0;
   g_maCdRestored = g_blIsTester;
   g_maRetries = 0;
   g_maNextTry = 0;
   g_maSigDir = 0;
   g_maLastLevel = 0.0;
   QN_MaRestoreCooldown();
   bool ok = false;
   if(mode == MA_MODE_IDX_MR_RSI2)
   {
      hMaEma200D1 = iMA(_Symbol, PERIOD_D1, 200, 0, MODE_EMA, PRICE_CLOSE);
      hMaRsi2D1   = iRSI(_Symbol, PERIOD_D1, 2, PRICE_CLOSE);
      hMaAtrD1    = iATR(_Symbol, PERIOD_D1, 14);
      ok = (hMaEma200D1 != INVALID_HANDLE && hMaRsi2D1 != INVALID_HANDLE && hMaAtrD1 != INVALID_HANDLE);
   }
   else if(mode == MA_MODE_CRYPTO_H4_CTA)
   {
      hMaAtrH4 = iATR(_Symbol, PERIOD_H4, 14);
      ok = (hMaAtrH4 != INVALID_HANDLE);
   }
   else if(mode == MA_MODE_GLOBAL_D1_CTA)
   {
      hMaAtrD1 = iATR(_Symbol, PERIOD_D1, 14);
      ok = (hMaAtrD1 != INVALID_HANDLE);
   }
   if(!ok) QN_MaDeinit();
   return ok;
}

bool QN_MaEntryAllowed(long magic, double atrVal, datetime now)
{
   if(!g_blAllowEntries) return false;
   if(BL_NewsBlocked(now)) return false;
   if(!BL_TradeSessionOpen(now) || BL_InMarketClosedCooldown(now)) return false;
   if(!BL_SpreadOk()) return false;
   if(atrVal <= 0.0) return false;
   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk) || tk.ask <= 0.0 || tk.bid <= 0.0) return false;
   if((tk.ask - tk.bid) > atrVal * MA_SPREAD_MAX_ATR) return false;
   if(!QN_SuTotalPosAllows()) return false;
   if(QN_SuPosCount(magic) >= 1) return false;
   if(!QN_RiskCapAllows(1.0)) return false;
   return true;
}

void QN_MaManageTimeExit(long magic, datetime now)
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != magic) continue;
      datetime openTime = (datetime)PositionGetInteger(POSITION_TIME);
      if((long)(now - openTime) >= (long)MA_IDX_MR_MAX_HOLD_SEC)
         BL_ClosePosition(tk, "QN|IDX_MR_TIME");
   }
}

bool QN_MaOpenMarket(int side, double slDist, double tpR, long magic, string cmt)
{
   if(side == 0 || slDist <= 0.0) return false;
   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk)) return false;
   double entryPx = (side > 0) ? tk.ask : tk.bid;
   if(entryPx <= 0.0) return false;
   double sl = entryPx - (double)side * slDist;
   double tp = (tpR > 0.0) ? (entryPx + (double)side * slDist * tpR) : 0.0;
   double lots = QN_SuScaledLots(side, entryPx, sl, 1.0);
   if(lots <= 0.0) return false;
   if(g_blFixedMode && !BL_MoneyOk(side > 0, lots, entryPx)) return false;
   ulong pos = 0;
   return BL_SendMarket(side > 0, lots, sl, tp, magic, cmt, pos);
}

void QN_MaFinishAttempt(bool sent, datetime bar0, datetime now)
{
   if(sent)
   {
      g_maLastEntry = now;
      g_maLastBar = bar0;
      g_maRetries = 0;
      g_maNextTry = 0;
      return;
   }
   if(BL_IsTransientRetcode(g_blLastRetcode) && g_maRetries + 1 < 5)
   {
      g_maRetries++;
      g_maNextTry = now + 2;
      return; // allow bounded retry inside MA_*_RETRY_SEC window
   }
   g_maLastBar = bar0;
   g_maRetries = 0;
   g_maNextTry = 0;
}

void QN_MaTick(datetime now)
{
   if(!g_maCdRestored) QN_MaRestoreCooldown();
   long magic = QN_MaMagic();

   //--- 1) US Index D1 RSI(2) Mean-Reversion (Long-only, NO BE, 5-day time exit)
   if(g_maMode == MA_MODE_IDX_MR_RSI2)
   {
      if(!g_snap.valid || g_snap.dirty || g_snap.ownPosTotal > 0) QN_MaManageTimeExit(magic, now);
      datetime bar0 = QN_BarTimeCached(PERIOD_D1, now);
      if(bar0 <= 0 || bar0 == g_maLastBar) return;
      if(g_maNextTry > 0 && now < g_maNextTry) return;
      double ema[1], rsi[1], atr[1];
      if(CopyBuffer(hMaEma200D1, 0, 1, 1, ema) != 1) return;
      if(CopyBuffer(hMaRsi2D1,   0, 1, 1, rsi) != 1) return;
      if(CopyBuffer(hMaAtrD1,    0, 1, 1, atr) != 1) return;
      double c1 = iClose(_Symbol, PERIOD_D1, 1);
      if(c1 <= 0.0 || ema[0] <= 0.0 || atr[0] <= 0.0) return;
      g_maLastLevel = ema[0];
      bool buySig = (c1 > ema[0] && rsi[0] <= 10.0);
      g_maSigDir = buySig ? 1 : 0;
      if(!buySig || QN_SuPosCount(magic) >= 1 || (long)(now - bar0) > MA_D1_RETRY_SEC)
      {
         g_maLastBar = bar0; g_maRetries = 0; g_maNextTry = 0;
         return;
      }
      if(QN_MaEntryAllowed(magic, atr[0], now))
         QN_MaFinishAttempt(QN_MaOpenMarket(1, 2.0 * atr[0], 1.5, magic, "QN|IDX_MR"), bar0, now);
      return;
   }

   //--- 2) Crypto H4 Donchian(40) CTA (NO TP cap, BE +1.0R, Chandelier 2.5*ATR_H4 from +1.0R, 24h CD)
   if(g_maMode == MA_MODE_CRYPTO_H4_CTA)
   {
      QN_SuTrailTick(magic, true, 2.5, 1.0, true, 1.0, hMaAtrH4);
      datetime bar0 = QN_BarTimeCached(PERIOD_H4, now);
      if(bar0 <= 0 || bar0 == g_maLastBar) return;
      if(g_maNextTry > 0 && now < g_maNextTry) return;
      double atr[1];
      if(CopyBuffer(hMaAtrH4, 0, 1, 1, atr) != 1 || atr[0] <= 0.0) return;
      MqlRates r[];
      ArraySetAsSeries(r, true);
      if(CopyRates(_Symbol, PERIOD_H4, 1, 41, r) < 41) return;
      double c1 = r[0].close;
      double hh = r[1].high, ll = r[1].low;
      for(int k = 2; k <= 40; k++)
      {
         if(r[k].high > hh) hh = r[k].high;
         if(r[k].low  < ll) ll = r[k].low;
      }
      int side = 0;
      if(c1 > hh) { side = 1; g_maLastLevel = hh; }
      else if(c1 < ll) { side = -1; g_maLastLevel = ll; }
      g_maSigDir = side;
      bool inCd = (g_maLastEntry > 0 && (long)(now - g_maLastEntry) < MA_H4_CD_SEC);
      if(side == 0 || inCd || QN_SuPosCount(magic) >= 1 || (long)(now - bar0) > MA_H4_RETRY_SEC)
      {
         g_maLastBar = bar0; g_maRetries = 0; g_maNextTry = 0;
         return;
      }
      if(QN_MaEntryAllowed(magic, atr[0], now))
         QN_MaFinishAttempt(QN_MaOpenMarket(side, 2.5 * atr[0], 0.0, magic, "QN|CTA_H4"), bar0, now);
      return;
   }

   //--- 3) Global D1 Donchian(20) CTA (NO TP cap, BE +1.0R, Chandelier 2.5*ATR_D1 from +1.0R, 48h CD)
   if(g_maMode == MA_MODE_GLOBAL_D1_CTA)
   {
      QN_SuTrailTick(magic, true, 2.5, 1.0, true, 1.0, hMaAtrD1);
      datetime bar0 = QN_BarTimeCached(PERIOD_D1, now);
      if(bar0 <= 0 || bar0 == g_maLastBar) return;
      if(g_maNextTry > 0 && now < g_maNextTry) return;
      double atr[1];
      if(CopyBuffer(hMaAtrD1, 0, 1, 1, atr) != 1 || atr[0] <= 0.0) return;
      MqlRates r[];
      ArraySetAsSeries(r, true);
      if(CopyRates(_Symbol, PERIOD_D1, 1, 21, r) < 21) return;
      double c1 = r[0].close;
      double hh = r[1].high, ll = r[1].low;
      for(int k = 2; k <= 20; k++)
      {
         if(r[k].high > hh) hh = r[k].high;
         if(r[k].low  < ll) ll = r[k].low;
      }
      int side = 0;
      if(c1 > hh) { side = 1; g_maLastLevel = hh; }
      else if(c1 < ll) { side = -1; g_maLastLevel = ll; }
      g_maSigDir = side;
      bool inCd = (g_maLastEntry > 0 && (long)(now - g_maLastEntry) < MA_D1_CD_SEC);
      if(side == 0 || inCd || QN_SuPosCount(magic) >= 1 || (long)(now - bar0) > MA_D1_RETRY_SEC)
      {
         g_maLastBar = bar0; g_maRetries = 0; g_maNextTry = 0;
         return;
      }
      if(QN_MaEntryAllowed(magic, atr[0], now))
         QN_MaFinishAttempt(QN_MaOpenMarket(side, 2.0 * atr[0], 0.0, magic, "QN|CTA_D1"), bar0, now);
   }
}

#endif
