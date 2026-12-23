#property version "1.20"
#include <Trade/Trade.mqh>
#include <Canvas/Canvas.mqh>

enum TrailMode { TrailLow=0, TrailMiddle=1, TrailHigh=2 };
enum VirtualStopMode { BrokerStop=0, VirtualStop=1, VirtualAndBroker=2 };
enum OpenDelay { Delay0=0, Delay5=5, Delay10=10, Delay15=15, Delay20=20, Delay30=30, Delay45=45, Delay60=60 };
enum PayrollMode { PayrollOff=0, PayrollFilter=1, PayrollWeek=2 };
enum LotSizing { FixedLots=0, RiskPercent=1, BalanceStep=2 };
enum DrawdownUnit { PercentDD=0, MoneyDD=1 };
enum StopPoints { SL100=100, SL150=150, SL200=200, SL250=250, SL300=300, SL350=350, SL400=400, SL450=450, SL500=500 };
enum OverlapPoints { Overlap0=0, Overlap10=10, Overlap20=20, Overlap30=30, Overlap40=40, Overlap50=50, Overlap100=100, Overlap150=150, Overlap200=200 };
enum ReserveMode { ReserveOff=0, ReservePercent=1, ReserveCash=2 };
enum TradeSide { BothSides=0, BuyOnly=1, SellOnly=2 };


input group "======= News Filter Setup - READ FIRST ======="
input string InpNewsSetup1 = "Tools > Options > Expert > Allow WebRequest";
input string InpNewsSetup2 = "https://nfs.faireconomy.media";

input group "======= Community & Support ======="
input string InpWarn1 = "!! WARNING: Do NOT use MQL VPS !!";
input string InpWarn2 = "Use a fast and stable VPS! Disconnects lose trade management";
input string InpInfoBacktest = "";
input string InpInfoOwner = "This code is the property of NeoBull";
input string InpInfoDiscord = "Info on MQL5 seller profile";
input string InpBrokerInfo = "";
input string InpBrokerUltima = "https://ultgo.com/la-com/ENGLISH/Emrb2BOO";
input string InpBrokerPUStd = "https://puvip.co/la-partners/rlxgJ5YQ";
input string InpBrokerPUEcn = "https://puvip.co/la-partners/rO4PcskQ";

input group "======= Main Settings ======="
input int Zone1_ID = 2077;
input string Zone1_Tag = "Arasaka";

input group "============ Trailing ============"
input TrailMode InpTrailMode = TrailHigh;
input VirtualStopMode InpVSL = BrokerStop;

input group "========== Market Window =========="
input int InpCloseWindow = 15;
input OpenDelay InpOpenDelay = Delay15;
input bool InpCloseWeekend = false;

input group "======= News Filter ======="
input string InpNewsSetup3 = "Tools > Options > Expert > Allow WebRequest";
input string InpNewsSetup4 = "https://nfs.faireconomy.media";
input PayrollMode InpNFPWeek = PayrollFilter;
input bool InpYearEndBlock = true;
input bool InpNews_High = true;
input bool InpNews_Holidays = true;
input int Inp_GMT_Winter = 2;
input int Inp_GMT_Summer = 3;
input bool InpGMT_AutoDetect = true;
input bool InpNFP_CloseOpen = false;
input bool InpNFP_ClosePending = true;
input int InpNFP_Before = 30;
input int InpNFP_After = 30;

input group "======= Lot Settings ======="
input string InpRiskInfo = "";
input LotSizing InpLotMode = RiskPercent;
input double InpFixLot = 0.01;
input double InpRiskPct = 1.0;
input double InpDollarPer001 = 2500.0;
input bool InpUseEquity = false;
input bool InpCheckMargin = true;
input double InpMaxDailyDD = 0.0;
input DrawdownUnit InpMaxDDUnit = PercentDD;

input group "======= Trade Settings ======="
input StopPoints InpSLMode = SL200;
input int InpMaxOpenTrades = 5;
input OverlapPoints InpOverlap = Overlap0;
input double InpMaxLot = 0.0;
input ReserveMode InpPiggyMode = ReserveOff;
input double InpPiggyValue = 20.0;
input TradeSide InpTradeDir = BothSides;

input group "======= Session Filter ======="
input bool InpSess_Asia = true;
input bool InpSess_London = true;
input bool InpSess_Overlap = true;
input bool InpSess_NY = true;

input group "======= Info Panel ======="
input bool InpShowPanel = true;
input bool InpPanelTest = false;
input double InpPanelSize = 0.85;

input group "======= AR Selection ======="
input bool InpAR01N = true;
input bool InpAR02E = true;
input bool InpAR03O = true;
input bool InpAR04B = true;
input bool InpAR05U = true;
input bool InpAR06L = true;
input bool InpAR07L = true;
input bool InpAR08S = true;
input bool InpAR09W = true;
input bool InpAR10I = true;
input bool InpAR11S = true;
input bool InpAR12S = true;
input bool InpAR13A = true;
input bool InpAR14R = true;
input bool InpAR15A = true;
input bool InpAR16S = true;
input bool InpAR17A = true;
input bool InpAR18K = true;
input bool InpAR19A = true;

