//+------------------------------------------------------------------+
//| SignalFx.mqh — Quantum Neon on-chart signal overlay v1.05        |
//| Lightweight native-object layer (no per-tick canvas repaint):    |
//|  - entry arrows from real deals (magic range)                    |
//|  - strategy signal levels (pivots, breakouts, risk cap status)   |
//|  - indicator segments (EMA20)                                    |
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
struct FxHLineCache { bool valid; double price; uint rgb; int style; int width; };
struct FxLabelCache { bool valid; string text; uint rgb; int xdist; int ydist; };
struct FxBgCache    { bool valid; bool visible; int left; int top; int w; int h; };
struct FxSegCache   { bool valid; datetime a1; double v1; datetime a2; double v2; uint rgb; int width; };
struct FxArrCache   { bool valid; datetime t; double price; int dir; };

FxEvent      g_fxEv[FX_MAX_EVENTS];
FxHLineCache g_fxLCache[FX_MAX_LEVELS];
FxLabelCache g_fxTCache[FX_MAX_LEVELS];
FxBgCache    g_fxBCache[FX_MAX_LEVELS];
FxSegCache   g_fxSCache[FX_MAX_SEGS];
FxArrCache   g_fxACache[FX_MAX_ARROWS];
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
   if(!BL_IsOwnMagic(HistoryDealGetInteger(deal, DEAL_MAGIC))) return;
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

//--- object helpers (slot-cached dirty-flag diffing: only call ObjectSet* when property changes)
void FxEnsureHLine(int idx, string name, double price, uint rgb, int style, int width)
{
   bool created = false;
   if(ObjectFind(0, name) < 0)
   {
      ObjectCreate(0, name, OBJ_HLINE, 0, 0, price);
      ObjectSetInteger(0, name, OBJPROP_BACK, true);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, name, OBJPROP_ZORDER, 40);
      ObjectSetString(0, name, OBJPROP_TOOLTIP, "\n");
      created = true;
   }
   bool useCache = (idx >= 0 && idx < FX_MAX_LEVELS);
   if(created || !useCache || !g_fxLCache[idx].valid || MathAbs(g_fxLCache[idx].price - price) > 1e-9)
      ObjectSetDouble(0, name, OBJPROP_PRICE, 0, price);
   if(created || !useCache || !g_fxLCache[idx].valid || g_fxLCache[idx].rgb != rgb)
      ObjectSetInteger(0, name, OBJPROP_COLOR, FxCol(rgb));
   if(created || !useCache || !g_fxLCache[idx].valid || g_fxLCache[idx].style != style)
      ObjectSetInteger(0, name, OBJPROP_STYLE, style);
   if(created || !useCache || !g_fxLCache[idx].valid || g_fxLCache[idx].width != width)
      ObjectSetInteger(0, name, OBJPROP_WIDTH, width);
   if(useCache)
   {
      g_fxLCache[idx].valid = true; g_fxLCache[idx].price = price;
      g_fxLCache[idx].rgb = rgb; g_fxLCache[idx].style = style; g_fxLCache[idx].width = width;
   }
}

void FxEnsureLabel(int idx, string name, string text, uint rgb, int xdist, int ydist)
{
   bool created = false;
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
      created = true;
   }
   bool useCache = (idx >= 0 && idx < FX_MAX_LEVELS);
   if(created || !useCache || !g_fxTCache[idx].valid || g_fxTCache[idx].text != text)
      ObjectSetString(0, name, OBJPROP_TEXT, text);
   if(created || !useCache || !g_fxTCache[idx].valid || g_fxTCache[idx].rgb != rgb)
      ObjectSetInteger(0, name, OBJPROP_COLOR, FxCol(rgb));
   if(created || !useCache || !g_fxTCache[idx].valid || g_fxTCache[idx].xdist != xdist)
      ObjectSetInteger(0, name, OBJPROP_XDISTANCE, xdist);
   if(created || !useCache || !g_fxTCache[idx].valid || g_fxTCache[idx].ydist != ydist)
      ObjectSetInteger(0, name, OBJPROP_YDISTANCE, ydist);
   if(useCache)
   {
      g_fxTCache[idx].valid = true; g_fxTCache[idx].text = text;
      g_fxTCache[idx].rgb = rgb; g_fxTCache[idx].xdist = xdist; g_fxTCache[idx].ydist = ydist;
   }
}

