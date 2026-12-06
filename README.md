# DAX Boot

`DAX Boot` jest Expert Advisor dla MetaTrader 5. Na zadany sygnal startu
automatycznie wyznacza strefe z pieciu ostatnich zamknietych swiec M1,
czeka na wybicie tickowe i uruchamia jedna pozycje BUY albo SELL.

## Glowna logika

1. Godzina sesji jest interpretowana w czasie Warszawy z automatyczna zmiana
   CET/CEST.
2. Dla startu `09:00` strefa obejmuje swiece od `08:55` do `08:59`.
3. BUY wymaga wybicia gore przez `ASK`, a SELL wybicia dolu przez `BID`.
4. SL znajduje sie po przeciwnej stronie strefy.
5. TP znajduje sie o jedna pelna wysokosc strefy od wybitej krawedzi.
6. Automat uruchamia najwyzej jedna transakcje dziennie dla symbolu i Magic
   Number.
7. Jeżeli automat zostanie uruchomiony po godzinie sesji, nie odtwarza
   opoznionego sygnalu dla biezacego dnia.

## Ryzyko i wolumen

Uzytkownik wybiera jedno z dwoch:

- procent salda aktywnego konta,
- kwota w walucie rachunku.

Wolumen jest liczony na podstawie rzeczywistej odleglosci ceny wejscia od
przeciwnej granicy strefy z uzyciem wartosci ticka i kroku wolumenu symbolu.
Zlecenie nie jest wysylane, jesli obliczony wolumen jest mniejszy od minimum
brokera.

## Brokerowe SL i TP

Opcja `Ustaw brokerowe SL i TP` pozwala wybrac przed uruchomieniem:

- wlaczone: zlecenie otrzymuje SL i TP na wyliczonych poziomach,
- wylaczone: pozycja nie otrzymuje brokerowego SL ani TP i musi byc zamknieta
  recznie; to ustawienie jest calkowicie na ryzyko uzytkownika.

Wolumen jest nadal liczony wzgledem technicznego poziomu SL strefy.

## Spread

Wbudowane profile:

- `RAW`: limit `1.0` punktu,
- `STANDARD`: limit `1.4` punktu.

Kontrola spreadu moze byc wylaczona w parametrach. Limit jest mierzony
na podstawie roznicy `ASK - BID` podzielonej przez `SYMBOL_POINT`.

## Parametry glowne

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

Mozna wybrac BUY, SELL, oba kierunki albo zadnego. Stan bez kierunkow
utrzymuje automata bezczynnym bez wysylania zlecen.

## Instalacja

1. Umiesc plik `DAX Boot.mq5` w katalogu `MQL5\Experts`.
2. Otworz go w MetaEditor i skompiluj.
3. Uruchom na wykresie wybranego symbolu, np. DAX/DE40 lub NASDAQ/US100.
4. Wlacz Algo Trading.
5. Uruchom Expert Advisor przed skonfigurowana godzina sesji.

Przed uzyciem na rachunku rzeczywistym sprawdz na testerze lub koncie demo:
nazwe symbolu, minimalny wolumen, krok ticka, wartosc ticka, spread oraz
ograniczenia Stops/Freeze Level konkretnego brokera.
