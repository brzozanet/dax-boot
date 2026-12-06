![Screenshot App](https://raw.githubusercontent.com/brzozanet/dax-boot/refs/heads/main/assets/screen-daxboot-v01.jpg)

# 🚀 DAX Boot

`DAX Boot` to automat dla MetaTrader 5 wspierający scalping podczas otwarć indeksów, domyślnie DAX. Dzięki konfigurowanej godzinie sesji może być używany także na innych rynkach, np. NASDAQ. Na podstawie pięciu ostatnich zamkniętych świec M1 wyznacza strefę, obserwuje tickowe wybicie i może uruchomić jedną pozycję BUY albo SELL.

## 📥 Pobierz

[Pobierz DAXBoot.ex5](download/DAXBoot.ex5)

## 🧭 Główna logika

1. Godzina sesji jest interpretowana w czasie Warszawy z automatyczną zmianą CET/CEST.
2. Dla startu `09:00` strefa obejmuje świece od `08:55` do `08:59`.
3. BUY wymaga wybicia w górę przez `ASK`, a SELL wybicia w dół przez `BID`.
4. SL znajduje się po przeciwnej stronie strefy, a TP o jedną pełną wysokość strefy od wybitej krawędzi.
5. Automat uruchamia najwyżej jedną transakcję dziennie dla symbolu i Magic Number.
6. Jeżeli automat zostanie uruchomiony po godzinie sesji, nie odtwarza opóźnionego sygnału dla bieżącego dnia.
7. Handel jest domyślnie aktywny od poniedziałku do piątku.

## 📊 Ryzyko i wolumen

Użytkownik wybiera jedno z dwóch:

- procent salda aktywnego konta,
- kwota w walucie rachunku.

Wolumen jest liczony na podstawie rzeczywistej odległości ceny wejścia od przeciwnej granicy strefy z użyciem wartości ticka i kroku wolumenu symbolu. Zlecenie nie jest wysyłane, jeśli obliczony wolumen jest mniejszy od minimum brokera.

## 🛡️ Brokerowe SL i TP

Opcja `Ustaw brokerowe SL i TP` pozwala wybrać przed uruchomieniem:

- włączone: zlecenie otrzymuje SL i TP na wyliczonych poziomach,
- wyłączone: pozycja nie otrzymuje brokerowego SL ani TP i musi być zamknięta ręcznie, to ustawienie jest całkowicie na ryzyko użytkownika.

Wolumen jest nadal liczony względem technicznego poziomu SL strefy.

## 📈 Spread

Wbudowane limity uruchamiane z panelu:

- `SPREAD 1.0 (DAX)`,
- `SPREAD 0.4 (NASDAQ)`.

Kontrola spreadu może być wyłączona. Limit jest mierzony na podstawie różnicy `ASK - BID` podzielonej przez `SYMBOL_POINT`.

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
- włączyć kontrolę spreadu oraz przełączać `SPREAD 1.0 (DAX)` / `SPREAD 0.4 (NASDAQ)`,
- przechodzić między ryzykiem procentowym a kwotowym,
- edytować aktywną wartość ryzyka,
- zamknąć panel przyciskiem `X`.

Panel pokazuje aktualny stan automatu, w tym uzbrojenie przed startem, budowanie strefy, oczekiwanie na wybicie, weekend oraz pominiętą sesję. Zamknięcie panelu przyciskiem `X` usuwa jedynie interfejs z wykresu; automat nadal działa w tle.

Zmiany panelu obowiązują natychmiast dla następnej transakcji. Po usunięciu EA z wykresu albo ponownym uruchomieniu terminala przywracane są wartości początkowe z okna `Inputs`.

Można wybrać BUY, SELL, oba kierunki albo żadnego. Stan bez kierunków utrzymuje automat bezczynny, bez wysyłania zleceń. Aktywny przycisk BUY jest niebieski, a aktywny SELL czerwony. W stopce panelu widoczna jest informacja: `© brzozanet. Używasz na własną odpowiedzialność`.

Przed użyciem na rachunku rzeczywistym sprawdź na testerze lub koncie demo: nazwę symbolu, minimalny wolumen, krok ticka, wartość ticka, spread oraz ograniczenia Stops/Freeze Level konkretnego brokera.
