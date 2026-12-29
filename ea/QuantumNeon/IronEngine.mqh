//+------------------------------------------------------------------+
//| IronEngine.mqh — Iron Stops (Swing High-RR, Phase 8 v3)          |
//| Validated 6/6 positive years even at Stress 2.0x (PF 1.50,       |
//| Calmar 1.51; Base 1.0x PF 1.65, Calmar 1.96, 16/16 2D Plateau,   |
//| PASS Lookahead Truncation & Future-Corruption):                  |
//|  - Schedule: fixed London Close 16:00 UTC on new M30 bar open.   |
//|  - Direction: M15 MACD(12,26,9) + SAR(0.02,0.2) 3-pass rule      |
//|    aligned with Dual-TF trend (H4 EMA20/50 == D1 EMA20/50).      |
//|  - Bracket: SL = 2.0 * ATR14(H1), TP = 4.0R (8.0 * ATR14(H1)).   |
//|  - Management: M5-bar-close BE +1.5R; from +2.5R trail 1.2R &    |
//|    lock profit >= +1.0R while keeping broker TP at 4.0R.         |
//|  - Guards: digit-agnostic spread <= 0.05% of price, M30 gap >    |
//|    2.5h guard, IRON_MAX_POS = 3, BE+-aware PortfolioRiskCap.     |
//|  - Magic: base + 77 (zero collision across all 17 strategies).   |
//+------------------------------------------------------------------+
#ifndef QN_IRON_MQH
#define QN_IRON_MQH

#include "Exec.mqh"
#include "StratUtil.mqh"

#define IRON_MAGIC_OFF        77     // preserved from Phase 8 v3
#define IRON_MAX_POS          3      // max simultaneous Iron positions
#define IRON_SPREAD_MAX_PCT   0.0005 // digit- & symbol-agnostic spread guard (0.05% of price)
#define IRON_GAP_SEC          9000   // gap guard: skip after M30 gap > 2.5 h
#define IRON_UTC_HOUR         16     // London Close 16:00 UTC
#define IRON_UTC_MIN          0
#define IRON_SL_ATR           2.0    // SL = open -/+ 2.0 * ATR14(H1)
#define IRON_TP_R             4.0    // TP = 4.0R (= 8.0 * ATR14(H1))
#define IRON_BE_R             1.5    // move SL to entry after +1.5R favourable
#define IRON_TRAIL_START_R    2.5    // activate lock+trail at +2.5R
#define IRON_TRAIL_DIST_R     1.2    // trail 1.2R behind MFE
#define IRON_LOCK_R           1.0    // profit floor >= +1.0R once trail activates

bool     g_irCtxReady = false;
datetime g_irLastBar0 = 0;
datetime g_irStartTime = 0;
int      hIrMacd = INVALID_HANDLE;
int      hIrSar = INVALID_HANDLE;
int      hIrEma20H4 = INVALID_HANDLE;
int      hIrEma50H4 = INVALID_HANDLE;
int      hIrEma20D1 = INVALID_HANDLE;
int      hIrEma50D1 = INVALID_HANDLE;
int      hIrAtr1H = INVALID_HANDLE;

long QN_IronMagic()
{
   return g_blMagic + IRON_MAGIC_OFF;
}

//--- last evaluation / signal state (read-only for the chart overlay)
bool     g_irEvalConsensus = false;
int      g_irEvalSide = 0;
int      g_irEvalVotes = 0;
double   g_irEvalShare = 0.0;
int      g_irEvalSlm = 0, g_irEvalTpm = 0;
datetime g_irSigBar = 0;
int      g_irSigDir = 0, g_irSigSlm = 0, g_irSigTpm = 0, g_irSigVotes = 0;
double   g_irSigSl = 0.0, g_irSigTp = 0.0;
bool     g_irSigFallback = false;
string   g_irNextStr = "";

