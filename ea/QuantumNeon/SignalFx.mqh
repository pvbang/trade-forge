//+------------------------------------------------------------------+
//| SignalFx.mqh — Quantum Neon on-chart signal overlay v1.05        |
//| Lightweight native-object layer (no per-tick canvas repaint):    |
//|  - entry arrows from real deals (magic range)                    |
//|  - strategy signal levels (pivots, breakouts, DCA basket/grid)   |
//|  - indicator segments (EMA20/50/200, UT trailing stop)           |
//|  - compact signal strip docked beside the HUD (left side)        |
//| Live & visual tester only; skipped in non-visual backtests.      |
//| All drawing is throttled (>=200 ms real time), runs AFTER the    |
//| strategy logic in OnTick and never touches trading state.        |
//+------------------------------------------------------------------+
#ifndef QN_SIGNALFX_MQH
#define QN_SIGNALFX_MQH

#include <Canvas\Canvas.mqh>

#define FX_PFX         "QNFX_"
#define FX_MAX_EVENTS  96
#define FX_MAX_ARROWS  48
#define FX_MAX_LEVELS  64
#define FX_MAX_SEGS    96
#define FX_MIN_GAP_US  400000UL   // <= 2.5 Hz overlay refresh (throttled, after logic)

// palette (0xRRGGBB)
#define FX_C_UP        0x2FBF9A
#define FX_C_DN        0xE2627C
#define FX_C_UP_T      0x8FF0D4
#define FX_C_DN_T      0xFFB0BF
#define FX_C_TP        0x34D399
#define FX_C_SL        0xFB7185
#define FX_C_AVG       0xE2E8F0
#define FX_C_ADD       0xF0B23A
#define FX_C_ADD_T     0xFDE68A
#define FX_C_EMA       0x38BDF8
#define FX_C_EMA50     0x22D3EE
#define FX_C_EMA200    0x8B5CF6
#define FX_C_MUTED     0x8A97B4
#define FX_C_FAINT     0x6B7896
#define FX_C_CHIP_BG   0x0E1422
#define FX_C_CHIP_BD   0x223052

struct FxEvent { datetime t; double price; int dir; };

FxEvent g_fxEv[FX_MAX_EVENTS];
int     g_fxEvHead = 0, g_fxEvCount = 0;
int     g_fxArrDir[FX_MAX_ARROWS];
int     g_fxArrowUsed = 0;
int     g_fxLvlUsed = 0;
int     g_fxSegUsed = 0;
bool    g_fxActive = false;
bool    g_fxEvDirty = true;
bool    g_fxChartDirty = false;
ulong   g_fxLastUs = 0;
uint    g_fxSigPrev = 0;
uint    g_fxEvVer = 0;

uint FxHash(uint h, uint v)
{
   h ^= v;
   h *= 16777619;
   return h;
}

// signal strip (mini canvas docked beside the HUD, redrawn only when its text changes)
CCanvas g_fxChip;
bool    g_fxChipReady = false;
string  g_fxChipName = "QNFX_CHIP";
int     g_fxChipW = 420, g_fxChipH = 26, g_fxChipDrawW = 0;
string  g_fxChipKey = "";

color FxCol(uint rgb)
{
   return (color)(((rgb >> 16) & 0xFF) | (rgb & 0xFF00) | ((rgb & 0xFF) << 16));
}
uint FxK(uint rgb) { return (0xFF000000 | (rgb & 0xFFFFFF)); }

//--- event ring (called from OnTradeTransaction; no chart work here)
void QN_FxOnDeal(ulong deal)
{
   if(!g_fxActive) return;
   if(!HistoryDealSelect(deal)) return;
   if(HistoryDealGetString(deal, DEAL_SYMBOL) != _Symbol) return;
   long magic = HistoryDealGetInteger(deal, DEAL_MAGIC);
   if(magic < g_blMagic || magic > g_blMagic + 80) return;
   if(HistoryDealGetInteger(deal, DEAL_ENTRY) != DEAL_ENTRY_IN) return;
   int dir = (HistoryDealGetInteger(deal, DEAL_TYPE) == DEAL_TYPE_BUY) ? 1 : -1;
   datetime t = (datetime)HistoryDealGetInteger(deal, DEAL_TIME);
   double px = HistoryDealGetDouble(deal, DEAL_PRICE);
   if(t <= 0 || px <= 0.0) return;
   int idx;
   if(g_fxEvCount < FX_MAX_EVENTS)
   {
      idx = (g_fxEvHead + g_fxEvCount) % FX_MAX_EVENTS;
      g_fxEvCount++;
   }
   else
   {
      idx = g_fxEvHead;
      g_fxEvHead = (g_fxEvHead + 1) % FX_MAX_EVENTS;
   }
   g_fxEv[idx].t = t;
   g_fxEv[idx].price = px;
   g_fxEv[idx].dir = dir;
   g_fxEvDirty = true;
   g_fxEvVer++;
}

//--- collectors (write into pre-allocated fixed arrays: zero heap reallocations)
void FxPushLvl(double &p[], string &t[], uint &c[], int &s[], int &w[], int &n,
               double price, string text, uint col, int style = STYLE_DOT, int width = 1)
{
   if(price <= 0.0 || n >= FX_MAX_LEVELS) return;
   p[n] = price; t[n] = text; c[n] = col; s[n] = style; w[n] = width;
   n++;
}

//--- duplicate/overlapping level collapse ------------------------------
// Lower rank wins: SL > TP > entry/BUY-SELL > AVG > ADD > generic signal.
// Style breaks ties: solid > dash > dot.
int FxLevelPriority(const string text, int style)
{
   int cat = 5;
   if(StringFind(text, "SIG SL") == 0 || StringFind(text, "SL ") == 0) cat = 0;
   else if(StringFind(text, "SIG TP") == 0 || StringFind(text, "TP ") == 0) cat = 1;
   else if(StringFind(text, "BUY ") == 0 || StringFind(text, "SELL ") == 0) cat = 2;
   else if(StringFind(text, "AVG ") == 0) cat = 3;
   else if(StringFind(text, "ADD") == 0) cat = 4;
   int stRank = (style == STYLE_SOLID) ? 0 : ((style == STYLE_DASH) ? 1 : 2);
   return cat * 10 + stRank;
}

void FxMergeLevels(double &lp[], string &lt[], uint &lc[], int &ls[], int &lw[], int &nl, double tol)
{
   if(nl <= 1 || tol <= 0.0) return;
   double np[FX_MAX_LEVELS]; string nt[FX_MAX_LEVELS]; uint nc[FX_MAX_LEVELS];
   int ns[FX_MAX_LEVELS], nw[FX_MAX_LEVELS];
   int nn = 0;
   for(int i = 0; i < nl; i++)
   {
      int m = -1;
      for(int j = 0; j < nn; j++)
         if(MathAbs(np[j] - lp[i]) <= tol) { m = j; break; }
      if(m < 0)
      {
         np[nn] = lp[i]; nt[nn] = lt[i]; nc[nn] = lc[i]; ns[nn] = ls[i]; nw[nn] = lw[i];
         nn++;
      }
      else if(FxLevelPriority(lt[i], ls[i]) < FxLevelPriority(nt[m], ns[m]))
      {
         np[m] = lp[i]; nt[m] = lt[i]; nc[m] = lc[i]; ns[m] = ls[i]; nw[m] = lw[i];
      }
   }
   for(int i = 0; i < nn; i++)
   {
      lp[i] = np[i]; lt[i] = nt[i]; lc[i] = nc[i]; ls[i] = ns[i]; lw[i] = nw[i];
   }
   nl = nn;
}

