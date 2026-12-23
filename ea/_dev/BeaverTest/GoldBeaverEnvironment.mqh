#include "GoldBeaverReplayMarket.mqh"
#include "GoldBeaverReplayBroker.mqh"
// Each strategy instance chooses its broker when constructed.
class CBeaverEnvironment
{
private:
   bool paper;
   CTrade trade;
public:
   CBeaverEnvironment(bool historical) { paper=historical; }
   bool Historical() const { return paper; }
   bool DeletePending(ulong t) {return paper?BeaverReplay::Cancel(t):trade.OrderDelete(t);}
   void SetMagic(ulong magic) {if(!paper)trade.SetExpertMagicNumber(magic);}
   double BarOpen(string s,ENUM_TIMEFRAMES tf,int k) {return paper?BeaverReplay::BarOpen(s,tf,k):iOpen(s,tf,k);}
   double BarHigh(string s,ENUM_TIMEFRAMES tf,int k) {return paper?BeaverReplay::BarHigh(s,tf,k):iHigh(s,tf,k);}
   double BarLow(string s,ENUM_TIMEFRAMES tf,int k) {return paper?BeaverReplay::BarLow(s,tf,k):iLow(s,tf,k);}
   double BarClose(string s,ENUM_TIMEFRAMES tf,int k) {return paper?BeaverReplay::BarClose(s,tf,k):iClose(s,tf,k);}
   datetime BarTime(string s,ENUM_TIMEFRAMES tf,int k) {return paper?BeaverReplay::BarTime(s,tf,k):iTime(s,tf,k);}
   int BarShift(string s,ENUM_TIMEFRAMES tf,datetime t,bool exact) {return paper?BeaverReplay::BarShift(s,tf,t,exact):iBarShift(s,tf,t,exact);}
   int BarCount(string s,ENUM_TIMEFRAMES tf) {return paper?BeaverReplay::BarCount(s,tf):iBars(s,tf);}
   int Times(string s,ENUM_TIMEFRAMES tf,int start,int count,datetime &out[]) {return paper?BeaverReplay::Times(s,tf,start,count,out):CopyTime(s,tf,start,count,out);}
   int Highs(string s,ENUM_TIMEFRAMES tf,int start,int count,double &out[]) {return paper?BeaverReplay::Highs(s,tf,start,count,out):CopyHigh(s,tf,start,count,out);}
   int Lows(string s,ENUM_TIMEFRAMES tf,int start,int count,double &out[]) {return paper?BeaverReplay::Lows(s,tf,start,count,out):CopyLow(s,tf,start,count,out);}
   int Rates(string s,ENUM_TIMEFRAMES tf,int start,int count,MqlRates &out[]) {return paper?BeaverReplay::Rates(s,tf,start,count,out):CopyRates(s,tf,start,count,out);}
   long SeriesInfo(string s,ENUM_TIMEFRAMES tf,ENUM_SERIES_INFO_INTEGER prop) {return paper?BeaverReplay::SeriesInfo(s,tf,prop):SeriesInfoInteger(s,tf,prop);}
   bool QuoteTick(string sym,MqlTick &q) {return paper?BeaverReplay::QuoteTick(sym,q):SymbolInfoTick(sym,q);}
   long SymbolInteger(string s,ENUM_SYMBOL_INFO_INTEGER prop) {return paper?BeaverReplay::SymbolInteger(s,prop):SymbolInfoInteger(s,prop);}
   double SymbolDouble(string s,ENUM_SYMBOL_INFO_DOUBLE prop) {return paper?BeaverReplay::SymbolDouble(s,prop):SymbolInfoDouble(s,prop);}
   bool Submit(MqlTradeRequest &q,MqlTradeResult &r) {return paper?BeaverReplay::Submit(q,r):OrderSend(q,r);}
   bool SelectPending(ulong t) {return paper?BeaverReplay::SelectPending(t):OrderSelect(t);}
   bool SelectPosition(ulong t) {return paper?BeaverReplay::SelectPosition(t):PositionSelectByTicket(t);}
   int OpenCount() {return paper?BeaverReplay::OpenCount():PositionsTotal();}
   int PendingCount() {return paper?BeaverReplay::PendingCount():OrdersTotal();}
   long PositionInteger(ENUM_POSITION_PROPERTY_INTEGER k) {return paper?BeaverReplay::PositionInteger(k):PositionGetInteger(k);}
   string PositionString(ENUM_POSITION_PROPERTY_STRING k) {return paper?BeaverReplay::PositionString(k):PositionGetString(k);}
   double PositionDouble(ENUM_POSITION_PROPERTY_DOUBLE k) {return paper?BeaverReplay::PositionDouble(k):PositionGetDouble(k);}
   ulong PositionTicket(int i) {return paper?BeaverReplay::PositionTicket(i):PositionGetTicket(i);}
   long OrderInteger(ENUM_ORDER_PROPERTY_INTEGER k) {return paper?BeaverReplay::OrderInteger(k):OrderGetInteger(k);}
   double OrderDouble(ENUM_ORDER_PROPERTY_DOUBLE k) {return paper?BeaverReplay::OrderDouble(k):OrderGetDouble(k);}
   string OrderString(ENUM_ORDER_PROPERTY_STRING k) {return paper?BeaverReplay::OrderString(k):OrderGetString(k);}
   ulong OrderTicket(int i) {return paper?BeaverReplay::OrderTicket(i):OrderGetTicket(i);}
   bool PastOrder(ulong t) {return paper?BeaverReplay::PastOrder(t):HistoryOrderSelect(t);}
   long PastOrderInteger(ulong t,ENUM_ORDER_PROPERTY_INTEGER k) {return paper?BeaverReplay::PastOrderInteger(t,k):HistoryOrderGetInteger(t,k);}
   bool SelectHistory(datetime from,datetime to) {return paper?BeaverReplay::SelectHistory(from,to):HistorySelect(from,to);}
   bool SelectPositionHistory(long t) {return paper?BeaverReplay::SelectPositionHistory(t):HistorySelectByPosition(t);}
   int DealCount() {return paper?BeaverReplay::DealCount():HistoryDealsTotal();}
   long DealInteger(ulong d,ENUM_DEAL_PROPERTY_INTEGER k) {return paper?BeaverReplay::DealInteger(d,k):HistoryDealGetInteger(d,k);}
   ulong DealTicket(int i) {return paper?BeaverReplay::DealTicket(i):HistoryDealGetTicket(i);}
   double DealDouble(ulong d,ENUM_DEAL_PROPERTY_DOUBLE k) {return paper?BeaverReplay::DealDouble(d,k):HistoryDealGetDouble(d,k);}
   double Funds(ENUM_ACCOUNT_INFO_DOUBLE k) {return paper?BeaverReplay::Funds(k):AccountInfoDouble(k);}
   int Environment(ENUM_MQL_INFO_INTEGER k) {return paper?BeaverReplay::Environment(k):MQLInfoInteger(k);}
   datetime Clock() {return paper?BeaverReplay::Clock():TimeCurrent();}
   datetime ClockGMT() {return paper?BeaverReplay::Clock():TimeGMT();}
};
