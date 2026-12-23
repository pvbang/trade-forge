namespace BeaverReplay
{
struct PaperOrder
{
   ulong ticket,magic;
   ENUM_ORDER_TYPE type;
   ENUM_ORDER_STATE state;
   datetime placed,expires,opened,closed;
   double entry,exit,sl,tp,lots;
   string comment;
};
PaperOrder book[];
ulong pending[],opened[],settled[];
ulong selectedOrder=0,selectedPos=0,historyPos=0;
double balance=10000;
void ResetBook()
{
   ArrayResize(book,1);ZeroMemory(book[0]);ArrayFree(pending);ArrayFree(opened);ArrayFree(settled);
   selectedPos=selectedOrder=historyPos=0;balance=10000;
}
void AppendTicket(ulong &list[],ulong t){int n=ArraySize(list);ArrayResize(list,n+1,128);list[n]=t;}
bool RemoveTicket(ulong &list[],ulong t){for(int i=0;i<ArraySize(list);i++)if(list[i]==t){ArrayRemove(list,i,1);return true;}return false;}
int OpenCount(){return ArraySize(opened);}
int PendingCount(){return ArraySize(pending);}
bool Valid(ulong t){return t>0 && t<(ulong)ArraySize(book);}
bool SelectPending(ulong t){if(!Valid(t) || book[t].state!=ORDER_STATE_PLACED)return false;selectedOrder=t;return true;}
bool SelectPosition(ulong t){if(!Valid(t) || book[t].opened==0 || book[t].closed!=0)return false;selectedPos=t;return true;}
ulong PositionTicket(int i){if(i<0 || i>=OpenCount())return 0;selectedPos=opened[i];return selectedPos;}
ulong OrderTicket(int i){if(i<0 || i>=PendingCount())return 0;selectedOrder=pending[i];return selectedOrder;}
long PositionInteger(ENUM_POSITION_PROPERTY_INTEGER k){switch(k){case POSITION_MAGIC:return (long)book[selectedPos].magic;case POSITION_TIME:return book[selectedPos].opened;case POSITION_TYPE:return book[selectedPos].type==ORDER_TYPE_BUY?POSITION_TYPE_BUY:POSITION_TYPE_SELL;default:return (long)selectedPos;}}
string PositionString(ENUM_POSITION_PROPERTY_STRING k){return k==POSITION_SYMBOL?_Symbol:book[selectedPos].comment;}
double PositionDouble(ENUM_POSITION_PROPERTY_DOUBLE k){switch(k){case POSITION_PRICE_OPEN:return book[selectedPos].entry;case POSITION_SL:return book[selectedPos].sl;case POSITION_TP:return book[selectedPos].tp;case POSITION_VOLUME:return book[selectedPos].lots;}return 0;}
long OrderInteger(ENUM_ORDER_PROPERTY_INTEGER k){switch(k){case ORDER_MAGIC:return (long)book[selectedOrder].magic;case ORDER_TIME_EXPIRATION:return book[selectedOrder].expires;case ORDER_TIME_SETUP:return book[selectedOrder].placed;case ORDER_TYPE:return book[selectedOrder].type;}return 0;}
string OrderString(ENUM_ORDER_PROPERTY_STRING k){return k==ORDER_SYMBOL?_Symbol:book[selectedOrder].comment;}
double OrderDouble(ENUM_ORDER_PROPERTY_DOUBLE k){if(k==ORDER_VOLUME_CURRENT)return book[selectedOrder].lots;if(k==ORDER_PRICE_CURRENT)return book[selectedOrder].type==ORDER_TYPE_BUY_STOP || book[selectedOrder].type==ORDER_TYPE_BUY_LIMIT?ask:bid;return book[selectedOrder].entry;}
bool PastOrder(ulong t){return Valid(t) && book[t].state!=ORDER_STATE_PLACED;}
long PastOrderInteger(ulong t,ENUM_ORDER_PROPERTY_INTEGER k){return Valid(t)?(long)book[t].state:0;}
bool SelectHistory(datetime from,datetime to){historyPos=0;return true;}
bool SelectPositionHistory(long t){historyPos=(ulong)t;return Valid(historyPos);}
int DealCount(){return Valid(historyPos)?(book[historyPos].closed?2:1):0;}
ulong DealTicket(int i){return Valid(historyPos)?2*historyPos+(i==1?1:0):0;}
long DealInteger(ulong d,ENUM_DEAL_PROPERTY_INTEGER k){if(k==DEAL_POSITION_ID)return (long)(d/2);if(k==DEAL_ENTRY)return ((d&1)!=0)?DEAL_ENTRY_OUT:DEAL_ENTRY_IN;return 0;}
double DealDouble(ulong d,ENUM_DEAL_PROPERTY_DOUBLE k){if(!Valid(d/2) || k!=DEAL_PRICE)return 0;return ((d&1)!=0)?book[d/2].exit:book[d/2].entry;}
double ExitPrice(ulong t){return book[t].type==ORDER_TYPE_BUY?bid:ask;}
double Move(ulong t,double px){return (px-book[t].entry)*(book[t].type==ORDER_TYPE_BUY?1:-1);}
double Funds(ENUM_ACCOUNT_INFO_DOUBLE k)
{
   if(k==ACCOUNT_BALANCE)return balance;
   double val=balance;
   for(int i=0;i<OpenCount();i++){ulong t=opened[i];val+=Move(t,ExitPrice(t))*book[t].lots*contractSize;
      if(k==ACCOUNT_MARGIN_FREE){double used=0;if(OrderCalcMargin(book[t].type,_Symbol,book[t].lots,book[t].entry,used))val-=used;}}
   return val;
}
bool Cancel(ulong t){if(!SelectPending(t))return false;book[t].state=ORDER_STATE_CANCELED;return RemoveTicket(pending,t);}
void Fill(ulong t,bool buy,double px)
{
   book[t].type=buy?ORDER_TYPE_BUY:ORDER_TYPE_SELL;book[t].entry=px;book[t].opened=now;
   book[t].state=ORDER_STATE_FILLED;AppendTicket(opened,t);
}
void CloseAt(ulong t,double px){book[t].closed=now;book[t].exit=px;balance+=Move(t,px)*book[t].lots*contractSize;RemoveTicket(opened,t);AppendTicket(settled,t);}
void MatchQuote()
{
   for(int i=PendingCount()-1;i>=0;i--){
      ulong t=pending[i];if(book[t].expires>0 && now>=book[t].expires){Cancel(t);continue;}
      ENUM_ORDER_TYPE side=book[t].type;bool buy=side==ORDER_TYPE_BUY_LIMIT || side==ORDER_TYPE_BUY_STOP;
      double px=buy?ask:bid,trigger=book[t].entry;
      bool hit=side==ORDER_TYPE_BUY_STOP?px>=trigger:side==ORDER_TYPE_SELL_STOP?px<=trigger:side==ORDER_TYPE_BUY_LIMIT?px<=trigger:px>=trigger;
      if(hit){RemoveTicket(pending,t);Fill(t,buy,trigger);}
   }
   for(int i=OpenCount()-1;i>=0;i--){
      ulong t=opened[i];double px=ExitPrice(t),sl=book[t].sl,tp=book[t].tp;bool buy=book[t].type==ORDER_TYPE_BUY;
      if(sl>0 && (buy?px<=sl:px>=sl))CloseAt(t,sl);
      else if(tp>0 && (buy?px>=tp:px<=tp))CloseAt(t,tp);
   }
}
bool Submit(MqlTradeRequest &q,MqlTradeResult &r)
{
   ZeroMemory(r);r.retcode=TRADE_RETCODE_INVALID;
   switch(q.action){
   case TRADE_ACTION_REMOVE: if(!Cancel(q.order))return false;break;
   case TRADE_ACTION_SLTP: if(!SelectPosition(q.position))return false;book[q.position].sl=q.sl;book[q.position].tp=q.tp;break;
   case TRADE_ACTION_DEAL:
   case TRADE_ACTION_PENDING:
      if(q.position){if(!SelectPosition(q.position))return false;r.price=ExitPrice(q.position);CloseAt(q.position,r.price);break;}
      if(q.volume<=0 || q.price<=0)return false;
      {
         int n=ArraySize(book);if(ArrayResize(book,n+1,256)!=n+1)return false;
         book[n].ticket=n;book[n].magic=q.magic;book[n].type=q.type;book[n].placed=now;book[n].expires=q.expiration;
         book[n].opened=0;book[n].closed=0;book[n].entry=q.price;book[n].exit=0;book[n].sl=q.sl;book[n].tp=q.tp;
         book[n].lots=q.volume;book[n].comment=q.comment;r.order=n;r.price=q.price;
         if(q.action==TRADE_ACTION_PENDING){book[n].state=ORDER_STATE_PLACED;AppendTicket(pending,n);}
         else {r.deal=n;Fill(n,q.type==ORDER_TYPE_BUY,q.type==ORDER_TYPE_BUY?ask:bid);}
      }
      break;
   default:return false;
   }
   r.retcode=q.action==TRADE_ACTION_PENDING?TRADE_RETCODE_PLACED:TRADE_RETCODE_DONE;return true;
}
int Environment(ENUM_MQL_INFO_INTEGER k){if(k==MQL_TESTER || k==MQL_TRADE_ALLOWED)return 1;return 0;}
}
