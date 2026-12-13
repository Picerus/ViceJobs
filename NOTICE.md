# Third-party material in ViceJobs

- **tools/fake-game.lua, tools/natives.lua, tools/test.lua, tools/package.ps1**: from ViceHook's `template-lua`
  (https://github.com/0x000NULL/vicehook), MIT License, Copyright (c) 2026 Ethan Aldrich (full text in
  `tools/LICENSE-vicehook-template`). ViceJobs changed `fake-game.lua` in one place: `fake.load` keeps the mod's
  global table in `fake.env` for the tests. `natives.lua` lists GTA VI natives from the ScriptHook VI NativeDB
  (CC BY 4.0), as ViceHook ships it.
- **mod/places.txt and the hospital positions in mod/main.lua**: "GTA VI Landmarks Data" by gtadb.org and
  contributors, https://map.gtadb.org, licensed CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/). Taken from
  Kerosene's `data/locations.txt` (https://github.com/ACDevkit/Kerosene, MIT), then reformatted and filtered by
  `tools/make_places.py` (towns and cities only; confirmed places that face a street; nicknames dropped; two hospital
  names and one area shortened).
- **Model keys** in mod/main.lua: the 64-bit keys ViceMenu's spawn lists use (low 64 bits of MurmurHash3 x64_128 of
  the model name), checked by `tools/make_places.py`.
- **Blip style and icon names** (`blip_style_objective`, `blip_npc`, `blip_npc_large`, `blip_objective`) as found
  in game by Kerosene's map research.

GTA VI, Grand Theft Auto and their logos are trademarks of Take-Two Interactive Software. ViceJobs is not affiliated
with or endorsed by Take-Two or Rockstar Games and contains no game files.
