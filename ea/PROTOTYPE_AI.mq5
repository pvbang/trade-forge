#property strict
#property version "1.00"
#property copyright "Vu Tru Ea"
#property description "PROTOTYPE AI v1.00 MT5 Expert Advisor"

// Exclusive cutoff: valid through 23 December 2026 in broker server time.
const datetime PAI_AuthorizationEnd = D'2027.01.01 00:00:00';

bool PAI_LicenseExpiredAt(const datetime server_time)
{
   return server_time > 0 && server_time >= PAI_AuthorizationEnd;
}

datetime PAI_LicenseTime()
{
   datetime server_time = TimeTradeServer();
   if(server_time <= 0)
      server_time = TimeCurrent();
   return server_time;
}

bool PAI_CheckLicense(const bool remove_expired)
{
   if(!PAI_LicenseExpiredAt(PAI_LicenseTime()))
      return true;

   static bool reported = false;
   if(!reported)
   {
      string message = "[PROTOTYPE AI] License expired. Contact @richartdonk";
      Print(message);
      if(!MQLInfoInteger(MQL_TESTER))
         Alert(message);
      reported = true;
   }
   if(remove_expired)
      ExpertRemove();
   return false;
}

enum ENUM_GMT_OFFSET
{
   GMT_12=12, // GMT+12
   GMT_11=11, // GMT+11
   GMT_10=10, // GMT+10
   GMT_9=9, // GMT+9
   GMT_8=8, // GMT+8
   GMT_7=7, // GMT+7
   GMT_6=6, // GMT+6
   GMT_5=5, // GMT+5
   GMT_4=4, // GMT+4
   GMT_3=3, // GMT+3
   GMT_2=2, // GMT+2
   GMT_1=1, // GMT+1
   GMT_15=15, // Auto detect
   GMT_0=0, // GMT+0
   GMT_MINUS_1=-1, // GMT-1
   GMT_MINUS_2=-2, // GMT-2
   GMT_MINUS_3=-3, // GMT-3
   GMT_MINUS_4=-4, // GMT-4
   GMT_MINUS_5=-5, // GMT-5
   GMT_MINUS_6=-6, // GMT-6
   GMT_MINUS_7=-7, // GMT-7
   GMT_MINUS_8=-8, // GMT-8
   GMT_MINUS_9=-9, // GMT-9
   GMT_MINUS_10=-10, // GMT-10
   GMT_MINUS_11=-11, // GMT-11
   GMT_MINUS_12=-12 // GMT-12
};

enum ENUM_MONEY_MODE
{
   MONEY_0=0, // Fixed Lot
   MONEY_1=1, // Fixed Risk
   MONEY_2=2, // Fixed Margin
   MONEY_3=3 // Size Optimized
};

enum ENUM_POSITION_MODE
{
   POSITION_0=0, // Buy only
   POSITION_1=1, // Sell only
   POSITION_2=2 // Both
};

const int DirectionTable[]={0,0,1,-1,1,-1,1,1,1,0,1,-1,1,0,1,-1,1,1,0,1,0,1,-1,1,-1,-1,1,-1,0,0,-1,0,1,0,0,0,1,-1,1,0,1,1,1,-1,1,-1,0,1,1,0,-1,0,1,-1,1,0,1,0,1,1,0,1,0,1,-1,1,-1,-1,0,-1,1,0,-1,-1,0,0,-1,1,-1,-1,-1,-1,1,0,1,0,0,-1,0,0,-1,-1,0,0,0,0,1,-1,0,0,0,0,-1,-1,-1,0,-1,0,1,0,-1,-1,1,0,-1,1,0,1,0,1,0,-1,1,0,1,0,-1,-1,0,0,1,0,1,-1,0,-1,0,0,0,0,1,-1,1,-1,1,1,0,1,0,-1,1,-1,0,-1,-1,0,0,0,1,1,1,1,1,1,0,0,-1,0,1,1,-1,-1,1,-1,1,0,0,-1,0,-1,0,0,1,1,-1,1,1,0,0,-1,0,1,-1,0,0,-1,-1,1,0,1,0,0,0,0,1,0,-1,1,-1,-1,0,0,1,0,-1,-1,1,1,1,-1,-1,1,-1,1,0,-1,-1,1,1,-1,0,1,0,1,-1,0,0,-1,-1,0,-1,1,1,-1,0,-1,0,0,-1,0,-1,-1,-1,0,0,-1};
const int TrailGroupTable[]={6,5,0,2,4,5,2,2,2,0,1,6,5,1,4,0,5,3,6,4,2,2,4,1,6,4,2,7,7,2,4,7,5,7,1,4,5,2,2,4,5,4,4,5,2,5,2,2,3,4,3,0,2,4,7,7,1,7,4,2,4,4,4,4};
const int ExitWindowTable[]={150,200,80,100,160,70,170,220,130,150,90,220,30,110,80,170,120,110,150,200,50,240,20,50,20,220,100,100,170,230,60,260,190,210,320,250,190,290,180,110,160,60,40,220,300,230,220,150,40,90,170,180,270,290,230,170,320,130,270,280,270,150,270,50};
const double ExitFactorTable[]={0.1,1.8,1.5,0.95,1.55,1.0,1.65,0.4,0.85,0.9,1.35,1.2,1.1,1.3,0.95,0.95,1.35,0.4,0.25,1.25,1.55,0.25,1.95,1.5,1.4,0.9,1.25,0.7,0.1,1.4,0.75,1.85,0.35,0.2,0.65,0.75,0.6,0.95,1.65,0.9,0.45,1.05,0.5,0.1,0.45,0.15,0.5,0.55,1.35,1.15,1.1,1.5,1.85,1.8,1.7,0.75,1.6,0.75,0.6,0.65,0.9,1.85,0.3,0.35};
const int BuyIndices[]={310,300,16,150,264,25,268,227,27,130,270,273,96,180,2,311,205,101,112,223,230,6,264,124};
const double BuyWeights[]={-0.7,-0.95,-0.95,-1.0,-1.0,-1.0,-0.75,-0.45,-0.55,-0.85,-1.0,-0.2,-0.95,-0.7,-1.0,0.65,-0.4,-1.0,-0.95,-1.0,-0.25,-1.0,-1.0,-0.65};
const int SellIndices[]={112,15,48,256,0,0,3,0,0,0,0,0,0,8,3,0,0,0,128,177,15,3,3,0};
const double SellWeights[]={-1.0,0.4,-1.0,-1.0,-1.0,-0.95,-1.0,-0.8,-1.0,-1.0,-0.85,-1.0,-1.0,-1.0,-1.0,-1.0,-0.85,-1.0,-1.0,-0.6,-1.0,0.8,0.7,0.65};
const int BuyMeanWindows[]={129,55,179,93,87,183,171,7,143,7,163,157,103,47,73,153,53,157,131,127,127,161,185,145,83,149,199,71,65,141,73,195};
const int SellMeanWindows[]={73,55,43,107,77,105,109,117,187,57,51,181,83,23,159,59,161,49,149,101,177,13,155,85,29,63,185,51,159,71,101,161};

double RoundValue(const double value,const int digits)
{
   double scale=MathPow(10.0,digits);
   return (double)(int)((value-(int)value)*scale+(value>0.0?0.5000001:-0.5000001))/scale+(int)value;
}

