//+------------------------------------------------------------------+
//|                                   EA BLACK DRAGON MT5 13.0.mq5   |
//|                                                      JONAVYFX    |
//+------------------------------------------------------------------+
#property copyright   "Copyright 2026, Simple Forex Tools"
#property link        "https://t.me/simpleforextools"
#property strict
#property version "13.00"
enum eModeStops {
   mode_Real=0, mode_Virt=1
};

input string Notice = "Trading are risky! Trade only if you can loss your money";
input string SimpleForexTeam__ = "free tools for forex! Join our channel for more free eas";
input string The_our_telegram = "https://t.me/simpleforextools";
input string VIP_group = "https://t.me/simpleforextools/15332";
input string qw0="//--- Basic parameters ---//";  // =======================================
input bool NewCycle_=true;  // Open new series
input bool Flag_Trade_Buy_=true;  // Trade Buy
input bool Flag_Trade_Sell_=true;  // Trade Sell
input bool flag_Hand_Ord=false;  // Manage manual orders
input bool Flag_Use_hedge=true;  // Use hedge
input string sOrdComm="t.me/jonavyFxTrade";  // Order Comment
input int MaxSpred=0;  // Max spread (0 - not use)
input int Start_Hour=0;  // Start Hour
input int End_Hour=0;  // End Hour
input int Magic=1111;  //
input string qw1="//--- Black Dragon parametrs ---//";  // =======================================
input ENUM_TIMEFRAMES TF_DB=PERIOD_CURRENT;  // TF Black Dragon
input string qw2="//--- Modified_stochastic---//";  // =======================================
input bool Use_Stoh=false;  // Use stochastic
input ENUM_TIMEFRAMES TF_Stoh=PERIOD_CURRENT;  // TF
input int Up_Level=90;  // Up level
input int Down_Level=10;  // Down level
input int KPeriod=7;  //
input int DPeriod=1;  //
input int Slowing=2;  //
input string qw3="//--- Strategy Settings ---//";  // =======================================
input int MaxOrdersBuy=10;  // Max buy orders
input int MaxOrdersSell=10;  // Max sell orders
input double Lot_Init_=0.01;  // Initial lot
input bool Autolot_=false;  // Autolot
input int Autolotsize_=1000;  // Autolot size. Free margin for each 0.01 Lots
input double Martin_=1.5;  // Lot Multiplier
input double MaxLot_=5.0;  // Max Lot
input eModeStops TP_Mode=mode_Virt;  // TP Mode
input int TP_=200;  // TP (0 - not use)
input eModeStops SL_Mode=mode_Virt;  // SL Mode
input int SL_=200;  // SL (0 - not use)
input eModeStops Trail_Mode=mode_Virt;  // Trail Mode
input int iTS=0;  // Trail Start, points (0 - not use)
input int iTD=100;  // Trail Distance, points
input bool Overlap=true;  // Overlap Last order
input int OverlapOrderNumber=8;  // Overlap last order number
input int OverlapPercent=3;  // Overlap percent
input int MinuteStop=0;  // Pause between orders (min. 0 - not use)
input string qw4="//--- Distance settings ---//";  // =======================================
input int Fix_Distance=200;  // Fix distance
input int Order_dinamic_distance=6;  // Order dinamic distance
input int Dynamic_distance_start=200;  // Dynamic distance start
input double Distance_multiplier=1.2;  // Distance multiplier
input string qw5="//--- News Setting ---//";  // =======================================
input bool Flag_Use_News=false;  // Use News
input bool Imp1Draw=false;  // High impact
input bool Imp2Draw=false;  // Medium impact
input bool Imp3Draw=false;  // Low impact
input int b3_=60;  // Pause before a high importance news
input int a3_=60;  // Pause after a high importance news
input int b2_=15;  // Pause before a medium importance news
input int a2_=15;  // Pause after a medium importance news
input int b1_=5;  // Pause befor a low importance news
input int a1_=5;  // Pause after a low importance news
input string qw6="//--- Panel Parametrs ---//";  // =======================================
input int X1_=10;  //
input int Y1_=25;  //
input bool fDraw=true;  // Draw on-off
input int FontSizeMark=13;  //
input string FontNameMark="Verdana";  //
input color ColorText=clrWhite;  //
input color ColorFonRec=C'148,0,211';  //
input int FontSizeButt=11;  //
input string FontNameButt="Verdana";  //
input color ColorButt=clrWhite;  //
input color cCIP=clrGray;  // Info panel background color
struct ManagedPosition {
   ulong ticket;
   datetime opened;
   ENUM_POSITION_TYPE side;
   double price,volume,profit,swap,sl,tp;
};
struct SideBasket {
   int count;
   double volume,profit,average,takeProfit,stopLoss,trailingStop;
   bool trailingActive;
};
ManagedPosition buys[],sells[];
SideBasket buyBasket,sellBasket;
int trendHandle=INVALID_HANDLE,stochasticHandle=INVALID_HANDLE,volumeDigits=2;
ENUM_ORDER_TYPE_FILLING filling=ORDER_FILLING_FOK;
bool buySignal=false,sellSignal=false,allowNewCycle,allowBuy,allowSell,autoLot;
bool blockBuy=false,blockSell=false;
datetime signalBar=0,lastSignalReadBar=0,buyLastEntryBar=0,sellLastEntryBar=0;
// Prices use quote units; strategy distances use the symbol point.
double initialLot,maxLot,lotMultiplier,bid,ask,minimumStopDistance;
double buyTrailHigh=0,sellTrailLow=DBL_MAX;
int tpPoints,slPoints,trailStart,trailDistance;
bool IsManagedPosition() {
   if(PositionGetString(POSITION_SYMBOL)!=_Symbol) return false;
   long magic=PositionGetInteger(POSITION_MAGIC);
   return magic==Magic || (flag_Hand_Ord && magic==0);
}

void RefreshQuote() {
   minimumStopDistance=NormalizeDouble(SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL)*_Point,_Digits);
   ask=NormalizeDouble(SymbolInfoDouble(_Symbol,SYMBOL_ASK),_Digits);
   bid=NormalizeDouble(SymbolInfoDouble(_Symbol,SYMBOL_BID),_Digits);
}

