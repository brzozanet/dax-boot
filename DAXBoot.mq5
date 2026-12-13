#property copyright "DAX Boot"
#property version   "1.01"
#property description "DAX Boot - automatyczne wybicie strefy z pieciu zamknietych swiec M1."
#property description "Czas sesji: Warszawa. Jeden trade na symbol, dzien i wybrany Magic Number."

#include <Trade\Trade.mqh>

#import "shell32.dll"
int ShellExecuteW(int window, string operation, string file, string parameters,
                  string directory, int showCommand);
#import

enum ERiskMode
{
   RISK_BALANCE_PERCENT = 0,
   RISK_FIXED_AMOUNT = 1
};

enum EBreakEvenMode
{
   BREAK_EVEN_OFF = 0,
   BREAK_EVEN_50 = 50,
   BREAK_EVEN_75 = 75
};

input group "=== Sesja i sygnal ==="
input int            inpSessionHour      = 9;                    // Godzina startu sesji w czasie Warszawy
input int            inpSessionMinute    = 0;                    // Minuta startu sesji w czasie Warszawy
input bool           inpAllowBuy         = true;                 // Aktywuj BUY
input bool           inpAllowSell        = true;                 // Aktywuj SELL
input bool           inpShowZone         = true;                 // Pokazuj strefe na wykresie

input group "=== Ryzyko i wolumen ==="
input ERiskMode      inpRiskMode         = RISK_BALANCE_PERCENT; // Tryb ryzyka
input double         inpRiskPercent      = 1.0;                  // Ryzyko od salda konta (%)
input double         inpRiskAmount       = 100.0;                // Ryzyko jako kwota w walucie konta

input group "=== SL / TP i realizacja ==="
input bool           inpUseBrokerSlTp    = true;                 // Ustaw brokerowe SL i TP
input ulong          inpDeviationPoints  = 20;                   // Maksymalna odchyłka ceny (punkty brokera)
input double         inpSpreadLimit      = 1.0;                  // Maksymalny spread
input bool           inpCheckSpread      = true;                 // Blokuj wejscie przy zbyt duzym spreadzie
input EBreakEvenMode inpBreakEvenMode    = BREAK_EVEN_OFF;       // Break-Even po przejsciu drogi do TP
input ulong          inpMagicNumber      = 90500;                // Magic Number

const int    ZONE_BAR_COUNT = 5;
const int    SECONDS_PER_DAY = 86400;
const double EPSILON = 0.00000001;

CTrade   g_trade;
datetime g_sessionWarsawTime = 0;
datetime g_sessionBrokerTime = 0;
datetime g_lastDiagnosticTime = 0;
datetime g_lastOrderAttemptTime = 0;
string   g_sessionDateKey = "";
string   g_globalStateKey = "";
string   g_objectPrefix = "";
string   g_settingsPrefix = "";
double   g_zoneHigh = 0.0;
double   g_zoneLow = 0.0;
int      g_sessionHour = 9;
int      g_sessionMinute = 0;
double   g_riskPercent = 1.0;
double   g_riskAmount = 100.0;
double   g_spreadLimit = 1.0;
double   g_lastTradeLots = 0.0;
bool     g_dayEligible = false;
bool     g_zoneReady = false;
bool     g_sessionTraded = false;
bool     g_sessionExpired = false;
bool     g_automationEnabled = false;
bool     g_allowBuy = true;
bool     g_allowSell = true;
bool     g_showZone = true;
bool     g_useBrokerSlTp = true;
bool     g_checkSpread = true;
bool     g_panelCollapsed = false;
string   g_runtimeStatus = "";
string   g_lastTradeDirection = "";
int      g_breakoutDirection = 0;
ERiskMode      g_riskMode = RISK_BALANCE_PERCENT;
EBreakEvenMode g_breakEvenMode = BREAK_EVEN_OFF;

bool IsWarsawDaylightSaving(datetime utcTime)
{
   MqlDateTime utcDate;
   TimeToStruct(utcTime, utcDate);

   MqlDateTime transitionDate;
   ZeroMemory(transitionDate);
   transitionDate.year = utcDate.year;
   transitionDate.mon = 3;
   transitionDate.day = 31;
   transitionDate.hour = 1;
   datetime marchTransition = StructToTime(transitionDate);
   MqlDateTime marchStruct;
   TimeToStruct(marchTransition, marchStruct);
   marchTransition -= marchStruct.day_of_week * SECONDS_PER_DAY;

   ZeroMemory(transitionDate);
   transitionDate.year = utcDate.year;
   transitionDate.mon = 10;
   transitionDate.day = 31;
   transitionDate.hour = 1;
   datetime octoberTransition = StructToTime(transitionDate);
   MqlDateTime octoberStruct;
   TimeToStruct(octoberTransition, octoberStruct);
   octoberTransition -= octoberStruct.day_of_week * SECONDS_PER_DAY;

   return utcTime >= marchTransition && utcTime < octoberTransition;
}

datetime GetWarsawTime()
{
   datetime utcTime = TimeGMT();
   int offset = IsWarsawDaylightSaving(utcTime) ? 7200 : 3600;
   return utcTime + offset;
}

datetime BuildSessionWarsawTime(datetime warsawNow)
{
   MqlDateTime date;
   TimeToStruct(warsawNow, date);
   date.hour = g_sessionHour;
   date.min = g_sessionMinute;
   date.sec = 0;
   return StructToTime(date);
}

datetime ConvertWarsawWallTimeToBroker(datetime warsawWallTime)
{
   datetime guessedUtc = warsawWallTime - 3600;
   if(IsWarsawDaylightSaving(guessedUtc))
      guessedUtc = warsawWallTime - 7200;

   long brokerOffset = (long)(TimeCurrent() - TimeGMT());
   return (datetime)((long)guessedUtc + brokerOffset);
}

string GetDateKey(datetime warsawTime)
{
   return TimeToString(warsawTime, TIME_DATE);
}

string NormalizeGlobalKeyPart(const string value)
{
   string normalized = value;
   StringReplace(normalized, ".", "_");
   StringReplace(normalized, "-", "_");
   StringReplace(normalized, " ", "_");
   return normalized;
}

string BuildSettingsKey(const string suffix)
{
   return g_settingsPrefix + suffix;
}

long GetStringHash(const string value)
{
   long hash = 5381;
   int length = StringLen(value);
   for(int index = 0; index < length; ++index)
      hash = ((hash << 5) + hash) ^ (long)StringGetCharacter(value, index);
   hash %= 1000000000;
   return hash < 0 ? -hash : hash;
}

void SetSavedSetting(const string suffix, const double value)
{
   GlobalVariableSet(BuildSettingsKey(suffix), value);
}

double GetSavedSetting(const string suffix, const double fallback)
{
   string key = BuildSettingsKey(suffix);
   return GlobalVariableCheck(key) ? GlobalVariableGet(key) : fallback;
}

bool HasValidPanelSettings()
{
   return g_sessionHour >= 0 && g_sessionHour <= 23 &&
          g_sessionMinute >= 0 && g_sessionMinute <= 59 &&
          g_riskPercent > 0.0 &&
          g_riskAmount > 0.0 &&
          g_spreadLimit > 0.0;
}

