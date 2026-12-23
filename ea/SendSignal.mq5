// ============================================================
// Free Tool By @RichartShore
// Telegram: @RichartShore
// Comment: Telegram @RichartShore - DO NOT MODIFY THIS COMMENT
// ============================================================
// Chức năng:
// 1) Mỗi khi có nến mới hình thành trên Timeframe được chọn
//    -> chụp screenshot chart hiện tại (hoặc chart đang chọn)
//    và gửi vào Telegram, caption gồm giờ server + giá hiện tại.
// 2) Lệnh Telegram:
//    - "chart" / "/chart"       : gửi screenshot chart đang chọn
//    - "/nextchart"             : chuyển sang chart kế tiếp (trong danh sách chart đang mở) và gửi
//    - "/prechart"              : chuyển sang chart trước đó và gửi
//    - "/<SYMBOL><TF>"          : ví dụ /XAUUSDH1, /EURUSDM15
//                                 -> tìm chart đó trong các tab đang mở,
//                                    nếu chưa có thì tự ChartOpen(), rồi gửi
// ============================================================

#include <Files\File.mqh>

//=============================================================
//  INPUT PARAMETERS
//=============================================================
input string           TelegramBotToken = "YOUR_BOT_TOKEN"; // Telegram Bot Token
input string           TelegramChatID   = "YOUR_CHAT_ID";   // Telegram Chat ID
input int              ScreenshotWidth  = 1024;             // Chiều rộng ảnh
input int              ScreenshotHeight = 768;               // Chiều cao ảnh
input int              PollIntervalSeconds = 5;              // Chu kỳ kiểm tra lệnh Telegram (giây)

//=============================================================
//  GLOBAL VARIABLES
//=============================================================
datetime lastBarTime = 0;
long     lastUpdateId = 0;

long     chartList[];
int      currentChartIndex = 0;

string   watchSymbol = "";
ENUM_TIMEFRAMES watchTf = PERIOD_CURRENT;

//=============================================================
//  FORWARD DECLARATIONS
//=============================================================
int    SendTelegramPhoto(string filePath, string caption);
string SaveScreenshot(long cid);
string URLEncode(string text);
bool   IsNewBar();
void   SendScreenshotNow(string reasonTag);
void   SendScreenshotForChart(long cid, string reasonTag);
void   CheckTelegramCommands();
void   BuildChartList();
int    FindChartIndexInList(long cid);
long   FindOrOpenChart(string symbol, ENUM_TIMEFRAMES tf);
bool   ParseSymbolTimeframeCommand(string cmd, string &outSymbol, ENUM_TIMEFRAMES &outTf);
string TimeframeSuffixToString(ENUM_TIMEFRAMES tf);
void   SendChartListMessage();
int    SendTelegramText(string text);
void   SendHelpMessage();
void   SetWatchTarget(long cid);

//=============================================================
//  OnInit
//=============================================================
int OnInit()
{
   if(TelegramBotToken == "YOUR_BOT_TOKEN" || TelegramChatID == "YOUR_CHAT_ID")
   { Print("Lỗi: Vui lòng đặt Token Bot Telegram và ID Chat hợp lệ"); return INIT_PARAMETERS_INCORRECT; }

   BuildChartList();
   currentChartIndex = FindChartIndexInList(ChartID());
   if(currentChartIndex < 0) currentChartIndex = 0;

   if(ArraySize(chartList) > 0)
      SetWatchTarget(chartList[currentChartIndex]);
   else
      lastBarTime = iTime(_Symbol, Period(), 0); // fallback nếu vì lý do gì đó chartList rỗng

   // Đánh dấu các update Telegram cũ đã tồn tại là "đã đọc" để không xử lý lại lệnh cũ
   lastUpdateId = 0;
   CheckTelegramCommands(); // gọi 1 lần để lấy offset mới nhất, bỏ qua lệnh tồn đọng

   EventSetTimer(PollIntervalSeconds > 0 ? PollIntervalSeconds : 5);

   Print("=== Free Tool By @RichartShore ===");
   Print("EA khởi tạo — TF: ", EnumToString(Period()), " | Số chart đang mở: ", ArraySize(chartList));

   return INIT_SUCCEEDED;
}

