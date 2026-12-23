//+------------------------------------------------------------------+
//| Forge.mq5 — Multi-engine XAUUSD EA (modular, live/FTMO ready)    |
//| Engines: F1 TrendPullback, F2 LiquiditySweep, F3 London ORB      |
//+------------------------------------------------------------------+
#property copyright "TradeForge"
#property version   "1.20"
#property description "Forge XAUUSD EA: HTF trend pullback (F1plus) + optional sweep/ORB/limit engines, FTMO guard, CCanvas HUD."

#include "modules/Common.mqh"
#include "modules/RegimeFilter.mqh"
#include "modules/RiskSizer.mqh"
#include "modules/ExecutionEngine.mqh"
#include "modules/ExitManager.mqh"
#include "modules/AccountGuard.mqh"
#include "modules/Telemetry.mqh"
#include "modules/Dashboard.mqh"
#include "modules/SignalEngine_TrendPullback.mqh"
#include "modules/SignalEngine_LiquiditySweep.mqh"
#include "modules/SignalEngine_Orb.mqh"
#include "modules/SignalEngine_TrendLimit.mqh"
#include "modules/ScalpEngine.mqh"

//=== USER INPUTS — CLEAN, ENUM-DRIVEN ==========================================
// Everything else (filters, exits, engine parameters) is managed internally from
// the selected Strategy + Profile so the Inputs tab stays short and readable.
enum ENUM_FORGE_STRATEGY
{
   FORGE_STRATEGY_F1_TREND_PULLBACK = 0, // F1 Trend Pullback (default, validated best)
   FORGE_STRATEGY_F1_FREQUENT       = 1, // F1 Frequent (looser filters: more trades, lower PF)
   FORGE_STRATEGY_RESEARCH_SWEEP    = 2, // Research: liquidity sweep reversal (not for live)
   FORGE_STRATEGY_RESEARCH_ORB      = 3, // Research: London opening-range breakout (not for live)
   FORGE_STRATEGY_RESEARCH_LIMIT    = 4, // Research: trend pullback via resting limit (rejected)
   FORGE_STRATEGY_SCALP_HOGGY       = 5, // Scalp: Hoggy H1-pivot breakout (high frequency, ~4 trades/day)
   FORGE_STRATEGY_SCALP_UBS         = 6  // Scalp: UBS pivot-breakout groups (high frequency, ~1.5 trades/day)
};

enum ENUM_FORGE_PROFILE
{
   FORGE_PROFILE_CONSERVATIVE    = 0, // Live Conservative  - risk 0.25% | FTMO guard 3.5/4.0/7.5
   FORGE_PROFILE_BALANCED        = 1, // Live Balanced      - risk 0.50% | FTMO guard 3.5/4.0/7.5 (default)
   FORGE_PROFILE_FTMO_CHALLENGE  = 2, // FTMO Challenge     - risk 0.75% | guard 3.5/4.0/7.5 + target 10%
   FORGE_PROFILE_FTMO_VERIFIED   = 3, // FTMO Verification  - risk 0.50% | guard 3.5/4.0/7.5 + target 5%
   FORGE_PROFILE_AGGRESSIVE      = 4, // Live Aggressive    - risk 5.0%  | guard OFF (DD ~25-50%+)
   FORGE_PROFILE_EXTREME_50DD    = 5, // Live Extreme 50DD  - risk 8.0%  | guard OFF (DD ~40-60%+)
   FORGE_PROFILE_CUSTOM          = 6  // Custom             - uses InpCustomRiskPercent
};

input group "=== FORGE EA — STRATEGY & PROFILE ==="
input ENUM_FORGE_STRATEGY InpStrategy = FORGE_STRATEGY_F1_TREND_PULLBACK; // Strategy to run
input ENUM_FORGE_PROFILE  InpProfile  = FORGE_PROFILE_BALANCED;            // Preset: risk + account guard
input double InpCustomRiskPercent     = 0.5;     // Risk % per trade (used only when Profile = CUSTOM)

input group "=== FORGE EA — GENERAL ==="
input long   InpMagic              = 20261223;   // Magic number (unique per chart/EA)
input int    InpSlippagePoints     = 40;         // Max slippage (points) for market orders
input bool   InpShowDashboard      = true;       // Show HUD dashboard (live & visual tester)
input bool   InpNewsBlackout       = true;       // Block entries around news in Forge_news.csv (if present)
input bool   InpExportTelemetry    = true;       // Export telemetry CSV for analysis