void LoadFactorySettings()
{
   g_sessionHour = inpSessionHour;
   g_sessionMinute = inpSessionMinute;
   g_allowBuy = inpAllowBuy;
   g_allowSell = inpAllowSell;
   g_showZone = inpShowZone;
   g_riskMode = inpRiskMode;
   g_riskPercent = inpRiskPercent;
   g_riskAmount = inpRiskAmount;
   g_useBrokerSlTp = inpUseBrokerSlTp;
   g_spreadLimit = inpSpreadLimit;
   g_checkSpread = inpCheckSpread;
   g_breakEvenMode = inpBreakEvenMode;
}

bool LoadSavedSettings()
{
   if(!GlobalVariableCheck(BuildSettingsKey("_SAVED")))
      return false;

   g_sessionHour = (int)GetSavedSetting("_HOUR", g_sessionHour);
   g_sessionMinute = (int)GetSavedSetting("_MINUTE", g_sessionMinute);
   g_showZone = (bool)(int)GetSavedSetting("_ZONE", g_showZone ? 1.0 : 0.0);
   g_riskMode = (ERiskMode)(int)GetSavedSetting("_RISK_MODE", (int)g_riskMode);
   g_riskPercent = GetSavedSetting("_RISK_PERCENT", g_riskPercent);
   g_riskAmount = GetSavedSetting("_RISK_AMOUNT", g_riskAmount);
   g_useBrokerSlTp = (bool)(int)GetSavedSetting("_SLTP", g_useBrokerSlTp ? 1.0 : 0.0);
   g_spreadLimit = GetSavedSetting("_SPREAD", g_spreadLimit);
   g_checkSpread = (bool)(int)GetSavedSetting("_SPREAD_ON", g_checkSpread ? 1.0 : 0.0);
   g_breakEvenMode = (EBreakEvenMode)(int)GetSavedSetting("_BE", (int)g_breakEvenMode);

   if(g_riskMode != RISK_BALANCE_PERCENT && g_riskMode != RISK_FIXED_AMOUNT)
      g_riskMode = RISK_BALANCE_PERCENT;
   if(g_breakEvenMode != BREAK_EVEN_OFF &&
      g_breakEvenMode != BREAK_EVEN_50 &&
      g_breakEvenMode != BREAK_EVEN_75)
      g_breakEvenMode = BREAK_EVEN_OFF;

   if(HasValidPanelSettings())
      return true;

   LoadFactorySettings();
   Print("DAX Boot: zapisane ustawienia sa nieprawidlowe; uzyto wartosci startowych.");
   return false;
}

bool SaveCurrentSettings()
{
   if(!HasValidPanelSettings())
   {
      Print("DAX Boot: nie mozna zapisac nieprawidlowych ustawien panelu.");
      return false;
   }

   SetSavedSetting("_SAVED", 1.0);
   SetSavedSetting("_HOUR", g_sessionHour);
   SetSavedSetting("_MINUTE", g_sessionMinute);
   SetSavedSetting("_ZONE", g_showZone ? 1.0 : 0.0);
   SetSavedSetting("_RISK_MODE", (int)g_riskMode);
   SetSavedSetting("_RISK_PERCENT", g_riskPercent);
   SetSavedSetting("_RISK_AMOUNT", g_riskAmount);
   SetSavedSetting("_SLTP", g_useBrokerSlTp ? 1.0 : 0.0);
   SetSavedSetting("_SPREAD", g_spreadLimit);
   SetSavedSetting("_SPREAD_ON", g_checkSpread ? 1.0 : 0.0);
   SetSavedSetting("_BE", (int)g_breakEvenMode);
   GlobalVariablesFlush();
   Print("DAX Boot: zapisano ustawienia dla konta, symbolu i Magic Number.");
   return true;
}

void DeleteSavedSettings()
{
   string suffixes[] = {
      "_SAVED", "_HOUR", "_MINUTE", "_ZONE",
      "_BUY", "_SELL",
      "_RISK_MODE", "_RISK_PERCENT", "_RISK_AMOUNT", "_SLTP",
      "_SPREAD", "_SPREAD_ON", "_BE"
   };
   for(int index = 0; index < ArraySize(suffixes); ++index)
      GlobalVariableDel(BuildSettingsKey(suffixes[index]));
   GlobalVariablesFlush();
}

string BuildGlobalStateKey(const string dateKey)
{
   string key = StringFormat("DAX_BOOT_%I64d_%s_%02d%02d_%s",
                             (long)inpMagicNumber,
                             NormalizeGlobalKeyPart(dateKey),
                             g_sessionHour,
                             g_sessionMinute,
                             NormalizeGlobalKeyPart(_Symbol));
   if(StringLen(key) > 60)
      key = StringSubstr(key, 0, 60);
   return key;
}

bool IsTradingDay(datetime warsawTime)
{
   MqlDateTime date;
   TimeToStruct(warsawTime, date);
   return date.day_of_week >= 1 && date.day_of_week <= 5;
}

bool HasOwnPosition()
{
   for(int index = PositionsTotal() - 1; index >= 0; --index)
   {
      string symbol = PositionGetSymbol(index);
      if(symbol != _Symbol)
         continue;

      if((ulong)PositionGetInteger(POSITION_MAGIC) == inpMagicNumber)
         return true;
   }
   return false;
}

bool LoadOwnPositionDetails()
{
   for(int index = PositionsTotal() - 1; index >= 0; --index)
   {
      string symbol = PositionGetSymbol(index);
      if(symbol != _Symbol)
         continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != inpMagicNumber)
         continue;

      ENUM_POSITION_TYPE positionType =
         (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      g_lastTradeDirection = positionType == POSITION_TYPE_BUY ? "BUY" : "SELL";
      g_lastTradeLots = PositionGetDouble(POSITION_VOLUME);
      return true;
   }
   return false;
}

