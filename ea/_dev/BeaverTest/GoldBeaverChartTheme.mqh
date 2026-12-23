const ENUM_CHART_PROPERTY_INTEGER themeProperties[]={CHART_MODE,CHART_SHOW_GRID,CHART_COLOR_BACKGROUND,CHART_COLOR_FOREGROUND,CHART_COLOR_GRID,CHART_COLOR_CHART_UP,CHART_COLOR_CHART_DOWN,CHART_COLOR_CANDLE_BULL,CHART_COLOR_CANDLE_BEAR,CHART_COLOR_CHART_LINE,CHART_COLOR_BID,CHART_COLOR_ASK};
long previousTheme[12],appliedTheme[12];
int lastChartTheme=-1;
void ChartTheme()
{
   if(lastChartTheme==panelTheme)return;
   color bg=C'9,9,11',fg=C'150,148,140',grid=C'40,38,39',up=C'91,186,142',dn=C'217,83,79',bid=C'91,53,41',ask=C'95,93,86';
   if(panelTheme>1){
      color hdr,line,txt,accent,muted;GetThemeColors(panelTheme,bg,hdr,line,txt,accent,muted);
      fg=muted;grid=line;up=accent;dn=C'217,83,79';bid=line;ask=muted;
   }
   long values[]={CHART_CANDLES,false,bg,fg,grid,up,dn,up,dn,fg,bid,ask};
   for(int i=0;i<ArraySize(themeProperties);i++){
      if(lastChartTheme<0)previousTheme[i]=ChartGetInteger(0,themeProperties[i]);
      appliedTheme[i]=values[i];ChartSetInteger(0,themeProperties[i],values[i]);
   }
   lastChartTheme=panelTheme;
}
void ReleaseTheme()
{
   if(lastChartTheme<0)return;
   for(int i=0;i<ArraySize(themeProperties);i++)if(ChartGetInteger(0,themeProperties[i])==appliedTheme[i])ChartSetInteger(0,themeProperties[i],previousTheme[i]);
   lastChartTheme=-1;
}
