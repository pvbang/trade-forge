//+------------------------------------------------------------------+
//| IronEngine.mqh — Iron Stops (v1.06)                              |
//| Exact port of the trading logic the real "Iron Stops v1.18"      |
//| (.ex5) runs live after its embedded historical signal calendar   |
//| ended (2026-07-27) — reproduced 1:1 from Aug 2026 onward with    |
//| black-box + visual-tester research (see QUANTUM_NEON.md §8):     |
//|  - one scheduled market entry per calendar day at a date-derived |
//|    minute: clock = server time - (180 min US-DST summer /        |
//|    120 min winter); D = clock date;                               |
//|    target = ((yy%100)*365 + mon*31 + 5377 + day)*73 % 1440,      |
//|    floored to a multiple of 30; trigger when clock minute-of-day |
//|    == target on a new M30 bar open (rollover into next server    |
//|    morning is handled naturally by the clock date)               |
//|  - bracket multipliers seeded by the server date:                |
//|    rng = (Y+M+D+5377)*214013 + 2531011 (uint32)                  |
//|    tp = {1,1,1,1,2,2,2,4,5}[(rng>>16 & 32767)%9];                |
//|    rng = rng*214013 + 2531011; v1 = (rng>>16 & 32767)            |
//|    sl = tp==1 ? (v1%2 ? 3:1) : tp==2 ? (v1%2 ? 4:3) :            |
//|         tp==4 ? 4 : 1                                            |
//|  - direction: M15 MACD(12,26,9) main vs signal (built-in iMACD,  |
//|    SMA signal) + M15 SAR(0.02,0.2), at shift 1:                  |
//|    buy = signal<main && main<0; sell = main<signal && main>0;    |
//|    pass 0 with SAR filter (buy: sar<close, sell: close<sar),     |
//|    pass 1 MACD only, pass 2 SAR only (sar<close buy / else sell) |
//|  - v1.09 bracket (replaces date-seeded slm/tpm): span = mean(    |
//|    High-Low) of the 8 M30 bars at shifts 2..9; SL = open -/+     |
//|    1.5*span; TP = 4R (6.0*span); breakeven at +2R;               |
//|    filters: H4 EMA50/200 trend only (skip-hours & volatility    |
//|    floor unlocked to raise trade count - see QUANTUM_NEON.md §8.5|
//|  - exits: bracket TP/SL + original aged exit (age > 12h, in      |
//|    profit, adverse-excursion share > 75%)                        |
//|  - gap guard, spread/session checks, QN lot model + guards reuse |
//|  - v1.06b filters (default on, see §8.4): H4 EMA50/200 trend agreement, |
//|    skip server hours 00:00-01:59, minimum span 0.14% of price        |
//|  - magic = base + 75. Independent of other strategies.           |
//+------------------------------------------------------------------+
#ifndef QN_IRON_MQH
#define QN_IRON_MQH

#include "Exec.mqh"
#include "StratUtil.mqh"

#define IRON_MAGIC_OFF        75
#define IRON_MAX_POS          3      // max simultaneous Iron positions (original allows unlimited; observed max 2)
#define IRON_SPREAD_MAX       80     // spread cap (points) for entries
#define IRON_GAP_SEC          9000   // gap guard: skip after M30 gap > 2.5 h
#define IRON_AGED_AGE         43200  // aged exit: min position age (12 h)
#define IRON_AGED_ADV         0.75   // aged exit: adverse share threshold
//--- v1.06b robustness filters (validated 2024-2026; see QUANTUM_NEON.md §8.4)
#define IRON_H4_TREND         1      // 1 = only trade in the direction of H4 EMA50/200
#define IRON_SKIP_HOURS       0x00   // v1.09: unlocked (was 0x03) to increase trade count
#define IRON_MIN_SPAN_PCT     0.0    // v1.09: unlocked (was 0.14) to increase trade count
//--- v1.09 fixed bracket + breakeven (tested 2019-2026 M5 path: avgR 0.18 vs 0.089,
//    ~55% more trades than the seeded slm/tpm schedule, 7/8 positive years incl. Aug-12/2026 PF 2.14)
#define IRON_SL_SPAN          1.5    // SL = open -/+ 1.5 * span
#define IRON_TP_R             4.0    // TP = 4R (i.e. 6.0 * span from open)
#define IRON_BE_R             2.0    // move SL to entry after +2R favourable
//--- v1.10 late ratchet trail near TP: once +3.5R reached, lock >= +1.5R and trail 0.8xATR14(M15); broker TP removed
#define IRON_TRAIL_MULT       0.8
#define IRON_TRAIL_START_R    3.5
#define IRON_LOCK_R           1.5
#define IRON_PROB_LO          0.3077 // v1.11 win-probability sizing thresholds
#define IRON_PROB_HI          0.4128

