#define UI_PREFIX               "GBUI_"
#define MAX_CORE_SLOTS          53
#define MAX_PEND_FAIL_LRU       16
#define MAX_POS_FAIL_SLOTS      32
#define MAX_VIRT_SLOTS          64
#define MAX_HIGHEST_CACHE       8
#define REAPER_MIN_SLOTS        1440
#define MAX_HOGGY_QUEUE         600
#define MAX_TITAN_SLOTS         64
#define MAX_GHOST_PEND          40
#define MAX_GHOST_POS           8
#define MAX_GHOST_HIST          400

struct SCoreSlot
{
   int      magic;
   int      volDigits;
   double   volMin;
   double   volMax;
   double   volStep;
   double   lotMult;
   double   buyLevel;
   double   sellLevel;
   double   slotScale;
   double   f90Mult;
};

struct SHoggySlot
{
   int    dir;
   double f0;
   double f1;
   double f2;
   int    i0;       // older strict bars
   int    i1;       // newer tie-ok bars
   int    i2;       // max H1 bar age
   int    i3;       // pending expiry hours
   int    i4;       // cancel cooldown seconds
   double f3;       // trail pct
   int    magicOff;
};

struct SReaperCfg
{
   int    idx;
   int    magicGrp;     // 1..7 (+71..+77 -> magic = InpBaseMagic + 70 + magicGrp)
   int    dirFlag;      // 0=Sell, 1=Buy
   double p30;          // entry offset pts (* ratio)
   int    minAge;       // #gv70+0x3984b5
   int    pivotWin;     // #gv70+0x398445
   int    maxLook;      // #gv70+0x39847d
   int    maxPend;      // #gv70+0x3984ed
   int    expHours;     // p40
   int    p48;
   int    p50;
   bool   hasMinFilter;
   bool   enforceMin;
   bool   allowedMin[REAPER_MIN_SLOTS];
};

struct SExtremumCache
{
   string   sym;
   int      bars;
   datetime lastBarTime;
   double   val;
};

struct SPosModFail
{
   ulong    ticket;
   int      failCount;
   datetime lastFail;
};

struct SPendModFail
{
   ulong    ticket;
   datetime lastFail;
};

struct SGHostSlot
{
   bool   isBuy;
   int    iA;               // older strict bars
   int    iB;               // newer strict bars
   int    iC;               // max lookback bar
   int    scanIntervalSec;  // 3600 or 900
   int    multiOrderMode;   // 1 (slots 0..39) or 0 (single slot 0)
   int    expHistMode;      // 2 -> record barTime on expiry
   bool   recordFillInHist; // true -> record barTime on fill
   double entryOff;
   double slDist;
   double tpDist;
   double trailStart;
   double trailDist;
   double trailStep;
   double expHours;
   int    tStart;
   int    tEnd;
};

struct SReaperGroup
{
   double denom;
   double slPts;
   double tpPts;
   double stg1Start;
   double stg1Off;
   double stg2Start;
   double stg2Dist;
   double stg3Adv;
   double stg3Dist;
   bool   m1CandleExit;
   bool   m15CandleExit;
};

struct SReaperPosTrack
{
   ulong  ticket;
   double maxFav;
   double maxAdv;
   bool   m1Checked;
   bool   m15Checked;
   bool   grp1SwingChecked;
};

const int CORE_MAGIC_OFF[MAX_CORE_SLOTS] = {
   0,  1,  2,  3,  4,  5, 10, 11, 12, 13, 14, 15, 16, 17,
  58, 59, 60, 61, 62, 63, 64, 65, 66, 67, 53, 54, 55, 56, 57,
  69, 70,
  20, 21, 22, 23, 24, 25, 26,
  30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40, 41, 42, 43, 44
};

const double CORE_LOT_MULT[MAX_CORE_SLOTS] = {
  1.0,   1.0,   1.0,   1.0,   1.0,   1.0,   1.0,   1.0,   1.0,   1.0,   1.0,   1.0,   1.0,   1.0,
  0.46,  0.46,  0.14,  0.14,  0.14,  0.06,  0.03,  0.03,  0.47,  0.47,  0.15,  0.075, 0.075, 0.3,   0.3,
  14.55, 14.55,
  0.479, 0.479, 0.479, 0.479, 0.24,  0.479, 0.959,
  0.665, 0.665, 0.443, 0.443, 0.443, 0.443, 0.172, 0.172, 0.345, 0.172, 0.345, 0.345, 0.69,  0.345, 0.69
};

const string TITAN_NEWS_DATES[48] = {
   "2025.01.10", "2025.02.07", "2025.03.07", "2025.04.04", "2025.05.02", "2025.06.06",
   "2025.07.03", "2025.08.01", "2025.09.05", "2025.10.03", "2025.11.07", "2025.12.05",
   "2026.01.09", "2026.02.06", "2026.03.06", "2026.04.03", "2026.05.08", "2026.06.05",
   "2026.07.02", "2026.08.07", "2026.09.04", "2026.10.02", "2026.11.06", "2026.12.04",
   "2025.01.29", "2025.03.19", "2025.05.07", "2025.06.18", "2025.07.30", "2025.09.17",
   "2025.10.29", "2025.12.10", "2026.01.28", "2026.03.18", "2026.04.29", "2026.06.17",
   "2026.07.29", "2026.09.16", "2026.10.28", "2026.12.09", "2027.01.27", "2027.03.17",
   "2027.04.28", "2027.06.09", "2027.07.28", "2027.09.22", "2027.10.27", "2027.12.08"
};

const int  GHOST_MAGIC_OFF[8] = {45, 46, 47, 48, 49, 51, 52, 68};

const double    REAPER_GRP_WEIGHT[8] = {0.0, 0.93, 1.87, 1.60, 1.07, 0.51, 0.40, 0.62};

#include "GoldBeaverEnvironment.mqh"
class CBeaverStrategy
{
private:
   CBeaverEnvironment env;
public:
   CBeaverStrategy(bool historical):env(historical)
{
   g_activeMode = 0;
   g_effSmooth = 1;
   g_smoothBit = false;
   g_smoothGe2 = false;
   g_smoothCoeff = 0.0225;
   g_useAutoMM = true;
   g_fixedLotEff = 0.01;
   g_baseMagic = 909;
   g_maxSpreadPts = 300;
   g_marketClosedGuard = true;
   g_marketClosedUntil = 0;
   g_staleFailTicket = 0;
   g_staleFailTime = 0;
   g_pendingMarginMode = true;
   g_magicMin = 909;
   g_magicMax = 989;
   g_deOverlapPriceTol = 1.0;
   g_randLotJitterPct = 0.0;
   g_randPriceJitter = 0.0;
   g_propStopReason = 0;
   g_propHaltTime = 0;
   g_propStartBal = 0.0;
   g_propDayBase = 0.0;
   g_propPeakEquity = 0.0;
   g_propDayStartTime = 0;
   g_propActionPct = 90.0;
   g_pgPrefix = "";
   g_propPeakBal = 0.0;
   g_propBaseBal = 0.0;
   g_propLastTrackedBal = 0.0;
   g_propLastHistTime = 0;
   g_propLastDealTicket = 0;
   g_propDayIdx = 0;
   ZeroMemory(g_reqRing);
   g_reqHead = 0;
   g_reqCount = 0;
   ZeroMemory(g_virtTickets);
   ZeroMemory(g_virtSL);
   ZeroMemory(g_virtTP);
   ZeroMemory(g_virtLastMod);
   ZeroMemory(g_virtLastCloseTry);
   g_suppressSellStop = false;
   ZeroMemory(g_posModFail);
   ZeroMemory(g_pendModFail);
   g_pendModFailPos = 0;
   g_ubsLotMult = 1.0;
   g_ubsDoubleMode = false;
   g_lastH1BarTime = 0;
   g_validationDone = false;
   g_reaperBranch139859e = false;
   g_lastTrimBalance = -1.0;
   ZeroMemory(g_coreSlots);
   ZeroMemory(g_hoggySlots);
   ZeroMemory(g_reaperCfgs);
   ZeroMemory(g_highCache);
   g_highCachePos = 0;
   ZeroMemory(g_lowCache);
   g_lowCachePos = 0;
   ArrayFree(g_closedTickets);
   ZeroMemory(g_tradeComment);
   g_uiStatusMsg = "Initialized";
   ArrayFree(g_nfpUbsReaperDates);
   g_nfpUbsReaperReady = false;
   g_panelProtection = -1;
   g_coreLastH4BarTime = 0;
   g_ubsInit = false;
   g_ubsLastModeArg = -1;
   ZeroMemory(g_ubsPendTicket);
   ZeroMemory(g_ubsPendPrice);
   ZeroMemory(g_ubsPendSetup);
   ZeroMemory(g_ubsManagedTk);
   g_ubsNfpDoneDay = 0;
   g_ubsLastM5Bucket = -1;
   g_ubsForceRescan = false;
   g_ubsScaleDayCache = 0;
   g_ubsScaleValCache = 1.0;
   ZeroMemory(g_ghostSlots);
   ZeroMemory(g_ghostPendTk);
   ZeroMemory(g_ghostPendPrice);
   ZeroMemory(g_ghostPendSetup);
   ZeroMemory(g_ghostPendBarT);
   ZeroMemory(g_ghostPosTk);
   ZeroMemory(g_ghostHistTimes);
   ZeroMemory(g_ghostHistCount);
   ZeroMemory(g_ghostLastBucket);
   g_ghostSlotsReady = false;
   g_titanInit = false;
   g_titanBarIdx = 100000;
   g_titanLastH1Time = 0;
   g_titanLastD1Time = 0;
   g_titanD1CacheTime = 0;
   g_titanIsNewsDay = false;
   g_titanD1High1 = 0.0;
   g_titanD1Low1 = 0.0;
   ZeroMemory(g_titanD1Used);
   g_titanPrevBid = 0.0;
   g_titanPrevAsk = 0.0;
   g_titanD1PrevBid = 0.0;
   g_titanD1PrevAsk = 0.0;
   g_titanPrevTickTime = 0;
   ZeroMemory(g_titanSlotUsed);
   ZeroMemory(g_titanSlotLvl);
   ZeroMemory(g_titanSlotDir);
   ZeroMemory(g_titanSlotBarIdx);
   ZeroMemory(g_titanSlotTrigTime);
   g_titanArmCount = 0;
   g_titanArmDir = 0;
   g_titanArmLvl = 0.0;
   g_titanArmTrig = 0.0;
   g_titanTicket = 0;
   g_titanDir = 0;
   g_titanEntry = 0.0;
   g_titanCurSL = 0.0;
   g_titanTarget = 0.0;
   g_titanM1Check = 0;
   g_titanM15Check = 0;
   g_titanM1Open = 0.0;
   g_titanM15Open = 0.0;
   g_titanM1Done = false;
   g_titanM15Done = false;
   g_titanLockDone = false;
   ZeroMemory(g_titanMidRing);
   ZeroMemory(g_titanMidSec);
   g_hoggyInit = false;
   g_hoggyBarCounter = 100000;
   g_hoggyLastH1Bar = 0;
   g_hoggyCount = 0;
   ZeroMemory(g_hoggyState);
   ZeroMemory(g_hoggySlotOf);
   ZeroMemory(g_hoggyRawLvl);
   ZeroMemory(g_hoggyEntry);
   ZeroMemory(g_hoggyBarIdx);
   ZeroMemory(g_hoggyTicket);
   ZeroMemory(g_hoggySetupTime);
   ZeroMemory(g_hoggyCooldownUntil);
   ZeroMemory(g_hoggyMovedAway);
   ZeroMemory(g_hoggyCrossedRaw);
   g_hoggyPrevBid = 0.0;
   g_hoggyPrevAsk = 0.0;
   g_hoggyPrevTickTime = 0;
   g_reaperModeCur = -1;
   g_reaperSmoothCur = -1;
   g_reaperM1Ready = false;
   g_reaperPeakBal = 0.0;
   ZeroMemory(g_reaperGroups);
   ArrayFree(g_reaperHi);
   ArrayFree(g_reaperLo);
   ArrayFree(g_reaperTm);
   g_reaperBars = 0;
   g_reaperLastM1Bar = 0;
   ZeroMemory(g_reaperSlotActive);
   ZeroMemory(g_reaperSlotTicket);
   ZeroMemory(g_reaperSlotPrice);
   ZeroMemory(g_reaperSlotExp);
   ZeroMemory(g_reaperNeedRescan);
   ZeroMemory(g_reaperFilledFlag);
   ZeroMemory(g_reaperLastScanTime);
   g_reaperOrphanSweepDay = 0;
   g_reaperNfpFlatDay = 0;
   ZeroMemory(g_reaperPos);
   g_reaperPosCnt = 0;
}

//--- Constants













//--- Mode Names (*fu5137)
string GetModeName(const int mode)
{
   switch(mode)
   {
      case 0:  return "V2 Legacy";
      case 1:  return "HiWR v2";
      case 4:  return "V3 Triple v2";
      case 5:  return "HiWR v3";
      case 11: return "V3 A-Dual";
      case 13: return "GOLD ALL";
      case 14: return "F-Dual";
      case 15: return "Combo Safe";
      case 21: return "F90 Twin";
      case 24: return "Combo Beast";
      case 27: return "Combo Safe Plus";
      case 28: return "Combo Reaper Plus";
      case 29: return "Combo Reaper";
      case 30: return "GOLD ALL V2";
      case 31: return "UBS Scalp C";
      case 32: return "UBS Scalp C Plus";
      case 33: return "G-Host Scalper";
      case 36: return "Titan Scalper";
      case 37: return "Hoggy Scalper";
      case 38: return "Combo Scalper";
      default: return "unknown";
   }
}

string MakeTradeComment(const int mode, const int smooth, const bool guard)
{
   string name;
   switch(mode)
   {
      case 0:  name = "V2-Legacy"; break;
      case 1:  name = "HiWR-V2"; break;
      case 4:  name = "V3-Triple-V2"; break;
      case 5:  name = "HiWR-V3"; break;
      case 11: name = "V3-A-Dual"; break;
      case 13: name = "GOLD-ALL"; break;
      case 14: name = "F-Dual"; break;
      case 15: name = "Combo-Safe"; break;
      case 21: name = "F90-Twin"; break;
      case 24: name = "ComboBeast"; break;
      case 27: name = "ComboSafePlus"; break;
      case 28: name = "ComboReaperPlus"; break;
      case 29: name = "ComboReaper"; break;
      case 30: name = "GOLD-ALL-V2"; break;
      case 31: name = "UBSScalpC"; break;
      case 32: name = "UBSScalpCPlus"; break;
      case 33: name = "GhostScalper"; break;
      case 36: name = "TitanScalper"; break;
      case 37: name = "HoggyScalper"; break;
      case 38: name = "ComboScalper"; break;
      default: name = GetModeName(mode); break;
   }
   const string levels[4] = {"Def", "Smth", "DeOv", "Max"};
   return StringSubstr("GBeaver " + name + " " + levels[smooth] + (guard ? "G" : ""), 0, 27);
}

//--- Core 53-slot tables (.rdata[0x37370] and .rdata[0x37450])




//--- Core Channel State Struct (#gv70+0x166373, stride 0x129, 53 slots)


//--- Hoggy Slot Struct (10 slots, *fu998 #gv70+0x39bb5f)


//--- ComboReaper Strategy Config Struct (14 strategies, *fu6272/*fu6274)


//--- Highest/Lowest M15 Cache Entry (*fu6446 / *fu6447)


//--- 32-slot Position Modify Failure Backoff (*fu6383 / *fu6386)


//--- 16-slot Pending Modify Failure Cooldown (*fu6358 / *fu6359)


//--- Global State

int            g_activeMode;
int            g_effSmooth;
bool           g_smoothBit;
bool           g_smoothGe2;   // #gv70+0x19a7b5 (effSmooth >= 2)
double         g_smoothCoeff;  // #gv70+0x16a13c
bool           g_useAutoMM;
double         g_fixedLotEff;
int            g_baseMagic;
int            g_maxSpreadPts;

// Market-closed 60s cooldown (*fu6365 / *fu6345)
bool           g_marketClosedGuard;
datetime       g_marketClosedUntil;

// Stale-sweep failure 60s cooldown (#gv70+0x16a2c3, 0x16a2cb)
ulong          g_staleFailTicket;
datetime       g_staleFailTime;

// Magic range & margin/de-overlap state
bool           g_pendingMarginMode;
long           g_magicMin;
long           g_magicMax;
double         g_deOverlapPriceTol;

// PropRandom jitter (*fu6349 / *fu6350)
double         g_randLotJitterPct;
double         g_randPriceJitter;

// PropGuard runtime state
int            g_propStopReason;
datetime       g_propHaltTime;
double         g_propStartBal;
double         g_propDayBase;
double         g_propPeakEquity;
datetime       g_propDayStartTime;
double         g_propActionPct;
string         g_pgPrefix;
double         g_propPeakBal;
double         g_propBaseBal;
double         g_propLastTrackedBal;
datetime       g_propLastHistTime;
ulong          g_propLastDealTicket;
long           g_propDayIdx;

// 24h Trade Request Ring Buffer (8192 entries, cap=1500)
datetime       g_reqRing[8192];
int            g_reqHead;
int            g_reqCount;

// Virtual SL/TP 64-slot registry
ulong          g_virtTickets[MAX_VIRT_SLOTS];
double         g_virtSL[MAX_VIRT_SLOTS];
double         g_virtTP[MAX_VIRT_SLOTS];
datetime       g_virtLastMod[MAX_VIRT_SLOTS];
datetime       g_virtLastCloseTry[MAX_VIRT_SLOTS];
bool           g_suppressSellStop;

// Modify failure tables (recorded ONLY on OrderSend failure)
SPosModFail    g_posModFail[MAX_POS_FAIL_SLOTS];
SPendModFail   g_pendModFail[MAX_PEND_FAIL_LRU];
int            g_pendModFailPos;

// Multi-engine globals
double         g_ubsLotMult;
bool           g_ubsDoubleMode;
datetime       g_lastH1BarTime;
bool           g_validationDone;
bool           g_reaperBranch139859e;
double         g_lastTrimBalance;

// Strategy containers
SCoreSlot      g_coreSlots[MAX_CORE_SLOTS];
SHoggySlot     g_hoggySlots[10];
SReaperCfg     g_reaperCfgs[14];
SExtremumCache g_highCache[MAX_HIGHEST_CACHE];
int            g_highCachePos;
SExtremumCache g_lowCache[MAX_HIGHEST_CACHE];
int            g_lowCachePos;
ulong          g_closedTickets[];
string         g_tradeComment;
string         g_uiStatusMsg;

//--- Exact NFP date table from .rdata[0x1a178] (*fu6378, 79 dates through 2026.10.02)
datetime       g_nfpUbsReaperDates[];
bool           g_nfpUbsReaperReady;

//--- Exact 48 Titan News (24 NFP + 24 FOMC) dates (*fu6304, 2025..2027)


//+------------------------------------------------------------------+
//| Forward Declarations                                             |
//+------------------------------------------------------------------+


//+------------------------------------------------------------------+
//| Remap retired modes (*fu6430 / .rdata[0x37e10] & unknown->4)     |
//+------------------------------------------------------------------+
int RemapModeExact(const int rawMode)
{
   switch(rawMode)
   {
      case 2: case 3: case 20: case 22: case 23: case 26: return 4;
      case 9: case 10: case 16: case 18: case 19: case 25: return 15;
      case 12: return 1;
      case 34: return 33;
      case 35: return 32;
   }
   if(rawMode < 0 || rawMode > 38) return 4;
   switch(rawMode)
   {
      case 6: case 7: case 8: case 17: return 4;
   }
   return rawMode;
}

//+------------------------------------------------------------------+
//| Resolve Auto Smoothing (*fu6163 [0xb18d0..0xb19d9])              |
//+------------------------------------------------------------------+
int g_panelProtection;
void ResolveEffectiveSmoothing()
{
   int rawSmooth = g_panelProtection < 0 ? InpSmoothing : g_panelProtection;
   int effSmooth = 1;
   bool smoothBit = true;
   int mode = (g_activeMode >= 0) ? g_activeMode : Mode;

   if(rawSmooth == 4)
   {
      effSmooth = 1;
      smoothBit = true;
   }
   else if(rawSmooth == 5)
   {
      effSmooth = 3;
      smoothBit = true;
   }
   else if(rawSmooth == 6) // Auto
   {
      if(mode < 0 || mode > 35) // 36, 37, 38 -> eff=1, bit=false (b1911 -> b195c)
      {
         effSmooth = 1;
         smoothBit = false;
      }
      else if(mode >= 31 && mode <= 35)
      {
         effSmooth = 0;
         smoothBit = false;
      }
      else if(mode == 4 || mode == 27 || mode == 28 || mode == 29)
      {
         effSmooth = 1;
         smoothBit = true;
      }
      else if(mode == 15)
      {
         effSmooth = 3;
         smoothBit = true;
      }
      else if(mode == 0 || mode == 14 || mode == 24 || mode == 30)
      {
         effSmooth = 3;
         smoothBit = false;
      }
      else
      {
         effSmooth = 1;
         smoothBit = false;
      }
   }
   else
   {
      effSmooth = (rawSmooth >= 0 && rawSmooth < 4) ? rawSmooth : 0;
      smoothBit = ((rawSmooth & (~1)) == 4);
   }

   g_effSmooth   = effSmooth;
   g_smoothBit   = smoothBit;
   g_smoothGe2   = (effSmooth >= 2); // b1984: cmp eax, 2; setae [0x19a7b5]
   g_smoothCoeff = ((effSmooth & 1) != 0) ? 0.0225 : 0.03;
}

//+------------------------------------------------------------------+
//| Initialize NFP Calendar for UBS & ComboReaper (*fu998 / *fu6378) |
//+------------------------------------------------------------------+
void InitNFPUbsReaperDates()
{
   if(g_nfpUbsReaperReady) return;
   const string raw =
      "2020.01.10 2020.02.07 2020.03.06 2020.04.03 2020.05.08 2020.06.05 2020.07.02 2020.08.07 2020.09.04 2020.10.02 2020.11.06 2020.12.04 "
      "2021.01.08 2021.02.05 2021.03.05 2021.05.07 2021.06.04 2021.07.02 2021.08.06 2021.09.03 2021.10.08 2021.11.05 2021.12.03 "
      "2022.01.07 2022.02.04 2022.03.04 2022.04.01 2022.05.06 2022.06.03 2022.07.08 2022.08.05 2022.09.02 2022.10.07 2022.11.04 2022.12.02 "
      "2023.01.06 2023.02.03 2023.03.10 2023.05.05 2023.06.02 2023.07.07 2023.08.04 2023.09.01 2023.10.06 2023.11.03 2023.12.08 "
      "2024.01.05 2024.02.02 2024.03.08 2024.04.05 2024.05.03 2024.06.07 2024.07.05 2024.08.02 2024.09.06 2024.10.04 2024.11.01 2024.12.06 "
      "2025.01.10 2025.02.07 2025.03.07 2025.04.04 2025.05.02 2025.06.06 2025.07.03 2025.08.01 2025.09.05 2025.10.03 2025.11.07 2025.12.16 "
      "2026.01.09 2026.02.06 2026.03.06 2026.05.08 2026.06.05 2026.07.02 2026.08.07 2026.09.04 2026.10.02";
   string parts[];
   int n = StringSplit(raw, ' ', parts);
   ArrayResize(g_nfpUbsReaperDates, n);
   for(int i = 0; i < n; i++)
      g_nfpUbsReaperDates[i] = StringToTime(parts[i] + " 00:00");
   g_nfpUbsReaperReady = true;
}

bool IsNFPFridayUBSReaper(const datetime t)
{
   InitNFPUbsReaperDates();
   MqlDateTime dt;
   if(!TimeToStruct(t, dt)) return false;
   datetime dayStart = (datetime)((long)(t / 86400) * 86400);
   if(dayStart <= D'2026.10.02')
   {
      int n = ArraySize(g_nfpUbsReaperDates);
      for(int i = 0; i < n; i++)
      {
         if(g_nfpUbsReaperDates[i] == dayStart)
            return true;
      }
      return false;
   }
   return (dt.day_of_week == 5 && dt.day < 8);
}

bool IsTitanNewsDay(const datetime t)
{
   string ds = TimeToString(t, TIME_DATE);
   for(int i = 0; i < 48; i++)
   {
      if(TITAN_NEWS_DATES[i] == ds)
         return true;
   }
   MqlDateTime dt;
   if(!TimeToStruct(t, dt)) return false;
   return (dt.year >= 2027 && dt.day_of_week == 5 && dt.day < 8);
}

//+------------------------------------------------------------------+
//| 24h Trade Request Rate Limiter (*fu6452 & *fu916)                |
//+------------------------------------------------------------------+
int CountRequests24h()
{
   datetime now = env.Clock();
   if(g_reqCount <= 0) return 0;
   int valid = 0;
   for(int i = 0; i < g_reqCount; i++)
   {
      int idx = (g_reqHead - 1 - i + 8192) & 8191;
      if((long)(now - g_reqRing[idx]) < 86400) valid++;
      else break;
   }
   return valid;
}

void RecordTradeRequest()
{
   datetime now = env.Clock();
   if(g_reqHead < 0 || g_reqHead >= 8192) g_reqHead = 0;
   g_reqRing[g_reqHead] = now;
   g_reqHead = (g_reqHead + 1) & 8191;
   if(g_reqCount < 8192) g_reqCount++;
}

//+------------------------------------------------------------------+
//| Position Modify Failure Backoff (*fu6383 / *fu6386)              |
//+------------------------------------------------------------------+
bool IsPosInModBackoff(const ulong ticket)
{
   if(ticket == 0) return false;
   datetime now = env.Clock();
   for(int i = 0; i < MAX_POS_FAIL_SLOTS; i++)
   {
      if(g_posModFail[i].ticket == ticket && g_posModFail[i].failCount > 0)
      {
         int fc = g_posModFail[i].failCount;
         int waitSec = (fc == 1) ? 2 : ((fc == 2) ? 5 : ((fc == 3) ? 10 : 30));
         return ((long)(now - g_posModFail[i].lastFail) < waitSec);
      }
   }
   return false;
}

void RecordPosModFailure(const ulong ticket)
{
   if(ticket == 0) return;
   datetime now = env.Clock();
   int freeIdx = -1;
   int oldestIdx = 0;
   for(int i = 0; i < MAX_POS_FAIL_SLOTS; i++)
   {
      if(g_posModFail[i].ticket == ticket)
      {
         g_posModFail[i].failCount++;
         g_posModFail[i].lastFail = now;
         return;
      }
      if(freeIdx < 0 && g_posModFail[i].ticket == 0)
         freeIdx = i;
      if(g_posModFail[i].lastFail < g_posModFail[oldestIdx].lastFail)
         oldestIdx = i;
   }
   int dst = (freeIdx >= 0) ? freeIdx : oldestIdx;
   g_posModFail[dst].ticket    = ticket;
   g_posModFail[dst].failCount = 1;
   g_posModFail[dst].lastFail  = now;
}

bool IsPendInModCooldown(const ulong ticket)
{
   if(ticket == 0) return false;
   datetime now = env.Clock();
   for(int i = 0; i < MAX_PEND_FAIL_LRU; i++)
   {
      if(g_pendModFail[i].ticket == ticket && (long)(now - g_pendModFail[i].lastFail) < 30)
         return true;
   }
   return false;
}

void RecordPendModFailure(const ulong ticket)
{
   if(ticket == 0) return;
   datetime now = env.Clock();
   for(int i = 0; i < MAX_PEND_FAIL_LRU; i++)
   {
      if(g_pendModFail[i].ticket == ticket)
      {
         g_pendModFail[i].lastFail = now;
         return;
      }
   }
   g_pendModFail[g_pendModFailPos].ticket   = ticket;
   g_pendModFail[g_pendModFailPos].lastFail = now;
   g_pendModFailPos = (g_pendModFailPos + 1) % MAX_PEND_FAIL_LRU;
}

void ClearPosModFailure(const ulong ticket)
{
   if(ticket == 0) return;
   for(int i = 0; i < MAX_POS_FAIL_SLOTS; i++)
   {
      if(g_posModFail[i].ticket == ticket)
      {
         g_posModFail[i].ticket    = 0;
         g_posModFail[i].failCount = 0;
         g_posModFail[i].lastFail  = 0;
         return;
      }
   }
}

int GetOrAllocVirtSlot(const ulong ticket)
{
   if(ticket == 0) return -1;
   for(int i = 0; i < MAX_VIRT_SLOTS; i++)
   {
      if(g_virtTickets[i] == ticket)
         return i;
   }
   for(int i = 0; i < MAX_VIRT_SLOTS; i++)
   {
      if(g_virtTickets[i] == 0)
      {
         g_virtTickets[i]      = ticket;
         g_virtSL[i]           = 0.0;
         g_virtTP[i]           = 0.0;
         g_virtLastMod[i]      = 0;
         g_virtLastCloseTry[i] = 0;
         return i;
      }
   }
   return -1;
}

void RegisterVirtSLTP(const ulong ticket, const double sl, const double tp)
{
   int i = GetOrAllocVirtSlot(ticket);
   if(i >= 0)
   {
      g_virtSL[i]      = sl;
      g_virtTP[i]      = tp;
      g_virtLastMod[i] = 0;
   }
}

void ClearVirtOnRealModify(const ulong ticket, const double newSL, const double newTP, const double dir)
{
   ClearPosModFailure(ticket);
   int i = GetOrAllocVirtSlot(ticket);
   if(i >= 0)
   {
      g_virtLastMod[i] = env.Clock();
      if(newSL > 0.0 && g_virtSL[i] > 0.0 && (newSL - g_virtSL[i]) * dir >= -1e-9)
         g_virtSL[i] = 0.0;
      if(newTP > 0.0 && g_virtTP[i] > 0.0 && (g_virtTP[i] - newTP) * dir >= -1e-9)
         g_virtTP[i] = 0.0;
   }
}

// *fu6385 (0xf0410..0xf0850): throttle small (<0.3) or frequent (<10s) SL/TP tightenings into virtual SL/TP
bool ShouldDeferTightenToVirt(const ulong ticket, const double sl, const double tp)
{
   if(!env.SelectPosition(ticket)) return false;
   bool isBuy = ((ENUM_POSITION_TYPE)env.PositionInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
   double dir = isBuy ? 1.0 : -1.0;
   double curSL = env.PositionDouble(POSITION_SL);
   double curTP = env.PositionDouble(POSITION_TP);

   bool widenOrInitSL = (sl > 0.0 && (curSL <= 0.0 || (sl - curSL) * dir < -1e-9)) || (sl <= 0.0 && curSL > 0.0);
   bool widenOrInitTP = (tp > 0.0 && (curTP <= 0.0 || (tp - curTP) * dir > 1e-9)) || (tp <= 0.0 && curTP > 0.0);
   if(widenOrInitSL || widenOrInitTP)
      return false;

   bool tightSL = (sl > 0.0 && (sl - curSL) * dir > 1e-9);
   bool tightTP = (tp > 0.0 && (curTP - tp) * dir > 1e-9);
   if(!tightSL && !tightTP)
      return false;

   double slStep = tightSL ? ((sl - curSL) * dir) : 0.0;
   double tpStep = tightTP ? ((curTP - tp) * dir) : 0.0;
   int slot = GetOrAllocVirtSlot(ticket);
   if(slot < 0)
      return false;

   datetime now = env.Clock();
   if(CountRequests24h() <= 1499 && MathMax(slStep, tpStep) >= 0.3 - 1e-9 && (long)(now - g_virtLastMod[slot]) >= 10)
      return false;

   if(tightSL && (g_virtSL[slot] <= 0.0 || (sl - g_virtSL[slot]) * dir > 0.0))
      g_virtSL[slot] = sl;
   if(tightTP && (g_virtTP[slot] <= 0.0 || (g_virtTP[slot] - tp) * dir > 0.0))
      g_virtTP[slot] = tp;
   return true;
}

//+------------------------------------------------------------------+
//| Pending Margin Trimmer (*fu6139, 95% free margin cap, 50 passes) |
//+------------------------------------------------------------------+
void PendingMarginTrimmer()
{
   double freeMargin = env.Funds(ACCOUNT_MARGIN_FREE);
   double marginCap  = freeMargin * 0.95;
   for(int sidePass = 0; sidePass < 2; sidePass++)
   {
      for(int iter = 0; iter < 50; iter++)
      {
         double totalSideMargin = 0.0;
         double maxSingleMargin = 0.0;
         ulong  worstTicket = 0;
         int tot = env.PendingCount();
         for(int i = tot - 1; i >= 0; i--)
         {
            ulong tk = env.OrderTicket(i);
            if(tk == 0) continue;
            if(env.OrderString(ORDER_SYMBOL) != _Symbol) continue;
            long mg = env.OrderInteger(ORDER_MAGIC);
            if(mg < g_magicMin || mg > g_magicMax) continue;
            ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)env.OrderInteger(ORDER_TYPE);
            bool match = (sidePass == 0) ? (ot == ORDER_TYPE_BUY_LIMIT || ot == ORDER_TYPE_BUY_STOP)
                                         : (ot == ORDER_TYPE_SELL_LIMIT || ot == ORDER_TYPE_SELL_STOP);
            if(!match) continue;
            double m = 0.0;
            double vol = env.OrderDouble(ORDER_VOLUME_CURRENT);
            double pr  = env.OrderDouble(ORDER_PRICE_OPEN);
            ENUM_ORDER_TYPE calcType = (sidePass == 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
            if(OrderCalcMargin(calcType, _Symbol, vol, pr, m) && m > 0.0)
            {
               totalSideMargin += m;
               if(m > maxSingleMargin)
               {
                  maxSingleMargin = m;
                  worstTicket = tk;
               }
            }
         }
         if(worstTicket == 0 || marginCap >= totalSideMargin) break;
         MqlTradeRequest req; ZeroMemory(req);
         MqlTradeResult  res; ZeroMemory(res);
         req.action = TRADE_ACTION_REMOVE;
         req.order  = worstTicket;
         if(!env.Submit(req, res)) break;
      }
   }
}

//+------------------------------------------------------------------+
//| Helper: Check Symbol is XAU or GOLD (*fu6356)                    |
//+------------------------------------------------------------------+
bool IsXauOrGoldSymbol(const string sym)
{
   string up = sym;
   StringToUpper(up);
   return (StringFind(up, "XAU") >= 0 || StringFind(up, "GOLD") >= 0);
}

//+------------------------------------------------------------------+
//| Helper: Floor/Round Lot to Step / Min / Max (*fu6280)            |
//+------------------------------------------------------------------+
double RoundLot(const string sym, const double lot)
{
   double vmin  = env.SymbolDouble(sym, SYMBOL_VOLUME_MIN);
   double vmax  = env.SymbolDouble(sym, SYMBOL_VOLUME_MAX);
   double vstep = env.SymbolDouble(sym, SYMBOL_VOLUME_STEP);
   if(vstep <= 0.0) vstep = 0.01;
   if(vmin  <= 0.0) vmin  = 0.01;
   if(vmax  <= 0.0) vmax  = 100.0;
   double steps = MathFloor((lot + 1e-9) / vstep);
   double out   = NormalizeDouble(steps * vstep, 2);
   if(out < vmin) out = vmin;
   if(out > vmax) out = vmax;
   return out;
}

//+------------------------------------------------------------------+
//| Helper: Adjusted Account Balance for Sizing (*fu6442)            |
//+------------------------------------------------------------------+
double GetAdjustedBalance(const bool scaleContract, const bool scaleQuoteToAcctCcy)
{
   double bal = env.Funds(ACCOUNT_BALANCE);
   if(scaleContract)
   {
      double cs = env.SymbolDouble(_Symbol, SYMBOL_TRADE_CONTRACT_SIZE);
      if(cs > 0.0 && MathAbs(cs - 100.0) > 1e-6)
         bal *= (100.0 / cs);
   }
   if(scaleQuoteToAcctCcy)
   {
      string acctCcy   = AccountInfoString(ACCOUNT_CURRENCY);
      string profitCcy = SymbolInfoString(_Symbol, SYMBOL_CURRENCY_PROFIT);
      if(acctCcy != profitCcy)
      {
         double tv = env.SymbolDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
         double ts = env.SymbolDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
         double cs = env.SymbolDouble(_Symbol, SYMBOL_TRADE_CONTRACT_SIZE);
         if(tv > 0.0 && ts > 0.0 && cs > 0.0)
         {
            double ratio = tv / (ts * cs);
            if(ratio > 0.0)
               bal /= ratio;
         }
      }
   }
   return bal;
}

//+------------------------------------------------------------------+
//| Helper: Randomize Lot & Price when PropRandom Active (*fu6349/50)|
//+------------------------------------------------------------------+
double ApplyPropRandomLot(const string sym, const double lots)
{
   if(g_randLotJitterPct == 0.0)
      return lots;
   double vmin  = env.SymbolDouble(sym, SYMBOL_VOLUME_MIN);
   double vmax  = env.SymbolDouble(sym, SYMBOL_VOLUME_MAX);
   double vstep = env.SymbolDouble(sym, SYMBOL_VOLUME_STEP);
   double effStep = (vstep > 0.0) ? vstep : 0.01;
   double r = 2.0 * ((double)MathRand() / 32767.0) - 1.0;
   double raw = lots * (1.0 + r * g_randLotJitterPct);
   double rounded = MathRound(raw / effStep) * effStep;
   double clamped = MathMax(vmin, rounded);
   if(vmax > 0.0) clamped = MathMin(vmax, clamped);
   return NormalizeDouble(clamped, 2);
}

double ApplyPropRandomPrice(const string sym, const double price, const bool isBuy)
{
   if(g_randPriceJitter == 0.0)
      return price;
   int digits = (int)env.SymbolInteger(sym, SYMBOL_DIGITS);
   double r = 2.0 * ((double)MathRand() / 32767.0) - 1.0;
   double cand = NormalizeDouble(price + r * g_randPriceJitter, digits);
   long stops = env.SymbolInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
   double pt  = env.SymbolDouble(sym, SYMBOL_POINT);
   double minDist = (double)stops * pt;
   if(isBuy)
   {
      double ask = env.SymbolDouble(sym, SYMBOL_ASK);
      if(cand <= ask + minDist) return price;
   }
   else
   {
      double bid = env.SymbolDouble(sym, SYMBOL_BID);
      if(cand >= bid - minDist) return price;
   }
   return cand;
}

//+------------------------------------------------------------------+
//| Helper: Full Trade Session Check (*fu6441)                       |
//+------------------------------------------------------------------+
bool IsTradeSessionOpen(const string sym)
{
   if(env.SymbolInteger(sym, SYMBOL_TRADE_MODE) != SYMBOL_TRADE_MODE_FULL)
      return false;
   MqlDateTime dt;
   TimeToStruct(env.Clock(), dt);
   int secOfDay = dt.hour * 3600 + dt.min * 60 + dt.sec;
   datetime sFrom = 0, sTo = 0;
   for(uint idx = 0; idx < 8; idx++)
   {
      if(!SymbolInfoSessionTrade(sym, (ENUM_DAY_OF_WEEK)dt.day_of_week, idx, sFrom, sTo))
         return false;
      if(secOfDay >= (int)sFrom && secOfDay < (int)sTo)
         return true;
   }
   return false;
}

//+------------------------------------------------------------------+
//| Helper: Market-Closed 60s Cooldown (*fu6365 / *fu6345)           |
//+------------------------------------------------------------------+
void RecordTradeRetcodeForCooldown(const uint retcode)
{
   if(g_marketClosedGuard && retcode == TRADE_RETCODE_MARKET_CLOSED)
      g_marketClosedUntil = env.Clock() + 60;
}

bool IsInMarketClosedCooldown()
{
   if(!g_marketClosedGuard || g_marketClosedUntil <= 0)
      return false;
   return (env.Clock() < g_marketClosedUntil);
}

void RecordClosedTicket(const ulong ticket)
{
   int n = ArraySize(g_closedTickets);
   if(n > 4096)
   {
      ArrayRemove(g_closedTickets, 0, 2048);
      n = ArraySize(g_closedTickets);
   }
   ArrayResize(g_closedTickets, n + 1);
   g_closedTickets[n] = ticket;
}

//+------------------------------------------------------------------+
//| Symbol Stops & Freeze Guard (*fu6357)                            |
//| Note: non-gold 0.2% floor applies ONLY when !IsXauOrGoldSymbol   |
//+------------------------------------------------------------------+
bool CheckPositionStopsFreeze(const ulong ticket)
{
   if(!env.SelectPosition(ticket))
      return false;
   string sym = env.PositionString(POSITION_SYMBOL);
   double pt  = env.SymbolDouble(sym, SYMBOL_POINT);
   double bid = env.SymbolDouble(sym, SYMBOL_BID);
   double ask = env.SymbolDouble(sym, SYMBOL_ASK);
   long stopsLvl  = env.SymbolInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
   long freezeLvl = env.SymbolInteger(sym, SYMBOL_TRADE_FREEZE_LEVEL);

   double distPts = (double)MathMax(stopsLvl, freezeLvl);
   double freezeDist = distPts * pt;
   if(!IsXauOrGoldSymbol(sym) && bid > 0.0)
   {
      double nonGoldMin = MathMax(3.0 * (ask - bid), 0.002 * bid);
      freezeDist = MathMax(freezeDist, nonGoldMin);
   }
   if(freezeDist <= 0.0)
      return false;

   ENUM_POSITION_TYPE ptType = (ENUM_POSITION_TYPE)env.PositionInteger(POSITION_TYPE);
   double mktPrice = (ptType == POSITION_TYPE_BUY) ? bid : ask;
   double sl = env.PositionDouble(POSITION_SL);
   double tp = env.PositionDouble(POSITION_TP);

   if(sl > 0.0 && MathAbs(mktPrice - sl) <= freezeDist)
      return true;
   if(tp > 0.0 && MathAbs(mktPrice - tp) <= freezeDist)
      return true;
   return false;
}

//+------------------------------------------------------------------+
//| Helper: Direct Position Close & Pending Delete (*fu6390/*fu6392) |
//+------------------------------------------------------------------+
bool ClosePositionDirect(const ulong ticket, const bool propGuard = false)
{
   if(!env.SelectPosition(ticket))
      return false;
   if(!propGuard && (!IsTradeSessionOpen(_Symbol) || IsInMarketClosedCooldown() || CheckPositionStopsFreeze(ticket)))
      return false;
   ENUM_POSITION_TYPE ptype = (ENUM_POSITION_TYPE)env.PositionInteger(POSITION_TYPE);
   double vol = env.PositionDouble(POSITION_VOLUME);
   MqlTradeRequest req;
   MqlTradeResult  res;
   ZeroMemory(req);
   ZeroMemory(res);
   req.action       = TRADE_ACTION_DEAL;
   req.symbol       = env.PositionString(POSITION_SYMBOL);
   req.position     = ticket;
   req.volume       = vol;
   req.type         = (ptype != POSITION_TYPE_BUY) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   req.price        = (ptype != POSITION_TYPE_BUY) ? env.SymbolDouble(_Symbol, SYMBOL_ASK)
                                                   : env.SymbolDouble(_Symbol, SYMBOL_BID);
   req.deviation    = propGuard ? 9000 : 50;
   if(propGuard)
      req.comment = env.PositionString(POSITION_COMMENT);
   long fillFlags   = env.SymbolInteger(_Symbol, SYMBOL_FILLING_MODE);
   if((fillFlags & SYMBOL_FILLING_IOC) != 0)
      req.type_filling = ORDER_FILLING_IOC;
   else if((fillFlags & SYMBOL_FILLING_FOK) != 0)
      req.type_filling = ORDER_FILLING_FOK;
   else
      req.type_filling = ORDER_FILLING_RETURN;
   req.magic        = env.PositionInteger(POSITION_MAGIC);
   bool ok = env.Submit(req, res);
   RecordTradeRequest();
   if(ok)
      RecordClosedTicket(ticket);
   else
      RecordTradeRetcodeForCooldown(res.retcode);
   return ok;
}

bool DeleteOrderDirect(const ulong ticket)
{
   if(IsInMarketClosedCooldown())
   {
      RecordClosedTicket(ticket);
      return false;
   }
   if(!IsTradeSessionOpen(_Symbol))
   {
      RecordTradeRetcodeForCooldown(TRADE_RETCODE_MARKET_CLOSED);
      if(env.SelectPending(ticket))
         RecordClosedTicket(ticket);
      return true;
   }
   MqlTradeRequest req;
   MqlTradeResult  res;
   ZeroMemory(req);
   ZeroMemory(res);
   req.action = TRADE_ACTION_REMOVE;
   req.order  = ticket;
   bool ok = env.Submit(req, res);
   if(ok)
      return true;
   RecordTradeRetcodeForCooldown(res.retcode);
   if(env.SelectPending(ticket))
      RecordClosedTicket(ticket);
   return false;
}

//+------------------------------------------------------------------+
//| Helper: Check Count at Same Entry Price (*fu6351)                |
//+------------------------------------------------------------------+
int CountAtSamePrice(const string sym, const bool isBuy, const double targetPrice)
{
   int cnt = 0;
   for(int i = env.PendingCount() - 1; i >= 0; i--)
   {
      ulong t = env.OrderTicket(i);
      if(t == 0) continue;
      if(env.OrderString(ORDER_SYMBOL) != sym) continue;
      long magic = env.OrderInteger(ORDER_MAGIC);
      if(magic < g_magicMin || magic > g_magicMax) continue;
      ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)env.OrderInteger(ORDER_TYPE);
      if(isBuy)
      {
         if(ot != ORDER_TYPE_BUY_LIMIT && ot != ORDER_TYPE_BUY_STOP) continue;
      }
      else
      {
         if(ot != ORDER_TYPE_SELL_LIMIT && ot != ORDER_TYPE_SELL_STOP) continue;
      }
      if(MathAbs(env.OrderDouble(ORDER_PRICE_OPEN) - targetPrice) <= 1.0)
         cnt++;
   }
   for(int i = env.OpenCount() - 1; i >= 0; i--)
   {
      ulong t = env.PositionTicket(i);
      if(t == 0) continue;
      if(env.PositionString(POSITION_SYMBOL) != sym) continue;
      long magic = env.PositionInteger(POSITION_MAGIC);
      if(magic < g_magicMin || magic > g_magicMax) continue;
      ENUM_POSITION_TYPE pt = (ENUM_POSITION_TYPE)env.PositionInteger(POSITION_TYPE);
      if((pt == POSITION_TYPE_BUY) != isBuy) continue;
      if(MathAbs(env.PositionDouble(POSITION_PRICE_OPEN) - targetPrice) <= 1.0)
         cnt++;
   }
   return cnt;
}

bool HasNearbyOrderAtPrice(const int side, const double targetPrice)
{
   for(int i = env.PendingCount() - 1; i >= 0; i--)
   {
      ulong t = env.OrderTicket(i);
      if(t == 0) continue;
      if(env.OrderString(ORDER_SYMBOL) != _Symbol) continue;
      long magic = env.OrderInteger(ORDER_MAGIC);
      if(magic < g_baseMagic || magic > g_baseMagic + 80) continue;
      ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)env.OrderInteger(ORDER_TYPE);
      int masked = ((int)ot) & (~4);
      if((side == 0 && masked != 0) || (side == 1 && masked != 1)) continue;
      double p = env.OrderDouble(ORDER_PRICE_OPEN);
      if(p == 0.0) p = env.OrderDouble(ORDER_PRICE_CURRENT);
      if(MathAbs(p - targetPrice) <= g_deOverlapPriceTol)
         return true;
   }
   for(int i = env.OpenCount() - 1; i >= 0; i--)
   {
      ulong t = env.PositionTicket(i);
      if(t == 0) continue;
      if(env.PositionString(POSITION_SYMBOL) != _Symbol) continue;
      long magic = env.PositionInteger(POSITION_MAGIC);
      if(magic < g_baseMagic || magic > g_baseMagic + 80) continue;
      ENUM_POSITION_TYPE pt = (ENUM_POSITION_TYPE)env.PositionInteger(POSITION_TYPE);
      if((side == 0 && pt != POSITION_TYPE_BUY) || (side == 1 && pt != POSITION_TYPE_SELL)) continue;
      double p = env.PositionDouble(POSITION_PRICE_OPEN);
      if(MathAbs(p - targetPrice) <= g_deOverlapPriceTol)
         return true;
   }
   return false;
}