//=== INTERNAL DEFAULTS (driven by InpStrategy / InpProfile in OnInit) ==========
string InpCommentPrefix = "Forge"; // Order comment prefix (Forge|<engine>)
ENUM_TIMEFRAMES InpSignalTF = PERIOD_M15; // Signal timeframe (keep M15)
ENUM_TIMEFRAMES InpHtfTF = PERIOD_H1; // Higher-timeframe bias (keep H1)
int InpTzMode = 2; // Server->UTC: 0=UTC+2, 1=UTC+3, 2=auto EU DST
double InpRiskPercent = 0.5; // Risk per trade (% of equity)  [Live_Balanced=0.5, Conservative=0.25, Aggressive=5, Extreme=8]
double InpMaxTotalRiskPercent = 2.0; // Max simultaneous risk (%)   [keep >= 2x InpRiskPercent]
int InpMaxSpreadPoints = 60; // Max spread (points) to allow an entry
double InpDailySoftPct = 3.5; // Daily loss soft stop (%) -> block new entries (0=off)
double InpDailyHardPct = 4.0; // Daily loss hard stop (%) -> flatten + block (0=off)
double InpMaxOverallPct = 7.5; // Max overall drawdown from start (%) -> flatten + stop EA (0=off)
double InpProfitTargetPct = 0.0; // Profit target (%): stop when reached (FTMO Challenge=10, Verification=5, 0=off)
double InpConsistencyCapPct = 0.0; // Max daily profit cap (% of initial balance, 0=off)
int InpDayResetHourServer = 0; // Server hour when the trading day / daily guard resets
int InpRolloverStartUtc = 21; // Rollover blackout start (UTC hour) - no new entries
int InpRolloverEndUtc = 23; // Rollover blackout end (UTC hour)
bool InpWeekendClose = false; // Flatten before weekend (optional)
int InpWeekendCloseUtc = 20; // Friday close hour (UTC)
string InpNewsFile = "Forge_news.csv"; // FILE_COMMON CSV, one UTC time per line: 2026.03.12 12:30
int InpNewsBeforeMin = 30; // Minutes blocked before news
int InpNewsAfterMin = 30; // Minutes blocked after news
int InpNoEntryMinutesBeforeClose = 60; // No entries N minutes before InpCloseAllUtcHour (when enabled)
bool InpUseTrend = true; // Enable F1 engine (main strategy)
int InpTrendSessStartUtc = 12; // Session start (UTC hour) for entries
int InpTrendSessEndUtc = 20; // Session end (UTC hour, exclusive)
double InpTrendSlBufAtr = 0.25; // SL buffer beyond swing low/high (x ATR)
double InpTrendRR = 0.0; // Fixed TP in R (0 = no TP, exit by ATR trail)
double InpTrendMaxExtAtr = 1.5; // Max distance close-EMA20 at reclaim (x ATR)
int InpTrendMinAtrPoints = 100; // Min ATR (points) to trade
int InpTrendUseHtfBias = 1; // 1 = require H1 trend bias (EMA50/100 + slope)
double InpTrendAtrRatioMin = 1.0; // Min ATR(14)/ATR(50) on M15 (volatility regime filter)
double InpTrendStrengthMin = 0.8; // Min |H1 close - H1 EMA50| / ATR_H1 (trend strength)
int InpAtrPeriod = 14; // Fast ATR period (signal TF)
int InpAtrSlowPeriod = 50; // Slow ATR period (regime baseline)
int InpEmaFastPeriod = 20; // Fast EMA on signal TF (pullback zone)
int InpEmaSlowPeriod = 50; // Slow EMA on signal TF
int InpHtfEmaFast = 50; // HTF EMA fast (bias)
int InpHtfEmaSlow = 100; // HTF EMA slow (bias)
int InpHtfAtrPeriod = 14; // HTF ATR period (strength)
double InpTrailStartR = 0.5; // Start ATR trailing after profit >= X R
bool InpTrailOnBarClose = true; // Update trail only on closed bars (matches backtest)
double InpTrailAtrMult = 2.5; // Trail distance = X * ATR (signal TF)
double InpTrailTightenPts = 20; // Min improvement (points) to modify SL
double InpBeTriggerR = 0.0; // Breakeven trigger in R (0 = off)
double InpBeOffsetR = 0.05; // Breakeven offset (x initial risk)
double InpPartialR = 0.0; // Partial close trigger in R (0 = off)
double InpPartialFrac = 0.5; // Partial close fraction
int InpMaxBarsInTrade = 96; // Time exit after N signal bars (96 x M15 = 24h)
int InpCloseAllUtcHour = 0; // Flatten all at UTC hour (0 = off)
bool InpUseSweep = false; // F2 Liquidity sweep (research - not validated for production)
int InpSweepSessStartUtc = 7; // F2 session start UTC
int InpSweepSessEndUtc = 20; // F2 session end UTC
double InpSweepSlBufAtr = 0.25; // F2 SL buffer (x ATR)
double InpSweepRR = 3.0; // F2 fixed TP (R)
double InpSweepMinWickRatio = 0.0; // F2 min wick ratio
int InpSweepMinAtrPoints = 100; // F2 min ATR (points)
int InpSweepLevelMode = 0; // F2 level: 0=Asian range, 1=PDH/PDL, 2=both
bool InpSweepNeedReclaim = true; // F2 require close back inside range
bool InpSweepConfirmDir = false; // F2 require reversal candle
bool InpUseOrb = false; // F3 London opening-range breakout (research)
int InpOrbStartUtc = 7; // F3 OR start UTC
int InpOrbMinutes = 30; // F3 OR duration (minutes)
int InpOrbBreakEndUtc = 12; // F3 breakout deadline UTC
double InpOrbSlBufAtr = 0.20; // F3 SL buffer (x ATR)
double InpOrbRR = 1.5; // F3 fixed TP (R)
double InpOrbMinRangeAtr = 0.3; // F3 min OR size (x ATR)
double InpOrbMaxRangeAtr = 3.0; // F3 max OR size (x ATR)
double InpOrbBreakBufferAtr = 0.10; // F3 breakout buffer (x ATR)
int InpOrbMinAtrPoints = 100; // F3 min ATR (points)
bool InpUseTrendLimit = false; // F4 Trend pullback via resting limit (research - rejected)
int InpTLimitSessStartUtc = 7; // F4 session start UTC
int InpTLimitSessEndUtc = 20; // F4 session end UTC
int InpTLimitValidBars = 48; // F4 pending lifetime (bars)
int InpTLimitSlLookback = 5; // F4 SL lookback bars
double InpTLimitSlBufAtr = 0.25; // F4 SL buffer (x ATR)
double InpTLimitAtrRatioMin = 1.0; // F4 ATR ratio filter
double InpTLimitStrengthMin = 0.5; // F4 strength filter
double InpTLimitMinRiskAtr = 0.15; // F4 min risk (x ATR)
double InpTLimitMaxRiskAtr = 5.0; // F4 max risk (x ATR)
double InpTLimitMinAtrPoints = 100; // F4 min ATR (points)
bool InpAllowMultiPosition = false; // Allow multiple simultaneous positions (keep false)

