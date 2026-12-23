namespace BeaverReplay
{
CBeaverStrategy *engine=NULL;
void Begin(int mode,int protection)
{
   if(CheckPointer(engine)==POINTER_DYNAMIC)delete engine;
   engine=new CBeaverStrategy(true);ResetBook();Rewind();
   // Rebuild developing higher-timeframe bars from earlier quotes on the opening day.
   int warm=firstMinute;
   if(warm<ArraySize(series[0].bars)){
      datetime day=series[0].bars[warm].time/86400*86400;
      while(warm>0 && series[0].bars[warm-1].time>=day)warm--;
   }
   for(int i=warm;i<firstMinute;i++)for(int leg=0;leg<4;leg++)Quote(i,leg);
   Quote(minute,0);
   engine.g_panelProtection=protection;engine.InitStrategy(mode);engine.g_validationDone=true;
}
bool Advance(ulong deadline)
{
   int count=ArraySize(series[0].bars);
   while(minute<count && !IsStopped()){
      for(int leg=0;leg<4;leg++){
         Quote(minute,leg);MatchQuote();engine.StrategyTick();
         if(leg==0){engine.StrategyTimer();now+=15;engine.StrategyTimer();}
         else if(leg<3){now=series[0].bars[minute].time+(leg+1)*15;engine.StrategyTimer();}
      }
      minute++;
      if(GetTickCount64()>=deadline)break;
   }
   return minute>=count;
}
}