void InitializeTradingDay()
{
   datetime warsawNow = GetWarsawTime();
   string dateKey = GetDateKey(warsawNow);
   if(dateKey == g_sessionDateKey)
      return;

   g_sessionDateKey = dateKey;
   g_globalStateKey = BuildGlobalStateKey(dateKey);
   g_sessionWarsawTime = BuildSessionWarsawTime(warsawNow);
   g_sessionBrokerTime = ConvertWarsawWallTimeToBroker(g_sessionWarsawTime);
   g_zoneHigh = 0.0;
   g_zoneLow = 0.0;
   g_runtimeStatus = "";
   g_lastTradeDirection = "";
   g_lastTradeLots = 0.0;
   g_zoneReady = false;
   g_sessionExpired = false;
   g_breakoutDirection = 0;
   double savedState = GlobalVariableCheck(g_globalStateKey)
                       ? GlobalVariableGet(g_globalStateKey)
                       : 0.0;
   g_sessionTraded = HasOwnPosition() || savedState == 1.0;
   g_sessionExpired = savedState == 2.0 || savedState == 3.0;
   if(g_sessionExpired)
   {
      bool expiredBuy = savedState == 2.0;
      g_runtimeStatus = expiredBuy
                        ? "SESJA WYGASLA: WYBICIE BUY WYLACZONE"
                        : "SESJA WYGASLA: WYBICIE SELL WYLACZONE";
   }
   else if(savedState == 4.0 || savedState == 5.0)
      g_breakoutDirection = savedState == 4.0 ? 1 : -1;
   else if(g_sessionTraded)
      LoadOwnPositionDetails();
   g_dayEligible = g_automationEnabled &&
                  (g_allowBuy || g_allowSell) &&
                  IsTradingDay(warsawNow) &&
                  !g_sessionTraded &&
                  !g_sessionExpired &&
                  warsawNow < g_sessionWarsawTime;

   if(!g_automationEnabled ||
      !IsTradingDay(warsawNow) ||
      (!g_allowBuy && !g_allowSell))
      return;

   if(warsawNow >= g_sessionWarsawTime)
   {
      PrintFormat("DAX Boot: sesja %s zostala pomieta, bo automat nie byl aktywny przed godzina %02d:%02d czasu Warszawy.",
                  dateKey, g_sessionHour, g_sessionMinute);
      return;
   }

   PrintFormat("DAX Boot: aktywna sesja %s, start %02d:%02d czasu Warszawy.",
               dateKey, g_sessionHour, g_sessionMinute);
}

bool BuildZone()
{
   datetime zoneStart = g_sessionBrokerTime - ZONE_BAR_COUNT * 60;
   datetime zoneEnd = g_sessionBrokerTime - 1;
   MqlRates rates[];
   ArraySetAsSeries(rates, true);

   ResetLastError();
   int copied = CopyRates(_Symbol, PERIOD_M1, zoneStart, zoneEnd, rates);
   if(copied != ZONE_BAR_COUNT)
   {
      int error = GetLastError();
      if(copied <= 0)
         PrintFormat("DAX Boot: historia M1 nie jest gotowa. CopyRates=%d, kod=%d.", copied, error);
      else
         PrintFormat("DAX Boot: niepeln komplet swiec M1 przed sesja. Otrzymano %d z %d.", copied, ZONE_BAR_COUNT);
      return false;
   }

   if(ArraySize(rates) < ZONE_BAR_COUNT)
      return false;

   g_zoneHigh = rates[0].high;
   g_zoneLow = rates[0].low;
   for(int index = 1; index < ZONE_BAR_COUNT; ++index)
   {
      g_zoneHigh = MathMax(g_zoneHigh, rates[index].high);
      g_zoneLow = MathMin(g_zoneLow, rates[index].low);
   }

   if(g_zoneHigh <= g_zoneLow)
   {
      Print("DAX Boot: nieprawidlowa wysokosc strefy.");
      return false;
   }

   g_zoneReady = true;
   PrintFormat("DAX Boot: strefa gotowa. Dol=%s, gora=%s, wysokosc=%s.",
               DoubleToString(g_zoneLow, _Digits),
               DoubleToString(g_zoneHigh, _Digits),
               DoubleToString(g_zoneHigh - g_zoneLow, _Digits));
   DrawZone(zoneStart, zoneEnd);
   return true;
}

void DrawZone(datetime zoneStart, datetime zoneEnd)
{
   if(!g_showZone)
      return;

   string rectangleName = g_objectPrefix + "ZONE";
   ObjectDelete(0, rectangleName);
   if(!ObjectCreate(0, rectangleName, OBJ_RECTANGLE, 0, zoneStart, g_zoneLow, zoneEnd + 1, g_zoneHigh))
   {
      int error = GetLastError();
      PrintFormat("DAX Boot: nie udalo sie utworzyc prostokata strefy, kod=%d.", error);
      return;
   }

   ObjectSetInteger(0, rectangleName, OBJPROP_COLOR, clrGold);
   ObjectSetInteger(0, rectangleName, OBJPROP_FILL, true);
   ObjectSetInteger(0, rectangleName, OBJPROP_BACK, true);
   ObjectSetInteger(0, rectangleName, OBJPROP_SELECTABLE, false);
   ChartRedraw(0);
}

string GetPanelObjectName(const string suffix)
{
   return g_objectPrefix + "PANEL_" + suffix;
}

bool SetPanelObjectProperties(const string name)
{
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, name, OBJPROP_ZORDER, 20);
   return true;
}

bool CreatePanelRectangle(const string suffix, int x, int y, int width, int height)
{
   string name = GetPanelObjectName(suffix);
   ObjectDelete(0, name);
   ResetLastError();
   if(!ObjectCreate(0, name, OBJ_RECTANGLE_LABEL, 0, 0, 0))
   {
      PrintFormat("DAX Boot: nie mozna utworzyc elementu panelu %s, kod=%d.",
                  suffix, GetLastError());
      return false;
   }

   SetPanelObjectProperties(name);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_XSIZE, width);
   ObjectSetInteger(0, name, OBJPROP_YSIZE, height);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clrDimGray);
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR, C'25,25,25');
   ObjectSetInteger(0, name, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, 1);
   return true;
}

bool CreatePanelLabel(const string suffix, const string text, int x, int y,
                      color textColor = clrSilver, int fontSize = 9)
{
   string name = GetPanelObjectName(suffix);
   ObjectDelete(0, name);
   ResetLastError();
   if(!ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0))
   {
      PrintFormat("DAX Boot: nie mozna utworzyc etykiety panelu %s, kod=%d.",
                  suffix, GetLastError());
      return false;
   }

   SetPanelObjectProperties(name);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_COLOR, textColor);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, fontSize);
   ObjectSetString(0, name, OBJPROP_FONT, "Segoe UI");
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   return true;
}

bool CreatePanelButton(const string suffix, const string text, int x, int y,
                       int width, int height)
{
   string name = GetPanelObjectName(suffix);
   ObjectDelete(0, name);
   ResetLastError();
   if(!ObjectCreate(0, name, OBJ_BUTTON, 0, 0, 0))
   {
      PrintFormat("DAX Boot: nie mozna utworzyc przycisku panelu %s, kod=%d.",
                  suffix, GetLastError());
      return false;
   }

   SetPanelObjectProperties(name);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_XSIZE, width);
   ObjectSetInteger(0, name, OBJPROP_YSIZE, height);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clrWhite);
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR, clrDimGray);
   ObjectSetInteger(0, name, OBJPROP_BORDER_COLOR, clrGray);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 9);
   ObjectSetString(0, name, OBJPROP_FONT, "Segoe UI Semibold");
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_STATE, false);
   return true;
}

bool CreatePanelEdit(const string suffix, const string text, int x, int y,
                     int width, int height)
{
   string name = GetPanelObjectName(suffix);
   ObjectDelete(0, name);
   ResetLastError();
   if(!ObjectCreate(0, name, OBJ_EDIT, 0, 0, 0))
   {
      PrintFormat("DAX Boot: nie mozna utworzyc pola panelu %s, kod=%d.",
                  suffix, GetLastError());
      return false;
   }

   SetPanelObjectProperties(name);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_XSIZE, width);
   ObjectSetInteger(0, name, OBJPROP_YSIZE, height);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clrBlack);
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR, clrWhite);
   ObjectSetInteger(0, name, OBJPROP_BORDER_COLOR, clrGray);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 9);
   ObjectSetInteger(0, name, OBJPROP_READONLY, false);
   ObjectSetString(0, name, OBJPROP_FONT, "Segoe UI");
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   return true;
}