//--- globals
CRegimeFilter            g_regime;
CSignalTrendPullback     g_sigTrend;
CSignalLiquiditySweep    g_sigSweep;
CSignalOrb               g_sigOrb;
CSignalTrendLimit        g_sigTLimit;
CRiskSizer               g_risk;
CExecutionEngine         g_exec;
CExitManager             g_exit;
CAccountGuard            g_guard;
CTelemetry               g_telem;
CDashboard               g_dash;
CScalpEngine             g_scalp;

bool      g_scalpMode = false;   // true when a scalper strategy is selected
int       g_scalpFillLog = 0;
int       g_scalpKind = 0;       // 1 = Hoggy, 2 = UBS
MarketCtx g_ctx;
datetime  g_lastBar = 0;
double    g_atrNow = 0;
bool      g_persist = false;
datetime  g_lastCloseAttempt = 0;
ulong     g_pendingTicket = 0;
datetime  g_pendingBarTime = 0;
int       g_pendingDir = 0;
double    g_pendingRiskMoney = 0;
string    g_pendingTag = "";
int       g_pendingExpiredLogged = 0;
datetime  g_newsTimes[512];
int       g_newsCount = 0;
int       g_newsBlockLog = 0;

// simple registry for trade logging risk (position id -> risk money, engine tag)
#define MAX_REG 512
ulong  g_regPos[MAX_REG];
double g_regRisk[MAX_REG];
string g_regEngine[MAX_REG];
int    g_regCount = 0;

void RegisterRisk(ulong posId, double riskMoney, string engineTag)
{
   int idx = g_regCount % MAX_REG;   // ring buffer: never stops recording
   g_regPos[idx] = posId;
   g_regRisk[idx] = riskMoney;
   g_regEngine[idx] = engineTag;
   g_regCount++;
}

int FindReg(ulong posId)
{
   int n = MathMin(g_regCount, MAX_REG);
   for(int k = 0; k < n; k++)
   {
      int i = (g_regCount - 1 - k) % MAX_REG;
      if(i < 0) i += MAX_REG;
      if(g_regPos[i] == posId) return i;
   }
   return -1;
}

bool IsRollover(datetime serverNow)
{
   datetime utc = ServerToUtc(serverNow, InpTzMode);
   int h = HourOfDay(utc);
   if(InpRolloverStartUtc < InpRolloverEndUtc)
      return (h >= InpRolloverStartUtc && h < InpRolloverEndUtc);
   return (h >= InpRolloverStartUtc || h < InpRolloverEndUtc);
}

void LoadNews()
{
   g_newsCount = 0;
   if(!InpNewsBlackout) return;
   int h = FileOpen(InpNewsFile, FILE_READ | FILE_CSV | FILE_ANSI | FILE_COMMON, ',');
   if(h == INVALID_HANDLE) return;
   while(!FileIsEnding(h) && g_newsCount < 512)
   {
      string line = FileReadString(h);
      StringTrimLeft(line); StringTrimRight(line);
      if(StringLen(line) < 10) continue;
      datetime t = StringToTime(line);
      if(t > 0) { g_newsTimes[g_newsCount] = t; g_newsCount++; }
   }
   FileClose(h);
   PrintFormat("FORGE news blackout loaded events=%d before=%d after=%d", g_newsCount, InpNewsBeforeMin, InpNewsAfterMin);
}

bool IsNewsBlackout(datetime utcNow)
{
   if(!InpNewsBlackout || g_newsCount == 0) return false;
   for(int i = 0; i < g_newsCount; i++)
   {
      if(utcNow >= g_newsTimes[i] - InpNewsBeforeMin*60 && utcNow <= g_newsTimes[i] + InpNewsAfterMin*60)
         return true;
   }
   return false;
}

bool IsWeekendBlock(datetime serverNow)
{
   datetime utc = ServerToUtc(serverNow, InpTzMode);
   int wd = DayOfWeek(utc);
   int h = HourOfDay(utc);
   if(wd == 0 || wd == 6) return true;
   if(InpWeekendClose && wd == 5 && h >= InpWeekendCloseUtc) return true;
   return false;
}

double CurrentOpenRiskMoney()
{
   double total = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      int idx = FindReg(tk);
      if(idx >= 0) total += g_regRisk[idx];
   }
   return total;
}

