# Zmiany

## 0.4.0

- 13 languages, the same as VODKA: English, Polski, Deutsch, Español, Français, Italiano, Português (Brasil), Русский,
  Türkçe, العربية, 한국어, 简体中文, 繁體中文. The language follows the VODKA launcher (otherwise Windows) and can be
  changed in Settings → Język / Language.
- Sounds at half volume.
- English README with a Polish version, an English installer (`Install ViceJobs.bat`) and SHA256SUMS.txt in releases.

## 0.3.5

- Plugin: quieter sounds.

## 0.3.4

- Klient staje na chodniku: wtyczka pyta grę o najbliższy chodnik (GET_SAFE_COORD_FOR_PED, tylko chodnik); bez
  odpowiedzi postać staje 1,5 m dalej od krawężnika niż wcześniej.
- Napis po zleceniu o 20% mniejszy i wyżej na ekranie.
- Na dyżurze paliwo schodzi 5 razy wolniej (wtyczka, natywne funkcje paliwa jak w Kerosene).
- Taksówka: klient 0,1-0,8 mili, kurs 1-7 mil (krótkie dużo częściej).
- Po zakończeniu zlecenia kolejne dopiero po ponownym klaksonie.

## 0.3.3

- Nowy dźwięk włączenia zleceń (radio).
- Poszukiwany za kierownicą taksówki: stały napis, że zlecenia nie działają.

## 0.3.2 (2026-12-14)

- Każde zlecenie ma nową postać losowego modelu (inny niż poprzednio); stare, daleko od gracza, usuwa wtyczka.
- Taksówka: klient 0,2-1 mili od taksówki; kurs 2-10 mil, krótsze częściej (10 mil najrzadziej).
- Dźwięk także, gdy klient wsiada; po zleceniu efekt jak po ukończeniu misji (pas przez cały ekran, złoty tytuł,
  kwota, błysk).

## 0.3.1 (2026-12-14)

- Postacie były niewidoczne: gra tworzy je ukryte (IS_ENTITY_VISIBLE: false). Mod je teraz pokazuje
  (SET_ENTITY_VISIBLE) i pilnuje co sekundę, że są widoczne.
- Autostrady: zapamiętane drogi przejechane szybciej niż 86 km/h są oznaczane jako autostrada (także punkty zapisane
  przez starsze wersje), więc nie są już ani miejscem odbioru, ani celem kursu.

## 0.3.0 (2026-12-14)

- **Dyżur:** klakson w karetce albo taksówce włącza zlecenia (napis na środku ekranu), zgłoszenia przychodzą same po
  kilku sekundach, po każdym zleceniu kolejne. **Przytrzymanie klaksonu przez 3 s** anuluje zlecenie i kończy dyżur
  (bez Page Down).
- **Centrala przez radio:** zgłoszenie z sygnałem radiowym i okienkiem centrali u góry ekranu.
- **Postacie:** losowi przechodnie (bez postaci z fabuły). Ranny i klient czekają w miejscu celu, przy drodze, ale nie
  na jezdni, z waypointem na nich; wsiadają sami (ranny tylnymi drzwiami karetki), na miejscu wysiadają i idą do
  szpitala albo budynku. Więcej wpisów w ViceHook.log, gdy postać się nie pojawi.
- **Zakończenie:** napis „ZLECENIE WYKONANE” z kwotą, błysk na ekranie i dźwięk; karetka: **premia x2** za pacjenta
  dowiezionego w 100%. Każde przerwanie ma komunikat z powodem.
- **Bez komunikatów o trasie** (wystarczy minimapa). Komunikat tylko przy zmianie stanu pacjenta (np. 100% → 85%).
- **Karetka na sygnale:** w trakcie zlecenia policja ignoruje gracza (jak „Police ignore you”).
- **Kolizje:** pacjent traci stan, pasażer krzyczy albo klnie (głosy z gry, przez funkcję mowy gry).
- **Taksówka:** stłuczki obniżają zapłatę (najwyżej do 30%, nigdy do zera); klient najwyżej 0,8 mili od taksówki;
  klient i cel nigdy przy autostradzie (drogi zapamiętane powyżej 86 km/h); cel pod budynkiem albo na poboczu.
  Taksówka w dowolnym kolorze, byle z szyldem TAXI.
- Wtyczka 0.3.0 (napisy, dźwięki, głos, klakson): pliki fx.txt i input.txt.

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