class CNeuralSignals
{
private:
   long classifiers[3],filters[10];
   int prevChart,prevH1,maRegime,atrRegime;
public:
   int classChart,classH1,regime,direction;
   float prediction;
   CNeuralSignals(void):prevChart(0),prevH1(0),maRegime(INVALID_HANDLE),atrRegime(INVALID_HANDLE)
   {
      ArrayInitialize(classifiers,INVALID_HANDLE);
      ArrayInitialize(filters,INVALID_HANDLE);
   }
   bool Create(long &handle,const uchar &bytes[],const long &shape[],const bool classifier=false)
   {
      handle=OnnxCreateFromBuffer(bytes,2048);
      if(handle==INVALID_HANDLE)return false;
      const long outClass[]={1},outFilter[]={1,1};
      if(!OnnxSetInputShape(handle,0,shape))return false;
      return classifier?OnnxSetOutputShape(handle,0,outClass):OnnxSetOutputShape(handle,0,outFilter);
   }
   bool Init(void);
   void Release(void)
   {
      for(int i=0;i<3;i++)if(classifiers[i]!=INVALID_HANDLE)OnnxRelease(classifiers[i]);
      for(int i=0;i<10;i++)if(filters[i]!=INVALID_HANDLE)OnnxRelease(filters[i]);
      if(maRegime!=INVALID_HANDLE)IndicatorRelease(maRegime);
      if(atrRegime!=INVALID_HANDLE)IndicatorRelease(atrRegime);
   }
   int Classify(const int model,const ENUM_TIMEFRAMES tf)
   {
      vector hi,lo;
      if(!hi.CopyRates(_Symbol,tf,COPY_RATES_HIGH,1,100) || !lo.CopyRates(_Symbol,tf,COPY_RATES_LOW,1,100))return -1;
      double low=lo.Min(),span=hi.Max()-low;
      vectorf values(100),output(1);
      for(int i=0;i<100;i++)values[i]=(float)(span==0.0?0.0:RoundValue(((hi[i]+lo[i])*0.5-low)/span,3));
      if(!OnnxRun(classifiers[model],32768,values,output))
      {
         Print("OnnxRun failed, error ",GetLastError());
         return -1;
      }
      return (int)RoundValue(output[0],0);
   }
   bool Features(matrixf &features)
   {
      MqlRates rates[];
      if(CopyRates(_Symbol,PERIOD_M15,1,147,rates)!=147)return false;
      features.Resize(8,23);
      const int windows[]={10,15,20,30,40,50,60,70,80,90,100,110,120,130,140};
      for(int row=0;row<8;row++)
      {
         int end=139+row;
         double now[4],last[4];
         now[0]=(rates[end].high+rates[end].low)*0.5;
         now[1]=rates[end].high;now[2]=rates[end].low;now[3]=rates[end].close;
         last[0]=(rates[end-1].high+rates[end-1].low)*0.5;
         last[1]=rates[end-1].high;last[2]=rates[end-1].low;last[3]=rates[end-1].close;
         for(int c=0;c<4;c++)
         {
            features[row][c]=(float)now[c];
            features[row][c+4]=(float)(last[c]==0.0?0.0:(now[c]-last[c])/last[c]*100.0);
         }
         for(int c=0;c<15;c++)
         {
            float bottom=FLT_MAX,top=-FLT_MAX,current=0.0f;
            for(int j=end-windows[c]+1;j<=end;j++)
            {
               float h=(float)rates[j].high,l=(float)rates[j].low;
               current=(h+l)*0.5f;
               if(current>top)top=current;
               if(current<bottom)bottom=current;
            }
            float span=top-bottom;
            features[row][c+8]=(span<1.0e-8f?0.0f:(current-bottom)*2.0f/span-1.0f);
         }
      }
      for(int c=0;c<4;c++)
      {
         vectorf col=features.Col(c);
         float low=col.Min(),span=col.Max()-low+1.0e-8f;
         col=(col-low)*2.0f/span-1.0f;
         features.Col(col,c);
      }
      return true;
   }
   bool Signal(void)
   {
      direction=-1;prediction=0.0f;
      classChart=Classify(0,PERIOD_CURRENT);classH1=Classify(0,PERIOD_H1);
      int a=Classify(1,PERIOD_CURRENT),b=Classify(1,PERIOD_H1);
      if(a<0 || b<0 || a>=16 || b>=16)return false;
      if(a!=prevChart || b!=prevH1)
      {
         prevChart=a;prevH1=b;
         direction=DirectionTable[a*16+b];
      }
      double ma[1],atr[1];
      if(CopyBuffer(maRegime,0,1,1,ma)<1 || CopyBuffer(atrRegime,0,1,1,atr)<1)return false;
      regime=(MathAbs(iClose(_Symbol,PERIOD_M15,1)-ma[0])>=atr[0]*2.35?2:1);
      if(direction==-1)return false;
      matrixf features;
      if(!Features(features))return false;
      vectorf result(1);
      if(!OnnxRun(filters[direction+(regime==2?2:0)],32768,features,result))
      {
         Print("OnnxRun failed, error ",GetLastError());return false;
      }
      prediction=result[0];
      return prediction>0.0f;
   }
};

