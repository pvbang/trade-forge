//+------------------------------------------------------------------+
//| Dash.mqh — Quantum Neon dashboard                                |
//| Modern flat/glass CCanvas HUD: crisp typography, AA rounded      |
//| cards, gradient avatar ring, pill status, risk bars, tall        |
//| smooth equity curve, total account P&L, win-rate/lots/free       |
//| margin, minimize/expand chip. Live & visual tester only;         |
//| repainted from OnTimer at ~1 Hz real time.                       |
//+------------------------------------------------------------------+
#ifndef QN_DASH_MQH
#define QN_DASH_MQH

#include <Canvas\Canvas.mqh>

#resource "assets\\qn_avatar.bmp"
#resource "assets\\qn_avatar_s.bmp"
#resource "assets\\qn_toggle_open.bmp"
#resource "assets\\qn_toggle_min.bmp"

#define QN_VER "v1.22"
#define QN_CURVE_MAX 128

// Shared HUD anchor (read by SignalFx to dock the signal strip beside the HUD)
int g_qnHudRight = 8;
int g_qnHudTop   = 12;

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
   string   currency;
   datetime serverTime;
   // risk bars
   double   dailyLimit, overallLimit;
   double   worstDailyDD, maxPeakDD;
   // account-wide extras
   double   totalPnlUsd, totalPnlPct;
   double   freeMargin, openLots;
   int      winsToday, lossesToday;
};

// Subclass CCanvas to expose fast native ArrayCopy of static chrome pixels
class CQNCanvas : public CCanvas
{
public:
   void SavePixels(uint &dst[]) const
   {
      ArrayCopy(dst, m_pixels);
   }
   bool RestorePixels(const uint &src[])
   {
      int n = ArraySize(m_pixels);
      if(n <= 0 || ArraySize(src) != n) return false;
      ArrayCopy(m_pixels, src);
      return true;
   }
};

class CQNDash
{
private:
   CQNCanvas m_cv;
   bool      m_enabled, m_created, m_avOk, m_avSmOk, m_tglReady;
   bool      m_minimized;
   string    m_name, m_btnName;
   int       m_w, m_h, m_x, m_y;
   int       m_wFull, m_hFull, m_wCompact, m_hCompact;
   int       m_ox, m_oy;            // transparent margin inside the bitmap
   QNDashState m_st;
   uint      m_av[], m_avSm[];
   uint      m_bgFull[], m_bgCompact[];
   bool      m_bgFullReady, m_bgCompactReady;
   string    m_bgStrategy;
   uint      m_lastHash;
   uint      m_curveVer;
   double    m_curve[QN_CURVE_MAX];
   int       m_curveN;

   uint cBG, cBorder, cCard, cCardBd, cLine, cTrack, cCurveFill;
   uint cPlot, cPlotGrid, cCurveTop;
   uint cText, cMuted, cFaint, cCyan, cSky, cViolet, cPink;
   uint cGreen, cRed, cAmber;
   uint cGreenBg, cGreenBd, cAmberBg, cAmberBd, cRedBg, cRedBd;

   uint K(uint rgb) { return (0xFF000000 | (rgb & 0xFFFFFF)); }

   uint Mix(uint a, uint b, double t)
   {
      if(t < 0.0) t = 0.0; if(t > 1.0) t = 1.0;
      int ar = (int)((a >> 16) & 255), ag = (int)((a >> 8) & 255), ab = (int)(a & 255);
      int br = (int)((b >> 16) & 255), bg = (int)((b >> 8) & 255), bb = (int)(b & 255);
      int r = (int)MathRound(ar + (br - ar) * t);
      int g = (int)MathRound(ag + (bg - ag) * t);
      int bl = (int)MathRound(ab + (bb - ab) * t);
      return (((uint)r << 16) | ((uint)g << 8) | (uint)bl);
   }

   //--- alpha-composited pixel (non-premultiplied ARGB canvas) ------
   void PxBlend(int x, int y, uint rgb, double a)
   {
      if(x < 0 || y < 0 || x >= m_w || y >= m_h) return;
      if(a <= 0.0) return;
      if(a >= 0.999) { m_cv.PixelSet(x, y, K(rgb)); return; }
      uint d = m_cv.PixelGet(x, y);
      double da = (double)((d >> 24) & 255) / 255.0;
      double oa = a + da * (1.0 - a);
      if(oa <= 0.0001) { m_cv.PixelSet(x, y, 0); return; }
      double sr = (double)((rgb >> 16) & 255), sg = (double)((rgb >> 8) & 255), sb = (double)(rgb & 255);
      double dr = (double)((d >> 16) & 255), dg = (double)((d >> 8) & 255), db = (double)(d & 255);
      double r = (sr * a + dr * da * (1.0 - a)) / oa;
      double g = (sg * a + dg * da * (1.0 - a)) / oa;
      double b = (sb * a + db * da * (1.0 - a)) / oa;
      if(r > 255.0) r = 255.0; if(g > 255.0) g = 255.0; if(b > 255.0) b = 255.0;
      uint out = (((uint)MathRound(oa * 255.0)) << 24) |
                 (((uint)MathRound(r)) << 16) | (((uint)MathRound(g)) << 8) | (uint)MathRound(b);
      m_cv.PixelSet(x, y, out);
   }

