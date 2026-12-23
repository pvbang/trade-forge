//+------------------------------------------------------------------+
//|                            Account_DD_Statistics_Dashboard.mq5  |
//|                     Vu Tru EA Forex - @vutruea - t.me/vutruea   |
//+------------------------------------------------------------------+
//  INDICATOR THONG KE DRAWDOWN & HIEU SUAT TAI KHOAN (MT5)
//
//  Chuc nang chinh:
//   - Thong ke theo Ngay / Thang / Nam / Symbol / Magic Number
//   - Equity Drawdown thoi gian thuc (lay mau dinh ky bang Timer)
//   - Historical Balance Drawdown (tai tao tu cac deal DA DONG)
//   - Luu du lieu ra file CSV -> khong mat khi restart MT5 / VPS
//   - KHONG dat lenh, KHONG sua lenh, KHONG dong lenh
//
//  CAI DAT:
//   1) Copy file vao thu muc  MQL5\Indicators\
//   2) Mo MetaEditor, nhan F7 de compile (0 error)
//   3) Keo indicator vao bieu do bat ky
//
//  LUU Y QUAN TRONG:
//   - "Equity DD"     : chinh xac KE TU thoi diem indicator bat dau ghi du lieu.
//   - "Historical DD" : la BALANCE Drawdown tai tao tu deal dong,
//                       KHONG PHAI Equity DD chinh xac trong qua khu.
//   - Ngay/thang/nam duoc chia theo GIO SERVER cua san (TimeTradeServer).
//
//  Ghi chu ky thuat:
//   - Indicator KHONG nhan duoc su kien OnTradeTransaction (chi EA moi nhan).
//     Ham OnTradeTransaction van duoc viet san (neu ban doi sang EA se dung duoc),
//     con o che do indicator, deal moi duoc phat hien bang co che quet gia tang
//     (incremental poll) trong OnTimer voi cua so quet bu HistoryRescanBufferHours.
//+------------------------------------------------------------------+
#property copyright   "Vu Tru EA Forex - @vutruea"
#property link        "https://t.me/vutruea"
#property version     "1.00"
#property description "Account DD Statistics Dashboard - thong ke DD/hieu suat theo ngay, thang, nam, symbol, magic"
#property indicator_separate_window
#property indicator_height     620   // chieu cao mac dinh cua o rieng ben duoi chart
#property indicator_buffers 0
#property indicator_plots   0

//+------------------------------------------------------------------+
//| ENUM                                                             |
//+------------------------------------------------------------------+
enum ENUM_VOLUME_MODE
{
   VOLUME_CLOSED_DEALS,   // Tong volume cac deal DONG (chuan)
   VOLUME_OPENED_DEALS,   // Tong volume cac deal MO
   VOLUME_ROUND_TURN      // Round turn = volume dong x 2 (2 chieu mo+dong)
};

enum ENUM_DASH_PAGE
{
   PAGE_OVERVIEW = 0,
   PAGE_DAILY,
   PAGE_MONTHLY,
   PAGE_YEARLY,
   PAGE_SYMBOL,
   PAGE_MAGIC,
   PAGE_DAY_DETAIL
};

//+------------------------------------------------------------------+
//| INPUT                                                            |
//+------------------------------------------------------------------+
input group "=== LOC LICH SU ==="
input datetime HistoryFromDate         = D'2020.01.01 00:00'; // Quet lich su tu ngay
input bool     LoadAllAvailableHistory = true;                // Quet toan bo lich su co san
input string   FilterSymbols           = "";                  // Chi lay cac symbol (a,b,c) - rong = tat ca
input string   ExcludeSymbols          = "";                  // Loai tru symbol (a,b,c)
input string   FilterMagics            = "";                  // Chi lay cac magic (1,2,3) - rong = tat ca
input string   ExcludeMagics           = "";                  // Loai tru magic (1,2,3)
input bool     IncludeBuyDeals         = true;                // Tinh lenh BUY (deal dong vi the Buy)
input bool     IncludeSellDeals        = true;                // Tinh lenh SELL (deal dong vi the Sell)
input bool     IncludeManualTrades     = true;                // Tinh lenh tay (Magic = 0)
input bool     IncludeEADeals          = true;                // Tinh lenh EA (Magic != 0)
input bool     IncludeCommission       = true;                // Cong commission vao NetProfit
input bool     IncludeSwap             = true;                // Cong swap vao NetProfit
input bool     IncludeFee              = true;                // Cong fee vao NetProfit
input bool     IncludeEntryDealCharges = true;                // Tinh phi (comm/swap/fee) tren deal MO (IN)
input bool     IncludeBalanceOperations= false;               // Tinh balance correction vao thong ke
input bool     IncludeCreditOperations = false;               // Tinh credit/bonus vao thong ke
input bool     IncludeDepositWithdrawal= false;               // Tinh nap/rut vao thong ke
input ENUM_VOLUME_MODE VolumeMode      = VOLUME_CLOSED_DEALS; // Cach tinh tong lot
input int      HistoryRescanBufferHours= 24;                  // Cua so quet bu deal dong bo muon (gio)

input group "=== DRAWDOWN & MAU EQUITY ==="
input int      EquitySampleSeconds     = 5;      // Chu ky lay mau Equity (giay)
input double   WarningDDPercent        = 5.0;    // Nguong DD canh bao (mau vang)
input double   DangerDDPercent         = 10.0;   // Nguong DD nguy hiem (mau do)
input int      MaxEquitySamplesInMemory= 100000; // So mau Equity toi da trong RAM
input bool     EstimateHistoricalEquityDD = true;       // Uoc tinh Equity DD lich su tu gia qua khu
input ENUM_TIMEFRAMES HistEqDDTimeframe   = PERIOD_M1;  // Khung gia dung de uoc tinh
input int      HistEqDDMaxDays            = 90;         // Uoc tinh cho toi da bao nhieu ngay gan nhat

input group "=== MAGIC -> TEN BOT ==="
input string   MagicBotMap = "10001=EA Wukong;10002=EA HedgingBall;20001=EA DCA Am Duong;0=Manual"; // magic=ten;magic=ten
input bool     UseDealCommentAsFallbackBotName = true; // Dung comment deal lam ten bot du phong

input group "=== LUU FILE ==="
input bool     SaveDataToFiles         = true;   // Bat luu du lieu ra file
input bool     UseCommonFolder         = false;  // Luu vao thu muc Common cua MT5
input string   DataFolderName          = "AccountDDStatistics"; // Ten thu muc du lieu
input string   CsvSeparator            = ";";    // Dau phan cach CSV
input int      FileSaveIntervalSeconds = 60;     // Chu ky ghi file (giay)

input group "=== GIAO DIEN ==="
input bool     EnablePanel             = true;                 // Bat dashboard
input ENUM_BASE_CORNER PanelCorner     = CORNER_LEFT_UPPER;    // Goc neo panel (khuyen nghi LEFT_UPPER)
input int      PanelX                  = 10;                   // Vi tri X
input int      PanelY                  = 20;                   // Vi tri Y
input int      PanelWidth              = 1100;                 // Rong panel
input int      PanelHeight             = 650;                  // Cao panel
input bool     AutoFitChart            = true;                 // Panel tu phong to phu kin chart
input int      SubWindowHeight         = 620;                  // Chieu cao o cua so rieng (pixel, 0 = tu do)
input bool     HideChartCandles        = false;                // An luon nen/lich su lenh o chart chinh
input string   FontName                = "Arial";              // Font chu
input int      HeaderFontSize          = 11;                   // Co chu tieu de
input int      CellFontSize            = 10;                   // Co chu o du lieu
input color    PanelBackgroundColor    = C'25,25,30';          // Nen panel
input color    HeaderBackgroundColor   = C'45,45,55';          // Nen tieu de
input color    TextColor               = clrWhite;             // Mau chu
input color    PositiveColor           = clrLimeGreen;         // Mau duong
input color    NegativeColor           = clrTomato;            // Mau am
input color    WarningColor            = clrGold;              // Mau canh bao
input color    NeutralColor            = clrSilver;            // Mau trung tinh
input color    GridColor               = C'75,75,85';          // Mau luoi/vien
input color    RowColor1               = C'31,34,41';          // Nen dong le (o ngay)
input color    RowColor2               = C'24,27,33';          // Nen dong chan (o ngay)
input int      RowsPerPage             = 15;                   // So dong moi trang
input bool     ShowOnlyLosingSymbols   = false;                // Chi hien symbol dang lo
input bool     EnableEquityCurve       = true;                 // Hien sparkline Equity hom nay
input bool     EnableBalanceCurve      = true;                 // Hien thong tin duong Balance
input int      DashboardRefreshSeconds = 2;                    // Chu ky cap nhat giao dien (giay)

input group "=== DEBUG ==="
input bool     DebugMode               = false;  // In chi tiet deal ra Journal
input double   CalculationTolerance    = 0.01;   // Sai so cho phep khi doi chieu tong

//+------------------------------------------------------------------+
//| STRUCT                                                           |
//+------------------------------------------------------------------+
// Ban ghi 1 deal da phan loai
struct DealRecord
{
   ulong            ticket;
   ulong            position_id;
   datetime         time;
   long             time_msc;
   string           symbol;
   long             magic;
   ENUM_DEAL_TYPE   deal_type;
   ENUM_DEAL_ENTRY  entry;
   double           volume;        // volume duoc cong vao thong ke (da nhan he so VolumeMode)
   double           profit;
   double           swap;
   double           commission;
   double           fee;
   double           net_profit;    // ket qua rong theo cac tuy chon Include*
   string           comment;
   bool             is_balance;    // deal dang balance/credit/deposit...
   bool             stats_balance; // balance op nay CO duoc tinh vao thong ke khong
   bool             counts_result; // deal OUT/OUT_BY hop le -> tinh day du (deal count, win/loss)
   bool             counts_volume; // co cong volume vao tong lot khong
   bool             counts_charge; // deal IN chi tinh phi (commission/swap/fee)
};

// Thong ke chung cho 1 giai doan (ngay/thang/nam)
struct PeriodStats
{
   string   key;
   bool     has_start;
   double   start_balance;
   double   end_balance;
   double   gross_profit;
   double   gross_loss;       // luon >= 0 (tri tuyet doi)
   double   net_profit;
   double   commission;
   double   swap;
   double   fee;
   double   total_volume;
   int      closed_deals;
   int      winning_deals;
   int      losing_deals;
   int      breakeven_deals;
   double   peak_balance;
   double   max_bal_dd_money;
   double   max_bal_dd_percent;
};

// Thong ke 1 ngay (co them phan Equity thoi gian thuc)
struct DailyStatistics
{
   PeriodStats p;
   datetime day_start;
   double   peak_equity;             // 0 = chua co du lieu
   double   lowest_equity;           // 0 = chua co du lieu
   double   max_equity_dd_money;
   double   max_equity_dd_percent;
   bool     eq_est;                  // true = Equity DD la so UOC TINH tu gia lich su
   double   dd_from_start_money;     // DD so voi so du dau ngay
   double   dd_from_start_percent;
   string   best_symbol;
   string   worst_symbol;
   long     best_magic;
   long     worst_magic;
   bool     has_best_magic;
   bool     has_worst_magic;
};

// Thong ke theo Symbol
struct SymbolStatistics
{
   string   symbol;
   double   gross_profit;
   double   gross_loss;
   double   net_profit;
   double   negative_amount;   // tong tri tuyet doi cac deal am
   double   commission;
   double   swap;
   double   fee;
   double   total_volume;
   int      closed_deals;
   int      wins;
   int      losses;
   int      breakeven;
   string   best_day;
   double   best_day_net;
   string   worst_day;
   double   worst_day_net;
   long     best_magic;
   long     worst_magic;
   bool     has_bm;
   bool     has_wm;
};

// Thong ke theo Magic
struct MagicStatistics
{
   long     magic;
   string   bot_name;
   double   gross_profit;
   double   gross_loss;
   double   net_profit;
   double   negative_amount;
   double   commission;
   double   swap;
   double   fee;
   double   total_volume;
   int      closed_deals;
   int      wins;
   int      losses;
   int      breakeven;
   double   running_net;   // duong luy ke loi nhuan cua rieng magic nay
   double   peak_net;
   double   max_dd;        // max DD (tien) tren duong luy ke cua magic
   datetime first_trade;
   datetime last_trade;
   string   best_symbol;
   string   worst_symbol;
};

// 1 mau Equity
struct EquitySample
{
   datetime time;
   double   balance;
   double   equity;
   double   floating_pl;
   double   peak;
   double   dd;
   double   max_dd;
};

// Bang tally comment theo magic (nhan dien ten bot du phong)
struct CommentRow
{
   long     magic;
   string   cmt;
   int      cnt;
};

// Bang net theo (magic, symbol) - phuc vu best/worst symbol cua magic va nguoc lai
struct MagicSymbolRow
{
   long     magic;
   string   symbol;
   double   net;
};

// Phan ra theo ngay: net cua tung symbol trong tung ngay
struct DaySymbolRow
{
   string   date_key;
   string   symbol;
   double   net;
   double   lot;
   int      deals;
   int      wins;
   int      losses;
};

// Phan ra theo ngay: net cua tung magic trong tung ngay
struct DayMagicRow
{
   string   date_key;
   long     magic;
   double   net;
   double   lot;
   int      deals;
   int      wins;
   int      losses;
};

//+------------------------------------------------------------------+
//| GLOBAL                                                           |
//+------------------------------------------------------------------+
string   g_prefix        = "ADDSTAT_";   // prefix cho toan bo chart object
long     g_login         = 0;
string   g_server        = "";
string   g_currency      = "";
string   g_fileBase      = "";
datetime g_lastServerTime= 0;

// Kho thong ke
DailyStatistics   g_daily[];
PeriodStats       g_monthly[];
PeriodStats       g_yearly[];
SymbolStatistics  g_symbols[];
MagicStatistics   g_magics[];
EquitySample      g_samples[];
CommentRow        g_cmtRows[];
MagicSymbolRow    g_msRows[];
DaySymbolRow      g_daySymRows[];
DayMagicRow       g_dayMagRows[];

// Danh sach Deal Ticket da xu ly (sap xep tang dan -> binary search)
ulong    g_tickets[];

// Bo tich luy trong-ngay (phuc vu best/worst symbol/magic tung ngay + trang chi tiet)
string   g_accDayKey = "";
string   g_accSym[];
double   g_accSymNet[];
double   g_accSymLot[];
int      g_accSymDeals[];
int      g_accSymWins[];
int      g_accSymLoss[];
long     g_accMag[];
double   g_accMagNet[];
double   g_accMagLot[];
int      g_accMagDeals[];
int      g_accMagWins[];
int      g_accMagLoss[];

// Trang thai duong Balance tai tao (Historical Balance DD)
bool     g_curveStarted   = false;
double   g_initialBalance = 0.0;
double   g_runBalance     = 0.0;
double   g_peakBalance    = 0.0;
double   g_accMaxBalDD    = 0.0;   // max Balance DD toan tai khoan (tien)
double   g_accMaxBalDDPct = 0.0;
string   g_curveDayKey    = "";
string   g_curveMonthKey  = "";
string   g_curveYearKey   = "";

// Tong toan tai khoan
double   g_totalNet = 0.0, g_totalGrossP = 0.0, g_totalGrossL = 0.0;
double   g_totalVolume = 0.0, g_totalComm = 0.0, g_totalSwap = 0.0, g_totalFee = 0.0;
int      g_totalDeals = 0, g_totalWins = 0, g_totalLosses = 0, g_totalBE = 0;
int      g_curWinStreak = 0, g_curLossStreak = 0, g_maxWinStreak = 0, g_maxLossStreak = 0;
long     g_lastDealTimeSec = 0;   // thoi gian deal cuoi cung da xu ly (giay)

// Bo loc da phan tich
string   g_fltSym[];
string   g_excSym[];
long     g_fltMag[];
long     g_excMag[];
long     g_mapMagic[];
string   g_mapName[];

// Equity hom nay
string   g_todayKey = "";
double   g_curEquityDD = 0.0, g_curEquityDDPct = 0.0;

// UI / lich trinh
ENUM_DASH_PAGE g_page = PAGE_OVERVIEW;
int      g_pageOffset[7];
int      g_selectedDay = -1;      // index trong g_daily
int      g_rowDayIndex[];         // map dong hien thi -> index g_daily
int      g_poolRows = 17;
int      g_px = 10, g_py = 20, g_pw = 1100, g_ph = 650;   // hinh hoc panel thuc te
int      g_rowH = 20;                                     // chieu cao 1 dong (o ngay)
int      g_rowsPerPage = 15;                              // so dong hien thi thuc te
double   g_colScale = 1.0;                                // he so gian cot theo be rong
int      g_lastCw = 0, g_lastCh = 0;                      // kich thuoc chart lan truoc
long     g_savedChartShow = 1;                            // trang thai CHART_SHOW truoc khi an
int      g_subwin = 0;                                    // chi so cua so rieng cua indicator
bool     g_dataDirty = true;
bool     g_uiDirty = true;
bool     g_fileDirty = true;
int      g_secSample = 0, g_secRefresh = 0, g_secSave = 0;
int      g_lastSavedSample = 0;   // index mau equity da ghi file
string   g_statusText = "";

#define ADD_MAX_COLS 14
#define ADD_EPS 0.0000001

//+------------------------------------------------------------------+
//| THOI GIAN THEO GIO SERVER                                        |
//+------------------------------------------------------------------+
datetime GetServerTime()
{
   datetime t = TimeTradeServer();
   if(t <= 0) t = TimeCurrent();
   if(t <= 0) t = g_lastServerTime;      // mat ket noi: giu thoi gian cuoi cung
   if(t >  0) g_lastServerTime = t;
   return(t);
}

datetime StartOfServerDay(datetime value)
{
   MqlDateTime s; TimeToStruct(value, s);
   s.hour = 0; s.min = 0; s.sec = 0;
   return(StructToTime(s));
}

datetime EndOfServerDay(datetime value)
{
   return(StartOfServerDay(value) + 86399);
}

datetime StartOfServerMonth(datetime value)
{
   MqlDateTime s; TimeToStruct(value, s);
   s.day = 1; s.hour = 0; s.min = 0; s.sec = 0;
   return(StructToTime(s));
}

datetime EndOfServerMonth(datetime value)
{
   MqlDateTime s; TimeToStruct(value, s);
   s.mon++; if(s.mon > 12) { s.mon = 1; s.year++; }
   s.day = 1; s.hour = 0; s.min = 0; s.sec = 0;
   return(StructToTime(s) - 1);
}

datetime StartOfServerYear(datetime value)
{
   MqlDateTime s; TimeToStruct(value, s);
   s.mon = 1; s.day = 1; s.hour = 0; s.min = 0; s.sec = 0;
   return(StructToTime(s));
}

datetime EndOfServerYear(datetime value)
{
   MqlDateTime s; TimeToStruct(value, s);
   s.year++; s.mon = 1; s.day = 1; s.hour = 0; s.min = 0; s.sec = 0;
   return(StructToTime(s) - 1);
}

string GetDateKey(datetime value)
{
   MqlDateTime s; TimeToStruct(value, s);
   return(StringFormat("%04d.%02d.%02d", s.year, s.mon, s.day));
}

string GetMonthKey(datetime value)
{
   MqlDateTime s; TimeToStruct(value, s);
   return(StringFormat("%04d.%02d", s.year, s.mon));
}

string GetYearKey(datetime value)
{
   MqlDateTime s; TimeToStruct(value, s);
   return(StringFormat("%04d", s.year));
}

//+------------------------------------------------------------------+
//| DINH DANG & CHUOI                                                |
//+------------------------------------------------------------------+
string FormatMoney(const double value)   { return(DoubleToString(value, 2)); }
string FormatPercent(const double value) { return(DoubleToString(value, 2) + "%"); }
string FormatVolume(const double value)  { return(DoubleToString(value, 2)); }

string FormatPF(const double gp, const double gl)
{
   if(gl <= ADD_EPS) return(gp > ADD_EPS ? "INF" : "0.00");
   return(DoubleToString(gp / gl, 2));
}

double WinRateOf(const int wins, const int total)
{
   if(total <= 0) return(0.0);
   return(100.0 * wins / total);
}

double PFOf(const double gp, const double gl)
{
   if(gl <= ADD_EPS) return(gp > ADD_EPS ? 999999.0 : 0.0);
   return(gp / gl);
}

// Cat chuoi qua dai de khong tran cot
string TruncText(string s, const int maxLen)
{
   if(StringLen(s) <= maxLen) return(s);
   return(StringSubstr(s, 0, maxLen - 2) + "..");
}