void AppendPosition(ManagedPosition &items[],SideBasket &basket) {
   int n=ArraySize(items);
   ArrayResize(items,n+1);
   items[n].ticket=(ulong)PositionGetInteger(POSITION_TICKET);
   items[n].opened=(datetime)PositionGetInteger(POSITION_TIME);
   items[n].side=(ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
   items[n].price=NormalizeDouble(PositionGetDouble(POSITION_PRICE_OPEN),_Digits);
   items[n].volume=PositionGetDouble(POSITION_VOLUME);
   items[n].swap=PositionGetDouble(POSITION_SWAP);
   items[n].profit=PositionGetDouble(POSITION_PROFIT)+items[n].swap;
   items[n].sl=NormalizeDouble(PositionGetDouble(POSITION_SL),_Digits);
   items[n].tp=NormalizeDouble(PositionGetDouble(POSITION_TP),_Digits);
   basket.count++;
   basket.volume+=items[n].volume;
   basket.profit+=items[n].profit;
   basket.average+=items[n].price*items[n].volume;
}

// Basket levels use the current position-order snapshot, including swap adjustment.
void CalculateBasketLevels(ManagedPosition &items[],SideBasket &basket,bool isBuy) {
   if(basket.count==0) return;
   double swap=0;
   for(int i=0;i<basket.count;i++) swap+=items[i].swap;
   double tickValue=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_VALUE);
   double swapDistance=0;
   if(tickValue*basket.volume!=0) swapDistance=MathAbs(NormalizeDouble(swap/(tickValue*basket.volume)*_Point,_Digits));
   basket.average=basket.average/basket.volume+(isBuy?swapDistance:-swapDistance);
   if(tpPoints!=0) basket.takeProfit=basket.average+(isBuy?1:-1)*tpPoints*_Point;
   if(slPoints!=0) basket.stopLoss=items[0].price+(isBuy?-1:1)*slPoints*_Point;
   if(trailStart==0 || (tpPoints!=0 && tpPoints<=trailStart)) return;
   double prices[];
   int copied=isBuy?CopyHigh(_Symbol,PERIOD_CURRENT,items[basket.count-1].opened,TimeCurrent(),prices):CopyLow(_Symbol,PERIOD_CURRENT,items[basket.count-1].opened,TimeCurrent(),prices);
   double extreme;
   if(copied>0) extreme=prices[isBuy?ArrayMaximum(prices,0,copied):ArrayMinimum(prices,0,copied)];
   else {
      double close=iClose(_Symbol,PERIOD_CURRENT,0);
      if(isBuy) {
         buyTrailHigh=MathMax(buyTrailHigh,close);
         extreme=buyTrailHigh;
      }
      else {
         sellTrailLow=MathMin(sellTrailLow,close);
         extreme=sellTrailLow;
      }
   }
   if(isBuy) {
      basket.trailingStop=basket.average+trailStart*_Point;
      if(extreme>basket.trailingStop) {
         basket.trailingStop=extreme-trailDistance*_Point;
         basket.trailingActive=true;
      }
   }
   else {
      basket.trailingStop=basket.average-trailStart*_Point;
      if((copied<1 || extreme>0) && extreme<basket.average-(trailStart+SymbolInfoInteger(_Symbol,SYMBOL_SPREAD))*_Point) {
         basket.trailingStop=extreme+trailDistance*_Point;
         basket.trailingActive=true;
      }
   }
}

void RefreshBaskets() {
   ZeroMemory(buyBasket);
   ZeroMemory(sellBasket);
   ArrayResize(buys,0);
   ArrayResize(sells,0);
   datetime bar=iTime(_Symbol,PERIOD_CURRENT,0);
   for(int i=0;i<PositionsTotal();i++) {
      if(PositionGetTicket(i)==0 || !IsManagedPosition()) continue;
      bool isBuy=PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY;
      if(isBuy) {
         if(!Flag_Use_hedge) sellSignal=false;
         if(PositionGetInteger(POSITION_TIME)>=bar) {
            buyLastEntryBar=bar;
            buyTrailHigh=0;
         }
         AppendPosition(buys,buyBasket);
      }
      else {
         if(!Flag_Use_hedge) buySignal=false;
         if(PositionGetInteger(POSITION_TIME)>=bar) {
            sellLastEntryBar=bar;
            sellTrailLow=DBL_MAX;
         }
         AppendPosition(sells,sellBasket);
      }
   }
   CalculateBasketLevels(buys,buyBasket,true);
   CalculateBasketLevels(sells,sellBasket,false);
}

// The returned price is the submitted close price; -1 means no successful send.
double ClosePosition(ulong ticket) {
   if(!PositionSelectByTicket(ticket)) return -1;
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !TerminalInfoInteger(TERMINAL_CONNECTED)) return -1;
   MqlTradeRequest request= {
   };
   MqlTradeResult result= {
   };
   request.action=TRADE_ACTION_DEAL;
   request.comment="t.me/jonavyFxTrade";
   request.position=ticket;
   request.symbol=PositionGetString(POSITION_SYMBOL);
   request.magic=PositionGetInteger(POSITION_MAGIC);
   request.volume=PositionGetDouble(POSITION_VOLUME);
   request.type=PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY?ORDER_TYPE_SELL:ORDER_TYPE_BUY;
   request.price=SymbolInfoDouble(request.symbol,request.type==ORDER_TYPE_BUY?SYMBOL_ASK:SYMBOL_BID);
   request.deviation=5;
   request.type_filling=filling;
   if(OrderSend(request,result)) return request.price;
   Print("Close request failed: ",GetLastError()," / ",result.retcode);
   return -1;
}

void DrawClosedPosition(const ManagedPosition &position,double closePrice) {
   if(!fDraw || (MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE))) return;
   string id=IntegerToString(position.ticket);
   string opened=ObjectNameFor("Opened_"+id),closed=ObjectNameFor("Closed_"+id),line=ObjectNameFor("TradeLine_"+id);
   datetime bar=iTime(_Symbol,PERIOD_CURRENT,0);
   color sideColor=position.side==POSITION_TYPE_BUY?clrBlue:clrRed;
   if(ObjectFind(0,opened)<0) {
      ObjectCreate(0,opened,OBJ_ARROW,0,position.opened,position.price);
      ObjectSetInteger(0,opened,OBJPROP_ARROWCODE,1);
      ObjectSetInteger(0,opened,OBJPROP_COLOR,sideColor);
   }
   if(ObjectFind(0,closed)<0) {
      ObjectCreate(0,closed,OBJ_ARROW,0,bar,closePrice);
      ObjectSetInteger(0,closed,OBJPROP_ARROWCODE,3);
      ObjectSetInteger(0,closed,OBJPROP_COLOR,clrGoldenrod);
   }
   if(ObjectFind(0,line)<0) {
      ObjectCreate(0,line,OBJ_TREND,0,position.opened,position.price,bar,closePrice);
      ObjectSetInteger(0,line,OBJPROP_RAY_RIGHT,false);
      ObjectSetInteger(0,line,OBJPROP_STYLE,STYLE_DOT);
      ObjectSetInteger(0,line,OBJPROP_COLOR,sideColor);
   }
}

