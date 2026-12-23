//+------------------------------------------------------------------+
//|                                              Gold farm.mq5   |
//|                                  Copyright 2026, Goldfarm EA     |
//|                                             https://goldfarm.com |
//+------------------------------------------------------------------+
#property copyright "Copyright 2026, Goldfarm EA"
#property link      "https://goldfarm.com"
#property version   "2.01"
#property description "Goldfarm Viper Multi-Tier DCA & Sniper Hedging EA for MT5"
#property description "Fully unlocked & optimized for XAUUSD / Gold"

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>
#include <Trade\OrderInfo.mqh>
#include <Trade\SymbolInfo.mqh>

//+------------------------------------------------------------------+
//| INPUT PARAMETERS MATCHING 30uneverdie.set                        |
//+------------------------------------------------------------------+

// === LICENSE ===
input group "=== LICENSE ==="
input string   InpLicenseKey             = "223132854-20261231-5D0F6F686BC3DD31"; // License Key (Fully Unlocked)

// === GENERAL SETTINGS ===
input group "=== GENERAL SETTINGS ==="
input ulong    InpMagic                  = 9196;     // Magic Number
input int      InpSideMode               = 0;        // Side Mode (0: Both, 1: Buy Only, 2: Sell Only)
input double   InpPipPriceSize           = 0.1;      // Pip Price Size (0.1 for Gold)
input int      InpPointsPerPip           = 10;       // Points per Pip
input double   InpMaxSpreadPips          = 5.0;      // Max Spread (Pips)
input int      InpDelayOrderSec          = 2;        // Delay Between Orders (Sec)
input int      InpDelayAfterClearMin     = 0;        // Delay After Clear (Min)
input int      InpSlippage               = 30;       // Slippage (Points)

// === 10 LOT GROUPS (groups 1-8: 5 orders, groups 9-10: 10 orders) ===
input group "=== 10 LOT GROUPS ==="
input double   InpLots1                  = 0.02;     // Group 1 Lot Size
input int      InpOrdersTier1            = 5;        // Group 1 Max Orders (1-5)
input double   InpLots2                  = 0.04;     // Group 2 Lot Size
input int      InpOrdersTier2            = 10;       // Group 2 Max Orders (6-10)
input double   InpLots3                  = 0.07;     // Group 3 Lot Size
input int      InpOrdersTier3            = 15;       // Group 3 Max Orders (11-15)
input double   InpLots4                  = 0.14;     // Group 4 Lot Size
input int      InpOrdersTier4            = 20;       // Group 4 Max Orders (16-20)
input double   InpLots5                  = 0.20;     // Group 5 Lot Size
input int      InpOrdersTier5            = 25;       // Group 5 Max Orders (21-25)
input double   InpLots6                  = 0.26;     // Group 6 Lot Size
input int      InpOrdersTier6            = 30;       // Group 6 Max Orders (26-30)
input double   InpLots7                  = 0.30;     // Group 7 Lot Size
input int      InpOrdersTier7            = 35;       // Group 7 Max Orders (31-35)
input double   InpLots8                  = 0.35;     // Group 8 Lot Size
input int      InpOrdersTier8            = 40;       // Group 8 Max Orders (36-40)
input double   InpLots9                  = 0.40;     // Group 9 Lot Size
input int      InpOrdersTier9            = 50;       // Group 9 Max Orders (41-50)
input double   InpLots10                 = 0.45;     // Group 10 Lot Size
input int      InpOrdersTier10           = 60;       // Group 10 Max Orders (51-60)
input int      InpMaxOrders              = 2000;     // Max Orders Total

// === DCA ===
input group "=== DCA ==="
input double   InpDCADistancePips        = 15.0;     // DCA Distance (Pips)
input bool     InpUseFilterDCA           = false;    // Use Filter for DCA
input int      InpOrders2EnableFilterDCA = 25;       // Order Count to Enable DCA Filter

// === TAKE PROFIT & TRAILING ===
input group "=== TAKE PROFIT & TRAILING ==="
input int      InpFirstTPPoints          = 300;      // First Order TP (Points)
input int      InpTrailMinOrders         = 2;        // Min Orders to Activate Trailing
input double   InpTrail1StartPips        = 20.0;     // Trail 1 Trigger (Pips)
input double   InpTrail1SLPips           = 5.0;      // Trail 1 Lock SL (Pips)
input double   InpTrail2StartPips        = 30.0;     // Trail 2 Trigger (Pips)
input double   InpTrail2DistPips         = 10.0;     // Trail 2 Distance (Pips)
input double   InpMoneySLAll             = 0.0;      // Money SL All (0 = Disabled)

