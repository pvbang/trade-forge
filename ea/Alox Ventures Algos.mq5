// Telegram: @REALSHARPCODE  @OFFICIALSHARPCODE
// Alox Ventures Algos | manual x64 map of the supplied 82,577-byte .text
#property strict
#property description "Alox Ventures Algos"
#include <Trade/Trade.mqh>

enum FrequencyMode
{
   OneStrategy=0, TwoStrategies=1, ThreeStrategies=2, FiveStrategies=3,
   Extreme=4, Automatic=5, Manual=6
};
enum FilterMode { FilterOff=0, Light=1, Medium=2, Strong=3 };
enum SizingMode { Fixed=0, Percent=1, Drawdown=2 };

input group "===== General ====="
input bool AllowBuyTrades=true;
input bool AllowSellTrades=true;
input FrequencyMode TradeFrequency=Automatic;
input double MaxSpread=500.0;
input long BaseMagicNumber=8000;
input string TradeComment="Alox Breakout";
input bool UseVariableValues=true;

input group "===== Time / Session ====="
input int GmtOffsetWinter=2;
input int GmtOffsetSummer=3;
input bool AutoSummerTime=true;
input bool UseSessionFilter=false;
input int SessionStartHour=0;
input int SessionEndHour=24;
input int FridayStopHour=25;
input bool CloseOnWeekend=true;

input group "===== NFP Filter ====="
input bool EnableNFP_Filter=true;
input bool NFP_CloseTrades=true;
input bool NFP_DeletePendings=true;
input int NFP_MinutesBefore=100;
input int NFP_MinutesAfter=60;

input group "===== Fake-breakout filter ====="
input FilterMode FakeOutFilter=Medium;

input group "===== Lot size / Risk ====="
input SizingMode RiskMode=Percent;
input double StartLots=0.01;
input double RiskPercentPerTrade=0.5;
input double MaxAllowedDD=30.0;
input bool UseWeightedLots=true;
input bool UseEquity=false;
input bool CheckMargin=true;
input double MaxLot=50.0;

input group "===== Management ====="
input bool UseBreakEven=true;
input double BreakEvenLockPoints=5.0;
input bool UseTrailing=true;
input bool UseHL_Trailing=true;
input ENUM_TIMEFRAMES HL_TrailTF=PERIOD_H1;
input int HL_TrailBars=3;

input group "===== Stop Loss ====="
input double LossCapPoints=200.0;

input group "===== Pending-order handling ====="
input bool UseVirtualExpiry=true;
input double DuplicateTolerance=30.0;

input group "===== Manual strategy selection (TradeFrequency=Manual) ====="
input bool RunStrat1=true;
input bool RunStrat2=true;
input bool RunStrat3=true;
input bool RunStrat4=true;
input bool RunStrat5=true;
input bool RunStrat6=true;
input bool RunStrat7=true;
input bool RunStrat8=true;
input bool RunStrat9=true;

input group "===== Prop-firm deltas (added to every strategy) ====="
input double AdjustEntry=0.0;
input double AdjustSL=0.0;
input double AdjustTP=0.0;
input double AdjustTrailSL=0.0;
input double AdjustBreakEven=0.0;

input group "===== Performance (backtest only) ====="
input bool EnablePerfOptimization=true;

// fu998, .text 0x35a9..0x379b. No references to input slots 29..31 or 83.
const double weights[9]={1.0,1.0,0.95,0.90,0.85,0.80,0.75,0.70,0.65};
const double offsets[9]={-40,-100,20,80,140,200,260,320,380};
const int expiryHours=192;
const int maxLookback=240;
const int recentWing=3;
const double standardTarget=4900.0;
CTrade trade;
MqlTick tick;
bool tickReady=false, fastTester=false;
datetime now=0, scanBar=0, extraBar=0, scaleDay=0;
long scanMinute=-1, housekeepingMinute=-1;
double lastBuyLevel=0, lastSellLevel=0, dailyScale=1.0;
bool expiryKnown=false;
datetime nextExpiry=0;
datetime trailBar=0;
long trailMinute=-1;
ENUM_TIMEFRAMES trailPeriod=PERIOD_CURRENT;
int trailCount=0;
double cachedLow=0, cachedHigh=0;