void ApplyStrategyAndProfile()
{
   //--- strategy selection (engine switches + strategy-specific parameters)
   InpUseTrend = false; InpUseSweep = false; InpUseOrb = false; InpUseTrendLimit = false;
   g_scalpMode = false; g_scalpKind = 0;
   if(InpStrategy == FORGE_STRATEGY_SCALP_HOGGY)
   {
      g_scalpMode = true; g_scalpKind = 1;
      InpMaxSpreadPoints = 300;
   }
   else if(InpStrategy == FORGE_STRATEGY_SCALP_UBS)
   {
      g_scalpMode = true; g_scalpKind = 2;
      InpMaxSpreadPoints = 300;
   }
   else if(InpStrategy == FORGE_STRATEGY_F1_TREND_PULLBACK)
   {
      InpUseTrend = true;
   }
   else if(InpStrategy == FORGE_STRATEGY_F1_FREQUENT)
   {
      InpUseTrend = true; InpTrendStrengthMin = 0.6; InpTrendAtrRatioMin = 0.8;
   }
   else if(InpStrategy == FORGE_STRATEGY_RESEARCH_SWEEP)
   {
      InpUseSweep = true; InpSweepLevelMode = 0;
   }
   else if(InpStrategy == FORGE_STRATEGY_RESEARCH_ORB)
   {
      InpUseOrb = true;
   }
   else if(InpStrategy == FORGE_STRATEGY_RESEARCH_LIMIT)
   {
      InpUseTrendLimit = true;
   }
   //--- profile selection (risk % + account guard)
   double risk = 0.5, maxTot = 2.0, soft = 3.5, hard = 4.0, overall = 7.5, target = 0.0;
   switch(InpProfile)
   {
      case FORGE_PROFILE_CONSERVATIVE:   risk = 0.25; maxTot = 1.0; break;
      case FORGE_PROFILE_BALANCED:       risk = 0.50; maxTot = 2.0; break;
      case FORGE_PROFILE_FTMO_CHALLENGE: risk = 0.75; maxTot = 3.0; target = 10.0; break;
      case FORGE_PROFILE_FTMO_VERIFIED:  risk = 0.50; maxTot = 2.0; target = 5.0; break;
      case FORGE_PROFILE_AGGRESSIVE:     risk = 5.0;  maxTot = 10.0; soft = 0; hard = 0; overall = 0; break;
      case FORGE_PROFILE_EXTREME_50DD:   risk = 8.0;  maxTot = 16.0; soft = 0; hard = 0; overall = 0; break;
      case FORGE_PROFILE_CUSTOM:
         risk = MathMax(0.05, InpCustomRiskPercent); maxTot = risk * 2.0;
         if(risk > 2.0) { soft = 0; hard = 0; overall = 0; }
         break;
   }
   InpRiskPercent = risk; InpMaxTotalRiskPercent = maxTot;
   InpDailySoftPct = soft; InpDailyHardPct = hard; InpMaxOverallPct = overall; InpProfitTargetPct = target;
   PrintFormat("FORGE CONFIG strategy=%s profile=%s risk=%.2f%% maxTotal=%.2f%% guard=%.2f/%.2f/%.2f target=%.1f",
               EnumToString(InpStrategy), EnumToString(InpProfile), InpRiskPercent, InpMaxTotalRiskPercent,
               InpDailySoftPct, InpDailyHardPct, InpMaxOverallPct, InpProfitTargetPct);
}

int OnInit()
{
   ApplyStrategyAndProfile();
   PrintFormat("FORGE_INIT symbol=%s digits=%d point=%.5f tick_size=%.5f tick_value=%.5f contract=%.2f vol_min=%.2f vol_max=%.2f vol_step=%.3f stops=%d freeze=%d spread=%d filling_mode=%d",
      _Symbol, _Digits, _Point,
      SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE),
      SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE),
      SymbolInfoDouble(_Symbol, SYMBOL_TRADE_CONTRACT_SIZE),
      SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN),
      SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX),
      SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP),
      (int)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL),
      (int)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL),
      (int)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD),
      (int)SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE));

   if(StringFind(_Symbol, "XAU") < 0)
      PrintFormat("FORGE_WARN symbol %s is not gold-like (XAU*)", _Symbol);

   if(!g_regime.Init(InpSignalTF, InpHtfTF, InpAtrPeriod, InpAtrSlowPeriod, InpEmaFastPeriod, InpEmaSlowPeriod,
                     InpHtfEmaFast, InpHtfEmaSlow, InpHtfAtrPeriod, InpTzMode))
   {
      Print("FORGE_INIT_FAIL indicator handles");
      return INIT_FAILED;
   }
   g_sigTrend.Init(InpTrendSessStartUtc, InpTrendSessEndUtc, InpTrendSlBufAtr, InpTrendRR,
                   InpTrendMaxExtAtr, InpTrendMinAtrPoints, InpTrendUseHtfBias, InpTrendAtrRatioMin, InpTrendStrengthMin);
   g_sigSweep.Init(InpSweepSessStartUtc, InpSweepSessEndUtc, InpSweepSlBufAtr, InpSweepRR,
                   InpSweepMinWickRatio, InpSweepMinAtrPoints, InpSweepLevelMode, InpSweepNeedReclaim, InpSweepConfirmDir);
   g_sigOrb.Init(InpOrbStartUtc, InpOrbMinutes, InpOrbBreakEndUtc, InpOrbSlBufAtr, InpOrbRR,
                 InpOrbMinRangeAtr, InpOrbMaxRangeAtr, InpOrbBreakBufferAtr, InpOrbMinAtrPoints);
   g_sigTLimit.Init(InpTLimitSessStartUtc, InpTLimitSessEndUtc, InpTLimitSlLookback, InpTLimitSlBufAtr,
                    InpTLimitAtrRatioMin, InpTLimitStrengthMin, InpTLimitMinRiskAtr, InpTLimitMaxRiskAtr,
                    InpTLimitMinAtrPoints);
   g_exec.Init(InpMagic, InpSlippagePoints, InpCommentPrefix);
   if(g_scalpMode)
      g_scalp.Init(InpMagic, InpSlippagePoints, InpCommentPrefix, GetPointer(g_exec), GetPointer(g_risk),
                   g_scalpKind == 1, g_scalpKind == 2);
   g_exit.Init(InpSignalTF, InpBeTriggerR, InpBeOffsetR, InpTrailStartR, InpTrailAtrMult,
               InpTrailTightenPts, InpPartialR, InpPartialFrac, InpMaxBarsInTrade);
   g_guard.Init(InpMagic, InpDailySoftPct, InpDailyHardPct, InpMaxOverallPct, InpProfitTargetPct,
                InpConsistencyCapPct, InpDayResetHourServer);
   g_persist = !MQLInfoInteger(MQL_TESTER);
   g_guard.Restore(TimeCurrent(), AccountInfoDouble(ACCOUNT_EQUITY), AccountInfoDouble(ACCOUNT_BALANCE), g_persist);
   g_telem.Init(InpExportTelemetry, true, "Forge");
   g_dash.Init(InpShowDashboard);
   if(InpShowDashboard && CDashboard::AllowedNow()) EventSetTimer(1);
   g_regCount = 0;
   g_lastBar = 0;
   g_atrNow = 0;
   g_pendingTicket = 0; g_pendingBarTime = 0; g_pendingRiskMoney = 0; g_pendingTag = "";
   LoadNews();
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   g_telem.FlushDay();
   g_telem.Close();
   EventKillTimer();
   g_regime.Deinit();
   g_dash.Clear();
   PrintFormat("FORGE_DEINIT reason=%d tradesClosed=%d worstDailyDD=%.2f%% maxEqDD=%.2f%%",
               reason, g_telem.TradesClosed(), g_guard.WorstDailyDdPct(), g_guard.MaxEquityDdPct());
}