void NormalizeFeatures(double &x[])
{
   x[0]=((x[0]+-0.5)+(x[0]+-0.5));
   x[1]=((x[1]+-0.5)+(x[1]+-0.5));
   x[2]=((x[2]+-0.5)+(x[2]+-0.5));
   x[3]=((x[3]+-0.5)+(x[3]+-0.5));
   x[4]=((x[4]+-0.5)+(x[4]+-0.5));
   x[5]=((x[5]+-0.5)+(x[5]+-0.5));
   x[6]=((x[6]+-0.5)+(x[6]+-0.5));
   x[7]=((x[7]+-0.5)+(x[7]+-0.5));
   x[8]=((x[8]+-0.5)+(x[8]+-0.5));
   x[9]=((x[9]+-0.5)+(x[9]+-0.5));
   x[10]=((x[10]+-4.5)/4.5);
   x[11]=((x[11]+-0.5)+(x[11]+-0.5));
   x[12]=((x[12]+-0.5)+(x[12]+-0.5));
   x[13]=(x[13]+-1.0);
   x[14]=((x[14]+-0.255)/0.255);
   x[15]=((x[15]+0.005000025)/0.905);
   x[16]=((x[16]+0.004999995)/0.925);
   x[17]=(x[17]/0.99);
   x[18]=(x[18]/0.99);
   x[19]=((x[19]+-16.92)/16.92);
   x[20]=((x[20]+-0.0250001)/9.885);
   x[21]=((x[21]+-0.465)/0.465);
   x[22]=((x[22]+-0.03)/0.97);
   x[23]=x[23];
   x[24]=((x[24]+-0.485)/0.485);
   x[25]=((x[25]+-0.07499999)/0.925);
   x[26]=x[26];
   x[27]=((x[27]+-0.485)/0.485);
   x[28]=((x[28]+0.00999999)/0.99);
   x[29]=x[29];
   x[30]=((x[30]+-0.5)+(x[30]+-0.5));
   x[31]=(x[31]+-1.0);
   x[32]=((x[32]+-0.255)/0.255);
   x[33]=((x[33]+-0.02499998)/0.935);
   x[34]=((x[34]+-0.01500002)/0.915);
   x[35]=(x[35]/0.99);
   x[36]=(x[36]/0.99);
   x[37]=((x[37]+-10.84)/10.84);
   x[38]=((x[38]+-0.05499983)/9.895);
   x[39]=((x[39]+-0.47)/0.47);
   x[40]=((x[40]+-0.03)/0.97);
   x[41]=x[41];
   x[42]=((x[42]+-0.485)/0.485);
   x[43]=((x[43]+-0.07499999)/0.925);
   x[44]=x[44];
   x[45]=((x[45]+-0.485)/0.485);
   x[46]=((x[46]+-0.01000002)/0.97);
   x[47]=x[47];
   x[48]=((x[48]+-0.5)+(x[48]+-0.5));
   x[49]=(x[49]+-1.0);
   x[50]=((x[50]+-0.255)/0.255);
   x[51]=((x[51]+-0.02499998)/0.935);
   x[52]=((x[52]+-0.01500002)/0.915);
   x[53]=(x[53]/0.99);
   x[54]=(x[54]/0.99);
   x[55]=((x[55]+-10.84)/10.84);
   x[56]=((x[56]+-0.05499983)/9.895);
   x[57]=((x[57]+-0.47)/0.47);
   x[58]=((x[58]+-0.03)/0.97);
   x[59]=x[59];
   x[60]=((x[60]+-0.485)/0.485);
   x[61]=((x[61]+-0.07499999)/0.925);
   x[62]=x[62];
   x[63]=((x[63]+-0.485)/0.485);
   x[64]=((x[64]+-0.01000002)/0.97);
   x[65]=x[65];
   x[66]=((x[66]+-0.5)+(x[66]+-0.5));
   x[67]=(x[67]+-1.0);
   x[68]=((x[68]+-0.255)/0.255);
   x[69]=((x[69]+-0.02499998)/0.935);
   x[70]=((x[70]+-0.01500002)/0.915);
   x[71]=(x[71]/0.99);
   x[72]=(x[72]/0.99);
   x[73]=((x[73]+-10.84)/10.84);
   x[74]=((x[74]+-0.05499983)/9.895);
   x[75]=((x[75]+-0.5)+(x[75]+-0.5));
   x[76]=(x[76]+-1.0);
   x[77]=((x[77]+-0.255)/0.255);
   x[78]=((x[78]+-0.02499998)/0.935);
   x[79]=((x[79]+-0.01500002)/0.915);
   x[80]=(x[80]/0.99);
   x[81]=(x[81]/0.99);
   x[82]=((x[82]+-10.84)/10.84);
   x[83]=((x[83]+-0.05499983)/9.895);
   x[84]=((x[84]+-0.5)+(x[84]+-0.5));
   x[85]=(x[85]+-1.0);
   x[86]=((x[86]+-0.255)/0.255);
   x[87]=((x[87]+-0.02499998)/0.935);
   x[88]=((x[88]+-0.01500002)/0.915);
   x[89]=(x[89]/0.99);
   x[90]=(x[90]/0.99);
   x[91]=((x[91]+-10.84)/10.84);
   x[92]=((x[92]+-0.05499983)/9.895);
   x[93]=((x[93]+-0.5)+(x[93]+-0.5));
   x[94]=((x[94]+-0.5)+(x[94]+-0.5));
   x[95]=((x[95]+-0.5)+(x[95]+-0.5));
   x[96]=((x[96]+-0.5)+(x[96]+-0.5));
   x[97]=((x[97]+-0.5)+(x[97]+-0.5));
   x[98]=((x[98]+-0.5)+(x[98]+-0.5));
   x[99]=((x[99]+-0.5)+(x[99]+-0.5));
   x[100]=((x[100]+-0.5)+(x[100]+-0.5));
   x[101]=((x[101]+-0.5)+(x[101]+-0.5));
   x[102]=((x[102]+-0.5)+(x[102]+-0.5));
   x[103]=((x[103]+-4.5)/4.5);
   x[104]=((x[104]+-0.5)+(x[104]+-0.5));
   x[105]=((x[105]+-0.5)+(x[105]+-0.5));
   x[106]=(x[106]+-1.0);
   x[107]=((x[107]+-0.13)/0.13);
   x[108]=((x[108]+0.01500002)/0.905);
   x[109]=((x[109]+0.01500002)/0.905);
   x[110]=(x[110]/0.99);
   x[111]=(x[111]/0.99);
   x[112]=((x[112]+-21.72)/21.72);
   x[113]=((x[113]+-0.01499987)/9.924999);
   x[114]=((x[114]+-0.5)+(x[114]+-0.5));
   x[115]=(x[115]+-1.0);
   x[116]=((x[116]+-0.13)/0.13);
   x[117]=((x[117]+-0.035)/0.905);
   x[118]=((x[118]+0.01000002)/0.9);
   x[119]=(x[119]/0.99);
   x[120]=(x[120]/0.99);
   x[121]=((x[121]+-9.8)/9.8);
   x[122]=((x[122]+-0.02499962)/9.915);
   x[123]=((x[123]+-0.5)+(x[123]+-0.5));
   x[124]=(x[124]+-1.0);
   x[125]=((x[125]+-0.13)/0.13);
   x[126]=((x[126]+-0.035)/0.905);
   x[127]=((x[127]+0.01000002)/0.9);
   x[128]=(x[128]/0.99);
   x[129]=(x[129]/0.99);
   x[130]=((x[130]+-9.8)/9.8);
   x[131]=((x[131]+-0.02499962)/9.915);
   x[132]=((x[132]+-0.5)+(x[132]+-0.5));
   x[133]=(x[133]+-1.0);
   x[134]=((x[134]+-0.13)/0.13);
   x[135]=((x[135]+-0.035)/0.905);
   x[136]=((x[136]+0.01000002)/0.9);
   x[137]=(x[137]/0.99);
   x[138]=(x[138]/0.99);
   x[139]=((x[139]+-9.8)/9.8);
   x[140]=((x[140]+-0.02499962)/9.915);
   x[141]=((x[141]+-0.5)+(x[141]+-0.5));
   x[142]=(x[142]+-1.0);
   x[143]=((x[143]+-0.13)/0.13);
   x[144]=((x[144]+-0.035)/0.905);
   x[145]=((x[145]+0.01000002)/0.9);
   x[146]=(x[146]/0.99);
   x[147]=(x[147]/0.99);
   x[148]=((x[148]+-9.8)/9.8);
   x[149]=((x[149]+-0.02499962)/9.915);
   x[150]=((x[150]+-0.5)+(x[150]+-0.5));
   x[151]=(x[151]+-1.0);
   x[152]=((x[152]+-0.13)/0.13);
   x[153]=((x[153]+-0.035)/0.905);
   x[154]=((x[154]+0.01000002)/0.9);
   x[155]=(x[155]/0.99);
   x[156]=(x[156]/0.99);
   x[157]=((x[157]+-9.8)/9.8);
   x[158]=((x[158]+-0.02499962)/9.915);
   x[159]=((x[159]+-0.5)+(x[159]+-0.5));
   x[160]=((x[160]+-0.5)+(x[160]+-0.5));
   x[161]=((x[161]+-0.5)+(x[161]+-0.5));
   x[162]=((x[162]+-0.5)+(x[162]+-0.5));
   x[163]=((x[163]+-0.5)+(x[163]+-0.5));
   x[164]=((x[164]+-0.5)+(x[164]+-0.5));
   x[165]=((x[165]+-0.5)+(x[165]+-0.5));
   x[166]=((x[166]+-0.5)+(x[166]+-0.5));
   x[167]=((x[167]+-0.5)+(x[167]+-0.5));
   x[168]=((x[168]+-0.5)+(x[168]+-0.5));
   x[169]=((x[169]+-4.5)/4.5);
   x[170]=((x[170]+-0.5)+(x[170]+-0.5));
   x[171]=((x[171]+-0.5)+(x[171]+-0.5));
   x[172]=(x[172]+-1.0);
   x[173]=((x[173]+-0.07)/0.07);
   x[174]=((x[174]+-0.01499999)/0.885);
   x[175]=((x[175]+-0.00999999)/0.88);
   x[176]=x[176];
   x[177]=x[177];
   x[178]=((x[178]+-21.72)/21.72);
   x[179]=((x[179]+-0.01999998)/9.959999);
   x[180]=((x[180]+-0.5)+(x[180]+-0.5));
   x[181]=(x[181]+-1.0);
   x[182]=((x[182]+-0.07)/0.07);
   x[183]=((x[183]+-0.01499999)/0.885);
   x[184]=((x[184]+-0.00999999)/0.88);
   x[185]=x[185];
   x[186]=x[186];
   x[187]=((x[187]+-9.06)/9.06);
   x[188]=((x[188]+-0.01999998)/9.959999);
   x[189]=((x[189]+-0.5)+(x[189]+-0.5));
   x[190]=(x[190]+-1.0);
   x[191]=((x[191]+-0.07)/0.07);
   x[192]=((x[192]+-0.01499999)/0.885);
   x[193]=((x[193]+-0.00999999)/0.88);
   x[194]=x[194];
   x[195]=x[195];
   x[196]=((x[196]+-9.06)/9.06);
   x[197]=((x[197]+-0.01999998)/9.959999);
   x[198]=((x[198]+-0.5)+(x[198]+-0.5));
   x[199]=(x[199]+-1.0);
   x[200]=((x[200]+-0.07)/0.07);
   x[201]=((x[201]+-0.01499999)/0.885);
   x[202]=((x[202]+-0.00999999)/0.88);
   x[203]=x[203];
   x[204]=x[204];
   x[205]=((x[205]+-9.06)/9.06);
   x[206]=((x[206]+-0.01999998)/9.959999);
   x[207]=((x[207]+-0.5)+(x[207]+-0.5));
   x[208]=(x[208]+-1.0);
   x[209]=((x[209]+-0.07)/0.07);
   x[210]=((x[210]+-0.01499999)/0.885);
   x[211]=((x[211]+-0.00999999)/0.88);
   x[212]=x[212];
   x[213]=x[213];
   x[214]=((x[214]+-9.06)/9.06);
   x[215]=((x[215]+-0.01999998)/9.959999);
   x[216]=((x[216]+-0.5)+(x[216]+-0.5));
   x[217]=(x[217]+-1.0);
   x[218]=((x[218]+-0.07)/0.07);
   x[219]=((x[219]+-0.01499999)/0.885);
   x[220]=((x[220]+-0.00999999)/0.88);
   x[221]=x[221];
   x[222]=x[222];
   x[223]=((x[223]+-9.06)/9.06);
   x[224]=((x[224]+-0.01999998)/9.959999);
   x[225]=((x[225]+23.59)/139.09);
   x[226]=((x[226]+-276.395)/276.395);
   x[227]=((x[227]+22.155)/72.685);
   x[228]=x[228];
   x[229]=((x[229]+10.19)/128.5);
   x[230]=((x[230]+-49.54)/49.54);
   x[231]=((x[231]+-0.4100003)/12.06);
   x[232]=x[232];
   x[233]=((x[233]+-10.02)/69.15);
   x[234]=((x[234]+-50.355)/50.355);
   x[235]=((x[235]+-4.215)/40.945);
   x[236]=x[236];
   x[237]=((x[237]+0.3449993)/59.075);
   x[238]=((x[238]+-49.125)/49.125);
   x[239]=((x[239]+-1.494999)/39.075);
   x[240]=x[240];
   x[241]=((x[241]+0.7299995)/48.54);
   x[242]=((x[242]+-46.8)/46.8);
   x[243]=((x[243]+0.25)/22.29);
   x[244]=x[244];
   x[245]=((x[245]+-68.515)/146.415);
   x[246]=((x[246]+-91.56)/91.56);
   x[247]=((x[247]+-9.004997)/98.195);
   x[248]=x[248];
   x[249]=((x[249]+16.755)/108.305);
   x[250]=((x[250]+-24.665)/24.665);
   x[251]=((x[251]+6.085)/25.505);
   x[252]=x[252];
   x[253]=((x[253]+8.285)/51.135);
   x[254]=((x[254]+-25.87)/25.87);
   x[255]=((x[255]+0.08499908)/56.085);
   x[256]=x[256];
   x[257]=((x[257]+1.800001)/34.1);
   x[258]=((x[258]+-25.715)/25.715);
   x[259]=((x[259]+-11.925)/45.205);
   x[260]=x[260];
   x[261]=((x[261]+-2.865001)/25.755);
   x[262]=((x[262]+-23.945)/23.945);
   x[263]=((x[263]+-1.504999)/18.455);
   x[264]=x[264];
   x[265]=((x[265]+-44.935)/169.995);
   x[266]=((x[266]+-47.575)/47.575);
   x[267]=((x[267]+-31.8)/119.94);
   x[268]=x[268];
   x[269]=((x[269]+6.915001)/46.805);
   x[270]=((x[270]+-13.515)/13.515);
   x[271]=((x[271]+-1.679999)/19.54);
   x[272]=x[272];
   x[273]=((x[273]+10.94)/41.57);
   x[274]=((x[274]+-20.775)/20.775);
   x[275]=((x[275]+50.3)/80.75999);
   x[276]=x[276];
   x[277]=((x[277]+-5.695001)/20.425);
   x[278]=((x[278]+-19.205)/19.205);
   x[279]=((x[279]+49.16)/90.84);
   x[280]=x[280];
   x[281]=((x[281]+-4.135)/13.655);
   x[282]=((x[282]+-13.745)/13.745);
   x[283]=((x[283]+63.67)/76.57);
   x[284]=x[284];
   x[285]=((x[285]+0.4549999)/8.375);
   x[286]=((x[286]+-79.055)/79.055);
   x[287]=x[287];
   x[288]=x[288];
   x[289]=((x[289]+1.0)/9.97);
   x[290]=((x[290]+-24.05)/24.05);
   x[291]=x[291];
   x[292]=x[292];
   x[293]=((x[293]+5.985)/33.925);
   x[294]=((x[294]+-4.6)/4.6);
   x[295]=x[295];
   x[296]=x[296];
   x[297]=((x[297]+0.335)/4.675);
   x[298]=((x[298]+-42.605)/42.605);
   x[299]=x[299];
   x[300]=x[300];
   x[301]=((x[301]+0.1299999)/5.14);
   x[302]=((x[302]+-17.41)/17.41);
   x[303]=x[303];
   x[304]=x[304];
   x[305]=((x[305]+2.815)/21.855);
   x[306]=((x[306]+-3.93)/3.93);
   x[307]=x[307];
   x[308]=x[308];
   x[309]=((x[309]+0.23)/2.49);
   x[310]=((x[310]+-20.91)/20.91);
   x[311]=x[311];
   x[312]=x[312];
   x[313]=((x[313]+0.125)/3.435);
   x[314]=((x[314]+-8.475)/8.475);
   x[315]=x[315];
   x[316]=x[316];
   x[317]=((x[317]+-1.36)/15.64);
   x[318]=((x[318]+-3.45)/3.45);
   x[319]=x[319];
   x[320]=x[320];
}