// fu5446..5448. Property numbers are the chart constants in the relocation listing.
void DrawBrand()
{
   string name="Asteria.UI.Brand";
   ObjectDelete(0,name);
   if(ObjectCreate(0,name,OBJ_LABEL,0,0,0))
   {
      ObjectSetInteger(0,name,OBJPROP_CORNER,CORNER_LEFT_UPPER);
      ObjectSetInteger(0,name,OBJPROP_ANCHOR,ANCHOR_LEFT_UPPER);
      ObjectSetInteger(0,name,OBJPROP_XDISTANCE,5);
      ObjectSetInteger(0,name,OBJPROP_YDISTANCE,32);
      ObjectSetInteger(0,name,OBJPROP_COLOR,clrWhite);
      ObjectSetInteger(0,name,OBJPROP_FONTSIZE,8);
      ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false);
      ObjectSetInteger(0,name,OBJPROP_SELECTED,false);
      ObjectSetInteger(0,name,OBJPROP_HIDDEN,true);
      ObjectSetString(0,name,OBJPROP_FONT,"Arial");
      ObjectSetString(0,name,OBJPROP_TEXT,"Alox Software");
   }
   ObjectDelete(0,"Asteria.UI.Title");
   ChartRedraw(0);
}

void SetupChart()
{
   if(fastTester) return;
   const int properties[]={0,21,22,23,25,26,28,29,27,24,18,17,12,13,30,14,15,4,2,5,34};
   const long values[]={1,0,0xffffff,0x998877,0xff00,0xff00,0,0xffffff,0xff00,0x32cd32,
                        1,1,0,1,0x998877,0,0,1,0,3,1};
   for(int i=0;i<ArraySize(properties);i++)
      ChartSetInteger(0,(ENUM_CHART_PROPERTY_INTEGER)properties[i],values[i]);
   DrawBrand();
}

void ClearExpiry()
{
   expiryKnown=false;
   nextExpiry=0;
}

int OnInit()
{
   fastTester=MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE);
   if(_Point<=0) return INIT_FAILED;
   trade.SetAsyncMode(false);
   trade.SetDeviationInPoints(50);
   trade.SetTypeFillingBySymbol(_Symbol);
   if(AccountInfoInteger(ACCOUNT_MARGIN_MODE)!=ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
      Print("Asteria: hedging mode is recommended for multi-position operation. A netting account merges same-symbol positions and may change trade handling.");
   SetupChart();
   scanBar=0;
   scanMinute=-1;
   housekeepingMinute=-1;
   trailBar=0;
   trailMinute=-1;
   scaleDay=0;
   ClearExpiry();
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   if(fastTester) return;
   ObjectDelete(0,"Asteria.UI.Brand");
   ObjectDelete(0,"Asteria.UI.Title");
}

// fu5377..5383. One quote per tick, obtained lazily for nonvisual tests.
bool HaveQuote()
{
   if(!tickReady) tickReady=SymbolInfoTick(_Symbol,tick);
   return tickReady;
}

bool Managed(long magic)
{
   return magic>=BaseMagicNumber+1 && magic<=BaseMagicNumber+15;
}

double StopDistance()
{
   return _Point*MathMax(SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL),
                         SymbolInfoInteger(_Symbol,SYMBOL_TRADE_FREEZE_LEVEL));
}

// fu5384..5387. The automatic thresholds are strict upper bounds.
double Capital()
{
   return AccountInfoDouble(UseEquity ? ACCOUNT_EQUITY : ACCOUNT_BALANCE);
}

bool Enabled(int index)
{
   if(index<0 || index>8) return false;
   switch(TradeFrequency)
   {
      case Manual:
      {
         bool selected[]={RunStrat1,RunStrat2,RunStrat3,RunStrat4,RunStrat5,
                          RunStrat6,RunStrat7,RunStrat8,RunStrat9};
         return selected[index];
      }
      case OneStrategy: return index<1;
      case ThreeStrategies: return index<3;
      case FiveStrategies: return index<5;
      case Extreme: return true;
      case Automatic:
      {
         double value=Capital();
         if(value<500) return index<1;
         if(value<2500) return index<2;
         if(value<10000) return index<3;
         if(value<25000) return index<5;
         if(value<100000) return index<7;
         return true;
      }
      default: return index<2;
   }
}