   //--- anti-aliased rounded rectangle in canvas coordinates --------
   void FillRoundAA(int x, int y, int w, int h, int r, uint rgb, double opacity = 1.0)
   {
      if(w <= 0 || h <= 0) return;
      if(r * 2 > w) r = w / 2;
      if(r * 2 > h) r = h / 2;
      uint srgb = rgb & 0xFFFFFF;
      for(int yy = y; yy < y + h; yy++)
      {
         if(yy < 0 || yy >= m_h) continue;
         double py = yy + 0.5;
         double dv = 0.0;
         if(py < y + r) dv = (y + r) - py;
         else if(py > y + h - r) dv = py - (y + h - r);
         double xl, xr;
         if(dv <= 0.0) { xl = x; xr = x + w; }
         else if(dv >= r) continue;
         else
         {
            double ext = MathSqrt(r * r - dv * dv);
            xl = (x + r) - ext;
            xr = (x + w - r) + ext;
         }
         int i0 = (int)MathFloor(xl);
         int i1 = (int)MathCeil(xr);
         for(int px = i0; px < i1; px++)
         {
            if(px < 0 || px >= m_w) continue;
            double cov = MathMin((double)(px + 1), xr) - MathMax((double)px, xl);
            if(cov <= 0.0) continue;
            if(cov > 1.0) cov = 1.0;
            double a = cov * opacity;
            if(a >= 0.999) m_cv.PixelSet(px, yy, K(srgb));
            else PxBlend(px, yy, srgb, a);
         }
      }
   }

   //--- panel-local drawing helpers ---------------------------------
   void RRect(int x, int y, int w, int h, int r, uint rgb, double op = 1.0)
   {
      FillRoundAA(x + m_ox, y + m_oy, w, h, r, rgb, op);
   }
   void Card(int x, int y, int w, int h, int r, uint fill, uint border)
   {
      RRect(x, y, w, h, r, border);
      RRect(x + 1, y + 1, w - 2, h - 2, r - 1, fill);
   }
   void HLine(int x1, int x2, int y, uint clr)
   {
      m_cv.LineHorizontal(x1 + m_ox, x2 + m_ox, y + m_oy, K(clr));
   }
   void Dot(int x, int y, int r, uint clr)
   {
      m_cv.FillCircle(x + m_ox, y + m_oy, r, K(clr));
   }
   int CapH(int size)  { return (int)MathRound(MathAbs(size) * 0.108); }
   int TopOff(int size){ return (int)MathRound(MathAbs(size) * 0.047); }
   int FitSize(string str, int maxW, int size, string font = "Segoe UI", uint flags = 0)
   {
      int a = (int)MathAbs(size);
      while(a > 40 && TxtW(str, -a, font, flags) > maxW) a -= 3;
      return -a;
   }
   void Txt(int x, int capTop, string s, uint clr, int size, string font = "Segoe UI", uint flags = 0)
   {
      m_cv.FontSet(font, size, flags);
      m_cv.TextOut(x + m_ox, capTop + m_oy - TopOff(size), s, K(clr), TA_LEFT | TA_TOP);
   }
   void TxtR(int xr, int capTop, string s, uint clr, int size, string font = "Segoe UI", uint flags = 0)
   {
      m_cv.FontSet(font, size, flags);
      m_cv.TextOut(xr + m_ox - (int)m_cv.TextWidth(s), capTop + m_oy - TopOff(size), s, K(clr), TA_LEFT | TA_TOP);
   }
   int TxtW(string s, int size, string font = "Segoe UI", uint flags = 0)
   {
      m_cv.FontSet(font, size, flags);
      return (int)m_cv.TextWidth(s);
   }

   //--- number formatting -------------------------------------------
   string WithCommas(string s)
   {
      int dot = StringFind(s, ".");
      string ip = (dot < 0) ? s : StringSubstr(s, 0, dot);
      string fp = (dot < 0) ? "" : StringSubstr(s, dot);
      bool neg = false;
      if(StringLen(ip) > 0 && StringGetCharacter(ip, 0) == '-')
      {
         neg = true; ip = StringSubstr(ip, 1);
      }
      string out = "";
      int n = StringLen(ip);
      for(int i = 0; i < n; i++)
      {
         if(i > 0 && ((n - i) % 3) == 0) out += ",";
         out += StringSubstr(ip, i, 1);
      }
      if(neg) out = "-" + out;
      return out + fp;
   }
   string Money(double v, bool signed_ = false)
   {
      string sign = "";
      if(v < 0.0) sign = "-";
      else if(signed_) sign = "+";
      string body = WithCommas(DoubleToString(MathAbs(v), 2));
      string pre = (m_st.currency == "" || m_st.currency == "USD") ? "$" : "";
      string post = (pre == "") ? (" " + m_st.currency) : "";
      return sign + pre + body + post;
   }

   //--- bitmap assets -----------------------------------------------
   bool LoadBmp(string res, uint &arr[], int &w, int &h)
   {
      uint uw = 0, uh = 0;
      w = 0; h = 0;
      if(!ResourceReadImage(res, arr, uw, uh) || uw == 0 || uh == 0) return false;
      int total = ArraySize(arr);
      for(int i = 0; i < total; i++) arr[i] |= 0xFF000000;
      w = (int)uw; h = (int)uh;
      return true;
   }

   //--- panel chrome ------------------------------------------------
   void DrawChrome(int W, int H, int radius, bool accent = true)
   {
      // soft drop shadow on the transparent margin
      FillRoundAA(m_ox - 2, m_oy - 1, W + 4, H + 2, radius + 2, 0x000000, 0.30);
      FillRoundAA(m_ox - 1, m_oy,     W + 2, H + 1, radius + 1, 0x000000, 0.35);
      RRect(0, 0, W, H, radius, cBorder);
      RRect(1, 1, W - 2, H - 2, radius - 1, cBG);
      if(!accent) return;
      // thin gradient accent near the top edge
      int x0 = 20, x1 = W - 20;
      for(int x = x0; x < x1; x++)
      {
         double t = (double)(x - x0) / (double)(x1 - x0 - 1);
         uint c = (t < 0.5) ? Mix(cCyan, cViolet, t * 2.0) : Mix(cViolet, cPink, (t - 0.5) * 2.0);
         m_cv.PixelSet(x + m_ox, 1 + m_oy, K(c));
         m_cv.PixelSet(x + m_ox, 2 + m_oy, K(c));
      }
   }