void FxPushSeg(datetime &t1[], double &p1[], datetime &t2[], double &p2[],
               uint &c[], int &w[], int &n,
               datetime a1, double v1, datetime a2, double v2, uint col, int width = 1)
{
   if(n >= FX_MAX_SEGS) return;
   if(a1 <= 0 || a2 <= 0 || v1 <= 0.0 || v2 <= 0.0) return;
   t1[n] = a1; p1[n] = v1; t2[n] = a2; p2[n] = v2; c[n] = col; w[n] = width;
   n++;
}

//--- object helpers --------------------------------------------------
void FxEnsureHLine(string name, double price, uint rgb, int style, int width)
{
   if(ObjectFind(0, name) < 0)
   {
      ObjectCreate(0, name, OBJ_HLINE, 0, 0, price);
      ObjectSetInteger(0, name, OBJPROP_BACK, true);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, name, OBJPROP_ZORDER, 40);
      ObjectSetString(0, name, OBJPROP_TOOLTIP, "\n");
   }
   ObjectSetDouble(0, name, OBJPROP_PRICE, 0, price);
   ObjectSetInteger(0, name, OBJPROP_COLOR, FxCol(rgb));
   ObjectSetInteger(0, name, OBJPROP_STYLE, style);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, width);
}

void FxEnsureLabel(string name, string text, uint rgb, int xdist, int ydist)
{
   if(ObjectFind(0, name) < 0)
   {
      ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
      ObjectSetString(0, name, OBJPROP_FONT, "Segoe UI Semibold");
      ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 7);
      ObjectSetInteger(0, name, OBJPROP_BACK, false); // stays above chart lines / level chips
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, name, OBJPROP_ZORDER, 45);
      ObjectSetString(0, name, OBJPROP_TOOLTIP, "\n");
   }
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 7);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_COLOR, FxCol(rgb));
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, xdist);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, ydist);
}

void FxEnsureLabelBg(string name, int left, int top, int w, int h, bool visible)
{
   if(!visible)
   {
      if(ObjectFind(0, name) >= 0)
      {
         ObjectSetInteger(0, name, OBJPROP_XDISTANCE, -1000);
         ObjectSetInteger(0, name, OBJPROP_YDISTANCE, -1000);
         ObjectSetInteger(0, name, OBJPROP_XSIZE, 1);
         ObjectSetInteger(0, name, OBJPROP_YSIZE, 1);
      }
      return;
   }
   if(ObjectFind(0, name) < 0)
   {
      ObjectCreate(0, name, OBJ_RECTANGLE_LABEL, 0, 0, 0);
      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_BACK, true);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, name, OBJPROP_ZORDER, 44);
      ObjectSetInteger(0, name, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, name, OBJPROP_BGCOLOR, FxCol(0x0A0E18));
      ObjectSetInteger(0, name, OBJPROP_COLOR, FxCol(0x0A0E18));
      ObjectSetString(0, name, OBJPROP_TOOLTIP, "\n");
   }
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, left);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, top);
   ObjectSetInteger(0, name, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, name, OBJPROP_YSIZE, h);
}

void FxEnsureSeg(string name, datetime a1, double v1, datetime a2, double v2, uint rgb, int width)
{
   if(ObjectFind(0, name) < 0)
   {
      ObjectCreate(0, name, OBJ_TREND, 0, a1, v1, a2, v2);
      ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, false);
      ObjectSetInteger(0, name, OBJPROP_BACK, true);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, name, OBJPROP_ZORDER, 30);
      ObjectSetString(0, name, OBJPROP_TOOLTIP, "\n");
   }
   ObjectMove(0, name, 0, a1, v1);
   ObjectMove(0, name, 1, a2, v2);
   ObjectSetInteger(0, name, OBJPROP_COLOR, FxCol(rgb));
   ObjectSetInteger(0, name, OBJPROP_WIDTH, width);
   ObjectSetInteger(0, name, OBJPROP_STYLE, STYLE_SOLID);
}

void FxDeleteIf(string name)
{
   if(ObjectFind(0, name) >= 0) ObjectDelete(0, name);
}

//--- signal strip canvas -------------------------------------------
void FxChipRound(int x, int y, int w, int h, int r, uint rgb)
{
   if(w <= 0 || h <= 0) return;
   if(r * 2 > w) r = w / 2;
   if(r * 2 > h) r = h / 2;
   uint srgb = rgb & 0xFFFFFF;
   for(int yy = y; yy < y + h; yy++)
   {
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
      int i0 = (int)MathFloor(xl), i1 = (int)MathCeil(xr);
      for(int px = i0; px < i1; px++)
      {
         if(px < 0 || px >= g_fxChipW) continue;
         double cov = MathMin((double)(px + 1), xr) - MathMax((double)px, xl);
         if(cov <= 0.0) continue;
         if(cov > 1.0) cov = 1.0;
         if(cov >= 0.999) g_fxChip.PixelSet(px, yy, FxK(srgb));
         else g_fxChip.PixelSet(px, yy, (((uint)MathRound(cov * 255.0)) << 24) | srgb);
      }
   }
}

void FxDrawChip(string strat, string state, uint clr)
{
   if(!g_fxChipReady)
   {
      if(!g_fxChip.CreateBitmapLabel(g_fxChipName, 0, 0, g_fxChipW, g_fxChipH, COLOR_FORMAT_ARGB_NORMALIZE)) return;
      ObjectSetInteger(0, g_fxChipName, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, g_fxChipName, OBJPROP_BACK, false);
      ObjectSetInteger(0, g_fxChipName, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, g_fxChipName, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, g_fxChipName, OBJPROP_ZORDER, 900);
      ObjectSetString(0, g_fxChipName, OBJPROP_TOOLTIP, "\n");
      g_fxChipReady = true;
   }
   g_fxChip.Erase(0);
   int sz = -66;
   g_fxChip.FontSet("Segoe UI Semibold", sz, FW_SEMIBOLD);
   int wSt = (int)g_fxChip.TextWidth(strat);
   int wSep = (int)g_fxChip.TextWidth("  ·  ");
   int wSte = (int)g_fxChip.TextWidth(state);
   int w = 12 + 6 + 7 + wSt + wSep + wSte + 12;
   if(w > g_fxChipW) w = g_fxChipW;
   int x0 = 0; // left-aligned: canvas itself is docked next to the HUD
   g_fxChipDrawW = w;
   FxChipRound(x0, 0, w, g_fxChipH, 13, FX_C_CHIP_BD);
   FxChipRound(x0 + 1, 1, w - 2, g_fxChipH - 2, 12, FX_C_CHIP_BG);
   int cy = g_fxChipH / 2;
   g_fxChip.FillCircle(x0 + 15, cy, 3, FxK(clr));
   int ty = 9 - 3; // cap top 9 minus TextOut leading
   int tx = x0 + 24;
   g_fxChip.FontSet("Segoe UI Semibold", sz, FW_SEMIBOLD);
   g_fxChip.TextOut(tx, ty, strat, FxK(0xA9B6D0), TA_LEFT | TA_TOP);
   tx += wSt;
   g_fxChip.TextOut(tx, ty, "  ·  ", FxK(0x55627E), TA_LEFT | TA_TOP);
   tx += wSep;
   g_fxChip.TextOut(tx, ty, state, FxK(clr), TA_LEFT | TA_TOP);
   g_fxChip.Update(false);
   g_fxChipKey = strat + "|" + state + "|" + IntegerToString((int)clr);
}

