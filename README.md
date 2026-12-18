# ViceJobs

**Ambulance, taxi and tow truck side jobs for GTA VI story mode, started with the horn like in GTA V.**

[Download the latest release](https://github.com/Picerus/ViceJobs/releases/latest) · [Changelog](CHANGELOG.md) · [Report a problem](https://github.com/Picerus/ViceJobs/issues)

ViceJobs is a mod for GTA VI (Xbox Series build **1.0.2.1**) running under **VODKA** (or larp / VIctory). It runs on **ViceHook** and **ViceMenu**. Earnings go straight into the game, to your **BuckMe** account or your character's **cash**.

**This repository and its releases contain no game files, game code or game assets.** ViceJobs is not affiliated with or endorsed by Take-Two Interactive or Rockstar Games.

## Features

**Ambulance**
- Get any ambulance, sit behind the wheel and honk. Calls come only when you are not wanted.
- Dispatch sends you to a random scene within about 5 minutes of driving (road accident, shooting, street fight, collapse, fall, asthma attack and more).
- One or two injured people per call; with two, both get into the ambulance (1.5× pay).
- Every call has a scene. Road accidents happen on the road itself: the cars are really crashed and wrecked, the patient waits by the wreck and the other driver sits in their car. Other calls: wrecked cars after a crash, the car that hit a pedestrian, a fallen motorbike, frightened witnesses after a shooting, or the passer-by who called.
- The patient, a random passer-by (never a story character), limps to the ambulance, and climbs in through the open rear doors.
- Drive to the nearest hospital. At the hospital the patient gets out and walks inside.
- Every hit lowers the patient's condition. You see a short message on each change (100% → 85%), and the patient reacts with scared or angry lines.
- In an ambulance you are invisible to the police: no wanted stars at all.
- Pay is $80–250, based on speed, distance and care. You get a **2× bonus** if the patient arrives at 100%. There is no pay if the ambulance is badly damaged (25% or more).

**Taxi**
- Only real taxis count: a Stanier G2, Minivan or Vivanite with a TAXI sign on the roof, in any colour. The Taxi settings page can allow any ordinary car, and spawns a taxi for you (Minivan or Vivanite).
- The customer waits on the sidewalk 0.1–0.8 miles away, never on a highway. Every fare has a different random passer-by.
- The trip is 1–7 miles, and short trips are much more common. Both ranges and a pay multiplier (0.1×–10×) can be changed on the Taxi settings page. The destination is a roadside spot or a building, never a highway.
- The customer gets in and out with the game's animations and says a greeting.
- Collisions lower the pay, but never to zero. A fast, clean trip earns a tip.
- While you are wanted, an on-screen notice says jobs are unavailable.

**Tow truck (repossession)**
- Get into a tow truck with a hook and crane (the '80 Interstate Yankee in its tow version) and honk. Dispatch sends you to a parked car up to 5 miles away: by the roadside, in a car park, at a petrol station, a shop or a driveway. It is a random ordinary car (no taxis, ambulances or police cars).
- Hook it up and tow it to the nearest police impound lot.
- Pay depends on the distance towed and the car's damage: up to $300 for an undamaged car, nothing at 80% damage.
- Sometimes the owner is next to the car and fights for it. Sometimes they have a gun: the chance is the same for every owner, set on the Tow truck page, doubled at night and higher for expensive cars.
- The drop-off is the curb in front of the police station; you can save your own spot there (3 m radius).
- The police ignore you during the job. The Tow truck page can spawn a tow truck.

**Air ambulance (helicopter, experimental)**

- Spawn a helicopter (Air ambulance page > Spawn helicopter) or use your own, and press the horn button (in a helicopter it is the landing gear button: there is no horn). Dispatch sends you to a scene anywhere on the map (the range can be narrowed in the menu): a highway, a farm, a quarry or a landing zone you saved. An ambulance and police are already there, with the wrecks on a road call. You fly the whole way.
- Land near the scene (hovering does not count). The patient comes out beside the helicopter and climbs in. Land on the helipad of the nearest hospital (or at its entrance when none is known).
- Pay is $150-600 by distance, speed and care, x1.5 if the patient arrives at 100 %, nothing at 35 % damage.
- You land on a helipad when one is known (`helipads.txt`; helipads and landing zones saved by an older version still load, and **Export helipads** lists them). Otherwise you land at the hospital entrance. Any helicopter parked on the pad you are about to land on is removed (needs the Bank plugin).
- Paramedics fly with you (with the plugin), treat the patient at the scene and ride back. On a road call the police close the road until you leave. Some calls are critical, hospital transfers or donor-organ runs.
- **Donor Transfer and Teleport to a helipad:** Air ambulance > Teleport to a helipad puts you in a Swift on a random hospital helipad. A donor transfer has you collect a nurse with a cool box from one helipad and fly her to another hospital before the time limit; Call type on the same page can force one kind of call.
- **Air ambulance helicopter:** Spawn helicopter on the Air ambulance page spawns the Swift (the only model it offers) with its own livery parts. The game paints every helicopter in a random colour, so the colour is forced: **Colour** picks White, Yellow or Dark blue (default: any of the three; Game's own (random) turns it off). The parts lists are in `heli_colours.txt`.

**For all jobs**
- The game's own GPS route (waypoint) leads you to every target.
- A centre-screen banner, dispatch radio sound, start and end sounds, and a "mission passed" style screen when a job is done.
- **Fuel burns 5× slower** while you are on a job.
- One job per horn press: honk again for the next one. Hold the horn for 3 s to cancel.
- No job starts or ends at airports and airfields, at military sites or prisons, or on islands no road leads to (keys you have driven onto count as land). Far from everything, dispatch sends you to the nearest job.
- **13 languages**, the same as VODKA: English, Polski (Polish), Deutsch, Español, Français, Italiano, Português (Brasil), Русский, Türkçe, العربية, 한국어, 简体中文, 繁體中文. The language follows the VODKA launcher (otherwise Windows), and you can change it in the mod's settings.

## Requirements

1. Your own copy of GTA VI for Xbox Series, version **1.0.2.1**, run through **[VODKA](https://github.com/skuza-oss/vodka)** (larp and VIctory work too).
2. **[ViceHook](https://github.com/0x000NULL/vicehook/releases) 0.9.0 or newer**, which includes ViceMenu. Download the zip, extract it and run `install.bat`. ViceMenu opens in game with **F4**.

## Installation

Download the files from the [latest release](https://github.com/Picerus/ViceJobs/releases/latest) and check them against `SHA256SUMS.txt`:

```powershell
Get-FileHash -Algorithm SHA256 .\ViceJobs-*-installer.zip
```

**A. Installer (easiest).** Extract `ViceJobs-<version>-installer.zip` and double-click `Install ViceJobs.bat`. The installer finds the `mods` folder that holds `ViceMenu.asi` (beside `vodka.exe`). It copies the Lua mod and the `ViceJobsBank.asi` plugin there. If it cannot find the folder, drag your `mods` folder onto `Install ViceJobs.bat`.

**B. Manual.** Extract `vicejobs-<version>.zip` into the `mods` folder beside `vodka.exe`, and put `ViceJobsBank.asi` next to `ViceMenu.asi`. You should end up with:

```
mods\ViceMenu.asi
mods\ViceJobsBank.asi
mods\scripts\vicejobs\main.lua
mods\scripts\vicejobs\lang_en.txt   (and the other languages)
```

Start the game and press **F4** → **Lua mods**. **ViceJobs** should be listed, and a welcome note appears in the corner.

> **Updating:** close the game completely before installing and start it again afterwards. The plugin (`ViceJobsBank.asi`) loads only when the game starts. The Insert key does not replace a plugin that is already loaded. Your earnings, settings and learned roads are kept.

## How to play

| Control | What it does |
|---|---|
| **N** (horn) | In an ambulance, taxi or tow truck: turns jobs on. Dispatch sends a call after a few seconds. |
| Hold **N** 3 s | Cancels the job or ends the shift. |
| **L3** (pad) | Same as N (experimental, can be turned off). |
| **F4** | ViceMenu → Lua mods → ViceJobs: status, earnings, settings, recent jobs, diagnostics. |

1. Get into an ambulance or a taxi as the driver and honk.
2. Wait for the dispatch call. A GPS route leads you to the patient or customer.
3. Stop next to them and wait while they get in.
4. Follow the GPS route to the hospital or destination and stop there.
5. Get paid. To take another job, honk again.

If you leave the vehicle you have 45 s to get back. If you become wanted, the job is lost (police ignore you only while you carry a patient).

## Earnings

Pay goes to **BuckMe** by default (check it in the phone's BuckMe app). You can choose **cash** in the settings. The game holds at most $20,000 in cash, so anything above that goes to BuckMe.

- **Ambulance:** $80 base plus up to $60 for speed, $50 for distance and $60 for care, so $80–250 in total. A patient delivered at 100% pays 2×. There is no pay at 25% damage or more.
- **Taxi:** $10 plus $22 per mile, reduced by collisions (never below 30% of the fare), plus a tip of up to 30% for a quick, clean trip, times the pay multiplier (1× by default).
- **Tow truck:** $180 plus $40 per mile towed, up to $300, reduced by the car's damage (nothing at 80%).

Payments go through the `ViceJobsBank.asi` plugin, which uses the game's own wallet code. Every transfer has its own id and is logged, so none is paid twice, even after a crash. If the plugin is missing, the transfer waits until it is installed.

## Settings

ViceMenu → Lua mods → ViceJobs → Settings:

- **Language:** Automatic (like VODKA) or any of the 13 languages.
- **Horn key** (N, E, H, G, Q, B, Page Up) and **horn from the pad** (L3).
- **Pay to:** BuckMe or cash.
- **GPS route to the target**, **passengers as peds**, **extra pink target marker**.
- **Stopping radius at the passenger:** 5, 7 or 10 m.
- **Learn roads while driving:** see below.
- **Save the nearest hospital's drop-off here:** marks your own hospital entrance (15 m radius); away from the hospitals it adds a new medical point (a clinic) with its own drop-off.

Each job has its own page in ViceMenu → Lua mods → ViceJobs:

- **Ambulance:** scene distance (from / up to), pay multiplier, spawn an ambulance (two liveries), save your own hospital drop-off.
- **Taxi:** customer distance and fare length (from / up to), pay multiplier, fares in any ordinary car, spawn a taxi with its TAXI sign.
- **Tow truck:** car distance (from / up to), pay multiplier, armed-owner chance, spawn a tow truck (the '80 Interstate Yankee with its hook and crane), save your own impound drop-off.

## How it finds roads and sidewalks

- Destinations come from about 940 map places (shops, restaurants, hotels and more) from GTA VI Landmarks Data (gtadb.org, CC BY 4.0).
- `nogo.txt` lists the no-go zones (islands, keys, airports, airfields, military sites, prisons) built from the same map data; you can add your own.
- While you drive, the mod remembers road points and their speed. This keeps pickups and destinations off highways. The more you drive, the better the targets get.
- Before the passenger appears, the plugin asks the game for the nearest sidewalk (the same function the game uses for its pedestrians), so they wait beside the road, not on it.

## Troubleshooting

Open **ViceMenu → Lua mods → ViceJobs → Diagnostics**:

1. **Bank plugin status** should say `ready` and show your BuckMe and cash balances. "Not running" means `ViceJobsBank.asi` is not in `mods` next to `ViceMenu.asi`, or the game was not restarted after installing.
2. **Test transfer $1** should show "transfer booked" and add $1 in the BuckMe app.
3. **Banner and sound test** should show the gold "job complete" screen and play a short tune.
4. **Passenger test** shows a ped who gets in and out.

If something still does not work, choose **Save a report to ViceHook.log** and attach `ViceHook.log` (next to `ViceHook.dll`) to an [issue](https://github.com/Picerus/ViceJobs/issues).

## Building from source

- **Lua mod:** `mod/` (`main.lua`, `manifest.ini`, `places.txt`, `lang_*.txt`). Run the offline tests with Lua 5.4: `lua tools/test.lua`, plus `lua tools/fuzz.lua 25` for random seeds. `tools/hostcheck/run.sh v0.9.1` runs the mod in ViceMenu's real Lua host on Linux.
- **Plugin:** `bank/` (C and C++). Build it with [llvm-mingw](https://github.com/mstorsjo/llvm-mingw): `LLVM_MINGW=/path/to/llvm-mingw bash bank/build.sh`. The script also runs the native tests.
- **Packages:** `pwsh tools/build.ps1` makes the zips in `dist/`. Pushing a `vX.Y.Z` tag builds everything on GitHub Actions and publishes a release.
- **Translations:** the mod's text is English in `mod/main.lua`; each `mod/lang_<code>.txt` line is the English text, a tab, then the translation. Keep `%s`, `%d` and `%.1f` in the same order. Corrections are welcome as pull requests.

## Credits and licenses

ViceJobs is MIT licensed (see [LICENSE](LICENSE)). It builds on the work of others, listed in full in [NOTICE.md](NOTICE.md):

- [ViceHook](https://github.com/0x000NULL/vicehook) (MIT): plugin SDK, Lua host and test template.
- [Kerosene](https://github.com/ACDevkit/Kerosene) (MIT): the wallet code ported for payouts, and the fuel and vehicle part research.
- [VISE](https://github.com/letilav0/VISE) (MIT): native research (waypoint, speech, fuel).
- [gta6-runtime-hashes](https://github.com/shyncf-source/gta6-runtime-hashes): hospital positions and speech contexts.
- GTA VI Landmarks Data by [gtadb.org](https://map.gtadb.org) (CC BY 4.0): map places.
- [VODKA](https://github.com/skuza-oss/vodka) by skuza: the list of languages.

GTA VI and Grand Theft Auto are trademarks of Take-Two Interactive Software.
