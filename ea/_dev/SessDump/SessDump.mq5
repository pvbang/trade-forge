#property copyright "research"
void OnTick()
{
   static bool done=false;
   if(done) return; done=true;
   for(int d=0; d<7; d++)
   {
      for(uint k=0; k<4; k++)
      {
         datetime f=0,t=0;
         if(SymbolInfoSessionTrade(_Symbol, (ENUM_DAY_OF_WEEK)d, k, f, t))
            PrintFormat("SESS_TRADE dow=%d idx=%d from=%s to=%s", d, k, TimeToString(f, TIME_MINUTES), TimeToString(t, TIME_MINUTES));
      }
      for(uint k=0; k<4; k++)
      {
         datetime f=0,t=0;
         if(SymbolInfoSessionQuote(_Symbol, (ENUM_DAY_OF_WEEK)d, k, f, t))
            PrintFormat("SESS_QUOTE dow=%d idx=%d from=%s to=%s", d, k, TimeToString(f, TIME_MINUTES), TimeToString(t, TIME_MINUTES));
      }
   }
   PrintFormat("SESS_MODE trade_mode=%d trade_allowed=%d", (int)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE), (int)TerminalInfoInteger(TERMINAL_TRADE_ALLOWED));
}
