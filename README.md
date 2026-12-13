# ViceJobs: karetka i taksówka w GTA VI

Mod dodaje do trybu fabularnego GTA VI dwie prace dorywcze, uruchamiane klaksonem jak w GTA V:

- **Kierowca karetki.** Zdobądź karetkę (jakkolwiek), nie bądź poszukiwany, zatrąb za kierownicą. Centrala wysyła
  cię do zdarzenia (wypadek, zasłabnięcie...) nie dalej niż ok. 5 minut jazdy. Zabierz rannego i zawieź go do
  najbliższego szpitala. Zapłata **200-500 $** zależy od szybkości, dystansu i stanu pacjenta. Przy znacznych
  uszkodzeniach karetki (od 25 %) zapłaty nie ma.
- **Taksówkarz.** Zatrąb w **żółtej taksówce** z ulic Vice City (Stanier G2 albo Minivan w wersji TAXI). Klient czeka
  kilkaset metrów dalej. Zatrzymaj się obok niego (domyślnie do 7 m), poczekaj, aż wsiądzie, i zawieź go w losowe
  miejsce przy drodze, **1-7 mil** dalej. Zapłata: taryfa za milę i napiwek za szybki, bezpieczny kurs.
- **Trasa GPS.** Mod stawia waypoint w celu, a gra sama wyznacza do niego trasę, tak jak po zaznaczeniu punktu na mapie.
- **Zarobki trafiają do gry:** na konto **BuckMe** (aplikacja bankowa w telefonie) albo do **gotówki** postaci.
- Kierowca ciężarówki będzie w kolejnej wersji.

ViceJobs to dwie części:

1. **Mod Lua dla ViceMenu** (część **ViceHook 0.9.0+**): zlecenia, menu, zapis. Działa w piaskownicy ViceHooka.
2. **Wtyczka `ViceJobsBank.asi`** (C++), która wpłaca zarobki na BuckMe albo do gotówki. API Lua nie sięga pieniędzy
   w grze, więc mod przekazuje wypłaty wtyczce przez pliki w swoim folderze. Wtyczka używa kodu samej gry: to port
   portfela z [Kerosene](https://github.com/ACDevkit/Kerosene) (MIT), sprawdzonego w grze. Działa tylko z GTA VI
   Xbox Series **1.0.2.1** (tą wersję uruchamia VODKA). Przy innej wersji gry niczego nie rusza i mówi o tym w menu.

Działa pod **VODKA**, larp i VIctory.

> Wersja **0.2.0** nie była jeszcze uruchomiona w grze. Mod Lua przeszedł 48 testów na atrapie gry ViceHooka,
> przebiegi z losowymi ziarnami i pełne zlecenia w prawdziwym hoście Lua z ViceMenu (ViceHook v0.9.0 i najnowszy):
> karetka z trasą GPS, wypłata przez pliki wtyczki, taksówka. Wtyczki nie da się uruchomić bez gry: jej część od
> pieniędzy to wierne przeniesienie kodu Kerosene, który w grze działał. Pierwsze uruchomienie sprawdzisz w kilka
> minut: zobacz [Pierwsze uruchomienie](#pierwsze-uruchomienie-co-sprawdzić).

## Wymagania

1. Twoja kopia GTA VI (Xbox Series) uruchamiana przez **VODKA** (albo larp / VIctory).
2. **ViceHook 0.9.0 lub nowszy** z ViceMenu: <https://github.com/0x000NULL/vicehook/releases>. Pobierz zip,
   rozpakuj i uruchom `install.bat`. Instalator wgra `ViceHook.dll` i `ViceMenu.asi` do folderu `mods` obok
   `vodka.exe`. W grze ViceMenu otwiera się klawiszem **F4**.

## Instalacja

Pobierz pliki z zakładki **Releases** tego repozytorium. Wybierz jeden sposób:

**A. Instalator (najprościej).** Pobierz `ViceJobs-0.2.0-instalator.zip`, rozpakuj i kliknij dwukrotnie
`Zainstaluj ViceJobs.bat`. Instalator sam znajdzie folder `mods` z `ViceMenu.asi` (VODKA, larp, VIctory)
i skopiuje tam mod oraz wtyczkę `ViceJobsBank.asi`. Jeśli go nie znajdzie, przeciągnij folder `mods` (obok
`vodka.exe`) na `Zainstaluj ViceJobs.bat`.

**B. Instalator ViceHooka.** Pobierz `vicejobs-0.2.0.zip` i `ViceJobsBank.asi`. W folderze ViceHooka uruchom:

```
install.bat -Mod C:\sciezka\do\vicejobs-0.2.0.zip
```

Potem skopiuj `ViceJobsBank.asi` do folderu `mods` (obok `ViceMenu.asi`).

**C. Ręcznie.** Rozpakuj `vicejobs-0.2.0.zip` do folderu `mods` obok `vodka.exe` (tam, gdzie leży `ViceMenu.asi`),
a obok `ViceMenu.asi` połóż `ViceJobsBank.asi`. Powinny być:

```
mods\ViceMenu.asi
mods\ViceJobsBank.asi
mods\scripts\vicejobs\main.lua
```

Sprawdzenie: uruchom grę, wciśnij **F4** i wejdź w **Lua mods**. Powinien być tam **ViceJobs**. Jeśli gra już
działała: wciśnij **Insert** (ViceHook wczyta nowe wtyczki .asi), potem **Lua mods > Reload Lua mods**. Po wczytaniu
w rogu ekranu pojawi się powitanie ViceJobs.

Aktualizacja wygląda tak samo. Twoje zarobki, ustawienia, zapamiętane drogi i czekające przelewy zostają.

## Jak grać

| Klawisz | Co robi |
|---|---|
| **N** | Klakson (domyślny w VODKA). Bez zlecenia łączy z centralą, w trakcie zlecenia mówi, dokąd jechać. |
| **L3** (pad) | To samo co N. Funkcja eksperymentalna: patrz niżej. |
| **Page Down** | Anuluje zlecenie. |
| **F4** | ViceMenu > Lua mods > ViceJobs: status, wypłaty, ustawienia, historia, diagnostyka. |

**Karetka**

1. Wsiądź do karetki jako kierowca (modele `ambulance` i `ambulance2`) i zatrąb.
2. Centrala podaje rodzaj zdarzenia, miejsce, odległość i limit czasu, a gra pokazuje trasę GPS na minimapie.
3. Przy zdarzeniu czeka ranny. Zatrzymaj się przy nim, a on wsiądzie z tyłu.
4. Jedź do najbliższego szpitala: trasa GPS przełączy się sama. Jedź ostrożnie, bo każde uderzenie obniża stan
   pacjenta. Gdy spadnie do 0 %, pacjent umiera.
5. Zatrzymaj się przy szpitalu (do 35 m od wejścia). Pacjent wysiada, a zapłata idzie na BuckMe albo do gotówki.

**Taksówka**

1. Zdobądź żółtą taksówkę: wsiądź do zaparkowanej albo wyciągnij kierowcę. Kursy działają tylko w taksówce, czyli
   w Stanier G2 albo Minivanie z częściami TAXI (kogut, reklama na dachu, numer). Cywilny Stanier się nie liczy.
2. Zatrąb. Klient czeka kilkaset metrów dalej, a trasa GPS prowadzi do niego.
3. Zatrzymaj się obok klienta, w promieniu ustawionym w menu (5, 7 albo 10 m), i poczekaj, aż wsiądzie.
4. Zawieź go do celu (1-7 mil, zawsze przy drodze; trasa GPS pokazuje drogę) i zatrzymaj się. Zapłata idzie od razu.

W obu pracach:

- gdy jesteś poszukiwany, centrala nie daje zleceń, a trwające zlecenie przepada (jak w GTA V);
- jeśli wysiądziesz z pojazdu, masz 45 s na powrót za kierownicę;
- na dojazd do rannego albo klienta jest limit czasu (podany w komunikacie), a kurs taksówką też ma swój limit.

**Trasa GPS.** Mod stawia waypoint (jak zaznaczenie punktu na mapie), a gra wyznacza trasę. Po zleceniu waypoint
znika. Jeśli go zdejmiesz albo gra zdejmie go wcześniej, mod postawi go ponownie po kilku sekundach. Jeśli zaznaczysz
na mapie własny punkt, mod go nie rusza. Trasę można wyłączyć w ustawieniach.

## Zarobki i wypłaty

Zapłata za każde zlecenie trafia do gry: domyślnie na **BuckMe** (sprawdzisz w telefonie, w aplikacji BuckMe). W
ustawieniach możesz wybrać **gotówkę**. Gra trzyma w portfelu najwyżej **20 000 $**, więc nadwyżka idzie na BuckMe
(dostaniesz o tym komunikat). Menu ViceJobs pokazuje stan BuckMe i gotówki odczytany z gry.

Jak to działa: mod wpisuje przelew do `bank_requests.txt`, wtyczka `ViceJobsBank.asi` wpłaca go kodem gry i odpisuje
w `bank_results.txt`. Każdy przelew ma własny numer, a wtyczka prowadzi dziennik, więc żaden nie wyjdzie dwa razy,
także po awarii czy restarcie. Gdy wtyczki nie ma albo gra jeszcze się wczytuje, przelew czeka i wychodzi później.
Gdy przelew się nie uda (np. inna wersja gry), dostaniesz powód, a w **Diagnostyce** jest **Ponów nieudane przelewy**.

**Karetka:** 200 $ plus trzy dodatki, razem 200-500 $:

- szybkość, do 110 $: porównanie z przewidywanym czasem dojazdu i transportu;
- dystans, do 90 $: przejechane metry, liczone do 1,8 × odległości w linii prostej, pełne od 7 km;
- stan pacjenta i brak uszkodzeń, do 100 $: 100 $ przy karetce bez rys, 0 $ przy uszkodzeniach 25 %.

Od 25 % uszkodzeń pacjent jest dowieziony, ale nie ma zapłaty.

**Taksówka:** 10 $ + 22 $ za milę (w linii prostej od klienta do celu), pomniejszone o procent uszkodzeń. Napiwek
wynosi do 30 % za szybki kurs bez stłuczek (połowa przy uszkodzeniach 5-15 %, brak powyżej). Od 35 % uszkodzeń klient
wysiada bez płacenia.

Uszkodzenia to spadek zdrowia pojazdu (najgorszy z trzech odczytów: zdrowie, karoseria, silnik) od chwili przyjęcia
zlecenia.

## Szpitale

Pozycje z danych gry (tabela miejsc GTA VI 1.0.2.1):

| Szpital | Dzielnica | Punkty |
|---|---|---|
| St. Vitus Medical Center | Vice Beach | 4 (dwa punkty „Hospital St. Vitus”, oddział zabiegowy, OIOM) |
| Vice City Hospital | Rockridge | 1 |
| Capri Medical Center | Capri | 1, przybliżony (gra nie podaje tu pozycji): promień 45 m |

Karetka jedzie do najbliższego punktu. Własny podjazd zapiszesz w **Ustawieniach** („Zapisz tu podjazd najbliższego
szpitala”): od tej pory wystarczy się zatrzymać w promieniu 15 m od niego. Zgłoszenia przychodzą tylko do 9 km od
szpitala.

## Ustawienia

ViceMenu > Lua mods > ViceJobs > Ustawienia:

- **Klawisz klaksonu:** N, E, H, G, Q, B albo Page Up. Ustaw ten, którym trąbisz w grze.
- **Klakson z pada (L3, eksperymentalne):** wykrywanie przez `PAD::IS_CONTROL_JUST_PRESSED(0, joaat("INPUT_VEH_HORN"))`.
  Jeśli nie działa, używaj klawisza albo pozycji menu **Połącz z centralą**.
- **Wypłata na:** BuckMe (konto w telefonie) albo gotówka.
- **Trasa GPS do celu (waypoint):** włączona domyślnie.
- **Pasażerowie jako postacie:** gdy wyłączone, ranni i klienci są „wirtualni” (wsiadają po 2,5 s postoju).
- **Dodatkowy różowy znacznik celu:** znacznik w stylu misji, poza trasą GPS. Domyślnie wyłączony.
- **Przypominanie trasy:** co 8, 15 albo 30 s komunikat z odległością i kierunkiem do celu.
- **Promień zatrzymania przy pasażerze:** 5, 7 albo 10 m.
- **Zapamiętuj drogi podczas jazdy:** patrz [Skąd mod wie, gdzie są drogi](#skąd-mod-wie-gdzie-są-drogi).
- **Zapisz tu podjazd najbliższego szpitala.**

## Pierwsze uruchomienie: co sprawdzić

Wejdź w **ViceMenu > Lua mods > ViceJobs > Diagnostyka**:

1. **Stan wtyczki bankowej.** Powinno być `ready` i stan BuckMe oraz gotówki zgodny z grą. `Wtyczka nie działa`
   znaczy, że `ViceJobsBank.asi` nie leży w `mods` obok `ViceMenu.asi` (albo gra działała podczas instalacji:
   wciśnij **Insert**). `unsupported` znaczy inną wersję gry niż 1.0.2.1.
2. **Przelew testowy $1.** Po chwili przyjdzie komunikat `[Bank] BuckMe: przelew $1 zaksięgowany`, a w telefonie
   (aplikacja BuckMe) saldo wzrośnie o 1 $. Przełącz w ustawieniach wypłatę na gotówkę i sprawdź jeszcze raz.
3. **Test trasy GPS (30 s).** Na mapie, 300 m przed tobą, pojawi się waypoint z trasą. Po 30 s zniknie.
4. **Pojazd: model i stan**, w karetce i w taksówce. W karetce powinno być `rodzaj: amb`, w taksówce
   `Taksówka: tak (części TAXI: ...)`. W cywilnym Stanierze: `Taksówka: nie (wersja cywilna)`.
5. **Test pasażera**, w aucie z wolnymi miejscami. Obok auta pojawia się postać, wsiada, a po 6 s wysiada.
6. Klakson: zatrąb klawiszem N i (jeśli masz) przyciskiem L3 na padzie.

Jeśli coś nie działa, wybierz **Zapisz raport do ViceHook.log** i dołącz plik `ViceHook.log` (leży obok
`ViceHook.dll`) do zgłoszenia w zakładce **Issues**. Wtyczka pisze tam linie zaczynające się od `ViceJobsBank:`.

## Skąd mod wie, gdzie są drogi

- **Miejsca na mapie (996: sklepy, restauracje, hotele, urzędy...)** pochodzą z „GTA VI Landmarks Data” (gtadb.org,
  CC BY 4.0). Ich pozycje są przybliżone, zwykle to środek budynku.
- Podczas jazdy mod **zapamiętuje punkty dróg** co ok. 90 m (`roads.txt`, do 4000 punktów), razem z miejscem przy
  krawężniku. Gdy w promieniu 60 m od miejsca z mapy jest zapamiętana droga, cel przenosi się na nią, a klient
  czeka przy krawężniku. Im więcej jeździsz, tym lepsze są cele.
- Jeśli gra odpowiada na `PATHFIND::IS_POINT_ON_ROAD` (mod sprawdza to sam podczas jazdy), cel z mapy jest
  dodatkowo przyciągany do najbliższej jezdni.
- Gdy mod nie wie, gdzie jest chodnik, klient pojawia się obok auta po zatrzymaniu się przy celu.

## Ograniczenia

- **Wypłaty tylko w GTA VI 1.0.2.1** (wersja, którą uruchamia VODKA). Wtyczka sprawdza wersję gry i pierwsze bajty
  każdej funkcji gry, której używa; przy innych nic nie robi, a przelewy czekają.
- **Gotówka na ekranie** odświeża się czasem dopiero przy następnym zakupie (tak jak w Kerosene). Stan w telefonie
  i w menu ViceJobs jest od razu prawdziwy.
- **Postaci nie da się usunąć z Lua** (`DELETE_PED` bierze wskaźnik). Mod trzyma więc najwyżej 3 postacie i używa
  ich ponownie: po kursie postać odchodzi, a przy kolejnym zleceniu, gdy jest daleko od ciebie, staje w nowym
  miejscu. Postacie są nieśmiertelne, żeby przypadkowe potrącenie nie kończyło zlecenia.
- **Pozycja szpitala w Capri** jest przybliżona (gra nie podaje jej w danych).
- Mod działa tylko w trybie fabularnym, offline.

## Problemy

- **Nie ma ViceJobs w Lua mods.** Sprawdź, czy istnieje `mods\scripts\vicejobs\main.lua` obok `ViceMenu.asi`
  i czy ViceHook ma wersję co najmniej 0.9.0 (ViceMenu > Lua mods pokazuje błędy wczytania).
- **Klakson nic nie robi.** Sprawdź, czy siedzisz za kierownicą karetki albo żółtej taksówki. Jeśli trąbisz innym
  klawiszem niż N, zmień go w ustawieniach. Zawsze działa też **Połącz z centralą** w menu.
- **Pieniądze nie przychodzą.** Diagnostyka > Stan wtyczki bankowej mówi, co się dzieje. Przelewy nie przepadają:
  czekają, aż wtyczka zadziała.
- **Nie ma trasy GPS.** Sprawdź, czy w ustawieniach gry GPS jest włączony, i użyj Diagnostyka > Test trasy GPS.
- **„Lua mod ViceJobs turned off”.** Błąd jest w `ViceHook.log`. Mod łapie błędy natywnych funkcji, więc taki
  komunikat oznacza błąd w modzie: zgłoś go razem z logiem.
- **Klient nie wsiada.** Po 16 s mod sam przenosi go do auta (`SET_PED_INTO_VEHICLE`). Jeśli i to nie zadziała,
  kurs jedzie dalej z „wirtualnym” pasażerem.

## Pliki

W folderze `mods`: `ViceJobsBank.asi` (wtyczka wypłat). W `mods\scripts\vicejobs\`:

| Plik | Co to |
|---|---|
| `main.lua`, `manifest.ini` | Mod. |
| `places.txt` | Miejsca na mapie. Możesz dopisać własne: `x y\|nazwa\|dzielnica`. |
| `save.txt` | Plik zapisu: zarobki, liczniki, ustawienia, podjazdy szpitali, przelewy, historia. |
| `roads.txt` | Zapamiętane punkty dróg: `x y z krawężnik_x krawężnik_y`. |
| `blip.txt` | Numer znacznika w bieżącej sesji gry. |
| `bank_requests.txt` | Przelewy czekające na wtyczkę: `numer kwota bank\|cash` (pisze mod). |
| `bank_results.txt` | Dziennik wtyczki: `numer ok kwota przed po gdzie` albo `numer fail powód`. |
| `bank_status.txt` | Stan wtyczki: wersja, czas, stan, BuckMe, gotówka (co 3 s). |

## Dla twórców

- Testy offline (Lua 5.4, bez gry): `lua tools/test.lua`. Test na losowych ziarnach: `lua tools/fuzz.lua 25`.
  Atrapa gry `tools/fake-game.lua` i lista natywnych funkcji `tools/natives.lua` pochodzą z szablonu ViceHooka.
  Atrapa sprawdza nazwy i typy argumentów każdego wywołania. Testy symulują też wtyczkę wypłat (pliki `bank_*.txt`).
- Prawdziwy host Lua ViceMenu: `tools/hostcheck/run.sh` (Linux: git, g++, python3) klonuje ViceHook v0.9.0 i Lua
  5.4.7, buduje `menu/luahost.cpp` z małą podkładką `windows.h` i przeprowadza mod przez zlecenie karetki (z trasą
  GPS i wypłatą przez pliki wtyczki) i taksówki.
- Wtyczka: `bank/build.sh` (Linux) buduje `bank/build/ViceJobsBank.asi` z llvm-mingw i uruchamia test protokołu
  plików (`bank/tests/ipc_test.cpp`). `bank/src/bank_game.c` (część od pieniędzy) jest kompilowana jako C dla celu
  MSVC z asynchronicznym SEH, bo cel MinGW w clangu przyjmuje `__try`, ale niczego nim nie chroni.
- Paczki: `pwsh tools/build.ps1 -Lua lua5.4` (Windows PowerShell 5.1 też działa) tworzy w `dist\` zip moda,
  `ViceJobsBank.asi` i zip instalatora.
- Wydanie na GitHubie: wypchnij tag `vX.Y.Z` (zgodny z `version` w `mod/manifest.ini`, `VERSION` w `main.lua`
  i `kVersion` w `bank/src/plugin.cpp`). Workflow `.github/workflows/build.yml` uruchomi testy (atrapa i prawdziwy
  host), zbuduje wtyczkę i paczki i opublikuje je w Releases.
- `tools/make_places.py` odtwarza `mod/places.txt` z `data/locations.txt` Kerosene i sprawdza klucze modeli
  (MurmurHash3) z listą spawnu ViceMenu.

## Podziękowania i licencje

Licencja MIT (`LICENSE`). Wykorzystane materiały (szczegóły w `NOTICE.md`):

- [ViceHook](https://github.com/0x000NULL/vicehook) (MIT): API Lua, SDK wtyczek, szablon moda i narzędzia testowe,
  baza natywnych funkcji (ScriptHook VI NativeDB, CC BY 4.0), klucze modeli z listy spawnu.
- [Kerosene](https://github.com/ACDevkit/Kerosene) (MIT): portfel (BuckMe i gotówka), przeniesiony do C w
  `bank/src/bank_game.c`; części taksówek z plików gry; `data/locations.txt`. Kerosene korzysta z pracy
  KillianG/gta6-mod-sdk (MIT), letilav0/VISE (MIT) i metody worldsmith.
- [VISE](https://github.com/letilav0/VISE) (MIT): opis funkcji gry stawiającej waypoint.
- [gta6-runtime-hashes](https://github.com/shyncf-source/gta6-runtime-hashes): pozycje szpitali z tabeli miejsc gry.
- [GTA VI Landmarks Data](https://map.gtadb.org) (CC BY 4.0), gtadb.org i współtwórcy: miejsca na mapie, pozycja
  szpitala w Capri.

Mod nie zawiera plików gry. GTA VI to znak towarowy Take-Two Interactive. Projekt nie jest z nimi powiązany.

---

**English:** ViceJobs adds ambulance and taxi side jobs to GTA VI story mode: a ViceMenu Lua mod for ViceHook 0.9.0+
(VODKA / larp / VIctory) plus a small ViceHook plugin, `ViceJobsBank.asi`, that pays the earnings into BuckMe or
pocket cash (game build 1.0.2.1; a C port of Kerosene's wallet). Jobs set the game's waypoint, so the GPS draws the
route. Taxi jobs run only in the yellow taxis (Stanier G2 / Minivan with their TAXI parts). To install, run
`Zainstaluj ViceJobs.bat` from the installer zip. To play, honk (N) as the driver of an ambulance or a taxi. The UI is
in Polish.