double RelativeSize(const double a,const double b)
{
   if(a==0.0 || b==0.0)return 0.0;
   double v=1.0-(a<b?a/b:b/a);
   return a<b?-v:v;
}
double MeanRange(const int count=300,const int shift=1)
{
   vector h,l;
   h.CopyRates(_Symbol,PERIOD_CURRENT,COPY_RATES_HIGH,shift,count);
   l.CopyRates(_Symbol,PERIOD_CURRENT,COPY_RATES_LOW,shift,count);
   vector d=h-l;
   return d.Mean();
}
struct SSubWave
{
   double high,low,amplitude,duration,relative,parentRatio;
   datetime highTime,lowTime;
};
struct SWave
{
   bool up,larger;
   int bars,relation;
   double price,amplitude,speed,speedMean,meanAmplitude,barsRelative1,barsRelative2;
   double speedCap,speedRelative,amplitudeRelative1,amplitudeRelative2;
   datetime time;
   SSubWave sub[3];
};
class CWaveState
{
private:
   bool up;
   double peak,trough,threshold,multiplier;
   datetime peakTime,troughTime;
   void SubWaves(const int index)
   {
      int oldShift=iBarShift(_Symbol,PERIOD_M15,waves[index+1].time);
      int newShift=iBarShift(_Symbol,PERIOD_M15,waves[index].time);
      if(oldShift<0 || newShift<0 || oldShift<newShift)return;
      MqlRates rates[];
      int n=CopyRates(_Symbol,PERIOD_M15,newShift,oldShift-newShift+1,rates);
      if(n<=0)return;
      double h,l,extreme,best=0.0;
      datetime ht,lt,extremeTime=0;
      if(waves[index].up)
      {
         h=rates[n-1].high;ht=rates[n-1].time;l=rates[0].low;lt=rates[0].time;extreme=0.0;
         for(int j=0;j<n-1;j++)
         {
            if(rates[j].high>extreme){extreme=rates[j].high;extremeTime=rates[j].time;}
            if(extreme-rates[j+1].low>best)
            {
               h=extreme;ht=extremeTime;l=rates[j+1].low;lt=rates[j+1].time;best=h-l;
            }
         }
         waves[index].sub[1].high=h;waves[index].sub[1].highTime=ht;
         waves[index].sub[1].low=rates[0].low;waves[index].sub[1].lowTime=rates[0].time;
         waves[index].sub[2].high=rates[n-1].high;waves[index].sub[2].highTime=rates[n-1].time;
         waves[index].sub[2].low=l;waves[index].sub[2].lowTime=lt;
      }
      else
      {
         h=rates[0].high;ht=rates[0].time;l=rates[n-1].low;lt=rates[n-1].time;extreme=DBL_MAX;
         for(int j=0;j<n-1;j++)
         {
            if(rates[j].low<extreme){extreme=rates[j].low;extremeTime=rates[j].time;}
            if(rates[j+1].high-extreme>best)
            {
               h=rates[j+1].high;ht=rates[j+1].time;l=extreme;lt=extremeTime;best=h-l;
            }
         }
         waves[index].sub[1].high=rates[0].high;waves[index].sub[1].highTime=rates[0].time;
         waves[index].sub[1].low=l;waves[index].sub[1].lowTime=lt;
         waves[index].sub[2].high=h;waves[index].sub[2].highTime=ht;
         waves[index].sub[2].low=rates[n-1].low;waves[index].sub[2].lowTime=rates[n-1].time;
      }
      waves[index].sub[0].high=h;waves[index].sub[0].highTime=ht;
      waves[index].sub[0].low=l;waves[index].sub[0].lowTime=lt;
      for(int k=0;k<3;k++)
      {
         double a=waves[index].sub[k].high-waves[index].sub[k].low,parent=waves[index].amplitude;
         waves[index].sub[k].amplitude=a;
         int bars=MathAbs(iBarShift(_Symbol,PERIOD_M15,waves[index].sub[k].highTime)-iBarShift(_Symbol,PERIOD_M15,waves[index].sub[k].lowTime));
         waves[index].sub[k].duration=bars==0?0.0:(double)bars/n;
         waves[index].sub[k].parentRatio=(a==0.0 || parent==0.0)?0.0:(a>parent?-parent/a:a/parent);
      }
      waves[index].sub[0].relative=RelativeSize(waves[index].sub[1].amplitude,waves[index].sub[0].amplitude);
      waves[index].sub[1].relative=RelativeSize(waves[index].sub[2].amplitude,waves[index].sub[0].amplitude);
      waves[index].sub[2].relative=RelativeSize(waves[index].sub[2].amplitude,waves[index].sub[1].amplitude);
   }
   void Statistics(const int i)
   {
      waves[i].amplitude=RoundValue(MathAbs(waves[i+1].price-waves[i].price),_Digits);
      int bars=iBarShift(_Symbol,PERIOD_M15,waves[i+1].time)-iBarShift(_Symbol,PERIOD_M15,waves[i].time);
      waves[i].bars=bars==0?1:bars;
      waves[i].larger=waves[i].amplitude>waves[i+1].amplitude;
      waves[i].relation=waves[i].price>waves[i+2].price?1:(waves[i].price<waves[i+2].price?2:0);
      waves[i].meanAmplitude=mean==0.0 || waves[i].amplitude==0.0?0.0:RoundValue(mean/waves[i].amplitude,2);
      waves[i].barsRelative1=RelativeSize(waves[i].bars,waves[i+1].bars);
      waves[i].barsRelative2=RelativeSize(waves[i].bars,waves[i+2].bars);
      waves[i].speed=waves[i].amplitude/waves[i].bars;
      waves[i].speedMean=mean==0.0 || waves[i].speed==0.0?0.0:waves[i].speed/mean;
      waves[i].speedCap=MathMin(waves[i].speed/(_Point*300.0),1.0);
      waves[i].speedRelative=RelativeSize(waves[i].speed,waves[i+1].speed);
      waves[i].amplitudeRelative1=RelativeSize(waves[i].amplitude,waves[i+1].amplitude);
      waves[i].amplitudeRelative2=RelativeSize(waves[i].amplitude,waves[i+2].amplitude);
      SubWaves(i);
   }
   void Reverse(const double price,const datetime when)
   {
      for(int i=31;i>0;i--)waves[i]=waves[i-1];
      waves[1].up=!up;waves[1].price=RoundValue(price,_Digits);waves[1].time=when;
      Statistics(1);waves[0].up=up;Statistics(0);
   }
public:
   SWave waves[34];
   double mean;
   CWaveState(void){ZeroMemory(waves);up=false;peak=trough=0.0;peakTime=troughTime=0;}
   void Update(const int shift,const double average)
   {
      mean=average;threshold=mean*multiplier;
      double high=iHigh(_Symbol,PERIOD_M15,shift+1),low=iLow(_Symbol,PERIOD_M15,shift+1),range=high-low;
      datetime t=iTime(_Symbol,PERIOD_M15,shift+1);
      if(up)
      {
         if(high>peak){peak=high;peakTime=t;waves[0].price=peak;waves[0].time=t;if(range>threshold)low=iOpen(_Symbol,PERIOD_M15,shift);}
      }
      else if(trough>low)
      {
         trough=low;troughTime=t;waves[0].price=trough;waves[0].time=t;if(range>threshold)high=iOpen(_Symbol,PERIOD_M15,shift);
      }
      if(up && peak-low>threshold)
      {
         up=false;trough=low;troughTime=t;waves[0].price=trough;waves[0].time=t;Reverse(peak,peakTime);
      }
      else if(!up && high-trough>threshold)
      {
         up=true;peak=high;peakTime=t;waves[0].price=peak;waves[0].time=t;Reverse(trough,troughTime);
      }
      else {waves[0].up=up;Statistics(0);}
   }
   void Init(const double factor)
   {
      multiplier=factor;int n=iBars(_Symbol,PERIOD_M15),warm=n-301;
      mean=MeanRange(300,warm);threshold=mean*multiplier;
      for(int j=0;j<32;j++){waves[j].bars=0;waves[j].price=0.0;waves[j].time=0;waves[j].amplitude=1.0;}
      peak=iHigh(_Symbol,PERIOD_M15,n-1);trough=iLow(_Symbol,PERIOD_M15,n-1);
      for(int j=n-1;j>=1;j--)
      {
         if(peak-iLow(_Symbol,PERIOD_M15,j)>threshold){up=true;break;}
         if(iHigh(_Symbol,PERIOD_M15,j)-trough>threshold){up=false;break;}
      }
      for(int j=n-2;j>=1;j--)Update(j,j<warm?MeanRange(300,j):mean);
   }
   int Pattern(void)
   {
      double a=waves[1].price,b=waves[2].price,c=waves[3].price,d=waves[4].price;
      if(a>b)
      {
         if(a<=d)return 4;
         if(a>c)return b<=d?1:0;
         return (b>d?1:0)^3;
      }
      if(a>=d)return 9;
      if(c>a)return 5+(d<=b?1:0);
      return 7+(b<=d?1:0);
   }
   void Append(double &x[],int &p,const bool extra)
   {
      int pattern=Pattern();
      for(int k=0;k<10;k++)x[p++]=pattern==k?1.0:0.0;
      x[p++]=pattern;x[p++]=(double)waves[0].up;
      for(int i=0;i<6;i++)
      {
         x[p++]=(double)waves[i].larger;x[p++]=(double)waves[i].relation;
         x[p++]=RoundValue(waves[i].meanAmplitude,2);
         x[p++]=RoundValue(waves[i].amplitudeRelative1,2);x[p++]=RoundValue(waves[i].amplitudeRelative2,2);
         x[p++]=RoundValue(waves[i].barsRelative1,2);x[p++]=RoundValue(waves[i].barsRelative2,2);
         x[p++]=RoundValue(waves[i].speedMean,2);x[p++]=RoundValue(waves[i].speedRelative*10.0,2);
         if(extra && i<=2)for(int k=0;k<3;k++)
         {
            x[p++]=RoundValue(waves[i].sub[k].duration,2);x[p++]=RoundValue(waves[i].sub[k].relative,2);x[p++]=RoundValue(waves[i].sub[k].parentRatio,2);
         }
      }
   }
};