//+------------------------------------------------------------------+
//| Helper: Check Money/Free Margin for Order (*fu6353)              |
//+------------------------------------------------------------------+
bool CheckMoneyForTrade(const string sym, const double lot, const ENUM_ORDER_TYPE orderType)
{
   MqlTick tick;
   if(!env.QuoteTick(sym, tick))
      return false;
   ENUM_ORDER_TYPE mktCalcType = (orderType == ORDER_TYPE_SELL || orderType == ORDER_TYPE_SELL_LIMIT || orderType == ORDER_TYPE_SELL_STOP)
                                 ? ORDER_TYPE_SELL : ORDER_TYPE_BUY;
   double refPrice = (mktCalcType == ORDER_TYPE_SELL) ? tick.bid : tick.ask;
   double reqMargin = 0.0;
   if(!OrderCalcMargin(mktCalcType, sym, lot, refPrice, reqMargin))
      return false;

   if(g_pendingMarginMode)
   {
      double buyPendingMargin  = 0.0;
      double sellPendingMargin = 0.0;
      for(int i = env.PendingCount() - 1; i >= 0; i--)
      {
         ulong t = env.OrderTicket(i);
         if(t == 0) continue;
         if(env.OrderString(ORDER_SYMBOL) != sym) continue;
         long magic = env.OrderInteger(ORDER_MAGIC);
         if(magic < g_magicMin || magic > g_magicMax) continue;
         ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)env.OrderInteger(ORDER_TYPE);
         if((int)ot < 2) continue;
         double p = env.OrderDouble(ORDER_PRICE_OPEN);
         if(p == 0.0) p = env.OrderDouble(ORDER_PRICE_CURRENT);
         double v = env.OrderDouble(ORDER_VOLUME_CURRENT);
         ENUM_ORDER_TYPE calcType = (ot == ORDER_TYPE_BUY_LIMIT || ot == ORDER_TYPE_BUY_STOP)
                                    ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
         double m = 0.0;
         if(OrderCalcMargin(calcType, sym, v, p, m))
         {
            if(calcType == ORDER_TYPE_BUY) buyPendingMargin  += m;
            else                           sellPendingMargin += m;
         }
      }
      bool newIsBuy = (mktCalcType == ORDER_TYPE_BUY);
      double buyCommitted  = buyPendingMargin  + (newIsBuy  ? reqMargin : 0.0);
      double sellCommitted = sellPendingMargin + (!newIsBuy ? reqMargin : 0.0);
      double committed = MathMax(buyCommitted, sellCommitted);
      return (env.Funds(ACCOUNT_MARGIN_FREE) >= committed);
   }

   double existingMargin = 0.0;
   for(int i = env.PendingCount() - 1; i >= 0; i--)
   {
      ulong t = env.OrderTicket(i);
      if(t == 0 || env.OrderString(ORDER_SYMBOL) != sym) continue;
      ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)env.OrderInteger(ORDER_TYPE);
      double p = env.OrderDouble(ORDER_PRICE_OPEN);
      if(p == 0.0) p = env.OrderDouble(ORDER_PRICE_CURRENT);
      double v = env.OrderDouble(ORDER_VOLUME_CURRENT);
      ENUM_ORDER_TYPE calcType = (ot == ORDER_TYPE_BUY || ot == ORDER_TYPE_BUY_LIMIT || ot == ORDER_TYPE_BUY_STOP)
                                 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      double m = 0.0;
      if(OrderCalcMargin(calcType, sym, v, p, m))
         existingMargin += m;
   }
   for(int i = env.OpenCount() - 1; i >= 0; i--)
   {
      ulong t = env.PositionTicket(i);
      if(t == 0 || env.PositionString(POSITION_SYMBOL) != sym) continue;
      ENUM_POSITION_TYPE pt = (ENUM_POSITION_TYPE)env.PositionInteger(POSITION_TYPE);
      double p = env.PositionDouble(POSITION_PRICE_OPEN);
      double v = env.PositionDouble(POSITION_VOLUME);
      ENUM_ORDER_TYPE calcType = (pt == POSITION_TYPE_BUY) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      double m = 0.0;
      if(OrderCalcMargin(calcType, sym, v, p, m))
         existingMargin += m;
   }
   return (env.Funds(ACCOUNT_EQUITY) >= reqMargin + existingMargin);
}