void FxPlaceChip()
{
   if(!g_fxChipReady) return;
   int cw = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
   int ch = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS);
   if(cw < 200 || ch < 120) return;
   int wDraw = (g_fxChipDrawW > 0) ? g_fxChipDrawW : g_fxChipW;
   int x = g_qnHudRight + 10;
   int y = g_qnHudTop + 10;
   if(x + wDraw > cw - 8) x = cw - 8 - wDraw;
   if(x < 8) x = 8;
   if(y < 4) y = 4;
   ObjectSetInteger(0, g_fxChipName, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, g_fxChipName, OBJPROP_YDISTANCE, y);
}

//--- strategy builders ---------------------------------------------
string FxStratName()
{
   switch(InpStrategy)
   {
      case QN_STRAT_BREAKOUT_MATRIX:  return "Breakout Matrix";
      case QN_STRAT_BREAKOUT_DUO:     return "Breakout Duo";
      case QN_STRAT_H1_PIVOT_SCALPER: return "H1 Pivot Scalper";
      case QN_STRAT_TRIPLE_PIVOT:     return "Triple Pivot Scalper";
      case QN_STRAT_TREND_PULLBACK:   return "Trend Pullback ATR";
      case QN_STRAT_PIVOT_SWING:      return "H1 Pivot Swing";
      case QN_STRAT_TREND_DCA:        return "Trend DCA";
      case QN_STRAT_UTBOT_DCA:        return "UT Bot DCA";
      case QN_STRAT_IRON_STOPS:       return "Iron Stops";
      case QN_STRAT_DEMARK_TD:        return "DeMark TD Continuation";
      case QN_STRAT_MM_SWEEP:         return "Market Maker Sweep";
      case QN_STRAT_PIVOT_LEVELS:     return "Pivot & Key Levels";
      case QN_STRAT_MR_PULLBACK:      return "Pullback Mean-Reversion";
      case QN_STRAT_COMBO:            return "Combo (All 5)";
      case QN_STRAT_ORB:              return "Opening Range Breakout";
   }
   return "Quantum Neon";
}

string FxArrowTxt(int dir) { return (dir > 0) ? "▲" : (dir < 0 ? "▼" : "—"); }

void FxBuildHoggy(double &lp[], string &lt[], uint &lc[], int &ls[], int &lw[], int &nl,
                  string &state, uint &clr)
{
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   int setups = 0, pend = 0;
   double cdist[8], cp[8]; string ct[8]; uint cc[8]; int cs[8]; int cn = 0;
   for(int k = 0; k < g_hqCount; k++)
   {
      int st = g_hq[k].state;
      if(st != 0 && st != 1) continue;
      if(st == 0) setups++; else pend++;
      int s = g_hq[k].slot;
      bool isBuy = (g_hslots[s].dir > 0);
      double price = g_hq[k].entry;
      double d = MathAbs(price - bid);
      int pos = -1;
      for(int i = 0; i < cn; i++) if(d < cdist[i]) { pos = i; break; }
      if(pos < 0 && cn < 8) pos = cn;
      if(pos < 0) continue;
      if(cn < 8) cn++;
      for(int j = cn - 1; j > pos; j--)
      {
         cdist[j] = cdist[j - 1]; cp[j] = cp[j - 1]; ct[j] = ct[j - 1];
         cc[j] = cc[j - 1]; cs[j] = cs[j - 1];
      }
      cdist[pos] = d; cp[pos] = price;
      ct[pos] = (isBuy ? "▲ " : "▼ ") + DoubleToString(price, _Digits);
      cc[pos] = isBuy ? FX_C_UP_T : FX_C_DN_T;
      cs[pos] = (st == 1) ? STYLE_SOLID : STYLE_DOT;
   }
   for(int i = 0; i < cn; i++)
   {
      int n0 = nl;
      FxPushLvl(lp, lt, lc, ls, lw, nl, cp[i], ct[i], FX_C_UP_T, STYLE_DOT);
      if(nl > n0) { lc[nl - 1] = cc[i]; ls[nl - 1] = cs[i]; }
   }
   if(pend > 0) { state = StringFormat("%d SETUPS · %d PENDING", setups, pend); clr = FX_C_TP; }
   else if(setups > 0) { state = StringFormat("%d SETUPS · SCANNING", setups); clr = FX_C_EMA; }
   else { state = "SCANNING H1 PIVOTS"; clr = FX_C_FAINT; }
}

void FxBuildUbs(double &lp[], string &lt[], uint &lc[], int &ls[], int &lw[], int &nl,
                string &state, uint &clr)
{
   int pend = 0;
   for(int slot = 0; slot < 6; slot++)
   {
      if(g_ubsPend[slot] == 0) continue;
      double price = g_ubsPendPrice[slot];
      if(price <= 0.0) continue;
      bool isBuy = ((slot & 1) == 0);
      string txt = (isBuy ? "▲ " : "▼ ") + DoubleToString(price, _Digits);
      int n0 = nl;
      FxPushLvl(lp, lt, lc, ls, lw, nl, price, txt, FX_C_UP_T, STYLE_SOLID);
      if(nl > n0) { lc[nl - 1] = isBuy ? FX_C_UP : FX_C_DN; pend++; }
   }
   if(pend > 0) { state = StringFormat("%d PENDING BREAKOUTS", pend); clr = FX_C_TP; }
   else { state = "SCANNING PIVOTS"; clr = FX_C_FAINT; }
}

void FxBuildCore(double &lp[], string &lt[], uint &lc[], int &ls[], int &lw[], int &nl,
                 string &state, uint &clr)
{
   int chans = 0, trig = 0;
   for(int ci = 0; ci < g_chCount; ci++)
   {
      bool any = false;
      double bl = g_chBuyLvl[ci], sl = g_chSellLvl[ci];
      if(bl > 0.0)
      {
         int n0 = nl;
         FxPushLvl(lp, lt, lc, ls, lw, nl, bl, "▲ " + DoubleToString(bl, _Digits), FX_C_UP_T, STYLE_DOT);
         if(nl > n0) { lc[nl - 1] = FX_C_UP; any = true; trig++; }
      }
      if(sl > 0.0)
      {
         int n0 = nl;
         FxPushLvl(lp, lt, lc, ls, lw, nl, sl, "▼ " + DoubleToString(sl, _Digits), FX_C_DN_T, STYLE_DOT);
         if(nl > n0) { lc[nl - 1] = FX_C_DN; any = true; trig++; }
      }
      if(any) chans++;
   }
   if(chans > 0) { state = StringFormat("%d CHANNELS · %d TRIGGERS", chans, trig); clr = FX_C_EMA; }
   else { state = "SCANNING CHANNELS"; clr = FX_C_FAINT; }
}