string profitResources[];
// Text renderer flags for completed-basket profit labels.
const uint RESULT_LABEL_FONT_FLAGS=14;
void DrawClosedProfit(double profit,double closePrice,ENUM_POSITION_TYPE side) {
   if(!fDraw || (MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE))) return;
   string value=DoubleToString(profit,2);
   if(!TextSetFont(FontNameMark,FontSizeMark,RESULT_LABEL_FONT_FLAGS)) return;
   uint width,height;
   if(!TextGetSize(value,width,height)) return;
   width+=10;
   height=22;
   datetime at=iTime(_Symbol,PERIOD_CURRENT,0);
   double price=closePrice+(side==POSITION_TYPE_BUY?1:-1)*(ask-bid);
   int x,y,window=0;
   if(!ChartTimePriceToXY(0,0,at,price,x,y)) return;
   if(!ChartXYToTimePrice(0,x-(int)width,y,window,at,price)) return;
   string role="Profit_"+IntegerToString(TimeCurrent());
   string name=ObjectNameFor(role),resource="::"+name;
   uint pixels[];
   ArrayResize(pixels,(int)(width*height));
   ArrayInitialize(pixels,ColorToARGB(ColorFonRec));
   if(!TextOut(value,(int)width/2,11,TA_CENTER|TA_VCENTER,pixels,width,height,ColorToARGB(ColorText),COLOR_FORMAT_ARGB_NORMALIZE)) return;
   if(!ResourceCreate(resource,pixels,width,height,0,0,width,COLOR_FORMAT_ARGB_NORMALIZE)) return;
   ObjectDelete(0,name);
   if(ObjectCreate(0,name,OBJ_BITMAP,0,at,price)) {
      ObjectSetString(0,name,OBJPROP_BMPFILE,resource);
      ObjectSetInteger(0,name,OBJPROP_SELECTABLE,true);
      ObjectSetInteger(0,name,OBJPROP_ANCHOR,side==POSITION_TYPE_BUY?ANCHOR_LEFT_LOWER:ANCHOR_LEFT_UPPER);
      ObjectSetString(0,name,OBJPROP_TOOLTIP,"Profit "+value);
      ObjectSetString(0,name,OBJPROP_TEXT,"Profit "+value);
   }
   int count=ArraySize(profitResources);
   ArrayResize(profitResources,count+1);
   profitResources[count]=resource;
   ChartRedraw();
}

void CloseBasket(ManagedPosition &items[]) {
   double profit=0,closePrice=-1;
   ENUM_POSITION_TYPE side=POSITION_TYPE_BUY;
   for(int i=0;i<ArraySize(items);i++) {
      profit+=items[i].profit;
      side=items[i].side;
      closePrice=ClosePosition(items[i].ticket);
      if(closePrice!=-1) DrawClosedPosition(items[i],closePrice);
   }
   DrawClosedProfit(profit,closePrice,side);
}

void ApplyOverlap(ManagedPosition &items[],int previousCount) {
   if(!Overlap || previousCount<OverlapOrderNumber || ArraySize(items)==0) return;
   int first=0,last=0;
   for(int i=1;i<ArraySize(items);i++) {
      if(items[i].opened<=items[first].opened) first=i;
      if(items[i].opened>=items[last].opened) last=i;
   }
   if(items[last].profit>0 && items[last].profit>=-(100.0+OverlapPercent)*items[first].profit/100.0) {
      double lastPrice=ClosePosition(items[last].ticket);
      double firstPrice=ClosePosition(items[first].ticket);
      if(lastPrice!=-1) DrawClosedPosition(items[last],lastPrice);
      if(firstPrice!=-1) DrawClosedPosition(items[first],firstPrice);
      if(firstPrice!=-1) DrawClosedProfit(items[last].profit+items[first].profit,firstPrice,items[first].side);
   }
}

double LimitVolume(double volume,ENUM_ORDER_TYPE side) {
   volume=MathMax(volume,SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN));
   volume=MathMin(volume,SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX));
   double limit=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_LIMIT);
   if(limit!=0) {
      double used=0;
      for(int i=0;i<PositionsTotal();i++) if(PositionGetTicket(i)!=0 && PositionGetString(POSITION_SYMBOL)==_Symbol && PositionGetInteger(POSITION_TYPE)==side) used+=PositionGetDouble(POSITION_VOLUME);
      for(int i=0;i<OrdersTotal();i++) {
         if(OrderGetTicket(i)==0 || OrderGetString(ORDER_SYMBOL)!=_Symbol) continue;
         ENUM_ORDER_TYPE t=(ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
         if((side==ORDER_TYPE_BUY && (t==ORDER_TYPE_BUY_LIMIT || t==ORDER_TYPE_BUY_STOP)) || (side==ORDER_TYPE_SELL && (t==ORDER_TYPE_SELL_LIMIT || t==ORDER_TYPE_SELL_STOP))) used+=OrderGetDouble(ORDER_VOLUME_CURRENT);
      }
      volume=MathMin(volume,limit-used);
   }
   return NormalizeDouble(volume,volumeDigits);
}

bool OpenPosition(ENUM_ORDER_TYPE side,double volume) {
   volume=LimitVolume(volume,side);
   if(volume<=0) return false;
   MqlTradeRequest request= {
   };
   MqlTradeCheckResult check= {
   };
   MqlTradeResult result= {
   };
   request.action=TRADE_ACTION_DEAL;
   request.symbol=_Symbol;
   request.magic=Magic;
   request.volume=volume;
   request.type=side;
   request.type_filling=filling;
   request.price=SymbolInfoDouble(_Symbol,side==ORDER_TYPE_BUY?SYMBOL_ASK:SYMBOL_BID);
   request.deviation=3;
   request.comment="t.me/jonavyFxTrade";
   if(!OrderCheck(request,check) || check.retcode!=0) return false;
   for(int attempt=0;attempt<3;attempt++) {
      bool sent=OrderSend(request,result);
      if(sent && (result.retcode==TRADE_RETCODE_DONE || result.retcode==TRADE_RETCODE_PLACED)) break;
   }
   if(result.retcode!=TRADE_RETCODE_DONE && result.retcode!=TRADE_RETCODE_PLACED) return false;
   if(side==ORDER_TYPE_BUY) buyLastEntryBar=iTime(_Symbol,PERIOD_CURRENT,0);
   else sellLastEntryBar=iTime(_Symbol,PERIOD_CURRENT,0);
   buySignal=false;
   sellSignal=false;
   RefreshBaskets();
   return true;
}

// A failed indicator read consumes this chart bar; positions can clear either signal.
void UpdateSignals() {
   datetime bar=iTime(_Symbol,PERIOD_CURRENT,0);
   if(signalBar!=bar) {
      signalBar=bar;
      buySignal=false;
      sellSignal=false;
   }
   if(lastSignalReadBar==bar) return;
   lastSignalReadBar=bar;
   double trend[1],stochastic[1];
   if(CopyBuffer(trendHandle,0,1,1,trend)==-1) return;
   if(CopyBuffer(stochasticHandle,0,1,1,stochastic)==-1) return;
   if(trend[0]>50.0 && (!Use_Stoh || stochastic[0]<=Down_Level)) buySignal=true;
   else if(trend[0]<50.0 && (!Use_Stoh || stochastic[0]>=Up_Level)) sellSignal=true;
}

bool EntrySessionOpen() {
   if(Start_Hour==0 || End_Hour==0 || Start_Hour==End_Hour) return true;
   MqlDateTime now;
   TimeToStruct(TimeCurrent(),now);
   if(Start_Hour<End_Hour) return now.hour>=Start_Hour && now.hour<End_Hour;
   return now.hour>=Start_Hour || now.hour<End_Hour;
}

int GridDistance(int count) {
   if(count<Order_dinamic_distance-1) return Fix_Distance;
   return (int)NormalizeDouble(Dynamic_distance_start*MathPow(Distance_multiplier,count-Order_dinamic_distance+1),0);
}