//+------------------------------------------------------------------+
//| Position SL/TP Modify (*fu6389 [0xd6d10..0xd7511])               |
//+------------------------------------------------------------------+
bool CoreModifyPositionSLTP(const ulong ticket, const double slIn, const double tpIn, const bool skipVirtDefer = false)
{
   if(!env.SelectPosition(ticket)) return false;
   string sym = env.PositionString(POSITION_SYMBOL);
   int digits = (int)env.SymbolInteger(sym, SYMBOL_DIGITS);
   double sl = (slIn > 0.0) ? NormalizeDouble(slIn, digits) : 0.0;
   double tp = (tpIn > 0.0) ? NormalizeDouble(tpIn, digits) : 0.0;

   double curSL = NormalizeDouble(env.PositionDouble(POSITION_SL), digits);
   double curTP = NormalizeDouble(env.PositionDouble(POSITION_TP), digits);
   if(MathAbs(curSL - sl) < 1e-9 && MathAbs(curTP - tp) < 1e-9)
      return true;

   if(!IsTradeSessionOpen(sym))        return false;
   if(IsInMarketClosedCooldown())      return false;
   if(IsPosInModBackoff(ticket))       return false;
   if(CheckPositionStopsFreeze(ticket)) return false;

   bool isBuy = ((ENUM_POSITION_TYPE)env.PositionInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
   double dir = isBuy ? 1.0 : -1.0;
   if(g_marketClosedGuard && sl > 0.0)
   {
      double pt = env.SymbolDouble(sym, SYMBOL_POINT);
      long stopsLvl = env.SymbolInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
      double minDist = (double)stopsLvl * pt;
      double bid = env.SymbolDouble(sym, SYMBOL_BID);
      double ask = env.SymbolDouble(sym, SYMBOL_ASK);
      if(isBuy  && sl >= bid - minDist) return false;
      if(!isBuy && sl <= ask + minDist) return false;
   }

   if(!skipVirtDefer && ShouldDeferTightenToVirt(ticket, sl, tp))
      return true;

   MqlTradeRequest req;
   MqlTradeResult  res;
   ZeroMemory(req);
   ZeroMemory(res);
   req.action   = TRADE_ACTION_SLTP;
   req.position = ticket;
   req.symbol   = sym;
   req.sl       = sl;
   req.tp       = tp;
   req.magic    = env.PositionInteger(POSITION_MAGIC);
   bool ok = env.Submit(req, res);
   RecordTradeRequest();
   if(ok)
   {
      ClearVirtOnRealModify(ticket, sl, tp, dir);
      return true;
   }
   RecordTradeRetcodeForCooldown(res.retcode);
   RecordPosModFailure(ticket);
   return false;
}

//+------------------------------------------------------------------+
//| PropGuard Rollover Day, Holidays, Persistence & Checks (*fu6140) |
//+------------------------------------------------------------------+
long GetPropRolloverDayIndex()
{
   datetime cur = env.Clock();
   if(env.Environment(MQL_TESTER) != 0)
      return (long)(cur / 86400);

   datetime gmt = env.ClockGMT();
   MqlDateTime dt;
   TimeToStruct(gmt, dt);
   int yr = dt.year;

   long baseDays = (long)yr * 365 + (yr / 4) - (yr / 100) + (yr / 400);
   long marDays  = baseDays - 719437;
   MqlDateTime marTmp;
   TimeToStruct((datetime)((marDays - 1) * 86400), marTmp);
   datetime marSwitch = (datetime)(marDays * 86400 - (long)marTmp.day_of_week * 86400 - 82800);

   long novDays  = baseDays - 719223;
   MqlDateTime novTmp;
   TimeToStruct((datetime)((novDays - 1) * 86400), novTmp);
   datetime novSwitch = (datetime)(novDays * 86400 - (long)novTmp.day_of_week * 86400 - 82800);

   long offsetSec = (gmt >= marSwitch && gmt < novSwitch) ? 7200 : 3600;
   return (long)((gmt + offsetSec) / 86400);
}

int GetSessionCloseSec(const int dow)
{
   int maxClose = 0;
   for(uint s = 0; s < 10; s++)
   {
      datetime sFrom = 0, sTo = 0;
      if(!SymbolInfoSessionTrade(_Symbol, (ENUM_DAY_OF_WEEK)dow, s, sFrom, sTo))
         break;
      int tod = (int)((long)sTo % 86400);
      if(tod == 0) tod = 86400;
      if(tod > maxClose) maxClose = tod;
   }
   return (maxClose > 0) ? maxClose : 79200;
}

bool IsGoodFridayOrHoliday(const MqlDateTime &ts, const int tod, const int closeSec)
{
   if(ts.mon == 12 && (ts.day == 24 || ts.day == 31))
      return (tod > 57599);
   if(ts.mon == 11 && ts.day_of_week == 5 && ts.day >= 23 && ts.day <= 29)
      return (tod > 57599);

   int y = ts.year;
   int a = y % 19;
   int b = y / 100;
   int c = y % 100;
   int d = b / 4;
   int e = b % 4;
   int f = (b + 8) / 25;
   int g = (b - f + 1) / 3;
   int h = (19 * a + b - d - g + 15) % 30;
   int i = c / 4;
   int k = c % 4;
   int l = (32 + 2 * e + 2 * i - h - k) % 7;
   int m = (a + 11 * h + 22 * l) / 451;
   int em = (h + l - 7 * m + 114) / 31;
   int ed = ((h + l - 7 * m + 114) % 31) + 1;
   MqlDateTime es; ZeroMemory(es);
   es.year = y; es.mon = em; es.day = ed;
   datetime gfTime = StructToTime(es) - 2 * 86400;
   MqlDateTime gf;
   TimeToStruct(gfTime, gf);
   if(ts.mon == gf.mon && ts.day == gf.day && tod >= (closeSec - 1800))
      return true;
   return false;
}

void PropGuardSaveGVs()
{
   if(env.Environment(MQL_TESTER) != 0 || g_pgPrefix == "")
      return;
   GlobalVariableSet(g_pgPrefix + "start",  g_propStartBal);
   GlobalVariableSet(g_pgPrefix + "halt",   (double)g_propStopReason);
   GlobalVariableSet(g_pgPrefix + "haltat", (double)g_propHaltTime);
   GlobalVariableSet(g_pgPrefix + "day",    (double)g_propDayIdx);
   GlobalVariableSet(g_pgPrefix + "daybase",g_propDayBase);
   GlobalVariableSet(g_pgPrefix + "sig",    g_propBaseBal);
   GlobalVariableSet(g_pgPrefix + "ddsig",  g_propPeakBal);
   GlobalVariableSet(g_pgPrefix + "peak",   g_propLastTrackedBal);
   GlobalVariableSet(g_pgPrefix + "ddbsig", (double)g_propLastHistTime);
}

void PropGuardInitState()
{
   double bal = env.Funds(ACCOUNT_BALANCE);
   double eq  = env.Funds(ACCOUNT_EQUITY);
   g_propStartBal       = bal;
   g_propBaseBal        = bal;
   g_propDayBase        = MathMax(bal, eq);
   g_propPeakBal        = MathMax(bal, eq);
   g_propPeakEquity     = g_propPeakBal;
   g_propLastTrackedBal = bal;
   g_propLastHistTime   = env.Clock();
   g_propLastDealTicket = 0;
   // The starting balance already includes deals booked before attachment.
   if(env.SelectHistory(0, g_propLastHistTime + 60))
   {
      int count = env.DealCount();
      for(int i = 0; i < count; i++)
      {
         ulong ticket = env.DealTicket(i);
         if(ticket > g_propLastDealTicket)
            g_propLastDealTicket = ticket;
      }
   }
   g_propDayIdx         = GetPropRolloverDayIndex();
   g_propDayStartTime   = env.Clock();

   if(env.Environment(MQL_TESTER) != 0)
      return;

   long login = AccountInfoInteger(ACCOUNT_LOGIN);
   g_pgPrefix = StringFormat("PG_%I64d_%d_", login, g_baseMagic);
   if(GlobalVariableCheck(g_pgPrefix + "start"))
      g_propStartBal = GlobalVariableGet(g_pgPrefix + "start");
   if(GlobalVariableCheck(g_pgPrefix + "halt"))
      g_propStopReason = (int)GlobalVariableGet(g_pgPrefix + "halt");
   if(GlobalVariableCheck(g_pgPrefix + "haltat"))
      g_propHaltTime = (datetime)((long)GlobalVariableGet(g_pgPrefix + "haltat"));
   if(GlobalVariableCheck(g_pgPrefix + "day"))
      g_propDayIdx = (long)GlobalVariableGet(g_pgPrefix + "day");
   if(GlobalVariableCheck(g_pgPrefix + "daybase"))
      g_propDayBase = GlobalVariableGet(g_pgPrefix + "daybase");
   if(GlobalVariableCheck(g_pgPrefix + "sig"))
      g_propBaseBal = GlobalVariableGet(g_pgPrefix + "sig");
   if(GlobalVariableCheck(g_pgPrefix + "ddsig"))
      g_propPeakBal = GlobalVariableGet(g_pgPrefix + "ddsig");
   if(GlobalVariableCheck(g_pgPrefix + "peak"))
      g_propLastTrackedBal = GlobalVariableGet(g_pgPrefix + "peak");
   if(GlobalVariableCheck(g_pgPrefix + "ddbsig"))
      g_propLastHistTime = (datetime)((long)GlobalVariableGet(g_pgPrefix + "ddbsig"));
   PropGuardSaveGVs();
}

int PropGuardFlatten(const bool closeOpenPositions, int &closedPositionsOut)
{
   closedPositionsOut = 0;
   int removedPending = 0;
   long magicLo = g_baseMagic;
   long magicHi = g_baseMagic + 80;

   for(int i = env.PendingCount() - 1; i >= 0; i--)
   {
      ulong t = env.OrderTicket(i);
      if(t == 0 || env.OrderString(ORDER_SYMBOL) != _Symbol) continue;
      long m = env.OrderInteger(ORDER_MAGIC);
      if(m < magicLo || m > magicHi) continue;
      if(env.DeletePending(t))
         removedPending++;
   }
   if(closeOpenPositions)
   {
      for(int i = env.OpenCount() - 1; i >= 0; i--)
      {
         ulong t = env.PositionTicket(i);
         if(t == 0 || env.PositionString(POSITION_SYMBOL) != _Symbol) continue;
         long m = env.PositionInteger(POSITION_MAGIC);
         if(m < magicLo || m > magicHi) continue;
         if(ClosePositionDirect(t, true))
            closedPositionsOut++;
      }
   }
   return removedPending;
}

void TriggerPropGuardStop(const int reason, const double metricPct)
{
   g_propStopReason = reason;
   g_propHaltTime   = env.Clock();
   bool forceClose = (InpPropCloseAll || reason == 3 || reason == 4);
   int closedCnt = 0;
   int removedCnt = PropGuardFlatten(forceClose, closedCnt);
   PropGuardSaveGVs();
   if(!env.Historical())ExportPropStop(reason,metricPct,g_propDayBase);
   if(InpShowLogs)
   {
      PrintFormat("[PropGuard] STOP reason=%d (%.2f%%). Closed=%d, Removed=%d",
                  reason, metricPct, closedCnt, removedCnt);
   }
}

void CheckPropGuardFull()
{
   bool anyGuard = (InpPropDailyLoss > 0.0 || InpPropMaxLoss > 0.0 ||
                    InpPropMaxDD > 0.0 || InpPropMaxDDBal > 0.0 || InpPropFTMO);
   if(env.Historical() || !anyGuard)
      return;

   datetime now = env.Clock();
   if(now <= 0)
      return;

   long dayIdx = GetPropRolloverDayIndex();
   double bal  = env.Funds(ACCOUNT_BALANCE);
   double eq   = env.Funds(ACCOUNT_EQUITY);

   if(dayIdx != g_propDayIdx)
   {
      g_propDayBase = MathMax(bal, eq);
      g_propDayIdx  = dayIdx;
      PropGuardSaveGVs();

      if(g_propStopReason == 1)
      {
         g_propStopReason = 0;
         g_propHaltTime   = 0;
         PropGuardSaveGVs();
         if(InpShowLogs) Print("[PropGuard] trading again (a new day)");
      }
      else if(g_propStopReason == 4)
      {
         MqlDateTime ts;
         TimeToStruct(now, ts);
         bool isWknd = (ts.day_of_week == 0 || ts.day_of_week == 6);
         int tod = ts.hour * 3600 + ts.min * 60 + ts.sec;
         int closeSec = GetSessionCloseSec(ts.day_of_week);
         bool holiday = (!isWknd && InpPropFTMO && ts.day_of_week != 5 && IsGoodFridayOrHoliday(ts, tod, closeSec));
         bool friClose = (ts.day_of_week == 5 && InpPropFTMO && tod >= GetSessionCloseSec(5) - 1800);
         if(!isWknd && !holiday && !friClose)
         {
            g_propStopReason = 0;
            g_propHaltTime   = 0;
            PropGuardSaveGVs();
            if(InpShowLogs) Print("[PropGuard] trading again (a new week)");
         }
      }
   }

   if(bal != g_propLastTrackedBal && g_propLastHistTime > 0)
   {
      g_propLastTrackedBal = bal;
      if(env.SelectHistory(g_propLastHistTime, now + 60))
      {
         int dtot = env.DealCount();
         for(int i = 0; i < dtot; i++)
         {
            ulong tk = env.DealTicket(i);
            if(tk == 0 || tk <= g_propLastDealTicket) continue;
            if(env.DealInteger(tk, DEAL_TYPE) == DEAL_TYPE_BALANCE)
            {
               double prof = env.DealDouble(tk, DEAL_PROFIT);
               g_propBaseBal += prof;
               g_propLastDealTicket = tk;
               PropGuardSaveGVs();
            }
         }
      }
   }

   if(bal > g_propPeakBal)
   {
      g_propPeakBal = bal;
      PropGuardSaveGVs();
   }
   if(g_propStopReason != 0)
      return;

   double pct = (g_propActionPct <= 0.0 || g_propActionPct > 100.0) ? 0.9 : (g_propActionPct / 100.0);

   if(InpPropMaxDD > 0.0 && g_propPeakBal > 0.0)
   {
      double lim = (InpPropMaxDD * g_propPeakBal / 100.0) * pct;
      if((g_propPeakBal - eq) >= lim)
      {
         TriggerPropGuardStop(5, ((g_propPeakBal - eq) / g_propPeakBal) * 100.0);
         return;
      }
   }

   if(InpPropMaxDDBal > 0.0 && bal > 0.0)
   {
      double lim = (InpPropMaxDDBal * bal / 100.0) * pct;
      if((bal - eq) >= lim)
      {
         TriggerPropGuardStop(6, ((bal - eq) / bal) * 100.0);
         return;
      }
   }

   double maxLossPct = InpPropFTMO ? MathMax(10.0, InpPropMaxLoss) : InpPropMaxLoss;
   if(maxLossPct > 0.0 && g_propBaseBal > 0.0)
   {
      double lim = (maxLossPct * g_propBaseBal / 100.0) * pct;
      if((g_propBaseBal - eq) >= lim)
      {
         TriggerPropGuardStop(2, ((g_propBaseBal - eq) / g_propBaseBal) * 100.0);
         return;
      }
   }

   double dailyLossPct = InpPropFTMO ? MathMax(5.0, InpPropDailyLoss) : InpPropDailyLoss;
   if(dailyLossPct > 0.0 && g_propDayBase > 0.0)
   {
      double refBase = (g_propBaseBal > 0.0) ? MathMin(g_propDayBase, g_propBaseBal) : g_propDayBase;
      double lim = (dailyLossPct * refBase / 100.0) * pct;
      if((g_propDayBase - eq) >= lim)
      {
         TriggerPropGuardStop(1, ((g_propDayBase - eq) / g_propDayBase) * 100.0);
         return;
      }
   }

   if(InpPropFTMO)
   {
      MqlDateTime ts;
      TimeToStruct(now, ts);
      int tod = ts.hour * 3600 + ts.min * 60 + ts.sec;
      bool haltNow = false;
      if(ts.day_of_week == 0 || ts.day_of_week == 6)
         haltNow = true;
      else if(ts.day_of_week != 5 && IsGoodFridayOrHoliday(ts, tod, GetSessionCloseSec(ts.day_of_week)))
         haltNow = true;
      else if(ts.day_of_week == 5)
      {
         int friClose = GetSessionCloseSec(5);
         if(IsGoodFridayOrHoliday(ts, tod, friClose) || tod >= friClose - 1800)
            haltNow = true;
      }
      if(haltNow)
      {
         TriggerPropGuardStop(4, 0.0);
         return;
      }
   }
}

//+------------------------------------------------------------------+
//| Virtual SL/TP + BE_ARM Manager (*fu904 [0x4518..0x601c])         |
//+------------------------------------------------------------------+
void ManageVirtSLTPAndBE()
{
   datetime now = env.Clock();
   MqlTick tick;
   if(!env.QuoteTick(_Symbol, tick))
      return;
   double pt = env.SymbolDouble(_Symbol, SYMBOL_POINT);
   int digits = (int)env.SymbolInteger(_Symbol, SYMBOL_DIGITS);
   int req24 = CountRequests24h();

   // 1. Virtual SL/TP execution and real-SL/TP promotion
   for(int i = 0; i < MAX_VIRT_SLOTS; i++)
   {
      ulong tk = g_virtTickets[i];
      if(tk == 0) continue;
      if(!env.SelectPosition(tk))
      {
         g_virtTickets[i] = 0;
         g_virtSL[i] = 0.0;
         g_virtTP[i] = 0.0;
         continue;
      }
      if(g_virtSL[i] <= 0.0 && g_virtTP[i] <= 0.0) continue;

      ENUM_POSITION_TYPE ptype = (ENUM_POSITION_TYPE)env.PositionInteger(POSITION_TYPE);
      bool isBuy = (ptype == POSITION_TYPE_BUY);
      double dirMult = isBuy ? 1.0 : -1.0;
      double mktPrice = isBuy ? tick.bid : tick.ask;
      double realSL = env.PositionDouble(POSITION_SL);
      double realTP = env.PositionDouble(POSITION_TP);

      if(g_virtSL[i] > 0.0 && realSL > 0.0 && dirMult * (realSL - g_virtSL[i]) >= -1e-9)
         g_virtSL[i] = 0.0;
      if(g_virtTP[i] > 0.0 && realTP > 0.0 && dirMult * (g_virtTP[i] - realTP) >= -1e-9)
         g_virtTP[i] = 0.0;

      bool hitSL = (g_virtSL[i] > 0.0 && dirMult * (mktPrice - g_virtSL[i]) <= 0.0);
      bool hitTP = (g_virtTP[i] > 0.0 && dirMult * (mktPrice - g_virtTP[i]) >= 0.0);
      if(hitSL || hitTP)
      {
         if((long)(now - g_virtLastCloseTry[i]) >= 2)
         {
            g_virtLastCloseTry[i] = now;
            if(ClosePositionDirect(tk))
            {
               g_virtTickets[i] = 0;
               g_virtSL[i] = 0.0;
               g_virtTP[i] = 0.0;
            }
         }
         continue;
      }

      if(req24 <= 1499 && (g_virtSL[i] > 0.0 || g_virtTP[i] > 0.0))
      {
         double slGap = (g_virtSL[i] > 0.0) ? ((realSL > 0.0) ? dirMult * (g_virtSL[i] - realSL) : 1e9) : 0.0;
         double tpGap = (g_virtTP[i] > 0.0) ? ((realTP > 0.0) ? dirMult * (realTP - g_virtTP[i]) : 1e9) : 0.0;
         if(MathMax(slGap, tpGap) >= 0.3 - 1e-9 && (long)(now - g_virtLastMod[i]) >= 10 &&
            !IsPosInModBackoff(tk) && !IsInMarketClosedCooldown() &&
            IsTradeSessionOpen(_Symbol) && !CheckPositionStopsFreeze(tk))
         {
            double newSL = (g_virtSL[i] > 0.0) ? NormalizeDouble(g_virtSL[i], digits) : realSL;
            double newTP = (g_virtTP[i] > 0.0) ? NormalizeDouble(g_virtTP[i], digits) : realTP;
            CoreModifyPositionSLTP(tk, newSL, newTP, true);
         }
      }
   }

   // 2. BE_ARM on-tick protection (*fu904 [0x4ede..0x6017], magics g_baseMagic .. g_baseMagic + 20)
   g_smoothCoeff = (((g_effSmooth & (~2)) == 1) ? 0.0225 : 0.03);
   if(!InpBeOnTick || g_smoothCoeff <= 0.0 || req24 >= 1500 || !IsTradeSessionOpen(_Symbol))
      return;
   if(tick.bid <= 0.0 || tick.ask <= 0.0)
      return;

   int effMode = (g_activeMode >= 0) ? g_activeMode : Mode;
   long beMagicLo = g_baseMagic;
   long beMagicHi = g_baseMagic + 20;

   if(effMode >= 33 && effMode <= 35)
   {
      bool hasCorePos = false;
      for(int i = env.OpenCount() - 1; i >= 0; i--)
      {
         ulong tk = env.PositionTicket(i);
         if(tk == 0 || env.PositionString(POSITION_SYMBOL) != _Symbol) continue;
         long mg = env.PositionInteger(POSITION_MAGIC);
         if(mg >= beMagicLo && mg <= beMagicHi) { hasCorePos = true; break; }
      }
      if(!hasCorePos) return;
   }

   double minStopDist = (double)env.SymbolInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * pt;
   double lockPct     = MathMax(g_smoothCoeff, 0.02);
   double armBuy      = tick.bid * (1.0 - 5.0 * g_smoothCoeff / 100.0);
   double armSell     = tick.ask * (1.0 + 5.0 * g_smoothCoeff / 100.0);

   for(int i = env.OpenCount() - 1; i >= 0; i--)
   {
      ulong tk = env.PositionTicket(i);
      if(tk == 0 || env.PositionString(POSITION_SYMBOL) != _Symbol) continue;
      long mg = env.PositionInteger(POSITION_MAGIC);
      if(mg < beMagicLo || mg > beMagicHi) continue;

      ENUM_POSITION_TYPE ptype = (ENUM_POSITION_TYPE)env.PositionInteger(POSITION_TYPE);
      double openPr = env.PositionDouble(POSITION_PRICE_OPEN);
      double curSL  = env.PositionDouble(POSITION_SL);
      double curTP  = env.PositionDouble(POSITION_TP);
      if(openPr <= 0.0) continue;

      if(ptype == POSITION_TYPE_BUY)
      {
         if((curSL <= 0.0 || curSL < openPr - 1e-9) && openPr < armBuy)
         {
            double desiredSL = NormalizeDouble(openPr * (1.0 + lockPct / 100.0), digits);
            if(desiredSL <= tick.bid - minStopDist + 1e-9 && (curSL <= 0.0 || desiredSL > curSL + 1e-9))
               CoreModifyPositionSLTP(tk, desiredSL, curTP);
         }
      }
      else if(ptype == POSITION_TYPE_SELL)
      {
         if((curSL <= 0.0 || curSL > openPr + 1e-9) && openPr > armSell)
         {
            double desiredSL = NormalizeDouble(openPr * (1.0 - lockPct / 100.0), digits);
            if(desiredSL >= tick.ask + minStopDist - 1e-9 && (curSL <= 0.0 || desiredSL < curSL - 1e-9))
               CoreModifyPositionSLTP(tk, desiredSL, curTP);
         }
      }
   }
}

//+------------------------------------------------------------------+
//| Tester Validation Trade (*fu6436 [0xb370..0xb9bd])               |
//+------------------------------------------------------------------+
void ExecuteValidationTrade()
{
   if(g_validationDone || env.Environment(MQL_TESTER) == 0)
      return;
   if(g_propStopReason != 0 || !IsTradeSessionOpen(_Symbol))
      return;
   if(CountRequests24h() >= 1500)
      return;

   double vmin = env.SymbolDouble(_Symbol, SYMBOL_VOLUME_MIN);
   if(vmin <= 0.0) vmin = 0.01;
   double lot = RoundLot(_Symbol, vmin);
   if(!CheckMoneyForTrade(_Symbol, lot, ORDER_TYPE_BUY))
      return;

   double pt = env.SymbolDouble(_Symbol, SYMBOL_POINT);
   double ask = env.SymbolDouble(_Symbol, SYMBOL_ASK);
   double bid = env.SymbolDouble(_Symbol, SYMBOL_BID);
   long stopsLvl = env.SymbolInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   double dist = MathMax((double)(stopsLvl + 5), 50.0) * pt;
   int digits = (int)env.SymbolInteger(_Symbol, SYMBOL_DIGITS);

   double sl = NormalizeDouble(bid - dist, digits);
   double tp = NormalizeDouble(ask + dist, digits);

   MqlTradeRequest req; ZeroMemory(req);
   MqlTradeResult  res; ZeroMemory(res);
   req.action       = TRADE_ACTION_DEAL;
   req.symbol       = _Symbol;
   req.volume       = lot;
   req.type         = ORDER_TYPE_BUY;
   req.price        = ask;
   req.sl           = sl;
   req.tp           = tp;
   req.deviation    = 9000;
   req.magic        = g_baseMagic;
   req.comment      = g_tradeComment;
   req.type_filling = ORDER_FILLING_FOK;
   bool sent = env.Submit(req, res);
   RecordTradeRequest();
   if(!sent)
   {
      req.type_filling = ORDER_FILLING_IOC;
      sent = env.Submit(req, res);
      RecordTradeRequest();
      if(!sent)
         RecordTradeRetcodeForCooldown(res.retcode);
   }
   g_validationDone = true;
}

//+------------------------------------------------------------------+
//| Core Warmup / Spread / M15 Extremum Cache & F90 Signals          |
//+------------------------------------------------------------------+
bool HasM15Warmup()
{
   return (env.BarCount(_Symbol, PERIOD_M15) >= 1500);
}

bool SpreadBelowMax(const int maxSpreadPts)
{
   if(maxSpreadPts <= 0) return true;
   return (env.SymbolInteger(_Symbol, SYMBOL_SPREAD) <= maxSpreadPts);
}

double GetHighestM15(const int bars, const string sym)
{
   datetime lastBar = (datetime)env.SeriesInfo(sym, PERIOD_M15, SERIES_LASTBAR_DATE);
   for(int i = 0; i < MAX_HIGHEST_CACHE; i++)
   {
      if(g_highCache[i].bars == bars && g_highCache[i].lastBarTime == lastBar && g_highCache[i].sym == sym)
         return g_highCache[i].val;
   }
   double h[];
   int got = env.Highs(sym, PERIOD_M15, 0, bars, h);
   if(got <= 0) return 0.0;
   int idx = ArrayMaximum(h, 0, WHOLE_ARRAY);
   double val = (idx >= 0) ? h[idx] : 0.0;
   g_highCache[g_highCachePos].sym         = sym;
   g_highCache[g_highCachePos].bars        = bars;
   g_highCache[g_highCachePos].lastBarTime = lastBar;
   g_highCache[g_highCachePos].val         = val;
   g_highCachePos = (g_highCachePos + 1) & 7;
   return val;
}

double GetLowestM15(const int bars, const string sym)
{
   datetime lastBar = (datetime)env.SeriesInfo(sym, PERIOD_M15, SERIES_LASTBAR_DATE);
   for(int i = 0; i < MAX_HIGHEST_CACHE; i++)
   {
      if(g_lowCache[i].bars == bars && g_lowCache[i].lastBarTime == lastBar && g_lowCache[i].sym == sym)
         return g_lowCache[i].val;
   }
   double l[];
   int got = env.Lows(sym, PERIOD_M15, 0, bars, l);
   if(got <= 0) return 0.0;
   int idx = ArrayMinimum(l, 0, WHOLE_ARRAY);
   double val = (idx >= 0) ? l[idx] : 0.0;
   g_lowCache[g_lowCachePos].sym         = sym;
   g_lowCache[g_lowCachePos].bars        = bars;
   g_lowCache[g_lowCachePos].lastBarTime = lastBar;
   g_lowCache[g_lowCachePos].val         = val;
   g_lowCachePos = (g_lowCachePos + 1) & 7;
   return val;
}

double ComputeATRSpikeRatioPct(const ENUM_TIMEFRAMES tf, const int barsAfter, const double divPct)
{
   double sumBase = 0.0;
   for(int b = 2; b < 16; b++)
   {
      double h = env.BarHigh(_Symbol, tf, b - 1);
      double l = env.BarLow(_Symbol, tf, b - 1);
      double c = env.BarClose(_Symbol, tf, b);
      double tr = MathMax(h - l, MathMax(MathAbs(h - c), MathAbs(l - c)));
      sumBase += tr;
   }
   double baseATR14 = sumBase / 14.0;
   int limit = MathMax(3, barsAfter + 2);
   int cnt = 0;
   for(int d = 2; d < limit; d++)
   {
      double s = 0.0;
      for(int k = 0; k < 14; k++)
      {
         int idx = d + k;
         double h = env.BarHigh(_Symbol, tf, idx - 1);
         double l = env.BarLow(_Symbol, tf, idx - 1);
         double c = env.BarClose(_Symbol, tf, idx);
         double tr = MathMax(h - l, MathMax(MathAbs(h - c), MathAbs(l - c)));
         s += tr;
      }
      double atr = s / 14.0;
      if(baseATR14 > atr)
         cnt++;
   }
   if(divPct == 0.0) return 0.0;
   return ((double)cnt / divPct) * 100.0;
}

bool F90SignalM15()
{
   if(env.BarCount(_Symbol, PERIOD_M15) < 230 || env.BarCount(_Symbol, PERIOD_H4) < 60)
      return false;

   double sumM15_50 = 0.0, sumM15_200 = 0.0;
   for(int i = 1; i <= 200; i++)
   {
      double c = env.BarClose(_Symbol, PERIOD_M15, i);
      sumM15_200 += c;
      if(i <= 50) sumM15_50 += c;
   }
   double m15_sma50  = sumM15_50 / 50.0;
   double m15_sma200 = sumM15_200 / 200.0;
   double m15_c1     = env.BarClose(_Symbol, PERIOD_M15, 1);
   double m15_dist   = (m15_sma200 > 0.0) ? ((m15_c1 - m15_sma200) / m15_sma200 * 100.0) : 0.0;
   double m15_atr    = (env.BarCount(_Symbol, PERIOD_M15) >= 514) ? ComputeATRSpikeRatioPct(PERIOD_M15, 500, 500.0) : 0.0;
   bool   bull_ok    = (m15_sma50 <= m15_sma200 && m15_dist <= -0.5 && m15_atr <= 65.0);

   double h4_c1  = env.BarClose(_Symbol, PERIOD_H4, 1);
   double h4_c51 = env.BarClose(_Symbol, PERIOD_H4, 51);
   double h4_mom50 = (h4_c51 > 0.0) ? ((h4_c1 - h4_c51) / h4_c51 * 100.0) : 0.0;
   double sumH4_50 = 0.0;
   for(int i = 1; i <= 50; i++)
      sumH4_50 += env.BarClose(_Symbol, PERIOD_H4, i);
   double h4_sma50  = sumH4_50 / 50.0;
   double h4_dist50 = (h4_sma50 > 0.0) ? ((h4_c1 - h4_sma50) / h4_sma50 * 100.0) : 0.0;
   double h4_atr    = (env.BarCount(_Symbol, PERIOD_H4) >= 264) ? ComputeATRSpikeRatioPct(PERIOD_H4, 250, 250.0) : 0.0;
   bool   bear_ok   = (h4_atr <= 50.0 && h4_mom50 > 0.5 && h4_dist50 >= 0.4);

   return (bull_ok || bear_ok);
}

bool F90SignalH4()
{
   if(env.BarCount(_Symbol, PERIOD_M15) < 230)
      return false;

   double c1  = env.BarClose(_Symbol, PERIOD_M15, 1);
   double c11 = env.BarClose(_Symbol, PERIOD_M15, 11);
   double c51 = env.BarClose(_Symbol, PERIOD_M15, 51);
   double mom10 = (c11 > 0.0) ? ((c1 - c11) / c11 * 100.0) : 0.0;
   double mom50 = (c51 > 0.0) ? ((c1 - c51) / c51 * 100.0) : 0.0;

   double sum200 = 0.0, sum200_prev = 0.0;
   for(int i = 1; i <= 200; i++)
      sum200 += env.BarClose(_Symbol, PERIOD_M15, i);
   for(int i = 21; i <= 220; i++)
      sum200_prev += env.BarClose(_Symbol, PERIOD_M15, i);
   double sma200      = sum200 / 200.0;
   double sma200_prev = sum200_prev / 200.0;
   double slope200    = (sma200 > 0.0) ? ((sma200 - sma200_prev) / sma200 * 100.0) : 0.0;
   double dist200     = (sma200 > 0.0) ? ((c1 - sma200) / sma200 * 100.0) : 0.0;
   double atrSpike    = (env.BarCount(_Symbol, PERIOD_M15) >= 514) ? ComputeATRSpikeRatioPct(PERIOD_M15, 500, 500.0) : 0.0;

   bool c_a = (mom10 > 0.55 && slope200 >= 0.058 && slope200 <= 0.158 && dist200 >= 1.0);
   bool c_b = (mom10 > 0.456 && slope200 >= 0.058 && slope200 <= 0.2 && atrSpike >= 92.0);
   bool c_c = (mom10 > 0.456 && slope200 >= 0.058 && slope200 <= 0.2 && mom50 > 1.0);
   return (c_a || c_b || c_c);
}

//+------------------------------------------------------------------+
//| Core Scaling + Dynamic Level De-Overlap (*fu6415)                |
//+------------------------------------------------------------------+
void CoreUpdateDynamicLevels(SCoreSlot &slot,
                             const int magicOff,
                             const int baseCandles,
                             const double deOverlapStepPct,
                             const double stepMinPct,
                             const bool condRunDeOverlap,
                             const int fallbackMode)
{
   slot.magic = g_baseMagic + magicOff;
   int effMagic = slot.magic;
   int mode = (g_activeMode >= 0) ? g_activeMode : fallbackMode;

   int scaledCandles = baseCandles;
   if(g_smoothGe2 || mode == 27)
   {
      int mo = effMagic - g_baseMagic;
      bool use22 = ((mode == 15 && mo == 3) ||
                    (mode == 25 && mo == 23) ||
                    (mode == 26 && mo == 35) ||
                    (mode == 27 && mo == 3) ||
                    (mode == 13 && mo == 13) ||
                    (mode == 30 && mo == 13) ||
                    (mode == 24 && mo == 10));
      bool use32 = ((mode == 15 && mo == 4) ||
                    (mode == 25 && mo == 22) ||
                    (mode == 26 && mo == 32) ||
                    (mode == 27 && mo == 4) ||
                    ((mode == 13 || mode == 30) && mo == 12) ||
                    (mode == 24 && mo == 3));
      if(use22)
         scaledCandles = (int)MathRound((double)baseCandles * 22.0 / 30.0);
      else if(use32)
         scaledCandles = (int)MathRound((double)baseCandles * 32.0 / 30.0);
   }

   double buyLvl  = GetHighestM15(scaledCandles, _Symbol);
   double sellLvl = GetLowestM15(scaledCandles, _Symbol);
   slot.buyLevel  = buyLvl;
   slot.sellLevel = sellLvl;

   if(!condRunDeOverlap || (!g_smoothGe2 && mode != 27))
      return;

   MqlTick tick;
   if(!env.QuoteTick(_Symbol, tick))
      return;

   int buyPendingCnt  = 0;
   int sellPendingCnt = 0;
   for(int i = env.PendingCount() - 1; i >= 0; i--)
   {
      ulong t = env.OrderTicket(i);
      if(t == 0 || env.OrderString(ORDER_SYMBOL) != _Symbol) continue;
      if(env.OrderInteger(ORDER_MAGIC) != effMagic) continue;
      ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)env.OrderInteger(ORDER_TYPE);
      if(ot == ORDER_TYPE_BUY_STOP)       buyPendingCnt++;
      else if(ot == ORDER_TYPE_SELL_STOP) sellPendingCnt++;
   }

   int cands[7] = {20, 22, 25, 32, 35, 40, 50};
   int nCands = 7;
   if(mode == 27)
   {
      cands[3] = 27;
      nCands = 4;
   }

   double outBuy  = buyLvl;
   double outSell = sellLvl;

   if(buyLvl > 0.0)
   {
      double minAskTrig = tick.ask + tick.ask * stepMinPct / 100.0;
      double shiftedBuy = buyLvl + buyLvl * deOverlapStepPct * (double)buyPendingCnt / 100.0;
      if(buyLvl >= minAskTrig && HasNearbyOrderAtPrice(0, shiftedBuy))
      {
         double bestCand = -1.0;
         double bestDiff = 1e18;
         for(int k = 0; k < nCands; k++)
         {
            int w = (int)MathRound((double)(cands[k] * baseCandles) / 30.0);
            double cand = GetHighestM15(w, _Symbol);
            if(cand <= 0.0 || cand < minAskTrig) continue;
            if(HasNearbyOrderAtPrice(0, cand)) continue;
            double diff = MathAbs(cand - shiftedBuy);
            if(diff < bestDiff) { bestDiff = diff; bestCand = cand; }
         }
         if(bestCand > 0.0)
            outBuy = bestCand / (1.0 + (double)buyPendingCnt * deOverlapStepPct / 100.0);
      }
   }

   if(sellLvl > 0.0)
   {
      double maxBidTrig = tick.bid - tick.bid * stepMinPct / 100.0;
      double shiftedSell = sellLvl - sellLvl * deOverlapStepPct * (double)sellPendingCnt / 100.0;
      if(sellLvl <= maxBidTrig && HasNearbyOrderAtPrice(1, shiftedSell))
      {
         double bestCand = -1.0;
         double bestDiff = 1e18;
         for(int k = 0; k < nCands; k++)
         {
            int w = (int)MathRound((double)(cands[k] * baseCandles) / 30.0);
            double cand = GetLowestM15(w, _Symbol);
            if(cand <= 0.0 || cand > maxBidTrig) continue;
            if(HasNearbyOrderAtPrice(1, cand)) continue;
            double diff = MathAbs(cand - shiftedSell);
            if(diff < bestDiff) { bestDiff = diff; bestCand = cand; }
         }
         if(bestCand > 0.0)
            outSell = bestCand / (1.0 - (double)sellPendingCnt * deOverlapStepPct / 100.0);
      }
   }

   slot.buyLevel  = outBuy;
   slot.sellLevel = outSell;
}

