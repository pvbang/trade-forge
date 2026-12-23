CCanvas equityCanvas;
int equityX=0,equityY=0;
bool eqVisible=false;
double RankKey(int index)
{
   RankRow r=results[rankProtection][index][WindowIndex(rankDays)][(int)rankLive];
   switch(rankSort){case 1:return r.count;case 2:return r.count?100.0*r.wins/r.count:0;case 4:return -r.dip;}
   return r.net;
}
bool ComesFirst(int a,int b)
{
   bool readyA=rankStamp[rankProtection][a]!=0,readyB=rankStamp[rankProtection][b]!=0;
   if(readyA!=readyB)return readyA;
   if(rankSort==0){int n=StringCompare(PanelName(panelModes[a]),PanelName(panelModes[b]));return rankDescending?n>0:n<0;}
   double x=RankKey(a),y=RankKey(b);return x!=y && (rankDescending?x>y:x<y);
}
void PlotCurve(CCanvas &c,const RankRow &r,int x,int y,int w,int h,bool grid)
{
   double lo=0,hi=0;
   for(int k=0;k<=60;k++){lo=MathMin(lo,r.curve[k]);hi=MathMax(hi,r.curve[k]);}
   if(hi==lo){lo-=1;hi+=1;}
   if(grid)for(int k=0;k<5;k++)c.Line(PX(x,true),PX(y+k*h/4,true),PX(x+w,true),PX(y+k*h/4,true),panelLine);
   int prevX=PX(x,true),prevY=PX(y+h*hi/(hi-lo),true);
   for(int k=1;k<=60;k++){int xx=PX(x+w*k/60.0,true),yy=PX(y+h*(hi-r.curve[k])/(hi-lo),true);c.Line(prevX,prevY,xx,yy,r.net>=0?panelGood:panelBad);prevX=xx;prevY=yy;}
}
void DrawRankRow(int idx,int place,int y)
{
   int mode=panelModes[idx],w=WindowIndex(rankDays);bool active=mode==activeStrategy.g_activeMode,ready=rankStamp[rankProtection][idx]>0;
   RankRow r=results[rankProtection][idx][w][(int)rankLive];
   if(active || (place%2==0))Box(rankCanvas,true,10,y-2,771,27,active?0xff33231f:panelBox,8);
   Label(rankCanvas,true,18,y+2,place>0?IntegerToString(place):"+",13,panelMute,true);
   Label(rankCanvas,true,52,y+2,PanelName(mode),15,active||mode>=31?0xfff6cc42:panelText,active);
   if(ready){
      Label(rankCanvas,true,303,y+2,IntegerToString(r.count),13,panelText);
      Label(rankCanvas,true,362,y+2,r.count?StringFormat("%.0f%%",100.0*r.wins/r.count):"0%",13,panelText);
      Label(rankCanvas,true,428,y,StringFormat("%+.0f",r.net),17,r.net>=0?panelGood:panelBad,true);
      Label(rankCanvas,true,515,y+2,StringFormat("%.0f",-r.dip),13,panelMute);
      PlotCurve(rankCanvas,r,568,y+2,88,18,false);
      Hit(true,560,y-2,100,27,CURVE,mode);Hit(true,50,y-2,234,27,CURVE,mode);
   }else Label(rankCanvas,true,300,y+2,"Pending",13,panelMute);
   string risk=PanelRisk(mode);
   Box(rankCanvas,true,664,y,50,19,risk=="AGG"?0xff3b2021:risk=="CONS"?0xff20332c:0xff413223,9);
   Label(rankCanvas,true,675,y+1,risk,11,risk=="AGG"?panelBad:risk=="CONS"?panelGood:0xffe0b553,true);
   if(active)Label(rankCanvas,true,750,y+1,"LIVE",13,panelAccent,true);
   else Button(rankCanvas,true,722,y-1,55,22,"USE",USE,mode);
}
void DrawRank()
{
   Box(rankCanvas,true,0,0,792,794,panelBg,13);
   Label(rankCanvas,true,17,14,"STRATEGY RANK",24,panelText,true);
   Button(rankCanvas,true,232,16,57,28,"LIVE",LIVE,1,rankLive);
   Button(rankCanvas,true,293,16,67,28,"TESTER",LIVE,0,!rankLive);
   Button(rankCanvas,true,365,16,159,28,allProtections?"CALCULATING":"CALCULATE ALL",CALC);
   for(int i=0;i<4;i++)Button(rankCanvas,true,535+i*48,16,44,28,IntegerToString(rankWindows[i])+"d",PERIOD,rankWindows[i],rankDays==rankWindows[i]);
   Button(rankCanvas,true,744,16,36,28,"X",CLOSED);
   Label(rankCanvas,true,18,47,StringFormat("last %d days   %s   %s protection   %s",rankDays,_Symbol,panelProtectionNames[rankProtection],rankLive?"open trades at the current price":"closed trades"),13,panelMute);
   Button(rankCanvas,true,545,50,233,26,"Protection: "+panelProtectionNames[rankProtection]+"   v",RANK_PROTECT);
   string cols[]={"STRATEGY","TRADES","WIN","NET PIPS","WORST DIP","EQUITY","RISK"};
   int starts[]={52,286,365,425,501,568,665};
   for(int i=0;i<7;i++){
      Label(rankCanvas,true,starts[i],103,cols[i]+(rankSort==i?(rankDescending?" v":" ^"):""),10,rankSort==i?panelAccent:panelMute,true);
      if(i<5)Hit(true,starts[i]-3,94,i==0?222:64,26,SORT,i);
   }
   int sorted[18];for(int i=0;i<18;i++){int j=i;while(j>0 && ComesFirst(i,sorted[j-1])){sorted[j]=sorted[j-1];j--;}sorted[j]=i;}
   for(int i=0;i<18;i++)DrawRankRow(sorted[i],i+1,125+i*30);
   Label(rankCanvas,true,52,668,"PORTFOLIOS  -  several presets in one, shown apart (not ranked)",11,panelMute);
   DrawRankRow(18,-1,694);DrawRankRow(19,-2,724);
   Label(rankCanvas,true,18,771,"USE points the chart levels at that strategy - it does not place any order",10,panelMute);
   Label(rankCanvas,true,755,771,"v5.58",10,panelMute);
   if(panelMenu==RANK_PROTECT){
      Box(rankCanvas,true,536,80,242,219,panelBox);Hit(true,536,80,242,219,RANK_PROTECT);
      for(int i=0;i<7;i++)Button(rankCanvas,true,543,86+i*29,227,26,panelProtectionNames[i],RANK_PICK,i,i==rankProtection);
   }
}
void DrawEquity()
{
   if(panelCurve<0 || !panelRank){if(eqVisible)equityCanvas.Destroy();eqVisible=false;return;}
   int i=PresetIndex(panelCurve);if(i<0)return;
   equityX=rankX+PX(40,true);equityY=rankY+PX(150,true);
   if(!Surface(equityCanvas,"GBEA_eqcv",equityX,equityY,PX(708,true),PX(402,true),120))return;
   eqVisible=true;RankRow r=results[rankProtection][i][WindowIndex(rankDays)][(int)rankLive];
   Box(equityCanvas,true,0,0,708,402,panelLine,12);Box(equityCanvas,true,2,2,704,398,panelBg,12);
   Label(equityCanvas,true,24,16,"EQUITY  -  "+PanelName(panelCurve),24,panelText,true);
   Label(equityCanvas,true,657,15,"X",22,panelAccent,true);
   Label(equityCanvas,true,25,52,StringFormat("last %d days    %s    %s protection",rankDays,_Symbol,panelProtectionNames[rankProtection]),15,panelMute);
   Label(equityCanvas,true,24,86,StringFormat("NET %+.0f    WORST DIP %.0f    TRADES %d    WIN %.0f%%    PF %s",r.net,-r.dip,r.count,r.count?100.0*r.wins/r.count:0,r.losses>0?DoubleToString(r.gains/r.losses,2):"no losses"),15,panelText,true);
   PlotCurve(equityCanvas,r,37,143,633,178,true);
   Label(equityCanvas,true,28,344,TimeToString(rankStamp[rankProtection][i]-rankDays*86400,TIME_DATE),14,panelMute);
   Label(equityCanvas,true,569,344,StringFormat("now   %+.0f",r.net),15,panelText);
   equityCanvas.Update(false);
}
void SetPanelMode(int mode)
{
   if(PresetIndex(mode)<0 || mode==activeStrategy.g_activeMode)return;
   for(int i=OrdersTotal()-1;i>=0;i--){
      ulong t=OrderGetTicket(i);long magic=OrderGetInteger(ORDER_MAGIC);
      if(t!=0 && OrderGetString(ORDER_SYMBOL)==_Symbol && magic>=activeStrategy.g_magicMin && magic<=activeStrategy.g_magicMax)activeStrategy.DeleteOrderDirect(t);
   }
   activeStrategy.g_activeMode=mode;activeStrategy.ResolveEffectiveSmoothing();activeStrategy.g_tradeComment=activeStrategy.MakeTradeComment(mode,activeStrategy.g_effSmooth,activeStrategy.g_smoothBit);
   activeStrategy.g_coreLastH4BarTime=0;activeStrategy.g_lastH1BarTime=0;activeStrategy.g_ubsInit=false;activeStrategy.g_reaperModeCur=-1;activeStrategy.g_reaperM1Ready=false;
   for(int i=0;i<MAX_CORE_SLOTS;i++){activeStrategy.g_coreSlots[i].buyLevel=0;activeStrategy.g_coreSlots[i].sellLevel=0;}
}
void PanelAction(int cmd,int arg)
{
   switch(cmd){
   case FOLD:panelFold=!panelFold;panelMenu=0;break;
   case PRESETS:case PROTECTIONS:case HELP:case RANK_PROTECT:panelMenu=panelMenu==cmd?0:cmd;break;
   case PREVIOUS:case NEXT:SetPanelMode(panelModes[(PresetIndex(activeStrategy.g_activeMode)+(cmd==NEXT?1:19))%20]);panelMenu=0;break;
   case PICK:case USE:SetPanelMode(arg);panelMenu=0;break;
   case PROTECT:activeStrategy.g_panelProtection=arg;activeStrategy.ResolveEffectiveSmoothing();activeStrategy.g_tradeComment=activeStrategy.MakeTradeComment(activeStrategy.g_activeMode,activeStrategy.g_effSmooth,activeStrategy.g_smoothBit);panelMenu=0;break;
   case RANK:panelRank=true;panelMenu=0;break;
   case CLOSED:panelRank=false;panelCurve=-1;panelMenu=0;break;
   case THEME:panelTheme=1+panelTheme%11;break;
   case FIT:panelFit=!panelFit;break;
   case PERIOD:rankDays=arg;panelCurve=-1;break;
   case LIVE:rankLive=arg!=0;break;
   case CURVE:panelCurve=arg;break;
   case SORT:rankDescending=rankSort==arg?!rankDescending:arg!=0;rankSort=arg;break;
   case CALC:allProtections=true;historyRetry=0;nextRankCheck=0;QueueRank();break;
   case RANK_PICK:rankProtection=arg;priorityProtection=arg;nextRankCheck=0;panelMenu=0;QueueRank();break;
   }
}
void OnChartEvent(const int id,const long &lp,const double &dp,const string &name)
{
   if(!PanelEnabled())return;
   if(id==CHARTEVENT_CUSTOM+RANK_STEP){if(RankStep())UpdatePanel();return;}
   if(id==CHARTEVENT_CHART_CHANGE){UpdatePanel();return;}
   if(id!=CHARTEVENT_CLICK && id!=CHARTEVENT_OBJECT_CLICK)return;
   if(id==CHARTEVENT_OBJECT_CLICK && name!="GBPanelUI" && name!="GBEA_rankcv" && name!="GBEA_eqcv")return;
   int cx=(int)lp,cy=(int)dp;
   if(eqVisible && cx>=equityX && cx<equityX+PX(708,true) && cy>=equityY && cy<equityY+PX(402,true)){
      if(cx>equityX+PX(635,true) && cy<equityY+PX(55,true)){panelCurve=-1;UpdatePanel();}
      return;
   }
   bool overRank=panelRank && cx>=rankX && cx<rankX+PX(792,true) && cy>=rankY && cy<rankY+PX(794,true);
   double x=(cx-(overRank?rankX:panelX))/(overRank?rankScale:panelScale),y=(cy-(overRank?rankY:panelY))/(overRank?rankScale:panelScale);
   for(int i=ArraySize(panelHits)-1;i>=0;i--){
      PanelHit h=panelHits[i];if(h.rank!=overRank || x<h.x || y<h.y || x>=h.x+h.w || y>=h.y+h.h)continue;
      PanelAction(h.id,h.arg);UpdatePanel();return;
   }
   if(panelMenu!=0){panelMenu=0;UpdatePanel();}
}
