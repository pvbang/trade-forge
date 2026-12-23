//+------------------------------------------------------------------+
//| GuardTest.mq5 — unit tests for Forge modules inside MT5 Tester   |
//+------------------------------------------------------------------+
#property copyright "TradeForge tests"
#property version   "1.00"

#include "../Forge/modules/Common.mqh"
#include "../Forge/modules/AccountGuard.mqh"
#include "../Forge/modules/RiskSizer.mqh"
#include "../Forge/modules/ExecutionEngine.mqh"
#include "../Forge/modules/ExitManager.mqh"

int g_pass = 0, g_fail = 0;

void Check(string name, bool cond, string detail="")
{
   if(cond) { g_pass++; PrintFormat("TEST PASS %s %s", name, detail); }
   else     { g_fail++; PrintFormat("TEST FAIL %s %s", name, detail); }
}

void TestGuard()
{
   // 1 soft stop
   {
      CAccountGuard g; g.Init(900001, 3.5, 4.0, 7.5, 0, 0, 0);
      g.Restore(D'2026.01.06 10:00:00', 10000, 10000, false);
      bool canOpen=true, flatten=false, stop=false;
      g.Update(D'2026.01.06 12:00:00', 9640, 10000, false, canOpen, flatten, stop);
      Check("guard_soft_stop", (!canOpen && !flatten && !stop), StringFormat("canOpen=%d flatten=%d", canOpen, flatten));
   }
   // 2 hard stop
   {
      CAccountGuard g; g.Init(900002, 3.5, 4.0, 7.5, 0, 0, 0);
      g.Restore(D'2026.01.06 10:00:00', 10000, 10000, false);
      bool canOpen=true, flatten=false, stop=false;
      g.Update(D'2026.01.06 12:00:00', 9590, 10000, false, canOpen, flatten, stop);
      Check("guard_hard_stop", (!canOpen && flatten && !stop), StringFormat("canOpen=%d flatten=%d", canOpen, flatten));
   }
   // 3 day reset
   {
      CAccountGuard g; g.Init(900003, 3.5, 4.0, 7.5, 0, 0, 0);
      g.Restore(D'2026.01.06 10:00:00', 10000, 10000, false);
      bool canOpen=true, flatten=false, stop=false;
      g.Update(D'2026.01.06 12:00:00', 9590, 10000, false, canOpen, flatten, stop);
      g.Update(D'2026.01.07 10:00:00', 9590, 10000, false, canOpen, flatten, stop);
      Check("guard_day_reset", (canOpen && !flatten && !stop), StringFormat("canOpen=%d flatten=%d", canOpen, flatten));
   }
   // 4 overall stop
   {
      CAccountGuard g; g.Init(900004, 3.5, 4.0, 7.5, 0, 0, 0);
      g.Restore(D'2026.01.06 10:00:00', 10000, 10000, false);
      bool canOpen=true, flatten=false, stop=false;
      g.Update(D'2026.01.06 12:00:00', 9240, 10000, false, canOpen, flatten, stop);
      Check("guard_overall_stop", (!canOpen && flatten && stop), StringFormat("canOpen=%d flatten=%d stop=%d", canOpen, flatten, stop));
   }
   // 5 profit target
   {
      CAccountGuard g; g.Init(900005, 3.5, 4.0, 7.5, 10.0, 0, 0);
      g.Restore(D'2026.01.06 10:00:00', 10000, 10000, false);
      bool canOpen=true, flatten=false, stop=false;
      g.Update(D'2026.01.06 12:00:00', 11050, 10000, false, canOpen, flatten, stop);
      Check("guard_profit_target", (!canOpen && flatten && g.TargetReached()), StringFormat("canOpen=%d flatten=%d", canOpen, flatten));
   }
   // 6 persistence across restart (same day)
   {
      long magic = 900006;
      CAccountGuard g1; g1.Init(magic, 3.5, 4.0, 7.5, 0, 0, 0);
      g1.Restore(D'2026.01.06 10:00:00', 10000, 10000, true);
      bool canOpen=true, flatten=false, stop=false;
      g1.Update(D'2026.01.06 11:00:00', 9750, 10000, true, canOpen, flatten, stop);
      // simulate restart: new instance
      CAccountGuard g2; g2.Init(magic, 3.5, 4.0, 7.5, 0, 0, 0);
      g2.Restore(D'2026.01.06 12:00:00', 9750, 10000, true);
      bool ok = (MathAbs(g2.DayStartEquity() - 10000.0) < 0.01);
      g2.Update(D'2026.01.06 12:05:00', 9590, 10000, true, canOpen, flatten, stop);
      Check("guard_restart_persist", ok && flatten, StringFormat("dayStart=%.2f flatten=%d", g2.DayStartEquity(), flatten));
      // clean GV
      GlobalVariableDel(StringFormat("FG_%I64d_INITBAL", magic));
      GlobalVariableDel(StringFormat("FG_%I64d_DAYKEY", magic));
      GlobalVariableDel(StringFormat("FG_%I64d_DAYEQ", magic));
      GlobalVariableDel(StringFormat("FG_%I64d_DAYMIN", magic));
      GlobalVariableDel(StringFormat("FG_%I64d_PEAK", magic));
      GlobalVariableDel(StringFormat("FG_%I64d_STOPPED", magic));
      GlobalVariableDel(StringFormat("FG_%I64d_TARGET", magic));
   }
   // 7 soft stop blocks until next day only
   {
      CAccountGuard g; g.Init(900007, 3.5, 4.0, 7.5, 0, 0, 0);
      g.Restore(D'2026.01.06 10:00:00', 10000, 10000, false);
      bool canOpen=true, flatten=false, stop=false;
      g.Update(D'2026.01.06 12:00:00', 9600, 10000, false, canOpen, flatten, stop);
      bool blocked = !canOpen;
      g.Update(D'2026.01.07 02:00:00', 9600, 10000, false, canOpen, flatten, stop);
      Check("guard_soft_resets_next_day", blocked && canOpen, StringFormat("blocked=%d nextCanOpen=%d", blocked, canOpen));
   }
}