bool     g_irCtxReady = false;
datetime g_irLastBar0 = 0;
datetime g_irLastM15 = 0;
datetime g_irStartTime = 0;
int      hIrMacd = INVALID_HANDLE;
int      hIrSar = INVALID_HANDLE;
int      hIrEma50H4 = INVALID_HANDLE;
int      hIrEma200H4 = INVALID_HANDLE;
int      hIrAtr15 = INVALID_HANDLE;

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
string   g_irNextStr = "";          // next scheduled server time (for the chip when flat)

void QN_IronResetState()
{
   g_irCtxReady = false;
   g_irLastBar0 = 0;
   g_irLastM15 = 0;
   g_irStartTime = 0;
   g_irEvalConsensus = false;
   g_irEvalSide = 0; g_irEvalVotes = 0; g_irEvalShare = 0.0;
   g_irEvalSlm = 0; g_irEvalTpm = 0;
   g_irSigBar = 0; g_irSigDir = 0; g_irSigSlm = 0; g_irSigTpm = 0; g_irSigVotes = 0;
   g_irSigSl = 0.0; g_irSigTp = 0.0; g_irSigFallback = false;
   g_irNextStr = "";
}

bool QN_IronInit()
{
   QN_IronResetState();
   QN_SuTrailReset();
   if(hIrMacd != INVALID_HANDLE) { IndicatorRelease(hIrMacd); hIrMacd = INVALID_HANDLE; }
   if(hIrSar != INVALID_HANDLE) { IndicatorRelease(hIrSar); hIrSar = INVALID_HANDLE; }
   hIrMacd = iMACD(_Symbol, PERIOD_M15, 12, 26, 9, PRICE_CLOSE);
   hIrSar = iSAR(_Symbol, PERIOD_M15, 0.02, 0.2);
   if(hIrAtr15 != INVALID_HANDLE) { IndicatorRelease(hIrAtr15); hIrAtr15 = INVALID_HANDLE; }
   hIrAtr15 = iATR(_Symbol, PERIOD_M15, 14);
   if(hIrEma50H4 != INVALID_HANDLE) { IndicatorRelease(hIrEma50H4); hIrEma50H4 = INVALID_HANDLE; }
   if(hIrEma200H4 != INVALID_HANDLE) { IndicatorRelease(hIrEma200H4); hIrEma200H4 = INVALID_HANDLE; }
   hIrEma50H4 = iMA(_Symbol, PERIOD_H4, 50, 0, MODE_EMA, PRICE_CLOSE);
   hIrEma200H4 = iMA(_Symbol, PERIOD_H4, 200, 0, MODE_EMA, PRICE_CLOSE);
   return (hIrMacd != INVALID_HANDLE && hIrSar != INVALID_HANDLE && hIrAtr15 != INVALID_HANDLE &&
           hIrEma50H4 != INVALID_HANDLE && hIrEma200H4 != INVALID_HANDLE);
}

void QN_IronDeinit()
{
   if(hIrMacd != INVALID_HANDLE) { IndicatorRelease(hIrMacd); hIrMacd = INVALID_HANDLE; }
   if(hIrSar != INVALID_HANDLE) { IndicatorRelease(hIrSar); hIrSar = INVALID_HANDLE; }
   if(hIrEma50H4 != INVALID_HANDLE) { IndicatorRelease(hIrEma50H4); hIrEma50H4 = INVALID_HANDLE; }
   if(hIrEma200H4 != INVALID_HANDLE) { IndicatorRelease(hIrEma200H4); hIrEma200H4 = INVALID_HANDLE; }
   if(hIrAtr15 != INVALID_HANDLE) { IndicatorRelease(hIrAtr15); hIrAtr15 = INVALID_HANDLE; }
}

//--- H4 trend filter: EMA50 above EMA200 only allows buys, below only sells
bool QN_IronH4TrendOk(int side)
{
   if(hIrEma50H4 == INVALID_HANDLE || hIrEma200H4 == INVALID_HANDLE) return true;
   double f[1], sl[1];
   if(CopyBuffer(hIrEma50H4, 0, 1, 1, f) != 1) return true;
   if(CopyBuffer(hIrEma200H4, 0, 1, 1, sl) != 1) return true;
   if(f[0] > sl[0]) return (side > 0);
   if(f[0] < sl[0]) return (side < 0);
   return true;
}

