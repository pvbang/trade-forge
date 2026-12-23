//+------------------------------------------------------------------+
//| DashPreview.mq5 — visual preview of the Forge HUD (tester-only)  |
//+------------------------------------------------------------------+
#include "../Forge/modules/Dashboard.mqh"
CDashboard g_dash;
int g_phase = 0;
int OnInit()
{
   g_dash.Init(true, 14, 24);
   g_dash.ForceInTester(true);
   EventSetTimer(1);
   return INIT_SUCCEEDED;
}
void OnTick()
{
   DashState st;
   st.valid = true;
   st.symbol = "XAUUSD+"; st.tf = "M15"; st.engines = "MULTI-ENGINE";
   st.equity = 10432.50; st.balance = 10388.72; st.dayStart = 10388.72;
   st.dayPnlUsd = 43.78; st.dayPnlPct = 0.42; st.ddTodayPct = 0.31; st.worstDailyDD = 0.85; st.maxEqDD = 1.20;
   st.spreadPts = 9; st.atrPts = 520;
   st.riskPct = 0.5; st.maxTotalRisk = 2.0; st.dailySoft = 3.5; st.dailyHard = 4.0; st.maxOverall = 7.5; st.profitTarget = 0;
   st.tradesToday = 3; st.serverTime = TimeCurrent();
   int h = g_phase % 24;
   if(h >= 7 && h < 12) st.sessionId = 1; else if(h >= 12 && h < 16) st.sessionId = 2; else if(h >= 16 && h < 21) st.sessionId = 3; else if(h >= 21) st.sessionId = 4; else st.sessionId = 0;
   st.hasPos = true; st.posDir = 1; st.posVol = 0.08; st.posEntry = 2345.67; st.posSl = 2340.00; st.posTp = 0;
   st.posPnl = 12.30; st.posR = 0.42; st.posTag = "TREND";
   st.statusKind = 0; st.status = "LIVE";
   st.useTrend = true; st.useSweep = false; st.useOrb = false; st.useTLimit = false;
   g_dash.SetState(st);
}
void OnTimer()
{
   g_phase++;
   g_dash.Render();
}
void OnDeinit(const int reason) { EventKillTimer(); g_dash.Clear(); }