double OnTester()
{
   double score = ForgeOnTesterScore(InpDailyHardPct, InpMaxOverallPct);
   PrintFormat("FORGE_ONESTER score=%.2f trades=%d profit=%.2f pf=%.2f dd=%.2f%% worstDailyDD=%.2f%%",
               score, (int)TesterStatistics(STAT_TRADES), TesterStatistics(STAT_PROFIT),
               TesterStatistics(STAT_PROFIT_FACTOR), TesterStatistics(STAT_EQUITY_DDREL_PERCENT),
               g_guard.WorstDailyDdPct());
   return score;
}

void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
{
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD) return;
   if(!HistoryDealSelect(trans.deal)) return;
   if(HistoryDealGetInteger(trans.deal, DEAL_MAGIC) != InpMagic) return;
   long entry = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
   if(entry == DEAL_ENTRY_IN)
   {
      // pending order filled -> register its risk for trade logging
      long ordId = HistoryDealGetInteger(trans.deal, DEAL_ORDER);
      long inPosId = HistoryDealGetInteger(trans.deal, DEAL_POSITION_ID);
      if(g_pendingTicket != 0 && (ulong)ordId == g_pendingTicket && inPosId > 0)
      {
         RegisterRisk((ulong)inPosId, g_pendingRiskMoney, g_pendingTag);
         PrintFormat("FORGE LIMIT FILLED order=%I64u pos=%I64d riskMoney=%.2f tag=%s", g_pendingTicket, inPosId, g_pendingRiskMoney, g_pendingTag);
         g_pendingTicket = 0; g_pendingDir = 0; g_pendingRiskMoney = 0; g_pendingTag = "";
         return;
      }
      if(g_scalpMode && inPosId > 0)
      {
         double scRisk = 0.0; string scTag = "";
         if(g_scalp.HandleFill((ulong)ordId, (ulong)inPosId, scRisk, scTag))
            RegisterRisk((ulong)inPosId, scRisk, scTag);
      }
      return;
   }
   if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY && entry != DEAL_ENTRY_INOUT) return;
   long posId = HistoryDealGetInteger(trans.deal, DEAL_POSITION_ID);
   if(posId <= 0) return;
   // only log when whole position closed
   if(PositionSelectByTicket((ulong)posId)) return;
   if(!HistorySelectByPosition(posId)) return;
   int n = HistoryDealsTotal();
   datetime openTime = 0, closeTime = (datetime)HistoryDealGetInteger(trans.deal, DEAL_TIME);
   double openPrice = 0, closePrice = HistoryDealGetDouble(trans.deal, DEAL_PRICE);
   double vol = 0, profit = 0, comm = 0, swap = 0;
   string side = "", comment = "";
   for(int i = 0; i < n; i++)
   {
      ulong dt = HistoryDealGetTicket(i);
      if(dt == 0) continue;
      long e = HistoryDealGetInteger(dt, DEAL_ENTRY);
      profit += HistoryDealGetDouble(dt, DEAL_PROFIT);
      comm   += HistoryDealGetDouble(dt, DEAL_COMMISSION);
      swap   += HistoryDealGetDouble(dt, DEAL_SWAP);
      if(e == DEAL_ENTRY_IN)
      {
         openTime = (datetime)HistoryDealGetInteger(dt, DEAL_TIME);
         openPrice = HistoryDealGetDouble(dt, DEAL_PRICE);
         vol += HistoryDealGetDouble(dt, DEAL_VOLUME);
         long dtype = HistoryDealGetInteger(dt, DEAL_TYPE);
         side = (dtype == DEAL_TYPE_BUY) ? "buy" : "sell";
         comment = HistoryDealGetString(dt, DEAL_COMMENT);
      }
   }
   string engine = "?";
   int p = StringFind(comment, "|");
   if(p >= 0) engine = StringSubstr(comment, p + 1);
   else if(comment != "") engine = comment;
   double net = profit + comm + swap;
   double r = 0;
   int idx = FindReg((ulong)posId);
   double riskMoney = (idx >= 0) ? g_regRisk[idx] : 0;
   if(riskMoney > 0) r = net / riskMoney;
   g_telem.LogTrade(openTime, closeTime, engine, side, vol, openPrice, closePrice, profit, comm, swap, net, r);
   g_telem.CountTradeClosed();
   g_guard.AddTrade();
}

bool HasOpenPosition()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      return true;
   }
   return false;
}

void CancelPending(string reason)
{
   if(g_pendingTicket == 0) return;
   PrintFormat("FORGE cancel pending order=%I64u reason=%s", g_pendingTicket, reason);
   g_exec.CancelOrder(g_pendingTicket);
   g_pendingTicket = 0; g_pendingDir = 0; g_pendingRiskMoney = 0; g_pendingTag = "";
}

