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
   SPREAD_PROFILE_RAW = 0,
   SPREAD_PROFILE_STANDARD = 1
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
input ESpreadProfile inpSpreadProfile    = SPREAD_PROFILE_RAW;   // Profil spreadu: RAW 1.0 / STANDARD 1.4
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
bool     g_dayEligible = false;
bool     g_zoneReady = false;
bool     g_sessionTraded = false;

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
   date.hour = inpSessionHour;
   date.min = inpSessionMinute;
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
   g_dayEligible = (inpAllowBuy || inpAllowSell) &&
                  IsTradingDay(warsawNow) &&
                  !g_sessionTraded &&
                  warsawNow < g_sessionWarsawTime;

   if(!IsTradingDay(warsawNow) || (!inpAllowBuy && !inpAllowSell))
      return;

   if(warsawNow >= g_sessionWarsawTime)
   {
      PrintFormat("DAX Boot: sesja %s zostala pomieta, bo automat nie byl aktywny przed godzina %02d:%02d czasu Warszawy.",
                  dateKey, inpSessionHour, inpSessionMinute);
      return;
   }

   PrintFormat("DAX Boot: aktywna sesja %s, start %02d:%02d czasu Warszawy.",
               dateKey, inpSessionHour, inpSessionMinute);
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
   if(!inpShowZone)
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
   if(inpRiskMode == RISK_BALANCE_PERCENT && inpRiskPercent <= 0.0)
   {
      Print("DAX Boot: procent ryzyka musi byc wiekszy od zera.");
      return false;
   }

   if(inpRiskMode == RISK_FIXED_AMOUNT && inpRiskAmount <= 0.0)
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

   double riskAmount = inpRiskMode == RISK_BALANCE_PERCENT
                       ? AccountInfoDouble(ACCOUNT_BALANCE) * inpRiskPercent / 100.0
                       : inpRiskAmount;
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
   return inpSpreadProfile == SPREAD_PROFILE_RAW ? 1.0 : 1.4;
}

bool SpreadIsAllowed(const MqlTick &tick)
{
   double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   if(!inpCheckSpread || point <= 0.0)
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

   double brokerStopPrice = inpUseBrokerSlTp ? stopPrice : 0.0;
   double brokerTargetPrice = inpUseBrokerSlTp ? targetPrice : 0.0;
   if(inpUseBrokerSlTp &&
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
               inpUseBrokerSlTp ? DoubleToString(stopPrice, _Digits) : "BRAK",
               inpUseBrokerSlTp ? DoubleToString(targetPrice, _Digits) : "BRAK");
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

   bool buyBreakout = inpAllowBuy && tick.ask > g_zoneHigh;
   bool sellBreakout = inpAllowSell && tick.bid < g_zoneLow;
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
      return;
   }

   g_lastOrderAttemptTime = TimeCurrent();
   ExecuteTrade(buyBreakout, tick);
}

int OnInit()
{
   if(inpSessionHour < 0 || inpSessionHour > 23 ||
      inpSessionMinute < 0 || inpSessionMinute > 59)
   {
      Print("DAX Boot: nieprawidlowa godzina startu sesji.");
      return INIT_PARAMETERS_INCORRECT;
   }

   if(!ValidateLotInputs())
      return INIT_PARAMETERS_INCORRECT;

   if(!inpAllowBuy && !inpAllowSell)
      Print("DAX Boot: oba kierunki sa wylaczone; automat pozostaje bezczynny do zmiany ustawien.");

   g_objectPrefix = StringFormat("DAX_BOOT_%I64d_", (long)inpMagicNumber);
   g_trade.SetExpertMagicNumber(inpMagicNumber);
   g_trade.SetDeviationInPoints(inpDeviationPoints);
   g_trade.SetTypeFillingBySymbol(_Symbol);
   InitializeTradingDay();

   PrintFormat("DAX Boot: uruchomiony na %s. Profil spreadu: %s (limit %s pkt).",
               _Symbol,
               inpSpreadProfile == SPREAD_PROFILE_RAW ? "RAW" : "STANDARD",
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

   if(!g_zoneReady && !BuildZone())
      return;

   ProcessBreakout();
}
