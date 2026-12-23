// Historical bar data shared by the panel's independent preset runs.
namespace BeaverReplay
{
struct ReplaySeries
{
   MqlRates bars[];
   MqlRates current;
   int head;
};
ReplaySeries series[6];
const ENUM_TIMEFRAMES periods[]={PERIOD_M1,PERIOD_M15,PERIOD_M30,PERIOD_H1,PERIOD_H4,PERIOD_D1};
datetime asOf=0,now=0;
int firstMinute=0,minute=0,loadedDays=0;
double bid=0,ask=0,contractSize=100;
int spreadPoints=0;
int Frame(ENUM_TIMEFRAMES tf)
{
   switch(tf){case PERIOD_M15:return 1;case PERIOD_M30:return 2;case PERIOD_H1:return 3;case PERIOD_H4:return 4;case PERIOD_D1:return 5;}
   return 0;
}
int FindBar(const MqlRates &bars[],datetime when,int last)
{
   int left=0,right=last;
   while(left<=right){int mid=left+(right-left)/2;if(bars[mid].time<=when)left=mid+1;else right=mid-1;}
   return right;
}
bool LoadRates(datetime end,int days)
{
   if(days==loadedDays && end==asOf && ArraySize(series[0].bars)>0)return true;
   datetime start=end-days*86400;
   for(int f=0;f<6;f++)
   {
      int warmDays=f==0?5:f==1?55:f==5?120:130;
      datetime from=start-warmDays*86400;
      int got=CopyRates(_Symbol,periods[f],from,end,series[f].bars);
      if(got<2 || series[f].bars[0].time>from+4*86400 || series[f].bars[got-1].time<end-4*86400)return false;
   }
   firstMinute=FindBar(series[0].bars,start,ArraySize(series[0].bars)-1);
   if(firstMinute<0)firstMinute=0;
   if(series[0].bars[firstMinute].time<start)firstMinute++;
   if(firstMinute>=ArraySize(series[0].bars))return false;
   loadedDays=days;asOf=end;contractSize=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_CONTRACT_SIZE);
   return true;
}
void Rewind()
{
   minute=firstMinute;
   for(int f=0;f<6;f++){series[f].head=-1;ZeroMemory(series[f].current);}
}
void Quote(int index,int leg)
{
   MqlRates bar=series[0].bars[index];
   bool rising=bar.close>=bar.open;
   bid=leg==0?bar.open:leg==3?bar.close:((leg==1)==rising?bar.low:bar.high);
   spreadPoints=bar.spread;
   ask=NormalizeDouble(bid+spreadPoints*_Point,_Digits);
   now=bar.time+(leg==3?59:leg*20);
   for(int f=0;f<6;f++)
   {
      if(leg==0)
      {
         int h=series[f].head;
         if(h<0)h=FindBar(series[f].bars,now,ArraySize(series[f].bars)-1);
         else if(h+1<ArraySize(series[f].bars) && series[f].bars[h+1].time<=now)h++;
         if(h!=series[f].head && h>=0){
            series[f].head=h;series[f].current=series[f].bars[h];
            series[f].current.high=series[f].current.low=series[f].current.open;
         }
      }
      series[f].current.close=bid;
      series[f].current.high=MathMax(series[f].current.high,bid);
      series[f].current.low=MathMin(series[f].current.low,bid);
   }
}
double BarValue(ENUM_TIMEFRAMES tf,int shift,int field)
{
   int f=Frame(tf),h=series[f].head-shift;
   if(shift<0 || h<0)return 0;
   if(shift==0){switch(field){case 0:return series[f].current.open;case 1:return series[f].current.high;case 2:return series[f].current.low;default:return bid;}}
   switch(field){case 0:return series[f].bars[h].open;case 1:return series[f].bars[h].high;case 2:return series[f].bars[h].low;default:return series[f].bars[h].close;}
}
double BarOpen(string s,ENUM_TIMEFRAMES tf,int k){return BarValue(tf,k,0);}
double BarHigh(string s,ENUM_TIMEFRAMES tf,int k){return BarValue(tf,k,1);}
double BarLow(string s,ENUM_TIMEFRAMES tf,int k){return BarValue(tf,k,2);}
double BarClose(string s,ENUM_TIMEFRAMES tf,int k){return BarValue(tf,k,3);}
int BarCount(string s,ENUM_TIMEFRAMES tf){return series[Frame(tf)].head+1;}
datetime BarTime(string s,ENUM_TIMEFRAMES tf,int k){int f=Frame(tf),h=series[f].head-k;return k>=0 && h>=0?series[f].bars[h].time:0;}
int BarShift(string s,ENUM_TIMEFRAMES tf,datetime t,bool exact){int f=Frame(tf),h=FindBar(series[f].bars,t,series[f].head);return h<0 || (exact && series[f].bars[h].time!=t)?-1:series[f].head-h;}
int CopyValues(string s,ENUM_TIMEFRAMES tf,int start,int count,double &out[],int field)
{
   int n=MathMin(count,BarCount(s,tf)-start);if(n<=0 || ArrayResize(out,n)!=n)return -1;
   for(int i=0;i<n;i++)out[i]=BarValue(tf,start+n-1-i,field);return n;
}
int Highs(string s,ENUM_TIMEFRAMES tf,int start,int count,double &out[]){return CopyValues(s,tf,start,count,out,1);}
int Lows(string s,ENUM_TIMEFRAMES tf,int start,int count,double &out[]){return CopyValues(s,tf,start,count,out,2);}
int Times(string s,ENUM_TIMEFRAMES tf,int start,int count,datetime &out[]){int n=MathMin(count,BarCount(s,tf)-start);if(n<=0 || ArrayResize(out,n)!=n)return -1;for(int i=0;i<n;i++)out[i]=BarTime(s,tf,start+n-1-i);return n;}
int Rates(string s,ENUM_TIMEFRAMES tf,int start,int count,MqlRates &out[]){int f=Frame(tf);int n=MathMin(count,series[f].head+1-start);if(n<=0 || ArrayResize(out,n)!=n)return -1;for(int i=0;i<n;i++){int shift=start+n-1-i;if(shift==0)out[i]=series[f].current;else out[i]=series[f].bars[series[f].head-shift];}return n;}
long SeriesInfo(string s,ENUM_TIMEFRAMES tf,ENUM_SERIES_INFO_INTEGER prop){return BarTime(s,tf,0);}
datetime Clock(){return now;}
bool QuoteTick(string sym,MqlTick &q){ZeroMemory(q);q.time=now;q.time_msc=(long)now*1000;q.bid=bid;q.ask=ask;q.last=bid;return bid>0;}
double SymbolDouble(string s,ENUM_SYMBOL_INFO_DOUBLE prop){if(prop==SYMBOL_BID)return bid;if(prop==SYMBOL_ASK)return ask;return SymbolInfoDouble(s,prop);}
long SymbolInteger(string s,ENUM_SYMBOL_INFO_INTEGER prop){if(prop==SYMBOL_SPREAD)return spreadPoints;return SymbolInfoInteger(s,prop);}
}