//=============================================================
//  OnDeinit
//=============================================================
void OnDeinit(const int reason)
{
   EventKillTimer();
}

//=============================================================
//  OnTimer — kiểm tra lệnh từ Telegram
//=============================================================
void OnTimer()
{
   CheckTelegramCommands();
}

//=============================================================
//  OnTick
//=============================================================
void OnTick()
{
   if(IsNewBar())
      SendScreenshotNow("new_bar");
}

//=============================================================
//  BuildChartList — quét toàn bộ chart đang mở trong terminal
//=============================================================
void BuildChartList()
{
   ArrayFree(chartList);
   long cid = ChartFirst();
   while(cid >= 0)
   {
      int sz = ArraySize(chartList);
      ArrayResize(chartList, sz + 1);
      chartList[sz] = cid;
      cid = ChartNext(cid);
   }
}

//=============================================================
//  FindChartIndexInList — tìm vị trí của 1 ChartID trong chartList
//=============================================================
int FindChartIndexInList(long cid)
{
   for(int i = 0; i < ArraySize(chartList); i++)
      if(chartList[i] == cid) return i;
   return -1;
}

//=============================================================
//  TimeframeSuffixToString — đổi ENUM_TIMEFRAMES -> hậu tố text (H1, M15, D1...)
//=============================================================
string TimeframeSuffixToString(ENUM_TIMEFRAMES tf)
{
   string s = EnumToString(tf);       // "PERIOD_H1"
   StringReplace(s, "PERIOD_", "");   // "H1"
   return s;
}

//=============================================================
//  ParseSymbolTimeframeCommand
//  Nhận vào 1 lệnh dạng "XAUUSDH1", "EURUSDM15", "GBPJPYD1"...
//  (đã bỏ dấu "/" trước đó), tách ra Symbol + Timeframe hợp lệ
//  bằng cách so khớp hậu tố với danh sách timeframe chuẩn.
//=============================================================
bool ParseSymbolTimeframeCommand(string cmd, string &outSymbol, ENUM_TIMEFRAMES &outTf)
{
   // Danh sách hậu tố timeframe, ưu tiên hậu tố dài hơn trước (MN1 trước M1, v.v.)
   string suffixes[];
   ENUM_TIMEFRAMES tfs[];
   ArrayResize(suffixes, 21);
   ArrayResize(tfs, 21);

   int idx = 0;
   suffixes[idx]="MN1"; tfs[idx]=PERIOD_MN1; idx++;
   suffixes[idx]="W1";  tfs[idx]=PERIOD_W1;  idx++;
   suffixes[idx]="D1";  tfs[idx]=PERIOD_D1;  idx++;
   suffixes[idx]="H12"; tfs[idx]=PERIOD_H12; idx++;
   suffixes[idx]="H8";  tfs[idx]=PERIOD_H8;  idx++;
   suffixes[idx]="H6";  tfs[idx]=PERIOD_H6;  idx++;
   suffixes[idx]="H4";  tfs[idx]=PERIOD_H4;  idx++;
   suffixes[idx]="H3";  tfs[idx]=PERIOD_H3;  idx++;
   suffixes[idx]="H2";  tfs[idx]=PERIOD_H2;  idx++;
   suffixes[idx]="H1";  tfs[idx]=PERIOD_H1;  idx++;
   suffixes[idx]="M30"; tfs[idx]=PERIOD_M30; idx++;
   suffixes[idx]="M20"; tfs[idx]=PERIOD_M20; idx++;
   suffixes[idx]="M15"; tfs[idx]=PERIOD_M15; idx++;
   suffixes[idx]="M12"; tfs[idx]=PERIOD_M12; idx++;
   suffixes[idx]="M10"; tfs[idx]=PERIOD_M10; idx++;
   suffixes[idx]="M6";  tfs[idx]=PERIOD_M6;  idx++;
   suffixes[idx]="M5";  tfs[idx]=PERIOD_M5;  idx++;
   suffixes[idx]="M4";  tfs[idx]=PERIOD_M4;  idx++;
   suffixes[idx]="M3";  tfs[idx]=PERIOD_M3;  idx++;
   suffixes[idx]="M2";  tfs[idx]=PERIOD_M2;  idx++;
   suffixes[idx]="M1";  tfs[idx]=PERIOD_M1;  idx++;

   string upperCmd = cmd;
   StringToUpper(upperCmd);

   int cmdLen = StringLen(upperCmd);

   for(int i = 0; i < ArraySize(suffixes); i++)
   {
      string suf = suffixes[i];
      int sufLen = StringLen(suf);
      if(cmdLen <= sufLen) continue;

      string tail = StringSubstr(upperCmd, cmdLen - sufLen, sufLen);
      if(tail == suf)
      {
         string symbolPart = StringSubstr(upperCmd, 0, cmdLen - sufLen);
         if(StringLen(symbolPart) >= 3) // symbol hợp lệ tối thiểu vài ký tự
         {
            outSymbol = symbolPart;
            outTf     = tfs[i];
            return true;
         }
      }
   }
   return false;
}