void FxEnsureLabelBg(int idx, string name, int left, int top, int w, int h, bool visible)
{
   bool useCache = (idx >= 0 && idx < FX_MAX_LEVELS);
   if(!visible)
   {
      if(useCache && g_fxBCache[idx].valid && !g_fxBCache[idx].visible) return;
      if(ObjectFind(0, name) >= 0)
      {
         ObjectSetInteger(0, name, OBJPROP_XDISTANCE, -1000);
         ObjectSetInteger(0, name, OBJPROP_YDISTANCE, -1000);
         ObjectSetInteger(0, name, OBJPROP_XSIZE, 1);
         ObjectSetInteger(0, name, OBJPROP_YSIZE, 1);
      }
      if(useCache) { g_fxBCache[idx].valid = true; g_fxBCache[idx].visible = false; }
      return;
   }
   bool created = false;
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
      created = true;
   }
   if(created || !useCache || !g_fxBCache[idx].valid || !g_fxBCache[idx].visible || g_fxBCache[idx].left != left)
      ObjectSetInteger(0, name, OBJPROP_XDISTANCE, left);
   if(created || !useCache || !g_fxBCache[idx].valid || !g_fxBCache[idx].visible || g_fxBCache[idx].top != top)
      ObjectSetInteger(0, name, OBJPROP_YDISTANCE, top);
   if(created || !useCache || !g_fxBCache[idx].valid || !g_fxBCache[idx].visible || g_fxBCache[idx].w != w)
      ObjectSetInteger(0, name, OBJPROP_XSIZE, w);
   if(created || !useCache || !g_fxBCache[idx].valid || !g_fxBCache[idx].visible || g_fxBCache[idx].h != h)
      ObjectSetInteger(0, name, OBJPROP_YSIZE, h);
   if(useCache)
   {
      g_fxBCache[idx].valid = true; g_fxBCache[idx].visible = true;
      g_fxBCache[idx].left = left; g_fxBCache[idx].top = top; g_fxBCache[idx].w = w; g_fxBCache[idx].h = h;
   }
}