void QN_IronResetState()
{
   g_irCtxReady = false;
   g_irLastBar0 = 0;
   g_irStartTime = 0;
   g_irEvalConsensus = false;
   g_irEvalSide = 0; g_irEvalVotes = 0; g_irEvalShare = 0.0;
   g_irEvalSlm = 0; g_irEvalTpm = 0;
   g_irSigBar = 0; g_irSigDir = 0; g_irSigSlm = 0; g_irSigTpm = 0; g_irSigVotes = 0;
   g_irSigSl = 0.0; g_irSigTp = 0.0; g_irSigFallback = false;
   g_irNextStr = "";
}

void QN_IronDeinit()
{
   if(hIrMacd    != INVALID_HANDLE) { IndicatorRelease(hIrMacd);    hIrMacd    = INVALID_HANDLE; }
   if(hIrSar     != INVALID_HANDLE) { IndicatorRelease(hIrSar);     hIrSar     = INVALID_HANDLE; }
   if(hIrEma20H4 != INVALID_HANDLE) { IndicatorRelease(hIrEma20H4); hIrEma20H4 = INVALID_HANDLE; }
   if(hIrEma50H4 != INVALID_HANDLE) { IndicatorRelease(hIrEma50H4); hIrEma50H4 = INVALID_HANDLE; }
   if(hIrEma20D1 != INVALID_HANDLE) { IndicatorRelease(hIrEma20D1); hIrEma20D1 = INVALID_HANDLE; }
   if(hIrEma50D1 != INVALID_HANDLE) { IndicatorRelease(hIrEma50D1); hIrEma50D1 = INVALID_HANDLE; }
   if(hIrAtr1H   != INVALID_HANDLE) { IndicatorRelease(hIrAtr1H);   hIrAtr1H   = INVALID_HANDLE; }
}

bool QN_IronInit()
{
   QN_IronResetState();
   QN_SuTrailReset();
   QN_IronDeinit();
   hIrMacd    = iMACD(_Symbol, PERIOD_M15, 12, 26, 9, PRICE_CLOSE);
   hIrSar     = iSAR(_Symbol, PERIOD_M15, 0.02, 0.2);
   hIrEma20H4 = iMA(_Symbol, PERIOD_H4, 20, 0, MODE_EMA, PRICE_CLOSE);
   hIrEma50H4 = iMA(_Symbol, PERIOD_H4, 50, 0, MODE_EMA, PRICE_CLOSE);
   hIrEma20D1 = iMA(_Symbol, PERIOD_D1, 20, 0, MODE_EMA, PRICE_CLOSE);
   hIrEma50D1 = iMA(_Symbol, PERIOD_D1, 50, 0, MODE_EMA, PRICE_CLOSE);
   hIrAtr1H   = iATR(_Symbol, PERIOD_H1, 14);
   bool ok = (hIrMacd != INVALID_HANDLE && hIrSar != INVALID_HANDLE &&
              hIrEma20H4 != INVALID_HANDLE && hIrEma50H4 != INVALID_HANDLE &&
              hIrEma20D1 != INVALID_HANDLE && hIrEma50D1 != INVALID_HANDLE &&
              hIrAtr1H != INVALID_HANDLE);
   if(!ok) QN_IronDeinit();
   return ok;
}

//--- Dual-TF trend filter: H4 EMA20/50 AND D1 EMA20/50 must agree (strictly closed shift 1)
int QN_IronDualTrendDir()
{
   if(hIrEma20H4 == INVALID_HANDLE || hIrEma50H4 == INVALID_HANDLE ||
      hIrEma20D1 == INVALID_HANDLE || hIrEma50D1 == INVALID_HANDLE) return 0;
   double f4[1], s4[1], fd[1], sd[1];
   if(CopyBuffer(hIrEma20H4, 0, 1, 1, f4) != 1) return 0;
   if(CopyBuffer(hIrEma50H4, 0, 1, 1, s4) != 1) return 0;
   if(CopyBuffer(hIrEma20D1, 0, 1, 1, fd) != 1) return 0;
   if(CopyBuffer(hIrEma50D1, 0, 1, 1, sd) != 1) return 0;
   int d4 = (f4[0] > s4[0]) ? 1 : ((f4[0] < s4[0]) ? -1 : 0);
   int dd = (fd[0] > sd[0]) ? 1 : ((fd[0] < sd[0]) ? -1 : 0);
   return (d4 != 0 && d4 == dd) ? d4 : 0;
}