int StrategyCount()
{
   int count=0;
   for(int i=0;i<9;i++)
      if(Enabled(i)) count++;
   return MathMax(count,1);
}

// fu5394..5398
double RoundVolume(double lots)
{
   double minimum=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN);
   double ceiling=MathMax(minimum,MathMin(MaxLot,SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX)));
   double step=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);
   lots=MathMax(minimum,MathMin(ceiling,lots));
   if(step>0)
      lots=MathFloor((lots+1e-12)/step)*step;
   int digits=step>=1 ? 0 : step>=0.1 ? 1 : step>=0.01 ? 2 : step>=0.001 ? 3 : 4;
   return NormalizeDouble(MathMin(ceiling,MathMax(minimum,lots)),digits);
}

double VolumeFor(int index,bool buy,double entry,double sl)
{
   double lots=StartLots, loss=0;
   double weight=UseWeightedLots ? weights[index] : 1.0;
   double capital=Capital();
   if((RiskMode==Percent || RiskMode==Drawdown) &&
      OrderCalcProfit(buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL,_Symbol,1.0,entry,sl,loss) &&
      MathAbs(loss)>0)
   {
      double risk=RiskMode==Percent ? capital*MathMax(0.0,RiskPercentPerTrade)/100.0
                                   : capital*MathMax(0.0,MaxAllowedDD)/100.0/(StrategyCount()*12);
      lots=risk/MathAbs(loss);
   }
   return RoundVolume(weight*lots);
}

bool MarginOK(bool buy,double lots,double entry)
{
   if(!CheckMargin) return true;
   double required=0;
   return OrderCalcMargin(buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL,_Symbol,lots,entry,required)
          && AccountInfoDouble(ACCOUNT_MARGIN_FREE)+1e-8>=required;
}

// fu5401..5405. Sessions and the first Friday use server calendar time.
bool SessionAllowed(int hour)
{
   if(!UseSessionFilter) return true;
   int start=MathMax(0,MathMin(24,SessionStartHour));
   int end=MathMax(0,MathMin(24,SessionEndHour));
   if(start==end) return true;
   if(end==24) return hour>=start;
   if(start<end) return hour>=start && hour<end;
   return hour>=start || hour<end;
}

bool InNFPWindow(const MqlDateTime &date)
{
   if(!EnableNFP_Filter) return false;
   MqlDateTime first=date;
   first.day=1;
   first.hour=0;
   first.min=0;
   first.sec=0;
   datetime day=StructToTime(first);
   TimeToStruct(day,first);
   datetime release=day+((12-first.day_of_week)%7)*86400+(TradeFrequency==Extreme ? 45600 : 49200);
   return now>=release-MathMax(0,NFP_MinutesBefore)*60 && now<=release+MathMax(0,NFP_MinutesAfter)*60;
}

double Scale()
{
   if(!UseVariableValues) return 1.0;
   datetime today=iTime(_Symbol,PERIOD_D1,0);
   if(today>0 && today==scaleDay) return dailyScale;
   double close[1];
   if(CopyClose(_Symbol,PERIOD_D1,1,1,close)!=1 || close[0]<=0)
      return scaleDay>0 ? dailyScale : 1.0;
   scaleDay=today;
   dailyScale=MathMax(0.75,MathMin(1.25,close[0]/4500.0));
   return dailyScale;
}

bool NewScanBar()
{
   if(scanMinute==now/60) return false;
   datetime bar=iTime(_Symbol,TradeFrequency==Extreme ? PERIOD_H1 : PERIOD_H4,0);
   if(bar<=0) return false;
   scanMinute=now/60;
   if(scanBar==bar) return false;
   scanBar=bar;
   return true;
}

// fu5410..5419. The book exists only for one entry pass. Filled positions
// suppress a side, while outstanding stops participate in price matching.
struct PendingStop
{
   long magic;
   ENUM_ORDER_TYPE type;
   double price;
};
PendingStop pending[];
bool hasBuy[16],hasSell[16];