//=============================================================
//  FindOrOpenChart — tìm chart theo symbol+timeframe trong các tab
//  đang mở; nếu không có thì tự ChartOpen() và trả về ID mới.
//=============================================================
long FindOrOpenChart(string symbol, ENUM_TIMEFRAMES tf)
{
   // Kiểm tra symbol có tồn tại trong Market Watch / server không
   if(!SymbolSelect(symbol, true))
   {
      Print("Symbol không hợp lệ hoặc không tồn tại trên broker: ", symbol);
      return -1;
   }

   BuildChartList(); // refresh trước khi tìm

   for(int i = 0; i < ArraySize(chartList); i++)
   {
      long cid = chartList[i];
      if(ChartSymbol(cid) == symbol && ChartPeriod(cid) == tf)
         return cid;
   }

   // Không tìm thấy -> tự mở chart mới
   long newCid = ChartOpen(symbol, tf);
   if(newCid == 0)
   {
      Print("Không thể mở chart mới cho ", symbol, " ", EnumToString(tf), " err:", GetLastError());
      return -1;
   }

   Print("Đã tự mở chart mới: ", symbol, " ", EnumToString(tf), " (ID:", newCid, ")");
   Sleep(800); // chờ chart load dữ liệu/vẽ xong trước khi chụp
   ChartRedraw(newCid);

   BuildChartList(); // cập nhật lại danh sách để chart mới nằm trong chartList
   return newCid;
}

//=============================================================
//  SendScreenshotNow — chụp chart hiện đang chọn (theo currentChartIndex)
//=============================================================
void SendScreenshotNow(string reasonTag)
{
   if(ArraySize(chartList) == 0) BuildChartList();
   if(ArraySize(chartList) == 0) { Print("Không có chart nào để chụp"); return; }

   if(currentChartIndex < 0 || currentChartIndex >= ArraySize(chartList))
      currentChartIndex = 0;

   long targetCid = chartList[currentChartIndex];
   SendScreenshotForChart(targetCid, reasonTag);
}

//=============================================================
//  SendScreenshotForChart — chụp và gửi 1 ChartID cụ thể, kèm caption
//=============================================================
void SendScreenshotForChart(long cid, string reasonTag)
{
   string sym = ChartSymbol(cid);
   ENUM_TIMEFRAMES tf = ChartPeriod(cid);
   double price = SymbolInfoDouble(sym, SYMBOL_BID);

   string caption = StringFormat("Server Time: %s\n%s %s: %s\nChart: %d/%d",
                                 TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS),
                                 sym, TimeframeSuffixToString(tf),
                                 DoubleToString(price, (int)SymbolInfoInteger(sym, SYMBOL_DIGITS)),
                                 ArraySize(chartList) > 0 ? (FindChartIndexInList(cid) + 1) : 1,
                                 ArraySize(chartList));

   string path = SaveScreenshot(cid);
   if(path != "")
   {
      int msgId = SendTelegramPhoto(path, caption);
      Sleep(500);
      FileDelete(path);
      if(msgId > 0)
         Print("Đã gửi screenshot [", reasonTag, "] ", sym, " ", EnumToString(tf));
   }
}

