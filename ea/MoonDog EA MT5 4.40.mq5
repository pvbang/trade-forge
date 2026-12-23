string StrategyOrderComment(const string observed);
string AddUserOrderComment(const string supplied);
bool ValidateUserOrderComment();
#property strict
#resource "Images\\MQLumePanel0.bmp"
#resource "Images\\MQLumePanel1.bmp"
#resource "Images\\MQLumePanel2.bmp"

const double VOLUME_COMPARISON_TOLERANCE = 1e-9;
bool mqlumePartialActive=false;

// Versioned terminal-global keys identify saved protection state.
const string SAVED_PEAK_PER_UNIT_KEY = "MQLumePU5";
const string SAVED_PENDING_PEAK_PER_UNIT_KEY = "MQLumePO5";
const string SAVED_TRACKED_VOLUME_KEY = "MQLumePV5";
const string SAVED_PENDING_VOLUME_KEY = "MQLumeOV5";
const string SAVED_PEAK_MONEY_KEY = "MQLumePL4";
const string OLDER_PEAK_MONEY_KEY = "MQLumePL2";

// Panel palette
const color PANEL_ACCENT_COLOR = C'226,174,91';
const color PANEL_CONTROL_COLOR = C'70,190,222';
const color PANEL_MUTED_COLOR = C'132,158,173';
const color PANEL_TITLE_COLOR = C'231,241,245';
const color PANEL_BUTTON_BACKGROUND = C'7,20,31';
const color PANEL_SHADOW_COLOR = C'0,2,5';
const color PANEL_BACKGROUND = C'3,9,16';
const color PANEL_BORDER_COLOR = C'91,63,31';
const color PANEL_ROW_BACKGROUND = C'9,25,39';
const color PANEL_ROW_BORDER = C'28,74,98';
const color PANEL_SUCCESS_COLOR = C'79,205,147';
const color PANEL_CONFIRM_BORDER = C'35,105,78';
const color PANEL_ERROR_COLOR = C'235,92,91';
const color PANEL_DANGER_BORDER = C'115,48,46';
const color PANEL_OVERLAY_BACKGROUND = C'0,3,8';
const color PANEL_WARNING_COLOR = C'235,142,73';
const color PANEL_ALTERNATE_ROW_BACKGROUND = C'11,31,47';

#property version "4.40"
#property copyright "Copyright 2026"
#property description "MoonDog EA - automated trading with adaptive risk controls"


// MQLume | https://mqlume.com
// Inputs and protection choices
enum MQLumeProtectionMode
{
   MQLumeProtection_Broker=0, // Broker trailing only; MoonLock is a separate switch
   MQLumeProtection_Combined=1, // Moving broker SL + virtual profit protection
   MQLumeProtection_VirtualOnly=2 // Fixed safety SL + virtual protection [recommended]
};

enum MQLumeLockProfile
{
   MQLumeLock_Classic=0, // Classic 50%: immediate MoonLock [no Spike Shield]
   MQLumeLock_ClassicShield=1, // Classic 50% + Spike Shield [default]
   MQLumeLock_Gradual=2, // Gradual 35% -> 50% [no Spike Shield]
   MQLumeLock_GradualShield=3 // Gradual 35% -> 50% + Spike Shield
};

enum MQLumeSizingMode
{
   MQLumeSizing_Fixed=0, // Fixed lot size
   MQLumeSizing_Risk1=1, // Risk 1% of balance per trade
   MQLumeSizing_Risk2=2, // Risk 2% of balance per trade
   MQLumeSizing_Custom=3, // Custom risk percentage per trade
   MQLumeSizing_Growth=4, // Growth: 1% risk, minimum 0.01 lot
   MQLumeSizing_Auto=5 // AUTO: tester 2% / live fixed lot [default 0.01]
};

enum MQLumeAiTradingMode
{
   MQLumeAi_Off=0, // Without ONNX: base strategies, no AI filter
   MQLumeAi_Conservative=1, // 2x ONNX Conservative: H1 pending recheck [default]
   MQLumeAi_MoreTrades=2 // 2x ONNX More Trades: no H1 pending recheck
};

enum MQLumeQuickSetup
{
   MQLumeSetup_Default=0, // SET 1: five modules, 20-pip SL, classic 50% MoonLock
   MQLumeSetup_ModuleLocks=1, // SET 2: five modules, 20-pip SL, module-specific MoonLock
   MQLumeSetup_AllNine=2, // SET 3: all nine modules, 20-pip SL, classic 50% MoonLock
   MQLumeSetup_AllNineModuleLocks=3, // SET 4: all nine modules, 20-pip SL, module-specific MoonLock
   MQLumeSetup_Advanced=4, // Advanced: use the individual module and tuning switches below
   MQLumeSetup_EightModuleLocks=5, // SET 5: eight modules, no Orbit, module-specific MoonLock
   MQLumeSetup_SelectiveNine=6, // SET 7: nine modules, selective entries, balanced stops
   MQLumeSetup_SelectiveFive=7 // SET 6: five modules, selective entries, classic MoonLock
};

enum MQLumeLiquidityPoolMode
{
   MQLumePool_Off=0,
   MQLumePool_Shadow=1,
   MQLumePool_Require=2,
   MQLumePool_Avoid=3
};
enum MQLumeLevelRearmMode
{
   MQLumeRearm_Standard=0,
   MQLumeRearm_OneAttempt=1,
   MQLumeRearm_NextH1=2,
   MQLumeRearm_NextRefresh=3
};
enum MQLumeTargetExtensionMode
{
   MQLumeTarget_Standard=0,
   MQLumeTarget_StructuralRoom=1
};

enum MQLumeModuleSizingMode
{
   MQLumeModuleSizing_Global=0, // Use global sizing for all strategies
   MQLumeModuleSizing_Fixed=1, // Independent fixed lots; zero uses global sizing
   MQLumeModuleSizing_Risk=2 // Independent balance risk percentage; zero uses global sizing
};

enum MQLumeAdaptiveSizeMode
{
   MQLumeAdaptive_Normal=0, // Normal lot size
   MQLumeAdaptive_Boost=1 // Base risk or 1.5x risk [ONNX + % risk only]
};

enum MQLumePropDrawdownMode
{
   MQLumePropDrawdown_Fixed=0, // Fixed reference: initial balance
   MQLumePropDrawdown_HighestBalance=1, // Moving reference: highest balance
   MQLumePropDrawdown_HighestEquity=2 // Moving reference: highest equity
};

enum MQLumePropDailyBaseline
{
   MQLumePropBaseline_Balance=0, // Balance at daily reset
   MQLumePropBaseline_Equity=1 // Equity at daily reset
};

enum MQLumePropDailyLossAmount
{
   MQLumePropDailyAmount_Initial=0, // Percent of initial balance
   MQLumePropDailyAmount_DailyReference=1 // Percent of daily reference
};

enum MQLumePropTrailingAmount
{
   MQLumePropTrailing_Fixed=0, // Fixed amount from initial balance
   MQLumePropTrailing_PeakPercent=1 // Percentage of the highest reference
};

enum MQLumeTrailingEngine
{
   MQLumeTrailing_PreviousV423=0, // Previous V4.23 [default]
   MQLumeTrailing_FastV426=1 // Fast V4.26
};

enum MQLumeWeekendScheduleMode
{
   MQLumeWeekend_Automatic=0, // Automatic: use broker trading sessions
   MQLumeWeekend_Custom=1 // Custom: my Monday broker time
};


input group "========== 00 | QUICK SETUP: CHANGE ONLY THIS =========="
input MQLumeQuickSetup MoonQuickSetup=MQLumeSetup_Default; // Choose SET 1 through SET 7, or Advanced Custom

input group "===== IMPORTANT | CHECK SET AGAIN AFTER EVERY EA UPDATE ====="
input string RecommendedSetLink="https://mqlume.com"; // Recommended set link [check after every update]

input group "===== CUSTOM SET USERS MAY IGNORE THE NOTICE ABOVE ====="

input group "========== 01 | CHOOSE TRADING MODE =========="
input MQLumeAiTradingMode AiTradingMode=MQLumeAi_Conservative; // AI profile: Conservative [default] / More Trades / Without ONNX
input bool UseFpMarketsGlobalPrimeOffset=false; // FP Markets: align pending levels with Global Prime

input group "LAB | LIQUIDITY POOLS"
input MQLumeLiquidityPoolMode LiquidityPoolMode=MQLumePool_Off; // SET 6 and SET 7 use Avoid
input double LiquidityPoolTolerancePips=3.0; // Pool price tolerance [gold pips]
input double LiquidityPoolRejectionWickPips=1.0; // Minimum rejection wick [gold pips]
input int LiquidityPoolMinimumScore=55; // Minimum pool score
input group "LAB | ENTRY QUALITY"
input bool EntryQualityFilterEnabled=false; // Additional entry quality filter
input bool EntryQualityStrictEclipse=false; // Stricter Eclipse entry threshold
input bool EntryQualityOrbitFilterEnabled=false; // Orbit entry quality filter
input group "LAB | LEVEL REARM"
input MQLumeLevelRearmMode LevelRearmMode=MQLumeRearm_Standard; // Same-level entry policy
input double LevelRearmTolerancePips=3.0; // Same-level tolerance [adjusted points; 10 = one gold pip]

input group "========== 02 | LOT SIZE & RISK =========="
input MQLumeSizingMode MoonSizing=MQLumeSizing_Auto; // Sizing: AUTO=BT 2% / live fixed; select another mode to overrid
input double MoonFixedLot=0.01; // Fixed lot [FIXED mode, or AUTO on live/demo charts]
input double MoonCustomRiskPercent=2.0; // Risk per trade [%; CUSTOM RISK mode only]
input double MaximumRiskLot=0.0; // Maximum lot for % risk [0 = no cap]
input MQLumeAdaptiveSizeMode AdaptivePositionSize=MQLumeAdaptive_Normal; // Adaptive sizing [manual % risk + ONNX; not AUTO, Growth or fixe

input group "========== 02B | OPTIONAL PER-STRATEGY SIZING =========="
input MQLumeModuleSizingMode ModuleSizingMode=MQLumeModuleSizing_Global; // Independent strategy sizing
input double MoonNovaSizingOverride=0.0; // Nova: lots or risk percent; zero uses global sizing
input double MoonApexSizingOverride=0.0; // Apex: lots or risk percent; zero uses global sizing
input double MoonZenithSizingOverride=0.0; // Zenith: lots or risk percent; zero uses global sizing
input double MoonPulseSizingOverride=0.0; // Pulse: lots or risk percent; zero uses global sizing
input double MoonEclipseSizingOverride=0.0; // Eclipse: lots or risk percent; zero uses global sizing
input double MoonOrbitSizingOverride=0.0; // Orbit: lots or risk percent; zero uses global sizing
input double MoonHaloSizingOverride=0.0; // Halo: lots or risk percent; zero uses global sizing
input double MoonTitanSizingOverride=0.0; // Titan: lots or risk percent; zero uses global sizing
input double MoonCometSizingOverride=0.0; // Comet: lots or risk percent; zero uses global sizing

input group "========== 03 | STOP LOSS & PROFIT PROTECTION =========="
input double MoonStopLossPips=20.0; // Initial stop loss [gold pips; new orders]
input bool UseSet6BalancedStopProfile=false; // SET 6: optional module stops when global SL is 20 pips
input bool UseValidatedModuleStopProfile=true; // SET 7: SL35 Zenith/Eclipse/Halo/Comet; SL20 elsewhere
input MQLumeProtectionMode MoonProtectionMode=MQLumeProtection_VirtualOnly; // How to protect open-trade profit
input bool PersistVirtualTrailing=true; // Remember virtual protection after restart
input bool MoonLockEnabled=true; // Enable MoonLock profit protection
input double MoonLockStartPer001=1.0; // Start MoonLock at profit per 0.01 lot [account money]
input MQLumeLockProfile MoonLockProfile=MQLumeLock_ClassicShield; // Choose Classic / Gradual, with or without Spike Shield
input MQLumeTrailingEngine MoonLockTrailingEngine=MQLumeTrailing_PreviousV423; // Previous V4.23 [default] / new fast V4.26
input double MoonLockPercent=50.0; // Classic profiles: share of peak profit to protect [%; default 5

input group "========== 04 | CUSTOM BE & TRAILING [MOONLOCK OFF] =========="
input bool UseCustomBreakEvenTrailing=false; // Use my BE and trailing when MoonLock is OFF
input double CustomBreakEvenStartPips=10.0; // Move to BE after this profit [gold pips]
input double CustomBreakEvenLockPips=1.0; // At BE, protect this many profit pips
input double CustomTrailingStartPips=20.0; // Start trailing after this profit [gold pips]
input double CustomTrailingDistancePips=10.0; // Keep trailing this far behind price [gold pips]
input double CustomTrailingStepPips=2.0; // Move trailing only after this further improvement [gold pips]

input group "========== 05 | TAKE PROFIT TARGETS =========="
input double MoonApexTargetPips=140.0; // Moon Apex take profit [gold pips]
input double MoonCoreTargetPips=150.0; // Other four modules: take profit [gold pips]

input MQLumeTargetExtensionMode TargetExtensionMode=MQLumeTarget_Standard; // Standard or structural-room target
input double StructuralRoomTargetPips=200.0; // Structural-room target [gold pips]

input group "========== 05B | OPTIONAL PARTIAL TAKE PROFIT =========="
input bool MoonPartialTakeProfit=false; // Close portions at cumulative profit targets
input bool MoonPartialKeepMoonLock=true; // Keep MoonLock active during partial exits
input double MoonPartialTarget1Pips=35.0; // TP1 trigger [gold pips]
input double MoonPartialPercent1=25.0; // TP1 share of original volume [%]
input double MoonPartialTarget2Pips=50.0; // TP2 trigger [gold pips]
input double MoonPartialPercent2=25.0; // TP2 share of original volume [%]
input double MoonPartialTarget3Pips=65.0; // TP3 trigger [gold pips]
input double MoonPartialPercent3=25.0; // TP3 share of original volume [%]

input group "========== 06 | INDIVIDUAL STRATEGIES [ALL SETS] =========="
input bool MoonNova=true; // Enable Moon Nova
input bool MoonApex=true; // Enable Moon Apex
input bool MoonZenith=true; // Enable Moon Zenith
input bool MoonPulse=true; // Enable Moon Pulse
input bool MoonEclipse=true; // Enable Moon Eclipse
input bool MoonOrbitEntries=true; // Allow new Orbit entries in enabled SET profiles
input bool MoonHaloEntries=true; // Allow new Halo entries in enabled SET profiles
input bool MoonTitanEntries=true; // Allow new Titan entries in enabled SET profiles
input bool MoonCometEntries=true; // Allow new Comet entries in enabled SET profiles

input group "========== 06B | ADVANCED CUSTOM ONLY =========="
input bool UsePerModuleTunedExits=true; // Only when QUICK SETUP = Advanced Custom
input bool MoonAddOnA=false; // Moon Orbit add-on [M30 pivots; OFF = default]
input bool MoonAddOnB=false; // Moon Halo add-on [H1 wide pivots; OFF = default]
input bool MoonAddOnC=false; // Moon Titan add-on [H4 pivots; OFF = default]
input bool MoonAddOnD=false; // Moon Comet add-on [H1 fast pivots; OFF = default]
input int MaxSameDirectionPositions=8; // Add-ons ON: max open positions in one direction, all modules [0
input bool AllowNettingAccount=false; // Allow entries on NETTING accounts [V4.19 is validated on hedgin

input group "========== 07 | MAGIC NUMBERS & EXISTING TRADES =========="
input int MoonTradeIdentity=33300; // MoonDog magic number [unique for each EA chart]
input int PreviousMoonTradeIdentityBase=0; // Manage previous magic number [0 = off]
input int PreviousMoonDogTradeIdentity=0; // Manage older-format magic number [0 = off]

input group "========== 08 | DAILY ENTRY HOURS =========="
input bool UseTradingHours=false; // Allow new entries only within set hours
input int TradingStartHour=2; // Entry start hour [broker time, 0-23]
input int TradingStartMinute=0; // Entry start minute [0-59]
input int TradingEndHour=19; // Entry end hour [broker time, 0-23]
input int TradingEndMinute=0; // Entry end minute [0-59]
input bool DeletePendingOutsideHours=false; // Delete pending orders outside entry hours

input group "========== 09 | WEEKEND ENTRY PAUSE =========="
input bool WeekendShieldEnabled=true; // Pause entries and remove pending for the weekend
input int WeekendFridayUtcHour=18; // Friday pause hour [UTC, 0-23]
input int WeekendFridayUtcMinute=0; // Friday pause minute [UTC, 0-59]
input MQLumeWeekendScheduleMode WeekendScheduleMode=MQLumeWeekend_Automatic; // Weekend times: automatic / custom
input int WeekendReopenDelayMinutes=240; // AUTO: wait minutes after weekly reopening
input int WeekendFallbackMondayHour=5; // AUTO fallback: Monday resume hour [broker time]
input int WeekendTesterUtcOffsetMinutes=0; // Tester: broker time minus UTC [minutes]
input int WeekendCustomMondayHour=5; // CUSTOM: Monday resume hour [broker time]
input int WeekendCustomMondayMinute=0; // CUSTOM: Monday resume minute

input group "FOREX FACTORY | ADDITIONAL NEWS SOURCE"
input string ForexFactoryAllowedUrl="https://nfs.faireconomy.media"; // Required WebRequest base URL
input string ForexFactorySetupInstructions="Tools > Options > Expert Advisors > Allow WebRequest > Add URL > OK";
input string ForexFactoryVpsInstructions="After saving the URL, sync Expert Advisors to your VPS again.";
input bool ForexFactoryCalendarEnabled=true; // Use the additional Forex Factory calendar feed

input group "========== 10 | NFP, CPI & FOMC NEWS =========="
input string NewsCurrency="USD"; // News currency [USD for gold; both news filters]
input bool UseMajorEventControl=true; // Enable separate NFP, CPI and FOMC protection
input bool TradeDuringNFP=false; // Allow trading during NFP [false = pause]
input int NFPMinutesBefore=30; // NFP: pause minutes before release
input int NFPMinutesAfter=60; // NFP: wait minutes after release
input bool TradeDuringCPI=false; // Allow trading during CPI [false = pause]
input int CPIMinutesBefore=30; // CPI: pause minutes before release
input int CPIMinutesAfter=60; // CPI: wait minutes after release
input bool TradeDuringFOMC=false; // Allow trading during FOMC [false = pause]
input int FOMCMinutesBefore=60; // FOMC: pause minutes before release
input int FOMCMinutesAfter=150; // FOMC: wait minutes after release

input group "========== 11 | OTHER NEWS & CALENDAR SAFETY =========="
input bool MoonCalendarShieldEnabled=false; // Enable the general economic-news filter
input bool FilterHighImpactNews=true; // General filter: block high-impact news
input bool FilterModerateImpactNews=false; // General filter: also block medium-impact news
input int NewsMinutesBefore=60; // General filter: pause minutes before news
input int NewsMinutesAfter=30; // General filter: wait minutes after news
input bool DeletePendingBeforeNews=true; // Both news filters: delete pending during pause
input bool NewsFailClosed=false; // Calendar unavailable: pause NEW entries [pending orders stay un
input bool UseBuiltInMajorNewsBackup=true; // Also protect verified NFP/CPI/FOMC dates [check expiry in Exper

input group "========== 12 | OPTIONAL WIDE-SPREAD PROTECTION =========="
input bool WideSpreadProtectionEnabled=false; // Wide spread: pause entries and remove pending
input double WideSpreadMaxPoints=200.0; // Spread limit [MoonDog points; 200 = 20 gold pips]

input group "========== 13 | NORMAL ACCOUNT DAILY LOSS LIMIT =========="
input bool NormalDailyLimitEnabled=false; // Enable a daily loss limit for normal accounts
input double NormalMaxDailyLossPercent=20.0; // Daily loss limit [% of day-start equity]
input bool NormalDailyClosePositions=true; // Close MoonDog positions at the daily loss limit
input bool NormalDailyDeletePendings=true; // Delete MoonDog pending at the daily loss limit
input string NormalDailyProtectionId="MAIN"; // Saved daily-limit profile name

input group "========== 14 | PROP FIRM LIMITS =========="
input bool PropFirmActive=false; // Enable prop-firm protection
input string PropFirmChallengeId="MAIN"; // Saved challenge profile name
input double PropFirmStartingBalance=0.0; // Challenge starting balance [0 = automatic]
input double PropFirmProfitTargetPercent=8.0; // Challenge profit target [%]
input double PropFirmMaxDailyLossPercent=5.0; // Firm's maximum daily loss [%]
input double PropFirmMaxTotalDrawdownPercent=10.0; // Firm's maximum total drawdown [%]
input double PropFirmSafetyBufferPercent=0.5; // Stop before the firm limit [percentage points]
input bool PropFirmStopAtProfitTarget=true; // Pause new entries at the profit target
input bool PropFirmDeletePendingsWhenBlocked=true; // Delete pending at prop loss or profit-target limits
input bool PropFirmClosePositionsOnLimit=true; // Close MoonDog positions at a loss-limit trigger
input bool PropFirmClosePositionsAtTarget=false; // Close at profit target [also enable target entry pause]

input group "========== 15 | PROP FIRM CALCULATIONS =========="
input MQLumePropDrawdownMode PropFirmDrawdownMode=MQLumePropDrawdown_Fixed; // Total drawdown: fixed / highest balance / equity
input MQLumePropDailyBaseline PropFirmDailyBaseline=MQLumePropBaseline_Equity; // Daily starting reference: balance / equity
input MQLumePropDailyLossAmount PropFirmDailyLossAmount=MQLumePropDailyAmount_Initial; // Daily loss allowance: initial / daily reference
input MQLumePropTrailingAmount PropFirmTrailingAmount=MQLumePropTrailing_Fixed; // Trailing allowance: fixed amount / % of peak
input int PropFirmDailyResetHour=0; // Firm reset hour [broker time, 0-23]
input int PropFirmDailyResetMinute=0; // Firm reset minute [0-59]
input int PropFirmMaximumExposureSlots=0; // Max positions + pending [0 = strategy limit]

input group "========== 16 | AUTOMATIC FIXED-LOT GROWTH =========="
input bool LotScalingEnabled=false; // Grow the fixed lot as the account grows
input double LotScalingBaseBalance=0.0; // Growth starting balance [0 = save automatically]
input double LotScalingBalanceStep=500.0; // Account growth needed for each lot increase
input double LotScalingLotStep=0.01; // Lot added at each growth step
input double LotScalingMaxLot=0.03; // Maximum lot from automatic growth
input bool LotScalingUseEquity=false; // Use equity for growth [false = balance]
input bool LotScalingOnlyUp=false; // Keep the highest reached growth level
input bool LotScalingPersistState=true; // Remember the growth level after restart
input string LotScalingStateId="MAIN"; // Saved lot-growth profile name
input bool LotScalingRefreshPendingOrders=true; // Refresh pending volumes after balance growth
input double LotScalingPendingSafeDistancePips=5.0; // Minimum pending refresh distance [gold pips]

input group "========== 17 | ORDER COMMENTS =========="
input string OrderCommentText="@MQLume"; // Entry comments use @MQLume and the strategy name
input bool AppendModuleToComment=false; // Append module number to applicable management comments
input bool DetailedOrderComments=false; // Include execution context in strategy order comments
input bool PropFirmBlankOrderComment=false; // Legacy option; fixed comment policy takes precedence

input group "========== 18 | SLIPPAGE MEASUREMENT =========="
input bool ShowExecutionComparison=true; // Measure slippage and enable its panel
input int ExecutionMinimumTrades=10; // Closed trades before an overall rating
input double ExecutionExcellentMax=0.05; // EXCELLENT: max one-way slippage [gold price]
input double ExecutionGoodMax=0.15; // GOOD: max one-way slippage [gold price]
input double ExecutionNormalMax=0.35; // NORMAL: max one-way slippage [gold price]
input double ExecutionPoorMax=0.75; // POOR: max one-way slippage [higher = BAD]

input group "========== 19 | PANEL & STARTUP IMAGE =========="
input bool MoonDashboardVisible=false; // Open full panel on startup [OFF = lightweight; use Show panel]
input double MoonDashboardScale=1.1; // Panel size [smaller number = smaller panel]
input bool ShowLaunchSplash=true; // Show MoonDog startup image
input int LaunchSplashSeconds=3; // Startup image duration [seconds]

input group "========== 20 | TESTING & LOCAL REVIEW LOG =========="
input bool FastBacktest=true; // Reduce drawing during backtests
input bool LocalLearningLogEnabled=false; // Save local review log [no auto-training]
input string CalendarWorkerSession=""; // INTERNAL calendar helper: always leave empty on your trading ch

input group "Custom Order Comment"
input string UserComment=""; // Custom text: up to 10 characters; 4 with detailed comments
const int USER_COMMENT_LIMIT=10;



// Protection distances use strategy price units; the middle slots remain reserved.
enum MQLumeProtectionParameter
{
   PROTECTION_TRAILING_DISTANCE=0,
   PROTECTION_TRAILING_START=1,
   PROTECTION_RESERVED_2=2,
   PROTECTION_RESERVED_3=3,
   PROTECTION_RESERVED_4=4,
   PROTECTION_BREAK_EVEN_START=5,
   PROTECTION_BREAK_EVEN_LOCK=6,
   PROTECTION_PARAMETER_COUNT=7
};

struct MQLumeStrategyConfig
{
   int moduleIndex;
   string name;
   int strategyId;
   int coreSlot;
   ENUM_TIMEFRAMES pivotTimeframe;
   ENUM_TIMEFRAMES triggerTimeframe;
   int olderBars;
   int newerBars;
   int searchDepth;
   double minPivotDistance;
   double buyOffset;
   double sellOffset;
   int pendingLimit;
   double pendingSpacing;
   int expiryHours;
   double targetDistance;
   double protectionDistances[PROTECTION_PARAMETER_COUNT];
   ENUM_TIMEFRAMES protectionTimeframe;
   int protectionOlderBars;
   int protectionNewerBars;
   int protectionMinDistance;
   double protectionThreshold;
   int positionLimit;
   double referencePrice;
   double protectionDistance;
   double stopDistance;
   double lockStart;
   double lockPercent;
   double primaryThreshold;
   double consensusThreshold;
   double priceScale;
};

struct MQLumePendingGeometry
{
   int moduleIndex;
   int coreSlot;
   bool buy;
   double pivotPrice;
   double entryPrice;
   double stopLoss;
   double takeProfit;
   datetime signalTime;
   datetime nominalExpiration;
   double primaryThreshold;
   double consensusThreshold;
};

bool MQLumeStrategyEnabled(const int module,const MQLumeQuickSetup quickSetup,const bool &enabled[])
{
   if(module<0 || module>8) return false;
   if(module>=ArraySize(enabled) || !enabled[module]) return false;
   if(quickSetup==MQLumeSetup_Advanced) return true;
   if(quickSetup==MQLumeSetup_EightModuleLocks) return module!=5;
   return module<5 || quickSetup==MQLumeSetup_AllNine || quickSetup==MQLumeSetup_AllNineModuleLocks || quickSetup==MQLumeSetup_SelectiveNine;
}

int MQLumeCurrentMagicModule(const long magic,const long currentBase,
                         const MQLumeQuickSetup quickSetup,const bool &enabled[])
{
   long identity=magic-currentBase;
   if(identity>=1 && identity<=5) return (int)identity-1;
   if(identity<6 || identity>9) return -1;
   int module=(int)identity-1;
   if(quickSetup==MQLumeSetup_Advanced)
   {
      const bool addOns[]={MoonAddOnA,MoonAddOnB,MoonAddOnC,MoonAddOnD};
      return addOns[module-5] ? module : -1;
   }
   return quickSetup==MQLumeSetup_AllNine || quickSetup==MQLumeSetup_AllNineModuleLocks ||
          quickSetup==MQLumeSetup_EightModuleLocks || quickSetup==MQLumeSetup_SelectiveNine ? module : -1;
}

int MQLumeRecognizeMagic(const long magic,const long currentBase,const int previousBase,
                     const int legacyBase,const MQLumeQuickSetup quickSetup,const bool &enabled[])
{
   int module=MQLumeCurrentMagicModule(magic,currentBase,quickSetup,enabled);
   if(module>=0) return module;
   long identity=magic-(long)previousBase;
   if(previousBase>0 && identity>=1 && identity<=5) return (int)identity-1;
   if(legacyBase<=0) return -1;
   identity=magic-(long)legacyBase;
   if(identity<9 || identity>15) return -1;
   switch((int)identity)
   {
      case 9:  return 1;
      case 12: return 0;
      case 13: return 4;
      case 14: return 2;
      case 15: return 3;
   }
   return -1;
}

// MQLume | https://mqlume.com
// Strategy configuration
bool MQLumeLoadStrategyConfig(const int module,const MQLumeQuickSetup quickSetup,const bool tunedExits,
                         const double stopLossPips,const double apexTargetPips,
                         const double coreTargetPips,const double globalLockStart,
                         const double globalLockPercent,const double primaryThreshold,
                         const double consensusThreshold,MQLumeStrategyConfig &config)
{
   if(module<0 || module>8) return false;
   const string names[9]={"Nova","Apex","Zenith","Pulse","Eclipse","Orbit","Halo","Titan","Comet"};
   const ENUM_TIMEFRAMES pivotTf[9]={PERIOD_H1,PERIOD_H1,PERIOD_H1,PERIOD_H1,PERIOD_H1,PERIOD_M30,PERIOD_H1,PERIOD_H4,PERIOD_H1};
   const ENUM_TIMEFRAMES triggerTf[9]={PERIOD_M15,PERIOD_M5,PERIOD_M15,PERIOD_M15,PERIOD_M15,PERIOD_M15,PERIOD_M15,PERIOD_M5,PERIOD_M5};
   const int older[9]={30,26,25,26,7,18,25,5,5};
   const int newer[9]={19,24,23,20,5,5,5,2,18};
   const int depth[9]={110,140,145,235,200,120,120,120,200};
   const double distance[9]={160,120,10,80,40,300,80,80,0};
   const double buyOffset[9]={-120,-115,-60,-140,-150,-50,-100,50,-150};
   const double sellOffset[9]={-110,-145,-145,-170,-145,50,-100,-150,-150};
   const int batches[9]={3,5,5,5,3,3,3,5,3};
   const double spacing[9]={55,55,90,5,5,55,55,55,55};
   const int expiry[9]={30,20,60,55,15,30,30,15,60};
   const int positions[9]={99,5,5,20,99,99,99,99,99};
   const double referencePrice[9]={2600,2400,2600,2800,1900,2600,2600,2600,2600};
   const double protectionDistance[9]={110,140,90,130,700,110,110,110,110};
   const int slots[9]={0,1,2,3,4,0,3,3,3};
   const double tunedStops[9]={300,250,250,200,200,300,300,300,300};
   const double tunedStarts[9]={1.25,0.75,0.5,0.75,1.0,0.5,1.25,1.25,1.25};
   const double tunedLocks[9]={40,50,30,50,50,50,40,40,40};
   const double tunedConsensus[9]={0.53,0.53,0.56,0.53,0.53,0.56,0.53,0.56,0.56};
   // Columns: trailing distance/start, three reserved slots, break-even start/lock.
   const double protectionDefaults[9][PROTECTION_PARAMETER_COUNT]={
      {495,400,5000,1900,250,260,80},
      {500,1200,5000,1950,350,330,80},
      {450,900,5000,2800,350,340,30},
      {1250,650,5000,1950,250,270,0},
      {445,355,5000,1850,250,160,50},
      {495,400,5000,1900,250,260,80},
      {495,400,5000,1900,250,260,80},
      {495,400,5000,1900,250,260,80},
      {495,400,5000,1900,250,260,80}
   };
   const int protectionOlderBars[9]={0,0,12,15,1,0,0,0,0};
   const int protectionNewerBars[9]={0,0,17,3,9,0,0,0,0};
   const int protectionMinDistance[9]={100,100,1000,1200,1500,100,100,100,100};
   const double thresholds[9]={0,0,45,16,46,0,0,0,0};
   ZeroMemory(config);
   config.moduleIndex=module;
   config.name=names[module];
   config.strategyId=module+1;
   config.coreSlot=slots[module];
   config.pivotTimeframe=pivotTf[module];
   config.triggerTimeframe=triggerTf[module];
   config.olderBars=older[module];
   config.newerBars=newer[module];
   config.searchDepth=depth[module];
   config.minPivotDistance=distance[module];
   config.buyOffset=buyOffset[module];
   config.sellOffset=sellOffset[module];
   config.pendingLimit=batches[module];
   config.pendingSpacing=spacing[module];
   config.expiryHours=expiry[module];
   config.positionLimit=positions[module];
   config.referencePrice=referencePrice[module];
   config.protectionDistance=protectionDistance[module];
   for(int parameter=0;parameter<PROTECTION_PARAMETER_COUNT;parameter++)
      config.protectionDistances[parameter]=protectionDefaults[module][parameter];
   config.protectionTimeframe=PERIOD_H1;
   config.protectionOlderBars=protectionOlderBars[module];
   config.protectionNewerBars=protectionNewerBars[module];
   config.protectionMinDistance=protectionMinDistance[module];
   config.protectionThreshold=thresholds[module];
   config.targetDistance=10.0*(module==1 ? apexTargetPips : coreTargetPips);
   bool useTunedExitSettings=quickSetup==MQLumeSetup_Advanced && tunedExits;
   bool presetLocks=quickSetup==MQLumeSetup_ModuleLocks || quickSetup==MQLumeSetup_AllNineModuleLocks ||
                    quickSetup==MQLumeSetup_EightModuleLocks || quickSetup==MQLumeSetup_SelectiveNine;
   config.stopDistance=useTunedExitSettings ? tunedStops[module] : 10.0*stopLossPips;
   config.lockStart=useTunedExitSettings || presetLocks ? tunedStarts[module] : globalLockStart;
   config.lockPercent=useTunedExitSettings || presetLocks ? tunedLocks[module] : globalLockPercent;
   if(useTunedExitSettings)
   {
      if(module==6) config.primaryThreshold=0.56;
      else config.primaryThreshold=0.53;
   }
   else config.primaryThreshold=primaryThreshold;
   config.consensusThreshold=useTunedExitSettings ? tunedConsensus[module] : consensusThreshold;
   const bool selective=quickSetup==MQLumeSetup_SelectiveFive || quickSetup==MQLumeSetup_SelectiveNine;
   if(selective)
   {
      // The selected profiles tighten pivot distance and lookback geometry.
      const double selectiveDistance[5]={184.0,138.0,11.5,92.0,46.0};
      if(module<5) config.minPivotDistance=selectiveDistance[module];
      if(module==1) config.newerBars=20;
      if(module==2) { config.olderBars=29; config.newerBars=20; }
      if(module==4) config.olderBars=8;
   }
   if(MathAbs(stopLossPips-20.0)<=1e-9)
   {
      if(quickSetup==MQLumeSetup_SelectiveNine && UseValidatedModuleStopProfile &&
         (module==2 || module==4 || module==6 || module==8)) config.stopDistance=350.0;
      if(quickSetup==MQLumeSetup_SelectiveFive && UseSet6BalancedStopProfile)
      {
         if(module==2) config.stopDistance=350.0;
         if(module==4) config.stopDistance=250.0;
      }
   }
   config.priceScale=1.0;
   return true;
}

struct MQLumeBrokerAlignment
{
   bool active;
   double buyUnits, sellUnits;
};
MQLumeBrokerAlignment mqlumeBrokerAlignment;

bool MQLumeIsFpMarkets(string server,string company)
{
   StringToLower(server);
   StringToLower(company);
   return StringFind(server,"fpmarkets")==0 || StringFind(server,"fp markets")==0 ||
          StringFind(company,"fpmarkets")==0 || StringFind(company,"fp markets")==0 ||
          StringFind(company,"first prudential markets")==0;
}

void MQLumeConfigureBrokerAlignment(const bool gold,const bool enabled,const string server,
                                   const string company,const double pipSize,const double tickSize,
                                   MQLumeBrokerAlignment &alignment)
{
   ZeroMemory(alignment);
   if(!gold || !MQLumeIsFpMarkets(server,company)) return;
   if(!enabled)
   {
      Print("MQLume FP Markets alignment | OFF");
      return;
   }
   if(pipSize<=0.0 || tickSize<=0.0) return;
   alignment.active=true;
   alignment.buyUnits=MathRound(0.05/tickSize)*tickSize/pipSize;
   alignment.sellUnits=0.0;
   Print("MQLume FP Markets alignment | ON | buy_price_shift=",alignment.buyUnits*pipSize,
         " | sell_price_shift=",alignment.sellUnits*pipSize);
}

double MQLumeGapPivotAdjustment(const ENUM_TIMEFRAMES period,const int index,const bool buy,
                                const MqlRates &bars[])
{
   if(!mqlumeBrokerAlignment.active || index<2 || (period!=PERIOD_H1 && period!=PERIOD_M30) ||
      index>=ArraySize(bars)) return 0.0;
   MqlRates older=bars[index],newer=bars[index-1];
   if((long)newer.time-(long)older.time<=PeriodSeconds(period)) return 0.0;
   MqlDateTime opening;
   if(!TimeToStruct(newer.time,opening) || opening.hour!=1 || opening.min!=0) return 0.0;
   const double quarterRange=(newer.high-newer.low)*0.25;
   const double edgeGap=buy ? older.high-newer.high : newer.low-older.low;
   if(edgeGap<0.0 || edgeGap>MathMin(quarterRange,1.5)) return 0.0;
   MqlRates openingMinutes[];
   if(CopyRates(NULL,PERIOD_M1,newer.time,newer.time+120,openingMinutes)<1 ||
      openingMinutes[0].time<=newer.time) return 0.0;
   return MathMin(quarterRange,3.0);
}

void MQLumeScaleStrategyConfig(const MQLumeStrategyConfig &base,const double previousDayOpen,
                          const double pipSize,const double point,const long stopsLevel,
                          const bool testerNonGoldMode,MQLumeStrategyConfig &config)
{
   config=base;
   if(base.referencePrice>0.0)
   {
      config.priceScale=previousDayOpen>0.0 ? previousDayOpen/base.referencePrice : 1.0;
      config.minPivotDistance*=config.priceScale;
      config.buyOffset=MathRound(config.buyOffset*config.priceScale);
      config.sellOffset=MathRound(config.sellOffset*config.priceScale);
      for(int parameter=0;parameter<PROTECTION_PARAMETER_COUNT;parameter++)
         config.protectionDistances[parameter]*=config.priceScale;
   }
   config.buyOffset+=mqlumeBrokerAlignment.buyUnits;
   config.sellOffset-=mqlumeBrokerAlignment.sellUnits;
   double minimumTarget=pipSize>0.0 ? 2.0*(double)stopsLevel*point/pipSize : 0.0;
   if(config.targetDistance<minimumTarget || config.targetDistance<=0.0)
      config.targetDistance=minimumTarget>0.0 ? minimumTarget : 1.0;
   if(testerNonGoldMode) config.pendingLimit=1;
}

bool MQLumeHasNearbyPending(const double price,const double distance,const double &pendingPrices[])
{
   for(int i=0;i<ArraySize(pendingPrices);i++)
      if(MathAbs(pendingPrices[i]-price)<distance) return true;
   return false;
}

double MQLumeFindPivot(const MQLumeStrategyConfig &config,const bool buy,
                   const double bid,const double ask,const double pipSize,const int digits,
                   const MqlRates &bars[],const double &pendingPrices[])
{
   int required=config.searchDepth+2+config.olderBars;
   if(required<1 || ArraySize(bars)<required || !ArrayGetAsSeries(bars)) return 0.0;
   for(int shift=config.newerBars+1;shift<=config.searchDepth;shift++)
   {
      double pivot=buy ? bars[shift].high : bars[shift].low;
      if(buy ? pivot<=ask+config.minPivotDistance*pipSize
             : pivot>=bid-config.minPivotDistance*pipSize) continue;
      bool extreme=true;
      for(int k=shift-config.newerBars;k<=shift+config.olderBars;k++)
         if(buy ? bars[k].high>pivot : bars[k].low<pivot) { extreme=false; break; }
      if(!extreme) continue;
      for(int k=0;k<shift;k++)
         if(buy ? bars[k].high>pivot : bars[k].low<pivot) { extreme=false; break; }
      if(!extreme) continue;
      const double gapAdjustment=MQLumeGapPivotAdjustment(config.pivotTimeframe,shift,buy,bars);
      pivot=NormalizeDouble(pivot+(buy ? gapAdjustment : -gapAdjustment),digits);
      double entry=NormalizeDouble(pivot+(buy ? config.buyOffset : -config.sellOffset)*pipSize,digits);
      if(MQLumeHasNearbyPending(entry,config.pendingSpacing*pipSize,pendingPrices)) continue;
      return NormalizeDouble(pivot,digits);
   }
   return 0.0;
}

bool MQLumePassPendingPlacementGates(const MQLumeStrategyConfig &config,const bool buy,
                                 const double pivot,const double entry,const double pipSize,
                                 const double &pendingPrices[])
{
   if(MQLumeHasNearbyPending(entry,config.pendingSpacing*pipSize,pendingPrices)) return false;
   int count=ArraySize(pendingPrices);
   if(count==config.pendingLimit && count>0)
   {
      double extreme=pendingPrices[0];
      for(int i=1;i<count;i++)
         extreme=buy ? MathMin(extreme,pendingPrices[i]) : MathMax(extreme,pendingPrices[i]);
      if(buy ? extreme<pivot : pivot<extreme) return false;
   }
   for(int i=0;i<count;i++)
      if(buy ? pendingPrices[i]<=entry : entry<=pendingPrices[i]) return false;
   return true;
}

void MQLumeResolvePendingExpiration(const MQLumeStrategyConfig &config,const datetime now,
                                const long supportedModes,const bool weekendShield,
                                const datetime nextWeekendCutoff,
                                const bool forcedMode,const ENUM_ORDER_TYPE_TIME cachedMode,
                                ENUM_ORDER_TYPE_TIME &type,datetime &expiration)
{
   type=ORDER_TIME_GTC;
   expiration=0;
   long duration=config.expiryHours>0 ? (long)config.expiryHours*3600 : 86400;
   if(forcedMode) { type=cachedMode; return; }
   if(weekendShield && (supportedModes&SYMBOL_EXPIRATION_SPECIFIED)!=0)
   {
      datetime candidate=(datetime)((long)now+duration);
      if(nextWeekendCutoff>now && nextWeekendCutoff<candidate) candidate=nextWeekendCutoff;
      if(candidate>now) { type=ORDER_TIME_SPECIFIED; expiration=candidate; return; }
   }
   if(supportedModes==0 || (supportedModes&SYMBOL_EXPIRATION_GTC)!=0) return;
   if((supportedModes&SYMBOL_EXPIRATION_DAY)!=0) { type=ORDER_TIME_DAY; return; }
   if((supportedModes&SYMBOL_EXPIRATION_SPECIFIED)!=0) type=ORDER_TIME_SPECIFIED;
   else if((supportedModes&SYMBOL_EXPIRATION_SPECIFIED_DAY)!=0) type=ORDER_TIME_SPECIFIED_DAY;
   else return;
   expiration=(datetime)((long)now+duration);
}

bool MQLumeBuildPendingGeometry(const MQLumeStrategyConfig &config,const bool buy,
                           const double pivot,const double bid,const double ask,
                           const double pipSize,const double point,const int digits,
                           const double stopDistancePrice,const double minimumBrokerDistance,
                           const datetime now,MQLumePendingGeometry &signal)
{
   ZeroMemory(signal);
   if(pivot<=0.0) return false;
   double entry=NormalizeDouble(pivot+(buy ? config.buyOffset : -config.sellOffset)*pipSize,digits);
   if(entry<=0.0) return false;
   if(buy ? entry-(point+minimumBrokerDistance)<=ask
          : bid<=point+minimumBrokerDistance+entry) return false;
   double stop=NormalizeDouble(entry+(buy ? -stopDistancePrice : stopDistancePrice),digits);
   double actualStopDistance=buy ? entry-stop : stop-entry;
   if(point*0.5+actualStopDistance<minimumBrokerDistance) return false;
   double takeProfit=NormalizeDouble(entry+(buy ? 1.0 : -1.0)*config.targetDistance*pipSize,digits);
   if((buy ? takeProfit-entry : entry-takeProfit)<minimumBrokerDistance)
      takeProfit=NormalizeDouble(entry+(buy ? minimumBrokerDistance : -minimumBrokerDistance),digits);
   signal.moduleIndex=config.moduleIndex;
   signal.coreSlot=config.coreSlot;
   signal.buy=buy;
   signal.pivotPrice=pivot;
   signal.entryPrice=entry;
   signal.stopLoss=stop;
   signal.takeProfit=takeProfit;
   signal.signalTime=now;
   signal.nominalExpiration=now+3600*(config.expiryHours<2 ? 1 : config.expiryHours);
   signal.primaryThreshold=config.primaryThreshold;
   signal.consensusThreshold=config.consensusThreshold;
   return true;
}


#resource "Models\\MQLumePrimary.onnx" as uchar mqlumePrimaryBytes[]

#resource "Models\\MQLumeConsensus.onnx" as uchar mqlumeConsensusBytes[]

struct MQLumeModelRequest
{
   int module;
   int coreSlot;
   bool buy;
   datetime signalTime;
   double entryPrice;
   double primaryThreshold;
   double consensusThreshold;
};

enum MQLumeModelDecision
{
   MQLumeModelAccepted=1,
   MQLumePrimaryRejected=2,
   MQLumeConsensusRejected=3,
   MQLumeModelsUnavailable=4,
   MQLumeFeaturesUnavailable=5,
   MQLumePrimaryRunFailed=6,
   MQLumeConsensusRunFailed=7,
   MQLumeOutputInvalid=8,
   MQLumeModelsBypassed=9
};

struct MQLumeModelResult
{
   MQLumeModelDecision reason;
   double primaryMean;
   double primaryDeviation;
   double primaryScore;
   double consensusMean;
   double consensusDeviation;
   double consensusScore;
   float features[18];
   float primaryProbabilities[9];
   float consensusProbabilities[9];
};

// Entry-quality model: branch decisions and weighted leaf contributions.
// Shared feature vector: 0:PrimaryMean, 1:PrimaryDeviation, 2:PrimaryScore, 3:ConsensusMean, 4:ConsensusDeviation, 5:ConsensusScore, 6:ModelDisagreement, 7:ModelFeature5, 8:ModelFeature6, 9:ModelFeature7, 10:ModelFeature8, 11:ModelFeature9, 12:ModelFeature10, 13:ModelFeature11, 14:ModelFeature12, 15:ModelFeature13, 16:ModelFeature14, 17:ModelFeature15, 18:ModelFeature16, 19:ModelFeature17, 20:PivotPrice, 21:EntryPrice, 22:StopDistance
double MoonQualityCoreMargin(const double &features[])
{
   const bool rule4 = (0.552523365 < features[3]);
   const bool rule5 = (!rule4);
   const bool rule9 = (features[14] <= 0.23698151);
   const bool rule10 = (rule5 && rule9);
   const bool rule11 = (!rule9);
   const bool rule12 = (rule5 && rule11);
   const bool rule17 = (0.243886835 < features[14]);
   const bool rule18 = (rule10 && rule17);
   const bool rule19 = (!rule17);
   const bool rule20 = (rule10 && rule19);
   const bool rule24 = (features[19] <= 2.6922515650000003);
   const bool rule25 = (rule4 && rule24);
   const bool rule26 = (!rule24);
   const bool rule27 = (rule4 && rule26);
   const bool rule30 = (-0.603553385 < features[9]);
   const double sum33 = (rule30 ? 0.030397240801051953 : -0.03577747436752915);
   const double sum34 = (rule27 ? 0.04665721907170712 : sum33);
   const bool rule35 = (rule27 || rule25);
   const double sum37 = (sum34 + 0.8084580270709397);
   const bool rule38 = (0.23698151 < features[14]);
   const bool rule39 = (rule35 && rule38);
   const bool rule40 = (!rule38);
   const bool rule41 = (rule35 && rule40);
   const bool rule42 = (2.6922515650000003 < features[19]);
   const double sum45 = (rule42 ? 0.041719151621480106 : -0.014569956215313692);
   const double sum46 = (sum37 + sum45);
   const double sum49 = (rule42 ? 0.04052538855298296 : -0.013844443287939127);
   const double sum50 = (sum46 + sum49);
   const double sum53 = (rule42 ? 0.039375276670531915 : -0.013159014923736806);
   const double sum54 = (sum50 + sum53);
   const double sum57 = (rule42 ? 0.03826533121152351 : -0.012511002793155977);
   const double sum58 = (sum54 + sum57);
   const double sum61 = (rule42 ? 0.037192493504531944 : -0.011897961908970732);
   const double sum62 = (sum58 + sum61);
   const double sum65 = (rule42 ? 0.03615407638221557 : -0.011317661752204741);
   const double sum66 = (sum62 + sum65);
   const bool rule67 = (rule41 && rule17);
   const bool rule68 = (rule41 && rule19);
   const bool rule70 = (-0.603553385 < features[8]);
   const double sum73 = (rule70 ? -0.01583121809881925 : 0.03572375279379795);
   const double sum74 = (sum66 + sum73);
   const double sum77 = (rule70 ? -0.015019810184817187 : 0.03459948625350813);
   const double sum78 = (sum74 + sum77);
   const double sum81 = (rule42 ? 0.035569163356860584 : -0.011939617465821527);
   const double sum82 = (sum78 + sum81);
   const double sum84 = (sum66 + 0.03808041223075184);
   const double sum86 = (sum84 + 0.0370364499057329);
   const double sum87 = (sum86 + sum81);
   const double sum88 = (rule12 ? 0.76800299836011 : sum37);
   const bool rule89 = (rule12 || rule39);
   const double sum91 = (sum88 + 0.03958920873524946);
   const double sum93 = (sum91 + 0.03835986874113481);
   const double sum95 = (sum93 + 0.03717534523269158);
   const double sum97 = (sum95 + 0.03603224381581813);
   const double sum99 = (sum97 + 0.03492760275484447);
   const double sum101 = (sum99 + 0.033858810272345705);
   const bool rule102 = (features[14] <= 0.243886835);
   const bool rule103 = (rule89 && rule102);
   const bool rule104 = (!rule102);
   const bool rule105 = (rule89 && rule104);
   const bool rule107 = (rule18 ? false : true);
   const double sum108 = (rule18 ? 0.3948630461332008 : sum101);
   const double sum109 = (rule18 ? -0.04634187945344529 : 0.03126025155708783);
   const bool rule110 = (rule18 || rule105);
   const double sum111 = (sum108 + 0.03808041223075184);
   const double sum112 = (sum111 + 0.0370364499057329);
   const double sum113 = (sum112 + sum109);
   const bool rule114 = (rule67 ? false : rule107);
   const double sum115 = (rule67 ? sum87 : sum113);
   const bool rule116 = (rule67 || rule110);
   const double sum118 = (sum115 + 0.03517177843808823);
   const bool rule120 = (rule103 && rule4);
   const bool rule121 = (rule103 && rule5);
   const double sum123 = (sum101 + -0.04020893429012491);
   const double sum125 = (sum123 + -0.03811899658816483);
   const double sum126 = (sum101 + sum73);
   const double sum127 = (sum126 + sum77);
   const double sum128 = (rule121 ? sum125 : sum127);
   const bool rule129 = (rule121 || rule120);
   const bool rule130 = (rule20 ? false : true);
   const double sum131 = (rule20 ? -0.04634187945344529 : 0.03126025155708783);
   const double sum132 = (rule20 ? 0.31653511525491107 : sum128);
   const bool rule133 = (rule20 || rule129);
   const double sum134 = (sum132 + sum131);
   const bool rule135 = (rule68 ? false : rule130);
   const double sum136 = (rule68 ? sum82 : sum134);
   const bool rule137 = (rule68 || rule133);
   const bool rule141 = (0.47540845 < features[12]);
   const bool rule142 = (rule137 && rule141);
   const bool rule143 = (!rule141);
   const bool rule144 = (rule137 && rule143);
   const bool rule147 = (1.8868469 < features[16]);
   const double sum150 = (rule147 ? 0.021213391072297708 : -0.053039570725452116);
   const double sum151 = (rule144 ? 0.01607703712007016 : sum150);
   const bool rule152 = (rule144 || rule142);
   const double sum153 = (sum136 + sum151);
   const bool rule154 = (rule152 && rule4);
   const bool rule155 = (rule152 && rule5);
   const double sum159 = (rule70 ? -0.014901522484971438 : 0.033846024332406924);
   const bool rule160 = (rule116 ? true : false);
   const bool rule161 = (rule116 ? rule114 : rule135);
   const double sum162 = (rule116 ? sum118 : sum153);
   const double sum163 = (rule155 ? -0.03333925515262018 : sum159);
   const double sum164 = (rule116 ? 0.0342135855645462 : sum163);
   const bool rule165 = (rule116 || rule155);
   const bool rule166 = (rule165 || rule154);
   const bool rule168 = (features[12] <= 0.509758385);
   const bool rule169 = (rule166 && rule168);
   const bool rule170 = (!rule168);
   const bool rule171 = (rule166 && rule170);
   const bool rule173 = (2.04992366 < features[16]);
   const bool rule175 = (1.7954702349999998 < features[19]);
   const bool rule176 = (rule171 ? rule173 : rule175);
   const bool rule177 = (rule171 || rule169);
   const bool rule180 = (0.8201217350000001 < features[19]);
   const double sum182 = (rule180 ? 0.021583478760400863 : 0.03146574339124556);
   const bool rule183 = (rule180 && rule24);
   const bool rule184 = (rule177 && rule183);
   const bool rule185 = (!rule183);
   const bool rule186 = (rule177 && rule185);
   const bool rule189 = (0.865873215 < features[17]);
   const double sum192 = (rule189 ? 0.000715397496830107 : -0.053548911868554164);
   const double sum193 = (rule186 ? sum182 : sum192);
   const bool rule194 = (rule186 || rule184);
   const double sum195 = (sum162 + sum164);
   const double sum198 = (rule176 ? 0.03102608723455591 : -0.037466773566014196);
   const double sum201 = (rule176 ? -0.0012488227274404969 : 0.04108564703840708);
   const double sum202 = (rule171 ? sum198 : sum201);
   const double sum203 = (sum195 + sum202);
   const bool rule204 = (features[3] <= 0.552523365);
   const bool rule205 = (rule194 && rule161);
   const bool rule206 = (!rule161);
   const bool rule207 = (rule194 && rule206);
   const double sum208 = (sum203 + sum193);
   const double sum212 = (rule42 ? -0.04283606784596782 : -0.04282182431745695);
   const double sum213 = (rule204 ? -0.04037885511254967 : sum212);
   const double sum217 = (rule42 ? 0.03398191657908801 : -0.010689239541443648);
   const double sum218 = (rule204 ? 0.0 : sum217);
   const double sum219 = (rule204 ? sum213 : sum218);
   const double sum220 = (sum208 + sum219);
   const bool rule221 = (0.509758385 < features[12]);
   const bool rule222 = (rule207 && rule221);
   const bool rule223 = (!rule221);
   const bool rule224 = (rule207 && rule223);
   const double sum226 = (sum208 + 0.028247550808411195);
   const bool rule227 = (rule205 && rule168);
   const bool rule228 = (rule205 && rule170);
   const double sum229 = (rule222 ? sum220 : sum226);
   const bool rule230 = (rule222 || rule228);
   const double sum231 = (rule224 ? sum220 : sum226);
   const bool rule232 = (rule224 || rule227);
   const bool rule233 = (rule230 ? rule173 : rule175);
   const double sum234 = (rule230 ? sum229 : sum231);
   const bool rule235 = (rule230 || rule232);
   const bool rule236 = (rule235 && rule180);
   const bool rule237 = (!rule180);
   const bool rule238 = (rule235 && rule237);
   const bool rule239 = (rule236 && rule42);
   const bool rule240 = (!rule42);
   const bool rule241 = (rule236 && rule240);
   const double sum244 = (rule233 ? 0.02971612998106773 : -0.034785093967592044);
   const double sum247 = (rule233 ? -0.0019514737452822975 : 0.04004898000299356);
   const double sum248 = (rule230 ? sum244 : sum247);
   const double sum249 = (sum234 + sum248);
   const double sum252 = (rule189 ? 0.0005373780018289367 : -0.04984110537205928);
   const double sum253 = (sum249 + sum252);
   const double sum256 = (rule70 ? -0.050191825519569556 : -0.0004894252134531527);
   const double sum257 = (sum253 + sum256);
   const bool rule258 = (rule241 && rule160);
   const bool rule259 = (!rule160);
   const bool rule260 = (rule241 && rule259);
   const bool rule261 = (rule238 || rule239);
   const double sum264 = (rule238 ? 0.031051400794866593 : 0.020202678761393644);
   const double sum265 = (sum249 + sum264);
   const double sum268 = (rule238 ? 0.03000673223371656 : 0.019460683696902153);
   const double sum269 = (sum265 + sum268);
   const bool rule270 = (rule261 && rule259);
   const bool rule271 = (rule261 && rule160);
   const double sum272 = (rule258 ? sum257 : sum269);
   const bool rule273 = (rule258 || rule271);
   const double sum274 = (rule260 ? sum257 : sum269);
   const bool rule275 = (rule260 || rule270);
   const bool rule278 = (features[4] <= 0.027062370000000002);
   const bool rule279 = (rule275 && rule278);
   const bool rule280 = (!rule278);
   const bool rule281 = (rule275 && rule280);
   const bool rule284 = (0.00838349 < features[6]);
   const double sum287 = (rule284 ? 0.00481370291876206 : -0.044814172503438554);
   const double sum288 = (rule273 ? sum272 : sum274);
   const bool rule289 = (rule273 || rule279);
   const double sum292 = (rule273 ? 0.03151403162662694 : 0.017678221556112664);
   const double sum293 = (rule281 ? sum287 : sum292);
   const double sum294 = (rule281 ? sum274 : sum288);
   const bool rule295 = (rule281 || rule289);
   const bool rule297 = (features[12] <= 0.488946735);
   const bool rule298 = (rule295 && rule297);
   const bool rule299 = (!rule297);
   const bool rule300 = (rule295 && rule299);
   const double sum301 = (sum294 + sum293);
   const double sum304 = (rule173 ? 0.026081634378126495 : -0.03257651929957014);
   const double sum305 = (sum301 + sum304);
   const bool rule306 = (features[19] <= 0.8201217350000001);
   const bool rule307 = (rule300 && rule306);
   const bool rule308 = (!rule306);
   const bool rule309 = (rule300 && rule308);
   const double sum311 = (sum301 + 0.02056504539944753);
   const bool rule312 = (rule298 && rule180);
   const bool rule313 = (rule298 && rule237);
   const double sum314 = (rule307 ? sum305 : sum311);
   const bool rule315 = (rule307 || rule313);
   const double sum316 = (rule309 ? sum305 : sum311);
   const bool rule317 = (rule309 || rule312);
   const bool rule318 = (rule317 && rule42);
   const bool rule319 = (rule317 && rule240);
   const double sum322 = (rule189 ? 0.0016471144301369652 : -0.04615529809445795);
   const double sum323 = (sum316 + sum322);
   const double sum326 = (rule70 ? -0.046606325022758494 : 0.0007626517921881814);
   const double sum327 = (sum323 + sum326);
   const bool rule328 = (rule319 && rule160);
   const bool rule329 = (rule319 && rule259);
   const double sum330 = (rule315 ? sum314 : sum316);
   const bool rule331 = (rule315 || rule318);
   const double sum334 = (rule315 ? 0.029366655694108953 : 0.018484719091107105);
   const double sum335 = (sum330 + sum334);
   const double sum338 = (rule315 ? 0.02837887354078752 : 0.01779956954317076);
   const double sum339 = (sum335 + sum338);
   const bool rule340 = (rule331 && rule259);
   const bool rule341 = (rule331 && rule160);
   const double sum342 = (rule328 ? sum327 : sum339);
   const bool rule343 = (rule328 || rule341);
   const double sum344 = (rule329 ? sum327 : sum339);
   const bool rule345 = (rule329 || rule340);
   const bool rule346 = (rule345 && rule278);
   const bool rule347 = (rule345 && rule280);
   const double sum350 = (rule284 ? 0.004065882327915533 : -0.041994540333440904);
   const double sum351 = (rule343 ? sum342 : sum344);
   const bool rule352 = (rule343 || rule346);
   const double sum355 = (rule343 ? 0.030254798082150487 : 0.017558297358770465);
   const double sum356 = (rule347 ? sum350 : sum355);
   const double sum357 = (rule347 ? sum344 : sum351);
   const bool rule358 = (rule347 || rule352);
   const bool rule360 = (0.14929835 < features[14]);
   const bool rule361 = (rule358 && rule360);
   const bool rule362 = (!rule360);
   const bool rule363 = (rule358 && rule362);
   const bool rule365 = (features[16] <= 0.69460723);
   const bool rule366 = (rule361 && rule365);
   const bool rule367 = (!rule365);
   const bool rule368 = (rule361 && rule367);
   const double sum371 = (rule173 ? 0.025405030547844216 : -0.024047685071211123);
   const bool rule372 = (rule363 || rule366);
   const double sum375 = (rule363 ? -0.023688696203796305 : 0.03862029481612488);
   const double sum376 = (rule368 ? sum371 : sum375);
   const bool rule377 = (rule368 || rule372);
   const double sum378 = (sum357 + sum356);
   const double sum379 = (sum378 + sum376);
   const bool rule380 = (rule24 && rule308);
   const bool rule381 = (rule377 && rule380);
   const bool rule382 = (!rule380);
   const bool rule383 = (rule377 && rule382);
   const double sum386 = (rule306 ? 0.02779768331582995 : 0.017111457527495714);
   const double sum387 = (sum379 + sum386);
   const bool rule388 = (features[14] <= 0.14929835);
   const bool rule389 = (rule383 && rule388);
   const bool rule390 = (!rule388);
   const bool rule391 = (rule383 && rule390);
   const double sum394 = (rule189 ? 0.002563510915739189 : -0.04310575487636781);
   const double sum395 = (sum379 + sum394);
   const bool rule396 = (rule381 && rule360);
   const bool rule397 = (rule381 && rule362);
   const double sum398 = (rule389 ? sum387 : sum395);
   const bool rule399 = (rule389 || rule397);
   const double sum400 = (rule391 ? sum387 : sum395);
   const bool rule401 = (rule391 || rule396);
   const bool rule402 = (rule401 && rule365);
   const bool rule403 = (rule401 && rule367);
   const double sum406 = (rule173 ? 0.02464959645836212 : -0.022528791294214992);
   const double sum407 = (rule399 ? sum398 : sum400);
   const bool rule408 = (rule399 || rule402);
   const double sum411 = (rule399 ? -0.02311804527423213 : 0.03765000362862428);
   const double sum412 = (rule403 ? sum400 : sum407);
   const double sum413 = (rule403 ? sum406 : sum411);
   const bool rule414 = (rule403 || rule408);
   const bool rule415 = (rule414 && rule180);
   const bool rule416 = (rule414 && rule237);
   const bool rule418 = (rule416 && rule206);
   const bool rule419 = (rule416 && rule161);
   const double sum423 = (rule42 ? -0.12483945301005399 : -1.746577679641632);
   const double sum424 = (rule204 ? -0.03480083935289154 : sum423);
   const double sum427 = (rule42 ? 0.029434954248496743 : -0.006379103038287083);
   const double sum428 = (rule204 ? 0.0 : sum427);
   const double sum429 = (rule204 ? sum424 : sum428);
   const double sum430 = (rule419 ? 0.024535767449025008 : sum429);
   const bool rule431 = (rule419 || rule418);
   const double sum432 = (sum430 + sum412);
   const double sum433 = (sum432 + sum413);
   const double sum435 = (sum433 + 0.027391291685323917);
   const bool rule437 = (rule415 && rule24);
   const bool rule438 = (rule415 && rule26);
   const double sum442 = (rule70 ? -0.04385592109557801 : 0.0018016865506618627);
   const double sum443 = (rule438 ? 0.016246802439772817 : sum442);
   const bool rule444 = (rule438 || rule437);
   const bool rule445 = (rule444 && rule206);
   const bool rule446 = (rule444 && rule161);
   const double sum447 = (rule204 ? -0.03480083935289154 : 0.0);
   const double sum448 = (rule204 ? -0.12483945301005399 : 0.029434954248496743);
   const double sum449 = (rule204 ? -1.746577679641632 : -0.006379103038287083);
   const double sum450 = (rule438 ? sum448 : sum449);
   const double sum451 = (rule204 ? sum447 : sum450);
   const double sum452 = (rule446 ? 0.024535767449025008 : sum451);
   const bool rule453 = (rule446 || rule445);
   const double sum454 = (sum452 + sum412);
   const double sum455 = (sum454 + sum413);
   const double sum456 = (sum455 + sum443);
   const bool rule458 = (features[16] <= 2.04992366);
   const bool rule459 = (rule453 && rule458);
   const bool rule460 = (!rule458);
   const bool rule461 = (rule453 && rule460);
   const bool rule463 = (1.26674825 < features[16]);
   const double sum466 = (rule463 ? -0.050796072950532206 : 0.009522716907307077);
   const double sum467 = (rule461 ? 0.02089335306706178 : sum466);
   const double sum468 = (rule431 ? 0.026678000358315232 : sum467);
   const double sum469 = (rule431 ? sum435 : sum456);
   const bool rule470 = (rule431 || rule461);
   const bool rule471 = (rule470 || rule459);
   const bool rule472 = (rule471 && rule360);
   const bool rule473 = (rule471 && rule362);
   const bool rule474 = (rule472 && rule365);
   const bool rule475 = (rule472 && rule367);
   const double sum478 = (rule173 ? 0.022974482938989096 : -0.020428240579364078);
   const bool rule479 = (rule473 || rule474);
   const double sum482 = (rule473 ? -0.02174550474594118 : 0.03629271491058025);
   const double sum483 = (rule475 ? sum478 : sum482);
   const bool rule484 = (rule475 || rule479);
   const double sum485 = (sum469 + sum468);
   const double sum486 = (sum485 + sum483);
   const bool rule487 = (rule484 && rule180);
   const bool rule488 = (rule484 && rule237);
   const double sum490 = (sum486 + 0.02628190786133515);
   const bool rule492 = (0.488946735 < features[12]);
   const double sum496 = (rule492 ? -0.09323110336479873 : 0.02331542165028665);
   const double sum497 = (rule173 ? 0.01939961689161869 : sum496);
   const double sum500 = (rule492 ? -0.04459315860170571 : 0.011151903943239382);
   const double sum501 = (rule173 ? 0.0 : sum500);
   const double sum502 = (rule173 ? sum497 : sum501);
   const double sum503 = (sum486 + sum502);
   const bool rule505 = (rule487 && rule24);
   const bool rule506 = (rule487 && rule26);
   const double sum509 = (rule70 ? -0.040820554811961125 : 0.0033927075382974045);
   const double sum510 = (rule488 ? sum490 : sum503);
   const double sum511 = (rule506 ? 0.01459223814145986 : sum509);
   const double sum512 = (rule488 ? 0.025392948357094755 : sum511);
   const bool rule513 = (rule488 || rule506);
   const bool rule514 = (rule513 || rule505);
   const bool rule515 = (rule514 && rule360);
   const bool rule516 = (rule514 && rule362);
   const bool rule517 = (rule515 && rule365);
   const bool rule518 = (rule515 && rule367);
   const double sum521 = (rule173 ? 0.02178591053995347 : -0.018324219317565903);
   const bool rule522 = (rule516 || rule517);
   const double sum525 = (rule516 ? -0.021387416894075743 : 0.03508470327546884);
   const double sum526 = (rule518 ? sum521 : sum525);
   const bool rule527 = (rule518 || rule522);
   const double sum530 = (rule180 ? 0.018303495153503695 : 0.02502442758322851);
   const bool rule531 = (rule180 && rule458);
   const bool rule532 = (rule527 && rule531);
   const bool rule533 = (!rule531);
   const bool rule534 = (rule527 && rule533);
   const double sum537 = (rule463 ? -0.04394000522045359 : 0.008224016219386156);
   const double sum538 = (rule534 ? sum530 : sum537);
   const bool rule539 = (rule534 || rule532);
   const bool rule540 = (rule539 && rule360);
   const bool rule541 = (rule539 && rule362);
   const bool rule543 = (features[17] <= 0.297237515);
   const bool rule544 = (rule540 && rule543);
   const bool rule545 = (!rule543);
   const bool rule546 = (rule540 && rule545);
   const double sum549 = (rule463 ? -0.005209550797889191 : 0.05467965434204002);
   const bool rule550 = (rule541 || rule544);
   const double sum553 = (rule541 ? -0.020554304792668274 : -0.011443555062425505);
   const double sum554 = (rule546 ? sum549 : sum553);
   const bool rule555 = (rule546 || rule550);
   const bool rule558 = (features[4] <= 0.03775515);
   const bool rule561 = (features[4] <= 0.030806965);
   const double sum562 = (rule558 ? 0.04024695886253702 : -0.01793960437764734);
   const bool rule563 = (rule558 && rule561);
   const bool rule564 = (rule555 && rule563);
   const bool rule565 = (!rule563);
   const bool rule566 = (rule555 && rule565);
   const bool rule568 = (0.5624021699999999 < features[3]);
   const double sum571 = (rule568 ? -0.02355277489724059 : 0.01210751586370582);
   const double sum572 = (rule566 ? sum562 : sum571);
   const bool rule573 = (rule566 || rule564);
   const bool rule575 = (1.07925892 < features[19]);
   const bool rule576 = (rule573 && rule360);
   const bool rule577 = (rule573 && rule362);
   const bool rule578 = (rule576 && rule365);
   const bool rule579 = (rule576 && rule367);
   const double sum582 = (rule173 ? 0.0205571178318081 : -0.016446517723411824);
   const bool rule583 = (rule577 || rule578);
   const double sum586 = (rule577 ? -0.019902978279757094 : 0.033161306660575755);
   const double sum587 = (rule579 ? sum582 : sum586);
   const bool rule588 = (rule579 || rule583);
   const bool rule592 = (features[19] <= 3.411138775);
   const double sum593 = (rule180 ? 0.019021544362496125 : 0.023975774430227314);
   const bool rule594 = (rule180 && rule592);
   const bool rule595 = (rule588 && rule594);
   const bool rule596 = (!rule594);
   const bool rule597 = (rule588 && rule596);
   const bool rule599 = (0.22708563999999998 < features[14]);
   const double sum602 = (rule599 ? 0.0036901443153924927 : -0.02401404059759981);
   const double sum603 = (rule597 ? sum593 : sum602);
   const bool rule604 = (rule597 || rule595);
   const double sum607 = (rule558 ? 0.039281057895563055 : -0.01748734579849741);
   const bool rule608 = (rule604 && rule563);
   const bool rule609 = (rule604 && rule565);
   const double sum612 = (rule568 ? -0.02213882837369169 : 0.01197756911220391);
   const double sum613 = (rule609 ? sum607 : sum612);
   const bool rule614 = (rule609 || rule608);
   const bool rule615 = (rule614 && rule360);
   const bool rule616 = (rule614 && rule362);
   const bool rule617 = (rule615 && rule365);
   const bool rule618 = (rule615 && rule367);
   const double sum621 = (rule173 ? 0.019774897863201427 : -0.01574672479020138);
   const bool rule622 = (rule616 || rule617);
   const double sum625 = (rule616 ? -0.01893952225573114 : 0.03250486894743759);
   const double sum626 = (rule618 ? sum621 : sum625);
   const bool rule627 = (rule618 || rule622);
   const bool rule628 = (rule627 && rule380);
   const bool rule629 = (rule627 && rule382);
   const double sum632 = (rule306 ? 0.023435608994564358 : 0.012999761913845515);
   const double sum635 = (rule70 ? -0.037085748332259555 : 0.00444322312913999);
   const double sum636 = (rule629 ? sum632 : sum635);
   const bool rule637 = (rule629 || rule628);
   const bool rule640 = (features[13] <= 0.19458113);
   const bool rule641 = (rule637 && rule640);
   const bool rule642 = (!rule640);
   const bool rule643 = (rule637 && rule642);
   const bool rule644 = (0.297237515 < features[17]);
   const bool rule646 = (0.068350805 < features[13]);
   const bool rule647 = (rule643 ? rule644 : rule646);
   const bool rule648 = (rule643 || rule641);
   const double sum651 = (rule558 ? 0.03788998553639986 : -0.017011917670177425);
   const bool rule652 = (rule648 && rule563);
   const bool rule653 = (rule648 && rule565);
   const double sum656 = (rule568 ? -0.020614667416407655 : 0.011945588672686976);
   const double sum657 = (rule653 ? sum651 : sum656);
   const bool rule658 = (rule653 || rule652);
   const double sum660 = (rule575 ? 0.013822525484473408 : 0.0);
   const double sum662 = (rule575 ? -0.021149821701997237 : 0.0);
   const double sum663 = (rule42 ? sum660 : sum662);
   const double sum666 = (rule575 ? 0.027648925300892007 : 0.01955193843220891);
   const double sum668 = (rule575 ? -0.021169377643666994 : 0.01955193843220891);
   const double sum669 = (rule42 ? sum666 : sum668);
   const double sum670 = (rule575 ? sum663 : sum669);
   const double sum671 = (sum670 + sum510);
   const double sum672 = (sum671 + sum512);
   const double sum673 = (sum672 + sum526);
   const double sum674 = (sum673 + sum538);
   const double sum675 = (sum674 + sum554);
   const double sum676 = (sum675 + sum572);
   const double sum677 = (sum676 + sum587);
   const double sum678 = (sum677 + sum603);
   const double sum679 = (sum678 + sum613);
   const double sum680 = (sum679 + sum626);
   const double sum681 = (sum680 + sum636);
   const double sum684 = (rule647 ? 0.031017313040146734 : -0.010343958436531157);
   const double sum687 = (rule647 ? -0.028321619394418948 : 0.012875075097412127);
   const double sum688 = (rule643 ? sum684 : sum687);
   const double sum689 = (sum681 + sum688);
   const double sum690 = (sum689 + sum657);
   const bool rule691 = (features[19] <= 1.07925892);
   const bool rule692 = (rule658 && rule691);
   const bool rule693 = (!rule691);
   const bool rule694 = (rule658 && rule693);
   const bool rule696 = (0.43514698500000004 < features[17]);
   const double sum699 = (rule696 ? -0.022923381885415567 : 0.00805505079641052);
   const double sum700 = (sum690 + sum699);
   const bool rule701 = (rule694 && rule388);
   const bool rule702 = (rule694 && rule390);
   const double sum704 = (sum690 + 0.018332987810718886);
   const bool rule705 = (rule692 && rule360);
   const bool rule706 = (rule692 && rule362);
   const double sum707 = (rule701 ? sum700 : sum704);
   const bool rule708 = (rule701 || rule706);
   const double sum709 = (rule702 ? sum700 : sum704);
   const bool rule710 = (rule702 || rule705);
   const bool rule711 = (rule710 && rule543);
   const bool rule712 = (rule710 && rule545);
   const double sum715 = (rule463 ? -0.005297707604123876 : 0.052738672965353964);
   const double sum716 = (sum709 + sum715);
   const bool rule717 = (rule712 && rule558);
   const bool rule718 = (!rule558);
   const bool rule719 = (rule712 && rule718);
   const double sum720 = (rule708 ? sum707 : sum709);
   const bool rule721 = (rule708 || rule711);
   const double sum724 = (rule708 ? -0.01815407469688137 : -0.01050301673382705);
   const double sum725 = (sum720 + sum724);
   const bool rule726 = (0.03775515 < features[4]);
   const bool rule727 = (rule721 && rule726);
   const bool rule728 = (!rule726);
   const bool rule729 = (rule721 && rule728);
   const double sum730 = (rule717 ? sum716 : sum725);
   const bool rule731 = (rule717 || rule729);
   const bool rule732 = (rule731 && rule561);
   const bool rule733 = (!rule561);
   const bool rule734 = (rule731 && rule733);
   const double sum736 = (sum730 + 0.036901465510486134);
   const bool rule737 = (0.19458113 < features[13]);
   const bool rule738 = (rule734 && rule737);
   const bool rule739 = (!rule737);
   const bool rule740 = (rule734 && rule739);
   const double sum743 = (rule568 ? -0.019660160379624758 : 0.011289375571742599);
   const double sum744 = (sum730 + sum743);
   const double sum745 = (rule719 ? sum716 : sum725);
   const bool rule746 = (rule719 || rule727);
   const double sum748 = (sum745 + -0.016008218865865294);
   const double sum749 = (rule732 ? sum744 : sum748);
   const bool rule750 = (rule732 || rule746);
   const bool rule751 = (rule750 && rule640);
   const bool rule752 = (rule750 && rule642);
   const double sum753 = (rule738 ? sum736 : sum749);
   const bool rule754 = (rule738 || rule752);
   const double sum755 = (rule740 ? sum736 : sum749);
   const bool rule756 = (rule740 || rule751);
   const bool rule758 = (0.08283261 < features[13]);
   const bool rule759 = (rule754 ? rule644 : rule758);
   const double sum760 = (rule754 ? sum753 : sum755);
   const bool rule761 = (rule754 || rule756);
   const bool rule764 = (features[3] <= 0.58437327);
   const bool rule767 = (features[14] <= 0.229790265);
   const double sum768 = (rule764 ? 0.024536990167599596 : 0.01956136266693866);
   const bool rule769 = (rule764 && rule767);
   const bool rule770 = (rule761 && rule769);
   const bool rule771 = (!rule769);
   const bool rule772 = (rule761 && rule771);
   const bool rule774 = (0.5363396149999999 < features[12]);
   const double sum777 = (rule774 ? -0.03482861411347793 : -0.004992067142837484);
   const double sum778 = (rule772 ? sum768 : sum777);
   const bool rule779 = (rule772 || rule770);
   const bool rule780 = (rule779 && rule640);
   const bool rule781 = (rule779 && rule642);
   const bool rule783 = (0.008751495000000001 < features[6]);
   const bool rule784 = (rule781 ? rule644 : rule783);
   const bool rule785 = (rule781 || rule780);
   const bool rule788 = (features[4] <= 0.03666179);
   const double sum790 = (rule788 ? 0.03920269125303189 : -0.014626903677988605);
   const bool rule791 = (rule788 && rule561);
   const bool rule792 = (rule785 && rule791);
   const bool rule793 = (!rule791);
   const bool rule794 = (rule785 && rule793);
   const double sum797 = (rule568 ? -0.018901860002748586 : 0.011463132742355737);
   const double sum798 = (rule794 ? sum790 : sum797);
   const bool rule799 = (rule794 || rule792);
   const double sum802 = (rule764 ? 0.023828355961549048 : 0.018895992690814);
   const bool rule803 = (rule799 && rule769);
   const bool rule804 = (rule799 && rule771);
   const bool rule807 = (0.027075635 < features[1]);
   const double sum810 = (rule807 ? -0.0032470614467385163 : -0.030760464103282023);
   const double sum811 = (rule804 ? sum802 : sum810);
   const bool rule812 = (rule804 || rule803);
   const double sum815 = (rule180 ? 0.019267586458202268 : 0.021387896427592187);
   const bool rule816 = (rule812 && rule594);
   const bool rule817 = (rule812 && rule596);
   const double sum820 = (rule70 ? -0.02554309846840588 : 0.0010217539704801906);
   const double sum821 = (rule817 ? sum815 : sum820);
   const bool rule822 = (rule817 || rule816);
   const double sum825 = (features[21] - features[20]);
   const double sum826 = MathAbs(sum825);
   const double sum828 = (sum826 / features[22]);
   const double sum831 = (rule558 ? 0.034642634025501155 : -0.014895005891983813);
   const bool rule832 = (rule822 && rule563);
   const bool rule833 = (rule822 && rule565);
   const bool rule835 = (0.47999999999996135 < sum828);
   const double sum838 = (rule835 ? -0.018172641658361438 : 0.011443401289595298);
   const double sum839 = (rule833 ? sum831 : sum838);
   const bool rule840 = (rule833 || rule832);
   const double sum842 = (rule575 ? 0.013157435732791363 : 0.0);
   const double sum844 = (rule575 ? -0.018927818763908803 : 0.0);
   const double sum845 = (rule42 ? sum842 : sum844);
   const double sum848 = (rule575 ? 0.026366404257597283 : 0.017691646683296963);
   const double sum850 = (rule575 ? -0.019034660417541534 : 0.017691646683296963);
   const double sum851 = (rule42 ? sum848 : sum850);
   const double sum852 = (rule575 ? sum845 : sum851);
   const double sum853 = (sum852 + sum760);
   const double sum856 = (rule759 ? 0.029613061465114235 : -0.009549442447672411);
   const double sum859 = (rule759 ? -0.029125413439712644 : 0.009134638212956705);
   const double sum860 = (rule754 ? sum856 : sum859);
   const double sum861 = (sum853 + sum860);
   const double sum862 = (sum861 + sum778);
   const double sum865 = (rule784 ? 0.028626258161324764 : -0.008854769668203451);
   const double sum868 = (rule784 ? 0.011034993814723755 : -0.02638173060210526);
   const double sum869 = (rule781 ? sum865 : sum868);
   const double sum870 = (sum862 + sum869);
   const double sum871 = (sum870 + sum798);
   const double sum872 = (sum871 + sum811);
   const double sum873 = (sum872 + sum821);
   const double sum874 = (sum873 + sum839);
   const bool rule875 = (rule840 && rule297);
   const bool rule876 = (rule840 && rule299);
   const double sum879 = (rule173 ? 0.018125159434791798 : -0.020560468850060507);
   const double sum880 = (sum874 + sum879);
   const bool rule881 = (rule876 && rule737);
   const bool rule882 = (rule876 && rule739);
   const double sum884 = (sum874 + 0.015128330739227267);
   const bool rule885 = (rule875 && rule640);
   const bool rule886 = (rule875 && rule642);
   const double sum887 = (rule881 ? sum880 : sum884);
   const bool rule888 = (rule881 || rule886);
   const bool rule891 = (1.27066326 < features[15]);
   const double sum892 = (rule882 ? sum880 : sum884);
   const bool rule893 = (rule882 || rule885);
   const bool rule894 = (rule888 ? rule891 : rule783);
   const double sum895 = (rule888 ? sum887 : sum892);
   const bool rule896 = (rule888 || rule893);
   const bool rule897 = (rule896 && rule691);
   const bool rule898 = (rule896 && rule693);
   const bool rule899 = (3.411138775 < features[19]);
   const bool rule900 = (rule898 && rule899);
   const bool rule901 = (!rule899);
   const bool rule902 = (rule898 && rule901);
   const bool rule905 = (-0.56174489 < features[11]);
   const double sum908 = (rule905 ? -0.026664832174322934 : -0.0031240133190497277);
   const bool rule909 = (rule900 || rule897);
   const double sum912 = (rule900 ? 0.01840072665459533 : 0.017375770781110685);
   const double sum913 = (rule902 ? sum908 : sum912);
   const bool rule914 = (rule902 || rule909);
   const double sum917 = (rule788 ? 0.03739970590965407 : -0.013905761407611732);
   const bool rule918 = (rule914 && rule791);
   const bool rule919 = (rule914 && rule793);
   const double sum922 = (rule568 ? -0.01780017177612513 : 0.011879562511527232);
   const double sum923 = (rule919 ? sum917 : sum922);
   const bool rule924 = (rule919 || rule918);
   const bool rule925 = (rule924 && rule640);
   const bool rule926 = (rule924 && rule642);
   const bool rule927 = (rule926 ? rule644 : rule758);
   const bool rule928 = (rule926 || rule925);
   const bool rule930 = (rule928 && rule575);
   const bool rule931 = (!rule575);
   const bool rule932 = (rule928 && rule931);
   const double sum935 = (rule696 ? -0.02102851085472808 : 0.008151682087290562);
   const double sum936 = (rule932 ? 0.0166172482289083 : sum935);
   const bool rule937 = (rule932 || rule930);
   const bool rule939 = (rule937 && rule492);
   const bool rule940 = (!rule492);
   const bool rule941 = (rule937 && rule940);
   const double sum944 = (rule173 ? 0.01706814957376348 : -0.0194186214060257);
   const double sum945 = (rule941 ? 0.014507054765422215 : sum944);
   const bool rule946 = (rule941 || rule939);
   const bool rule950 = (sum828 <= 0.5600000000000023);
   const double sum951 = (rule764 ? 0.023615032754250906 : 0.017913592229945204);
   const bool rule952 = (rule764 && rule950);
   const bool rule953 = (rule946 && rule952);
   const bool rule954 = (!rule952);
   const bool rule955 = (rule946 && rule954);
   const bool rule957 = (1.52037877 < features[19]);
   const double sum960 = (rule957 ? -0.03197216675239338 : 0.00180909167586638);
   const double sum961 = (rule955 ? sum951 : sum960);
   const bool rule962 = (rule955 || rule953);
   const double sum965 = (rule894 ? -0.005252268278443397 : 0.03128122151994585);
   const double sum968 = (rule894 ? 0.010088982316958607 : -0.024772297744223532);
   const double sum969 = (rule888 ? sum965 : sum968);
   const double sum970 = (sum895 + sum969);
   const double sum971 = (sum970 + sum913);
   const double sum972 = (sum971 + sum923);
   const double sum975 = (rule927 ? 0.027228984843253173 : -0.008275487182147486);
   const double sum978 = (rule927 ? -0.025789156041905292 : 0.008078873302685892);
   const double sum979 = (rule926 ? sum975 : sum978);
   const double sum980 = (sum972 + sum979);
   const double sum981 = (sum980 + sum936);
   const double sum982 = (sum981 + sum945);
   const double sum983 = (sum982 + sum961);
   const bool rule984 = (rule962 && rule297);
   const bool rule985 = (rule962 && rule299);
   const double sum988 = (rule173 ? 0.016227344998553755 : -0.01845029811566516);
   const double sum989 = (sum983 + sum988);
   const bool rule990 = (rule985 && rule306);
   const bool rule991 = (rule985 && rule308);
   const double sum993 = (sum983 + 0.014088183718319078);
   const bool rule994 = (rule984 && rule180);
   const bool rule995 = (rule984 && rule237);
   const double sum996 = (rule990 ? sum989 : sum993);
   const bool rule997 = (rule990 || rule995);
   const double sum998 = (rule991 ? sum989 : sum993);
   const bool rule999 = (rule991 || rule994);
   const bool rule1000 = (rule999 && rule899);
   const bool rule1001 = (rule999 && rule901);
   const double sum1004 = (rule70 ? -0.02450947637628667 : 0.001807910158458096);
   const double sum1005 = (sum998 + sum1004);
   const bool rule1006 = (rule1001 && rule737);
   const bool rule1007 = (rule1001 && rule739);
   const double sum1008 = (rule997 ? sum996 : sum998);
   const bool rule1009 = (rule997 || rule1000);
   const double sum1012 = (rule997 ? 0.020286908077147628 : 0.018146962076158537);
   const double sum1013 = (sum1008 + sum1012);
   const bool rule1014 = (rule1009 && rule640);
   const bool rule1015 = (rule1009 && rule642);
   const double sum1016 = (rule1006 ? sum1005 : sum1013);
   const bool rule1017 = (rule1006 || rule1015);
   const double sum1020 = (rule644 ? 0.02653358414745809 : -0.007760075379627674);
   const double sum1021 = (sum1016 + sum1020);
   const bool rule1022 = (rule1017 && rule388);
   const bool rule1023 = (rule1017 && rule390);
   const double sum1024 = (rule1007 ? sum1005 : sum1013);
   const bool rule1025 = (rule1007 || rule1014);
   const bool rule1027 = (1.6628669500000002 < features[19]);
   const double sum1030 = (rule1027 ? -0.027434931377224376 : 0.00566061981139629);
   const double sum1031 = (sum1024 + sum1030);
   const bool rule1032 = (rule1025 && rule360);
   const bool rule1033 = (rule1025 && rule362);
   const double sum1034 = (rule1022 ? sum1021 : sum1031);
   const bool rule1035 = (rule1022 || rule1033);
   const double sum1036 = (rule1023 ? sum1021 : sum1031);
   const bool rule1037 = (rule1023 || rule1032);
   const bool rule1038 = (rule1037 && rule365);
   const bool rule1039 = (rule1037 && rule367);
   const double sum1042 = (rule173 ? 0.015890570989846902 : -0.013679602515552811);
   const double sum1043 = (sum1036 + sum1042);
   const bool rule1044 = (0.03666179 < features[4]);
   const bool rule1045 = (rule1039 && rule1044);
   const bool rule1046 = (!rule1044);
   const bool rule1047 = (rule1039 && rule1046);
   const double sum1048 = (rule1035 ? sum1034 : sum1036);
   const bool rule1049 = (rule1035 || rule1038);
   const double sum1052 = (rule1035 ? -0.015248631621019955 : 0.02994897581647009);
   const double sum1053 = (sum1048 + sum1052);
   const bool rule1054 = (rule1049 && rule788);
   const bool rule1055 = (!rule788);
   const bool rule1056 = (rule1049 && rule1055);
   const double sum1057 = (rule1045 ? sum1043 : sum1053);
   const bool rule1058 = (rule1045 || rule1056);
   const double sum1060 = (sum1057 + -0.013040970991897646);
   const bool rule1061 = (0.58437327 < features[3]);
   const bool rule1062 = (rule1058 && rule1061);
   const bool rule1063 = (!rule1061);
   const bool rule1064 = (rule1058 && rule1063);
   const double sum1065 = (rule1047 ? sum1043 : sum1053);
   const bool rule1066 = (rule1047 || rule1054);
   const double sum1069 = (rule70 ? -0.0102924702660354 : 0.02562020867103153);
   const double sum1070 = (sum1065 + sum1069);
   const bool rule1071 = (rule1066 && rule764);
   const bool rule1072 = (!rule764);
   const bool rule1073 = (rule1066 && rule1072);
   const double sum1074 = (rule1062 ? sum1060 : sum1070);
   const bool rule1075 = (rule1062 || rule1073);
   const double sum1077 = (sum1074 + 0.017134239042349467);
   const double sum1078 = (rule1064 ? sum1060 : sum1070);
   const bool rule1079 = (rule1064 || rule1071);
   const bool rule1080 = (rule1079 && rule767);
   const bool rule1081 = (!rule767);
   const bool rule1082 = (rule1079 && rule1081);
   const double sum1084 = (sum1078 + 0.023173670961354545);
   const bool rule1086 = (2.25848639 < features[19]);
   const double sum1089 = (rule1086 ? 0.0010910157891292499 : -0.026718142837699427);
   const double sum1090 = (sum1078 + sum1089);
   const double sum1091 = (rule1082 ? sum1084 : sum1090);
   const double sum1092 = (rule1075 ? sum1077 : sum1091);
   const bool rule1093 = (rule1075 || rule1082);
   const bool rule1094 = (rule1093 || rule1080);
   const double sum1097 = (rule180 ? 0.018105338278332776 : 0.019648458909178698);
   const bool rule1098 = (rule1094 && rule594);
   const bool rule1099 = (rule1094 && rule596);
   const bool rule1101 = (1.4789921050000001 < features[16]);
   const double sum1104 = (rule1101 ? -0.025522157082238917 : 0.00016667187307994576);
   const double sum1105 = (rule1099 ? sum1097 : sum1104);
   const bool rule1106 = (rule1099 || rule1098);
   const double sum1109 = (rule558 ? 0.03266088760580762 : -0.013235327870108567);
   const bool rule1110 = (rule1106 && rule563);
   const bool rule1111 = (rule1106 && rule565);
   const double sum1114 = (rule568 ? -0.01759891089486906 : 0.011656565190698923);
   const double sum1115 = (rule1111 ? sum1109 : sum1114);
   const bool rule1116 = (rule1111 || rule1110);
   const bool rule1117 = (rule1116 && rule640);
   const bool rule1118 = (rule1116 && rule642);
   const bool rule1119 = (rule1118 ? rule891 : rule783);
   const bool rule1120 = (rule1118 || rule1117);
   const double sum1123 = (rule575 ? 0.017689504352616958 : 0.01574449998223347);
   const bool rule1124 = (rule575 && rule592);
   const bool rule1125 = (rule1120 && rule1124);
   const bool rule1126 = (!rule1124);
   const bool rule1127 = (rule1120 && rule1126);
   const double sum1130 = (rule1101 ? -0.026689533766553433 : -0.004005036331499084);
   const double sum1131 = (rule1127 ? sum1123 : sum1130);
   const bool rule1132 = (rule1127 || rule1125);
   const double sum1135 = (rule764 ? 0.022970717792375934 : 0.016764163349521324);
   const bool rule1136 = (rule1132 && rule952);
   const bool rule1137 = (rule1132 && rule954);
   const bool rule1140 = (0.5391696850000001 < features[2]);
   const double sum1143 = (rule1140 ? -0.03357896142504018 : -0.00026177784592236236);
   const double sum1144 = (rule1137 ? sum1135 : sum1143);
   const bool rule1145 = (rule1137 || rule1136);
   const bool rule1146 = (rule1145 && rule640);
   const bool rule1147 = (rule1145 && rule642);
   const bool rule1149 = (1.2634277950000001 < features[15]);
   const bool rule1150 = (rule1147 ? rule644 : rule1149);
   const bool rule1151 = (rule1147 || rule1146);
   const double sum1154 = (rule575 ? 0.017329460504273975 : 0.015410122836153381);
   const bool rule1155 = (rule1151 && rule1124);
   const bool rule1156 = (rule1151 && rule1126);
   const double sum1159 = (rule1101 ? -0.025911135181620026 : -0.0039913643268021685);
   const double sum1160 = (rule1156 ? sum1154 : sum1159);
   const bool rule1161 = (rule1156 || rule1155);
   const double sum1164 = (rule788 ? 0.035251206284595764 : -0.01242903516027805);
   const bool rule1165 = (rule1161 && rule791);
   const bool rule1166 = (rule1161 && rule793);
   const double sum1169 = (rule835 ? -0.01708677373841182 : 0.011492722465681303);
   const double sum1170 = (rule1166 ? sum1164 : sum1169);
   const bool rule1171 = (rule1166 || rule1165);
   const bool rule1172 = (rule1171 && rule640);
   const bool rule1173 = (rule1171 && rule642);
   const bool rule1174 = (rule1173 ? rule644 : rule1027);
   const bool rule1175 = (rule1173 || rule1172);
   const bool rule1176 = (rule1175 && rule360);
   const bool rule1177 = (rule1175 && rule362);
   const bool rule1178 = (rule1176 && rule365);
   const bool rule1179 = (rule1176 && rule367);
   const double sum1182 = (rule173 ? 0.015396712503680233 : -0.013515586271633434);
   const bool rule1183 = (rule1177 || rule1178);
   const double sum1186 = (rule1177 ? -0.013976679248635358 : 0.02875116127989152);
   const double sum1187 = (rule1179 ? sum1182 : sum1186);
   const bool rule1188 = (rule1179 || rule1183);
   const double sum1189 = (sum1092 + sum1105);
   const double sum1190 = (sum1189 + sum1115);
   const double sum1193 = (rule1119 ? -0.005036681342609019 : 0.029278983109463835);
   const double sum1196 = (rule1119 ? 0.009850475600330238 : -0.02287476642102118);
   const double sum1197 = (rule1118 ? sum1193 : sum1196);
   const double sum1198 = (sum1190 + sum1197);
   const double sum1199 = (sum1198 + sum1131);
   const double sum1200 = (sum1199 + sum1144);
   const double sum1203 = (rule1150 ? 0.02592384073944226 : -0.008148211109667194);
   const double sum1206 = (rule1150 ? 0.00695240242282255 : -0.024868890376835755);
   const double sum1207 = (rule1147 ? sum1203 : sum1206);
   const double sum1208 = (sum1200 + sum1207);
   const double sum1209 = (sum1208 + sum1160);
   const double sum1210 = (sum1209 + sum1170);
   const double sum1213 = (rule1174 ? 0.024961952783598917 : -0.00735917554773241);
   const double sum1216 = (rule1174 ? -0.025787133104664857 : 0.005918517782213066);
   const double sum1217 = (rule1173 ? sum1213 : sum1216);
   const double sum1218 = (sum1210 + sum1217);
   const double sum1219 = (sum1218 + sum1187);
   const bool rule1221 = (features[13] <= 0.252784695);
   const bool rule1222 = (rule1188 && rule1221);
   const bool rule1223 = (!rule1221);
   const bool rule1224 = (rule1188 && rule1223);
   const double sum1226 = (sum1219 + 0.012259421810159807);
   const bool rule1227 = (rule1224 && rule306);
   const bool rule1228 = (rule1224 && rule308);
   const bool rule1230 = (0.9204077749999999 < features[17]);
   const double sum1233 = (rule1230 ? 0.00979902287646536 : -0.019520139729746446);
   const double sum1234 = (sum1219 + sum1233);
   const bool rule1235 = (rule1222 && rule180);
   const bool rule1236 = (rule1222 && rule237);
   const double sum1237 = (rule1227 ? sum1226 : sum1234);
   const bool rule1238 = (rule1227 || rule1236);
   const double sum1239 = (rule1228 ? sum1226 : sum1234);
   const bool rule1240 = (rule1228 || rule1235);
   const bool rule1241 = (rule1240 && rule899);
   const bool rule1242 = (rule1240 && rule901);
   const double sum1245 = (rule70 ? -0.022760317270456683 : 0.0020672658292356367);
   const double sum1246 = (sum1239 + sum1245);
   const double sum1247 = (rule1238 ? sum1237 : sum1239);
   const bool rule1248 = (rule1238 || rule1241);
   const double sum1251 = (rule1238 ? 0.018436835538183306 : 0.01759932023296549);
   const double sum1252 = (sum1247 + sum1251);
   const double sum1253 = (rule1242 ? sum1246 : sum1252);
   const bool rule1254 = (rule1242 || rule1248);
   const double sum1257 = (rule764 ? 0.02275352259630083 : 0.016186107704157803);
   const bool rule1258 = (rule1254 && rule952);
   const bool rule1259 = (rule1254 && rule954);
   const double sum1262 = (rule1140 ? -0.03241797494403251 : -0.0002741373421684463);
   const double sum1263 = (rule1259 ? sum1257 : sum1262);
   const bool rule1264 = (rule1259 || rule1258);
   const bool rule1266 = (rule1264 && rule492);
   const bool rule1267 = (rule1264 && rule940);
   const bool rule1270 = (2.1112225049999997 < features[18]);
   const double sum1273 = (rule1270 ? -0.023723484985350256 : 0.008126221541027078);
   const double sum1274 = (rule1267 ? 0.012517059263954073 : sum1273);
   const bool rule1275 = (rule1267 || rule1266);
   const double sum1278 = (rule180 ? 0.01710044655903224 : 0.017950296201340588);
   const bool rule1279 = (rule1275 && rule594);
   const bool rule1280 = (rule1275 && rule596);
   const double sum1283 = (rule1101 ? -0.02330928673093287 : 0.00016920090355366818);
   const double sum1284 = (rule1280 ? sum1278 : sum1283);
   const bool rule1285 = (rule1280 || rule1279);
   const bool rule1286 = (features[17] <= 0.9204077749999999);
   const bool rule1287 = (rule1285 && rule1286);
   const bool rule1288 = (!rule1286);
   const bool rule1289 = (rule1285 && rule1288);
   const double sum1291 = (rule1289 ? 1.401175855 : 2.6922515650000003);
   const bool rule1292 = (rule1289 || rule1287);
   const double sum1295 = (rule558 ? 0.030977307488769458 : -0.012361586888930333);
   const bool rule1296 = (rule1292 && rule563);
   const bool rule1297 = (rule1292 && rule565);
   const double sum1300 = (rule568 ? -0.016473989136552805 : 0.011207621387522704);
   const double sum1301 = (rule1297 ? sum1295 : sum1300);
   const bool rule1302 = (rule1297 || rule1296);
   const double sum1305 = (rule764 ? 0.022495706528242163 : 0.015991936914081746);
   const bool rule1306 = (rule1302 && rule952);
   const bool rule1307 = (rule1302 && rule954);
   const double sum1310 = (rule1140 ? -0.03133483425539734 : -0.000581670170036809);
   const double sum1311 = (rule1307 ? sum1305 : sum1310);
   const bool rule1312 = (rule1307 || rule1306);
   const bool rule1313 = (rule1312 && rule640);
   const bool rule1314 = (rule1312 && rule642);
   const bool rule1315 = (rule1314 ? rule891 : rule783);
   const bool rule1316 = (rule1314 || rule1313);
   const bool rule1318 = (0.47249999999996817 < sum828);
   const double sum1322 = (rule1318 ? -0.01289081465162578 : -0.02581778137931495);
   const double sum1323 = (rule1044 ? -0.011784507733813645 : sum1322);
   const double sum1326 = (rule1318 ? -0.008918993415673688 : 0.02581621524228433);
   const double sum1327 = (rule1044 ? 0.0 : sum1326);
   const double sum1328 = (rule1044 ? sum1323 : sum1327);
   const double sum1329 = (sum1328 + sum1253);
   const double sum1330 = (sum1329 + sum1263);
   const double sum1331 = (sum1330 + sum1274);
   const double sum1332 = (sum1331 + sum1284);
   const bool rule1333 = (sum1291 < features[19]);
   const double sum1336 = (rule1333 ? -0.004746437279720368 : 0.027902236418580306);
   const double sum1339 = (rule1333 ? 0.020303627665762682 : -0.02226343411894719);
   const double sum1340 = (rule1289 ? sum1336 : sum1339);
   const double sum1341 = (sum1332 + sum1340);
   const double sum1342 = (sum1341 + sum1301);
   const double sum1343 = (sum1342 + sum1311);
   const double sum1346 = (rule1315 ? -0.004560792393249766 : 0.027169554210847977);
   const double sum1349 = (rule1315 ? 0.009682262186350585 : -0.021362705200267867);
   const double sum1350 = (rule1314 ? sum1346 : sum1349);
   const double sum1351 = (sum1343 + sum1350);
   const bool rule1352 = (rule1316 && rule180);
   const bool rule1353 = (rule1316 && rule237);
   const bool rule1354 = (rule1352 && rule899);
   const bool rule1355 = (rule1352 && rule901);
   const double sum1358 = (rule70 ? -0.02108001839449493 : 0.0019165524906904628);
   const double sum1359 = (sum1351 + sum1358);
   const bool rule1360 = (rule1355 && rule1230);
   const bool rule1361 = (!rule1230);
   const bool rule1362 = (rule1355 && rule1361);
   const bool rule1363 = (rule1353 || rule1354);
   const double sum1366 = (rule1353 ? 0.017803064920056576 : 0.016380896713500136);
   const double sum1367 = (sum1351 + sum1366);
   const bool rule1368 = (rule1363 && rule1286);
   const bool rule1369 = (rule1363 && rule1288);
   const double sum1370 = (rule1360 ? sum1359 : sum1367);
   const bool rule1371 = (rule1360 || rule1369);
   const bool rule1374 = (0.5528401000000001 < features[0]);
   const double sum1375 = (rule1362 ? sum1359 : sum1367);
   const bool rule1376 = (rule1362 || rule1368);
   const bool rule1377 = (rule1371 ? rule1374 : rule42);
   const double sum1378 = (rule1371 ? sum1370 : sum1375);
   const bool rule1379 = (rule1371 || rule1376);
   const bool rule1380 = (rule1379 && rule1286);
   const bool rule1381 = (rule1379 && rule1288);
   const double sum1382 = (rule1381 ? 1.401175855 : 2.6922515650000003);
   const bool rule1383 = (rule1381 || rule1380);
   const bool rule1385 = (rule1383 && rule788);
   const bool rule1386 = (rule1383 && rule1055);
   const double sum1389 = (rule70 ? -0.00972166038373471 : 0.023597462073892482);
   const double sum1390 = (rule1386 ? -0.011165549131088337 : sum1389);
   const bool rule1391 = (rule1386 || rule1385);
   const bool rule1393 = (features[16] <= 0.24502697499999998);
   const double sum1398 = (rule737 ? 0.02342968759603536 : -0.07809447216095487);
   const double sum1399 = (rule278 ? 0.0193861063985421 : sum1398);
   const double sum1402 = (rule737 ? 0.022453095293712862 : -0.07418726848572847);
   const double sum1403 = (rule278 ? 0.01840927561914855 : sum1402);
   const double sum1404 = (rule278 ? sum1399 : sum1403);
   const double sum1405 = (rule1393 ? 0.01840927561914855 : sum1404);
   const double sum1409 = (rule737 ? 0.0228760721684007 : -0.07502548860600099);
   const double sum1410 = (rule278 ? 0.018555910516119677 : sum1409);
   const double sum1413 = (rule737 ? 0.00997270007195333 : -0.03555723485481823);
   const double sum1414 = (rule278 ? 0.0 : sum1413);
   const double sum1415 = (rule278 ? sum1410 : sum1414);
   const double sum1416 = (rule1393 ? 0.0 : sum1415);
   const double sum1417 = (rule1393 ? sum1405 : sum1416);
   const double sum1419 = (rule575 ? -0.017866326701903395 : 0.0);
   const double sum1421 = (rule575 ? 0.00738899937376052 : 0.0);
   const double sum1422 = (rule696 ? sum1419 : sum1421);
   const double sum1425 = (rule575 ? -0.03118753293109666 : 0.01447697938192538);
   const double sum1427 = (rule575 ? 1.994140088518449 : 0.01447697938192538);
   const double sum1428 = (rule696 ? sum1425 : sum1427);
   const double sum1429 = (rule575 ? sum1422 : sum1428);
   const double sum1430 = (sum1417 + sum1429);
   const double sum1434 = (rule737 ? 0.027081713020024153 : -0.03098678395107866);
   const double sum1435 = (rule278 ? 0.013538918402026746 : sum1434);
   const double sum1438 = (rule737 ? 0.015697542051875953 : -0.021701656905479486);
   const double sum1439 = (rule278 ? 0.0 : sum1438);
   const double sum1440 = (rule278 ? sum1435 : sum1439);
   const double sum1441 = (sum1430 + sum1440);
   const double sum1445 = (rule1318 ? -0.01195989897655546 : -0.025268074124297414);
   const double sum1446 = (rule1044 ? -0.01176892371093749 : sum1445);
   const double sum1449 = (rule1318 ? -0.00803457454207364 : 0.025205906304260096);
   const double sum1450 = (rule1044 ? 0.0 : sum1449);
   const double sum1451 = (rule1044 ? sum1446 : sum1450);
   const double sum1452 = (sum1441 + sum1451);
   const double sum1453 = (sum1452 + sum1378);
   const double sum1456 = (rule1377 ? 0.026855538708522832 : -0.004790247466616416);
   const double sum1459 = (rule1377 ? 0.01939943599461051 : -0.02135589196919671);
   const double sum1460 = (rule1371 ? sum1456 : sum1459);
   const double sum1461 = (sum1453 + sum1460);
   const bool rule1462 = (sum1382 < features[19]);
   const double sum1465 = (rule1462 ? -0.003744408365761717 : 0.02665457295344367);
   const double sum1468 = (rule1462 ? 0.018887406041976695 : -0.020730727266755202);
   const double sum1469 = (rule1381 ? sum1465 : sum1468);
   const double sum1470 = (sum1461 + sum1469);
   const double sum1471 = (sum1470 + sum1390);
   const bool rule1472 = (rule4 && rule308);
   const bool rule1473 = (rule1391 && rule1472);
   const bool rule1474 = (!rule1472);
   const bool rule1475 = (rule1391 && rule1474);
   const double sum1478 = (rule306 ? 0.017398322574547015 : -0.01934024122278473);
   const double sum1479 = (sum1471 + sum1478);
   const bool rule1480 = (rule1475 && rule1230);
   const bool rule1481 = (rule1475 && rule1361);
   const bool rule1483 = (0.029644225 < features[1]);
   const double sum1486 = (rule1483 ? 0.01907573896525467 : -0.017634497884627353);
   const double sum1487 = (sum1471 + sum1486);
   const bool rule1488 = (rule1473 && rule1286);
   const bool rule1489 = (rule1473 && rule1288);
   const double sum1490 = (rule1480 ? sum1479 : sum1487);
   const bool rule1491 = (rule1480 || rule1489);
   const double sum1492 = (rule1481 ? sum1479 : sum1487);
   const bool rule1493 = (rule1481 || rule1488);
   const bool rule1494 = (rule1491 ? rule1374 : rule42);
   const double sum1495 = (rule1491 ? sum1490 : sum1492);
   const bool rule1496 = (rule1491 || rule1493);
   const double sum1499 = (rule558 ? 0.029880738613727455 : -0.011566973867615163);
   const bool rule1500 = (rule1496 && rule563);
   const bool rule1501 = (rule1496 && rule565);
   const double sum1504 = (rule568 ? -0.015391541891638045 : 0.010301837172662445);
   const double sum1505 = (rule1501 ? sum1499 : sum1504);
   const bool rule1506 = (rule1501 || rule1500);
   const bool rule1507 = (rule1506 && rule180);
   const bool rule1508 = (rule1506 && rule237);
   const bool rule1509 = (rule1507 && rule365);
   const bool rule1510 = (rule1507 && rule367);
   const double sum1513 = (rule173 ? 0.01322557649257718 : -0.025037460208067897);
   const bool rule1514 = (rule1508 || rule1509);
   const double sum1517 = (rule1508 ? 0.017105533577757386 : 0.010904282677043388);
   const double sum1518 = (rule1510 ? sum1513 : sum1517);
   const bool rule1519 = (rule1510 || rule1514);
   const double sum1522 = (rule764 ? 0.022989994489546146 : 0.014950258687990658);
   const bool rule1523 = (rule1519 && rule952);
   const bool rule1524 = (rule1519 && rule954);
   const double sum1527 = (rule1140 ? -0.03062351398084171 : -0.0004074514916238931);
   const double sum1528 = (rule1524 ? sum1522 : sum1527);
   const bool rule1529 = (rule1524 || rule1523);
   const double sum1532 = (rule180 ? 0.01547609633168058 : 0.016873156571051245);
   const bool rule1533 = (rule1529 && rule594);
   const bool rule1534 = (rule1529 && rule596);
   const double sum1537 = (rule70 ? -0.020023056195442725 : 0.0024380240497547034);
   const double sum1538 = (rule1534 ? sum1532 : sum1537);
   const bool rule1539 = (rule1534 || rule1533);
   const bool rule1540 = (rule1539 && rule4);
   const bool rule1541 = (rule1539 && rule5);
   const bool rule1543 = (features[1] <= 0.029163375);
   const bool rule1544 = (rule1540 && rule1543);
   const bool rule1545 = (!rule1543);
   const bool rule1546 = (rule1540 && rule1545);
   const bool rule1548 = (0.039590255000000005 < features[1]);
   const double sum1551 = (rule1548 ? -0.003116421261741952 : 0.037558911994885535);
   const bool rule1552 = (rule1541 || rule1544);
   const double sum1555 = (rule1541 ? -0.011085284719672026 : -0.011206731208754199);
   const double sum1556 = (rule1546 ? sum1551 : sum1555);
   const bool rule1557 = (rule1546 || rule1552);
   const bool rule1558 = (rule1557 && rule1286);
   const bool rule1559 = (rule1557 && rule1288);
   const bool rule1560 = (1.401175855 < features[19]);
   const double sum1563 = (rule1560 ? -0.0030968839751236653 : 0.02586247143497619);
   const double sum1566 = (rule42 ? 0.018068126768250335 : -0.019648207927004727);
   const double sum1567 = (rule1559 ? sum1563 : sum1566);
   const bool rule1568 = (rule1559 ? rule1374 : rule42);
   const bool rule1569 = (rule1559 || rule1558);
   const bool rule1571 = (rule1569 && rule788);
   const bool rule1572 = (rule1569 && rule1055);
   const double sum1575 = (rule70 ? -0.009013166702243962 : 0.02246905785406774);
   const double sum1576 = (rule1572 ? -0.010567252017697506 : sum1575);
   const bool rule1577 = (rule1572 || rule1571);
   const double sum1579 = (rule575 ? -0.01639775294277537 : 0.0);
   const double sum1581 = (rule575 ? 0.0068799934542424215 : 0.0);
   const double sum1582 = (rule696 ? sum1579 : sum1581);
   const double sum1585 = (rule575 ? -0.02732688133071903 : 0.013648177675895152);
   const double sum1587 = (rule575 ? 1.9999269777899753 : 0.013648177675895152);
   const double sum1588 = (rule696 ? sum1585 : sum1587);
   const double sum1589 = (rule575 ? sum1582 : sum1588);
   const double sum1594 = (rule737 ? 0.019500434394544155 : -0.07713293656524504);
   const double sum1595 = (rule278 ? 0.018275915633678985 : sum1594);
   const double sum1598 = (rule737 ? 0.01943939912187678 : -0.0771324583306409);
   const double sum1599 = (rule278 ? 0.017726479667868233 : sum1598);
   const double sum1600 = (rule278 ? sum1595 : sum1599);
   const double sum1601 = (rule1393 ? 0.017726479667868233 : sum1600);
   const double sum1605 = (rule737 ? 0.019378362219388347 : -0.07664266601006935);
   const double sum1606 = (rule278 ? 0.018138059374396342 : sum1605);
   const double sum1609 = (rule737 ? 0.009653414299109438 : -0.03441292163737016);
   const double sum1610 = (rule278 ? 0.0 : sum1609);
   const double sum1611 = (rule278 ? sum1606 : sum1610);
   const double sum1612 = (rule1393 ? 0.0 : sum1611);
   const double sum1613 = (rule1393 ? sum1601 : sum1612);
   const double sum1614 = (sum1589 + sum1613);
   const double sum1618 = (rule1318 ? -0.010620067696368184 : -0.029296789289105597);
   const double sum1619 = (rule1044 ? -0.010558069086800154 : sum1618);
   const double sum1622 = (rule1318 ? -0.008128831872356067 : 0.024345192549670693);
   const double sum1623 = (rule1044 ? 0.0 : sum1622);
   const double sum1624 = (rule1044 ? sum1619 : sum1623);
   const double sum1625 = (sum1614 + sum1624);
   const double sum1626 = (sum1625 + sum1495);
   const double sum1629 = (rule1494 ? 0.025843700859874898 : -0.00454248550972866);
   const double sum1632 = (rule1494 ? 0.018461831031768128 : -0.020059307270463473);
   const double sum1633 = (rule1491 ? sum1629 : sum1632);
   const double sum1634 = (sum1626 + sum1633);
   const double sum1635 = (sum1634 + sum1505);
   const double sum1636 = (sum1635 + sum1518);
   const double sum1637 = (sum1636 + sum1528);
   const double sum1638 = (sum1637 + sum1538);
   const double sum1639 = (sum1638 + sum1556);
   const double sum1640 = (sum1639 + sum1567);
   const double sum1643 = (rule1568 ? 0.024961586842363933 : -0.004233060445315857);
   const double sum1646 = (rule1568 ? 0.01744577598222933 : -0.018724671132834766);
   const double sum1647 = (rule1559 ? sum1643 : sum1646);
   const double sum1648 = (sum1640 + sum1647);
   const double sum1649 = (sum1648 + sum1576);
   const bool rule1650 = (rule1577 && rule180);
   const bool rule1651 = (rule1577 && rule237);
   const bool rule1652 = (0.252784695 < features[13]);
   const double sum1656 = (rule1230 ? 0.011230468740798206 : -0.023191970291887888);
   const double sum1657 = (rule1652 ? 0.010863563152389677 : sum1656);
   const double sum1660 = (rule1230 ? 0.009230360292240737 : -0.017114650908256014);
   const double sum1661 = (rule1652 ? 0.0 : sum1660);
   const double sum1662 = (rule1652 ? sum1657 : sum1661);
   const double sum1663 = (sum1662 + sum1649);
   const double sum1665 = (sum1663 + 0.01637565686071553);
   const bool rule1667 = (0.69460723 < features[16]);
   const double sum1669 = (rule1667 ? 0.012654988516822466 : 0.0);
   const double sum1671 = (rule1667 ? -0.023823512501509873 : 0.0);
   const double sum1672 = (rule173 ? sum1669 : sum1671);
   const double sum1675 = (rule1667 ? 0.014615772728230766 : 0.010646970967638197);
   const double sum1677 = (rule1667 ? -0.029232812863391182 : 0.010646970967638197);
   const double sum1678 = (rule173 ? sum1675 : sum1677);
   const double sum1679 = (rule1667 ? sum1672 : sum1678);
   const double sum1680 = (sum1662 + sum1679);
   const double sum1681 = (sum1680 + sum1649);
   const bool rule1683 = (rule1650 && rule1472);
   const bool rule1684 = (rule1650 && rule1474);
   const double sum1687 = (rule1483 ? 0.01767858287876572 : -0.01554689280631931);
   const double sum1688 = (rule1651 ? sum1665 : sum1681);
   const double sum1689 = (rule1684 ? -0.017716612072071286 : sum1687);
   const double sum1690 = (rule1651 ? 0.016101085039945513 : sum1689);
   const bool rule1691 = (rule1651 || rule1684);
   const bool rule1692 = (rule1691 || rule1683);
   const double sum1695 = (rule558 ? 0.028843501536924655 : -0.010662830591277754);
   const bool rule1696 = (rule1692 && rule563);
   const bool rule1697 = (rule1692 && rule565);
   const double sum1700 = (rule835 ? -0.01480497188377538 : 0.010313162064179114);
   const double sum1701 = (rule1697 ? sum1695 : sum1700);
   const bool rule1702 = (rule1697 || rule1696);
   const bool rule1703 = (rule1702 && rule180);
   const bool rule1704 = (rule1702 && rule237);
   const bool rule1705 = (rule1703 && rule365);
   const bool rule1706 = (rule1703 && rule367);
   const double sum1709 = (rule173 ? 0.01234897283287554 : -0.0229181017472625);
   const bool rule1710 = (rule1704 || rule1705);
   const double sum1713 = (rule1704 ? 0.015786980291975446 : 0.010207500414055553);
   const double sum1714 = (rule1706 ? sum1709 : sum1713);
   const bool rule1715 = (rule1706 || rule1710);
   const bool rule1716 = (rule1715 && rule360);
   const bool rule1717 = (rule1715 && rule362);
   const bool rule1718 = (rule1716 && rule365);
   const bool rule1719 = (rule1716 && rule367);
   const bool rule1721 = (0.60069522 < features[12]);
   const double sum1724 = (rule1721 ? 0.00943289265299775 : -0.018817528755420247);
   const bool rule1725 = (rule1717 || rule1718);
   const double sum1728 = (rule1717 ? -0.011432003256382148 : 0.026072869420789083);
   const double sum1729 = (rule1719 ? sum1724 : sum1728);
   const bool rule1730 = (rule1719 || rule1725);
   const double sum1733 = (rule180 ? 0.014623702612193645 : 0.015577359002225389);
   const bool rule1734 = (rule1730 && rule594);
   const bool rule1735 = (rule1730 && rule596);
   const double sum1738 = (rule70 ? -0.01893475299227421 : 0.0029710570057431295);
   const double sum1739 = (rule1735 ? sum1733 : sum1738);
   const bool rule1740 = (rule1735 || rule1734);
   const double sum1743 = (rule764 ? 0.02349290096589625 : 0.013404439723118609);
   const bool rule1744 = (rule1740 && rule952);
   const bool rule1745 = (rule1740 && rule954);
   const double sum1748 = (rule1140 ? -0.03004036347361948 : 1.688825337268545e-05);
   const double sum1749 = (rule1745 ? sum1743 : sum1748);
   const bool rule1750 = (rule1745 || rule1744);
   const double sum1753 = (rule180 ? 0.014498848526176882 : 0.015274745157355524);
   const bool rule1754 = (rule1750 && rule594);
   const bool rule1755 = (rule1750 && rule596);
   const double sum1758 = (rule1101 ? -0.020021188765780636 : 0.0009569771241009508);
   const double sum1759 = (rule1755 ? sum1753 : sum1758);
   const bool rule1760 = (rule1755 || rule1754);
   const bool rule1761 = (rule1760 && rule1286);
   const bool rule1762 = (rule1760 && rule1288);
   const double sum1763 = (rule1762 ? 1.401175855 : 2.6922515650000003);
   const bool rule1764 = (rule1762 || rule1761);
   const double sum1767 = (rule558 ? 0.028469463524445605 : -0.010086528974026718);
   const bool rule1768 = (rule1764 && rule563);
   const bool rule1769 = (rule1764 && rule565);
   const double sum1772 = (rule835 ? -0.014556797763689422 : 0.009765564994015416);
   const double sum1773 = (rule1769 ? sum1767 : sum1772);
   const bool rule1774 = (rule1769 || rule1768);
   const bool rule1777 = (features[12] <= 0.5363396149999999);
   const double sum1778 = (rule458 ? -0.017192662531526428 : 0.014451546078826117);
   const bool rule1779 = (rule458 && rule1777);
   const bool rule1780 = (rule1774 && rule1779);
   const bool rule1781 = (!rule1779);
   const bool rule1782 = (rule1774 && rule1781);
   const bool rule1784 = (1.6395770299999999 < features[19]);
   const double sum1787 = (rule1784 ? -0.006508869234418388 : 0.022189223832010132);
   const double sum1788 = (rule1782 ? sum1778 : sum1787);
   const bool rule1789 = (rule1782 || rule1780);
   const bool rule1790 = (rule1789 && rule4);
   const bool rule1791 = (rule1789 && rule5);
   const bool rule1792 = (features[1] <= 0.027075635);
   const bool rule1793 = (rule1790 && rule1792);
   const bool rule1794 = (!rule1792);
   const bool rule1795 = (rule1790 && rule1794);
   const double sum1798 = (rule1548 ? -0.003818281247141914 : 0.02933209548015735);
   const bool rule1799 = (rule1791 || rule1793);
   const double sum1802 = (rule1791 ? -0.009915298567650494 : -0.013230379535330586);
   const double sum1803 = (rule1795 ? sum1798 : sum1802);
   const bool rule1804 = (rule1795 || rule1799);
   const double sum1809 = (rule737 ? 0.01902770250671004 : -0.06835937453430671);
   const double sum1810 = (rule278 ? 0.017074577390279615 : sum1809);
   const double sum1813 = (rule737 ? 0.019027225669320854 : -0.06444346764960676);
   const double sum1814 = (rule278 ? 0.016091785905332147 : sum1813);
   const double sum1815 = (rule278 ? sum1810 : sum1814);
   const double sum1816 = (rule1393 ? 0.016091785905332147 : sum1815);
   const double sum1820 = (rule737 ? 0.01866119354592931 : -0.06713866767469409);
   const double sum1821 = (rule278 ? 0.016647015532190487 : sum1820);
   const double sum1824 = (rule737 ? 0.009315038097917347 : -0.031593967456761754);
   const double sum1825 = (rule278 ? 0.0 : sum1824);
   const double sum1826 = (rule278 ? sum1821 : sum1825);
   const double sum1827 = (rule1393 ? 0.0 : sum1826);
   const double sum1828 = (rule1393 ? sum1816 : sum1827);
   const double sum1830 = (rule575 ? -0.015797451246360505 : 0.0);
   const double sum1832 = (rule575 ? 0.007204932263724467 : 0.0);
   const double sum1833 = (rule696 ? sum1830 : sum1832);
   const double sum1836 = (rule575 ? -0.025382862891657657 : 0.012628213262159467);
   const double sum1838 = (rule575 ? 1.8669389178830569 : 0.012628213262159467);
   const double sum1839 = (rule696 ? sum1836 : sum1838);
   const double sum1840 = (rule575 ? sum1833 : sum1839);
   const double sum1841 = (sum1828 + sum1840);
   const double sum1845 = (rule1230 ? 0.011474534614348065 : -0.021392434337821335);
   const double sum1846 = (rule1652 ? 0.010452076536506604 : sum1845);
   const double sum1849 = (rule1230 ? 0.009027634869003666 : -0.016501920545438392);
   const double sum1850 = (rule1652 ? 0.0 : sum1849);
   const double sum1851 = (rule1652 ? sum1846 : sum1850);
   const double sum1852 = (sum1841 + sum1851);
   const double sum1856 = (rule1318 ? -1.8671868996415217 : -0.022328369319380082);
   const double sum1857 = (rule726 ? -0.010187501985417716 : sum1856);
   const double sum1860 = (rule1318 ? -0.007228822626815207 : 0.021728805843307802);
   const double sum1861 = (rule726 ? 0.0 : sum1860);
   const double sum1862 = (rule726 ? sum1857 : sum1861);
   const double sum1863 = (sum1852 + sum1862);
   const double sum1868 = (rule737 ? 0.018981932414906307 : -0.07812499999222476);
   const double sum1869 = (rule278 ? 0.01897429553887117 : sum1868);
   const double sum1872 = (rule737 ? 0.01893228174126071 : -0.0702964663245894);
   const double sum1873 = (rule278 ? 0.01697138528911354 : sum1872);
   const double sum1874 = (rule278 ? sum1869 : sum1873);
   const double sum1875 = (rule1393 ? 0.01697138528911354 : sum1874);
   const double sum1879 = (rule737 ? 0.01873707647550648 : -0.07421195482805958);
   const double sum1880 = (rule278 ? 0.017751893506414547 : sum1879);
   const double sum1883 = (rule737 ? 0.009281724066711846 : -0.03319170312900612);
   const double sum1884 = (rule278 ? 0.0 : sum1883);
   const double sum1885 = (rule278 ? sum1880 : sum1884);
   const double sum1886 = (rule1393 ? 0.0 : sum1885);
   const double sum1887 = (rule1393 ? sum1875 : sum1886);
   const double sum1888 = (sum1863 + sum1887);
   const double sum1889 = (sum1888 + sum1688);
   const double sum1890 = (sum1889 + sum1690);
   const double sum1891 = (sum1890 + sum1701);
   const double sum1892 = (sum1891 + sum1714);
   const double sum1893 = (sum1892 + sum1729);
   const double sum1894 = (sum1893 + sum1739);
   const double sum1895 = (sum1894 + sum1749);
   const double sum1896 = (sum1895 + sum1759);
   const bool rule1897 = (sum1763 < features[19]);
   const double sum1900 = (rule1897 ? -0.0034008472585418392 : 0.02470132574899537);
   const double sum1903 = (rule1897 ? 0.01766460085699392 : -0.018161844003578877);
   const double sum1904 = (rule1762 ? sum1900 : sum1903);
   const double sum1905 = (sum1896 + sum1904);
   const double sum1906 = (sum1905 + sum1773);
   const double sum1907 = (sum1906 + sum1788);
   const double sum1908 = (sum1907 + sum1803);
   const bool rule1909 = (rule1804 && rule180);
   const bool rule1910 = (rule1804 && rule237);
   const double sum1914 = (rule1230 ? 0.010741233299786043 : -0.01998703819068459);
   const double sum1915 = (rule1652 ? 0.009987782026203408 : sum1914);
   const double sum1918 = (rule1230 ? 0.008726407240161962 : -0.015774295444731797);
   const double sum1919 = (rule1652 ? 0.0 : sum1918);
   const double sum1920 = (rule1652 ? sum1915 : sum1919);
   const double sum1921 = (sum1920 + sum1908);
   const double sum1923 = (sum1921 + 0.01506530183856612);
   const bool rule1926 = (0.00770604 < features[6]);
   const bool rule1928 = (0.323148665 < features[17]);
   const double sum1930 = (rule1926 ? 0.018241098817305415 : 0.0);
   const double sum1932 = (rule1926 ? -0.011987205655496503 : 0.0);
   const double sum1933 = (rule1928 ? sum1930 : sum1932);
   const double sum1936 = (rule1926 ? -0.030273131762257235 : -0.013844252395661295);
   const double sum1938 = (rule1926 ? -0.014097210782806747 : -0.013844252395661295);
   const double sum1939 = (rule1928 ? sum1936 : sum1938);
   const double sum1940 = (rule1926 ? sum1933 : sum1939);
   const double sum1941 = (sum1921 + sum1940);
   const bool rule1943 = (rule1909 && rule592);
   const bool rule1944 = (!rule592);
   const bool rule1945 = (rule1909 && rule1944);
   const double sum1948 = (rule1101 ? -0.020019278567576793 : 0.0012029873145188482);
   const double sum1949 = (rule1910 ? sum1923 : sum1941);
   const double sum1950 = (rule1945 ? 0.01441435696017291 : sum1948);
   const double sum1951 = (rule1910 ? 0.014829520052095271 : sum1950);
   const bool rule1952 = (rule1910 || rule1945);
   const bool rule1953 = (rule1952 || rule1943);
   const bool rule1954 = (rule1953 && rule788);
   const bool rule1955 = (rule1953 && rule1055);
   const double sum1960 = (rule189 ? -0.029289243698257913 : -0.029296873107107043);
   const double sum1961 = (rule42 ? -0.029289239972732244 : sum1960);
   const double sum1964 = (rule189 ? -0.0214748214407332 : -0.021482465754381504);
   const double sum1965 = (rule42 ? -0.010737408855784777 : sum1964);
   const double sum1966 = (rule42 ? sum1961 : sum1965);
   const double sum1967 = (rule388 ? -0.010737408855784777 : sum1966);
   const double sum1971 = (rule189 ? 0.024646749675408083 : -0.028560337929521364);
   const double sum1972 = (rule42 ? 0.024509118241013893 : sum1971);
   const double sum1975 = (rule189 ? 0.015762632602213934 : -0.01973786585787869);
   const double sum1976 = (rule42 ? 0.0 : sum1975);
   const double sum1977 = (rule42 ? sum1972 : sum1976);
   const double sum1978 = (rule388 ? 0.0 : sum1977);
   const double sum1979 = (rule388 ? sum1967 : sum1978);
   const double sum1980 = (sum1979 + sum1949);
   const double sum1981 = (sum1980 + sum1951);
   const double sum1983 = (sum1981 + -0.009265720169925563);
   const double sum1985 = (sum1983 + -0.009155373400755997);
   const bool rule1986 = (0.030806965 < features[4]);
   const double sum1990 = (rule568 ? -0.031245365556852416 : 0.030268802873109592);
   const double sum1991 = (rule1986 ? 0.03023827728413704 : sum1990);
   const double sum1994 = (rule568 ? -0.01418406227736026 : 0.0091214238691555);
   const double sum1995 = (rule1986 ? 0.0 : sum1994);
   const double sum1996 = (rule1986 ? sum1991 : sum1995);
   const double sum1997 = (sum1979 + sum1996);
   const double sum1998 = (sum1997 + sum1949);
   const double sum1999 = (sum1998 + sum1951);
   const double sum2002 = (rule70 ? -0.008830868365067223 : 0.020925083923069628);
   const double sum2003 = (sum1999 + sum2002);
   const double sum2004 = (rule1955 ? sum1985 : sum2003);
   const bool rule2005 = (rule1955 || rule1954);
   const double sum2008 = (rule764 ? 0.023412504371859422 : 0.01292545307513917);
   const bool rule2009 = (rule2005 && rule952);
   const bool rule2010 = (rule2005 && rule954);
   const double sum2013 = (rule1140 ? -0.02904181551916268 : -0.00010163284160249643);
   const double sum2014 = (rule2010 ? sum2008 : sum2013);
   const bool rule2015 = (rule2010 || rule2009);
   const bool rule2016 = (rule2015 && rule4);
   const bool rule2017 = (rule2015 && rule5);
   const bool rule2018 = (rule2016 && rule1792);
   const bool rule2019 = (rule2016 && rule1794);
   const double sum2022 = (rule1548 ? -0.003640583920395714 : 0.02853223040557186);
   const bool rule2023 = (rule2017 || rule2018);
   const double sum2026 = (rule2017 ? -0.009909918810450098 : -0.012482421946558);
   const double sum2027 = (rule2019 ? sum2022 : sum2026);
   const bool rule2028 = (rule2019 || rule2023);
   const double sum2033 = (rule737 ? 0.015548586787190259 : -0.031215660274028775);
   const double sum2034 = (rule278 ? 0.015546668262459177 : sum2033);
   const double sum2037 = (rule737 ? 0.015548287248747317 : -0.03121553918748353);
   const double sum2038 = (rule278 ? 0.015424296541564922 : sum2037);
   const double sum2039 = (rule278 ? sum2034 : sum2038);
   const double sum2040 = (rule1393 ? 0.015424296541564922 : sum2039);
   const double sum2044 = (rule737 ? 0.015266299189533995 : -0.031154565475617343);
   const double sum2045 = (rule278 ? 0.015264350843722197 : sum2044);
   const double sum2048 = (rule737 ? 0.00842481668034096 : -0.02920033538839993);
   const double sum2049 = (rule278 ? 0.0 : sum2048);
   const double sum2050 = (rule278 ? sum2045 : sum2049);
   const double sum2051 = (rule1393 ? 0.0 : sum2050);
   const double sum2052 = (rule1393 ? sum2040 : sum2051);
   const double sum2054 = (rule575 ? -0.015175569125736772 : 0.0);
   const double sum2056 = (rule575 ? 0.006804190212081328 : 0.0);
   const double sum2057 = (rule696 ? sum2054 : sum2056);
   const double sum2060 = (rule575 ? -0.01531767835683606 : 0.012379867856971703);
   const double sum2062 = (rule575 ? 1.7418804130952592 : 0.012379867856971703);
   const double sum2063 = (rule696 ? sum2060 : sum2062);
   const double sum2064 = (rule575 ? sum2057 : sum2063);
   const double sum2065 = (sum2052 + sum2064);
   const double sum2070 = (rule737 ? 0.018065914511623742 : -0.030700664952689746);
   const double sum2071 = (rule278 ? 0.016051720812527013 : sum2070);
   const double sum2074 = (rule737 ? 0.017767295234019497 : -0.03043351646186559);
   const double sum2075 = (rule278 ? 0.01563103075676142 : sum2074);
   const double sum2076 = (rule278 ? sum2071 : sum2075);
   const double sum2077 = (rule1393 ? 0.01563103075676142 : sum2076);
   const double sum2081 = (rule737 ? 0.018065853044319385 : -0.03070066274075389);
   const double sum2082 = (rule278 ? 0.016051658966835445 : sum2081);
   const double sum2085 = (rule737 ? 0.008881589859716632 : -0.03042969861758987);
   const double sum2086 = (rule278 ? 0.0 : sum2085);
   const double sum2087 = (rule278 ? sum2082 : sum2086);
   const double sum2088 = (rule1393 ? 0.0 : sum2087);
   const double sum2089 = (rule1393 ? sum2077 : sum2088);
   const double sum2090 = (sum2065 + sum2089);
   const double sum2091 = (sum2090 + sum2004);
   const double sum2092 = (sum2091 + sum2014);
   const double sum2093 = (sum2092 + sum2027);
   const bool rule2094 = (rule2028 && rule691);
   const bool rule2095 = (rule2028 && rule693);
   const bool rule2096 = (rule2095 && rule899);
   const bool rule2097 = (rule2095 && rule901);
   const double sum2100 = (rule905 ? -0.019719074000269135 : -0.000649868292443373);
   const double sum2101 = (sum2093 + sum2100);
   const bool rule2102 = (rule2097 && rule543);
   const bool rule2103 = (rule2097 && rule545);
   const bool rule2104 = (rule2096 || rule2094);
   const double sum2107 = (rule2096 ? 0.014209104901828268 : 0.012205215967573452);
   const double sum2108 = (sum2093 + sum2107);
   const bool rule2109 = (rule2104 && rule644);
   const bool rule2110 = (!rule644);
   const bool rule2111 = (rule2104 && rule2110);
   const double sum2112 = (rule2102 ? sum2101 : sum2108);
   const bool rule2113 = (rule2102 || rule2111);
   const double sum2115 = (sum2112 + -0.009491253912501663);
   const bool rule2116 = (rule2113 && rule206);
   const bool rule2117 = (rule2113 && rule161);
   const double sum2118 = (rule2103 ? sum2101 : sum2108);
   const bool rule2119 = (rule2103 || rule2109);
   const double sum2122 = (rule783 ? 0.023779342616948446 : -0.009616030138843079);
   const double sum2123 = (sum2118 + sum2122);
   const bool rule2124 = (rule2119 && rule161);
   const bool rule2125 = (rule2119 && rule206);
   const double sum2126 = (rule2116 ? sum2115 : sum2123);
   const bool rule2127 = (rule2116 || rule2125);
   const bool rule2129 = (features[0] <= 0.55729306);
   const bool rule2130 = (rule2127 && rule2129);
   const bool rule2131 = (!rule2129);
   const bool rule2132 = (rule2127 && rule2131);
   const double sum2134 = (sum2126 + 0.01460468579442141);
   const bool rule2136 = (1.24896389 < features[15]);
   const double sum2139 = (rule2136 ? -0.022204441305101366 : -0.005959352799050657);
   const double sum2140 = (sum2126 + sum2139);
   const double sum2141 = (rule2117 ? sum2115 : sum2123);
   const bool rule2142 = (rule2117 || rule2124);
   const double sum2144 = (sum2141 + 0.01356505574010996);
   const double sum2145 = (rule2130 ? sum2140 : sum2144);
   const double sum2146 = (rule2132 ? sum2134 : sum2145);
   const bool rule2147 = (rule2132 || rule2130);
   const bool rule2148 = (rule2147 || rule2142);
   const double sum2151 = (rule458 ? -0.016019078190122934 : 0.01350226852227744);
   const bool rule2152 = (rule2148 && rule1779);
   const bool rule2153 = (rule2148 && rule1781);
   const double sum2156 = (rule1784 ? -0.006145738142059291 : 0.02081345930527563);
   const double sum2157 = (rule2153 ? sum2151 : sum2156);
   const bool rule2158 = (rule2153 || rule2152);
   const double sum2161 = (rule180 ? 0.014090719479435788 : 0.014139392183373909);
   const bool rule2162 = (rule2158 && rule594);
   const bool rule2163 = (rule2158 && rule596);
   const double sum2166 = (rule1101 ? -0.019547881417145356 : 0.0012443231821052721);
   const double sum2167 = (rule2163 ? sum2161 : sum2166);
   const bool rule2168 = (rule2163 || rule2162);
   const bool rule2172 = (features[13] <= 0.271792205);
   const double sum2173 = (rule458 ? 0.012448560778486712 : 0.01347483950038074);
   const bool rule2174 = (rule458 && rule2172);
   const bool rule2175 = (rule2168 && rule2174);
   const bool rule2176 = (!rule2174);
   const bool rule2177 = (rule2168 && rule2176);
   const bool rule2179 = (0.36306912999999996 < features[16]);
   const double sum2182 = (rule2179 ? -0.024337519650611317 : 0.012652330262356272);
   const double sum2183 = (rule2177 ? sum2173 : sum2182);
   const bool rule2184 = (rule2177 || rule2175);
   const double sum2186 = (rule575 ? -0.014516539650209454 : 0.0);
   const double sum2188 = (rule575 ? 0.006536298666217591 : 0.0);
   const double sum2189 = (rule696 ? sum2186 : sum2188);
   const double sum2192 = (rule575 ? -0.014640763180516212 : 0.011920698227292909);
   const double sum2194 = (rule575 ? 1.6830895855377996 : 0.011920698227292909);
   const double sum2195 = (rule696 ? sum2192 : sum2194);
   const double sum2196 = (rule575 ? sum2189 : sum2195);
   const double sum2197 = (sum2196 + sum2146);
   const double sum2198 = (sum2197 + sum2157);
   const double sum2199 = (sum2198 + sum2167);
   const double sum2200 = (sum2199 + sum2183);
   const bool rule2201 = (rule2184 && rule543);
   const bool rule2202 = (rule2184 && rule545);
   const double sum2205 = (rule783 ? 0.02311898096416566 : -0.009045423781590227);
   const double sum2206 = (sum2200 + sum2205);
   const double sum2209 = (rule783 ? 0.022299733799134504 : -0.008628525377838953);
   const double sum2210 = (sum2206 + sum2209);
   const bool rule2211 = (rule2202 && rule306);
   const bool rule2212 = (rule2202 && rule308);
   const double sum2214 = (sum2200 + -0.00937354882539706);
   const double sum2216 = (sum2214 + -0.008947552291740539);
   const bool rule2217 = (rule2201 && rule180);
   const bool rule2218 = (rule2201 && rule237);
   const double sum2219 = (rule2211 ? sum2210 : sum2216);
   const bool rule2220 = (rule2211 || rule2218);
   const double sum2222 = (sum2219 + 0.014026234642130648);
   const double sum2223 = (rule2212 ? sum2210 : sum2216);
   const bool rule2224 = (rule2212 || rule2217);
   const bool rule2225 = (rule2224 && rule592);
   const bool rule2226 = (rule2224 && rule1944);
   const double sum2228 = (sum2223 + 0.013730390706760291);
   const double sum2231 = (rule1101 ? -0.019056539027279582 : 0.001126308122293633);
   const double sum2232 = (sum2223 + sum2231);
   const double sum2233 = (rule2226 ? sum2228 : sum2232);
   const double sum2234 = (rule2220 ? sum2222 : sum2233);
   const bool rule2235 = (rule2220 || rule2226);
   const bool rule2236 = (rule2235 || rule2225);
   const double sum2239 = (rule161 ? 0.013078827520470316 : 0.014173476656106646);
   const bool rule2240 = (rule206 && rule2129);
   const bool rule2241 = (!rule2240);
   const bool rule2242 = (rule2236 && rule2241);
   const double sum2245 = (rule2136 ? -0.021333513527469303 : -0.005800797901574701);
   const double sum2246 = (rule2242 ? sum2239 : sum2245);
   const double sum2247 = (sum2234 + sum2246);
   return sum2247;
}


// Entry-quality model: branch decisions and weighted leaf contributions.
// Shared feature vector: 0:PrimaryMean, 1:PrimaryDeviation, 2:PrimaryScore, 3:ConsensusMean, 4:ConsensusDeviation, 5:ConsensusScore, 6:ModelDisagreement, 7:ModelFeature5, 8:ModelFeature6, 9:ModelFeature7, 10:ModelFeature8, 11:ModelFeature9, 12:ModelFeature10, 13:ModelFeature11, 14:ModelFeature12, 15:ModelFeature13, 16:ModelFeature14, 17:ModelFeature15, 18:ModelFeature16, 19:ModelFeature17, 20:PivotPrice, 21:EntryPrice, 22:StopDistance
double MoonQualityOrbitMargin(const double &features[])
{
   const bool rule2 = (0.61964408 < features[16]);
   const bool rule5 = (1.8774479 < features[18]);
   const bool rule9 = (features[9] <= 0.12940952);
   const bool rule10 = (!rule9);
   const bool rule13 = (0.29520905 < features[12]);
   const double sum16 = (rule13 ? -0.03254031904722373 : 0.00433572265449031);
   const double sum17 = (rule9 ? sum16 : 0.027033071927367106);
   const bool rule18 = (rule10 || rule9);
   const bool rule21 = (0.25226757499999997 < features[13]);
   const bool rule24 = (0.5678782600000001 < features[0]);
   const bool rule27 = (rule18 && rule9);
   const bool rule28 = (rule18 && rule10);
   const double sum31 = (rule13 ? -0.02961849313382832 : 0.003826546845497195);
   const double sum32 = (rule28 ? 0.025167055295864257 : sum31);
   const bool rule33 = (rule28 || rule27);
   const bool rule35 = (features[13] <= 0.25226757499999997);
   const bool rule36 = (rule33 && rule35);
   const bool rule37 = (!rule35);
   const bool rule38 = (rule33 && rule37);
   const bool rule40 = (0.56172569 < features[0]);
   const double sum43 = (rule40 ? 0.018509610064051808 : -0.042836063060689704);
   const double sum44 = (rule38 ? 0.023662095931646213 : sum43);
   const bool rule45 = (rule38 || rule36);
   const bool rule47 = (rule45 && rule9);
   const bool rule48 = (rule45 && rule10);
   const double sum51 = (rule13 ? -0.026633245405196012 : 0.0034546193474026816);
   const double sum52 = (rule48 ? 0.02311341781126179 : sum51);
   const bool rule53 = (rule48 || rule47);
   const bool rule55 = (rule53 && rule35);
   const bool rule56 = (rule53 && rule37);
   const double sum59 = (rule40 ? 0.017416426635368104 : -0.03933454849009699);
   const double sum60 = (rule56 ? 0.021888043919156375 : sum59);
   const bool rule61 = (rule56 || rule55);
   const bool rule63 = (rule61 && rule35);
   const bool rule64 = (rule61 && rule37);
   const double sum67 = (rule40 ? 0.016597981518091064 : -0.03686018316827561);
   const double sum68 = (rule64 ? 0.020653074323674178 : sum67);
   const bool rule69 = (rule64 || rule63);
   const bool rule71 = (rule69 && rule9);
   const bool rule72 = (rule69 && rule10);
   const double sum75 = (rule13 ? -0.02315648353939119 : 0.003556747941566184);
   const double sum76 = (rule72 ? 0.020189670609034135 : sum75);
   const bool rule77 = (rule72 || rule71);
   const bool rule79 = (0.23882134 < features[13]);
   const double sum83 = (rule79 ? 0.023372441508364136 : -0.08494481295859603);
   const double sum84 = (rule24 ? 0.021173260733818727 : sum83);
   const double sum87 = (rule79 ? 0.010865813529310424 : -0.03239921778238892);
   const double sum88 = (rule24 ? 0.0 : sum87);
   const double sum89 = (rule24 ? sum84 : sum88);
   const double sum90 = (sum89 + sum60);
   const double sum94 = (rule40 ? 0.022941539529483076 : -0.09103380131955194);
   const double sum95 = (rule21 ? 0.022727916453390548 : sum94);
   const double sum98 = (rule40 ? 0.018041678035540142 : -0.041112932666325167);
   const double sum99 = (rule21 ? 0.0 : sum98);
   const double sum100 = (rule21 ? sum95 : sum99);
   const double sum101 = (sum90 + sum100);
   const double sum102 = (sum101 + sum44);
   const double sum106 = (rule79 ? 0.02400654548540426 : -0.10787486795354038);
   const double sum107 = (rule24 ? 0.024002253362274458 : sum106);
   const double sum110 = (rule79 ? 0.011972676463890233 : -0.037213700537766986);
   const double sum111 = (rule24 ? 0.0 : sum110);
   const double sum112 = (rule24 ? sum107 : sum111);
   const double sum113 = (sum102 + sum112);
   const double sum117 = (rule40 ? 0.028804719402241597 : -0.12278366074224227);
   const double sum118 = (rule21 ? 0.024836479400245998 : sum117);
   const double sum121 = (rule40 ? 0.019600886280849317 : -0.045673533960621425);
   const double sum122 = (rule21 ? 0.0 : sum121);
   const double sum123 = (rule21 ? sum118 : sum122);
   const double sum124 = (sum113 + sum123);
   const double sum128 = (rule40 ? 0.029899291603185548 : -0.10528442228661537);
   const double sum129 = (rule21 ? 0.025884320402794588 : sum128);
   const double sum132 = (rule40 ? 0.020129820798753268 : -0.04775813690448402);
   const double sum133 = (rule21 ? 0.0 : sum132);
   const double sum134 = (rule21 ? sum129 : sum133);
   const double sum135 = (sum124 + sum134);
   const double sum139 = (rule79 ? 0.026359495226412 : -0.12494597901672887);
   const double sum140 = (rule24 ? 0.026323087609082182 : sum139);
   const double sum143 = (rule79 ? 0.013027040483675653 : -0.04159562815072892);
   const double sum144 = (rule24 ? 0.0 : sum143);
   const double sum145 = (rule24 ? sum140 : sum144);
   const double sum146 = (sum135 + sum145);
   const double sum149 = (rule2 ? 0.3032949102999933 : 0.36061079599042845);
   const double sum150 = (sum146 + sum149);
   const double sum153 = (rule5 ? -0.030329553128352695 : 0.024264599713108587);
   const double sum154 = (sum150 + sum153);
   const double sum157 = (rule2 ? -0.020745686423884246 : 0.033415105298651784);
   const double sum158 = (sum154 + sum157);
   const double sum161 = (rule5 ? -0.028398078005007328 : 0.0229952743944917);
   const double sum162 = (sum158 + sum161);
   const double sum165 = (rule2 ? -0.019468937920651182 : 0.031757306472643174);
   const double sum166 = (sum162 + sum165);
   const double sum169 = (rule5 ? -0.026619751098133183 : 0.02180197974496448);
   const double sum170 = (sum166 + sum169);
   const double sum173 = (rule2 ? -0.018286648639599192 : 0.030202770093495687);
   const double sum174 = (sum170 + sum173);
   const double sum177 = (rule5 ? -0.024977550846788273 : 0.020678138076852565);
   const double sum178 = (sum174 + sum177);
   const double sum181 = (rule2 ? -0.017189634551447976 : 0.028741152241732633);
   const double sum182 = (sum178 + sum181);
   const double sum185 = (rule5 ? -0.0234570332277114 : 0.01961804961182052);
   const double sum186 = (sum182 + sum185);
   const double sum189 = (rule2 ? -0.016169908581546516 : 0.027363676733154402);
   const double sum190 = (sum186 + sum189);
   const double sum191 = (sum190 + sum17);
   const double sum194 = (rule2 ? -0.01543221218732015 : 0.02635667265582491);
   const double sum195 = (sum191 + sum194);
   const double sum198 = (rule5 ? -0.02154194905275042 : 0.018271151911510925);
   const double sum199 = (sum195 + sum198);
   const double sum202 = (rule2 ? -0.014762170767935437 : 0.025425464811762034);
   const double sum203 = (sum199 + sum202);
   const double sum204 = (sum203 + sum32);
   const double sum207 = (rule2 ? -0.014107393879603834 : 0.024520938185787766);
   const double sum208 = (sum204 + sum207);
   const double sum211 = (rule5 ? -0.019635997432597897 : 0.016855825987329747);
   const double sum212 = (sum208 + sum211);
   const double sum215 = (rule2 ? -0.013545283317759286 : 0.023721248160744165);
   const double sum216 = (sum212 + sum215);
   const double sum219 = (rule2 ? -0.01315940582150352 : 0.02321727223721619);
   const double sum220 = (sum216 + sum219);
   const double sum221 = (sum220 + sum52);
   const double sum224 = (rule2 ? -0.012619462345509591 : 0.022450555279260043);
   const double sum225 = (sum221 + sum224);
   const bool rule228 = (0.229774965 < features[14]);
   const double sum231 = (rule228 ? 0.01934198333778303 : -0.014680198588695743);
   const double sum232 = (sum225 + sum231);
   const double sum235 = (rule5 ? -0.01774377466491611 : 0.015494359062940206);
   const double sum236 = (sum232 + sum235);
   const double sum239 = (rule2 ? -0.01214390215124572 : 0.021766642868050207);
   const double sum240 = (sum236 + sum239);
   const double sum243 = (rule2 ? -0.011834720827655514 : 0.021353545515112024);
   const double sum244 = (sum240 + sum243);
   const double sum247 = (rule228 ? 0.018169596019700626 : -0.013579160910514011);
   const double sum248 = (sum244 + sum247);
   const double sum249 = (sum248 + sum68);
   const double sum252 = (rule2 ? -0.01154309755946871 : 0.02097302334066827);
   const double sum253 = (sum249 + sum252);
   const double sum256 = (rule5 ? -0.016246960089545823 : 0.014382611809286816);
   const double sum257 = (sum253 + sum256);
   const double sum258 = (sum257 + sum76);
   const bool rule259 = (rule77 && rule35);
   const bool rule260 = (rule77 && rule37);
   const double sum262 = (sum258 + 0.019936198444967444);
   const double sum265 = (rule2 ? -0.010985902492587117 : 0.020101351984733975);
   const double sum266 = (sum262 + sum265);
   const double sum270 = (rule40 ? 0.016112280557165574 : -0.03555444058471983);
   const double sum271 = (sum258 + sum270);
   const double sum272 = (sum271 + sum265);
   const double sum275 = (rule40 ? 0.015646181755855238 : -0.03435840898515092);
   const double sum276 = (rule260 ? 0.019320885056965775 : sum275);
   const double sum277 = (rule260 ? sum266 : sum272);
   const bool rule278 = (rule260 || rule259);
   const bool rule280 = (features[0] <= 0.5678782600000001);
   const bool rule281 = (rule278 && rule280);
   const bool rule282 = (!rule280);
   const bool rule283 = (rule278 && rule282);
   const bool rule286 = (0.5422215050000001 < features[2]);
   const double sum289 = (rule286 ? -0.028345930506694417 : 0.013031467455325855);
   const double sum290 = (rule283 ? 0.016238405689856315 : sum289);
   const bool rule291 = (rule283 || rule281);
   const bool rule293 = (0.21754771 < features[14]);
   const bool rule298 = (0.12940952 >= features[8]);
   const bool rule299 = (rule291 && rule298);
   const bool rule300 = (!rule298);
   const bool rule301 = (rule291 && rule300);
   const double sum304 = (rule293 ? 0.024600052153019247 : -0.007023384185561612);
   const double sum307 = (rule293 ? 0.025662461043754366 : -0.007737033995088874);
   const double sum310 = (rule293 ? 0.02641624905136432 : -0.00787903000692117);
   const double sum311 = (rule301 ? -0.016149330709677896 : sum304);
   const double sum312 = (rule301 ? -0.016562948287319194 : sum307);
   const double sum313 = (rule301 ? -0.017209289419646983 : sum310);
   const bool rule314 = (rule301 || rule299);
   const bool rule316 = (0.552552695 < features[2]);
   const bool rule317 = (0.12940952 < features[8]);
   const bool rule318 = (rule314 && rule317);
   const bool rule319 = (!rule317);
   const bool rule320 = (rule314 && rule319);
   const double sum323 = (rule316 ? 0.023688417440142964 : -0.006934485121816304);
   const double sum326 = (rule316 ? 0.02278217439216933 : -0.006353458179564843);
   const double sum329 = (rule316 ? 0.023230770427564204 : -0.006800554688317598);
   const double sum333 = (rule320 ? sum329 : -0.01524209347622607);
   const double sum334 = (rule320 ? sum326 : -0.0151957469791394);
   const double sum335 = (rule320 ? sum323 : -0.015590784847608381);
   const bool rule336 = (rule320 || rule318);
   const bool rule338 = (rule336 && rule35);
   const bool rule339 = (rule336 && rule37);
   const double sum342 = (rule40 ? 0.01478286404000909 : -0.031939580361148724);
   const double sum343 = (rule339 ? 0.017964522961383553 : sum342);
   const bool rule344 = (rule339 || rule338);
   const bool rule346 = (rule344 && rule35);
   const bool rule347 = (rule344 && rule37);
   const double sum350 = (rule40 ? 0.014513988676735853 : -0.03099763180581578);
   const double sum351 = (rule347 ? 0.017382120403677214 : sum350);
   const bool rule352 = (rule347 || rule346);
   const bool rule354 = (rule352 && rule35);
   const bool rule355 = (rule352 && rule37);
   const double sum358 = (rule40 ? 0.01403714747932407 : -0.029894257879091415);
   const double sum359 = (rule355 ? 0.016764543206902623 : sum358);
   const bool rule360 = (rule355 || rule354);
   const bool rule362 = (rule360 && rule35);
   const bool rule363 = (rule360 && rule37);
   const double sum366 = (rule40 ? 0.01332866247504707 : -0.028436206363336332);
   const double sum367 = (rule363 ? 0.01613122224688003 : sum366);
   const bool rule368 = (rule363 || rule362);
   const bool rule370 = (rule368 && rule35);
   const bool rule371 = (rule368 && rule37);
   const double sum374 = (rule40 ? 0.013158891759902237 : -0.027629856218984096);
   const double sum375 = (rule371 ? 0.015586768470531233 : sum374);
   const bool rule376 = (rule371 || rule370);
   const bool rule378 = (rule376 && rule35);
   const bool rule379 = (rule376 && rule37);
   const double sum382 = (rule40 ? 0.012538523150378861 : -0.026607731000492747);
   const double sum383 = (rule379 ? 0.015202050812835315 : sum382);
   const bool rule384 = (rule379 || rule378);
   const bool rule386 = (rule384 && rule35);
   const bool rule387 = (rule384 && rule37);
   const double sum390 = (rule40 ? 0.012071857298945958 : -0.02597265921515747);
   const double sum391 = (rule387 ? 0.015026581936468728 : sum390);
   const bool rule392 = (rule387 || rule386);
   const bool rule395 = (1.2770485850000002 < features[15]);
   const bool rule397 = (0.54259374 < features[2]);
   const bool rule399 = (rule392 && rule397);
   const bool rule400 = (!rule397);
   const bool rule401 = (rule392 && rule400);
   const double sum404 = (rule228 ? 0.013493357930771058 : -0.02710547380722164);
   const double sum405 = (rule401 ? 0.01674560797168829 : sum404);
   const bool rule406 = (rule401 || rule399);
   const bool rule408 = (rule406 && rule397);
   const bool rule409 = (rule406 && rule400);
   const double sum412 = (rule228 ? 0.013072991814217458 : -0.02616044172527833);
   const double sum413 = (rule409 ? 0.01623321536205174 : sum412);
   const bool rule414 = (rule409 || rule408);
   const bool rule416 = (rule414 && rule397);
   const bool rule417 = (rule414 && rule400);
   const double sum420 = (rule228 ? 0.012288119193390568 : -0.02516265086465815);
   const double sum421 = (rule417 ? 0.016061993899117843 : sum420);
   const bool rule422 = (rule417 || rule416);
   const bool rule424 = (rule422 && rule397);
   const bool rule425 = (rule422 && rule400);
   const bool rule427 = (0.5685024350000001 < features[0]);
   const double sum430 = (rule427 ? 0.01092171393689198 : -0.02567226854998815);
   const double sum431 = (rule425 ? 0.015924938062189094 : sum430);
   const bool rule432 = (rule425 || rule424);
   const bool rule434 = (rule432 && rule397);
   const bool rule435 = (rule432 && rule400);
   const double sum438 = (rule228 ? 0.011345622654441185 : -0.02396404929463091);
   const double sum439 = (rule435 ? 0.015750888937614435 : sum438);
   const bool rule440 = (rule435 || rule434);
   const bool rule442 = (rule440 && rule397);
   const bool rule443 = (rule440 && rule400);
   const double sum446 = (rule427 ? 0.010017520710181301 : -0.024211215404879638);
   const double sum447 = (rule443 ? 0.01549898180688239 : sum446);
   const bool rule448 = (rule443 || rule442);
   const bool rule450 = (rule448 && rule397);
   const bool rule451 = (rule448 && rule400);
   const bool rule453 = (0.44622329 < features[12]);
   const double sum456 = (rule453 ? 0.008659283192148615 : -0.02492887252524884);
   const double sum457 = (rule451 ? 0.01524613222750408 : sum456);
   const bool rule458 = (rule451 || rule450);
   const bool rule460 = (features[8] <= 0.12940952);
   const bool rule461 = (rule458 && rule460);
   const bool rule462 = (!rule460);
   const bool rule463 = (rule458 && rule462);
   const bool rule465 = (1.1810035700000001 < features[16]);
   const double sum468 = (rule465 ? 0.021086272205141074 : -0.006855815875283395);
   const double sum469 = (rule463 ? -0.014601856488046489 : sum468);
   const bool rule470 = (rule463 || rule461);
   const bool rule472 = (rule470 && rule35);
   const bool rule473 = (rule470 && rule37);
   const double sum476 = (rule40 ? 0.011148196305520072 : -0.02460469685235378);
   const double sum477 = (rule473 ? 0.014415756647170003 : sum476);
   const bool rule478 = (rule473 || rule472);
   const bool rule480 = (rule478 && rule397);
   const bool rule481 = (rule478 && rule400);
   const double sum484 = (rule228 ? 0.010827159175235817 : -0.02258436584389164);
   const double sum485 = (rule481 ? 0.014933322463569126 : sum484);
   const bool rule486 = (rule481 || rule480);
   const bool rule488 = (rule486 && rule397);
   const bool rule489 = (rule486 && rule400);
   const double sum492 = (rule427 ? 0.009361827131043828 : -0.022587114513134523);
   const double sum493 = (rule489 ? 0.014651195569463685 : sum492);
   const bool rule494 = (rule489 || rule488);
   const bool rule496 = (rule494 && rule397);
   const bool rule497 = (rule494 && rule400);
   const double sum500 = (rule453 ? 0.008002239906725413 : -0.023346190774069974);
   const double sum501 = (rule497 ? 0.014558703826900497 : sum500);
   const bool rule502 = (rule497 || rule496);
   const bool rule504 = (rule502 && rule397);
   const bool rule505 = (rule502 && rule400);
   const double sum508 = (rule453 ? 0.007692400535762126 : -0.02251899155697791);
   const double sum509 = (rule505 ? 0.014208788025962342 : sum508);
   const bool rule510 = (rule505 || rule504);
   const bool rule512 = (rule510 && rule460);
   const bool rule513 = (rule510 && rule462);
   const double sum516 = (rule465 ? 0.01975791520256355 : -0.006582450295400834);
   const double sum517 = (rule513 ? -0.013648710849311244 : sum516);
   const bool rule518 = (rule513 || rule512);
   const bool rule520 = (rule518 && rule35);
   const bool rule521 = (rule518 && rule37);
   const double sum524 = (rule40 ? 0.009646222726175446 : -0.022592859664598775);
   const double sum525 = (rule521 ? 0.01371095999754728 : sum524);
   const bool rule526 = (rule521 || rule520);
   const bool rule530 = (0.92249957 < features[19]);
   const bool rule531 = (rule526 && rule530);
   const bool rule532 = (!rule530);
   const bool rule533 = (rule526 && rule532);
   const bool rule535 = (0.5493850499999999 < features[2]);
   const double sum538 = (rule535 ? 0.02761589141687218 : -0.012105012396700454);
   const double sum539 = (rule533 ? -0.012837012650364993 : sum538);
   const bool rule540 = (rule533 || rule531);
   const bool rule542 = (rule540 && rule397);
   const bool rule543 = (rule540 && rule400);
   const double sum546 = (rule427 ? 0.008209275732840329 : -0.020727448450624422);
   const double sum547 = (rule543 ? 0.014014300670450956 : sum546);
   const bool rule548 = (rule543 || rule542);
   const bool rule550 = (rule548 && rule397);
   const bool rule551 = (rule548 && rule400);
   const double sum554 = (rule228 ? 0.008728314999313161 : -0.019914383513877146);
   const double sum555 = (rule551 ? 0.014237128418333437 : sum554);
   const bool rule556 = (rule551 || rule550);
   const bool rule558 = (rule556 && rule400);
   const double sum561 = (rule453 ? 0.0068546063834185504 : -0.021181558239402133);
   const double sum562 = (rule558 ? 0.013744625509383719 : sum561);
   const double sum564 = (rule397 ? 0.007733689846901233 : 0.0);
   const double sum566 = (rule397 ? -0.01992407400048593 : 0.0);
   const double sum567 = (rule427 ? sum564 : sum566);
   const double sum570 = (rule397 ? 1.984341322626277 : 0.013723076679071567);
   const double sum572 = (rule397 ? -0.02782812697042101 : 0.013723076679071567);
   const double sum573 = (rule427 ? sum570 : sum572);
   const double sum574 = (rule397 ? sum567 : sum573);
   const double sum576 = (rule530 ? 0.02719839713481862 : 0.0);
   const double sum578 = (rule530 ? -0.012154042861844933 : 0.0);
   const double sum579 = (rule535 ? sum576 : sum578);
   const double sum582 = (rule530 ? -0.027198399184039875 : -0.012482651843879986);
   const double sum584 = (rule530 ? -0.012673804070656195 : -0.012482651843879986);
   const double sum585 = (rule535 ? sum582 : sum584);
   const double sum586 = (rule530 ? sum579 : sum585);
   const double sum587 = (sum574 + sum586);
   const double sum588 = (sum587 + sum539);
   const double sum589 = (sum588 + sum555);
   const double sum590 = (sum589 + sum525);
   const double sum591 = (sum590 + sum517);
   const double sum592 = (sum591 + sum547);
   const double sum594 = (rule530 ? 0.028368267931256276 : 0.0);
   const double sum596 = (rule530 ? -0.012755807655828809 : 0.0);
   const double sum597 = (rule535 ? sum594 : sum596);
   const double sum600 = (rule530 ? -0.030943728756878765 : -0.0130150800126346);
   const double sum602 = (rule530 ? -0.013060986929601108 : -0.0130150800126346);
   const double sum603 = (rule535 ? sum600 : sum602);
   const double sum604 = (rule530 ? sum597 : sum603);
   const double sum605 = (sum592 + sum604);
   const double sum607 = (rule397 ? 0.008509513337805766 : 0.0);
   const double sum609 = (rule397 ? -0.021451573477135135 : 0.0);
   const double sum610 = (rule427 ? sum607 : sum609);
   const double sum613 = (rule397 ? 0.014613030359825417 : 0.014420373137149776);
   const double sum615 = (rule397 ? -0.02929472516777287 : 0.014420373137149776);
   const double sum616 = (rule427 ? sum613 : sum615);
   const double sum617 = (rule397 ? sum610 : sum616);
   const double sum618 = (sum605 + sum617);
   const double sum622 = (rule40 ? 0.01438636303640748 : -0.027704682141893998);
   const double sum623 = (rule21 ? 0.013837044721458476 : sum622);
   const double sum626 = (rule40 ? 0.010448577871925692 : -0.023477877181762495);
   const double sum627 = (rule21 ? 0.0 : sum626);
   const double sum628 = (rule21 ? sum623 : sum627);
   const double sum629 = (sum618 + sum628);
   const double sum633 = (rule465 ? -0.028317406765605502 : -1.8358087264406315);
   const double sum634 = (rule317 ? -0.013805813870519735 : sum633);
   const double sum637 = (rule465 ? 0.020481422038979888 : -0.007104219877654184);
   const double sum638 = (rule317 ? 0.0 : sum637);
   const double sum639 = (rule317 ? sum634 : sum638);
   const double sum640 = (sum629 + sum639);
   const double sum642 = (rule397 ? 0.00960508670047956 : 0.0);
   const double sum644 = (rule397 ? -0.021311942566986573 : 0.0);
   const double sum645 = (rule228 ? sum642 : sum644);
   const double sum648 = (rule397 ? 0.015586606667958745 : 0.014853082048762331);
   const double sum650 = (rule397 ? -0.031234009977189923 : 0.014853082048762331);
   const double sum651 = (rule228 ? sum648 : sum650);
   const double sum652 = (rule397 ? sum645 : sum651);
   const double sum653 = (sum640 + sum652);
   const double sum657 = (rule40 ? 0.014525726437554419 : -0.028807400724815566);
   const double sum658 = (rule21 ? 0.014182156413314058 : sum657);
   const double sum661 = (rule40 ? 0.01061941683268116 : -0.02389025181304158);
   const double sum662 = (rule21 ? 0.0 : sum661);
   const double sum663 = (rule21 ? sum658 : sum662);
   const double sum664 = (sum653 + sum663);
   const double sum668 = (rule316 ? -0.029158528770210464 : -1.874998062703266);
   const double sum669 = (rule317 ? -0.014212792414207446 : sum668);
   const double sum672 = (rule316 ? 0.021309661317572434 : -0.006095369861542697);
   const double sum673 = (rule317 ? 0.0 : sum672);
   const double sum674 = (rule317 ? sum669 : sum673);
   const double sum675 = (sum664 + sum674);
   const double sum676 = (sum675 + sum477);
   const double sum677 = (sum676 + sum493);
   const double sum678 = (sum677 + sum469);
   const double sum680 = (rule397 ? 0.00964859710439044 : 0.0);
   const double sum682 = (rule397 ? -0.023198096474723966 : 0.0);
   const double sum683 = (rule427 ? sum680 : sum682);
   const double sum686 = (rule397 ? 0.015548026456467993 : 0.014936451136103876);
   const double sum688 = (rule397 ? -0.03109452034891363 : 0.014936451136103876);
   const double sum689 = (rule427 ? sum686 : sum688);
   const double sum690 = (rule397 ? sum683 : sum689);
   const double sum691 = (sum678 + sum690);
   const double sum695 = (rule40 ? 0.01463174702799685 : -0.03124809078735776);
   const double sum696 = (rule21 ? 0.014593480828827478 : sum695);
   const double sum699 = (rule40 ? 0.011944283370159363 : -0.025506773836659676);
   const double sum700 = (rule21 ? 0.0 : sum699);
   const double sum701 = (rule21 ? sum696 : sum700);
   const double sum702 = (sum691 + sum701);
   const double sum703 = (sum702 + sum485);
   const double sum707 = (rule465 ? -0.03104719200882702 : -1.995086154754883);
   const double sum708 = (rule317 ? -0.014790693331405381 : sum707);
   const double sum711 = (rule465 ? 0.021271776879293068 : -0.0068086179192451204);
   const double sum712 = (rule317 ? 0.0 : sum711);
   const double sum713 = (rule317 ? sum708 : sum712);
   const double sum714 = (sum703 + sum713);
   const double sum715 = (sum714 + sum391);
   const double sum716 = (sum715 + sum447);
   const double sum717 = (sum716 + sum334);
   const double sum718 = (sum717 + sum439);
   const double sum719 = (sum718 + sum383);
   const double sum720 = (sum719 + sum431);
   const double sum721 = (sum720 + sum333);
   const double sum722 = (sum721 + sum421);
   const double sum723 = (sum722 + sum375);
   const double sum724 = (sum723 + sum413);
   const double sum725 = (sum724 + sum335);
   const double sum726 = (sum725 + sum405);
   const double sum727 = (sum726 + sum367);
   const double sum728 = (sum727 + sum311);
   const double sum729 = (sum728 + sum290);
   const double sum731 = (rule397 ? 0.015218291042925417 : 0.0);
   const double sum733 = (rule397 ? -0.028760950184034125 : 0.0);
   const double sum734 = (rule228 ? sum731 : sum733);
   const double sum737 = (rule397 ? 0.030501909319038723 : 0.016668862390823366);
   const double sum739 = (rule397 ? -0.02876149093729718 : 0.016668862390823366);
   const double sum740 = (rule228 ? sum737 : sum739);
   const double sum741 = (rule397 ? sum734 : sum740);
   const double sum742 = (sum729 + sum741);
   const double sum743 = (sum742 + sum312);
   const double sum744 = (sum743 + sum359);
   const double sum745 = (sum744 + sum313);
   const double sum746 = (sum745 + sum351);
   const double sum750 = (rule293 ? -0.029663067276487695 : -0.018951412243037365);
   const double sum751 = (rule317 ? -0.017850370904593113 : sum750);
   const double sum754 = (rule293 ? 0.02745390912769828 : -0.00836543465808212);
   const double sum755 = (rule317 ? 0.0 : sum754);
   const double sum756 = (rule317 ? sum751 : sum755);
   const double sum757 = (sum746 + sum756);
   const double sum758 = (sum757 + sum343);
   const bool rule759 = (0.12940952 < features[9]);
   const bool rule761 = (0.543294065 < features[2]);
   const double sum765 = (rule761 ? -0.022391557691660412 : 1.9368591140749343);
   const double sum766 = (rule759 ? 0.01834600764927492 : sum765);
   const double sum769 = (rule761 ? -0.021658144288250247 : 0.0034771540234875063);
   const double sum770 = (rule759 ? 0.0 : sum769);
   const double sum771 = (rule759 ? sum766 : sum770);
   const double sum772 = (sum758 + sum771);
   const double sum776 = (rule40 ? 0.031234379739971865 : -0.07805633541639832);
   const double sum777 = (rule21 ? 0.01877358163110995 : sum776);
   const double sum780 = (rule40 ? 0.015019470285651149 : -0.033045749628813445);
   const double sum781 = (rule21 ? 0.0 : sum780);
   const double sum782 = (rule21 ? sum777 : sum781);
   const double sum783 = (sum772 + sum782);
   const double sum787 = (rule286 ? -0.030751941913860954 : 0.02282707996981501);
   const double sum788 = (rule24 ? 0.018605878762839204 : sum787);
   const double sum791 = (rule286 ? -0.029775243429640844 : 0.011405110494852058);
   const double sum792 = (rule24 ? 0.0 : sum791);
   const double sum793 = (rule24 ? sum788 : sum792);
   const double sum794 = (sum783 + sum793);
   const double sum795 = (sum794 + sum277);
   const double sum796 = (sum795 + sum276);
   const double sum799 = (rule2 ? -0.010721730040737345 : 0.01974545752472645);
   const double sum800 = (sum796 + sum799);
   const double sum803 = (rule293 ? 0.014694740978999733 : -0.013758726477280415);
   const double sum804 = (sum800 + sum803);
   const double sum807 = (rule5 ? -0.015150686216786913 : 0.01351378250586685);
   const double sum808 = (sum804 + sum807);
   const double sum811 = (rule2 ? -0.010211834441413898 : 0.018941574003191235);
   const double sum812 = (sum808 + sum811);
   const double sum815 = (rule2 ? -0.009983055089744335 : 0.01863172283152571);
   const double sum816 = (sum812 + sum815);
   const double sum819 = (rule5 ? -0.014358210104124945 : 0.012901432949392368);
   const double sum820 = (sum816 + sum819);
   const double sum823 = (rule2 ? -0.00970985652258144 : 0.018188465599183908);
   const double sum824 = (sum820 + sum823);
   const double sum827 = (rule2 ? -0.009389180394295385 : 0.017680439169619252);
   const double sum828 = (sum824 + sum827);
   const double sum831 = (rule2 ? -0.009314642506005532 : 0.017558118523136095);
   const double sum832 = (sum828 + sum831);
   const double sum835 = (rule5 ? -0.013293474776115984 : 0.012054941843850597);
   const double sum836 = (sum832 + sum835);
   const double sum839 = (rule2 ? -0.009029805767394511 : 0.017100848530840963);
   const double sum840 = (sum836 + sum839);
   const double sum843 = (rule5 ? -0.012798736715857312 : 0.011636644976797042);
   const double sum844 = (sum840 + sum843);
   const double sum847 = (rule395 ? -0.010686627822117089 : 0.013897035293915833);
   const double sum848 = (sum844 + sum847);
   const double sum851 = (rule2 ? -0.008679984036957624 : 0.01649550006518802);
   const double sum852 = (sum848 + sum851);
   const bool rule854 = (0.55958937 < features[0]);
   const double sum857 = (rule854 ? 0.013650108038219767 : -0.010321350911125309);
   const double sum858 = (sum852 + sum857);
   const double sum861 = (rule2 ? -0.008604559420147852 : 0.016367205975300985);
   const double sum862 = (sum858 + sum861);
   const double sum865 = (rule395 ? -0.010433822710012967 : 0.013639475720044395);
   const double sum866 = (sum862 + sum865);
   const bool rule868 = (0.0 < features[10]);
   const double sum871 = (rule868 ? 0.010609740358368848 : -0.013380898938234312);
   const double sum872 = (sum866 + sum871);
   const bool rule875 = (0.003241135 < features[6]);
   const double sum878 = (rule875 ? -0.009220570394912777 : 0.014745584638036408);
   const double sum879 = (sum872 + sum878);
   const double sum882 = (rule2 ? -0.00840444712159583 : 0.01601965646638377);
   const double sum883 = (sum879 + sum882);
   const double sum886 = (rule395 ? -0.010155298317050207 : 0.013289334162672152);
   const double sum887 = (sum883 + sum886);
   const double sum890 = (rule5 ? -0.012110529432350655 : 0.011060532550302357);
   const double sum891 = (sum887 + sum890);
   const double sum894 = (rule2 ? -0.008300573557735539 : 0.015825370899656365);
   const double sum895 = (sum891 + sum894);
   const double sum898 = (rule395 ? -0.010163837059509687 : 0.0132370648089337);
   const double sum899 = (sum895 + sum898);
   const double sum902 = (rule2 ? -0.008181464477768392 : 0.015674965925064253);
   const double sum903 = (sum899 + sum902);
   const double sum906 = (rule395 ? -0.010013646726569375 : 0.013037329461243636);
   const double sum907 = (sum903 + sum906);
   const double sum910 = (rule868 ? 0.010005778024725614 : -0.012558199888529093);
   const double sum911 = (sum907 + sum910);
   const double sum914 = (rule2 ? -0.0080197536468667 : 0.015385266544209332);
   const double sum915 = (sum911 + sum914);
   const double sum916 = (sum915 + sum457);
   const double sum919 = (rule2 ? -0.00802619161357513 : 0.015410712574418187);
   const double sum920 = (sum916 + sum919);
   const bool rule923 = (0.03546618 < features[4]);
   const double sum926 = (rule923 ? -0.011939167535699832 : 0.010498491033931894);
   const double sum927 = (sum920 + sum926);
   const double sum930 = (rule2 ? -0.008020693234128167 : 0.015349523062669672);
   const double sum931 = (sum927 + sum930);
   const double sum934 = (rule395 ? -0.009571923043135894 : 0.012487073781293436);
   const double sum935 = (sum931 + sum934);
   const double sum938 = (rule5 ? -0.011562904016531404 : 0.010570639187425955);
   const double sum939 = (sum935 + sum938);
   const double sum942 = (rule923 ? -0.011560955396309412 : 0.010154718730010224);
   const double sum943 = (sum939 + sum942);
   const double sum946 = (rule2 ? -0.007727471315382145 : 0.014824143512606969);
   const double sum947 = (sum943 + sum946);
   const double sum950 = (rule2 ? -0.00780051023688912 : 0.014962818357607217);
   const double sum951 = (sum947 + sum950);
   const double sum954 = (rule395 ? -0.009432556106931436 : 0.01225533937982211);
   const double sum955 = (sum951 + sum954);
   const double sum958 = (rule5 ? -0.011289048673274139 : 0.010309714702756427);
   const double sum959 = (sum955 + sum958);
   const double sum960 = (sum959 + sum501);
   const double sum963 = (rule2 ? -0.007778708437855355 : 0.014935772946017624);
   const double sum964 = (sum960 + sum963);
   const double sum967 = (rule923 ? -0.011490601702662931 : 0.010035735577097103);
   const double sum968 = (sum964 + sum967);
   const double sum971 = (rule2 ? -0.007675494840340732 : 0.01473275343292457);
   const double sum972 = (sum968 + sum971);
   const double sum975 = (rule868 ? 0.009404922904303671 : -0.0118221850730608);
   const double sum976 = (sum972 + sum975);
   const double sum979 = (rule395 ? -0.00919131597076771 : 0.011854728996180123);
   const double sum980 = (sum976 + sum979);
   const double sum983 = (rule2 ? -0.007581796837420578 : 0.014600380524308305);
   const double sum984 = (sum980 + sum983);
   const double sum987 = (rule923 ? -0.01113750683656338 : 0.009704571271203617);
   const double sum988 = (sum984 + sum987);
   const double sum989 = (sum988 + sum509);
   const double sum992 = (rule2 ? -0.00747958222663714 : 0.014409197259544523);
   const double sum993 = (sum989 + sum992);
   const double sum996 = (rule5 ? -0.010797039834405756 : 0.009849946403677255);
   const double sum997 = (sum993 + sum996);
   const double sum1000 = (rule2 ? -0.0074778428042074924 : 0.014396553951817334);
   const double sum1001 = (sum997 + sum1000);
   const bool rule1004 = (0.566056975 < features[3]);
   const double sum1007 = (rule1004 ? -0.012905498276299693 : 0.008579874709693255);
   const double sum1008 = (sum1001 + sum1007);
   const double sum1011 = (rule923 ? -0.01117378901295095 : 0.009666176454588851);
   const double sum1012 = (sum1008 + sum1011);
   const double sum1015 = (rule2 ? -0.007504184456723732 : 0.014379273228331744);
   const double sum1016 = (sum1012 + sum1015);
   const double sum1019 = (rule395 ? -0.009048075458448553 : 0.011586120973736678);
   const double sum1020 = (sum1016 + sum1019);
   const double sum1023 = (rule2 ? -0.00740660175080395 : 0.01429324253200786);
   const double sum1024 = (sum1020 + sum1023);
   const double sum1027 = (rule1004 ? -0.012735268565885215 : 0.008499627327998693);
   const double sum1028 = (sum1024 + sum1027);
   const double sum1031 = (rule868 ? 0.009094097002649742 : -0.01150935325042049);
   const double sum1032 = (sum1028 + sum1031);
   const double sum1033 = (sum1032 + sum562);
   const double sum1036 = (rule2 ? -0.007266756905475226 : 0.01400602944940817);
   const double sum1037 = (sum1033 + sum1036);
   const double sum1040 = (rule923 ? -0.010913502028804912 : 0.009415719993349655);
   const double sum1041 = (sum1037 + sum1040);
   const double sum1044 = (rule1004 ? -0.012320192831034507 : 0.008180261862512282);
   const double sum1045 = (sum1041 + sum1044);
   return sum1045;
}


// MoonDog 4.40 incremental entry filters.
// Entry-quality feature assembly and liquidity observations.
// Rates, pivot and price units belong to the current strategy candidate.
// No order sending, platform settings or network operations are performed here.

struct MoonLiquidityObservation
{
   int score;
   int touches;
   int rejections;
   int spanBars;
};

int MoonEffectiveLiquidityMode(const int setup,const int requestedMode)
{
   return (setup==6 || setup==7) ? 3 : requestedMode;
}

bool EvaluateMoonLiquidityPool(const MqlRates &bars[],const int searchDepth,
                              const bool buy,const double pivot,const double pipUnit,
                              const double rawPoint,const double tolerancePips,
                              const double rejectionWickPips,const int minimumScore,
                              const int effectiveMode,MoonLiquidityObservation &observation)
{
   // Off leaves the last observed statistics unchanged.
   if(effectiveMode==0) return true;
   observation.score=0;
   observation.touches=0;
   observation.rejections=0;
   observation.spanBars=0;
   const int count=ArraySize(bars);
   if(pipUnit>0.0 && count>=3)
   {
      const int depth=MathMin(searchDepth,count-1);
      const double tolerance=tolerancePips*10.0*pipUnit;
      const double minimumWick=10.0*rejectionWickPips*pipUnit;
      int newest=INT_MAX,oldest=-1;
      for(int shift=1;shift<=depth;shift++)
      {
         const double level=buy ? bars[shift].high : bars[shift].low;
         if(MathAbs(level-pivot)>tolerance) continue;
         newest=MathMin(newest,shift);
         oldest=MathMax(oldest,shift);
         observation.touches++;
         const double wick=buy ? bars[shift].high-MathMax(bars[shift].open,bars[shift].close)
                               : MathMin(bars[shift].open,bars[shift].close)-bars[shift].low;
         const bool closesInside=buy ? bars[shift].close<pivot : bars[shift].close>pivot;
         if(closesInside && minimumWick<=0.5*rawPoint+wick) observation.rejections++;
      }
      if(newest!=INT_MAX && oldest>=newest) observation.spanBars=oldest-newest;
      const int touches=observation.touches;
      int base=touches>=4 ? 80 : touches==3 ? 70 : touches==2 ? 55 : touches==1 ? 20 : 0;
      const int rejectionPoints=5*MathMin(observation.rejections,2);
      const int spanPoints=observation.spanBars>=5 ? 10 : 0;
      observation.score=MathMin(100,base+rejectionPoints+spanPoints);
   }
   if(effectiveMode==2) return observation.score>=minimumScore;
   if(effectiveMode==3) return observation.score<minimumScore;
   return true; // Shadow records the calculation but does not block entries.
}

struct MoonEntryQualitySnapshot
{
   bool ready;
   double primaryMean;
   double primaryDeviation;
   double primaryScore;
   double consensusMean;
   double consensusDeviation;
   double consensusScore;
   double modelFeatures[18];
};

void ClearMoonEntryQualitySnapshot(MoonEntryQualitySnapshot &snapshot)
{
   snapshot.ready=false;
   snapshot.primaryMean=-999.0;
   snapshot.primaryDeviation=-999.0;
   snapshot.primaryScore=-999.0;
   snapshot.consensusMean=-999.0;
   snapshot.consensusDeviation=-999.0;
   snapshot.consensusScore=-999.0;
   ArrayInitialize(snapshot.modelFeatures,-999.0);
}

// Call only on the successful 2x ONNX acceptance path. Reset before every new model evaluation.
void SaveMoonEntryQualitySnapshot(const MQLumeModelResult &result,MoonEntryQualitySnapshot &snapshot)
{
   snapshot.primaryMean=NormalizeDouble(result.primaryMean,8);
   snapshot.primaryDeviation=NormalizeDouble(result.primaryDeviation,8);
   snapshot.primaryScore=NormalizeDouble(result.primaryScore,8);
   snapshot.consensusMean=NormalizeDouble(result.consensusMean,8);
   snapshot.consensusDeviation=NormalizeDouble(result.consensusDeviation,8);
   snapshot.consensusScore=NormalizeDouble(result.consensusScore,8);
   for(int i=0;i<18;i++) snapshot.modelFeatures[i]=NormalizeDouble((double)result.features[i],8);
   snapshot.ready=true;
}

bool MoonEntryQualityApplies(const int module,const int setup,const bool enabled,const bool orbitEnabled)
{
   if(setup!=6 && setup!=7 && !enabled) return false;
   if(module>=5 && module<=8)
   {
      if(module!=5) return false;
      if(setup!=6 && !orbitEnabled) return false;
   }
   return true;
}

double MoonEntryQualityMinimum(const int module,const int setup,const bool strictEclipse)
{
   if(module==4 && (setup==6 || setup==7 || strictEclipse)) return 0.8;
   return 0.55;
}

bool EvaluateMoonEntryQuality(const int module,const int setup,const bool enabled,
                             const bool strictEclipse,const bool orbitEnabled,
                             const double pivot,const double entry,const double effectiveStopDistance,
                             const MoonEntryQualitySnapshot &snapshot,double &probability)
{
   probability=-999.0;
   if(!MoonEntryQualityApplies(module,setup,enabled,orbitEnabled)) return true;
   if(!snapshot.ready || module<0 || module>5 || effectiveStopDistance<=1e-9) return false;
   double features[23];
   features[0]=snapshot.primaryMean;
   features[1]=snapshot.primaryDeviation;
   features[2]=snapshot.primaryScore;
   features[3]=snapshot.consensusMean;
   features[4]=snapshot.consensusDeviation;
   features[5]=snapshot.consensusScore;
   features[6]=NormalizeDouble(MathAbs(snapshot.primaryMean-snapshot.consensusMean),8);
   for(int i=5;i<18;i++) features[i+2]=snapshot.modelFeatures[i];
   features[20]=NormalizeDouble(pivot,8);
   features[21]=NormalizeDouble(entry,8);
   features[22]=effectiveStopDistance;
   const double margin=module==5 ? MoonQualityOrbitMargin(features) : MoonQualityCoreMargin(features);
   if(margin>=0.0) probability=1.0/(MathExp(-margin)+1.0);
   else { const double e=MathExp(margin); probability=e/(e+1.0); }
   return probability+1e-12>=MoonEntryQualityMinimum(module,setup,strictEclipse);
}

long mqlumePrimaryHandle=INVALID_HANDLE;
long mqlumeConsensusHandle=INVALID_HANDLE;
bool mqlumeModelsReady=false;

void ReleaseMQLumeModels()
{
   if(mqlumePrimaryHandle!=INVALID_HANDLE) OnnxRelease(mqlumePrimaryHandle);
   if(mqlumeConsensusHandle!=INVALID_HANDLE) OnnxRelease(mqlumeConsensusHandle);
   mqlumePrimaryHandle=INVALID_HANDLE;
   mqlumeConsensusHandle=INVALID_HANDLE;
   mqlumeModelsReady=false;
}

bool AggregateMQLumePredictions(const vectorf &values,double &mean,double &deviation)
{
   mean=0.0;
   deviation=0.0;
   if(values.Size()!=9) return false;
   for(int i=0;i<9;i++)
   {
      double value=(double)values[i];
      if(value<0.0 || value>1.0 || !MathIsValidNumber(value)) return false;
      mean+=value;
   }
   mean/=9.0;
   double variance=0.0;
   for(int i=8;i>=0;i--)
   {
      double difference=(double)values[i]-mean;
      variance+=difference*difference;
   }
   deviation=MathSqrt(variance/9.0);
   return MathIsValidNumber(deviation);
}

bool InitializeMQLumeModels()
{
   ReleaseMQLumeModels();
   ResetLastError();
   mqlumePrimaryHandle=OnnxCreateFromBuffer(mqlumePrimaryBytes,ONNX_USE_CPU_ONLY);
   if(mqlumePrimaryHandle==INVALID_HANDLE) return false;
   mqlumeConsensusHandle=OnnxCreateFromBuffer(mqlumeConsensusBytes,ONNX_USE_CPU_ONLY);
   if(mqlumeConsensusHandle==INVALID_HANDLE)
   {
      ReleaseMQLumeModels();
      return false;
   }
   const long inputShape[2]={1,18};
   const long outputShape[2]={1,9};
   if(!OnnxSetInputShape(mqlumePrimaryHandle,0,inputShape) ||
      !OnnxSetOutputShape(mqlumePrimaryHandle,0,outputShape) ||
      !OnnxSetInputShape(mqlumeConsensusHandle,0,inputShape) ||
      !OnnxSetOutputShape(mqlumeConsensusHandle,0,outputShape))
   {
      ReleaseMQLumeModels();
      return false;
   }
   const float referenceFeatures[18]={(float)0.0,(float)0.0,(float)0.0,(float)0.0,(float)1.0,(float)-1.0,(float)-0.5,(float)-0.8660253882408142,(float)0.9749279022216797,(float)-0.22252093255519867,(float)0.176705002784729,(float)0.10834600031375885,(float)0.1581369936466217,(float)1.0710079669952393,(float)0.5519970059394836,(float)0.04907400161027908,(float)3.9849870204925537,(float)1.5247869491577148};
   vectorf featureProbe(18),primary(9),consensus(9);
   for(int i=0;i<18;i++) featureProbe[i]=referenceFeatures[i];
   double primaryMean,primaryDeviation,consensusMean,consensusDeviation;
   bool valid=OnnxRun(mqlumePrimaryHandle,ONNX_NO_CONVERSION,featureProbe,primary) &&
              OnnxRun(mqlumeConsensusHandle,ONNX_NO_CONVERSION,featureProbe,consensus) &&
              AggregateMQLumePredictions(primary,primaryMean,primaryDeviation) &&
              AggregateMQLumePredictions(consensus,consensusMean,consensusDeviation);
   if(valid)
      valid=MathAbs(primaryMean-0.44308578)<=0.00002 &&
            MathAbs(primaryDeviation-0.02864060)<=0.00002 &&
            MathAbs(consensusMean-0.45247273)<=0.00002 &&
            MathAbs(consensusDeviation-0.03099993)<=0.00002;
   if(!valid)
   {
      ReleaseMQLumeModels();
      return false;
   }
   mqlumeModelsReady=true;
   return true;
}

int MQLumeClosedBarShift(const ENUM_TIMEFRAMES timeframe,const datetime signalTime)
{
   int shift=iBarShift(_Symbol,timeframe,signalTime,false);
   return shift<0 ? -1 : shift+1;
}

bool MQLumeReadClosedCloses(const ENUM_TIMEFRAMES timeframe,const datetime signalTime,
                           const int count,double &closes[])
{
   int shift=MQLumeClosedBarShift(timeframe,signalTime);
   if(shift<0) return false;
   ArraySetAsSeries(closes,true);
   return CopyClose(_Symbol,timeframe,shift,count,closes)>=count;
}

double MQLumeMeanTrueRange(const ENUM_TIMEFRAMES timeframe,const datetime signalTime)
{
   int shift=MQLumeClosedBarShift(timeframe,signalTime);
   if(shift<0) return -1.0;
   MqlRates bars[];
   ArraySetAsSeries(bars,true);
   if(CopyRates(_Symbol,timeframe,shift,15,bars)<15) return -1.0;
   double total=0.0;
   for(int i=0;i<14;i++)
   {
      double gaps=MathMax(MathAbs(bars[i].high-bars[i+1].close),
                          MathAbs(bars[i].low-bars[i+1].close));
      total+=MathMax(bars[i].high-bars[i].low,gaps);
   }
   return total/14.0;
}

double MQLumeDailyEfficiency(const datetime signalTime,const int periods)
{
   double closes[];
   if(!MQLumeReadClosedCloses(PERIOD_D1,signalTime,periods+1,closes)) return -1.0;
   double path=0.0;
   for(int i=0;i<periods;i++) path+=MathAbs(closes[i]-closes[i+1]);
   return path>0.0 ? MathAbs(closes[0]-closes[periods])/path : 0.0;
}

double MQLumeRangePercent(const ENUM_TIMEFRAMES timeframe,const datetime signalTime)
{
   double closes[];
   if(!MQLumeReadClosedCloses(timeframe,signalTime,1,closes) || closes[0]<=0.0) return -1.0;
   double range=MQLumeMeanTrueRange(timeframe,signalTime);
   return range>=0.0 ? range*100.0/closes[0] : -1.0;
}

double MQLumeDirectionalDisplacement(const ENUM_TIMEFRAMES timeframe,const datetime signalTime,
                                     const int periods,const bool buy)
{
   double closes[];
   if(!MQLumeReadClosedCloses(timeframe,signalTime,periods+1,closes)) return -999.0;
   double range=MQLumeMeanTrueRange(timeframe,signalTime);
   if(range<=0.0) return -999.0;
   double difference=closes[0]-closes[periods];
   return (buy ? difference : -difference)/range;
}

bool BuildMQLumeFeatures(const MQLumeModelRequest &request,vectorf &features)
{
   if(request.module<0 || request.module>=9 || request.signalTime<1 || request.entryPrice<=0.0)
      return false;
   MqlDateTime time;
   if(!TimeToStruct(request.signalTime,time)) return false;
   double measures[8];
   measures[0]=MQLumeDailyEfficiency(request.signalTime,5);
   measures[1]=MQLumeDailyEfficiency(request.signalTime,20);
   measures[2]=MQLumeRangePercent(PERIOD_H1,request.signalTime);
   measures[3]=MQLumeRangePercent(PERIOD_D1,request.signalTime);
   measures[4]=MQLumeDirectionalDisplacement(PERIOD_D1,request.signalTime,5,request.buy);
   measures[5]=MQLumeDirectionalDisplacement(PERIOD_H1,request.signalTime,12,request.buy);
   measures[6]=-999.0;
   measures[7]=-999.0;
   double closes[];
   if(MQLumeReadClosedCloses(PERIOD_H1,request.signalTime,50,closes))
   {
      double total=0.0;
      for(int i=0;i<50;i++) total+=closes[i];
      double range=MQLumeMeanTrueRange(PERIOD_H1,request.signalTime);
      if(range>0.0)
      {
         double difference=total/-50.0+closes[0];
         measures[6]=(request.buy ? difference : -difference)/range;
      }
   }
   if(MQLumeReadClosedCloses(PERIOD_H1,request.signalTime,1,closes))
   {
      double range=MQLumeMeanTrueRange(PERIOD_H1,request.signalTime);
      if(range>0.0)
         measures[7]=(request.buy ? request.entryPrice-closes[0] : closes[0]-request.entryPrice)/range;
   }
   for(int i=0;i<8;i++)
      if(!MathIsValidNumber(measures[i]) || MathAbs(measures[i])>=100.0) return false;
   if(measures[0]<0.0 || measures[1]<0.0 || measures[2]<=0.0 || measures[3]<=0.0) return false;
   features.Resize(18);
   features.Fill(0.0f);
   int slot=request.module<5 ? request.module : 0;
   if(request.coreSlot>=0 && request.coreSlot<5) slot=request.coreSlot;
   features[slot]=1.0f;
   features[5]=request.buy ? 1.0f : -1.0f;
   const double fullTurn=6.283185307179586;
   features[6]=(float)MathSin(time.hour*fullTurn/24.0);
   features[7]=(float)MathCos(time.hour*fullTurn/24.0);
   features[8]=(float)MathSin(time.day_of_week*fullTurn/7.0);
   features[9]=(float)MathCos(time.day_of_week*fullTurn/7.0);
   for(int i=0;i<8;i++) features[i+10]=(float)measures[i];
   return true;
}

void ResetMQLumeModelResult(MQLumeModelResult &result)
{
   result.reason=MQLumeModelsUnavailable;
   result.primaryMean=-999.0;
   result.primaryDeviation=-999.0;
   result.primaryScore=-999.0;
   result.consensusMean=-999.0;
   result.consensusDeviation=-999.0;
   result.consensusScore=-999.0;
   ArrayInitialize(result.features,-999.0f);
   ArrayInitialize(result.primaryProbabilities,-999.0f);
   ArrayInitialize(result.consensusProbabilities,-999.0f);
}

void CopyMQLumeModelSnapshot(const vectorf &values,float &snapshot[],const int count)
{
   if(values.Size()!=(ulong)count) return;
   for(int i=0;i<count;i++) snapshot[i]=values[i];
}

bool MQLumeAiModeUsesFilter(const int mode)
{
   return mode==MQLumeAi_Conservative || mode==MQLumeAi_MoreTrades;
}

bool EvaluateMQLumeModels(const MQLumeModelRequest &request,const bool filterEnabled,
                          const bool collectRejectedConsensus,MQLumeModelResult &result)
{
   ResetMQLumeModelResult(result);
   if(!filterEnabled)
   {
      result.reason=MQLumeModelsBypassed;
      return true;
   }
   if(!mqlumeModelsReady || mqlumePrimaryHandle==INVALID_HANDLE ||
      mqlumeConsensusHandle==INVALID_HANDLE) return false;
   vectorf features(18),primary(9),consensus(9);
   features.Fill(-999.0f);
   primary.Fill(-999.0f);
   consensus.Fill(-999.0f);
   bool featuresBuilt=BuildMQLumeFeatures(request,features);
   CopyMQLumeModelSnapshot(features,result.features,18);
   if(!featuresBuilt)
   {
      result.reason=MQLumeFeaturesUnavailable;
      return false;
   }
   bool primaryRan=OnnxRun(mqlumePrimaryHandle,ONNX_NO_CONVERSION,features,primary);
   CopyMQLumeModelSnapshot(primary,result.primaryProbabilities,9);
   if(!primaryRan)
   {
      result.reason=MQLumePrimaryRunFailed;
      return false;
   }
   if(!AggregateMQLumePredictions(primary,result.primaryMean,result.primaryDeviation))
   {
      result.reason=MQLumeOutputInvalid;
      return false;
   }
   result.primaryScore=result.primaryMean-0.25*result.primaryDeviation;
   if(result.primaryScore<request.primaryThreshold)
   {
      result.reason=MQLumePrimaryRejected;
      if(collectRejectedConsensus)
      {
         bool consensusRan=OnnxRun(mqlumeConsensusHandle,ONNX_NO_CONVERSION,features,consensus);
         CopyMQLumeModelSnapshot(consensus,result.consensusProbabilities,9);
         double mean,deviation;
         if(consensusRan && AggregateMQLumePredictions(consensus,mean,deviation))
         {
            result.consensusMean=mean;
            result.consensusDeviation=deviation;
            result.consensusScore=mean;
         }
      }
      return false;
   }
   bool consensusRan=OnnxRun(mqlumeConsensusHandle,ONNX_NO_CONVERSION,features,consensus);
   CopyMQLumeModelSnapshot(consensus,result.consensusProbabilities,9);
   if(!consensusRan)
   {
      result.reason=MQLumeConsensusRunFailed;
      return false;
   }
   if(!AggregateMQLumePredictions(consensus,result.consensusMean,result.consensusDeviation))
   {
      result.reason=MQLumeOutputInvalid;
      return false;
   }
   result.consensusScore=result.consensusMean;
   result.reason=result.consensusScore>=request.consensusThreshold ? MQLumeModelAccepted : MQLumeConsensusRejected;
   return result.reason==MQLumeModelAccepted;
}

double MQLumeAdaptiveSizeMultiplier(const bool enabled,const int aiMode,const int sizingMode,
                                     const double primaryScore,const double consensusScore,
                                     const double trigger=0.577811425,
                                     const double baseMultiplier=1.0,const double boostedMultiplier=1.5)
{
   if(enabled && MQLumeAiModeUsesFilter(aiMode) && sizingMode!=MQLumeSizing_Fixed && sizingMode!=MQLumeSizing_Growth && sizingMode!=MQLumeSizing_Auto &&
      (primaryScore+consensusScore)*0.5>=trigger) return boostedMultiplier;
   return baseMultiplier;
}

struct MQLumeCandidateContext
{
   bool valid;
   ulong candidateHigh;
   ulong candidateLow;
   long timeMilliseconds;
   datetime decisionTime;
   datetime refreshBar;
   datetime expiration;
   double pivot;
   double stopLoss;
   double takeProfit;
   double bid;
   double ask;
};

struct MQLumeCandidateRecord
{
   MQLumeCandidateContext context;
   MQLumeModelRequest request;
   MQLumeModelResult result;
   double lot;
   ulong inferenceMicroseconds;
};

struct MQLumeCandidateLogState
{
   bool active;
   bool researcherInstrumentation;
   bool fault;
   bool handleOpen;
   int handle;
   int fileSlot;
   long writtenBytes;
   datetime lastFlush;
   ulong sessionId;
   ulong scopeId;
   string buildId;
   string folder;
   int count;
   int seenCount;
   int nextSeen;
   ulong dropped;
};

MQLumeCandidateLogState mqlumeCandidateLog;
MQLumeCandidateRecord mqlumeCandidateQueue[64];
ulong mqlumeSeenCandidateHigh[512],mqlumeSeenCandidateLow[512];

string MQLumeCandidateCsvHeader()
{
   return "schema,record_id,session_id,time_msc,candidate_hi,candidate_lo,scope_id,build_id,feature_schema,module,side,decision_time,refresh_bar,expiration,pivot,entry,sl,tp,bid,ask,spread,lot,decision,primary_threshold,primary_penalty,primary_mean,primary_std,primary_quality,p00,p01,p02,p03,p04,p05,p06,p07,p08,consensus_threshold,consensus_penalty,consensus_mean,consensus_std,consensus_quality,c00,c01,c02,c03,c04,c05,c06,c07,c08,model_disagreement,inference_us,f00,f01,f02,f03,f04,f05,f06,f07,f08,f09,f10,f11,f12,f13,f14,f15,f16,f17,crc32";
}

string MQLumeCandidateModuleCode(const int module)
{
   const string codes[9]={"MNV","MAP","MZN","MPL","MEC","MOR","MHA","MTI","MCO"};
   return module>=0 && module<9 ? codes[module] : "UNKNOWN";
}

string MQLumeModelDecisionText(const MQLumeModelDecision decision)
{
   switch(decision)
   {
      case MQLumeModelAccepted: return "ACCEPTED";
      case MQLumePrimaryRejected: return "VETO_PRIMARY";
      case MQLumeConsensusRejected: return "VETO_CONSENSUS";
      case MQLumeModelsUnavailable: return "ONNX_NOT_READY";
      case MQLumeFeaturesUnavailable: return "FEATURE_ERROR";
      case MQLumePrimaryRunFailed: return "PRIMARY_INFERENCE_ERROR";
      case MQLumeConsensusRunFailed: return "CONSENSUS_INFERENCE_ERROR";
      case MQLumeOutputInvalid: return "MODEL_OUTPUT_ERROR";
      case MQLumeModelsBypassed: return "BYPASS";
   }
   return "UNKNOWN";
}

string MQLumeCsvNumber(const double value)
{
   return MathIsValidNumber(value) ? DoubleToString(value,8) : "nan";
}

void AppendMQLumeCsvNumber(string &row,const double value)
{
   row+=","+MQLumeCsvNumber(value);
}

int MQLumeCsvChecksum(const string row)
{
   uint crc=0xffffffff;
   for(int i=0;i<StringLen(row);i++)
   {
      crc^=(uint)(StringGetCharacter(row,i)&0xff);
      for(int bit=0;bit<8;bit++) crc=(crc>>1)^((crc&1)!=0 ? (uint)0xedb88320 : (uint)0);
   }
   return (int)~crc;
}

string RenderMQLumeCandidateCsv(const MQLumeCandidateRecord &record,long &sharedRecordId)
{
   sharedRecordId++;
   string row="MDT2_CANDIDATE_V1,"+StringFormat("%I64d",sharedRecordId);
   row+=","+StringFormat("%I64u",mqlumeCandidateLog.sessionId);
   row+=","+StringFormat("%I64d",record.context.timeMilliseconds);
   row+=","+StringFormat("%I64u",record.context.candidateHigh);
   row+=","+StringFormat("%I64u",record.context.candidateLow);
   row+=","+StringFormat("%I64u",mqlumeCandidateLog.scopeId);
   row+=","+mqlumeCandidateLog.buildId+",MQLUME_5_18_V1";
   row+=","+MQLumeCandidateModuleCode(record.request.module);
   row+=","+IntegerToString(record.request.buy ? 1 : -1);
   row+=","+IntegerToString((int)record.context.decisionTime);
   row+=","+IntegerToString((int)record.context.refreshBar);
   row+=","+IntegerToString((int)record.context.expiration);
   AppendMQLumeCsvNumber(row,record.context.pivot);
   AppendMQLumeCsvNumber(row,record.request.entryPrice);
   AppendMQLumeCsvNumber(row,record.context.stopLoss);
   AppendMQLumeCsvNumber(row,record.context.takeProfit);
   AppendMQLumeCsvNumber(row,record.context.bid);
   AppendMQLumeCsvNumber(row,record.context.ask);
   AppendMQLumeCsvNumber(row,record.context.ask-record.context.bid);
   AppendMQLumeCsvNumber(row,record.lot);
   row+=","+MQLumeModelDecisionText(record.result.reason);
   AppendMQLumeCsvNumber(row,record.request.primaryThreshold);
   AppendMQLumeCsvNumber(row,0.25);
   AppendMQLumeCsvNumber(row,record.result.primaryMean);
   AppendMQLumeCsvNumber(row,record.result.primaryDeviation);
   AppendMQLumeCsvNumber(row,record.result.primaryScore);
   for(int i=0;i<9;i++) AppendMQLumeCsvNumber(row,(double)record.result.primaryProbabilities[i]);
   AppendMQLumeCsvNumber(row,record.request.consensusThreshold);
   AppendMQLumeCsvNumber(row,0.0);
   AppendMQLumeCsvNumber(row,record.result.consensusMean);
   AppendMQLumeCsvNumber(row,record.result.consensusDeviation);
   AppendMQLumeCsvNumber(row,record.result.consensusScore);
   for(int i=0;i<9;i++) AppendMQLumeCsvNumber(row,(double)record.result.consensusProbabilities[i]);
   AppendMQLumeCsvNumber(row,MathAbs(record.result.primaryMean-record.result.consensusMean));
   row+=","+StringFormat("%I64u",record.inferenceMicroseconds);
   for(int i=0;i<18;i++) AppendMQLumeCsvNumber(row,(double)record.result.features[i]);
   return row+","+IntegerToString(MQLumeCsvChecksum(row))+"\r\n";
}

string MQLumeCandidateLogPath(const int slot)
{
   return mqlumeCandidateLog.folder+"\\MDT2_candidate_"+StringFormat("%02d",slot)+".csv";
}

bool OpenMQLumeCandidateLogFile(const bool initial)
{
   const long capacity=4194304;
   int slot=(mqlumeCandidateLog.fileSlot+1)%4;
   if(initial)
   {
      slot=-1;
      long newest=0;
      for(int i=0;i<4;i++)
      {
         string path=MQLumeCandidateLogPath(i);
         if(!FileIsExist(path)) continue;
         int reader=FileOpen(path,FILE_READ|FILE_BIN|FILE_SHARE_READ|FILE_SHARE_WRITE);
         if(reader==INVALID_HANDLE) continue;
         long size=(long)FileSize(reader);
         FileClose(reader);
         if(size<0 || size>=capacity) continue;
         long modified=FileGetInteger(path,FILE_MODIFY_DATE);
         if(slot<0 || newest<=modified)
         {
            newest=modified;
            slot=i;
         }
      }
      if(slot<0)
      {
         for(int i=0;i<4;i++)
            if(!FileIsExist(MQLumeCandidateLogPath(i))) { slot=i; break; }
         if(slot<0) slot=0;
      }
   }
   string path=MQLumeCandidateLogPath(slot);
   if(!initial && FileIsExist(path) && !FileDelete(path)) return false;
   int handle=FileOpen(path,FILE_READ|FILE_WRITE|FILE_TXT|FILE_ANSI|FILE_SHARE_READ,0,CP_UTF8);
   if(handle==INVALID_HANDLE) return false;
   FileSeek(handle,0,SEEK_END);
   long size=(long)FileSize(handle);
   if(size==0)
   {
      uint written=FileWriteString(handle,MQLumeCandidateCsvHeader()+"\r\n");
      if(written==0) { FileClose(handle); return false; }
      size=(long)written;
   }
   mqlumeCandidateLog.handle=handle;
   mqlumeCandidateLog.handleOpen=true;
   mqlumeCandidateLog.fileSlot=slot;
   mqlumeCandidateLog.writtenBytes=size;
   mqlumeCandidateLog.lastFlush=TimeLocal();
   return true;
}

void CloseMQLumeCandidateLog()
{
   if(mqlumeCandidateLog.handleOpen && mqlumeCandidateLog.handle!=INVALID_HANDLE)
   {
      FileFlush(mqlumeCandidateLog.handle);
      FileClose(mqlumeCandidateLog.handle);
   }
   mqlumeCandidateLog.handle=INVALID_HANDLE;
   mqlumeCandidateLog.handleOpen=false;
   mqlumeCandidateLog.active=false;
}

bool InitializeMQLumeCandidateLog(const bool requested,const ulong sessionId,const ulong scopeId,
                                   const string buildId,const bool researcherInstrumentation=false)
{
   CloseMQLumeCandidateLog();
   ZeroMemory(mqlumeCandidateLog);
   mqlumeCandidateLog.handle=INVALID_HANDLE;
   mqlumeCandidateLog.researcherInstrumentation=researcherInstrumentation;
   mqlumeCandidateLog.sessionId=sessionId;
   mqlumeCandidateLog.scopeId=scopeId;
   mqlumeCandidateLog.buildId=buildId;
   mqlumeCandidateLog.folder=researcherInstrumentation ? "MQLumeResearchTelemetry421" : "MQLumeTelemetry421";
   if(!requested || (!researcherInstrumentation &&
      (MQLInfoInteger(MQL_TESTER) || MQLInfoInteger(MQL_OPTIMIZATION)))) return true;
   FolderCreate(mqlumeCandidateLog.folder);
   mqlumeCandidateLog.active=OpenMQLumeCandidateLogFile(true);
   mqlumeCandidateLog.fault=!mqlumeCandidateLog.active;
   return mqlumeCandidateLog.active;
}

bool MQLumeCandidateWasLogged(const ulong high,const ulong low)
{
   for(int i=0;i<mqlumeCandidateLog.seenCount;i++)
      if(mqlumeSeenCandidateHigh[i]==high && mqlumeSeenCandidateLow[i]==low) return true;
   return false;
}

bool QueueMQLumeCandidateLog(const MQLumeCandidateContext &context,const MQLumeModelRequest &request,
                             const MQLumeModelResult &result,const ulong inferenceMicroseconds)
{
   if(!mqlumeCandidateLog.active || !context.valid ||
      MQLumeCandidateWasLogged(context.candidateHigh,context.candidateLow)) return false;
   if(mqlumeCandidateLog.count>=64)
   {
      mqlumeCandidateLog.dropped++;
      mqlumeCandidateLog.fault=true;
      return false;
   }
   int index=mqlumeCandidateLog.count++;
   mqlumeCandidateQueue[index].context=context;
   mqlumeCandidateQueue[index].request=request;
   mqlumeCandidateQueue[index].result=result;
   mqlumeCandidateQueue[index].lot=0.0;
   mqlumeCandidateQueue[index].inferenceMicroseconds=inferenceMicroseconds;
   int seen=mqlumeCandidateLog.seenCount<512 ? mqlumeCandidateLog.seenCount++ : mqlumeCandidateLog.nextSeen;
   mqlumeSeenCandidateHigh[seen]=context.candidateHigh;
   mqlumeSeenCandidateLow[seen]=context.candidateLow;
   if(mqlumeCandidateLog.seenCount>=512) mqlumeCandidateLog.nextSeen=(seen+1)%512;
   BeginMQLumeRejectedShadow(context,request,result);
   return true;
}

bool FlushMQLumeCandidateLog(long &sharedRecordId)
{
   if(mqlumeCandidateLog.count==0) return true;
   if(!mqlumeCandidateLog.active || mqlumeCandidateLog.handle==INVALID_HANDLE) return false;
   string batch="";
   for(int i=0;i<mqlumeCandidateLog.count;i++) batch+=RenderMQLumeCandidateCsv(mqlumeCandidateQueue[i],sharedRecordId);
   if(mqlumeCandidateLog.writtenBytes+(long)StringLen(batch)>4194304)
   {
      FileFlush(mqlumeCandidateLog.handle);
      FileClose(mqlumeCandidateLog.handle);
      mqlumeCandidateLog.handle=INVALID_HANDLE;
      if(!OpenMQLumeCandidateLogFile(false)) { mqlumeCandidateLog.fault=true; return false; }
   }
   uint written=FileWriteString(mqlumeCandidateLog.handle,batch);
   if(written==0) { mqlumeCandidateLog.fault=true; return false; }
   mqlumeCandidateLog.writtenBytes+=(long)written;
   datetime now=TimeLocal();
   if(now-mqlumeCandidateLog.lastFlush>=30)
   {
      FileFlush(mqlumeCandidateLog.handle);
      mqlumeCandidateLog.lastFlush=now;
   }
   mqlumeCandidateLog.count=0;
   return true;
}

struct MQLumeLearningEvent
{
   ulong candidateHigh,candidateLow;
   long timeMilliseconds;
   int eventType,transactionType,orderType,orderState,dealType;
   ulong orderRef,dealRef,positionRef;
   int retcode,terminalError;
   double requestedPrice,referencePrice,fillPrice,volume,bid,ask,stopLoss,takeProfit;
   ulong latencyMicroseconds;
   int module,side,reason;
};

struct MQLumeLearningOutcome
{
   ulong candidateHigh,candidateLow;
   long timeMilliseconds;
   int kind,module,side,finalState,closeReason,qualityFlags;
   long openMilliseconds,closeMilliseconds;
   ulong orderRef,positionRef;
   double requestedEntry,entryVwap,entryVolume,entrySlippage,spreadDecision,spreadFill,maxSpread;
   double initialStopLoss,initialTakeProfit,initialRiskPrice,initialRiskMoney;
   double exitReference,exitVwap,exitVolume,exitSlippage,grossProfit,swap,commission,fee,netPnl,resultR;
   double mfePrice,maePrice,primaryMargin,consensusMargin;
};

struct MQLumeRejectedShadow
{
   bool active;
   ulong candidateHigh,candidateLow;
   int module,side,state;
   long decisionMilliseconds,expirationMilliseconds,openMilliseconds;
   double entry,stopLoss,takeProfit,fillPrice,spreadDecision,spreadFill,maxSpread,mfe,mae;
   double primaryMargin,consensusMargin;
};

struct MQLumeLearningFile
{
   bool handleOpen;
   int handle,slot;
   long writtenBytes,capacity;
   datetime lastFlush;
   string kind,header;
};

MQLumeLearningEvent mqlumeLearningEvents[256];
MQLumeLearningOutcome mqlumeLearningOutcomes[64];
MQLumeRejectedShadow mqlumeRejectedShadows[128];
int mqlumeLearningEventCount=0,mqlumeLearningOutcomeCount=0;
int mqlumeActiveShadows[128],mqlumeActiveShadowCount=0;
MQLumeLearningFile mqlumeEventFile,mqlumeOutcomeFile;
bool mqlumeLearningRequested=false;
datetime mqlumeLearningRetryAfter=0;
long mqlumeLearningRecordId=0;
double mqlumeLearningPoint=0.0,mqlumeLearningTickSize=0.0,mqlumeLearningTickValue=0.0;

struct MQLumeLearningPending
{
   bool active;
   ulong candidateHigh,candidateLow,orderRef;
   int module,side;
   long decisionMilliseconds;
   double entry,stopLoss,takeProfit,lot,spreadDecision,primaryMargin,consensusMargin;
};

struct MQLumeLearningPosition
{
   bool active;
   ulong candidateHigh,candidateLow,orderRef,positionRef;
   int module,side,closeReason,qualityFlags;
   long openMilliseconds,closeMilliseconds;
   double requestedEntry,stopLoss,takeProfit,riskPrice,entryPriceVolume,entryVolume;
   double exitReferenceVolume,exitPriceVolume,exitVolume,grossProfit,swap,commission,fee;
   double mfe,mae,spreadDecision,spreadFill,maxSpread,primaryMargin,consensusMargin;
};

struct MQLumeLearningTransaction
{
   long timeMilliseconds;
   int retries,transactionType,orderType,orderState,dealType;
   ulong orderRef,dealRef,positionRef;
   int retcode;
   double price,stopLoss,takeProfit,volume,bid,ask;
};

MQLumeLearningPending mqlumeLearningPending[256];
MQLumeLearningPosition mqlumeLearningPositions[64];
MQLumeLearningTransaction mqlumeLearningTransactions[256];
int mqlumeLearningTransactionHead=0,mqlumeLearningTransactionCount=0;

const ulong CANDIDATE_ID_HASH_SALT=0x6c62272e07bb0142;
const ulong LEARNING_SCOPE_HASH_SEED=0x14650fb0739d0383;

ulong MQLumeLearningHashStep(const ulong seed,const ulong value)
{
   ulong result=(seed^value)*(ulong)0x100000001b3;
   return (result&(ulong)0x7fffffffffffffff)^(result>>32);
}

ulong MQLumeLearningHashText(ulong seed,const string value)
{
   for(int i=0;i<StringLen(value);i++) seed=MQLumeLearningHashStep(seed,(ulong)StringGetCharacter(value,i));
   return seed;
}

ulong MQLumeLearningReference(const ulong ticket)
{
   return ticket==0 ? 0 : MQLumeLearningHashStep(mqlumeCandidateLog.scopeId,ticket);
}

long MQLumeLearningTimestamp()
{
   MqlTick tick;
   if(SymbolInfoTick(_Symbol,tick) && tick.time_msc>0) return tick.time_msc;
   datetime now=TimeTradeServer();
   if(now<1) now=TimeCurrent();
   if(now<1) now=TimeLocal();
   return (long)now*1000;
}

string MQLumeLearningEventName(const int eventType)
{
   switch(eventType)
   {
      case 1:return "SESSION_START";
      case 2:return "SESSION_END";
      case 10:return "ORDER_CHECK_REJECTED";
      case 11:return "ORDER_SEND_REJECTED";
      case 12:return "ORDER_PLACED";
      case 13:return "ORDER_ADDED";
      case 14:return "ORDER_UPDATED";
      case 15:return "ORDER_DELETED";
      case 20:return "ENTRY_DEAL";
      case 21:return "EXIT_DEAL";
      case 22:return "POSITION_CLOSED";
      case 30:return "SHADOW_PENDING";
      case 31:return "SHADOW_FILLED";
      case 32:return "SHADOW_TERMINAL";
      case 40:return "LOCAL_GATE";
   }
   return "UNKNOWN";
}

string MQLumeLearningRowPrefix(const string schema,const long timeMilliseconds,
                                const ulong high,const ulong low)
{
   mqlumeLearningRecordId++;
   return schema+","+StringFormat("%I64d",mqlumeLearningRecordId)+","+
          StringFormat("%I64u",mqlumeCandidateLog.sessionId)+","+StringFormat("%I64d",timeMilliseconds)+","+
          StringFormat("%I64u",high)+","+StringFormat("%I64u",low);
}

string RenderMQLumeLearningEvent(const MQLumeLearningEvent &event)
{
   string row=MQLumeLearningRowPrefix("MDT2_EVENT_V1",event.timeMilliseconds,event.candidateHigh,event.candidateLow);
   row+=","+MQLumeLearningEventName(event.eventType)+","+IntegerToString(event.transactionType);
   row+=","+IntegerToString(event.orderType)+","+IntegerToString(event.orderState)+","+IntegerToString(event.dealType);
   row+=","+StringFormat("%I64u",MQLumeLearningReference(event.orderRef));
   row+=","+StringFormat("%I64u",MQLumeLearningReference(event.dealRef));
   row+=","+StringFormat("%I64u",MQLumeLearningReference(event.positionRef));
   row+=","+IntegerToString(event.retcode)+","+IntegerToString(event.terminalError);
   AppendMQLumeCsvNumber(row,event.requestedPrice);
   AppendMQLumeCsvNumber(row,event.referencePrice);
   AppendMQLumeCsvNumber(row,event.fillPrice);
   AppendMQLumeCsvNumber(row,event.volume);
   AppendMQLumeCsvNumber(row,event.bid);
   AppendMQLumeCsvNumber(row,event.ask);
   AppendMQLumeCsvNumber(row,event.ask-event.bid);
   AppendMQLumeCsvNumber(row,event.stopLoss);
   AppendMQLumeCsvNumber(row,event.takeProfit);
   row+=","+StringFormat("%I64u",event.latencyMicroseconds)+","+MQLumeCandidateModuleCode(event.module);
   row+=","+IntegerToString(event.side)+","+IntegerToString(event.reason);
   return row+","+IntegerToString(MQLumeCsvChecksum(row))+"\r\n";
}

string RenderMQLumeLearningOutcome(const MQLumeLearningOutcome &outcome)
{
   string row=MQLumeLearningRowPrefix("MDT2_OUTCOME_V1",outcome.timeMilliseconds,outcome.candidateHigh,outcome.candidateLow);
   row+=outcome.kind==1 ? ",REAL" : ",SHADOW_VETO";
   row+=","+MQLumeCandidateModuleCode(outcome.module)+","+IntegerToString(outcome.side);
   row+=","+IntegerToString(outcome.finalState)+","+IntegerToString(outcome.closeReason)+","+IntegerToString(outcome.qualityFlags);
   row+=","+StringFormat("%I64d",outcome.openMilliseconds)+","+StringFormat("%I64d",outcome.closeMilliseconds);
   row+=","+StringFormat("%I64u",MQLumeLearningReference(outcome.orderRef));
   row+=","+StringFormat("%I64u",MQLumeLearningReference(outcome.positionRef));
   AppendMQLumeCsvNumber(row,outcome.requestedEntry);
   AppendMQLumeCsvNumber(row,outcome.entryVwap);
   AppendMQLumeCsvNumber(row,outcome.entryVolume);
   AppendMQLumeCsvNumber(row,outcome.entrySlippage);
   AppendMQLumeCsvNumber(row,outcome.spreadDecision);
   AppendMQLumeCsvNumber(row,outcome.spreadFill);
   AppendMQLumeCsvNumber(row,outcome.maxSpread);
   AppendMQLumeCsvNumber(row,outcome.initialStopLoss);
   AppendMQLumeCsvNumber(row,outcome.initialTakeProfit);
   AppendMQLumeCsvNumber(row,outcome.initialRiskPrice);
   AppendMQLumeCsvNumber(row,outcome.initialRiskMoney);
   AppendMQLumeCsvNumber(row,outcome.exitReference);
   AppendMQLumeCsvNumber(row,outcome.exitVwap);
   AppendMQLumeCsvNumber(row,outcome.exitVolume);
   AppendMQLumeCsvNumber(row,outcome.exitSlippage);
   AppendMQLumeCsvNumber(row,outcome.grossProfit);
   AppendMQLumeCsvNumber(row,outcome.swap);
   AppendMQLumeCsvNumber(row,outcome.commission);
   AppendMQLumeCsvNumber(row,outcome.fee);
   AppendMQLumeCsvNumber(row,outcome.netPnl);
   AppendMQLumeCsvNumber(row,outcome.resultR);
   AppendMQLumeCsvNumber(row,outcome.mfePrice);
   AppendMQLumeCsvNumber(row,outcome.maePrice);
   AppendMQLumeCsvNumber(row,outcome.primaryMargin);
   AppendMQLumeCsvNumber(row,outcome.consensusMargin);
   return row+","+IntegerToString(MQLumeCsvChecksum(row))+"\r\n";
}

bool QueueMQLumeLearningEvent(const MQLumeLearningEvent &event)
{
   if(!mqlumeCandidateLog.active) return false;
   if(mqlumeLearningEventCount>=256)
   {
      mqlumeCandidateLog.dropped++;
      mqlumeCandidateLog.fault=true;
      return false;
   }
   mqlumeLearningEvents[mqlumeLearningEventCount++]=event;
   return true;
}

bool QueueMQLumeLearningOutcome(const MQLumeLearningOutcome &outcome)
{
   if(!mqlumeCandidateLog.active) return false;
   if(mqlumeLearningOutcomeCount>=64)
   {
      mqlumeCandidateLog.dropped++;
      mqlumeCandidateLog.fault=true;
      return false;
   }
   mqlumeLearningOutcomes[mqlumeLearningOutcomeCount++]=outcome;
   return true;
}

void QueueMQLumeLearningStateEvent(const int eventType,const ulong high,const ulong low,
                                   const long timeMilliseconds,const int module,const int side,const int reason=0)
{
   MQLumeLearningEvent event;
   ZeroMemory(event);
   event.candidateHigh=high;event.candidateLow=low;event.timeMilliseconds=timeMilliseconds;
   event.eventType=eventType;event.module=module;event.side=side;event.reason=reason;
   QueueMQLumeLearningEvent(event);
}

string MQLumeLearningFilePath(const MQLumeLearningFile &file,const int slot)
{
   return mqlumeCandidateLog.folder+"\\MDT2_"+file.kind+"_"+StringFormat("%02d",slot)+".csv";
}

void CloseMQLumeLearningFile(MQLumeLearningFile &file)
{
   if(file.handleOpen && file.handle!=INVALID_HANDLE) { FileFlush(file.handle);FileClose(file.handle); }
   file.handle=INVALID_HANDLE;file.handleOpen=false;
}

bool OpenMQLumeLearningFile(MQLumeLearningFile &file,const bool initial)
{
   int slot=(file.slot+1)%4;
   if(initial)
   {
      slot=-1;
      long newest=0;
      for(int i=0;i<4;i++)
      {
         string path=MQLumeLearningFilePath(file,i);
         if(!FileIsExist(path)) continue;
         int reader=FileOpen(path,FILE_READ|FILE_BIN|FILE_SHARE_READ|FILE_SHARE_WRITE);
         if(reader==INVALID_HANDLE) continue;
         long size=(long)FileSize(reader);
         FileClose(reader);
         if(size<0 || size>=file.capacity) continue;
         long modified=FileGetInteger(path,FILE_MODIFY_DATE);
         if(slot<0 || newest<=modified) { newest=modified;slot=i; }
      }
      if(slot<0)
      {
         for(int i=0;i<4;i++) if(!FileIsExist(MQLumeLearningFilePath(file,i))) { slot=i;break; }
         if(slot<0) slot=0;
      }
   }
   string path=MQLumeLearningFilePath(file,slot);
   if(!initial && FileIsExist(path) && !FileDelete(path)) return false;
   int handle=FileOpen(path,FILE_READ|FILE_WRITE|FILE_TXT|FILE_ANSI|FILE_SHARE_READ,0,CP_UTF8);
   if(handle==INVALID_HANDLE) return false;
   FileSeek(handle,0,SEEK_END);
   long size=(long)FileSize(handle);
   if(size==0)
   {
      uint written=FileWriteString(handle,file.header+"\r\n");
      if(written==0) { FileClose(handle);return false; }
      size=(long)written;
   }
   file.handleOpen=true;file.handle=handle;file.slot=slot;file.writtenBytes=size;file.lastFlush=TimeLocal();
   return true;
}

bool WriteMQLumeLearningBatch(MQLumeLearningFile &file,const string batch)
{
   if(file.handle==INVALID_HANDLE || StringLen(batch)==0) return false;
   if(file.writtenBytes+(long)StringLen(batch)>file.capacity)
   {
      CloseMQLumeLearningFile(file);
      if(!OpenMQLumeLearningFile(file,false)) return false;
   }
   uint written=FileWriteString(file.handle,batch);
   if(written==0) return false;
   file.writtenBytes+=(long)written;
   datetime now=TimeLocal();
   if(now-file.lastFlush>=30) { FileFlush(file.handle);file.lastFlush=now; }
   return true;
}

bool FlushMQLumeLearningLog()
{
   if(!FlushMQLumeCandidateLog(mqlumeLearningRecordId)) return false;
   string batch="";
   for(int i=0;i<mqlumeLearningEventCount;i++) batch+=RenderMQLumeLearningEvent(mqlumeLearningEvents[i]);
   if(StringLen(batch)>0 && !WriteMQLumeLearningBatch(mqlumeEventFile,batch)) return false;
   mqlumeLearningEventCount=0;
   batch="";
   for(int i=0;i<mqlumeLearningOutcomeCount;i++) batch+=RenderMQLumeLearningOutcome(mqlumeLearningOutcomes[i]);
   if(StringLen(batch)>0 && !WriteMQLumeLearningBatch(mqlumeOutcomeFile,batch)) return false;
   mqlumeLearningOutcomeCount=0;
   return true;
}

void SuspendMQLumeLearningLog()
{
   CloseMQLumeCandidateLog();
   CloseMQLumeLearningFile(mqlumeEventFile);
   CloseMQLumeLearningFile(mqlumeOutcomeFile);
   mqlumeCandidateLog.fault=false;
   mqlumeCandidateLog.count=0;mqlumeLearningEventCount=0;mqlumeLearningOutcomeCount=0;
   mqlumeLearningTransactionHead=0;mqlumeLearningTransactionCount=0;
   for(int i=0;i<256;i++) mqlumeLearningPending[i].active=false;
   for(int i=0;i<64;i++) mqlumeLearningPositions[i].active=false;
   for(int i=0;i<128;i++) mqlumeRejectedShadows[i].active=false;
   mqlumeActiveShadowCount=0;
   mqlumeLearningRetryAfter=TimeLocal()+300;
}

void PrepareMQLumeCandidateContext(const MQLumeModelRequest &request,const datetime decisionTime,
                                    const datetime refreshBar,const datetime expiration,const double pivot,
                                    const double stopLoss,const double takeProfit,const double bid,const double ask,
                                    MQLumeCandidateContext &context)
{
   ZeroMemory(context);
   if(!mqlumeCandidateLog.active) return;
   double unit=mqlumeLearningTickSize;
   if(unit<=0.0) unit=mqlumeLearningPoint>0.0 ? mqlumeLearningPoint : 0.01;
   long pivotUnits=(long)MathRound(pivot/unit),entryUnits=(long)MathRound(request.entryPrice/unit);
   ulong pivotKey=(ulong)(pivotUnits<0 ? -pivotUnits : pivotUnits);
   ulong entryKey=(ulong)(entryUnits<0 ? -entryUnits : entryUnits);
   ulong high=MQLumeLearningHashStep(mqlumeCandidateLog.scopeId,(ulong)(request.module+1));
   high=MQLumeLearningHashStep(high,request.buy ? 1 : 2);
   high=MQLumeLearningHashStep(high,(ulong)refreshBar);
   high=MQLumeLearningHashStep(high,pivotKey);
   ulong low=MQLumeLearningHashStep(mqlumeCandidateLog.scopeId,CANDIDATE_ID_HASH_SALT);
   low=MQLumeLearningHashStep(low,entryKey);
   low=MQLumeLearningHashStep(low,(ulong)refreshBar);
   low=MQLumeLearningHashStep(low,(ulong)(request.module+17));
   if(high==0 && low==0) low=1;
   context.valid=true;context.candidateHigh=high;context.candidateLow=low;
   context.timeMilliseconds=MQLumeLearningTimestamp();context.decisionTime=decisionTime;
   context.refreshBar=refreshBar;context.expiration=expiration;context.pivot=pivot;
   context.stopLoss=stopLoss;context.takeProfit=takeProfit;context.bid=bid;context.ask=ask;
}

void BeginMQLumeRejectedShadow(const MQLumeCandidateContext &context,const MQLumeModelRequest &request,
                                const MQLumeModelResult &result)
{
   if(result.reason!=MQLumePrimaryRejected && result.reason!=MQLumeConsensusRejected) return;
   for(int i=0;i<128;i++)
   {
      if(mqlumeRejectedShadows[i].active) continue;
      MQLumeRejectedShadow shadow;
      ZeroMemory(shadow);
      shadow.active=true;shadow.candidateHigh=context.candidateHigh;shadow.candidateLow=context.candidateLow;
      shadow.module=request.module;shadow.side=request.buy ? 1 : -1;shadow.state=1;
      shadow.decisionMilliseconds=context.timeMilliseconds;shadow.expirationMilliseconds=(long)context.expiration*1000;
      shadow.entry=request.entryPrice;shadow.stopLoss=context.stopLoss;shadow.takeProfit=context.takeProfit;
      shadow.spreadDecision=MathMax(0.0,context.ask-context.bid);shadow.maxSpread=shadow.spreadDecision;
      shadow.primaryMargin=result.primaryScore-request.primaryThreshold;
      shadow.consensusMargin=result.consensusScore-request.consensusThreshold;
      mqlumeRejectedShadows[i]=shadow;
      if(mqlumeActiveShadowCount<128) mqlumeActiveShadows[mqlumeActiveShadowCount++]=i;
      QueueMQLumeLearningStateEvent(30,shadow.candidateHigh,shadow.candidateLow,context.timeMilliseconds,shadow.module,shadow.side);
      return;
   }
}

void FinishMQLumeRejectedShadow(const int index,const int finalState,const long timeMilliseconds,const double price)
{
   if(index<0 || index>=128 || !mqlumeRejectedShadows[index].active) return;
   MQLumeRejectedShadow shadow=mqlumeRejectedShadows[index];
   MQLumeLearningOutcome outcome;
   ZeroMemory(outcome);
   outcome.candidateHigh=shadow.candidateHigh;outcome.candidateLow=shadow.candidateLow;
   outcome.timeMilliseconds=timeMilliseconds;outcome.kind=2;outcome.module=shadow.module;
   outcome.side=shadow.side;outcome.finalState=finalState;outcome.qualityFlags=256;
   outcome.openMilliseconds=shadow.openMilliseconds;outcome.closeMilliseconds=timeMilliseconds;
   outcome.requestedEntry=shadow.entry;outcome.entryVwap=shadow.fillPrice;
   outcome.entryVolume=shadow.fillPrice>0.0 ? 0.01 : 0.0;
   if(shadow.fillPrice>0.0) outcome.entrySlippage=shadow.side>0 ? shadow.fillPrice-shadow.entry : shadow.entry-shadow.fillPrice;
   outcome.spreadDecision=shadow.spreadDecision;outcome.spreadFill=shadow.spreadFill;outcome.maxSpread=shadow.maxSpread;
   outcome.initialStopLoss=shadow.stopLoss;outcome.initialTakeProfit=shadow.takeProfit;
   outcome.initialRiskPrice=MathAbs(shadow.entry-shadow.stopLoss);
   if(mqlumeLearningTickSize>0.0) outcome.initialRiskMoney=(outcome.initialRiskPrice/mqlumeLearningTickSize)*mqlumeLearningTickValue*0.01;
   if(finalState==4) outcome.exitReference=shadow.stopLoss;
   else if(finalState==5) outcome.exitReference=shadow.takeProfit;
   else outcome.exitReference=price;
   outcome.exitVwap=price;outcome.exitVolume=outcome.entryVolume;
   if(shadow.fillPrice>0.0 && price>0.0)
   {
      double movement=shadow.side>0 ? price-shadow.fillPrice : shadow.fillPrice-price;
      if(mqlumeLearningTickSize>0.0) outcome.grossProfit=(movement/mqlumeLearningTickSize)*mqlumeLearningTickValue*0.01;
      outcome.netPnl=outcome.grossProfit;
      if(outcome.initialRiskMoney>0.0) outcome.resultR=outcome.grossProfit/outcome.initialRiskMoney;
      if(outcome.exitReference>0.0) outcome.exitSlippage=shadow.side>0 ? outcome.exitReference-price : price-outcome.exitReference;
   }
   outcome.mfePrice=shadow.mfe;outcome.maePrice=shadow.mae;
   outcome.primaryMargin=shadow.primaryMargin;outcome.consensusMargin=shadow.consensusMargin;
   QueueMQLumeLearningOutcome(outcome);
   QueueMQLumeLearningStateEvent(32,shadow.candidateHigh,shadow.candidateLow,timeMilliseconds,shadow.module,shadow.side,finalState);
   for(int i=0;i<mqlumeActiveShadowCount;i++)
      if(mqlumeActiveShadows[i]==index)
      {
         mqlumeActiveShadows[i]=mqlumeActiveShadows[--mqlumeActiveShadowCount];
         break;
      }
   mqlumeRejectedShadows[index].active=false;
}

void UpdateMQLumeLearningQuote(const double bid,const double ask,const long timeMilliseconds)
{
   if(!mqlumeCandidateLog.active || bid<=0.0 || ask<=0.0) return;
   UpdateMQLumeLearningPositionsQuote(bid,ask);
   double spread=ask-bid;
   for(int active=0;active<mqlumeActiveShadowCount;)
   {
      int index=mqlumeActiveShadows[active];
      MQLumeRejectedShadow shadow=mqlumeRejectedShadows[index];
      if(shadow.state==1)
      {
         shadow.maxSpread=MathMax(shadow.maxSpread,spread);
         mqlumeRejectedShadows[index]=shadow;
         if(shadow.expirationMilliseconds>0 && timeMilliseconds>=shadow.expirationMilliseconds)
         {
            FinishMQLumeRejectedShadow(index,3,timeMilliseconds,0.0);
            continue;
         }
         if(shadow.side>0 ? ask>=shadow.entry : bid<=shadow.entry)
         {
            shadow.state=2;shadow.openMilliseconds=timeMilliseconds;
            shadow.fillPrice=shadow.side>0 ? ask : bid;shadow.spreadFill=spread;
            QueueMQLumeLearningStateEvent(31,shadow.candidateHigh,shadow.candidateLow,timeMilliseconds,shadow.module,shadow.side);
         }
      }
      if(shadow.state==2)
      {
         double movement=shadow.side>0 ? bid-shadow.fillPrice : shadow.fillPrice-ask;
         shadow.mfe=MathMax(shadow.mfe,movement);shadow.mae=MathMin(shadow.mae,movement);
         shadow.maxSpread=MathMax(shadow.maxSpread,spread);
         mqlumeRejectedShadows[index]=shadow;
         double exitPrice=shadow.side>0 ? bid : ask;
         int state=0;
         if(shadow.side>0 ? bid<=shadow.stopLoss : ask>=shadow.stopLoss) state=4;
         else if(shadow.side>0 ? bid>=shadow.takeProfit : ask<=shadow.takeProfit) state=5;
         else if(timeMilliseconds-shadow.openMilliseconds>=259200000) state=6;
         if(state!=0) { FinishMQLumeRejectedShadow(index,state,timeMilliseconds,exitPrice);continue; }
      }
      mqlumeRejectedShadows[index]=shadow;
      active++;
   }
}

bool InitializeMQLumeLearningLog(const bool requested,const string symbol,const ulong magic,
                                  const double point,const double tickSize,const double tickValue,
                                  const string buildId,const bool researcherInstrumentation=false)
{
   if(mqlumeLearningRequested) SuspendMQLumeLearningLog();
   mqlumeLearningRequested=requested && (researcherInstrumentation ||
                            (!MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_OPTIMIZATION)));
   mqlumeLearningTransactionHead=0;mqlumeLearningTransactionCount=0;
   for(int i=0;i<256;i++) ZeroMemory(mqlumeLearningPending[i]);
   for(int i=0;i<64;i++) ZeroMemory(mqlumeLearningPositions[i]);
   mqlumeLearningRecordId=0;mqlumeLearningEventCount=0;mqlumeLearningOutcomeCount=0;mqlumeActiveShadowCount=0;
   for(int i=0;i<128;i++) ZeroMemory(mqlumeRejectedShadows[i]);
   mqlumeLearningPoint=point;mqlumeLearningTickSize=tickSize;mqlumeLearningTickValue=tickValue;
   ZeroMemory(mqlumeEventFile);ZeroMemory(mqlumeOutcomeFile);
   mqlumeEventFile.handle=INVALID_HANDLE;mqlumeOutcomeFile.handle=INVALID_HANDLE;
   mqlumeEventFile.kind="event";mqlumeEventFile.capacity=2097152;mqlumeEventFile.header="schema,record_id,session_id,time_msc,candidate_hi,candidate_lo,event,transaction_type,order_type,order_state,deal_type,order_ref,deal_ref,position_ref,retcode,terminal_error,requested_price,reference_price,fill_price,volume,bid,ask,spread,sl,tp,latency_us,module,side,reason,crc32";
   mqlumeOutcomeFile.kind="outcome";mqlumeOutcomeFile.capacity=2097152;mqlumeOutcomeFile.header="schema,record_id,session_id,time_msc,candidate_hi,candidate_lo,kind,module,side,final_state,close_reason,quality_flags,open_msc,close_msc,order_ref,position_ref,requested_entry,entry_vwap,entry_volume,entry_slippage,spread_decision,spread_fill,max_spread,initial_sl,initial_tp,initial_risk_price,initial_risk_money,exit_reference,exit_vwap,exit_volume,exit_slippage,gross_profit,swap,commission,fee,net_pnl,result_r,mfe_price,mae_price,primary_margin,consensus_margin,crc32";
   ulong scope=MQLumeLearningHashText(LEARNING_SCOPE_HASH_SEED,AccountInfoString(ACCOUNT_COMPANY));
   scope=MQLumeLearningHashText(scope,AccountInfoString(ACCOUNT_SERVER));
   scope=MQLumeLearningHashText(scope,symbol);
   scope=MQLumeLearningHashStep(scope,(ulong)AccountInfoInteger(ACCOUNT_LOGIN));
   scope=MQLumeLearningHashStep(scope,magic);
   ulong session=MQLumeLearningHashStep(scope,(ulong)TimeLocal());
   session=MQLumeLearningHashStep(session,GetMicrosecondCount());
   if(!InitializeMQLumeCandidateLog(mqlumeLearningRequested,session,scope,buildId,researcherInstrumentation))
   { mqlumeLearningRetryAfter=TimeLocal()+300;return false; }
   if(!mqlumeLearningRequested) return true;
   if(!OpenMQLumeLearningFile(mqlumeEventFile,true) || !OpenMQLumeLearningFile(mqlumeOutcomeFile,true))
   { SuspendMQLumeLearningLog();return false; }
   RestoreMQLumeLearningDedup();
   QueueMQLumeLearningStateEvent(1,0,0,MQLumeLearningTimestamp(),-1,0,0);
   return true;
}

void ServiceMQLumeLearningLog()
{
   if(!mqlumeLearningRequested) return;
   if(!mqlumeCandidateLog.active)
   {
      if(TimeLocal()<mqlumeLearningRetryAfter) return;
      if(!OpenMQLumeCandidateLogFile(true) || !OpenMQLumeLearningFile(mqlumeEventFile,true) ||
         !OpenMQLumeLearningFile(mqlumeOutcomeFile,true)) { SuspendMQLumeLearningLog();return; }
      RestoreMQLumeLearningDedup();
      mqlumeCandidateLog.active=true;
      QueueMQLumeLearningStateEvent(1,0,0,MQLumeLearningTimestamp(),-1,0,1);
   }
   if(!mqlumeCandidateLog.fault) DrainMQLumeLearningTransactions();
   if(mqlumeCandidateLog.fault || !FlushMQLumeLearningLog()) SuspendMQLumeLearningLog();
}

void CloseMQLumeLearningLog(const int reason)
{
   if(mqlumeCandidateLog.active)
   {
      QueueMQLumeLearningStateEvent(2,0,0,MQLumeLearningTimestamp(),-1,0,reason);
      DrainMQLumeLearningTransactions();
      FlushMQLumeLearningLog();
   }
   SuspendMQLumeLearningLog();
   mqlumeLearningRequested=false;
}
int FindMQLumeLearningPending(const ulong order)
{
   if(order==0) return -1;
   for(int i=0;i<256;i++) if(mqlumeLearningPending[i].active && mqlumeLearningPending[i].orderRef==order) return i;
   return -1;
}

int FindMQLumeLearningPosition(const ulong position)
{
   if(position==0) return -1;
   for(int i=0;i<64;i++) if(mqlumeLearningPositions[i].active && mqlumeLearningPositions[i].positionRef==position) return i;
   return -1;
}

void UpdateMQLumeLearningCandidateLot(MQLumeCandidateContext &context,const double lot,const datetime expiration)
{
   if(!mqlumeCandidateLog.active || context.candidateHigh==0 || context.candidateLow==0) return;
   if(expiration>0) context.expiration=expiration;
   for(int i=mqlumeCandidateLog.count-1;i>=0;i--)
   {
      if(mqlumeCandidateQueue[i].context.candidateHigh!=context.candidateHigh ||
         mqlumeCandidateQueue[i].context.candidateLow!=context.candidateLow) continue;
      mqlumeCandidateQueue[i].lot=lot;
      if(expiration>0) mqlumeCandidateQueue[i].context.expiration=expiration;
      return;
   }
}

void RecordMQLumeLearningOrderResult(const MQLumeCandidateContext &context,const MQLumeModelRequest &modelRequest,
                                     const MQLumeModelResult &modelResult,const MqlTradeRequest &tradeRequest,
                                     const bool checkedRejected,const bool placed,const ulong order,const ulong deal,
                                     const uint retcode,const int terminalError,const ulong latencyMicroseconds)
{
   if(!mqlumeCandidateLog.active) return;
   MQLumeLearningEvent event;
   ZeroMemory(event);
   event.candidateHigh=context.candidateHigh;event.candidateLow=context.candidateLow;
   event.timeMilliseconds=MQLumeLearningTimestamp();
   event.eventType=placed ? 12 : checkedRejected ? 10 : 11;
   event.orderType=(int)tradeRequest.type;event.orderRef=order;event.dealRef=deal;
   event.retcode=(int)retcode;event.terminalError=terminalError;
   event.requestedPrice=tradeRequest.price;event.volume=tradeRequest.volume;
   event.bid=context.bid;event.ask=context.ask;event.stopLoss=tradeRequest.sl;event.takeProfit=tradeRequest.tp;
   event.latencyMicroseconds=latencyMicroseconds;event.module=modelRequest.module;event.side=modelRequest.buy ? 1 : -1;
   QueueMQLumeLearningEvent(event);
   if(!placed || order==0 || !context.valid) return;
   int index=FindMQLumeLearningPending(order);
   if(index<0) for(int i=0;i<256;i++) if(!mqlumeLearningPending[i].active) { index=i;break; }
   if(index<0) return;
   MQLumeLearningPending pending;
   ZeroMemory(pending);
   pending.active=true;pending.candidateHigh=context.candidateHigh;pending.candidateLow=context.candidateLow;
   pending.orderRef=order;pending.module=modelRequest.module;pending.side=modelRequest.buy ? 1 : -1;
   pending.decisionMilliseconds=context.timeMilliseconds;pending.entry=modelRequest.entryPrice;
   pending.stopLoss=context.stopLoss;pending.takeProfit=context.takeProfit;pending.lot=tradeRequest.volume;
   pending.spreadDecision=MathMax(0.0,context.ask-context.bid);
   pending.primaryMargin=modelResult.primaryScore-modelRequest.primaryThreshold;
   pending.consensusMargin=modelResult.consensusScore-modelRequest.consensusThreshold;
   mqlumeLearningPending[index]=pending;
}

void QueueMQLumeLearningTransaction(const MqlTradeTransaction &transaction,const MqlTradeResult &result,
                                     const double bid,const double ask,const long timeMilliseconds)
{
   if(!mqlumeCandidateLog.active || (transaction.symbol!="" && transaction.symbol!=_Symbol)) return;
   if(mqlumeLearningTransactionCount>=256)
   {
      mqlumeCandidateLog.dropped++;mqlumeCandidateLog.fault=true;return;
   }
   int index=(mqlumeLearningTransactionHead+mqlumeLearningTransactionCount)%256;
   MQLumeLearningTransaction item;
   ZeroMemory(item);
   item.timeMilliseconds=timeMilliseconds;item.transactionType=(int)transaction.type;
   item.orderType=(int)transaction.order_type;item.orderState=(int)transaction.order_state;item.dealType=(int)transaction.deal_type;
   item.orderRef=transaction.order;item.dealRef=transaction.deal;item.positionRef=transaction.position;item.retcode=(int)result.retcode;
   item.price=transaction.price;item.stopLoss=transaction.price_sl;item.takeProfit=transaction.price_tp;item.volume=transaction.volume;
   item.bid=bid;item.ask=ask;
   mqlumeLearningTransactions[index]=item;
   mqlumeLearningTransactionCount++;
}

void UpdateMQLumeLearningPositionsQuote(const double bid,const double ask)
{
   if(!mqlumeCandidateLog.active || bid<=0.0 || ask<=0.0) return;
   for(int i=0;i<64;i++)
   {
      if(!mqlumeLearningPositions[i].active || mqlumeLearningPositions[i].entryVolume<=0.0) continue;
      double entry=mqlumeLearningPositions[i].entryPriceVolume/mqlumeLearningPositions[i].entryVolume;
      double movement=mqlumeLearningPositions[i].side>0 ? bid-entry : entry-ask;
      mqlumeLearningPositions[i].mfe=MathMax(mqlumeLearningPositions[i].mfe,movement);
      mqlumeLearningPositions[i].mae=MathMin(mqlumeLearningPositions[i].mae,movement);
      mqlumeLearningPositions[i].maxSpread=MathMax(mqlumeLearningPositions[i].maxSpread,ask-bid);
   }
}

bool MQLumeLearningPositionExists(const ulong identifier)
{
   for(int i=0;i<PositionsTotal();i++)
      if(PositionGetTicket(i)!=0 && (ulong)PositionGetInteger(POSITION_IDENTIFIER)==identifier) return true;
   return false;
}

void FinalizeMQLumeLearningPositions()
{
   long timestamp=MQLumeLearningTimestamp();
   for(int i=0;i<64;i++)
   {
      MQLumeLearningPosition position=mqlumeLearningPositions[i];
      if(!position.active || position.entryVolume<=0.0 || position.exitVolume<=0.0 ||
         MQLumeLearningPositionExists(position.positionRef)) continue;
      MQLumeLearningOutcome outcome;
      ZeroMemory(outcome);
      outcome.candidateHigh=position.candidateHigh;outcome.candidateLow=position.candidateLow;
      outcome.timeMilliseconds=timestamp;outcome.kind=1;outcome.module=position.module;outcome.side=position.side;
      outcome.finalState=1;outcome.closeReason=position.closeReason;outcome.qualityFlags=position.qualityFlags;
      outcome.openMilliseconds=position.openMilliseconds;outcome.closeMilliseconds=position.closeMilliseconds;
      outcome.orderRef=position.orderRef;outcome.positionRef=position.positionRef;
      outcome.requestedEntry=position.requestedEntry;outcome.entryVwap=position.entryPriceVolume/position.entryVolume;
      outcome.entryVolume=position.entryVolume;
      outcome.entrySlippage=position.side>0 ? outcome.entryVwap-position.requestedEntry : position.requestedEntry-outcome.entryVwap;
      outcome.spreadDecision=position.spreadDecision;outcome.spreadFill=position.spreadFill;outcome.maxSpread=position.maxSpread;
      outcome.initialStopLoss=position.stopLoss;outcome.initialTakeProfit=position.takeProfit;outcome.initialRiskPrice=position.riskPrice;
      if(mqlumeLearningTickSize>0.0) outcome.initialRiskMoney=(position.riskPrice/mqlumeLearningTickSize)*mqlumeLearningTickValue*position.entryVolume;
      outcome.exitReference=position.exitReferenceVolume/position.exitVolume;outcome.exitVwap=position.exitPriceVolume/position.exitVolume;
      outcome.exitVolume=position.exitVolume;
      if(outcome.exitReference>0.0) outcome.exitSlippage=position.side>0 ? outcome.exitReference-outcome.exitVwap : outcome.exitVwap-outcome.exitReference;
      outcome.grossProfit=position.grossProfit;outcome.swap=position.swap;outcome.commission=position.commission;outcome.fee=position.fee;
      outcome.netPnl=position.grossProfit+position.swap+position.commission+position.fee;
      if(outcome.initialRiskMoney>0.0) outcome.resultR=outcome.netPnl/outcome.initialRiskMoney;
      outcome.mfePrice=position.mfe;outcome.maePrice=position.mae;outcome.primaryMargin=position.primaryMargin;outcome.consensusMargin=position.consensusMargin;
      if(MathAbs(position.entryVolume-position.exitVolume)>0.00000001) outcome.qualityFlags|=8;
      QueueMQLumeLearningOutcome(outcome);
      QueueMQLumeLearningStateEvent(22,position.candidateHigh,position.candidateLow,timestamp,position.module,position.side,position.closeReason);
      for(int n=0;n<256;n++) if(mqlumeLearningPending[n].active && mqlumeLearningPending[n].orderRef==position.orderRef) mqlumeLearningPending[n].active=false;
      mqlumeLearningPositions[i].active=false;
   }
}

void ProcessMQLumeLearningDeal(const MQLumeLearningTransaction &item)
{
   ulong order=(ulong)HistoryDealGetInteger(item.dealRef,DEAL_ORDER);
   ulong identifier=(ulong)HistoryDealGetInteger(item.dealRef,DEAL_POSITION_ID);
   int entry=(int)HistoryDealGetInteger(item.dealRef,DEAL_ENTRY);
   int dealType=(int)HistoryDealGetInteger(item.dealRef,DEAL_TYPE);
   int pendingIndex=FindMQLumeLearningPending(order),index=FindMQLumeLearningPosition(identifier);
   if((entry==DEAL_ENTRY_IN || entry==DEAL_ENTRY_INOUT) && index<0 && pendingIndex>=0)
   {
      for(int i=0;i<64;i++) if(!mqlumeLearningPositions[i].active) { index=i;break; }
      if(index<0) return;
      MQLumeLearningPending pending=mqlumeLearningPending[pendingIndex];
      MQLumeLearningPosition position;
      ZeroMemory(position);
      position.active=true;position.candidateHigh=pending.candidateHigh;position.candidateLow=pending.candidateLow;
      position.orderRef=pending.orderRef;position.positionRef=identifier;position.module=pending.module;position.side=pending.side;
      position.qualityFlags=entry==DEAL_ENTRY_INOUT ? 3 : 1;
      position.openMilliseconds=HistoryDealGetInteger(item.dealRef,DEAL_TIME_MSC);
      position.requestedEntry=pending.entry;position.stopLoss=pending.stopLoss;position.takeProfit=pending.takeProfit;
      position.riskPrice=MathAbs(pending.entry-pending.stopLoss);position.spreadDecision=pending.spreadDecision;
      position.primaryMargin=pending.primaryMargin;position.consensusMargin=pending.consensusMargin;
      mqlumeLearningPositions[index]=position;
   }
   if(index<0) return;
   MQLumeLearningPosition position=mqlumeLearningPositions[index];
   double volume=HistoryDealGetDouble(item.dealRef,DEAL_VOLUME),price=HistoryDealGetDouble(item.dealRef,DEAL_PRICE);
   long timestamp=HistoryDealGetInteger(item.dealRef,DEAL_TIME_MSC);
   position.closeMilliseconds=MathMax(position.closeMilliseconds,timestamp);
   position.grossProfit+=HistoryDealGetDouble(item.dealRef,DEAL_PROFIT);
   position.swap+=HistoryDealGetDouble(item.dealRef,DEAL_SWAP);
   position.commission+=HistoryDealGetDouble(item.dealRef,DEAL_COMMISSION);
   position.fee+=HistoryDealGetDouble(item.dealRef,DEAL_FEE);
   double spread=MathMax(0.0,item.ask-item.bid);
   position.maxSpread=MathMax(position.maxSpread,spread);
   MQLumeLearningEvent event;
   ZeroMemory(event);
   event.candidateHigh=position.candidateHigh;event.candidateLow=position.candidateLow;event.timeMilliseconds=timestamp;
   event.transactionType=TRADE_TRANSACTION_DEAL_ADD;event.orderType=item.orderType;event.dealType=dealType;
   event.orderRef=order;event.dealRef=item.dealRef;event.positionRef=identifier;event.fillPrice=price;event.volume=volume;
   event.bid=item.bid;event.ask=item.ask;event.stopLoss=item.stopLoss;event.takeProfit=item.takeProfit;
   event.module=position.module;event.side=position.side;
   if(entry==DEAL_ENTRY_IN || entry==DEAL_ENTRY_INOUT)
   {
      position.entryPriceVolume+=volume*price;position.entryVolume+=volume;
      if(position.spreadFill<=0.0) position.spreadFill=spread;
      event.eventType=20;
      QueueMQLumeLearningEvent(event);
   }
   if(entry==DEAL_ENTRY_OUT || entry==DEAL_ENTRY_INOUT || entry==DEAL_ENTRY_OUT_BY)
   {
      if(entry==DEAL_ENTRY_INOUT) position.qualityFlags|=2;
      double reference=order==0 ? 0.0 : HistoryOrderGetDouble(order,ORDER_PRICE_OPEN);
      if(order==0 || reference<=0.0) position.qualityFlags|=4;
      position.exitPriceVolume+=volume*price;position.exitVolume+=volume;position.exitReferenceVolume+=volume*reference;
      position.closeReason=(int)HistoryDealGetInteger(item.dealRef,DEAL_REASON);
      event.eventType=21;event.referencePrice=reference;event.reason=position.closeReason;
      QueueMQLumeLearningEvent(event);
   }
   mqlumeLearningPositions[index]=position;
}

void DrainMQLumeLearningTransactions()
{
   for(int processed=0;processed<128 && mqlumeLearningTransactionCount>0;processed++)
   {
      int head=mqlumeLearningTransactionHead;
      MQLumeLearningTransaction item=mqlumeLearningTransactions[head];
      if(item.transactionType==TRADE_TRANSACTION_DEAL_ADD && item.dealRef!=0)
      {
         if(!HistoryDealSelect(item.dealRef))
         {
            mqlumeLearningTransactions[head].retries++;
            if(mqlumeLearningTransactions[head].retries<10) break;
         }
         else ProcessMQLumeLearningDeal(item);
      }
      else if(item.transactionType!=TRADE_TRANSACTION_DEAL_ADD && item.orderRef!=0)
      {
         int index=FindMQLumeLearningPending(item.orderRef);
         if(index>=0 && item.transactionType>=TRADE_TRANSACTION_ORDER_ADD && item.transactionType<=TRADE_TRANSACTION_ORDER_DELETE)
         {
            MQLumeLearningPending pending=mqlumeLearningPending[index];
            MQLumeLearningEvent event;
            ZeroMemory(event);
            event.candidateHigh=pending.candidateHigh;event.candidateLow=pending.candidateLow;event.timeMilliseconds=item.timeMilliseconds;
            event.eventType=13+item.transactionType;event.transactionType=item.transactionType;event.orderType=item.orderType;
            event.orderState=item.orderState;event.dealType=item.dealType;event.orderRef=item.orderRef;event.dealRef=item.dealRef;
            event.positionRef=item.positionRef;event.retcode=item.retcode;event.fillPrice=item.price;event.volume=item.volume;
            event.bid=item.bid;event.ask=item.ask;event.stopLoss=item.stopLoss;event.takeProfit=item.takeProfit;
            event.module=pending.module;event.side=pending.side;
            QueueMQLumeLearningEvent(event);
            if(item.transactionType==TRADE_TRANSACTION_ORDER_DELETE &&
               (item.orderState==ORDER_STATE_CANCELED || item.orderState==ORDER_STATE_REJECTED || item.orderState==ORDER_STATE_EXPIRED))
               mqlumeLearningPending[index].active=false;
         }
      }
      mqlumeLearningTransactionHead=(head+1)%256;mqlumeLearningTransactionCount--;
   }
   FinalizeMQLumeLearningPositions();
}

void RestoreMQLumeLearningDedup()
{
   string path=MQLumeCandidateLogPath(mqlumeCandidateLog.fileSlot);
   int reader=FileOpen(path,FILE_READ|FILE_TXT|FILE_ANSI|FILE_SHARE_READ|FILE_SHARE_WRITE,0,CP_UTF8);
   if(reader==INVALID_HANDLE) return;
   while(!FileIsEnding(reader))
   {
      string line=FileReadString(reader);
      if(StringFind(line,"MDT2_CANDIDATE_V1,")!=0) continue;
      string columns[];
      if(StringSplit(line,',',columns)<7) continue;
      ulong high=(ulong)StringToInteger(columns[4]),low=(ulong)StringToInteger(columns[5]);
      if((high==0 && low==0) || MQLumeCandidateWasLogged(high,low)) continue;
      int seen=mqlumeCandidateLog.seenCount<512 ? mqlumeCandidateLog.seenCount++ : mqlumeCandidateLog.nextSeen;
      mqlumeSeenCandidateHigh[seen]=high;mqlumeSeenCandidateLow[seen]=low;
      if(mqlumeCandidateLog.seenCount>=512) mqlumeCandidateLog.nextSeen=(seen+1)%512;
   }
   FileClose(reader);
}


struct MQLumePositionSnapshot
{
   ulong ticket;
   ulong identifier;
   long magic;
   ENUM_POSITION_TYPE type;
   double volume;
   double openPrice;
   double profit;
   double swap;
   double stopLoss;
   double takeProfit;
};

struct MQLumeProtectionState
{
   ulong identifier;
   double peakMoney;
   double peakPer001;
   double trackedVolume;
   double virtualStop;
   double lockedMoney;
   int confirmQuotes;
   long lastConfirmMsc;
};

struct MQLumeProtectionConfig
{
   bool lockEnabled;
   bool adaptiveLock;
   bool spikeShield;
   int protectionMode;
   double lockStartPer001;
   double lockPercent;
   double adaptiveThreshold;
   double adaptiveLowPercent;
   double adaptiveHighPercent;
   int requiredConfirmQuotes;
   double spreadTrigger;
   double immediatePenetration;
   double pipSize;
   double point;
   int digits;
   double tickValue;
   double tickValueProfit;
   double tickValueLoss;
   double tickSize;
};

enum MQLumeLockDecision
{
   MQLume_LOCK_NOT_TRIGGERED,
   MQLume_LOCK_WAIT_FOR_QUOTE,
   MQLume_LOCK_REQUEST_CLOSE
};

struct MQLumeProtectionUpdate
{
   bool peakChanged;
   bool stopChanged;
   bool lockActive;
   MQLumeLockDecision decision;
};

// Calculate virtual protection from a single position snapshot.
// Persistence and broker requests are handled by the execution layer.
// MQLume | https://mqlume.com
// Price precision and virtual protection


// Return the price whose profit plus swap is lockedMoney.
double MQLumeLockPrice(const bool buy,const double openPrice,const double lockedMoney,
                   const double swap,const double volume,const double tickValue,
                   const double tickSize)
{
   if(!MathIsValidNumber(openPrice) || !MathIsValidNumber(lockedMoney) ||
      !MathIsValidNumber(swap) || !MathIsValidNumber(volume) ||
      !MathIsValidNumber(tickValue) || !MathIsValidNumber(tickSize) ||
      openPrice<=0.0 || lockedMoney<=0.0 || volume<=0.0 || tickValue<=0.0 || tickSize<=0.0)
      return 0.0;
   const double moneyPerPrice=(volume*tickValue)/tickSize;
   if(!MathIsValidNumber(moneyPerPrice) || moneyPerPrice<=0.0)
      return 0.0;
   const double delta=(lockedMoney-swap)/moneyPerPrice;
   const double price=openPrice+(buy ? delta : -delta);
   return MathIsValidNumber(price) && price>0.0 ? price : 0.0;
}

// Preserve the per-volume peak on partial closes.
bool MQLumeUpdateProfitPeak(const double netProfit,const double volume,
                        MQLumeProtectionState &state)
{
   if(volume<=0.0 || !MathIsValidNumber(volume))
      return false;
   const double difference=MathAbs(volume-state.trackedVolume);
   bool changed=difference>VOLUME_COMPARISON_TOLERANCE;
   if(changed)
   {
      if(state.trackedVolume>0.0 && volume<state.trackedVolume-VOLUME_COMPARISON_TOLERANCE)
         state.peakMoney=MathIsValidNumber(state.peakPer001) && state.peakPer001>0.0
                         ? (volume/0.01)*state.peakPer001 : 0.0;
      else if(state.trackedVolume<=0.0 || volume>state.trackedVolume+VOLUME_COMPARISON_TOLERANCE)
         state.peakPer001=MathIsValidNumber(state.peakMoney)
                          ? MathMax(0.0,state.peakMoney)/(volume/0.01) : 0.0;
   }
   if(netProfit>state.peakMoney)
   {
      state.peakMoney=netProfit;
      state.peakPer001=MathIsValidNumber(netProfit)
                       ? MathMax(0.0,netProfit)/(volume/0.01) : 0.0;
      changed=true;
   }
   state.trackedVolume=volume;
   return changed;
}

// Never loosen the existing virtual price.
bool MQLumeTightenVirtualStop(const bool buy,const double requestedPrice,
                          const double point,const int digits,
                          MQLumeProtectionState &state)
{
   if(requestedPrice<=0.0)
      return false;
   const double price=NormalizeDouble(requestedPrice,digits);
   if(state.virtualStop>0.0)
   {
      if(buy && price<=state.virtualStop+point*0.5)
         return false;
      if(!buy && price>=state.virtualStop-point*0.5)
         return false;
   }
   state.virtualStop=price;
   return true;
}

// Quote identity is time_msc, not tick count.
MQLumeLockDecision MQLumeEvaluateLockCross(const MQLumePositionSnapshot &position,
                                       const MqlTick &tick,
                                       const MQLumeProtectionConfig &config,
                                       MQLumeProtectionState &state)
{
   if(!config.lockEnabled)
      return MQLume_LOCK_NOT_TRIGGERED;
   const bool buy=position.type==POSITION_TYPE_BUY;
   const double currentNet=position.profit+position.swap;
   const bool moneyCross=state.lockedMoney>0.0 && currentNet<=state.lockedMoney;
   const bool priceCross=state.virtualStop>0.0 &&
                         (buy ? tick.bid<=state.virtualStop : tick.ask>=state.virtualStop);
   if(!moneyCross && !priceCross)
   {
      state.confirmQuotes=0;
      state.lastConfirmMsc=0;
      return MQLume_LOCK_NOT_TRIGGERED;
   }
   if(config.spikeShield && config.protectionMode==MQLumeProtection_VirtualOnly)
   {
      const double unit=config.pipSize>0.0 ? config.pipSize : config.point;
      double spread=0.0,penetration=0.0;
      if(unit>0.0)
      {
         spread=MathMax(0.0,(tick.ask-tick.bid)/unit);
         if(state.virtualStop>0.0)
            penetration=MathMax(0.0,(buy ? state.virtualStop-tick.bid
                                         : tick.ask-state.virtualStop)/unit);
      }
      if(spread>config.spreadTrigger && penetration<config.immediatePenetration)
      {
         const long quoteMsc=tick.time_msc>0 ? tick.time_msc : (long)tick.time*1000;
         if(state.lastConfirmMsc!=quoteMsc)
         {
            state.lastConfirmMsc=quoteMsc;
            ++state.confirmQuotes;
         }
         if(state.confirmQuotes<config.requiredConfirmQuotes)
            return MQLume_LOCK_WAIT_FOR_QUOTE;
      }
      state.confirmQuotes=0;
      state.lastConfirmMsc=0;
   }
   return MQLume_LOCK_REQUEST_CLOSE;
}

MQLumeProtectionUpdate MQLumeUpdateMoonLock(const MQLumePositionSnapshot &position,
                                        const MqlTick &tick,
                                        const MQLumeProtectionConfig &config,
                                        MQLumeProtectionState &state)
{
   MQLumeProtectionUpdate result;
   result.peakChanged=false;
   result.stopChanged=false;
   result.lockActive=false;
   result.decision=MQLume_LOCK_NOT_TRIGGERED;
   if(!config.lockEnabled || position.volume<=0.0)
      return result;
   result.peakChanged=MQLumeUpdateProfitPeak(position.profit+position.swap,position.volume,state);
   if(state.peakMoney>0.0 && state.peakMoney>=(position.volume/0.01)*config.lockStartPer001)
   {
      const double percent=config.adaptiveLock
                           ? (state.peakPer001>=config.adaptiveThreshold
                              ? config.adaptiveHighPercent : config.adaptiveLowPercent)
                           : config.lockPercent;
      const double locked=state.peakMoney*(percent/100.0);
      if(locked>0.0)
      {
         state.lockedMoney=locked;
         result.lockActive=true;
         double value=locked-position.swap<0.0 ? config.tickValueLoss : config.tickValueProfit;
         if(!MathIsValidNumber(value) || value<=0.0)
            value=MathIsValidNumber(config.tickValue) ? MathMax(0.0,config.tickValue) : 0.0;
         const double price=MQLumeLockPrice(position.type==POSITION_TYPE_BUY,position.openPrice,
                                        locked,position.swap,position.volume,value,config.tickSize);
         if(price>0.0)
            result.stopChanged=MQLumeTightenVirtualStop(position.type==POSITION_TYPE_BUY,
                                                   NormalizeDouble(price,config.digits),
                                                   config.point,config.digits,state);
         result.decision=MQLumeEvaluateLockCross(position,tick,config,state);
      }
   }
   else if(state.virtualStop>0.0)
      result.decision=MQLumeEvaluateLockCross(position,tick,config,state);
   return result;
}


struct MQLumeVolumeRules
{
   double minimum;
   double maximum;
   double step;
   int digits;
};

// Risk lots use a grid anchored at the minimum.
double MQLumeNormalizeRiskLots(const double requested,const MQLumeVolumeRules &rules)
{
   const double step=rules.step>0.0 ? rules.step : 0.01;
   const double minimum=rules.minimum>0.0 ? rules.minimum : step;
   if(requested+1e-10<minimum)
      return 0.0;
   const double capped=rules.maximum>0.0 ? MathMin(requested,rules.maximum) : requested;
   const double lots=step*MathFloor((capped-minimum)/step+1e-7)+minimum;
   return lots>=minimum ? NormalizeDouble(lots,rules.digits) : 0.0;
}

// Its step grid starts at zero.
double MQLumeFixedLots(const double requested,const MQLumeVolumeRules &rules)
{
   const double step=rules.step>0.0 ? rules.step : 0.01;
   const double lots=MathMax(rules.minimum,requested);
   const double capped=rules.maximum>0.0 ? MathMin(lots,rules.maximum) : lots;
   return NormalizeDouble(MathFloor(capped/step+1e-7)*step,rules.digits);
}

int MQLumeEffectiveSizingMode(const int configuredMode,const bool tester)
{
   if(configuredMode!=MQLumeSizing_Auto) return configuredMode;
   if(tester) return MQLumeSizing_Risk2;
   return MQLumeSizing_Fixed;
}

double MQLumeRiskPercent(const int effectiveMode,const double customPercent)
{
   switch(effectiveMode)
   {
      case MQLumeSizing_Risk1: return 1.0;
      case MQLumeSizing_Risk2: return 2.0;
      case MQLumeSizing_Custom: return MathMax(0.0,customPercent);
      case MQLumeSizing_Growth: return 1.0;
   }
   return 0.0;
}

// Supply this normalized volume to OrderCalcProfit; use loss/probeVolume below.
double MQLumeRiskProbeVolume(const MQLumeVolumeRules &rules)
{
   if(rules.step<=0.0)
      return 0.0;
   const double minimum=rules.minimum>0.0 ? rules.minimum : rules.step;
   const double ceiling=rules.maximum>0.0 ? MathMin(1.0,rules.maximum) : 1.0;
   const double requested=MathMax(minimum,ceiling);
   const double volume=NormalizeDouble(rules.step*MathFloor((requested-minimum)/rules.step+1e-7)
                                          +minimum,rules.digits);
   if(!MathIsValidNumber(volume) || volume<minimum ||
      (rules.maximum>0.0 && volume>rules.maximum))
      return 0.0;
   return volume;
}

// Size risk from the supplied OrderCalcProfit result.
double MQLumeRiskLots(const int configuredMode,const bool tester,const double customPercent,
                  const double balance,const double probeVolume,const double probeProfit,
                  const double adaptiveMultiplier,const bool adaptiveEnabled,
                  const int aiMode,const double maximumRiskLot,const MQLumeVolumeRules &rules)
{
   const int mode=MQLumeEffectiveSizingMode(configuredMode,tester);
   const double percent=MQLumeRiskPercent(mode,customPercent);
   if(percent<=0.0 || balance<=0.0 || probeVolume<=0.0 || probeProfit>=0.0)
      return 0.0;
   const double lossPerLot=-probeProfit/probeVolume;
   if(lossPerLot<=0.0)
      return 0.0;
   double multiplier=1.0;
   if(adaptiveEnabled && (aiMode==MQLumeAi_Conservative || aiMode==MQLumeAi_MoreTrades) && mode!=MQLumeSizing_Fixed && mode!=MQLumeSizing_Growth && configuredMode!=MQLumeSizing_Auto)
      multiplier=adaptiveMultiplier;
   if(!MathIsValidNumber(multiplier) || multiplier<=0.0)
      return 0.0;
   double lots=((percent/100.0)*balance)/lossPerLot;
   if(configuredMode==MQLumeSizing_Growth && lots+1e-10<0.01)
   {
      if(maximumRiskLot>0.0 && maximumRiskLot+1e-10<0.01)
         return 0.0;
      return MQLumeNormalizeRiskLots(0.01,rules);
   }
   if(lots+1e-10<rules.minimum)
      return 0.0;
   lots=MathMax(rules.minimum,lots*multiplier);
   if(maximumRiskLot>0.0)
      lots=MathMin(lots,maximumRiskLot);
   return MQLumeNormalizeRiskLots(lots,rules);
}

// Retry scheduling is a deferred retry, never Sleep().
int MQLumeCloseRetrySeconds(const uint retcode,const int lastError)
{
   if(retcode==TRADE_RETCODE_SERVER_DISABLES_AT)
      return 60;
   if(retcode==TRADE_RETCODE_CLIENT_DISABLES_AT || lastError==4752)
      return 1;
   if(retcode==TRADE_RETCODE_MARKET_CLOSED)
      return 60;
   return retcode==TRADE_RETCODE_TOO_MANY_REQUESTS ? 2 : 1;
}

// Broker filling flags: prefer FOK, then IOC, otherwise RETURN.
ENUM_ORDER_TYPE_FILLING MQLumeCloseFilling(const long fillingFlags)
{
   if((fillingFlags&SYMBOL_FILLING_FOK)!=0)
      return ORDER_FILLING_FOK;
   if((fillingFlags&SYMBOL_FILLING_IOC)!=0)
      return ORDER_FILLING_IOC;
   return ORDER_FILLING_RETURN;
}

enum MQLumeExecutionLane
{
   MQLume_ENTRY_LANE=0,
   MQLume_MODIFY_LANE=1,
   MQLume_CLOSE_LANE=2,
   MQLume_DELETE_LANE=3
};

struct MQLumeTradeContext
{
   string symbol;
   string server;
   long login;
   long currentBase;
   int previousBase;
   int legacyBase;
   MQLumeQuickSetup quickSetup;
   bool enabled[9];
   ENUM_TIMEFRAMES triggerTimeframes[9];
   bool tester;
   bool persistVirtual;
   bool tradeAllowed;
   bool entryAllowed;
   bool entryRetryAllowed;
   bool deleteAllowed;
   bool fastMode;
   bool measureTradeLatency;
   bool hasCachedTick;
   MqlTick cachedTick;
   datetime now;
   long tickSequence;
   double point;
   int digits;
   int protectionMode;
};

struct MQLumeCloseIntent
{
   ulong identifier;
   int reason;
   datetime nextAttempt;
   int attempts;
   bool hadRetry;
   bool persistDirty;
   datetime persistRetry;
   datetime firstAbsence;
   int absenceCount;
   long lastAbsenceTick;
};

struct MQLumeTrackedPosition
{
   MQLumeProtectionState protection;
   MQLumeCloseIntent close;
   double generalStop;
   datetime generalRetry;
   datetime mirrorRetry;
   bool migrationPending;
   bool migrationConflict;
   double migrationPeak;
   datetime migrationRetry;
};

struct MQLumeExecutionState
{
   MQLumeTrackedPosition positions[512];
   int positionCount;
   MQLumeCloseIntent emergency[32];
   int emergencyCount;
   datetime laneUntil[4];
   datetime deleteNext;
   datetime closeBudgetSecond;
   int closeBudgetUsed;
   ulong lastBudgetPosition;
   ulong lastObjectMagic;
   int entrySendCount;
   bool expiryFallback;
   ENUM_ORDER_TYPE_TIME fallbackTimeType;
   datetime fallbackEarliestExpiry;
   bool pendingDirty;
   bool positionsDirty;
   bool persistenceDirty;
   ulong persistenceLastFlushMsc;
   bool cleanupPending;
   datetime cleanupNext;
   datetime takeProfitRepairNext;
   datetime pivotLowBar[9];
   datetime pivotHighBar[9];
   datetime pivotLowNext[9];
   datetime pivotHighNext[9];
   double pivotLowValue[9];
   double pivotHighValue[9];
   datetime recoveredBuyBar[9];
   datetime recoveredSellBar[9];
};

struct MQLumeTradeOutcome
{
   bool attempted;
   bool sent;
   bool accepted;
   bool checkRejected;
   bool partial;
   bool presentAfter;
   bool coherentAbsence;
   int lastError;
   ulong latencyMicroseconds;
   double remainingVolume;
   MqlTradeRequest request;
   MqlTradeResult result;
   MqlTradeCheckResult check;
};

// Trade permissions and quote access for order execution.
// Entry checks may refresh news and spread conditions after OrderCheck.
// MQLume | https://mqlume.com
// Trade execution
class MQLumeExecutionHooks
{
public:
   virtual bool AllowTrade(const MQLumeTradeContext &context) { return context.tradeAllowed; }
   virtual bool ReadQuote(const MQLumeTradeContext &context,MqlTick &tick)
   { return MQLumeProtectionTick(context,tick); }
   virtual bool AllowEntry(const MQLumeTradeContext &context,const long magic,const ENUM_ORDER_TYPE type)
   { return context.entryAllowed; }
   virtual bool AllowEntryAfterCheck(const MQLumeTradeContext &context,const long magic,
                                    const ENUM_ORDER_TYPE type,const int attempt)
   { return AllowEntry(context,magic,type); }
   virtual bool AllowEntryRetry(const MQLumeTradeContext &context) { return context.entryRetryAllowed; }
   virtual void PendingDeleteResult(const ulong ticket,const bool sent,const uint retcode,const int error) {}
};

bool MQLumeTradeAccepted(const bool sent,const uint retcode)
{
   return sent && (retcode==TRADE_RETCODE_PLACED || retcode==TRADE_RETCODE_DONE ||
                   retcode==TRADE_RETCODE_NO_CHANGES);
}

datetime MQLumeReliableServerTime()
{
   const datetime current=TimeCurrent(),server=TimeTradeServer();
   const datetime latest=current>server ? current : server;
   return latest>0 ? latest : TimeLocal();
}

int MQLumeLaneRetrySeconds(const MQLumeExecutionLane lane,const uint retcode,const int error)
{
   if(retcode==TRADE_RETCODE_SERVER_DISABLES_AT) return 60;
   if(retcode==TRADE_RETCODE_CLIENT_DISABLES_AT || error==4752) return 1;
   if(retcode==TRADE_RETCODE_TIMEOUT || retcode==TRADE_RETCODE_LOCKED ||
      retcode==TRADE_RETCODE_CONNECTION) return 1;
   if(retcode==TRADE_RETCODE_MARKET_CLOSED) return 60;
   if(retcode==TRADE_RETCODE_TOO_MANY_REQUESTS) return 2;
   if(lane==MQLume_MODIFY_LANE && retcode==TRADE_RETCODE_INVALID_STOPS) return 1;
   if((lane==MQLume_MODIFY_LANE || lane==MQLume_DELETE_LANE) && retcode==TRADE_RETCODE_FROZEN) return 1;
   return 0;
}

bool MQLumeRecordTradeFailure(MQLumeExecutionState &state,const MQLumeExecutionLane lane,
                          const uint retcode,const int error,const datetime now)
{
   const int delay=MQLumeLaneRetrySeconds(lane,retcode,error);
   if(delay>0 && state.laneUntil[lane]<now+delay) state.laneUntil[lane]=now+delay;
   return retcode==TRADE_RETCODE_SERVER_DISABLES_AT ||
          retcode==TRADE_RETCODE_CLIENT_DISABLES_AT || error==4752;
}

void MQLumeSendRequest(MqlTradeRequest &request,MQLumeTradeOutcome &outcome,const bool measureLatency=false)
{
   request.comment=MQLumeTradeLabel(request.comment);
   outcome.request=request;
   ZeroMemory(outcome.result);
   ResetLastError();
   outcome.attempted=true;
   const ulong started=measureLatency ? GetMicrosecondCount() : 0;
   outcome.sent=SendOrderWithUserComment(request,outcome.result);
   outcome.latencyMicroseconds=started>0 ? GetMicrosecondCount()-started : 0;
   outcome.lastError=GetLastError();
   outcome.accepted=MQLumeTradeAccepted(outcome.sent,outcome.result.retcode);
   outcome.partial=outcome.result.retcode==TRADE_RETCODE_DONE_PARTIAL;
}

bool MQLumeReadPosition(const ulong ticket,MQLumePositionSnapshot &position)
{
   if(ticket==0 || !PositionSelectByTicket(ticket)) return false;
   position.ticket=ticket;
   position.identifier=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
   position.magic=PositionGetInteger(POSITION_MAGIC);
   position.type=(ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
   position.volume=PositionGetDouble(POSITION_VOLUME);
   position.openPrice=PositionGetDouble(POSITION_PRICE_OPEN);
   position.profit=PositionGetDouble(POSITION_PROFIT);
   position.swap=PositionGetDouble(POSITION_SWAP);
   position.stopLoss=PositionGetDouble(POSITION_SL);
   position.takeProfit=PositionGetDouble(POSITION_TP);
   return true;
}

// this scan intentionally re-reads total while trading changes the list.
bool MQLumeFindPositionByIdentifier(const MQLumeTradeContext &context,const ulong identifier,
                                MQLumePositionSnapshot &position)
{
   for(int i=0;i<PositionsTotal();i++)
   {
      const ulong ticket=PositionGetTicket(i);
      if(ticket==0 || PositionGetString(POSITION_SYMBOL)!=context.symbol ||
         (ulong)PositionGetInteger(POSITION_IDENTIFIER)!=identifier) continue;
      if(MQLumeRecognizeMagic(PositionGetInteger(POSITION_MAGIC),context.currentBase,
                          context.previousBase,context.legacyBase,context.quickSetup,context.enabled)<0)
         continue;
      return MQLumeReadPosition(ticket,position);
   }
   return false;
}

void MQLumeResetAbsence(MQLumeCloseIntent &intent)
{
   intent.firstAbsence=0;
   intent.absenceCount=0;
   intent.lastAbsenceTick=-1;
}

// all symbols are checked, then two different ticks and elapsed
// server time are required. A successful send is not proof that a position left.
bool MQLumeConfirmPositionAbsent(const MQLumeTradeContext &context,MQLumeCloseIntent &intent)
{
   if(intent.identifier==0) return false;
   for(int i=0;i<PositionsTotal();i++)
      if(PositionGetTicket(i)!=0 && (ulong)PositionGetInteger(POSITION_IDENTIFIER)==intent.identifier)
      { MQLumeResetAbsence(intent); return false; }
   if(intent.lastAbsenceTick==context.tickSequence) return false;
   intent.lastAbsenceTick=context.tickSequence;
   if(intent.absenceCount>0 && intent.firstAbsence>0)
   {
      ++intent.absenceCount;
      return context.now>intent.firstAbsence && intent.absenceCount>1;
   }
   intent.firstAbsence=context.now;
   intent.absenceCount=1;
   return false;
}

uint MQLumeIdentityHash(const string text)
{
   uint hash=0x811c9dc5;
   for(int i=0;i<StringLen(text);i++) hash=(hash^(uint)StringGetCharacter(text,i))*0x1000193;
   return hash;
}

string MQLumePersistenceKey(const MQLumeTradeContext &context,const string prefix,const ulong identifier)
{
   const uint hash=MQLumeIdentityHash(context.server+"|"+context.symbol);
   return StringFormat("%s.%I64d.%d.%I64u",prefix,context.login,(int)hash,identifier);
}

string MQLumeLegacyPersistenceKey(const MQLumeTradeContext &context,const string prefix,
                              const ulong identifier,const int base)
{
   const uint hash=MQLumeIdentityHash(context.server+"|"+context.symbol+"|"+IntegerToString(base));
   return StringFormat("%s.%I64d.%d.%I64u",prefix,context.login,(int)hash,identifier);
}

bool MQLumeReadMigratedValue(const MQLumeTradeContext &context,const string currentPrefix,
                         const string legacyPrefix,const ulong identifier,double &value)
{
   if(context.tester) return false;
   const string key=MQLumePersistenceKey(context,currentPrefix,identifier);
   if(GlobalVariableCheck(key)) { value=GlobalVariableGet(key); return true; }
   int bases[3];
   bases[0]=(int)context.currentBase; bases[1]=context.previousBase; bases[2]=context.legacyBase;
   for(int i=0;i<3;i++)
   {
      if(i>0 && bases[i]<=0) continue;
      const string legacy=MQLumeLegacyPersistenceKey(context,legacyPrefix,identifier,bases[i]);
      if(!GlobalVariableCheck(legacy)) continue;
      value=GlobalVariableGet(legacy);
      GlobalVariableSet(key,value);
      return true;
   }
   return false;
}

void MQLumeDeletePersistenceValue(const MQLumeTradeContext &context,const string currentPrefix,
                              const string legacyPrefix,const ulong identifier)
{
   if(context.tester) return;
   GlobalVariableDel(MQLumePersistenceKey(context,currentPrefix,identifier));
   if(legacyPrefix=="") return;
   GlobalVariableDel(MQLumeLegacyPersistenceKey(context,legacyPrefix,identifier,(int)context.currentBase));
   if(context.previousBase>0)
      GlobalVariableDel(MQLumeLegacyPersistenceKey(context,legacyPrefix,identifier,context.previousBase));
   if(context.legacyBase>0)
      GlobalVariableDel(MQLumeLegacyPersistenceKey(context,legacyPrefix,identifier,context.legacyBase));
}

void MQLumePersistCloseIntent(const MQLumeTradeContext &context,MQLumeCloseIntent &intent)
{
   if(context.tester || intent.identifier==0 || intent.reason==0) return;
   const string key=MQLumePersistenceKey(context,"MQLumeCL4",intent.identifier);
   double stored=0.0;
   ResetLastError();
   const bool exists=GlobalVariableGet(key,stored);
   const int error=GetLastError();
   if(!exists && error!=0 && error!=4501)
   { intent.persistDirty=true; intent.persistRetry=context.now+1; return; }
   if(exists && stored==2.0 && intent.reason<2)
   { intent.reason=2; intent.persistDirty=true; intent.persistRetry=0; }
   if(exists && stored==(double)intent.reason && !intent.persistDirty) return;
   intent.persistDirty=true;
   if(context.now<intent.persistRetry) return;
   ResetLastError();
   bool saved=true;
   if(!exists) saved=GlobalVariableSet(key,(double)intent.reason)>0;
   else if(stored!=(double)intent.reason)
      saved=GlobalVariableSetOnCondition(key,(double)intent.reason,stored);
   if(saved)
   {
      ResetLastError();
      GlobalVariablesFlush();
      saved=GetLastError()==0;
   }
   intent.persistDirty=!saved;
   intent.persistRetry=saved ? 0 : context.now+1;
}

void MQLumePersistEmergencyReason(const MQLumeTradeContext &context,MQLumeCloseIntent &intent)
{
   if(context.tester || intent.identifier==0) return;
   double persisted=0.0;
   if(MQLumeReadMigratedValue(context,"MQLumeCL4","MQLumeCL3",intent.identifier,persisted))
   {
      const int reason=(int)MathRound(persisted);
      if(reason==1 || reason==2) intent.reason=MathMax(intent.reason,reason);
   }
   if(GlobalVariableSet(MQLumePersistenceKey(context,"MQLumeCL4",intent.identifier),(double)intent.reason)>0)
      GlobalVariablesFlush();
}

void MQLumePersistPositionPeak(const MQLumeTradeContext &context,MQLumeExecutionState &state,const int index)
{
   if(context.tester || index<0 || index>=state.positionCount) return;
   const ulong identifier=state.positions[index].protection.identifier;
   if(identifier==0 || state.positions[index].protection.trackedVolume<=0.0) return;
   const bool pending=state.positions[index].migrationPending;
   GlobalVariableSet(MQLumePersistenceKey(context,pending ? SAVED_PENDING_PEAK_PER_UNIT_KEY : SAVED_PEAK_PER_UNIT_KEY,identifier),
                     state.positions[index].protection.peakPer001);
   GlobalVariableSet(MQLumePersistenceKey(context,pending ? SAVED_PENDING_VOLUME_KEY : SAVED_TRACKED_VOLUME_KEY,identifier),
                     state.positions[index].protection.trackedVolume);
   if(!pending)
      GlobalVariableSet(MQLumePersistenceKey(context,SAVED_PEAK_MONEY_KEY,identifier),state.positions[index].protection.peakMoney);
   state.persistenceDirty=true;
}

void MQLumeRestorePositionState(const MQLumeTradeContext &context,const MQLumePositionSnapshot &position,
                            MQLumeTrackedPosition &slot)
{
   ZeroMemory(slot);
   slot.protection.identifier=position.identifier;
   slot.protection.trackedVolume=position.volume;
   slot.close.identifier=position.identifier;
   MQLumeResetAbsence(slot.close);
   if(context.tester) return;
   double peak=0.0,unit=0.0,previousVolume=0.0;
   bool hasPeak=MQLumeReadMigratedValue(context,SAVED_PEAK_MONEY_KEY,OLDER_PEAK_MONEY_KEY,position.identifier,peak);
   if(!hasPeak)
   {
      const string oldest=StringFormat("MQLumePL.%I64d.%s.%I64u",context.login,context.symbol,position.identifier);
      if(GlobalVariableCheck(oldest))
      {
         hasPeak=true;
         peak=GlobalVariableGet(oldest);
         GlobalVariableSet(MQLumePersistenceKey(context,SAVED_PEAK_MONEY_KEY,position.identifier),peak);
      }
   }
   const bool hasUnit=GlobalVariableGet(MQLumePersistenceKey(context,SAVED_PEAK_PER_UNIT_KEY,position.identifier),unit)
                      && MathIsValidNumber(unit) && unit>=0.0;
   GlobalVariableGet(MQLumePersistenceKey(context,SAVED_TRACKED_VOLUME_KEY,position.identifier),previousVolume);
   bool consistent=false;
   if(hasPeak && hasUnit && MathIsValidNumber(previousVolume) && previousVolume>0.0 &&
      MathIsValidNumber(peak) && peak>=0.0 && MathIsValidNumber(position.volume) && position.volume>0.0)
   {
      const double expected=(previousVolume/0.01)*unit;
      const double tolerance=MathMax(1e-8,MathMax(MathAbs(expected),MathAbs(peak))*1e-8);
      consistent=MathIsValidNumber(expected) && MathAbs(expected-peak)<=tolerance;
      if(consistent)
      {
         slot.protection.peakMoney=peak;
         slot.protection.peakPer001=unit;
         if(position.volume<previousVolume-VOLUME_COMPARISON_TOLERANCE)
            slot.protection.peakMoney=(position.volume/0.01)*unit;
         else if(position.volume>previousVolume+VOLUME_COMPARISON_TOLERANCE)
            slot.protection.peakPer001=peak/(position.volume/0.01);
      }
   }
   if(!consistent)
   {
      if((hasPeak || hasUnit) && position.volume>0.0 && MathIsValidNumber(position.volume) &&
         MathIsValidNumber(position.profit+position.swap))
      {
         slot.protection.peakMoney=MathMax(0.0,position.profit+position.swap);
         slot.protection.peakPer001=slot.protection.peakMoney/(position.volume/0.01);
      }
      slot.migrationConflict=hasUnit;
      slot.migrationPending=(hasPeak && peak>0.0) || hasUnit;
      slot.migrationPeak=slot.migrationPending ? peak : 0.0;
   }
   if(context.persistVirtual)
   {
      MQLumeReadMigratedValue(context,"MQLumePF4","MQLumePF3",position.identifier,slot.generalStop);
      MQLumeReadMigratedValue(context,"MQLumeML4","MQLumeML3",position.identifier,slot.protection.virtualStop);
   }
   double reason=0.0,retry=0.0;
   if(MQLumeReadMigratedValue(context,"MQLumeCL4","MQLumeCL3",position.identifier,reason))
   {
      const int recovered=(int)MathRound(reason);
      if(recovered==1 || recovered==2) { slot.close.reason=recovered; slot.close.hadRetry=true; }
   }
   if(MQLumeReadMigratedValue(context,"MQLumeCR4","MQLumeCR3",position.identifier,retry))
      slot.close.nextAttempt=(datetime)MathRound(retry);
}

int MQLumeTrackPosition(const MQLumeTradeContext &context,MQLumeExecutionState &state,
                     const MQLumePositionSnapshot &position)
{
   if(position.identifier==0) return -1;
   int empty=-1;
   for(int i=0;i<state.positionCount;i++)
   {
      if(state.positions[i].protection.identifier==position.identifier)
      { MQLumeResetAbsence(state.positions[i].close); return i; }
      if(empty<0 && state.positions[i].protection.identifier==0) empty=i;
   }
   if(empty<0 && state.positionCount<512) empty=state.positionCount++;
   if(empty<0) return -1;
   MQLumeRestorePositionState(context,position,state.positions[empty]);
   MQLumePersistPositionPeak(context,state,empty);
   return empty;
}

bool MQLumeSessionAllowsDelete(const string symbol,const datetime now)
{
   return MQLumeBrokerSessionAllows(symbol,now);
}

bool MQLumeResolveExpirationFallback(const string symbol,ENUM_ORDER_TYPE_TIME &type)
{
   const long flags=SymbolInfoInteger(symbol,SYMBOL_EXPIRATION_MODE);
   if(flags==0 || (flags&SYMBOL_EXPIRATION_GTC)!=0) { type=ORDER_TIME_GTC; return true; }
   if((flags&SYMBOL_EXPIRATION_DAY)!=0) { type=ORDER_TIME_DAY; return true; }
   return false;
}

void MQLumeResolvePendingExpiration(const MQLumeTradeContext &context,const MQLumeExecutionState &state,
                                const int expiryHours,const bool weekendShield,
                                const datetime weekendCutoff,ENUM_ORDER_TYPE_TIME &type,datetime &expiration)
{
   const long flags=SymbolInfoInteger(context.symbol,SYMBOL_EXPIRATION_MODE);
   const datetime normal=context.now+(expiryHours>0 ? expiryHours*3600 : 86400);
   expiration=0;
   if(state.expiryFallback) { type=state.fallbackTimeType; return; }
   if(weekendShield && (flags&SYMBOL_EXPIRATION_SPECIFIED)!=0 && normal>context.now)
   {
      type=ORDER_TIME_SPECIFIED;
      expiration=weekendCutoff>context.now ? MathMin(normal,weekendCutoff) : normal;
      return;
   }
   if(flags==0 || (flags&SYMBOL_EXPIRATION_GTC)!=0) type=ORDER_TIME_GTC;
   else if((flags&SYMBOL_EXPIRATION_DAY)!=0) type=ORDER_TIME_DAY;
   else if((flags&SYMBOL_EXPIRATION_SPECIFIED)!=0) { type=ORDER_TIME_SPECIFIED; expiration=normal; }
   else if((flags&SYMBOL_EXPIRATION_SPECIFIED_DAY)!=0) { type=ORDER_TIME_SPECIFIED_DAY; expiration=normal; }
   else type=ORDER_TIME_GTC;
}

bool MQLumePlacePending(const MQLumeTradeContext &context,MQLumeExecutionState &state,MQLumeExecutionHooks &hooks,
                     const long magic,const ENUM_ORDER_TYPE type,const double volume,
                     const double entry,const double sl,const double tp,
                     const ENUM_ORDER_TYPE_TIME timeType,const datetime expiration,
                     const string comment,MQLumeTradeOutcome &outcome)
{
   ZeroMemory(outcome);
   if(!context.entryAllowed || !hooks.AllowEntry(context,magic,type) || !hooks.AllowTrade(context) ||
      context.now<state.laneUntil[MQLume_ENTRY_LANE]) return false;
   MqlTradeRequest request={};
   request.action=TRADE_ACTION_PENDING;
   request.symbol=context.symbol;
   request.magic=(ulong)magic;
   request.type=type;
   request.volume=volume;
   request.price=NormalizeDouble(entry,context.digits);
   request.sl=NormalizeDouble(sl,context.digits);
   request.tp=NormalizeDouble(tp,context.digits);
   request.type_time=timeType;
   request.expiration=expiration;
   request.comment=MQLumeTradeLabel(comment);
   request.type_filling=ORDER_FILLING_RETURN;
   request.deviation=5000;
   bool fallback=false;
   for(int attempt=0;attempt<2;attempt++)
   {
      if(attempt>0 && !hooks.AllowEntryRetry(context)) return false;
      ZeroMemory(outcome.check);
      outcome.request=request;
      ResetLastError();
      const ulong checkStarted=context.measureTradeLatency ? GetMicrosecondCount() : 0;
      const bool checked=CheckOrderWithUserComment(request,outcome.check);
      outcome.latencyMicroseconds=checkStarted>0 ? GetMicrosecondCount()-checkStarted : 0;
      outcome.lastError=GetLastError();
      if(attempt==0 && outcome.check.retcode==TRADE_RETCODE_INVALID_EXPIRATION &&
         (request.type_time==ORDER_TIME_SPECIFIED || request.type_time==ORDER_TIME_SPECIFIED_DAY) &&
         MQLumeResolveExpirationFallback(context.symbol,request.type_time))
      { request.expiration=0; fallback=true; continue; }
      if(!checked)
      {
         outcome.checkRejected=true;
         MQLumeRecordTradeFailure(state,MQLume_ENTRY_LANE,outcome.check.retcode,outcome.lastError,context.now);
         return false;
      }
      if(outcome.check.retcode==TRADE_RETCODE_NO_MONEY || outcome.check.margin_free<0.0)
      { outcome.checkRejected=true; return false; }
      if(!hooks.AllowEntryAfterCheck(context,magic,type,attempt)) return false;
      state.entrySendCount++;
      MQLumeSendRequest(request,outcome,context.measureTradeLatency);
      if(outcome.accepted)
      {
         if(expiration>0 && (state.fallbackEarliestExpiry==0 || expiration<state.fallbackEarliestExpiry))
            state.fallbackEarliestExpiry=expiration;
         if(fallback)
         {
            state.expiryFallback=true;
            state.fallbackTimeType=request.type_time;
         }
         state.pendingDirty=true;
         return true;
      }
      MQLumeRecordTradeFailure(state,MQLume_ENTRY_LANE,outcome.result.retcode,outcome.lastError,context.now);
      if(attempt==0 && outcome.result.retcode==TRADE_RETCODE_INVALID_EXPIRATION &&
         (request.type_time==ORDER_TIME_SPECIFIED || request.type_time==ORDER_TIME_SPECIFIED_DAY) &&
         MQLumeResolveExpirationFallback(context.symbol,request.type_time))
      { request.expiration=0; fallback=true; continue; }
      return false;
   }
   return false;
}

void MQLumeSchedulePositionCleanupAt(MQLumeExecutionState &state,const datetime now)
{
   state.cleanupPending=true;
   if(state.cleanupNext<=0 || now<state.cleanupNext) state.cleanupNext=now;
}

void MQLumeSchedulePositionCleanup(const MQLumeTradeContext &context,MQLumeExecutionState &state)
{
   MQLumeSchedulePositionCleanupAt(state,context.now);
}

bool MQLumeModifyPosition(const MQLumeTradeContext &context,MQLumeExecutionState &state,MQLumeExecutionHooks &hooks,
                       const ulong ticket,const double sl,const double tp,MQLumeTradeOutcome &outcome)
{
   ZeroMemory(outcome);
   for(int attempt=0;attempt<2;attempt++)
   {
      if(!hooks.AllowTrade(context) || context.now<state.laneUntil[MQLume_MODIFY_LANE] ||
         !PositionSelectByTicket(ticket)) return false;
      state.lastObjectMagic=(ulong)PositionGetInteger(POSITION_MAGIC);
      MqlTradeRequest request={};
      request.action=TRADE_ACTION_SLTP;
      request.position=ticket;
      request.symbol=PositionGetString(POSITION_SYMBOL);
      request.magic=(ulong)PositionGetInteger(POSITION_MAGIC);
      request.sl=NormalizeDouble(sl,context.digits);
      request.tp=NormalizeDouble(tp,context.digits);
      if(IsStopped())
      {
         outcome.sent=false;
         outcome.accepted=false;
         outcome.partial=false;
         outcome.result.retcode=TRADE_RETCODE_CLIENT_DISABLES_AT;
         outcome.lastError=0;
      }
      else MQLumeSendRequest(request,outcome);
      if(outcome.accepted) return true;
      if(MQLumeRecordTradeFailure(state,MQLume_MODIFY_LANE,outcome.result.retcode,outcome.lastError,context.now))
         return false;
   }
   return false;
}

bool MQLumeDeletePending(const MQLumeTradeContext &context,MQLumeExecutionState &state,MQLumeExecutionHooks &hooks,
                      const ulong ticket,const long requestMagic,MQLumeTradeOutcome &outcome)
{
   ZeroMemory(outcome);
   if(!context.deleteAllowed || !hooks.AllowTrade(context) ||
      MQLumeReliableServerTime()<state.laneUntil[MQLume_DELETE_LANE]) return false;
   const datetime sessionTime=MQLumeReliableServerTime();
   if(sessionTime<state.deleteNext) return false;
   if(!MQLumeSessionAllowsDelete(context.symbol,sessionTime)) { state.deleteNext=sessionTime+1; return false; }
   if(!OrderSelect(ticket)) return true;
   const ENUM_ORDER_TYPE type=(ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
   if(type==ORDER_TYPE_BUY_STOP || type==ORDER_TYPE_SELL_STOP)
   {
      MqlTick tick;
      if(hooks.ReadQuote(context,tick))
      {
         const double freeze=(double)SymbolInfoInteger(context.symbol,SYMBOL_TRADE_FREEZE_LEVEL)*context.point;
         const double quote=type==ORDER_TYPE_BUY_STOP ? tick.ask : tick.bid;
         if(MathAbs(OrderGetDouble(ORDER_PRICE_OPEN)-quote)<=freeze+context.point) return false;
      }
   }
   MqlTradeRequest request={};
   request.action=TRADE_ACTION_REMOVE;
   request.order=ticket;
   request.magic=state.lastObjectMagic;
   if(IsStopped()) outcome.result.retcode=TRADE_RETCODE_CLIENT_DISABLES_AT;
   else MQLumeSendRequest(request,outcome);
   hooks.PendingDeleteResult(ticket,outcome.sent,outcome.result.retcode,outcome.lastError);
   const datetime failureTime=MQLumeLaneRetrySeconds(MQLume_DELETE_LANE,outcome.result.retcode,outcome.lastError)>0
                              ? MQLumeReliableServerTime() : 0;
   MQLumeRecordTradeFailure(state,MQLume_DELETE_LANE,outcome.result.retcode,outcome.lastError,failureTime);
   outcome.presentAfter=OrderSelect(ticket);
   if(!outcome.presentAfter) { state.pendingDirty=true; return true; }
   state.deleteNext=MQLumeReliableServerTime()+MathMax(1,MQLumeLaneRetrySeconds(MQLume_DELETE_LANE,outcome.result.retcode,outcome.lastError));
   return false;
}

bool MQLumeClosePositionOnce(const ulong ticket,MQLumeTradeOutcome &outcome)
{
   ZeroMemory(outcome);
   if(IsStopped()) { outcome.result.retcode=TRADE_RETCODE_CLIENT_DISABLES_AT; return false; }
   if(!PositionSelectByTicket(ticket)) return false;
   const string symbol=PositionGetString(POSITION_SYMBOL);
   const ENUM_POSITION_TYPE side=(ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
   const ENUM_SYMBOL_TRADE_EXECUTION execution=(ENUM_SYMBOL_TRADE_EXECUTION)SymbolInfoInteger(symbol,SYMBOL_TRADE_EXEMODE);
   const long flags=SymbolInfoInteger(symbol,SYMBOL_FILLING_MODE);
   ENUM_ORDER_TYPE_FILLING filling=ORDER_FILLING_FOK;
   if(execution==SYMBOL_TRADE_EXECUTION_MARKET)
   {
      if((flags&SYMBOL_FILLING_FOK)!=0) filling=ORDER_FILLING_FOK;
      else if((flags&SYMBOL_FILLING_IOC)!=0) filling=ORDER_FILLING_IOC;
      else { outcome.result.retcode=TRADE_RETCODE_INVALID_FILL; return false; }
   }
   else if(execution==SYMBOL_TRADE_EXECUTION_EXCHANGE) filling=MQLumeCloseFilling(flags);
   MqlTradeRequest request={};
   request.action=TRADE_ACTION_DEAL;
   request.position=ticket;
   request.symbol=symbol;
   request.volume=PositionGetDouble(POSITION_VOLUME);
   request.magic=(ulong)PositionGetInteger(POSITION_MAGIC);
   request.deviation=5000;
   request.type=side==POSITION_TYPE_BUY ? ORDER_TYPE_SELL : ORDER_TYPE_BUY;
   request.price=SymbolInfoDouble(symbol,side==POSITION_TYPE_BUY ? SYMBOL_BID : SYMBOL_ASK);
   request.type_filling=filling;
   MQLumeSendRequest(request,outcome);
   return outcome.sent;
}

// Position validation is separate from strategy entry.
double MQLumeValidationStop(const MQLumeTradeContext &context,const ENUM_ORDER_TYPE type,const MqlTick &tick)
{
   double point=SymbolInfoDouble(context.symbol,SYMBOL_POINT);
   if(point<=0.0) point=context.point;
   const long stops=SymbolInfoInteger(context.symbol,SYMBOL_TRADE_STOPS_LEVEL);
   const long freeze=SymbolInfoInteger(context.symbol,SYMBOL_TRADE_FREEZE_LEVEL);
   const double distance=MathMax((MathMax(stops,freeze)+10)*point,
                                 2.0*MathMax(tick.ask-tick.bid,point)+10.0*point);
   double tickSize=SymbolInfoDouble(context.symbol,SYMBOL_TRADE_TICK_SIZE);
   if(tickSize<=0.0) tickSize=point;
   const double stop=type==ORDER_TYPE_BUY ? MathFloor((tick.bid-distance)/tickSize+1e-10)*tickSize
                                         : MathCeil((tick.ask+distance)/tickSize-1e-10)*tickSize;
   return NormalizeDouble(stop,context.digits);
}

bool MQLumePlaceValidationTrade(const MQLumeTradeContext &context,MQLumeExecutionState &state,const ENUM_ORDER_TYPE type,
                             const double volume,const double sl,const string comment,
                             MQLumeTradeOutcome &outcome)
{
   ZeroMemory(outcome);
   state.lastObjectMagic=(ulong)(context.currentBase+7777);
   for(int index=PositionsTotal()-1;index>=0;index--)
      if(PositionGetTicket(index)!=0 && PositionGetString(POSITION_SYMBOL)==context.symbol) return false;
   const long modes=SymbolInfoInteger(context.symbol,SYMBOL_ORDER_MODE);
   if((modes&(SYMBOL_ORDER_MARKET|SYMBOL_ORDER_SL))!=(SYMBOL_ORDER_MARKET|SYMBOL_ORDER_SL)) return false;
   const double minimum=SymbolInfoDouble(context.symbol,SYMBOL_VOLUME_MIN);
   const double maximum=SymbolInfoDouble(context.symbol,SYMBOL_VOLUME_MAX);
   const double step=SymbolInfoDouble(context.symbol,SYMBOL_VOLUME_STEP);
   const double limit=SymbolInfoDouble(context.symbol,SYMBOL_VOLUME_LIMIT);
   if(minimum<=0.0 || step<=0.0 || volume<minimum-1e-8 ||
      (maximum>0.0 && volume>maximum+1e-8) || (limit>0.0 && volume>limit+1e-8)) return false;
   const double grid=(volume-minimum)/step;
   if(MathAbs(grid-MathRound(grid))>1e-7) return false;
   MqlTick tick=context.cachedTick;
   if(!context.hasCachedTick && !SymbolInfoTick(context.symbol,tick)) return false;
   const double checkedPrice=type==ORDER_TYPE_BUY ? tick.ask : tick.bid;
   double margin=0.0;
   if(!OrderCalcMargin(type,context.symbol,volume,checkedPrice,margin) ||
      margin>AccountInfoDouble(ACCOUNT_MARGIN_FREE)+1e-8) return false;
   MqlTradeRequest request={};
   request.action=TRADE_ACTION_DEAL;
   request.symbol=context.symbol;
   request.magic=(ulong)(context.currentBase+7777);
   request.volume=volume;
   request.type=type;
   request.price=NormalizeDouble(checkedPrice,context.digits);
   request.sl=sl;
   request.deviation=5000;
   request.comment=MQLumeTradeLabel(comment);
   request.type_filling=MQLumeCloseFilling(SymbolInfoInteger(context.symbol,SYMBOL_FILLING_MODE));
   outcome.request=request;
   ResetLastError();
   const bool checked=CheckOrderWithUserComment(request,outcome.check);
   outcome.lastError=GetLastError();
   if(!checked || outcome.check.margin_free<-1e-8) { outcome.checkRejected=true; return false; }
   if(IsStopped()) { outcome.result.retcode=TRADE_RETCODE_CLIENT_DISABLES_AT; return false; }
   if(volume<=0.0) { outcome.result.retcode=TRADE_RETCODE_INVALID_VOLUME; return false; }
   if(type!=ORDER_TYPE_BUY && type!=ORDER_TYPE_SELL)
   { outcome.result.retcode=TRADE_RETCODE_INVALID; return false; }
   const long sendModes=SymbolInfoInteger(context.symbol,SYMBOL_ORDER_MODE);
   if((sendModes&SYMBOL_ORDER_MARKET)==0)
   { outcome.result.retcode=TRADE_RETCODE_INVALID_ORDER; return false; }
   if((sendModes&SYMBOL_ORDER_SL)==0) request.sl=0.0;
   const long execution=SymbolInfoInteger(context.symbol,SYMBOL_TRADE_EXEMODE);
   const long fillingFlags=SymbolInfoInteger(context.symbol,SYMBOL_FILLING_MODE);
   if(execution<SYMBOL_TRADE_EXECUTION_MARKET) request.type_filling=ORDER_FILLING_FOK;
   else
   {
      request.type_filling=MQLumeCloseFilling(fillingFlags);
      if(execution==SYMBOL_TRADE_EXECUTION_MARKET && request.type_filling==ORDER_FILLING_RETURN)
      { outcome.result.retcode=TRADE_RETCODE_INVALID_FILL; return false; }
   }
   request.price=SymbolInfoDouble(context.symbol,type==ORDER_TYPE_BUY ? SYMBOL_ASK : SYMBOL_BID);
   MQLumeSendRequest(request,outcome);
   outcome.accepted=outcome.sent && (outcome.result.retcode==TRADE_RETCODE_DONE ||
                                    outcome.result.retcode==TRADE_RETCODE_DONE_PARTIAL) && outcome.result.deal!=0;
   return outcome.accepted;
}

// Close once; history completion is checked by the event owner.
bool MQLumeCloseValidationTrade(const MQLumeTradeContext &context,MQLumeExecutionState &state,
                             const ulong ticket,MQLumeTradeOutcome &outcome)
{
   ZeroMemory(outcome);
   if(!PositionSelectByTicket(ticket)) { outcome.coherentAbsence=true; return true; }
   state.lastObjectMagic=(ulong)(context.currentBase+7777);
   if(IsStopped()) { outcome.result.retcode=TRADE_RETCODE_CLIENT_DISABLES_AT; return false; }
   MQLumeClosePositionOnce(ticket,outcome);
   outcome.presentAfter=PositionSelectByTicket(ticket);
   outcome.coherentAbsence=!outcome.presentAfter;
   return outcome.coherentAbsence;
}

void MQLumeClearCloseIntent(const MQLumeTradeContext &context,MQLumeCloseIntent &intent)
{
   MQLumeDeletePersistenceValue(context,"MQLumeCL4","MQLumeCL3",intent.identifier);
   MQLumeDeletePersistenceValue(context,"MQLumeCR4","MQLumeCR3",intent.identifier);
   intent.reason=0; intent.nextAttempt=0; intent.attempts=0; intent.hadRetry=false;
   intent.persistDirty=false; intent.persistRetry=0;
   MQLumeResetAbsence(intent);
}

void MQLumeClearPositionProtection(const MQLumeTradeContext &context,MQLumeTrackedPosition &slot)
{
   MQLumeClearCloseIntent(context,slot.close);
   MQLumeDeletePersistenceValue(context,"MQLumeML4","MQLumeML3",slot.protection.identifier);
   MQLumeDeletePersistenceValue(context,"MQLumePF4","MQLumePF3",slot.protection.identifier);
   slot.protection.virtualStop=0.0; slot.protection.lockedMoney=0.0;
   slot.protection.confirmQuotes=0; slot.protection.lastConfirmMsc=0;
   slot.mirrorRetry=0; slot.generalStop=0.0; slot.generalRetry=0;
   if(!context.tester) GlobalVariablesFlush();
}

void MQLumeLatchCloseReason(const MQLumeTradeContext &context,const int reason,MQLumeCloseIntent &intent)
{
   const int previous=intent.reason;
   if(intent.reason<reason)
   {
      intent.reason=reason;
      if(!context.tester) { intent.persistDirty=true; intent.persistRetry=0; }
   }
   if(previous==0)
   { intent.nextAttempt=0; intent.attempts=0; intent.hadRetry=false; MQLumeResetAbsence(intent); }
}

void MQLumeMarkRecoveredCloseBar(const MQLumeTradeContext &context,MQLumeExecutionState &state,
                             const MQLumePositionSnapshot &position)
{
   const int module=MQLumeRecognizeMagic(position.magic,context.currentBase,context.previousBase,
                                    context.legacyBase,context.quickSetup,context.enabled);
   if(module<0 || module>=9) return;
   const datetime bar=iTime(context.symbol,context.triggerTimeframes[module],0);
   if(bar<=0) return;
   if(position.type==POSITION_TYPE_BUY) state.recoveredBuyBar[module]=bar;
   else if(position.type==POSITION_TYPE_SELL) state.recoveredSellBar[module]=bar;
}

bool MQLumeProcessCloseIntent(const MQLumeTradeContext &context,MQLumeExecutionState &state,MQLumeExecutionHooks &hooks,
                           MQLumeCloseIntent &intent,const bool emergency,MQLumeTradeOutcome &outcome)
{
   ZeroMemory(outcome);
   if(intent.identifier==0 || intent.reason==0) return false;
   if(!emergency) MQLumePersistCloseIntent(context,intent);
   MQLumePositionSnapshot position;
   if(!MQLumeFindPositionByIdentifier(context,intent.identifier,position))
   {
      outcome.coherentAbsence=MQLumeConfirmPositionAbsent(context,intent);
      state.positionsDirty=true;
      MQLumeSchedulePositionCleanupAt(state,MQLumeReliableServerTime());
      return outcome.coherentAbsence;
   }
   MQLumeResetAbsence(intent);
   outcome.presentAfter=true;
   outcome.remainingVolume=position.volume;
   const datetime attemptTime=MQLumeReliableServerTime();
   if(emergency && !context.tester)
   {
      double persisted=0.0;
      if(MQLumeReadMigratedValue(context,"MQLumeCR4","MQLumeCR3",intent.identifier,persisted))
      { intent.nextAttempt=(datetime)MathMax((double)intent.nextAttempt,persisted); intent.hadRetry=true; }
   }
   if(attemptTime<intent.nextAttempt || !hooks.AllowTrade(context) ||
      MQLumeReliableServerTime()<state.laneUntil[MQLume_CLOSE_LANE])
   { intent.hadRetry=true; return false; }
   if(intent.reason==1)
   {
      const datetime budgetSecond=MQLumeReliableServerTime();
      if(state.closeBudgetSecond!=budgetSecond)
      { state.closeBudgetSecond=budgetSecond; state.closeBudgetUsed=0; }
      if(state.closeBudgetUsed>=2) { intent.hadRetry=true; return false; }
      ++state.closeBudgetUsed;
      state.lastBudgetPosition=intent.identifier;
   }
   intent.nextAttempt=attemptTime+1;
   if(emergency && !context.tester)
   {
      if(GlobalVariableSet(MQLumePersistenceKey(context,"MQLumeCR4",intent.identifier),(double)intent.nextAttempt)>0)
         GlobalVariablesFlush();
   }
   ++intent.attempts;
   const bool recovering=intent.hadRetry;
   state.lastObjectMagic=(ulong)position.magic;
   MQLumeClosePositionOnce(position.ticket,outcome);
   MQLumePositionSnapshot remaining;
   outcome.presentAfter=MQLumeFindPositionByIdentifier(context,intent.identifier,remaining);
   outcome.remainingVolume=outcome.presentAfter ? remaining.volume : 0.0;
   if(outcome.presentAfter) MQLumeResetAbsence(intent);
   else MQLumeConfirmPositionAbsent(context,intent);
   if(recovering && outcome.accepted) MQLumeMarkRecoveredCloseBar(context,state,position);
   if(outcome.presentAfter || outcome.partial || !outcome.accepted) intent.hadRetry=true;
   if(!outcome.accepted && !outcome.partial)
   {
      const datetime failureTime=MQLumeLaneRetrySeconds(MQLume_CLOSE_LANE,outcome.result.retcode,outcome.lastError)>0
                                 ? MQLumeReliableServerTime() : 0;
      MQLumeRecordTradeFailure(state,MQLume_CLOSE_LANE,outcome.result.retcode,outcome.lastError,failureTime);
   }
   intent.nextAttempt=attemptTime+MQLumeCloseRetrySeconds(outcome.result.retcode,outcome.lastError);
   if(emergency && !context.tester)
   {
      GlobalVariableSet(MQLumePersistenceKey(context,"MQLumeCR4",intent.identifier),(double)intent.nextAttempt);
      GlobalVariablesFlush();
   }
   state.positionsDirty=true;
   MQLumeSchedulePositionCleanupAt(state,MQLumeReliableServerTime());
   return false;
}

int MQLumeEmergencyIntent(const ulong identifier,MQLumeExecutionState &state)
{
   int empty=-1;
   for(int i=0;i<state.emergencyCount;i++)
   {
      if(state.emergency[i].identifier==identifier) return i;
      if(empty<0 && state.emergency[i].identifier==0) empty=i;
   }
   if(empty<0 && state.emergencyCount<32) empty=state.emergencyCount++;
   if(empty<0) return -1;
   ZeroMemory(state.emergency[empty]);
   state.emergency[empty].identifier=identifier;
   MQLumeResetAbsence(state.emergency[empty]);
   return empty;
}

// Manual snapshot consumption arms reason 1; the regular queue sends later.
bool MQLumeArmManualClose(const MQLumeTradeContext &context,MQLumeExecutionState &state,const ulong ticket)
{
   MQLumePositionSnapshot position;
   if(!MQLumeReadPosition(ticket,position) || position.identifier==0) return false;
   const int index=MQLumeTrackPosition(context,state,position);
   if(index>=0)
   {
      MQLumeLatchCloseReason(context,1,state.positions[index].close);
      MQLumePersistCloseIntent(context,state.positions[index].close);
      return true;
   }
   const int emergency=MQLumeEmergencyIntent(position.identifier,state);
   if(emergency>=0)
   {
      MQLumeLatchCloseReason(context,1,state.emergency[emergency]);
      MQLumePersistEmergencyReason(context,state.emergency[emergency]);
      return true;
   }
   MQLumeCloseIntent direct={};
   direct.identifier=position.identifier;
   direct.reason=1;
   MQLumePersistEmergencyReason(context,direct);
   return false;
}

bool MQLumeManualCloseIntentStatus(const MQLumeTradeContext &context,const MQLumeExecutionState &state,
                                const ulong identifier,bool &delayed)
{
   delayed=false;
   for(int i=0;i<state.positionCount;i++)
      if(state.positions[i].protection.identifier==identifier)
      { delayed=state.positions[i].close.persistDirty; return true; }
   double reason=0.0;
   if(MQLumeReadMigratedValue(context,"MQLumeCL4","MQLumeCL3",identifier,reason))
   {
      const int recovered=(int)MathRound(reason);
      if(recovered==1 || recovered==2) return true;
   }
   delayed=true;
   return false;
}

// A true return means the position is consistently absent.
bool MQLumeRequestFullClose(const MQLumeTradeContext &context,MQLumeExecutionState &state,MQLumeExecutionHooks &hooks,
                        const ulong ticket,const int reason,MQLumeTradeOutcome &outcome)
{
   ZeroMemory(outcome);
   MQLumePositionSnapshot position;
   if(!MQLumeReadPosition(ticket,position) || position.identifier==0) return false;
   const int index=MQLumeTrackPosition(context,state,position);
   if(index>=0)
   {
      MQLumeLatchCloseReason(context,reason,state.positions[index].close);
      MQLumePersistCloseIntent(context,state.positions[index].close);
      const bool gone=MQLumeProcessCloseIntent(context,state,hooks,state.positions[index].close,false,outcome);
      if(gone) MQLumeClearPositionProtection(context,state.positions[index]);
      return gone;
   }
   const int emergency=MQLumeEmergencyIntent(position.identifier,state);
   if(emergency>=0)
   {
      MQLumeLatchCloseReason(context,reason,state.emergency[emergency]);
      MQLumePersistEmergencyReason(context,state.emergency[emergency]);
      const bool gone=MQLumeProcessCloseIntent(context,state,hooks,state.emergency[emergency],true,outcome);
      if(gone)
      {
         MQLumeClearCloseIntent(context,state.emergency[emergency]);
         state.emergency[emergency].identifier=0;
         if(!context.tester) GlobalVariablesFlush();
      }
      return gone;
   }
   // Both bounded trackers are full: preserve the intent and attempt once.
   MQLumeCloseIntent direct={};
   direct.identifier=position.identifier;
   MQLumeResetAbsence(direct);
   MQLumeLatchCloseReason(context,reason,direct);
   MQLumePersistEmergencyReason(context,direct);
   MQLumeProcessCloseIntent(context,state,hooks,direct,true,outcome);
   return false;
}

void MQLumeProcessCloseQueue(const MQLumeTradeContext &context,MQLumeExecutionState &state,MQLumeExecutionHooks &hooks)
{
   MQLumeTradeOutcome outcome;
   for(int i=0;i<state.positionCount;i++)
      if(state.positions[i].close.reason>0 &&
         MQLumeProcessCloseIntent(context,state,hooks,state.positions[i].close,false,outcome))
         MQLumeClearPositionProtection(context,state.positions[i]);
   for(int i=0;i<state.emergencyCount;i++)
      if(state.emergency[i].reason>0)
      {
         state.emergency[i].hadRetry=true;
         if(!MQLumeProcessCloseIntent(context,state,hooks,state.emergency[i],true,outcome)) continue;
         MQLumeClearCloseIntent(context,state.emergency[i]);
         state.emergency[i].identifier=0;
         if(!context.tester) GlobalVariablesFlush();
      }
}

// reclaim slots only after the same coherent-absence test used by exits.
void MQLumeCleanupTrackedPositions(const MQLumeTradeContext &context,MQLumeExecutionState &state,MQLumeExecutionHooks &hooks)
{
   if(!state.cleanupPending || context.now<state.cleanupNext) return;
   state.cleanupPending=false;
   bool pending=false;
   for(int i=0;i<state.positionCount;i++)
   {
      const ulong identifier=state.positions[i].protection.identifier;
      if(identifier==0) continue;
      bool present=false;
      for(int p=0;p<PositionsTotal();p++)
         if(PositionGetTicket(p)!=0 && (ulong)PositionGetInteger(POSITION_IDENTIFIER)==identifier)
         { present=true; break; }
      if(present) { MQLumeResetAbsence(state.positions[i].close); continue; }
      if(state.positions[i].close.reason==0 && !context.tester)
      {
         double persisted=0.0;
         if(MQLumeReadMigratedValue(context,"MQLumeCL4","MQLumeCL3",identifier,persisted))
         {
            const int reason=(int)MathRound(persisted);
            if(reason==1 || reason==2)
            { state.positions[i].close.reason=reason; state.positions[i].close.hadRetry=true;
              state.positions[i].close.nextAttempt=0; }
         }
      }
      if(state.positions[i].close.reason>0)
      {
         MQLumeTradeOutcome outcome;
         if(MQLumeProcessCloseIntent(context,state,hooks,state.positions[i].close,false,outcome))
            MQLumeClearPositionProtection(context,state.positions[i]);
         pending=true;
         continue;
      }
      if(!MQLumeConfirmPositionAbsent(context,state.positions[i].close)) { pending=true; continue; }
      MQLumeDeletePersistenceValue(context,SAVED_PEAK_MONEY_KEY,OLDER_PEAK_MONEY_KEY,identifier);
      MQLumeDeletePersistenceValue(context,SAVED_PEAK_PER_UNIT_KEY,"",identifier);
      MQLumeDeletePersistenceValue(context,SAVED_TRACKED_VOLUME_KEY,"",identifier);
      MQLumeDeletePersistenceValue(context,SAVED_PENDING_PEAK_PER_UNIT_KEY,"",identifier);
      MQLumeDeletePersistenceValue(context,SAVED_PENDING_VOLUME_KEY,"",identifier);
      MQLumeDeletePersistenceValue(context,"MQLumePF4","MQLumePF3",identifier);
      MQLumeDeletePersistenceValue(context,"MQLumeML4","MQLumeML3",identifier);
      MQLumeDeletePersistenceValue(context,"MQLumeCL4","MQLumeCL3",identifier);
      MQLumeDeletePersistenceValue(context,"MQLumeCR4","MQLumeCR3",identifier);
      if(!context.tester)
      {
         int bases[3]; bases[0]=(int)context.currentBase; bases[1]=context.previousBase; bases[2]=context.legacyBase;
         for(int b=0;b<3;b++)
            if(b==0 || bases[b]>0) GlobalVariableDel(MQLumeLegacyPersistenceKey(context,"MQLumeVT2",identifier,bases[b]));
         GlobalVariableDel(StringFormat("MQLumePL.%I64d.%s.%I64u",context.login,context.symbol,identifier));
         GlobalVariableDel(StringFormat("MQLumeVT.%I64d.%s.%I64u",context.login,context.symbol,identifier));
         state.persistenceDirty=true;
      }
      ZeroMemory(state.positions[i]);
      MQLumeResetAbsence(state.positions[i].close);
   }
   state.cleanupPending=pending;
   state.cleanupNext=pending ? context.now+1 : 0;
}

// at most one eligible legacy peak is resolved per invocation.
void MQLumeResolveLegacyPeak(const MQLumeTradeContext &context,MQLumeExecutionState &state)
{
   if(context.tester) return;
   for(int i=0;i<state.positionCount;i++)
   {
      if(!state.positions[i].migrationPending || state.positions[i].migrationConflict ||
         state.positions[i].protection.identifier==0 || context.now<state.positions[i].migrationRetry) continue;
      state.positions[i].migrationRetry=context.now+30;
      MQLumePositionSnapshot position;
      if(!MQLumeFindPositionByIdentifier(context,state.positions[i].protection.identifier,position)) continue;
      const double previousVolume=state.positions[i].protection.trackedVolume;
      if(MathAbs(position.volume-previousVolume)>VOLUME_COMPARISON_TOLERANCE)
      {
         if(MathIsValidNumber(position.volume) && position.volume>0.0)
         {
            if(previousVolume>0.0 && position.volume<previousVolume-VOLUME_COMPARISON_TOLERANCE)
            {
               const double unit=state.positions[i].protection.peakPer001;
               state.positions[i].protection.peakMoney=MathIsValidNumber(unit) && unit>0.0
                                                        ? (position.volume/0.01)*unit : 0.0;
            }
            else if(previousVolume<=0.0 || position.volume>previousVolume+VOLUME_COMPARISON_TOLERANCE)
            {
               const double peak=state.positions[i].protection.peakMoney;
               state.positions[i].protection.peakPer001=MathIsValidNumber(peak)
                                                       ? MathMax(0.0,peak)/(position.volume/0.01) : 0.0;
            }
         }
         state.positions[i].protection.trackedVolume=position.volume;
         MQLumePersistPositionPeak(context,state,i);
      }
      const double oldPeak=state.positions[i].migrationPeak;
      double observed=0.0;
      if(MathIsValidNumber(position.profit+position.swap) && MathIsValidNumber(position.volume) && position.volume>0.0)
         observed=MathMax(0.0,position.profit+position.swap)/(position.volume/0.01);
      if(!(oldPeak>0.0) || !HistorySelectByPosition(position.identifier)) return;
      const int count=HistoryDealsTotal();
      double added=0.0,removed=0.0;
      bool reversal=false;
      for(int d=0;d<count;d++)
      {
         const ulong deal=HistoryDealGetTicket(d);
         if(deal==0) return;
         const long type=HistoryDealGetInteger(deal,DEAL_TYPE);
         if(type!=DEAL_TYPE_BUY && type!=DEAL_TYPE_SELL) continue;
         const ENUM_DEAL_ENTRY entry=(ENUM_DEAL_ENTRY)HistoryDealGetInteger(deal,DEAL_ENTRY);
         if(entry==DEAL_ENTRY_IN) added+=HistoryDealGetDouble(deal,DEAL_VOLUME);
         else if(entry==DEAL_ENTRY_INOUT) { reversal=true; break; }
         else if(entry==DEAL_ENTRY_OUT || entry==DEAL_ENTRY_OUT_BY) removed+=HistoryDealGetDouble(deal,DEAL_VOLUME);
      }
      if(!reversal && HistoryDealsTotal()!=count) return;
      const bool noReduction=removed<=VOLUME_COMPARISON_TOLERANCE && added<=position.volume+VOLUME_COMPARISON_TOLERANCE;
      const bool coherent=MathIsValidNumber(oldPeak) && MathIsValidNumber(added) &&
                           MathIsValidNumber(position.volume) && position.volume>0.0 && added>0.0 &&
                           position.volume<=added+VOLUME_COMPARISON_TOLERANCE;
      if(!reversal && noReduction && !coherent) return;
      if(!reversal && noReduction && coherent)
      {
         observed=MathMax(observed,MathMax(0.0,oldPeak)/(added/0.01));
         state.positions[i].migrationPending=false;
      }
      else state.positions[i].migrationConflict=true;
      const double peak=MathMax(state.positions[i].protection.peakPer001,observed);
      state.positions[i].protection.peakPer001=peak;
      state.positions[i].protection.peakMoney=MathIsValidNumber(peak) && MathIsValidNumber(position.volume) && peak>0.0
                                              ? (position.volume/0.01)*peak : 0.0;
      state.positions[i].protection.trackedVolume=position.volume;
      MQLumePersistPositionPeak(context,state,i);
      if(!state.positions[i].migrationPending)
      {
         GlobalVariableDel(MQLumePersistenceKey(context,SAVED_PENDING_PEAK_PER_UNIT_KEY,position.identifier));
         GlobalVariableDel(MQLumePersistenceKey(context,SAVED_PENDING_VOLUME_KEY,position.identifier));
      }
      return;
   }
}

void MQLumeFlushProtectionState(const MQLumeTradeContext &context,MQLumeExecutionState &state,const bool force)
{
   if(context.tester || !state.persistenceDirty) return;
   const ulong now=GetTickCount64();
   if(!force && state.persistenceLastFlushMsc!=0 && now-state.persistenceLastFlushMsc<1000) return;
   bool written=true;
   for(int i=0;i<state.positionCount;i++)
   {
      const ulong identifier=state.positions[i].protection.identifier;
      if(identifier==0) continue;
      const bool pending=state.positions[i].migrationPending;
      if(GlobalVariableSet(MQLumePersistenceKey(context,pending ? SAVED_PENDING_PEAK_PER_UNIT_KEY : SAVED_PEAK_PER_UNIT_KEY,identifier),
                           state.positions[i].protection.peakPer001)<=0) written=false;
      if(GlobalVariableSet(MQLumePersistenceKey(context,pending ? SAVED_PENDING_VOLUME_KEY : SAVED_TRACKED_VOLUME_KEY,identifier),
                           state.positions[i].protection.trackedVolume)<=0) written=false;
      if(!pending && GlobalVariableSet(MQLumePersistenceKey(context,SAVED_PEAK_MONEY_KEY,identifier),
                                      state.positions[i].protection.peakMoney)<=0) written=false;
      if(context.persistVirtual)
      {
         if(state.positions[i].protection.virtualStop>0.0 &&
            GlobalVariableSet(MQLumePersistenceKey(context,"MQLumeML4",identifier),state.positions[i].protection.virtualStop)<=0)
            written=false;
         if(state.positions[i].generalStop>0.0 &&
            GlobalVariableSet(MQLumePersistenceKey(context,"MQLumePF4",identifier),state.positions[i].generalStop)<=0)
            written=false;
      }
   }
   GlobalVariablesFlush();
   state.persistenceDirty=!written;
   state.persistenceLastFlushMsc=now;
}

bool MQLumeHasSufficientMargin(const string symbol,const ENUM_ORDER_TYPE type,const double volume,const double entry)
{
   double margin=0.0;
   return OrderCalcMargin(type,symbol,volume,entry,margin) && margin*1.05<AccountInfoDouble(ACCOUNT_MARGIN_FREE);
}

struct MQLumeExtraTrailingConfig
{
   bool enabled;
   double breakEvenStartPips;
   double breakEvenLockPips;
   double trailStartPips;
   double trailDistancePips;
   double trailStepPips;
};

double MQLumeStopMinimumDistance(const MQLumeTradeContext &context)
{
   const long stops=SymbolInfoInteger(context.symbol,SYMBOL_TRADE_STOPS_LEVEL);
   const long freeze=SymbolInfoInteger(context.symbol,SYMBOL_TRADE_FREEZE_LEVEL);
   return (double)MathMax(stops,freeze)*context.point+context.point;
}

bool MQLumeProtectionTick(const MQLumeTradeContext &context,MqlTick &tick)
{
   if(context.hasCachedTick) { tick=context.cachedTick; return true; }
   return SymbolInfoTick(context.symbol,tick);
}

double MQLumeClampPhysicalStop(const MQLumeTradeContext &context,const bool buy,const MqlTick &tick,
                           const double requested)
{
   double tickSize=SymbolInfoDouble(context.symbol,SYMBOL_TRADE_TICK_SIZE);
   if(tickSize<=0.0) tickSize=context.point;
   if(tickSize<=0.0) return 0.0;
   const double distance=MQLumeStopMinimumDistance(context);
   const double boundary=buy ? MathFloor((tick.bid-distance)/tickSize+1e-10)*tickSize
                              : MathCeil((tick.ask+distance)/tickSize-1e-10)*tickSize;
   return NormalizeDouble(buy ? MathMin(requested,boundary) : MathMax(requested,boundary),context.digits);
}

bool MQLumeStopReached(const bool buy,const double stop,const MqlTick &tick)
{
   return stop>0.0 && (buy ? tick.bid<=stop : tick.ask>=stop);
}

bool MQLumeConfiguredStopAllowed(const MQLumeTradeContext &context,const double distance)
{
   return distance+0.5*context.point>=
          (double)SymbolInfoInteger(context.symbol,SYMBOL_TRADE_STOPS_LEVEL)*context.point;
}

void MQLumeMirrorMoonStop(const MQLumeTradeContext &context,MQLumeExecutionState &state,MQLumeExecutionHooks &hooks,
                      const ulong ticket,const int index,MQLumeTradeOutcome &outcome)
{
   ZeroMemory(outcome);
   if(index<0 || context.protectionMode==MQLumeProtection_VirtualOnly || state.positions[index].protection.virtualStop<=0.0) return;
   MQLumePositionSnapshot position;
   if(!MQLumeReadPosition(ticket,position)) return;
   const bool buy=position.type==POSITION_TYPE_BUY;
   const double desired=NormalizeDouble(state.positions[index].protection.virtualStop,context.digits);
   if(position.stopLoss>0.0 && (buy ? desired-0.5*context.point<=position.stopLoss
                                    : position.stopLoss<=desired+0.5*context.point))
   { state.positions[index].mirrorRetry=0; return; }
   if(context.now<state.positions[index].mirrorRetry) return;
   MqlTick tick;
   if(!hooks.ReadQuote(context,tick)) { state.positions[index].mirrorRetry=context.now+1; return; }
   const double physical=MQLumeClampPhysicalStop(context,buy,tick,desired);
   if(physical<=0.0 || (position.stopLoss>0.0 &&
      (buy ? physical<=position.stopLoss+context.point : physical>=position.stopLoss-context.point)))
   { state.positions[index].mirrorRetry=context.now+1; return; }
   if(!MQLumeModifyPosition(context,state,hooks,ticket,physical,position.takeProfit,outcome))
   { state.positions[index].mirrorRetry=context.now+1; return; }
   if(!MQLumeReadPosition(ticket,position)) return;
   const bool reached=buy ? position.stopLoss>=desired-0.5*context.point
                          : position.stopLoss<=desired+0.5*context.point;
   state.positions[index].mirrorRetry=reached ? 0 : context.now+1;
}

bool MQLumeCheckGeneralStop(const MQLumeTradeContext &context,MQLumeExecutionState &state,MQLumeExecutionHooks &hooks,
                        const MQLumePositionSnapshot &position,const MqlTick &tick,const int index,
                        const int closeReason,MQLumeTradeOutcome &outcome)
{
   if(index<0 || context.protectionMode==MQLumeProtection_Broker ||
      !MQLumeStopReached(position.type==POSITION_TYPE_BUY,state.positions[index].generalStop,tick)) return false;
   MQLumeRequestFullClose(context,state,hooks,position.ticket,closeReason,outcome);
   return true;
}

// virtual protection remains monotonic even if the broker cannot mirror it.
void MQLumeApplyGeneralTrail(const MQLumeTradeContext &context,MQLumeExecutionState &state,MQLumeExecutionHooks &hooks,
                         const ulong ticket,const int index,const double requested,
                         const int closeReason,MQLumeTradeOutcome &outcome)
{
   ZeroMemory(outcome);
   MQLumePositionSnapshot position;
   if(index<0 || !MQLumeReadPosition(ticket,position)) return;
   const bool buy=position.type==POSITION_TYPE_BUY;
   double desired=NormalizeDouble(requested,context.digits);
   const double old=state.positions[index].generalStop;
   if(old>0.0) desired=NormalizeDouble(buy ? MathMax(old,desired) : MathMin(old,desired),context.digits);
   if(context.protectionMode!=MQLumeProtection_Broker)
   {
      if(desired<=0.0) return;
      if(old<=0.0 || (buy ? desired>old+0.5*context.point : desired<old-0.5*context.point))
      {
         state.positions[index].generalStop=desired;
         if(context.persistVirtual && !context.tester)
         {
            GlobalVariableSet(MQLumePersistenceKey(context,"MQLumePF4",position.identifier),desired);
            state.persistenceDirty=true;
         }
      }
      MqlTick firstTick;
      if(SymbolInfoTick(context.symbol,firstTick) &&
         MQLumeCheckGeneralStop(context,state,hooks,position,firstTick,index,closeReason,outcome)) return;
   }
   const datetime current=TimeCurrent();
   if(context.protectionMode!=MQLumeProtection_Broker && state.positions[index].generalStop>0.0 &&
      current<state.positions[index].generalRetry)
   {
      MqlTick waitingTick;
      if(SymbolInfoTick(context.symbol,waitingTick))
         MQLumeCheckGeneralStop(context,state,hooks,position,waitingTick,index,closeReason,outcome);
      return;
   }
   if(!MQLumeReadPosition(ticket,position)) return;
   MqlTick tick;
   if(!SymbolInfoTick(context.symbol,tick)) return;
   const double physical=MQLumeClampPhysicalStop(context,buy,tick,desired);
   if(position.stopLoss>0.0 && (buy ? position.stopLoss>=desired-0.5*context.point
                                   : position.stopLoss<=desired+0.5*context.point)) return;
   const bool improves=physical>0.0 && (position.stopLoss<=0.0 ||
                       (buy ? physical>position.stopLoss+context.point : physical<position.stopLoss-context.point));
   if(improves && context.protectionMode!=MQLumeProtection_VirtualOnly)
   {
      if(MQLumeModifyPosition(context,state,hooks,ticket,physical,position.takeProfit,outcome))
      {
         if(!MQLumeReadPosition(ticket,position)) return;
         if(buy ? position.stopLoss>=desired-0.5*context.point : position.stopLoss<=desired+0.5*context.point)
            return;
         state.positions[index].generalRetry=current+1;
         return;
      }
      if(context.protectionMode==MQLumeProtection_Broker) return;
   }
   if(context.protectionMode==MQLumeProtection_Broker) return;
   state.positions[index].generalRetry=current+1;
   MqlTick fresh;
   if(SymbolInfoTick(context.symbol,fresh)) MQLumeCheckGeneralStop(context,state,hooks,position,fresh,index,closeReason,outcome);
}

double MQLumeFindProtectionPivot(const string symbol,const MQLumeStrategyConfig &config,const bool buy,
                             const double pipSize,const int digits)
{
   const ENUM_TIMEFRAMES timeframe=config.protectionTimeframe;
   const int older=config.protectionOlderBars,newer=config.protectionNewerBars;
   if(newer+1>50 || Bars(symbol,timeframe)<newer+2+older) return 0.0;
   for(int shift=newer+1;shift<=50;shift++)
   {
      const double pivot=buy ? iLow(symbol,timeframe,shift) : iHigh(symbol,timeframe,shift);
      bool found=true;
      for(int i=shift;i>=shift-newer;i--)
         if(buy ? iLow(symbol,timeframe,i)<pivot : iHigh(symbol,timeframe,i)>pivot)
         { found=false; break; }
      if(!found) continue;
      for(int i=shift;i<=shift+older;i++)
         if(buy ? iLow(symbol,timeframe,i)<pivot : iHigh(symbol,timeframe,i)>pivot)
         { found=false; break; }
      if(found) return NormalizeDouble(pivot+(buy ? -1.0 : 1.0)*config.protectionThreshold*pipSize,digits);
   }
   return 0.0;
}

double MQLumeProtectionPivot(const MQLumeTradeContext &context,MQLumeExecutionState &state,
                          const MQLumeStrategyConfig &config,const bool buy,const double pipSize)
{
   const int module=config.moduleIndex;
   if(!context.fastMode || module<0 || module>8)
      return MQLumeFindProtectionPivot(context.symbol,config,buy,pipSize,context.digits);
   const datetime current=TimeCurrent();
   const datetime cachedBar=buy ? state.pivotLowBar[module] : state.pivotHighBar[module];
   const datetime next=buy ? state.pivotLowNext[module] : state.pivotHighNext[module];
   if(cachedBar<=0 || next<=current)
   {
      const ENUM_TIMEFRAMES timeframe=config.protectionTimeframe;
      const datetime bar=iTime(context.symbol,timeframe,0);
      if(bar<=0) return MQLumeFindProtectionPivot(context.symbol,config,buy,pipSize,context.digits);
      const int seconds=PeriodSeconds(timeframe);
      if(buy) state.pivotLowNext[module]=bar+(seconds>0 ? seconds : 60);
      else state.pivotHighNext[module]=bar+(seconds>0 ? seconds : 60);
      if(bar!=cachedBar)
      {
         const double value=MQLumeFindProtectionPivot(context.symbol,config,buy,pipSize,context.digits);
         if(buy) { state.pivotLowBar[module]=bar; state.pivotLowValue[module]=value; }
         else { state.pivotHighBar[module]=bar; state.pivotHighValue[module]=value; }
         return value;
      }
   }
   return buy ? state.pivotLowValue[module] : state.pivotHighValue[module];
}

double MQLumeTrailingCandidate(const MQLumePositionSnapshot &position,const MqlTick &tick,
                           const MQLumeStrategyConfig &strategy,const MQLumeProtectionConfig &config,
                           const MQLumeExtraTrailingConfig &custom,const double generalStop,
                           const double pivotPrice)
{
   const bool buy=position.type==POSITION_TYPE_BUY;
   const bool useCustom=custom.enabled && !config.lockEnabled;
   const double unit=config.pipSize;
   const double beStart=useCustom ? custom.breakEvenStartPips*10.0 : strategy.protectionDistances[PROTECTION_BREAK_EVEN_START];
   const double beLock=useCustom ? custom.breakEvenLockPips*10.0 : strategy.protectionDistances[PROTECTION_BREAK_EVEN_LOCK];
   const double trailStart=useCustom ? custom.trailStartPips*10.0 : strategy.protectionDistances[PROTECTION_TRAILING_START];
   const double trailDistance=useCustom ? custom.trailDistancePips*10.0 : strategy.protectionDistances[PROTECTION_TRAILING_DISTANCE];
   double reference=position.stopLoss;
   if(useCustom && config.protectionMode!=MQLumeProtection_Broker && generalStop>0.0)
      reference=buy ? MathMax(reference,generalStop) : (reference>0.0 ? MathMin(reference,generalStop) : generalStop);
   double candidate=reference;
   if(buy)
   {
      if(tick.bid>position.openPrice+beStart*unit)
         candidate=MathMax(candidate,NormalizeDouble(position.openPrice+beLock*unit,config.digits));
      if(tick.bid>position.openPrice+trailStart*unit)
         candidate=MathMax(candidate,NormalizeDouble(tick.bid-trailDistance*unit,config.digits));
      if(!useCustom && strategy.protectionOlderBars>0 && pivotPrice>0.0 && pivotPrice>candidate &&
         pivotPrice<tick.bid-unit*strategy.protectionMinDistance) candidate=NormalizeDouble(pivotPrice,config.digits);
      if(!useCustom) return candidate>position.stopLoss+config.point ? candidate : 0.0;
      return candidate>=reference+custom.trailStepPips*10.0*unit-0.25*config.point ? candidate : 0.0;
   }
   if(tick.ask<position.openPrice-beStart*unit)
   {
      const double be=NormalizeDouble(position.openPrice-beLock*unit,config.digits);
      candidate=candidate>0.0 ? MathMin(candidate,be) : be;
   }
   if(tick.ask<position.openPrice-trailStart*unit)
   {
      const double trail=NormalizeDouble(tick.ask+trailDistance*unit,config.digits);
      candidate=candidate>0.0 ? MathMin(candidate,trail) : trail;
   }
   if(!useCustom && strategy.protectionOlderBars>0 && pivotPrice>0.0 &&
      (candidate<=0.0 || pivotPrice<candidate) && pivotPrice>tick.ask+unit*strategy.protectionMinDistance)
      candidate=NormalizeDouble(pivotPrice,config.digits);
   if(!useCustom) return position.stopLoss<=0.0 || candidate<position.stopLoss-config.point ? candidate : 0.0;
   return reference<=0.0 || candidate<=reference-custom.trailStepPips*10.0*unit+0.25*config.point ? candidate : 0.0;
}

// One position at a time; traversal order belongs to the event owner.
// fullStrategy=false is the protection-only lane, without TP or core trail.
void MQLumeProtectPosition(const MQLumeTradeContext &context,MQLumeExecutionState &state,MQLumeExecutionHooks &hooks,
                        const ulong ticket,const MQLumeStrategyConfig &strategy,
                        const MQLumeProtectionConfig &config,const MQLumeExtraTrailingConfig &custom,
                        const bool fullStrategy,const int closeReason,MQLumeTradeOutcome &outcome)
{
   ZeroMemory(outcome);
   MQLumePositionSnapshot position;
   if(!MQLumeReadPosition(ticket,position)) return;
   const int index=MQLumeTrackPosition(context,state,position);
   if(index>=0 && state.positions[index].close.reason>0)
   {
      if(MQLumeProcessCloseIntent(context,state,hooks,state.positions[index].close,false,outcome))
         MQLumeClearPositionProtection(context,state.positions[index]);
      return;
   }
   if(index<0)
   {
      double storedReason=0.0;
      if(MQLumeReadMigratedValue(context,"MQLumeCL4","MQLumeCL3",position.identifier,storedReason))
      {
         const int reason=(int)MathRound(storedReason);
         if(reason==1 || reason==2)
         {
            const int emergency=MQLumeEmergencyIntent(position.identifier,state);
            if(emergency>=0)
            {
               MQLumeLatchCloseReason(context,reason,state.emergency[emergency]);
               state.emergency[emergency].hadRetry=true;
               if(MQLumeProcessCloseIntent(context,state,hooks,state.emergency[emergency],true,outcome))
               {
                  MQLumeClearCloseIntent(context,state.emergency[emergency]);
                  state.emergency[emergency].identifier=0;
                  if(!context.tester) GlobalVariablesFlush();
               }
            }
            else
            {
               MQLumeCloseIntent direct={};
               direct.identifier=position.identifier;
               direct.reason=reason;
               direct.hadRetry=true;
               MQLumeResetAbsence(direct);
               MQLumeProcessCloseIntent(context,state,hooks,direct,true,outcome);
            }
            return;
         }
      }
   }
   MqlTick tick;
   if(!hooks.ReadQuote(context,tick)) return;
   const bool buy=position.type==POSITION_TYPE_BUY;
   if(config.lockEnabled && index>=0)
   {
      const bool moneyReached=state.positions[index].protection.lockedMoney>0.0 &&
                              position.profit+position.swap<=state.positions[index].protection.lockedMoney;
      const bool priceReached=MQLumeStopReached(buy,state.positions[index].protection.virtualStop,tick);
      if(MoonLockTrailingEngine==MQLumeTrailing_FastV426 && (moneyReached || priceReached) &&
         MQLumeEvaluateLockCross(position,tick,config,state.positions[index].protection)==MQLume_LOCK_REQUEST_CLOSE)
      {
         const bool closed=MQLumeRequestFullClose(context,state,hooks,ticket,closeReason,outcome);
         if(closed || state.positions[index].close.reason>0 || !PositionSelectByTicket(ticket)) return;
      }
      MQLumeProtectionUpdate update=MQLumeUpdateMoonLock(position,tick,config,state.positions[index].protection);
      if(update.peakChanged) MQLumePersistPositionPeak(context,state,index);
      if(update.stopChanged && context.persistVirtual && !context.tester)
      {
         GlobalVariableSet(MQLumePersistenceKey(context,"MQLumeML4",position.identifier),state.positions[index].protection.virtualStop);
         state.persistenceDirty=true;
      }
      if(update.decision==MQLume_LOCK_REQUEST_CLOSE)
      { MQLumeRequestFullClose(context,state,hooks,ticket,closeReason,outcome); return; }
   }
   if(MQLumeCheckGeneralStop(context,state,hooks,position,tick,index,closeReason,outcome)) return;
   if(!MQLumeReadPosition(ticket,position)) return;
   if(MQLumeStopReached(buy,position.stopLoss,tick))
   { MQLumeRequestFullClose(context,state,hooks,ticket,closeReason,outcome); return; }
   if(position.stopLoss<=0.0)
   {
      if(!hooks.AllowTrade(context)) return;
      const double distance=strategy.stopDistance*config.pipSize;
      const double stop=NormalizeDouble(position.openPrice+(buy ? -distance : distance),context.digits);
      double target=position.takeProfit;
      if(fullStrategy && target<=0.0)
         target=NormalizeDouble(position.openPrice+(buy ? 1.0 : -1.0)*strategy.targetDistance*config.pipSize,context.digits);
      const bool crossed=!fullStrategy && (buy ? tick.bid<=stop : stop<=tick.ask);
      if(!MQLumeConfiguredStopAllowed(context,distance) || crossed ||
         !MQLumeModifyPosition(context,state,hooks,ticket,stop,target,outcome))
      { MQLumeRequestFullClose(context,state,hooks,ticket,closeReason,outcome); return; }
      if(!MQLumeReadPosition(ticket,position)) return;
      if(position.stopLoss<=0.0)
      { MQLumeRequestFullClose(context,state,hooks,ticket,closeReason,outcome); return; }
   }
   else if(fullStrategy && position.takeProfit<=0.0 && TimeCurrent()>=state.takeProfitRepairNext && hooks.AllowTrade(context))
   {
      state.takeProfitRepairNext=TimeCurrent()+1;
      const double target=NormalizeDouble(position.openPrice+(buy ? 1.0 : -1.0)*strategy.targetDistance*config.pipSize,context.digits);
      MQLumeModifyPosition(context,state,hooks,ticket,position.stopLoss,target,outcome);
      if(!MQLumeReadPosition(ticket,position)) return;
   }
   if(config.lockEnabled && index>=0 && context.protectionMode!=MQLumeProtection_VirtualOnly)
   {
      MQLumeMirrorMoonStop(context,state,hooks,ticket,index,outcome);
      if(!MQLumeReadPosition(ticket,position)) return;
   }
   if(!fullStrategy || index<0) return;
   double pivot=0.0;
   if((!custom.enabled || config.lockEnabled) && strategy.protectionOlderBars>0)
      pivot=MQLumeProtectionPivot(context,state,strategy,buy,config.pipSize);
   const double candidate=MQLumeTrailingCandidate(position,tick,strategy,config,custom,state.positions[index].generalStop,pivot);
   if(candidate<=0.0) return;
   if(context.protectionMode==MQLumeProtection_Broker)
   {
      const double minimum=MQLumeStopMinimumDistance(context);
      if(buy ? candidate>=tick.bid-minimum : candidate<=tick.ask+minimum) return;
   }
   MQLumeApplyGeneralTrail(context,state,hooks,ticket,index,candidate,closeReason,outcome);
}


const uint CALENDAR_PACKET_SIGNATURE=0x3443444d;
const uint CALENDAR_PROTOCOL_VERSION=41401;
const uint CALENDAR_PACKET_END=0x21444e45;
const int MQLumeCW_MAX_PACKET_BYTES=1048576;
const int MQLumeCW_ERROR_FORMAT=414001;
const int MQLumeCW_ERROR_IDENTITY=414002;
const int MQLumeCW_ERROR_SIZE=414003;
const int MQLumeCW_ERROR_IO=414004;
const int MQLumeCW_ERROR_LOOKUP=414006;

uint MQLumeCWHashBytes(const uchar &bytes[],const int count)
{
   uint hash=2166136261;
   for(int i=0;i<count;i++) hash=(hash^(uint)bytes[i])*16777619;
   return hash;
}

uint MQLumeCWHashString(const string value)
{
   uchar bytes[];
   int count=StringToCharArray(value,bytes,0,WHOLE_ARRAY,CP_UTF8);
   return count>0 ? MQLumeCWHashBytes(bytes,count-1) : 0;
}

bool MQLumeCWPutU32(uchar &bytes[],const uint value)
{
   int offset=ArraySize(bytes);
   if(offset>MQLumeCW_MAX_PACKET_BYTES-4 || ArrayResize(bytes,offset+4,4096)!=offset+4) return false;
   for(int i=0;i<4;i++) bytes[offset+i]=(uchar)(value>>(8*i));
   return true;
}

bool MQLumeCWPutU64(uchar &bytes[],const ulong value)
{
   int offset=ArraySize(bytes);
   if(offset>MQLumeCW_MAX_PACKET_BYTES-8 || ArrayResize(bytes,offset+8,4096)!=offset+8) return false;
   for(int i=0;i<8;i++) bytes[offset+i]=(uchar)(value>>(8*i));
   return true;
}

bool MQLumeCWPutString(uchar &bytes[],const string value,const int max_bytes)
{
   uchar encoded[];
   int count=StringToCharArray(value,encoded,0,WHOLE_ARRAY,CP_UTF8)-1;
   if(count<0 || count>max_bytes || !MQLumeCWPutU32(bytes,(uint)count)) return false;
   int offset=ArraySize(bytes);
   if(count>MQLumeCW_MAX_PACKET_BYTES-offset || ArrayResize(bytes,offset+count,4096)!=offset+count) return false;
   for(int i=0;i<count;i++) bytes[offset+i]=encoded[i];
   return true;
}

bool MQLumeCWGetU32(const uchar &bytes[],int &position,const int end,uint &value)
{
   if(position<0 || end>ArraySize(bytes) || position>end-4) return false;
   value=0;
   for(int i=0;i<4;i++) value|=(uint)bytes[position+i]<<(8*i);
   position+=4;
   return true;
}

bool MQLumeCWGetU64(const uchar &bytes[],int &position,const int end,ulong &value)
{
   if(position<0 || end>ArraySize(bytes) || position>end-8) return false;
   value=0;
   for(int i=0;i<8;i++) value|=(ulong)bytes[position+i]<<(8*i);
   position+=8;
   return true;
}

bool MQLumeCWGetString(const uchar &bytes[],int &position,const int end,string &value,const int max_bytes)
{
   uint count=0;
   if(!MQLumeCWGetU32(bytes,position,end,count) || count>(uint)max_bytes || count>(uint)(end-position)) return false;
   value=count==0 ? "" : CharArrayToString(bytes,position,count,CP_UTF8);
   uchar roundtrip[];
   if(StringToCharArray(value,roundtrip,0,WHOLE_ARRAY,CP_UTF8)-1!=(int)count) return false;
   for(uint i=0;i<count;i++) if(roundtrip[i]!=bytes[position+(int)i]) return false;
   position+=(int)count;
   return true;
}

bool MQLumeCWBeginPacket(uchar &bytes[],const uint kind)
{
   ArrayResize(bytes,0);
   return MQLumeCWPutU32(bytes,CALENDAR_PACKET_SIGNATURE) && MQLumeCWPutU32(bytes,CALENDAR_PROTOCOL_VERSION) &&
          MQLumeCWPutU32(bytes,kind) && MQLumeCWPutU32(bytes,0);
}

bool MQLumeCWFinishPacket(uchar &bytes[])
{
   int end=ArraySize(bytes),total=end+12;
   if(end<16 || total>MQLumeCW_MAX_PACKET_BYTES) return false;
   for(int i=0;i<4;i++) bytes[12+i]=(uchar)((uint)total>>(8*i));
   uint checksum=MQLumeCWHashBytes(bytes,end);
   return MQLumeCWPutU32(bytes,CALENDAR_PACKET_END) && MQLumeCWPutU32(bytes,checksum) && MQLumeCWPutU32(bytes,total);
}

bool MQLumeCWValidatePacket(const uchar &bytes[],const uint kind,int &body_end)
{
   int total=ArraySize(bytes),position=0;
   if(total<28 || total>MQLumeCW_MAX_PACKET_BYTES) return false;
   uint magic,version,packet_kind,declared,tail_magic,checksum,tail_length;
   if(!MQLumeCWGetU32(bytes,position,total,magic) || !MQLumeCWGetU32(bytes,position,total,version) ||
      !MQLumeCWGetU32(bytes,position,total,packet_kind) || !MQLumeCWGetU32(bytes,position,total,declared)) return false;
   if(magic!=CALENDAR_PACKET_SIGNATURE || version!=CALENDAR_PROTOCOL_VERSION || packet_kind!=kind || declared!=(uint)total) return false;
   body_end=total-12;
   position=body_end;
   return MQLumeCWGetU32(bytes,position,total,tail_magic) && MQLumeCWGetU32(bytes,position,total,checksum) &&
          MQLumeCWGetU32(bytes,position,total,tail_length) && tail_magic==CALENDAR_PACKET_END &&
          tail_length==(uint)total && checksum==MQLumeCWHashBytes(bytes,body_end);
}

bool MQLumeCWReadPacket(const string path,const uint kind,uchar &bytes[],int &body_end,int &error)
{
   error=0; body_end=0;
   ArrayResize(bytes,0);
   if(path=="") { error=MQLumeCW_ERROR_IDENTITY; return false; }
   ResetLastError();
   int handle=FileOpen(path,FILE_READ|FILE_BIN);
   if(handle==INVALID_HANDLE) { error=GetLastError(); if(error==0) error=MQLumeCW_ERROR_IO; return false; }
   ulong size=FileSize(handle);
   bool ok=size>=28 && size<=(ulong)MQLumeCW_MAX_PACKET_BYTES;
   if(ok) ok=ArrayResize(bytes,(int)size)==(int)size;
   if(!ok) { FileClose(handle); error=MQLumeCW_ERROR_SIZE; return false; }
   uint read=FileReadArray(handle,bytes,0,(int)size);
   int read_error=GetLastError();
   FileClose(handle);
   if((ulong)read!=size || read_error!=0) { error=read_error!=0 ? read_error : MQLumeCW_ERROR_IO; return false; }
   if(!MQLumeCWValidatePacket(bytes,kind,body_end)) { error=MQLumeCW_ERROR_FORMAT; return false; }
   return true;
}

bool MQLumeCWWritePacket(const string path,const uchar &bytes[],int &error)
{
   error=0;
   int size=ArraySize(bytes);
   if(path=="" || size<28 || size>MQLumeCW_MAX_PACKET_BYTES) { error=MQLumeCW_ERROR_SIZE; return false; }
   ResetLastError();
   int handle=FileOpen(path,FILE_WRITE|FILE_BIN);
   if(handle==INVALID_HANDLE) { error=GetLastError(); if(error==0) error=MQLumeCW_ERROR_IO; return false; }
   uint written=FileWriteArray(handle,bytes,0,size);
   int write_error=GetLastError();
   FileFlush(handle);
   int flush_error=GetLastError();
   FileClose(handle);
   bool ok=written==(uint)size && write_error==0 && flush_error==0;
   if(!ok) error=write_error!=0 ? write_error : (flush_error!=0 ? flush_error : MQLumeCW_ERROR_IO);
   return ok;
}


struct MQLumeTimeWindow { long start; long end; };
struct MQLumeWeekendConfig {
   bool enabled;
   int mode, reopen_minutes, tester_utc_offset_minutes;
   int fallback_monday_hour;
   int friday_hour, friday_minute, monday_hour, monday_minute;
};
struct MQLumeWeekendState {
   long cutoff, resume;
   datetime refresh_at, next_change, next_cleanup_utc;
   bool broker_sessions, custom, blocked;
};
struct MQLumeGuardActions { bool close_positions; bool delete_pending; };
struct MQLumeNormalDailyConfig { bool enabled, prop_active; double loss_percent; bool close_positions, delete_pending; };
struct MQLumeNormalDailyState { string prefix; long day; double reference; bool blocked, ready, actions_busy; };
struct MQLumePropConfig {
   bool enabled;
   double starting_balance, target_percent, daily_loss_percent, total_loss_percent, safety_percent;
   bool stop_at_target, delete_pending, close_at_limit, close_at_target;
   int drawdown_mode, daily_baseline, daily_amount, trailing_amount, reset_hour, reset_minute, max_slots;
};
struct MQLumePropState { string prefix; double baseline, high_water, daily_reference; long day; bool daily_blocked, total_blocked, target_reached, ready, actions_busy; };
struct MQLumeNewsConfig {
   bool major_control, trade_nfp, trade_cpi, trade_fomc, calendar_shield, filter_high, filter_moderate, fail_closed;
   int nfp_before,nfp_after,cpi_before,cpi_after,fomc_before,fomc_after,news_before,news_after;
   bool official_backup;
   string currency;
};
struct MQLumeNewsRawRecord { ulong value_id,event_id; datetime event_time; int importance; string name,event_code; };
struct MQLumeNewsBatchMeta {
   bool complete,truncated;
   int history_error,lookup_error,lookup_failures;
   datetime requested_at,from_time,to_time;
};
struct MQLumeNewsWindow { datetime event_time,start,end; string name; ulong value_id,event_id; string event_code; int kind; };
struct MQLumeNewsCachedRecord { MQLumeNewsRawRecord event; datetime observed_at; bool offset_known; int offset_seconds; };
struct MQLumeOfficialNewsState {
   bool active,offset_known;
   int kind,offset_minutes;
   datetime event_utc,until_utc,next_event_utc,last_refresh_utc;
   ulong last_refresh_ms;
   string name,next_name,status,warning;
};
struct MQLumeNewsState {
   bool worker_started, first_check_complete, cache_healthy, blocked;
   ulong worker_started_ms;
   datetime cache_valid_until, event_time, known_until;
   string reason, confirmed_name;
   bool official_backup_active,forex_factory_active;
   datetime forex_factory_event_utc,forex_factory_until_utc;
   datetime official_event_utc, official_until_utc;
};
struct MQLumeNewsRearmState { bool pending; datetime server_until,utc_until; string name; };
MQLumeNewsRearmState mqlumeNewsRearm;

bool MQLumeRememberNewsWindow(const bool enabled,const datetime serverNow,const datetime utcNow,
   const datetime serverUntil,const datetime utcUntil,const string name)
{
   if(enabled && ((serverUntil>0 && serverNow<=serverUntil) || (utcUntil>0 && utcNow<=utcUntil)))
   {
      mqlumeNewsRearm.pending=true;
      mqlumeNewsRearm.server_until=(datetime)MathMax((long)mqlumeNewsRearm.server_until,(long)serverUntil);
      mqlumeNewsRearm.utc_until=(datetime)MathMax((long)mqlumeNewsRearm.utc_until,(long)utcUntil);
      mqlumeNewsRearm.name=name;
   }
   return mqlumeNewsRearm.pending &&
      ((mqlumeNewsRearm.server_until>0 && serverNow<=mqlumeNewsRearm.server_until) ||
       (mqlumeNewsRearm.utc_until>0 && utcNow<=mqlumeNewsRearm.utc_until));
}

struct MQLumeSpreadState { bool blocked, pending_cleanup; ulong invalid_quotes, valid_quotes, wide_quotes, transitions; double maximum_spread; };

long MQLumeWeekSecond(const long seconds) { long v=seconds%604800; return v<0 ? v+604800 : v; }
bool MQLumeWrapContains(const long now,const long start,const long end) {
   if(start==end) return false;
   return start<end ? (start<=now && now<end) : (start<=now || now<end);
}
datetime MQLumeServerNow() { datetime t=TimeTradeServer(); return t>0 ? t : TimeCurrent(); }
datetime MQLumeBrokerNow() { datetime t=(datetime)MathMax((long)TimeCurrent(),(long)TimeTradeServer()); return t>0 ? t : TimeLocal(); }
long MQLumeGuardDay(const datetime now,const int offset_seconds=0) {
   MqlDateTime t; TimeToStruct(now-offset_seconds,t); return (long)t.year*1000+t.day_of_year;
}
int MQLumeSecondsOfDay(const datetime time) { MqlDateTime t; TimeToStruct(time,t); return t.hour*3600+t.min*60+t.sec; }
bool MQLumeTradingHoursAllow(const bool enabled,const int start_hour,const int start_minute,const int end_hour,const int end_minute,const datetime now) {
   if(!enabled) return true;
   int start=start_hour*60+start_minute, end=end_hour*60+end_minute;
   if(start==end) return true;
   MqlDateTime t; TimeToStruct(now,t); return MQLumeWrapContains(t.hour*60+t.min,start,end);
}

bool MQLumeAppendSession(MQLumeTimeWindow &rows[],const long start,const long end) {
   int n=ArraySize(rows); if(ArrayResize(rows,n+1)!=n+1) return false;
   rows[n].start=start; rows[n].end=end; return true;
}
// all seven days, up to sixteen sessions per day; preserve equal-time full days.
bool MQLumeResolveWeekend(const string symbol,const MQLumeWeekendConfig &c,MQLumeWeekendState &s,const datetime now,const bool force=false) {
   if(!force && now<s.refresh_at) return true;
   s.custom=(c.mode==MQLumeWeekend_Custom); s.broker_sessions=false;
   s.cutoff=5*86400+c.friday_hour*3600+c.friday_minute*60;
   s.resume=86400+c.fallback_monday_hour*3600;
   if(s.custom) {
      s.resume=86400+c.monday_hour*3600+c.monday_minute*60;
   } else {
      MQLumeTimeWindow rows[];
      for(int day=0;day<7;day++) for(int index=0;index<16;index++) {
         datetime from=0,to=0;
         if(!SymbolInfoSessionTrade(symbol,(ENUM_DAY_OF_WEEK)day,index,from,to)) break;
         long start=day*86400+(long)from;
         long end=day*86400+(long)to+(from>=to ? 86400 : 0);
         if(start>=604800 || start>=end) continue;
         if(end<=604800) { if(!MQLumeAppendSession(rows,start,end)) return false; }
         else if(!MQLumeAppendSession(rows,start,604800) || !MQLumeAppendSession(rows,0,end-604800)) return false;
      }
      int n=ArraySize(rows);
      for(int i=1;i<n;i++) {
         MQLumeTimeWindow item=rows[i]; int j=i-1;
         while(j>=0 && (rows[j].start>item.start || (rows[j].start==item.start && rows[j].end>item.end))) { rows[j+1]=rows[j]; j--; }
         rows[j+1]=item;
      }
      MQLumeTimeWindow merged[];
      for(int i=0;i<n;i++) {
         int m=ArraySize(merged);
         if(m==0 || merged[m-1].end<rows[i].start) { if(!MQLumeAppendSession(merged,rows[i].start,rows[i].end)) return false; }
         else if(merged[m-1].end<rows[i].end) merged[m-1].end=rows[i].end;
      }
      n=ArraySize(merged); long longest=-1, gap_start=0, gap_end=0;
      for(int i=0;i<n;i++) {
         long end=i+1<n ? merged[i+1].start : merged[0].start+604800;
         long gap=end-merged[i].end;
         if(longest<gap) { longest=gap; gap_start=merged[i].end; gap_end=end; }
      }
      if(longest>=21600 && MQLumeWeekSecond(gap_start)/86400>=5 && MQLumeWeekSecond(gap_start)/86400<=6 && MQLumeWeekSecond(gap_end)<172800) {
         s.broker_sessions=true;
         s.resume=MQLumeWeekSecond(gap_end+(long)c.reopen_minutes*60);
      }
   }
   s.refresh_at=now+(s.custom || s.broker_sessions ? 21600 : 600);
   return true;
}
long MQLumeSecondsOfWeek(const datetime time)
{
   MqlDateTime parts;
   TimeToStruct(time,parts);
   return parts.day_of_week*86400+parts.hour*3600+parts.min*60+parts.sec;
}

datetime MQLumeWeekendUtcNow(const MQLumeWeekendConfig &config,const datetime serverNow)
{
   if(MQLInfoInteger(MQL_TESTER))
      return (datetime)((long)serverNow-(long)config.tester_utc_offset_minutes*60);
   return TimeGMT();
}

bool MQLumeWeekendBlocked(const MQLumeWeekendConfig &c,MQLumeWeekendState &s,const datetime now)
{
   if(!c.enabled)
   {
      s.blocked=false;
      s.next_change=0;
      s.next_cleanup_utc=0;
      return false;
   }
   const datetime utc=MQLumeWeekendUtcNow(c,now);
   if(now<=0 || utc<=0) return s.blocked;
   const long elapsed=MQLumeWeekSecond(MQLumeSecondsOfWeek(utc)-s.cutoff);
   const datetime lastFriday=(datetime)((long)now-elapsed);
   const long resumeAfterCutoff=MQLumeWeekSecond(s.resume-MQLumeSecondsOfWeek(lastFriday));
   const bool blocked=elapsed<resumeAfterCutoff;
   s.next_change=(datetime)((long)lastFriday+(blocked ? resumeAfterCutoff : 604800));
   if(blocked!=s.blocked)
   {
      s.blocked=blocked;
      s.next_cleanup_utc=0;
      Print("MQLume weekend shield | blocked=",blocked," | Friday UTC=",c.friday_hour,":",c.friday_minute,
            " | server=",TimeToString(now)," | UTC=",TimeToString(utc),
            " | next_change=",TimeToString(s.next_change));
   }
   return blocked;
}

datetime MQLumeNextFridayCutoff(const MQLumeWeekendConfig &config,const datetime serverNow)
{
   const datetime utc=MQLumeWeekendUtcNow(config,serverNow);
   if(serverNow<=0 || utc<=0) return 0;
   const long offset=(long)serverNow-(long)utc;
   if(MathAbs((double)offset)>14*3600) return 0;
   const long roundedOffset=(long)MathRound((double)offset/60.0)*60;
   if(MathAbs((double)(offset-roundedOffset))>5) return 0;
   const long friday=5*86400+config.friday_hour*3600+config.friday_minute*60;
   long wait=MQLumeWeekSecond(friday-MQLumeSecondsOfWeek(utc));
   if(wait==0) wait=604800;
   return (datetime)((long)utc+wait+roundedOffset);
}
// absence of broker sessions is allowed; disabled symbol trading is denied.
bool MQLumeBrokerSessionAllows(const string symbol,const datetime now)
{
   if(SymbolInfoInteger(symbol,SYMBOL_TRADE_MODE)==SYMBOL_TRADE_MODE_DISABLED) return false;
   MqlDateTime parts;
   if(!TimeToStruct(now,parts)) return false;
   const int today=(parts.day_of_week+7)%7;
   const long seconds=(long)now%86400;
   bool todayHasSessions=false;
   for(int back=0;back<2;back++)
   {
      const int day=(today+7-back)%7;
      const long elapsed=seconds+back*86400;
      for(uint index=0;index<16;index++)
      {
         datetime from=0,to=0;
         if(!SymbolInfoSessionTrade(symbol,(ENUM_DAY_OF_WEEK)day,index,from,to)) break;
         if(back==0) todayHasSessions=true;
         const long end=(long)to+(from>=to ? 86400 : 0);
         if((long)from<=elapsed && elapsed<end) return true;
      }
   }
   if(todayHasSessions) return false;
   for(int day=0;day<7;day++)
   {
      datetime from=0,to=0;
      if(SymbolInfoSessionTrade(symbol,(ENUM_DAY_OF_WEEK)day,0,from,to)) return false;
   }
   return true;
}

uint MQLumeGuardScopeHash(const string text) {
   uint h=2166136261;
   for(int i=0;i<StringLen(text);i++) h=(h^(uint)StringGetCharacter(text,i))*16777619;
   return h;
}
string MQLumeGuardPrefix(const bool prop,const long login,const int scope_variant,const string server,const string symbol,const string protection_id) {
   return (prop?"MD33PF.":"MD38NDD.")+(string)login+"."+(string)scope_variant+"."+(string)(int)MQLumeGuardScopeHash(server+"|"+symbol+"|"+protection_id)+".";
}
bool MQLumeGuardWrite(const string prefix,const string key,const double value) { ResetLastError(); return GlobalVariableSet(prefix+key,value)>0; }
bool MQLumeGuardRead(const string prefix,const string key,double &value) { if(!GlobalVariableCheck(prefix+key)) return false; value=GlobalVariableGet(prefix+key); return true; }
bool MQLumeSaveNormalDaily(const MQLumeNormalDailyConfig &c,MQLumeNormalDailyState &s,const bool tester,const bool flush=true) {
   if(!c.enabled || c.prop_active || !s.ready || tester) return true;
   bool ok=MQLumeGuardWrite(s.prefix,"DAY",(double)s.day);
   if(!MQLumeGuardWrite(s.prefix,"DREF",s.reference)) ok=false;
   if(!MQLumeGuardWrite(s.prefix,"BLK",s.blocked?1.0:0.0)) ok=false;
   if(flush) GlobalVariablesFlush(); return ok;
}
bool MQLumeInitNormalDaily(const MQLumeNormalDailyConfig &c,MQLumeNormalDailyState &s,const bool tester,const datetime now,const double equity) {
   s.ready=false; if(!c.enabled || c.prop_active) return true;
   if(equity<=0) return false;
   double day=0,blocked=0;
   if(!tester && MQLumeGuardRead(s.prefix,"DAY",day)) {
      s.day=(long)MathRound(day);
      if(!MQLumeGuardRead(s.prefix,"DREF",s.reference) || !MQLumeGuardRead(s.prefix,"BLK",blocked)) return false;
      s.blocked=blocked>0.5;
   } else { s.day=MQLumeGuardDay(now); s.reference=equity; s.blocked=false; }
   if(s.day!=MQLumeGuardDay(now)) { s.day=MQLumeGuardDay(now); s.reference=equity; s.blocked=false; }
   if(s.reference<=0) return false;
   s.ready=true; s.actions_busy=false;
   if(!MQLumeSaveNormalDaily(c,s,tester)) { s.ready=false; return false; }
   return true;
}
bool MQLumeNormalDailyAllow(const MQLumeNormalDailyConfig &c,MQLumeNormalDailyState &s,const bool tester,const datetime now,const double equity,const bool act,const bool pending_close_verification,MQLumeGuardActions &actions) {
   actions.close_positions=false; actions.delete_pending=false;
   if(!c.enabled || c.prop_active) return true;
   if(!s.ready || equity<=0) return false;
   long day=MQLumeGuardDay(now); bool changed=day!=s.day;
   if(changed) { s.day=day; s.reference=equity; s.blocked=false; }
   if(!s.blocked && equity<=s.reference*(1.0-c.loss_percent/100.0)+1e-7) { s.blocked=true; changed=true; }
   if(changed && !MQLumeSaveNormalDaily(c,s,tester)) { s.ready=false; return false; }
   if(act && s.blocked && !s.actions_busy) { actions.close_positions=c.close_positions; actions.delete_pending=c.delete_pending; }
   return !s.blocked && !pending_close_verification;
}
bool MQLumeSaveProp(const MQLumePropConfig &c,MQLumePropState &s,const bool tester,const bool flush=true) {
   if(!c.enabled || !s.ready || tester) return true;
   bool ok=MQLumeGuardWrite(s.prefix,"BASE",s.baseline);
   if(!MQLumeGuardWrite(s.prefix,"HWM",s.high_water)) ok=false;
   if(!MQLumeGuardWrite(s.prefix,"DAY",(double)s.day)) ok=false;
   if(!MQLumeGuardWrite(s.prefix,"DREF",s.daily_reference)) ok=false;
   if(!MQLumeGuardWrite(s.prefix,"DBLK",s.daily_blocked?1.0:0.0)) ok=false;
   if(!MQLumeGuardWrite(s.prefix,"TBLK",s.total_blocked?1.0:0.0)) ok=false;
   if(!MQLumeGuardWrite(s.prefix,"TARG",s.target_reached?1.0:0.0)) ok=false;
   if(flush) GlobalVariablesFlush(); return ok;
}
bool MQLumeInitProp(const MQLumePropConfig &c,MQLumePropState &s,const bool tester,const datetime now,const double balance,const double equity) {
   s.ready=false; if(!c.enabled) return true;
   if(balance<=0) return false;
   double day=0,daily=0,total=0,target=0;
   if(!tester && MQLumeGuardRead(s.prefix,"BASE",s.baseline)) {
      if(c.starting_balance>0 && MathAbs(s.baseline-c.starting_balance)>0.01) return false;
      if(!MQLumeGuardRead(s.prefix,"HWM",s.high_water) || !MQLumeGuardRead(s.prefix,"DAY",day) || !MQLumeGuardRead(s.prefix,"DREF",s.daily_reference) || !MQLumeGuardRead(s.prefix,"DBLK",daily) || !MQLumeGuardRead(s.prefix,"TBLK",total) || !MQLumeGuardRead(s.prefix,"TARG",target)) return false;
      s.day=(long)MathRound(day); s.daily_blocked=daily>0.5; s.total_blocked=total>0.5; s.target_reached=target>0.5;
   } else {
      s.baseline=c.starting_balance>0 ? c.starting_balance : balance;
      s.high_water=MathMax(s.baseline,c.drawdown_mode==MQLumePropDrawdown_HighestEquity?equity:balance);
      s.day=MQLumeGuardDay(now,(c.reset_hour*60+c.reset_minute)*60);
      s.daily_reference=c.daily_baseline!=MQLumePropBaseline_Balance?equity:balance;
      s.daily_blocked=false; s.total_blocked=false; s.target_reached=false;
   }
   if(s.baseline<=0 || s.high_water<=0 || s.daily_reference<=0) return false;
   s.ready=true; s.actions_busy=false;
   if(!MQLumeSaveProp(c,s,tester)) { s.ready=false; return false; }
   return true;
}
bool MQLumePropAllow(const MQLumePropConfig &c,MQLumePropState &s,const bool tester,const datetime now,const double balance,const double equity,const int exposure_slots,const bool act,MQLumeGuardActions &actions) {
   actions.close_positions=false; actions.delete_pending=false;
   if(!c.enabled) return true;
   if(!s.ready) return false;
   long day=MQLumeGuardDay(now,(c.reset_hour*60+c.reset_minute)*60);
   bool changed=day!=s.day;
   if(changed) { s.day=day; s.daily_blocked=false; s.daily_reference=c.daily_baseline!=MQLumePropBaseline_Balance?equity:balance; }
   double water=c.drawdown_mode==MQLumePropDrawdown_HighestEquity?equity:balance;
   if(c.drawdown_mode!=MQLumePropDrawdown_Fixed && water>s.high_water+1e-7) {
      s.high_water=water;
      if(!tester && !MQLumeGuardWrite(s.prefix,"HWM",water)) { s.ready=false; return false; }
   }
   if(equity<=0 || balance<=0 || s.daily_reference<=0) return false;
   double daily_amount=c.daily_amount!=MQLumePropDailyAmount_Initial?s.daily_reference:s.baseline;
   double daily_floor=s.daily_reference-(c.daily_loss_percent-c.safety_percent)*daily_amount/100.0;
   double reference=c.drawdown_mode!=MQLumePropDrawdown_Fixed?s.high_water:s.baseline;
   double total_amount=(c.drawdown_mode!=MQLumePropDrawdown_Fixed && c.trailing_amount==MQLumePropTrailing_Fixed)?s.baseline:reference;
   double total_floor=reference-(c.total_loss_percent-c.safety_percent)*total_amount/100.0;
   if(!s.daily_blocked && equity<=daily_floor+1e-7) { s.daily_blocked=true; changed=true; }
   if(!s.total_blocked && equity<=total_floor+1e-7) { s.total_blocked=true; changed=true; }
   if(c.stop_at_target && !s.target_reached && balance>=s.baseline*(1+c.target_percent/100.0)-1e-7) { s.target_reached=true; changed=true; }
   if(changed && !MQLumeSaveProp(c,s,tester)) { s.ready=false; return false; }
   bool limit=s.daily_blocked || s.total_blocked, target=s.target_reached && c.stop_at_target;
   if(act && !s.actions_busy && (limit || target)) {
      actions.close_positions=(limit && c.close_at_limit) || (target && c.close_at_target);
      actions.delete_pending=c.delete_pending;
   }
   return !limit && !target && (c.max_slots<=0 || exposure_slots<c.max_slots);
}


string MQLumeNewsCurrency(string currency) {
   StringTrimLeft(currency);StringTrimRight(currency);StringToUpper(currency);
   if(currency=="") { currency=SymbolInfoString(_Symbol,SYMBOL_CURRENCY_PROFIT);if(currency=="") currency="USD"; }
   return currency;
}
bool MQLumeNewsCurrencyValid(const string currency) {
   if(StringLen(currency)!=3) return false;
   for(int i=0;i<3;i++) { ushort c=StringGetCharacter(currency,i); if(c<'A' || c>'Z') return false; }
   return true;
}
// selected major-event exceptions do not disable the general importance filter.
enum MQLumeMajorNewsKind
{
   MQLUME_NEWS_OTHER=0,
   MQLUME_NEWS_NFP=1,
   MQLUME_NEWS_CPI=2,
   MQLUME_NEWS_FOMC=3
};

int MQLumeNewsEventKind(const string name,const string code) {
   string text=name+" "+code; StringToLower(text); StringReplace(text,"-"," "); StringReplace(text,"_"," ");
   bool speech=StringFind(text,"speech")>=0 || StringFind(text,"speaks")>=0 || StringFind(text,"member")>=0;
   if((StringFind(text,"fomc")>=0 && !speech) || StringFind(text,"federal funds rate")>=0 || StringFind(text,"fed interest rate decision")>=0 || StringFind(text,"federal reserve interest rate decision")>=0 || StringFind(text,"fed monetary policy statement")>=0) return MQLUME_NEWS_FOMC;
   if(StringFind(text,"adp")>=0) return MQLUME_NEWS_OTHER;
   if(StringFind(text,"nonfarm payroll")>=0 || StringFind(text,"non farm payroll")>=0 || StringFind(text,"non farm employment change")>=0 || StringFind(text,"nonfarm employment change")>=0 || StringFind(text,"employment situation")>=0) return MQLUME_NEWS_NFP;
   if(StringFind(text,"cleveland fed median cpi")>=0 || StringFind(text,"median cpi")>=0 || StringFind(text,"trimmed mean cpi")>=0 || StringFind(text,"sticky price cpi")>=0) return MQLUME_NEWS_OTHER;
   if(StringFind(text,"consumer price index")>=0 || StringFind(text,"core cpi")>=0 || StringFind(text,"(cpi)")>=0 || StringFind(text,"cpi m/m")>=0 || StringFind(text,"cpi y/y")>=0) return MQLUME_NEWS_CPI;
   return MQLUME_NEWS_OTHER;
}
bool MQLumeNewsMajorPolicy(const MQLumeNewsConfig &c,const int kind,int &before,int &after) {
   before=0; after=0; if(!c.major_control) return false;
   if(kind==MQLUME_NEWS_NFP && !c.trade_nfp) { before=c.nfp_before;after=c.nfp_after;return true; }
   if(kind==MQLUME_NEWS_CPI && !c.trade_cpi) { before=c.cpi_before;after=c.cpi_after;return true; }
   if(kind==MQLUME_NEWS_FOMC && !c.trade_fomc) { before=c.fomc_before;after=c.fomc_after;return true; }
   return false;
}
bool MQLumeSelectNewsPolicy(const MQLumeNewsConfig &c,const MQLumeNewsRawRecord &event,int &before,int &after,int &kind) {
   before=0;after=0;kind=MQLumeNewsEventKind(event.name,event.event_code);
   bool selected=c.calendar_shield && ((event.importance==3 && c.filter_high) || (event.importance==2 && c.filter_moderate));
   if(selected) { before=c.news_before;after=c.news_after; }
   int major_before=0,major_after=0;
   if(MQLumeNewsMajorPolicy(c,kind,major_before,major_after)) { selected=true;before=MathMax(before,major_before);after=MathMax(after,major_after); }
   return selected;
}
bool MQLumeAppendNewsWindow(MQLumeNewsWindow &rows[],const MQLumeNewsRawRecord &event,const int before,const int after,const int kind) {
   datetime start=(datetime)((long)event.event_time-(long)before*60),end=(datetime)((long)event.event_time+(long)after*60);
   int count=ArraySize(rows);
   for(int i=0;i<count;i++) if(rows[i].event_id==event.event_id && rows[i].event_time==event.event_time && rows[i].start==start && rows[i].end==end) return true;
   if(count>=512 || ArrayResize(rows,count+1)!=count+1) return false;
   rows[count].event_time=event.event_time;rows[count].start=start;rows[count].end=end;rows[count].name=event.name;
   rows[count].value_id=event.value_id;rows[count].event_id=event.event_id;rows[count].event_code=event.event_code;rows[count].kind=kind;
   return true;
}
// failed/partial refreshes retain unexpired confirmed windows.
bool MQLumeApplyNewsBatch(const MQLumeNewsConfig &c,MQLumeNewsState &s,MQLumeNewsWindow &windows[],const MQLumeNewsBatchMeta &meta,const MQLumeNewsRawRecord &events[],const datetime now) {
   bool healthy=meta.complete && !meta.truncated && meta.history_error==0 && meta.lookup_error==0 && meta.lookup_failures==0 && meta.requested_at>0 && meta.requested_at<=now && now<=meta.requested_at+86400;
   int keep=0;for(int i=0;i<ArraySize(windows);i++) if(now<=windows[i].end) { if(keep!=i) windows[keep]=windows[i];keep++; }
   ArrayResize(windows,keep);
   for(int i=0;i<ArraySize(events);i++) {
      int before=0,after=0,kind=MQLUME_NEWS_OTHER;
      if(MQLumeSelectNewsPolicy(c,events[i],before,after,kind) && now<=(datetime)((long)events[i].event_time+(long)after*60))
         if(!MQLumeAppendNewsWindow(windows,events[i],before,after,kind)) healthy=false;
   }
   s.first_check_complete=true;s.cache_healthy=healthy;
   if(healthy) s.cache_valid_until=meta.requested_at+86400;
   return healthy;
}
// durable cache offsets are seconds and permit up to eighteen hours.
bool MQLumeNewsCacheOffset(int &seconds) {
   seconds=0;datetime server=TimeTradeServer(),utc=TimeGMT();
   if(server<=0 || utc<=0) return false;
   long delta=(long)server-(long)utc;if(MathAbs((double)delta)>64800) return false;
   int rounded=(int)MathRound((double)delta/60.0)*60;
   if(MathAbs((double)(delta-rounded))>2.0) return false;
   seconds=rounded;return true;
}
bool MQLumeNewsCacheRecordValid(const MQLumeNewsCachedRecord &r,const datetime now) {
   if(r.event.value_id==0 || r.event.event_id==0 || r.event.event_time<=0 || r.event.importance<0 || r.event.importance>3 || r.observed_at<=0 || now<r.observed_at || r.event.name=="") return false;
   if(r.event.event_time<r.observed_at-86400 || r.observed_at+259200<r.event.event_time) return false;
   if(r.offset_known && (MathAbs((double)r.offset_seconds)>64800 || r.offset_seconds%60!=0)) return false;
   uchar name[],code[];
   int name_size=StringToCharArray(r.event.name,name,0,WHOLE_ARRAY,CP_UTF8)-1,code_size=StringToCharArray(r.event.event_code,code,0,WHOLE_ARRAY,CP_UTF8)-1;
   return name_size>=0 && name_size<=768 && code_size>=0 && code_size<=256;
}
bool MQLumeAppendNewsCache(MQLumeNewsCachedRecord &records[],const MQLumeNewsCachedRecord &r,const datetime now) {
   if(!MQLumeNewsCacheRecordValid(r,now)) return false;
   if(now<=0 || now<r.observed_at || r.observed_at+259200<now || r.event.event_time+86400<now) return true;
   int n=ArraySize(records);
   for(int i=0;i<n;i++) if(records[i].event.event_id==r.event.event_id && records[i].event.event_time==r.event.event_time) {
      if(records[i].observed_at<=r.observed_at) records[i]=r;return true;
   }
   if(n>=512 || ArrayResize(records,n+1)!=n+1) return false;
   records[n]=r;return true;
}
void MQLumePruneNewsCache(MQLumeNewsCachedRecord &records[],const datetime now,const bool offset_known,const int offset_seconds) {
   int keep=0;
   if(now>0 && offset_known) for(int i=0;i<ArraySize(records);i++) if(records[i].observed_at<=now && now<=records[i].observed_at+259200 && now<=records[i].event.event_time+86400 && records[i].offset_known && records[i].offset_seconds==offset_seconds) { if(keep!=i) records[keep]=records[i];keep++; }
   ArrayResize(records,keep);
}
void MQLumeRestoreConfirmedNews(const MQLumeNewsConfig &c,MQLumeNewsWindow &windows[],MQLumeNewsCachedRecord &records[],const datetime now,const bool offset_known,const int offset_seconds) {
   MQLumePruneNewsCache(records,now,offset_known,offset_seconds);
   for(int i=0;i<ArraySize(records);i++) {
      int before=0,after=0,kind=MQLUME_NEWS_OTHER;
      if(MQLumeSelectNewsPolicy(c,records[i].event,before,after,kind) && before>=0 && before<=1440 && after>=0 && after<=1440 && now<=(datetime)((long)records[i].event.event_time+(long)after*60)) MQLumeAppendNewsWindow(windows,records[i].event,before,after,kind);
   }
}
// Scheduled backup events use UTC and remain available without calendar access.
const datetime mqlumeOfficialUtcTimes[]={D'2026.09.16 18:00:00',D'2026.10.02 12:30:00',D'2026.10.14 12:30:00',D'2026.10.28 18:00:00',D'2026.11.06 13:30:00',D'2026.11.10 13:30:00',D'2026.12.04 13:30:00',D'2026.12.09 19:00:00',D'2026.12.10 13:30:00',D'2027.01.08 13:30:00',D'2027.01.13 13:30:00',D'2027.01.27 19:00:00',D'2027.02.05 13:30:00',D'2027.02.11 13:30:00',D'2027.03.05 13:30:00',D'2027.03.10 13:30:00',D'2027.03.17 18:00:00',D'2027.04.02 12:30:00',D'2027.04.13 12:30:00',D'2027.04.28 18:00:00',D'2027.05.07 12:30:00',D'2027.05.12 12:30:00',D'2027.06.04 12:30:00',D'2027.06.09 18:00:00',D'2027.06.10 12:30:00',D'2027.07.02 12:30:00',D'2027.07.14 12:30:00',D'2027.07.28 18:00:00',D'2027.08.06 12:30:00',D'2027.08.11 12:30:00',D'2027.09.03 12:30:00',D'2027.09.14 12:30:00',D'2027.09.15 18:00:00',D'2027.10.08 12:30:00',D'2027.10.14 12:30:00',D'2027.10.27 18:00:00',D'2027.11.05 12:30:00',D'2027.11.10 13:30:00',D'2027.12.03 13:30:00',D'2027.12.08 19:00:00',D'2027.12.10 13:30:00'};
const int mqlumeOfficialUtcKinds[]={3,1,2,3,1,2,1,3,2,1,2,3,1,2,1,2,3,1,2,3,1,2,1,3,2,1,2,3,1,2,1,2,3,1,2,3,1,2,1,3,2};
const string mqlumeOfficialUtcNames[]={"OFFICIAL BACKUP: FOMC STATEMENT (SEP 2026)","OFFICIAL BACKUP: EMPLOYMENT SITUATION / NFP (SEP 2026)","OFFICIAL BACKUP: US CPI (SEP 2026)","OFFICIAL BACKUP: FOMC STATEMENT (OCT 2026)","OFFICIAL BACKUP: EMPLOYMENT SITUATION / NFP (OCT 2026)","OFFICIAL BACKUP: US CPI (OCT 2026)","OFFICIAL BACKUP: EMPLOYMENT SITUATION / NFP (NOV 2026)","OFFICIAL BACKUP: FOMC STATEMENT (DEC 2026)","OFFICIAL BACKUP: US CPI (NOV 2026)","OFFICIAL BACKUP: EMPLOYMENT SITUATION / NFP (DEC 2026)","OFFICIAL BACKUP: US CPI (DEC 2026)","OFFICIAL BACKUP: FOMC STATEMENT (JAN 2027; DATE TENTATIVE)","OFFICIAL BACKUP: EMPLOYMENT SITUATION / NFP (JAN 2027)","OFFICIAL BACKUP: US CPI (JAN 2027)","OFFICIAL BACKUP: EMPLOYMENT SITUATION / NFP (FEB 2027)","OFFICIAL BACKUP: US CPI (FEB 2027)","OFFICIAL BACKUP: FOMC STATEMENT (MAR 2027; DATE TENTATIVE)","OFFICIAL BACKUP: EMPLOYMENT SITUATION / NFP (MAR 2027)","OFFICIAL BACKUP: US CPI (MAR 2027)","OFFICIAL BACKUP: FOMC STATEMENT (APR 2027; DATE TENTATIVE)","OFFICIAL BACKUP: EMPLOYMENT SITUATION / NFP (APR 2027)","OFFICIAL BACKUP: US CPI (APR 2027)","OFFICIAL BACKUP: EMPLOYMENT SITUATION / NFP (MAY 2027)","OFFICIAL BACKUP: FOMC STATEMENT (JUN 2027; DATE TENTATIVE)","OFFICIAL BACKUP: US CPI (MAY 2027)","OFFICIAL BACKUP: EMPLOYMENT SITUATION / NFP (JUN 2027)","OFFICIAL BACKUP: US CPI (JUN 2027)","OFFICIAL BACKUP: FOMC STATEMENT (JUL 2027; DATE TENTATIVE)","OFFICIAL BACKUP: EMPLOYMENT SITUATION / NFP (JUL 2027)","OFFICIAL BACKUP: US CPI (JUL 2027)","OFFICIAL BACKUP: EMPLOYMENT SITUATION / NFP (AUG 2027)","OFFICIAL BACKUP: US CPI (AUG 2027)","OFFICIAL BACKUP: FOMC STATEMENT (SEP 2027; DATE TENTATIVE)","OFFICIAL BACKUP: EMPLOYMENT SITUATION / NFP (SEP 2027)","OFFICIAL BACKUP: US CPI (SEP 2027)","OFFICIAL BACKUP: FOMC STATEMENT (OCT 2027; DATE TENTATIVE)","OFFICIAL BACKUP: EMPLOYMENT SITUATION / NFP (OCT 2027)","OFFICIAL BACKUP: US CPI (OCT 2027)","OFFICIAL BACKUP: EMPLOYMENT SITUATION / NFP (NOV 2027)","OFFICIAL BACKUP: FOMC STATEMENT (DEC 2027; DATE TENTATIVE)","OFFICIAL BACKUP: US CPI (NOV 2027)"};

// Minimum last covered event+after among selected major kinds. UTC, inclusive.
datetime MQLumeOfficialCoverageEnd(const MQLumeNewsConfig &c)
{
   if(!c.official_backup || MQLumeNewsCurrency(c.currency)!="USD" || !c.major_control) return 0;
   datetime coverage=0;
   for(int kind=MQLUME_NEWS_NFP;kind<=MQLUME_NEWS_FOMC;kind++)
   {
      int before=0,after=0;
      if(!MQLumeNewsMajorPolicy(c,kind,before,after)) continue;
      datetime last=0;
      for(int i=0;i<41;i++)
         if(mqlumeOfficialUtcKinds[i]==kind && mqlumeOfficialUtcTimes[i]>last) last=mqlumeOfficialUtcTimes[i];
      datetime end=(datetime)((long)last+(long)after*60);
      if(coverage<=0 || end<coverage) coverage=end;
   }
   return coverage;
}

bool MQLumeNativeCalendarRequired(const MQLumeNewsConfig &c,const datetime utc)
{
   if(c.calendar_shield && (c.filter_high || c.filter_moderate)) return true;
   if(!c.major_control || (c.trade_nfp && c.trade_cpi && c.trade_fomc)) return false;
   return utc<D'2025.01.01 00:00:00' || utc>MQLumeOfficialCoverageEnd(c);
}

void MQLumeUpdateOfficialNews(const MQLumeNewsConfig &c,MQLumeOfficialNewsState &s,const bool tester,const datetime utc,const datetime server,const datetime last_tick,const ulong now_ms) {
   if(s.last_refresh_ms!=0 && now_ms>=s.last_refresh_ms && now_ms-s.last_refresh_ms<500 && s.last_refresh_utc==utc) return;
   s.last_refresh_ms=now_ms;s.last_refresh_utc=utc;s.active=false;s.kind=MQLUME_NEWS_OTHER;s.event_utc=0;s.until_utc=0;s.next_event_utc=0;s.name="";s.next_name="";s.warning="";s.offset_known=false;s.offset_minutes=0;
   if(tester) { s.status="TESTER_DISABLED";return; }
   if(!c.official_backup) { s.status="DISABLED_BY_USER";return; }
   if(MQLumeNewsCurrency(c.currency)!="USD") { s.status="DISABLED_NON_USD_CURRENCY";return; }
   if(!c.major_control) { s.status="DISABLED_MAJOR_CONTROL_OFF";return; }
   if(c.trade_nfp && c.trade_cpi && c.trade_fomc) { s.status="NO_SELECTED_MAJOR_EVENTS";return; }
   if(utc<D'2025.01.01 00:00:00') { s.status="UTC_CLOCK_UNAVAILABLE";return; }
   long delta=(long)server-(long)utc;
   if(server>0 && (last_tick<=0 || MathAbs((double)((long)server-(long)last_tick))<=300) && MathAbs((double)delta)<=50400) {
      int minutes=(int)((delta+(delta<0?-30:30))/60);
      if(MathAbs((double)(delta-minutes*60))<=5) { s.offset_known=true;s.offset_minutes=minutes; }
   }
   long last[4]={0,0,0,0};
   for(int i=0;i<41;i++) {
      int before=0,after=0,kind=mqlumeOfficialUtcKinds[i];if(!MQLumeNewsMajorPolicy(c,kind,before,after)) continue;
      last[kind]=MathMax(last[kind],mqlumeOfficialUtcTimes[i]);
      datetime start=(datetime)(mqlumeOfficialUtcTimes[i]-(long)before*60),end=(datetime)(mqlumeOfficialUtcTimes[i]+(long)after*60);
      if(start<=utc && utc<=end && s.until_utc<=end) { s.active=true;s.kind=kind;s.event_utc=(datetime)mqlumeOfficialUtcTimes[i];s.until_utc=end;s.name=mqlumeOfficialUtcNames[i]; }
      if(utc<=mqlumeOfficialUtcTimes[i] && (s.next_event_utc==0 || mqlumeOfficialUtcTimes[i]<s.next_event_utc)) { s.next_event_utc=(datetime)mqlumeOfficialUtcTimes[i];s.next_name=mqlumeOfficialUtcNames[i]; }
   }
   string missing="";
   for(int kind=MQLUME_NEWS_NFP;kind<=MQLUME_NEWS_FOMC;kind++) { int before=0,after=0;if(MQLumeNewsMajorPolicy(c,kind,before,after) && last[kind]+(long)after*60<utc) { if(missing!="") missing+=", ";missing+=(kind==MQLUME_NEWS_NFP?"NFP":kind==MQLUME_NEWS_CPI?"CPI":"FOMC"); } }
   if(missing!="") s.warning="UPDATE REQUIRED FOR: "+missing;
   s.status=s.active?"ACTIVE_OFFICIAL_UTC":s.warning==""?"READY_FINITE_OFFICIAL_UTC":s.next_event_utc>0?"PARTIAL_COVERAGE_UPDATE_REQUIRED":"EXHAUSTED_UPDATE_REQUIRED";
}

// consumes confirmed windows. It does not construct or refresh the calendar worker.
bool MQLumeNewsBlocked(const MQLumeNewsConfig &c,MQLumeNewsState &s,const MQLumeNewsWindow &windows[],const bool tester,const datetime now,const ulong now_ms,const bool backup_active,const datetime backup_event,const datetime backup_until,const string backup_name,const bool native_calendar_required) {
   if(tester) return false;
   if(!(c.calendar_shield && (c.filter_high || c.filter_moderate)) && (!c.major_control || (c.trade_nfp && c.trade_cpi && c.trade_fomc))) return false;
   if(!s.first_check_complete && s.worker_started && now_ms-s.worker_started_ms>9999) { s.first_check_complete=true; s.cache_healthy=false; }
   s.blocked=false; s.reason=""; s.event_time=0; s.known_until=0; s.confirmed_name="";
   if(s.cache_healthy && s.cache_valid_until>0 && now<=s.cache_valid_until)
   for(int i=0;i<ArraySize(windows);i++) if(windows[i].start<=now && now<=windows[i].end) {
      s.blocked=true;
      if(s.known_until<=windows[i].end) { s.known_until=windows[i].end; s.confirmed_name=windows[i].name; s.event_time=windows[i].event_time; }
   }
   s.official_backup_active=backup_active; s.official_event_utc=backup_event; s.official_until_utc=backup_until;
   if(backup_active) { s.blocked=true; if(s.confirmed_name=="") s.confirmed_name=backup_name; }
   datetime ffEvent=0,ffUntil=0; string ffName="";
   s.forex_factory_active=MQLumeFFActive(c,TimeGMT(),ffEvent,ffUntil,ffName);
   s.forex_factory_event_utc=ffEvent; s.forex_factory_until_utc=ffUntil;
   if(s.forex_factory_active) { s.blocked=true; if(s.confirmed_name=="") s.confirmed_name=ffName; }
   datetime rememberedUtc=(datetime)MathMax((long)(backup_active?backup_until:0),(long)(s.forex_factory_active?ffUntil:0));
   bool remembered=MQLumeRememberNewsWindow(DeletePendingBeforeNews,now,TimeGMT(),s.known_until,rememberedUtc,s.confirmed_name);
   if(remembered) { s.blocked=true; if(s.confirmed_name=="") s.confirmed_name=mqlumeNewsRearm.name; }
   if(s.blocked) s.reason=s.confirmed_name;
   else if(!s.first_check_complete) { s.blocked=true; s.reason="CALENDAR INITIAL CHECK PENDING / NO ORDER ACTION"; }
   else if(c.fail_closed && native_calendar_required && (!s.cache_healthy || s.cache_valid_until<=0 || s.cache_valid_until<now)) { s.blocked=true; s.reason="CALENDAR UNAVAILABLE / CACHE STALE"; }
   return s.blocked;
}
bool MQLumeNewsCleanupRequired(const bool news_blocked,const bool delete_before_news,const MQLumeNewsState &s,const datetime server_now,const datetime utc_now) {
   if(!news_blocked || !delete_before_news || s.confirmed_name=="") return false;
   bool calendar_confirmed=server_now>0 && s.cache_healthy && s.cache_valid_until>0
      && server_now<=s.cache_valid_until && server_now<=s.known_until;
   bool official_confirmed=utc_now>0 && s.official_backup_active && s.official_event_utc>0
      && utc_now<=s.official_until_utc;
   bool ff_confirmed=utc_now>0 && s.forex_factory_active && s.forex_factory_event_utc>0 && utc_now<=s.forex_factory_until_utc;
   return calendar_confirmed || official_confirmed || ff_confirmed;
}
// Spread cleanup is an execution-layer operation. This transition never clears its latch by price alone.
bool MQLumeUpdateSpreadGuard(MQLumeSpreadState &s,const MqlTick &quote,const bool tick_ok,const double pip_size,const double threshold,const double resume_ratio) {
   if(!tick_ok || !MathIsValidNumber(pip_size) || pip_size<=0 || !MathIsValidNumber(quote.bid) || !MathIsValidNumber(quote.ask) || quote.bid<=0 || quote.ask<quote.bid || quote.time_msc<=0) { s.invalid_quotes++; return false; }
   double spread=(quote.ask-quote.bid)/pip_size;
   if(!MathIsValidNumber(spread)) { s.invalid_quotes++; return false; }
   s.valid_quotes++; s.maximum_spread=MathMax(s.maximum_spread,spread);
   if(spread>threshold+1e-8) { s.wide_quotes++; if(!s.blocked) s.transitions++; s.blocked=true; s.pending_cleanup=true; }
   else if(spread<=threshold*resume_ratio+1e-8) s.blocked=false;
   return true;
}

const int NEWS_CACHE_HEADER_BYTES=16;
const uint NEWS_CACHE_PACKET_TYPE=0xa352;
const uint NEWS_CACHE_RECORD_TAG=0xa34a;
const int NEWS_CACHE_INVALID_RECORD=414001;
const int NEWS_CACHE_INVALID_HEADER=414002;
const int NEWS_CACHE_CAPACITY_ERROR=414003;
const int NEWS_CACHE_MAX_AGE_SECONDS=259200;
const uint NEWS_CACHE_MAX_ENCODED_OFFSET=129600;
const int NEWS_CACHE_OFFSET_BIAS_SECONDS=64800;
const int NEWS_CACHE_MAX_RECORDS=512;

uint MQLumeNewsServerHash(const string server)
{
   uchar bytes[];
   int n=StringToCharArray(server,bytes,0,WHOLE_ARRAY,CP_UTF8)-1;
   if(n<0) return 0;
   uint hash=2166136261;
   for(int i=0;i<n;i++) hash=(hash^bytes[i])*16777619;
   return hash;
}
struct MQLumeNewsCacheState
{
   bool loaded,dirty;
   ulong last_error_ms;
};
string MQLumeNewsCachePath(const long login,const string server,const string currency)
{
   return "MQLumeNewsCache418\\"+(string)login+"_"+(string)MQLumeNewsServerHash(server)+"_"+currency;
}
void MQLumeNewsCacheLog(MQLumeNewsCacheState &s,const string action,const int error)
{
   ulong now=GetTickCount64();
   if(s.last_error_ms!=0 && now-s.last_error_ms<60000) return;
   s.last_error_ms=now;
   Print("MQLume confirmed-news cache | action=",action," | error=",error," | no_calendar_health_claim=true | confirmed_RAM_windows_unchanged=true");
}
bool MQLumeCopyNewsCache(MQLumeNewsCachedRecord &to[],const MQLumeNewsCachedRecord &from[])
{
   int n=ArraySize(from);
   if(ArrayResize(to,n)!=n) return false;
   for(int i=0;i<n;i++) to[i]=from[i];
   return true;
}
// validate the entire packet before publishing any record.
bool MQLumeReadNewsCacheSlot(const string path,const long login,const string server,const string currency,const datetime now,MQLumeNewsCachedRecord &records[],ulong &generation,int &error)
{
   ArrayResize(records,0);
   generation=0;
   uchar bytes[];
   int payloadEnd=0,cursor=NEWS_CACHE_HEADER_BYTES;
   error=NEWS_CACHE_INVALID_HEADER;
   if(!MQLumeCWReadPacket(path,NEWS_CACHE_PACKET_TYPE,bytes,payloadEnd,error)) return false;
   uint tag=0,serverHash=0,recordCount=0;
   ulong storedLogin=0,createdAt=0;
   string storedServer="",storedCurrency="";
   if(!MQLumeCWGetU32(bytes,cursor,payloadEnd,tag) ||
      tag!=NEWS_CACHE_RECORD_TAG ||
      !MQLumeCWGetU64(bytes,cursor,payloadEnd,storedLogin) ||
      !MQLumeCWGetU32(bytes,cursor,payloadEnd,serverHash) ||
      !MQLumeCWGetString(bytes,cursor,payloadEnd,storedServer,256) ||
      !MQLumeCWGetString(bytes,cursor,payloadEnd,storedCurrency,3) ||
      !MQLumeCWGetU64(bytes,cursor,payloadEnd,generation) ||
      !MQLumeCWGetU64(bytes,cursor,payloadEnd,createdAt) ||
      !MQLumeCWGetU32(bytes,cursor,payloadEnd,recordCount))
   {
      error=NEWS_CACHE_INVALID_HEADER;
      return false;
   }
   if(login<=0 ||
      storedLogin!=(ulong)login ||
      storedServer!=server ||
      serverHash!=MQLumeNewsServerHash(server) ||
      storedCurrency!=currency ||
      !MQLumeNewsCurrencyValid(currency) ||
      generation==0 ||
      recordCount>(uint)NEWS_CACHE_MAX_RECORDS ||
      (long)createdAt<=0 ||
      (long)now<(long)createdAt ||
      (long)now-(long)createdAt>NEWS_CACHE_MAX_AGE_SECONDS)
   {
      generation=0;
      error=NEWS_CACHE_INVALID_HEADER;
      return false;
   }
   MQLumeNewsCachedRecord validatedRecords[];
   if(ArrayResize(validatedRecords,(int)recordCount)!=(int)recordCount)
   {
      generation=0;
      error=NEWS_CACHE_CAPACITY_ERROR;
      return false;
   }
   for(uint i=0;i<recordCount;i++)
   {
      ulong observed=0,event_time=0;
      uint known=0,offset=0,importance=0;
      if(!MQLumeCWGetU64(bytes,cursor,payloadEnd,observed) ||
         !MQLumeCWGetU32(bytes,cursor,payloadEnd,known) ||
         !MQLumeCWGetU32(bytes,cursor,payloadEnd,offset) ||
         !MQLumeCWGetU64(bytes,cursor,payloadEnd,validatedRecords[i].event.value_id) ||
         !MQLumeCWGetU64(bytes,cursor,payloadEnd,validatedRecords[i].event.event_id) ||
         !MQLumeCWGetU64(bytes,cursor,payloadEnd,event_time) ||
         !MQLumeCWGetU32(bytes,cursor,payloadEnd,importance) ||
         !MQLumeCWGetString(bytes,cursor,payloadEnd,validatedRecords[i].event.name,768) ||
         !MQLumeCWGetString(bytes,cursor,payloadEnd,validatedRecords[i].event.event_code,256))
      {
         generation=0;
         error=NEWS_CACHE_INVALID_RECORD;
         return false;
      }
      if((long)observed<0 ||
         (long)event_time<0 ||
         importance>3 ||
         known>1 ||
         offset>NEWS_CACHE_MAX_ENCODED_OFFSET ||
         (known==0 && offset!=NEWS_CACHE_OFFSET_BIAS_SECONDS))
      {
         generation=0;
         error=NEWS_CACHE_INVALID_RECORD;
         return false;
      }
      validatedRecords[i].observed_at=(datetime)observed;
      validatedRecords[i].offset_known=known==1;
      validatedRecords[i].offset_seconds=(int)offset-NEWS_CACHE_OFFSET_BIAS_SECONDS;
      validatedRecords[i].event.event_time=(datetime)event_time;
      validatedRecords[i].event.importance=(int)importance;
      if(!MQLumeNewsCacheRecordValid(validatedRecords[i],(datetime)createdAt))
      {
         generation=0;
         error=NEWS_CACHE_INVALID_RECORD;
         return false;
      }
   }
   if(cursor!=payloadEnd)
   {
      generation=0;
      error=NEWS_CACHE_INVALID_RECORD;
      return false;
   }
   int offset=0;
   bool offset_known=MQLumeNewsCacheOffset(offset);
   MQLumePruneNewsCache(validatedRecords,now,offset_known,offset);
   if(!MQLumeCopyNewsCache(records,validatedRecords))
   {
      ArrayResize(records,0);
      generation=0;
      error=NEWS_CACHE_CAPACITY_ERROR;
      return false;
   }
   error=0;
   return true;
}
bool MQLumeMergeNewsCacheSlots(const string path,const long login,const string server,const string currency,const datetime now,MQLumeNewsCachedRecord &records[],ulong &generationA,ulong &generationB)
{
   generationA=0;
   generationB=0;
   bool merged=true;
   for(int slot=0;slot<2;slot++)
   {
      MQLumeNewsCachedRecord loaded[];
      ulong generation=0;
      int error=0;
      if(MQLumeReadNewsCacheSlot(path+(slot==0?".a.bin":".b.bin"),login,server,currency,now,loaded,generation,error))
      {
         if(slot==0) generationA=generation;
         else generationB=generation;
         for(int i=0;i<ArraySize(loaded);i++) if(!MQLumeAppendNewsCache(records,loaded[i],now)) merged=false;
      }
   }
   return merged;
}
void MQLumeLoadConfirmedNewsCache(const bool enabled,const MQLumeNewsConfig &c,MQLumeNewsCacheState &cache,MQLumeNewsCachedRecord &records[],MQLumeNewsWindow &windows[],const long login,const string server,const datetime now)
{
   if(!enabled || cache.loaded || now<=0) return;
   cache.loaded=true;
   string currency=MQLumeNewsCurrency(c.currency),path=MQLumeNewsCachePath(login,server,currency);
   ulong a=0,b=0;
   bool merged=MQLumeMergeNewsCacheSlots(path,login,server,currency,now,records,a,b);
   int offset=0;
   bool known=MQLumeNewsCacheOffset(offset);
   MQLumeRestoreConfirmedNews(c,windows,records,now,known,offset);
   if(!merged) MQLumeNewsCacheLog(cache,"load_capacity",NEWS_CACHE_CAPACITY_ERROR);
}
bool MQLumeEncodeNewsCache(const long login,const string server,const string currency,const datetime now,const ulong generation,const MQLumeNewsCachedRecord &records[],uchar &bytes[])
{
   if(login<=0 || server=="" || !MQLumeNewsCurrencyValid(currency) || generation==0 || ArraySize(records)>NEWS_CACHE_MAX_RECORDS) return false;
   if(!MQLumeCWBeginPacket(bytes,NEWS_CACHE_PACKET_TYPE) ||
      !MQLumeCWPutU32(bytes,NEWS_CACHE_RECORD_TAG) ||
      !MQLumeCWPutU64(bytes,(ulong)login) ||
      !MQLumeCWPutU32(bytes,MQLumeNewsServerHash(server)) ||
      !MQLumeCWPutString(bytes,server,256) ||
      !MQLumeCWPutString(bytes,currency,3) ||
      !MQLumeCWPutU64(bytes,generation) ||
      !MQLumeCWPutU64(bytes,(ulong)now) ||
      !MQLumeCWPutU32(bytes,(uint)ArraySize(records))) return false;
   for(int i=0;i<ArraySize(records);i++)
   {
      if(!MQLumeNewsCacheRecordValid(records[i],now)) return false;
      if(!MQLumeCWPutU64(bytes,(ulong)records[i].observed_at) ||
         !MQLumeCWPutU32(bytes,records[i].offset_known?1:0) ||
         !MQLumeCWPutU32(bytes,records[i].offset_known?(uint)(records[i].offset_seconds+NEWS_CACHE_OFFSET_BIAS_SECONDS):NEWS_CACHE_OFFSET_BIAS_SECONDS) ||
         !MQLumeCWPutU64(bytes,records[i].event.value_id) ||
         !MQLumeCWPutU64(bytes,records[i].event.event_id) ||
         !MQLumeCWPutU64(bytes,(ulong)records[i].event.event_time) ||
         !MQLumeCWPutU32(bytes,(uint)records[i].event.importance) ||
         !MQLumeCWPutString(bytes,records[i].event.name,768) ||
         !MQLumeCWPutString(bytes,records[i].event.event_code,256)) return false;
   }
   return MQLumeCWFinishPacket(bytes);
}
// lock, merge both generations, write and verify temporary packet, replace older slot.
bool MQLumeSaveConfirmedNewsCache(const bool enabled,const MQLumeNewsConfig &c,MQLumeNewsCacheState &cache,MQLumeNewsCachedRecord &records[],const long login,const string server,const datetime now)
{
   if(!enabled || !cache.dirty || now<=0) return true;
   string currency=MQLumeNewsCurrency(c.currency),path=MQLumeNewsCachePath(login,server,currency);
   FolderCreate("MQLumeNewsCache418");
   ResetLastError();
   int lock=FileOpen(path+".lock",FILE_BIN|FILE_READ|FILE_WRITE);
   if(lock==INVALID_HANDLE)
   {
      MQLumeNewsCacheLog(cache,"save_deferred_lock",GetLastError());
      return false;
   }
   MQLumeNewsCachedRecord merged[];
   if(!MQLumeCopyNewsCache(merged,records))
   {
      FileClose(lock);
      MQLumeNewsCacheLog(cache,"save_allocation",NEWS_CACHE_CAPACITY_ERROR);
      return false;
   }
   int offset=0;
   bool known=MQLumeNewsCacheOffset(offset);
   MQLumePruneNewsCache(merged,now,known,offset);
   ulong a=0,b=0;
   bool mergeComplete=MQLumeMergeNewsCacheSlots(path,login,server,currency,now,merged,a,b);
   ulong generation=(a>b?a:b)+1;
   if(generation==0) generation=ULONG_MAX;
   string temporaryPath=path+"."+(string)ChartID()+".tmp",targetPath=path+(b<a?".b.bin":".a.bin");
   uchar bytes[];
   int error=NEWS_CACHE_CAPACITY_ERROR;
   bool ok=mergeComplete && MQLumeEncodeNewsCache(login,server,currency,now,generation,merged,bytes) && MQLumeCWWritePacket(temporaryPath,bytes,error);
   if(ok)
   {
      MQLumeNewsCachedRecord verified[];
      ulong verifiedGeneration=0;
      ok=MQLumeReadNewsCacheSlot(temporaryPath,login,server,currency,now,verified,verifiedGeneration,error) &&
         verifiedGeneration==generation &&
         ArraySize(verified)==ArraySize(merged);
      if(ok)
      {
         ResetLastError();
         ok=FileMove(temporaryPath,0,targetPath,FILE_REWRITE);
         if(!ok) error=GetLastError();
      }
   }
   if(!ok)
   {
      if(FileIsExist(temporaryPath)) FileDelete(temporaryPath);
      FileClose(lock);
      MQLumeNewsCacheLog(cache,"save_failed_last_good_retained",error==0?NEWS_CACHE_CAPACITY_ERROR:error);
      return false;
   }
   FileClose(lock);
   if(MQLumeCopyNewsCache(records,merged)) cache.dirty=false;
   return !cache.dirty;
}
void MQLumeCacheAcceptedNewsBatch(const bool enabled,const bool session_valid,const MQLumeNewsConfig &c,MQLumeNewsCacheState &cache,MQLumeNewsCachedRecord &records[],MQLumeNewsWindow &windows[],const MQLumeNewsBatchMeta &meta,const MQLumeNewsRawRecord &events[],const long login,const string server,const datetime now)
{
   if(!enabled ||
      !session_valid ||
      login<=0 ||
      !MQLumeNewsCurrencyValid(MQLumeNewsCurrency(c.currency)) ||
      meta.requested_at<=0 ||
      meta.requested_at>now ||
      now-meta.requested_at>180 ||
      meta.from_time<=0 ||
      meta.to_time<=meta.from_time ||
      meta.to_time-meta.from_time>604800 ||
      ArraySize(events)>NEWS_CACHE_MAX_RECORDS) return;
   MQLumeLoadConfirmedNewsCache(enabled,c,cache,records,windows,login,server,now);
   int offset=0;
   bool known=MQLumeNewsCacheOffset(offset);
   MQLumePruneNewsCache(records,now,known,offset);
   for(int i=0;i<ArraySize(events);i++) if(meta.from_time<=events[i].event_time && events[i].event_time<=meta.to_time)
   {
      MQLumeNewsCachedRecord row;
      row.event=events[i];
      row.observed_at=meta.requested_at;
      row.offset_known=known;
      row.offset_seconds=offset;
      if(MQLumeAppendNewsCache(records,row,now)) cache.dirty=true;
      else MQLumeNewsCacheLog(cache,"record_rejected_or_capacity",NEWS_CACHE_CAPACITY_ERROR);
   }
   MQLumeSaveConfirmedNewsCache(enabled,c,cache,records,login,server,now);
}


struct MQLumeCWRequest {
   string session;
   long parent_chart,login;
   uint server_hash;
   string currency;
   ulong sequence;
   datetime requested_at,from_time,to_time;
};
struct MQLumeCWResult {
   MQLumeCWRequest request;
   MQLumeNewsBatchMeta meta;
   datetime fetched_at;
   ulong elapsed_us;
};
// Forex Factory UTC calendar. HTTP runs only in the existing non-trading helper.
struct MQLumeFFEvent { datetime utc; int kind; string title; };
MQLumeFFEvent mqlumeFFEvents[];
datetime mqlumeFFFetchedAt=0;
ulong mqlumeFFNextReadMs=0,mqlumeFFNextFetchMs=0;

bool MQLumeFFEnabled()
{
   return !MQLInfoInteger(MQL_TESTER) && ForexFactoryCalendarEnabled && UseMajorEventControl &&
      (!TradeDuringNFP || !TradeDuringCPI || !TradeDuringFOMC) && MQLumeNewsCurrency(NewsCurrency)=="USD";
}

int MQLumeFFEventKind(const string title)
{
   if(title=="Non-Farm Employment Change" || title=="Nonfarm Payrolls") return MQLUME_NEWS_NFP;
   if(title=="CPI m/m" || title=="CPI y/y") return MQLUME_NEWS_CPI;
   if(title=="FOMC Statement" || title=="Federal Funds Rate") return MQLUME_NEWS_FOMC;
   return 0;
}

void MQLumeFFSkipSpace(const string json,int &pos)
{
   while(pos<StringLen(json))
   {
      ushort c=StringGetCharacter(json,pos);
      if(c!=' ' && c!='\t' && c!='\r' && c!='\n') break;
      pos++;
   }
}

int MQLumeFFHex(const ushort c)
{
   if(c>='0' && c<='9') return c-'0';
   if(c>='a' && c<='f') return c-'a'+10;
   if(c>='A' && c<='F') return c-'A'+10;
   return -1;
}

bool MQLumeFFReadString(const string json,int &pos,string &value)
{
   value="";
   MQLumeFFSkipSpace(json,pos);
   if(pos>=StringLen(json) || StringGetCharacter(json,pos++)!='"') return false;
   while(pos<StringLen(json))
   {
      ushort c=StringGetCharacter(json,pos++);
      if(c=='"') return StringLen(value)<=2048;
      if(c<32) return false;
      if(c=='\\')
      {
         if(pos>=StringLen(json)) return false;
         c=StringGetCharacter(json,pos++);
         if(c=='u')
         {
            if(pos+4>StringLen(json)) return false;
            int code=0;
            for(int i=0;i<4;i++)
            {
               int digit=MQLumeFFHex(StringGetCharacter(json,pos++));
               if(digit<0) return false;
               code=code*16+digit;
            }
            if(code==0) return false;
            c=(ushort)code;
         }
         else if(c=='n') c='\n';
         else if(c=='r') c='\r';
         else if(c=='t') c='\t';
         else if(c=='b') c=8;
         else if(c=='f') c=12;
         else if(c!='"' && c!='\\' && c!='/') return false;
      }
      if(StringLen(value)>=2048) return false;
      value+=ShortToString(c);
   }
   return false;
}

bool MQLumeFFDigits(const string text,const int pos,const int count,int &value)
{
   value=0;
   if(pos<0 || count<1 || pos+count>StringLen(text)) return false;
   for(int i=0;i<count;i++)
   {
      ushort c=StringGetCharacter(text,pos+i);
      if(c<'0' || c>'9') return false;
      value=value*10+c-'0';
   }
   return true;
}

bool MQLumeFFParseUtc(const string text,datetime &utc)
{
   int n=StringLen(text),oh=0,om=0;
   if(n!=20 && n!=25) return false;
   if(StringSubstr(text,4,1)!="-" || StringSubstr(text,7,1)!="-" || StringSubstr(text,10,1)!="T" ||
      StringSubstr(text,13,1)!=":" || StringSubstr(text,16,1)!=":") return false;
   MqlDateTime t,check; ZeroMemory(t);
   if(!MQLumeFFDigits(text,0,4,t.year) || !MQLumeFFDigits(text,5,2,t.mon) || !MQLumeFFDigits(text,8,2,t.day) ||
      !MQLumeFFDigits(text,11,2,t.hour) || !MQLumeFFDigits(text,14,2,t.min) || !MQLumeFFDigits(text,17,2,t.sec) ||
      t.year<2000 || t.mon<1 || t.mon>12 || t.day<1 || t.day>31 || t.hour>23 || t.min>59 || t.sec>59) return false;
   datetime local=StructToTime(t);
   if(!TimeToStruct(local,check) || check.year!=t.year || check.mon!=t.mon || check.day!=t.day ||
      check.hour!=t.hour || check.min!=t.min || check.sec!=t.sec) return false;
   if(n==20) { if(StringSubstr(text,19,1)!="Z") return false; utc=local; return true; }
   string sign=StringSubstr(text,19,1);
   if((sign!="+" && sign!="-") || StringSubstr(text,22,1)!=":" || !MQLumeFFDigits(text,20,2,oh) ||
      !MQLumeFFDigits(text,23,2,om) || oh>14 || om>59 || (oh==14 && om!=0)) return false;
   utc=local-(sign=="+"?1:-1)*(oh*3600+om*60);
   return true;
}

bool MQLumeFFParseCalendar(const string json,const datetime fetched,MQLumeFFEvent &events[])
{
   ArrayResize(events,0);
   int pos=0,total=0; datetime first=0,last=0;
   MQLumeFFSkipSpace(json,pos);
   if(pos>=StringLen(json) || StringGetCharacter(json,pos++)!='[') return false;
   MQLumeFFSkipSpace(json,pos);
   while(pos<StringLen(json) && StringGetCharacter(json,pos)!=']')
   {
      if(StringGetCharacter(json,pos++)!='{') return false;
      string title="",country="",date="",impact=""; bool haveTitle=false,haveCountry=false,haveDate=false,haveImpact=false;
      MQLumeFFSkipSpace(json,pos);
      while(pos<StringLen(json) && StringGetCharacter(json,pos)!='}')
      {
         string key,value;
         if(!MQLumeFFReadString(json,pos,key)) return false;
         MQLumeFFSkipSpace(json,pos);
         if(pos>=StringLen(json) || StringGetCharacter(json,pos++)!=':' || !MQLumeFFReadString(json,pos,value)) return false;
         if(key=="title") { if(haveTitle) return false; title=value; haveTitle=true; }
         else if(key=="country") { if(haveCountry) return false; country=value; haveCountry=true; }
         else if(key=="date") { if(haveDate) return false; date=value; haveDate=true; }
         else if(key=="impact") { if(haveImpact) return false; impact=value; haveImpact=true; }
         MQLumeFFSkipSpace(json,pos);
         if(pos>=StringLen(json)) return false;
         if(StringGetCharacter(json,pos)=='}') break;
         if(StringGetCharacter(json,pos++)!=',') return false;
         MQLumeFFSkipSpace(json,pos);
         if(pos>=StringLen(json) || StringGetCharacter(json,pos)=='}') return false;
      }
      if(pos>=StringLen(json) || StringGetCharacter(json,pos++)!='}' || !haveTitle || !haveCountry || !haveDate || !haveImpact ||
         title=="" || !MQLumeCWValidCurrency(country)) return false;
      datetime utc=0;
      if(!MQLumeFFParseUtc(date,utc)) return false;
      if(total>=512) return false;
      if(total++==0) { first=utc; last=utc; }
      else { first=(datetime)MathMin((long)first,(long)utc); last=(datetime)MathMax((long)last,(long)utc); }
      int kind=MQLumeFFEventKind(title);
      bool duplicate=false;
      for(int existing=0;existing<ArraySize(events);existing++)
         if(events[existing].utc==utc && events[existing].kind==kind) { duplicate=true; break; }
      if(country=="USD" && impact=="High" && kind!=0 && !duplicate)
      {
         int i=ArraySize(events);
         if(i>=512 || ArrayResize(events,i+1)!=i+1) return false;
         events[i].utc=utc; events[i].kind=kind; events[i].title=title;
      }
      MQLumeFFSkipSpace(json,pos);
      if(pos>=StringLen(json)) return false;
      if(StringGetCharacter(json,pos)==']') break;
      if(StringGetCharacter(json,pos++)!=',') return false;
      MQLumeFFSkipSpace(json,pos);
      if(pos>=StringLen(json) || StringGetCharacter(json,pos)==']') return false;
   }
   if(pos>=StringLen(json) || StringGetCharacter(json,pos++)!=']') return false;
   MQLumeFFSkipSpace(json,pos);
   return pos==StringLen(json) && total>0 && last-first<=691200 && fetched>=first-172800 && fetched<=last+172800;
}

// Own namespace keeps the public-data cache independent of other EA editions.
string MQLumeFFCachePath() { return "MQLume_MoonDog_ForexFactory_UTC_v1.bin"; }

bool MQLumeFFReadCache(const int handle,datetime &nextAttempt,datetime &fetched,string &json)
{
   nextAttempt=0; fetched=0; json="";
   if(FileSize(handle)<28 || !FileSeek(handle,0,SEEK_SET)) return false;
   if(FileReadInteger(handle,INT_VALUE)!=0x4d464631) return false;
   nextAttempt=(datetime)FileReadLong(handle); fetched=(datetime)FileReadLong(handle);
   int size=FileReadInteger(handle,INT_VALUE); uint hash=(uint)FileReadInteger(handle,INT_VALUE);
   if(size<0 || size>262144 || FileSize(handle)<(ulong)(28+size)) return false;
   uchar bytes[];
   if(ArrayResize(bytes,size)!=size || (size>0 && FileReadArray(handle,bytes,0,size)!=(uint)size) || MQLumeCWHashBytes(bytes,size)!=hash) return false;
   json=size>0?CharArrayToString(bytes,0,size,CP_UTF8):"";
   return true;
}

bool MQLumeFFWriteCache(const int handle,const datetime nextAttempt,const datetime fetched,const string json)
{
   uchar bytes[]; int count=StringToCharArray(json,bytes,0,WHOLE_ARRAY,CP_UTF8)-1;
   if(count<0 || count>262144 || !FileSeek(handle,0,SEEK_SET)) return false;
   ResetLastError();
   FileWriteInteger(handle,0x4d464631,INT_VALUE); FileWriteLong(handle,(long)nextAttempt); FileWriteLong(handle,(long)fetched);
   FileWriteInteger(handle,count,INT_VALUE); FileWriteInteger(handle,(int)MQLumeCWHashBytes(bytes,count),INT_VALUE);
   bool ok=(count==0 || FileWriteArray(handle,bytes,0,count)==(uint)count);
   FileFlush(handle);
   return ok && GetLastError()==0;
}

void MQLumeFFFetchInWorker()
{
   if(!MQLumeFFEnabled()) return;
   ulong ms=GetTickCount64(); datetime now=TimeGMT();
   if(now<=0 || ms<mqlumeFFNextFetchMs) return;
   mqlumeFFNextFetchMs=ms+300000;
   // Exclusive open spans read, rate-limit decision and write; HTTP never runs on the trading EA thread.
   int handle=FileOpen(MQLumeFFCachePath(),FILE_READ|FILE_WRITE|FILE_BIN|FILE_COMMON);
   if(handle==INVALID_HANDLE) return;
   datetime next=0,fetched=0; string cached=""; MQLumeFFEvent events[];
   bool valid=MQLumeFFReadCache(handle,next,fetched,cached) && fetched>0 && fetched<=now && now-fetched<=10800 &&
      MQLumeFFParseCalendar(cached,fetched,events);
   if((next>now && next<=now+3600) || (valid && now-fetched<3600)) { FileClose(handle); return; }
   char request[],response[]; string responseHeaders;
   ResetLastError();
   int status=WebRequest("GET","https://nfs.faireconomy.media/ff_calendar_thisweek.json","",4000,request,response,responseHeaders);
   int error=GetLastError();
   string downloaded=ArraySize(response)>0 && ArraySize(response)<=262144?CharArrayToString(response,0,ArraySize(response),CP_UTF8):"";
   bool accepted=status==200 && downloaded!="" && MQLumeFFParseCalendar(downloaded,now,events);
   if(accepted) MQLumeFFWriteCache(handle,now+3600,now,downloaded);
   else if(status>=400) MQLumeFFWriteCache(handle,now+900,valid?fetched:0,valid?cached:"");
   FileClose(handle);
   if(!accepted) Print("MQLume Forex Factory calendar unavailable | HTTP=",status," | error=",error);
}

void MQLumeFFReadParent()
{
   if(!MQLumeFFEnabled()) return;
   ulong ms=GetTickCount64(); datetime now=TimeGMT();
   if(now<=0 || ms<mqlumeFFNextReadMs) return;
   mqlumeFFNextReadMs=ms+1000;
   int handle=FileOpen(MQLumeFFCachePath(),FILE_READ|FILE_BIN|FILE_COMMON);
   if(handle==INVALID_HANDLE) return;
   datetime next=0,fetched=0; string json="";
   bool valid=MQLumeFFReadCache(handle,next,fetched,json);
   FileClose(handle);
   if(!valid || fetched<=0 || fetched<mqlumeFFFetchedAt || fetched>now || now-fetched>10800 || fetched==mqlumeFFFetchedAt) return;
   MQLumeFFEvent events[];
   if(!MQLumeFFParseCalendar(json,fetched,events)) return;
   for(int i=0;i<ArraySize(events);i++)
      if(MathAbs((double)(events[i].utc-fetched))>864000) return;
   if(ArrayResize(mqlumeFFEvents,ArraySize(events))!=ArraySize(events)) return;
   for(int i=0;i<ArraySize(events);i++) mqlumeFFEvents[i]=events[i];
   mqlumeFFFetchedAt=fetched;
}

bool MQLumeFFActive(const MQLumeNewsConfig &c,const datetime utc,datetime &event,datetime &until,string &name)
{
   event=0; until=0; name="";
   if(!MQLumeFFEnabled() || mqlumeFFFetchedAt<=0 || mqlumeFFFetchedAt>utc || utc-mqlumeFFFetchedAt>10800) return false;
   for(int i=0;i<ArraySize(mqlumeFFEvents);i++)
   {
      int before=0,after=0;
      if(!MQLumeNewsMajorPolicy(c,mqlumeFFEvents[i].kind,before,after)) continue;
      datetime end=mqlumeFFEvents[i].utc+after*60;
      if(utc>=mqlumeFFEvents[i].utc-before*60 && utc<=end && end>=until)
      { event=mqlumeFFEvents[i].utc; until=end; name=mqlumeFFEvents[i].title; }
   }
   return event>0;
}


struct MQLumeCWWorkerState {
   MQLumeCWRequest identity;
   bool ready,pending,busy;
   ulong last_sequence;
   int last_error;
   MQLumeCWResult result;
   MQLumeNewsRawRecord records[];
};
struct MQLumeCWParentState {
   bool enabled,queued,ready,pending,slow_reported,startup_deadline,started,first_check_complete,health_lost;
   string session,object_name,currency;
   long helper_chart;
   int past_minutes,future_minutes,restarts,bootstrap_attempts,failed_batches;
   ulong started_ms,bootstrap_ms,request_ms,next_poll_ms,next_request_ms,next_notify_ms;
   ulong next_bootstrap_ms,cooldown_until_ms,sequence;
   MQLumeCWRequest outstanding;
};

bool MQLumeCWValidSession(const string session)
{
   int count=StringLen(session);
   if(count<7 || count>63 || StringSubstr(session,0,6)!="MD415_") return false;
   for(int i=0;i<count;i++)
   {
      ushort c=StringGetCharacter(session,i);
      if(c!='_' && !(c>='0' && c<='9') && !(c>='A' && c<='Z') && !(c>='a' && c<='z')) return false;
   }
   return true;
}

bool MQLumeCWValidCurrency(const string currency)
{
   if(StringLen(currency)!=3) return false;
   for(int i=0;i<3;i++) { ushort c=StringGetCharacter(currency,i); if(c<'A' || c>'Z') return false; }
   return true;
}

string MQLumeCWPath(const string session,const string leaf)
{
   return MQLumeCWValidSession(session) ? "MQLumeCalendar415\\"+session+"\\"+leaf : "";
}

bool MQLumeCWValidIdentity(const MQLumeCWRequest &r)
{
   return MQLumeCWValidSession(r.session) && r.parent_chart>0 && r.login>0 && MQLumeCWValidCurrency(r.currency);
}

bool MQLumeCWValidRequest(const MQLumeCWRequest &r)
{
   return MQLumeCWValidIdentity(r) && r.sequence!=0 && r.requested_at>0 && r.from_time>0 &&
          r.to_time>r.from_time && r.to_time-r.from_time<=604800;
}

bool MQLumeCWSameIdentity(const MQLumeCWRequest &a,const MQLumeCWRequest &b)
{
   return a.session==b.session && a.parent_chart==b.parent_chart && a.login==b.login &&
          a.server_hash==b.server_hash && a.currency==b.currency;
}

bool MQLumeCWSameRequest(const MQLumeCWRequest &a,const MQLumeCWRequest &b)
{
   return MQLumeCWSameIdentity(a,b) && a.sequence==b.sequence && a.requested_at==b.requested_at &&
          a.from_time==b.from_time && a.to_time==b.to_time;
}

bool MQLumeCWCurrentAccount(const MQLumeCWRequest &r)
{
   return r.login==AccountInfoInteger(ACCOUNT_LOGIN) && r.server_hash==MQLumeCWHashString(AccountInfoString(ACCOUNT_SERVER));
}

bool MQLumeCWResultCanPersist(const MQLumeCWRequest &r,const datetime now,const int raw_count=0)
{
   return MQLumeCWValidRequest(r) && MQLumeCWCurrentAccount(r) && r.parent_chart==ChartID() &&
          r.requested_at<=now && now-r.requested_at<=180 && raw_count>=0 && raw_count<=512;
}

bool MQLumeCWPutRequest(uchar &bytes[],const MQLumeCWRequest &r)
{
   return MQLumeCWPutString(bytes,r.session,63) && MQLumeCWPutU64(bytes,(ulong)r.parent_chart) &&
          MQLumeCWPutU64(bytes,(ulong)r.login) && MQLumeCWPutU32(bytes,r.server_hash) &&
          MQLumeCWPutString(bytes,r.currency,3) && MQLumeCWPutU64(bytes,r.sequence) &&
          MQLumeCWPutU64(bytes,(ulong)r.requested_at) && MQLumeCWPutU64(bytes,(ulong)r.from_time) &&
          MQLumeCWPutU64(bytes,(ulong)r.to_time);
}

bool MQLumeCWGetRequest(const uchar &bytes[],int &pos,const int end,MQLumeCWRequest &r)
{
   ulong parent,login,requested,from,to;
   if(!MQLumeCWGetString(bytes,pos,end,r.session,63) || !MQLumeCWGetU64(bytes,pos,end,parent) ||
      !MQLumeCWGetU64(bytes,pos,end,login) || !MQLumeCWGetU32(bytes,pos,end,r.server_hash) ||
      !MQLumeCWGetString(bytes,pos,end,r.currency,3) || !MQLumeCWGetU64(bytes,pos,end,r.sequence) ||
      !MQLumeCWGetU64(bytes,pos,end,requested) || !MQLumeCWGetU64(bytes,pos,end,from) ||
      !MQLumeCWGetU64(bytes,pos,end,to)) return false;
   r.parent_chart=(long)parent; r.login=(long)login;
   r.requested_at=(datetime)requested; r.from_time=(datetime)from; r.to_time=(datetime)to;
   return true;
}

bool MQLumeCWWriteRequest(const MQLumeCWRequest &r,const uint kind,const string leaf,int &error)
{
   error=MQLumeCW_ERROR_IDENTITY;
   if(!MQLumeCWValidRequest(r)) return false;
   uchar bytes[];
   error=MQLumeCW_ERROR_SIZE;
   if(!MQLumeCWBeginPacket(bytes,kind) || !MQLumeCWPutRequest(bytes,r) || !MQLumeCWFinishPacket(bytes)) return false;
   return MQLumeCWWritePacket(MQLumeCWPath(r.session,leaf),bytes,error);
}

bool MQLumeCWReadRequest(const string session,const uint kind,const string leaf,MQLumeCWRequest &r,int &error)
{
   uchar bytes[]; int end,pos=16;
   if(!MQLumeCWReadPacket(MQLumeCWPath(session,leaf),kind,bytes,end,error)) return false;
   error=MQLumeCW_ERROR_FORMAT;
   if(!MQLumeCWGetRequest(bytes,pos,end,r) || pos!=end || !MQLumeCWValidRequest(r) || r.session!=session) return false;
   error=0;
   return true;
}

bool MQLumeCWValidRecord(const MQLumeNewsRawRecord &r)
{
   return r.value_id!=0 && r.event_id!=0 && r.event_time>0 && r.importance>=0 && r.importance<=3;
}

bool MQLumeCWWriteResult(const MQLumeCWResult &r,const MQLumeNewsRawRecord &records[],int &error)
{
   uchar bytes[];
   int count=ArraySize(records);
   error=MQLumeCW_ERROR_SIZE;
   if(count>512 || !MQLumeCWBeginPacket(bytes,3) || !MQLumeCWPutRequest(bytes,r.request) ||
      !MQLumeCWPutU32(bytes,(uint)r.meta.complete) || !MQLumeCWPutU32(bytes,(uint)r.meta.truncated) ||
      !MQLumeCWPutU32(bytes,(uint)r.meta.history_error) || !MQLumeCWPutU32(bytes,(uint)r.meta.lookup_error) ||
      !MQLumeCWPutU32(bytes,(uint)r.meta.lookup_failures) || !MQLumeCWPutU64(bytes,(ulong)r.fetched_at) ||
      !MQLumeCWPutU64(bytes,r.elapsed_us) || !MQLumeCWPutU32(bytes,count)) return false;
   for(int i=0;i<count;i++)
      if(!MQLumeCWPutU64(bytes,records[i].value_id) || !MQLumeCWPutU64(bytes,records[i].event_id) ||
         !MQLumeCWPutU64(bytes,(ulong)records[i].event_time) || !MQLumeCWPutU32(bytes,records[i].importance) ||
         !MQLumeCWPutString(bytes,records[i].name,768) || !MQLumeCWPutString(bytes,records[i].event_code,256)) return false;
   return MQLumeCWFinishPacket(bytes) && MQLumeCWWritePacket(MQLumeCWPath(r.request.session,"result.bin"),bytes,error);
}

bool MQLumeCWReadResult(const string session,MQLumeCWResult &r,MQLumeNewsRawRecord &records[],int &error)
{
   uchar bytes[]; int end,pos=16;
   ArrayResize(records,0);
   if(!MQLumeCWReadPacket(MQLumeCWPath(session,"result.bin"),3,bytes,end,error)) return false;
   error=MQLumeCW_ERROR_FORMAT;
   uint complete,truncated,history_error,lookup_error,failures,count;
   ulong fetched;
   if(!MQLumeCWGetRequest(bytes,pos,end,r.request) || !MQLumeCWValidRequest(r.request) || r.request.session!=session ||
      !MQLumeCWGetU32(bytes,pos,end,complete) || !MQLumeCWGetU32(bytes,pos,end,truncated) ||
      !MQLumeCWGetU32(bytes,pos,end,history_error) || !MQLumeCWGetU32(bytes,pos,end,lookup_error) ||
      !MQLumeCWGetU32(bytes,pos,end,failures) || !MQLumeCWGetU64(bytes,pos,end,fetched) ||
      !MQLumeCWGetU64(bytes,pos,end,r.elapsed_us) || !MQLumeCWGetU32(bytes,pos,end,count)) return false;
   if(complete>1 || truncated>1 || count>512 || failures>512 || (long)fetched<=0 ||
      (complete==1 && (truncated!=0 || history_error!=0 || lookup_error!=0 || failures!=0))) return false;
   if(ArrayResize(records,(int)count)!=(int)count) return false;
   for(uint i=0;i<count;i++)
   {
      ulong event_time; uint importance;
      if(!MQLumeCWGetU64(bytes,pos,end,records[i].value_id) || !MQLumeCWGetU64(bytes,pos,end,records[i].event_id) ||
         !MQLumeCWGetU64(bytes,pos,end,event_time) || !MQLumeCWGetU32(bytes,pos,end,importance) ||
         !MQLumeCWGetString(bytes,pos,end,records[i].name,768) || !MQLumeCWGetString(bytes,pos,end,records[i].event_code,256))
      { ArrayResize(records,0); return false; }
      records[i].event_time=(datetime)event_time; records[i].importance=(int)importance;
      if(!MQLumeCWValidRecord(records[i])) { ArrayResize(records,0); return false; }
   }
   if(pos!=end) { ArrayResize(records,0); return false; }
   r.meta.complete=(complete==1); r.meta.truncated=(truncated==1);
   r.meta.history_error=(int)history_error; r.meta.lookup_error=(int)lookup_error; r.meta.lookup_failures=(int)failures;
   r.meta.requested_at=r.request.requested_at; r.meta.from_time=r.request.from_time; r.meta.to_time=r.request.to_time;
   r.fetched_at=(datetime)fetched;
   error=0;
   return true;
}

bool MQLumeCWLeaseValid(const MQLumeCWWorkerState &state)
{
   if(!MQLumeCWValidIdentity(state.identity) || !MQLumeCWCurrentAccount(state.identity)) return false;
   double lease=0;
   if(!GlobalVariableGet(state.identity.session,lease) || !MathIsValidNumber(lease) || lease<0) return false;
   double now=(double)GetTickCount64();
   return lease<=now && now-lease<=120000.0;
}

bool MQLumeCWCheckLease(const MQLumeCWWorkerState &state)
{
   if(MQLumeCWLeaseValid(state)) return true;
   Print("MQLume calendar worker stopped | reason=identity/parent lease invalid");
   ExpertRemove();
   return false;
}

void MQLumeCWReportError(MQLumeCWWorkerState &state,const string operation,const int error)
{
   if(state.last_error==error) return;
   state.last_error=error;
   Print("MQLume calendar worker IPC | operation=",operation," | error=",error);
}

bool MQLumeCWPublishReady(MQLumeCWWorkerState &state)
{
   if(state.ready) return true;
   int error=0;
   if(!MQLumeCWWriteRequest(state.identity,1,"ready.bin",error)) { MQLumeCWReportError(state,"ready",error); return false; }
   state.ready=true; state.last_error=0;
   return true;
}

bool MQLumeCWPublishPending(MQLumeCWWorkerState &state)
{
   if(!MQLumeCWCheckLease(state)) return false;
   if(!state.pending) return true;
   int error=0;
   if(!MQLumeCWWriteResult(state.result,state.records,error)) { MQLumeCWReportError(state,"result",error); return false; }
   state.pending=false; state.last_error=0;
   return true;
}

bool MQLumeCWUtf8Fits(const string value,const int max_bytes)
{
   uchar bytes[];
   int count=StringToCharArray(value,bytes,0,WHOLE_ARRAY,CP_UTF8);
   return count>0 && count-1<=max_bytes;
}

bool MQLumeCWQueryCalendar(MQLumeCWWorkerState &state,const MQLumeCWRequest &request)
{
   state.result.request=request;
   ZeroMemory(state.result.meta);
   state.result.meta.requested_at=request.requested_at;
   state.result.meta.from_time=request.from_time; state.result.meta.to_time=request.to_time;
   state.result.fetched_at=0; state.result.elapsed_us=0;
   ArrayResize(state.records,0);
   ulong started=GetMicrosecondCount();
   MQLumeFFFetchInWorker();
   if(!MQLumeCWCheckLease(state)) return false;
   MQLumeNewsConfig policy;
   ZeroMemory(policy);
   policy.currency=NewsCurrency; policy.official_backup=UseBuiltInMajorNewsBackup;
   policy.major_control=UseMajorEventControl; policy.trade_nfp=TradeDuringNFP;
   policy.trade_cpi=TradeDuringCPI; policy.trade_fomc=TradeDuringFOMC;
   policy.calendar_shield=MoonCalendarShieldEnabled; policy.filter_high=FilterHighImpactNews;
   policy.filter_moderate=FilterModerateImpactNews;
   policy.nfp_before=NFPMinutesBefore; policy.nfp_after=NFPMinutesAfter;
   policy.cpi_before=CPIMinutesBefore; policy.cpi_after=CPIMinutesAfter;
   policy.fomc_before=FOMCMinutesBefore; policy.fomc_after=FOMCMinutesAfter;
   if(!MQLumeNativeCalendarRequired(policy,TimeGMT()))
   {
      state.result.fetched_at=MQLumeCWServerNow();
      state.result.elapsed_us=GetMicrosecondCount()-started;
      state.last_sequence=request.sequence; state.pending=true;
      return MQLumeCWPublishPending(state);
   }
   MqlCalendarValue values[512];
   ZeroMemory(values);
   ResetLastError();
   int count=CalendarValueHistory(values,request.from_time,request.to_time,NULL,request.currency);
   int history_error=GetLastError();
   if(!MQLumeCWCheckLease(state)) return false;
   state.result.meta.history_error=(count<0 && history_error==0) ? MQLumeCW_ERROR_FORMAT : history_error;
   state.result.meta.truncated=(history_error==5400 || count>512);
   state.result.meta.complete=(count>=0 && count<=512 && history_error==0);
   int candidates=count<0 ? (history_error==5400 ? 512 : 0) : MathMin(count,512);
   for(int i=0;i<candidates;i++)
   {
      if(!MQLumeCWCheckLease(state)) return false;
      if(values[i].id==0 || values[i].event_id==0 || values[i].time<=0)
      {
         state.result.meta.complete=false;
         if(!state.result.meta.truncated) state.result.meta.lookup_error=MQLumeCW_ERROR_FORMAT;
         continue;
      }
      MqlCalendarEvent event;
      ZeroMemory(event);
      ResetLastError();
      bool found=CalendarEventById(values[i].event_id,event);
      int lookup_error=GetLastError();
      if(!MQLumeCWCheckLease(state)) return false;
      if(!found || lookup_error!=0 || event.id!=values[i].event_id)
      {
         state.result.meta.complete=false;
         state.result.meta.lookup_failures=1;
         state.result.meta.lookup_error=lookup_error!=0 ? lookup_error : MQLumeCW_ERROR_LOOKUP;
         break;
      }
      if(!MQLumeCWUtf8Fits(event.name,768) || !MQLumeCWUtf8Fits(event.event_code,256))
      {
         state.result.meta.complete=false; state.result.meta.truncated=true;
         state.result.meta.lookup_error=MQLumeCW_ERROR_SIZE;
         break;
      }
      int next=ArraySize(state.records);
      if(ArrayResize(state.records,next+1)!=next+1)
      {
         state.result.meta.complete=false; state.result.meta.truncated=true;
         state.result.meta.lookup_error=4004;
         break;
      }
      state.records[next].value_id=values[i].id; state.records[next].event_id=values[i].event_id;
      state.records[next].event_time=values[i].time; state.records[next].importance=(int)event.importance;
      state.records[next].name=event.name; state.records[next].event_code=event.event_code;
      if(!MQLumeCWValidRecord(state.records[next]))
      {
         ArrayResize(state.records,next);
         state.result.meta.complete=false; state.result.meta.lookup_error=MQLumeCW_ERROR_FORMAT;
         break;
      }
   }
   if(!MQLumeCWCheckLease(state)) return false;
   state.result.fetched_at=TimeTradeServer();
   if(state.result.fetched_at<=0) state.result.fetched_at=request.requested_at;
   state.result.elapsed_us=GetMicrosecondCount()-started;
   state.last_sequence=request.sequence; state.pending=true;
   return MQLumeCWPublishPending(state);
}

bool MQLumeCWInitializeWorker(const string session,MQLumeCWWorkerState &state)
{
   ZeroMemory(state);
   int error=0;
   if(MQLInfoInteger(MQL_TESTER) || !MQLumeCWValidSession(session) ||
      !MQLumeCWReadRequest(session,2,"request.bin",state.identity,error) || !MQLumeCWLeaseValid(state))
   {
      Print("MQLume calendar helper initialization refused | invalid identity/lease | error=",error);
      return false;
   }
   state.last_sequence=state.identity.sequence;
   MQLumeCWPublishReady(state);
   return true;
}

void MQLumeCWWorkerChartEvent(MQLumeCWWorkerState &state,const int id,const string session)
{
   if(id!=CHARTEVENT_CUSTOM+414 || session!=state.identity.session || state.busy) return;
   if(!MQLumeCWCheckLease(state)) return;
   state.busy=true;
   if(MQLumeCWPublishReady(state) && MQLumeCWPublishPending(state))
   {
      MQLumeCWRequest request; int error=0;
      if(!MQLumeCWReadRequest(state.identity.session,2,"request.bin",request,error)) MQLumeCWReportError(state,"request",error);
      else if(!MQLumeCWSameIdentity(request,state.identity)) MQLumeCWReportError(state,"request",MQLumeCW_ERROR_IDENTITY);
      else if(request.sequence>state.last_sequence && MQLumeCWCheckLease(state)) MQLumeCWQueryCalendar(state,request);
   }
   state.busy=false;
}

bool MQLumeCWPrepareTemplate(const string session)
{
   string folder="MQLumeCalendar415\\"+session;
   FolderCreate("MQLumeCalendar415"); FolderCreate(folder);
   string seed=folder+"\\seed.tpl";
   if(!ChartSaveTemplate(0,"\\Files\\"+seed)) return false;
   int handle=FileOpen(seed,FILE_READ|FILE_TXT|FILE_ANSI);
   if(handle==INVALID_HANDLE) return false;
   bool ok=FileSize(handle)<=1048576;
   string text=""; int lines=0;
   while(ok && !FileIsEnding(handle))
   {
      if(++lines>16384 || StringLen(text)>1048576) { ok=false; break; }
      ulong before=FileTell(handle);
      ResetLastError();
      string line=FileReadString(handle);
      if(GetLastError()!=0 || (!FileIsEnding(handle) && FileTell(handle)<=before)) { ok=false; break; }
      text+=line+"\n";
   }
   FileClose(handle);
   if(!ok) return false;
   FileDelete(seed);
   StringReplace(text,"\r","");
   int expert_start=StringFind(text,"<expert>\n"),expert_end=StringFind(text,"</expert>",expert_start);
   int indicator_start=StringFind(text,"<indicator>\nname=Main\n");
   int indicator_end=StringFind(text,"</indicator>",indicator_start);
   if(expert_start<0 || expert_end<expert_start || indicator_start<0 || indicator_end<indicator_start) return false;
   string expert=StringSubstr(text,expert_start,expert_end-expert_start+9);
   if(StringReplace(expert,"\nCalendarWorkerSession=\n","\nCalendarWorkerSession="+session+"\n")!=1) return false;
   string header=StringSubstr(text,0,expert_start);
   int windows=StringFind(header,"windows_total="),windows_end=StringFind(header,"\n",windows);
   if(windows<0 || windows_end<windows) return false;
   header=StringSubstr(header,0,windows)+"windows_total=1"+StringSubstr(header,windows_end);
   string output=header+expert+"\n<window>\nheight=100.000000\nobjects=0\n"+
                 StringSubstr(text,indicator_start,indicator_end-indicator_start+12)+"\n</window>\n</chart>\n";
   StringReplace(output,"\n","\r\n");
   handle=FileOpen(folder+"\\worker.tpl",FILE_WRITE|FILE_TXT|FILE_UNICODE);
   if(handle==INVALID_HANDLE) return false;
   uint written=FileWriteString(handle,output);
   FileClose(handle);
   return written==(uint)(StringLen(output)*2);
}

void MQLumeCWDisposeTransport(MQLumeCWParentState &state)
{
   if(state.session!="")
   {
      GlobalVariableDel(state.session);
      if(state.object_name!="") ObjectDelete(0,state.object_name);
      string leaves[]={"request.bin","result.bin","ready.bin","worker.tpl","seed.tpl"};
      for(int i=0;i<ArraySize(leaves);i++) FileDelete(MQLumeCWPath(state.session,leaves[i]));
      FolderDelete("MQLumeCalendar415\\"+state.session);
   }
   state.queued=false;
}

void MQLumeCWClearTransportState(MQLumeCWParentState &state)
{
   state.session=""; state.object_name=""; state.helper_chart=0;
   state.queued=false; state.ready=false; state.pending=false;
}

datetime MQLumeCWServerNow()
{
   datetime now=TimeTradeServer();
   return now>0 ? now : TimeCurrent();
}

void MQLumeCWBuildRequest(MQLumeCWParentState &state,const datetime now,MQLumeCWRequest &request)
{
   request.session=state.session; request.parent_chart=ChartID(); request.login=AccountInfoInteger(ACCOUNT_LOGIN);
   request.server_hash=MQLumeCWHashString(AccountInfoString(ACCOUNT_SERVER)); request.currency=state.currency;
   request.sequence=++state.sequence; request.requested_at=now;
   request.from_time=now-state.past_minutes*60; request.to_time=now+86400+state.future_minutes*60;
}

bool MQLumeCWBootstrap(MQLumeCWParentState &state)
{
   if(!state.enabled || MQLInfoInteger(MQL_TESTER)) return false;
   ulong now=GetTickCount64();
   if(!state.started) { state.started=true; state.started_ms=now; }
   state.bootstrap_ms=now;
   state.bootstrap_attempts++;
   state.next_bootstrap_ms=now+(state.bootstrap_attempts>=3 ? 300000 : 60000);
   if(!MQLumeCWValidCurrency(state.currency)) return false;
   state.session="MD415_"+(string)ChartID()+"_"+(string)now+"_"+(string)(GetMicrosecondCount()%100000);
   if(!MQLumeCWValidSession(state.session) || !MQLumeCWPrepareTemplate(state.session)) return false;
   if(!GlobalVariableTemp(state.session) || GlobalVariableSet(state.session,(double)now)==0) return false;
   datetime server_now=MQLumeCWServerNow();
   if(server_now<=0) return false;
   state.sequence=0;
   MQLumeCWRequest bootstrap_request;
   MQLumeCWBuildRequest(state,server_now,bootstrap_request);
   int error=0;
   if(!MQLumeCWWriteRequest(bootstrap_request,2,"request.bin",error)) return false;
   state.object_name="MQLumeCalendar_"+state.session;
   if(!ObjectCreate(0,state.object_name,OBJ_CHART,0,0,0)) return false;
   ObjectSetString(0,state.object_name,OBJPROP_SYMBOL,_Symbol);
   ObjectSetInteger(0,state.object_name,OBJPROP_PERIOD,PERIOD_M15);
   ObjectSetInteger(0,state.object_name,OBJPROP_XDISTANCE,-1000);
   ObjectSetInteger(0,state.object_name,OBJPROP_XSIZE,1);
   ObjectSetInteger(0,state.object_name,OBJPROP_YSIZE,1);
   ObjectSetInteger(0,state.object_name,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,state.object_name,OBJPROP_HIDDEN,true);
   ObjectSetInteger(0,state.object_name,OBJPROP_ZORDER,0);
   state.helper_chart=ObjectGetInteger(0,state.object_name,OBJPROP_CHART_ID);
   if(state.helper_chart<=0 || state.helper_chart==ChartID()) return false;
   state.queued=ChartApplyTemplate(state.helper_chart,"\\Files\\"+MQLumeCWPath(state.session,"worker.tpl"));
   Print("MQLume calendar async startup | helper_queued=",state.queued,
         " | initial_grace_ms=10000 | helper_can_trade=false | awaiting_handshake=true");
   return state.queued;
}

void MQLumeCWConfigureParent(MQLumeCWParentState &state,const bool enabled,const string currency,const int past_minutes,const int future_minutes)
{
   ZeroMemory(state);
   state.enabled=enabled; state.currency=currency; state.past_minutes=past_minutes; state.future_minutes=future_minutes;
}

void MQLumeCWRestart(MQLumeCWParentState &state,const string reason)
{
   ulong now=GetTickCount64();
   if(state.restarts>=3)
   {
      Print("MQLume calendar worker restart budget exhausted | reason=",reason," | cooldown_seconds=300");
      MQLumeCWDisposeTransport(state); MQLumeCWClearTransportState(state);
      state.cooldown_until_ms=now+300000;
      return;
   }
   state.restarts++;
   Print("MQLume calendar worker restart | reason=",reason," | attempt=",state.restarts," / 3");
   MQLumeCWDisposeTransport(state); MQLumeCWClearTransportState(state);
   MQLumeCWBootstrap(state);
}

void MQLumeCWNotify(const MQLumeCWParentState &state)
{
   EventChartCustom(state.helper_chart,414,0,0,state.session);
}

void MQLumeCWAcknowledgeResult(MQLumeCWParentState &state,const bool healthy)
{
   state.failed_batches=healthy ? 0 : MathMin(state.failed_batches+1,4);
   ulong delay=60000;
   if(state.failed_batches>1) delay=(ulong)(MathPow(2,state.failed_batches-1)*60000);
   state.next_request_ms=GetTickCount64()+delay;
}

bool MQLumeCWParentPoll(MQLumeCWParentState &state,MQLumeCWResult &result,MQLumeNewsRawRecord &records[])
{
   if(!state.enabled || MQLInfoInteger(MQL_TESTER)) return false;
   ulong now=GetTickCount64();
   if(!state.first_check_complete && state.started && now-state.started_ms>=10000)
   {
      state.startup_deadline=true; state.first_check_complete=true; state.health_lost=true;
   }
   if(now<state.next_poll_ms) return false;
   state.next_poll_ms=now+1000;
   if(!state.queued)
   {
      if(state.cooldown_until_ms!=0)
      {
         if(now<state.cooldown_until_ms) return false;
         state.cooldown_until_ms=0; state.restarts=0; state.bootstrap_attempts=0; state.next_bootstrap_ms=now;
      }
      else if(now<state.next_bootstrap_ms) return false;
      if(state.bootstrap_attempts>=3) state.bootstrap_attempts=0;
      MQLumeCWDisposeTransport(state); MQLumeCWClearTransportState(state); MQLumeCWBootstrap(state);
      return false;
   }
   GlobalVariableSet(state.session,(double)now);
   int error=0;
   if(!state.ready)
   {
      MQLumeCWRequest ready;
      bool valid=MQLumeCWReadRequest(state.session,1,"ready.bin",ready,error) && MQLumeCWCurrentAccount(ready) &&
                 ready.parent_chart==ChartID() && ready.currency==state.currency;
      if(!valid)
      {
         if(now>=state.next_notify_ms) { MQLumeCWNotify(state); state.next_notify_ms=now+5000; }
         if(state.bootstrap_ms!=0 && now-state.bootstrap_ms>=30000) MQLumeCWRestart(state,"READY_HANDSHAKE_TIMEOUT");
         return false;
      }
      state.ready=true;
      Print("MQLume calendar async worker ready | independent_thread=true | helper_can_trade=false");
   }
   if(!state.pending)
   {
      datetime server_now=MQLumeCWServerNow();
      if(now<state.next_request_ms || server_now<=0) return false;
      MQLumeCWBuildRequest(state,server_now,state.outstanding);
      if(!MQLumeCWWriteRequest(state.outstanding,2,"request.bin",error))
      {
         state.next_request_ms=now+60000; state.health_lost=true;
         Print("MQLume calendar transport unavailable | request_write_error=",error);
         return false;
      }
      state.slow_reported=false; state.pending=true; state.request_ms=now;
      MQLumeCWNotify(state); state.next_notify_ms=now+60000;
      return false;
   }
   if(MQLumeCWReadResult(state.session,result,records,error) && MQLumeCWSameRequest(result.request,state.outstanding) &&
      MQLumeCWCurrentAccount(result.request) && result.request.parent_chart==ChartID() && result.request.currency==state.currency)
   {
      state.pending=false; state.first_check_complete=true; state.health_lost=false;
      return true;
   }
   if(!state.slow_reported && now-state.request_ms>=10000)
   {
      state.slow_reported=true; state.health_lost=true;
      Print("MQLume calendar worker slow | elapsed_ms=",now-state.request_ms," | protection_continues=true");
   }
   if(state.request_ms!=0 && now-state.request_ms>=90000) MQLumeCWRestart(state,"CALENDAR_REQUEST_TIMEOUT");
   else if(now>=state.next_notify_ms) { MQLumeCWNotify(state); state.next_notify_ms=now+60000; }
   return false;
}


struct MQLumeLotScalingConfig
{
   bool enabled,useEquity,onlyUp,persist;
   double baseBalance,balanceStep,lotStep,maxLot;
   string stateId;
};

struct MQLumeConfiguration
{
   bool tester,optimization,goldSymbol,testerNonGoldMode,testerDailyOrHigher;
   bool strategyEnvironmentAllowed,fastBacktest,nettingAccount,newEntriesAllowed;
   bool timerEnabled,localLearningEnabled;
   int moduleCount;
   MQLumeQuickSetup quickSetup;
   int aiMode,sizingMode,effectiveSizingMode;
   bool enabled[9];
   MQLumeStrategyConfig strategies[9];
   long currentBase;
   int previousBase,legacyBase;
   long qualityProbeMagic;
   double point,pipSize;
   int digits;
   double hardEntrySpreadPoints,primaryThreshold,consensusThreshold,primaryPenalty;
   bool adaptiveSizing;
   double adaptiveSizeThreshold,adaptiveBaseMultiplier,adaptiveBoostMultiplier;
   double fixedLot,customRiskPercent,maximumRiskLot;
   int maxSameDirectionPositions;
   bool lockEnabled,adaptiveLock,spikeShield,persistVirtual;
   int protectionMode;
   bool customBreakEvenTrailing;
   double breakEvenStart,breakEvenLock,trailingStart,trailingDistance,trailingStep;
   bool tradingHours,deleteOutsideHours;
   int startHour,startMinute,endHour,endMinute;
   bool wideSpreadProtection,deletePendingBeforeNews;
   double wideSpreadMaxPoints;
   MQLumeWeekendConfig weekend;
   MQLumeNormalDailyConfig normalDaily;
   MQLumePropConfig prop;
   MQLumeNewsConfig news;
   MQLumeLotScalingConfig lotScaling;
   string normalDailyId,challengeId,orderComment,calendarWorkerSession;
   bool appendModuleToComment,blankOrderComment;
};

bool MQLumeConfigurationError(string &error,const string message)
{
   error="MQLume parameter error: "+message;
   return false;
}

bool MQLumeIntegerInRange(const int value,const int minimum,const int maximum)
{
   return value>=minimum && value<=maximum;
}

// Symbol classification uses these four literal substrings.
bool MQLumeIsGoldSymbol(const string symbol)
{
   return StringFind(symbol,"XAU")>=0 || StringFind(symbol,"xau")>=0 ||
          StringFind(symbol,"GOLD")>=0 || StringFind(symbol,"gold")>=0;
}

bool MQLumeValidateMagicConfiguration(const long currentBase,const int previousBase,
                                 const int legacyBase,const MQLumeQuickSetup quickSetup,
                                 const bool &enabled[],string &error)
{
   if(currentBase<1 || previousBase<0 || legacyBase<0)
      return MQLumeConfigurationError(error,"current magic base must be positive and previous bases cannot be negative");
   long current[9],previous[5];
   for(int i=0;i<9;i++)
      current[i]=(i<5 || MQLumeStrategyEnabled(i,quickSetup,enabled)) ? currentBase+i+1 : 0;
   for(int i=0;i<5;i++) previous[i]=previousBase>0 ? (long)previousBase+i+1 : 0;
   const long probe=currentBase+7777;
   for(int i=0;i<5;i++)
      if(previous[i]==probe)
         return MQLumeConfigurationError(error,"a configured module magic collides with the internal quality-probe identity");
   for(int i=0;i<9;i++)
      for(int j=0;j<5;j++)
         if(current[i]>0 && previous[j]>0 && current[i]==previous[j])
            return MQLumeConfigurationError(error,"current magic range collides with PreviousMoonTradeIdentityBase");
   if(legacyBase>0)
   {
      const int offsets[5]={12,9,14,15,13};
      for(int k=0;k<5;k++)
      {
         const long oldMagic=(long)legacyBase+offsets[k];
         if(oldMagic==probe)
            return MQLumeConfigurationError(error,"older-format magic collides with the internal quality-probe identity");
         for(int i=0;i<9;i++)
         {
            if(current[i]==oldMagic)
               return MQLumeConfigurationError(error,"current magic range collides with a saved strategy identity");
            if(i<5 && previous[i]==oldMagic)
               return MQLumeConfigurationError(error,"previous Magic Number range overlaps a saved strategy identity");
         }
      }
   }
   return true;
}

bool MQLumeValidateInputConfiguration(string &error)
{
   error="";
   if(!MQLumeIntegerInRange((int)MoonQuickSetup,0,7))
      return MQLumeConfigurationError(error,"choose SET 1 through SET 7 or Advanced Custom");
   if((int)LiquidityPoolMode<0 || (int)LiquidityPoolMode>3 || !MathIsValidNumber(LiquidityPoolTolerancePips) ||
      LiquidityPoolTolerancePips<=0.0 || LiquidityPoolTolerancePips>50.0 || !MathIsValidNumber(LiquidityPoolRejectionWickPips) ||
      LiquidityPoolRejectionWickPips<0.0 || LiquidityPoolRejectionWickPips>50.0 || LiquidityPoolMinimumScore<0 || LiquidityPoolMinimumScore>100)
      return MQLumeConfigurationError(error,"check liquidity-pool mode, tolerance, wick and score");
   if((EntryQualityFilterEnabled || MoonQuickSetup==MQLumeSetup_SelectiveFive || MoonQuickSetup==MQLumeSetup_SelectiveNine) &&
      AiTradingMode!=MQLumeAi_Conservative)
      return MQLumeConfigurationError(error,"selective entry quality requires the Conservative AI mode");
   if(LevelRearmTolerancePips<0.0 || LevelRearmTolerancePips>100.0)
      return MQLumeConfigurationError(error,"LevelRearmTolerancePips must be between 0 and 100");
   if(StructuralRoomTargetPips<=0.0 || StructuralRoomTargetPips>1000.0)
      return MQLumeConfigurationError(error,"StructuralRoomTargetPips must be above 0 and at most 1000");
   if(!MQLumeValidateModuleSizing(error)) return false;
   if(!MQLumeIntegerInRange((int)MoonLockProfile,0,3))
      return MQLumeConfigurationError(error,"choose a valid MoonLock profile");
   if(WideSpreadMaxPoints<=0 || !MathIsValidNumber(WideSpreadMaxPoints))
      return MQLumeConfigurationError(error,"spread limit must be finite and positive");
   if(MoonStopLossPips<=0 || !MathIsValidNumber(MoonStopLossPips) || !MathIsValidNumber(MoonStopLossPips*10.0))
      return MQLumeConfigurationError(error,"Initial Stop Loss must be a finite positive number of gold pips");
   if(UseCustomBreakEvenTrailing &&
      (!(CustomBreakEvenStartPips>0) || !MathIsValidNumber(CustomBreakEvenStartPips) ||
       !(CustomBreakEvenLockPips>=0 && CustomBreakEvenLockPips<=CustomBreakEvenStartPips) ||
       !MathIsValidNumber(CustomBreakEvenLockPips) ||
       !(CustomTrailingStartPips>=CustomBreakEvenStartPips) || !MathIsValidNumber(CustomTrailingStartPips) ||
       !(CustomTrailingDistancePips>0) || !MathIsValidNumber(CustomTrailingDistancePips) ||
       !(CustomTrailingStepPips>0) || !MathIsValidNumber(CustomTrailingStepPips)))
      return MQLumeConfigurationError(error,"custom break-even and trailing parameters are invalid");
   if(!MQLumeIntegerInRange(TradingStartHour,0,23) || !MQLumeIntegerInRange(TradingEndHour,0,23) ||
      !MQLumeIntegerInRange(TradingStartMinute,0,59) || !MQLumeIntegerInRange(TradingEndMinute,0,59))
      return MQLumeConfigurationError(error,"trading hours must use 00:00 through 23:59 server time");
   if(!MQLumeIntegerInRange(WeekendTesterUtcOffsetMinutes,-840,840) ||
      !MQLumeIntegerInRange(WeekendReopenDelayMinutes,0,1440) ||
      !MQLumeIntegerInRange(WeekendFallbackMondayHour,0,23) ||
      !MQLumeIntegerInRange(WeekendFridayUtcHour,0,23) || !MQLumeIntegerInRange(WeekendCustomMondayHour,0,23) ||
      !MQLumeIntegerInRange(WeekendFridayUtcMinute,0,59) || !MQLumeIntegerInRange(WeekendCustomMondayMinute,0,59))
      return MQLumeConfigurationError(error,"weekend schedule parameters are invalid");
   if(LotScalingEnabled &&
      (!MathIsValidNumber(LotScalingBaseBalance) || LotScalingBaseBalance<0.0 ||
       !MathIsValidNumber(LotScalingBalanceStep) || LotScalingBalanceStep<=0.0 ||
       !MathIsValidNumber(LotScalingLotStep) || LotScalingLotStep<=0.0 ||
       !MathIsValidNumber(LotScalingMaxLot) || LotScalingMaxLot<0.0 ||
       !MathIsValidNumber(LotScalingPendingSafeDistancePips) ||
       LotScalingPendingSafeDistancePips<0.0 || LotScalingPendingSafeDistancePips>1000.0))
      return MQLumeConfigurationError(error,"lot growth requires a non-negative base/max lot, positive balance/lot steps and a valid pending safe distance");
   if(LotScalingEnabled && LotScalingPersistState && StringLen(LotScalingStateId)==0)
      return MQLumeConfigurationError(error,"LotScalingStateId cannot be empty when persistence is enabled");
   bool enabled[9];
   enabled[0]=MoonNova; enabled[1]=MoonApex; enabled[2]=MoonZenith; enabled[3]=MoonPulse;
   enabled[4]=MoonEclipse;
   enabled[5]=MoonOrbitEntries && (MoonQuickSetup!=MQLumeSetup_Advanced || MoonAddOnA);
   enabled[6]=MoonHaloEntries && (MoonQuickSetup!=MQLumeSetup_Advanced || MoonAddOnB);
   enabled[7]=MoonTitanEntries && (MoonQuickSetup!=MQLumeSetup_Advanced || MoonAddOnC);
   enabled[8]=MoonCometEntries && (MoonQuickSetup!=MQLumeSetup_Advanced || MoonAddOnD);
   if(!MQLumeValidateMagicConfiguration(MoonTradeIdentity,PreviousMoonTradeIdentityBase,
                                   PreviousMoonDogTradeIdentity,MoonQuickSetup,enabled,error)) return false;
   if(!MQLumeIntegerInRange(NFPMinutesBefore,0,1440) || !MQLumeIntegerInRange(NFPMinutesAfter,0,1440) ||
      !MQLumeIntegerInRange(CPIMinutesBefore,0,1440) || !MQLumeIntegerInRange(CPIMinutesAfter,0,1440) ||
      !MQLumeIntegerInRange(FOMCMinutesBefore,0,1440) || !MQLumeIntegerInRange(FOMCMinutesAfter,0,1440) ||
      !MQLumeIntegerInRange(NewsMinutesBefore,0,1440) || !MQLumeIntegerInRange(NewsMinutesAfter,0,1440))
      return MQLumeConfigurationError(error,"news windows must be 0 through 1440 minutes");
   if(MoonLockStartPer001<0 || MoonLockPercent<=0 || MoonLockPercent>100)
      return MQLumeConfigurationError(error,"MoonLock start cannot be negative and protected percentage must be greater than 0 and no more than 100");
   if(!MQLumeIntegerInRange((int)MoonProtectionMode,0,2))
      return MQLumeConfigurationError(error,"choose a valid protection mode");
   if(!MQLumeIntegerInRange((int)MoonSizing,0,5))
      return MQLumeConfigurationError(error,"choose a valid sizing mode");
   if(MoonSizing==MQLumeSizing_Custom && !(MoonCustomRiskPercent>0 && MoonCustomRiskPercent<=100))
      return MQLumeConfigurationError(error,"custom risk must be greater than zero and no more than 100 percent");
   if(MaximumRiskLot<0) return MQLumeConfigurationError(error,"maximum risk lot cannot be negative");
   if(!MQLumeIntegerInRange((int)AiTradingMode,0,2)) return MQLumeConfigurationError(error,"choose a valid AI mode");
   if(!MQLumeIntegerInRange((int)AdaptivePositionSize,0,1)) return MQLumeConfigurationError(error,"choose a valid adaptive sizing mode");
   if(MoonFixedLot<=0) return MQLumeConfigurationError(error,"fixed lot must be greater than zero");
   if(MoonApexTargetPips<=0 || MoonApexTargetPips>1000 || MoonCoreTargetPips<=0 || MoonCoreTargetPips>1000)
      return MQLumeConfigurationError(error,"target pips must be greater than zero and no more than 1000");
   if(PropFirmActive)
   {
      if(StringLen(PropFirmChallengeId)==0) return MQLumeConfigurationError(error,"PropFirmChallengeId cannot be empty");
      if(!(PropFirmStartingBalance>=0)) return MQLumeConfigurationError(error,"PropFirmStartingBalance cannot be negative");
      if(!(PropFirmProfitTargetPercent>=0 && (PropFirmProfitTargetPercent>0 || !PropFirmStopAtProfitTarget)))
         return MQLumeConfigurationError(error,"an active profit target must be greater than zero");
      if(!(PropFirmMaxDailyLossPercent>0 && PropFirmMaxDailyLossPercent<100 &&
           PropFirmMaxTotalDrawdownPercent>0 && PropFirmMaxTotalDrawdownPercent<100))
         return MQLumeConfigurationError(error,"prop-firm loss limits must be greater than 0 and below 100 percent");
      if(!(PropFirmSafetyBufferPercent>=0 && PropFirmSafetyBufferPercent<PropFirmMaxDailyLossPercent &&
           PropFirmSafetyBufferPercent<PropFirmMaxTotalDrawdownPercent))
         return MQLumeConfigurationError(error,"safety buffer must be non-negative and below both loss limits");
      if(!MQLumeIntegerInRange(PropFirmDailyResetHour,0,23) || !MQLumeIntegerInRange(PropFirmDailyResetMinute,0,59))
         return MQLumeConfigurationError(error,"prop-firm reset must use 00:00 through 23:59 server time");
      if(!MQLumeIntegerInRange(PropFirmMaximumExposureSlots,0,60))
         return MQLumeConfigurationError(error,"PropFirmMaximumExposureSlots must be 0 through 60");
   }
   else if(NormalDailyLimitEnabled)
   {
      if(!(NormalMaxDailyLossPercent>0 && NormalMaxDailyLossPercent<100))
         return MQLumeConfigurationError(error,"normal daily loss limit must be greater than 0 and below 100 percent");
      if(StringLen(NormalDailyProtectionId)==0) return MQLumeConfigurationError(error,"NormalDailyProtectionId cannot be empty");
   }
   if(!MQLumeIntegerInRange(LaunchSplashSeconds,1,15)) return MQLumeConfigurationError(error,"LaunchSplashSeconds must be 1 through 15");
   if(!MQLumeIntegerInRange(ExecutionMinimumTrades,5,10000)) return MQLumeConfigurationError(error,"ExecutionMinimumTrades must be between 5 and 10000");
   if(ExecutionExcellentMax<0 || ExecutionGoodMax<ExecutionExcellentMax || ExecutionNormalMax<ExecutionGoodMax ||
      ExecutionPoorMax<ExecutionNormalMax || ExecutionPoorMax>10)
      return MQLumeConfigurationError(error,"execution thresholds must be ordered EXCELLENT <= GOOD <= NORMAL <= POOR and remain between 0.00 and 10.00");
   return true;
}

// Build effective settings from inputs and the current account and symbol.
// MQLume | https://mqlume.com
// Account and runtime configuration
bool MQLumeBuildConfiguration(const bool tester,const bool goldSymbol,const long marginMode,
                          const double point,const int digits,MQLumeConfiguration &c,string &error,
                          const ENUM_TIMEFRAMES chartTimeframe=PERIOD_CURRENT,const bool optimization=false)
{
   ZeroMemory(c);
   if(!MQLumeValidateInputConfiguration(error)) return false;
   c.tester=tester; c.optimization=optimization; c.goldSymbol=goldSymbol;
   c.testerNonGoldMode=tester && !goldSymbol;
   c.testerDailyOrHigher=tester && (int)chartTimeframe>=(int)PERIOD_D1;
   c.strategyEnvironmentAllowed=tester || goldSymbol;
   c.fastBacktest=FastBacktest && tester;
   c.nettingAccount=marginMode!=(long)ACCOUNT_MARGIN_MODE_RETAIL_HEDGING;
   c.newEntriesAllowed=!c.nettingAccount || AllowNettingAccount;
   c.timerEnabled=!c.testerNonGoldMode && !c.testerDailyOrHigher && (!tester || !c.fastBacktest);
   c.localLearningEnabled=!tester && !optimization && LocalLearningLogEnabled;
   c.moduleCount=c.testerNonGoldMode ? 1 : 9;
   c.quickSetup=MoonQuickSetup; c.aiMode=(int)AiTradingMode;
   c.sizingMode=(int)MoonSizing;
   c.effectiveSizingMode=c.sizingMode==MQLumeSizing_Auto ? (tester ? MQLumeSizing_Risk2 : MQLumeSizing_Fixed) : c.sizingMode;
   c.enabled[0]=MoonNova; c.enabled[1]=MoonApex; c.enabled[2]=MoonZenith; c.enabled[3]=MoonPulse;
   c.enabled[4]=MoonEclipse;
   c.enabled[5]=MoonOrbitEntries && (MoonQuickSetup!=MQLumeSetup_Advanced || MoonAddOnA);
   c.enabled[6]=MoonHaloEntries && (MoonQuickSetup!=MQLumeSetup_Advanced || MoonAddOnB);
   c.enabled[7]=MoonTitanEntries && (MoonQuickSetup!=MQLumeSetup_Advanced || MoonAddOnC);
   c.enabled[8]=MoonCometEntries && (MoonQuickSetup!=MQLumeSetup_Advanced || MoonAddOnD);
   c.currentBase=MoonTradeIdentity; c.previousBase=PreviousMoonTradeIdentityBase; c.legacyBase=PreviousMoonDogTradeIdentity;
   c.qualityProbeMagic=c.currentBase+7777;
   c.point=point; c.digits=digits; c.pipSize=point*((digits==3 || digits==5) ? 10.0 : 1.0);
   c.hardEntrySpreadPoints=200.0;
   c.primaryThreshold=0.53; c.consensusThreshold=0.53; c.primaryPenalty=0.25;
   c.adaptiveSizing=AdaptivePositionSize==MQLumeAdaptive_Boost;
   c.adaptiveSizeThreshold=0.577811425; c.adaptiveBaseMultiplier=1.0; c.adaptiveBoostMultiplier=1.5;
   c.fixedLot=MoonFixedLot; c.customRiskPercent=MoonCustomRiskPercent; c.maximumRiskLot=MaximumRiskLot;
   c.maxSameDirectionPositions=MaxSameDirectionPositions;
   c.lockEnabled=MoonLockEnabled; c.adaptiveLock=(int)MoonLockProfile>1; c.spikeShield=((int)MoonLockProfile&1)!=0;
   c.persistVirtual=PersistVirtualTrailing; c.protectionMode=(int)MoonProtectionMode;
   c.customBreakEvenTrailing=UseCustomBreakEvenTrailing;
   c.breakEvenStart=CustomBreakEvenStartPips*10.0; c.breakEvenLock=CustomBreakEvenLockPips*10.0;
   c.trailingStart=CustomTrailingStartPips*10.0; c.trailingDistance=CustomTrailingDistancePips*10.0;
   c.trailingStep=CustomTrailingStepPips*10.0;
   for(int i=0;i<9;i++)
      if(!MQLumeLoadStrategyConfig(i,c.quickSetup,UsePerModuleTunedExits,MoonStopLossPips,MoonApexTargetPips,
                              MoonCoreTargetPips,MoonLockStartPer001,MoonLockPercent,
                              c.primaryThreshold,c.consensusThreshold,c.strategies[i]))
         return MQLumeConfigurationError(error,"strategy configuration could not be initialized");
   c.tradingHours=UseTradingHours; c.deleteOutsideHours=DeletePendingOutsideHours;
   c.startHour=TradingStartHour; c.startMinute=TradingStartMinute; c.endHour=TradingEndHour; c.endMinute=TradingEndMinute;
   c.wideSpreadProtection=WideSpreadProtectionEnabled; c.wideSpreadMaxPoints=WideSpreadMaxPoints;
   c.deletePendingBeforeNews=DeletePendingBeforeNews;
   c.weekend.enabled=WeekendShieldEnabled; c.weekend.mode=(int)WeekendScheduleMode;
   c.weekend.reopen_minutes=WeekendReopenDelayMinutes;
   c.weekend.tester_utc_offset_minutes=WeekendTesterUtcOffsetMinutes;
   c.weekend.fallback_monday_hour=WeekendFallbackMondayHour;
   c.weekend.friday_hour=WeekendFridayUtcHour; c.weekend.friday_minute=WeekendFridayUtcMinute;
   c.weekend.monday_hour=WeekendCustomMondayHour; c.weekend.monday_minute=WeekendCustomMondayMinute;
   c.normalDaily.enabled=NormalDailyLimitEnabled; c.normalDaily.prop_active=PropFirmActive;
   c.normalDaily.loss_percent=NormalMaxDailyLossPercent;
   c.normalDaily.close_positions=NormalDailyClosePositions; c.normalDaily.delete_pending=NormalDailyDeletePendings;
   c.normalDailyId=NormalDailyProtectionId;
   c.prop.enabled=PropFirmActive; c.challengeId=PropFirmChallengeId;
   c.prop.starting_balance=PropFirmStartingBalance; c.prop.target_percent=PropFirmProfitTargetPercent;
   c.prop.daily_loss_percent=PropFirmMaxDailyLossPercent; c.prop.total_loss_percent=PropFirmMaxTotalDrawdownPercent;
   c.prop.safety_percent=PropFirmSafetyBufferPercent; c.prop.stop_at_target=PropFirmStopAtProfitTarget;
   c.prop.delete_pending=PropFirmDeletePendingsWhenBlocked; c.prop.close_at_limit=PropFirmClosePositionsOnLimit;
   c.prop.close_at_target=PropFirmClosePositionsAtTarget; c.prop.drawdown_mode=(int)PropFirmDrawdownMode;
   c.prop.daily_baseline=(int)PropFirmDailyBaseline; c.prop.daily_amount=(int)PropFirmDailyLossAmount;
   c.prop.trailing_amount=(int)PropFirmTrailingAmount; c.prop.reset_hour=PropFirmDailyResetHour;
   c.prop.reset_minute=PropFirmDailyResetMinute; c.prop.max_slots=PropFirmMaximumExposureSlots;
   c.news.major_control=UseMajorEventControl; c.news.trade_nfp=TradeDuringNFP; c.news.trade_cpi=TradeDuringCPI; c.news.trade_fomc=TradeDuringFOMC;
   c.news.calendar_shield=MoonCalendarShieldEnabled; c.news.filter_high=FilterHighImpactNews;
   c.news.filter_moderate=FilterModerateImpactNews; c.news.fail_closed=NewsFailClosed;
   c.news.nfp_before=NFPMinutesBefore; c.news.nfp_after=NFPMinutesAfter;
   c.news.cpi_before=CPIMinutesBefore; c.news.cpi_after=CPIMinutesAfter;
   c.news.fomc_before=FOMCMinutesBefore; c.news.fomc_after=FOMCMinutesAfter;
   c.news.news_before=NewsMinutesBefore; c.news.news_after=NewsMinutesAfter;
   c.news.official_backup=UseBuiltInMajorNewsBackup; c.news.currency=NewsCurrency;
   c.lotScaling.enabled=LotScalingEnabled; c.lotScaling.useEquity=LotScalingUseEquity;
   c.lotScaling.onlyUp=LotScalingOnlyUp; c.lotScaling.persist=LotScalingPersistState;
   c.lotScaling.baseBalance=LotScalingBaseBalance; c.lotScaling.balanceStep=LotScalingBalanceStep;
   c.lotScaling.lotStep=LotScalingLotStep; c.lotScaling.maxLot=LotScalingMaxLot; c.lotScaling.stateId=LotScalingStateId;
   c.orderComment=OrderCommentText; c.appendModuleToComment=AppendModuleToComment;
   c.blankOrderComment=PropFirmBlankOrderComment; c.calendarWorkerSession=CalendarWorkerSession;
   return true;
}

void MQLumeBuildProtectionConfiguration(const MQLumeConfiguration &c,const MQLumeStrategyConfig &strategy,
                                    const double tickValue,const double tickValueProfit,
                                    const double tickValueLoss,const double tickSize,
                                    MQLumeProtectionConfig &out)
{
   ZeroMemory(out);
   out.lockEnabled=c.lockEnabled; out.adaptiveLock=c.adaptiveLock; out.spikeShield=c.spikeShield;
   out.protectionMode=c.protectionMode; out.lockStartPer001=strategy.lockStart; out.lockPercent=strategy.lockPercent;
   out.adaptiveThreshold=2.0; out.adaptiveLowPercent=35.0; out.adaptiveHighPercent=50.0;
   out.requiredConfirmQuotes=2; out.spreadTrigger=75.0; out.immediatePenetration=20.0;
   out.pipSize=c.pipSize; out.point=c.point; out.digits=c.digits;
   out.tickValue=tickValue; out.tickValueProfit=tickValueProfit; out.tickValueLoss=tickValueLoss; out.tickSize=tickSize;
}


enum MQLumePanelIntent
{
   MQLume_PANEL_NONE,
   MQLume_PANEL_CANCEL_AND_PAUSE,
   MQLume_PANEL_RESUME,
   MQLume_PANEL_CLOSE_TRADES,
   MQLume_PANEL_TOGGLE,
   MQLume_PANEL_EXECUTION,
   MQLume_PANEL_MAIN,
   MQLume_PANEL_RESIZE
};

struct MQLumePanelValue
{
   string label;
   string value;
   color ink;
};

struct MQLumePanelModule
{
   string name;
   string state;
   string net;
   color name_ink;
   color state_ink;
   color net_ink;
};

struct MQLumePanelDeal
{
   string closed;
   string module_side;
   string entry;
   string exit;
   string total;
   string grade;
   color total_ink;
   color grade_ink;
};

struct MQLumePanelPending
{
   ulong ticket;
   double price;
   double volume;
   bool buy_stop;
};

struct MQLumePanelSnapshot
{
   bool enabled;
   bool controls_enabled;
   bool dashboard_enabled;
   bool panel_visible;
   bool user_override;
   bool execution_enabled;
   bool execution_visible;
   bool splash_visible;
   double dashboard_scale;
   datetime server_time;
   bool entry_paused;
   bool pause_error;
   bool cancel_armed;
   bool close_armed;
   string close_tooltip;
   string toolbar_state;
   string toolbar_notice;
   string title;
   string subtitle;
   string entry_state;
   color entry_ink;
   MQLumePanelValue information[3];
   MQLumePanelModule modules[9];
   int module_count;
   string control_heading;
   string control_status;
   color control_ink;
   MQLumePanelValue metrics[4];
   string footer_mode;
   string footer_price;
   string footer_schedule;
   string execution_verdict;
   color execution_ink;
   MQLumePanelValue execution_cards[4];
   MQLumePanelDeal deals[10];
   MQLumePanelPending pending[];
   string execution_footnote;
};

struct MQLumePanelGeometry
{
   int x,y,width,height,toolbar_y,toolbar_width,toolbar_height,columns,dpi;
   int execution_x,execution_width;
   bool rich,side_by_side;
};

struct MQLumePanelCache
{
   string name;
   string signature;
   uint seen;
};

MQLumePanelCache mqlume_panel_cache[];
uint mqlume_panel_epoch=0;
int mqlume_panel_dpi=96;
uint mqlume_panel_main_pixels[],mqlume_panel_execution_pixels[],mqlume_panel_splash_pixels[];
uint mqlume_panel_main_width=0,mqlume_panel_main_height=0;
uint mqlume_panel_execution_width=0,mqlume_panel_execution_height=0;
uint mqlume_panel_splash_width=0,mqlume_panel_splash_height=0;
int mqlume_panel_scaled_width[3]={0,0,0};
int mqlume_panel_scaled_height[3]={0,0,0};

int MQLumePanelRound(const double value) { return (int)MathRound(value); }

void MQLumePanelDefaults(MQLumePanelSnapshot &state)
{
   ZeroMemory(state);
   state.title="MOONDOG";
   state.dashboard_scale=1.1;
   state.entry_state="2X ONNX // NOT READY";
   state.entry_ink=PANEL_ACCENT_COLOR;
   state.control_ink=PANEL_CONTROL_COLOR;
   state.execution_ink=PANEL_MUTED_COLOR;
   state.execution_verdict="HISTORY NOT READY";
   state.control_heading="BROKER TIME WAITING";
   state.information[0].label="REALIZED NET";
   state.information[1].label="DAILY SHIELD";
   state.information[2].label="SPREAD / LIMIT";
   string labels[4]={"BALANCE","EQUITY","LIVE P/L","LIVE DD"};
   for(int i=0;i<4;++i)
   {
      state.metrics[i].label=labels[i]; state.metrics[i].value="--";
      state.metrics[i].ink=PANEL_MUTED_COLOR;
      state.execution_cards[i].value="N/D"; state.execution_cards[i].ink=PANEL_MUTED_COLOR;
   }
   for(int i=0;i<3;++i) { state.information[i].value="--"; state.information[i].ink=PANEL_MUTED_COLOR; }
   for(int i=0;i<9;++i)
   {
      state.modules[i].name_ink=PANEL_TITLE_COLOR;
      state.modules[i].state_ink=PANEL_MUTED_COLOR;
      state.modules[i].net_ink=PANEL_MUTED_COLOR;
   }
   for(int i=0;i<10;++i)
   {
      state.deals[i].total_ink=PANEL_MUTED_COLOR;
      state.deals[i].grade_ink=PANEL_MUTED_COLOR;
   }
}

string MQLumePanelSignedNumber(const double value,const int digits)
{
   return (value>=0.0 ? "+" : "")+DoubleToString(value,digits);
}

string MQLumePanelPropCaption(const bool enabled,const bool ready,const bool total_blocked,
                              const bool daily_blocked,const bool stop_at_target,
                              const bool target_reached,const int max_slots,const int occupied_slots)
{
   if(!enabled) return "OFF";
   if(!ready) return "STATE ERROR";
   if(total_blocked) return "TOTAL LIMIT";
   if(daily_blocked) return "DAILY LIMIT";
   if(stop_at_target && target_reached) return "TARGET REACHED";
   if(max_slots>0 && occupied_slots>=max_slots) return "CAPACITY";
   return "ACTIVE";
}

string MQLumePanelDailyCaption(const bool enabled,const bool prop_active,const bool ready,
                               const bool blocked,const double reference,const double equity,
                               const double loss_percent)
{
   if(!enabled || prop_active) return "OFF";
   if(!ready) return "STATE ERROR";
   if(blocked) return "DAILY LIMIT";
   double drawdown=reference>0.0 ? MathMax(0.0,(reference-equity)*100.0/reference) : 0.0;
   return DoubleToString(drawdown,1)+"% / "+DoubleToString(loss_percent,1)+"%";
}

string MQLumePanelSpikeCaption(const bool lock_enabled,const bool spike_enabled,
                               const int protection_mode,const int first_confirmation,
                               const int confirmation_ticks)
{
   if(!lock_enabled) return "SPIKE SHIELD // MOONLOCK OFF";
   if(!spike_enabled) return "SPIKE SHIELD // OFF";
   if(protection_mode!=MQLumeProtection_VirtualOnly) return "SPIKE SHIELD // NEEDS VIRTUAL ONLY";
   if(first_confirmation>0)
      return "SPIKE SHIELD // CONFIRMING "+IntegerToString(first_confirmation)+"/"+
             IntegerToString((uint)confirmation_ticks*2);
   return "SPIKE SHIELD // ACTIVE";
}

string MQLumePanelWeekTime(const long seconds)
{
   string days[7]={"SUN","MON","TUE","WED","THU","FRI","SAT"};
   long week=seconds%604800;
   if(week<0) week+=604800;
   int daytime=(int)(week%86400);
   return days[(int)(week/86400)]+StringFormat(" %02d:%02d",daytime/3600,daytime%3600/60);
}

string MQLumePanelWeekendCaption(const bool enabled,const bool blocked,const datetime now,
                                 const datetime next_change,const long cutoff,const long resume)
{
   if(!enabled) return "WEEKEND SHIELD OFF";
   if(now<=0 || next_change<=0) return "WEEKEND SCHEDULE WAITING";
   long remaining=(long)next_change-(long)now;
   if(remaining<0) remaining=0;
   string countdown=StringFormat("%02dH %02dM",(int)(remaining%86400/3600),(int)(remaining%3600/60));
   if(remaining>=86400) countdown=IntegerToString(remaining/86400)+"D "+countdown;
   return (blocked ? "ENTRIES RESUME " : "PENDINGS OFF ")+
          MQLumePanelWeekTime(blocked ? resume : cutoff)+(blocked ? " BROKER" : " UTC")+" // IN "+countdown;
}

string MQLumePanelModelState(const int mode,const bool models_ready,const bool entries_allowed)
{
   if(mode!=MQLumeAi_Conservative && mode!=MQLumeAi_MoreTrades) return "PURE // ONNX OFF";
   if(!models_ready) return "2X ONNX // NOT READY";
   return entries_allowed ? "2X ONNX // ACTIVE" : "2X ONNX // ENTRY PAUSED";
}

string MQLumePanelModeCaption(const int mode)
{
   return mode==MQLumeAi_Off ? "PURE // ONNX OFF" : mode==MQLumeAi_MoreTrades ? "2X / MORE TRADES" : "2X / CONSERVATIVE";
}

string MQLumePanelSizingCaption(const int mode,const bool tester,const double fixed_lot,
                                const double custom_percent)
{
   switch(mode)
   {
      case MQLumeSizing_Risk1: return "RISK 1.00%";
      case MQLumeSizing_Risk2: return "RISK 2.00%";
      case MQLumeSizing_Custom: return "RISK "+DoubleToString(custom_percent,2)+"%";
      case MQLumeSizing_Growth: return "GROWTH 1% / MIN 0.01";
      case MQLumeSizing_Auto: return tester ? "AUTO BT / RISK 2%" : "AUTO LIVE / FIXED "+DoubleToString(fixed_lot,2);
   }
   return "FIXED "+DoubleToString(fixed_lot,2)+" LOT";
}

string MQLumePanelModuleState(const bool enabled,const int positions,const int pending,
                              const bool entries_allowed)
{
   if(!enabled) return "OFF";
   if(positions>0) return "POSITION "+IntegerToString(positions);
   if(pending>0) return "PENDING "+IntegerToString(pending);
   return entries_allowed ? "SCANNING" : "PAUSED";
}

string MQLumePanelResource(const int image)
{
   string suffix=(image==0 ? "_MAIN" : image==1 ? "_EXEC" : "_SPLASH");
   return "::MDRICH_"+IntegerToString(ChartID())+suffix;
}

bool MQLumePanelLoadEmbeddedImages()
{
   bool main_ok=MQLumePanelEmbeddedImage(0,mqlume_panel_main_pixels,mqlume_panel_main_width,mqlume_panel_main_height);
   bool execution_ok=MQLumePanelEmbeddedImage(1,mqlume_panel_execution_pixels,mqlume_panel_execution_width,mqlume_panel_execution_height);
   bool splash_ok=MQLumePanelEmbeddedImage(2,mqlume_panel_splash_pixels,mqlume_panel_splash_width,mqlume_panel_splash_height);
   return main_ok && execution_ok && splash_ok;
}

bool MQLumePanelScaleImage(const uint &source[],const int source_width,const int source_height,
                           const int width,const int height,const int image)
{
   if(mqlume_panel_scaled_width[image]==width && mqlume_panel_scaled_height[image]==height) return true;
   if(width<1 || height<1 || source_width<1 || source_height<1 ||
      (long)width*height>8000000 || (long)source_width*source_height>ArraySize(source)) return false;
   uint pixels[];
   if(ArrayResize(pixels,width*height)!=width*height) return false;
   for(int y=0;y<height;++y)
   {
      double sy=(height==1 ? 0.0 : (double)y*(source_height-1)/(height-1));
      int y0=(int)MathFloor(sy),y1=MathMin(y0+1,source_height-1);
      double fy=sy-y0;
      for(int x=0;x<width;++x)
      {
         double sx=(width==1 ? 0.0 : (double)x*(source_width-1)/(width-1));
         int x0=(int)MathFloor(sx),x1=MathMin(x0+1,source_width-1);
         double fx=sx-x0;
         uint p00=source[y0*source_width+x0],p10=source[y0*source_width+x1];
         uint p01=source[y1*source_width+x0],p11=source[y1*source_width+x1];
         uint result=0xff000000;
         for(int shift=0;shift<=16;shift+=8)
         {
            double channel=((p11>>shift)&255)*fx*fy+((p01>>shift)&255)*(1.0-fx)*fy+
                           ((p10>>shift)&255)*(1.0-fy)*fx+((p00>>shift)&255)*(1.0-fy)*(1.0-fx);
            result|=(uint)MathRound(channel)<<shift;
         }
         pixels[y*width+x]=result;
      }
   }
   string resource=MQLumePanelResource(image);
   if(mqlume_panel_scaled_width[image]>0) ResourceFree(resource);
   mqlume_panel_scaled_width[image]=0; mqlume_panel_scaled_height[image]=0;
   if(!ResourceCreate(resource,pixels,(uint)width,(uint)height,0,0,0,COLOR_FORMAT_XRGB_NOALPHA))
      return false;
   mqlume_panel_scaled_width[image]=width; mqlume_panel_scaled_height[image]=height;
   return true;
}

MQLumePanelGeometry MQLumePanelMeasure(const MQLumePanelSnapshot &state)
{
   MQLumePanelGeometry g={};
   int chart_width=(int)ChartGetInteger(0,CHART_WIDTH_IN_PIXELS);
   int chart_height=(int)ChartGetInteger(0,CHART_HEIGHT_IN_PIXELS);
   g.dpi=MathMax(96,(int)TerminalInfoInteger(TERMINAL_SCREEN_DPI));
   g.x=(chart_width>=48 ? 12 : 0); g.y=(chart_height>=48 ? 12 : 0);
   int available_width=MathMax(1,chart_width-2*g.x);
   double scale=MathMax(0.7,MathMin(1.4,state.dashboard_scale));
   int preferred=(int)MathMax(500.0,MathMin(700.0,scale*700.0/1.1));
   int vertical_fit=(int)MathFloor((chart_height-g.y-110)*1070.0/770.0);
   g.width=MathMin(preferred,MathMin(available_width,vertical_fit));
   g.height=MQLumePanelRound(g.width*770.0/1070.0);
   bool resources=mqlume_panel_main_width>0 && mqlume_panel_main_height>0 &&
                  mqlume_panel_execution_width>0 && mqlume_panel_execution_height>0;
   g.rich=resources && state.panel_visible && (state.dashboard_enabled || state.user_override) && g.width>=500;
   g.toolbar_width=(g.rich ? g.width : MathMin(available_width,700));
   g.columns=(g.toolbar_width>=440 ? 3 : g.toolbar_width>=300 ? 2 : 1);
   int rows=(g.columns+2)/g.columns;
   g.toolbar_height=rows*34+56;
   g.toolbar_y=(g.rich ? g.y+8+g.height : MathMin(g.y,MathMax(0,chart_height-rows*34-60)));
   g.side_by_side=g.rich && state.execution_enabled && state.execution_visible &&
                 g.x+24+2*g.width<=chart_width &&
                 g.y+12+MQLumePanelRound(g.width*602.0/749.0)<=chart_height;
   g.execution_width=g.width;
   g.execution_x=g.x+g.width+12;
   if(!g.side_by_side)
   {
      g.execution_width=MathMin(g.width,(int)MathFloor(g.height*749.0/602.0));
      g.execution_x=g.x+(g.width-g.execution_width)/2;
   }
   return g;
}

int MQLumePanelTouch(const string name,const string signature,const ENUM_OBJECT type)
{
   int count=ArraySize(mqlume_panel_cache),slot=-1;
   for(int i=0;i<count;++i) if(mqlume_panel_cache[i].name==name) { slot=i; break; }
   if(slot<0)
   {
      slot=count;
      if(ArrayResize(mqlume_panel_cache,count+1)!=count+1) return -1;
      mqlume_panel_cache[slot].name=name; mqlume_panel_cache[slot].signature="";
   }
   mqlume_panel_cache[slot].seen=mqlume_panel_epoch;
   if(mqlume_panel_cache[slot].signature==signature) return -1;
   if(ObjectFind(0,name)<0 && !ObjectCreate(0,name,type,0,0,0)) return -1;
   mqlume_panel_cache[slot].signature=signature;
   return slot;
}

void MQLumePanelPlace(const string name,const int x,const int y,const long z)
{
   ObjectSetInteger(0,name,OBJPROP_CORNER,CORNER_LEFT_UPPER);
   ObjectSetInteger(0,name,OBJPROP_XDISTANCE,x);
   ObjectSetInteger(0,name,OBJPROP_YDISTANCE,y);
   ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,name,OBJPROP_HIDDEN,true);
   ObjectSetInteger(0,name,OBJPROP_ZORDER,z);
}

void MQLumePanelRectangle(const string suffix,const int x,const int y,const int width,
                           const int height,const color fill,const color border)
{
   string name="MD_RICH_"+suffix;
   string key=StringFormat("R|%d|%d|%d|%d|%u|%u",x,y,width,height,fill,border);
   if(MQLumePanelTouch(name,key,OBJ_RECTANGLE_LABEL)<0) return;
   MQLumePanelPlace(name,x,y,500);
   ObjectSetInteger(0,name,OBJPROP_XSIZE,width); ObjectSetInteger(0,name,OBJPROP_YSIZE,height);
   ObjectSetInteger(0,name,OBJPROP_BGCOLOR,fill); ObjectSetInteger(0,name,OBJPROP_COLOR,border);
   ObjectSetInteger(0,name,OBJPROP_BORDER_TYPE,BORDER_FLAT); ObjectSetInteger(0,name,OBJPROP_BACK,false);
}

string MQLumePanelFitText(const string text,const string font,const int font_size,const int width)
{
   uint measured_width=0,measured_height=0;
   if(width<=0 || !TextSetFont(font,-10*font_size) ||
      !TextGetSize(text,measured_width,measured_height) || (int)measured_width<=width) return text;
   string best="";
   int low=0,high=StringLen(text);
   while(low<=high)
   {
      int middle=(low+high)/2;
      string candidate=StringSubstr(text,0,middle)+"...";
      if(!TextGetSize(candidate,measured_width,measured_height)) break;
      if((int)measured_width<=width) { best=candidate; low=middle+1; }
      else high=middle-1;
   }
   return best;
}

void MQLumePanelLabelPart(const string suffix,const string caption,const string tooltip,
                          const int x,const int y,const int font_size,const color ink,
                          const string font,const bool right)
{
   string name="MD_RICH_"+suffix;
   string key=StringFormat("L|%d|%d|%d|%u|%d|",x,y,font_size,ink,(int)right)+font+caption+tooltip;
   int slot=MQLumePanelTouch(name,key,OBJ_LABEL);
   if(slot<0) return;
   MQLumePanelPlace(name,x,y,520);
   ObjectSetInteger(0,name,OBJPROP_ANCHOR,right ? ANCHOR_RIGHT_UPPER : ANCHOR_LEFT_UPPER);
   ObjectSetInteger(0,name,OBJPROP_FONTSIZE,font_size); ObjectSetInteger(0,name,OBJPROP_COLOR,ink);
   ObjectSetString(0,name,OBJPROP_FONT,font);
   bool written=ObjectSetString(0,name,OBJPROP_TEXT,caption);
   if(!written)
   {
      ObjectDelete(0,name); mqlume_panel_cache[slot].signature=""; return;
   }
   ObjectSetString(0,name,OBJPROP_TOOLTIP,tooltip);
}

void MQLumePanelLabel(const string suffix,const string text,const int x,const int y,
                      const int size,const color ink,const int width,
                      const bool bold=false,const bool right=false)
{
   int font_size=MathMax(1,MQLumePanelRound(MathMax(6,size)*96.0/mqlume_panel_dpi));
   string font=(bold ? "Bahnschrift SemiBold" : "Segoe UI Semibold");
   string fitted=MQLumePanelFitText(text,font,font_size,width);
   int length=StringLen(fitted);
   if(length==0) return;
   if(length<=63)
   {
      MQLumePanelLabelPart(suffix,fitted,text,x,y,font_size,ink,font,right);
      return;
   }
   uint full_width=0,full_height=0;
   if(!TextSetFont(font,-10*font_size) || !TextGetSize(fitted,full_width,full_height))
   {
      MQLumePanelLabelPart(suffix,StringSubstr(fitted,0,60)+"...",text,x,y,font_size,ink,font,right);
      return;
   }
   int left=(right ? x-(int)full_width : x),offset=0,part=0;
   while(offset<length)
   {
      int count=MathMin(63,length-offset);
      if(offset+count<length)
         for(int split=count-1;split>0;--split)
            if(StringGetCharacter(fitted,offset+split)==32) { count=split+1; break; }
      uint prefix_width=0,prefix_height=0;
      if(offset>0 && !TextGetSize(StringSubstr(fitted,0,offset),prefix_width,prefix_height)) break;
      string part_suffix=(part==0 ? suffix : suffix+"TextPart"+IntegerToString(part));
      string caption=StringSubstr(fitted,offset,count);
      MQLumePanelLabelPart(part_suffix,caption,text,left+(int)prefix_width,y,font_size,ink,font,false);
      offset+=count; ++part;
   }
}

void MQLumePanelBitmap(const string suffix,const int image,const int x,const int y,const int width,const int height)
{
   bool ready=false;
   if(image==0) ready=MQLumePanelScaleImage(mqlume_panel_main_pixels,(int)mqlume_panel_main_width,(int)mqlume_panel_main_height,width,height,image);
   if(image==1) ready=MQLumePanelScaleImage(mqlume_panel_execution_pixels,(int)mqlume_panel_execution_width,(int)mqlume_panel_execution_height,width,height,image);
   if(image==2) ready=MQLumePanelScaleImage(mqlume_panel_splash_pixels,(int)mqlume_panel_splash_width,(int)mqlume_panel_splash_height,width,height,image);
   if(!ready) return;
   string name="MD_RICH_"+suffix,resource=MQLumePanelResource(image);
   string key=StringFormat("B|%d|%d|%d|%d|",x,y,width,height)+resource;
   if(MQLumePanelTouch(name,key,OBJ_BITMAP_LABEL)<0) return;
   MQLumePanelPlace(name,x,y,510);
   ObjectSetInteger(0,name,OBJPROP_XSIZE,width); ObjectSetInteger(0,name,OBJPROP_YSIZE,height);
   ObjectSetInteger(0,name,OBJPROP_BACK,false); ObjectSetString(0,name,OBJPROP_BMPFILE,resource);
}

void MQLumePanelButton(const string name,const string text,const string tooltip,const int x,const int y,
                       const int width,const color ink,const color border,const int height=30)
{
   string key=StringFormat("C|%d|%d|%d|%d|%u|%u|%d|",x,y,width,height,ink,border,mqlume_panel_dpi)+text+tooltip;
   if(MQLumePanelTouch(name,key,OBJ_BUTTON)<0) return;
   MQLumePanelPlace(name,x,y,30000);
   ObjectSetInteger(0,name,OBJPROP_XSIZE,width); ObjectSetInteger(0,name,OBJPROP_YSIZE,height);
   ObjectSetInteger(0,name,OBJPROP_BGCOLOR,PANEL_BUTTON_BACKGROUND); ObjectSetInteger(0,name,OBJPROP_COLOR,ink);
   ObjectSetInteger(0,name,OBJPROP_BORDER_COLOR,border); ObjectSetInteger(0,name,OBJPROP_SELECTED,false);
   ObjectSetInteger(0,name,OBJPROP_STATE,false);
   int font=MathMax(6,MQLumePanelRound(864.0/mqlume_panel_dpi));
   int minimum=MathMax(1,(int)MathFloor(576.0/mqlume_panel_dpi));
   string caption=(StringLen(text)>63 ? StringSubstr(text,0,60)+"..." : text);
   uint w=0,h=0;
   int room=MathMax(20,width)-14;
   for(;font>minimum;--font)
   {
      if(!TextSetFont("Segoe UI Semibold",-10*font) || !TextGetSize(caption,w,h)) break;
      if((int)w<=room && h<25) break;
   }
   if(!TextSetFont("Segoe UI Semibold",-10*font) || !TextGetSize(caption,w,h) || h>24) caption="";
   else if((int)w>room) caption=MQLumePanelFitText(caption,"Segoe UI Semibold",font,room);
   ObjectSetInteger(0,name,OBJPROP_FONTSIZE,font);
   ObjectSetString(0,name,OBJPROP_FONT,"Segoe UI Semibold");
   ObjectSetString(0,name,OBJPROP_TEXT,caption); ObjectSetString(0,name,OBJPROP_TOOLTIP,tooltip);
}

void MQLumePanelMain(const MQLumePanelSnapshot &state,const MQLumePanelGeometry &g)
{
   double scale=g.width/1070.0;
   int x=g.x+MQLumePanelRound(34*scale),column=MQLumePanelRound(475*scale);
   MQLumePanelRectangle("MainShadow",g.x+4,g.y+5,g.width,g.height,PANEL_SHADOW_COLOR,PANEL_SHADOW_COLOR);
   MQLumePanelRectangle("MainBase",g.x,g.y,g.width,g.height,PANEL_BACKGROUND,PANEL_BORDER_COLOR);
   MQLumePanelBitmap("MainArt",0,g.x,g.y,g.width,MQLumePanelRound(602*scale));
   MQLumePanelRectangle("MainTop",g.x,g.y,g.width,2,PANEL_ACCENT_COLOR,PANEL_ACCENT_COLOR);
   MQLumePanelLabel("Title",state.title,x,g.y+MQLumePanelRound(31*scale),21,PANEL_TITLE_COLOR,column,true);
   MQLumePanelLabel("Subtitle",state.subtitle,x,g.y+MQLumePanelRound(73*scale),8,PANEL_ACCENT_COLOR,column);
   int y=g.y+MQLumePanelRound(111*scale);
   MQLumePanelRectangle("StateBG",x,y,column,MQLumePanelRound(32*scale),PANEL_ROW_BACKGROUND,PANEL_ROW_BORDER);
   MQLumePanelLabel("State",state.entry_state,x+7,y+3,10,state.entry_ink,column-14);
   int gap=MQLumePanelRound(10*scale),card=(column-2*gap)/3;
   y=g.y+MQLumePanelRound(159*scale);
   for(int i=0;i<3;++i)
   {
      string name="Info"+IntegerToString(i); int left=x+i*(card+gap);
      MQLumePanelRectangle(name,left,y,card,MQLumePanelRound(70*scale),
                            (color)(i%2==0 ? PANEL_ROW_BACKGROUND : PANEL_ALTERNATE_ROW_BACKGROUND),PANEL_ROW_BORDER);
      MQLumePanelLabel(name+"L",state.information[i].label,left+6,y+5,7,PANEL_MUTED_COLOR,card-12);
      MQLumePanelLabel(name+"V",state.information[i].value,left+6,y+MQLumePanelRound(34*scale),12,state.information[i].ink,card-12,true);
   }
   y=g.y+MQLumePanelRound(256*scale);
   MQLumePanelLabel("ModuleHead","MOON ENGINE ARRAY",x,y,9,PANEL_ACCENT_COLOR,MQLumePanelRound(column*0.55),true);
   MQLumePanelLabel("ModuleStateHead","STATUS",x+MQLumePanelRound(column*0.8),y,8,PANEL_MUTED_COLOR,MQLumePanelRound(column*0.25),false,true);
   MQLumePanelLabel("ModuleNetHead","NET",x+column-6,y,8,PANEL_MUTED_COLOR,MQLumePanelRound(column*0.18),false,true);
   int count=MathMin(9,MathMax(0,state.module_count)); bool compact=(count>5);
   for(int i=0;i<count;++i)
   {
      string name="Module"+IntegerToString(i);
      int row_y=y+MQLumePanelRound((30+i*(compact ? 26 : 46))*scale);
      MQLumePanelRectangle(name,x,row_y,column,MQLumePanelRound((compact ? 24 : 37)*scale),
                            (color)(i%2==0 ? PANEL_ROW_BACKGROUND : PANEL_ALTERNATE_ROW_BACKGROUND),PANEL_ROW_BORDER);
      int text_y=row_y+MQLumePanelRound((compact ? 3 : 7)*scale);
      MQLumePanelLabel(name+"L",state.modules[i].name,x+7,text_y,compact ? 8 : 9,state.modules[i].name_ink,MQLumePanelRound(column*0.44));
      MQLumePanelLabel(name+"S",state.modules[i].state,x+MQLumePanelRound(column*0.8),
                        row_y+MQLumePanelRound((compact ? 4 : 8)*scale),8,state.modules[i].state_ink,MQLumePanelRound(column*0.31),false,true);
      MQLumePanelLabel(name+"N",state.modules[i].net,x+column-6,text_y,compact ? 8 : 9,state.modules[i].net_ink,MQLumePanelRound(column*0.17),false,true);
   }
   y=g.y+MQLumePanelRound(527*scale);
   MQLumePanelRectangle("Control",x,y,column,MQLumePanelRound(48*scale),PANEL_ROW_BACKGROUND,PANEL_ROW_BORDER);
   MQLumePanelLabel("ControlL",state.control_heading,x+7,y+3,7,PANEL_MUTED_COLOR,column-14);
   MQLumePanelLabel("ControlV",state.control_status,x+7,y+MQLumePanelRound(25*scale),8,state.control_ink,column-14);
   MQLumePanelRectangle("ImageBottom",g.x,g.y+MQLumePanelRound(602*scale)-2,g.width,2,PANEL_ACCENT_COLOR,PANEL_ACCENT_COLOR);
   gap=MQLumePanelRound(8*scale); card=(g.width-3*gap-MQLumePanelRound(24*scale))/4;
   y=g.y+MQLumePanelRound(615*scale); x=g.x+MQLumePanelRound(12*scale);
   for(int i=0;i<4;++i)
   {
      string name="Metric"+IntegerToString(i); int left=x+i*(card+gap);
      MQLumePanelRectangle(name,left,y,card,MQLumePanelRound(72*scale),
                            (color)(i%2==0 ? PANEL_ROW_BACKGROUND : PANEL_ALTERNATE_ROW_BACKGROUND),PANEL_ROW_BORDER);
      MQLumePanelLabel(name+"L",state.metrics[i].label,left+7,y+5,8,PANEL_MUTED_COLOR,card-14);
      MQLumePanelLabel(name+"V",state.metrics[i].value,left+7,y+MQLumePanelRound(35*scale),13,state.metrics[i].ink,card-14,true);
   }
   y=g.y+MQLumePanelRound(706*scale); int inset=MQLumePanelRound(18*scale);
   MQLumePanelRectangle("FooterLine",g.x,y,g.width,1,PANEL_BORDER_COLOR,PANEL_BORDER_COLOR);
   MQLumePanelLabel("FooterMode",state.footer_mode,g.x+inset,y+6,8,PANEL_CONTROL_COLOR,MQLumePanelRound(g.width*0.47));
   MQLumePanelLabel("FooterPrice",state.footer_price,g.x+g.width-inset,y+6,8,PANEL_MUTED_COLOR,MQLumePanelRound(g.width*0.47),false,true);
   MQLumePanelLabel("FooterSchedule",state.footer_schedule,g.x+inset,y+23,7,PANEL_MUTED_COLOR,g.width-MQLumePanelRound(36*scale));
}

void MQLumePanelExecution(const MQLumePanelSnapshot &state,const MQLumePanelGeometry &g)
{
   int x=g.execution_x,y=g.y,width=g.execution_width;
   double scale=width/749.0;
   int inset=MQLumePanelRound(24*scale),room=width-2*inset;
   MQLumePanelRectangle("ExecShadow",x+4,y+5,width,MQLumePanelRound(602*scale),PANEL_SHADOW_COLOR,PANEL_SHADOW_COLOR);
   MQLumePanelBitmap("ExecArt",1,x,y,width,MQLumePanelRound(602*scale));
   MQLumePanelLabel("ExecTitle","EXECUTION LAB // LAST 10 CLOSED TRADES",x+inset,y+MQLumePanelRound(35*scale),11,PANEL_ACCENT_COLOR,room,true);
   MQLumePanelLabel("ExecVerdict",state.execution_verdict,x+inset,y+MQLumePanelRound(65*scale),9,state.execution_ink,room);
   MQLumePanelLabel("ExecPurpose","SLIPPAGE CHECK // GOOD FILLS OR TIME TO CHANGE BROKER?",x+inset,y+MQLumePanelRound(91*scale),8,PANEL_CONTROL_COLOR,room);
   for(int i=0;i<4;++i)
   {
      string name="ExecCard"+IntegerToString(i); int left=x+MQLumePanelRound((33+177*i)*scale);
      MQLumePanelLabel(name+"L",state.execution_cards[i].label,left,y+MQLumePanelRound(145*scale),8,PANEL_MUTED_COLOR,MQLumePanelRound(149*scale));
      MQLumePanelLabel(name+"V",state.execution_cards[i].value,left,y+MQLumePanelRound(187*scale),12,state.execution_cards[i].ink,MQLumePanelRound(149*scale),true);
   }
   int positions[6]={30,165,417,492,572,708};
   int widths[6]={130,171,65,65,70,121};
   string headers[6]={"# CLOSED","MODULE / SIDE","ENTRY","EXIT","TOTAL","GRADE"};
   string names[6]={"LedgerTime","LedgerModule","LedgerEntry","LedgerExit","LedgerTotal","LedgerGrade"};
   for(int col=0;col<6;++col)
      MQLumePanelLabel(names[col],headers[col],x+MQLumePanelRound(positions[col]*scale),
                        y+MQLumePanelRound(299*scale),9,PANEL_MUTED_COLOR,MQLumePanelRound(widths[col]*scale),false,col>=2);
   for(int row=0;row<10;++row)
   {
      string values[6];
      values[0]=state.deals[row].closed; values[1]=state.deals[row].module_side;
      values[2]=state.deals[row].entry; values[3]=state.deals[row].exit;
      values[4]=state.deals[row].total; values[5]=state.deals[row].grade;
      int top=y+MQLumePanelRound((328+22*row)*scale);
      for(int col=0;col<6;++col)
      {
         color ink=(col==4 ? state.deals[row].total_ink : col==5 ? state.deals[row].grade_ink :
                    col==0 ? PANEL_MUTED_COLOR : col==1 ? PANEL_CONTROL_COLOR : PANEL_TITLE_COLOR);
         MQLumePanelLabel("Deal"+IntegerToString(row)+"_"+IntegerToString(col),values[col],
                           x+MQLumePanelRound(positions[col]*scale),top,9,ink,
                           MQLumePanelRound(widths[col]*scale),false,col>=2);
      }
      MQLumePanelRectangle("Deal"+IntegerToString(row)+"Line",x+inset,top+MQLumePanelRound(20*scale),room,1,PANEL_ROW_BORDER,PANEL_ROW_BORDER);
   }
   MQLumePanelLabel("ExecFoot",state.execution_footnote,x+inset,y+MQLumePanelRound(575*scale),8,PANEL_MUTED_COLOR,room);
}

void MQLumePanelToolbar(const MQLumePanelSnapshot &state,const MQLumePanelGeometry &g)
{
   if(!state.controls_enabled) return;
   int x=g.x,y=g.toolbar_y,width=g.toolbar_width;
   MQLumePanelRectangle("Toolbar",x,y,width,g.toolbar_height,PANEL_BACKGROUND,PANEL_BORDER_COLOR);
   MQLumePanelRectangle("ToolbarLine",x,y,width,2,PANEL_ACCENT_COLOR,PANEL_ACCENT_COLOR);
   int half=MathMax(36,(width-24)/2),page_width=MathMin(112,half),toggle_width=MathMin(80,half);
   bool showing=state.panel_visible && (state.dashboard_enabled || state.user_override);
   string toolbar_state=state.toolbar_state;
   if(StringLen(toolbar_state)==0) toolbar_state=(state.pause_error ? "PAUSE STATE ERROR" :
                                        state.entry_paused ? "ENTRY PAUSE: ON" : "ENTRY PAUSE: OFF");
   if(!showing) toolbar_state="MOONDOG // "+toolbar_state;
   if(width>=300)
      MQLumePanelLabel("ToolbarState",toolbar_state,x+10,y+9,8,
                       state.entry_paused ? PANEL_ACCENT_COLOR : PANEL_MUTED_COLOR,width-page_width-toggle_width-30);
   string page=(state.execution_visible ? (g.side_by_side ? "Close slippage" : "Back to main") : "Slippage");
   string page_name=(state.execution_visible && !g.side_by_side ? "MD_PAGE_MAIN" : "MD_PAGE_EXECUTION");
   MQLumePanelButton(page_name,page,"Show or hide the slippage view only. Execution tracking continues while this view is closed.",
                      x+width-page_width-toggle_width-16,y+6,page_width,
                      state.execution_enabled ? PANEL_CONTROL_COLOR : PANEL_MUTED_COLOR,PANEL_ROW_BORDER,24);
   MQLumePanelButton("MD_PANEL_TOGGLE",showing ? "Hide panel" : "Show panel",
                      "Changes graphics only. Entry settings, pending management and position protection stay unchanged.",
                      x+width-toggle_width-8,y+6,toggle_width,PANEL_ACCENT_COLOR,PANEL_BORDER_COLOR,24);
   int button_width=(width-8-g.columns*8)/g.columns;
   MQLumePanelButton("MDCTL_CANCEL",state.cancel_armed ? "Confirm cancel + pause" : "Cancel + pause",
                      "Two clicks within 5 seconds. Cancel current MoonDog pending orders and pause new entries; open positions remain protected.",
                      x+8,y+36,button_width,PANEL_ACCENT_COLOR,PANEL_BORDER_COLOR);
   MQLumePanelButton("MDCTL_RESUME","Resume entries",
                      "Resume only after pending cleanup is complete. Existing positions and all risk guards remain active.",
                      x+8+(g.columns>1 ? button_width+8 : 0),y+(g.columns>1 ? 36 : 70),button_width,
                      state.entry_paused ? PANEL_SUCCESS_COLOR : PANEL_MUTED_COLOR,PANEL_CONFIRM_BORDER);
   string tooltip=state.close_tooltip;
   if(StringLen(tooltip)==0) tooltip="Two clicks within 5 seconds. Close recognized MoonDog positions on this symbol. Pending orders and the entry pause are unchanged. ";
   MQLumePanelButton("MDCTL_CLOSE",state.close_armed ? "Confirm close" : "Close trades",tooltip,
                      x+8+(g.columns==3 ? 2*(button_width+8) : 0),
                      y+(g.columns==3 ? 36 : g.columns==2 ? 70 : 104),button_width,PANEL_ERROR_COLOR,PANEL_DANGER_BORDER);
   string notice=state.toolbar_notice;
   if(StringLen(notice)==0) notice="Open positions stay protected. Close trades leaves pending orders unchanged.";
   MQLumePanelLabel("ToolbarNotice",notice,x+10,y+g.toolbar_height-17,7,PANEL_MUTED_COLOR,width-20);
}

void MQLumePanelPendingLines(const MQLumePanelSnapshot &state,const MQLumePanelGeometry &g)
{
   double scale=MathMax(0.2,MathMin(1.4,g.width/1070.0));
   int left=(state.dashboard_enabled && state.panel_visible ?
             MQLumePanelRound(scale*(g.side_by_side ? 548.0 : 1100.0)) : 0);
   int top=MQLumePanelRound(scale*80.0),subwindow=0;
   datetime start=0; double unused_price=0;
   if(!ChartXYToTimePrice(0,left,top,subwindow,start,unused_price)) start=state.server_time;
   int period_seconds=PeriodSeconds(_Period);
   datetime end=start+(period_seconds>0 ? 12*period_seconds : 720);
   for(int i=0;i<ArraySize(state.pending);++i)
   {
      if(state.pending[i].ticket==0 || state.pending[i].price<=0 || state.pending[i].volume<=0) continue;
      string name="MDP_LINE_"+IntegerToString((long)state.pending[i].ticket);
      color ink=(color)(state.pending[i].buy_stop ? 0x9eb769 : 0x8578cd);
      string key=StringFormat("P|%I64d|%I64d|%.16g|%u",start,end,state.pending[i].price,ink);
      if(MQLumePanelTouch(name,key,OBJ_TREND)<0) continue;
      ObjectMove(0,name,0,start,state.pending[i].price); ObjectMove(0,name,1,end,state.pending[i].price);
      ObjectSetInteger(0,name,OBJPROP_COLOR,ink); ObjectSetInteger(0,name,OBJPROP_STYLE,STYLE_DASH);
      ObjectSetInteger(0,name,OBJPROP_WIDTH,2); ObjectSetInteger(0,name,OBJPROP_BACK,false);
      ObjectSetInteger(0,name,OBJPROP_RAY_LEFT,false); ObjectSetInteger(0,name,OBJPROP_RAY_RIGHT,true);
      ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false); ObjectSetInteger(0,name,OBJPROP_HIDDEN,true);
      ObjectSetInteger(0,name,OBJPROP_ZORDER,100);
   }
}

void MQLumePanelSplash()
{
   int width=(int)ChartGetInteger(0,CHART_WIDTH_IN_PIXELS);
   int height=(int)ChartGetInteger(0,CHART_HEIGHT_IN_PIXELS);
   string back="MD_SPLASH_BACK";
   if(MQLumePanelTouch(back,StringFormat("S|%d|%d",width,height),OBJ_RECTANGLE_LABEL)>=0)
   {
      MQLumePanelPlace(back,0,0,9900);
      ObjectSetInteger(0,back,OBJPROP_XSIZE,width); ObjectSetInteger(0,back,OBJPROP_YSIZE,height);
      ObjectSetInteger(0,back,OBJPROP_BGCOLOR,PANEL_OVERLAY_BACKGROUND); ObjectSetInteger(0,back,OBJPROP_COLOR,PANEL_OVERLAY_BACKGROUND);
      ObjectSetInteger(0,back,OBJPROP_BORDER_TYPE,BORDER_FLAT); ObjectSetInteger(0,back,OBJPROP_BACK,false);
   }
   if(mqlume_panel_splash_width==0 || mqlume_panel_splash_height==0) return;
   if(mqlume_panel_scaled_width[2]!=720 || mqlume_panel_scaled_height[2]!=720)
   {
      uint pixels[];
      if(ArrayResize(pixels,720*720)!=720*720) return;
      for(int y=0;y<720;++y)
         for(int x=0;x<720;++x)
            pixels[y*720+x]=mqlume_panel_splash_pixels[(int)((ulong)y*mqlume_panel_splash_height/720)*
                                                   (int)mqlume_panel_splash_width+(int)((ulong)x*mqlume_panel_splash_width/720)];
      if(!ResourceCreate(MQLumePanelResource(2),pixels,720,720,0,0,720,COLOR_FORMAT_XRGB_NOALPHA)) return;
      mqlume_panel_scaled_width[2]=720; mqlume_panel_scaled_height[2]=720;
   }
   int x=MathMax(0,(width-720)/2),y=MathMax(0,(height-720)/2);
   string name="MD_SPLASH_IMAGE";
   if(MQLumePanelTouch(name,StringFormat("S|%d|%d",x,y),OBJ_BITMAP_LABEL)<0) return;
   MQLumePanelPlace(name,x,y,10000);
   ObjectSetInteger(0,name,OBJPROP_XSIZE,720); ObjectSetInteger(0,name,OBJPROP_YSIZE,720);
   ObjectSetString(0,name,OBJPROP_BMPFILE,MQLumePanelResource(2));
}

void MQLumePanelSweep()
{
   for(int i=ArraySize(mqlume_panel_cache)-1;i>=0;--i)
      if(mqlume_panel_cache[i].seen!=mqlume_panel_epoch)
      {
         ObjectDelete(0,mqlume_panel_cache[i].name);
         int last=ArraySize(mqlume_panel_cache)-1;
         if(i!=last) mqlume_panel_cache[i]=mqlume_panel_cache[last];
         ArrayResize(mqlume_panel_cache,last);
      }
}

void MQLumePanelRender(const MQLumePanelSnapshot &state)
{
   ++mqlume_panel_epoch;
   if(state.enabled)
   {
      MQLumePanelGeometry g=MQLumePanelMeasure(state); mqlume_panel_dpi=g.dpi;
      if(g.rich)
      {
         MQLumePanelPendingLines(state,g);
         if(!state.execution_visible || g.side_by_side) MQLumePanelMain(state,g);
         if(state.execution_enabled && state.execution_visible) MQLumePanelExecution(state,g);
      }
      MQLumePanelToolbar(state,g);
      if(!g.rich && state.panel_visible && (state.dashboard_enabled || state.user_override))
      {
         bool ready=mqlume_panel_main_width>0 && mqlume_panel_main_height>0 &&
                    mqlume_panel_execution_width>0 && mqlume_panel_execution_height>0;
         MQLumePanelLabel("SmallNote",ready ?
            "Enlarge the chart to show MoonDog. Controls and protection remain active." :
            "Dashboard image unavailable. Controls and protection remain active.",
            g.x,g.toolbar_y+8+g.toolbar_height,8,PANEL_CONTROL_COLOR,g.toolbar_width);
      }
      if(state.splash_visible) MQLumePanelSplash();
   }
   MQLumePanelSweep();
   ChartRedraw();
}

void MQLumePanelInvalidate()
{
   for(int i=0;i<ArraySize(mqlume_panel_cache);++i) mqlume_panel_cache[i].signature="";
}

MQLumePanelIntent MQLumePanelCommand(const int event_id,const string object_name)
{
   if(event_id==CHARTEVENT_CHART_CHANGE) { MQLumePanelInvalidate(); return MQLume_PANEL_RESIZE; }
   if(event_id!=CHARTEVENT_OBJECT_CLICK) return MQLume_PANEL_NONE;
   MQLumePanelIntent intent=MQLume_PANEL_NONE;
   if(object_name=="MDCTL_CANCEL") intent=MQLume_PANEL_CANCEL_AND_PAUSE;
   else if(object_name=="MDCTL_RESUME") intent=MQLume_PANEL_RESUME;
   else if(object_name=="MDCTL_CLOSE") intent=MQLume_PANEL_CLOSE_TRADES;
   else if(object_name=="MD_PANEL_TOGGLE") intent=MQLume_PANEL_TOGGLE;
   else if(object_name=="MD_PAGE_EXECUTION") intent=MQLume_PANEL_EXECUTION;
   else if(object_name=="MD_PAGE_MAIN") intent=MQLume_PANEL_MAIN;
   if(intent!=MQLume_PANEL_NONE)
   {
      ObjectSetInteger(0,object_name,OBJPROP_STATE,false);
      MQLumePanelInvalidate();
   }
   return intent;
}

void MQLumePanelDestroy()
{
   for(int i=0;i<ArraySize(mqlume_panel_cache);++i) ObjectDelete(0,mqlume_panel_cache[i].name);
   ArrayFree(mqlume_panel_cache);
   for(int image=0;image<3;++image)
   {
      if(mqlume_panel_scaled_width[image]>0) ResourceFree(MQLumePanelResource(image));
      mqlume_panel_scaled_width[image]=0; mqlume_panel_scaled_height[image]=0;
   }
   ArrayFree(mqlume_panel_main_pixels); ArrayFree(mqlume_panel_execution_pixels); ArrayFree(mqlume_panel_splash_pixels);
   mqlume_panel_main_width=0; mqlume_panel_main_height=0;
   mqlume_panel_execution_width=0; mqlume_panel_execution_height=0;
   mqlume_panel_splash_width=0; mqlume_panel_splash_height=0;
   ChartRedraw();
}


struct MQLumeManualCloseItem
{
   ulong identifier;
   bool armed,done,missing;
   ulong missing_since,next_arm;
};

struct MQLumeManualState
{
   bool initialized,tester,paused,state_error,snapshot_failed,cleanup_authorized,needs_snapshot;
   string key,message,close_message;
   double epoch;
   ulong verify_after,cancel_deadline;
   ulong pending_tickets[];
   int cleanup_cursor,cancelled,filled,other,retries;
   bool close_click_seen;
   ulong close_last_click,close_deadline;
   MQLumeManualCloseItem close_items[64];
   int close_size,close_remaining,close_finished,close_retries,close_delayed;
};

bool MQLumeManualValidEpoch(const double epoch)
{
   double magnitude=MathAbs(epoch);
   return MathIsValidNumber(epoch) && epoch!=0.0 && magnitude<9007199254740000.0 &&
          MathFloor(magnitude)==magnitude;
}

double MQLumeManualLatestEpoch(const double disk,const double global)
{
   double a=MathAbs(disk),b=MathAbs(global);
   if(a==b && (disk>0.0 || global>0.0)) return a;
   return a>b ? disk : global;
}

string MQLumeManualKey(const long login,const string server,const string symbol,const long magic)
{
   string identity=(string)login+"|"+(string)StringLen(server)+":"+server+"|"+
                   (string)StringLen(symbol)+":"+symbol+"|"+(string)magic;
   uchar bytes[],empty[],digest[];
   int count=StringToCharArray(identity,bytes,0,WHOLE_ARRAY,CP_UTF8);
   if(count<1 || ArrayResize(bytes,count-1)!=count-1) return "";
   if(CryptEncode(CRYPT_HASH_SHA256,bytes,empty,digest)!=32) return "";
   string key="MDMC1_";
   for(int i=0;i<28;i++) key+=StringFormat("%02X",(uint)digest[i]);
   return key;
}

string MQLumeManualPath(const MQLumeManualState &s,const string suffix)
{
   return "MQLumeManualControls421\\"+s.key+suffix;
}

bool MQLumeManualReadDisk(const MQLumeManualState &s,double &epoch,bool &exists)
{
   epoch=0.0; exists=false;
   string path=MQLumeManualPath(s,".bin");
   ResetLastError();
   if(!FileIsExist(path))
   {
      int error=GetLastError();
      return error==0 || error==5019 || error==5022;
   }
   exists=true;
   int handle=FileOpen(path,FILE_READ|FILE_BIN|FILE_SHARE_READ);
   if(handle==INVALID_HANDLE) return false;
   ulong size=FileSize(handle);
   int version=FileReadInteger(handle,INT_VALUE);
   epoch=FileReadDouble(handle);
   bool ok=size==12 && version==1 && MQLumeManualValidEpoch(epoch);
   FileClose(handle);
   return ok;
}

bool MQLumeManualReadGlobal(const MQLumeManualState &s,double &epoch,bool &exists)
{
   epoch=0.0;
   exists=GlobalVariableCheck(s.key);
   return !exists || (GlobalVariableGet(s.key,epoch) && MQLumeManualValidEpoch(epoch));
}

bool MQLumeManualWriteDisk(const MQLumeManualState &s,const double epoch)
{
   string temp=MQLumeManualPath(s,".tmp");
   int handle=FileOpen(temp,FILE_WRITE|FILE_BIN);
   if(handle==INVALID_HANDLE) return false;
   ResetLastError();
   uint header=FileWriteInteger(handle,1,INT_VALUE);
   uint body=FileWriteDouble(handle,epoch);
   FileFlush(handle);
   int error=GetLastError();
   FileClose(handle);
   if(header!=4 || body!=8 || error!=0) return false;
   if(!FileMove(temp,0,MQLumeManualPath(s,".bin"),FILE_REWRITE)) return false;
   double verified=0.0;
   bool exists=false;
   return MQLumeManualReadDisk(s,verified,exists) && exists && verified==epoch;
}

void MQLumeManualClearPending(MQLumeManualState &s)
{
   ArrayResize(s.pending_tickets,0);
   s.cleanup_cursor=0;
   s.needs_snapshot=false;
}

void MQLumeManualApplyEpoch(MQLumeManualState &s,const double epoch)
{
   double old=s.epoch;
   s.epoch=epoch;
   s.paused=epoch>0.0 || s.state_error;
   if(old==epoch) return;
   s.cleanup_authorized=s.tester && epoch>0.0;
   s.verify_after=0;
   if(epoch>0.0)
   {
      MQLumeManualClearPending(s);
      s.needs_snapshot=true;
   }
   else if(!s.state_error)
   {
      MQLumeManualClearPending(s);
      s.message="ENTRIES ENABLED - existing guards still apply";
   }
}

void MQLumeManualFailClosed(MQLumeManualState &s,const string message)
{
   s.state_error=true;
   s.paused=true;
   s.message=message;
}

bool MQLumeManualInitialize(MQLumeManualState &s,const bool tester,const long login,
                        const string server,const string symbol,const long base_magic)
{
   s.initialized=true; s.tester=tester; s.paused=false; s.state_error=false;
   s.snapshot_failed=false; s.cleanup_authorized=false; s.needs_snapshot=false;
   s.epoch=0; s.verify_after=0; s.cancel_deadline=0;
   s.cancelled=0; s.filled=0; s.other=0; s.retries=0;
   s.close_click_seen=false; s.close_last_click=0; s.close_deadline=0;
   s.close_size=0; s.close_remaining=0; s.close_finished=0;
   s.close_retries=0; s.close_delayed=0;
   s.message=""; s.close_message="";
   MQLumeManualClearPending(s);
   s.key=MQLumeManualKey(login,server,symbol,base_magic);
   if(tester) return true;
   double disk=0,global=0;
   bool disk_exists=false,global_exists=false;
   if(StringLen(s.key)!=62 || !MQLumeManualReadDisk(s,disk,disk_exists) ||
      !MQLumeManualReadGlobal(s,global,global_exists))
   {
      MQLumeManualFailClosed(s,"STATE READ FAILED - entries paused; retry CANCEL");
      return false;
   }
   double latest=MQLumeManualLatestEpoch(disk,global);
   if(latest!=0.0 && (!global_exists || global!=latest))
   {
      FolderCreate("MQLumeManualControls421");
      int lock=FileOpen(MQLumeManualPath(s,".lck"),FILE_READ|FILE_WRITE|FILE_BIN);
      bool synced=false;
      if(lock!=INVALID_HANDLE)
      {
         if(MQLumeManualReadDisk(s,disk,disk_exists) && MQLumeManualReadGlobal(s,global,global_exists))
         {
            latest=MQLumeManualLatestEpoch(disk,global);
            synced=latest==0.0 || GlobalVariableSet(s.key,latest)!=0;
         }
         FileClose(lock);
      }
      if(!synced)
      {
         MQLumeManualFailClosed(s,"STATE SYNC FAILED - entries paused; retry CANCEL");
         return false;
      }
   }
   MQLumeManualApplyEpoch(s,latest);
   return true;
}

bool MQLumeManualSync(MQLumeManualState &s)
{
   if(!s.initialized) return true;
   if(s.tester) return s.paused;
   double global=0,disk=0;
   bool exists=false,disk_exists=false;
   if(!MQLumeManualReadGlobal(s,global,exists))
   {
      MQLumeManualFailClosed(s,"STATE SYNC FAILED - entries paused; retry CANCEL");
      return true;
   }
   if(!exists && s.epoch!=0.0)
   {
      if(!MQLumeManualReadDisk(s,disk,disk_exists) || !MQLumeManualReadGlobal(s,global,exists))
      {
         MQLumeManualFailClosed(s,"STATE SYNC FAILED - entries paused; retry CANCEL");
         return true;
      }
      global=MQLumeManualLatestEpoch(disk,global);
   }
   MQLumeManualApplyEpoch(s,global);
   return s.paused;
}

bool MQLumeManualSaveCommand(MQLumeManualState &s,const bool pause)
{
   if(s.tester)
   {
      s.epoch=(MathAbs(s.epoch)+1.0)*(pause ? 1.0 : -1.0);
      s.state_error=false;
      return true;
   }
   if(StringLen(s.key)!=62) return false;
   FolderCreate("MQLumeManualControls421");
   int lock=FileOpen(MQLumeManualPath(s,".lck"),FILE_READ|FILE_WRITE|FILE_BIN);
   if(lock==INVALID_HANDLE) return false;
   double disk=0,global=0,latest=0;
   bool disk_exists=false,global_exists=false;
   bool readable=MQLumeManualReadDisk(s,disk,disk_exists) && MQLumeManualReadGlobal(s,global,global_exists);
   bool permit=readable || pause;
   if(readable) latest=MQLumeManualLatestEpoch(disk,global);
   else if(pause)
   {
      latest=s.epoch;
      if(GlobalVariableGet(s.key,global) && MQLumeManualValidEpoch(global) && MathAbs(global)>MathAbs(latest))
         latest=global;
   }
   double next=MathMax(MathAbs(latest),MathAbs(s.epoch))+1.0;
   bool saved=false;
   if(permit && MQLumeManualValidEpoch(next) && GlobalVariableSet(s.key,next)!=0)
   {
      s.epoch=next;
      double desired=pause ? next : -next;
      if(MQLumeManualWriteDisk(s,desired) && GlobalVariableSet(s.key,desired)!=0)
      {
         s.epoch=desired;
         saved=true;
      }
      else
      {
         GlobalVariableSet(s.key,next);
         MQLumeManualWriteDisk(s,next);
      }
   }
   GlobalVariablesFlush();
   FileClose(lock);
   return saved;
}

void MQLumeManualSetPendingSnapshot(MQLumeManualState &s,const ulong &tickets[],const bool ok)
{
   MQLumeManualClearPending(s);
   int count=ArraySize(tickets);
   s.snapshot_failed=!ok;
   if(ok && ArrayResize(s.pending_tickets,count)==count)
   {
      if(count==0 || ArrayCopy(s.pending_tickets,tickets)==count) return;
   }
   s.snapshot_failed=true;
   s.message="PENDING SNAPSHOT FAILED - entries remain paused";
}

bool MQLumeManualCancelClick(MQLumeManualState &s,const ulong now)
{
   if(s.cancel_deadline==0 || s.cancel_deadline<now)
   {
      s.cancel_deadline=now+5000;
      s.message="CONFIRM CANCEL - press again within 5 seconds to pause entries and delete pending orders";
      return false;
   }
   if(!s.initialized) return false;
   s.cancel_deadline=0; s.paused=true; s.cleanup_authorized=false;
   if(!MQLumeManualSaveCommand(s,true))
   {
      MQLumeManualFailClosed(s,"SAVE FAILED - entries paused locally; press CANCEL to retry");
      return false;
   }
   s.cleanup_authorized=true; s.state_error=false;
   s.cancelled=0; s.filled=0; s.other=0; s.retries=0;
   MQLumeManualClearPending(s);
   s.needs_snapshot=true;
   s.message="ENTRIES PAUSED - pending cleanup queued; positions protected";
   return true;
}

bool MQLumeManualCanCleanup(MQLumeManualState &s,const ulong now)
{
   if(!MQLumeManualSync(s) || s.state_error) return false;
   if(!s.cleanup_authorized)
   {
      if(now<s.verify_after) return false;
      s.verify_after=now+1000;
      if(s.tester) s.cleanup_authorized=s.epoch>0.0;
      else
      {
         double disk=0; bool exists=false;
         s.cleanup_authorized=MQLumeManualReadDisk(s,disk,exists) && exists && disk>0.0 && disk==s.epoch;
      }
   }
   if(!s.cleanup_authorized) return false;
   bool any=false;
   for(int i=0;i<ArraySize(s.pending_tickets);i++) if(s.pending_tickets[i]!=0) {any=true;break;}
   if(!any || s.snapshot_failed) s.needs_snapshot=true;
   return true;
}

ulong MQLumeManualPendingTicket(const MQLumeManualState &s,const int index)
{
   if(index<0 || index>=ArraySize(s.pending_tickets)) return 0;
   return s.pending_tickets[index];
}

enum MQLumeManualPendingResult
{
   MQLUME_PENDING_RECOGNIZED=0,
   MQLUME_PENDING_CANCELLED=1,
   MQLUME_PENDING_FILLED=2,
   MQLUME_PENDING_EXPIRED=3,
   MQLUME_PENDING_UNRESOLVED=4
};

void MQLumeManualRetirePending(MQLumeManualState &s,const int index,const MQLumeManualPendingResult status)
{
   if(index<0 || index>=ArraySize(s.pending_tickets) || s.pending_tickets[index]==0 || status==MQLUME_PENDING_RECOGNIZED) return;
   s.pending_tickets[index]=0;
   if(status==MQLUME_PENDING_CANCELLED) s.cancelled++;
   else if(status==MQLUME_PENDING_FILLED) s.filled++;
   else s.other++;
}

bool MQLumeManualResume(MQLumeManualState &s,const bool snapshot_ok,const int current_pending_count,
                    const bool cleanup_complete)
{
   if(!s.initialized) return false;
   s.cancel_deadline=0;
   MQLumeManualSync(s);
   if(!snapshot_ok)
   {
      s.message="PENDING SNAPSHOT FAILED - resume refused";
      return false;
   }
   if(current_pending_count>0)
   {
      if(s.paused) s.needs_snapshot=true;
      s.message="STILL "+(string)current_pending_count+" PENDING - WAIT / RETRY CANCEL";
      return false;
   }
   if(!cleanup_complete)
   {
      s.message="PENDING CLEANUP NOT FINISHED - WAIT / RETRY CANCEL";
      return false;
   }
   if(!MQLumeManualSaveCommand(s,false))
   {
      MQLumeManualFailClosed(s,"RESUME SAVE FAILED - entries remain paused; retry RESUME");
      return false;
   }
   s.paused=false; s.cleanup_authorized=false; s.state_error=false; s.snapshot_failed=false;
   MQLumeManualClearPending(s);
   s.message="ENTRIES ENABLED - next normal signal; all guards apply";
   return true;
}

void MQLumeManualExpireCloseConfirmation(MQLumeManualState &s,const ulong now)
{
   if(s.close_deadline!=0 && now>=s.close_deadline)
   {
      s.close_deadline=0;
      s.close_message="Confirmation expired. No close command. Pending/pause unchanged.";
   }
}

enum MQLumeCloseClickResult
{
   MQLUME_CLOSE_CLICK_IGNORED=0,
   MQLUME_CLOSE_CONFIRMATION_REQUESTED=1,
   MQLUME_CLOSE_CONFIRMED=2
};

MQLumeCloseClickResult MQLumeManualCloseClick(MQLumeManualState &s,const bool enabled,const ulong now)
{
   if(!enabled) return MQLUME_CLOSE_CLICK_IGNORED;
   if(s.close_click_seen && now-s.close_last_click<250) return MQLUME_CLOSE_CLICK_IGNORED;
   s.close_click_seen=true; s.close_last_click=now;
   MQLumeManualExpireCloseConfirmation(s,now);
   if(s.close_remaining>0)
   {
      s.close_message="Close already queued; no additional trades captured. Pending/pause unchanged.";
      return MQLUME_CLOSE_CLICK_IGNORED;
   }
   if(s.close_deadline==0)
   {
      s.close_deadline=now+5000;
      s.close_message="CONFIRM CLOSE - press again within 5 seconds to close recognized open trades";
      return MQLUME_CLOSE_CONFIRMATION_REQUESTED;
   }
   s.close_deadline=0;
   return MQLUME_CLOSE_CONFIRMED;
}

bool MQLumeManualQueueClose(MQLumeManualState &s,const ulong &identifiers[],const bool snapshot_ok)
{
   if(s.close_remaining>0) return false;
   ulong unique[64];
   int count=0;
   for(int i=0;snapshot_ok && i<ArraySize(identifiers);i++)
   {
      ulong identifier=identifiers[i];
      bool duplicate=false;
      for(int j=0;j<count;j++) if(unique[j]==identifier) {duplicate=true;break;}
      if(duplicate) continue;
      if(count>=64)
      {
         s.close_message="Snapshot failed: more than 64 recognized trades. Nothing queued.";
         return false;
      }
      unique[count++]=identifier;
   }
   if(!snapshot_ok)
   {
      s.close_message="Snapshot failed. Nothing queued. Pending/pause unchanged.";
      return false;
   }
   s.close_size=count; s.close_remaining=count; s.close_finished=0;
   s.close_retries=0; s.close_delayed=0;
   for(int i=0;i<count;i++)
   {
      s.close_items[i].identifier=unique[i];
      s.close_items[i].armed=false; s.close_items[i].done=false; s.close_items[i].missing=false;
      s.close_items[i].missing_since=0; s.close_items[i].next_arm=0;
   }
   s.close_message=count==0 ? "No recognized open trades. Pending/pause unchanged." :
      "Close queued: "+(string)count+" captured trades (winners/losers). Pending/pause unchanged.";
   return true;
}

bool MQLumeManualObserveClose(MQLumeManualState &s,const int index,const bool recognized_present,
                         const bool validation_safety,const ulong now)
{
   if(index<0 || index>=s.close_size || s.close_items[index].done || validation_safety) return false;
   if(!recognized_present)
   {
      if(!s.close_items[index].missing)
      {
         s.close_items[index].missing=true;
         s.close_items[index].missing_since=now;
      }
      else if(now-s.close_items[index].missing_since>=1000)
      {
         s.close_items[index].done=true;
         s.close_finished++;
         s.close_remaining--;
      }
      return false;
   }
   s.close_items[index].missing=false;
   s.close_items[index].missing_since=0;
   return !s.close_items[index].armed && now>=s.close_items[index].next_arm;
}

void MQLumeManualCloseArmResult(MQLumeManualState &s,const int index,const bool accepted,const ulong now)
{
   if(index<0 || index>=s.close_size || s.close_items[index].done) return;
   s.close_items[index].armed=accepted;
   s.close_items[index].next_arm=now+1000;
}

void MQLumeManualCloseLostIntent(MQLumeManualState &s,const int index)
{
   if(index>=0 && index<s.close_size && !s.close_items[index].done) s.close_items[index].armed=false;
}

void MQLumeManualCloseStatus(MQLumeManualState &s,const bool validation_safety)
{
   if(s.close_size==0) return;
   if(validation_safety && s.close_remaining>0)
      s.close_message="Close queued; validation safety mode blocks arming. Pending/pause unchanged.";
   else if(s.close_remaining==0)
      s.close_message="Snapshot complete: trades closed or outside scope. Pending/pause unchanged; normal entry rules apply.";
   else if(s.close_retries>0 || s.close_delayed>0)
      s.close_message="CLOSE RETRY: "+(string)s.close_retries+" not armed; "+(string)s.close_delayed+" delayed";
   else
      s.close_message="Closing captured trades: "+(string)s.close_remaining+" remain. Algo/broker limits may delay execution.";
}


struct MQLumeTelemetryDeal
{
   ulong ticket,position,order;
   long timeMsc;
   int module,side;
   ENUM_DEAL_ENTRY entry;
   double volume,price,profit,swap,fees,requested;
   bool orderAvailable;
};

struct MQLumeSlippageStats
{
   int count;
   double mean,median,p95,maximum,minimum;
};

struct MQLumeClosedExecution
{
   ulong position,cycle;
   int module,side;
   datetime opened,closed;
   double entry,exit,total,cost,entryVolume,exitVolume;
   bool entryValid,exitValid,valid;
};

struct MQLumeTelemetryState
{
   bool netDirty,executionDirty,netReady,executionReady,incomplete;
   ulong lastAttempt,nextNetRefresh,nextExecutionRefresh,settleUntil;
   int mixedExits,closedCount,gradedCount;
   double net[9];
   int wins[9],losses[9];
   MQLumeSlippageStats entries,exits;
   double meanEntry,meanExit,meanTotal,p95Total;
   bool latestValid;
   double latestSlippage,latestCost;
   MQLumeClosedExecution latest[10];
   int latestCount;
   string lastSummary;
};

struct MQLumeTelemetryPosition
{
   ulong identity,cycle;
   int owner;
   double volume,fees;
};

struct MQLumeExecutionFillGroup
{
   ulong order,position,cycle,fallbackDeal;
   int side,module;
   datetime first,last;
   double requested,volume,weightedPrice;
};

void MQLumeResetTelemetry(MQLumeTelemetryState &state)
{
   ZeroMemory(state);
   state.netDirty=true;
   state.executionDirty=true;
}

void MQLumeMarkTelemetryDirty(MQLumeTelemetryState &state,const MqlTradeTransaction &transaction,
                          const string symbol)
{
   if(transaction.symbol!="" && transaction.symbol!=symbol) return;
   if(transaction.type!=TRADE_TRANSACTION_HISTORY_ADD &&
      transaction.type!=TRADE_TRANSACTION_HISTORY_UPDATE &&
      transaction.type!=TRADE_TRANSACTION_HISTORY_DELETE &&
      transaction.type!=TRADE_TRANSACTION_DEAL_ADD &&
      transaction.type!=TRADE_TRANSACTION_DEAL_UPDATE &&
      transaction.type!=TRADE_TRANSACTION_DEAL_DELETE) return;
   state.netDirty=true;
   state.executionDirty=true;
   state.nextExecutionRefresh=0;
   state.settleUntil=GetTickCount64()+10000;
}

bool MQLumeTelemetryBefore(const MQLumeTelemetryDeal &left,const MQLumeTelemetryDeal &right)
{
   return left.timeMsc<right.timeMsc || (left.timeMsc==right.timeMsc && left.ticket<right.ticket);
}

void MQLumeSortTelemetryDeals(MQLumeTelemetryDeal &deals[],const int first,const int last)
{
   int i=first,j=last;
   MQLumeTelemetryDeal pivot=deals[first+(last-first)/2];
   while(i<=j)
   {
      while(MQLumeTelemetryBefore(deals[i],pivot)) i++;
      while(MQLumeTelemetryBefore(pivot,deals[j])) j--;
      if(i<=j)
      {
         MQLumeTelemetryDeal temporary=deals[i]; deals[i]=deals[j]; deals[j]=temporary;
         i++; j--;
      }
   }
   if(first<j) MQLumeSortTelemetryDeals(deals,first,j);
   if(i<last) MQLumeSortTelemetryDeals(deals,i,last);
}

bool MQLumeLoadTelemetryDeals(const MQLumeTradeContext &context,MQLumeTelemetryDeal &deals[])
{
   const int total=HistoryDealsTotal();
   if(ArrayResize(deals,total)!=total) return false;
   int count=0;
   for(int i=0;i<total;i++)
   {
      ulong ticket=HistoryDealGetTicket(i);
      if(ticket==0) return false;
      if(HistoryDealGetString(ticket,DEAL_SYMBOL)!=context.symbol) continue;
      ENUM_DEAL_TYPE type=(ENUM_DEAL_TYPE)HistoryDealGetInteger(ticket,DEAL_TYPE);
      if(type!=DEAL_TYPE_BUY && type!=DEAL_TYPE_SELL) continue;
      MQLumeTelemetryDeal deal; ZeroMemory(deal);
      deal.ticket=ticket;
      deal.position=(ulong)HistoryDealGetInteger(ticket,DEAL_POSITION_ID);
      deal.order=(ulong)HistoryDealGetInteger(ticket,DEAL_ORDER);
      deal.timeMsc=HistoryDealGetInteger(ticket,DEAL_TIME_MSC);
      if(deal.timeMsc<=0) deal.timeMsc=HistoryDealGetInteger(ticket,DEAL_TIME)*1000;
      deal.module=MQLumeRecognizeMagic(HistoryDealGetInteger(ticket,DEAL_MAGIC),context.currentBase,
                                  context.previousBase,context.legacyBase,context.quickSetup,context.enabled);
      deal.side=type==DEAL_TYPE_BUY?1:-1;
      deal.entry=(ENUM_DEAL_ENTRY)HistoryDealGetInteger(ticket,DEAL_ENTRY);
      deal.volume=HistoryDealGetDouble(ticket,DEAL_VOLUME);
      deal.price=HistoryDealGetDouble(ticket,DEAL_PRICE);
      deal.profit=HistoryDealGetDouble(ticket,DEAL_PROFIT);
      deal.swap=HistoryDealGetDouble(ticket,DEAL_SWAP);
      deal.fees=HistoryDealGetDouble(ticket,DEAL_COMMISSION)+HistoryDealGetDouble(ticket,DEAL_FEE);
      // Ticket getters preserve the selected history lists; HistoryDealSelect would reset them.
      deal.orderAvailable=deal.order!=0 && HistoryOrderGetString(deal.order,ORDER_SYMBOL)==context.symbol;
      if(deal.orderAvailable && deal.entry!=DEAL_ENTRY_OUT_BY &&
         HistoryOrderGetInteger(deal.order,ORDER_TYPE)!=ORDER_TYPE_CLOSE_BY)
         deal.requested=HistoryOrderGetDouble(deal.order,ORDER_PRICE_OPEN);
      deals[count++]=deal;
   }
   if(HistoryDealsTotal()!=total) return false;
   if(ArrayResize(deals,count)!=count) return false;
   if(count>1) MQLumeSortTelemetryDeals(deals,0,count-1);
   return true;
}

uint MQLumeTelemetryHash(const ulong key)
{
   ulong mixed=key^(key>>33);
   mixed*=0xff51afd7ed558ccd;
   mixed^=mixed>>33;
   return (uint)(mixed^(mixed>>32));
}

bool MQLumeCreateTelemetryIndex(const int records,int &slots[])
{
   int capacity=16;
   while(capacity<records && capacity<536870912) capacity*=2;
   if(capacity<records || capacity>536870912) return false;
   capacity*=2;
   if(ArrayResize(slots,capacity)!=capacity) return false;
   ArrayInitialize(slots,-1);
   return true;
}

int MQLumeTelemetryPositionIndex(const ulong identity,MQLumeTelemetryPosition &positions[],int &used,int &slots[])
{
   int mask=ArraySize(slots)-1,slot=(int)(MQLumeTelemetryHash(identity)&(uint)mask);
   while(slots[slot]>=0)
   {
      int index=slots[slot];
      if(positions[index].identity==identity) return index;
      slot=(slot+1)&mask;
   }
   if(used>=ArraySize(positions)) return -1;
   int index=used++;
   ZeroMemory(positions[index]); positions[index].identity=identity; positions[index].owner=-1;
   slots[slot]=index;
   return index;
}

bool MQLumeCalculateRealizedNet(const MQLumeTelemetryDeal &deals[],double &net[],int &wins[],int &losses[],int &mixed)
{
   MQLumeTelemetryPosition positions[]; int slots[],used=0;
   int count=ArraySize(deals);
   if(ArrayResize(positions,count)!=count || !MQLumeCreateTelemetryIndex(count,slots)) return false;
   ArrayInitialize(net,0.0); ArrayInitialize(wins,0); ArrayInitialize(losses,0); mixed=0;
   const double epsilon=VOLUME_COMPARISON_TOLERANCE;
   for(int i=0;i<count;i++)
   {
      MQLumeTelemetryDeal deal=deals[i];
      if(deal.position==0 || deal.volume<=0.0) continue;
      if(deal.entry<DEAL_ENTRY_IN || deal.entry>DEAL_ENTRY_OUT_BY) continue;
      int index=MQLumeTelemetryPositionIndex(deal.position,positions,used,slots);
      if(index<0) return false;
      MQLumeTelemetryPosition position=positions[index];
      if(deal.entry==DEAL_ENTRY_IN)
      {
         if(position.volume<=epsilon) position.owner=deal.module;
         else if(position.owner!=deal.module) position.owner=-2;
         position.volume+=deal.volume;
         position.fees+=deal.fees;
      }
      else if(position.volume>epsilon &&
              (deal.entry==DEAL_ENTRY_INOUT || deal.volume<=position.volume+epsilon))
      {
         int owner=position.owner;
         double matched=MathMin(deal.volume,position.volume);
         double entryFees=position.fees*matched/position.volume;
         double exitFees=deal.fees*matched/deal.volume;
         position.volume-=matched;
         position.fees-=entryFees;
         if(position.volume<=epsilon)
         {
            position.owner=-1; position.volume=0.0; position.fees=0.0;
         }
         if(deal.entry==DEAL_ENTRY_INOUT && matched+epsilon<deal.volume)
         {
            position.owner=deal.module;
            position.volume=deal.volume-matched;
            position.fees=deal.fees-exitFees;
         }
         if(owner==-2) mixed++;
         if(owner>=0 && owner<9)
         {
            double realized=exitFees+entryFees+deal.profit+deal.swap;
            net[owner]+=realized;
            if(realized>=0.0) wins[owner]++; else losses[owner]++;
         }
      }
      positions[index]=position;
   }
   return true;
}

bool MQLumeAddExecutionFill(MQLumeExecutionFillGroup &groups[],int &used,int &slots[],
                        const MQLumeTelemetryDeal &deal,const ulong cycle,const int owner,const double volume)
{
   ulong cycleKey=cycle==0?deal.position:cycle;
   ulong orderKey=deal.order==0?deal.ticket:deal.order;
   int mask=ArraySize(slots)-1;
   uint hash=MQLumeTelemetryHash(cycleKey)^MQLumeTelemetryHash(deal.position)^MQLumeTelemetryHash(orderKey);
   int slot=(int)(hash&(uint)mask);
   while(slots[slot]>=0)
   {
      int index=slots[slot];
      if(groups[index].cycle==cycleKey && groups[index].position==deal.position &&
         groups[index].order==deal.order &&
         (deal.order!=0 || groups[index].fallbackDeal==deal.ticket)) break;
      slot=(slot+1)&mask;
   }
   int index=slots[slot];
   if(index<0)
   {
      if(used>=ArraySize(groups)) return false;
      index=used++; slots[slot]=index;
      ZeroMemory(groups[index]);
      groups[index].order=deal.order; groups[index].position=deal.position;
      groups[index].cycle=cycleKey; groups[index].fallbackDeal=deal.ticket;
      groups[index].side=deal.side; groups[index].module=owner;
      groups[index].first=(datetime)(deal.timeMsc/1000); groups[index].last=groups[index].first;
      groups[index].requested=deal.requested;
   }
   if(deal.requested<=0.0 || deal.price<=0.0) groups[index].requested=0.0;
   datetime time=(datetime)(deal.timeMsc/1000);
   groups[index].first=MathMin(groups[index].first,time);
   groups[index].last=MathMax(groups[index].last,time);
   groups[index].volume+=volume;
   groups[index].weightedPrice+=deal.price*volume;
   return true;
}

bool MQLumeExecutionGroupValid(const MQLumeExecutionFillGroup &group)
{
   return group.requested>0.0 && group.volume>0.0 && group.weightedPrice>0.0;
}

double MQLumeExecutionGroupSlippage(const MQLumeExecutionFillGroup &group)
{
   if(!MQLumeExecutionGroupValid(group)) return 0.0;
   double average=group.weightedPrice/group.volume;
   return group.side>0 ? average-group.requested : group.requested-average;
}

void MQLumeCalculateSlippageStats(double &values[],MQLumeSlippageStats &stats)
{
   ZeroMemory(stats); stats.count=ArraySize(values);
   if(stats.count==0) return;
   for(int i=0;i<stats.count;i++) stats.mean+=values[i];
   stats.mean/=stats.count;
   ArraySort(values);
   stats.minimum=values[0]; stats.maximum=values[stats.count-1];
   stats.median=(stats.count%2==0) ?
      (values[stats.count/2-1]+values[stats.count/2])*0.5 : values[stats.count/2];
   int rank=MathMax(0,MathMin(stats.count-1,(int)MathCeil(stats.count*0.95)-1));
   stats.p95=values[rank];
}

int MQLumeTelemetryCycleOwner(const ulong cycle,const MQLumeTelemetryPosition &cycles[],const int &slots[])
{
   int mask=ArraySize(slots)-1,slot=(int)(MQLumeTelemetryHash(cycle)&(uint)mask);
   while(slots[slot]>=0)
   {
      int index=slots[slot];
      if(cycles[index].identity==cycle) return cycles[index].owner;
      slot=(slot+1)&mask;
   }
   return -1;
}

bool MQLumeExecutionSamples(MQLumeExecutionFillGroup &groups[],int &used,const MQLumeTelemetryPosition &cycles[],
                        const int &cycleSlots[],MQLumeSlippageStats &stats)
{
   double samples[];
   if(ArrayResize(samples,used)!=used) return false;
   int retained=0,count=0;
   for(int i=0;i<used;i++)
   {
      int owner=MQLumeTelemetryCycleOwner(groups[i].cycle,cycles,cycleSlots);
      if(owner<0) continue;
      groups[i].module=owner;
      if(MQLumeExecutionGroupValid(groups[i])) samples[count++]=MQLumeExecutionGroupSlippage(groups[i]);
      if(retained!=i) groups[retained]=groups[i];
      retained++;
   }
   used=retained;
   if(ArrayResize(samples,count)!=count) return false;
   MQLumeCalculateSlippageStats(samples,stats);
   return true;
}

int MQLumeClosedExecutionIndex(const ulong cycle,MQLumeClosedExecution &closed[],int &used,int &slots[])
{
   int mask=ArraySize(slots)-1,slot=(int)(MQLumeTelemetryHash(cycle)&(uint)mask);
   while(slots[slot]>=0)
   {
      int index=slots[slot];
      if(closed[index].cycle==cycle) return index;
      slot=(slot+1)&mask;
   }
   if(used>=ArraySize(closed)) return -1;
   int index=used++; slots[slot]=index;
   ZeroMemory(closed[index]); closed[index].cycle=cycle;
   closed[index].entryValid=true; closed[index].exitValid=true;
   return index;
}

bool MQLumeCalculateExecutionHistory(const MQLumeTelemetryDeal &deals[],const double tickSize,
                                 const double tickValue,MQLumeTelemetryState &state)
{
   int count=ArraySize(deals);
   MQLumeTelemetryPosition positions[],cycles[];
   MQLumeExecutionFillGroup entries[],exits[];
   int positionSlots[],cycleSlots[],entrySlots[],exitSlots[];
   int positionsUsed=0,cyclesUsed=0,entriesUsed=0,exitsUsed=0;
   if(ArrayResize(positions,count)!=count || ArrayResize(cycles,count)!=count ||
      ArrayResize(entries,count)!=count || ArrayResize(exits,count)!=count ||
      !MQLumeCreateTelemetryIndex(count,positionSlots) || !MQLumeCreateTelemetryIndex(count,cycleSlots) ||
      !MQLumeCreateTelemetryIndex(count,entrySlots) || !MQLumeCreateTelemetryIndex(count,exitSlots)) return false;
   bool incomplete=false;
   const double epsilon=VOLUME_COMPARISON_TOLERANCE;
   for(int i=0;i<count;i++)
   {
      MQLumeTelemetryDeal deal=deals[i];
      if(deal.position==0 || deal.volume<=0 || deal.entry<DEAL_ENTRY_IN || deal.entry>DEAL_ENTRY_OUT_BY) continue;
      int index=MQLumeTelemetryPositionIndex(deal.position,positions,positionsUsed,positionSlots);
      if(index<0) return false;
      MQLumeTelemetryPosition position=positions[index];
      if(!deal.orderAvailable && (deal.module>=0 || position.owner>=0)) incomplete=true;
      double opening=deal.entry==DEAL_ENTRY_IN?deal.volume:0.0;
      if(deal.entry!=DEAL_ENTRY_IN)
      {
         if(position.volume<=epsilon)
         {
            if(deal.module>=0) incomplete=true;
            continue;
         }
         if(deal.entry!=DEAL_ENTRY_INOUT && deal.volume>position.volume+epsilon)
         {
            incomplete=true;
            continue;
         }
         double matched=MathMin(position.volume,deal.volume);
         if(!MQLumeAddExecutionFill(exits,exitsUsed,exitSlots,deal,position.cycle,position.owner,matched)) return false;
         position.volume-=matched;
         if(position.volume<=epsilon) position.volume=0.0;
         if(deal.entry==DEAL_ENTRY_INOUT) opening=deal.volume-matched;
      }
      if(opening>epsilon)
      {
         if(position.volume<=epsilon)
         {
            position.cycle=deal.ticket; position.owner=deal.module;
            int cycle=MQLumeTelemetryPositionIndex(position.cycle,cycles,cyclesUsed,cycleSlots);
            if(cycle<0) return false;
            cycles[cycle].owner=deal.module;
         }
         else if(position.owner!=deal.module)
         {
            position.owner=-2;
            int cycle=MQLumeTelemetryPositionIndex(position.cycle,cycles,cyclesUsed,cycleSlots);
            if(cycle<0) return false;
            cycles[cycle].owner=-2;
         }
         position.volume+=opening;
         if(!MQLumeAddExecutionFill(entries,entriesUsed,entrySlots,deal,position.cycle,position.owner,opening)) return false;
      }
      positions[index]=position;
   }
   if(!MQLumeExecutionSamples(entries,entriesUsed,cycles,cycleSlots,state.entries) ||
      !MQLumeExecutionSamples(exits,exitsUsed,cycles,cycleSlots,state.exits)) return false;
   MQLumeClosedExecution closed[]; int closedSlots[],closedUsed=0;
   if(ArrayResize(closed,exitsUsed)!=exitsUsed || !MQLumeCreateTelemetryIndex(exitsUsed,closedSlots)) return false;
   double moneyPerPrice=tickSize>0.0 && tickValue>0.0?tickValue/tickSize:0.0;
   for(int i=0;i<exitsUsed;i++)
   {
      MQLumeExecutionFillGroup group=exits[i];
      int index=MQLumeClosedExecutionIndex(group.cycle,closed,closedUsed,closedSlots);
      if(index<0) return false;
      closed[index].position=group.position; closed[index].module=group.module; closed[index].side=-group.side;
      if(!MQLumeExecutionGroupValid(group)) closed[index].exitValid=false;
      double slippage=MQLumeExecutionGroupSlippage(group);
      closed[index].exit+=slippage*group.volume;
      closed[index].exitVolume+=group.volume;
      closed[index].cost+=slippage*group.volume*moneyPerPrice;
      closed[index].closed=MathMax(closed[index].closed,group.last);
   }
   int latestEntry=-1;
   for(int i=0;i<entriesUsed;i++)
   {
      MQLumeExecutionFillGroup group=entries[i];
      if(group.volume>0 && (latestEntry<0 || entries[latestEntry].last<=group.last)) latestEntry=i;
      int mask=ArraySize(closedSlots)-1,slot=(int)(MQLumeTelemetryHash(group.cycle)&(uint)mask);
      while(closedSlots[slot]>=0 && closed[closedSlots[slot]].cycle!=group.cycle) slot=(slot+1)&mask;
      int index=closedSlots[slot];
      if(index<0) continue;
      if(!MQLumeExecutionGroupValid(group)) closed[index].entryValid=false;
      double slippage=MQLumeExecutionGroupSlippage(group);
      closed[index].entry+=slippage*group.volume;
      closed[index].entryVolume+=group.volume;
      closed[index].cost+=slippage*group.volume*moneyPerPrice;
      if(closed[index].opened==0 || group.first<closed[index].opened) closed[index].opened=group.first;
      closed[index].module=group.module; closed[index].side=group.side;
   }
   state.latestValid=latestEntry>=0 && MQLumeExecutionGroupValid(entries[latestEntry]);
   state.latestSlippage=state.latestValid?MQLumeExecutionGroupSlippage(entries[latestEntry]):0.0;
   state.latestCost=state.latestValid?state.latestSlippage*entries[latestEntry].volume*moneyPerPrice:0.0;
   int retained=0;
   for(int i=0;i<closedUsed;i++)
   {
      if(closed[i].entryVolume<=0.0 || closed[i].exitVolume<=0.0 ||
         MathAbs(closed[i].entryVolume-closed[i].exitVolume)>1e-8) continue;
      closed[i].valid=closed[i].entryValid && closed[i].exitValid;
      closed[i].entry/=closed[i].entryVolume; closed[i].exit/=closed[i].exitVolume;
      closed[i].total=closed[i].entry+closed[i].exit;
      if(retained!=i) closed[retained]=closed[i];
      retained++;
   }
   // Only the first ten rows are ordered; statistics still use every completed cycle.
   for(int i=0;i<MathMin(retained,10);i++)
   {
      int newest=i;
      for(int j=i+1;j<retained;j++) if(closed[j].closed>closed[newest].closed) newest=j;
      if(newest!=i) { MQLumeClosedExecution temporary=closed[i]; closed[i]=closed[newest]; closed[newest]=temporary; }
   }
   state.closedCount=retained; state.gradedCount=0;
   state.meanEntry=0.0; state.meanExit=0.0; state.meanTotal=0.0; state.p95Total=0.0;
   double totals[];
   if(ArrayResize(totals,retained)!=retained) return false;
   for(int i=0;i<retained;i++)
   {
      if(!closed[i].valid) continue;
      state.meanEntry+=closed[i].entry; state.meanExit+=closed[i].exit; state.meanTotal+=closed[i].total;
      totals[state.gradedCount++]=closed[i].total;
   }
   if(state.gradedCount>0)
   {
      state.meanEntry/=state.gradedCount; state.meanExit/=state.gradedCount; state.meanTotal/=state.gradedCount;
      if(ArrayResize(totals,state.gradedCount)!=state.gradedCount) return false;
      ArraySort(totals);
      int rank=MathMax(0,MathMin(state.gradedCount-1,(int)MathCeil(state.gradedCount*0.95)-1));
      state.p95Total=totals[rank];
   }
   state.latestCount=MathMin(retained,10);
   for(int i=0;i<state.latestCount;i++) state.latest[i]=closed[i];
   state.incomplete=incomplete;
   return true;
}

bool MQLumeRefreshTelemetry(MQLumeTelemetryState &state,const MQLumeTradeContext &context,const bool executionEnabled)
{
   ulong now=GetTickCount64();
   if(!context.tester)
   {
      if(state.lastAttempt!=0 && now-state.lastAttempt<1000) return true;
      if(state.netDirty || state.nextNetRefresh<=now || (state.settleUntil!=0 && now<=state.settleUntil))
         state.netDirty=true;
   }
   bool executionDue=executionEnabled && !(now<state.nextExecutionRefresh &&
                      (state.nextExecutionRefresh!=0 || !state.executionDirty));
   if(!state.netDirty && !executionDue) return true;
   state.lastAttempt=now;
   datetime serverNow=TimeTradeServer();
   if(serverNow<=0) serverNow=TimeCurrent();
   if(serverNow<=0) serverNow=TimeLocal();
   if(!HistorySelect(0,serverNow+60))
   {
      if(executionDue) { state.executionReady=false; state.nextExecutionRefresh=now+30000; }
      return false;
   }
   MQLumeTelemetryDeal deals[];
   if(!MQLumeLoadTelemetryDeals(context,deals))
   {
      if(executionDue) { state.executionDirty=true; state.nextExecutionRefresh=now+1000; }
      return false;
   }
   bool success=true;
   if(state.netDirty)
   {
      double net[9]; int wins[9],losses[9],mixed=0;
      if(MQLumeCalculateRealizedNet(deals,net,wins,losses,mixed))
      {
         for(int i=0;i<9;i++) { state.net[i]=net[i]; state.wins[i]=wins[i]; state.losses[i]=losses[i]; }
         if(mixed>0 && mixed!=state.mixedExits)
            Print("MQLume dashboard | mixed-owner netting exits excluded=",mixed,
                  " | separate strategy attribution is unavailable for combined positions");
         state.mixedExits=mixed; state.netDirty=false; state.netReady=true; state.nextNetRefresh=now+30000;
      }
      else success=false;
   }
   if(executionDue)
   {
      double tickSize=SymbolInfoDouble(context.symbol,SYMBOL_TRADE_TICK_SIZE);
      double tickValue=SymbolInfoDouble(context.symbol,SYMBOL_TRADE_TICK_VALUE_LOSS);
      if(tickValue<=0.0) tickValue=SymbolInfoDouble(context.symbol,SYMBOL_TRADE_TICK_VALUE);
      MQLumeTelemetryState candidate=state;
      if(MQLumeCalculateExecutionHistory(deals,tickSize,tickValue,candidate))
      {
         state=candidate; state.executionReady=true; state.executionDirty=state.incomplete;
         state.nextExecutionRefresh=GetTickCount64()+30000;
         string summary=StringFormat("MQLume execution quality | broker=%s | entry measured=%d avg=%.5f p95=%.5f | exit measured=%d avg=%.5f p95=%.5f | closed trades=%d measured=%d round-trip avg=%s rating=%s",
            AccountInfoString(ACCOUNT_COMPANY),state.entries.count,state.entries.mean,state.entries.p95,
            state.exits.count,state.exits.mean,state.exits.p95,state.closedCount,state.gradedCount,
            state.gradedCount>0?DoubleToString(state.meanTotal,5):"N/D",
            state.gradedCount>0?MQLumeExecutionGrade(state.meanTotal,true):"N/D");
         if(summary!=state.lastSummary) { Print(summary); state.lastSummary=summary; }
      }
      else { state.executionDirty=true; state.nextExecutionRefresh=GetTickCount64()+1000; success=false; }
   }
   return success;
}

string MQLumeExecutionGrade(const double slippage,const bool roundTrip)
{
   double scale=roundTrip?2.0:1.0;
   if(slippage<-0.005*scale) return "PRICE IMPROVEMENT";
   if(slippage<=ExecutionExcellentMax*scale) return "EXCELLENT";
   if(slippage<=ExecutionGoodMax*scale) return "GOOD";
   if(slippage<=ExecutionNormalMax*scale) return "NORMAL";
   if(slippage<=ExecutionPoorMax*scale) return "POOR";
   return "BAD";
}

string MQLumeExecutionGradeLabel(const string grade,const bool compact=false)
{
   if(grade=="PRICE IMPROVEMENT") return compact?"S  BEST":"S  IMPROVED";
   if(grade=="EXCELLENT") return compact?"A+  EXC":"A+  EXCELLENT";
   if(grade=="GOOD") return "A  GOOD";
   if(grade=="NORMAL") return "B  NORMAL";
   if(grade=="POOR") return "C  POOR";
   if(grade=="BAD") return "D  BAD";
   return grade;
}

color MQLumeExecutionGradeColor(const string grade)
{
   if(grade=="PRICE IMPROVEMENT" || grade=="EXCELLENT") return PANEL_SUCCESS_COLOR;
   if(grade=="GOOD") return PANEL_CONTROL_COLOR;
   if(grade=="NORMAL") return PANEL_ACCENT_COLOR;
   if(grade=="POOR") return PANEL_WARNING_COLOR;
   if(grade=="BAD") return PANEL_ERROR_COLOR;
   return PANEL_MUTED_COLOR;
}

string MQLumeSlippageText(const double value)
{
   return (value>1e-7?"+":"")+DoubleToString(value,2);
}

string MQLumeExecutionCostText(const double cost)
{
   if(cost>0.004) return "-"+DoubleToString(cost,2);
   if(cost<-.004) return "+"+DoubleToString(-cost,2);
   return "0.00";
}

void MQLumeApplyTelemetryPanel(const MQLumeTelemetryState &state,MQLumePanelSnapshot &view)
{
   const color positive=PANEL_SUCCESS_COLOR,negative=PANEL_ERROR_COLOR,muted=PANEL_MUTED_COLOR;
   double realized=0.0;
   for(int i=0;i<9;i++)
   {
      realized+=state.net[i];
      view.modules[i].net=DoubleToString(state.net[i],2);
      view.modules[i].net_ink=state.net[i]>=0?positive:negative;
   }
   view.information[0].value=state.netReady?DoubleToString(realized,2):"--";
   view.information[0].ink=realized>=0?positive:negative;
   string grade=state.executionReady && state.gradedCount>0?MQLumeExecutionGrade(state.meanTotal,true):
                state.executionReady && state.closedCount>0?"N/D":"WAITING";
   if(!state.executionReady) view.execution_verdict="HISTORY NOT READY";
   else if(state.closedCount==0) view.execution_verdict="WAITING FOR FIRST CLOSED TRADE";
   else if(state.gradedCount==0) view.execution_verdict=IntegerToString(state.closedCount)+" CLOSED // SLIPPAGE N/D";
   else if(state.gradedCount<ExecutionMinimumTrades)
      view.execution_verdict="CALIBRATING "+IntegerToString(state.gradedCount)+"/"+IntegerToString(ExecutionMinimumTrades)+"  //  "+MQLumeExecutionGradeLabel(grade);
   else view.execution_verdict="BROKER  //  "+MQLumeExecutionGradeLabel(grade);
   view.execution_ink=MQLumeExecutionGradeColor(grade);
   view.execution_cards[0].label="LATEST FILL / COST "+AccountInfoString(ACCOUNT_CURRENCY);
   view.execution_cards[0].value=state.executionReady && state.latestValid?
      MQLumeSlippageText(state.latestSlippage)+" / "+MQLumeExecutionCostText(state.latestCost):(state.executionReady?"N/D":"--");
   view.execution_cards[0].ink=state.latestValid?MQLumeExecutionGradeColor(MQLumeExecutionGrade(state.latestSlippage,false)):muted;
   view.execution_cards[1].label="FILL GRADE";
   view.execution_cards[1].value=state.executionReady && state.latestValid?
      MQLumeExecutionGradeLabel(MQLumeExecutionGrade(state.latestSlippage,false)):(state.executionReady?"N/D":"WAITING");
   view.execution_cards[1].ink=view.execution_cards[0].ink;
   view.execution_cards[2].label="ROUND TRIP / P95";
   view.execution_cards[2].value=state.executionReady && state.gradedCount>0?
      MQLumeSlippageText(state.meanTotal)+" / "+MQLumeSlippageText(state.p95Total):(state.executionReady && state.closedCount>0?"N/D":"--");
   view.execution_cards[2].ink=view.execution_ink;
   view.execution_cards[3].label="BROKER / CLOSED";
   view.execution_cards[3].value=MQLumeExecutionGradeLabel(grade)+" // "+IntegerToString(state.closedCount);
   view.execution_cards[3].ink=view.execution_ink;
   const string modules[9]={"Nova","Apex","Zenith","Pulse","Eclipse","Orbit","Halo","Titan","Comet"};
   for(int i=0;i<10;i++)
   {
      if(!state.executionReady || i>=state.latestCount)
      {
         view.deals[i].closed=""; view.deals[i].module_side="";
         view.deals[i].entry="--"; view.deals[i].exit="--"; view.deals[i].total="--"; view.deals[i].grade="--";
         view.deals[i].total_ink=muted; view.deals[i].grade_ink=muted;
         continue;
      }
      MQLumeClosedExecution row=state.latest[i];
      MqlDateTime closedTime; ZeroMemory(closedTime); TimeToStruct(row.closed,closedTime);
      view.deals[i].closed=StringFormat("#%d %02d/%02d %02d:%02d",i+1,closedTime.day,closedTime.mon,closedTime.hour,closedTime.min);
      view.deals[i].module_side=(row.module>=0 && row.module<9?modules[row.module]:"UNKNOWN")+(row.side>0?" / BUY":" / SELL");
      view.deals[i].entry=row.entryValid?MQLumeSlippageText(row.entry):"N/D";
      view.deals[i].exit=row.exitValid?MQLumeSlippageText(row.exit):"N/D";
      view.deals[i].total=row.valid?MQLumeSlippageText(row.total):"N/D";
      view.deals[i].grade=row.valid?MQLumeExecutionGradeLabel(MQLumeExecutionGrade(row.total,true),true):"N/D";
      view.deals[i].grade_ink=row.valid?MQLumeExecutionGradeColor(MQLumeExecutionGrade(row.total,true)):muted;
      view.deals[i].total_ink=view.deals[i].grade_ink;
   }
   view.execution_footnote="N/D: NO REFERENCE / + WORSE, - BETTER / COST: "+AccountInfoString(ACCOUNT_CURRENCY);
}


enum MQLumeNewsOrderStatus
{
   MQLume_NEWS_STILL_PENDING=0,
   MQLume_NEWS_CANCELLED_CONFIRMED=1,
   MQLume_NEWS_FILLED_NOT_CANCELLED=2,
   MQLume_NEWS_EXPIRED_NOT_CANCELLED=3,
   MQLume_NEWS_MISSING_AWAITING_HISTORY=4
};

struct MQLumeNewsAuditTicket
{
   ulong ticket;
   MQLumeNewsOrderStatus status;
   uint last_retcode;
   int last_error;
   bool last_sent;
};

struct MQLumeNewsAuditState
{
   bool active;
   ulong next_poll_ms,last_summary_ms,ended_ms;
   string panel_status;
};

string MQLumeNewsAuditStatusName(const MQLumeNewsOrderStatus status)
{
   switch(status)
   {
      case MQLume_NEWS_STILL_PENDING: return "STILL_PENDING";
      case MQLume_NEWS_CANCELLED_CONFIRMED: return "CANCELLED_CONFIRMED";
      case MQLume_NEWS_FILLED_NOT_CANCELLED: return "FILLED_NOT_CANCELLED";
      case MQLume_NEWS_EXPIRED_NOT_CANCELLED: return "EXPIRED_NOT_CANCELLED";
   }
   return "MISSING_AWAITING_HISTORY";
}

MQLumeNewsOrderStatus MQLumeNewsAuditHistoryStatus(const long state)
{
   if(state==ORDER_STATE_CANCELED) return MQLume_NEWS_CANCELLED_CONFIRMED;
   if(state==ORDER_STATE_PARTIAL || state==ORDER_STATE_FILLED) return MQLume_NEWS_FILLED_NOT_CANCELLED;
   if(state==ORDER_STATE_EXPIRED) return MQLume_NEWS_EXPIRED_NOT_CANCELLED;
   return MQLume_NEWS_MISSING_AWAITING_HISTORY;
}

bool MQLumeNewsAuditOwnsPending(const MQLumeTradeContext &context,const string symbol,const long magic,const long type)
{
   return symbol==context.symbol && type>=ORDER_TYPE_BUY_LIMIT && type<=ORDER_TYPE_SELL_STOP_LIMIT &&
          MQLumeCurrentMagicModule(magic,context.currentBase,context.quickSetup,context.enabled)>=0;
}

bool MQLumeNewsAuditSelectedPending(const MQLumeTradeContext &context)
{
   return MQLumeNewsAuditOwnsPending(context,OrderGetString(ORDER_SYMBOL),
                                OrderGetInteger(ORDER_MAGIC),OrderGetInteger(ORDER_TYPE));
}

// A successful current-order selection does not fall through to history.
MQLumeNewsOrderStatus MQLumeNewsAuditClassify(const MQLumeTradeContext &context,const ulong ticket)
{
   if(OrderSelect(ticket))
      return MQLumeNewsAuditSelectedPending(context) ? MQLume_NEWS_STILL_PENDING : MQLume_NEWS_MISSING_AWAITING_HISTORY;
   if(!HistoryOrderSelect(ticket)) return MQLume_NEWS_MISSING_AWAITING_HISTORY;
   if(!MQLumeNewsAuditOwnsPending(context,HistoryOrderGetString(ticket,ORDER_SYMBOL),
                             HistoryOrderGetInteger(ticket,ORDER_MAGIC),
                             HistoryOrderGetInteger(ticket,ORDER_TYPE))) return MQLume_NEWS_MISSING_AWAITING_HISTORY;
   return MQLumeNewsAuditHistoryStatus(HistoryOrderGetInteger(ticket,ORDER_STATE));
}

int MQLumeNewsAuditFind(const MQLumeNewsAuditTicket &rows[],const ulong ticket)
{
   for(int i=0;i<ArraySize(rows);i++) if(rows[i].ticket==ticket) return i;
   return -1;
}

bool MQLumeNewsAuditRegister(MQLumeNewsAuditTicket &rows[],const ulong ticket)
{
   if(ticket==0 || MQLumeNewsAuditFind(rows,ticket)>=0) return true;
   int count=ArraySize(rows);
   if(count>=2048 || ArrayResize(rows,count+1)!=count+1) return false;
   rows[count].ticket=ticket;
   rows[count].status=MQLume_NEWS_STILL_PENDING;
   rows[count].last_retcode=0;
   rows[count].last_error=0;
   rows[count].last_sent=false;
   return true;
}

// Snapshot first, then register. Partial snapshots remain useful on allocation failure.
bool MQLumeNewsAuditCapture(MQLumeNewsAuditTicket &rows[],const MQLumeTradeContext &context)
{
   ulong tickets[];
   bool complete=true;
   for(int i=OrdersTotal()-1;i>=0;i--)
   {
      ulong ticket=OrderGetTicket(i);
      if(ticket==0 || !MQLumeNewsAuditSelectedPending(context)) continue;
      int count=ArraySize(tickets);
      if(ArrayResize(tickets,count+1)!=count+1) { complete=false; break; }
      tickets[count]=ticket;
   }
   for(int i=0;i<ArraySize(tickets);i++)
      if(!MQLumeNewsAuditRegister(rows,tickets[i])) complete=false;
   return complete;
}

// Returns whether the caller should capture/delete/verify, or only verify after END.
// The caller supplies the confirmed-event predicate; fail-closed health pauses do not qualify.
bool MQLumeNewsAuditDue(MQLumeNewsAuditState &state,MQLumeNewsAuditTicket &rows[],const bool confirmed,
                    const bool tester,const bool act,const ulong now_ms,const string event_name,
                    const string symbol,const long magic_base)
{
   if(tester || !act) return false;
   if(confirmed)
   {
      if(!state.active)
      {
         ArrayResize(rows,0);
         state.active=true;
         state.next_poll_ms=0;
         state.last_summary_ms=0;
         state.ended_ms=0;
         Print("MQLume news cleanup START | event=",event_name," | symbol=",symbol,
               " | magic_base=",magic_base," | scope=CURRENT_PENDING_ONLY");
      }
   }
   else
   {
      if(state.active)
      {
         state.active=false;
         state.next_poll_ms=0;
         state.ended_ms=now_ms;
         Print("MQLume news cleanup END | new_entries=REEVALUATE_ALL_GUARDS_AND_STRATEGY",
               " | old_pending_levels_not_restored=true | open_positions_unchanged=true");
      }
      if(state.ended_ms==0 || now_ms-state.ended_ms>120000)
      {
         state.panel_status="";
         return false;
      }
   }
   if(now_ms<state.next_poll_ms) return false;
   state.next_poll_ms=now_ms+1000;
   return true;
}

// Return value controls logging only. A send response never changes the status.
bool MQLumeNewsAuditRecordReceipt(MQLumeNewsAuditState &state,MQLumeNewsAuditTicket &rows[],const ulong ticket,
                              const bool sent,const uint retcode,const int error)
{
   if(!state.active) return false;
   int index=MQLumeNewsAuditFind(rows,ticket);
   if(index<0) return false;
   bool duplicate=rows[index].last_retcode==retcode && rows[index].last_error==error && rows[index].last_sent;
   rows[index].last_retcode=retcode;
   rows[index].last_error=error;
   rows[index].last_sent=sent;
   return !duplicate;
}

void MQLumeNewsAuditReceipt(MQLumeNewsAuditState &state,MQLumeNewsAuditTicket &rows[],const ulong ticket,
                        const bool sent,const uint retcode,const int error)
{
   if(MQLumeNewsAuditRecordReceipt(state,rows,ticket,sent,retcode,error))
      Print("MQLume news DELETE RESPONSE | ticket=",ticket," | sent=",sent," | retcode=",retcode,
            " | error=",error," | awaiting_order_history=true");
}

string MQLumeNewsAuditWaitReason(MQLumeTradeContext &context,const MQLumeExecutionState &execution,
                             MQLumeExecutionHooks &hooks,const ulong ticket)
{
   if(ticket==0) return "NONE";
   if(!OrderSelect(ticket) || !MQLumeNewsAuditSelectedPending(context)) return "AWAITING_HISTORY";
   if(!hooks.AllowTrade(context)) return "TRADING_PERMISSION_OR_CONNECTION";
   datetime now=MQLumeBrokerNow();
   if(!MQLumeSessionAllowsDelete(context.symbol,now)) return "BROKER_SESSION_CLOSED";
   long type=OrderGetInteger(ORDER_TYPE);
   if(type==ORDER_TYPE_BUY_STOP || type==ORDER_TYPE_SELL_STOP)
   {
      if(!context.hasCachedTick) context.hasCachedTick=SymbolInfoTick(context.symbol,context.cachedTick);
      if(context.hasCachedTick)
      {
         double quote=type==ORDER_TYPE_BUY_STOP ? context.cachedTick.ask : context.cachedTick.bid;
         double freeze=(double)SymbolInfoInteger(context.symbol,SYMBOL_TRADE_FREEZE_LEVEL)*context.point+context.point;
         if(MathAbs(OrderGetDouble(ORDER_PRICE_OPEN)-quote)<=freeze) return "WITHIN_BROKER_FREEZE_DISTANCE";
      }
   }
   if(MQLumeBrokerNow()<execution.deleteNext || now<execution.laneUntil[MQLume_DELETE_LANE]) return "RETRY_COOLDOWN";
   return "AWAITING_BROKER_CONFIRMATION";
}

void MQLumeNewsAuditVerify(MQLumeNewsAuditState &state,MQLumeNewsAuditTicket &rows[],MQLumeTradeContext &context,
                       const MQLumeExecutionState &execution,MQLumeExecutionHooks &hooks,
                       const bool incomplete,const ulong now_ms)
{
   int pending=0,cancelled=0,filled=0,expired=0,unknown=0;
   ulong residual=0;
   bool changed=false;
   for(int i=0;i<ArraySize(rows);i++)
   {
      if(rows[i].status==MQLume_NEWS_STILL_PENDING || rows[i].status==MQLume_NEWS_MISSING_AWAITING_HISTORY)
      {
         MQLumeNewsOrderStatus status=MQLumeNewsAuditClassify(context,rows[i].ticket);
         if(status!=rows[i].status)
         {
            rows[i].status=status;
            changed=true;
            Print("MQLume news ORDER STATUS | ticket=",rows[i].ticket," | state=",MQLumeNewsAuditStatusName(status),
                  " | last_retcode=",rows[i].last_retcode," | cancellation_is_not_inferred_from_disappearance=true");
         }
      }
      switch(rows[i].status)
      {
         case MQLume_NEWS_STILL_PENDING: pending++; residual=rows[i].ticket; break;
         case MQLume_NEWS_CANCELLED_CONFIRMED: cancelled++; break;
         case MQLume_NEWS_FILLED_NOT_CANCELLED: filled++; break;
         case MQLume_NEWS_EXPIRED_NOT_CANCELLED: expired++; break;
         default: unknown++;
      }
   }
   state.panel_status="";
   if(state.active)
   {
      if(incomplete) state.panel_status="NEWS // AUDIT INCOMPLETE - CHECK EXPERTS";
      else if(pending>0) state.panel_status="NEWS // PENDING LEFT: "+IntegerToString(pending);
      else if(unknown>0) state.panel_status="NEWS // VERIFYING ORDER HISTORY";
      else state.panel_status="NEWS // PENDING BOOK CLEAR";
   }
   if(changed || state.last_summary_ms==0 || now_ms-state.last_summary_ms>=30000)
   {
      string reason=MQLumeNewsAuditWaitReason(context,execution,hooks,residual);
      Print("MQLume news cleanup VERIFIED | active=",state.active," | cancelled=",cancelled,
            " | filled=",filled," | expired=",expired," | pending=",pending," | unknown=",unknown,
            " | audit_incomplete=",incomplete," | residual_ticket=",residual," | wait_reason=",reason,
            " | retry_while_confirmed_pause=true | closes_positions=false");
      state.last_summary_ms=now_ms;
   }
}


struct MQLumePendingReview
{
   ulong ticket;
   int module;
   ENUM_ORDER_TYPE type;
   datetime nextAttempt;
};

struct MQLumeLotGrowthState
{
   string prefix;
   double baseline,peak,lots;
   bool enabled,persistent,dirty,sizingReady;
   double lastAccountValue;
   datetime nextSave,nextTouch;
};

struct MQLumeEngineState
{
   bool initialized,worker,timer,closing,tradeAllowed,quoteValid;
   bool propAllowed,dailyAllowed,sessionAllowed,paused;
   bool newsBlocked,hoursAllowed,weekendBlocked,upgradePending;
   datetime upgradeLog;
   bool pendingDirty,validationComplete,validationOpened,volumeSpecificationValid,entryBudgetDeferred;
   datetime validationAttempt;
   long tickSequence,spreadSequence,spreadNextMsc;
   ulong spreadLastTicket,spreadAttempts,spreadCancelled,spreadFilled,spreadOther,spreadRetries;
   datetime moduleBars[9],lastPendingReview,nextPendingExpiry;
   ulong acceptedSignals,primaryRejects,consensusRejects,modelFailures;
   ulong moduleRejects[9],pendingReviews,pendingRejected,pendingCancelled;
   MqlTick quote;
   string permissionReason;
   datetime permissionLog;
   datetime splashUntil;
   bool panelVisible,panelUserOverride,executionVisible;
};

MQLumeConfiguration mqlumeConfiguration;
MQLumeEngineState mqlumeEngine;
MQLumeTradeContext mqlumeTrade;
MQLumeExecutionState mqlumeExecution;
MQLumeLotGrowthState mqlumeGrowth;

struct MQLumePendingLotRefresh
{
   bool active;
   bool cancellationConfirmed;
   ulong oldTicket;
   int module;
   long magic;
   ENUM_ORDER_TYPE type;
   double oldVolume,entry,stopLoss,takeProfit;
   ENUM_ORDER_TYPE_TIME timeType;
   datetime expiration,started,nextAttempt;
   string comment;
};
MQLumePendingLotRefresh mqlumePendingLotRefresh;
bool mqlumePendingLotsNeedRefresh=false;
MQLumeManualState mqlumeManual;
MQLumeTelemetryState mqlumeTelemetry;
MQLumeNewsAuditState mqlumeNewsAudit;
MQLumeNewsAuditTicket mqlumeNewsAuditRows[];
MQLumeVolumeRules mqlumeVolume;
MQLumePropState mqlumeProp;
MQLumeNormalDailyState mqlumeDaily;
MQLumeWeekendState mqlumeWeekend;
MQLumeNewsState mqlumeNews;
MQLumeOfficialNewsState mqlumeOfficialNews;
MQLumeNewsWindow mqlumeNewsWindows[];
MQLumeNewsCachedRecord mqlumeNewsCacheRecords[];
MQLumeNewsCacheState mqlumeNewsCache;
MQLumeSpreadState mqlumeSpread;
MQLumeCWParentState mqlumeCalendar;
MQLumeCWWorkerState mqlumeCalendarWorker;
MQLumePendingReview mqlumePendingReviews[];

bool MQLumeRefreshPermissions(const bool report);
bool MQLumeRefreshQuote();
bool MQLumeEntryAllowed(const bool act);
bool MQLumeTesterLowMargin();
bool MQLumeHasPendingReview(const int module,const ENUM_ORDER_TYPE type);
bool MQLumeEntryBudgetAvailable();

class MQLumeEngineExecutionHooks : public MQLumeExecutionHooks
{
public:
   virtual bool AllowTrade(const MQLumeTradeContext &context) { return MQLumeRefreshPermissions(false); }
   virtual bool ReadQuote(const MQLumeTradeContext &context,MqlTick &tick)
   {
      if(!MQLumeRefreshQuote()) return false;
      tick=mqlumeEngine.quote;
      return true;
   }
   virtual bool AllowEntry(const MQLumeTradeContext &context,const long magic,const ENUM_ORDER_TYPE type)
   {
      int module=MQLumeCurrentMagicModule(magic,context.currentBase,context.quickSetup,context.enabled);
      return module>=0 && !MQLumeHasPendingReview(module,type) && MQLumeEntryAllowed(false) && MQLumeEntryBudgetAvailable();
   }
   virtual void PendingDeleteResult(const ulong ticket,const bool sent,const uint retcode,const int error)
   { MQLumeNewsAuditReceipt(mqlumeNewsAudit,mqlumeNewsAuditRows,ticket,sent,retcode,error); }
   virtual bool AllowEntryRetry(const MQLumeTradeContext &context)
   {
      return MQLumeEntryAllowed(false);
   }
};
MQLumeEngineExecutionHooks mqlumeExecutionHooks;

class MQLumePendingRefreshHooks : public MQLumeEngineExecutionHooks
{
public:
   virtual bool AllowEntry(const MQLumeTradeContext &context,const long magic,const ENUM_ORDER_TYPE type)
   {
      if(MQLumeManualSync(mqlumeManual)) return false;
      const int module=MQLumeCurrentMagicModule(magic,context.currentBase,context.quickSetup,context.enabled);
      return module>=0 && !MQLumeHasPendingReview(module,type);
   }
   virtual bool AllowEntryRetry(const MQLumeTradeContext &context) { return true; }
   virtual bool AllowEntryAfterCheck(const MQLumeTradeContext &context,const long magic,
                                    const ENUM_ORDER_TYPE type,const int attempt)
   {
      if(MQLumeManualSync(mqlumeManual)) return false;
      if(attempt>0 && !MQLumeEntryBudgetAvailable()) return false;
      if(MQLumeNewsBlocked(mqlumeConfiguration.news,mqlumeNews,mqlumeNewsWindows,mqlumeConfiguration.tester,MQLumeServerNow(),
         GetTickCount64(),mqlumeOfficialNews.active,mqlumeOfficialNews.event_utc,mqlumeOfficialNews.until_utc,mqlumeOfficialNews.name,
         MQLumeNativeCalendarRequired(mqlumeConfiguration.news,TimeGMT()))) return false;
      if(WideSpreadProtectionEnabled)
      {
         MqlTick quote;
         const bool validQuote=SymbolInfoTick(context.symbol,quote);
         if(!MQLumeUpdateSpreadGuard(mqlumeSpread,quote,validQuote,mqlumeConfiguration.pipSize,WideSpreadMaxPoints,0.8)) return false;
         if(mqlumeSpread.blocked || mqlumeSpread.pending_cleanup) return false;
      }
      return true;
   }
};
MQLumePendingRefreshHooks mqlumePendingRefreshHooks;


int MQLumeSelectedOrderModule()
{
   if(OrderGetString(ORDER_SYMBOL)!=mqlumeTrade.symbol) return -1;
   return MQLumeCurrentMagicModule(OrderGetInteger(ORDER_MAGIC),mqlumeTrade.currentBase,
                               mqlumeTrade.quickSetup,mqlumeTrade.enabled);
}

int MQLumeSelectedPositionModule(const bool includePrevious=true)
{
   if(PositionGetString(POSITION_SYMBOL)!=mqlumeTrade.symbol) return -1;
   long magic=PositionGetInteger(POSITION_MAGIC);
   if(includePrevious)
      return MQLumeRecognizeMagic(magic,mqlumeTrade.currentBase,mqlumeTrade.previousBase,
                              mqlumeTrade.legacyBase,mqlumeTrade.quickSetup,mqlumeTrade.enabled);
   return MQLumeCurrentMagicModule(magic,mqlumeTrade.currentBase,mqlumeTrade.quickSetup,mqlumeTrade.enabled);
}

bool MQLumeIsStopOrder(const ENUM_ORDER_TYPE type)
{
   return type==ORDER_TYPE_BUY_STOP || type==ORDER_TYPE_SELL_STOP;
}

int MQLumeCountPositions(const int module=-1,const int side=-1,const bool includePrevious=true)
{
   int count=0;
   for(int i=0;i<PositionsTotal();i++)
   {
      if(PositionGetTicket(i)==0) continue;
      int index=MQLumeSelectedPositionModule(includePrevious);
      if(index<0 || (module>=0 && index!=module)) continue;
      if(side>=0 && PositionGetInteger(POSITION_TYPE)!=side) continue;
      count++;
   }
   return count;
}

int MQLumeCountPending(const int module=-1,const int side=-1)
{
   int count=0;
   for(int i=0;i<OrdersTotal();i++)
   {
      if(OrderGetTicket(i)==0) continue;
      int index=MQLumeSelectedOrderModule();
      if(index<0 || (module>=0 && index!=module)) continue;
      ENUM_ORDER_TYPE type=(ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if(!MQLumeIsStopOrder(type) || (side>=0 && type!=(side==0?ORDER_TYPE_BUY_STOP:ORDER_TYPE_SELL_STOP))) continue;
      count++;
   }
   return count;
}

int MQLumeCountOwnedPending(const bool includePrevious=false)
{
   int count=0;
   for(int i=0;i<OrdersTotal();i++)
   {
      if(OrderGetTicket(i)==0 || OrderGetString(ORDER_SYMBOL)!=mqlumeTrade.symbol) continue;
      long magic=OrderGetInteger(ORDER_MAGIC);
      int module=includePrevious?MQLumeRecognizeMagic(magic,mqlumeTrade.currentBase,mqlumeTrade.previousBase,
         mqlumeTrade.legacyBase,mqlumeTrade.quickSetup,mqlumeTrade.enabled):
         MQLumeCurrentMagicModule(magic,mqlumeTrade.currentBase,mqlumeTrade.quickSetup,mqlumeTrade.enabled);
      if(module>=0) count++;
   }
   return count;
}

bool MQLumeCollectPendingPrices(const int module,const bool buy,double &prices[])
{
   ArrayResize(prices,0);
   ENUM_ORDER_TYPE type=buy?ORDER_TYPE_BUY_STOP:ORDER_TYPE_SELL_STOP;
   for(int i=0;i<OrdersTotal();i++)
   {
      if(OrderGetTicket(i)==0 || MQLumeSelectedOrderModule()!=module || OrderGetInteger(ORDER_TYPE)!=type) continue;
      int n=ArraySize(prices);
      if(ArrayResize(prices,n+1)!=n+1) return false;
      prices[n]=OrderGetDouble(ORDER_PRICE_OPEN);
   }
   return true;
}

bool MQLumeHasPendingRiskClose()
{
   for(int i=0;i<mqlumeExecution.positionCount;i++)
      if(mqlumeExecution.positions[i].close.identifier>0 && mqlumeExecution.positions[i].close.reason==1) return true;
   for(int i=0;i<mqlumeExecution.emergencyCount;i++)
      if(mqlumeExecution.emergency[i].identifier>0 && mqlumeExecution.emergency[i].reason==1) return true;
   return false;
}

bool MQLumeRefreshQuote()
{
   if(mqlumeEngine.quoteValid) return true;
   mqlumeEngine.quoteValid=SymbolInfoTick(mqlumeTrade.symbol,mqlumeEngine.quote);
   mqlumeTrade.hasCachedTick=mqlumeEngine.quoteValid;
   if(mqlumeEngine.quoteValid) mqlumeTrade.cachedTick=mqlumeEngine.quote;
   return mqlumeEngine.quoteValid;
}

void MQLumeRefreshVolumeSpecification()
{
   double minimum=SymbolInfoDouble(mqlumeTrade.symbol,SYMBOL_VOLUME_MIN);
   double maximum=SymbolInfoDouble(mqlumeTrade.symbol,SYMBOL_VOLUME_MAX);
   double step=SymbolInfoDouble(mqlumeTrade.symbol,SYMBOL_VOLUME_STEP);
   mqlumeEngine.volumeSpecificationValid=minimum>0 && step>0 && minimum<=maximum;
   mqlumeVolume.step=step<=0?0.01:step;
   mqlumeVolume.minimum=minimum<=0?mqlumeVolume.step:minimum;
   mqlumeVolume.maximum=maximum<=0?0:maximum;
   mqlumeVolume.digits=2;
   for(int i=0;i<8;i++)
      if(MathAbs(mqlumeVolume.step-NormalizeDouble(mqlumeVolume.step,i))<1e-8)
      { mqlumeVolume.digits=i; break; }
}

void MQLumeWarmStrategyHistory()
{
   if(!mqlumeConfiguration.strategyEnvironmentAllowed) return;
   for(int module=0;module<9;module++)
   {
      if(!MQLumeStrategyEnabled(module,mqlumeConfiguration.quickSetup,mqlumeConfiguration.enabled)) continue;
      int count=mqlumeConfiguration.strategies[module].searchDepth+2+mqlumeConfiguration.strategies[module].olderBars;
      if(count<=0) continue;
      MqlRates rates[];
      CopyRates(mqlumeTrade.symbol,mqlumeConfiguration.strategies[module].pivotTimeframe,0,count,rates);
   }
}

void MQLumeBeginCycle()
{
   mqlumeEngine.tickSequence++;
   mqlumeEngine.quoteValid=false;
   mqlumeTrade.hasCachedTick=false;
   mqlumeTrade.tickSequence=mqlumeEngine.tickSequence;
   mqlumeTrade.now=MQLumeReliableServerTime();
   mqlumeTrade.tradeAllowed=MQLumeRefreshPermissions(true);
   mqlumeTrade.deleteAllowed=mqlumeTrade.tradeAllowed;
   if(!mqlumeEngine.volumeSpecificationValid) MQLumeRefreshVolumeSpecification();
}

bool MQLumeRefreshPermissions(const bool report)
{
   string reason="";
   if(!mqlumeConfiguration.tester)
   {
      if(!TerminalInfoInteger(TERMINAL_CONNECTED)) reason="TERMINAL DISCONNECTED";
      else if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)) reason="ALGO TRADING DISABLED IN TERMINAL";
      else if(!MQLInfoInteger(MQL_TRADE_ALLOWED)) reason="ALGO TRADING DISABLED FOR EA";
      else if(!AccountInfoInteger(ACCOUNT_TRADE_ALLOWED)) reason="ACCOUNT TRADING DISABLED";
      else if(!AccountInfoInteger(ACCOUNT_TRADE_EXPERT)) reason="EA TRADING DISABLED BY BROKER";
   }
   bool allowed=reason=="";
   if(report && (!allowed && (reason!=mqlumeEngine.permissionReason || TimeCurrent()-mqlumeEngine.permissionLog>=60)))
   {
      Print("MQLume PROTECTION LIMITED | ",reason," | physical broker-side SL remains active; virtual actions resume automatically");
      mqlumeEngine.permissionLog=TimeCurrent();
   }
   if(report && allowed && mqlumeEngine.permissionReason!="") Print("MQLume trade permissions restored | entries and protection actions resumed");
   mqlumeEngine.permissionReason=reason;
   mqlumeEngine.tradeAllowed=allowed;
   return allowed;
}

void MQLumeDeleteCurrentPending(const int module=-1,const int side=-1)
{
   for(int i=OrdersTotal()-1;i>=0;i--)
   {
      ulong ticket=OrderGetTicket(i);
      if(ticket==0) continue;
      int index=MQLumeSelectedOrderModule();
      if(index<0 || (module>=0 && index!=module)) continue;
      ENUM_ORDER_TYPE type=(ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if(!MQLumeIsStopOrder(type) || (side>=0 && type!=(side==0?ORDER_TYPE_BUY_STOP:ORDER_TYPE_SELL_STOP))) continue;
      long magic=OrderGetInteger(ORDER_MAGIC);
      MQLumeTradeOutcome outcome;
      MQLumeDeletePending(mqlumeTrade,mqlumeExecution,mqlumeExecutionHooks,ticket,magic,outcome);
   }
}

void MQLumeDeleteRecognizedPending()
{
   if(mqlumeConfiguration.testerDailyOrHigher) return;
   for(int i=OrdersTotal()-1;i>=0;i--)
   {
      ulong ticket=OrderGetTicket(i);
      if(ticket==0 || OrderGetString(ORDER_SYMBOL)!=mqlumeTrade.symbol) continue;
      long magic=OrderGetInteger(ORDER_MAGIC);
      if(MQLumeRecognizeMagic(magic,mqlumeTrade.currentBase,mqlumeTrade.previousBase,mqlumeTrade.legacyBase,
                          mqlumeTrade.quickSetup,mqlumeTrade.enabled)<0 ||
         !MQLumeIsStopOrder((ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE))) continue;
      MQLumeTradeOutcome outcome;
      MQLumeDeletePending(mqlumeTrade,mqlumeExecution,mqlumeExecutionHooks,ticket,magic,outcome);
   }
}

void MQLumeRequestCurrentPositionsClose(const int reason)
{
   ulong tickets[];
   int total=PositionsTotal(),count=0;
   if(ArrayResize(tickets,total)!=total) return;
   for(int i=0;i<total;i++)
   {
      ulong ticket=PositionGetTicket(i);
      if(ticket==0 || MQLumeSelectedPositionModule()<0) continue;
      tickets[count++]=ticket;
   }
   int start=0;
   if(mqlumeExecution.lastBudgetPosition>0)
      for(int i=0;i<count;i++)
         if(PositionSelectByTicket(tickets[i]) &&
            (ulong)PositionGetInteger(POSITION_IDENTIFIER)==mqlumeExecution.lastBudgetPosition)
         { start=(i+1)%count; break; }
   for(int i=0;i<count;i++)
   {
      if(mqlumeConfiguration.testerNonGoldMode) continue;
      MQLumeTradeOutcome outcome;
      MQLumeRequestFullClose(mqlumeTrade,mqlumeExecution,mqlumeExecutionHooks,tickets[(start+i)%count],reason,outcome);
   }
}

void MQLumeApplyGuardActions(const MQLumeGuardActions &actions)
{
   if(actions.close_positions) MQLumeRequestCurrentPositionsClose(1);
   if(actions.delete_pending) MQLumeDeleteRecognizedPending();
}

bool MQLumeCheckAccountGuards(const bool act)
{
   mqlumeEngine.propAllowed=true;
   mqlumeEngine.dailyAllowed=true;
   MQLumeGuardActions actions;
   if(mqlumeConfiguration.prop.enabled)
   {
      mqlumeEngine.propAllowed=MQLumePropAllow(mqlumeConfiguration.prop,mqlumeProp,mqlumeConfiguration.tester,
         MQLumeServerNow(),AccountInfoDouble(ACCOUNT_BALANCE),AccountInfoDouble(ACCOUNT_EQUITY),
         MQLumeCountPositions()+MQLumeCountOwnedPending(),act,actions);
      if(act) { mqlumeProp.actions_busy=true; MQLumeApplyGuardActions(actions); mqlumeProp.actions_busy=false; }
   }
   if(mqlumeConfiguration.normalDaily.enabled && !mqlumeConfiguration.normalDaily.prop_active)
   {
      mqlumeEngine.dailyAllowed=MQLumeNormalDailyAllow(mqlumeConfiguration.normalDaily,mqlumeDaily,mqlumeConfiguration.tester,
         MQLumeBrokerNow(),AccountInfoDouble(ACCOUNT_EQUITY),act,MQLumeHasPendingRiskClose(),actions);
      if(act) { mqlumeDaily.actions_busy=true; MQLumeApplyGuardActions(actions); mqlumeDaily.actions_busy=false; }
   }
   return mqlumeEngine.propAllowed && mqlumeEngine.dailyAllowed;
}

int MQLumeUpgradePendingCount()
{
   if(mqlumeTrade.previousBase<=0 && mqlumeTrade.legacyBase<=0) return 0;
   int count=0;
   for(int i=0;i<OrdersTotal();i++)
   {
      if(OrderGetTicket(i)==0 || OrderGetString(ORDER_SYMBOL)!=mqlumeTrade.symbol) continue;
      long magic=OrderGetInteger(ORDER_MAGIC);
      long previous=magic-mqlumeTrade.previousBase;
      if(mqlumeTrade.previousBase>0 && previous>=1 && previous<=5) count++;
      long legacy=magic-mqlumeTrade.legacyBase;
      if(mqlumeTrade.legacyBase>0 && (legacy==9 || legacy==12 || legacy==13 || legacy==14 || legacy==15)) count++;
   }
   return count;
}

bool MQLumeUpgradePendingBlocked(const bool report)
{
   int count=MQLumeUpgradePendingCount();
   mqlumeEngine.upgradePending=count>0;
   datetime now=TimeCurrent();
   if(now<=0) now=TimeLocal();
   if(count>0 && report && (mqlumeEngine.upgradeLog<=0 || now-mqlumeEngine.upgradeLog>=60))
   {
      Print("MQLume upgrade safety | ",count,
            " pending order(s) from another strategy identity detected | new entries remain paused until those orders are removed manually");
      mqlumeEngine.upgradeLog=now;
   }
   return mqlumeEngine.upgradePending;
}

bool MQLumeCheckSessionGuards(const bool act)
{
   datetime now=MQLumeServerNow();
   bool hours=MQLumeTradingHoursAllow(UseTradingHours,TradingStartHour,TradingStartMinute,
                                 TradingEndHour,TradingEndMinute,now);
   MQLumeUpdateOfficialNews(mqlumeConfiguration.news,mqlumeOfficialNews,mqlumeConfiguration.tester,TimeGMT(),
                        TimeTradeServer(),TimeCurrent(),GetTickCount64());
   bool news=MQLumeNewsBlocked(mqlumeConfiguration.news,mqlumeNews,mqlumeNewsWindows,mqlumeConfiguration.tester,now,
      GetTickCount64(),mqlumeOfficialNews.active,mqlumeOfficialNews.event_utc,mqlumeOfficialNews.until_utc,mqlumeOfficialNews.name,
      MQLumeNativeCalendarRequired(mqlumeConfiguration.news,TimeGMT()));
   MQLumeResolveWeekend(mqlumeTrade.symbol,mqlumeConfiguration.weekend,mqlumeWeekend,now);
   bool weekend=MQLumeWeekendBlocked(mqlumeConfiguration.weekend,mqlumeWeekend,now);
   if(act && weekend && OrdersTotal()>0)
   {
      const datetime utc=MQLumeWeekendUtcNow(mqlumeConfiguration.weekend,now);
      if(utc>=mqlumeWeekend.next_cleanup_utc)
      {
         mqlumeWeekend.next_cleanup_utc=utc+1;
         if(MQLumeCountOwnedPending()>0) MQLumeDeleteCurrentPending();
      }
   }
   bool confirmed=MQLumeNewsCleanupRequired(news,DeletePendingBeforeNews,mqlumeNews,MQLumeServerNow(),TimeGMT());
   ulong auditNow=GetTickCount64();
   if(MQLumeNewsAuditDue(mqlumeNewsAudit,mqlumeNewsAuditRows,confirmed,mqlumeConfiguration.tester,act,
                    auditNow,mqlumeNews.confirmed_name,mqlumeTrade.symbol,mqlumeTrade.currentBase))
   {
      bool complete=true;
      if(mqlumeNewsAudit.active)
      {
         complete=MQLumeNewsAuditCapture(mqlumeNewsAuditRows,mqlumeTrade);
         MQLumeDeleteCurrentPending();
      }
      MQLumeNewsAuditVerify(mqlumeNewsAudit,mqlumeNewsAuditRows,mqlumeTrade,mqlumeExecution,mqlumeExecutionHooks,!complete,auditNow);
   }
   if(act && !hours && !news && DeletePendingOutsideHours) MQLumeDeleteCurrentPending();
   bool spreadBlocked=WideSpreadProtectionEnabled && (mqlumeSpread.blocked || mqlumeSpread.pending_cleanup);
   mqlumeEngine.newsBlocked=news;
   mqlumeEngine.hoursAllowed=hours;
   mqlumeEngine.weekendBlocked=weekend;
   bool upgrade=MQLumeUpgradePendingBlocked(act);
   mqlumeEngine.sessionAllowed=hours && !news && !weekend && !spreadBlocked && !upgrade;
   return mqlumeEngine.sessionAllowed;
}

void MQLumeProcessSpreadMaintenance()
{
   if(!WideSpreadProtectionEnabled || mqlumeEngine.spreadSequence==mqlumeEngine.tickSequence) return;
   mqlumeEngine.spreadSequence=mqlumeEngine.tickSequence;
   MqlTick spreadQuote;
   bool validQuote=SymbolInfoTick(mqlumeTrade.symbol,spreadQuote);
   if(!MQLumeUpdateSpreadGuard(mqlumeSpread,spreadQuote,validQuote,mqlumeConfiguration.pipSize,
                           WideSpreadMaxPoints,0.8)) return;
   if(!mqlumeSpread.pending_cleanup || spreadQuote.time_msc<mqlumeEngine.spreadNextMsc) return;
   ulong tickets[];
   for(int i=OrdersTotal()-1;i>=0;i--)
   {
      ulong ticket=OrderGetTicket(i);
      if(ticket==0 || MQLumeSelectedOrderModule()<0 || !MQLumeIsStopOrder((ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE))) continue;
      int n=ArraySize(tickets);
      if(ArrayResize(tickets,n+1)!=n+1) return;
      tickets[n]=ticket;
   }
   if(ArraySize(tickets)==0) { mqlumeSpread.pending_cleanup=false; return; }
   ArraySort(tickets);
   ulong ticket=tickets[0];
   for(int i=0;i<ArraySize(tickets);i++)
      if(tickets[i]>mqlumeEngine.spreadLastTicket) { ticket=tickets[i]; break; }
   mqlumeEngine.spreadLastTicket=ticket;
   mqlumeEngine.spreadNextMsc=spreadQuote.time_msc+100;
   mqlumeEngine.spreadAttempts++;
   MQLumeNewsOrderStatus status=MQLume_NEWS_MISSING_AWAITING_HISTORY;
   if(OrderSelect(ticket))
   {
      if(MQLumeSelectedOrderModule()>=0 && MQLumeIsStopOrder((ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE)))
      {
         MQLumeTradeOutcome outcome;
         MQLumeDeletePending(mqlumeTrade,mqlumeExecution,mqlumeExecutionHooks,ticket,OrderGetInteger(ORDER_MAGIC),outcome);
         status=MQLumeNewsAuditClassify(mqlumeTrade,ticket);
      }
   }
   else status=MQLumeNewsAuditClassify(mqlumeTrade,ticket);
   if(status==MQLume_NEWS_STILL_PENDING) mqlumeEngine.spreadRetries++;
   else if(status==MQLume_NEWS_CANCELLED_CONFIRMED) mqlumeEngine.spreadCancelled++;
   else if(status==MQLume_NEWS_FILLED_NOT_CANCELLED) mqlumeEngine.spreadFilled++;
   else mqlumeEngine.spreadOther++;
}

bool MQLumeExposureFull()
{
   long brokerMaximum=AccountInfoInteger(ACCOUNT_LIMIT_ORDERS);
   if(brokerMaximum>0 && OrdersTotal()>=brokerMaximum-5) return true;
   int limit=mqlumeConfiguration.testerNonGoldMode?4:60;
   if(PropFirmActive && PropFirmMaximumExposureSlots>0) limit=MathMin(limit,PropFirmMaximumExposureSlots);
   if(MQLumeTesterLowMargin()) limit=1;
   return MQLumeCountPositions()+MQLumeCountOwnedPending()>=limit;
}

bool MQLumeTesterLowMargin()
{
   if(!mqlumeConfiguration.tester || !MQLumeRefreshQuote()) return false;
   double volume=SymbolInfoDouble(mqlumeTrade.symbol,SYMBOL_VOLUME_MIN);
   if(volume<=0) volume=MQLumeFixedLots(MoonFixedLot,mqlumeVolume);
   double margin=0.0,free=AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   return OrderCalcMargin(ORDER_TYPE_BUY,mqlumeTrade.symbol,volume,mqlumeEngine.quote.ask,margin) &&
          margin>0.0 && free>0.0 && free<2.0*margin;
}

bool MQLumeTesterMarginBlocked()
{
   return mqlumeConfiguration.tester && mqlumeConfiguration.goldSymbol && AccountInfoDouble(ACCOUNT_MARGIN)>0.0 && MQLumeTesterLowMargin();
}

bool MQLumeEntryAllowed(const bool act)
{
   mqlumeEngine.paused=MQLumeManualSync(mqlumeManual);
   if(!mqlumeEngine.initialized || mqlumeEngine.closing || mqlumeEngine.paused || !mqlumeConfiguration.newEntriesAllowed ||
      !mqlumeConfiguration.strategyEnvironmentAllowed) return false;
   if(!MQLumeRefreshPermissions(false) || mqlumeTrade.now<mqlumeExecution.laneUntil[MQLume_ENTRY_LANE]) return false;
   if(!MQLumeCheckSessionGuards(act) || !MQLumeCheckAccountGuards(false)) return false;
   if(MQLumeHasPendingRiskClose() || MQLumeTesterMarginBlocked() || MQLumeExposureFull()) return false;
   if(!MQLumeBrokerSessionAllows(mqlumeTrade.symbol,TimeCurrent()) || !MQLumeRefreshQuote()) return false;
   if(mqlumeEngine.quote.ask<=0 || mqlumeEngine.quote.bid<=0) return false;
   return (mqlumeEngine.quote.ask-mqlumeEngine.quote.bid)/mqlumeConfiguration.pipSize<=mqlumeConfiguration.hardEntrySpreadPoints;
}

void MQLumeRefreshLotGrowth()
{
   const double previousLots=mqlumeGrowth.lots;
   mqlumeGrowth.enabled=LotScalingEnabled && (MoonSizing==MQLumeSizing_Fixed || (MoonSizing==MQLumeSizing_Auto && !mqlumeConfiguration.tester));
   double requested=MoonFixedLot;
   if(mqlumeGrowth.enabled)
   {
      double value=AccountInfoDouble(LotScalingUseEquity?ACCOUNT_EQUITY:ACCOUNT_BALANCE);
      mqlumeGrowth.lastAccountValue=value;
      if(mqlumeGrowth.baseline<=0) mqlumeGrowth.baseline=LotScalingBaseBalance>0?LotScalingBaseBalance:value;
      if(value>mqlumeGrowth.peak) { mqlumeGrowth.peak=value; mqlumeGrowth.dirty=true; }
      if(LotScalingOnlyUp) value=mqlumeGrowth.peak;
      double steps=MathMax(0.0,MathFloor((value-mqlumeGrowth.baseline)/(LotScalingBalanceStep>0?LotScalingBalanceStep:500.0)));
      requested+=steps*LotScalingLotStep;
      if(LotScalingMaxLot>0) requested=MathMin(requested,LotScalingMaxLot);
   }
   mqlumeGrowth.lots=MQLumeFixedLots(requested,mqlumeVolume);
   mqlumeGrowth.sizingReady=true;
   if(mqlumeGrowth.enabled && LotScalingRefreshPendingOrders && !LotScalingUseEquity &&
      MathAbs(mqlumeGrowth.lots-previousLots)>MathMax(mqlumeVolume.step,1e-8)*0.49)
      mqlumePendingLotsNeedRefresh=true;
}

void MQLumeRefreshLotGrowthIfNeeded()
{
   const bool growthEnabled=LotScalingEnabled &&
      (MoonSizing==MQLumeSizing_Fixed || (MoonSizing==MQLumeSizing_Auto && !mqlumeConfiguration.tester));
   if(growthEnabled)
   {
      if(LotScalingUseEquity || !mqlumeGrowth.sizingReady ||
         MathAbs(AccountInfoDouble(ACCOUNT_BALANCE)-mqlumeGrowth.lastAccountValue)>1e-8)
         MQLumeRefreshLotGrowth();
   }
   else if(!mqlumeGrowth.sizingReady) MQLumeRefreshLotGrowth();
}

bool MQLumeInitializeLotGrowth()
{
   mqlumeGrowth.lots=MoonFixedLot;
   mqlumeGrowth.enabled=LotScalingEnabled &&
      (MoonSizing==MQLumeSizing_Fixed || (MoonSizing==MQLumeSizing_Auto && !mqlumeConfiguration.tester));
   mqlumeGrowth.persistent=false;
   mqlumeGrowth.baseline=0.0;
   mqlumeGrowth.peak=0.0;
   if(mqlumeGrowth.enabled)
   {
      const double value=AccountInfoDouble(LotScalingUseEquity?ACCOUNT_EQUITY:ACCOUNT_BALANCE);
      if(value<=0.0) return false;
      mqlumeGrowth.baseline=LotScalingBaseBalance>0.0?LotScalingBaseBalance:value;
      mqlumeGrowth.peak=value;
      mqlumeGrowth.persistent=LotScalingPersistState && !mqlumeConfiguration.tester;
      if(mqlumeGrowth.persistent)
      {
         string identity=mqlumeTrade.server+"|"+mqlumeTrade.symbol+"|"+(string)mqlumeTrade.currentBase+"|"+
                         LotScalingStateId+"|"+(LotScalingUseEquity?"EQUITY":"BALANCE");
         mqlumeGrowth.prefix="MDLS1."+(string)mqlumeTrade.login+"."+(string)(int)MQLumeIdentityHash(identity)+".";
         double saved=0.0;
         if(LotScalingBaseBalance<=0.0 && GlobalVariableGet(mqlumeGrowth.prefix+"BASE",saved) && saved>0.0)
            mqlumeGrowth.baseline=saved;
         if(GlobalVariableGet(mqlumeGrowth.prefix+"PEAK",saved) && saved>0.0)
            mqlumeGrowth.peak=MathMax(mqlumeGrowth.peak,saved);
         mqlumeGrowth.dirty=true;
         MQLumeSaveLotGrowth(true);
      }
   }
   MQLumeRefreshLotGrowth();
   return true;
}

void MQLumeSaveLotGrowth(const bool force=false)
{
   if(!mqlumeGrowth.persistent || (!force && (!mqlumeGrowth.dirty || TimeCurrent()<mqlumeGrowth.nextSave) && TimeCurrent()<mqlumeGrowth.nextTouch)) return;
   bool first=GlobalVariableSet(mqlumeGrowth.prefix+"BASE",mqlumeGrowth.baseline)>0;
   bool second=GlobalVariableSet(mqlumeGrowth.prefix+"PEAK",mqlumeGrowth.peak)>0;
   if(force) GlobalVariablesFlush();
   if(first && second) { mqlumeGrowth.dirty=false; mqlumeGrowth.nextSave=TimeCurrent()+5; mqlumeGrowth.nextTouch=TimeCurrent()+86400; }
}

void MQLumePollCalendar()
{
   if(mqlumeConfiguration.tester || mqlumeEngine.closing || !mqlumeCalendar.enabled) return;
   MQLumeFFReadParent();
   bool nativeRequired=MQLumeNativeCalendarRequired(mqlumeConfiguration.news,TimeGMT());
   if(!nativeRequired && !MQLumeFFEnabled()) return;
   MQLumeCWResult batch;
   MQLumeNewsRawRecord records[];
   if(MQLumeCWParentPoll(mqlumeCalendar,batch,records))
   {
      bool healthy=!nativeRequired;
      if(nativeRequired) healthy=MQLumeApplyNewsBatch(mqlumeConfiguration.news,mqlumeNews,mqlumeNewsWindows,batch.meta,records,MQLumeServerNow());
      MQLumeCWAcknowledgeResult(mqlumeCalendar,healthy);
      MQLumeCacheAcceptedNewsBatch(nativeRequired,MQLumeCWResultCanPersist(batch.request,MQLumeServerNow(),ArraySize(records)),
         mqlumeConfiguration.news,mqlumeNewsCache,mqlumeNewsCacheRecords,mqlumeNewsWindows,batch.meta,records,
         mqlumeTrade.login,mqlumeTrade.server,MQLumeServerNow());
   }
   mqlumeNews.worker_started=mqlumeCalendar.started;
   mqlumeNews.worker_started_ms=mqlumeCalendar.started_ms;
   mqlumeNews.first_check_complete=mqlumeCalendar.first_check_complete;
   if(mqlumeCalendar.health_lost) mqlumeNews.cache_healthy=false;
}

enum MQLumePendingReviewResult
{
   MQLumePendingReview_NoMatch=0,
   MQLumePendingReview_Waiting=1,
   MQLumePendingReview_ReadyToDelete=2
};

MQLumePendingReviewResult MQLumePendingReviewStatus(const MQLumePendingReview &item)
{
   if(!OrderSelect(item.ticket) || MQLumeSelectedOrderModule()!=item.module ||
      OrderGetInteger(ORDER_TYPE)!=item.type || !MQLumeIsStopOrder(item.type)) return MQLumePendingReview_NoMatch;
   return OrderGetInteger(ORDER_STATE)==ORDER_STATE_PLACED
      ? MQLumePendingReview_ReadyToDelete : MQLumePendingReview_Waiting;
}

void MQLumeDrainPendingReviews()
{
   for(int i=ArraySize(mqlumePendingReviews)-1;i>=0;i--)
   {
      MQLumePendingReviewResult status=MQLumePendingReviewStatus(mqlumePendingReviews[i]);
      if(status==MQLumePendingReview_ReadyToDelete && mqlumePendingReviews[i].nextAttempt<=mqlumeTrade.now)
      {
         mqlumePendingReviews[i].nextAttempt=mqlumeTrade.now+1;
         MQLumeTradeOutcome outcome;
         bool deleted=MQLumeDeletePending(mqlumeTrade,mqlumeExecution,mqlumeExecutionHooks,mqlumePendingReviews[i].ticket,
            mqlumeTrade.currentBase+mqlumePendingReviews[i].module+1,outcome);
         status=MQLumePendingReviewStatus(mqlumePendingReviews[i]);
         if(status==MQLumePendingReview_NoMatch && deleted) mqlumeEngine.pendingCancelled++;
      }
      if(status==MQLumePendingReview_NoMatch) ArrayRemove(mqlumePendingReviews,i,1);
   }
}

bool MQLumeHasPendingReview(const int module,const ENUM_ORDER_TYPE type)
{
   for(int i=0;i<ArraySize(mqlumePendingReviews);i++)
      if(mqlumePendingReviews[i].module==module && mqlumePendingReviews[i].type==type && MQLumePendingReviewStatus(mqlumePendingReviews[i])!=MQLumePendingReview_NoMatch) return true;
   return false;
}

bool MQLumeQueuePendingReview(const ulong ticket,const int module,const ENUM_ORDER_TYPE type)
{
   for(int i=0;i<ArraySize(mqlumePendingReviews);i++) if(mqlumePendingReviews[i].ticket==ticket) return true;
   int n=ArraySize(mqlumePendingReviews);
   if(ArrayResize(mqlumePendingReviews,n+1,64)!=n+1) return false;
   mqlumePendingReviews[n].ticket=ticket;
   mqlumePendingReviews[n].module=module;
   mqlumePendingReviews[n].type=type;
   mqlumePendingReviews[n].nextAttempt=0;
   return true;
}

void MQLumeReviewPendingModels()
{
   MQLumeDrainPendingReviews();
   if(AiTradingMode!=MQLumeAi_Conservative || !mqlumeModelsReady) return;
   datetime bar=iTime(mqlumeTrade.symbol,PERIOD_H1,0);
   if(bar<=0 || bar==mqlumeEngine.lastPendingReview) return;
   bool complete=true;
   for(int i=OrdersTotal()-1;i>=0;i--)
   {
      ulong ticket=OrderGetTicket(i);
      if(ticket==0) continue;
      int module=MQLumeSelectedOrderModule();
      ENUM_ORDER_TYPE type=(ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if(module<0 || !MQLumeIsStopOrder(type) || OrderGetInteger(ORDER_STATE)!=ORDER_STATE_PLACED) continue;
      bool queued=false;
      for(int j=0;j<ArraySize(mqlumePendingReviews);j++) if(mqlumePendingReviews[j].ticket==ticket) { queued=true; break; }
      if(queued) continue;
      MQLumeModelRequest request;
      request.module=module;
      request.coreSlot=mqlumeConfiguration.strategies[module].coreSlot;
      request.buy=type==ORDER_TYPE_BUY_STOP;
      request.signalTime=TimeCurrent();
      request.entryPrice=OrderGetDouble(ORDER_PRICE_OPEN);
      request.primaryThreshold=mqlumeConfiguration.strategies[module].primaryThreshold;
      request.consensusThreshold=mqlumeConfiguration.strategies[module].consensusThreshold;
      MQLumeModelResult result;
      mqlumeEngine.pendingReviews++;
      if(!EvaluateMQLumeModels(request,true,false,result))
      {
         mqlumeEngine.pendingRejected++;
         if(!MQLumeQueuePendingReview(ticket,module,type)) complete=false;
         MQLumeDrainPendingReviews();
      }
   }
   if(complete) mqlumeEngine.lastPendingReview=bar;
   MQLumeDrainPendingReviews();
}

void MQLumeExpirePending()
{
   if(mqlumeConfiguration.fastBacktest && !mqlumeEngine.pendingDirty &&
      (mqlumeEngine.nextPendingExpiry<=0 || mqlumeTrade.now<mqlumeEngine.nextPendingExpiry)) return;
   mqlumeEngine.pendingDirty=false;
   mqlumeEngine.nextPendingExpiry=0;
   for(int i=OrdersTotal()-1;i>=0;i--)
   {
      ulong ticket=OrderGetTicket(i);
      if(ticket==0) continue;
      int module=MQLumeSelectedOrderModule();
      if(module<0 || !MQLumeIsStopOrder((ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE))) continue;
      int hours=mqlumeConfiguration.strategies[module].expiryHours;
      if(hours<=0) continue;
      datetime expiry=(datetime)OrderGetInteger(ORDER_TIME_EXPIRATION);
      if(expiry<=0) expiry=(datetime)OrderGetInteger(ORDER_TIME_SETUP)+hours*3600;
      if(mqlumeTrade.now>=expiry)
      {
         MQLumeTradeOutcome outcome;
         if(!MQLumeDeletePending(mqlumeTrade,mqlumeExecution,mqlumeExecutionHooks,ticket,OrderGetInteger(ORDER_MAGIC),outcome) && OrderSelect(ticket))
            expiry=MathMax(mqlumeTrade.now+1,mqlumeExecution.deleteNext);
         else continue;
      }
      if(expiry>0 && (mqlumeEngine.nextPendingExpiry==0 || expiry<mqlumeEngine.nextPendingExpiry)) mqlumeEngine.nextPendingExpiry=expiry;
   }
}

bool MQLumeSnapshotPendingCounts(int &counts[])
{
   ArrayInitialize(counts,0);
   int before=OrdersTotal();
   bool complete=true;
   for(int i=0;i<before;i++)
   {
      if(OrderGetTicket(i)==0) { complete=false; continue; }
      int module=MQLumeSelectedOrderModule();
      long type=OrderGetInteger(ORDER_TYPE);
      if(module<0 || module>=9 || (type!=ORDER_TYPE_BUY_STOP && type!=ORDER_TYPE_SELL_STOP)) continue;
      counts[module*2+(type==ORDER_TYPE_BUY_STOP?0:1)]++;
   }
   return complete && before==OrdersTotal();
}

void MQLumeTrimPendingBook()
{
   int counts[18];
   bool snapshotValid=MQLumeSnapshotPendingCounts(counts);
   for(int module=0;module<9;module++) for(int side=0;side<2;side++)
   {
      int limit=mqlumeConfiguration.strategies[module].pendingLimit;
      if(snapshotValid && counts[module*2+side]<=limit) continue;
      while(MQLumeCountPending(module,side)>limit)
      {
         ulong furthest=0;
         double boundary=side==0?-DBL_MAX:DBL_MAX;
         for(int i=0;i<OrdersTotal();i++)
         {
            ulong ticket=OrderGetTicket(i);
            if(ticket==0 || MQLumeSelectedOrderModule()!=module ||
               OrderGetInteger(ORDER_TYPE)!=(side==0?ORDER_TYPE_BUY_STOP:ORDER_TYPE_SELL_STOP)) continue;
            double price=OrderGetDouble(ORDER_PRICE_OPEN);
            if(side==0?price>boundary:price<boundary) { boundary=price; furthest=ticket; }
         }
         if(furthest==0) { snapshotValid=false; break; }
         if(!OrderSelect(furthest) || MQLumeSelectedOrderModule()!=module ||
            OrderGetInteger(ORDER_TYPE)!=(side==0?ORDER_TYPE_BUY_STOP:ORDER_TYPE_SELL_STOP))
         { mqlumeEngine.pendingDirty=true; snapshotValid=false; break; }
         MQLumeTradeOutcome outcome;
         if(!MQLumeDeletePending(mqlumeTrade,mqlumeExecution,mqlumeExecutionHooks,furthest,mqlumeTrade.currentBase+module+1,outcome))
         { mqlumeEngine.pendingDirty=true; snapshotValid=false; break; }
         snapshotValid=MQLumeSnapshotPendingCounts(counts);
      }
   }
}

string MQLumeOrderComment(const int module)
{
   if(!mqlumeConfiguration.appendModuleToComment) return "@MQLume";
   return "@MQLume M"+IntegerToString(module+1);
}

string MQLumeCompactCommentNumber(const double value,const int digits,const int budget)
{
   if(budget<1 || !MathIsValidNumber(value)) return "?";
   string text=DoubleToString(value,digits);
   if(StringFind(text,".")>=0)
   {
      while(StringLen(text)>0 && StringSubstr(text,StringLen(text)-1)=="0") text=StringSubstr(text,0,StringLen(text)-1);
      if(StringLen(text)>0 && StringSubstr(text,StringLen(text)-1)==".") text=StringSubstr(text,0,StringLen(text)-1);
   }
   if(StringLen(text)<=budget && !(value>0.0 && text=="0")) return text;
   for(int attempt=0;attempt<2;attempt++)
   {
      text=DoubleToString(value,attempt==0?-2:-1); StringToLower(text);
      int e=StringFind(text,"e");
      if(e>0)
      {
         string mantissa=StringSubstr(text,0,e);
         if(StringFind(mantissa,".")>=0)
         {
            while(StringSubstr(mantissa,StringLen(mantissa)-1)=="0") mantissa=StringSubstr(mantissa,0,StringLen(mantissa)-1);
            if(StringSubstr(mantissa,StringLen(mantissa)-1)==".") mantissa=StringSubstr(mantissa,0,StringLen(mantissa)-1);
         }
         text=mantissa+"e"+IntegerToString((int)StringToInteger(StringSubstr(text,e+1)));
      }
      if(StringLen(text)<=budget) return text;
   }
   return "?";
}

string MQLumeEntryComment(const int module,const double volume,const double entry,const double takeProfit)
{
   if(!DetailedOrderComments || (PropFirmActive && PropFirmBlankOrderComment))
      return "@MQLume "+mqlumeConfiguration.strategies[module].name;
   const string labels[]={"S1","S2","S3","S4","ADV","S5","S7","S6"};
   const string modules[]={"NOV","APE","ZEN","PUL","ECL","ORB","HAL","TIT","COM"};
   string prefix=labels[(int)MoonQuickSetup]+" "+modules[module];
   double risk=MQLumeRiskPercent(mqlumeConfiguration.effectiveSizingMode,MoonCustomRiskPercent);
   double independent=MQLumeModuleSizingOverride(module);
   if(ModuleSizingMode!=MQLumeModuleSizing_Global && independent>0)
      risk=ModuleSizingMode==MQLumeModuleSizing_Risk?independent:0;
   int detailsBudget=23-(UserComment==""?0:StringLen(UserComment)+1);
   int tpBudget=MathMin(8,MathMax(1,detailsBudget-StringLen(prefix)-7));
   double tp=(entry>0 && takeProfit>0 && mqlumeConfiguration.pipSize>0)?MathAbs(takeProfit-entry)/(10.0*mqlumeConfiguration.pipSize):0;
   string suffix=" TP"+(tp>0?MQLumeCompactCommentNumber(tp,2,tpBudget):"-");
   int numberBudget=detailsBudget-StringLen(prefix)-StringLen(suffix)-(risk>0?3:2);
   string sizing=risk>0?" R"+MQLumeCompactCommentNumber(risk,6,numberBudget)+"%":
      " L"+MQLumeCompactCommentNumber(volume,mqlumeVolume.digits,numberBudget);
   return "@MQLume "+prefix+sizing+suffix;
}

double MQLumeModuleSizingOverride(const int module)
{
   const double overrides[]={MoonNovaSizingOverride,MoonApexSizingOverride,MoonZenithSizingOverride,
      MoonPulseSizingOverride,MoonEclipseSizingOverride,MoonOrbitSizingOverride,
      MoonHaloSizingOverride,MoonTitanSizingOverride,MoonCometSizingOverride};
   return module>=0 && module<ArraySize(overrides) ? overrides[module] : 0.0;
}

bool MQLumeValidateModuleSizing(string &error)
{
   if(ModuleSizingMode<MQLumeModuleSizing_Global || ModuleSizingMode>MQLumeModuleSizing_Risk)
      return MQLumeConfigurationError(error,"choose a valid independent sizing mode");
   for(int module=0;module<9;module++)
   {
      double value=MQLumeModuleSizingOverride(module);
      if(!MathIsValidNumber(value) || value<0.0)
         return MQLumeConfigurationError(error,"independent sizing values must be finite and non-negative");
      if(ModuleSizingMode==MQLumeModuleSizing_Risk && value>100.0)
         return MQLumeConfigurationError(error,"independent risk cannot exceed 100 percent");
   }
   return true;
}

// Reject an independent fixed size that the broker cannot accept without changing it.
double MQLumeExactFixedLots(const double requested,const MQLumeVolumeRules &rules)
{
   if(!MathIsValidNumber(requested) || !MathIsValidNumber(rules.minimum) ||
      !MathIsValidNumber(rules.maximum) || !MathIsValidNumber(rules.step) ||
      rules.minimum<=0.0 || rules.maximum<rules.minimum || rules.step<=0.0 ||
      rules.digits<0 || rules.digits>8) return 0.0;
   const double tolerance=MathMax(rules.step*1e-7,1e-12);
   if(requested<rules.minimum-tolerance || requested>rules.maximum+tolerance) return 0.0;
   const double units=requested/rules.step;
   if(!MathIsValidNumber(units)) return 0.0;
   const double lots=NormalizeDouble(MathRound(units)*rules.step,rules.digits);
   if(!MathIsValidNumber(lots) || lots<=0.0 || lots<rules.minimum-tolerance ||
      lots>rules.maximum+tolerance || MathAbs(lots-requested)>tolerance) return 0.0;
   return lots;
}

double MQLumeEntryVolume(const bool buy,const MQLumePendingGeometry &signal,const MQLumeModelResult &model)
{
   const double overrideValue=MQLumeModuleSizingOverride(signal.moduleIndex);
   const bool independent=ModuleSizingMode!=MQLumeModuleSizing_Global && overrideValue>0.0;
   if(independent && ModuleSizingMode==MQLumeModuleSizing_Fixed)
      return MQLumeExactFixedLots(overrideValue,mqlumeVolume);
   int sizing=MQLumeEffectiveSizingMode((int)MoonSizing,mqlumeConfiguration.tester);
   if(!independent && sizing==MQLumeSizing_Fixed) return mqlumeGrowth.lots;
   double probe=MQLumeRiskProbeVolume(mqlumeVolume),profit=0;
   if(probe<=0 || !OrderCalcProfit(buy?ORDER_TYPE_BUY:ORDER_TYPE_SELL,mqlumeTrade.symbol,probe,
                                    signal.entryPrice,signal.stopLoss,profit)) return 0;
   if(independent)
      return MQLumeRiskLots(MQLumeSizing_Custom,mqlumeConfiguration.tester,overrideValue,
         AccountInfoDouble(ACCOUNT_BALANCE),probe,profit,1.0,false,(int)AiTradingMode,
         MaximumRiskLot,mqlumeVolume);
   double adaptive=MQLumeAdaptiveSizeMultiplier(AdaptivePositionSize==MQLumeAdaptive_Boost,(int)AiTradingMode,
      (int)MoonSizing,model.primaryScore,model.consensusScore);
   return MQLumeRiskLots((int)MoonSizing,mqlumeConfiguration.tester,MoonCustomRiskPercent,
      AccountInfoDouble(ACCOUNT_BALANCE),probe,profit,adaptive,AdaptivePositionSize==MQLumeAdaptive_Boost,
      (int)AiTradingMode,MaximumRiskLot,mqlumeVolume);
}

void MQLumeResetPendingLotRefresh()
{
   ZeroMemory(mqlumePendingLotRefresh);
   mqlumePendingLotRefresh.module=-1;
}

void MQLumeStopPendingLotRefresh(const string reason)
{
   Print("MQLume pending lot refresh stopped | ticket=",mqlumePendingLotRefresh.oldTicket," | ",reason);
   MQLumeResetPendingLotRefresh();
   mqlumePendingLotsNeedRefresh=true;
}

bool MQLumePendingRefreshDistanceSafe(const ENUM_ORDER_TYPE type,const double entry)
{
   MqlTick quote;
   if(MQLumeRefreshQuote()) quote=mqlumeEngine.quote;
   else if(!SymbolInfoTick(mqlumeTrade.symbol,quote)) return false;
   const double brokerDistance=MathMax(SymbolInfoInteger(mqlumeTrade.symbol,SYMBOL_TRADE_STOPS_LEVEL),
      SymbolInfoInteger(mqlumeTrade.symbol,SYMBOL_TRADE_FREEZE_LEVEL))*mqlumeTrade.point+mqlumeTrade.point;
   const double required=MathMax(MathMax(0.0,LotScalingPendingSafeDistancePips)*10.0*mqlumeConfiguration.pipSize,brokerDistance);
   const double gap=type==ORDER_TYPE_BUY_STOP ? entry-quote.ask : quote.bid-entry;
   return gap>required;
}

double MQLumePendingReplacementVolume(const int module,const ENUM_ORDER_TYPE type,const double entry,const double stopLoss)
{
   MQLumePendingGeometry signal={};
   signal.moduleIndex=module;
   signal.entryPrice=entry;
   signal.stopLoss=stopLoss;
   MQLumeModelResult model={};
   return MQLumeEntryVolume(type==ORDER_TYPE_BUY_STOP,signal,model);
}

bool MQLumeSelectedPendingHasFills()
{
   const double tolerance=MathMax(mqlumeVolume.step,1e-8)*0.49;
   return (ENUM_ORDER_STATE)OrderGetInteger(ORDER_STATE)==ORDER_STATE_PARTIAL ||
      OrderGetInteger(ORDER_POSITION_ID)>0 ||
      OrderGetDouble(ORDER_VOLUME_INITIAL)>OrderGetDouble(ORDER_VOLUME_CURRENT)+tolerance;
}

void MQLumeSnapshotPendingReplacement()
{
   mqlumePendingLotRefresh.oldVolume=OrderGetDouble(ORDER_VOLUME_CURRENT);
   mqlumePendingLotRefresh.entry=OrderGetDouble(ORDER_PRICE_OPEN);
   mqlumePendingLotRefresh.stopLoss=OrderGetDouble(ORDER_SL);
   mqlumePendingLotRefresh.takeProfit=OrderGetDouble(ORDER_TP);
   mqlumePendingLotRefresh.timeType=(ENUM_ORDER_TYPE_TIME)OrderGetInteger(ORDER_TYPE_TIME);
   mqlumePendingLotRefresh.expiration=(datetime)OrderGetInteger(ORDER_TIME_EXPIRATION);
   mqlumePendingLotRefresh.comment=StrategyOrderComment(OrderGetString(ORDER_COMMENT));
}

bool MQLumePendingReplacementDirectionFull()
{
   bool addOns=MoonQuickSetup==MQLumeSetup_AllNine || MoonQuickSetup==MQLumeSetup_AllNineModuleLocks ||
      MoonQuickSetup==MQLumeSetup_EightModuleLocks || MoonQuickSetup==MQLumeSetup_SelectiveNine;
   if(MoonQuickSetup==MQLumeSetup_Advanced)
      for(int i=5;i<9;i++) addOns=addOns || mqlumeConfiguration.enabled[i];
   return addOns && MaxSameDirectionPositions>0 &&
      MQLumeCountPositions(-1,mqlumePendingLotRefresh.type==ORDER_TYPE_BUY_STOP?0:1,true)>=MaxSameDirectionPositions;
}

bool MQLumeHasReplacementDuplicate()
{
   const double level=NormalizeDouble(mqlumePendingLotRefresh.entry,mqlumeTrade.digits);
   for(int i=OrdersTotal()-1;i>=0;i--)
   {
      if(OrderGetTicket(i)==0 || OrderGetString(ORDER_SYMBOL)!=mqlumeTrade.symbol ||
         OrderGetInteger(ORDER_MAGIC)!=mqlumePendingLotRefresh.magic ||
         OrderGetInteger(ORDER_TYPE)!=(long)mqlumePendingLotRefresh.type) continue;
      if(MathAbs(OrderGetDouble(ORDER_PRICE_OPEN)-level)<=mqlumeTrade.point*0.5) return true;
   }
   return false;
}

void MQLumeProcessPendingLotRefresh()
{
   const datetime now=MQLumeReliableServerTime();
   if(!mqlumePendingLotRefresh.active || now<mqlumePendingLotRefresh.nextAttempt) return;
   if(mqlumePendingLotRefresh.started>0 && now-mqlumePendingLotRefresh.started>30)
   { MQLumeStopPendingLotRefresh("30-second safety timeout"); return; }
   const ulong ticket=mqlumePendingLotRefresh.oldTicket;
   MQLumeNewsOrderStatus status=MQLumeNewsAuditClassify(mqlumeTrade,ticket);
   MQLumeTradeOutcome outcome;
   if(status==MQLume_NEWS_STILL_PENDING)
   {
      mqlumePendingLotRefresh.nextAttempt=now+1;
      if(mqlumePendingLotRefresh.cancellationConfirmed || !OrderSelect(ticket) ||
         !MQLumeNewsAuditSelectedPending(mqlumeTrade) ||
         OrderGetInteger(ORDER_MAGIC)!=mqlumePendingLotRefresh.magic ||
         OrderGetInteger(ORDER_TYPE)!=(long)mqlumePendingLotRefresh.type) return;
      if(MQLumeSelectedPendingHasFills())
      { MQLumeStopPendingLotRefresh("old pending partially filled; remaining volume preserved"); return; }
      if(!MQLumeStrategyEnabled(mqlumePendingLotRefresh.module,mqlumeConfiguration.quickSetup,mqlumeConfiguration.enabled))
      { MQLumeResetPendingLotRefresh(); return; }
      MQLumeSnapshotPendingReplacement();
      if(mqlumePendingLotRefresh.expiration>0 && mqlumePendingLotRefresh.expiration<=now) return;
      const double replacement=MQLumePendingReplacementVolume(mqlumePendingLotRefresh.module,mqlumePendingLotRefresh.type,
         mqlumePendingLotRefresh.entry,mqlumePendingLotRefresh.stopLoss);
      if(replacement<=0.0 || MathAbs(replacement-mqlumePendingLotRefresh.oldVolume)<=MathMax(mqlumeVolume.step,1e-8)*0.49 ||
         !MQLumePendingRefreshDistanceSafe(mqlumePendingLotRefresh.type,mqlumePendingLotRefresh.entry) ||
         !MQLumeHasSufficientMargin(mqlumeTrade.symbol,mqlumePendingLotRefresh.type==ORDER_TYPE_BUY_STOP?ORDER_TYPE_BUY:ORDER_TYPE_SELL,
            replacement,mqlumePendingLotRefresh.entry) || MQLumePendingReplacementDirectionFull() ||
         MQLumeHasPendingReview(mqlumePendingLotRefresh.module,mqlumePendingLotRefresh.type))
      { MQLumeResetPendingLotRefresh(); return; }
      if(!MQLumeEntryAllowed(true) || !MQLumeEntryBudgetAvailable()) return;
      // Re-select after margin, permission and quote calls; the order may have changed.
      if(!OrderSelect(ticket) || !MQLumeNewsAuditSelectedPending(mqlumeTrade) || MQLumeSelectedPendingHasFills() ||
         (ENUM_ORDER_STATE)OrderGetInteger(ORDER_STATE)!=ORDER_STATE_PLACED ||
         OrderGetDouble(ORDER_PRICE_OPEN)!=mqlumePendingLotRefresh.entry ||
         OrderGetDouble(ORDER_SL)!=mqlumePendingLotRefresh.stopLoss ||
         OrderGetDouble(ORDER_TP)!=mqlumePendingLotRefresh.takeProfit ||
         OrderGetInteger(ORDER_TYPE_TIME)!=(long)mqlumePendingLotRefresh.timeType ||
         OrderGetInteger(ORDER_TIME_EXPIRATION)!=(long)mqlumePendingLotRefresh.expiration) return;
      MQLumeDeletePending(mqlumeTrade,mqlumeExecution,mqlumeExecutionHooks,ticket,mqlumePendingLotRefresh.magic,outcome);
      if(outcome.sent && outcome.result.retcode==TRADE_RETCODE_DONE) mqlumePendingLotRefresh.cancellationConfirmed=true;
      status=MQLumeNewsAuditClassify(mqlumeTrade,ticket);
      if(status==MQLume_NEWS_STILL_PENDING) return;
   }
   switch(status)
   {
      case MQLume_NEWS_MISSING_AWAITING_HISTORY: mqlumePendingLotRefresh.nextAttempt=now+1; return;
      case MQLume_NEWS_FILLED_NOT_CANCELLED:
         MQLumeStopPendingLotRefresh("old pending filled during cancellation; no duplicate created"); return;
      case MQLume_NEWS_EXPIRED_NOT_CANCELLED:
         MQLumeStopPendingLotRefresh("old pending expired; stale level not recreated"); return;
      case MQLume_NEWS_CANCELLED_CONFIRMED: break;
      default: return;
   }
   if(!mqlumePendingLotRefresh.cancellationConfirmed)
   { MQLumeStopPendingLotRefresh("cancellation was not confirmed as a lot refresh request"); return; }
   long filledPosition=0;
   if(!HistoryOrderGetInteger(ticket,ORDER_POSITION_ID,filledPosition))
   { mqlumePendingLotRefresh.nextAttempt=now+1; return; }
   if(filledPosition>0)
   { MQLumeStopPendingLotRefresh("cancelled order had fills; no duplicate created"); return; }
   const int module=mqlumePendingLotRefresh.module;
   if(module<0 || module>=9 || !MQLumeStrategyEnabled(module,mqlumeConfiguration.quickSetup,mqlumeConfiguration.enabled))
   { MQLumeStopPendingLotRefresh("module disabled after cancellation"); return; }
   if(mqlumePendingLotRefresh.expiration>0 && mqlumePendingLotRefresh.expiration<=now)
   { MQLumeStopPendingLotRefresh("pending expiration reached after cancellation"); return; }
   if(MQLumeHasReplacementDuplicate())
   { MQLumeStopPendingLotRefresh("same module and level already pending; existing order retained"); return; }
   if(!MQLumePendingRefreshDistanceSafe(mqlumePendingLotRefresh.type,mqlumePendingLotRefresh.entry))
   { MQLumeStopPendingLotRefresh("price reached the pending refresh safety distance"); return; }
   const double volume=MQLumePendingReplacementVolume(module,mqlumePendingLotRefresh.type,
      mqlumePendingLotRefresh.entry,mqlumePendingLotRefresh.stopLoss);
   if(volume<=0.0)
   { MQLumeStopPendingLotRefresh("replacement volume is invalid"); return; }
   mqlumePendingLotRefresh.nextAttempt=now+1;
   if(!MQLumeEntryAllowed(false) || MQLumePendingReplacementDirectionFull() ||
      !MQLumeHasSufficientMargin(mqlumeTrade.symbol,
         mqlumePendingLotRefresh.type==ORDER_TYPE_BUY_STOP?ORDER_TYPE_BUY:ORDER_TYPE_SELL,
         volume,mqlumePendingLotRefresh.entry)) return;
   mqlumeTrade.entryAllowed=true;
   if(DetailedOrderComments)
      mqlumePendingLotRefresh.comment=MQLumeEntryComment(module,volume,mqlumePendingLotRefresh.entry,mqlumePendingLotRefresh.takeProfit);
   if(!MQLumePlacePending(mqlumeTrade,mqlumeExecution,mqlumePendingRefreshHooks,mqlumePendingLotRefresh.magic,
      mqlumePendingLotRefresh.type,volume,mqlumePendingLotRefresh.entry,mqlumePendingLotRefresh.stopLoss,
      mqlumePendingLotRefresh.takeProfit,mqlumePendingLotRefresh.timeType,mqlumePendingLotRefresh.expiration,
      mqlumePendingLotRefresh.comment,outcome)) return;
   MQLumeTrackPendingEntry(outcome.result.order,module,mqlumePendingLotRefresh.type==ORDER_TYPE_BUY_STOP,mqlumePendingLotRefresh.entry);
   Print("MQLume pending lot refresh | ticket=",ticket," | old_lots=",DoubleToString(mqlumePendingLotRefresh.oldVolume,mqlumeVolume.digits),
      " | new_lots=",DoubleToString(volume,mqlumeVolume.digits)," | price=",DoubleToString(mqlumePendingLotRefresh.entry,mqlumeTrade.digits));
   MQLumeResetPendingLotRefresh();
   mqlumePendingLotsNeedRefresh=true;
}

void MQLumeRefreshPendingLots()
{
   const bool fixedSizing=MoonSizing==MQLumeSizing_Fixed || (MoonSizing==MQLumeSizing_Auto && !mqlumeConfiguration.tester);
   if(!LotScalingEnabled || !LotScalingRefreshPendingOrders || !fixedSizing || LotScalingUseEquity)
   {
      mqlumePendingLotsNeedRefresh=false;
      if(mqlumePendingLotRefresh.active) MQLumeResetPendingLotRefresh();
      return;
   }
   if(mqlumePendingLotRefresh.active) { MQLumeProcessPendingLotRefresh(); return; }
   if(!mqlumePendingLotsNeedRefresh || MQLumeManualSync(mqlumeManual) || mqlumeEngine.newsBlocked) return;
   bool volumeChanged=false;
   for(int i=OrdersTotal()-1;i>=0;i--)
   {
      const ulong ticket=OrderGetTicket(i);
      if(ticket==0) continue;
      const int module=MQLumeSelectedOrderModule();
      if(module<0 || !MQLumeStrategyEnabled(module,mqlumeConfiguration.quickSetup,mqlumeConfiguration.enabled)) continue;
      const ENUM_ORDER_TYPE type=(ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if(type!=ORDER_TYPE_BUY_STOP && type!=ORDER_TYPE_SELL_STOP) continue;
      if(MQLumeSelectedPendingHasFills()) continue;
      const double entry=OrderGetDouble(ORDER_PRICE_OPEN),stopLoss=OrderGetDouble(ORDER_SL);
      const double volume=MQLumePendingReplacementVolume(module,type,entry,stopLoss);
      const double oldVolume=OrderGetDouble(ORDER_VOLUME_CURRENT);
      if(volume<=0.0 || MathAbs(volume-oldVolume)<=MathMax(mqlumeVolume.step,1e-8)*0.49) continue;
      volumeChanged=true;
      if(!MQLumePendingRefreshDistanceSafe(type,entry)) continue;
      mqlumePendingLotRefresh.active=true;
      mqlumePendingLotRefresh.oldTicket=ticket;
      mqlumePendingLotRefresh.module=module;
      mqlumePendingLotRefresh.type=type;
      mqlumePendingLotRefresh.magic=OrderGetInteger(ORDER_MAGIC);
      mqlumePendingLotRefresh.oldVolume=oldVolume;
      mqlumePendingLotRefresh.entry=entry;
      mqlumePendingLotRefresh.stopLoss=stopLoss;
      mqlumePendingLotRefresh.takeProfit=OrderGetDouble(ORDER_TP);
      mqlumePendingLotRefresh.timeType=(ENUM_ORDER_TYPE_TIME)OrderGetInteger(ORDER_TYPE_TIME);
      mqlumePendingLotRefresh.expiration=(datetime)OrderGetInteger(ORDER_TIME_EXPIRATION);
      mqlumePendingLotRefresh.comment=StrategyOrderComment(OrderGetString(ORDER_COMMENT));
      mqlumePendingLotRefresh.started=MQLumeReliableServerTime();
      mqlumePendingLotRefresh.nextAttempt=0;
      MQLumeProcessPendingLotRefresh();
      return;
   }
   mqlumePendingLotsNeedRefresh=volumeChanged;
}

// Filled pending levels are tracked per strategy and direction.
struct MQLumeTrackedEntry { ulong ticket; int module; bool buy; double level; };
MQLumeTrackedEntry mqlumeTrackedEntries[512];
int mqlumeTrackedEntryCount=0,mqlumeTrackedEntryNext=0;
double mqlumeFilledLevel[9][2];
datetime mqlumeFilledLevelTime[9][2];

bool MQLumeLevelRearmActive()
{
   return LevelRearmMode!=MQLumeRearm_Standard &&
      MoonQuickSetup!=MQLumeSetup_SelectiveFive && MoonQuickSetup!=MQLumeSetup_SelectiveNine;
}

void MQLumeTrackPendingEntry(const ulong ticket,const int module,const bool buy,const double level)
{
   if(ticket==0 || module<0 || module>=9 || level<=0.0) return;
   int slot=-1;
   for(int i=0;i<mqlumeTrackedEntryCount;i++) if(mqlumeTrackedEntries[i].ticket==ticket) { slot=i; break; }
   if(slot<0)
   {
      if(mqlumeTrackedEntryCount<512) slot=mqlumeTrackedEntryCount++;
      else { slot=mqlumeTrackedEntryNext; mqlumeTrackedEntryNext=(mqlumeTrackedEntryNext+1)%512; }
   }
   mqlumeTrackedEntries[slot].ticket=ticket;
   mqlumeTrackedEntries[slot].module=module;
   mqlumeTrackedEntries[slot].buy=buy;
   mqlumeTrackedEntries[slot].level=NormalizeDouble(level,mqlumeTrade.digits);
}

void MQLumeRememberFilledLevel(const int module,const bool buy,const double level,const datetime when)
{
   if(module<0 || module>=9 || level<=0.0) return;
   const int side=buy?0:1;
   if(mqlumeFilledLevelTime[module][side]>when) return;
   mqlumeFilledLevel[module][side]=NormalizeDouble(level,mqlumeTrade.digits);
   mqlumeFilledLevelTime[module][side]=when;
}

void MQLumeRestoreFilledDeal(const ulong deal,const ulong order)
{
   if(deal==0 || order==0 || HistoryDealGetString(deal,DEAL_SYMBOL)!=mqlumeTrade.symbol ||
      HistoryDealGetInteger(deal,DEAL_ENTRY)!=DEAL_ENTRY_IN) return;
   const int module=MQLumeCurrentMagicModule(HistoryDealGetInteger(deal,DEAL_MAGIC),mqlumeTrade.currentBase,
      mqlumeTrade.quickSetup,mqlumeTrade.enabled);
   const ENUM_ORDER_TYPE type=(ENUM_ORDER_TYPE)HistoryOrderGetInteger(order,ORDER_TYPE);
   if(module<0 || (type!=ORDER_TYPE_BUY_STOP && type!=ORDER_TYPE_SELL_STOP)) return;
   double level=HistoryOrderGetDouble(order,ORDER_PRICE_OPEN);
   if(level<=0.0) level=HistoryDealGetDouble(deal,DEAL_PRICE);
   MQLumeRememberFilledLevel(module,type==ORDER_TYPE_BUY_STOP,level,(datetime)HistoryDealGetInteger(deal,DEAL_TIME));
}

void MQLumeRestoreLevelRearm()
{
   ArrayInitialize(mqlumeFilledLevel,0.0);
   ArrayInitialize(mqlumeFilledLevelTime,0);
   mqlumeTrackedEntryCount=0; mqlumeTrackedEntryNext=0;
   if(!MQLumeLevelRearmActive()) return;
   for(int i=0;i<OrdersTotal();i++)
   {
      const ulong ticket=OrderGetTicket(i);
      if(ticket==0 || OrderGetString(ORDER_SYMBOL)!=mqlumeTrade.symbol) continue;
      const int module=MQLumeSelectedOrderModule();
      const ENUM_ORDER_TYPE type=(ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if(module<0 || (type!=ORDER_TYPE_BUY_STOP && type!=ORDER_TYPE_SELL_STOP)) continue;
      MQLumeTrackPendingEntry(ticket,module,type==ORDER_TYPE_BUY_STOP,OrderGetDouble(ORDER_PRICE_OPEN));
   }
   int hours=24;
   for(int i=0;i<9;i++) hours=MathMax(hours,mqlumeConfiguration.strategies[i].expiryHours);
   datetime now=TimeTradeServer(); if(now<=0) now=TimeCurrent(); if(now<=0) now=TimeLocal();
   if(now<=0 || !HistorySelect(now-hours*3600-86400,now)) return;
   for(int i=0;i<HistoryDealsTotal();i++)
   {
      const ulong deal=HistoryDealGetTicket(i);
      if(deal!=0) MQLumeRestoreFilledDeal(deal,(ulong)HistoryDealGetInteger(deal,DEAL_ORDER));
   }
}

void MQLumeUpdateFilledLevel(const MqlTradeTransaction &transaction)
{
   if(!MQLumeLevelRearmActive() || transaction.type!=TRADE_TRANSACTION_DEAL_ADD || transaction.order==0) return;
   for(int i=0;i<mqlumeTrackedEntryCount;i++)
      if(mqlumeTrackedEntries[i].ticket==transaction.order)
      {
         MQLumeRememberFilledLevel(mqlumeTrackedEntries[i].module,mqlumeTrackedEntries[i].buy,
            mqlumeTrackedEntries[i].level,TimeCurrent());
         return;
      }
   if(transaction.deal!=0 && HistoryDealSelect(transaction.deal))
      MQLumeRestoreFilledDeal(transaction.deal,transaction.order);
}

bool MQLumePassLevelRearm(const MQLumeStrategyConfig &strategy,const bool buy,const double entry)
{
   if(!MQLumeLevelRearmActive() || mqlumeConfiguration.pipSize<=0.0) return true;
   const int module=strategy.moduleIndex,side=buy?0:1;
   const datetime last=mqlumeFilledLevelTime[module][side];
   const double level=mqlumeFilledLevel[module][side];
   if(last<=0 || level<=0.0) return true;
   datetime now=TimeTradeServer(); if(now<=0) now=TimeCurrent(); if(now<=0) now=TimeLocal();
   if(now<=0) return true;
   if(LevelRearmMode==MQLumeRearm_NextH1 || LevelRearmMode==MQLumeRearm_NextRefresh)
   {
      const ENUM_TIMEFRAMES timeframe=LevelRearmMode==MQLumeRearm_NextH1?PERIOD_H1:strategy.triggerTimeframe;
      if(last<iTime(mqlumeTrade.symbol,timeframe,0)) return true;
   }
   else if(now-last>MathMax(strategy.expiryHours,1)*3600) return true;
   return MathAbs(entry-level)>MathMax(0.0,LevelRearmTolerancePips)*mqlumeConfiguration.pipSize+mqlumeTrade.point*0.5;
}

// Extend a target only if no nearby H4 swing obstructs the requested room.
double MQLumeStructuralTarget(const bool buy,const double entry,const double standardUnits)
{
   if(TargetExtensionMode!=MQLumeTarget_StructuralRoom || mqlumeConfiguration.pipSize<=0.0) return standardUnits;
   const double units=StructuralRoomTargetPips*10.0;
   if(units<=standardUnits) return standardUnits;
   const double target=NormalizeDouble(entry+(buy?1.0:-1.0)*units*mqlumeConfiguration.pipSize,mqlumeTrade.digits);
   MqlRates bars[]; ArraySetAsSeries(bars,true);
   const int count=CopyRates(mqlumeTrade.symbol,PERIOD_H4,1,125,bars);
   if(count<9) return standardUnits;
   const double boundary=target+(buy?1.0:-1.0)*100.0*mqlumeConfiguration.pipSize;
   for(int i=2;i<count-2;i++)
   {
      const double level=buy?bars[i].high:bars[i].low;
      bool swing=true;
      for(int j=1;j<=2;j++)
         if(buy ? level<bars[i-j].high || level<bars[i+j].high : level>bars[i-j].low || level>bars[i+j].low)
         { swing=false; break; }
      if(swing && (buy ? level>entry && level<boundary : level<entry && level>boundary)) return standardUnits;
   }
   return units;
}

double MQLumeQualityStopDistance(const int module,const double entry,double stop)
{
   if(MathAbs(MoonStopLossPips-20.0)<=1e-9)
   {
      if(UseValidatedModuleStopProfile && MoonQuickSetup==MQLumeSetup_SelectiveNine)
         return mqlumeConfiguration.pipSize*200.0;
      if(UseSet6BalancedStopProfile && MoonQuickSetup==MQLumeSetup_SelectiveFive && (module==2 || module==4))
         stop=NormalizeDouble(entry+(entry<stop?1.0:-1.0)*MoonStopLossPips*10.0*mqlumeConfiguration.pipSize,mqlumeTrade.digits);
   }
   return MathAbs(NormalizeDouble(entry,8)-NormalizeDouble(stop,8));
}

bool MQLumeAttemptEntry(const MQLumeStrategyConfig &strategy,const bool buy)
{
   int module=strategy.moduleIndex,side=buy?0:1;
   ENUM_ORDER_TYPE type=buy?ORDER_TYPE_BUY_STOP:ORDER_TYPE_SELL_STOP;
   if(MQLumeExposureFull() || MQLumeHasPendingReview(module,type)) return false;
   if(MQLumeCountPositions(module,side,true)>0) return false;
   bool addOns=MoonQuickSetup==MQLumeSetup_AllNine || MoonQuickSetup==MQLumeSetup_AllNineModuleLocks ||
               MoonQuickSetup==MQLumeSetup_EightModuleLocks || MoonQuickSetup==MQLumeSetup_SelectiveNine;
   if((int)MoonQuickSetup==MQLumeSetup_Advanced) for(int i=5;i<9;i++) addOns=addOns || mqlumeConfiguration.enabled[i];
   if(addOns && MaxSameDirectionPositions>0 && MQLumeCountPositions(-1,side,true)>=MaxSameDirectionPositions) return false;
   double pendingPrices[];
   if(!MQLumeCollectPendingPrices(module,buy,pendingPrices)) return false;
   MqlRates bars[];
   ArraySetAsSeries(bars,true);
   int needed=strategy.searchDepth+2+strategy.olderBars;
   if(CopyRates(mqlumeTrade.symbol,strategy.pivotTimeframe,0,needed,bars)<needed || !MQLumeRefreshQuote()) return false;
   double pivot=MQLumeFindPivot(strategy,buy,mqlumeEngine.quote.bid,mqlumeEngine.quote.ask,
                            mqlumeConfiguration.pipSize,mqlumeTrade.digits,bars,pendingPrices);
   MQLumePendingGeometry signal;
   double brokerDistance=SymbolInfoInteger(mqlumeTrade.symbol,SYMBOL_TRADE_STOPS_LEVEL)*mqlumeTrade.point;
   double stopDistance=strategy.stopDistance*mqlumeConfiguration.pipSize;
   if(stopDistance+mqlumeTrade.point*0.5<brokerDistance) return false;
   if(!MQLumeBuildPendingGeometry(strategy,buy,pivot,mqlumeEngine.quote.bid,mqlumeEngine.quote.ask,
      mqlumeConfiguration.pipSize,mqlumeTrade.point,mqlumeTrade.digits,stopDistance,brokerDistance,TimeCurrent(),signal)) return false;
   if(!MQLumePassPendingPlacementGates(strategy,buy,pivot,signal.entryPrice,mqlumeConfiguration.pipSize,pendingPrices)) return false;
   MoonLiquidityObservation pool={};
   if(!EvaluateMoonLiquidityPool(bars,strategy.searchDepth,buy,pivot,mqlumeConfiguration.pipSize,mqlumeTrade.point,
      LiquidityPoolTolerancePips,LiquidityPoolRejectionWickPips,LiquidityPoolMinimumScore,
      MoonEffectiveLiquidityMode((int)MoonQuickSetup,(int)LiquidityPoolMode),pool)) return false;
   if(!MQLumePassLevelRearm(strategy,buy,signal.entryPrice)) return false;
   const double targetUnits=MQLumeStructuralTarget(buy,signal.entryPrice,strategy.targetDistance);
   signal.takeProfit=NormalizeDouble(signal.entryPrice+(buy?1.0:-1.0)*targetUnits*mqlumeConfiguration.pipSize,mqlumeTrade.digits);
   if((buy?signal.takeProfit-signal.entryPrice:signal.entryPrice-signal.takeProfit)<brokerDistance)
      signal.takeProfit=NormalizeDouble(signal.entryPrice+(buy?brokerDistance:-brokerDistance),mqlumeTrade.digits);
   MQLumeModelRequest request;
   request.module=module;
   request.coreSlot=strategy.coreSlot;
   request.buy=buy;
   datetime decisionTime=signal.signalTime;
   request.signalTime=decisionTime;
   request.entryPrice=signal.entryPrice;
   request.primaryThreshold=strategy.primaryThreshold;
   request.consensusThreshold=strategy.consensusThreshold;
   MQLumeCandidateContext candidate;
   PrepareMQLumeCandidateContext(request,decisionTime,mqlumeEngine.moduleBars[module],
      decisionTime+(long)MathMax(strategy.expiryHours,1)*3600,pivot,signal.stopLoss,signal.takeProfit,
      mqlumeEngine.quote.bid,mqlumeEngine.quote.ask,candidate);
   MQLumeModelResult model;
   ulong inferenceStart=mqlumeCandidateLog.active?GetMicrosecondCount():0;
   bool modelAllowed=EvaluateMQLumeModels(request,MQLumeAiModeUsesFilter((int)AiTradingMode),mqlumeCandidateLog.active,model);
   QueueMQLumeCandidateLog(candidate,request,model,inferenceStart>0?GetMicrosecondCount()-inferenceStart:0);
   if(!modelAllowed)
   {
      mqlumeEngine.moduleRejects[module]++;
      if(model.reason==MQLumePrimaryRejected) mqlumeEngine.primaryRejects++;
      else if(model.reason==MQLumeConsensusRejected) mqlumeEngine.consensusRejects++;
      else mqlumeEngine.modelFailures++;
      return false;
   }
   MoonEntryQualitySnapshot quality;
   ClearMoonEntryQualitySnapshot(quality);
   if(MQLumeAiModeUsesFilter((int)AiTradingMode)) SaveMoonEntryQualitySnapshot(model,quality);
   double qualityProbability;
   if(!EvaluateMoonEntryQuality(module,(int)MoonQuickSetup,EntryQualityFilterEnabled,EntryQualityStrictEclipse,
      EntryQualityOrbitFilterEnabled,pivot,signal.entryPrice,MQLumeQualityStopDistance(module,signal.entryPrice,signal.stopLoss),
      quality,qualityProbability)) return false;
   if(MQLumeAiModeUsesFilter((int)AiTradingMode)) mqlumeEngine.acceptedSignals++;
   double volume=MQLumeEntryVolume(buy,signal,model);
   if(volume<=0 || !MQLumeHasSufficientMargin(mqlumeTrade.symbol,buy?ORDER_TYPE_BUY:ORDER_TYPE_SELL,volume,signal.entryPrice)) return false;
   ENUM_ORDER_TYPE_TIME timeType;
   datetime expiration;
   MQLumeResolvePendingExpiration(mqlumeTrade,mqlumeExecution,strategy.expiryHours,WeekendShieldEnabled,
      MQLumeNextFridayCutoff(mqlumeConfiguration.weekend,mqlumeTrade.now),timeType,expiration);
   UpdateMQLumeLearningCandidateLot(candidate,volume,expiration);
   MQLumeTradeOutcome outcome;
   mqlumeTrade.entryAllowed=true;
   mqlumeTrade.measureTradeLatency=mqlumeCandidateLog.active;
   bool accepted=MQLumePlacePending(mqlumeTrade,mqlumeExecution,mqlumeExecutionHooks,mqlumeTrade.currentBase+strategy.strategyId,
      type,volume,signal.entryPrice,signal.stopLoss,signal.takeProfit,timeType,expiration,MQLumeEntryComment(module,volume,signal.entryPrice,signal.takeProfit),outcome);
   if(outcome.attempted || outcome.checkRejected)
      RecordMQLumeLearningOrderResult(candidate,request,model,outcome.request,outcome.checkRejected,
         accepted,outcome.result.order,outcome.result.deal,outcome.result.retcode,outcome.lastError,
         outcome.latencyMicroseconds);
   if(accepted)
   {
      mqlumeEngine.pendingDirty=true;
      MQLumeTrackPendingEntry(outcome.result.order,module,buy,signal.entryPrice);
   }
   return accepted;
}

bool MQLumeAnyModuleBarReady()
{
   datetime now=TimeCurrent();
   for(int module=0;module<mqlumeConfiguration.moduleCount;module++)
   {
      if(!MQLumeStrategyEnabled(module,mqlumeConfiguration.quickSetup,mqlumeConfiguration.enabled)) continue;
      ENUM_TIMEFRAMES timeframe=mqlumeConfiguration.strategies[module].triggerTimeframe;
      int seconds=PeriodSeconds(timeframe);
      if(mqlumeEngine.moduleBars[module]>0 && seconds>0 && now<mqlumeEngine.moduleBars[module]+seconds) continue;
      datetime bar=iTime(mqlumeTrade.symbol,timeframe,0);
      if(bar>0 && bar!=mqlumeEngine.moduleBars[module]) return true;
   }
   return false;
}

int MQLumePendingSendLimit()
{
   if(mqlumeConfiguration.quickSetup==MQLumeSetup_AllNine || mqlumeConfiguration.quickSetup==MQLumeSetup_AllNineModuleLocks ||
      mqlumeConfiguration.quickSetup==MQLumeSetup_EightModuleLocks ||
      mqlumeConfiguration.quickSetup==MQLumeSetup_SelectiveNine) return 10;
   if(mqlumeConfiguration.quickSetup==MQLumeSetup_Advanced)
      for(int module=5;module<9;module++) if(mqlumeConfiguration.enabled[module]) return 10;
   return 1000000;
}

bool MQLumeEntryBudgetAvailable()
{
   if(mqlumeExecution.entrySendCount<MQLumePendingSendLimit()) return true;
   mqlumeEngine.entryBudgetDeferred=true;
   return false;
}

void MQLumeGenerateEntries()
{
   for(int module=0;module<mqlumeConfiguration.moduleCount;module++)
   {
      if(!MQLumeStrategyEnabled(module,mqlumeConfiguration.quickSetup,mqlumeConfiguration.enabled)) continue;
      MQLumeStrategyConfig strategy;
      MQLumeScaleStrategyConfig(mqlumeConfiguration.strategies[module],iOpen(mqlumeTrade.symbol,PERIOD_D1,1),
         mqlumeConfiguration.pipSize,mqlumeTrade.point,SymbolInfoInteger(mqlumeTrade.symbol,SYMBOL_TRADE_STOPS_LEVEL),
         mqlumeConfiguration.testerNonGoldMode,strategy);
      if(mqlumeExecution.entrySendCount>=MQLumePendingSendLimit()) return;
      datetime bar=iTime(mqlumeTrade.symbol,strategy.triggerTimeframe,0);
      if(bar<=0 || bar==mqlumeEngine.moduleBars[module]) continue;
      datetime previous=mqlumeEngine.moduleBars[module];
      mqlumeEngine.moduleBars[module]=bar;
      int batch=mqlumeConfiguration.testerNonGoldMode?1:strategy.pendingLimit;
      for(int attempt=0;attempt<batch;attempt++)
      {
         if(MQLumeExposureFull()) break;
         if(mqlumeExecution.entrySendCount>=MQLumePendingSendLimit())
         { mqlumeEngine.moduleBars[module]=previous; return; }
         bool buySent=false,sellSent=false;
         if(mqlumeExecution.recoveredBuyBar[module]!=bar) buySent=MQLumeAttemptEntry(strategy,true);
         if(mqlumeExecution.entrySendCount>=MQLumePendingSendLimit() || mqlumeEngine.entryBudgetDeferred ||
            mqlumeTrade.now<mqlumeExecution.laneUntil[MQLume_ENTRY_LANE])
         { mqlumeEngine.moduleBars[module]=previous; return; }
         if(mqlumeExecution.recoveredSellBar[module]!=bar) sellSent=MQLumeAttemptEntry(strategy,false);
         if(mqlumeEngine.entryBudgetDeferred || mqlumeTrade.now<mqlumeExecution.laneUntil[MQLume_ENTRY_LANE])
         { mqlumeEngine.moduleBars[module]=previous; return; }
         if(!buySent && !sellSent) break;
      }
   }
}

MQLumeProtectionConfig MQLumeModuleProtection(const MQLumeStrategyConfig &strategy)
{
   MQLumeProtectionConfig config;
   MQLumeBuildProtectionConfiguration(mqlumeConfiguration,strategy,
      SymbolInfoDouble(mqlumeTrade.symbol,SYMBOL_TRADE_TICK_VALUE),
      SymbolInfoDouble(mqlumeTrade.symbol,SYMBOL_TRADE_TICK_VALUE_PROFIT),
      SymbolInfoDouble(mqlumeTrade.symbol,SYMBOL_TRADE_TICK_VALUE_LOSS),
      SymbolInfoDouble(mqlumeTrade.symbol,SYMBOL_TRADE_TICK_SIZE),config);
   return config;
}

void MQLumeMaintainPositions()
{
   ulong tickets[];
   int total=PositionsTotal();
   if(ArrayResize(tickets,total)!=total) return;
   int count=0;
   for(int i=0;i<total;i++)
   {
      ulong ticket=PositionGetTicket(i);
      if(ticket!=0 && MQLumeSelectedPositionModule()>=0) tickets[count++]=ticket;
   }
   MQLumeExtraTrailingConfig custom;
   custom.enabled=UseCustomBreakEvenTrailing;
   custom.breakEvenStartPips=CustomBreakEvenStartPips;
   custom.breakEvenLockPips=CustomBreakEvenLockPips;
   custom.trailStartPips=CustomTrailingStartPips;
   custom.trailDistancePips=CustomTrailingDistancePips;
   custom.trailStepPips=CustomTrailingStepPips;
   int closeReason=(mqlumeProp.daily_blocked || mqlumeProp.total_blocked)?1:2;
   int start=0;
   if(!MQLumeHasPendingRiskClose()) mqlumeExecution.lastBudgetPosition=0;
   if(mqlumeExecution.lastBudgetPosition>0)
      for(int i=0;i<count;i++)
         if(PositionSelectByTicket(tickets[i]) && (ulong)PositionGetInteger(POSITION_IDENTIFIER)==mqlumeExecution.lastBudgetPosition)
         { start=(i+1)%count; break; }
   for(int i=0;i<count;i++)
   {
      ulong ticket=tickets[(start+i)%count];
      if(!PositionSelectByTicket(ticket)) continue;
      int module=MQLumeSelectedPositionModule();
      if(module<0) continue;
      MQLumeStrategyConfig strategy;
      MQLumeScaleStrategyConfig(mqlumeConfiguration.strategies[module],iOpen(mqlumeTrade.symbol,PERIOD_D1,1),
         mqlumeConfiguration.pipSize,mqlumeTrade.point,SymbolInfoInteger(mqlumeTrade.symbol,SYMBOL_TRADE_STOPS_LEVEL),
         mqlumeConfiguration.testerNonGoldMode,strategy);
      MQLumeProtectionConfig lock=MQLumeModuleProtection(strategy);
      MQLumeRefreshQuote();
      MQLumeTradeOutcome outcome;
      MQLumeProtectPosition(mqlumeTrade,mqlumeExecution,mqlumeExecutionHooks,ticket,strategy,lock,custom,
                         mqlumeConfiguration.strategyEnvironmentAllowed,closeReason,outcome);
   }
   MQLumeCleanupTrackedPositions(mqlumeTrade,mqlumeExecution,mqlumeExecutionHooks);
   MQLumeResolveLegacyPeak(mqlumeTrade,mqlumeExecution);
   MQLumeProcessCloseQueue(mqlumeTrade,mqlumeExecution,mqlumeExecutionHooks);
}

void MQLumeCheckDirectionLimits()
{
   bool addOns=MoonQuickSetup==MQLumeSetup_AllNine || MoonQuickSetup==MQLumeSetup_AllNineModuleLocks ||
               MoonQuickSetup==MQLumeSetup_EightModuleLocks || MoonQuickSetup==MQLumeSetup_SelectiveNine;
   if((int)MoonQuickSetup==MQLumeSetup_Advanced) for(int i=5;i<9;i++) addOns=addOns || mqlumeConfiguration.enabled[i];
   if(!addOns || MaxSameDirectionPositions<=0) return;
   for(int side=0;side<2;side++)
   {
      int excess=MQLumeCountPositions(-1,side,true)-MaxSameDirectionPositions;
      if(excess>0 && !mqlumeConfiguration.testerNonGoldMode)
      {
         ulong tickets[];
         long opened[];
         for(int i=0;i<PositionsTotal();i++)
         {
            ulong ticket=PositionGetTicket(i);
            if(ticket==0 || MQLumeSelectedPositionModule()<0 || PositionGetInteger(POSITION_TYPE)!=side) continue;
            int count=ArraySize(tickets);
            if(ArrayResize(tickets,count+1)!=count+1 || ArrayResize(opened,count+1)!=count+1) return;
            tickets[count]=ticket;
            opened[count]=PositionGetInteger(POSITION_TIME_MSC);
         }
         for(int i=0;i<ArraySize(tickets)-1;i++) for(int j=i+1;j<ArraySize(tickets);j++)
            if(opened[j]>opened[i] || (opened[j]==opened[i] && tickets[j]>tickets[i]))
            {
               long time=opened[i]; opened[i]=opened[j]; opened[j]=time;
               ulong ticket=tickets[i]; tickets[i]=tickets[j]; tickets[j]=ticket;
            }
         int closeReason=(mqlumeProp.daily_blocked || mqlumeProp.total_blocked)?1:2;
         for(int i=0;i<MathMin(excess,ArraySize(tickets));i++)
         {
            MQLumeTradeOutcome outcome;
            MQLumeRequestFullClose(mqlumeTrade,mqlumeExecution,mqlumeExecutionHooks,tickets[i],closeReason,outcome);
         }
      }
      if(MQLumeCountPositions(-1,side,true)>=MaxSameDirectionPositions) MQLumeDeleteCurrentPending(-1,side);
   }
}

bool MQLumeSelectedPendingRecognized()
{
   long type=OrderGetInteger(ORDER_TYPE);
   return type>=2 && type<=7 && MQLumeSelectedOrderModule()>=0;
}

bool MQLumeManualPendingSnapshot(ulong &tickets[])
{
   ArrayResize(tickets,0);
   for(int i=OrdersTotal()-1;i>=0;i--)
   {
      ulong ticket=OrderGetTicket(i);
      if(ticket==0 || !MQLumeSelectedPendingRecognized()) continue;
      int n=ArraySize(tickets);
      if(ArrayResize(tickets,n+1)!=n+1) return false;
      tickets[n]=ticket;
   }
   return true;
}

MQLumeManualPendingResult MQLumeManualPendingStatus(const ulong ticket)
{
   if(OrderSelect(ticket)) return MQLumeSelectedPendingRecognized()?MQLUME_PENDING_RECOGNIZED:MQLUME_PENDING_UNRESOLVED;
   if(!HistoryOrderSelect(ticket)) return MQLUME_PENDING_UNRESOLVED;
   long type=HistoryOrderGetInteger(ticket,ORDER_TYPE);
   if(HistoryOrderGetString(ticket,ORDER_SYMBOL)!=mqlumeTrade.symbol || type<2 || type>7 ||
      MQLumeCurrentMagicModule(HistoryOrderGetInteger(ticket,ORDER_MAGIC),mqlumeTrade.currentBase,
                           mqlumeTrade.quickSetup,mqlumeTrade.enabled)<0) return MQLUME_PENDING_UNRESOLVED;
   long state=HistoryOrderGetInteger(ticket,ORDER_STATE);
   if(state==ORDER_STATE_CANCELED) return MQLUME_PENDING_CANCELLED;
   if(state==ORDER_STATE_PARTIAL || state==ORDER_STATE_FILLED) return MQLUME_PENDING_FILLED;
   if(state==ORDER_STATE_EXPIRED) return MQLUME_PENDING_EXPIRED;
   return MQLUME_PENDING_UNRESOLVED;
}

void MQLumeProcessManualPending()
{
   mqlumeEngine.paused=MQLumeManualSync(mqlumeManual);
   if(!MQLumeManualCanCleanup(mqlumeManual,GetTickCount64())) return;
   if(mqlumeManual.needs_snapshot)
   {
      ulong tickets[];
      bool complete=MQLumeManualPendingSnapshot(tickets);
      MQLumeManualSetPendingSnapshot(mqlumeManual,tickets,complete);
      if(!complete) return;
   }
   int count=ArraySize(mqlumeManual.pending_tickets);
   if(count==0) return;
   for(int offset=0;offset<count;offset++)
   {
      int index=(mqlumeManual.cleanup_cursor+offset)%count;
      ulong ticket=MQLumeManualPendingTicket(mqlumeManual,index);
      if(ticket==0) continue;
      MQLumeManualPendingResult status=MQLumeManualPendingStatus(ticket);
      if(status!=MQLUME_PENDING_RECOGNIZED) { MQLumeManualRetirePending(mqlumeManual,index,status); continue; }
      if(OrderSelect(ticket) && MQLumeSelectedPendingRecognized())
      {
         MQLumeTradeOutcome outcome;
         MQLumeDeletePending(mqlumeTrade,mqlumeExecution,mqlumeExecutionHooks,ticket,OrderGetInteger(ORDER_MAGIC),outcome);
      }
      status=MQLumeManualPendingStatus(ticket);
      if(status==MQLUME_PENDING_RECOGNIZED) mqlumeManual.retries++;
      else MQLumeManualRetirePending(mqlumeManual,index,status);
      mqlumeManual.cleanup_cursor=(index+1)%count;
      return;
   }
}

bool MQLumeManualCleanupFinished()
{
   for(int i=0;i<ArraySize(mqlumeManual.pending_tickets);i++)
   {
      ulong ticket=mqlumeManual.pending_tickets[i];
      if(ticket==0) continue;
      MQLumeManualPendingResult status=MQLumeManualPendingStatus(ticket);
      if(status==MQLUME_PENDING_RECOGNIZED) return false;
      MQLumeManualRetirePending(mqlumeManual,i,status);
   }
   return true;
}

bool MQLumeManualPositionSnapshot(ulong &identifiers[])
{
   ArrayResize(identifiers,0);
   for(int i=0;i<PositionsTotal();i++)
   {
      if(PositionGetTicket(i)==0 || MQLumeSelectedPositionModule()<0) continue;
      int n=ArraySize(identifiers);
      if(ArrayResize(identifiers,n+1)!=n+1) return false;
      identifiers[n]=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
   }
   return true;
}

void MQLumeProcessManualClose()
{
   ulong now=GetTickCount64();
   MQLumeManualExpireCloseConfirmation(mqlumeManual,now);
   if(mqlumeManual.close_remaining<1) return;
   bool validationSafety=mqlumeConfiguration.testerNonGoldMode;
   mqlumeManual.close_retries=0;
   mqlumeManual.close_delayed=0;
   for(int i=0;i<mqlumeManual.close_size;i++)
   {
      if(mqlumeManual.close_items[i].done) continue;
      MQLumePositionSnapshot position;
      bool present=MQLumeFindPositionByIdentifier(mqlumeTrade,mqlumeManual.close_items[i].identifier,position);
      if(MQLumeManualObserveClose(mqlumeManual,i,present,validationSafety,now))
         MQLumeManualCloseArmResult(mqlumeManual,i,MQLumeArmManualClose(mqlumeTrade,mqlumeExecution,position.ticket),now);
      if(!validationSafety && present && !mqlumeConfiguration.tester && mqlumeManual.close_items[i].armed)
      {
         bool delayed=false;
         if(!MQLumeManualCloseIntentStatus(mqlumeTrade,mqlumeExecution,mqlumeManual.close_items[i].identifier,delayed))
            MQLumeManualCloseLostIntent(mqlumeManual,i);
         if(delayed) mqlumeManual.close_delayed++;
      }
      if(!mqlumeManual.close_items[i].armed && !mqlumeManual.close_items[i].done) mqlumeManual.close_retries++;
   }
   MQLumeManualCloseStatus(mqlumeManual,validationSafety);
}

void MQLumeFlushRuntimeState(const bool force)
{
   MQLumeFlushProtectionState(mqlumeTrade,mqlumeExecution,force);
   MQLumeSaveLotGrowth(force);
   bool cacheEnabled=!mqlumeConfiguration.tester && !MQLInfoInteger(MQL_OPTIMIZATION) && !mqlumeEngine.worker;
   MQLumeSaveConfirmedNewsCache(cacheEnabled,mqlumeConfiguration.news,mqlumeNewsCache,mqlumeNewsCacheRecords,
                           mqlumeTrade.login,mqlumeTrade.server,MQLumeServerNow());
}

bool MQLumePanelStopsCompatible()
{
   double minimum=0.0;
   for(int i=0;i<mqlumeConfiguration.moduleCount;i++)
   {
      if(!MQLumeStrategyEnabled(i,mqlumeConfiguration.quickSetup,mqlumeConfiguration.enabled)) continue;
      double distance=mqlumeConfiguration.strategies[i].stopDistance;
      if(distance<=0) distance=MoonStopLossPips*10.0;
      distance*=mqlumeConfiguration.pipSize;
      if(distance>0 && (minimum<=0 || distance<minimum)) minimum=distance;
   }
   if(minimum<=0) minimum=MoonStopLossPips*10.0*mqlumeConfiguration.pipSize;
   return minimum+0.5*mqlumeTrade.point>=SymbolInfoInteger(mqlumeTrade.symbol,SYMBOL_TRADE_STOPS_LEVEL)*mqlumeTrade.point;
}

// MQLume | https://mqlume.com
// Dashboard updates
void MQLumeUpdatePanel()
{
   if(mqlumeConfiguration.tester && (!MQLInfoInteger(MQL_VISUAL_MODE) || mqlumeConfiguration.fastBacktest)) return;
   MQLumeRefreshTelemetry(mqlumeTelemetry,mqlumeTrade,ShowExecutionComparison);
   MQLumePanelSnapshot view;
   MQLumePanelDefaults(view);
   view.enabled=true;
   view.controls_enabled=true;
   view.dashboard_enabled=MoonDashboardVisible;
   view.panel_visible=mqlumeEngine.panelVisible;
   view.user_override=mqlumeEngine.panelUserOverride;
   view.execution_enabled=ShowExecutionComparison;
   view.execution_visible=mqlumeEngine.executionVisible;
   view.splash_visible=ShowLaunchSplash && TimeLocal()<mqlumeEngine.splashUntil;
   view.dashboard_scale=MoonDashboardScale;
   view.server_time=TimeCurrent();
   view.entry_paused=mqlumeEngine.paused;
   view.pause_error=mqlumeManual.state_error;
   view.cancel_armed=mqlumeManual.cancel_deadline>GetTickCount64();
   view.close_armed=mqlumeManual.close_deadline>GetTickCount64();
   view.close_tooltip=mqlumeManual.close_message;
   view.toolbar_notice=mqlumeManual.message;
   view.subtitle=mqlumeTrade.symbol+" // "+MQLumePanelSizingCaption((int)MoonSizing,mqlumeConfiguration.tester,MoonFixedLot,MoonCustomRiskPercent);
   string propCaption=MQLumePanelPropCaption(PropFirmActive,mqlumeProp.ready,mqlumeProp.total_blocked,
      mqlumeProp.daily_blocked,PropFirmStopAtProfitTarget,mqlumeProp.target_reached,PropFirmMaximumExposureSlots,
      PropFirmActive?MQLumeCountPositions()+MQLumeCountOwnedPending():0);
   string dailyCaption=MQLumePanelDailyCaption(NormalDailyLimitEnabled,PropFirmActive,mqlumeDaily.ready,
      mqlumeDaily.blocked,mqlumeDaily.reference,AccountInfoDouble(ACCOUNT_EQUITY),NormalMaxDailyLossPercent);
   string control="SCANNING FOR THE NEXT VALID SETUP";
   if(!mqlumeConfiguration.strategyEnvironmentAllowed || !mqlumeConfiguration.newEntriesAllowed) control="PROTECTION ONLY // PROFILE CHECK";
   else if(!mqlumeEngine.tradeAllowed) control="ALGO OFF // PROTECTION LIMITED";
   else if(mqlumeEngine.paused) control="MANUAL PAUSE // POSITIONS PROTECTED";
   else if(!MQLumePanelStopsCompatible()) control="BROKER STOP LEVEL // INCOMPATIBLE";
   else if(PropFirmActive && !mqlumeEngine.propAllowed) control="PROP SHIELD // "+propCaption;
   else if(!PropFirmActive && NormalDailyLimitEnabled && !mqlumeEngine.dailyAllowed) control="DAILY SHIELD // "+dailyCaption;
   else if(MQLumeUpgradePendingBlocked(false)) control="UPGRADE // REMOVE OLD PENDING";
   else if(mqlumeEngine.weekendBlocked) control="WEEKEND SHIELD // PAUSED";
   else if(!MQLumeBrokerSessionAllows(mqlumeTrade.symbol,TimeCurrent())) control="SESSION // PAUSED";
   else if(!mqlumeEngine.hoursAllowed) control="TRADE WINDOW // PAUSED";
   else if(mqlumeEngine.newsBlocked) control=mqlumeNews.reason!=""?mqlumeNews.reason:"NEWS SHIELD // ACTIVE";
   else if(MQLumeAiModeUsesFilter((int)AiTradingMode) && !mqlumeModelsReady) control="2X ONNX // NOT READY";
   bool presentationAllowed=control=="SCANNING FOR THE NEXT VALID SETUP";
   view.entry_state=MQLumePanelModelState((int)AiTradingMode,mqlumeModelsReady,presentationAllowed);
   view.entry_ink=presentationAllowed?PANEL_SUCCESS_COLOR:PANEL_ACCENT_COLOR;
   view.control_status=control;
   view.information[1].label=PropFirmActive || !NormalDailyLimitEnabled?"PROP SHIELD":"DAILY SHIELD";
   view.information[1].value=PropFirmActive || !NormalDailyLimitEnabled?propCaption:dailyCaption;
   double displaySpread=SymbolInfoInteger(mqlumeTrade.symbol,SYMBOL_SPREAD)*mqlumeTrade.point/mqlumeConfiguration.pipSize;
   view.information[2].value=DoubleToString(displaySpread,0)+" / "+DoubleToString(mqlumeConfiguration.hardEntrySpreadPoints,0);
   MqlDateTime brokerTime;
   if(TimeToStruct(MQLumeServerNow(),brokerTime))
   {
      string days[7]={"SUN","MON","TUE","WED","THU","FRI","SAT"};
      view.control_heading="SIGNAL CORE // BROKER "+days[brokerTime.day_of_week]+" "+StringFormat("%02d:%02d",brokerTime.hour,brokerTime.min);
   }
   double balance=AccountInfoDouble(ACCOUNT_BALANCE),equity=AccountInfoDouble(ACCOUNT_EQUITY);
   view.metrics[0].value=DoubleToString(balance,2);
   view.metrics[1].value=DoubleToString(equity,2);
   view.metrics[2].value=MQLumePanelSignedNumber(equity-balance,2);
   view.metrics[3].value=DoubleToString(balance>0?MathMax(0.0,(balance-equity)*100.0/balance):0.0,2)+"%";
   view.module_count=mqlumeConfiguration.moduleCount;
   for(int module=0;module<mqlumeConfiguration.moduleCount;module++)
   {
      view.modules[module].name=mqlumeConfiguration.strategies[module].name;
      bool enabled=MQLumeStrategyEnabled(module,mqlumeConfiguration.quickSetup,mqlumeConfiguration.enabled);
      int positions=MQLumeCountPositions(module),pending=MQLumeCountPending(module);
      view.modules[module].state=MQLumePanelModuleState(enabled,positions,pending,presentationAllowed);
      if(!enabled)
         view.modules[module].state_ink=PANEL_MUTED_COLOR;
      else if(positions>0)
         view.modules[module].state_ink=PANEL_SUCCESS_COLOR;
      else
         view.modules[module].state_ink=PANEL_CONTROL_COLOR;
      view.modules[module].net="--";
   }
   for(int i=0;i<OrdersTotal();i++)
   {
      ulong ticket=OrderGetTicket(i);
      if(ticket==0 || MQLumeSelectedOrderModule()<0) continue;
      ENUM_ORDER_TYPE type=(ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if(!MQLumeIsStopOrder(type)) continue;
      int n=ArraySize(view.pending);
      if(ArrayResize(view.pending,n+1)!=n+1) break;
      view.pending[n].ticket=ticket;
      view.pending[n].price=OrderGetDouble(ORDER_PRICE_OPEN);
      view.pending[n].volume=OrderGetDouble(ORDER_VOLUME_CURRENT);
      view.pending[n].buy_stop=type==ORDER_TYPE_BUY_STOP;
   }
   view.footer_price=mqlumeTrade.symbol+"  "+DoubleToString(SymbolInfoDouble(mqlumeTrade.symbol,SYMBOL_BID),mqlumeTrade.digits);
   view.footer_mode=MQLumePanelModeCaption((int)AiTradingMode)+" // "+AccountInfoString(ACCOUNT_CURRENCY);
   int firstConfirmation=0;
   for(int i=0;i<mqlumeExecution.positionCount;i++)
      if(mqlumeExecution.positions[i].protection.identifier>0 && mqlumeExecution.positions[i].protection.confirmQuotes>0)
      { firstConfirmation=mqlumeExecution.positions[i].protection.confirmQuotes; break; }
   view.footer_schedule=MQLumePanelSpikeCaption(mqlumeConfiguration.lockEnabled,mqlumeConfiguration.spikeShield,
      mqlumeConfiguration.protectionMode,firstConfirmation,2)+" // "+
      MQLumePanelWeekendCaption(WeekendShieldEnabled,mqlumeWeekend.blocked,MQLumeServerNow(),mqlumeWeekend.next_change,
                                 mqlumeWeekend.cutoff,mqlumeWeekend.resume);
   MQLumeApplyTelemetryPanel(mqlumeTelemetry,view);
   MQLumePanelRender(view);
}

// MQLume | https://mqlume.com
// Partial profit taking: cumulative volume targets and broker confirmation
struct MQLumePartialExitState
{
   ulong identifier;
   double initialVolume;
   double trackedVolume;
   datetime nextAttempt;
   bool warned;
   bool disabled;
   double targetRemaining;
   double beforeVolume;
   bool reportedDone;
   ulong order;
};
MQLumePartialExitState mqlumePartialExits[512];
datetime mqlumePartialBudgetSecond=0;
int mqlumePartialBudgetUsed=0;

bool MQLumePartialInputsValid()
{
   const double targets[]={MoonPartialTarget1Pips,MoonPartialTarget2Pips,MoonPartialTarget3Pips};
   const double shares[]={MoonPartialPercent1,MoonPartialPercent2,MoonPartialPercent3};
   double previous=0.0,total=0.0;
   for(int i=0;i<3;i++)
   {
      if(!MathIsValidNumber(targets[i]) || !MathIsValidNumber(shares[i]) || shares[i]<0.0) return false;
      if(shares[i]==0.0) continue;
      if(targets[i]<=previous) return false;
      total+=shares[i]; previous=targets[i];
   }
   return total>0.0 && total<100.0;
}

double MQLumePartialCloseVolume(const double initial,const double current,const double percent,
                               const double minimum,const double step)
{
   if(!MathIsValidNumber(initial) || !MathIsValidNumber(current) || !MathIsValidNumber(percent) ||
      !MathIsValidNumber(minimum) || !MathIsValidNumber(step) || initial<=0.0 || current<=0.0 ||
      minimum<=0.0 || step<=0.0 || percent<=0.0 || percent>=100.0 || current>initial+step*1e-6) return 0.0;
   const double target=MathFloor((percent*initial/100.0)/step+1e-7)*step;
   const double alreadyClosed=MathMax(0.0,initial-current);
   const double capacity=MathFloor((current-minimum)/step+1e-7)*step;
   const double volume=NormalizeDouble(MathFloor(MathMin(target-alreadyClosed,capacity)/step+1e-7)*step,8);
   const double tolerance=step*1e-6;
   if(volume<minimum-tolerance || current-volume<minimum-tolerance || volume>=current-tolerance) return 0.0;
   return volume;
}

string MQLumePartialKey(const string field,const ulong identifier)
{
   return MQLumePersistenceKey(mqlumeTrade,"MQLumePT"+field+"4",identifier);
}

bool MQLumePartialFlush()
{
   ResetLastError(); GlobalVariablesFlush(); return GetLastError()==0;
}

void MQLumeRestorePartialIntent(MQLumePartialExitState &state)
{
   if(mqlumeConfiguration.tester) return;
   state.targetRemaining=0.0; state.beforeVolume=0.0; state.reportedDone=false; state.order=0;
   double value=0.0;
   if(GlobalVariableGet(MQLumePartialKey("P",state.identifier),value)) state.targetRemaining=value;
   if(state.targetRemaining<=0.0) return;
   if(GlobalVariableGet(MQLumePartialKey("B",state.identifier),value)) state.beforeVolume=value;
   if(GlobalVariableGet(MQLumePartialKey("K",state.identifier),value)) state.reportedDone=value==1.0;
   double low=0.0,high=0.0;
   GlobalVariableGet(MQLumePartialKey("L",state.identifier),low);
   GlobalVariableGet(MQLumePartialKey("H",state.identifier),high);
   state.order=(ulong)(uint)low | ((ulong)(uint)high<<32);
}

bool MQLumeClearPartialIntent(MQLumePartialExitState &state)
{
   if(!mqlumeConfiguration.tester &&
      (GlobalVariableSet(MQLumePartialKey("P",state.identifier),0.0)<=0 || !MQLumePartialFlush())) return false;
   state.targetRemaining=0.0; state.beforeVolume=0.0; state.reportedDone=false; state.order=0;
   return true;
}

bool MQLumeSavePartialIntent(MQLumePartialExitState &state,const double current,const double closeVolume)
{
   state.beforeVolume=current; state.targetRemaining=NormalizeDouble(current-closeVolume,8);
   state.reportedDone=false; state.order=0;
   if(mqlumeConfiguration.tester) return true;
   bool before=GlobalVariableSet(MQLumePartialKey("B",state.identifier),current)>0;
   bool status=GlobalVariableSet(MQLumePartialKey("K",state.identifier),0.0)>0;
   bool low=GlobalVariableSet(MQLumePartialKey("L",state.identifier),0.0)>0;
   bool high=GlobalVariableSet(MQLumePartialKey("H",state.identifier),0.0)>0;
   if(!before || !status || !low || !high) return false;
   return GlobalVariableSet(MQLumePartialKey("P",state.identifier),state.targetRemaining)>0 && MQLumePartialFlush();
}

void MQLumeSavePartialResult(const MQLumePartialExitState &state)
{
   if(mqlumeConfiguration.tester) return;
   GlobalVariableSet(MQLumePartialKey("L",state.identifier),(double)(uint)state.order);
   GlobalVariableSet(MQLumePartialKey("H",state.identifier),(double)(uint)(state.order>>32));
   GlobalVariableSet(MQLumePartialKey("K",state.identifier),state.reportedDone?1.0:0.0);
   MQLumePartialFlush();
}

bool MQLumePartialInitialVolume(const ulong identifier,const double current,double &initial)
{
   initial=0.0;
   if(!HistorySelectByPosition(identifier)) return false;
   double exited=0.0;
   for(int i=0;i<HistoryDealsTotal();i++)
   {
      ulong deal=HistoryDealGetTicket(i);
      if(deal==0 || (ulong)HistoryDealGetInteger(deal,DEAL_POSITION_ID)!=identifier) continue;
      ENUM_DEAL_TYPE type=(ENUM_DEAL_TYPE)HistoryDealGetInteger(deal,DEAL_TYPE);
      if(type!=DEAL_TYPE_BUY && type!=DEAL_TYPE_SELL) continue;
      ENUM_DEAL_ENTRY entry=(ENUM_DEAL_ENTRY)HistoryDealGetInteger(deal,DEAL_ENTRY);
      if(entry==DEAL_ENTRY_IN) initial+=HistoryDealGetDouble(deal,DEAL_VOLUME);
      else if(entry==DEAL_ENTRY_OUT || entry==DEAL_ENTRY_OUT_BY) exited+=HistoryDealGetDouble(deal,DEAL_VOLUME);
      else return false;
   }
   return initial>0.0 && MathAbs((initial-exited)-current)<=MathMax(1e-8,mqlumeVolume.step*1e-6);
}

bool MQLumePartialOrderSettled(const ulong order,const ulong identifier)
{
   if(order==0 || OrderSelect(order) || !HistorySelectByPosition(identifier)) return false;
   double exited=0.0;
   for(int i=0;i<HistoryDealsTotal();i++)
   {
      ulong deal=HistoryDealGetTicket(i);
      if(deal==0 || (ulong)HistoryDealGetInteger(deal,DEAL_ORDER)!=order) continue;
      ENUM_DEAL_ENTRY entry=(ENUM_DEAL_ENTRY)HistoryDealGetInteger(deal,DEAL_ENTRY);
      if(entry!=DEAL_ENTRY_OUT && entry!=DEAL_ENTRY_OUT_BY) return false;
      exited+=HistoryDealGetDouble(deal,DEAL_VOLUME);
   }
   if(!HistoryOrderSelect(order)) return false;
   ENUM_ORDER_STATE status=(ENUM_ORDER_STATE)HistoryOrderGetInteger(order,ORDER_STATE);
   if(status!=ORDER_STATE_CANCELED && status!=ORDER_STATE_FILLED &&
      status!=ORDER_STATE_REJECTED && status!=ORDER_STATE_EXPIRED) return false;
   if(HistoryOrderGetString(order,ORDER_SYMBOL)!=mqlumeTrade.symbol) return false;
   ulong position=(ulong)HistoryOrderGetInteger(order,ORDER_POSITION_ID);
   if(position!=0 && position!=identifier) return false;
   double executed=HistoryOrderGetDouble(order,ORDER_VOLUME_INITIAL)-HistoryOrderGetDouble(order,ORDER_VOLUME_CURRENT);
   if(!MathIsValidNumber(executed) || !MathIsValidNumber(exited) || executed<0.0 || exited<0.0 ||
      (status==ORDER_STATE_FILLED && executed<=0.0)) return false;
   return MathAbs(executed-exited)<=MathMax(1e-8,mqlumeVolume.step*1e-6);
}

bool MQLumePartialKnownRejection(const uint code)
{
   switch(code)
   {
      case TRADE_RETCODE_REQUOTE: case TRADE_RETCODE_REJECT:
      case TRADE_RETCODE_INVALID: case TRADE_RETCODE_INVALID_VOLUME: case TRADE_RETCODE_INVALID_PRICE:
      case TRADE_RETCODE_INVALID_STOPS: case TRADE_RETCODE_TRADE_DISABLED: case TRADE_RETCODE_MARKET_CLOSED:
      case TRADE_RETCODE_NO_MONEY: case TRADE_RETCODE_PRICE_CHANGED: case TRADE_RETCODE_PRICE_OFF:
      case TRADE_RETCODE_TOO_MANY_REQUESTS: case TRADE_RETCODE_SERVER_DISABLES_AT:
      case TRADE_RETCODE_CLIENT_DISABLES_AT: case TRADE_RETCODE_FROZEN: case TRADE_RETCODE_INVALID_FILL:
         return true;
   }
   return false;
}

void MQLumeRescalePartialProtection(const ulong identifier,const double volume)
{
   for(int i=0;i<mqlumeExecution.positionCount;i++)
   {
      if(mqlumeExecution.positions[i].protection.identifier!=identifier) continue;
      double previous=mqlumeExecution.positions[i].protection.trackedVolume;
      if(previous<=0.0 || MathAbs(volume-previous)<=VOLUME_COMPARISON_TOLERANCE) continue;
      MQLumeUpdateProfitPeak(0.0,volume,mqlumeExecution.positions[i].protection);
      mqlumeExecution.positions[i].protection.lockedMoney*=volume/previous;
      MQLumePersistPositionPeak(mqlumeTrade,mqlumeExecution,i);
   }
}

bool MQLumePartialCloseBlocked(const ulong identifier)
{
   for(int i=0;i<mqlumeExecution.positionCount;i++)
      if(mqlumeExecution.positions[i].protection.identifier==identifier && mqlumeExecution.positions[i].close.reason>0) return true;
   for(int i=0;i<mqlumeExecution.emergencyCount;i++)
      if(mqlumeExecution.emergency[i].identifier==identifier) return true;
   if(mqlumeManual.close_remaining>0) return true;
   if(!mqlumeConfiguration.tester)
   {
      double reason=0.0;
      if(MQLumeReadMigratedValue(mqlumeTrade,"MQLumeCL4","MQLumeCL3",identifier,reason))
      {
         const int recovered=(int)MathRound(reason);
         if(recovered==1 || recovered==2) return true;
      }
   }
   return false;
}

int MQLumePartialSlot(const ulong identifier)
{
   for(int i=0;i<512;i++) if(mqlumePartialExits[i].identifier==identifier) return i;
   for(int i=0;i<512;i++)
   {
      bool present=false;
      if(mqlumePartialExits[i].identifier!=0)
         for(int j=0;j<PositionsTotal();j++)
            if(PositionGetTicket(j)!=0 && (ulong)PositionGetInteger(POSITION_IDENTIFIER)==mqlumePartialExits[i].identifier)
            { present=true; break; }
      if(present) continue;
      ZeroMemory(mqlumePartialExits[i]);mqlumePartialExits[i].identifier=identifier;return i;
   }
   return -1;
}

string MQLumePartialStageLabel(const double profitPips,const double closedPercent)
{
   const double targets[]={MoonPartialTarget1Pips,MoonPartialTarget2Pips,MoonPartialTarget3Pips};
   const double shares[]={MoonPartialPercent1,MoonPartialPercent2,MoonPartialPercent3};
   double cumulative=0.0;string label="";
   for(int i=0;i<3;i++)
   {
      if(shares[i]<=0.0) continue;
      cumulative+=shares[i];
      if(profitPips<targets[i] || closedPercent+1e-6>=cumulative) continue;
      if(label=="") label="TP";else label+="+";
      label+=IntegerToString(i+1);
   }
   return label=="" ? "PARTIAL" : label;
}

void MQLumeSendPartialRequest(MqlTradeRequest &request,MQLumeTradeOutcome &outcome)
{
   if(IsStopped()) { outcome.result.retcode=TRADE_RETCODE_CLIENT_DISABLES_AT;return; }
   if(AccountInfoInteger(ACCOUNT_MARGIN_MODE)!=ACCOUNT_MARGIN_MODE_RETAIL_HEDGING ||
      !PositionSelectByTicket(request.position)) return;
   request.symbol=PositionGetString(POSITION_SYMBOL);
   const long execution=SymbolInfoInteger(request.symbol,SYMBOL_TRADE_EXEMODE);
   const long allowed=SymbolInfoInteger(request.symbol,SYMBOL_FILLING_MODE);
   if(execution==SYMBOL_TRADE_EXECUTION_MARKET)
   {
      if((allowed&SYMBOL_FILLING_FOK)!=0) request.type_filling=ORDER_FILLING_FOK;
      else if((allowed&SYMBOL_FILLING_IOC)!=0) request.type_filling=ORDER_FILLING_IOC;
      else { outcome.result.retcode=TRADE_RETCODE_INVALID_FILL;return; }
   }
   else if(execution==SYMBOL_TRADE_EXECUTION_EXCHANGE &&
           ((request.type_filling==ORDER_FILLING_FOK && (allowed&SYMBOL_FILLING_FOK)==0) ||
            (request.type_filling==ORDER_FILLING_IOC && (allowed&SYMBOL_FILLING_IOC)==0)))
   { outcome.result.retcode=TRADE_RETCODE_INVALID_FILL;return; }
   request.type=PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY ? ORDER_TYPE_SELL : ORDER_TYPE_BUY;
   request.price=SymbolInfoDouble(request.symbol,request.type==ORDER_TYPE_BUY ? SYMBOL_ASK : SYMBOL_BID);
   request.volume=MathMin(request.volume,PositionGetDouble(POSITION_VOLUME));
   MQLumeSendRequest(request,outcome);
}

void MQLumePartialPosition(const ulong ticket,const double current,const double profitPips,
                           const double percent,const datetime now,MQLumePartialExitState &state)
{
   MQLumeRestorePartialIntent(state);
   if(state.initialVolume<=0.0 || MathAbs(current-state.trackedVolume)>VOLUME_COMPARISON_TOLERANCE || state.targetRemaining>0.0)
   {
      double initial=0.0;
      if(!MQLumePartialInitialVolume(state.identifier,current,initial)) { state.nextAttempt=now+1;return; }
      if(state.initialVolume>0.0 && MathAbs(initial-state.initialVolume)>VOLUME_COMPARISON_TOLERANCE)
      { state.disabled=true;Print("MQLume partial TP paused | opening volume changed | position_id=",state.identifier);return; }
      state.initialVolume=initial;state.trackedVolume=current;
      MQLumeRescalePartialProtection(state.identifier,current);
   }
   if(state.targetRemaining>0.0)
   {
      MQLumePositionSnapshot position;double initial=0.0;
      if(MQLumePartialOrderSettled(state.order,state.identifier) &&
         MQLumeFindPositionByIdentifier(mqlumeTrade,state.identifier,position) &&
         MQLumePartialInitialVolume(state.identifier,position.volume,initial) &&
         MathAbs(initial-state.initialVolume)<VOLUME_COMPARISON_TOLERANCE)
      {
         state.trackedVolume=position.volume;
         MQLumeRescalePartialProtection(state.identifier,position.volume);
         if(MQLumeClearPartialIntent(state))
            Print("MQLume partial TP CONFIRMED | position_id=",state.identifier," | remaining=",DoubleToString(position.volume,mqlumeVolume.digits));
      }
      else if(!state.warned)
      { state.warned=true;Print("MQLume partial TP awaiting broker confirmation | position_id=",state.identifier); }
      state.nextAttempt=now+1;return;
   }
   double closeVolume=MQLumePartialCloseVolume(state.initialVolume,current,percent,mqlumeVolume.minimum,mqlumeVolume.step);
   if(closeVolume<=0.0)
   {
      if(!state.warned && current<2.0*mqlumeVolume.minimum-VOLUME_COMPARISON_TOLERANCE)
      { state.warned=true;Print("MQLume partial TP volume below broker minimum | position_id=",state.identifier); }
      return;
   }
   if(mqlumePartialBudgetUsed>=4 || !mqlumeExecutionHooks.AllowTrade(mqlumeTrade) ||
      MQLumeReliableServerTime()<mqlumeExecution.laneUntil[MQLume_CLOSE_LANE] || MQLumePartialCloseBlocked(state.identifier)) return;
   long filling=SymbolInfoInteger(mqlumeTrade.symbol,SYMBOL_FILLING_MODE);
   long execution=SymbolInfoInteger(mqlumeTrade.symbol,SYMBOL_TRADE_EXEMODE);
   ENUM_ORDER_TYPE_FILLING fill=ORDER_FILLING_FOK;
   if(execution>=SYMBOL_TRADE_EXECUTION_MARKET && (filling&SYMBOL_FILLING_FOK)==0)
   {
      fill=ORDER_FILLING_IOC;
      if((filling&SYMBOL_FILLING_IOC)==0) { state.nextAttempt=now+60;return; }
   }
   if(!PositionSelectByTicket(ticket) || (ulong)PositionGetInteger(POSITION_IDENTIFIER)!=state.identifier ||
      MathAbs(PositionGetDouble(POSITION_VOLUME)-current)>VOLUME_COMPARISON_TOLERANCE) return;
   if(!MQLumeSavePartialIntent(state,current,closeVolume))
   {
      MQLumeClearPartialIntent(state);
      state.nextAttempt=now+5;
      Print("MQLume partial TP NOT SENT | journal unavailable | position_id=",state.identifier);
      return;
   }
   const int module=MQLumeSelectedPositionModule();
   string stage=MQLumePartialStageLabel(profitPips,(state.initialVolume-current)*100.0/state.initialVolume);
   MqlTradeRequest request={};
   request.action=TRADE_ACTION_DEAL;request.position=ticket;request.symbol=mqlumeTrade.symbol;
   request.magic=(ulong)PositionGetInteger(POSITION_MAGIC);request.deviation=5000;
   request.type=PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY ? ORDER_TYPE_SELL : ORDER_TYPE_BUY;
   request.volume=closeVolume;request.type_filling=fill;
   request.price=SymbolInfoDouble(request.symbol,request.type==ORDER_TYPE_BUY ? SYMBOL_ASK : SYMBOL_BID);
   request.comment=MQLumeOrderComment(module)+" "+stage;
   MQLumeTradeOutcome outcome;ZeroMemory(outcome);++mqlumePartialBudgetUsed;
   mqlumeExecution.lastObjectMagic=request.magic;
   MQLumeSendPartialRequest(request,outcome);
   state.order=outcome.result.order;state.reportedDone=outcome.result.retcode==TRADE_RETCODE_DONE;
   MQLumeSavePartialResult(state);
   if(!outcome.attempted || MQLumePartialKnownRejection(outcome.result.retcode))
   {
      MQLumeClearPartialIntent(state);
      MQLumeRecordTradeFailure(mqlumeExecution,MQLume_CLOSE_LANE,outcome.result.retcode,outcome.lastError,MQLumeReliableServerTime());
   }
   state.nextAttempt=MQLumeReliableServerTime()+MQLumeCloseRetrySeconds(outcome.result.retcode,outcome.lastError);
   Print("MQLume partial TP | position_id=",state.identifier," | stage=",stage," | requested=",
         DoubleToString(closeVolume,mqlumeVolume.digits)," | retcode=",outcome.result.retcode);
   if(PositionSelectByTicket(ticket) && (ulong)PositionGetInteger(POSITION_IDENTIFIER)==state.identifier)
      MQLumeRescalePartialProtection(state.identifier,PositionGetDouble(POSITION_VOLUME));
}

void MQLumeProcessPartialExits()
{
   if(!mqlumePartialActive || mqlumeEngine.closing || !mqlumeConfiguration.strategyEnvironmentAllowed ||
      AccountInfoInteger(ACCOUNT_MARGIN_MODE)!=ACCOUNT_MARGIN_MODE_RETAIL_HEDGING || !MQLumeRefreshQuote()) return;
   const MqlTick tick=mqlumeEngine.quote;
   const double unit=mqlumeConfiguration.pipSize*10.0;
   if(tick.bid<=0.0 || tick.ask<tick.bid || unit<=0.0 || mqlumeVolume.minimum<=0.0 || mqlumeVolume.step<=0.0) return;
   datetime now=MQLumeReliableServerTime();
   if(now!=mqlumePartialBudgetSecond) { mqlumePartialBudgetSecond=now;mqlumePartialBudgetUsed=0; }
   ulong tickets[];int total=PositionsTotal();
   if(ArrayResize(tickets,total)!=total) return;
   for(int i=0;i<total;i++) tickets[i]=PositionGetTicket(i);
   for(int i=0;i<total;i++)
   {
      if(tickets[i]==0 || !PositionSelectByTicket(tickets[i]) || MQLumeSelectedPositionModule()<0) continue;
      ulong identifier=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
      if(identifier==0 || MQLumePartialCloseBlocked(identifier)) continue;
      double volume=PositionGetDouble(POSITION_VOLUME),open=PositionGetDouble(POSITION_PRICE_OPEN);
      double profit=PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY ? tick.bid-open : open-tick.ask;
      profit/=unit;
      double percent=0.0;
      if(MoonPartialPercent1>0.0 && profit>=MoonPartialTarget1Pips) percent+=MoonPartialPercent1;
      if(MoonPartialPercent2>0.0 && profit>=MoonPartialTarget2Pips) percent+=MoonPartialPercent2;
      if(MoonPartialPercent3>0.0 && profit>=MoonPartialTarget3Pips) percent+=MoonPartialPercent3;
      int slot=MQLumePartialSlot(identifier);
      if(slot<0 || mqlumePartialExits[slot].disabled || now<mqlumePartialExits[slot].nextAttempt) continue;
      MQLumeRestorePartialIntent(mqlumePartialExits[slot]);
      if(percent<=0.0 && mqlumePartialExits[slot].targetRemaining<=0.0) continue;
      string key=MQLumePartialKey("M",identifier);
      if(!mqlumeConfiguration.tester && (!GlobalVariableTemp(key) || !GlobalVariableSetOnCondition(key,1.0,0.0))) continue;
      const int attemptsBefore=mqlumePartialBudgetUsed;
      MQLumePartialPosition(tickets[i],volume,profit,percent,now,mqlumePartialExits[slot]);
      if(!mqlumeConfiguration.tester) GlobalVariableSetOnCondition(key,0.0,1.0);
      if(mqlumePartialBudgetUsed>attemptsBefore) break;
   }
}

int MQLumeInitializeEngine()
{
   ZeroMemory(mqlumeEngine);
   mqlumeEngine.spreadSequence=-1;
   mqlumeEngine.worker=CalendarWorkerSession!="";
   if(mqlumeEngine.worker) return MQLumeCWInitializeWorker(CalendarWorkerSession,mqlumeCalendarWorker)?INIT_SUCCEEDED:INIT_FAILED;
   ZeroMemory(mqlumeExecution);
   ZeroMemory(mqlumeGrowth);
   ZeroMemory(mqlumeTrade);
   ZeroMemory(mqlumeProp);
   ZeroMemory(mqlumeDaily);
   ZeroMemory(mqlumeWeekend);
   ZeroMemory(mqlumeNews);
   ZeroMemory(mqlumeOfficialNews);
   ArrayResize(mqlumeFFEvents,0); mqlumeFFFetchedAt=0; mqlumeFFNextReadMs=0; mqlumeFFNextFetchMs=0;
   ZeroMemory(mqlumeNewsCache);
   ZeroMemory(mqlumeSpread);
   ZeroMemory(mqlumeNewsAudit);
   ZeroMemory(mqlumeNewsRearm);
   ArrayResize(mqlumeNewsAuditRows,0);
   MQLumeResetTelemetry(mqlumeTelemetry);
   ArrayResize(mqlumePendingReviews,0);
   ArrayResize(mqlumeNewsWindows,0);
   ArrayResize(mqlumeNewsCacheRecords,0);
   bool tester=(bool)MQLInfoInteger(MQL_TESTER);
   bool gold=MQLumeIsGoldSymbol(_Symbol);
   string error="";
   if(!MQLumeIntegerInRange((int)MoonLockProfile,0,3))
   {
      MQLumeConfigurationError(error,"choose a valid MoonLock profile");
      Print("MQLume initialization rejected | ",error);
      return INIT_PARAMETERS_INCORRECT;
   }
   if(!tester)
   {
      long chartIsObject=0;
      if(!ChartGetInteger(0,CHART_IS_OBJECT,0,chartIsObject) || chartIsObject!=0)
      {
         mqlumeEngine.worker=true;
         Print("MQLume initialization refused | chart object or chart identity unavailable | missing calendar helper session");
         return INIT_FAILED;
      }
   }
   if(!MQLumeBuildConfiguration(tester,gold,(ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE),
                             _Point,_Digits,mqlumeConfiguration,error,_Period,(bool)MQLInfoInteger(MQL_OPTIMIZATION)))
   { Print("MQLume initialization rejected | ",error); return INIT_PARAMETERS_INCORRECT; }
   MQLumeConfigureBrokerAlignment(gold,UseFpMarketsGlobalPrimeOffset,AccountInfoString(ACCOUNT_SERVER),
      AccountInfoString(ACCOUNT_COMPANY),mqlumeConfiguration.pipSize,
      SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE),mqlumeBrokerAlignment);
   mqlumePartialActive=MoonPartialTakeProfit && MQLumePartialInputsValid() && !mqlumeConfiguration.nettingAccount;
   if(MoonPartialTakeProfit && !mqlumePartialActive)
      Print("MQLume partial TP disabled | check optional targets, percentages and hedging account mode");
   if(mqlumePartialActive && !MoonPartialKeepMoonLock) mqlumeConfiguration.lockEnabled=false;
   ZeroMemory(mqlumePartialExits);
   mqlumeTrade.symbol=_Symbol;
   mqlumeTrade.server=AccountInfoString(ACCOUNT_SERVER);
   mqlumeTrade.login=AccountInfoInteger(ACCOUNT_LOGIN);
   mqlumeTrade.currentBase=MoonTradeIdentity;
   mqlumeTrade.previousBase=PreviousMoonTradeIdentityBase;
   mqlumeTrade.legacyBase=PreviousMoonDogTradeIdentity;
   mqlumeTrade.quickSetup=MoonQuickSetup;
   mqlumeTrade.tester=tester;
   mqlumeTrade.fastMode=mqlumeConfiguration.fastBacktest;
   mqlumeTrade.persistVirtual=PersistVirtualTrailing;
   mqlumeTrade.protectionMode=(int)MoonProtectionMode;
   mqlumeTrade.point=_Point;
   mqlumeTrade.digits=_Digits;
   mqlumeTrade.now=MQLumeReliableServerTime();
   for(int i=0;i<9;i++)
   {
      mqlumeTrade.enabled[i]=mqlumeConfiguration.enabled[i];
      mqlumeTrade.triggerTimeframes[i]=mqlumeConfiguration.strategies[i].triggerTimeframe;
   }
   MQLumeRefreshVolumeSpecification();
   MQLumeWarmStrategyHistory();
   if(MQLumeAiModeUsesFilter((int)AiTradingMode) && !InitializeMQLumeModels())
   { Print("Dual-ONNX initialization failed; no trading authority granted"); return INIT_FAILED; }
   mqlumeProp.prefix=MQLumeGuardPrefix(true,mqlumeTrade.login,8000,mqlumeTrade.server,mqlumeTrade.symbol,PropFirmChallengeId);
   mqlumeDaily.prefix=MQLumeGuardPrefix(false,mqlumeTrade.login,8000,mqlumeTrade.server,mqlumeTrade.symbol,NormalDailyProtectionId);
   if(!MQLumeInitProp(mqlumeConfiguration.prop,mqlumeProp,tester,MQLumeServerNow(),AccountInfoDouble(ACCOUNT_BALANCE),AccountInfoDouble(ACCOUNT_EQUITY)) ||
      !MQLumeInitNormalDaily(mqlumeConfiguration.normalDaily,mqlumeDaily,tester,MQLumeBrokerNow(),AccountInfoDouble(ACCOUNT_EQUITY)))
   { Print("MQLume risk-state initialization failed"); ReleaseMQLumeModels(); return INIT_FAILED; }
   if(!MQLumeInitializeLotGrowth()) { ReleaseMQLumeModels(); return INIT_FAILED; }
   MQLumeSaveLotGrowth(true);
   MQLumeManualInitialize(mqlumeManual,tester,mqlumeTrade.login,mqlumeTrade.server,mqlumeTrade.symbol,mqlumeTrade.currentBase);
   mqlumeEngine.paused=mqlumeManual.paused;
   MQLumeResolveWeekend(_Symbol,mqlumeConfiguration.weekend,mqlumeWeekend,MQLumeServerNow(),true);
   bool newsEnabled=(mqlumeConfiguration.news.calendar_shield && (mqlumeConfiguration.news.filter_high || mqlumeConfiguration.news.filter_moderate)) ||
      (mqlumeConfiguration.news.major_control && (!mqlumeConfiguration.news.trade_nfp || !mqlumeConfiguration.news.trade_cpi || !mqlumeConfiguration.news.trade_fomc));
   int lookback=0,lookahead=0;
   if(mqlumeConfiguration.news.calendar_shield)
   { lookback=mqlumeConfiguration.news.news_after; lookahead=mqlumeConfiguration.news.news_before; }
   for(int kind=MQLUME_NEWS_NFP;kind<=MQLUME_NEWS_FOMC;kind++)
   {
      int before=0,after=0;
      if(MQLumeNewsMajorPolicy(mqlumeConfiguration.news,kind,before,after))
      { lookback=MathMax(lookback,after); lookahead=MathMax(lookahead,before); }
   }
   MQLumeCWConfigureParent(mqlumeCalendar,newsEnabled,MQLumeNewsCurrency(NewsCurrency),lookback,lookahead);
   if(!tester && newsEnabled && !MQLumeNativeCalendarRequired(mqlumeConfiguration.news,TimeGMT()))
   {
      mqlumeCalendar.first_check_complete=true;
      mqlumeNews.first_check_complete=true;
      mqlumeNews.cache_healthy=false;
      mqlumeNews.cache_valid_until=0;
      Print("MQLume native calendar query skipped | reason=OFFICIAL UTC SCHEDULE COVERS SELECTED NFP/CPI/FOMC",
            " | coverage_until_utc=",TimeToString(MQLumeOfficialCoverageEnd(mqlumeConfiguration.news),TIME_DATE|TIME_MINUTES),
            " | order_action=NONE | Forex Factory worker=",MQLumeFFEnabled()?"ENABLED":"OFF");
   }
   MQLumeLoadConfirmedNewsCache(!tester && !MQLInfoInteger(MQL_OPTIMIZATION),mqlumeConfiguration.news,mqlumeNewsCache,
      mqlumeNewsCacheRecords,mqlumeNewsWindows,mqlumeTrade.login,mqlumeTrade.server,MQLumeServerNow());
   if(!tester || (MQLInfoInteger(MQL_VISUAL_MODE) && !mqlumeConfiguration.fastBacktest))
      if(!MQLumePanelLoadEmbeddedImages()) Print("MQLume panel image initialization failed; text controls remain available");
   mqlumeEngine.panelVisible=MoonDashboardVisible;
   mqlumeEngine.executionVisible=false; // Open the main dashboard; slippage view is selected by its button.
   mqlumeEngine.splashUntil=TimeLocal()+LaunchSplashSeconds;
   InitializeMQLumeLearningLog(LocalLearningLogEnabled,mqlumeTrade.symbol,(ulong)mqlumeTrade.currentBase,
      mqlumeTrade.point,SymbolInfoDouble(mqlumeTrade.symbol,SYMBOL_TRADE_TICK_SIZE),
      SymbolInfoDouble(mqlumeTrade.symbol,SYMBOL_TRADE_TICK_VALUE),"MQLume 4.26");
   mqlumeEngine.pendingDirty=true;
   MQLumeRestoreLevelRearm();
   mqlumeEngine.initialized=true;
   MQLumeBeginCycle();
   MQLumeRefreshQuote();
   if(mqlumeConfiguration.timerEnabled)
      mqlumeEngine.timer=EventSetTimer(1);
   if(!tester || MQLInfoInteger(MQL_VISUAL_MODE))
   {
      const color rising=C'105,183,158', falling=C'205,120,133';
      ChartSetInteger(0,CHART_COLOR_CHART_UP,rising);
      ChartSetInteger(0,CHART_COLOR_CHART_DOWN,falling);
      ChartSetInteger(0,CHART_COLOR_CANDLE_BULL,rising);
      ChartSetInteger(0,CHART_COLOR_CANDLE_BEAR,falling);
   }
   if(!mqlumeConfiguration.testerNonGoldMode && !mqlumeConfiguration.testerDailyOrHigher && !mqlumeConfiguration.fastBacktest)
   {
      ChartSetInteger(0,CHART_SHOW_ASK_LINE,true);
      ChartSetInteger(0,CHART_SHOW_BID_LINE,true);
   }
   if(!mqlumeEngine.timer && !tester) Print("MQLume timer unavailable; tick persistence fallback remains active");
   MQLumePollCalendar();
   MQLumeCheckSessionGuards(false);
   MQLumeUpdatePanel();
   return INIT_SUCCEEDED;
}

ulong MQLumeFindValidationPosition()
{
   for(int i=PositionsTotal()-1;i>=0;i--)
   {
      ulong ticket=PositionGetTicket(i);
      if(ticket>0 && PositionGetString(POSITION_SYMBOL)==mqlumeTrade.symbol &&
         PositionGetInteger(POSITION_MAGIC)==mqlumeConfiguration.qualityProbeMagic) return ticket;
   }
   return 0;
}

bool MQLumeValidationClosedNormally()
{
   if(!HistorySelect(0,TimeCurrent())) return false;
   for(int i=HistoryDealsTotal()-1;i>=0;i--)
   {
      ulong deal=HistoryDealGetTicket(i);
      if(deal==0 || HistoryDealGetString(deal,DEAL_SYMBOL)!=mqlumeTrade.symbol ||
         HistoryDealGetInteger(deal,DEAL_MAGIC)!=mqlumeConfiguration.qualityProbeMagic) continue;
      ENUM_DEAL_ENTRY entry=(ENUM_DEAL_ENTRY)HistoryDealGetInteger(deal,DEAL_ENTRY);
      if(entry!=DEAL_ENTRY_OUT && entry!=DEAL_ENTRY_INOUT && entry!=DEAL_ENTRY_OUT_BY) continue;
      if(HistoryDealGetInteger(deal,DEAL_REASON)==DEAL_REASON_SO)
      { Print("MQLume validation close was a stop-out; validation is not complete"); return false; }
      return true;
   }
   return false;
}

string MQLumeValidationComment()
{
   return "@MQLume";
}

void MQLumeProcessValidationTrade()
{
   if(mqlumeEngine.validationComplete) return;
   ulong ticket=MQLumeFindValidationPosition();
   if(ticket>0)
   {
      MQLumeTradeOutcome outcome;
      if(MQLumeCloseValidationTrade(mqlumeTrade,mqlumeExecution,ticket,outcome)) mqlumeEngine.validationComplete=MQLumeValidationClosedNormally();
      return;
   }
   if(mqlumeEngine.validationOpened)
   { mqlumeEngine.validationComplete=MQLumeValidationClosedNormally(); return; }
   mqlumeEngine.paused=MQLumeManualSync(mqlumeManual);
   datetime now=TimeCurrent();
   if(mqlumeEngine.paused || (mqlumeEngine.validationAttempt>0 && now-mqlumeEngine.validationAttempt<300) ||
      !MQLumeRefreshQuote() || mqlumeEngine.quote.ask<=0 || mqlumeEngine.quote.bid<=0) return;
   double volume=SymbolInfoDouble(mqlumeTrade.symbol,SYMBOL_VOLUME_MIN);
   if(volume<=0) return;
   volume=NormalizeDouble(volume,mqlumeVolume.digits);
   long mode=SymbolInfoInteger(mqlumeTrade.symbol,SYMBOL_TRADE_MODE);
   if(mode!=SYMBOL_TRADE_MODE_LONGONLY && mode!=SYMBOL_TRADE_MODE_SHORTONLY && mode!=SYMBOL_TRADE_MODE_FULL) return;
   mqlumeEngine.validationAttempt=now;
   MQLumeTradeOutcome outcome;
   ZeroMemory(outcome);
   bool opened=false;
   if(mode==SYMBOL_TRADE_MODE_LONGONLY || mode==SYMBOL_TRADE_MODE_FULL)
      opened=MQLumePlaceValidationTrade(mqlumeTrade,mqlumeExecution,ORDER_TYPE_BUY,volume,
         MQLumeValidationStop(mqlumeTrade,ORDER_TYPE_BUY,mqlumeEngine.quote),MQLumeValidationComment(),outcome);
   if(!opened && !(outcome.sent && outcome.result.retcode==TRADE_RETCODE_PLACED) &&
      (mode==SYMBOL_TRADE_MODE_SHORTONLY || mode==SYMBOL_TRADE_MODE_FULL))
      opened=MQLumePlaceValidationTrade(mqlumeTrade,mqlumeExecution,ORDER_TYPE_SELL,volume,
         MQLumeValidationStop(mqlumeTrade,ORDER_TYPE_SELL,mqlumeEngine.quote),MQLumeValidationComment(),outcome);
   if(!opened)
   {
      Print("MQLume validation entry retry | lot=",DoubleToString(volume,mqlumeVolume.digits),
            " | retcode=",outcome.result.retcode," | error=",outcome.lastError);
      return;
   }
   mqlumeEngine.validationOpened=true;
   ticket=MQLumeFindValidationPosition();
   if(ticket>0 && MQLumeCloseValidationTrade(mqlumeTrade,mqlumeExecution,ticket,outcome))
      mqlumeEngine.validationComplete=MQLumeValidationClosedNormally();
}

void MQLumeProcessTickCore()
{
   if(!mqlumeEngine.initialized || mqlumeEngine.worker || mqlumeEngine.closing) return;
   MQLumeBeginCycle();
   // Freeze balance-based sizing before this tick can close positions.
   if(!mqlumeConfiguration.testerNonGoldMode && !mqlumeConfiguration.testerDailyOrHigher)
      MQLumeRefreshLotGrowthIfNeeded();
   bool accountAllowed=MQLumeCheckAccountGuards(true);
   if(mqlumeConfiguration.testerNonGoldMode || mqlumeConfiguration.testerDailyOrHigher)
   {
      if(accountAllowed) { MQLumeRefreshLotGrowthIfNeeded(); MQLumeProcessValidationTrade(); }
      MQLumeProcessManualClose();
      MQLumeProcessManualPending();
      return;
   }
   mqlumeEngine.entryBudgetDeferred=false;
   mqlumeExecution.entrySendCount=0;
   if(mqlumeConfiguration.nettingAccount && !AllowNettingAccount && OrdersTotal()>0) MQLumeDeleteRecognizedPending();
   MQLumeMaintainPositions();
   MQLumeCheckDirectionLimits();
   MQLumeProcessManualClose();
   MQLumeProcessManualPending();
   MQLumeProcessSpreadMaintenance();
   MQLumeProcessPartialExits();
   if(!mqlumeConfiguration.tester && !mqlumeEngine.timer)
   { MQLumeFlushRuntimeState(false); MQLumePollCalendar(); }
   if(!mqlumeConfiguration.strategyEnvironmentAllowed) return;
   MQLumeReviewPendingModels();
   MQLumeExpirePending();
   MQLumeTrimPendingBook();
   bool sessionAllowed=MQLumeCheckSessionGuards(true);
   if(accountAllowed && sessionAllowed) MQLumeRefreshPendingLots();
   if(accountAllowed && sessionAllowed && (mqlumeNewsRearm.pending || MQLumeAnyModuleBarReady()) && MQLumeEntryAllowed(false))
   {
      if(mqlumeNewsRearm.pending)
      {
         for(int module=0;module<mqlumeConfiguration.moduleCount;module++)
            if(MQLumeStrategyEnabled(module,mqlumeConfiguration.quickSetup,mqlumeConfiguration.enabled))
               mqlumeEngine.moduleBars[module]=0;
         ZeroMemory(mqlumeNewsRearm);
         Print("MQLume news protection ended | reassessing current levels on first eligible tick");
      }
      MQLumeGenerateEntries();
   }
   if(mqlumeConfiguration.tester && MQLInfoInteger(MQL_VISUAL_MODE) && !mqlumeEngine.timer) MQLumeUpdatePanel();
}

void MQLumeProcessTick()
{
   MQLumeProcessTickCore();
   if(!mqlumeEngine.initialized || mqlumeEngine.worker || mqlumeEngine.closing) return;
   if(mqlumeCandidateLog.active && mqlumeEngine.quoteValid)
      UpdateMQLumeLearningQuote(mqlumeEngine.quote.bid,mqlumeEngine.quote.ask,mqlumeEngine.quote.time_msc>0?
         mqlumeEngine.quote.time_msc:(long)mqlumeEngine.quote.time*1000);
   if(!mqlumeConfiguration.tester && !mqlumeEngine.timer) ServiceMQLumeLearningLog();
}

void MQLumeProcessTimer()
{
   if(!mqlumeEngine.initialized || mqlumeEngine.worker || mqlumeEngine.closing || mqlumeConfiguration.testerNonGoldMode ||
      mqlumeConfiguration.testerDailyOrHigher || mqlumeConfiguration.fastBacktest) return;
   if(!mqlumeConfiguration.tester)
   {
      MQLumeBeginCycle();
      MQLumeCheckAccountGuards(true);
      MQLumeMaintainPositions();
      MQLumeProcessManualClose();
      MQLumeProcessManualPending();
      MQLumeProcessSpreadMaintenance();
   MQLumeProcessPartialExits();
      MQLumeDrainPendingReviews();
      MQLumePollCalendar();
   }
   MQLumeRefreshPermissions(true);
   MQLumeFlushRuntimeState(false);
   ServiceMQLumeLearningLog();
   MQLumeRefreshQuote();
   MQLumeUpdatePanel();
}

void MQLumeProcessTradeTransaction(const MqlTradeTransaction &transaction,const MqlTradeResult &result)
{
   if(!mqlumeEngine.initialized || mqlumeEngine.worker || mqlumeEngine.closing) return;
   MQLumeUpdateFilledLevel(transaction);
   if(transaction.type<=TRADE_TRANSACTION_ORDER_DELETE &&
      transaction.order_type>=ORDER_TYPE_BUY_STOP &&
      transaction.order_type<=ORDER_TYPE_SELL_STOP_LIMIT)
      mqlumeEngine.pendingDirty=true;
   if(LotScalingEnabled && !LotScalingUseEquity &&
      (MoonSizing==MQLumeSizing_Fixed || (MoonSizing==MQLumeSizing_Auto && !mqlumeConfiguration.tester)))
      MQLumeRefreshLotGrowth();
   if(transaction.symbol!="" && transaction.symbol!=mqlumeTrade.symbol) return;
   MQLumeMarkTelemetryDirty(mqlumeTelemetry,transaction,mqlumeTrade.symbol);
   mqlumeExecution.positionsDirty=true;
   MQLumeSchedulePositionCleanup(mqlumeTrade,mqlumeExecution);
   QueueMQLumeLearningTransaction(transaction,result,mqlumeEngine.quoteValid?mqlumeEngine.quote.bid:0,
      mqlumeEngine.quoteValid?mqlumeEngine.quote.ask:0,mqlumeEngine.quoteValid && mqlumeEngine.quote.time_msc>0?
      mqlumeEngine.quote.time_msc:(long)TimeCurrent()*1000);
}

void MQLumeProcessChartEvent(const int id,const string &sparam)
{
   if(mqlumeEngine.worker) { MQLumeCWWorkerChartEvent(mqlumeCalendarWorker,id,sparam); return; }
   if(!mqlumeEngine.initialized || mqlumeEngine.closing) return;
   MQLumePanelIntent intent=MQLumePanelCommand(id,sparam);
   if(intent==MQLume_PANEL_CANCEL_AND_PAUSE)
   {
      if(MQLumeManualCancelClick(mqlumeManual,GetTickCount64()))
      {
         ulong tickets[];
         bool complete=MQLumeManualPendingSnapshot(tickets);
         MQLumeManualSetPendingSnapshot(mqlumeManual,tickets,complete);
      }
      mqlumeEngine.paused=mqlumeManual.paused;
   }
   else if(intent==MQLume_PANEL_RESUME)
   {
      ulong tickets[];
      bool complete=MQLumeManualPendingSnapshot(tickets);
      bool cleaned=complete && ArraySize(tickets)==0?MQLumeManualCleanupFinished():false;
      MQLumeManualResume(mqlumeManual,complete,ArraySize(tickets),cleaned);
      mqlumeEngine.paused=mqlumeManual.paused;
   }
   else if(intent==MQLume_PANEL_CLOSE_TRADES)
   {
      if(MQLumeManualCloseClick(mqlumeManual,true,GetTickCount64())==MQLUME_CLOSE_CONFIRMED)
      {
         ulong identifiers[];
         bool complete=MQLumeManualPositionSnapshot(identifiers);
         MQLumeManualQueueClose(mqlumeManual,identifiers,complete);
      }
   }
   else if(intent==MQLume_PANEL_TOGGLE)
   { mqlumeEngine.panelVisible=!mqlumeEngine.panelVisible; mqlumeEngine.panelUserOverride=true; }
   else if(intent==MQLume_PANEL_EXECUTION) mqlumeEngine.executionVisible=!mqlumeEngine.executionVisible;
   else if(intent==MQLume_PANEL_MAIN) mqlumeEngine.executionVisible=false;
   if(intent!=MQLume_PANEL_NONE) { MQLumePanelInvalidate(); MQLumeUpdatePanel(); }
}

void MQLumeShutdownEngine(const int reason)
{
   if(mqlumeEngine.worker) return;
   mqlumeEngine.closing=true;
   if(mqlumeEngine.initialized)
   {
      MQLumeFlushRuntimeState(true);
      MQLumeSaveProp(mqlumeConfiguration.prop,mqlumeProp,mqlumeConfiguration.tester);
      MQLumeSaveNormalDaily(mqlumeConfiguration.normalDaily,mqlumeDaily,mqlumeConfiguration.tester);
      MQLumeCWDisposeTransport(mqlumeCalendar);
      CloseMQLumeLearningLog(reason);
      Print("MQLume ONNX summary | accepted=",mqlumeEngine.acceptedSignals," | primary_rejected=",mqlumeEngine.primaryRejects,
            " | consensus_rejected=",mqlumeEngine.consensusRejects," | failures=",mqlumeEngine.modelFailures,
            " | pending_reviews=",mqlumeEngine.pendingReviews," | pending_rejected=",mqlumeEngine.pendingRejected,
            " | cancelled=",mqlumeEngine.pendingCancelled);
   }
   EventKillTimer();
   ReleaseMQLumeModels();
   MQLumePanelDestroy();
   Comment("");
   mqlumeEngine.initialized=false;
}


int OnInit()
{
   if(!ValidateUserOrderComment()) return INIT_PARAMETERS_INCORRECT;
#ifdef MQLUME_BACKTEST_DEMO
   if(!MQLInfoInteger(MQL_TESTER))
   {
      const string message="Backtest Demo only. Please purchase the full version.\nhttps://mqlume.com";
      Print(message);
      Comment(message);
      return INIT_FAILED;
   }
#endif
   return MQLumeInitializeEngine();
}
void OnTick() { MQLumeProcessTick(); }
void OnTimer() { MQLumeProcessTimer(); }
void OnDeinit(const int reason)
{
#ifdef MQLUME_BACKTEST_DEMO
   if(!MQLInfoInteger(MQL_TESTER)) return;
#endif
   MQLumeShutdownEngine(reason);
}
void OnChartEvent(const int id,const long &lparam,const double &dparam,const string &sparam)
{
   MQLumeProcessChartEvent(id,sparam);
}
void OnTradeTransaction(const MqlTradeTransaction &transaction,const MqlTradeRequest &request,
                        const MqlTradeResult &result)
{
   MQLumeProcessTradeTransaction(transaction,result);
}


bool MQLumePanelEmbeddedImage(const int image,uint &pixels[],uint &width,uint &height)
{
   width=0;
   height=0;
   ArrayFree(pixels);
   switch(image)
   {
      case 0: return ResourceReadImage("::Images\\MQLumePanel0.bmp",pixels,width,height);
      case 1: return ResourceReadImage("::Images\\MQLumePanel1.bmp",pixels,width,height);
      case 2: return ResourceReadImage("::Images\\MQLumePanel2.bmp",pixels,width,height);
      default: return false;
   }
}

string MQLumeTradeLabel(const string observedOrderText)
{
   const string supplied=StrategyOrderComment(observedOrderText);
   const string brand="@MQLume";
   const int length=StringLen(supplied);
   if(length==0) return brand;
   string details="";
   int start=0;
   while(start<length)
   {
      const int found=StringFind(supplied,brand,start);
      if(found<0)
      {
         details+=StringSubstr(supplied,start);
         break;
      }
      if(found>start) details+=StringSubstr(supplied,start,found-start);
      start=found+StringLen(brand);
   }
   if(StringLen(details)==0) return brand;
   StringTrimLeft(details);
   if(StringLen(details)==0) return brand;
   StringTrimRight(details);
   if(StringLen(details)==0) return brand;
   // Reserve space for the brand; retain the trailing strategy information.
   const int detailLimit=23;
   if(StringLen(details)>detailLimit)
      details=StringSubstr(details,StringLen(details)-detailLimit);
   return brand+" "+details;
}

bool MQLumeIsStrategyCommentCore(const string text)
{
   const string known[]={"@MQLume","@MQLume Nova","@MQLume Apex","@MQLume Zenith","@MQLume Pulse","@MQLume Eclipse","@MQLume Orbit","@MQLume Halo","@MQLume Titan","@MQLume Comet","@MQLume M1","@MQLume M2","@MQLume M3","@MQLume M4","@MQLume M5","@MQLume M6","@MQLume M7","@MQLume M8","@MQLume M9","@MQLume TP1","@MQLume TP2","@MQLume TP3","@MQLume TP1+2","@MQLume TP1+3","@MQLume TP2+3","@MQLume TP1+2+3","@MQLume PARTIAL","@MQLume M1 TP1","@MQLume M1 TP2","@MQLume M1 TP3","@MQLume M1 TP1+2","@MQLume M1 TP1+3","@MQLume M1 TP2+3","@MQLume M1 TP1+2+3","@MQLume M1 PARTIAL","@MQLume M2 TP1","@MQLume M2 TP2","@MQLume M2 TP3","@MQLume M2 TP1+2","@MQLume M2 TP1+3","@MQLume M2 TP2+3","@MQLume M2 TP1+2+3","@MQLume M2 PARTIAL","@MQLume M3 TP1","@MQLume M3 TP2","@MQLume M3 TP3","@MQLume M3 TP1+2","@MQLume M3 TP1+3","@MQLume M3 TP2+3","@MQLume M3 TP1+2+3","@MQLume M3 PARTIAL","@MQLume M4 TP1","@MQLume M4 TP2","@MQLume M4 TP3","@MQLume M4 TP1+2","@MQLume M4 TP1+3","@MQLume M4 TP2+3","@MQLume M4 TP1+2+3","@MQLume M4 PARTIAL","@MQLume M5 TP1","@MQLume M5 TP2","@MQLume M5 TP3","@MQLume M5 TP1+2","@MQLume M5 TP1+3","@MQLume M5 TP2+3","@MQLume M5 TP1+2+3","@MQLume M5 PARTIAL","@MQLume M6 TP1","@MQLume M6 TP2","@MQLume M6 TP3","@MQLume M6 TP1+2","@MQLume M6 TP1+3","@MQLume M6 TP2+3","@MQLume M6 TP1+2+3","@MQLume M6 PARTIAL","@MQLume M7 TP1","@MQLume M7 TP2","@MQLume M7 TP3","@MQLume M7 TP1+2","@MQLume M7 TP1+3","@MQLume M7 TP2+3","@MQLume M7 TP1+2+3","@MQLume M7 PARTIAL","@MQLume M8 TP1","@MQLume M8 TP2","@MQLume M8 TP3","@MQLume M8 TP1+2","@MQLume M8 TP1+3","@MQLume M8 TP2+3","@MQLume M8 TP1+2+3","@MQLume M8 PARTIAL","@MQLume M9 TP1","@MQLume M9 TP2","@MQLume M9 TP3","@MQLume M9 TP1+2","@MQLume M9 TP1+3","@MQLume M9 TP2+3","@MQLume M9 TP1+2+3","@MQLume M9 PARTIAL"};
   for(int i=0;i<ArraySize(known);i++) if(text==known[i]) return true;
   string words[];
   if(StringSplit(text,' ',words)!=5 || words[0]!="@MQLume") return false;
   bool setup=words[1]=="ADV" || (StringLen(words[1])==2 && StringGetCharacter(words[1],0)=='S' &&
      StringGetCharacter(words[1],1)>='1' && StringGetCharacter(words[1],1)<='7');
   const string modules[]={"NOV","APE","ZEN","PUL","ECL","ORB","HAL","TIT","COM"};
   bool module=false; for(int i=0;i<9;i++) if(words[2]==modules[i]) module=true;
   return setup && module && StringLen(words[3])>=2 &&
      (StringSubstr(words[3],0,1)=="R" || StringSubstr(words[3],0,1)=="L") && StringFind(words[4],"TP")==0;
}

string StrategyOrderComment(const string observed)
{
   // Exact cores take precedence: a user suffix equal to a module name is not the module itself.
   if(MQLumeIsStrategyCommentCore(observed)) return observed;
   const int separator=StringFind(observed," | ");
   if(separator>=0)
   {
      string core=StringSubstr(observed,0,separator);
      if(MQLumeIsStrategyCommentCore(core)) return core;
   }
   string suffix=UserComment==""?"":" "+UserComment;
   if(suffix!="" && StringLen(observed)>StringLen(suffix) &&
      StringSubstr(observed,StringLen(observed)-StringLen(suffix))==suffix)
   {
      string core=StringSubstr(observed,0,StringLen(observed)-StringLen(suffix));
      if(MQLumeIsStrategyCommentCore(core)) return core;
   }
   return observed;
}

string AddUserOrderComment(const string supplied)
{
   const string core=StrategyOrderComment(supplied);
   if(UserComment=="") return core;
   return core+" "+UserComment;
}
bool ValidateUserOrderComment()
{
   if(StringLen(UserComment)>(DetailedOrderComments?4:USER_COMMENT_LIMIT) || StringFind(UserComment,"\r")>=0 ||
      StringFind(UserComment,"\n")>=0 || StringFind(UserComment,"\t")>=0)
   {
      Print("Custom order comment: use at most ",(DetailedOrderComments?4:USER_COMMENT_LIMIT)," characters without line breaks or tabs.");
      return false;
   }
   return true;
}


bool SendOrderWithUserComment(const MqlTradeRequest &request,MqlTradeResult &result)
{
   MqlTradeRequest outgoing=request;
   outgoing.comment=AddUserOrderComment(request.comment);
   return OrderSend(outgoing,result);
}
bool CheckOrderWithUserComment(const MqlTradeRequest &request,MqlTradeCheckResult &result)
{
   MqlTradeRequest outgoing=request;
   outgoing.comment=AddUserOrderComment(request.comment);
   return OrderCheck(outgoing,result);
}