void Remember(long magic,ENUM_ORDER_TYPE type,double price)
{
   int i=ArraySize(pending);
   if(ArrayResize(pending,i+1)!=i+1) return;
   pending[i].magic=magic;
   pending[i].type=type;
   pending[i].price=price;
}

void ReadBook()
{
   ArrayInitialize(hasBuy,false);
   ArrayInitialize(hasSell,false);
   ArrayResize(pending,0);
   for(int i=PositionsTotal()-1;i>=0;i--)
   {
      if(!PositionGetTicket(i) || PositionGetString(POSITION_SYMBOL)!=_Symbol) continue;
      int slot=(int)(PositionGetInteger(POSITION_MAGIC)-BaseMagicNumber);
      if(slot<1 || slot>15) continue;
      if(PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY) hasBuy[slot]=true;
      else hasSell[slot]=true;
   }
   for(int i=OrdersTotal()-1;i>=0;i--)
   {
      if(!OrderGetTicket(i) || OrderGetString(ORDER_SYMBOL)!=_Symbol) continue;
      long magic=OrderGetInteger(ORDER_MAGIC);
      if(!Managed(magic)) continue;
      ENUM_ORDER_TYPE type=(ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if(type==ORDER_TYPE_BUY_STOP || type==ORDER_TYPE_SELL_STOP)
         Remember(magic,type,OrderGetDouble(ORDER_PRICE_OPEN));
   }
}

int PendingCount(long magic,bool buy)
{
   int count=0;
   ENUM_ORDER_TYPE side=buy ? ORDER_TYPE_BUY_STOP : ORDER_TYPE_SELL_STOP;
   for(int i=0;i<ArraySize(pending);i++)
      if(pending[i].magic==magic && pending[i].type==side) count++;
   return count;
}

bool CanAdd(long magic,bool buy)
{
   if(TradeFrequency!=Extreme) return true;
   int cap=0;
   switch((int)(magic-BaseMagicNumber))
   {
      case 2: case 12: cap=2; break;
      case 9: cap=4; break;
      case 13: cap=3; break;
      case 14: case 15: cap=5; break;
   }
   return cap==0 || PendingCount(magic,buy)<cap;
}

bool Duplicate(long magic,bool buy,double price)
{
   double tolerance=MathMax(0.0,DuplicateTolerance)*_Point;
   double epsilon=0.1*_Point;
   ENUM_ORDER_TYPE side=buy ? ORDER_TYPE_BUY_STOP : ORDER_TYPE_SELL_STOP;
   for(int i=0;i<ArraySize(pending);i++)
   {
      if(pending[i].magic!=magic || pending[i].type!=side) continue;
      double distance=MathAbs(pending[i].price-price);
      if(distance<=epsilon || (tolerance>0 && distance<tolerance-epsilon)) return true;
   }
   return false;
}

// fu5420..5425. Newest candle is at index zero. A tied high/low survives.
bool IsPivot(const MqlRates &bars[],int index,int older,int newer,bool buy)
{
   if(index<newer || index+older>=ArraySize(bars)) return false;
   for(int i=index-newer;i<=index+older;i++)
   {
      if(buy && bars[i].high>bars[index].high) return false;
      if(!buy && bars[i].low<bars[index].low) return false;
   }
   return true;
}

int OlderWing()
{
   if(FakeOutFilter==Light) return 16;
   if(FakeOutFilter==Medium || FakeOutFilter==Strong) return 32;
   return 10;
}

int FirstPivot()
{
   switch(FakeOutFilter)
   {
      case Light: return 14;
      case Medium: return 32;
      case Strong: return 40;
      default: return recentWing+1;
   }
}

double ConfirmationPoints()
{
   switch(FakeOutFilter)
   {
      case Light: return 20.0*Scale();
      case Medium: return 40.0*Scale();
      case Strong: return 60.0*Scale();
      default: return 0;
   }
}

double EntryPrice(bool buy,double level,double offset)
{
   double delta=_Point*(offset+AdjustEntry);
   return NormalizeDouble(buy ? level+delta : level-delta,_Digits);
}

bool AvailableLevel(long magic,bool buy,double level,double first,double second,bool paired)
{
   if(!CanAdd(magic,buy)) return false;
   if(!Duplicate(magic,buy,EntryPrice(buy,level,first))) return true;
   return paired && !Duplicate(magic,buy,EntryPrice(buy,level,second));
}

// fu5425, fu5427 and fu5429 share the pivot, breach and confirmation checks.
// Slot 13 has its own 166-bar scan. Slot 2 can prefer its previous H4 level.
double FindLevel(bool buy,int start,int depth,int slot=0,double first=0,double second=0,
                 bool paired=false,double preferred=0)
{
   bool shortScan=slot==13;
   int older=shortScan ? 7 : OlderWing();
   int newer=shortScan ? 5 : recentWing;
   int count=shortScan ? 166 : depth+older+newer+10;
   MqlRates bars[];
   ArraySetAsSeries(bars,true);
   int copied=CopyRates(_Symbol,PERIOD_H1,0,count,bars);
   if(copied<(shortScan ? 22 : older+newer+20) || !HaveQuote()) return 0;
   double clearance=_Point*(MathMax(10.0,DuplicateTolerance)*(shortScan ? 1.0 : Scale()));
   double confirmation=_Point*ConfirmationPoints();
   int last=MathMin(depth,copied-older-1);
   double fallback=0;
   long magic=BaseMagicNumber+slot;
   if(shortScan && !CanAdd(magic,buy)) return 0;
   for(int i=MathMax(start,newer+1);i<=last;i++)
   {
      if(!IsPivot(bars,i,older,newer,buy)) continue;
      double level=buy ? bars[i].high : bars[i].low;
      if(buy ? level<=tick.ask+clearance : level>=tick.bid-clearance) continue;
      bool breached=false;
      for(int j=0;j<i;j++)
      {
         if(buy ? bars[j].high>level+0.1*_Point : bars[j].low<level-0.1*_Point)
         {
            breached=true;
            break;
         }
      }
      if(breached) continue;
      if(FakeOutFilter!=FilterOff &&
         (buy ? bars[i-1].close>level-confirmation : bars[i-1].close<level+confirmation)) continue;
      if(slot!=0 && !AvailableLevel(magic,buy,level,first,second,paired)) continue;
      if(preferred<=0 || MathAbs(level-preferred)<=0.5*_Point) return level;
      if(fallback<=0) fallback=level;
   }
   return fallback;
}

// fu5431 and fu5434 use the same trade request with different offset tables.
void Submit(int slot,int index,bool buy,double level,double offset,double target)
{
   if(level<=0 || target<=0) return;
   long magic=BaseMagicNumber+slot;
   if(!CanAdd(magic,buy) || (buy ? hasBuy[slot] : hasSell[slot])) return;
   if(!HaveQuote() || _Point<=0) return;
   double entry=EntryPrice(buy,level,offset);
   double gap=StopDistance();
   if(buy ? entry<=tick.ask+gap : entry>=tick.bid-gap) return;
   if(Duplicate(magic,buy,entry)) return;
   double loss=_Point*MathMax(1.0,LossCapPoints+AdjustSL);
   double gain=_Point*MathMax(1.0,target+AdjustTP);
   double sl=NormalizeDouble(buy ? entry-loss : entry+loss,_Digits);
   double tp=NormalizeDouble(buy ? entry+gain : entry-gain,_Digits);
   double lots=VolumeFor(index,buy,entry,sl);
   if(lots<=0 || !MarginOK(buy,lots,entry)) return;

   trade.SetExpertMagicNumber(magic);
   trade.SetDeviationInPoints(50);
   trade.SetTypeFillingBySymbol(_Symbol);
   bool sent=buy ? trade.BuyStop(lots,entry,_Symbol,sl,tp,ORDER_TIME_GTC,0,TradeComment)
                 : trade.SellStop(lots,entry,_Symbol,sl,tp,ORDER_TIME_GTC,0,TradeComment);
   if(sent)
   {
      Remember(magic,buy ? ORDER_TYPE_BUY_STOP : ORDER_TYPE_SELL_STOP,entry);
      ClearExpiry();
      return;
   }
   string side=buy ? "BUY_STOP" : "SELL_STOP";
   if(TradeFrequency==Extreme)
      PrintFormat("Asteria: extreme pending order failed. magic=%I64d side=%s price=%.*f ret=%u %s",
                  magic,side,_Digits,entry,trade.ResultRetcode(),trade.ResultRetcodeDescription());
   else
      PrintFormat("Asteria: pending order failed. strat=%d side=%s price=%.*f ret=%u %s",
                  index+1,side,_Digits,entry,trade.ResultRetcode(),trade.ResultRetcodeDescription());
}

struct BreakoutLeg
{
   int slot;
   int weightIndex;
   int start;
   int depth;
   double target;
   double first;
   double second;
   bool paired;
};

const BreakoutLeg legs[6]=
{
   {14,0,24,144,1450,-145, -60,true},
   { 9,2,25,144, 800,-145,-115,true},
   {12,3,20,120, 900,-120,   0,false},
   {15,4,21,240,1200,-170,-140,true},
   {13,5, 6,144,1350,-150,   0,false},
   { 2,1,32,240,4900,-100, -40,true}
};

double LegLevel(const BreakoutLeg &leg,bool buy,double preferred=0)
{
   if(buy ? !AllowBuyTrades : !AllowSellTrades) return 0;
   return FindLevel(buy,leg.start,leg.depth,leg.slot,leg.first,leg.second,leg.paired,preferred);
}

void SubmitLeg(const BreakoutLeg &leg,bool buy,double level)
{
   if(level<=0) return;
   // fu5432 sends the second offset first, which matters at the pending cap.
   if(leg.paired) Submit(leg.slot,leg.weightIndex,buy,level,leg.second,leg.target);
   Submit(leg.slot,leg.weightIndex,buy,level,leg.first,leg.target);
}

void ExtremeScan()
{
   double buys[5],sells[5];
   for(int i=0;i<4;i++) buys[i]=LegLevel(legs[i],true);
   for(int i=0;i<4;i++) sells[i]=LegLevel(legs[i],false);
   buys[4]=LegLevel(legs[4],true);
   sells[4]=LegLevel(legs[4],false);
   for(int i=0;i<5;i++)
   {
      SubmitLeg(legs[i],true,buys[i]);
      SubmitLeg(legs[i],false,sells[i]);
   }

   datetime current=iTime(_Symbol,PERIOD_H4,0);
   if(current<=0 || current==extraBar) return;
   bool first=extraBar==0;
   extraBar=current;
   if(first) return;
   long magic=BaseMagicNumber+2;
   double buy=0,sell=0;
   if(AllowBuyTrades && PendingCount(magic,true)==0)
   {
      buy=LegLevel(legs[5],true,lastBuyLevel);
      if(buy>0) lastBuyLevel=buy;
   }
   if(AllowSellTrades && PendingCount(magic,false)==0)
   {
      sell=LegLevel(legs[5],false,lastSellLevel);
      if(sell>0) lastSellLevel=sell;
   }
   SubmitLeg(legs[5],true,buy);
   SubmitLeg(legs[5],false,sell);
}

void Scan(const MqlDateTime &date)
{
   if(date.day_of_week<1 || date.day_of_week>5 || !SessionAllowed(date.hour)) return;
   if(!HaveQuote() || (tick.ask-tick.bid)/_Point>MaxSpread+1e-9 || InNFPWindow(date)) return;
   ReadBook();
   if(TradeFrequency==Extreme)
   {
      ExtremeScan();
      return;
   }
   double buy=AllowBuyTrades ? FindLevel(true,FirstPivot(),maxLookback) : 0;
   double sell=AllowSellTrades ? FindLevel(false,FirstPivot(),maxLookback) : 0;
   for(int i=0;i<9;i++)
   {
      if(!Enabled(i)) continue;
      if(buy>0) Submit(i+1,i,true,buy,offsets[i],standardTarget);
      if(sell>0) Submit(i+1,i,false,sell,offsets[i],standardTarget);
   }
}

// fu5436..5440. Re-evaluate the next expiry after any order-book change.
void DeletePendings()
{
   for(int i=OrdersTotal()-1;i>=0;i--)
   {
      ulong ticket=OrderGetTicket(i);
      if(!ticket || OrderGetString(ORDER_SYMBOL)!=_Symbol) continue;
      long magic=OrderGetInteger(ORDER_MAGIC);
      if(!Managed(magic)) continue;
      trade.SetExpertMagicNumber(magic);
      if(!trade.OrderDelete(ticket))
         PrintFormat("Asteria: pending-order deletion failed. ticket=%I64u ret=%u %s",
                     ticket,trade.ResultRetcode(),trade.ResultRetcodeDescription());
   }
   ClearExpiry();
}

void ClosePositions()
{
   for(int i=PositionsTotal()-1;i>=0;i--)
   {
      ulong ticket=PositionGetTicket(i);
      if(!ticket || PositionGetString(POSITION_SYMBOL)!=_Symbol) continue;
      long magic=PositionGetInteger(POSITION_MAGIC);
      if(!Managed(magic)) continue;
      trade.SetExpertMagicNumber(magic);
      if(!trade.PositionClose(ticket))
         PrintFormat("Asteria: position close failed. ticket=%I64u ret=%u %s",
                     ticket,trade.ResultRetcode(),trade.ResultRetcodeDescription());
   }
}

int Lifetime(long magic)
{
   if(TradeFrequency!=Extreme) return expiryHours;
   switch((int)(magic-BaseMagicNumber))
   {
      case 1: case 14: return 60;
      case 9: return 20;
      case 12: return 30;
      case 13: return 15;
      case 15: return 55;
      default: return expiryHours;
   }
}

void ExpireOrders()
{
   if(!UseVirtualExpiry || (expiryKnown && (!nextExpiry || now<nextExpiry))) return;
   datetime earliest=0;
   for(int i=OrdersTotal()-1;i>=0;i--)
   {
      ulong ticket=OrderGetTicket(i);
      if(!ticket || OrderGetString(ORDER_SYMBOL)!=_Symbol) continue;
      long magic=OrderGetInteger(ORDER_MAGIC);
      if(!Managed(magic)) continue;
      long type=OrderGetInteger(ORDER_TYPE);
      if(type!=ORDER_TYPE_BUY_STOP && type!=ORDER_TYPE_SELL_STOP) continue;
      datetime setup=(datetime)OrderGetInteger(ORDER_TIME_SETUP);
      if(setup<=0) continue;
      datetime expiry=setup+Lifetime(magic)*3600;
      if(now>=expiry)
      {
         trade.SetExpertMagicNumber(magic);
         if(!trade.OrderDelete(ticket))
            PrintFormat("Asteria: virtual-expiry deletion failed. ticket=%I64u ret=%u %s",
                        ticket,trade.ResultRetcode(),trade.ResultRetcodeDescription());
      }
      else if(!earliest || expiry<earliest) earliest=expiry;
   }
   nextExpiry=earliest;
   expiryKnown=true;
}

void Housekeeping(const MqlDateTime &date)
{
   if(InNFPWindow(date))
   {
      if(NFP_DeletePendings) DeletePendings();
      if(NFP_CloseTrades) ClosePositions();
   }
   bool friday=date.day_of_week==5 && FridayStopHour>=0 &&
               (FridayStopHour==24 || (FridayStopHour<24 && date.hour>=FridayStopHour));
   if(friday || (CloseOnWeekend && (date.day_of_week==6 || date.day_of_week==0)))
   {
      DeletePendings();
      ClosePositions();
   }
}

// fu5441..5443. Use only fully closed bars and retry failed reads.
void TrailRange(double &low,double &high)
{
   low=0;
   high=0;
   if(!UseHL_Trailing) return;
   int count=MathMax(1,HL_TrailBars);
   bool stale=trailBar<=0 || trailPeriod!=HL_TrailTF || trailCount!=count;
   if(stale || trailMinute!=now/60)
   {
      datetime current=iTime(_Symbol,HL_TrailTF,0);
      if(current<=0) return;
      if(stale || trailBar!=current)
      {
         double lows[],highs[];
         if(CopyLow(_Symbol,HL_TrailTF,1,count,lows)!=count ||
            CopyHigh(_Symbol,HL_TrailTF,1,count,highs)!=count) return;
         double minimum=lows[ArrayMinimum(lows)];
         double maximum=highs[ArrayMaximum(highs)];
         if(minimum<=0 || maximum<=0) return;
         cachedLow=minimum;
         cachedHigh=maximum;
         trailBar=current;
         trailPeriod=HL_TrailTF;
         trailCount=count;
      }
      trailMinute=now/60;
   }
   low=cachedLow;
   high=cachedHigh;
}

void Modify(ulong ticket,long magic,double sl,double tp)
{
   trade.SetExpertMagicNumber(magic);
   trade.SetDeviationInPoints(50);
   if(trade.PositionModify(ticket,NormalizeDouble(sl,_Digits),NormalizeDouble(tp,_Digits))) return;
   uint result=trade.ResultRetcode();
   if(result!=10016 && result!=10025)
      PrintFormat("Asteria: position modification failed. ticket=%I64u ret=%u %s",
                  ticket,result,trade.ResultRetcodeDescription());
}

// fu5445. Extreme defers the distance trail until the break-even threshold.
// The high/low trail has an independent switch in both paths.
void ManagePositions()
{
   int count=PositionsTotal();
   if(count<1 || !HaveQuote() || _Point<=0) return;
   double base=TradeFrequency==Extreme ? MathMax(200.0,LossCapPoints) : LossCapPoints;
   double trail=_Point*MathMax(1.0,base+AdjustTrailSL);
   double threshold=MathMax(1.0,LossCapPoints);
   double lock=_Point*MathMax(0.0,BreakEvenLockPoints+AdjustBreakEven);
   double margin=AdjustTrailSL*_Point;
   double low=0,high=0,gap=0;
   bool loaded=false;
   for(int i=count-1;i>=0;i--)
   {
      ulong ticket=PositionGetTicket(i);
      if(!ticket || PositionGetString(POSITION_SYMBOL)!=_Symbol) continue;
      long magic=PositionGetInteger(POSITION_MAGIC);
      if(!Managed(magic)) continue;
      if(!loaded)
      {
         gap=StopDistance();
         TrailRange(low,high);
         loaded=true;
      }
      long type=PositionGetInteger(POSITION_TYPE);
      double open=PositionGetDouble(POSITION_PRICE_OPEN);
      double sl=PositionGetDouble(POSITION_SL);
      double tp=PositionGetDouble(POSITION_TP);
      double next=sl;
      if(type==POSITION_TYPE_BUY)
      {
         double points=(tick.bid-open)/_Point;
         if(UseTrailing && (TradeFrequency!=Extreme || points>=threshold))
            if(next<=0 || next<tick.bid-trail) next=tick.bid-trail;
         if(UseBreakEven && points>=threshold)
            if(next<=0 || next<open+lock) next=open+lock;
         if(low>0 && tick.bid>low-margin && (next<=0 || next<low-margin)) next=low-margin;
         next=NormalizeDouble(MathMin(next,tick.bid-gap),_Digits);
         if(next>0 && (sl<=0 || next>sl+0.5*_Point)) Modify(ticket,magic,next,tp);
      }
      else if(type==POSITION_TYPE_SELL)
      {
         double points=(open-tick.ask)/_Point;
         if(UseTrailing && (TradeFrequency!=Extreme || points>=threshold))
            if(next<=0 || next>tick.ask+trail) next=tick.ask+trail;
         if(UseBreakEven && points>=threshold)
            if(next<=0 || next>open-lock) next=open-lock;
         if(high>0 && high+margin>tick.ask && (next<=0 || next>high+margin)) next=high+margin;
         next=NormalizeDouble(MathMax(next,tick.ask+gap),_Digits);
         if(next>0 && (sl<=0 || next<sl-0.5*_Point)) Modify(ticket,magic,next,tp);
      }
   }
}

// fu904, 0x1690. Management runs before the new-bar gate.
void OnTick()
{
   tickReady=false;
   if(fastTester) now=TimeCurrent();
   else
   {
      HaveQuote();
      now=TimeTradeServer();
      if(now<=0) now=TimeCurrent();
   }
   MqlDateTime date;
   if(!fastTester || housekeepingMinute!=now/60)
   {
      housekeepingMinute=now/60;
      TimeToStruct(now,date);
      Housekeeping(date);
   }
   ExpireOrders();
   ManagePositions();
   if(NewScanBar())
   {
      TimeToStruct(now,date);
      Scan(date);
   }
   tickReady=false;
   now=0;
}