void ManageExits(datetime now, bool newBar)
{
   bool rollover = IsRollover(now);
   double trailAtr = rollover ? 0 : g_atrNow;
   double refPrice = (InpTrailOnBarClose ? (g_ctx.close > 0 ? g_ctx.close : SymbolInfoDouble(_Symbol, SYMBOL_BID)) : 0.0);
   bool doTrail = (!InpTrailOnBarClose || newBar);
   g_exit.Manage(g_exec, InpMagic, trailAtr, now, refPrice, doTrail);
   if(InpCloseAllUtcHour > 0 && g_exit.HasPosition())
   {
      datetime utcClose = ServerToUtc(now, InpTzMode);
      int hClose = HourOfDay(utcClose);
      if(hClose >= InpCloseAllUtcHour && (g_lastCloseAttempt == 0 || now - g_lastCloseAttempt >= 60))
      {
         g_lastCloseAttempt = now;
         PrintFormat("FORGE day-close flatten utcHour=%d", hClose);
         CancelPending("dayclose");
         g_exec.CloseAll(InpMagic, "dayclose");
      }
   }
   if(InpWeekendClose && !rollover)
   {
      datetime utc = ServerToUtc(now, InpTzMode);
      int wd = DayOfWeek(utc);
      int h = HourOfDay(utc);
      if(wd == 5 && h >= InpWeekendCloseUtc && g_exit.HasPosition() && (g_lastCloseAttempt == 0 || now - g_lastCloseAttempt >= 60))
      {
         g_lastCloseAttempt = now;
         Print("FORGE weekend close");
         CancelPending("weekend");
         g_exec.CloseAll(InpMagic, "weekend");
      }
   }
}

void ManagePending(datetime now)
{
   if(g_pendingTicket == 0) return;
   // order still alive?
   if(!OrderSelect(g_pendingTicket))
   {
      // filled (handled in OnTradeTransaction) or cancelled by broker
      g_pendingTicket = 0; g_pendingDir = 0; g_pendingRiskMoney = 0; g_pendingTag = "";
      return;
   }
   datetime utc = ServerToUtc(now, InpTzMode);
   int h = HourOfDay(utc);
   int barsElapsed = (int)((now - g_pendingBarTime) / PeriodSeconds(InpSignalTF));
   bool outSession = (h < InpTLimitSessStartUtc || h >= InpTLimitSessEndUtc);
   if(barsElapsed >= InpTLimitValidBars || outSession || IsRollover(now))
   {
      if(g_pendingExpiredLogged < 50) { PrintFormat("FORGE cancel pending order=%I64u bars=%d utcHour=%d", g_pendingTicket, barsElapsed, h); g_pendingExpiredLogged++; }
      g_exec.CancelOrder(g_pendingTicket);
      g_pendingTicket = 0; g_pendingDir = 0; g_pendingRiskMoney = 0; g_pendingTag = "";
   }
}

bool PlaceTrendLimit(SignalInfo &sig, datetime now)
{
   double limit = sig.limitPrice;
   double sl = sig.sl;
   double riskMoney = 0;
   double lot = g_risk.CalcLot(sig.dir, limit, sl, InpRiskPercent, riskMoney);
   if(lot <= 0)
   {
      if(g_pendingExpiredLogged < 50) { PrintFormat("FORGE reject limit: lot=0 %s limit=%.2f sl=%.2f", sig.tag, limit, sl); }
      return false;
   }
   long stopsLevel = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   double minDist = (double)stopsLevel * _Point;
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(sig.dir > 0 && limit >= ask - minDist) return false;
   if(sig.dir < 0 && limit <= bid + minDist) return false;
   double eq = AccountInfoDouble(ACCOUNT_EQUITY);
   double totalRiskPct = 100.0 * (CurrentOpenRiskMoney() + riskMoney) / eq;
   if(totalRiskPct > InpMaxTotalRiskPercent) return false;
   ulong ord = g_exec.PlaceLimit(sig.dir, lot, limit, sl, sig.tag);
   if(ord == 0) return false;
   g_pendingTicket = ord;
   g_pendingBarTime = now;
   g_pendingDir = sig.dir;
   g_pendingRiskMoney = riskMoney;
   g_pendingTag = sig.tag;
   PrintFormat("FORGE PLACE LIMIT %s %s lot=%.2f limit=%.2f sl=%.2f riskMoney=%.2f atr=%.2f utcHour=%d",
               EngineName(sig.engine), sig.tag, lot, limit, sl, riskMoney, g_ctx.atr, g_ctx.utcHour);
   return true;
}