//+------------------------------------------------------------------+
//| Core Engine Execution & Position BE Lock (*fu6354..*fu6438)      |
//+------------------------------------------------------------------+
datetime g_coreLastH4BarTime;

// *fu6406 (0xf1780..0xf186f): checks env.Times(_Symbol, PERIOD_H4, 0, 1, t)
bool CoreIsNewH4Bar()
{
   datetime t[];
   if(env.Times(_Symbol, PERIOD_H4, 0, 1, t) <= 0)
      return false;
   if(t[0] != g_coreLastH4BarTime)
   {
      g_coreLastH4BarTime = t[0];
      return true;
   }
   return false;
}

bool CoreIsNewEvenH1Bar()
{
   datetime t[];
   if(env.Times(_Symbol, PERIOD_H1, 0, 1, t) <= 0)
      return false;
   MqlDateTime dt;
   TimeToStruct(t[0], dt);
   if((dt.hour & 1) != 0)
      return false;
   if(t[0] != g_lastH1BarTime)
   {
      g_lastH1BarTime = t[0];
      return true;
   }
   return false;
}

double CoreComputeSlotVolume(const SCoreSlot &slot, const int cntPendingStop)
{
   double vmin = (slot.volMin > 0.0) ? slot.volMin : 0.01;
   double vmax = (slot.volMax > 0.0) ? slot.volMax : env.SymbolDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double vstep = (slot.volStep > 0.0) ? slot.volStep : 0.01;
   int vdig = (slot.volDigits >= 0 && slot.volDigits <= 8) ? slot.volDigits : 2;

   double lots = g_fixedLotEff;
   if(g_useAutoMM)
   {
      double bal = GetAdjustedBalance(true, true);
      double raw = bal * slot.lotMult / 1000000.0;
      lots = NormalizeDouble(raw, vdig);
      if(vmax > 0.0) lots = MathMin(vmax, lots);
      lots = MathMax(vmin, lots);
   }

   // *fu6368 edd90..ee080: applies f90Mult when cntPendingStop > 0, rounds 8 digits, tail-calls PropRandomLot
   if(cntPendingStop > 0 && slot.f90Mult > 0.0 && MathAbs(slot.f90Mult - 1.0) > 1e-6)
   {
      // *fu6430 sets the volume-step flag independently of smoothing.
      double steps = MathFloor(lots * slot.f90Mult / vstep + 1e-9);
      lots = NormalizeDouble(MathMax(vmin, steps * vstep), 8);
   }

   return ApplyPropRandomLot(_Symbol, lots);
}

//+------------------------------------------------------------------+
//| Helper: Cap Volume by SYMBOL_VOLUME_LIMIT Minus Same-Side (*fu6352)
//+------------------------------------------------------------------+
double CoreApplyVolumeLimit(const string sym, const bool isBuy, const double reqLots)
{
   double vmax = env.SymbolDouble(sym, SYMBOL_VOLUME_MAX);
   double lots = reqLots;
   if(vmax > 0.0 && lots > vmax)
      lots = vmax;

   double limitVol = env.SymbolDouble(sym, SYMBOL_VOLUME_LIMIT);
   if(limitVol <= 0.0)
      return lots;

   double usedVol = 0.0;
   for(int i = env.PendingCount() - 1; i >= 0; i--)
   {
      ulong tk = env.OrderTicket(i);
      if(tk == 0 || env.OrderString(ORDER_SYMBOL) != sym) continue;
      int ot = (int)env.OrderInteger(ORDER_TYPE);
      bool sideMatch = isBuy ? (ot == ORDER_TYPE_BUY || ot == ORDER_TYPE_BUY_LIMIT || ot == ORDER_TYPE_BUY_STOP)
                             : (ot == ORDER_TYPE_SELL || ot == ORDER_TYPE_SELL_LIMIT || ot == ORDER_TYPE_SELL_STOP);
      if(sideMatch)
         usedVol += env.OrderDouble(ORDER_VOLUME_CURRENT);
   }
   for(int i = env.OpenCount() - 1; i >= 0; i--)
   {
      ulong tk = env.PositionTicket(i);
      if(tk == 0 || env.PositionString(POSITION_SYMBOL) != sym) continue;
      ENUM_POSITION_TYPE pt = (ENUM_POSITION_TYPE)env.PositionInteger(POSITION_TYPE);
      if((isBuy && pt == POSITION_TYPE_BUY) || (!isBuy && pt == POSITION_TYPE_SELL))
         usedVol += env.PositionDouble(POSITION_VOLUME);
   }

   double avail  = limitVol - usedVol;
   double capped = (lots > avail) ? avail : lots;
   double vstep  = env.SymbolDouble(sym, SYMBOL_VOLUME_STEP);
   if(capped > 0.0 && vstep > 0.0)
      capped = MathFloor(capped / vstep + 1e-9) * vstep;
   return MathMax(0.0, capped);
}

bool CoreCheckMinStopDistance(const bool isBuy, const double price)
{
   long stops = env.SymbolInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   double pt  = env.SymbolDouble(_Symbol, SYMBOL_POINT);
   double minDist = (double)stops * pt;
   MqlTick tk;
   if(!env.QuoteTick(_Symbol, tk)) return false;
   if(isBuy)  return (price - tk.ask >= minDist);
   else       return (tk.bid - price >= minDist);
}

void CoreTrailBuy(const SCoreSlot &slot, const ulong ticket)
{
   if(!env.SelectPosition(ticket)) return;
   if((ENUM_POSITION_TYPE)env.PositionInteger(POSITION_TYPE) != POSITION_TYPE_BUY) return;
   MqlTick tk;
   if(!env.QuoteTick(_Symbol, tk)) return;

   double openPrice = env.PositionDouble(POSITION_PRICE_OPEN);
   double curSL     = env.PositionDouble(POSITION_SL);
   double curTP     = env.PositionDouble(POSITION_TP);
   if(openPrice <= 0.0) return;

   // *fu6362 (ea9b8..eaa00): pure break-even lock when bid > open*(1 + slotScale/100) and open < bid*(1 - 5*smoothCoeff/100)
   if(tk.bid <= openPrice * (1.0 + slot.slotScale / 100.0))
      return;
   if(curSL > 0.0 && curSL >= openPrice - 1e-9)
      return;
   if(openPrice >= tk.bid * (1.0 - 5.0 * g_smoothCoeff / 100.0))
      return;

   int digits = (int)env.SymbolInteger(_Symbol, SYMBOL_DIGITS);
   double lockPct = MathMax(g_smoothCoeff, 0.02);
   double candSL  = NormalizeDouble(openPrice * (1.0 + lockPct / 100.0), digits);
   if(candSL >= tk.bid) return;
   if(curSL > 0.0 && candSL <= curSL + 1e-9) return;
   CoreModifyPositionSLTP(ticket, candSL, curTP);
}

void CoreTrailSell(const SCoreSlot &slot, const ulong ticket)
{
   if(!env.SelectPosition(ticket)) return;
   if((ENUM_POSITION_TYPE)env.PositionInteger(POSITION_TYPE) != POSITION_TYPE_SELL) return;
   MqlTick tk;
   if(!env.QuoteTick(_Symbol, tk)) return;

   double openPrice = env.PositionDouble(POSITION_PRICE_OPEN);
   double curSL     = env.PositionDouble(POSITION_SL);
   double curTP     = env.PositionDouble(POSITION_TP);
   if(openPrice <= 0.0) return;

   // *fu6363: symmetric pure break-even lock for Sell
   if(tk.ask >= openPrice * (1.0 - slot.slotScale / 100.0))
      return;
   if(curSL > 0.0 && curSL <= openPrice + 1e-9)
      return;
   if(openPrice <= tk.ask * (1.0 + 5.0 * g_smoothCoeff / 100.0))
      return;

   int digits = (int)env.SymbolInteger(_Symbol, SYMBOL_DIGITS);
   double lockPct = MathMax(g_smoothCoeff, 0.02);
   double candSL  = NormalizeDouble(openPrice * (1.0 - lockPct / 100.0), digits);
   if(candSL <= tk.ask) return;
   if(curSL > 0.0 && candSL >= curSL - 1e-9) return;
   CoreModifyPositionSLTP(ticket, candSL, curTP);
}

bool CorePlaceStopOrder(const SCoreSlot &slot, const bool isBuy, double entryPrice,
                        const double slPct, const double tpPct, const int expMinutes,
                        const string comment, const int cntPendingStop)
{
   if(!IsTradeSessionOpen(_Symbol))  return false;
   if(IsInMarketClosedCooldown())    return false;
   if(CountRequests24h() >= 1500)    return false;

   double lots = CoreComputeSlotVolume(slot, cntPendingStop);
   double symVmin = env.SymbolDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double symVmax = env.SymbolDouble(_Symbol, SYMBOL_VOLUME_MAX);
   if(lots <= 0.0 || (symVmin > 0.0 && lots < symVmin) || (symVmax > 0.0 && lots > symVmax))
      return false;
   ENUM_ORDER_TYPE ordType = isBuy ? ORDER_TYPE_BUY_STOP : ORDER_TYPE_SELL_STOP;
   if(!CheckMoneyForTrade(_Symbol, lots, ordType))
      return false;

   // *fu6371/*fu6372: compute SL/TP from pre-normalized entryPrice (*fu6350) before rounding order price
   entryPrice = ApplyPropRandomPrice(_Symbol, entryPrice, isBuy);
   int digits = (int)env.SymbolInteger(_Symbol, SYMBOL_DIGITS);

   if(InpMaxAtPrice > 0 && CountAtSamePrice(_Symbol, isBuy, entryPrice) >= InpMaxAtPrice)
      return false;

   MqlTick tk;
   if(!env.QuoteTick(_Symbol, tk)) return false;
   double spread = tk.ask - tk.bid;
   double effSlPct = slPct;
   // *fu6371 ee4cb: CountAtSamePrice >= 2 halves slPct when g_smoothBit is true
   if(g_smoothBit && CountAtSamePrice(_Symbol, isBuy, entryPrice) >= 2)
      effSlPct *= 0.5;

   double sl = 0.0, tp = 0.0;
   if(isBuy)
   {
      if(effSlPct > 0.0) sl = NormalizeDouble(entryPrice - spread - entryPrice * effSlPct / 100.0, digits);
      if(tpPct > 0.0)    tp = NormalizeDouble(entryPrice + entryPrice * tpPct / 100.0, digits);
   }
   else
   {
      if(effSlPct > 0.0) sl = NormalizeDouble(entryPrice + spread + entryPrice * effSlPct / 100.0, digits);
      if(tpPct > 0.0)    tp = NormalizeDouble(entryPrice - entryPrice * tpPct / 100.0, digits);
   }

   lots = CoreApplyVolumeLimit(_Symbol, isBuy, lots);
   if(lots <= 0.0 || (symVmin > 0.0 && lots < symVmin))
      return false;

   int maxOrd = (int)AccountInfoInteger(ACCOUNT_LIMIT_ORDERS);
   if(maxOrd > 0 && env.PendingCount() >= maxOrd)
      return false;

   MqlTradeRequest req;
   MqlTradeResult  res;
   ZeroMemory(req);
   ZeroMemory(res);
   req.action       = TRADE_ACTION_PENDING;
   req.symbol       = _Symbol;
   req.volume       = lots;
   req.type         = ordType;
   req.price        = NormalizeDouble(entryPrice, digits);
   req.sl           = sl;
   req.tp           = tp;
   req.magic        = slot.magic;
   req.comment      = comment;
   req.deviation    = 9000;
   long fillFlags   = env.SymbolInteger(_Symbol, SYMBOL_FILLING_MODE);
   if((fillFlags & SYMBOL_FILLING_IOC) != 0)
      req.type_filling = ORDER_FILLING_IOC;
   else if((fillFlags & SYMBOL_FILLING_FOK) != 0)
      req.type_filling = ORDER_FILLING_FOK;
   else
      req.type_filling = ORDER_FILLING_RETURN;

   if(expMinutes > 0)
   {
      req.type_time  = ORDER_TIME_SPECIFIED;
      req.expiration = (datetime)((long)env.Clock() + (long)expMinutes * 60);
   }
   else
      req.type_time  = ORDER_TIME_GTC;

   bool ok = env.Submit(req, res);
   RecordTradeRequest();
   if(!ok)
      RecordTradeRetcodeForCooldown(res.retcode);
   return ok;
}

void CoreExecuteAndManage(SCoreSlot &slot, const bool condEntry,
                          const double extraMinDistPct, const string comment,
                          const double slEntryStep, const int expMinutes,
                          const double slPct, const double tpPct, const int maxPendOrType)
{
   MqlTick tk;
   if(!env.QuoteTick(_Symbol, tk))
   {
      tk.ask = env.SymbolDouble(_Symbol, SYMBOL_ASK);
      tk.bid = env.SymbolDouble(_Symbol, SYMBOL_BID);
   }

   int cntBuyPos = 0, cntSellPos = 0, cntBuyStop = 0, cntSellStop = 0;

   // 1. Manage open positions for this slot magic
   for(int i = env.OpenCount() - 1; i >= 0; i--)
   {
      ulong ticket = env.PositionTicket(i);
      if(ticket == 0) continue;
      if(env.PositionString(POSITION_SYMBOL) != _Symbol) continue;
      if(env.PositionInteger(POSITION_MAGIC) != slot.magic) continue;
      ENUM_POSITION_TYPE pt = (ENUM_POSITION_TYPE)env.PositionInteger(POSITION_TYPE);
      if(pt == POSITION_TYPE_BUY)
      {
         cntBuyPos++;
         CoreTrailBuy(slot, ticket);
      }
      else if(pt == POSITION_TYPE_SELL)
      {
         cntSellPos++;
         CoreTrailSell(slot, ticket);
      }
   }

   // 2. Manage pending orders (InpStaleSweep check at 0xf4113..0xf44bf)
   datetime now = env.Clock();
   long expDurSec = (long)expMinutes * 60 + 60;
   for(int i = env.PendingCount() - 1; i >= 0; i--)
   {
      ulong ticket = env.OrderTicket(i);
      if(ticket == 0) continue;
      if(env.OrderString(ORDER_SYMBOL) != _Symbol) continue;
      if(env.OrderInteger(ORDER_MAGIC) != slot.magic) continue;

      ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)env.OrderInteger(ORDER_TYPE);
      datetime tSetup = (datetime)env.OrderInteger(ORDER_TIME_SETUP);
      double prOpen   = env.OrderDouble(ORDER_PRICE_OPEN);

      if(InpStaleSweep && (int)ot >= 2 && (int)ot <= 5)
      {
         datetime tExp = (datetime)env.OrderInteger(ORDER_TIME_EXPIRATION);
         bool expired = (tExp > 0) ? (now >= tExp + 60) : (tExp == 0 && now >= tSetup + expDurSec);
         if(expired && !(ticket == g_staleFailTicket && (long)(now - g_staleFailTime) < 60))
         {
            bool freezeBlocked = false;
            double pt = env.SymbolDouble(_Symbol, SYMBOL_POINT);
            long freezeLvl = env.SymbolInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL);
            if(freezeLvl > 0 && pt > 0.0)
            {
               double dist = 0.0;
               if(ot == ORDER_TYPE_BUY_LIMIT)       dist = tk.ask - prOpen;
               else if(ot == ORDER_TYPE_SELL_LIMIT) dist = prOpen - tk.bid;
               else if(ot == ORDER_TYPE_BUY_STOP)   dist = prOpen - tk.ask;
               else if(ot == ORDER_TYPE_SELL_STOP)  dist = tk.bid - prOpen;
               if(dist > 0.0 && (double)freezeLvl * pt >= dist)
                  freezeBlocked = true;
            }
            if(!freezeBlocked && !IsInMarketClosedCooldown())
            {
               if(DeleteOrderDirect(ticket))
                  continue;
               g_staleFailTicket = ticket;
               g_staleFailTime   = env.Clock();
            }
         }
      }

      if(ot == ORDER_TYPE_BUY_STOP)       cntBuyStop++;
      else if(ot == ORDER_TYPE_SELL_STOP) cntSellStop++;
   }

   // 3. Entry gating on signal (STOP orders only: slot.orderKind == 0)
   if(!condEntry || slot.buyLevel <= 0.0 || slot.sellLevel <= 0.0)
      return;

   int maxOrd = (int)AccountInfoInteger(ACCOUNT_LIMIT_ORDERS);
   int totActive = env.PendingCount() + env.OpenCount();
   if(maxOrd > 0 && totActive >= maxOrd)
      return;

   // The position scan and its side-specific management pass each count the
   // open position. A two-entry channel may queue two stops while flat.
   // Once either fills, the occupied side cannot queue its replacement.
   const int positionWeight = 2;
   bool allowBuy  = (maxPendOrType > 0) ? ((cntBuyStop  + positionWeight * cntBuyPos)  < maxPendOrType) : (cntBuyStop  <= 0);
   bool allowSell = (!g_suppressSellStop) && ((maxPendOrType > 0) ? ((cntSellStop + positionWeight * cntSellPos) < maxPendOrType) : (cntSellStop <= 0));

   if(allowBuy)
   {
      double buyStopThresh = tk.ask + tk.ask * slEntryStep / 100.0;
      if(slot.buyLevel >= buyStopThresh)
      {
         double buyEntry = slot.buyLevel + slot.buyLevel * extraMinDistPct * (double)cntBuyStop / 100.0;
         CorePlaceStopOrder(slot, true, buyEntry, slPct, tpPct, expMinutes, comment, cntBuyStop);
      }
   }

   if(allowSell)
   {
      double sellStopThresh = tk.bid - tk.bid * slEntryStep / 100.0;
      if(slot.sellLevel <= sellStopThresh)
      {
         double sellEntry = slot.sellLevel - slot.sellLevel * extraMinDistPct * (double)cntSellStop / 100.0;
         CorePlaceStopOrder(slot, false, sellEntry, slPct, tpPct, expMinutes, comment, cntSellStop);
      }
   }
}

string CoreOrderComment(const int slotIdx)
{
   string tag = "";
   switch(slotIdx)
   {
      case 0: case 3: case 6: tag = "A"; break;
      case 4: case 7: tag = "B"; break;
      case 5: tag = "C"; break;
   }
   return "[" + tag + "] " + g_tradeComment;
}

void CoreRunChannel(const int slotIdx,
                    const int magicOff,
                    const int lookbackBars,
                    const double stepPct,
                    const double minDistPct,
                    const bool condEntry,
                    const bool condDeOverlap,
                    const double extraMinDistPct,
                    const double slEntryStep,
                    const int expMinutes,
                    const double slPct,
                    const double tpPct,
                    const int maxPendOrType)
{
   if(slotIdx < 0 || slotIdx >= MAX_CORE_SLOTS) return;
   bool unusedFlag = condDeOverlap;
   if(unusedFlag) { /* de-overlap controlled by condEntry & g_smoothGe2 in *fu6415 */ }
   g_coreSlots[slotIdx].slotScale = 0.15;
   CoreUpdateDynamicLevels(g_coreSlots[slotIdx], magicOff, lookbackBars, stepPct, minDistPct, condEntry, g_activeMode);
   CoreExecuteAndManage(g_coreSlots[slotIdx], condEntry, extraMinDistPct, CoreOrderComment(slotIdx), slEntryStep, expMinutes, slPct, tpPct, maxPendOrType);
}

void CoreRunF90Channel(const int slotIdx,
                       const int magicOff,
                       const int lookbackBars,
                       const bool condSignal)
{
   if(slotIdx < 0 || slotIdx >= MAX_CORE_SLOTS) return;
   g_coreSlots[slotIdx].f90Mult   = 1.5;
   g_coreSlots[slotIdx].slotScale = 0.15;
   CoreUpdateDynamicLevels(g_coreSlots[slotIdx], magicOff, lookbackBars, 0.005, 0.3, condSignal, g_activeMode);
   CoreExecuteAndManage(g_coreSlots[slotIdx], condSignal, 0.005, CoreOrderComment(slotIdx), 0.3, 10000, 0.9, 0.5, 2);
   g_coreSlots[slotIdx].f90Mult   = 1.0;
}

