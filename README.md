![Screenshot App](https://raw.githubusercontent.com/brzozanet/dax-boot/refs/heads/main/assets/screen-daxboot-v01.jpg)

# 🚀 DAX Boot

`DAX Boot` to automat dla MetaTrader 5 wspierający scapling podczas otwarć indeksów (domyślnie DAX), dzięki opcjom konfiguracji mozliwy do wykorzyatania także na innych indeksach (godzinach). Na zadany sygnał startu automatycznie wyznacza strefę z pięciu ostatnich zamkniętych swiec M1, czeka na wybicie tickowe i uruchamia jedną pozycje BUY albo SELL.

## 🧭 Główna logika

1. Godzina sesji jest interpretowana w czasie Warszawy z automatyczną zmianą CET/CEST.
2. Dla startu `09:00` strefa obejmuje świece od `08:55` do `08:59`.
3. BUY wymaga wybicia w górę przez `ASK`, a SELL wybicia w dół przez `BID`.
4. SL znajduje się po przeciwnej stronie strefy.
5. TP znajduje się o jedną pełną wysokość strefy od wybitej krawędzi.
6. Automat uruchamia najwyżej jedną transakcję dziennie dla symbolu i Magic Number.
7. Jeżeli automat zostanie uruchomiony po godzinie sesji, nie odtwarza opóźnionego sygnału dla bieżącego dnia.

## 📊 Ryzyko i wolumen

Uzytkownik wybiera jedno z dwóch:

- procent salda aktywnego konta,
- kwota w walucie rachunku.

Wolumen jest liczony na podstawie rzeczywistej odległości ceny wejścia od przeciwnej granicy strefy z użyciem wartości ticka i kroku wolumenu symbolu. Zlecenie nie jest wysyłane, jeśli obliczony wolumen jest mniejszy od minimum brokera.

## 🛡️ Brokerowe SL i TP

Opcja `Ustaw brokerowe SL i TP` pozwala wybrać przed uruchomieniem:

- włączone: zlecenie otrzymuje SL i TP na wyliczonych poziomach,
- wyłączone: pozycja nie otrzymuje brokerowego SL ani TP i musi być zamknięta ręcznie, to ustawienie jest całkowicie na ryzyko użytkownika.

Wolumen jest nadal liczony względem technicznego poziomu SL strefy.

## 📈 Spread

Wbudowane profile:

- `DAX`: limit `1.0` punktu,
- `NASDAQ`: limit `0.4` punktu.

Kontrola spreadu może być wyłączona w parametrach. Limit jest mierzony na podstawie roznicy `ASK - BID` podzielonej przez `SYMBOL_POINT`.

## ⚙️ Parametry główne

- `Godzina startu sesji w czasie Warszawy`
- `Minuta startu sesji w czasie Warszawy`
- `Aktywuj BUY`
- `Aktywuj SELL`
- `Tryb ryzyka`
- `Ryzyko od salda konta (%)`
- `Ryzyko jako kwota w walucie konta`
- `Ustaw brokerowe SL i TP`
- `Profil spreadu`
- `Magic Number`

## 🖥️ Panel na wykresie

Po uruchomieniu Expert Advisora na wykresie pojawia się panel `DAX BOOT`.
Pozwala on bez ponownego ładowania automatu:

- włączyć lub wyłączyć pracę EA,
- przełączać BUY i SELL,
- zmienić oddzielnie godzinę i minuty sesji,
- włączyć lub wyłączyć brokerowe SL/TP,
- pokazać lub ukryć strefę,
- włączyć kontrolę spreadu oraz przechodzić między profilami DAX i NASDAQ,
- przechodzić między ryzykiem procentowym a kwotowym,
- edytować aktywną wartość ryzyka.

Zmiany panelu obowiązują natychmiast dla następnej transakcji. Po usunięciu
EA z wykresu albo ponownym uruchomieniu terminala przywracane są wartości
początkowe z okna `Inputs`.

Można wybrać BUY, SELL, oba kierunki albo żadnego. Stan bez kierunków utrzymuje automat bezczynnym bez wysyłania zleceń.

## 🚀 Instalacja

1. Umieść plik `DAX Boot.mq5` w katalogu `MQL5\Experts`.
2. Otworz go w MetaEditor i skompiluj.
3. Uruchom na wykresie wybranego symbolu, np. DAX/DE40 lub NASDAQ/US100.
4. Włącz Algo Trading.
5. Uruchom DAX Boot przed skonfigurowaną godziną sesji.

Przed użyciem na rachunku rzeczywistym sprawdź na testerze lub koncie demo: nazwę symbolu, minimalny wolumen, krok ticka, wartość ticka, spread oraz ograniczenia Stops/Freeze Level konkretnego brokera.