class CPriceFeatures
{
private:
   CWaveState states[3];
   int above,below;
   double lastSlope,lastWidth,lastResidual;
   double residuals[];
   void Regression(const datetime from,const datetime to,const ENUM_TIMEFRAMES tf,double &x[],int &p)
   {
      MqlRates fit[],all[];
      int n=CopyRates(_Symbol,tf,from,to,fit);
      int count=CopyRates(_Symbol,tf,from,iTime(_Symbol,tf,0),all);
      if(count>0)ArrayResize(residuals,count);
      if(n>=2)
      {
         vector med(n);
         for(int i=0;i<n;i++)med[i]=(fit[i].high+fit[i].low)*0.5;
         vector line=med.LinearRegression();
         lastSlope=line[1]-line[0];
         double upper=0.0,lower=0.0;
         for(int i=0;i<n;i++){upper=MathMax(upper,fit[i].high-line[i]);lower=MathMax(lower,line[i]-fit[i].low);}
         double end=line[n-1];int shift=iBarShift(_Symbol,tf,to);
         if(to!=iTime(_Symbol,tf,1) && shift>0)end+=shift*lastSlope;
         lastWidth=((upper+end)-(end-lower))*0.5;
         double value=line[0];
         for(int i=0;i<count;i++)
         {
            double center=(value-lower+upper+value)*0.5;
            double hi=all[i].high,lo=all[i].low;
            double selected=(hi+lo)*0.5;
            if(hi>center && lo>center)selected=hi;
            else if(hi<center && lo<center)selected=lo;
            lastResidual=lastWidth==0.0 || selected==center?0.0:(selected-center)/lastWidth;
            residuals[i]=lastResidual;
            if(lastWidth>0.0)
            {
               if((hi-center)/lastWidth>0.8)above=count-i;
               if((lo-center)/lastWidth< -0.8)below=count-i;
            }
            value+=lastSlope;
         }
      }
      if(count>0)lastResidual=residuals[count-1];
      double m=states[0].mean;
      x[p++]=RoundValue(lastSlope/m*10.0,2);
      x[p++]=RoundValue(m==0.0 || lastWidth==0.0?0.0:m/lastWidth*100.0,2);
      x[p++]=RoundValue(lastResidual,2);
      x[p++]=above>below?1.0:-1.0;
   }
public:
   CPriceFeatures(void):above(0),below(0),lastSlope(0),lastWidth(0),lastResidual(0){}
   void Init(void){for(int k=0;k<3;k++)states[k].Init(2.0*MathPow(2.0,k));}
   bool Calculate(double &x[])
   {
      ArrayResize(x,321);int p=0;
      double mean=MeanRange();
      for(int k=0;k<3;k++){states[k].Update(0,mean);states[k].Append(x,p,k==0);}
      for(int k=0;k<3;k++)
      {
         Regression(states[k].waves[1].time,states[k].waves[0].time,PERIOD_CURRENT,x,p);
         Regression(states[k].waves[2].time,states[k].waves[0].time,PERIOD_CURRENT,x,p);
         Regression(states[k].waves[3].time,states[k].waves[1].time,PERIOD_CURRENT,x,p);
         Regression(states[k].waves[4].time,states[k].waves[1].time,PERIOD_CURRENT,x,p);
         Regression(states[k].waves[5].time,states[k].waves[1].time,PERIOD_CURRENT,x,p);
      }
      const ENUM_TIMEFRAMES tfs[]={PERIOD_M15,PERIOD_H1,PERIOD_D1};
      for(int count=50;count<=200;count*=2)for(int k=0;k<3;k++)Regression(iTime(_Symbol,tfs[k],count),TimeCurrent(),tfs[k],x,p);
      NormalizeFeatures(x);
      return p==321;
   }
};