//=============================================================
//  CheckTelegramCommands — poll getUpdates, xử lý các lệnh
//=============================================================
void CheckTelegramCommands()
{
   string url = "https://api.telegram.org/bot" + TelegramBotToken +
                "/getUpdates?offset=" + IntegerToString(lastUpdateId + 1) +
                "&timeout=0";

   char data[], result[];
   string headers = "";
   int res = WebRequest("GET", url, headers, 5000, data, result, headers);
   if(res != 200)
   {
      Print("Lỗi getUpdates HTTP:", res, " err:", GetLastError());
      return;
   }

   string response = CharArrayToString(result);

   // Duyệt qua từng object "update_id":N trong response (JSON đơn giản, không cần thư viện)
   int searchPos = 0;
   while(true)
   {
      int idPos = StringFind(response, "\"update_id\":", searchPos);
      if(idPos == -1) break;

      int idStart = idPos + StringLen("\"update_id\":");
      int idEnd   = StringFind(response, ",", idStart);
      if(idEnd == -1) idEnd = StringFind(response, "}", idStart);
      string idStr = StringSubstr(response, idStart, idEnd - idStart);
      StringTrimLeft(idStr); StringTrimRight(idStr);
      long updateId = StringToInteger(idStr);

      // Xác định vùng nội dung của update này (đến update_id kế tiếp hoặc hết chuỗi)
      int nextIdPos = StringFind(response, "\"update_id\":", idEnd);
      int blockEnd  = (nextIdPos == -1) ? StringLen(response) : nextIdPos;
      string block  = StringSubstr(response, idPos, blockEnd - idPos);

      if(updateId > lastUpdateId)
         lastUpdateId = updateId;

      // Chỉ xử lý tin nhắn từ đúng ChatID để tránh lệnh lạ
      bool chatMatch = (StringFind(block, "\"id\":" + TelegramChatID) != -1);

      int textPos = StringFind(block, "\"text\":\"");
      if(chatMatch && textPos != -1)
      {
         int textStart = textPos + StringLen("\"text\":\"");
         int textEnd   = StringFind(block, "\"", textStart);
         if(textEnd > textStart)
         {
            string msgText = StringSubstr(block, textStart, textEnd - textStart);
            StringTrimLeft(msgText); StringTrimRight(msgText);

            // Loại bỏ "@botusername" nếu có, vd "/XAUUSDH1@ea_algo_bot" -> "/XAUUSDH1"
            int atPos = StringFind(msgText, "@");
            if(atPos != -1)
               msgText = StringSubstr(msgText, 0, atPos);

            string lower = msgText;
            StringToLower(lower);

            if(lower == "chart" || lower == "/chart")
            {
               Print("[Command] Nhận lệnh '", msgText, "' → gửi screenshot chart hiện tại");
               SendScreenshotNow("command");
            }
            else if(lower == "/nextchart" || lower == "nextchart")
            {
               BuildChartList();
               if(ArraySize(chartList) > 0)
               {
                  currentChartIndex = (currentChartIndex + 1) % ArraySize(chartList);
                  SetWatchTarget(chartList[currentChartIndex]);
                  Print("[Command] /nextchart → index: ", currentChartIndex);
                  SendScreenshotNow("nextchart");
               }
               else
                  Print("Không tìm thấy chart nào để chuyển");
            }
            else if(lower == "/prechart" || lower == "prechart" || lower == "/prevchart")
            {
               BuildChartList();
               if(ArraySize(chartList) > 0)
               {
                  currentChartIndex--;
                  if(currentChartIndex < 0) currentChartIndex = ArraySize(chartList) - 1;
                  SetWatchTarget(chartList[currentChartIndex]);
                  Print("[Command] /prechart → index: ", currentChartIndex);
                  SendScreenshotNow("prechart");
               }
               else
                  Print("Không tìm thấy chart nào để chuyển");
            }
            else if(lower == "/listchart" || lower == "listchart" || lower == "/list")
            {
               Print("[Command] /listchart → gửi danh sách chart đang mở");
               SendChartListMessage();
            }
            else if(lower == "/help" || lower == "help" || lower == "/start")
            {
               Print("[Command] /help → gửi hướng dẫn lệnh");
               SendHelpMessage();
            }
            else if(StringLen(msgText) > 1 && StringGetCharacter(msgText, 0) == '/')
            {
               // Thử parse dạng "/XAUUSDH1", "/EURUSDM15"...
               string cmdBody = StringSubstr(msgText, 1); // bỏ dấu "/"
               string outSymbol; ENUM_TIMEFRAMES outTf;
               if(ParseSymbolTimeframeCommand(cmdBody, outSymbol, outTf))
               {
                  Print("[Command] '", msgText, "' → tìm/mở chart ", outSymbol, " ", EnumToString(outTf));
                  long cid = FindOrOpenChart(outSymbol, outTf);
                  if(cid > 0)
                  {
                     int foundIdx = FindChartIndexInList(cid);
                     if(foundIdx >= 0) currentChartIndex = foundIdx;
                     SetWatchTarget(cid);
                     SendScreenshotForChart(cid, "symbol_command");
                  }
               }
               else
               {
                  Print("[Command] Không nhận diện được lệnh: ", msgText);
               }
            }
         }
      }

      searchPos = blockEnd;
   }
}