const datetime holidays[]={
   D'2023.01.02 00:00', D'2023.01.16 00:00', D'2023.02.20 00:00', D'2023.04.07 00:00',
   D'2023.05.29 00:00', D'2023.06.19 00:00', D'2023.07.04 00:00', D'2023.09.04 00:00',
   D'2023.10.09 00:00', D'2023.11.10 00:00', D'2023.11.23 00:00', D'2023.12.25 00:00',
   D'2024.01.01 00:00', D'2024.01.15 00:00', D'2024.02.19 00:00', D'2024.03.29 00:00',
   D'2024.05.27 00:00', D'2024.06.19 00:00', D'2024.07.04 00:00', D'2024.09.02 00:00',
   D'2024.10.14 00:00', D'2024.11.11 00:00', D'2024.11.28 00:00', D'2024.12.25 00:00',
   D'2025.01.01 00:00', D'2025.01.09 00:00', D'2025.01.20 00:00', D'2025.02.17 00:00',
   D'2025.04.18 00:00', D'2025.05.26 00:00', D'2025.06.19 00:00', D'2025.07.04 00:00',
   D'2025.09.01 00:00', D'2025.10.13 00:00', D'2025.11.11 00:00', D'2025.11.27 00:00',
   D'2025.12.25 00:00', D'2026.01.01 00:00', D'2026.01.19 00:00', D'2026.02.16 00:00',
   D'2026.04.03 00:00', D'2026.05.25 00:00', D'2026.06.19 00:00', D'2026.07.03 00:00',
   D'2026.09.07 00:00', D'2026.10.12 00:00', D'2026.11.11 00:00', D'2026.11.26 00:00',
   D'2026.12.25 00:00', D'2027.01.01 00:00', D'2027.01.18 00:00', D'2027.02.15 00:00',
   D'2027.03.26 00:00', D'2027.05.31 00:00', D'2027.06.18 00:00', D'2027.07.05 00:00',
   D'2027.09.06 00:00', D'2027.10.11 00:00', D'2027.11.11 00:00', D'2027.11.25 00:00',
   D'2027.12.24 00:00', D'2027.12.31 00:00'
};
const datetime releasesNY[]={
   D'2023.01.06 08:30', D'2023.01.12 08:30', D'2023.01.18 08:30', D'2023.02.01 14:00',
   D'2023.02.03 08:30', D'2023.02.14 08:30', D'2023.02.16 08:30', D'2023.03.10 08:30',
   D'2023.03.14 08:30', D'2023.03.15 08:30', D'2023.03.22 14:00', D'2023.04.07 08:30',
   D'2023.04.12 08:30', D'2023.04.13 08:30', D'2023.05.03 14:00', D'2023.05.05 08:30',
   D'2023.05.10 08:30', D'2023.05.11 08:30', D'2023.06.02 08:30', D'2023.06.13 08:30',
   D'2023.06.14 08:30', D'2023.06.14 14:00', D'2023.07.07 08:30', D'2023.07.12 08:30',
   D'2023.07.13 08:30', D'2023.07.26 14:00', D'2023.08.04 08:30', D'2023.08.10 08:30',
   D'2023.08.11 08:30', D'2023.09.01 08:30', D'2023.09.13 08:30', D'2023.09.14 08:30',
   D'2023.09.20 14:00', D'2023.10.06 08:30', D'2023.10.11 08:30', D'2023.10.12 08:30',
   D'2023.11.01 14:00', D'2023.11.03 08:30', D'2023.11.14 08:30', D'2023.11.15 08:30',
   D'2023.12.08 08:30', D'2023.12.12 08:30', D'2023.12.13 08:30', D'2023.12.13 14:00',
   D'2024.01.05 08:30', D'2024.01.11 08:30', D'2024.01.12 08:30', D'2024.01.31 14:00',
   D'2024.02.02 08:30', D'2024.02.13 08:30', D'2024.02.16 08:30', D'2024.03.08 08:30',
   D'2024.03.12 08:30', D'2024.03.14 08:30', D'2024.03.20 14:00', D'2024.04.05 08:30',
   D'2024.04.10 08:30', D'2024.04.11 08:30', D'2024.05.01 14:00', D'2024.05.03 08:30',
   D'2024.05.14 08:30', D'2024.05.15 08:30', D'2024.06.07 08:30', D'2024.06.12 08:30',
   D'2024.06.12 14:00', D'2024.06.13 08:30', D'2024.07.05 08:30', D'2024.07.11 08:30',
   D'2024.07.12 08:30', D'2024.07.31 14:00', D'2024.08.02 08:30', D'2024.08.13 08:30',
   D'2024.08.14 08:30', D'2024.09.06 08:30', D'2024.09.11 08:30', D'2024.09.12 08:30',
   D'2024.09.18 14:00', D'2024.10.04 08:30', D'2024.10.10 08:30', D'2024.10.11 08:30',
   D'2024.11.01 08:30', D'2024.11.07 14:00', D'2024.11.13 08:30', D'2024.11.14 08:30',
   D'2024.12.06 08:30', D'2024.12.11 08:30', D'2024.12.12 08:30', D'2024.12.18 14:00',
   D'2025.01.10 08:30', D'2025.01.14 08:30', D'2025.01.15 08:30', D'2025.01.29 14:00',
   D'2025.02.07 08:30', D'2025.02.12 08:30', D'2025.02.13 08:30', D'2025.03.07 08:30',
   D'2025.03.12 08:30', D'2025.03.13 08:30', D'2025.03.19 14:00', D'2025.04.04 08:30',
   D'2025.04.10 08:30', D'2025.04.11 08:30', D'2025.05.02 08:30', D'2025.05.07 14:00',
   D'2025.05.13 08:30', D'2025.05.15 08:30', D'2025.06.06 08:30', D'2025.06.11 08:30',
   D'2025.06.12 08:30', D'2025.06.18 14:00', D'2025.07.03 08:30', D'2025.07.15 08:30',
   D'2025.07.16 08:30', D'2025.07.30 14:00', D'2025.08.01 08:30', D'2025.08.12 08:30',
   D'2025.08.14 08:30', D'2025.09.05 08:30', D'2025.09.10 08:30', D'2025.09.11 08:30',
   D'2025.09.17 14:00', D'2025.10.24 08:30', D'2025.10.29 14:00', D'2025.11.20 08:30',
   D'2025.11.25 08:30', D'2025.12.10 14:00', D'2025.12.16 08:30', D'2025.12.18 08:30',
   D'2026.01.09 08:30', D'2026.01.13 08:30', D'2026.01.14 08:30', D'2026.01.28 14:00',
   D'2026.01.30 08:30', D'2026.02.11 08:30', D'2026.02.13 08:30', D'2026.02.27 08:30',
   D'2026.03.06 08:30', D'2026.03.11 08:30', D'2026.03.18 08:30', D'2026.03.18 14:00',
   D'2026.04.03 08:30', D'2026.04.10 08:30', D'2026.04.14 08:30', D'2026.04.29 14:00',
   D'2026.05.08 08:30', D'2026.05.12 08:30', D'2026.05.13 08:30', D'2026.06.05 08:30',
   D'2026.06.10 08:30', D'2026.06.11 08:30', D'2026.06.17 14:00', D'2026.07.02 08:30',
   D'2026.07.14 08:30', D'2026.07.15 08:30', D'2026.07.29 14:00', D'2026.08.07 08:30',
   D'2026.08.12 08:30', D'2026.08.13 08:30', D'2026.09.04 08:30', D'2026.09.10 08:30',
   D'2026.09.11 08:30', D'2026.09.16 14:00', D'2026.10.02 08:30', D'2026.10.14 08:30',
   D'2026.10.15 08:30', D'2026.10.28 14:00', D'2026.11.06 08:30', D'2026.11.10 08:30',
   D'2026.11.13 08:30', D'2026.12.04 08:30', D'2026.12.09 14:00', D'2026.12.10 08:30',
   D'2026.12.15 08:30', D'2027.01.08 08:30', D'2027.01.13 08:30', D'2027.01.14 08:30',
   D'2027.01.27 14:00', D'2027.02.05 08:30', D'2027.02.11 08:30', D'2027.02.12 08:30',
   D'2027.03.05 08:30', D'2027.03.10 08:30', D'2027.03.12 08:30', D'2027.03.17 14:00',
   D'2027.04.02 08:30', D'2027.04.13 08:30', D'2027.04.14 08:30', D'2027.04.28 14:00',
   D'2027.05.07 08:30', D'2027.05.12 08:30', D'2027.05.13 08:30', D'2027.06.04 08:30',
   D'2027.06.09 14:00', D'2027.06.10 08:30', D'2027.06.11 08:30', D'2027.07.02 08:30',
   D'2027.07.14 08:30', D'2027.07.15 08:30', D'2027.07.28 14:00', D'2027.08.06 08:30',
   D'2027.08.10 08:30', D'2027.08.11 08:30', D'2027.09.03 08:30', D'2027.09.10 08:30',
   D'2027.09.14 08:30', D'2027.09.15 14:00', D'2027.10.08 08:30', D'2027.10.14 08:30',
   D'2027.10.15 08:30', D'2027.10.27 14:00', D'2027.11.05 08:30', D'2027.11.10 08:30',
   D'2027.11.12 08:30', D'2027.12.03 08:30', D'2027.12.08 14:00', D'2027.12.10 08:30',
   D'2027.12.15 08:30'
};