#resource "Models\\class0.onnx" as uchar class0_data[]
#resource "Models\\class1.onnx" as uchar class1_data[]
#resource "Models\\class2.onnx" as uchar class2_data[]
#resource "Models\\model0.onnx" as uchar model0_data[]
#resource "Models\\model1.onnx" as uchar model1_data[]
#resource "Models\\model2.onnx" as uchar model2_data[]
#resource "Models\\model3.onnx" as uchar model3_data[]
#resource "Models\\model4.onnx" as uchar model4_data[]
#resource "Models\\model5.onnx" as uchar model5_data[]
#resource "Models\\model6.onnx" as uchar model6_data[]
#resource "Models\\model7.onnx" as uchar model7_data[]
#resource "Models\\model8.onnx" as uchar model8_data[]
#resource "Models\\model9.onnx" as uchar model9_data[]
bool CNeuralSignals::Init(void)
{
   const long c[]={1,100},f[]={1,8,23},l[]={1,128,8},s[]={1,4,23};
   if(!Create(classifiers[0],class0_data,c,true))return false;
   if(!Create(classifiers[1],class1_data,c,true))return false;
   if(!Create(classifiers[2],class2_data,c,true))return false;
   if(!Create(filters[0],model0_data,f))return false;
   if(!Create(filters[1],model1_data,f))return false;
   if(!Create(filters[2],model2_data,f))return false;
   if(!Create(filters[3],model3_data,f))return false;
   if(!Create(filters[4],model4_data,l))return false;
   if(!Create(filters[5],model5_data,l))return false;
   if(!Create(filters[6],model6_data,s))return false;
   if(!Create(filters[7],model7_data,s))return false;
   if(!Create(filters[8],model8_data,s))return false;
   if(!Create(filters[9],model9_data,s))return false;
   maRegime=iMA(_Symbol,PERIOD_M15,245,0,MODE_SMA,PRICE_MEDIAN);
   atrRegime=iATR(_Symbol,PERIOD_M15,60);
   return maRegime!=INVALID_HANDLE && atrRegime!=INVALID_HANDLE;
}

#include <Trade/Trade.mqh>
#include <Trade/AccountInfo.mqh>
input group "Symbol: Gold(XAUUSD);  Timeframe: M15;"
input group "GMT Settings"
input ENUM_GMT_OFFSET InpGMT=GMT_15; // GMT offset
input group "Money Management"
input ENUM_MONEY_MODE Money_Management=MONEY_2; // Mode money management
input double Money_Lot_Percent=3.0; // Percent (recommended: 3%)
input double Money_Fix_Lots=1.0; // Fixed volume
input group "Setting"
input ulong Expert_MagicNumber=43011501; // Magic number
input string ExpertComment="Comment"; // Comment
input ENUM_POSITION_MODE ModePosition=POSITION_2; // Trade Type Control
input int InpMaxNumberOfPositionsInOneDirection=0; // Maximum number of positions in one direction (0-Unlimited)
input double InpCorrectDigitsAdjust=0.0; // Adjustment of digits
input group "Filter for opening a position by min distance from the open one"
input bool EnableOpenPositionDistance=false; // Enable position opening filter by distance
input double MinimumDistance=0.6; // Minimum distance from an open position (as a percentage of ATR)
input group "Breakeven by profit level in points"
input bool InpTS_Breakeven=false; // Enabled
input int InpTS_BreakevenTriggerPoints=139; // Trigger point (in pips)
input group "Trailing Stop"
input ENUM_TIMEFRAMES InpTSad_Timeframe=PERIOD_H1; // ATR Timeframe
input int InpTSad_ATR=96; // ATR period
input double InpTSad_MinPercent=0.6; // Minimum ATR multiplier (in percent)[0...1]
input double InpTSad_MaxPercent=2.0; // Maximum ATR multiplier (in percent)[0...2]
input double InpFixedPipsMultiplier=0.5;

