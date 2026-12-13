# ViceJobs: karetka i taksówka w GTA VI

Mod dodaje do trybu fabularnego GTA VI dwie prace dorywcze, uruchamiane klaksonem jak w GTA V:

- **Kierowca karetki.** Zdobądź karetkę (jakkolwiek), nie bądź poszukiwany, zatrąb za kierownicą. Centrala wysyła
  cię do zdarzenia (wypadek, zasłabnięcie...) nie dalej niż ok. 5 minut jazdy. Zabierz rannego i zawieź go do
  najbliższego szpitala. Zapłata **200-500 $** zależy od szybkości, dystansu i stanu pacjenta. Przy znacznych
  uszkodzeniach karetki (od 25 %) zapłaty nie ma.
- **Taksówkarz.** Zatrąb w taksówce. Centrala pokazuje klienta na mapie. Zatrzymaj się obok niego (domyślnie do 7 m),
  poczekaj, aż wsiądzie, i zawieź go w losowe miejsce przy drodze, **1-7 mil** dalej. Zapłata: taryfa za milę
  i napiwek za szybki, bezpieczny kurs.
- Kierowca ciężarówki będzie w kolejnej wersji.

To mod Lua dla **ViceMenu** (część **ViceHook 0.9.0+**). Działa pod **VODKA**, larp i VIctory. Nie trzeba niczego
kompilować, a mod działa w piaskownicy ViceHooka: nie ma dostępu do plików poza swoim folderem ani do systemu.