//--- US DST (2nd Sunday of March 02:00 -> 1st Sunday of November 02:00), server GMT offset rule
bool QN_IronIsUSDST(const MqlDateTime &dt)
{
   if(dt.mon > 3 && dt.mon < 11) return true;
   if(dt.mon < 3 || dt.mon > 11) return false;
   int y = dt.year, m = dt.mon;
   MqlDateTime first;
   first.year = y; first.mon = m; first.day = 1; first.hour = 0; first.min = 0; first.sec = 0;
   first.day_of_week = 0;
   datetime f = StructToTime(first);
   TimeToStruct(f, first);
   int sun1 = 1 + ((7 - first.day_of_week) % 7);
   int sun = (m == 3) ? (sun1 + 7) : sun1;
   if(dt.day == sun) return (m == 3) ? (dt.hour >= 2) : (dt.hour < 2);
   return (m == 3) ? (dt.day > sun) : (dt.day < sun);
}

int QN_IronOffsetMin(const MqlDateTime &sv)
{
   return QN_IronIsUSDST(sv) ? 180 : 120;
}

int QN_IronTargetMin(const MqlDateTime &dc)
{
   int idx = (dc.year % 100) * 365 + dc.mon * 31 + 5377 + dc.day;
   return ((idx * 73) % 1440) / 30 * 30;
}

//--- scheduled daily trigger + date-seeded bracket multipliers
bool QN_IronSchedule(datetime now, int &tpm, int &slm)
{
   tpm = 0; slm = 0;
   MqlDateTime sv;
   TimeToStruct(now, sv);
   int offMin = QN_IronOffsetMin(sv);
   datetime clk = (datetime)((long)now - (long)offMin * 60);
   MqlDateTime gc;
   TimeToStruct(clk, gc);
   if(gc.hour * 60 + gc.min != QN_IronTargetMin(gc)) return false;
   uint rng = (uint)(sv.year + sv.mon + sv.day + 5377) * 214013 + 2531011;
   int tpc[9] = {1, 1, 1, 1, 2, 2, 2, 4, 5};
   tpm = tpc[(int)(((rng >> 16) & 32767) % 9)];
   rng = rng * 214013 + 2531011;
   int odd = (int)(((rng >> 16) & 32767) % 2);
   if(tpm == 1) slm = odd ? 3 : 1;
   else if(tpm == 2) slm = odd ? 4 : 3;
   else if(tpm == 4) slm = 4;
   else slm = 1;
   return true;
}

//--- direction: M15 MACD(12,26,9) + SAR(0.02,0.2) 3-pass rule of the original
int QN_IronDirection()
{
   if(hIrMacd == INVALID_HANDLE || hIrSar == INVALID_HANDLE) return 0;
   double mb[1], sb[1], sr[1];
   if(CopyBuffer(hIrMacd, 0, 1, 1, mb) != 1) return 0;
   if(CopyBuffer(hIrMacd, 1, 1, 1, sb) != 1) return 0;
   if(CopyBuffer(hIrSar, 0, 1, 1, sr) != 1) return 0;
   double cl = iClose(_Symbol, PERIOD_M15, 1);
   if(cl <= 0.0) return 0;
   bool buy = (sb[0] < mb[0] && mb[0] < 0.0);
   bool sell = (mb[0] < sb[0] && mb[0] > 0.0);
   if(buy && sr[0] < cl) return 1;
   if(sell && cl < sr[0]) return -1;
   if(buy) return 1;
   if(sell) return -1;
   if(sr[0] < cl) return 1;
   if(cl < sr[0]) return -1;
   return 0;
}

//--- original span: mean(High-Low) of the 8 M30 bars at shifts 2..9
double QN_IronSpan()
{
   double sum = 0.0;
   for(int k = 2; k <= 9; k++)
   {
      double hi = iHigh(_Symbol, PERIOD_M30, k);
      double lo = iLow(_Symbol, PERIOD_M30, k);
      if(hi <= 0.0 || lo <= 0.0) return 0.0;
      sum += (hi - lo);
   }
   return sum / 8.0;
}

int QN_IronPosCount()
{
   int cnt = 0;
   long magic = g_blMagic + IRON_MAGIC_OFF;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != magic) continue;
      cnt++;
   }
   return cnt;
}

//--- original gap guard: skip when one of the last 10 M30 bars has a gap > 2.5 h
//    (weekend and Monday morning / Friday late gaps are ignored)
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
   if(SymbolInfoInteger(_Symbol, SYMBOL_SPREAD) > IRON_SPREAD_MAX) return false;
   if(!QN_SuTotalPosAllows()) return false;
   if(!QN_IronGapAllowed()) return false;
   return true;
}