void FxBuildTrend(double &lp[], string &lt[], uint &lc[], int &ls[], int &lw[], int &nl,
                  datetime &st1[], double &sp1[], datetime &st2[], double &sp2[], uint &sc[], int &sw[], int &ns,
                  string &state, uint &clr)
{
   // M15 EMA20 pullback line
   double buf[];
   ArraySetAsSeries(buf, true);
   if(g_trHEmaFast != INVALID_HANDLE && CopyBuffer(g_trHEmaFast, 0, 0, 26, buf) >= 26)
   {
      for(int s = 24; s >= 1; s--)
      {
         datetime a1 = iTime(_Symbol, PERIOD_M15, s + 1);
         datetime a2 = iTime(_Symbol, PERIOD_M15, s);
         FxPushSeg(st1, sp1, st2, sp2, sc, sw, ns, a1, buf[s + 1], a2, buf[s], FX_C_EMA, 1);
      }
   }
   int bias = 0;
   if(g_trCtx.ready)
   {
      if(g_trCtx.htfClose > g_trCtx.htfEmaFast && g_trCtx.htfEmaFast > g_trCtx.htfEmaSlow &&
         g_trCtx.htfEmaFast > g_trCtx.htfEmaFast3) bias = 1;
      else if(g_trCtx.htfClose < g_trCtx.htfEmaFast && g_trCtx.htfEmaFast < g_trCtx.htfEmaSlow &&
              g_trCtx.htfEmaFast < g_trCtx.htfEmaFast3) bias = -1;
      if(bias != 0 && g_trCtx.htfAtr > 0.0 &&
         MathAbs(g_trCtx.htfClose - g_trCtx.htfEmaFast) / g_trCtx.htfAtr < QN_TR_STRENGTH_MIN) bias = 0;
   }
   if(g_trHas)
   {
      state = StringFormat("IN TRADE %s · SL TRAIL", FxArrowTxt(g_trDir));
      clr = (g_trDir > 0) ? FX_C_TP : FX_C_SL;
   }
   else
   {
      state = "H1 BIAS " + FxArrowTxt(bias) + ((bias == 0) ? " · WAIT" : " · WAIT PULLBACK");
      clr = (bias > 0) ? FX_C_TP : (bias < 0 ? FX_C_SL : FX_C_FAINT);
   }
}

void FxBuildSwing(double &lp[], string &lt[], uint &lc[], int &ls[], int &lw[], int &nl,
                  datetime &st1[], double &sp1[], datetime &st2[], double &sp2[], uint &sc[], int &sw[], int &ns,
                  string &state, uint &clr)
{
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   int total = 0, pend = 0;
   double cdist[8], cp[8]; string ct[8]; uint cc[8]; int cs[8]; int cn = 0;
   for(int k = 0; k < SW_MAX_LEVELS; k++)
   {
      if(!g_swLv[k].active) continue;
      if(g_swLv[k].state == 1) pend++;
      if(g_swLv[k].state != 0 && g_swLv[k].state != 1) continue;
      total++;
      double price = g_swLv[k].raw;
      if(price <= 0.0) continue;
      bool isBuy = (g_swLv[k].dir > 0);
      double d = MathAbs(price - bid);
      int pos = -1;
      for(int i = 0; i < cn; i++) if(d < cdist[i]) { pos = i; break; }
      if(pos < 0 && cn < 8) pos = cn;
      if(pos < 0) continue;
      if(cn < 8) cn++;
      for(int j = cn - 1; j > pos; j--)
      {
         cdist[j] = cdist[j - 1]; cp[j] = cp[j - 1]; ct[j] = ct[j - 1];
         cc[j] = cc[j - 1]; cs[j] = cs[j - 1];
      }
      cdist[pos] = d; cp[pos] = price;
      ct[pos] = (isBuy ? "▲ " : "▼ ") + DoubleToString(price, _Digits);
      cc[pos] = isBuy ? FX_C_UP : FX_C_DN;
      cs[pos] = (g_swLv[k].state == 1) ? STYLE_SOLID : STYLE_DOT;
   }
   for(int i = 0; i < cn; i++)
   {
      int n0 = nl;
      FxPushLvl(lp, lt, lc, ls, lw, nl, cp[i], ct[i], FX_C_UP_T, STYLE_DOT);
      if(nl > n0) { lc[nl - 1] = cc[i]; ls[nl - 1] = cs[i]; }
   }
   // H1 EMA50 / EMA200 trend context
   double b50[], b200[];
   ArraySetAsSeries(b50, true);
   ArraySetAsSeries(b200, true);
   bool ok50 = (hSwEmaFast != INVALID_HANDLE && CopyBuffer(hSwEmaFast, 0, 0, 22, b50) >= 22);
   bool ok200 = (hSwEmaSlow != INVALID_HANDLE && CopyBuffer(hSwEmaSlow, 0, 0, 22, b200) >= 22);
   for(int s = 20; s >= 1; s--)
   {
      datetime a1 = iTime(_Symbol, PERIOD_H1, s + 1);
      datetime a2 = iTime(_Symbol, PERIOD_H1, s);
      if(ok50) FxPushSeg(st1, sp1, st2, sp2, sc, sw, ns, a1, b50[s + 1], a2, b50[s], FX_C_EMA50, 1);
      if(ok200) FxPushSeg(st1, sp1, st2, sp2, sc, sw, ns, a1, b200[s + 1], a2, b200[s], FX_C_EMA200, 1);
   }
   int bias = 0;
   if(g_swCtxOk && g_swEmaF1 > 0.0 && g_swEmaS1 > 0.0 && g_swEmaFH4 > 0.0 && g_swEmaSH4 > 0.0)
   {
      if(g_swEmaF1 > g_swEmaS1 && g_swEmaFH4 > g_swEmaSH4) bias = 1;
      else if(g_swEmaF1 < g_swEmaS1 && g_swEmaFH4 < g_swEmaSH4) bias = -1;
   }
   state = "BIAS " + FxArrowTxt(bias) + StringFormat(" · %d LEVELS · %d PEND", total, pend);
   clr = (pend > 0) ? FX_C_TP : ((bias > 0) ? FX_C_TP : (bias < 0 ? FX_C_SL : FX_C_FAINT));
   if(pend == 0 && bias == 0) clr = FX_C_FAINT;
}

