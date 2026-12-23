//+------------------------------------------------------------------+
//| RiskSizer.mqh — equity-risk based lot sizing with floor rounding |
//+------------------------------------------------------------------+
#ifndef FORGE_RISKSIZER_MQH
#define FORGE_RISKSIZER_MQH

class CRiskSizer
{
public:
   // Lot for given entry/sl with riskPct of chosen equity base.
   double CalcLot(int dir, double entry, double sl, double riskPct, double &riskMoneyOut)
   {
      riskMoneyOut = 0;
      double dist = MathAbs(entry - sl);
      if(dist <= 0) return 0;
      double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
      double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
      if(tickSize <= 0 || tickValue <= 0) return 0;
      double balance = AccountInfoDouble(ACCOUNT_BALANCE);
      double equity  = AccountInfoDouble(ACCOUNT_EQUITY);
      double base = MathMin(balance, equity);
      if(base <= 0) base = equity;
      double riskMoney = base * riskPct / 100.0;
      double lossPerLot = (dist / tickSize) * tickValue;
      if(lossPerLot <= 0) return 0;
      double lot = riskMoney / lossPerLot;
      double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
      double minv = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
      double maxv = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
      if(step <= 0) step = 0.01;
      lot = MathFloor(lot / step + 1e-9) * step;
      lot = NormalizeDouble(lot, 2);
      if(lot < minv) lot = 0; // reject instead of over-risking
      if(lot > maxv) lot = maxv;
      if(lot <= 0) return 0;
      // margin check
      ENUM_ORDER_TYPE ot = (dir > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      double margin = 0;
      double price = (dir > 0) ? SymbolInfoDouble(_Symbol, SYMBOL_ASK) : SymbolInfoDouble(_Symbol, SYMBOL_BID);
      if(!OrderCalcMargin(ot, _Symbol, lot, price, margin)) return 0;
      double freeMargin = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
      if(margin > freeMargin * 0.8)
      {
         if(margin <= 0) return 0;
         lot = MathFloor(lot * (freeMargin * 0.8 / margin) / step) * step;
         lot = NormalizeDouble(lot, 2);
         if(lot < minv) return 0;
      }
      riskMoneyOut = lot * lossPerLot;
      return lot;
   }
};

#endif
