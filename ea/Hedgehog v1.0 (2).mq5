#property strict
#property version "1.00"

enum LotMode { FixedLots=0, RiskPercent=1, BalanceScaled=2 };
enum ExitProfile { StrategyExits=0, UserExits=1 };
enum WeekRisk { StandardRisk=0, ReducedRisk=1, HalfRisk=2 };

input group "=== HEDGEHOG MT5 | TRADING ==="
input bool InpHedgehogTradingEnabled=true;
input ulong InpHedgehogMagicNumber=44556677;
input LotMode InpHedgehogLotMode=FixedLots;
input double InpHedgehogFixedLot=0.01;
input double InpHedgehogRiskPercent=0.25;
input double InpHedgehogBalanceReference=1000.0;
input group "=== EXIT SETTINGS ==="
input ExitProfile InpExitProfile=StrategyExits;
input group "=== USER SETTINGS | APPLIES TO ALL ORDERS ==="
input double InpUserStopLossPoints=200.0;
input double InpUserTakeProfitPoints=1500.0;
input double InpUserTrailStartPoints=80.0;
input double InpUserTrailDistancePoints=80.0;
input double InpUserTrailStepPoints=0.4;
input group "=== NEWS FILTER | HIGH IMPACT USD ==="
input bool InpUseNewsFilter=true;
input int InpNewsMinutesBefore=30;
input int InpNewsMinutesAfter=30;
input WeekRisk InpNewsWeekRiskMode=StandardRisk;
input group "=== NEWS FILTER | SELECT EVENTS ==="
input bool InpNewsFOMC=true;
input bool InpNewsCPI=true;
input bool InpNewsNFPJobs=true;
input bool InpNewsPCE=true;
input bool InpNewsPPI=false;
input bool InpNewsGDP=false;
input bool InpNewsRetailSales=false;
input bool InpNewsISM=false;
input group "=== NEWS FILTER | WEBREQUEST BACKUP ==="
input bool InpUseNewsBackup=true;
input string InpWebRequestURL="https://nfs.faireconomy.media";
input group "=== FRIDAY | CLOSE PENDING ORDERS ==="
input bool InpFridayPendingClose=true;
input int InpFridayPendingHour=22;
input group "=== DASHBOARD ==="
input bool InpHedgehogDashboardVisible=false;

#include "SignalSettings.mqh"

bool tester,gold;
string panelPrefix,statePrefix;
MqlTick quote;
double pointSize,tickSize,testStopGap;
int priceDigits;
const double referenceOpen[5]={2600,2400,2600,2800,1900};
const int maximumOrders[5]={3,5,5,5,3};
const double spacing[5]={55,55,90,5,5};
const ENUM_TIMEFRAMES periods[5]={PERIOD_M15,PERIOD_M5,PERIOD_M15,PERIOD_M15,PERIOD_M15};
const int lifetimeHours[5]={30,20,60,55,15};
datetime signalBar[5],lastHourly,lastOrderSweep;
long acceptedOrders;

#include "News.mqh"
#include "Panel.mqh"
#include "Orders.mqh"
#include "Positions.mqh"

int OnInit()
{
   if(InpHedgehogMagicNumber<1 || InpHedgehogMagicNumber>2147483638 ||
      InpHedgehogFixedLot<=0 || InpHedgehogRiskPercent<=0 || InpHedgehogRiskPercent>100 ||
      InpHedgehogBalanceReference<=0 || InpNewsMinutesBefore<0 || InpNewsMinutesAfter<0 ||
      InpFridayPendingHour<0 || InpFridayPendingHour>23 ||
      (uint)InpHedgehogLotMode>2 || (uint)InpExitProfile>1 || (uint)InpNewsWeekRiskMode>2 ||
      (InpExitProfile==UserExits && (InpUserStopLossPoints<=0 || InpUserTakeProfitPoints<=0 ||
       InpUserTrailStartPoints<=0 || InpUserTrailDistancePoints<=0 || InpUserTrailStepPoints<=0)))
      return INIT_PARAMETERS_INCORRECT;
   tester=(bool)MQLInfoInteger(MQL_TESTER);
   string upper=_Symbol,baseCurrency=SymbolInfoString(_Symbol,SYMBOL_CURRENCY_BASE);
   StringToUpper(upper); StringToUpper(baseCurrency);
   gold=baseCurrency=="XAU" ||
        StringFind(upper,"XAU")>=0 || StringFind(upper,"GOLD")>=0;
   pointSize=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   tickSize=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
   priceDigits=(int)SymbolInfoInteger(_Symbol,SYMBOL_DIGITS);
   if(pointSize<=0 || tickSize<=0) return INIT_FAILED;
   SymbolInfoTick(_Symbol,quote);
   testStopGap=BrokerGap();
   panelPrefix="HH_Rebuilt_"+(string)ChartID()+"_";
   statePrefix="HHR."+(string)AccountInfoInteger(ACCOUNT_LOGIN)+"."+_Symbol+"."+(string)InpHedgehogMagicNumber+".";
   LoadState();
   ReadNewsCache();
   RefreshNews();
   DrawPanel();
   if(!tester || MQLInfoInteger(MQL_VISUAL_MODE)) EventSetTimer(2);
   Print("Hedgehog Rebuilt initialized.");
   return INIT_SUCCEEDED;
}

void OnTick()
{
   if(!SymbolInfoTick(_Symbol,quote) || quote.bid<=0 || quote.ask<quote.bid) return;
   ManagePositions();
   SweepOrders();
   PromoteWaiting();
   if(!InpHedgehogTradingEnabled || FridayClosed() || !NewsAllows() || !SessionOpen()) return;
   if(!gold) { HourlyEntry(); return; }
   for(int g=0;g<5;g++)
   {
      datetime bar=iTime(_Symbol,periods[g],0);
      if(bar<=0 || bar==signalBar[g]) continue;
      signalBar[g]=bar;
      int buy=2*g,sell=buy+1;
      int count=2+MathMax(settings[buy].lastBar+settings[buy].olderBars,
                          settings[sell].lastBar+settings[sell].olderBars);
      MqlRates rates[];
      ArraySetAsSeries(rates,true);
      if(CopyRates(_Symbol,PERIOD_H1,0,count,rates)<count) continue;
      for(int attempt=0;attempt<maximumOrders[g];attempt++)
      {
         ScanPivot(buy,rates);
         bool b=ScanPivot(sell,rates);
         if(!b) break;
      }
   }
   PromoteWaiting();
}

void OnTimer() { RefreshNews(); DrawPanel(); }
void OnChartEvent(const int id,const long &lparam,const double &dparam,const string &sparam)
{
   if(id==CHARTEVENT_CHART_CHANGE) DrawPanel();
}
void OnTradeTransaction(const MqlTradeTransaction &trans,const MqlTradeRequest &request,const MqlTradeResult &result)
{
   RecordDeal(trans);
}
void OnDeinit(const int reason)
{
   EventKillTimer();
   SaveState();
   if(panelPrefix!="")
   {
      ObjectsDeleteAll(0,panelPrefix);
      ResourceFree("::"+panelPrefix+"LogoResource");
      ChartRedraw();
   }
}

