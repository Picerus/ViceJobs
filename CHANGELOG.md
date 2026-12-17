# Changelog

## 0.7.2

- Fixed: after "Reload Lua mods" during a game, banners, sounds and payouts' messages could stop until a restart
  (the plugin still waited for numbers from the session before). The plugin now notices when ViceJobs starts its
  numbers over.

## 0.7.1

- Fixed: after a long game session, the next one showed no banners and played no sounds (ViceJobs numbered its
  commands to the plugin from zero again, and the plugin skipped them as old). The numbers now go on.

## 0.7.0

- **Ambulance:** one or two injured people per call; with two, both limp to the ambulance, ride in the back and get
  out at the hospital (1.5x pay), and both get out when the job is cancelled. Only the back door opens (door 3).
  No idle witnesses. Calls never start inside a building: the road next to the place must be known.
- **Invisible to the police in an ambulance:** no wanted stars at all while you sit in one; normal again when you
  get out.
- **Medical points:** "Save drop-off here" away from the hospitals adds your own medical point (a clinic), where
  patients can be taken.
- **Tow truck:** save your own impound drop-off (3 m radius) at a police station. Versions fixed: the crane stays
  on every version. Armed owners: the same chance for every owner (menu), doubled at night, higher for expensive cars.
- **Jobs anywhere:** far from everything (an island, the countryside) dispatch sends you to the nearest job instead
  of "no calls". Islands and keys a road leads to (ones you have driven onto) are open for jobs; airports, military
  sites, prisons and islands with no road stay closed.
- Ambulance spawn: two liveries (the repeats and the fire rescue one are gone). Taxi spawn: Minivan and Vivanite
  (the game has no working taxi body for the Stanier); real Stanier taxis in the city still count.
- Peds and scenes appear farther away, before you can see them.

## 0.5.5

- **New job: tow truck (repossession).** Honk in a tow truck: dispatch sends you to a parked car up to 5 miles away
  (roadside, car parks, petrol stations, shops, driveways), a random ordinary car. Hook it up and tow it to the nearest
  police impound lot. Pay by the distance towed and the car's damage: up to $300 undamaged, nothing at 80 %. Sometimes
  the owner is there and fights for the car. The police ignore you during the job.
- **No-go zones** for every job: islands and keys, airports and airfields, military sites and prisons
  (`mod/nogo.txt`, made from the map data).
- **Ambulance:** every call has a scene next to the patient (wrecked cars after a crash, the car that hit a
  pedestrian, a fallen motorbike, frightened witnesses after a shooting, the passer-by who called); the patient limps;
  they walk to the open rear doors and climb in at the back, and get out there at the hospital. Pay lowered to
  $80-250 (x2 at 100 %).
- **Taxi settings page:** customer distance and fare length ranges, a pay multiplier (0.1x-10x), fares in any
  ordinary car, and spawning a taxi with its TAXI sign.
- Separate Ambulance, Taxi and Tow truck pages, each with its distance range, a pay multiplier (0.1x-10x) and a
  spawn button. The tow truck is the '80 Interstate Yankee with its tow hook and crane (the game's Towing part);
  only that version counts for tow jobs.
- Road accidents (crash, hit, motorbike) happen on the road itself: the second car is driven into the first (real
  dents), both are wrecked (broken doors, burst tyres, smoke), the patient waits by the wreck and the other driver
  sits in their car or stands next to it.
