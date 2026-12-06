#property copyright "DAX Boot"
#property version   "1.00"
#property description "DAX Boot - automatyczne wybicie strefy z pieciu zamknietych swiec M1."
#property description "Czas sesji: Warszawa. Jeden trade na symbol, dzien i wybrany Magic Number."

#include <Trade\Trade.mqh>

enum ERiskMode
{
   RISK_BALANCE_PERCENT = 0,
   RISK_FIXED_AMOUNT = 1
};

enum ESpreadProfile
{
   SPREAD_PROFILE_DAX = 0,
   SPREAD_PROFILE_NASDAQ = 1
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
input ESpreadProfile inpSpreadProfile    = SPREAD_PROFILE_DAX;    // Profil spreadu: DAX 1.0 / NASDAQ 0.4
input bool           inpCheckSpread      = true;                 // Blokuj wejscie przy zbyt duzym spreadzie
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
double   g_zoneHigh = 0.0;
double   g_zoneLow = 0.0;
int      g_sessionHour = 9;
int      g_sessionMinute = 0;
double   g_riskPercent = 1.0;
double   g_riskAmount = 100.0;
bool     g_dayEligible = false;
bool     g_zoneReady = false;
bool     g_sessionTraded = false;
bool     g_automationEnabled = false;
bool     g_allowBuy = true;
bool     g_allowSell = true;
bool     g_showZone = true;
bool     g_useBrokerSlTp = true;
bool     g_checkSpread = true;
ERiskMode      g_riskMode = RISK_BALANCE_PERCENT;
ESpreadProfile g_spreadProfile = SPREAD_PROFILE_DAX;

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

string BuildGlobalStateKey(const string dateKey)
{
   string key = StringFormat("DAX_BOOT_%I64d_%s_%s",
                             (long)inpMagicNumber,
                             NormalizeGlobalKeyPart(_Symbol),
                             NormalizeGlobalKeyPart(dateKey));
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
   g_zoneReady = false;
   g_sessionTraded = HasOwnPosition() || GlobalVariableCheck(g_globalStateKey);
   g_dayEligible = g_automationEnabled &&
                  (g_allowBuy || g_allowSell) &&
                  IsTradingDay(warsawNow) &&
                  !g_sessionTraded &&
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
                       g_checkSpread ? "SPREAD: KONTROLA ON" : "SPREAD: KONTROLA OFF",
                       g_checkSpread);
   SetPanelButtonState("BTN_PROFILE",
                       g_spreadProfile == SPREAD_PROFILE_DAX
                         ? "SPREAD 1.0 (DAX)"
                         : "SPREAD 0.4 (NASDAQ)",
                       true);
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
      status = "TRANSAKCJA WYKONANA";
      statusColor = clrLimeGreen;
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
      status = "CZEKA NA WYBICIE";
      statusColor = clrDodgerBlue;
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
   created &= CreatePanelRectangle("BG", 12, 18, 350, 350);
   created &= CreatePanelLabel("TITLE", "DAX BOOT - PANEL KONFIGURACYJNY",
                              24, 30, clrWhite, 11);
   created &= CreatePanelButton("BTN_CLOSE", "X", 326, 25, 24, 24);
   created &= CreatePanelLabel("STATUS", "OCZEKIWANIE NA SESJE",
                              24, 54, clrGold, 9);
   created &= CreatePanelLabel("LABEL_SESSION", "Start czasu Warszawa:",
                              24, 82, clrSilver, 9);
   created &= CreatePanelEdit("EDIT_HOUR", "09", 220, 76, 52, 28);
   created &= CreatePanelLabel("LABEL_TIME_SEPARATOR", ":",
                              278, 82, clrWhite, 10);
   created &= CreatePanelEdit("EDIT_MINUTE", "00", 294, 76, 52, 28);
   created &= CreatePanelButton("BTN_BUY", "BUY", 24, 114, 156, 32);
   created &= CreatePanelButton("BTN_SELL", "SELL", 190, 114, 156, 32);
   created &= CreatePanelButton("BTN_SLTP", "SL / TP", 24, 156, 156, 32);
   created &= CreatePanelButton("BTN_ZONE", "STREFA", 190, 156, 156, 32);
   created &= CreatePanelButton("BTN_SPREAD", "SPREAD", 24, 198, 156, 32);
   created &= CreatePanelButton("BTN_PROFILE", "PROFIL", 190, 198, 156, 32);
   created &= CreatePanelButton("BTN_RISK_MODE", "RYZYKO", 24, 240, 156, 32);
   created &= CreatePanelEdit("EDIT_RISK", "1.00", 190, 240, 156, 32);
   created &= CreatePanelButton("BTN_ACTIVE", "AUTOMAT WYLACZONY",
                                 24, 286, 322, 36);
   created &= CreatePanelLabel("FOOTER",
                              "© brzoza.net. Używasz na własną odpowiedzialność",
                              24, 336, clrGray, 8);
   if(created)
   {
      string closeName = GetPanelObjectName("BTN_CLOSE");
      ObjectSetInteger(0, closeName, OBJPROP_BGCOLOR, C'100,35,35');
      ObjectSetInteger(0, closeName, OBJPROP_COLOR, clrWhite);
      ObjectSetInteger(0, closeName, OBJPROP_BORDER_COLOR, C'150,55,55');
      UpdateControlPanel();
   }
   return created;
}

