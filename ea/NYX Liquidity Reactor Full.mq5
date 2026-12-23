#property version "1.10"
#property description "NYX Liquidity Reactor | structure entry"

input string divider_general="------------- General -------------";
input int TRADE_MAGIC_ID=5;
input string divider_risk="------------- Lot Size & Risk -------------";
input bool auto_lot_sizing=true;
input int risk_level_mode=1;
input double manual_lot_amount=0.01;
input bool enable_risk_tune=false;
input double tune_intensity=10.0;
input bool currency_is_yen=false;
input string divider_exits="------------- TP / SL / Trailing -------------";
input int tp=1800;
input int sl=4200;
input bool trailing_stop_function=true;
input int trailing_stop=750;
input int trailing_step=20;
input string divider_filters="------------- Trading Filters -------------";
input bool allow_friday_ops=true;
input int spread_limit_pts=500;
input string divider_news="------------- News Filter -------------";
input bool stop_for_news=false;
input int news_filter_depth=0;
input string watch_pairs_csv="EUR,USD";
input int lock_before_min=35;
input int lock_after_min=35;
input string divider_prop="------------- Prop Firm Protection -------------";
input bool use_prop_limits=false;
input double dd_limit_day_pct=5.0;
input double dd_limit_total_pct=10.0;
input string divider_display="------------- Chart Display -------------";
input int InpTheme=0;
input int InpFx=1;
input bool InpChartTheme=true;
input int InpHudDock=0;
input double InpUiScale=1.0;
input double InpTesterBps=2.0;


double digitFactor;

bool InTradeSession()
{
   if(SymbolInfoInteger(_Symbol,SYMBOL_TRADE_MODE)==SYMBOL_TRADE_MODE_DISABLED) return false;
   MqlDateTime clock;
   datetime now=TimeTradeServer(clock),from,to;
   long seconds=now%86400;
   for(uint session=0;SymbolInfoSessionTrade(_Symbol,(ENUM_DAY_OF_WEEK)clock.day_of_week,session,from,to);session++)
      if(seconds>=from && seconds<to) return true;
   return false;
}

// Pick an immediate filling mode the symbol supports. Leaving type_filling at
// its zero default requests FOK, which brokers that allow only IOC reject with
// retcode 10030 (Unsupported filling mode).
ENUM_ORDER_TYPE_FILLING FillingMode()
{
   long allowed=SymbolInfoInteger(_Symbol,SYMBOL_FILLING_MODE);
   if((allowed&SYMBOL_FILLING_FOK)!=0) return ORDER_FILLING_FOK;
   if((allowed&SYMBOL_FILLING_IOC)!=0) return ORDER_FILLING_IOC;
   return ORDER_FILLING_RETURN;
}

int VolumeDigits(double step)
{
   for(int digits=0;digits<9;digits++)
      if(MathAbs(step* MathPow(10,digits)-MathRound(step*MathPow(10,digits)))<1e-8) return digits;
   return 9;
}

double OrderVolume(const ENUM_ORDER_TYPE side,const double price)
{
   double step=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);
   if(step<=0) return 0;
   double balance=AccountInfoDouble(ACCOUNT_BALANCE);
   if(currency_is_yen)
   {
      double conversion=0;
      for(int i=0;i<SymbolsTotal(false);i++)
      {
         string pair=SymbolName(i,false);
         if(StringFind(pair,"USDJPY")<0) continue;
         conversion=SymbolInfoDouble(pair,SYMBOL_BID);
         if(conversion>0) break;
      }
      if(conversion<=0) return 0;
      balance/=conversion;
   }
   const double standard[]={1,3,4,6,19};
   const double yen[]={1,3,4,6,14};
   double factor=0.01;
   if(risk_level_mode>=0 && risk_level_mode<5)
      factor=currency_is_yen ? yen[risk_level_mode] : standard[risk_level_mode];
   int digits=VolumeDigits(step);
   double vol=auto_lot_sizing ? NormalizeDouble(factor/100000.0*balance,digits) : manual_lot_amount;
   double minVol=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN);
   double maxVol=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX);
   double margin;
   if(!OrderCalcMargin(side,_Symbol,1,price,margin) || margin<=0) return 0;
   maxVol=MathMin(maxVol,AccountInfoDouble(ACCOUNT_MARGIN_FREE)*0.9/margin);
   double limit=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_LIMIT);
   if(limit>0)
   {
      for(int i=0;i<PositionsTotal();i++)
         if(PositionGetTicket(i)>0 && PositionGetString(POSITION_SYMBOL)==_Symbol)
            limit-=PositionGetDouble(POSITION_VOLUME);
      maxVol=MathMin(maxVol,limit);
   }
   if(maxVol<minVol) return 0;
   return NormalizeDouble(MathFloor(MathMin(maxVol,MathMax(minVol,vol))/step+1e-9)*step,digits);
}


datetime propDay;
double openingBalance;
bool newsBlocked;
int newsBarCount=-1;

bool DayCapReached()
{
   if(!use_prop_limits) return false;
   datetime start=iTime(_Symbol,PERIOD_D1,0);
   for(int i=PositionsTotal()-1;i>=0;i--)
      if(PositionGetTicket(i)>0 && PositionGetInteger(POSITION_MAGIC)==TRADE_MAGIC_ID &&
         PositionGetInteger(POSITION_TIME)>=start) return true;
   if(!HistorySelect(start,TimeCurrent())) return false;
   for(int i=HistoryDealsTotal()-1;i>=0;i--)
   {
      ulong deal=HistoryDealGetTicket(i);
      if(deal && HistoryDealGetInteger(deal,DEAL_MAGIC)==TRADE_MAGIC_ID &&
         HistoryDealGetInteger(deal,DEAL_TYPE)<=DEAL_TYPE_SELL) return true;
   }
   return false;
}

// Compare equity with the balance first seen on this D1 bar and with the current
// balance. Exceeding either percentage triggers a market close for each managed ticket.
void EnforceDrawdown()
{
   if(!use_prop_limits) return;
   double balance=AccountInfoDouble(ACCOUNT_BALANCE),equity=AccountInfoDouble(ACCOUNT_EQUITY);
   datetime day=iTime(_Symbol,PERIOD_D1,0);
   if(day!=propDay) {propDay=day;openingBalance=balance;}
   if(balance<=0 || openingBalance<=0) return;
   if((openingBalance-equity)/openingBalance*100<=dd_limit_day_pct &&
      (balance-equity)/balance*100<=dd_limit_total_pct) return;
   for(int i=PositionsTotal()-1;i>=0;i--)
   {
      ulong ticket=PositionGetTicket(i);
      if(!ticket || PositionGetInteger(POSITION_MAGIC)!=TRADE_MAGIC_ID ||
         PositionGetString(POSITION_SYMBOL)!=_Symbol) continue;
      MqlTradeRequest request={};
      MqlTradeResult result={};
      request.action=TRADE_ACTION_DEAL;
      request.position=ticket;
      request.magic=(ulong)TRADE_MAGIC_ID;
      request.symbol=_Symbol;
      request.volume=PositionGetDouble(POSITION_VOLUME);
      request.type=PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY?ORDER_TYPE_SELL:ORDER_TYPE_BUY;
      request.price=SymbolInfoDouble(_Symbol,request.type==ORDER_TYPE_BUY?SYMBOL_ASK:SYMBOL_BID);
      request.deviation=100;
      request.type_filling=FillingMode();
      if(!OrderSend(request,result)) Print("NYX close ",result.retcode," ",result.comment);
   }
}

string EventField(const string &item,const string key)
{
   string prefix="\""+key+"\":\"";
   int a=StringFind(item,prefix);
   if(a<0) return "";
   a+=StringLen(prefix);
   int b=StringFind(item,"\"",a);
   if(b<a) return "";
   return StringSubstr(item,a,b-a);
}
void RefreshNews()
{
   if(!stop_for_news) return;
   int bars=iBars(_Symbol,PERIOD_CURRENT);
   if(bars==newsBarCount) return;
   newsBarCount=bars;
   char payload[],data[];
   string headers;
   newsBlocked=false;
   int code=WebRequest("GET","https://nfs.faireconomy.media/ff_calendar_thisweek.json","",5000,payload,data,headers);
   if(code!=200) return;
   string json=CharArrayToString(data,0,WHOLE_ARRAY,CP_UTF8);
   int from=0;
   datetime now=TimeCurrent();
   while(true)
   {
      int a=StringFind(json,"{",from);
      int b=StringFind(json,"}",a+1);
      if(a<0 || b<a) break;
      from=b+1;
      string item=StringSubstr(json,a,b-a+1);
      string impact=EventField(item,"impact"),country=EventField(item,"country");
      if(country=="" || StringFind(watch_pairs_csv,country)<0) continue;
      if(impact!="High" && !(news_filter_depth>=1 && impact=="Medium") &&
         !(news_filter_depth==2 && impact=="Low")) continue;
      string iso=EventField(item,"date");
      if(StringLen(iso)<16) continue;
      string stamp=StringSubstr(iso,0,19);
      StringReplace(stamp,"-",".");StringReplace(stamp,"T"," ");
      datetime eventTime=StringToTime(stamp);
      if(now>=eventTime-lock_before_min*60 && now<=eventTime+lock_after_min*60)
      { newsBlocked=true;break; }
   }
}


// All three entry paths use these filters. A position with the same symbol and
// magic number blocks another entry. Buys use the ask and sells use the bid.
void Enter(const ENUM_ORDER_TYPE side)
{
   if(newsBlocked || DayCapReached() || SymbolInfoInteger(_Symbol,SYMBOL_SPREAD)>spread_limit_pts) return;
   MqlDateTime clock;
   TimeCurrent(clock);
   if(!allow_friday_ops && clock.day_of_week==5) return;
   for(int i=0;i<PositionsTotal();i++)
      if(PositionGetTicket(i)>0 && PositionGetString(POSITION_SYMBOL)==_Symbol &&
         PositionGetInteger(POSITION_MAGIC)==TRADE_MAGIC_ID) return;
   MqlTick quote;
   if(!SymbolInfoTick(_Symbol,quote)) return;
   bool buy=(side==ORDER_TYPE_BUY);
   double price=NormalizeDouble(buy?quote.ask:quote.bid,_Digits);
   double volume=OrderVolume(side,price);
   if(volume<=0) return;
   double unit=(buy?1:-1)*digitFactor*_Point;
   MqlTradeRequest request={};
   MqlTradeResult result={};
   request.action=TRADE_ACTION_DEAL;
   request.magic=(ulong)TRADE_MAGIC_ID;
   request.symbol=_Symbol;
   request.type=side;
   request.volume=volume;
   request.price=price;
   request.sl=price-unit*sl;
   request.tp=price+unit*tp;
   request.deviation=100;
   request.type_filling=FillingMode();
   request.comment=buy?"NYX Liquidity Reactor Buy":"NYX Liquidity Reactor Sell";
   if(!OrderSend(request,result)) Print("NYX entry ",result.retcode," ",result.comment);
}

// Move the stop on this ticket and send its current take-profit back to MT5.
void ModifyStop(ulong ticket,double newStop,double target)
{
   MqlTradeRequest request={};
   MqlTradeResult result={};
   request.action=TRADE_ACTION_SLTP;
   request.position=ticket;
   request.symbol=_Symbol;
   request.magic=(ulong)TRADE_MAGIC_ID;
   request.sl=newStop;
   request.tp=target;
   if(!OrderSend(request,result)) Print("NYX modification ",result.retcode," ",result.comment);
}

// Once the bid (buy) or ask (sell) moves beyond the trailing distance from entry,
// check the step against the old stop with a one-point allowance. Both the new
// stop and the existing target must clear the broker's minimum stop distance.
void TrailPositions()
{
   if(!trailing_stop_function || PositionsTotal()==0 || !InTradeSession()) return;
   MqlTick tick;
   if(!SymbolInfoTick(_Symbol,tick)) return;
   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   double trail=trailing_stop*digitFactor*point;
   double threshold=(trailing_stop*digitFactor+trailing_step*digitFactor-1.0)*point;
   double minDistance=SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL)*_Point;
   for(int i=0;i<PositionsTotal();i++)
   {
      ulong ticket=PositionGetTicket(i);
      if(ticket==0 || PositionGetString(POSITION_SYMBOL)!=_Symbol ||
         PositionGetInteger(POSITION_MAGIC)!=TRADE_MAGIC_ID) continue;
      double open=PositionGetDouble(POSITION_PRICE_OPEN);
      double stop=PositionGetDouble(POSITION_SL);
      double target=PositionGetDouble(POSITION_TP);
      if(PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY)
      {
         double newStop=tick.bid-trail;
         double bid=NormalizeDouble(tick.bid,_Digits);
         if(tick.bid-open>trail && tick.bid-threshold>stop &&
            bid-newStop>minDistance && target-bid>minDistance)
            ModifyStop(ticket,newStop,target);
      }
      else
      {
         double newStop=tick.ask+trail;
         double ask=NormalizeDouble(tick.ask,_Digits);
         if(open-tick.ask>trail && (stop>threshold+tick.ask || stop==0) &&
            ask-target>minDistance && newStop-ask>minDistance)
            ModifyStop(ticket,newStop,target);
      }
   }
}


// ---- Market structure and liquidity sweeps ----
// Track M15 swing highs and lows from oldest to newest. The last array element
// is the forming candle. The previous element is the latest closed candle.
datetime lastM15;
int lastBreak;
bool lastChange;
bool setupLong,setupShort;
double rangeHigh,rangeLow;
MqlRates recent[];

bool Pivot(const MqlRates &bars[],const int i,const bool high,int depth)
{
   double level=high?bars[i].high:bars[i].low;
   for(int k=1;k<=depth;k++)
      if(high ? (bars[i-k].high>level || bars[i+k].high>=level)
              : (bars[i-k].low<level || bars[i+k].low<=level)) return false;
   return true;
}

// Confirm a swing only after depth bars have closed on its right. Count its first
// closing-price break once. A break on the latest closed bar sets the entry direction.
void ComputeStructure(const MqlRates &bars[],const int n,int depth,int &signal,bool &change,int &trend)
{
   int index[96],dir[96],count=0;
   double level[96];
   for(int i=depth;i<n-1-depth;i++)
   {
      bool hi=Pivot(bars,i,true,depth),lo=Pivot(bars,i,false,depth);
      if(!hi && !lo) continue;
      int side=(hi && lo)?(count==0?1:-dir[count-1]):(hi?1:-1);
      double price=side>0?bars[i].high:bars[i].low;
      if(count>0 && side==dir[count-1])
      {
         if(side*(price-level[count-1])>0) {index[count-1]=i;level[count-1]=price;}
         continue;
      }
      if(count==96)
      {
         for(int j=1;j<count;j++) {index[j-1]=index[j];level[j-1]=level[j];dir[j-1]=dir[j];}
         count--;
      }
      index[count]=i;level[count]=price;dir[count++]=side;
   }
   int next=0,high=-1,low=-1;
   trend=0;signal=0;change=false;
   bool broken[96]={};
   for(int i=0;i<n-1;i++)
   {
      while(next<count && index[next]+depth<=i)
      {
         if(dir[next]>0) high=next; else low=next;
         next++;
      }
      if(high>=0 && !broken[high] && bars[i].close>level[high])
      {
         if(i==n-2) {signal=1;change=trend<0;}
         trend=1;broken[high]=true;
      }
      if(low>=0 && !broken[low] && bars[i].close<level[low])
      {
         if(i==n-2) {signal=-1;change=trend>0;}
         trend=-1;broken[low]=true;
      }
   }
}

// A sweep takes out an earlier high or low. The confirmation candle must close
// back across that level, either on the sweep candle or within the next two bars.
// Multiplying by side lets the same comparisons handle both directions.
bool SweptLevel(int sweep,int confirm,int side,double &level)
{
   int n=ArraySize(recent);
   double extreme=side>0?recent[sweep].high:-recent[sweep].low;
   double close=side*recent[confirm].close;
   double between=DBL_MAX;
   for(int i=sweep;i<confirm;i++) between=MathMin(between,side*recent[i].close);
   int best=-1,selected=-1;
   double bestLevel=-DBL_MAX;
   int first=MathMax(0,sweep-96);
   for(int i=sweep-1;i>=first;i--)
   {
      double previous=side>0?recent[i].high:-recent[i].low;
      if(previous>=extreme) return selected>=0;
      if(best>=0 && previous<bestLevel) continue;
      if(close<previous && between>=previous && i>=3 && i+3<=n-2 && Pivot(recent,i,side>0,3))
      {
         selected=i;level=side*previous;
      }
      if(previous>bestLevel) {best=i;bestLevel=previous;}
   }
   if(selected>=0) return true;
   if(sweep<96 || best<0 || best>sweep-4 || close>=bestLevel || between<bestLevel) return false;
   level=side*bestLevel;
   return true;
}

// On a new M15 bar, compare the last close with the 3-day and 100-day averages.
// For a long, it must be above the slow average and below the fast one. For a
// short, reverse those tests. Look back 48 closed bars for a qualifying sweep.
void StructureEntry(datetime now)
{
   datetime bar=iTime(_Symbol,PERIOD_M15,0);
   if(bar<=0 || bar==lastM15) return;
   int n=CopyRates(_Symbol,PERIOD_M15,0,270,recent);
   if(n<60 || recent[n-1].time!=bar) return;
   datetime previous=lastM15;
   lastM15=bar;
   int oldest=MathMax(0,n-96);
   rangeHigh=recent[oldest].high;
   rangeLow=recent[oldest].low;
   for(int i=MathMax(0,n-96)+1;i<n;i++)
   {rangeHigh=MathMax(rangeHigh,recent[i].high);rangeLow=MathMin(rangeLow,recent[i].low);}
   int trend=0;
   ComputeStructure(recent,n,3,lastBreak,lastChange,trend);
   setupLong=false;setupShort=false;
   if(n<157) return;
   MqlRates days[];
   if(CopyRates(_Symbol,PERIOD_D1,(datetime)(bar-bar%86400-1),100,days)!=100) return;
   double slow=0,fast=0;
   for(int i=0;i<100;i++) {slow+=days[i].close; if(i>=97) fast+=days[i].close;}
   slow/=100;fast/=3;
   double close=recent[n-2].close;
   bool longBias=close>slow && close<fast,shortBias=close<slow && close>fast;
   if(!longBias && !shortBias) return;
   double width=(rangeHigh-rangeLow)*0.70;
   int side=longBias?-1:1;
   for(int confirm=n-2;confirm>n-2-48;confirm--)
   {
      for(int sweep=confirm;sweep>=MathMax(1,confirm-2);sweep--)
      {
         double level=0;
         if(!SweptLevel(sweep,confirm,side,level)) continue;
         if(side<0 ? level>rangeLow+width : level<rangeHigh-width) continue;
         setupLong=longBias;setupShort=shortBias;
         // Entries need a matching break on the previously observed M15 bar and
         // must arrive within the first 45 seconds or the first eight ticks of the new bar.
         if(lastBreak==-side && recent[n-2].time==previous &&
            (now-bar<=45 || recent[n-1].tick_volume<9))
            Enter(lastBreak>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL);
         return;
      }
   }
}


// ---- Chart panel and trade desk ----
// The trade desk, range overlays and banner share one bitmap on the chart.
// Drawing primitives from the MT5 Standard Library, Canvas.mqh.
// Copyright 2000-2026, MetaQuotes Ltd.  www.mql5.com
class CCanvas
{
private:
   long m_chart_id;
   string m_objname,m_rcname;
   ENUM_OBJECT m_objtype;
   int m_width,m_height;
   ENUM_COLOR_FORMAT m_format;
   uint m_pixels[];

public:
   CCanvas() : m_chart_id(0),m_objname(NULL),m_rcname(NULL),m_objtype(WRONG_VALUE),
               m_width(0),m_height(0),m_format(COLOR_FORMAT_XRGB_NOALPHA) {}
   bool Create(const string name,const int width,const int height,ENUM_COLOR_FORMAT clrfmt);
   bool CreateBitmapLabel(const long chart_id,const int subwin,const string name, const int x,const int y,const int width,const int height, ENUM_COLOR_FORMAT clrfmt);
   void Destroy(void);
   void Update(const bool redraw=true);
   bool Resize(const int width,const int height);
   void Erase(const uint clr);
   uint PixelGet(const int x,const int y) const;
   void PixelSet(const int x,const int y,const uint clr);
   void LineVertical(int x,int y1,int y2,const uint clr);
   void LineHorizontal(int x1,int x2,int y,const uint clr);
   void Line(int x1,int y1,int x2,int y2,const uint clr);
   void Rectangle(int x1,int y1,int x2,int y2,const uint clr);
   void Circle(int x,int y,int r,const uint clr);
   void FillCircle(int x,int y,int r,const uint clr);
   void FillRectangle(int x1,int y1,int x2,int y2,const uint clr);
};
uchar BannerBytes[];

CCanvas hud;
bool hudReady,expanded=true;
double ui=1;
int viewW,viewH,deskX,deskY,logoX,logoY;
ulong lastPaint,lastToggle;
uint bg,paper,ink,muted,bull,bear,accent,edge;
long savedChart[];
ENUM_CHART_PROPERTY_INTEGER chartKeys[]={CHART_SHOW_GRID,CHART_SHIFT,CHART_FOREGROUND,CHART_COLOR_BACKGROUND,
   CHART_COLOR_FOREGROUND,CHART_COLOR_GRID,CHART_COLOR_CHART_UP,CHART_COLOR_CHART_DOWN,
   CHART_COLOR_CANDLE_BULL,CHART_COLOR_CANDLE_BEAR,CHART_SHOW_VOLUMES,CHART_SHOW_ASK_LINE,CHART_SHOW_BID_LINE,
   CHART_SHOW_OHLC,CHART_SHOW_TRADE_LEVELS,CHART_EVENT_MOUSE_MOVE};
MqlRates chartBars[];
int hiAt,loAt;
double highPx,lowPx,atrValue,rangePct,momentum;
datetime displayBar;
int nbuy,nsell,pending,closedCount,winners;
double buyVol,sellVol,dayPnl,weekPnl,monthPnl,grossWin,grossLoss,drawdown;
double equityLine[];
datetime statsTime;
int seenDeals=-1;
uint Opaque(uint rgb){return 0xff000000|(rgb&0xffffff);}
uint Alpha(uint rgb,int a){return ((uint)a<<24)|(rgb&0xffffff);}
uint Mix(uint a,uint b,double part)
{
   uint c=0;
   for(int s=0;s<=16;s+=8)
      c|=(uint)MathRound(((a>>s)&255)*(1.0-part)+((b>>s)&255)*part)<<s;
   return c;
}
color Bgr(uint rgb){return (color)(((rgb&255)<<16)|(rgb&0xff00)|((rgb>>16)&255));}
int U(double n){return (int)MathRound(n*ui);}
void Fill(int x,int y,int w,int h,uint col){if(w>0 && h>0) hud.FillRectangle(x,y,x+w-1,y+h-1,col);}
void HLine(int x,int y,int w,uint col){hud.Line(x,y,x+w-1,y,col);}
void VLine(int x,int y,int h,uint col){hud.Line(x,y,x,y+h-1,col);}

// ---- Text layout and glyph rendering ----
// Measure four Consolas sizes at the current panel scale. Cache each character's
// pixel mask so labels can be drawn in different colours without measuring it again.
struct HudGlyph
{
   int width,height;
   uchar mask[];
};
HudGlyph hudGlyphs[896];
int hudFonts[4];

void StartFonts()
{
   const int heights[]={12,14,17,25},minimums[]={9,10,12,14};
   for(int slot=0;slot<4;slot++)
   {
      int wanted=MathMax(minimums[slot],U(heights[slot]));
      int size=wanted;
      for(int attempt=0;attempt<2;attempt++)
      {
         uint width=0,height=0;
         if(!TextSetFont("Consolas",size,slot<2?5:10) ||
            !TextGetSize("Ag",width,height) || height==0) break;
         if(4*(int)height>=3*wanted && 4*(int)height<=5*wanted) break;
         size=MathMax(6,size*wanted/(int)height);
      }
      hudFonts[slot]=size;
   }
}

int Glyph(int slot,ushort ch)
{
   if(ch<32 || ch>255) ch=63;
   int index=224*slot+(int)ch-32;
   if(hudGlyphs[index].width>0) return index;
   if(!TextSetFont("Consolas",hudFonts[slot],slot<2?5:10)) return -1;
   uint w=0,h=0,pixels[];
   string character=ShortToString(ch);
   if(!TextGetSize(character,w,h) || w==0 || h==0 || w>256 || h>256) return -1;
   int count=(int)(w*h);
   if(ArrayResize(pixels,count)!=count || ArrayResize(hudGlyphs[index].mask,count)!=count) return -1;
   for(int pass=0;pass<2;pass++)
   {
      ArrayInitialize(pixels,pass==0?0xff000000:0);
      if(!TextOut(character,0,0,0,pixels,w,h,0xffffffff,(ENUM_COLOR_FORMAT)(pass*2))) return -1;
      int coverage=0;
      for(int i=0;i<count;i++)
      {
         uint p=pixels[i],a=p>>24;
         uint l=((p&255)+2*((p>>8)&255)+((p>>16)&255))>>2;
         if(pass>0 && a>0 && a<l) l=a;
         hudGlyphs[index].mask[i]=(uchar)l;
         coverage+=(int)l;
      }
      if(coverage>0 || ch==32) break;
   }
   hudGlyphs[index].width=(int)w;
   hudGlyphs[index].height=(int)h;
   return index;
}

void BlendPixel(int x,int y,uint rgb,int a)
{
   if(a<=0 || x<0 || x>=viewW || y<0 || y>=viewH) return;
   if(a==255){hud.PixelSet(x,y,Opaque(rgb));return;}
   uint under=hud.PixelGet(x,y);
   int remain=(int)(under>>24)*(255-a);
   int weight=a*255+remain;
   uint c=(uint)((weight+127)/255)<<24;
   for(int shift=0;shift<=16;shift+=8)
   {
      int src=(int)((rgb>>shift)&255),dst=(int)((under>>shift)&255);
      c|=(uint)((src*a*255+dst*remain+weight/2)/weight)<<shift;
   }
   hud.PixelSet(x,y,c);
}

void Caption(int x,int y,string label,uint rgb,int px=10,bool bold=false)
{
   int slot=px>=18?3:(bold && px>=13?2:(px>=12?1:0));
   int gap=0;
   if(slot==0 && px>=10 && StringLen(label)>1)
   {
      ushort first=StringGetCharacter(label,0);
      if(first>=65 && first<=90) gap=U(1);
   }
   for(int i=0;i<StringLen(label);i++)
   {
      int idx=Glyph(slot,StringGetCharacter(label,i));
      if(idx<0){x+=hudFonts[slot]/2+gap;continue;}
      int w=hudGlyphs[idx].width,h=hudGlyphs[idx].height;
      for(int yy=0;yy<h;yy++)
         for(int xx=0;xx<w;xx++)
            BlendPixel(x+xx,y+yy,rgb,hudGlyphs[idx].mask[yy*w+xx]);
      x+=w+gap;
   }
}

void CreditTooltip()
{
   ObjectSetString(0,"NYX_HUD_SURFACE",OBJPROP_TOOLTIP,"NYX Liquidity Reactor | @znky168 @hackerguy12");
}
void SelectPalette()
{
   const uint colors[][8]={
    {0x08060e,0x0e0b18,0xece8f5,0x8c87a8,0x5fd3ec,0xf0688f,0xb69ae8,0x493367},
    {0x030a07,0x06130d,0xeffff7,0x6fa890,0x5cffe4,0xffb13d,0x1fe29a,0x2b5946},
    {0x090909,0x121212,0xf4f4f4,0x7c7c7c,0xffffff,0x8e8e8e,0xb4b4b4,0x494949},
    {0x090603,0x130c05,0xfff6e0,0xa08c66,0xffe7a0,0xff6a3d,0xffb020,0x73532a}};
   int n=MathMax(0,MathMin(3,InpTheme));
   bg=colors[n][0];paper=colors[n][1];ink=colors[n][2];muted=colors[n][3];
   bull=colors[n][4];bear=colors[n][5];accent=colors[n][6];edge=colors[n][7];
}
bool HudStart()
{
   if(MQLInfoInteger(MQL_OPTIMIZATION) || (MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE))) return false;
   SelectPalette();
   int dpi=(int)TerminalInfoInteger(TERMINAL_SCREEN_DPI);
   ui=(dpi<48?96:dpi)/96.0*MathMax(0.7,MathMin(2.5,InpUiScale));
   StartFonts();
   ArrayResize(savedChart,ArraySize(chartKeys));
   for(int i=0;i<ArraySize(chartKeys);i++) savedChart[i]=ChartGetInteger(0,chartKeys[i]);
   ChartSetInteger(0,CHART_EVENT_MOUSE_MOVE,true);
   ChartSetInteger(0,CHART_SHOW_GRID,false);
   ChartSetInteger(0,CHART_SHIFT,true);
   if(InpChartTheme)
   {
      ChartSetInteger(0,CHART_COLOR_BACKGROUND,Bgr(bg));
      ChartSetInteger(0,CHART_COLOR_FOREGROUND,Bgr(muted));
      ChartSetInteger(0,CHART_COLOR_GRID,Bgr(edge));
      ChartSetInteger(0,CHART_COLOR_CHART_UP,Bgr(InpTheme==0?0xcfc0f4:accent));
      ChartSetInteger(0,CHART_COLOR_CHART_DOWN,Bgr(InpTheme==0?0x7f58dc:bear));
      ChartSetInteger(0,CHART_COLOR_CANDLE_BULL,Bgr(InpTheme==0?0xcfc0f4:bull));
      ChartSetInteger(0,CHART_COLOR_CANDLE_BEAR,Bgr(InpTheme==0?0x5e36be:bear));
      ChartSetInteger(0,CHART_SHOW_ASK_LINE,false);
      ChartSetInteger(0,CHART_SHOW_BID_LINE,false);
      ChartSetInteger(0,CHART_SHOW_OHLC,false);
      ChartSetInteger(0,CHART_SHOW_VOLUMES,CHART_VOLUME_HIDE);
      ChartSetInteger(0,CHART_FOREGROUND,false);
   }
   viewW=(int)ChartGetInteger(0,CHART_WIDTH_IN_PIXELS);
   viewH=(int)ChartGetInteger(0,CHART_HEIGHT_IN_PIXELS);
   hudReady=hud.CreateBitmapLabel(0,0,"NYX_HUD_SURFACE",0,0,MathMax(1,viewW),MathMax(1,viewH),COLOR_FORMAT_ARGB_NORMALIZE);
   if(hudReady){ObjectSetInteger(0,"NYX_HUD_SURFACE",OBJPROP_SELECTABLE,false);CreditTooltip();}
   return hudReady;
}
void HudStop()
{
   if(hudReady) hud.Destroy();
   for(int i=0;i<ArraySize(savedChart);i++) ChartSetInteger(0,chartKeys[i],savedChart[i]);
   hudReady=false;
}


// ---- Chart range and volume metrics ----
// Panel calculations use the chart timeframe. True range includes the gap from
// the previous close, and the volume profile spreads each bar's ticks across its price range.
double ChartTR(int at)
{
   if(at==0) return chartBars[0].high-chartBars[0].low;
   return MathMax(chartBars[at].high,chartBars[at-1].close)-MathMin(chartBars[at].low,chartBars[at-1].close);
}
double AvgTR(int at,int count)
{
   double sum=0;
   int first=MathMax(0,at-count+1);
   for(int i=first;i<=at;i++) sum+=ChartTR(i);
   return sum/(at-first+1);
}
double Span20(int at)
{
   int first=MathMax(0,at-19);double hi=chartBars[first].high,lo=chartBars[first].low;
   for(int i=first+1;i<=at;i++){hi=MathMax(hi,chartBars[i].high);lo=MathMin(lo,chartBars[i].low);}
   return hi-lo;
}
double compressionRank,energyRank,profile[80];
int chartTrend,rangeStart;
string regimeText;
void ChartMetrics(int n,int depth)
{
   const int end=n-1;
   int first=MathMax(0,n-MathMax(32,(int)MathRound(0.4*(1+ChartGetInteger(0,(ENUM_CHART_PROPERTY_INTEGER)104)))));
   int block=MathMax(1,(n-first)/8);
   rangeStart=first;
   for(int i=first;i>=MathMax(0,first-block+1);i--)
      if((chartBars[i].time/PeriodSeconds())%block==0){rangeStart=i;break;}
   hiAt=rangeStart;loAt=rangeStart;
   for(int i=rangeStart+1;i<n;i++)
   {if(chartBars[i].high>chartBars[hiAt].high) hiAt=i;if(chartBars[i].low<chartBars[loAt].low) loAt=i;}
   highPx=chartBars[hiAt].high;lowPx=chartBars[loAt].low;
   ArrayInitialize(profile,0.0);
   if(highPx>lowPx)
      for(int i=rangeStart;i<n;i++)
      {
         int firstBin=MathMax(0,MathMin(79,(int)(80*(chartBars[i].low-lowPx)/(highPx-lowPx))));
         int lastBin=MathMax(0,MathMin(79,(int)(80*(chartBars[i].high-lowPx)/(highPx-lowPx))));
         double weight=(double)MathMax(1,chartBars[i].tick_volume)/(lastBin-firstBin+1);
         for(int k=firstBin;k<=lastBin;k++) profile[k]+=weight;
      }
   atrValue=AvgTR(end-1,14);
   double tr=AvgTR(end-1,7),span=Span20(end),path=0;
   int comp=0,energy=0,total=0;
   for(int i=MathMax(8,n-130+8);i<end-1;i++)
   {
      if(AvgTR(i,7)<tr) energy++;
      if(span<Span20(i)) comp++;
      total++;
   }
   compressionRank=total>0?100.0*comp/total:50;
   energyRank=total>0?100.0*energy/total:50;
   for(int i=MathMax(1,n-20);i<n;i++) path+=MathAbs(chartBars[i].close-chartBars[i-1].close);
   momentum=path>0?100*(chartBars[end].close-chartBars[MathMax(0,end-20)].close)/path:0;
   regimeText=compressionRank>=66?"COMPRESSION":(MathAbs(momentum)<28?"ROTATION":(energyRank>=62?"EXPANSION":"TRENDING"));
   // The structural bias is the direction of the last close across a confirmed pivot.
   int signal=0;bool change=false;
   ComputeStructure(chartBars,n,depth,signal,change,chartTrend);
}

void MarketDisplay()
{
   datetime bar=iTime(_Symbol,_Period,0);
   int visible=(int)ChartGetInteger(0,(ENUM_CHART_PROPERTY_INTEGER)104);
   int window=MathMax(32,MathMin(1500,(int)MathRound((visible+1)*0.4)));
   int pixelsPerBar=1<<(int)MathMax(0,MathMin(5,ChartGetInteger(0,CHART_SCALE)));
   int depth=MathMax(5,MathMin(120,(U(36)+pixelsPerBar-1)/pixelsPerBar));
   static int lastWindow=0;
   static long lastMarketTick=-1;
   MqlTick quote;
   if(!SymbolInfoTick(_Symbol,quote)) return;
   if(displayBar!=bar || lastWindow!=window || ArraySize(chartBars)<60)
   {
      int n=CopyRates(_Symbol,_Period,0,window+170+depth+MathMax(1,window/8),chartBars);
      if(n<60) return;
      displayBar=bar;lastWindow=window;
      ChartMetrics(n,depth);
   }
   else if(quote.time_msc!=lastMarketTick)
   {
      MqlRates current[1];
      int count=ArraySize(chartBars);
      if(CopyRates(_Symbol,_Period,0,1,current)==1 && current[0].time==bar)
      {
         chartBars[count-1]=current[0];
         ChartMetrics(count,depth);
      }
   }
   lastMarketTick=quote.time_msc;
   double price=quote.bid;
   rangePct=highPx==lowPx?50:100.0*(price-lowPx)/(highPx-lowPx);
}

// The desk counts positions across the account. Its realised P&L totals use
// closing deals and include swap and commission.
void AccountDisplay()
{
   nbuy=0;nsell=0;pending=OrdersTotal();buyVol=0;sellVol=0;
   for(int i=0;i<PositionsTotal();i++)
   {
      if(PositionGetTicket(i)==0) continue;
      if(PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY)
      {nbuy++;buyVol+=PositionGetDouble(POSITION_VOLUME);}
      else {nsell++;sellVol+=PositionGetDouble(POSITION_VOLUME);}
   }
   datetime now=TimeCurrent(),day=now-now%86400;
   if(statsTime!=0 && now-statsTime<2) return;
   statsTime=now;
   if(!HistorySelect(day-30*86400,now)) return;
   int count=HistoryDealsTotal();
   static datetime prevDay=0;
   if(seenDeals==count && prevDay==day) return;
   seenDeals=count;prevDay=day;
   MqlDateTime t;TimeToStruct(now,t);
   datetime week=day-((t.day_of_week+6)%7)*86400;
   datetime month=day-(t.day-1)*86400;
   dayPnl=0;weekPnl=0;monthPnl=0;closedCount=0;winners=0;grossWin=0;grossLoss=0;drawdown=0;
   double sum=0,peak=0;
   ArrayResize(equityLine,count+1);equityLine[0]=0;
   for(int i=0;i<count;i++)
   {
      ulong ticket=HistoryDealGetTicket(i);
      if(!ticket || HistoryDealGetInteger(ticket,DEAL_TYPE)>DEAL_TYPE_SELL) continue;
      long entry=HistoryDealGetInteger(ticket,DEAL_ENTRY);
      if(entry!=DEAL_ENTRY_OUT && entry!=DEAL_ENTRY_INOUT && entry!=DEAL_ENTRY_OUT_BY) continue;
      datetime when=(datetime)HistoryDealGetInteger(ticket,DEAL_TIME);
      double net=HistoryDealGetDouble(ticket,DEAL_PROFIT)+HistoryDealGetDouble(ticket,DEAL_SWAP)+HistoryDealGetDouble(ticket,DEAL_COMMISSION);
      if(when>=day) dayPnl+=net;
      if(when>=week) weekPnl+=net;
      if(when>=month) monthPnl+=net;
      sum+=net;equityLine[++closedCount]=sum;peak=MathMax(peak,sum);drawdown=MathMax(drawdown,peak-sum);
      if(net>0){winners++;grossWin+=net;}else grossLoss-=net;
   }
   ArrayResize(equityLine,closedCount+1);
}
void Box(int x,int y,int w,int h)
{
   int cut=MathMin(h/2,U(12));
   uint top=InpTheme==0?0x13101f:Mix(paper,ink,0.023);
   uint bottom=InpTheme==0?0x0b0914:Mix(bg,muted,0.037);
   for(int row=0;row<h;row++)
   {
      int left=MathMax(0,row-(h-cut-1)),right=MathMax(0,cut-row);
      HLine(x+left,y+row,w-left-right,Alpha(Mix(top,bottom,(double)row/h),InpFx>1?243:247));
   }
   uint e=Opaque(edge);
   hud.Line(x,y,x+w-cut,y,e); hud.Line(x+w-cut,y,x+w-1,y+cut,e);
   hud.Line(x+w-1,y+cut,x+w-1,y+h-1,e);hud.Line(x+w-1,y+h-1,x+cut,y+h-1,e);
   hud.Line(x+cut,y+h-1,x,y+h-cut,e);hud.Line(x,y+h-cut,x,y,e);
   HLine(x,y,U(12),Opaque(accent));VLine(x,y,U(12),Opaque(accent));
   HLine(x+w-U(12),y+h-1,U(12),Opaque(accent));VLine(x+w-1,y+h-U(12),U(12),Opaque(accent));
}
void Banner(int x,int y,int w,int h)
{
   for(int j=0;j<h;j++)
   {
      int row=MathMin(180,j*181/h)*588;
      for(int i=0;i<w;i++)
      {
         if(j<U(11) && i>w-U(11)+j) continue;
         int p=3*(int)BannerBytes[768+row+MathMin(587,i*588/w)];
         uint rgb=((uint)BannerBytes[p]<<16)|((uint)BannerBytes[p+1]<<8)|BannerBytes[p+2];
         if(InpTheme>0)
         {
            double lum=(0.299*((rgb>>16)&255)+0.587*((rgb>>8)&255)+0.114*(rgb&255))/255.0;
            rgb=Mix(bg,accent,lum);
         }
         hud.PixelSet(x+i,y+j,Opaque(rgb));
      }
   }
}

string Amount(double n){return DoubleToString(n,2);}
string Signed(double n){return (n>0?"+":"")+Amount(n);}
void DeskText(int x,int y,string v,uint colorValue,int size=10,bool bold=false){Caption(deskX+U(x),deskY+U(y),v,colorValue,size,bold);}
void DeskRow(int y){HLine(deskX+U(10),deskY+U(y),U(372),Opaque(Mix(bg,edge,0.72)));}
void DrawDesk()
{
   int h=expanded?338:28;
   Box(deskX,deskY,U(392),U(h));
   int badge=U(19);
   for(int yy=0;yy<badge;yy++)
      for(int xx=0;xx<badge;xx++)
      {
         int bx=22+xx*162/badge,by=8+yy*162/badge;
         if((xx-badge/2)*(xx-badge/2)+(yy-badge/2)*(yy-badge/2)>badge*badge/4) continue;
         int pal=3*(int)BannerBytes[768+by*588+bx];
         hud.PixelSet(deskX+U(8)+xx,deskY+U(3)+yy,Opaque(((uint)BannerBytes[pal]<<16)|((uint)BannerBytes[pal+1]<<8)|BannerBytes[pal+2]));
      }
   DeskText(34,7,"NYX // TRADE DESK",accent,12,true);
   string mode=AccountInfoInteger(ACCOUNT_TRADE_MODE)==ACCOUNT_TRADE_MODE_DEMO?"DEMO":(AccountInfoInteger(ACCOUNT_TRADE_MODE)==ACCOUNT_TRADE_MODE_CONTEST?"CONTEST":"REAL");
   hud.Rectangle(deskX+U(284),deskY+U(6),deskX+U(320),deskY+U(21),Opaque(edge));DeskText(289,7,mode,accent);
   hud.FillCircle(deskX+U(332),deskY+U(13),U(2),Opaque(accent));DeskText(340,7,MQLInfoInteger(MQL_TESTER)?"SIM":"LIVE",muted);
   int apex=deskY+U(expanded?11:16),tip=deskY+U(expanded?16:11);
   hud.Line(deskX+U(369),tip,deskX+U(374),apex,Opaque(muted));hud.Line(deskX+U(374),apex,deskX+U(379),tip,Opaque(muted));
   if(!expanded) return;
   double equity=AccountInfoDouble(ACCOUNT_EQUITY),balance=AccountInfoDouble(ACCOUNT_BALANCE),floating=AccountInfoDouble(ACCOUNT_PROFIT);
   double margin=AccountInfoDouble(ACCOUNT_MARGIN),free=AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   DeskRow(27);DeskText(14,32,"EQUITY",muted);DeskText(14,46,Amount(equity),ink,19,true);
   DeskText(14+StringLen(Amount(equity))*11+6,50,AccountInfoString(ACCOUNT_CURRENCY),muted);
   DeskText(14,73,"BALANCE",muted);DeskText(70,73,Amount(balance),ink);
   uint fc=floating>0?bull:(floating<0?bear:muted);
   if(floating!=0) Fill(deskX+U(243),deskY+U(32),U(135),U(55),Alpha(Mix(paper,fc,0.16),245));
   VLine(deskX+U(242),deskY+U(32),U(54),Opaque(fc));
   DeskText(251,37,"FLOATING P/L",muted);DeskText(251,51,Signed(floating),fc,15,true);
   DeskText(251,71,(balance>0?Signed(100*floating/balance):"0.00")+"%",fc);
   DeskRow(91);DeskText(14,96,"REALIZED P/L 30D",muted);DeskText(340,96,Signed(grossWin-grossLoss),ink);
   if(closedCount==0) DeskText(74,112,"NO CLOSED TRADES IN THIS WINDOW",muted);
   if(closedCount==0 && floating!=0)
   {
      int x=deskX+U(373),base=deskY+U(138),y=deskY+U(floating>0?111:141);
      for(int i=0;i<8;i++) if((i&1)==0)
         hud.Line(x-U(24-3*i),base+(y-base)*i/8,x-U(21-3*i),base+(y-base)*(i+1)/8,Opaque(fc));
      hud.Circle(x,y,U(4),Opaque(fc));hud.FillCircle(x,y,U(1),Opaque(fc));
   }
   double lowest=0,highest=0;
   for(int i=0;i<=closedCount && i<ArraySize(equityLine);i++){lowest=MathMin(lowest,equityLine[i]);highest=MathMax(highest,equityLine[i]);}
   for(int i=1;i<=closedCount;i++)
   {
      int x1=deskX+U(15+354.0*(i-1)/closedCount),x2=deskX+U(15+354.0*i/closedCount);
      double range=MathMax(0.01,highest-lowest);
      hud.Line(x1,deskY+U(138-30*(equityLine[i-1]-lowest)/range),x2,deskY+U(138-30*(equityLine[i]-lowest)/range),Opaque(bull));
   }
   for(int x=15;x<378;x+=5) HLine(deskX+U(x),deskY+U(138),U(2),Alpha(muted,130));
   const int columns[]={130,256};
   const int rowTops[]={149,199,249};
   for(int col=0;col<2;col++)
      for(int row=0;row<3;row++)
         VLine(deskX+U(columns[col]),deskY+U(rowTops[row]),U(26),Opaque(Mix(bg,edge,0.8)));
   DeskRow(144);
   DeskText(14,149,"MARGIN",muted);DeskText(140,149,"FREE MARGIN",muted);DeskText(265,149,"MARGIN LEVEL",muted);
   DeskText(14,162,Amount(margin),ink,12);DeskText(140,162,Amount(free),ink,12);
   DeskText(265,162,margin>0?DoubleToString(100*equity/margin,0)+"%":"--",ink,12);
   DeskText(14,178,"LOAD",muted);double load=equity>0?MathMin(1,margin/equity):0;
   Fill(deskX+U(50),deskY+U(181),U(290),U(5),Opaque(edge));
   Fill(deskX+U(50),deskY+U(181),U(290*load),U(5),Opaque(accent));DeskText(346,178,DoubleToString(load*100,1)+"%",ink);
   DeskRow(194);DeskText(14,199,"POSITIONS",muted);DeskText(140,199,"BUY",muted);DeskText(265,199,"SELL",muted);
   DeskText(14,211,IntegerToString(nbuy+nsell),ink,13);DeskText(140,211,Amount(buyVol)+" x"+IntegerToString(nbuy),ink);
   DeskText(265,211,Amount(sellVol)+" x"+IntegerToString(nsell),ink);DeskText(14,228,"NET",muted);
   double net=buyVol-sellVol;
   Fill(deskX+U(43),deskY+U(231),U(298),U(5),Opaque(net>0?bull:(net<0?bear:edge)));
   DeskText(346,226,net==0?"FLAT":Signed(net),ink);DeskRow(244);
   DeskText(14,249,"TODAY",muted);DeskText(140,249,"WEEK",muted);DeskText(265,249,"MONTH",muted);
   DeskText(14,263,Signed(dayPnl),ink,12);DeskText(140,263,Signed(weekPnl),ink,12);DeskText(265,263,Signed(monthPnl),ink,12);
   DeskRow(279);hud.Circle(deskX+U(26),deskY+U(297),U(10),Opaque(edge));
   DeskText(46,284,"WIN RATE",muted);DeskText(140,284,"TRADES",muted);DeskText(218,284,"PROFIT F.",muted);DeskText(306,284,"MAX DD",muted);
   DeskText(46,298,closedCount?DoubleToString(100.0*winners/closedCount,1)+"%":"--",ink);
   DeskText(140,298,IntegerToString(closedCount),ink);DeskText(218,298,grossLoss>0?Amount(grossWin/grossLoss):"--",ink);
   DeskText(306,298,DoubleToString(balance>0?100*drawdown/balance:0,1)+"%",ink);
   DeskRow(314);DeskText(6,318,"1:"+IntegerToString(AccountInfoInteger(ACCOUNT_LEVERAGE))+"  "+(MQLInfoInteger(MQL_TESTER)?"REPLAY "+DoubleToString(InpTesterBps,1)+"/s":"LIVE")+"  ALL TRADES",muted);
   DeskText(328,318,TimeToString(TimeCurrent(),TIME_SECONDS),ink);
}


// ---- Strategy card, chart overlays and chart events ----
void LogoText(int x,int y,string v,uint rgb,int px=10,bool bold=false)
{Caption(logoX+U(x),logoY+U(y),v,rgb,px,bold);}

void DrawReactor()
{
   int w=U(392),height=U(280),n=ArraySize(chartBars);
   Box(logoX,logoY,w,height);
   Banner(logoX+1,logoY+1,w-2,U(120));
   LogoText(262,8,_Symbol+" "+StringSubstr(EnumToString(_Period),7),muted);
   hud.FillCircle(logoX+U(341),logoY+U(14),U(2),Opaque(accent));LogoText(348,8,"SCAN",muted,9);
   for(int i=0;i<2;i++) VLine(logoX+U(130+126*i),logoY+U(129),U(68),Opaque(edge));
   LogoText(14,131,"COMPRESSION",muted);LogoText(140,131,"BIAS PROFILE",muted);LogoText(266,131,"MARKET REGIME",muted);
   int compression=(int)MathRound(compressionRank);
   int bias=chartTrend;
   string regime=regimeText;
   LogoText(14,145,IntegerToString(compression)+"%",ink,17,true);
   LogoText(140,145,bias>0?"BULLISH":(bias<0?"BEARISH":"NEUTRAL"),bias>0?bull:bear,13,true);
   LogoText(266,145,regime,ink,13,true);
   for(int i=0;i<10;i++) Fill(logoX+U(14+8*i),logoY+U(171),U(6),U(4),Opaque(i*10<compression?accent:edge));
   Fill(logoX+U(140),logoY+U(172),U(106),U(4),Opaque(edge));
   Fill(logoX+U(193),logoY+U(172),U(53*MathAbs(momentum)/100),U(4),Opaque(bull));
   int indicator=logoX+U(193+53*momentum/100),axis=logoY+U(174);
   for(int dy=-3;dy<=3;dy++) HLine(indicator-U(3-MathAbs(dy)),axis+U(dy),U(7-2*MathAbs(dy)),Opaque(ink));
   if(n>=28)
   {
      long peak=1;
      for(int i=n-28;i<n;i++) peak=MathMax(peak,chartBars[i].tick_volume);
      for(int i=0;i<28;i++)
      {
         int bar=MathMax(1,U(15.0*chartBars[n-28+i].tick_volume/peak));
         Fill(logoX+U(266+i*4),logoY+U(182)-bar,U(3),bar,Opaque(i%3==0?muted:edge));
      }
   }
   LogoText(14,187,compression>66?"COILED":(compression<25?"EXPANDED":"BALANCED"),accent);
   LogoText(140,187,"STR "+(bias>0?"UP":"DOWN"),muted);
   LogoText(201,187,"MOM "+(momentum>0?"+":"")+IntegerToString((int)MathRound(momentum)),muted);
   LogoText(266,187,"VOL",muted);LogoText(339,187,"NRG "+IntegerToString((int)MathRound(energyRank)),muted);
   HLine(logoX+U(10),logoY+U(202),U(372),Opaque(edge));
   LogoText(14,207,"RANGE POSITION",muted);
   LogoText(280,207,(rangePct>50?"PREMIUM ":"DISCOUNT ")+DoubleToString(rangePct,1)+"%",accent);
   Fill(logoX+U(14),logoY+U(223),U(364),U(5),Opaque(edge));
   int at=logoX+U(14+3.64*MathMax(0,MathMin(100,rangePct)));
   hud.FillCircle(at,logoY+U(225),U(3),Opaque(ink));
   LogoText(14,239,"ATR "+Amount(atrValue)+"  SPR "+IntegerToString(SymbolInfoInteger(_Symbol,SYMBOL_SPREAD))+
                      "  BSL +"+Amount(highPx-SymbolInfoDouble(_Symbol,SYMBOL_BID))+
                      "  SSL "+Signed(lowPx-SymbolInfoDouble(_Symbol,SYMBOL_BID)),muted);
   int seconds=(int)MathMax(0,displayBar+PeriodSeconds()-TimeCurrent());
   LogoText(320,239,StringFormat("BAR %02d:%02d",seconds/60,seconds%60),muted);
   HLine(logoX+U(10),logoY+U(254),U(372),Opaque(edge));LogoText(14,261,"STRATEGY",muted);
   string state="SCANNING",detail="WAITING FOR A LIQUIDITY SWEEP";
   if(nbuy+nsell>0){state=nbuy>0?"BUY OPEN":"SELL OPEN";detail="ONE OPERATION AT A TIME";}
   else if(setupLong){state="BUY SETUP";detail="WAITING FOR CHoCH / BOS";}
   else if(setupShort){state="SELL SETUP";detail="WAITING FOR CHoCH / BOS";}
   LogoText(169,261,state,nsell>0?bear:bull);LogoText(239,261,detail,muted,9);
}

void RangeTag(int x,int y,string v)
{
   Fill(x,y,U(7*StringLen(v)+6),U(13),Alpha(paper,210));
   Caption(x+U(3),y+1,v,accent,9);
}
void DrawRange()
{
   int n=ArraySize(chartBars);
   if(n<16 || highPx<=lowPx) return;
   int x1,y1,x2,y2;
   if(!ChartTimePriceToXY(0,0,chartBars[hiAt].time,highPx,x1,y1) ||
      !ChartTimePriceToXY(0,0,chartBars[loAt].time,lowPx,x2,y2)) return;
   int top=MathMax(0,y1),bottom=MathMin(viewH-1,y2);
   if(bottom<=top) return;
   int rangeX,rangeY;
   if(!ChartTimePriceToXY(0,0,chartBars[rangeStart].time,highPx,rangeX,rangeY)) return;
   int start=MathMax(0,rangeX),end=viewW-U(121);
   if(start>=end) return;
   int w=end-start,height=bottom-top;
   int mid=top+height/2;
   uint violet=InpTheme==0?0x9268ee:accent;
   for(int y=top;y<bottom;y++)
   {
      double fraction=(double)(y-top)/height;
      int opacity=5+(int)MathRound(6*MathAbs(2*fraction-1));
      HLine(start,y,w,Alpha(violet,opacity));
   }
   int ote1=top+(int)(height*(hiAt>loAt?0.62:0.21)),ote2=ote1+(int)(height*0.17);
   Fill(start,ote1,w,ote2-ote1,Alpha(Mix(violet,ink,0.24),17));
   for(int offset=0;offset<w+ote2-ote1;offset+=U(10))
   {
      int left=MathMax(0,offset-(ote2-ote1)),right=MathMin(w-1,offset);
      hud.Line(start+left,ote1+(offset-left),start+right,ote1+(offset-right),Alpha(ink,48));
   }
   // A three-bar gap remains visible until the range trades through it.
   for(int i=MathMax(2,n-36);i<n-1;i++)
   {
      double upper=0,lower=0;
      bool rising=chartBars[i].low>chartBars[i-2].high;
      if(rising){upper=chartBars[i].low;lower=chartBars[i-2].high;}
      else if(chartBars[i].high<chartBars[i-2].low){upper=chartBars[i-2].low;lower=chartBars[i].high;}
      else continue;
      bool filled=false;
      for(int j=i+1;j<n;j++) if(rising?chartBars[j].low<=lower:chartBars[j].high>=upper){filled=true;break;}
      int xx,yy,left,rightY;
      if(filled || !ChartTimePriceToXY(0,0,chartBars[i].time,upper,xx,yy) ||
         !ChartTimePriceToXY(0,0,chartBars[i].time,lower,left,rightY)) continue;
      xx=MathMax(start,xx);yy=MathMax(top,yy);rightY=MathMin(bottom,rightY);
      if(xx<end && yy<rightY)
      {
         uint tint=Mix(violet,rising?bull:bear,0.18);
         for(int y=yy;y<rightY;y++) for(int x=xx;x<end;x++) BlendPixel(x,y,tint,7);
         RangeTag(xx,yy,"FVG");
      }
   }
   for(int x=start;x<end;x+=U(11))
   {int dx=MathMin(U(6),end-x);HLine(x,top,dx,Alpha(accent,160));HLine(x,mid,dx,Alpha(ink,160));HLine(x,bottom,dx,Alpha(accent,160));}
   hud.Line(x1,y1,x2,y2,Alpha(accent,150));
   double previousHigh=highPx,previousLow=lowPx;
   for(int i=hiAt-3;i>=3;i--) if(Pivot(chartBars,i,true,3)){previousHigh=chartBars[i].high;break;}
   for(int i=loAt-3;i>=3;i--) if(Pivot(chartBars,i,false,3)){previousLow=chartBars[i].low;break;}
   RangeTag(x1-U(8),MathMax(0,y1-U(15)),highPx>previousHigh?"HH":"LH");
   RangeTag(x2-U(8),MathMin(viewH-U(14),y2+U(2)),lowPx>previousLow?"HL":"LL");
   Caption(end-U(165),MathMax(0,top-U(16)),"RNG "+Amount(highPx-lowPx)+"   ATR "+Amount(atrValue),muted,10);
   int maxBin=ArrayMaximum(profile);
   if(maxBin>=0 && profile[maxBin]>0)
   {
      double band=(double)height/80;
      for(int i=0;i<80;i++)
      {
         int yy=bottom-(int)MathRound((i+1)*band);
         int length=(int)MathRound(U(60)*profile[i]/profile[maxBin]);
         if(length) Fill(start,yy,length,MathMax(1,(int)band),Alpha(Mix(violet,ink,0.13),17));
      }
      int yy=bottom-(int)((maxBin+0.5)*band);
      HLine(start,yy,w,Alpha(accent,110));RangeTag(start+w/2,yy-U(6),"POC");
   }
   int labelY=MathMax(0,top-U(16)),labelX=start+U(4);
   if(labelY<logoY+U(280) && labelY+U(13)>logoY && labelX<logoX+U(392))
      labelX=logoX+U(402);
   if(labelX+U(152)<=end) RangeTag(labelX,labelY,"NYX // DEALING RANGE");
   RangeTag(end-U(77),top+U(6),"PREMIUM");RangeTag(end-U(77),bottom-U(16),"DISCOUNT");
   RangeTag(end-U(33),top+height/4,"75%");RangeTag(end-U(33),top+height*3/4,"25%");
   RangeTag(end-U(80),ote1,"OTE 62-79");
   Caption(end+U(8),top-U(6),DoubleToString(highPx,_Digits)+" HIGH/BSL",ink,10);
   Caption(end+U(8),mid-U(6),DoubleToString((highPx+lowPx)/2,_Digits)+" EQ",muted);
   Caption(end+U(8),bottom-U(6),DoubleToString(lowPx,_Digits)+" LOW/SSL",ink,10);
   int liveX,liveY;
   double quote=SymbolInfoDouble(_Symbol,SYMBOL_BID);
   if(ChartTimePriceToXY(0,0,chartBars[n-1].time,quote,liveX,liveY))
   {
      int fromX=hiAt>loAt?x1:x2,fromY=hiAt>loAt?y1:y2;
      double dx=liveX-fromX,dy=liveY-fromY;
      int steps=MathMax(1,(int)(MathSqrt(dx*dx+dy*dy)/U(7)));
      for(int i=0;i<steps;i+=2)
         hud.Line(fromX+(liveX-fromX)*i/steps,fromY+(liveY-fromY)*i/steps,
                  fromX+(liveX-fromX)*(i+1)/steps,fromY+(liveY-fromY)*(i+1)/steps,Alpha(accent,150));
      hud.Circle(liveX,liveY,U(8),Alpha(bull,200));
      if(InpFx>0) hud.Circle(liveX,liveY,U(10+(GetTickCount()%600)/150),Alpha(accent,130));
      hud.Line(liveX,liveY,end,liveY,Alpha(ink,100));
      Fill(end+U(5),liveY-U(10),U(71),U(20),Opaque(paper));
      hud.Rectangle(end+U(5),liveY-U(10),end+U(76),liveY+U(10),Opaque(bull));
      Caption(end+U(10),liveY-U(9),DoubleToString(quote,_Digits),ink,16,true);
   }
}

void HudPaint(bool forced=false)
{
   if(!hudReady) return;
   ulong clock=GetMicrosecondCount();
   if(!forced && clock-lastPaint<33333) return;
   lastPaint=clock;
   int w=(int)ChartGetInteger(0,CHART_WIDTH_IN_PIXELS),h=(int)ChartGetInteger(0,CHART_HEIGHT_IN_PIXELS);
   if(w<1 || h<1) return;
   if((w!=viewW || h!=viewH) && !hud.Resize(w,h)) return;
   viewW=w;viewH=h;hud.Erase(0);
   MarketDisplay();AccountDisplay();
   deskX=14;deskY=14+U(20);
   bool showDesk=w>=U(592) && h>=deskY+U(91)+14;
   logoX=showDesk?deskX+U(402):14;logoY=deskY;
   if(InpHudDock==2 || InpHudDock==4) logoX=w-U(392)-14;
   if(InpHudDock>=3) logoY=h-U(280)-14;
   if(logoX+U(392)>w) logoX=MathMax(0,w-U(392)-14);
   DrawRange();
   if(showDesk) DrawDesk();
   DrawReactor();hud.Update();
}

// Press A or click the desk header to fold or expand it. R requests a fresh
// account-history calculation on the next repaint.
void HudEvent(const int id,const long &l,const double &d,const string &s)
{
   if(!hudReady) return;
   bool key=id==CHARTEVENT_KEYDOWN && l==65;
   bool click=(id==CHARTEVENT_CLICK || (id==CHARTEVENT_MOUSE_MOVE && (StringToInteger(s)&1)!=0)) &&
              l>=deskX && l<=deskX+U(392) && d>=deskY && d<=deskY+U(28);
   ulong now=GetMicrosecondCount();
   if(key || (click && now-lastToggle>=250001)){expanded=!expanded;lastToggle=now;}
   if(id==CHARTEVENT_KEYDOWN && l==82) {statsTime=0;seenDeals=-1;}
   if(key||click||id==CHARTEVENT_CHART_CHANGE||id==CHARTEVENT_KEYDOWN) HudPaint(true);
}

// In visual tests, compare simulated bar progress with elapsed real time and
// repaint during the wait to keep playback near InpTesterBps bars per second.
void PaceVisual()
{
   if(!hudReady || !MQLInfoInteger(MQL_VISUAL_MODE) || InpTesterBps<=0) return;
   static datetime previous=0;
   static double baseline=0,bars=0;
   static ulong started=0;
   const datetime bar=iTime(_Symbol,_Period,0);
   if(bar<=0) return;
   double fraction=MathMax(0,MathMin(1,(double)(MathMax(TimeTradeServer(),TimeCurrent())-bar)/PeriodSeconds()));
   ulong now=GetMicrosecondCount();
   if(!started || bar<previous){previous=bar;started=now;baseline=fraction;bars=0;return;}
   if(bar>previous){bars++;previous=bar;}
   double period=1000000.0/MathMax(0.1,MathMin(1000,InpTesterBps));
   double delay=(bars+fraction-baseline)*period-((double)now-(double)started);
   if(delay<-200000){bars=0;started=now;baseline=fraction;return;}
   if(delay>1.5*period){bars=0;started=now+(ulong)period;baseline=fraction;delay=period;}
   const double bound=MathMin(delay,MathMax(250000,period));
   while(!IsStopped() && (double)(GetMicrosecondCount()-now)<bound) HudPaint();
}


int OnInit()
{
   if(!LoadEmbeddedAssets()) return INIT_FAILED;
   digitFactor=(_Digits==3?10.0:(_Digits==1?0.1:1.0));


   TesterHideIndicators(true);
   if(HudStart()) {EventSetMillisecondTimer(33); HudPaint(true);} else EventSetTimer(1);
   return INIT_SUCCEEDED;
}

void OnTick()
{
   datetime now=TimeCurrent();
   StructureEntry(now);
   TrailPositions();
   RefreshNews();
   EnforceDrawdown();
   if(hudReady){PaceVisual();HudPaint();}
}

void OnTimer() {HudPaint();}
void OnChartEvent(const int id,const long &l,const double &d,const string &s){HudEvent(id,l,d,s);}
void OnDeinit(const int reason) {EventKillTimer();HudStop();}

// ---- MT5 canvas methods used by the panel ----

bool CCanvas::Create(const string name,const int width,const int height,ENUM_COLOR_FORMAT clrfmt)
  {
   Destroy();
//--- prepare data array
   if(width>0 && height>0 && ArrayResize(m_pixels,width*height)>0)
     {
      //--- generate uniq resource name
      string uniq=(string)ChartID()+(string)GetTickCount()+"."+(string)(GetMicrosecondCount()&0x3FF);

      m_rcname="::" + StringSubstr(name,0,63-StringLen(uniq))+uniq;
      //--- initialize data with zeros
      ArrayInitialize(m_pixels,0);
      //--- create dynamic resource
      if(ResourceCreate(m_rcname,m_pixels,width,height,0,0,0,clrfmt))
        {
         //--- successfully created
         //--- complete initialization
         m_width =width;
         m_height=height;
         m_format=clrfmt;
         //--- succeed
         return(true);
        }
     }
//--- error - destroy object
   Destroy();
   return(false);
  }

bool CCanvas::CreateBitmapLabel(const long chart_id,const int subwin,const string name,
                                const int x,const int y,const int width,const int height,
                                ENUM_COLOR_FORMAT clrfmt)
  {
//--- create canvas
   if(Create(name,width,height,clrfmt))
     {
      //--- create attached object
      if(ObjectCreate(chart_id,name,OBJ_BITMAP_LABEL,subwin,0,0))
        {
         //--- set x,y and bind object with resource
         if(ObjectSetInteger(chart_id,name,OBJPROP_XDISTANCE,x) &&
            ObjectSetInteger(chart_id,name,OBJPROP_YDISTANCE,y) &&
            ObjectSetString(chart_id,name,OBJPROP_BMPFILE,m_rcname))
           {
            //--- successfully created
            //--- complete initialization
            m_chart_id=chart_id;
            m_objname =name;
            m_objtype =OBJ_BITMAP_LABEL;
            //--- succeed
            return(true);
           }
        }
     }
//--- error
   return(false);
  }

void CCanvas::Destroy(void)
  {
//--- delete object
   if(m_objname!=NULL)
     {
      ObjectDelete(m_chart_id,m_objname);
      m_chart_id=0;
      m_objname =NULL;
      m_objtype =WRONG_VALUE;
     }
//--- deallocate array
   ArrayFree(m_pixels);
//--- free resource
   if(m_rcname!=NULL)
     {
      ResourceFree(m_rcname);
      m_rcname=NULL;
     }
//--- zeroize data
   m_width =0;
   m_height=0;
  }

void CCanvas::Update(const bool redraw)
  {
//--- check
   if(m_rcname==NULL)
      return;
//--- update resource and redraw
   if(ResourceCreate(m_rcname,m_pixels,m_width,m_height,0,0,0,m_format) && redraw)
      ChartRedraw(this.m_chart_id);
  }

bool CCanvas::Resize(const int width,const int height)
  {
//--- check
   if(m_rcname!=NULL && width>0 && height>0)
      if(ArrayResize(m_pixels,width*height)>0)
        {
         m_width =width;
         m_height=height;
         //--- initialize data with zeros
         ArrayInitialize(m_pixels,0);
         //--- create dynamic resource
         if(ResourceCreate(m_rcname,m_pixels,m_width,m_height,0,0,0,m_format))
           {
            //--- bind object with resource
            if(m_objname!=NULL && ObjectSetString(m_chart_id,m_objname,OBJPROP_BMPFILE,m_rcname))
               return(true);
           }
        }
//--- error
   return(false);
  }

void CCanvas::Erase(const uint clr)
  {
   ArrayInitialize(m_pixels,clr);
  }

uint CCanvas::PixelGet(const int x,const int y) const
  {
//--- check coordinates
   if(x>=0 && x<m_width && y>=0 && y<m_height)
      return(m_pixels[y*m_width+x]);
//--- error
   return(0);
  }

void CCanvas::PixelSet(const int x,const int y,const uint clr)
  {
//--- check coordinates
   if(x>=0 && x<m_width && y>=0 && y<m_height)
      m_pixels[y*m_width+x]=clr;
  }

void CCanvas::LineVertical(int x,int y1,int y2,const uint clr)
  {
   int tmp;
//--- sort by Y
   if(y1>y2)
     {
      tmp=y1;
      y1 =y2;
      y2 =tmp;
     }
//--- line is out of image boundaries
   if(y2<0 || y1>=m_height || x<0 || x>=m_width)
      return;
//--- stay withing image boundaries
   if(y1<0)
      y1=0;
   if(y2>=m_height)
      y2=m_height-1;
//--- draw line
   int index=y1*m_width+x;
   for(int i=y1; i<=y2; i++,index+=m_width)
      m_pixels[index]=clr;
  }

void CCanvas::LineHorizontal(int x1,int x2,int y,const uint clr)
  {
   int tmp;
//--- sort by X
   if(x1>x2)
     {
      tmp=x1;
      x1 =x2;
      x2 =tmp;
     }
//--- line is out of image boundaries
   if(x2<0 || x1>=m_width || y<0 || y>=m_height)
      return;
//--- stay withing image boundaries
   if(x1<0)
      x1=0;
   if(x2>=m_width)
      x2=m_width-1;
//--- draw line
   ArrayFill(m_pixels,y*m_width+x1,(x2-x1)+1,clr);
  }

void CCanvas::Line(int x1,int y1,int x2,int y2,const uint clr)
  {
//--- line is out of image boundaries
   if((x1<0 && x2<0) || (y1<0 && y2<0))
      return;
   if(x1>=m_width && x2>=m_width)
      return;
   if(y1>=m_height && y2>=m_height)
      return;
//--- get length by X and Y
   int dx=(x2>x1)? x2-x1 : x1-x2;
   int dy=(y2>y1)? y2-y1 : y1-y2;
   if(dx==0)
     {
      //--- vertical line
      LineVertical(x1,y1,y2,clr);
      return;
     }
   if(dy==0)
     {
      //--- horizontal line
      LineHorizontal(x1,x2,y1,clr);
      return;
     }
//--- get direction by X and Y
   int  sx=(x1<x2)? 1 : -1;
   int  sy=(y1<y2)? 1 : -1;
   int  er=dx-dy;
   bool draw=false;
//--- continue to draw line
   while(x1!=x2 || y1!=y2)
     {
      if(x1<0 || x1>=m_width ||
         y1<0 || y1>=m_height)
        {
         if(draw)
            return;
        }
      else
        {
         //--- draw pixel
         m_pixels[y1*m_width+x1]=clr;
         draw=true;
        }
      //--- get coordinates of next pixel
      int er2=er<<1;
      if(er2>-dy)
        {
         er-=dy;
         x1+=sx;
        }
      if(er2<dx)
        {
         er+=dx;
         y1+=sy;
        }
     }
//--- set pixel at the end
   PixelSet(x2,y2,clr);
  }

void CCanvas::Rectangle(int x1,int y1,int x2,int y2,const uint clr)
  {
   LineHorizontal(x1,x2,y1,clr);
   LineVertical(x2,y1,y2,clr);
   LineHorizontal(x2,x1,y2,clr);
   LineVertical(x1,y2,y1,clr);
  }

void CCanvas::Circle(int x,int y,int r,const uint clr)
  {
   int f   =1-r;
   int dd_x=1;
   int dd_y=-2*r;
   int dx  =0;
   int dy  =r;
   int xx,yy;
//--- draw
   while(dy>=dx)
     {
      xx=x+dx;
      if(xx>=0 && xx<m_width)
        {
         yy=y+dy;
         if(yy>=0 && yy<m_height)
            m_pixels[yy*m_width+xx]=clr;
         yy=y-dy;
         if(yy>=0 && yy<m_height)
            m_pixels[yy*m_width+xx]=clr;
        }
      xx=x-dx;
      if(xx>=0 && xx<m_width)
        {
         yy=y+dy;
         if(yy>=0 && yy<m_height)
            m_pixels[yy*m_width+xx]=clr;
         yy=y-dy;
         if(yy>=0 && yy<m_height)
            m_pixels[yy*m_width+xx]=clr;
        }
      xx=x+dy;
      if(xx>=0 && xx<m_width)
        {
         yy=y+dx;
         if(yy>=0 && yy<m_height)
            m_pixels[yy*m_width+xx]=clr;
         yy=y-dx;
         if(yy>=0 && yy<m_height)
            m_pixels[yy*m_width+xx]=clr;
        }
      xx=x-dy;
      if(xx>=0 && xx<m_width)
        {
         yy=y+dx;
         if(yy>=0 && yy<m_height)
            m_pixels[yy*m_width+xx]=clr;
         yy=y-dx;
         if(yy>=0 && yy<m_height)
            m_pixels[yy*m_width+xx]=clr;
        }
      //---
      if(f>=0)
        {
         dy--;
         dd_y+=2;
         f+=dd_y;
        }
      dx++;
      dd_x+=2;
      f+=dd_x;
     }
  }

void CCanvas::FillCircle(int x,int y,int r,const uint clr)
  {
   int f   =1-r;
   int dd_x=1;
   int dd_y=-2*r;
   int dx  =0;
   int dy  =r;
//--- draw
   while(dy>=dx)
     {
      LineHorizontal(x-dy,x+dy,y-dx,clr);
      LineHorizontal(x-dy,x+dy,y+dx,clr);
      //---
      if(f>=0)
        {
         LineHorizontal(x-dx,x+dx,y-dy,clr);
         LineHorizontal(x-dx,x+dx,y+dy,clr);
         dy--;
         dd_y+=2;
         f+=dd_y;
        }
      dx++;
      dd_x+=2;
      f+=dd_x;
     }
  }

void CCanvas::FillRectangle(int x1,int y1,int x2,int y2,const uint clr)
  {
   int tmp;
//--- sort vertexes
   if(x2<x1)
     {
      tmp=x1;
      x1 =x2;
      x2 =tmp;
     }
   if(y2<y1)
     {
      tmp=y1;
      y1 =y2;
      y2 =tmp;
     }
//--- out of screen boundaries
   if(x2<0 || y2<0 || x1>=m_width || y1>=m_height)
      return;
//--- stay withing screen boundaries
   if(x1<0)
      x1=0;
   if(y1<0)
      y1=0;
   if(x2>=m_width)
      x2=m_width -1;
   if(y2>=m_height)
      y2=m_height-1;
   int len=(x2-x1)+1;
//--- set pixels
   for(; y1<=y2; y1++)
      ArrayFill(m_pixels,y1*m_width+x1,len,clr);
  }

// ---- Indexed banner pixels ----
// Copy the banner palette and pixels once at startup; a copy failure fails init.
bool LoadEmbeddedAssets()
{
   // The first 768 bytes hold the RGB palette. The remaining bytes index the
   // palette in row-major order for the 588 x 181 NYX banner.
   static const uchar indexedBanner[]={
      1,0,4,3,0,9,1,0,15,5,0,12,4,1,10,6,0,14,5,1,12,6,1,13,6,1,14,4,3,9,5,2,
      15,7,1,15,6,0,23,7,1,16,8,1,18,7,2,16,9,1,20,8,2,19,9,2,18,9,2,19,9,2,20,6,
      4,19,10,2,20,11,1,23,10,2,21,12,0,27,10,2,22,11,2,21,11,2,22,11,2,23,10,3,21,12,2,24,
      7,5,22,12,0,35,12,2,25,11,3,23,13,2,25,12,3,23,13,2,26,12,3,24,12,3,25,12,3,26,4,8,
      22,14,2,27,13,3,25,13,3,26,13,3,27,6,5,36,13,3,28,12,4,26,14,3,26,15,2,29,14,3,27,14,
      3,28,15,3,28,10,6,26,16,2,31,15,3,29,14,4,27,15,3,30,14,4,28,15,3,31,16,3,29,16,3,30,
      14,4,31,16,3,31,15,4,29,8,8,27,16,3,32,15,4,30,14,5,28,15,4,31,17,3,31,18,2,34,16,4,
      29,17,3,32,16,4,30,17,3,33,16,4,31,16,4,32,18,3,32,18,3,33,17,1,46,15,5,31,17,4,31,12,
      7,29,17,4,32,17,4,33,19,3,34,18,4,32,19,3,35,18,4,33,18,4,34,15,6,32,17,5,32,18,4,35,
      17,5,34,19,4,34,20,3,37,7,11,30,19,4,35,19,4,36,18,5,34,20,4,36,20,4,37,19,5,35,19,5,
      36,19,5,37,21,4,37,20,5,36,21,4,39,20,5,37,17,7,35,20,5,38,14,9,34,19,6,37,21,5,37,22,
      4,40,16,5,51,21,5,38,21,5,39,21,5,40,22,5,39,23,4,42,5,15,33,22,5,40,21,6,39,22,5,43,
      23,5,41,23,5,42,22,6,40,25,4,45,22,6,43,24,5,43,23,6,41,16,10,39,25,2,57,20,8,40,23,6,
      43,22,7,42,24,6,43,24,6,46,26,5,46,25,6,45,14,13,39,26,6,46,27,5,49,25,7,44,10,13,55,24,
      8,45,27,6,48,26,7,47,20,11,45,27,7,49,25,7,55,26,8,48,28,7,49,29,6,52,29,7,51,28,8,51,
      4,22,43,30,7,53,32,6,56,25,11,50,30,8,53,16,17,46,34,6,60,32,8,56,31,9,55,27,10,63,34,8,
      59,25,14,56,37,6,66,34,9,59,31,12,57,36,9,63,39,8,68,36,11,63,15,24,58,39,10,68,26,19,58,42,
      8,73,34,14,64,33,13,77,4,33,59,43,11,74,41,13,69,46,9,80,31,19,71,47,12,80,45,15,75,50,11,87,
      27,26,72,38,17,91,52,14,87,56,11,96,22,37,74,57,15,97,42,25,85,69,5,127,54,20,91,4,48,80,63,15,
      107,33,35,100,63,20,103,70,18,116,75,14,152,70,24,114,78,20,129,60,34,106,91,7,167,37,53,89,76,27,123,7,
      69,112,83,28,134,48,46,145,92,25,148,87,33,142,94,33,154,98,38,162,105,33,171,87,50,132,60,73,117,121,27,196,
      5,97,144,106,42,174,115,43,187,103,54,179,121,49,196,114,71,158,130,53,209,71,99,151,118,66,203,99,80,210,137,60,
      218,12,139,187,149,67,228,141,76,223,134,91,207,160,79,237,87,125,192,167,90,241,143,113,226,176,101,244,136,142,195,47,
      185,226,185,114,246,191,129,247,141,167,217,200,144,248,212,162,250,155,199,233,217,186,250,124,234,251,226,216,252,237,248,254,
      116,130,147,149,155,147,147,155,159,168,167,167,173,173,173,177,173,173,168,168,159,164,159,156,155,145,140,134,122,108,103,97,
      97,91,89,89,80,89,89,74,66,54,52,45,39,39,37,35,30,20,20,19,30,30,19,17,17,17,15,15,15,15,15,17,
      15,18,21,15,15,17,21,15,21,21,21,21,21,32,21,21,21,21,21,32,21,32,32,32,32,32,32,42,32,42,42,42,
      42,42,42,42,42,42,42,42,42,42,42,42,42,42,42,42,42,42,42,42,42,42,42,42,21,42,21,42,21,42,21,42,
      21,42,21,42,21,42,21,21,21,21,21,21,21,21,21,21,21,21,21,21,15,21,15,21,15,15,15,17,21,17,17,15,
      17,17,17,17,30,19,30,17,17,17,17,19,19,30,30,30,27,35,37,30,28,35,49,44,49,58,58,58,58,58,58,45,
      60,66,76,86,87,100,111,119,130,134,140,143,150,159,159,164,168,168,173,173,175,179,179,179,179,179,185,185,185,186,185,186,
      186,185,179,177,179,177,177,175,175,175,167,173,168,173,167,168,167,164,168,164,164,159,164,156,153,151,143,143,145,145,145,145,
      158,156,153,143,151,147,140,110,104,111,95,81,87,65,52,38,38,34,29,28,16,24,24,24,16,22,22,16,16,16,16,24,
      24,28,35,30,26,26,27,22,19,19,17,17,14,11,8,8,7,6,6,3,6,6,6,6,3,6,3,6,6,8,8,8,
      8,8,15,15,15,15,17,13,14,18,15,17,18,18,18,17,14,17,17,19,30,20,24,27,28,39,45,52,52,53,57,59,
      57,75,87,87,77,77,81,77,77,68,68,59,54,76,69,57,53,50,44,31,31,29,28,28,30,24,24,35,26,24,24,30,
      27,24,24,22,22,14,14,13,13,15,8,8,11,8,8,11,8,8,11,5,11,11,11,11,13,13,15,13,15,14,14,15,
      17,14,17,14,16,19,19,20,16,24,24,35,29,35,40,45,45,46,53,51,54,51,57,63,59,57,43,57,57,54,57,78,
      87,75,87,91,81,90,110,122,117,128,117,133,145,145,156,164,161,164,167,161,161,158,161,173,173,173,177,175,177,179,179,179,
      179,185,185,189,189,189,189,189,190,189,185,185,175,170,167,164,167,164,150,150,151,145,145,145,145,143,128,134,116,116,103,92,
      91,63,63,57,66,44,40,35,35,28,28,30,24,24,35,35,28,28,35,35,24,28,28,37,37,35,29,31,44,50,52,58,
      54,54,57,76,84,91,97,97,105,119,130,122,134,134,125,128,134,134,128,133,140,128,122,128,122,116,126,105,92,94,74,52,
      50,50,39,35,31,27,30,19,19,14,14,14,126,126,134,147,155,156,156,164,168,173,173,173,177,177,179,186,177,177,177,173,
      177,177,168,164,164,156,147,147,140,128,119,88,81,91,89,91,97,105,97,89,84,84,74,58,52,45,44,37,35,30,24,30,
      30,30,30,30,18,17,17,17,15,15,21,17,17,17,21,18,21,17,21,21,21,21,21,21,21,30,32,21,21,32,21,32,
      42,42,32,32,42,32,42,42,42,42,42,42,42,42,42,42,42,42,42,42,42,42,42,42,42,42,42,42,42,42,42,42,
      42,42,42,42,42,42,42,42,42,42,42,42,42,42,21,42,42,21,21,21,21,21,21,42,21,21,32,21,21,21,21,21,
      21,21,21,21,21,17,21,17,17,30,21,30,17,21,30,30,30,30,20,17,17,17,17,30,22,35,30,30,35,37,44,39,
      39,40,49,49,60,58,58,70,66,60,66,54,76,87,87,100,109,111,125,125,147,147,151,153,159,164,168,173,177,179,179,179,
      185,186,185,190,189,189,190,189,189,189,189,185,189,186,186,190,185,185,179,179,179,177,177,175,177,175,177,173,177,173,173,173,
      173,167,167,164,159,159,159,164,159,158,158,158,167,158,156,151,151,143,129,121,101,92,87,87,65,57,43,43,41,40,29,29,
      28,24,24,35,28,24,24,26,26,24,26,29,31,29,35,28,30,26,27,24,20,18,14,14,15,13,8,8,10,7,6,7,
      7,6,3,6,3,6,3,6,7,8,8,15,11,8,15,15,17,17,17,17,17,14,14,17,30,30,30,16,16,19,20,24,
      30,35,37,28,40,45,53,53,57,59,71,84,87,100,95,100,105,90,77,77,68,77,65,57,76,62,57,53,38,45,44,44,
      36,31,29,28,35,24,30,30,24,22,24,24,24,20,22,20,16,17,13,13,15,13,13,11,13,11,13,14,13,13,13,13,
      13,15,15,13,13,13,13,14,18,14,17,14,14,19,19,19,16,19,20,24,28,28,27,26,29,31,34,34,53,53,57,63,
      63,57,62,63,57,76,57,57,57,54,63,86,77,87,81,81,103,117,117,125,129,123,142,150,157,164,161,167,167,170,173,167,
      164,170,175,175,175,175,179,179,179,185,185,185,189,189,194,194,194,194,194,194,189,189,185,179,175,175,167,173,173,162,156,158,
      156,151,150,145,145,140,134,122,108,116,103,86,63,74,74,74,53,44,39,29,29,26,27,35,35,28,35,35,29,29,37,35,
      28,31,37,39,31,34,44,44,52,66,57,54,62,78,86,92,97,111,100,103,108,128,140,140,140,140,140,143,143,143,145,143,
      140,128,133,128,108,103,105,92,91,84,74,58,50,45,36,37,37,27,30,18,19,14,14,14,126,130,134,140,147,159,164,164,
      173,173,177,177,177,179,186,185,186,190,186,179,177,186,177,173,173,164,156,156,151,145,129,122,109,100,97,97,89,102,97,89,
      89,89,62,74,66,58,44,39,37,37,35,35,30,30,30,19,30,17,30,17,30,17,30,17,30,17,30,32,30,32,21,32,
      32,30,32,30,32,32,32,32,32,32,32,32,42,32,42,42,32,42,42,42,42,42,42,99,42,99,42,99,42,99,99,99,
      42,42,42,42,42,42,42,42,42,42,99,42,42,42,42,42,42,42,42,42,42,42,42,42,42,42,42,42,42,42,21,42,
      42,42,32,32,42,21,42,32,32,32,32,32,32,32,32,21,30,32,20,30,30,30,30,32,30,30,30,30,30,35,22,20,
      20,17,26,30,30,35,35,35,49,37,39,40,58,50,60,52,58,66,74,66,66,76,89,91,92,100,101,130,122,140,151,145,
      143,153,156,159,168,177,177,177,186,185,185,189,194,190,194,194,194,194,194,194,194,194,194,194,194,194,189,189,189,185,189,189,
      189,190,179,185,186,179,179,186,179,186,186,179,175,173,177,170,173,173,173,173,167,173,173,170,167,161,161,150,143,143,140,110,
      95,77,86,72,57,57,52,38,40,34,34,29,28,23,37,37,35,35,29,39,31,28,29,31,29,29,29,26,28,29,24,22,
      20,17,14,18,13,8,13,8,8,8,3,3,3,6,3,3,7,10,8,8,8,10,15,13,13,18,17,19,20,17,20,22,
      20,19,19,20,22,35,30,22,24,24,24,35,39,29,31,44,52,53,57,78,84,91,92,92,106,111,104,111,103,90,81,77,
      61,79,84,62,59,57,53,50,45,34,46,34,31,26,28,28,35,24,35,24,20,22,30,24,24,20,20,20,14,14,14,14,
      13,13,14,15,15,15,18,18,18,14,14,13,17,13,13,14,13,14,18,14,18,19,18,19,20,19,22,22,20,16,24,24,
      26,28,28,29,39,44,45,53,43,57,59,59,57,72,65,78,72,76,63,63,57,51,65,65,91,100,100,100,119,117,129,133,
      142,142,158,157,157,170,170,173,175,175,175,173,170,173,175,179,179,179,185,185,189,194,194,194,194,194,194,197,197,197,194,191,
      194,190,179,179,175,175,175,175,170,162,167,164,158,157,156,145,133,133,128,108,119,104,97,84,63,72,62,54,52,40,44,40,
      29,28,29,35,27,26,29,37,37,39,39,39,44,44,44,45,36,38,52,52,57,84,84,72,84,92,103,111,119,122,122,134,
      147,151,147,143,147,150,150,150,150,153,150,143,140,133,128,128,120,100,100,92,89,66,66,52,45,44,44,28,37,27,17,18,
      15,18,15,14,116,130,134,134,147,147,159,164,173,177,177,186,186,190,189,194,190,189,190,190,190,186,186,177,177,173,161,158,
      158,159,151,140,128,122,116,97,89,84,94,94,89,89,72,78,74,66,58,58,49,49,49,37,37,35,35,30,30,30,17,21,
      30,32,30,30,32,30,30,30,32,30,32,32,32,32,32,32,32,55,32,55,32,32,42,32,42,42,42,42,42,42,42,99,
      42,99,99,99,99,99,99,99,124,99,99,99,124,99,124,99,99,99,99,124,99,124,99,124,99,124,42,99,42,99,42,99,
      42,99,42,42,42,42,42,42,42,42,42,42,42,42,42,42,42,42,32,32,32,32,32,32,32,32,32,32,32,30,32,30,
      32,30,30,30,35,32,30,35,35,30,30,30,30,35,30,35,35,35,35,49,40,40,40,45,60,52,58,53,66,76,78,71,
      86,102,105,105,109,111,130,130,147,155,151,155,159,168,168,177,177,186,186,190,189,194,194,194,197,197,197,197,200,197,204,197,
      197,197,197,204,194,197,197,194,194,194,194,194,189,189,189,189,194,189,189,189,189,189,185,179,179,179,179,175,179,177,177,177,
      186,179,175,170,170,161,157,145,145,141,125,101,81,77,65,62,57,43,52,52,34,39,39,39,39,39,39,40,34,40,41,40,
      34,34,39,40,29,34,29,29,29,26,26,24,20,17,15,15,13,8,8,7,7,10,6,7,6,6,8,8,6,8,11,11,
      11,13,15,14,18,18,20,30,30,24,30,30,20,24,26,30,35,39,28,30,30,26,35,39,29,40,45,60,57,76,87,92,
      105,101,101,113,130,130,120,113,120,101,87,78,78,79,79,57,57,57,38,44,52,44,34,29,26,26,24,24,26,24,24,24,
      20,19,20,19,20,20,22,20,19,14,17,18,15,14,19,18,19,17,19,19,19,19,14,14,17,17,17,19,19,19,19,19,
      16,20,22,22,22,24,16,23,24,24,24,24,28,29,29,44,34,53,57,51,63,59,63,72,72,77,75,87,91,78,76,63,
      63,65,56,72,81,103,116,122,117,123,143,145,150,158,157,161,170,170,175,175,175,175,175,175,179,179,185,185,185,185,189,189,
      191,194,202,197,195,197,202,205,204,197,194,194,189,185,179,179,179,179,175,170,170,167,173,161,161,161,150,133,140,133,128,119,
      103,92,91,86,84,57,53,52,58,45,40,39,39,37,35,35,29,31,31,44,36,45,50,50,36,52,43,53,54,54,62,54,
      76,89,94,89,103,108,122,128,128,140,143,151,153,156,156,156,158,158,158,156,150,150,153,143,143,143,133,125,111,100,100,72,
      57,54,52,58,44,44,37,28,27,22,17,17,18,15,18,14,115,139,134,139,134,147,151,164,168,177,177,179,186,190,194,194,
      194,194,200,197,194,190,185,186,179,177,173,167,167,164,151,143,140,122,122,109,89,84,84,89,89,84,89,86,76,74,70,66,
      58,70,49,37,39,39,39,35,30,30,24,30,30,30,35,30,35,49,49,35,49,35,55,49,55,55,55,32,55,55,67,55,
      67,67,67,67,42,67,42,42,42,99,42,99,99,99,99,99,124,99,124,124,124,124,124,124,124,124,124,124,124,124,124,124,
      124,124,124,124,124,124,124,124,124,124,124,124,124,124,99,124,99,99,99,42,42,42,42,42,42,42,42,67,42,67,42,67,
      67,32,32,32,32,55,55,32,55,55,32,55,35,32,35,49,49,35,35,40,40,35,35,37,37,39,40,40,29,40,41,58,
      41,52,60,66,66,60,60,57,84,86,86,102,102,105,101,126,130,130,134,143,151,151,156,159,168,173,177,186,186,190,190,194,
      194,197,197,202,204,204,197,204,204,204,207,205,204,205,204,204,204,202,204,204,202,197,194,194,194,194,194,197,194,197,194,194,
      194,185,189,185,185,185,179,185,179,179,186,190,179,175,175,170,161,161,150,153,140,125,104,100,81,65,65,78,57,57,43,52,
      43,40,45,58,34,45,52,45,45,48,46,52,46,41,40,41,34,34,29,41,29,26,26,20,19,14,13,14,13,8,10,8,
      8,8,11,15,10,8,8,8,8,13,13,13,13,18,17,19,19,19,24,30,35,35,26,26,30,35,29,39,39,39,39,35,
      31,37,40,34,45,60,53,53,78,79,87,95,101,104,120,121,121,121,121,126,126,86,78,79,76,59,59,53,53,43,41,45,
      36,44,35,26,26,24,24,24,22,20,24,20,20,20,22,22,20,20,30,20,20,19,17,17,16,16,20,22,22,19,20,20,
      20,16,20,19,16,14,20,22,20,22,22,16,20,24,24,24,24,28,26,16,26,35,26,31,28,31,34,36,43,51,57,61,
      68,68,77,81,97,92,91,91,81,72,72,86,72,56,72,81,103,119,122,122,117,129,142,145,150,158,164,170,175,175,179,175,
      176,179,179,179,185,185,185,189,189,194,194,194,197,204,197,197,202,204,205,202,197,194,194,194,189,185,185,185,185,179,175,175,
      170,170,167,162,161,150,142,143,140,117,108,100,80,75,105,86,65,76,58,58,50,58,44,40,39,39,31,29,39,39,36,45,
      43,52,52,43,43,43,51,57,63,63,72,84,75,91,105,105,122,128,129,133,143,145,153,156,158,164,161,167,167,161,158,158,
      158,158,156,150,145,145,122,119,111,105,91,84,54,54,54,50,44,37,35,30,22,19,19,18,15,14,15,13,105,126,126,130,
      134,140,151,156,164,173,177,186,185,190,197,204,204,197,204,200,197,200,194,190,179,179,177,173,168,168,164,151,140,134,128,116,
      109,97,89,84,84,86,75,89,94,94,83,74,70,70,58,49,49,49,40,49,49,35,35,35,35,35,70,49,49,55,49,55,
      55,55,55,55,55,55,55,55,55,55,85,67,67,67,67,67,67,42,99,99,42,99,99,99,99,124,124,124,124,124,124,124,
      124,124,124,124,124,124,124,124,124,124,124,124,124,124,124,124,124,124,124,124,124,124,124,124,124,124,124,124,124,124,99,124,
      42,99,42,42,99,42,99,42,67,67,67,67,67,67,67,55,67,55,55,55,55,55,55,55,55,49,35,55,55,49,49,60,
      49,40,49,40,44,41,49,40,34,45,45,52,50,53,69,74,69,76,76,86,87,100,105,100,103,119,125,134,140,138,141,151,
      164,168,168,167,173,177,179,190,194,194,194,200,197,204,204,204,204,202,205,207,207,208,214,208,208,205,205,205,205,208,207,205,
      205,205,204,202,202,202,204,204,197,197,197,194,194,194,194,189,189,189,189,185,185,179,179,186,175,170,167,161,158,150,145,140,
      125,110,110,90,81,72,63,61,57,62,43,52,53,52,53,52,46,53,53,43,53,59,57,69,53,45,46,46,46,34,29,34,
      29,28,24,16,19,17,13,15,11,11,8,6,7,8,8,15,10,15,8,5,11,13,13,17,17,13,19,20,20,24,30,35,
      39,35,26,26,29,29,34,34,40,34,31,31,45,45,45,52,43,53,63,86,87,92,101,111,104,125,121,120,120,120,104,120,
      100,87,87,79,51,51,53,48,38,34,40,46,44,40,35,26,28,24,24,22,22,27,24,16,30,24,16,20,20,24,30,24,
      22,24,24,16,16,26,28,28,27,27,35,24,16,24,20,22,24,24,24,26,28,24,28,35,35,29,28,26,28,26,26,26,
      26,29,29,36,34,36,38,38,57,53,51,86,77,77,81,81,90,100,100,92,92,72,86,92,72,72,88,90,108,108,128,123,
      128,133,150,150,150,164,167,177,176,179,179,179,185,181,185,189,189,189,189,194,197,197,197,202,202,205,205,205,205,205,197,197,
      194,194,194,194,189,189,185,185,179,175,179,179,170,170,167,158,156,145,143,143,128,98,103,97,75,91,89,63,63,74,54,52,
      45,49,45,40,41,35,34,31,44,50,50,52,53,54,54,54,54,57,62,57,65,75,89,91,97,106,116,130,134,133,143,150,
      150,150,161,161,167,167,170,167,167,161,167,168,161,158,158,156,153,133,122,122,111,97,89,62,62,66,50,44,37,37,35,30,
      22,19,18,18,18,15,18,13,102,105,109,130,134,134,147,155,159,173,177,179,186,190,194,197,205,207,205,204,204,204,194,194,
      190,179,179,173,167,168,168,156,147,147,143,134,119,111,89,89,84,84,84,89,84,84,84,94,70,66,58,58,58,60,41,49,
      49,49,49,49,49,49,49,70,70,49,85,70,85,70,85,85,85,55,85,55,85,67,67,67,67,67,67,99,99,99,99,99,
      99,99,124,124,124,124,124,124,124,124,160,124,160,124,160,160,160,160,160,160,160,160,160,160,160,160,160,160,160,160,160,160,
      160,160,160,124,160,124,124,124,124,124,124,124,124,99,124,99,99,99,99,99,99,99,67,67,99,67,67,67,67,67,85,55,
      55,55,55,49,55,55,55,49,49,49,60,49,58,60,60,60,60,58,46,46,48,53,46,60,53,76,69,76,94,87,92,105,
      105,106,111,119,130,134,134,147,147,153,159,168,173,168,173,177,186,185,189,194,194,200,197,204,204,205,207,205,208,208,214,208,
      214,216,216,214,216,214,214,214,208,208,208,208,208,208,208,205,204,202,197,194,197,197,202,204,194,191,189,194,189,189,185,185,
      185,186,179,175,175,170,170,161,150,145,143,128,125,121,103,81,81,91,78,65,59,51,57,57,53,52,53,57,57,53,57,59,
      86,76,59,57,57,60,66,48,46,45,34,40,26,16,24,19,17,13,8,13,8,8,8,6,8,8,8,8,8,8,8,15,
      13,13,16,17,16,24,24,26,29,29,29,41,41,34,40,34,34,34,40,45,44,43,38,46,45,52,53,57,78,87,87,106,
      101,113,120,104,121,121,98,110,113,113,101,90,101,91,68,57,53,57,46,44,31,29,31,45,40,40,28,24,24,24,24,30,
      24,26,22,20,24,24,16,24,20,30,26,26,26,29,28,26,28,23,26,26,28,29,35,28,28,29,30,26,26,29,35,39,
      29,31,40,39,44,31,29,39,29,31,29,29,29,29,34,38,53,54,43,53,63,68,75,92,77,101,104,101,113,103,101,100,
      100,91,91,81,77,92,90,101,108,117,117,128,143,145,150,158,164,173,175,175,179,179,185,185,185,189,194,194,197,197,197,197,
      197,202,202,205,205,205,205,205,205,202,197,194,197,194,189,189,189,185,185,179,179,179,176,175,175,167,157,158,158,150,143,140,
      108,103,100,81,97,75,65,84,76,62,58,60,50,50,52,52,45,45,40,45,54,54,54,54,54,74,84,62,62,84,63,84,
      81,100,92,97,119,134,140,143,143,145,156,164,164,167,167,170,170,175,170,170,170,177,173,162,161,157,164,158,145,127,119,103,
      97,86,78,62,66,50,50,44,37,35,35,22,22,18,17,17,15,18,13,13,102,105,97,109,126,134,134,140,151,168,173,173,
      179,186,185,194,197,205,214,207,205,204,197,197,194,185,186,179,173,173,168,164,151,145,143,134,122,116,109,94,84,78,84,76,
      84,94,78,84,84,76,83,66,66,83,60,70,70,58,70,49,58,70,70,70,70,70,70,93,85,70,85,85,85,85,85,85,
      85,67,85,67,99,99,99,99,99,99,99,99,124,124,124,124,124,124,124,160,160,160,160,160,160,160,160,160,160,160,160,160,
      160,160,160,184,160,184,160,160,160,160,160,160,160,160,160,160,160,160,160,160,160,124,124,124,124,124,124,124,124,124,124,99,
      99,99,99,99,99,99,67,67,67,67,85,67,85,85,55,85,55,70,85,70,70,70,64,60,70,70,66,70,58,60,58,60,
      57,69,60,60,71,94,79,86,102,102,105,102,106,119,130,138,140,147,151,151,164,164,167,173,177,173,186,186,189,194,194,194,
      200,204,204,204,205,207,208,214,216,216,217,216,218,220,216,216,218,216,216,216,214,208,208,208,208,208,208,202,202,202,197,202,
      205,204,197,194,194,189,189,189,189,185,179,177,175,179,170,173,170,167,168,157,150,145,145,133,129,110,103,100,92,91,86,65,
      59,59,63,59,57,52,57,76,76,57,71,86,77,65,78,71,65,66,53,53,45,45,45,31,24,26,22,14,15,15,15,11,
      13,8,8,8,8,8,8,11,8,8,15,13,15,17,16,18,20,35,28,29,39,39,34,34,45,46,45,45,45,46,46,45,
      44,45,53,53,52,53,59,87,102,106,111,107,113,120,104,113,120,104,101,101,95,101,100,106,95,63,57,59,54,50,34,39,
      29,28,31,35,29,35,28,26,27,24,30,20,22,24,24,24,26,20,26,16,26,35,31,29,35,39,29,29,29,29,29,29,
      29,35,29,29,31,31,31,35,31,40,44,37,44,36,44,34,36,38,38,45,50,44,44,31,29,38,46,54,63,63,57,63,
      75,77,81,90,90,119,119,120,104,100,109,103,116,90,100,100,103,81,103,88,104,108,117,140,145,142,158,167,173,179,179,179,
      185,179,185,185,189,194,194,197,197,202,202,202,205,205,205,205,205,202,202,202,197,195,197,194,194,189,189,189,185,181,179,179,
      179,175,170,170,161,161,161,158,150,133,128,119,103,97,91,81,89,84,86,84,62,54,54,52,45,58,53,53,45,52,53,52,
      66,74,74,76,84,84,72,84,84,91,102,105,109,111,103,119,134,147,140,143,145,158,164,168,173,173,175,173,175,177,175,175,
      175,175,170,162,161,164,158,142,133,125,90,81,81,72,57,57,52,45,49,37,37,37,35,22,19,18,17,17,15,15,18,15,
      87,102,105,105,109,126,134,140,147,159,168,173,177,179,185,194,197,202,208,214,207,205,204,204,194,190,185,186,177,177,167,164,
      156,147,147,147,126,109,105,94,84,94,76,74,84,84,84,84,86,94,94,94,94,69,83,83,60,70,83,93,70,93,93,93,
      83,93,93,93,93,93,85,114,114,114,114,114,114,67,99,99,99,99,99,124,99,124,99,124,124,124,124,124,160,160,160,160,
      160,160,160,160,160,160,160,184,184,184,184,184,184,184,184,184,184,184,184,184,184,184,184,184,184,184,184,184,160,160,160,160,
      160,160,160,160,160,160,124,160,124,124,124,124,124,124,99,99,99,99,99,99,114,99,114,85,85,85,85,85,85,85,85,85,
      93,93,70,83,83,60,70,53,60,70,49,60,69,57,60,61,79,96,94,102,115,102,102,107,111,130,140,143,151,155,159,164,
      168,177,175,179,179,179,185,189,194,194,194,204,204,205,207,207,212,214,216,216,220,218,220,220,226,220,226,220,220,220,220,216,
      216,216,216,216,216,216,208,205,205,205,205,205,205,197,202,197,189,189,189,189,179,179,179,175,170,170,173,170,170,158,158,159,
      145,143,128,125,125,119,111,100,97,91,102,84,79,86,86,78,59,78,86,94,78,68,87,102,87,92,86,86,86,53,48,43,
      45,45,40,29,24,30,17,13,15,13,11,11,8,8,8,8,10,11,11,13,13,13,13,14,17,20,20,22,35,29,35,40,
      29,45,46,48,46,52,46,34,53,57,53,53,53,66,69,59,57,63,86,77,107,113,113,104,121,110,119,111,106,101,101,95,
      95,92,92,92,59,53,53,60,58,36,34,39,29,29,29,30,35,29,29,28,29,29,24,24,35,24,24,35,24,24,29,28,
      29,40,41,44,31,40,39,29,40,40,35,40,44,34,34,40,31,45,38,38,45,52,45,45,44,38,45,45,52,38,52,66,
      58,44,45,34,34,43,54,57,84,65,63,65,87,95,95,101,104,120,119,119,130,104,101,104,111,104,103,126,109,88,88,108,
      110,125,133,140,150,157,167,173,175,179,179,185,185,185,189,194,194,195,197,202,205,202,205,205,205,205,208,202,202,202,202,195,
      197,194,191,191,189,185,189,181,185,179,176,175,166,170,170,161,157,158,161,150,145,134,108,109,105,75,72,86,84,84,65,54,
      62,52,52,38,50,53,54,53,52,48,66,54,66,76,84,86,84,72,89,97,100,103,111,119,119,122,130,140,143,140,151,153,
      158,168,173,175,177,179,175,179,176,179,179,179,177,166,170,170,161,158,150,133,133,108,81,92,92,65,62,62,50,45,39,37,
      37,30,30,19,22,18,18,17,18,18,15,18,78,91,105,115,105,109,116,130,147,151,159,168,173,179,185,189,194,197,205,208,
      208,205,205,204,197,194,190,186,177,177,168,164,151,155,147,140,130,115,115,102,89,84,74,66,58,60,69,76,84,94,94,94,
      83,94,94,78,94,93,94,83,93,83,93,93,93,112,112,112,112,114,112,114,114,114,114,114,99,114,99,99,99,99,124,124,
      124,124,124,124,124,124,160,124,160,160,160,160,160,184,184,184,184,184,184,184,184,184,184,184,184,184,184,184,201,184,201,184,
      184,201,184,184,184,184,184,184,184,184,184,184,160,184,160,160,160,160,160,160,160,160,160,124,124,124,124,124,99,124,99,99,
      99,99,67,114,114,85,85,85,85,93,85,93,85,93,83,70,83,83,83,60,60,60,60,60,54,60,60,79,102,96,94,115,
      105,102,115,130,138,140,143,151,159,164,164,167,175,177,175,185,185,189,189,194,194,194,197,204,207,212,208,214,216,216,216,220,
      220,228,230,230,226,226,220,220,216,216,216,216,216,216,216,216,216,208,205,205,208,205,205,205,202,197,194,194,189,185,185,185,
      179,179,175,173,170,167,167,168,164,158,158,150,143,140,125,125,121,120,103,95,97,92,91,102,92,92,91,75,86,79,92,87,
      92,95,95,95,106,96,102,86,65,53,60,53,52,40,39,35,22,19,17,13,13,13,8,8,8,8,8,11,15,11,15,13,
      13,15,13,17,17,20,22,26,40,29,39,45,40,46,53,53,53,53,53,57,53,48,53,59,57,59,78,63,63,78,86,106,
      111,101,104,120,101,101,101,95,100,95,95,92,78,79,79,59,57,52,38,46,41,34,40,35,35,29,28,31,35,35,29,29,
      39,39,31,39,35,28,31,28,35,29,29,31,44,50,46,40,44,34,34,45,50,41,46,46,45,46,45,46,46,46,52,45,
      45,43,52,52,38,53,52,53,53,54,66,52,58,54,52,52,43,57,63,72,92,86,75,77,95,90,100,119,121,113,134,125,
      122,116,100,120,122,101,120,119,100,101,122,122,128,140,143,142,156,164,170,175,175,179,179,185,185,194,189,194,194,197,197,205,
      205,205,205,205,202,205,202,197,194,191,194,194,194,194,185,185,185,185,181,179,176,179,170,170,170,170,167,161,158,157,150,145,
      143,122,103,103,92,75,91,72,78,72,74,52,53,45,52,52,66,52,66,66,60,45,43,57,59,65,89,89,89,105,109,103,
      109,108,108,128,128,140,143,151,151,153,164,164,168,177,175,177,186,179,179,179,186,186,179,179,175,170,170,164,158,156,133,117,
      117,108,88,97,80,76,62,54,49,44,44,37,37,30,30,19,19,18,17,18,18,18,18,18,83,86,89,102,97,97,109,126,
      147,151,156,164,168,177,179,189,194,197,204,202,205,207,205,202,197,194,190,189,186,175,173,168,164,156,151,147,130,126,109,97,
      89,84,74,60,60,60,58,66,74,66,78,83,94,94,94,93,94,79,83,94,93,93,96,112,112,112,93,114,114,112,114,135,
      114,144,114,114,99,99,114,99,124,124,124,124,124,124,160,160,160,160,160,160,160,160,184,184,184,184,184,184,201,184,201,201,
      201,201,201,201,201,201,201,201,201,201,201,201,201,201,201,201,201,201,201,201,201,201,184,184,184,184,184,184,184,160,184,160,
      160,160,160,160,160,160,124,124,124,124,124,99,144,99,114,99,114,114,114,93,85,85,93,85,93,93,93,83,93,83,70,58,
      60,70,70,60,60,60,71,86,94,102,102,105,102,115,126,132,147,151,153,158,164,168,173,177,179,179,179,185,189,194,194,197,
      197,197,204,212,208,214,214,216,220,220,226,226,226,226,226,223,220,220,216,216,216,216,216,216,208,208,208,208,205,205,208,207,
      208,205,205,204,197,194,194,194,189,189,185,185,179,179,177,173,167,161,167,168,164,156,151,151,140,129,128,138,134,120,119,111,
      101,109,105,101,111,97,92,105,92,87,102,92,92,95,100,105,81,95,87,68,68,57,52,53,45,31,39,35,22,19,18,13,
      13,13,11,11,11,11,13,8,13,15,15,13,14,13,17,17,18,24,26,31,40,44,41,45,53,53,53,53,53,57,69,59,
      64,59,59,65,65,68,78,78,72,72,91,109,113,107,126,113,101,101,95,105,92,77,92,61,59,61,59,53,53,52,45,34,
      44,29,29,30,35,39,35,31,39,35,29,29,29,40,34,29,28,35,36,40,40,40,45,52,52,60,52,46,46,38,52,52,
      43,53,60,46,53,53,53,57,53,57,53,54,53,53,53,60,43,57,53,59,76,76,76,76,76,78,63,76,65,75,86,91,
      97,97,100,101,98,104,110,121,125,125,134,125,120,130,119,130,120,120,119,111,111,104,125,125,128,140,143,156,164,167,175,175,
      176,179,179,189,189,189,189,194,197,202,202,205,205,202,202,197,197,197,194,191,191,189,189,189,189,185,185,185,176,175,175,176,
      175,170,162,167,161,161,161,164,156,150,142,133,143,120,103,90,81,75,75,72,76,63,59,54,54,66,62,62,74,66,54,58,
      52,52,53,57,65,91,75,89,100,116,116,108,108,122,134,140,143,145,156,159,159,168,168,173,175,179,179,179,185,185,186,185,
      185,179,175,175,175,173,164,161,153,145,133,117,108,103,91,75,72,59,54,52,44,31,28,35,30,22,30,30,22,19,14,18,
      19,19,19,18,66,84,86,86,91,109,126,126,130,147,156,156,168,173,177,185,189,194,197,197,202,202,205,204,197,194,194,185,
      185,177,173,168,168,158,151,134,130,126,109,97,91,86,83,66,60,60,70,70,70,83,94,94,94,94,96,102,96,96,96,102,
      112,96,112,112,112,112,112,112,114,114,114,135,135,135,99,144,144,144,124,144,124,124,124,160,160,160,160,160,160,160,160,184,
      184,184,184,184,201,201,201,201,201,201,201,213,213,213,213,213,213,213,213,213,213,213,213,213,213,213,213,213,213,213,213,213,
      201,213,201,201,201,201,201,184,184,184,184,184,184,184,160,160,160,160,160,160,124,124,124,124,144,99,144,114,114,114,114,114,
      114,93,114,85,93,114,93,93,93,83,83,70,70,60,83,83,60,60,94,94,94,94,102,102,115,126,130,140,151,159,168,164,
      173,177,177,179,179,179,185,189,194,194,194,204,204,205,212,212,214,216,218,220,220,220,220,220,220,220,220,220,216,216,208,214,
      208,216,208,205,208,208,214,208,205,205,205,205,205,204,197,197,197,197,204,197,189,189,185,185,186,179,175,170,164,167,164,164,
      158,156,156,153,140,133,140,133,128,134,129,130,119,104,116,113,103,109,102,105,106,100,92,100,101,104,119,101,95,92,75,79,
      87,69,53,53,44,44,31,27,19,19,17,13,18,13,13,15,11,13,13,13,13,15,13,14,14,17,20,20,20,26,29,29,
      40,45,50,52,53,63,69,71,71,78,65,78,79,65,78,86,79,78,79,102,91,91,109,111,120,126,113,107,101,101,81,77,
      87,79,69,53,64,53,53,66,52,38,38,36,29,29,29,35,35,29,37,31,40,29,29,35,34,31,39,29,34,40,34,45,
      45,45,52,57,66,57,66,53,54,57,43,54,57,57,53,53,57,59,59,69,65,65,79,63,69,76,76,62,76,78,69,78,
      86,86,94,84,84,78,75,87,92,92,92,100,103,108,120,110,110,120,125,140,129,129,134,134,128,130,122,119,119,116,119,103,
      116,119,117,128,133,143,150,158,167,175,175,179,179,176,189,194,189,194,191,195,202,205,205,205,202,191,191,194,194,189,189,185,
      185,185,185,185,181,185,176,176,170,166,175,170,167,167,167,162,161,158,158,150,150,133,142,145,133,103,100,97,91,86,86,84,
      59,63,63,66,66,62,84,74,62,66,66,53,60,57,74,84,91,97,91,97,100,101,108,122,128,128,140,145,156,156,158,164,
      167,168,173,177,179,186,185,190,185,189,185,185,179,185,175,175,173,161,158,158,145,143,128,110,104,100,75,84,62,54,52,44,
      40,37,30,30,30,30,30,22,22,22,16,19,19,18,22,19,52,74,78,94,102,105,116,126,126,134,147,149,164,164,173,175,
      185,189,194,197,197,197,197,204,204,197,194,194,185,185,179,173,164,164,158,147,140,130,122,109,91,89,84,83,70,58,70,70,
      83,83,94,94,94,93,112,115,102,115,115,115,112,112,112,112,112,135,112,135,135,135,135,114,144,144,144,144,124,144,124,124,
      160,160,160,160,160,160,160,160,184,184,184,184,184,201,201,201,201,201,213,213,213,213,213,213,224,224,224,224,224,224,224,224,
      224,224,224,224,224,224,224,224,224,224,224,224,213,213,213,213,213,201,201,201,201,201,201,184,184,184,184,184,184,160,160,160,
      160,160,124,124,124,144,144,144,144,144,114,114,114,114,114,114,114,93,112,112,93,93,83,93,83,70,83,70,60,71,83,78,
      78,96,94,105,115,126,139,151,155,164,164,168,173,177,175,179,179,185,190,189,189,194,197,204,205,212,208,218,218,220,214,208,
      216,216,216,216,218,216,216,216,208,208,208,208,205,205,202,204,205,204,202,202,204,205,205,205,204,197,197,197,197,204,194,194,
      189,189,189,185,179,179,175,170,170,173,167,164,168,164,159,156,142,145,145,142,140,140,138,125,121,122,120,120,119,113,111,109,
      95,92,92,104,122,130,126,95,95,77,96,87,78,53,52,38,40,29,35,24,19,30,17,15,18,15,15,15,15,15,13,13,
      15,15,17,14,15,20,20,24,22,28,29,29,41,45,53,71,71,57,94,87,87,102,79,79,94,87,86,87,86,96,87,75,
      92,102,126,126,113,126,111,106,95,105,87,87,79,57,53,53,48,46,46,36,36,46,31,29,29,29,28,26,29,28,31,37,
      37,29,31,34,34,40,45,38,34,46,52,54,52,57,57,59,78,68,61,65,59,51,57,63,78,78,59,57,61,68,68,86,
      87,92,92,65,72,91,92,72,89,89,89,91,105,97,92,102,91,91,100,100,100,101,119,119,125,125,125,127,133,138,151,141,
      127,138,128,140,128,130,122,119,122,116,111,109,122,122,125,134,140,145,158,167,166,175,175,175,179,185,189,189,189,194,194,197,
      205,208,202,197,194,189,194,191,185,185,185,176,179,185,175,175,175,175,175,175,170,167,161,161,167,161,161,161,158,158,156,151,
      145,143,145,133,122,97,92,81,100,92,91,65,63,84,78,74,94,89,84,62,76,66,60,66,63,76,84,102,89,100,100,105,
      109,119,122,128,128,143,145,156,158,164,164,167,168,173,177,179,179,190,190,189,194,189,185,185,185,176,170,173,161,164,164,150,
      133,128,125,108,108,88,72,76,54,52,50,44,37,35,37,35,30,24,30,30,22,30,22,22,30,30,22,19,60,60,74,76,
      84,87,97,109,126,122,134,134,155,164,167,170,177,185,190,194,194,194,194,197,197,197,194,194,194,185,185,179,173,168,159,156,
      151,140,128,122,109,105,87,63,70,70,70,70,70,83,83,93,94,94,102,137,115,115,137,126,137,137,115,137,112,135,135,135,
      135,135,135,114,114,144,144,144,124,165,160,160,160,160,160,160,184,184,184,184,184,184,184,201,201,201,201,213,213,213,224,224,
      224,224,224,235,235,235,235,245,245,245,245,245,245,245,245,245,245,245,245,245,245,245,235,235,235,235,224,224,224,224,213,213,
      213,213,201,201,201,201,184,184,184,184,184,184,160,160,160,160,160,165,124,165,144,144,144,144,135,114,114,114,114,114,93,112,
      93,93,93,83,83,83,83,60,69,96,83,83,94,87,105,107,113,139,147,151,155,159,164,173,173,177,177,177,179,185,185,189,
      194,197,202,202,205,208,216,218,216,208,205,205,208,212,208,208,208,208,207,205,205,202,202,202,197,197,197,197,194,197,197,197,
      197,197,197,194,194,194,197,194,197,194,191,194,189,189,185,185,185,185,185,179,175,175,168,173,173,164,164,158,158,150,146,142,
      151,145,140,129,129,134,125,125,125,122,119,119,111,111,111,134,125,104,101,95,95,77,79,59,76,52,46,46,39,29,26,24,
      20,19,14,17,17,13,15,13,13,13,14,15,18,17,15,17,20,20,20,24,26,26,35,34,46,53,59,78,66,69,79,68,
      87,87,79,79,87,87,87,79,87,91,87,92,105,111,111,115,107,95,100,106,102,86,68,79,53,60,53,46,58,52,44,39,
      44,39,29,23,29,29,28,29,35,35,39,39,39,40,31,34,45,45,46,53,43,59,76,78,63,86,87,86,87,92,68,77,
      65,86,65,75,87,92,68,68,95,77,91,95,92,102,87,87,102,105,97,100,109,101,95,106,105,103,103,103,109,126,111,113,
      113,120,125,125,129,129,143,151,133,140,140,143,141,138,138,138,130,134,122,122,122,122,116,122,128,128,134,143,150,158,167,167,
      167,175,175,179,185,185,185,187,194,194,197,202,205,197,194,189,189,189,189,185,179,175,175,175,175,175,175,170,170,166,170,170,
      173,161,161,161,164,161,157,150,150,142,150,145,142,145,128,122,116,100,97,101,97,88,91,72,86,84,84,89,89,75,84,78,
      57,74,76,76,89,89,91,105,105,101,104,116,120,125,140,143,145,151,150,157,158,167,167,173,177,179,179,185,189,189,194,194,
      194,185,185,185,177,170,167,161,161,164,150,133,140,128,108,103,97,89,62,54,58,50,44,39,35,35,35,22,30,27,30,35,
      35,37,35,30,24,22,24,22,45,52,66,66,66,94,105,105,109,130,134,134,147,156,156,164,173,177,186,185,189,194,194,194,
      194,197,197,191,189,189,185,185,177,173,168,156,147,140,134,130,116,126,97,84,102,70,70,60,60,60,70,94,83,94,112,115,
      115,126,137,139,137,137,137,137,135,135,135,135,135,144,135,144,144,144,165,165,160,160,160,160,160,184,184,184,184,184,184,184,
      201,201,201,201,213,213,213,224,224,224,235,235,235,245,245,253,253,253,253,253,253,253,253,253,253,253,253,253,253,253,253,253,
      253,253,253,253,253,253,245,245,245,235,235,224,224,224,213,213,213,201,201,201,201,184,184,184,184,184,160,178,160,160,178,165,
      165,165,144,144,144,135,135,135,114,114,114,114,93,93,93,83,83,83,70,71,83,83,83,94,94,102,106,126,126,138,147,145,
      151,159,164,168,168,173,175,175,186,185,189,194,197,202,202,205,205,208,214,205,208,204,202,205,204,202,204,204,202,204,202,202,
      197,197,197,194,194,194,194,189,189,189,194,194,189,189,185,190,189,190,194,189,189,189,189,189,189,189,189,189,189,190,179,177,
      175,173,173,173,168,173,173,173,164,158,158,150,156,151,142,147,140,129,140,128,138,134,120,125,125,125,121,130,125,110,107,92,
      77,79,65,59,66,52,58,45,29,35,29,26,20,30,20,17,17,17,14,18,13,14,17,18,17,17,19,22,20,26,24,26,
      29,31,44,48,53,57,71,69,76,94,86,96,102,87,79,92,102,79,79,87,95,92,106,95,126,120,113,107,95,106,102,95,
      87,65,79,59,48,48,41,45,46,45,31,39,35,29,29,29,35,29,29,29,39,38,44,39,31,34,40,34,52,52,53,57,
      57,69,78,78,87,87,77,95,92,81,97,92,92,92,92,100,100,95,95,95,92,87,95,95,95,95,95,95,106,106,111,120,
      122,104,113,120,122,111,109,111,108,119,126,139,132,134,128,143,133,145,150,145,143,145,151,143,140,132,129,130,122,134,134,125,
      134,134,134,140,140,140,145,156,158,164,168,167,173,177,176,179,179,179,185,191,194,194,195,197,197,189,189,185,185,185,179,179,
      175,170,170,170,170,170,162,161,167,167,162,167,167,167,161,161,157,156,150,146,150,142,142,145,143,128,122,108,111,103,111,106,
      105,80,80,102,86,89,89,91,97,87,74,63,72,84,76,91,91,97,103,103,116,119,120,117,128,140,147,155,159,156,164,168,
      167,173,179,175,179,185,185,189,194,194,194,197,189,185,185,179,173,170,170,167,158,145,133,133,128,122,103,81,91,84,62,43,
      50,50,44,44,37,37,27,28,35,35,28,28,28,27,35,35,35,28,35,35,39,49,58,52,66,76,86,97,105,126,126,130,
      147,140,151,164,164,173,173,179,185,185,190,189,194,189,194,189,189,185,185,185,179,177,177,168,156,151,147,134,134,130,115,105,
      102,94,83,83,70,94,83,83,94,94,94,112,112,115,115,137,137,137,152,152,152,135,152,135,144,144,144,144,165,160,124,165,
      160,178,160,184,184,184,184,184,184,201,201,201,201,213,213,224,224,224,235,235,245,245,253,253,253,253,253,253,245,245,245,245,
      245,235,235,235,235,235,235,235,235,235,235,235,235,245,245,245,245,253,253,253,253,253,253,245,245,235,235,224,224,224,213,213,
      213,201,201,201,201,184,184,184,178,178,160,178,165,165,165,165,144,144,144,144,144,135,135,135,93,112,93,93,93,83,83,96,
      83,96,83,105,106,106,115,126,130,140,151,151,153,164,161,164,164,167,179,179,185,189,194,197,202,202,204,205,205,205,202,204,
      197,194,197,197,197,202,197,197,197,197,197,197,194,194,189,189,185,185,179,186,186,185,186,179,179,179,185,185,185,185,185,185,
      185,185,185,185,185,185,185,185,185,190,179,179,179,177,175,173,173,167,173,168,168,167,161,150,153,145,153,150,151,145,151,145,
      142,140,138,138,132,125,125,130,110,121,101,87,87,79,63,69,78,52,44,44,35,26,26,35,35,30,20,14,17,17,17,14,
      17,17,15,15,19,16,20,24,24,26,29,31,40,41,38,53,57,66,69,66,76,86,87,95,87,68,95,113,95,87,106,95,
      92,102,107,107,113,119,111,101,101,106,87,95,68,86,84,57,53,46,46,38,44,39,44,40,44,34,29,35,35,29,40,31,
      46,48,46,40,38,52,38,53,53,53,65,69,76,79,86,87,95,102,95,101,101,113,104,101,111,95,100,111,100,100,101,126,
      101,101,104,101,111,113,104,95,119,122,130,130,120,125,134,125,121,122,125,140,128,128,147,147,143,147,150,151,145,145,145,150,
      156,145,142,143,127,125,128,120,125,140,125,122,134,140,133,143,140,145,156,156,158,173,170,170,175,175,179,176,181,189,191,197,
      191,191,194,194,191,189,185,179,179,175,175,173,161,164,173,170,162,161,157,158,158,157,158,161,164,161,157,156,150,156,150,145,
      145,145,143,128,128,122,130,122,125,111,109,116,97,94,97,89,91,97,91,91,91,84,74,84,84,86,81,92,100,103,103,104,
      116,122,125,133,143,151,156,159,159,164,168,173,177,179,179,185,190,185,189,194,197,194,197,194,189,189,186,175,175,175,167,167,
      156,145,143,133,125,111,97,91,89,72,62,54,50,46,45,44,37,37,49,37,28,35,37,35,29,39,35,37,37,31,37,44,
      49,44,44,50,66,57,84,94,94,103,126,126,139,134,147,155,159,164,167,173,177,186,185,185,185,185,185,189,190,185,185,185,
      186,179,179,177,173,168,168,156,149,139,130,111,106,115,94,94,94,83,94,94,83,94,94,96,112,115,112,137,137,137,137,152,
      135,152,144,144,144,165,165,165,160,165,160,178,160,184,184,184,184,201,201,201,201,213,213,213,224,224,224,235,245,245,253,253,
      253,253,253,245,245,235,235,235,224,224,224,224,213,224,213,224,213,213,213,213,213,213,213,224,213,224,213,224,224,224,224,235,
      235,245,245,253,253,253,253,245,245,235,235,224,224,213,213,213,201,201,201,184,184,184,184,178,178,178,165,165,165,165,144,144,
      144,135,135,114,114,112,112,112,112,112,83,96,93,96,115,106,115,115,130,130,132,147,151,151,153,159,159,161,164,175,179,185,
      186,194,194,197,197,202,205,205,197,197,197,191,189,189,194,189,194,194,191,194,194,194,189,189,185,185,179,177,177,177,177,175,
      175,175,175,170,173,173,175,175,177,173,175,175,179,177,175,175,179,185,179,185,185,185,179,179,175,175,170,173,173,173,173,177,
      173,162,161,164,164,164,158,153,153,164,156,151,147,151,140,127,132,134,138,128,121,126,105,87,86,87,71,78,53,34,41,49,
      44,29,35,35,26,26,16,17,17,14,17,17,17,17,14,14,16,16,20,16,26,29,29,34,40,41,53,53,53,69,60,69,
      96,94,87,87,87,95,107,113,107,102,106,95,95,113,120,107,105,111,95,101,101,87,87,79,61,71,57,53,45,45,34,31,
      29,34,36,44,34,40,35,29,29,40,35,45,58,52,53,60,53,60,53,53,66,78,57,79,77,92,92,92,90,101,95,101,
      110,113,104,110,104,104,121,104,119,120,125,125,121,104,121,127,113,113,101,113,130,140,134,138,147,138,129,138,138,140,143,140,
      140,143,151,151,151,156,159,158,156,150,158,150,150,143,133,133,117,110,125,129,140,125,125,127,133,143,143,143,156,156,156,164,
      173,170,173,170,175,179,185,185,189,189,191,194,194,189,189,187,185,185,175,175,175,167,161,161,157,161,158,161,150,150,161,156,
      158,161,150,158,158,142,133,150,150,145,145,145,143,133,129,125,122,125,130,120,120,116,109,103,105,92,105,97,92,97,91,91,
      86,84,72,84,84,91,90,92,101,103,101,119,122,128,133,143,151,156,158,164,167,170,177,179,179,179,185,189,189,189,194,197,
      197,197,197,194,189,185,179,173,175,167,167,167,158,145,133,128,122,122,109,89,72,84,62,54,58,45,40,39,39,44,37,37,
      37,39,39,37,39,40,44,49,44,49,49,44,39,49,44,52,66,74,84,94,94,97,109,126,130,134,134,147,151,156,156,168,
      173,175,179,186,186,185,185,185,185,189,185,185,185,186,179,186,177,174,168,164,156,147,140,132,119,115,115,102,102,102,94,94,
      96,83,96,112,115,112,137,137,137,152,135,152,152,144,152,165,144,165,165,165,160,178,178,184,184,184,184,201,201,201,201,213,
      213,213,224,224,235,235,245,253,253,253,253,245,235,235,224,224,224,213,213,213,213,213,201,213,201,213,201,201,213,201,213,201,
      201,213,201,201,213,201,213,201,213,213,213,213,213,224,224,224,235,235,245,253,253,253,253,245,235,235,224,224,213,213,201,201,
      201,184,184,184,178,178,178,160,165,165,165,144,144,135,135,135,135,135,112,112,112,115,112,96,112,115,115,115,115,139,139,130,
      147,147,151,151,153,159,164,164,177,179,179,185,189,194,197,204,197,197,194,197,194,189,194,185,185,185,185,185,187,189,189,185,
      187,185,185,185,185,179,177,175,177,175,173,173,167,168,168,167,173,173,167,167,167,167,173,173,173,173,173,175,177,179,179,186,
      179,175,177,177,175,173,173,173,173,177,179,175,175,173,170,173,167,167,164,164,164,161,159,159,151,147,138,127,127,127,125,120,
      126,113,92,87,96,79,61,61,43,46,46,38,40,39,29,26,30,30,24,20,17,17,14,17,30,14,14,19,20,20,30,26,
      35,31,35,40,44,46,46,53,53,76,64,94,79,96,92,87,87,107,121,120,111,106,106,107,120,121,113,101,107,126,95,107,
      95,87,78,61,61,53,53,46,34,45,45,23,34,40,44,44,34,31,31,41,40,40,34,53,59,53,78,57,59,79,69,78,
      63,87,87,68,92,107,103,104,111,113,120,121,110,127,130,125,125,123,117,125,125,125,129,125,125,138,141,127,110,121,125,138,
      147,151,147,147,147,140,143,133,143,142,141,147,145,151,155,156,158,164,159,156,153,153,150,142,143,141,140,140,117,125,128,128,
      128,129,143,133,145,145,145,156,158,158,158,173,173,167,173,179,179,176,185,185,189,189,185,189,185,185,176,179,175,175,162,170,
      162,161,158,150,156,156,157,156,150,145,156,145,156,157,150,150,146,145,150,150,150,145,143,133,133,129,129,128,128,128,122,119,
      122,116,116,109,103,100,109,105,97,103,92,91,91,72,75,94,91,88,103,100,104,104,120,117,128,140,145,150,150,161,167,168,
      170,175,179,186,179,185,189,194,194,194,202,205,202,197,197,191,185,179,175,170,170,170,173,161,150,145,142,140,134,119,100,89,
      84,84,74,66,50,50,49,44,44,44,37,49,58,49,49,44,44,50,50,58,58,58,58,44,30,35,49,49,50,60,62,84,
      94,89,89,109,109,109,130,134,130,147,147,156,168,173,173,179,186,179,186,179,185,185,185,179,179,185,186,179,177,177,177,168,
      164,155,147,147,130,130,126,115,115,115,112,102,112,96,112,112,137,112,137,137,135,135,152,152,144,165,165,165,165,165,160,160,
      178,178,184,184,184,201,201,201,201,213,213,213,224,235,235,245,253,253,253,245,245,235,224,224,224,213,213,213,201,201,201,201,
      201,201,201,201,201,184,201,201,201,201,201,201,201,201,201,201,201,201,201,201,201,201,201,201,201,201,201,213,213,224,224,224,
      235,245,253,253,253,253,245,235,224,224,213,213,201,201,201,196,184,184,178,178,178,165,165,165,165,144,144,144,135,135,135,137,
      112,112,112,115,115,115,137,126,139,139,138,147,155,151,159,156,158,164,167,173,179,185,185,190,189,194,197,197,194,189,189,189,
      179,186,185,179,179,185,185,185,179,185,179,179,179,177,175,173,170,173,168,173,168,168,168,158,158,159,159,159,164,164,158,153,
      158,164,164,153,150,164,168,173,173,167,173,173,173,167,173,173,170,170,167,167,175,170,173,173,173,170,170,167,164,164,167,168,
      159,164,159,159,151,141,127,125,127,121,110,119,111,126,100,77,87,86,78,57,43,52,45,34,31,29,26,35,24,24,30,20,
      20,20,19,22,19,14,19,20,24,24,28,35,35,40,31,40,45,58,52,66,69,53,69,78,79,79,87,95,95,113,113,113,
      104,126,113,121,130,113,113,106,107,105,106,95,87,79,61,69,57,53,48,38,45,44,44,29,34,44,29,40,45,44,34,41,
      44,34,41,53,53,60,69,60,63,65,86,86,87,87,92,92,95,111,116,126,113,120,125,125,140,129,129,129,133,129,128,129,
      138,140,129,141,143,143,140,138,129,129,140,145,153,151,151,151,143,151,153,141,145,153,159,153,157,164,164,161,164,164,164,158,
      156,153,142,141,151,140,140,128,125,129,138,129,133,143,143,141,145,143,151,156,153,164,173,173,167,173,175,179,175,185,185,187,
      189,179,179,179,179,179,175,170,162,170,170,161,158,150,142,142,133,150,156,150,145,145,150,150,150,133,145,150,146,142,150,158,
      143,143,129,129,133,125,110,117,125,122,130,122,116,111,116,108,103,105,100,105,105,103,97,91,91,97,97,97,100,103,108,108,
      117,128,134,133,140,143,151,150,161,164,168,173,177,179,186,185,185,189,194,197,194,202,205,202,197,194,194,189,185,179,175,170,
      173,173,167,158,150,145,140,128,122,111,91,97,80,84,74,66,50,52,50,44,58,50,44,50,54,50,52,58,58,54,66,54,
      66,66,66,54,30,35,29,40,45,50,54,62,62,84,72,84,89,97,109,116,126,134,128,140,151,164,168,177,175,177,179,179,
      179,185,179,186,185,186,186,186,186,177,173,173,168,168,159,147,147,147,130,134,126,126,115,115,112,115,137,115,112,112,135,137,
      135,135,135,144,165,165,165,165,165,178,178,178,184,184,184,201,201,201,201,213,213,224,224,235,245,253,253,253,245,235,235,224,
      224,213,213,201,201,201,201,201,201,201,184,201,184,184,184,184,184,184,160,160,184,184,160,184,184,184,160,184,184,184,184,184,
      184,184,184,184,184,201,201,201,201,201,213,213,213,224,224,235,245,253,253,253,245,235,224,224,213,213,201,201,201,196,184,178,
      178,178,178,165,165,165,144,152,144,152,135,135,135,137,137,137,137,137,139,132,149,139,155,159,159,168,159,164,173,173,175,179,
      179,185,179,185,189,194,194,189,189,185,179,175,175,177,173,175,179,176,179,175,175,175,175,173,170,170,167,167,161,164,158,156,
      155,143,140,151,143,140,140,141,143,151,151,143,151,151,147,141,151,159,153,159,161,164,164,161,161,161,167,164,164,161,164,173,
      168,167,173,168,173,173,168,164,167,167,164,161,164,164,150,151,143,129,132,127,127,111,119,120,113,100,92,87,87,78,59,53,
      53,50,44,44,34,29,29,26,16,24,26,24,20,24,30,20,20,20,24,26,26,26,28,35,49,40,41,45,38,46,60,76,
      69,59,69,79,79,79,86,87,107,113,121,121,130,126,132,125,113,107,107,95,104,111,107,95,87,61,63,78,69,46,45,45,
      40,36,34,31,38,34,40,41,36,38,45,46,46,34,45,53,60,59,53,69,71,59,91,87,87,95,101,100,111,113,119,125,
      125,134,121,127,147,129,140,133,129,133,143,143,133,141,145,150,150,133,133,141,133,133,142,150,151,151,153,153,158,153,153,156,
      158,164,164,161,161,167,167,164,164,167,164,150,150,153,145,133,129,129,128,129,129,143,133,142,151,145,143,133,141,145,153,156,
      158,168,167,167,173,175,175,179,179,185,181,185,179,175,179,179,175,170,167,173,167,167,157,150,142,133,129,129,143,145,133,133,
      145,143,150,142,133,143,142,142,142,142,145,145,133,140,134,129,125,110,108,110,108,108,122,122,125,122,116,103,109,97,100,103,
      101,100,97,100,103,100,103,103,119,122,108,125,133,129,140,140,143,153,158,158,167,173,175,175,179,186,185,185,189,197,197,197,
      197,205,205,202,197,194,191,189,185,175,177,175,173,167,158,158,145,150,133,128,122,103,105,102,89,89,74,57,54,54,54,50,
      54,50,66,74,62,54,74,54,66,76,76,76,76,74,66,74,24,26,29,44,39,49,58,58,54,62,62,84,89,102,97,103,
      116,116,122,128,133,150,158,164,167,170,173,175,175,175,175,175,179,175,179,179,179,186,175,177,173,168,164,159,155,147,147,149,
      139,139,137,126,115,137,115,137,112,137,135,135,135,152,144,152,165,165,165,178,160,178,184,184,184,184,201,201,201,213,213,224,
      224,235,245,253,253,253,235,235,224,224,213,213,201,201,201,201,201,184,184,184,184,184,184,184,184,184,160,184,160,160,240,224,
      160,201,240,213,160,201,240,201,160,160,160,160,160,160,160,184,160,184,160,184,184,184,201,201,201,201,213,213,213,224,235,245,
      253,253,253,235,235,224,213,213,201,201,201,184,178,178,178,178,165,165,165,148,152,152,152,135,137,137,137,137,139,139,149,141,
      149,159,159,168,168,168,168,168,173,170,175,185,179,185,185,185,189,185,179,185,179,175,170,167,167,167,167,173,173,170,167,162,
      162,167,173,167,167,161,158,158,150,153,151,133,139,130,122,122,120,113,130,138,132,125,140,147,138,134,138,139,151,151,151,151,
      159,153,150,150,150,150,157,153,153,153,164,164,164,159,161,168,168,168,168,159,164,158,156,159,153,153,145,141,141,141,129,121,
      110,111,113,106,95,95,77,87,94,78,57,59,66,45,45,45,46,39,26,23,30,26,26,24,20,20,22,20,30,30,26,24,
      26,26,29,40,40,41,46,46,45,53,64,59,69,69,83,79,86,86,102,107,113,113,126,113,126,130,121,126,111,111,126,126,
      113,111,100,92,65,78,86,65,57,46,52,45,45,45,45,45,45,45,46,46,46,46,38,38,52,46,53,69,53,59,78,63,
      69,79,86,87,86,95,101,119,122,120,125,140,138,128,134,138,140,140,143,145,151,151,145,145,133,150,150,150,145,151,143,133,
      141,142,141,150,150,153,156,158,150,153,156,150,168,168,164,164,173,167,161,164,168,161,157,157,150,141,143,128,134,140,140,142,
      143,143,133,141,140,141,145,143,142,150,150,153,161,161,161,167,173,175,176,175,179,179,175,175,170,170,170,167,161,161,164,159,
      150,150,143,133,128,110,123,129,133,129,117,133,142,143,133,133,133,134,143,133,133,133,143,128,134,134,138,140,128,122,110,119,
      122,117,117,122,122,108,108,103,109,103,109,103,97,100,103,103,90,101,103,122,125,117,117,140,140,133,140,151,153,159,164,164,
      173,173,177,179,186,185,190,189,194,197,197,204,205,202,202,194,194,189,189,185,185,179,175,173,167,158,156,158,150,150,140,122,
      109,103,105,97,89,94,76,83,74,74,54,54,54,54,62,84,74,84,84,74,83,94,84,94,94,63,76,74,19,30,35,37,
      39,49,49,44,50,52,52,74,74,84,84,89,102,109,103,122,134,145,150,158,164,158,157,161,167,161,170,167,173,177,175,179,
      175,177,179,177,177,173,168,168,168,155,155,155,149,139,139,139,139,137,115,137,135,135,135,135,135,144,144,144,165,165,178,178,
      178,178,184,184,201,201,201,213,213,224,224,235,245,253,253,245,235,224,224,213,213,201,201,201,201,184,184,184,184,184,160,160,
      160,160,160,160,160,160,160,160,160,160,245,235,99,184,253,224,42,213,245,201,124,160,160,160,160,160,160,160,160,160,160,160,
      160,184,184,184,184,201,201,201,213,213,213,224,235,245,253,253,245,235,235,224,213,213,201,201,184,184,178,178,178,165,165,165,
      165,152,152,152,152,152,152,149,149,149,149,163,159,168,168,168,174,173,173,173,175,175,179,185,185,190,189,185,179,177,175,175,
      173,164,164,164,164,161,167,168,161,161,158,158,157,164,158,161,158,150,151,151,140,125,120,116,111,116,101,101,101,104,113,111,
      115,126,120,126,120,120,134,139,140,138,140,140,138,138,132,132,127,141,141,141,153,159,159,141,151,153,159,159,153,155,155,155,
      159,153,143,141,155,143,129,141,147,130,120,120,126,120,111,95,102,95,95,87,86,78,66,57,53,52,53,53,46,34,35,39,
      29,26,28,28,16,26,30,35,26,35,39,28,35,35,35,34,41,52,46,60,52,60,66,57,83,79,79,78,79,79,107,107,
      126,126,104,130,132,130,113,107,111,130,120,113,106,106,92,87,68,102,87,71,57,60,53,53,58,58,46,46,52,58,52,66,
      53,53,53,46,46,60,69,53,53,69,79,59,79,86,86,87,86,106,104,120,113,130,141,140,132,138,138,127,141,151,145,158,
      159,153,145,143,146,150,141,142,145,145,153,150,151,143,151,158,158,156,158,146,150,150,157,164,173,161,167,173,173,167,167,164,
      164,158,156,150,150,143,129,125,147,140,129,140,143,140,141,133,133,142,145,142,150,156,153,156,164,164,161,170,173,177,170,170,
      177,170,173,170,167,161,161,161,150,158,156,143,140,140,140,117,108,110,128,123,128,128,128,133,142,133,133,133,125,125,133,133,
      133,143,133,128,125,125,140,140,121,122,125,117,128,117,116,119,108,108,103,103,116,108,103,100,100,103,106,103,90,108,108,120,
      122,125,128,133,134,143,151,156,156,164,167,175,170,170,175,179,185,189,194,197,204,204,205,204,202,197,194,189,189,189,190,179,
      179,175,167,164,161,158,164,158,156,133,128,116,108,108,97,97,89,89,84,74,72,62,62,74,62,63,63,89,80,89,89,86,
      102,102,102,102,84,76,84,76,17,30,30,28,37,37,31,44,44,50,50,52,54,66,63,78,94,84,97,116,116,134,140,143,
      151,143,143,150,158,161,158,161,168,168,173,175,175,175,177,175,177,177,173,173,173,174,159,159,155,155,149,139,139,137,137,152,
      135,135,152,135,152,165,165,165,165,165,178,178,184,184,201,201,201,213,213,213,224,235,245,253,253,245,235,224,224,213,213,201,
      201,184,184,184,184,184,184,160,160,160,160,160,160,160,124,160,124,160,124,160,160,124,245,231,42,160,245,222,42,213,245,211,
      124,124,124,124,124,124,124,124,124,124,160,124,160,160,160,160,160,184,184,184,201,201,201,213,213,224,224,245,253,253,253,235,
      224,224,213,201,201,196,196,178,178,178,165,165,165,165,152,152,152,163,163,163,149,163,155,163,168,159,168,168,168,177,177,179,
      186,179,185,179,179,190,185,179,177,173,167,173,164,155,153,153,153,156,161,158,158,150,146,150,142,150,142,133,133,140,128,121,
      110,116,97,105,102,87,91,87,87,92,102,91,105,106,100,106,106,113,119,119,126,113,120,130,126,139,126,121,130,138,127,127,
      141,138,132,138,140,151,149,147,147,147,138,147,147,141,147,140,129,125,132,132,121,120,107,113,113,107,101,107,95,87,87,87,
      79,78,57,63,57,69,60,46,46,34,45,40,29,35,39,29,28,35,35,35,29,40,40,31,40,40,40,41,60,46,46,53,
      60,94,69,94,94,79,87,96,68,87,95,101,111,126,126,126,130,113,126,113,119,126,107,101,105,105,92,87,87,91,78,78,
      76,53,53,57,53,53,53,46,60,60,66,66,53,43,53,66,57,57,76,69,76,78,65,79,87,87,87,87,106,113,111,116,
      125,147,138,138,147,147,129,141,151,150,156,159,150,150,150,153,142,142,133,141,151,150,142,150,153,151,150,141,153,155,145,150,
      158,158,164,164,161,167,164,167,167,164,167,164,156,156,153,142,145,143,129,140,140,127,129,133,123,129,141,129,127,140,143,142,
      156,153,150,161,157,158,161,167,167,167,167,167,161,161,164,164,161,164,158,150,142,143,140,134,128,140,122,108,108,117,117,128,
      122,134,140,143,129,128,133,128,117,133,133,133,133,133,140,129,133,133,134,125,122,129,129,129,117,125,108,108,98,116,103,108,
      116,109,109,109,103,103,103,107,110,119,110,122,128,128,128,140,140,151,156,158,164,173,173,175,175,179,186,185,189,194,197,197,
      197,204,197,197,194,194,189,189,185,179,175,175,170,161,158,164,158,156,150,150,143,128,122,108,108,108,88,89,89,84,89,84,
      84,76,72,84,72,65,72,97,102,105,102,92,97,97,102,91,102,89,84,72,30,30,30,35,37,28,35,37,37,44,44,45,
      52,54,54,66,74,84,89,97,109,130,140,134,128,140,133,143,150,156,158,158,156,156,164,173,173,173,177,177,177,175,177,177,
      173,168,168,168,159,163,155,149,149,149,152,152,152,152,152,152,165,165,165,165,160,178,178,184,184,201,201,201,213,213,224,235,
      245,253,253,245,235,224,213,213,201,201,201,184,184,184,184,160,160,160,160,160,160,124,160,124,124,124,124,124,124,124,124,124,
      160,42,240,231,42,178,240,213,10,211,245,196,42,124,124,124,124,99,124,124,124,124,124,124,124,124,124,160,160,160,160,184,
      184,184,201,201,201,213,213,213,224,235,253,253,245,235,224,213,213,201,201,196,184,178,178,178,165,165,171,152,163,171,163,163,
      163,159,174,168,168,174,168,174,175,177,179,179,186,179,179,186,186,179,173,173,173,161,164,158,153,151,155,147,147,151,151,150,
      150,158,150,145,142,133,125,122,122,120,104,100,100,92,91,87,86,84,79,63,63,79,94,94,94,87,102,87,102,102,92,105,
      105,106,106,102,126,126,113,121,126,121,121,121,130,121,126,126,132,125,130,139,138,132,139,132,132,134,120,111,113,113,121,113,
      113,106,107,111,101,106,90,95,90,87,87,86,79,79,86,83,78,69,53,52,52,46,46,41,39,45,34,35,35,39,39,40,
      40,40,40,40,34,46,46,46,52,52,66,66,71,79,86,87,92,87,102,95,95,102,106,126,130,122,111,115,126,115,126,115,
      111,106,106,105,102,95,92,87,87,86,78,86,76,57,57,60,66,66,66,53,53,69,79,71,71,57,59,69,69,78,78,94,
      65,87,92,87,95,95,95,107,110,104,119,119,138,140,140,133,141,147,151,155,156,153,150,151,151,156,150,150,145,142,150,150,
      150,133,151,145,141,133,133,143,143,143,145,153,156,161,159,164,161,164,158,164,161,164,164,150,151,145,143,133,141,143,133,138,
      141,140,129,127,125,129,117,127,143,142,142,142,145,150,157,157,156,157,164,161,156,164,164,156,156,150,156,158,158,150,145,133,
      133,134,128,125,108,122,108,104,104,104,117,116,119,122,129,123,129,140,128,110,117,123,123,133,133,133,133,133,133,122,128,128,
      128,133,129,133,128,117,98,108,108,108,122,116,116,109,116,109,103,103,111,108,110,120,125,117,128,140,140,140,145,164,159,164,
      173,177,177,179,179,185,185,189,194,197,194,191,197,194,194,189,189,190,179,186,179,173,173,167,161,157,158,156,150,145,145,145,
      133,108,108,108,108,88,97,89,84,80,89,102,89,89,89,89,91,81,105,115,97,100,103,100,100,105,97,100,97,91,91,89,
      17,30,30,27,30,27,28,35,35,30,37,44,50,50,49,50,54,57,72,84,89,109,108,116,122,128,128,128,128,133,151,151,
      159,156,151,159,168,170,173,177,173,173,177,177,177,177,174,174,168,168,174,163,163,163,163,152,152,152,165,152,165,165,165,178,
      178,184,184,184,201,201,213,213,224,235,235,253,253,245,235,224,213,213,201,201,201,184,184,184,184,160,160,160,160,160,124,124,
      124,124,124,124,124,124,124,124,124,124,124,124,124,124,240,231,42,184,240,211,1,196,240,196,42,99,99,99,99,99,99,99,
      99,99,99,124,124,124,124,124,124,160,160,160,160,184,184,184,184,201,201,213,213,213,224,245,253,253,245,224,224,213,201,201,
      196,196,178,178,178,180,165,171,171,171,171,163,169,174,169,174,174,169,173,177,177,179,186,186,179,179,179,179,177,173,167,168,
      157,153,153,143,145,151,147,138,147,151,143,141,141,142,133,129,125,125,119,119,106,95,87,87,72,65,79,59,59,63,66,53,
      57,69,60,71,71,78,78,96,96,87,94,96,94,87,79,115,96,102,115,107,102,106,107,126,107,107,126,126,107,126,115,126,
      126,119,126,126,113,115,106,101,101,106,101,100,107,101,106,92,92,92,87,95,87,86,92,68,86,79,65,94,71,60,53,53,
      53,53,52,50,45,46,34,31,44,49,40,41,44,58,60,46,52,66,53,60,57,59,76,94,96,102,102,87,102,102,102,92,
      107,115,113,130,126,111,109,126,116,115,111,115,105,102,107,106,97,91,87,77,87,79,79,94,57,76,59,66,71,69,76,78,
      78,79,79,78,69,78,78,61,78,86,86,102,105,102,102,106,106,106,111,113,113,126,130,125,129,128,133,141,145,150,153,159,
      153,153,151,153,159,151,133,150,145,151,151,141,141,127,151,127,123,129,127,129,140,143,141,142,153,159,156,158,159,150,158,164,
      156,153,159,147,151,143,133,129,140,128,140,129,129,125,110,132,134,125,128,129,133,133,133,145,145,142,145,145,150,158,150,150,
      156,153,145,143,150,151,159,156,151,128,128,128,117,117,122,103,103,90,108,103,104,108,119,119,110,122,125,123,129,129,125,110,
      125,128,123,129,123,127,129,129,133,133,128,140,140,134,128,117,128,125,130,122,125,122,119,116,109,111,103,109,111,111,116,113,
      125,134,128,125,140,143,151,150,159,168,168,173,173,177,179,186,185,189,189,194,194,194,194,197,194,189,185,186,186,175,175,175,
      173,167,167,157,158,158,145,133,143,145,143,128,117,122,108,116,108,90,88,89,84,89,89,89,102,89,97,97,100,103,116,103,
      104,116,116,116,111,109,97,109,105,92,92,86,19,30,22,30,24,30,30,27,27,28,35,27,37,44,37,44,50,50,54,62,
      62,72,97,111,104,108,122,122,128,129,128,143,143,147,147,133,145,159,156,156,164,161,173,173,177,177,186,177,182,174,174,174,
      163,163,163,163,152,171,165,165,178,178,178,178,184,184,196,201,201,213,224,224,235,253,253,245,235,224,213,213,213,201,201,184,
      184,184,160,160,160,160,160,124,124,124,124,124,124,124,124,99,124,99,99,99,99,99,99,99,99,42,231,215,42,160,231,211,
      2,196,240,178,42,99,67,99,42,99,99,42,99,99,99,99,99,124,99,124,124,124,124,160,160,160,160,160,184,184,184,201,
      201,213,213,213,235,245,253,253,235,224,213,213,201,196,196,192,178,178,180,180,180,171,171,174,182,174,174,169,174,177,177,177,
      186,186,177,175,177,179,179,177,167,164,164,155,141,141,134,134,133,134,140,151,151,143,133,140,121,110,101,113,111,111,116,92,
      94,91,51,65,63,53,53,63,57,53,53,60,53,46,60,66,59,64,79,94,96,83,87,79,96,79,96,83,96,96,96,112,
      96,96,102,102,115,96,115,102,115,92,102,106,102,105,94,102,92,102,102,92,87,94,87,77,87,87,87,87,92,92,87,96,
      79,68,68,61,79,65,59,79,59,57,60,64,66,52,53,52,52,46,45,52,45,45,52,45,60,60,53,60,54,66,69,59,
      76,78,86,94,87,87,102,95,106,102,92,106,107,111,111,106,109,126,126,126,111,106,115,102,102,102,105,105,87,87,87,102,
      79,79,79,78,78,78,83,84,79,78,96,86,79,65,79,78,78,87,79,79,87,86,102,115,105,102,95,107,119,119,130,120,
      121,132,129,130,127,140,141,145,141,142,141,151,153,156,156,159,153,127,129,140,141,143,132,140,147,121,121,127,121,121,125,138,
      138,133,127,151,151,143,147,143,151,143,151,140,147,147,140,145,151,143,140,138,125,110,125,138,125,110,121,127,123,127,129,138,
      129,133,133,142,133,127,129,133,145,145,142,143,145,142,133,143,151,145,151,143,140,119,117,108,108,110,90,92,100,100,104,101,
      130,122,104,104,120,122,108,125,129,110,117,110,110,117,117,110,110,125,117,128,133,140,140,140,123,128,128,130,128,134,134,134,
      128,117,110,120,113,111,104,111,113,104,119,125,125,128,134,133,149,159,156,156,168,173,173,177,173,177,186,185,185,185,189,194,
      189,189,189,194,189,186,179,179,173,173,173,167,161,150,150,150,150,145,128,128,134,134,122,108,122,122,108,103,103,103,88,89,
      89,94,105,91,109,105,100,116,103,108,119,108,122,122,119,126,126,109,109,109,105,95,91,91,19,30,22,22,24,20,24,30,
      24,24,30,35,35,37,37,36,44,44,36,50,58,74,86,100,109,100,103,111,119,125,125,140,140,134,134,134,134,140,147,147,
      151,156,173,173,173,177,177,177,182,182,174,174,174,163,171,171,171,171,180,165,178,178,178,184,196,201,201,213,213,224,235,245,
      253,253,235,224,213,213,201,201,184,184,184,184,160,160,160,160,124,124,124,124,124,124,124,99,99,99,99,99,99,99,99,99,
      99,99,99,99,99,99,124,124,99,99,148,99,99,99,99,99,99,67,67,67,42,67,42,42,67,42,99,42,99,99,99,99,
      99,144,124,144,124,165,124,160,160,178,184,184,184,201,201,213,213,224,235,253,253,245,224,224,213,201,196,196,196,192,192,180,
      180,171,182,182,182,182,174,177,182,177,179,183,186,179,177,179,177,177,173,158,159,159,151,141,141,134,130,134,134,129,129,141,
      140,138,140,119,111,101,100,92,87,91,87,72,87,76,59,57,57,54,60,48,46,52,53,46,46,46,60,83,60,64,79,83,
      96,96,71,96,83,93,93,96,94,112,93,96,96,94,79,96,96,96,83,96,96,96,96,96,94,86,86,86,86,86,86,78,
      68,79,79,68,86,78,78,86,78,78,63,78,79,79,79,79,65,78,59,78,78,78,69,69,53,53,48,53,45,52,48,52,
      46,60,60,53,59,59,60,66,69,83,76,78,94,96,94,96,94,102,106,95,107,111,107,107,113,111,120,106,115,115,109,106,
      105,115,105,105,105,115,105,102,102,92,92,102,79,96,79,96,96,94,96,102,94,94,102,79,79,68,79,87,102,102,87,95,
      95,102,105,115,105,106,101,111,120,125,125,125,132,132,127,132,141,141,145,151,127,141,143,151,159,159,159,153,138,128,138,138,
      138,134,125,139,134,126,126,121,111,111,104,113,110,125,138,140,140,140,129,140,140,143,129,134,140,140,147,138,128,138,134,130,
      125,138,127,121,121,121,125,125,117,117,129,128,129,133,133,123,117,125,110,138,140,129,143,143,128,129,128,125,129,143,140,128,
      133,116,108,108,104,90,95,92,92,91,103,110,110,120,104,104,110,104,117,122,104,108,122,117,125,117,117,128,117,117,128,125,
      128,140,128,134,128,125,128,134,134,128,122,122,122,108,122,122,126,122,119,104,120,120,125,134,125,138,140,147,159,156,156,168,
      173,173,173,177,179,186,189,185,185,185,189,189,185,185,190,185,177,175,177,177,167,164,161,150,150,142,143,143,128,117,122,128,
      108,122,122,122,122,108,98,88,103,97,97,97,97,103,109,109,116,116,108,116,116,116,122,134,134,122,130,122,116,109,109,111,
      111,105,97,92,17,20,20,22,20,20,24,30,24,22,30,35,30,30,37,37,39,37,36,44,50,52,62,86,109,102,91,97,
      97,103,119,116,130,134,130,122,122,134,147,140,151,151,159,168,174,177,177,177,182,177,177,174,174,174,171,171,171,180,180,178,
      178,192,184,196,201,201,213,213,224,235,245,253,245,235,224,213,213,201,201,184,184,184,160,160,160,160,124,124,124,124,99,124,
      99,99,99,99,99,99,42,99,99,99,99,99,99,42,99,99,99,99,99,99,99,99,99,99,99,99,67,99,67,67,67,67,
      67,67,67,67,42,67,42,67,42,99,67,99,99,99,99,99,144,124,144,165,160,160,178,184,184,184,196,201,201,213,213,224,
      245,253,253,235,224,213,211,201,203,192,192,192,188,188,188,188,183,183,182,183,186,186,183,186,183,177,177,173,167,168,159,153,
      151,151,147,139,138,121,125,130,125,127,129,138,127,121,104,111,106,97,79,87,87,86,78,78,63,53,52,60,53,52,53,41,
      41,49,41,46,60,60,60,60,64,69,71,93,93,93,83,83,93,93,93,93,93,93,93,93,83,93,96,93,96,83,96,83,
      96,94,79,94,83,71,96,84,84,83,84,71,59,71,63,63,76,94,66,69,69,53,78,86,79,78,79,78,78,59,69,78,
      69,69,66,53,53,60,66,60,52,66,53,60,60,60,53,66,69,69,71,79,79,78,86,86,94,87,102,115,105,106,95,106,
      126,113,113,115,115,115,107,111,126,100,105,106,106,105,105,106,106,115,106,105,102,106,106,87,87,96,87,96,96,96,102,102,
      102,102,102,95,96,102,92,95,107,102,95,102,95,95,109,107,115,113,126,113,130,132,138,138,138,129,129,138,138,129,145,141,
      133,151,151,151,151,147,151,138,132,138,138,132,134,126,126,121,121,120,113,107,101,106,106,95,113,121,119,130,125,120,125,138,
      138,138,125,125,147,132,130,125,130,134,126,120,121,120,110,110,127,121,121,125,110,127,125,129,125,110,110,110,110,104,104,108,
      125,134,125,122,122,104,104,110,122,128,122,122,119,104,119,104,101,100,100,91,89,91,89,100,90,100,101,104,119,119,119,108,
      120,119,110,119,120,120,110,117,108,121,110,117,125,129,117,117,125,125,129,138,128,121,130,134,108,119,119,120,119,119,116,113,
      130,134,129,127,138,147,151,159,168,164,164,168,173,173,177,179,185,185,185,185,190,185,186,179,186,186,179,177,173,173,173,168,
      156,150,150,145,133,128,134,122,122,108,122,116,108,108,116,116,122,108,103,103,108,103,109,109,103,97,109,103,116,108,116,122,
      122,134,134,134,134,134,134,130,122,119,119,126,111,105,105,97,30,30,20,20,19,20,22,22,30,20,24,22,27,35,30,30,
      37,28,37,39,44,50,52,76,63,84,86,75,97,102,97,109,109,126,116,109,109,111,126,147,147,155,159,155,159,174,177,177,
      177,182,182,182,182,182,182,180,180,180,180,178,192,196,196,201,201,213,213,224,245,253,253,235,224,213,213,201,201,184,184,184,
      160,124,124,160,124,124,124,124,99,99,99,99,99,99,67,67,67,67,42,67,67,67,99,67,67,67,67,99,67,99,99,99,
      99,99,99,67,67,67,67,67,67,67,67,67,55,67,67,67,67,67,67,67,67,67,67,67,99,99,99,99,99,99,99,144,
      144,165,160,124,178,184,184,184,196,201,201,213,224,235,251,253,245,224,213,211,201,203,192,192,192,188,188,188,183,183,186,183,
      186,183,186,179,177,173,173,168,159,159,151,151,141,143,138,132,121,130,125,120,129,129,125,110,108,104,104,91,86,68,79,96,
      96,94,79,57,58,52,41,45,58,49,41,41,40,41,41,52,49,60,70,60,70,64,70,93,93,93,93,93,93,93,93,93,
      93,93,112,93,93,93,93,93,93,93,93,83,83,83,83,83,83,83,93,94,83,83,83,69,66,60,64,59,61,83,69,57,
      59,59,79,61,65,78,63,59,61,59,74,69,71,69,66,66,57,59,71,60,66,60,53,69,66,66,66,83,69,79,87,87,
      87,96,87,96,102,102,115,126,115,115,107,126,115,113,111,119,111,107,107,107,109,109,107,105,106,105,115,106,105,115,95,106,
      107,101,95,96,102,96,106,106,102,102,102,115,102,102,95,106,115,106,106,105,106,115,107,106,106,116,111,111,111,115,120,121,
      132,139,125,132,141,138,133,138,141,134,138,141,151,145,147,147,151,147,147,127,127,138,121,121,110,113,111,107,100,102,101,106,
      105,109,106,101,107,104,113,113,104,113,120,120,113,113,121,130,121,130,121,121,126,130,116,113,120,104,121,130,113,110,121,121,
      125,121,120,104,104,101,104,104,101,104,111,120,119,120,119,116,103,104,104,110,120,119,108,116,103,111,101,100,95,101,92,91,
      97,91,91,97,101,100,111,113,113,111,103,119,120,104,120,119,119,108,119,120,125,125,125,125,125,128,117,125,125,117,129,125,
      138,127,122,122,125,125,120,122,108,104,120,120,121,130,138,147,147,153,159,158,164,164,168,173,173,177,175,179,186,185,186,190,
      185,179,179,177,177,175,173,173,168,164,168,150,145,145,133,133,128,122,119,108,108,108,116,103,103,103,116,108,116,103,109,97,
      103,103,97,100,88,109,116,108,103,108,128,117,128,147,140,140,147,140,134,128,134,130,113,126,109,109,105,100,30,30,24,30,
      30,20,30,20,20,20,30,22,22,30,30,27,30,35,35,37,37,39,45,58,53,62,57,63,63,84,86,105,109,116,116,109,
      109,109,109,126,130,147,147,155,159,168,174,173,182,182,182,182,182,182,188,188,188,188,192,192,196,196,201,211,213,224,235,245,
      253,245,224,224,213,201,201,184,184,184,184,124,160,222,240,196,67,124,144,99,99,99,99,67,99,67,67,67,67,67,67,67,
      67,67,99,67,67,99,99,99,99,99,67,99,67,99,67,67,67,67,67,67,67,67,67,67,55,67,55,32,67,55,42,55,
      67,67,67,67,67,67,67,67,114,67,99,144,124,144,231,231,178,124,178,184,178,196,196,201,201,213,224,245,253,245,224,224,
      215,201,203,203,192,198,193,188,183,183,190,183,186,183,179,183,168,168,168,159,151,151,141,139,139,138,130,120,113,130,120,120,
      129,125,125,110,106,100,105,84,59,65,78,94,96,71,66,46,45,45,41,41,41,40,41,41,41,41,49,60,49,70,70,93,
      93,70,93,85,93,114,93,93,93,114,85,93,85,85,114,93,114,114,112,93,112,93,93,93,93,93,93,71,64,83,93,83,
      94,83,70,66,66,48,53,71,79,63,69,71,78,78,79,61,59,71,59,59,59,59,59,59,59,69,69,62,62,69,53,60,
      70,69,69,78,69,83,78,59,86,86,79,87,102,102,95,106,107,106,126,115,107,126,113,126,113,126,113,113,107,111,107,97,
      105,107,115,105,115,107,106,106,106,115,115,106,115,115,107,106,115,106,107,107,115,115,115,115,115,106,115,126,107,113,126,106,
      106,115,126,115,126,111,113,111,115,119,126,130,132,139,138,140,140,138,139,143,140,125,138,141,140,129,147,149,151,129,127,125,
      121,121,113,111,113,107,95,102,102,95,106,105,92,92,95,106,95,107,107,113,101,107,113,101,113,113,126,107,126,113,113,113,
      126,126,115,126,113,126,126,121,104,110,113,113,121,113,107,101,95,90,95,95,101,101,100,101,107,111,100,109,111,104,104,104,
      104,119,103,103,101,105,100,100,100,100,97,95,92,105,101,92,111,103,116,104,106,109,119,113,101,103,104,122,108,104,120,110,
      110,121,125,122,122,122,108,110,104,110,125,125,134,125,125,122,130,120,119,120,120,121,130,119,134,138,147,151,141,153,156,158,
      168,168,167,168,173,177,177,175,177,179,186,179,179,173,177,173,173,167,167,161,161,164,159,143,128,128,125,122,119,103,108,108,
      105,109,109,103,109,109,109,97,97,103,103,103,88,100,103,97,100,103,103,108,122,122,128,128,134,140,147,140,133,143,140,134,
      139,126,126,109,109,126,109,105,30,35,35,26,30,30,26,30,30,22,22,22,22,24,24,30,27,30,28,37,35,35,39,44,
      45,45,53,57,51,59,76,65,97,109,109,109,126,109,100,100,111,126,139,155,155,159,169,174,169,177,182,182,188,182,188,188,
      192,192,192,196,196,201,213,213,224,235,253,253,245,224,213,213,201,184,184,184,184,160,124,211,240,240,211,124,99,99,99,99,
      99,67,67,67,67,67,67,67,67,67,67,67,67,67,67,67,67,67,67,67,99,67,67,99,99,67,99,67,99,85,67,67,
      67,67,85,55,55,55,67,55,55,55,32,55,67,55,67,67,67,67,85,67,67,114,99,99,144,144,196,231,240,222,178,124,
      178,184,178,196,196,201,213,213,235,253,253,235,213,215,203,203,203,198,192,193,188,183,193,193,186,175,183,177,164,159,159,141,
      149,141,138,132,132,130,121,121,125,113,110,129,129,110,113,120,95,87,78,76,59,78,78,79,83,48,46,58,45,40,40,45,
      38,45,40,40,49,58,49,49,70,85,70,85,85,93,93,114,114,114,114,114,114,114,114,114,114,114,114,114,114,114,114,114,
      112,114,112,114,93,93,93,93,70,83,70,83,83,83,83,66,60,69,53,53,71,76,69,61,59,78,61,59,65,59,59,59,
      59,59,59,59,69,76,57,57,76,74,57,76,83,69,78,76,78,96,79,79,87,87,96,106,102,107,115,115,107,113,126,126,
      126,121,126,113,115,120,126,126,113,113,107,95,106,115,109,115,115,115,106,115,115,126,115,115,115,126,126,126,126,115,126,115,
      115,126,126,137,115,139,139,126,126,139,115,126,139,139,126,126,126,107,126,113,126,126,126,132,134,132,125,140,138,147,140,138,
      132,127,129,129,140,147,138,147,132,127,127,127,121,113,106,113,107,92,105,115,105,106,102,92,102,102,105,92,102,102,106,106,
      106,106,107,107,107,113,107,126,126,126,107,107,107,106,115,126,115,113,113,113,121,121,113,113,113,111,101,101,95,77,81,95,
      106,101,100,101,106,105,100,109,105,97,104,101,103,103,109,103,100,100,101,104,101,107,111,101,100,101,97,103,111,100,111,111,
      103,116,119,109,111,126,116,119,103,119,120,119,119,120,120,122,119,108,119,120,120,125,125,130,125,113,120,113,119,113,130,119,
      120,120,130,130,138,140,141,147,151,153,153,153,159,164,168,177,173,177,173,177,175,177,179,186,177,168,173,168,168,168,158,156,
      159,153,140,139,121,125,120,119,103,109,116,109,97,97,105,105,97,97,89,89,105,109,100,100,100,103,100,97,109,90,104,103,
      122,117,117,128,134,140,140,140,140,147,140,134,134,130,126,116,111,116,109,106,40,49,49,39,35,28,35,37,35,22,20,22,
      30,30,22,30,22,22,27,37,30,37,35,29,40,44,45,36,43,54,57,76,63,84,86,105,109,115,115,105,105,113,126,132,
      132,159,159,159,169,174,169,182,182,188,188,188,188,192,203,203,211,211,213,224,235,253,253,235,213,213,201,201,184,184,184,178,
      99,196,231,240,211,47,42,99,99,99,99,67,67,67,67,67,67,67,67,55,67,55,67,55,85,67,85,114,67,114,99,67,
      99,99,99,67,99,67,67,99,85,85,67,85,85,55,67,55,67,55,55,55,55,55,55,32,55,55,55,85,67,85,67,85,
      67,67,85,114,99,99,67,12,196,231,240,222,99,165,178,184,196,196,201,211,213,224,251,253,235,213,215,203,203,203,198,198,
      193,188,183,183,183,182,177,169,164,154,151,141,132,132,132,127,132,113,126,125,113,120,126,120,104,101,106,102,96,79,78,59,
      69,78,78,69,60,45,41,45,40,41,41,41,41,41,49,58,41,49,70,70,49,85,93,85,93,85,114,114,85,114,114,114,
      114,114,135,114,114,135,114,114,135,114,114,114,135,114,112,114,114,93,112,93,93,93,70,83,70,70,70,64,66,83,53,64,
      69,69,69,59,69,64,61,61,65,59,59,59,57,57,51,69,57,57,76,66,74,76,78,69,71,79,79,78,94,86,86,102,
      87,96,102,115,106,115,126,115,139,139,139,126,115,126,126,113,126,126,107,107,107,107,107,115,115,115,102,102,105,115,115,126,
      115,126,137,126,137,137,126,139,139,139,139,139,139,137,126,139,139,139,126,139,139,126,126,126,139,126,139,120,113,126,126,121,
      121,121,130,121,126,130,147,132,130,132,138,140,132,127,132,138,147,147,138,134,121,125,120,113,120,111,102,100,95,102,102,105,
      87,102,87,102,102,95,102,102,102,106,105,87,106,102,107,115,115,107,115,115,126,139,137,115,115,115,107,113,113,126,107,113,
      121,113,101,113,107,106,102,100,77,95,81,92,95,92,100,101,92,102,109,100,92,102,106,101,103,104,107,111,103,113,104,104,
      104,113,113,101,109,111,113,104,101,106,111,101,111,111,107,113,111,109,113,104,100,119,104,120,120,110,121,130,115,126,120,120,
      110,130,120,120,111,126,113,120,126,119,126,130,134,130,134,139,138,140,151,141,155,151,155,159,164,168,168,168,168,173,173,177,
      173,177,177,168,168,168,168,168,164,150,141,151,151,138,121,121,120,113,109,109,109,105,109,97,105,97,97,88,84,80,89,97,
      97,97,88,100,109,105,91,92,97,88,103,109,108,108,122,128,140,134,129,134,143,143,140,134,139,130,116,126,119,109,97,92,
      58,49,49,45,39,39,37,39,35,28,28,27,35,30,22,24,24,24,35,30,35,37,35,31,37,39,44,44,45,50,53,66,
      76,57,78,102,86,102,115,115,106,115,113,126,132,155,155,149,163,169,174,182,188,188,188,192,192,203,196,211,213,213,224,245,
      253,245,224,213,213,201,201,184,184,184,160,124,222,240,211,148,42,124,99,99,99,67,67,67,67,67,67,55,67,67,55,67,
      55,67,55,67,85,67,114,67,114,99,114,99,114,144,99,114,144,114,99,114,67,114,85,85,85,85,55,55,55,55,55,55,
      55,55,55,55,55,55,55,85,55,55,55,55,85,85,67,67,85,114,114,144,99,47,203,240,231,196,148,178,196,196,196,201,
      211,213,224,245,253,235,213,215,203,203,203,198,193,193,188,183,183,177,169,168,154,155,141,132,132,138,132,121,130,121,120,113,
      113,121,107,95,95,95,87,79,86,65,78,59,66,69,60,60,58,40,44,40,40,45,40,49,58,49,49,49,60,70,70,93,
      93,85,93,114,114,114,114,135,114,135,144,135,135,144,144,144,135,144,135,144,144,144,144,135,135,135,135,114,114,114,93,93,
      114,93,93,83,70,70,64,60,60,70,69,64,69,64,69,71,71,64,71,69,59,53,59,57,59,57,57,57,57,74,54,76,
      84,84,78,78,94,86,78,79,79,86,96,96,96,95,106,115,115,115,126,139,137,139,126,137,139,126,126,126,126,126,107,115,
      126,126,115,126,115,115,106,105,115,115,126,126,126,137,126,137,139,137,139,139,149,137,139,139,139,139,139,139,149,149,139,139,
      139,139,139,139,139,139,137,126,126,139,130,132,130,139,132,121,126,134,132,130,130,139,130,132,127,138,140,140,141,147,130,130,
      125,113,111,113,113,109,105,102,102,95,87,115,102,87,87,94,91,95,102,96,106,102,102,106,115,106,115,115,137,126,139,126,
      139,137,115,115,126,126,126,126,113,107,107,113,113,113,113,107,95,106,95,92,87,92,87,87,87,102,92,92,102,115,126,109,
      105,109,111,126,113,110,113,126,126,113,121,110,113,125,120,104,119,126,120,104,106,111,101,106,115,101,126,113,90,101,101,104,
      104,119,104,113,104,119,113,119,126,109,119,116,119,120,120,120,109,111,106,111,113,120,120,130,130,139,134,138,140,151,147,149,
      149,155,168,159,168,168,168,168,168,173,174,173,174,168,168,168,159,159,168,159,155,151,141,140,132,126,113,113,113,111,100,103,
      97,92,97,89,97,97,80,72,72,89,89,88,88,97,97,97,89,84,89,102,91,97,100,109,104,122,125,125,134,128,140,138,
      133,140,134,134,130,116,126,126,105,102,86,86,60,70,60,58,49,44,49,40,39,28,28,35,26,30,24,24,24,35,24,35,
      35,27,35,37,31,39,36,39,44,50,53,53,53,52,66,86,94,92,101,107,107,126,126,126,139,149,149,163,163,171,171,171,
      188,188,188,192,203,203,211,213,213,224,245,253,245,224,213,213,201,201,184,184,178,99,196,240,231,148,47,99,144,99,67,67,
      67,85,67,67,67,55,67,55,55,55,67,55,55,67,85,85,114,114,99,144,99,144,144,144,144,144,144,99,144,144,99,114,
      114,114,85,114,85,85,85,70,85,70,55,55,49,55,55,55,55,55,55,67,85,85,85,55,67,85,85,85,67,85,99,114,
      144,144,67,99,222,240,222,148,178,178,196,196,196,203,215,213,240,253,235,213,215,203,203,198,193,193,193,183,182,182,169,169,
      154,151,149,132,132,132,121,126,132,121,113,113,113,107,95,87,87,79,61,78,76,78,61,57,69,53,52,49,49,40,41,40,
      35,49,49,49,49,58,70,70,49,85,93,70,114,85,93,114,135,135,135,144,144,144,144,144,144,144,144,165,144,144,165,144,
      144,144,144,144,135,135,144,144,135,114,114,114,93,93,93,70,83,83,64,60,70,64,66,83,83,71,78,83,78,64,83,69,
      71,69,69,71,71,78,69,57,78,57,76,78,78,78,86,78,86,65,79,79,87,96,102,102,102,106,115,115,126,137,139,139,
      149,139,139,137,139,139,137,139,139,132,126,139,126,113,137,107,115,126,115,115,115,115,137,126,115,139,137,139,139,149,149,149,
      149,149,149,163,149,149,149,149,149,163,149,149,149,149,149,139,139,139,139,139,139,139,130,139,139,132,130,132,139,132,130,121,
      132,138,138,134,138,129,141,141,134,139,120,113,121,101,126,121,111,111,106,87,92,102,102,92,92,87,87,96,102,102,107,102,
      106,106,115,115,115,137,115,139,126,139,137,139,139,137,126,137,126,137,126,126,113,126,132,107,113,126,126,113,107,106,95,87,
      92,77,65,87,92,92,105,87,100,115,109,120,126,120,139,126,126,126,121,126,139,126,121,125,132,134,130,130,126,126,120,119,
      119,113,111,111,101,107,119,104,107,95,101,103,111,119,104,113,120,104,103,106,111,119,126,126,113,107,111,101,106,101,111,126,
      120,126,126,126,130,130,130,139,149,155,149,163,163,163,163,159,163,168,174,168,174,174,174,168,168,168,174,163,159,163,163,155,
      155,149,139,132,130,120,120,126,111,109,101,100,100,92,97,92,91,91,86,72,72,86,89,89,89,97,86,89,84,72,86,89,
      89,97,100,98,108,110,120,110,125,130,138,128,128,140,134,134,130,130,126,105,92,89,84,76,69,94,83,66,66,66,58,58,
      49,44,35,35,35,35,28,35,30,28,28,35,27,35,37,37,39,44,37,44,40,44,45,53,46,52,54,63,86,102,106,107,
      101,115,115,139,126,137,137,163,163,171,171,180,188,188,192,203,203,203,211,213,224,245,253,245,224,213,201,201,196,184,184,178,
      124,222,240,211,12,99,144,99,67,67,67,85,67,55,55,55,67,55,55,55,55,55,55,85,55,85,85,67,85,114,144,144,
      165,144,160,165,165,160,165,165,144,144,144,144,144,114,114,114,85,114,85,85,70,85,70,85,70,49,55,55,55,85,55,55,
      55,55,85,85,55,85,55,85,85,85,85,114,114,99,144,144,47,192,240,231,192,148,178,178,196,196,201,215,213,240,253,240,
      224,215,203,203,198,193,188,183,183,169,169,159,154,155,141,141,141,127,132,132,132,113,113,126,107,102,87,79,78,66,66,66,
      57,76,57,60,53,46,45,46,40,40,39,35,49,41,49,49,70,70,85,85,93,85,114,114,114,114,114,144,144,144,144,144,
      165,144,165,165,165,165,165,165,165,165,165,165,165,165,165,144,144,144,144,144,135,135,135,114,114,114,114,93,93,93,70,83,
      70,70,60,71,83,76,59,94,83,69,71,69,53,69,66,71,71,61,69,94,65,78,83,94,79,78,79,79,86,96,96,87,
      102,115,96,102,115,137,126,137,149,149,149,152,149,152,149,149,152,149,149,149,137,139,149,137,137,139,126,126,115,126,115,115,
      126,137,137,126,137,149,137,149,149,163,163,163,163,163,163,163,163,163,163,163,163,163,163,163,163,163,149,149,149,149,149,149,
      139,139,139,139,139,139,139,139,139,139,130,139,132,130,130,139,134,132,127,125,130,130,113,113,104,111,126,126,111,101,106,105,
      102,107,105,102,102,92,102,105,115,102,102,106,115,137,137,137,137,139,137,137,137,137,137,149,139,149,137,139,149,139,149,137,
      149,139,139,139,132,126,126,115,106,106,106,87,87,75,87,96,87,92,102,102,106,126,130,130,126,132,139,132,139,139,139,132,
      139,138,149,141,147,138,147,138,139,139,132,130,130,126,113,113,113,111,100,102,107,101,101,103,109,119,108,103,104,101,106,106,
      113,119,111,119,111,111,111,111,126,111,126,113,113,126,126,126,126,126,132,139,155,163,163,163,163,163,174,163,174,174,174,169,
      174,169,174,174,174,171,174,163,163,163,163,155,149,149,139,139,130,139,126,115,113,107,107,106,100,92,91,91,92,91,89,72,
      86,63,63,63,62,84,84,84,63,84,80,84,89,81,103,103,104,104,103,116,125,125,125,122,128,134,134,134,130,126,109,105,
      102,84,76,66,78,79,102,86,94,94,66,66,70,50,44,39,35,31,39,29,29,37,37,35,35,35,31,39,44,39,35,40,
      49,45,50,38,45,52,53,69,79,102,106,106,107,107,126,139,126,139,139,152,163,171,171,180,188,192,192,203,203,211,213,224,
      245,253,235,224,213,201,196,196,178,178,124,192,240,231,148,47,144,99,114,67,67,67,67,85,55,67,55,67,85,55,55,55,
      85,55,55,55,55,85,85,85,114,144,144,144,124,178,178,178,178,178,178,178,165,165,165,144,144,152,135,114,114,112,93,93,
      93,93,70,85,70,85,85,70,70,55,70,70,85,55,85,70,85,85,85,85,85,85,85,85,114,114,114,144,144,99,47,222,
      240,203,124,178,178,192,196,196,203,213,235,253,240,213,215,203,203,193,188,188,169,169,169,154,154,154,155,141,141,127,141,121,
      121,121,113,101,95,87,78,69,53,53,57,66,53,53,60,53,45,41,49,41,40,49,39,40,49,58,49,85,70,85,85,85,
      114,114,114,135,135,135,144,144,144,144,165,165,165,165,165,165,165,165,165,178,165,178,165,178,165,165,165,165,165,165,165,144,
      144,144,144,144,135,114,114,114,114,93,70,93,70,70,71,71,71,94,83,83,83,57,69,69,69,66,76,59,59,71,78,84,
      68,78,79,94,78,78,96,92,75,91,102,102,115,115,106,115,126,126,139,139,149,149,149,163,163,163,163,163,163,149,149,149,
      149,149,149,149,139,139,139,137,126,137,115,126,137,137,139,149,139,152,163,149,163,163,163,163,163,171,171,171,171,171,171,171,
      171,171,163,163,163,163,163,163,163,149,163,149,149,149,149,139,132,139,149,147,139,138,147,139,132,132,134,126,130,130,130,120,
      113,121,107,113,119,119,126,126,111,126,105,105,95,95,92,102,102,102,115,115,115,106,115,137,126,137,137,139,149,152,152,149,
      163,163,152,163,152,163,163,163,163,163,163,163,163,152,149,149,149,126,132,115,126,107,106,96,96,87,102,102,95,107,113,126,
      120,130,134,139,147,139,141,149,155,141,149,149,149,155,151,151,151,151,151,151,155,147,139,139,129,126,121,120,113,113,101,103,
      101,90,106,106,111,111,116,111,101,101,101,101,109,106,106,111,109,103,101,113,113,113,113,113,113,126,126,126,139,139,149,163,
      163,163,163,174,171,171,171,171,182,171,171,174,171,174,171,182,171,174,174,174,163,163,163,155,149,149,149,149,139,139,126,126,
      126,115,107,106,105,115,105,92,87,91,91,65,65,72,84,63,63,62,72,72,63,72,84,84,84,81,97,91,103,103,108,122,
      128,125,134,134,134,134,134,130,126,116,105,105,84,66,66,58,96,102,102,105,94,94,94,84,94,60,52,50,44,39,44,45,
      36,31,44,37,37,37,49,39,40,39,31,31,44,45,45,38,45,43,53,59,78,87,102,106,107,126,132,132,141,137,149,152,
      163,171,171,180,192,192,203,203,211,213,224,245,253,235,224,213,211,196,196,178,178,124,211,240,222,47,99,144,99,114,67,85,
      85,85,85,55,55,85,85,55,55,55,55,85,55,85,85,85,85,85,85,114,114,144,144,196,222,178,160,184,196,196,196,184,
      178,178,165,165,165,152,144,135,114,112,114,93,93,93,70,93,70,70,70,70,85,70,70,85,70,70,85,70,85,93,70,85,
      55,85,85,85,114,114,114,114,114,144,148,47,203,240,222,47,178,178,192,196,203,203,215,224,253,240,215,215,203,203,193,188,
      183,169,169,169,154,154,154,141,132,141,132,121,121,132,101,107,107,79,69,69,60,53,53,48,66,60,46,41,41,40,40,49,
      49,58,40,49,58,49,70,70,114,85,114,114,114,135,144,144,165,165,165,165,165,178,165,178,178,178,178,178,178,178,178,178,
      178,178,178,178,178,178,178,178,178,178,165,165,165,165,165,144,144,135,135,112,114,93,93,93,70,83,64,83,96,83,71,78,
      83,69,69,76,66,69,83,78,79,86,78,78,79,87,86,86,86,94,87,87,79,102,92,106,115,115,137,126,139,137,149,149,
      163,163,171,163,174,171,171,174,171,174,171,163,163,163,163,163,149,149,137,139,137,126,126,126,149,149,152,149,149,152,163,163,
      171,171,171,171,171,171,171,180,188,180,182,180,180,182,180,171,171,171,171,171,171,163,163,163,163,149,149,147,149,149,149,149,
      147,139,139,138,138,138,121,138,126,130,130,126,113,120,115,119,111,113,113,126,115,126,106,102,102,102,92,87,102,106,115,115,
      115,115,115,137,137,137,149,152,163,152,163,171,171,171,171,171,171,171,171,171,171,163,163,163,163,163,163,163,149,149,139,139,
      126,115,107,102,106,106,106,106,126,126,126,139,139,147,155,155,155,155,163,155,159,163,168,163,174,174,168,154,168,159,159,159,
      159,155,149,149,139,132,139,139,139,111,111,101,104,103,101,101,111,111,111,101,101,100,100,100,100,115,106,109,101,107,126,113,
      126,113,126,113,121,126,149,139,149,163,163,163,163,171,171,171,180,182,188,188,188,188,188,188,188,188,188,180,182,180,171,171,
      171,171,171,171,163,163,163,149,152,139,137,139,137,126,126,115,126,115,106,97,91,92,86,72,63,84,84,72,84,84,74,84,
      76,63,84,84,91,91,91,109,103,108,108,122,128,128,125,125,134,147,122,119,119,111,105,102,78,66,58,45,87,100,95,106,
      109,105,105,102,91,65,59,76,54,44,45,50,52,54,50,49,44,40,44,44,45,45,44,34,40,41,41,41,46,53,48,57,
      79,96,87,95,107,121,132,139,149,149,149,163,171,171,180,188,192,192,203,203,213,224,245,253,235,224,215,201,196,184,178,178,
      124,222,240,203,12,144,99,114,67,67,85,85,55,85,85,55,55,85,55,55,85,49,85,85,49,85,70,70,70,93,93,85,
      114,144,165,196,240,251,244,240,213,213,201,201,196,196,192,178,180,165,152,152,135,135,112,112,112,93,93,83,83,83,70,93,
      70,60,70,83,70,93,70,70,93,93,93,70,85,85,85,93,85,85,114,114,114,114,114,144,47,148,231,233,148,165,192,192,
      192,203,203,215,231,253,240,215,215,203,193,193,188,169,169,169,154,154,155,155,141,139,132,132,126,110,107,107,79,79,59,69,
      71,53,53,46,45,44,45,49,49,35,35,40,58,49,49,70,70,70,85,93,114,114,114,135,144,144,165,165,165,178,178,178,
      178,178,178,196,178,196,196,196,196,196,196,196,196,196,196,196,196,196,196,178,178,178,178,178,178,165,165,165,165,144,135,135,
      114,114,114,93,93,93,83,83,96,71,69,78,69,69,78,59,69,76,69,79,79,86,86,79,61,79,79,65,86,102,87,87,
      94,102,102,107,137,126,139,137,149,149,163,163,163,171,182,188,188,188,188,188,182,188,171,171,171,174,163,163,163,149,149,137,
      126,139,126,137,163,149,152,163,163,163,171,171,171,171,188,188,188,188,192,188,188,192,192,188,188,188,188,188,188,180,188,180,
      171,171,171,174,163,155,149,149,149,149,139,139,139,139,140,132,127,125,130,132,130,126,130,132,130,126,126,121,126,126,126,126,
      126,119,111,115,107,95,107,95,105,115,115,126,137,126,137,137,137,163,163,163,171,171,180,180,180,180,188,188,180,188,180,188,
      180,180,182,171,171,171,163,163,163,163,149,152,139,137,126,115,126,126,126,126,126,149,149,149,155,155,163,168,163,163,174,174,
      171,174,182,182,182,182,182,182,174,169,174,174,168,163,159,155,149,149,149,147,132,126,126,113,101,109,109,109,103,109,100,111,
      92,91,91,103,111,107,101,113,111,113,113,111,126,115,139,139,139,149,149,149,163,163,163,171,171,180,180,188,188,188,192,192,
      192,188,192,192,192,188,188,188,192,188,188,188,180,180,180,171,171,171,163,163,163,163,152,149,137,149,137,139,139,126,107,106,
      105,92,86,86,78,78,84,89,84,84,84,89,84,89,102,89,97,109,100,116,116,116,122,122,128,125,125,134,128,119,113,111,
      109,105,94,84,74,52,49,49,87,95,107,119,120,119,106,105,102,75,72,78,63,57,53,54,66,62,54,58,45,40,40,45,
      52,53,46,38,41,45,34,34,48,43,51,65,79,94,92,106,101,121,139,139,149,163,163,163,171,171,180,192,192,203,203,215,
      224,235,253,235,222,213,196,196,184,192,178,148,222,240,171,47,144,99,85,85,85,85,55,85,55,55,85,70,85,70,70,85,
      70,85,70,85,70,85,85,70,85,93,93,114,114,144,165,165,124,231,253,255,255,251,240,213,201,196,196,196,192,180,165,152,
      152,152,135,112,112,112,94,83,94,83,70,83,83,83,83,83,93,83,83,93,93,93,83,93,70,93,93,85,93,114,93,85,
      114,93,114,114,144,152,148,231,231,192,148,192,178,192,203,203,215,231,251,240,215,215,203,193,188,183,183,169,169,154,154,155,
      141,132,132,127,121,107,95,95,87,71,78,78,59,46,53,53,40,40,49,35,35,35,40,49,49,49,70,70,70,93,85,114,
      114,144,165,165,180,178,178,178,192,196,196,196,196,196,196,196,196,196,201,211,211,211,211,211,211,211,211,211,211,201,211,201,
      196,196,196,196,196,178,178,178,165,165,144,144,135,114,112,93,93,93,93,93,96,83,71,59,53,78,78,59,71,66,69,59,
      66,71,79,65,78,79,86,78,86,96,105,94,95,105,115,126,137,163,163,163,174,182,182,188,188,188,198,198,198,198,198,198,
      198,198,198,198,188,188,188,180,182,171,163,163,139,137,149,163,163,171,171,171,180,180,188,188,188,192,192,192,198,203,198,203,
      203,203,203,203,203,203,198,198,192,198,198,192,198,188,180,171,171,163,163,163,155,149,149,149,134,149,132,125,121,121,132,125,
      127,130,132,130,134,139,139,132,116,111,126,115,126,126,109,106,95,95,106,107,126,126,137,126,137,137,137,152,152,163,171,180,
      192,192,192,192,198,192,198,203,198,192,198,192,198,192,198,192,192,188,188,180,180,180,171,171,163,163,163,163,149,163,163,163,
      163,174,174,174,174,182,182,182,182,188,188,188,198,198,198,198,198,198,198,198,190,188,190,188,182,188,182,174,174,163,155,155,
      139,139,130,113,113,111,111,95,100,95,77,81,100,100,81,111,104,90,101,113,111,126,109,111,113,126,139,139,149,149,163,163,
      163,171,171,180,180,188,192,192,198,196,203,203,203,203,203,203,203,203,203,198,203,192,192,198,192,192,192,192,180,192,180,180,
      180,180,180,171,180,171,171,163,149,139,113,111,106,81,75,86,86,89,86,84,89,89,102,102,89,81,88,88,103,108,108,119,
      122,134,134,134,140,140,134,130,116,126,109,105,102,84,94,84,58,49,39,31,68,95,107,113,120,126,111,111,109,105,97,102,
      89,86,84,63,74,63,78,66,53,52,45,50,53,51,54,51,52,53,53,38,48,53,61,68,68,87,102,107,104,121,132,149,
      149,154,163,171,171,188,188,192,203,203,211,213,235,253,240,224,215,201,196,192,178,178,144,231,233,47,67,144,67,114,85,85,
      55,55,55,85,85,70,85,70,70,85,70,70,93,70,70,70,83,70,83,83,93,93,93,85,112,114,144,165,178,178,224,251,
      252,254,255,255,251,240,213,196,192,192,192,180,171,152,137,137,137,112,112,94,112,83,83,66,83,93,83,94,94,83,94,112,
      112,94,93,93,93,93,93,70,93,93,93,93,93,93,93,114,135,144,152,47,222,233,178,148,180,178,192,203,203,215,240,251,
      233,215,203,203,193,188,183,169,169,154,154,154,141,132,127,127,101,107,95,95,95,79,94,79,66,60,60,45,49,58,40,35,
      35,49,49,49,70,49,70,70,93,114,114,135,165,85,47,47,148,148,160,178,160,184,184,184,201,201,201,201,201,213,213,213,
      213,213,213,224,213,224,213,213,213,213,213,201,201,201,184,184,178,196,196,178,178,165,165,144,144,135,114,114,93,93,93,93,
      83,94,71,69,69,69,69,71,69,66,69,65,69,83,71,69,78,79,69,78,87,102,102,102,102,115,115,115,137,25,25,33,
      82,118,136,154,169,169,183,183,193,193,193,198,193,193,193,183,183,169,118,118,82,33,33,33,163,155,139,33,33,33,33,82,
      118,118,169,169,171,188,188,188,192,203,203,203,203,215,203,203,203,203,203,203,198,192,188,188,169,171,188,182,171,163,163,163,
      163,149,149,149,139,139,139,130,130,130,121,121,130,138,130,130,139,139,139,134,126,126,115,126,126,115,115,101,107,95,115,126,
      126,139,126,139,137,137,152,163,163,171,180,169,154,169,188,192,192,203,203,203,203,203,192,203,188,188,188,169,169,169,118,118,
      82,82,33,82,33,33,33,33,149,73,33,33,33,33,33,33,82,82,82,82,136,154,172,183,183,183,193,183,191,183,187,183,
      172,172,172,136,136,136,136,82,141,174,159,155,149,149,139,121,120,126,107,101,101,95,92,81,95,104,103,126,101,104,104,111,
      111,115,109,115,126,130,139,149,149,163,163,171,171,171,180,180,192,188,188,188,192,203,203,203,203,203,203,203,203,203,203,203,
      192,192,192,192,188,148,171,148,148,118,118,118,118,118,118,118,82,33,33,110,149,132,113,115,109,105,91,80,91,89,89,91,
      91,89,102,97,97,88,108,108,119,128,125,128,147,147,134,140,147,147,134,122,126,109,103,105,84,74,66,74,58,37,37,28,
      71,87,92,106,113,111,111,126,130,119,106,103,109,97,92,97,84,76,84,74,57,63,57,57,57,54,57,63,76,76,57,57,
      51,53,78,75,87,95,101,95,113,121,139,149,155,163,169,171,188,180,192,192,203,215,215,224,253,240,213,215,201,196,178,178,
      165,144,231,233,42,144,135,85,85,85,85,85,70,85,70,85,70,85,70,93,93,93,70,93,70,93,83,93,83,93,83,93,
      93,83,93,85,93,114,114,144,165,178,178,213,240,242,244,251,254,255,254,248,213,180,165,180,180,171,152,152,137,115,115,93,
      94,83,94,83,83,93,94,94,83,94,93,96,112,115,94,93,93,93,93,93,83,93,112,93,112,114,93,114,135,135,144,171,
      47,215,240,188,148,180,180,192,203,203,215,240,251,233,215,203,193,193,183,169,169,169,154,155,141,141,132,110,104,101,107,96,
      95,79,65,71,60,46,46,45,39,49,35,35,35,49,49,35,70,49,70,93,93,114,114,144,144,231,248,244,244,244,248,248,
      248,248,248,248,248,248,248,251,251,251,251,251,251,251,251,251,251,251,251,251,251,251,248,251,248,248,248,248,248,222,201,196,
      178,178,165,165,144,135,114,135,114,112,112,93,93,93,71,64,69,59,69,71,59,66,69,78,78,86,59,78,61,61,71,86,
      91,102,102,91,102,102,115,126,149,238,244,242,244,242,244,244,244,244,244,248,248,248,248,250,248,248,244,244,244,244,244,244,
      244,242,244,242,188,137,221,244,244,244,244,244,244,244,244,244,244,244,244,248,248,248,248,248,252,248,251,248,248,248,248,248,
      248,244,248,244,248,229,152,188,180,171,171,163,163,149,149,149,139,149,149,126,132,130,120,120,139,125,132,120,130,126,139,126,
      115,126,130,126,115,113,113,113,107,107,126,107,126,137,139,139,152,152,163,171,171,180,118,231,244,244,248,248,248,248,248,248,
      248,248,248,248,248,248,244,244,244,244,244,244,244,244,244,244,244,244,244,244,222,238,244,244,242,244,242,244,244,244,244,244,
      244,244,244,244,244,249,244,248,244,244,244,244,244,244,244,244,244,242,244,244,221,118,182,163,163,149,141,132,120,113,111,111,
      106,95,92,81,107,107,101,101,111,113,119,126,115,126,115,113,139,139,149,149,163,163,163,171,180,180,188,192,171,222,248,244,
      248,248,248,248,251,248,251,248,248,248,248,248,248,248,248,248,244,248,244,244,244,244,244,244,244,244,244,244,244,244,244,231,
      149,139,126,115,105,100,97,105,97,91,97,97,97,97,109,100,103,122,122,128,122,128,140,140,143,147,147,151,147,134,139,130,
      116,116,109,94,84,69,54,54,44,37,37,28,78,86,102,115,113,113,119,119,122,130,119,104,119,104,100,100,91,102,89,89,
      84,84,63,56,63,63,63,75,84,84,63,59,59,59,61,87,95,95,104,104,121,132,141,149,154,169,171,171,188,192,192,203,
      203,215,224,253,248,213,215,201,192,192,178,178,144,233,222,47,144,114,114,114,85,85,85,85,70,85,55,70,85,70,93,93,
      93,83,93,93,93,93,83,93,93,94,93,93,93,83,93,93,93,85,85,85,99,144,124,124,213,242,242,242,248,250,252,254,
      254,248,222,178,154,180,180,152,137,137,115,112,94,94,78,86,86,94,94,76,94,102,102,112,115,102,102,115,102,115,96,112,
      93,112,112,112,112,112,112,112,112,135,135,135,165,49,215,233,192,148,180,188,192,203,203,215,244,251,215,215,203,193,193,183,
      183,169,169,154,154,132,127,110,104,101,95,95,87,79,78,69,53,48,46,58,39,40,35,35,40,35,40,49,49,49,70,93,
      93,112,114,144,165,231,254,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,
      255,255,255,255,255,255,255,255,255,254,231,184,196,184,178,165,165,144,144,135,135,135,112,112,93,83,83,83,53,69,71,71,
      66,83,69,78,65,59,65,94,65,65,78,79,87,87,91,105,102,102,137,149,163,229,252,254,250,252,252,254,254,255,255,255,
      255,255,255,255,255,255,255,255,255,255,255,254,254,254,254,238,182,85,188,229,252,254,254,254,254,254,255,254,254,255,255,255,
      255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,254,249,222,169,192,180,171,171,163,163,149,149,149,139,139,132,
      130,121,130,126,130,126,120,121,126,130,126,113,113,126,107,107,115,121,113,113,113,107,115,115,139,139,149,152,163,171,180,180,
      192,154,231,252,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,254,255,254,238,
      190,221,250,254,254,252,254,254,254,254,254,254,255,254,255,255,255,255,255,255,255,255,255,255,255,254,255,254,254,254,254,254,
      249,221,107,182,163,155,149,138,121,115,119,111,101,106,106,100,95,101,95,101,113,120,113,119,126,126,126,139,139,149,149,152,
      163,163,171,180,180,192,203,180,231,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,
      255,255,255,253,255,255,255,255,254,248,240,211,117,139,126,111,109,105,109,109,97,97,109,105,105,103,111,116,108,125,128,140,
      133,143,147,143,147,151,151,151,143,140,147,126,122,126,105,89,63,53,58,44,39,44,39,31,51,65,86,92,109,113,130,130,
      126,125,130,134,125,122,103,109,100,91,102,91,102,105,80,72,91,72,81,81,75,86,86,75,68,79,79,95,101,121,110,110,
      127,132,141,154,163,171,171,188,188,192,203,203,215,213,251,251,213,215,203,196,192,178,180,144,233,231,33,144,135,85,85,85,
      85,85,85,93,93,70,93,93,93,93,93,93,93,93,112,112,112,112,112,102,94,112,112,94,93,83,93,93,93,93,85,85,
      55,67,99,99,99,222,244,242,242,244,242,242,248,254,254,248,231,171,118,171,163,149,137,102,94,94,94,86,94,84,86,86,
      96,102,102,115,112,115,115,115,115,115,112,96,115,112,112,112,135,137,112,137,112,135,135,135,152,152,55,215,233,192,152,188,
      188,192,203,215,215,248,248,215,215,193,193,193,183,169,169,154,141,141,127,110,113,104,101,95,96,96,71,59,54,60,60,49,
      40,40,35,35,40,49,40,49,49,70,70,85,114,114,135,144,165,215,215,248,255,255,255,255,255,255,255,255,255,255,255,255,
      255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,253,254,224,201,196,196,178,178,165,165,152,
      135,135,112,112,93,93,83,83,60,66,71,83,71,76,78,78,79,78,79,69,63,78,84,78,79,94,95,105,115,115,139,137,
      163,217,212,249,252,252,254,254,254,255,255,255,255,255,255,255,255,255,255,255,255,255,254,254,254,254,229,214,188,49,163,176,
      204,238,252,254,254,254,254,254,254,254,254,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,254,247,247,250,222,
      188,192,188,171,163,163,163,149,149,149,139,132,126,132,130,121,130,121,130,120,126,113,104,113,126,113,111,107,113,107,107,107,
      113,115,126,139,139,149,152,152,171,180,180,192,171,231,252,250,252,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,
      255,255,255,255,255,255,255,254,254,242,200,166,174,177,181,229,252,254,254,254,254,254,254,254,254,254,254,255,254,255,255,255,
      255,255,255,255,255,255,255,254,255,254,254,247,246,250,211,154,182,163,155,139,139,130,113,113,115,126,106,95,95,101,106,111,
      113,126,126,120,126,126,139,139,139,149,163,163,171,171,180,180,192,203,192,231,255,255,255,255,255,255,255,255,255,255,255,255,
      255,255,255,255,255,255,255,255,255,255,255,255,253,255,255,255,255,253,248,231,215,231,178,98,149,139,130,126,111,100,109,109,
      103,105,109,103,116,122,122,122,122,140,143,143,143,147,151,156,155,151,156,159,145,140,147,134,130,105,91,84,74,58,58,49,
      39,49,49,37,46,66,59,91,92,105,109,130,130,138,134,140,140,140,134,122,109,92,81,97,116,122,103,97,109,81,97,92,
      91,91,92,92,88,92,92,95,101,110,127,121,127,141,141,154,163,169,171,188,188,192,203,215,215,240,251,233,215,203,196,192,
      180,165,114,233,231,33,135,114,114,114,93,85,93,85,93,70,93,93,93,112,93,93,112,93,112,112,94,112,112,115,112,115,
      115,102,112,94,112,94,93,94,83,70,85,49,32,32,32,67,42,178,233,247,238,238,242,242,242,247,249,252,254,251,222,146,
      149,163,139,115,102,94,94,71,86,86,87,102,102,102,115,115,115,137,126,115,137,115,137,137,137,137,137,137,137,137,137,137,
      137,112,137,135,137,152,152,55,215,233,180,148,188,188,193,203,215,215,251,233,215,209,193,193,183,169,169,154,154,141,127,127,
      127,107,107,95,102,79,71,59,69,60,60,58,40,39,35,41,49,35,40,49,70,70,70,70,93,85,114,114,124,222,221,215,
      248,254,251,252,251,251,251,251,251,254,252,254,254,254,254,254,254,254,255,254,255,255,254,255,255,255,255,255,255,254,255,255,
      255,254,255,254,231,201,201,196,178,165,165,165,135,135,114,112,112,112,83,83,69,69,94,71,78,69,78,94,94,94,78,59,
      78,61,76,65,87,86,102,102,102,115,102,112,137,221,212,212,249,250,250,250,252,252,252,252,252,254,254,254,254,254,254,252,
      252,252,250,250,250,227,204,217,171,70,174,200,207,212,221,247,250,249,249,249,249,250,250,250,250,252,252,252,254,254,254,254,
      254,254,254,254,254,254,252,254,250,250,250,252,211,188,192,171,171,163,163,149,149,139,139,147,132,132,139,130,134,130,120,120,
      119,120,110,120,120,113,113,111,107,107,107,126,115,126,139,139,152,149,152,163,180,180,192,180,222,252,252,250,254,255,252,254,
      254,254,254,254,254,254,252,254,254,252,252,252,250,250,250,250,250,250,250,252,229,187,190,190,151,174,190,179,204,244,252,250,
      250,250,249,249,250,250,250,250,252,250,252,252,252,252,254,252,254,252,252,254,252,252,252,249,246,249,250,211,169,182,155,149,
      149,138,139,126,113,107,105,95,107,111,111,119,113,113,121,126,113,130,139,139,139,139,163,163,171,180,188,192,192,192,240,255,
      255,254,255,255,254,254,254,254,254,254,254,254,254,254,254,254,252,252,252,252,248,248,248,248,248,248,248,252,240,221,215,215,
      240,201,98,152,139,126,137,126,126,109,105,103,103,109,126,116,119,134,128,128,147,151,145,150,150,151,156,156,151,159,164,156,
      143,140,147,134,116,92,86,84,76,54,58,58,44,50,58,50,46,46,57,84,75,97,109,119,128,140,151,151,151,140,140,140,
      120,116,116,116,116,122,117,122,108,103,116,103,100,100,109,100,103,111,101,101,113,110,110,127,141,141,154,159,169,174,188,188,
      193,203,203,215,240,251,240,215,203,203,192,180,165,148,233,233,26,135,135,114,93,93,93,93,85,93,93,93,93,93,112,96,
      112,112,112,102,112,115,112,115,137,115,115,137,112,115,115,112,102,94,94,83,83,70,49,55,32,30,21,21,67,42,203,238,
      238,237,238,241,242,242,242,242,242,249,254,248,209,112,163,115,105,94,94,79,94,86,92,105,106,106,115,126,126,139,126,137,
      126,137,139,139,137,149,137,152,137,137,137,137,137,135,137,137,137,135,152,152,41,215,233,180,171,171,188,188,203,215,233,251,
      233,215,193,193,193,183,169,169,154,154,141,132,127,110,107,107,87,87,79,61,59,46,53,46,40,34,29,40,35,41,49,49,
      49,49,70,85,93,85,114,99,165,231,227,227,209,229,242,233,233,232,233,233,233,238,242,238,242,242,244,244,244,249,248,244,
      248,249,248,248,252,248,250,248,250,248,248,252,255,255,254,255,254,231,201,201,178,178,165,165,165,152,135,135,112,112,93,94,
      93,93,94,83,83,71,71,79,71,71,69,78,79,65,78,86,86,68,84,78,94,94,102,102,139,219,217,217,227,220,226,228,
      230,234,239,243,243,243,246,247,247,247,246,243,239,234,230,219,218,217,209,207,163,112,163,200,207,212,212,185,221,219,207,217,
      217,227,227,232,232,232,232,237,233,238,238,242,242,242,242,246,242,243,241,242,254,252,250,250,250,203,188,192,171,171,163,163,
      149,149,132,139,139,139,139,132,130,126,130,130,130,130,130,120,110,111,126,115,107,113,126,132,126,139,137,149,152,163,171,171,
      180,196,178,222,252,250,252,254,255,249,242,242,242,242,242,242,242,238,238,238,238,237,232,232,232,227,219,217,212,206,229,209,
      187,200,190,177,95,167,186,200,204,202,227,226,214,214,217,218,220,225,226,228,230,234,234,237,239,239,241,241,243,243,241,241,
      241,239,241,250,250,249,249,249,211,136,171,155,155,147,139,121,101,106,102,105,107,107,107,113,113,113,113,113,113,139,139,139,
      149,163,163,171,180,188,192,203,192,244,255,254,254,255,255,254,249,244,242,242,242,238,242,242,238,238,233,233,233,233,233,227,
      227,219,219,219,218,218,227,209,203,215,231,235,201,56,137,137,126,115,115,109,126,116,111,103,103,126,122,125,134,147,140,133,
      151,151,151,153,158,159,164,158,158,158,156,151,143,151,147,119,103,97,89,84,84,57,54,54,58,66,58,50,41,41,50,72,
      84,92,109,119,134,147,151,153,153,140,140,140,125,134,134,134,134,140,140,128,134,134,122,120,119,119,104,110,125,120,125,117,
      110,121,127,127,141,154,154,169,169,182,183,188,203,203,215,215,251,240,215,203,203,192,180,148,171,165,222,152,114,135,93,93,
      93,93,93,93,93,93,94,96,96,112,115,115,112,115,115,112,115,115,137,115,126,137,137,126,115,115,126,115,115,115,102,112,
      94,70,58,49,30,21,21,32,32,32,135,219,238,232,237,237,237,237,237,237,237,237,238,250,250,209,53,137,102,96,94,92,
      102,102,102,105,109,115,126,139,139,139,149,149,139,149,149,149,152,163,152,149,152,163,137,152,137,137,135,137,137,137,137,137,
      152,34,221,203,118,171,171,188,193,203,206,242,248,215,215,193,193,183,169,169,154,154,154,127,127,121,121,107,106,96,71,71,
      59,43,53,46,40,40,34,40,40,40,41,49,49,70,70,85,70,114,114,67,124,231,215,227,215,169,229,242,233,233,233,233,
      233,233,238,242,233,242,238,242,242,242,242,242,242,244,247,244,249,248,247,244,247,244,249,248,252,255,255,254,255,254,231,201,
      196,178,178,178,165,152,152,135,137,112,112,96,93,94,83,94,78,79,94,83,86,78,63,59,79,65,78,84,79,87,86,86,
      76,78,94,48,112,219,219,219,227,217,227,228,230,234,237,241,241,243,243,243,243,243,241,237,237,232,227,217,219,217,207,207,
      152,93,64,112,200,204,200,190,198,229,227,217,227,227,227,227,227,232,232,232,232,232,237,237,238,238,238,238,238,238,238,237,
      242,254,252,250,250,248,203,192,188,180,171,163,163,149,149,149,149,139,132,138,132,130,139,139,138,130,120,126,120,103,126,126,
      126,126,132,139,139,149,152,152,163,152,171,180,192,192,231,252,250,250,252,254,247,238,238,241,238,237,238,237,238,237,237,232,
      232,232,227,227,227,221,219,219,217,229,209,177,190,190,189,121,25,161,194,194,200,200,200,229,225,219,219,219,225,225,225,227,
      227,228,232,234,232,237,234,237,237,237,237,237,237,239,237,237,252,250,247,247,249,203,154,174,163,149,139,115,107,106,102,105,
      107,113,111,111,107,107,120,126,126,139,139,149,149,163,171,171,180,192,192,203,244,255,254,255,255,255,252,248,247,242,242,242,
      238,238,238,233,233,233,237,233,232,232,227,227,227,221,219,219,227,229,215,203,215,231,235,211,25,135,83,112,107,105,105,105,
      109,106,111,116,122,122,140,143,143,143,147,151,156,159,159,164,168,164,164,164,164,164,156,145,145,145,134,111,103,105,91,84,
      76,57,62,74,66,74,66,58,29,39,40,43,57,84,92,101,125,140,140,143,153,156,153,153,140,140,140,147,134,147,151,147,
      143,147,128,133,133,128,128,128,125,125,133,129,138,129,127,141,141,154,154,174,182,183,188,193,203,215,215,248,251,215,215,203,
      188,180,180,171,152,137,61,135,112,114,93,93,93,93,93,93,93,96,112,115,115,115,115,126,137,115,137,115,126,115,137,139,
      126,139,126,126,139,139,126,126,126,115,105,102,78,69,60,58,49,30,30,17,21,32,0,209,238,237,232,232,232,232,232,237,
      232,237,232,227,238,242,209,16,109,102,102,105,105,126,126,119,104,126,120,139,149,149,149,149,149,163,149,163,163,163,163,171,
      163,152,163,152,152,137,152,137,135,137,137,137,137,152,135,137,152,163,171,188,188,198,215,215,248,242,215,212,193,193,183,169,
      169,154,154,132,127,127,121,107,107,87,71,79,53,53,66,52,45,41,45,40,41,40,41,49,49,49,55,49,85,55,85,55,
      124,231,233,227,215,182,169,221,238,233,233,233,233,233,233,233,238,238,238,238,242,242,242,242,242,242,242,242,242,242,242,242,
      242,242,242,249,248,252,255,255,254,253,254,231,201,196,196,178,180,165,152,135,112,137,112,112,96,112,94,96,96,83,96,79,
      61,78,78,69,78,84,84,94,78,91,94,79,78,76,58,26,70,219,219,219,227,217,217,225,228,230,230,234,237,237,237,241,
      239,237,237,234,228,219,217,217,217,219,214,212,152,21,32,2,49,190,186,190,190,194,229,227,219,219,227,219,227,227,227,227,
      232,232,232,232,232,237,237,232,237,232,237,237,234,242,254,250,250,250,244,192,192,180,171,171,163,149,149,155,149,147,139,138,
      139,132,138,138,138,138,134,132,121,121,139,130,139,139,139,139,139,152,163,163,171,171,180,192,148,222,252,249,250,252,254,242,
      237,237,233,232,232,232,232,232,232,232,227,227,227,225,227,227,219,217,217,217,229,209,176,186,186,185,101,14,29,23,173,197,
      190,190,190,190,227,225,217,219,219,219,219,219,225,225,225,226,228,228,228,230,232,234,234,234,232,230,232,234,234,250,249,246,
      247,249,198,149,171,149,137,126,121,126,107,115,113,104,101,111,107,101,113,126,126,139,139,163,163,171,180,180,192,192,203,248,
      255,254,254,255,255,254,249,247,242,242,242,233,238,233,233,232,232,232,232,227,227,227,227,227,219,219,217,219,229,209,203,215,
      222,235,196,12,99,49,83,83,92,105,105,115,105,105,109,119,120,134,140,143,145,151,151,159,156,164,164,168,168,167,164,161,
      164,159,150,151,145,134,122,119,108,100,91,80,84,84,76,63,76,66,66,54,35,35,29,31,38,54,76,100,108,128,143,143,
      156,164,164,164,158,145,151,151,159,159,159,164,159,156,151,145,140,143,143,133,133,143,133,129,141,141,142,146,154,154,169,169,
      183,183,193,198,215,215,233,251,233,215,203,188,192,180,148,152,152,137,137,112,112,112,93,83,93,93,112,96,112,115,115,102,
      137,126,115,137,126,137,126,137,137,139,139,139,139,132,139,139,139,149,139,139,139,126,115,115,83,94,78,69,49,49,30,21,
      15,21,0,188,238,242,232,232,232,232,232,232,232,232,227,225,217,232,249,188,54,126,126,126,126,125,139,130,113,126,139,149,
      149,155,155,155,163,163,163,171,171,171,171,171,171,171,163,152,163,152,152,139,137,137,137,137,137,137,137,152,137,152,163,171,
      188,193,198,212,215,252,233,215,204,193,193,183,169,154,154,141,141,127,127,121,101,95,87,79,61,53,53,60,41,46,46,34,
      41,49,41,45,41,49,49,55,55,55,67,32,99,231,227,233,215,177,198,182,221,238,233,232,233,232,233,233,233,233,238,233,
      238,238,238,238,238,238,242,242,242,242,242,242,242,242,242,242,247,242,252,255,255,254,254,254,231,184,196,178,178,165,144,135,
      152,135,112,112,115,115,102,96,87,96,96,87,65,79,78,79,86,76,78,78,65,84,94,78,66,58,39,16,70,227,225,227,
      228,217,217,219,225,225,226,228,230,234,236,234,237,236,234,228,219,217,217,212,212,218,217,217,137,10,15,6,4,30,186,190,
      190,190,200,229,227,219,219,217,219,219,219,227,227,227,227,227,232,227,232,228,232,232,227,232,232,230,242,254,250,249,250,242,
      148,192,180,171,171,163,163,155,149,149,149,138,138,139,139,139,139,139,139,121,138,139,147,139,139,139,139,149,152,149,163,171,
      171,180,192,148,222,252,249,250,252,254,242,232,232,232,232,232,232,232,227,227,227,227,225,219,219,217,217,219,221,217,217,229,
      209,179,190,179,186,102,6,8,6,8,3,168,190,190,190,190,200,229,225,218,219,219,217,218,219,219,219,219,225,225,225,227,
      226,227,228,228,226,228,228,228,228,234,250,249,246,247,244,198,149,163,132,139,139,126,126,126,113,113,107,111,107,126,126,126,
      126,139,163,163,171,180,180,192,192,203,248,254,254,254,255,255,252,249,244,242,242,242,237,237,233,232,232,232,232,227,227,227,
      227,227,221,219,221,219,221,229,198,203,209,215,235,201,12,99,55,55,49,60,84,102,105,115,105,105,119,125,130,138,151,151,
      151,158,158,159,164,164,173,168,168,168,168,173,164,158,156,156,140,122,134,122,98,100,102,91,86,84,72,86,84,74,62,74,
      28,28,29,31,36,45,74,72,97,104,134,140,151,158,161,161,167,158,158,158,164,164,168,168,168,164,164,164,151,151,150,150,
      150,142,150,150,143,141,146,154,154,154,169,177,183,193,193,198,215,227,251,242,215,203,193,192,171,148,163,152,137,135,112,112,
      93,83,93,94,83,93,96,115,115,115,137,115,126,126,139,139,139,149,149,139,149,149,149,139,139,147,139,147,155,147,149,149,
      139,130,113,115,102,94,86,78,45,39,20,17,15,15,6,114,238,246,232,232,232,232,228,227,228,227,225,219,217,214,238,221,
      95,149,130,139,139,130,139,134,130,139,149,155,155,163,163,174,174,174,171,182,180,188,180,180,180,180,171,171,171,163,152,152,
      152,137,137,137,137,115,137,137,137,152,171,118,169,188,193,203,206,233,248,227,215,193,193,183,169,169,154,154,127,141,127,121,
      107,95,87,79,61,53,53,60,45,46,41,41,41,46,41,58,45,49,49,55,35,32,55,30,99,231,233,233,221,169,198,198,
      183,221,238,232,232,233,227,232,233,233,233,233,233,233,233,238,238,233,238,238,238,238,238,238,242,238,242,242,242,242,242,252,
      255,254,254,254,254,231,184,196,178,165,165,152,152,135,137,137,115,112,115,102,102,102,102,87,87,96,79,79,94,78,65,76,
      78,57,57,66,46,44,35,16,58,227,228,228,232,212,217,218,218,219,225,226,230,230,230,232,230,230,228,219,219,218,214,207,
      212,217,217,217,152,10,15,6,15,6,35,190,190,190,190,194,227,219,217,217,217,217,219,219,219,219,225,225,227,227,227,227,
      227,226,227,227,227,232,226,242,254,249,247,250,231,154,188,171,171,163,163,155,149,147,139,141,147,147,121,139,149,130,130,134,
      140,138,147,141,149,149,149,149,163,171,171,171,180,192,180,211,250,249,249,252,254,242,228,232,227,227,227,227,227,225,227,225,
      225,219,219,217,217,217,217,219,217,217,227,209,166,190,177,179,84,1,3,1,1,1,4,1,168,190,190,194,189,204,232,225,
      218,218,217,217,217,217,218,219,218,219,219,225,225,225,225,225,225,225,226,226,228,226,230,250,247,243,246,238,180,132,149,139,
      139,130,121,113,113,104,113,107,101,113,126,132,139,149,163,163,171,180,192,188,211,252,254,252,254,255,255,252,249,247,242,242,
      238,237,233,232,232,232,227,227,227,227,227,219,219,219,219,219,217,219,229,198,203,209,215,235,196,12,99,55,32,35,35,49,
      76,86,94,102,109,111,126,129,129,143,143,151,153,156,158,164,164,164,173,173,173,173,173,173,161,158,156,147,140,130,130,117,
      108,105,97,105,97,75,89,89,89,72,84,84,20,27,29,31,36,45,57,63,84,105,130,134,147,156,156,158,161,167,161,164,
      168,168,167,173,177,173,168,167,164,164,150,158,158,158,158,158,157,158,146,157,164,167,169,183,183,193,200,209,215,244,248,215,
      203,193,193,171,198,221,67,112,137,115,112,96,112,96,93,112,96,112,96,112,115,115,126,139,139,139,139,149,149,149,149,149,
      149,149,149,149,149,149,155,149,149,149,149,147,139,139,130,115,115,115,102,76,46,39,35,20,17,15,32,6,238,249,232,232,
      237,232,232,232,227,225,225,219,219,219,225,232,174,111,109,126,126,139,147,147,139,147,155,163,174,174,174,174,171,182,188,188,
      188,192,192,192,192,192,180,180,171,171,152,152,149,152,137,137,112,115,137,137,149,169,68,209,209,171,193,193,209,206,244,242,
      206,215,193,193,183,169,154,154,154,141,127,121,113,95,96,87,59,69,69,53,53,38,46,46,46,49,49,49,49,49,49,32,
      35,32,32,32,99,240,233,233,221,183,190,190,198,183,209,238,232,232,232,233,232,232,232,232,232,232,232,233,238,237,233,237,
      233,238,238,238,238,238,238,238,242,242,242,242,252,255,254,251,254,251,222,178,192,178,165,165,152,152,135,112,115,112,96,96,
      115,95,102,102,92,95,96,94,87,79,65,63,59,69,53,53,49,39,27,14,70,228,228,230,232,212,217,217,217,218,219,225,
      226,226,228,230,226,226,219,218,217,214,212,207,212,219,219,218,137,10,17,8,8,8,1,35,186,186,186,190,200,227,217,217,
      217,217,217,217,217,217,219,219,218,219,225,225,225,225,225,225,227,225,227,226,246,252,247,246,249,222,169,188,171,163,163,163,
      155,149,138,138,147,138,121,139,134,139,139,147,140,147,138,149,149,155,149,163,163,171,171,171,192,165,211,250,249,247,250,254,
      242,226,227,227,227,225,225,225,219,219,219,219,219,219,217,217,217,217,217,217,214,229,209,162,186,177,179,84,1,6,1,1,
      4,1,1,7,14,179,194,200,200,194,204,229,219,217,217,217,214,217,214,217,217,217,218,219,219,219,219,225,225,225,225,225,
      225,228,226,230,249,243,241,243,238,137,149,155,139,139,139,126,115,126,111,119,113,121,130,139,139,149,163,171,180,198,180,222,
      252,254,252,254,255,254,252,249,247,242,242,241,237,237,232,232,227,232,227,227,225,225,227,219,219,217,221,217,219,229,198,198,
      209,215,240,201,2,99,32,32,30,30,35,41,57,84,102,105,116,122,138,129,140,140,143,145,156,156,158,164,167,173,173,173,
      177,173,167,161,164,156,151,145,140,147,140,125,108,104,103,100,92,105,92,102,89,89,102,89,20,24,28,37,44,44,52,57,
      63,102,105,116,134,133,145,150,158,167,173,170,170,175,170,173,177,177,173,173,173,167,164,157,161,167,161,161,161,161,168,161,
      167,169,177,183,193,200,209,206,233,252,233,206,193,193,188,152,209,242,229,135,64,139,115,115,96,112,112,112,115,112,115,137,
      115,137,126,139,139,149,149,149,149,163,155,155,155,155,155,155,155,155,163,155,155,155,155,147,149,139,130,126,126,115,102,78,
      66,58,40,30,30,17,49,0,229,250,237,237,237,237,234,232,230,227,227,225,225,225,237,252,180,56,105,126,126,134,147,147,
      155,163,174,174,174,182,182,188,188,188,192,192,196,203,211,203,196,192,192,180,180,180,171,152,152,152,137,137,137,137,137,149,
      115,93,229,247,221,118,182,193,198,212,225,250,233,206,204,193,183,183,169,154,154,154,127,127,121,95,95,95,79,87,78,53,
      53,48,60,48,41,48,41,41,40,41,32,32,32,32,32,32,124,240,233,240,227,183,198,190,190,198,179,209,238,232,232,232,
      233,232,232,232,232,232,232,232,237,233,237,232,232,232,237,237,237,237,238,241,238,241,242,246,242,252,255,254,252,252,254,222,
      178,192,165,180,152,152,137,137,137,115,126,126,96,107,95,105,105,106,95,87,68,65,59,59,78,76,57,52,40,35,24,16,
      85,232,234,236,232,214,217,214,217,218,218,219,225,225,226,226,225,219,218,217,214,212,212,207,212,225,219,219,163,2,10,10,
      4,4,6,1,30,186,190,194,190,204,229,217,212,217,217,217,217,217,217,219,219,219,219,219,219,219,219,219,225,225,225,227,
      225,247,250,246,246,247,222,123,182,171,174,155,149,139,155,141,141,139,134,147,141,138,147,138,139,141,132,149,149,155,163,163,
      171,171,180,192,178,211,250,249,247,250,254,242,226,232,227,225,219,225,219,219,219,219,219,219,217,217,217,217,217,217,217,212,
      227,209,162,186,173,179,94,0,5,8,3,3,1,3,4,6,11,16,186,197,194,200,194,207,232,216,214,217,217,214,214,217,
      217,214,217,218,218,218,218,218,219,219,219,225,225,225,225,226,232,247,241,237,239,229,163,155,155,149,137,115,111,107,111,113,
      126,121,139,139,149,163,163,171,192,171,222,252,252,252,252,255,255,252,250,249,242,243,241,238,232,232,232,232,227,227,227,225,
      227,219,219,219,219,219,217,227,229,193,198,209,215,240,184,2,99,32,21,32,30,35,41,46,57,84,91,105,116,130,130,128,
      129,133,143,153,156,156,158,167,173,168,173,173,170,162,167,168,168,164,159,156,159,156,145,128,122,125,119,103,111,116,100,109,
      105,105,105,97,24,24,28,28,39,44,52,54,63,84,89,105,111,125,129,145,156,150,164,170,175,175,175,173,175,179,179,177,
      177,175,167,167,161,161,173,167,167,167,173,173,173,179,183,183,193,204,215,220,248,242,206,203,193,188,171,47,93,198,237,237,
      180,93,102,112,96,112,115,115,112,115,137,126,137,126,139,149,149,149,155,155,155,155,163,159,163,155,163,163,159,163,164,159,
      159,159,159,155,147,147,139,139,139,126,105,102,87,76,52,39,30,30,55,0,222,252,243,237,241,237,237,237,234,230,228,227,
      226,225,232,229,112,102,105,126,147,147,155,159,168,174,174,182,182,188,188,188,198,192,203,203,211,211,213,211,211,196,196,192,
      178,180,165,171,171,152,152,152,139,137,137,115,180,229,241,209,47,107,169,183,193,193,206,238,248,206,215,197,193,183,175,169,
      154,146,141,132,121,113,95,95,102,79,59,78,53,53,71,60,60,41,41,41,41,49,30,35,32,55,67,67,124,240,240,240,
      233,177,198,198,190,190,198,186,209,233,232,232,232,232,232,232,232,232,232,232,232,232,232,232,232,232,232,232,237,237,237,238,
      241,238,241,242,246,246,252,255,254,252,252,252,222,148,192,180,180,152,152,137,137,137,126,126,107,95,107,111,109,102,100,92,
      91,65,65,86,63,57,57,49,29,26,24,16,93,237,236,239,237,214,214,214,214,217,214,218,220,225,225,225,219,218,218,217,
      214,212,212,207,214,226,225,219,163,1,15,6,4,1,1,6,1,37,190,194,190,190,200,227,217,217,217,219,217,217,217,217,
      217,218,218,219,219,219,219,219,219,219,225,225,227,225,247,249,243,243,247,211,154,180,163,149,149,149,155,141,149,155,140,147,
      147,155,151,147,139,139,141,149,149,163,163,171,171,180,192,180,211,250,249,249,250,252,242,226,227,225,225,219,225,219,219,219,
      219,219,217,217,217,217,217,217,217,217,208,227,221,131,177,177,179,105,1,6,6,3,6,3,6,4,6,6,6,11,14,186,
      204,200,200,194,207,229,220,218,219,218,217,217,217,216,214,217,218,218,218,218,218,219,219,219,225,225,225,225,220,232,247,239,
      234,239,229,137,155,149,139,126,106,107,115,113,126,139,139,149,163,163,171,188,171,222,252,252,250,252,255,254,252,250,249,242,
      246,242,237,237,232,230,232,228,227,228,227,227,225,219,219,217,219,217,227,229,193,198,209,215,231,184,2,42,32,21,21,30,
      30,35,45,58,66,63,86,100,109,119,119,122,138,141,151,156,158,158,159,164,167,173,170,170,173,170,167,167,167,161,164,158,
      156,150,140,140,140,140,125,134,122,116,116,116,116,109,100,100,30,24,28,28,28,44,44,54,74,63,89,102,91,109,122,128,
      143,145,156,159,167,175,175,179,179,186,186,179,186,179,175,170,170,175,175,175,173,170,170,175,175,183,185,193,200,207,206,238,
      252,219,215,193,193,183,209,229,135,15,135,228,236,135,112,115,102,102,112,115,115,137,126,139,137,149,149,149,163,155,155,155,
      163,159,174,163,168,174,159,168,168,174,168,168,159,163,159,155,155,149,147,149,139,126,126,115,102,94,66,41,39,30,70,0,
      222,254,246,243,243,241,239,239,237,234,230,226,228,230,228,190,26,113,126,139,155,159,168,174,174,182,186,188,198,198,198,203,
      203,203,203,211,224,248,251,231,213,201,211,196,192,178,178,180,165,171,163,152,137,112,112,17,229,237,188,2,114,229,209,169,
      193,193,209,206,250,238,206,204,193,183,183,169,154,154,141,141,127,121,113,107,95,68,68,61,71,69,57,60,48,46,49,41,
      40,49,32,32,55,32,67,67,160,245,240,240,233,185,198,200,198,190,190,200,190,209,238,232,232,232,232,232,232,232,232,232,
      232,232,232,232,237,232,232,232,237,237,237,237,238,241,238,243,242,246,247,252,255,252,248,250,250,222,148,192,180,171,152,152,
      137,137,137,126,126,126,113,113,101,105,109,95,102,86,91,84,76,76,53,44,29,26,24,16,85,238,239,241,237,214,217,212,
      214,214,217,218,218,218,220,219,218,218,217,214,212,212,212,207,217,228,225,225,163,1,7,3,3,3,4,4,3,1,50,190,
      194,190,186,200,227,217,217,217,217,217,217,217,217,217,217,218,218,219,219,219,219,219,225,225,225,226,228,249,247,241,243,242,
      198,149,171,155,149,163,149,149,147,139,149,147,155,141,149,149,141,149,149,149,155,163,163,171,180,192,192,211,249,249,247,250,
      254,242,226,232,225,225,219,219,219,219,217,219,217,217,217,217,217,217,217,217,217,208,227,221,131,186,177,185,130,0,7,3,
      6,3,3,3,4,6,6,4,3,1,3,14,194,204,204,204,197,214,237,219,218,219,218,217,217,217,217,214,217,217,217,218,
      218,218,218,219,225,225,225,225,226,220,232,247,237,234,237,227,112,155,132,113,126,120,113,126,126,139,149,149,163,171,180,152,
      229,252,250,250,252,255,254,250,250,249,247,246,242,241,237,234,232,232,228,227,228,227,227,225,225,219,219,217,217,227,229,183,
      198,209,215,231,184,2,42,21,21,17,21,21,35,45,45,66,74,84,91,97,109,119,122,125,134,142,150,150,158,158,164,173,
      168,173,173,170,173,173,167,168,164,164,164,158,151,151,143,147,143,133,128,134,134,130,130,125,119,116,103,103,14,20,26,35,
      28,37,37,44,50,54,76,89,89,91,100,108,125,140,143,150,157,170,175,170,175,175,186,185,179,186,185,179,179,176,179,177,
      175,175,175,179,179,183,189,193,204,212,225,250,233,206,193,193,183,154,198,239,237,188,21,137,190,137,115,115,112,115,115,115,
      112,137,139,139,149,149,149,155,155,163,159,163,159,163,168,168,163,168,174,174,174,168,174,174,174,168,168,163,159,155,149,149,
      149,139,139,126,115,102,76,53,44,44,93,4,231,255,247,246,246,246,243,241,239,239,234,230,226,232,214,112,68,127,155,163,
      168,174,174,182,186,188,198,198,198,198,198,198,203,222,240,251,255,255,255,255,251,240,213,201,203,196,192,178,180,171,152,152,
      137,112,112,49,174,152,0,180,238,243,209,175,190,193,204,206,233,250,220,207,193,193,183,175,154,154,150,141,127,127,110,101,
      95,79,68,61,71,53,53,64,60,60,41,49,41,49,35,55,32,55,67,99,165,248,240,244,233,190,198,190,190,198,200,200,
      200,189,200,229,237,232,232,232,232,232,232,232,232,232,232,232,232,232,234,232,234,232,237,237,237,237,241,241,243,242,246,247,
      252,254,250,250,249,250,211,148,180,171,152,152,149,149,139,139,139,126,126,113,113,111,101,95,92,102,86,84,65,57,52,44,
      29,26,20,16,112,241,241,243,238,214,214,214,214,214,217,216,217,218,218,218,219,218,214,214,214,214,212,207,214,230,226,226,
      163,1,7,3,1,6,6,1,1,7,1,58,190,190,190,190,207,227,217,217,217,217,217,218,218,217,218,218,217,217,218,219,
      219,225,225,225,225,225,225,228,249,243,239,243,238,180,154,163,155,149,149,149,149,141,147,140,155,155,155,149,149,155,149,155,
      163,163,171,180,192,180,211,249,249,249,250,254,246,226,227,225,225,219,225,219,219,218,219,217,217,217,217,217,217,217,217,217,
      208,227,221,146,186,177,185,147,1,7,6,3,6,3,3,6,6,3,3,1,3,1,3,6,36,200,207,204,207,204,217,237,
      219,217,217,218,217,214,214,218,218,217,218,218,219,218,220,219,220,225,225,225,226,226,220,232,243,234,230,234,221,48,121,132,
      121,121,113,126,137,139,149,149,163,174,118,231,250,249,249,252,255,254,250,250,249,247,246,243,241,237,237,237,234,232,228,230,
      232,228,227,225,225,225,225,218,232,229,183,198,198,215,222,160,2,42,21,21,10,21,17,20,40,45,52,52,57,86,97,103,
      116,120,125,125,140,145,150,157,158,164,167,167,173,177,173,170,173,177,173,167,167,167,167,158,158,156,156,151,145,143,147,143,
      140,140,138,125,134,120,111,119,17,20,24,35,35,28,28,31,37,44,54,74,84,89,80,92,103,116,125,140,151,158,167,162,
      170,170,177,179,185,179,176,185,185,179,179,179,185,179,175,179,185,189,193,197,212,206,242,249,206,209,193,183,169,163,112,171,
      227,239,217,135,64,115,112,112,102,115,115,115,137,126,139,139,149,149,155,163,168,163,164,168,174,174,174,174,174,174,174,174,
      174,182,182,174,174,174,174,174,174,168,159,155,147,149,149,139,130,115,102,83,66,58,112,3,244,254,237,247,249,247,247,247,
      246,243,241,237,237,234,185,26,101,130,155,174,182,182,190,190,190,183,193,198,209,222,231,244,251,255,255,251,250,248,244,250,
      254,255,253,231,201,201,196,196,178,180,165,152,152,137,137,139,126,107,221,243,237,188,82,154,169,183,193,209,206,249,238,206,
      204,193,183,179,169,154,154,146,141,127,121,113,107,95,96,68,61,59,71,60,60,48,46,49,49,49,49,32,55,67,67,99,
      160,245,248,248,240,191,198,200,200,200,200,200,200,200,200,200,229,237,232,232,232,232,232,232,228,232,232,232,232,232,237,237,
      237,236,237,237,237,241,241,241,243,246,246,247,247,252,254,250,249,249,249,222,118,180,171,152,152,152,149,139,132,139,132,130,
      126,126,111,106,100,102,86,86,78,54,58,40,29,26,28,16,114,242,243,246,241,214,217,214,214,216,217,216,218,218,219,218,
      218,218,217,217,217,212,212,204,212,230,228,228,163,1,7,3,6,3,3,1,1,3,3,1,60,189,194,194,190,212,232,217,
      217,218,218,218,218,218,218,219,218,218,219,219,219,225,225,225,226,226,226,225,228,247,241,239,241,238,149,154,163,155,163,155,
      149,132,132,138,141,149,151,155,159,163,155,163,171,171,180,192,188,211,248,249,249,250,254,247,230,232,226,227,225,219,219,219,
      219,219,217,218,217,218,217,218,217,217,218,208,227,221,131,186,177,186,147,1,7,3,6,6,6,3,3,7,7,6,6,6,
      3,1,1,3,11,56,204,207,207,207,204,219,237,218,218,218,218,218,218,218,218,218,218,218,218,219,219,220,225,225,226,226,
      225,226,228,220,232,243,228,228,232,217,41,141,139,130,126,126,139,149,149,163,155,112,238,250,249,249,252,254,254,250,250,249,
      247,246,243,243,241,239,237,237,234,234,232,232,228,228,227,227,225,227,219,232,229,183,198,198,215,222,160,2,42,21,10,17,
      17,21,20,30,44,45,58,66,84,91,105,97,111,119,125,134,147,145,150,156,158,167,173,173,173,173,170,170,173,173,173,173,
      167,167,164,164,164,167,164,156,153,151,151,145,145,140,140,140,134,120,119,120,15,17,20,20,30,24,28,37,37,39,44,50,
      52,63,65,80,89,97,108,125,128,143,142,164,161,161,170,170,177,179,179,181,185,185,185,181,179,185,179,185,185,189,197,204,
      214,226,252,232,206,193,193,169,188,237,209,5,30,212,230,182,112,126,137,115,115,115,115,115,137,137,139,149,163,163,163,163,
      174,174,174,174,174,174,174,174,177,182,182,177,177,182,182,177,182,182,182,182,174,174,168,159,159,159,155,155,149,137,126,76,
      70,49,85,0,244,250,218,232,247,250,250,250,249,249,246,243,246,218,155,95,134,149,145,131,136,136,176,200,221,229,244,252,
      254,255,255,255,254,250,247,242,242,242,242,242,233,242,251,255,245,213,213,211,196,178,180,152,152,137,139,139,149,152,238,221,
      96,25,198,238,198,154,183,193,206,232,250,220,207,197,193,183,175,169,157,154,131,127,127,127,107,95,101,87,61,79,61,60,
      64,48,60,49,58,49,55,49,55,67,99,124,160,251,245,248,240,194,200,198,200,200,200,200,200,200,200,204,200,229,237,232,
      232,232,232,232,232,234,232,234,237,237,237,237,237,237,237,239,237,239,241,243,243,243,246,246,247,249,252,254,249,249,247,249,
      222,118,180,163,163,163,149,139,139,139,139,132,121,130,126,109,126,105,87,86,84,57,46,39,35,35,26,23,135,247,246,247,
      242,214,218,217,217,216,218,218,218,218,218,219,218,218,217,217,214,212,212,204,212,230,228,228,174,0,10,6,3,3,4,4,
      4,1,1,6,1,54,190,194,200,190,212,232,218,217,218,219,218,219,219,218,219,219,219,219,225,219,225,225,226,226,226,228,
      226,232,247,239,237,239,229,118,168,163,155,149,139,139,139,139,149,141,155,155,163,163,163,163,171,171,192,192,211,249,249,249,
      249,254,249,234,232,228,227,225,225,219,219,219,219,218,218,218,218,218,218,217,217,218,214,227,221,146,177,177,179,143,1,6,
      6,6,3,6,7,5,7,8,8,7,3,7,4,3,6,6,7,8,89,204,207,207,204,194,217,234,219,219,219,219,219,218,
      218,219,219,219,219,220,219,225,225,225,226,226,228,228,226,228,226,237,241,226,228,232,209,110,141,132,139,137,139,149,163,141,
      135,238,249,246,247,252,255,254,250,250,250,249,247,246,246,243,241,239,237,237,237,237,234,230,230,228,228,227,228,225,237,221,
      183,198,200,215,231,160,2,42,10,21,21,10,17,17,30,35,40,52,66,76,78,81,92,92,109,116,130,140,147,147,153,161,
      158,164,173,173,173,167,173,173,175,175,170,167,170,175,173,173,173,167,164,156,156,156,158,156,145,151,153,141,129,125,120,104,
      15,15,17,19,16,19,30,35,37,37,31,44,50,43,54,63,72,102,97,103,116,122,123,145,150,156,158,162,167,175,179,179,
      185,185,185,185,185,185,189,189,189,194,197,207,206,243,249,206,207,193,183,169,174,221,239,221,70,2,112,112,115,112,115,115,
      115,137,115,137,137,137,149,149,163,163,163,174,163,174,174,174,174,182,182,182,182,182,182,182,182,186,186,186,190,182,190,182,
      186,182,174,174,174,174,174,163,159,149,115,102,70,49,18,144,252,238,212,219,227,247,252,252,250,249,247,247,237,172,0,2,
      25,154,198,221,231,244,252,254,254,255,255,255,254,254,252,250,249,249,247,242,242,238,238,233,233,233,233,244,255,253,231,213,
      211,192,178,171,152,152,137,137,115,112,107,26,8,209,241,232,182,169,183,200,207,206,249,238,206,204,193,185,183,170,154,157,
      146,141,127,132,121,107,101,95,87,68,61,71,69,59,60,49,49,49,55,55,55,67,99,124,160,251,251,251,244,197,209,200,
      200,200,200,200,200,204,204,204,207,200,229,237,232,237,234,232,232,232,234,237,237,237,237,237,237,237,239,239,239,241,241,243,
      243,246,246,246,247,249,249,252,254,249,247,246,249,222,118,180,171,163,163,149,149,141,138,139,139,130,130,113,109,97,87,84,
      78,53,45,40,40,35,30,36,152,247,247,249,243,216,219,218,218,218,220,220,219,218,220,219,218,218,218,216,214,212,212,207,
      214,230,226,228,163,1,11,7,6,6,3,4,4,3,4,4,6,1,89,194,200,200,190,212,234,219,218,219,218,219,219,219,
      219,219,219,225,225,225,225,225,225,228,228,228,228,226,237,247,237,237,237,221,118,168,149,149,149,132,132,141,141,149,159,163,
      163,163,171,171,171,192,180,203,248,250,247,249,254,249,234,234,232,228,225,225,225,225,225,219,218,219,218,218,219,218,217,217,
      218,208,227,221,150,186,177,185,145,1,6,6,3,6,6,6,8,13,11,11,11,11,8,5,3,6,3,3,3,7,7,116,
      207,214,207,204,200,221,234,219,219,225,219,219,219,220,225,220,219,219,220,225,226,226,226,226,228,228,228,228,230,226,237,238,
      225,226,232,209,68,149,139,126,139,163,155,152,238,247,243,246,250,254,252,250,250,250,250,249,249,246,243,241,241,239,241,239,
      237,236,234,237,234,228,228,228,226,238,229,183,198,198,215,222,160,2,32,21,21,21,15,17,20,26,35,39,40,52,66,69,
      86,92,92,101,119,119,147,147,143,153,159,164,164,167,167,164,168,175,177,177,177,170,170,170,179,175,175,170,173,173,167,161,
      164,164,164,158,150,156,153,145,133,117,117,110,13,15,17,18,14,18,30,30,27,26,35,39,44,36,54,74,63,56,80,97,
      97,108,117,133,145,145,156,157,161,170,175,170,176,179,185,181,189,189,187,191,194,197,202,206,223,250,232,206,193,193,172,169,
      154,118,200,237,230,163,49,96,83,96,112,96,115,126,137,137,137,152,152,163,152,171,163,174,171,174,174,182,182,182,182,182,
      182,182,186,186,188,190,190,188,190,198,190,188,190,182,182,182,182,182,174,174,174,155,149,126,115,112,16,211,249,209,212,209,
      212,219,246,252,250,249,249,247,212,198,211,229,244,249,252,254,254,252,252,252,250,250,252,252,252,252,250,249,247,247,242,243,
      238,237,237,237,232,232,238,242,242,254,255,240,201,196,178,171,152,152,137,137,137,139,126,152,229,239,212,49,127,168,177,193,
      193,206,232,250,220,206,193,191,183,166,169,161,154,141,141,127,110,107,107,107,87,87,95,79,71,60,60,60,49,49,55,55,
      55,67,124,160,184,251,253,251,244,204,209,200,200,200,200,204,204,204,207,209,207,207,207,227,237,232,237,234,234,232,234,232,
      237,237,237,237,236,237,237,241,241,241,241,243,243,246,247,247,247,247,249,249,252,254,247,247,247,247,222,118,188,163,163,149,
      149,147,147,138,139,132,121,126,119,109,92,102,76,53,45,44,40,35,35,43,152,250,249,250,247,218,219,220,218,219,219,219,
      220,219,220,218,218,218,218,217,214,212,212,207,212,228,226,226,163,1,11,7,7,6,7,3,3,4,1,4,4,7,1,109,
      200,200,200,190,217,232,218,219,219,225,225,225,225,225,225,225,225,225,225,225,225,226,228,230,228,230,228,241,247,234,234,237,
      209,95,155,149,141,139,141,155,155,155,159,155,163,163,171,171,188,180,196,249,250,249,249,254,250,237,237,236,234,228,228,227,
      226,225,219,218,219,219,218,219,218,218,217,218,214,227,221,161,177,177,185,151,4,7,6,7,7,7,8,11,13,14,13,15,
      15,13,8,8,7,3,3,3,3,4,7,5,108,207,207,204,204,197,225,237,225,225,225,225,225,219,225,225,225,225,225,226,
      226,226,226,226,228,230,230,228,228,230,230,241,237,219,225,227,209,61,132,139,163,149,188,242,247,243,246,250,254,250,250,250,
      250,249,249,249,247,246,243,241,243,241,241,239,239,237,237,236,232,230,232,228,241,229,175,198,200,215,222,160,2,42,10,21,
      21,15,21,20,20,26,39,44,52,66,66,76,92,92,106,116,119,134,140,151,151,159,164,168,164,167,167,167,173,177,175,177,
      175,175,175,179,179,179,179,175,175,173,173,173,167,173,167,158,158,156,150,145,140,128,117,98,10,13,15,15,18,15,17,30,
      30,30,27,37,44,44,50,57,51,62,65,77,81,103,117,117,128,133,150,142,157,161,162,170,175,176,179,185,189,189,194,194,
      197,202,207,206,241,249,210,207,193,187,169,154,150,153,61,152,217,174,70,115,96,96,96,112,112,137,137,137,152,152,152,171,
      171,171,171,171,171,171,182,182,182,182,188,188,190,193,198,198,190,198,198,198,198,198,198,198,198,190,190,190,182,190,182,182,
      174,174,163,163,163,163,28,238,229,187,200,187,187,197,218,247,254,254,254,252,249,249,249,249,246,242,237,236,239,241,243,247,
      249,249,250,252,250,250,250,250,249,247,243,241,237,237,237,237,232,232,232,238,242,242,252,255,231,178,178,165,152,152,137,137,
      115,137,126,174,227,198,64,154,154,154,169,179,193,200,206,249,237,206,204,193,185,179,170,167,154,150,127,127,126,113,104,107,
      92,106,95,79,61,64,83,49,49,55,49,55,55,99,124,160,184,251,253,253,244,202,209,200,204,204,204,209,204,207,207,207,
      212,212,212,207,227,234,232,237,234,237,237,236,237,237,237,237,237,237,239,241,243,243,243,243,246,246,247,246,247,247,247,249,
      249,252,252,247,247,246,247,222,154,171,163,149,149,149,139,138,147,147,130,120,139,115,106,102,79,76,53,40,34,40,40,51,
      152,250,250,252,247,220,225,219,225,225,220,225,220,225,220,220,219,218,217,214,217,214,212,207,217,226,226,226,163,1,11,6,
      8,7,7,7,3,3,3,3,1,6,7,1,147,194,194,200,189,219,234,218,219,225,225,225,225,225,225,226,226,225,226,226,
      226,228,228,230,230,234,234,228,243,246,230,234,236,209,33,153,141,149,149,155,155,151,155,163,163,171,171,192,180,192,244,249,
      249,250,254,252,241,239,237,234,230,230,228,226,225,219,225,219,219,219,219,219,218,218,218,208,227,221,170,186,179,185,156,1,
      7,6,7,10,11,15,13,13,17,14,14,14,14,13,11,11,5,7,6,4,4,6,1,11,11,108,204,204,204,207,204,227,
      239,226,226,226,226,226,226,225,226,226,226,226,226,226,228,228,228,230,230,230,230,230,230,230,243,237,225,225,227,200,34,139,
      48,188,242,246,246,246,250,254,250,250,250,249,249,249,249,247,247,246,246,246,246,243,241,241,241,239,237,234,234,234,230,241,
      221,183,200,200,215,222,124,2,32,10,21,21,17,21,20,20,26,35,34,46,58,74,63,84,91,101,103,119,130,147,143,151,
      158,161,164,167,167,167,173,177,179,177,179,177,179,185,176,179,185,185,179,176,179,177,175,173,175,170,167,164,158,156,156,145,
      129,123,125,117,8,15,15,15,13,18,17,17,18,30,30,27,28,37,31,38,50,54,57,56,65,91,103,103,108,125,133,142,
      145,157,161,170,175,175,179,189,185,187,191,194,197,205,208,223,250,237,206,204,191,183,170,154,141,113,121,87,26,93,115,112,
      112,115,115,115,112,135,137,152,152,152,171,165,171,171,171,171,180,180,188,188,188,188,188,188,198,198,198,198,198,198,198,198,
      198,198,198,198,198,198,198,198,198,198,198,198,188,182,159,131,82,12,180,238,207,209,221,238,242,244,250,252,252,249,242,238,
      232,227,226,226,228,230,236,237,241,243,246,246,247,249,249,250,250,252,250,250,249,249,247,246,243,238,237,237,232,232,232,232,
      237,238,238,248,255,213,192,192,165,152,132,115,115,96,107,115,79,95,149,132,141,153,168,177,183,193,199,237,249,206,208,193,
      189,183,175,169,161,154,141,141,132,121,110,107,101,107,95,87,96,71,48,64,70,70,55,55,67,99,124,160,201,251,253,255,
      244,202,209,207,200,204,207,207,207,209,212,212,212,214,214,214,212,227,237,237,237,237,237,237,237,239,239,239,237,239,239,239,
      243,246,246,243,246,246,247,247,247,249,247,249,247,249,252,252,246,246,246,246,221,112,174,163,149,149,155,149,149,147,130,125,
      130,113,106,92,102,87,59,46,46,49,58,86,152,252,252,252,247,220,226,226,226,225,225,225,225,225,225,225,219,218,218,217,
      214,214,214,212,214,226,225,226,163,1,11,5,5,11,11,7,5,3,7,6,3,3,6,11,1,147,194,194,200,194,227,234,
      220,226,226,226,226,225,225,226,226,226,226,228,228,228,230,234,230,230,234,234,234,246,243,230,234,232,200,110,159,149,163,155,
      149,139,149,163,163,171,188,188,203,242,249,247,250,254,252,246,243,239,237,234,234,228,228,226,225,225,225,225,225,225,219,219,
      218,219,214,227,229,166,186,177,185,164,1,7,8,7,8,11,15,18,13,14,14,14,14,16,14,13,5,13,8,8,3,7,
      6,3,3,3,7,11,122,204,204,207,207,205,229,236,228,228,228,228,228,228,226,226,226,226,228,228,228,230,230,230,230,230,
      234,234,234,236,234,243,237,218,219,219,198,12,188,241,241,241,246,250,254,250,249,250,249,247,249,249,249,247,247,247,247,247,
      246,243,243,243,241,239,239,236,234,234,243,221,183,209,200,215,231,124,2,42,10,21,10,17,21,20,26,26,29,40,45,60,
      57,86,105,105,105,111,119,125,143,145,153,164,168,164,164,167,167,175,177,186,175,179,179,185,185,185,185,189,185,179,185,185,
      179,179,175,173,175,173,167,167,164,157,153,140,129,120,104,103,10,8,8,8,11,13,13,17,18,17,18,16,22,24,28,31,
      31,44,43,43,63,56,75,103,108,110,128,133,145,158,157,157,173,175,176,181,185,189,191,197,202,208,206,239,250,210,207,197,
      183,166,154,141,127,113,107,107,106,102,102,96,96,115,115,112,115,137,152,152,152,165,165,180,180,180,180,180,188,188,188,188,
      188,198,198,198,198,198,198,209,209,209,209,209,209,209,209,209,209,209,209,198,198,193,183,183,183,188,209,222,231,244,252,250,
      249,249,249,244,242,238,227,226,226,220,220,220,225,226,226,228,228,234,234,237,239,241,243,243,247,247,249,250,250,250,250,252,
      250,250,249,249,246,243,239,237,232,232,227,232,232,232,237,233,251,251,184,180,180,152,137,115,107,96,96,107,115,121,113,113,
      127,132,154,169,183,193,204,206,250,234,206,202,193,185,175,170,154,146,141,141,138,138,132,121,121,101,107,102,96,71,64,83,
      49,70,55,55,85,99,124,160,201,251,255,253,248,202,209,207,209,204,207,207,212,212,212,212,217,217,217,217,218,214,225,236,
      236,237,236,239,239,239,241,241,241,239,241,241,241,246,247,246,246,246,247,247,247,249,249,249,247,249,249,252,252,243,243,241,
      243,221,47,174,163,163,159,155,155,155,134,130,121,113,100,106,92,77,61,53,46,40,60,84,152,252,250,252,249,226,230,228,
      228,226,226,226,226,226,225,225,219,218,218,218,217,217,214,212,217,225,218,225,149,1,13,11,13,13,13,11,11,8,5,6,
      6,6,3,3,8,4,159,194,200,200,194,227,236,225,228,228,228,228,226,226,226,228,228,228,230,230,234,234,234,236,236,236,
      236,236,247,241,230,234,232,188,141,168,155,163,149,149,155,163,163,180,180,192,242,249,249,250,254,252,246,243,241,239,237,237,
      234,230,228,228,228,226,226,225,225,225,219,219,219,216,227,229,166,185,186,189,167,4,7,6,7,11,11,13,18,17,19,16,
      20,20,22,24,17,17,14,14,13,13,8,8,7,3,6,3,4,7,5,147,207,207,212,212,208,232,239,226,230,228,228,228,
      228,228,228,228,228,228,230,230,230,230,234,234,234,234,234,236,236,234,241,232,218,219,217,209,243,243,243,246,252,252,247,249,
      249,247,247,249,250,249,249,247,249,249,249,247,246,246,246,243,241,239,239,236,236,247,221,181,200,200,215,222,124,2,21,10,
      21,10,21,21,30,24,29,26,40,34,46,66,76,89,97,109,126,116,122,133,153,158,161,164,167,168,173,175,179,179,186,179,
      179,186,185,185,189,189,194,189,189,189,189,185,179,175,175,175,175,170,167,167,158,150,153,140,125,119,109,103,8,6,10,11,
      11,15,15,14,15,17,14,22,22,22,24,28,29,36,36,43,51,56,56,88,108,108,117,123,133,150,146,157,162,170,175,176,
      185,189,191,197,205,214,210,249,241,206,202,187,176,169,146,141,127,115,113,106,87,96,96,96,96,115,115,137,137,152,152,165,
      180,180,178,192,178,192,192,192,192,192,192,198,198,198,198,203,209,209,209,209,215,215,221,215,221,215,221,215,215,209,209,215,
      221,229,240,244,252,254,254,254,252,250,242,238,232,227,214,216,216,216,219,225,226,227,225,225,225,226,227,228,228,228,234,236,
      237,239,243,246,247,250,250,252,252,252,252,252,252,252,252,250,249,246,243,239,237,237,232,232,237,237,237,238,243,251,213,149,
      165,137,137,115,107,101,95,95,107,95,101,95,121,127,141,158,175,183,200,206,241,247,206,205,195,183,179,166,154,154,146,141,
      141,151,138,127,121,107,107,106,87,79,83,64,70,64,55,55,67,99,124,184,201,251,255,255,244,205,209,207,207,207,207,207,
      212,212,214,217,217,217,217,219,219,219,217,225,236,239,239,239,239,239,241,241,241,243,241,243,243,243,246,249,249,246,247,247,
      247,247,247,249,247,247,247,247,250,250,246,243,241,243,221,41,163,155,159,155,155,151,147,138,130,120,113,111,91,56,59,48,
      41,29,49,88,171,252,252,250,249,228,230,228,228,228,228,228,226,226,225,225,225,225,218,218,217,217,214,214,219,225,218,219,
      149,1,14,13,14,14,14,14,13,8,11,8,6,6,3,6,6,13,5,173,197,200,204,194,227,236,226,228,228,228,228,228,
      228,228,230,230,230,230,234,234,236,236,236,239,239,239,241,249,237,226,228,227,182,163,168,159,163,163,169,171,171,171,171,242,
      247,247,250,254,254,249,246,246,243,239,239,236,234,230,230,228,226,228,226,226,225,225,225,225,216,232,229,166,190,190,194,175,
      6,6,8,7,8,13,18,14,16,22,24,24,27,29,29,28,24,16,19,19,18,13,11,5,5,7,6,3,3,4,11,11,
      170,214,214,214,214,212,237,239,228,230,230,230,230,230,230,230,230,230,230,234,234,234,234,236,236,236,236,236,236,239,236,243,
      227,214,214,237,246,243,247,252,250,246,247,246,246,247,249,250,249,249,247,249,250,249,247,247,247,246,246,243,241,241,241,241,
      247,221,187,209,200,217,222,42,2,21,10,10,21,17,17,17,20,26,26,34,41,45,60,69,84,97,103,109,122,134,140,151,
      156,164,164,167,173,175,177,179,179,185,185,185,185,189,189,189,189,194,194,189,189,194,189,185,179,179,176,179,175,162,167,161,
      158,153,143,133,125,110,111,103,8,8,15,15,8,8,18,14,14,15,15,14,18,19,22,27,28,28,31,50,43,43,51,80,
      108,116,108,117,128,133,145,146,157,162,175,176,181,187,191,197,205,216,230,250,223,205,197,181,166,154,146,127,121,111,111,106,
      102,94,96,102,115,115,115,115,137,152,171,192,148,178,196,196,196,196,192,192,192,192,203,203,203,203,209,215,215,215,215,215,
      221,222,233,233,233,240,242,244,248,252,252,254,255,254,254,254,252,249,246,241,230,228,226,226,225,225,225,225,225,225,225,225,
      219,225,219,225,225,226,228,228,230,234,234,236,236,239,241,246,249,252,252,254,254,254,254,252,252,250,249,247,242,242,229,229,
      227,221,221,227,229,233,238,242,244,248,240,118,114,115,112,107,95,96,96,106,102,95,95,107,101,127,141,154,168,179,193,202,
      220,250,223,206,193,191,181,175,166,154,146,150,141,143,141,129,121,113,107,107,106,79,71,83,93,70,55,85,67,99,124,160,
      201,251,255,255,248,208,212,212,207,212,207,212,212,217,217,217,217,218,218,219,219,225,226,225,228,237,241,239,239,239,241,241,
      241,243,243,246,246,246,247,247,250,250,249,249,249,247,247,247,247,246,246,246,246,249,250,243,241,237,241,221,64,163,155,155,
      155,155,147,138,127,121,120,107,87,75,51,34,45,40,46,77,171,252,250,250,249,228,230,230,228,228,230,228,228,228,226,226,
      225,220,219,218,217,217,217,214,219,219,216,218,149,3,18,15,13,18,14,18,15,18,13,13,3,6,3,6,6,5,8,3,
      177,204,197,200,197,229,236,226,228,230,230,230,230,230,230,234,234,234,236,236,236,236,239,239,239,241,239,243,249,236,226,230,
      227,163,154,169,168,169,171,188,182,171,238,246,246,249,254,254,250,249,247,246,243,241,239,237,236,234,230,230,230,230,228,226,
      226,226,226,220,230,229,175,186,190,194,179,6,3,8,3,8,15,14,16,16,22,28,28,28,39,44,44,31,29,28,24,24,
      14,14,13,5,5,5,7,3,3,3,3,11,11,186,217,214,214,212,214,238,239,230,234,234,234,234,230,230,230,230,234,234,
      234,234,236,236,236,239,239,239,239,239,239,239,246,227,208,232,243,247,252,252,246,246,246,246,246,247,249,249,247,247,250,250,
      249,249,249,249,249,247,246,243,243,241,243,247,221,189,209,204,215,215,9,2,32,10,17,17,10,21,17,30,26,35,29,34,
      46,53,76,84,97,101,119,130,140,143,151,159,164,167,167,177,177,175,179,185,190,189,189,189,189,194,194,194,194,194,194,194,
      194,189,189,179,179,179,176,175,170,167,162,164,150,145,133,128,122,104,103,100,10,10,15,10,8,8,15,17,15,15,13,13,
      15,14,19,22,24,31,31,36,36,43,51,72,88,90,108,117,117,128,133,145,146,157,162,172,179,181,191,202,205,210,243,246,
      210,202,191,176,154,157,141,127,113,106,105,87,102,96,96,96,115,115,137,137,152,171,152,231,244,222,213,213,201,201,203,196,
      203,203,203,203,203,203,215,213,222,231,240,244,248,248,251,254,254,255,255,255,255,255,255,254,252,249,247,243,241,239,237,237,
      237,232,232,228,228,225,225,225,219,219,225,219,225,219,225,225,225,225,226,230,234,237,241,241,241,243,247,247,247,247,247,247,
      246,246,243,239,232,225,214,204,189,176,172,166,161,162,154,169,192,203,213,224,231,235,240,196,51,112,96,79,87,96,87,95,
      87,95,95,105,107,121,127,151,161,175,189,200,206,247,239,206,202,191,185,179,166,162,154,146,141,141,133,127,132,121,110,121,
      107,95,96,83,83,85,49,55,85,99,124,184,201,251,255,253,248,208,212,212,212,212,214,212,214,214,217,218,218,219,219,225,
      219,225,228,230,228,230,239,239,239,239,241,243,241,246,246,247,247,247,247,249,247,250,250,249,249,249,247,246,246,246,246,243,
      243,243,247,250,241,239,239,241,221,107,174,159,159,155,149,139,130,121,113,95,100,77,59,53,46,34,41,51,152,249,247,249,
      249,234,236,230,234,230,234,230,228,230,228,226,226,225,219,219,218,218,218,218,225,219,214,217,137,5,19,18,14,19,19,19,
      18,14,14,5,13,8,6,6,3,6,7,5,3,186,204,197,200,204,237,237,228,230,230,230,234,236,234,234,236,236,236,239,
      236,239,239,241,241,241,243,241,246,250,234,234,236,219,112,154,159,163,182,188,188,238,247,247,249,254,254,250,250,247,246,246,
      246,241,241,239,236,234,236,234,234,230,230,228,226,228,220,234,229,173,177,186,189,185,6,6,11,3,8,13,14,22,22,16,
      29,31,31,45,50,43,52,50,43,36,29,27,20,14,14,13,15,11,5,3,7,3,7,3,14,16,190,216,212,214,212,214,
      241,239,234,236,236,236,236,236,236,234,236,234,234,236,236,239,239,239,239,241,241,241,241,239,241,247,227,232,246,252,250,243,
      246,246,246,246,247,249,249,247,247,249,249,249,249,250,250,249,249,247,246,246,243,246,247,209,189,204,204,215,215,42,10,21,
      21,10,15,17,17,20,24,28,40,40,40,46,53,63,81,91,92,111,120,134,143,151,156,164,168,177,175,179,179,186,185,189,
      189,190,194,194,194,194,194,197,202,202,197,197,194,189,189,185,185,179,179,170,166,161,161,158,150,145,129,110,110,103,81,81,
      8,8,8,8,8,15,15,14,18,15,15,14,15,17,14,16,20,27,28,36,36,38,62,72,56,88,104,108,117,123,133,142,
      142,157,162,170,176,187,191,202,208,223,249,234,199,197,187,172,154,142,123,104,95,95,105,86,87,79,96,106,115,115,137,152,
      149,171,180,196,245,255,251,248,240,231,224,222,213,231,231,231,240,244,248,251,254,255,255,255,255,255,255,255,255,255,255,254,
      254,252,252,252,250,249,247,246,243,239,237,237,234,232,230,228,226,225,225,219,225,219,225,225,219,219,226,230,234,234,232,237,
      238,238,238,229,221,221,212,207,207,205,208,212,212,209,209,200,186,174,112,70,30,9,9,10,10,10,15,15,21,32,85,99,
      144,124,99,93,96,96,79,79,79,79,87,87,77,87,95,106,107,110,127,141,154,170,183,197,199,237,249,210,202,197,187,176,
      169,162,157,154,153,153,145,141,127,121,121,110,107,106,102,79,83,64,85,85,85,99,124,160,201,251,254,255,248,216,217,212,
      212,212,214,217,217,217,218,218,219,225,225,225,226,226,228,230,230,230,234,239,243,239,243,246,246,246,247,247,249,249,250,249,
      249,249,249,249,249,249,247,246,246,246,243,243,241,241,241,247,250,239,237,237,239,221,149,168,159,155,147,130,126,119,101,101,
      95,87,79,48,46,41,40,34,144,247,243,247,249,236,236,234,234,234,234,234,230,230,228,228,228,226,225,225,218,219,219,218,
      225,219,214,214,115,5,22,18,19,16,16,22,22,19,16,14,13,11,8,7,3,3,6,3,6,8,185,197,197,204,204,238,
      241,230,236,236,236,236,236,236,236,239,239,239,239,239,239,241,243,243,243,246,243,247,250,241,239,236,217,112,163,163,171,169,
      238,247,247,250,254,254,252,250,249,249,247,246,243,246,243,239,239,239,236,236,236,230,230,230,230,226,236,238,173,177,186,185,
      179,10,6,8,3,5,13,17,16,27,28,31,44,50,50,53,54,57,66,54,54,36,31,29,20,16,14,17,14,13,5,5,
      5,7,7,7,3,14,18,190,214,214,214,208,214,243,241,236,239,236,236,236,236,236,236,236,239,239,239,239,241,241,241,241,
      241,241,243,241,241,243,246,242,250,247,239,241,243,243,246,247,247,247,247,247,247,247,249,250,250,250,250,249,249,249,249,246,
      247,249,209,194,209,204,221,215,9,10,21,21,10,17,17,17,17,30,35,35,45,45,52,54,57,86,89,92,104,122,133,133,
      145,156,156,168,173,177,177,186,190,189,189,194,194,197,197,197,197,197,202,202,204,202,197,194,191,189,185,189,179,179,175,162,
      158,153,156,151,143,129,110,119,103,88,91,84,10,15,8,15,13,8,18,15,14,17,15,13,17,14,18,16,20,16,26,31,
      31,36,50,51,72,80,88,98,117,123,123,142,146,157,162,172,176,187,194,202,206,234,249,210,205,195,181,166,146,133,110,101,
      100,97,92,92,87,87,95,107,115,137,139,137,137,152,180,180,201,245,251,251,254,255,255,255,255,255,255,255,255,255,255,254,
      252,252,252,252,252,254,254,254,254,254,254,254,252,252,252,249,247,247,246,243,241,239,237,234,232,230,228,228,228,226,225,225,
      225,226,226,228,228,232,229,229,229,221,209,190,182,131,98,131,136,157,146,130,94,55,21,9,4,3,1,4,7,18,11,11,
      15,11,7,6,4,1,6,3,6,10,21,10,21,15,30,49,64,79,79,79,68,68,79,79,87,87,106,95,101,126,127,141,
      153,161,176,193,197,216,249,226,206,197,191,183,166,167,154,157,157,154,150,145,127,127,127,113,107,106,96,96,93,85,85,85,
      85,99,124,160,184,251,253,254,248,216,217,214,214,214,214,217,218,217,218,219,225,226,226,226,228,228,230,234,234,234,236,229,
      238,247,243,246,249,249,247,247,247,249,250,250,249,249,249,249,249,247,247,246,243,243,241,241,241,241,241,239,246,249,241,237,
      236,237,221,107,155,147,139,139,130,113,113,111,102,87,61,53,46,29,35,23,114,242,243,246,249,236,236,236,236,236,234,234,
      230,234,230,230,228,228,226,225,220,225,225,217,225,219,212,214,115,5,27,16,27,27,27,30,24,22,16,18,15,15,15,8,
      7,6,3,6,7,8,16,190,197,200,197,204,241,241,234,236,239,239,239,239,239,239,239,239,241,241,243,243,243,246,246,246,
      246,247,250,250,241,237,234,217,135,169,152,229,246,246,247,254,255,252,252,250,250,249,247,246,246,246,241,239,241,241,239,239,
      236,234,236,234,230,236,238,174,177,186,185,179,18,1,5,5,11,13,14,20,30,28,44,46,53,52,54,74,76,63,86,57,
      54,52,36,31,28,26,16,19,20,18,14,5,11,5,5,5,7,5,18,18,194,218,214,217,214,217,246,243,236,241,239,239,
      239,239,239,239,239,239,239,239,241,241,241,241,241,241,243,243,243,243,243,249,246,239,241,243,243,243,246,246,243,243,246,247,
      247,249,249,250,250,250,250,250,250,249,249,250,249,209,200,200,204,217,211,2,10,21,21,21,15,17,17,17,26,29,29,44,
      58,54,53,76,91,102,100,119,125,140,145,151,156,156,164,173,173,175,179,190,185,189,194,194,197,204,204,202,204,205,205,205,
      202,202,197,194,189,185,185,185,175,173,167,158,156,150,151,133,134,108,110,103,97,94,84,62,10,15,15,15,15,15,13,18,
      18,18,14,14,18,17,14,19,22,24,26,29,31,36,43,54,63,56,88,88,98,123,123,131,146,157,167,172,176,187,195,205,
      210,246,246,210,202,187,172,157,142,123,110,100,100,92,87,102,95,102,107,96,107,126,115,137,137,152,165,178,180,201,235,240,
      233,233,242,244,248,249,244,242,242,242,242,242,242,242,247,249,250,250,252,252,254,254,254,252,252,250,249,247,246,243,243,243,
      241,239,237,236,234,234,230,234,237,237,237,237,229,227,221,209,221,221,182,12,0,1,3,7,3,4,0,9,1,6,7,5,
      5,18,27,23,27,50,37,27,22,22,18,14,18,13,15,8,3,6,6,6,6,6,10,10,10,10,30,35,48,79,87,87,
      92,87,96,79,68,87,77,95,107,111,121,129,141,158,175,185,197,206,246,241,199,202,191,181,172,169,162,154,157,150,150,131,
      127,127,110,113,113,96,96,96,83,93,85,85,85,99,124,160,184,251,251,251,249,216,217,217,217,217,217,217,218,218,218,220,
      225,228,228,228,230,230,234,236,236,237,239,237,131,238,249,246,247,247,249,247,247,247,249,250,250,249,249,249,247,247,246,246,
      246,243,241,241,239,239,239,236,236,241,249,239,234,234,236,221,64,141,149,130,121,113,113,107,105,92,59,53,45,29,29,23,
      137,238,239,241,249,239,239,239,236,236,236,234,236,234,234,230,230,228,228,226,226,225,219,218,226,217,207,212,115,3,22,27,
      27,27,28,31,28,28,24,19,18,14,13,11,11,7,3,6,3,5,8,27,190,200,194,200,204,243,241,239,239,239,239,241,
      241,241,241,241,243,243,243,246,246,246,246,247,249,249,249,252,249,234,234,232,209,152,229,246,243,247,252,255,252,252,252,250,
      250,249,249,247,247,243,243,246,243,241,239,239,236,236,239,230,236,238,186,186,186,190,179,18,4,15,8,5,18,17,19,27,
      28,31,52,57,57,54,76,75,89,75,72,84,62,54,53,44,31,29,23,24,14,14,17,14,5,5,8,5,11,5,3,18,
      14,200,218,216,217,214,218,247,243,241,241,241,241,239,239,239,239,239,239,239,241,241,241,241,243,243,243,241,241,243,241,241,
      241,243,243,241,241,241,241,241,241,246,246,247,249,249,249,250,250,250,250,250,250,250,250,249,209,204,204,204,217,203,21,21,
      21,10,21,15,17,21,20,26,35,40,40,52,54,69,76,86,105,104,128,140,140,143,150,164,164,164,173,173,179,186,186,189,
      189,194,194,197,204,204,202,205,208,208,205,204,202,194,189,185,185,185,185,175,167,164,164,156,145,143,129,122,103,103,116,97,
      80,84,84,62,15,15,15,15,18,14,17,14,17,18,15,14,18,17,14,16,22,22,35,35,31,36,36,54,51,80,81,73,
      98,117,131,146,157,157,166,175,181,187,195,208,223,249,230,199,195,181,166,146,133,117,98,104,100,92,87,95,91,102,102,102,
      115,115,137,137,137,152,152,165,165,114,201,235,238,233,233,232,233,233,232,233,238,238,238,242,242,246,247,247,249,249,250,250,
      252,252,252,252,252,250,249,247,246,243,243,241,239,237,239,241,241,238,243,238,229,229,221,200,174,58,4,0,163,228,232,227,
      209,50,0,0,4,4,3,6,11,11,14,14,11,14,16,16,16,16,16,27,27,22,20,22,16,17,14,13,13,8,8,10,
      6,6,10,10,8,15,17,35,60,71,68,95,92,92,77,77,87,75,77,87,95,106,120,117,141,150,170,179,194,199,232,247,
      210,205,197,185,176,170,162,157,154,157,141,133,141,121,121,121,104,107,107,87,96,83,93,55,85,67,124,124,178,251,251,251,
      249,217,219,217,217,217,218,218,218,219,225,226,226,228,230,230,234,234,234,236,236,236,239,237,108,187,238,250,247,249,249,250,
      250,249,247,249,249,249,249,247,249,247,246,243,243,241,241,239,239,236,236,236,236,234,239,247,239,234,234,234,221,33,138,132,
      120,111,101,101,106,92,68,59,46,31,29,16,112,237,236,237,247,243,241,241,239,239,236,239,236,236,234,234,230,230,228,228,
      226,225,225,219,228,217,204,207,102,5,27,16,31,31,36,44,44,36,23,24,22,18,14,14,13,11,7,6,3,3,11,3,
      22,189,197,200,200,207,246,243,241,243,241,243,243,243,243,243,243,246,246,246,247,247,247,249,249,250,250,250,252,246,226,230,
      234,232,243,243,247,254,255,252,252,252,250,250,250,250,250,249,247,247,247,246,243,243,241,239,239,239,236,239,242,190,186,190,
      190,185,18,1,8,10,10,14,19,22,23,28,44,50,57,59,65,86,102,91,102,105,91,78,63,63,51,53,53,43,31,23,
      16,16,19,14,14,14,8,5,5,7,6,5,22,23,204,218,217,214,208,218,247,246,243,243,241,241,241,241,241,241,241,241,
      239,241,241,241,241,241,241,241,241,239,239,241,241,241,241,241,241,239,241,241,243,246,247,246,247,249,249,250,250,250,250,250,
      250,252,249,209,204,204,204,217,203,9,21,21,21,15,21,17,17,17,35,35,29,34,52,43,63,84,86,105,109,104,128,143,
      145,150,158,164,167,167,175,179,186,179,189,189,194,194,197,204,205,205,208,208,208,204,204,197,197,189,185,181,176,175,175,167,
      164,161,158,151,140,134,128,108,103,97,91,89,63,84,62,54,15,18,14,14,18,14,17,18,18,18,18,19,19,19,19,30,
      19,24,26,35,44,50,43,54,51,80,81,73,98,123,131,131,157,162,166,176,181,191,202,199,230,250,223,202,191,176,162,146,
      133,110,98,73,81,92,87,92,105,91,102,115,115,115,126,126,137,137,114,114,99,99,34,184,224,242,232,232,232,232,233,232,
      233,237,237,237,242,242,242,246,247,247,249,249,250,252,252,252,250,250,249,249,249,250,249,247,246,242,238,229,229,227,214,197,
      172,82,25,23,16,7,4,0,30,217,226,230,237,238,221,168,0,1,15,11,13,14,14,16,16,16,22,23,27,28,37,31,
      37,31,29,31,28,20,16,16,17,17,13,8,10,15,8,10,15,17,26,35,53,61,79,87,87,87,77,87,87,68,68,91,
      77,95,104,121,140,150,164,175,189,202,216,249,223,206,197,191,176,175,162,161,146,146,141,133,127,127,121,121,113,113,96,87,
      96,83,85,85,67,67,124,124,160,248,248,251,249,218,219,218,217,218,218,218,220,219,226,226,228,230,234,234,236,236,236,236,
      239,239,241,238,162,185,195,242,254,250,250,250,250,250,250,249,249,247,249,247,246,246,243,243,241,239,239,239,236,236,234,234,
      234,234,234,237,249,239,230,230,234,221,68,127,147,113,120,126,106,95,77,59,38,40,29,16,93,232,230,236,249,246,243,243,
      241,239,239,239,236,236,236,236,234,234,230,228,228,225,225,219,228,217,204,207,94,5,28,28,31,45,44,50,50,44,44,35,
      24,24,16,14,14,15,11,8,3,7,7,8,3,49,190,194,194,190,207,247,243,241,246,246,246,246,247,247,246,247,246,247,
      247,249,249,250,250,250,250,250,250,252,246,236,239,237,241,243,252,255,254,252,252,252,250,250,250,250,250,249,249,249,246,246,
      246,246,243,241,241,239,241,242,200,179,190,194,185,30,4,10,8,8,13,14,24,35,29,29,53,66,76,89,91,105,102,105,
      116,103,97,91,72,63,57,63,59,48,44,31,23,24,16,16,16,14,13,13,5,5,3,7,6,16,34,207,218,214,212,208,
      217,247,246,241,243,243,243,241,241,241,241,241,239,239,239,241,239,239,241,241,239,239,239,239,239,241,239,239,239,239,241,243,
      246,247,246,247,247,249,250,249,249,250,250,250,252,250,204,204,207,207,217,203,0,21,21,10,21,17,17,21,20,26,35,46,
      46,52,54,76,63,75,86,105,119,122,128,143,156,159,167,167,173,175,175,179,185,185,194,189,194,197,202,205,205,208,208,208,
      205,202,197,194,189,181,179,179,175,167,167,161,158,164,151,145,143,140,122,116,109,91,84,84,74,50,50,58,15,17,17,17,
      18,18,14,19,18,18,18,16,22,22,22,22,27,28,28,37,36,36,54,51,51,56,73,98,98,98,123,131,146,157,170,176,
      181,191,202,210,243,246,210,202,187,175,157,133,117,98,90,100,92,87,87,87,92,102,115,102,92,115,115,112,102,112,85,85,
      85,67,99,114,184,224,238,227,227,227,227,227,227,232,232,232,237,237,241,243,247,247,249,250,250,252,252,252,252,250,250,250,
      249,242,229,221,209,200,185,187,172,146,62,18,6,6,6,6,6,6,3,9,12,217,227,228,228,236,243,238,221,64,0,18,
      22,22,22,22,27,27,37,44,50,50,60,53,54,66,66,60,52,45,34,26,28,24,20,17,17,15,17,17,17,20,35,49,
      53,61,68,79,95,95,87,86,77,68,68,86,75,92,101,110,125,142,154,170,185,197,206,247,236,206,202,191,183,172,162,157,
      154,146,142,131,127,127,127,113,113,107,107,96,79,83,85,85,85,67,99,124,160,248,248,248,247,219,219,219,218,218,219,220,
      225,225,226,228,230,234,234,236,236,239,239,239,241,241,243,243,179,166,194,199,238,252,250,250,250,250,250,249,249,247,246,246,
      247,243,241,239,241,239,236,236,236,236,234,234,234,230,234,230,234,247,239,230,234,234,221,107,127,132,120,113,106,105,86,66,
      45,40,26,14,70,227,228,230,250,247,246,246,243,241,241,239,239,239,236,234,234,234,230,228,228,226,225,225,230,217,204,204,
      112,5,31,39,36,45,54,43,52,52,44,39,29,26,24,22,18,14,15,11,8,6,7,3,7,1,44,185,190,200,194,212,
      249,247,246,247,249,247,247,249,249,247,249,249,247,249,250,250,250,250,252,250,252,252,254,249,243,241,243,252,254,252,252,252,
      252,252,252,252,252,250,250,250,250,249,247,247,247,246,243,243,241,243,247,198,186,200,194,189,49,4,15,10,15,17,30,24,
      24,31,34,34,57,78,72,97,86,105,111,116,116,126,103,92,105,91,63,68,78,57,60,38,29,23,29,26,16,14,13,13,
      11,6,3,3,6,7,16,43,207,214,212,212,205,214,247,247,243,243,243,243,241,241,239,239,239,239,239,239,239,239,239,239,
      239,239,239,239,239,239,236,236,239,241,243,243,246,246,247,247,247,249,247,249,250,250,250,252,249,204,204,207,207,217,192,0,
      21,10,10,21,13,17,17,26,35,35,41,48,53,57,76,75,87,100,109,103,125,130,133,153,164,158,167,173,175,175,175,179,
      185,189,189,194,197,202,205,208,214,208,205,205,197,197,194,189,181,181,175,170,161,161,158,158,164,156,151,140,140,134,116,105,
      89,84,76,54,58,50,44,58,17,19,30,30,19,22,22,19,19,18,19,16,24,27,27,28,28,28,31,44,36,43,62,56,
      56,56,73,88,98,117,123,131,146,162,170,176,187,195,205,210,249,236,199,195,181,166,146,133,117,104,101,100,92,77,91,87,
      92,92,102,102,102,115,115,94,112,93,70,55,55,32,55,99,49,160,224,240,232,219,227,227,232,232,232,232,237,237,237,241,
      243,246,247,249,252,252,252,250,244,242,209,188,163,123,95,79,56,27,11,1,0,0,0,1,3,4,4,4,1,1,3,6,
      23,217,227,225,228,234,234,236,243,242,209,85,54,46,29,31,36,52,57,84,91,102,102,115,115,137,137,115,115,83,64,48,
      45,40,35,28,24,24,24,30,35,35,29,40,53,61,65,68,87,87,92,86,86,68,65,65,87,77,95,119,125,133,150,166,
      179,194,199,239,246,210,202,191,185,175,162,157,157,150,141,141,127,127,121,104,107,96,95,79,83,83,85,55,67,67,99,99,
      160,248,244,248,247,218,225,219,219,219,219,225,226,226,228,230,230,234,236,237,239,239,241,241,241,241,243,243,189,167,175,197,
      199,238,254,250,250,250,249,250,249,247,247,246,243,246,243,239,236,239,236,234,234,234,234,234,234,230,230,230,230,230,247,239,
      234,230,234,219,85,95,121,104,101,87,61,69,46,29,23,14,66,225,226,230,250,249,246,246,243,241,241,239,239,239,236,236,
      236,230,230,230,230,228,226,226,230,217,200,207,83,14,29,37,50,50,52,54,54,54,52,34,31,31,28,22,22,18,14,13,
      8,5,6,6,3,6,1,84,194,194,204,204,221,250,249,247,249,250,249,249,250,249,249,249,249,249,250,250,250,252,250,250,
      250,252,252,254,249,241,250,254,252,252,252,252,250,252,252,252,250,250,250,250,250,250,249,249,247,246,246,243,246,247,200,190,
      200,194,194,49,3,15,15,15,15,30,30,28,28,31,45,54,84,86,91,92,105,109,116,130,134,116,126,109,103,92,87,91,
      65,76,66,46,38,23,23,29,16,16,14,14,13,8,8,7,5,7,7,16,43,204,212,207,207,204,212,249,247,243,243,241,
      243,241,241,239,239,239,239,236,239,239,239,239,236,236,239,236,236,236,236,239,241,241,241,246,243,246,247,247,247,247,249,250,
      250,249,252,249,204,207,204,204,217,188,0,21,10,10,10,21,17,20,30,35,29,46,48,38,66,76,65,92,103,111,120,125,
      128,129,151,158,161,164,167,170,175,175,179,185,189,189,194,197,202,202,205,208,208,205,202,202,194,194,185,185,179,179,167,161,
      158,158,150,156,150,133,140,128,122,108,105,89,72,84,66,58,52,50,44,44,30,15,17,19,30,30,19,22,20,22,22,24,
      30,35,27,28,37,31,31,44,50,43,51,56,56,72,80,73,98,117,123,142,146,157,166,176,187,195,208,223,249,223,199,195,
      176,162,131,131,110,104,100,87,91,87,87,87,102,105,115,105,105,102,102,94,93,83,70,55,32,30,32,32,42,8,99,224,
      245,244,232,232,227,232,237,237,237,237,241,243,249,250,250,244,242,229,209,182,200,247,242,221,179,64,9,4,1,1,1,6,
      6,6,3,3,1,6,1,4,4,1,6,0,110,227,227,226,228,237,237,237,239,243,252,244,37,74,53,54,69,94,105,119,
      139,149,149,163,171,155,163,171,149,137,112,96,94,60,46,41,40,40,29,39,40,39,49,46,53,71,61,79,87,87,87,68,
      65,68,68,65,65,75,95,104,110,123,150,161,176,191,195,228,249,210,208,195,185,175,166,162,146,150,141,131,127,127,110,113,
      101,96,96,96,93,64,55,55,55,67,67,99,124,244,242,244,247,220,225,219,225,225,225,226,226,228,230,234,236,236,239,239,
      239,241,241,243,243,243,247,247,195,179,158,189,204,199,238,254,252,250,250,249,249,247,247,243,241,241,241,241,239,236,236,234,
      230,234,234,230,230,228,228,228,228,226,228,246,239,230,230,230,221,107,101,138,101,77,78,59,46,31,23,14,49,218,225,228,
      250,249,246,246,243,243,241,241,239,239,239,239,234,234,234,234,230,230,228,226,234,217,200,204,94,14,31,31,45,52,52,54,
      53,53,66,45,50,44,44,28,27,18,18,14,13,8,6,6,3,6,13,3,126,194,194,200,202,225,252,250,250,250,250,250,
      250,250,250,250,250,250,250,250,252,250,252,250,250,250,250,252,252,250,254,250,250,250,250,250,252,250,252,250,250,250,250,250,
      250,250,250,249,249,249,246,247,249,209,190,200,197,194,70,4,15,8,13,17,17,24,29,39,45,45,57,84,75,97,101,97,
      106,126,122,130,130,130,126,109,109,105,92,92,87,86,78,69,53,38,34,29,26,26,16,14,14,5,13,8,5,5,7,8,
      16,44,200,204,204,200,194,207,249,246,243,243,241,241,239,239,239,239,236,239,236,239,236,236,236,236,236,236,236,239,239,239,
      241,239,243,243,243,246,246,243,246,249,249,249,249,250,247,204,207,207,207,212,180,0,21,21,10,15,17,17,17,30,29,41,
      40,46,53,69,76,87,100,111,113,125,128,140,143,145,156,161,167,170,170,175,179,179,185,185,189,194,194,197,197,202,205,208,
      205,202,197,197,189,189,179,176,179,175,162,161,157,156,150,145,143,133,128,116,103,97,89,72,72,54,54,58,44,31,37,37,
      17,30,30,30,30,30,30,22,22,24,24,27,27,28,37,37,31,36,31,50,36,36,51,72,80,81,73,98,98,117,131,131,
      146,162,166,181,191,202,199,236,249,210,205,187,172,157,133,117,98,100,81,77,87,68,91,91,115,102,92,105,115,102,79,96,
      83,83,60,35,30,30,17,21,10,42,32,42,231,253,240,238,233,232,232,237,241,242,247,244,238,229,209,204,172,82,49,21,
      193,247,249,249,242,204,2,4,15,8,6,3,6,6,3,5,5,7,7,6,6,7,13,4,200,237,219,228,228,232,234,237,
      241,241,249,247,198,1,58,76,109,130,149,163,174,174,182,182,136,198,182,82,163,171,163,137,115,96,96,69,53,52,60,46,
      60,46,58,66,57,78,79,87,87,87,87,65,65,61,65,65,65,68,81,95,110,123,141,157,172,187,202,210,249,223,206,197,
      187,179,166,154,157,142,141,141,129,121,121,113,95,106,87,96,83,83,70,55,55,67,67,67,124,244,242,242,246,226,226,225,
      226,226,228,228,228,230,234,236,236,239,239,241,241,243,243,243,246,247,250,249,205,189,142,167,189,204,199,238,252,250,249,249,
      247,247,246,246,243,241,239,239,239,236,236,234,230,228,228,230,230,228,226,226,226,226,226,226,246,241,234,234,234,227,139,104,
      120,75,78,51,46,41,23,14,49,218,220,226,250,249,246,243,243,243,243,241,241,239,239,239,236,236,234,234,230,230,230,228,
      234,217,197,207,83,14,31,44,43,52,54,57,57,78,62,66,53,52,44,37,28,27,22,17,14,11,8,6,6,6,6,8,
      1,149,200,200,207,205,232,254,252,252,252,252,252,250,250,250,250,250,250,250,250,250,250,250,249,249,250,250,250,252,249,249,
      249,249,250,250,250,250,250,250,250,250,250,249,250,250,249,249,249,249,249,250,209,189,200,200,204,94,1,17,8,13,17,20,
      26,29,45,58,60,76,87,87,91,105,105,116,134,130,130,140,130,130,119,119,109,109,116,109,91,91,86,65,51,38,46,31,
      29,26,20,20,14,14,13,11,8,7,5,6,7,16,52,194,197,194,200,185,209,247,243,239,239,239,236,236,236,236,236,236,
      239,234,234,234,236,234,236,236,236,239,239,239,241,241,241,243,243,241,243,246,247,247,247,247,250,247,200,200,209,207,212,171,
      2,17,10,10,17,15,17,21,35,35,39,45,60,69,78,86,102,101,104,122,122,140,147,147,145,150,161,167,173,170,179,179,
      179,185,185,189,194,194,197,202,205,205,205,202,197,197,194,187,185,185,176,176,175,170,161,158,150,150,145,128,128,122,116,109,
      97,91,89,84,62,74,54,50,44,37,28,35,30,30,35,22,22,30,35,24,27,27,35,35,29,31,31,31,37,44,44,43,
      43,54,51,63,56,88,90,98,117,123,131,131,146,162,166,176,191,202,210,243,243,210,197,187,166,146,123,117,101,77,91,77,
      79,87,96,87,102,94,102,94,86,94,94,79,83,70,41,35,35,21,17,21,10,10,21,42,2,201,224,222,233,240,244,242,
      229,221,209,193,183,183,169,152,85,55,21,9,193,247,250,246,241,242,229,118,0,15,11,8,5,8,5,13,5,11,13,13,
      11,13,14,5,221,232,217,225,228,230,234,237,239,246,247,243,209,9,112,130,155,174,174,190,198,200,179,198,231,254,251,231,
      198,154,174,180,163,137,115,96,96,71,64,71,71,53,53,71,59,79,87,79,87,87,77,65,56,56,51,51,69,65,77,92,
      101,110,123,157,172,187,197,199,247,236,199,202,189,176,166,154,146,146,133,123,127,127,121,101,107,102,96,71,71,70,49,55,
      55,55,67,67,99,240,238,242,242,228,228,226,228,228,230,234,230,234,236,236,241,241,243,243,243,243,243,243,247,249,250,249,
      205,194,161,146,185,194,204,202,229,252,250,249,247,246,246,243,243,241,239,236,236,236,234,230,230,228,226,226,228,226,226,225,
      226,220,226,226,226,247,243,234,234,230,227,137,23,79,51,53,53,45,29,16,48,217,220,220,250,249,246,246,243,243,243,243,
      241,239,241,239,239,236,234,234,234,234,234,230,234,217,200,204,83,14,34,44,52,53,66,59,86,75,65,84,76,74,52,58,
      40,39,26,19,14,15,11,8,6,3,3,5,11,3,168,204,204,212,208,238,254,252,250,252,250,250,250,250,250,250,250,249,
      250,249,249,249,249,247,247,249,247,246,247,247,247,249,247,247,247,249,250,250,250,250,249,250,250,249,250,250,250,250,250,209,
      194,200,200,204,126,1,14,13,13,17,20,24,35,40,60,52,66,78,102,105,106,126,126,139,134,147,147,140,139,139,125,130,
      126,130,113,105,105,105,72,84,59,53,38,34,34,29,26,20,16,14,5,13,8,7,7,6,3,7,11,27,190,189,185,190,
      166,200,243,239,236,236,236,236,236,236,236,236,234,234,234,234,234,236,236,236,236,236,239,239,239,241,239,241,241,241,243,246,
      246,246,247,250,244,194,200,200,207,207,152,0,10,10,10,15,17,17,17,35,49,39,58,52,66,86,75,92,106,103,120,138,
      134,151,155,153,156,164,164,170,173,175,179,179,186,185,189,194,194,197,202,205,205,202,202,202,194,191,189,185,179,176,175,170,
      167,161,157,150,145,133,128,122,122,103,103,97,91,72,63,57,54,54,44,49,39,37,35,24,30,22,26,24,30,35,35,30,
      35,35,30,28,31,31,23,36,44,36,50,43,43,62,51,56,56,88,90,98,117,123,131,146,157,162,170,181,195,202,210,247,
      236,199,195,181,162,142,117,98,90,80,75,86,86,79,86,87,86,102,87,94,94,87,96,94,69,60,49,49,30,26,21,10,
      10,10,10,21,42,10,67,184,201,235,251,231,203,193,169,135,32,21,21,21,55,85,85,85,207,250,252,247,241,237,239,238,
      200,2,15,16,14,14,19,19,18,18,14,14,14,19,1,182,238,227,218,225,227,234,234,237,241,249,242,205,114,126,149,174,
      182,182,186,183,185,209,238,254,254,250,250,250,248,240,203,154,174,171,149,137,115,96,96,96,86,78,78,94,79,94,79,95,
      102,86,68,84,65,61,61,76,57,65,68,77,100,104,123,150,167,181,194,199,241,243,199,202,191,176,166,162,146,131,131,123,
      127,117,120,106,95,87,79,83,71,83,70,49,55,32,67,32,114,238,233,238,243,228,228,228,228,230,230,234,236,234,236,239,
      239,241,243,243,243,243,243,247,249,249,250,249,205,194,175,142,176,194,197,207,199,229,252,249,247,246,243,241,241,239,239,234,
      234,230,230,230,228,228,228,226,225,226,225,220,220,220,220,225,220,220,246,243,234,230,230,227,137,25,113,79,53,46,34,20,
      40,214,216,218,249,246,246,246,246,243,243,241,241,241,239,239,239,236,234,234,236,234,234,230,237,217,197,204,96,14,34,36,
      52,53,69,78,79,87,102,94,78,74,69,58,44,49,29,28,16,18,14,15,8,3,3,7,8,18,8,186,204,207,207,205,
      238,254,252,250,252,250,250,250,250,250,249,247,247,247,247,246,247,247,246,241,243,243,243,246,246,246,246,246,247,247,247,249,
      249,249,247,249,249,250,249,250,250,250,221,194,204,200,204,139,1,14,13,17,14,19,24,35,35,45,53,86,84,105,109,109,
      119,130,130,134,140,147,147,147,147,134,138,134,125,130,119,119,111,91,102,75,65,57,52,46,45,29,23,26,16,16,14,13,
      5,8,8,3,3,3,7,6,24,186,189,186,186,162,200,237,236,236,236,236,234,236,234,234,234,234,234,230,234,234,234,236,
      236,239,239,239,239,239,239,239,241,241,243,243,243,246,249,242,187,200,190,200,204,112,2,17,10,15,15,17,17,20,24,35,
      31,44,66,53,59,68,92,100,104,119,130,134,145,159,159,158,158,167,167,173,175,179,186,185,189,189,194,197,202,197,202,204,
      202,197,197,191,189,187,185,175,176,175,170,157,157,150,145,143,128,122,122,116,103,109,97,80,65,63,54,54,43,36,40,44,
      37,35,30,24,20,24,30,28,24,35,35,35,37,28,37,31,31,31,31,36,36,36,50,43,43,62,56,56,89,88,73,98,
      117,123,131,146,157,162,172,181,195,205,210,249,223,199,195,172,162,131,117,98,88,86,91,72,86,86,87,87,86,91,87,94,
      102,94,94,84,66,60,41,40,26,30,17,10,10,10,10,10,21,42,42,10,32,165,196,160,67,21,9,21,21,21,21,32,
      32,55,32,152,227,254,250,247,243,237,230,234,232,209,12,5,35,24,27,24,27,22,24,28,26,28,1,221,238,218,225,227,
      230,237,237,241,243,247,207,115,115,163,163,168,136,136,198,221,244,254,255,252,249,243,237,237,246,252,251,240,188,118,180,163,
      137,137,115,115,102,115,87,87,102,96,102,102,102,87,86,86,86,79,65,63,63,59,75,75,90,98,123,146,162,176,191,199,
      234,247,210,202,191,181,166,162,146,142,123,127,110,110,101,102,87,87,79,71,69,60,49,49,55,32,67,32,99,233,233,233,
      246,230,230,230,230,230,234,234,236,236,239,239,239,241,241,243,243,243,246,247,247,249,250,249,205,197,185,90,111,185,190,194,
      200,187,227,250,246,243,243,241,239,239,236,236,234,234,228,228,228,228,226,226,220,220,220,219,220,218,218,220,219,220,220,243,
      243,236,234,230,227,174,56,104,43,38,29,14,30,212,214,214,247,243,243,243,243,243,241,241,241,241,239,239,236,236,234,236,
      234,234,230,230,241,221,204,207,93,16,40,45,60,57,76,78,75,106,105,102,102,86,86,76,53,58,50,31,24,20,14,13,
      11,8,7,6,7,11,18,14,190,207,204,212,208,243,254,252,250,250,250,249,249,247,247,246,246,243,243,243,243,241,239,239,
      241,241,243,241,243,243,243,246,246,246,247,247,247,247,247,249,249,249,249,250,252,221,195,204,200,204,155,4,17,15,15,17,
      20,30,35,44,46,52,78,92,109,109,115,130,139,130,139,147,147,147,147,147,147,151,147,147,134,139,125,130,126,101,92,95,
      75,63,59,57,53,38,34,29,29,16,17,14,13,13,11,5,8,3,6,7,3,44,175,170,164,174,142,200,230,230,234,234,
      230,230,230,230,230,230,230,234,234,234,236,236,236,236,239,236,236,236,236,239,241,241,241,243,243,246,238,176,200,190,200,197,
      71,1,15,10,10,17,17,17,20,24,35,39,44,58,53,78,86,87,95,104,119,120,128,143,151,153,158,161,167,167,173,175,
      179,186,190,189,189,194,195,197,197,197,197,202,197,194,191,189,185,179,175,175,175,170,157,146,146,145,133,134,122,108,109,97,
      103,80,86,84,62,57,54,50,50,40,39,37,37,35,30,30,30,35,35,31,28,35,37,37,28,44,44,36,31,37,50,36,
      50,43,50,43,51,43,62,80,72,81,90,98,98,123,131,146,157,162,172,187,195,199,223,249,223,199,191,172,146,133,117,98,
      81,89,77,91,89,78,86,94,94,94,102,86,94,94,86,78,66,70,45,40,35,20,17,21,10,10,10,10,10,10,21,42,
      42,42,2,10,21,21,21,10,10,10,21,32,55,114,67,209,244,254,250,249,246,241,237,230,226,237,229,115,16,60,31,36,
      44,50,50,52,83,16,174,242,232,219,225,228,232,237,237,239,246,221,118,25,33,33,157,209,229,244,254,255,255,254,250,247,
      247,246,243,237,237,239,249,254,251,222,118,180,171,152,137,107,95,102,87,95,106,95,102,102,86,102,87,79,79,65,78,63,
      65,68,68,91,90,98,117,142,157,172,187,195,220,249,210,205,191,181,166,162,157,142,123,123,98,98,95,77,87,79,79,59,
      59,60,41,41,32,32,32,32,67,229,232,232,246,230,230,230,234,234,234,236,236,239,239,239,241,239,241,241,243,246,247,247,
      247,247,249,247,204,204,189,123,0,122,179,185,185,190,181,221,249,241,241,241,239,239,236,236,234,230,230,226,226,226,226,226,
      225,220,219,220,219,220,218,216,218,218,218,218,242,246,236,234,230,226,163,16,68,34,29,14,35,205,208,217,247,243,243,243,
      243,241,241,239,239,239,236,236,236,236,234,234,234,230,234,230,237,217,204,207,137,16,45,52,60,78,78,68,100,101,92,105,
      96,91,86,76,76,66,45,38,29,16,16,14,13,11,8,7,8,11,14,18,35,194,207,207,212,208,246,254,250,247,249,249,
      247,247,246,243,243,241,241,241,239,236,239,239,239,239,239,239,239,241,241,243,243,243,243,243,246,247,246,247,247,247,249,252,
      227,202,207,204,205,159,4,20,13,17,17,24,35,40,40,58,83,84,92,105,115,130,130,134,147,134,140,147,151,149,147,155,
      155,147,151,155,149,147,138,130,111,111,113,101,87,68,86,61,53,46,38,41,34,26,20,14,13,14,13,5,5,6,3,6,
      11,0,94,173,164,175,187,187,229,234,230,230,230,228,230,230,230,230,230,234,234,236,236,236,236,234,236,236,236,236,236,239,
      239,239,243,243,241,237,131,179,177,179,189,64,1,13,10,10,15,17,17,20,26,29,31,40,58,53,69,84,86,87,106,113,
      122,128,133,142,150,158,158,167,173,175,175,177,179,185,189,189,194,197,197,197,194,197,194,189,191,194,185,185,175,175,175,170,
      162,157,157,142,145,129,128,122,116,97,97,91,80,72,62,54,58,50,44,40,39,31,35,28,35,30,30,30,35,35,35,37,
      31,39,44,44,31,44,50,44,44,50,43,50,50,43,54,54,51,51,56,72,72,88,98,98,117,123,142,157,157,166,176,187,
      202,199,236,247,210,202,187,172,146,123,117,90,81,80,86,84,84,94,94,79,79,102,94,94,96,94,78,59,69,66,58,41,
      35,30,17,21,15,10,10,10,10,10,10,10,21,21,21,21,10,21,21,21,21,32,32,85,144,114,192,242,252,252,250,249,
      246,243,239,232,230,225,246,250,165,31,83,57,76,78,83,94,115,16,229,242,218,225,228,228,234,234,236,243,229,21,0,137,
      211,238,248,254,254,254,254,252,252,250,250,249,247,243,241,237,237,238,239,242,252,255,240,171,180,171,137,115,107,87,102,101,
      100,95,92,87,96,96,86,86,75,87,78,78,68,65,79,77,81,103,127,131,157,172,187,202,210,249,223,202,195,181,172,162,
      146,142,123,110,98,98,77,95,75,68,68,61,53,60,35,35,35,32,32,21,32,227,227,227,246,234,234,234,234,234,236,236,
      236,237,239,239,241,239,236,241,243,246,246,246,246,246,246,246,204,197,189,129,1,1,97,185,185,185,194,181,221,247,243,239,
      239,236,236,234,230,230,228,228,226,226,225,220,220,225,220,220,218,218,218,218,216,216,218,216,216,242,247,234,234,230,226,174,
      16,61,29,16,41,204,208,219,247,241,241,241,241,239,239,239,236,236,236,236,234,234,234,234,230,230,230,234,239,221,205,207,
      137,16,45,45,57,59,84,92,100,111,111,105,105,105,105,86,94,69,57,45,31,24,20,17,14,13,11,5,5,8,8,13,
      15,30,200,207,207,212,205,247,252,249,247,247,246,246,243,243,241,239,239,236,234,236,236,236,236,239,236,239,239,239,241,241,
      241,241,241,243,246,246,246,246,247,249,252,229,205,212,207,207,174,4,17,17,17,20,20,26,40,41,52,76,96,87,100,109,
      139,134,147,147,155,147,159,151,155,155,147,155,155,155,155,155,151,140,139,130,130,130,113,111,95,92,77,61,69,60,48,46,
      41,34,26,24,20,19,14,13,11,8,8,13,0,112,200,204,207,214,225,243,237,230,230,228,228,228,230,230,230,230,230,234,
      234,234,234,234,234,234,234,234,236,236,239,239,239,241,241,236,230,236,229,197,204,204,190,0,10,10,10,15,17,20,26,35,
      29,29,40,58,52,66,78,86,87,97,109,110,125,129,143,150,150,158,167,167,170,175,175,179,179,185,189,189,197,197,202,197,
      197,191,189,185,189,179,176,170,166,170,161,157,157,157,142,133,128,125,128,108,97,97,97,72,63,62,54,50,58,58,44,29,
      28,35,24,24,24,30,22,19,35,35,35,40,58,44,44,45,50,50,58,54,52,45,52,54,43,43,62,62,62,56,56,56,
      80,88,98,98,117,131,146,157,162,170,176,191,202,210,239,246,199,202,187,166,146,123,98,73,97,72,63,86,94,94,84,86,
      94,79,94,94,96,87,83,94,69,60,70,41,35,30,30,17,17,15,10,10,10,10,10,10,10,10,21,10,21,21,17,21,
      32,55,85,114,144,144,240,252,252,252,250,249,246,243,237,237,234,234,220,250,242,4,137,115,115,95,107,139,56,198,249,232,
      225,228,228,232,237,237,241,242,198,221,229,242,247,249,249,247,249,250,252,252,252,252,250,250,249,247,243,241,237,239,237,237,
      234,242,255,248,148,165,152,137,115,95,95,101,101,105,106,105,87,92,87,87,91,91,78,78,86,72,65,87,81,104,117,142,
      157,166,181,197,206,247,230,199,195,187,172,162,146,146,123,110,110,90,77,87,65,68,68,69,46,46,41,41,26,21,32,21,
      32,227,227,227,246,236,234,236,234,234,236,236,236,239,239,239,239,239,239,241,241,241,243,243,243,246,246,247,207,204,197,151,
      1,7,0,102,185,185,190,190,181,209,247,239,236,236,234,234,230,230,228,226,226,226,226,225,220,220,219,218,218,218,216,216,
      217,216,214,217,218,216,242,249,236,236,230,226,182,5,51,12,29,202,214,219,246,241,239,239,239,236,236,236,234,234,234,234,
      234,234,234,230,230,230,230,234,239,221,207,212,137,14,46,45,54,57,84,87,109,111,116,116,126,109,105,105,91,89,63,54,
      36,29,23,20,14,18,13,11,11,8,7,5,14,5,50,204,207,207,207,204,247,252,247,246,246,243,243,241,241,239,234,230,
      234,234,234,234,236,236,236,236,236,239,239,236,239,241,241,241,241,243,243,246,247,252,229,208,217,212,208,186,4,20,17,17,
      17,20,29,39,46,66,76,86,105,105,111,116,134,147,147,155,156,155,159,155,156,151,147,159,159,155,155,155,159,155,147,138,
      130,130,126,115,106,87,87,68,71,71,76,53,46,45,40,29,26,24,20,17,17,13,19,0,152,214,214,218,220,237,247,232,
      220,226,226,226,226,228,228,228,228,230,230,230,234,230,234,230,230,234,234,236,236,234,236,239,239,236,234,230,230,230,236,237,
      214,212,207,193,0,17,17,20,30,35,35,41,34,41,46,46,53,59,86,87,102,100,111,120,130,129,143,150,150,164,161,162,
      170,175,175,176,185,189,189,194,197,197,195,194,189,187,185,176,179,175,170,170,167,157,157,146,150,142,128,128,116,119,103,97,
      81,75,84,89,74,54,54,54,44,44,44,29,26,35,24,24,30,22,22,22,35,35,40,44,44,50,52,50,52,58,50,54,
      54,52,52,43,54,54,51,62,72,72,56,56,88,88,98,117,123,131,131,157,162,166,181,191,202,210,246,239,199,195,181,166,
      131,123,98,88,80,72,62,84,63,63,76,78,94,78,79,76,71,71,83,83,71,60,60,41,49,30,30,30,17,21,15,10,
      10,10,10,10,10,21,10,21,21,32,32,32,67,67,114,165,47,231,251,250,250,250,250,247,247,246,246,243,239,239,230,230,
      232,152,113,139,126,139,139,174,33,244,247,226,228,228,230,234,237,239,247,229,238,238,237,228,226,230,236,241,246,247,249,252,
      254,252,252,250,249,247,246,241,237,237,237,234,232,230,232,254,248,118,171,135,96,87,87,77,95,106,100,92,91,105,75,87,
      91,86,79,87,86,65,86,75,77,101,117,131,146,172,185,197,199,243,236,199,195,181,172,162,146,146,123,117,110,90,95,68,
      61,78,69,66,46,41,41,35,26,17,17,21,21,219,227,227,242,236,234,234,234,236,234,234,236,236,239,239,236,239,239,239,
      239,239,241,241,243,243,246,246,212,207,204,159,1,3,7,1,84,186,186,179,190,172,209,246,236,234,234,230,230,228,228,228,
      226,226,220,220,219,219,220,218,218,218,217,214,208,214,214,214,217,218,216,238,249,236,230,228,226,182,2,51,34,204,217,225,
      243,239,239,236,234,234,234,236,234,230,230,230,230,230,230,228,230,230,228,228,237,219,207,212,137,16,45,58,54,76,86,92,
      109,126,126,126,130,126,109,111,109,102,94,66,52,34,29,24,16,14,13,13,8,8,5,8,8,14,5,70,204,204,204,204,
      204,247,249,243,243,241,239,239,239,234,230,234,230,230,230,234,234,234,234,234,236,236,234,236,239,241,239,239,241,241,243,243,
      250,229,208,217,214,214,190,10,21,17,15,17,20,29,44,52,69,76,84,102,111,116,119,147,149,155,156,159,159,159,168,155,
      159,159,159,168,159,164,159,159,159,159,147,140,138,130,126,111,106,102,87,92,96,71,71,71,60,58,41,40,35,26,20,20,
      17,39,0,174,219,219,219,220,237,249,227,220,225,225,226,226,226,226,228,228,228,230,230,228,228,230,234,230,234,234,234,236,
      234,236,236,236,234,230,228,230,234,230,228,236,237,217,212,214,198,3,35,35,35,35,41,49,41,60,60,53,78,59,96,92,
      100,100,116,122,125,127,145,156,157,161,167,170,173,175,175,179,189,189,189,189,194,189,194,189,185,179,175,175,175,170,167,161,
      161,157,150,146,142,123,128,126,103,97,97,80,75,63,63,62,54,52,58,44,39,39,29,31,28,35,35,20,30,30,18,16,
      26,35,49,44,50,54,54,66,53,54,74,54,57,62,54,62,54,51,63,72,62,80,73,73,97,108,98,98,123,131,146,146,
      162,166,176,191,202,210,246,236,199,195,181,166,131,117,98,81,63,63,62,62,69,59,69,69,71,78,76,69,78,78,69,94,
      83,66,58,49,49,49,30,30,30,17,17,21,21,21,21,21,10,21,21,21,32,32,32,67,99,144,165,135,222,251,250,246,
      247,247,247,249,249,247,249,246,246,243,243,246,242,198,34,126,126,139,163,73,221,254,241,237,232,234,234,234,234,246,221,207,
      226,228,230,228,230,234,239,241,243,247,249,250,252,254,252,250,249,246,243,241,237,234,230,228,228,227,228,233,253,222,33,135,
      102,79,77,68,87,92,105,91,105,91,102,102,86,79,86,86,86,65,75,81,81,100,110,131,157,166,181,195,199,241,241,199,
      195,187,172,162,146,131,123,123,98,90,77,68,65,61,59,53,53,41,40,30,30,21,17,10,32,219,227,227,246,236,234,234,
      234,234,234,234,234,236,234,234,236,236,236,239,236,239,239,241,241,243,243,246,214,212,204,155,1,6,1,3,1,50,179,179,
      175,186,172,209,243,236,230,234,230,230,228,226,226,225,220,220,218,218,218,218,217,217,214,214,214,212,214,214,214,214,217,216,
      238,247,236,230,230,228,190,2,68,214,220,228,246,236,236,236,234,230,234,230,234,230,230,228,228,228,228,226,226,228,228,226,
      236,221,212,212,152,16,52,52,57,65,86,101,111,113,126,116,119,126,126,126,109,105,91,76,66,58,34,31,26,20,14,14,
      13,8,8,8,11,5,11,4,112,204,204,200,200,200,242,246,241,241,236,236,230,228,230,228,228,228,230,230,230,230,234,234,
      234,230,234,236,236,236,236,239,239,241,241,249,238,197,212,212,217,200,1,17,17,10,17,20,29,31,45,53,76,86,102,126,
      130,130,149,151,155,156,155,159,168,159,168,168,159,164,168,174,168,168,168,168,159,155,155,147,139,130,119,126,126,107,106,106,
      95,96,93,93,83,64,60,49,49,35,30,30,58,2,198,228,226,226,226,241,247,225,216,220,225,225,226,225,225,226,226,228,
      230,228,228,230,230,230,230,230,234,234,234,234,234,234,234,230,228,228,230,230,234,230,230,228,239,237,218,217,217,198,12,85,
      49,49,55,49,49,64,53,79,78,78,87,95,95,109,116,120,125,133,150,150,157,161,162,170,170,175,175,179,185,187,189,189,
      185,189,185,179,175,170,175,170,162,167,161,158,150,150,146,131,117,117,108,103,88,97,89,89,62,52,54,53,43,45,50,44,
      31,35,28,28,28,22,22,19,19,30,18,14,26,35,49,58,58,52,54,52,57,62,62,62,63,63,62,63,72,62,72,72,
      72,80,80,88,108,98,117,117,117,131,146,157,162,166,181,191,202,210,247,230,199,195,181,162,131,98,98,80,74,62,57,66,
      57,54,59,66,60,69,69,69,83,69,83,94,66,70,60,45,49,49,49,30,49,30,30,17,17,21,21,21,32,32,32,32,
      67,67,67,144,144,165,144,196,251,252,242,242,243,246,247,249,249,250,249,249,246,249,244,229,238,188,105,149,149,174,182,169,
      252,250,237,239,237,237,236,234,243,222,136,212,219,234,234,237,237,241,243,246,242,238,221,209,98,242,250,247,246,243,241,241,
      237,234,232,228,228,225,227,218,240,231,33,112,83,68,77,77,87,102,102,102,91,92,92,92,86,68,65,86,86,65,65,77,
      77,92,104,123,157,162,176,194,199,237,243,199,195,187,172,162,157,131,129,110,98,101,81,68,65,59,53,53,46,40,35,26,
      30,21,15,13,17,219,227,227,242,236,234,234,230,230,230,230,234,234,230,234,234,236,236,234,236,236,239,239,239,239,239,243,
      214,212,207,164,0,6,1,1,6,1,37,177,179,179,190,176,200,241,234,230,230,228,228,226,225,220,219,220,218,216,216,217,
      216,214,214,214,214,214,212,208,212,212,208,214,208,229,247,236,237,236,230,200,64,217,226,234,246,234,234,234,230,230,230,230,
      230,228,228,226,226,226,226,226,225,226,226,226,234,221,214,217,152,14,58,54,76,65,91,100,109,119,119,119,130,126,126,115,
      116,105,92,87,63,52,38,34,29,23,14,14,14,13,8,5,3,3,3,11,1,137,204,200,200,194,200,243,241,236,236,230,
      228,230,228,226,226,228,230,230,230,230,234,230,230,230,234,234,234,234,236,236,239,236,246,229,204,209,207,217,200,4,17,10,
      15,17,17,26,35,40,46,59,86,102,126,139,134,149,155,151,159,164,168,168,174,159,168,168,168,168,168,168,174,168,168,168,
      163,159,155,151,155,149,139,139,126,115,115,112,96,115,112,112,93,93,93,70,49,55,49,93,0,209,236,230,230,230,246,249,
      217,216,218,219,225,225,225,225,225,226,228,228,228,228,228,230,228,228,230,230,230,234,234,234,234,234,228,226,228,230,228,230,
      230,230,230,230,228,239,238,216,217,219,209,10,114,85,85,93,70,83,71,87,87,94,87,102,106,111,126,134,138,133,142,150,
      157,157,157,167,162,166,175,176,179,189,185,185,181,176,179,175,175,175,170,161,161,158,156,150,142,145,123,123,108,108,88,97,
      80,72,89,72,54,50,50,45,45,31,39,31,35,35,27,27,30,22,19,19,30,18,18,18,35,37,44,45,52,66,57,62,
      84,72,63,72,80,72,72,63,72,80,56,72,80,81,88,88,108,98,108,117,123,131,142,157,162,166,181,195,202,210,247,223,
      199,191,172,162,131,117,88,80,63,54,66,57,54,54,66,62,54,57,66,71,66,83,83,66,83,60,60,60,49,49,49,55,
      49,49,30,32,30,30,32,32,32,32,67,67,67,99,144,144,165,165,148,251,251,237,238,241,242,247,247,249,252,250,250,250,
      252,238,194,176,25,84,149,149,168,188,172,240,255,246,241,241,239,239,237,243,229,166,208,225,234,239,243,241,229,229,209,200,
      187,172,98,33,194,247,249,246,241,237,237,236,228,228,225,219,225,219,214,208,242,248,12,93,79,68,87,68,68,87,91,86,
      86,102,91,87,87,86,79,87,57,63,79,75,75,91,101,123,146,167,176,194,199,234,246,210,197,187,176,162,146,131,123,98,
      90,92,86,68,65,59,53,52,41,40,29,26,17,17,21,10,21,227,227,227,247,236,230,230,228,228,228,228,230,228,230,230,
      234,230,234,234,234,236,236,236,236,236,239,243,214,214,207,177,0,6,1,4,1,6,1,37,179,186,186,190,179,200,238,234,
      228,226,226,226,220,220,220,218,218,218,216,214,214,214,214,212,212,212,212,214,208,212,207,207,214,208,232,249,243,241,237,230,
      204,212,225,234,241,228,228,230,230,228,228,230,228,226,226,226,225,225,225,225,220,220,225,220,232,227,217,217,152,16,53,53,
      69,86,102,100,101,107,119,126,130,126,126,130,111,109,126,95,87,78,63,43,31,26,16,16,14,13,13,11,8,3,6,3,
      11,4,147,200,190,190,177,198,237,234,228,228,228,226,226,226,226,228,228,228,230,230,230,230,234,234,234,230,234,234,234,234,
      230,239,229,185,209,207,214,200,10,17,15,13,17,17,20,35,40,60,76,87,115,126,139,149,147,147,155,156,159,168,174,174,
      174,174,177,168,167,164,164,174,173,168,174,174,168,168,159,159,155,139,149,139,126,137,137,115,115,112,112,135,112,112,93,112,
      93,93,135,2,209,241,234,234,230,246,244,216,216,218,218,218,219,219,225,225,225,226,226,226,226,228,228,228,228,228,228,228,
      230,230,234,234,230,228,226,228,228,230,230,230,230,228,228,228,228,220,237,238,216,219,232,203,17,135,114,114,93,93,93,112,
      96,102,115,107,107,126,130,134,129,133,143,150,150,157,157,162,170,170,172,175,181,185,176,179,176,175,170,167,170,175,157,157,
      156,150,150,142,145,133,117,122,108,98,80,80,86,72,62,62,50,44,44,44,39,31,35,35,30,35,24,24,30,20,20,20,
      18,17,17,15,31,40,50,52,54,76,65,63,72,72,72,89,80,72,89,80,80,89,80,88,97,97,88,88,108,98,117,117,
      123,131,142,157,162,166,181,195,199,223,247,223,199,187,172,162,150,133,108,103,89,74,66,57,57,53,57,66,66,57,66,60,
      76,74,70,71,83,60,70,60,58,58,70,58,49,49,55,35,49,32,32,55,67,67,67,99,99,144,124,165,178,148,244,253,
      237,232,232,237,246,246,247,250,250,252,252,254,238,195,164,30,49,102,139,139,163,168,209,254,252,249,247,246,243,236,241,238,
      70,166,225,232,232,221,207,190,146,25,14,5,16,23,15,136,238,250,249,247,243,241,237,230,228,225,219,217,214,207,217,229,
      240,231,14,93,64,59,59,56,61,87,81,75,91,77,87,92,91,75,75,63,63,84,63,76,97,116,122,150,162,166,176,191,
      199,228,247,210,195,187,172,166,146,131,117,98,90,90,75,65,63,57,53,43,41,40,29,26,20,17,17,13,32,227,230,232,
      242,230,228,226,226,226,228,226,226,228,230,230,228,230,230,234,230,234,234,234,236,236,239,241,214,217,214,177,0,6,1,4,
      4,1,3,1,30,186,186,186,186,179,200,237,234,226,225,220,220,220,219,218,218,216,214,216,214,214,212,212,214,212,207,207,
      207,207,205,207,207,212,208,229,250,246,241,234,219,205,218,234,241,226,228,226,228,228,228,226,226,226,220,225,220,220,220,220,
      225,220,220,218,230,227,217,221,163,16,53,66,74,86,63,95,111,103,119,130,125,139,134,121,130,111,113,111,109,92,63,54,
      45,40,28,16,14,17,13,8,8,5,3,3,6,11,1,134,190,190,186,88,221,228,225,226,226,225,226,226,226,226,226,228,
      228,228,228,228,230,228,228,228,230,230,230,230,234,237,186,190,200,207,200,9,13,17,13,17,20,20,41,45,53,84,63,102,
      126,130,147,149,155,159,168,164,168,168,168,167,173,173,177,168,173,173,168,174,173,177,177,174,168,168,159,163,149,147,149,139,
      137,137,137,137,137,135,135,137,135,135,135,114,135,135,2,221,243,237,237,234,246,242,208,214,217,217,216,218,218,220,219,219,
      225,225,226,226,226,226,226,228,228,228,228,230,230,230,230,230,226,226,228,230,228,230,230,230,228,228,226,226,226,225,220,238,
      238,218,219,233,211,12,152,114,135,112,112,115,115,96,115,115,126,113,121,128,140,133,151,156,150,157,158,162,167,170,170,175,
      175,175,175,170,162,170,162,170,170,167,157,150,150,150,145,123,128,108,108,90,73,80,89,62,54,57,54,54,44,39,31,31,
      27,27,30,30,22,30,22,20,20,30,20,19,18,17,17,14,29,45,45,52,54,63,65,72,65,77,97,91,81,81,88,90,
      88,88,97,103,88,90,73,108,98,108,117,123,123,131,142,146,166,172,181,195,199,223,247,210,202,187,172,146,25,16,5,5,
      1,36,57,53,54,53,66,66,66,66,69,66,76,66,83,94,83,83,83,60,60,70,70,70,70,70,49,55,55,55,55,55,
      67,67,99,144,144,165,165,178,160,240,255,242,227,232,232,237,238,243,247,249,250,252,254,238,205,137,6,38,69,106,139,155,
      182,136,248,255,250,250,249,247,243,246,242,194,4,15,185,187,131,25,14,6,4,0,1,4,6,7,12,227,249,246,247,246,
      246,241,236,234,230,225,219,218,214,227,221,215,201,0,48,41,49,59,65,68,68,86,89,87,75,77,87,79,86,65,63,84,
      72,65,78,63,5,5,16,25,33,162,181,195,202,226,247,210,202,187,172,162,146,131,110,98,100,88,75,78,76,57,53,38,
      45,40,35,26,20,17,15,13,21,227,232,232,246,226,226,226,226,226,225,225,226,228,226,226,228,228,228,228,228,230,230,230,
      234,234,236,241,217,217,214,177,0,6,1,1,1,3,3,3,1,22,175,179,177,186,170,200,238,230,220,219,220,220,220,220,
      218,218,214,214,214,214,212,212,212,212,207,205,204,207,205,207,207,207,212,208,227,249,246,236,228,208,216,237,243,228,228,226,
      226,226,226,225,220,220,220,220,219,218,218,218,218,219,218,218,228,227,217,227,152,16,53,66,76,72,81,111,103,113,126,126,
      132,134,130,130,130,120,119,109,104,92,79,65,57,38,29,26,24,16,17,13,13,8,7,7,3,3,7,1,126,170,168,200,
      229,228,220,225,220,225,220,226,226,226,226,226,226,226,228,226,226,226,226,226,228,228,228,230,228,232,207,200,190,182,4,10,
      8,15,13,17,20,29,45,54,76,87,92,126,139,138,155,155,159,164,168,168,174,173,168,177,173,177,177,173,173,177,173,173,
      177,182,174,174,168,159,163,168,149,149,149,149,152,149,152,137,135,152,152,135,152,135,135,152,152,12,222,246,239,237,239,249,
      238,208,214,217,214,214,214,218,218,218,219,220,220,225,225,220,226,226,226,228,228,228,228,228,230,230,230,226,228,226,228,230,
      230,228,228,228,228,226,226,226,226,220,220,220,237,237,219,227,233,211,47,152,135,135,112,112,115,96,115,115,126,126,132,129,
      143,142,151,150,150,158,161,161,162,162,162,167,162,162,162,167,167,157,162,167,157,150,150,150,150,143,117,117,128,108,100,75,
      81,75,62,54,43,52,50,50,44,37,31,27,24,24,24,20,22,20,19,19,22,19,19,14,14,18,17,15,29,45,52,52,
      57,63,63,72,81,97,97,97,103,103,88,103,108,103,103,103,98,98,98,98,108,108,117,131,123,131,146,157,162,172,181,195,
      199,223,247,210,202,191,172,200,229,229,227,227,227,173,27,66,53,53,66,70,66,66,66,69,69,69,93,83,69,94,83,70,
      70,83,83,93,85,70,70,70,85,55,85,67,99,144,144,124,165,178,196,160,231,255,244,227,232,232,232,232,237,241,243,246,
      249,252,238,216,137,4,29,31,76,126,155,182,136,229,255,252,252,250,249,247,249,247,207,37,4,1,0,0,0,5,5,11,
      11,11,6,3,8,0,197,243,241,243,246,246,243,241,241,237,234,228,219,218,229,212,183,99,0,20,26,26,41,59,56,68,
      79,65,75,75,68,75,75,75,86,86,86,86,86,86,65,149,229,229,229,229,229,207,166,191,202,220,246,210,202,187,172,162,
      131,123,123,104,90,77,75,86,63,62,53,46,41,29,26,20,17,17,15,13,21,232,234,237,246,226,226,225,219,219,220,225,
      226,226,226,225,226,226,226,226,226,228,228,230,230,230,234,241,217,217,217,190,0,6,1,6,3,1,3,1,3,1,11,173,
      186,177,186,173,190,238,230,220,225,219,219,218,218,218,214,214,212,212,212,212,207,207,207,207,204,204,204,207,207,205,205,207,
      205,221,249,247,237,228,216,241,243,225,226,225,226,225,220,220,220,218,219,218,218,218,218,218,218,218,218,217,227,227,221,227,
      171,16,83,66,76,102,95,101,104,130,139,130,138,132,138,140,134,130,130,119,130,106,100,92,78,57,43,34,29,22,16,14,
      13,11,5,5,6,1,4,6,0,139,207,207,232,228,220,220,220,225,220,225,225,225,225,226,225,226,226,226,225,226,226,228,
      228,228,226,225,226,232,207,212,200,10,10,8,8,10,17,17,26,45,52,76,86,105,113,125,147,155,155,159,159,168,168,168,
      177,177,177,177,177,177,182,177,177,177,173,177,182,177,177,173,168,164,168,163,155,149,152,149,152,152,152,152,152,152,152,165,
      152,165,171,180,47,229,249,241,241,243,249,238,205,217,214,214,214,214,217,217,217,218,219,220,219,225,225,225,225,226,228,228,
      228,228,228,228,230,230,226,226,226,230,228,228,228,230,228,226,226,226,226,225,220,220,218,220,216,238,237,225,232,240,203,135,
      165,152,135,137,112,115,115,113,132,132,140,140,140,143,143,145,142,150,161,157,157,157,162,157,161,161,157,161,162,157,161,157,
      146,150,150,133,133,117,98,117,108,98,56,80,72,56,54,43,43,44,36,50,31,27,28,24,22,20,16,19,19,19,19,19,
      19,14,16,18,15,18,15,18,35,39,52,54,62,63,72,56,97,100,88,90,103,108,108,97,108,122,108,108,108,108,108,98,
      98,117,117,117,131,131,146,157,166,172,181,195,199,223,247,210,202,191,136,207,236,230,228,228,228,186,23,66,54,66,53,60,
      66,66,71,69,69,69,83,93,93,93,93,83,93,70,93,93,85,85,85,85,85,114,114,114,144,144,165,160,178,196,184,231,
      255,248,227,227,227,232,227,234,237,237,241,246,249,221,205,144,0,22,22,45,102,149,182,174,198,254,254,252,252,250,250,252,
      249,200,6,0,4,15,14,14,14,11,11,7,6,8,7,11,0,146,238,241,234,239,241,243,241,241,239,236,234,228,227,229,
      212,174,21,1,15,17,20,26,38,48,59,61,65,75,87,77,77,68,65,75,75,75,91,91,86,86,57,163,230,234,230,234,
      236,212,172,191,202,220,246,210,195,187,172,166,146,131,117,98,90,92,79,65,59,51,45,45,41,29,26,30,17,10,17,10,
      21,229,237,238,246,220,225,219,220,219,219,220,220,220,220,220,225,226,220,226,226,226,226,228,228,230,230,239,217,217,218,194,
      0,6,1,1,1,3,1,1,1,3,1,6,168,186,186,186,179,190,238,228,218,225,218,218,218,217,214,212,212,212,212,212,
      207,207,205,204,204,204,205,204,204,207,207,205,207,205,217,249,249,239,218,239,241,220,225,220,220,225,220,218,220,218,218,218,
      216,218,216,217,217,214,217,214,227,232,219,227,180,16,69,76,84,94,102,111,120,132,130,132,129,138,134,138,139,147,147,140,
      130,109,113,107,87,61,57,52,31,24,16,19,14,13,8,8,3,3,1,6,0,174,214,214,238,228,218,220,219,220,220,220,
      220,220,225,220,225,225,225,225,220,226,225,225,226,225,220,225,226,230,212,212,200,2,17,13,13,15,17,30,39,50,74,86,
      97,106,120,138,147,155,159,159,168,168,168,173,177,173,177,177,177,186,186,186,186,173,177,186,186,177,177,168,174,174,163,163,
      163,163,149,152,163,152,152,152,165,171,165,180,180,180,178,47,231,249,246,243,246,252,238,202,217,212,212,214,214,214,214,214,
      216,218,218,218,219,220,219,220,225,226,226,226,228,228,228,230,228,226,226,228,226,226,226,228,228,228,228,228,226,226,226,226,
      225,220,218,218,218,216,237,237,227,233,240,211,148,165,152,135,137,137,137,115,139,132,132,134,147,140,143,133,142,150,150,157,
      150,157,157,150,157,161,161,157,156,157,150,142,142,150,123,125,125,108,108,119,100,75,56,56,63,63,43,36,36,34,31,31,
      27,27,30,22,19,16,14,17,18,17,17,19,19,17,19,15,18,17,17,15,30,35,36,52,54,57,72,72,80,97,116,103,
      108,108,108,128,128,117,123,123,123,117,108,117,98,123,131,123,131,142,146,157,162,172,187,195,199,223,246,210,195,187,172,157,
      98,73,56,25,25,51,54,60,52,58,60,60,60,66,66,83,83,93,94,94,93,94,83,94,93,93,93,93,93,114,114,114,
      114,114,144,144,144,165,160,178,196,184,213,255,248,227,227,227,227,227,232,234,234,234,241,247,209,181,18,0,11,11,19,36,
      94,139,174,136,248,254,250,250,252,252,254,249,198,200,198,182,23,0,1,35,70,22,19,14,14,14,14,11,2,227,243,228,
      234,234,237,239,241,239,239,239,237,234,238,217,190,21,1,6,6,15,20,26,34,38,69,63,61,77,87,87,77,77,86,75,
      68,68,72,63,84,75,91,89,89,72,88,131,162,172,181,187,195,216,246,210,202,187,172,166,146,131,117,98,90,97,65,59,
      57,54,41,34,40,35,20,20,17,21,15,10,55,238,239,242,246,220,219,219,219,219,220,219,218,220,219,220,220,220,225,226,
      225,226,226,226,226,226,226,237,219,218,219,200,0,7,4,1,1,1,6,1,1,1,3,3,7,173,190,186,190,177,190,229,
      228,218,219,218,217,214,212,212,212,212,212,208,207,207,207,204,204,204,204,204,204,204,204,207,207,212,212,217,249,249,226,234,
      238,220,225,220,220,220,219,218,218,218,216,217,214,214,216,214,214,217,214,214,227,232,227,233,171,16,71,76,63,102,106,115,
      126,130,130,125,138,138,127,140,147,151,140,140,134,130,130,111,92,92,78,53,34,31,29,27,16,14,11,8,3,6,6,6,
      0,182,219,218,238,228,218,220,218,218,218,218,218,219,220,219,220,225,220,225,225,225,225,220,219,220,219,225,218,227,212,217,
      200,4,13,13,15,16,26,39,45,53,83,105,109,126,130,140,155,155,151,168,168,173,174,177,177,186,177,186,186,186,179,186,
      177,177,186,186,182,177,174,182,174,164,163,168,163,163,163,163,152,152,171,165,171,180,180,178,192,192,148,244,250,247,246,247,
      252,229,205,214,212,207,208,212,214,214,214,214,217,218,218,218,219,219,219,225,225,226,226,226,226,228,228,226,226,226,226,226,
      226,228,226,225,226,226,228,228,226,226,225,220,225,219,218,218,218,214,216,238,238,227,233,240,196,148,165,152,152,137,137,137,
      139,139,132,132,147,134,147,143,141,142,150,150,146,150,142,150,157,150,150,156,150,143,133,133,142,123,117,108,110,103,100,100,
      75,51,56,51,51,43,36,23,36,31,23,26,35,24,22,20,16,14,19,18,18,17,18,19,19,30,19,18,18,14,18,17,
      26,31,31,50,52,54,53,62,80,97,103,103,108,117,122,128,140,133,133,123,133,133,123,123,117,123,123,131,131,142,157,162,
      162,172,187,195,199,223,246,210,195,181,166,146,73,73,25,25,25,25,50,50,50,52,53,60,66,57,60,83,83,94,83,94,
      93,83,93,83,93,112,93,112,114,114,114,114,144,114,144,165,165,160,178,196,184,213,255,251,227,227,227,227,227,227,228,232,
      232,237,242,209,146,18,3,14,11,13,16,29,53,137,25,240,254,249,249,250,250,254,247,177,202,217,226,237,238,229,198,33,
      2,38,53,23,31,29,43,0,207,243,225,225,228,234,234,237,239,241,241,239,237,241,227,200,9,4,6,3,6,13,14,16,
      31,38,53,51,65,87,77,75,80,75,72,68,65,78,57,54,62,57,78,91,51,56,73,73,82,162,172,181,195,216,246,210,
      202,191,172,162,146,131,117,98,100,81,68,65,53,46,38,34,29,26,20,20,17,15,15,15,21,238,241,242,246,218,219,218,
      219,219,218,218,218,218,218,220,219,225,220,220,220,225,225,226,226,226,226,237,225,225,225,204,0,7,1,6,1,3,4,4,
      3,1,4,6,3,7,173,190,186,186,179,190,229,226,216,218,214,214,212,212,212,207,207,212,207,207,202,204,204,204,204,197,
      197,204,204,207,207,207,212,212,208,242,246,234,241,218,220,219,219,218,218,218,218,218,217,216,217,214,214,214,214,214,214,214,
      227,232,227,233,180,16,83,57,86,87,105,126,111,130,139,132,147,138,141,143,143,155,147,143,147,138,130,130,113,100,68,66,
      54,54,45,29,28,17,8,8,8,3,1,6,0,190,225,225,243,227,216,218,218,218,218,218,219,218,218,218,219,218,219,220,
      225,225,225,220,219,219,219,218,216,227,217,217,209,2,15,17,17,24,40,46,60,78,102,115,115,109,130,147,155,159,159,168,
      173,173,177,182,186,186,186,190,190,186,186,190,186,186,177,177,177,177,177,177,174,174,174,163,163,171,163,171,171,165,180,180,
      178,192,192,196,196,178,244,252,249,247,249,252,229,214,214,207,207,208,212,212,212,212,212,214,216,217,218,218,218,218,220,225,
      220,225,226,220,228,228,220,226,225,226,226,226,226,226,228,226,226,225,226,226,226,226,226,225,220,220,218,217,216,214,214,214,
      238,238,232,233,240,196,165,165,171,152,152,152,137,139,132,132,132,140,140,141,142,143,143,143,133,140,145,145,142,145,145,145,
      133,129,129,133,128,117,104,101,88,80,91,75,63,63,43,43,36,23,31,23,31,35,23,24,22,20,20,22,19,19,19,19,
      19,30,19,19,30,18,14,18,18,18,18,17,30,28,31,44,52,66,62,54,72,88,103,103,108,122,133,133,140,133,142,133,
      123,142,142,142,131,142,131,131,131,131,157,162,166,172,187,195,199,223,246,210,195,187,162,173,198,198,198,198,198,149,50,62,
      54,58,60,66,66,69,83,66,83,83,94,112,94,94,93,93,112,93,114,114,114,114,135,135,144,144,165,160,178,178,196,184,
      213,254,254,233,227,221,219,219,227,225,227,228,237,242,209,131,15,1,11,13,14,16,26,40,112,13,211,254,243,241,246,247,
      252,242,187,31,212,219,216,226,239,247,249,249,231,163,22,58,28,37,1,174,241,229,218,225,228,228,230,234,237,241,239,239,
      243,227,209,9,4,4,1,6,5,14,19,28,29,38,53,59,61,72,87,72,75,75,91,91,77,86,65,84,63,76,66,102,
      198,198,198,198,200,186,162,181,195,216,247,210,202,191,172,166,146,142,117,108,88,77,86,57,43,46,45,31,39,26,20,20,
      17,15,15,21,32,242,242,246,242,218,218,218,218,218,216,214,218,218,218,219,218,220,220,220,219,220,225,220,225,225,225,237,
      226,225,228,204,0,10,3,3,3,4,4,4,1,3,4,1,3,3,3,168,190,186,186,186,190,229,225,216,217,212,214,212,
      212,207,207,207,205,207,204,204,204,204,204,204,204,204,204,204,207,207,207,212,212,208,238,246,232,217,218,218,218,218,216,218,
      216,216,218,214,214,214,214,214,214,214,214,212,227,233,227,233,192,12,83,71,96,102,105,109,139,139,149,139,140,140,140,151,
      151,155,147,147,140,138,134,138,120,101,102,86,63,54,50,36,31,16,14,11,6,6,3,15,0,198,230,228,242,225,216,216,
      217,216,216,218,218,218,218,218,218,218,220,225,219,220,218,219,218,219,218,216,216,227,221,217,209,1,17,17,20,29,45,53,
      66,94,102,115,116,130,147,155,159,168,164,168,173,177,177,186,186,186,186,185,190,186,186,186,190,186,177,177,177,182,182,174,
      174,168,163,163,163,171,171,171,180,180,180,192,192,196,196,203,196,244,254,250,249,252,252,232,217,217,212,207,207,207,207,212,
      207,212,214,214,217,217,216,217,218,219,219,219,220,225,220,230,229,200,228,220,226,220,226,226,226,226,226,228,228,226,226,226,
      226,225,220,225,220,218,216,217,214,214,208,208,208,238,238,233,242,240,196,165,180,165,152,152,137,139,139,139,139,141,140,147,
      140,138,140,138,129,129,142,133,133,133,133,128,123,125,117,117,108,90,90,88,91,75,72,51,57,43,50,36,36,36,31,31,
      28,35,27,24,22,24,22,20,22,20,22,19,30,30,22,22,24,30,19,19,19,19,19,14,20,24,35,31,38,43,54,74,
      62,72,97,103,103,108,128,133,145,145,142,150,146,146,142,142,146,142,131,131,131,146,157,162,166,172,187,195,199,223,246,210,
      199,187,136,207,241,239,236,236,236,200,14,76,58,53,53,66,69,83,71,76,69,83,94,83,93,93,93,93,112,93,114,135,
      114,135,144,144,165,165,178,178,184,196,201,213,251,255,233,227,227,215,227,227,225,227,225,230,238,200,123,11,3,6,11,14,
      20,35,31,70,40,171,250,246,234,239,241,249,238,172,62,4,126,227,234,236,241,246,247,250,252,247,165,7,35,18,5,238,
      238,216,225,225,225,226,230,232,236,237,239,243,229,221,9,4,4,3,3,3,8,17,20,29,34,34,53,64,61,65,65,92,
      100,95,92,92,87,91,87,94,80,75,43,163,236,236,236,239,241,214,136,187,195,220,246,210,202,187,172,166,146,142,117,108,
      88,77,65,57,53,52,34,34,29,35,20,20,14,15,15,15,21,244,246,247,247,216,218,218,217,214,214,217,217,218,218,218,
      218,218,218,219,220,220,220,219,225,225,218,237,228,226,228,207,0,10,6,4,6,4,6,3,4,3,1,1,1,1,3,1,
      164,190,186,186,179,190,229,226,208,214,212,212,212,207,207,207,204,204,205,204,204,197,204,204,197,204,204,204,204,204,207,207,
      212,214,208,238,232,214,217,218,218,217,214,217,217,214,216,214,214,214,214,208,212,214,214,212,227,238,233,233,192,16,83,71,
      79,102,106,126,126,147,149,155,147,155,151,147,147,155,155,151,147,147,147,134,134,121,111,91,84,74,66,50,31,24,14,5,
      5,7,3,15,0,198,234,234,246,225,214,217,214,214,217,216,218,218,218,218,218,218,219,218,218,218,218,218,218,218,216,217,
      214,227,225,219,215,3,20,30,29,45,48,66,84,102,105,126,139,147,151,159,159,174,168,168,173,186,186,186,186,190,186,190,
      185,186,190,190,185,186,186,186,182,186,182,168,174,163,174,163,171,171,180,180,180,178,192,196,196,211,211,201,248,254,252,252,
      254,254,232,217,219,214,212,207,207,207,207,205,207,212,214,214,214,214,214,217,218,218,218,218,219,218,230,229,116,117,221,230,
      220,226,225,226,226,226,226,226,226,228,226,225,226,225,220,220,218,218,216,214,214,214,212,212,208,208,238,238,233,240,240,178,
      178,180,171,152,152,152,139,149,139,132,139,140,138,132,138,125,138,129,128,125,138,125,110,108,108,117,125,108,90,97,88,80,
      72,65,51,62,54,43,36,36,36,37,37,28,37,28,27,23,24,24,22,20,22,20,22,30,30,24,27,27,24,30,30,30,
      30,30,19,17,30,24,28,28,39,45,52,54,62,62,72,89,103,103,108,129,133,143,150,156,157,157,158,156,150,157,157,146,
      146,157,162,162,170,176,187,195,199,223,247,210,195,187,166,185,202,191,181,172,172,102,34,45,45,52,53,53,76,71,83,69,
      83,94,71,93,102,112,96,112,112,114,114,135,135,144,144,165,178,178,178,184,196,201,213,251,255,240,233,227,227,227,219,225,
      227,225,230,229,182,16,9,3,5,8,13,14,24,39,58,102,12,244,247,228,237,239,243,227,136,18,11,26,5,190,243,243,
      246,247,247,246,239,243,238,126,137,2,229,247,218,219,218,219,219,225,228,228,234,236,246,229,221,42,0,10,1,3,6,8,
      13,14,26,31,40,45,53,69,57,63,87,92,92,92,91,77,91,87,75,86,102,91,91,130,185,181,185,187,197,187,176,191,
      195,220,246,210,195,187,181,162,146,142,128,98,90,81,65,76,57,46,34,39,29,35,26,17,17,17,21,15,21,244,247,244,
      247,208,217,217,214,214,214,214,217,216,217,214,218,218,218,218,218,218,218,219,219,218,216,237,230,228,230,209,0,15,6,6,
      6,6,3,3,6,3,1,3,1,3,1,3,1,168,189,186,190,190,186,229,225,208,214,212,207,207,205,205,204,204,204,204,
      204,204,197,204,197,197,204,197,204,204,207,207,212,212,214,208,214,214,217,217,217,217,216,214,217,214,214,214,214,214,214,212,
      212,212,214,207,227,238,233,238,196,12,83,79,96,102,115,130,139,139,147,147,155,155,155,155,155,151,151,155,147,151,147,147,
      139,134,126,100,100,89,62,52,45,28,16,13,13,8,7,15,0,209,239,236,247,221,216,214,214,216,214,214,217,218,218,216,
      218,219,218,218,214,214,214,217,217,214,214,214,208,232,227,227,221,2,26,35,31,45,53,69,94,91,111,130,139,147,155,159,
      168,173,168,173,177,186,186,186,186,190,190,190,190,190,189,186,186,190,186,186,182,182,174,174,174,174,171,174,171,171,180,180,
      192,192,196,196,211,211,213,251,255,254,254,254,254,232,219,219,217,212,212,212,212,207,207,207,212,212,207,212,214,212,214,214,
      217,218,217,218,214,228,229,173,131,175,191,225,230,220,226,226,226,226,226,226,226,226,226,226,220,220,225,220,219,218,218,217,
      214,212,212,212,212,212,208,238,238,233,248,240,178,178,180,165,163,152,137,139,139,139,132,132,132,125,130,129,125,125,110,110,
      120,104,104,104,110,104,100,97,88,92,73,72,63,51,53,54,50,44,36,36,36,31,44,37,35,37,27,35,27,24,24,24,
      27,30,35,35,35,30,30,28,24,30,35,30,30,30,18,18,14,16,24,27,37,39,50,54,54,74,84,80,88,88,108,110,
      128,133,142,146,161,161,167,162,161,161,162,162,157,162,162,166,166,176,187,195,199,223,246,210,195,181,172,146,73,73,51,36,
      27,50,53,60,53,54,60,60,66,69,71,69,83,94,93,96,94,96,112,112,112,135,114,135,144,144,165,178,178,178,196,201,
      213,213,251,255,244,233,232,227,227,227,227,219,225,232,229,114,214,194,0,4,6,8,14,22,29,60,137,2,231,250,225,225,
      232,238,214,131,18,5,11,5,10,0,221,249,247,247,247,243,237,228,237,212,2,221,250,227,216,218,218,219,219,225,225,228,
      228,241,238,221,144,0,7,3,3,6,8,13,14,22,26,39,38,53,43,53,59,72,87,77,92,91,92,87,91,75,89,65,
      72,84,86,89,44,50,62,73,73,146,166,185,195,220,246,210,195,187,172,166,146,131,117,98,98,88,89,63,43,43,38,39,
      39,35,30,20,17,15,21,21,21,244,249,248,247,208,217,212,212,212,212,214,214,214,214,214,217,216,218,216,218,218,218,218,
      216,217,216,237,234,232,234,209,0,15,3,5,7,7,6,3,3,3,1,1,1,1,1,4,6,1,168,194,190,190,186,185,
      229,225,208,212,212,207,204,204,204,204,204,204,204,204,200,197,200,197,200,204,204,204,204,205,207,212,212,212,212,212,214,214,
      214,214,217,214,214,214,214,214,214,208,214,212,212,212,212,207,227,238,233,238,196,12,83,87,87,107,113,126,139,149,147,151,
      159,159,159,155,151,151,155,155,155,155,140,147,147,120,126,119,115,86,63,62,50,39,24,14,13,11,11,18,0,209,241,239,
      247,225,214,214,212,214,214,214,216,217,214,217,217,214,214,217,214,214,216,214,214,214,214,214,207,227,232,227,221,12,35,35,
      34,60,66,84,91,105,119,134,147,147,155,159,168,174,173,177,177,173,173,177,186,186,190,190,190,190,190,190,190,186,177,174,
      182,182,174,182,182,174,171,171,171,180,180,192,192,196,196,211,213,224,254,255,254,254,255,254,233,227,227,217,217,212,212,212,
      207,207,207,207,207,207,212,212,212,214,214,214,217,214,217,208,227,229,156,156,116,157,190,194,225,234,226,226,226,226,225,226,
      226,225,226,226,225,225,220,218,219,218,214,214,214,212,208,207,212,212,207,207,238,242,233,248,240,165,192,180,165,163,152,139,
      137,139,132,139,126,125,121,130,125,110,104,104,100,90,100,103,100,81,97,97,75,72,56,62,54,57,54,43,50,36,31,31,
      31,31,37,35,37,27,27,28,26,24,29,35,35,35,35,30,35,30,37,35,24,35,35,30,30,30,19,19,17,19,20,27,
      28,37,36,36,50,54,74,89,89,91,97,108,116,128,145,156,150,157,161,167,170,162,162,162,166,162,166,166,176,176,187,191,
      202,223,246,210,199,181,172,146,131,98,88,80,72,57,66,66,60,57,53,53,69,69,53,71,94,83,96,93,112,115,112,112,
      114,135,135,144,165,165,165,178,184,196,201,213,213,251,255,248,238,233,233,227,227,225,219,219,228,221,33,185,219,237,190,0,
      18,14,26,29,53,137,12,222,252,225,220,228,227,175,16,1,7,5,8,3,6,0,82,243,249,247,243,237,228,220,225,218,
      180,250,238,220,219,218,218,218,218,219,225,225,232,229,219,144,0,9,4,3,3,8,13,14,19,28,29,44,50,38,53,62,
      59,87,87,91,100,90,92,92,87,75,75,86,72,56,72,84,91,103,116,133,131,157,166,187,195,226,246,210,195,187,176,162,
      146,131,117,110,90,81,72,65,43,52,45,31,29,26,26,30,17,17,17,21,21,244,249,248,247,208,212,212,212,208,212,212,
      214,214,214,216,214,217,217,216,214,216,217,214,214,214,214,237,236,234,236,209,0,18,8,8,8,8,7,7,6,3,1,3,
      1,4,1,1,4,3,4,174,194,190,190,186,186,229,225,205,207,207,204,204,204,204,204,204,204,200,200,197,197,204,204,197,
      204,207,204,204,207,207,212,212,212,212,214,214,214,214,217,214,217,214,214,214,214,212,214,214,212,212,212,205,221,238,233,242,
      196,12,96,79,87,95,111,126,139,149,147,155,155,159,156,153,159,155,159,159,155,149,147,140,147,139,130,139,119,92,102,63,
      53,44,26,16,17,18,14,30,0,221,241,241,249,221,208,214,214,214,214,214,214,214,214,214,212,208,214,214,214,214,214,217,
      214,214,214,214,205,229,233,233,222,12,49,29,41,60,76,86,102,111,147,147,151,153,155,168,168,173,177,173,177,186,186,186,
      186,185,190,190,185,186,186,186,186,186,186,182,182,182,174,182,171,174,171,171,180,180,192,192,196,203,211,213,231,254,255,255,
      254,255,254,242,233,227,219,217,217,212,212,207,207,207,207,207,207,207,208,212,212,214,214,214,214,217,214,229,229,131,158,140,
      56,142,175,194,194,225,230,226,226,226,225,226,226,226,225,225,225,225,219,218,218,218,214,214,214,212,212,207,207,207,207,207,
      207,238,242,240,248,240,148,192,180,152,152,152,152,132,139,126,121,130,121,104,104,104,104,101,92,97,81,100,91,75,89,72,
      63,63,57,53,51,54,52,50,44,44,36,31,31,31,27,28,28,28,24,28,28,28,28,35,27,29,31,37,37,35,35,37,
      28,35,37,37,35,30,30,22,17,20,20,27,37,29,31,44,50,50,50,74,84,63,72,80,103,108,123,133,142,157,161,162,
      170,166,166,162,166,166,166,172,176,176,187,195,199,210,246,223,195,187,166,146,123,88,56,63,51,57,66,66,66,66,60,64,
      66,69,69,78,78,96,94,112,96,112,114,135,114,135,144,144,165,178,178,178,196,201,213,224,251,255,248,242,238,233,232,227,
      227,227,219,232,209,33,189,217,219,238,246,182,5,66,29,29,85,1,211,252,225,218,227,209,98,6,4,3,3,5,11,8,
      11,13,13,229,243,239,237,228,225,216,225,228,249,249,226,226,219,220,218,218,218,218,216,227,229,214,152,0,7,1,3,6,
      7,11,13,16,28,31,31,44,50,52,53,57,63,75,75,92,95,95,81,77,75,77,75,72,72,65,56,63,72,80,100,117,
      131,146,166,187,199,228,243,199,202,187,172,162,146,133,128,104,90,81,65,63,53,53,34,29,29,26,20,30,20,15,17,21,
      32,248,248,250,244,205,212,212,212,212,212,214,212,212,214,214,214,214,214,214,214,214,214,214,214,217,208,237,237,232,237,209,
      0,19,11,11,11,11,11,11,8,3,6,3,3,1,1,1,3,6,7,3,177,194,186,186,186,186,229,227,205,207,204,204,
      204,204,204,200,204,197,204,200,200,197,204,204,204,204,207,207,205,207,212,212,214,208,212,214,214,217,217,218,217,214,214,214,
      214,214,212,212,212,212,212,207,227,242,233,242,196,12,93,96,102,87,111,126,134,139,147,155,153,164,164,168,164,159,168,159,
      155,151,147,147,147,140,140,134,120,109,92,84,76,43,36,31,28,14,14,30,0,221,246,243,249,219,208,214,214,212,214,214,
      214,214,214,212,208,214,212,214,214,214,214,214,214,212,212,212,208,232,233,233,233,1,49,40,45,66,86,102,126,130,140,140,
      147,159,159,168,173,168,174,177,174,177,177,177,186,186,186,190,179,190,186,186,186,186,190,182,182,174,174,182,171,171,171,171,
      180,192,192,196,203,213,213,224,255,255,255,255,255,254,242,233,232,227,221,217,217,212,207,207,207,207,207,207,207,207,212,212,
      214,214,214,214,217,208,229,229,136,170,156,108,80,157,175,190,194,190,228,230,226,226,226,226,226,226,226,225,220,219,220,218,
      214,214,218,214,208,212,212,207,207,207,207,207,204,207,242,242,240,248,240,148,178,180,165,152,152,137,137,126,126,126,113,107,
      106,95,81,97,92,95,81,92,72,61,78,63,53,43,52,53,60,54,45,36,45,36,40,44,31,28,28,31,35,28,29,28,
      31,28,29,35,39,31,44,31,35,37,49,37,37,37,35,35,35,30,30,30,17,17,20,24,28,29,31,31,44,50,50,58,
      74,62,72,89,97,103,108,128,133,142,157,170,170,172,176,172,166,166,166,172,172,176,187,191,205,210,246,223,199,187,172,146,
      123,88,73,56,63,57,57,54,53,53,69,57,66,83,78,79,83,93,96,112,112,112,112,112,135,144,165,165,165,178,184,196,
      201,213,224,251,255,252,244,242,242,233,232,232,227,232,232,198,62,190,204,217,225,225,247,250,114,48,59,94,31,180,250,232,
      219,221,174,0,0,7,18,5,14,14,14,11,5,15,0,221,249,230,226,219,218,216,237,252,254,236,230,226,225,218,217,216,
      214,214,219,229,208,163,0,7,3,6,10,8,13,14,22,27,27,31,31,50,43,54,53,61,75,87,81,91,92,81,77,77,
      81,91,86,68,84,63,63,63,72,81,103,123,131,157,172,189,195,234,241,199,195,181,172,162,146,133,125,98,101,92,72,65,
      59,52,52,40,29,29,30,26,17,17,17,21,30,248,248,251,242,205,212,212,207,212,212,212,212,214,214,214,214,214,214,214,
      212,214,214,214,214,214,212,237,237,232,237,221,0,17,5,11,14,11,13,15,11,5,6,6,3,1,4,1,3,4,6,7,
      4,168,194,186,190,190,190,229,227,202,207,204,204,204,204,204,200,200,200,197,200,197,204,204,204,207,204,207,207,207,212,212,
      214,214,214,214,217,217,218,217,218,217,217,214,214,214,214,212,212,214,212,207,221,238,233,240,211,12,93,83,96,115,106,126,
      139,134,147,151,168,164,168,168,168,174,168,159,145,143,147,151,151,147,147,130,130,111,105,102,86,54,52,45,29,19,17,55,
      0,222,246,246,250,217,212,212,212,212,214,214,212,212,208,212,212,212,212,214,214,214,214,217,212,207,207,212,204,229,233,233,
      231,12,70,41,53,71,102,115,139,134,147,151,155,151,159,168,168,168,177,177,177,186,173,174,177,186,186,186,179,186,179,182,
      186,186,182,182,174,174,182,174,171,171,180,180,180,192,196,196,211,213,231,254,255,255,255,255,254,244,238,233,227,227,219,217,
      212,212,212,212,212,212,207,207,207,212,212,212,212,214,212,214,207,229,221,131,170,170,150,50,0,147,185,190,197,194,200,230,
      234,226,228,226,226,226,225,225,225,219,219,218,217,214,214,214,212,212,212,212,207,207,207,207,207,197,207,242,240,240,251,231,
      148,192,165,171,152,152,149,137,115,126,107,106,102,87,95,91,77,86,79,86,59,59,84,74,46,50,54,60,50,52,45,36,
      45,45,44,39,29,31,31,31,34,39,35,29,29,29,39,40,45,39,40,34,37,39,49,39,39,37,37,35,30,30,30,30,
      15,14,14,19,22,27,26,29,36,31,44,43,54,54,74,89,88,100,98,108,128,142,142,157,170,170,176,172,175,172,175,172,
      176,176,187,195,202,210,246,223,199,187,172,157,123,88,88,72,51,62,62,54,54,66,53,69,78,71,79,96,93,112,115,112,
      112,112,135,135,135,144,165,165,178,178,196,201,213,224,251,255,254,248,249,242,238,238,237,232,238,229,198,204,204,207,212,217,
      225,227,232,246,152,13,112,56,165,248,239,218,198,137,221,221,163,0,0,18,39,29,29,28,27,24,6,67,238,228,225,225,
      226,237,250,254,241,236,230,228,225,218,217,217,214,218,229,207,174,0,6,1,3,8,8,13,14,16,27,27,31,31,39,50,
      50,54,57,65,68,92,87,91,87,77,95,92,81,77,56,68,72,75,75,75,81,97,98,123,146,162,172,191,199,236,239,199,
      195,181,166,157,142,123,117,98,90,73,81,75,51,62,52,40,34,35,26,20,20,17,30,21,21,248,251,251,242,205,212,207,
      207,212,207,207,212,212,212,214,212,214,214,212,212,208,212,214,214,212,205,237,237,232,237,215,0,30,11,14,13,14,18,18,
      13,11,8,8,6,6,3,1,1,4,4,6,6,4,174,194,186,190,190,186,229,221,202,207,207,204,204,204,200,200,200,197,
      200,200,204,204,204,207,207,207,207,207,212,212,212,214,217,217,218,218,218,218,218,218,214,217,214,214,214,212,212,212,212,207,
      221,242,233,244,201,33,112,96,96,107,126,130,130,138,140,153,159,168,168,168,168,168,159,159,159,151,159,151,151,155,147,138,
      130,111,106,92,72,86,54,38,40,24,14,49,0,222,247,246,250,217,214,207,208,212,208,212,207,207,207,212,207,207,212,212,
      212,212,212,212,207,207,207,207,205,232,233,233,231,23,64,48,79,87,105,126,139,139,149,151,155,159,159,168,174,174,173,177,
      174,177,182,186,186,186,186,177,186,177,177,186,186,182,177,182,174,182,182,182,180,180,180,180,192,192,196,211,201,224,254,255,
      254,255,255,254,248,242,233,232,227,227,217,217,212,212,212,212,212,207,207,207,207,212,212,212,212,212,212,207,229,221,131,173,
      167,170,108,1,4,7,177,194,200,200,194,204,232,234,226,226,226,226,225,225,219,225,220,219,218,217,214,214,214,212,214,212,
      207,207,207,207,204,207,204,212,242,240,240,251,231,148,192,165,171,152,152,137,137,115,107,106,87,87,87,79,87,86,63,76,
      57,57,43,53,54,54,52,58,52,38,45,52,52,38,34,40,39,31,34,34,31,34,39,44,50,36,45,45,31,40,40,44,
      39,58,44,39,49,39,31,37,35,30,30,30,13,17,17,30,22,27,24,27,35,27,31,44,50,43,51,56,72,97,103,104,
      98,123,142,142,162,170,166,172,175,166,172,176,176,181,187,195,202,210,243,234,199,187,172,162,131,98,88,75,62,57,54,66,
      57,53,53,78,76,71,96,96,96,112,112,112,112,114,135,135,144,144,165,178,178,196,201,213,224,251,255,252,251,250,247,242,
      242,238,238,242,229,47,174,225,217,217,218,225,225,228,230,212,21,15,5,114,244,241,204,114,0,0,164,228,232,229,188,1,
      2,84,94,53,45,37,22,1,0,147,194,212,221,232,252,247,239,236,230,230,226,219,218,214,217,229,205,168,0,6,4,6,
      3,5,13,14,18,16,28,37,39,36,45,52,52,53,57,57,86,87,95,87,92,92,100,77,92,91,86,75,91,81,80,86,
      81,90,108,123,146,162,172,189,199,239,236,199,187,181,166,157,142,131,117,98,90,81,77,56,57,57,45,40,40,35,30,20,
      17,17,17,32,32,248,251,251,244,199,212,207,212,207,212,208,207,207,212,207,212,212,208,212,208,212,212,208,212,208,202,232,
      232,232,238,221,0,21,18,13,17,14,14,14,13,13,11,15,8,3,4,3,1,1,1,4,6,6,4,174,200,190,190,190,
      190,229,221,202,207,207,200,204,204,204,200,204,197,204,204,204,204,204,207,207,212,212,214,214,214,214,217,218,218,218,219,219,
      218,218,218,217,214,214,208,212,207,212,212,207,221,242,233,248,201,33,135,96,115,113,126,120,130,139,147,147,159,168,159,168,
      168,164,168,159,155,155,159,159,155,151,147,134,130,126,81,105,91,79,57,46,34,26,20,55,1,222,250,247,250,221,208,207,
      207,207,207,204,207,205,207,207,208,207,212,212,207,212,212,207,207,207,207,212,204,229,233,240,240,12,96,64,79,96,115,126,
      139,147,138,151,155,155,159,174,174,173,168,168,177,177,182,186,182,177,182,177,182,177,182,182,177,182,177,174,174,182,182,180,
      171,180,180,192,192,196,203,201,231,254,254,254,254,255,254,248,242,233,233,227,227,227,219,217,217,212,214,214,212,212,212,207,
      207,207,207,212,212,207,205,229,221,98,173,167,173,134,1,6,6,5,23,189,197,200,197,200,204,237,234,226,225,226,226,226,
      225,219,220,219,219,218,217,217,214,212,214,212,212,207,207,207,207,204,207,197,212,242,240,240,251,222,178,178,165,152,152,135,
      115,115,107,102,87,96,79,96,78,61,59,66,57,54,57,66,53,52,52,46,52,45,45,52,45,40,44,44,44,36,45,36,
      36,45,38,52,46,45,52,45,45,58,45,45,49,45,45,40,37,39,37,35,35,30,30,30,15,14,14,18,22,22,22,22,
      27,28,31,31,36,43,43,51,51,56,81,103,108,108,123,131,142,170,172,176,172,175,172,176,181,181,187,195,202,210,239,236,
      199,195,172,162,131,98,88,80,51,51,63,57,57,57,69,78,79,79,115,112,96,112,112,112,135,135,135,144,165,165,165,178,
      184,196,213,224,251,255,252,252,250,249,249,247,242,246,242,209,25,12,198,227,219,219,225,225,227,226,227,200,10,9,165,238,
      221,51,0,4,8,3,0,174,225,234,243,238,209,23,33,137,94,36,27,27,30,3,3,22,33,238,250,243,243,237,236,234,
      226,225,218,218,227,204,146,0,3,1,4,6,5,13,14,16,22,16,31,31,36,50,52,62,54,57,63,86,91,91,77,92,
      100,100,81,100,100,75,91,91,75,75,81,97,88,90,98,123,146,166,176,194,199,243,228,199,187,181,166,146,142,133,117,98,
      90,81,75,65,57,43,45,41,34,29,30,26,20,30,30,32,55,248,251,251,244,205,212,212,207,207,207,212,212,212,205,207,
      212,208,212,208,212,212,212,212,212,207,205,232,233,233,238,222,1,30,17,18,19,16,16,18,14,14,13,11,13,7,3,3,
      1,3,4,1,1,6,11,1,177,200,190,190,190,185,229,221,197,207,204,204,204,204,204,204,204,204,204,207,204,207,207,212,
      212,214,217,214,214,218,218,218,218,218,219,219,219,219,219,218,214,214,212,208,208,207,212,205,221,240,240,245,211,47,135,112,
      115,126,116,119,126,134,134,151,159,156,159,159,168,168,174,159,168,159,168,159,159,155,147,134,134,130,111,111,92,91,76,53,
      45,28,26,70,1,231,250,249,252,217,207,207,207,207,204,207,204,207,207,207,207,212,212,212,212,212,207,207,207,207,207,212,
      205,232,233,240,240,41,96,64,78,102,115,126,139,147,147,155,159,155,168,168,168,173,174,177,186,177,186,182,177,177,177,177,
      182,177,177,174,174,174,168,174,174,171,182,180,180,192,192,192,196,196,201,231,254,254,251,252,255,251,242,242,238,233,232,227,
      227,219,219,217,217,217,217,214,214,214,207,212,207,212,207,212,212,204,229,221,131,177,173,175,134,1,4,4,4,7,8,31,
      194,204,197,204,197,207,237,234,226,228,226,226,228,226,225,220,219,219,218,218,217,214,214,214,212,207,207,207,207,207,204,207,
      197,217,242,240,248,251,213,165,178,165,152,152,135,115,137,96,87,87,79,79,71,64,66,60,54,57,66,53,53,52,53,52,
      43,38,38,52,38,36,50,44,36,44,38,36,44,50,54,53,43,53,53,45,58,66,52,58,45,45,44,40,39,39,37,35,
      30,30,22,19,17,17,17,17,18,19,22,22,24,27,31,31,37,38,36,43,54,51,56,72,88,98,117,123,131,157,162,176,
      176,176,176,176,181,187,187,195,202,199,236,241,199,195,181,166,131,117,88,81,75,62,65,59,69,78,59,79,96,96,96,93,
      112,112,112,135,135,135,152,144,165,165,178,178,196,201,213,251,255,252,248,250,248,250,249,249,249,238,182,17,9,0,209,232,
      225,226,228,228,228,228,230,190,13,11,192,180,0,9,7,4,1,1,0,0,209,232,226,243,250,244,209,34,77,126,66,28,
      14,5,9,0,229,249,243,241,241,239,237,234,228,219,220,229,207,157,0,4,4,6,7,5,13,14,16,16,24,29,31,34,
      52,54,54,62,76,62,86,87,86,97,91,100,100,100,81,100,81,81,75,80,91,80,91,81,88,98,98,131,146,166,181,195,
      199,246,223,195,187,172,162,157,131,123,117,98,90,81,75,56,53,53,45,44,40,35,26,26,20,30,32,32,67,251,251,254,
      244,205,212,207,207,207,207,207,207,205,207,208,207,207,208,212,212,207,212,208,212,212,205,232,233,233,242,222,2,32,19,19,
      20,16,16,22,16,16,15,14,14,8,5,3,3,1,4,3,1,3,6,7,1,177,197,190,190,190,176,229,229,195,207,204,
      204,204,204,204,204,204,204,207,207,205,207,212,214,214,214,218,218,218,219,219,219,219,218,219,219,219,218,218,217,214,214,212,
      208,212,212,212,219,242,240,248,211,47,135,96,112,115,130,122,120,139,147,147,155,151,168,159,174,173,168,159,159,168,168,159,
      155,155,155,149,147,126,134,116,92,77,69,52,45,31,26,55,0,231,252,250,252,217,207,207,207,207,204,207,207,204,207,207,
      207,212,207,207,207,207,207,212,207,207,212,212,207,229,233,240,245,25,96,83,83,96,96,115,139,147,140,155,155,168,168,168,
      173,177,177,177,177,177,177,186,177,173,177,174,177,174,168,174,168,163,174,174,174,171,171,180,180,192,192,192,203,196,231,254,
      251,250,252,255,250,238,242,238,233,233,232,232,227,227,219,217,217,217,217,217,214,212,212,212,212,214,212,212,205,229,221,131,
      185,177,179,145,1,4,4,4,1,4,6,3,30,194,204,204,207,204,212,241,234,228,228,226,226,226,226,225,220,225,219,218,
      217,214,214,214,212,212,212,207,207,207,207,207,207,197,221,244,240,248,251,211,178,178,165,152,152,135,112,96,96,79,79,79,
      69,60,66,57,54,66,53,52,52,52,53,52,53,52,52,52,45,45,52,45,45,43,43,36,36,52,54,54,62,54,54,53,
      58,52,58,58,45,40,44,39,39,49,30,35,30,20,20,18,13,17,19,14,14,19,19,19,22,22,28,35,28,31,36,36,
      54,54,51,56,80,90,98,131,142,157,157,162,166,181,181,181,181,187,191,195,202,199,228,243,210,195,187,166,146,117,98,90,
      75,68,68,59,57,71,71,83,83,96,83,93,112,112,135,135,135,144,144,165,165,178,178,196,201,213,251,255,248,249,249,249,
      249,250,250,248,221,182,55,4,0,2,221,234,226,227,228,232,228,232,232,187,12,50,18,4,15,3,1,0,0,1,1,7,
      1,209,239,230,239,250,254,244,198,25,94,58,11,30,0,209,249,241,237,239,236,236,234,230,226,226,238,212,136,9,1,3,
      6,7,8,14,14,14,24,16,28,31,45,53,54,54,66,78,65,84,87,89,97,109,111,101,95,109,101,95,81,90,75,91,
      81,89,97,81,90,98,117,131,157,172,181,195,216,246,210,195,187,172,162,157,142,123,98,108,81,56,56,63,57,46,45,45,
      41,35,35,26,30,17,32,55,67,251,251,253,244,205,212,207,207,207,207,207,205,207,208,212,208,212,212,212,208,212,212,212,
      214,214,212,232,233,227,240,231,0,32,19,20,24,16,26,22,27,22,22,19,14,18,13,8,5,6,6,3,3,4,6,3,
      6,0,177,200,190,190,190,179,229,229,202,207,204,207,207,207,207,207,207,207,212,212,212,214,214,217,218,214,219,219,220,225,
      225,225,225,219,225,225,219,219,218,218,214,212,208,212,208,207,221,240,240,245,211,47,135,112,115,102,111,126,120,139,155,149,
      151,151,153,168,173,168,168,159,159,159,155,159,159,155,155,155,149,134,130,111,111,68,57,60,46,31,26,70,1,231,254,250,
      252,221,205,207,204,204,207,207,207,207,207,207,207,212,207,207,212,207,212,212,212,212,212,212,212,232,240,240,245,25,96,83,
      79,102,126,126,139,132,138,159,163,159,168,168,174,177,174,174,177,177,177,173,168,177,168,168,174,168,164,168,168,169,163,174,
      171,171,180,180,180,192,192,196,184,231,251,250,248,250,254,248,233,238,233,238,233,232,232,227,227,227,225,225,219,219,217,217,
      214,214,214,214,214,214,214,208,229,221,146,190,186,185,156,0,1,1,1,1,1,1,1,6,1,58,204,207,207,207,204,217,
      241,234,228,230,228,228,226,226,225,225,219,219,218,218,217,214,214,214,212,212,212,212,212,212,207,207,202,227,244,240,251,251,
      201,178,178,165,152,135,112,96,83,71,79,71,69,66,53,59,66,53,53,54,53,48,43,66,66,52,49,45,45,46,38,38,
      52,53,43,52,52,54,43,54,57,57,53,54,60,46,58,40,44,40,39,37,35,35,28,30,30,22,30,19,17,17,17,16,
      19,19,14,18,19,22,22,27,28,31,31,36,36,43,43,51,73,88,98,117,131,157,157,162,162,172,181,181,181,187,191,195,
      202,199,223,246,210,202,187,172,146,131,108,73,77,80,65,56,59,59,71,94,83,83,93,112,112,112,135,135,135,165,165,165,
      178,178,196,201,213,251,255,244,242,242,242,247,249,252,242,209,154,55,1,10,1,148,238,237,230,234,228,234,230,234,232,136,
      7,26,37,18,6,6,1,1,1,1,6,8,15,15,221,241,241,243,246,250,250,229,26,1,37,0,198,249,241,234,236,234,
      234,234,234,230,228,238,221,172,9,1,3,3,7,13,14,16,20,16,23,29,31,36,43,54,57,63,78,68,87,87,81,100,
      97,92,109,106,111,111,101,95,90,92,75,81,80,91,81,90,90,98,117,131,162,172,187,195,223,243,210,195,187,172,162,146,
      131,133,117,98,81,77,72,59,57,54,58,45,41,40,35,35,30,32,32,67,99,251,254,253,244,199,212,207,207,207,212,207,
      207,207,212,208,208,214,214,208,212,212,214,214,214,217,214,232,233,233,240,231,0,32,30,22,27,28,23,28,28,28,28,22,
      22,15,18,13,5,8,6,3,1,6,3,1,4,6,4,182,204,190,190,200,181,229,229,202,207,207,207,207,207,207,212,212,
      212,214,214,214,218,218,218,219,218,219,225,226,226,226,226,228,226,226,225,225,219,218,217,214,214,212,212,208,217,240,240,253,
      211,47,135,93,115,107,107,115,139,155,149,147,147,155,159,168,168,168,159,159,159,159,168,159,159,159,159,155,147,134,130,111,
      92,87,66,60,48,34,35,85,1,231,254,248,250,217,207,207,207,207,207,207,204,207,207,207,212,212,208,212,212,212,212,212,
      212,212,214,214,212,227,233,245,240,60,112,83,79,106,126,126,139,147,155,159,159,155,164,174,173,174,177,174,177,174,174,168,
      168,173,168,159,168,159,168,163,163,168,174,171,171,180,180,180,192,192,196,178,231,252,249,247,248,254,250,233,238,238,233,232,
      232,232,232,227,227,227,227,225,219,219,218,217,217,217,217,214,214,217,216,229,221,166,189,186,189,164,0,4,4,1,0,1,
      0,1,1,1,11,11,105,207,212,207,207,204,221,243,234,230,230,230,228,228,226,226,225,220,219,219,218,218,218,217,214,214,
      214,214,212,212,207,207,207,191,221,244,240,251,251,184,178,178,165,135,135,96,93,83,79,61,69,53,64,53,53,60,60,52,
      53,53,60,54,52,52,46,52,45,46,52,45,53,52,51,57,54,57,57,57,57,62,54,54,60,45,45,31,31,39,37,31,
      28,35,24,30,30,30,18,18,15,14,16,20,19,19,19,14,14,19,20,20,22,23,23,44,36,43,43,51,56,80,88,98,
      123,142,146,157,161,166,176,181,187,187,191,195,202,208,210,246,223,199,191,172,162,123,117,103,77,91,65,75,78,78,79,93,
      96,93,112,112,135,135,135,152,144,165,165,178,178,196,184,213,251,254,242,238,242,238,242,249,248,229,193,132,9,1,6,10,
      0,192,244,241,237,237,237,234,234,239,227,131,4,19,14,5,6,6,3,3,3,6,6,6,5,3,33,227,247,239,236,234,
      239,249,242,209,19,163,247,238,228,230,230,234,234,234,234,234,241,221,172,1,1,6,6,8,13,14,22,27,27,23,23,34,
      36,52,51,57,62,63,75,77,81,92,92,81,100,103,103,101,100,104,101,81,100,97,91,80,81,91,92,100,90,108,133,131,
      162,176,191,199,234,239,199,195,181,166,157,146,131,129,122,101,90,92,65,51,57,53,58,41,34,41,40,35,35,32,55,67,
      124,251,253,254,244,205,212,207,212,212,207,208,207,208,214,214,214,214,214,214,214,214,214,214,214,217,208,232,233,233,240,231,
      2,32,30,20,28,29,29,39,31,29,28,24,24,19,14,15,14,11,8,3,3,4,4,3,4,3,8,4,179,204,194,190,
      190,179,229,229,205,212,207,207,212,212,214,214,214,214,218,217,218,220,220,225,226,225,228,228,230,230,230,228,228,230,228,226,
      225,219,218,217,214,214,214,212,219,240,240,253,211,99,135,112,96,115,126,130,134,147,149,155,155,155,159,164,168,164,164,159,
      159,159,159,159,159,159,159,147,143,138,119,106,91,91,84,69,53,40,24,85,1,231,254,249,250,221,204,207,207,204,207,207,
      207,212,207,212,214,214,214,214,214,217,214,214,214,214,214,214,212,227,240,245,245,25,112,96,87,115,119,125,138,147,151,155,
      159,159,168,164,168,168,168,168,168,168,168,168,168,164,168,159,168,168,174,163,163,163,163,171,180,180,180,192,192,196,178,231,
      252,244,242,249,254,244,227,233,232,232,232,232,232,232,227,228,230,228,226,225,225,219,219,219,218,218,218,218,219,218,237,221,
      162,189,190,194,168,0,4,1,1,1,1,4,1,1,1,6,4,11,11,145,212,212,207,207,197,217,243,234,234,234,230,228,
      230,228,228,226,225,225,225,219,219,219,218,217,217,216,217,214,212,207,207,207,195,227,248,240,253,248,184,178,165,144,135,112,
      93,93,83,83,64,48,71,66,60,53,53,53,66,53,57,53,53,50,60,46,45,38,53,54,43,57,63,62,53,76,57,69,
      57,54,54,52,58,44,41,39,39,29,35,35,30,27,22,20,30,18,17,18,14,20,20,19,19,19,20,17,17,16,19,19,
      20,20,23,23,36,36,43,62,56,80,73,103,117,117,131,131,146,162,166,172,181,187,191,195,202,208,210,243,234,199,195,172,
      162,131,123,98,81,87,75,77,87,79,96,93,93,112,114,112,135,135,144,165,165,165,178,184,196,184,222,254,251,233,233,233,
      233,238,242,238,207,183,70,10,10,10,10,21,0,215,249,241,241,239,239,237,237,243,227,123,4,17,14,5,5,8,8,3,
      6,6,3,6,3,3,0,73,227,239,230,234,230,228,241,249,238,242,246,220,228,228,228,226,228,230,230,241,221,172,7,1,
      3,7,8,13,14,22,28,29,29,34,36,43,43,51,59,76,68,75,65,87,92,92,95,100,103,111,108,104,104,90,101,81,
      81,92,91,81,92,97,100,98,108,117,133,146,166,176,191,199,239,234,199,195,181,166,157,142,123,117,98,104,100,77,75,61,
      51,51,38,40,40,41,40,35,35,32,67,99,124,251,255,253,244,205,212,212,212,212,212,212,212,214,214,214,214,216,218,218,
      218,218,218,218,217,214,214,227,233,233,245,231,2,67,17,20,29,29,31,31,31,31,29,16,24,24,18,18,18,13,8,15,
      7,6,4,1,1,3,3,8,4,177,204,194,190,190,176,229,229,208,214,212,214,214,214,218,218,218,219,220,219,225,226,226,
      228,230,230,230,234,234,236,234,230,230,230,228,226,225,219,218,217,214,214,212,219,240,235,253,211,148,114,112,115,115,126,126,
      139,149,147,147,147,159,159,164,164,159,159,159,155,159,168,168,155,159,147,155,140,134,134,111,115,95,86,69,43,44,29,85,
      1,231,254,248,249,217,207,207,207,207,207,207,212,214,214,214,214,214,214,217,218,218,218,217,217,217,217,217,212,227,231,245,
      248,12,135,96,106,115,113,120,139,147,140,151,159,159,159,168,168,168,168,168,168,168,174,168,159,174,159,159,159,155,163,159,
      163,163,171,171,171,180,180,192,196,178,231,252,247,242,247,252,242,227,232,232,227,232,232,232,232,228,232,234,232,228,228,228,
      225,225,225,225,225,219,219,219,220,238,221,162,190,190,194,168,0,1,4,1,1,1,3,3,4,4,4,4,1,6,11,5,
      168,212,212,207,207,194,221,246,236,236,236,234,234,230,230,230,228,228,226,226,225,225,219,218,218,217,218,217,214,207,207,207,
      207,195,229,248,245,253,248,160,178,165,152,135,135,112,93,93,83,64,61,59,64,59,53,53,57,54,53,53,60,52,38,48,
      60,58,53,53,53,59,57,63,57,57,57,63,57,54,54,52,45,40,40,29,37,35,30,35,24,24,22,30,30,18,17,15,
      14,14,20,19,20,19,20,19,17,16,19,19,14,20,16,23,31,36,36,54,56,80,72,80,98,117,131,131,146,157,162,176,
      181,187,189,195,195,205,210,239,239,199,195,181,166,131,123,117,90,81,77,77,87,87,96,93,96,93,112,114,135,144,165,165,
      165,178,184,196,184,231,255,251,233,233,232,232,238,242,209,183,137,9,2,10,8,10,17,35,6,231,250,246,243,243,241,241,
      241,243,227,123,4,16,16,14,13,13,18,13,5,11,7,3,3,1,3,0,73,227,239,230,230,228,220,220,238,247,218,225,
      225,226,225,225,226,226,237,221,172,15,3,7,5,13,14,16,16,23,31,36,34,38,54,51,59,65,75,75,80,75,91,87,
      105,90,95,101,103,103,104,113,111,90,101,95,92,81,77,81,81,97,103,103,98,117,142,157,166,181,195,199,241,223,199,187,
      172,166,157,146,133,117,108,90,90,81,75,63,57,51,45,29,41,40,34,49,32,32,67,99,160,251,253,255,244,208,212,212,
      212,212,212,212,214,216,214,216,218,219,219,220,220,220,219,220,218,218,216,227,233,231,245,240,0,42,17,20,29,29,31,36,
      36,31,29,31,28,26,24,20,19,14,13,5,5,6,3,4,6,3,1,3,8,1,177,200,190,190,190,176,229,237,216,218,
      217,218,218,218,219,225,225,226,226,228,228,230,230,236,234,236,236,236,236,236,236,234,234,230,228,226,225,219,218,217,217,217,
      225,240,245,253,211,47,135,112,112,106,115,115,139,149,149,147,149,151,164,159,168,159,168,159,168,168,168,159,159,155,151,147,
      147,134,130,111,109,92,59,57,46,34,29,85,4,231,251,248,249,217,207,207,207,207,207,212,212,214,217,217,218,218,219,219,
      225,225,219,219,218,218,217,217,217,227,231,245,245,73,135,96,107,126,126,126,134,147,147,147,155,156,159,164,164,168,168,168,
      168,164,168,159,155,159,155,155,149,155,155,163,163,171,171,180,180,180,192,196,178,231,252,242,242,242,252,242,227,227,227,227,
      227,232,227,228,232,234,237,234,234,234,234,228,228,230,228,228,225,225,225,220,241,221,170,194,190,197,177,0,3,1,1,1,
      1,3,4,3,7,6,4,4,4,6,6,18,13,170,212,204,204,204,194,221,247,239,239,239,236,234,234,234,234,230,230,228,
      230,228,228,226,225,219,218,218,214,214,212,212,207,207,202,233,248,245,253,244,148,178,165,152,135,135,93,93,83,64,61,61,
      66,69,53,53,53,53,53,53,53,48,53,53,53,57,78,57,66,59,63,65,57,66,60,54,54,58,50,45,39,35,35,26,
      26,35,35,24,24,30,22,22,30,15,17,18,14,14,17,20,17,20,19,16,14,20,20,20,22,16,14,16,29,31,36,43,
      62,72,72,81,103,108,108,131,131,146,157,166,176,181,187,191,195,202,199,223,243,210,195,187,166,146,131,117,98,90,90,81,
      95,95,96,112,112,112,114,135,135,165,165,178,178,196,196,184,240,255,248,227,227,227,232,238,221,198,154,32,1,10,10,6,
      8,8,10,21,35,240,252,246,246,246,243,243,241,246,227,98,6,20,22,19,22,22,14,14,14,11,7,5,7,3,3,3,
      4,131,232,234,226,226,220,220,227,220,220,220,219,225,220,225,220,234,221,136,6,1,6,8,13,14,16,22,23,23,44,43,
      38,43,59,59,79,77,68,91,81,92,90,95,101,90,101,101,90,113,113,101,101,104,101,90,81,81,81,81,90,88,103,108,
      117,117,142,157,166,187,195,210,241,210,195,187,172,162,157,146,123,117,98,98,90,81,56,59,59,51,46,40,45,40,41,35,
      49,55,67,144,160,251,255,253,248,208,214,212,212,212,212,216,218,216,218,220,225,225,225,225,225,225,225,225,219,219,218,227,
      233,231,245,240,0,67,17,20,29,31,44,44,36,36,31,45,37,29,37,28,24,14,13,13,8,8,3,3,1,1,1,1,
      3,6,4,182,204,190,190,200,179,229,238,216,219,219,219,225,225,226,226,228,230,230,234,236,236,236,239,239,239,239,239,239,
      236,236,236,236,234,230,225,219,219,218,217,214,227,240,245,253,211,47,135,112,96,96,115,126,126,130,147,147,155,159,159,159,
      159,159,159,155,168,163,159,168,159,155,147,155,147,147,130,113,95,92,79,66,45,34,37,85,1,231,251,244,244,217,207,207,
      207,207,212,212,214,218,218,218,220,225,225,225,226,225,225,225,225,219,219,219,218,227,231,245,248,12,135,96,107,115,115,120,
      139,138,147,151,155,155,155,164,159,164,159,168,159,155,159,159,159,159,155,155,155,149,149,163,171,171,171,180,180,192,192,148,
      231,252,247,242,247,252,242,219,227,227,227,227,228,228,228,232,234,237,237,237,236,234,234,234,234,234,234,228,228,226,226,243,
      221,175,200,190,204,186,0,4,1,1,3,3,6,3,3,6,7,3,3,3,4,3,3,7,18,14,177,212,204,204,207,194,
      221,249,241,241,241,239,239,236,236,234,234,234,234,234,234,230,228,226,219,218,218,217,214,214,212,207,207,202,238,248,245,253,
      240,160,178,165,165,135,112,112,83,64,83,79,71,60,60,53,53,53,48,53,53,53,53,57,54,59,59,63,57,69,78,57,
      53,54,52,54,52,50,45,34,35,35,28,26,35,27,24,22,20,20,30,19,18,18,15,13,17,14,16,16,20,19,22,20,
      20,20,20,20,20,20,16,16,24,31,36,36,54,62,80,81,90,90,98,117,123,131,146,162,162,172,176,187,195,202,199,223,
      246,223,195,187,172,162,131,123,98,90,101,101,95,95,107,112,112,112,135,135,144,165,178,178,196,184,184,248,255,240,227,233,
      233,233,229,192,148,32,4,10,10,6,6,10,8,13,21,5,180,248,252,247,247,247,246,247,246,249,221,73,5,22,16,16,
      27,27,16,19,22,14,14,5,11,5,3,3,6,1,176,227,226,218,218,227,226,220,219,219,220,220,220,220,230,221,146,9,
      1,3,5,13,14,22,16,23,36,43,43,53,57,59,61,68,75,92,92,92,100,95,90,95,101,95,103,101,103,110,104,111,
      104,101,90,88,92,81,77,81,88,90,103,108,117,123,142,157,172,187,195,223,239,210,195,187,172,157,146,131,117,117,110,88,
      81,68,56,59,51,38,46,40,45,41,40,49,55,67,99,165,184,251,255,253,248,208,212,212,212,212,214,218,218,220,220,225,
      226,226,228,228,228,226,228,226,226,225,226,232,233,224,245,235,1,55,17,26,37,31,38,46,43,50,36,45,34,36,31,29,
      28,16,14,14,13,8,3,3,1,3,3,1,1,4,7,6,177,204,200,200,200,189,229,238,220,225,225,226,226,228,230,230,
      234,236,236,236,241,239,241,243,241,243,243,243,241,239,239,236,239,236,228,225,225,218,218,216,227,240,245,245,211,47,114,93,
      96,112,106,115,139,139,139,149,155,155,155,159,155,159,159,159,159,159,155,155,163,155,147,147,140,134,120,107,106,92,78,53,
      53,40,29,85,0,231,251,244,244,217,207,212,207,212,212,217,219,218,225,226,226,226,226,228,228,228,228,228,226,225,225,225,
      218,227,224,245,245,25,137,79,107,107,139,134,134,147,147,147,147,149,164,159,159,159,164,159,156,153,159,159,159,151,151,149,
      149,155,163,152,152,171,165,180,180,192,148,231,252,244,242,247,252,238,219,227,227,227,227,228,228,232,234,237,239,239,239,239,
      241,239,239,236,236,236,234,230,230,230,246,221,179,200,190,204,186,0,4,4,4,6,3,3,3,7,3,3,3,3,3,3,
      4,4,6,6,6,20,16,190,212,207,204,207,197,229,249,243,243,241,241,239,239,239,236,236,236,236,236,234,230,228,226,225,
      219,218,218,214,214,212,207,207,202,238,251,251,255,240,160,192,165,144,135,112,83,71,79,71,64,71,60,53,60,48,53,48,
      48,53,53,69,66,57,59,59,76,76,65,57,53,52,46,43,45,45,44,29,35,26,24,30,24,20,30,30,20,22,30,30,
      17,15,17,15,17,20,20,14,20,22,22,16,19,19,30,22,22,20,20,22,27,29,31,36,43,43,80,73,97,97,73,117,
      123,123,142,146,157,162,172,181,187,195,202,210,243,230,199,195,181,162,131,123,98,98,101,101,107,104,107,115,137,137,135,144,
      165,178,178,196,184,213,251,254,240,227,233,233,229,211,148,42,4,1,6,4,6,10,10,10,15,14,49,1,211,254,250,247,
      249,247,249,249,247,249,219,61,5,23,28,22,23,23,28,28,28,27,22,14,14,11,7,7,5,6,14,185,225,220,228,225,
      218,220,218,218,218,220,220,228,209,82,0,1,14,14,14,16,22,28,31,38,54,59,51,63,68,77,92,87,92,90,90,90,
      104,101,111,104,101,104,98,101,113,113,98,90,104,98,90,90,101,90,81,90,81,90,108,108,123,131,142,162,176,191,199,234,
      230,199,195,181,166,157,146,131,117,110,90,81,77,56,61,51,48,48,46,46,41,46,35,49,55,55,99,160,184,251,255,255,
      248,205,214,212,212,214,218,218,220,220,226,228,228,234,234,230,234,234,230,230,228,228,228,232,231,231,245,240,0,67,21,35,
      31,44,52,52,66,52,52,50,36,45,44,31,27,24,20,14,13,8,8,3,6,4,1,1,1,3,3,7,4,174,204,200,
      200,200,189,229,243,226,226,230,234,234,234,234,236,239,239,239,243,243,246,246,246,246,246,247,246,243,241,239,239,236,236,228,
      225,220,218,218,227,240,245,253,201,67,114,83,112,115,106,115,139,139,139,147,155,155,155,159,155,159,155,159,155,168,155,159,
      156,155,155,149,139,121,126,106,87,87,79,59,53,39,26,55,0,231,251,240,244,217,212,212,212,212,214,225,225,226,228,228,
      228,230,230,230,234,234,234,230,230,230,228,226,225,233,231,245,245,25,115,96,107,115,120,130,139,147,147,147,147,155,151,155,
      151,159,155,151,159,155,151,151,151,147,149,149,149,152,152,152,152,171,171,180,192,148,231,252,247,242,247,252,238,219,227,227,
      227,228,228,232,234,237,237,241,241,241,239,243,243,243,243,241,239,239,236,236,236,247,221,185,200,200,204,186,0,1,3,3,
      3,3,6,3,3,3,8,8,11,7,7,5,6,3,3,4,4,3,16,16,190,212,207,207,207,204,229,252,247,243,246,243,
      241,241,243,241,241,241,241,239,236,234,230,228,226,225,220,218,214,214,212,212,212,205,242,253,253,255,240,160,178,165,135,135,
      93,93,83,71,69,71,53,48,60,53,38,53,53,53,57,59,59,59,57,59,66,54,63,57,54,52,38,45,45,40,29,26,
      26,24,20,30,30,20,30,18,20,19,19,18,17,18,18,14,17,19,20,30,22,22,24,16,22,24,20,22,30,24,22,22,
      24,28,31,31,36,50,51,56,80,88,88,98,117,123,131,131,146,162,166,181,187,195,202,199,236,239,199,195,181,166,146,133,
      123,110,110,104,113,121,115,137,135,135,152,165,178,192,196,184,231,255,251,233,233,233,222,211,160,42,10,1,6,2,1,6,
      10,8,15,17,15,17,55,1,231,254,249,249,247,249,249,249,249,249,219,70,18,28,28,31,36,36,36,36,44,31,16,27,
      16,13,8,11,8,5,15,3,172,229,227,216,218,218,216,218,218,218,219,209,217,227,200,16,0,22,45,31,31,46,43,61,
      65,65,87,92,95,106,107,101,113,104,98,113,104,104,104,113,104,101,104,104,98,113,101,121,110,90,90,101,101,90,90,90,
      90,98,110,117,123,131,146,166,187,195,199,239,223,195,191,181,166,146,131,123,117,98,90,81,68,51,53,43,48,53,34,41,
      41,49,41,49,55,67,144,160,184,251,255,255,248,205,217,212,214,218,219,220,226,226,230,234,234,236,236,236,239,236,234,234,
      234,234,234,232,231,224,245,235,7,67,30,35,40,45,52,54,54,54,54,52,52,45,45,31,31,26,20,14,14,13,8,7,
      6,3,4,3,4,1,1,4,7,1,174,204,200,200,200,179,229,246,230,230,236,239,239,239,239,239,243,246,247,247,247,247,
      247,247,247,247,247,246,246,243,241,239,239,239,228,225,220,218,227,240,235,253,201,99,114,93,93,96,102,115,126,126,139,149,
      149,149,147,155,155,163,156,155,155,155,159,155,155,155,155,149,134,113,106,95,100,92,79,59,52,35,24,55,0,231,251,240,
      242,217,207,214,214,217,225,226,228,230,230,230,234,234,236,236,236,236,239,236,236,234,234,230,226,233,224,245,245,25,115,96,
      102,126,113,138,134,147,134,147,149,155,151,151,151,155,155,156,155,151,151,147,140,147,139,149,163,163,152,163,171,165,180,192,
      148,240,252,249,242,249,252,233,225,227,227,228,228,232,234,234,237,241,241,243,241,243,247,247,246,247,246,246,243,243,241,239,
      249,221,189,204,200,207,190,0,3,4,6,6,3,3,5,8,8,8,11,11,11,11,7,7,7,6,6,6,6,6,8,24,
      14,190,212,204,207,212,204,238,254,249,247,246,247,246,247,247,246,243,243,243,239,236,236,230,228,228,226,220,218,214,214,212,
      214,212,208,242,253,253,255,231,99,178,144,135,135,93,93,96,71,69,69,59,59,57,57,69,60,69,59,59,65,59,59,57,
      54,54,51,59,57,52,40,44,58,39,35,35,24,22,20,24,22,30,22,30,19,22,18,30,18,15,18,13,20,20,30,30,
      24,35,24,27,26,28,20,24,24,24,24,24,28,28,31,31,36,50,43,51,62,56,88,103,98,117,117,131,146,157,162,172,
      181,187,195,199,223,243,210,195,187,172,146,142,123,125,121,110,121,132,139,137,152,152,165,178,192,184,201,244,254,244,233,242,
      231,211,184,42,10,1,2,6,1,1,6,8,10,13,15,18,17,20,55,3,244,254,246,246,247,247,247,247,249,249,227,27,
      24,35,36,36,50,54,43,43,36,50,36,27,27,14,14,13,10,18,0,127,229,229,216,218,218,218,218,218,218,225,212,202,
      208,227,238,234,207,64,1,34,84,79,87,87,95,106,101,104,120,121,121,121,110,121,127,125,121,121,126,126,104,110,110,98,
      104,110,101,104,104,104,90,98,90,90,73,98,73,104,125,128,123,146,162,172,187,195,216,239,210,195,187,172,162,146,131,123,
      98,98,100,91,65,51,53,53,53,52,46,58,46,41,41,49,55,67,99,160,184,251,255,253,248,208,214,214,218,225,220,226,
      228,230,234,236,239,239,241,241,239,239,239,241,239,239,239,238,231,224,245,235,11,67,32,29,34,38,52,54,54,66,54,53,
      53,43,52,45,36,31,24,22,16,14,11,8,5,6,6,4,4,3,1,1,4,10,4,182,204,200,200,200,179,229,247,236,
      236,239,241,243,246,246,246,247,249,249,250,250,249,250,249,249,250,249,247,246,246,241,239,239,241,230,225,220,227,240,245,245,
      213,35,114,93,93,96,96,102,115,126,126,134,147,147,155,151,155,168,155,155,155,155,155,149,155,155,149,149,139,126,105,95,
      100,75,78,76,46,26,22,55,0,231,248,240,242,214,212,217,217,228,228,228,228,234,236,236,239,239,239,239,239,241,241,243,
      241,236,236,234,234,233,240,245,245,25,96,96,101,107,126,130,139,134,147,147,149,147,147,147,151,159,155,155,155,149,155,147,
      132,132,139,149,152,163,152,152,171,180,180,148,240,252,249,244,249,252,233,225,227,227,228,232,234,237,237,239,241,243,243,243,
      246,249,249,249,249,249,247,247,246,246,243,249,221,197,209,200,212,190,0,3,3,3,3,6,5,8,11,8,11,13,14,13,
      14,13,11,11,7,7,6,3,3,6,6,11,28,16,200,212,207,207,212,202,238,254,250,249,249,249,249,249,249,246,246,246,
      243,241,239,236,234,230,228,226,220,219,218,214,214,214,212,208,244,253,253,253,231,47,192,144,135,112,112,93,64,64,59,78,
      69,60,57,69,59,59,78,63,59,59,59,57,43,57,63,57,57,46,44,45,38,31,29,26,24,30,24,30,20,20,30,19,
      20,22,30,30,18,19,17,17,20,22,30,30,26,29,26,35,28,26,24,27,28,24,24,26,35,31,31,36,36,44,44,43,
      62,62,80,97,98,98,98,123,131,146,162,166,172,187,191,205,210,243,223,199,187,172,162,142,131,129,121,132,132,132,149,149,
      171,165,192,178,184,222,251,254,242,240,240,224,184,47,2,3,10,2,6,4,4,3,6,8,13,13,17,16,16,30,30,85,
      251,250,241,243,246,246,247,246,247,247,227,7,29,31,44,50,51,62,62,54,62,43,50,44,31,27,27,22,49,1,152,238,
      232,208,218,218,218,216,216,220,225,207,205,214,214,208,214,232,243,237,209,139,5,61,139,139,130,121,132,149,141,127,127,127,
      132,132,132,132,132,121,113,113,104,110,113,104,104,104,110,104,104,104,98,101,98,104,98,90,98,108,117,123,131,146,162,176,
      191,199,230,236,199,195,181,172,157,146,123,123,98,90,97,75,63,63,53,53,53,38,53,34,34,41,49,55,55,67,144,160,
      184,251,255,255,244,206,217,218,228,228,228,230,230,234,236,239,241,243,246,246,246,243,243,246,243,241,243,238,224,235,245,235,
      7,67,30,26,34,34,43,53,53,66,57,53,66,57,43,38,36,31,29,28,24,22,18,11,5,6,6,3,4,1,3,1,
      4,4,10,0,182,207,200,200,209,194,229,250,243,243,246,246,246,247,250,250,250,250,252,252,250,250,252,250,250,252,250,249,
      247,246,243,241,241,239,228,220,227,235,245,245,211,42,85,83,93,93,96,106,106,102,126,130,139,147,149,147,149,155,155,155,
      149,155,149,155,155,147,147,147,147,119,101,100,77,65,76,66,36,37,22,55,0,231,245,240,242,217,214,218,230,234,230,230,
      234,239,239,241,243,246,246,246,246,246,246,246,243,243,241,239,239,233,235,245,245,5,106,71,79,107,119,111,119,119,134,147,
      147,140,151,147,147,147,147,147,149,147,130,132,121,130,130,137,149,152,152,171,171,180,148,240,252,249,244,250,252,233,226,232,
      227,232,234,237,237,239,241,243,243,246,246,249,250,250,250,250,250,250,250,249,249,249,250,229,207,212,207,212,200,0,6,6,
      1,3,7,8,8,11,13,13,13,14,14,14,18,14,13,13,15,11,6,6,6,4,6,6,11,22,16,200,212,212,212,212,
      208,242,254,250,252,250,252,250,250,249,247,247,247,246,243,239,236,234,230,228,226,226,220,219,217,217,217,214,212,248,253,253,
      255,222,99,178,144,135,112,93,83,71,71,71,78,79,59,61,65,68,86,68,65,65,53,53,53,53,53,57,43,38,38,45,
      29,29,29,24,30,30,24,30,22,30,30,22,22,30,20,22,20,30,18,19,20,30,30,35,35,30,26,29,28,28,28,28,
      28,28,28,26,26,31,31,31,23,36,36,50,43,51,72,80,88,98,117,117,131,142,157,162,172,181,187,202,199,236,236,199,
      195,181,166,146,142,133,141,138,127,141,149,152,180,178,148,211,248,254,251,240,235,224,160,2,3,10,10,10,6,4,6,6,
      8,8,13,13,14,16,22,24,24,49,5,211,252,242,236,241,241,241,243,243,246,247,227,1,45,45,50,52,63,72,72,84,
      72,65,63,54,54,36,36,83,3,171,242,237,205,214,214,214,216,214,218,219,204,204,208,208,214,217,214,208,219,238,247,243,
      221,182,33,90,155,155,159,159,151,141,155,151,154,151,141,149,141,132,130,121,127,121,121,121,121,110,121,121,98,120,90,104,
      98,98,104,98,98,110,123,123,142,157,166,181,195,199,239,223,199,187,181,166,146,131,117,98,98,81,75,75,72,57,53,48,
      46,46,46,41,41,41,49,55,55,67,124,160,184,251,255,253,248,216,219,232,234,234,234,234,236,239,241,243,246,247,249,249,
      247,246,247,249,247,246,246,242,224,235,245,235,11,99,30,35,34,41,46,54,54,57,66,57,57,54,57,52,50,31,29,28,
      29,16,14,17,13,8,7,6,6,3,4,1,1,4,4,8,0,182,207,200,207,209,204,238,252,247,247,249,250,249,250,250,
      252,252,254,252,254,252,252,254,252,252,250,250,249,246,246,243,241,239,237,228,228,235,245,245,213,32,114,93,93,93,96,96,
      102,115,126,126,134,139,134,147,151,155,147,147,151,149,149,147,147,140,147,126,122,116,97,91,84,63,76,53,46,37,22,55,
      0,231,248,240,240,218,217,228,236,234,237,239,241,241,243,246,247,249,249,249,250,250,249,249,247,246,246,243,241,238,235,245,
      245,5,106,96,95,106,111,113,126,119,134,134,149,134,128,134,140,128,147,149,139,120,134,130,126,139,139,137,137,152,152,180,
      180,47,240,252,249,244,250,252,232,228,232,232,234,236,237,239,241,246,246,247,247,249,250,252,252,252,252,254,252,252,252,250,
      252,252,229,214,217,212,214,198,0,6,6,3,6,7,11,8,13,13,14,14,14,16,16,16,14,14,14,14,11,13,11,7,
      3,6,4,3,6,11,16,18,204,217,212,217,217,218,249,254,252,254,254,252,252,252,250,250,249,249,246,243,239,236,236,234,
      230,228,228,226,225,219,217,217,207,205,248,253,253,255,211,47,165,144,112,112,93,83,83,71,78,79,78,78,79,87,68,79,
      79,79,65,59,53,43,53,43,38,38,38,34,29,30,26,26,24,24,26,24,24,30,30,30,24,22,20,30,30,20,20,14,
      20,24,24,35,35,26,29,29,29,37,28,26,28,31,39,29,24,29,44,31,23,36,36,43,43,43,51,56,80,73,98,98,
      123,131,146,162,166,172,187,195,199,223,243,210,195,187,172,162,146,142,141,133,141,141,149,118,47,192,240,251,253,240,224,213,
      160,5,5,21,10,10,4,6,3,8,10,5,15,15,15,17,20,26,24,28,35,70,1,231,252,234,236,237,236,239,239,241,
      243,247,229,0,69,53,57,62,72,91,88,80,102,91,75,65,63,62,115,14,180,247,238,216,217,217,214,217,214,218,219,204,
      205,214,212,214,216,218,218,218,218,220,226,241,249,249,238,198,131,136,182,182,182,174,169,174,174,168,159,159,155,141,132,132,
      132,127,110,104,121,121,121,110,110,110,98,98,123,98,110,98,117,117,123,131,146,162,172,187,195,216,239,210,195,187,172,162,
      146,123,117,98,73,73,86,65,51,43,57,53,46,60,40,34,41,49,35,32,55,67,124,160,184,251,255,255,248,216,234,234,
      234,234,236,236,239,243,246,247,247,249,249,249,249,250,252,250,250,249,247,242,235,245,245,235,18,67,30,35,39,34,45,46,
      52,57,57,66,62,57,61,54,52,45,31,29,23,20,14,16,13,5,8,8,6,1,1,4,4,1,1,4,10,0,182,212,
      207,209,212,207,238,252,247,247,250,252,252,254,254,254,254,254,254,254,254,254,254,252,252,252,250,250,247,246,246,241,236,236,
      228,235,245,253,201,47,85,85,93,83,94,87,102,115,107,126,139,139,140,139,147,147,147,149,147,147,147,140,134,139,130,130,
      126,109,100,86,86,65,51,57,46,31,22,55,0,231,245,240,242,218,228,234,234,236,241,243,246,247,249,249,250,250,252,252,
      252,252,250,250,247,247,250,250,246,242,235,245,245,25,115,93,87,95,105,101,111,111,130,139,130,128,125,132,130,138,147,139,
      130,126,126,126,126,126,137,137,152,152,171,180,148,244,254,250,244,252,250,227,226,232,234,234,236,239,239,243,246,247,247,249,
      250,250,252,252,254,254,254,254,254,252,252,254,254,237,218,219,217,219,198,0,8,6,6,6,8,5,11,5,14,14,16,16,
      24,28,27,28,27,22,16,19,14,13,13,8,3,3,6,4,1,3,11,14,15,209,217,217,217,225,225,250,255,254,254,254,
      254,254,252,252,250,250,247,246,241,239,236,236,234,230,228,226,226,219,217,212,212,205,205,248,253,253,254,211,148,180,144,135,
      135,96,83,83,71,65,65,69,78,65,71,87,79,78,78,63,46,53,43,38,38,40,39,31,23,28,35,26,26,30,35,24,
      30,35,35,35,24,30,35,30,24,22,17,17,26,35,26,35,35,26,28,39,29,29,29,28,26,29,23,31,31,39,36,36,
      45,36,44,44,43,43,62,56,56,73,90,98,98,117,131,157,162,166,181,191,202,210,241,223,199,187,172,162,146,142,142,141,
      153,159,163,203,231,248,248,224,201,160,55,12,20,32,21,10,2,6,10,6,8,13,5,15,13,17,16,20,24,28,29,31,
      40,60,8,244,247,220,230,230,234,237,236,239,241,249,221,4,78,43,51,72,86,89,80,97,105,100,91,102,92,137,25,192,
      250,246,219,225,219,218,218,214,219,221,207,202,212,212,214,214,217,216,218,218,220,226,226,220,234,247,252,252,242,221,190,166,
      183,190,188,186,182,182,174,169,159,154,149,149,132,127,132,132,121,127,117,123,123,110,110,117,110,98,117,117,117,123,133,146,
      157,166,181,191,199,230,236,199,195,181,172,136,142,123,98,98,90,56,75,65,43,54,53,46,46,46,40,41,41,40,49,55,
      55,67,99,160,184,251,255,253,248,239,241,241,241,243,243,246,249,250,250,250,252,252,252,254,254,255,254,254,254,252,252,248,
      245,245,245,235,4,99,32,30,29,34,52,46,43,53,59,74,57,78,57,53,57,43,31,29,29,23,16,16,14,11,8,5,
      3,6,3,4,1,1,1,4,4,15,0,188,217,209,217,209,207,229,252,252,254,254,255,255,255,255,255,255,255,255,255,255,
      255,255,255,254,254,252,252,250,249,247,246,246,242,245,245,253,201,21,67,93,70,93,94,102,102,106,106,126,130,120,139,134,
      134,134,134,140,134,134,134,134,130,139,122,130,126,106,92,91,86,59,59,46,31,28,24,55,0,231,248,240,248,241,246,243,
      246,247,249,250,252,252,252,252,254,254,254,255,255,254,254,254,252,254,254,254,252,244,235,245,245,25,137,64,79,96,87,100,
      107,126,126,126,122,125,121,125,130,134,139,130,115,126,113,107,115,139,137,137,152,171,180,148,244,254,250,250,252,250,238,237,
      243,243,243,246,247,247,247,249,250,250,252,252,254,254,254,255,255,255,255,255,255,254,255,252,237,225,227,219,227,209,9,6,
      8,3,5,5,5,13,13,14,19,20,16,16,28,31,28,28,23,23,16,24,16,14,13,5,11,7,6,4,4,1,4,15,
      14,70,217,225,221,219,227,228,252,255,255,255,255,255,255,254,254,254,252,250,250,249,247,246,243,241,239,236,234,236,234,228,
      227,228,225,227,254,253,255,253,211,135,180,165,135,112,83,79,79,68,65,78,78,79,68,65,61,59,69,53,48,53,38,53,
      38,34,36,29,29,29,35,29,27,16,28,35,35,24,35,28,35,30,24,35,24,20,20,17,35,29,39,39,31,29,29,39,
      31,29,31,39,29,23,29,31,31,31,36,41,45,50,36,36,44,43,51,56,56,73,73,88,117,117,131,146,162,170,176,181,
      195,199,236,236,199,195,181,172,157,146,131,146,153,154,188,222,222,196,148,114,135,114,67,67,21,10,10,10,8,8,8,8,
      13,13,13,17,16,22,26,26,35,39,40,40,93,14,196,252,232,220,225,228,230,230,234,236,239,250,221,0,70,43,51,63,
      75,105,100,111,113,130,126,115,149,33,198,252,249,226,228,225,219,218,216,225,221,134,200,218,205,212,214,216,217,218,220,220,
      220,225,226,228,228,228,234,246,252,254,250,229,209,194,183,193,198,188,188,182,182,169,163,155,163,141,149,132,132,132,127,127,
      141,127,123,123,127,117,110,117,123,133,146,146,162,172,181,195,199,239,223,199,187,181,166,146,131,117,98,98,73,75,75,59,
      51,53,52,52,38,45,41,39,29,49,35,32,55,55,99,160,184,251,255,255,231,209,221,209,221,221,221,221,221,229,229,229,
      229,229,232,238,241,243,243,238,238,238,229,233,245,245,253,235,1,99,30,35,35,40,46,38,52,54,57,74,76,57,53,53,
      53,38,36,31,29,24,19,16,17,14,13,5,10,6,3,3,3,4,1,1,1,3,10,0,188,221,217,217,217,219,229,229,
      229,229,229,238,237,237,239,243,246,247,246,243,241,237,229,229,229,227,221,221,221,221,221,221,221,245,253,253,201,47,85,70,
      64,69,94,94,79,87,95,113,107,111,139,130,147,139,134,140,128,138,134,130,132,130,119,126,103,100,102,91,65,76,66,46,
      34,26,24,55,0,231,245,251,240,221,221,221,221,221,221,229,229,229,229,229,238,237,241,241,241,241,238,237,229,238,229,229,
      229,222,245,245,245,23,112,94,87,79,102,107,106,113,119,119,126,113,101,119,111,111,130,111,126,126,107,107,126,126,137,137,
      171,165,148,244,255,254,254,251,231,209,221,221,221,221,221,221,221,221,221,229,229,229,229,237,237,237,238,241,243,243,243,241,
      238,229,229,229,227,227,221,227,209,0,6,10,3,5,11,5,13,17,14,16,16,16,23,27,28,44,31,23,31,29,28,28,
      22,19,14,13,11,5,6,3,1,4,1,3,15,14,112,221,227,225,227,232,242,238,238,243,243,243,241,241,237,229,232,229,
      229,229,221,221,221,221,221,221,209,221,209,209,209,209,209,209,209,244,253,255,251,196,165,180,152,135,112,96,79,79,87,87,
      86,68,68,61,79,57,57,57,53,38,38,34,53,38,34,40,23,29,35,28,29,29,29,26,26,26,35,35,30,24,27,24,
      30,20,22,20,35,39,39,44,39,35,39,40,31,44,44,31,40,29,31,36,31,36,31,36,38,43,38,36,43,43,43,51,
      56,56,73,73,73,117,123,142,146,162,166,181,191,202,223,239,210,202,187,172,162,146,146,146,150,150,159,131,56,115,144,135,
      67,32,32,21,10,10,10,8,8,13,13,13,14,13,16,19,16,24,28,35,49,36,41,60,112,4,240,250,218,219,225,226,
      226,228,230,230,239,250,209,0,94,53,84,75,100,116,104,121,134,134,139,174,33,209,254,249,234,234,228,226,220,219,227,212,
      56,0,51,217,219,212,214,217,218,218,219,225,225,226,226,228,234,234,234,234,236,246,252,254,254,250,238,221,193,193,198,198,
      188,188,169,169,163,154,163,154,149,141,141,151,151,141,141,133,123,141,133,133,142,131,146,157,166,176,187,195,220,239,210,195,
      187,172,162,146,123,110,98,73,75,56,62,59,57,43,53,53,41,41,41,29,35,35,35,35,55,67,99,160,184,251,255,231,
      136,159,141,153,146,166,179,189,194,191,187,187,195,205,208,214,216,220,225,220,214,208,207,204,231,253,245,235,0,99,30,35,
      41,40,46,52,36,52,54,74,57,63,57,53,43,43,31,34,29,26,26,20,18,16,13,13,15,11,7,6,4,4,4,4,
      4,1,8,15,0,198,227,221,219,221,183,186,200,204,207,214,214,218,220,226,228,228,226,220,218,214,208,205,202,194,189,179,
      161,150,150,168,183,215,253,253,201,32,114,83,64,78,71,79,87,102,105,106,106,126,126,126,126,126,130,134,140,125,130,130,
      126,113,109,116,100,95,92,91,84,65,53,45,31,35,22,55,0,231,253,244,182,150,156,164,175,186,189,194,194,202,204,205,
      208,214,218,220,220,220,218,216,208,205,197,191,181,172,231,253,245,23,112,71,71,79,92,106,105,111,104,116,116,120,119,120,
      104,109,113,101,115,111,111,95,126,126,139,163,152,47,244,255,254,252,231,212,194,193,169,155,154,153,168,177,179,190,189,189,
      194,204,207,208,214,216,218,218,220,218,218,214,207,204,181,209,232,227,232,215,0,10,10,6,5,15,13,14,18,14,20,24,
      24,26,28,29,44,50,36,43,44,23,23,23,24,22,16,14,13,11,7,3,3,4,1,1,6,18,16,139,227,232,232,242,
      221,205,214,218,220,220,220,216,216,208,208,205,202,195,194,189,179,166,162,162,162,157,157,156,123,123,131,149,137,118,211,248,
      255,254,196,148,152,135,137,96,95,96,87,68,68,79,68,79,61,57,53,53,60,53,38,38,38,34,31,40,31,31,35,29,
      39,36,37,29,29,26,35,35,35,35,26,35,35,24,30,28,35,39,39,40,34,34,34,40,40,45,40,29,40,34,40,45,
      44,45,31,34,34,38,38,34,36,54,43,51,56,56,56,73,73,98,123,131,146,162,166,176,187,195,199,239,223,199,195,181,
      162,146,146,142,141,123,127,149,137,96,64,49,32,17,17,21,10,8,10,13,13,13,13,14,19,22,22,24,26,39,31,36,
      52,34,46,93,64,165,252,242,208,219,219,225,225,225,226,226,241,250,180,18,83,63,91,100,111,116,119,125,132,149,174,33,
      222,254,250,239,239,236,234,228,232,232,212,27,0,1,0,56,221,225,214,217,216,218,218,220,225,226,228,228,230,234,236,239,
      239,241,243,249,252,255,255,255,252,240,221,203,183,169,188,188,180,182,171,163,169,154,163,154,159,154,159,150,145,145,142,142,
      142,131,146,162,172,181,195,199,234,234,199,195,172,172,146,131,123,108,98,73,72,63,51,57,53,53,53,46,41,45,34,35,
      35,35,35,32,55,55,67,144,160,254,244,183,198,190,186,190,190,190,194,200,200,200,204,204,212,217,217,219,225,225,228,226,
      225,219,217,215,215,222,253,235,0,67,30,40,40,45,45,50,52,52,66,66,66,57,57,52,43,43,38,38,31,23,29,28,
      24,22,16,14,15,13,8,6,6,3,4,4,1,1,1,6,15,0,192,227,227,198,200,200,207,212,217,217,219,225,225,228,
      228,230,228,225,218,214,214,212,207,204,204,200,194,190,190,190,198,183,222,253,211,20,93,64,64,83,79,79,86,87,106,91,
      109,119,119,113,111,119,126,122,125,130,130,130,120,120,119,101,109,106,102,86,86,76,53,44,31,35,24,67,0,240,251,177,
      185,190,190,190,190,200,200,204,212,212,217,217,219,225,225,226,225,225,225,219,217,212,212,207,200,200,183,244,251,0,93,48,
      59,86,95,92,106,111,103,119,109,104,104,113,101,106,109,111,126,113,126,111,113,121,152,163,180,248,255,244,229,203,197,209,
      209,200,193,190,186,186,190,190,190,200,200,207,212,214,217,218,219,225,226,225,225,219,218,217,212,207,204,200,227,233,215,0,
      9,8,5,5,11,14,18,18,19,16,26,28,39,31,39,45,38,38,50,44,36,23,23,29,27,23,16,19,14,13,8,6,
      3,3,4,6,3,6,19,3,114,229,242,215,204,217,219,225,228,228,226,225,218,217,214,212,207,207,204,200,194,194,190,190,
      186,186,177,177,175,177,177,174,182,188,183,169,211,248,251,180,135,152,137,115,107,95,77,68,68,79,78,79,59,53,53,52,
      60,48,46,41,34,38,31,44,31,31,39,44,29,31,44,39,35,35,35,35,29,29,35,35,26,26,30,26,35,39,31,44,
      46,34,45,41,38,46,38,34,38,38,45,45,50,52,50,36,31,36,50,34,31,50,43,43,51,80,56,80,90,98,123,131,
      142,157,162,166,181,191,195,223,239,210,195,187,172,162,131,131,123,123,120,101,79,53,41,30,30,17,15,17,10,17,13,17,
      17,17,20,20,24,24,24,28,29,34,36,53,53,52,53,135,12,231,254,217,217,217,218,218,218,219,225,220,246,250,21,43,
      57,65,77,95,111,126,130,132,155,174,33,229,254,249,241,241,236,236,234,239,229,204,37,9,7,1,1,4,131,221,228,216,
      218,218,218,220,225,226,228,234,234,234,239,241,243,243,246,247,249,250,252,254,255,255,255,251,240,222,203,169,169,148,169,188,
      182,182,182,182,182,182,174,168,168,168,153,146,146,146,157,166,172,187,195,206,239,223,195,187,172,166,146,131,98,98,90,73,
      72,63,56,57,53,52,43,38,38,45,34,40,40,35,35,49,49,55,67,67,160,231,192,198,198,193,186,186,186,186,186,186,
      190,190,200,204,212,217,219,219,219,227,227,225,219,219,221,215,222,215,235,231,0,67,35,29,40,40,44,52,52,53,54,54,
      54,43,53,53,43,38,52,43,38,34,29,37,27,35,20,14,14,14,13,10,7,6,6,3,1,3,3,4,4,10,0,192,
      209,177,200,204,207,212,217,217,219,219,225,226,228,228,226,225,219,217,212,207,204,200,190,190,190,186,190,190,198,203,203,231,
      211,12,85,49,60,53,53,71,87,87,106,105,115,126,113,113,126,113,111,121,120,110,127,126,119,113,104,111,106,100,91,102,
      65,57,53,58,40,31,35,49,4,222,203,146,182,177,186,186,190,190,200,200,207,212,217,218,219,225,225,219,219,218,218,217,
      214,212,207,207,200,198,198,203,222,32,38,53,68,91,102,92,111,111,109,111,113,111,109,115,106,100,100,126,113,101,111,107,
      113,126,139,152,244,251,231,213,215,215,203,198,198,193,190,190,186,186,182,186,186,190,200,204,207,214,217,218,219,225,225,225,
      219,218,217,214,212,204,200,189,200,215,9,6,7,8,8,8,13,14,19,16,22,23,29,34,36,45,45,36,43,43,50,36,
      38,38,23,23,31,27,24,16,14,14,11,5,7,3,6,3,4,3,1,15,0,165,222,197,212,217,225,228,228,228,226,225,
      218,217,212,212,204,204,200,194,190,190,186,186,177,177,173,168,168,168,173,174,163,171,188,192,203,196,231,231,152,137,137,112,
      107,95,87,68,79,65,59,69,69,46,52,53,52,58,45,45,58,45,34,36,31,40,39,31,31,49,44,35,39,39,37,31,
      39,35,35,35,29,35,35,26,29,39,44,45,52,46,38,43,52,53,52,53,57,53,52,52,54,66,53,38,34,36,36,36,
      36,43,43,43,51,56,56,80,88,98,117,123,131,146,157,162,176,187,195,206,239,223,199,187,172,162,136,131,123,110,90,77,
      59,38,29,26,16,14,14,14,14,17,20,30,24,24,35,35,29,28,31,34,29,44,46,52,46,60,93,64,192,254,242,202,
      212,212,214,214,217,218,219,216,249,244,6,102,59,65,68,102,126,130,138,159,168,82,244,254,247,241,243,239,239,241,246,229,
      190,6,4,3,1,1,1,1,11,166,221,234,218,220,225,225,226,226,228,234,236,239,239,241,243,246,247,249,249,249,249,249,
      247,247,250,252,255,255,254,248,244,222,215,188,154,118,136,136,136,136,166,136,136,82,131,157,146,157,162,166,181,191,199,223,
      236,199,195,181,172,162,131,131,117,103,88,81,80,59,65,63,53,43,43,44,38,45,29,39,49,35,49,49,49,49,55,67,
      67,42,42,42,21,10,10,6,4,9,10,4,6,7,15,15,30,30,35,30,49,37,30,32,21,21,32,42,124,124,99,21,
      32,35,35,35,35,39,45,45,52,53,54,54,54,54,53,53,43,43,45,38,36,31,36,44,31,28,27,22,18,14,13,8,
      8,7,6,3,1,4,4,1,1,1,4,0,1,6,10,15,17,30,39,58,58,70,70,70,74,70,70,74,44,37,37,37,
      30,18,15,10,9,4,4,10,21,32,99,42,32,70,41,49,46,58,71,61,61,87,92,106,107,113,119,119,111,111,104,119,
      113,113,125,111,111,126,104,105,106,91,81,86,78,57,57,53,36,40,39,24,30,1,1,21,9,1,4,4,7,10,15,15,
      18,18,22,30,37,37,37,37,18,18,18,18,18,20,26,26,17,17,21,32,10,49,61,61,68,87,92,102,95,106,106,111,
      109,100,111,115,115,101,106,107,95,106,101,106,109,106,115,137,178,184,184,184,160,99,42,21,21,15,15,10,8,8,6,6,
      4,6,7,8,18,30,44,44,44,37,58,58,58,37,27,35,24,16,11,6,7,0,6,3,5,8,8,14,14,14,20,23,
      24,23,31,38,34,43,54,38,50,54,43,43,38,23,34,29,31,23,16,22,14,18,13,5,8,3,3,3,3,1,3,4,
      6,1,1,18,18,37,37,70,58,74,58,74,50,27,18,18,15,7,6,6,6,4,4,4,4,4,4,4,4,4,10,10,
      10,21,67,67,144,148,47,135,152,112,115,96,95,79,79,79,61,71,69,53,53,60,46,53,50,50,46,46,49,40,41,31,
      34,34,34,36,44,44,44,40,31,31,40,38,39,40,40,34,39,49,37,31,40,31,45,52,46,46,53,54,57,57,51,63,
      63,63,57,43,62,43,45,38,38,38,38,52,43,43,43,51,51,56,51,56,73,90,98,117,123,142,146,162,166,181,191,199,
      230,239,199,195,181,172,146,131,123,98,73,73,51,23,34,23,23,20,24,20,24,24,24,28,28,35,40,31,36,36,45,38,
      36,45,52,52,46,60,112,12,244,254,209,207,207,212,207,212,214,214,214,217,252,240,3,126,78,86,87,106,126,139,163,123,
      169,244,252,243,239,243,243,247,247,249,242,180,0,4,1,1,1,4,1,1,1,11,166,219,234,220,225,226,228,230,230,234,
      236,239,243,243,246,246,247,249,249,247,247,247,246,241,239,236,239,246,250,254,254,255,254,251,248,244,231,229,222,222,221,221,
      222,221,209,142,162,157,162,176,187,195,199,239,223,195,187,181,166,157,146,123,98,90,81,75,56,51,56,59,43,43,38,40,
      36,45,35,35,35,26,40,49,49,49,55,55,55,21,21,10,10,4,4,4,1,4,1,1,1,1,3,3,3,5,7,10,
      15,10,8,10,10,2,10,10,2,10,10,21,30,35,35,29,39,36,46,58,52,53,54,54,52,53,53,43,43,54,46,38,
      50,44,44,44,29,31,29,20,19,14,13,13,15,8,6,6,3,4,1,3,1,1,4,6,4,3,3,3,3,5,5,13,
      18,19,16,27,16,16,22,14,14,11,8,3,3,6,6,6,6,1,1,1,2,10,2,10,30,49,49,66,60,60,60,61,
      79,96,102,95,107,113,111,113,113,107,101,101,104,113,111,111,113,113,106,92,109,91,79,102,84,59,59,54,36,34,29,30,
      20,30,10,4,4,1,4,1,1,1,4,3,3,3,8,14,14,14,5,14,5,13,11,5,8,5,5,10,10,8,13,17,
      32,41,71,79,79,86,87,87,92,87,106,111,104,115,109,106,105,105,105,101,95,106,101,101,115,126,115,115,135,165,165,144,
      67,32,21,17,10,10,6,3,3,6,3,3,3,3,3,8,5,13,13,13,14,14,14,14,16,14,14,13,5,3,3,3,
      3,7,8,5,8,11,5,19,20,24,16,28,29,31,44,38,36,43,52,53,57,57,54,38,25,34,34,23,31,28,31,23,
      16,16,18,13,5,7,7,7,6,4,4,1,1,6,10,3,3,5,11,14,11,14,11,11,5,5,8,7,3,3,1,1,
      1,1,1,1,1,1,1,4,4,4,6,6,8,21,21,32,49,85,114,112,96,112,96,96,95,79,61,61,71,71,53,53,
      60,60,46,48,58,53,46,38,52,45,38,34,41,38,45,38,45,38,38,44,45,45,45,50,45,45,45,44,49,39,40,40,
      41,45,45,53,52,53,66,66,63,63,63,72,63,63,65,51,74,51,43,38,38,38,43,43,52,54,43,43,51,51,56,72,
      81,88,98,117,123,131,146,157,162,172,187,195,210,241,223,199,191,172,166,146,123,98,98,51,31,111,31,36,23,28,28,28,
      29,29,31,31,36,38,36,52,53,52,43,53,43,38,53,52,66,70,93,3,240,240,195,212,204,207,207,212,212,212,208,219,
      254,222,5,126,92,105,113,126,149,163,33,209,252,250,237,236,241,246,246,238,238,221,0,0,7,4,1,3,6,6,4,4,
      3,1,6,166,221,237,226,230,230,234,234,236,236,239,241,243,246,247,247,247,247,247,246,243,241,239,239,237,234,230,232,232,
      232,238,242,247,249,252,252,252,252,252,254,252,244,222,190,162,162,162,166,181,191,195,226,239,199,195,187,172,162,146,131,123,
      104,101,81,75,63,56,43,51,43,38,38,34,44,44,40,35,40,35,40,40,40,49,49,35,30,21,10,10,6,4,4,4,
      1,1,1,1,4,4,3,1,6,6,6,6,6,6,6,6,4,4,6,4,10,2,21,17,30,35,35,41,41,44,58,52,
      43,53,54,54,53,43,59,53,52,52,53,66,52,50,50,44,39,39,28,26,24,16,14,14,13,8,8,8,6,6,1,1,
      1,4,4,1,4,1,3,3,3,3,3,3,5,5,5,13,13,5,11,11,7,7,3,6,3,4,4,1,3,4,6,6,
      10,10,10,15,20,35,40,45,46,46,53,78,91,102,87,105,101,107,111,115,109,107,107,111,113,101,111,126,106,101,105,97,
      92,87,87,91,86,66,66,52,45,40,28,26,20,15,15,6,3,4,4,1,4,3,3,1,3,3,6,11,5,11,11,5,
      3,7,3,6,3,3,3,6,8,8,10,14,29,41,59,51,68,79,86,63,87,95,102,111,107,109,115,115,105,115,106,100,
      105,95,95,95,126,107,107,107,93,99,99,67,67,32,21,10,10,8,6,6,6,3,3,1,3,3,3,3,3,6,8,8,
      5,8,5,13,11,11,8,8,7,3,4,3,3,3,5,8,8,13,14,16,24,24,23,29,31,44,45,38,43,57,57,79,
      78,59,53,52,36,34,36,36,31,31,31,27,27,22,16,14,13,11,6,7,6,4,3,1,3,4,1,3,3,7,11,11,
      5,5,11,5,13,5,5,3,3,3,1,3,1,3,1,4,1,1,1,4,4,4,6,6,10,10,15,17,32,35,49,83,
      112,96,96,96,79,79,69,59,71,60,60,64,57,53,48,46,53,57,53,38,53,52,52,46,52,45,52,46,45,53,46,52,
      58,58,50,50,49,58,45,45,45,41,31,45,40,45,53,60,66,57,76,65,72,65,87,86,84,65,86,89,76,78,63,43,
      57,54,43,38,52,54,43,51,43,51,63,72,73,88,98,98,108,123,142,146,162,166,181,195,199,230,236,199,195,181,172,157,
      131,131,73,83,208,205,16,43,36,31,31,31,23,31,34,46,50,45,57,57,57,57,57,43,53,54,57,52,70,58,49,7,
      231,231,195,204,207,204,204,207,207,212,202,229,252,180,11,102,106,126,139,174,155,33,231,254,246,228,236,241,238,229,214,177,
      7,0,0,7,1,4,6,6,5,5,4,1,1,6,1,18,172,221,241,230,234,234,236,236,239,239,241,243,246,247,247,247,
      246,243,243,241,239,236,234,230,228,226,225,225,219,218,216,218,219,220,226,230,237,233,215,188,82,136,162,162,166,166,176,187,
      202,199,239,223,199,191,181,166,157,131,131,123,98,90,81,75,75,51,43,57,43,38,41,44,45,41,44,49,49,40,29,40,
      40,35,26,20,17,10,10,6,4,4,4,1,1,1,1,1,4,4,1,4,4,4,4,4,4,4,4,4,1,4,3,1,
      6,6,10,14,20,35,35,29,34,40,45,45,45,43,57,52,52,51,57,53,53,54,52,58,46,45,45,36,44,39,39,28,
      22,16,14,17,13,14,8,8,7,6,6,1,3,1,1,1,4,4,1,1,3,3,3,6,3,3,7,3,3,3,6,3,
      3,3,3,4,6,3,3,3,1,6,4,6,10,10,10,13,17,26,40,46,60,53,59,71,79,96,87,92,107,107,115,107,
      111,111,106,119,111,97,109,111,106,100,92,105,95,92,77,87,91,57,54,53,38,34,29,28,20,15,10,6,1,1,1,4,
      4,3,1,3,3,7,3,6,7,6,3,3,6,3,3,1,3,4,6,6,8,10,15,17,26,34,48,38,61,87,78,68,
      95,91,87,126,101,102,126,106,115,113,107,111,106,106,81,92,101,105,87,83,49,55,55,55,32,21,10,10,10,8,8,6,
      7,6,3,3,3,6,6,3,3,3,6,6,8,7,7,8,8,7,7,3,3,3,3,3,6,7,8,13,13,14,16,16,
      28,29,31,39,45,38,53,53,69,78,79,84,63,57,57,54,54,43,38,34,31,44,31,31,27,27,16,16,14,13,11,7,
      7,3,3,6,1,3,1,6,3,3,3,7,3,7,3,7,7,3,3,6,4,1,3,4,4,3,3,1,4,4,4,4,
      4,4,3,4,6,8,8,17,17,30,35,49,64,64,96,83,79,79,69,69,69,60,66,69,53,53,53,53,57,54,54,53,
      60,52,53,53,53,53,53,53,66,69,54,54,66,66,54,58,60,49,52,60,46,45,45,45,41,46,53,53,53,69,78,91,
      91,77,92,100,97,91,81,92,86,91,91,65,56,72,51,52,43,54,43,51,51,56,56,56,81,81,98,98,98,117,131,142,
      157,166,172,187,202,210,241,223,199,187,181,172,162,123,175,223,216,127,6,17,50,36,36,36,34,36,43,38,53,57,57,63,
      57,57,43,59,54,57,54,66,60,58,70,3,215,233,200,200,200,204,204,204,207,212,202,242,248,3,37,70,96,137,163,82,
      192,248,254,241,230,237,229,221,197,157,30,1,7,18,6,4,6,3,5,7,3,3,3,4,3,3,3,3,18,166,217,241,
      234,234,236,239,239,241,243,246,247,247,247,246,246,243,241,239,236,230,228,226,225,219,218,219,219,217,217,217,219,232,232,233,
      215,180,96,133,173,167,157,166,166,176,181,195,199,223,241,210,195,187,172,166,146,131,131,98,98,81,56,56,63,59,56,43,
      43,53,34,38,34,40,41,40,41,40,49,40,35,35,35,20,17,10,10,4,4,4,3,4,1,3,4,1,1,3,1,4,
      1,4,1,6,1,1,4,1,1,4,4,4,10,10,8,14,16,26,29,34,41,34,44,52,52,52,43,38,43,43,53,54,
      53,57,52,52,52,46,45,45,45,34,31,37,30,22,20,17,15,15,13,11,11,7,7,6,4,3,1,1,1,1,1,1,
      4,1,3,1,3,3,3,3,3,6,3,3,6,3,3,3,1,4,1,6,3,6,3,4,10,10,8,13,20,26,34,41,
      53,53,59,61,71,102,102,94,115,111,115,106,111,101,106,106,106,106,111,101,106,95,100,95,92,92,75,86,86,78,66,57,
      38,45,44,35,20,18,8,7,3,3,1,3,4,4,4,6,3,3,6,3,6,8,5,3,3,3,3,6,3,6,6,10,
      10,13,13,20,29,34,46,53,59,68,86,86,95,95,95,106,105,101,106,106,107,107,106,106,106,95,92,92,92,91,94,69,
      41,30,32,32,21,21,15,13,10,8,3,3,6,6,3,6,3,3,4,6,6,3,6,6,6,6,7,6,8,7,6,6,
      6,6,3,7,5,8,13,11,14,16,16,26,29,31,36,45,52,46,53,63,61,63,78,63,63,63,66,57,51,51,38,38,
      38,52,36,39,31,23,22,16,16,14,13,15,11,7,6,3,3,1,4,1,3,3,6,3,3,3,6,6,3,3,3,3,
      4,3,6,4,6,3,1,6,4,6,4,4,4,3,3,6,3,10,10,15,17,20,35,41,69,69,71,71,79,71,69,66,
      53,53,66,66,53,53,60,53,53,57,54,54,60,57,57,57,59,59,78,59,65,78,57,57,74,76,74,66,66,66,66,57,
      60,45,58,45,41,45,53,43,53,66,76,89,87,92,101,109,104,90,101,101,91,97,88,75,72,72,72,72,72,72,51,65,
      56,51,56,56,81,73,90,98,117,117,123,131,146,162,166,181,195,199,230,239,199,202,187,172,146,134,223,216,22,0,202,197,
      18,72,57,43,53,54,43,53,54,57,65,59,62,62,63,78,57,59,59,74,66,49,64,7,192,232,209,200,200,200,200,204,
      207,207,207,247,231,5,94,70,112,23,12,222,254,252,239,237,229,209,151,12,1,0,7,15,7,7,3,3,7,8,11,5,
      8,5,7,6,3,6,3,3,5,15,157,212,238,241,236,239,241,243,246,246,247,247,247,246,241,239,237,236,234,228,226,219,
      220,218,216,217,217,214,218,227,229,222,203,124,34,98,141,150,157,189,185,162,166,172,187,195,199,239,223,199,195,181,172,162,
      146,131,117,98,81,81,86,65,56,65,59,57,52,38,41,34,40,40,41,40,34,40,40,35,35,35,30,20,15,13,8,6,
      6,4,3,1,4,1,1,3,1,3,4,1,4,1,1,4,3,4,1,4,4,4,4,6,6,8,8,17,24,26,29,34,
      40,44,45,50,52,36,50,38,38,53,43,54,54,66,53,60,57,52,46,52,40,44,44,39,35,27,20,19,19,18,17,11,
      11,8,8,6,6,3,6,4,4,1,1,1,1,4,1,3,1,3,1,4,3,3,3,4,3,1,3,6,6,3,4,6,
      6,3,6,6,6,8,15,13,16,29,34,46,48,53,57,61,61,86,87,86,105,106,101,107,107,106,107,106,106,107,107,107,
      102,106,95,92,86,65,91,86,65,57,63,57,53,52,39,28,22,13,8,8,5,3,3,3,3,3,6,3,7,6,6,6,
      3,3,6,6,5,8,7,6,6,6,3,8,15,15,17,24,29,38,53,59,61,65,86,86,91,87,95,102,106,101,102,106,
      102,106,102,102,95,87,92,75,68,65,78,66,41,30,30,21,17,17,10,8,8,8,8,5,8,6,6,6,3,6,3,3,
      6,3,5,5,3,6,7,3,3,7,7,6,6,6,6,5,5,8,14,18,14,20,28,39,31,36,46,50,43,57,57,59,
      78,75,68,79,79,78,59,53,53,38,38,38,38,38,36,44,31,31,35,22,19,14,14,11,13,5,6,7,6,6,7,3,
      3,3,4,6,6,3,6,3,3,6,6,3,6,1,3,3,3,3,6,6,6,6,6,8,7,7,8,7,11,15,13,15,
      17,22,29,40,60,60,69,59,69,53,57,53,53,66,53,66,53,60,54,53,74,57,57,57,76,76,62,78,65,65,71,65,
      65,61,79,78,78,79,76,74,76,76,69,57,60,46,52,46,41,45,46,53,57,57,62,86,80,81,92,101,110,98,104,119,
      103,101,111,100,92,97,91,81,81,80,75,80,72,80,56,80,88,88,88,98,98,117,123,131,146,162,166,176,191,202,210,241,
      223,199,187,176,162,146,195,25,37,218,230,202,25,56,65,54,57,57,51,54,63,61,68,72,63,75,68,72,63,76,57,57,
      52,45,49,27,55,227,229,200,204,200,200,200,204,204,212,233,198,23,130,56,12,211,248,252,238,219,209,165,12,1,1,4,
      6,8,7,5,3,7,5,5,11,13,13,5,13,13,11,7,7,3,3,3,5,5,4,157,205,238,247,243,243,246,246,246,
      246,247,246,243,241,236,234,226,225,225,219,219,217,217,214,214,217,227,229,221,203,148,12,25,77,121,129,121,117,172,204,157,
      166,176,191,199,228,241,210,195,187,176,166,157,131,123,117,98,90,81,80,75,61,59,57,59,43,48,46,34,34,45,45,45,
      45,41,40,39,35,26,35,20,17,15,15,8,8,6,6,6,3,3,1,3,6,3,1,4,6,6,3,4,6,6,6,6,
      6,6,6,6,8,10,15,19,20,26,29,31,40,41,50,45,46,52,52,52,38,53,43,53,53,38,60,69,52,52,66,58,
      44,40,44,29,29,28,22,24,22,19,19,13,13,11,10,8,6,3,6,6,1,3,1,3,1,3,3,4,6,6,6,6,
      6,3,3,3,3,3,6,3,6,6,6,7,6,5,6,8,13,10,15,17,16,26,34,41,60,53,69,78,79,79,87,94,
      89,102,107,106,106,106,106,92,105,95,107,95,102,102,77,92,75,86,86,96,61,59,62,54,52,45,31,28,20,17,13,11,
      8,8,5,7,6,7,8,7,7,5,5,8,3,5,7,7,8,8,13,8,8,8,8,15,13,17,20,26,29,50,52,57,
      76,76,65,65,86,87,95,95,105,111,101,102,102,95,92,105,102,96,87,65,79,61,66,66,41,35,30,17,30,17,15,8,
      8,8,5,5,3,6,5,6,6,8,7,5,5,5,5,8,5,6,8,5,6,8,3,5,7,7,8,11,8,13,14,16,
      16,27,37,44,36,50,54,43,54,63,63,63,84,65,65,86,63,65,62,57,43,43,54,38,52,52,45,36,45,39,28,27,
      20,19,18,18,13,11,7,11,7,3,6,3,3,7,6,6,3,5,5,3,3,6,3,7,7,5,6,7,7,7,7,7,
      6,8,11,10,8,8,11,11,13,15,14,19,22,24,37,39,45,53,74,66,66,53,66,53,54,53,53,66,53,43,59,76,
      69,63,63,84,84,84,75,87,68,92,86,87,91,87,92,91,87,79,94,94,94,79,71,69,60,60,53,66,41,40,38,53,
      57,76,76,72,92,95,100,95,104,110,119,125,117,122,130,130,108,111,100,100,100,97,97,81,81,92,81,91,90,98,98,98,
      98,123,123,131,142,157,162,175,181,195,199,228,239,210,195,187,181,172,131,175,228,234,197,23,90,151,46,57,53,63,63,65,
      65,68,75,81,75,75,86,75,63,57,69,43,38,44,39,49,0,221,247,221,207,207,204,200,200,200,221,209,15,18,35,196,
      240,248,240,203,144,21,0,1,4,4,6,3,3,6,6,8,5,5,11,13,16,14,14,14,14,14,13,13,11,7,5,3,
      7,3,3,4,151,202,238,249,247,247,247,249,247,246,246,243,237,234,230,226,219,219,218,217,216,208,214,225,229,221,183,118,
      5,5,41,40,35,98,162,181,162,123,157,172,181,191,202,210,243,223,199,191,181,172,162,131,131,117,98,104,90,90,91,68,
      68,51,57,59,53,53,46,38,38,53,46,45,41,34,40,39,35,35,26,26,20,17,10,15,8,8,10,7,3,5,7,6,
      3,7,6,6,6,6,3,7,6,8,7,6,7,7,7,15,13,15,17,20,20,23,28,31,39,45,38,52,52,53,54,52,
      52,54,43,46,53,53,52,53,53,52,58,50,44,31,39,39,35,28,29,27,24,22,22,14,13,15,13,11,8,10,7,3,
      3,3,6,3,3,6,6,6,3,6,8,8,8,8,8,8,5,7,6,8,8,7,8,8,8,13,13,15,15,15,17,20,
      24,29,29,41,57,69,69,78,94,79,86,87,102,87,87,102,105,102,87,102,115,102,106,95,95,87,87,87,96,96,86,79,
      94,57,57,66,36,50,39,26,27,19,14,14,13,13,15,11,8,11,13,8,8,11,13,13,8,11,8,8,11,13,13,13,
      13,13,13,17,17,17,16,26,39,38,52,54,78,86,65,87,87,86,87,95,92,102,87,87,102,87,102,102,102,87,102,86,
      79,78,71,60,45,29,35,30,17,17,15,15,14,13,13,8,8,8,8,8,8,8,8,13,13,13,13,5,8,8,5,8,
      8,8,8,11,8,11,5,13,14,14,20,28,28,31,45,52,50,43,57,54,54,57,63,57,62,76,78,63,78,86,63,78,
      59,57,53,53,52,52,52,52,45,40,31,28,28,24,18,18,14,13,11,13,5,8,5,7,8,11,5,5,11,8,8,8,
      8,7,11,8,5,8,11,7,8,8,8,15,11,11,11,13,13,13,13,17,17,17,19,22,35,27,39,44,52,52,60,60,
      66,66,60,66,53,53,53,53,71,71,76,63,65,75,78,79,86,91,92,91,90,95,81,95,92,81,92,87,91,86,94,102,
      91,96,86,78,69,60,66,66,41,41,53,53,54,76,78,78,92,100,101,104,110,125,125,129,134,140,133,134,134,134,119,108,
      104,103,97,97,88,88,97,103,73,88,98,98,98,117,123,123,131,146,162,166,181,187,202,199,239,230,199,202,187,181,162,205,
      223,185,0,50,223,220,13,75,78,65,75,89,56,75,81,92,81,91,75,78,78,62,69,54,44,44,37,35,6,165,252,242,
      197,207,204,204,200,209,221,169,4,15,30,211,211,30,2,18,15,18,15,6,6,3,1,3,3,5,8,5,5,11,13,14,
      22,16,20,22,18,22,18,14,14,15,7,7,7,6,7,11,1,126,195,227,249,250,247,246,247,246,241,239,236,230,228,226,
      225,219,218,216,218,227,229,227,200,93,4,1,8,13,8,26,51,17,77,181,208,189,162,176,187,197,199,234,239,199,202,187,
      172,166,146,131,123,117,98,98,90,81,77,75,65,59,57,57,53,51,53,48,53,52,52,38,34,45,40,39,35,35,35,35,
      30,17,17,18,11,8,11,15,8,8,8,8,11,8,15,8,6,5,3,7,7,8,8,8,8,10,15,15,14,14,30,30,
      35,26,29,39,34,40,58,53,52,66,66,70,70,52,53,52,60,60,52,60,58,52,52,58,44,40,36,45,49,40,39,27,
      26,24,24,20,19,17,14,15,15,11,11,7,8,5,7,3,7,10,15,5,5,13,8,8,11,11,15,15,8,8,11,15,
      15,15,15,15,13,13,17,17,17,17,17,20,26,29,34,46,53,53,76,94,94,94,96,87,87,91,87,92,105,96,102,115,
      115,115,115,115,115,115,105,94,102,87,94,78,78,66,66,53,46,52,44,40,37,27,19,19,17,14,15,13,17,15,14,15,
      13,13,13,14,18,17,13,14,13,13,15,15,15,13,14,14,20,20,29,40,45,53,66,76,94,102,102,87,96,91,87,102,
      91,87,96,87,87,75,87,79,87,106,115,105,115,102,79,83,70,49,29,26,20,20,17,17,19,14,14,15,13,13,13,13,
      13,17,17,14,13,14,15,14,13,13,13,13,5,13,15,15,14,18,14,14,17,19,35,49,49,44,46,46,52,43,57,54,
      57,57,76,63,57,62,94,94,94,102,94,83,76,66,66,74,52,48,46,38,36,44,39,39,29,24,24,19,20,14,18,18,
      18,18,15,13,13,13,13,13,15,11,11,13,8,15,13,8,13,13,13,18,15,17,17,17,17,13,14,19,19,14,19,22,
      20,22,24,35,35,35,44,44,45,46,53,53,66,74,74,66,69,60,61,59,65,84,59,76,86,87,77,92,105,103,101,100,
      113,101,101,109,103,101,101,92,91,102,105,97,102,105,94,86,84,76,57,66,58,60,53,57,57,57,63,63,89,102,101,104,
      125,117,128,133,140,143,145,143,147,147,134,134,134,116,103,104,90,90,90,98,90,108,98,98,117,123,123,131,142,146,157,170,
      176,181,195,199,223,241,223,199,195,187,172,166,146,14,168,230,226,156,72,92,75,75,75,75,84,87,81,92,91,91,77,77,
      65,65,57,53,46,44,35,22,30,0,222,240,214,200,207,207,200,227,215,49,26,40,58,27,14,58,55,30,15,8,6,3,
      6,3,8,3,5,5,5,14,14,18,20,16,16,24,27,24,16,16,22,22,14,13,8,7,7,7,6,6,11,1,49,181,
      212,238,250,249,246,243,241,236,234,228,228,225,225,220,216,225,238,233,215,183,55,12,12,14,13,13,6,56,172,136,18,39,
      176,162,166,181,191,202,216,243,223,199,195,181,166,162,146,131,123,117,104,90,73,81,77,56,68,59,59,57,43,59,53,51,
      53,38,53,52,45,53,34,40,39,40,35,26,24,20,30,17,14,19,13,3,5,18,15,15,15,13,15,15,10,8,8,7,
      15,11,11,13,18,13,5,13,17,20,24,26,35,39,40,31,41,44,50,52,58,112,52,23,16,25,112,70,53,60,66,60,
      49,58,45,34,45,36,45,44,29,16,23,35,24,26,20,20,5,5,14,14,17,11,15,15,8,11,8,8,8,3,3,14,
      17,15,13,13,15,11,8,15,13,13,5,2,3,2,2,14,35,37,20,30,20,24,30,26,29,41,46,60,53,57,76,38,
      51,96,87,102,102,92,87,86,78,94,102,115,68,73,77,73,33,56,61,56,25,61,83,69,57,66,57,66,60,58,52,36,
      14,12,35,24,24,20,22,30,13,5,14,17,18,16,14,17,19,19,14,16,14,17,17,17,19,19,16,16,26,29,38,38,
      43,25,25,43,51,33,68,112,115,95,96,87,105,102,92,102,92,87,86,102,105,95,56,33,51,51,51,25,25,34,40,40,
      39,24,24,24,24,14,19,17,14,14,14,17,30,13,14,20,20,19,19,14,14,14,14,17,16,14,17,17,20,14,14,19,
      37,70,16,12,12,34,112,58,60,53,57,57,69,69,59,76,84,84,94,51,51,56,25,25,25,23,25,23,53,53,52,45,
      36,40,31,39,37,28,24,24,20,37,49,13,2,1,14,49,30,17,17,14,18,18,13,15,13,13,18,13,18,18,13,5,
      5,5,5,5,17,49,30,30,30,24,28,35,26,35,49,37,39,45,45,52,52,53,53,53,69,66,76,84,79,78,84,91,
      65,84,89,91,97,92,92,100,104,103,119,120,104,104,104,120,120,126,113,109,106,115,113,107,105,102,102,102,86,78,59,76,
      48,59,59,65,84,65,63,86,89,87,109,113,113,127,123,141,142,145,153,145,143,147,143,140,140,140,125,125,117,98,110,98,
      98,98,98,117,117,123,131,131,142,146,157,162,172,181,187,202,199,236,236,210,202,191,181,166,98,194,236,226,128,98,117,101,
      95,81,81,97,91,81,88,91,91,75,89,75,65,63,57,53,50,44,27,17,15,10,0,215,233,212,204,207,217,229,178,3,
      20,30,40,58,37,30,15,15,8,3,3,8,7,3,8,11,11,13,14,18,16,28,28,23,23,36,23,29,31,23,28,27,
      16,14,13,8,7,7,6,3,3,11,13,6,149,195,225,242,249,247,241,239,236,234,228,226,225,228,242,248,233,203,67,7,
      16,17,14,16,16,16,29,19,51,195,205,168,98,170,181,191,202,199,241,236,199,202,187,176,166,157,131,131,117,98,98,90,
      90,81,77,77,68,61,78,69,59,59,57,57,57,53,53,53,69,53,45,45,40,40,39,28,24,20,19,19,30,19,55,165,
      37,18,17,17,14,13,15,13,13,13,15,8,11,15,13,18,17,85,165,55,18,24,24,26,39,44,44,40,45,44,44,58,
      23,3,58,192,196,137,6,23,83,38,45,52,46,41,45,34,31,31,44,40,114,180,85,31,40,39,26,30,165,144,14,17,
      17,17,15,15,11,15,13,5,18,165,144,11,19,17,17,14,14,13,14,13,18,17,144,165,165,165,165,37,0,2,49,28,
      26,35,35,41,40,41,45,48,83,78,83,180,180,74,87,102,87,87,68,78,79,86,102,105,180,180,180,180,180,180,180,180,
      180,137,102,78,66,53,54,57,52,60,52,93,180,152,16,49,35,20,35,5,144,165,37,22,30,22,22,20,20,22,22,22,
      22,16,20,20,26,35,28,31,29,34,45,43,52,165,180,180,180,180,163,23,12,107,106,96,96,102,92,102,102,102,86,115,
      105,137,180,180,180,165,180,165,180,135,49,58,45,31,31,37,26,16,16,17,19,19,14,24,14,144,144,14,35,20,26,26,
      24,17,17,20,17,20,19,20,24,26,26,49,2,1,165,196,192,94,2,25,79,59,76,57,51,63,76,94,63,76,84,163,
      180,180,180,180,180,165,180,180,94,71,66,45,36,40,29,37,37,30,30,24,70,2,1,144,196,196,85,0,14,35,16,17,
      20,18,17,13,14,15,15,18,22,19,114,180,165,165,165,165,18,0,16,35,29,40,39,39,40,45,41,45,49,45,38,53,
      66,53,43,66,76,69,94,92,91,92,95,95,81,102,106,102,100,95,101,104,121,121,121,125,121,110,127,125,121,120,119,113,
      113,113,107,101,102,102,102,102,87,86,76,57,43,61,68,75,72,91,91,91,77,91,100,111,120,125,129,129,133,142,156,150,
      151,150,145,150,145,143,133,123,123,123,123,123,117,117,128,123,123,123,123,131,142,131,146,162,166,176,187,195,202,210,241,223,
      199,195,187,176,146,197,220,80,123,123,98,90,90,90,90,81,92,81,88,81,75,91,80,56,65,57,54,54,45,31,24,17,
      15,10,9,42,222,233,229,217,233,211,21,10,10,17,24,29,17,10,8,8,8,8,8,8,8,8,13,14,14,14,20,24,
      28,31,34,38,36,34,43,36,31,36,31,16,27,19,18,13,11,7,3,3,7,6,8,13,1,55,186,197,221,238,247,247,
      246,243,243,242,247,254,255,244,178,9,19,26,20,14,16,23,29,31,50,56,51,110,208,189,157,176,189,202,199,230,243,210,
      199,191,181,172,162,146,131,123,117,98,98,90,90,81,77,77,77,68,65,78,78,59,59,57,53,57,57,53,53,59,52,52,
      40,34,44,35,30,24,20,16,32,0,211,251,211,1,49,15,14,14,14,14,17,14,14,17,15,13,14,32,1,211,251,211,
      4,70,28,35,46,45,58,49,45,53,83,16,114,231,248,248,248,248,240,180,15,70,40,45,45,34,29,40,31,29,70,1,
      222,251,211,5,93,58,16,144,248,231,0,85,19,17,17,14,15,15,17,3,165,251,231,0,49,14,17,17,19,17,17,19,
      55,1,240,251,248,251,251,251,244,211,4,83,41,49,41,41,41,58,52,46,60,94,34,248,244,15,112,96,96,102,87,87,
      96,115,137,90,248,251,251,251,248,251,251,251,251,180,73,106,83,69,71,78,57,83,94,70,240,251,196,4,32,30,0,222,
      251,231,7,70,26,26,29,29,29,26,30,24,26,23,29,26,28,29,40,34,23,40,38,70,16,244,251,251,251,251,251,248,
      222,56,130,95,96,96,96,91,86,94,102,137,25,211,251,251,251,251,251,251,251,231,11,112,41,39,31,29,26,20,22,20,
      19,22,30,15,180,251,248,165,18,35,29,26,35,24,20,16,17,22,20,22,26,29,93,5,211,248,251,251,251,248,231,165,
      37,76,53,53,57,53,78,76,84,83,144,248,251,251,251,248,251,251,251,251,165,44,70,38,45,40,39,35,35,28,28,49,
      1,196,244,251,251,251,251,240,165,7,49,20,20,17,17,17,17,19,17,20,70,0,231,251,251,251,251,251,248,231,114,44,
      60,46,45,58,66,66,58,52,60,52,66,53,53,57,59,76,78,84,102,87,105,109,100,106,100,106,102,95,106,107,113,121,
      130,132,130,125,121,125,129,125,130,134,130,126,121,111,106,101,100,102,102,102,94,84,76,57,61,65,87,87,77,92,100,105,
      105,105,109,119,130,119,125,129,133,145,150,150,156,164,158,150,150,145,145,142,131,142,142,133,123,131,123,123,133,142,142,142,
      131,146,146,162,166,172,181,187,195,199,223,243,210,205,195,187,181,162,98,146,131,123,98,110,98,98,98,90,77,100,100,81,
      81,80,72,56,65,57,57,52,31,29,24,19,15,13,15,10,124,213,231,247,231,160,6,17,15,19,24,24,17,15,8,8,
      5,13,8,13,13,17,14,18,19,16,23,23,36,36,52,54,43,43,43,36,43,50,31,28,28,24,18,18,14,11,8,7,
      3,3,3,10,11,7,0,37,157,181,200,221,229,233,240,240,248,240,211,33,73,96,48,48,38,34,48,61,43,52,56,90,
      117,117,125,153,170,176,191,202,210,247,223,199,195,187,181,166,162,146,131,123,110,98,73,73,77,77,81,77,77,68,87,65,
      63,65,59,51,59,59,57,53,38,66,66,60,45,46,40,37,29,28,24,20,55,0,222,251,211,3,49,18,17,14,14,14,
      18,19,19,30,19,17,18,32,0,211,248,211,9,70,35,35,40,40,49,49,53,96,48,180,248,248,231,196,196,222,240,248,
      196,18,70,40,29,29,34,41,49,46,70,1,211,248,196,14,93,49,23,144,244,231,0,55,30,22,24,20,14,17,30,7,
      165,248,231,0,55,16,14,19,20,22,20,30,70,7,240,248,211,211,222,222,248,251,231,3,70,41,41,60,66,52,60,46,
      46,70,35,248,244,10,115,79,96,79,65,78,71,96,102,94,211,222,211,231,248,231,222,222,222,114,57,94,59,69,69,69,
      66,66,83,37,144,248,248,9,49,21,180,251,244,42,30,49,39,29,29,39,34,34,29,39,31,34,29,31,34,34,45,45,
      52,38,48,83,11,244,248,211,211,222,222,240,251,222,50,137,102,87,102,115,91,102,84,126,51,211,251,231,222,222,222,222,
      222,196,36,66,46,40,39,29,29,29,24,35,35,28,70,0,231,251,248,231,3,112,48,41,35,26,23,20,20,24,26,24,
      35,70,1,222,254,248,222,211,211,231,251,244,99,83,79,71,66,57,66,78,94,62,144,222,222,211,231,248,231,222,222,222,
      99,18,39,31,40,44,40,35,35,28,49,0,222,254,251,222,211,211,231,251,248,196,4,37,22,30,19,30,20,20,35,37,
      85,0,222,248,222,211,211,211,231,251,240,7,93,58,53,60,66,66,66,66,60,57,66,76,57,65,78,86,87,79,102,105,
      101,111,109,113,111,107,111,111,113,126,121,132,147,127,127,138,138,147,141,140,147,130,121,121,104,107,113,113,107,106,102,102,
      87,65,76,57,61,86,91,100,90,103,103,109,116,111,116,116,120,122,128,133,142,145,150,150,156,161,161,157,157,161,158,157,
      150,142,142,150,142,142,142,142,142,142,142,142,146,146,157,162,166,172,181,187,191,202,199,236,239,210,205,195,187,176,166,162,
      146,146,123,131,123,98,110,90,90,81,81,81,81,75,56,56,65,57,57,38,34,31,24,18,13,13,13,15,5,16,178,244,
      201,0,21,8,17,20,16,16,19,14,17,13,13,15,17,14,18,22,22,24,24,28,23,36,38,43,54,54,57,43,51,62,
      62,52,38,29,29,28,24,22,18,13,15,11,5,3,7,6,7,8,13,11,3,30,95,141,169,198,203,196,165,26,82,152,
      115,64,64,61,64,68,95,95,91,103,98,98,110,133,158,170,176,187,202,199,243,239,199,202,191,181,172,162,157,146,131,123,
      98,98,98,90,90,90,81,77,87,87,86,79,77,61,59,63,57,65,59,53,59,53,53,66,60,49,44,40,39,31,35,24,
      55,0,211,248,196,11,49,18,14,14,19,19,19,20,22,20,20,20,19,49,4,211,248,211,4,49,26,35,37,29,35,39,
      58,83,49,244,248,160,0,0,0,0,124,231,244,165,30,45,29,29,29,39,39,39,70,7,211,244,196,7,49,49,23,144,
      240,222,9,55,20,20,20,24,20,20,24,5,165,248,231,0,37,22,22,30,20,22,22,24,49,4,240,244,42,4,6,4,
      2,231,251,211,4,70,48,48,59,53,66,53,53,66,30,240,240,30,96,78,53,59,53,53,48,60,66,70,4,4,0,196,
      251,211,0,4,1,26,53,60,66,53,48,38,45,45,39,49,0,178,248,240,7,23,244,248,160,15,49,24,31,31,39,34,
      58,52,45,46,38,38,38,38,43,52,52,53,53,53,53,94,13,240,244,21,10,16,28,50,240,240,30,70,83,78,86,94,
      102,84,66,93,14,211,248,211,1,12,12,16,8,23,45,40,40,34,45,45,38,45,46,39,39,46,35,114,248,231,231,248,
      32,31,41,34,34,29,26,29,39,29,35,40,70,13,211,251,240,124,0,13,7,0,196,211,21,58,52,52,53,53,45,49,
      58,58,37,0,0,0,196,251,211,0,0,0,16,44,31,39,31,44,31,37,39,49,10,180,251,240,124,4,14,14,0,184,
      248,248,42,21,37,24,20,26,26,28,35,37,70,7,222,248,184,0,6,18,4,222,248,165,16,66,53,54,57,69,83,83,
      78,79,78,79,87,87,87,87,101,100,106,111,111,120,120,125,130,125,125,129,138,138,129,141,127,141,141,151,141,141,143,151,
      141,138,130,125,113,121,130,113,105,102,102,96,86,78,76,57,79,68,87,92,101,104,104,108,119,116,119,125,125,125,133,140,
      133,145,156,164,161,161,170,170,161,170,161,157,161,157,146,158,158,142,142,146,146,142,142,146,157,157,162,162,162,166,176,181,
      187,195,205,210,243,230,199,202,187,181,166,162,157,146,162,138,123,123,125,98,88,81,97,97,81,81,56,56,56,63,51,54,
      38,31,26,14,14,13,8,8,15,8,2,99,10,15,10,15,17,20,22,22,24,16,19,17,14,17,14,14,16,27,28,31,
      31,31,36,43,54,51,62,57,57,62,51,51,51,43,38,34,29,29,26,24,16,18,13,13,13,8,7,7,5,8,8,11,
      13,13,5,13,13,5,11,23,64,135,112,96,96,64,87,87,95,95,113,113,127,38,101,123,142,157,170,181,189,202,199,236,
      246,210,205,195,187,172,166,162,146,131,131,117,110,98,98,90,90,90,81,95,87,68,87,86,87,56,68,75,59,78,78,66,
      63,57,53,57,53,60,52,58,58,49,29,29,70,4,222,248,196,7,49,20,19,19,17,19,22,30,20,24,24,24,28,49,
      6,211,244,211,8,70,35,39,40,37,35,35,70,3,211,248,211,4,85,30,32,85,7,196,240,211,9,58,29,29,35,39,
      37,44,85,6,211,240,196,5,49,35,14,144,240,222,4,55,20,20,20,20,20,20,30,13,165,244,222,9,55,24,19,24,
      24,24,24,26,49,3,240,240,165,49,55,55,1,2,240,240,4,94,60,46,53,60,60,46,60,66,49,240,240,30,96,83,
      83,69,60,60,53,60,83,60,70,85,18,196,248,211,32,114,70,46,48,69,69,66,53,53,58,52,45,45,85,4,211,251,
      222,231,248,211,6,83,41,41,49,44,45,46,60,54,53,52,43,52,38,57,54,53,57,53,53,53,66,83,14,240,244,99,
      64,112,95,5,240,240,18,39,58,57,78,76,76,76,54,93,16,211,248,211,3,58,50,43,50,93,45,45,45,52,45,46,
      52,38,52,41,34,93,0,222,248,124,178,248,211,4,55,29,34,40,40,41,44,39,39,45,85,3,244,248,184,11,114,49,
      70,55,11,11,36,31,31,40,50,45,50,52,58,58,44,49,85,9,211,248,211,9,85,49,39,31,40,44,44,44,44,40,
      39,93,0,231,251,184,0,55,55,49,85,0,211,251,222,1,70,35,35,29,26,35,35,35,70,4,222,248,196,13,55,55,
      0,231,248,165,23,83,54,53,76,78,78,86,92,91,92,91,105,92,92,105,106,106,113,120,130,147,128,138,140,140,141,133,
      143,151,141,145,141,143,143,153,153,151,151,141,147,140,138,130,120,125,121,113,111,100,92,102,86,59,66,54,79,87,95,92,
      101,104,117,125,125,129,125,128,129,129,133,129,145,145,145,161,167,162,170,170,170,170,170,167,161,161,161,158,157,157,157,146,
      157,157,157,146,157,157,157,162,162,170,176,181,187,191,202,199,223,247,223,199,195,187,181,166,166,123,216,220,36,131,123,110,
      103,103,88,90,90,56,77,75,65,59,57,53,38,31,28,24,19,13,8,8,6,7,10,1,8,10,13,17,16,24,27,24,
      24,24,24,20,19,20,19,24,28,28,31,44,44,43,43,43,54,57,51,51,63,63,63,57,51,51,43,38,25,36,31,31,
      29,16,14,18,14,5,11,8,5,8,8,8,11,5,13,14,20,26,35,49,49,70,83,61,87,107,107,126,121,127,132,133,
      49,208,181,110,162,166,181,194,202,199,223,249,223,199,195,191,172,172,162,157,146,142,131,123,117,110,104,104,101,90,92,87,
      86,75,92,87,77,68,87,105,91,91,102,78,65,71,71,57,57,62,53,60,45,45,31,29,70,0,211,240,196,7,49,24,
      24,30,30,30,30,30,22,22,24,24,35,49,6,211,240,211,3,70,40,29,29,29,29,35,49,0,222,240,178,28,83,40,
      35,49,18,144,231,222,3,70,34,29,40,49,35,29,58,7,211,240,192,4,37,37,16,114,231,222,3,49,30,20,17,16,
      19,19,35,13,178,240,222,9,49,24,22,20,26,26,26,28,70,3,231,240,99,15,30,30,70,30,231,240,37,39,49,40,
      58,46,46,46,60,57,49,240,240,18,71,64,60,60,60,60,69,66,60,58,37,70,11,196,244,211,7,70,49,50,52,57,
      66,60,69,66,66,57,66,66,70,83,32,231,248,248,222,0,55,41,48,53,53,54,53,59,69,59,76,57,59,69,57,76,
      63,57,59,57,66,53,53,70,11,240,240,180,180,180,192,231,251,222,30,112,78,59,79,76,57,83,74,102,25,211,248,244,
      248,248,248,248,244,32,94,66,53,53,46,52,45,40,44,38,44,15,67,248,231,9,21,231,240,85,52,46,41,46,46,41,
      40,29,40,31,27,30,244,240,32,66,37,35,35,37,60,60,45,38,45,45,45,44,58,58,58,50,44,27,49,1,196,248,
      211,1,35,28,37,31,31,44,50,44,44,49,49,58,11,240,240,42,9,18,18,30,35,22,196,248,231,0,70,35,35,35,
      35,29,35,39,70,4,222,248,211,180,192,192,222,251,240,14,102,79,84,86,86,87,105,105,100,103,109,105,105,105,105,106,
      111,113,120,129,147,140,140,147,143,140,141,143,150,153,153,153,150,150,158,161,153,150,153,151,140,140,130,121,121,125,121,113,
      109,105,102,102,84,57,54,52,61,87,92,100,104,119,125,125,129,129,140,143,143,140,143,145,153,150,150,157,161,161,170,175,
      175,179,176,179,176,170,175,170,162,161,157,157,157,157,162,162,162,162,162,162,162,166,176,176,185,191,195,205,199,236,246,210,
      205,195,187,176,172,172,162,226,220,14,123,117,108,98,104,90,90,81,73,56,65,65,76,43,52,36,31,28,19,17,13,11,
      8,8,6,13,8,13,15,14,24,28,29,28,28,27,28,24,24,27,24,35,29,44,38,50,50,53,51,63,65,63,72,86,
      72,84,63,72,59,51,51,51,43,43,52,36,36,29,16,24,16,14,13,8,8,11,8,8,5,11,8,13,13,14,20,26,
      40,58,64,68,95,107,132,132,132,132,150,34,214,223,168,157,170,181,189,197,208,210,249,236,199,202,195,181,172,166,162,146,
      157,142,131,142,129,110,110,121,104,106,101,101,100,92,92,77,77,87,87,105,102,92,87,77,87,87,86,63,78,76,69,60,
      66,45,40,44,70,7,211,240,196,5,49,35,35,29,31,35,35,26,22,30,30,24,35,49,3,211,240,196,11,70,39,39,
      39,39,39,35,55,1,211,240,165,15,49,35,20,14,1,165,240,211,11,83,41,41,58,40,28,35,49,4,211,231,196,14,
      58,49,23,114,231,211,6,49,19,20,19,20,20,20,35,5,165,240,222,4,70,24,24,26,26,24,26,35,49,6,231,240,
      99,31,49,35,49,15,231,231,30,27,35,50,58,49,60,60,60,66,49,231,231,55,44,48,53,60,64,71,78,60,58,58,
      49,49,11,196,244,211,8,83,60,53,57,69,69,57,60,54,62,76,66,54,60,60,23,165,231,231,42,30,41,46,53,57,
      61,76,68,87,65,65,86,65,65,78,78,65,65,56,59,61,59,53,69,83,13,240,244,248,248,248,248,248,231,165,97,96,
      96,66,76,76,53,52,38,112,25,211,244,231,231,231,231,231,231,32,94,71,53,53,48,46,36,31,39,31,70,0,222,251,
      196,1,7,211,244,211,16,93,58,49,46,46,41,40,40,40,31,55,240,240,3,49,35,35,29,35,70,83,45,45,46,52,
      34,45,58,58,58,45,31,30,55,1,196,244,201,11,49,35,49,40,45,45,49,44,44,39,37,49,11,231,240,114,58,44,
      35,30,85,18,196,251,222,4,85,49,39,41,45,45,41,49,70,4,222,244,248,248,248,248,248,240,165,73,137,102,105,105,
      105,126,116,111,111,119,120,119,113,119,120,120,120,130,138,140,147,147,151,151,151,151,151,153,158,164,161,159,159,159,161,153,
      150,153,153,151,134,130,134,127,130,121,113,106,105,105,102,91,84,57,54,52,69,59,77,92,92,101,110,110,123,143,151,151,
      156,150,150,156,159,158,157,167,162,170,175,175,179,179,176,185,185,181,179,175,175,170,170,170,162,162,161,170,170,170,170,170,
      166,175,176,176,181,191,191,202,205,210,241,243,210,202,195,187,181,172,166,142,226,216,45,133,123,110,98,90,88,81,56,73,
      75,65,59,53,52,38,34,31,24,20,14,13,15,11,11,13,15,17,18,22,28,29,31,31,31,37,28,29,31,31,31,36,
      36,38,43,51,51,62,65,72,68,75,86,89,75,72,75,72,65,62,51,51,43,43,38,38,34,34,31,23,24,20,16,14,
      18,13,11,11,13,11,13,13,14,17,16,26,40,46,71,95,101,121,138,138,151,153,48,214,230,170,150,166,176,185,195,205,
      210,246,243,210,205,195,187,181,175,166,157,157,146,146,133,131,133,128,117,110,110,104,104,104,104,101,106,95,81,77,97,105,
      92,102,87,92,92,75,87,87,68,91,76,66,74,66,50,36,70,3,211,240,196,27,93,70,70,70,58,44,39,29,30,30,
      24,30,24,49,5,196,240,196,11,70,35,39,39,49,41,40,58,16,192,240,211,0,32,21,42,231,211,222,240,196,16,58,
      40,40,39,35,29,35,49,3,196,240,192,7,112,85,22,144,231,211,4,30,24,22,20,24,26,30,30,14,165,240,222,1,
      49,28,26,26,35,35,29,39,58,11,231,240,114,70,85,85,0,165,240,222,0,58,49,60,60,60,60,60,49,46,55,231,
      231,32,58,60,60,66,78,69,60,83,66,66,70,70,14,196,240,211,14,93,69,78,71,76,78,76,76,74,84,78,57,69,
      60,49,34,55,240,231,0,49,35,48,76,78,79,87,87,87,77,87,86,89,77,87,68,75,86,68,65,65,76,57,69,70,
      3,231,240,211,211,211,240,231,0,39,83,79,78,78,71,59,53,52,38,70,5,211,240,196,0,1,0,4,3,93,53,53,
      53,53,53,41,38,34,45,49,39,114,244,244,244,244,244,244,240,231,11,60,45,45,45,52,45,45,38,38,66,15,231,240,
      178,3,93,70,93,93,5,2,53,46,38,45,44,49,58,38,50,44,39,31,49,7,196,240,211,3,70,44,58,58,45,58,
      45,44,40,39,44,70,11,222,248,196,11,137,70,70,114,0,231,251,196,3,70,45,45,46,46,60,52,52,70,4,222,244,
      213,211,211,240,240,18,51,107,101,95,106,103,115,130,119,130,130,121,130,134,134,130,121,125,138,134,129,143,151,151,145,153,
      159,159,158,158,164,161,161,164,164,158,158,156,153,153,141,140,130,130,134,130,126,119,101,102,102,100,102,84,57,54,53,46,
      46,57,86,91,77,101,121,110,117,141,151,150,156,156,156,150,167,162,167,161,170,173,175,175,179,185,176,185,189,189,185,185,
      175,175,179,175,170,170,167,166,170,175,166,170,175,176,181,181,181,187,191,195,202,208,210,247,239,210,205,195,187,181,172,162,
      146,223,218,48,133,131,98,98,104,97,77,80,75,65,59,43,54,43,34,31,37,24,16,14,18,14,15,13,14,19,22,24,
      29,31,36,39,40,31,44,31,45,52,43,54,43,38,51,63,56,72,72,91,91,75,92,81,102,92,75,65,72,62,57,51,
      51,62,43,38,45,38,44,36,29,28,24,20,19,14,14,14,13,13,14,14,16,22,28,31,34,53,68,95,113,127,133,151,
      161,48,214,230,181,167,179,179,187,191,205,210,241,247,210,208,195,195,187,176,166,162,162,146,157,157,150,133,133,128,117,117,
      110,125,121,121,120,119,113,103,95,92,95,106,100,95,107,100,81,102,87,87,91,77,65,94,76,52,52,38,70,3,211,240,
      178,0,3,1,3,1,16,41,39,26,28,24,24,24,26,49,11,211,240,196,11,70,35,29,29,41,58,45,40,44,21,222,
      240,196,0,0,0,211,231,244,231,55,52,40,35,35,26,30,29,26,49,27,144,231,231,9,0,0,0,231,240,180,13,49,
      24,30,30,20,20,20,30,11,165,240,222,0,49,29,35,35,35,35,35,39,60,5,222,231,9,0,1,0,144,244,240,165,
      15,60,46,60,60,46,45,49,49,31,30,231,231,55,66,60,60,70,64,69,66,66,66,74,58,70,14,196,240,211,18,93,
      78,78,79,86,94,78,84,84,102,86,78,78,66,58,16,55,240,231,3,70,69,76,78,79,87,96,96,87,96,105,106,95,
      77,92,95,87,86,65,63,57,76,57,57,70,14,231,240,21,13,9,211,244,211,0,93,78,94,79,59,53,46,45,36,70,
      3,196,240,196,0,5,12,5,2,16,71,43,53,53,40,46,45,40,34,70,0,222,244,231,231,231,231,231,222,240,192,7,
      49,29,40,45,45,38,45,46,60,5,178,240,240,55,4,12,5,0,222,222,18,70,46,46,60,52,45,38,46,52,36,31,
      70,7,196,244,211,3,70,58,58,60,52,45,45,49,40,44,58,74,27,144,240,240,165,0,12,23,1,211,251,240,1,30,
      41,60,60,66,66,60,54,54,93,7,222,248,196,6,11,196,248,231,3,115,101,111,111,119,134,127,134,138,147,147,134,140,
      140,140,140,140,141,133,143,151,155,153,159,159,159,164,158,168,161,167,168,167,164,164,164,164,153,141,140,130,121,120,130,126,
      113,111,106,92,102,87,86,63,66,53,52,46,48,43,59,65,86,81,101,110,125,123,143,151,159,164,161,161,161,170,175,170,
      175,175,175,175,176,185,189,189,189,191,189,189,181,179,175,176,179,176,179,172,166,176,166,172,175,172,176,176,181,187,187,191,
      197,205,206,223,249,236,210,202,195,187,176,172,162,150,223,220,51,117,131,98,98,90,81,81,91,56,51,51,51,43,52,45,
      36,28,26,20,16,19,14,14,19,22,24,29,29,44,44,36,23,36,52,45,52,52,52,54,57,62,63,72,72,81,80,92,
      97,75,92,100,92,77,91,80,75,63,63,65,63,62,43,53,43,36,43,52,31,31,28,28,24,22,19,18,19,19,16,16,
      28,29,36,45,53,63,92,104,125,133,151,158,64,216,230,172,162,176,185,189,191,205,210,236,249,223,206,202,195,187,181,176,
      170,162,162,157,146,150,145,142,129,129,123,117,117,129,125,117,120,104,110,104,104,113,101,106,111,101,100,77,81,91,95,95,
      92,91,79,86,72,72,57,53,83,5,211,240,222,222,222,222,222,222,196,7,58,31,39,44,39,39,39,70,3,196,240,211,
      3,70,37,39,40,34,39,40,39,35,5,67,222,244,231,211,211,231,240,231,211,9,32,24,30,35,29,35,35,37,30,37,
      3,196,231,231,222,222,240,240,211,18,49,40,35,30,26,22,17,20,30,5,165,240,222,0,49,28,30,28,35,35,39,49,
      58,11,231,240,222,222,222,231,244,244,201,27,66,46,45,40,44,44,44,40,39,31,85,231,231,85,54,58,58,66,66,57,
      63,86,86,76,76,102,16,196,240,211,16,93,78,79,87,92,102,102,92,91,102,89,84,94,76,83,50,85,240,231,5,94,
      87,86,96,91,87,87,91,102,95,103,107,102,92,92,106,92,77,81,65,63,76,66,57,87,23,231,240,99,30,32,9,231,
      240,178,36,115,79,59,69,76,57,60,38,83,14,211,240,231,222,222,222,231,231,211,27,58,46,38,46,53,53,46,34,38,
      18,244,240,2,0,0,0,0,55,240,231,0,49,44,46,52,53,53,52,45,38,58,18,211,244,244,231,211,222,240,251,248,
      99,44,53,43,52,53,53,60,52,52,44,44,70,7,196,240,211,5,83,52,52,60,54,60,66,60,52,60,58,52,70,4,
      196,240,248,222,211,222,240,254,248,160,31,83,53,66,66,76,63,76,76,78,112,16,222,248,196,75,152,5,222,248,211,25,
      149,129,130,147,140,141,143,151,143,151,151,155,147,145,153,150,145,153,156,150,153,159,164,159,156,164,164,173,173,173,173,167,
      168,164,153,151,141,140,138,121,126,126,120,120,111,100,87,86,84,76,76,76,53,38,45,45,41,53,53,63,84,72,92,100,
      104,117,129,143,150,161,167,167,161,162,173,175,175,176,179,185,185,185,185,187,191,191,189,191,189,189,185,179,185,185,185,185,
      179,176,175,176,176,176,176,176,181,187,187,191,195,202,205,206,223,250,230,210,202,195,187,176,172,166,150,223,220,101,98,131,
      117,98,90,81,56,65,56,51,51,43,43,50,38,36,31,24,16,22,16,16,22,26,28,31,31,36,40,36,38,38,54,43,
      54,54,57,62,63,72,80,75,72,88,97,92,97,92,100,92,81,97,80,97,75,68,65,72,51,63,59,54,51,43,54,51,
      50,45,36,31,29,31,28,24,28,29,28,29,31,38,54,51,63,97,101,110,127,156,158,96,220,228,162,162,176,179,189,197,
      205,206,230,250,223,210,202,195,191,187,181,172,170,162,157,157,157,146,150,145,142,133,133,133,129,117,117,117,125,121,125,110,
      120,110,110,121,104,111,101,92,90,90,101,101,81,77,77,84,89,86,84,76,94,16,211,231,231,240,240,240,231,240,222,0,
      70,46,45,45,44,44,44,70,7,196,240,211,1,58,45,45,46,41,40,39,35,20,17,7,42,211,231,240,240,231,211,211,
      240,196,4,35,29,35,29,49,39,28,30,30,22,11,196,222,240,240,231,196,11,18,30,35,39,29,29,30,20,30,30,11,
      165,240,222,0,30,24,30,30,35,26,39,49,49,5,222,231,240,240,240,240,222,160,11,39,40,49,58,45,45,45,45,50,
      58,45,114,231,231,55,37,58,52,60,76,78,94,102,102,87,102,112,23,196,240,211,27,102,79,87,105,106,106,106,105,105,
      105,89,94,87,94,94,54,114,240,231,11,83,78,87,92,92,92,106,111,111,111,101,101,100,100,105,97,97,100,95,87,86,
      59,59,78,79,23,231,231,99,7,21,1,144,240,240,70,102,96,60,57,59,57,60,60,83,5,211,231,240,240,244,244,244,
      248,231,9,83,60,59,64,53,59,59,70,13,211,244,211,0,55,17,15,21,0,211,240,196,23,94,69,60,59,53,66,52,
      45,39,37,1,178,231,248,248,251,244,231,124,27,58,52,53,52,54,60,53,52,53,52,58,70,11,196,240,211,7,70,45,
      60,53,66,83,76,66,69,53,58,58,49,49,7,178,231,248,248,251,248,231,124,23,94,83,79,79,94,78,86,86,102,96,
      115,23,222,248,196,25,115,60,32,231,240,192,134,155,151,147,147,151,151,150,153,155,153,155,153,159,164,153,159,158,153,158,
      168,168,159,156,159,168,173,168,173,173,173,168,173,161,141,151,138,125,125,125,121,126,126,119,102,87,68,78,76,66,57,53,
      45,45,40,31,40,38,43,57,57,65,91,92,100,120,140,143,143,156,158,167,167,167,167,175,176,179,181,185,189,189,189,191,
      191,189,191,191,195,195,194,191,189,189,189,189,185,181,179,176,176,176,181,181,185,181,187,187,191,195,202,205,210,230,250,223,
      206,202,191,181,176,172,166,141,220,223,151,56,142,98,98,98,77,75,56,51,51,51,51,54,43,43,31,28,27,28,24,24,
      26,29,31,36,36,44,45,52,43,53,53,59,57,57,76,84,77,72,75,91,80,81,105,92,87,92,88,81,75,91,80,80,
      75,75,80,72,72,75,72,63,63,51,54,57,51,54,43,36,44,36,31,31,31,36,43,38,43,57,59,72,77,95,98,128,
      150,141,126,226,228,166,170,176,181,189,197,205,206,228,250,230,210,205,202,191,187,181,176,172,166,162,162,167,167,157,157,146,
      150,146,145,141,133,133,125,120,125,140,133,140,140,129,127,127,125,113,122,111,101,101,101,101,90,90,102,77,87,86,63,84,
      76,43,112,144,55,18,15,30,85,32,49,37,37,34,39,31,39,40,39,37,37,55,144,85,27,40,45,49,45,41,49,40,
      35,26,30,20,5,4,21,99,99,9,0,1,178,55,31,35,40,40,39,29,29,29,35,37,30,19,7,7,67,67,3,3,
      18,29,26,35,39,29,31,37,26,35,30,18,21,99,99,18,30,35,35,35,39,29,39,39,39,37,144,144,21,9,21,4,
      0,13,39,35,40,45,45,53,53,46,66,70,70,58,85,165,165,30,60,66,69,66,94,91,79,87,102,94,94,94,74,114,
      165,135,74,79,79,102,115,105,109,100,109,105,105,105,102,105,105,91,86,58,165,165,54,78,102,102,92,105,106,126,126,126,
      120,111,113,111,100,105,109,91,100,92,95,92,86,94,76,66,37,99,144,30,37,49,60,27,55,178,112,50,66,53,60,53,
      52,58,45,45,31,85,144,85,42,42,42,42,42,144,58,57,53,53,46,57,57,53,69,36,144,124,21,20,30,20,17,30,
      15,85,178,165,62,94,94,78,57,52,46,38,34,31,37,30,4,1,124,178,160,21,0,16,45,45,46,53,54,43,53,52,
      53,54,54,74,58,50,114,165,114,37,58,66,57,69,69,66,76,69,66,53,53,58,58,44,58,18,10,124,178,184,99,4,
      34,79,78,96,86,87,91,92,105,105,103,102,105,112,144,165,114,102,115,126,96,135,192,180,150,151,151,145,151,153,156,156,
      164,159,164,164,168,164,156,158,164,161,158,164,168,164,159,164,168,167,167,173,177,177,173,167,164,153,141,151,140,125,130,120,
      126,121,119,105,91,86,79,59,66,66,66,52,46,44,31,29,40,40,45,52,53,57,63,65,91,103,108,130,128,142,153,158,
      161,161,161,167,175,179,185,176,185,185,187,191,194,195,194,195,195,202,202,197,189,189,189,194,194,187,187,187,185,185,187,187,
      181,187,187,189,191,191,195,202,208,210,236,250,223,199,205,191,187,181,172,172,98,216,230,189,25,131,117,98,90,81,75,72,
      56,51,63,51,51,43,36,31,31,31,39,35,31,31,36,50,38,52,52,52,53,43,59,59,51,65,78,72,65,87,91,81,
      80,92,81,92,91,75,92,81,72,87,81,81,77,91,75,72,75,89,72,72,63,63,63,62,51,51,54,38,38,46,50,45,
      52,43,43,51,56,77,81,81,90,98,117,150,90,174,230,220,157,175,181,181,191,195,205,206,223,250,234,210,208,202,195,191,
      187,181,176,175,166,166,166,170,162,167,157,157,157,146,150,150,142,141,143,143,138,129,133,141,133,143,141,117,125,132,121,121,
      120,110,104,104,104,104,95,95,92,72,89,84,63,74,36,22,16,16,22,16,27,16,23,39,40,31,44,44,44,40,40,39,
      37,27,14,22,44,36,50,44,46,52,45,45,40,29,26,20,20,17,11,3,6,11,30,18,5,27,40,40,40,41,40,31,
      31,39,35,35,30,30,30,13,5,7,14,30,19,35,29,35,39,37,29,35,35,28,24,30,22,11,14,37,35,29,39,40,
      44,31,29,37,28,30,11,3,11,11,5,17,30,35,35,40,40,40,45,52,53,53,53,66,60,45,58,22,16,58,69,59,
      78,102,94,102,92,92,87,94,94,76,83,62,36,72,96,96,105,105,106,106,111,109,119,113,109,109,106,105,102,105,102,62,
      25,25,89,96,106,106,113,126,126,126,126,130,139,126,126,111,101,101,106,115,92,106,106,87,91,79,53,60,44,14,11,35,
      49,45,52,45,23,16,36,66,57,57,57,66,53,58,53,52,50,27,11,14,14,14,14,14,16,23,46,43,53,46,52,53,
      57,53,53,45,16,14,29,29,35,39,35,28,37,27,16,23,74,57,57,63,54,53,53,52,38,50,31,23,35,30,11,7,
      11,16,49,58,46,38,53,53,66,53,53,66,54,53,57,57,53,50,22,11,31,52,66,76,63,78,78,76,84,72,63,59,
      66,66,58,58,37,49,58,23,14,14,23,93,78,78,102,102,88,100,109,101,111,109,119,119,119,120,90,56,97,109,111,110,
      121,129,123,131,158,159,164,159,161,158,164,164,173,168,168,168,168,158,156,164,164,158,161,161,161,167,168,173,173,167,173,177,
      175,177,168,161,153,151,143,141,140,138,125,125,120,107,106,105,87,87,86,76,57,76,66,52,46,36,39,29,26,34,34,50,
      43,52,53,57,72,81,97,109,122,133,133,150,150,156,164,161,157,167,175,175,179,185,189,191,191,197,195,195,202,205,205,202,
      197,194,194,194,195,195,191,189,191,189,189,187,187,185,187,187,187,191,191,195,202,208,210,236,250,223,210,202,195,187,181,172,
      172,82,207,230,205,25,123,123,98,110,88,75,56,63,63,51,62,51,43,43,45,44,45,38,38,43,43,43,52,53,43,51,
      53,57,51,63,84,75,65,65,87,91,77,91,97,72,80,75,81,81,81,75,91,97,89,89,91,77,75,77,75,72,72,84,
      84,84,72,63,62,76,51,51,43,54,43,57,51,65,65,75,81,90,98,110,117,133,150,48,194,234,216,131,176,176,185,191,
      197,205,206,228,250,236,210,208,202,195,191,187,187,185,176,176,172,170,166,170,170,170,166,167,161,157,158,145,150,153,150,153,
      151,143,140,140,141,133,143,141,133,127,127,127,127,125,129,125,110,119,101,101,105,97,91,86,84,76,54,44,35,35,37,29,
      35,40,41,45,45,45,58,52,45,44,39,40,39,37,37,40,41,46,46,46,53,53,52,52,45,40,35,26,20,14,17,18,
      18,19,17,20,30,35,35,49,40,35,39,49,40,44,39,35,35,30,30,30,30,30,19,20,24,29,29,39,39,37,35,37,
      29,28,28,30,24,37,35,35,29,39,40,39,44,35,29,35,29,26,19,17,17,30,19,24,30,26,35,41,40,45,45,53,
      59,53,53,66,60,53,66,58,49,60,69,94,86,96,92,102,87,102,102,102,105,86,87,84,94,96,95,107,113,120,130,130,
      120,130,130,125,125,119,119,119,100,100,105,102,102,102,111,106,107,107,107,120,130,130,134,130,120,121,126,111,107,119,119,101,
      107,101,95,86,86,65,69,78,60,49,40,40,41,45,45,34,49,66,53,66,59,63,59,57,76,66,54,54,45,39,35,30,
      35,30,26,29,41,46,54,53,53,57,59,54,52,46,53,38,45,40,40,44,45,44,49,50,40,44,58,76,53,54,76,59,
      78,61,57,57,54,52,34,29,29,37,35,35,35,29,40,34,53,57,57,57,60,59,59,78,57,57,54,69,54,50,31,50,
      52,53,66,76,84,65,84,84,84,63,84,65,63,84,57,50,60,46,46,48,70,70,60,57,79,86,91,111,104,122,119,122,
      120,134,130,134,134,125,134,130,126,126,130,129,133,151,164,168,164,168,168,167,167,168,177,173,173,173,173,173,167,164,167,164,
      164,161,170,167,167,173,173,173,173,173,177,175,173,167,161,164,153,156,140,138,129,134,125,120,116,106,105,92,87,91,84,69,
      76,57,53,50,34,39,29,29,26,29,31,31,38,50,52,54,62,72,91,97,103,122,125,133,133,140,145,158,157,157,161,162,
      175,176,176,189,191,191,195,195,202,205,205,205,205,205,197,202,197,195,195,191,187,191,191,191,187,181,187,187,187,187,191,195,
      195,202,208,210,236,250,223,206,205,191,187,181,172,176,131,187,228,220,98,98,146,117,98,88,81,72,56,56,51,51,51,57,
      54,54,54,43,43,54,43,43,57,57,43,59,51,63,75,75,72,80,80,75,81,81,81,100,81,77,81,80,80,81,80,75,
      81,81,80,91,92,75,77,75,75,75,75,86,86,72,75,68,86,86,78,62,63,56,59,68,77,77,81,81,98,104,110,123,
      150,142,73,214,234,205,98,176,181,185,191,202,205,206,223,250,239,210,208,205,202,195,191,187,181,181,176,176,179,176,179,175,
      176,179,175,170,170,167,161,157,158,157,161,157,158,159,153,145,143,145,142,133,145,142,141,129,129,129,129,128,120,119,104,100,
      91,92,100,105,94,84,52,45,44,31,28,37,37,40,45,45,45,45,52,38,45,44,39,39,39,31,39,45,46,48,48,48,
      52,60,54,54,38,34,44,29,26,22,16,16,20,24,22,24,35,35,29,39,46,34,44,40,45,45,40,31,35,28,28,30,
      30,22,24,29,31,29,39,39,29,40,39,35,29,35,35,24,24,35,31,31,29,31,39,39,39,39,29,29,29,24,20,14,
      19,20,30,22,30,28,35,41,45,45,46,53,53,53,64,66,60,69,69,60,60,66,83,94,87,96,91,102,115,102,105,105,
      105,91,105,84,94,96,102,111,120,139,147,134,134,125,134,122,125,125,120,120,119,126,116,109,115,106,115,126,126,126,126,130,
      125,139,139,128,125,130,121,126,111,126,119,107,95,102,87,87,86,79,79,61,48,35,45,45,44,45,44,40,45,53,60,69,
      59,76,76,57,57,66,66,45,50,39,35,26,30,26,29,37,40,45,69,59,59,63,57,43,54,53,53,43,46,50,45,53,
      66,60,52,54,46,46,54,66,78,84,76,65,86,65,69,69,54,52,45,44,39,35,28,35,28,31,44,52,54,57,57,66,
      69,59,68,57,69,76,74,62,76,54,44,52,43,53,76,76,76,75,91,86,86,86,75,84,86,65,65,84,84,63,66,57,
      57,66,76,94,92,92,116,122,120,134,138,125,138,140,128,147,147,147,147,130,134,129,147,145,151,153,159,164,168,173,173,167,
      170,175,179,177,175,173,173,173,173,173,173,173,173,173,173,167,167,173,170,173,177,179,186,177,173,168,164,158,153,151,140,147,
      140,134,121,113,111,105,97,91,86,89,78,69,66,57,54,58,40,39,35,24,20,24,28,29,39,31,45,54,54,74,62,84,
      75,100,111,125,125,122,117,143,150,146,157,157,157,161,170,176,176,185,187,194,194,202,205,208,208,208,208,205,202,202,197,197,
      195,191,191,194,191,187,187,187,187,187,191,191,195,202,202,208,210,236,250,230,210,205,195,187,181,172,172,162,146,220,223,190,
      43,131,123,110,98,81,56,72,63,63,63,51,57,63,59,63,51,57,54,57,57,59,61,65,75,86,87,75,65,86,75,81,
      81,92,90,88,80,81,81,81,81,80,75,97,77,81,97,91,86,75,87,79,86,81,56,75,91,75,75,102,89,84,89,75,
      75,56,77,81,81,90,104,110,110,110,133,150,77,168,228,234,189,131,176,179,185,191,202,208,206,230,250,239,210,216,205,202,
      195,191,191,187,181,181,181,176,181,187,185,185,176,176,175,179,175,166,170,166,167,157,158,161,164,164,161,161,164,153,150,150,
      150,150,145,143,133,127,133,134,134,120,108,103,100,100,100,91,84,84,66,58,44,44,44,37,44,38,50,46,52,60,52,45,
      52,45,45,36,44,49,44,45,59,48,48,52,53,53,76,43,53,46,41,45,29,24,26,24,28,26,35,28,37,39,44,49,
      58,52,48,46,46,41,49,40,29,31,37,35,35,35,35,39,35,40,40,40,39,45,44,31,39,35,35,35,35,37,29,31,
      44,39,39,31,31,34,40,40,31,28,30,19,19,30,24,24,26,35,46,40,46,45,60,46,53,66,53,53,71,78,59,66,
      66,69,94,86,91,86,102,106,92,115,126,106,105,115,106,102,106,107,111,126,126,132,149,147,147,140,140,140,125,125,127,134,
      132,130,121,126,126,113,130,126,139,138,132,138,140,138,130,138,147,127,125,126,120,111,111,107,106,95,95,92,92,102,79,61,
      46,44,34,45,52,52,45,44,45,53,57,78,86,76,57,69,53,57,53,66,58,49,35,35,41,31,39,34,39,58,66,57,
      63,76,57,57,79,78,76,69,52,38,54,76,84,74,57,74,53,66,57,78,86,86,86,87,87,65,65,59,51,53,50,45,
      44,31,39,37,35,31,38,53,66,57,57,66,59,61,65,65,86,86,76,57,63,76,53,53,59,86,86,91,91,92,105,91,
      86,105,105,102,92,77,92,102,75,87,102,89,86,89,94,105,116,119,134,134,134,140,140,140,141,147,151,155,151,151,147,140,
      151,153,156,164,159,158,164,173,177,177,170,175,177,179,179,186,177,177,177,173,177,175,179,177,177,175,173,173,175,175,179,179,
      179,179,177,168,168,168,159,155,155,143,147,147,138,125,130,113,101,102,92,75,86,65,76,57,53,53,58,49,40,28,28,24,
      30,20,16,28,28,28,31,43,50,43,54,54,74,81,100,103,104,104,108,117,117,131,145,156,161,157,157,162,166,175,176,185,
      189,189,195,205,205,208,216,208,205,205,202,202,197,195,191,195,195,195,191,187,187,191,187,191,195,195,195,205,208,210,234,250,
      234,210,205,195,191,181,176,172,166,131,212,230,216,95,77,131,117,98,88,81,73,72,56,56,65,56,65,63,68,78,84,65,
      59,65,65,63,65,75,77,75,75,80,81,81,92,88,97,75,91,75,72,81,81,80,80,91,75,77,77,89,81,80,75,75,
      75,77,91,86,77,81,87,92,91,91,92,81,100,81,90,101,98,110,117,123,123,146,127,77,207,234,220,166,170,185,185,187,
      191,202,208,210,236,250,236,210,216,205,202,202,195,191,187,187,187,181,187,181,187,187,187,187,185,185,179,185,179,179,175,166,
      170,170,161,167,170,170,170,173,170,167,161,157,150,158,150,153,153,143,143,129,125,117,104,119,111,103,100,91,89,84,66,50,
      45,50,44,36,38,38,52,38,38,53,52,43,52,45,46,38,38,53,52,46,53,53,48,57,57,57,57,57,66,46,46,45,
      39,29,39,31,29,39,29,40,44,44,52,58,52,58,52,46,60,45,45,41,45,40,44,35,29,31,35,37,31,44,40,45,
      45,34,40,44,31,39,39,39,37,39,41,34,44,44,40,34,34,40,40,34,31,29,30,24,24,28,35,35,29,40,40,41,
      52,52,54,53,57,59,71,78,79,59,74,76,66,78,79,87,102,102,105,105,106,126,109,113,126,126,107,126,115,126,121,138,
      140,147,147,149,151,147,141,141,140,138,140,147,138,138,139,130,130,134,140,139,139,138,139,147,140,147,140,147,138,127,133,134,
      130,130,130,106,95,100,95,100,106,87,78,61,53,49,45,52,53,43,54,52,50,52,69,69,59,76,59,57,62,57,66,53,
      60,45,34,49,45,38,45,52,52,52,62,57,59,65,78,79,86,65,75,76,53,57,76,76,63,76,76,84,63,79,84,87,
      97,92,91,91,87,86,86,65,59,66,52,38,45,36,31,36,44,45,52,43,57,66,57,59,63,65,72,87,84,72,75,94,
      89,84,59,65,68,86,87,92,106,102,105,95,106,111,100,106,109,109,100,105,106,100,97,97,109,109,109,119,130,134,129,140,
      143,151,151,145,151,156,159,159,156,151,155,159,164,164,168,173,173,173,173,177,179,179,179,179,185,185,186,186,185,179,177,175,
      179,177,186,177,179,177,179,186,179,185,179,179,179,173,167,168,167,159,159,156,156,151,151,133,128,125,126,103,102,91,86,86,
      59,78,57,53,52,52,46,49,39,29,24,24,20,20,24,24,35,35,37,31,34,45,52,54,74,84,75,81,90,90,98,108,
      117,117,133,142,142,150,157,162,167,162,175,176,181,187,189,197,202,202,208,208,208,205,205,205,202,197,195,195,195,195,195,191,
      187,191,191,191,191,195,195,195,202,208,210,230,250,236,210,208,202,195,187,181,172,176,131,187,226,230,191,38,110,123,98,90,
      73,81,80,75,75,65,72,75,75,87,72,65,65,65,56,68,86,75,81,90,91,92,81,81,75,81,89,91,80,81,75,91,
      81,91,81,81,77,91,86,87,75,75,75,77,77,91,81,77,92,81,81,92,95,95,100,100,100,101,104,104,125,128,123,146,
      146,33,177,226,230,204,157,185,185,187,191,197,202,208,210,239,250,234,210,216,208,202,202,195,195,191,191,191,191,187,187,187,
      189,189,191,191,191,194,191,189,189,185,185,175,175,175,175,175,175,175,179,175,173,173,170,167,161,158,153,158,153,153,145,143,
      140,140,117,108,108,98,100,81,75,72,54,54,54,50,52,43,38,38,53,53,46,52,43,54,53,53,52,52,38,53,53,53,
      54,53,57,69,59,59,69,57,57,53,53,38,45,41,38,45,45,40,40,45,50,50,52,53,52,66,53,53,60,53,46,46,
      60,45,49,31,40,40,34,40,44,58,45,45,46,45,38,45,40,40,40,31,35,40,44,45,40,44,40,45,40,40,34,40,
      31,29,26,30,29,35,35,29,39,44,45,45,52,53,57,59,65,65,79,65,68,78,78,69,83,79,87,92,106,106,101,109,
      113,113,126,139,130,120,130,126,126,132,138,138,147,151,151,147,147,151,141,151,143,147,151,138,147,151,147,140,147,140,138,147,
      147,147,147,147,139,149,138,147,139,147,133,132,130,130,126,111,111,106,92,92,102,86,78,74,53,52,66,54,66,57,53,52,
      52,66,69,53,59,59,57,57,54,53,53,53,52,52,45,45,45,45,48,52,52,53,76,78,78,65,84,65,87,86,87,78,
      78,79,78,76,84,94,86,80,81,81,81,100,97,92,97,77,91,86,86,86,65,57,54,52,38,52,36,44,50,52,52,59,
      63,66,63,59,78,75,65,86,65,65,87,86,86,86,86,79,86,91,97,100,106,106,107,113,116,104,101,119,111,111,113,119,
      104,103,111,119,119,122,130,134,140,140,143,143,151,153,145,153,153,158,159,159,164,158,164,168,173,173,173,177,177,177,177,179,
      186,179,185,185,189,185,185,190,185,179,179,179,179,179,186,185,186,185,185,185,185,179,179,179,179,173,173,167,161,159,156,153,
      151,147,140,132,125,120,113,101,102,87,87,79,57,66,57,52,52,45,41,49,39,35,24,16,14,19,22,22,24,35,28,29,
      39,40,45,46,52,54,62,63,75,81,88,100,103,108,122,125,128,133,145,150,150,161,167,170,179,181,185,187,194,195,195,202,
      208,208,208,208,205,202,202,197,195,191,195,195,191,191,187,187,191,191,191,195,195,202,208,210,223,249,243,210,206,205,195,187,
      181,176,172,162,123,208,230,220,170,38,123,123,98,90,100,81,73,77,75,92,81,81,77,75,75,87,56,81,81,91,88,77,
      92,81,77,81,75,75,91,91,77,80,75,91,102,80,77,92,87,77,91,77,77,68,75,75,77,75,81,81,90,101,81,100,
      101,101,100,103,103,113,110,117,129,145,146,73,141,217,234,220,161,157,185,185,189,194,202,205,206,210,246,250,223,210,208,205,
      202,202,202,195,195,195,191,191,191,191,191,191,189,189,189,189,191,194,197,194,195,194,189,189,185,176,179,176,185,185,179,179,
      175,175,170,167,173,170,167,164,158,157,156,156,153,133,128,117,110,104,103,97,72,62,76,63,54,66,54,43,53,46,53,53,
      38,52,53,46,52,54,66,53,52,53,53,57,54,59,59,63,78,63,76,57,57,60,54,53,53,53,45,58,52,46,46,52,
      52,58,54,53,54,66,57,57,66,53,46,46,60,45,45,58,46,45,45,52,45,52,52,50,46,52,45,34,40,38,40,40,
      40,29,34,44,44,34,40,38,44,44,44,31,29,34,29,35,39,29,29,40,44,44,52,46,52,66,69,76,87,79,68,86,
      91,65,63,76,94,87,87,100,107,113,111,120,113,139,139,130,139,134,139,130,147,147,138,151,151,147,151,151,151,153,153,159,
      153,151,151,151,151,151,151,153,151,147,155,151,151,151,143,139,147,147,147,147,140,147,147,138,134,130,120,120,111,111,106,92,
      92,87,78,59,57,57,78,69,66,76,74,53,66,66,63,57,57,57,62,57,60,57,53,52,38,52,46,46,38,45,52,53,
      66,62,84,68,65,87,86,87,68,87,87,78,86,81,75,105,105,91,91,100,100,100,111,92,97,105,101,77,87,86,87,75,
      65,72,57,53,53,43,52,43,43,52,74,54,62,59,63,63,72,65,86,65,65,86,65,91,86,86,87,91,91,97,97,100,
      101,116,119,130,119,104,120,120,104,111,120,108,122,130,125,125,125,134,147,143,147,153,153,159,156,151,159,156,158,164,168,168,
      164,168,168,177,175,177,177,179,186,186,186,186,189,189,189,189,189,190,189,189,190,186,185,186,189,190,189,190,185,185,185,185,
      185,185,179,179,179,173,167,164,161,153,145,143,140,140,129,138,125,104,103,100,92,78,78,63,66,66,52,50,52,49,39,39,
      35,24,22,19,17,20,20,22,22,30,35,35,37,37,39,40,45,50,52,54,57,72,72,75,75,81,103,108,117,128,133,133,
      142,146,157,162,170,172,179,181,181,187,194,195,195,202,208,205,208,205,205,205,195,195,191,195,195,191,191,187,187,187,187,191,
      195,195,202,205,206,223,247,249,223,210,205,195,187,187,176,175,166,123,166,220,230,216,121,110,129,117,110,98,81,90,90,90,
      81,81,81,77,77,77,77,97,75,88,88,81,81,81,81,81,77,81,81,75,92,92,81,77,91,92,81,75,81,73,81,77,
      75,75,77,65,56,77,95,100,100,106,101,101,103,90,104,113,120,110,127,129,145,145,121,212,234,228,194,108,175,185,185,191,
      194,202,208,206,223,249,247,223,210,208,205,202,202,202,195,195,195,195,197,197,195,195,191,195,191,194,194,194,194,195,194,197,
      195,197,197,195,194,189,185,185,185,189,189,185,179,175,175,170,162,170,173,173,167,167,157,158,158,142,117,129,122,108,104,89,
      86,72,78,65,63,62,59,43,54,57,57,57,54,53,53,52,43,53,57,57,57,57,57,59,59,59,65,63,65,63,69,69,
      69,54,66,69,66,57,54,58,66,53,54,74,57,76,74,76,57,74,76,57,59,69,46,53,60,53,52,52,52,60,58,53,
      60,52,66,46,38,52,52,58,38,45,49,41,40,34,44,34,34,34,44,36,34,34,34,31,35,39,31,40,39,39,40,45,
      36,45,52,52,54,66,63,63,79,79,87,91,79,86,86,91,95,92,95,107,106,113,120,120,130,147,147,147,138,134,149,149,
      147,141,153,155,151,153,155,155,159,159,158,159,164,159,159,159,159,151,155,153,153,153,155,151,151,145,151,147,141,151,147,141,
      140,147,147,140,139,121,113,111,126,113,92,95,95,87,78,71,78,78,69,76,78,76,74,76,57,57,57,57,57,66,54,66,
      57,66,53,38,38,43,53,48,60,52,53,76,78,84,84,86,92,92,87,89,91,92,81,91,81,90,103,103,101,101,101,104,
      108,111,104,109,100,95,77,75,75,86,87,75,86,59,51,51,51,57,53,66,53,54,59,57,57,84,63,65,65,79,65,63,
      78,65,75,86,92,102,91,92,95,109,109,111,119,122,130,125,134,125,125,120,120,125,130,134,134,125,132,129,141,151,151,153,
      153,156,164,168,164,168,164,164,168,168,173,173,173,177,175,186,186,186,186,186,186,194,194,194,194,200,194,194,189,189,189,194,
      189,189,189,189,194,189,189,189,189,190,194,189,189,189,185,179,177,170,157,158,153,151,145,140,134,134,129,125,111,106,97,87,
      65,63,59,66,53,54,52,50,44,39,39,35,24,30,20,19,17,30,16,20,30,30,24,28,35,28,39,44,44,58,52,58,
      53,51,63,72,56,80,88,103,108,125,133,133,150,150,150,161,161,170,175,176,176,181,185,191,191,195,202,202,202,205,205,205,
      202,197,195,191,191,191,191,191,187,187,187,187,191,191,195,202,205,206,210,243,250,234,210,205,202,191,187,181,176,176,166,123,
      194,223,230,187,104,129,110,98,98,104,98,90,90,90,81,81,90,81,77,90,90,90,100,103,97,100,97,81,81,97,81,91,
      100,100,91,97,97,81,81,91,77,81,81,77,81,77,77,75,77,95,90,101,104,111,104,104,104,98,110,117,125,123,133,142,
      142,168,230,234,212,131,170,185,185,189,194,197,202,208,210,234,250,243,210,210,208,205,202,202,195,195,195,195,195,195,195,195,
      197,202,197,197,197,195,197,197,195,197,197,202,197,202,202,202,202,197,194,194,189,185,185,185,189,185,176,175,175,170,175,173,
      175,170,167,161,158,150,133,133,117,110,104,100,105,81,72,89,84,72,63,63,59,59,59,57,53,53,57,57,57,57,57,62,
      63,59,59,65,65,65,56,59,63,65,78,68,65,78,69,66,66,57,57,57,57,59,63,76,78,78,84,86,78,84,86,86,
      65,86,76,69,69,59,76,66,53,66,54,52,53,66,52,60,60,52,53,52,50,46,45,45,44,44,44,44,45,45,40,45,
      45,34,40,45,31,40,44,45,44,40,34,52,53,52,52,60,66,54,76,65,87,87,75,87,79,84,91,96,102,101,113,111,
      113,119,120,134,132,138,147,147,147,143,147,155,155,155,159,159,159,164,164,159,164,164,164,168,168,168,164,159,159,168,164,158,
      159,153,153,159,156,156,159,151,141,151,147,140,147,138,132,130,119,120,130,126,101,101,106,106,102,68,78,86,65,78,84,84,
      76,57,76,76,63,59,66,59,69,69,57,57,57,53,57,43,53,57,53,59,59,59,76,84,86,86,91,91,100,92,97,92,
      109,100,92,97,104,119,116,119,110,120,104,119,119,111,116,116,100,81,100,81,86,75,86,72,72,63,51,43,53,57,59,69,
      57,53,59,59,62,76,76,63,68,65,72,86,75,75,97,92,95,106,109,111,113,104,120,120,122,122,128,134,134,128,128,129,
      140,140,134,147,140,143,143,145,153,153,153,159,159,164,164,164,167,168,168,170,173,173,173,177,177,179,186,189,190,189,190,185,
      189,194,197,197,204,194,194,194,189,194,194,194,189,194,189,194,194,194,194,194,200,197,189,189,185,185,179,175,170,158,158,158,
      150,143,140,140,129,140,128,103,109,100,92,86,76,76,69,57,52,52,58,45,39,39,35,35,20,20,14,17,17,18,20,22,
      24,24,27,24,28,28,35,31,44,44,44,45,58,54,54,54,62,72,80,88,103,98,117,123,133,145,145,145,150,157,162,170,
      175,175,176,185,185,187,191,195,197,202,202,202,202,202,202,191,189,187,187,187,187,187,187,191,191,191,191,195,202,205,208,210,
      234,250,243,210,206,205,195,191,187,181,176,181,162,142,195,176,133,142,133,117,110,98,98,104,98,98,98,90,90,95,90,77,
      101,100,101,100,103,100,95,81,88,90,88,100,97,100,100,103,100,100,81,95,73,81,81,95,95,81,77,77,81,90,104,98,
      104,110,110,104,110,98,117,117,123,142,142,150,150,173,212,173,162,185,185,189,194,197,202,207,206,210,243,250,236,210,216,208,
      202,202,195,195,195,195,191,195,195,195,195,197,195,202,202,202,202,202,202,202,202,202,202,205,205,202,202,202,202,202,197,197,
      191,189,187,185,189,189,189,176,179,176,175,170,173,175,170,167,158,150,150,142,123,125,110,104,111,105,97,92,84,65,65,63,
      68,78,63,59,53,57,57,57,57,57,57,57,57,65,86,65,65,65,65,84,72,65,65,65,65,72,78,78,69,69,78,84,
      79,65,84,91,86,87,102,102,92,102,86,89,87,77,91,78,65,86,76,76,78,59,59,61,59,53,53,57,66,66,54,45,
      52,46,45,46,45,44,44,58,45,40,44,52,44,45,45,45,36,44,49,58,45,45,46,50,54,53,60,66,53,63,86,102,
      87,92,87,91,102,87,87,87,95,113,101,113,125,121,134,134,140,140,151,147,155,159,159,159,159,159,164,168,168,164,164,167,
      168,164,168,173,173,168,168,167,168,168,158,164,164,164,164,158,156,164,153,153,159,151,147,147,147,134,125,126,119,130,116,113,
      104,113,115,87,91,86,86,86,65,96,86,78,78,63,76,78,78,71,69,53,66,66,69,57,57,57,57,59,57,76,76,78,
      79,78,86,86,86,91,100,100,95,104,103,101,103,103,109,111,110,125,122,130,121,120,130,130,120,119,130,116,101,100,92,81,
      77,65,86,86,75,72,51,53,59,59,59,66,54,63,62,63,78,72,84,86,68,75,87,84,75,100,95,100,111,113,130,113,
      113,134,128,125,128,140,140,133,133,140,143,151,143,143,151,151,153,153,153,153,150,164,159,164,164,164,167,173,167,173,173,177,
      175,177,179,179,179,186,185,189,189,189,189,189,197,204,197,197,197,197,194,194,194,194,194,189,194,194,194,194,194,197,197,197,
      200,194,189,185,185,179,177,173,162,161,164,158,145,143,133,140,133,128,116,105,95,92,87,79,65,59,57,53,46,53,45,40,
      35,35,29,28,24,19,19,14,15,30,19,20,24,30,26,30,35,28,28,37,37,37,39,44,50,50,52,54,54,57,63,80,
      80,98,108,108,117,117,129,133,131,150,150,146,162,162,167,175,172,176,181,181,187,197,195,197,202,195,202,195,194,191,189,189,
      187,181,187,187,187,191,191,191,195,195,202,208,210,223,247,249,230,210,208,202,197,191,187,176,176,172,146,157,157,150,146,142,
      123,123,123,123,110,98,98,98,98,90,90,98,101,104,104,90,90,103,108,103,103,104,122,122,104,104,122,110,101,103,122,101,
      95,81,95,101,90,90,90,90,98,98,104,104,110,110,125,110,117,123,123,142,142,146,158,158,164,167,150,186,185,185,189,194,
      197,205,208,210,230,250,249,223,210,208,202,202,195,195,191,191,191,191,191,194,195,197,195,197,202,202,202,205,205,205,205,205,
      205,205,202,202,205,208,208,208,205,202,202,197,197,191,191,189,189,189,189,187,185,179,177,173,170,170,170,162,164,150,150,150,
      140,125,125,119,101,101,97,97,86,86,75,89,72,86,84,59,65,65,63,76,63,76,65,75,76,89,89,84,65,86,68,72,
      92,91,68,68,86,79,86,78,84,72,80,75,75,91,87,77,92,102,92,92,105,109,97,97,100,105,92,86,87,96,94,86,
      86,78,78,65,63,66,69,63,66,66,69,53,52,46,46,38,45,44,45,49,44,44,45,45,45,44,50,44,40,52,50,44,
      52,66,53,52,53,54,57,76,57,74,63,78,91,105,91,92,105,102,105,95,95,101,121,125,125,138,143,147,141,151,151,159,
      159,168,164,168,173,168,173,168,168,173,175,173,173,173,173,173,173,173,177,177,173,167,168,168,173,168,158,158,161,159,153,153,
      153,151,151,143,134,138,130,120,134,119,119,113,126,95,95,87,86,96,78,86,87,86,65,84,78,61,59,76,78,69,53,59,
      59,66,63,76,59,63,78,59,78,86,89,86,87,89,97,97,105,101,100,101,104,119,119,130,125,128,120,120,138,129,129,138,
      129,125,120,130,125,119,119,108,109,109,81,87,81,75,77,87,78,63,63,57,51,57,51,76,76,63,63,63,84,89,86,92,
      92,92,92,77,95,109,100,120,125,120,130,130,132,140,128,140,143,145,145,145,156,156,153,147,151,156,164,159,164,159,164,161,
      164,168,167,164,173,168,177,173,173,177,177,179,186,179,179,186,189,194,194,194,189,194,194,204,204,204,197,197,197,197,197,202,
      197,197,194,194,197,194,197,204,200,197,197,200,189,185,185,185,186,179,175,170,167,164,158,153,145,145,141,129,129,121,116,109,
      97,102,91,77,78,57,69,52,58,45,40,44,35,35,24,24,22,22,19,18,15,17,19,22,22,24,30,28,29,29,35,49,
      37,49,39,40,39,40,45,50,52,53,62,72,80,80,98,98,108,104,110,110,128,123,142,142,146,157,157,162,161,170,170,176,
      179,187,187,191,195,197,195,195,195,191,191,191,187,187,187,187,187,187,187,191,191,195,195,202,205,206,210,239,250,243,223,206,
      205,202,191,187,181,176,172,166,162,157,157,157,146,142,131,123,123,123,123,110,98,98,110,98,104,104,104,110,108,104,110,117,
      122,125,25,56,129,117,23,68,110,81,23,100,104,104,104,101,98,104,98,90,98,98,110,110,110,117,117,123,131,142,150,150,
      157,157,161,167,173,177,179,185,185,194,197,202,207,206,223,246,252,239,210,206,208,202,195,195,191,187,187,187,187,191,191,191,
      191,195,195,195,202,202,202,202,205,208,208,205,208,208,205,205,205,205,208,208,208,208,205,205,202,202,197,197,191,189,191,189,
      185,185,186,179,173,162,161,167,167,164,157,150,150,143,129,128,120,111,101,100,97,91,81,97,91,87,68,68,61,68,86,68,
      75,87,77,87,81,91,86,89,75,72,75,86,87,102,87,86,86,86,91,91,75,86,92,80,97,91,92,100,100,102,101,106,
      109,106,103,111,109,109,109,100,102,105,87,87,92,87,87,87,87,79,65,76,76,66,53,53,66,60,52,38,45,45,45,44,
      45,45,45,45,45,36,45,45,41,58,45,58,66,66,53,54,54,66,57,76,57,76,63,65,91,91,92,106,102,106,106,107,
      101,104,121,138,138,141,143,147,151,155,159,159,168,168,173,173,173,177,173,173,177,177,173,173,175,177,175,177,177,175,177,173,
      177,177,177,173,173,168,164,158,164,153,159,150,150,145,140,138,134,140,134,120,119,120,104,113,102,100,81,86,79,94,86,96,
      86,59,78,57,57,53,59,66,57,66,60,71,59,61,65,65,59,68,65,79,87,75,91,92,92,109,109,109,109,100,104,120,
      125,125,139,138,128,128,134,140,133,143,133,138,140,125,110,128,125,120,125,122,100,100,92,100,81,86,87,65,76,76,63,57,
      57,43,62,63,63,78,86,65,75,91,81,92,92,100,100,100,111,109,119,125,132,147,134,140,140,134,140,143,153,156,158,164,
      164,158,156,153,156,164,168,164,164,168,168,173,173,173,173,173,173,173,177,175,177,179,186,186,186,185,190,189,194,194,194,194,
      197,197,204,205,205,202,204,197,197,202,204,205,202,202,197,197,197,204,204,205,197,197,197,194,194,189,185,185,179,175,170,167,
      167,157,158,153,145,143,129,125,138,122,116,109,87,92,92,65,57,54,54,58,49,49,39,39,35,24,24,22,22,19,18,17,
      17,19,19,22,24,20,35,29,35,35,37,49,39,39,39,31,39,44,40,36,52,50,62,72,72,75,81,100,90,90,90,90,
      98,117,123,133,145,142,142,146,157,146,162,162,170,176,181,179,181,189,191,191,191,191,191,187,189,187,187,187,181,181,181,187,
      187,187,191,195,195,202,208,210,223,247,249,234,210,208,202,197,191,187,181,181,172,166,170,162,161,150,146,146,131,123,131,123,
      123,123,123,117,110,125,110,110,117,128,117,110,129,90,209,200,92,145,207,186,63,174,209,168,110,125,110,110,110,98,110,110,
      110,110,123,127,129,127,133,141,142,146,146,157,157,170,175,175,179,185,189,194,197,202,207,208,210,234,250,249,223,210,208,202,
      195,195,191,187,187,187,181,187,187,187,187,189,191,194,195,195,195,197,202,202,208,205,208,208,208,208,208,208,208,205,208,216,
      216,208,208,208,205,205,202,202,197,191,187,189,189,189,179,179,177,173,170,170,167,161,161,158,150,142,133,129,134,120,108,100,
      100,103,100,92,105,81,77,68,77,87,77,81,87,81,77,81,81,81,75,97,81,75,86,92,92,92,92,92,92,91,105,100,
      91,97,92,87,81,92,95,100,101,113,113,119,104,119,120,110,120,119,122,126,115,113,111,106,107,95,95,95,68,87,87,78,
      63,76,57,57,53,53,54,46,34,38,45,36,38,45,45,45,44,40,46,34,45,45,45,66,52,60,69,59,78,66,57,63,
      72,84,87,86,92,102,95,105,105,111,111,113,104,127,138,140,143,145,143,151,159,164,164,168,168,173,173,177,177,177,179,186,
      177,177,175,177,179,179,186,186,179,179,179,177,177,186,177,173,173,173,164,164,151,150,155,153,143,141,143,140,147,134,125,120,
      122,119,113,104,95,105,77,87,92,91,91,87,78,57,57,59,57,57,53,57,63,66,66,66,66,76,65,59,65,87,65,68,
      92,92,105,103,119,104,111,126,119,121,125,127,139,147,140,129,140,140,143,133,143,141,143,151,147,127,129,125,121,138,138,119,
      101,92,100,92,77,87,65,86,84,62,63,63,63,76,59,63,72,86,72,75,91,95,81,91,109,104,107,105,116,126,119,134,
      134,140,143,147,147,151,145,158,158,164,167,167,164,167,167,164,168,164,164,168,168,173,173,177,173,177,173,177,179,179,179,179,
      186,186,185,185,190,189,190,194,197,204,197,197,204,202,205,208,204,204,205,204,205,205,205,205,205,204,204,202,205,205,205,204,
      197,197,194,194,194,189,179,177,177,173,168,173,167,164,158,150,142,143,138,140,134,116,103,97,81,87,86,63,53,66,66,45,
      40,40,37,26,35,24,24,30,22,18,17,18,17,20,16,20,26,26,35,31,39,37,39,39,31,40,40,40,39,45,44,58,
      50,52,54,51,62,72,89,75,81,73,81,88,88,90,104,108,117,128,128,142,131,146,157,157,162,170,166,170,176,176,185,187,
      187,187,191,187,191,187,181,181,181,181,181,181,181,181,187,187,195,195,202,205,206,210,236,249,247,230,210,205,202,197,195,191,
      187,181,176,172,162,162,157,146,146,146,131,131,131,141,131,131,123,123,123,123,123,129,123,133,142,86,234,225,25,177,236,214,
      23,204,239,185,77,129,127,117,110,127,123,123,123,127,127,145,141,146,150,150,157,157,167,166,170,175,176,179,185,194,197,202,
      205,208,210,228,247,250,236,210,206,205,202,195,191,187,187,185,185,176,181,176,179,176,181,185,187,187,191,191,191,194,195,195,
      197,205,205,208,208,208,216,216,216,216,216,216,216,216,216,216,216,208,208,205,202,197,194,191,187,191,189,185,179,179,170,170,
      162,173,167,157,158,153,145,140,125,128,125,125,104,101,101,100,101,92,92,90,95,101,95,100,100,103,103,103,100,100,97,105,
      101,100,105,101,92,95,95,92,101,100,101,103,101,97,97,101,100,92,106,104,113,113,122,125,125,134,134,134,134,134,128,139,
      139,130,121,130,121,113,101,104,92,87,87,77,72,84,72,63,59,53,52,54,52,45,50,45,38,45,45,46,45,45,45,45,
      46,45,52,52,58,69,53,57,69,57,63,76,86,92,92,91,95,106,106,105,111,113,113,125,140,143,143,145,143,145,156,159,
      164,168,168,173,173,177,177,186,186,186,190,186,185,186,179,179,179,185,185,185,190,185,186,186,179,177,177,177,177,173,164,158,
      158,156,153,143,141,141,141,143,125,130,119,119,126,113,106,101,101,95,79,91,86,87,87,86,78,69,59,78,61,53,57,53,
      69,57,66,66,69,79,65,63,86,86,86,87,95,101,101,113,110,119,130,134,125,138,138,140,143,147,151,145,143,143,151,143,
      151,143,151,151,140,129,129,127,125,125,117,111,111,100,77,77,87,86,86,78,65,57,76,63,63,78,56,65,75,72,91,105,
      97,92,92,105,103,116,111,108,122,130,130,140,147,151,153,151,153,150,158,164,164,167,173,170,173,173,173,173,173,173,173,173,
      173,177,177,177,179,179,179,185,186,185,185,186,185,190,190,194,189,194,194,197,204,202,205,205,208,214,208,208,205,208,208,208,
      208,208,208,205,202,205,205,205,205,204,202,197,194,194,194,194,185,186,179,175,175,175,173,167,161,156,153,153,145,140,140,125,
      104,109,100,105,91,65,63,66,52,52,52,44,39,29,35,35,24,24,24,22,30,19,14,17,17,20,16,24,24,28,29,31,
      35,39,40,44,44,45,40,45,50,36,38,52,52,52,54,57,51,63,72,72,80,80,72,80,81,81,103,90,90,108,108,128,
      123,131,142,146,157,157,157,170,170,166,170,179,181,185,185,189,187,187,181,181,181,181,176,176,176,176,176,181,187,191,195,195,
      202,208,210,210,241,250,246,223,210,206,205,197,197,191,189,181,176,175,166,166,162,162,157,146,146,146,131,142,131,131,133,131,
      131,133,131,142,157,142,234,225,82,179,236,212,23,200,236,186,98,142,127,127,131,123,133,131,141,142,146,150,150,157,161,162,
      167,175,173,175,179,185,189,194,197,197,207,208,210,223,246,250,243,223,210,208,205,195,191,187,187,181,179,176,176,175,175,176,
      176,181,181,181,181,185,189,185,189,189,189,191,191,195,197,202,202,205,208,208,208,216,216,216,216,220,220,216,216,216,216,208,
      205,202,197,194,191,194,194,194,185,185,179,179,175,167,170,161,150,156,150,153,142,143,129,125,117,110,121,111,109,116,116,103,
      103,103,108,103,104,116,109,109,111,103,108,116,103,104,108,108,101,106,104,95,101,104,103,104,103,90,100,103,109,119,103,104,
      113,119,125,129,140,147,147,147,147,147,147,138,125,129,138,130,121,121,119,113,104,107,101,100,87,92,91,65,65,72,63,52,
      53,52,52,45,46,46,52,50,50,52,50,52,53,38,45,52,53,66,54,74,76,69,69,76,86,105,92,87,92,106,115,126,
      111,120,125,138,140,143,143,151,151,153,159,164,167,173,173,177,177,177,177,186,190,185,190,189,185,185,179,190,185,185,185,194,
      189,185,186,186,186,177,177,173,168,168,168,158,158,153,141,151,151,138,130,130,120,130,111,111,106,107,104,111,95,92,87,87,
      79,78,78,86,86,78,65,57,53,53,57,53,54,54,54,61,71,68,79,87,87,79,102,102,95,101,113,113,122,120,130,134,
      138,143,143,143,145,156,159,153,145,151,159,150,150,153,151,142,133,140,128,125,122,108,104,109,100,81,87,91,91,87,86,79,
      63,86,78,57,65,72,65,68,75,91,103,81,97,105,105,103,111,110,120,130,128,134,140,151,151,156,156,156,156,158,167,173,
      167,173,177,173,177,173,173,177,177,175,177,173,177,179,186,186,186,185,185,185,185,189,189,190,194,194,194,194,194,197,204,205,
      205,205,205,208,216,216,214,208,208,208,208,214,208,208,205,202,205,205,205,205,202,202,204,197,194,194,189,190,179,179,179,175,
      177,175,167,164,158,150,150,150,133,130,121,119,111,100,92,91,72,78,76,53,52,58,49,49,39,35,26,30,30,22,24,20,
      19,18,17,14,17,20,24,30,26,30,29,31,35,39,40,45,58,50,54,54,43,53,53,53,52,52,54,51,65,63,72,72,
      72,62,63,63,63,80,80,80,88,98,98,98,98,117,117,123,133,150,146,157,162,167,162,170,176,176,176,185,176,176,176,176,
      176,176,179,172,176,172,172,176,176,181,187,191,195,197,205,208,210,223,243,250,246,223,210,206,205,202,197,191,191,189,181,176,
      176,166,166,162,162,157,157,146,146,146,146,146,146,146,146,157,162,141,236,225,51,173,239,214,16,204,243,200,131,157,157,150,
      150,146,146,146,150,146,157,157,161,162,170,175,175,179,185,185,191,194,197,204,205,206,210,226,243,250,246,223,210,206,202,197,
      195,187,187,179,176,175,170,166,162,166,162,166,170,175,175,176,179,179,181,185,181,187,185,189,189,191,195,197,202,202,205,205,
      205,208,208,216,220,220,220,223,220,220,216,216,208,208,202,197,194,195,191,194,194,191,187,181,175,175,167,170,167,167,158,158,
      158,156,145,133,133,125,128,128,128,125,119,122,119,116,122,122,117,126,119,122,116,104,111,116,120,120,111,122,128,122,119,121,
      104,104,104,104,101,109,103,103,119,120,122,125,125,130,138,140,138,140,151,147,151,151,151,143,141,140,138,138,147,134,130,120,
      113,113,104,113,106,95,92,95,77,79,79,57,53,62,57,53,53,66,66,52,52,58,66,66,52,58,58,54,57,53,66,84,
      76,78,78,84,105,102,87,77,97,111,119,126,111,122,138,138,138,141,143,153,156,159,168,164,168,173,177,179,186,179,186,185,
      190,194,189,190,189,189,189,189,189,189,189,190,185,189,189,186,179,175,173,161,168,168,159,156,159,141,151,147,138,130,119,120,
      120,113,104,101,105,106,100,97,92,91,91,91,89,84,87,65,76,76,63,57,54,54,59,57,43,54,76,59,78,68,86,87,
      86,89,87,102,107,104,120,121,138,134,125,143,143,143,151,145,153,156,153,156,156,158,159,150,156,151,143,145,133,128,125,110,
      110,104,100,100,97,81,77,81,81,77,86,86,86,91,79,65,84,65,75,75,87,97,90,81,100,111,116,120,125,125,128,134,
      129,140,151,143,153,159,159,164,164,173,173,175,177,175,186,177,179,179,179,177,179,177,179,179,186,185,185,185,185,185,185,190,
      189,194,189,194,194,194,194,197,197,205,205,207,205,204,208,216,216,216,216,208,216,208,216,208,208,205,204,202,202,202,197,202,
      204,197,194,194,194,185,185,179,179,175,175,170,170,173,164,156,153,153,150,143,128,125,104,103,105,91,75,63,76,66,53,46,
      58,49,39,39,35,35,24,24,20,22,20,19,19,18,18,18,20,20,24,30,24,30,28,29,39,40,40,44,52,52,54,54,
      54,57,54,54,57,62,74,59,65,78,54,57,62,54,74,51,51,51,72,80,56,73,88,88,97,88,98,108,117,128,123,142,
      142,150,157,162,162,166,166,172,176,172,176,172,172,172,175,176,172,166,166,172,172,176,181,181,187,191,197,202,205,208,210,223,
      246,250,246,230,210,206,208,205,202,195,191,187,187,181,176,175,166,166,162,162,162,157,157,162,161,157,157,162,162,149,239,228,
      56,186,241,217,73,212,243,200,146,170,161,157,157,161,157,157,161,161,162,170,170,175,179,179,185,187,191,197,197,205,207,206,
      210,230,246,250,246,230,210,206,205,202,195,191,181,176,176,166,170,162,162,161,161,157,157,157,162,162,162,175,176,175,170,176,
      179,176,185,181,185,185,189,191,195,197,202,197,202,202,205,208,208,216,220,226,220,220,220,216,216,208,208,205,197,197,191,191,
      189,191,191,191,185,185,179,179,179,175,173,167,164,158,158,150,150,142,133,142,133,140,129,128,125,128,125,134,140,140,140,140,
      134,129,125,122,122,125,134,134,134,133,127,132,125,121,110,120,113,113,116,109,115,120,120,138,134,140,134,129,133,143,147,147,
      143,147,143,143,145,143,143,147,147,140,138,147,138,125,125,121,113,104,111,104,100,81,92,72,63,63,57,57,66,66,53,60,
      66,66,66,54,53,54,53,66,76,65,63,63,86,84,86,91,92,91,105,105,109,109,113,126,126,122,128,129,143,151,153,159,
      164,168,164,167,173,177,186,186,179,190,189,190,194,190,194,194,194,194,194,194,194,194,185,185,185,190,179,175,177,175,173,168,
      173,164,155,151,153,140,138,132,132,125,121,120,101,101,111,105,102,92,87,87,94,86,86,87,92,91,87,79,72,57,53,57,
      57,57,57,53,53,76,62,57,63,78,86,75,81,95,95,101,104,104,120,125,140,140,140,143,151,151,153,156,158,164,158,164,
      164,158,156,159,159,145,133,140,128,117,110,120,119,90,100,100,100,101,81,91,89,97,91,86,87,86,65,89,86,81,97,97,
      92,88,101,111,104,111,122,125,134,134,138,143,143,151,151,159,159,168,173,173,173,173,175,179,177,179,179,185,186,186,186,177,
      179,179,185,185,185,189,189,189,190,194,194,194,194,194,197,197,197,197,204,204,205,205,208,208,205,214,218,216,216,220,216,216,
      216,208,208,205,205,197,197,204,202,197,197,197,189,189,189,189,190,185,186,179,177,175,167,168,164,156,143,145,151,151,140,125,
      125,110,106,92,91,102,86,62,74,58,52,58,58,44,31,37,35,20,20,20,20,30,19,30,19,17,15,18,17,20,24,24,
      35,28,29,29,29,39,40,44,52,52,54,62,57,62,62,63,63,63,76,72,63,84,84,62,51,54,50,43,57,43,62,72,
      80,56,56,80,80,88,88,98,108,98,98,117,123,142,142,150,157,157,162,166,166,166,172,172,170,172,166,175,166,166,166,162,
      166,166,172,176,187,187,191,197,197,202,205,206,210,223,243,249,249,239,223,210,208,205,205,197,195,191,187,187,181,181,176,172,
      172,166,166,166,162,162,170,170,175,159,243,234,123,190,246,219,73,212,246,200,146,167,162,167,170,170,170,170,170,176,179,179,
      185,185,189,191,194,197,204,205,208,206,223,236,247,250,246,223,210,206,205,202,197,191,189,181,176,166,170,162,157,157,157,157,
      157,146,157,157,157,157,170,162,170,170,162,162,170,166,170,166,175,176,176,185,185,189,194,191,195,195,202,202,205,216,208,216,
      216,216,220,220,220,216,216,216,205,202,197,194,197,191,194,191,191,189,189,185,179,185,176,175,167,173,167,164,161,167,157,142,
      150,142,143,145,133,145,145,142,145,145,143,145,143,143,140,129,128,133,133,142,133,140,143,143,133,133,129,127,128,122,130,116,
      109,119,121,125,128,140,138,143,133,143,143,151,151,151,143,140,145,145,145,151,145,145,151,141,141,140,140,125,121,104,111,116,
      90,90,92,105,86,63,62,76,62,57,57,69,76,57,59,63,57,57,57,63,86,78,63,84,89,97,91,97,97,109,109,105,
      103,111,122,122,130,140,143,133,143,151,153,153,156,158,168,173,177,179,179,179,190,189,189,194,194,189,194,200,194,194,194,194,
      194,190,189,189,179,175,173,173,173,168,164,164,159,153,151,151,147,138,132,138,120,120,113,101,101,106,95,100,92,86,89,91,
      91,91,86,102,86,78,63,86,63,53,59,57,57,62,57,57,76,59,63,63,79,68,79,87,91,95,101,95,101,110,125,129,
      133,143,145,145,153,158,164,161,167,164,161,164,157,156,156,153,140,145,140,122,110,108,103,103,103,88,97,100,100,91,89,91,
      92,92,91,81,91,72,75,89,91,97,100,97,103,122,108,119,119,125,128,125,138,147,147,151,153,153,156,164,168,173,173,173,
      177,179,179,177,179,185,190,189,190,189,186,185,186,185,185,190,189,189,194,194,197,194,197,197,204,202,202,202,205,205,205,205,
      208,208,208,214,216,220,220,220,220,216,208,208,202,205,204,204,197,197,197,197,191,191,189,185,185,185,185,179,179,175,177,175,
      173,173,168,158,156,145,145,145,143,140,134,122,116,103,97,92,91,87,63,57,52,58,52,52,45,40,39,35,35,30,30,20,
      20,30,20,19,19,17,15,18,17,20,24,24,28,28,35,35,39,37,39,44,44,43,57,76,63,63,63,63,84,65,63,56,
      63,72,89,72,63,62,54,54,43,51,62,62,72,51,62,62,72,56,73,90,90,88,103,103,108,123,133,123,142,142,146,157,
      162,162,170,172,166,170,175,175,166,166,166,162,166,166,166,176,179,181,185,189,191,197,202,202,208,208,210,223,239,249,250,243,
      230,210,210,208,205,202,202,197,195,191,191,187,181,181,176,179,176,179,179,179,185,179,221,207,170,185,221,204,173,200,221,190,
      175,179,179,179,179,179,179,185,185,185,187,191,191,197,197,204,205,208,206,210,226,241,249,250,241,223,210,216,208,202,197,191,
      189,185,176,176,166,162,157,157,146,146,142,142,142,142,142,131,146,157,157,161,161,161,164,161,162,162,167,162,170,175,175,176,
      179,185,185,189,191,191,195,202,202,205,208,208,216,216,216,220,220,220,220,220,216,214,208,202,205,202,195,195,197,194,194,189,
      189,185,179,179,179,179,175,175,177,173,167,161,158,158,150,156,150,150,150,156,150,156,156,150,150,150,150,153,145,142,142,145,
      142,143,147,145,142,133,133,133,129,128,129,128,122,134,138,134,138,147,133,133,133,138,140,151,151,153,151,151,153,153,153,145,
      153,150,143,143,151,143,147,138,129,127,122,120,104,101,105,92,87,86,86,72,84,63,86,72,84,78,78,78,65,86,59,86,
      91,78,89,97,97,97,109,97,103,111,115,109,119,108,110,122,138,143,151,143,143,155,151,159,168,168,177,177,179,179,190,185,
      189,194,194,194,194,194,194,194,191,194,194,189,190,189,185,186,177,173,173,167,167,159,164,153,151,151,141,141,140,134,130,125,
      107,104,101,106,100,101,87,87,87,87,105,86,102,92,92,87,75,76,83,84,76,63,78,63,57,74,57,53,59,76,76,65,
      86,86,77,95,81,95,101,101,113,127,129,140,143,150,145,156,158,164,164,167,173,164,164,156,156,155,153,143,140,140,134,119,
      104,101,90,90,81,97,100,92,92,97,89,105,92,91,84,75,89,75,92,100,103,109,100,105,111,116,125,122,125,143,140,147,
      151,151,151,153,159,164,167,168,173,173,177,177,179,179,186,189,189,189,190,189,185,179,185,185,185,189,189,194,194,194,194,197,
      204,204,202,205,205,205,205,208,208,214,208,208,208,214,216,216,226,220,220,216,216,208,208,202,204,202,202,194,194,194,194,189,
      189,189,185,185,185,179,179,179,175,173,173,168,168,168,159,143,145,145,143,143,133,134,125,122,109,103,105,97,91,84,53,53,
      53,60,52,58,58,40,31,35,37,35,30,22,22,20,19,19,19,18,17,15,20,22,22,30,24,26,29,28,37,29,39,40,
      36,52,53,54,62,63,57,63,63,56,78,84,72,72,63,72,72,54,57,51,57,51,65,63,54,51,57,54,54,62,72,72,
      80,80,81,88,90,90,108,108,123,131,133,131,146,157,162,170,166,166,166,166,175,175,166,166,166,166,166,166,172,176,181,181,
      187,191,191,195,202,202,208,208,210,210,230,246,249,249,241,230,210,210,206,208,205,205,202,195,197,191,191,191,191,191,191,191,
      189,189,172,176,189,187,172,185,194,189,172,189,189,189,189,191,194,191,197,197,197,197,197,202,204,205,206,206,210,230,241,249,
      249,246,236,210,210,206,207,202,197,191,191,187,181,176,175,166,167,162,146,146,146,133,131,123,131,123,123,123,123,133,133,133,
      142,142,157,150,150,146,157,157,157,162,170,170,175,179,176,176,185,187,187,189,194,202,205,208,214,216,216,208,216,220,220,216,
      216,216,208,216,208,208,205,202,197,194,191,189,189,185,185,185,185,185,185,185,175,175,176,177,170,170,170,167,173,164,167,161,
      161,161,158,161,161,164,168,167,161,158,157,150,150,150,145,150,142,142,142,142,133,142,145,133,141,140,129,140,140,140,128,128,
      129,129,140,140,151,151,145,150,157,156,156,153,153,145,151,153,143,141,143,151,143,141,140,125,126,120,119,101,97,100,92,92,
      97,80,91,86,78,75,77,86,86,89,87,92,91,109,109,103,116,109,104,119,120,120,125,122,122,122,122,122,129,140,140,143,
      153,158,159,168,168,173,175,177,179,186,190,186,189,189,194,194,194,197,197,194,194,189,186,185,185,185,177,173,173,173,168,164,
      150,153,153,147,140,140,138,128,122,120,104,101,101,95,101,92,86,92,92,95,87,95,92,86,91,92,81,68,86,87,79,65,
      63,65,59,59,78,78,65,74,76,71,84,86,87,77,92,100,100,101,101,110,121,141,133,143,153,150,156,161,167,161,164,173,
      164,159,158,158,153,143,140,133,129,128,108,109,103,100,88,95,77,91,91,92,92,92,100,91,91,91,86,89,97,97,103,109,
      111,108,116,122,122,128,128,128,143,133,143,151,153,156,158,164,167,168,173,173,177,175,179,186,185,185,189,194,189,189,189,186,
      179,185,185,189,194,194,194,197,197,197,202,204,205,205,205,205,208,208,208,216,216,216,220,220,220,220,220,220,220,216,208,208,
      208,208,207,202,202,197,197,194,194,189,189,185,185,179,176,175,175,175,173,173,173,167,164,164,153,145,140,140,143,133,117,125,
      128,122,108,108,100,100,105,102,96,78,69,53,48,60,54,52,45,40,40,39,29,35,30,35,24,20,30,30,30,19,30,19,
      20,24,22,24,24,24,35,26,35,44,41,45,50,45,52,54,52,51,62,84,65,57,84,91,91,92,75,72,84,62,57,62,
      56,51,63,75,72,72,54,54,54,54,62,62,63,63,62,72,88,81,81,98,98,117,133,142,146,146,146,162,170,162,170,166,
      172,172,175,175,172,172,166,166,172,172,176,176,176,181,187,191,191,197,202,202,205,208,206,210,223,236,247,250,250,246,234,223,
      210,210,206,208,205,207,205,204,202,202,197,197,197,197,197,197,197,197,197,197,197,197,197,197,197,197,202,202,204,204,204,207,
      205,205,206,206,210,223,234,243,249,250,247,239,223,210,206,208,202,202,195,194,191,185,181,176,172,170,162,162,154,146,146,131,
      123,123,117,98,117,98,117,117,117,110,117,117,117,128,133,133,133,131,142,142,146,157,157,162,167,170,170,175,172,176,179,181,
      187,195,197,202,205,208,208,208,208,208,220,220,216,216,216,216,216,216,208,205,202,197,197,194,194,189,189,185,185,189,189,185,
      185,185,185,185,185,179,186,175,175,175,173,170,167,167,170,167,173,173,173,167,164,167,161,161,161,157,161,158,161,158,150,142,
      150,142,143,143,133,143,140,140,140,143,140,129,140,140,133,140,129,133,141,145,133,145,153,158,158,156,159,159,153,143,141,145,
      142,140,141,129,134,134,125,119,116,116,109,105,103,105,92,92,95,91,97,101,100,105,100,109,116,116,116,130,116,122,116,122,
      134,134,134,128,125,125,140,138,140,141,143,153,153,158,158,164,173,173,175,179,179,186,185,189,190,189,194,197,194,194,189,189,
      185,185,179,179,177,177,167,168,164,158,153,142,141,153,143,141,132,121,125,119,122,104,87,92,95,95,95,92,92,92,95,95,
      102,92,92,79,87,87,68,102,102,75,65,63,76,51,69,78,76,76,78,72,72,87,86,91,92,100,100,101,119,104,119,110,
      129,141,133,142,158,158,161,167,167,161,162,161,156,153,159,156,133,141,129,125,110,119,116,109,100,97,100,81,81,91,91,91,
      91,81,95,102,102,97,97,105,105,100,103,109,116,120,130,130,134,134,140,143,145,145,151,159,159,164,164,167,168,173,173,177,
      175,186,185,185,189,189,189,189,190,189,189,185,185,189,194,194,194,194,197,204,204,205,205,205,205,208,205,208,208,216,216,216,
      220,220,220,223,226,220,220,216,216,208,207,205,205,205,202,197,197,194,191,189,185,185,179,179,177,175,170,170,173,167,168,161,
      164,158,156,150,142,133,140,129,128,125,117,122,122,103,109,100,88,100,92,68,94,94,69,66,60,60,60,52,45,49,49,40,
      35,35,35,35,24,30,30,30,30,30,30,19,17,30,20,20,26,28,35,35,35,40,41,45,45,50,66,74,57,54,57,72,
      75,75,80,80,91,105,100,91,97,91,72,65,77,75,72,63,51,57,51,54,54,43,54,54,57,63,57,63,72,91,81,97,
      90,101,108,129,131,142,142,157,162,166,170,175,175,175,172,172,176,176,176,176,176,176,176,176,181,181,185,187,189,191,191,197,
      202,202,205,208,208,210,210,223,236,246,250,249,247,243,236,223,223,210,210,206,206,208,208,208,207,208,207,205,205,207,205,207,
      207,207,207,207,208,212,208,208,206,206,206,210,223,223,236,241,247,250,249,246,236,223,210,210,206,205,202,202,197,191,189,185,
      181,179,175,166,170,162,157,146,146,146,131,131,123,117,98,98,104,90,98,108,110,108,104,104,108,117,117,128,133,133,133,131,
      131,142,150,157,157,161,162,170,166,175,176,185,185,189,197,197,197,202,202,208,208,208,208,216,216,220,216,220,216,216,216,208,
      205,204,202,202,197,197,194,194,194,194,189,191,189,189,189,185,185,185,185,186,179,185,179,179,175,175,175,175,175,177,177,173,
      167,173,167,167,161,167,167,161,161,167,158,157,158,156,150,145,143,143,145,143,143,143,147,143,133,140,140,128,129,143,145,145,
      133,143,145,150,156,156,158,153,153,153,156,151,141,143,143,143,143,143,128,134,125,119,120,116,116,111,111,104,111,111,104,116,
      111,116,116,116,126,126,134,134,139,138,130,134,140,147,140,140,143,143,141,147,153,159,158,159,156,158,158,161,170,177,177,177,
      179,185,190,189,189,194,194,194,186,185,190,185,179,177,177,177,177,167,168,159,159,151,141,141,145,140,140,128,134,125,125,119,
      116,111,100,100,109,95,97,100,95,95,101,106,105,97,105,87,102,95,87,91,87,86,86,76,76,78,86,84,63,78,86,77,
      75,92,92,100,101,106,109,110,125,117,117,129,142,145,142,150,158,167,173,167,167,161,161,153,158,156,151,143,143,133,140,120,
      103,116,119,100,92,81,81,100,100,91,89,86,92,81,91,105,92,103,103,109,109,111,122,122,122,134,128,140,143,147,151,145,
      151,156,158,164,168,167,168,173,173,175,175,179,185,185,189,189,194,189,189,189,189,189,185,189,189,194,197,194,197,204,202,205,
      205,205,208,208,214,208,216,216,216,216,216,220,220,220,220,220,220,216,216,216,208,205,205,205,204,197,197,191,189,189,185,185,
      179,179,177,175,173,167,167,167,161,161,158,158,150,150,151,143,129,127,117,121,122,122,122,134,116,116,100,103,109,100,100,91,
      91,75,63,76,69,60,60,58,58,49,41,49,49,39,37,28,35,27,30,24,30,30,18,30,21,19,30,22,26,24,26,35,
      29,29,41,45,45,34,45,43,53,53,57,63,72,75,81,81,97,90,103,100,100,103,90,81,56,56,75,63,51,43,54,57,
      51,51,54,57,57,54,57,57,51,72,75,91,88,88,90,108,123,133,142,146,157,162,166,175,172,175,179,176,176,179,176,179,
      179,179,181,181,181,181,185,185,187,187,191,191,194,197,197,202,205,205,208,208,210,210,223,223,239,246,250,250,249,247,243,236,
      230,223,223,223,210,210,210,210,210,206,210,206,210,206,210,210,210,223,223,226,234,239,243,247,249,250,249,246,239,223,223,210,
      206,208,208,204,202,197,195,191,185,185,179,179,175,175,170,162,154,157,146,146,142,131,123,123,117,110,98,104,90,90,90,90,
      90,107,101,98,98,103,108,108,117,117,117,123,123,133,145,145,156,158,157,157,157,162,175,176,176,185,189,189,194,197,202,202,
      205,208,208,208,208,216,216,216,216,216,216,216,208,208,205,205,205,205,202,202,202,197,197,197,197,194,191,194,194,194,194,190,
      194,189,185,185,185,179,179,179,179,179,179,179,175,175,175,173,173,167,167,167,162,167,161,164,164,150,158,158,153,145,145,133,
      143,147,140,140,140,134,123,133,129,123,133,133,127,133,143,151,151,153,153,151,142,145,153,151,153,153,153,145,143,143,142,143,
      128,125,130,130,130,125,125,125,121,130,122,104,130,134,122,122,134,147,147,140,147,147,147,140,151,151,151,151,153,153,151,151,
      155,153,159,153,158,164,173,173,170,175,179,179,186,189,189,189,190,189,189,185,177,179,179,177,168,173,173,173,168,164,159,159,
      147,151,141,138,138,125,125,121,121,125,104,101,119,111,106,109,105,97,105,100,102,105,103,106,116,109,111,113,101,100,92,87,
      86,65,86,84,79,86,75,65,86,87,81,81,88,97,101,101,104,103,119,130,125,129,117,129,142,142,145,158,161,167,164,168,
      167,158,153,143,145,143,143,133,140,128,134,119,104,111,109,100,97,92,81,97,81,88,97,91,105,97,105,101,100,103,109,119,
      122,134,134,134,140,140,143,151,156,156,156,158,158,158,164,173,173,173,175,177,175,179,179,185,185,189,194,194,189,189,189,190,
      185,189,185,194,194,197,197,197,202,205,202,205,205,208,208,216,216,216,220,220,220,220,216,216,216,216,216,216,208,208,208,205,
      204,204,204,197,194,194,194,185,185,185,185,179,175,173,173,164,164,164,158,158,158,150,145,151,145,133,129,129,138,110,110,125,
      110,126,126,120,104,111,111,113,111,103,119,106,109,97,86,87,87,63,69,57,58,58,58,45,44,49,37,35,35,30,35,35,
      30,20,20,19,17,17,18,22,24,30,26,26,35,44,31,40,34,36,45,52,53,57,57,59,63,72,77,90,103,104,103,101,
      104,103,90,101,88,81,80,75,63,54,56,65,56,63,63,63,51,54,43,51,63,56,72,75,81,100,90,104,108,128,142,131,
      157,162,166,172,175,176,176,176,176,176,181,185,181,181,181,181,185,187,181,187,187,187,189,191,191,191,195,197,197,197,202,202,
      205,208,208,206,210,210,210,223,234,241,246,249,249,250,250,249,249,247,247,246,246,243,243,246,246,246,247,249,249,249,250,249,
      250,249,246,239,234,223,223,210,210,206,205,205,202,197,197,191,191,187,185,185,181,176,175,166,170,162,162,157,157,146,131,131,
      133,127,123,117,98,110,98,108,90,90,90,90,73,90,103,98,101,101,90,103,103,122,108,117,117,117,133,133,142,142,150,157,
      157,162,166,175,175,179,185,185,189,194,195,197,202,202,205,205,205,205,208,216,208,216,216,216,216,216,216,216,216,208,214,208,
      205,204,202,202,204,202,197,202,197,197,194,194,197,194,189,185,185,185,185,185,185,185,185,185,179,179,179,175,175,173,170,170,
      170,162,167,161,161,158,158,156,150,150,156,151,151,133,143,145,140,140,129,123,129,127,128,127,133,129,133,127,140,145,143,143,
      141,145,145,150,153,156,150,145,151,143,133,143,143,140,140,140,133,140,133,140,140,138,140,133,140,129,134,143,140,147,147,147,
      151,155,147,153,156,155,155,153,150,159,159,150,158,159,145,159,168,170,173,170,175,177,179,179,185,185,185,185,185,186,177,177,
      177,177,173,167,164,168,168,164,164,153,141,143,147,147,121,125,121,126,119,110,122,104,100,104,110,104,95,106,103,95,100,116,
      109,106,111,116,111,121,120,113,101,100,101,81,86,75,65,87,87,86,94,91,87,87,92,92,103,100,113,113,110,110,127,129,
      127,133,140,145,150,145,158,167,161,168,164,164,161,156,145,143,133,140,143,129,138,134,120,111,111,111,100,92,102,91,91,92,
      97,91,97,92,100,100,109,101,110,122,122,125,134,143,145,140,143,145,151,158,158,164,164,167,164,167,167,170,173,179,175,179,
      185,179,185,189,189,194,194,190,189,189,189,189,189,189,189,194,197,197,197,205,205,205,208,208,208,208,208,216,216,216,216,216,
      216,216,216,216,208,208,208,205,205,205,202,202,202,204,197,194,194,189,190,185,185,179,175,173,173,167,164,161,158,156,150,150,
      142,133,140,140,122,125,125,125,110,104,120,119,120,119,120,108,119,119,126,125,119,130,126,116,126,109,102,87,87,65,69,66,
      66,46,58,41,40,49,39,35,49,35,35,26,30,30,20,19,17,17,17,19,22,30,24,30,30,29,35,29,40,34,34,46,
      43,43,62,63,63,65,75,81,100,104,110,119,125,108,120,98,88,81,81,80,80,56,56,72,75,72,63,63,62,57,51,51,
      63,65,65,75,81,81,90,110,110,110,117,123,131,146,162,166,166,175,176,181,185,185,181,181,187,181,187,187,187,187,187,187,
      187,187,187,187,187,191,191,191,191,195,195,197,197,202,202,205,205,208,208,206,206,210,210,210,223,223,223,234,236,239,241,243,
      246,246,246,246,243,243,241,239,236,234,223,223,223,210,210,210,206,206,205,205,204,197,197,197,191,191,189,185,181,179,176,172,
      175,166,166,167,162,161,157,157,146,146,142,123,123,123,117,129,110,104,98,98,104,98,73,90,73,88,97,100,90,100,100,88,
      103,103,98,98,108,117,108,117,123,131,131,146,157,157,162,170,170,176,179,181,185,187,189,194,195,197,202,202,202,202,205,205,
      205,208,208,208,216,220,220,220,216,216,216,216,216,208,208,205,208,208,205,202,205,202,197,197,197,194,194,189,189,187,187,187,
      185,185,189,185,185,185,181,176,176,175,175,170,175,170,161,167,161,158,158,157,150,156,156,153,151,151,145,143,147,143,129,125,
      125,110,117,110,110,110,110,117,125,129,133,143,133,151,141,141,153,153,150,153,156,153,145,145,143,145,143,143,143,143,145,145,
      142,143,143,145,151,151,151,151,147,153,164,159,159,153,151,151,159,159,156,158,159,159,159,159,158,156,168,167,173,173,175,177,
      179,186,186,179,179,179,185,186,177,175,177,170,167,168,164,164,159,158,145,145,147,147,140,138,138,126,121,119,104,113,104,111,
      101,109,90,101,90,101,111,111,101,100,111,119,126,126,130,138,125,120,119,101,109,106,101,100,87,79,87,92,87,102,102,97,
      87,105,100,95,100,101,119,121,117,129,127,140,143,145,153,156,150,158,161,161,167,164,158,164,156,143,141,133,140,143,140,138,
      122,122,119,109,111,109,97,92,100,81,91,92,97,97,105,103,103,116,110,108,121,125,125,140,147,145,150,145,150,150,159,168,
      168,164,170,173,173,170,173,175,179,185,179,179,179,185,189,194,194,189,194,194,194,189,189,194,194,194,194,197,197,202,202,202,
      205,208,208,214,216,216,216,216,216,216,216,216,216,208,205,205,205,208,202,197,202,197,197,204,194,194,189,189,185,185,185,175,
      175,170,173,167,167,164,156,158,153,143,133,133,133,128,134,122,119,108,120,119,111,111,111,119,119,108,110,104,122,130,122,122,
      130,134,130,130,130,126,106,102,102,79,76,69,60,46,58,49,58,49,49,35,35,35,29,30,30,30,22,22,15,17,17,19,
      22,22,20,24,30,24,35,35,29,29,31,39,31,34,45,53,43,63,75,75,75,92,100,103,119,110,122,108,103,90,100,90,
      88,75,81,68,56,81,81,72,78,84,63,72,56,65,56,68,77,81,73,98,98,110,110,123,123,131,146,157,162,175,176,176,
      185,189,187,185,189,189,187,187,187,191,191,189,191,191,191,187,191,189,191,191,191,191,191,191,195,195,195,195,202,195,202,202,
      205,205,205,208,206,206,206,206,210,210,210,210,210,210,210,210,210,210,210,210,206,206,206,206,205,205,205,202,202,202,197,195,
      191,191,189,185,185,183,179,172,170,166,166,170,166,162,162,157,157,157,146,157,145,145,142,133,123,127,123,117,121,98,98,104,
      98,90,90,90,73,90,88,90,90,81,81,81,88,88,81,90,108,98,98,117,117,123,131,131,142,146,146,161,161,167,166,179,
      179,185,187,185,189,185,191,197,202,202,202,202,202,205,205,208,216,208,208,216,216,216,216,216,220,220,216,216,208,208,208,205,
      202,202,202,202,202,197,195,194,191,191,191,189,189,189,189,189,187,187,181,181,179,176,175,170,170,175,170,175,167,161,157,158,
      161,161,164,164,153,159,151,133,129,138,117,123,110,104,104,110,104,98,110,110,110,110,125,127,127,133,133,142,150,153,156,156,
      158,156,158,158,153,153,156,145,143,153,158,158,158,150,150,158,158,159,159,159,159,159,159,159,159,164,159,159,159,164,158,151,
      151,159,159,159,153,159,168,167,168,177,179,179,186,186,179,179,186,185,185,175,173,173,168,164,164,156,153,153,153,143,133,138,
      147,138,134,129,110,120,120,104,104,101,107,109,111,104,101,101,100,104,113,111,106,111,120,125,134,143,140,134,120,104,110,103,
      101,101,106,100,92,95,106,92,91,91,97,106,100,103,119,113,104,121,130,128,134,140,145,143,153,153,156,158,158,164,164,173,
      167,168,168,156,153,143,140,142,142,133,129,129,119,119,116,116,111,111,100,109,103,100,100,97,90,90,100,108,116,120,120,125,
      128,129,143,143,145,151,150,159,158,164,164,168,167,173,175,175,177,175,179,185,185,185,185,185,189,194,194,194,194,194,194,189,
      194,189,194,194,194,197,197,197,202,205,205,205,208,208,208,208,208,216,216,216,216,216,208,208,205,205,202,202,202,197,191,197,
      197,197,194,194,189,189,190,186,185,179,175,170,167,167,167,161,156,145,151,145,133,133,117,128,128,122,116,108,108,108,111,101,
      103,104,126,121,119,111,111,113,120,130,130,134,134,138,129,139,130,126,109,102,92,87,86,78,60,60,60,58,45,49,37,29,
      35,35,26,30,30,30,19,19,15,17,18,17,19,20,22,20,20,24,27,27,29,29,29,31,29,31,31,36,44,43,57,51,
      59,68,75,89,97,108,108,108,116,108,104,101,90,81,81,88,75,88,88,81,75,72,72,65,56,72,80,75,75,81,92,90,
      98,108,117,117,123,131,142,157,162,170,166,176,179,187,187,187,187,191,191,191,191,191,191,191,191,191,191,195,191,191,191,187,
      191,191,191,191,187,191,191,191,191,195,195,195,195,195,197,195,197,202,202,202,202,202,202,205,205,204,205,204,205,202,202,202,
      202,202,197,197,195,197,195,194,191,191,189,185,185,183,181,179,175,175,173,167,162,162,167,162,157,157,162,157,146,157,150,142,
      145,142,131,133,131,123,123,125,125,125,121,110,98,81,90,101,90,90,100,100,81,81,91,97,90,81,88,90,88,81,88,98,
      110,98,117,98,123,131,142,142,150,167,167,170,176,179,179,179,176,179,179,189,189,191,195,197,202,202,205,205,205,208,208,208,
      216,216,216,216,220,220,220,216,216,208,208,208,205,205,208,205,205,205,202,197,197,191,191,191,191,189,189,189,181,187,185,185,
      176,179,176,175,175,166,175,170,170,170,168,167,167,157,158,156,150,156,143,140,140,117,125,110,98,104,104,98,104,104,110,104,
      104,110,110,110,110,110,138,133,141,151,150,150,150,157,158,161,158,164,158,156,156,158,156,158,161,164,161,161,161,158,159,159,
      156,159,158,159,158,164,164,158,159,159,156,159,156,158,156,156,159,168,168,173,173,179,179,179,175,179,179,186,179,177,177,175,
      168,164,158,153,145,145,151,143,140,138,127,132,129,125,130,119,104,104,103,101,101,106,109,111,113,104,101,101,113,113,104,119,
      120,125,125,133,147,140,133,134,119,120,125,104,104,104,95,103,100,106,100,97,103,105,106,109,116,126,120,125,125,134,140,143,
      147,151,145,157,158,158,164,167,167,167,173,167,167,173,159,156,156,145,143,142,141,129,129,140,120,119,104,111,111,116,119,115,
      103,103,111,104,103,104,104,108,130,125,129,143,145,145,151,151,153,158,167,161,167,168,167,173,175,175,175,175,176,185,185,187,
      189,189,189,189,194,194,197,194,194,194,194,197,194,194,194,194,197,202,197,205,208,205,208,208,208,208,208,208,214,216,216,216,
      208,208,205,205,202,202,197,197,191,191,194,189,189,189,185,179,185,185,179,175,175,175,167,167,164,161,158,150,145,151,140,128,
      117,110,98,104,110,116,116,100,100,103,103,109,111,119,120,104,108,116,122,110,125,130,138,134,147,134,138,130,126,115,105,95,
      92,87,79,59,69,54,66,52,40,40,39,29,37,35,30,35,30,30,19,19,17,15,18,14,19,20,30,22,22,20,22,26,
      35,24,28,28,28,35,35,39,36,43,38,38,43,51,72,80,91,91,103,103,90,90,90,103,98,103,103,97,88,81,100,90,
      88,91,72,72,65,56,56,65,75,81,88,90,103,98,98,123,123,123,133,142,157,158,167,162,166,181,185,187,189,191,191,197,
      195,195,195,195,195,195,195,195,195,195,195,195,191,191,191,191,187,187,191,187,187,187,187,191,191,187,191,191,191,191,191,191,
      191,191,195,191,195,191,195,191,194,194,194,191,191,191,191,187,187,187,187,185,183,179,176,175,175,172,175,170,162,167,161,157,
      157,157,146,157,136,146,146,146,146,146,150,142,142,131,131,131,133,133,123,117,129,128,125,110,117,98,104,101,98,90,97,81,
      75,80,80,91,81,92,88,81,56,72,81,81,100,98,98,108,98,117,133,142,142,146,158,161,170,170,170,170,175,179,185,185,
      187,187,189,191,191,195,197,197,195,202,202,205,208,208,208,216,220,220,220,220,216,216,216,216,208,216,208,208,205,202,202,202,
      197,197,195,197,194,191,191,189,191,187,189,185,181,179,176,175,179,166,166,170,170,162,161,161,157,161,158,161,150,150,143,129,
      129,125,119,104,90,103,101,103,101,104,108,104,101,104,113,121,127,125,125,138,133,142,150,146,150,156,150,153,153,156,164,164,
      164,167,161,161,161,167,161,161,158,156,158,161,158,158,164,158,161,164,164,164,159,159,159,158,159,158,164,168,173,175,173,175,
      177,177,177,175,177,179,177,173,175,175,173,168,158,158,156,153,133,143,143,134,121,110,110,113,104,101,106,105,97,106,92,95,
      100,105,111,111,101,104,113,111,104,110,130,125,129,129,140,143,147,140,140,134,121,130,130,119,104,111,101,109,101,101,111,104,
      104,104,113,130,119,125,125,125,138,147,142,145,153,159,158,164,167,167,173,173,170,167,170,161,167,158,156,159,145,145,151,145,
      143,140,133,117,119,119,110,104,104,116,111,111,111,110,103,108,108,110,125,122,122,128,140,145,145,150,156,158,159,167,168,161,
      167,170,175,179,179,179,179,176,185,185,185,189,187,189,191,194,194,194,194,194,194,197,197,197,197,197,197,202,202,202,205,205,
      208,205,208,208,208,208,208,208,208,208,208,208,205,202,202,197,197,194,191,194,189,189,189,185,185,176,179,176,179,179,175,170,
      170,167,157,150,153,151,143,143,140,129,125,119,111,104,104,103,103,97,97,100,103,97,109,103,103,111,120,120,104,104,110,122,
      130,125,125,130,134,139,121,116,109,109,105,91,91,87,78,69,66,53,52,38,36,39,37,35,37,35,30,30,24,22,19,17,
      15,15,14,18,17,17,17,18,19,19,30,30,30,24,22,30,30,27,24,28,31,39,31,34,44,50,57,59,63,84,87,81,
      100,100,103,90,90,90,90,91,80,80,88,88,90,73,73,84,81,81,81,81,56,73,81,90,98,104,98,117,117,123,123,131,
      142,146,157,167,170,166,181,189,191,191,194,191,195,197,197,202,202,202,202,202,195,195,195,195,195,191,195,191,191,191,187,187,
      187,185,187,181,181,181,181,181,181,181,181,181,181,181,181,185,181,185,185,185,181,185,181,185,185,185,183,176,183,176,175,175,
      170,170,170,162,154,167,154,161,157,146,150,146,131,131,146,142,131,142,123,131,131,123,131,131,133,131,123,133,133,123,129,123,
      129,125,125,108,119,110,104,104,98,98,100,103,90,91,91,81,97,91,75,91,91,72,86,80,80,88,81,101,104,110,98,117,
      117,123,123,145,150,156,157,161,170,175,175,175,179,181,179,181,185,181,189,189,194,191,194,194,194,197,202,202,205,208,216,216,
      216,216,220,216,216,216,216,208,205,205,205,202,202,202,202,202,195,197,194,194,191,189,189,187,181,176,179,176,175,175,166,170,
      167,167,157,150,150,150,158,157,150,133,129,117,110,104,104,104,101,100,81,92,92,92,100,100,100,104,101,90,101,120,110,121,
      125,125,129,133,142,142,141,145,145,153,164,161,164,161,161,161,162,161,161,157,157,156,150,150,153,156,158,157,167,167,173,167,
      167,167,164,159,164,168,173,173,173,177,175,177,177,175,177,179,179,179,175,175,173,168,164,159,158,150,143,129,129,140,128,104,
      101,90,101,105,92,97,92,92,105,92,75,91,102,92,105,100,109,116,116,111,120,134,134,138,129,133,140,140,140,143,147,120,
      119,111,119,120,120,119,111,113,104,110,104,119,120,120,125,125,129,138,140,140,151,150,159,158,158,167,167,173,167,170,173,173,
      173,170,167,157,153,156,156,151,153,151,145,151,133,143,133,133,125,121,104,104,104,119,111,98,104,104,110,119,110,122,117,125,
      133,133,140,145,151,159,164,161,164,168,173,173,173,179,175,175,179,179,179,185,189,189,189,189,194,194,197,194,189,189,191,194,
      194,194,194,194,194,197,202,202,205,208,205,205,208,208,216,216,216,208,208,208,208,205,205,205,202,197,194,194,189,189,189,185,
      185,185,179,179,175,175,175,170,170,170,170,167,161,150,145,140,129,128,128,134,122,120,109,101,101,100,92,77,91,91,91,91,
      81,97,97,103,103,103,119,104,113,122,108,110,125,125,130,126,119,126,106,105,105,95,92,87,86,78,69,57,60,52,45,45,
      40,39,29,35,35,35,22,30,30,19,17,17,13,18,17,13,15,18,17,15,17,18,19,18,19,30,22,22,30,24,24,24,
      24,26,28,23,23,31,36,31,36,52,43,54,57,63,75,75,75,86,91,81,90,90,97,88,100,92,88,92,81,103,103,101,
      90,90,81,81,97,98,108,117,117,123,142,146,150,146,157,162,166,172,172,176,185,189,191,195,197,202,202,202,202,205,202,205,
      202,202,197,195,195,191,191,191,187,187,187,181,181,181,176,176,176,172,172,172,170,172,166,170,175,166,175,175,175,172,166,172,
      175,175,175,172,175,175,170,170,166,166,154,154,157,154,154,157,157,157,150,146,141,131,123,131,123,123,123,123,123,123,123,123,
      123,123,123,123,123,131,133,142,142,142,133,131,133,133,133,128,128,117,104,104,110,90,101,103,103,106,91,97,91,81,86,75,
      72,75,80,56,80,75,56,75,81,101,98,73,90,108,98,117,128,133,142,156,150,157,161,162,161,161,170,175,179,179,176,176,
      185,189,185,189,189,194,194,197,197,202,202,205,205,214,216,208,216,216,208,208,208,208,205,205,205,205,205,202,197,197,202,197,
      194,194,191,194,189,189,185,176,175,170,170,162,167,161,158,150,153,150,150,145,143,133,117,125,125,110,103,95,100,100,92,81,
      81,65,77,75,75,91,87,75,75,77,90,100,119,113,104,125,123,123,133,150,153,150,142,141,133,143,150,157,157,146,150,157,
      150,150,156,150,158,161,158,161,167,167,167,167,173,167,168,170,173,177,177,177,177,179,179,177,177,175,177,173,170,167,168,168,
      161,158,156,159,145,125,125,129,140,125,113,101,101,101,77,92,87,86,86,92,92,87,91,75,84,87,92,105,109,116,122,134,
      125,125,138,140,143,145,145,145,143,140,130,120,119,122,125,110,119,121,125,121,125,110,120,120,117,117,133,143,151,151,151,155,
      153,153,161,167,173,173,166,167,173,177,177,175,167,161,158,150,156,156,164,159,158,150,151,150,145,143,147,140,125,125,125,119,
      110,108,104,104,110,110,125,117,117,128,133,140,145,150,145,151,164,164,164,167,167,173,175,175,179,179,179,179,179,179,185,185,
      189,189,189,189,191,189,189,189,185,189,189,189,189,194,195,194,197,202,202,202,205,205,205,208,216,220,220,216,216,208,208,205,
      202,202,205,202,195,194,191,185,185,185,179,179,179,175,173,173,167,167,161,161,161,150,153,145,143,133,129,125,125,125,125,119,
      108,103,100,102,87,75,65,56,72,72,75,89,91,91,105,105,100,103,116,111,111,103,101,104,104,113,126,111,101,105,94,79,
      79,79,78,59,59,69,60,48,58,58,44,40,39,39,35,30,26,30,30,18,20,19,17,17,15,15,15,18,15,15,14,17,
      17,15,17,18,18,19,22,19,20,20,24,24,24,20,16,24,16,28,31,37,31,31,36,36,50,43,43,51,57,57,63,65,
      75,97,81,88,81,97,92,81,81,97,100,90,104,101,104,103,100,103,108,108,117,123,131,146,150,146,146,161,170,175,179,176,
      176,185,191,195,197,202,205,202,205,208,208,208,208,205,202,197,195,195,191,191,187,187,187,187,185,176,172,172,172,166,166,166,
      162,162,162,162,162,162,162,162,162,167,162,157,162,161,161,162,154,162,154,154,154,154,157,146,150,150,150,141,142,133,141,133,
      117,117,117,110,98,110,98,110,98,117,98,123,117,98,123,117,110,129,123,123,133,142,133,133,142,133,133,143,133,117,117,117,
      110,117,98,100,100,103,88,100,81,89,75,56,72,72,63,56,72,56,72,75,77,81,81,91,81,98,103,98,108,108,117,117,
      143,145,145,150,157,150,157,157,162,170,170,170,170,175,179,179,185,185,189,189,191,194,194,197,197,202,202,205,205,205,205,205,
      205,205,205,205,202,205,205,202,202,204,204,197,197,194,194,191,189,189,185,179,179,175,175,175,167,161,161,157,150,156,159,145,
      143,133,128,125,122,110,100,91,91,75,79,75,65,65,77,75,78,86,65,75,68,81,92,95,92,103,111,104,104,110,125,117,
      127,140,123,127,129,123,133,133,133,141,142,142,142,146,156,158,161,164,161,161,170,173,167,167,164,167,168,173,177,175,175,179,
      186,177,177,173,164,168,167,158,159,158,156,153,153,151,143,143,140,125,110,128,121,101,101,95,81,75,72,75,65,65,86,87,
      91,84,86,86,75,87,105,106,108,120,134,125,129,140,134,125,143,153,151,143,143,140,128,123,125,128,125,125,125,140,129,123,
      129,129,125,128,133,143,145,142,143,143,151,153,159,161,167,170,170,170,175,173,175,175,170,161,161,157,150,157,158,158,159,153,
      153,145,147,147,143,140,143,125,125,122,125,125,122,120,110,125,117,117,125,129,129,133,142,142,145,150,150,168,167,167,173,167,
      170,175,175,177,179,179,179,179,179,179,185,181,185,185,189,189,187,189,189,185,185,185,185,189,191,194,197,197,197,197,202,205,
      205,208,208,216,216,216,216,216,208,208,202,202,202,202,195,194,191,185,185,179,179,179,179,173,173,173,161,161,168,164,161,157,
      146,150,141,143,133,125,125,117,110,128,110,104,103,100,81,92,78,56,56,65,75,75,86,97,92,91,92,97,97,97,105,97,
      92,92,101,100,92,91,94,91,65,78,76,57,57,53,60,52,53,52,52,46,45,40,40,39,31,39,29,30,30,30,30,30,
      19,19,17,17,15,15,15,17,14,14,15,18,18,15,17,15,18,17,17,18,17,19,19,16,19,16,16,22,22,22,16,27,
      35,31,39,36,50,36,51,62,43,43,52,54,52,57,72,56,80,81,81,97,100,98,110,104,103,104,104,98,90,104,110,108,
      117,98,117,129,131,146,157,162,170,175,176,176,179,181,187,191,194,197,202,202,202,202,205,208,208,216,208,205,202,195,197,191,
      191,191,191,187,181,185,181,176,172,162,162,162,157,157,157,157,154,146,146,146,157,146,146,146,154,146,146,146,146,146,146,142,
      131,131,141,142,141,142,141,133,127,123,110,110,117,110,110,104,98,98,98,98,104,98,98,90,98,98,98,117,110,117,117,129,
      129,133,133,142,142,142,133,133,123,129,123,117,123,117,110,104,98,104,90,88,92,81,75,75,75,72,63,56,56,72,63,56,
      72,56,80,80,81,80,75,91,100,90,109,103,108,134,134,140,143,133,156,150,150,156,158,161,162,167,173,175,175,175,179,179,
      185,189,189,189,191,191,197,197,197,197,197,197,197,197,195,195,195,195,195,197,195,195,197,197,194,194,194,191,189,189,189,185,
      185,176,179,176,175,173,173,164,164,156,150,145,143,138,125,120,122,101,100,100,90,81,75,65,61,65,65,65,86,86,59,59,
      59,65,86,91,86,100,97,92,92,90,101,104,104,104,104,103,104,110,110,117,127,129,138,141,133,145,150,143,145,153,161,161,
      161,164,167,167,164,167,173,173,173,173,173,173,170,173,159,159,164,164,159,158,159,159,153,153,151,134,134,128,120,104,104,110,
      101,100,81,87,78,65,65,65,65,65,86,102,78,75,72,86,102,102,95,113,120,113,119,119,130,128,128,138,143,143,143,143,
      133,140,140,129,129,133,140,140,129,129,128,140,140,129,140,143,145,145,145,150,150,153,159,158,167,167,170,170,173,173,170,170,
      170,161,158,157,150,146,158,156,150,150,133,129,140,140,140,133,138,133,129,134,128,128,129,121,110,128,125,127,129,128,129,140,
      133,145,150,150,156,158,168,173,167,167,167,170,170,175,175,179,179,177,179,175,179,179,179,181,185,185,181,185,185,185,185,185,
      185,185,189,194,197,197,197,197,202,205,205,205,205,208,216,208,208,205,208,205,205,202,202,202,197,191,189,189,185,179,175,175,
      173,170,167,168,164,158,158,158,156,156,145,143,133,142,133,138,129,123,125,108,122,125,104,107,97,97,91,75,65,72,56,65,
      81,75,91,91,91,80,75,91,89,77,100,100,100,100,100,91,75,77,89,65,57,57,53,46,46,45,41,49,45,44,44,45,
      40,35,29,35,35,35,35,30,30,30,30,19,20,17,15,17,15,15,13,15,15,13,15,18,13,15,15,15,15,15,15,18,
      17,15,18,15,18,17,15,19,19,22,27,30,30,28,28,28,31,31,31,38,43,38,36,44,36,38,51,51,59,72,75,77,
      88,90,103,119,111,104,98,98,108,110,128,117,117,98,108,117,123,142,156,161,162,162,170,170,172,176,179,185,187,191,195,191,
      195,195,195,202,202,205,205,205,202,202,195,195,195,194,191,187,187,187,185,185,179,175,162,157,157,146,146,157,146,157,150,146,
      141,131,141,133,131,131,141,133,123,123,127,127,123,123,127,123,123,123,123,117,110,110,110,98,98,98,101,90,90,77,90,90,
      77,90,90,90,73,90,98,104,110,104,98,117,110,128,123,123,123,133,133,133,133,131,133,131,129,123,110,110,98,110,104,90,
      100,92,81,81,91,75,56,56,62,63,84,62,56,56,62,62,63,65,63,63,80,56,80,91,97,97,108,119,108,125,128,129,
      129,133,123,123,133,158,150,161,162,170,167,170,166,175,176,179,185,185,181,185,189,194,197,197,197,194,189,189,194,189,189,191,
      189,194,194,194,194,194,194,194,194,191,187,181,185,179,179,179,173,173,167,161,161,161,156,150,145,133,129,129,129,122,108,104,
      90,92,77,65,59,57,57,57,63,51,51,57,53,53,53,57,69,63,68,75,86,87,77,95,92,92,95,95,104,98,110,121,
      110,98,104,104,125,129,127,129,140,141,145,142,150,156,157,150,164,161,161,161,167,167,168,164,157,164,159,156,157,145,153,153,
      145,151,143,140,125,130,128,120,108,104,120,120,90,92,92,68,65,68,65,65,65,72,91,72,63,65,78,65,91,92,111,113,
      104,104,104,119,121,127,138,138,140,143,140,140,134,140,133,129,129,129,134,140,129,129,129,138,128,129,140,143,145,142,143,150,
      153,158,161,167,167,161,167,173,173,167,161,161,158,164,158,157,146,146,150,142,133,133,123,128,117,110,110,128,140,128,110,117,
      130,129,127,117,138,129,129,133,143,133,133,142,150,150,150,158,167,173,167,167,161,162,167,167,173,175,173,170,170,175,175,175,
      175,170,175,175,175,175,175,179,179,176,176,176,185,189,189,194,191,195,202,202,202,202,205,205,208,205,205,202,202,202,202,197,
      197,197,197,197,191,185,179,176,179,176,170,170,164,158,158,150,150,153,151,145,143,129,138,129,125,138,134,128,125,110,122,122,
      117,108,101,106,100,97,100,75,65,65,65,72,86,68,89,75,86,75,80,86,92,92,81,80,91,75,72,72,79,76,63,59,
      46,50,45,44,40,49,39,40,40,40,39,39,37,35,35,35,24,24,30,20,30,22,19,17,17,15,15,13,10,13,11,8,
      15,15,15,11,15,8,8,15,13,13,13,15,13,13,15,14,14,14,14,17,14,17,22,22,24,24,24,24,24,28,26,26,
      31,31,34,31,36,36,43,38,43,51,57,63,73,81,81,100,104,104,98,110,110,117,117,117,117,108,110,104,110,123,131,142,
      157,157,157,162,167,166,166,175,179,185,181,187,189,191,195,194,195,195,202,202,202,202,202,195,195,191,191,187,181,181,181,176,
      175,170,170,162,157,146,146,146,131,142,142,142,133,127,123,123,123,123,117,117,98,117,125,123,117,117,121,117,117,110,98,90,
      104,98,98,101,90,73,92,77,56,68,68,56,73,73,73,73,56,88,90,104,98,98,98,98,104,108,122,117,117,133,133,133,
      133,133,142,133,133,129,133,133,123,117,103,90,81,97,92,90,81,81,88,72,54,57,63,63,62,51,43,54,51,59,63,59,
      57,63,63,63,86,81,81,81,75,81,90,98,90,103,108,117,117,133,145,145,150,157,157,157,162,162,170,172,175,175,176,170,
      179,185,189,189,194,191,189,185,185,189,185,189,189,185,189,185,181,185,187,189,185,185,187,189,185,181,179,175,175,170,170,162,
      167,162,161,158,145,127,133,127,123,117,110,104,100,81,77,68,59,57,59,57,57,54,43,53,38,48,52,53,38,52,53,57,
      63,59,59,65,76,78,68,75,92,95,101,111,101,101,101,98,104,117,110,121,117,129,127,127,141,150,142,133,145,146,142,145,
      150,150,153,153,151,145,141,145,143,143,133,140,140,134,138,132,130,125,121,110,121,130,120,111,92,77,87,79,65,68,68,65,
      59,86,68,78,63,59,65,77,92,107,101,95,101,101,104,104,110,117,125,125,140,133,140,140,140,125,117,121,120,129,133,140,
      129,140,133,123,129,133,143,151,150,150,145,142,145,156,150,157,161,161,167,164,164,158,150,150,153,153,150,145,131,141,143,123,
      117,138,125,116,122,110,117,125,116,104,110,110,104,104,121,125,117,125,133,143,133,143,145,145,158,146,157,164,164,167,164,164,
      159,164,161,167,167,161,164,161,167,162,167,167,161,161,161,167,170,175,175,175,175,175,179,176,181,185,185,189,191,197,197,195,
      197,202,202,205,202,202,197,202,195,191,194,191,189,189,194,187,185,175,176,175,170,167,170,157,150,150,142,133,140,133,129,140,
      129,125,125,120,110,125,125,120,119,108,125,125,104,101,103,101,101,101,100,75,63,63,84,78,65,78,84,86,75,65,65,86,
      75,65,63,63,76,66,59,74,54,52,50,46,40,39,39,39,37,31,39,29,35,35,35,35,35,35,24,24,22,20,20,30,
      18,30,18,15,18,15,15,13,15,8,8,11,15,15,15,8,11,8,8,8,8,8,8,8,8,13,13,13,13,18,15,14,
      14,13,14,14,14,16,22,27,27,27,30,35,35,28,28,28,29,29,39,36,34,38,43,43,63,72,80,75,88,90,98,104,
      98,110,108,117,117,117,117,123,128,117,129,133,133,142,150,157,161,167,162,162,170,170,175,179,179,181,189,185,189,191,194,195,
      195,195,195,202,195,195,191,189,187,179,176,176,175,167,162,167,157,146,146,131,131,141,131,133,133,123,98,117,110,110,98,98,
      98,98,104,110,104,110,104,90,104,116,90,90,90,77,90,95,81,77,56,65,56,65,59,51,51,56,56,56,56,68,56,81,
      90,90,98,90,98,90,103,103,98,117,117,133,133,133,133,133,133,142,131,133,129,129,117,110,110,95,92,81,81,97,97,75,
      59,63,57,43,51,51,38,54,53,54,59,63,51,43,54,62,72,72,72,72,72,63,72,75,97,88,81,101,110,110,128,123,
      133,145,142,142,142,150,146,157,162,167,170,162,173,175,175,179,175,179,185,179,179,175,176,175,176,179,176,179,175,177,177,179,
      179,176,175,176,179,175,179,179,175,170,170,170,170,161,161,157,158,153,129,117,125,110,108,104,100,100,77,61,63,76,57,51,
      53,54,38,36,34,34,34,34,38,38,38,38,38,52,66,43,53,57,51,57,65,63,86,72,56,68,65,77,91,81,100,101,
      101,104,122,125,138,129,123,133,123,129,143,133,141,138,125,134,140,140,133,125,125,128,128,128,125,122,134,122,119,101,101,104,
      113,100,90,77,65,87,86,65,65,65,86,72,86,63,51,63,84,72,75,95,101,101,101,101,101,104,101,104,104,110,120,120,
      128,128,134,134,117,119,113,110,120,125,125,128,125,140,129,128,128,140,129,141,143,141,150,153,150,142,150,150,150,150,142,142,
      145,133,133,133,143,141,127,123,110,129,117,110,120,104,101,104,103,100,98,98,88,90,103,104,103,90,104,117,125,133,145,133,
      142,150,150,150,150,150,150,158,150,150,153,156,158,161,157,158,150,146,150,157,150,150,157,157,157,157,158,161,173,170,167,167,
      173,173,175,175,179,179,185,189,194,191,195,197,204,202,202,202,197,194,194,194,189,191,189,185,181,185,185,179,179,175,175,162,
      167,167,158,146,145,145,133,117,120,122,121,125,125,120,119,113,110,120,125,122,119,120,130,110,119,104,103,101,101,100,75,72,
      72,72,65,63,63,78,78,86,65,63,84,78,63,57,76,57,53,54,53,52,45,44,34,44,39,37,35,35,35,28,26,26,
      28,35,30,26,30,24,24,20,20,19,17,17,18,17,15,13,15,11,8,8,10,11,8,8,8,8,8,10,8,8,8,8,
      8,8,8,8,8,8,8,13,11,13,13,15,13,13,18,14,14,18,14,14,19,22,22,22,22,16,24,26,28,26,28,29,
      31,34,23,36,38,43,63,65,72,56,56,81,90,90,98,98,98,117,117,117,128,117,117,123,123,117,133,129,142,145,150,157,
      157,157,157,170,170,175,175,176,185,185,189,187,191,187,189,189,191,191,191,191,189,189,179,176,175,166,167,161,146,157,146,142,
      142,142,131,123,123,98,117,110,98,98,73,73,90,90,98,104,98,103,90,90,90,90,81,81,81,77,77,77,68,65,56,59,
      56,59,51,51,51,51,43,51,51,57,51,51,56,65,77,77,77,92,81,81,92,90,108,110,117,122,117,123,110,117,123,129,
      123,140,129,125,129,108,90,81,81,97,89,91,89,72,62,43,43,43,43,43,43,43,57,57,54,43,43,54,54,43,51,54,
      51,51,62,62,63,65,75,75,97,88,98,98,98,110,117,123,123,133,123,123,142,142,150,161,158,161,167,162,157,167,173,170,
      167,170,170,175,170,170,166,167,173,167,173,173,170,167,161,170,170,175,166,166,170,170,166,170,167,167,167,150,150,150,133,140,
      134,128,110,104,81,81,87,86,68,59,51,51,38,43,46,34,31,29,34,31,23,29,34,34,34,34,45,34,38,38,38,52,
      43,43,54,57,51,53,43,57,63,63,68,77,77,81,92,103,104,98,90,98,98,101,120,119,104,119,119,122,119,122,119,120,
      120,111,119,119,116,119,103,109,100,95,88,92,97,81,77,75,87,87,65,63,57,59,65,59,65,59,72,72,75,91,97,92,
      77,92,90,95,81,103,104,104,121,129,127,121,110,104,101,103,104,101,103,122,110,104,119,125,125,128,128,128,134,128,125,125,
      138,128,129,140,143,133,133,129,133,133,127,129,127,121,121,130,125,125,110,104,101,104,103,90,95,101,81,90,90,90,98,103,
      103,103,103,103,90,98,98,117,133,142,133,133,142,150,142,142,142,142,142,145,150,145,143,143,147,143,133,143,133,145,145,145,
      150,145,145,145,142,146,161,162,167,161,157,158,167,173,175,177,179,185,189,189,191,194,194,197,197,194,194,189,189,189,189,185,
      185,185,179,179,179,177,175,170,170,173,157,157,157,142,133,133,133,133,123,110,122,125,113,119,110,120,108,110,122,110,125,119,
      108,119,119,120,119,104,100,103,91,89,75,86,89,89,63,62,57,51,63,63,63,78,66,63,57,57,46,52,46,45,44,44,
      44,29,29,35,28,35,35,24,24,30,20,20,20,22,20,19,20,17,19,19,17,17,17,15,18,15,18,15,13,8,8,8,
      3,8,8,8,15,8,8,8,8,6,6,7,7,10,7,7,8,8,8,11,15,8,13,8,13,13,15,14,15,18,14,14,
      14,16,22,19,16,20,19,30,22,22,16,28,31,28,29,31,31,36,43,57,51,63,65,65,56,75,81,88,104,108,108,110,
      90,98,98,98,117,117,117,117,117,117,129,123,142,146,150,157,150,157,162,170,175,176,176,181,185,181,181,181,185,189,189,185,
      181,185,181,179,176,175,175,162,146,157,146,146,142,142,127,123,123,117,110,110,108,98,90,81,90,90,77,90,90,81,81,81,
      81,77,75,56,68,61,65,56,51,51,59,53,51,57,43,43,51,43,43,43,43,43,51,51,59,51,62,56,56,75,75,75,
      75,81,81,88,98,103,104,108,108,117,117,117,128,123,128,117,110,125,125,111,100,97,81,97,91,72,65,63,51,62,43,52,
      43,52,52,52,43,52,43,43,52,43,38,43,43,43,53,43,53,54,63,65,84,80,90,88,103,103,90,90,100,103,108,98,
      108,123,133,133,145,142,156,158,150,161,161,157,161,162,167,162,157,157,161,161,157,157,158,158,161,157,161,161,161,158,162,161,
      161,161,161,161,161,167,161,157,150,146,143,143,129,110,121,104,101,81,81,77,77,65,62,51,59,57,38,38,31,34,31,31,
      23,23,29,31,31,31,29,34,44,34,31,34,36,38,43,38,43,38,43,38,43,53,59,51,59,68,65,81,81,77,77,65,
      75,87,77,77,92,81,97,103,103,97,103,101,111,109,101,103,100,103,103,95,77,87,77,81,97,81,77,65,65,68,65,65,
      65,65,63,72,65,75,75,75,75,75,56,81,92,81,90,95,101,101,104,121,110,121,125,125,111,95,90,90,101,104,101,101,
      104,104,104,104,110,104,104,125,125,125,110,122,110,103,103,119,116,110,108,108,110,104,101,104,108,120,113,119,104,104,101,90,
      100,90,95,81,81,88,73,73,81,77,100,95,100,103,103,90,108,104,110,128,117,117,117,133,145,133,129,133,143,133,142,133,
      133,128,128,125,117,125,125,117,133,133,133,133,142,142,133,145,150,158,161,157,157,157,161,162,170,173,175,176,179,185,185,185,
      189,191,191,191,191,185,181,185,185,185,185,179,175,175,177,175,175,170,167,161,161,157,150,150,133,133,123,123,129,123,110,120,
      125,110,104,104,119,117,125,125,122,108,108,119,119,108,110,108,104,104,103,103,91,80,91,86,65,63,51,43,53,53,53,53,
      54,53,46,60,52,45,44,31,40,31,39,39,29,28,28,16,22,28,30,30,30,22,22,19,18,18,19,17,17,17,14,15,
      17,17,15,18,15,15,11,11,8,8,8,8,6,8,8,7,15,7,7,8,7,6,6,7,6,6,6,5,5,5,7,8,
      11,11,11,15,13,15,13,18,14,15,18,13,18,14,17,18,18,19,14,19,18,14,16,24,24,24,28,29,23,23,34,38,
      43,43,62,59,51,63,51,63,75,81,81,90,103,81,88,90,98,108,98,90,104,108,108,117,123,123,129,142,150,150,157,161,
      162,167,162,170,170,179,179,176,176,176,176,179,185,176,179,176,179,176,170,170,162,157,157,142,150,131,133,143,117,98,110,108,
      98,90,90,90,77,81,77,77,68,65,61,65,65,51,51,57,51,51,59,53,53,43,53,53,51,53,38,43,43,43,43,43,
      43,38,38,53,38,43,52,51,51,57,57,72,59,59,59,72,65,72,91,100,103,101,98,110,117,122,117,108,110,110,110,104,
      101,103,103,97,97,97,91,72,56,59,54,54,53,52,38,38,36,36,36,34,34,34,38,34,44,38,34,34,45,38,54,54,
      57,75,75,75,75,75,72,72,56,75,56,88,81,100,98,117,117,123,128,133,142,131,133,142,146,150,150,146,146,142,142,150,
      157,150,150,150,150,150,153,150,150,150,153,150,150,145,150,157,158,150,158,157,157,150,142,133,123,127,129,129,122,98,90,81,
      68,75,76,54,43,46,38,38,34,31,39,31,29,29,29,28,35,28,29,29,26,29,40,36,31,36,23,31,34,23,38,36,
      36,34,38,45,52,51,48,53,59,62,51,51,63,61,56,65,65,65,77,92,92,77,92,81,87,91,92,87,91,97,95,86,
      89,87,77,77,86,65,59,63,63,51,61,78,63,63,78,65,65,87,56,75,56,65,91,91,91,81,81,101,90,104,121,110,
      104,120,110,111,92,92,95,77,77,81,77,95,90,90,101,111,108,103,104,120,104,90,97,90,90,81,97,92,81,81,75,81,
      77,89,92,81,100,101,101,100,100,100,77,81,77,77,75,75,75,75,75,65,59,65,75,80,72,97,97,100,104,104,110,117,
      98,123,127,133,129,125,129,123,117,110,110,98,104,101,104,104,119,110,104,110,121,134,128,128,128,133,129,145,150,150,150,150,
      150,161,167,162,170,170,173,179,185,179,189,189,185,185,185,185,185,179,179,186,175,175,177,175,173,167,170,170,167,164,158,150,
      156,142,142,143,133,133,120,125,104,110,104,101,104,101,88,103,104,120,120,116,119,111,104,110,110,120,120,120,119,101,100,97,
      97,97,80,72,57,54,54,52,52,52,52,50,52,43,45,45,40,29,31,29,35,28,28,28,27,30,24,20,24,20,19,20,
      30,17,18,19,17,17,17,14,15,15,15,13,15,14,13,11,15,15,15,8,6,6,6,6,6,8,8,6,8,6,6,6,
      6,3,6,6,6,6,6,6,10,6,7,8,8,8,11,15,15,15,17,11,14,15,13,13,15,13,13,13,13,14,14,14,
      18,14,14,14,22,24,16,24,26,29,29,31,34,34,43,51,51,51,51,51,51,57,65,72,77,77,81,81,81,81,101,88,
      81,88,90,90,98,110,117,117,129,133,142,142,142,157,157,157,157,157,166,175,170,170,175,176,172,170,176,179,175,170,170,167,
      161,157,158,157,150,150,150,142,142,123,110,98,98,90,81,77,56,77,77,65,68,63,51,59,51,43,43,43,53,43,43,43,
      43,48,46,46,38,38,38,34,48,52,38,54,38,34,46,38,38,45,36,38,43,43,54,51,43,43,43,53,57,57,62,72,
      65,72,77,81,90,100,104,104,108,98,98,90,103,103,100,97,97,97,81,63,63,63,57,53,54,43,38,38,36,29,31,31,
      31,34,34,34,34,34,36,36,36,38,38,38,38,51,54,54,51,52,43,62,51,62,56,56,72,75,97,100,103,116,108,117,
      125,117,117,117,110,117,123,142,123,131,142,142,133,142,142,133,123,133,129,133,129,121,128,129,123,123,143,150,141,133,141,150,
      150,145,145,141,143,129,117,120,104,98,101,77,63,65,63,57,54,52,50,38,45,39,29,31,31,29,28,28,26,16,28,28,
      24,26,26,35,29,23,29,31,23,31,31,31,29,34,31,31,34,23,34,45,46,38,52,38,38,53,53,51,57,59,51,61,
      57,59,78,65,72,84,76,62,63,65,65,65,86,65,65,65,54,54,43,54,53,43,51,53,53,57,62,63,68,65,63,63,
      65,84,91,75,81,81,97,103,101,101,104,104,110,104,90,77,77,81,77,75,75,68,75,81,81,81,90,101,100,81,90,75,
      65,68,65,65,75,75,86,65,65,65,59,65,72,65,63,65,68,65,68,68,75,65,65,56,65,65,51,56,65,63,63,63,
      63,65,56,56,80,88,97,100,104,110,104,98,110,110,125,117,104,119,110,101,101,90,77,90,90,101,90,113,104,98,98,104,
      104,108,122,122,128,128,133,142,133,142,141,150,158,161,162,161,157,170,175,175,179,185,179,179,179,179,179,179,175,170,173,173,
      170,170,173,170,161,158,161,164,153,145,145,145,142,133,123,117,125,122,122,110,104,103,101,101,90,81,88,103,108,108,104,104,
      110,119,120,110,108,104,104,104,97,87,91,91,105,86,56,62,52,54,54,52,50,36,36,36,44,44,40,39,35,29,29,29,
      26,24,24,20,24,22,19,17,20,30,19,17,17,19,17,17,15,14,15,15,15,13,13,13,11,11,11,8,11,10,10,10,
      6,6,6,6,6,6,6,6,6,6,6,6,7,6,6,6,6,6,6,6,6,6,7,8,8,11,15,15,15,15,15,15,
      13,13,13,13,11,13,5,13,13,13,13,13,13,14,14,14,18,14,16,22,16,24,26,26,23,26,23,36,23,38,52,43,
      43,57,53,51,63,65,72,72,77,91,75,80,91,81,81,81,88,90,98,98,104,110,125,110,123,131,142,142,142,133,142,146,
      161,161,161,167,170,170,162,170,170,162,167,167,161,161,157,150,150,146,145,145,133,123,117,110,104,90,81,75,75,77,68,63,
      65,63,51,51,43,43,53,38,48,38,34,38,38,38,38,45,34,38,38,34,38,46,45,50,36,34,34,31,23,31,31,34,
      34,36,38,45,38,38,43,50,52,43,43,52,54,51,51,63,72,86,56,81,90,88,88,90,88,100,97,97,97,89,89,62,
      62,63,54,53,46,50,50,45,38,31,31,29,34,31,31,31,31,29,39,29,36,31,36,36,31,31,36,36,45,36,43,43,
      38,43,43,54,57,62,62,65,80,97,89,80,81,103,103,103,81,88,98,117,98,110,123,123,123,117,123,129,117,117,110,110,
      110,119,108,104,108,110,110,125,127,125,117,143,142,142,133,128,128,123,117,98,73,104,90,80,75,72,63,54,57,54,43,38,
      38,31,31,31,27,28,28,24,16,24,16,24,22,20,20,20,24,16,29,23,29,29,29,29,29,23,28,28,31,28,28,23,
      31,44,31,31,34,36,45,38,38,43,38,52,54,54,54,52,54,54,43,54,54,74,62,57,57,53,52,52,38,45,43,45,
      40,45,52,52,52,54,54,62,59,53,43,59,63,72,56,72,86,80,92,77,77,92,101,101,100,81,88,88,81,72,65,77,
      56,79,77,77,56,77,75,72,72,86,72,66,54,43,52,54,53,54,43,57,43,53,53,43,53,43,43,57,57,51,57,63,
      57,43,43,54,51,51,53,57,62,57,54,57,62,63,72,72,81,92,75,97,109,100,101,90,90,101,101,100,100,101,95,81,
      92,77,77,81,95,81,101,103,101,100,88,103,104,104,119,122,128,133,145,151,143,142,145,150,157,157,150,156,161,167,167,170,
      170,170,175,170,175,175,173,173,170,167,168,168,161,158,158,156,153,153,156,150,142,133,143,133,133,128,108,110,104,103,104,98,
      104,101,90,90,90,101,104,108,104,104,90,111,111,108,111,103,103,100,100,87,86,72,75,89,63,51,62,52,52,58,44,36,
      40,35,29,31,37,37,28,28,26,26,24,22,20,20,20,20,19,17,19,17,17,18,18,15,17,17,15,15,15,13,13,11,
      8,15,11,8,8,11,10,15,11,7,5,8,6,6,6,6,6,6,6,6,6,6,6,6,6,6,6,3,6,3,3,6,
      6,6,6,5,5,5,8,15,11,13,13,11,15,11,11,11,15,11,8,8,11,15,11,11,13,13,14,14,13,14,13,14,
      14,19,22,16,20,16,24,28,29,28,31,36,38,46,45,53,43,43,51,57,57,51,56,65,84,75,65,56,56,73,90,101,
      90,90,90,98,98,98,117,117,133,133,131,131,133,150,150,146,145,142,150,150,157,157,157,158,158,150,146,150,150,146,133,129,
      133,123,98,98,103,81,73,81,77,56,56,63,63,51,54,54,57,43,43,38,38,38,38,34,38,46,43,38,36,38,38,34,
      34,34,34,31,31,23,31,29,26,26,26,35,29,29,29,39,31,31,31,31,36,45,45,45,44,38,38,52,54,76,75,65,
      56,63,72,89,91,75,86,86,91,91,65,63,63,57,54,43,38,36,50,34,31,31,36,23,29,31,28,31,29,26,26,24,
      28,26,28,31,29,23,23,23,23,34,36,23,36,36,36,36,38,38,43,54,51,62,63,63,80,75,89,72,72,75,75,81,
      90,98,110,98,90,98,104,103,110,104,104,101,101,101,90,101,103,101,90,101,104,101,101,108,104,110,110,104,104,108,108,98,
      90,101,90,77,92,81,75,76,63,43,38,38,38,29,29,28,24,16,24,24,22,22,16,16,19,19,17,14,20,24,16,16,
      24,16,24,26,24,16,23,22,24,16,24,26,26,29,29,31,23,34,45,34,38,34,38,34,34,45,38,38,38,38,43,50,
      50,45,50,46,38,36,44,36,34,34,36,39,40,38,36,38,46,45,52,54,52,58,53,53,43,53,54,57,59,59,59,65,
      84,91,77,68,77,80,91,81,75,65,75,75,56,51,59,51,51,59,59,43,43,53,53,52,45,38,34,38,36,38,45,44,
      45,43,38,44,39,45,36,38,46,48,43,53,43,38,38,38,38,38,46,53,43,52,52,53,57,56,56,56,72,56,75,81,
      81,81,81,73,56,65,75,77,87,75,65,72,68,68,77,75,75,81,81,81,91,77,81,90,98,104,110,122,125,129,133,123,
      123,142,150,150,157,157,157,161,167,162,167,170,170,167,161,167,161,161,167,158,150,158,158,153,150,153,159,151,140,143,129,129,
      129,127,125,110,110,98,101,101,90,98,101,101,90,90,77,73,101,104,103,100,81,90,103,111,100,100,95,100,90,91,68,63,
      63,63,78,62,54,52,52,38,44,44,31,31,35,30,30,24,24,24,30,22,24,22,19,30,19,30,19,17,14,17,18,14,
      14,18,15,14,13,13,13,15,15,13,11,8,8,8,5,8,7,8,8,8,8,8,6,6,6,3,6,3
   };

   return ArrayCopy(BannerBytes,indexedBanner)==ArraySize(indexedBanner);
}