// Session, spread and new-cycle switches gate first entries; grids use their own limits.
void TryEntries() {
   if(buyBasket.count!=0 || buyBasket.count>=MaxOrdersBuy) buySignal=false;
   if(sellBasket.count!=0 || sellBasket.count>=MaxOrdersSell) sellSignal=false;
   datetime bar=iTime(_Symbol,PERIOD_CURRENT,0);
   bool spreadAllowed=MaxSpred==0 || SymbolInfoInteger(_Symbol,SYMBOL_SPREAD)<=MaxSpred;
   if(newsAllowsTrading && allowNewCycle && spreadAllowed && EntrySessionOpen()) {
      if(allowBuy && buySignal && buyBasket.count==0 && buyLastEntryBar!=bar && !blockBuy) {
         double volume=autoLot?AccountInfoDouble(ACCOUNT_MARGIN_FREE)/Autolotsize_*0.01:initialLot;
         OpenPosition(ORDER_TYPE_BUY,MathMin(volume,maxLot));
         buyTrailHigh=0;
      }
      if(allowSell && sellSignal && sellBasket.count==0 && sellLastEntryBar!=bar && !blockSell) {
         double volume=autoLot?AccountInfoDouble(ACCOUNT_MARGIN_FREE)/Autolotsize_*0.01:initialLot;
         OpenPosition(ORDER_TYPE_SELL,MathMin(volume,maxLot));
         sellTrailLow=DBL_MAX;
      }
   }
   int n=buyBasket.count;
   if(newsAllowsTrading && n>0 && n<MaxOrdersBuy && ask<=buys[n-1].price-GridDistance(n)*_Point && buyLastEntryBar!=bar && !blockBuy && (MinuteStop==0 || TimeCurrent()>buys[n-1].opened+MinuteStop*60)) OpenPosition(ORDER_TYPE_BUY,MathMin(NormalizeDouble(buys[0].volume*MathPow(lotMultiplier,n),2),maxLot));
   n=sellBasket.count;
   if(newsAllowsTrading && n>0 && n<MaxOrdersSell && bid>=sells[n-1].price+GridDistance(n)*_Point && sellLastEntryBar!=bar && !blockSell && (MinuteStop==0 || TimeCurrent()>sells[n-1].opened+MinuteStop*60)) OpenPosition(ORDER_TYPE_SELL,MathMin(NormalizeDouble(sells[0].volume*MathPow(lotMultiplier,n),2),maxLot));
}

void ApplyVirtualExits() {
   if(iTime(_Symbol,PERIOD_CURRENT,0)!=0 && TP_Mode==mode_Virt) {
      if(buyBasket.takeProfit!=0 && bid>=buyBasket.takeProfit) CloseBasket(buys);
      if(sellBasket.takeProfit!=0 && ask<=sellBasket.takeProfit) CloseBasket(sells);
   }
   if(iTime(_Symbol,PERIOD_CURRENT,0)!=0 && SL_Mode==mode_Virt) {
      if(buyBasket.stopLoss!=0 && bid<=buyBasket.stopLoss) CloseBasket(buys);
      if(sellBasket.stopLoss!=0 && ask>=sellBasket.stopLoss) CloseBasket(sells);
   }
   if(Trail_Mode==mode_Virt) {
      if(buyBasket.trailingActive && bid<=buyBasket.trailingStop && bid>buyBasket.trailingStop-100*_Point) CloseBasket(buys);
      if(sellBasket.trailingActive && ask>=sellBasket.trailingStop && ask<sellBasket.trailingStop+100*_Point) CloseBasket(sells);
   }
}

void ApplyBrokerStops() {
   if(TP_Mode==mode_Virt && SL_Mode==mode_Virt && Trail_Mode==mode_Virt) return;
   // Use the terminal's position order; buys and sells may be interleaved.
   for(int i=0;i<PositionsTotal();i++) {
      ulong ticket=PositionGetTicket(i);
      if(ticket==0 || !IsManagedPosition()) continue;
      bool isBuy=PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY;
      SideBasket basket;
      if(isBuy) basket=buyBasket;
      else basket=sellBasket;
      double tp=TP_Mode==mode_Real?basket.takeProfit:0;
      double sl=SL_Mode==mode_Real?basket.stopLoss:0;
      if(Trail_Mode==mode_Real && basket.trailingActive) {
         if(isBuy) sl=MathMax(sl,basket.trailingStop);
         else if(sl==0 || basket.trailingStop<sl) sl=basket.trailingStop;
      }
      tp=NormalizeDouble(tp,_Digits);
      sl=NormalizeDouble(sl,_Digits);
      if(NormalizeDouble(PositionGetDouble(POSITION_SL),_Digits)==sl && NormalizeDouble(PositionGetDouble(POSITION_TP),_Digits)==tp) continue;
      MqlTradeRequest request= {
      };
      MqlTradeResult result= {
      };
      request.action=TRADE_ACTION_SLTP;
      request.comment="t.me/jonavyFxTrade";
      request.position=ticket;
      request.symbol=_Symbol;
      request.sl=sl;
      request.tp=tp;
      bool sent=OrderSend(request,result);
      if(!sent) Print("Stop modification failed: ",GetLastError()," / ",result.retcode);
   }
}

void ProcessOverlap() {
   // Endpoint collection must not mutate the signal latches or trailing state.
   ManagedPosition currentBuys[],currentSells[];
   SideBasket buySnapshot= {
   },sellSnapshot= {
   };
   for(int i=0;i<PositionsTotal();i++) {
      if(PositionGetTicket(i)==0 || !IsManagedPosition()) continue;
      if(PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY) AppendPosition(currentBuys,buySnapshot);
      else AppendPosition(currentSells,sellSnapshot);
   }
   ApplyOverlap(currentBuys,buyBasket.count);
   ApplyOverlap(currentSells,sellBasket.count);
}

// Panel state uses the standard string-array file format, including legacy imports.
#include <Arrays/ArrayString.mqh>
string objectPrefix,stateFile;
enum CloseSelection {
   CLOSE_NONE=-1, CLOSE_BUYS=0, CLOSE_SELLS=1, CLOSE_ALL=2
};
int panelX,panelY;
CloseSelection pendingCloseSide=CLOSE_NONE;
double manualLot;
bool panelReady=false;
string ObjectNameFor(const string role) {
   return objectPrefix+role;
}

string BoolText(bool value) {
   return value?"true":"false";
}

void SavePanelState() {
   CArrayString fields;
   fields.Add(IntegerToString(panelX));
   fields.Add(IntegerToString(panelY));
   fields.Add(BoolText(allowBuy));
   fields.Add(BoolText(allowSell));
   fields.Add(BoolText(allowNewCycle));
   fields.Add(BoolText(blockBuy));
   fields.Add(BoolText(blockSell));
   fields.Add(DoubleToString(manualLot,2));
   int file=FileOpen(stateFile,FILE_WRITE|FILE_BIN|FILE_ANSI);
   if(file==INVALID_HANDLE) {
      Print("Panel state could not be saved: ",GetLastError());
      return;
   }
   bool saved=fields.Save(file);
   FileClose(file);
   if(!saved) Print("Panel state write was incomplete.");
}