   void StatusColors(const QNDashState &s, uint &clr, uint &bg, uint &bd)
   {
      clr = cGreen; bg = cGreenBg; bd = cGreenBd;
      if(s.statusKind == 1) { clr = cAmber; bg = cAmberBg; bd = cAmberBd; }
      else if(s.statusKind == 2) { clr = cRed; bg = cRedBg; bd = cRedBd; }
   }

   //--- smooth equity curve plot inside pre-baked curve card frame ---
   void DrawCurvePlot(int x, int y, int w, int h)
   {
      int px0 = x + 8, py0 = y + 8;
      int pw = w - 16, ph = h - 16;
      if(pw < 8 || ph < 8 || m_curveN < 1) return;

      double mn = m_curve[0], mx = mn;
      for(int i = 1; i < m_curveN; i++)
      {
         if(m_curve[i] < mn) mn = m_curve[i];
         if(m_curve[i] > mx) mx = m_curve[i];
      }
      double rng = mx - mn;
      bool flat = (rng < 0.01);

      double yn[];
      ArrayResize(yn, m_curveN);
      if(flat)
      {
         for(int i = 0; i < m_curveN; i++) yn[i] = 0.5;
      }
      else
      {
         double pad = rng * 0.12;
         double lo = mn - pad;
         double span = (mx + pad) - lo;
         if(span <= 0.0) span = 1.0;
         for(int i = 0; i < m_curveN; i++) yn[i] = (m_curve[i] - lo) / span;
      }

      // monotone cubic tangents: smooth, no overshoot
      double tan[];
      ArrayResize(tan, m_curveN);
      if(m_curveN == 1) tan[0] = 0.0;
      else
      {
         double d[];
         ArrayResize(d, m_curveN - 1);
         for(int i = 0; i < m_curveN - 1; i++) d[i] = yn[i + 1] - yn[i];
         tan[0] = d[0];
         tan[m_curveN - 1] = d[m_curveN - 2];
         for(int i = 1; i < m_curveN - 1; i++)
            tan[i] = (d[i - 1] * d[i] <= 0.0) ? 0.0 : (2.0 * d[i - 1] * d[i] / (d[i - 1] + d[i]));
      }

      int xs[], ys[];
      ArrayResize(xs, pw);
      ArrayResize(ys, pw);
      int pyBot = py0 + ph - 1;
      for(int i = 0; i < pw; i++)
      {
         double v = 0.5;
         if(m_curveN > 1)
         {
            double t = (double)i / (double)(pw - 1) * (double)(m_curveN - 1);
            int i0 = (int)MathFloor(t);
            if(i0 >= m_curveN) i0 = m_curveN - 1;
            int i1 = (i0 < m_curveN - 1) ? i0 + 1 : i0;
            double f = t - (double)i0;
            if(i0 == i1) v = yn[i0];
            else
            {
               double f2 = f * f, f3 = f2 * f;
               double h00 = 2.0 * f3 - 3.0 * f2 + 1.0;
               double h10 = f3 - 2.0 * f2 + f;
               double h01 = -2.0 * f3 + 3.0 * f2;
               double h11 = f3 - f2;
               v = h00 * yn[i0] + h10 * tan[i0] + h01 * yn[i1] + h11 * tan[i1];
            }
            if(v < 0.0) v = 0.0;
            if(v > 1.0) v = 1.0;
         }
         int yy = pyBot - (int)MathRound(v * (double)(ph - 1));
         if(yy < py0) yy = py0;
         if(yy > pyBot) yy = pyBot;
         xs[i] = px0 + i + m_ox;
         ys[i] = yy + m_oy;
      }

      // soft vertical gradient under the curve
      uint gradCol[];
      ArrayResize(gradCol, ph);
      for(int ry = 0; ry < ph; ry++)
      {
         double tt = (ph > 1) ? (double)ry / (double)(ph - 1) : 0.0;
         gradCol[ry] = Mix(cCurveTop, cPlot, tt);
      }
      for(int i = 0; i < pw; i++)
      {
         int yTopLocal = ys[i] - m_oy;
         for(int yy = yTopLocal + 1; yy <= pyBot; yy++)
            if(yy >= py0) m_cv.PixelSet(xs[i], yy + m_oy, K(gradCol[yy - py0]));
      }

      // subtle horizontal guides above the fill
      for(int g = 1; g <= 3; g++)
      {
         int gy = py0 + (int)MathRound((double)(ph - 1) * (double)g / 4.0);
         m_cv.LineHorizontal(px0 + m_ox, px0 + pw - 1 + m_ox, gy + m_oy, K(cPlotGrid));
      }

      // thin anti-aliased curve + endpoint marker
      if(pw >= 2) m_cv.PolylineWu(xs, ys, K(cCyan), STYLE_SOLID);
      int lx = xs[pw - 1] - m_ox;
      int ly = ys[pw - 1] - m_oy;
      Dot(lx, ly, 4, Mix(cCyan, cPlot, 0.72));
      Dot(lx, ly, 2, cCyan);
   }

   uint HashStep(uint h, uint v) const
   {
      h ^= v;
      h *= 16777619;
      return h;
   }