void TrySignals(datetime now)
{
   if(g_pendingTicket != 0) return;
   if(g_exit.HasPosition() && !InpAllowMultiPosition) return;
   if(IsRollover(now)) return;
   if(IsWeekendBlock(now)) return;
   if(IsNewsBlackout(ServerToUtc(now, InpTzMode)))
   {
      if(g_newsBlockLog < 20) { PrintFormat("FORGE skip: news blackout at %s", TimeToString(now)); g_newsBlockLog++; }
      return;
   }
   if(InpCloseAllUtcHour > 0)
   {
      datetime ucN = ServerToUtc(now, InpTzMode);
      MqlDateTime udN; TimeToStruct(ucN, udN);
      int minsNow = udN.hour*60 + udN.min;
      if(minsNow >= InpCloseAllUtcHour*60 - InpNoEntryMinutesBeforeClose) return;
   }
   long spread = SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
   if(spread > InpMaxSpreadPoints)
   {
      PrintFormat("FORGE skip: spread %d > max %d", (int)spread, InpMaxSpreadPoints);
      return;
   }
   long tradeMode = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE);
   if(tradeMode == SYMBOL_TRADE_MODE_DISABLED || tradeMode == SYMBOL_TRADE_MODE_CLOSEONLY) return;

   SignalInfo sig;
   if(InpUseTrendLimit)
   {
      g_sigTLimit.Signal(g_ctx, sig);
      if(sig.valid) { PlaceTrendLimit(sig, now); return; }
   }
   if(InpUseSweep) { g_sigSweep.Signal(g_ctx, sig); if(sig.valid) { /*handled*/ } }
   if(!sig.valid && InpUseTrend) g_sigTrend.Signal(g_ctx, sig);
   if(!sig.valid && InpUseOrb) g_sigOrb.Signal(g_ctx, sig);
   if(!sig.valid) return;

   double rr = InpSweepRR;
   if(sig.engine == ENG_TREND) rr = InpTrendRR;
   else if(sig.engine == ENG_ORB) rr = InpOrbRR;

   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double entry = (sig.dir > 0) ? ask : bid;
   if(sig.dir > 0 && sig.sl >= entry) { Print("FORGE reject: sl>=entry (buy)"); return; }
   if(sig.dir < 0 && sig.sl <= entry) { Print("FORGE reject: sl<=entry (sell)"); return; }
   double riskDist = MathAbs(entry - sig.sl);
   if(riskDist <= 0) return;
   double tp = 0.0;
   if(rr > 0) tp = (sig.dir > 0) ? entry + rr * riskDist : entry - rr * riskDist;

   double riskMoney = 0;
   double lot = g_risk.CalcLot(sig.dir, entry, sig.sl, InpRiskPercent, riskMoney);
   if(lot <= 0)
   {
      PrintFormat("FORGE reject: lot=0 engine=%s entry=%.2f sl=%.2f dist=%.2f", EngineName(sig.engine), entry, sig.sl, riskDist);
      return;
   }
   double eq = AccountInfoDouble(ACCOUNT_EQUITY);
   double totalRiskPct = 100.0 * (CurrentOpenRiskMoney() + riskMoney) / eq;
   if(totalRiskPct > InpMaxTotalRiskPercent)
   {
      PrintFormat("FORGE reject: totalRiskPct=%.2f > %.2f", totalRiskPct, InpMaxTotalRiskPercent);
      return;
   }
   ulong posId = g_exec.OpenPosition(sig.dir, lot, sig.sl, tp, sig.tag);
   if(posId == 0) return;
   double filledPrice = (sig.dir > 0) ? SymbolInfoDouble(_Symbol, SYMBOL_ASK) : SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(PositionSelectByTicket(posId)) filledPrice = PositionGetDouble(POSITION_PRICE_OPEN);
   g_exit.Register(posId, sig.dir, filledPrice, sig.sl, tp, g_atrNow, g_ctx.barTime + PeriodSeconds(InpSignalTF));
   RegisterRisk(posId, riskMoney, sig.tag);
   PrintFormat("FORGE ENTRY %s %s lot=%.2f entry=%.2f sl=%.2f tp=%.2f riskMoney=%.2f atr=%.2f utcHour=%d",
               EngineName(sig.engine), sig.tag, lot, filledPrice, sig.sl, tp, riskMoney, g_ctx.atr, g_ctx.utcHour);
}

string DashTfName(ENUM_TIMEFRAMES tf)
{
   string s = EnumToString(tf);
   if(s == "PERIOD_M15") return "M15";
   if(s == "PERIOD_M5") return "M5";
   if(s == "PERIOD_M30") return "M30";
   if(s == "PERIOD_H1") return "H1";
   return s;
}