void FxBuildDca(double &lp[], string &lt[], uint &lc[], int &ls[], int &lw[], int &nl,
                datetime &st1[], double &sp1[], datetime &st2[], double &sp2[], uint &sc[], int &sw[], int &ns,
                string &state, uint &clr)
{
   bool ut = (InpStrategy == QN_STRAT_UTBOT_DCA);
   // indicator lines
   if(ut)
   {
      int n = MathMin(36, g_dcUbHistN);
      for(int s = n; s >= 2; s--)
      {
         double p1 = g_dcUbHist[s], p2 = g_dcUbHist[s - 1];
         if(p1 <= 0.0 || p2 <= 0.0) continue;
         datetime a1 = iTime(_Symbol, g_dcSigTf, s);
         datetime a2 = iTime(_Symbol, g_dcSigTf, s - 1);
         uint col = (p2 >= p1) ? 0x2DD4A8 : FX_C_SL;
         FxPushSeg(st1, sp1, st2, sp2, sc, sw, ns, a1, p1, a2, p2, col, 1);
      }
   }
   else
   {
      double buf[];
      ArraySetAsSeries(buf, true);
      if(hDcEma20 != INVALID_HANDLE && CopyBuffer(hDcEma20, 0, 0, 26, buf) >= 26)
      {
         for(int s = 24; s >= 1; s--)
         {
            datetime a1 = iTime(_Symbol, g_dcSigTf, s + 1);
            datetime a2 = iTime(_Symbol, g_dcSigTf, s);
            FxPushSeg(st1, sp1, st2, sp2, sc, sw, ns, a1, buf[s + 1], a2, buf[s], FX_C_EMA, 1);
         }
      }
   }
   // basket levels + DCA ladder
   SDcaBasket b;
   QN_DcaScan(b);
   bool ctxOk = g_dcCtx.ready;
   double atr = g_dcCtx.atr;
   int maxL = QN_DcaMaxLayers();
   if(b.count > 0 && ctxOk && atr > 0.0)
   {
      double tp = (g_dcTargetsValid && g_dcTpTarget > 0.0) ? g_dcTpTarget : QN_DcaTpPrice(b.dir, b.avg, atr);
      double sl = (g_dcTargetsValid && g_dcSlTarget > 0.0) ? g_dcSlTarget : QN_DcaSlPrice(b.dir, b.worst, atr);
      int n0 = nl;
      FxPushLvl(lp, lt, lc, ls, lw, nl, b.avg, "AVG " + DoubleToString(b.avg, _Digits), FX_C_AVG, STYLE_SOLID);
      if(nl > n0) lc[nl - 1] = FX_C_AVG;
      n0 = nl;
      FxPushLvl(lp, lt, lc, ls, lw, nl, tp, "TP " + DoubleToString(tp, _Digits), FX_C_TP, STYLE_DASH);
      if(nl > n0) lc[nl - 1] = FX_C_TP;
      n0 = nl;
      FxPushLvl(lp, lt, lc, ls, lw, nl, sl, "SL " + DoubleToString(sl, _Digits), FX_C_SL, STYLE_DASH);
      if(nl > n0) lc[nl - 1] = FX_C_SL;
      for(int j = b.count; j < maxL; j++)
      {
         int k = j - b.count + 1;
         double lv = b.lastEntry - (double)b.dir * QN_DcaStepAtr() * atr * (double)k;
         n0 = nl;
         FxPushLvl(lp, lt, lc, ls, lw, nl, lv,
                   "ADD" + IntegerToString(k) + " " + DoubleToString(lv, _Digits), FX_C_ADD_T, STYLE_DOT);
         if(nl > n0) lc[nl - 1] = FX_C_ADD;
      }
   }
   // state text
   if(ut)
   {
      int ud = g_dcCtx.ubDir, bias = g_dcCtx.bias;
      if(!ctxOk) { state = "LOADING CONTEXT"; clr = FX_C_FAINT; return; }
      if(b.count > 0)
      {
         state = "UT " + FxArrowTxt(ud) + StringFormat(" · BASKET %d/%d", b.count, maxL);
         if(b.count < maxL && atr > 0.0)
         {
            double nxt = b.lastEntry - (double)b.dir * QN_DcaStepAtr() * atr;
            state += " · NEXT " + DoubleToString(nxt, _Digits);
         }
         clr = (b.dir > 0) ? FX_C_TP : FX_C_SL;
      }
      else
      {
         state = "UT " + FxArrowTxt(ud) + " · BIAS " + FxArrowTxt(bias) + " · WAIT NEXT BAR";
         clr = (ud > 0) ? FX_C_TP : (ud < 0 ? FX_C_SL : FX_C_FAINT);
      }
   }
   else
   {
      int bias = g_dcCtx.bias;
      if(!ctxOk) { state = "LOADING CONTEXT"; clr = FX_C_FAINT; return; }
      if(b.count > 0)
      {
         state = "BIAS " + FxArrowTxt(bias) + StringFormat(" · BASKET %d/%d", b.count, maxL);
         if(b.count < maxL && atr > 0.0)
         {
            double nxt = b.lastEntry - (double)b.dir * QN_DcaStepAtr() * atr;
            state += " · NEXT " + DoubleToString(nxt, _Digits);
         }
         clr = (b.dir > 0) ? FX_C_TP : FX_C_SL;
      }
      else
      {
         state = "BIAS " + FxArrowTxt(bias) + " · WAIT M15 PULLBACK";
         clr = (bias > 0) ? FX_C_TP : (bias < 0 ? FX_C_SL : FX_C_FAINT);
      }
   }
}

//--- Iron Stops overlay: open position bracket levels + last signal bracket + state chip
void FxBuildIron(double &lp[], string &lt[], uint &lc[], int &ls[], int &lw[], int &nl,
                 string &state, uint &clr)
{
   long magic = g_blMagic + IRON_MAGIC_OFF;
   int shown = 0, dir = 0;
   double lots0 = 0.0, entry0 = 0.0, sl0 = 0.0, tp0 = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0 && shown < 4; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != magic) continue;
      bool isBuy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      double op = PositionGetDouble(POSITION_PRICE_OPEN);
      double psl = PositionGetDouble(POSITION_SL);
      double ptp = PositionGetDouble(POSITION_TP);
      double vl = PositionGetDouble(POSITION_VOLUME);
      int n0;
      if(op > 0.0)
      {
         n0 = nl;
         FxPushLvl(lp, lt, lc, ls, lw, nl, op, (isBuy ? "BUY " : "SELL ") + DoubleToString(vl, 2),
                   isBuy ? FX_C_UP : FX_C_DN, STYLE_SOLID, 1);
         if(nl > n0) lc[nl - 1] = isBuy ? FX_C_UP : FX_C_DN;
      }
      if(psl > 0.0)
      {
         n0 = nl;
         FxPushLvl(lp, lt, lc, ls, lw, nl, psl, "SL " + DoubleToString(psl, _Digits), FX_C_SL, STYLE_DASH, 1);
         if(nl > n0) lc[nl - 1] = FX_C_SL;
      }
      if(ptp > 0.0)
      {
         n0 = nl;
         FxPushLvl(lp, lt, lc, ls, lw, nl, ptp, "TP " + DoubleToString(ptp, _Digits), FX_C_TP, STYLE_DASH, 1);
         if(nl > n0) lc[nl - 1] = FX_C_TP;
      }
      if(shown == 0) { dir = isBuy ? 1 : -1; lots0 = vl; entry0 = op; sl0 = psl; tp0 = ptp; }
      shown++;
   }
   // last signal bracket (dotted) while flat and recent
   if(shown == 0 && g_irSigBar > 0 && g_irSigSl > 0.0 && g_irSigTp > 0.0)
   {
      datetime tnow = TimeCurrent();
      if((long)(tnow - g_irSigBar) <= 12 * 3600)
      {
         int n0 = nl;
         FxPushLvl(lp, lt, lc, ls, lw, nl, g_irSigTp, "SIG TP " + DoubleToString(g_irSigTp, _Digits), FX_C_TP, STYLE_DOT, 1);
         if(nl > n0) lc[nl - 1] = FX_C_TP;
         n0 = nl;
         FxPushLvl(lp, lt, lc, ls, lw, nl, g_irSigSl, "SIG SL " + DoubleToString(g_irSigSl, _Digits), FX_C_SL, STYLE_DOT, 1);
         if(nl > n0) lc[nl - 1] = FX_C_SL;
      }
   }
   if(shown > 0)
   {
      double risk = MathAbs(entry0 - sl0);
      double rr = (risk > 0.0 && tp0 > 0.0) ? MathAbs(tp0 - entry0) / risk : 0.0;
      state = (dir > 0 ? "LONG " : "SHORT ") + DoubleToString(lots0, 2) + StringFormat(" · RR %.2f", rr);
      clr = (dir > 0) ? FX_C_TP : FX_C_SL;
   }
   else if(g_irEvalConsensus && g_irEvalSide != 0 && g_irEvalSlm > 0)
   {
      double rr = (double)g_irEvalTpm / (double)g_irEvalSlm;
      state = "SIGNAL " + FxArrowTxt(g_irEvalSide) + StringFormat(" · RR %.2f", rr);
      clr = (g_irEvalSide > 0) ? FX_C_TP : FX_C_SL;
   }
   else if(g_irNextStr != "")
   {
      state = "NEXT " + g_irNextStr + " · M15 MACD";
      clr = FX_C_MUTED;
   }
   else
   {
      state = g_irCtxReady ? "WAITING SCHEDULE" : "LOADING";
      clr = FX_C_FAINT;
   }
}