void SetPanelButtonState(const string suffix, const string text, bool enabled,
                         color enabledColor = C'34,139,34')
{
   string name = GetPanelObjectName(suffix);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR, enabled ? enabledColor : C'70,70,70');
   ObjectSetInteger(0, name, OBJPROP_COLOR, enabled ? clrWhite : clrSilver);
   ObjectSetInteger(0, name, OBJPROP_STATE, false);
}

void UpdateControlPanel()
{
   SetPanelButtonState("BTN_ACTIVE",
                       g_automationEnabled ? "AUTOMAT AKTYWNY" : "AUTOMAT WYLACZONY",
                       g_automationEnabled);
   SetPanelButtonState("BTN_BUY",
                       g_allowBuy ? "BUY: WLACZONY" : "BUY: WYLACZONY",
                       g_allowBuy,
                       C'0,120,215');
   SetPanelButtonState("BTN_SELL",
                       g_allowSell ? "SELL: WLACZONY" : "SELL: WYLACZONY",
                       g_allowSell,
                       C'204,45,45');
   SetPanelButtonState("BTN_SLTP",
                       g_useBrokerSlTp ? "SL / TP: WLACZONE" : "SL / TP: RECZNIE",
                       g_useBrokerSlTp);
   SetPanelButtonState("BTN_ZONE",
                       g_showZone ? "STREFA: WIDOCZNA" : "STREFA: UKRYTA",
                       g_showZone);
   SetPanelButtonState("BTN_SPREAD",
                       g_checkSpread ? "SPREAD WLACZONY" : "SPREAD WYLACZONY",
                       g_checkSpread);
   string breakEvenText = "BE: OFF";
   bool breakEvenEnabled = g_breakEvenMode != BREAK_EVEN_OFF;
   if(!g_useBrokerSlTp)
      breakEvenText = "BE: WYMAGA SL/TP";
   else if(g_breakEvenMode == BREAK_EVEN_50)
      breakEvenText = "BE: 50% TP";
   else if(g_breakEvenMode == BREAK_EVEN_75)
      breakEvenText = "BE: 75% TP";
   SetPanelButtonState("BTN_BE", breakEvenText,
                       g_useBrokerSlTp && breakEvenEnabled);
   SetPanelButtonState("BTN_RISK_MODE",
                       g_riskMode == RISK_BALANCE_PERCENT
                          ? "RYZYKO: % SALDA"
                          : "RYZYKO: KWOTA",
                       true);

   ObjectSetString(0, GetPanelObjectName("EDIT_HOUR"), OBJPROP_TEXT,
                   StringFormat("%02d", g_sessionHour));
   ObjectSetString(0, GetPanelObjectName("EDIT_MINUTE"), OBJPROP_TEXT,
                   StringFormat("%02d", g_sessionMinute));
   double riskValue = g_riskMode == RISK_BALANCE_PERCENT ? g_riskPercent : g_riskAmount;
   ObjectSetString(0, GetPanelObjectName("EDIT_RISK"), OBJPROP_TEXT,
                   DoubleToString(riskValue, 2));
   ObjectSetString(0, GetPanelObjectName("EDIT_SPREAD"), OBJPROP_TEXT,
                   DoubleToString(g_spreadLimit, 2));

   string status = "OCZEKIWANIE NA SESJE";
   color statusColor = clrGold;
   datetime warsawNow = GetWarsawTime();
   if(!IsTradingDay(warsawNow))
   {
      status = "DZISIAJ WEEKEND - HANDEL PON.-PT.";
      statusColor = clrOrange;
   }
   else if(g_sessionTraded)
   {
      status = StringLen(g_lastTradeDirection) > 0 && g_lastTradeLots > 0.0
               ? StringFormat("TRANSAKCJA WYKONANA: %s %s",
                              g_lastTradeDirection,
                              DoubleToString(g_lastTradeLots, GetLotDigits()))
               : "TRANSAKCJA WYKONANA";
      statusColor = clrLimeGreen;
   }
   else if(g_sessionExpired)
   {
      status = g_runtimeStatus;
      statusColor = clrOrangeRed;
   }
   else if(!g_automationEnabled)
   {
      status = "AUTOMAT WYLACZONY";
      statusColor = clrOrangeRed;
   }
   else if(!g_allowBuy && !g_allowSell)
   {
      status = "WYBIERZ KIERUNEK";
      statusColor = clrOrangeRed;
   }
   else if(g_dayEligible && warsawNow < g_sessionWarsawTime)
   {
      status = StringFormat("UZBROJONY - START %02d:%02d WARSZAWA",
                            g_sessionHour, g_sessionMinute);
      statusColor = clrGold;
   }
   else if(g_zoneReady)
   {
      status = StringLen(g_runtimeStatus) > 0
               ? g_runtimeStatus
               : "CZEKA NA WYBICIE";
      statusColor = StringLen(g_runtimeStatus) > 0 ? clrOrange : clrDodgerBlue;
   }
   else if(g_dayEligible && warsawNow >= g_sessionWarsawTime)
   {
      status = "BUDOWANIE STREFY M1";
      statusColor = clrDodgerBlue;
   }
   else if(warsawNow >= g_sessionWarsawTime)
   {
      status = "SESJA POMINIETA - WLACZ PRZED STARTEM";
      statusColor = clrTomato;
   }

   string statusName = GetPanelObjectName("STATUS");
   ObjectSetString(0, statusName, OBJPROP_TEXT, status);
   ObjectSetInteger(0, statusName, OBJPROP_COLOR, statusColor);
   ChartRedraw(0);
}

