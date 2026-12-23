//+------------------------------------------------------------------+
//| Dashboard.mqh — live chart status (disabled in Tester)           |
//+------------------------------------------------------------------+
#ifndef FORGE_DASH_MQH
#define FORGE_DASH_MQH

class CDashboard
{
private:
   bool m_enabled;
public:
   void Init(bool enabled) { m_enabled = enabled; }
   void Update(string text)
   {
      if(!m_enabled) return;
      if(MQLInfoInteger(MQL_TESTER)) return;
      Comment(text);
   }
   void Clear()
   {
      if(!m_enabled) return;
      if(MQLInfoInteger(MQL_TESTER)) return;
      Comment("");
   }
};

#endif
