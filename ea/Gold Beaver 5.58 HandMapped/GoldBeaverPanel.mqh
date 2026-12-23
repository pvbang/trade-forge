#include <Canvas\Canvas.mqh>
#include "GoldBeaverCardData.mqh"
#include "GoldBeaverRank.mqh"
#resource "assets\\gb_logo.bmp"

const string panelProtectionNames[]={"Off","Smooth","De-Overlap","Max","Smooth + Guard","Max + Guard","Auto"};
CCanvas panelCanvas,rankCanvas;
ulong g_panelPaintTime=0;
bool panelFold=false,panelFit=false,panelRank=false;
int panelMenu=0,panelTheme=-1,panelX=14,panelY=26,rankX=0,rankY=14,panelCurve=-1;
int rankDays=14,rankSort=3,rankProtection=6;
bool rankDescending=true,rankLive=true;
double panelScale=1.0,rankScale=1.0;
uint logoPixels[],logoW=0,logoH=0;
uint panelBg,panelBox,panelText,panelMute,panelAccent,panelGood,panelBad,panelLine;
struct PanelHit {int x,y,w,h,id,arg;bool rank;};
PanelHit panelHits[];
enum PanelCommand {FOLD=1,PREVIOUS,NEXT,PRESETS,PROTECTIONS,PICK,PROTECT,RANK,FIT,THEME,HELP,PERIOD,LIVE,CLOSED,SORT,USE,CURVE,CALC,RANK_PROTECT,RANK_PICK};
bool PanelEnabled(){return InpShowPanel && (!MQLInfoInteger(MQL_TESTER) || MQLInfoInteger(MQL_VISUAL_MODE));}
int PX(double x,bool rank){return (int)MathRound(x*(rank?rankScale:panelScale));}
string PanelName(int mode){return mode==0?"V2-Legacy":mode==1?"HiWR-V2":mode==4?"V3-Triple-V2":mode==5?"HiWR-V3":mode==11?"V3-A-Dual":activeStrategy.GetModeName(mode);}
string PanelRisk(int mode){if(mode==1 || mode==5 || mode==14)return "CONS";if(mode==4 || mode==11 || mode==31 || mode==32 || mode==33 || mode==36 || mode==37 || mode==38)return "AGG";return "BAL";}
uint Solid(color col){return ColorToARGB(col,255);}
void GetThemeColors(int theme,color &bg,color &hdr,color &line,color &txt,color &accent,color &muted)
{
   const color palette[10][6]={
      {0x1c0c08, 0x2e1710, 0x683e2e, 0xfcece2, 0xecd656, 0xc4a492},
      {0x10120b, 0x1a1d14, 0x39422f, 0xecf2e6, 0x8ac94e, 0xa2ac93},
      {0x1a0d1a, 0x281528, 0x56325c, 0xf0e8fa, 0x80a8ff, 0xbea6c6},
      {0x0f0f0f, 0x191919, 0x383838, 0xededed, 0xe0e0e0, 0x9a9a9a},
      {0x081012, 0x0f1a1e, 0x223c46, 0xddeff5, 0x3ca1d4, 0x81a7b4},
      {0x0f0e16, 0x191724, 0x34314d, 0xe8ecf7, 0x457aff, 0x959ab3},
      {0x180e0a, 0x281a13, 0x5f4433, 0xfcf0e8, 0xff9e40, 0xc2a996},
      {0x180d10, 0x26161a, 0x55333d, 0xf8e9ee, 0xfa8ba7, 0xc09ea7},
      {0x16110e, 0x221b17, 0x4a3c33, 0xf2ebe6, 0xc9b05e, 0xb3a194},
      {0xeaf1f4, 0xf8fdff, 0xc2d2d9, 0x1d2326, 0x3c5fb4, 0x5a676e}
   };
   int t=MathMax(0,MathMin(9,theme-2));bg=palette[t][0];hdr=palette[t][1];line=palette[t][2];txt=palette[t][3];accent=palette[t][4];muted=palette[t][5];
}
#include "GoldBeaverChartTheme.mqh"
void PanelPalette(){
 if(panelTheme<0) panelTheme=InpChartTheme;
 panelBg=0xee0c0c0f;panelBox=0xff16161a;panelText=0xffeeeae5;panelMute=0xff9d968c;
 panelGood=0xff5dbb94;panelBad=0xffec6666;panelAccent=0xffd77757;panelLine=0xff232324;
 if(panelTheme>1){
   color bg,hdr,border,txt,accent,muted;
   GetThemeColors(panelTheme,bg,hdr,border,txt,accent,muted);
   panelBg=ColorToARGB(bg,248);panelBox=Solid(hdr);panelText=Solid(txt);panelAccent=Solid(accent);panelMute=Solid(muted);panelLine=Solid(border);
 }
}
bool Surface(CCanvas &c,string name,int x,int y,int w,int h,int z){
 if(ObjectFind(0,name)<0){
    c.Destroy();
    if(!c.CreateBitmapLabel(0,0,name,x,y,w,h,COLOR_FORMAT_ARGB_NORMALIZE))return false;
    ObjectSetInteger(0,name,OBJPROP_ZORDER,z);ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false);
    ObjectSetInteger(0,name,OBJPROP_HIDDEN,true);ObjectSetString(0,name,OBJPROP_TOOLTIP,"\n");
 }else if((c.Width()!=w || c.Height()!=h) && !c.Resize(w,h))return false;
 ObjectSetInteger(0,name,OBJPROP_XDISTANCE,x);ObjectSetInteger(0,name,OBJPROP_YDISTANCE,y);
 c.Erase(0);return true;
}
void Box(CCanvas &c,bool rank,int x,int y,int w,int h,uint col,int radius=8){
 int x0=PX(x,rank),y0=PX(y,rank),x1=PX(x+w,rank)-1,y1=PX(y+h,rank)-1;
 int r=MathMin(PX(radius,rank),MathMin((x1-x0)/2,(y1-y0)/2));
 if(r<=0){c.FillRectangle(x0,y0,x1,y1,col);return;}
 c.FillRectangle(x0+r,y0,x1-r,y1,col);c.FillRectangle(x0,y0+r,x1,y1-r,col);
 c.FillCircle(x0+r,y0+r,r,col);c.FillCircle(x1-r,y0+r,r,col);
 c.FillCircle(x0+r,y1-r,r,col);c.FillCircle(x1-r,y1-r,r,col);
}
void Label(CCanvas &c,bool rank,int x,int y,string value,int size,uint col,bool bold=false){
 c.FontSet(bold?"Segoe UI Semibold":"Segoe UI",MathMax(6,PX(size*(rank?1.22:1.35),rank)));
 c.TextOut(PX(x,rank),PX(y,rank),value,col);
}
void Hit(bool rank,int x,int y,int w,int h,int id,int arg=0){
 int n=ArraySize(panelHits);if(ArrayResize(panelHits,n+1,80)!=n+1)return;
 panelHits[n].rank=rank;panelHits[n].x=x;panelHits[n].y=y;panelHits[n].w=w;panelHits[n].h=h;panelHits[n].id=id;panelHits[n].arg=arg;
}
void Button(CCanvas &c,bool rank,int x,int y,int w,int h,string label,int cmd,int arg=0,bool active=false){
 uint bg=active?panelAccent:panelBox;Box(c,rank,x,y,w,h,bg,h/2);
 c.FontSet("Segoe UI Semibold",PX(rank?16:20,rank));
 c.TextOut(PX(x+w/2,rank),PX(y+h/2,rank),label,active?0xff101012:panelText,TA_CENTER|TA_VCENTER);
 Hit(rank,x,y,w,h,cmd,arg);
}
void DrawLogo(){
 if(logoW==0 && !ResourceReadImage("::assets\\gb_logo.bmp",logoPixels,logoW,logoH))return;
 int size=PX(64,false);panelCanvas.FillCircle(PX(56,false),PX(52,false),size/2+PX(3,false),panelAccent);
 for(int y=0;y<size;y++)for(int x=0;x<size;x++){
    int dx=2*x-size,dy=2*y-size;if(dx*dx+dy*dy>=size*size)continue;
    panelCanvas.PixelSet(PX(24,false)+x,PX(20,false)+y,0xff000000|logoPixels[(int)(y*logoH/size)*logoW+(int)(x*logoW/size)]);
 }
}
void Today(int &count,double &pnl){
 count=0;pnl=0;datetime t=TimeCurrent();
 if(!HistorySelect(t-t%86400,t))return;
 for(int i=0;i<HistoryDealsTotal();i++){
    ulong deal=HistoryDealGetTicket(i);
    if(HistoryDealGetString(deal,DEAL_SYMBOL)!=_Symbol)continue;
    long magic=HistoryDealGetInteger(deal,DEAL_MAGIC);
    if(magic<activeStrategy.g_magicMin || magic>activeStrategy.g_magicMax)continue;
    long entry=HistoryDealGetInteger(deal,DEAL_ENTRY);
    if(entry==DEAL_ENTRY_OUT || entry==DEAL_ENTRY_OUT_BY)count++;
    pnl+=HistoryDealGetDouble(deal,DEAL_PROFIT)+HistoryDealGetDouble(deal,DEAL_SWAP)+HistoryDealGetDouble(deal,DEAL_COMMISSION);
 }
}
void DrawMain(){
 int mode=activeStrategy.g_activeMode,prot=activeStrategy.g_panelProtection<0?MathMax(0,MathMin(6,InpSmoothing)):activeStrategy.g_panelProtection;
 Box(panelCanvas,false,0,0,625,panelFold?90:520,panelLine,16);
 Box(panelCanvas,false,2,2,621,panelFold?86:516,panelBg,15);
 DrawLogo();Label(panelCanvas,false,104,22,"GOLD BEAVER",27,panelText,true);
 Label(panelCanvas,false,105,53,StringFormat("v5.58    %s    lot %s    magic %d",_Symbol,DoubleToString(InpUseFixedLot?InpFixedLot:Inp_Lot_Percent,InpUseFixedLot?2:1),InpBaseMagic),13,panelMute);
 bool active=activeStrategy.g_propStopReason==0 && MQLInfoInteger(MQL_TRADE_ALLOWED) && TerminalInfoInteger(TERMINAL_TRADE_ALLOWED);
 Box(panelCanvas,false,428,25,119,34,active?0xff192b27:panelBox,17);
 Label(panelCanvas,false,440,32,active?"\x25CF  TRADING":activeStrategy.g_propStopReason?"PROP STOP":"STANDING BY",13,active?panelGood:panelMute,true);
 Button(panelCanvas,false,557,22,42,40,panelFold?"+":"-",FOLD);
 if(panelFold)return;
 for(int i=0;i<3;i++){int y=i==0?114:i==1?260:410;panelCanvas.Line(PX(i==2?29:165,false),PX(y,false),PX(596,false),PX(y,false),panelLine);}
 Label(panelCanvas,false,29,103,"RUNNING PRESET",12,panelMute,true);
 Box(panelCanvas,false,29,128,367,55,panelBox);Box(panelCanvas,false,407,128,187,55,panelBox);
 panelCanvas.FillCircle(PX(49,false),PX(156,false),PX(5,false),panelAccent);
 Label(panelCanvas,false,64,137,PanelName(mode),24,0xffffcf28,true);
 Box(panelCanvas,false,286,142,62,24,0xff392124,12);
 Label(panelCanvas,false,302,144,PanelRisk(mode),11,panelAccent,true);Label(panelCanvas,false,372,145,"v",13,panelMute);
 Label(panelCanvas,false,421,134,"PROTECTION",11,panelMute,true);
 Label(panelCanvas,false,421,151,prot==6?"Auto: "+panelProtectionNames[activeStrategy.g_effSmooth]:panelProtectionNames[prot],17,panelAccent,true);
 Hit(false,29,128,367,55,PRESETS);Hit(false,407,128,187,55,PROTECTIONS);
 int pos=0;for(int i=0;i<PositionsTotal();i++){if(PositionGetTicket(i)>0 && PositionGetString(POSITION_SYMBOL)==_Symbol && PositionGetInteger(POSITION_MAGIC)>=activeStrategy.g_magicMin && PositionGetInteger(POSITION_MAGIC)<=activeStrategy.g_magicMax)pos++;}
 string headings[]={"WIN RATE","PROFIT FACTOR","GREEN MONTHS","POSITIONS"};
 string values[]={StringFormat("%.0f%%",PanelWin[mode]),DoubleToString(PanelPF[mode],2),StringFormat("%.0f%%",PanelMonths[mode]),IntegerToString(pos)+" open"};
 for(int i=0;i<4;i++){int x=31+i*141;Label(panelCanvas,false,x,194,headings[i],11,panelMute,true);Label(panelCanvas,false,x,211,values[i],19,panelText,true);}
 Label(panelCanvas,false,29,250,"BEST PERFORMERS",12,panelMute,true);
 for(int i=0;i<3;i++){
    int days=i==0?14:i==1?30:90,x=29+i*191;Box(panelCanvas,false,x,270,181,95,panelBox);
    Label(panelCanvas,false,x+12,279,StringFormat("LAST %d DAYS",days),11,panelMute,true);
    int best=BestRank(days,rankProtection,rankLive);
    if(best>=0){
       Label(panelCanvas,false,x+12,299,PanelName(best),17,panelText,true);
       Label(panelCanvas,false,x+12,321,StringFormat("%+.0f pips",RankNet(best,days,rankProtection,rankLive)),19,panelGood,true);
       Hit(false,x,270,181,95,USE,best);
    }else Label(panelCanvas,false,x+12,305,RankStatus(days,rankProtection),14,panelMute);
 }
 int closed;double pnl;Today(closed,pnl);
 Label(panelCanvas,false,29,377,"TODAY",12,panelMute,true);
 Label(panelCanvas,false,108,377,closed?StringFormat("%d trades closed    %+.2f %s",closed,pnl,AccountInfoString(ACCOUNT_CURRENCY)):"no trade closed yet - levels are being watched",14,panelText);
 Button(panelCanvas,false,29,422,43,43,"<",PREVIOUS);Button(panelCanvas,false,80,422,43,43,">",NEXT);
 Button(panelCanvas,false,132,422,222,43,"STRATEGY RANK",RANK,0,true);
 Button(panelCanvas,false,364,422,50,43,"FIT",FIT);Button(panelCanvas,false,422,422,43,43,"T",THEME);
 Button(panelCanvas,false,472,422,43,43,"?",HELP);Button(panelCanvas,false,522,422,43,43,"-",FOLD);
 Label(panelCanvas,false,29,483,"\x25CF  LIVE",13,panelGood,true);
 Label(panelCanvas,false,95,483,TerminalInfoInteger(TERMINAL_NOTIFICATIONS_ENABLED)?"\x25CF  PUSH LIVE":"\x25CF  PUSH OFF",13,panelMute,true);
 Label(panelCanvas,false,432,483,"stats: MT5 back-test 2020-2026",11,panelMute);
 if(panelMenu==PRESETS || panelMenu==PROTECTIONS){
    bool modes=panelMenu==PRESETS;int n=modes?ArraySize(panelModes):7;
    Box(panelCanvas,false,26,122,571,modes?333:137,panelBox);Hit(false,26,122,571,modes?333:137,panelMenu);
    for(int i=0;i<n;i++){int x=32+(i%2)*280,y=128+(i/2)*32;int val=modes?panelModes[i]:i;
       Button(panelCanvas,false,x,y,271,29,modes?PanelName(val):panelProtectionNames[val],modes?PICK:PROTECT,val,modes?mode==val:prot==val);}
 }else if(panelMenu==HELP){
    Box(panelCanvas,false,27,124,570,257,panelBox);Label(panelCanvas,false,46,149,"HOW IT WORKS",24,panelAccent,true);
    Label(panelCanvas,false,46,204,"Preset selects the strategy. Protection changes its exit rules.",17,panelText);
    Label(panelCanvas,false,46,238,"Strategy Rank compares historical trades over each window.",17,panelText);
    Label(panelCanvas,false,46,272,"Select an equity curve to inspect the running result in pips.",17,panelText);
    Button(panelCanvas,false,46,321,124,32,"Close",HELP);
 }
}
#include "GoldBeaverRankView.mqh"
void UpdatePanel(){
 if(!PanelEnabled())return;
 g_panelPaintTime=GetTickCount64();QueueRank();PanelPalette();ChartTheme();ArrayResize(panelHits,0);
 int cw=(int)ChartGetInteger(0,CHART_WIDTH_IN_PIXELS),ch=(int)ChartGetInteger(0,CHART_HEIGHT_IN_PIXELS);
 double dpi=MathMax(0.6,(double)TerminalInfoInteger(TERMINAL_SCREEN_DPI)/120.0);
 panelScale=panelFit?MathMax(0.28,MathMin(dpi,MathMin((cw-18.0)/625,(ch-34.0)/520))):dpi;
 rankScale=MathMax(.28,MathMin(dpi,MathMin((cw-16.0)/792,(ch-24.0)/794)));
 rankX=MathMax(4,cw-PX(792,true)-PX(77,true));rankY=14;
 if(Surface(panelCanvas,"GBPanelUI",panelX,panelY,PX(625,false),PX(panelFold?90:520,false),100))DrawMain();
 panelCanvas.Update(false);
 if(panelRank){if(Surface(rankCanvas,"GBEA_rankcv",rankX,rankY,PX(792,true),PX(794,true),110)){DrawRank();rankCanvas.Update(false);}}
 else if(ObjectFind(0,"GBEA_rankcv")>=0)rankCanvas.Destroy();
 DrawEquity();ChartRedraw();
}
void DestroyPanel(){ReleaseTheme();equityCanvas.Destroy();panelCanvas.Destroy();rankCanvas.Destroy();ReleaseRank();}