// Lam sach ten file (bo ky tu khong hop le)
string SanitizeFileName(const string value)
{
   string out = "";
   int n = StringLen(value);
   for(int i = 0; i < n; i++)
   {
      ushort c = StringGetCharacter(value, i);
      bool ok = ((c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') ||
                 (c >= 'a' && c <= 'z') || c == '-' || c == '_' || c == '.');
      if(ok) out += ShortToString(c);
      else   out += "_";
   }
   if(out == "") out = "Server";
   return(out);
}

// Lam sach comment deal (bo ky tu dieu khien, gioi han do dai)
string CleanComment(string s)
{
   string out = "";
   int n = StringLen(s);
   for(int i = 0; i < n; i++)
   {
      ushort c = StringGetCharacter(s, i);
      if(c < 32) continue;
      if(c == StringGetCharacter(CsvSeparator, 0)) { out += " "; continue; }
      out += ShortToString(c);
   }
   StringTrimLeft(out);
   StringTrimRight(out);
   if(StringLen(out) > 24) out = StringSubstr(out, 0, 24);
   return(out);
}

//+------------------------------------------------------------------+
//| PHAN TICH INPUT: bo loc & bang Magic->Bot                        |
//+------------------------------------------------------------------+
void ParseStringList(const string src, string &out[])
{
   ArrayResize(out, 0);
   if(StringLen(src) == 0) return;
   string parts[];
   int n = StringSplit(src, ',', parts);
   for(int i = 0; i < n; i++)
   {
      string s = parts[i];
      StringTrimLeft(s); StringTrimRight(s);
      if(StringLen(s) == 0) continue;
      int k = ArraySize(out);
      ArrayResize(out, k + 1);
      out[k] = s;
   }
}

void ParseMagicList(const string src, long &out[])
{
   ArrayResize(out, 0);
   if(StringLen(src) == 0) return;
   string parts[];
   int n = StringSplit(src, ',', parts);
   for(int i = 0; i < n; i++)
   {
      string s = parts[i];
      StringTrimLeft(s); StringTrimRight(s);
      if(StringLen(s) == 0) continue;
      int k = ArraySize(out);
      ArrayResize(out, k + 1);
      out[k] = StringToInteger(s);
   }
}

void ParseMagicBotMap()
{
   ArrayResize(g_mapMagic, 0);
   ArrayResize(g_mapName, 0);
   if(StringLen(MagicBotMap) == 0) return;
   string pairs[];
   int n = StringSplit(MagicBotMap, ';', pairs);
   for(int i = 0; i < n; i++)
   {
      string kv[];
      if(StringSplit(pairs[i], '=', kv) != 2) continue;
      string k = kv[0], v = kv[1];
      StringTrimLeft(k); StringTrimRight(k);
      StringTrimLeft(v); StringTrimRight(v);
      if(StringLen(k) == 0) continue;
      int idx = ArraySize(g_mapMagic);
      ArrayResize(g_mapMagic, idx + 1);
      ArrayResize(g_mapName,  idx + 1);
      g_mapMagic[idx] = StringToInteger(k);
      g_mapName[idx]  = v;
   }
}

bool InStringList(const string &arr[], const string v)
{
   for(int i = 0; i < ArraySize(arr); i++)
      if(arr[i] == v) return(true);
   return(false);
}

bool InMagicList(const long &arr[], const long v)
{
   for(int i = 0; i < ArraySize(arr); i++)
      if(arr[i] == v) return(true);
   return(false);
}

// Kiem tra symbol/magic co qua duoc bo loc nguoi dung khong
bool PassesSymbolFilter(const string sym)
{
   if(ArraySize(g_fltSym) > 0 && !InStringList(g_fltSym, sym)) return(false);
   if(InStringList(g_excSym, sym)) return(false);
   return(true);
}

bool PassesMagicFilter(const long magic)
{
   if(ArraySize(g_fltMag) > 0 && !InMagicList(g_fltMag, magic)) return(false);
   if(InMagicList(g_excMag, magic)) return(false);
   if(magic == 0 && !IncludeManualTrades) return(false);
   if(magic != 0 && !IncludeEADeals)      return(false);
   return(true);
}

//+------------------------------------------------------------------+
//| DANH SACH DEAL TICKET DA XU LY (chong tinh trung)                |
//+------------------------------------------------------------------+
bool IsDealAlreadyProcessed(const ulong ticket)
{
   int lo = 0, hi = ArraySize(g_tickets) - 1;
   while(lo <= hi)
   {
      int m = (lo + hi) / 2;
      if(g_tickets[m] == ticket) return(true);
      if(g_tickets[m] < ticket)  lo = m + 1;
      else                       hi = m - 1;
   }
   return(false);
}

// Them ticket giu nguyen thu tu sap xep (dung khi chay runtime, so luong it)
void AddTicketSorted(const ulong ticket)
{
   int n = ArraySize(g_tickets);
   int lo = 0, hi = n - 1, pos = n;
   while(lo <= hi)
   {
      int m = (lo + hi) / 2;
      if(g_tickets[m] == ticket) return;
      if(g_tickets[m] < ticket) lo = m + 1;
      else { pos = m; hi = m - 1; }
   }
   if(pos == n && lo < n) pos = lo;
   if(lo >= n) pos = n;
   ArrayResize(g_tickets, n + 1, 4096);
   for(int i = n; i > pos; i--) g_tickets[i] = g_tickets[i - 1];
   g_tickets[pos] = ticket;
}

// Them nhanh khi quet bulk (khong sap xep) -> goi ArraySort sau khi quet xong
void AddTicketBulk(const ulong ticket)
{
   int n = ArraySize(g_tickets);
   ArrayResize(g_tickets, n + 1, 65536);
   g_tickets[n] = ticket;
}

//+------------------------------------------------------------------+
//| KHOI TAO / TIM KIEM CAC BAN GHI THONG KE                         |
//+------------------------------------------------------------------+
void InitPeriod(PeriodStats &p, const string key)
{
   p.key = key;
   p.has_start = false;
   p.start_balance = 0; p.end_balance = 0;
   p.gross_profit = 0; p.gross_loss = 0; p.net_profit = 0;
   p.commission = 0; p.swap = 0; p.fee = 0; p.total_volume = 0;
   p.closed_deals = 0; p.winning_deals = 0; p.losing_deals = 0; p.breakeven_deals = 0;
   p.peak_balance = 0; p.max_bal_dd_money = 0; p.max_bal_dd_percent = 0;
}

int FindDaily(const string key)
{
   for(int i = ArraySize(g_daily) - 1; i >= 0; i--)
      if(g_daily[i].p.key == key) return(i);
   return(-1);
}

int FindOrCreateDaily(const string key)
{
   int idx = FindDaily(key);
   if(idx >= 0) return(idx);
   int n = ArraySize(g_daily);
   ArrayResize(g_daily, n + 1, 512);
   InitPeriod(g_daily[n].p, key);
   // key dang YYYY.MM.DD -> chuyen ve datetime dau ngay
   g_daily[n].day_start = StringToTime(key + " 00:00:00");
   g_daily[n].peak_equity = 0; g_daily[n].lowest_equity = 0;
   g_daily[n].max_equity_dd_money = 0; g_daily[n].max_equity_dd_percent = 0;
   g_daily[n].dd_from_start_money = 0; g_daily[n].dd_from_start_percent = 0;
   g_daily[n].best_symbol = ""; g_daily[n].worst_symbol = "";
   g_daily[n].best_magic = 0; g_daily[n].worst_magic = 0;
   g_daily[n].has_best_magic = false; g_daily[n].has_worst_magic = false;
   return(n);
}

int FindOrCreatePeriod(PeriodStats &arr[], const string key)
{
   for(int i = ArraySize(arr) - 1; i >= 0; i--)
      if(arr[i].key == key) return(i);
   int n = ArraySize(arr);
   ArrayResize(arr, n + 1, 64);
   InitPeriod(arr[n], key);
   return(n);
}

int FindOrCreateSymbol(const string sym)
{
   for(int i = 0; i < ArraySize(g_symbols); i++)
      if(g_symbols[i].symbol == sym) return(i);
   int n = ArraySize(g_symbols);
   ArrayResize(g_symbols, n + 1, 32);
   g_symbols[n].symbol = sym;
   g_symbols[n].gross_profit = 0; g_symbols[n].gross_loss = 0; g_symbols[n].net_profit = 0;
   g_symbols[n].negative_amount = 0; g_symbols[n].commission = 0; g_symbols[n].swap = 0;
   g_symbols[n].fee = 0; g_symbols[n].total_volume = 0;
   g_symbols[n].closed_deals = 0; g_symbols[n].wins = 0; g_symbols[n].losses = 0; g_symbols[n].breakeven = 0;
   g_symbols[n].best_day = ""; g_symbols[n].worst_day = "";
   g_symbols[n].best_day_net = 0; g_symbols[n].worst_day_net = 0;
   g_symbols[n].best_magic = 0; g_symbols[n].worst_magic = 0;
   g_symbols[n].has_bm = false; g_symbols[n].has_wm = false;
   return(n);
}

int FindOrCreateMagic(const long magic)
{
   for(int i = 0; i < ArraySize(g_magics); i++)
      if(g_magics[i].magic == magic) return(i);
   int n = ArraySize(g_magics);
   ArrayResize(g_magics, n + 1, 32);
   g_magics[n].magic = magic;
   g_magics[n].bot_name = "";
   g_magics[n].gross_profit = 0; g_magics[n].gross_loss = 0; g_magics[n].net_profit = 0;
   g_magics[n].negative_amount = 0; g_magics[n].commission = 0; g_magics[n].swap = 0;
   g_magics[n].fee = 0; g_magics[n].total_volume = 0;
   g_magics[n].closed_deals = 0; g_magics[n].wins = 0; g_magics[n].losses = 0; g_magics[n].breakeven = 0;
   g_magics[n].running_net = 0; g_magics[n].peak_net = 0; g_magics[n].max_dd = 0;
   g_magics[n].first_trade = 0; g_magics[n].last_trade = 0;
   g_magics[n].best_symbol = ""; g_magics[n].worst_symbol = "";
   return(n);
}

//+------------------------------------------------------------------+
//| TEN BOT THEO MAGIC                                               |
//+------------------------------------------------------------------+
void TallyComment(const long magic, const string rawCmt)
{
   if(!UseDealCommentAsFallbackBotName) return;
   string c = CleanComment(rawCmt);
   if(StringLen(c) == 0) return;
   for(int i = 0; i < ArraySize(g_cmtRows); i++)
   {
      if(g_cmtRows[i].magic == magic && g_cmtRows[i].cmt == c)
      { g_cmtRows[i].cnt++; return; }
   }
   int n = ArraySize(g_cmtRows);
   if(n >= 4000) return;    // gioi han an toan bo nho
   ArrayResize(g_cmtRows, n + 1, 256);
   g_cmtRows[n].magic = magic;
   g_cmtRows[n].cmt = c;
   g_cmtRows[n].cnt = 1;
}

string MostCommonComment(const long magic)
{
   string best = ""; int bestCnt = 0;
   for(int i = 0; i < ArraySize(g_cmtRows); i++)
   {
      if(g_cmtRows[i].magic != magic) continue;
      if(g_cmtRows[i].cnt > bestCnt) { bestCnt = g_cmtRows[i].cnt; best = g_cmtRows[i].cmt; }
   }
   return(best);
}

// Thu tu nhan dien: 1) MagicBotMap  2) comment pho bien nhat  3) "Magic N"
string GetBotNameByMagic(const long magic)
{
   for(int i = 0; i < ArraySize(g_mapMagic); i++)
      if(g_mapMagic[i] == magic) return(g_mapName[i]);
   if(UseDealCommentAsFallbackBotName)
   {
      string c = MostCommonComment(magic);
      if(StringLen(c) > 0) return(c);
   }
   return("Magic " + (string)magic);
}

//+------------------------------------------------------------------+
//| BANG (MAGIC, SYMBOL) -> NET                                      |
//+------------------------------------------------------------------+
void AddMagicSymbolNet(const long magic, const string sym, const double net)
{
   for(int i = 0; i < ArraySize(g_msRows); i++)
   {
      if(g_msRows[i].magic == magic && g_msRows[i].symbol == sym)
      { g_msRows[i].net += net; return; }
   }
   int n = ArraySize(g_msRows);
   ArrayResize(g_msRows, n + 1, 128);
   g_msRows[n].magic = magic;
   g_msRows[n].symbol = sym;
   g_msRows[n].net = net;
}

//+------------------------------------------------------------------+
//| BO TICH LUY TRONG NGAY + KHO PHAN RA THEO NGAY                   |
//+------------------------------------------------------------------+
// Ket thuc 1 ngay dang tich luy: day du lieu vao kho phan ra roi xoa bo dem
void FinalizeDayAccumulator()
{
   if(g_accDayKey == "") return;
   for(int i = 0; i < ArraySize(g_accSym); i++)
   {
      int n = ArraySize(g_daySymRows);
      ArrayResize(g_daySymRows, n + 1, 1024);
      g_daySymRows[n].date_key = g_accDayKey;
      g_daySymRows[n].symbol   = g_accSym[i];
      g_daySymRows[n].net      = g_accSymNet[i];
      g_daySymRows[n].lot      = g_accSymLot[i];
      g_daySymRows[n].deals    = g_accSymDeals[i];
      g_daySymRows[n].wins     = g_accSymWins[i];
      g_daySymRows[n].losses   = g_accSymLoss[i];
   }
   for(int i = 0; i < ArraySize(g_accMag); i++)
   {
      int n = ArraySize(g_dayMagRows);
      ArrayResize(g_dayMagRows, n + 1, 1024);
      g_dayMagRows[n].date_key = g_accDayKey;
      g_dayMagRows[n].magic    = g_accMag[i];
      g_dayMagRows[n].net      = g_accMagNet[i];
      g_dayMagRows[n].lot      = g_accMagLot[i];
      g_dayMagRows[n].deals    = g_accMagDeals[i];
      g_dayMagRows[n].wins     = g_accMagWins[i];
      g_dayMagRows[n].losses   = g_accMagLoss[i];
   }
   ArrayResize(g_accSym, 0);   ArrayResize(g_accSymNet, 0); ArrayResize(g_accSymLot, 0);
   ArrayResize(g_accSymDeals, 0); ArrayResize(g_accSymWins, 0); ArrayResize(g_accSymLoss, 0);
   ArrayResize(g_accMag, 0);   ArrayResize(g_accMagNet, 0); ArrayResize(g_accMagLot, 0);
   ArrayResize(g_accMagDeals, 0); ArrayResize(g_accMagWins, 0); ArrayResize(g_accMagLoss, 0);
   g_accDayKey = "";
}

void AccumulateDay(const string dayKey, const string sym, const long magic,
                   const double net, const double lot, const bool isResult,
                   const bool isWin, const bool isLoss)
{
   // Neu deal roi vao ngay khac ngay dang tich luy -> chot ngay cu truoc
   if(g_accDayKey != dayKey)
   {
      FinalizeDayAccumulator();
      g_accDayKey = dayKey;
   }
   // Theo symbol
   if(StringLen(sym) > 0)
   {
      int found = -1;
      for(int i = 0; i < ArraySize(g_accSym); i++)
         if(g_accSym[i] == sym) { found = i; break; }
      if(found < 0)
      {
         found = ArraySize(g_accSym);
         ArrayResize(g_accSym, found + 1);      ArrayResize(g_accSymNet, found + 1);
         ArrayResize(g_accSymLot, found + 1);   ArrayResize(g_accSymDeals, found + 1);
         ArrayResize(g_accSymWins, found + 1);  ArrayResize(g_accSymLoss, found + 1);
         g_accSym[found] = sym; g_accSymNet[found] = 0; g_accSymLot[found] = 0;
         g_accSymDeals[found] = 0; g_accSymWins[found] = 0; g_accSymLoss[found] = 0;
      }
      g_accSymNet[found] += net;
      g_accSymLot[found] += lot;
      if(isResult)
      {
         g_accSymDeals[found]++;
         if(isWin)  g_accSymWins[found]++;
         if(isLoss) g_accSymLoss[found]++;
      }
   }
   // Theo magic
   {
      int found = -1;
      for(int i = 0; i < ArraySize(g_accMag); i++)
         if(g_accMag[i] == magic) { found = i; break; }
      if(found < 0)
      {
         found = ArraySize(g_accMag);
         ArrayResize(g_accMag, found + 1);      ArrayResize(g_accMagNet, found + 1);
         ArrayResize(g_accMagLot, found + 1);   ArrayResize(g_accMagDeals, found + 1);
         ArrayResize(g_accMagWins, found + 1);  ArrayResize(g_accMagLoss, found + 1);
         g_accMag[found] = magic; g_accMagNet[found] = 0; g_accMagLot[found] = 0;
         g_accMagDeals[found] = 0; g_accMagWins[found] = 0; g_accMagLoss[found] = 0;
      }
      g_accMagNet[found] += net;
      g_accMagLot[found] += lot;
      if(isResult)
      {
         g_accMagDeals[found]++;
         if(isWin)  g_accMagWins[found]++;
         if(isLoss) g_accMagLoss[found]++;
      }
   }
   // Cap nhat ngay best/worst symbol & magic cho ban ghi ngay nay
   int di = FindOrCreateDaily(dayKey);
   double bs = -DBL_MAX, ws = DBL_MAX;
   string bsym = "", wsym = "";
   for(int i = 0; i < ArraySize(g_accSym); i++)
   {
      if(g_accSymNet[i] > bs) { bs = g_accSymNet[i]; bsym = g_accSym[i]; }
      if(g_accSymNet[i] < ws) { ws = g_accSymNet[i]; wsym = g_accSym[i]; }
   }
   g_daily[di].best_symbol = bsym;
   g_daily[di].worst_symbol = wsym;
   double bm = -DBL_MAX, wm = DBL_MAX;
   long bmag = 0, wmag = 0; bool hb = false, hw = false;
   for(int i = 0; i < ArraySize(g_accMag); i++)
   {
      if(g_accMagNet[i] > bm) { bm = g_accMagNet[i]; bmag = g_accMag[i]; hb = true; }
      if(g_accMagNet[i] < wm) { wm = g_accMagNet[i]; wmag = g_accMag[i]; hw = true; }
   }
   g_daily[di].best_magic = bmag; g_daily[di].has_best_magic = hb;
   g_daily[di].worst_magic = wmag; g_daily[di].has_worst_magic = hw;
}

//+------------------------------------------------------------------+
//| PHAN LOAI & DOC 1 DEAL TU LICH SU                                |
//+------------------------------------------------------------------+
// NetProfit theo cong thuc: Profit + Swap + Commission + Fee (co the tat tung phan)
double CalculateDealNetProfit(const ulong ticket)
{
   double p = HistoryDealGetDouble(ticket, DEAL_PROFIT);
   double s = HistoryDealGetDouble(ticket, DEAL_SWAP);
   double c = HistoryDealGetDouble(ticket, DEAL_COMMISSION);
   double f = HistoryDealGetDouble(ticket, DEAL_FEE);
   double net = p;
   if(IncludeSwap)       net += s;
   if(IncludeCommission) net += c;
   if(IncludeFee)        net += f;
   return(net);
}

// Kiem tra deal co phai deal DONG lenh hop le (OUT / OUT_BY) khong
bool IsValidClosedTradeDeal(const ulong ticket)
{
   ENUM_DEAL_TYPE  dtype = (ENUM_DEAL_TYPE) HistoryDealGetInteger(ticket, DEAL_TYPE);
   ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(ticket, DEAL_ENTRY);
   if(dtype != DEAL_TYPE_BUY && dtype != DEAL_TYPE_SELL) return(false);
   // BAT BUOC: chi lay DEAL_ENTRY_OUT hoac DEAL_ENTRY_OUT_BY
   if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY) return(false);
   return(true);
}

// Doc deal tu lich su, phan loai kha nang dong gop vao thong ke.
// Tra ve true neu deal nay CO dong gop (result / charge / volume / balance-curve).
bool BuildDealRecord(const ulong ticket, DealRecord &d)
{
   d.ticket      = ticket;
   d.position_id = (ulong)HistoryDealGetInteger(ticket, DEAL_POSITION_ID);
   d.time        = (datetime)HistoryDealGetInteger(ticket, DEAL_TIME);
   d.time_msc    = HistoryDealGetInteger(ticket, DEAL_TIME_MSC);
   d.symbol      = HistoryDealGetString(ticket, DEAL_SYMBOL);
   d.magic       = HistoryDealGetInteger(ticket, DEAL_MAGIC);
   d.deal_type   = (ENUM_DEAL_TYPE) HistoryDealGetInteger(ticket, DEAL_TYPE);
   d.entry       = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(ticket, DEAL_ENTRY);
   d.profit      = HistoryDealGetDouble(ticket, DEAL_PROFIT);
   d.swap        = HistoryDealGetDouble(ticket, DEAL_SWAP);
   d.commission  = HistoryDealGetDouble(ticket, DEAL_COMMISSION);
   d.fee         = HistoryDealGetDouble(ticket, DEAL_FEE);
   d.volume      = 0.0;
   d.comment     = HistoryDealGetString(ticket, DEAL_COMMENT);
   d.is_balance  = false;
   d.stats_balance = false;
   d.counts_result = false;
   d.counts_volume = false;
   d.counts_charge = false;
   d.net_profit  = 0.0;

   if(d.time_msc <= 0) d.time_msc = (long)d.time * 1000;
   if(d.time <= 0) return(false);   // server tra thoi gian 0 -> bo qua an toan

   // ----- Nhom deal BALANCE / CREDIT / DEPOSIT... -----
   if(d.deal_type != DEAL_TYPE_BUY && d.deal_type != DEAL_TYPE_SELL)
   {
      // Bo qua cac deal huy lenh
      if(d.deal_type == DEAL_TYPE_BUY_CANCELED || d.deal_type == DEAL_TYPE_SELL_CANCELED)
         return(false);
      d.is_balance = true;
      d.net_profit = d.profit;   // so tien cua balance op
      if(d.deal_type == DEAL_TYPE_BALANCE)
         d.stats_balance = (IncludeDepositWithdrawal || IncludeBalanceOperations);
      else if(d.deal_type == DEAL_TYPE_CREDIT || d.deal_type == DEAL_TYPE_BONUS)
         d.stats_balance = IncludeCreditOperations;
      else
         d.stats_balance = IncludeBalanceOperations;
      return(true);   // luon dong gop vao duong Balance (curve)
   }

   // ----- Nhom deal BUY/SELL: ap bo loc symbol / magic / huong -----
   if(!PassesSymbolFilter(d.symbol)) return(false);
   if(!PassesMagicFilter(d.magic))   return(false);

   double rawVol = HistoryDealGetDouble(ticket, DEAL_VOLUME);

   if(d.entry == DEAL_ENTRY_OUT || d.entry == DEAL_ENTRY_OUT_BY)
   {
      // Deal DONG: deal type SELL nghia la dong vi the BUY, va nguoc lai
      bool closesBuy = (d.deal_type == DEAL_TYPE_SELL);
      if(closesBuy  && !IncludeBuyDeals)  return(false);
      if(!closesBuy && !IncludeSellDeals) return(false);
      d.counts_result = true;
      d.net_profit = CalculateDealNetProfit(ticket);
      if(VolumeMode == VOLUME_CLOSED_DEALS) { d.counts_volume = true; d.volume = rawVol; }
      if(VolumeMode == VOLUME_ROUND_TURN)   { d.counts_volume = true; d.volume = rawVol * 2.0; }
      return(true);
   }

   if(d.entry == DEAL_ENTRY_IN || d.entry == DEAL_ENTRY_INOUT)
   {
      // Deal MO (hoac dao chieu netting): KHONG tinh profit (tranh tinh trung),
      // chi tinh phi (neu bat) va volume (neu che do OPENED_DEALS).
      bool hasCharge = (IncludeEntryDealCharges &&
                        (MathAbs(d.commission) > ADD_EPS ||
                         MathAbs(d.swap) > ADD_EPS ||
                         MathAbs(d.fee) > ADD_EPS));
      bool hasVol = (VolumeMode == VOLUME_OPENED_DEALS);
      if(!hasCharge && !hasVol) return(false);
      if(hasCharge)
      {
         d.counts_charge = true;
         double net = 0;
         if(IncludeSwap)       net += d.swap;
         if(IncludeCommission) net += d.commission;
         if(IncludeFee)        net += d.fee;
         d.net_profit = net;
         if(MathAbs(net) <= ADD_EPS) d.counts_charge = false;
      }
      if(hasVol) { d.counts_volume = true; d.volume = rawVol; }
      return(d.counts_charge || d.counts_volume);
   }
   return(false);
}