void RefreshTradingDay()
{
   g_sessionDateKey = "";
   InitializeTradingDay();
   UpdateControlPanel();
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
   return g_spreadProfile == SPREAD_PROFILE_DAX ? 1.0 : 0.4;
}

bool SpreadIsAllowed(const MqlTick &tick)
{
   double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   if(!g_checkSpread || point <= 0.0)
      return true;

   double spreadPoints = (tick.ask - tick.bid) / point;
   if(spreadPoints <= GetAllowedSpreadPoints() + EPSILON)
      return true;

   datetime now = TimeCurrent();
   if(now - g_lastDiagnosticTime >= 10)
   {
      PrintFormat("DAX Boot: sygnal oczekuje na spadek spreadu. Aktualny=%s pkt, limit=%s pkt.",
                  DoubleToString(spreadPoints, 2),
                  DoubleToString(GetAllowedSpreadPoints(), 1));
      g_lastDiagnosticTime = now;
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

void MarkSessionAsTraded()
{
   g_sessionTraded = true;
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
      Print("DAX Boot: cena wejscia pozostawia nieprawidlowe poziomy SL lub TP.");
      return false;
   }

   double lots = CalculateLots(stopDistance);
   if(lots <= 0.0)
      return false;

   double brokerStopPrice = g_useBrokerSlTp ? stopPrice : 0.0;
   double brokerTargetPrice = g_useBrokerSlTp ? targetPrice : 0.0;
   if(g_useBrokerSlTp &&
      !ValidateBrokerDistance(isBuy, entryPrice, stopPrice, targetPrice))
   {
      PrintFormat("DAX Boot: odleglosc SL/TP nie spelnia wymagan Stops Level / Freeze Level.");
      return false;
   }

   bool orderAccepted = isBuy
                        ? g_trade.Buy(lots, _Symbol, 0.0, brokerStopPrice, brokerTargetPrice, "DAX Boot BUY")
                        : g_trade.Sell(lots, _Symbol, 0.0, brokerStopPrice, brokerTargetPrice, "DAX Boot SELL");
   if(!orderAccepted || !IsSuccessfulTrade())
   {
      PrintFormat("DAX Boot: zlecenie %s odrzucone. Retcode=%u (%s). Ostatni kod MQL=%d.",
                  isBuy ? "BUY" : "SELL",
                  g_trade.ResultRetcode(),
                  g_trade.ResultRetcodeDescription(),
                  GetLastError());
      return false;
   }

   MarkSessionAsTraded();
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

   bool buyBreakout = g_allowBuy && tick.ask > g_zoneHigh;
   bool sellBreakout = g_allowSell && tick.bid < g_zoneLow;
   if(!buyBreakout && !sellBreakout)
      return;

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

   if(!SpreadIsAllowed(tick))
      return;

   if(TimeCurrent() - g_lastOrderAttemptTime < 5)
      return;

   if(!TerminalInfoInteger(TERMINAL_CONNECTED) ||
      !TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) ||
      !MQLInfoInteger(MQL_TRADE_ALLOWED))
   {
      Print("DAX Boot: handel jest aktualnie zablokowany przez terminal, broker albo pozwolenia programu.");
      return;
   }

   if(HasOwnPosition())
   {
      MarkSessionAsTraded();
      UpdateControlPanel();
      return;
   }

   g_lastOrderAttemptTime = TimeCurrent();
   if(ExecuteTrade(buyBreakout, tick))
      UpdateControlPanel();
}

int OnInit()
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
   g_spreadProfile = inpSpreadProfile;
   g_checkSpread = inpCheckSpread;

   if(g_sessionHour < 0 || g_sessionHour > 23 ||
      g_sessionMinute < 0 || g_sessionMinute > 59)
   {
      Print("DAX Boot: nieprawidlowa godzina startu sesji.");
      return INIT_PARAMETERS_INCORRECT;
   }

   if(!ValidateLotInputs())
      return INIT_PARAMETERS_INCORRECT;

   if(!g_allowBuy && !g_allowSell)
      Print("DAX Boot: oba kierunki sa wylaczone; automat pozostaje bezczynny do zmiany ustawien.");

   g_objectPrefix = StringFormat("DAX_BOOT_%I64d_", (long)inpMagicNumber);
   g_trade.SetExpertMagicNumber(inpMagicNumber);
   g_trade.SetDeviationInPoints(inpDeviationPoints);
   g_trade.SetTypeFillingBySymbol(_Symbol);
   InitializeTradingDay();
   if(!CreateControlPanel())
      Print("DAX Boot: panel konfiguracyjny nie zostal utworzony w calosci.");

   PrintFormat("DAX Boot: uruchomiony na %s. Profil spreadu: %s (limit %s pkt).",
               _Symbol,
               g_spreadProfile == SPREAD_PROFILE_DAX ? "DAX" : "NASDAQ",
               DoubleToString(GetAllowedSpreadPoints(), 1));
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
      else if(sparam == GetPanelObjectName("BTN_CLOSE"))
      {
         ObjectsDeleteAll(0, g_objectPrefix + "PANEL_");
         ChartRedraw(0);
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
      else if(sparam == GetPanelObjectName("BTN_PROFILE"))
      {
         g_spreadProfile = g_spreadProfile == SPREAD_PROFILE_DAX
                           ? SPREAD_PROFILE_NASDAQ
                           : SPREAD_PROFILE_DAX;
         UpdateControlPanel();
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
}
