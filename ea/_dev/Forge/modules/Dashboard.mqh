//+------------------------------------------------------------------+
//| Dashboard.mqh — Forge HUD (CCanvas bitmap panel, live only)      |
//| - Never created/updated inside the Strategy Tester.              |
//| - OnTick only copies numbers into a state struct (no drawing).   |
//| - OnTimer (1 Hz) repaints the canvas and pushes one bitmap.      |
//+------------------------------------------------------------------+
#ifndef FORGE_DASH_MQH
#define FORGE_DASH_MQH

#include <Canvas\Canvas.mqh>

struct DashState
{
   bool     valid;
   string   symbol, tf, engines;
   string   status;
   int      statusKind;      // 0 live, 1 warn, 2 danger, 3 idle
   int      sessionId;       // 0 asia, 1 london, 2 overlap, 3 ny, 4 rollover
   double   equity, balance, dayStart;
   double   dayPnlPct, dayPnlUsd, ddTodayPct, worstDailyDD, maxEqDD;
   double   spreadPts, atrPts;
   double   riskPct, maxTotalRisk, dailySoft, dailyHard, maxOverall, profitTarget;
   bool     hasPos;
   int      posDir;
   double   posVol, posEntry, posSl, posTp, posPnl, posR;
   string   posTag;
   bool     useTrend, useSweep, useOrb, useTLimit;
   string   chip1, chip2, chip3, chip4;
   int      tradesToday;
   datetime serverTime;
};

class CDashboard
{
private:
   CCanvas  m_cv;
   bool     m_enabled, m_created;
   string   m_name;
   int      m_w, m_h;
   int      m_x, m_y;
   DashState m_st;
   int      m_frames;
   bool     m_forceTester;
   bool     m_compact;
   int      m_hFull, m_hCompact;
   // palette (0xRRGGBB, opaque)
   uint     cBG, cCard, cCard2, cLine, cGold, cText, cMuted, cGreen, cRed, cAmber, cCyan, cPillOn, cPillOff;

   uint K(uint rgb) { return (0xFF000000 | (rgb & 0xFFFFFF)); }

   void FillRound(int x, int y, int w, int h, int r, uint clr)
   {
      if(w <= 0 || h <= 0) return;
      if(r*2 > w) r = w/2;
      if(r*2 > h) r = h/2;
      m_cv.FillRectangle(x + r, y, x + w - 1 - r, y + h - 1, clr);
      m_cv.FillRectangle(x, y + r, x + w - 1, y + h - 1 - r, clr);
      if(r > 0)
      {
         m_cv.FillCircle(x + r, y + r, r, clr);
         m_cv.FillCircle(x + w - 1 - r, y + r, r, clr);
         m_cv.FillCircle(x + r, y + h - 1 - r, r, clr);
         m_cv.FillCircle(x + w - 1 - r, y + h - 1 - r, r, clr);
      }
   }

   // rounded box with 1px border
   void Card(int x, int y, int w, int h, int r, uint fill, uint border)
   {
      FillRound(x, y, w, h, r, border);
      if(w > 2 && h > 2) FillRound(x + 1, y + 1, w - 2, h - 2, r > 1 ? r - 1 : 0, fill);
   }

   void Bar(int x, int y, int w, int h, double ratio, uint clrTrack, uint clrFill)
   {
      FillRound(x, y, w, h, h/2, clrTrack);
      if(ratio < 0) ratio = 0;
      if(ratio > 1) ratio = 1;
      int fw = (int)MathRound(w * ratio);
      if(fw >= 2) FillRound(x, y, fw, h, h/2, clrFill);
   }

   void SetFont(int size, uint flags)
   {
      m_cv.FontSet("Segoe UI", size, flags);
   }

   int Txt(int x, int y, string s, uint clr, int size = -100, uint flags = FW_NORMAL)
   {
      m_cv.FontSet("Segoe UI", size, flags);
      m_cv.TextOut(x, y, s, clr, TA_LEFT | TA_TOP);
      return m_cv.TextWidth(s);
   }

   int TxtW(string s)
   {
      return m_cv.TextWidth(s);
   }

   // right aligned text (uses current font)
   void TxtRight(int xr, int y, string s, uint clr, int size = -100, uint flags = FW_NORMAL)
   {
      m_cv.FontSet("Segoe UI", size, flags);
      int w = m_cv.TextWidth(s);
      m_cv.TextOut(xr - w, y, s, clr, TA_LEFT | TA_TOP);
   }

   // centered inside [x, x+w)
   void TxtCenter(int x, int y, int w, string s, uint clr, int size = -100, uint flags = FW_NORMAL)
   {
      m_cv.FontSet("Segoe UI", size, flags);
      int tw = m_cv.TextWidth(s);
      m_cv.TextOut(x + (w - tw)/2, y, s, clr, TA_LEFT | TA_TOP);
   }