   uint CalcStateHash(const QNDashState &s) const
   {
      uint h = 2166136261;
      h = HashStep(h, m_minimized ? 1U : 0U);
      h = HashStep(h, (uint)s.statusKind);
      h = HashStep(h, (uint)s.posCount);
      h = HashStep(h, (uint)s.pendCount);
      h = HashStep(h, (uint)s.tradesToday);
      h = HashStep(h, (uint)s.winsToday);
      h = HashStep(h, (uint)s.lossesToday);
      h = HashStep(h, (uint)(int)MathRound(s.spreadPts));
      h = HashStep(h, (uint)(long)MathRound(s.equity * 100.0));
      h = HashStep(h, (uint)(long)MathRound(s.balance * 100.0));
      h = HashStep(h, (uint)(long)MathRound(s.totalPnlUsd * 100.0));
      h = HashStep(h, (uint)(long)MathRound(s.totalPnlPct * 100.0));
      h = HashStep(h, (uint)(long)MathRound(s.dayPnlUsd * 100.0));
      h = HashStep(h, (uint)(long)MathRound(s.dayPnlPct * 100.0));
      h = HashStep(h, (uint)(long)MathRound(s.ddTodayPct * 100.0));
      h = HashStep(h, (uint)(long)MathRound(s.floatPnl * 100.0));
      h = HashStep(h, (uint)(long)MathRound(s.openLots * 100.0));
      h = HashStep(h, (uint)(long)MathRound(s.freeMargin));
      h = HashStep(h, (uint)(long)MathRound(s.worstDailyDD * 100.0));
      h = HashStep(h, (uint)(long)MathRound(s.maxPeakDD * 100.0));
      h = HashStep(h, m_curveVer);
      h = HashStep(h, (uint)((long)s.serverTime / 60)); // minute granularity (no 1 Hz redraws)
      int slen = StringLen(s.strategy);
      h = HashStep(h, (uint)slen);
      for(int i = 0; i < slen; i++) h = HashStep(h, (uint)StringGetCharacter(s.strategy, i));
      int stlen = StringLen(s.status);
      h = HashStep(h, (uint)stlen);
      for(int i = 0; i < stlen; i++) h = HashStep(h, (uint)StringGetCharacter(s.status, i));
      int llen = StringLen(s.lotInfo);
      h = HashStep(h, (uint)llen);
      for(int i = 0; i < llen; i++) h = HashStep(h, (uint)StringGetCharacter(s.lotInfo, i));
      return h;
   }

public:
   CQNDash()
   {
      m_enabled = false; m_created = false; m_avOk = false; m_avSmOk = false;
      m_tglReady = false; m_minimized = false;
      m_bgFullReady = false; m_bgCompactReady = false; m_bgStrategy = "";
      m_lastHash = 0; m_curveVer = 0;
      m_name = "QuantumNeonHUD"; m_btnName = "QuantumNeonHUD_btn";
      m_wFull = 376; m_hFull = 428; m_wCompact = 384; m_hCompact = 48;
      m_ox = 3; m_oy = 3;
      m_w = m_wFull + 2 * m_ox; m_h = m_hFull + 2 * m_oy;
      m_x = 13; m_y = 23;
      m_curveN = 0;
      cBG       = 0x0B0F1A;
      cBorder   = 0x232F4C;
      cCard     = 0x111827;
      cCardBd   = 0x1F2B46;
      cLine     = 0x1B2438;
      cTrack    = 0x1A2338;
      cCurveFill= 0x0E2231;
      cPlot     = 0x0D1424;
      cPlotGrid = 0x16223A;
      cCurveTop = 0x103248;
      cText     = 0xF1F5F9;
      cMuted    = 0x97A5C0;
      cFaint    = 0x6F7D9A;
      cCyan     = 0x22D3EE;
      cSky      = 0x7DD3FC;
      cViolet   = 0x8B5CF6;
      cPink     = 0xEC4899;
      cGreen    = 0x34D399;
      cRed      = 0xFB7185;
      cAmber    = 0xFBBF24;
      cGreenBg  = 0x0C2A24; cGreenBd = 0x1E6B5A;
      cAmberBg  = 0x2A2110; cAmberBd = 0x6B531E;
      cRedBg    = 0x2A1218; cRedBd   = 0x6B2536;
   }

   void Init(bool enabled, int x = 13, int y = 23)
   {
      m_enabled = enabled; m_x = x; m_y = y; m_created = false;
      m_minimized = false; m_tglReady = false; m_curveN = 0;
      m_bgFullReady = false; m_bgCompactReady = false; m_bgStrategy = "";
      m_lastHash = 0; m_curveVer = 0;
      m_w = m_wFull + 2 * m_ox; m_h = m_hFull + 2 * m_oy;
      if(m_enabled)
      {
         g_qnHudRight = m_x + m_ox + m_wFull;
         g_qnHudTop   = m_y + m_oy;
      }
      else
      {
         g_qnHudRight = 8;
         g_qnHudTop   = 12;
      }
   }

   void PushEquity(double eq)
   {
      if(m_curveN >= 2 && MathAbs(eq - m_curve[m_curveN - 1]) < 0.01) return;
      if(m_curveN < QN_CURVE_MAX) m_curve[m_curveN++] = eq;
      else
      {
         for(int i = 1; i < QN_CURVE_MAX; i++) m_curve[i - 1] = m_curve[i];
         m_curve[QN_CURVE_MAX - 1] = eq;
      }
      m_curveVer++;
   }