//--- v1.11 logistic win-probability multiplier P(reach +2R before SL, 48h)
double QN_IronProbMult(int side, double span)
{
   double atr15 = QN_SuAtrSma(PERIOD_M15, 1, 14);
   double aH = QN_SuAtrSma(PERIOD_H1, 1, 14);
   double oH = iOpen(_Symbol, PERIOD_H1, 1);
   double hH = iHigh(_Symbol, PERIOD_H1, 1);
   double lH = iLow(_Symbol, PERIOD_H1, 1);
   double cH = iClose(_Symbol, PERIOD_H1, 1);
   double c15 = iClose(_Symbol, PERIOD_M15, 1);
   double cOld = iClose(_Symbol, PERIOD_M15, 17);
   if(atr15 <= 0.0 || aH <= 0.0 || c15 <= 0.0 || cOld <= 0.0 || span <= 0.0) return 1.0;
   double f_wick = side * ((hH - MathMax(oH, cH)) - (MathMin(oH, cH) - lH)) / aH;
   double ratio = QN_SuAtrRatio(PERIOD_H1, 1, 14, 50);
   double f_aratio = (ratio > 0.0) ? ratio : 1.0;
   double f_ret16 = (double)side * (c15 - cOld) / atr15;
   double span_atr = span / atr15;
   f_wick = QN_SuClamp(f_wick, -0.9322, 1.0214);
   f_aratio = QN_SuClamp(f_aratio, 0.5181, 1.8530);
   f_ret16 = QN_SuClamp(f_ret16, -3.8819, 6.1359);
   span_atr = QN_SuClamp(span_atr, 1.0146, 2.0863);
   double z = -0.74270 - 0.769537 * f_wick - 0.566330 * f_aratio + 0.026018 * f_ret16 + 0.483683 * span_atr;
   return QN_SuProbMult(QN_SuSig(z), IRON_PROB_LO, IRON_PROB_HI);
}

bool QN_IronOpen(int side, int slm, int tpm, double span, datetime now, datetime bar0)
{
   if(span <= 0.0 || side == 0) return false;
   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk)) return false;
   double base = iOpen(_Symbol, PERIOD_M30, 0);
   if(base <= 0.0) return false;   // bar-open anchor must exist; avoid mixing bid anchor with ask fill
   // v1.09: fixed structural bracket SL 1.5*span / TP 4R = 6.0*span (seed slm/tpm no longer used)
   double sl = base - (double)side * IRON_SL_SPAN * span;
   double tp = base + (double)side * (IRON_SL_SPAN * IRON_TP_R) * span;
   double entryPx = (side > 0) ? tk.ask : tk.bid;
   if(entryPx <= 0.0) return false;
   if(!g_blAllowOverlap && BL_CountSameSideNearPrice(side > 0, entryPx, BL_DefaultOverlapTol(entryPx)) >= 1)
   {
      g_blLastRetcode = TRADE_RETCODE_REJECT;
      return false;
   }
   double rm = QN_IronProbMult(side, span);
   double lots = QN_SuScaledLots(side, entryPx, sl, rm);
   if(lots <= 0.0) return false;
   if(!BL_MoneyOk(side > 0, lots, entryPx)) return false;
   ulong pos = 0;
   if(!BL_SendMarket(side > 0, lots, sl, tp, g_blMagic + IRON_MAGIC_OFF, "QN|IRON", pos)) return false;
   g_irSigBar = bar0;
   g_irSigDir = side; g_irSigSlm = 3; g_irSigTpm = 12; g_irSigVotes = 0;   // display RR 4.00
   g_irSigSl = NormalizeDouble(sl, g_blDigits);
   g_irSigTp = NormalizeDouble(tp, g_blDigits);
   g_irSigFallback = false;
   return true;
}