void FxEnsureSeg(int idx, string name, datetime a1, double v1, datetime a2, double v2, uint rgb, int width)
{
   bool created = false;
   if(ObjectFind(0, name) < 0)
   {
      ObjectCreate(0, name, OBJ_TREND, 0, a1, v1, a2, v2);
      ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, false);
      ObjectSetInteger(0, name, OBJPROP_BACK, true);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, name, OBJPROP_ZORDER, 30);
      ObjectSetInteger(0, name, OBJPROP_STYLE, STYLE_SOLID);
      ObjectSetString(0, name, OBJPROP_TOOLTIP, "\n");
      created = true;
   }
   bool useCache = (idx >= 0 && idx < FX_MAX_SEGS);
   if(created || !useCache || !g_fxSCache[idx].valid || g_fxSCache[idx].a1 != a1 || MathAbs(g_fxSCache[idx].v1 - v1) > 1e-9)
      ObjectMove(0, name, 0, a1, v1);
   if(created || !useCache || !g_fxSCache[idx].valid || g_fxSCache[idx].a2 != a2 || MathAbs(g_fxSCache[idx].v2 - v2) > 1e-9)
      ObjectMove(0, name, 1, a2, v2);
   if(created || !useCache || !g_fxSCache[idx].valid || g_fxSCache[idx].rgb != rgb)
      ObjectSetInteger(0, name, OBJPROP_COLOR, FxCol(rgb));
   if(created || !useCache || !g_fxSCache[idx].valid || g_fxSCache[idx].width != width)
      ObjectSetInteger(0, name, OBJPROP_WIDTH, width);
   if(useCache)
   {
      g_fxSCache[idx].valid = true; g_fxSCache[idx].a1 = a1; g_fxSCache[idx].v1 = v1;
      g_fxSCache[idx].a2 = a2; g_fxSCache[idx].v2 = v2; g_fxSCache[idx].rgb = rgb; g_fxSCache[idx].width = width;
   }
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
      // Group 1 — [HYBRID] High-WR + High-RR (0, default)
      case QN_STRAT_APEX_HYBRID:         return "Apex Hybrid";
      // Group 2 — [FLAGSHIP] Intraday High-WR (1..6)
      case QN_STRAT_FLAGSHIP_PENTA:      return "Flagship Penta";
      case QN_STRAT_FLAGSHIP_TRIO:       return "Flagship Trio";
      case QN_STRAT_COMBO_SAFE:          return "ComboSafe Clean";
      case QN_STRAT_HIWR_V2:             return "HiWR v2";
      case QN_STRAT_REAPER_SAFE:         return "Reaper Safe";
      case QN_STRAT_TITAN_H1:            return "Titan H1 Breakout";
      // Group 3 — [SNIPER] High-R:R Convex (7..8)
      case QN_STRAT_SNIPER_CONVEX_PENTA: return "Sniper Convex Penta";
      case QN_STRAT_SNIPER_CONVEX_TRIO:  return "Sniper Convex Trio";
      // Group 4 — [ATR-ADAPT] Volatility-Adaptive (9..10)
      case QN_STRAT_UBS_STRICT:          return "UBS-ATR Strict";
      case QN_STRAT_UBS_ACTIVE:          return "UBS-ATR Active";
      // Group 5 — [SWING / MULTI] Long-Hold & Multi-Asset (11..15)
      case QN_STRAT_IRON_STOPS:          return "Iron Stops";
      case QN_STRAT_TREND_PULLBACK:      return "Trend Pullback ATR";
      case QN_STRAT_IDX_MR_RSI2:         return "US Index D1 RSI(2) MR";
      case QN_STRAT_CRYPTO_H4_CTA:       return "Crypto H4 Donchian CTA";
      case QN_STRAT_GLOBAL_D1_CTA:       return "Global D1 Donchian CTA";
      // Group 6 — [LEGACY / SCALP!] Legacy & Ultra-Short Scalping (16..19)
      case QN_STRAT_BREAKOUT_DUO:        return "Breakout Duo";
      case QN_STRAT_BREAKOUT_MATRIX:     return "Breakout Matrix";
      case QN_STRAT_H1_PIVOT_SCALPER:    return "H1 Pivot Scalper";
      case QN_STRAT_TRIPLE_PIVOT:        return "Triple Pivot Scalper";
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