   void EnsureToggle()
   {
      int px, py;
      if(m_minimized)
      {
         px = m_x + m_ox + (m_wCompact - 10 - 24);
         py = m_y + m_oy + 12;
      }
      else
      {
         px = m_x + m_ox + (m_wFull - 16 - 24);
         py = m_y + m_oy + 19;
      }
      string bmp = m_minimized ? "::assets\\qn_toggle_min.bmp" : "::assets\\qn_toggle_open.bmp";
      if(ObjectFind(0, m_btnName) >= 0)
      {
         ObjectSetInteger(0, m_btnName, OBJPROP_XDISTANCE, px);
         ObjectSetInteger(0, m_btnName, OBJPROP_YDISTANCE, py);
         ObjectSetString(0, m_btnName, OBJPROP_BMPFILE, 0, bmp);
      }
      else
      {
         ObjectCreate(0, m_btnName, OBJ_BITMAP_LABEL, 0, 0, 0);
         ObjectSetInteger(0, m_btnName, OBJPROP_CORNER, CORNER_LEFT_UPPER);
         ObjectSetInteger(0, m_btnName, OBJPROP_XDISTANCE, px);
         ObjectSetInteger(0, m_btnName, OBJPROP_YDISTANCE, py);
         ObjectSetString(0, m_btnName, OBJPROP_BMPFILE, 0, bmp);
         ObjectSetInteger(0, m_btnName, OBJPROP_BACK, false);
         ObjectSetInteger(0, m_btnName, OBJPROP_ZORDER, 1001);
         ObjectSetInteger(0, m_btnName, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, m_btnName, OBJPROP_HIDDEN, true);
         ObjectSetString(0, m_btnName, OBJPROP_TOOLTIP, "\n");
      }
      m_tglReady = true;
   }

   string ButtonName() const { return m_btnName; }
   bool IsMinimized() const { return m_minimized; }

   bool HandleButtonClick(string sparam)
   {
      if(sparam != m_btnName) return false;
      Toggle();
      return true;
   }

   void Toggle()
   {
      m_minimized = !m_minimized;
      if(ObjectFind(0, m_btnName) >= 0) ObjectDelete(0, m_btnName);
      m_tglReady = false;
      m_lastHash = 0;
      if(m_created) { m_cv.Destroy(); m_created = false; }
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
      ObjectSetInteger(0, m_name, OBJPROP_ZORDER, 1000);
      ObjectSetString(0, m_name, OBJPROP_TOOLTIP, "\n");
      m_created = true;
      return true;
   }

   // Returns true iff canvas pixels were updated (caller issues single ChartRedraw).
   bool Render(bool force = false)
   {
      if(!m_enabled) return false;
      if(!AllowedNow()) return false;
      int W = m_minimized ? m_wCompact : m_wFull;
      int H = m_minimized ? m_hCompact : m_hFull;
      g_qnHudRight = m_x + m_ox + W;
      g_qnHudTop   = m_y + m_oy;

      uint h = CalcStateHash(m_st);
      bool sizeChanged = (!m_created || m_w != W + 2 * m_ox || m_h != H + 2 * m_oy);
      if(!force && !sizeChanged && h == m_lastHash) return false;

      bool fresh = false;
      if(sizeChanged)
      {
         if(m_created) m_cv.Destroy();
         m_w = W + 2 * m_ox; m_h = H + 2 * m_oy;
         if(!Create()) return false;
         fresh = true;
      }
      if(m_minimized) DrawCompact(m_st);
      else Draw(m_st);
      m_cv.Update(false); // no synchronous ChartRedraw here; centralized in OnTimer
      m_lastHash = h;
      if(fresh || !m_tglReady) EnsureToggle();
      return true;
   }

   //--- static chrome bakers (executed ONCE per mode/strategy) ------
   void BakeStaticCompact()
   {
      int W = m_wCompact, H = m_hCompact;
      m_cv.Erase(0);
      DrawChrome(W, H, 14, false);
      if(!m_avSmOk)
      {
         int aw = 0, ah = 0;
         m_avSmOk = LoadBmp("::assets\\qn_avatar_s.bmp", m_avSm, aw, ah);
      }
      if(m_avSmOk) m_cv.BitBlt(10 + m_ox, 8 + m_oy, m_avSm, 32, 32, 0, 0, 32, 32);
      int tx = 51;
      Txt(tx, 12, "QUANTUM", cText, -82, "Segoe UI", FW_BOLD);
      int wq = TxtW("QUANTUM", -82, "Segoe UI", FW_BOLD);
      Txt(tx + wq + 5, 12, "NEON", cCyan, -82, "Segoe UI", FW_BOLD);
      m_cv.SavePixels(m_bgCompact);
      m_bgCompactReady = true;
   }