//--- v1.08 indicator-derived strategies overlay: open bracket + last signal bracket + state chip
void FxBuildPack(double &lp[], string &lt[], uint &lc[], int &ls[], int &lw[], int &nl,
                 string &state, uint &clr)
{
   long magic = 0;
   datetime sigBar = 0;
   double sigSl = 0.0, sigTp = 0.0;
   int evalSide = 0, trend = 0, sideShown = 0;
   string sigTag = "", trendLabel = "D1";
   bool ready = false;
   if(InpStrategy == QN_STRAT_DEMARK_TD)
   {
      magic = g_blMagic + DM_MAGIC_OFF;
      sigBar = g_dmSigBar; sigSl = g_dmSigSl; sigTp = g_dmSigTp;
      trend = g_dmTrend; trendLabel = "H4";
      if(g_dmEvalSide != 0) { evalSide = 1; sideShown = g_dmEvalSide; }
      sigTag = "TD13";
      ready = g_dmReady;
   }
   else if(InpStrategy == QN_STRAT_MM_SWEEP)
   {
      magic = g_blMagic + MM_MAGIC_OFF;
      sigBar = g_mmSigBar; sigSl = g_mmSigSl; sigTp = g_mmSigTp;
      trend = g_mmTrend; trendLabel = "H4/H1";
      if(g_mmEvalSide != 0) { evalSide = 1; sideShown = g_mmEvalSide; }
      sigTag = "SWEEP";
      ready = g_mmReady;
   }
   else if(InpStrategy == QN_STRAT_PIVOT_LEVELS)
   {
      magic = g_blMagic + PV_MAGIC_OFF;
      sigBar = g_pvSigBar; sigSl = g_pvSigSl; sigTp = g_pvSigTp;
      trend = g_pvTrend; trendLabel = "ALL TF";
      if(g_pvEvalSide != 0) { evalSide = 1; sideShown = g_pvEvalSide; }
      sigTag = (g_pvEvalName != "") ? g_pvEvalName : "LEVEL";
      ready = g_pvReady;
   }
   else if(InpStrategy == QN_STRAT_MR_PULLBACK)
   {
      magic = g_blMagic + MR_MAGIC_OFF;
      sigBar = g_mrSigBar; sigSl = g_mrSigSl; sigTp = g_mrSigTp;
      trend = g_mrTrend; trendLabel = "H4";
      if(g_mrEvalSide != 0) { evalSide = 1; sideShown = g_mrEvalSide; }
      sigTag = "PULLBACK";
      ready = g_mrReady;
   }
   else if(InpStrategy == QN_STRAT_ORB)
   {
      magic = g_blMagic + ORB_MAGIC_OFF;
      sigBar = g_orbSigBar; sigSl = g_orbSigSl; sigTp = g_orbSigTp;
      trend = g_orbTrend; trendLabel = "H4";
      if(g_orbEvalSide != 0) { evalSide = 1; sideShown = g_orbEvalSide; }
      sigTag = "ORB";
      ready = g_orbReady;
   }
   int shown = 0, dir = 0;
   double lots0 = 0.0, entry0 = 0.0, sl0 = 0.0, tp0 = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0 && shown < 4; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != magic) continue;
      bool isBuy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      double op = PositionGetDouble(POSITION_PRICE_OPEN);
      double psl = PositionGetDouble(POSITION_SL);
      double ptp = PositionGetDouble(POSITION_TP);
      double vl = PositionGetDouble(POSITION_VOLUME);
      int n0;
      if(op > 0.0)
      {
         n0 = nl;
         FxPushLvl(lp, lt, lc, ls, lw, nl, op, (isBuy ? "BUY " : "SELL ") + DoubleToString(vl, 2),
                   isBuy ? FX_C_UP : FX_C_DN, STYLE_SOLID, 1);
         if(nl > n0) lc[nl - 1] = isBuy ? FX_C_UP : FX_C_DN;
      }
      if(psl > 0.0)
      {
         n0 = nl;
         FxPushLvl(lp, lt, lc, ls, lw, nl, psl, "SL " + DoubleToString(psl, _Digits), FX_C_SL, STYLE_DASH, 1);
         if(nl > n0) lc[nl - 1] = FX_C_SL;
      }
      if(ptp > 0.0)
      {
         n0 = nl;
         FxPushLvl(lp, lt, lc, ls, lw, nl, ptp, "TP " + DoubleToString(ptp, _Digits), FX_C_TP, STYLE_DASH, 1);
         if(nl > n0) lc[nl - 1] = FX_C_TP;
      }
      if(shown == 0) { dir = isBuy ? 1 : -1; lots0 = vl; entry0 = op; sl0 = psl; tp0 = ptp; }
      shown++;
   }
   if(shown == 0 && sigBar > 0 && sigSl > 0.0 && sigTp > 0.0)
   {
      datetime tnow = TimeCurrent();
      if((long)(tnow - sigBar) <= 12 * 3600)
      {
         int n0 = nl;
         FxPushLvl(lp, lt, lc, ls, lw, nl, sigTp, "SIG TP " + DoubleToString(sigTp, _Digits), FX_C_TP, STYLE_DOT, 1);
         if(nl > n0) lc[nl - 1] = FX_C_TP;
         n0 = nl;
         FxPushLvl(lp, lt, lc, ls, lw, nl, sigSl, "SIG SL " + DoubleToString(sigSl, _Digits), FX_C_SL, STYLE_DOT, 1);
         if(nl > n0) lc[nl - 1] = FX_C_SL;
      }
   }
   if(shown > 0)
   {
      double risk = MathAbs(entry0 - sl0);
      double rr = (risk > 0.0 && tp0 > 0.0) ? MathAbs(tp0 - entry0) / risk : 0.0;
      string tail = (tp0 <= 0.0) ? " · TRAIL" : StringFormat(" · RR %.2f", rr);
      state = (dir > 0 ? "LONG " : "SHORT ") + DoubleToString(lots0, 2) + tail;
      clr = (dir > 0) ? FX_C_TP : FX_C_SL;
   }
   else if(evalSide && sideShown != 0)
   {
      state = "SIGNAL " + FxArrowTxt(sideShown) + " · " + sigTag;
      clr = (sideShown > 0) ? FX_C_TP : FX_C_SL;
   }
   else
   {
      string tv = (trend > 0) ? "UP" : (trend < 0 ? "DN" : "—");
      state = ready ? ("SCAN H1 · " + trendLabel + " " + tv) : "LOADING";
      clr = FX_C_MUTED;
   }
}