bool QN_IronSchedule(datetime now)
{
   MqlDateTime gc;
   TimeToStruct(QN_SuToUtc(now), gc);
   return (gc.hour == IRON_UTC_HOUR && gc.min == IRON_UTC_MIN);
}

string QN_IronNextStr(datetime now)
{
   datetime utcNow = QN_SuToUtc(now);
   int offSec = QN_SuServerOffsetSec(now);
   datetime utcDay = (datetime)((long)utcNow / 86400 * 86400);
   datetime tgtUtc = utcDay + IRON_UTC_HOUR * 3600 + IRON_UTC_MIN * 60;
   if(tgtUtc <= utcNow) tgtUtc += 86400;
   datetime tgtSrv = (datetime)((long)tgtUtc + (long)offSec);
   datetime srvDay = (datetime)((long)now / 86400 * 86400);
   MqlDateTime b;
   TimeToStruct(tgtSrv, b);
   string s = StringFormat("%02d:%02d", b.hour, b.min);
   if(tgtSrv >= srvDay + 86400) s = "+1d " + s;
   return s;
}

//--- direction: M15 MACD(12,26,9) + SAR(0.02,0.2) 3-pass rule
int QN_IronDirection()
{
   if(hIrMacd == INVALID_HANDLE || hIrSar == INVALID_HANDLE) return 0;
   double mb[1], sb[1], sr[1];
   if(CopyBuffer(hIrMacd, 0, 1, 1, mb) != 1) return 0;
   if(CopyBuffer(hIrMacd, 1, 1, 1, sb) != 1) return 0;
   if(CopyBuffer(hIrSar,  0, 1, 1, sr) != 1) return 0;
   double cl = iClose(_Symbol, PERIOD_M15, 1);
   if(cl <= 0.0) return 0;
   bool buy  = (sb[0] < mb[0] && mb[0] < 0.0);
   bool sell = (mb[0] < sb[0] && mb[0] > 0.0);
   if(buy && sr[0] < cl) return 1;
   if(sell && cl < sr[0]) return -1;
   if(buy) return 1;
   if(sell) return -1;
   if(sr[0] < cl) return 1;
   if(cl < sr[0]) return -1;
   return 0;
}

//--- gap guard: skip when one of the last 10 M30 bars has a gap > 2.5 h
bool QN_IronGapAllowed()
{
   for(int i = 1; i <= 10; i++)
   {
      datetime newer = iTime(_Symbol, PERIOD_M30, i);
      datetime older = iTime(_Symbol, PERIOD_M30, i + 1);
      if(newer <= 0 || older <= 0) continue;
      MqlDateTime a, b;
      TimeToStruct(newer, a);
      TimeToStruct(older, b);
      if((a.day_of_week == 1 && a.hour <= 6) || (a.day_of_week == 5 && b.hour >= 18)) continue;
      if((long)(newer - older) > (long)IRON_GAP_SEC) return false;
   }
   return true;
}

bool QN_IronEntryAllowed(datetime now)
{
   if(!g_blAllowEntries) return false;
   if(BL_NewsBlocked(now)) return false;
   if(!BL_TradeSessionOpen(now) || BL_InMarketClosedCooldown(now)) return false;
   if(!BL_SpreadOk()) return false;
   MqlTick spTk;
   if(!SymbolInfoTick(_Symbol, spTk) || spTk.ask <= 0.0 || spTk.bid <= 0.0) return false;
   if((spTk.ask - spTk.bid) > spTk.ask * IRON_SPREAD_MAX_PCT) return false;
   if(!QN_SuTotalPosAllows()) return false;
   if(QN_SuPosCount(QN_IronMagic()) >= IRON_MAX_POS) return false;
   if(!QN_RiskCapAllows(1.0)) return false;
   if(!QN_IronGapAllowed()) return false;
   return true;
}