bool CreateControlPanel()
{
   bool created = true;
   g_panelCollapsed = false;
   created &= CreatePanelRectangle("BG", 12, 18, 350, 486);
   created &= CreatePanelLabel("TITLE", "DAX BOOT",
                              24, 30, clrWhite, 11);
   created &= CreatePanelButton("BTN_COLLAPSE", "<<", 326, 25, 24, 24);
   created &= CreatePanelLabel("STATUS", "OCZEKIWANIE NA SESJE",
                              24, 54, clrGold, 9);
   created &= CreatePanelLabel("LABEL_SESSION", "Start czasu Warszawa:",
                              24, 82, clrSilver, 9);
   created &= CreatePanelEdit("EDIT_HOUR", "09", 220, 76, 52, 28);
   created &= CreatePanelLabel("LABEL_TIME_SEPARATOR", ":",
                              278, 82, clrWhite, 10);
   created &= CreatePanelEdit("EDIT_MINUTE", "00", 294, 76, 52, 28);
   created &= CreatePanelButton("BTN_ACTIVE", "AUTOMAT WYLACZONY",
                                 24, 114, 156, 32);
   created &= CreatePanelButton("BTN_BUY", "BUY", 24, 156, 156, 32);
   created &= CreatePanelButton("BTN_SELL", "SELL", 190, 156, 156, 32);
   created &= CreatePanelButton("BTN_SLTP", "SL / TP", 24, 198, 156, 32);
   created &= CreatePanelButton("BTN_ZONE", "STREFA", 190, 198, 156, 32);
   created &= CreatePanelButton("BTN_SPREAD", "SPREAD", 24, 240, 156, 32);
   created &= CreatePanelEdit("EDIT_SPREAD", "1.00", 190, 240, 156, 32);
   created &= CreatePanelButton("BTN_RISK_MODE", "RYZYKO", 24, 282, 156, 32);
   created &= CreatePanelEdit("EDIT_RISK", "1.00", 190, 282, 156, 32);
   created &= CreatePanelButton("BTN_BE", "BE: OFF",
                                 24, 324, 156, 36);
   created &= CreatePanelButton("BTN_RESET", "RESETUJ PANEL",
                                 190, 324, 156, 36);
   created &= CreatePanelButton("BTN_SAVE", "ZAPISZ USTAWIENIA",
                                 24, 370, 156, 32);
   created &= CreatePanelButton("BTN_FACTORY", "PRZYWROC FABRYCZNE",
                                 190, 370, 156, 32);
   created &= CreatePanelLabel("FOOTER_TEXT",
                              "❤️ Podoba Ci sie? Zarabiasz dzieki DAX BOOT?",
                              24, 414, clrDeepSkyBlue, 8);
   created &= CreatePanelButton("BTN_COFFEE", "POSTAW MI KAWE",
                                 24, 432, 322, 28);
   created &= CreatePanelLabel("FOOTER",
                              "© brzoza.net. Uzywasz na wlasna odpowiedzialnosc",
                              24, 472, clrGray, 8);
   if(created)
   {
      string collapseName = GetPanelObjectName("BTN_COLLAPSE");
      ObjectSetInteger(0, collapseName, OBJPROP_BGCOLOR, C'70,70,70');
      ObjectSetInteger(0, collapseName, OBJPROP_COLOR, clrWhite);
      ObjectSetInteger(0, collapseName, OBJPROP_BORDER_COLOR, clrGray);
      ObjectSetInteger(0, GetPanelObjectName("FOOTER_TEXT"),
                       OBJPROP_SELECTABLE, true);
      string coffeeName = GetPanelObjectName("BTN_COFFEE");
      ObjectSetInteger(0, coffeeName, OBJPROP_BGCOLOR, C'0,120,215');
      ObjectSetInteger(0, coffeeName, OBJPROP_COLOR, clrWhite);
      ObjectSetInteger(0, coffeeName, OBJPROP_BORDER_COLOR, C'0,95,175');
      UpdateControlPanel();
   }
   return created;
}

bool CollapseControlPanel()
{
   ObjectsDeleteAll(0, g_objectPrefix + "PANEL_");
   g_panelCollapsed = true;

   bool created = true;
   created &= CreatePanelRectangle("BG", 12, 18, 350, 76);
   created &= CreatePanelLabel("TITLE", "DAX BOOT",
                              24, 30, clrWhite, 11);
   created &= CreatePanelButton("BTN_COLLAPSE", ">>", 326, 25, 24, 24);
   created &= CreatePanelLabel("STATUS", "OCZEKIWANIE NA SESJE",
                              24, 56, clrGold, 9);
   if(!created)
      return false;

   string collapseName = GetPanelObjectName("BTN_COLLAPSE");
   ObjectSetInteger(0, collapseName, OBJPROP_BGCOLOR, C'70,70,70');
   ObjectSetInteger(0, collapseName, OBJPROP_COLOR, clrWhite);
   ObjectSetInteger(0, collapseName, OBJPROP_BORDER_COLOR, clrGray);
   UpdateControlPanel();
   return true;
}

void RefreshTradingDay()
{
   g_sessionDateKey = "";
   InitializeTradingDay();
   UpdateControlPanel();
}

void ResetPanelSession()
{
   if(StringLen(g_globalStateKey) > 0 &&
      GlobalVariableCheck(g_globalStateKey))
      GlobalVariableDel(g_globalStateKey);

   ObjectDelete(0, g_objectPrefix + "ZONE");
   g_automationEnabled = true;
   g_sessionTraded = false;
   g_sessionExpired = false;
   g_breakoutDirection = 0;
   g_runtimeStatus = "";
   g_lastTradeDirection = "";
   g_lastTradeLots = 0.0;
   g_zoneReady = false;
   RefreshTradingDay();

   if(HasOwnPosition())
      Print("DAX Boot: panel zresetowany, ale otwarta pozycja blokuje kolejne wejscie.");
   else
      Print("DAX Boot: panel zresetowany i automat uzbrojony dla biezacej godziny sesji.");
}

void RestoreFactoryPanelSettings()
{
   DeleteSavedSettings();
   LoadFactorySettings();
   g_automationEnabled = false;
   g_runtimeStatus = "";
   ObjectDelete(0, g_objectPrefix + "ZONE");
   RefreshTradingDay();
   Print("DAX Boot: przywrocono wartosci fabryczne i usunieto zapisane ustawienia.");
}

bool IsNumericText(const string value)
{
   int length = StringLen(value);
   if(length <= 0)
      return false;

   for(int index = 0; index < length; ++index)
   {
      ushort character = StringGetCharacter(value, index);
      if(character < '0' || character > '9')
         return false;
   }
   return true;
}

bool ApplySessionHour(const string value)
{
   if(!IsNumericText(value))
      return false;

   int hour = (int)StringToInteger(value);
   if(hour < 0 || hour > 23)
      return false;

   g_sessionHour = hour;
   return true;
}

bool ApplySessionMinute(const string value)
{
   if(!IsNumericText(value))
      return false;

   int minute = (int)StringToInteger(value);
   if(minute < 0 || minute > 59)
      return false;

   g_sessionMinute = minute;
   return true;
}

bool ApplyRiskValue(const string value)
{
   string normalized = value;
   StringReplace(normalized, ",", ".");
   double riskValue = StringToDouble(normalized);
   if(riskValue <= 0.0)
      return false;

   if(g_riskMode == RISK_BALANCE_PERCENT)
      g_riskPercent = riskValue;
   else
      g_riskAmount = riskValue;
   return true;
}

bool ApplySpreadValue(const string value)
{
   string normalized = value;
   StringReplace(normalized, ",", ".");
   double spreadValue = StringToDouble(normalized);
   if(spreadValue <= 0.0)
      return false;

   g_spreadLimit = spreadValue;
   return true;
}

double GetTickSize()
{
   return SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
}

int GetLotDigits()
{
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(step <= 0.0)
      return 2;

   int digits = 0;
   while(digits < 8 &&
         MathAbs(NormalizeDouble(step, digits) - step) > EPSILON)
      ++digits;
   return digits;
}