> Mod jest w wersji **0.1.0** i nie był jeszcze sprawdzony w grze. Logika jest przetestowana offline: 36 testów
> na atrapie gry ViceHooka, przebiegi z losowymi ziarnami oraz pełne zlecenia w prawdziwym hoście Lua z ViceMenu
> (ViceHook v0.9.0). Część funkcji gry (wsiadanie postaci, znacznik na mapie, klakson z pada) trzeba jednak potwierdzić
> w grze: zobacz [Pierwsze uruchomienie](#pierwsze-uruchomienie-co-sprawdzić).

## Wymagania

1. Twoja kopia GTA VI (Xbox Series) uruchamiana przez **VODKA** (albo larp / VIctory).
2. **ViceHook 0.9.0 lub nowszy** z ViceMenu: <https://github.com/0x000NULL/vicehook/releases>. Pobierz zip,
   rozpakuj i uruchom `install.bat`. Instalator wgra `ViceHook.dll` i `ViceMenu.asi` do folderu `mods` obok
   `vodka.exe`. W grze ViceMenu otwiera się klawiszem **F4**.

## Instalacja

Pobierz pliki z zakładki **Releases** tego repozytorium. Wybierz jeden sposób:

**A. Instalator (najprościej).** Pobierz `ViceJobs-0.1.0-instalator.zip`, rozpakuj i kliknij dwukrotnie
`Zainstaluj ViceJobs.bat`. Instalator sam znajdzie folder `mods` z `ViceMenu.asi` (VODKA, larp, VIctory).
Jeśli go nie znajdzie, przeciągnij folder `mods` (obok `vodka.exe`) na `Zainstaluj ViceJobs.bat`.

**B. Instalator ViceHooka.** Pobierz `vicejobs-0.1.0.zip` i w folderze ViceHooka uruchom:

```
install.bat -Mod C:\sciezka\do\vicejobs-0.1.0.zip
```

**C. Ręcznie.** Rozpakuj `vicejobs-0.1.0.zip` do folderu `mods` obok `vodka.exe` (tam, gdzie leży `ViceMenu.asi`).
Powinien powstać plik `mods\scripts\vicejobs\main.lua`.

Sprawdzenie: uruchom grę, wciśnij **F4** i wejdź w **Lua mods**. Powinien być tam **ViceJobs**. Jeśli gra już
działała, wybierz **Lua mods > Reload Lua mods**. Po wczytaniu w rogu ekranu pojawi się powitanie ViceJobs.

Aktualizacja wygląda tak samo. Twoje zarobki, ustawienia i zapamiętane drogi (`save.txt`, `roads.txt`) zostają.

## Jak grać

| Klawisz | Co robi |
|---|---|
| **N** | Klakson (domyślny w VODKA). Bez zlecenia łączy z centralą, w trakcie zlecenia mówi, dokąd jechać. |
| **L3** (pad) | To samo co N. Funkcja eksperymentalna: patrz niżej. |
| **Page Down** | Anuluje zlecenie. |
| **F4** | ViceMenu > Lua mods > ViceJobs: status, konto, ustawienia, historia, diagnostyka. |

**Karetka**

1. Wsiądź do karetki jako kierowca (modele `ambulance` i `ambulance2`) i zatrąb.
2. Centrala podaje rodzaj zdarzenia, miejsce, odległość i limit czasu. Różowy znacznik pokazuje miejsce na mapie.
3. Przy zdarzeniu czeka ranny. Zatrzymaj się przy nim, a on wsiądzie z tyłu.
4. Jedź do najbliższego szpitala (znacznik się przesunie). Jedź ostrożnie: każde uderzenie obniża stan pacjenta.
   Gdy spadnie do 0 %, pacjent umiera.
5. Zatrzymaj się przy szpitalu. Pacjent wysiada, a ty dostajesz zapłatę.

**Taksówka**

1. Przy pierwszym kursie wsiądź do taksówki i w menu wybierz **Ustawienia > To auto jest taksówką**. Mod nie zna
   jeszcze nazwy modelu taksówki w GTA VI. Możesz też włączyć **Taksówka: każdy samochód**.
2. Zatrąb. Klient pojawi się na mapie, kilkaset metrów od ciebie.
3. Zatrzymaj się obok klienta, w promieniu ustawionym w menu (5, 7 albo 10 m), i poczekaj, aż wsiądzie.
4. Zawieź go do celu (1-7 mil, zawsze przy drodze) i zatrzymaj się. Zapłata przychodzi od razu.

W obu pracach:

- gdy jesteś poszukiwany, centrala nie daje zleceń, a trwające zlecenie przepada (jak w GTA V);
- jeśli wysiądziesz z pojazdu, masz 45 s na powrót za kierownicę;
- na dojazd do rannego albo klienta jest limit czasu (podany w komunikacie), a kurs taksówką też ma swój limit.

## Zarobki

Zarobki trafiają na **konto ViceJobs**, widoczne w menu. Mod nie dopisuje gotówki do portfela postaci, bo API Lua
ViceHooka tego nie pozwala (szczegóły w [Ograniczeniach](#ograniczenia)).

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

## Ustawienia

ViceMenu > Lua mods > ViceJobs > Ustawienia:

- **Klawisz klaksonu:** N, E, H, G, Q, B albo Page Up. Ustaw ten, którym trąbisz w grze.
- **Klakson z pada (L3, eksperymentalne):** wykrywanie przez `PAD::IS_CONTROL_JUST_PRESSED(0, joaat("INPUT_VEH_HORN"))`.
  Jeśli nie działa, używaj klawisza albo pozycji menu **Połącz z centralą**.
- **Taksówka: każdy samochód:** każde auto może wozić klientów.
- **Pasażerowie jako postacie:** gdy wyłączone, ranni i klienci są „wirtualni” (wsiadają po 2,5 s postoju).
- **Znacznik celu na mapie.**
- **Przypominanie trasy:** co 8, 15 albo 30 s komunikat z odległością i kierunkiem do celu.
- **Promień zatrzymania przy pasażerze:** 5, 7 albo 10 m.
- **Zapamiętuj drogi podczas jazdy:** patrz [Skąd mod wie, gdzie są drogi](#skąd-mod-wie-gdzie-są-drogi).
- **To auto jest / nie jest taksówką.**
- **Zapisz tu podjazd najbliższego szpitala:** stań przy wejściu na izbę przyjęć i zapisz to miejsce. Od tej pory
  karetka musi się zatrzymać w promieniu 15 m od niego (zamiast 35 m od przybliżonej pozycji).

## Pierwsze uruchomienie: co sprawdzić

Wejdź w **ViceMenu > Lua mods > ViceJobs > Diagnostyka**:

1. **Pojazd: model i stan**, w karetce. Powinno być `Model ambulance`, `rodzaj: amb`, `kierowca: tak` i zdrowie
   większe od 0. Uderz w coś i sprawdź jeszcze raz: zdrowie albo karoseria powinny spaść (od tego zależą zapłaty).
2. **Test znacznika (30 s)**. Na mapie i minimapie, 30 m przed tobą, powinien pojawić się różowy znacznik, który po
   30 s znika. Jeśli nie znika, napisz o tym (mod chowa go, zmniejszając skalę do 0).
3. **Test pasażera**, w aucie z wolnymi miejscami. Obok auta pojawia się postać, wsiada, a po 6 s wysiada.
   Komunikat podaje, czy weszła sama (`TASK_ENTER_VEHICLE działa`), czy trzeba ją było przenieść.
4. **Czy tu jest droga?**, na jezdni. Po kilku minutach jazdy pole „test dróg” powinno mieć stan `works`.
5. Klakson: zatrąb klawiszem N i (jeśli masz) przyciskiem L3 na padzie.

Jeśli coś nie działa, wybierz **Zapisz raport do ViceHook.log** i dołącz plik `ViceHook.log` (leży obok
`ViceHook.dll`) do zgłoszenia w zakładce **Issues**.

## Skąd mod wie, gdzie są drogi

- **Szpitale (9)** i **miejsca na mapie (996: sklepy, restauracje, hotele, urzędy...)** pochodzą z „GTA VI
  Landmarks Data” (gtadb.org, CC BY 4.0). Ich pozycje są przybliżone, zwykle to środek budynku.
- Podczas jazdy mod **zapamiętuje punkty dróg** co ok. 90 m (`roads.txt`, do 4000 punktów), razem z miejscem przy
  krawężniku. Gdy w promieniu 60 m od miejsca z mapy jest zapamiętana droga, cel przenosi się na nią, a klient
  czeka przy krawężniku. Im więcej jeździsz, tym lepsze są cele.
- Jeśli gra odpowiada na `PATHFIND::IS_POINT_ON_ROAD` (mod sprawdza to sam podczas jazdy), cel z mapy jest
  dodatkowo przyciągany do najbliższej jezdni.
- Gdy mod nie wie, gdzie jest chodnik, klient pojawia się obok auta po zatrzymaniu się przy celu.

## Ograniczenia

- **Brak trasy GPS.** W bazie natywnych funkcji GTA VI nie ma znanej funkcji wyznaczającej trasę ani stawiającej
  waypoint. Mod pokazuje znacznik celu na mapie i przypomina odległość oraz kierunek („1,2 km, przed tobą w prawo
  (północny wschód)”). Trasę możesz wyznaczyć sam, stawiając waypoint na znaczniku.
- **Zapłata nie trafia do portfela w grze.** Gotówka w GTA VI jest przedmiotem w ekwipunku i nie ma natywnej funkcji,
  która by ją dodawała. Projekty, które to potrafią (Kerosene, VI Menu), robią to kodem C++ na adresach pamięci
  konkretnej wersji gry, a z Lua to niemożliwe. Mod liczy zarobki na własnym koncie.
- **Postaci nie da się usunąć z Lua** (`DELETE_PED` bierze wskaźnik). Mod trzyma więc najwyżej 3 postacie i używa
  ich ponownie: po kursie postać odchodzi, a przy kolejnym zleceniu, gdy jest daleko od ciebie, staje w nowym
  miejscu. Postacie są nieśmiertelne, żeby przypadkowe potrącenie nie kończyło zlecenia.
- **Pozycje szpitali są przybliżone.** Popraw je przez „Zapisz tu podjazd najbliższego szpitala”.
- **Model taksówki** trzeba oznaczyć samemu (patrz [Jak grać](#jak-grać)).
- Mod działa tylko w trybie fabularnym, offline.

## Problemy

- **Nie ma ViceJobs w Lua mods.** Sprawdź, czy istnieje `mods\scripts\vicejobs\main.lua` obok `ViceMenu.asi`
  i czy ViceHook ma wersję co najmniej 0.9.0 (ViceMenu > Lua mods pokazuje błędy wczytania).
- **Klakson nic nie robi.** Sprawdź, czy siedzisz za kierownicą karetki albo oznaczonej taksówki. Jeśli trąbisz
  innym klawiszem niż N, zmień go w ustawieniach. Zawsze działa też **Połącz z centralą** w menu.
- **„Lua mod ViceJobs turned off”.** Błąd jest w `ViceHook.log`. Mod łapie błędy natywnych funkcji, więc taki
  komunikat oznacza błąd w modzie: zgłoś go razem z logiem.
- **Klient nie wsiada.** Po 16 s mod sam przenosi go do auta (`SET_PED_INTO_VEHICLE`). Jeśli i to nie zadziała,
  kurs jedzie dalej z „wirtualnym” pasażerem.

## Pliki

W `mods\scripts\vicejobs\`:

| Plik | Co to |
|---|---|
| `main.lua`, `manifest.ini` | Mod. |
| `places.txt` | Miejsca na mapie. Możesz dopisać własne: `x y\|nazwa\|dzielnica`. |
| `save.txt` | Plik zapisu: konto, liczniki, ustawienia, modele taksówek, poprawione szpitale, historia. |
| `roads.txt` | Zapamiętane punkty dróg: `x y z krawężnik_x krawężnik_y`. |
| `blip.txt` | Numer znacznika w bieżącej sesji gry. |

## Dla twórców

- Testy offline (Lua 5.4, bez gry): `lua tools/test.lua`. Test na losowych ziarnach: `lua tools/fuzz.lua 25`.
  Atrapa gry `tools/fake-game.lua` i lista natywnych funkcji `tools/natives.lua` pochodzą z szablonu ViceHooka.
  Atrapa sprawdza nazwy i typy argumentów każdego wywołania.
- Prawdziwy host Lua ViceMenu: `tools/hostcheck/run.sh` (Linux: git, g++, python3) klonuje ViceHook v0.9.0 i Lua
  5.4.7, buduje `menu/luahost.cpp` z małą podkładką `windows.h` i przeprowadza mod przez zlecenie karetki i taksówki.
- Paczki: `pwsh tools/build.ps1 -Lua lua5.4` (Windows PowerShell 5.1 też działa) tworzy w `dist\` zip moda
  i zip instalatora.
- Wydanie na GitHubie: wypchnij tag `vX.Y.Z` (zgodny z `version` w `mod/manifest.ini` i `VERSION` w `main.lua`).
  Workflow `.github/workflows/build.yml` uruchomi testy (atrapa i prawdziwy host), zbuduje paczki i opublikuje je
  w Releases.
- `tools/make_places.py` odtwarza `mod/places.txt` z `data/locations.txt` Kerosene i sprawdza klucze modeli
  (MurmurHash3) z listą spawnu ViceMenu.

## Podziękowania i licencje

Licencja MIT (`LICENSE`). Wykorzystane materiały (szczegóły w `NOTICE.md`):

- [ViceHook](https://github.com/0x000NULL/vicehook) (MIT): API Lua, szablon moda i narzędzia testowe, baza
  natywnych funkcji (ScriptHook VI NativeDB, CC BY 4.0), klucze modeli z listy spawnu.
- [GTA VI Landmarks Data](https://map.gtadb.org) (CC BY 4.0), gtadb.org i współtwórcy: pozycje szpitali i miejsc,
  przez `data/locations.txt` z [Kerosene](https://github.com/ACDevkit/Kerosene) (MIT).
- Kerosene i ViceHook: wiedza o stylach znaczników, numeracji miejsc w pojazdach i wysiadaniu postaci.

Mod nie zawiera plików gry. GTA VI to znak towarowy Take-Two Interactive. Projekt nie jest z nimi powiązany.

---

**English:** ViceJobs adds ambulance and taxi side jobs to GTA VI story mode. It is a ViceMenu Lua mod for
ViceHook 0.9.0+ (VODKA / larp / VIctory). To install, run `Zainstaluj ViceJobs.bat` from the installer zip, or use
ViceHook's `install.bat -Mod vicejobs-X.Y.Z.zip`. To play, honk (N) as the driver of an ambulance or a marked taxi.
The UI is in Polish.