//+------------------------------------------------------------------+
//| DUONG BALANCE TAI TAO (HISTORICAL BALANCE DRAWDOWN)              |
//+------------------------------------------------------------------+
void CurveApply(const DealRecord &d, const double amount)
{
   string dk = GetDateKey(d.time);
   string mk = GetMonthKey(d.time);
   string yk = GetYearKey(d.time);

   int di = FindOrCreateDaily(dk);
   int mi = FindOrCreatePeriod(g_monthly, mk);
   int yi = FindOrCreatePeriod(g_yearly, yk);

   // So du dau ky (chi ghi lan dau tien trong ky)
   if(!g_daily[di].p.has_start)  { g_daily[di].p.has_start = true;  g_daily[di].p.start_balance  = g_runBalance; g_daily[di].p.peak_balance  = g_runBalance; }
   if(!g_monthly[mi].has_start)  { g_monthly[mi].has_start = true;  g_monthly[mi].start_balance  = g_runBalance; g_monthly[mi].peak_balance  = g_runBalance; }
   if(!g_yearly[yi].has_start)   { g_yearly[yi].has_start = true;   g_yearly[yi].start_balance   = g_runBalance; g_yearly[yi].peak_balance   = g_runBalance; }

   g_runBalance += amount;

   // Cap nhat end balance
   g_daily[di].p.end_balance = g_runBalance;
   g_monthly[mi].end_balance = g_runBalance;
   g_yearly[yi].end_balance  = g_runBalance;

   // Peak & DD toan tai khoan
   if(g_runBalance > g_peakBalance) g_peakBalance = g_runBalance;
   double dd = g_peakBalance - g_runBalance;
   if(dd > g_accMaxBalDD)
   {
      g_accMaxBalDD = dd;
      g_accMaxBalDDPct = (g_peakBalance > ADD_EPS) ? 100.0 * dd / g_peakBalance : 0.0;
   }

   // Peak & DD trong ngay
   if(g_runBalance > g_daily[di].p.peak_balance) g_daily[di].p.peak_balance = g_runBalance;
   double ddd = g_daily[di].p.peak_balance - g_runBalance;
   if(ddd > g_daily[di].p.max_bal_dd_money)
   {
      g_daily[di].p.max_bal_dd_money = ddd;
      g_daily[di].p.max_bal_dd_percent = (g_daily[di].p.peak_balance > ADD_EPS) ? 100.0 * ddd / g_daily[di].p.peak_balance : 0.0;
   }
   // Trong thang
   if(g_runBalance > g_monthly[mi].peak_balance) g_monthly[mi].peak_balance = g_runBalance;
   double ddm = g_monthly[mi].peak_balance - g_runBalance;
   if(ddm > g_monthly[mi].max_bal_dd_money)
   {
      g_monthly[mi].max_bal_dd_money = ddm;
      g_monthly[mi].max_bal_dd_percent = (g_monthly[mi].peak_balance > ADD_EPS) ? 100.0 * ddm / g_monthly[mi].peak_balance : 0.0;
   }
   // Trong nam
   if(g_runBalance > g_yearly[yi].peak_balance) g_yearly[yi].peak_balance = g_runBalance;
   double ddy = g_yearly[yi].peak_balance - g_runBalance;
   if(ddy > g_yearly[yi].max_bal_dd_money)
   {
      g_yearly[yi].max_bal_dd_money = ddy;
      g_yearly[yi].max_bal_dd_percent = (g_yearly[yi].peak_balance > ADD_EPS) ? 100.0 * ddy / g_yearly[yi].peak_balance : 0.0;
   }
}

//+------------------------------------------------------------------+
//| AP DUNG 1 DEAL VAO TOAN BO THONG KE                              |
//+------------------------------------------------------------------+
void ApplyStatsToPeriod(PeriodStats &p, const DealRecord &d, const bool isWin, const bool isLoss)
{
   p.net_profit += d.net_profit;
   if(d.counts_result)
   {
      if(isWin)       { p.gross_profit += d.net_profit; p.winning_deals++; }
      else if(isLoss) { p.gross_loss   += MathAbs(d.net_profit); p.losing_deals++; }
      else            { p.breakeven_deals++; }
      p.closed_deals++;
   }
   if(!d.is_balance)
   {
      p.commission += d.commission;
      p.swap       += d.swap;
      p.fee        += d.fee;
   }
   if(d.counts_volume) p.total_volume += d.volume;
}

void UpdateDailyStatistics(const DealRecord &d, const bool isWin, const bool isLoss)
{
   int di = FindOrCreateDaily(GetDateKey(d.time));
   ApplyStatsToPeriod(g_daily[di].p, d, isWin, isLoss);
}

void UpdateMonthlyStatistics(const DealRecord &d, const bool isWin, const bool isLoss)
{
   int mi = FindOrCreatePeriod(g_monthly, GetMonthKey(d.time));
   ApplyStatsToPeriod(g_monthly[mi], d, isWin, isLoss);
}

void UpdateYearlyStatistics(const DealRecord &d, const bool isWin, const bool isLoss)
{
   int yi = FindOrCreatePeriod(g_yearly, GetYearKey(d.time));
   ApplyStatsToPeriod(g_yearly[yi], d, isWin, isLoss);
}

void UpdateSymbolStatistics(const DealRecord &d, const bool isWin, const bool isLoss)
{
   string sym = d.is_balance ? "BALANCE_OPS" : d.symbol;
   if(StringLen(sym) == 0) sym = "(no symbol)";
   int si = FindOrCreateSymbol(sym);
   g_symbols[si].net_profit += d.net_profit;
   if(d.counts_result)
   {
      if(isWin)       { g_symbols[si].gross_profit += d.net_profit; g_symbols[si].wins++; }
      else if(isLoss) { g_symbols[si].gross_loss += MathAbs(d.net_profit); g_symbols[si].losses++; }
      else            { g_symbols[si].breakeven++; }
      g_symbols[si].closed_deals++;
      if(isLoss) g_symbols[si].negative_amount += MathAbs(d.net_profit);
   }
   if(!d.is_balance)
   {
      g_symbols[si].commission += d.commission;
      g_symbols[si].swap += d.swap;
      g_symbols[si].fee += d.fee;
   }
   if(d.counts_volume) g_symbols[si].total_volume += d.volume;
}

void UpdateMagicStatistics(const DealRecord &d, const bool isWin, const bool isLoss)
{
   int mi = FindOrCreateMagic(d.is_balance ? 0 : d.magic);
   g_magics[mi].net_profit += d.net_profit;
   if(d.counts_result)
   {
      if(isWin)       { g_magics[mi].gross_profit += d.net_profit; g_magics[mi].wins++; }
      else if(isLoss) { g_magics[mi].gross_loss += MathAbs(d.net_profit); g_magics[mi].losses++; }
      else            { g_magics[mi].breakeven++; }
      g_magics[mi].closed_deals++;
      if(isLoss) g_magics[mi].negative_amount += MathAbs(d.net_profit);
      if(g_magics[mi].first_trade == 0 || d.time < g_magics[mi].first_trade) g_magics[mi].first_trade = d.time;
      if(d.time > g_magics[mi].last_trade) g_magics[mi].last_trade = d.time;
      TallyComment(d.magic, d.comment);
   }
   if(!d.is_balance)
   {
      g_magics[mi].commission += d.commission;
      g_magics[mi].swap += d.swap;
      g_magics[mi].fee += d.fee;
   }
   if(d.counts_volume) g_magics[mi].total_volume += d.volume;
   // Duong luy ke rieng cua magic -> max DD cua magic
   if(MathAbs(d.net_profit) > ADD_EPS || d.counts_result)
   {
      g_magics[mi].running_net += d.net_profit;
      if(g_magics[mi].running_net > g_magics[mi].peak_net) g_magics[mi].peak_net = g_magics[mi].running_net;
      double dd = g_magics[mi].peak_net - g_magics[mi].running_net;
      if(dd > g_magics[mi].max_dd) g_magics[mi].max_dd = dd;
   }
}

// Ham trung tam: moi deal chi di qua day DUNG MOT LAN (theo Deal Ticket)
bool ProcessDeal(const DealRecord &d)
{
   bool isWin  = (d.counts_result && d.net_profit >  CalculationTolerance);
   bool isLoss = (d.counts_result && d.net_profit < -CalculationTolerance);

   bool countStats = (d.counts_result || d.counts_charge || d.counts_volume ||
                      (d.is_balance && d.stats_balance));

   if(countStats)
   {
      double statNet = (d.is_balance && !d.stats_balance) ? 0.0 : d.net_profit;
      DealRecord tmp = d;
      if(d.is_balance && !d.stats_balance) tmp.net_profit = 0.0;

      UpdateDailyStatistics(tmp, isWin, isLoss);
      UpdateMonthlyStatistics(tmp, isWin, isLoss);
      UpdateYearlyStatistics(tmp, isWin, isLoss);
      UpdateSymbolStatistics(tmp, isWin, isLoss);
      UpdateMagicStatistics(tmp, isWin, isLoss);

      // Tong toan tai khoan
      g_totalNet += statNet;
      if(d.counts_result)
      {
         if(isWin)       { g_totalGrossP += d.net_profit; g_totalWins++; }
         else if(isLoss) { g_totalGrossL += MathAbs(d.net_profit); g_totalLosses++; }
         else            g_totalBE++;
         g_totalDeals++;
         // Chuoi thang/thua lien tiep
         if(isWin)  { g_curWinStreak++;  g_curLossStreak = 0; if(g_curWinStreak  > g_maxWinStreak)  g_maxWinStreak  = g_curWinStreak; }
         if(isLoss) { g_curLossStreak++; g_curWinStreak  = 0; if(g_curLossStreak > g_maxLossStreak) g_maxLossStreak = g_curLossStreak; }
      }
      if(!d.is_balance)
      {
         g_totalComm += d.commission;
         g_totalSwap += d.swap;
         g_totalFee  += d.fee;
      }
      if(d.counts_volume) g_totalVolume += d.volume;

      // Phan ra theo ngay + best/worst symbol/magic trong ngay
      if(!d.is_balance)
      {
         AccumulateDay(GetDateKey(d.time), d.symbol, d.magic, statNet,
                       d.counts_volume ? d.volume : 0.0,
                       d.counts_result, isWin, isLoss);
         AddMagicSymbolNet(d.magic, d.symbol, statNet);
      }
   }

   // Duong Balance: LUON cong balance-op (nap/rut...) de duong khop so du thuc te,
   // con trade thi cong net (result + entry charges).
   double curveAmt = d.is_balance ? d.profit : d.net_profit;
   if(MathAbs(curveAmt) > 0.0 || d.counts_result)
      CurveApply(d, curveAmt);

   if(d.time > (datetime)g_lastDealTimeSec) g_lastDealTimeSec = (long)d.time;

   if(DebugMode && (d.counts_result || d.is_balance))
      PrintFormat("[ADDSTAT] deal=%I64u time=%s sym=%s magic=%I64d entry=%d vol=%.2f p=%.2f sw=%.2f cm=%.2f fe=%.2f net=%.2f key=%s",
                  d.ticket, TimeToString(d.time, TIME_DATE|TIME_SECONDS), d.symbol, d.magic,
                  (int)d.entry, d.volume, d.profit, d.swap, d.commission, d.fee, d.net_profit,
                  GetDateKey(d.time));
   return(true);
}

// Xay lai duong Balance lich su tu danh sach deal DA SAP XEP theo thoi gian:
// InitialBalance = Balance hien tai - tong tat ca bien dong da quet,
// sau do cong don tung deal -> RunningBalance, PeakBalance, BalanceDD.
void RebuildHistoricalBalanceCurve(DealRecord &recs[])
{
   int nr = ArraySize(recs);
   double sumAll = 0.0;
   for(int i = 0; i < nr; i++)
      sumAll += (recs[i].is_balance ? recs[i].profit : recs[i].net_profit);
   g_initialBalance = AccountInfoDouble(ACCOUNT_BALANCE) - sumAll;
   g_runBalance  = g_initialBalance;
   g_peakBalance = g_initialBalance;
   g_curveStarted = true;
   for(int i = 0; i < nr; i++)
      ProcessDeal(recs[i]);
}

// Overload theo dung dac ta: xu ly 1 deal theo ticket (da HistorySelect truoc do)
bool ProcessDeal(const ulong ticket)
{
   if(IsDealAlreadyProcessed(ticket)) return(false);
   DealRecord d;
   if(!BuildDealRecord(ticket, d)) return(false);
   AddTicketSorted(ticket);
   return(ProcessDeal(d));
}

//+------------------------------------------------------------------+
//| SAP XEP DEAL THEO THOI GIAN (time_msc, ticket)                   |
//+------------------------------------------------------------------+
void SortDealRecords(DealRecord &arr[], const int lo, const int hi)
{
   if(lo >= hi) return;
   int i = lo, j = hi;
   int m = (lo + hi) / 2;
   long pT = arr[m].time_msc;
   ulong pK = arr[m].ticket;
   while(i <= j)
   {
      while(arr[i].time_msc < pT || (arr[i].time_msc == pT && arr[i].ticket < pK)) i++;
      while(arr[j].time_msc > pT || (arr[j].time_msc == pT && arr[j].ticket > pK)) j--;
      if(i <= j)
      {
         DealRecord t = arr[i];
         arr[i] = arr[j];
         arr[j] = t;
         i++; j--;
      }
   }
   if(lo < j) SortDealRecords(arr, lo, j);
   if(i < hi) SortDealRecords(arr, i, hi);
}

//+------------------------------------------------------------------+
//| QUET TOAN BO LICH SU MOT LAN (khi khoi tao)                      |
//+------------------------------------------------------------------+
bool LoadHistoricalDeals()
{
   datetime from = LoadAllAvailableHistory ? (datetime)0 : HistoryFromDate;
   datetime to   = GetServerTime() + 86400;
   ResetLastError();
   if(!HistorySelect(from, to))
   {
      PrintFormat("[ADDSTAT] HistorySelect that bai, err=%d", GetLastError());
      return(false);
   }
   int total = HistoryDealsTotal();
   PrintFormat("[ADDSTAT] Quet lich su: %d deal (tu %s)", total,
               (from == 0 ? "dau lich su" : TimeToString(from, TIME_DATE)));

   DealRecord recs[];
   ArrayResize(recs, 0, 4096);

   for(int i = 0; i < total; i++)
   {
      ulong ticket = HistoryDealGetTicket(i);
      if(ticket == 0) continue;
      AddTicketBulk(ticket);   // danh dau MOI ticket da xem -> khong bao gio xu ly lai
      DealRecord d;
      if(!BuildDealRecord(ticket, d)) continue;
      if(!LoadAllAvailableHistory && d.time < HistoryFromDate) continue;
      int n = ArraySize(recs);
      ArrayResize(recs, n + 1, 4096);
      recs[n] = d;
   }

   // Sap xep ticket 1 lan de binary search
   if(ArraySize(g_tickets) > 1) ArraySort(g_tickets);

   int nr = ArraySize(recs);
   if(nr > 1) SortDealRecords(recs, 0, nr - 1);

   // Xay lai duong Balance lich su + toan bo thong ke tu danh sach deal da sap xep
   RebuildHistoricalBalanceCurve(recs);

   ArrayFree(recs);
   PrintFormat("[ADDSTAT] Da xu ly xong. Deal dong hop le: %d | Net: %.2f | Initial balance (tai tao): %.2f",
               g_totalDeals, g_totalNet, g_initialBalance);
   return(true);
}

//+------------------------------------------------------------------+
//| QUET GIA TANG: phat hien deal moi khi dang chay                  |
//+------------------------------------------------------------------+
void CheckForNewDeals()
{
   datetime now  = GetServerTime();
   datetime from = (datetime)g_lastDealTimeSec - (datetime)(HistoryRescanBufferHours * 3600);
   if(from < 0 || g_lastDealTimeSec == 0) from = 0;
   if(!HistorySelect(from, now + 3600)) return;

   int total = HistoryDealsTotal();
   DealRecord fresh[];
   ArrayResize(fresh, 0);

   for(int i = 0; i < total; i++)
   {
      ulong ticket = HistoryDealGetTicket(i);
      if(ticket == 0) continue;
      if(IsDealAlreadyProcessed(ticket)) continue;   // chong tinh trung theo Deal Ticket
      AddTicketSorted(ticket);
      DealRecord d;
      if(!BuildDealRecord(ticket, d)) continue;
      if(!LoadAllAvailableHistory && d.time < HistoryFromDate) continue;
      int n = ArraySize(fresh);
      ArrayResize(fresh, n + 1);
      fresh[n] = d;
   }
   int nf = ArraySize(fresh);
   if(nf == 0) return;
   if(nf > 1) SortDealRecords(fresh, 0, nf - 1);
   for(int i = 0; i < nf; i++)
      ProcessDeal(fresh[i]);
   g_dataDirty = true;
   g_uiDirty = true;
   g_fileDirty = true;
   if(DebugMode) PrintFormat("[ADDSTAT] Phat hien %d deal moi", nf);
}

//+------------------------------------------------------------------+
//| DOI CHIEU TONG (Debug)                                           |
//+------------------------------------------------------------------+
void ReconcileTotals()
{
   double sumD = 0, sumS = 0, sumM = 0;
   for(int i = 0; i < ArraySize(g_daily); i++)   sumD += g_daily[i].p.net_profit;
   for(int i = 0; i < ArraySize(g_symbols); i++) sumS += g_symbols[i].net_profit;
   for(int i = 0; i < ArraySize(g_magics); i++)  sumM += g_magics[i].net_profit;
   PrintFormat("[ADDSTAT] Doi chieu: TongDeal=%.2f | Daily=%.2f | Symbol=%.2f | Magic=%.2f",
               g_totalNet, sumD, sumS, sumM);
   if(MathAbs(sumD - g_totalNet) > CalculationTolerance ||
      MathAbs(sumS - g_totalNet) > CalculationTolerance ||
      MathAbs(sumM - g_totalNet) > CalculationTolerance)
      Print("[ADDSTAT] CANH BAO: Tong Net Profit giua cac bang KHONG khop, vuot sai so cho phep!");
   else
      Print("[ADDSTAT] Doi chieu OK: cac bang khop nhau trong sai so cho phep.");
}

//+------------------------------------------------------------------+
//| TINH LAI CAC TRUONG PHU THUOC (best/worst) KHI DU LIEU DOI       |
//+------------------------------------------------------------------+
void RecomputeDerived()
{
   // Best/Worst day cua tung symbol: quet kho phan ra + bo tich luy hien tai
   for(int s = 0; s < ArraySize(g_symbols); s++)
   {
      string sym = g_symbols[s].symbol;
      string bd = "", wd = "";
      double bn = -DBL_MAX, wn = DBL_MAX;
      for(int i = 0; i < ArraySize(g_daySymRows); i++)
      {
         if(g_daySymRows[i].symbol != sym) continue;
         if(g_daySymRows[i].net > bn) { bn = g_daySymRows[i].net; bd = g_daySymRows[i].date_key; }
         if(g_daySymRows[i].net < wn) { wn = g_daySymRows[i].net; wd = g_daySymRows[i].date_key; }
      }
      for(int i = 0; i < ArraySize(g_accSym); i++)
      {
         if(g_accSym[i] != sym) continue;
         if(g_accSymNet[i] > bn) { bn = g_accSymNet[i]; bd = g_accDayKey; }
         if(g_accSymNet[i] < wn) { wn = g_accSymNet[i]; wd = g_accDayKey; }
      }
      g_symbols[s].best_day = bd;  g_symbols[s].best_day_net = (bn == -DBL_MAX ? 0 : bn);
      g_symbols[s].worst_day = wd; g_symbols[s].worst_day_net = (wn == DBL_MAX ? 0 : wn);
      // Best/Worst magic cua symbol
      double bm = -DBL_MAX, wm = DBL_MAX;
      long bmag = 0, wmag = 0; bool hb = false, hw = false;
      for(int i = 0; i < ArraySize(g_msRows); i++)
      {
         if(g_msRows[i].symbol != sym) continue;
         if(g_msRows[i].net > bm) { bm = g_msRows[i].net; bmag = g_msRows[i].magic; hb = true; }
         if(g_msRows[i].net < wm) { wm = g_msRows[i].net; wmag = g_msRows[i].magic; hw = true; }
      }
      g_symbols[s].best_magic = bmag; g_symbols[s].has_bm = hb;
      g_symbols[s].worst_magic = wmag; g_symbols[s].has_wm = hw;
   }
   // Best/Worst symbol cua tung magic + ten bot
   for(int m = 0; m < ArraySize(g_magics); m++)
   {
      long mg = g_magics[m].magic;
      double bs = -DBL_MAX, ws = DBL_MAX;
      string bsym = "", wsym = "";
      for(int i = 0; i < ArraySize(g_msRows); i++)
      {
         if(g_msRows[i].magic != mg) continue;
         if(g_msRows[i].net > bs) { bs = g_msRows[i].net; bsym = g_msRows[i].symbol; }
         if(g_msRows[i].net < ws) { ws = g_msRows[i].net; wsym = g_msRows[i].symbol; }
      }
      g_magics[m].best_symbol = bsym;
      g_magics[m].worst_symbol = wsym;
      g_magics[m].bot_name = GetBotNameByMagic(mg);
   }
}

// Best/Worst day (net) trong 1 thang: quet cac ban ghi ngay theo prefix
void BestWorstDayForPrefix(const string prefix, string &best, string &worst)
{
   double bn = -DBL_MAX, wn = DBL_MAX;
   best = ""; worst = "";
   for(int i = 0; i < ArraySize(g_daily); i++)
   {
      if(StringFind(g_daily[i].p.key, prefix) != 0) continue;
      double net = g_daily[i].p.net_profit;
      if(net > bn) { bn = net; best = g_daily[i].p.key; }
      if(net < wn) { wn = net; worst = g_daily[i].p.key; }
   }
}