struct SwingSetup
{
   ENUM_TIMEFRAMES timeframe;
   int refresh, older, newer, depth, levels, spacing, lifetimeHours;
   int clearance, buyOffset, sellOffset, referenceGold, target, trail;
};
const SwingSetup swings[9]={
   {PERIOD_H1, 5, 26, 24, 140, 5, 55, 20, 120, -105, -130, 2400, 800, 145},
   {PERIOD_H1, 15, 25, 23, 145, 5, 90, 60, 10, -55, -140, 2600, 1450, 158},
   {PERIOD_H1, 15, 26, 20, 235, 5, 5, 55, 80, -140, -170, 2800, 1200, 170},
   {PERIOD_H1, 15, 7, 5, 200, 3, 5, 15, 40, -130, -125, 1900, 1350, 115},
   {PERIOD_H1, 15, 30, 19, 110, 3, 55, 30, 160, -115, -105, 2600, 900, 158},
   {PERIOD_D1, 60, 7, 2, 20, 1, 980, 432, 250, -112, -104, 2000, 3300, 121},
   {PERIOD_D1, 15, 24, 3, 105, 5, 30, 35, 45, -260, -150, 2000, 1450, 121},
   {PERIOD_D1, 60, 15, 3, 230, 1, 480, 480, 550, -170, -70, 2000, 4100, 121},
   {PERIOD_H4, 60, 12, 8, 90, 2, 130, 192, 1050, -35, -90, 1600, 4900, 97}
};
const bool selected[19]={InpAR01N,InpAR02E,InpAR03O,InpAR04B,InpAR05U,InpAR06L,
   InpAR07L,InpAR08S,InpAR09W,InpAR10I,InpAR11S,InpAR12S,InpAR13A,InpAR14R,
   InpAR15A,InpAR16S,InpAR17A,InpAR18K,InpAR19A};
struct Level
{
   int leg;
   bool buy;
   double price;
   datetime expires;
   ulong ticket;
};
Level book[];
CTrade trade;
MqlTick quote;
double unit,dayOpen,dayBalance,initialBalance;
datetime day,bar5,refresh[19],channelEpoch[8],lastPanel;
bool resetDay,ddHit,closeWindow,panelReady;
struct ExitState { ulong ticket; double target,requested; bool armed; };
ExitState exits[];
datetime lastLotCheck;
datetime dailyBreakout;
string banner;
int dayKey(datetime t){return (int)(t/86400);}
double price(double x){return NormalizeDouble(x,_Digits);}
bool owned(long magic){return magic>Zone1_ID && magic<=Zone1_ID+19;}
int preset(int leg){if(leg==10) return 6; if(leg>=11) return 0; return leg-1;}

double lots()
{
   double funds=AccountInfoDouble(InpUseEquity?ACCOUNT_EQUITY:ACCOUNT_BALANCE);
   if(InpPiggyMode==ReservePercent)funds-=AccountInfoDouble(ACCOUNT_BALANCE)*MathMax(InpPiggyValue,0.0)/100.0;
   if(InpPiggyMode==ReserveCash)funds-=MathMax(InpPiggyValue,0.0);
   if(funds<=0)return 0;
   double size=InpFixLot;
   if(InpLotMode==RiskPercent)
   {
      double loss;
      if(!OrderCalcProfit(ORDER_TYPE_BUY,_Symbol,1,quote.ask,quote.ask-InpSLMode*unit,loss) || loss==0) return 0;
      size=funds*InpRiskPct/(100*MathAbs(loss));
   }
   if(InpLotMode==BalanceStep) size=InpDollarPer001>0?funds*0.01/InpDollarPer001:0;
   double step=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);
   if(step<=0 || size<=0) return 0;
   size=MathMin(99.0,MathFloor(size/step+1e-8)*step);
   if(InpMaxLot>0) size=MathMin(size,InpMaxLot);
   return NormalizeDouble(MathMax(SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN),
      MathMin(SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX),size)),8);
}

void forget(int ix,bool cancel)
{
   ulong ticket=book[ix].ticket;
   if(cancel && ticket!=0 && OrderSelect(ticket) && !trade.OrderDelete(ticket)) return;
   ArrayRemove(book,ix,1);
}
void clearLevels(int leg=0)
{
   // At session close the terminal cancels live stop orders newest first.
   for(int j=OrdersTotal()-1;j>=0;j--)
   {
      ulong ticket=OrderGetTicket(j);
      if(ticket==0 || OrderGetString(ORDER_SYMBOL)!=_Symbol)continue;
      long magic=OrderGetInteger(ORDER_MAGIC);
      if(owned(magic) && (leg==0 || magic==Zone1_ID+leg))trade.OrderDelete(ticket);
   }
   for(int i=ArraySize(book)-1;i>=0;i--)
      if((leg==0 || leg==book[i].leg) && (!book[i].ticket || !OrderSelect(book[i].ticket)))
         forget(i,false);
}
void propose(int leg,bool buy,double level,datetime expiry,double gap)
{
   if((buy && InpTradeDir==SellOnly)||(!buy && InpTradeDir==BuyOnly))return;
   level=price(level);
   if(level<=0 || (buy?level<=quote.ask:level>=quote.bid))return;
   // A fill can slip a few ticks from the requested level. The same occupied
   // breakout must not immediately create a second stop at that level.
   for(int j=PositionsTotal()-1;j>=0;j--)
   {
      if(PositionGetTicket(j)==0 || PositionGetInteger(POSITION_MAGIC)!=Zone1_ID+leg ||
         PositionGetString(POSITION_SYMBOL)!=_Symbol)continue;
      bool longSide=PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY;
      if(longSide==buy && MathAbs(PositionGetDouble(POSITION_PRICE_OPEN)-level)<=MathMax(gap,unit))return;
   }
   int n=ArraySize(book);
   for(int i=0;i<n;i++)
      if(book[i].leg==leg && book[i].buy==buy && MathAbs(book[i].price-level)<MathMax(unit/2,gap))return;
   if(n>=200 || ArrayResize(book,n+1)!=n+1)return;
   book[n].leg=leg;book[n].buy=buy;book[n].price=level;book[n].expires=expiry;book[n].ticket=0;
}

void swingLevels(int leg,datetime now)
{
   SwingSetup s=swings[leg-1];
   double scale=dayOpen/s.referenceGold;
   MqlRates bars[];ArraySetAsSeries(bars,true);
   int n=CopyRates(_Symbol,s.timeframe,0,s.depth+s.older+1,bars);
   if(n<=s.newer+s.older)return;
   int foundBuy=0,foundSell=0;
   double top=bars[0].high,bottom=bars[0].low;
   for(int i=1;i<=s.depth && i+s.older<n;i++)
   {
      double hi=bars[i].high,lo=bars[i].low;
      bool highPoint=i>s.newer && hi>=top && hi>quote.ask+s.clearance*unit*scale;
      bool lowPoint=i>s.newer && lo<=bottom && lo<quote.bid-s.clearance*unit*scale;
      top=MathMax(top,hi);bottom=MathMin(bottom,lo);
      for(int j=i+1;j<=i+s.older && (highPoint||lowPoint);j++)
      {
         if(bars[j].high>hi)highPoint=false;
         if(bars[j].low<lo)lowPoint=false;
      }
      if(highPoint && foundBuy==0)
      {
         propose(leg,true,hi+MathRound(s.buyOffset*scale)*unit,now+s.lifetimeHours*3600,s.spacing*unit);
         foundBuy++;
      }
      if(lowPoint && foundSell==0)
      {
         propose(leg,false,lo-MathRound(s.sellOffset*scale)*unit,now+s.lifetimeHours*3600,s.spacing*unit);
         foundSell++;
      }
   }
}