//=============================================================
//  IsNewBar — kiểm tra nến mới trên chart ĐANG ĐƯỢC CHỌN (watchSymbol/watchTf),
//  không phải chart mà EA được gắn lên
//=============================================================
bool IsNewBar()
{
   if(watchSymbol == "") return false; // chưa xác định chart theo dõi

   datetime currentBarTime = iTime(watchSymbol, watchTf, 0);
   if(currentBarTime == 0) return false; // dữ liệu chưa sẵn sàng

   if(currentBarTime != lastBarTime)
   {
      lastBarTime = currentBarTime;
      return true;
   }
   return false;
}

//=============================================================
//  SetWatchTarget — cập nhật symbol/timeframe đang được theo dõi
//  để check đóng nến, đồng bộ theo chart đang được chọn (currentChartIndex)
//=============================================================
void SetWatchTarget(long cid)
{
   watchSymbol = ChartSymbol(cid);
   watchTf     = ChartPeriod(cid);
   lastBarTime = iTime(watchSymbol, watchTf, 0); // reset để không gửi ngay lập tức khi vừa đổi chart
   Print("[Watch] Theo dõi đóng nến: ", watchSymbol, " ", EnumToString(watchTf));
}

//=============================================================
//  SaveScreenshot — chụp 1 ChartID cụ thể
//=============================================================
string SaveScreenshot(long cid)
{
   string sym = ChartSymbol(cid);
   string raw  = "Chart_" + sym + "_" + IntegerToString((int)TimeCurrent()) + ".png";
   string name = "";
   for(int i = 0; i < StringLen(raw); i++)
   {
      ushort ch = StringGetCharacter(raw, i);
      if((ch>='A'&&ch<='Z')||(ch>='a'&&ch<='z')||(ch>='0'&&ch<='9')||ch=='_'||ch=='.')
         name += CharToString((uchar)ch);
      else name += "_";
   }

   ChartSetInteger(cid, CHART_BRING_TO_TOP, true);
   ChartRedraw(cid);
   Sleep(300);

   if(ChartScreenShot(cid, name, ScreenshotWidth, ScreenshotHeight))
   {
      Sleep(200);
      if(FileIsExist(name))
      {
         int fh = FileOpen(name, FILE_READ | FILE_BIN);
         if(fh != INVALID_HANDLE)
         {
            uint sz = (uint)FileSize(fh); FileClose(fh);
            if(sz > 1000) { Print("Screenshot OK:", name, " (", sz, "B)"); return name; }
            FileDelete(name);
         }
      }
   }

   Print("Screenshot thất bại");
   return "";
}