void LoadPanelState() {
   panelX=X1_;
   panelY=Y1_;
   manualLot=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN);
   stateFile="pro-fx.cc_community_BlackDragon_"+_Symbol+"_"+IntegerToString(Magic)+"_v13.bin";
   string fileName=stateFile;
   if(!FileIsExist(fileName)) fileName=_Symbol+"_"+IntegerToString(Magic)+"_BD_v06.bin";
   int file=FileOpen(fileName,FILE_READ|FILE_BIN|FILE_ANSI);
   if(file!=INVALID_HANDLE) {
      CArrayString fields;
      bool loaded=fields.Load(file);
      FileClose(file);
      if(loaded && fields.Total()>=8) {
         panelX=(int)StringToInteger(fields.At(0));
         panelY=(int)StringToInteger(fields.At(1));
         allowBuy=fields.At(2)!="false";
         allowSell=fields.At(3)!="false";
         allowNewCycle=fields.At(4)!="false";
         blockBuy=fields.At(5)!="false";
         blockSell=fields.At(6)!="false";
         manualLot=StringToDouble(fields.At(7));
      }
   }
   SavePanelState();
}

void SetObjectText(string role,string value) {
   string name=ObjectNameFor(role);
   if(ObjectGetString(0,name,OBJPROP_TEXT)!=value) ObjectSetString(0,name,OBJPROP_TEXT,value);
}

void PlaceObject(string role,ENUM_OBJECT kind,int x,int y,int width,int height,ENUM_BASE_CORNER corner=CORNER_LEFT_UPPER) {
   string name=ObjectNameFor(role);
   if(ObjectFind(0,name)<0) ObjectCreate(0,name,kind,0,0,0);
   ObjectSetInteger(0,name,OBJPROP_CORNER,corner);
   ObjectSetInteger(0,name,OBJPROP_XDISTANCE,x);
   ObjectSetInteger(0,name,OBJPROP_YDISTANCE,y);
   if(width>0) ObjectSetInteger(0,name,OBJPROP_XSIZE,width);
   if(height>0) ObjectSetInteger(0,name,OBJPROP_YSIZE,height);
   ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,name,OBJPROP_HIDDEN,true);
}

void PanelLabel(string role,int x,int y,string value) {
   PlaceObject(role,OBJ_LABEL,x,y,0,0);
   string name=ObjectNameFor(role);
   ObjectSetInteger(0,name,OBJPROP_ANCHOR,ANCHOR_LEFT);
   ObjectSetInteger(0,name,OBJPROP_COLOR,ColorText);
   ObjectSetInteger(0,name,OBJPROP_FONTSIZE,FontSizeMark);
   ObjectSetString(0,name,OBJPROP_FONT,FontNameMark);
   SetObjectText(role,value);
}

void PanelButton(string role,int x,int y,int width,int height,string value,color background,ENUM_BASE_CORNER corner=CORNER_LEFT_UPPER) {
   PlaceObject(role,OBJ_BUTTON,x,y,width,height,corner);
   string name=ObjectNameFor(role);
   ObjectSetInteger(0,name,OBJPROP_COLOR,ColorButt);
   ObjectSetInteger(0,name,OBJPROP_BGCOLOR,background);
   ObjectSetInteger(0,name,OBJPROP_BORDER_COLOR,clrNONE);
   ObjectSetInteger(0,name,OBJPROP_FONTSIZE,FontSizeButt);
   ObjectSetString(0,name,OBJPROP_FONT,FontNameButt);
   ObjectSetInteger(0,name,OBJPROP_STATE,false);
   SetObjectText(role,value);
}

double DailyClosedProfit() {
   datetime now=TimeCurrent();
   datetime start=StringToTime(TimeToString(now,TIME_DATE));
   double profit=0;
   if(!HistorySelect(start,now+1)) return 0;
   for(int i=HistoryDealsTotal()-1;i>=0;i--) {
      ulong ticket=HistoryDealGetTicket(i);
      if(ticket==0 || HistoryDealGetInteger(ticket,DEAL_MAGIC)!=Magic || HistoryDealGetString(ticket,DEAL_SYMBOL)!=_Symbol) continue;
      if(HistoryDealGetInteger(ticket,DEAL_ENTRY)==DEAL_ENTRY_OUT) profit+=HistoryDealGetDouble(ticket,DEAL_PROFIT)+HistoryDealGetDouble(ticket,DEAL_SWAP)+HistoryDealGetDouble(ticket,DEAL_COMMISSION);
   }
   return profit;
}

void DrawPriceLevel(string role,string title,double price,color lineColor,int width) {
   string name=ObjectNameFor(role),text=ObjectNameFor(role+"Text");
   if(ObjectFind(0,name)<0) ObjectCreate(0,name,OBJ_HLINE,0,0,price);
   ObjectMove(0,name,0,0,price);
   ObjectSetInteger(0,name,OBJPROP_COLOR,lineColor);
   ObjectSetInteger(0,name,OBJPROP_WIDTH,width);
   ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false);
   int first=(int)ChartGetInteger(0,CHART_FIRST_VISIBLE_BAR)-2;
   datetime at=iTime(_Symbol,PERIOD_CURRENT,MathMax(0,first));
   if(ObjectFind(0,text)<0) ObjectCreate(0,text,OBJ_TEXT,0,at,price);
   ObjectMove(0,text,0,at,price);
   ObjectSetString(0,text,OBJPROP_TEXT,title);
   ObjectSetInteger(0,text,OBJPROP_COLOR,lineColor);
   ObjectSetInteger(0,text,OBJPROP_ANCHOR,ANCHOR_LEFT_UPPER);
   ObjectSetInteger(0,text,OBJPROP_SELECTABLE,false);
}

void DrawBasketLevels() {
   DrawPriceLevel("BuyAverage","Breakeven Buy",buyBasket.average,clrOrange,1);
   DrawPriceLevel("SellAverage","Breakeven Sell",sellBasket.average,clrOrange,1);
   DrawPriceLevel("BuyTarget","TP Buy",buyBasket.takeProfit,clrGreen,2);
   DrawPriceLevel("SellTarget","TP Sell",sellBasket.takeProfit,clrGreen,2);
   DrawPriceLevel("BuyStop","SL Buy",buyBasket.stopLoss,clrRed,2);
   DrawPriceLevel("SellStop","SL Sell",sellBasket.stopLoss,clrRed,2);
   DrawPriceLevel("BuyTrail",buyBasket.trailingActive?"Trailing stop buy":"Trailing stop buy start",buyBasket.trailingStop,clrSalmon,1);
   DrawPriceLevel("SellTrail",sellBasket.trailingActive?"Trailing stop sell":"Trailing stop sell start",sellBasket.trailingStop,clrSalmon,1);
}

void UpdatePanel() {
   if(!panelReady) return;
   SetObjectText("BuyEnabled",allowBuy?"BUY ON":"BUY OFF");
   SetObjectText("SellEnabled",allowSell?"SELL ON":"SELL OFF");
   SetObjectText("BuyPaused",blockBuy?"PAUSE ON":"PAUSE OFF");
   SetObjectText("SellPaused",blockSell?"PAUSE ON":"PAUSE OFF");
   ObjectSetInteger(0,ObjectNameFor("NewCycle"),OBJPROP_BGCOLOR,allowNewCycle?clrDarkViolet:clrRed);
   SetObjectText("BuyProfit","Buy profit: "+DoubleToString(buyBasket.profit,2));
   SetObjectText("SellProfit","Sell profit: "+DoubleToString(sellBasket.profit,2));
   SetObjectText("DailyProfit","Daily profit: "+DoubleToString(DailyClosedProfit(),2));
   DrawBasketLevels();
}

