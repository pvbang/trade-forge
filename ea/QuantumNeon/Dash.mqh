//+------------------------------------------------------------------+
//| Dash.mqh — Quantum Neon dashboard v1.01                          |
//| Modern neon CCanvas HUD: rounded cards, glow borders, logo,      |
//| pulsing status, risk bars, minimize/expand button.               |
//| Live & visual tester only; repaint throttled to 1 per 60 s real.  |
//+------------------------------------------------------------------+
#ifndef QN_DASH_MQH
#define QN_DASH_MQH

#include <Canvas\Canvas.mqh>
#resource "assets\\qn_logo.bmp"

#define QN_VER "v1.01"

struct QNDashState
{
   bool     valid;
   string   strategy;
   string   status;
   int      statusKind;   // 0 live, 1 warn, 2 danger
   double   equity, balance;
   double   dayPnlPct, dayPnlUsd, ddTodayPct;
   int      posCount, pendCount;
   double   floatPnl;
   int      tradesToday;
   double   spreadPts;
   string   lotInfo;
   datetime serverTime;
   // risk bars
   double   dailyLimit, overallLimit;
   double   worstDailyDD, maxPeakDD;
};

class CQNDash
{
private:
   CCanvas   m_cv;
   bool      m_enabled, m_created, m_logoOk;
   bool      m_minimized, m_btnCreated;
   string    m_name, m_btnName;
   int       m_w, m_h, m_x, m_y, m_wFull, m_hFull, m_hCompact;
   QNDashState m_st;
   uint      m_logo[];
   uint      cBG, cBG2, cCard, cCardHi, cLine, cLineHi, cCyan, cBlue, cMagenta, cPink, cText, cMuted, cGreen, cRed, cAmber;

   uint K(uint rgb) { return (0xFF000000 | (rgb & 0xFFFFFF)); }