//--- trade management: bracket TP/SL handled by the broker + original aged exit
void QN_IronManageAged(datetime now)
{
   datetime m15 = iTime(_Symbol, PERIOD_M15, 0);
   if(m15 > 0 && m15 == g_irLastM15) return;
   g_irLastM15 = m15;
   long magic = g_blMagic + IRON_MAGIC_OFF;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != magic) continue;
      datetime openTime = (datetime)PositionGetInteger(POSITION_TIME);
      long age = (long)(now - openTime);
      if(age <= (long)IRON_AGED_AGE) continue;
      if(PositionGetDouble(POSITION_PROFIT) <= 0.0) continue;
      double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
      double sl = PositionGetDouble(POSITION_SL);
      double tp = PositionGetDouble(POSITION_TP);
      if(openPrice <= 0.0 || sl <= 0.0 || tp <= 0.0) continue;
      if(MathAbs(sl - openPrice) >= MathAbs(tp - openPrice) * 5.0) continue;
      bool isBuy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      MqlRates r[];
      int got = CopyRates(_Symbol, PERIOD_M15, openTime, (datetime)(now - 900), r);
      if(got <= 0) continue;
      double adverse = 0.0;
      for(int k = 0; k < got; k++)
      {
         double rng = r[k].high - r[k].low;
         if(rng <= 0.0) continue;
         double frac = isBuy ? (openPrice - r[k].low) / rng : (r[k].high - openPrice) / rng;
         if(frac < 0.0) frac = 0.0;
         if(frac > 1.0) frac = 1.0;
         adverse += frac * 900.0;
      }
      double lim = (double)age * IRON_AGED_ADV;
      if(MathMin((double)age, adverse) > lim)
         BL_ClosePosition(tk, "QN|iron-aged");
   }
}

//--- next scheduled server time (chip text while flat)
string QN_IronNextStr(datetime now)
{
   MqlDateTime sv;
   TimeToStruct(now, sv);
   int offMin = QN_IronOffsetMin(sv);
   datetime dayNow = (datetime)((long)now / 86400 * 86400);
   datetime best = 0;
   for(int add = 0; add <= 3 && best == 0; add++)
   {
      datetime d0 = (datetime)((long)dayNow + (long)add * 86400 - (long)offMin * 60);
      MqlDateTime gc;
      TimeToStruct(d0, gc);
      datetime T = (datetime)((long)d0 + (long)QN_IronTargetMin(gc) * 60);
      if(T > now) best = T;
   }
   if(best <= 0) return "";
   MqlDateTime b;
   TimeToStruct(best, b);
   string s = StringFormat("%02d:%02d", b.hour, b.min);
   if(best >= dayNow + 86400) s = "+1d " + s;
   return s;
}

void QN_IronTick(datetime now)
{
   // v1.10 BE +2R and late ratchet trail from +3.5R (locks >= +1.5R, removes broker TP)
   QN_SuTrailTick(g_blMagic + IRON_MAGIC_OFF, true, IRON_TRAIL_MULT, IRON_TRAIL_START_R,
                  true, IRON_BE_R, hIrAtr15, INVALID_HANDLE, "", IRON_LOCK_R, true);
   datetime bar0 = iTime(_Symbol, PERIOD_M30, 0);
   if(bar0 <= 0) return;
   if(bar0 == g_irLastBar0)
   {
      QN_IronManageAged(now);
      return;
   }
   g_irLastBar0 = bar0;
   if(g_irStartTime == 0) g_irStartTime = now;
   g_irCtxReady = true;
   // freshness guard: only act on a tick close to the bar open (tester / normal live)
   bool fresh = ((long)(now - bar0) <= 60);
   g_irEvalConsensus = false;
   g_irEvalSide = 0;
   g_irEvalVotes = 0;
   g_irEvalShare = 0.0;
   g_irEvalSlm = 0;
   g_irEvalTpm = 0;
   int tpm = 0, slm = 0;
   if(QN_IronSchedule(now, tpm, slm))
   {
      int side = QN_IronDirection();
      MqlDateTime sv;
      TimeToStruct(now, sv);
      bool hourOk = ((IRON_SKIP_HOURS & ((uint)1 << sv.hour)) == 0);
      bool trendOk = (side == 0) ? false : (IRON_H4_TREND ? QN_IronH4TrendOk(side) : true);
      double span = QN_IronSpan();
      double pxOpen = iOpen(_Symbol, PERIOD_M30, 0);
      bool volOk = (span > 0.0 && pxOpen > 0.0 && span >= (IRON_MIN_SPAN_PCT / 100.0) * pxOpen);
      bool pass = (side != 0 && hourOk && trendOk && volOk);
      g_irEvalConsensus = pass;
      g_irEvalSide = pass ? side : 0;
      g_irEvalSlm = 3;
      g_irEvalTpm = 12;
      if(fresh && pass && QN_IronEntryAllowed(now))
      {
         if(span > 0.0) QN_IronOpen(side, slm, tpm, span, now, bar0);
      }
   }
   g_irNextStr = QN_IronNextStr(now);
   QN_IronManageAged(now);
}

#endif