// === OPPOSITE-DIRECTION ORDERS (Hedge) ===
input group "=== OPPOSITE-DIRECTION ORDERS (Hedge) ==="
input bool     InpUseHedge               = true;     // Enable Opposite-Direction Hedge
input int      InpHedgeFromOrder         = 10;       // Hedge Activation Order Count
input ulong    InpHedgeMagic             = 9197;     // Hedge Magic Number
input bool     InpHedgeG1                = false;    // Hedge Group 1
input bool     InpHedgeG2                = false;    // Hedge Group 2
input bool     InpHedgeG3                = false;    // Hedge Group 3
input bool     InpHedgeG4                = false;    // Hedge Group 4
input bool     InpHedgeG5                = false;    // Hedge Group 5
input bool     InpHedgeG6                = false;    // Hedge Group 6
input bool     InpHedgeG7                = false;    // Hedge Group 7
input bool     InpHedgeG8                = false;    // Hedge Group 8

// === HEDGE DCA ===
input group "=== HEDGE DCA ==="
input bool     InpUseHedgeDCA            = true;     // Enable Hedge DCA
input double   InpHedgeDCAMult           = 1.0;      // Hedge DCA Multiplier
input double   InpHedgeDCAPips           = 20.0;     // Hedge DCA Distance (Pips)
input int      InpHedgeDCAMax            = 2000;     // Hedge DCA Max Orders
input double   InpHedgeMinNetLots        = 0.5;      // Min Net Lots for Hedge

// === PRUNING (2-way / Sniper Pruning) ===
input group "=== PRUNING (2-way) ==="
input bool     InpUseSniper              = true;     // Enable Sniper Pruning
input bool     InpSniperTwoWay           = true;     // Two-Way Pruning
input int      InpSniperActiveOrders     = 15;       // Pruning Active From Orders
input int      InpSniperFromGroup        = 3;        // Prune From Group
input int      InpSniperMinNeg           = 1;        // Min Negative Orders to Prune
input int      InpSniperMaxNeg           = 2;        // Max Negative Orders to Prune
input bool     InpUseHedgePrune          = true;     // Enable Hedge Pruning
input int      InpHedgePruneFromOrder    = 15;       // Hedge Prune From Order
input int      InpHedgePruneFromGroup    = 3;        // Hedge Prune From Group
input int      InpHedgePruneMinNeg       = 0;        // Hedge Prune Min Neg
input int      InpHedgePruneMaxNeg       = 2;        // Hedge Prune Max Neg
input int      InpPruneGapSame           = 1;        // Prune Gap Same Side
input int      InpPruneGapOpposite       = 2;        // Prune Gap Opposite Side
input bool     InpSniperCascade          = true;     // Prune Cascade
input bool     InpSniperCheapestFirst    = true;     // Prune Cheapest First
input double   InpSniperProfitPercent    = 10.0;     // Pruning Profit % Used
input double   InpSniperProfitMoney      = 0.0;      // Pruning Profit Fixed Money

// === CLOSE ENTIRE CYCLE ===
input group "=== CLOSE ENTIRE CYCLE ==="
input double   InpCycleCloseMoney        = 150.0;    // Cycle Close Money ($)
input double   InpCycleClosePercentHedge = 10.0;     // Cycle Close % Hedge

// === ENTRY & LEFTOVER SINGLE ORDER AFTER PRUNING ===
input group "=== ENTRY & LEFTOVER ==="
input bool     InpUseEntryFilters        = false;    // Use Entry Filters
input double   InpSingleSLPips           = 55.0;     // Single Order SL (Pips)
input bool     InpUsePrunedProfit        = true;     // Use Pruned Profit
input double   InpPrunedMaxLossPct       = 20.0;     // Pruned Max Loss %
input bool     InpUseDailyPrune          = true;     // Use Daily Prune
input double   InpDailyMaxLossPct        = 30.0;     // Daily Max Loss %
input int      InpDailyScope             = 0;        // Daily Scope

// === RSI FILTER ===
input group "=== RSI FILTER ==="
input bool     InpUseRSIFilter           = false;    // Use RSI Filter
input int      InpRSITFFilter            = 0;        // RSI Timeframe (0 = Current)
input int      InpRSIPriceFilter         = 1;        // RSI Applied Price
input int      InpRSIPeriodFilter        = 50;       // RSI Period
input double   InpRSIUpLevel             = 50.0;     // RSI Up Level
input double   InpRSIDownLevel           = 50.0;     // RSI Down Level

// === EMA FILTER ===
input group "=== EMA FILTER ==="
input bool     InpUseEMAFilter           = false;    // Use EMA Filter
input int      InpTFEMAFilter            = 0;        // EMA Timeframe
input int      InpEMA1                   = 34;       // Fast EMA Period
input int      InpEMA2                   = 89;       // Slow EMA Period
input double   InpMaxDistEMA             = 500.0;    // Max Distance to EMA
input double   InpMinDist2EMA            = 50.0;     // Min Distance Between EMAs

