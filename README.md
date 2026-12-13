![Screenshot App](https://raw.githubusercontent.com/brzozanet/dax-boot/refs/heads/main/assets/screen-daxboot-v01.jpg)

# 🚀 DAX Boot

Automat dla MetaTrader 5 przeznaczony do handlu przy otwarciu sesji indeksów, domyślnie DAX. Konfigurowalna godzina umożliwia użycie także na innych rynkach, np. NASDAQ. Automat wyznacza strefę z pięciu ostatnich zamkniętych świec M1, obserwuje
pierwsze tickowe wybicie i otwiera pozycję w dozwolonym kierunku.

Automet rozwiązuje problemy związane z otwieraniem pozycji podczas otwarć sesji indeksów giełdowych (np. DAX lub NADSAQ):

- Pozycja otwierana jest natychmiast po pierwszym wyjściu knotem ze strefy, dzieki czemu możemy złapać cały potencjalny ruch do TP. Ręczne otwieranie pozycji przy błyskawicznym wyskoku ceny często powoduje, że tracimy większość nawet cały ruch.
- Automat otwiera pozycję zgodnie z automatyczną analizą strefy. Użytkownik może wymusić zagranie tylko w jednym wybranym kierunku: można wybrać tylko BUY (jeśli jest potencjał na wzrosty), tylko SELL (jeśli jest potencjał na spadki) lub obydwie (jeśli nie ma bliskich blokad i ruch jest możliwy w obydwie strony). Pozycja jest zamykana automatycznie z zyskiem (TP na wysokości jednokrotności wysokości strefy) lub ze stratą (SL na przeciwnegłej do wybicia granicy strefy). RR wynosi 1:1. Automatyczne TP/SL można wyłączyć, w takiej sytuacji użytkownik musi samodzielnie zamknąć pozycję w ustalonym przez siebie miejscu.
- Wielkość wolumenu pozycji (Lot) jest dobierana automatycznie, w oparciu o ustalony procent ryzyka (domyślnie 1%) lub wartość w walucie konta (domyślnie 100). Automat oblicza Lot w oparciu o wysokość aktualnej strefy, tak aby nie przekroczyć ustalonego ryzyka.
- Zapis ustawień panelu jest zależny od numeru rachunku i symbolu, stąd użytkownik może zapisać własne ustawienia dla różnych rynków, np. godzina otwarcia czy spread, bez konieczności ciągłego ustawiania po ponownym uruchomieniu MetaTrader 5.

Nazwa `DAX Boot` jest nieprzypadkowa, nawiązuje do kultowego niemieckiego (nomen omen) filmu "Das Boot" 😀

## 📥 Pobranie

**[Pobierz DAXBoot.ex5](download/DAXBoot.ex5)**

_Najnowsza wersja: 1.01, opublikowana 13 grudnia 2026_

Aby pobrać plik, po kliknięciu w powyższy link, wybierz opcję `View raw`.

Aby automat działał poprawnie, w ustawieniach MetaTrader 5: `Opcje` → `Strategie` należy zaznaczyć zgodnie z poniższym obrazem:

![Settings #1](https://raw.githubusercontent.com/brzozanet/dax-boot/refs/heads/main/assets/screen-settings-01.jpg)

Ewentualnie, już podczas instalacji program sam zapyta o zgodę na import DLL:

![Settings #2](https://raw.githubusercontent.com/brzozanet/dax-boot/refs/heads/main/assets/screen-settings-02.jpg)

## 🧭 Zasada działania

1. Godzina startu używa czasu Warszawy z automatyczną zmianą CET/CEST.
2. Dla startu `09:00` strefa obejmuje świece M1 od `08:55` do `08:59`.
3. BUY wymaga wybicia przez `ASK`, a SELL przez `BID`.
4. Pierwsze tickowe wybicie rozstrzyga kierunek całej sesji.
5. Wybicie w wyłączonym kierunku wygasza sesję. Powrót ceny i późniejsze wybicie przeciwne nie otworzą pozycji.
6. SL znajduje się po przeciwnej stronie strefy, a TP o jedną wysokość strefy od wybitej krawędzi (RR 1:1).
7. Automat otwiera najwyżej jedną pozycję dla danej daty, godziny, symbolu i Magic Number.
8. Sesja musi zostać aktywowana przed godziną startu; pominiętego wybicia automat nie odtwarza.
9. Handel działa od poniedziałku do piątku.

Kierunki BUY i SELL można włączać niezależnie. Oba mogą być aktywne, może być wybrany tylko jeden albo żaden.

## 🖥️ Panel na wykresie

Panel umożliwia:

- aktywację lub zatrzymanie automatu,
- wybór BUY i SELL,
- osobną edycję godziny i minut sesji,
- włączenie brokerowych SL/TP,
- pokazanie lub ukrycie strefy,
- edycję maksymalnego spreadu i jego kontroli,
- wybór ryzyka procentowego lub kwotowego,
- edycję aktualnej wartości ryzyka,
- wybór Break-Even: `OFF`, `50%` lub `75%` drogi do TP,
- reset sesji przyciskiem `RESETUJ PANEL`,
- zapis aktualnej konfiguracji przyciskiem `ZAPISZ USTAWIENIA`,
- przywrócenie wartości początkowych przyciskiem `PRZYWROC FABRYCZNE`,
- zwinięcie panelu przyciskiem `<<` i rozwinięcie przyciskiem `>>`,
- otwarcie strony wsparcia z poziomu stopki.

Po wykonaniu transakcji panel pokazuje kierunek i wolumen, np. `TRANSAKCJA WYKONANA: SELL 0.31`. Po wyłączonym kierunku wyświetla odpowiednio `SESJA WYGASLA: WYBICIE BUY WYLACZONE` lub komunikat dla SELL.

Automat startuje jako `AUTOMAT WYLACZONY`, aby zapobiec przypadkowej aktywacji.
Przycisk `<<` zwija panel do nazwy `DAX BOOT`, aktualnego statusu i przycisku
`>>`. Zwinięcie nie wyłącza działającego automatu. Po zmianie godziny powstaje
nowa sesja. `RESETUJ PANEL` czyści stan bieżącej sesji i aktywuje automat,
ale godzina startu musi nadal przypadać w przyszłości. Otwarta pozycja z tym
samym symbolem i Magic Number blokuje kolejne wejście.

Zmiany w panelu obowiązują natychmiast. `ZAPISZ USTAWIENIA` zapisuje je osobno dla numeru rachunku, symbolu i Magic Number; kolejne kliknięcie nadpisuje zapis. Po ponownym dołączeniu automatu lub restarcie terminala wczytywany jest zapisany profil. `PRZYWROC FABRYCZNE` usuwa zapis i przywraca wartości z okna `Inputs`. Stan aktywacji automatu oraz przełączniki BUY/SELL nie są zapisywane. Po uruchomieniu automat pozostaje wyłączony, a oba kierunki wracają do wartości początkowych z `Inputs`.

## 📊 Ryzyko, wolumen i spread

Ryzyko może zostać określone jako procent salda konta albo kwota w walucie rachunku. Wolumen jest obliczany na podstawie rzeczywistej odległości do SL, wartości ticka i kroków wolumenu symbolu. Zlecenie nie jest wysyłane, jeżeli wyliczony wolumen jest niższy od minimum brokera.

Po wyłączeniu brokerowych SL/TP pozycja musi zostać zamknięta ręcznie. Wolumen nadal jest liczony względem technicznego poziomu SL strefy.

Domyślny spread wynosi `1.0` i może zostać zmieniony w panelu. Limit porównywany jest bezpośrednio z różnicą `ASK - BID` w jednostkach notowania symbolu.

## 🔒 Break-Even

Break-Even może działać po osiągnięciu `50%` lub `75%` drogi do TP. Gdy cena pokona wybrany próg, brokerowy SL jest przesuwany na poziom wejścia. Przy włączonej kontroli spreadu uwzględnia bieżącą różnicę `ASK - BID`:

- BUY: SL na poziomie ceny wejścia + spread,
- SELL: SL na poziomie ceny wejścia − spread.

Break-Even wymaga włączonych brokerowych SL/TP i sprawdza ograniczenia `Stops Level` oraz `Freeze Level`.

## 🕘 Historia zmian

### Wersja 1.01 — 13 grudnia 2026

- zapis ustawień panelu zależny od numeru rachunku, symbolu i Magic Number,
- nadpisywanie konfiguracji przyciskiem `ZAPISZ USTAWIENIA`,
- przywrócenie wartości `Inputs` przyciskiem `PRZYWROC FABRYCZNE`,
- Break-Even po osiągnięciu 50% lub 75% drogi do TP,
- przesunięcie BE z uwzględnieniem spreadu i ograniczeń brokera,
- wymóg aktywnych brokerowych SL/TP dla Break-Even,
- krótsze etykiety `SPREAD WLACZONY` i `SPREAD WYLACZONY`,
- zapis nie obejmuje stanu automatu oraz przełączników BUY/SELL; po uruchomieniu automat jest wyłączony, a oba kierunki przywracają wartości z `Inputs`.
- układ panelu z aktywacją przy godzinie oraz parą `BE` / `RESETUJ PANEL`,
- zwijanie panelu do tytułu i statusu przyciskiem `<<` / `>>`.

### Wersja 1.00 — 6 grudnia 2026

- panel konfiguracyjny umieszczony na wykresie,
- bezpieczny start z wyłączonym automatem,
- konfigurowana godzina sesji w czasie Warszawy CET/CEST,
- budowa strefy z pięciu ostatnich zamkniętych świec M1,
- tickowe wybicie BUY lub SELL,
- niezależne włączanie kierunków BUY i SELL,
- wygaszanie sesji po pierwszym wybiciu w wyłączonym kierunku,
- utrwalenie pierwszego kierunku wybicia na potrzeby bieżącej sesji,
- obsługa tylko jednej pozycji na datę, godzinę, symbol i Magic Number,
- automatyczne tworzenie kolejnej sesji po zmianie godziny,
- przycisk `RESETUJ PANEL`,
- opcjonalne brokerowe SL i TP,
- SL po przeciwnej stronie strefy i TP przy RR 1:1,
- ryzyko procentowe lub kwotowe,
- obliczanie lota z wartości ticka, kroku wolumenu i szerokości strefy,
- edytowalny limit spreadu z domyślną wartością `1.0`,
- kontrola maksymalnego spreadu oraz ograniczeń brokerowych,
- normalizacja cen i wolumenu,
- wizualizacja strefy na wykresie,
- statusy diagnostyczne i informacja o kierunku oraz wolumenie transakcji,
- obsługa poniedziałek–piątek,
- pomijanie sesji aktywowanej po godzinie startu,
- ochrona przed dodatkową pozycją tego samego symbolu i Magic Number,
- przycisk zamykania panelu bez wyłączania działającego automatu,
- dokumentacja ryzyka i użycia na własną odpowiedzialność.

## ☕ Wsparcie

Jeżeli projekt jest pomocny, możesz [postawić mi kawę](https://buycoffee.to/brzozanet).

## ⚠️ Ostrzeżenie

Przed użyciem na rachunku rzeczywistym sprawdź automat na koncie demonstracyjnym i zweryfikuj symbol, tick, wolumen, spread oraz ograniczenia brokera. Żadna strategia nie gwarantuje zysku. Użytkownik ponosi pełną odpowiedzialność za konfigurację, decyzje i ryzyko finansowe.