double NormalizePriceToTick(double price, bool roundUp)
{
   double tickSize = GetTickSize();
   if(tickSize <= 0.0)
      return NormalizeDouble(price, _Digits);

   double ticks = roundUp ? MathCeil(price / tickSize) : MathFloor(price / tickSize);
   return NormalizeDouble(ticks * tickSize, _Digits);
}

bool ValidateLotInputs()
{
   if(g_riskMode == RISK_BALANCE_PERCENT && g_riskPercent <= 0.0)
   {
      Print("DAX Boot: procent ryzyka musi byc wiekszy od zera.");
      return false;
   }

   if(g_riskMode == RISK_FIXED_AMOUNT && g_riskAmount <= 0.0)
   {
      Print("DAX Boot: kwota ryzyka musi byc wieksza od zera.");
      return false;
   }
   return true;
}

double CalculateLots(double stopDistance)
{
   double tickSize = GetTickSize();
   double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE_LOSS);
   if(tickValue <= 0.0)
      tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);

   if(tickSize <= 0.0 || tickValue <= 0.0 || stopDistance <= 0.0)
   {
      Print("DAX Boot: brak poprawnego rozmiaru ticka albo wartosci ticka.");
      return 0.0;
   }

   double riskAmount = g_riskMode == RISK_BALANCE_PERCENT
                       ? AccountInfoDouble(ACCOUNT_BALANCE) * g_riskPercent / 100.0
                       : g_riskAmount;
   double lossPerLot = (stopDistance / tickSize) * tickValue;
   double requestedLots = riskAmount / lossPerLot;
   double minimumLots = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maximumLots = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double volumeStep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);

   if(riskAmount <= 0.0 || lossPerLot <= 0.0 || volumeStep <= 0.0)
      return 0.0;

   if(requestedLots < minimumLots - EPSILON)
   {
      PrintFormat("DAX Boot: wymagany wolumen %s jest mniejszy od minimum %s; trade nie zostal wyslany.",
                  DoubleToString(requestedLots, GetLotDigits()),
                  DoubleToString(minimumLots, GetLotDigits()));
      return 0.0;
   }

   double lots = MathMin(requestedLots, maximumLots);
   lots = MathFloor(lots / volumeStep) * volumeStep;
   lots = NormalizeDouble(lots, GetLotDigits());
   if(lots < minimumLots - EPSILON || lots > maximumLots + EPSILON)
      return 0.0;
   return lots;
}

double GetAllowedSpreadPoints()
{
   return g_spreadLimit;
}

bool SpreadIsAllowed(const MqlTick &tick)
{
   if(!g_checkSpread)
      return true;

   double currentSpread = tick.ask - tick.bid;
   double allowedSpread = GetAllowedSpreadPoints();
   if(currentSpread <= allowedSpread + EPSILON)
      return true;

   datetime now = TimeCurrent();
   g_runtimeStatus = StringFormat("SPREAD %.2f > LIMIT %.2f",
                                 currentSpread, allowedSpread);
   if(now - g_lastDiagnosticTime >= 10)
   {
      PrintFormat("DAX Boot: sygnal oczekuje na spadek spreadu. Aktualny=%s, limit=%s.",
                  DoubleToString(currentSpread, _Digits),
                  DoubleToString(allowedSpread, 2));
      g_lastDiagnosticTime = now;
      UpdateControlPanel();
   }
   return false;
}

bool ValidateBrokerDistance(bool isBuy, double entryPrice, double stopPrice, double targetPrice)
{
   long stopLevelPoints = (long)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   long freezeLevelPoints = (long)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL);
   double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   double minimumDistance = MathMax(stopLevelPoints, freezeLevelPoints) * point;

   if(isBuy)
   {
      if(entryPrice - stopPrice < minimumDistance)
         return false;
      if(targetPrice - entryPrice < minimumDistance)
         return false;
   }
   else
   {
      if(stopPrice - entryPrice < minimumDistance)
         return false;
      if(entryPrice - targetPrice < minimumDistance)
         return false;
   }
   return true;
}

void MarkSessionAsTraded(const bool isBuy, const double lots)
{
   g_sessionTraded = true;
   if(lots > 0.0)
   {
      g_lastTradeDirection = isBuy ? "BUY" : "SELL";
      g_lastTradeLots = lots;
   }
   if(!GlobalVariableCheck(g_globalStateKey))
      GlobalVariableSet(g_globalStateKey, 1.0);
}

bool IsSuccessfulTrade()
{
   uint resultCode = g_trade.ResultRetcode();
   return resultCode == TRADE_RETCODE_DONE ||
          resultCode == TRADE_RETCODE_DONE_PARTIAL ||
          resultCode == TRADE_RETCODE_PLACED;
}

void ManageBreakEven()
{
   if(g_breakEvenMode == BREAK_EVEN_OFF ||
      !g_useBrokerSlTp ||
      !TerminalInfoInteger(TERMINAL_CONNECTED) ||
      !MQLInfoInteger(MQL_TRADE_ALLOWED))
      return;

   MqlTick tick;
   if(!SymbolInfoTick(_Symbol, tick))
      return;

   double tickSize = GetTickSize();
   double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   if(tickSize <= 0.0 || point <= 0.0)
      return;

   double minimumDistance = (double)MathMax(
      SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL),
      SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL)) * point;

   double triggerFactor = (double)g_breakEvenMode / 100.0;
   for(int index = PositionsTotal() - 1; index >= 0; --index)
   {
      ulong ticket = PositionGetTicket(index);
      if(ticket == 0 ||
         PositionGetString(POSITION_SYMBOL) != _Symbol ||
         (ulong)PositionGetInteger(POSITION_MAGIC) != inpMagicNumber)
         continue;

      double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
      double currentStop = PositionGetDouble(POSITION_SL);
      double takeProfit = PositionGetDouble(POSITION_TP);
      if(takeProfit <= 0.0)
         continue;

      ENUM_POSITION_TYPE type =
         (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      bool isBuy = type == POSITION_TYPE_BUY;
      double targetPrice = isBuy
                           ? openPrice + (takeProfit - openPrice) * triggerFactor
                           : openPrice - (openPrice - takeProfit) * triggerFactor;
      bool thresholdReached = isBuy
                              ? tick.bid >= targetPrice
                              : tick.ask <= targetPrice;
      if(!thresholdReached)
         continue;

      double spreadOffset = g_checkSpread ? tick.ask - tick.bid : 0.0;
      double newStop = NormalizePriceToTick(
         isBuy ? openPrice + spreadOffset : openPrice - spreadOffset,
         isBuy);

      if(isBuy)
      {
         if(newStop > tick.bid - minimumDistance)
            return;
         if(currentStop > 0.0 && currentStop >= newStop - tickSize * 0.5)
            return;
      }
      else
      {
         if(newStop < tick.ask + minimumDistance)
            return;
         if(currentStop > 0.0 && currentStop <= newStop + tickSize * 0.5)
            return;
      }

      ResetLastError();
      if(!g_trade.PositionModify(ticket, newStop, takeProfit))
      {
         PrintFormat("DAX Boot: nie udalo sie przesunac SL na Break-Even. Retcode=%u (%s), kod=%d.",
                     g_trade.ResultRetcode(),
                     g_trade.ResultRetcodeDescription(),
                     GetLastError());
         return;
      }

      g_runtimeStatus = StringFormat("BREAK-EVEN: SL %s",
                                    DoubleToString(newStop, _Digits));
      PrintFormat("DAX Boot: przesunieto SL pozycji %I64u na Break-Even %s.",
                  ticket, DoubleToString(newStop, _Digits));
      UpdateControlPanel();
      return;
   }
}