//--- Reaper Safe overlay: active multi-pivot H1 pendings + open count
void FxBuildReaper(double &lp[], string &lt[], uint &lc[], int &ls[], int &lw[], int &nl,
                   string &state, uint &clr)
{
   long mLo = g_blMagic + REAPER_MAGIC_OFF;
   long mHi = mLo + REAPER_SUBS - 1;
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double cdist[8], cp[8]; string ct[8]; uint cc[8]; int cn = 0;
   int pend = 0, openCnt = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong otk = OrderGetTicket(i);
      if(otk == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      long mg = OrderGetInteger(ORDER_MAGIC);
      if(mg < mLo || mg > mHi) continue;
      ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if(ot != ORDER_TYPE_BUY_STOP && ot != ORDER_TYPE_SELL_STOP) continue;
      pend++;
      double price = OrderGetDouble(ORDER_PRICE_OPEN);
      if(price <= 0.0) continue;
      bool isBuy = (ot == ORDER_TYPE_BUY_STOP);
      double d = MathAbs(price - bid);
      int pos = -1;
      for(int j = 0; j < cn; j++) if(d < cdist[j]) { pos = j; break; }
      if(pos < 0 && cn < 8) pos = cn;
      if(pos < 0) continue;
      if(cn < 8) cn++;
      for(int j = cn - 1; j > pos; j--)
      { cdist[j] = cdist[j - 1]; cp[j] = cp[j - 1]; ct[j] = ct[j - 1]; cc[j] = cc[j - 1]; }
      cdist[pos] = d; cp[pos] = price;
      ct[pos] = (isBuy ? "▲ RP " : "▼ RP ") + DoubleToString(price, _Digits);
      cc[pos] = isBuy ? FX_C_UP : FX_C_DN;
   }
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ptk = PositionGetTicket(i);
      if(ptk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      long mg = PositionGetInteger(POSITION_MAGIC);
      if(mg >= mLo && mg <= mHi) openCnt++;
   }
   for(int i = 0; i < cn; i++)
      FxPushLvl(lp, lt, lc, ls, lw, nl, cp[i], ct[i], cc[i], STYLE_SOLID);
   if(openCnt > 0)      { state = StringFormat("%d OPEN · %d PENDING", openCnt, pend); clr = FX_C_TP; }
   else if(pend > 0)    { state = StringFormat("%d PIVOT PENDINGS", pend); clr = FX_C_EMA; }
   else                 { state = g_rpReady ? "SCANNING H1 PIVOTS" : "SYNCING M1 HISTORY"; clr = FX_C_FAINT; }
}

//--- Titan H1 Breakout overlay: closest uncrossed H1 pivots + status
void FxBuildTitan(double &lp[], string &lt[], uint &lc[], int &ls[], int &lw[], int &nl,
                  string &state, uint &clr)
{
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double cdist[6], cp[6]; string ct[6]; uint cc[6]; int cn = 0;
   int activeLvls = 0;
   for(int k = 0; k < TITAN_SLOTS; k++)
   {
      if(!g_titUsed[k] || g_titLvl[k] <= 0.0) continue;
      activeLvls++;
      double d = MathAbs(g_titLvl[k] - bid);
      int pos = -1;
      for(int j = 0; j < cn; j++) if(d < cdist[j]) { pos = j; break; }
      if(pos < 0 && cn < 6) pos = cn;
      if(pos < 0) continue;
      if(cn < 6) cn++;
      for(int j = cn - 1; j > pos; j--)
      { cdist[j] = cdist[j - 1]; cp[j] = cp[j - 1]; ct[j] = ct[j - 1]; cc[j] = cc[j - 1]; }
      cdist[pos] = d; cp[pos] = g_titLvl[k];
      ct[pos] = (g_titDir[k] > 0 ? "▲ TIT " : "▼ TIT ") + DoubleToString(g_titLvl[k], _Digits);
      cc[pos] = (g_titDir[k] > 0) ? FX_C_UP_T : FX_C_DN_T;
   }
   for(int i = 0; i < cn; i++)
      FxPushLvl(lp, lt, lc, ls, lw, nl, cp[i], ct[i], cc[i], STYLE_DOT);
   int openCnt = QN_SuPosCount(g_blMagic + TITAN_MAGIC_OFF);
   if(openCnt > 0)        { state = StringFormat("IN TRADE · %d PIVOTS", activeLvls); clr = FX_C_TP; }
   else if(activeLvls > 0){ state = StringFormat("%d H1 PIVOTS ARMED", activeLvls); clr = FX_C_EMA; }
   else                   { state = "SCANNING H1 PIVOTS"; clr = FX_C_FAINT; }
}