void CreatePanel() {
   PlaceObject("Background",OBJ_RECTANGLE_LABEL,panelX,panelY,725,60);
   string bg=ObjectNameFor("Background");
   ObjectSetInteger(0,bg,OBJPROP_BGCOLOR,cCIP);
   ObjectSetInteger(0,bg,OBJPROP_COLOR,clrBlack);
   ObjectSetInteger(0,bg,OBJPROP_SELECTABLE,true);
   PanelLabel("Name",panelX+5,panelY+17," Black Dragon");
   PanelButton("BuyEnabled",panelX+140,panelY+5,80,25,allowBuy?"BUY ON":"BUY OFF",clrGreen);
   PanelButton("CloseBuy",panelX+220,panelY+5,100,25,"CLOSE BUY",clrGreen);
   PanelButton("BuyPaused",panelX+320,panelY+5,100,25,blockBuy?"PAUSE ON":"PAUSE OFF",clrGreen);
   PanelButton("SellEnabled",panelX+433,panelY+5,80,25,allowSell?"SELL ON":"SELL OFF",clrOrange);
   PanelButton("CloseSell",panelX+513,panelY+5,100,25,"CLOSE SELL",clrOrange);
   PanelButton("SellPaused",panelX+613,panelY+5,100,25,blockSell?"PAUSE ON":"PAUSE OFF",clrOrange);
   PanelButton("NewCycle",panelX+613,panelY+34,100,22,"NEW CYCLE",allowNewCycle?clrDarkViolet:clrRed);
   PanelLabel("BuyProfit",panelX+5,panelY+45,"Buy profit: 0");
   PanelLabel("SellProfit",panelX+205,panelY+45,"Sell profit: 0");
   PanelLabel("DailyProfit",panelX+405,panelY+45,"Daily profit: 0");
   PanelButton("OpenBuy",5,30,80,25,"Open Buy",clrGreen,CORNER_LEFT_LOWER);
   PanelButton("OpenSell",135,30,80,25,"Open Sell",clrOrange,CORNER_LEFT_LOWER);
   int chartHeight=(int)ChartGetInteger(0,CHART_HEIGHT_IN_PIXELS);
   PlaceObject("ManualLot",OBJ_EDIT,200,chartHeight-32,50,27);
   string edit=ObjectNameFor("ManualLot");
   ObjectSetInteger(0,edit,OBJPROP_BGCOLOR,clrWhite);
   ObjectSetInteger(0,edit,OBJPROP_COLOR,clrBlack);
   ObjectSetInteger(0,edit,OBJPROP_ALIGN,ALIGN_CENTER);
   ObjectSetInteger(0,edit,OBJPROP_FONTSIZE,FontSizeButt);
   ObjectSetString(0,edit,OBJPROP_TEXT,DoubleToString(manualLot,2));
   panelReady=true;
   UpdatePanel();
   ChartRedraw();
}

void ProcessPendingClose() {
   if(pendingCloseSide<0) return;
   if(MaxSpred!=0 && SymbolInfoInteger(_Symbol,SYMBOL_SPREAD)>MaxSpred) return;
   int side=pendingCloseSide;
   pendingCloseSide=CLOSE_NONE;
   double profit=0,lastPrice=-1;
   ENUM_POSITION_TYPE lastSide=POSITION_TYPE_BUY;
   for(int i=PositionsTotal()-1;i>=0;i--) {
      ulong ticket=PositionGetTicket(i);
      if(ticket==0 || !IsManagedPosition()) continue;
      if(side!=CLOSE_ALL && PositionGetInteger(POSITION_TYPE)!=side) continue;
      ManagedPosition position[];
      SideBasket snapshot= {
      };
      AppendPosition(position,snapshot);
      lastSide=position[0].side;
      lastPrice=ClosePosition(ticket);
      if(lastPrice==-1) pendingCloseSide=(CloseSelection)side;
      else {
         profit+=position[0].profit;
         DrawClosedPosition(position[0],lastPrice);
      }
   }
   if(lastPrice!=-1) DrawClosedProfit(profit,lastPrice,lastSide);
   RefreshBaskets();
   UpdatePanel();
}

bool ButtonPressed(string role) {
   return (bool)ObjectGetInteger(0,ObjectNameFor(role),OBJPROP_STATE);
}

void ReleaseButton(string role) {
   ObjectSetInteger(0,ObjectNameFor(role),OBJPROP_STATE,false);
}

void OnChartEvent(const int id,const long &lparam,const double &dparam,const string &sparam) {
   if(!panelReady) return;
   bool changed=false;
   if(sparam==ObjectNameFor("BuyEnabled") && ButtonPressed("BuyEnabled")) {
      allowBuy=!allowBuy;
      ReleaseButton("BuyEnabled");
      changed=true;
   }
   if(sparam==ObjectNameFor("SellEnabled") && ButtonPressed("SellEnabled")) {
      allowSell=!allowSell;
      ReleaseButton("SellEnabled");
      changed=true;
   }
   if(sparam==ObjectNameFor("BuyPaused") && ButtonPressed("BuyPaused")) {
      blockBuy=!blockBuy;
      ReleaseButton("BuyPaused");
      changed=true;
   }
   if(sparam==ObjectNameFor("SellPaused") && ButtonPressed("SellPaused")) {
      blockSell=!blockSell;
      ReleaseButton("SellPaused");
      changed=true;
   }
   if(sparam==ObjectNameFor("NewCycle") && ButtonPressed("NewCycle")) {
      allowNewCycle=!allowNewCycle;
      ReleaseButton("NewCycle");
      changed=true;
   }
   if(changed) {
      UpdatePanel();
      SavePanelState();
   }
   // Chart callbacks place the lot editor between the two manual-order buttons.
   ObjectSetInteger(0,ObjectNameFor("ManualLot"),OBJPROP_XDISTANCE,85);
   ObjectSetInteger(0,ObjectNameFor("ManualLot"),OBJPROP_YDISTANCE,ChartGetInteger(0,CHART_HEIGHT_IN_PIXELS)-32);
   if(sparam==ObjectNameFor("Background")) {
      panelX=(int)ObjectGetInteger(0,sparam,OBJPROP_XDISTANCE);
      panelY=(int)ObjectGetInteger(0,sparam,OBJPROP_YDISTANCE);
      SavePanelState();
      CreatePanel();
      ObjectSetInteger(0,ObjectNameFor("ManualLot"),OBJPROP_XDISTANCE,85);
   }
   if(sparam==ObjectNameFor("ManualLot")) {
      manualLot=StringToDouble(ObjectGetString(0,sparam,OBJPROP_TEXT));
      manualLot=MathMax(SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN),MathMin(SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX),manualLot));
      ObjectSetString(0,sparam,OBJPROP_TEXT,DoubleToString(manualLot,2));
      SavePanelState();
   }
   if(sparam==ObjectNameFor("OpenBuy") && ButtonPressed("OpenBuy")) {
      OpenPosition(ORDER_TYPE_BUY,StringToDouble(ObjectGetString(0,ObjectNameFor("ManualLot"),OBJPROP_TEXT)));
      Sleep(300);
      ReleaseButton("OpenBuy");
   }
   if(sparam==ObjectNameFor("OpenSell") && ButtonPressed("OpenSell")) {
      OpenPosition(ORDER_TYPE_SELL,StringToDouble(ObjectGetString(0,ObjectNameFor("ManualLot"),OBJPROP_TEXT)));
      Sleep(300);
      ReleaseButton("OpenSell");
   }
   if(ButtonPressed("CloseBuy")) {
      pendingCloseSide=CLOSE_BUYS;
      ProcessPendingClose();
      Sleep(300);
      ReleaseButton("CloseBuy");
   }
   if(ButtonPressed("CloseSell")) {
      pendingCloseSide=CLOSE_SELLS;
      ProcessPendingClose();
      Sleep(300);
      ReleaseButton("CloseSell");
   }
   ChartRedraw();
}