void ExpireSessionForDisabledBreakout(const bool isBuy)
{
   g_sessionExpired = true;
   g_dayEligible = false;
   g_runtimeStatus = isBuy
                     ? "SESJA WYGASLA: WYBICIE BUY WYLACZONE"
                     : "SESJA WYGASLA: WYBICIE SELL WYLACZONE";
   GlobalVariableSet(g_globalStateKey, isBuy ? 2.0 : 3.0);
   PrintFormat("DAX Boot: %s. Przeciwne wybicie nie zostanie zrealizowane.",
               g_runtimeStatus);
   UpdateControlPanel();
}

bool ExecuteTrade(bool isBuy, const MqlTick &tick)
{
   double zoneHeight = g_zoneHigh - g_zoneLow;
   double entryPrice = isBuy ? tick.ask : tick.bid;
   double rawStopPrice = isBuy ? g_zoneLow : g_zoneHigh;
   double rawTargetPrice = isBuy
                           ? g_zoneHigh + zoneHeight
                           : g_zoneLow - zoneHeight;

   double stopPrice = NormalizePriceToTick(rawStopPrice, !isBuy);
   double targetPrice = NormalizePriceToTick(rawTargetPrice, !isBuy);
   double stopDistance = isBuy ? entryPrice - stopPrice : stopPrice - entryPrice;

   if(stopDistance <= 0.0 ||
      (isBuy && targetPrice <= entryPrice) ||
      (!isBuy && targetPrice >= entryPrice))
   {
      g_runtimeStatus = "NIEPRAWIDLOWE POZIOMY SL / TP";
      Print("DAX Boot: cena wejscia pozostawia nieprawidlowe poziomy SL lub TP.");
      UpdateControlPanel();
      return false;
   }

   double lots = CalculateLots(stopDistance);
   if(lots <= 0.0)
   {
      g_runtimeStatus = "WOLUMEN PONIZEJ MINIMUM";
      UpdateControlPanel();
      return false;
   }

   double brokerStopPrice = g_useBrokerSlTp ? stopPrice : 0.0;
   double brokerTargetPrice = g_useBrokerSlTp ? targetPrice : 0.0;
   if(g_useBrokerSlTp &&
      !ValidateBrokerDistance(isBuy, entryPrice, stopPrice, targetPrice))
   {
      g_runtimeStatus = "ZA MALA ODLEGLOSC SL / TP";
      PrintFormat("DAX Boot: odleglosc SL/TP nie spelnia wymagan Stops Level / Freeze Level.");
      UpdateControlPanel();
      return false;
   }

   bool orderAccepted = isBuy
                        ? g_trade.Buy(lots, _Symbol, 0.0, brokerStopPrice, brokerTargetPrice, "DAX Boot BUY")
                        : g_trade.Sell(lots, _Symbol, 0.0, brokerStopPrice, brokerTargetPrice, "DAX Boot SELL");
   if(!orderAccepted || !IsSuccessfulTrade())
   {
      g_runtimeStatus = StringFormat("ZLECENIE ODRZUCONE: %u",
                                    g_trade.ResultRetcode());
      PrintFormat("DAX Boot: zlecenie %s odrzucone. Retcode=%u (%s). Ostatni kod MQL=%d.",
                  isBuy ? "BUY" : "SELL",
                  g_trade.ResultRetcode(),
                  g_trade.ResultRetcodeDescription(),
                  GetLastError());
      UpdateControlPanel();
      return false;
   }

   MarkSessionAsTraded(isBuy, lots);
   PrintFormat("DAX Boot: otwarto %s %.2f lot. Cena=%s, SL=%s, TP=%s.",
               isBuy ? "BUY" : "SELL",
               lots,
               DoubleToString(entryPrice, _Digits),
               g_useBrokerSlTp ? DoubleToString(stopPrice, _Digits) : "BRAK",
               g_useBrokerSlTp ? DoubleToString(targetPrice, _Digits) : "BRAK");
   return true;
}

void ProcessBreakout()
{
   MqlTick tick;
   ResetLastError();
   if(!SymbolInfoTick(_Symbol, tick))
   {
      int error = GetLastError();
      PrintFormat("DAX Boot: nie mozna odczytac ticka, kod=%d.", error);
      return;
   }

   bool buyBreakout = tick.ask > g_zoneHigh;
   bool sellBreakout = tick.bid < g_zoneLow;
   if(!buyBreakout && !sellBreakout)
   {
      if(StringLen(g_runtimeStatus) > 0)
      {
         g_runtimeStatus = "";
         UpdateControlPanel();
      }
      return;
   }

   if(buyBreakout && sellBreakout)
   {
      datetime now = TimeCurrent();
      if(now - g_lastDiagnosticTime >= 10)
      {
         Print("DAX Boot: spread przecina cala strefe; sygnal jest niejednoznaczny.");
         g_lastDiagnosticTime = now;
      }
      return;
   }

   int breakoutDirection = buyBreakout ? 1 : -1;
   if(g_breakoutDirection == 0)
   {
      g_breakoutDirection = breakoutDirection;
      GlobalVariableSet(g_globalStateKey, breakoutDirection > 0 ? 4.0 : 5.0);
   }

   if(g_breakoutDirection != breakoutDirection)
   {
      g_runtimeStatus = g_breakoutDirection > 0
                        ? "PIERWSZE WYBICIE BUY - SELL ZABLOKOWANY"
                        : "PIERWSZE WYBICIE SELL - BUY ZABLOKOWANY";
      UpdateControlPanel();
      return;
   }

   if((breakoutDirection > 0 && !g_allowBuy) ||
      (breakoutDirection < 0 && !g_allowSell))
   {
      ExpireSessionForDisabledBreakout(breakoutDirection > 0);
      return;
   }

   if(!SpreadIsAllowed(tick))
      return;

   if(TimeCurrent() - g_lastOrderAttemptTime < 5)
      return;

   if(!TerminalInfoInteger(TERMINAL_CONNECTED) ||
      !TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) ||
      !MQLInfoInteger(MQL_TRADE_ALLOWED))
   {
      g_runtimeStatus = "HANDEL ZABLOKOWANY W MT5";
      Print("DAX Boot: handel jest aktualnie zablokowany przez terminal, broker albo pozwolenia programu.");
      UpdateControlPanel();
      return;
   }

   if(HasOwnPosition())
   {
      LoadOwnPositionDetails();
      MarkSessionAsTraded(
         g_lastTradeDirection == "BUY",
         g_lastTradeLots);
      UpdateControlPanel();
      return;
   }

   g_lastOrderAttemptTime = TimeCurrent();
   if(ExecuteTrade(breakoutDirection > 0, tick))
      UpdateControlPanel();
}