void RunCoreDispatch(const int mode, const bool allowEntries)
{
   int m = (mode < 0) ? 0 : mode;
   if(m == 28 && g_reaperBranch139859e)
      m = 14;
   if(m > 30) return;

   MqlDateTime dtNow;
   TimeToStruct(env.Clock(), dtNow);
   if(dtNow.day_of_year < 4 || (dtNow.hour == 0 && dtNow.min < 3))
      return;
   if(!HasM15Warmup() || !IsTradeSessionOpen(_Symbol))
      return;

   bool newH4  = CoreIsNewH4Bar();
   bool sprOk  = SpreadBelowMax(g_maxSpreadPts);
   bool m0c    = (allowEntries && newH4);
   bool c      = (allowEntries && newH4 && sprOk);

   switch(m)
   {
      case 0:
         CoreRunChannel(3, 3, 1500,  0.005, 0.3, m0c, false,  0.005, 0.3, 5000, 0.50, 2.0, 0);
         CoreRunChannel(4, 4,  750, -0.006, 0.2, m0c, true,  -0.006, 0.2, 5000, 0.10, 2.0, 0);
         break;
      case 1:
         CoreRunChannel(3, 3, 1500,  0.005, 0.3, c, false,  0.005, 0.3, 5000, 0.50, 1.5, 1);
         CoreRunChannel(4, 4,  500, -0.006, 0.2, c, true,  -0.006, 0.2, 5000, 0.50, 0.4, 1);
         break;
      case 4:
         CoreRunChannel(3, 3, 1500,  0.005, 0.3, c, false,  0.005, 0.3, 15000, 0.85, 4.0, 1);
         CoreRunChannel(4, 4,  750, -0.006, 0.2, c, true,  -0.006, 0.2,  5000, 0.30, 2.0, 1);
         CoreRunChannel(5, 5,  150,  0.005, 0.2, c, false,  0.005, 0.2,   750, 0.25, 1.0, 1);
         break;
      case 5:
         CoreRunChannel(3, 3, 1500,  0.005, 0.3, c, false,  0.005, 0.3, 10000, 0.50, 0.4, 2);
         break;
      case 9:
         CoreRunChannel(3, 3, 1500,  0.005, 0.3, c, false,  0.005, 0.3, 15000, 0.85, 4.0, 1);
         break;
      case 11:
      {
         bool passCond = allowEntries && sprOk && CoreIsNewEvenH1Bar();
         CoreRunChannel(3, 3, 1500,  0.005, 0.3, c, false, 0.005, 0.3, 15000, 0.85, 4.0, 1);
         CoreRunChannel(4, 4,  300,  0.005, 0.3, passCond, false, 0.005, 0.3, 10000, 0.85, 2.0, 1);
         break;
      }
      case 13:
      case 30:
      {
         bool f90m15 = c ? F90SignalM15() : false;
         CoreRunChannel( 2,  2,  750, -0.006, 0.2, c, true,  -0.006, 0.2,  5000, 0.10, 2.0, 1);
         CoreRunChannel( 3,  3, 1500,  0.005, 0.3, c, false,  0.005, 0.3,  5000, 0.50, 1.5, 1);
         CoreRunChannel( 4,  4,  500, -0.006, 0.2, c, true,  -0.006, 0.2,  5000, 0.50, 0.4, 1);
         CoreRunChannel( 5,  5, 1500,  0.005, 0.3, c, false,  0.005, 0.3, 15000, 0.85, 4.0, 1);
         CoreRunChannel( 8, 12, 1500,  0.005, 0.3, c, false,  0.005, 0.3,  5000, 0.85, 5.0, 1);
         CoreRunChannel( 9, 13, 1500,  0.005, 0.3, c, false,  0.005, 0.3, 10000, 0.50, 0.4, 2);
         CoreRunF90Channel(12, 16, 1500, f90m15);
         break;
      }
      case 14:
      {
         bool f90m15 = c ? F90SignalM15() : false;
         bool f90h4  = c ? F90SignalH4()  : false;
         CoreRunF90Channel(6, 10, 1500, f90m15);
         CoreRunF90Channel(7, 11, 1500, f90h4);
         break;
      }
      case 15:
      {
         bool f90m15 = c ? F90SignalM15() : false;
         bool f90h4  = c ? F90SignalH4()  : false;
         CoreRunChannel(3, 3, 1500, 0.005, 0.3, c, false, 0.005, 0.3, 10000, 0.50, 0.4, 2);
         CoreRunChannel(4, 4, 1500, 0.005, 0.3, c, false, 0.005, 0.3, 15000, 0.85, 4.0, 1);
         CoreRunF90Channel(6, 10, 1500, f90m15);
         CoreRunF90Channel(7, 11, 1500, f90h4);
         break;
      }
      case 19:
         g_suppressSellStop = true;
         CoreRunChannel(29, 69, 3000, 0.005, 1.0, c, false, 0.005, 1.0, 10000, 0.60, 6.0, 1);
         g_suppressSellStop = false;
         CoreRunChannel(30, 70, 2000, 0.005, 0.5, c, false, 0.005, 0.5, 10000, 1.20, 4.0, 1);
         break;
      case 21:
      {
         bool f90m15 = c ? F90SignalM15() : false;
         CoreRunF90Channel(6, 10, 1500, f90m15);
         CoreRunF90Channel(8, 12,  500, f90m15);
         break;
      }
      case 24:
      {
         bool f90m15 = c ? F90SignalM15() : false;
         CoreRunChannel(3, 3, 1500,  0.005, 0.3, c, false,  0.005, 0.3, 15000, 0.85, 4.0, 1);
         CoreRunChannel(4, 4,  750, -0.006, 0.2, c, true,  -0.006, 0.2,  5000, 0.30, 2.0, 1);
         CoreRunChannel(5, 5,  150,  0.005, 0.2, c, false,  0.005, 0.2,   750, 0.25, 1.0, 1);
         CoreRunF90Channel(6, 10, 1500, f90m15);
         CoreRunF90Channel(8, 12,  500, f90m15);
         break;
      }
      case 25:
      {
         bool f90m15 = c ? F90SignalM15() : false;
         bool f90h4  = c ? F90SignalH4()  : false;
         CoreRunF90Channel(31, 20, 1500, f90m15);
         CoreRunF90Channel(32, 21, 1500, f90h4);
         CoreRunChannel(33, 22, 1500,  0.005, 0.3, c, false,  0.005, 0.3, 15000, 0.85, 4.0, 1);
         CoreRunChannel(34, 23, 1500,  0.005, 0.3, c, false,  0.005, 0.3, 10000, 0.50, 0.4, 2);
         CoreRunChannel(35, 24,  750, -0.006, 0.2, c, true,  -0.006, 0.2,  5000, 0.10, 2.0, 0);
         CoreRunChannel(36, 25,  500, -0.006, 0.2, c, true,  -0.006, 0.2,  5000, 0.50, 0.4, 1);
         CoreRunChannel(37, 26,  750, -0.006, 0.2, c, true,  -0.006, 0.2,  5000, 0.30, 2.0, 1);
         break;
      }
      case 26:
      {
         bool f90m15 = c ? F90SignalM15() : false;
         CoreRunChannel(38, 30, 1500,  0.005, 0.3, c, false,  0.005, 0.3,  5000, 0.50, 2.0, 0);
         CoreRunF90Channel(39, 31, 1500, f90m15);
         CoreRunChannel(40, 32, 1500,  0.005, 0.3, c, false,  0.005, 0.3, 15000, 0.85, 4.0, 1);
         CoreRunChannel(41, 33,  750, -0.006, 0.2, c, true,  -0.006, 0.2,  5000, 0.30, 2.0, 1);
         CoreRunChannel(42, 34,  150,  0.005, 0.2, c, false,  0.005, 0.2,   750, 0.25, 1.0, 1);
         CoreRunChannel(43, 35, 1500,  0.005, 0.3, c, false,  0.005, 0.3, 10000, 0.50, 0.4, 2);
         break;
      }
      case 27:
      {
         bool f90m15 = c ? F90SignalM15() : false;
         bool f90h4  = c ? F90SignalH4()  : false;
         CoreRunChannel(3, 3, 1500, 0.005, 0.3, c, false, 0.005, 0.3, 10000, 0.50, 0.4, 2);
         CoreRunChannel(4, 4, 1500, 0.005, 0.3, c, false, 0.005, 0.3, 15000, 0.85, 4.0, 1);
         CoreRunF90Channel(6, 10, 1500, f90m15);
         CoreRunF90Channel(7, 11, 1500, f90h4);
         break;
      }
      default:
         break;
   }
}

//+------------------------------------------------------------------+
//| Exact Raw Order Helper for Secondary Engines                     |
//+------------------------------------------------------------------+
bool SendEngineOrder(const ENUM_ORDER_TYPE ordType,
                     const long magic,
                     const double lots,
                     const double priceIn,
                     const double slIn,
                     const double tpIn,
                     const string comment,
                     const bool usePropRandom,
                     ulong &outOrder,
                     ulong &outDeal,
                     double &outFillPrice)
{
   outOrder     = 0;
   outDeal      = 0;
   outFillPrice = 0.0;

   if(!IsTradeSessionOpen(_Symbol) || IsInMarketClosedCooldown())
      return false;
   if(CountRequests24h() >= 1500)
      return false;

   bool isBuy = (ordType == ORDER_TYPE_BUY || ordType == ORDER_TYPE_BUY_LIMIT || ordType == ORDER_TYPE_BUY_STOP);
   bool isPending = (ordType != ORDER_TYPE_BUY && ordType != ORDER_TYPE_SELL);
   int digits = (int)env.SymbolInteger(_Symbol, SYMBOL_DIGITS);

   double sendLots = usePropRandom ? RoundLot(_Symbol, ApplyPropRandomLot(_Symbol, lots)) : RoundLot(_Symbol, lots);
   if(sendLots <= 0.0) return false;

   double sendPrice = priceIn;
   if(isPending)
   {
      if(usePropRandom)
         sendPrice = ApplyPropRandomPrice(_Symbol, sendPrice, isBuy);
      sendPrice = NormalizeDouble(sendPrice, digits);
      if(!CoreCheckMinStopDistance(isBuy, sendPrice))
         return false;
   }
   else
   {
      sendPrice = NormalizeDouble(env.SymbolDouble(_Symbol, isBuy ? SYMBOL_ASK : SYMBOL_BID), digits);
   }

   if(InpMaxAtPrice > 0 && CountAtSamePrice(_Symbol, isBuy, sendPrice) >= InpMaxAtPrice)
      return false;
   if(!CheckMoneyForTrade(_Symbol, sendLots, ordType))
      return false;

   int maxOrd = (int)AccountInfoInteger(ACCOUNT_LIMIT_ORDERS);
   if(isPending && maxOrd > 0 && (env.PendingCount() + env.OpenCount()) >= maxOrd)
      return false;

   MqlTradeRequest req;
   MqlTradeResult  res;
   ZeroMemory(req);
   ZeroMemory(res);
   req.action    = isPending ? TRADE_ACTION_PENDING : TRADE_ACTION_DEAL;
   req.magic     = magic;
   req.symbol    = _Symbol;
   req.volume    = sendLots;
   req.price     = sendPrice;
   req.sl        = (slIn > 0.0) ? NormalizeDouble(slIn, digits) : 0.0;
   req.tp        = (tpIn > 0.0) ? NormalizeDouble(tpIn, digits) : 0.0;
   req.deviation = 50;
   req.type      = ordType;
   long fillFlags = env.SymbolInteger(_Symbol, SYMBOL_FILLING_MODE);
   if((fillFlags & SYMBOL_FILLING_IOC) != 0)
      req.type_filling = ORDER_FILLING_IOC;
   else if((fillFlags & SYMBOL_FILLING_FOK) != 0)
      req.type_filling = ORDER_FILLING_FOK;
   else
      req.type_filling = ORDER_FILLING_RETURN;
   req.type_time = ORDER_TIME_GTC;
   req.comment   = (comment == "") ? g_tradeComment : comment;

   bool ok = env.Submit(req, res);
   RecordTradeRequest();
   if(!ok)
   {
      RecordTradeRetcodeForCooldown(res.retcode);
      return false;
   }
   outOrder     = res.order;
   outDeal      = res.deal;
   outFillPrice = (res.price > 0.0) ? res.price : sendPrice;
   return true;
}

//+------------------------------------------------------------------+
//| UBS Engine (*fu6393, *fu6395, *fu6396, *fu6379 — Modes 31,32,35,38)|
//+------------------------------------------------------------------+
bool     g_ubsInit;
int      g_ubsLastModeArg;
ulong    g_ubsPendTicket[6];
double   g_ubsPendPrice[6];
datetime g_ubsPendSetup[6];
ulong    g_ubsManagedTk[3];
datetime g_ubsNfpDoneDay;
long     g_ubsLastM5Bucket;
bool     g_ubsForceRescan;
datetime g_ubsScaleDayCache;
double   g_ubsScaleValCache;

double UBSGetDailyScale(const datetime posOpenTime)
{
   datetime dayStart = (datetime)((long)(posOpenTime / 86400) * 86400);
   if(dayStart == g_ubsScaleDayCache && g_ubsScaleDayCache > 0)
      return g_ubsScaleValCache;

   double scale = 1.0;
   int sh = env.BarShift(_Symbol, PERIOD_D1, dayStart, false);
   if(sh >= 0)
   {
      datetime barT = env.BarTime(_Symbol, PERIOD_D1, sh);
      int startBar = sh + ((dayStart <= barT) ? 1 : 0);
      double ranges[];
      ArrayResize(ranges, 60);
      int cnt = 0;
      for(int k = 0; k < 60; k++)
      {
         double h = env.BarHigh(_Symbol, PERIOD_D1, startBar + k);
         double l = env.BarLow(_Symbol, PERIOD_D1, startBar + k);
         if(h <= 0.0 || l <= 0.0) break;
         ranges[cnt++] = h - l;
      }
      if(cnt >= 20)
      {
         double prevRange = ranges[0];
         ArrayResize(ranges, cnt);
         ArraySort(ranges);
         double med = ((cnt & 1) != 0) ? ranges[cnt / 2] : (0.5 * (ranges[cnt / 2 - 1] + ranges[cnt / 2]));
         if(med > 0.0)
            scale = MathMax(0.5, MathMin(2.0, prevRange / med));
      }
   }
   g_ubsScaleDayCache = dayStart;
   g_ubsScaleValCache = scale;
   return scale;
}

double UBSFindPivot(const bool lookHigh, const double refBid, const ENUM_TIMEFRAMES tf, const int maxBars)
{
   if(env.BarCount(_Symbol, tf) < maxBars + 22)
      return -1.0;

   for(int b = 2; b <= maxBars; b++)
   {
      double val = lookHigh ? env.BarHigh(_Symbol, tf, b) : env.BarLow(_Symbol, tf, b);
      double adj = lookHigh ? env.BarHigh(_Symbol, tf, b - 1) : env.BarLow(_Symbol, tf, b - 1);
      if(lookHigh ? (val <= adj) : (val >= adj))
         continue;

      bool ok = true;
      for(int k = b + 1; k <= b + 20; k++)
      {
         double w = lookHigh ? env.BarHigh(_Symbol, tf, k) : env.BarLow(_Symbol, tf, k);
         if(lookHigh ? (w >= val) : (w <= val))
         {
            ok = false;
            break;
         }
      }
      if(!ok) continue;

      for(int k = 0; k < b; k++)
      {
         double c = lookHigh ? env.BarHigh(_Symbol, tf, k) : env.BarLow(_Symbol, tf, k);
         if(lookHigh ? (c > val + 1e-9) : (c < val - 1e-9))
         {
            ok = false;
            break;
         }
      }
      if(!ok) continue;

      // *fu6395 f0cee..f0d17: checks FIRST unbroken pivot only; if gap < 20.0 returns -1.0!
      double gap = lookHigh ? (val - refBid) : (refBid - val);
      if(gap < 20.0 - 1e-9)
         return -1.0;
      return val;
   }
   return -1.0;
}

void UBSReconcileState(const int modeArg)
{
   g_ubsInit        = true;
   g_ubsLastModeArg = modeArg;
   for(int i = 0; i < 6; i++) { g_ubsPendTicket[i] = 0; g_ubsPendPrice[i] = 0.0; g_ubsPendSetup[i] = 0; }
   for(int g = 0; g < 3; g++) g_ubsManagedTk[g] = 0;

   for(int i = env.PendingCount() - 1; i >= 0; i--)
   {
      ulong tk = env.OrderTicket(i);
      if(tk == 0 || env.OrderString(ORDER_SYMBOL) != _Symbol) continue;
      long m = env.OrderInteger(ORDER_MAGIC);
      int grp = (int)(m - (g_baseMagic + 78));
      if(grp < 0 || grp >= 3) continue;
      ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)env.OrderInteger(ORDER_TYPE);
      int side = (ot == ORDER_TYPE_BUY_STOP || ot == ORDER_TYPE_BUY_LIMIT || ot == ORDER_TYPE_BUY) ? 0 : 1;
      int slot = grp * 2 + side;
      g_ubsPendTicket[slot] = tk;
      g_ubsPendPrice[slot]  = env.OrderDouble(ORDER_PRICE_OPEN);
      g_ubsPendSetup[slot]  = (datetime)env.OrderInteger(ORDER_TIME_SETUP);
   }
   for(int i = env.OpenCount() - 1; i >= 0; i--)
   {
      ulong tk = env.PositionTicket(i);
      if(tk == 0 || env.PositionString(POSITION_SYMBOL) != _Symbol) continue;
      long m = env.PositionInteger(POSITION_MAGIC);
      int grp = (int)(m - (g_baseMagic + 78));
      if(grp >= 0 && grp < 3)
         g_ubsManagedTk[grp] = tk;
   }
}