   //--- primitives -------------------------------------------------
   void FillRound(int x, int y, int w, int h, int r, uint clr)
   {
      if(w <= 0 || h <= 0) return;
      if(r * 2 > w) r = w / 2;
      if(r * 2 > h) r = h / 2;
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
   // rounded card: outer border ring (1px) + inner fill
   void RoundCard(int x, int y, int w, int h, int r, uint bg, uint border)
   {
      FillRound(x, y, w, h, r, border);
      FillRound(x + 1, y + 1, w - 2, h - 2, (r > 1 ? r - 1 : 0), bg);
   }
   void Txt(int x, int y, string s, uint clr, int size = -90, uint flags = 0)
   {
      m_cv.FontSet("Segoe UI", size, flags);
      m_cv.TextOut(x, y, s, clr, TA_LEFT | TA_TOP);
   }
   void TxtR(int xr, int y, string s, uint clr, int size = -90, uint flags = 0)
   {
      m_cv.FontSet("Segoe UI", size, flags);
      m_cv.TextOut(xr - m_cv.TextWidth(s), y, s, clr, TA_LEFT | TA_TOP);
   }
   void TxtC(int xc, int y, string s, uint clr, int size = -90, uint flags = 0)
   {
      m_cv.FontSet("Segoe UI", size, flags);
      m_cv.TextOut(xc - m_cv.TextWidth(s) / 2, y, s, clr, TA_LEFT | TA_TOP);
   }
   int TxtW(string s, int size = -90, uint flags = 0)
   {
      m_cv.FontSet("Segoe UI", size, flags);
      return (int)m_cv.TextWidth(s);
   }
   void GlowText(int x, int y, string s, uint clr, uint glow, int size = -90, uint flags = 0)
   {
      Txt(x - 1, y, s, glow, size, flags);
      Txt(x + 1, y, s, glow, size, flags);
      Txt(x, y - 1, s, glow, size, flags);
      Txt(x, y + 1, s, glow, size, flags);
      Txt(x, y, s, clr, size, flags);
   }
   void Bar(int x, int y, int w, int h, double frac, uint bg, uint fill)
   {
      if(frac < 0) frac = 0; if(frac > 1) frac = 1;
      FillRound(x, y, w, h, h / 2, bg);
      int fw = (int)(w * frac);
      if(fw > 3) FillRound(x, y, fw, h, h / 2, fill);
   }
   void GradientLine(int x, int y, int w, int h)
   {
      int w3 = w / 3;
      m_cv.FillRectangle(x, y, x + w3 - 1, y + h - 1, cCyan);
      m_cv.FillRectangle(x + w3, y, x + 2 * w3 - 1, y + h - 1, cBlue);
      m_cv.FillRectangle(x + 2 * w3, y, x + w - 1, y + h - 1, cMagenta);
   }
   void Pill(int x, int y, int w, int h, string s, uint clr, uint bg)
   {
      RoundCard(x, y, w, h, h / 2, bg, clr);
      int tw = TxtW(s, -78, FW_SEMIBOLD);
      Txt(x + (w - tw) / 2, y + 3, s, clr, -78, FW_SEMIBOLD);
   }
   void LoadLogo()
   {
      m_logoOk = false;
      uint w = 0, h = 0;
      if(ResourceReadImage("::assets\\qn_logo.bmp", m_logo, w, h) && w > 0 && h > 0)
      {
         int total = ArraySize(m_logo);
         for(int i = 0; i < total; i++) m_logo[i] |= 0xFF000000;
         m_logoOk = true;
      }
   }

public:
   CQNDash()
   {
      m_enabled = false; m_created = false; m_logoOk = false;
      m_minimized = false; m_btnCreated = false;
      m_name = "QuantumNeonHUD"; m_btnName = "QuantumNeonHUD_btn";
      m_wFull = 448; m_hFull = 302; m_hCompact = 72;
      m_w = m_wFull; m_h = m_hFull; m_x = 14; m_y = 24;
      cBG      = K(0x05081A);
      cBG2     = K(0x070C22);
      cCard    = K(0x0B1230);
      cCardHi  = K(0x0F1840);
      cLine    = K(0x1B2A5E);
      cLineHi  = K(0x2A3F86);
      cCyan    = K(0x00E5FF);
      cBlue    = K(0x3D7BFF);
      cMagenta = K(0xC44CFF);
      cPink    = K(0xFF4FD8);
      cText    = K(0xF2F7FF);
      cMuted   = K(0x8B9AD6);
      cGreen   = K(0x39FF9C);
      cRed     = K(0xFF5470);
      cAmber   = K(0xFFC857);
   }

   void Init(bool enabled, int x = 14, int y = 24)
   {
      m_enabled = enabled; m_x = x; m_y = y; m_created = false;
      m_minimized = false; m_btnCreated = false;
      m_w = m_wFull; m_h = m_hFull;
   }

   // real RGB (0xRRGGBB) -> MQL5 color (0x00BBGGRR) for chart objects
   color RGB(uint rgb) { return (color)(((rgb >> 16) & 0xFF) | (rgb & 0xFF00) | ((rgb & 0xFF) << 16)); }

   void EnsureButton()
   {
      int bw = 22, bh = 20;
      int bx = m_x + m_w - 32;
      // Vertically centred in the compact strip, aligned with the header in full mode.
      int by = m_y + (m_minimized ? (m_hCompact - bh) / 2 : 9);
      // Always recreate the button AFTER the canvas label is (re)created, so it
      // stays visible above the bitmap label (Z-order follows creation order).
      if(ObjectFind(0, m_btnName) >= 0) ObjectDelete(0, m_btnName);
      ObjectCreate(0, m_btnName, OBJ_BUTTON, 0, 0, 0);
      ObjectSetInteger(0, m_btnName, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, m_btnName, OBJPROP_XDISTANCE, bx);
      ObjectSetInteger(0, m_btnName, OBJPROP_YDISTANCE, by);
      ObjectSetInteger(0, m_btnName, OBJPROP_XSIZE, bw);
      ObjectSetInteger(0, m_btnName, OBJPROP_YSIZE, bh);
      ObjectSetString(0, m_btnName, OBJPROP_TEXT, m_minimized ? "+" : "-");
      ObjectSetString(0, m_btnName, OBJPROP_FONT, "Segoe UI");
      ObjectSetInteger(0, m_btnName, OBJPROP_FONTSIZE, 10);
      ObjectSetInteger(0, m_btnName, OBJPROP_COLOR, RGB(0x00E5FF));
      ObjectSetInteger(0, m_btnName, OBJPROP_BGCOLOR, RGB(0x0C1230));
      ObjectSetInteger(0, m_btnName, OBJPROP_BORDER_COLOR, RGB(0x2A3F86));
      ObjectSetInteger(0, m_btnName, OBJPROP_BACK, false);
      ObjectSetInteger(0, m_btnName, OBJPROP_ZORDER, 101);
      ObjectSetInteger(0, m_btnName, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, m_btnName, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, m_btnName, OBJPROP_STATE, false);
      ObjectSetString(0, m_btnName, OBJPROP_TOOLTIP, "\n");
      m_btnCreated = true;
   }

   string ButtonName() const { return m_btnName; }
   bool IsMinimized() const { return m_minimized; }

   // Called from OnChartEvent(OBJECT_CLICK): toggles minimized/expanded state.
   bool HandleButtonClick(string sparam)
   {
      if(sparam != m_btnName) return false;
      Toggle();
      return true;
   }

   void Toggle()
   {
      m_minimized = !m_minimized;
      m_w = m_wFull;
      m_h = m_minimized ? m_hCompact : m_hFull;
      if(m_created) { m_cv.Destroy(); m_created = false; }
      Render();   // recreates canvas + button on top, redraws and refreshes the chart
   }
   bool Enabled() const { return m_enabled; }
   bool CanvasReady() const { return m_created; }
   static bool AllowedNow() { return (!MQLInfoInteger(MQL_TESTER) || MQLInfoInteger(MQL_VISUAL_MODE)); }
   void SetState(const QNDashState &s) { if(m_enabled) m_st = s; }

   bool Create()
   {
      if(m_created) return true;
      if(!m_cv.CreateBitmapLabel(m_name, m_x, m_y, m_w, m_h, COLOR_FORMAT_ARGB_NORMALIZE)) return false;
      ObjectSetInteger(0, m_name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, m_name, OBJPROP_BACK, false);
      ObjectSetInteger(0, m_name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, m_name, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, m_name, OBJPROP_ZORDER, 100);
      ObjectSetString(0, m_name, OBJPROP_TOOLTIP, "\n");   // suppress hover tooltip over the HUD
      m_created = true;
      return true;
   }

   void Render()
   {
      if(!m_enabled) return;
      if(!AllowedNow()) return;
      bool fresh = false;
      if(!m_created) { if(!Create()) return; fresh = true; }
      Draw(m_st);
      m_cv.Update(true);
      if(fresh || !m_btnCreated) EnsureButton();
   }

   //--- compact (minimized) layout: single header strip
   void DrawCompact(const QNDashState &s)
   {
      int W = m_w, H = m_h, pad = 12;
      m_cv.Erase(cBG);
      FillRound(0, 0, W, H, 16, K(0x0F2A55));
      FillRound(2, 2, W - 4, H - 4, 14, cBG2);
      FillRound(4, 4, W - 8, H - 8, 13, cBG);
      GradientLine(20, 3, W - 40, 2);

      int lx = pad, ly = 8, lsz = 52;
      FillRound(lx - 3, ly - 3, lsz + 6, lsz + 6, 14, K(0x123070));
      FillRound(lx - 2, ly - 2, lsz + 4, lsz + 4, 13, K(0x0B1840));
      if(!m_logoOk) LoadLogo();
      if(m_logoOk) m_cv.BitBlt(lx, ly, m_logo, 56, 56, 0, 0, lsz, lsz);

      int tx = lx + lsz + 12;
      GlowText(tx, 3, "QUANTUM", cText, K(0x1A2A6A), -140, FW_BOLD);
      int wq = TxtW("QUANTUM", -140, FW_BOLD);
      int nx = tx + wq + 6;
      GlowText(nx, 3, "NEON", cCyan, K(0x073B52), -140, FW_BOLD);
      int wn = TxtW("NEON", -140, FW_BOLD);
      Pill(nx + wn + 8, 6, 42, 18, QN_VER, cMagenta, K(0x1A0F3E));
      Txt(tx, 30, s.strategy + "  ·  " + _Symbol, cCyan, -78, FW_SEMIBOLD);

      // right block (left of the toggle button)
      int rx = W - 40;
      uint stClr = cGreen, stBg = K(0x0B2A24);
      if(s.statusKind == 1) { stClr = cAmber; stBg = K(0x2A2210); }
      else if(s.statusKind == 2) { stClr = cRed; stBg = K(0x2A1220); }
      int pw = 88, ph = 20, px = rx - pw, py = 9;
      RoundCard(px, py, pw, ph, ph / 2, stBg, stClr);
      bool pulse = ((TimeCurrent() % 2) == 0);
      uint dotClr = stClr;
      if(s.statusKind == 0 && !pulse) dotClr = K(0x1E8F6A);
      m_cv.FillCircle(px + 13, py + ph / 2, pulse ? 3 : 2, dotClr);
      Txt(px + 22, py + 3, s.status, stClr, -78, FW_SEMIBOLD);
      uint pnlClr = (s.dayPnlPct >= 0) ? cGreen : cRed;
      TxtR(rx, 38, StringFormat("%.2f", s.equity), cText, -95, FW_BOLD);
      int ew = TxtW(StringFormat("%.2f", s.equity), -95, FW_BOLD);
      TxtR(rx - ew - 6, 42, StringFormat("%+.2f%%", s.dayPnlPct), pnlClr, -78, FW_SEMIBOLD);
    }

   void Draw(const QNDashState &s)
   {
      if(m_minimized) { DrawCompact(s); return; }
      int W = m_w, H = m_h, pad = 14;
      m_cv.Erase(cBG);

      //--- outer glow + rounded panel
      FillRound(0, 0, W, H, 18, K(0x0F2A55));
      FillRound(2, 2, W - 4, H - 4, 16, cBG2);
      FillRound(4, 4, W - 8, H - 8, 15, cBG);
      GradientLine(22, 3, W - 44, 2);

      //--- header: logo (rounded glow tile + bitmap)
      int lx = pad, ly = 12, lsz = 56;
      FillRound(lx - 3, ly - 3, lsz + 6, lsz + 6, 16, K(0x123070));
      FillRound(lx - 2, ly - 2, lsz + 4, lsz + 4, 15, K(0x0B1840));
      if(!m_logoOk) LoadLogo();
      if(m_logoOk) m_cv.BitBlt(lx, ly, m_logo, 56, 56, 0, 0, lsz, lsz);
      else FillRound(lx, ly, lsz, lsz, 12, cCard);

      int tx = lx + lsz + 14;
      // title with glow
      GlowText(tx, 5, "QUANTUM", cText, K(0x1A2A6A), -160, FW_BOLD);
      int wq = TxtW("QUANTUM", -160, FW_BOLD);
      int nx = tx + wq + 7;
      GlowText(nx, 5, "NEON", cCyan, K(0x073B52), -160, FW_BOLD);
      int wn = TxtW("NEON", -160, FW_BOLD);
      // version pill
      int vx = nx + wn + 9, vy = 9;
      Pill(vx, vy, 44, 20, QN_VER, cMagenta, K(0x1A0F3E));

      // strategy subtitle
      Txt(tx, 36, s.strategy + "  ·  " + _Symbol, cCyan, -84, FW_SEMIBOLD);

      //--- status pill (top-right) with pulsing dot
      uint stClr = cGreen, stBg = K(0x0B2A24);
      if(s.statusKind == 1) { stClr = cAmber; stBg = K(0x2A2210); }
      else if(s.statusKind == 2) { stClr = cRed; stBg = K(0x2A1220); }
      int pw = 94, ph = 24, px = W - pad - pw - 28, py = 14;
      RoundCard(px, py, pw, ph, ph / 2, stBg, stClr);
      bool pulse = ((TimeCurrent() % 2) == 0);
      uint dotClr = stClr;
      if(s.statusKind == 0 && !pulse) dotClr = K(0x1E8F6A);
      m_cv.FillCircle(px + 15, py + ph / 2, pulse ? 4 : 3, dotClr);
      Txt(px + 25, py + 4, s.status, stClr, -84, FW_SEMIBOLD);

      //--- separator
      GradientLine(pad, 76, W - 2 * pad, 1);

      //--- metric cards row
      int cy = 86, ch = 62, gap = 8;
      int cw = (W - 2 * pad - 2 * gap) / 3;
      int x1 = pad, x2 = pad + cw + gap, x3 = pad + 2 * (cw + gap);

      // EQUITY
      RoundCard(x1, cy, cw, ch, 10, cCard, cLine);
      m_cv.FillRectangle(x1 + 10, cy + 1, x1 + cw - 11, cy + 1, cCyan);
      Txt(x1 + 11, cy + 7, "EQUITY", cMuted, -74, FW_SEMIBOLD);
      Txt(x1 + 11, cy + 22, DoubleToString(s.equity, 2), cText, -130, FW_BOLD);
      Txt(x1 + 11, cy + 44, "BAL " + DoubleToString(s.balance, 2), cMuted, -68, FW_NORMAL);

      // DAY P&L
      RoundCard(x2, cy, cw, ch, 10, cCard, cLine);
      m_cv.FillRectangle(x2 + 10, cy + 1, x2 + cw - 11, cy + 1, cBlue);
      Txt(x2 + 11, cy + 7, "DAY P&L", cMuted, -74, FW_SEMIBOLD);
      uint pnlClr = (s.dayPnlPct >= 0) ? cGreen : cRed;
      Txt(x2 + 11, cy + 22, StringFormat("%+.2f%%", s.dayPnlPct), pnlClr, -130, FW_BOLD);
      Txt(x2 + 11, cy + 44, StringFormat("%s%.2f", s.dayPnlUsd >= 0 ? "+" : "-", MathAbs(s.dayPnlUsd)), cMuted, -68, FW_NORMAL);

      // DD TODAY
      RoundCard(x3, cy, cw, ch, 10, cCard, cLine);
      m_cv.FillRectangle(x3 + 10, cy + 1, x3 + cw - 11, cy + 1, cMagenta);
      Txt(x3 + 11, cy + 7, "DD TODAY", cMuted, -74, FW_SEMIBOLD);
      uint ddClr = (s.ddTodayPct > 2.0) ? cRed : (s.ddTodayPct > 1.0 ? cAmber : cGreen);
      Txt(x3 + 11, cy + 22, StringFormat("%.2f%%", s.ddTodayPct), ddClr, -130, FW_BOLD);
      Txt(x3 + 11, cy + 44, "SPR " + IntegerToString((int)s.spreadPts), cMuted, -68, FW_NORMAL);

      //--- positions card
      int py2 = cy + ch + 10, ph2 = 70;
      RoundCard(pad, py2, W - 2 * pad, ph2, 10, cCardHi, cLine);
      m_cv.FillRectangle(pad + 1, py2 + 12, pad + 3, py2 + ph2 - 13, cCyan);
      Txt(pad + 14, py2 + 7, "POSITIONS", cMuted, -74, FW_SEMIBOLD);
      TxtR(W - pad - 12, py2 + 7, TimeToString(s.serverTime, TIME_MINUTES | TIME_SECONDS), cCyan, -80, FW_SEMIBOLD);
      uint fClr = (s.floatPnl >= 0) ? cGreen : cRed;
      Txt(pad + 14, py2 + 25, StringFormat("%d open  ·  %d pending", s.posCount, s.pendCount), cText, -108, FW_SEMIBOLD);
      TxtR(W - pad - 12, py2 + 23, StringFormat("%s%.2f", s.floatPnl >= 0 ? "+" : "-", MathAbs(s.floatPnl)), fClr, -118, FW_BOLD);
      Txt(pad + 14, py2 + 47, "Trades today: " + IntegerToString(s.tradesToday) + "   ·   " + s.lotInfo, cMuted, -72, FW_NORMAL);

      //--- risk bars (2 columns)
      int by = py2 + ph2 + 10;
      int bw = (W - 2 * pad - 10) / 2;
      int bx1 = pad, bx2 = pad + bw + 10;
      // daily loss budget
      bool dOn = (s.dailyLimit > 0.0);
      double rD = dOn ? s.ddTodayPct / s.dailyLimit : 0.0;
      uint fillD = (rD >= 0.8) ? cRed : (rD >= 0.5 ? cAmber : cGreen);
      Txt(bx1, by, "DAILY LOSS BUDGET", cMuted, -66, FW_SEMIBOLD);
      TxtR(bx1 + bw, by, dOn ? StringFormat("%.2f%% / %.2f%%", s.ddTodayPct, s.dailyLimit)
                             : StringFormat("worst %.2f%%  ·  OFF", s.worstDailyDD), dOn ? cText : cMuted, -70, FW_SEMIBOLD);
      Bar(bx1, by + 14, bw, 6, rD, cLine, dOn ? fillD : K(0x2A3A70));
      // max drawdown
      bool oOn = (s.overallLimit > 0.0);
      double rO = oOn ? s.maxPeakDD / s.overallLimit : 0.0;
      uint fillO = (rO >= 0.8) ? cRed : (rO >= 0.5 ? cAmber : cCyan);
      Txt(bx2, by, "MAX DRAWDOWN", cMuted, -66, FW_SEMIBOLD);
      TxtR(bx2 + bw, by, oOn ? StringFormat("%.2f%% / %.2f%%", s.maxPeakDD, s.overallLimit)
                             : StringFormat("peak %.2f%%  ·  OFF", s.maxPeakDD), oOn ? cText : cMuted, -70, FW_SEMIBOLD);
      Bar(bx2, by + 14, bw, 6, rO, cLine, oOn ? fillO : K(0x2A3A70));

      //--- footer
      GradientLine(pad, H - 34, W - 2 * pad, 1);
      Txt(pad, H - 25, "QUANTUM NEON " + QN_VER + "   ·   Trade Smart  ·  Profit More", cMuted, -68, FW_NORMAL);
      TxtR(W - pad, H - 25, TimeToString(s.serverTime, TIME_DATE | TIME_MINUTES), cMuted, -68, FW_NORMAL);
   }

   void Clear()
   {
      if(m_btnCreated || ObjectFind(0, m_btnName) >= 0) ObjectDelete(0, m_btnName);
      m_btnCreated = false;
      if(!m_created) return;
      m_cv.Destroy();
      m_created = false;
   }
};

#endif