//--- UBS-ATR Strict / Active overlay: active pendings + daily vol regime
void FxBuildUbsAtr(double &lp[], string &lt[], uint &lc[], int &ls[], int &lw[], int &nl,
                   string &state, uint &clr)
{
   int pend = 0;
   for(int slot = 0; slot < 6; slot++)
   {
      if(g_ubsaPend[slot] == 0 || g_ubsaPendPrice[slot] <= 0.0) continue;
      bool isBuy = ((slot & 1) == 0);
      string txt = (isBuy ? "▲ " : "▼ ") + DoubleToString(g_ubsaPendPrice[slot], _Digits);
      FxPushLvl(lp, lt, lc, ls, lw, nl, g_ubsaPendPrice[slot], txt, isBuy ? FX_C_UP : FX_C_DN, STYLE_SOLID);
      pend++;
   }
   bool highVol = (g_ubsaCtxOk && g_ubsaCtxAtr > 0.0 && g_ubsaCtxMed > 0.0 && g_ubsaCtxAtr >= g_ubsaCtxMed - 1e-12);
   string reg = !g_ubsaCtxOk ? "SYNCING D1" : (highVol ? "HIGH VOL 1.0x" : (g_ubsaActiveMode ? "SOFT250 0.4x" : "VOL PAUSED"));
   state = (pend > 0) ? StringFormat("%s · %d PEND", reg, pend) : reg;
   clr = !g_ubsaCtxOk ? FX_C_FAINT : (highVol ? FX_C_TP : (g_ubsaActiveMode ? FX_C_EMA : FX_C_MUTED));
}

//--- Flagship Trio / Penta overlay: Core channels + Reaper (+ UBS-ATR) pendings + risk cap readout
void FxBuildFlagshipTrio(double &lp[], string &lt[], uint &lc[], int &ls[], int &lw[], int &nl,
                         string &state, uint &clr)
{
   string dummyS = ""; uint dummyC = FX_C_MUTED;
   FxBuildCore(lp, lt, lc, ls, lw, nl, dummyS, dummyC);
   FxBuildReaper(lp, lt, lc, ls, lw, nl, dummyS, dummyC);
   if(g_isUbsAtr) FxBuildUbsAtr(lp, lt, lc, ls, lw, nl, dummyS, dummyC);
   double actR = QN_ActiveRiskR();
   int openCnt = BL_AllPosCount(0);
   int pendCnt = BL_AllPendingCount(0);
   if(g_qnRiskCapR > 0.0)
      state = StringFormat("RISK %.1f/%.1fR · %d OPEN · %d PEND", actR, g_qnRiskCapR, openCnt, pendCnt);
   else
      state = StringFormat("%d OPEN · %d PENDING", openCnt, pendCnt);
   clr = (g_qnRiskCapR > 0.0 && actR >= g_qnRiskCapR - 1e-9) ? FX_C_ADD : (openCnt > 0 ? FX_C_TP : FX_C_EMA);
}