// AR10 arms yesterday's extremes after 01:05, with one quarter of the current spread.
void dailyLevels(datetime now)
{
   if(dailyBreakout==day || now-day<3900)return;
   double hi=iHigh(_Symbol,PERIOD_D1,1),lo=iLow(_Symbol,PERIOD_D1,1);
   if(hi-lo<5)return;
   double pad=(quote.ask-quote.bid)*0.25;
   double buy=price(hi+pad),sell=price(lo-pad);
   if(iHigh(_Symbol,PERIOD_D1,0)<buy-2*_Point)propose(10,true,buy,day+86400,unit);
   if(iLow(_Symbol,PERIOD_D1,0)>sell+2*_Point)propose(10,false,sell,day+86400,unit);
   dailyBreakout=day;
}
void hourlyLevels(datetime now)
{
   MqlRates bars[];ArraySetAsSeries(bars,true);
   int n=CopyRates(_Symbol,PERIOD_H1,0,170,bars);
   if(n<53)return;
   double scale=dayOpen/2400,top=bars[0].high,bot=bars[0].low;
   for(int i=1;i<=140 && i+26<n;i++)
   {
      bool hi=i>=25 && bars[i].high>=top && bars[i].high>quote.ask+120*scale*unit;
      bool lo=i>=25 && bars[i].low<=bot && bars[i].low<quote.bid-120*scale*unit;
      top=MathMax(top,bars[i].high);bot=MathMin(bot,bars[i].low);
      for(int j=i+1;j<=i+26 && (hi||lo);j++)
      {if(bars[j].high>bars[i].high)hi=false;if(bars[j].low<bars[i].low)lo=false;}
      if(hi)propose(11,true,bars[i].high-110*unit,now+20*3600,55*unit);
      if(lo)propose(11,false,bars[i].low+140*unit,now+20*3600,55*unit);
   }
}
// Channel signals survive the daily broker-order cleanup. Re-arm a surviving
// signal with its original deadline while a newer calculation may renew the cache.
struct ChannelSignal { double level; datetime expires,checked; };
ChannelSignal channelSignal[8][2];
void restoreChannel(int leg,int side,datetime now)
{
   int k=leg-12;
   double level=channelSignal[k][side].level;
   if(level<=0)return;
   datetime since=channelSignal[k][side].checked;
   int shift=iBarShift(_Symbol,PERIOD_M1,since);
   bool buy=(side==0);
   int ix=shift<0?-1:(buy?iHighest(_Symbol,PERIOD_M1,MODE_HIGH,shift+1,0):
                            iLowest(_Symbol,PERIOD_M1,MODE_LOW,shift+1,0));
   if(now>=channelSignal[k][side].expires ||
      (ix>=0 && (buy?iHigh(_Symbol,PERIOD_M1,ix)>=level:iLow(_Symbol,PERIOD_M1,ix)<=level)))
      channelSignal[k][side].level=0;
   else
   {
      channelSignal[k][side].checked=now-now%60;
      propose(leg,buy,level,channelSignal[k][side].expires,unit);
   }
}
void newChannel(int leg,int side,double level,datetime now,int lifetime)
{
   int k=leg-12;
   propose(leg,side==0,level,now+lifetime,unit);
   channelSignal[k][side].level=level;channelSignal[k][side].expires=now+lifetime;
   channelSignal[k][side].checked=now;
}

void channelLevels(int leg,datetime now)
{
   const int lookback[8]={1544,1529,1559,514,519,769,308,153};
   const int valid[8]={900000,600000,600000,600000,300000,300000,600000,45000};
   const double distance[8]={0.310,0.309,0.312,0.306,0.205,0.207,0.311,0.206};
   int k=leg-12,period=(k==6?7200:14400);
   restoreChannel(leg,0,now);restoreChannel(leg,1,now);
   datetime epoch=now-now%period;
   if(channelEpoch[k]==epoch)return;
   int start=iBarShift(_Symbol,PERIOD_M15,epoch)+1;
   if(start<1 || iBars(_Symbol,PERIOD_M15)<lookback[k]+start)return;
   channelEpoch[k]=epoch;
   int h=iHighest(_Symbol,PERIOD_M15,MODE_HIGH,lookback[k],start);
   int l=iLowest(_Symbol,PERIOD_M15,MODE_LOW,lookback[k],start);
   if(h<0||l<0)return;
   double hi=iHigh(_Symbol,PERIOD_M15,h),lo=iLow(_Symbol,PERIOD_M15,l);
   // The additional regime gates for AR13–15 are still under verification.
   if(hi>=quote.ask*(1+distance[k]/100))newChannel(leg,0,hi,now,valid[k]);
   if(lo<=quote.bid*(1-distance[k]/100))newChannel(leg,1,lo,now,valid[k]);
}

bool permitted(datetime now,MqlDateTime &tm)
{
   if(InpYearEndBlock && ((tm.mon==12 && tm.day>=22)||(tm.mon==1 && tm.day<=16)))return false;

   int winterShift=(tm.mon<4 || tm.mon>10)?1:0;
   int hour=(24+tm.hour-winterShift)%24;
   if(hour<10)return InpSess_Asia;
   if(hour<15)return InpSess_London;
   if(hour<19)return InpSess_Overlap;
   return InpSess_NY;
}
int trackTarget(ulong ticket,bool buy,double entry)
{
   int n=ArraySize(exits);
   for(int i=0;i<n;i++)if(exits[i].ticket==ticket)return i;
   int ix=buy?iLowest(_Symbol,PERIOD_H1,MODE_LOW,24,1):iHighest(_Symbol,PERIOD_H1,MODE_HIGH,24,1);
   if(ix<0 || ArrayResize(exits,n+1)!=n+1)return -1;
   double excursion=buy?entry-iLow(_Symbol,PERIOD_H1,ix):iHigh(_Symbol,PERIOD_H1,ix)-entry;
   exits[n].ticket=ticket;exits[n].armed=false;
   exits[n].requested=HistoryOrderSelect(ticket)?HistoryOrderGetDouble(ticket,ORDER_PRICE_OPEN):entry;
   if(exits[n].requested<=0)exits[n].requested=entry;
   exits[n].target=price(entry+(buy?1:-1)*0.25*MathMax(100*_Point,excursion));
   if(panelReady || MQLInfoInteger(MQL_VISUAL_MODE))
   {
      string name="vtp_"+IntegerToString((long)ticket);
      if(ObjectCreate(0,name,OBJ_HLINE,0,0,exits[n].target))
      {
         ObjectSetInteger(0,name,OBJPROP_COLOR,clrYellow);
         ObjectSetInteger(0,name,OBJPROP_STYLE,STYLE_SOLID);
         ObjectSetInteger(0,name,OBJPROP_WIDTH,1);
         ObjectSetInteger(0,name,OBJPROP_BACK,true);
      }
   }
   return n;
}
bool dstNY(datetime d)
{
   MqlDateTime tm;TimeToStruct(d,tm);
   if(tm.mon<3||tm.mon>11)return false;
   if(tm.mon>3&&tm.mon<11)return true;
   int sunday=tm.day-tm.day_of_week;
   return tm.mon==3?sunday>=8:sunday<1;
}
datetime nextNewsCheck;
bool newsPaused,weekPaused;
void checkCalendar(datetime now)
{
   if(now<nextNewsCheck)return;
   nextNewsCheck=now-now%60+60;
   bool was=newsPaused;
   newsPaused=false;weekPaused=false;
   MqlDateTime tm;TimeToStruct(now,tm);
   // The default broker clock is seven hours ahead of New York on test dates.
   int offset=(dstNY(now)?(Inp_GMT_Summer+4):(Inp_GMT_Winter+5))*3600;
   if(InpNews_Holidays)
      for(int i=ArrayBsearch(holidays,day);i>=0 && i<ArraySize(holidays) && holidays[i]==day;i++)
         {newsPaused=true;break;}
   if(InpNews_High && !newsPaused)
   {
      datetime local=now-offset;
      int j=ArrayBsearch(releasesNY,local);
      for(int i=MathMax(j-1,0);i<=MathMin(j+1,ArraySize(releasesNY)-1);i++)
         if(local>=releasesNY[i]-InpNFP_Before*60 && local<=releasesNY[i]+InpNFP_After*60)
         {newsPaused=true;break;}
   }
   if(InpNFPWeek!=PayrollOff && tm.day_of_week>=1 && tm.day_of_week<=5)
   {
      MqlDateTime friday;TimeToStruct(day+(5-tm.day_of_week)*86400,friday);
      weekPaused=(friday.day<=7);
   }
   if(was!=newsPaused)
   {
      banner=newsPaused?"News filter activated":"News filter deactivated";
      if(newsPaused && InpNFP_ClosePending)clearLevels();
   }
}


