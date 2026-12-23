#property strict
#property version "4.000"
#property copyright "richartdonk"
#property description "Decompile @richartdonk và bạns"

#include <Trade/Trade.mqh>

input group "=== 1. CÀI ĐẶT LOT & HỆ SỐ NHÂN ==="
input double InpLot=0.01;                  // Lot khởi đầu
input double InpLotMultiplier=3.0;         // Hệ số nhân lot cho lệnh DCA
input double InpMaxLot=50.0;               // Lot tối đa cho phép
input group "=== 2. CÀI ĐẶT LỢI NHUẬN & TRAILING ==="
input double InpTargetProfitUSD=10;       // Ngưỡng lợi nhuận USD
input int InpTrailingDist=300;             // Khoảng cách trailing stop (points)
input int InpInitialFlip=2000;             // Khoảng cách đặt lệnh chờ đảo chiều (points)
input int InpSlippage=20;                  // Độ trượt giá cho phép (points)
input group "=== 3. GIỜ GIAO DỊCH ==="
input int InpStartHour=0;                  // Giờ bắt đầu giao dịch (0-23)
input int InpEndHour=24;                   // Giờ kết thúc giao dịch (0-24)
input group "=== 4. HỆ THỐNG CHUNG ==="
input int InpMagic=112233;                 // Magic number

CTrade trade;
bool profit_protection=false;
bool expiry_reported=false;
string expiration_date="2099.03.04";

void DeletePendingOrders()
{
   for(int i=OrdersTotal()-1;i>=0;--i)
   {
      ulong ticket=OrderGetTicket(i);
      if(OrderSelect(ticket) && OrderGetInteger(ORDER_MAGIC)==InpMagic)
         trade.OrderDelete(ticket);
   }
}

void OpenMarket(const ENUM_ORDER_TYPE side,const double requested_lot)
{
   trade.SetExpertMagicNumber((ulong)InpMagic);
   trade.SetDeviationInPoints((ulong)InpSlippage);
   double price=SymbolInfoDouble(_Symbol,side==ORDER_TYPE_BUY?SYMBOL_ASK:SYMBOL_BID);
   double step=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);
   double lot=MathFloor(requested_lot/step)*step;
   if(lot<SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN))
      lot=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN);
   if(side==ORDER_TYPE_BUY)
      trade.Buy(lot,_Symbol,price,0.0,0.0,"Decompile Tele @richartdonk");
   else
      trade.Sell(lot,_Symbol,price,0.0,0.0,"Decompile Tele @richartdonk");
}