void BestWorstMonthForPrefix(const string prefix, string &best, string &worst)
{
   double bn = -DBL_MAX, wn = DBL_MAX;
   best = ""; worst = "";
   for(int i = 0; i < ArraySize(g_monthly); i++)
   {
      if(StringFind(g_monthly[i].key, prefix) != 0) continue;
      double net = g_monthly[i].net_profit;
      if(net > bn) { bn = net; best = g_monthly[i].key; }
      if(net < wn) { wn = net; worst = g_monthly[i].key; }
   }
}

// Best/Worst symbol trong 1 giai doan (prefix ngay): tong hop tu kho phan ra
void BestWorstSymbolForPrefix(const string prefix, string &best, string &worst)
{
   string names[]; double nets[];
   ArrayResize(names, 0); ArrayResize(nets, 0);
   for(int i = 0; i < ArraySize(g_daySymRows); i++)
   {
      if(StringFind(g_daySymRows[i].date_key, prefix) != 0) continue;
      int f = -1;
      for(int k = 0; k < ArraySize(names); k++)
         if(names[k] == g_daySymRows[i].symbol) { f = k; break; }
      if(f < 0)
      {
         f = ArraySize(names);
         ArrayResize(names, f + 1); ArrayResize(nets, f + 1);
         names[f] = g_daySymRows[i].symbol; nets[f] = 0;
      }
      nets[f] += g_daySymRows[i].net;
   }
   if(g_accDayKey != "" && StringFind(g_accDayKey, prefix) == 0)
   {
      for(int i = 0; i < ArraySize(g_accSym); i++)
      {
         int f = -1;
         for(int k = 0; k < ArraySize(names); k++)
            if(names[k] == g_accSym[i]) { f = k; break; }
         if(f < 0)
         {
            f = ArraySize(names);
            ArrayResize(names, f + 1); ArrayResize(nets, f + 1);
            names[f] = g_accSym[i]; nets[f] = 0;
         }
         nets[f] += g_accSymNet[i];
      }
   }
   best = ""; worst = "";
   double bn = -DBL_MAX, wn = DBL_MAX;
   for(int i = 0; i < ArraySize(names); i++)
   {
      if(nets[i] > bn) { bn = nets[i]; best = names[i]; }
      if(nets[i] < wn) { wn = nets[i]; worst = names[i]; }
   }
}

void BestWorstMagicForPrefix(const string prefix, string &best, string &worst)
{
   long ids[]; double nets[];
   ArrayResize(ids, 0); ArrayResize(nets, 0);
   for(int i = 0; i < ArraySize(g_dayMagRows); i++)
   {
      if(StringFind(g_dayMagRows[i].date_key, prefix) != 0) continue;
      int f = -1;
      for(int k = 0; k < ArraySize(ids); k++)
         if(ids[k] == g_dayMagRows[i].magic) { f = k; break; }
      if(f < 0)
      {
         f = ArraySize(ids);
         ArrayResize(ids, f + 1); ArrayResize(nets, f + 1);
         ids[f] = g_dayMagRows[i].magic; nets[f] = 0;
      }
      nets[f] += g_dayMagRows[i].net;
   }
   if(g_accDayKey != "" && StringFind(g_accDayKey, prefix) == 0)
   {
      for(int i = 0; i < ArraySize(g_accMag); i++)
      {
         int f = -1;
         for(int k = 0; k < ArraySize(ids); k++)
            if(ids[k] == g_accMag[i]) { f = k; break; }
         if(f < 0)
         {
            f = ArraySize(ids);
            ArrayResize(ids, f + 1); ArrayResize(nets, f + 1);
            ids[f] = g_accMag[i]; nets[f] = 0;
         }
         nets[f] += g_accMagNet[i];
      }
   }
   best = ""; worst = "";
   double bn = -DBL_MAX, wn = DBL_MAX;
   for(int i = 0; i < ArraySize(ids); i++)
   {
      if(nets[i] > bn) { bn = nets[i]; best = GetBotNameByMagic(ids[i]); }
      if(nets[i] < wn) { wn = nets[i]; worst = GetBotNameByMagic(ids[i]); }
   }
}

//+------------------------------------------------------------------+
//| EQUITY DRAWDOWN THOI GIAN THUC                                   |
//+------------------------------------------------------------------+
void AddEquitySample(const datetime t, const double bal, const double eq,
                     const double peak, const double dd, const double maxdd)
{
   int n = ArraySize(g_samples);
   if(n >= MaxEquitySamplesInMemory)
   {
      // Tran gioi han: ghi phan cu ra file (neu bat) roi giu lai nua sau
      SaveEquitySamples();
      int keep = n / 2;
      for(int i = 0; i < keep; i++) g_samples[i] = g_samples[n - keep + i];
      ArrayResize(g_samples, keep);
      g_lastSavedSample = keep;   // phan giu lai da duoc ghi het
      n = keep;
   }
   ArrayResize(g_samples, n + 1, 4096);
   g_samples[n].time = t;
   g_samples[n].balance = bal;
   g_samples[n].equity = eq;
   g_samples[n].floating_pl = eq - bal;
   g_samples[n].peak = peak;
   g_samples[n].dd = dd;
   g_samples[n].max_dd = maxdd;
}

void UpdateLiveEquityStatistics()
{
   datetime now = GetServerTime();
   if(now <= 0) return;
   double eq  = AccountInfoDouble(ACCOUNT_EQUITY);
   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   if(eq <= 0 && bal <= 0) return;   // mat ket noi / du lieu chua san sang

   string dk = GetDateKey(now);
   int di = FindOrCreateDaily(dk);

   // Lan dau ghi nhan trong ngay: dat moc Peak/Lowest theo Equity hien tai
   if(g_daily[di].peak_equity <= 0)   g_daily[di].peak_equity = eq;
   if(g_daily[di].lowest_equity <= 0) g_daily[di].lowest_equity = eq;
   if(!g_daily[di].p.has_start)
   {
      g_daily[di].p.has_start = true;
      g_daily[di].p.start_balance = bal;
      g_daily[di].p.end_balance = bal;
      if(g_daily[di].p.peak_balance <= 0) g_daily[di].p.peak_balance = bal;
   }

   if(eq > g_daily[di].peak_equity)   g_daily[di].peak_equity = eq;
   if(eq < g_daily[di].lowest_equity) g_daily[di].lowest_equity = eq;

   g_curEquityDD = g_daily[di].peak_equity - eq;
   g_curEquityDDPct = (g_daily[di].peak_equity > ADD_EPS) ? 100.0 * g_curEquityDD / g_daily[di].peak_equity : 0.0;

   if(g_curEquityDD > g_daily[di].max_equity_dd_money)
   {
      g_daily[di].max_equity_dd_money = g_curEquityDD;
      g_daily[di].max_equity_dd_percent = g_curEquityDDPct;
      g_fileDirty = true;   // DD thay doi dang ke -> can luu
   }

   // DD so voi so du dau ngay
   double ddStart = g_daily[di].p.start_balance - g_daily[di].lowest_equity;
   if(ddStart < 0) ddStart = 0;
   g_daily[di].dd_from_start_money = ddStart;
   g_daily[di].dd_from_start_percent = (g_daily[di].p.start_balance > ADD_EPS) ? 100.0 * ddStart / g_daily[di].p.start_balance : 0.0;

   AddEquitySample(now, bal, eq, g_daily[di].peak_equity, g_curEquityDD, g_daily[di].max_equity_dd_money);
   g_uiDirty = true;
}

// Xu ly khi sang ngay moi theo gio server
void HandleNewServerDay()
{
   datetime now = GetServerTime();
   string dk = GetDateKey(now);
   if(dk == g_todayKey) return;

   if(g_todayKey != "")
   {
      // Luu ket qua ngay cu, KHONG xoa lich su
      Print("[ADDSTAT] Sang ngay moi theo gio server: ", dk);
      SaveAllData();
   }
   g_todayKey = dk;

   // Tao ban ghi ngay moi, reset Peak Equity theo Equity dau tien ghi nhan
   int di = FindOrCreateDaily(dk);
   double eq  = AccountInfoDouble(ACCOUNT_EQUITY);
   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   if(!g_daily[di].p.has_start && bal > 0)
   {
      g_daily[di].p.has_start = true;
      g_daily[di].p.start_balance = bal;
      g_daily[di].p.end_balance = bal;
   }
   if(g_daily[di].peak_equity <= 0 && eq > 0)   g_daily[di].peak_equity = eq;
   if(g_daily[di].lowest_equity <= 0 && eq > 0) g_daily[di].lowest_equity = eq;
   g_uiDirty = true;
}

//+------------------------------------------------------------------+
//| UOC TINH EQUITY DD LICH SU TU GIA QUA KHU                        |
//| Nguyen ly: tai dung vi the dang mo tai moi thoi diem tu lich su  |
//| deal (theo POSITION_ID, dung ca hedging lan netting), roi dinh   |
//| gia lai theo Low/High cua tung nen (mac dinh M1):                |
//|   Equity(t) ~ Balance(t) + SUM[ k_sym * (V_sym * P(t) - S_sym) ] |
//| voi V = tong lot co huong, S = tong lot * gia mo.                |
//| Ket qua la SO UOC TINH (hien dau ~ tren bang): khong the chinh   |
//| xac tuyet doi vi khong co du lieu tick, nhung sat thuc te hon    |
//| rat nhieu so voi de trong 0.00.                                  |
//+------------------------------------------------------------------+
struct HEDeal
{
   datetime time;
   long     tms;
   long     pid;
   int      symi;     // -1 = balance op
   int      dir;      // +1 deal Buy, -1 deal Sell, 0 = khong phai trade
   double   vol;
   double   price;
   double   amt;      // tien cong vao balance tai thoi diem nay
   int      entry;    // 0=IN 1=OUT 2=INOUT 3=OUT_BY
};

struct HEPos
{
   long   pid;
   int    symi;
   int    dir;
   double vol;
   double price;      // gia mo binh quan
};

struct HESeries
{
   MqlRates r[];
   int      ptr;
};

int HEAddSym(string &names[], double &kk[], const string s)
{
   for(int i = 0; i < ArraySize(names); i++)
      if(names[i] == s) return(i);
   int n = ArraySize(names);
   ArrayResize(names, n + 1);
   ArrayResize(kk, n + 1);
   names[n] = s;
   SymbolSelect(s, true);
   double tv = SymbolInfoDouble(s, SYMBOL_TRADE_TICK_VALUE);
   double ts = SymbolInfoDouble(s, SYMBOL_TRADE_TICK_SIZE);
   kk[n] = (ts > 0 && tv > 0) ? tv / ts : 0.0;
   return(n);
}

void HESortEvents(HEDeal &a[], const int lo, const int hi)
{
   if(lo >= hi) return;
   int i = lo, j = hi;
   long p = a[(lo + hi) / 2].tms;
   while(i <= j)
   {
      while(a[i].tms < p) i++;
      while(a[j].tms > p) j--;
      if(i <= j)
      {
         HEDeal t = a[i]; a[i] = a[j]; a[j] = t;
         i++; j--;
      }
   }
   HESortEvents(a, lo, j);
   HESortEvents(a, i, hi);
}

int HEFindPos(HEPos &pos[], const long pid)
{
   for(int i = ArraySize(pos) - 1; i >= 0; i--)
      if(pos[i].pid == pid) return(i);
   return(-1);
}

void HEOpenPos(HEPos &pos[], double &V[], double &S[], const long pid,
               const int symi, const int dir, const double vol, const double price)
{
   int i = HEFindPos(pos, pid);
   if(i >= 0 && pos[i].dir == dir)
   {
      double tv = pos[i].vol + vol;
      if(tv > 0) pos[i].price = (pos[i].price * pos[i].vol + price * vol) / tv;
      pos[i].vol = tv;
   }
   else
   {
      int n = ArraySize(pos);
      ArrayResize(pos, n + 1, 256);
      pos[n].pid = pid; pos[n].symi = symi; pos[n].dir = dir;
      pos[n].vol = vol; pos[n].price = price;
   }
   V[symi] += dir * vol;
   S[symi] += dir * vol * price;
}

// Dong bot 'vol' khoi vi the pid; tra ve phan con thua chua khop duoc
double HEClosePos(HEPos &pos[], double &V[], double &S[], const long pid, const double vol)
{
   int i = HEFindPos(pos, pid);
   if(i < 0) return(vol);
   double c = MathMin(vol, pos[i].vol);
   V[pos[i].symi] -= pos[i].dir * c;
   S[pos[i].symi] -= pos[i].dir * c * pos[i].price;
   pos[i].vol -= c;
   if(pos[i].vol <= 1e-9)
   {
      for(int k = i; k < ArraySize(pos) - 1; k++) pos[k] = pos[k + 1];
      ArrayResize(pos, ArraySize(pos) - 1);
   }
   return(vol - c);
}

void HEApplyEvent(const HEDeal &d, HEPos &pos[], double &V[], double &S[])
{
   if(d.symi < 0 || d.dir == 0) return;                 // balance op: khong co vi the
   if(d.entry == 0)                                     // IN
      HEOpenPos(pos, V, S, d.pid, d.symi, d.dir, d.vol, d.price);
   else if(d.entry == 1 || d.entry == 3)                // OUT / OUT_BY
      HEClosePos(pos, V, S, d.pid, d.vol);
   else                                                 // INOUT: dong het, mo nguoc phan du
   {
      double left = HEClosePos(pos, V, S, d.pid, d.vol);
      if(left > 1e-9)
         HEOpenPos(pos, V, S, d.pid, d.symi, d.dir, left, d.price);
   }
}

void HEBarPrices(HESeries &se, const datetime t, const int tfSec, double &pl, double &ph)
{
   int n = ArraySize(se.r);
   if(n <= 0) { pl = 0; ph = 0; return; }
   while(se.ptr + 1 < n && se.r[se.ptr + 1].time <= t) se.ptr++;
   if(se.r[se.ptr].time <= t && t < se.r[se.ptr].time + tfSec)
   { pl = se.r[se.ptr].low;   ph = se.r[se.ptr].high; }
   else
   { pl = se.r[se.ptr].close; ph = se.r[se.ptr].close; }  // gio nghi: giu gia dong cuoi
}

// Ghi ket qua uoc tinh cua 1 ngay vao thong ke Daily (khong dung den hom nay)
void HEStoreDay(const string key, const double peak, const double low,
                const double maxdd, const double startBal, const bool active)
{
   if(!active || peak <= 0) return;
   if(key == GetDateKey(GetServerTime())) return;       // hom nay: dung so do truc tiep
   int di = FindOrCreateDaily(key);
   if(maxdd > ADD_EPS && maxdd >= g_daily[di].max_equity_dd_money - ADD_EPS)
   {
      if(maxdd > g_daily[di].max_equity_dd_money)
      {
         g_daily[di].max_equity_dd_money = maxdd;
         g_daily[di].max_equity_dd_percent = (peak > ADD_EPS) ? 100.0 * maxdd / peak : 0.0;
      }
      g_daily[di].eq_est = true;                        // danh dau: so uoc tinh
   }
   if(g_daily[di].peak_equity <= 0 || peak > g_daily[di].peak_equity)
      g_daily[di].peak_equity = peak;
   if(low > 0 && (g_daily[di].lowest_equity <= 0 || low < g_daily[di].lowest_equity))
      g_daily[di].lowest_equity = low;
   double sb = (g_daily[di].p.has_start && g_daily[di].p.start_balance > 0) ? g_daily[di].p.start_balance : startBal;
   double dds = sb - ((low > 0) ? low : sb);
   if(dds < 0) dds = 0;
   if(dds > g_daily[di].dd_from_start_money)
   {
      g_daily[di].dd_from_start_money = dds;
      g_daily[di].dd_from_start_percent = (sb > ADD_EPS) ? 100.0 * dds / sb : 0.0;
   }
}

void RebuildHistoricalEquityDD()
{
   if(!EstimateHistoricalEquityDD || HistEqDDMaxDays <= 0) return;
   ulong t0 = GetTickCount64();
   datetime now = GetServerTime();
   datetime today0 = StartOfServerDay(now);
   datetime fromDay = today0 - (datetime)HistEqDDMaxDays * 86400;

   if(!HistorySelect(0, now + 86400)) return;
   int total = HistoryDealsTotal();
   if(total <= 0) return;

   // 1) Gom TOAN BO deal (khong ap bo loc: equity la cua ca tai khoan)
   HEDeal ev[];
   ArrayResize(ev, 0, total);
   string names[];
   double kk[];
   double sumAll = 0.0;
   for(int i = 0; i < total; i++)
   {
      ulong tk = HistoryDealGetTicket(i);
      if(tk == 0) continue;
      ENUM_DEAL_TYPE  ty = (ENUM_DEAL_TYPE)HistoryDealGetInteger(tk, DEAL_TYPE);
      ENUM_DEAL_ENTRY en = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(tk, DEAL_ENTRY);
      HEDeal d;
      d.time  = (datetime)HistoryDealGetInteger(tk, DEAL_TIME);
      d.tms   = HistoryDealGetInteger(tk, DEAL_TIME_MSC);
      d.pid   = HistoryDealGetInteger(tk, DEAL_POSITION_ID);
      d.vol   = HistoryDealGetDouble(tk, DEAL_VOLUME);
      d.price = HistoryDealGetDouble(tk, DEAL_PRICE);
      d.amt   = HistoryDealGetDouble(tk, DEAL_PROFIT) + HistoryDealGetDouble(tk, DEAL_COMMISSION)
              + HistoryDealGetDouble(tk, DEAL_SWAP)   + HistoryDealGetDouble(tk, DEAL_FEE);
      if(ty == DEAL_TYPE_BUY)       d.dir = 1;
      else if(ty == DEAL_TYPE_SELL) d.dir = -1;
      else                          d.dir = 0;
      if(d.dir == 0) { d.symi = -1; d.entry = -1; }
      else
      {
         d.symi  = HEAddSym(names, kk, HistoryDealGetString(tk, DEAL_SYMBOL));
         d.entry = (en == DEAL_ENTRY_IN ? 0 : en == DEAL_ENTRY_OUT ? 1 : en == DEAL_ENTRY_INOUT ? 2 : 3);
      }
      sumAll += d.amt;
      int n = ArraySize(ev);
      ArrayResize(ev, n + 1, total);
      ev[n] = d;
   }
   int ne = ArraySize(ev);
   if(ne == 0) return;
   HESortEvents(ev, 0, ne - 1);

   // 2) Balance tai thoi diem dau lich su
   double bal = AccountInfoDouble(ACCOUNT_BALANCE) - sumAll;

   // 3) Nap gia lich su cho tung symbol
   int nsym = ArraySize(names);
   HESeries ser[];
   ArrayResize(ser, nsym);
   int tfSec = PeriodSeconds(HistEqDDTimeframe);
   if(tfSec <= 0) tfSec = 60;
   for(int s = 0; s < nsym; s++)
   {
      ser[s].ptr = 0;
      ArraySetAsSeries(ser[s].r, false);
      int copied = CopyRates(names[s], HistEqDDTimeframe, fromDay - 3 * 86400, now, ser[s].r);
      if(copied <= 0)
         PrintFormat("[ADDSTAT] Chua co du lieu gia %s (%s) - mo chart %s roi tha lai indicator de uoc tinh chinh xac hon.",
                     names[s], EnumToString(HistEqDDTimeframe), names[s]);
   }

   // 4) Ap cac su kien TRUOC fromDay de co dung vi the + balance tai fromDay
   HEPos pos[];
   ArrayResize(pos, 0, 256);
   double V[], S[];
   ArrayResize(V, nsym); ArrayInitialize(V, 0.0);
   ArrayResize(S, nsym); ArrayInitialize(S, 0.0);
   int ie = 0;
   while(ie < ne && ev[ie].time < fromDay)
   {
      HEApplyEvent(ev[ie], pos, V, S);
      bal += ev[ie].amt;
      ie++;
   }

   // 5) Duyet theo tung nen tu fromDay den het ngay hom qua
   string curKey = "";
   double dayPeak = 0, dayLow = 0, dayMaxDD = 0, dayStartBal = 0;
   bool   dayActive = false;
   int    daysDone = 0;
   for(datetime t = fromDay; t < today0; t += (datetime)tfSec)
   {
      string dk = GetDateKey(t);
      if(dk != curKey)
      {
         if(curKey != "")
         {
            HEStoreDay(curKey, dayPeak, dayLow, dayMaxDD, dayStartBal, dayActive);
            if(dayActive) daysDone++;
         }
         curKey = dk;
         dayPeak = 0; dayLow = 0; dayMaxDD = 0;
         dayActive = false;
         dayStartBal = bal;
      }
      while(ie < ne && ev[ie].time <= t)
      {
         HEApplyEvent(ev[ie], pos, V, S);
         bal += ev[ie].amt;
         dayActive = true;
         ie++;
      }
      double fLow = 0, fHigh = 0;
      bool anyOpen = false;
      for(int s = 0; s < nsym; s++)
      {
         if(MathAbs(V[s]) < 1e-9 && MathAbs(S[s]) < 1e-9) continue;
         anyOpen = true;
         double pl, ph;
         HEBarPrices(ser[s], t, tfSec, pl, ph);
         if(pl <= 0)
         {
            pl = (MathAbs(V[s]) > 1e-9) ? S[s] / V[s] : 0.0;
            ph = pl;
         }
         double f1 = kk[s] * (V[s] * pl - S[s]);
         double f2 = kk[s] * (V[s] * ph - S[s]);
         fLow  += MathMin(f1, f2);
         fHigh += MathMax(f1, f2);
      }
      if(anyOpen) dayActive = true;
      if(!dayActive) continue;
      double eqLow = bal + fLow, eqHigh = bal + fHigh;
      if(dayPeak <= 0 || eqHigh > dayPeak) dayPeak = eqHigh;
      if(dayLow  <= 0 || eqLow  < dayLow)  dayLow  = eqLow;
      double dd = dayPeak - eqLow;
      if(dd > dayMaxDD) dayMaxDD = dd;
   }
   if(curKey != "")
   {
      HEStoreDay(curKey, dayPeak, dayLow, dayMaxDD, dayStartBal, dayActive);
      if(dayActive) daysDone++;
   }

   PrintFormat("[ADDSTAT] Da uoc tinh Equity DD lich su cho %d ngay, khung %s, mat %d ms.",
               daysDone, EnumToString(HistEqDDTimeframe), (int)(GetTickCount64() - t0));
   g_dataDirty = true;
   g_fileDirty = true;
   g_uiDirty = true;
}