//--- generic open-order / open-position levels (replaces built-in trade levels)
void FxAddTradeLevels(double &lp[], string &lt[], uint &lc[], int &ls[], int &lw[], int &nl, bool skipPositions)
{
   // Visual tester keeps its own trade-level overlay even when the chart property
   // is off; skip our copy there to avoid duplicate lines (live uses ours).
   if(MQLInfoInteger(MQL_TESTER)) return;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      long mg = OrderGetInteger(ORDER_MAGIC);
      if(mg < g_blMagic || mg > g_blMagic + 80) continue;
      ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if(ot != ORDER_TYPE_BUY_STOP && ot != ORDER_TYPE_BUY_LIMIT &&
         ot != ORDER_TYPE_SELL_STOP && ot != ORDER_TYPE_SELL_LIMIT) continue;
      double p = OrderGetDouble(ORDER_PRICE_OPEN);
      if(p <= 0.0) continue;
      bool isBuy = (ot == ORDER_TYPE_BUY_STOP || ot == ORDER_TYPE_BUY_LIMIT);
      string tag = (ot == ORDER_TYPE_BUY_STOP) ? "BUY STOP" :
                   (ot == ORDER_TYPE_BUY_LIMIT) ? "BUY LIMIT" :
                   (ot == ORDER_TYPE_SELL_STOP) ? "SELL STOP" : "SELL LIMIT";
      double lots = OrderGetDouble(ORDER_VOLUME_CURRENT);
      int n0 = nl;
      FxPushLvl(lp, lt, lc, ls, lw, nl, p, tag + " " + DoubleToString(lots, 2),
                isBuy ? FX_C_UP : FX_C_DN, STYLE_SOLID, 1);
      if(nl > n0) lc[nl - 1] = isBuy ? FX_C_UP : FX_C_DN;
   }
   if(skipPositions) return;
   int shown = 0;
   for(int i = PositionsTotal() - 1; i >= 0 && shown < 8; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      long mg = PositionGetInteger(POSITION_MAGIC);
      if(mg < g_blMagic || mg > g_blMagic + 80) continue;
      bool isBuy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      double op = PositionGetDouble(POSITION_PRICE_OPEN);
      double sl = PositionGetDouble(POSITION_SL);
      double tp = PositionGetDouble(POSITION_TP);
      double lots = PositionGetDouble(POSITION_VOLUME);
      int n0;
      if(op > 0.0)
      {
         n0 = nl;
         FxPushLvl(lp, lt, lc, ls, lw, nl, op, (isBuy ? "BUY " : "SELL ") + DoubleToString(lots, 2),
                   isBuy ? FX_C_UP : FX_C_DN, STYLE_SOLID, 1);
         if(nl > n0) lc[nl - 1] = isBuy ? FX_C_UP : FX_C_DN;
      }
      if(sl > 0.0)
      {
         n0 = nl;
         FxPushLvl(lp, lt, lc, ls, lw, nl, sl, "SL " + DoubleToString(sl, _Digits), FX_C_SL, STYLE_DASH, 1);
         if(nl > n0) lc[nl - 1] = FX_C_SL;
      }
      if(tp > 0.0)
      {
         n0 = nl;
         FxPushLvl(lp, lt, lc, ls, lw, nl, tp, "TP " + DoubleToString(tp, _Digits), FX_C_TP, STYLE_DASH, 1);
         if(nl > n0) lc[nl - 1] = FX_C_TP;
      }
      shown++;
   }
}

//--- public API ------------------------------------------------------
void QN_FxInit(bool enabled)
{
   g_fxActive = enabled && (!MQLInfoInteger(MQL_TESTER) || MQLInfoInteger(MQL_VISUAL_MODE));
   g_fxEvHead = 0; g_fxEvCount = 0; g_fxEvDirty = true; g_fxChartDirty = false;
   g_fxLastUs = 0; g_fxArrowUsed = 0; g_fxLvlUsed = 0; g_fxSegUsed = 0;
   g_fxSigPrev = 0; g_fxEvVer = 1;
   g_fxChipKey = ""; g_fxChipDrawW = 0;
   for(int i = 0; i < FX_MAX_ARROWS; i++) g_fxArrDir[i] = 0;
}

void QN_FxDeinit()
{
   if(g_fxChipReady)
   {
      g_fxChip.Destroy();
      g_fxChipReady = false;
   }
   int total = ObjectsTotal(0, -1, -1);
   for(int i = total - 1; i >= 0; i--)
   {
      string nm = ObjectName(0, i, -1, -1);
      if(StringFind(nm, FX_PFX) == 0) ObjectDelete(0, nm);
   }
   g_fxArrowUsed = 0; g_fxLvlUsed = 0; g_fxSegUsed = 0;
   g_fxActive = false;
   g_fxChartDirty = false;
}