void OnTick()
{
   if(TimeCurrent()>=StringToTime(expiration_date))
   {
      if(!expiry_reported)
      {
         Print("!!! CRITICAL: EA HAS EXPIRED. PLEASE CONTACT PROVIDER. !!!");
         expiry_reported=true;
      }
      DeletePendingOrders();
      return;
   }

   MqlDateTime now;
   TimeCurrent(now);
   if(now.hour<InpStartHour || now.hour>=InpEndHour)
      return;

   int position_count=0;
   for(int i=PositionsTotal()-1;i>=0;--i)
   {
      ulong ticket=PositionGetTicket(i);
      if(PositionSelectByTicket(ticket) && PositionGetInteger(POSITION_MAGIC)==InpMagic)
         ++position_count;
   }
   int order_count=0;
   for(int i=OrdersTotal()-1;i>=0;--i)
   {
      ulong ticket=OrderGetTicket(i);
      if(OrderSelect(ticket) && OrderGetInteger(ORDER_MAGIC)==InpMagic)
         ++order_count;
   }

   if(position_count==0)
   {
      if(order_count>0)
         DeletePendingOrders();
      profit_protection=false;
      double opening=iOpen(_Symbol,_Period,1);
      double closing=iClose(_Symbol,_Period,1);
      if(closing>opening)
      {
         Print("Bullish Candle detected: Opening Buy...");
         OpenMarket(ORDER_TYPE_BUY,InpLot);
      }
      else if(closing<opening)
      {
         Print("Bearish Candle detected: Opening Sell...");
         OpenMarket(ORDER_TYPE_SELL,InpLot);
      }
      return;
   }

   if(position_count>0 && order_count==0)
   {
      for(int i=PositionsTotal()-1;i>=0;--i)
      {
         ulong ticket=PositionGetTicket(i);
         if(!PositionSelectByTicket(ticket) || PositionGetInteger(POSITION_MAGIC)!=InpMagic)
            continue;
         double volume=PositionGetDouble(POSITION_VOLUME);
         ENUM_POSITION_TYPE side=(ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
         double opening=PositionGetDouble(POSITION_PRICE_OPEN);
         double next_lot=MathMin(NormalizeDouble(volume*InpLotMultiplier,2),InpMaxLot);
         double step=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);
         next_lot=MathFloor(next_lot/step)*step;
         double offset=InpInitialFlip*_Point;
         double price=NormalizeDouble(opening+(side==POSITION_TYPE_BUY?-offset:offset),_Digits);
         double bid=SymbolInfoDouble(_Symbol,SYMBOL_BID);
         double ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK);
         DeletePendingOrders();
         if(side==POSITION_TYPE_SELL && ask<price)
         {
            trade.SetExpertMagicNumber((ulong)InpMagic);
            trade.BuyStop(next_lot,price,_Symbol,0.0,0.0,ORDER_TIME_GTC,0.0,"Decompile Tele @richartdonk");
         }
         else if(side==POSITION_TYPE_BUY && price<bid)
         {
            trade.SetExpertMagicNumber((ulong)InpMagic);
            trade.SellStop(next_lot,price,_Symbol,0.0,0.0,ORDER_TIME_GTC,0.0,"Decompile Tele @richartdonk");
         }
         else
            OpenMarket(side==POSITION_TYPE_BUY?ORDER_TYPE_SELL:ORDER_TYPE_BUY,next_lot);
         break;
      }
   }

   double total_profit=0.0;
   int losing_positions=0;
   for(int i=PositionsTotal()-1;i>=0;--i)
   {
      ulong ticket=PositionGetTicket(i);
      if(!PositionSelectByTicket(ticket) || PositionGetInteger(POSITION_MAGIC)!=InpMagic)
         continue;
      total_profit=total_profit+(PositionGetDouble(POSITION_PROFIT)+PositionGetDouble(POSITION_SWAP))
                   +PositionGetDouble((ENUM_POSITION_PROPERTY_DOUBLE)8);
      if(PositionGetDouble(POSITION_PROFIT)<0.0)
         ++losing_positions;
   }
   if(total_profit>=InpTargetProfitUSD && losing_positions>0)
   {
      for(int i=PositionsTotal()-1;i>=0;--i)
      {
         ulong ticket=PositionGetTicket(i);
         if(PositionSelectByTicket(ticket) && PositionGetInteger(POSITION_MAGIC)==InpMagic
            && PositionGetDouble(POSITION_PROFIT)<0.0)
            trade.PositionClose(ticket);
      }
      profit_protection=true;
      DeletePendingOrders();
   }
   if(!profit_protection && (losing_positions>0 || PositionsTotal()<=0))
      return;

   double bid=SymbolInfoDouble(_Symbol,SYMBOL_BID);
   double ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK);
   for(int i=PositionsTotal()-1;i>=0;--i)
   {
      ulong ticket=PositionGetTicket(i);
      if(!PositionSelectByTicket(ticket) || PositionGetInteger(POSITION_MAGIC)!=InpMagic)
         continue;
      double old_sl=PositionGetDouble(POSITION_SL);
      double opening=PositionGetDouble(POSITION_PRICE_OPEN);
      ENUM_POSITION_TYPE side=(ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      double sl;
      if(side==POSITION_TYPE_BUY)
      {
         sl=NormalizeDouble(bid-InpTrailingDist*_Point,_Digits);
         if(sl<=opening || (old_sl!=0.0 && sl<=old_sl+(_Point+_Point)))
            continue;
      }
      else
      {
         sl=NormalizeDouble(ask+InpTrailingDist*_Point,_Digits);
         if(opening<=sl || (old_sl!=0.0 && old_sl-(_Point+_Point)<=sl))
            continue;
      }
      trade.PositionModify(ticket,sl,0.0);
   }
}