//+------------------------------------------------------------------+
//| LUU / DOC FILE                                                   |
//+------------------------------------------------------------------+
int OpenWrite(const string path)
{
   int flags = FILE_WRITE | FILE_TXT | FILE_ANSI;
   if(UseCommonFolder) flags |= FILE_COMMON;
   ResetLastError();
   int h = FileOpen(path, flags, '\t', CP_UTF8);
   if(h == INVALID_HANDLE)
      PrintFormat("[ADDSTAT] Khong mo duoc file de ghi: %s (err=%d)", path, GetLastError());
   return(h);
}

int OpenRead(const string path)
{
   int flags = FILE_READ | FILE_TXT | FILE_ANSI;
   if(UseCommonFolder) flags |= FILE_COMMON;
   ResetLastError();
   int h = FileOpen(path, flags, '\t', CP_UTF8);
   return(h);
}

void WriteLine(const int h, const string line)
{
   FileWriteString(h, line + "\r\n");
}

string J(const string &cells[])
{
   string out = "";
   for(int i = 0; i < ArraySize(cells); i++)
   {
      if(i > 0) out += CsvSeparator;
      out += cells[i];
   }
   return(out);
}

string DailyHeader()
{
   string h = "Date";
   string cols[27] = { "StartBalance","EndBalance","PeakEquity","LowestEquity",
      "MaxEquityDD_Money","MaxEquityDD_Percent","MaxBalanceDD_Money","MaxBalanceDD_Percent",
      "DDFromStartBal_Money","DDFromStartBal_Percent","GrossProfit","GrossLoss","NetProfit",
      "Commission","Swap","Fee","TotalLot","ClosedDeals","Wins","Losses","Breakeven",
      "WinRate","ProfitFactor","BestSymbol","WorstSymbol","BestMagic","WorstMagic" };
   for(int i = 0; i < 27; i++) h += CsvSeparator + cols[i];
   return(h);
}

string DailyLine(const int i)
{
   string c[28];
   c[0]  = g_daily[i].p.key;
   c[1]  = FormatMoney(g_daily[i].p.start_balance);
   c[2]  = FormatMoney(g_daily[i].p.end_balance);
   c[3]  = FormatMoney(g_daily[i].peak_equity);
   c[4]  = FormatMoney(g_daily[i].lowest_equity);
   c[5]  = FormatMoney(g_daily[i].max_equity_dd_money);
   c[6]  = DoubleToString(g_daily[i].max_equity_dd_percent, 2);
   c[7]  = FormatMoney(g_daily[i].p.max_bal_dd_money);
   c[8]  = DoubleToString(g_daily[i].p.max_bal_dd_percent, 2);
   c[9]  = FormatMoney(g_daily[i].dd_from_start_money);
   c[10] = DoubleToString(g_daily[i].dd_from_start_percent, 2);
   c[11] = FormatMoney(g_daily[i].p.gross_profit);
   c[12] = FormatMoney(g_daily[i].p.gross_loss);
   c[13] = FormatMoney(g_daily[i].p.net_profit);
   c[14] = FormatMoney(g_daily[i].p.commission);
   c[15] = FormatMoney(g_daily[i].p.swap);
   c[16] = FormatMoney(g_daily[i].p.fee);
   c[17] = FormatVolume(g_daily[i].p.total_volume);
   c[18] = (string)g_daily[i].p.closed_deals;
   c[19] = (string)g_daily[i].p.winning_deals;
   c[20] = (string)g_daily[i].p.losing_deals;
   c[21] = (string)g_daily[i].p.breakeven_deals;
   c[22] = DoubleToString(WinRateOf(g_daily[i].p.winning_deals, g_daily[i].p.closed_deals), 2);
   c[23] = FormatPF(g_daily[i].p.gross_profit, g_daily[i].p.gross_loss);
   c[24] = g_daily[i].best_symbol;
   c[25] = g_daily[i].worst_symbol;
   c[26] = g_daily[i].has_best_magic ? (string)g_daily[i].best_magic : "";
   c[27] = g_daily[i].has_worst_magic ? (string)g_daily[i].worst_magic : "";
   return(J(c));
}

void SaveDailyData()
{
   if(!SaveDataToFiles) return;
   int h = OpenWrite(g_fileBase + "_Daily.csv");
   if(h == INVALID_HANDLE) return;
   WriteLine(h, DailyHeader());
   for(int i = 0; i < ArraySize(g_daily); i++)
      WriteLine(h, DailyLine(i));
   FileClose(h);
}

void SaveMonthlyData()
{
   if(!SaveDataToFiles) return;
   int h = OpenWrite(g_fileBase + "_Monthly.csv");
   if(h == INVALID_HANDLE) return;
   WriteLine(h, "Month" + CsvSeparator + "StartBalance" + CsvSeparator + "EndBalance" + CsvSeparator +
                "NetProfit" + CsvSeparator + "GrossProfit" + CsvSeparator + "GrossLoss" + CsvSeparator +
                "TotalLot" + CsvSeparator + "ClosedDeals" + CsvSeparator + "WinRate" + CsvSeparator +
                "ProfitFactor" + CsvSeparator + "MaxBalanceDD_Money" + CsvSeparator + "MaxBalanceDD_Percent" + CsvSeparator +
                "BestDay" + CsvSeparator + "WorstDay" + CsvSeparator + "BestSymbol" + CsvSeparator + "WorstSymbol" + CsvSeparator +
                "BestMagic" + CsvSeparator + "WorstMagic");
   for(int i = 0; i < ArraySize(g_monthly); i++)
   {
      string bd, wd, bs, ws, bm, wm;
      BestWorstDayForPrefix(g_monthly[i].key, bd, wd);
      BestWorstSymbolForPrefix(g_monthly[i].key, bs, ws);
      BestWorstMagicForPrefix(g_monthly[i].key, bm, wm);
      string c[18];
      c[0] = g_monthly[i].key;
      c[1] = FormatMoney(g_monthly[i].start_balance);
      c[2] = FormatMoney(g_monthly[i].end_balance);
      c[3] = FormatMoney(g_monthly[i].net_profit);
      c[4] = FormatMoney(g_monthly[i].gross_profit);
      c[5] = FormatMoney(g_monthly[i].gross_loss);
      c[6] = FormatVolume(g_monthly[i].total_volume);
      c[7] = (string)g_monthly[i].closed_deals;
      c[8] = DoubleToString(WinRateOf(g_monthly[i].winning_deals, g_monthly[i].closed_deals), 2);
      c[9] = FormatPF(g_monthly[i].gross_profit, g_monthly[i].gross_loss);
      c[10] = FormatMoney(g_monthly[i].max_bal_dd_money);
      c[11] = DoubleToString(g_monthly[i].max_bal_dd_percent, 2);
      c[12] = bd; c[13] = wd; c[14] = bs; c[15] = ws; c[16] = bm; c[17] = wm;
      WriteLine(h, J(c));
   }
   FileClose(h);
}

void SaveYearlyData()
{
   if(!SaveDataToFiles) return;
   int h = OpenWrite(g_fileBase + "_Yearly.csv");
   if(h == INVALID_HANDLE) return;
   WriteLine(h, "Year" + CsvSeparator + "StartBalance" + CsvSeparator + "EndBalance" + CsvSeparator +
                "NetProfit" + CsvSeparator + "TotalLot" + CsvSeparator + "ClosedDeals" + CsvSeparator +
                "WinRate" + CsvSeparator + "ProfitFactor" + CsvSeparator +
                "MaxBalanceDD_Money" + CsvSeparator + "MaxBalanceDD_Percent" + CsvSeparator +
                "BestMonth" + CsvSeparator + "WorstMonth" + CsvSeparator +
                "BestSymbol" + CsvSeparator + "WorstSymbol" + CsvSeparator +
                "BestMagic" + CsvSeparator + "WorstMagic");
   for(int i = 0; i < ArraySize(g_yearly); i++)
   {
      string bm, wm, bs, ws, bg, wg;
      BestWorstMonthForPrefix(g_yearly[i].key, bm, wm);
      BestWorstSymbolForPrefix(g_yearly[i].key, bs, ws);
      BestWorstMagicForPrefix(g_yearly[i].key, bg, wg);
      string c[16];
      c[0] = g_yearly[i].key;
      c[1] = FormatMoney(g_yearly[i].start_balance);
      c[2] = FormatMoney(g_yearly[i].end_balance);
      c[3] = FormatMoney(g_yearly[i].net_profit);
      c[4] = FormatVolume(g_yearly[i].total_volume);
      c[5] = (string)g_yearly[i].closed_deals;
      c[6] = DoubleToString(WinRateOf(g_yearly[i].winning_deals, g_yearly[i].closed_deals), 2);
      c[7] = FormatPF(g_yearly[i].gross_profit, g_yearly[i].gross_loss);
      c[8] = FormatMoney(g_yearly[i].max_bal_dd_money);
      c[9] = DoubleToString(g_yearly[i].max_bal_dd_percent, 2);
      c[10] = bm; c[11] = wm; c[12] = bs; c[13] = ws; c[14] = bg; c[15] = wg;
      WriteLine(h, J(c));
   }
   FileClose(h);
}

void SaveSymbolData()
{
   if(!SaveDataToFiles) return;
   int h = OpenWrite(g_fileBase + "_Symbol.csv");
   if(h == INVALID_HANDLE) return;
   WriteLine(h, "Symbol" + CsvSeparator + "NetProfit" + CsvSeparator + "GrossProfit" + CsvSeparator +
                "GrossLoss" + CsvSeparator + "NegativeAmount" + CsvSeparator + "TotalLot" + CsvSeparator +
                "ClosedDeals" + CsvSeparator + "Wins" + CsvSeparator + "Losses" + CsvSeparator +
                "WinRate" + CsvSeparator + "ProfitFactor" + CsvSeparator + "AvgProfitPerLot" + CsvSeparator +
                "BestDay" + CsvSeparator + "WorstDay" + CsvSeparator + "BestMagic" + CsvSeparator + "WorstMagic");
   for(int i = 0; i < ArraySize(g_symbols); i++)
   {
      double ppl = (g_symbols[i].total_volume > ADD_EPS) ? g_symbols[i].net_profit / g_symbols[i].total_volume : 0.0;
      string c[16];
      c[0] = g_symbols[i].symbol;
      c[1] = FormatMoney(g_symbols[i].net_profit);
      c[2] = FormatMoney(g_symbols[i].gross_profit);
      c[3] = FormatMoney(g_symbols[i].gross_loss);
      c[4] = FormatMoney(g_symbols[i].negative_amount);
      c[5] = FormatVolume(g_symbols[i].total_volume);
      c[6] = (string)g_symbols[i].closed_deals;
      c[7] = (string)g_symbols[i].wins;
      c[8] = (string)g_symbols[i].losses;
      c[9] = DoubleToString(WinRateOf(g_symbols[i].wins, g_symbols[i].closed_deals), 2);
      c[10] = FormatPF(g_symbols[i].gross_profit, g_symbols[i].gross_loss);
      c[11] = FormatMoney(ppl);
      c[12] = g_symbols[i].best_day;
      c[13] = g_symbols[i].worst_day;
      c[14] = g_symbols[i].has_bm ? (string)g_symbols[i].best_magic : "";
      c[15] = g_symbols[i].has_wm ? (string)g_symbols[i].worst_magic : "";
      WriteLine(h, J(c));
   }
   FileClose(h);
}

void SaveMagicData()
{
   if(!SaveDataToFiles) return;
   int h = OpenWrite(g_fileBase + "_Magic.csv");
   if(h == INVALID_HANDLE) return;
   WriteLine(h, "Magic" + CsvSeparator + "BotName" + CsvSeparator + "NetProfit" + CsvSeparator +
                "GrossProfit" + CsvSeparator + "GrossLoss" + CsvSeparator + "NegativeAmount" + CsvSeparator +
                "TotalLot" + CsvSeparator + "ClosedDeals" + CsvSeparator + "Wins" + CsvSeparator +
                "Losses" + CsvSeparator + "WinRate" + CsvSeparator + "ProfitFactor" + CsvSeparator +
                "MaxBalanceDD" + CsvSeparator + "BestSymbol" + CsvSeparator + "WorstSymbol" + CsvSeparator +
                "FirstTradeTime" + CsvSeparator + "LastTradeTime");
   for(int i = 0; i < ArraySize(g_magics); i++)
   {
      string c[17];
      c[0] = (string)g_magics[i].magic;
      c[1] = g_magics[i].bot_name;
      c[2] = FormatMoney(g_magics[i].net_profit);
      c[3] = FormatMoney(g_magics[i].gross_profit);
      c[4] = FormatMoney(g_magics[i].gross_loss);
      c[5] = FormatMoney(g_magics[i].negative_amount);
      c[6] = FormatVolume(g_magics[i].total_volume);
      c[7] = (string)g_magics[i].closed_deals;
      c[8] = (string)g_magics[i].wins;
      c[9] = (string)g_magics[i].losses;
      c[10] = DoubleToString(WinRateOf(g_magics[i].wins, g_magics[i].closed_deals), 2);
      c[11] = FormatPF(g_magics[i].gross_profit, g_magics[i].gross_loss);
      c[12] = FormatMoney(g_magics[i].max_dd);
      c[13] = g_magics[i].best_symbol;
      c[14] = g_magics[i].worst_symbol;
      c[15] = (g_magics[i].first_trade > 0) ? TimeToString(g_magics[i].first_trade, TIME_DATE|TIME_MINUTES) : "";
      c[16] = (g_magics[i].last_trade  > 0) ? TimeToString(g_magics[i].last_trade,  TIME_DATE|TIME_MINUTES) : "";
      WriteLine(h, J(c));
   }
   FileClose(h);
}

// Ghi bo sung cac mau Equity moi (append bang cach doc-ghi noi tiep khong kha thi
// voi FILE_TXT -> dung file rieng theo ngay de tranh ghi lai file qua lon)
void SaveEquitySamples()
{
   if(!SaveDataToFiles) return;
   int n = ArraySize(g_samples);
   if(g_lastSavedSample >= n) return;
   string path = g_fileBase + "_EquitySamples_" + g_todayKey + ".csv";
   // Mo che do doc de biet file da ton tai chua
   bool exists = false;
   int hr = OpenRead(path);
   if(hr != INVALID_HANDLE) { exists = true; FileClose(hr); }
   int flags = FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI;
   if(UseCommonFolder) flags |= FILE_COMMON;
   ResetLastError();
   int h = FileOpen(path, flags, '\t', CP_UTF8);
   if(h == INVALID_HANDLE)
   {
      PrintFormat("[ADDSTAT] Khong mo duoc file mau equity (err=%d)", GetLastError());
      return;
   }
   FileSeek(h, 0, SEEK_END);
   if(!exists)
      WriteLine(h, "Time" + CsvSeparator + "Balance" + CsvSeparator + "Equity" + CsvSeparator +
                   "FloatingPL" + CsvSeparator + "PeakEquity" + CsvSeparator + "CurrentDD" + CsvSeparator + "MaxDDToday");
   for(int i = g_lastSavedSample; i < n; i++)
   {
      string c[7];
      c[0] = TimeToString(g_samples[i].time, TIME_DATE|TIME_SECONDS);
      c[1] = FormatMoney(g_samples[i].balance);
      c[2] = FormatMoney(g_samples[i].equity);
      c[3] = FormatMoney(g_samples[i].floating_pl);
      c[4] = FormatMoney(g_samples[i].peak);
      c[5] = FormatMoney(g_samples[i].dd);
      c[6] = FormatMoney(g_samples[i].max_dd);
      WriteLine(h, J(c));
   }
   FileClose(h);
   g_lastSavedSample = n;
}

void SaveSettingsMeta()
{
   if(!SaveDataToFiles) return;
   int h = OpenWrite(g_fileBase + "_Settings.csv");
   if(h == INVALID_HANDLE) return;
   WriteLine(h, "Key" + CsvSeparator + "Value");
   WriteLine(h, "AccountLogin" + CsvSeparator + (string)g_login);
   WriteLine(h, "Server" + CsvSeparator + g_server);
   WriteLine(h, "Currency" + CsvSeparator + g_currency);
   WriteLine(h, "LastSaveServerTime" + CsvSeparator + TimeToString(GetServerTime(), TIME_DATE|TIME_SECONDS));
   WriteLine(h, "LastDealTime" + CsvSeparator + TimeToString((datetime)g_lastDealTimeSec, TIME_DATE|TIME_SECONDS));
   WriteLine(h, "IndicatorVersion" + CsvSeparator + "1.00");
   FileClose(h);
}

void SaveAllData()
{
   if(!SaveDataToFiles) return;
   RecomputeDerived();
   SaveDailyData();
   SaveMonthlyData();
   SaveYearlyData();
   SaveSymbolData();
   SaveMagicData();
   SaveEquitySamples();
   SaveSettingsMeta();
   g_fileDirty = false;
}

// Doc lai phan EQUITY cua tung ngay tu file (phan nay KHONG the tai tao tu lich su deal)
void LoadSavedData()
{
   if(!SaveDataToFiles) return;
   int h = OpenRead(g_fileBase + "_Daily.csv");
   if(h == INVALID_HANDLE)
   {
      Print("[ADDSTAT] Chua co file du lieu cu - se tai tao tu lich su MT5.");
      return;
   }
   int lineNo = 0, loaded = 0;
   while(!FileIsEnding(h))
   {
      string line = FileReadString(h);
      lineNo++;
      if(lineNo == 1) continue;                 // bo dong tieu de
      if(StringLen(line) < 5) continue;
      string cols[];
      if(StringSplit(line, StringGetCharacter(CsvSeparator, 0), cols) < 11) continue;
      string key = cols[0];
      if(StringLen(key) != 10) continue;        // YYYY.MM.DD
      int di = FindOrCreateDaily(key);
      double sb   = StringToDouble(cols[1]);
      double pe   = StringToDouble(cols[3]);
      double le   = StringToDouble(cols[4]);
      double edd  = StringToDouble(cols[5]);
      double eddp = StringToDouble(cols[6]);
      double dsb  = StringToDouble(cols[9]);
      double dsbp = StringToDouble(cols[10]);
      if(pe > 0) g_daily[di].peak_equity = pe;
      if(le > 0) g_daily[di].lowest_equity = le;
      if(edd > g_daily[di].max_equity_dd_money)
      {
         g_daily[di].max_equity_dd_money = edd;
         g_daily[di].max_equity_dd_percent = eddp;
      }
      if(dsb > g_daily[di].dd_from_start_money)
      {
         g_daily[di].dd_from_start_money = dsb;
         g_daily[di].dd_from_start_percent = dsbp;
      }
      if(sb > 0 && !g_daily[di].p.has_start)
      {
         g_daily[di].p.has_start = true;
         g_daily[di].p.start_balance = sb;
      }
      loaded++;
   }
   FileClose(h);
   PrintFormat("[ADDSTAT] Da nap du lieu Equity DD cua %d ngay tu file.", loaded);
}

//+------------------------------------------------------------------+
//| EXPORT BAO CAO THEO TRANG HIEN TAI                               |
//+------------------------------------------------------------------+
void ExportCurrentReport()
{
   RecomputeDerived();
   datetime now = GetServerTime();
   MqlDateTime s; TimeToStruct(now, s);
   string stamp = StringFormat("%04d%02d%02d_%02d%02d%02d", s.year, s.mon, s.day, s.hour, s.min, s.sec);
   string pageName = "Overview";
   if(g_page == PAGE_DAILY)      pageName = "Daily";
   if(g_page == PAGE_MONTHLY)    pageName = "Monthly";
   if(g_page == PAGE_YEARLY)     pageName = "Yearly";
   if(g_page == PAGE_SYMBOL)     pageName = "Symbol";
   if(g_page == PAGE_MAGIC)      pageName = "Magic";
   if(g_page == PAGE_DAY_DETAIL) pageName = "DayDetail";

   string path = g_fileBase + "_Export_" + pageName + "_" + stamp + ".csv";
   int h = OpenWrite(path);
   if(h == INVALID_HANDLE) { g_statusText = "Xuất file LỖI - xem tab Journal"; return; }

   // Metadata chung
   WriteLine(h, "Currency" + CsvSeparator + g_currency + CsvSeparator +
                "AccountLogin" + CsvSeparator + (string)g_login + CsvSeparator +
                "Server" + CsvSeparator + g_server + CsvSeparator +
                "ExportTime" + CsvSeparator + TimeToString(now, TIME_DATE|TIME_SECONDS));

   if(g_page == PAGE_DAY_DETAIL && g_selectedDay >= 0 && g_selectedDay < ArraySize(g_daily))
   {
      string key = g_daily[g_selectedDay].p.key;
      WriteLine(h, "SelectedDay" + CsvSeparator + key);
      WriteLine(h, DailyLine(g_selectedDay));
      WriteLine(h, "Type" + CsvSeparator + "Name" + CsvSeparator + "Net" + CsvSeparator + "Lot" + CsvSeparator + "Deals" + CsvSeparator + "Wins" + CsvSeparator + "Losses");
      // Symbol breakdown
      if(g_accDayKey == key)
      {
         for(int i = 0; i < ArraySize(g_accSym); i++)
            WriteLine(h, "SYMBOL" + CsvSeparator + g_accSym[i] + CsvSeparator + FormatMoney(g_accSymNet[i]) + CsvSeparator + FormatVolume(g_accSymLot[i]) + CsvSeparator + (string)g_accSymDeals[i] + CsvSeparator + (string)g_accSymWins[i] + CsvSeparator + (string)g_accSymLoss[i]);
         for(int i = 0; i < ArraySize(g_accMag); i++)
            WriteLine(h, "MAGIC" + CsvSeparator + GetBotNameByMagic(g_accMag[i]) + " (" + (string)g_accMag[i] + ")" + CsvSeparator + FormatMoney(g_accMagNet[i]) + CsvSeparator + FormatVolume(g_accMagLot[i]) + CsvSeparator + (string)g_accMagDeals[i] + CsvSeparator + (string)g_accMagWins[i] + CsvSeparator + (string)g_accMagLoss[i]);
      }
      else
      {
         for(int i = 0; i < ArraySize(g_daySymRows); i++)
            if(g_daySymRows[i].date_key == key)
               WriteLine(h, "SYMBOL" + CsvSeparator + g_daySymRows[i].symbol + CsvSeparator + FormatMoney(g_daySymRows[i].net) + CsvSeparator + FormatVolume(g_daySymRows[i].lot) + CsvSeparator + (string)g_daySymRows[i].deals + CsvSeparator + (string)g_daySymRows[i].wins + CsvSeparator + (string)g_daySymRows[i].losses);
         for(int i = 0; i < ArraySize(g_dayMagRows); i++)
            if(g_dayMagRows[i].date_key == key)
               WriteLine(h, "MAGIC" + CsvSeparator + GetBotNameByMagic(g_dayMagRows[i].magic) + " (" + (string)g_dayMagRows[i].magic + ")" + CsvSeparator + FormatMoney(g_dayMagRows[i].net) + CsvSeparator + FormatVolume(g_dayMagRows[i].lot) + CsvSeparator + (string)g_dayMagRows[i].deals + CsvSeparator + (string)g_dayMagRows[i].wins + CsvSeparator + (string)g_dayMagRows[i].losses);
      }
      FileClose(h);
   }
   else if(g_page == PAGE_DAILY || g_page == PAGE_OVERVIEW)
   {
      WriteLine(h, DailyHeader());
      for(int i = 0; i < ArraySize(g_daily); i++)
         WriteLine(h, DailyLine(i));
      FileClose(h);
      SaveAllData();
   }
   else
   {
      FileClose(h);
      // Cac trang bang khac: lam moi cac file bao cao day du cot
      SaveAllData();
   }
   string root = UseCommonFolder ? "MQL5(Common)\\Files\\" : "MQL5\\Files\\";
   g_statusText = "Đã xuất file: " + root + path;
   Print("[ADDSTAT] ", g_statusText);
}

