struct STesterPosition
{
   ulong id;long magic,reason;
   datetime opened,closed;
   double openPrice,closePrice,volume,swap,commission;
   bool isSell;
};
struct DailyEquity {datetime day;double balance,equity,low,high;};
DailyEquity equityDays[];
datetime exportStart=0;
bool captureTester=false,propFileStarted=false;
void SampleEquity()
{
   if(!captureTester)return;
   datetime end=TimeCurrent(),day=end-end%86400;int i=ArraySize(equityDays)-1;
   double equity=AccountInfoDouble(ACCOUNT_EQUITY);
   if(i<0 || equityDays[i].day!=day){
      i++;if(ArrayResize(equityDays,i+1,365)!=i+1)return;
      equityDays[i].day=day;equityDays[i].low=equityDays[i].high=equity;
   }
   equityDays[i].balance=AccountInfoDouble(ACCOUNT_BALANCE);equityDays[i].equity=equity;
   equityDays[i].low=MathMin(equityDays[i].low,equity);equityDays[i].high=MathMax(equityDays[i].high,equity);
}
void ExportPropStop(int reason,double pct,double base)
{
   if(!captureTester)return;
   int flags=FILE_ANSI|FILE_WRITE|FILE_CSV;
   if(propFileStarted)flags|=FILE_READ;
   int h=FileOpen("Bober_PropLog.csv",flags,';');
   if(h==INVALID_HANDLE)return;
   if(propFileStarted)FileSeek(h,0,SEEK_END);else FileWrite(h,"time","event","loss_pct","day_base","equity","balance");
   FileWrite(h,TimeToString(TimeCurrent(),TIME_DATE|TIME_MINUTES),"STOP "+IntegerToString(reason),DoubleToString(pct,2),DoubleToString(base,2),DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY),2),DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE),2));
   FileClose(h);propFileStarted=true;
}
string Stat(ENUM_STATISTICS key,int places){return DoubleToString(TesterStatistics(key),places);}
int Csv(string prefix,string name){return FileOpen(prefix+"_"+name+".csv",FILE_WRITE|FILE_ANSI|FILE_CSV,';');}
void ExportTester(const STesterPosition &rows[],int count,double perUnit)
{
   if(!captureTester)return;
   string stem=StringFormat("Bober_%s_Mode%d",_Symbol,activeStrategy.g_activeMode);
   int seq=1,h=FileOpen(stem+"_seq.txt",FILE_READ|FILE_TXT|FILE_ANSI);
   if(h!=INVALID_HANDLE){seq=MathMax(1,(int)StringToInteger(FileReadString(h))+1);FileClose(h);}
   h=FileOpen(stem+"_seq.txt",FILE_WRITE|FILE_TXT|FILE_ANSI);if(h!=INVALID_HANDLE){FileWrite(h,IntegerToString(seq));FileClose(h);}
   string prefix=stem+StringFormat("_r%02d",seq);
   h=Csv(prefix,"Trades");
   if(h!=INVALID_HANDLE){
      FileWrite(h,"PosID","Magic","Symbol","Side","OpenTime","OpenPrice","Volume","CloseTime","ClosePrice","Profit","Swap","Commission","NetProfit","ReasonClose","Balance");
      double running=TesterStatistics(STAT_INITIAL_DEPOSIT);
      for(int i=0;i<count;i++){
         STesterPosition r=rows[i];if(r.openPrice<=0 || r.volume<=0)continue;
         double gross=(r.closePrice-r.openPrice)*(r.isSell?-1:1)*r.volume*perUnit;
         double net=gross+r.swap+r.commission;running+=net;
         FileWrite(h,r.id,r.magic,_Symbol,r.isSell?"SELL":"BUY",TimeToString(r.opened,TIME_DATE|TIME_SECONDS),DoubleToString(r.openPrice,_Digits),DoubleToString(r.volume,2),TimeToString(r.closed,TIME_DATE|TIME_SECONDS),DoubleToString(r.closePrice,_Digits),DoubleToString(gross,2),DoubleToString(r.swap,2),DoubleToString(r.commission,2),DoubleToString(net,2),r.reason,DoubleToString(running,2));
      }
      FileClose(h);
   }
   h=Csv(prefix,"Equity");if(h!=INVALID_HANDLE){
      FileWrite(h,"Date","Balance","EquityClose","EquityMin","EquityMax");
      for(int i=0;i<ArraySize(equityDays);i++){DailyEquity d=equityDays[i];FileWrite(h,TimeToString(d.day,TIME_DATE),DoubleToString(d.balance,2),DoubleToString(d.equity,2),DoubleToString(d.low,2),DoubleToString(d.high,2));}
      FileClose(h);
   }
   h=Csv(prefix,"Stats");if(h!=INVALID_HANDLE){
      FileWrite(h,"NetProfit","BalDDpct","BalDDrelPct","EqDDpct","EqDDrelPct","PF","Trades","WinTrades","Sharpe","Recovery","InitialDeposit");
      FileWrite(h,Stat(STAT_PROFIT,2),Stat(STAT_BALANCEDD_PERCENT,2),Stat(STAT_BALANCE_DDREL_PERCENT,2),Stat(STAT_EQUITYDD_PERCENT,2),Stat(STAT_EQUITY_DDREL_PERCENT,2),Stat(STAT_PROFIT_FACTOR,3),Stat(STAT_TRADES,0),Stat(STAT_PROFIT_TRADES,0),Stat(STAT_SHARPE_RATIO,3),Stat(STAT_RECOVERY_FACTOR,3),Stat(STAT_INITIAL_DEPOSIT,2));FileClose(h);
   }
   h=Csv(prefix,"Settings");if(h==INVALID_HANDLE)return;
   FileWrite(h,"key","value");FileWrite(h,"ea_version","5.15");FileWrite(h,"run_seq",seq);FileWrite(h,"symbol",_Symbol);FileWrite(h,"period_min",PeriodSeconds()/60);
   FileWrite(h,"mode_index",activeStrategy.g_activeMode);FileWrite(h,"mode_name",activeStrategy.GetModeName(activeStrategy.g_activeMode));FileWrite(h,"test_start",TimeToString(exportStart,TIME_DATE|TIME_SECONDS));
   FileWrite(h,"inp_lot_percent",DoubleToString(Inp_Lot_Percent,4));FileWrite(h,"inp_trailing_pct","0.0300");FileWrite(h,"inp_trail_per_bar","false");FileWrite(h,"inp_be_ontick",InpBeOnTick?"true":"false");FileWrite(h,"inp_trail_bars","0");
   int sm=MathMax(0,MathMin(6,InpSmoothing));FileWrite(h,"inp_smoothing",IntegerToString(sm)+" "+panelProtectionNames[sm]);FileWrite(h,"inp_deov_mode","0 Park");
   FileWrite(h,"inp_deoverlap","0.300");FileWrite(h,"inp_deoverlap_push","0.500");FileWrite(h,"inp_use_momentum_filter","false");FileWrite(h,"eff_mom_thr","0.0000");FileWrite(h,"inp_thr_start","6.0");FileWrite(h,"inp_thr_end","14.0");FileWrite(h,"inp_thr_floor","0.30");
   FileWrite(h,"inp_ml_threshold","-0.000008");FileWrite(h,"inp_ml_leg_weight","1.00");FileWrite(h,"inp_ml_gate_legs","0");
   FileWrite(h,"eff_offset_on","false");FileWrite(h,"eff_be",DoubleToString(activeStrategy.g_smoothCoeff,4));
   FileWrite(h,"sm_offset_fires","0");FileWrite(h,"spread_points",SymbolInfoInteger(_Symbol,SYMBOL_SPREAD));FileWrite(h,"contract",DoubleToString(SymbolInfoDouble(_Symbol,SYMBOL_TRADE_CONTRACT_SIZE),2));FileWrite(h,"tick_value",DoubleToString(SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_VALUE),6));FileWrite(h,"tick_size",DoubleToString(SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE),6));FileWrite(h,"digits",_Digits);
   string keys[]={"initial_deposit","trades","deals","profit","gross_profit","gross_loss","profit_factor","expected_payoff","sharpe","recovery","balance_dd","balance_ddrel_pct","equity_dd","equity_ddrel_pct","long_trades","short_trades","profit_trades","loss_trades","won_long","won_short"};
   ENUM_STATISTICS props[]={STAT_INITIAL_DEPOSIT,STAT_TRADES,STAT_DEALS,STAT_PROFIT,STAT_GROSS_PROFIT,STAT_GROSS_LOSS,STAT_PROFIT_FACTOR,STAT_EXPECTED_PAYOFF,STAT_SHARPE_RATIO,STAT_RECOVERY_FACTOR,STAT_BALANCE_DD,STAT_BALANCE_DDREL_PERCENT,STAT_EQUITY_DD,STAT_EQUITY_DDREL_PERCENT,STAT_LONG_TRADES,STAT_SHORT_TRADES,STAT_PROFIT_TRADES,STAT_LOSS_TRADES,STAT_PROFIT_LONGTRADES,STAT_PROFIT_SHORTTRADES};
   int decimals[]={2,0,0,2,2,2,3,2,3,3,2,2,2,2,0,0,0,0,0,0};
   for(int i=0;i<ArraySize(keys);i++)FileWrite(h,"stat_"+keys[i],Stat(props[i],decimals[i]));FileClose(h);
}