bool QN_IronOpen(int side, double atr1h, datetime now, datetime bar0)
{
   if(atr1h <= 0.0 || side == 0) return false;
   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk)) return false;
   double base = iOpen(_Symbol, PERIOD_M30, 0);
   if(base <= 0.0) return false;
   double slDist = IRON_SL_ATR * atr1h;
   double sl = base - (double)side * slDist;
   double tp = base + (double)side * (slDist * IRON_TP_R);
   double entryPx = (side > 0) ? tk.ask : tk.bid;
   if(entryPx <= 0.0) return false;
   if(!g_blAllowOverlap && BL_CountSameSideNearPrice(side > 0, entryPx, BL_DefaultOverlapTol(entryPx)) >= 1)
   {
      g_blLastRetcode = TRADE_RETCODE_REJECT;
      return false;
   }
   double lots = QN_SuScaledLots(side, entryPx, sl, 1.0);
   if(lots <= 0.0) return false;
   if(g_blFixedMode && !BL_MoneyOk(side > 0, lots, entryPx)) return false;
   ulong pos = 0;
   if(!BL_SendMarket(side > 0, lots, sl, tp, QN_IronMagic(), "QN|IRON", pos)) return false;
   g_irSigBar = bar0;
   g_irSigDir = side; g_irSigSlm = 1; g_irSigTpm = 4; g_irSigVotes = 0;   // display RR 4.00
   g_irSigSl = BL_NormPrice(sl);
   g_irSigTp = BL_NormPrice(tp);
   g_irSigFallback = false;
   return true;
}

void QN_IronTick(datetime now)
{
   // M5-bar-close BE +1.5R, trail 1.2R & lock >=+1.0R from +2.5R (keep broker TP 4.0R)
   QN_SuTrailTick(QN_IronMagic(), true, 0.0, IRON_TRAIL_START_R,
                  true, IRON_BE_R, INVALID_HANDLE, INVALID_HANDLE, "",
                  IRON_LOCK_R, false, 0.0, 0.0, 0.0, 0.0, IRON_TRAIL_DIST_R);

   datetime bar0 = QN_BarTimeCached(PERIOD_M30, now);
   if(bar0 <= 0) return;
   if(bar0 == g_irLastBar0) return;
   g_irLastBar0 = bar0;
   if(g_irStartTime == 0) g_irStartTime = now;
   g_irCtxReady = true;
   bool fresh = ((long)(now - bar0) <= 60);
   g_irEvalConsensus = false;
   g_irEvalSide = 0;
   g_irEvalVotes = 0;
   g_irEvalShare = 0.0;
   g_irEvalSlm = 0;
   g_irEvalTpm = 0;
   if(QN_IronSchedule(now))
   {
      int side = QN_IronDirection();
      int trDir = QN_IronDualTrendDir();
      bool pass = (side != 0 && trDir != 0 && side == trDir);
      g_irEvalConsensus = pass;
      g_irEvalSide = pass ? side : 0;
      g_irEvalSlm = 1;
      g_irEvalTpm = 4;
      if(fresh && pass && QN_IronEntryAllowed(now))
      {
         double a1h[1];
         if(hIrAtr1H != INVALID_HANDLE && CopyBuffer(hIrAtr1H, 0, 1, 1, a1h) == 1 && a1h[0] > 0.0)
            QN_IronOpen(side, a1h[0], now, bar0);
      }
   }
   g_irNextStr = QN_IronNextStr(now);
}

#endif