   void BakeStaticFull(const QNDashState &s)
   {
      int W = m_wFull, H = m_hFull;
      m_cv.Erase(0);
      DrawChrome(W, H, 15);
      if(!m_avOk)
      {
         int aw = 0, ah = 0;
         m_avOk = LoadBmp("::assets\\qn_avatar.bmp", m_av, aw, ah);
      }
      if(m_avOk) m_cv.BitBlt(16 + m_ox, 12 + m_oy, m_av, 40, 40, 0, 0, 40, 40);

      int tx = 67;
      Txt(tx, 18, "QUANTUM", cText, -96, "Segoe UI", FW_BOLD);
      int wq = TxtW("QUANTUM", -96, "Segoe UI", FW_BOLD);
      Txt(tx + wq + 6, 18, "NEON", cCyan, -96, "Segoe UI", FW_BOLD);
      int wn = TxtW("NEON", -96, "Segoe UI", FW_BOLD);
      int titleEnd = tx + wq + 6 + wn;

      string ver = QN_VER;
      int vw = TxtW(ver, -56, "Consolas", FW_BOLD) + 14;
      int vx = titleEnd + 9, vy = 15;
      RRect(vx, vy, vw, 17, 8, cCardBd);
      RRect(vx + 1, vy + 1, vw - 2, 15, 7, 0x151D31);
      Txt(vx + 7, vy + 5, ver, 0xA5B4FC, -56, "Consolas", FW_BOLD);

      int sx = tx;
      Txt(sx, 36, s.strategy, cSky, -64, "Segoe UI Semibold", FW_SEMIBOLD);
      sx += TxtW(s.strategy, -64, "Segoe UI Semibold", FW_SEMIBOLD);
      Txt(sx, 36, "  ·  ", cFaint, -64);
      sx += TxtW("  ·  ", -64);
      Txt(sx, 36, _Symbol + "  ·  " + QN_Tf(), cMuted, -64);

      HLine(16, W - 16, 60, cLine);

      // Static 2x2 metric card frames + titles
      int tw = 168, thT = 58, tx0 = 16, tx1 = 192, ty1 = 70, ty2 = 136;
      Card(tx0, ty1, tw, thT, 10, cCard, cCardBd);
      Dot(tx0 + 14, ty1 + 12, 2, cCyan);
      Txt(tx0 + 20, ty1 + 8, "EQUITY", cMuted, -56, "Segoe UI Semibold", FW_SEMIBOLD);

      Card(tx1, ty1, tw, thT, 10, cCard, cCardBd);
      Dot(tx1 + 14, ty1 + 12, 2, cGreen);
      Txt(tx1 + 20, ty1 + 8, "TOTAL P&L", cMuted, -56, "Segoe UI Semibold", FW_SEMIBOLD);

      Card(tx0, ty2, tw, thT, 10, cCard, cCardBd);
      Dot(tx0 + 14, ty2 + 12, 2, cViolet);
      Txt(tx0 + 20, ty2 + 8, "DAY P&L", cMuted, -56, "Segoe UI Semibold", FW_SEMIBOLD);

      Card(tx1, ty2, tw, thT, 10, cCard, cCardBd);
      Dot(tx1 + 14, ty2 + 12, 2, cPink);
      Txt(tx1 + 20, ty2 + 8, "DD TODAY", cMuted, -56, "Segoe UI Semibold", FW_SEMIBOLD);

      // Static positions card frame
      int cy = 202, chh = 76;
      Card(16, cy, W - 32, chh, 10, cCard, cCardBd);
      Dot(29, cy + 13, 2, cViolet);
      Txt(35, cy + 8, "POSITIONS", cMuted, -56, "Segoe UI Semibold", FW_SEMIBOLD);
      TxtR(W - 27, cy + 45, "FLOATING P&L", cFaint, -50, "Segoe UI Semibold", FW_SEMIBOLD);

      // Static risk bar labels + empty tracks
      int ry = 286, bw = 164, bx1 = 16, bx2 = 196;
      Txt(bx1, ry, "DAILY LOSS", cMuted, -54, "Segoe UI Semibold", FW_SEMIBOLD);
      RRect(bx1, ry + 15, bw, 5, 2, cTrack);
      Txt(bx2, ry, "MAX DRAWDOWN", cMuted, -54, "Segoe UI Semibold", FW_SEMIBOLD);
      RRect(bx2, ry + 15, bw, 5, 2, cTrack);

      // Static equity curve title + plot frame
      Txt(16, 316, "EQUITY CURVE", cMuted, -54, "Segoe UI Semibold", FW_SEMIBOLD);
      Card(16, 332, W - 32, 84, 10, cPlot, cCardBd);

      m_cv.SavePixels(m_bgFull);
      m_bgFullReady = true;
      m_bgStrategy  = s.strategy;
   }

   //--- compact (minimized) dynamic layout --------------------------
   void DrawCompact(const QNDashState &s)
   {
      int W = m_wCompact;
      if(!m_bgCompactReady || !m_cv.RestorePixels(m_bgCompact))
         BakeStaticCompact();

      uint stClr = cGreen, stBg = cGreenBg, stBd = cGreenBd;
      StatusColors(s, stClr, stBg, stBd);
      Dot(54, 30, 3, stClr);
      int lx = 62;
      Txt(lx, 28, s.status, stClr, -56, "Segoe UI Semibold", FW_SEMIBOLD);
      lx += TxtW(s.status, -56, "Segoe UI Semibold", FW_SEMIBOLD);
      Txt(lx, 28, "  ·  ", cFaint, -56);
      lx += TxtW("  ·  ", -56);
      Txt(lx, 28, s.strategy, cSky, -56, "Segoe UI Semibold", FW_SEMIBOLD);
      lx += TxtW(s.strategy, -56, "Segoe UI Semibold", FW_SEMIBOLD);
      Txt(lx, 28, "  ·  " + _Symbol, cMuted, -56);
      lx += TxtW("  ·  " + _Symbol, -56);

      int rx = W - 10 - 24 - 12;
      int avail = rx - lx - 8;
      if(avail < 40) avail = 40;
      string eqStr = WithCommas(DoubleToString(s.equity, 2));
      int eqSz = FitSize(eqStr, avail, -84, "Segoe UI", FW_SEMIBOLD);
      TxtR(rx, 12, eqStr, cText, eqSz, "Segoe UI", FW_SEMIBOLD);

      string dStr = StringFormat("DAY %+.2f%%", s.dayPnlPct);
      string tStr = StringFormat("TOT %+.2f%%", s.totalPnlPct);
      string both = dStr + "  " + tStr;
      int pctSz = FitSize(both, avail, -58, "Segoe UI", FW_SEMIBOLD);
      int wT = TxtW(tStr, pctSz, "Segoe UI", FW_SEMIBOLD);
      int wGap = TxtW("  ", pctSz, "Segoe UI", FW_SEMIBOLD);
      uint dayClr = (s.dayPnlPct >= 0) ? cGreen : cRed;
      uint totClr = (s.totalPnlPct >= 0) ? cGreen : cRed;
      TxtR(rx, 27, tStr, totClr, pctSz, "Segoe UI", FW_SEMIBOLD);
      TxtR(rx - wT - wGap, 27, dStr, dayClr, pctSz, "Segoe UI", FW_SEMIBOLD);
   }