// Returns true iff any chart object or chip was updated (caller issues single ChartRedraw).
bool QN_FxRefresh(bool force = false)
{
   if(!g_fxActive) return false;
   ulong nowUs = GetMicrosecondCount();
   if(!force && g_fxLastUs != 0 && (nowUs - g_fxLastUs) < FX_MIN_GAP_US) return false;
   g_fxLastUs = nowUs;
   g_fxChartDirty = false;

   //--- build desired overlay for the active strategy (fixed-size buffers: 0 reallocs)
   double lp[FX_MAX_LEVELS]; string lt[FX_MAX_LEVELS]; uint lc[FX_MAX_LEVELS];
   int ls[FX_MAX_LEVELS], lw[FX_MAX_LEVELS]; int nl = 0;
   datetime st1[FX_MAX_SEGS], st2[FX_MAX_SEGS]; double sp1[FX_MAX_SEGS], sp2[FX_MAX_SEGS];
   uint sc[FX_MAX_SEGS]; int sw[FX_MAX_SEGS]; int ns = 0;
   string state = ""; uint clr = FX_C_MUTED;
   switch(InpStrategy)
   {
      case QN_STRAT_H1_PIVOT_SCALPER: FxBuildHoggy(lp, lt, lc, ls, lw, nl, state, clr); break;
      case QN_STRAT_TRIPLE_PIVOT:     FxBuildUbs(lp, lt, lc, ls, lw, nl, state, clr); break;
      case QN_STRAT_BREAKOUT_MATRIX:
      case QN_STRAT_BREAKOUT_DUO:     FxBuildCore(lp, lt, lc, ls, lw, nl, state, clr); break;
      case QN_STRAT_TREND_PULLBACK:   FxBuildTrend(lp, lt, lc, ls, lw, nl, st1, sp1, st2, sp2, sc, sw, ns, state, clr); break;
      case QN_STRAT_PIVOT_SWING:      FxBuildSwing(lp, lt, lc, ls, lw, nl, st1, sp1, st2, sp2, sc, sw, ns, state, clr); break;
      case QN_STRAT_TREND_DCA:
      case QN_STRAT_UTBOT_DCA:        FxBuildDca(lp, lt, lc, ls, lw, nl, st1, sp1, st2, sp2, sc, sw, ns, state, clr); break;
      case QN_STRAT_IRON_STOPS:       FxBuildIron(lp, lt, lc, ls, lw, nl, state, clr); break;
      case QN_STRAT_DEMARK_TD:
      case QN_STRAT_MM_SWEEP:
      case QN_STRAT_PIVOT_LEVELS:
      case QN_STRAT_MR_PULLBACK:
      case QN_STRAT_ORB:
      case QN_STRAT_COMBO:            FxBuildPack(lp, lt, lc, ls, lw, nl, state, clr); break;
   }
   bool dcaMode = (InpStrategy == QN_STRAT_TREND_DCA || InpStrategy == QN_STRAT_UTBOT_DCA);
   FxAddTradeLevels(lp, lt, lc, ls, lw, nl, dcaMode);

   int cw = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
   int ch = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS);
   datetime t0 = iTime(_Symbol, PERIOD_CURRENT, 0);
   if(t0 <= 0) t0 = TimeCurrent();

   // Collapse duplicate / visually coincident levels (one line + one label,
   // highest-priority type wins). Tolerance is ~2.5 chart pixels so lines that
   // would overlap on screen never stack on top of each other.
   double pMinCh = ChartGetDouble(0, CHART_PRICE_MIN);
   double pMaxCh = ChartGetDouble(0, CHART_PRICE_MAX);
   double mergeTol = 5.0 * _Point;
   if(ch > 60 && pMaxCh > pMinCh)
   {
      double pxTol = 2.5 * (pMaxCh - pMinCh) / (double)ch;
      if(pxTol > mergeTol) mergeTol = pxTol;
   }
   FxMergeLevels(lp, lt, lc, ls, lw, nl, mergeTol);

   //--- skip all terminal calls when nothing visible changed (performance first)
   uint sig = 2166136261;
   sig = FxHash(sig, (uint)InpStrategy);
   sig = FxHash(sig, (uint)cw); sig = FxHash(sig, (uint)ch);
   sig = FxHash(sig, (uint)g_qnHudRight); sig = FxHash(sig, (uint)g_qnHudTop);
   sig = FxHash(sig, (uint)t0);
   sig = FxHash(sig, (uint)ChartGetInteger(0, CHART_FIRST_VISIBLE_BAR));
   sig = FxHash(sig, (uint)ChartGetInteger(0, CHART_SCALE));
   sig = FxHash(sig, (uint)(long)(pMinCh * 100.0));
   sig = FxHash(sig, (uint)(long)(pMaxCh * 100.0));
   sig = FxHash(sig, g_fxEvVer);
   sig = FxHash(sig, (uint)nl);
   for(int i = 0; i < nl; i++)
   {
      sig = FxHash(sig, (uint)(long)(lp[i] * 100.0));
      sig = FxHash(sig, lc[i]); sig = FxHash(sig, (uint)ls[i]); sig = FxHash(sig, (uint)lw[i]);
      int llen = StringLen(lt[i]);
      sig = FxHash(sig, (uint)llen);
      for(int ci = 0; ci < llen; ci++) sig = FxHash(sig, (uint)StringGetCharacter(lt[i], ci));
   }
   sig = FxHash(sig, (uint)ns);
   for(int i = 0; i < ns; i++)
   {
      sig = FxHash(sig, (uint)(long)(sp1[i] * 100.0));
      sig = FxHash(sig, (uint)(long)(sp2[i] * 100.0));
      sig = FxHash(sig, (uint)st1[i]); sig = FxHash(sig, (uint)st2[i]);
      sig = FxHash(sig, sc[i]);
   }
   sig = FxHash(sig, (uint)StringLen(state)); sig = FxHash(sig, clr);
   for(int i = 0; i < StringLen(state); i++) sig = FxHash(sig, (uint)StringGetCharacter(state, i));
   if(!force && sig == g_fxSigPrev) return false;
   g_fxSigPrev = sig;

   //--- apply horizontal levels + right-edge tags
   for(int i = 0; i < nl; i++)
   {
      string nm = FX_PFX + "L_" + IntegerToString(i);
      FxEnsureHLine(nm, lp[i], lc[i], ls[i], lw[i]);
   }
   for(int i = nl; i < g_fxLvlUsed; i++)
   {
      FxDeleteIf(FX_PFX + "L_" + IntegerToString(i));
      FxDeleteIf(FX_PFX + "T_" + IntegerToString(i));
      FxDeleteIf(FX_PFX + "B_" + IntegerToString(i));
   }
   int lastY[FX_MAX_LEVELS];
   int placed = 0;
   for(int i = 0; i < nl; i++)
   {
      string ln = FX_PFX + "T_" + IntegerToString(i);
      string bn = FX_PFX + "B_" + IntegerToString(i);
      int tx0 = 0, ty0 = 0;
      bool ok = (cw > 200 && ch > 150 && ChartTimePriceToXY(0, 0, t0, lp[i], tx0, ty0));
      TextSetFont("Segoe UI Semibold", 7, FW_SEMIBOLD);
      uint tw = 0, th = 0;
      TextGetSize(lt[i], tw, th);
      int lh = (int)th;
      if(lh < 9) lh = 9;
      // labels sit ABOVE their line with a clear gap (smaller 7pt text);
      // fall back below only when the line is too close to the top edge.
      int yGap = 5;
      int ydist = ty0 - lh - yGap;
      if(ydist < 6) ydist = ty0 + yGap;
      bool show = ok && ydist > 4 && (ydist + lh) < (ch - 28);
      if(show)
      {
         for(int j = 0; j < placed; j++)
            if(MathAbs(lastY[j] - ydist) < (lh + 3)) { show = false; break; }
      }
      if(show)
      {
         int xdist = 78 + (int)tw;
         FxEnsureLabel(ln, lt[i], lc[i], xdist, ydist);
         // subtle chip behind the text masks any neighboring line so the
         // label is never struck through when several levels are close
         FxEnsureLabelBg(bn, cw - 80 - (int)tw, ydist - 2, (int)tw + 4, (int)th + 3, true);
         lastY[placed++] = ydist;
      }
      else
      {
         FxEnsureLabel(ln, "", lc[i], 80, -100);
         FxEnsureLabelBg(bn, 0, 0, 1, 1, false);
      }
   }
   g_fxLvlUsed = nl;

   //--- apply line segments
   for(int i = 0; i < ns; i++)
   {
      string nm = FX_PFX + "S_" + IntegerToString(i);
      FxEnsureSeg(nm, st1[i], sp1[i], st2[i], sp2[i], sc[i], sw[i]);
   }
   for(int i = ns; i < g_fxSegUsed; i++)
      FxDeleteIf(FX_PFX + "S_" + IntegerToString(i));
   g_fxSegUsed = ns;

   //--- apply entry arrows (ring buffer, latest FX_MAX_ARROWS)
   // Visual tester already draws its own deal markers; live uses ours.
   int showN = MQLInfoInteger(MQL_TESTER) ? 0 : MathMin(g_fxEvCount, FX_MAX_ARROWS);
   for(int j = 0; j < showN; j++)
   {
      int idx = (g_fxEvHead + g_fxEvCount - showN + j) % FX_MAX_EVENTS;
      string nm = FX_PFX + "A_" + IntegerToString(j);
      FxEvent ev = g_fxEv[idx];
      double price = ev.price + ((ev.dir > 0) ? -35.0 : 35.0) * _Point;
      if(ObjectFind(0, nm) < 0)
      {
         ObjectCreate(0, nm, OBJ_ARROW, 0, ev.t, price);
         ObjectSetInteger(0, nm, OBJPROP_BACK, true);
         ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
         ObjectSetInteger(0, nm, OBJPROP_ZORDER, 50);
         ObjectSetString(0, nm, OBJPROP_TOOLTIP, "\n");
         g_fxArrDir[j] = 0;
      }
      if(g_fxArrDir[j] != ev.dir)
      {
         ObjectSetInteger(0, nm, OBJPROP_ARROWCODE, (ev.dir > 0) ? 233 : 234);
         ObjectSetInteger(0, nm, OBJPROP_COLOR, FxCol((ev.dir > 0) ? FX_C_UP_T : FX_C_DN_T));
         ObjectSetInteger(0, nm, OBJPROP_WIDTH, 1);
         g_fxArrDir[j] = ev.dir;
      }
      ObjectMove(0, nm, 0, ev.t, price);
   }
   for(int j = showN; j < g_fxArrowUsed; j++)
      FxDeleteIf(FX_PFX + "A_" + IntegerToString(j));
   g_fxArrowUsed = showN;
   g_fxEvDirty = false;

   //--- signal strip (place after draw so a freshly created canvas is positioned too)
   string strat = FxStratName();
   string key = strat + "|" + state + "|" + IntegerToString((int)clr);
   if(key != g_fxChipKey) FxDrawChip(strat, state, clr);
   FxPlaceChip();
   return true;
}

#endif
