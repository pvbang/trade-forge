void ExportSelfCheck(int days)
{
   datetime end=BeaverReplay::asOf,start=end-days*86400;
   int mode=activeStrategy.g_activeMode;
   int file=FileOpen(StringFormat("Bober_SimTrades_M%d_sm%d_Panel.csv",mode,BeaverReplay::engine.g_effSmooth),FILE_CSV|FILE_WRITE|FILE_ANSI,';');
   if(file!=INVALID_HANDLE){
      FileWrite(file,"open_t","side","open_p","close_t","close_p","pips","magic","forced");
      for(int i=0;i<ArraySize(BeaverReplay::settled);i++){
         ulong t=BeaverReplay::settled[i];
         BeaverReplay::PaperOrder row=BeaverReplay::book[t];
         if(row.closed<=start || row.closed>end)continue;
         FileWrite(file,TimeToString(row.opened,TIME_DATE|TIME_SECONDS),row.type==ORDER_TYPE_BUY?"BUY":"SELL",DoubleToString(row.entry,_Digits),TimeToString(row.closed,TIME_DATE|TIME_SECONDS),DoubleToString(row.exit,_Digits),DoubleToString(BeaverReplay::Move(t,row.exit)/0.1,1),row.magic,0);
      }
      FileClose(file);
   }
   file=FileOpen("Bober_M1Bars.csv",FILE_CSV|FILE_WRITE|FILE_ANSI,';');
   if(file!=INVALID_HANDLE){
      FileWrite(file,"time","open","high","low","close","spread");
      for(int i=BeaverReplay::firstMinute;i<ArraySize(BeaverReplay::series[0].bars);i++){
         MqlRates b=BeaverReplay::series[0].bars[i];
         FileWrite(file,TimeToString(b.time,TIME_DATE|TIME_MINUTES),DoubleToString(b.open,_Digits),DoubleToString(b.high,_Digits),DoubleToString(b.low,_Digits),DoubleToString(b.close,_Digits),b.spread);
      }
      FileClose(file);
   }
   if(!HistorySelect(start,end))return;
   file=FileOpen(StringFormat("Bober_TesterOrders_M%d.csv",mode),FILE_CSV|FILE_WRITE|FILE_ANSI,';');
   if(file==INVALID_HANDLE)return;
   FileWrite(file,"setup","type","price","sl","tp","magic","state","done","expiry");
   for(int i=0;i<HistoryOrdersTotal();i++){
      ulong t=HistoryOrderGetTicket(i);if(t==0 || HistoryOrderGetString(t,ORDER_SYMBOL)!=_Symbol)continue;
      ENUM_ORDER_TYPE type=(ENUM_ORDER_TYPE)HistoryOrderGetInteger(t,ORDER_TYPE);
      if(type!=ORDER_TYPE_BUY_STOP && type!=ORDER_TYPE_SELL_STOP)continue;
      FileWrite(file,TimeToString((datetime)HistoryOrderGetInteger(t,ORDER_TIME_SETUP),TIME_DATE|TIME_SECONDS),type==ORDER_TYPE_BUY_STOP?"BUYSTOP":"SELLSTOP",DoubleToString(HistoryOrderGetDouble(t,ORDER_PRICE_OPEN),_Digits),DoubleToString(HistoryOrderGetDouble(t,ORDER_SL),_Digits),DoubleToString(HistoryOrderGetDouble(t,ORDER_TP),_Digits),HistoryOrderGetInteger(t,ORDER_MAGIC),HistoryOrderGetInteger(t,ORDER_STATE),TimeToString((datetime)HistoryOrderGetInteger(t,ORDER_TIME_DONE),TIME_DATE|TIME_SECONDS),HistoryOrderGetInteger(t,ORDER_TIME_EXPIRATION));
   }
   FileClose(file);
}