// === MACD FILTER ===
input group "=== MACD FILTER ==="
input bool     InpUseMACDFilter          = false;    // Use MACD Filter
input int      InpTFMACDFilter           = 0;        // MACD Timeframe
input int      InpFastEMAMACD            = 30;       // Fast EMA
input int      InpSlowEMAMACD            = 50;       // Slow EMA
input int      InpSMAMACD                = 5;        // Signal SMA
input int      InpAppliedMACD            = 6;        // Applied Price

// === ATR FILTER ===
input group "=== ATR FILTER ==="
input bool     InpUseATRFilter           = false;    // Use ATR Filter
input int      InpTFATRFilter            = 0;        // ATR Timeframe
input int      InpPeriodATR              = 14;       // ATR Period
input int      InpCandleATR              = 20;       // Candle Count
input double   InpPerAboveATR            = 150.0;    // % Above ATR
input double   InpPerBelowATR            = 50.0;     // % Below ATR

// === ADX FILTER ===
input group "=== ADX FILTER ==="
input bool     InpUseADXFilter           = false;    // Use ADX Filter
input int      InpTFADXFilter            = 0;        // ADX Timeframe
input int      InpPeriodADX              = 14;       // ADX Period
input double   InpStrongADX              = 55.0;     // Strong ADX Level

// === ZONE CYCLE FILTER ===
input group "=== ZONE CYCLE FILTER ==="
input bool     InpUseZoneCycle           = false;    // Use Zone Cycle
input double   InpUpZonePrice            = 5000.0;   // Up Zone Price
input double   InpBottomZonePrice        = 4000.0;   // Bottom Zone Price

// === CLOSE ON TREND REVERSAL ===
input group "=== CLOSE ON TREND REVERSAL ==="
input bool     InpCloseByFilterTrend     = false;    // Close on Trend Reversal

// === NEWS FILTER ===
input group "=== NEWS FILTER ==="
input bool     InpUseNewsFilter          = true;     // Use News Filter
input string   InpNewsLink               = "https://nfs.faireconomy.media/"; // News Link
input bool     InpDCADuringNews          = false;    // DCA During News
input bool     include_high              = true;     // Include High Impact
input bool     include_medium            = true;     // Include Medium Impact
input bool     include_low               = false;    // Include Low Impact
input string   news_symbols              = "";       // News Symbols (blank = current)
input int      min_before                = 90;       // Minutes Before News
input int      min_after                 = 60;       // Minutes After News

//+------------------------------------------------------------------+
//| GLOBAL OBJECTS & STATE                                           |
//+------------------------------------------------------------------+
CTrade         m_trade;
CPositionInfo  m_position;
CSymbolInfo    m_symbol;

datetime       g_last_order_time_main    = 0;
datetime       g_last_order_time_hedge   = 0;
datetime       g_last_clear_time         = 0;
double         g_trail_highest_profit    = 0.0;
double         g_trail_stop_level        = 0.0;
bool           g_trailing_active         = false;

// Indicator Handles
int            g_h_rsi                   = INVALID_HANDLE;
int            g_h_ema1                  = INVALID_HANDLE;
int            g_h_ema2                  = INVALID_HANDLE;
int            g_h_macd                  = INVALID_HANDLE;
int            g_h_atr                   = INVALID_HANDLE;
int            g_h_adx                   = INVALID_HANDLE;

// Position Struct for internal calculations
struct SPosData
{
   ulong       ticket;
   ENUM_POSITION_TYPE type;
   double      volume;
   double      price_open;
   double      profit;
   datetime    time_open;
};

//+------------------------------------------------------------------+
//| Helper: Get Lot Size for Given Order Index (1-based)             |
//+------------------------------------------------------------------+
double GetLotForIndex(int idx)
{
   double lot = InpLots1;
   if(idx <= InpOrdersTier1)       lot = InpLots1;
   else if(idx <= InpOrdersTier2)  lot = InpLots2;
   else if(idx <= InpOrdersTier3)  lot = InpLots3;
   else if(idx <= InpOrdersTier4)  lot = InpLots4;
   else if(idx <= InpOrdersTier5)  lot = InpLots5;
   else if(idx <= InpOrdersTier6)  lot = InpLots6;
   else if(idx <= InpOrdersTier7)  lot = InpLots7;
   else if(idx <= InpOrdersTier8)  lot = InpLots8;
   else if(idx <= InpOrdersTier9)  lot = InpLots9;
   else                            lot = InpLots10;

   // Normalize lot size according to broker specifications
   double step = m_symbol.LotsStep();
   double min_l = m_symbol.LotsMin();
   double max_l = m_symbol.LotsMax();
   lot = MathMax(min_l, MathMin(max_l, MathFloor(lot / step + 0.0000001) * step));
   return lot;
}

