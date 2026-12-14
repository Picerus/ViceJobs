# ViceJobs

**Praca w karetce i taksówce w trybie fabularnym GTA VI. Zlecenia włączasz klaksonem, jak w GTA V.**

[Pobierz najnowsze wydanie](https://github.com/picerusonix-cmd/ViceJobs/releases/latest) · [Zmiany](CHANGELOG.md) · [English](README.md) · [Zgłoś problem](https://github.com/picerusonix-cmd/ViceJobs/issues)

ViceJobs to mod do GTA VI (Xbox Series, wersja **1.0.2.1**) uruchamianej przez **VODKA** (albo larp / VIctory). Działa na **ViceHook** i **ViceMenu**. Zarobki trafiają prosto do gry: na konto **BuckMe** albo do **gotówki** postaci.

**Repozytorium i wydania nie zawierają plików, kodu ani zasobów gry.** ViceJobs nie jest związany z Take-Two Interactive ani Rockstar Games.

## Co robi

**Karetka**
- Zdobądź dowolną karetkę, usiądź za kierownicą i zatrąb. Zgłoszenia przychodzą, tylko gdy nie jesteś poszukiwany.
- Centrala wysyła cię do zdarzenia do ok. 5 minut jazdy: wypadek, zasłabnięcie, upadek, atak astmy i inne.
- Na miejscu czeka losowy przechodzień (nigdy postać z fabuły). Podchodzi do karetki i wsiada od tyłu, z animacjami gry.
- Jedź do najbliższego szpitala. Tam pacjent wysiada i wchodzi do środka.
- Każde uderzenie obniża stan pacjenta. Przy każdej zmianie dostajesz krótki komunikat (100% → 85%), a pacjent krzyczy przestraszony albo zdenerwowany.
- Gdy wieziesz pacjenta, policja cię ignoruje.
- Zapłata wynosi 200–500 $ i zależy od szybkości, dystansu i ostrożności. Za pacjenta dowiezionego w 100% dostajesz **premię x2**. Przy mocno uszkodzonej karetce (od 25%) zapłaty nie ma.

**Taksówka**
- Liczą się tylko prawdziwe taksówki: Stanier G2, Minivan albo Vivanite z szyldem TAXI na dachu, w dowolnym kolorze.
- Klient czeka na chodniku 0,1–0,8 mili od ciebie, nigdy przy autostradzie. Przy każdym kursie to inna, losowa postać.
- Kurs ma 1–7 mil, a krótkie zdarzają się dużo częściej. Cel jest przy drodze albo pod budynkiem, nigdy na autostradzie.
- Klient wsiada i wysiada z animacjami gry i wita się.
- Stłuczki obniżają zapłatę, ale nigdy do zera. Za szybki kurs bez stłuczek dostajesz napiwek.
- Gdy jesteś poszukiwany, na ekranie stoi napis, że zlecenia nie działają.

**W obu pracach**
- Do każdego celu prowadzi trasa GPS gry (waypoint). Mod nie podaje kierunków tekstem.
- Napis na środku ekranu, dźwięk radia z centrali, dźwięki początku i końca zlecenia oraz ekran jak po ukończeniu misji.
- **Na zleceniu paliwo schodzi 5 razy wolniej.**
- Jedno zlecenie na jeden klakson: po kolejne zatrąb jeszcze raz. Przytrzymanie klaksonu przez 3 s anuluje zlecenie.
- **13 języków**, tyle co VODKA: English, Polski, Deutsch, Español, Français, Italiano, Português (Brasil), Русский, Türkçe, العربية, 한국어, 简体中文, 繁體中文. Język ustawia się jak w launcherze VODKA (a gdy tam go nie ma, jak w Windows). Możesz go zmienić w ustawieniach moda.

## Wymagania

1. Twoja kopia GTA VI na Xbox Series w wersji **1.0.2.1**, uruchamiana przez **[VODKA](https://github.com/skuza-oss/vodka)** (larp i VIctory też działają).
2. **[ViceHook](https://github.com/0x000NULL/vicehook/releases) 0.9.0 lub nowszy** z ViceMenu. Pobierz zip, rozpakuj i uruchom `install.bat`. W grze ViceMenu otwierasz klawiszem **F4**.

## Instalacja

Pobierz pliki z [najnowszego wydania](https://github.com/picerusonix-cmd/ViceJobs/releases/latest). Możesz je sprawdzić z `SHA256SUMS.txt`:

```powershell
Get-FileHash -Algorithm SHA256 .\ViceJobs-*-installer.zip
```

**A. Instalator (najprościej).** Rozpakuj `ViceJobs-<wersja>-installer.zip` i kliknij dwukrotnie `Install ViceJobs.bat`. Instalator sam znajdzie folder `mods` z plikiem `ViceMenu.asi` (obok `vodka.exe`) i skopiuje tam mod oraz wtyczkę `ViceJobsBank.asi`. Jeśli go nie znajdzie, przeciągnij folder `mods` na `Install ViceJobs.bat`.

**B. Ręcznie.** Rozpakuj `vicejobs-<wersja>.zip` do folderu `mods` obok `vodka.exe`, a `ViceJobsBank.asi` połóż obok `ViceMenu.asi`. Powinno być:

```
mods\ViceMenu.asi
mods\ViceJobsBank.asi
mods\scripts\vicejobs\main.lua
mods\scripts\vicejobs\lang_en.txt   (i pozostałe języki)
```

Uruchom grę i wciśnij **F4** → **Lua mods**. Na liście powinien być **ViceJobs**, a w rogu ekranu pojawi się powitanie.

> **Aktualizacja:** przed instalacją zamknij grę całkowicie, a potem uruchom ją ponownie. Wtyczka `ViceJobsBank.asi` wczytuje się tylko przy starcie gry, a klawisz Insert nie podmienia już wczytanej wtyczki. Zarobki, ustawienia i zapamiętane drogi zostają.

## Jak grać

| Klawisz | Co robi |
|---|---|
| **N** (klakson) | W karetce albo taksówce włącza zlecenia. Po kilku sekundach przychodzi zgłoszenie. |
| **N** przytrzymane 3 s | Anuluje zlecenie albo kończy dyżur. |
| **L3** (pad) | To samo co N (eksperymentalne, można wyłączyć). |
| **F4** | ViceMenu → Lua mods → ViceJobs: status, zarobki, ustawienia, ostatnie zlecenia, diagnostyka. |

1. Wsiądź do karetki albo taksówki jako kierowca i zatrąb.
2. Poczekaj na zgłoszenie. Trasa GPS zaprowadzi cię do rannego albo klienta.
3. Zatrzymaj się obok i poczekaj, aż wsiądzie.
4. Jedź trasą GPS do szpitala albo celu i zatrzymaj się na miejscu.
5. Odbierz zapłatę. Po kolejne zlecenie zatrąb jeszcze raz.

Po wyjściu z pojazdu masz 45 s na powrót. Jeśli zaczną cię ścigać, zlecenie przepada. Jedyny wyjątek to przewóz pacjenta: wtedy policja cię ignoruje.

## Zarobki

Domyślnie zapłata idzie na **BuckMe** (sprawdzisz ją w aplikacji BuckMe w telefonie). W ustawieniach możesz wybrać **gotówkę**. Gra trzyma w portfelu najwyżej 20 000 $, więc nadwyżka idzie na BuckMe.

- **Karetka:** 200 $ podstawy plus do 110 $ za szybkość, 90 $ za dystans i 100 $ za ostrożność, razem 200–500 $. Za pacjenta dowiezionego w 100% płacą podwójnie. Od 25% uszkodzeń zapłaty nie ma.
- **Taksówka:** 10 $ plus 22 $ za milę. Stłuczki obniżają zapłatę, ale nigdy poniżej 30% taryfy. Za szybki kurs bez stłuczek dochodzi napiwek do 30%.

Wypłaty idą przez wtyczkę `ViceJobsBank.asi`, która korzysta z kodu portfela samej gry. Każdy przelew ma własny numer i wpis w dzienniku, więc żaden nie wyjdzie dwa razy, nawet po awarii. Bez wtyczki przelew czeka, aż ją zainstalujesz.

## Ustawienia

ViceMenu → Lua mods → ViceJobs → Ustawienia:

- **Język / Language:** automatycznie (jak VODKA) albo jeden z 13 języków.
- **Klawisz klaksonu** (N, E, H, G, Q, B, Page Up) i **klakson z pada** (L3).
- **Wypłata na:** BuckMe albo gotówka.
- **Trasa GPS do celu**, **pasażerowie jako postacie**, **dodatkowy różowy znacznik celu**.
- **Promień zatrzymania przy pasażerze:** 5, 7 albo 10 m.
- **Zapamiętuj drogi podczas jazdy:** opis niżej.
- **Zapisz tu podjazd najbliższego szpitala:** zapisuje twój własny podjazd pod szpital (promień 15 m).

## Skąd mod wie, gdzie są drogi i chodniki

- Cele to ok. 1000 miejsc z mapy (sklepy, restauracje, hotele i inne) z GTA VI Landmarks Data (gtadb.org, CC BY 4.0).
- Podczas jazdy mod zapamiętuje punkty dróg i prędkość, z jaką po nich jedziesz. Dzięki temu klienci i cele omijają autostrady. Im więcej jeździsz, tym lepsze cele.
- Zanim postać się pojawi, wtyczka pyta grę o najbliższy chodnik (tą samą funkcją, której gra używa dla przechodniów). Dzięki temu postać czeka obok jezdni, a nie na niej.

## Gdy coś nie działa

Wejdź w **ViceMenu → Lua mods → ViceJobs → Diagnostyka**:

1. **Stan wtyczki bankowej** powinien pokazywać `ready` i stan BuckMe oraz gotówki. Komunikat „nie działa” znaczy, że `ViceJobsBank.asi` nie leży w `mods` obok `ViceMenu.asi` albo gra nie była uruchomiona ponownie po instalacji.
2. **Przelew testowy $1** powinien dać komunikat o zaksięgowaniu i dodać 1 $ w aplikacji BuckMe.
3. **Test napisu i dźwięku** powinien pokazać złoty ekran „zlecenie wykonane” i zagrać krótką melodię.
4. **Test pasażera** pokazuje postać, która wsiada i wysiada.

Jeśli dalej coś nie działa, wybierz **Zapisz raport do ViceHook.log** i dołącz plik `ViceHook.log` (leży obok `ViceHook.dll`) do [zgłoszenia](https://github.com/picerusonix-cmd/ViceJobs/issues).

## Budowanie i tłumaczenia

Opis budowania jest w [README po angielsku](README.md#building-from-source). Tłumaczenia leżą w `mod/lang_<kod>.txt`: każdy wiersz to tekst polski, tabulator i tłumaczenie. `%s`, `%d` i `%.1f` muszą zostać w tej samej kolejności. Poprawki tłumaczeń możesz zgłaszać przez pull request.

## Autorzy i licencje

ViceJobs jest na licencji MIT ([LICENSE](LICENSE)). Korzysta z pracy innych, wymienionych w [NOTICE.md](NOTICE.md): ViceHook, Kerosene, VISE, gta6-runtime-hashes, GTA VI Landmarks Data (gtadb.org) i VODKA.

GTA VI i Grand Theft Auto są znakami towarowymi Take-Two Interactive Software.
