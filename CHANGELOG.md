# Zmiany

## 0.2.1 (2026-12-14)

- Wtyczka ViceJobsBank nie dotyka kodu gry podczas startu i wczytywania: czeka, aż postać jest w świecie (bez
  wygaszonego ekranu i przełączania postaci) przez 20 s bez przerwy. Salda czyta co 15 s zamiast co 3 s. Wersja 0.2.0
  czytała saldo od pierwszych sekund startu, co mogło wywołać crash gry (0x80000003) przy wczytywaniu.

## 0.2.0 (2026-12-13)

- **Zarobki trafiają do gry:** na BuckMe (aplikacja bankowa w telefonie) albo do gotówki, do wyboru w ustawieniach.
  Robi to nowa wtyczka `ViceJobsBank.asi` (port portfela Kerosene do C, tylko GTA VI 1.0.2.1). Mod przekazuje jej
  przelewy przez pliki `bank_*.txt`; dziennik wtyczki pilnuje, żeby żaden nie wyszedł dwa razy. Przelewy czekają,
  gdy wtyczka nie działa, i można ponowić nieudane. Gotówka ponad 20 000 $ (limit gry) idzie na BuckMe.
- **Trasa GPS:** zlecenie stawia waypoint gry (`HUD::_SET_NEW_WAYPOINT_AT_COORD`), a gra wyznacza trasę. Po zleceniu
  waypoint znika; własny punkt gracza zostaje nietknięty.
- **Tylko prawdziwe taksówki:** kurs działa w Stanier G2 albo Minivanie (też Vivanite) z częściami TAXI z plików gry.
  Ręczne oznaczanie aut i opcja „każdy samochód” zniknęły.
- **Szpitale z danych gry:** St. Vitus (4 punkty) i Vice City Hospital z tabeli miejsc gry 1.0.2.1, Capri
  (przybliżony). Promień 35 m (Capri 45 m, własny podjazd 15 m). Zgłoszenia tylko do 9 km od szpitala.
- Różowy znacznik celu jest teraz dodatkiem, domyślnie wyłączonym.
- Diagnostyka: stan wtyczki bankowej, przelew testowy 1 $, ponawianie przelewów, test trasy GPS, części taksówki.
- Instalator kopiuje też `ViceJobsBank.asi`. Zapis z 0.1.0 jest wczytywany (stare ustawienia taksówek pomijane).
- 48 testów offline, prawdziwy host Lua sprawdza trasę GPS, wypłatę i taksówkę; workflow buduje wtyczkę.

## 0.1.0 (2026-12-13)

Pierwsza wersja.

- Karetka: zlecenie po klaksonie (bez listu gończego), zdarzenie do ok. 5 min jazdy, ranny wsiada z tyłu,
  transport do najbliższego z 9 szpitali, stan pacjenta spada przy uderzeniach, zapłata 200-500 $, brak zapłaty
  przy uszkodzeniach od 25 %.
- Taksówka: klient w pobliżu, zatrzymanie do 5/7/10 m, wsiadanie, cel przy drodze 1-7 mil dalej, taryfa za milę
  i napiwek.
- Znacznik celu na mapie, przypomnienia z odległością i kierunkiem, limity czasu, 45 s na powrót do pojazdu,
  anulowanie (Page Down).
- Konto zarobków, historia, ustawienia, diagnostyka (pojazd, droga, znacznik, test pasażera, raport do logu).
- Zapamiętywanie dróg podczas jazdy (cele przy krawężniku), przyciąganie celów do jezdni, jeśli gra odpowiada
  na IS_POINT_ON_ROAD.
- Instalator (Zainstaluj ViceJobs.bat), paczka zgodna z `install.bat -Mod` ViceHooka, testy offline (36 testów
  plus przebiegi z losowymi ziarnami), test w prawdziwym hoście Lua ViceMenu (ViceHook v0.9.0), workflow GitHuba
  publikujący wydania.