void RemovePanel() {
   ObjectsDeleteAll(0,objectPrefix);
   for(int i=0;i<ArraySize(profitResources);i++) ResourceFree(profitResources[i]);
   ArrayResize(profitResources,0);
   panelReady=false;
}

enum NewsImportance {
   NEWS_LOW=1, NEWS_MEDIUM=2, NEWS_HIGH=3
};
struct CalendarEvent {
   datetime time;
   string currency,description;
   NewsImportance importance;
};
CalendarEvent newsEvents[];
string baseCurrency,quoteCurrency;
int newsDay=0,brokerHourOffset=0;
datetime newsBar=0;
bool firstNewsDay=true,newsAllowsTrading=true;
void NewsMessage(string role,string text,color textColor) {
   if(MQLInfoInteger(MQL_OPTIMIZATION)) return;
   string name=ObjectNameFor(role);
   if(ObjectFind(0,name)<0) ObjectCreate(0,name,OBJ_LABEL,0,0,0);
   ObjectSetInteger(0,name,OBJPROP_XDISTANCE,ChartGetInteger(0,CHART_WIDTH_IN_PIXELS)/2);
   ObjectSetInteger(0,name,OBJPROP_YDISTANCE,ChartGetInteger(0,CHART_HEIGHT_IN_PIXELS)/2);
   ObjectSetInteger(0,name,OBJPROP_COLOR,textColor);
   ObjectSetInteger(0,name,OBJPROP_ANCHOR,ANCHOR_CENTER);
   ObjectSetInteger(0,name,OBJPROP_FONTSIZE,FontSizeMark);
   ObjectSetString(0,name,OBJPROP_FONT,FontNameMark);
   ObjectSetString(0,name,OBJPROP_TEXT,text);
   ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false);
   ChartRedraw();
}

bool ReadDownloadedPage(string filename,const char &bytes[],string &html) {
   int file=FileOpen(filename,FILE_WRITE|FILE_BIN);
   if(file==INVALID_HANDLE) return false;
   uint written=FileWriteArray(file,bytes);
   FileClose(file);
   if(written==0 || ArraySize(bytes)<=1000) return false;
   file=FileOpen(filename,FILE_READ|FILE_TXT|FILE_ANSI);
   if(file==INVALID_HANDLE) return false;
   html="";
   while(!FileIsEnding(file)) html+=FileReadString(file);
   FileClose(file);
   return true;
}

bool FetchClockOffset() {
   string url="https://www.worldtimeserver.com/current_time_in_UTC.aspx";
   string filename=IntegerToString(ChartID())+"_time.txt",headers,html;
   char body[],response[];
   for(int attempt=0;attempt<3;attempt++) {
      FileDelete(filename);
      ResetLastError();
      int status=WebRequest("GET",url,"","",60000,body,0,response,headers);
      if(status==-1) {
         if(attempt==2) {
            Alert("Add URL https://www.worldtimeserver.com");
            return false;
         }
         continue;
      }
      if(!ReadDownloadedPage(filename,response,html)) continue;
      int marker=StringFind(html,"UTC/GMT is");
      string clockText=StringSubstr(html,marker+53,5);
      MqlDateTime utc,server;
      TimeToStruct(StringToTime(clockText),utc);
      TimeToStruct(TimeCurrent(),server);
      brokerHourOffset=server.hour-utc.hour;
      if(brokerHourOffset<0) brokerHourOffset+=24;
      return true;
   }
   // A short clock response preserves the previously observed hour offset.
   return true;
}

string CalendarTimestamp(string text) {
   return StringSubstr(text,0,4)+"."+StringSubstr(text,5,2)+"."+StringSubstr(text,8,2)+" "+ StringSubstr(text,11,2)+":"+StringSubstr(text,14,4);
}

int ParseCalendarPage(string html) {
   int start=StringFind(html,"pageStartAt>")+12;
   int end=StringFind(html,"</tbody>");
   string rows=StringSubstr(html,start,end-start+8);
   int cursor=0,previous=0;
   for(int i=0;i<400;i++) {
      ArrayResize(newsEvents,i+1);
      ZeroMemory(newsEvents[i]);
      int p=StringFind(rows,"event_timestamp",cursor),stamp=p+17;
      if(stamp<previous) return ArraySize(newsEvents);
      previous=stamp;
      int q=StringFind(rows,"onclick",stamp);
      string rawTime=StringSubstr(rows,stamp,q-p-19);
      int flag=StringFind(rows,"flagCur",stamp),cell=StringFind(rows,"</td",flag);
      string currency=StringSubstr(rows,cell-3,3);
      int title=StringFind(rows,"title",cell),volatility=StringFind(rows,"Volatility",title+7);
      string impact=StringSubstr(rows,title+7,volatility-title-8);
      int eventName=StringFind(rows,"left event",title+7)+12;
      int spanEnd=StringFind(rows,"<span",eventName)-6,tdEnd=StringFind(rows,"</td",eventName);
      int nameEnd=(spanEnd>stamp && spanEnd<tdEnd)?spanEnd:tdEnd;
      newsEvents[i].time=StringToTime(CalendarTimestamp(rawTime))+brokerHourOffset*3600;
      newsEvents[i].currency=currency;
      newsEvents[i].description=currency+" "+StringSubstr(rows,eventName,nameEnd-eventName);
      newsEvents[i].importance=impact=="Low"?NEWS_LOW:(impact=="Moderate"?NEWS_MEDIUM:NEWS_HIGH);
      cursor=title+7;
   }
   return ArraySize(newsEvents);
}

bool RelevantCurrency(const CalendarEvent &event) {
   return event.currency==baseCurrency || event.currency==quoteCurrency;
}

bool ImpactEnabled(NewsImportance importance) {
   if(importance==NEWS_HIGH) return Imp1Draw;
   if(importance==NEWS_MEDIUM) return Imp2Draw;
   return Imp3Draw;
}

color ImpactColor(NewsImportance importance) {
   if(importance==NEWS_HIGH) return clrRed;
   if(importance==NEWS_MEDIUM) return clrBlue;
   return clrGreen;
}