void RefreshDashState(datetime now, double equity, double balance, bool canOpen, bool stopEa)
{
   if(!InpShowDashboard || !CDashboard::AllowedNow()) return;
   DashState st;
   st.valid = true;
   st.symbol = _Symbol;
   st.tf = DashTfName(InpSignalTF);
   st.engines = g_scalpMode ? ((g_scalpKind == 1) ? "HOGGY SCALP" : "UBS SCALP") : "MULTI-ENGINE";
   st.equity = equity; st.balance = balance;
   st.dayStart = g_guard.DayStartEquity();
   st.dayPnlUsd = equity - st.dayStart;
   st.dayPnlPct = st.dayStart > 0 ? 100.0 * (equity - st.dayStart) / st.dayStart : 0.0;
   st.ddTodayPct = st.dayStart > 0 ? 100.0 * (st.dayStart - g_guard.MinDailyEquity()) / st.dayStart : 0.0;
   st.worstDailyDD = g_guard.WorstDailyDdPct();
   st.maxEqDD = g_guard.MaxEquityDdPct();
   st.spreadPts = (double)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
   st.atrPts = g_atrNow > 0 ? g_atrNow / _Point : 0;
   st.riskPct = InpRiskPercent; st.maxTotalRisk = InpMaxTotalRiskPercent;
   st.dailySoft = InpDailySoftPct; st.dailyHard = InpDailyHardPct; st.maxOverall = InpMaxOverallPct;
   st.profitTarget = InpProfitTargetPct;
   st.tradesToday = g_guard.TradesToday();
   st.serverTime = now;
   st.sessionId = 0;
   int uH = g_scalpMode ? HourOfDay(ServerToUtc(now, InpTzMode)) : g_ctx.utcHour;
   if(uH >= 7 && uH < 12) st.sessionId = 1;
   else if(uH >= 12 && uH < 16) st.sessionId = 2;
   else if(uH >= 16 && uH < 21) st.sessionId = 3;
   else if(uH >= 21) st.sessionId = 4;
   st.statusKind = 0; st.status = "LIVE";
   if(g_guard.Stopped()) { st.status = "STOPPED"; st.statusKind = 2; }
   else if(g_guard.TargetReached()) { st.status = "TARGET"; st.statusKind = 1; }
   else if(g_guard.HardFlattened()) { st.status = "HALTED"; st.statusKind = 2; }
   else if(g_guard.LockedDay() || !canOpen) { st.status = "LOCKED"; st.statusKind = 1; }
   else if(stopEa) { st.status = "PAUSED"; st.statusKind = 3; }
   st.hasPos = false; st.posDir = 0; st.posVol = 0; st.posEntry = 0; st.posSl = 0; st.posTp = 0; st.posPnl = 0; st.posR = 0; st.posTag = "";
   ulong hudTk = 0; bool hudHave = false;
   if(g_scalpMode)
   {
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         ulong tk = PositionGetTicket(i);
         if(tk == 0) continue;
         if(PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
         hudTk = tk; hudHave = true; break;
      }
   }
   else if(g_exit.HasPosition()) { hudTk = g_exit.Ticket(); hudHave = true; }
   if(hudHave && PositionSelectByTicket(hudTk))
   {
      st.hasPos = true;
      st.posDir = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? 1 : -1;
      st.posVol = PositionGetDouble(POSITION_VOLUME);
      st.posEntry = PositionGetDouble(POSITION_PRICE_OPEN);
      st.posSl = PositionGetDouble(POSITION_SL);
      st.posTp = PositionGetDouble(POSITION_TP);
      st.posPnl = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      double cur = PositionGetDouble(POSITION_PRICE_CURRENT);
      if(g_scalpMode)
      {
         int ridx = FindReg(hudTk);
         double rm = (ridx >= 0) ? g_regRisk[ridx] : 0.0;
         st.posR = (rm > 0) ? (st.posPnl / rm) : 0.0;
      }
      else
      {
         double ir = g_exit.InitialRisk();
         st.posR = (ir > 0) ? ((cur - st.posEntry) * st.posDir) / ir : 0.0;
      }
      string cm = PositionGetString(POSITION_COMMENT);
      int p = StringFind(cm, "|");
      st.posTag = (p >= 0) ? StringSubstr(cm, p + 1) : cm;
      int e = StringFind(st.posTag, " ");
      if(e > 0) st.posTag = StringSubstr(st.posTag, 0, e);
      if(StringLen(st.posTag) > 14) st.posTag = StringSubstr(st.posTag, 0, 14);
   }
   st.useTrend = InpUseTrend; st.useSweep = InpUseSweep; st.useOrb = InpUseOrb; st.useTLimit = InpUseTrendLimit;
   st.chip1 = "TREND"; st.chip2 = "SWEEP"; st.chip3 = "ORB"; st.chip4 = "LIMIT";
   if(g_scalpMode)
   {
      st.chip1 = "HOGGY"; st.chip2 = "UBS";
      st.useTrend = (g_scalpKind == 1);
      st.useSweep = (g_scalpKind == 2);
   }
   g_dash.SetState(st);
}

void OnTimer()
{
   g_dash.Render();
}

void OnTick()
{
   datetime now = TimeCurrent();
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   bool canOpen = true, mustFlatten = false, stopEa = false;
   g_guard.Update(now, equity, balance, g_persist, canOpen, mustFlatten, stopEa);
   g_telem.OnTickUpdate(now, equity, InpDayResetHourServer);

   if(g_scalpMode)
   {
      // Scalper path: multi-position stop-order engines (Hoggy / UBS)
      datetime sBarTime = iTime(_Symbol, InpSignalTF, 0);
      bool sNewBar = (sBarTime > 0 && sBarTime != g_lastBar);
      if(sNewBar)
      {
         g_lastBar = sBarTime;
         if(g_regime.Refresh(g_ctx)) g_atrNow = g_ctx.atr;   // HUD market context only
      }
      if(mustFlatten)
      {
         if(g_lastCloseAttempt == 0 || now - g_lastCloseAttempt >= 60)
         {
            g_lastCloseAttempt = now;
            g_exec.CancelAllPending(InpMagic);
            g_exec.CloseAll(InpMagic, "guard");
            g_scalp.OnFlatten();
         }
      }
      else if(stopEa || !canOpen)
      {
         // soft-locked day / stopped: pull resting pending orders so no new fills occur while locked
         g_exec.CancelAllPending(InpMagic);
         g_scalp.OnFlatten();
      }
      bool allowScalp = (canOpen && !stopEa);
      g_scalp.OnTick(now, allowScalp, InpRiskPercent, InpMaxTotalRiskPercent, CurrentOpenRiskMoney(), equity);
      ulong fPos = 0; double fRisk = 0.0; string fTag = "";
      int fCnt = 0;
      while(g_scalp.PopFillNotify(fPos, fRisk, fTag) && fCnt < 16)
      {
         RegisterRisk(fPos, fRisk, fTag);
         if(g_scalpFillLog < 100) { PrintFormat("FORGE SCALP FILL pos=%I64u riskMoney=%.2f tag=%s", fPos, fRisk, fTag); g_scalpFillLog++; }
         fCnt++;
      }
      RefreshDashState(now, equity, balance, canOpen, stopEa);
      return;
   }

   if(mustFlatten)
   {
      CancelPending("guard");
      if((g_exit.HasPosition() || PositionsTotal() > 0) && (g_lastCloseAttempt == 0 || now - g_lastCloseAttempt >= 60))
      {
         g_lastCloseAttempt = now;
         g_exec.CloseAll(InpMagic, "guard");
      }
   }

   // new signal-TF bar?
   datetime barTime = iTime(_Symbol, InpSignalTF, 0);
   bool newBar = (barTime > 0 && barTime != g_lastBar);
   if(newBar)
   {
      g_lastBar = barTime;
      if(g_regime.Refresh(g_ctx)) g_atrNow = g_ctx.atr;
   }

   ManageExits(now, newBar);

   if(newBar && g_ctx.ready)
   {
      ManagePending(now);
      if(stopEa || !canOpen) { /* no new entries */ }
      else TrySignals(now);
   }

   RefreshDashState(now, equity, balance, canOpen, stopEa);
}