//=============================================================
//  SendChartListMessage — liệt kê tất cả chart đang mở, đánh dấu
//  chart hiện đang được chọn để gửi (currentChartIndex)
//=============================================================
void SendChartListMessage()
{
   BuildChartList();

   if(ArraySize(chartList) == 0)
   {
      SendTelegramText("Không có chart nào đang mở.");
      return;
   }

   if(currentChartIndex < 0 || currentChartIndex >= ArraySize(chartList))
      currentChartIndex = 0;

   string msg = "Danh sách chart đang mở:\n";
   for(int i = 0; i < ArraySize(chartList); i++)
   {
      long cid = chartList[i];
      string sym = ChartSymbol(cid);
      ENUM_TIMEFRAMES tf = ChartPeriod(cid);
      string marker = (i == currentChartIndex) ? "-> " : "    ";
      msg += StringFormat("%s/%s%s\n", marker, sym, TimeframeSuffixToString(tf));
   }
   msg += "\nDùng /nextchart, /prechart hoặc /<SYMBOL><TF> (vd: /XAUUSDH1) để chuyển.";

   SendTelegramText(msg);
}

//=============================================================
//  SendTelegramText — gửi tin nhắn text thuần (không kèm ảnh)
//=============================================================
int SendTelegramText(string text)
{
   string encoded = URLEncode(text);
   string url = "https://api.telegram.org/bot" + TelegramBotToken +
                "/sendMessage?chat_id=" + TelegramChatID +
                "&text=" + encoded;

   char data[], result[];
   string headers = "";
   int res = WebRequest("GET", url, headers, 5000, data, result, headers);
   if(res != 200)
   {
      Print("Lỗi sendMessage HTTP:", res, " err:", GetLastError());
      return 0;
   }

   string response = CharArrayToString(result);
   int pos = StringFind(response, "\"message_id\":");
   if(pos != -1)
   {
      pos += StringLen("\"message_id\":");
      int end = StringFind(response, ",", pos);
      if(end == -1) end = StringFind(response, "}", pos);
      if(end > pos)
      {
         string ids = StringSubstr(response, pos, end - pos);
         StringTrimLeft(ids); StringTrimRight(ids);
         return (int)StringToInteger(ids);
      }
   }
   return 0;
}

//=============================================================
//  URLEncode — encode text (kể cả UTF-8 tiếng Việt) để nhét vào query string
//=============================================================
string URLEncode(string text)
{
   string result = "";
   int len = StringLen(text);

   for(int i = 0; i < len; i++)
   {
      ushort ch = StringGetCharacter(text, i);

      if((ch>='A'&&ch<='Z')||(ch>='a'&&ch<='z')||(ch>='0'&&ch<='9')||ch=='-'||ch=='_'||ch=='.'||ch=='~')
      {
         result += CharToString((uchar)ch);
      }
      else if(ch == '\n')
      {
         result += "%0A";
      }
      else if(ch < 0x80)
      {
         result += StringFormat("%%%02X", ch);
      }
      else if(ch < 0x800)
      {
         // UTF-8 2 byte
         uchar b1 = (uchar)(0xC0 | (ch >> 6));
         uchar b2 = (uchar)(0x80 | (ch & 0x3F));
         result += StringFormat("%%%02X%%%02X", b1, b2);
      }
      else
      {
         // UTF-8 3 byte (đủ cho toàn bộ ký tự tiếng Việt có dấu + emoji cơ bản trong BMP)
         uchar b1 = (uchar)(0xE0 | (ch >> 12));
         uchar b2 = (uchar)(0x80 | ((ch >> 6) & 0x3F));
         uchar b3 = (uchar)(0x80 | (ch & 0x3F));
         result += StringFormat("%%%02X%%%02X%%%02X", b1, b2, b3);
      }
   }
   return result;
}