void managePositions(datetime now,int &buys,int &sells)
{
   buys=0;sells=0;
   int total=PositionsTotal();
   if(total==0)return;
   // Native management visits AR1 through AR19, buys before sells within a leg.
   // For equal keys preserve the terminal's reverse position iteration order.
   ulong tickets[];int keys[];
   ArrayResize(tickets,total);ArrayResize(keys,total);
   int count=0;
   for(int i=total-1;i>=0;i--)
   {
      ulong ticket=PositionGetTicket(i);
      long magic=PositionGetInteger(POSITION_MAGIC);
      if(ticket==0 || !owned(magic) || PositionGetString(POSITION_SYMBOL)!=_Symbol)continue;
      int key=(int)(magic-Zone1_ID)*2+(int)PositionGetInteger(POSITION_TYPE);
      int j=count++;
      while(j>0 && keys[j-1]>key){keys[j]=keys[j-1];tickets[j]=tickets[j-1];j--;}
      keys[j]=key;tickets[j]=ticket;
   }
   for(int i=0;i<count;i++)
   {
      ulong ticket=tickets[i];
      if(!PositionSelectByTicket(ticket))continue;
      long magic=PositionGetInteger(POSITION_MAGIC);
      bool buy=PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY;
      if(buy)buys++;else sells++;

      if(ddHit || (newsPaused && InpNFP_CloseOpen) || (closeWindow && InpCloseWeekend && dayKey(now)%7==1))
      {trade.PositionClose(ticket);continue;}
      double open=PositionGetDouble(POSITION_PRICE_OPEN),sl=PositionGetDouble(POSITION_SL),tp=PositionGetDouble(POSITION_TP);
      int leg=(int)(magic-Zone1_ID);
      SwingSetup s=swings[preset(leg)];
      double side=buy?1:-1,market=buy?quote.bid:quote.ask;
      double scale=dayOpen/s.referenceGold;
      double trail=s.trail*unit*(InpTrailMode==TrailHigh?(scale+MathMin(scale,1.2))/2:
                    InpTrailMode==TrailMiddle?MathMin(scale,1.2):scale);
      double arm=trail*(InpTrailMode==TrailMiddle?1.0:0.35);
      // The spread advances the trigger. The stop itself stays the original distance from market.
      double trigger=MathMax(unit,trail-(quote.ask-quote.bid));

      const double extra[9]={0.03,0.05,0.07,0.10,0.03,0.10,0.01,0.03,0.05};
      if(tp==0)tp=price(open+side*s.target*unit*scale*(1.0+extra[preset(leg)]));
      // The fixed 250-point trigger locks ten points before the moving trail runs.
      if(side*(market-open)>=250*_Point && (sl<=0 || side*(sl-open)<0))
      {
         double locked=price(open+side*10*_Point);
         if(trade.PositionModify(ticket,locked,tp))sl=locked;
      }
      // A fill beyond its stop-entry price can leave the original protective stop too far away.
      // Tighten from the actual fill and allow one spread for the opposite quote.
      double fillStop=price(open-side*(InpSLMode*unit+quote.ask-quote.bid));
      if(sl>0 && side*(fillStop-sl)>0 && side*(market-fillStop)>0)
         if(trade.PositionModify(ticket,fillStop,tp))sl=fillStop;
      int idx=trackTarget(ticket,buy,open);
      if(idx>=0)
      {
         double gap=side*(market-exits[idx].target);
         if(!exits[idx].armed){if(gap>=0)exits[idx].armed=true;}
         else if(gap<=0 && trade.PositionClose(ticket))continue;
      }
      double stop=price(market-side*arm);
      double reference=idx>=0?exits[idx].requested:open;
      // The buy branch rounds both eligibility prices to the symbol digits.
      if(buy)
      {
         if(market<=price(reference+trigger) || (sl>0 && market<=price(sl+_Point+arm+0.1*unit)))continue;
      }
      else if(reference-market<=trigger || (sl>0 && sl-market<=arm+_Point+0.1*unit))continue;
      if(stop>0 && (sl<=0 || side*(stop-sl)>0))trade.PositionModify(ticket,stop,tp);
   }
}
void reconcile(datetime now,int buys,int sells)
{
   int n=ArraySize(book);
   int index[];ArrayResize(index,n);
   for(int i=0;i<n;i++)
   {
      index[i]=i;
      double dist=MathAbs(book[i].price-(book[i].buy?quote.ask:quote.bid));
      for(int j=i;j>0;j--)
      {
         int prev=index[j-1];
         if(MathAbs(book[prev].price-(book[prev].buy?quote.ask:quote.bid))<=dist)break;
         index[j]=prev;index[j-1]=i;
      }
   }
   bool occupied[19][2];ArrayInitialize(occupied,false);
   // A filled leg keeps its place until the position closes; other legs can trade alongside it.
   for(int k=PositionsTotal()-1;k>=0;k--)
   {
      if(PositionGetTicket(k)==0 || PositionGetString(POSITION_SYMBOL)!=_Symbol)continue;
      long magic=PositionGetInteger(POSITION_MAGIC);
      if(owned(magic))occupied[(int)(magic-Zone1_ID)-1][(int)PositionGetInteger(POSITION_TYPE)]=true;
   }
   bool wanted[];ArrayResize(wanted,n);ArrayInitialize(wanted,false);
   for(int j=0;j<n;j++)
   {
      int i=index[j];
      if(occupied[book[i].leg-1][book[i].buy?0:1])continue;
      if(book[i].buy){if(buys>=InpMaxOpenTrades)continue;buys++;}
      else{if(sells>=InpMaxOpenTrades)continue;sells++;}
      // Two ARs can propose the same executable level. Keep its first owner.
      bool twin=false;
      for(int k=0;k<j;k++)
      {
         int prev=index[k];
         if(wanted[prev] && book[prev].buy==book[i].buy &&
            (book[prev].leg==book[i].leg || MathAbs(book[prev].price-book[i].price)<=MathMax(_Point/2,(int)InpOverlap*unit))){twin=true;break;}
      }
      if(twin){if(book[i].buy)buys--;else sells--;continue;}
      wanted[i]=true;
   }
   double volume=lots();
   if(volume<=0)return;
   for(int j=0;j<n;j++)
   {
      int i=index[j];if(!wanted[i]||book[i].ticket!=0)continue;
      bool buy=book[i].buy;
      double entry=book[i].price;
      if(buy?entry<=quote.ask:entry>=quote.bid)continue;
      // Replace the farthest resting order immediately before posting the nearer one.
      int remove=-1;double farthest=-1;
      for(int k=0;k<n;k++)
      {
         if(wanted[k] || book[k].buy!=buy || !book[k].ticket || !OrderSelect(book[k].ticket))continue;
         double distance=MathAbs(book[k].price-(buy?quote.ask:quote.bid));
         if(distance>farthest){farthest=distance;remove=k;}
      }
      if(remove>=0)
      {
         if(!trade.OrderDelete(book[remove].ticket))continue;
         book[remove].ticket=0;
      }
      double margin=0;
      if(InpCheckMargin && (!OrderCalcMargin(buy?ORDER_TYPE_BUY:ORDER_TYPE_SELL,_Symbol,volume,entry,margin) ||
         margin>AccountInfoDouble(ACCOUNT_MARGIN_FREE)))continue;
      double sl=price(entry+(buy?-1:1)*InpSLMode*unit);
      string comment=Zone1_Tag+" "+IntegerToString(book[i].leg)+(buy?" Buy":" Short");
      trade.SetExpertMagicNumber(Zone1_ID+book[i].leg);
      bool sent=buy?trade.BuyStop(volume,entry,_Symbol,sl,0,ORDER_TIME_GTC,0,comment):
                    trade.SellStop(volume,entry,_Symbol,sl,0,ORDER_TIME_GTC,0,comment);
      if(sent && trade.ResultOrder()!=0){book[i].ticket=trade.ResultOrder();banner="Pending book: "+comment+" placed at "+DoubleToString(entry,_Digits);}
   }
}