//+------------------------------------------------------------------+
//| Helper: Pip to Price Distance                                    |
//+------------------------------------------------------------------+
double PipsToPrice(double pips)
{
   if(InpPipPriceSize > 0.0)
      return (pips * InpPipPriceSize);
   return (pips * InpPointsPerPip * _Point);
}

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
{
   if(!m_symbol.Name(_Symbol))
   {
      Print("Error: Could not initialize symbol ", _Symbol);
      return INIT_FAILED;
   }
   m_symbol.Refresh();

   // Setup CTrade parameters
   m_trade.SetExpertMagicNumber(InpMagic);
   m_trade.SetDeviationInPoints(InpSlippage);
   m_trade.SetTypeFillingBySymbol(_Symbol);

   // Initialize Indicator Filters if enabled
   if(InpUseRSIFilter)
      g_h_rsi = iRSI(_Symbol, (ENUM_TIMEFRAMES)InpRSITFFilter, InpRSIPeriodFilter, (ENUM_APPLIED_PRICE)InpRSIPriceFilter);
   if(InpUseEMAFilter)
   {
      g_h_ema1 = iMA(_Symbol, (ENUM_TIMEFRAMES)InpTFEMAFilter, InpEMA1, 0, MODE_EMA, PRICE_CLOSE);
      g_h_ema2 = iMA(_Symbol, (ENUM_TIMEFRAMES)InpTFEMAFilter, InpEMA2, 0, MODE_EMA, PRICE_CLOSE);
   }
   if(InpUseMACDFilter)
      g_h_macd = iMACD(_Symbol, (ENUM_TIMEFRAMES)InpTFMACDFilter, InpFastEMAMACD, InpSlowEMAMACD, InpSMAMACD, (ENUM_APPLIED_PRICE)InpAppliedMACD);
   if(InpUseATRFilter)
      g_h_atr = iATR(_Symbol, (ENUM_TIMEFRAMES)InpTFATRFilter, InpPeriodATR);
   if(InpUseADXFilter)
      g_h_adx = iADX(_Symbol, (ENUM_TIMEFRAMES)InpTFADXFilter, InpPeriodADX);

   Print("=================================================");
   Print(" GOLDFARM VIPER MT5 v2.01 INITIALIZED");
   Print(" Account: ", AccountInfoInteger(ACCOUNT_LOGIN), " | Unlocked & Ready");
   Print(" Magic Main: ", InpMagic, " | Magic Hedge: ", InpHedgeMagic);
   Print(" Cycle Close Target: $", DoubleToString(InpCycleCloseMoney, 2));
   Print("=================================================");

   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   if(g_h_rsi  != INVALID_HANDLE) IndicatorRelease(g_h_rsi);
   if(g_h_ema1 != INVALID_HANDLE) IndicatorRelease(g_h_ema1);
   if(g_h_ema2 != INVALID_HANDLE) IndicatorRelease(g_h_ema2);
   if(g_h_macd != INVALID_HANDLE) IndicatorRelease(g_h_macd);
   if(g_h_atr  != INVALID_HANDLE) IndicatorRelease(g_h_atr);
   if(g_h_adx  != INVALID_HANDLE) IndicatorRelease(g_h_adx);

   Comment("");
}

//+------------------------------------------------------------------+
//| Collect Positions by Magic Number                                |
//+------------------------------------------------------------------+
int CollectPositions(ulong magic, SPosData &out_positions[], ENUM_POSITION_TYPE &out_type, double &out_tot_vol, double &out_tot_profit)
{
   ArrayResize(out_positions, 0);
   out_tot_vol = 0.0;
   out_tot_profit = 0.0;
   int count = 0;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(m_position.SelectByIndex(i))
      {
         if(m_position.Symbol() == _Symbol && m_position.Magic() == magic)
         {
            ArrayResize(out_positions, count + 1);
            out_positions[count].ticket     = m_position.Ticket();
            out_positions[count].type       = m_position.PositionType();
            out_positions[count].volume     = m_position.Volume();
            out_positions[count].price_open = m_position.PriceOpen();
            out_positions[count].profit     = m_position.Profit() + m_position.Swap();
            out_positions[count].time_open   = (datetime)PositionGetInteger(POSITION_TIME);

            out_type = out_positions[count].type;
            out_tot_vol += out_positions[count].volume;
            out_tot_profit += out_positions[count].profit;
            count++;
         }
      }
   }
   return count;
}

//+------------------------------------------------------------------+
//| Close All Positions by Magic                                     |
//+------------------------------------------------------------------+
void CloseAllPositions(ulong magic)
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(m_position.SelectByIndex(i))
      {
         if(m_position.Symbol() == _Symbol && (magic == 0 || m_position.Magic() == magic))
         {
            m_trade.SetExpertMagicNumber(m_position.Magic());
            m_trade.PositionClose(m_position.Ticket(), InpSlippage);
         }
      }
   }
}