//+------------------------------------------------------------------+
//| HINH HOC PANEL + CHE DO CHART SACH                               |
//+------------------------------------------------------------------+
// Tinh kich thuoc panel: mac dinh tu phong to phu kin chart de bang to, ro net
void ComputePanelGeometry()
{
   g_px = PanelX; g_py = PanelY; g_pw = PanelWidth; g_ph = PanelHeight;
   int cw = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
   int ch = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS, g_subwin);
   g_lastCw = cw; g_lastCh = ch;
   if(AutoFitChart && cw > 300 && ch > 100)
   {
      g_px = 3; g_py = 2;
      g_pw = cw - 8;
      g_ph = ch - 5;
   }
   if(g_pw < 900) g_pw = 900;
   if(g_ph < 380) g_ph = 380;

   g_rowH = CellFontSize + 10;
   if(g_rowH < 18) g_rowH = 18;
   g_colScale = MathMin(1.7, (double)g_pw / 1100.0);
   if(g_colScale < 1.0) g_colScale = 1.0;

   int top    = 96 + g_rowH + 3;      // duoi hang tieu de cua bang
   int bottom = g_ph - 34;            // tren footer
   int fit = (bottom - top) / g_rowH - 1;
   if(fit < 14) fit = 14;   // du cho trang Overview (14 dong)
   if(fit > 38) fit = 38;
   g_rowsPerPage = AutoFitChart ? fit : MathMin(RowsPerPage, fit);
   g_poolRows = fit + 1;
}

// An toan bo phan nen cua chart (nen, luoi, mui ten lich su lenh)
// de bang thong ke khong bi bat ky thu gi che khuat
void ApplyChartAppearance()
{
   if(!HideChartCandles) return;
   g_savedChartShow = ChartGetInteger(0, CHART_SHOW);
   ChartSetInteger(0, CHART_SHOW, false);
   ChartRedraw();
}

void RestoreChartAppearance()
{
   if(!HideChartCandles) return;
   ChartSetInteger(0, CHART_SHOW, g_savedChartShow);
   ChartRedraw();
}

//+------------------------------------------------------------------+
//| GIAO DIEN DASHBOARD                                              |
//+------------------------------------------------------------------+
color DDColor(const double pct)
{
   if(pct >= DangerDDPercent)  return(NegativeColor);
   if(pct >= WarningDDPercent) return(WarningColor);
   return(PositiveColor);
}

color NetColor(const double v)
{
   if(v >  CalculationTolerance) return(PositiveColor);
   if(v < -CalculationTolerance) return(NegativeColor);
   return(NeutralColor);
}

void ObjRect(const string name, const int x, const int y, const int w, const int hgt,
             const color bg, const color border)
{
   string full = g_prefix + name;
   if(ObjectFind(0, full) < 0)
      ObjectCreate(0, full, OBJ_RECTANGLE_LABEL, g_subwin, 0, 0);
   ObjectSetInteger(0, full, OBJPROP_CORNER, PanelCorner);
   ObjectSetInteger(0, full, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, full, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, full, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, full, OBJPROP_YSIZE, hgt);
   ObjectSetInteger(0, full, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, full, OBJPROP_COLOR, border);
   ObjectSetInteger(0, full, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, full, OBJPROP_BACK, false);
   ObjectSetInteger(0, full, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, full, OBJPROP_HIDDEN, true);
}

void ObjLabel(const string name, const int x, const int y, const string text,
              const color clr, const int fsize, const bool alignRight)
{
   string full = g_prefix + name;
   if(ObjectFind(0, full) < 0)
      ObjectCreate(0, full, OBJ_LABEL, g_subwin, 0, 0);
   ObjectSetInteger(0, full, OBJPROP_CORNER, PanelCorner);
   ObjectSetInteger(0, full, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, full, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, full, OBJPROP_ANCHOR, alignRight ? ANCHOR_RIGHT_UPPER : ANCHOR_LEFT_UPPER);
   ObjectSetString(0, full, OBJPROP_TEXT, text == "" ? " " : text);
   ObjectSetString(0, full, OBJPROP_FONT, FontName);
   ObjectSetInteger(0, full, OBJPROP_FONTSIZE, fsize);
   ObjectSetInteger(0, full, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, full, OBJPROP_BACK, false);
   ObjectSetInteger(0, full, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, full, OBJPROP_HIDDEN, true);
}

void ObjButton(const string name, const int x, const int y, const int w, const int hgt,
               const string text, const color bg)
{
   string full = g_prefix + name;
   if(ObjectFind(0, full) < 0)
      ObjectCreate(0, full, OBJ_BUTTON, g_subwin, 0, 0);
   ObjectSetInteger(0, full, OBJPROP_CORNER, PanelCorner);
   ObjectSetInteger(0, full, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, full, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, full, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, full, OBJPROP_YSIZE, hgt);
   ObjectSetString(0, full, OBJPROP_TEXT, text);
   ObjectSetString(0, full, OBJPROP_FONT, FontName);
   ObjectSetInteger(0, full, OBJPROP_FONTSIZE, CellFontSize);
   ObjectSetInteger(0, full, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, full, OBJPROP_COLOR, TextColor);
   ObjectSetInteger(0, full, OBJPROP_BORDER_COLOR, GridColor);
   ObjectSetInteger(0, full, OBJPROP_STATE, false);
   ObjectSetInteger(0, full, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, full, OBJPROP_HIDDEN, true);
}

void ShowObj(const string name, const bool show)
{
   string full = g_prefix + name;
   if(ObjectFind(0, full) < 0) return;
   ObjectSetInteger(0, full, OBJPROP_TIMEFRAMES, show ? OBJ_ALL_PERIODS : OBJ_NO_PERIODS);
}

// Vi tri hang trong bang
int RowY(const int r) { return(g_py + 96 + g_rowH + 3 + r * g_rowH); }

// Dat noi dung 1 o (r = -1 la hang tieu de)
void SetCell(const int r, const int c, const int colX, const int colW,
             const string text, const color clr, const bool alignRight)
{
   string name = "CELL_" + (string)(r + 1) + "_" + (string)c;
   int y = (r < 0) ? (g_py + 96 + 3) : RowY(r);
   int x = g_px + colX + (alignRight ? colW - 6 : 6);
   ObjLabel(name, x, y, text, clr, CellFontSize, alignRight);
}

void ClearAllCells()
{
   for(int r = -1; r < g_poolRows; r++)
      for(int c = 0; c < ADD_MAX_COLS; c++)
      {
         string full = g_prefix + "CELL_" + (string)(r + 1) + "_" + (string)c;
         if(ObjectFind(0, full) >= 0)
            ObjectSetString(0, full, OBJPROP_TEXT, " ");
      }
}

// Tao khung dashboard mot lan
void CreateDashboard()
{
   if(!EnablePanel) return;
   ObjRect("PANEL", g_px, g_py, g_pw, g_ph, PanelBackgroundColor, GridColor);
   ObjRect("TITLEBAR", g_px, g_py, g_pw, 26, HeaderBackgroundColor, GridColor);
   ObjLabel("TITLE", g_px + 8, g_py + 5, "BẢNG THỐNG KÊ DRAWDOWN TÀI KHOẢN  |  Vũ Trụ EA Forex @vutruea",
            TextColor, HeaderFontSize, false);

   string navCap[8] = { "Tổng quan", "Theo ngày", "Theo tháng", "Theo năm", "Theo cặp", "Theo bot", "Xuất file", "Làm mới" };
   int bw = 95, bh = 22;
   for(int i = 0; i < 8; i++)
      ObjButton("NAV_" + (string)i, g_px + 6 + i * (bw + 3), g_py + 32, bw, bh, navCap[i], GridColor);

   ObjRect("SUMBAR", g_px + 4, g_py + 58, g_pw - 8, 34, HeaderBackgroundColor, GridColor);
   ObjLabel("SUM1", g_px + 10, g_py + 61, " ", TextColor, CellFontSize, false);
   ObjLabel("SUM2", g_px + 10, g_py + 76, " ", NeutralColor, CellFontSize, false);

   ObjRect("HEADROW", g_px + 4, g_py + 96, g_pw - 8, g_rowH, HeaderBackgroundColor, GridColor);

   // Nen soc + vien cho tung dong: moi ngay/moi muc nam trong mot o ro rang
   for(int r = 0; r < g_poolRows - 1; r++)
      ObjRect("ROW_" + (string)r, g_px + 4, RowY(r) - 2, g_pw - 8, g_rowH - 1,
              ((r % 2) == 0) ? RowColor1 : RowColor2, GridColor);

   // Pool cac o du lieu
   for(int r = -1; r < g_poolRows; r++)
      for(int c = 0; c < ADD_MAX_COLS; c++)
         SetCell(r, c, 0, 100, " ", TextColor, false);

   // Footer: phan trang + dieu huong chi tiet ngay
   int fy = g_py + g_ph - 28;
   ObjButton("PG_FIRST", g_px + 6,   fy, 36, 20, "|<", GridColor);
   ObjButton("PG_PREV",  g_px + 46,  fy, 36, 20, "<",  GridColor);
   ObjButton("PG_NEXT",  g_px + 86,  fy, 36, 20, ">",  GridColor);
   ObjButton("PG_LAST",  g_px + 126, fy, 36, 20, ">|", GridColor);
   ObjLabel("PG_LBL", g_px + 172, fy + 3, " ", NeutralColor, CellFontSize, false);
   ObjButton("BTN_BACK",    g_px + 6,   fy, 60, 20, "< Quay lại",   GridColor);
   ObjButton("BTN_PREVDAY", g_px + 70,  fy, 80, 20, "< Ngày trước", GridColor);
   ObjButton("BTN_NEXTDAY", g_px + 154, fy, 80, 20, "Ngày sau >", GridColor);
   ObjLabel("STATUS", g_px + 250, fy + 3, " ", NeutralColor, CellFontSize, false);
}

void DeleteDashboardObjects()
{
   ObjectsDeleteAll(0, g_prefix, -1, -1);
   ChartRedraw();
}

//+------------------------------------------------------------------+
//| SAP XEP INDEX HIEN THI                                           |
//+------------------------------------------------------------------+
// Sap xep index cua g_daily theo key GIAM dan (ngay moi nhat len tren)
void BuildDailyOrderDesc(int &idx[])
{
   int n = ArraySize(g_daily);
   ArrayResize(idx, n);
   for(int i = 0; i < n; i++) idx[i] = i;
   for(int i = 1; i < n; i++)
   {
      int v = idx[i]; int j = i - 1;
      while(j >= 0 && StringCompare(g_daily[idx[j]].p.key, g_daily[v].p.key) < 0)
      { idx[j + 1] = idx[j]; j--; }
      idx[j + 1] = v;
   }
}

void BuildPeriodOrderDesc(PeriodStats &arr[], int &idx[])
{
   int n = ArraySize(arr);
   ArrayResize(idx, n);
   for(int i = 0; i < n; i++) idx[i] = i;
   for(int i = 1; i < n; i++)
   {
      int v = idx[i]; int j = i - 1;
      while(j >= 0 && StringCompare(arr[idx[j]].key, arr[v].key) < 0)
      { idx[j + 1] = idx[j]; j--; }
      idx[j + 1] = v;
   }
}

// Sap xep symbol theo Net tang dan (lo nhieu len truoc)
void BuildSymbolOrder(int &idx[])
{
   int n = ArraySize(g_symbols);
   int all[]; ArrayResize(all, 0);
   for(int i = 0; i < n; i++)
   {
      if(ShowOnlyLosingSymbols &&
         !(g_symbols[i].net_profit < -CalculationTolerance || g_symbols[i].gross_loss > CalculationTolerance))
         continue;
      int k = ArraySize(all); ArrayResize(all, k + 1); all[k] = i;
   }
   int m = ArraySize(all);
   for(int i = 1; i < m; i++)
   {
      int v = all[i]; int j = i - 1;
      while(j >= 0 && g_symbols[all[j]].net_profit > g_symbols[v].net_profit)
      { all[j + 1] = all[j]; j--; }
      all[j + 1] = v;
   }
   ArrayResize(idx, m);
   for(int i = 0; i < m; i++) idx[i] = all[i];
}

// Sap xep magic theo Net giam dan (lai nhieu len truoc)
void BuildMagicOrder(int &idx[])
{
   int n = ArraySize(g_magics);
   ArrayResize(idx, n);
   for(int i = 0; i < n; i++) idx[i] = i;
   for(int i = 1; i < n; i++)
   {
      int v = idx[i]; int j = i - 1;
      while(j >= 0 && g_magics[idx[j]].net_profit < g_magics[v].net_profit)
      { idx[j + 1] = idx[j]; j--; }
      idx[j + 1] = v;
   }
}

//+------------------------------------------------------------------+
//| CAC TRANG                                                        |
//+------------------------------------------------------------------+
void DrawHeaderCells(string &caps[], int &widths[], bool &rights[], int &colX[])
{
   int x = 0;
   int n = ArraySize(caps);
   for(int c = 0; c < n; c++)
      widths[c] = (int)(widths[c] * g_colScale);
   ArrayResize(colX, n);
   for(int c = 0; c < n; c++)
   {
      colX[c] = x;
      SetCell(-1, c, x, widths[c], caps[c], TextColor, rights[c]);
      x += widths[c];
   }
}

void SetPageLabel(const int offset, const int total)
{
   int pages = (total + g_rowsPerPage - 1) / g_rowsPerPage;
   if(pages < 1) pages = 1;
   int cur = offset / g_rowsPerPage + 1;
   ObjLabel("PG_LBL", g_px + 172, g_py + g_ph - 25,
            StringFormat("Trang %d / %d  (%d dòng)", cur, pages, total), NeutralColor, CellFontSize, false);
}

void DrawOverviewPage()
{
   datetime now = GetServerTime();
   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   double eq  = AccountInfoDouble(ACCOUNT_EQUITY);
   string tk = GetDateKey(now), mk = GetMonthKey(now), yk = GetYearKey(now);
   int di = FindDaily(tk);
   int mi = -1, yi = -1;
   for(int i = 0; i < ArraySize(g_monthly); i++) if(g_monthly[i].key == mk) { mi = i; break; }
   for(int i = 0; i < ArraySize(g_yearly);  i++) if(g_yearly[i].key  == yk) { yi = i; break; }

   int W1 = (int)(250 * g_colScale), W2 = (int)(270 * g_colScale),
       W3 = (int)(250 * g_colScale), W4 = (int)(280 * g_colScale);
   int r = 0;
   // Cot 1-2
   SetCell(r, 0, 0, W1, "Tài khoản",       NeutralColor, false); SetCell(r, 1, W1, W2, (string)g_login, TextColor, false); r++;
   SetCell(r, 0, 0, W1, "Máy chủ sàn", NeutralColor, false); SetCell(r, 1, W1, W2, g_server, TextColor, false); r++;
   SetCell(r, 0, 0, W1, "Giờ server",   NeutralColor, false); SetCell(r, 1, W1, W2, TimeToString(now, TIME_DATE|TIME_SECONDS), TextColor, false); r++;
   SetCell(r, 0, 0, W1, "Tiền tệ",      NeutralColor, false); SetCell(r, 1, W1, W2, g_currency, TextColor, false); r++;
   SetCell(r, 0, 0, W1, "Số dư (Balance)",       NeutralColor, false); SetCell(r, 1, W1, W2, FormatMoney(bal), TextColor, false); r++;
   SetCell(r, 0, 0, W1, "Vốn (Equity)",        NeutralColor, false); SetCell(r, 1, W1, W2, FormatMoney(eq), NetColor(eq - bal), false); r++;
   SetCell(r, 0, 0, W1, "Lãi/lỗ đang chạy",  NeutralColor, false); SetCell(r, 1, W1, W2, FormatMoney(eq - bal), NetColor(eq - bal), false); r++;
   if(di >= 0)
   {
      SetCell(r, 0, 0, W1, "Lãi ròng hôm nay",   NeutralColor, false); SetCell(r, 1, W1, W2, FormatMoney(g_daily[di].p.net_profit), NetColor(g_daily[di].p.net_profit), false); r++;
      SetCell(r, 0, 0, W1, "Tổng lot hôm nay",    NeutralColor, false); SetCell(r, 1, W1, W2, FormatVolume(g_daily[di].p.total_volume), TextColor, false); r++;
      SetCell(r, 0, 0, W1, "Lệnh đóng hôm nay", NeutralColor, false); SetCell(r, 1, W1, W2, (string)g_daily[di].p.closed_deals, TextColor, false); r++;
      SetCell(r, 0, 0, W1, "Max Equity DD hôm nay",NeutralColor, false);
      SetCell(r, 1, W1, W2, FormatMoney(g_daily[di].max_equity_dd_money) + "  (" + FormatPercent(g_daily[di].max_equity_dd_percent) + ")", DDColor(g_daily[di].max_equity_dd_percent), false); r++;
      SetCell(r, 0, 0, W1, "Equity DD hiện tại",  NeutralColor, false);
      SetCell(r, 1, W1, W2, FormatMoney(g_curEquityDD) + "  (" + FormatPercent(g_curEquityDDPct) + ")", DDColor(g_curEquityDDPct), false); r++;
      SetCell(r, 0, 0, W1, "DD so với số dư đầu ngày", NeutralColor, false);
      SetCell(r, 1, W1, W2, FormatMoney(g_daily[di].dd_from_start_money) + "  (" + FormatPercent(g_daily[di].dd_from_start_percent) + ")", DDColor(g_daily[di].dd_from_start_percent), false); r++;
   }
   // Cot 3-4
   r = 0;
   SetCell(r, 2, W1 + W2, W3, "Lãi ròng tháng này",    NeutralColor, false); SetCell(r, 3, W1 + W2 + W3, W4, (mi >= 0 ? FormatMoney(g_monthly[mi].net_profit) : "0.00"), NetColor(mi >= 0 ? g_monthly[mi].net_profit : 0), false); r++;
   SetCell(r, 2, W1 + W2, W3, "Lãi ròng năm nay",     NeutralColor, false); SetCell(r, 3, W1 + W2 + W3, W4, (yi >= 0 ? FormatMoney(g_yearly[yi].net_profit) : "0.00"), NetColor(yi >= 0 ? g_yearly[yi].net_profit : 0), false); r++;
   SetCell(r, 2, W1 + W2, W3, "Lãi ròng toàn bộ lịch sử", NeutralColor, false); SetCell(r, 3, W1 + W2 + W3, W4, FormatMoney(g_totalNet), NetColor(g_totalNet), false); r++;
   SetCell(r, 2, W1 + W2, W3, "Tổng lãi / Tổng lỗ", NeutralColor, false); SetCell(r, 3, W1 + W2 + W3, W4, FormatMoney(g_totalGrossP) + " / -" + FormatMoney(g_totalGrossL), TextColor, false); r++;
   SetCell(r, 2, W1 + W2, W3, "Phí (Comm / Swap / Fee)",   NeutralColor, false); SetCell(r, 3, W1 + W2 + W3, W4, FormatMoney(g_totalComm) + " / " + FormatMoney(g_totalSwap) + " / " + FormatMoney(g_totalFee), TextColor, false); r++;
   SetCell(r, 2, W1 + W2, W3, "Tổng lot đã đóng",    NeutralColor, false); SetCell(r, 3, W1 + W2 + W3, W4, FormatVolume(g_totalVolume), TextColor, false); r++;
   SetCell(r, 2, W1 + W2, W3, "Lệnh đóng (Thắng/Thua/Hòa)", NeutralColor, false); SetCell(r, 3, W1 + W2 + W3, W4, StringFormat("%d  (%d / %d / %d)", g_totalDeals, g_totalWins, g_totalLosses, g_totalBE), TextColor, false); r++;
   SetCell(r, 2, W1 + W2, W3, "Tỷ lệ thắng / Profit Factor", NeutralColor, false); SetCell(r, 3, W1 + W2 + W3, W4, FormatPercent(WinRateOf(g_totalWins, g_totalDeals)) + "  /  " + FormatPF(g_totalGrossP, g_totalGrossL), TextColor, false); r++;
   SetCell(r, 2, W1 + W2, W3, "TB lệnh thắng / lệnh thua", NeutralColor, false);
   double aw = (g_totalWins > 0 ? g_totalGrossP / g_totalWins : 0);
   double al = (g_totalLosses > 0 ? g_totalGrossL / g_totalLosses : 0);
   SetCell(r, 3, W1 + W2 + W3, W4, FormatMoney(aw) + " / -" + FormatMoney(al), TextColor, false); r++;
   SetCell(r, 2, W1 + W2, W3, "Chuỗi thắng / thua dài nhất", NeutralColor, false); SetCell(r, 3, W1 + W2 + W3, W4, (string)g_maxWinStreak + " / " + (string)g_maxLossStreak, TextColor, false); r++;
   SetCell(r, 2, W1 + W2, W3, "Max Balance DD lịch sử", NeutralColor, false);
   SetCell(r, 3, W1 + W2 + W3, W4, FormatMoney(g_accMaxBalDD) + "  (" + FormatPercent(g_accMaxBalDDPct) + ")", DDColor(g_accMaxBalDDPct), false); r++;
   SetCell(r, 2, W1 + W2, W3, "Số dư ban đầu (tái tạo)", NeutralColor, false); SetCell(r, 3, W1 + W2 + W3, W4, FormatMoney(g_initialBalance), TextColor, false); r++;
   SetCell(r, 2, W1 + W2, W3, "Số mẫu Equity (RAM)", NeutralColor, false); SetCell(r, 3, W1 + W2 + W3, W4, (string)ArraySize(g_samples), TextColor, false); r++;

   // Sparkline Equity hom nay (don gian, khong dung thu vien ngoai)
   if(EnableEquityCurve)
   {
      int ns = ArraySize(g_samples);
      string spark = "";
      if(ns > 1)
      {
         double mn = DBL_MAX, mx = -DBL_MAX;
         int from = MathMax(0, ns - 60);
         for(int i = from; i < ns; i++)
         { if(g_samples[i].equity < mn) mn = g_samples[i].equity; if(g_samples[i].equity > mx) mx = g_samples[i].equity; }
         string lv = "_.-=^";
         for(int i = from; i < ns; i++)
         {
            int k = (mx - mn > ADD_EPS) ? (int)MathRound(4.0 * (g_samples[i].equity - mn) / (mx - mn)) : 2;
            if(k < 0) k = 0; if(k > 4) k = 4;
            spark += StringSubstr(lv, k, 1);
         }
      }
      SetCell(13, 0, 0, W1, "Xu hướng Equity (hôm nay)", NeutralColor, false);
      SetCell(13, 1, W1, W2 + W3 + W4, spark, PositiveColor, false);
   }
   SetPageLabel(0, 1);
}