// A balance change can alter the risk lot before a resting stop fills.
// Replace orders in leg order, visiting the newest ticket of each leg first.
void recheckVolume(datetime now)
{
   datetime hour=now-now%3600;
   if(lastLotCheck==hour)return;
   lastLotCheck=hour;
   double size=lots();
   if(size<=0)return;
   for(int leg=1;leg<=19;leg++)
      for(int j=OrdersTotal()-1;j>=0;j--)
      {
         ulong old=OrderGetTicket(j);
         if(old==0 || OrderGetInteger(ORDER_MAGIC)!=Zone1_ID+leg || OrderGetString(ORDER_SYMBOL)!=_Symbol)continue;
         if(MathAbs(size-OrderGetDouble(ORDER_VOLUME_CURRENT))<1e-8)continue;
         for(int i=0;i<ArraySize(book);i++)
         {
            if(book[i].ticket!=old)continue;
            bool buy=book[i].buy;double px=book[i].price;
            double sl=OrderGetDouble(ORDER_SL),tp=OrderGetDouble(ORDER_TP);
            string text=OrderGetString(ORDER_COMMENT);
            if(!trade.OrderDelete(old))break;
            book[i].ticket=0;trade.SetExpertMagicNumber(Zone1_ID+leg);
            if(buy?trade.BuyStop(size,px,_Symbol,sl,tp,ORDER_TIME_GTC,0,text):
                   trade.SellStop(size,px,_Symbol,sl,tp,ORDER_TIME_GTC,0,text))
            {
               book[i].ticket=trade.ResultOrder();
               if(leg<=9)book[i].expires=now+swings[leg-1].lifetimeHours*3600;
            }
            break;
         }
      }
}