   //--- full dynamic layout (single memcpy restore + dynamic text) --
   void Draw(const QNDashState &s)
   {
      int W = m_wFull;
      if(!m_bgFullReady || m_bgStrategy != s.strategy || !m_cv.RestorePixels(m_bgFull))
         BakeStaticFull(s);

      // status pill (no 1-second blink pulse)
      uint stClr = cGreen, stBg = cGreenBg, stBd = cGreenBd;
      StatusColors(s, stClr, stBg, stBd);
      int sw = TxtW(s.status, -64, "Segoe UI Semibold", FW_SEMIBOLD);
      int pw = sw + 33, ph = 24;
      int toggleX = W - 16 - 24;
      int px = toggleX - 8 - pw, py = 19;
      RRect(px, py, pw, ph, ph / 2, stBd);
      RRect(px + 1, py + 1, pw - 2, ph - 2, ph / 2 - 1, stBg);
      Dot(px + 13, py + 12, 3, stClr);
      Txt(px + 22, py + 8, s.status, stClr, -64, "Segoe UI Semibold", FW_SEMIBOLD);

      //===== metric values (2 x 2) ==================================
      int tw = 168, tx0 = 16, tx1 = 192, ty1 = 70, ty2 = 136;

      string eqTxt = WithCommas(DoubleToString(s.equity, 2));
      Txt(tx0 + 11, ty1 + 22, eqTxt, cText, FitSize(eqTxt, tw - 22, -112, "Segoe UI", FW_SEMIBOLD), "Segoe UI", FW_SEMIBOLD);
      string balTxt = "BAL " + WithCommas(DoubleToString(s.balance, 2));
      Txt(tx0 + 11, ty1 + 42, balTxt, cFaint, FitSize(balTxt, tw - 22, -60));

      uint tClr = (s.totalPnlUsd >= 0.0) ? cGreen : cRed;
      string totTxt = Money(s.totalPnlUsd, true);
      Txt(tx1 + 11, ty1 + 22, totTxt, tClr, FitSize(totTxt, tw - 22, -112, "Segoe UI", FW_SEMIBOLD), "Segoe UI", FW_SEMIBOLD);
      string retTxt = StringFormat("RETURN %+.2f%%", s.totalPnlPct);
      Txt(tx1 + 11, ty1 + 42, retTxt, cFaint, FitSize(retTxt, tw - 22, -60));

      uint pnlClr = (s.dayPnlPct >= 0.0) ? cGreen : cRed;
      string pnlTxt = StringFormat("%+.2f%%", s.dayPnlPct);
      Txt(tx0 + 11, ty2 + 22, pnlTxt, pnlClr, FitSize(pnlTxt, tw - 22, -112, "Segoe UI", FW_SEMIBOLD), "Segoe UI", FW_SEMIBOLD);
      string dayUsd = Money(s.dayPnlUsd, true);
      Txt(tx0 + 11, ty2 + 42, dayUsd, cFaint, FitSize(dayUsd, tw - 22, -60));

      uint ddClr = (s.ddTodayPct > 2.0) ? cRed : (s.ddTodayPct > 1.0 ? cAmber : cGreen);
      string ddTxt = StringFormat("%.2f%%", s.ddTodayPct);
      Txt(tx1 + 11, ty2 + 22, ddTxt, ddClr, FitSize(ddTxt, tw - 22, -112, "Segoe UI", FW_SEMIBOLD), "Segoe UI", FW_SEMIBOLD);
      string spreadTxt = "SPREAD " + IntegerToString((int)MathRound(s.spreadPts)) + " pts";
      Txt(tx1 + 11, ty2 + 42, spreadTxt, cFaint, FitSize(spreadTxt, tw - 22, -60));

      //===== positions dynamic content ==============================
      int cy = 202;
      int posW = TxtW("POSITIONS", -56, "Segoe UI Semibold", FW_SEMIBOLD);
      string clockTxt = TimeToString(s.serverTime, TIME_DATE | TIME_MINUTES);
      int clkW = TxtW(clockTxt, -60, "Consolas", FW_BOLD);
      string tradeWord = (s.tradesToday == 1) ? "trade" : "trades";
      string metaHdr = StringFormat("  ·  %d %s today  ·  %s", s.tradesToday, tradeWord, s.lotInfo);
      int mAvail = (W - 27 - clkW - 8) - (35 + posW);
      if(mAvail > 24)
         Txt(35 + posW, cy + 8, metaHdr, cFaint, FitSize(metaHdr, mAvail, -52, "Segoe UI", FW_SEMIBOLD));
      TxtR(W - 27, cy + 7, clockTxt, 0x93C5FD, -60, "Consolas", FW_BOLD);

      int rowTop = cy + 25;
      int bigSize = -104, smallSize = -68;
      int baseY = rowTop + CapH(bigSize);
      int smallTop = baseY - CapH(smallSize);
      int x = 27;
      string c1 = IntegerToString(s.posCount);
      Txt(x, rowTop, c1, cText, bigSize, "Segoe UI", FW_SEMIBOLD);
      x += TxtW(c1, bigSize, "Segoe UI", FW_SEMIBOLD);
      Txt(x, smallTop, " open", cMuted, smallSize);
      x += TxtW(" open", smallSize);
      int sepW = TxtW("  ·  ", smallSize);
      Txt(x, smallTop, "  ·  ", cFaint, smallSize);
      x += sepW;
      string c2 = IntegerToString(s.pendCount);
      Txt(x, rowTop, c2, cText, bigSize, "Segoe UI", FW_SEMIBOLD);
      x += TxtW(c2, bigSize, "Segoe UI", FW_SEMIBOLD);
      Txt(x, smallTop, " pending", cMuted, smallSize);

      uint fClr = (s.floatPnl >= 0) ? cGreen : cRed;
      string fTxt = Money(s.floatPnl, true);
      TxtR(W - 27, rowTop, fTxt, fClr, FitSize(fTxt, (W - 27) - x - 12, -100, "Segoe UI", FW_SEMIBOLD), "Segoe UI", FW_SEMIBOLD);

      int closedToday = s.winsToday + s.lossesToday;
      string leftStr = "Trades " + IntegerToString(s.tradesToday);
      if(closedToday > 0)
      {
         double wrPct = 100.0 * (double)s.winsToday / (double)closedToday;
         leftStr += StringFormat("  ·  Win %.0f%% (%dW/%dL)", wrPct, s.winsToday, s.lossesToday);
      }
      else leftStr += "  ·  no closed trades yet";
      string rightStr = StringFormat("%.2f lots  ·  free %s", s.openLots, Money(s.freeMargin));
      int fsz = -56;
      int maxBW = (W - 27) - 27 - 10;
      while(fsz > -42 && TxtW(leftStr, fsz, "Segoe UI", FW_SEMIBOLD) + TxtW(rightStr, fsz, "Segoe UI", FW_SEMIBOLD) > maxBW)
         fsz -= 2;
      Txt(27, cy + 58, leftStr, cMuted, fsz, "Segoe UI", FW_SEMIBOLD);
      TxtR(W - 27, cy + 58, rightStr, cFaint, fsz, "Segoe UI", FW_SEMIBOLD);

      //===== risk bar values & fills ================================
      int ry = 286, bw = 164, bx1 = 16, bx2 = 196;
      bool dOn = (s.dailyLimit > 0.0);
      double rD = dOn ? s.ddTodayPct / s.dailyLimit : 0.0;
      uint fillD = (rD >= 0.8) ? cRed : (rD >= 0.5 ? cAmber : cGreen);
      TxtR(bx1 + bw, ry, dOn ? StringFormat("%.2f%% / %.2f%%", s.ddTodayPct, s.dailyLimit)
                             : StringFormat("OFF · %.1f%%", s.worstDailyDD),
           dOn ? 0xE2E8F0 : cFaint, -58, "Segoe UI", FW_SEMIBOLD);
      if(dOn && rD > 0.005) RRect(bx1, ry + 15, (int)MathMax(5.0, bw * MathMin(rD, 1.0)), 5, 2, fillD);

      bool oOn = (s.overallLimit > 0.0);
      double rO = oOn ? s.maxPeakDD / s.overallLimit : 0.0;
      uint fillO = (rO >= 0.8) ? cRed : (rO >= 0.5 ? cAmber : cCyan);
      TxtR(bx2 + bw, ry, oOn ? StringFormat("%.2f%% / %.2f%%", s.maxPeakDD, s.overallLimit)
                             : StringFormat("OFF · %.1f%%", s.maxPeakDD),
           oOn ? 0xE2E8F0 : cFaint, -58, "Segoe UI", FW_SEMIBOLD);
      if(oOn && rO > 0.005) RRect(bx2, ry + 15, (int)MathMax(5.0, bw * MathMin(rO, 1.0)), 5, 2, fillO);

      //===== equity curve delta & plot ==============================
      int qy = 316;
      if(m_curveN >= 2)
      {
         double d = m_curve[m_curveN - 1] - m_curve[0];
         double dp = (m_curve[0] != 0.0) ? 100.0 * d / MathAbs(m_curve[0]) : 0.0;
         string chg = Money(d, true) + StringFormat("  (%+.2f%%)", dp);
         uint dClr = (d >= 0.0) ? cGreen : cRed;
         TxtR(W - 16, qy, chg, dClr, FitSize(chg, W - 32 - 100, -56, "Segoe UI", FW_SEMIBOLD), "Segoe UI", FW_SEMIBOLD);
      }
      DrawCurvePlot(16, 332, W - 32, 84);
   }

   void Clear()
   {
      g_qnHudRight = 8;
      g_qnHudTop   = 12;
      m_bgFullReady = false; m_bgCompactReady = false; m_bgStrategy = "";
      m_lastHash = 0;
      ArrayFree(m_bgFull); ArrayFree(m_bgCompact);
      ArrayFree(m_av); ArrayFree(m_avSm);
      m_avOk = false; m_avSmOk = false;
      if(ObjectFind(0, m_btnName) >= 0) ObjectDelete(0, m_btnName);
      m_tglReady = false;
      if(!m_created) return;
      m_cv.Destroy();
      m_created = false;
   }

   //--- timeframe label helper (uses chart period) -------------------
   string QN_Tf()
   {
      string p = EnumToString(Period());
      StringReplace(p, "PERIOD_", "");
      return p;
   }
};

#endif