   void Pill(int x, int y, int w, int h, string s, bool on)
   {
      uint fill  = on ? cPillOn : cPillOff;
      uint bord  = on ? cGold : cLine;
      uint clr   = on ? cGold : cMuted;
      Card(x, y, w, h, h/2, fill, bord);
      TxtCenter(x, y + (h - 16)/2 - 1, w, s, clr, -85, on ? FW_SEMIBOLD : FW_NORMAL);
   }

   string FmtMoney(double v)
   {
      bool neg = (v < 0);
      double a = MathAbs(v);
      string s = StringFormat("%.2f", a);
      int dot = StringFind(s, ".");
      string ip = StringSubstr(s, 0, dot);
      string fp = StringSubstr(s, dot);
      string out = "";
      int len = StringLen(ip);
      for(int i = 0; i < len; i++)
      {
         out += StringSubstr(ip, i, 1);
         int rem = len - 1 - i;
         if(rem > 0 && rem % 3 == 0) out += ",";
      }
      return (neg ? "-$" : "$") + out + fp;
   }

   string SessionName(int id)
   {
      switch(id)
      {
         case 0: return "ASIA";
         case 1: return "LONDON";
         case 2: return "OVERLAP";
         case 3: return "NEW YORK";
         case 4: return "ROLLOVER";
      }
      return "-";
   }

public:
   CDashboard()
   {
      m_enabled = false; m_created = false; m_name = "ForgeHUD";
      m_w = 456; m_hFull = 342; m_hCompact = 258; m_h = m_hFull; m_x = 14; m_y = 24; m_frames = 0; m_forceTester = false; m_compact = false;
      cBG     = K(0x0A0E14);
      cCard   = K(0x121822);
      cCard2  = K(0x0F141C);
      cLine   = K(0x243040);
      cGold   = K(0xFFC43D);
      cText   = K(0xE6EDF3);
      cMuted  = K(0x7D8C9E);
      cGreen  = K(0x2ECC71);
      cRed    = K(0xE74C3C);
      cAmber  = K(0xF39C12);
      cCyan   = K(0x40C4FF);
      cPillOn = K(0x2A2412);
      cPillOff= K(0x0F141C);
   }

   void Init(bool enabled, int x = 14, int y = 24)
   {
      m_enabled = enabled;
      m_x = x; m_y = y;
      m_created = false;
   }

   void ForceInTester(bool f) { m_forceTester = f; }   // preview/testing only
   bool Enabled() const { return m_enabled; }
   static bool AllowedNow() { return (!MQLInfoInteger(MQL_TESTER) || MQLInfoInteger(MQL_VISUAL_MODE)); }
   bool Created() const { return m_created; }