// One bitmap label holds the HUD. Coordinates below are measured on the 0.85 panel.
CCanvas hud;
bool dragging;
int panelX=10,panelY=20,dragX,dragY;
double uiScale;
const color accent=C'255,42,61',muted=C'183,184,198',bright=C'240,240,246',border=C'147,29,43';
int px(double v){return (int)MathRound(v*uiScale);}
void rect(int x,int y,int w,int h,color c)
{hud.FillRectangle(px(x),px(y),px(x+w-1),px(y+h-1),ColorToARGB(c));}
void stroke(int x1,int y1,int x2,int y2,color c)
{hud.Line(px(x1),px(y1),px(x2),px(y2),ColorToARGB(c));}
void txt(int x,int y,string s,int size,color c,string face="Bahnschrift",uint align=TA_LEFT)
{
   hud.FontSet(face,-(int)MathRound(size*7.5*uiScale));
   hud.TextOut(px(x),px(y),s,ColorToARGB(c),align|TA_TOP);
}
void card(int x,int y,int w,int h,int cut)
{
   for(int row=0;row<h;row++)
   {
      int left=MathMax(cut-h+row,0),right=MathMax(cut-row,0);
      int tint=MathMax(0,18-(int)(36.0*row/h));
      uint tone=0xff000000|((uint)(14+tint)<<16)|((uint)(14+tint/3)<<8)|(uint)(20+tint/2);
      hud.LineHorizontal(px(x+left),px(x+w-1-right),px(y+row),tone);
   }
   stroke(x,y,x+w-1-cut,y,border);stroke(x+w-1-cut,y,x+w-1,y+cut,border);
   stroke(x+w-1,y+cut,x+w-1,y+h-1,border);stroke(x+w-1,y+h-1,x+cut,y+h-1,border);
   stroke(x+cut,y+h-1,x,y+h-1-cut,border);stroke(x,y+h-1-cut,x,y,border);
}
void row(int x,int y,int right,string title,string value,int size=10)
{
   txt(x,y,title,11,muted);txt(right,y-1,value,size,bright,"Consolas",TA_RIGHT);
}
void badge(int x,int y,int width,string s,color c)
{rect(x,y,width,20,c);txt(x+width/2,y+4,s,9,clrBlack,"Bahnschrift SemiBold",TA_CENTER);}
void rails(int y,int filled)
{
   for(int i=0;i<5;i++)
   {
      int x=128+i*32;
      hud.Rectangle(px(x),px(y),px(x+28),px(y+12),ColorToARGB(C'58,62,78'));
      if(i<filled)rect(x+1,y+1,27,11,C'49,245,166');
   }
}
double dailyPnl[7],totalTradePnl,monthPnl,weekPnl;
long fillCount;
void updateStats()
{
   ArrayInitialize(dailyPnl,0);totalTradePnl=0;monthPnl=0;weekPnl=0;fillCount=0;
   datetime now=TimeCurrent();
   MqlDateTime today;TimeToStruct(now,today);
   datetime weekStart=now-now%86400-((today.day_of_week+6)%7)*86400;
   if(!HistorySelect(0,now))return;
   for(int i=0;i<HistoryDealsTotal();i++)
   {
      ulong id=HistoryDealGetTicket(i);
      if(!owned(HistoryDealGetInteger(id,DEAL_MAGIC))||HistoryDealGetString(id,DEAL_SYMBOL)!=_Symbol)continue;
      datetime ts=(datetime)HistoryDealGetInteger(id,DEAL_TIME);
      double pnl=HistoryDealGetDouble(id,DEAL_PROFIT)+HistoryDealGetDouble(id,DEAL_SWAP)+HistoryDealGetDouble(id,DEAL_COMMISSION);
      MqlDateTime dt;TimeToStruct(ts,dt);
      if(dt.year==today.year && dt.mon==today.mon)monthPnl+=pnl;
      if(ts>=weekStart)weekPnl+=pnl;
      int ago=dayKey(now)-dayKey(ts);if(ago>=0&&ago<7)dailyPnl[6-ago]+=pnl;
      totalTradePnl+=pnl;fillCount++;
   }
}
void chartProfit()
{
   double curve[8]={};double low=0,high=0;
   for(int i=0;i<7;i++){curve[i+1]=curve[i]+dailyPnl[i];low=MathMin(low,curve[i+1]);high=MathMax(high,curve[i+1]);}
   int ys[8];
   for(int i=0;i<8;i++)ys[i]=high>low?354-(int)(166*(curve[i]-low)/(high-low)):272;
   for(int i=0;i<7;i++)
   {
      int x=372+i*54;
      for(int j=0;j<54;j++){int y=ys[i]+(ys[i+1]-ys[i])*j/54;stroke(x+j,y,x+j,357,C'67,20,29');}
      stroke(x,ys[i],x+54,ys[i+1],accent);
   }
   hud.Rectangle(px(742),px(ys[7]-6),px(754),px(ys[7]+6),ColorToARGB(bright));
   txt(747,153,DoubleToString(curve[7],2),15,muted,"Consolas",TA_RIGHT);
   string names[]={"SUN","MON","TUE","WED","THU","FRI","SAT"};
   MqlDateTime tm;TimeToStruct(TimeCurrent(),tm);
   for(int i=0;i<7;i++)txt(372+i*54,369,names[(tm.day_of_week+i)%7],8,muted,"Consolas");
   txt(749,369,"NOW",8,muted,"Consolas",TA_RIGHT);
}
void drawPanel(int posBuy,int posSell)
{
   if(!panelReady)return;
   hud.Erase(ColorToARGB(C'9,10,14'));
   for(int y=0;y<629;y+=3)stroke(0,y,1087,y,C'15,13,18');
   for(int x=0;x<1088;x+=34)stroke(x,0,x,628,C'29,15,20');
   rect(15,15,39,600,accent);rect(65,15,343,56,accent);
   for(int y=0;y<56;y++)rect(408,15+y,MathMin(y+1,17),1,accent);
   for(int i=0;i<4;i++)txt(34,28+i*24,StringSubstr("アラサカ",i,1),13,clrBlack,"Yu Gothic UI",TA_CENTER);
   txt(94,18,"◈",42,clrBlack,"Yu Gothic UI",TA_CENTER);
   txt(124,20,"A R A S A K A",25,clrBlack,"Bahnschrift SemiBold");txt(125,53,"XAUUSD TACTICAL SYSTEM  ·  v1.20",9,clrBlack);
   hud.FontSet("Bahnschrift",-(int)MathRound(9*7.5*uiScale),0,2700);
   hud.TextOut(px(36),px(136),"TACTICAL TRADING DIVISION",ColorToARGB(clrBlack));
   hud.TextOut(px(36),px(501),"AR-SYS 0x2077",ColorToARGB(clrBlack));
   string tags[3];tags[0]=MQLInfoInteger(MQL_TESTER)?"TESTER":"LINK ONLINE";tags[1]=newsPaused?"NEWS BLOCK":"NEWS TABLE";
   MqlDateTime tm;TimeToStruct(TimeCurrent(),tm);tags[2]="SESSION · "+(tm.hour<10?"ASIA":tm.hour<15?"LONDON":tm.hour<19?"LDN+NY":"NEW YORK");
   int left=442;for(int i=0;i<3;i++){int w=(i==0?57:i==1?82:101);hud.Rectangle(px(left),px(19),px(left+w),px(45),ColorToARGB(muted));txt(left+6,26,"▪ "+tags[i],10,muted);left+=w+8;}
   for(int x=442;x<878;x+=18)for(int v=0;v<9;v++)stroke(x+v,69,x+v+8,61,accent);
   txt(1074,17,TimeToString(TimeCurrent(),TIME_SECONDS),21,bright,"Consolas",TA_RIGHT);
   txt(1074,50,"GMT+"+IntegerToString(dstNY(TimeCurrent())?Inp_GMT_Summer:Inp_GMT_Winter)+"        SERVER TIME",9,muted,"Bahnschrift",TA_RIGHT);
   int active=0;for(int i=0;i<19;i++)if(selected[i])active++;
   string keys[]={"RISK","LOT SIZE","STOP LOSS","TRAIL","MAX OPEN","AR ACTIVE"};
   string vals[6];vals[0]=DoubleToString(InpRiskPct,2)+" %";vals[1]=DoubleToString(lots(),2);vals[2]=IntegerToString((int)InpSLMode)+" pts";
   vals[3]=InpTrailMode==TrailHigh?"DYN MID":InpTrailMode==TrailMiddle?"DYN LOW":"DYN HIGH";vals[4]=IntegerToString(InpMaxOpenTrades)+" / side";vals[5]=IntegerToString(active)+" / 19";
   for(int i=0;i<6;i++){int x=64+i*169;card(x,82,163,55,11);txt(x+14,89,keys[i],9,muted);txt(x+14,106,vals[i],17,i==3?accent:bright,"Consolas");}
   card(65,146,281,450,16);card(355,146,410,253,16);card(355,410,410,186,16);
   card(775,146,298,160,16);card(775,316,298,157,16);card(775,479,298,117,16);
   txt(82,157,"01 // ACCOUNT",11,accent);txt(312,158,"口座",9,muted,"Yu Gothic UI");
   row(82,188,328,"Balance",DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE),2),15);
   row(82,217,328,"Equity",DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY),2),15);
   row(82,246,328,"Open P/L",DoubleToString(AccountInfoDouble(ACCOUNT_PROFIT),2),15);
   stroke(82,274,328,274,border);row(82,285,328,"Total",DoubleToString(totalTradePnl,2));row(82,308,328,"Monthly",DoubleToString(monthPnl,2));row(82,332,328,"Weekly",DoubleToString(weekPnl,2));
   stroke(82,357,328,357,border);txt(82,368,"02 // EXPOSURE",11,accent);row(82,397,328,"BUY",IntegerToString(posBuy)+"/"+IntegerToString(InpMaxOpenTrades));
   row(82,424,328,"SELL",IntegerToString(posSell)+"/"+IntegerToString(InpMaxOpenTrades));rails(399,posBuy);rails(426,posSell);
   row(82,458,328,"Pending book",IntegerToString(ArraySize(book))+" levels");row(82,482,328,"Real pendings",IntegerToString(OrdersTotal()));row(82,506,328,"Free margin",DoubleToString(AccountInfoDouble(ACCOUNT_MARGIN_FREE),2));
   txt(372,157,"03 // PROFIT - 7D",11,accent);txt(463,158,"利益",9,muted,"Yu Gothic UI");chartProfit();
   txt(372,421,"04 // EXECUTION",11,accent);txt(505,422,"執行",9,muted,"Yu Gothic UI");txt(643,422,"<100",9,clrSpringGreen,"Consolas");txt(686,422,"<300",9,clrOrange,"Consolas");txt(726,422,"300+",9,accent,"Consolas");
   string execRows[]={"ms","Send","Modify","Close"};for(int i=0;i<4;i++){txt(372,452+i*26,execRows[i],10,bright,"Consolas");txt(560,452+i*26,i==0?"LAST":"–",10,muted,"Consolas",TA_RIGHT);txt(662,452+i*26,i==0?"AVG":"–",10,muted,"Consolas",TA_RIGHT);txt(748,452+i*26,i==0?"N":"0",10,muted,"Consolas",TA_RIGHT);}
   txt(792,157,"05 // COST",11,accent);string cost[]={"Spread","Slip in","Slip out","Total cost"};
   for(int i=0;i<4;i++){txt(792,202+i*23,cost[i],10,bright,"Consolas");txt(1055,202+i*23,i==3?"0.00":"–",10,i==3?accent:muted,"Consolas",TA_RIGHT);}
   txt(880,183,"LAST           AVG              COST",9,muted,"Consolas");stroke(792,267,1056,267,border);
   txt(792,326,"06 // NEWS",11,accent);txt(1055,328,"TESTER",10,muted,"Bahnschrift",TA_RIGHT);txt(792,353,"built-in news table",11,muted);
   badge(792,422,36,"HIGH",InpNews_High?accent:muted);badge(832,422,34,"MED",muted);badge(870,422,33,"LOW",muted);
   badge(792,447,52,"HOLIDAY",InpNews_Holidays?clrSpringGreen:muted);badge(848,447,58,"NFP WEEK",accent);badge(911,447,56,"YEAR END",accent);
   txt(792,491,"07 // BROKER FILL",11,accent);txt(898,510,"<100      <300       300+",9,muted,"Consolas");txt(865,532,"LAST        AVG       MIN       MAX",9,muted,"Consolas");
   txt(792,549,"ms          –            –          –         –",10,muted,"Consolas");txt(792,576,"inactive in the tester (no real broker delay)",9,muted,"Consolas");
   rect(65,602,41,18,accent);txt(86,606,"LOG",9,clrBlack,"Consolas",TA_CENTER);txt(114,605,banner==""?"waiting for the first placement":banner,9,muted,"Consolas");
   txt(1056,605,"NEOBULL · neobull.swiss",9,muted,"Consolas",TA_RIGHT);hud.Update();
}
void createPanel()
{
   if(!InpShowPanel || (MQLInfoInteger(MQL_TESTER) && !InpPanelTest))return;
   uiScale=MathMax(0.35,MathMin(1.5,InpPanelSize))/0.85;
   panelReady=hud.CreateBitmapLabel(0,0,"ar_hud",panelX,panelY,px(1088),px(629),COLOR_FORMAT_ARGB_NORMALIZE);
   if(panelReady){ChartSetInteger(0,CHART_EVENT_MOUSE_MOVE,true);updateStats();drawPanel(0,0);}
}
void OnChartEvent(const int id,const long &lparam,const double &dparam,const string &sparam)
{
   if(!panelReady || id!=CHARTEVENT_MOUSE_MOVE)return;
   int x=(int)lparam,y=(int)dparam;
   if((StringToInteger(sparam)&1)==0){dragging=false;return;}
   if(!dragging)
   {
      if(x<panelX || x>panelX+px(1088) || y<panelY || y>panelY+px(65))return;
      dragX=x-panelX;dragY=y-panelY;dragging=true;
   }
   panelX=MathMax(0,x-dragX);panelY=MathMax(0,y-dragY);
   ObjectSetInteger(0,"ar_hud",OBJPROP_XDISTANCE,panelX);ObjectSetInteger(0,"ar_hud",OBJPROP_YDISTANCE,panelY);ChartRedraw();
}