void TestTime()
{
   // winter: server UTC+2; summer: server UTC+3
   Check("tz_winter_utc2", ServerToUtc(D'2026.01.15 10:00:00', 2) == D'2026.01.15 08:00:00', TimeToString(ServerToUtc(D'2026.01.15 10:00:00', 2)));
   Check("tz_summer_utc3", ServerToUtc(D'2026.07.15 10:00:00', 2) == D'2026.07.15 07:00:00', TimeToString(ServerToUtc(D'2026.07.15 10:00:00', 2)));
   // EU DST starts 2026-03-29 01:00 UTC => after that server = UTC+3
   Check("tz_on_dst_start_day_after_0100utc", ServerToUtc(D'2026.03.29 10:00:00', 2) == D'2026.03.29 07:00:00', TimeToString(ServerToUtc(D'2026.03.29 10:00:00', 2)));
   Check("tz_before_dst_start_day_early", ServerToUtc(D'2026.03.29 02:30:00', 2) == D'2026.03.29 00:30:00', TimeToString(ServerToUtc(D'2026.03.29 02:30:00', 2)));
   Check("tz_after_dst", ServerToUtc(D'2026.03.30 10:00:00', 2) == D'2026.03.30 07:00:00', TimeToString(ServerToUtc(D'2026.03.30 10:00:00', 2)));
   Check("tz_after_oct_dst", ServerToUtc(D'2026.10.26 10:00:00', 2) == D'2026.10.26 08:00:00', TimeToString(ServerToUtc(D'2026.10.26 10:00:00', 2)));
   Check("dow_check", DayOfWeek(D'2026.01.06 12:00:00') == 2, IntegerToString(DayOfWeek(D'2026.01.06 12:00:00')));
}