   // Called from OnTick: pointer copy only, no drawing.
   void SetState(const DashState &s)
   {
      if(!m_enabled) return;
      if(MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE) && !m_forceTester) return;
      m_st = s;
   }

   bool Create()
   {
      if(m_created) return true;
      if(!m_cv.CreateBitmapLabel(m_name, m_x, m_y, m_w, m_h, COLOR_FORMAT_ARGB_NORMALIZE))
         return false;
      ObjectSetInteger(0, m_name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, m_name, OBJPROP_BACK, false);
      ObjectSetInteger(0, m_name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, m_name, OBJPROP_SELECTED, false);
      ObjectSetInteger(0, m_name, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, m_name, OBJPROP_ZORDER, 100);
      m_created = true;
      return true;
   }

   // Called from OnTimer (1 Hz). Draws the whole panel and pushes one bitmap.
   void Render()
   {
      if(!m_enabled) return;
      if(MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE) && !m_forceTester) return;
      // Responsive: switch to a compact layout when the main chart pane is too short (e.g. tester visual with subwindows)
      int avail = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS);
      int wantH = (avail > 0 && avail < m_y + m_hFull + 8) ? m_hCompact : m_hFull;
      if(m_created && wantH != m_h)
      {
         m_cv.Destroy();
         m_created = false;
      }
      m_h = wantH;
      m_compact = (wantH == m_hCompact);
      if(!m_created && !Create()) return;
      Draw(m_st, m_compact);
      m_cv.Update(true);
      m_frames++;
   }

   void Draw(DashState &s, bool compact)
   {
      int W = m_w, H = m_h, pad = 12;
      m_cv.Erase(cBG);

      //--- background frame
      Card(0, 0, W, H, 10, cBG, cLine);

      //--- header
      FillRound(pad, 12, 30, 30, 8, cGold);
      TxtCenter(pad, 15, 30, "F", cBG, -170, FW_BLACK);
      Txt(pad + 40, 6, "FORGE", cText, -165, FW_BOLD);
      Txt(pad + 42 + TxtW("FORGE") + 8, 13, "XAUUSD ALGO", cGold, -85, FW_SEMIBOLD);
      string sub = s.symbol + "  ·  " + s.tf + "  ·  " + s.engines;
      Txt(pad + 40, 32, sub, cMuted, -80, FW_NORMAL);

      //--- status pill (top-right)
      uint stClr = cGreen;
      uint stBg  = K(0x10241A);
      if(s.statusKind == 1) { stClr = cAmber; stBg = K(0x2A2010); }
      else if(s.statusKind == 2) { stClr = cRed; stBg = K(0x2A1212); }
      else if(s.statusKind == 3) { stClr = cMuted; stBg = cCard; }
      int pw = 92, ph = 24, px = W - pad - pw, py = 15;
      Card(px, py, pw, ph, ph/2, stBg, stClr);
      m_cv.FillCircle(px + 13, py + ph/2, 3, stClr);
      Txt(px + 22, py + 4, s.status, stClr, -85, FW_SEMIBOLD);

      //--- separator
      m_cv.FillRectangle(1, 50, W - 2, 50, cLine);
      m_cv.FillRectangle(pad, 50, pad + 72, 50, cGold);

      //--- metric cards
      int cy = compact ? 56 : 60, ch = compact ? 58 : 64, gap = 8;
      int cw = (W - 2*pad - 2*gap) / 3;
      int x1 = pad, x2 = pad + cw + gap, x3 = pad + 2*(cw + gap);
      int vSize = compact ? -135 : -145;
      int sOff  = compact ? 43 : 47;
      // equity
      Card(x1, cy, cw, ch, 8, cCard, cLine);
      Txt(x1 + 10, cy + 6, "EQUITY", cMuted, -75, FW_SEMIBOLD);
      Txt(x1 + 10, cy + 23, FmtMoney(s.equity), cText, vSize, FW_SEMIBOLD);
      Txt(x1 + 10, cy + sOff, "BAL " + FmtMoney(s.balance), cMuted, -75, FW_NORMAL);
      // day pnl
      Card(x2, cy, cw, ch, 8, cCard, cLine);
      Txt(x2 + 10, cy + 6, "DAY P&L", cMuted, -75, FW_SEMIBOLD);
      uint pnlClr = (s.dayPnlPct >= 0) ? cGreen : cRed;
      Txt(x2 + 10, cy + 23, StringFormat("%+.2f%%", s.dayPnlPct), pnlClr, vSize, FW_SEMIBOLD);
      Txt(x2 + 10, cy + sOff, StringFormat("%s%s", s.dayPnlUsd >= 0 ? "+" : "-", FmtMoney(MathAbs(s.dayPnlUsd))), cMuted, -75, FW_NORMAL);
      // drawdown
      Card(x3, cy, cw, ch, 8, cCard, cLine);
      Txt(x3 + 10, cy + 6, "DD TODAY", cMuted, -75, FW_SEMIBOLD);
      uint ddClr = cGreen;
      if(s.dailyHard > 0 && s.ddTodayPct >= 0.8 * s.dailyHard) ddClr = cRed;
      else if(s.dailyHard > 0 && s.ddTodayPct >= 0.5 * s.dailyHard) ddClr = cAmber;
      else if(s.ddTodayPct > 0.5) ddClr = cAmber;
      Txt(x3 + 10, cy + 23, StringFormat("%.2f%%", s.ddTodayPct), ddClr, vSize, FW_SEMIBOLD);
      Txt(x3 + 10, cy + sOff, StringFormat("worst %.2f%%", s.worstDailyDD), cMuted, -75, FW_NORMAL);

      //--- risk budget card
      int ry = cy + ch + 8, rh = compact ? 62 : 70;
      Card(pad, ry, W - 2*pad, rh, 8, cCard2, cLine);
      bool dailyOn = (s.dailyHard > 0);
      double rDaily = dailyOn ? s.ddTodayPct / s.dailyHard : 0;
      uint fillD = (rDaily >= 0.8) ? cRed : (rDaily >= 0.5 ? cAmber : cGreen);
      int l1 = ry + (compact ? 5 : 7), b1 = ry + (compact ? 21 : 24);
      Txt(pad + 10, l1, "DAILY LOSS BUDGET", cMuted, -75, FW_SEMIBOLD);
      TxtRight(W - pad - 10, l1, dailyOn ? StringFormat("%.2f%% / %.2f%%", s.ddTodayPct, s.dailyHard) : "GUARD OFF", dailyOn ? cText : cMuted, -80, FW_SEMIBOLD);
      Bar(pad + 10, b1, W - 2*pad - 20, 8, rDaily, cLine, dailyOn ? fillD : cMuted);
      bool ovOn = (s.maxOverall > 0);
      double rOv = ovOn ? s.maxEqDD / s.maxOverall : 0;
      uint fillO = (rOv >= 0.8) ? cRed : (rOv >= 0.5 ? cAmber : cCyan);
      int l2 = ry + (compact ? 33 : 38), b2 = ry + (compact ? 49 : 55);
      Txt(pad + 10, l2, "MAX DRAWDOWN", cMuted, -75, FW_SEMIBOLD);
      TxtRight(W - pad - 10, l2, ovOn ? StringFormat("%.2f%% / %.2f%%", s.maxEqDD, s.maxOverall) : "GUARD OFF", ovOn ? cText : cMuted, -80, FW_SEMIBOLD);
      Bar(pad + 10, b2, W - 2*pad - 20, 8, rOv, cLine, ovOn ? fillO : cMuted);

      //--- position card
      int py2 = ry + rh + 8, ph2 = compact ? 50 : 60;
      Card(pad, py2, W - 2*pad, ph2, 8, cCard, cLine);
      Txt(pad + 10, py2 + (compact ? 5 : 7), "POSITION", cMuted, -75, FW_SEMIBOLD);
      TxtRight(W - pad - 10, py2 + (compact ? 5 : 7), SessionName(s.sessionId) + "  ·  " + TimeToString(s.serverTime, TIME_MINUTES | TIME_SECONDS), cCyan, -80, FW_SEMIBOLD);
      if(s.hasPos)
      {
         uint sideClr = (s.posDir > 0) ? cGreen : cRed;
         int ry2 = py2 + (compact ? 16 : 20);
         m_cv.FillCircle(pad + 16, ry2 + 9, 4, sideClr);
         string side = (s.posDir > 0) ? "LONG" : "SHORT";
         string head = StringFormat("%s %.2f %s", side, s.posVol, s.symbol);
         int hw = Txt(pad + 26, ry2, head, sideClr, -120, FW_BOLD);
         Txt(pad + 26 + hw + 8, ry2 + 3, s.posTag, cMuted, -80, FW_NORMAL);
         uint pnlP = (s.posPnl >= 0) ? cGreen : cRed;
         TxtRight(W - pad - 10, ry2, StringFormat("%s%.2f", s.posPnl >= 0 ? "+$" : "-$", MathAbs(s.posPnl)), pnlP, -130, FW_SEMIBOLD);
         string info = StringFormat("entry %.2f  ·  sl %.2f  ·  R %+.2f", s.posEntry, s.posSl, s.posR);
         Txt(pad + 26, ry2 + (compact ? 15 : 19), info, cText, -85, FW_NORMAL);
         int bx = W - pad - 118, by = ry2 + (compact ? 18 : 22), bw = 108, bh = 6;
         Bar(bx, by, bw, bh, (s.posR + 1.0) / 4.0, cLine, s.posR >= 0 ? cGreen : cRed);
      }
      else
      {
         int ry2 = py2 + (compact ? 24 : 26);
         m_cv.FillCircle(pad + 16, ry2 + 6, 4, cMuted);
         Txt(pad + 26, ry2 - 2, "FLAT", cText, -120, FW_SEMIBOLD);
         Txt(pad + 76, ry2 + 2, "awaiting setup  ·  risk " + StringFormat("%.2f%%", s.riskPct) + " / trade", cMuted, -85, FW_NORMAL);
      }

      //--- engine chips + footer (full layout only)
      if(!compact)
      {
         int ey = py2 + ph2 + 8, eh = 26;
         int eg = 6, ew = (W - 2*pad - 3*eg) / 4;
         int ex = pad;
         Pill(ex, ey, ew, eh, (s.chip1 == "" ? "TREND" : s.chip1), s.useTrend); ex += ew + eg;
         Pill(ex, ey, ew, eh, (s.chip2 == "" ? "SWEEP" : s.chip2), s.useSweep); ex += ew + eg;
         Pill(ex, ey, ew, eh, (s.chip3 == "" ? "ORB" : s.chip3), s.useOrb); ex += ew + eg;
         Pill(ex, ey, ew, eh, (s.chip4 == "" ? "LIMIT" : s.chip4), s.useTLimit);

         int fy = H - 24;
         m_cv.FillRectangle(pad, fy - 6, W - pad, fy - 6, cLine);
         string utc = TimeToString(s.serverTime, TIME_MINUTES | TIME_SECONDS);
         Txt(pad, fy, "SERVER " + utc + "   SPR " + StringFormat("%d", (int)s.spreadPts) + "   ATR " + StringFormat("%.0f", s.atrPts), cMuted, -75, FW_NORMAL);
         TxtRight(W - pad, fy, StringFormat("TRADES %d  ·  FORGE v1.1", s.tradesToday), cMuted, -75, FW_NORMAL);
      }
   }

   void Clear()
   {
      if(!m_created) return;
      m_cv.Destroy();
      m_created = false;
   }
};

#endif