- Shorter menu texts; long info lines wrap onto the next line so nothing runs out of the ViceMenu window.
- Vehicle versions: the Ambulance, Taxi and Tow truck pages choose which version a spawn uses (the game's presets:
  ambulance liveries, Stanier / Minivan taxis, the tow truck's versions); choosing one also changes the vehicle you
  sit in. Taxi spawns no longer get two roof signs.
- The ambulance opens only its back doors; Diagnostics has a door test. The patient limps (injury level, slow walk).
- Tow jobs only where the road is known; the car is parked at the curb next to the sidewalk the game gives (never in
  the lane). Tow truck versions without the plain truck and repeats. Taxi versions applied once the car is loaded.
- Car owners: a chance that the owner has a gun, the same for every owner, set on the Tow truck page (8 % in the
  day by default), twice as high at night and 1.5x for an expensive car.
- Versions keep the body: a version takes off the parts it does not list (the body too, so the Stanier taxi was
  only wheels); the mod puts them back and then the version's own parts again.
- Impound drop-off on the curb in front of the police station, 12 m radius.
- Taxi customer 0.1-0.6 miles by default. Menu lines stay one line each (cut to fit).
- All new text in the 13 languages.

## 0.4.0

- **13 languages**, the same as VODKA: English, Polski, Deutsch, Español, Français, Italiano, Português (Brasil),
  Русский, Türkçe, العربية, 한국어, 简体中文, 繁體中文. The language follows the VODKA launcher (otherwise Windows) and
  can be changed in Settings → Language. Translations live in `mod/lang_<code>.txt`.
- Sounds at half volume.
- The repository, README, installer (`Install ViceJobs.bat`) and code are in English. Releases include
  `SHA256SUMS.txt`.

## 0.3.4

- The customer stands on the sidewalk: the plugin asks the game for the nearest pavement (GET_SAFE_COORD_FOR_PED,
  pavement only). Without an answer the ped stands 1.5 m farther from the curb than before.
- The job-complete banner is 20% smaller and higher on the screen.
- On duty, fuel burns 5 times slower (plugin, using the fuel natives as Kerosene does).
- Taxi: customer 0.1-0.8 miles away, fare 1-7 miles (short ones much more often).
- After a job ends, the next one comes only after another honk.

## 0.3.3

- New radio sound when jobs are turned on.
- Wanted behind the wheel of a taxi: a standing notice that jobs are unavailable.

## 0.3.2 (2026-12-14)

- Every job has a new ped of a random model (different from the last one); the plugin deletes old ones far from the
  player.
- Taxi: customer 0.2-1 miles from the taxi; fare 2-10 miles, shorter ones more often.
- A sound when the customer gets in; after a job a "mission passed" style screen (full-width band, gold title, amount,
  flash).

## 0.3.1 (2026-12-14)

- Peds were invisible: the game creates them hidden (IS_ENTITY_VISIBLE: false). The mod now shows them
  (SET_ENTITY_VISIBLE) and checks every second that they stay visible.
- Highways: learned roads driven faster than 86 km/h are marked as highways (also points saved by older versions), so
  they are no longer pickups or fare destinations.

## 0.3.0 (2026-12-14)

- **Duty:** the horn in an ambulance or taxi turns jobs on (centre-screen banner); calls come by themselves after a
  few seconds. **Holding the horn for 3 s** cancels the job and ends the duty (no more Page Down).
- **Dispatch radio:** each call comes with a radio sound and a dispatch box at the top of the screen.
- **Peds:** random passers-by (no story characters). The patient and the customer wait at the target, by the road but
  off it, with the waypoint on them; they get in by themselves (the patient through the ambulance's rear doors), get
  out on arrival and walk to the hospital or building. More ViceHook.log entries when a ped does not appear.
- **Completion:** a "JOB COMPLETE" banner with the amount, a screen flash and a sound; ambulance: **x2 bonus** for a
  patient delivered at 100%. Every cancellation shows its reason.
- **No route messages** (the minimap is enough). A message only when the patient's condition changes (e.g. 100% → 85%).
- **Ambulance with sirens:** during a job the police ignore the player (like "Police ignore you").
- **Collisions:** the patient loses condition, the passenger screams or swears (game voices, through the game's
  speech function).
- **Taxi:** collisions lower the pay (at most to 30%, never to zero); customer at most 0.8 miles from the taxi;
  customer and destination never by a highway (roads learned above 86 km/h); destination at a building or the roadside.
  Any taxi colour, as long as it has the TAXI sign.
- Plugin 0.3.0 (banners, sounds, voice, horn): the fx.txt and input.txt files.

## 0.2.1 (2026-12-14)

- The ViceJobsBank plugin no longer touches game code during startup and loading: it waits until the character has
  been in the world (no faded screen, no character switch) for 20 s straight. Balances are read every 15 s instead of
  every 3 s. Version 0.2.0 read the balance from the first seconds of startup, which could crash the game (0x80000003)
  while loading.

## 0.2.0 (2026-12-13)

- **Earnings go into the game:** to BuckMe (the phone's banking app) or cash, chosen in the settings. A new plugin,
  `ViceJobsBank.asi`, does this (Kerosene's wallet ported to C, GTA VI 1.0.2.1 only). The mod passes it transfers
  through the `bank_*.txt` files; the plugin's journal makes sure none goes out twice. Transfers wait while the plugin
  is not running, and failed ones can be retried. Cash above $20,000 (the game's limit) goes to BuckMe.
- **GPS route:** a job sets the game's waypoint (`HUD::_SET_NEW_WAYPOINT_AT_COORD`) and the game plans the route. The
  waypoint goes after the job; the player's own point is left alone.
- **Real taxis only:** fares work in a Stanier G2 or Minivan (also Vivanite) with TAXI parts from the game files.
  Marking cars by hand and the "any car" option are gone.
- **Hospitals from game data:** St. Vitus (4 points) and Vice City Hospital from the 1.0.2.1 place table, Capri
  (approximate). 35 m radius (Capri 45 m, own drop-off 15 m). Calls only within 9 km of a hospital.
- The pink target marker is now an extra, off by default.
- Diagnostics: bank plugin status, $1 test transfer, retrying transfers, GPS route test, taxi parts.
- The installer also copies `ViceJobsBank.asi`. A 0.1.0 save is read (old taxi settings skipped).
- 48 offline tests; the real Lua host checks the GPS route, the payout and the taxi; the workflow builds the plugin.

## 0.1.0 (2026-12-13)

First version.

- Ambulance: a job after the horn (when not wanted), a scene up to ~5 min away, the patient gets in at the back,
  transport to the nearest of 9 hospitals, condition drops on hits, pay $200-500, no pay at 25% damage or more.
- Taxi: a nearby customer, stop within 5/7/10 m, boarding, a roadside destination 1-7 miles away, per-mile fare and
  tip.
- Map target marker, reminders with distance and direction, time limits, 45 s to get back into the vehicle,
  cancelling (Page Down).
- Earnings account, history, settings, diagnostics (vehicle, road, marker, passenger test, log report).
- Learning roads while driving (targets at the curb), snapping targets to the road if the game answers
  IS_POINT_ON_ROAD.
- Installer, a package for ViceHook's `install.bat -Mod`, offline tests (36 tests plus random-seed runs), a test in
  ViceMenu's real Lua host (ViceHook v0.9.0), a GitHub workflow that publishes releases.