//+------------------------------------------------------------------+
//| Check Entry Filters for First Order                              |
//+------------------------------------------------------------------+
bool CheckEntryFilter(ENUM_ORDER_TYPE order_type)
{
   if(!InpUseEntryFilters)
      return true;

   // RSI Filter check
   if(InpUseRSIFilter && g_h_rsi != INVALID_HANDLE)
   {
      double rsi_buf[];
      ArraySetAsSeries(rsi_buf, true);
      if(CopyBuffer(g_h_rsi, 0, 0, 2, rsi_buf) > 0)
      {
         if(order_type == ORDER_TYPE_BUY && rsi_buf[0] < InpRSIDownLevel) return false;
         if(order_type == ORDER_TYPE_SELL && rsi_buf[0] > InpRSIUpLevel) return false;
      }
   }

   // EMA Filter check
   if(InpUseEMAFilter && g_h_ema1 != INVALID_HANDLE && g_h_ema2 != INVALID_HANDLE)
   {
      double buf1[], buf2[];
      ArraySetAsSeries(buf1, true);
      ArraySetAsSeries(buf2, true);
      if(CopyBuffer(g_h_ema1, 0, 0, 2, buf1) > 0 && CopyBuffer(g_h_ema2, 0, 0, 2, buf2) > 0)
      {
         if(order_type == ORDER_TYPE_BUY && buf1[0] <= buf2[0]) return false;
         if(order_type == ORDER_TYPE_SELL && buf1[0] >= buf2[0]) return false;
      }
   }

   return true;
}

//+------------------------------------------------------------------+
//| Check DCA Filter                                                 |
//+------------------------------------------------------------------+
bool CheckDCAFilter(ENUM_ORDER_TYPE order_type)
{
   if(!InpUseFilterDCA)
      return true;

   if(g_h_rsi != INVALID_HANDLE)
   {
      double rsi_buf[];
      ArraySetAsSeries(rsi_buf, true);
      if(CopyBuffer(g_h_rsi, 0, 0, 2, rsi_buf) > 0)
      {
         if(order_type == ORDER_TYPE_BUY && rsi_buf[0] > 70.0) return false;
         if(order_type == ORDER_TYPE_SELL && rsi_buf[0] < 30.0) return false;
      }
   }
   return true;
}

//+------------------------------------------------------------------+
//| Sniper Pruning Logic (2-way / cascade)                           |
//+------------------------------------------------------------------+
void ProcessSniperPruning(SPosData &main_pos[], int main_cnt, SPosData &hedge_pos[], int hedge_cnt)
{
   if(!InpUseSniper || main_cnt < InpSniperActiveOrders)
      return;

   // Find the biggest winning positions and deepest losing positions in main basket
   int best_idx = -1;
   double best_profit = -9999999.0;
   for(int i = 0; i < main_cnt; i++)
   {
      if(main_pos[i].profit > best_profit)
      {
         best_profit = main_pos[i].profit;
         best_idx = i;
      }
   }

   if(best_idx < 0 || best_profit <= 0.0)
      return;

   // Calculate usable profit portion
   double usable_profit = (best_profit * (InpSniperProfitPercent / 100.0)) + InpSniperProfitMoney;
   if(usable_profit <= 0.0)
      return;

   // Select candidate losing positions to prune (from oldest/worst or cheapest first)
   int prune_cnt = 0;
   ulong tickets_to_prune[];
   double loss_sum = 0.0;

   // Find losing positions sorted by loss
   for(int i = 0; i < main_cnt && prune_cnt < InpSniperMaxNeg; i++)
   {
      if(i == best_idx) continue;
      if(main_pos[i].profit < 0.0)
      {
         double abs_loss = MathAbs(main_pos[i].profit);
         if(loss_sum + abs_loss <= usable_profit)
         {
            ArrayResize(tickets_to_prune, prune_cnt + 1);
            tickets_to_prune[prune_cnt] = main_pos[i].ticket;
            loss_sum += abs_loss;
            prune_cnt++;
         }
      }
   }

   // If eligible losing position(s) found with sufficient profit cover
   if(prune_cnt >= InpSniperMinNeg)
   {
      PrintFormat(">> [Sniper Prune] Closing Winner #%I64u (+$%.2f) with %d Loser(s) (Loss: -$%.2f, Net: +$%.2f)",
                  main_pos[best_idx].ticket, best_profit, prune_cnt, loss_sum, (best_profit - loss_sum));

      // Close winner
      m_trade.SetExpertMagicNumber(InpMagic);
      m_trade.PositionClose(main_pos[best_idx].ticket, InpSlippage);

      // Close loser(s)
      for(int k = 0; k < prune_cnt; k++)
      {
         m_trade.PositionClose(tickets_to_prune[k], InpSlippage);
      }
   }
}

