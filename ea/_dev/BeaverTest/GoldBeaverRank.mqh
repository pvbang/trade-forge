#include "GoldBeaverReplay.mqh"

const int panelModes[]={0,1,4,5,11,14,15,21,24,27,28,29,31,32,33,36,37,38,30,13};
const int rankWindows[]={7,14,30,90};
struct RankRow
{
   int count,wins;
   double net,high,dip,gains,losses,curve[61];
};
RankRow results[7][20][4][2];
datetime rankStamp[7][20];
int jobPreset=-1,jobProtection=-1,priorityProtection=6;
datetime rankEnd=0;
bool allProtections=false,rankEventQueued=false;
ulong nextRankCheck=0;
ulong historyRetry=0;
const ushort RANK_STEP=1588;
int PresetIndex(int mode){for(int i=0;i<20;i++)if(panelModes[i]==mode)return i;return -1;}
int WindowIndex(int days){for(int i=0;i<4;i++)if(rankWindows[i]==days)return i;return 0;}
void AddObservation(RankRow &r,double pips,datetime t,datetime start,datetime end)
{
   r.count++;if(pips>0){r.wins++;r.gains+=pips;}else r.losses-=pips;
   r.net+=pips;r.high=MathMax(r.high,r.net);r.dip=MathMax(r.dip,r.high-r.net);
   int bin=(int)MathCeil(60.0*(t-start)/MathMax(1.0,(double)(end-start)));
   r.curve[MathMax(1,MathMin(60,bin))]+=pips;
}
void CollectRow(RankRow &r,int days,bool floating)
{
   ZeroMemory(r);datetime end=BeaverReplay::asOf,start=end-86400*days;
   int n=ArraySize(BeaverReplay::settled),m=floating?ArraySize(BeaverReplay::opened):0;
   for(int i=0;i<n+m;i++){
      ulong t=i<n?BeaverReplay::settled[i]:BeaverReplay::opened[i-n];
      datetime closed=i<n?BeaverReplay::book[t].closed:end;
      if(closed<=start || closed>end)continue;
      double px=i<n?BeaverReplay::book[t].exit:BeaverReplay::ExitPrice(t);
      AddObservation(r,BeaverReplay::Move(t,px)/0.1,closed,start,end);
   }
   for(int i=1;i<=60;i++)r.curve[i]+=r.curve[i-1];
}
int ReadyCount(int protection){int n=0;for(int i=0;i<20;i++)if(rankStamp[protection][i]>0)n++;return n;}
bool HasRank(int mode,int protection){int i=PresetIndex(mode);return i>=0 && rankStamp[protection][i]>0;}
double RankNet(int mode,int days,int protection,bool live){int i=PresetIndex(mode);return i>=0?results[protection][i][WindowIndex(days)][(int)live].net:0;}
int BestRank(int days,int protection,bool live)
{
   if(ReadyCount(protection)<20)return -1;
   int w=WindowIndex(days),best=-1;
   for(int i=0;i<18;i++)if(results[protection][i][w][(int)live].count>0 && (best<0 || results[protection][i][w][(int)live].net>results[protection][best][w][(int)live].net))best=i;
   return best<0?-1:panelModes[best];
}
string RankStatus(int days,int protection)
{
   int n=ReadyCount(protection);
   if(n==20)return "No closed trades";
   if(historyRetry>GetTickCount64())return "Loading history";
   return StringFormat("Calculating %d/20",n);
}
void QueueRank()
{
   if(rankEventQueued || historyRetry>GetTickCount64() || nextRankCheck>GetTickCount64())return;
   rankEventQueued=EventChartCustom(0,RANK_STEP,0,0,"");
}
bool RankStep()
{
   rankEventQueued=false;
   if(jobPreset<0){
      datetime latest=iTime(_Symbol,PERIOD_M1,0)-1;
      if(latest<=0){historyRetry=GetTickCount64()+5000;return false;}
      if(rankEnd==0 || latest>=rankEnd+3600){rankEnd=latest;ArrayInitialize(rankStamp,0);}
      for(int p=0;p<(allProtections?7:1) && jobPreset<0;p++){
         int prot=(priorityProtection+p)%7;
         for(int i=0;i<20;i++)if(rankStamp[prot][i]==0){jobPreset=i;jobProtection=prot;break;}
      }
      if(jobPreset<0){allProtections=false;nextRankCheck=GetTickCount64()+60000;return false;}
      if(!BeaverReplay::LoadRates(rankEnd,90)){historyRetry=GetTickCount64()+5000;jobPreset=-1;return false;}
      BeaverReplay::Begin(panelModes[jobPreset],jobProtection);
   }
   bool complete=BeaverReplay::Advance(GetTickCount64()+12);
   if(complete){
      for(int w=0;w<4;w++)for(int live=0;live<2;live++)CollectRow(results[jobProtection][jobPreset][w][live],rankWindows[w],live!=0);
      rankStamp[jobProtection][jobPreset]=rankEnd;jobPreset=-1;
   }
   QueueRank();return complete;
}
void ReleaseRank(){if(CheckPointer(BeaverReplay::engine)==POINTER_DYNAMIC){delete BeaverReplay::engine;BeaverReplay::engine=NULL;}jobPreset=-1;rankEventQueued=false;for(int i=0;i<6;i++)ArrayFree(BeaverReplay::series[i].bars);}
#include "GoldBeaverSelfCheck.mqh"
void RunRankSelfCheck()
{
   int days=MathMax(1,MathMin(InpSimCheckDays,365));datetime end=iTime(_Symbol,PERIOD_M1,0)-1;
   if(end<=0 || !BeaverReplay::LoadRates(end,days)){PrintFormat("[SimSelfCheck] %d days of history unavailable",days);return;}
   BeaverReplay::Begin(activeStrategy.g_activeMode,activeStrategy.g_panelProtection<0?InpSmoothing:activeStrategy.g_panelProtection);
   while(!IsStopped() && !BeaverReplay::Advance(GetTickCount64()+50)){}
   if(IsStopped())return;
   RankRow r;CollectRow(r,days,false);
   PrintFormat("[SimSelfCheck] %s %d days, %d trades, %d wins, %+.1f pips, maximum dip %.1f",activeStrategy.GetModeName(activeStrategy.g_activeMode),days,r.count,r.wins,r.net,r.dip);
   ExportSelfCheck(days);
   jobPreset=-1;BeaverReplay::asOf=0;
}