//=============================================================
//  SendHelpMessage — hướng dẫn các lệnh Telegram hỗ trợ
//=============================================================
void SendHelpMessage()
{
   string msg = "Các lệnh hỗ trợ:\n\n"
              + "/chart - gửi screenshot chart đang chọn\n"
              + "/nextchart - chuyển sang chart kế tiếp\n"
              + "/prechart - chuyển về chart trước đó\n"
              + "/listchart - xem danh sách chart đang mở\n"
              + "/<SYMBOL><TF> - vd /XAUUSDH1, /EURUSDM15\n"
              + "   -> gửi chart đó, tự mở nếu chưa có sẵn\n"
              + "/help - xem lại danh sách lệnh này";

   SendTelegramText(msg);
}

//=============================================================
//  SendTelegramPhoto
//=============================================================
int SendTelegramPhoto(string filePath, string caption)
{
   string fileName = filePath;
   for(int i = StringLen(filePath) - 1; i >= 0; i--)
      if(StringGetCharacter(filePath, i) == '\\')
      { fileName = StringSubstr(filePath, i + 1); break; }

   if(!FileIsExist(fileName)) { Print("File không tồn tại:", fileName); return 0; }

   int fh = FileOpen(fileName, FILE_READ | FILE_BIN);
   if(fh == INVALID_HANDLE) { Print("Lỗi mở file err:", GetLastError()); return 0; }

   uint fileSize = (uint)FileSize(fh);
   if(fileSize > 50 * 1024 * 1024) { FileClose(fh); Print("File quá lớn"); return 0; }

   char fileData[];
   ArrayResize(fileData, fileSize);
   FileReadArray(fh, fileData, 0, fileSize);
   FileClose(fh);

   string boundary = StringFormat("----FormBoundary%d", (int)GetTickCount());
   string headers  = "Content-Type: multipart/form-data; boundary=" + boundary + "\r\n";

   string formData = "--" + boundary + "\r\n"
                   + "Content-Disposition: form-data; name=\"chat_id\"\r\n\r\n"
                   + TelegramChatID + "\r\n";
   if(caption != "")
      formData += "--" + boundary + "\r\n"
               + "Content-Disposition: form-data; name=\"caption\"\r\n\r\n"
               + caption + "\r\n";
   formData += "--" + boundary + "\r\n"
             + "Content-Disposition: form-data; name=\"photo\"; filename=\"" + fileName + "\"\r\n"
             + "Content-Type: image/png\r\n\r\n";
   string formEnd = "\r\n--" + boundary + "--\r\n";

   char fs[], fe[];
   StringToCharArray(formData, fs); ArrayResize(fs, ArraySize(fs) - 1);
   StringToCharArray(formEnd,  fe); ArrayResize(fe, ArraySize(fe) - 1);

   char postData[];
   uint total = ArraySize(fs) + fileSize + ArraySize(fe);
   ArrayResize(postData, total);
   ArrayCopy(postData, fs, 0, 0, ArraySize(fs));
   ArrayCopy(postData, fileData, ArraySize(fs), 0, fileSize);
   ArrayCopy(postData, fe, ArraySize(fs) + fileSize, 0, ArraySize(fe));

   char result[]; string rh;
   int res = WebRequest("POST",
                        "https://api.telegram.org/bot" + TelegramBotToken + "/sendPhoto",
                        headers, 30000, postData, result, rh);
   if(res != 200) { Print("Lỗi upload ảnh:", CharArrayToString(result)); return 0; }

   string response = CharArrayToString(result);
   int pos = StringFind(response, "\"message_id\":");
   if(pos != -1)
   {
      pos += StringLen("\"message_id\":");
      int end = StringFind(response, ",", pos);
      if(end == -1) end = StringFind(response, "}", pos);
      if(end > pos)
      {
         string ids = StringSubstr(response, pos, end - pos);
         StringTrimLeft(ids); StringTrimRight(ids);
         int id = (int)StringToInteger(ids);
         if(id > 0) { Print("Ảnh OK message_id:", id); return id; }
      }
   }
   Print("Lỗi trích xuất message_id ảnh");
   return 0;
}

// ============================================================