void DrawNews() {
   ObjectsDeleteAll(0,ObjectNameFor("NEWS"));
   for(int importance=NEWS_LOW;importance<=NEWS_HIGH;importance++) {
      if(!ImpactEnabled((NewsImportance)importance)) continue;
      for(int i=0;i<ArraySize(newsEvents);i++) {
         if(newsEvents[i].importance!=importance || !RelevantCurrency(newsEvents[i])) continue;
         string name=ObjectNameFor("NEWS"+TimeToString(newsEvents[i].time,TIME_DATE|TIME_MINUTES));
         if(ObjectFind(0,name)<0) ObjectCreate(0,name,OBJ_VLINE,0,newsEvents[i].time,0);
         ObjectSetInteger(0,name,OBJPROP_COLOR,ImpactColor(newsEvents[i].importance));
         ObjectSetInteger(0,name,OBJPROP_BACK,true);
         ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false);
         ObjectSetInteger(0,name,OBJPROP_HIDDEN,true);
         ObjectSetInteger(0,name,OBJPROP_ZORDER,importance-1);
         ObjectSetString(0,name,OBJPROP_TOOLTIP,newsEvents[i].description);
      }
   }
}

void LoadNews() {
   if(ArraySize(newsEvents)>0) {
      ObjectDelete(0,ObjectNameFor("NewsWait"));
      return;
   }
   ObjectDelete(0,ObjectNameFor("NewsStop"));
   NewsMessage("NewsWait","Please wait...",clrGray);
   string url="https://sslecal2.investing.com/",filename=IntegerToString(ChartID())+".txt",headers,html;
   char body[],response[];
   for(int attempt=0;attempt<3;attempt++) {
      FileDelete(filename);
      ResetLastError();
      int status=WebRequest("GET",url,"User-Agent: Mozilla/4.0\r\n",120000,body,response,headers);
      if(status==-1) {
         if(attempt==2) Alert("Add URL https://sslecal2.investing.com/");
         continue;
      }
      if(!ReadDownloadedPage(filename,response,html)) continue;
      if(!FetchClockOffset()) break;
      int count=ParseCalendarPage(html);
      if(count==0 || count==400) continue;
      DrawNews();
      break;
   }
   ObjectDelete(0,ObjectNameFor("NewsWait"));
}

void InitializeNewsCurrencies() {
   int start=0;
   if(StringLen(_Symbol)>6 && StringGetCharacter(_Symbol,0)>91) start=StringLen(_Symbol)-6;
   baseCurrency=StringSubstr(_Symbol,start,3);
   quoteCurrency=StringSubstr(_Symbol,start+3,3);
}

// News suspends entries and additions; exits and position management continue.
bool UpdateNewsGate() {
   newsAllowsTrading=true;
   if(MQLInfoInteger(MQL_TESTER) || MQLInfoInteger(MQL_OPTIMIZATION) || !Flag_Use_News) return true;
   MqlDateTime now;
   TimeToStruct(TimeCurrent(),now);
   if(newsDay!=now.day) {
      newsDay=now.day;
      if(firstNewsDay) {
         firstNewsDay=false;
         return false;
      }
      ObjectsDeleteAll(0,ObjectNameFor("NEWS"));
      ArrayResize(newsEvents,0);
      LoadNews();
   }
   datetime bar=iTime(_Symbol,PERIOD_CURRENT,0);
   if(newsBar!=bar) {
      newsBar=bar;
      LoadNews();
   }
   for(int importance=NEWS_HIGH;importance>=NEWS_LOW;importance--) {
      if(!ImpactEnabled((NewsImportance)importance)) continue;
      int before=importance==NEWS_HIGH?b3_:(importance==NEWS_MEDIUM?b2_:b1_);
      int after=importance==NEWS_HIGH?a3_:(importance==NEWS_MEDIUM?a2_:a1_);
      if((before|after)==0) continue;
      for(int i=0;i<ArraySize(newsEvents);i++) {
         if(newsEvents[i].importance!=importance || !RelevantCurrency(newsEvents[i])) continue;
         datetime at=newsEvents[i].time;
         bool preceding=at>=TimeCurrent() && at<=TimeCurrent()+before*60;
         bool following=at<=TimeCurrent() && at>=TimeCurrent()-after*60;
         if(preceding || following) {
            NewsMessage("NewsStop","NEWS STOP",ImpactColor((NewsImportance)importance));
            newsAllowsTrading=false;
         }
      }
   }
   if(newsAllowsTrading) ObjectDelete(0,ObjectNameFor("NewsStop"));
   return true;
}

int OnInit() {
   allowNewCycle=NewCycle_;
   allowBuy=Flag_Trade_Buy_;
   allowSell=Flag_Trade_Sell_;
   autoLot=Autolot_ && Autolotsize_!=0;
   initialLot=MathMax(Lot_Init_,SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN));
   maxLot=MaxLot_;
   if(maxLot<SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN) || maxLot>SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX)) maxLot=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX);
   lotMultiplier=Martin_<0?1:Martin_;
   tpPoints=TP_<0?100:TP_;
   slPoints=SL_<0?2000:SL_;
   trailStart=iTS<0?400:iTS;
   trailDistance=iTD;
   if(trailStart!=0 && (trailDistance<1 || trailDistance>=trailStart)) trailDistance=200;
   volumeDigits=(int)MathRound(MathAbs(MathLog(SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP))/MathLog(10.0)));
   long modes=SymbolInfoInteger(_Symbol,SYMBOL_FILLING_MODE);
   filling=(modes&SYMBOL_FILLING_FOK)!=0?ORDER_FILLING_FOK:((modes&SYMBOL_FILLING_IOC)!=0?ORDER_FILLING_IOC:ORDER_FILLING_RETURN);
   TesterHideIndicators(true);
   trendHandle=iRSI(_Symbol,TF_DB,50,PRICE_CLOSE);
   stochasticHandle=iStochastic(_Symbol,TF_Stoh,KPeriod,DPeriod,Slowing,MODE_LWMA,STO_CLOSECLOSE);
   TesterHideIndicators(false);
   if(trendHandle==INVALID_HANDLE || stochasticHandle==INVALID_HANDLE) return INIT_FAILED;
   objectPrefix="pro-fx.cc_community_BD_"+IntegerToString(ChartID())+"_";
   LoadPanelState();
   RefreshQuote();
   CreatePanel();
   InitializeNewsCurrencies();
   if(Flag_Use_News && !MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_OPTIMIZATION)) LoadNews();
   return INIT_SUCCEEDED;
}

void OnTick() {
   if(!UpdateNewsGate()) return;
   if(!MQLInfoInteger(MQL_TRADE_ALLOWED) || !TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !AccountInfoInteger(ACCOUNT_TRADE_ALLOWED) || SymbolInfoInteger(_Symbol,SYMBOL_TRADE_MODE)==SYMBOL_TRADE_MODE_DISABLED) return;
   if(pendingCloseSide>=0) {
      ProcessPendingClose();
      return;
   }
   UpdateSignals();
   RefreshQuote();
   // Overlap uses prior counts but fresh endpoints, before signal/trailing mutation.
   ProcessOverlap();
   RefreshQuote();
   RefreshBaskets();
   TryEntries();
   ApplyVirtualExits();
   ApplyBrokerStops();
   RefreshBaskets();
   UpdatePanel();
}

void OnDeinit(const int reason) {
   RemovePanel();
   if(trendHandle!=INVALID_HANDLE) IndicatorRelease(trendHandle);
   if(stochasticHandle!=INVALID_HANDLE) IndicatorRelease(stochasticHandle);
}