void UBSManagePositions(const double bid, const double ask)
{
   int digits = (int)env.SymbolInteger(_Symbol, SYMBOL_DIGITS);
   for(int i = env.OpenCount() - 1; i >= 0; i--)
   {
      ulong tk = env.PositionTicket(i);
      if(tk == 0 || env.PositionString(POSITION_SYMBOL) != _Symbol) continue;
      long m = env.PositionInteger(POSITION_MAGIC);
      int grp = (int)(m - (g_baseMagic + 78));
      if(grp < 0 || grp >= 3) continue;

      bool isBuy   = ((ENUM_POSITION_TYPE)env.PositionInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      double open  = env.PositionDouble(POSITION_PRICE_OPEN);
      double curSL = env.PositionDouble(POSITION_SL);
      double curTP = env.PositionDouble(POSITION_TP);
      datetime openT = (datetime)env.PositionInteger(POSITION_TIME);

      // *fu6396 f0eb8..f108c: first-seen ticket SL floor vs market (no continue!)
      if(g_ubsManagedTk[grp] != tk)
      {
         g_ubsManagedTk[grp] = tk;
         bool needInitSL = (curSL <= 0.0) || (isBuy ? (curSL < bid - 3.0) : (curSL > ask + 3.0));
         if(needInitSL)
         {
            double initSL = NormalizeDouble(isBuy ? (bid - 3.0) : (ask + 3.0), digits);
            if(CoreModifyPositionSLTP(tk, initSL, curTP))
               curSL = initSL;
         }
      }

      // Emergency virtual SL at 3.0 pts from open
      if(isBuy ? (bid <= open - 3.0 + 1e-9) : (ask >= open + 3.0 - 1e-9))
      {
         ClosePositionDirect(tk);
         continue;
      }

      // Trailing stop when profit >= 0.8
      double profit = isBuy ? (bid - open) : (open - ask);
      if(profit >= 0.8 - 1e-9)
      {
         double scale = (g_ubsDoubleMode && grp != 2) ? UBSGetDailyScale(openT) : 1.0;
         double candSL = NormalizeDouble(isBuy ? (bid - 0.8 * scale) : (ask + 0.8 * scale), digits);
         bool better = (curSL <= 0.0) || (isBuy ? (candSL > curSL + 0.004 - 1e-9) : (candSL < curSL - 0.004 + 1e-9));
         if(better)
            CoreModifyPositionSLTP(tk, candSL, curTP);
      }
   }
}

void RunUBS(const int modeArg, const bool allowEntries)
{
   datetime now = env.Clock();
   if(((long)now % 86400) < 3720) // 01:02:00 daily gate (*fu6393 f1786)
      return;

   double bid = env.SymbolDouble(_Symbol, SYMBOL_BID);
   double ask = env.SymbolDouble(_Symbol, SYMBOL_ASK);
   if(bid <= 0.0 || ask <= 0.0)
      return;

   if(modeArg <= 0)
   {
      g_ubsLastM5Bucket = -1;
      UBSManagePositions(bid, ask);
      return;
   }

   if(!g_ubsInit || modeArg != g_ubsLastModeArg)
      UBSReconcileState(modeArg);

   // NFP Friday [14:40:00, 16:00:00] flatten pending + open & block entries (*fu6393 e283d..e2a06)
   int todSec = (int)((long)now % 86400);
   datetime dayStart = (datetime)((long)(now / 86400) * 86400);
   if(todSec >= 52800 && todSec <= 57600 && IsNFPFridayUBSReaper(now))
   {
      if(g_ubsNfpDoneDay != dayStart)
      {
         g_ubsNfpDoneDay = dayStart;
         for(int s = 0; s < 6; s++)
         {
            if(g_ubsPendTicket[s] != 0)
            {
               DeleteOrderDirect(g_ubsPendTicket[s]);
               g_ubsPendTicket[s] = 0;
            }
         }
         for(int i = env.PendingCount() - 1; i >= 0; i--)
         {
            ulong tk = env.OrderTicket(i);
            if(tk == 0 || env.OrderString(ORDER_SYMBOL) != _Symbol) continue;
            long m = env.OrderInteger(ORDER_MAGIC);
            if(m >= g_baseMagic + 78 && m < g_baseMagic + 81)
               DeleteOrderDirect(tk);
         }
         for(int i = env.OpenCount() - 1; i >= 0; i--)
         {
            ulong tk = env.PositionTicket(i);
            if(tk == 0 || env.PositionString(POSITION_SYMBOL) != _Symbol) continue;
            long m = env.PositionInteger(POSITION_MAGIC);
            if(m >= g_baseMagic + 78 && m < g_baseMagic + 81)
               ClosePositionDirect(tk);
         }
      }
      return;
   }
   if(g_ubsNfpDoneDay != 0)
   {
      g_ubsNfpDoneDay  = 0;
      g_ubsForceRescan = true;
   }

   // Manage open positions and expire tracked pending orders (>= 738000s = 205h)
   UBSManagePositions(bid, ask);
   for(int slot = 0; slot < 6; slot++)
   {
      ulong tk = g_ubsPendTicket[slot];
      if(tk == 0) continue;
      if(!env.SelectPending(tk))
      {
         g_ubsPendTicket[slot] = 0;
         continue;
      }
      if((long)(now - g_ubsPendSetup[slot]) >= 738000)
      {
         if(DeleteOrderDirect(tk))
            g_ubsPendTicket[slot] = 0;
      }
   }

   // *fu6393 e3073..e30b4: M5 (300s) scan gate
   long m5Bucket = (long)now / 300;
   bool m5Due    = (m5Bucket != g_ubsLastM5Bucket) || g_ubsForceRescan;
   g_ubsLastM5Bucket = m5Bucket;
   if(!m5Due)
      return;
   g_ubsForceRescan = false;

   if(!allowEntries || g_propStopReason != 0 || !IsTradeSessionOpen(_Symbol) || !SpreadBelowMax(g_maxSpreadPts))
      return;

   bool grpHasOpenPos[3] = {false, false, false};
   for(int i = env.OpenCount() - 1; i >= 0; i--)
   {
      ulong tk = env.PositionTicket(i);
      if(tk == 0 || env.PositionString(POSITION_SYMBOL) != _Symbol) continue;
      int grp = (int)(env.PositionInteger(POSITION_MAGIC) - (g_baseMagic + 78));
      if(grp >= 0 && grp < 3) grpHasOpenPos[grp] = true;
   }

   int digits = (int)env.SymbolInteger(_Symbol, SYMBOL_DIGITS);
   double rawLot = InpUseFixedLot ? g_fixedLotEff : (GetAdjustedBalance(true, true) * Inp_Lot_Percent * g_ubsLotMult / 1000000.0);
   double h1PivBuy = -2.0, h1PivSell = -2.0;

   int nGrps = MathMin(3, modeArg);
   for(int grp = 0; grp < nGrps; grp++)
   {
      if(grpHasOpenPos[grp]) continue;

      // *fu6393: grp 0 (H1,50,2.0), grp 1 (H1,50,1.0 shares H1 pivot!), grp 2 (M30,100,1.0)
      double pivBuy = -1.0, pivSell = -1.0;
      if(grp == 0 || grp == 1)
      {
         if(h1PivBuy < -1.5)
         {
            h1PivBuy  = UBSFindPivot(true,  bid, PERIOD_H1, 50);
            h1PivSell = UBSFindPivot(false, bid, PERIOD_H1, 50);
         }
         pivBuy  = h1PivBuy;
         pivSell = h1PivSell;
      }
      else
      {
         pivBuy  = UBSFindPivot(true,  bid, PERIOD_M30, 100);
         pivSell = UBSFindPivot(false, bid, PERIOD_M30, 100);
      }

      double offset = (grp == 0) ? 2.0 : 1.0;
      long magic    = g_baseMagic + 78 + grp;

      for(int d = 0; d < 2; d++)
      {
         bool isBuy = (d == 0);
         double piv = isBuy ? pivBuy : pivSell;
         if(piv <= 0.0) continue;

         int slot = grp * 2 + d;
         double entry = NormalizeDouble(piv + (isBuy ? -offset : offset), digits);
         if(g_ubsPendTicket[slot] != 0)
         {
            if(MathAbs(g_ubsPendPrice[slot] - entry) < 0.005)
               continue;
            if(!DeleteOrderDirect(g_ubsPendTicket[slot]))
               continue;
            g_ubsPendTicket[slot] = 0;
         }

         double sl = NormalizeDouble(entry + (isBuy ? -3.0 : 3.0), digits);
         double tp = NormalizeDouble(entry + (isBuy ? 10.0 : -10.0), digits);
         ulong ordTk = 0, dealTk = 0;
         double fillPx = 0.0;
         if(SendEngineOrder(isBuy ? ORDER_TYPE_BUY_STOP : ORDER_TYPE_SELL_STOP,
                            magic, rawLot, entry, sl, tp, "", false, ordTk, dealTk, fillPx) && ordTk != 0)
         {
            g_ubsPendTicket[slot] = ordTk;
            g_ubsPendPrice[slot]  = entry;
            g_ubsPendSetup[slot]  = now;
         }
      }
   }
}

//+------------------------------------------------------------------+
//| G-Host Engine (*fu6262, *fu6327, *fu6328, *fu6331 — Modes 33..35)|
//+------------------------------------------------------------------+



SGHostSlot g_ghostSlots[8];
ulong      g_ghostPendTk[16][MAX_GHOST_PEND];
double     g_ghostPendPrice[16][MAX_GHOST_PEND];
datetime   g_ghostPendSetup[16][MAX_GHOST_PEND];
datetime   g_ghostPendBarT[16][MAX_GHOST_PEND];
ulong      g_ghostPosTk[16][MAX_GHOST_POS];
datetime   g_ghostHistTimes[16][MAX_GHOST_HIST];
int        g_ghostHistCount[16];
long       g_ghostLastBucket[16];
bool       g_ghostSlotsReady;

void InitGHostSlots()
{
   if(g_ghostSlotsReady) return;
   SGHostSlot s[8] = {
      {true,  10,  7, 100, 3600, 1, 2, false, 2.7, 3.00, 11.0, 0.70, 1.50, 0.70,    190.0,    0, 86400},
      {false, 10,  7, 100, 3600, 1, 2, false, 2.4, 8.25, 20.0, 0.70, 1.50, 0.40,    190.0,    0, 86400},
      {true,  14,  2,  50,  900, 0, 0, true,  4.5, 9.00, 25.0, 1.05, 1.50, 0.85,     12.0, 4500, 80100},
      {false, 10,  3,  50,  900, 0, 0, true,  2.3, 5.25, 13.0, 0.70, 1.10, 0.40,     12.0, 4500, 80100},
      {true,   7,  5, 200,  900, 0, 0, false, 3.9, 9.50, 25.0, 0.45, 1.35, 0.70, 100000.0,    0, 86400},
      {false,  7,  5, 200,  900, 0, 0, false, 2.5, 9.00, 13.0, 0.80, 1.20, 1.30, 100000.0,    0, 86400},
      {true,  24, 20, 200,  900, 0, 0, false, 2.7, 8.00, 11.0, 1.40, 1.30, 1.60, 100000.0,    0, 86400},
      {false, 20, 20, 200, 3600, 0, 0, true,  1.5, 9.00, 12.0, 1.90, 0.70, 0.70, 100000.0,    0, 86400}
   };
   for(int i = 0; i < 8; i++) g_ghostSlots[i] = s[i];
   for(int r = 0; r < 16; r++)
   {
      g_ghostHistCount[r]  = 0;
      g_ghostLastBucket[r] = -1;
      for(int k = 0; k < MAX_GHOST_PEND; k++)
      {
         g_ghostPendTk[r][k]    = 0;
         g_ghostPendPrice[r][k] = 0.0;
         g_ghostPendSetup[r][k] = 0;
         g_ghostPendBarT[r][k]  = 0;
      }
      for(int k = 0; k < MAX_GHOST_POS; k++)  g_ghostPosTk[r][k] = 0;
      for(int k = 0; k < MAX_GHOST_HIST; k++) g_ghostHistTimes[r][k] = 0;
   }
   g_ghostSlotsReady = true;
}

int GHostMagicToBaseIdx(const long m)
{
   for(int i = 0; i < 8; i++)
      if(m == g_baseMagic + GHOST_MAGIC_OFF[i]) return i;
   return -1;
}

bool GHostInHistory(const int r, const datetime barTime)
{
   int n = g_ghostHistCount[r];
   for(int k = 0; k < n; k++)
      if(g_ghostHistTimes[r][k] == barTime) return true;
   return false;
}

void GHostRecordHistory(const int r, const datetime barTime)
{
   if(barTime <= 0 || GHostInHistory(r, barTime)) return;
   int n = g_ghostHistCount[r];
   if(n < MAX_GHOST_HIST)
   {
      g_ghostHistTimes[r][n] = barTime;
      g_ghostHistCount[r] = n + 1;
   }
   else
   {
      for(int k = 1; k < MAX_GHOST_HIST; k++)
         g_ghostHistTimes[r][k - 1] = g_ghostHistTimes[r][k];
      g_ghostHistTimes[r][MAX_GHOST_HIST - 1] = barTime;
   }
}

bool GHostSpreadOk()
{
   if(g_maxSpreadPts <= 0) return true;
   long spr = env.SymbolInteger(_Symbol, SYMBOL_SPREAD);
   double pt = env.SymbolDouble(_Symbol, SYMBOL_POINT);
   if(pt > 0.0 && pt < 0.01)
      return ((double)spr * pt <= (double)g_maxSpreadPts * 0.01 + 1e-9);
   return (spr <= g_maxSpreadPts);
}

void RunGHost(const int modeMask, const double ghostLotScale, const bool allowEntries)
{
   InitGHostSlots();
   datetime now = env.Clock();
   if(((long)now % 86400) < 3720) // 01:02:00 daily gate
      return;

   int todSec = (int)((long)now % 86400);
   int digits = (int)env.SymbolInteger(_Symbol, SYMBOL_DIGITS);
   double ask = env.SymbolDouble(_Symbol, SYMBOL_ASK);
   double bid = env.SymbolDouble(_Symbol, SYMBOL_BID);
   if(ask <= 0.0 || bid <= 0.0) return;

   // 1. Always trail all open G-Host positions (*fu6327)
   for(int i = env.OpenCount() - 1; i >= 0; i--)
   {
      ulong tk = env.PositionTicket(i);
      if(tk == 0 || env.PositionString(POSITION_SYMBOL) != _Symbol) continue;
      int sIdx = GHostMagicToBaseIdx(env.PositionInteger(POSITION_MAGIC));
      if(sIdx < 0) continue;

      bool isBuy   = ((ENUM_POSITION_TYPE)env.PositionInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      double dir   = isBuy ? 1.0 : -1.0;
      double open  = env.PositionDouble(POSITION_PRICE_OPEN);
      double curSL = env.PositionDouble(POSITION_SL);
      double curTP = env.PositionDouble(POSITION_TP);
      double curPx = isBuy ? bid : ask;
      double prof  = (curPx - open) * dir;
      if(prof >= g_ghostSlots[sIdx].trailStart - 1e-9)
      {
         double candSL = NormalizeDouble(curPx - dir * g_ghostSlots[sIdx].trailDist, digits);
         bool better = (curSL <= 0.0) || ((candSL - curSL) * dir >= g_ghostSlots[sIdx].trailStep - 1e-9);
         if(better)
            CoreModifyPositionSLTP(tk, candSL, curTP);
      }
   }

   if(modeMask == 0)
      return;

   double rawLot = InpUseFixedLot ? g_fixedLotEff : (GetAdjustedBalance(true, true) * Inp_Lot_Percent * ghostLotScale / 1000000.0);
   int h1Bars = env.BarCount(_Symbol, PERIOD_H1);

   for(int r = 0; r < 16; r++)
   {
      if((modeMask & (1 << r)) == 0) continue;
      int s = r & 7;
      long expSec = (long)(g_ghostSlots[s].expHours * 3600.0);

      // Reconcile tracked positions for strategy r
      bool hasOpenPosR = false;
      for(int p = 0; p < MAX_GHOST_POS; p++)
      {
         ulong ptk = g_ghostPosTk[r][p];
         if(ptk == 0) continue;
         if(env.SelectPosition(ptk))
            hasOpenPosR = true;
         else
            g_ghostPosTk[r][p] = 0;
      }

      // Reconcile tracked pending orders for strategy r
      bool inTimeWindow = (todSec >= g_ghostSlots[s].tStart && todSec < g_ghostSlots[s].tEnd);
      for(int k = 0; k < MAX_GHOST_PEND; k++)
      {
         ulong tk = g_ghostPendTk[r][k];
         if(tk == 0) continue;
         if(env.SelectPending(tk))
         {
            if(!inTimeWindow || (long)(now - g_ghostPendSetup[r][k]) >= expSec)
            {
               datetime bt = g_ghostPendBarT[r][k];
               if(DeleteOrderDirect(tk))
               {
                  if(!inTimeWindow) { /* window cleanup */ }
                  else if(g_ghostSlots[s].expHistMode == 2)
                     GHostRecordHistory(r, bt);
                  g_ghostPendTk[r][k] = 0;
               }
            }
         }
         else
         {
            datetime bt = g_ghostPendBarT[r][k];
            g_ghostPendTk[r][k] = 0;
            if(env.PastOrder(tk) || (env.SelectHistory(0, now + 60) && env.PastOrder(tk)))
            {
               if(env.PastOrderInteger(tk, ORDER_STATE) == ORDER_STATE_FILLED)
               {
                  if(g_ghostSlots[s].recordFillInHist)
                     GHostRecordHistory(r, bt);
                  // Track open position ticket
                  for(int pi = env.OpenCount() - 1; pi >= 0; pi--)
                  {
                     ulong ptk = env.PositionTicket(pi);
                     if(ptk != 0 && env.PositionInteger(POSITION_MAGIC) == g_baseMagic + GHOST_MAGIC_OFF[s])
                     {
                        bool seen = false;
                        for(int q = 0; q < MAX_GHOST_POS; q++)
                           if(g_ghostPosTk[r][q] == ptk) { seen = true; break; }
                        if(!seen)
                        {
                           for(int q = 0; q < MAX_GHOST_POS; q++)
                              if(g_ghostPosTk[r][q] == 0) { g_ghostPosTk[r][q] = ptk; hasOpenPosR = true; break; }
                        }
                     }
                  }
               }
            }
         }
      }

      if(!inTimeWindow || !allowEntries || g_propStopReason != 0 || !IsTradeSessionOpen(_Symbol) || !GHostSpreadOk())
         continue;

      long bucket = (long)now / g_ghostSlots[s].scanIntervalSec;
      if(bucket == g_ghostLastBucket[r])
         continue;
      g_ghostLastBucket[r] = bucket;

      if(g_ghostSlots[s].multiOrderMode == 0 && hasOpenPosR)
         continue;
      if(h1Bars < g_ghostSlots[s].iC + g_ghostSlots[s].iA + 2)
         continue;

      bool isBuy = g_ghostSlots[s].isBuy;
      double dirSign = isBuy ? 1.0 : -1.0;
      double off = g_ghostSlots[s].entryOff - (r >= 8 ? 1.0 : 0.0);
      long magic = g_baseMagic + GHOST_MAGIC_OFF[s];

      // *fu6331: scan ALL b = iB + 1 .. iC (does NOT break on first pivot for multiOrderMode==1!)
      for(int b = g_ghostSlots[s].iB + 1; b <= g_ghostSlots[s].iC; b++)
      {
         double val = isBuy ? env.BarHigh(_Symbol, PERIOD_H1, b) : env.BarLow(_Symbol, PERIOD_H1, b);
         bool ok = true;
         for(int k = 1; k <= g_ghostSlots[s].iB; k++)
         {
            double w = isBuy ? env.BarHigh(_Symbol, PERIOD_H1, b - k) : env.BarLow(_Symbol, PERIOD_H1, b - k);
            if(isBuy ? (w >= val) : (w <= val)) { ok = false; break; }
         }
         if(!ok) continue;
         for(int k = 1; k <= g_ghostSlots[s].iA; k++)
         {
            double w = isBuy ? env.BarHigh(_Symbol, PERIOD_H1, b + k) : env.BarLow(_Symbol, PERIOD_H1, b + k);
            if(isBuy ? (w >= val) : (w <= val)) { ok = false; break; }
         }
         if(!ok) continue;
         for(int k = 0; k < b; k++)
         {
            double c = isBuy ? env.BarHigh(_Symbol, PERIOD_H1, k) : env.BarLow(_Symbol, PERIOD_H1, k);
            if(isBuy ? (c > val + 1e-9) : (c < val - 1e-9)) { ok = false; break; }
         }
         if(!ok) continue;

         datetime bTime = env.BarTime(_Symbol, PERIOD_H1, b);
         if(GHostInHistory(r, bTime)) continue;

         // *fu6331 e54f8..e603f: once newest unbroken non-history pivot is found, evaluate it and exit b-loop!
         double dist = isBuy ? (val - bid) : (bid - val);
         if(dist < off + 0.05 - 1e-9) break;

         double entry = NormalizeDouble(MathRound((val + (isBuy ? -off : off)) * 100.0) / 100.0, digits);
         double sl    = NormalizeDouble(entry - dirSign * g_ghostSlots[s].slDist, digits);
         double tp    = NormalizeDouble(entry + dirSign * g_ghostSlots[s].tpDist, digits);

         if(g_ghostSlots[s].multiOrderMode == 1)
         {
            bool dup = false;
            int freeK = -1;
            for(int k = 0; k < MAX_GHOST_PEND; k++)
            {
               if(g_ghostPendTk[r][k] != 0)
               {
                  if(g_ghostPendBarT[r][k] == bTime) { dup = true; break; }
               }
               else if(freeK < 0) freeK = k;
            }
            if(dup || freeK < 0) break;

            ulong ordTk = 0, dealTk = 0;
            double fillPx = 0.0;
            if(SendEngineOrder(isBuy ? ORDER_TYPE_BUY_STOP : ORDER_TYPE_SELL_STOP,
                               magic, rawLot, entry, sl, tp, "", false, ordTk, dealTk, fillPx) && ordTk != 0)
            {
               g_ghostPendTk[r][freeK]    = ordTk;
               g_ghostPendPrice[r][freeK] = entry;
               g_ghostPendSetup[r][freeK] = now;
               g_ghostPendBarT[r][freeK]  = bTime;
            }
            break;
         }
         else
         {
            if(g_ghostPendTk[r][0] != 0)
            {
               if(g_ghostPendBarT[r][0] == bTime || MathAbs(g_ghostPendPrice[r][0] - entry) < 0.005)
                  break;
               if(!DeleteOrderDirect(g_ghostPendTk[r][0]))
                  break;
               g_ghostPendTk[r][0] = 0;
            }
            ulong ordTk = 0, dealTk = 0;
            double fillPx = 0.0;
            if(SendEngineOrder(isBuy ? ORDER_TYPE_BUY_STOP : ORDER_TYPE_SELL_STOP,
                               magic, rawLot, entry, sl, tp, "", false, ordTk, dealTk, fillPx) && ordTk != 0)
            {
               g_ghostPendTk[r][0]    = ordTk;
               g_ghostPendPrice[r][0] = entry;
               g_ghostPendSetup[r][0] = now;
               g_ghostPendBarT[r][0]  = bTime;
            }
            break; // single-order slot uses newest valid pivot
         }
      }
   }
}

//+------------------------------------------------------------------+
//| Titan Engine (*fu6302..*fu6309 — Modes 36, 38 + manage-only)     |
//+------------------------------------------------------------------+
bool     g_titanInit;
long     g_titanBarIdx;
datetime g_titanLastH1Time;
datetime g_titanLastD1Time;
datetime g_titanD1CacheTime;
bool     g_titanIsNewsDay;
double   g_titanD1High1;
double   g_titanD1Low1;
bool     g_titanD1Used[2];
double   g_titanPrevBid;
double   g_titanPrevAsk;
double   g_titanD1PrevBid;
double   g_titanD1PrevAsk;
datetime g_titanPrevTickTime;

// 64-slot H1 pivot table
bool     g_titanSlotUsed[MAX_TITAN_SLOTS];
double   g_titanSlotLvl[MAX_TITAN_SLOTS];
int      g_titanSlotDir[MAX_TITAN_SLOTS];
long     g_titanSlotBarIdx[MAX_TITAN_SLOTS];
datetime g_titanSlotTrigTime[MAX_TITAN_SLOTS];

// 2-tick H1 arming countdown
int      g_titanArmCount;
int      g_titanArmDir;
double   g_titanArmLvl;
double   g_titanArmTrig;

// Managed H1 market position (base + 54)
ulong    g_titanTicket;
int      g_titanDir;
double   g_titanEntry;
double   g_titanCurSL;
double   g_titanTarget;
datetime g_titanM1Check;
datetime g_titanM15Check;
double   g_titanM1Open;
double   g_titanM15Open;
bool     g_titanM1Done;
bool     g_titanM15Done;
bool     g_titanLockDone;

// 64-second mid-price ring buffer for D1 breakout momentum check
double   g_titanMidRing[64];
datetime g_titanMidSec[64];

bool TitanDetectH1Pivot(const int bar, const bool lookLow, const bool strictLeft)
{
   if(env.BarCount(_Symbol, PERIOD_H1) < bar + 27)
      return false;
   if(lookLow)
   {
      double val = env.BarLow(_Symbol, PERIOD_H1, bar);
      for(int off = -24; off <= 26; off++)
      {
         if(off == 0) continue;
         if(env.BarLow(_Symbol, PERIOD_H1, bar + off) <= val)
            return false;
      }
      if(strictLeft)
      {
         for(int k = bar - 25; k >= 1; k--)
            if(env.BarLow(_Symbol, PERIOD_H1, k) < val) return false;
      }
      return true;
   }
   double val = env.BarHigh(_Symbol, PERIOD_H1, bar);
   for(int off = -24; off <= 26; off++)
   {
      if(off == 0) continue;
      if(env.BarHigh(_Symbol, PERIOD_H1, bar + off) >= val)
         return false;
   }
   if(strictLeft)
   {
      for(int k = bar - 25; k >= 1; k--)
         if(env.BarHigh(_Symbol, PERIOD_H1, k) > val) return false;
   }
   return true;
}

void TitanInsertSlot(const double lvl, const int dir, const long barIdx)
{
   for(int i = 0; i < MAX_TITAN_SLOTS; i++)
   {
      if(g_titanSlotUsed[i] && g_titanSlotDir[i] == dir && MathAbs(g_titanSlotLvl[i] - lvl) < 1e-6)
         return;
   }
   int dst = -1;
   long oldestIdx = 0x7fffffff;
   int oldestSlot = 0;
   for(int i = 0; i < MAX_TITAN_SLOTS; i++)
   {
      if(!g_titanSlotUsed[i]) { dst = i; break; }
      if(g_titanSlotBarIdx[i] < oldestIdx) { oldestIdx = g_titanSlotBarIdx[i]; oldestSlot = i; }
   }
   if(dst < 0) dst = oldestSlot;
   g_titanSlotUsed[dst]     = true;
   g_titanSlotLvl[dst]      = lvl;
   g_titanSlotDir[dst]      = dir;
   g_titanSlotBarIdx[dst]   = barIdx;
   g_titanSlotTrigTime[dst] = 0;
}

double TitanCalcLot(const double mult)
{
   double raw = InpUseFixedLot ? (g_fixedLotEff * mult)
                               : (GetAdjustedBalance(true, true) * Inp_Lot_Percent * mult / 1000000.0);
   return RoundLot(_Symbol, raw);
}

void TitanUpdateMidRing(const datetime now, const double mid)
{
   int idx = (int)((long)now & 63);
   g_titanMidRing[idx] = mid;
   g_titanMidSec[idx]  = now;
}

bool TitanCheckMomentum(const datetime now, const double curMid, const int dir)
{
   double mid5 = curMid, mid30 = curMid;
   bool got5 = false, got30 = false;
   if((long)now > 4)
   {
      for(int back = 5; back >= 1; back--)
      {
         datetime t = now - back;
         int idx = (int)((long)t & 63);
         if(g_titanMidSec[idx] == t && g_titanMidRing[idx] > 0.0)
         {
            mid5 = g_titanMidRing[idx];
            got5 = true;
            break;
         }
      }
   }
   if((long)now > 29)
   {
      for(int back = 30; back >= 1; back--)
      {
         datetime t = now - back;
         int idx = (int)((long)t & 63);
         if(g_titanMidSec[idx] == t && g_titanMidRing[idx] > 0.0)
         {
            mid30 = g_titanMidRing[idx];
            got30 = true;
            break;
         }
      }
   }
   if(got5  && (curMid - mid5)  * (double)dir < 0.0) return false;
   if(got30 && (curMid - mid30) * (double)dir < 0.0) return false;
   return true;
}

void TitanManagePosition(const double ask, const double bid, const datetime now)
{
   if(g_titanTicket == 0 || !env.SelectPosition(g_titanTicket))
   {
      g_titanTicket = 0;
      g_titanDir    = 0;
      return;
   }

   int digits   = (int)env.SymbolInteger(_Symbol, SYMBOL_DIGITS);
   double curSL = env.PositionDouble(POSITION_SL);
   double curTP = env.PositionDouble(POSITION_TP);
   double refBid = (g_titanPrevBid > 0.0) ? g_titanPrevBid : bid;
   double refAsk = (g_titanPrevAsk > 0.0) ? g_titanPrevAsk : ask;

   bool favOk = true;
   if(!g_titanM1Done && now >= g_titanM1Check)
   {
      g_titanM1Done = true;
      double floorSL = (g_titanDir > 0) ? MathMax(curSL, g_titanEntry - 15.05)
                                        : ((curSL > 0.0) ? MathMin(curSL, g_titanEntry + 15.05) : (g_titanEntry + 15.05));
      floorSL = NormalizeDouble(floorSL, digits);
      if(MathAbs(floorSL - curSL) > 1e-9)
      {
         if(CoreModifyPositionSLTP(g_titanTicket, floorSL, curTP))
            curSL = floorSL;
      }
      favOk = ((refBid - g_titanM1Open) * (double)g_titanDir >= 0.0);
   }

   if(favOk && !g_titanM15Done && now >= g_titanM15Check)
   {
      g_titanM15Done = true;
      favOk = ((refBid - g_titanM15Open) * (double)g_titanDir >= 0.0);
   }

   if(!favOk)
   {
      if(ClosePositionDirect(g_titanTicket))
         g_titanTicket = 0;
      return;
   }

   // *fu6306 d692d..d6c9d: target take-profit (.rdata[0x3190]=0.0033 Buy, .rdata[0x3188]=0.003201 Sell)
   if(g_titanTarget > 0.0)
   {
      double mkt    = (g_titanDir > 0) ? bid : ask;
      double thresh = g_titanTarget * ((g_titanDir > 0) ? 0.0033 : 0.003201);
      if((mkt - g_titanTarget) * (double)g_titanDir >= thresh)
      {
         if(ClosePositionDirect(g_titanTicket))
            g_titanTicket = 0;
         return;
      }
   }

   MqlDateTime dt;
   TimeToStruct(now, dt);
   int todSec = dt.hour * 3600 + dt.min * 60 + dt.sec;
   if(dt.day_of_week == 5 && todSec > 82619)
   {
      if(ClosePositionDirect(g_titanTicket))
         g_titanTicket = 0;
      return;
   }

   if(!g_titanLockDone && g_titanPrevTickTime > 0 && ((long)now / 60) != ((long)g_titanPrevTickTime / 60))
   {
      double fav = (g_titanDir > 0) ? (refBid - g_titanEntry) : (g_titanEntry - refAsk);
      if(fav >= g_titanEntry * 0.0013)
      {
         g_titanLockDone = true;
         double lockSL = NormalizeDouble(g_titanEntry * (1.0 + (double)g_titanDir * (0.0335 / 100.0)), digits);
         CoreModifyPositionSLTP(g_titanTicket, lockSL, curTP);
      }
   }
}

void RunTitan(const bool modeIs36or38)
{
   datetime now = env.Clock();
   double ask = env.SymbolDouble(_Symbol, SYMBOL_ASK);
   double bid = env.SymbolDouble(_Symbol, SYMBOL_BID);
   if(ask <= 0.0 || bid <= 0.0) return;

   int digits = (int)env.SymbolInteger(_Symbol, SYMBOL_DIGITS);
   int titanPos54Cnt = 0;

   // 1. Every-tick open position scan (trails base+53 even when !modeIs36or38)
   for(int i = env.OpenCount() - 1; i >= 0; i--)
   {
      ulong tk = env.PositionTicket(i);
      if(tk == 0 || env.PositionString(POSITION_SYMBOL) != _Symbol) continue;
      long m = env.PositionInteger(POSITION_MAGIC);
      if(m == g_baseMagic + 54)
      {
         titanPos54Cnt++;
         if(g_titanTicket == 0)
         {
            g_titanTicket = tk;
            g_titanDir    = ((ENUM_POSITION_TYPE)env.PositionInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? 1 : -1;
            g_titanEntry  = env.PositionDouble(POSITION_PRICE_OPEN);
            g_titanTarget = g_titanEntry;
            g_titanM1Done = true;
            g_titanM15Done = true;
         }
      }
      else if(m == g_baseMagic + 53)
      {
         bool isBuy   = ((ENUM_POSITION_TYPE)env.PositionInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
         double dir   = isBuy ? 1.0 : -1.0;
         double open  = env.PositionDouble(POSITION_PRICE_OPEN);
         double curSL = env.PositionDouble(POSITION_SL);
         double curTP = env.PositionDouble(POSITION_TP);
         double prof  = isBuy ? (bid - open) : (open - ask);
         if(prof >= 1.0 - 1e-9)
         {
            double candSL = NormalizeDouble(isBuy ? (bid - 0.8) : (ask + 0.8), digits);
            if(curSL <= 0.0 || (candSL - curSL) * dir > 1e-9)
               CoreModifyPositionSLTP(tk, candSL, curTP);
         }
      }
   }

   if(!modeIs36or38)
   {
      TitanManagePosition(ask, bid, now);
      g_titanPrevBid      = bid;
      g_titanPrevAsk      = ask;
      g_titanPrevTickTime = now;
      return;
   }

   double mid = 0.5 * (bid + ask);
   TitanUpdateMidRing(now, mid);

   // 2. D1 bar cache & news-day refresh (*fu6309 d7fe0..d80d4: resets D1PrevBid/Ask only)
   datetime d1Time = env.BarTime(_Symbol, PERIOD_D1, 0);
   if(d1Time > 0 && d1Time != g_titanLastD1Time)
   {
      g_titanLastD1Time  = d1Time;
      g_titanD1CacheTime = now;
      g_titanIsNewsDay   = IsTitanNewsDay(now);
      g_titanD1High1     = env.BarHigh(_Symbol, PERIOD_D1, 1);
      g_titanD1Low1      = env.BarLow(_Symbol, PERIOD_D1, 1);
      g_titanD1Used[0]   = g_titanIsNewsDay;
      g_titanD1Used[1]   = g_titanIsNewsDay;
      g_titanD1PrevBid   = bid;
      g_titanD1PrevAsk   = ask;
   }

   // 3. H1 64-slot pivot table init & bar update
   datetime h1Time = env.BarTime(_Symbol, PERIOD_H1, 0);
   if(!g_titanInit && env.BarCount(_Symbol, PERIOD_H1) >= 168)
   {
      g_titanInit       = true;
      g_titanBarIdx     = 100000;
      g_titanLastH1Time = h1Time;
      for(int i = 0; i < MAX_TITAN_SLOTS; i++) g_titanSlotUsed[i] = false;
      for(int b = 140; b >= 25; b--)
      {
         if(TitanDetectH1Pivot(b, false, true))
            TitanInsertSlot(env.BarHigh(_Symbol, PERIOD_H1, b), 1, g_titanBarIdx - b);
         if(TitanDetectH1Pivot(b, true, true))
            TitanInsertSlot(env.BarLow(_Symbol, PERIOD_H1, b), -1, g_titanBarIdx - b);
      }
   }
   else if(g_titanInit && h1Time > 0 && h1Time != g_titanLastH1Time)
   {
      g_titanLastH1Time = h1Time;
      g_titanBarIdx++;
      if(TitanDetectH1Pivot(25, false, false))
         TitanInsertSlot(env.BarHigh(_Symbol, PERIOD_H1, 25), 1, g_titanBarIdx - 25);
      if(TitanDetectH1Pivot(25, true, false))
         TitanInsertSlot(env.BarLow(_Symbol, PERIOD_H1, 25), -1, g_titanBarIdx - 25);
      for(int i = 0; i < MAX_TITAN_SLOTS; i++)
      {
         if(g_titanSlotUsed[i] && (g_titanBarIdx - g_titanSlotBarIdx[i]) >= 141)
            g_titanSlotUsed[i] = false;
      }
   }

   bool allowEntries = (g_propStopReason == 0 && CountRequests24h() < 1500 &&
                        IsTradeSessionOpen(_Symbol) && SpreadBelowMax(g_maxSpreadPts));

   // 4. H1 2-tick countdown execution (magic = base + 54)
   if(g_titanArmCount > 0)
   {
      g_titanArmCount--;
      if(g_titanArmCount == 0 && titanPos54Cnt == 0 && g_titanTicket == 0 && allowEntries)
      {
         int dir = g_titanArmDir;
         double lot = TitanCalcLot(0.5);
         double sl  = NormalizeDouble((dir > 0) ? (g_titanArmLvl * 0.999525 - 15.0) : (g_titanArmTrig + 15.0), digits);
         ulong ordTk = 0, dealTk = 0;
         double fillPx = 0.0;
         if(SendEngineOrder((dir > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL,
                            g_baseMagic + 54, lot, (dir > 0) ? ask : bid, sl, 0.0, "", false, ordTk, dealTk, fillPx))
         {
            ulong posTk = 0;
            for(int pi = env.OpenCount() - 1; pi >= 0; pi--)
            {
               ulong ptk = env.PositionTicket(pi);
               if(ptk != 0 && env.PositionInteger(POSITION_MAGIC) == g_baseMagic + 54)
               {
                  posTk = ptk;
                  fillPx = env.PositionDouble(POSITION_PRICE_OPEN);
                  break;
               }
            }
            g_titanTicket   = (posTk != 0) ? posTk : ordTk;
            g_titanDir      = dir;
            g_titanEntry    = fillPx;
            g_titanCurSL    = sl;
            g_titanTarget   = g_titanArmLvl * (1.0 + (double)dir * (-0.045 / 100.0));
            g_titanM1Check  = (datetime)(((long)now / 60) * 60 + 60);
            g_titanM15Check = (datetime)(((long)now / 900) * 900 + 900);
            g_titanM1Open   = env.BarOpen(_Symbol, PERIOD_M1, 0);
            g_titanM15Open  = env.BarOpen(_Symbol, PERIOD_M15, 0);
            g_titanM1Done   = false;
            g_titanM15Done  = false;
            g_titanLockDone = false;
            titanPos54Cnt   = 1;
         }
      }
   }

   TitanManagePosition(ask, bid, now);

   // 5. Tick scan of 64 H1 pivot slots (*fu6309 d996c..d9c25: uses bid & prevBid for BOTH Buy and Sell!)
   if(g_titanPrevBid > 0.0)
   {
      bool sprOk = SpreadBelowMax(g_maxSpreadPts);
      for(int i = 0; i < MAX_TITAN_SLOTS; i++)
      {
         if(!g_titanSlotUsed[i]) continue;
         double lvl = g_titanSlotLvl[i];
         if(g_titanSlotDir[i] > 0)
         {
            if(g_titanPrevBid > lvl)
            {
               g_titanSlotUsed[i] = false;
               continue;
            }
            double trig = lvl * 0.99948;
            if(bid >= trig && g_titanPrevBid < trig && sprOk &&
               g_titanArmCount <= 0 && titanPos54Cnt == 0 && g_titanTicket == 0 &&
               !g_titanIsNewsDay && (long)(now - g_titanD1CacheTime) >= 300 &&
               (long)(now - g_titanSlotTrigTime[i]) >= 60)
            {
               g_titanSlotTrigTime[i] = now;
               g_titanArmCount = 2;
               g_titanArmDir   = 1;
               g_titanArmLvl   = lvl;
               g_titanArmTrig  = trig;
            }
         }
         else
         {
            if(g_titanPrevBid < lvl)
            {
               g_titanSlotUsed[i] = false;
               continue;
            }
            double trig = lvl * 1.00061;
            if(bid <= trig && g_titanPrevBid > trig && sprOk &&
               g_titanArmCount <= 0 && titanPos54Cnt == 0 && g_titanTicket == 0 &&
               !g_titanIsNewsDay && (long)(now - g_titanD1CacheTime) >= 300 &&
               (long)(now - g_titanSlotTrigTime[i]) >= 60)
            {
               g_titanSlotTrigTime[i] = now;
               g_titanArmCount = 2;
               g_titanArmDir   = -1;
               g_titanArmLvl   = lvl;
               g_titanArmTrig  = trig;
            }
         }
      }

      // 6. D1 Breakout (magic = base + 53, *fu6309 d8e93..d936d)
      if(!g_titanD1Used[0] && g_titanD1High1 > 0.0 && g_titanD1PrevAsk > 0.0 &&
         ask >= g_titanD1High1 - 0.98 && g_titanD1PrevAsk < g_titanD1High1 - 0.98)
      {
         g_titanD1Used[0] = true;
         if(allowEntries && (long)(now - g_titanD1CacheTime) >= 300 && TitanCheckMomentum(now, mid, 1))
         {
            double lot = TitanCalcLot(1.0);
            double sl  = NormalizeDouble(bid - 4.0, digits);
            double tp  = NormalizeDouble(bid + 51.0, digits);
            ulong ordTk = 0, dealTk = 0; double fillPx = 0.0;
            SendEngineOrder(ORDER_TYPE_BUY, g_baseMagic + 53, lot, ask, sl, tp, "", false, ordTk, dealTk, fillPx);
         }
      }
      if(!g_titanD1Used[1] && g_titanD1Low1 > 0.0 && g_titanD1PrevBid > 0.0 &&
         bid <= g_titanD1Low1 + 0.98 && g_titanD1PrevBid > g_titanD1Low1 + 0.98)
      {
         g_titanD1Used[1] = true;
         if(allowEntries && (long)(now - g_titanD1CacheTime) >= 300 && TitanCheckMomentum(now, mid, -1))
         {
            double lot = TitanCalcLot(1.0);
            double sl  = NormalizeDouble(ask + 4.0, digits);
            double tp  = NormalizeDouble(ask - 51.0, digits);
            ulong ordTk = 0, dealTk = 0; double fillPx = 0.0;
            SendEngineOrder(ORDER_TYPE_SELL, g_baseMagic + 53, lot, bid, sl, tp, "", false, ordTk, dealTk, fillPx);
         }
      }
   }

   g_titanPrevBid      = bid;
   g_titanPrevAsk      = ask;
   g_titanD1PrevBid    = bid;
   g_titanD1PrevAsk    = ask;
   g_titanPrevTickTime = now;
}

//+------------------------------------------------------------------+
//| Hoggy Engine (*fu998, *fu6311, *fu6312 — Modes 37, 38)           |
//+------------------------------------------------------------------+
bool     g_hoggyInit;
long     g_hoggyBarCounter;
datetime g_hoggyLastH1Bar;
int      g_hoggyCount;
int      g_hoggyState[MAX_HOGGY_QUEUE];
int      g_hoggySlotOf[MAX_HOGGY_QUEUE];
double   g_hoggyRawLvl[MAX_HOGGY_QUEUE];
double   g_hoggyEntry[MAX_HOGGY_QUEUE];
long     g_hoggyBarIdx[MAX_HOGGY_QUEUE];
ulong    g_hoggyTicket[MAX_HOGGY_QUEUE];
datetime g_hoggySetupTime[MAX_HOGGY_QUEUE];
datetime g_hoggyCooldownUntil[MAX_HOGGY_QUEUE];
bool     g_hoggyMovedAway[MAX_HOGGY_QUEUE];
bool     g_hoggyCrossedRaw[MAX_HOGGY_QUEUE];
double   g_hoggyPrevBid;
double   g_hoggyPrevAsk;
datetime g_hoggyPrevTickTime;

void InitHoggySlots()
{
   SHoggySlot s[10] = {
      { 1, 0.0006259, 1.9, 15.0, 20, 12, 136, 15, 900, 0.0415, 36 },
      { 1, 0.0005007, 2.0, 15.0, 20, 18, 127, 20, 300, 0.0332, 37 },
      { 1, 0.0005665, 2.2, 14.0, 25, 18, 221, 55, 900, 0.0306, 38 },
      { 1, 0.0004576, 2.2, 21.0,  8, 18, 105, 30, 900, 0.0306, 39 },
      { 1, 0.0005388, 2.3, 14.0, 20, 18, 135, 60, 900, 0.0300, 40 },
      {-1, 0.0006390, 1.8, 16.0, 20, 16, 169, 20, 300, 0.0337, 41 },
      {-1, 0.0005158, 2.0, 14.0, 25, 16, 111, 30, 900, 0.0306, 42 },
      {-1, 0.0005356, 2.1, 13.0, 10, 12, 260, 15, 900, 0.0425, 43 },
      {-1, 0.0006350, 1.8, 16.0, 20, 22, 169, 60, 900, 0.0300, 44 },
      {-1, 0.0005158, 2.0, 14.0, 25, 16, 111, 55, 900, 0.0306, 50 }
   };
   for(int i = 0; i < 10; i++)
      g_hoggySlots[i] = s[i];
}

// *fu6311 (d9d5c..d9f37): newer bars [bar-i1 .. bar-1] STRICT; older bars [bar+1 .. bar+i0] allow ties
bool HoggyIsPivot(const int sIdx, const int bar)
{
   int nOlder = g_hoggySlots[sIdx].i0;
   int nNewer = g_hoggySlots[sIdx].i1;
   bool lookHigh = (g_hoggySlots[sIdx].dir > 0);
   if(env.BarCount(_Symbol, PERIOD_H1) < bar + nOlder + 2)
      return false;
   double val = lookHigh ? env.BarHigh(_Symbol, PERIOD_H1, bar) : env.BarLow(_Symbol, PERIOD_H1, bar);
   if(val <= 0.0) return false;

   for(int k = MathMax(1, bar - nNewer); k <= bar - 1; k++)
   {
      double c = lookHigh ? env.BarHigh(_Symbol, PERIOD_H1, k) : env.BarLow(_Symbol, PERIOD_H1, k);
      if(lookHigh ? (c >= val) : (c <= val))
         return false;
   }
   for(int k = bar + 1; k <= bar + nOlder; k++)
   {
      double c = lookHigh ? env.BarHigh(_Symbol, PERIOD_H1, k) : env.BarLow(_Symbol, PERIOD_H1, k);
      if(lookHigh ? (c > val) : (c < val))
         return false;
   }
   return true;
}

bool HoggyDeletePending(const ulong ticket)
{
   if(IsInMarketClosedCooldown() || !IsTradeSessionOpen(_Symbol))
      return false;
   MqlTradeRequest req; ZeroMemory(req);
   MqlTradeResult  res; ZeroMemory(res);
   req.action = TRADE_ACTION_REMOVE;
   req.order  = ticket;
   bool ok = env.Submit(req, res);
   RecordTradeRequest();
   if(!ok)
      RecordTradeRetcodeForCooldown(res.retcode);
   return ok;
}

bool HoggyClosedMoveOver1Pt(const ulong posId, const double dir, const datetime now)
{
   if(posId == 0) return false;
   if(!env.SelectPositionHistory((long)posId))
      env.SelectHistory(0, now + 60);
   double entryPx = 0.0, exitPx = 0.0;
   int dtot = env.DealCount();
   for(int di = 0; di < dtot; di++)
   {
      ulong dtk = env.DealTicket(di);
      if(dtk == 0) continue;
      if((ulong)env.DealInteger(dtk, DEAL_POSITION_ID) != posId) continue;
      long de = env.DealInteger(dtk, DEAL_ENTRY);
      if(de == DEAL_ENTRY_IN)
         entryPx = env.DealDouble(dtk, DEAL_PRICE);
      else if(de == DEAL_ENTRY_OUT || de == DEAL_ENTRY_INOUT)
         exitPx = env.DealDouble(dtk, DEAL_PRICE);
   }
   return (entryPx > 0.0 && exitPx > 0.0 && (exitPx - entryPx) * dir > 1.0);
}

void HoggyEnqueue(const int slotIdx, const double rawLvl, const long itemBarIdx)
{
   for(int k = 0; k < g_hoggyCount; k++)
   {
      if(g_hoggyState[k] != 3 && g_hoggySlotOf[k] == slotIdx && g_hoggyBarIdx[k] == itemBarIdx)
         return;
   }
   int dst = -1;
   for(int k = 0; k < g_hoggyCount; k++)
      if(g_hoggyState[k] == 3) { dst = k; break; }
   if(dst < 0)
   {
      if(g_hoggyCount >= MAX_HOGGY_QUEUE) return;
      dst = g_hoggyCount++;
   }
   double entry = MathRound(rawLvl * (1.0 - (double)g_hoggySlots[slotIdx].dir * g_hoggySlots[slotIdx].f0) * 100.0) / 100.0;
   g_hoggyState[dst]         = 0;
   g_hoggySlotOf[dst]        = slotIdx;
   g_hoggyRawLvl[dst]        = rawLvl;
   g_hoggyEntry[dst]         = entry;
   g_hoggyBarIdx[dst]        = itemBarIdx;
   g_hoggyTicket[dst]        = 0;
   g_hoggySetupTime[dst]     = 0;
   g_hoggyCooldownUntil[dst] = 0;
   g_hoggyMovedAway[dst]     = false;
   g_hoggyCrossedRaw[dst]    = false;
}

void RunHoggy(const bool modeIs37or38)
{
   double bid = env.SymbolDouble(_Symbol, SYMBOL_BID);
   double ask = env.SymbolDouble(_Symbol, SYMBOL_ASK);
   if(bid <= 0.0 || ask <= 0.0) return;
   int digits = (int)env.SymbolInteger(_Symbol, SYMBOL_DIGITS);

   // 1. Every-tick position trailing on ALL modes (*fu904 0662e..06ce4)
   for(int i = env.OpenCount() - 1; i >= 0; i--)
   {
      ulong tk = env.PositionTicket(i);
      if(tk == 0 || env.PositionString(POSITION_SYMBOL) != _Symbol) continue;
      long m = env.PositionInteger(POSITION_MAGIC);
      int sMatch = -1;
      for(int s = 0; s < 10; s++)
         if(m == g_baseMagic + g_hoggySlots[s].magicOff) { sMatch = s; break; }
      if(sMatch < 0) continue;

      bool isBuy   = ((ENUM_POSITION_TYPE)env.PositionInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      double dir   = isBuy ? 1.0 : -1.0;
      double open  = env.PositionDouble(POSITION_PRICE_OPEN);
      double curSL = env.PositionDouble(POSITION_SL);
      double curTP = env.PositionDouble(POSITION_TP);
      double curPx = isBuy ? bid : ask;
      double move  = (curPx - open) * dir;
      if(move >= 1.0 - 1e-9)
      {
         double lockMove = MathMax(0.5 * move, move - open * (g_hoggySlots[sMatch].f3 / 100.0));
         double candSL   = NormalizeDouble(open + dir * lockMove, digits);
         if(curSL <= 0.0 || (candSL - curSL) * dir > 1e-9)
            CoreModifyPositionSLTP(tk, candSL, curTP);
      }
   }

   if(!modeIs37or38)
      return;

   datetime now = env.Clock();
   datetime h1Bar = env.BarTime(_Symbol, PERIOD_H1, 0);
   if(h1Bar <= 0) return;

   // 2. Initial historical H1 pivot backfill or new-H1-bar check at b = i1 + 1
   if(!g_hoggyInit)
   {
      g_hoggyInit       = true;
      g_hoggyBarCounter = 100000;
      g_hoggyLastH1Bar  = h1Bar;
      for(int s = 0; s < 10; s++)
      {
         bool lookHigh = (g_hoggySlots[s].dir > 0);
         for(int b = g_hoggySlots[s].i2; b >= g_hoggySlots[s].i1 + 1; b--)
         {
            if(!HoggyIsPivot(s, b)) continue;
            double lvl = lookHigh ? env.BarHigh(_Symbol, PERIOD_H1, b) : env.BarLow(_Symbol, PERIOD_H1, b);
            bool broken = false;
            for(int c = b - g_hoggySlots[s].i1 - 1; c >= 0; c--)
            {
               double v = lookHigh ? env.BarHigh(_Symbol, PERIOD_H1, c) : env.BarLow(_Symbol, PERIOD_H1, c);
               if(lookHigh ? (v > lvl) : (v < lvl)) { broken = true; break; }
            }
            if(!broken)
               HoggyEnqueue(s, lvl, g_hoggyBarCounter - b);
         }
      }
      g_hoggyPrevBid      = bid;
      g_hoggyPrevAsk      = ask;
      g_hoggyPrevTickTime = now;
      return;
   }
   else if(h1Bar != g_hoggyLastH1Bar)
   {
      g_hoggyLastH1Bar = h1Bar;
      g_hoggyBarCounter++;
      for(int s = 0; s < 10; s++)
      {
         int b = g_hoggySlots[s].i1 + 1;
         if(HoggyIsPivot(s, b))
         {
            double lvl = (g_hoggySlots[s].dir > 0) ? env.BarHigh(_Symbol, PERIOD_H1, b) : env.BarLow(_Symbol, PERIOD_H1, b);
            HoggyEnqueue(s, lvl, g_hoggyBarCounter - b);
         }
      }
      for(int k = 0; k < g_hoggyCount; k++)
      {
         if(g_hoggyState[k] == 0)
         {
            int s = g_hoggySlotOf[k];
            if((g_hoggyBarCounter - g_hoggyBarIdx[k]) > g_hoggySlots[s].i2)
               g_hoggyState[k] = 3;
         }
      }
   }

   MqlDateTime dt;
   TimeToStruct(now, dt);
   bool canPlace = (g_propStopReason == 0 && CountRequests24h() < 1500 &&
                    IsTradeSessionOpen(_Symbol) && SpreadBelowMax(g_maxSpreadPts));
   double baseLot = InpUseFixedLot ? g_fixedLotEff : (GetAdjustedBalance(true, true) * Inp_Lot_Percent / 1000000.0);

   // 3. 600-slot state machine
   for(int k = 0; k < g_hoggyCount; k++)
   {
      int st = g_hoggyState[k];
      if(st == 3) continue;
      int s = g_hoggySlotOf[k];
      bool isBuy = (g_hoggySlots[s].dir > 0);
      double dir = isBuy ? 1.0 : -1.0;

      if(st == 1)
      {
         ulong tk = g_hoggyTicket[k];
         long i4Sec = g_hoggySlots[s].i4;
         datetime alignedCd = (datetime)((((long)now / i4Sec) + 1) * i4Sec);
         if(env.SelectPending(tk))
         {
            bool expTimeHit = ((long)(now - g_hoggySetupTime[k]) >= (long)g_hoggySlots[s].i3 * 3600);
            bool friLate    = (dt.day_of_week == 5 && dt.hour >= 22);
            if(expTimeHit || friLate)
            {
               if(HoggyDeletePending(tk))
               {
                  g_hoggyState[k]         = 0;
                  g_hoggyCooldownUntil[k] = alignedCd;
               }
            }
            continue;
         }

         // Order disappeared -> check if filled into position (*fu904 076a6..079cf)
         ulong foundPos = 0;
         if(env.SelectPosition(tk))
            foundPos = tk;
         else
         {
            for(int pi = env.OpenCount() - 1; pi >= 0; pi--)
            {
               ulong ptk = env.PositionTicket(pi);
               if(ptk != 0 && env.PositionInteger(POSITION_MAGIC) == g_baseMagic + g_hoggySlots[s].magicOff)
               {
                  bool alreadyClaimed = false;
                  for(int q = 0; q < g_hoggyCount; q++)
                     if(q != k && g_hoggyState[q] == 2 && g_hoggyTicket[q] == ptk) { alreadyClaimed = true; break; }
                  if(!alreadyClaimed) { foundPos = ptk; break; }
               }
            }
         }
         if(foundPos != 0)
         {
            g_hoggyTicket[k] = foundPos;
            g_hoggyState[k]  = 2;
            if(isBuy ? (bid > g_hoggyRawLvl[k]) : (bid < g_hoggyRawLvl[k]))
               g_hoggyCrossedRaw[k] = true;
         }
         else
         {
            bool wasFilled = false;
            if(env.PastOrder(tk) || (env.SelectHistory(0, now + 60) && env.PastOrder(tk)))
               wasFilled = (env.PastOrderInteger(tk, ORDER_STATE) == ORDER_STATE_FILLED);
            if(wasFilled)
            {
               if(isBuy ? (bid > g_hoggyRawLvl[k]) : (bid < g_hoggyRawLvl[k]))
                  g_hoggyCrossedRaw[k] = true;
               if(g_hoggyCrossedRaw[k] || HoggyClosedMoveOver1Pt(tk, dir, now))
                  g_hoggyState[k] = 3;
               else
               {
                  g_hoggyState[k]         = 0;
                  g_hoggyCooldownUntil[k] = alignedCd;
               }
            }
            else
            {
               g_hoggyState[k]         = 0;
               g_hoggyCooldownUntil[k] = alignedCd;
            }
         }
         continue;
      }

      if(st == 2)
      {
         if(env.SelectPosition(g_hoggyTicket[k]))
         {
            if(isBuy ? (bid > g_hoggyRawLvl[k]) : (bid < g_hoggyRawLvl[k]))
               g_hoggyCrossedRaw[k] = true;
         }
         else
         {
            // *fu904 07741..0794f & 0802a..08075: retire ONLY if raw crossed or (exitPx - entryPx)*dir > 1.0
            bool retire = g_hoggyCrossedRaw[k] || HoggyClosedMoveOver1Pt(g_hoggyTicket[k], dir, now);
            if(retire)
               g_hoggyState[k] = 3;
            else
            {
               long i4Sec = g_hoggySlots[s].i4;
               g_hoggyState[k]         = 0;
               g_hoggyCooldownUntil[k] = (datetime)((((long)now / i4Sec) + 1) * i4Sec);
            }
         }
         continue;
      }

      // st == 0: retire if raw level broken by bid
      if(isBuy ? (bid > g_hoggyRawLvl[k]) : (bid < g_hoggyRawLvl[k]))
      {
         g_hoggyState[k] = 3;
         continue;
      }
      if(!canPlace) continue;
      if(now < g_hoggyCooldownUntil[k]) continue;
      if(dt.day_of_week == 5 && dt.hour > 21) continue;

      double entry = NormalizeDouble(g_hoggyEntry[k], digits);
      double mkt   = isBuy ? ask : bid;
      double gap   = (entry - mkt) * dir;
      if(gap <= 0.0) continue;
      if(gap > 6.75)
      {
         g_hoggyMovedAway[k] = true;
         continue;
      }
      double prevMkt   = isBuy ? g_hoggyPrevAsk : g_hoggyPrevBid;
      double prevGap   = (entry - prevMkt) * dir;
      long   i4Sec0    = g_hoggySlots[s].i4;
      bool   crossedIn = (g_hoggyMovedAway[k] && g_hoggyPrevAsk > 0.0 && prevGap > 6.75);
      bool   newI4Bar  = (g_hoggyPrevTickTime > 0 && ((long)now / i4Sec0) != ((long)g_hoggyPrevTickTime / i4Sec0));
      if(!crossedIn && !newI4Bar)
         continue;

      double sl = NormalizeDouble(entry - dir * g_hoggySlots[s].f1, digits);
      double tp = NormalizeDouble(entry + dir * g_hoggySlots[s].f2, digits);
      ulong ordTk = 0, dealTk = 0; double fillPx = 0.0;
      if(SendEngineOrder(isBuy ? ORDER_TYPE_BUY_STOP : ORDER_TYPE_SELL_STOP,
                         g_baseMagic + g_hoggySlots[s].magicOff, baseLot, entry, sl, tp, "", false, ordTk, dealTk, fillPx) && ordTk != 0)
      {
         g_hoggyTicket[k]    = ordTk;
         g_hoggySetupTime[k] = now;
         g_hoggyState[k]     = 1;
      }
   }

   g_hoggyPrevBid      = bid;
   g_hoggyPrevAsk      = ask;
   g_hoggyPrevTickTime = now;
}

//+------------------------------------------------------------------+
//| ComboReaper Engine (*fu6272, *fu6274, *fu6279, *fu6323)          |
//+------------------------------------------------------------------+




int             g_reaperModeCur;
int             g_reaperSmoothCur;
bool            g_reaperM1Ready;
double          g_reaperPeakBal;
SReaperGroup    g_reaperGroups[8];


// M1 history rolling cache (oldest-first 0..g_reaperBars-1)
double          g_reaperHi[];
double          g_reaperLo[];
datetime        g_reaperTm[];
int             g_reaperBars;
datetime        g_reaperLastM1Bar;

// 14 strategies x 8 pending slots
bool            g_reaperSlotActive[14][8];
ulong           g_reaperSlotTicket[14][8];
double          g_reaperSlotPrice[14][8];
datetime        g_reaperSlotExp[14][8];
bool            g_reaperNeedRescan[14];
bool            g_reaperFilledFlag[14];
datetime        g_reaperLastScanTime[14];
datetime        g_reaperOrphanSweepDay;
datetime        g_reaperNfpFlatDay;

// 64-slot open position state tracker
SReaperPosTrack g_reaperPos[64];
int             g_reaperPosCnt;

void ParseReaperMinString(const int slotIdx, const string s)
{
   string parts[];
   int n = StringSplit(s, ' ', parts);
   for(int i = 0; i < n; i++)
   {
      int m = (int)StringToInteger(parts[i]);
      if(m >= 0 && m < REAPER_MIN_SLOTS)
         g_reaperCfgs[slotIdx].allowedMin[m] = true;
   }
   g_reaperCfgs[slotIdx].hasMinFilter = (n > 0);
}

void InitComboReaper(const int branchMode)
{
   g_reaperModeCur   = branchMode;
   g_reaperSmoothCur = g_effSmooth;

   double denoms[8]      = {0.0, 2005.0, 2005.0, 2005.0, 1600.0, 2600.0, 2400.0, 2600.0};
   double slPts[8]       = {0.0,   61.0,   10.0,    7.0,    8.0,   53.0,  101.0,   22.5};
   double tpPts[8]       = {0.0,   14.5,   41.0,   33.0,   49.0,    9.0,    8.0,   14.5};
   double b1Stg1Start[8] = {0.0,   10.0,    6.0,    4.0,    6.0,    3.0,    4.0,    4.0};
   double b1Stg1Off[8]   = {0.0,    1.2,    1.0,    0.0,    2.0,    0.8,    0.8,    0.3};
   double b1Stg2Start[8] = {0.0,    1e9,   14.0,    4.0,   13.0,    6.0,    8.0,   10.0};
   double b1Stg2Dist[8]  = {0.0,    2.0,    5.0,    5.5,   14.0,    5.7,    2.0,    5.0};
   double stg3AdvDef[8]  = {0.0,   15.0,    1e9,    1e9,    1e9,   20.0,   20.0,    1e9};

   int smLow = g_effSmooth & (~2);
   for(int g = 0; g < 8; g++)
   {
      g_reaperGroups[g].denom         = denoms[g];
      g_reaperGroups[g].m1CandleExit  = (g != 4);
      g_reaperGroups[g].m15CandleExit = true;

      if(branchMode != 0) // Mode 29 (branchMode == 1)
      {
         g_reaperGroups[g].slPts     = slPts[g];
         g_reaperGroups[g].tpPts     = tpPts[g];
         g_reaperGroups[g].stg1Start = b1Stg1Start[g];
         g_reaperGroups[g].stg1Off   = b1Stg1Off[g];
         g_reaperGroups[g].stg2Start = b1Stg2Start[g];
         g_reaperGroups[g].stg2Dist  = b1Stg2Dist[g];
         g_reaperGroups[g].stg3Adv   = stg3AdvDef[g];
         g_reaperGroups[g].stg3Dist  = 3.0;
         if(smLow == 1)
         {
            g_reaperGroups[g].stg1Start *= 0.35;
            g_reaperGroups[g].stg1Off    = 0.5;
         }
         if(g == 1)      { g_reaperGroups[g].stg3Adv = 17.0; g_reaperGroups[g].stg3Dist = 7.3; }
         else if(g == 5) { g_reaperGroups[g].stg3Dist = 2.9; }
         else if(g == 6) { g_reaperGroups[g].stg3Dist = 3.86; }
      }
      else // Modes 28 & 30 (branchMode == 0, 0x39859a == 1, 0x39859b == 1)
      {
         g_reaperGroups[g].slPts     = slPts[g] * 0.6;
         g_reaperGroups[g].tpPts     = tpPts[g] * 1.25;
         g_reaperGroups[g].stg1Start = b1Stg1Start[g] * ((smLow == 1) ? 0.35 : 0.75);
         g_reaperGroups[g].stg1Off   = (smLow == 1) ? 0.5 : 0.3;
         g_reaperGroups[g].stg2Start = b1Stg2Start[g];
         g_reaperGroups[g].stg2Dist  = b1Stg2Dist[g];
         g_reaperGroups[g].stg3Adv   = 1e9;
         g_reaperGroups[g].stg3Dist  = 3.0;
      }
   }

   double p30s[14]    = {1.6, 2.75, 0.73, 1.7, 1.2, 1.3, 1.0, 0.4, 1.1, 1.2, 1.45, 1.15, 1.45, 0.07};
   int    minAges[14] = {4174, 4254, 4254, 3684, 2854, 2908, 1861, 1879, 1142, 1115, 1444, 1422, 1382, 1399};
   int    pivWins[14] = {33392, 31677, 22307, 27548, 12639, 10502, 3808, 3526, 1861, 1829, 1542, 1564, 1476, 1520};
   int    maxLks[14]  = {380160, 165276, 301470, 150264, 74520, 66240, 49125, 16926, 12411, 15384, 28854, 24363, 8856, 20385};
   int    maxPds[14]  = {1, 2, 1, 1, 1, 1, 1, 2, 2, 2, 2, 2, 2, 2};
   int    expHrs[14]  = {36, 36, 480, 480, 432, 432, 192, 192, 30, 30, 20, 20, 60, 60};
   int    p48s[14]    = {3600,3600,3600,3600,3600,3600,3600,3600,3600,3600,3600,3600,3600,3600};
   int    p50s[14]    = {3600, 900,3600,3600, 900,3600,3600, 900,3600, 900,3600, 900, 900,3600};
   bool   dlEnf[14]   = {true, false, false, true, true, true, true, true, false, true, true, false, false, false};

   for(int i = 0; i < 14; i++)
   {
      g_reaperCfgs[i].idx          = i;
      g_reaperCfgs[i].magicGrp     = (i / 2) + 1;
      g_reaperCfgs[i].dirFlag      = (i % 2); // 0=Sell, 1=Buy
      g_reaperCfgs[i].p30          = p30s[i];
      g_reaperCfgs[i].minAge       = minAges[i];
      g_reaperCfgs[i].pivotWin     = pivWins[i];
      g_reaperCfgs[i].maxLook      = maxLks[i];
      g_reaperCfgs[i].maxPend      = maxPds[i];
      g_reaperCfgs[i].expHours     = expHrs[i];
      g_reaperCfgs[i].p48          = p48s[i];
      g_reaperCfgs[i].p50          = p50s[i];
      g_reaperCfgs[i].hasMinFilter = false;
      g_reaperCfgs[i].enforceMin   = dlEnf[i];
      g_reaperNeedRescan[i]        = true;
      g_reaperFilledFlag[i]        = false;
      ArrayInitialize(g_reaperCfgs[i].allowedMin, false);
   }

   string f0 = "62 990";
   string f2 = "62 990 1020";
   string f3 = "62 240 300 960 990 1020 1080 1200 1260 1380";
   string f6 = "62 240 480 720 960 990 1200";
   string f7 = "62 240 300 480 720 960 990 1200";
   string f8 = "62 120 180 240 300 360 420 480 540 600 660 720 780 840 900 960 990 1020 1080 1140 1200 1260 1320 1380";
   string f9 = "62 120 180 240 300 360 420 480 540 600 660 720 780 840 900 960 990 1020 1080 1140 1260 1320 1380";
   string fA = "62 180 240 300 360 420 480 540 600 660 720 780 840 900 960 990 1020 1080 1140 1200 1260 1320 1380";
   string fB = "62 180 240 300 360 420 540 600 660 720 780 840 900 960 990 1020 1080 1140 1200 1260 1320 1380";
   string fD = "62 120 180 240 300 360 480 540 600 660 720 780 840 900 960 990 1020 1080 1140 1200 1260 1320 1380";
   string strs[14];
   strs[0] = f0; strs[1] = f0; strs[2] = f2; strs[3] = f3; strs[4] = f0; strs[5] = f0; strs[6] = f6;
   strs[7] = f7; strs[8] = f8; strs[9] = f9; strs[10]= fA; strs[11]= fB; strs[12]= f8; strs[13]= fD;
   for(int i = 0; i < 14; i++)
      ParseReaperMinString(i, strs[i]);
}

bool ReaperEnsureM1History()
{
   datetime m1Zero = env.BarTime(_Symbol, PERIOD_M1, 0);
   if(m1Zero <= 0) return false;

   if(!g_reaperM1Ready)
   {
      MqlRates rates[];
      ArraySetAsSeries(rates, false);
      int historyBars = 1500;
      for(int i = 0; i < 14; i++)
         historyBars = MathMax(historyBars, g_reaperCfgs[i].maxLook + g_reaperCfgs[i].pivotWin + 10);
      int got = env.Rates(_Symbol, PERIOD_M1, 1, historyBars, rates);
      if(got < 1500) return false;
      ArrayResize(g_reaperHi, got, 4096);
      ArrayResize(g_reaperLo, got, 4096);
      ArrayResize(g_reaperTm, got, 4096);
      for(int i = 0; i < got; i++)
      {
         g_reaperHi[i] = rates[i].high;
         g_reaperLo[i] = rates[i].low;
         g_reaperTm[i] = rates[i].time;
      }
      g_reaperBars      = got;
      g_reaperLastM1Bar = m1Zero;
      g_reaperM1Ready   = true;
      datetime nowInit  = env.Clock();
      for(int i = 0; i < 14; i++)
      {
         g_reaperNeedRescan[i]   = true;
         g_reaperFilledFlag[i]   = false;
         g_reaperLastScanTime[i] = nowInit;
         for(int k = 0; k < 8; k++)
         {
            g_reaperSlotActive[i][k] = false;
            g_reaperSlotTicket[i][k] = 0;
            g_reaperSlotPrice[i][k]  = 0.0;
            g_reaperSlotExp[i][k]    = 0;
         }
      }
      return true;
   }

   if(m1Zero != g_reaperLastM1Bar)
   {
      g_reaperLastM1Bar = m1Zero;
      datetime prevClosedT = env.BarTime(_Symbol, PERIOD_M1, 1);
      if(prevClosedT > 0 && (g_reaperBars == 0 || prevClosedT > g_reaperTm[g_reaperBars - 1]))
      {
         int idx = g_reaperBars;
         ArrayResize(g_reaperHi, idx + 1, 4096);
         ArrayResize(g_reaperLo, idx + 1, 4096);
         ArrayResize(g_reaperTm, idx + 1, 4096);
         g_reaperHi[idx] = env.BarHigh(_Symbol, PERIOD_M1, 1);
         g_reaperLo[idx] = env.BarLow(_Symbol, PERIOD_M1, 1);
         g_reaperTm[idx] = prevClosedT;
         g_reaperBars    = idx + 1;
      }
   }
   return true;
}

double ReaperComputeLot(const int magicGrp, const double ratio, const int branchMode)
{
   double bal = GetAdjustedBalance(true, true);
   if(bal > g_reaperPeakBal) g_reaperPeakBal = bal;
   if(InpUseFixedLot)
      return RoundLot(_Symbol, g_fixedLotEff);
   double effBal = (branchMode != 0) ? g_reaperPeakBal : bal;
   double mm     = Inp_Lot_Percent * ((branchMode == 0) ? 0.91572 : 1.0);
   double denom  = (ratio > 0.0) ? ratio : 1.0;
   double raw    = (effBal / denom) * mm * REAPER_GRP_WEIGHT[magicGrp] / 1000000.0;
   return RoundLot(_Symbol, raw);
}

datetime ReaperCalcExpiry(const datetime now, const int expHours)
{
   datetime rawExp = (datetime)((long)now + (long)expHours * 3600);
   long days = (long)(rawExp / 86400);
   int dowMon0 = (int)((days + 3) % 7); // 0=Mon..4=Fri, 5=Sat, 6=Sun
   if(dowMon0 >= 5)
      return (datetime)((days - dowMon0) * 86400 + 608400); // next Monday 01:00
   return rawExp;
}

int ReaperGetPosTrackSlot(const ulong ticket)
{
   for(int i = 0; i < g_reaperPosCnt; i++)
      if(g_reaperPos[i].ticket == ticket) return i;

   // Compact dead entries if full
   if(g_reaperPosCnt >= 64)
   {
      int w = 0;
      for(int i = 0; i < g_reaperPosCnt; i++)
      {
         if(env.SelectPosition(g_reaperPos[i].ticket))
            g_reaperPos[w++] = g_reaperPos[i];
      }
      g_reaperPosCnt = w;
      if(g_reaperPosCnt >= 64) return -1;
   }
   int dst = g_reaperPosCnt++;
   g_reaperPos[dst].ticket           = ticket;
   g_reaperPos[dst].maxFav           = 0.0;
   g_reaperPos[dst].maxAdv           = 0.0;
   g_reaperPos[dst].m1Checked        = false;
   g_reaperPos[dst].m15Checked       = false;
   g_reaperPos[dst].grp1SwingChecked = false;
   return dst;
}

double ReaperParseRatio(const string comment, const double openPx, const int grp)
{
   int gPos = StringFind(comment, "GBR");
   if(gPos >= 0)
   {
      int sp = StringFind(comment, " ", gPos);
      if(sp >= 0)
      {
         int sp2 = StringFind(comment, " ", sp + 1);
         string numStr = (sp2 > sp) ? StringSubstr(comment, sp + 1, sp2 - sp - 1)
                                    : StringSubstr(comment, sp + 1);
         double r = StringToDouble(numStr);
         if(r > 0.0) return r;
      }
   }
   return (g_reaperGroups[grp].denom > 0.0) ? (openPx / g_reaperGroups[grp].denom) : 1.0;
}

void ReaperManagePositions(const int branchMode)
{
   datetime now = env.Clock();
   double bid = env.SymbolDouble(_Symbol, SYMBOL_BID);
   double ask = env.SymbolDouble(_Symbol, SYMBOL_ASK);
   if(bid <= 0.0 || ask <= 0.0) return;
   int digits = (int)env.SymbolInteger(_Symbol, SYMBOL_DIGITS);

   for(int i = env.OpenCount() - 1; i >= 0; i--)
   {
      ulong tk = env.PositionTicket(i);
      if(tk == 0 || env.PositionString(POSITION_SYMBOL) != _Symbol) continue;
      long m = env.PositionInteger(POSITION_MAGIC);
      int grp = (int)(m - (g_baseMagic + 70));
      if(grp < 1 || grp > 7) continue;

      bool isBuy     = ((ENUM_POSITION_TYPE)env.PositionInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      double dir     = isBuy ? 1.0 : -1.0;
      double open    = env.PositionDouble(POSITION_PRICE_OPEN);
      double curSL   = env.PositionDouble(POSITION_SL);
      double curTP   = env.PositionDouble(POSITION_TP);
      string cmt     = env.PositionString(POSITION_COMMENT);
      double ratio   = ReaperParseRatio(cmt, open, grp);
      int trIdx      = ReaperGetPosTrackSlot(tk);
      if(trIdx < 0) continue;
      datetime openT = (datetime)env.PositionInteger(POSITION_TIME);
      double curPx   = isBuy ? bid : ask;

      double sprOff  = isBuy ? 0.0 : (ask - bid);

      // A. M1 first-bar adverse candle exit (grp != 4, *fu6323 dbbcf..dbd94)
      datetime m1Start = (datetime)(((long)openT / 60) * 60);
      datetime m1End   = (datetime)((long)m1Start + 60);
      if(g_reaperGroups[grp].m1CandleExit && !g_reaperPos[trIdx].m1Checked && now >= m1End)
      {
         g_reaperPos[trIdx].m1Checked = true;
         int sh = env.BarShift(_Symbol, PERIOD_M1, m1Start, true);
         if(sh > 0)
         {
            double o = env.BarOpen(_Symbol, PERIOD_M1, sh);
            double c = env.BarClose(_Symbol, PERIOD_M1, sh);
            if((c - o) * dir < 0.0 && (open - (c + sprOff)) * dir > 0.0)
            {
               ClosePositionDirect(tk);
               continue;
            }
         }
      }

      // B. M15 first-bar adverse candle exit (*fu6323 dbd9a..dbf83)
      datetime m15Start = (datetime)(((long)openT / 900) * 900);
      datetime m15End   = (datetime)((long)m15Start + 900);
      if(g_reaperGroups[grp].m15CandleExit && !g_reaperPos[trIdx].m15Checked && now >= m15End)
      {
         g_reaperPos[trIdx].m15Checked = true;
         int sh15 = env.BarShift(_Symbol, PERIOD_M15, m15Start, true);
         if(sh15 > 0)
         {
            double o15 = env.BarOpen(_Symbol, PERIOD_M15, sh15) + sprOff;
            double c15 = env.BarClose(_Symbol, PERIOD_M15, sh15) + sprOff;
            if((c15 - o15) * dir < 0.0 && (open - c15) * dir > 0.0)
            {
               ClosePositionDirect(tk);
               continue;
            }
         }
      }

      // C. Group 1 structural M1 swing SL tightening (*fu6323 dbf88..dbfbc, dc3eb..dd0bf)
      if(grp == 1 && !g_reaperPos[trIdx].grp1SwingChecked &&
         now >= m1End)
      {
         g_reaperPos[trIdx].grp1SwingChecked = true;
         int maxScan = g_reaperBars >= 1500 ? MathMin(g_reaperBars, 20000) : 0;
         double runExt = isBuy ? 1e18 : -1e18;
         double foundSwing = 0.0;
         for(int age = 0; age < maxScan; age++)
         {
            int idx = g_reaperBars - 1 - age;
            double v = isBuy ? g_reaperLo[idx] : g_reaperHi[idx];
            if(isBuy ? (v < runExt) : (v > runExt))
            {
               runExt = v;
               if(age >= 659 && idx >= 840)
               {
                  bool dom = true;
                  for(int k = 1; k <= 840; k++)
                  {
                     double w = isBuy ? g_reaperLo[idx - k] : g_reaperHi[idx - k];
                     if(isBuy ? (w < v) : (w > v)) { dom = false; break; }
                  }
                  if(dom) { foundSwing = v; break; }
               }
            }
         }
         if(foundSwing > 0.0)
         {
            double structSL = NormalizeDouble(foundSwing - dir * 0.22 * ratio, digits);
            bool tighter = (curSL <= 0.0) || ((structSL - curSL) * dir > 0.005);
            if(tighter && (curPx - structSL) * dir > 0.0)
            {
               if(CoreModifyPositionSLTP(tk, structSL, curTP))
                  curSL = structSL;
            }
         }
      }

      // D. Excursions + Stage 1 BE + Stage 2 Trail + Stage 3 TP Tightening (*fu6323 dbfc2..dc638)
      double fav = (curPx - open) * dir;
      double adv = (open - curPx) * dir;
      bool newFav = false, newAdv = false;
      if(fav > g_reaperPos[trIdx].maxFav) { g_reaperPos[trIdx].maxFav = fav; newFav = true; }
      if(adv > g_reaperPos[trIdx].maxAdv) { g_reaperPos[trIdx].maxAdv = adv; newAdv = true; }

      double newSL = curSL;
      double newTP = curTP;

      // Stage 3 (*fu6323 dc552..dc5ad): bounce-recovery TP at worstAdversePrice + dir * stg3Dist * ratio
      if((newAdv || branchMode == 1) && g_reaperGroups[grp].stg3Adv < 1e8)
      {
         if(g_reaperPos[trIdx].maxAdv >= g_reaperGroups[grp].stg3Adv * ratio)
         {
            double candTP = NormalizeDouble(open - dir * (g_reaperPos[trIdx].maxAdv - g_reaperGroups[grp].stg3Dist * ratio), digits);
            if(curTP <= 0.0 || (curTP - candTP) * dir > 0.0)
               newTP = candTP;
         }
      }

      // Stage 1 BE & Stage 2 Trail
      if(newFav || branchMode == 1)
      {
         if(g_reaperPos[trIdx].maxFav >= g_reaperGroups[grp].stg1Start * ratio)
         {
            double candBE = NormalizeDouble(open + dir * g_reaperGroups[grp].stg1Off * ratio, digits);
            if(newSL <= 0.0 || (candBE - newSL) * dir > 0.005)
               newSL = candBE;
         }
         if(g_reaperGroups[grp].stg2Start < 1e8 &&
            g_reaperPos[trIdx].maxFav >= g_reaperGroups[grp].stg2Start * ratio)
         {
            double candTr = NormalizeDouble(open + dir * (g_reaperPos[trIdx].maxFav - g_reaperGroups[grp].stg2Dist * ratio), digits);
            if(newSL <= 0.0 || (candTr - newSL) * dir > 0.005)
               newSL = candTr;
         }
      }

      if(MathAbs(newSL - curSL) >= 0.005 || MathAbs(newTP - curTP) >= 0.005)
      {
         bool slValid = (newSL <= 0.0) || ((curPx - newSL) * dir > 0.0);
         bool tpValid = (newTP <= 0.0) || ((newTP - curPx) * dir > 0.0);
         if(!slValid || !tpValid)
         {
            ClosePositionDirect(tk);
            continue;
         }
         CoreModifyPositionSLTP(tk, newSL, newTP);
      }
   }
}

void RunComboReaper(const int branchMode, const bool allowEntries)
{
   if(g_reaperModeCur != branchMode || g_reaperSmoothCur != g_effSmooth)
      InitComboReaper(branchMode);

   bool wasReady = g_reaperM1Ready;
   datetime prevLastM1 = g_reaperLastM1Bar;
   if(!ReaperEnsureM1History())
      return;

   bool isNewM1 = (wasReady && g_reaperLastM1Bar != prevLastM1);
   if(!isNewM1)
   {
      ReaperManagePositions(branchMode);
      return;
   }

   // Schedule scans and pending expiry from the M1 opening time.
   datetime now = g_reaperLastM1Bar;
   datetime dayStart = (datetime)((long)(now / 86400) * 86400);
   int todSec = (int)((long)now % 86400);

   // Daily orphan pending sweep across Reaper magics (+71..+77)
   if(dayStart != g_reaperOrphanSweepDay)
   {
      g_reaperOrphanSweepDay = dayStart;
      for(int oi = env.PendingCount() - 1; oi >= 0; oi--)
      {
         ulong tk = env.OrderTicket(oi);
         if(tk == 0 || env.OrderString(ORDER_SYMBOL) != _Symbol) continue;
         long m = env.OrderInteger(ORDER_MAGIC);
         if(m < g_baseMagic + 71 || m > g_baseMagic + 77) continue;
         bool tracked = false;
         for(int s = 0; s < 14 && !tracked; s++)
            for(int k = 0; k < 8; k++)
               if(g_reaperSlotActive[s][k] && g_reaperSlotTicket[s][k] == tk) { tracked = true; break; }
         if(!tracked)
            DeleteOrderDirect(tk);
      }
   }

   // NFP Friday [13:50:00 (49800) .. 16:30:00 (59400)) flatten all Reaper pending & open
   bool nfpBlock = false;
   if(todSec >= 49800 && todSec < 59400 && IsNFPFridayUBSReaper(now))
   {
      nfpBlock = true;
      for(int s = 0; s < 14; s++)
      {
         g_reaperNeedRescan[s] = true;
         for(int k = 0; k < 8; k++)
         {
            if(g_reaperSlotActive[s][k])
            {
               DeleteOrderDirect(g_reaperSlotTicket[s][k]);
               g_reaperSlotActive[s][k] = false;
            }
         }
      }
      if(g_reaperNfpFlatDay != dayStart)
      {
         g_reaperNfpFlatDay = dayStart;
         for(int pi = env.OpenCount() - 1; pi >= 0; pi--)
         {
            ulong ptk = env.PositionTicket(pi);
            if(ptk == 0 || env.PositionString(POSITION_SYMBOL) != _Symbol) continue;
            long m = env.PositionInteger(POSITION_MAGIC);
            if(m >= g_baseMagic + 71 && m <= g_baseMagic + 77)
               ClosePositionDirect(ptk);
         }
      }
   }

   double ask    = env.SymbolDouble(_Symbol, SYMBOL_ASK);
   double bid    = env.SymbolDouble(_Symbol, SYMBOL_BID);
   double m1Open = env.BarOpen(_Symbol, PERIOD_M1, 0);
   int digits    = (int)env.SymbolInteger(_Symbol, SYMBOL_DIGITS);
   MqlDateTime dt;
   TimeToStruct(now, dt);
   int curMin = dt.hour * 60 + dt.min;

   bool canEnter = allowEntries && !nfpBlock && g_propStopReason == 0;

   for(int i = 0; i < 14; i++)
   {
      // Reconcile 8 pending slots for strategy i (*fu6323 de480..de5cb)
      for(int k = 0; k < 8; k++)
      {
         if(!g_reaperSlotActive[i][k]) continue;
         ulong tk = g_reaperSlotTicket[i][k];
         if(env.SelectPending(tk))
         {
            if(g_reaperSlotExp[i][k] > 0 && now >= g_reaperSlotExp[i][k])
            {
               if(DeleteOrderDirect(tk))
               {
                  g_reaperSlotActive[i][k] = false;
                  g_reaperNeedRescan[i]    = true;
               }
            }
         }
         else
         {
            g_reaperSlotActive[i][k] = false;
            bool wasFilled = false;
            if(env.PastOrder(tk) || (env.SelectHistory(0, now + 60) && env.PastOrder(tk)))
               wasFilled = (env.PastOrderInteger(tk, ORDER_STATE) == ORDER_STATE_FILLED);
            if(wasFilled)
               g_reaperFilledFlag[i] = true;
            else
               g_reaperNeedRescan[i] = true;
         }
      }

      if(!canEnter) continue;

      datetime m1Zero       = g_reaperLastM1Bar;
      datetime prevClosedM1 = (g_reaperBars > 0) ? g_reaperTm[g_reaperBars - 1] : prevLastM1;
      long     gapSec       = (long)(m1Zero - prevClosedM1);

      // *fu6323 de2d6..de5cb: 0x392ee6 is p50 ({3600, 900, ...}), 0x392ee2 is p48 ({3600, ...}), r10 is gapSec
      bool minTrig = false;
      if(g_reaperFilledFlag[i])
      {
         if(g_reaperCfgs[i].hasMinFilter && g_reaperCfgs[i].enforceMin)
            minTrig = g_reaperCfgs[i].allowedMin[curMin];
         else
         {
            long divSec = g_reaperCfgs[i].p50;
            minTrig = ((prevClosedM1 > 0 && ((long)m1Zero / divSec) != ((long)prevClosedM1 / divSec)) ||
                       gapSec >= 3601);
         }
      }
      else
      {
         if(g_reaperCfgs[i].hasMinFilter)
            minTrig = g_reaperCfgs[i].allowedMin[curMin];
         else
         {
            long divSec = g_reaperCfgs[i].p48;
            minTrig = ((prevClosedM1 > 0 && ((long)m1Zero / divSec) != ((long)prevClosedM1 / divSec)) ||
                       gapSec > 3600);
         }
      }
      if(!minTrig && !g_reaperNeedRescan[i])
         continue;
      g_reaperNeedRescan[i]   = false;
      g_reaperLastScanTime[i] = now;

      int grp       = g_reaperCfgs[i].magicGrp;
      bool isBuy    = (g_reaperCfgs[i].dirFlag != 0);
      double dir    = isBuy ? 1.0 : -1.0;
      double ratio  = (g_reaperGroups[grp].denom > 0.0) ? (m1Open / g_reaperGroups[grp].denom) : 1.0;
      int maxScan   = MathMin(g_reaperBars, g_reaperCfgs[i].maxLook);
      int minAge    = g_reaperCfgs[i].minAge;
      int pivWin    = g_reaperCfgs[i].pivotWin;
      if(maxScan <= minAge) continue;

      double runExt = isBuy ? -1e18 : 1e18;
      int foundAge  = -1;
      double foundEntry = 0.0;

      // *fu6323 dea6c..def97: running-extremum M1 pivot scan
      for(int age = 1; age < maxScan; age++)
      {
         int idx = g_reaperBars - age;
         double v = isBuy ? g_reaperHi[idx] : g_reaperLo[idx];
         if(isBuy ? (v <= runExt) : (v >= runExt))
            continue;
         runExt = v;
         if(age < minAge)
            continue;

         double rawEntry = v + (isBuy ? (-g_reaperCfgs[i].p30 * ratio) : (g_reaperCfgs[i].p30 * ratio));
         double entry    = NormalizeDouble(MathRound(rawEntry * 100.0) / 100.0, digits);
         if(isBuy)
         {
            if(entry <= ask || entry <= m1Open + MathMax(0.0, ask - bid)) continue;
         }
         else
         {
            if(entry >= bid || entry >= m1Open) continue;
         }

         int domCnt = 0;
         for(int k = 1; (idx - k) >= 0; k++)
         {
            double w = isBuy ? g_reaperHi[idx - k] : g_reaperLo[idx - k];
            if(isBuy ? (w <= v) : (w >= v))
            {
               domCnt++;
               if(domCnt >= pivWin) break;
            }
            else
               break;
         }
         if(domCnt >= pivWin)
         {
            foundAge   = age;
            foundEntry = entry;
            break;
         }
      }

      if(foundAge < 0) continue;

      // 0.15 dedup & free slot check across 8 slots
      bool dup = false;
      int freeK = -1;
      for(int k = 0; k < 8; k++)
      {
         if(g_reaperSlotActive[i][k])
         {
            if(MathAbs(g_reaperSlotPrice[i][k] - foundEntry) < 0.15) { dup = true; break; }
         }
         else if(freeK < 0) freeK = k;
      }
      if(dup || freeK < 0) continue;

      double slDist = g_reaperGroups[grp].slPts * ratio;
      if(g_smoothBit && CountAtSamePrice(_Symbol, isBuy, foundEntry) >= 2)
         slDist *= 0.5;
      double tpDist = g_reaperGroups[grp].tpPts * ratio;
      double lots   = ReaperComputeLot(grp, ratio, branchMode);

      double sl = NormalizeDouble(foundEntry - dir * slDist, digits);
      double tp = NormalizeDouble(foundEntry + dir * tpDist, digits);
      datetime softExp = ReaperCalcExpiry(now, g_reaperCfgs[i].expHours);
      string comment = StringFormat("GBR%d%s%d %.4f e%I64d", grp, isBuy ? "b" : "s", freeK, ratio, (long)softExp);

      ulong ordTk = 0, dealTk = 0; double fillPx = 0.0;
      if(SendEngineOrder(isBuy ? ORDER_TYPE_BUY_STOP : ORDER_TYPE_SELL_STOP,
                         g_baseMagic + 70 + grp, lots, foundEntry, sl, tp, comment, true, ordTk, dealTk, fillPx) && ordTk != 0)
      {
         g_reaperSlotActive[i][freeK] = true;
         g_reaperSlotTicket[i][freeK] = ordTk;
         g_reaperSlotPrice[i][freeK]  = foundEntry;
         g_reaperSlotExp[i][freeK]    = softExp;
         g_reaperFilledFlag[i]        = false;

         // Trim furthest pending order when active slots > maxPend (*fu6323 e0f1b..e1a6f)
         while(true)
         {
            int actCnt = 0;
            int worstK = -1;
            double worstPx = 0.0;
            for(int k = 0; k < 8; k++)
            {
               if(!g_reaperSlotActive[i][k]) continue;
               actCnt++;
               if(worstK < 0 || (isBuy ? (g_reaperSlotPrice[i][k] > worstPx) : (g_reaperSlotPrice[i][k] < worstPx)))
               {
                  worstK  = k;
                  worstPx = g_reaperSlotPrice[i][k];
               }
            }
            if(actCnt <= g_reaperCfgs[i].maxPend || worstK < 0)
               break;
            DeleteOrderDirect(g_reaperSlotTicket[i][worstK]);
            g_reaperSlotActive[i][worstK] = false;
         }
      }
      else if(!IsTradeSessionOpen(_Symbol) || IsInMarketClosedCooldown())
         g_reaperNeedRescan[i] = true;
   }

   ReaperManagePositions(branchMode);
}

//+------------------------------------------------------------------+
//| Live Attach Rebuild & Stale Sweep (*fu6295 [0xcc200..0xcdc7e])   |
//+------------------------------------------------------------------+
void SyncOnAttachAndSweep()
{
   if(env.Environment(MQL_TESTER) != 0)
      return;
   if(g_propStopReason != 0 || (!InpSyncOnAttach && !InpStaleSweep))
      return;
   if(env.BarCount(_Symbol, PERIOD_M15) < 1500)
      return;

   datetime now = env.Clock();
   if(InpSyncOnAttach)
   {
      for(int i = env.OpenCount() - 1; i >= 0; i--)
      {
         ulong tk = env.PositionTicket(i);
         if(tk == 0 || env.PositionString(POSITION_SYMBOL) != _Symbol) continue;
         long m = env.PositionInteger(POSITION_MAGIC);
         if(m == g_baseMagic + 54 && g_titanTicket == 0)
         {
            g_titanTicket = tk;
            g_titanDir    = ((ENUM_POSITION_TYPE)env.PositionInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? 1 : -1;
            g_titanEntry  = env.PositionDouble(POSITION_PRICE_OPEN);
            g_titanTarget = g_titanEntry;
            g_titanM1Done = true;
            g_titanM15Done = true;
         }
         else if(m >= g_baseMagic + 78 && m < g_baseMagic + 81)
         {
            g_ubsManagedTk[(int)(m - (g_baseMagic + 78))] = tk;
         }
      }
   }

   if(InpStaleSweep)
   {
      for(int i = env.PendingCount() - 1; i >= 0; i--)
      {
         ulong tk = env.OrderTicket(i);
         if(tk == 0 || env.OrderString(ORDER_SYMBOL) != _Symbol) continue;
         long m = env.OrderInteger(ORDER_MAGIC);
         if(m < g_magicMin || m > g_magicMax) continue;
         datetime exp = (datetime)env.OrderInteger(ORDER_TIME_EXPIRATION);
         if(exp > 0 && exp <= now)
            DeleteOrderDirect(tk);
      }
   }
}

void InitStrategy(const int initialMode)
{
   g_activeMode    = RemapModeExact(initialMode);
   g_baseMagic     = InpBaseMagic;
   g_magicMin      = InpBaseMagic;
   g_magicMax      = InpBaseMagic + 80;
   g_useAutoMM     = !InpUseFixedLot;
   g_fixedLotEff   = InpFixedLot;
   g_maxSpreadPts  = (InpMaxSpreadPoints > 0) ? InpMaxSpreadPoints : 0;

   if(!env.Historical() && InpPropRandom)
   {
      g_randPriceJitter  = 0.30;
      g_randLotJitterPct = 0.05;
      MathSrand((int)(GetTickCount() ^ (uint)AccountInfoInteger(ACCOUNT_LOGIN)));
   }
   else
   {
      g_randPriceJitter  = 0.0;
      g_randLotJitterPct = 0.0;
   }

   double vmin  = env.SymbolDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double vmax  = env.SymbolDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double vstep = env.SymbolDouble(_Symbol, SYMBOL_VOLUME_STEP);
   int vdig = 2;
   if(vstep >= 1.0 - 1e-9)      vdig = 0;
   else if(vstep >= 0.1 - 1e-9) vdig = 1;
   else if(vstep > 0.0 && vstep < 0.01 - 1e-9) vdig = 3;

   for(int i = 0; i < MAX_CORE_SLOTS; i++)
   {
      g_coreSlots[i].magic     = InpBaseMagic + CORE_MAGIC_OFF[i];
      g_coreSlots[i].volDigits = vdig;
      g_coreSlots[i].volMin    = vmin;
      g_coreSlots[i].volMax    = vmax;
      g_coreSlots[i].volStep   = vstep;
      g_coreSlots[i].lotMult   = (i >= 14) ? (CORE_LOT_MULT[i] * Inp_Lot_Percent) : Inp_Lot_Percent;
      g_coreSlots[i].buyLevel  = 0.0;
      g_coreSlots[i].sellLevel = 0.0;
      g_coreSlots[i].slotScale = 0.15;
      g_coreSlots[i].f90Mult   = 1.0;
   }

   for(int i = 0; i < MAX_VIRT_SLOTS; i++)
   {
      g_virtTickets[i]      = 0;
      g_virtSL[i]           = 0.0;
      g_virtTP[i]           = 0.0;
      g_virtLastMod[i]      = 0;
      g_virtLastCloseTry[i] = 0;
   }
   g_reaperBranch139859e = true; // *fu998 239e2..239f9: #gv70+0x39859e = 1
   g_lastTrimBalance     = -1.0;
   for(int i = 0; i < MAX_POS_FAIL_SLOTS; i++)
   {
      g_posModFail[i].ticket    = 0;
      g_posModFail[i].failCount = 0;
      g_posModFail[i].lastFail  = 0;
   }
   for(int i = 0; i < MAX_PEND_FAIL_LRU; i++)
   {
      g_pendModFail[i].ticket   = 0;
      g_pendModFail[i].lastFail = 0;
   }
   for(int i = 0; i < 64; i++)
   {
      g_titanMidRing[i] = 0.0;
      g_titanMidSec[i]  = 0;
   }

   InitNFPUbsReaperDates();
   ResolveEffectiveSmoothing();
   g_tradeComment = MakeTradeComment(g_activeMode, g_effSmooth, g_smoothBit);
   InitHoggySlots();
   InitGHostSlots();
   InitComboReaper((g_activeMode == 29) ? 1 : 0);

   PropGuardInitState();
   SyncOnAttachAndSweep();

   env.SetMagic(g_baseMagic);
   g_uiStatusMsg = "Active";

}

void StrategyTimer()
{

   if(!HasM15Warmup())
      return;

   CheckPropGuardFull();
   PendingMarginTrimmer();

   if(env.Environment(MQL_TRADE_ALLOWED) == 0)
      return;
   if(g_propStopReason != 0 || CountRequests24h() >= 1500)
      return;

   bool validationWasDone = g_validationDone;
   ExecuteValidationTrade();
   if(!validationWasDone && g_validationDone)
      return;
   RunCoreDispatch(g_activeMode, true);
}

void StrategyTick()
{
   if(!HasM15Warmup())
      return;

   double curBal = env.Funds(ACCOUNT_BALANCE);
   if(curBal != g_lastTrimBalance)
   {
      g_lastTrimBalance = curBal;
      PendingMarginTrimmer();
   }

   CheckPropGuardFull();
   ManageVirtSLTPAndBE();

   bool allowEntries = (g_propStopReason == 0 && CountRequests24h() < 1500);
   int mode = g_activeMode;

   // 1. ComboReaper (Modes 28, 29, 30)
   if(mode == 28 || mode == 30)
      RunComboReaper(0, allowEntries);
   else if(mode == 29)
      RunComboReaper(1, allowEntries);

   // 2. UBS (Modes 31, 32, 35, 38; manage-only 0 on all other modes)
   if(mode == 35)
   {
      g_ubsLotMult    = 2.32;
      g_ubsDoubleMode = false;
      RunUBS(2, allowEntries);
   }
   else
   {
      g_ubsLotMult    = 1.0;
      g_ubsDoubleMode = (mode == 32 || mode == 38);
      int ubsArg      = (mode == 32 || mode == 38) ? 3 : ((mode == 31) ? 1 : 0);
      RunUBS(ubsArg, allowEntries);
   }

   // 3. G-Host (Modes 33, 34, 35; manage-only 0 on all other modes)
   int ghostMask       = (mode == 34) ? 0xffff : ((mode == 33 || mode == 35) ? 0xff : 0);
   double ghostLotMult = (mode == 35) ? 0.58 : 1.0;
   RunGHost(ghostMask, ghostLotMult, allowEntries);

   // 4. Titan (Modes 36, 38; manage-only false on all other modes)
   RunTitan(mode == 36 || mode == 38);

   // 5. Hoggy (Modes 37, 38; manage-only false on all other modes)
   RunHoggy(mode == 37 || mode == 38);


}
};
CBeaverStrategy activeStrategy(false);