int OnInit()
{
   unit=_Point;
   if(_Digits==3||_Digits==5)unit*=10;
   if(SymbolInfoInteger(_Symbol,SYMBOL_TRADE_CALC_MODE)==5)unit=_Point/10;
   if(unit<=0 || InpSLMode<=0)return INIT_PARAMETERS_INCORRECT;
   trade.SetAsyncMode(false);trade.SetTypeFillingBySymbol(_Symbol);trade.LogLevel(LOG_LEVEL_ERRORS);
   initialBalance=AccountInfoDouble(ACCOUNT_BALANCE);dayBalance=initialBalance;
   SymbolInfoTick(_Symbol,quote);createPanel();return INIT_SUCCEEDED;
}
void OnTick()
{
   if(!SymbolInfoTick(_Symbol,quote))return;
   datetime now=quote.time,d=now-now%86400;
   MqlDateTime tm;TimeToStruct(now,tm);
   if(d!=day)
   {
      day=d;
      // At the session's first quote the D1 series can still end on yesterday.
      int previous=iTime(_Symbol,PERIOD_D1,0)<day ? 0 : 1;
      dayOpen=iOpen(_Symbol,PERIOD_D1,previous);dayBalance=AccountInfoDouble(ACCOUNT_BALANCE);
      resetDay=true;ddHit=false;closeWindow=false;
      ArrayInitialize(refresh,0);
   }
   double dd=dayBalance-AccountInfoDouble(ACCOUNT_EQUITY);
   if(InpMaxDailyDD>0 && dd>=(InpMaxDDUnit==PercentDD?dayBalance*InpMaxDailyDD/100:InpMaxDailyDD))ddHit=true;
   datetime start,end;int closeSecond=86400;
   if(SymbolInfoSessionTrade(_Symbol,(ENUM_DAY_OF_WEEK)tm.day_of_week,0,start,end) && end>0)
      closeSecond=(int)end;
   checkCalendar(now);
   bool closing=now-day>=closeSecond-InpCloseWindow*60;
   if((closing && !closeWindow)||ddHit)clearLevels();
   closeWindow=closing;
   int buys,sells;managePositions(now,buys,sells);
   if(panelReady && now>=lastPanel+60){lastPanel=now-now%60;updateStats();drawPanel(buys,sells);}
   if(closeWindow || ddHit || newsPaused || weekPaused || !permitted(now,tm) || now-day<(int)InpOpenDelay*60)return;
   // An event window can end between five-minute bars. Evaluate on its first eligible tick.
   datetime bucket=now-now%300;
   if(bar5==bucket)return;
   bar5=bucket;
   if(resetDay){clearLevels();resetDay=false;}
   // Reclaim expired channel slots in registration order before restoring cached levels.
   for(int i=0;i<ArraySize(book);)
   {
      if(book[i].leg>=12 && book[i].expires<=now)
      {
         int before=ArraySize(book);forget(i,true);
         if(ArraySize(book)<before)continue;
      }
      i++;
   }
   for(int i=ArraySize(book)-1;i>=0;i--)
   {
      if(book[i].ticket && !OrderSelect(book[i].ticket))forget(i,false);
      else if(book[i].ticket && book[i].leg<=9 &&
              (datetime)OrderGetInteger(ORDER_TIME_SETUP)+swings[book[i].leg-1].lifetimeHours*3600<=now)
         forget(i,true);
      else if(!book[i].ticket && (book[i].buy?book[i].price<=quote.ask:book[i].price>=quote.bid))forget(i,false);
   }
   recheckVolume(now);
   for(int i=0;i<19;i++)
   {
      if(!selected[i])continue;
      int leg=i+1,seconds=(leg<=9?swings[i].refresh:5)*60;
      datetime epoch=now-now%seconds;
      if(refresh[i]==epoch)continue;
      refresh[i]=epoch;
      if(leg<=9)swingLevels(leg,now);
      else if(leg==10)dailyLevels(now);
      else if(leg==11)hourlyLevels(now);
      else channelLevels(leg,now);
   }
   // During a refresh an expiring stop can still suppress a duplicate swing.
   // Release the old order before choosing which remaining levels to place.
   for(int i=ArraySize(book)-1;i>=0;i--)
      if(book[i].expires<=now)forget(i,true);
   reconcile(now,buys,sells);
}
void OnTradeTransaction(const MqlTradeTransaction &tx,const MqlTradeRequest &request,const MqlTradeResult &result)
{
   if(tx.type!=TRADE_TRANSACTION_DEAL_ADD || !HistoryDealSelect(tx.deal))return;
   if(!owned(HistoryDealGetInteger(tx.deal,DEAL_MAGIC)) || HistoryDealGetString(tx.deal,DEAL_SYMBOL)!=_Symbol)return;
   if(HistoryDealGetInteger(tx.deal,DEAL_ENTRY)==DEAL_ENTRY_OUT && !PositionSelectByTicket(tx.position))
   {
      ObjectDelete(0,"vtp_"+IntegerToString((long)tx.position));
      for(int i=ArraySize(exits)-1;i>=0;i--)if(exits[i].ticket==tx.position){ArrayRemove(exits,i,1);break;}
   }
   banner=HistoryDealGetString(tx.deal,DEAL_COMMENT)+"  "+DoubleToString(tx.price,_Digits);
}
void OnDeinit(const int reason)
{
   if(panelReady){hud.Destroy();panelReady=false;}
   EventKillTimer();ObjectsDeleteAll(0,"vtp_");ObjectsDeleteAll(0,"info_ea");ChartRedraw();
}

