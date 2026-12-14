# Third-party material in ViceJobs

- **tools/fake-game.lua, tools/natives.lua, tools/test.lua, tools/package.ps1**: from ViceHook's `template-lua`
  (https://github.com/0x000NULL/vicehook), MIT License, Copyright (c) 2026 Ethan Aldrich (full text in
  `tools/LICENSE-vicehook-template`). ViceJobs changed `fake-game.lua` in one place: `fake.load` keeps the mod's
  global table in `fake.env` for the tests. `natives.lua` lists GTA VI natives from the ScriptHook VI NativeDB
  (CC BY 4.0), as ViceHook ships it.
- **bank/src/bank_game.c**: a port to C of Kerosene's `src/wallet.cpp` (https://github.com/ACDevkit/Kerosene), MIT
  License, Copyright (c) 2026 ACDevkit and the Kerosene contributors (full text in `bank/LICENSE-Kerosene`). Kerosene
  credits KillianG/gta6-mod-sdk (`src/game/wallet.cpp`, MIT) and letilav0/VISE (`plugins/vise-menu`, MIT) for the
  inventory walk, the item checks, the addresses and the money container hashes, and worldsmith (worldsmithh and the
  worldsmith contributors, GPL-3.0-or-later) for the method of paying through the game's transaction call, with
  addresses found by woxa99. Only that method is theirs: the code ported here is Kerosene's own, MIT.
- **bank/sdk/** (`main.h`, `types.h`, `ViceHook.lib`): ViceHook's plugin SDK, MIT License, Copyright (c) 2026 Ethan
  Aldrich (`bank/sdk/LICENSE-ViceHook`). `ViceJobsBank.asi` is built with llvm-mingw (https://github.com/mstorsjo/llvm-mingw)
  and links its runtime statically: LLVM libc++, libc++abi and libunwind (Apache-2.0 WITH LLVM-exception) and the
  mingw-w64 runtime (ZPL-2.1 and public domain).
- **Hospital positions in mod/main.lua**: the game's own place table of 1.0.2.1 ("Hospital St. Vitus", "Tratamento
  St. Vitus", "UTI St. Vitus", "Hospital de Vice City"), as read from the running game by gta6-runtime-hashes
  (https://github.com/shyncf-source/gta6-runtime-hashes, `data/locations/places.tsv`, rows checked against the game
  table). The Capri hospital, which that table has no position for, is from GTA VI Landmarks Data (below).
- **Taxi part ids in mod/main.lua**: every part of the stanierg2, minivan and vivanite models with "Taxi" in its name,
  and the "Stanier G2 Taxi" and "Minivan Taxi" kits, from Kerosene's `data/vehicle_parts.txt` and
  `data/vehicle_model_parts.txt` (game data).
- **The waypoint native** (`HUD::_SET_NEW_WAYPOINT_AT_COORD`, 0x43D5F41AED047FF0, three floats and a flag): as
  described by VISE (https://github.com/letilav0/VISE, MIT); ViceHook lists it as `TASK::_0x43D5F41AED047FF0`.
- **mod/places.txt and the Capri hospital position**: "GTA VI Landmarks Data" by gtadb.org and contributors,
  https://map.gtadb.org, licensed CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/). Taken from Kerosene's
  `data/locations.txt` (https://github.com/ACDevkit/Kerosene, MIT), then reformatted and filtered by
  `tools/make_places.py` (towns and cities only; confirmed places that face a street; nicknames dropped; two hospital
  names and one area shortened).
- **Model keys** in mod/main.lua: the 64-bit keys ViceMenu's spawn lists use (low 64 bits of MurmurHash3 x64_128 of
  the model name), checked by `tools/make_places.py`.
- **Blip style and icon names** (`blip_style_objective`, `blip_npc`, `blip_npc_large`, `blip_objective`) as found
  in game by Kerosene's map research.

- **Fuel natives** (`_SET_PETROL_LEVEL_FRACTION` 0x27AF2B2CB362AC7B, `_GET_VEHICLE_PETROL_CAPACITY_AND_LEVEL`
  0x9D3825FF88C2ACF0) as Kerosene's `src/fuel.cpp` uses them (MIT), from VISE's vehicle research (MIT).
- **The sidewalk query** (`PATHFIND::GET_SAFE_COORD_FOR_PED` 0x75BE663549E37178, its arguments for build 1.0.2.1):
  from ViceHook's native table (MIT).
- **The language list and where VODKA keeps its language** (`launcher-config.json`, `"language"`): from VODKA by
  skuza (https://github.com/skuza-oss/vodka). The translations in `mod/lang_*.txt` are ViceJobs' own.

GTA VI, Grand Theft Auto and their logos are trademarks of Take-Two Interactive Software. ViceJobs is not affiliated
with or endorsed by Take-Two or Rockstar Games and contains no game files.