int OnInit()
{
   g_settingsPrefix = StringFormat(
      "DBCFG_%I64d_%I64d_%I64d",
      (long)AccountInfoInteger(ACCOUNT_LOGIN),
      (long)inpMagicNumber,
      GetStringHash(_Symbol));

   LoadFactorySettings();
   bool loadedSavedSettings = LoadSavedSettings();

   if(g_sessionHour < 0 || g_sessionHour > 23 ||
      g_sessionMinute < 0 || g_sessionMinute > 59)
   {
      Print("DAX Boot: nieprawidlowa godzina startu sesji.");
      return INIT_PARAMETERS_INCORRECT;
   }

   if(!ValidateLotInputs())
      return INIT_PARAMETERS_INCORRECT;

   if(g_spreadLimit <= 0.0)
   {
      Print("DAX Boot: limit spreadu musi byc wiekszy od zera.");
      return INIT_PARAMETERS_INCORRECT;
   }

   if(!g_allowBuy && !g_allowSell)
      Print("DAX Boot: oba kierunki sa wylaczone; automat pozostaje bezczynny do zmiany ustawien.");

   g_objectPrefix = StringFormat("DAX_BOOT_%I64d_", (long)inpMagicNumber);
   g_trade.SetExpertMagicNumber(inpMagicNumber);
   g_trade.SetDeviationInPoints(inpDeviationPoints);
   g_trade.SetTypeFillingBySymbol(_Symbol);
   InitializeTradingDay();
   if(!CreateControlPanel())
      Print("DAX Boot: panel konfiguracyjny nie zostal utworzony w calosci.");

   PrintFormat("DAX Boot: uruchomiony na %s. Limit spreadu: %s. Ustawienia: %s.",
               _Symbol,
               DoubleToString(GetAllowedSpreadPoints(), 2),
               loadedSavedSettings ? "zapisane" : "startowe");
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   ObjectsDeleteAll(0, g_objectPrefix);
   ChartRedraw(0);
}

void OnTick()
{
   InitializeTradingDay();
   ManageBreakEven();
   if(!g_dayEligible || g_sessionTraded || !IsTradingDay(GetWarsawTime()))
      return;

   if(GetWarsawTime() < g_sessionWarsawTime)
      return;

   if(!g_zoneReady)
   {
      if(!BuildZone())
         return;
      UpdateControlPanel();
   }

   ProcessBreakout();
}

void OnChartEvent(const int id, const long &lparam, const double &dparam,
                  const string &sparam)
{
   if(id == CHARTEVENT_OBJECT_CLICK)
   {
      if(sparam == GetPanelObjectName("BTN_ACTIVE"))
      {
         g_automationEnabled = !g_automationEnabled;
         if(g_automationEnabled)
            RefreshTradingDay();
         else
         {
            g_dayEligible = false;
            UpdateControlPanel();
         }
      }
      else if(sparam == GetPanelObjectName("BTN_COLLAPSE"))
      {
         if(g_panelCollapsed)
            CreateControlPanel();
         else
            CollapseControlPanel();
      }
      else if(sparam == GetPanelObjectName("FOOTER_TEXT") ||
              sparam == GetPanelObjectName("BTN_COFFEE"))
      {
         if(sparam == GetPanelObjectName("BTN_COFFEE"))
            ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
         if(ShellExecuteW(0, "open", "https://buycoffee.to/brzozanet", "", "", 1) <= 32)
            Print("DAX Boot: nie udalo sie otworzyc strony wsparcia.");
      }
      else if(sparam == GetPanelObjectName("BTN_RESET"))
      {
         ResetPanelSession();
      }
      else if(sparam == GetPanelObjectName("BTN_SAVE"))
      {
         SaveCurrentSettings();
      }
      else if(sparam == GetPanelObjectName("BTN_FACTORY"))
      {
         RestoreFactoryPanelSettings();
      }
      else if(sparam == GetPanelObjectName("BTN_BUY"))
      {
         g_allowBuy = !g_allowBuy;
         RefreshTradingDay();
      }
      else if(sparam == GetPanelObjectName("BTN_SELL"))
      {
         g_allowSell = !g_allowSell;
         RefreshTradingDay();
      }
      else if(sparam == GetPanelObjectName("BTN_SLTP"))
      {
         g_useBrokerSlTp = !g_useBrokerSlTp;
         UpdateControlPanel();
      }
      else if(sparam == GetPanelObjectName("BTN_ZONE"))
      {
         g_showZone = !g_showZone;
         if(g_showZone && g_zoneReady)
            DrawZone(g_sessionBrokerTime - ZONE_BAR_COUNT * 60,
                     g_sessionBrokerTime - 1);
         else if(!g_showZone)
            ObjectDelete(0, g_objectPrefix + "ZONE");
         UpdateControlPanel();
      }
      else if(sparam == GetPanelObjectName("BTN_SPREAD"))
      {
         g_checkSpread = !g_checkSpread;
         UpdateControlPanel();
      }
      else if(sparam == GetPanelObjectName("BTN_BE"))
      {
         if(!g_useBrokerSlTp)
         {
            Print("DAX Boot: Break-Even wymaga wlaczonego brokerowego SL i TP.");
            UpdateControlPanel();
         }
         else
         {
            if(g_breakEvenMode == BREAK_EVEN_OFF)
               g_breakEvenMode = BREAK_EVEN_50;
            else if(g_breakEvenMode == BREAK_EVEN_50)
               g_breakEvenMode = BREAK_EVEN_75;
            else
               g_breakEvenMode = BREAK_EVEN_OFF;
            UpdateControlPanel();
         }
      }
      else if(sparam == GetPanelObjectName("BTN_RISK_MODE"))
      {
         g_riskMode = g_riskMode == RISK_BALANCE_PERCENT
                      ? RISK_FIXED_AMOUNT
                      : RISK_BALANCE_PERCENT;
         UpdateControlPanel();
      }
      return;
   }

   if(id != CHARTEVENT_OBJECT_ENDEDIT)
      return;

   string enteredValue = ObjectGetString(0, sparam, OBJPROP_TEXT);
   if(sparam == GetPanelObjectName("EDIT_HOUR"))
   {
      if(!ApplySessionHour(enteredValue))
         Print("DAX Boot: godzina sesji musi byc liczba od 00 do 23.");
      RefreshTradingDay();
   }
   else if(sparam == GetPanelObjectName("EDIT_MINUTE"))
   {
      if(!ApplySessionMinute(enteredValue))
         Print("DAX Boot: minuta sesji musi byc liczba od 00 do 59.");
      RefreshTradingDay();
   }
   else if(sparam == GetPanelObjectName("EDIT_RISK"))
   {
      if(!ApplyRiskValue(enteredValue))
         Print("DAX Boot: wartosc ryzyka musi byc wieksza od zera.");
      UpdateControlPanel();
   }
   else if(sparam == GetPanelObjectName("EDIT_SPREAD"))
   {
      if(!ApplySpreadValue(enteredValue))
         Print("DAX Boot: limit spreadu musi byc wiekszy od zera.");
      UpdateControlPanel();
   }
}