void TestExecutionAndRisk()
{
   CExecutionEngine ex;
   ex.Init(910001, 40, "GT");
   Check("exec_filling_ioc", ex.Filling() == ORDER_FILLING_IOC, IntegerToString((int)ex.Filling()));

   CRiskSizer rs;
   double riskMoney = 0;
   double lot = rs.CalcLot(1, 4000.0, 3990.0, 0.5, riskMoney);
   Check("risk_lot_0p05", MathAbs(lot - 0.05) < 1e-9, StringFormat("lot=%.2f risk=%.2f", lot, riskMoney));
   double lot2 = rs.CalcLot(1, 4000.0, 3999.9, 0.5, riskMoney);
   Check("risk_lot_clamped_positive", lot2 > 0.05 && lot2 <= 100.0, StringFormat("lot=%.2f", lot2));
   double lot3 = rs.CalcLot(1, 4000.0, 1000.0, 0.5, riskMoney);
   Check("risk_lot_reject_too_wide", lot3 == 0.0, StringFormat("lot=%.2f", lot3));
}

void TestExitAndRestart()
{
   CExecutionEngine ex;
   ex.Init(920001, 40, "GT");
   CExitManager em;
   em.Init(PERIOD_M15, 0.0, 0.0, 0.5, 2.0, 20, 0.0, 0.5, 96);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double sl = ask - 10.0;
   ulong pos = ex.OpenPosition(1, 0.01, sl, 0.0, "T1");
   Check("exit_open_pos", pos > 0, StringFormat("pos=%I64u rc=%u", pos, ex.Trade().ResultRetcode()));
   if(pos > 0)
   {
      // simulate restart: fresh ExitManager with no registered state
      CExitManager em2;
      em2.Init(PERIOD_M15, 0.0, 0.0, 0.5, 2.0, 20, 0.0, 0.5, 96);
      bool attached = em2.Sync(920001);
      Check("exit_restart_reattach", attached && em2.Ticket() == pos, StringFormat("attached=%d ticket=%I64u", attached, em2.Ticket()));
      // trailing: ref price 1R above entry, ATR 5 -> SL must move up
      double entry = PositionGetDouble(POSITION_PRICE_OPEN);
      double refP = entry + 12.0;  // >1R profit
      em2.Manage(ex, 920001, 5.0, TimeCurrent(), refP, true);
      double newSl = 0;
      if(PositionSelectByTicket(pos)) newSl = PositionGetDouble(POSITION_SL);
      Check("exit_trail_moves_sl", newSl > sl + 1.0, StringFormat("oldSl=%.2f newSl=%.2f", sl, newSl));
      // close via execution engine
      bool closed = ex.ClosePosition(pos, "test");
      Check("exit_close_pos", closed && !PositionSelectByTicket(pos));
   }
}

void TestExitTime()
{
   CExecutionEngine ex;
   ex.Init(930001, 40, "GT");
   CExitManager em;
   em.Init(PERIOD_M15, 0.0, 0.0, 0.0, 2.0, 20, 0.0, 0.5, 1);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   ulong pos = ex.OpenPosition(1, 0.01, ask - 10.0, 0.0, "T2");
   if(pos > 0)
   {
      em.Register(pos, 1, ask, ask - 10.0, 0.0, 5.0, TimeCurrent() - 3600);
      bool handled = em.Manage(ex, 930001, 5.0, TimeCurrent(), 0, false);
      Check("exit_time_close", handled && !PositionSelectByTicket(pos), StringFormat("handled=%d", handled));
   }
   else Check("exit_time_close", false, "open failed");
}

void RunAllTests()
{
   TestGuard();
   TestTime();
   TestExecutionAndRisk();
   TestExitAndRestart();
   TestExitTime();
   PrintFormat("TEST SUMMARY pass=%d fail=%d", g_pass, g_fail);
}

int OnInit() { return INIT_SUCCEEDED; }

void OnTick()
{
   static bool done = false;
   if(done) return;
   if(TimeCurrent() < D'2026.01.06 01:05:00') return; // wait for market open
   if((SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE) & SYMBOL_TRADE_MODE_FULL) != SYMBOL_TRADE_MODE_FULL) return;
   done = true;
   RunAllTests();
}