void DrawDailyPage()
{
   string caps[13]   = { "Ngày", "Lãi ròng", "Tổng lãi", "Tổng lỗ", "Lot", "Lệnh", "Win%", "PF", "EqDD $", "EqDD %", "BalDD %", "Cặp tốt nhất", "Cặp tệ nhất" };
   int    widths[13] = { 84, 92, 86, 86, 62, 52, 56, 52, 84, 62, 62, 105, 105 };
   bool   rights[13] = { false, true, true, true, true, true, true, true, true, true, true, false, false };
   int colX[];
   DrawHeaderCells(caps, widths, rights, colX);

   int order[];
   BuildDailyOrderDesc(order);
   int total = ArraySize(order);
   int off = g_pageOffset[PAGE_DAILY];
   if(off >= total) off = MathMax(0, total - g_rowsPerPage);
   if(off < 0) off = 0;
   g_pageOffset[PAGE_DAILY] = off;

   ArrayResize(g_rowDayIndex, g_poolRows);
   for(int i = 0; i < g_poolRows; i++) g_rowDayIndex[i] = -1;

   int rows = MathMin(g_rowsPerPage, MathMin(g_poolRows, total - off));
   for(int r = 0; r < rows; r++)
   {
      int i = order[off + r];
      g_rowDayIndex[r] = i;
      color nc = NetColor(g_daily[i].p.net_profit);
      SetCell(r, 0,  colX[0],  widths[0],  g_daily[i].p.key + " >", TextColor, false);
      SetCell(r, 1,  colX[1],  widths[1],  FormatMoney(g_daily[i].p.net_profit), nc, true);
      SetCell(r, 2,  colX[2],  widths[2],  FormatMoney(g_daily[i].p.gross_profit), PositiveColor, true);
      SetCell(r, 3,  colX[3],  widths[3],  "-" + FormatMoney(g_daily[i].p.gross_loss), NegativeColor, true);
      SetCell(r, 4,  colX[4],  widths[4],  FormatVolume(g_daily[i].p.total_volume), TextColor, true);
      SetCell(r, 5,  colX[5],  widths[5],  (string)g_daily[i].p.closed_deals, TextColor, true);
      SetCell(r, 6,  colX[6],  widths[6],  DoubleToString(WinRateOf(g_daily[i].p.winning_deals, g_daily[i].p.closed_deals), 1), TextColor, true);
      SetCell(r, 7,  colX[7],  widths[7],  FormatPF(g_daily[i].p.gross_profit, g_daily[i].p.gross_loss), TextColor, true);
      string estMark = g_daily[i].eq_est ? "~" : "";
      SetCell(r, 8,  colX[8],  widths[8],  estMark + FormatMoney(g_daily[i].max_equity_dd_money), DDColor(g_daily[i].max_equity_dd_percent), true);
      SetCell(r, 9,  colX[9],  widths[9],  estMark + DoubleToString(g_daily[i].max_equity_dd_percent, 2), DDColor(g_daily[i].max_equity_dd_percent), true);
      SetCell(r, 10, colX[10], widths[10], DoubleToString(g_daily[i].p.max_bal_dd_percent, 2), DDColor(g_daily[i].p.max_bal_dd_percent), true);
      SetCell(r, 11, colX[11], widths[11], TruncText(g_daily[i].best_symbol, 12), PositiveColor, false);
      SetCell(r, 12, colX[12], widths[12], TruncText(g_daily[i].worst_symbol, 12), NegativeColor, false);
   }
   SetPageLabel(off, total);
}

void DrawMonthlyPage()
{
   string caps[13]   = { "Tháng", "Số dư đầu", "Số dư cuối", "Lãi ròng", "Lot", "Lệnh", "Win%", "PF", "BalDD $", "BalDD %", "Ngày tốt nhất", "Ngày tệ nhất", "Cặp tốt/tệ" };
   int    widths[13] = { 66, 90, 90, 92, 62, 52, 56, 52, 84, 62, 86, 86, 140 };
   bool   rights[13] = { false, true, true, true, true, true, true, true, true, true, false, false, false };
   int colX[];
   DrawHeaderCells(caps, widths, rights, colX);

   int order[];
   BuildPeriodOrderDesc(g_monthly, order);
   int total = ArraySize(order);
   int off = g_pageOffset[PAGE_MONTHLY];
   if(off >= total) off = MathMax(0, total - g_rowsPerPage);
   if(off < 0) off = 0;
   g_pageOffset[PAGE_MONTHLY] = off;

   int rows = MathMin(g_rowsPerPage, MathMin(g_poolRows, total - off));
   for(int r = 0; r < rows; r++)
   {
      int i = order[off + r];
      string bd, wd, bs, ws;
      BestWorstDayForPrefix(g_monthly[i].key, bd, wd);
      BestWorstSymbolForPrefix(g_monthly[i].key, bs, ws);
      SetCell(r, 0,  colX[0],  widths[0],  g_monthly[i].key, TextColor, false);
      SetCell(r, 1,  colX[1],  widths[1],  FormatMoney(g_monthly[i].start_balance), TextColor, true);
      SetCell(r, 2,  colX[2],  widths[2],  FormatMoney(g_monthly[i].end_balance), TextColor, true);
      SetCell(r, 3,  colX[3],  widths[3],  FormatMoney(g_monthly[i].net_profit), NetColor(g_monthly[i].net_profit), true);
      SetCell(r, 4,  colX[4],  widths[4],  FormatVolume(g_monthly[i].total_volume), TextColor, true);
      SetCell(r, 5,  colX[5],  widths[5],  (string)g_monthly[i].closed_deals, TextColor, true);
      SetCell(r, 6,  colX[6],  widths[6],  DoubleToString(WinRateOf(g_monthly[i].winning_deals, g_monthly[i].closed_deals), 1), TextColor, true);
      SetCell(r, 7,  colX[7],  widths[7],  FormatPF(g_monthly[i].gross_profit, g_monthly[i].gross_loss), TextColor, true);
      SetCell(r, 8,  colX[8],  widths[8],  FormatMoney(g_monthly[i].max_bal_dd_money), DDColor(g_monthly[i].max_bal_dd_percent), true);
      SetCell(r, 9,  colX[9],  widths[9],  DoubleToString(g_monthly[i].max_bal_dd_percent, 2), DDColor(g_monthly[i].max_bal_dd_percent), true);
      SetCell(r, 10, colX[10], widths[10], bd, PositiveColor, false);
      SetCell(r, 11, colX[11], widths[11], wd, NegativeColor, false);
      SetCell(r, 12, colX[12], widths[12], TruncText(bs, 8) + " / " + TruncText(ws, 8), TextColor, false);
   }
   SetPageLabel(off, total);
}

void DrawYearlyPage()
{
   string caps[13]   = { "Năm", "Số dư đầu", "Số dư cuối", "Lãi ròng", "Lot", "Lệnh", "Win%", "PF", "MaxDD $", "MaxDD %", "Tháng tốt nhất", "Tháng tệ nhất", "Cặp tốt/tệ" };
   int    widths[13] = { 56, 92, 92, 96, 66, 56, 56, 52, 86, 64, 88, 88, 140 };
   bool   rights[13] = { false, true, true, true, true, true, true, true, true, true, false, false, false };
   int colX[];
   DrawHeaderCells(caps, widths, rights, colX);

   int order[];
   BuildPeriodOrderDesc(g_yearly, order);
   int total = ArraySize(order);
   int off = g_pageOffset[PAGE_YEARLY];
   if(off >= total) off = MathMax(0, total - g_rowsPerPage);
   if(off < 0) off = 0;
   g_pageOffset[PAGE_YEARLY] = off;

   int rows = MathMin(g_rowsPerPage, MathMin(g_poolRows, total - off));
   for(int r = 0; r < rows; r++)
   {
      int i = order[off + r];
      string bm, wm, bs, ws;
      BestWorstMonthForPrefix(g_yearly[i].key, bm, wm);
      BestWorstSymbolForPrefix(g_yearly[i].key, bs, ws);
      SetCell(r, 0,  colX[0],  widths[0],  g_yearly[i].key, TextColor, false);
      SetCell(r, 1,  colX[1],  widths[1],  FormatMoney(g_yearly[i].start_balance), TextColor, true);
      SetCell(r, 2,  colX[2],  widths[2],  FormatMoney(g_yearly[i].end_balance), TextColor, true);
      SetCell(r, 3,  colX[3],  widths[3],  FormatMoney(g_yearly[i].net_profit), NetColor(g_yearly[i].net_profit), true);
      SetCell(r, 4,  colX[4],  widths[4],  FormatVolume(g_yearly[i].total_volume), TextColor, true);
      SetCell(r, 5,  colX[5],  widths[5],  (string)g_yearly[i].closed_deals, TextColor, true);
      SetCell(r, 6,  colX[6],  widths[6],  DoubleToString(WinRateOf(g_yearly[i].winning_deals, g_yearly[i].closed_deals), 1), TextColor, true);
      SetCell(r, 7,  colX[7],  widths[7],  FormatPF(g_yearly[i].gross_profit, g_yearly[i].gross_loss), TextColor, true);
      SetCell(r, 8,  colX[8],  widths[8],  FormatMoney(g_yearly[i].max_bal_dd_money), DDColor(g_yearly[i].max_bal_dd_percent), true);
      SetCell(r, 9,  colX[9],  widths[9],  DoubleToString(g_yearly[i].max_bal_dd_percent, 2), DDColor(g_yearly[i].max_bal_dd_percent), true);
      SetCell(r, 10, colX[10], widths[10], bm, PositiveColor, false);
      SetCell(r, 11, colX[11], widths[11], wm, NegativeColor, false);
      SetCell(r, 12, colX[12], widths[12], TruncText(bs, 8) + " / " + TruncText(ws, 8), TextColor, false);
   }
   SetPageLabel(off, total);
}

void DrawSymbolPage()
{
   string caps[13]   = { "Cặp tiền", "Lãi ròng", "Tổng lãi", "Tổng lỗ", "Tiền âm", "Lot", "Lệnh", "T/B", "Win%", "PF", "Lãi/Lot", "Ngày tệ nhất", "Bot tệ nhất" };
   int    widths[13] = { 92, 92, 86, 86, 90, 62, 52, 62, 56, 52, 76, 90, 100 };
   bool   rights[13] = { false, true, true, true, true, true, true, true, true, true, true, false, false };
   int colX[];
   DrawHeaderCells(caps, widths, rights, colX);

   int order[];
   BuildSymbolOrder(order);
   int total = ArraySize(order);
   int off = g_pageOffset[PAGE_SYMBOL];
   if(off >= total) off = MathMax(0, total - g_rowsPerPage);
   if(off < 0) off = 0;
   g_pageOffset[PAGE_SYMBOL] = off;

   int rows = MathMin(g_rowsPerPage, MathMin(g_poolRows, total - off));
   for(int r = 0; r < rows; r++)
   {
      int i = order[off + r];
      double ppl = (g_symbols[i].total_volume > ADD_EPS) ? g_symbols[i].net_profit / g_symbols[i].total_volume : 0.0;
      SetCell(r, 0,  colX[0],  widths[0],  TruncText(g_symbols[i].symbol, 11), TextColor, false);
      SetCell(r, 1,  colX[1],  widths[1],  FormatMoney(g_symbols[i].net_profit), NetColor(g_symbols[i].net_profit), true);
      SetCell(r, 2,  colX[2],  widths[2],  FormatMoney(g_symbols[i].gross_profit), PositiveColor, true);
      SetCell(r, 3,  colX[3],  widths[3],  "-" + FormatMoney(g_symbols[i].gross_loss), NegativeColor, true);
      SetCell(r, 4,  colX[4],  widths[4],  "-" + FormatMoney(g_symbols[i].negative_amount), NegativeColor, true);
      SetCell(r, 5,  colX[5],  widths[5],  FormatVolume(g_symbols[i].total_volume), TextColor, true);
      SetCell(r, 6,  colX[6],  widths[6],  (string)g_symbols[i].closed_deals, TextColor, true);
      SetCell(r, 7,  colX[7],  widths[7],  (string)g_symbols[i].wins + "/" + (string)g_symbols[i].losses, TextColor, true);
      SetCell(r, 8,  colX[8],  widths[8],  DoubleToString(WinRateOf(g_symbols[i].wins, g_symbols[i].closed_deals), 1), TextColor, true);
      SetCell(r, 9,  colX[9],  widths[9],  FormatPF(g_symbols[i].gross_profit, g_symbols[i].gross_loss), TextColor, true);
      SetCell(r, 10, colX[10], widths[10], FormatMoney(ppl), NetColor(ppl), true);
      SetCell(r, 11, colX[11], widths[11], g_symbols[i].worst_day, NegativeColor, false);
      SetCell(r, 12, colX[12], widths[12], g_symbols[i].has_wm ? TruncText(GetBotNameByMagic(g_symbols[i].worst_magic), 12) : "", NegativeColor, false);
   }
   SetPageLabel(off, total);
}

void DrawMagicPage()
{
   string caps[13]   = { "Magic", "Tên Bot", "Lãi ròng", "Tổng lỗ", "Tiền âm", "Lot", "Lệnh", "Win%", "PF", "Max DD", "Cặp tốt nhất", "Cặp tệ nhất", "Lệnh cuối" };
   int    widths[13] = { 70, 150, 92, 86, 90, 62, 52, 56, 52, 84, 90, 90, 110 };
   bool   rights[13] = { false, false, true, true, true, true, true, true, true, true, false, false, false };
   int colX[];
   DrawHeaderCells(caps, widths, rights, colX);

   int order[];
   BuildMagicOrder(order);
   int total = ArraySize(order);
   int off = g_pageOffset[PAGE_MAGIC];
   if(off >= total) off = MathMax(0, total - g_rowsPerPage);
   if(off < 0) off = 0;
   g_pageOffset[PAGE_MAGIC] = off;

   int rows = MathMin(g_rowsPerPage, MathMin(g_poolRows, total - off));
   for(int r = 0; r < rows; r++)
   {
      int i = order[off + r];
      SetCell(r, 0,  colX[0],  widths[0],  (string)g_magics[i].magic, TextColor, false);
      SetCell(r, 1,  colX[1],  widths[1],  TruncText(g_magics[i].bot_name, 20), TextColor, false);
      SetCell(r, 2,  colX[2],  widths[2],  FormatMoney(g_magics[i].net_profit), NetColor(g_magics[i].net_profit), true);
      SetCell(r, 3,  colX[3],  widths[3],  "-" + FormatMoney(g_magics[i].gross_loss), NegativeColor, true);
      SetCell(r, 4,  colX[4],  widths[4],  "-" + FormatMoney(g_magics[i].negative_amount), NegativeColor, true);
      SetCell(r, 5,  colX[5],  widths[5],  FormatVolume(g_magics[i].total_volume), TextColor, true);
      SetCell(r, 6,  colX[6],  widths[6],  (string)g_magics[i].closed_deals, TextColor, true);
      SetCell(r, 7,  colX[7],  widths[7],  DoubleToString(WinRateOf(g_magics[i].wins, g_magics[i].closed_deals), 1), TextColor, true);
      SetCell(r, 8,  colX[8],  widths[8],  FormatPF(g_magics[i].gross_profit, g_magics[i].gross_loss), TextColor, true);
      SetCell(r, 9,  colX[9],  widths[9],  FormatMoney(g_magics[i].max_dd), TextColor, true);
      SetCell(r, 10, colX[10], widths[10], TruncText(g_magics[i].best_symbol, 11), PositiveColor, false);
      SetCell(r, 11, colX[11], widths[11], TruncText(g_magics[i].worst_symbol, 11), NegativeColor, false);
      SetCell(r, 12, colX[12], widths[12], (g_magics[i].last_trade > 0 ? TimeToString(g_magics[i].last_trade, TIME_DATE) : ""), NeutralColor, false);
   }
   SetPageLabel(off, total);
}