//--- Iron Stops overlay: open position bracket levels + last signal bracket + state chip
void FxBuildIron(double &lp[], string &lt[], uint &lc[], int &ls[], int &lw[], int &nl,
                 string &state, uint &clr)
{
   long magic = QN_IronMagic();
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

//--- generic open-order / open-position levels (replaces built-in trade levels)
void FxAddTradeLevels(double &lp[], string &lt[], uint &lc[], int &ls[], int &lw[], int &nl, bool skipPositions)
{
   // Visual tester keeps its own trade-level overlay even when the chart property
   // is off; skip our copy there to avoid duplicate lines (live uses ours).
   if(g_blIsTester) return;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if(!BL_IsOwnMagic(OrderGetInteger(ORDER_MAGIC))) continue;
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
      if(!BL_IsOwnMagic(PositionGetInteger(POSITION_MAGIC))) continue;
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

void QN_FxResetCaches()
{
   for(int i = 0; i < FX_MAX_LEVELS; i++) { g_fxLCache[i].valid = false; g_fxTCache[i].valid = false; g_fxBCache[i].valid = false; }
   for(int i = 0; i < FX_MAX_SEGS; i++)   g_fxSCache[i].valid = false;
   for(int i = 0; i < FX_MAX_ARROWS; i++) { g_fxACache[i].valid = false; g_fxArrDir[i] = 0; }
}

//--- public API ------------------------------------------------------
void QN_FxInit(bool enabled)
{
   g_fxActive = enabled && (!g_blIsTester || g_blIsVisual);
   g_fxEvHead = 0; g_fxEvCount = 0; g_fxEvDirty = true; g_fxChartDirty = false;
   g_fxLastUs = 0; g_fxArrowUsed = 0; g_fxLvlUsed = 0; g_fxSegUsed = 0;
   g_fxSigPrev = 0; g_fxEvVer = 1;
   g_fxChipKey = ""; g_fxChipDrawW = 0;
   QN_FxResetCaches();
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
   QN_FxResetCaches();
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
      case QN_STRAT_FLAGSHIP_PENTA:
      case QN_STRAT_FLAGSHIP_TRIO:    FxBuildFlagshipTrio(lp, lt, lc, ls, lw, nl, state, clr); break;
      case QN_STRAT_COMBO_SAFE:
      case QN_STRAT_HIWR_V2:
      case QN_STRAT_BREAKOUT_MATRIX:
      case QN_STRAT_BREAKOUT_DUO:     FxBuildCore(lp, lt, lc, ls, lw, nl, state, clr); break;
      case QN_STRAT_REAPER_SAFE:      FxBuildReaper(lp, lt, lc, ls, lw, nl, state, clr); break;
      case QN_STRAT_TITAN_H1:         FxBuildTitan(lp, lt, lc, ls, lw, nl, state, clr); break;
      case QN_STRAT_UBS_STRICT:
      case QN_STRAT_UBS_ACTIVE:       FxBuildUbsAtr(lp, lt, lc, ls, lw, nl, state, clr); break;
      case QN_STRAT_H1_PIVOT_SCALPER: FxBuildHoggy(lp, lt, lc, ls, lw, nl, state, clr); break;
      case QN_STRAT_TRIPLE_PIVOT:     FxBuildUbs(lp, lt, lc, ls, lw, nl, state, clr); break;
      case QN_STRAT_TREND_PULLBACK:   FxBuildTrend(lp, lt, lc, ls, lw, nl, st1, sp1, st2, sp2, sc, sw, ns, state, clr); break;
      case QN_STRAT_IRON_STOPS:       FxBuildIron(lp, lt, lc, ls, lw, nl, state, clr); break;
      case QN_STRAT_IDX_MR_RSI2:
      case QN_STRAT_CRYPTO_H4_CTA:
      case QN_STRAT_GLOBAL_D1_CTA:
         state = (g_maSigDir > 0 ? "LONG" : (g_maSigDir < 0 ? "SHORT" : "WAIT"));
         clr = (g_maSigDir > 0 ? FX_C_UP : (g_maSigDir < 0 ? FX_C_DN : FX_C_MUTED));
         break;
      case QN_STRAT_SNIPER_CONVEX_TRIO:
      case QN_STRAT_SNIPER_CONVEX_PENTA:
      case QN_STRAT_APEX_HYBRID:
         if(InpStrategy == QN_STRAT_APEX_HYBRID)
            FxBuildFlagshipTrio(lp, lt, lc, ls, lw, nl, state, clr);
         if(g_scLastBuyLvl > 0.0 && nl < FX_MAX_LEVELS)
         {
            lp[nl] = g_scLastBuyLvl; lt[nl] = "SC BUY"; lc[nl] = FX_C_UP; ls[nl] = STYLE_DOT; lw[nl] = 1; nl++;
         }
         if(g_scLastSellLvl > 0.0 && nl < FX_MAX_LEVELS)
         {
            lp[nl] = g_scLastSellLvl; lt[nl] = "SC SELL"; lc[nl] = FX_C_DN; ls[nl] = STYLE_DOT; lw[nl] = 1; nl++;
         }
         if(InpStrategy != QN_STRAT_APEX_HYBRID)
         {
            state = (g_scDualBias > 0 ? "BULL" : (g_scDualBias < 0 ? "BEAR" : "WAIT"));
            clr   = (g_scDualBias > 0 ? FX_C_UP : (g_scDualBias < 0 ? FX_C_DN : FX_C_MUTED));
         }
         break;
   }
   FxAddTradeLevels(lp, lt, lc, ls, lw, nl, false);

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
      FxEnsureHLine(i, nm, lp[i], lc[i], ls[i], lw[i]);
   }
   for(int i = nl; i < g_fxLvlUsed; i++)
   {
      FxDeleteIf(FX_PFX + "L_" + IntegerToString(i));
      FxDeleteIf(FX_PFX + "T_" + IntegerToString(i));
      FxDeleteIf(FX_PFX + "B_" + IntegerToString(i));
      g_fxLCache[i].valid = false; g_fxTCache[i].valid = false; g_fxBCache[i].valid = false;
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
         FxEnsureLabel(i, ln, lt[i], lc[i], xdist, ydist);
         // subtle chip behind the text masks any neighboring line so the
         // label is never struck through when several levels are close
         FxEnsureLabelBg(i, bn, cw - 80 - (int)tw, ydist - 2, (int)tw + 4, (int)th + 3, true);
         lastY[placed++] = ydist;
      }
      else
      {
         FxEnsureLabel(i, ln, "", lc[i], 80, -100);
         FxEnsureLabelBg(i, bn, 0, 0, 1, 1, false);
      }
   }
   g_fxLvlUsed = nl;

   //--- apply line segments
   for(int i = 0; i < ns; i++)
   {
      string nm = FX_PFX + "S_" + IntegerToString(i);
      FxEnsureSeg(i, nm, st1[i], sp1[i], st2[i], sp2[i], sc[i], sw[i]);
   }
   for(int i = ns; i < g_fxSegUsed; i++)
   {
      FxDeleteIf(FX_PFX + "S_" + IntegerToString(i));
      g_fxSCache[i].valid = false;
   }
   g_fxSegUsed = ns;

   //--- apply entry arrows (ring buffer, latest FX_MAX_ARROWS)
   // Visual tester already draws its own deal markers; live uses ours.
   int showN = g_blIsTester ? 0 : MathMin(g_fxEvCount, FX_MAX_ARROWS);
   for(int j = 0; j < showN; j++)
   {
      int idx = (g_fxEvHead + g_fxEvCount - showN + j) % FX_MAX_EVENTS;
      string nm = FX_PFX + "A_" + IntegerToString(j);
      FxEvent ev = g_fxEv[idx];
      double price = ev.price + ((ev.dir > 0) ? -35.0 : 35.0) * _Point;
      bool created = false;
      if(ObjectFind(0, nm) < 0)
      {
         ObjectCreate(0, nm, OBJ_ARROW, 0, ev.t, price);
         ObjectSetInteger(0, nm, OBJPROP_BACK, true);
         ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
         ObjectSetInteger(0, nm, OBJPROP_ZORDER, 50);
         ObjectSetString(0, nm, OBJPROP_TOOLTIP, "\n");
         g_fxArrDir[j] = 0;
         created = true;
      }
      if(created || g_fxArrDir[j] != ev.dir)
      {
         ObjectSetInteger(0, nm, OBJPROP_ARROWCODE, (ev.dir > 0) ? 233 : 234);
         ObjectSetInteger(0, nm, OBJPROP_COLOR, FxCol((ev.dir > 0) ? FX_C_UP_T : FX_C_DN_T));
         ObjectSetInteger(0, nm, OBJPROP_WIDTH, 1);
         g_fxArrDir[j] = ev.dir;
      }
      if(created || !g_fxACache[j].valid || g_fxACache[j].t != ev.t || MathAbs(g_fxACache[j].price - price) > 1e-9)
      {
         ObjectMove(0, nm, 0, ev.t, price);
         g_fxACache[j].valid = true; g_fxACache[j].t = ev.t; g_fxACache[j].price = price; g_fxACache[j].dir = ev.dir;
      }
   }
   for(int j = showN; j < g_fxArrowUsed; j++)
   {
      FxDeleteIf(FX_PFX + "A_" + IntegerToString(j));
      g_fxACache[j].valid = false;
   }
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