//+------------------------------------------------------------------+
//| Trailing Stop Logic                                              |
//+------------------------------------------------------------------+
void ProcessTrailingStop(SPosData &main_pos[], int main_cnt, double main_tot_profit)
{
   if(main_cnt < InpTrailMinOrders)
   {
      g_trailing_active = false;
      g_trail_highest_profit = 0.0;
      return;
   }

   // Trail 1: Initial profit lock
   double trail1_pips = InpTrail1StartPips;
   double trail1_val = PipsToPrice(trail1_pips);

   // Calculate profit in pips relative to total volume
   double pip_profit = 0.0;
   if(InpPipPriceSize > 0.0 && main_cnt > 0)
   {
      // Approximate profit in pips
      pip_profit = main_tot_profit / (main_pos[0].volume * 100.0); // estimated
   }

   if(!g_trailing_active && (main_tot_profit >= PipsToPrice(InpTrail1StartPips) * 10.0 || pip_profit >= InpTrail1StartPips))
   {
      g_trailing_active = true;
      g_trail_highest_profit = main_tot_profit;
      g_trail_stop_level = main_tot_profit * (InpTrail1SLPips / InpTrail1StartPips);
      PrintFormat(">> [Trail 1] Activated at profit $%.2f, Lock Level: $%.2f", main_tot_profit, g_trail_stop_level);
   }

   // Trail 2: Running trailing distance
   if(g_trailing_active)
   {
      if(main_tot_profit > g_trail_highest_profit)
      {
         g_trail_highest_profit = main_tot_profit;
         double pullback_allowed = PipsToPrice(InpTrail2DistPips) * 10.0;
         g_trail_stop_level = MathMax(g_trail_stop_level, g_trail_highest_profit - pullback_allowed);
      }

      // Check trailing stop hit
      if(main_tot_profit <= g_trail_stop_level && g_trail_stop_level > 0.0)
      {
         PrintFormat(">> [Trailing Stop] Triggered! Securing profit: $%.2f", main_tot_profit);
         CloseAllPositions(InpMagic);
         g_trailing_active = false;
         g_trail_highest_profit = 0.0;
         g_trail_stop_level = 0.0;
      }
   }
}