CTrade trade;
CAccountInfo account;
CNeuralSignals signals;
CPriceFeatures priceFeatures;
datetime lastBar=0;
int atr360=INVALID_HANDLE,atrTrailing=INVALID_HANDLE;
double adjustedPoint;

double ATRValue(const int handle)
{
   double value[1];if(CopyBuffer(handle,0,1,1,value)!=1)return 0.0;return value[0];
}
double PriceBoundary(const bool high,const int count)
{
   vector values;values.CopyRates(_Symbol,PERIOD_CURRENT,high?COPY_RATES_HIGH:COPY_RATES_LOW,1,count);
   vector line=values.LinearRegression(),residuals=values-line;
   return line[line.Size()-1]+(high?residuals.Max():residuals.Min());
}
bool PositionAllowed(const int direction,const double price,const double atr)
{
   int count=0;double distance=DBL_MAX;
   for(int i=PositionsTotal()-1;i>=0;i--)
   {
      if(!PositionGetTicket(i) || PositionGetString(POSITION_SYMBOL)!=_Symbol || PositionGetInteger(POSITION_MAGIC)!=Expert_MagicNumber || PositionGetInteger(POSITION_TYPE)!=direction)continue;
      count++;
      distance=MathMin(distance,MathAbs(price-PositionGetDouble(POSITION_PRICE_OPEN)));
   }
   if(InpMaxNumberOfPositionsInOneDirection!=0 && count>=InpMaxNumberOfPositionsInOneDirection)return false;
   return !EnableOpenPositionDistance || distance>MinimumDistance*atr;
}
double Lots(const int direction,const double price,const double stop)
{
   double volume=Money_Fix_Lots,step=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);
   double min=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN),max=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX);
   if(Money_Management==2 || Money_Management==3)volume=account.MaxLotCheck(_Symbol,(ENUM_ORDER_TYPE)direction,price,Money_Lot_Percent);
   else if(Money_Management==1)
   {
      double profit;
      if(!OrderCalcProfit((ENUM_ORDER_TYPE)direction,_Symbol,1.0,price,stop,profit) || profit==0.0)return 0.0;
      volume=step*MathFloor(AccountInfoDouble(ACCOUNT_BALANCE)*Money_Lot_Percent/(-profit)/100.0/step);
      volume=MathMin(max,MathMax(min,volume));
   }
   if(Money_Management==3)
   {
      int losses=0;HistorySelect(TimeCurrent()-3*PeriodSeconds(PERIOD_W1),TimeCurrent());
      for(int i=HistoryDealsTotal()-1;i>=0;i--)
      {
         ulong deal=HistoryDealGetTicket(i);
         if(!deal || HistoryDealGetInteger(deal,DEAL_ENTRY)!=DEAL_ENTRY_OUT || HistoryDealGetString(deal,DEAL_SYMBOL)!=_Symbol || HistoryDealGetInteger(deal,DEAL_MAGIC)!=Expert_MagicNumber)continue;
         if(HistoryDealGetDouble(deal,DEAL_PROFIT)>0.0)break;
         losses++;
      }
      if(losses>=2)volume=RoundValue(volume-losses*volume/3.0,2);
      volume=MathMin(max,MathMax(min,step*RoundValue(volume/step,0)));
   }
   double limit=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_LIMIT);
   if(limit>0.0)
   {
      double used=0.0;
      for(int i=PositionsTotal()-1;i>=0;i--)if(PositionGetTicket(i) && PositionGetString(POSITION_SYMBOL)==_Symbol && PositionGetInteger(POSITION_TYPE)==direction)used+=PositionGetDouble(POSITION_VOLUME);
      for(int i=OrdersTotal()-1;i>=0;i--)if(OrderGetTicket(i) && OrderGetString(ORDER_SYMBOL)==_Symbol)
      {
         long type=OrderGetInteger(ORDER_TYPE);
         if((direction==0 && (type==ORDER_TYPE_BUY_LIMIT || type==ORDER_TYPE_BUY_STOP || type==ORDER_TYPE_BUY_STOP_LIMIT)) || (direction==1 && (type==ORDER_TYPE_SELL_LIMIT || type==ORDER_TYPE_SELL_STOP || type==ORDER_TYPE_SELL_STOP_LIMIT)))used+=OrderGetDouble(ORDER_VOLUME_CURRENT);
      }
      if(limit-used<volume)return 0.0;
   }
   return volume;
}
void Enter(const double atr)
{
   if(!PAI_CheckLicense(true))return;
   int direction=signals.direction;
   if((direction==0 && ModePosition==1) || (direction==1 && ModePosition==0))return;
   MqlTick tick;SymbolInfoTick(_Symbol,tick);
   double price=direction==0?tick.ask:tick.bid;
   if(!PositionAllowed(direction,price,atr))return;
   double stop=direction==0?price-atr*2.6:price+atr*2.6;
   double target=direction==0?200000.0:0.0;
   double stops=SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL)*_Point;
   bool valid=direction==0?(target-price>stops && price-stop>stops && price>stops+tick.ask-tick.bid+stop):(price-target>stops && stop-price>stops && stop-(tick.ask-tick.bid+stops)>price);
   if(!valid){Print(" Did not pass the test - check open");Print("CMyExpert::Open ",609);return;}
   double lots=Lots(direction,price,stop);
   if(lots==0.0){Print(" Did not pass the test - volume",lots);Print("CMyExpert::Open",621);return;}
   double margin;
   if(!OrderCalcMargin(ORDER_TYPE_BUY,_Symbol,lots,tick.ask,margin) || margin>AccountInfoDouble(ACCOUNT_MARGIN_FREE))
   {Print(" Did not pass the test -  money");Print("CMyExpert::Open",626);return;}
   stop=RoundValue(stop,_Digits);target=RoundValue(target,_Digits);
   if(!PAI_CheckLicense(true))return;
   bool sent=trade.PositionOpen(_Symbol,(ENUM_ORDER_TYPE)direction,lots,price,stop,target,ExpertComment);
   if(!sent)Print("ask ",tick.ask," bid ",tick.bid," PRICE_OPEN ",price," Code = ",GetLastError());
   if(!MQLInfoInteger(MQL_OPTIMIZATION))Print(trade.ResultRetcodeDescription());
}
void ModifyStops(const double buy,const double sell,const bool profitOnly)
{
   if(!PAI_CheckLicense(true))return;
   MqlTick tick;SymbolInfoTick(_Symbol,tick);
   double stops=SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL)*_Point,freeze=SymbolInfoInteger(_Symbol,SYMBOL_TRADE_FREEZE_LEVEL)*_Point;
   for(int i=PositionsTotal()-1;i>=0;i--)
   {
      ulong ticket=PositionGetTicket(i);
      if(!ticket || PositionGetString(POSITION_SYMBOL)!=_Symbol || PositionGetInteger(POSITION_MAGIC)!=Expert_MagicNumber)continue;
      double old=PositionGetDouble(POSITION_SL),opened=PositionGetDouble(POSITION_PRICE_OPEN),target=PositionGetDouble(POSITION_TP),sl=old;
      bool update=false;
      if(PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY)
      {
         double candidate=RoundValue(buy-(adjustedPoint+adjustedPoint),_Digits);
         if(buy!=0.0 && tick.bid-old>freeze && candidate>old && tick.bid-candidate>stops && (!profitOnly || candidate>opened)){sl=candidate;update=true;}
         if(InpTS_Breakeven && tick.bid-opened>InpTS_BreakevenTriggerPoints*adjustedPoint && (sl==0.0 || opened>sl)){sl=RoundValue(opened,_Digits);update=true;}
      }
      else
      {
         double candidate=RoundValue(sell+adjustedPoint+adjustedPoint+SymbolInfoInteger(_Symbol,SYMBOL_SPREAD)*_Point,_Digits);
         if(sell!=0.0 && old-tick.ask>freeze && old>candidate && candidate-tick.ask>stops && (!profitOnly || opened>candidate)){sl=candidate;update=true;}
         if(InpTS_Breakeven && opened-tick.ask>InpTS_BreakevenTriggerPoints*adjustedPoint && (sl==0.0 || sl>opened)){sl=RoundValue(opened,_Digits);update=true;}
      }
      if(!PAI_CheckLicense(true))return;
      if(update && sl!=old && !trade.PositionModify(ticket,sl,target))
      {
         if(!MQLInfoInteger(MQL_OPTIMIZATION))Print(trade.ResultRetcodeDescription());
         Print(" ask ",RoundValue(tick.ask,_Digits)," bid ",RoundValue(tick.bid,_Digits));
      }
   }
}
void Manage(const double atr,const double &x[])
{
   int pair=signals.classChart*8+signals.classH1;
   if(pair<0 || pair>=64)return;
   if(PositionsTotal()>0)
   {
      double factor=ExitFactorTable[pair]*atr;
      ModifyStops(PriceBoundary(false,ExitWindowTable[pair])-factor,PriceBoundary(true,ExitWindowTable[pair])+factor,false);
   }
   int c=signals.Classify(2,PERIOD_CURRENT);
   if(c<0 || c>=32)return;
   vector h,l;
   h.CopyRates(_Symbol,PERIOD_CURRENT,COPY_RATES_HIGH,1,BuyMeanWindows[c]);
   l.CopyRates(_Symbol,PERIOD_CURRENT,COPY_RATES_LOW,1,SellMeanWindows[c]);
   ModifyStops(h.Mean(),l.Mean(),true);
   double trailing=ATRValue(atrTrailing);
   double minDistance=trailing*MathMax(0.0,InpTSad_MinPercent-0.5),maxDistance=trailing*MathMax(0.1,InpTSad_MaxPercent-0.5);
   int group=TrailGroupTable[pair];double a=0.0,b=0.0;
   for(int j=0;j<3;j++){a+=x[BuyIndices[group*3+j]]*BuyWeights[group*3+j];b+=x[SellIndices[group*3+j]]*SellWeights[group*3+j];}
   a/=3.0;b/=3.0;
   double buy=iHigh(_Symbol,PERIOD_CURRENT,iHighest(_Symbol,PERIOD_CURRENT,MODE_HIGH,4,0))-((a+1.0)*maxDistance+minDistance);
   double sell=iLow(_Symbol,PERIOD_CURRENT,iLowest(_Symbol,PERIOD_CURRENT,MODE_LOW,4,0))+((b+1.0)*maxDistance+minDistance);
   ModifyStops(buy,sell,true);
}
int DetectGMT()
{
   int votes[25];ArrayInitialize(votes,0);int total=0;
   for(int week=0;week<12;week++)
   {
      datetime start=iTime(_Symbol,PERIOD_W1,week),earliest=start;
      if(start<=0)continue;
      int n=MathMin(iBars(_Symbol,PERIOD_H1),5000);
      for(int j=0;j<n;j++){datetime t=iTime(_Symbol,PERIOD_H1,j);if(t<=0)break;if(t>=start && t<=start+172800)earliest=t;}
      MqlDateTime dt;TimeToStruct(earliest,dt);
      int value=dt.hour+(dt.day_of_week==1?24:0)-22;
      while(value>12)value-=24;while(value< -12)value+=24;
      votes[value+12]++;total++;
   }
   int best=0;for(int j=1;j<25;j++)if(votes[j]>votes[best])best=j;
   PrintFormat("GMT Auto: GMT%+d | confidence %.1f%% | votes %d/%d",best-12,total>0?100.0*votes[best]/total:0.0,votes[best],total);
   return best-12;
}
void StartupInfo()
{
   if(MQLInfoInteger(MQL_OPTIMIZATION))return;
   Print("OnInit start");
   Print("TERMINAL_BUILD = ",TerminalInfoInteger(TERMINAL_BUILD));
   Print("TERMINAL_CONNECTED = ",(bool)TerminalInfoInteger(TERMINAL_CONNECTED));
   Print("TERMINAL_TRADE_ALLOWED = ",(bool)TerminalInfoInteger(TERMINAL_TRADE_ALLOWED));
   Print("MQL_TRADE_ALLOWED = ",(bool)MQLInfoInteger(MQL_TRADE_ALLOWED));
   Print("ACCOUNT_TRADE_ALLOWED = ",(bool)AccountInfoInteger(ACCOUNT_TRADE_ALLOWED));
   Print("ACCOUNT_TRADE_EXPERT = ",(bool)AccountInfoInteger(ACCOUNT_TRADE_EXPERT));
   Print("TERMINAL_OPENCL_SUPPORT = ",TerminalInfoInteger(TERMINAL_OPENCL_SUPPORT));
   Print("TERMINAL_VPS = ",(bool)TerminalInfoInteger(TERMINAL_VPS));
   Print("MQL_LICENSE_TYPE = ",MQLInfoInteger(MQL_LICENSE_TYPE));
   Print("ACCOUNT_HEDGE_ALLOWED = ",(bool)AccountInfoInteger(ACCOUNT_HEDGE_ALLOWED));
   Print("ACCOUNT_TRADE_MODE = ",AccountInfoInteger(ACCOUNT_TRADE_MODE));
   Print("ACCOUNT_COMPANY = ",AccountInfoString(ACCOUNT_COMPANY));
   Print("ACCOUNT_SERVER = ",AccountInfoString(ACCOUNT_SERVER));
   Print("ACCOUNT_CURRENCY = ",AccountInfoString(ACCOUNT_CURRENCY));
   Print("ACCOUNT_LEVERAGE = ",AccountInfoInteger(ACCOUNT_LEVERAGE));
   Print("ACCOUNT_CURRENCY_DIGITS = ",AccountInfoInteger(ACCOUNT_CURRENCY_DIGITS));
   Print("Adjusted point = ",adjustedPoint);
}
int OnInit()
{
   if(!PAI_CheckLicense(false))return INIT_FAILED;
   TesterHideIndicators(true);
   if(!signals.Init())return INIT_FAILED;
   int correction=(_Digits==3 || _Digits==5)?10:1;
   if(StringFind(_Symbol,"XAU")>=0)correction=_Digits==2?10:100;
   adjustedPoint=_Point*correction*(InpCorrectDigitsAdjust==0.0?1.0:InpCorrectDigitsAdjust);
   StartupInfo();
   trade.SetExpertMagicNumber(Expert_MagicNumber);trade.LogLevel(LOG_LEVEL_ALL);trade.SetTypeFillingBySymbol(_Symbol);
   atr360=iATR(_Symbol,PERIOD_H1,360);atrTrailing=iATR(_Symbol,InpTSad_Timeframe,InpTSad_ATR);
   if(atr360==INVALID_HANDLE || atrTrailing==INVALID_HANDLE)return INIT_FAILED;
   priceFeatures.Init();if(InpGMT==15)DetectGMT();else Print("GMT Offset ",(int)InpGMT);
   Print("OnInit Ok");return INIT_SUCCEEDED;
}
void OnTick()
{
   if(!PAI_CheckLicense(true))return;
   datetime closed=iTime(_Symbol,PERIOD_CURRENT,1);if(closed<=lastBar)return;lastBar=closed;
   double x[];if(!priceFeatures.Calculate(x))return;
   double atr=ATRValue(atr360);
   if(signals.Signal())Enter(atr);
   Manage(atr,x);
}
void OnDeinit(const int reason)
{
   if(!MQLInfoInteger(MQL_OPTIMIZATION))Print("Reason code = ",reason);
   signals.Release();if(atr360!=INVALID_HANDLE)IndicatorRelease(atr360);if(atrTrailing!=INVALID_HANDLE)IndicatorRelease(atrTrailing);
}
double OnTester()
{
   double total=TesterStatistics((ENUM_STATISTICS)28),profit=TesterStatistics((ENUM_STATISTICS)2);
   if(total<=0.0)return 0.0;
   return TesterStatistics((ENUM_STATISTICS)29)/total*profit+MathAbs(TesterStatistics((ENUM_STATISTICS)23))*profit*0.01;
}