void DrawSelectedDayDetails()
{
   if(g_selectedDay < 0 || g_selectedDay >= ArraySize(g_daily)) { g_page = PAGE_DAILY; DrawDailyPage(); return; }
   string key = g_daily[g_selectedDay].p.key;
   int i = g_selectedDay;
   int W1 = (int)(220 * g_colScale), W2 = (int)(210 * g_colScale),
       W3 = (int)(220 * g_colScale), W4 = (int)(230 * g_colScale);
   int r = 0;
   SetCell(r, 0, 0, W1, "NGÀY ĐƯỢC CHỌN", WarningColor, false);
   SetCell(r, 1, W1, W2, key, WarningColor, false);
   SetCell(r, 2, W1 + W2, W3, "Số dư đầu / cuối ngày", NeutralColor, false);
   SetCell(r, 3, W1 + W2 + W3, W4, FormatMoney(g_daily[i].p.start_balance) + " / " + FormatMoney(g_daily[i].p.end_balance), TextColor, false);
   r++;
   SetCell(r, 0, 0, W1, "Lãi ròng", NeutralColor, false);
   SetCell(r, 1, W1, W2, FormatMoney(g_daily[i].p.net_profit), NetColor(g_daily[i].p.net_profit), false);
   SetCell(r, 2, W1 + W2, W3, "Tổng số tiền âm (Gross Loss)", NeutralColor, false);
   SetCell(r, 3, W1 + W2 + W3, W4, "-" + FormatMoney(g_daily[i].p.gross_loss), NegativeColor, false);
   r++;
   SetCell(r, 0, 0, W1, "Tổng Lot / Số lệnh", NeutralColor, false);
   SetCell(r, 1, W1, W2, FormatVolume(g_daily[i].p.total_volume) + " / " + (string)g_daily[i].p.closed_deals, TextColor, false);
   SetCell(r, 2, W1 + W2, W3, "Tỷ lệ thắng / PF", NeutralColor, false);
   SetCell(r, 3, W1 + W2 + W3, W4, FormatPercent(WinRateOf(g_daily[i].p.winning_deals, g_daily[i].p.closed_deals)) + " / " + FormatPF(g_daily[i].p.gross_profit, g_daily[i].p.gross_loss), TextColor, false);
   r++;
   SetCell(r, 0, 0, W1, g_daily[i].eq_est ? "Max Equity DD (~ ước tính)" : "Max Equity DD (đo trực tiếp)", NeutralColor, false);
   SetCell(r, 1, W1, W2, (g_daily[i].eq_est ? "~" : "") + FormatMoney(g_daily[i].max_equity_dd_money) + " (" + FormatPercent(g_daily[i].max_equity_dd_percent) + ")", DDColor(g_daily[i].max_equity_dd_percent), false);
   SetCell(r, 2, W1 + W2, W3, "Max Balance DD (lịch sử)", NeutralColor, false);
   SetCell(r, 3, W1 + W2 + W3, W4, FormatMoney(g_daily[i].p.max_bal_dd_money) + " (" + FormatPercent(g_daily[i].p.max_bal_dd_percent) + ")", DDColor(g_daily[i].p.max_bal_dd_percent), false);
   r++;
   SetCell(r, 0, 0, W1, "Đỉnh / Đáy Equity", NeutralColor, false);
   SetCell(r, 1, W1, W2, FormatMoney(g_daily[i].peak_equity) + " / " + FormatMoney(g_daily[i].lowest_equity), TextColor, false);
   SetCell(r, 2, W1 + W2, W3, "Bot lãi nhất / lỗ nhất", NeutralColor, false);
   string bb = g_daily[i].has_best_magic ? GetBotNameByMagic(g_daily[i].best_magic) : "-";
   string wb = g_daily[i].has_worst_magic ? GetBotNameByMagic(g_daily[i].worst_magic) : "-";
   SetCell(r, 3, W1 + W2 + W3, W4, TruncText(bb, 14) + " / " + TruncText(wb, 14), TextColor, false);
   r++;
   SetCell(r, 0, 0, W1, "Cặp lãi nhất / lỗ nhất", NeutralColor, false);
   SetCell(r, 1, W1, W2, TruncText(g_daily[i].best_symbol, 11) + " / " + TruncText(g_daily[i].worst_symbol, 11), TextColor, false);
   r++;

   // Bang phan ra symbol & magic cua ngay
   SetCell(r, 0, 0, 220, "--- THEO CẶP TIỀN ---", WarningColor, false);
   SetCell(r, 2, (int)(550 * g_colScale), 220, "--- THEO BOT / MAGIC ---", WarningColor, false);
   r++;
   int headR = r;
   int cA = 0,                       wA = (int)(140 * g_colScale);
   int cB = cA + wA,                 wB = (int)(110 * g_colScale);
   int cC = cB + wB,                 wC = (int)(90  * g_colScale);
   int cD = cC + wC,                 wD = (int)(90  * g_colScale);
   int cE = (int)(550 * g_colScale), wE = (int)(200 * g_colScale);
   int cF = cE + wE,                 wF = (int)(110 * g_colScale);
   int cG = cF + wF,                 wG = (int)(90  * g_colScale);
   int cH = cG + wG,                 wH = (int)(100 * g_colScale);
   SetCell(headR, 0, cA, wA, "Cặp tiền", NeutralColor, false);
   SetCell(headR, 1, cB, wB, "Lãi ròng", NeutralColor, true);
   SetCell(headR, 4, cC, wC, "Lot", NeutralColor, true);
   SetCell(headR, 5, cD, wD, "Lệnh T/B", NeutralColor, true);
   SetCell(headR, 2, cE, wE, "Bot (Magic)", NeutralColor, false);
   SetCell(headR, 3, cF, wF, "Lãi ròng", NeutralColor, true);
   SetCell(headR, 6, cG, wG, "Lot", NeutralColor, true);
   SetCell(headR, 7, cH, wH, "Lệnh T/B", NeutralColor, true);
   r++;
   int maxRows = g_poolRows - r - 1;

   // Lay du lieu: neu ngay dang tich luy -> doc truc tiep bo dem, nguoc lai doc kho
   string sN[]; double sV[], sL[]; int sD[], sW[], sX[];
   long   mN[]; double mV[], mL[]; int mD[], mW[], mX[];
   ArrayResize(sN, 0); ArrayResize(sV, 0); ArrayResize(sL, 0); ArrayResize(sD, 0); ArrayResize(sW, 0); ArrayResize(sX, 0);
   ArrayResize(mN, 0); ArrayResize(mV, 0); ArrayResize(mL, 0); ArrayResize(mD, 0); ArrayResize(mW, 0); ArrayResize(mX, 0);
   if(g_accDayKey == key)
   {
      for(int k = 0; k < ArraySize(g_accSym); k++)
      {
         int n = ArraySize(sN);
         ArrayResize(sN, n+1); ArrayResize(sV, n+1); ArrayResize(sL, n+1); ArrayResize(sD, n+1); ArrayResize(sW, n+1); ArrayResize(sX, n+1);
         sN[n] = g_accSym[k]; sV[n] = g_accSymNet[k]; sL[n] = g_accSymLot[k]; sD[n] = g_accSymDeals[k]; sW[n] = g_accSymWins[k]; sX[n] = g_accSymLoss[k];
      }
      for(int k = 0; k < ArraySize(g_accMag); k++)
      {
         int n = ArraySize(mN);
         ArrayResize(mN, n+1); ArrayResize(mV, n+1); ArrayResize(mL, n+1); ArrayResize(mD, n+1); ArrayResize(mW, n+1); ArrayResize(mX, n+1);
         mN[n] = g_accMag[k]; mV[n] = g_accMagNet[k]; mL[n] = g_accMagLot[k]; mD[n] = g_accMagDeals[k]; mW[n] = g_accMagWins[k]; mX[n] = g_accMagLoss[k];
      }
   }
   else
   {
      for(int k = 0; k < ArraySize(g_daySymRows); k++)
      {
         if(g_daySymRows[k].date_key != key) continue;
         int n = ArraySize(sN);
         ArrayResize(sN, n+1); ArrayResize(sV, n+1); ArrayResize(sL, n+1); ArrayResize(sD, n+1); ArrayResize(sW, n+1); ArrayResize(sX, n+1);
         sN[n] = g_daySymRows[k].symbol; sV[n] = g_daySymRows[k].net; sL[n] = g_daySymRows[k].lot; sD[n] = g_daySymRows[k].deals; sW[n] = g_daySymRows[k].wins; sX[n] = g_daySymRows[k].losses;
      }
      for(int k = 0; k < ArraySize(g_dayMagRows); k++)
      {
         if(g_dayMagRows[k].date_key != key) continue;
         int n = ArraySize(mN);
         ArrayResize(mN, n+1); ArrayResize(mV, n+1); ArrayResize(mL, n+1); ArrayResize(mD, n+1); ArrayResize(mW, n+1); ArrayResize(mX, n+1);
         mN[n] = g_dayMagRows[k].magic; mV[n] = g_dayMagRows[k].net; mL[n] = g_dayMagRows[k].lot; mD[n] = g_dayMagRows[k].deals; mW[n] = g_dayMagRows[k].wins; mX[n] = g_dayMagRows[k].losses;
      }
   }
   int nSym = ArraySize(sN), nMag = ArraySize(mN);
   int show = MathMax(nSym, nMag);
   for(int k = 0; k < show && k < maxRows; k++)
   {
      int rr = r + k;
      if(k < nSym)
      {
         SetCell(rr, 0, cA, wA, TruncText(sN[k], 14), TextColor, false);
         SetCell(rr, 1, cB, wB, FormatMoney(sV[k]), NetColor(sV[k]), true);
         SetCell(rr, 4, cC, wC, FormatVolume(sL[k]), TextColor, true);
         SetCell(rr, 5, cD, wD, (string)sD[k] + " " + (string)sW[k] + "/" + (string)sX[k], TextColor, true);
      }
      if(k < nMag)
      {
         SetCell(rr, 2, cE, wE, TruncText(GetBotNameByMagic(mN[k]), 16) + " (" + (string)mN[k] + ")", TextColor, false);
         SetCell(rr, 3, cF, wF, FormatMoney(mV[k]), NetColor(mV[k]), true);
         SetCell(rr, 6, cG, wG, FormatVolume(mL[k]), TextColor, true);
         SetCell(rr, 7, cH, wH, (string)mD[k] + " " + (string)mW[k] + "/" + (string)mX[k], TextColor, true);
      }
   }
   if(show > maxRows)
      SetCell(r + maxRows, 0, 0, 400, StringFormat("... còn %d dòng nữa - bấm nút Xuất file để xem đầy đủ", show - maxRows), WarningColor, false);
   SetPageLabel(0, 1);
}

//+------------------------------------------------------------------+
//| VE / CAP NHAT TOAN BO DASHBOARD                                  |
//+------------------------------------------------------------------+
void UpdateDashboard()
{
   if(!EnablePanel) return;
   if(g_dataDirty)
   {
      RecomputeDerived();
      g_dataDirty = false;
   }
   // Thanh tom tat
   datetime now = GetServerTime();
   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   double eq  = AccountInfoDouble(ACCOUNT_EQUITY);
   int di = FindDaily(GetDateKey(now));
   double tNet = (di >= 0 ? g_daily[di].p.net_profit : 0);
   double tDD  = (di >= 0 ? g_daily[di].max_equity_dd_money : 0);
   double tDDp = (di >= 0 ? g_daily[di].max_equity_dd_percent : 0);
   ObjLabel("SUM1", g_px + 10, g_py + 61,
            StringFormat("Số dư: %s   Vốn (Equity): %s   Lãi/lỗ đang chạy: %s   |   Lãi ròng hôm nay: %s   Max Equity DD hôm nay: %s (%s)",
                         FormatMoney(bal), FormatMoney(eq), FormatMoney(eq - bal),
                         FormatMoney(tNet), FormatMoney(tDD), FormatPercent(tDDp)),
            TextColor, CellFontSize, false);
   ObjLabel("SUM2", g_px + 10, g_py + 76,
            "Giờ server: " + TimeToString(now, TIME_DATE|TIME_SECONDS) +
            "   |   Equity DD: đo trực tiếp từ khi chạy, dấu ~ = ước tính lại từ giá lịch sử   |   BalDD: tái tạo từ deal đóng",
            NeutralColor, CellFontSize, false);

   // Danh dau nut trang dang chon
   for(int i = 0; i < 6; i++)
   {
      color bg = (i == (int)g_page || (g_page == PAGE_DAY_DETAIL && i == (int)PAGE_DAILY)) ? HeaderBackgroundColor : GridColor;
      ObjectSetInteger(0, g_prefix + "NAV_" + (string)i, OBJPROP_BGCOLOR, bg);
   }

   ClearAllCells();
   switch(g_page)
   {
      case PAGE_OVERVIEW:   DrawOverviewPage();       break;
      case PAGE_DAILY:      DrawDailyPage();          break;
      case PAGE_MONTHLY:    DrawMonthlyPage();        break;
      case PAGE_YEARLY:     DrawYearlyPage();         break;
      case PAGE_SYMBOL:     DrawSymbolPage();         break;
      case PAGE_MAGIC:      DrawMagicPage();          break;
      case PAGE_DAY_DETAIL: DrawSelectedDayDetails(); break;
   }

   bool paging = (g_page == PAGE_DAILY || g_page == PAGE_MONTHLY || g_page == PAGE_YEARLY ||
                  g_page == PAGE_SYMBOL || g_page == PAGE_MAGIC);
   ShowObj("PG_FIRST", paging); ShowObj("PG_PREV", paging);
   ShowObj("PG_NEXT", paging);  ShowObj("PG_LAST", paging);
   ShowObj("BTN_BACK", g_page == PAGE_DAY_DETAIL);
   ShowObj("BTN_PREVDAY", g_page == PAGE_DAY_DETAIL);
   ShowObj("BTN_NEXTDAY", g_page == PAGE_DAY_DETAIL);

   ObjLabel("STATUS", g_px + 250, g_py + g_ph - 25, TruncText(g_statusText, 110), NeutralColor, CellFontSize, false);
   g_uiDirty = false;
   ChartRedraw();
}

//+------------------------------------------------------------------+
//| XU LY CLICK                                                      |
//+------------------------------------------------------------------+
int PageTotalRows()
{
   if(g_page == PAGE_DAILY)   return(ArraySize(g_daily));
   if(g_page == PAGE_MONTHLY) return(ArraySize(g_monthly));
   if(g_page == PAGE_YEARLY)  return(ArraySize(g_yearly));
   if(g_page == PAGE_SYMBOL)
   {
      int o[]; BuildSymbolOrder(o); return(ArraySize(o));
   }
   if(g_page == PAGE_MAGIC)   return(ArraySize(g_magics));
   return(0);
}

void HandleButtonClick(const string object_name)
{
   if(StringFind(object_name, g_prefix) != 0) return;
   string name = StringSubstr(object_name, StringLen(g_prefix));
   // Bo trang thai "nhan" cua nut
   if(ObjectFind(0, object_name) >= 0)
      ObjectSetInteger(0, object_name, OBJPROP_STATE, false);

   if(name == "NAV_0") { g_page = PAGE_OVERVIEW; g_uiDirty = true; }
   else if(name == "NAV_1") { g_page = PAGE_DAILY;    g_uiDirty = true; }
   else if(name == "NAV_2") { g_page = PAGE_MONTHLY;  g_uiDirty = true; }
   else if(name == "NAV_3") { g_page = PAGE_YEARLY;   g_uiDirty = true; }
   else if(name == "NAV_4") { g_page = PAGE_SYMBOL;   g_uiDirty = true; }
   else if(name == "NAV_5") { g_page = PAGE_MAGIC;    g_uiDirty = true; }
   else if(name == "NAV_6") { ExportCurrentReport();  g_uiDirty = true; }   // Export
   else if(name == "NAV_7")                                                // Refresh
   {
      CheckForNewDeals();
      g_dataDirty = true; g_uiDirty = true;
      g_statusText = "Đã làm mới lúc " + TimeToString(GetServerTime(), TIME_SECONDS);
   }
   else if(name == "PG_FIRST" || name == "PG_PREV" || name == "PG_NEXT" || name == "PG_LAST")
   {
      int total = PageTotalRows();
      int off = g_pageOffset[g_page];
      if(name == "PG_FIRST") off = 0;
      if(name == "PG_PREV")  off -= g_rowsPerPage;
      if(name == "PG_NEXT")  off += g_rowsPerPage;
      if(name == "PG_LAST")  off = ((total - 1) / MathMax(g_rowsPerPage, 1)) * g_rowsPerPage;
      if(off < 0) off = 0;
      if(off >= total) off = MathMax(0, total - g_rowsPerPage);
      g_pageOffset[g_page] = off;
      g_uiDirty = true;
   }
   else if(name == "BTN_BACK") { g_page = PAGE_DAILY; g_uiDirty = true; }
   else if(name == "BTN_PREVDAY" || name == "BTN_NEXTDAY")
   {
      // Chuyen sang ngay lien ke theo thu tu thoi gian
      int order[]; BuildDailyOrderDesc(order);
      int pos = -1;
      for(int i = 0; i < ArraySize(order); i++)
         if(order[i] == g_selectedDay) { pos = i; break; }
      if(pos >= 0)
      {
         // order la GIAM dan: PrevDay = pos+1, NextDay = pos-1
         if(name == "BTN_PREVDAY" && pos + 1 < ArraySize(order)) g_selectedDay = order[pos + 1];
         if(name == "BTN_NEXTDAY" && pos - 1 >= 0)               g_selectedDay = order[pos - 1];
      }
      g_uiDirty = true;
   }
   else if(g_page == PAGE_DAILY && StringFind(name, "CELL_") == 0)
   {
      // Click vao cot Date cua bang Daily -> mo chi tiet ngay
      string parts[];
      if(StringSplit(name, '_', parts) == 3)
      {
         int r = (int)StringToInteger(parts[1]) - 1;
         int c = (int)StringToInteger(parts[2]);
         if(c == 0 && r >= 0 && r < ArraySize(g_rowDayIndex) && g_rowDayIndex[r] >= 0)
         {
            g_selectedDay = g_rowDayIndex[r];
            g_page = PAGE_DAY_DETAIL;
            g_uiDirty = true;
         }
      }
   }
   if(g_uiDirty) UpdateDashboard();
}

//+------------------------------------------------------------------+
//| EVENT: OnInit                                                    |
//+------------------------------------------------------------------+
int OnInit()
{
   // 1) Xac dinh tai khoan & server -> ten file rieng, khong dung dung tai khoan khac
   g_login    = AccountInfoInteger(ACCOUNT_LOGIN);
   g_server   = AccountInfoString(ACCOUNT_SERVER);
   g_currency = AccountInfoString(ACCOUNT_CURRENCY);
   g_fileBase = DataFolderName + "\\AccountDDStatistics_" + (string)g_login + "_" + SanitizeFileName(g_server);

   IndicatorSetString(INDICATOR_SHORTNAME, "Account DD Dashboard");
   if(SubWindowHeight > 0)
      IndicatorSetInteger(INDICATOR_HEIGHT, SubWindowHeight);
   g_subwin = ChartWindowFind();
   if(g_subwin < 0) g_subwin = 1;   // se tu dong tim lai trong OnTimer

   ComputePanelGeometry();
   ApplyChartAppearance();
   for(int i = 0; i < 7; i++) g_pageOffset[i] = 0;

   // 2) Phan tich input
   ParseStringList(FilterSymbols,  g_fltSym);
   ParseStringList(ExcludeSymbols, g_excSym);
   ParseMagicList(FilterMagics,  g_fltMag);
   ParseMagicList(ExcludeMagics, g_excMag);
   ParseMagicBotMap();

   // 3) Doc du lieu Equity DD da luu (phan khong the tai tao tu lich su deal)
   LoadSavedData();

   // 4) Quet toan bo lich su mot lan, xay thong ke + duong Balance
   if(!LoadHistoricalDeals())
      Print("[ADDSTAT] Canh bao: quet lich su chua thanh cong, se thu lai bang quet gia tang.");
   FinalizeDayAccumulator();   // chot ngay cuoi cung trong lich su... (se mo lai khi co deal moi)
   // Luu y: neu hom nay da co deal, bo tich luy vua bi chot -> nap lai tu kho cho ngay hom nay
   ReloadTodayAccumulator();

   // 4c) Uoc tinh Equity DD cho cac ngay qua khu tu gia lich su (danh dau ~)
   RebuildHistoricalEquityDD();

   // 5) Khoi tao ngay hien tai + equity
   g_todayKey = "";
   HandleNewServerDay();
   UpdateLiveEquityStatistics();

   // 6) Giao dien + timer
   if(EnablePanel) CreateDashboard();
   g_dataDirty = true; g_uiDirty = true;
   UpdateDashboard();
   EventSetTimer(1);

   if(DebugMode) ReconcileTotals();
   Print("[ADDSTAT] Khoi tao xong. Du lieu luu tai MQL5\\Files\\", DataFolderName,
         UseCommonFolder ? " (Common)" : "");
   return(INIT_SUCCEEDED);
}

// Nap lai bo tich luy cua NGAY HOM NAY tu kho phan ra (sau khi quet lich su xong),
// de deal moi trong hom nay tiep tuc cong don dung, khong tao dong trung lap.
void ReloadTodayAccumulator()
{
   string tk = GetDateKey(GetServerTime());
   bool found = false;
   for(int i = ArraySize(g_daySymRows) - 1; i >= 0; i--)
   {
      if(g_daySymRows[i].date_key != tk) continue;
      found = true;
      int n = ArraySize(g_accSym);
      ArrayResize(g_accSym, n + 1);      ArrayResize(g_accSymNet, n + 1);
      ArrayResize(g_accSymLot, n + 1);   ArrayResize(g_accSymDeals, n + 1);
      ArrayResize(g_accSymWins, n + 1);  ArrayResize(g_accSymLoss, n + 1);
      g_accSym[n] = g_daySymRows[i].symbol;
      g_accSymNet[n] = g_daySymRows[i].net;
      g_accSymLot[n] = g_daySymRows[i].lot;
      g_accSymDeals[n] = g_daySymRows[i].deals;
      g_accSymWins[n] = g_daySymRows[i].wins;
      g_accSymLoss[n] = g_daySymRows[i].losses;
      // Xoa dong khoi kho (dua nguoc ve bo tich luy)
      for(int k = i; k < ArraySize(g_daySymRows) - 1; k++) g_daySymRows[k] = g_daySymRows[k + 1];
      ArrayResize(g_daySymRows, ArraySize(g_daySymRows) - 1);
   }
   for(int i = ArraySize(g_dayMagRows) - 1; i >= 0; i--)
   {
      if(g_dayMagRows[i].date_key != tk) continue;
      found = true;
      int n = ArraySize(g_accMag);
      ArrayResize(g_accMag, n + 1);      ArrayResize(g_accMagNet, n + 1);
      ArrayResize(g_accMagLot, n + 1);   ArrayResize(g_accMagDeals, n + 1);
      ArrayResize(g_accMagWins, n + 1);  ArrayResize(g_accMagLoss, n + 1);
      g_accMag[n] = g_dayMagRows[i].magic;
      g_accMagNet[n] = g_dayMagRows[i].net;
      g_accMagLot[n] = g_dayMagRows[i].lot;
      g_accMagDeals[n] = g_dayMagRows[i].deals;
      g_accMagWins[n] = g_dayMagRows[i].wins;
      g_accMagLoss[n] = g_dayMagRows[i].losses;
      for(int k = i; k < ArraySize(g_dayMagRows) - 1; k++) g_dayMagRows[k] = g_dayMagRows[k + 1];
      ArrayResize(g_dayMagRows, ArraySize(g_dayMagRows) - 1);
   }
   if(found) g_accDayKey = tk;
}

//+------------------------------------------------------------------+
//| EVENT: OnDeinit                                                  |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   EventKillTimer();
   if(SaveDataToFiles) SaveAllData();
   DeleteDashboardObjects();   // chi xoa object co prefix cua indicator nay
   RestoreChartAppearance();   // tra lai giao dien chart nhu cu
}

//+------------------------------------------------------------------+
//| EVENT: OnCalculate - KHONG lam viec nang o day                   |
//+------------------------------------------------------------------+
int OnCalculate(const int rates_total,
                const int prev_calculated,
                const datetime &time[],
                const double &open[],
                const double &high[],
                const double &low[],
                const double &close[],
                const long &tick_volume[],
                const long &volume[],
                const int &spread[])
{
   return(rates_total);
}

//+------------------------------------------------------------------+
//| EVENT: OnTimer - trai tim cua indicator                          |
//+------------------------------------------------------------------+
void OnTimer()
{
   // Neu vi tri cua so rieng thay doi (them/xoa indicator khac) -> dung lai panel
   int w = ChartWindowFind();
   if(w >= 0 && w != g_subwin)
   {
      DeleteDashboardObjects();
      g_subwin = w;
      ComputePanelGeometry();
      if(EnablePanel) CreateDashboard();
      g_uiDirty = true;
   }

   // Kiem tra sang ngay moi theo gio server (moi giay)
   HandleNewServerDay();

   // Lay mau Equity theo chu ky
   g_secSample++;
   if(g_secSample >= MathMax(EquitySampleSeconds, 1))
   {
      g_secSample = 0;
      UpdateLiveEquityStatistics();
   }

   // Quet deal moi + cap nhat giao dien theo chu ky
   g_secRefresh++;
   if(g_secRefresh >= MathMax(DashboardRefreshSeconds, 1))
   {
      g_secRefresh = 0;
      CheckForNewDeals();
      if(g_uiDirty) UpdateDashboard();
   }

   // Ghi file theo chu ky, chi khi du lieu thay doi
   g_secSave++;
   if(g_secSave >= MathMax(FileSaveIntervalSeconds, 5))
   {
      g_secSave = 0;
      if(g_fileDirty && SaveDataToFiles) SaveAllData();
   }
}

//+------------------------------------------------------------------+
//| EVENT: OnChartEvent - click nut / o bang                         |
//+------------------------------------------------------------------+
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(id == CHARTEVENT_OBJECT_CLICK)
      HandleButtonClick(sparam);

   // Chart doi kich thuoc -> tinh lai hinh hoc, dung lai panel phu kin man hinh
   if(id == CHARTEVENT_CHART_CHANGE && EnablePanel && AutoFitChart)
   {
      int cw = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
      int ch = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS);
      if(cw != g_lastCw || ch != g_lastCh)
      {
         ComputePanelGeometry();
         DeleteDashboardObjects();
         CreateDashboard();
         g_uiDirty = true;
         UpdateDashboard();
      }
   }
}

//+------------------------------------------------------------------+
//| EVENT: OnTradeTransaction                                        |
//| LUU Y: MT5 CHI goi ham nay trong EA, KHONG goi trong indicator.  |
//| Ham duoc viet san de neu ban doi file nay sang EA (Experts) thi  |
//| deal moi duoc bat tuc thi. O che do indicator, deal moi van duoc |
//| phat hien day du boi CheckForNewDeals() trong OnTimer.           |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
{
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD) return;
   if(trans.deal == 0) return;
   if(IsDealAlreadyProcessed(trans.deal)) return;
   if(!HistoryDealSelect(trans.deal)) return;
   AddTicketSorted(trans.deal);
   DealRecord d;
   if(!BuildDealRecord(trans.deal, d)) return;
   if(!LoadAllAvailableHistory && d.time < HistoryFromDate) return;
   ProcessDeal(d);
   g_dataDirty = true; g_uiDirty = true; g_fileDirty = true;
}
//+------------------------------------------------------------------+