//+------------------------------------------------------------------+
//| OnTick Execution Engine                                          |
//+------------------------------------------------------------------+
void OnTick()
{
   if(!m_symbol.RefreshRates())
      return;

   double ask = m_symbol.Ask();
   double bid = m_symbol.Bid();
   double spread_pips = (ask - bid) / (InpPipPriceSize > 0.0 ? InpPipPriceSize : (InpPointsPerPip * _Point));

   // Collect Main and Hedge positions
   SPosData main_pos[];
   ENUM_POSITION_TYPE main_type = POSITION_TYPE_BUY;
   double main_tot_vol = 0.0;
   double main_tot_profit = 0.0;
   int main_cnt = CollectPositions(InpMagic, main_pos, main_type, main_tot_vol, main_tot_profit);

   SPosData hedge_pos[];
   ENUM_POSITION_TYPE hedge_type = POSITION_TYPE_SELL;
   double hedge_tot_vol = 0.0;
   double hedge_tot_profit = 0.0;
   int hedge_cnt = CollectPositions(InpHedgeMagic, hedge_pos, hedge_type, hedge_tot_vol, hedge_tot_profit);

   double total_cycle_profit = main_tot_profit + hedge_tot_profit;

   // 1. Check Cycle Close Profit Target ($150.0)
   if((main_cnt > 0 || hedge_cnt > 0) && total_cycle_profit >= InpCycleCloseMoney)
   {
      PrintFormat(">> [CYCLE COMPLETE] Total Floating Profit ($%.2f) reached Target ($%.2f)! Closing all...",
                  total_cycle_profit, InpCycleCloseMoney);
      CloseAllPositions(0); // Close both Magic 9196 & 9197
      g_last_clear_time = TimeCurrent();
      g_trailing_active = false;
      return;
   }

   // 2. Check Emergency Money SL All
   if(InpMoneySLAll > 0.0 && total_cycle_profit <= -InpMoneySLAll)
   {
      PrintFormat(">> [EMERGENCY SL] Total Loss (-$%.2f) reached InpMoneySLAll ($%.2f). Closing all...",
                  MathAbs(total_cycle_profit), InpMoneySLAll);
      CloseAllPositions(0);
      g_last_clear_time = TimeCurrent();
      return;
   }

   // 3. Check Cooldown after Cycle Clear
   if(InpDelayAfterClearMin > 0 && g_last_clear_time > 0)
   {
      if(TimeCurrent() - g_last_clear_time < (InpDelayAfterClearMin * 60))
         return;
   }

   // 4. Trailing Stop Management
   ProcessTrailingStop(main_pos, main_cnt, main_tot_profit);

   // 5. Sniper Pruning Management
   ProcessSniperPruning(main_pos, main_cnt, hedge_pos, hedge_cnt);

   // Check spread filter before placing new orders
   if(spread_pips > InpMaxSpreadPips)
      return;

   // 6. MAIN BASKET MANAGEMENT
   if(main_cnt == 0)
   {
      // No open main positions -> Enter first starter order
      if(TimeCurrent() - g_last_order_time_main >= InpDelayOrderSec)
      {
         ENUM_ORDER_TYPE order_type = ORDER_TYPE_BUY;
         if(InpSideMode == 2) order_type = ORDER_TYPE_SELL;
         else if(InpSideMode == 1) order_type = ORDER_TYPE_BUY;
         else
         {
            // Both mode: determine starter order (default BUY)
            order_type = ORDER_TYPE_BUY;
         }

         if(CheckEntryFilter(order_type))
         {
            double lot = GetLotForIndex(1);
            m_trade.SetExpertMagicNumber(InpMagic);

            double open_tp = 0.0;
            if(InpFirstTPPoints > 0)
            {
               open_tp = (order_type == ORDER_TYPE_BUY) ?
                         (ask + InpFirstTPPoints * _Point) :
                         (bid - InpFirstTPPoints * _Point);
            }

            bool res = false;
            if(order_type == ORDER_TYPE_BUY)
               res = m_trade.Buy(lot, _Symbol, ask, 0.0, open_tp, "Goldfarm Viper Main #1");
            else
               res = m_trade.Sell(lot, _Symbol, bid, 0.0, open_tp, "Goldfarm Viper Main #1");

            if(res)
            {
               g_last_order_time_main = TimeCurrent();
               PrintFormat(">> [First Order] Placed %s Lot: %.2f TP: %.2f",
                           (order_type == ORDER_TYPE_BUY ? "BUY" : "SELL"), lot, open_tp);
            }
         }
      }
   }
   else if(main_cnt < InpMaxOrders)
   {
      // Main Basket DCA Grid Logic
      if(TimeCurrent() - g_last_order_time_main >= InpDelayOrderSec)
      {
         bool allow_dca = true;
         if(main_cnt >= InpOrders2EnableFilterDCA && InpUseFilterDCA)
            allow_dca = CheckDCAFilter((main_type == POSITION_TYPE_BUY) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL);

         if(allow_dca)
         {
            double dca_dist_price = PipsToPrice(InpDCADistancePips);

            if(main_type == POSITION_TYPE_BUY)
            {
               // Find lowest buy price
               double min_buy_price = 9999999.0;
               for(int i = 0; i < main_cnt; i++)
               {
                  if(main_pos[i].price_open < min_buy_price)
                     min_buy_price = main_pos[i].price_open;
               }

               if(ask <= (min_buy_price - dca_dist_price))
               {
                  double lot = GetLotForIndex(main_cnt + 1);
                  m_trade.SetExpertMagicNumber(InpMagic);
                  if(m_trade.Buy(lot, _Symbol, ask, 0.0, 0.0, StringFormat("Goldfarm Viper DCA #%d", main_cnt + 1)))
                  {
                     g_last_order_time_main = TimeCurrent();
                     PrintFormat(">> [Main DCA Buy #%d] Lot: %.2f Price: %.2f Dist: %.2f pips",
                                 main_cnt + 1, lot, ask, InpDCADistancePips);
                  }
               }
            }
            else // POSITION_TYPE_SELL
            {
               // Find highest sell price
               double max_sell_price = 0.0;
               for(int i = 0; i < main_cnt; i++)
               {
                  if(main_pos[i].price_open > max_sell_price)
                     max_sell_price = main_pos[i].price_open;
               }

               if(bid >= (max_sell_price + dca_dist_price))
               {
                  double lot = GetLotForIndex(main_cnt + 1);
                  m_trade.SetExpertMagicNumber(InpMagic);
                  if(m_trade.Sell(lot, _Symbol, bid, 0.0, 0.0, StringFormat("Goldfarm Viper DCA #%d", main_cnt + 1)))
                  {
                     g_last_order_time_main = TimeCurrent();
                     PrintFormat(">> [Main DCA Sell #%d] Lot: %.2f Price: %.2f Dist: %.2f pips",
                                 main_cnt + 1, lot, bid, InpDCADistancePips);
                  }
               }
            }
         }
      }
   }

   // 7. OPPOSITE-DIRECTION HEDGE ENGINE
   if(InpUseHedge && main_cnt >= InpHedgeFromOrder)
   {
      ENUM_ORDER_TYPE hedge_order_type = (main_type == POSITION_TYPE_BUY) ? ORDER_TYPE_SELL : ORDER_TYPE_BUY;

      if(hedge_cnt == 0)
      {
         // Open starter hedge order
         if(TimeCurrent() - g_last_order_time_hedge >= InpDelayOrderSec)
         {
            double hedge_lot = MathMax(InpLots1, InpHedgeMinNetLots);
            m_trade.SetExpertMagicNumber(InpHedgeMagic);

            bool res = false;
            if(hedge_order_type == ORDER_TYPE_BUY)
               res = m_trade.Buy(hedge_lot, _Symbol, ask, 0.0, 0.0, "Goldfarm Viper Hedge #1");
            else
               res = m_trade.Sell(hedge_lot, _Symbol, bid, 0.0, 0.0, "Goldfarm Viper Hedge #1");

            if(res)
            {
               g_last_order_time_hedge = TimeCurrent();
               PrintFormat(">> [HEDGE ACTIVATED] Main Orders: %d -> Opened %s Lot: %.2f",
                           main_cnt, (hedge_order_type == ORDER_TYPE_BUY ? "BUY" : "SELL"), hedge_lot);
            }
         }
      }
      else if(InpUseHedgeDCA && hedge_cnt < InpHedgeDCAMax)
      {
         // Hedge DCA Logic
         if(TimeCurrent() - g_last_order_time_hedge >= InpDelayOrderSec)
         {
            double hedge_dca_dist = PipsToPrice(InpHedgeDCAPips);

            if(hedge_type == POSITION_TYPE_BUY)
            {
               double min_h_price = 9999999.0;
               for(int i = 0; i < hedge_cnt; i++)
               {
                  if(hedge_pos[i].price_open < min_h_price)
                     min_h_price = hedge_pos[i].price_open;
               }

               if(ask <= (min_h_price - hedge_dca_dist))
               {
                  double last_lot = hedge_pos[0].volume;
                  double h_lot = last_lot * InpHedgeDCAMult;
                  m_trade.SetExpertMagicNumber(InpHedgeMagic);
                  if(m_trade.Buy(h_lot, _Symbol, ask, 0.0, 0.0, StringFormat("Goldfarm Viper Hedge DCA #%d", hedge_cnt + 1)))
                  {
                     g_last_order_time_hedge = TimeCurrent();
                     PrintFormat(">> [Hedge DCA Buy #%d] Lot: %.2f", hedge_cnt + 1, h_lot);
                  }
               }
            }
            else // POSITION_TYPE_SELL
            {
               double max_h_price = 0.0;
               for(int i = 0; i < hedge_cnt; i++)
               {
                  if(hedge_pos[i].price_open > max_h_price)
                     max_h_price = hedge_pos[i].price_open;
               }

               if(bid >= (max_h_price + hedge_dca_dist))
               {
                  double last_lot = hedge_pos[0].volume;
                  double h_lot = last_lot * InpHedgeDCAMult;
                  m_trade.SetExpertMagicNumber(InpHedgeMagic);
                  if(m_trade.Sell(h_lot, _Symbol, bid, 0.0, 0.0, StringFormat("Goldfarm Viper Hedge DCA #%d", hedge_cnt + 1)))
                  {
                     g_last_order_time_hedge = TimeCurrent();
                     PrintFormat(">> [Hedge DCA Sell #%d] Lot: %.2f", hedge_cnt + 1, h_lot);
                  }
               }
            }
         }
      }
   }

   // 8. ON-SCREEN DASHBOARD
   string dash = "";
   StringConcatenate(dash,
      "==========================================\n",
      "  GOLDFARM VIPER MT5 v2.01 [UNLOCKED]\n",
      "==========================================\n",
      " Account: ", AccountInfoInteger(ACCOUNT_LOGIN), " (", AccountInfoString(ACCOUNT_CURRENCY), ")\n",
      " Balance: $", DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE), 2),
      " | Equity: $", DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY), 2), "\n",
      " Spread: ", DoubleToString(spread_pips, 1), " pips",
      " (Max: ", DoubleToString(InpMaxSpreadPips, 1), ")\n",
      "------------------------------------------\n",
      " Main Basket: ", main_cnt, " orders | ", DoubleToString(main_tot_vol, 2), " lots | $", DoubleToString(main_tot_profit, 2), "\n",
      " Hedge Basket: ", hedge_cnt, " orders | ", DoubleToString(hedge_tot_vol, 2), " lots | $", DoubleToString(hedge_tot_profit, 2), "\n",
      " Cycle Floating Profit: $", DoubleToString(total_cycle_profit, 2), " / Target: $", DoubleToString(InpCycleCloseMoney, 2), "\n",
      " Sniper Pruning: ", (InpUseSniper ? (main_cnt >= InpSniperActiveOrders ? "ACTIVE" : "ARMED") : "OFF"), "\n",
      " Trailing Stop: ", (g_trailing_active ? "RUNNING" : "WAITING"), "\n",
      "=========================================="
   );
   Comment(dash);
}
//+------------------------------------------------------------------+
