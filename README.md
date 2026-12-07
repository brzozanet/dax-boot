![Screenshot App](https://raw.githubusercontent.com/brzozanet/dax-boot/refs/heads/main/assets/screen-daxboot-v01.jpg)

# 🚀 DAX Boot

`DAX Boot` to automat dla MetaTrader 5 wspierający scalping podczas otwarć indeksów, domyślnie DAX. Dzięki konfigurowanej godzinie sesji może być używany także na innych rynkach, np. na NASDAQ. Na podstawie pięciu ostatnich zamkniętych świec M1 wyznacza strefę, obserwuje pierwsze tickowe wybicie i - jeżeli jego kierunek jest dozwolony - może uruchomić pozycję BUY albo SELL.

`DAX Boot` rozwiązuje problemy związane z otwieraniem pozycji podczas otwarć sesji indeksów giełdowych (np. DAX lub NADSAQ):

- Pozycja otwierana jest natychmiast po pierwszym tickowym wyjściu ze strefy, dzieki czemu możemy złapać cały potencjalny ruch do TP. Ręczne otwieranie pozycji przy błyskawicznym wyskoku ceny często powoduje, że tracimy większość ruchu (lub nawet cały ruch przy niskiej strefie).
- Automat błyskawicznie, bezbłędnie i bez emocji otwiera pozycję zgodnie z automatyczną analizą strefy. Użytkownik może wymusić zagranie tylko w jednym wybranym kierunku: można wybrać tylko BUY (jeśli jest potencjał na wzrosty), tylko SELL (jeśli jest potencjał na spadki) lub obydwie (jeśli nie ma bliskich blokad i ruch jest możliwy w obydwie strony). Równie automatycznie i bez emocji pozycja jest zamykana z zyskiem (przy dojściu do TP) lub ze stratą (przy dojściu do SL). Automatyczne TP/SL można wyłączyć, w takiej sytuacji użytkownik musi samodzielnie zamknąć pozycję w ustalonym przez siebie miejscu.
- Wielkość wolumenu pozycji (Lot) jest dobierana automatycznie, w oparciu o ustalony procent ryzyka (domyślnie 1%) lub wartość w walucie konta (domyślnie 100). Automat oblicza Lot w oparciu o wysokość aktualnej strefy, tak aby nie przekroczyć ustalonego ryzyka. Rozwiązuje to problem grania "na oko", gdyż nawet ręczne ustawianie takiego samego Lot (np. 0.5) daje zupełnie inne kwotowania TP/SL, ponieważ jest to zależne od wysokości strefy danego dnia.

Nazwa `DAX Boot` nieprzypadkowa, nawiązuje do kultowego niemieckiego (nomen omen) filmu "Das Boot" 😀

## ☕️🤎 Podoba Ci się?

**Zarobiłeś/aś pieniądze dzięki DAX BOOT?**

**Możesz [postawić mi kawę](https://buycoffee.to/brzozanet).**

Wsparcie jest dobrowolne, ale docenia mój trud przy rozwoju aplikacji i daje motywację do dalszych działań.

## 📥 Pobierz

**[Pobierz DAX Boot](download/DAXBoot.ex5)**

Aby pobrać plik, po kliknięciu w powyższy link, wybierz opcję `View raw`.

Aby automat działał poprawnie, w ustawieniach MetaTrader 5: `Opcje` → `Strategie` należy zaznaczyć zgodnie z poniższym obrazem:

![Settings #1](https://raw.githubusercontent.com/brzozanet/dax-boot/refs/heads/main/assets/screen-settings-01.jpg)

Ewentualnie, już podczas instalacji program sam zapyta o zgodę na import DLL:

![Settings #2](https://raw.githubusercontent.com/brzozanet/dax-boot/refs/heads/main/assets/screen-settings-02.jpg)

## 🧭 Główna logika

1. Godzina sesji jest interpretowana w czasie Warszawy z automatyczną zmianą CET/CEST.
2. Dla startu `09:00` strefa obejmuje pięć świec M1 od `08:55` do `08:59`.
3. BUY wymaga wybicia w górę przez `ASK`, a SELL wybicia w dół przez `BID`.
4. SL znajduje się po przeciwnej stronie strefy, a TP o jedną pełną wysokość strefy od wybitej krawędzi. RR 1:1
5. Automat uruchamia najwyżej jedną transakcję dla danej daty, godziny sesji, symbolu i Magic Number. Zmiana godziny sesji tworzy nową, osobną sesję.
6. Automat i sesję należy aktywować przed godziną startu. Jeżeli automat został uruchomiony lub aktywowany później, pomija bieżącą sesję i nie odtwarza wybicia na podstawie wcześniejszych ticków.
7. Sesje są obsługiwane od poniedziałku do piątku.
8. Pierwsze tickowe wyjście ze strefy rozstrzyga kierunek całej sesji, zanim program sprawdzi, czy dany kierunek jest dozwolony.
9. Jeżeli pierwszy kierunek jest wyłączony, sesja wygasa natychmiast. Powrót ceny do strefy i późniejsze wybicie w stronę przeciwną nie otworzą pozycji.

## ↕️ Aktywne BUY / SELL

Przyciski `BUY: WLACZONY` i `SELL: WLACZONY` określają, czy dany kierunek może otworzyć pozycję po pierwszym wybiciu. Użytkownik może samodzielnie wyłączyć kierunek, jeżeli jego własna analiza wskazuje poziomy blokujące ruch ceny w danym kierunku. Przykład: wyłączenie SELL powoduje, że pierwsze wybicie dołu nie uruchomi pozycji sprzedażowej.

Wyłączenie kierunku nie oznacza, że automat pozostaje w oczekiwaniu na stronę przeciwną. Liczy się pierwszy tickowy kierunek wyjścia ze strefy:

- pierwsze wybicie BUY przy wyłączonym BUY wygasza sesję,
- pierwsze wybicie SELL przy wyłączonym SELL wygasza sesję,
- późniejsze wybicie w przeciwną stronę nie uruchamia transakcji,
- nowa sesja wymaga zmiany godziny startu albo kliknięcia `RESETUJ PANEL`.

## ‼️ Automat może działać w tle

Domyślnie narzędzie uruchamia się jako `AUTOMAT WYLACZONY`, aby zapobiec przypadkowej aktywacji. Po ręcznym włączeniu automat pozostaje aktywny, dopóki użytkownik go nie wyłączy.

Przycisk `X` usuwa wyłącznie panel z wykresu — nie wyłącza automatu. Po zamknięciu panelu jego ponowne wyświetlenie wymaga ponownego dołączenia `DAX Boot` do wykresu. Włączenie lub wyłączenie handlu odbywa się przyciskiem
`AUTOMAT AKTYWNY` / `AUTOMAT WYLACZONY`.

## 📊 Ryzyko i wolumen

Użytkownik wybiera jeden z dwóch trybów ryzyka:

- procent salda aktywnego konta,
- kwota w walucie rachunku.

Wolumen jest liczony na podstawie kwoty ryzyka, rzeczywistej odległości ceny wejścia od przeciwnej granicy strefy, wartości ticka i kroków wolumenu symbolu. Zlecenie nie jest wysyłane, jeżeli wyliczony wolumen jest mniejszy od minimum brokera.

## 🛡️ Brokerowe SL i TP

Opcja `SL / TP` pozwala wybrać przed otwarciem pozycji:

- włączone: zlecenie otrzymuje brokerowy SL i TP na wyliczonych poziomach (RR 1:1),
- ręcznie: pozycja nie otrzymuje brokerowego SL ani TP i musi zostać zamknięta ręcznie, takie ustawienie działa całkowicie na ryzyko użytkownika.

Wolumen jest nadal obliczany względem technicznego poziomu SL strefy, także gdy wysyłanie brokerowego SL i TP jest wyłączone.

## 📈 Spread

Domyślny maksymalny spread wynosi `1.0`. Użytkownik może wpisać w panelu wartość odpowiednią dla używanego rynku i rachunku, np. `0.4` dla NASDAQ. Wartość jest interpretowana jako maksymalna różnica ceny `ASK - BID`, wyrażona w jednostkach notowania symbolu.

Konto typu RAW o niskim spreadzie, ale z dodatkową prowizją, może lepiej sprawdzać się przy takim zastosowaniu niż konto o szerokim spreadzie. Kontrola spreadu może zostać wyłączona. W przypadku blokady panel pokazuje aktualny spread i użyty limit.

## ⚙️ Parametry startowe

- `Godzina startu sesji w czasie Warszawy`
- `Minuta startu sesji w czasie Warszawy`
- `Aktywuj BUY`
- `Aktywuj SELL`
- `Pokazuj strefę na wykresie`
- `Tryb ryzyka`
- `Ryzyko od salda konta (%)`
- `Ryzyko jako kwota w walucie konta`
- `Ustaw brokerowe SL i TP`
- `Maksymalna odchyłka ceny`
- `Maksymalny spread`
- `Blokuj wejście przy zbyt dużym spreadzie`
- `Magic Number`

## 🖥️ Panel na wykresie

Po uruchomieniu DAX BOOT na wykresie pojawia się panel `DAX BOOT`. Automat startuje domyślnie ze statusem `AUTOMAT WYLACZONY`, aby zapobiec przypadkowemu otwarciu pozycji. Ustawienia panelu mają wpływ na bieżącą pracę automatu bez ponownego jego ładowania. Panel pozwala:

- włączyć lub wyłączyć pracę automatu,
- przełączać BUY i SELL,
- zmienić oddzielnie godzinę i minuty sesji,
- włączyć lub wyłączyć brokerowe SL/TP,
- pokazać lub ukryć strefę,
- włączyć kontrolę spreadu i wpisać własny limit,
- przechodzić między ryzykiem procentowym a kwotowym,
- edytować aktywną wartość ryzyka,
- ponownie uzbroić sesję przyciskiem `RESETUJ PANEL`,
- otworzyć stronę wsparcia przez tekst `❤️ Podoba Ci się? Postaw mi kawę`,
- zamknąć panel przyciskiem `X`.

Klikalny link wsparcia otwiera `https://buycoffee.to/brzozanet`. Aby
MetaTrader 5 mógł uruchomić przeglądarkę, w opcjach przypisania EA należy
włączyć zezwolenie na import DLL.

Panel pokazuje aktualny stan automatu, m.in. uzbrojenie przed startem, budowę strefy, oczekiwanie na wybicie, dzień bez handlu, pominiętą sesję oraz powody blokady zlecenia. Po wykonaniu transakcji status zawiera kierunek i wolumen, np. `TRANSAKCJA WYKONANA: SELL 0.31`.

Zmiana godziny startu tworzy osobny identyfikator sesji i odświeża panel. Przycisk `RESETUJ PANEL` usuwa stan tej konkretnej sesji i aktywuje automat. Aby sesja mogła zostać uruchomiona ponownie, jej godzina musi przypadać w przyszłości; reset po godzinie startu nie odtwarza pominiętego wybicia. Otwarta pozycja z tym samym symbolem i Magic Number zawsze blokuje kolejne wejście.

Ustawienia zmienione w panelu dotyczą bieżącego uruchomienia automatu. Po ponownym dołączeniu automatu do wykresu lub restarcie terminala przywracane są wartości początkowe z okna `Inputs`.

Jeżeli pierwsze wybicie nastąpi w wyłączonym kierunku, panel wyświetli `SESJA WYGASLA: WYBICIE BUY WYLACZONE` albo odpowiedni komunikat dla SELL. Przeciwne wybicie nie będzie obsługiwane do czasu utworzenia nowej sesji przez zmianę godziny albo reset panelu.

## ⚠️ Ograniczenia i ryzyko

Przed użyciem na rachunku rzeczywistym **obowiązkowo** zapoznaj się uważnie z opisem automatu oraz sprawdź jego działanie na koncie demonstracyjnym.

Żadna strategia nie gwarantuje skuteczności. Analiza rynku może prowadzić zarówno do trafnych, jak i do błędnych prognoz.

Nie ponoszę żadnej odpowiedzialności za ewentualne straty finansowe wynikające z używania automatu. Użytkownik ponosi pełną odpowiedzialność za konfigurację, decyzje inwestycyjne, zarządzanie ryzykiem i działania na rynku.
