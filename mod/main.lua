-- ViceJobs: ambulance and taxi jobs for GTA VI story mode, as a Lua mod for ViceMenu
-- (ViceHook 0.9.0+, under VODKA / larp / VIctory). Uses only ViceHook's public Lua API (docs/lua-api.md).
--
-- How to play: get into an ambulance or a taxi (a Stanier G2, Minivan or Vivanite with a TAXI sign) as the driver and
-- honk (N, VODKA's default horn; change it in ViceMenu > Lua mods > ViceJobs > Settings). Dispatch sends a job and
-- the game draws the GPS route to the target (waypoint).
--   Ambulance: you must not be wanted. Drive to the scene (up to ~5 min away), stop by the injured person and take
--            them to the nearest hospital. Pay $200-500: speed, distance, patient condition (no damage).
--            No pay when the vehicle is badly damaged (25 % or more).
--   Taxi:    drive to the customer, stop next to them (7 m by default), wait while they get in, take them to a
--            roadside place 1-7 miles away. Pay: a per-mile fare plus a tip for a quick, safe trip.
-- Pay goes to the BuckMe account or the character's cash through the ViceJobsBank.asi plugin (bank_*.txt files in the
-- mod folder): the Lua API cannot reach money in the game.

local VERSION = "0.8.0-fire.19"

-- Translations: lang_<code>.txt (line: English text TAB translation). L"..." returns the text in the player's language.
local LANG = {code = "en", t = {}}
local function L(s) return LANG.t[s] or s end
LANG.codes = {"en", "pl", "de", "es", "fr", "it", "pt-BR", "ru", "tr", "ar", "ko", "zh-CN", "zh-TW"}
LANG.names = {"English", "Polski", "Deutsch", "Español", "Français", "Italiano", "Português (Brasil)", "Русский",
  "Türkçe", "العربية", "한국어", "简体中文", "繁體中文"}
function LANG.read(code)
  local t = {}
  for line in (vh.read_file("lang_" .. code .. ".txt") or ""):gmatch("[^\r\n]+") do
    local a, b = line:match("^([^\t#][^\t]*)\t(.+)$")
    if a then t[a:gsub("\\n", "\n")] = (b:gsub("\\n", "\n")) end
  end
  return t
end
-- Language code from a name (pl, pl-PL, pt-BR, zh-Hant-TW...): one of LANG.codes, or nil.
function LANG.match(name)
  if not name or name == "" or name == "auto" then return nil end
  local n = name:lower():gsub("_", "-")
  for _, c in ipairs(LANG.codes) do if n == c:lower() then return c end end
  if n:find("^zh") then return (n:find("tw") or n:find("hk") or n:find("mo") or n:find("hant")) and "zh-TW" or "zh-CN" end
  if n:find("^pt") then return "pt-BR" end
  local base = n:match("^(%a+)")
  for _, c in ipairs(LANG.codes) do if c == base then return c end end
  return nil
end
-- "auto": the language set in VODKA (launcher-config.json), otherwise Windows'; the plugin writes both to lang.txt.
function LANG.pick(pref)
  local code = LANG.match(pref)
  if not code then
    local text = vh.read_file("lang.txt") or ""
    code = LANG.match(text:match("launcher=([%w%-_]+)")) or LANG.match(text:match("windows=([%w%-_]+)")) or "en"
  end
  LANG.code = code
  LANG.t = code == "en" and {} or LANG.read(code)
end
local SAVE_FILE, ROADS_FILE, BLIP_FILE, PLACES_FILE = "save.txt", "roads.txt", "blip.txt", "places.txt"
local BANK_FILES = {requests = "bank_requests.txt", results = "bank_results.txt", status = "bank_status.txt"}
local FX_FILE, INPUT_FILE = "fx.txt", "input.txt"   -- commands for the plugin (banners, sounds, voice) and the horn from it
local SAVE_FORMAT = 1
local TICK_MS = 200                 -- logic runs every N ms (the pad horn is checked every frame)

-- ---- settings (kept in save.txt) ----------------------------------------------------------------------------

local HORN_KEYS = {"N", "E", "H", "G", "Q", "B", "PAGEUP"}
local STOP_CHOICES, STOP_METERS = {"5 m", "7 m", "10 m"}, {5, 7, 10}
local PAY_CHOICES, PAY_TARGETS = {"BuckMe (phone account)", "cash"}, {"bank", "cash"}

local S = {
  hornKey = "N",      -- horn key (VODKA: N)
  padHorn = true,     -- horn from the pad through PAD::IS_CONTROL_JUST_PRESSED (experimental)
  realPeds = true,    -- passengers and patients as peds in the game
  gps = true,         -- GPS route to the target: the player's waypoint, as when marking the map
  blips = false,      -- extra pink target marker (mission style)
  payTo = "bank",     -- pay to: "bank" (BuckMe) or "cash"
  nav = 15,           -- route reminder every N s (0: off)
  stop = 7,           -- stopping radius at the passenger (m)
  learn = true,       -- learn road points while driving
  lang = "auto",
  pickMin = 0.1, pickMax = 0.6,   -- taxi customer, miles from the taxi
  look = {amb = 1, tow = 1, taxi = 1},   -- the version each page spawns (DATA.looks)
  tripMin = 1, tripMax = 7,       -- taxi fare, miles (short ones much more often)
  taxiMult = 1,                   -- taxi pay multiplier
  ambMin = 0.2, ambMax = 1.6,     -- ambulance: the scene, miles away (~5 min driving at most by default)
  ambMult = 1,
  towMin = 0.3, towMax = 5,       -- tow truck: the car, miles away
  towMult = 1,
  armed = 8,                      -- % of car owners with a gun in the day (x2 at night, x1.5 for an expensive car)
  truckMin = 0.5, truckMax = 6,   -- truck: the loading point, miles away (the delivery is 1-8 miles further)
  truckMult = 1,
  fireMult = 1, firePhone = 3,    -- fire rescue: pay multiplier; dispatcher calls: 1 off, 2 rare, 3 normal, 4 often
  hitchJobs = true,               -- cars with a tow hitch get small-trailer freight
  tractor = 1, trailer = 1, body = 1,       -- Truck page: the tractor and trailer each spawn makes
  anyCar = false,                 -- taxi fares in any ordinary car      -- language: "auto" (like VODKA, else Windows) or a code from LANG.codes
}

-- ---- game constants ---------------------------------------------------------------------------------------------

-- Models: 64-bit keys from ViceMenu's spawn lists (MurmurHash3 x64_128 of the name; checked in tools/make_places.py).
local AMBULANCE_MODELS = {[0x3B0670BEA7102573] = "ambulance", [0x4987C27AFC041E6D] = "ambulance2"}
local PED_NAMES = {   -- passers-by (no story characters), from ViceMenu's lists; keys below when vh.find_model does not know a name
  "a_m_x_aa_genpop_casual_mixed_mid_00", "a_f_x_aa_genpop_casual_mixed_mid_00", "a_m_x_aa_daywear_casual_mixed_mid_00",
  "a_f_x_aa_daywear_casual_mixed_mid_00", "a_m_x_aa_activewear_casual_mixed_mid_00", "a_f_x_aa_activewear_casual_mixed_mid_00",
  "a_m_o_aa_tourist_mixed_mixed_high_00", "a_f_o_aa_tourist_mixed_mixed_high_00", "a_m_x_aa_genpop_casual_mixed_low_00",
  "a_f_x_aa_genpop_casual_mixed_low_00", "a_f_x_aa_touristdaywear_casual_mixed_mid_00", "a_m_x_aa_touristdaywear_casual_mixed_mid_00",
  "a_f_x_aa_localdaywear_casual_mixed_mid_00", "a_m_x_aa_localdaywear_casual_mixed_mid_00", "a_f_x_aa_genpopcuban_casual_mixed_mid_00",
  "a_m_x_aa_genpopcuban_casual_mixed_mid_00", "a_f_o_aa_genpopretireecasual_mixed_mixed_mid_00",
  "a_m_o_aa_genpopretireecasual_mixed_mixed_mid_00", "a_f_x_aa_hiphop_casual_mixed_mid_00", "a_m_x_aa_hiphop_casual_mixed_mid_00",
  "a_f_x_aa_sportsfan_casual_mixed_mid_00", "a_m_x_aa_sportsfan_casual_mixed_mid_00", "a_f_x_aa_tourist_mixed_mixed_mid_00",
  "a_m_x_aa_tourist_mixed_mixed_mid_00", "a_m_x_aa_daywearelegant_mixed_mixed_high_00", "a_f_x_aa_daywearelegant_mixed_mixed_high_00",
}
local PED_MODELS = {
  0x6F4A92E77592F563, 0x359C45C3DC9C9E9C, 0x1DAA0FB76A94FC2C, 0x2BCA866CE8670F3E, 0xCDE2077F65E4A194,
  0x34AC974D6DDD663E, 0x96826311FB061B98, 0x9824348C99DA94E6, 0x09F52475B7518AE5, 0xB18C7DFA250214B5,
}

-- Hospitals from game data: the 1.0.2.1 place table (read from the running game in shyncf-source/gta6-runtime-hashes,
-- data/locations/places.tsv, position_check = game_table). St. Vitus has four points there: two "Hospital St. Vitus",
-- "Tratamento St. Vitus" and "UTI St. Vitus"; Vice City Hospital one ("Hospital de Vice City"). The game also has "Centro
-- Médico de Capri" (a map object with no position in that data): position from the gtadb.org map, approximate.
-- Radius: how close to the point you must stop. The player can add their own drop-off (Settings), with a 15 m radius.
local HOSPITALS = {
  {name = "St. Vitus Medical Center", area = "Vice Beach", points = {{x = 1026.8, y = 2078.6, z = 3.2},
    {x = 986.1, y = 2153.1, z = 3.9}, {x = 1194.0, y = 2139.0, z = 2.9}, {x = 942.6, y = 2180.8, z = 2.8}}},
  {name = "Vice City Hospital", area = "Rockridge", points = {{x = -1100.2, y = 947.0, z = 6.6}}},
  {name = "Capri Medical Center", area = "Capri", points = {{x = -6876.5, y = -123.4}}, approx = true},
}
local HOSPITAL_RADIUS = {game = 35, approx = 45, own = 15}
local HOSPITAL_MAX_DISTANCE = 9000   -- dispatch takes no calls farther than this from every hospital

-- Taxis: in GTA VI these are not separate models but the Stanier G2 or Minivan in their "Taxi" version (game part kits:
-- "Stanier G2 Taxi" C9034744, "Minivan Taxi" 000EFAC4). Fares only in a car of that model with taxi parts
-- (roof sign, roof advert, number). Part ids from game files (Kerosene data/vehicle_parts.txt,
-- vehicle_model_parts.txt: every part of the model with "Taxi" in its name); kits: the kit and its variants, in case the
-- game reports those instead of single parts.
local TAXI_MODELS = {
  [0xBF0A70C52349C98F] = {name = "Stanier G2 Taxi", parts = {0x0C096441, 0x2B262ED7, 0x2E381AF0, 0x34F1426D,
    0x3F7FBD7F, 0x424CE362, 0x4690E5AC, 0x5C1E965B, 0x61C52C38, 0x6D77439C, 0x71EB48C0, 0x7D1655F1, 0x8834BB8A,
    0xB8E63E0C, 0xBDD43A1A, 0xC2A805C4, 0xCFF7DE61, 0xD07BA16B, 0xDC47EF7A, 0xF1522115, 0xF3144A03, 0xFFD63D56},
    kits = {0xC9034744, 0x56C55834, 0x9B0D3072, 0x6A501E37}},
  [0xAFB9906D03F76A66] = {name = "Minivan Taxi", parts = {0x0F5C476B, 0x258DD803, 0x4C9C3468, 0x685A7C50,
    0x6947B732, 0x7C23DCE6, 0x8D154A6C, 0x94CA8E37, 0x9C6753FD, 0xA4892DB4, 0xA8C84F7D, 0xB0221085, 0xB2520B98,
    0xC2F06A82, 0xF7BB8AA0, 0xFDAA7940}, kits = {0x000EFAC4, 0x1E3584FF}},
  [0xBCAF15C845737BDD] = {name = "Vivanite Taxi", parts = {0x11E9F415, 0x42A75F0B, 0x4CDC7375, 0xAD669FDA,
    0xAF23A354, 0xC8DA56C1, 0xDAA07A4D, 0xFF877828}},
}

-- GPS route: HUD::_SET_NEW_WAYPOINT_AT_COORD (0x43D5F41AED047FF0) sets the player's waypoint and the game draws the route
-- to it. It takes x, y, z as THREE separate numbers and a flag (VISE, docs/re-deep/cam-hud-streaming-1.0.2.1.md); ViceHook
-- lists it as TASK::_0x43D5F41AED047FF0 ("vfffi"). SET_WAYPOINT_OFF removes the waypoint and the route.
local NATIVE_SET_WAYPOINT = "TASK::_0x43D5F41AED047FF0"

local DATA = {}   -- jobs data: tow calls, impound lots, car models, taxi options
DATA.medPoints = {}   -- own medical points (clinics etc.) the player saved away from the hospitals

-- Ambulance calls: {text, scene}. The scene is what the player finds there next to the patient (Scene.stage below):
-- crash (two damaged cars), hit (the car that hit them), moto (a fallen motorbike and a car), shooting and fight
-- (frightened witnesses), witness (one passer-by who called the ambulance).
local AMB_CALLS = {
  {"Road accident, driver with a head injury", "crash"}, {"Pedestrian hit by a car", "hit"},
  {"Person collapsed on the sidewalk", "witness"}, {"Fall from height, suspected fracture", "witness"},
  {"Severe chest pain", "witness"}, {"Allergic reaction", "witness"}, {"Heatstroke", "witness"},
  {"Motorcycle accident", "moto"}, {"Asthma attack", "witness"}, {"Cut hand, heavy bleeding", "witness"},
  {"Sprained ankle, the patient can't walk", "witness"}, {"Fainted in a shop queue", "witness"},
  {"Shooting: a passer-by with a gunshot wound", "shooting"}, {"Street fight: a man with a knife wound", "fight"},
  {"Two cars collided at a junction", "crash"},
}
-- Tow truck jobs (repossession): the reason dispatch gives.
DATA.towCalls = {
  "Repossession: the owner stopped paying for the car", "Repossession: a leased car was not returned",
  "Unpaid parking fines: tow the car to the impound lot", "Abandoned car reported by the neighbours",
}
-- Impound lots: the police stations of the cities and towns (tools/make_places.py lists them from the map data).
DATA.impounds = {
  {x = -1252.6, y = -1412.4, name = "Vice City Police Department"}, {x = 1494.9, y = 400.2, name = "Vice Beach Police Department"},
  {x = 1383.1, y = 2579.0, name = "Vice Beach Police"}, {x = -1451.8, y = 2860.5, name = "Belville Police"},
  {x = -2645.9, y = -3531.3, name = "Hamlet Police Department"}, {x = -7041.9, y = 192.6, name = "Capri Police Station"},
  {x = -2838.8, y = 4266.2, name = "Ambrosia Police Department"}, {x = 144.2, y = 4109.0, name = "Waning Sands Police Department"},
  {x = -4989.0, y = -3375.9, name = "Watson Bay City Hall & Police"},
}
DATA.trucking = false   -- truck and car-trailer jobs: not in the official release yet (set true to try them)
DATA.impoundFix = {}   -- [impound index] = {x, y, z}: drop-off saved by the player (Tow truck page), 3 m radius
-- Tow hitch parts (Kerosene vehicle_parts.txt, "Tow Hitch" / "Ball Tow Hitch"): a car with one can pull a trailer.
DATA.hitch = {}
for h in ("01FB2358 034FBC48 04BFBFA2 11E5C366 132A35CA 13D446F1 15CBE8F3 19B16147 1F338D72 20D8AE65 2358E857 24816FD9 2B767C4E 3054A87B 3113F374 34840DDB 35EE1870 3B9D8EC4 3F9B30C1 41745377 46610DF9 53BBE9AE 5536B7DD 5C87D09D 5D38E188 66F2D516 6A2ED7F6 6EED2BCD 7118C837 72E3B81E 744DE1C1 798C1979 7F77F741 8F46A9D1 9075A9DB 910610FC 93F2FA18 9938ABED 9AF7D4ED 9B94B000 9C3626E8 9E369BFA 9E3A0BE8 9E982070 A5734FB4 A90AD950 B0F147F3 B25F49B8 B5EEB338 B690A4CD B6B480BA B9F92DDD BB17369D BFD78218 C24CA478 C6A350F0 CF749170 EE8478B3 F00DAC98 F58D3E0D"):gmatch("%x+") do DATA.hitch[tonumber(h, 16)] = true end
-- Ordinary cars from ViceMenu's spawn lists (no taxi, ambulance, police, trucks): repossessed cars, accident cars and
-- "any car" taxis. MOTOS: for motorbike accidents. Keys from vh.find_model at init.
DATA.cars = {"blista2", "akane", "futo", "penumbra", "vectre", "drafter", "cypher", "buccaneer", "chino",
  "dominator", "gauntlet4", "phoenix", "ruiner", "stallion", "tulip", "vamos", "animus", "asterope2", "buffalo",
  "emperor", "feroci", "greta", "intruder", "meritlx", "primo", "schafter3", "stanier", "sultan", "tailgater2",
  "willard", "baller2", "cavalcade3", "dubsta", "granger", "landstalker2", "toros", "xls", "bison", "bobcatxl",
  "rancher", "sandkingxt", "yosemite", "manana", "parkland", "woodland", "jubilee", "windsor2", "zion2", "vigero3",
  "banshee", "elegy", "neon", "comet7", "raiden", "minivan", "rumpo", "speedo"}
DATA.motos = {"sanchez", "avarus", "double", "lectro", "manchez", "esskey", "enduro"}
local TAXI_CALLS = {
  "Customer waiting", "Tourist with a suitcase waiting", "Businessman in a hurry waiting", "Couple after dinner waiting",
  "Customer after a party waiting", "Elderly man with shopping waiting",
}

-- Wynagrodzenie (README: "Zarobki").
local AMB_PAY = {base = 80, speed = 60, dist = 50, care = 60, min = 80, max = 250, heavy = 0.25, distFull = 7000}
DATA.towPay = {min = 180, perMile = 40, max = 300, wreck = 0.80}   -- full pay at 0 % damage, nothing at 80 %
local TAXI_PAY = {flag = 10, perMile = 22, tip = 0.30, perDamage = 3.0, floor = 0.30}
local MILE = 1609.34
-- Vehicle versions: in GTA VI a police car, a taxi or an ambulance livery is the plain model with one of its presets
-- applied (_APPLY_VEHICLE_PRESET_BY_HASH 0x6641A3E95C5A9BCF; preset lists from the game files, Kerosene
-- data/vehicle_parts.txt and research/vehicles/NOTES.md). The pages let the player pick a version; the spawn uses it.
DATA.looks = {
  amb = {{"ambulance", 0x7F996E99}, {"ambulance", 0x2AB73B9F}},   -- tested: the others repeat these, or lack the livery
  tow = {{"towtruck", 0xC9BD063C}, {"towtruck", 0x689467FE}, {"towtruck", 0xA2B88B4D},   -- tested in game: the
    {"towtruck", 0x0BC580F5}, {"towtruck", 0x61F6022A}, {"towtruck", 0xACB622E5}, {"towtruck", 0x938581E5},   -- plain
    {"towtruck", 0xA2D2ECC9}, {"towtruck", 0xFFBA5E01}, {"towtruck", 0x471963A4}},   -- truck and two repeats left out
  -- Stanier: its taxi versions take a body that is not in the game (grey, then only wheels): taxi parts instead
  taxi = {{"minivan", 0x1E3584FF}, {"vivanite", nil}},   -- Stanier: no taxi body or paint in this game version
}

-- Taxi settings (Taxi page): customer distance, fare length (miles) and the pay multiplier.
DATA.taxiOpt = {pick = {0.1, 0.2, 0.3, 0.5, 0.6, 0.8, 1, 1.5, 2, 3}, trip = {0.5, 1, 2, 3, 5, 7, 10, 15},
  amb = {0.1, 0.2, 0.3, 0.5, 0.8, 1, 1.6, 2, 3, 5}, tow = {0.1, 0.3, 0.5, 1, 2, 3, 5, 7, 10},
  armed = {0, 2, 5, 8, 10, 15, 25, 50},
  mult = {0.1, 0.25, 0.5, 0.75, 1, 1.25, 1.5, 2, 3, 5, 10}}
local FAST_ROAD = 24                 -- m/s (86 km/h): a road point learned faster than this is a highway
local HOLD_CANCEL_MS = 3000          -- holding the horn ends the job and the duty

local BLIP_STYLE = 0  -- set in init() with joaat
local ICON = {}
local HORN_CONTROL = 0

-- ---- tools ----------------------------------------------------------------------------------------------------

local function clamp(v, a, b) if v < a then return a elseif v > b then return b end return v end
local function round(v) return math.floor(v + 0.5) end
local function vec(x, y, z) return {x = x, y = y, z = z or 0.0} end
local function dist2(a, b) local dx, dy = a.x - b.x, a.y - b.y return math.sqrt(dx * dx + dy * dy) end

-- RAGE hash (joaat) in lower case, as the game computes it.
local function joaat(s)
  local h = 0
  s = s:lower()
  for i = 1, #s do
    h = (h + s:byte(i)) & 0xFFFFFFFF
    h = (h + (h << 10)) & 0xFFFFFFFF
    h = h ~ (h >> 6)
  end
  h = (h + (h << 3)) & 0xFFFFFFFF
  h = h ~ (h >> 11)
  h = (h + (h << 15)) & 0xFFFFFFFF
  return h
end

local function money(n)
  n = round(n)
  local s = tostring(math.abs(n)):reverse():gsub("(%d%d%d)", "%1 "):reverse()
  s = s:gsub("^ ", "")
  return (n < 0 and "-" or "") .. "$" .. s
end

local function distText(d)
  if d < 1000 then return string.format("%d m", round(d / 10) * 10) end
  local t = string.format("%.1f km", d / 1000)
  if LANG.code == "en" or LANG.code:find("^zh") or LANG.code == "ko" or LANG.code == "ar" then return t end
  return (t:gsub("%.", ","))
end




local function pick(t) return t[math.random(#t)] end

local function shuffle(t)
  for i = #t, 2, -1 do
    local j = math.random(i)
    t[i], t[j] = t[j], t[i]
  end
  return t
end

local function say(text) vh.notify(text) end

local onError                 -- below: logs the error to ViceHook.log, stops the job
-- A function for menus and hotkeys: its error goes to onError instead of stopping the mod.
local function safe(f)
  return function(...)
    local ok, err = pcall(f, ...)
    if not ok and onError then onError(err, vh.ticks()) end
  end
end

-- ---- native calls ---------------------------------------------------------------------------------------------

local native = vh.native
local failedNatives = {}
-- A native whose error must not stop the mod: returns nil and logs the error once.
local function try(name, ...)
  local ok, r = pcall(native, name, ...)
  if ok then return r end
  if not failedNatives[name] then
    failedNatives[name] = tostring(r)
    vh.log("ViceJobs: " .. name .. " failed: " .. tostring(r))
  end
  return nil
end

local function me() return native("PLAYER::PLAYER_PED_ID") end
local function exists(e) return e ~= nil and native("ENTITY::DOES_ENTITY_EXIST", e) == true end
local function alive(e) return exists(e) and not native("ENTITY::IS_ENTITY_DEAD", e) end
local function posOf(e) return native("ENTITY::GET_ENTITY_COORDS", e, true) end
local function speedOf(e) return native("ENTITY::GET_ENTITY_SPEED", e) or 0 end
local function offset(e, x, y, z) return native("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", e, vec(x, y, z)) end
local function vehicleOf(p) return native("PED::GET_VEHICLE_PED_IS_USING", p, false) end
local function driverOf(v) return native("VEHICLE::GET_PED_IN_VEHICLE_SEAT", v, -1) end
local function wanted(p) return (try("PLAYER::GET_PLAYER_WANTED_LEVEL", p) or 0) > 0 end

local function healthOf(v)
  return {
    h = try("ENTITY::GET_ENTITY_HEALTH", v) or 0,
    b = try("VEHICLE::GET_VEHICLE_BODY_HEALTH", v) or 0,
    e = try("VEHICLE::GET_VEHICLE_ENGINE_HEALTH", v) or 0,
  }
end

-- Damage fraction (0..1) since health H0: the worst of three vehicle health readings.
local function damageSince(h0, h)
  local d = 0
  for _, k in ipairs({"h", "b", "e"}) do
    if h0[k] > 0 then d = math.max(d, (h0[k] - h[k]) / h0[k]) end
  end
  return clamp(d, 0, 1)
end

-- ---- save ---------------------------------------------------------------------------------------------------

local stats = {earned = 0, amb = 0, taxi = 0, tow = 0, truck = 0, fire = 0, failed = 0, best = 0, driven = 0, paid = 0}
local history = {}           -- najnowsze pierwsze: "kind|pay|text"
local hospFix = {}           -- [hospital index] = {x, y, z}: drop-off saved by the player
-- Payouts through ViceJobsBank.asi (below). list: transfers {id, amount, target, state = pending | done | failed, info}.
local Bank = {list = {}, seq = 0, alive = false, state = "missing", why = "", cash = -1, bank = -1, credit = false,
  nextPoll = 0, warnedAt = -1}
local roadCheck = {state = "unknown", yes = 0, no = 0}
local introSession = -1
local keep = {}              -- lines from a newer version, written back unchanged

local BOOL_KEYS = {{"pad_horn", "padHorn"}, {"real_peds", "realPeds"}, {"gps", "gps"}, {"blips2", "blips"}, {"any_car_fares", "anyCar"}, {"hitch_jobs", "hitchJobs"},
  {"learn", "learn"}}
local NUM_STATS = {{"earned", "earned"}, {"jobs_amb", "amb"}, {"jobs_taxi", "taxi"}, {"jobs_tow", "tow"}, {"jobs_truck", "truck"}, {"jobs_fire", "fire"},
  {"failed", "failed"},
  {"best", "best"}, {"driven", "driven"}, {"paid", "paid"}}
local OLD_KEYS = {taxi = true, taxi_any = true, blips = true}  -- from 0.1.0: taxis marked by hand, marker on by default
local function field(list, key) for _, kf in ipairs(list) do if kf[1] == key then return kf[2] end end return nil end

local function sortedKeys(t)
  local ks = {}
  for k in pairs(t) do ks[#ks + 1] = k end
  table.sort(ks)
  return ks
end

local function save()
  local out = {"# ViceJobs save. Format " .. SAVE_FORMAT .. ".", "version=" .. SAVE_FORMAT}
  for _, kf in ipairs(NUM_STATS) do out[#out + 1] = kf[1] .. "=" .. round(stats[kf[2]]) end
  out[#out + 1] = "horn=" .. S.hornKey
  for _, kf in ipairs(BOOL_KEYS) do out[#out + 1] = kf[1] .. "=" .. (S[kf[2]] and 1 or 0) end
  out[#out + 1] = "nav=" .. S.nav
  out[#out + 1] = "stop=" .. S.stop
  out[#out + 1] = "pay_to=" .. S.payTo
  out[#out + 1] = "lang=" .. S.lang
  out[#out + 1] = string.format("taxi_opts=%g %g %g %g %g", S.pickMin, S.pickMax, S.tripMin, S.tripMax, S.taxiMult)
  out[#out + 1] = string.format("amb_opts=%g %g %g", S.ambMin, S.ambMax, S.ambMult)
  out[#out + 1] = string.format("looks=%d %d %d", S.look.amb, S.look.tow, S.look.taxi)
  out[#out + 1] = string.format("tow_opts=%g %g %g", S.towMin, S.towMax, S.towMult)
  out[#out + 1] = "armed=" .. S.armed
  out[#out + 1] = string.format("fire_opts=%g %d", S.fireMult, S.firePhone)
  out[#out + 1] = string.format("truck_opts=%g %g %g %d %d %d", S.truckMin, S.truckMax, S.truckMult, S.tractor, S.trailer, S.body)
  for _, i in ipairs(sortedKeys(DATA.impoundFix)) do
    local q = DATA.impoundFix[i]
    out[#out + 1] = string.format("impound=%d %.1f %.1f %.1f", i, q.x, q.y, q.z)
  end
  out[#out + 1] = string.format("road_check=%s %d %d", roadCheck.state, roadCheck.yes, roadCheck.no)
  out[#out + 1] = "intro=" .. introSession
  out[#out + 1] = "transfer_seq=" .. Bank.seq
  for _, t in ipairs(Bank.list) do
    out[#out + 1] = string.format("transfer=%s %d %s %s %s", t.id, t.amount, t.target, t.state, t.info or "-")
  end
  for _, q in ipairs(DATA.medPoints) do out[#out + 1] = string.format("medpoint=%.1f %.1f %.1f", q.x, q.y, q.z) end
  for _, i in ipairs(sortedKeys(hospFix)) do
    local p = hospFix[i]
    out[#out + 1] = string.format("hosp=%d %.1f %.1f %.1f", i, p.x, p.y, p.z)
  end
  for _, h in ipairs(history) do out[#out + 1] = "hist=" .. h end
  for _, l in ipairs(keep) do out[#out + 1] = l end
  vh.write_file(SAVE_FILE, table.concat(out, "\n") .. "\n")
end

-- Index of the hospital that has a point at most max metres from (x, y).
local function hospitalNear(x, y, max)
  local best, bd = nil, max
  for i, h in ipairs(HOSPITALS) do
    for _, q in ipairs(h.points) do
      local d = math.sqrt((q.x - x) ^ 2 + (q.y - y) ^ 2)
      if d <= bd then best, bd = i, d end
    end
  end
  return best
end

local function load()
  local text = vh.read_file(SAVE_FILE)
  if not text then return end
  local seen = {}
  for line in text:gmatch("[^\r\n]+") do
    local k, v = line:match("^([%w_]+)=(.*)$")
    if k then seen[k] = true end
    if line:find("^#") or k == "version" then
    elseif k and field(NUM_STATS, k) then stats[field(NUM_STATS, k)] = tonumber(v) or 0
    elseif k and field(BOOL_KEYS, k) then S[field(BOOL_KEYS, k)] = v == "1"
    elseif k == "horn" then S.hornKey = v
    elseif k == "nav" then S.nav = math.tointeger(tonumber(v)) or S.nav
    elseif k == "stop" then S.stop = tonumber(v) or S.stop
    elseif k == "pay_to" then S.payTo = (v == "cash") and "cash" or "bank"
    elseif k == "lang" then S.lang = v
    elseif k == "armed" then S.armed = clamp(tonumber(v) or S.armed, 0, 100)
    elseif k == "looks" then
      local a, b, c = v:match("^(%d+) (%d+) (%d+)$")
      S.look = {amb = math.min(tonumber(a) or 1, #DATA.looks.amb), tow = math.min(tonumber(b) or 1, #DATA.looks.tow),
        taxi = math.min(tonumber(c) or 1, #DATA.looks.taxi)}
    elseif k == "amb_opts" or k == "tow_opts" then
      local a, b, m = v:match("^(%S+) (%S+) (%S+)$")
      a, b, m = tonumber(a), tonumber(b), tonumber(m)
      if a and b and m and a < b and m > 0 then
        if k == "amb_opts" then S.ambMin, S.ambMax, S.ambMult = a, b, m else S.towMin, S.towMax, S.towMult = a, b, m end
      end
    elseif k == "taxi_opts" then
      local a, b, c, d, m = v:match("^(%S+) (%S+) (%S+) (%S+) (%S+)$")
      a, b, c, d, m = tonumber(a), tonumber(b), tonumber(c), tonumber(d), tonumber(m)
      if a and b and c and d and m and a < b and c < d and m > 0 then
        S.pickMin, S.pickMax, S.tripMin, S.tripMax, S.taxiMult = a, b, c, d, m
      end
    elseif k == "fire_opts" then
      local m, ph = v:match("^(%S+) (%d+)$")
      m, ph = tonumber(m), math.tointeger(tonumber(ph))
      if m and m > 0 and ph and ph >= 1 and ph <= 4 then S.fireMult, S.firePhone = m, ph end
    elseif k == "truck_opts" then
      local a, b, m, t, r, bd = v:match("^(%S+) (%S+) (%S+) (%d+) (%d+) ?(%d*)$")
      S.body = math.tointeger(tonumber(bd)) or 1
      a, b, m = tonumber(a), tonumber(b), tonumber(m)
      if a and b and m and a < b and m > 0 then
        S.truckMin, S.truckMax, S.truckMult = a, b, m
        S.tractor, S.trailer = math.tointeger(tonumber(t)) or 1, math.tointeger(tonumber(r)) or 1
      end
    elseif k == "impound" then
      local i, x, y, z = v:match("^(%d+) (%S+) (%S+) (%S+)$")
      i, x, y, z = tonumber(i), tonumber(x), tonumber(y), tonumber(z)
      if i and x and y and z and DATA.impounds[i] then DATA.impoundFix[i] = vec(x, y, z) end
    elseif k == "transfer_seq" then Bank.seq = math.tointeger(tonumber(v)) or Bank.seq
    elseif k == "transfer" then
      local id, amount, target, state, info = v:match("^([%w%-_]+) (%d+) (%a+) (%a+) (%S+)$")
      amount = math.tointeger(tonumber(amount))
      if id and amount and (target == "bank" or target == "cash") and (state == "pending" or state == "done" or state == "failed") then
        Bank.list[#Bank.list + 1] = {id = id, amount = amount, target = target, state = state, info = info ~= "-" and info or nil,
          queuedAt = vh.ticks()}
      end
    elseif k == "intro" then introSession = math.tointeger(tonumber(v)) or -1
    elseif k == "road_check" then
      local st, y, n = v:match("^(%a+) (%d+) (%d+)$")
      if st then roadCheck = {state = st, yes = tonumber(y), no = tonumber(n)} end
    elseif k and OLD_KEYS[k] then  -- 0.1.0 settings that no longer exist
    elseif k == "hosp" then  -- drop-off assigned to the hospital at most 600 m away (0.1.0 used other numbers)
      local _, x, y, z = v:match("^(%d+) (%S+) (%S+) (%S+)$")
      x, y, z = tonumber(x), tonumber(y), tonumber(z)
      local i = x and y and z and hospitalNear(x, y, 600)
      if i then hospFix[i] = vec(x, y, z) end
    elseif k == "medpoint" then
      local x, y, z = v:match("^(%S+) (%S+) (%S+)$")
      x, y, z = tonumber(x), tonumber(y), tonumber(z)
      if x and y and z then
        DATA.medPoints[#DATA.medPoints + 1] = vec(x, y, z)
        HOSPITALS[#HOSPITALS + 1] = {name = "Medical point " .. #DATA.medPoints, area = "", own = true, points = {vec(x, y, z)}}
      end
    elseif k == "hist" then history[#history + 1] = v
    else keep[#keep + 1] = line end
  end
  -- A 0.1.0 save (no payouts): what you earned on the ViceJobs account goes to the game once (init queues a transfer).
  if not seen.paid and not seen.pay_to and stats.earned >= 1 then Bank.legacy = round(stats.earned) end
end

-- ---- map places and learned roads ---------------------------------------------------------------------------

local PLACES = {}             -- {x, y, name, area}
local ROADS = {}              -- {x, y, z, cx, cy, sp, fast}: a point on the road, at the curb (on the right), speed
local roadGrid = {}
local roadsDirty, roadsSavedAt = false, 0
local MAX_ROADS, ROAD_SPACING = 4000, 90

local function loadPlaces()
  local text = vh.read_file(PLACES_FILE) or ""
  for line in text:gmatch("[^\r\n]+") do
    if not line:find("^%s*#") then
      local x, y, rest = line:match("^%s*(%-?[%d%.]+)%s+(%-?[%d%.]+)%s*|(.*)$")
      x, y = tonumber(x), tonumber(y)
      if x and y then
        local name, area = rest:match("^([^|]*)|?(.*)$")
        PLACES[#PLACES + 1] = {x = x, y = y, name = name ~= "" and name or "place", area = area or ""}
      end
    end
  end
end

-- No-go zones (nogo.txt: islands, keys, airports, airfields, military sites, prisons): no job starts or ends there.
local NOGO = {}
function NOGO.load()
  for line in (vh.read_file("nogo.txt") or ""):gmatch("[^\r\n]+") do
    local x, y, r = line:match("^%s*(%-?[%d%.]+)%s+(%-?[%d%.]+)%s+([%d%.]+)")
    if x and not line:find("^%s*#") then
      NOGO[#NOGO + 1] = {x = tonumber(x), y = tonumber(y), r = tonumber(r), island = line:find("|island%s*$") ~= nil}
    end
  end
end
-- An island zone is open once a road the mod learnt (driven by the player) lies on it: a key on the highway.
function NOGO.reach(z)
  if z.reachN == #ROADS then return z.reach end
  z.reachN, z.reach = #ROADS, false
  for _, r in ipairs(ROADS) do
    local dx, dy = r.x - z.x, r.y - z.y
    if dx * dx + dy * dy < z.r * z.r then z.reach = true break end
  end
  return z.reach
end
function NOGO.has(x, y)
  for _, z in ipairs(NOGO) do
    local dx, dy = x - z.x, y - z.y
    if dx * dx + dy * dy < z.r * z.r and not (z.island and NOGO.reach(z)) then return true end
  end
  return false
end

local function gridKey(x, y) return (x // 100) .. ":" .. (y // 100) end
local function addRoad(r)
  ROADS[#ROADS + 1] = r
  local k = gridKey(r.x, r.y)
  roadGrid[k] = roadGrid[k] or {}
  table.insert(roadGrid[k], r)
end
local function roadNear(x, y, within)
  local gx, gy = x // 100, y // 100
  for i = -1, 1 do
    for j = -1, 1 do
      for _, r in ipairs(roadGrid[(gx + i) .. ":" .. (gy + j)] or {}) do
        if dist2(r, {x = x, y = y}) < within then return r end
      end
    end
  end
  return nil
end

local function nearestRoad(x, y, within)   -- the nearest learned road that is not a highway
  local best, bd = nil, within
  local gx, gy = x // 100, y // 100
  for i = -1, 1 do
    for j = -1, 1 do
      for _, r in ipairs(roadGrid[(gx + i) .. ":" .. (gy + j)] or {}) do
        local d = dist2(r, {x = x, y = y})
        if d < bd and not r.fast then best, bd = r, d end
      end
    end
  end
  return best
end

-- A map target (approximate centre of a building) moved to a learned road next to it, if one is within 60 m:
-- the ped then waits at the curb and the target is by the road.
local function attachToRoad(t)
  if t.road then return end
  local r = nearestRoad(t.x, t.y, 60)
  if r then
    t.x, t.y, t.z, t.cx, t.cy, t.road = r.x, r.y, r.z, r.cx, r.cy, true
  end
end

local function loadRoads()
  local text = vh.read_file(ROADS_FILE) or ""
  for line in text:gmatch("[^\r\n]+") do
    local x, y, z, cx, cy, sp = line:match("^(%S+) (%S+) (%S+) (%S+) (%S+) ?(%S*)$")
    x, y, z, cx, cy, sp = tonumber(x), tonumber(y), tonumber(z), tonumber(cx), tonumber(cy), tonumber(sp)
    if x and y and z and cx and cy and #ROADS < MAX_ROADS then
      addRoad({x = x, y = y, z = z, cx = cx, cy = cy, sp = sp, fast = sp ~= nil and sp > FAST_ROAD})
    end
  end
end

local function saveRoads()
  local out = {"# ViceJobs: road points learned while driving: x y z curb_x curb_y [speed m/s]"}
  for _, r in ipairs(ROADS) do
    out[#out + 1] = string.format("%.1f %.1f %.1f %.1f %.1f", r.x, r.y, r.z, r.cx, r.cy) .. (r.sp and string.format(" %d", r.sp) or "")
  end
  vh.write_file(ROADS_FILE, table.concat(out, "\n") .. "\n")
  roadsDirty = false
end

local function nearestPlace(p, within)
  local best, bd = nil, within or math.huge
  for _, pl in ipairs(PLACES) do
    local d = dist2(pl, p)
    if d < bd then best, bd = pl, d end
  end
  return best
end

-- The nearest hospital and its nearest point (an entrance from game data or a drop-off saved by the player).
local function nearestHospital(p)
  local best, bd = nil, math.huge
  for i, h in ipairs(HOSPITALS) do
    local pts = {}
    for _, q in ipairs(h.points) do pts[#pts + 1] = {x = q.x, y = q.y, z = q.z, radius = HOSPITAL_RADIUS[h.own and "own" or (h.approx and "approx" or "game")]} end
    if hospFix[i] then pts[#pts + 1] = {x = hospFix[i].x, y = hospFix[i].y, z = hospFix[i].z, radius = HOSPITAL_RADIUS.own} end
    for _, q in ipairs(pts) do
      local d = dist2(q, p)
      if d < bd then
        best, bd = {x = q.x, y = q.y, z = q.z, radius = q.radius, name = h.name, area = h.area, approx = h.approx, index = i}, d
      end
    end
  end
  return best, bd
end

-- ---- road check (PATHFIND::IS_POINT_ON_ROAD) -----------------------------------------------------------------

local function onRoad(p)
  local r = try("PATHFIND::IS_POINT_ON_ROAD", p, nil)
  return r == true
end

-- Learns whether IS_POINT_ON_ROAD works in this game: asked where the player is driving on a road right now.
local function calibrateRoadCheck(p)
  if roadCheck.state ~= "unknown" then return end
  if onRoad(p) then roadCheck.yes = roadCheck.yes + 1 else roadCheck.no = roadCheck.no + 1 end
  local total = roadCheck.yes + roadCheck.no
  if roadCheck.yes >= 5 and roadCheck.yes >= total * 0.25 then roadCheck.state = "works"
  elseif total >= 30 and roadCheck.yes == 0 then roadCheck.state = "broken" end
end

-- The nearest road point around P (within 45 m), or nil.
local function snapToRoad(p, z)
  if roadCheck.state ~= "works" then return nil end
  if onRoad(vec(p.x, p.y, z)) then return vec(p.x, p.y, z) end
  for _, r in ipairs({6, 12, 18, 26, 35, 45}) do
    local steps = r < 20 and 8 or 12
    for s = 0, steps - 1 do
      local a = s * 2 * math.pi / steps
      local q = vec(p.x + r * math.cos(a), p.y + r * math.sin(a), z)
      if onRoad(q) then return q end
    end
  end
  return nil
end

local learnNext = 0
local function learn(now, v)
  if not S.learn or now < learnNext then return end
  learnNext = now + 1000
  local sp = speedOf(v)
  if sp < 5 or sp > 45 then return end
  if not try("VEHICLE::IS_VEHICLE_ON_ALL_WHEELS", v) or try("ENTITY::IS_ENTITY_IN_WATER", v)
      or try("ENTITY::IS_ENTITY_IN_AIR", v) then return end
  local p = posOf(v)
  if p.z < 0.3 then return end
  local near = roadNear(p.x, p.y, 45)   -- road already learned: its speed rises to the highest seen (highways)
  if near and sp > (near.sp or 0) then
    near.sp, near.fast = round(sp), sp > FAST_ROAD
    roadsDirty = true
  end
  calibrateRoadCheck(p)
  if roadCheck.state == "works" and not onRoad(p) then return end
  if #ROADS >= MAX_ROADS or roadNear(p.x, p.y, ROAD_SPACING) then return end
  local c = offset(v, 4.5, 0.0, 0.0)
  addRoad({x = p.x, y = p.y, z = p.z, cx = c.x, cy = c.y, sp = round(sp), fast = sp > FAST_ROAD})
  roadsDirty = true
end

-- ---- map marker (one blip, moved around) --------------------------------------------------------------------
-- REMOVE_BLIP takes a pointer Lua cannot give: the mod keeps one blip per game session, moves it to the target and hides
-- it (scale 0) when there is no job. After "Reload Lua mods" it takes the same blip from blip.txt.

local blip = {id = nil, shown = false, failedAt = nil}

local function blipRemember()
  if blip.id then vh.write_file(BLIP_FILE, string.format("%d %d\n", vh.session(), blip.id)) end
end

local function blipShow(p, icon)
  if not S.blips then return false end
  local now = vh.ticks()
  if blip.failedAt and now - blip.failedAt < 60000 then return false end
  local at = vec(p.x, p.y, p.z or 0.0)
  if not blip.id or not try("HUD::DOES_BLIP_EXIST", blip.id) then
    local id = try("MAP::BLIP_ADD_FOR_COORDS", BLIP_STYLE, at)
    if not id or id == 0 or id == -1 then
      blip.failedAt, blip.id = now, nil
      vh.log("ViceJobs: the game created no blip (BLIP_ADD_FOR_COORDS -> " .. tostring(id) .. ")")
      return false
    end
    blip.id, blip.failedAt = id, nil
    blipRemember()
  else
    try("HUD::SET_BLIP_COORDS", blip.id, at)
  end
  if icon then try("HUD::SET_BLIP_SPRITE", blip.id, icon, false) end
  try("HUD::SET_BLIP_SCALE", blip.id, 1.0)
  blip.shown = true
  return true
end

local function blipHide()
  if blip.id and blip.shown then try("HUD::SET_BLIP_SCALE", blip.id, 0.0) end
  blip.shown = false
end

local function blipRestore()
  local text = vh.read_file(BLIP_FILE)
  local session, id = (text or ""):match("^(%-?%d+) (%-?%d+)")
  session, id = math.tointeger(tonumber(session)), math.tointeger(tonumber(id))
  if session == vh.session() and id and try("HUD::DOES_BLIP_EXIST", id) then
    blip.id, blip.shown = id, true
    blipHide()
  end
end

-- ---- trasa GPS (waypoint gracza) -----------------------------------------------------------------------------
-- The mod sets a waypoint at the target and the game plans the route, as after marking the map. After the job the
-- waypoint is removed, but only if it is still ours (the player may have set their own).

local gps = {x = nil, y = nil, failed = false, testUntil = nil}

function gps.mine()  -- is the game's waypoint still the one the mod set (when the game does not answer: yes)
  if not gps.x then return false end
  if try("HUD::IS_WAYPOINT_ACTIVE") == false then return false end
  local w = try("MAP::_GET_WAYPOINT_COORDS")
  return w == nil or dist2(w, gps) < 30
end

function gps.set(t, zHint)
  if not S.gps or gps.failed then return false end
  local z = t.z or zHint or 0.0
  local ok, err = pcall(native, NATIVE_SET_WAYPOINT, t.x + 0.0, t.y + 0.0, z + 0.0, 0)
  if not ok then
    gps.failed = true
    vh.log("ViceJobs: waypoint failed: " .. tostring(err))
    return false
  end
  gps.x, gps.y = t.x, t.y
  return true
end

function gps.clear()
  if gps.mine() then try("HUD::SET_WAYPOINT_OFF") end
  gps.x, gps.y = nil, nil
end

-- ---- on-screen banners, sounds and voice (ViceJobsBank.asi) ----------------------------------------------------
-- GTA VI has no drawing natives and Lua cannot pass a pointer to the speech native, so the mod writes commands to
-- fx.txt and the plugin draws centre-screen banners (ViceHook overlay), plays sounds and makes the passenger speak.
-- Without the plugin, banners become ordinary corner notifications.

local FX = {seq = 0, lines = {}, shown = {}}
-- Numbers go on from the last session's fx.txt: the plugin skips any command numbered below the newest it saw, and
-- vh.ticks() starts low again after a restart (no banner, sound or call reached the plugin after a long session).
for n in ((vh.read_file and vh.read_file("fx.txt")) or ""):gmatch("\n(%d+) ") do FX.seq = math.max(FX.seq, math.tointeger(tonumber(n)) or 0) end

local function fxReady() return Bank.alive and Bank.fx end

local function fxSend(cmd)
  FX.seq = math.max(FX.seq + 1, math.floor(vh.ticks()) * 16)
  FX.lines[#FX.lines + 1] = FX.seq .. " " .. cmd
  while #FX.lines > 12 do table.remove(FX.lines, 1) end
  vh.write_file(FX_FILE, "# ViceJobs: commands for ViceJobsBank.asi (number command)\n" .. table.concat(FX.lines, "\n") .. "\n")
end

-- Centre-screen banner: STYLE info | radio | done | fail | status, a title and up to two lines.
local function show(style, title, line1, line2, ms)
  local text = title .. (line1 and ("|" .. line1) or "") .. (line2 and ("|" .. line2) or "")
  text = (text:gsub("[\r\n]", " "))
  if FX.shown[#FX.shown] ~= style .. ": " .. text then FX.shown[#FX.shown + 1] = style .. ": " .. text end
  while #FX.shown > 40 do table.remove(FX.shown, 1) end
  if fxReady() then
    fxSend(string.format("banner %d %s %s", ms or 5000, style, text))
  else
    vh.notify(title .. (line1 and (": " .. line1) or "") .. (line2 and (" " .. line2) or ""))
  end
end
local function sound(name) if fxReady() then fxSend("sound " .. name) end end
local function speak(seat, mood) if fxReady() and seat then fxSend("speak " .. seat .. " " .. mood) end end

-- ---- peds (passengers, patients) -----------------------------------------------------------------------------
-- Lua cannot delete peds (DELETE_PED takes a pointer), so without the plugin the mod keeps at most POOL_MAX peds and
-- reuses them: after a fare the ped walks away, and on the next job (when far from the player) stands at the new place.

local POOL_MAX = 5
local pool = {}               -- {ped, busy}
local leaving = {}            -- peds getting out: {ped, veh, seat, t0, step, to}
local pedKeys = {}            -- passer-by models (init: from ViceMenu's list by name)
local MODELS = {car = {}, carList = {}, motoList = {}, tow = {}, truck = {}, trailer = {}}   -- init: from DATA.cars, DATA.motos, "towtruck"

local function poolEntry(ped)
  for _, e in ipairs(pool) do if e.ped == ped then return e end end
  return nil
end

local function releasePed(ped)
  local e = ped and poolEntry(ped)
  if e then e.busy = false end
end

-- The game creates the ped hidden (IS_ENTITY_VISIBLE: false): the mod shows it and keeps it visible during the job.
local function showPed(ped)
  if try("ENTITY::IS_ENTITY_VISIBLE", ped) ~= true then try("ENTITY::SET_ENTITY_VISIBLE", ped, true) end
end

local function setupPed(ped)
  try("ENTITY::SET_ENTITY_VISIBLE", ped, true)
  try("ENTITY::SET_ENTITY_COLLISION", ped, true, true, false)
  try("ENTITY::FREEZE_ENTITY_POSITION", ped, false)
  try("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", ped, true, true)
  try("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", ped, true)
  try("ENTITY::SET_ENTITY_INVINCIBLE", ped, true)
  try("PED::SET_PED_KEEP_TASK", ped, true)
end

-- Idle peds far from the player (out of sight) are deleted by the plugin (DELETE_ENTITY takes a pointer): every
-- job gets a new ped of a random model. Without the plugin a ped is reused.
local function deleteIdlePeds(playerPos)
  if not fxReady() then return end
  for i = #pool, 1, -1 do
    local e = pool[i]
    if not e.busy and dist2(posOf(e.ped), playerPos) > 120 then
      local a, b = tostring(e.ped):match("(%x+):(%x+)")
      if a then
        fxSend("delete " .. a .. " " .. b)
        table.remove(pool, i)
      end
    end
  end
end

local lastPedKey = nil
local function acquirePed(at, heading, playerPos)
  for i = #pool, 1, -1 do
    if not alive(pool[i].ped) then table.remove(pool, i) end
  end
  deleteIdlePeds(playerPos)
  for _, e in ipairs(pool) do   -- with the plugin: reuse only when the pool is full (otherwise a new ped, a new model)
    if not e.busy and dist2(posOf(e.ped), playerPos) > 120 and (not fxReady() or #pool >= POOL_MAX) then
      native("TASK::CLEAR_PED_TASKS_IMMEDIATELY", e.ped, false, false)
      native("ENTITY::SET_ENTITY_COORDS", e.ped, at, false, false, false, false, -1.0)
      try("PED::_FAKE_SET_PED_LOCO_INJURED", e.ped, false, 0.0)
      try("PED::_0xD4284D0DB6C62766", e.ped, 0)
      try("PED::SET_PED_MOVE_RATE_OVERRIDE", e.ped, 1.0)
      try("PED::SET_PED_MAX_MOVE_BLEND_RATIO", e.ped, 3.0)
      try("ENTITY::SET_ENTITY_HEADING", e.ped, heading or 0.0)
      try("ENTITY::SET_ENTITY_VISIBLE", e.ped, true)
      e.busy = true
      vh.log(string.format("ViceJobs: ped %s reused at %.1f %.1f %.1f", tostring(e.ped), at.x, at.y, at.z))
      return e.ped
    end
  end
  if #pool >= POOL_MAX then vh.log("ViceJobs: ped pool full and busy") return nil end
  local keys = shuffle({table.unpack(pedKeys)})
  if #keys > 1 and keys[1] == lastPedKey then keys[1], keys[2] = keys[2], keys[1] end   -- a different model from last time
  for i = 1, math.min(3, #keys) do
    local ped = vh.spawn_ped(keys[i], at, heading or 0.0)
    if ped then
      setupPed(ped)
      lastPedKey = keys[i]
      pool[#pool + 1] = {ped = ped, busy = true}
      vh.log(string.format("ViceJobs: ped %s (%s) at %.1f %.1f %.1f, visible: %s", tostring(ped),
        vh.model_name(keys[i]) or string.format("0x%X", keys[i]), at.x, at.y, at.z,
        tostring(try("ENTITY::IS_ENTITY_VISIBLE", ped))))
      return ped
    end
    vh.log(string.format("ViceJobs: the game created no ped 0x%X", keys[i]))
  end
  return nil
end

-- The seat PED sits in in V (HINT first, then 0..7), or nil.
local function seatOf(ped, v, hint)
  if ped == nil or not exists(v) then return nil end
  if hint and native("VEHICLE::GET_PED_IN_VEHICLE_SEAT", v, hint) == ped then return hint end
  for s = 0, 7 do
    if s ~= hint and native("VEHICLE::GET_PED_IN_VEHICLE_SEAT", v, s) == ped then return s end
  end
  return nil
end
local function seatedIn(ped, v, seat) return seatOf(ped, v, seat) ~= nil end

local function freeSeat(v, prefs)
  for _, s in ipairs(prefs) do
    if native("VEHICLE::IS_VEHICLE_SEAT_FREE", v, s) then return s end
  end
  return nil
end

local function wanderOff(ped)
  try("TASK::TASK_WANDER_STANDARD", ped, 10.0, 10)
  releasePed(ped)
end

local function walkTo(ped, to)
  if to then try("TASK::TASK_GO_TO_COORD_ANY_MEANS", ped, to, 1.0, nil, false, 0, -1.0)
  else wanderOff(ped) end
end

-- Getting out: normal (with animation), after 7 s with flag 16, after 10 s the ped is placed next to the vehicle. Then
-- it walks to TO (hospital entrance, building) or straight ahead.
local function startLeaving(ped, v, seat, now, to)
  leaving[#leaving + 1] = {ped = ped, veh = v, seat = seat, t0 = now, step = 0, to = to}
  try("TASK::TASK_LEAVE_ANY_VEHICLE", ped, 0, 0)
end

local function updateLeaving(now)
  for i = #leaving, 1, -1 do
    local l = leaving[i]
    local done = false
    if not alive(l.ped) then
      done = true
    elseif l.walking then
      if now - l.walking > 40000 or (l.to and dist2(posOf(l.ped), l.to) < 3) then wanderOff(l.ped) done = true end
    elseif not seatedIn(l.ped, l.veh, l.seat) then
      if now - l.t0 > 1200 then l.walking = now walkTo(l.ped, l.to) end
    elseif l.step == 0 and now - l.t0 > 7000 then
      try("TASK::TASK_LEAVE_VEHICLE", l.ped, l.veh, 16, nil, 0, 0)
      l.step = 1
    elseif l.step == 1 and now - l.t0 > 10000 then
      native("TASK::CLEAR_PED_TASKS_IMMEDIATELY", l.ped, false, false)
      if exists(l.veh) then native("ENTITY::SET_ENTITY_COORDS", l.ped, offset(l.veh, 3.2, 0.0, 0.0), false, false, false, false, -1.0) end
      l.step = 2
    elseif now - l.t0 > 14000 then
      wanderOff(l.ped)
      done = true
    end
    if done then table.remove(leaving, i) end
  end
end

local function leavingDone(ped)
  for _, l in ipairs(leaving) do if l.ped == ped then return l.walking ~= nil end end
  return true
end

-- ---- choosing targets ------------------------------------------------------------------------------------------

local recent = {}
local function remember(p)
  table.insert(recent, 1, {x = p.x, y = p.y})
  recent[9] = nil
end
local function wasRecent(p)
  for _, r in ipairs(recent) do if dist2(r, p) < 150 then return true end end
  return false
end

-- Highway: a point learned at a speed above FAST_ROAD (m/s), or a place with such a point next to it.
local function nearFastRoad(x, y, within)
  local gx, gy = x // 100, y // 100
  for i = -1, 1 do
    for j = -1, 1 do
      for _, r in ipairs(roadGrid[(gx + i) .. ":" .. (gy + j)] or {}) do
        if r.fast and dist2(r, {x = x, y = y}) < within then return true end
      end
    end
  end
  return false
end

-- Points in the ring [minD, maxD] from FROM: learned roads and map places. noFast: no highways.
local function ring(from, minD, maxD, noFast, anyRecent)
  local roads, places = {}, {}
  for _, r in ipairs(ROADS) do
    local d = dist2(r, from)
    if d >= minD and d <= maxD and (anyRecent or not wasRecent(r)) and not (noFast and r.fast) and not NOGO.has(r.x, r.y) then
      roads[#roads + 1] = {x = r.x, y = r.y, z = r.z, cx = r.cx, cy = r.cy, road = true, d = d}
    end
  end
  for _, p in ipairs(PLACES) do
    local d = dist2(p, from)
    if d >= minD and d <= maxD and (anyRecent or not wasRecent(p)) and not NOGO.has(p.x, p.y) and not (noFast and nearFastRoad(p.x, p.y, 60)) then
      places[#places + 1] = {x = p.x, y = p.y, name = p.name, area = p.area, road = false, d = d}
    end
  end
  return shuffle(roads), shuffle(places)
end

local function describe(t)
  if t.name then return t.name .. (t.area ~= "" and (", " .. t.area) or "") end
  local pl = nearestPlace(t, 600)
  if pl then return L"near: " .. pl.name .. (pl.area ~= "" and (", " .. pl.area) or "") end
  return L"nearby street"
end

-- From two lists: a road with probability ROADSHARE (if any), otherwise a place; ACCEPT(t) can reject a candidate.
local function choose(roads, places, accept, roadShare)
  local order
  if #roads > 0 and (#places == 0 or math.random() < (roadShare or 0.6)) then order = {roads, places} else order = {places, roads} end
  for _, list in ipairs(order) do
    for i = 1, math.min(#list, 40) do
      if not accept or accept(list[i]) then return list[i] end
    end
  end
  return nil
end

local function chooseScene(from)
  local lo, hi = S.ambMin * MILE, S.ambMax * MILE
  for _, r in ipairs({{lo, hi}, {lo * 0.7, hi * 1.4}, {math.min(150, lo), hi * 2}, {150, hi * 2, true}}) do
    local roads, places = ring(from, r[1], r[2], true, r[3])
    local scene = choose(roads, places, function(t)
      local _, hd = nearestHospital(t)
      return hd >= 400 and hd <= HOSPITAL_MAX_DISTANCE and (t.road or #ROADS < 300 or nearestRoad(t.x, t.y, 60) ~= nil)
    end)
    if scene then return scene end
  end
  return nil
end

-- Taxi customer: S.pickMin-S.pickMax miles from the taxi (0.1-0.8 by default), never by a highway.
local function chooseFare(from)
  local lo, hi = S.pickMin * MILE, math.max(S.pickMax * MILE - 60, S.pickMin * MILE + 100)
  -- the last two passes: a quiet area where the last fares used up the spots near by (recent ones are skipped
  -- first), then farther out: a customer is always found where the map has roads
  for _, r in ipairs({{lo, hi}, {math.min(150, lo), hi * 1.3}, {150, hi * 1.3, true}, {150, 3 * MILE, true}, {150, 8 * MILE, true}}) do
    local roads, places = ring(from, r[1], r[2], true, r[3])
    local function okSpot(c) return c.road or #ROADS < 300 or nearestRoad(c.x, c.y, 60) ~= nil end
    if r[3] then   -- spots used lately are allowed now: the one farthest from all of them, so it is not the same corner
      local best, bd = nil, -1
      for _, list in ipairs({roads, places}) do
        for i = 1, math.min(#list, 60) do
          local c = list[i]
          if okSpot(c) then
            local m = math.huge
            for _, q in ipairs(recent) do m = math.min(m, dist2(q, c)) end
            m = m + math.random() * 60
            if m > bd then best, bd = c, m end
          end
        end
      end
      if best then return best end
    else
      local t = choose(roads, places, okSpot, 0.5)
      if t then return t end
    end
  end
  return nil
end

-- Fare destination: S.tripMin-S.tripMax miles from the pickup (1-7 by default; short ones much more often: half the fares in the shortest eighth,
-- the rarest), usually a building from the map (pull up at it), never by a highway. If the map has no target that far, the nearest one.
local function chooseDestination(from)
  local r0 = math.random()
  local wantMiles = S.tripMin + (S.tripMax - S.tripMin) * r0 * r0 * r0
  -- last passes: places used lately count again, then any distance from 0.3 mile (a quiet corner of the map)
  for _, r in ipairs({{S.tripMin * MILE, S.tripMax * MILE}, {S.tripMin * MILE * 0.8, S.tripMax * MILE * 1.2},
      {S.tripMin * MILE * 0.8, S.tripMax * MILE * 1.2, true}, {0.3 * MILE, 12 * MILE, true}}) do
    local roads, places = ring(from, r[1], r[2], true, r[3])
    local want = wantMiles * MILE
    local best, bd = nil, math.huge
    local function scan(list, n)
      for i = 1, math.min(#list, n) do
        local e = math.abs(list[i].d - want)
        if e < bd then best, bd = list[i], e end
      end
    end
    if #places > 0 and math.random() < 0.8 then scan(places, 60) else scan(roads, 60) scan(places, 20) end
    if best then return best end
  end
  return nil
end

-- A spot by the road but off the carriageway: from the curb point (or from the road towards the building) away from
-- the road while IS_POINT_ON_ROAD says "road". Z: the player's height nearby (the world is loaded).
local function sidewalkSpot(t, z)
  local bx, by, dx, dy
  if t.road then
    bx, by, dx, dy = t.cx, t.cy, t.cx - t.x, t.cy - t.y
  elseif t.snapped and t.ox then
    bx, by, dx, dy = t.x, t.y, t.ox - t.x, t.oy - t.y
  else
    return vec(t.x, t.y, z)
  end
  local n = math.sqrt(dx * dx + dy * dy)
  if n < 0.1 then return vec(bx, by, z) end
  dx, dy = dx / n, dy / n
  local p = vec(bx + dx * 1.5, by + dy * 1.5, z)   -- curb + 1.5 m (when the game gives no sidewalk)
  if t.snapped then p = vec(bx + dx * 3, by + dy * 3, z) end
  if roadCheck.state == "works" then
    for _ = 1, 6 do
      if not onRoad(p) then break end
      p = vec(p.x + dx * 1.5, p.y + dy * 1.5, z)
    end
  end
  return p
end

-- A map target (not a road): near the target the mod looks for the road next to the building (the ped stands between).
local function snapTarget(t, z)
  if t.road or t.snapped or t.snapTried then return end
  t.snapTried = true
  local r = nearestRoad(t.x, t.y, 60)
  local q = r and vec(r.x, r.y, z) or snapToRoad(t, z)
  if q then
    t.ox, t.oy = t.x, t.y
    t.x, t.y, t.z, t.snapped = q.x, q.y, q.z, true
  end
end

-- ---- jobs -----------------------------------------------------------------------------------------------------

-- ---- what the player finds at the scene, and cleaning up ----------------------------------------------------------
-- Every ambulance call has a scene next to the patient: wrecked cars after a crash, the car that hit a pedestrian, a
-- fallen motorbike, frightened witnesses after a shooting, or the passer-by who called. Scene.props keeps everything
-- the mod spawned for a job (cars, witnesses, the repossessed car and its owner); once the job is over the plugin
-- deletes them when the player is far away (DELETE_ENTITY takes a pointer). Without the plugin they stay for the game.
local Scene = {props = {}, nextClean = 0}
local Truck = {}              -- truck jobs (trailers, freight), after the tow truck code
local FIRE = {}               -- fire rescue (after the truck code)
local Tow = {}                -- tow truck jobs (below, after the ambulance and taxi code)

-- The patient limps: injured locomotion, a minimum injury level and a slow walk.
function Scene.limp(ped)
  try("PED::_FAKE_SET_PED_LOCO_INJURED", ped, true, 1.0)
  try("PED::_0xD4284D0DB6C62766", ped, 3)          -- _SET_PED_MIN_INJURY_LEVEL
  try("PED::SET_PED_MOVE_RATE_OVERRIDE", ped, 0.75)
  try("PED::SET_PED_MAX_MOVE_BLEND_RATIO", ped, 1.0)
end

function Scene.keep(j, e)
  if e then
    j.props = j.props or {}
    j.props[#j.props + 1] = e
  end
  return e
end

function Scene.release(j)
  for _, e in ipairs(j.props or {}) do Scene.props[#Scene.props + 1] = e end
  j.props = nil
end

function Scene.drop(e)   -- delete now (the impounded car at the lot)
  local a, b = tostring(e):match("(%x+):(%x+)")
  if a and fxReady() then fxSend("delete " .. a .. " " .. b) return true end
  return false
end

function Scene.cleanup(now, playerPos)
  if now < Scene.nextClean or not fxReady() then return end
  Scene.nextClean = now + 3000
  for i = #Scene.props, 1, -1 do
    local e = Scene.props[i]
    if not exists(e) then table.remove(Scene.props, i)
    elseif dist2(posOf(e), playerPos) > 150 and Scene.drop(e) then table.remove(Scene.props, i) end
  end
end

-- A random model from KEYS spawned at AT facing HEADING (radians, the game's: 0 = north).
function Scene.vehicle(keys, at, heading)
  local order = shuffle({table.unpack(keys)})
  for i = 1, math.min(3, #order) do
    local v = vh.spawn_vehicle(order[i], at, heading or 0.0)
    if v then
      try("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", v, true, true)
      try("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", v, false, 0, false)
      return v, order[i]
    end
  end
  vh.log("ViceJobs: the game created no vehicle for the scene")
  return nil
end

function Scene.wreck(v)
  if not v then return end
  try("VEHICLE::SET_VEHICLE_ENGINE_HEALTH", v, 90.0)      -- smoke from the engine
  try("VEHICLE::SET_VEHICLE_BODY_HEALTH", v, 250.0)
  try("VEHICLE::SET_VEHICLE_DOOR_OPEN", v, 0, true, false)
  try("VEHICLE::SET_VEHICLE_INDICATOR_LIGHTS", v, true, true)
  try("VEHICLE::SET_VEHICLE_INDICATOR_LIGHTS", v, false, true)
end

function Scene.witness(j, at, heading, scared)
  if #pedKeys == 0 then return nil end
  local ped = vh.spawn_ped(pick(pedKeys), at, heading or 0.0)
  if not ped then return nil end
  setupPed(ped)
  if scared then try("TASK::TASK_COWER", ped, 120000, nil, 0) else try("TASK::TASK_STAND_STILL", ped, 600000) end
  return Scene.keep(j, ped)
end

-- Half the calls have a second injured person: they limp too and get into the ambulance with the first.
function Scene.second(j, at, face)
  if math.random() >= 0.5 then return end
  local ped = Scene.witness(j, at, face, false)
  if ped then Scene.limp(ped) j.ped2 = ped end
end

-- SPOT: where the patient stands; LANE: the road point next to it (or nil when the road is not known).
function Scene.stage(j, spot, lane)
  if not fxReady() then return end   -- without the plugin nothing spawned here could be removed again
  local ev = j.event or "witness"
  if Scene.ROAD[ev] then ev = "witness" end   -- the road is not known here: someone who saw it
  local nx, ny = 0, 1
  if lane then
    nx, ny = spot.x - lane.x, spot.y - lane.y
    local n = math.sqrt(nx * nx + ny * ny)
    if n > 0.1 then nx, ny = nx / n, ny / n else nx, ny = 0, 1 end
  end
  local rx, ry = -ny, nx                                   -- along the road
  local along = math.atan(-rx, ry)                         -- heading along the road
  local face = math.atan(-(-nx), -ny)                      -- a witness looking at the road
  local function at(base, a, b) return vec(base.x + rx * a + nx * b, base.y + ry * a + ny * b, spot.z + 0.4) end
  if lane and (ev == "crash" or ev == "hit" or ev == "moto") then
    local a = Scene.keep(j, (Scene.vehicle(MODELS.carList, at(lane, 6, 0), along + (ev == "crash" and 0.5 or 0))))
    if ev ~= "hit" then Scene.wreck(a) else try("VEHICLE::SET_VEHICLE_DOOR_OPEN", a, 0, false, false) end
    if ev == "crash" then Scene.wreck(Scene.keep(j, (Scene.vehicle(MODELS.carList, at(lane, -5, 0.5), along - 2.6)))) end
    if ev == "moto" and #MODELS.motoList > 0 then
      Scene.wreck(Scene.keep(j, (Scene.vehicle(MODELS.motoList, at(spot, -2.5, -1.2), along + 1.2))))
    end
    Scene.second(j, at(spot, 2.5, 0.5), face)
  else
    Scene.second(j, at(spot, 1.8, 0.6), face)
  end
  vh.log(string.format("ViceJobs: scene %s at %.1f %.1f, %d spawned", ev, spot.x, spot.y, #(j.props or {})))
end

-- Road accidents (crash, hit, moto): the cars stand on the road where it happened. For a crash the second car is
-- driven into the first (the game dents both), then both are wrecked: broken doors, burst tyres, a smoking engine.
-- The patient waits next to the wreck, even in the middle of the road; the other driver sits in their car or stands
-- by it. Returns where the patient stands.
Scene.ROAD = {crash = true, hit = true, moto = true}
function Scene.site(j, lane, side, z)
  local nx, ny = side.x - lane.x, side.y - lane.y
  local n = math.sqrt(nx * nx + ny * ny)
  if n > 0.1 then nx, ny = nx / n, ny / n else nx, ny = 0, 1 end
  local rx, ry = -ny, nx
  local along = math.atan(-rx, ry)
  local function at(a, b) return vec(lane.x + rx * a + nx * b, lane.y + ry * a + ny * b, z + 0.6) end
  local ev, spot = j.event, nil
  local a = Scene.keep(j, (Scene.vehicle(MODELS.carList, at(0, 0), along + 0.25)))
  if not a then return nil end
  if ev == "crash" then
    local b = Scene.keep(j, (Scene.vehicle(MODELS.carList, at(-8, 1.2), along - 0.35)))
    if b then try("VEHICLE::SET_VEHICLE_FORWARD_SPEED", b, 14.0, false) end
    j.wreckAt, j.wrecks = vh.ticks() + 1500, {a, b}
    spot = offset(a, -1.9, 0.6, 0.0)
    j.driverCar = b
  elseif ev == "hit" then
    try("VEHICLE::SET_VEHICLE_INDICATOR_LIGHTS", a, true, true)
    try("VEHICLE::SET_VEHICLE_INDICATOR_LIGHTS", a, false, true)
    try("VEHICLE::SET_VEHICLE_DOOR_OPEN", a, 0, false, false)
    spot = offset(a, 0.4, 4.2, 0.0)
    Scene.witness(j, offset(a, -1.9, -0.3, 0.0), along, false)
  else   -- motorbike down on the road, the car that hit it stopped behind
    local bike = Scene.keep(j, (Scene.vehicle(#MODELS.motoList > 0 and MODELS.motoList or MODELS.carList, at(7, 0.5), along + 1.4)))
    if bike then
      try("ENTITY::SET_ENTITY_ROTATION", bike, vec(0.0, 75.0, math.deg(along + 1.4)), 2, true)
      j.wreckAt, j.wrecks = vh.ticks() + 800, {bike}
      spot = offset(bike, 1.5, 0.0, 0.0)
    else
      spot = offset(a, 0.4, 4.2, 0.0)
    end
    try("VEHICLE::SET_VEHICLE_DOOR_OPEN", a, 0, false, false)
    Scene.witness(j, offset(a, -1.9, -0.3, 0.0), along, false)
  end
  vh.log(string.format("ViceJobs: road scene %s at %.1f %.1f, %d spawned", ev, lane.x, lane.y, #(j.props or {})))
  return spot
end

-- After the impact: wrecked for good, and the other driver back in their seat.
function Scene.settle(j, now)
  if not j.wreckAt or now < j.wreckAt then return end
  j.wreckAt = nil
  for _, v in ipairs(j.wrecks or {}) do
    if exists(v) then
      Scene.wreck(v)
      try("VEHICLE::SET_VEHICLE_DOOR_BROKEN", v, 1, false)
      try("VEHICLE::SET_VEHICLE_TYRE_BURST", v, 0, true, 1000.0)
      try("VEHICLE::SET_VEHICLE_DIRT_LEVEL", v, 12.0)
      try("VEHICLE::SET_VEHICLE_UNDRIVEABLE", v, true)
      try("VEHICLE::SET_VEHICLE_ENGINE_ON", v, false, true, true)
    end
  end
  if j.driverCar and exists(j.driverCar) and #pedKeys > 0 then
    local ped = Scene.witness(j, offset(j.driverCar, -1.9, 0.0, 0.0), 0.0, false)
    if ped then try("PED::SET_PED_INTO_VEHICLE", ped, j.driverCar, -1) end
  end
end

-- Ambulance doors at the back (script door ids: 2 rear left, 3 rear right, 5 boot).
function Scene.rearDoors(v, open)
  for _, d in ipairs(Scene.REAR) do
    if open then try("VEHICLE::SET_VEHICLE_DOOR_OPEN", v, d, false, false)
    else try("VEHICLE::SET_VEHICLE_DOOR_SHUT", v, d, false) end
  end
end
Scene.REAR = {3}   -- tested in game: 3 is the back door   -- the ambulance's back doors (Diagnostics > Door test shows which door is which)
function Scene.rearPoint(v) return offset(v, 0.0, -4.4, 0.0) end


local job = nil               -- the current job
local duty = nil              -- duty: {kind, veh, since, nextAt}; ends with the job
local lastJobEnd = -100000
local test = nil              -- "Passenger test" from diagnostics
local policeIgnored = false

local function est(d) return d * 1.35 / 15 + 15 end   -- rough driving time (s): winding roads, ~54 km/h

local build                   -- builds the menu pages (below)

local function addHistory(kind, pay, text)
  table.insert(history, 1, string.format("%s|%d|%s", kind, round(pay), (text:gsub("|", "/"))))
  history[13] = nil
end

-- Taxi: a model from TAXI_MODELS with at least one taxi part on the car (TAXI sign; colour does not matter). Also
-- returns the number of taxi parts and whether the part list was complete (read from the game).
local taxiPartSet = {}
for key, m in pairs(TAXI_MODELS) do
  taxiPartSet[key] = {}
  for _, id in ipairs(m.parts) do taxiPartSet[key][id] = true end
  for _, id in ipairs(m.kits or {}) do taxiPartSet[key][id] = true end
end
local function taxiInfo(v)
  local key = vh.model_key(v)
  local set = taxiPartSet[key]
  if not set then return false, 0, true end
  local ok, parts, full = pcall(vh.vehicle_parts, v)
  if not ok or type(parts) ~= "table" then return true, 0, false end  -- parts cannot be read: the model alone
  local n = 0
  for _, id in ipairs(parts) do if set[id] then n = n + 1 end end
  if n > 0 then return true, n, full end
  return not full and #parts == 0, 0, full  -- list incomplete and empty: ViceHook cannot read parts of this game version
end

local function jobVehicleKind(v)
  local key = vh.model_key(v)
  if AMBULANCE_MODELS[key] then return "amb" end
  local name = vh.model_name(key)
  if name and name:lower():find("ambul") then return "amb" end
  if MODELS.tow[key] then return "tow" end
  if FIRE.isTruck(v) then return "fire" end
  if DATA.trucking and MODELS.truck[key] then return "truck" end
  if DATA.trucking and S.hitchJobs and not MODELS.tow[key] and Truck.hasHitch(v) then return "truck" end
  if (taxiInfo(v)) then return "taxi" end
  if S.anyCar and MODELS.car[key] then return "taxi" end
  return nil
end

local function kindName(k)
  return ({amb = L"Ambulance", tow = L"Tow truck", truck = L"Truck", fire = L"Fire rescue"})[k] or L"Taxi"
end

local function targetIcon()
  if not job then return nil end
  if job.phase == "to_pickup" or job.phase == "boarding" then return job.kind == "amb" and ICON.patient or ICON.fare end
  return ICON.goal
end

local function currentTarget()
  if not job then return nil end
  if job.phase == "to_drop" or job.phase == "dropoff" then return job.dest end
  return job.pickSpot or job.pickup
end

local function routeTo(t, z)
  blipShow(t, targetIcon())
  gps.set(t, z)
end

local function nextCallIn(now, first)
  if duty then duty.nextAt = now + (first and math.random(6000, 12000) or math.random(12000, 22000)) end
end

-- End of a job. OK: done (PAY: the pay). The shift ends too (the next job needs another honk).
local function finish(ok, text, pay, now, endDuty)
  local j = job
  if not j then return end
  vh.log(string.format("ViceJobs: %s job %s: %s ($%d)", j.kind, ok and "done" or "ended", tostring(text), pay or 0))
  job = nil
  lastJobEnd = now
  if j.owner and alive(j.owner) then wanderOff(j.owner) end
  Scene.release(j)
  blipHide()
  gps.clear()
  if j.extra then Scene.groupOut(j, now, nil) end
  if j.ped2 and j.ped2In and not j.left and alive(j.ped2) then   -- the second patient gets out too
    if seatedIn(j.ped2, j.veh, j.ped2In) then startLeaving(j.ped2, j.veh, j.ped2In, now, nil) else wanderOff(j.ped2) end
  end
  if j.ped and not j.left then
    if seatedIn(j.ped, j.veh, j.seat) then startLeaving(j.ped, j.veh, j.seat, now, nil)
    else wanderOff(j.ped) end
  end
  pay = pay or 0
  if ok then
    stats.earned = stats.earned + pay
    stats[j.kind] = stats[j.kind] + 1
    stats.best = math.max(stats.best, pay)
    if pay > 0 then Bank.queue(pay) end
  else
    stats.failed = stats.failed + 1
  end
  stats.driven = stats.driven + j.driven
  addHistory(j.kind, pay, text)
  duty = nil   -- the next job only after another honk
  if not endDuty then show("status", L"Honk to take the next job", nil, nil, 7000) end
  save()
  if build then build() end
end

local function fail(text, now, endDuty)
  show("fail", L"JOB CANCELLED", text, nil, 6000)
  sound("fail")
  finish(false, text, 0, now, endDuty)
end

local function startJob(kind, v, now)
  local p = posOf(v)
  local j = {kind = kind, veh = v, phase = "to_pickup", t0 = now, h0 = healthOf(v), damage = 0, driven = 0,
    lastPos = p, waitMs = 0, condition = 100, shownCondition = 100}
  if kind == "amb" then
    local scene = chooseScene(p)
    if not scene then
      local h, hd = nearestHospital(p)
      show("status", L"Dispatch: no calls in this area", string.format(L"nearest hospital (%s) is %s away", h.name, distText(hd)), nil, 6000)
      return false
    end
    attachToRoad(scene)
    scene.d = dist2(scene, p)
    local hosp, hd = nearestHospital(scene)
    j.pickup, j.hospital, j.dest = scene, hosp, {x = hosp.x, y = hosp.y, z = hosp.z, name = hosp.name, area = hosp.area}
    j.dest.radius = hosp.radius
    local call = pick(AMB_CALLS)
    j.call, j.event = call[1], call[2]
    j.estPickup, j.estDrop = est(scene.d), est(hd)
    j.straight = scene.d + hd
  elseif kind == "fire" then
    if not FIRE.start(j, p) then show("status", L"Dispatch: no calls in this area", L"Head back to the city.", nil, 5000) return false end
  elseif kind == "truck" then
    if not Truck.start(j, p) then show("status", L"Dispatch: no freight in this area", L"Head to an industrial area.", nil, 5000) return false end
  elseif kind == "tow" then
    if not Tow.start(j, p) then show("status", L"Dispatch: no cars to tow in this area", L"Head back to the city.", nil, 5000) return false end
  else
    local fare = chooseFare(p)
    if not fare then show("status", L"Dispatch: no customers in this area", L"Head back to the city.", nil, 5000) return false end
    attachToRoad(fare)
    fare.d = dist2(fare, p)
    j.pickup = fare
    j.call = pick(TAXI_CALLS)
    j.estPickup = est(fare.d)
  end
  remember(j.pickup)
  j.pickup.radius = 25
  j.deadline = now + math.max(120, j.estPickup * (kind == "amb" and 2.5 or 3.0)) * 1000
  if kind == "tow" or kind == "truck" or kind == "fire" then j.pickup.radius = 60 end
  if kind == "truck" then j.deadline = now + math.max(300, j.estPickup * 3.5) * 1000 end
  job = j
  routeTo(j.pickup, p.z)
  sound("radio")
  show("radio", ({amb = L"DISPATCH → AMBULANCE", tow = L"DISPATCH → TOW TRUCK", truck = L"DISPATCH → TRUCK", fire = L"DISPATCH → FIRE RESCUE"})[kind] or L"DISPATCH → TAXI", L(j.call) .. ".", L"Location: " .. describe(j.pickup) ..
    " (" .. distText(j.pickup.d) .. ")", 9000)
  if build then build() end
  return true
end

-- Fuel on duty: the plugin keeps only FX.fuelFactor of what the game burnt (5 times less consumption).
-- A command every 2 s; without one the plugin goes back to normal consumption after 6 s.
FX.fuelFactor = 0.2
function FX.fuel(now, v, isDriver)
  if not (duty and v and v == duty.veh and isDriver and fxReady()) or now < (FX.fuelAt or 0) then return end
  FX.fuelAt = now + 2000
  local a, b = tostring(v):match("(%x+):(%x+)")
  if a then fxSend(string.format("fuel %s %s %.2f", a, b, FX.fuelFactor)) end
end

-- Sidewalk from the game: the plugin asks GET_SAFE_COORD_FOR_PED (pavement only) when the player is ~280 m from the
-- customer; the answer is in safe.txt: "<id> 1 x y z" or "<id> 0".
function FX.askPavement(j, v)
  if j.safeId or j.ped or j.virtual or not (S.realPeds or j.kind == "tow") or not fxReady() then return end
  local vp = posOf(v)
  snapTarget(j.pickup, vp.z)
  if not (j.pickup.road or j.pickup.snapped) then return end
  local spot = sidewalkSpot(j.pickup, (j.pickup.z or vp.z) + 0.3)
  FX.safeSeq = (FX.safeSeq or 0) + 1
  j.safeId, j.safeAt = FX.safeSeq, vh.ticks()
  fxSend(string.format("safe %d %.2f %.2f %.2f", j.safeId, spot.x, spot.y, spot.z))
end
function FX.pavement(j)
  for line in (vh.read_file("safe.txt") or ""):gmatch("[^\n]+") do
    local id, ok, x, y, z = line:match("^(%d+) (%d)%s*(%S*)%s*(%S*)%s*(%S*)")
    if tonumber(id) == j.safeId then
      if ok ~= "1" then return false end
      local q = vec(tonumber(x) or 0, tonumber(y) or 0, (tonumber(z) or 0) + 0.3)
      local far = dist2(q, j.pickup) > 30 or math.abs(q.z - (j.pickup.z or q.z)) > 8
      if far then return false end
      return q
    end
  end
  return nil
end

-- The ped at the pickup when the player is near (world loaded): stands on the sidewalk, and the waypoint moves to it.
local function preparePassenger(j, v)
  if j.ped or j.virtual or j.pedTried then return end
  if not j.safeId and S.realPeds and Bank.fx and vh.ticks() - j.t0 < 3500 then return end   -- close call: ask the game first
  local paved = j.safeId and FX.pavement(j)
  if paved == nil and j.safeId and vh.ticks() - j.safeAt < 1500 then return end   -- waits a moment for the plugin
  j.pedTried = true
  local vp = posOf(v)
  snapTarget(j.pickup, vp.z)
  if not S.realPeds then j.virtual = true return end
  if not (j.pickup.road or j.pickup.snapped) then j.sideSpawn = true return end  -- sidewalk unknown: next to the car
  local spot = paved or sidewalkSpot(j.pickup, (j.pickup.z or vp.z) + 0.3)
  local roadScene = false
  if j.kind == "amb" and Scene.ROAD[j.event] and fxReady() then
    local lane = vec(j.pickup.x, j.pickup.y, vp.z)
    local side = j.pickup.road and vec(j.pickup.cx, j.pickup.cy, vp.z) or vec(j.pickup.ox or spot.x, j.pickup.oy or spot.y, vp.z)
    local at = Scene.site(j, lane, side, (j.pickup.z or vp.z))
    if at then spot, roadScene = at, true end
  end
  vh.log(string.format("ViceJobs: customer spot %.1f %.1f %.1f (%s)", spot.x, spot.y, spot.z,
    paved and "sidewalk from the game" or "beside the road"))
  j.pickSpot = {x = spot.x, y = spot.y, z = spot.z}
  remember(j.pickSpot)   -- where the customer really stands (the game's sidewalk), not only the spot asked for
  routeTo(j.pickSpot, vp.z)
  local heading = math.atan(j.pickup.y - spot.y, j.pickup.x - spot.x) - math.pi / 2  -- facing the road
  local ped = acquirePed(spot, heading, vp)
  if not ped then j.virtual = true return end
  j.ped = ped
  try("TASK::TASK_STAND_STILL", ped, 600000)
  if j.kind == "taxi" then
    j.thief = Scene.FORCE == "thief" or (Scene.ODDS.thief > 0 and math.random() < Scene.ODDS.thief)
    if Scene.FORCE == "thief" then Scene.FORCE, Scene.FORCE_I = nil, 1 end
    Scene.group(j, spot, heading, vp)
  end
  if j.kind == "amb" then
    Scene.limp(ped)
    if not roadScene then
      Scene.stage(j, spot, j.pickup.road and vec(j.pickup.x, j.pickup.y, spot.z) or (j.pickup.snapped and vec(j.pickup.x, j.pickup.y, spot.z)))
    end
  end
end

local function stopped(v) return speedOf(v) < 1.5 end

local function boarded(j, now)
  j.waitMs = j.waitMs + (now - (j.boardAt or now))
  j.phase = "to_drop"
  j.loadAt = now
  j.loadDamage = j.damage
  local z = posOf(j.veh).z
  if j.kind == "taxi" then
    local dest = chooseDestination(j.pickup)
    if not dest then fail(L"The customer changed their mind: no route to the destination.", now) return end
    j.dest = dest
    remember(dest)
    dest.radius = 30
    j.tripStraight = dist2(j.pickup, dest)
    j.estDrop = est(j.tripStraight)
    j.deadline = now + (j.estDrop * 2.5 + 90) * 1000
    show("info", L"Customer on board", string.format(L"Trip to: %s (%s)", describe(dest),
      (string.format(L"%.1f mi", j.tripStraight / MILE):gsub("(%d)%.(%d)", LANG.code == "en" and "%1.%2" or "%1,%2"))), nil, 5000)
    speak(j.seat, "greet")
    sound("start")

  else
    j.deadline = nil
    j.decayAfter = now + (j.estDrop * 1.6 + 30) * 1000
    show("info", L"Patient on board", string.format(L"Drive to: %s. Patient condition: 100%%", j.dest.name), nil, 5000)
  end
  routeTo(j.dest, z)
  if build then build() end
end

local function updateBoarding(j, v, now)
  if not stopped(v) then
    if dist2(posOf(v), j.boardPos) > 30 then
      j.phase = "to_pickup"
      if j.ped and not j.virtual then try("TASK::TASK_STAND_STILL", j.ped, 600000) end
      j.enterAt = nil
    end
    return
  end
  if j.sideSpawn and not j.ped and not j.virtual then   -- the ped comes from behind the car once the player stops
    j.ped = acquirePed(offset(v, 3.0, -1.0, 0.0), 0.0, posOf(v))
    if not j.ped then j.virtual = true end
    if j.ped and j.kind == "amb" then Scene.limp(j.ped) end
  end
  if j.virtual then
    if now - j.boardAt > 2500 then boarded(j, now) end
    return
  end
  if not alive(j.ped) then j.ped = nil j.virtual = true return end
  if j.seat then
    local at = seatOf(j.ped, v, j.seat)
    if at then j.seat = at boarded(j, now) return end
  end
  if not j.enterAt and j.thief and j.kind == "taxi" then   -- an ambush: the "fare" goes for the driver
    Scene.steal(j, now)
    return
  end
  if not j.enterAt then
    j.seat = freeSeat(v, j.kind == "amb" and {1, 2, 0} or {2, 1, 0})   -- ambulance: at the back (rear doors)
    if not j.seat then wanderOff(j.ped) j.ped, j.virtual = nil, true return end
    if j.kind == "amb" then   -- the patient walks round to the open rear doors and climbs in there
      Scene.rearDoors(v, true)
      j.rear = Scene.rearPoint(v)
      try("TASK::TASK_GO_TO_COORD_ANY_MEANS", j.ped, j.rear, 1.0, nil, false, 0, -1.0)
    else
      try("TASK::TASK_ENTER_VEHICLE", j.ped, v, 20000, j.seat, 1.0, 1)
    end
    j.enterAt = now
    vh.log(string.format("ViceJobs: ped %s gets into seat %d", tostring(j.ped), j.seat))
  elseif j.rear and not j.warped and (dist2(posOf(j.ped), j.rear) < 1.8 or now - j.enterAt > 18000) then
    try("PED::SET_PED_INTO_VEHICLE", j.ped, v, j.seat)
    j.warped, j.shutAt = now, now + 1200
  elseif not j.warped and now - j.enterAt > 22000 then
    vh.log("ViceJobs: the ped did not get in within 22 s: SET_PED_INTO_VEHICLE")
    try("PED::SET_PED_INTO_VEHICLE", j.ped, v, j.seat)
    j.warped = now
  elseif j.warped and now - j.warped > 3000 then
    vh.log("ViceJobs: the ped did not sit in the vehicle; the job goes on without it")
    wanderOff(j.ped)
    j.ped, j.virtual = nil, true
    boarded(j, now)
  end
end

-- Ambulance pay: $80 + speed (up to 60) + distance (up to 50) + patient condition (up to 60), $80-250; at 100 %: x2.
local function ambulancePay(j, now)
  if j.damage >= AMB_PAY.heavy then return 0, nil end
  local elapsed = math.max(1, (now - j.t0 - j.waitMs) / 1000)
  local expected = j.estPickup + j.estDrop + 20
  local speed = clamp((expected / elapsed - 0.6) / 0.8, 0, 1)
  local driven = math.min(j.driven, j.straight * 1.8)
  local dist = clamp(driven / AMB_PAY.distFull, 0, 1)
  local care = clamp(1 - j.damage / AMB_PAY.heavy, 0, 1) * clamp(j.condition / 100, 0, 1)
  local parts = {speed = round(speed * AMB_PAY.speed), dist = round(dist * AMB_PAY.dist), care = round(care * AMB_PAY.care)}
  local total = clamp(AMB_PAY.base + parts.speed + parts.dist + parts.care, AMB_PAY.min, AMB_PAY.max)
  parts.bonus = j.condition >= 99.5
  if parts.bonus then total = total * 2 end
  if j.ped2In then total = total * 1.5 end   -- two patients
  return round(total * S.ambMult), parts
end

-- Taxi: $10 + $22 per mile (straight from pickup to destination). Collisions during the fare lower the pay, at most to
-- 30 % (never to zero); a tip of up to 30 % only for a quick fare without collisions.
local function taxiPay(j, now)
  local hit = math.max(0, j.damage - (j.loadDamage or 0))
  local miles = j.tripStraight / MILE
  local share = math.max(TAXI_PAY.floor, 1 - hit * TAXI_PAY.perDamage)
  local fare = (TAXI_PAY.flag + TAXI_PAY.perMile * miles) * share
  local elapsed = math.max(1, (now - j.loadAt) / 1000)
  local speed = clamp((j.estDrop / elapsed - 0.6) / 0.8, 0, 1)
  local tipShare = hit < 0.02 and 1 or (hit < 0.06 and 0.5 or 0)
  local tip = fare * TAXI_PAY.tip * speed * tipShare
  local group = 1 + 0.3 * (j.groupPaid or Scene.groupIn(j))
  return math.max(1, round((fare + tip) * group * S.taxiMult)), {fare = round(fare), tip = round(tip), share = share}
end

-- The second patient follows the first to the rear doors and gets in; when the ambulance leaves first, at once.
function Scene.board2(j, v, now)
  if not j.ped2 or j.ped2In or j.ped2Gone then return end
  if not alive(j.ped2) then j.ped2Gone = true return end
  if not j.ped2Walk then
    if not j.enterAt and j.phase ~= "to_drop" then return end
    j.ped2Walk = now
    try("TASK::TASK_GO_TO_COORD_ANY_MEANS", j.ped2, Scene.rearPoint(v), 1.0, nil, false, 0, -1.0)
    return
  end
  if j.phase == "to_drop" or dist2(posOf(j.ped2), Scene.rearPoint(v)) < 1.8 or now - j.ped2Walk > 18000 then
    local seat = freeSeat(v, {2, 1, 0})
    if not seat then wanderOff(j.ped2) j.ped2Gone = true return end
    try("PED::SET_PED_INTO_VEHICLE", j.ped2, v, seat)
    j.ped2In = seat
    vh.log("ViceJobs: the second patient got in, seat " .. seat)
  end
end

-- Taxi: 1 to 3 passengers (one most often: 70 %, two 20 %, three 10 %). The others stand by the first, get in with
-- them and get out with them; each one adds 30 % to the fare.
Scene.ODDS = {two = 0.20, three = 0.10, thief = 0.03}   -- tests set them to 0 when they need one fare
function Scene.group(j, spot, heading, vp)
  local r = (Scene.ODDS.two + Scene.ODDS.three > 0) and math.random() or 1
  local n = r < Scene.ODDS.three and 2 or (r < Scene.ODDS.three + Scene.ODDS.two and 1 or 0)
  if Scene.FORCE == "two" then n = 1 elseif Scene.FORCE == "three" then n = 2 end
  if Scene.FORCE == "two" or Scene.FORCE == "three" then Scene.FORCE, Scene.FORCE_I = nil, 1 end
  j.extra = {}
  for i = 1, n do
    local side = i == 1 and 1.0 or -1.0
    local ped = acquirePed(vec(spot.x + side * 1.1, spot.y + 0.6 * i, spot.z), heading, vp)
    if ped then
      try("TASK::TASK_STAND_STILL", ped, 600000)
      j.extra[#j.extra + 1] = {ped = ped}
    end
  end
  if #j.extra > 0 then vh.log("ViceJobs: a group of " .. (#j.extra + 1)) end
end

-- A rare fare (taxi): one who tries to steal the taxi at the destination (3 %).
function Scene.taxiEvents(j, p, v, now)
  if j.phase ~= "to_drop" then return end
  if j.unsteerAt and now >= j.unsteerAt then j.unsteerAt = nil try("VEHICLE::SET_VEHICLE_STEER_BIAS", v, 0.0) end
end

-- The thief: out of the back and for the driver's door. Taken: the taxi is gone and the job too. Kept for 25 s, or
-- the thief down: no fare.
function Scene.steal(j, now)
  j.stealAt = now
  j.phase = "theft"
  -- as the tow job's owner: they fight the driver; once the driver is out of the taxi, the thief gets in and drives off
  local p = me()
  try("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", j.ped, false)
  try("ENTITY::SET_ENTITY_INVINCIBLE", j.ped, false)
  try("TASK::TASK_COMBAT_PED", j.ped, p, 0, 16, 120000, 0)
  j.crew = {}
  for _, e in ipairs(j.extra or {}) do   -- the others are in on it
    if alive(e.ped) then
      try("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", e.ped, false)
      try("TASK::TASK_COMBAT_PED", e.ped, p, 0, 16, 120000, 0)
      j.crew[#j.crew + 1] = e.ped
    end
  end
  j.extra = nil
  gps.clear()
  blipHide()
  show("fail", L"AMBUSH!", L"The fare is a carjacker: drive off or fight back!", nil, 5000)
  sound("status")
  vh.log("ViceJobs: the fare goes for the driver's seat")
end

function Scene.theft(j, now)
  local p = me()
  if not alive(j.ped) then
    for _, q in ipairs(j.crew or {}) do wanderOff(q) end
    show("done", L"AMBUSH STOPPED", L"You fought off the carjacker. No fare.", nil, 6000)
    finish(false, L"The fare tried to steal your taxi.", 0, now)
    return true
  end
  if p and vehicleOf(p) ~= j.veh and not j.thiefIn then   -- the driver is out: the thief goes for the wheel
    j.thiefIn = now
    try("TASK::CLEAR_PED_TASKS", j.ped, true, false)
    try("TASK::TASK_ENTER_VEHICLE", j.ped, j.veh, 10000, -1, 2.0, 1)
  elseif j.thiefIn and p and vehicleOf(p) == j.veh then   -- back in: the fight goes on
    j.thiefIn = nil
    try("TASK::TASK_COMBAT_PED", j.ped, p, 0, 16, 120000, 0)
  end
  if native("VEHICLE::GET_PED_IN_VEHICLE_SEAT", j.veh, -1) == j.ped then
    try("TASK::TASK_VEHICLE_DRIVE_WANDER", j.ped, j.veh, 30.0, 0, false)
    try("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", j.ped, false)
    j.ped = nil
    show("fail", L"TAXI STOLEN", L"The fare drove off with your taxi.", nil, 6000)
    sound("fail")
    finish(false, L"Your taxi was stolen by the fare.", 0, now, true)
    return true
  end
  local gone = dist2(posOf(j.veh), posOf(j.ped)) > 40 and p and vehicleOf(p) == j.veh
  if gone or (now - j.stealAt > 60000 and not j.thiefIn) then
    for _, q in ipairs(j.crew or {}) do wanderOff(q) end
    wanderOff(j.ped)
    show("done", L"AMBUSH ESCAPED", L"You kept your taxi. No fare.", nil, 6000)
    finish(false, L"A carjacker posed as a fare. You kept your taxi.", 0, now)
    return true
  end
  return false
end

function Scene.boardGroup(j, v, now)
  for _, e in ipairs(j.extra or {}) do
    if not e.seat and not e.gone then
      if not alive(e.ped) then e.gone = true
      elseif not e.walk and (j.enterAt or j.phase == "to_drop") then
        local seat
        for _, s2 in ipairs({1, 2, 0}) do
          local taken = s2 == j.seat or not native("VEHICLE::IS_VEHICLE_SEAT_FREE", v, s2)
          for _, o in ipairs(j.extra) do if o.want == s2 then taken = true end end
          if not taken then seat = s2 break end
        end
        if not seat then wanderOff(e.ped) e.gone = true
        else
          e.want, e.walk = seat, now
          try("TASK::TASK_ENTER_VEHICLE", e.ped, v, 20000, seat, 1.0, 1)
        end
      elseif e.walk and (seatedIn(e.ped, v, e.want) or now - e.walk > 15000 or (j.phase == "to_drop" and now - e.walk > 6000)) then
        if not seatedIn(e.ped, v, e.want) then try("PED::SET_PED_INTO_VEHICLE", e.ped, v, e.want) end
        e.seat = e.want
      end
    end
  end
end

function Scene.groupOut(j, now, to)
  for _, e in ipairs(j.extra or {}) do
    if e.seat and alive(e.ped) then startLeaving(e.ped, j.veh, e.seat, now, to)
    elseif alive(e.ped) then wanderOff(e.ped) end
  end
  j.extra = nil
end

function Scene.groupIn(j)
  local n = 0
  for _, e in ipairs(j.extra or {}) do
    if alive(e.ped) and try("PED::IS_PED_IN_VEHICLE", e.ped, j.veh, false, false, false) == true then n = n + 1 end
  end
  return n
end

-- On arrival: the passenger gets out (animation) and walks to the hospital or building; then the pay.
local function arrive(j, now)
  j.phase = "dropoff"
  j.dropAt = now
  local to = j.kind == "amb" and vec(j.hospital.x, j.hospital.y, j.hospital.z or posOf(j.veh).z)
    or (j.dest.ox and vec(j.dest.ox, j.dest.oy, posOf(j.veh).z)) or nil
  if j.ped and not j.virtual and seatedIn(j.ped, j.veh, j.seat) then
    if j.kind == "amb" then   -- out through the rear doors, then into the hospital
      Scene.rearDoors(j.veh, true)
      native("TASK::CLEAR_PED_TASKS_IMMEDIATELY", j.ped, false, false)
      native("ENTITY::SET_ENTITY_COORDS", j.ped, Scene.rearPoint(j.veh), false, false, false, false, -1.0)
      leaving[#leaving + 1] = {ped = j.ped, veh = j.veh, seat = j.seat, t0 = now, step = 0, to = to, walking = now}
      walkTo(j.ped, to)
      if j.ped2In and alive(j.ped2) then
        native("TASK::CLEAR_PED_TASKS_IMMEDIATELY", j.ped2, false, false)
        native("ENTITY::SET_ENTITY_COORDS", j.ped2, offset(j.veh, 1.0, -4.6, 0.0), false, false, false, false, -1.0)
        walkTo(j.ped2, to)
      end
      j.shutAt = now + 2500
    else
      j.groupPaid = Scene.groupIn(j)
      startLeaving(j.ped, j.veh, j.seat, now, to)
      Scene.groupOut(j, now, to)
    end
    j.left = true
  end
  gps.clear()
  blipHide()
end

local function complete(j, now)
  if j.kind == "amb" then
    local pay, parts = ambulancePay(j, now)
    if pay > 0 then
      show("done", L"JOB COMPLETE", "+" .. money(pay), parts.bonus and L"x2 bonus: patient delivered at 100%" or
        string.format(L"Patient handed over (condition %d%%)", round(j.condition)), 7000)
      sound("done")
      finish(true, L"Patient delivered: " .. j.dest.name, pay, now)
    else
      show("fail", L"PATIENT DELIVERED", L"No pay", string.format(L"ambulance badly damaged (%d%%)", round(j.damage * 100)), 6000)
      sound("fail")
      finish(true, L"Delivered, ambulance damaged", 0, now)
    end
  else
    local pay, parts = taxiPay(j, now)
    local why = parts.share < 1 and string.format(L"collisions: pay %d%%", round(parts.share * 100))
      or (parts.tip > 0 and (L"tip " .. money(parts.tip)) or L"no tip")
    if (j.groupPaid or 0) > 0 then
      why = why .. string.format(L", %d passengers: +%d%%", j.groupPaid + 1, j.groupPaid * 30)
    end
    vh.log(string.format("ViceJobs: fare %d passenger(s)", (j.groupPaid or 0) + 1))
    show("done", L"FARE COMPLETE", "+" .. money(pay), why, 7000)
    sound("done")
    finish(true, L"Fare: " .. describe(j.dest), pay, now)
  end
end

-- Hits: the patient loses condition (a message on each change), the passenger screams or swears.
local function onHit(j, now, step)
  if j.phase ~= "to_drop" or j.kind == "tow" or j.kind == "truck" then return end
  if not j.lastSpeech or now - j.lastSpeech > 5000 then
    j.lastSpeech = now
    if j.kind == "amb" then
      speak(j.seat, "scared")
      if j.ped then try("AUDIO::PLAY_PAIN", j.ped, 1, 0.0, false, false) end
    else
      speak(j.seat, (j.damage - (j.loadDamage or 0)) > 0.06 and "angry" or "scared")
    end
  end
  if j.kind == "taxi" and (not j.lastPayNote or now - j.lastPayNote > 4000) and step > 0.004 then
    j.lastPayNote = now
    local share = math.max(TAXI_PAY.floor, 1 - (j.damage - (j.loadDamage or 0)) * TAXI_PAY.perDamage)
    show("status", L"Unhappy customer", string.format(L"fare pay: %d%%", round(share * 100)), nil, 3500)
  end
end

local function updateCondition(j, now)
  local hit = math.max(0, j.damage - j.loadDamage)
  local decay = j.decayAfter and now > j.decayAfter and (now - j.decayAfter) / 1000 * 0.5 or 0
  j.condition = clamp(100 - hit * 250 - decay, 0, 100)
  local shown = j.shownCondition
  local c = math.floor(j.condition + 0.5)
  if c < shown and (shown - c >= 3 or (now - (j.conditionAt or 0) > 1500 and c < shown)) then
    show("status", string.format(L"Patient condition: %d%% → %d%%", shown, c), nil, nil, 3500)
    sound("status")
    j.shownCondition, j.conditionAt = c, now
  end
end

local function keepRoute(j, v, now)  -- the game removes the waypoint on arrival, or the player removed it: restore it when far
  if now < (j.gpsCheckAt or 0) then return end
  j.gpsCheckAt = now + 5000
  local t = currentTarget()
  if S.gps and t and (j.phase == "to_pickup" or j.phase == "to_drop") and try("HUD::IS_WAYPOINT_ACTIVE") == false
      and dist2(posOf(v), t) > 150 then
    gps.set(t, posOf(v).z)
  end
end

-- ---- tow truck: repossession ------------------------------------------------------------------------------------
-- The horn in a tow truck (with a hook and crane) starts duty. Dispatch sends you to a parked car up to 5 miles away
-- (roadside, a car park, a petrol station, a shop, a driveway). Hook it up, tow it to the nearest police impound lot.
-- Pay by the distance towed and the car's damage: up to $300 undamaged, nothing at 80 %. Sometimes the owner is next
-- to the car and fights for it. The police ignore the player during the job.
-- Car owners who fight for the car: a few have a gun. The chance is the same for every owner, set on the Tow truck
-- page (8 % in the day by default), twice as high at night (20:00-6:00) and 1.5 times for an expensive car.
-- The gun is the game's basic cheat loadout (_GIVE_WEAPON_COLLECTION_TO_PED, as Kerosene gives weapons).
Tow.PREMIUM = {banshee = true, elegy = true, neon = true, comet7 = true, raiden = true, jubilee = true, windsor2 = true,
  zion2 = true, baller2 = true, xls = true, dubsta = true, schafter3 = true, cypher = true}
function Tow.armedChance(carName)
  local h = try("CLOCK::GET_CLOCK_HOURS") or 12
  local night = h >= 20 or h < 6
  return math.min(0.9, S.armed / 100 * (night and 2 or 1) * (Tow.PREMIUM[carName] and 1.5 or 1))
end

Tow.PARK = {"park", "garage", "gas", "station", "market", "store", "shop", "motel", "hotel", "apartment",
  "condo", "house", "plaza", "mall", "center", "diner", "bar", "restaurant", "dealership"}

function Tow.spot(from)
  local function ok(c)
      local _, ld = Tow.impound(c)
      if ld < 800 then return false end   -- a tow worth the name
      if c.road then return true end
      if not nearestRoad(c.x, c.y, 60) then return false end   -- the road next to it must be known (a curb to park at)
      local n = c.name:lower()
      for _, w in ipairs(Tow.PARK) do if n:find(w, 1, true) then return true end end
      return false
  end
  for _, r in ipairs({{S.towMin * MILE, S.towMax * MILE}, {S.towMin * MILE * 0.7, S.towMax * MILE * 1.3}}) do
    local roads, places = ring(from, r[1], r[2], true)
    local t = choose(roads, places, ok, 0.5)
    if t then return t end
  end
  -- nothing in range (an island, the countryside): one of the nearest cars anywhere on the map
  local roads, places = ring(from, 150, 60 * MILE, true)
  local all = {}
  for _, c in ipairs(roads) do if ok(c) then all[#all + 1] = c end end
  for _, c in ipairs(places) do if ok(c) then all[#all + 1] = c end end
  table.sort(all, function(a, b) return dist2(a, from) < dist2(b, from) end)
  return all[math.random(1, math.min(5, #all))] or nil
end

function Tow.impound(p)
  local best, bd
  local bi
  for i, l in ipairs(DATA.impounds) do
    local d = dist2(l, p)
    if not best or d < bd then best, bd, bi = l, d, i end
  end
  return best, bd, bi
end

function Tow.start(j, p)
  local t = Tow.spot(p)
  if not t then return false end
  t.d = dist2(t, p)
  j.pickup = t
  j.call = pick(DATA.towCalls)
  j.estPickup = est(t.d)
  j.owned = math.random() < 0.35
  return true
end

-- The car, parked by the curb (1 m in from it) along the road, once the player is near (the world is loaded).
function Tow.spawnCar(j, here, paved)
  local t = j.pickup
  snapTarget(t, here.z)
  local lx, ly, cx, cy
  if t.road then lx, ly, cx, cy = t.x, t.y, t.cx, t.cy
  elseif t.snapped and t.ox then
    lx, ly = t.x, t.y
    local dx, dy = t.ox - t.x, t.oy - t.y
    local n = math.max(0.1, math.sqrt(dx * dx + dy * dy))
    cx, cy = t.x + dx / n * 4.5, t.y + dy / n * 4.5
  end
  if not lx then return false end
  local at, heading
  do
    local nx, ny = cx - lx, cy - ly
    if paved then nx, ny = paved.x - lx, paved.y - ly end
    local n = math.max(0.1, math.sqrt(nx * nx + ny * ny))
    nx, ny = nx / n, ny / n
    if paved and n > 3 then   -- just off the sidewalk the game gives: parked at the curb
      at = vec(paved.x - nx * 2.3, paved.y - ny * 2.3, paved.z + 0.4)
    else
      at = vec(lx + nx * 3.4, ly + ny * 3.4, here.z + 0.5)
    end
    heading = math.atan(ny, nx) + (math.random() < 0.5 and 0 or math.pi)   -- along the road (game heading of (-ny, nx)), either way
    j.side = {nx = nx, ny = ny}
  end
  local car, key = Scene.vehicle(MODELS.carList, at, heading)
  if not car then return false end
  Scene.keep(j, car)
  try("VEHICLE::SET_VEHICLE_DOORS_LOCKED", car, 2)
  j.car, j.carKey, j.carH0 = car, key, healthOf(car)
  j.carName = vh.model_name(key) or "car"
  j.pickSpot = posOf(car)
  routeTo(j.pickSpot, here.z)
  if j.owned and j.side then
    local o = vec(at.x + j.side.nx * 2.2, at.y + j.side.ny * 2.2, at.z)
    j.owner = Scene.witness(j, o, heading, false)
    j.ownerArmed = j.owner ~= nil and math.random() < Tow.armedChance(j.carName)
  end
  vh.log(string.format("ViceJobs: tow target %s at %.1f %.1f (%s)%s", j.carName, at.x, at.y,
    paved and "at the curb by the sidewalk" or "beside the lane", j.owner and ", owner there" or ""))
  return true
end

function Tow.hooked(j, v, now)
  local e = try("VEHICLE::GET_ENTITY_ATTACHED_TO_TOW_TRUCK", v)
  if e and tostring(e) == tostring(j.car) then return true end
  -- the game does not say: the car behind the truck, moving with it
  if dist2(posOf(j.car), posOf(v)) < 11 and speedOf(j.car) > 1.5 and speedOf(v) > 1.5 then
    j.dragSince = j.dragSince or now
    return now - j.dragSince > 1500
  end
  j.dragSince = nil
  return false
end

function Tow.carDamage(j) return damageSince(j.carH0, healthOf(j.car)) end

function Tow.pay(j)
  local miles = (j.towed or 0) / MILE
  local full = clamp(DATA.towPay.min + DATA.towPay.perMile * miles, DATA.towPay.min, DATA.towPay.max)
  local dmg = Tow.carDamage(j)
  return round(full * clamp(1 - dmg / DATA.towPay.wreck, 0, 1) * S.towMult), dmg
end

function Tow.update(j, p, v, now, here)
  if j.phase == "to_pickup" then
    if j.deadline and now > j.deadline then fail(L"Too late: another tow truck took the car.", now) return end
    if not j.car then
      local d = dist2(here, j.pickup)
      if d < 340 then FX.askPavement(j, v) end
      if d < 280 then
        local paved = j.safeId and FX.pavement(j)
        if paved == nil and j.safeId and now - j.safeAt < 1500 then return end   -- a moment for the plugin
        if not Tow.spawnCar(j, here, paved or nil) then fail(L"Dispatch: the car is gone.", now) return end
      end
      return
    end
    if not exists(j.car) or native("ENTITY::IS_ENTITY_DEAD", j.car) then fail(L"The car was destroyed.", now) return end
    if j.owner and not j.ownerAngry and alive(j.owner) and dist2(here, posOf(j.owner)) < 30 then
      j.ownerAngry = true
      try("ENTITY::SET_ENTITY_INVINCIBLE", j.owner, false)
      try("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", j.owner, false)
      if j.ownerArmed then
        try("WEAPON::_GIVE_WEAPON_COLLECTION_TO_PED", j.owner, joaat("LOADOUT_CHEAT_BASIC_WEAPONS"), joaat("loadout"))
      end
      try("TASK::TASK_COMBAT_PED", j.owner, p, 0, 16, 120000, 0)
      show("status", j.ownerArmed and L"The owner pulled a gun!" or L"The owner is defending the car!", nil, nil, 4000)
    end
    if Tow.hooked(j, v, now) then
      local lot, d, li = Tow.impound(posOf(j.car))
      j.phase, j.loadAt, j.towed, j.lastCar = "to_drop", now, 0, posOf(j.car)
      local fix = DATA.impoundFix[li]
      local r = not fix and nearestRoad(lot.x, lot.y, 120)
      local dx, dy = lot.x, lot.y
      if r then dx, dy = r.cx, r.cy end   -- the curb in front of the station
      if fix then dx, dy = fix.x, fix.y end   -- the spot the player saved
      j.dest = {x = dx, y = dy, name = lot.name, area = "", radius = fix and 3 or (r and 12 or 25)}
      j.estDrop = est(d)
      j.deadline = now + (j.estDrop * 3 + 120) * 1000
      j.shownCar = round(Tow.carDamage(j) * 100)
      if j.owner and alive(j.owner) then wanderOff(j.owner) end
      show("info", L"Car hooked", string.format(L"Tow it to the impound lot: %s (%s)", lot.name, distText(d)), nil, 5000)
      sound("start")
      routeTo(j.dest, here.z)
      if build then build() end
    end
    return
  end
  if j.phase ~= "to_drop" then return end
  if not exists(j.car) or native("ENTITY::IS_ENTITY_DEAD", j.car) then fail(L"The car was destroyed.", now) return end
  if j.deadline and now > j.deadline then fail(L"Too late: the impound lot has closed the job.", now) return end
  local cp = posOf(j.car)
  if dist2(cp, here) > 25 then
    j.lostAt = j.lostAt or now
    if now - j.lostAt > 15000 then fail(L"The car came off the hook.", now) return end
  else
    j.lostAt = nil
  end
  local step = dist2(cp, j.lastCar)
  if step < 200 then j.towed = j.towed + step end
  j.lastCar = cp
  local c = round(Tow.carDamage(j) * 100)
  if c >= j.shownCar + 5 then
    show("status", string.format(L"Towed car damage: %d%%", c), nil, nil, 3500)
    sound("status")
    j.shownCar = c
  end
  if dist2(j.dest.radius <= 3 and cp or here, j.dest) <= j.dest.radius and stopped(v) then
    local pay, dmg = Tow.pay(j)
    gps.clear()
    blipHide()
    if pay > 0 then
      show("done", L"CAR IMPOUNDED", "+" .. money(pay), string.format(L"car damage: %d%%", round(dmg * 100)), 7000)
      sound("done")
    else
      show("fail", L"CAR IMPOUNDED", L"No pay", string.format(L"car damage: %d%%", round(dmg * 100)), 6000)
      sound("fail")
    end
    Scene.drop(j.car)
    finish(true, L"Towed: " .. j.carName .. ", " .. j.dest.name, pay, now)
  end
end

-- ---- truck: freight with trailers (preview) ---------------------------------------------------------------------
-- The horn in a tractor unit (Hauler, Packer, Phantom) starts duty. Dispatch names the cargo, the loading point
-- (a warehouse, a port, a farm, a quarry...) and the delivery (a shop, a petrol station, a building site...): both
-- from freight.txt (tools/make_freight.py), the trailer waits at the curb next to the loading point. Back up to it
-- (the game hooks it, or Truck page > Hook up the trailer), deliver it, stop in the zone. Pay by distance, cargo,
-- trailer damage; chilled food loses freshness when late.
-- Semi-trailers (tractor units): "trailers" is the big trailer; the game picks its body (box, reefer, container...).
-- Small trailers: cars with a tow hitch.
DATA.cargo = {
  {name = "general cargo", trailers = {"trailers"}, body = "Container", from = "warehouse,port", to = "shop,super", rate = 1.0},
  {name = "chilled food", trailers = {"trailers"}, body = "Container", from = "food,farm,port", to = "super", rate = 1.2, fresh = true},
  {name = "a container", trailers = {"trailers"}, body = "Container", from = "port", to = "warehouse", rate = 1.1},
  {name = "building materials", trailers = {"trailers"}, body = "Flatbed", need = true, from = "heavy,warehouse,port",
    to = "build", rate = 1.2},
  {name = "heavy equipment", trailers = {"trailers"}, body = "Flatbed", need = true, from = "heavy,port", to = "build",
    rate = 1.6, load = {"bulldozer", "telehandler", "forklift"}},
  {name = "new cars", trailers = {"trailers"}, body = "Car carrier", need = true, from = "port", to = "dealer", rate = 1.4},
  {light = true, name = "boxed goods", trailers = {"trailerbox"}, from = "warehouse,shop", to = "shop", rate = 0.6},
  {light = true, name = "a food stand", trailers = {"trailerfood"}, from = "food,super", to = "shop,super", rate = 0.6},
  {light = true, name = "fuel", trailers = {"trailerfuel"}, from = "fuelsrc,gas", to = "farm,build", rate = 0.8},
  {light = true, name = "gravel", trailers = {"trailertip"}, from = "quarry,heavy", to = "build,farm", rate = 0.7},
  {light = true, name = "a car", trailers = {"trailercar"}, from = "dealer,port", to = "dealer", rate = 0.8},
  {light = true, name = "livestock", trailers = {"trailerlivestock"}, from = "farm", to = "farm", rate = 0.7},
  {light = true, name = "a motorbike", trailers = {"trailermotorbike"}, from = "dealer", to = "dealer,shop", rate = 0.5},
}
DATA.tractors = {"hauler", "packer", "phantom3"}
DATA.trailers = {"trailerbox", "trailerfood", "trailerfuel", "trailerjetfuel", "trailertip", "trailercar",
  "trailerlivestock", "trailermotorbike", "trailersmall", "trailerboats1", "trailergooseneck"}   -- small: hitch
-- US semi-trailer types. The game's one semi-trailer ("trailers") gets a random body; the player saves which part
-- list is which body (Truck page), and the mod respawns the trailer out of sight until it has the wanted one.
DATA.bodies = {"Container", "Flatbed", "Dry van", "Reefer", "Tanker", "Car carrier", "Lowboy", "Logging"}   -- tested: the game gives
-- the semi-trailer only a container or a flatbed body
Truck.BODY = {}
DATA.truckPay = {base = 150, perMile = 60, max = 1500, wreck = 0.80}
DATA.truckOpt = {0.2, 0.5, 1, 2, 3, 4, 6, 8, 10, 15}
Truck.POINTS = {}

function Truck.load()
  for line in (vh.read_file("freight.txt") or ""):gmatch("[^\r\n]+") do
    local x, y, types, name, area = line:match("^%s*(%-?[%d%.]+)%s+(%-?[%d%.]+)|([%w,]+)|([^|]*)|?(.*)$")
    if x and not line:find("^%s*#") then
      local t = {}
      for w in types:gmatch("%w+") do t[w] = true end
      Truck.POINTS[#Truck.POINTS + 1] = {x = tonumber(x), y = tonumber(y), types = t, name = name, area = area or ""}
    end
  end
end

function Truck.loadBodies()
  for line in (vh.read_file("trailer_bodies.txt") or ""):gmatch("[^\r\n]+") do
    local name, list = line:match("^([^|#]+)|(.+)$")
    if name then
      local t = {}
      for h in list:gmatch("%x+") do t[#t + 1] = tonumber(h, 16) end
      if #t > 0 then Truck.BODY[name] = t end
    end
  end
end

function Truck.saveBodies()
  local out = {"# ViceJobs: semi-trailer bodies saved in game (Truck page). name|part hashes"}
  for _, name in ipairs(DATA.bodies) do
    local t = Truck.BODY[name]
    if t then
      local hx = {}
      for i, id in ipairs(t) do hx[i] = string.format("%08X", id) end
      out[#out + 1] = name .. "|" .. table.concat(hx, ",")
    end
  end
  vh.write_file("trailer_bodies.txt", table.concat(out, "\n") .. "\n")
end

-- Trailer catalog (Diagnostics): the player sits in a truck the game made, with its trailer hooked; the trailer
-- behind is found (GET_CLOSEST_VEHICLE behind the cab, not the truck itself), and its model, its parts and what the
-- player says it is (type from the list, a note typed in: colour, cargo) go into trailer_catalog.txt.
Truck.CAT_TYPE = 1
-- GET_CLOSEST_VEHICLE skips kinds of vehicles by its flags, and which flags let a trailer through in GTA VI is not
-- known: every common set is tried at points along the trailer's length, a trailer model first, each try logged.
Truck.FLAGS = {70, 127, 0, 2, 4, 6, 7, 23, 64, 71, 100, 127 + 256, 12294, 16384, 32768, 65535}
function Truck.trailerBehind(v)
  local seen = {}
  local truckKey = vh.model_key(v)
  for _, back in ipairs({-10.0, -14.0, -7.0, -18.0, -5.0}) do
    for _, fl in ipairs(Truck.FLAGS) do
      local ok, t = pcall(native, "VEHICLE::GET_CLOSEST_VEHICLE", offset(v, 0.0, back, 0.0), 9.0, 0, fl)
      if ok and t and t ~= v and exists(t) then
        local name = vh.model_name(vh.model_key(t)) or "?"
        if not seen[name .. back] then
          seen[name .. back] = true
          vh.log(string.format("ViceJobs trailer search: %.0f m behind, flags %d: %s", back, fl, name))
        end
        if vh.model_key(t) ~= truckKey and (name:lower():find("trail") or native("ENTITY::GET_ENTITY_ATTACHED_TO", t) == v) then
          return t, back
        end
        seen.any = seen.any or t
      end
    end
  end
  if seen.any then return seen.any, 0 end   -- not a known trailer model: the vehicle behind all the same
  vh.log("ViceJobs trailer search: nothing behind (no flags let a vehicle through)")
  return nil
end

-- Catalog categories: semi-trailers, box trucks (the truck itself, its body is part of it), goosenecks behind big
-- pickups, trailers behind ordinary cars. Each has its own list of kinds and its own Diagnostics tab.
Truck.CATS = {
  semi = {title = "Semi-trailers", self = false,
    kinds = {"Container", "Flatbed", "Dry van", "Reefer", "Tanker", "Car carrier", "Lowboy", "Logging", "Other"}},
  box = {title = "Box trucks", self = true,
    kinds = {"Box", "Reefer box", "Flatbed", "Tipper", "Tanker", "Curtain side", "Moving van", "Other"}},
  goose = {title = "Gooseneck trailers", self = false,
    kinds = {"Flatbed", "Livestock", "Car hauler", "Equipment", "Enclosed", "Horse", "Other"}},
  car = {title = "Car trailers", self = false,
    kinds = {"Utility", "Enclosed", "Boat", "Motorbike", "Camper", "Car", "Small tipper", "Other"}},
}
Truck.catKind = {semi = 1, box = 1, goose = 1, car = 1}

function Truck.catalogWrite(cat, note, modelKey, parts, how)
  local c = Truck.CATS[cat]
  local kind = c.kinds[Truck.catKind[cat]] or "Other"
  local hx = {}
  for i, id in ipairs(parts) do hx[i] = string.format("%08X", id) end
  local p = me()
  local v = p and vehicleOf(p)
  local line = string.format("%s|%s|%s|%s|%016X|%s|%s|%s", c.title, kind, (note or ""):gsub("|", "/"),
    vh.model_name(modelKey) or "?", modelKey, v and vh.model_name(vh.model_key(v)) or "?", how, table.concat(hx, " "))
  local old = vh.read_file("trailer_catalog.txt")
    or "# ViceJobs: vehicles and trailers seen in game. category|kind|note|model|model key|towed by|found by|parts\n"
  vh.write_file("trailer_catalog.txt", old .. line .. "\n")
  local n = select(2, old:gsub("\n[^#]", "")) + 1
  vh.log("ViceJobs catalog: " .. line:sub(1, 220))
  say(string.format("[ViceJobs] Saved #%d: %s, %s (%s, %d parts)", n, kind, note ~= "" and note or "-",
    vh.model_name(modelKey) or string.format("%016X", modelKey), #parts))
end

-- The trailer behind: the plugin answers (it can take the game's pointer); without the plugin, a search behind.
function Truck.catalogSave(cat, note)
  local p = me()
  local v = p and vehicleOf(p)
  if not v then say("[ViceJobs] Sit at the wheel first.") return end
  if Truck.CATS[cat].self then   -- a box truck: the vehicle itself
    local ok, parts = pcall(vh.vehicle_parts, v)
    Truck.catalogWrite(cat, note, vh.model_key(v), ok and type(parts) == "table" and parts or {}, "itself")
    return
  end
  if fxReady() then
    Truck.askSeq = (Truck.askSeq or 0) + 1
    Truck.asking = {seq = Truck.askSeq, cat = cat, note = note, at = vh.ticks()}
    fxSend("trailer " .. Truck.askSeq)
    return
  end
  local t = Truck.trailerBehind(v)
  if not t then say("[ViceJobs] No trailer found behind (the plugin finds it for sure: install ViceJobsBank).") return end
  local ok, parts = pcall(vh.vehicle_parts, t)
  Truck.catalogWrite(cat, note, vh.model_key(t), ok and type(parts) == "table" and parts or {}, "search")
end

function Truck.catalogTick(now)
  local a = Truck.asking
  if not a then return end
  for line in (vh.read_file("trailer.txt") or ""):gmatch("[^\n]+") do
    local id, found, rest = line:match("^(%d+) (%d) ?(.*)$")
    if tonumber(id) == a.seq then
      Truck.asking = nil
      if found ~= "1" then say("[ViceJobs] The game says no trailer is hooked (" .. rest .. ").") return end
      local key, n, list = rest:match("^(%x+) (%-?%d+) ?(.*)$")
      local parts = {}
      for h in (list or ""):gmatch("%x+") do parts[#parts + 1] = tonumber(h, 16) end
      Truck.catalogWrite(a.cat, a.note, tonumber(key, 16) or 0, parts, "hooked")
      return
    end
  end
  if now - a.at > 4000 then Truck.asking = nil say("[ViceJobs] The plugin did not answer (restart the game for the new plugin).") end
end

function Truck.catalogAsk(cat)
  if vh.ask_text then vh.ask_text("Note (colour, cargo...)", "", function(text) Truck.catalogSave(cat, text or "") end)
  else Truck.catalogSave(cat, "") end
end

function Truck.matches(t, want)
  local ok, parts = pcall(vh.vehicle_parts, t)
  if not ok or type(parts) ~= "table" or #parts == 0 then return nil end   -- not streamed yet
  local has, hit = {}, 0
  for _, id in ipairs(parts) do has[id] = true end
  for _, id in ipairs(want) do if has[id] then hit = hit + 1 end end
  return hit >= #want * 0.85
end

-- Respawn the trailer (out of sight) until it has the wanted body; after 12 tries the parts are added instead.
-- F = {e, key, at, heading, want, tries, next, job, done(e)}.
Truck.fixing = nil
function Truck.tick(now)
  local f = Truck.fixing
  if not f or now < f.next then return end
  local m = exists(f.e) and Truck.matches(f.e, f.want)
  if m == nil and exists(f.e) and f.waits < 6 then f.waits = f.waits + 1 f.next = now + 300 return end
  if m or f.tries >= 12 or not fxReady() then
    if not m and exists(f.e) then for _, id in ipairs(f.want) do vh.add_part(f.e, id) end end
    vh.log(string.format("ViceJobs: trailer body %s after %d respawns%s", f.name, f.tries, m and "" or " (parts added)"))
    Truck.fixing = nil
    if f.done then f.done(f.e) end
    return
  end
  if exists(f.e) then Scene.drop(f.e) end
  f.tries, f.waits, f.next = f.tries + 1, 0, now + 500
  f.e = vh.spawn_vehicle(f.key, f.at, f.heading)
  if f.e then try("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", f.e, false, 0, false) end
  if f.job then f.job.trailer = f.e end
end

function Truck.withBody(e, key, at, heading, name, job, done)
  local want = name and Truck.BODY[name]
  if not want then if done then done(e) end return end
  Truck.fixing = {e = e, key = key, at = at, heading = heading, want = want, name = name, tries = 0, waits = 0,
    next = vh.ticks() + 500, job = job, done = done}
end

local function hasType(pt, list)
  for w in list:gmatch("%w+") do if pt.types[w] then return true end end
  return false
end

function Truck.trailerKey(c)
  for _, n in ipairs(c.trailers) do if MODELS.trailer[n] then return MODELS.trailer[n], n end end
  return nil
end

-- Cargo, loading point (truckMin-truckMax miles from the truck), delivery (1-8 miles from the loading point).
function Truck.plan(p, light)
  local cargo = shuffle({table.unpack(DATA.cargo)})
  for _, widen in ipairs({1, 1.6, 3, 40}) do
    for _, c in ipairs(cargo) do
      if Truck.trailerKey(c) and (c.light or false) == (light or false) and not (c.need and not Truck.BODY[c.body]) then
        local src = {}
        for _, pt in ipairs(Truck.POINTS) do
          local d = dist2(pt, p)
          if hasType(pt, c.from) and d >= S.truckMin * MILE / widen and d <= S.truckMax * MILE * widen
              and not NOGO.has(pt.x, pt.y) then src[#src + 1] = pt end
        end
        if widen > 3 then   -- far from everything: the nearest loading points first
          table.sort(src, function(a, b) return dist2(a, p) < dist2(b, p) end)
          for i = 6, #src do src[i] = nil end
        end
        for _, from in ipairs(shuffle(src)) do
          local dst = {}
          for _, pt in ipairs(Truck.POINTS) do
            local d = dist2(pt, from)
            if pt ~= from and hasType(pt, c.to) and d >= 800 and d <= 8 * MILE * math.min(widen, 3) and not NOGO.has(pt.x, pt.y) then
              dst[#dst + 1] = pt
            end
          end
          if #dst > 0 then return c, from, pick(dst) end
        end
      end
    end
  end
  return nil
end

function Truck.hasHitch(v)
  local ok, parts = pcall(vh.vehicle_parts, v)
  if not ok or type(parts) ~= "table" then return false end
  for _, id in ipairs(parts) do if DATA.hitch[id] then return true end end
  return false
end

function Truck.start(j, p)
  j.light = not MODELS.truck[vh.model_key(j.veh)]
  local c, from, to = Truck.plan(p, j.light)
  if not c then return false end
  j.cargo, j.to = c, to
  j.pickup = {x = from.x, y = from.y, name = from.name, area = from.area, d = dist2(from, p)}
  j.call = string.format(L"Load %s at %s, deliver to %s", L(c.name), from.name, to.name)
  j.estPickup = est(j.pickup.d)
  return true
end

-- A point at the curb of the known road nearest to (x, y), and the heading along that road.
function Truck.curb(x, y, z, out)
  local r = nearestRoad(x, y, 150)
  if not r then return vec(x, y, z), 0.0 end
  z = (r.z or z) + 0.6
  local nx, ny = r.cx - r.x, r.cy - r.y
  local n = math.max(0.1, math.sqrt(nx * nx + ny * ny))
  nx, ny = nx / n, ny / n
  return vec(r.cx + nx * (out or 0), r.cy + ny * (out or 0), z), math.atan(ny, nx)
end

function Truck.spawnTrailer(j, here)
  local key = Truck.trailerKey(j.cargo)
  local at, heading = Truck.curb(j.pickup.x, j.pickup.y, here.z + 1.0, j.light and 0.5 or 1.5)
  local t = Scene.vehicle({key}, at, heading)
  if not t then return false end
  j.trailer, j.trailerH0, j.groundUntil = t, healthOf(t), vh.ticks() + 8000
  j.bodyPending = true
  Truck.withBody(t, key, at, heading, j.cargo.body, j, function(e)
    j.bodyPending = nil
    if not e then return end
    Scene.keep(j, e)
    j.trailer, j.trailerH0, j.groundUntil = e, healthOf(e), vh.ticks() + 8000
    j.pickSpot = posOf(e)
    if j.cargo.load then   -- a machine strapped to the flatbed
      local keys = {}
      for _, n in ipairs(j.cargo.load) do keys[#keys + 1] = vh.find_model(n) end
      local m = #keys > 0 and Scene.vehicle(keys, vec(at.x, at.y, at.z + 3.0), heading)
      if m then
        Scene.keep(j, m)
        try("ENTITY::ATTACH_ENTITY_TO_ENTITY", m, e, 0, vec(0.0, -1.5, 1.4), vec(0.0, 0.0, 0.0), false, false, true, false, 2)
        j.machine = m
      end
    end
  end)
  j.pickSpot = posOf(t)
  routeTo(j.pickSpot, here.z)
  vh.log(string.format("ViceJobs: trailer %s at %.1f %.1f for %s", vh.model_name(key) or "?", at.x, at.y, j.cargo.name))
  return true
end

-- Hooked: ViceHook cannot read GET_VEHICLE_TRAILER_VEHICLE's answer (a pointer), so: the trailer right behind
-- the truck and moving with it for 1.5 s.
function Truck.hooked(j, v, now)
  if j.menuHooked then return true end
  if dist2(posOf(j.trailer), posOf(v)) < (j.light and 10 or 16) and speedOf(j.trailer) > 1.0 and speedOf(v) > 1.0 then
    j.dragSince = j.dragSince or now
    return now - j.dragSince > 1500
  end
  j.dragSince = nil
  return false
end

function Truck.hookNearest(v)   -- menu: the nearest trailer of the job, or the last spawned one, onto the truck
  local t = (job and job.trailer) or Truck.lastTrailer
  if not (v and t and exists(t)) then return false end
  if dist2(posOf(t), posOf(v)) > 18 then return false end
  try("VEHICLE::ATTACH_VEHICLE_TO_TRAILER", v, t, 1.0)
  if job and job.trailer == t then job.menuHooked = true end
  return true
end

function Truck.unhook(v)
  local t = (job and job.trailer) or Truck.lastTrailer
  if not (v and t and exists(t)) then return false end
  try("ENTITY::DETACH_ENTITY", t, true, true)
  return true
end

function Truck.damage(j) return damageSince(j.trailerH0, healthOf(j.trailer)) end

function Truck.pay(j, now)
  local miles = (j.hauled or 0) / MILE
  local full = clamp(DATA.truckPay.base + DATA.truckPay.perMile * miles, DATA.truckPay.base, DATA.truckPay.max) * j.cargo.rate
  local dmg = Truck.damage(j)
  local fresh = 1
  if j.cargo.fresh then   -- chilled food: 1 % less per 10 s late, half the pay at worst
    local late = (now - j.loadAt) / 1000 - j.estDrop * 1.3
    fresh = clamp(1 - math.max(0, late) / 1000, 0.5, 1)
  end
  return round(full * clamp(1 - dmg / DATA.truckPay.wreck, 0, 1) * fresh * S.truckMult), dmg, fresh
end

function Truck.phaseText(j)
  if j.phase == "to_pickup" then return j.trailer and L"hook up the trailer" or L"driving to the loading point" end
  return L"delivering" .. " " .. L(j.cargo.name)
end

function Truck.update(j, p, v, now, here)
  if j.phase == "to_pickup" then
    if now > j.deadline then fail(L"Too late: the cargo went with another driver.", now) return end
    if not j.trailer then
      if dist2(here, j.pickup) < 230 and not Truck.spawnTrailer(j, here) then fail(L"Dispatch: the trailer is gone.", now) end
      return
    end
    if j.bodyPending then return end
    if not exists(j.trailer) then fail(L"The trailer was destroyed.", now) return end
    if j.groundUntil and now < j.groundUntil and dist2(here, posOf(j.trailer)) < 150 and now > (j.groundAt or 0) then
      j.groundAt = now + 700   -- the ground is loaded only near the player: put the trailer on its wheels again
      try("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", j.trailer, false, 0, false)
    end
    if Truck.hooked(j, v, now) then
      local to = j.to
      local at = Truck.curb(to.x, to.y, here.z, 0)
      j.phase, j.loadAt, j.hauled, j.lastTrailer = "to_drop", now, 0, posOf(j.trailer)
      j.dest = {x = at.x, y = at.y, name = to.name, area = to.area, radius = 12}
      local d = dist2(j.dest, here)
      j.estDrop = est(d)
      j.deadline = now + (j.estDrop * 3 + 180) * 1000
      j.shown = round(Truck.damage(j) * 100)
      show("info", L"Trailer hooked", string.format(L"Deliver to: %s (%s)", to.name, distText(d)), nil, 5000)
      sound("start")
      routeTo(j.dest, here.z)
      if build then build() end
    end
    return
  end
  if j.phase ~= "to_drop" then return end
  if not exists(j.trailer) or native("ENTITY::IS_ENTITY_DEAD", j.trailer) then fail(L"The trailer was destroyed.", now) return end
  if now > j.deadline then fail(L"Too late: the customer cancelled the delivery.", now) return end
  local tp = posOf(j.trailer)
  local step = dist2(tp, j.lastTrailer)
  if step < 200 then j.hauled = j.hauled + step end
  j.lastTrailer = tp
  local far = dist2(tp, here) > 25
  if far and not j.warnedLost then
    j.warnedLost = true
    show("status", L"The trailer came off! Back up to it again.", nil, nil, 5000)
    sound("status")
  elseif not far then j.warnedLost = nil end
  local c = round(Truck.damage(j) * 100)
  if c >= j.shown + 5 then
    show("status", string.format(L"Trailer damage: %d%%", c), nil, nil, 3500)
    j.shown = c
  end
  if dist2(tp, j.dest) <= j.dest.radius and not far and stopped(v) then
    local pay, dmg, fresh = Truck.pay(j, now)
    gps.clear()
    blipHide()
    local why = string.format(L"trailer damage: %d%%", round(dmg * 100))
    if j.cargo.fresh then why = why .. string.format(L", freshness %d%%", round(fresh * 100)) end
    show(pay > 0 and "done" or "fail", L"CARGO DELIVERED", pay > 0 and ("+" .. money(pay)) or L"No pay", why, 7000)
    sound(pay > 0 and "done" or "fail")
    Truck.unhook(v)
    if j.machine then try("ENTITY::DETACH_ENTITY", j.machine, true, true) end
    finish(true, L"Freight: " .. L(j.cargo.name) .. ", " .. j.dest.name, pay, now)
  end
end

-- ---- fire rescue (in development: feature/fire) -----------------------------------------------------------------
-- fire.1: what the game has. The model key of any name (MurmurHash3 x64 128, low half of the lower-case name: the
-- game's own key, as Kerosene computes it), so models outside ViceMenu's spawn lists (animals, other fire trucks)
-- can be tried; fire stations from the map data; a test page; the plugin's phone.
do
  local function rotl(x, r) return (x << r) | (x >> (64 - r)) end
  local function fmix(k)
    k = k ~ (k >> 33); k = k * -49064778989728563; k = k ~ (k >> 33)
    k = k * -4265267296055464877; return k ~ (k >> 33)
  end
  function FIRE.key(name)
    local s = name:lower()
    local len, c1, c2 = #s, -8663945395140668459, 5545529020109919103
    local h1, h2 = 0, 0
    local nb = len // 16
    for i = 0, nb - 1 do
      local k1, k2 = string.unpack("<i8i8", s, i * 16 + 1)
      k1 = rotl(k1 * c1, 31) * c2; h1 = h1 ~ k1
      h1 = rotl(h1, 27) + h2; h1 = h1 * 5 + 0x52dce729
      k2 = rotl(k2 * c2, 33) * c1; h2 = h2 ~ k2
      h2 = rotl(h2, 31) + h1; h2 = h2 * 5 + 0x38495ab5
    end
    local t, rem, k1, k2 = nb * 16, len & 15, 0, 0
    if rem > 8 then
      for i = rem, 9, -1 do k2 = k2 ~ (s:byte(t + i) << ((i - 9) * 8)) end
      h2 = h2 ~ (rotl(k2 * c2, 33) * c1)
    end
    if rem > 0 then
      for i = math.min(rem, 8), 1, -1 do k1 = k1 ~ (s:byte(t + i) << ((i - 1) * 8)) end
      h1 = h1 ~ (rotl(k1 * c1, 31) * c2)
    end
    h1, h2 = h1 ~ len, h2 ~ len
    h1 = h1 + h2; h2 = h2 + h1
    h1, h2 = fmix(h1), fmix(h2)
    return h1 + h2
  end
end

-- Fire stations (Kerosene data/locations.txt, gtadb CC BY 4.0).
FIRE.STATIONS = {
  {x = -1550.5, y = 98.8, name = "City of Vice Fire Rescue Station", area = "Vice City"},
  {x = -782.7, y = 1739.7, name = "Fire Station", area = "La Perle"},
  {x = -6476.0, y = 112.4, name = "Capri Fire Rescue Station 20", area = "Capri"},
  {x = -3224.7, y = -3080.9, name = "Hamlet City Fire Rescue Department", area = "Hamlet"},
  {x = -1968.4, y = -5220.7, name = "Key Lento Fire Dept", area = "Key Lento"},
  {x = -5019.5, y = -3398.9, name = "Watson Bay Volunteer Fire Rescue", area = "Watson Bay"},
  {x = -2272.6, y = 3862.6, name = "Ambrosia Fire District Mason Porter Station", area = "Ambrosia"},
}
-- Names to try: the Pumper ViceMenu knows, and fire trucks other GTA games had (a ladder truck among them).
FIRE.TRUCKS = {"firetruk2", "firetruk", "firetruck", "firetruk1", "firetruk3", "firetruck2", "laddertruck",
  "firetrukladder", "ladder", "aerial", "towerladder", "brushtruck", "firetanker", "fdladder", "fdtruck", "pumper"}
FIRE.CREW = {"s_m_x_kc_firefighteruniform_00", "s_m_x_lc_firefighteruniform_00", "s_f_x_kc_firefighteruniform_00",
  "s_f_x_lc_firefighteruniform_00", "s_f_x_mc_firefighteruniform_00", "s_f_x_vd_firefighteruniform_00"}
FIRE.CREW_M = {"s_m_x_kc_firefighteruniform_00", "s_m_x_lc_firefighteruniform_00", "s_m_x_lx_firefighteruniform_00",
  "s_m_x_mc_firefighteruniform_00", "s_m_x_vd_firefighteruniform_00"}
FIRE.CATS = {"crm_cat_domestic_m_00", "crm_cat_shorthairamerican_m_00", "crm_cat_feral_m_00"}

function FIRE.exists(name, ped)
  local k = FIRE.key(name)
  -- IS_MODEL_A_* takes a 32-bit hash in ViceHook's table: no answer for 64-bit keys. A real spawn is the test.
  local p = me()
  if not p then return false, k end
  local at = offset(p, 0.0, ped and 4.0 or 12.0, ped and 0.0 or 1.0)
  local e = ped and vh.spawn_ped(k, at, 0.0) or (not ped and vh.spawn_vehicle(k, at, 0.0))
  if not e then return false, k end
  try("ENTITY::SET_ENTITY_VISIBLE", e, true)
  FIRE.shown = FIRE.shown or {}
  FIRE.shown[#FIRE.shown + 1] = e
  return true, k
end

function FIRE.check()
  for _, e in ipairs(FIRE.shown or {}) do Scene.drop(e) end
  FIRE.shown = {}
  local found = {}
  for _, n in ipairs(FIRE.TRUCKS) do
    local ok = FIRE.exists(n)
    vh.log(string.format("ViceJobs fire: vehicle %s %s", n, ok and "EXISTS" or "no"))
    if ok then found[#found + 1] = n end
  end
  local crew, cats = 0, 0
  FIRE.crewOk = {}
  for _, n in ipairs(FIRE.CREW) do
    local ok = FIRE.exists(n, true)
    vh.log(string.format("ViceJobs fire: firefighter %s %s", n, ok and "EXISTS" or "no"))
    if ok then crew = crew + 1 FIRE.crewOk[#FIRE.crewOk + 1] = n end
  end
  for _, n in ipairs(FIRE.CATS) do
    local ok = FIRE.exists(n, true)
    vh.log(string.format("ViceJobs fire: animal %s %s", n, ok and "EXISTS" or "no"))
    if ok then cats = cats + 1 end
  end
  FIRE.found = found
  say(string.format("[ViceJobs] Fire trucks: %s. Firefighters: %d/%d. Cats: %d/%d.",
    #found > 0 and table.concat(found, ", ") or "none", crew, #FIRE.CREW, cats, #FIRE.CATS))
end

-- The fire truck (the one chosen, or the Pumper) in front of the player, the player at the wheel, 3 firefighters in.
function FIRE.spawnTruck()
  local p = me()
  if not p or vehicleOf(p) then say(L"[ViceJobs] Get out of the vehicle first.") return end
  local name = (FIRE.found and FIRE.found[FIRE.pick or 1]) or "firetruk2"
  local key = FIRE.key(name)
  local heading = (try("ENTITY::GET_ENTITY_HEADING", p) or 0.0) * math.pi / 180
  local v = vh.spawn_vehicle(key, offset(p, 0.0, 7.0, 0.5), heading)
  if not v then say("[ViceJobs] The game did not create " .. name .. ".") return end
  try("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", v, false, 0, false)
  try("ENTITY::SET_ENTITY_VISIBLE", v, true)
  try("PED::SET_PED_INTO_VEHICLE", p, v, -1)
  -- The look of a real fire truck the player saved (Diagnostics > Fire test: save this truck's look), once streamed in.
  -- (UI is declared further down: this code must not use it; 0.8.0-fire.2..4 stopped here, before the crew.)
  if FIRE.look then FIRE.lookAt = {v = v, at = vh.ticks() + 800} end
  local n = 0
  FIRE.crew = {}
  -- two firefighters, one each side of the truck (male models: the hose scenarios are male ones)
  for seat = 0, 1 do
    local list = FIRE.CREW_M
    local side = seat == 0 and 3.2 or -3.2
    local ped = vh.spawn_ped(FIRE.key(list[math.random(#list)]), offset(v, side, 1.0, 0.0), heading)
    if ped then
      setupPed(ped)   -- as taxi customers: visible, solid, a mission ped the game does not clear away at once
      showPed(ped)
      try("TASK::TASK_ENTER_VEHICLE", ped, v, 20000, seat, 1.0, 1)   -- they walk to the truck and get in
      FIRE.later = FIRE.later or {}
      FIRE.later[#FIRE.later + 1] = {at = vh.ticks() + 15000, ped = ped, seatIn = seat, veh = v}
      try("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", ped, true)
      n = n + 1
      FIRE.crew[#FIRE.crew + 1] = ped
    end
  end
  local ok, parts = pcall(vh.vehicle_parts, v)
  vh.log(string.format("ViceJobs fire: spawned %s, crew %d (walking in), %d parts", name, n, ok and type(parts) == "table" and #parts or -1))
  FIRE.truck = v
  FIRE.talkAt = vh.ticks() + 20000
end

-- Crew jobs at a fire (scenario hashes from Kerosene's list of the game's scenarios): two hose the fire, one keeps
-- the clipboard by the truck, one kneels by the fire (checking someone), one keeps people back.
FIRE.ROLES = {
  {scenario = 0x15354050, near = "fire"},    -- Stand Hose Driveway
  {scenario = 0xF71F5EFF, near = "fire"},    -- Stand Hose Lawn
  {scenario = 0xD5BA327D, near = "truck"},   -- Stand Clipboard Inventory
  {scenario = 0x797321EB, near = "cordon"},  -- Police Guard
}

function FIRE.crewOut()
  if FIRE.out then say("[ViceJobs] The crew is already out.") return end
  FIRE.out = true
  local p = me()
  local fire = FIRE.fireAt or (p and offset(p, 0.0, 14.0, 0.0))
  local truck = FIRE.truck and exists(FIRE.truck) and posOf(FIRE.truck) or fire
  for i, ped in ipairs(FIRE.crew or {}) do
    if exists(ped) then
      try("TASK::TASK_LEAVE_VEHICLE", ped, FIRE.truck, 0, nil, 0, 0)
      local role = FIRE.ROLES[(i - 1) % #FIRE.ROLES + 1]
      local base = role.near == "truck" and truck or fire
      local side = (i % 2 == 0) and 1 or -1
      local dist = role.near == "fire" and 6.0 or (role.near == "cordon" and 12.0 or 3.0)
      local ang = (i * 1.3) + side
      local to = vec(base.x + math.cos(ang) * dist, base.y + math.sin(ang) * dist, base.z)
      FIRE.later = FIRE.later or {}
      FIRE.later[#FIRE.later + 1] = {at = vh.ticks() + 1500 + i * 400, ped = ped, to = to, role = role, face = fire}
    end
  end
  fxSend("speak 0 shout")   -- one of them calls out (the plugin speaks for seat 0 while it is still in)
end

-- Fire out or test over: the crew stops, walks back and gets in.
function FIRE.packUp()
  FIRE.out = nil
  for i, ped in ipairs(FIRE.crew or {}) do
    if exists(ped) and FIRE.truck and exists(FIRE.truck) then
      try("TASK::CLEAR_PED_TASKS", ped, true, false)
      FIRE.later = FIRE.later or {}
      FIRE.later[#FIRE.later + 1] = {at = vh.ticks() + 800 + i * 500, ped = ped, seatIn = i - 1, veh = FIRE.truck, enter = true}
    end
  end
end

function FIRE.loadLook()
  local t = {}
  for h in (vh.read_file("fire_look.txt") or ""):gmatch("%x%x%x%x%x%x%x%x?") do t[#t + 1] = tonumber(h, 16) end
  FIRE.look = #t > 0 and t or nil
end

-- Sitting in a fire truck the game made (at a fire station, in traffic): its parts, livery included, are kept.
function FIRE.saveLook()
  local p = me()
  local v = p and vehicleOf(p)
  if not v then say("[ViceJobs] Sit in a real fire truck first (one the game made, at a fire station).") return end
  local ok, parts = pcall(vh.vehicle_parts, v)
  if not ok or type(parts) ~= "table" or #parts == 0 then say("[ViceJobs] The game gives no parts for this truck.") return end
  local hx = {}
  for i, id in ipairs(parts) do hx[i] = string.format("%08X", id) end
  vh.write_file("fire_look.txt", "# ViceJobs: the look of a real fire truck (part hashes)\n" .. table.concat(hx, " ") .. "\n")
  FIRE.look = parts
  vh.log(string.format("ViceJobs fire: look saved from %s, %d parts", vh.model_name(vh.model_key(v)) or "?", #parts))
  say(string.format("[ViceJobs] Fire truck look saved (%d parts). New fire trucks get it.", #parts))
end

function FIRE.tick(now)
  local pl = me()
  FIRE.phoneTick(now, pl)
  FIRE.pendingTick(now, pl)
  -- the crew talks now and then on the way (lines the game has for them)
  if FIRE.talkAt and now >= FIRE.talkAt and FIRE.truck and exists(FIRE.truck) then
    FIRE.talkAt = now + math.random(25000, 50000)
    local p = me()
    if p and vehicleOf(p) == FIRE.truck then
      local seat = math.random(0, math.max(0, #(FIRE.crew or {}) - 1))
      fxSend("speak " .. seat .. " " .. pick({"greet", "chat", "thanks"}))
    end
  end
  -- a fire truck the game made, without a saved look yet: keep its look (livery and stickers) for ours
  if not FIRE.look and now >= (FIRE.lookCheck or 0) then
    FIRE.lookCheck = now + 3000
    local p = me()
    local v = p and vehicleOf(p)
    if v and v ~= FIRE.truck and vh.model_key(v) == FIRE.key("firetruk2") then FIRE.saveLook() end
  end
  local la = FIRE.lookAt
  if la and now >= la.at then
    FIRE.lookAt = nil
    local n = 0
    if exists(la.v) then for _, id in ipairs(FIRE.look or {}) do if vh.add_part(la.v, id) then n = n + 1 end end end
    vh.log(string.format("ViceJobs fire: saved look on the truck, %d parts", n))
  end
  for i = #(FIRE.later or {}), 1, -1 do
    local t = FIRE.later[i]
    if now >= t.at then
      table.remove(FIRE.later, i)
      if exists(t.ped) and t.check then   -- the scenario hid or moved the firefighter: back, and stand facing the fire
        local gone = try("ENTITY::IS_ENTITY_VISIBLE", t.ped) ~= true or dist2(posOf(t.ped), t.check) > 4
        vh.log(string.format("ViceJobs fire: after the crew job: visible %s, moved %.1f m",
          tostring(try("ENTITY::IS_ENTITY_VISIBLE", t.ped)), dist2(posOf(t.ped), t.check)))
        if gone then
          try("TASK::CLEAR_PED_TASKS_IMMEDIATELY", t.ped, false, false)
          native("ENTITY::SET_ENTITY_COORDS", t.ped, t.check, false, false, false, false, -1.0)
          try("ENTITY::SET_ENTITY_HEADING", t.ped, t.hd)
          showPed(t.ped)
          try("TASK::TASK_STAND_STILL", t.ped, 600000)
        end
      elseif exists(t.ped) and t.enter then   -- pack up: walk back and get in (put in after 15 s)
        try("TASK::TASK_ENTER_VEHICLE", t.ped, t.veh, 20000, t.seatIn, 1.0, 1)
        FIRE.later[#FIRE.later + 1] = {at = now + 15000, ped = t.ped, seatIn = t.seatIn, veh = t.veh}
      elseif exists(t.ped) and t.seatIn then   -- not in after 15 s: put in
        if try("PED::IS_PED_IN_VEHICLE", t.ped, t.veh, false, false, false) ~= true then try("PED::SET_PED_INTO_VEHICLE", t.ped, t.veh, t.seatIn) end
      elseif exists(t.ped) and t.role and not t.walked then   -- run to the spot, then the job
        try("TASK::TASK_GO_TO_COORD_ANY_MEANS", t.ped, t.to, 2.0, nil, false, 0, -1.0)
        t.walked, t.at = true, now + 2000
        FIRE.later[#FIRE.later + 1] = t
      elseif exists(t.ped) and t.role then
        if dist2(posOf(t.ped), t.to) > 2.5 and now - (t.since or now) < 12000 then
          t.since, t.at = t.since or now, now + 1000
          FIRE.later[#FIRE.later + 1] = t
        else
          local dx, dy = t.face.x - t.to.x, t.face.y - t.to.y
          try("TASK::CLEAR_PED_TASKS", t.ped, true, false)   -- as Kerosene plays a scenario
          local hd = (math.deg(math.atan(dy, dx)) - 90.0) % 360
          try("ENTITY::SET_ENTITY_HEADING", t.ped, hd)
          -- Kerosene's "At Your Position" way: the scenario at the ped's own spot and heading
          local at = posOf(t.ped)
          try("TASK::TASK_START_SCENARIO_AT_POSITION", t.ped, t.role.scenario, at, hd, -1, false, true, 0, -1.0, false)
          showPed(t.ped)
          FIRE.later[#FIRE.later + 1] = {at = now + 1500, ped = t.ped, check = at, hd = hd}
          vh.log(string.format("ViceJobs fire: crew job 0x%08X", t.role.scenario))
        end
      end
    end
  end
  if FIRE.fireAt and now >= (FIRE.fireCheck or 0) then
    FIRE.fireCheck = now + 2000
    local n = try("FIRE::GET_NUMBER_OF_FIRES_IN_RANGE", FIRE.fireAt, 12.0) or -1
    if n ~= FIRE.fireN then
      FIRE.fireN = n
      vh.log("ViceJobs fire: fires left " .. tostring(n))
      show("status", "Fires left: " .. tostring(n), nil, nil, 2500)
      if n == 0 then FIRE.fireAt = nil show("done", "FIRE OUT", "Test", nil, 4000) FIRE.packUp() end
    end
  end
  if FIRE.call and FIRE.call.seq then   -- the answer from the plugin's phone
    local text = vh.read_file(INPUT_FILE) or ""
    local seq, what = text:match("phone=(%d+) (%a+)")
    if tonumber(seq) == FIRE.call.seq then
      local real = FIRE.call.real
      FIRE.call = nil
      if real and what == "answer" then FIRE.answered(now) end
      show("status", "Phone: " .. what, nil, nil, 4000)
      vh.log("ViceJobs fire: phone " .. what)
    end
  end
end

-- Three ways to make a fire, side by side, so the test shows which one the game draws: left a script fire, in the
-- middle a molotov-type explosion, right a car set on fire.
function FIRE.testFire()
  local p = me()
  if not p then return end
  local src = vehicleOf(p) or p
  local left, mid, right = offset(src, -6.0, 15.0, 0.0), offset(src, 0.0, 15.0, 0.0), offset(src, 6.0, 15.0, 0.0)
  local a = try("FIRE::START_SCRIPT_FIRE", left, 25.0, 0, 1.0, 0)
  try("FIRE::ADD_EXPLOSION", mid, 3, 1.0, true, false, 0.0)
  local car = Scene.vehicle(MODELS.carList, right, 0.0)
  if car then
    try("ENTITY::SET_ENTITY_VISIBLE", car, true)
    try("VEHICLE::SET_VEHICLE_ENGINE_HEALTH", car, -1.0)
    try("FIRE::START_ENTITY_FIRE", car, 1.0, 0, 0)
  end
  FIRE.fireAt, FIRE.fireN, FIRE.fireCheck = mid, nil, 0
  vh.log(string.format("ViceJobs fire: script fire %s, explosion, burning car %s", tostring(a), car and "yes" or "no"))
  say("[ViceJobs] Left: script fire. Middle: molotov. Right: burning car.")
end

-- Livery hunt: every "Livery N" part of the game (Kerosene vehicle_parts.txt, 250), put on the truck one at a time.
FIRE.LIVERIES = {}
for h in ("F39F2510 BA8C15B9 4BF1F8EE DF7B1072 FC1D125E D1895DA5 5972239B B7BB39B1 29009E01 5F448A88 67EE5178 5E303DFC 201C001B D232E75C CCDD45A6 418CD83C F04335AA 91ECDE2F 6B6F0B48 9BCCEC03 CABF090E 3176AA6A 90FA8461 75C46825 34F8880F 3E0A9E40 04E56DC5 206A24CE 4F6D5D2E 4AAE3DD6 3480117A BC75482C 1DD22473 4040DF22 0B46A3AC 69B888F3 7706A38F 01F53982 D9C7C73D BC5A0C62 CAA8A8FF 674EE10C BAC444A5 C8F4E0FA BAB34477 D5948FD5 03316B0E A87BB59C A0F1A68C 43F78487 5F18BAC9 02786CC6 F3E7CFA5 15173868 2AA24804 A9FF1F9A 7817B093 B76C4734 699CDE27 C2292D63 EC15BA59 BA5E6456 B6AE2A65 EDBEAD27 D0A283F8 1E0CEDB8 A56F7F55 AA898457 5308ECB1 E116767D 531F7DAC 09D4EFE7 7083A2CF 44A35C70 A0DC65B2 CAA8CBAF 26E7DA30 1988962F 5BD32F3B 59FCD4CA C09D21BE 3DD8F81C 302B9AA0 00222E45 F6E838C8 84D15CBF D80343E7 89F580ED B461449C D0E12C84 2F8DB131 991B55D8 F48A0521 6FA96164 D211534E 2DD63419 9BE52467 495EDD3E CE6FB3EC FBC96F6F 0DD1A716 C3CAC7BF 424B212C 90DC7067 2AD7B7E4 BB3E2212 C9855459 71C42563 F7CEFA42 4C978C0C 6DFC6011 BFAA7DA1 9F460E3C 8F2CC994 6E138938 FF1CAAE0 EC01AA9E C0440425 539D5A29 D5148EAD E29FFF88 45B1B20F 9DE17DB5 87F5CC40 404F9317 FD2E1974 401ED632 BAB23FD2 339344D3 0A2EB090 889F915E 4CC8D2E7 F89FC728 7FA17810 B427DDA8 C9C697C0 0F8B8A01 0B9D4461 1541F578 F27D8F0F C6B49523 FBF9A090 B9E3590D 3B016380 4084DED3 8545E2F5 DA815EA1 348FE075 2C4763F6 AA8FD187 B5344A43 234E1D4F 1C73557D 93418B9A 8AF5DEFE E34F2154 429FF2FC 274E0AF4 8FA671EE C2EB1A2B 0893F267 51EC62AF 538BB369 58362CA4 53AA5D6B 9F679BB8 5601607A 785A294A 99FA802A 42AE8F14 92454547 FAD500C7 7154148E C94952AA 9A714129 7D2118ED 1B7521BA DF0B8545 797530DA 8C5ADD94 48B87C48 B78D204B A5C4F11E DAD4857E 74BE64E0 D4A8805D 0EDB1AC5 33EAEB89 B55DDDEE 6DCEA502 7809E6E6 EE627967 AE8B8706 D022A245 61FA71C4 72408501 2ED21FC2 1ED7E677 859FCF6F 1D437697 2D37B43A 32985942 F4DBC56F 126AEFA6 D1C7D0CE 6617314F 2C3E4EF0 78507C8C D5FE58D4 E2BAA373 E9BD04BD 93F086D8 00F32E7D EC5D3E10 A23F1172 EFBBEC57 42C49D2B EE2ABEC1 6FB0584F 650B1454 86E39374 820AC810 8C903207 BE025493 C00E039F 83A41540 001A3155 83BE8885 408FBE41 20DEBC97 5FA20D91 09503B02 E60B410A A94F30D7 87108218 6E35FA83 CAAEAE52 3DF2E8FB ABC58D2A C2593F40 11688C7C 1C295E23 B6C97C7F 38EC58FF F85974F2 0ED54D14 88EC3363 860667AB 5316E1E6 4488C076"):gmatch("%x+") do FIRE.LIVERIES[#FIRE.LIVERIES + 1] = tonumber(h, 16) end
function FIRE.livery(step)
  local p = me()
  local v = (p and vehicleOf(p)) or FIRE.truck
  if not (v and exists(v)) then say("[ViceJobs] Sit in the fire truck first.") return end
  FIRE.liv = ((FIRE.liv or 0) + step - 1) % #FIRE.LIVERIES + 1
  local id = FIRE.LIVERIES[FIRE.liv]
  local ok = vh.add_part(v, id)
  vh.log(string.format("ViceJobs fire: livery %d of %d: 0x%08X %s", FIRE.liv, #FIRE.LIVERIES, id, ok and "on" or "refused"))
  say(string.format("[ViceJobs] Livery %d/%d (0x%08X)%s", FIRE.liv, #FIRE.LIVERIES, id, ok and "" or ": refused"))
end

-- Passenger chat test (taxi): line names from GTA V and RDR2 for small talk and rants, tried one at a time on the
-- passenger. The game speaks only the ones its voices have; the log says "accepted" or "refused", the ear says the rest.
FIRE.CHAT = {"CHAT_STATE", "CHAT_RESP", "CHAT_ACROSS_STREET_STATE", "CHAT_ACROSS_STREET_RESP", "GENERIC_HOWS_IT_GOING",
  "PED_RANT_01", "PED_RANT", "PED_RANT_RESP", "RANT", "CONSPIRACY", "CONSPIRACY_RANT", "CONSPIRACY_THEORY",
  "PREACHER", "SMALL_TALK", "CHAT", "TALK", "TAXI_CHAT", "PASSENGER_CHAT", "PHONE_CONV1_CHAT1", "PHONE_CONV1_CHAT2",
  "PHONE_CONV1_CHAT3", "PHONE_CONV2_CHAT1", "PHONE_CONV3_CHAT1", "PHONE_CONV4_CHAT1", "KIFFLOM_GREET", "MONOLOGUE",
  "RAMBLE", "GENERIC_DRUNK", "DRUNK", "STORY", "COMMENT", "OBSERVATION", "SHOCKED_TALK", "GENERIC_SHOCKED_MED",
  "GENERIC_INSULT_MED", "GENERIC_WHATEVER", "GENERIC_FUCK_YOU", "SOLICIT", "BLOCKED_GENERIC", "CHAT_ANTI", "RAMBLE_ALIENS",
  "TAXI_PASSENGER_CHAT", "TAXI_SMALL_TALK", "INTERACT_CHAT", "ANTAGONIZE", "DEFUSE", "GREET_RESPONSE", "ARGUE"}
function FIRE.chatTest(step)
  local p = me()
  local v = p and vehicleOf(p)
  local seat = job and job.kind == "taxi" and job.seat
  if not seat and v then
    for s = 0, 3 do
      local q = native("VEHICLE::GET_PED_IN_VEHICLE_SEAT", v, s)
      if q and q ~= p and exists(q) then seat = s break end
    end
  end
  if not seat then say("[ViceJobs] A passenger in your car is needed (a taxi fare).") return end
  FIRE.chat = ((FIRE.chat or 0) + step - 1) % #FIRE.CHAT + 1
  local name = FIRE.CHAT[FIRE.chat]
  fxSend("speak " .. seat .. " ctx:" .. name)
  vh.log(string.format("ViceJobs chat test %d/%d: %s (seat %d)", FIRE.chat, #FIRE.CHAT, name, seat))
  say(string.format("[ViceJobs] Chat test %d/%d: %s", FIRE.chat, #FIRE.CHAT, name))
end

function FIRE.cat()
  local p = me()
  if not p then return end
  for _, n in ipairs(FIRE.CATS) do
    local ped = vh.spawn_ped(FIRE.key(n), offset(p, 0.0, 3.0, 0.0), 0.0)
    if ped then try("ENTITY::SET_ENTITY_VISIBLE", ped, true) vh.log("ViceJobs fire: cat " .. n) say("[ViceJobs] Cat: " .. n) return end
  end
  say("[ViceJobs] No cat model worked (ViceHook.log).")
end

function FIRE.phoneTest()
  FIRE.seq = (FIRE.seq or 0) + 1
  FIRE.call = {seq = FIRE.seq}
  fxSend(string.format("phone %d 20000|Fire Dispatch|Incoming call", FIRE.seq))
end

-- ---- fire rescue jobs --------------------------------------------------------------------------------------------
-- Honk in a fire truck (or answer the dispatcher's call: report to the nearest station, where a truck and its crew
-- wait). The call is in the station's area (up to 2.5 miles from it). Put the fire out with the truck's water cannon;
-- the crew stays in the truck. Then drive back to the station: the job ends there and pays.
FIRE.CALLS = {
  {kind = "car", text = "Car on fire after a crash", weight = 3},
  {kind = "house", text = "House fire reported", weight = 3},
  {kind = "dumpster", text = "Dumpster fire", weight = 2},
  {kind = "trapped", text = "House fire, a person trapped inside", weight = 2},
  {kind = "ambush", text = "Fire reported, caller hung up", weight = 0.4},
}
FIRE.PAY = {base = 80, speed = 70, rescue = 60, min = 80, max = 250}
FIRE.PHONE = {0, 25 * 60, 12 * 60, 5 * 60}   -- seconds between calls: off, rare, normal, often (with ±50 %)

function FIRE.isTruck(v) return v ~= nil and vh.model_key(v) == FIRE.key("firetruk2") end

function FIRE.nearestStation(p)
  local best, bd
  for _, s in ipairs(FIRE.STATIONS) do
    local d = dist2(s, p)
    if not best or d < bd then best, bd = s, d end
  end
  return best, bd
end

-- The scene: a known road in the station's area, the fire beside it (off the lane, where the cannon reaches).
function FIRE.pickCall()
  local forced = FIRE.FORCE
  FIRE.FORCE, FIRE.FORCE_I = nil, 1
  if forced then for _, c in ipairs(FIRE.CALLS) do if c.kind == forced then return c end end end
  local total = 0
  for _, c in ipairs(FIRE.CALLS) do total = total + c.weight end
  local r = math.random() * total
  for _, c in ipairs(FIRE.CALLS) do
    r = r - c.weight
    if r <= 0 then return c end
  end
  return FIRE.CALLS[1]
end

function FIRE.start(j, p)
  local st = FIRE.nearestStation(p)
  local spot
  for _, r in ipairs({{300, 2.5 * MILE}, {150, 4 * MILE}}) do
    local roads = ring(st, r[1], r[2], true, true)
    for i = 1, math.min(#roads, 60) do
      local c = roads[i]
      if c.cx and dist2(c, p) > 250 then spot = c break end
    end
    if spot then break end
  end
  if not spot then return false end
  local call = FIRE.pickCall()
  j.station, j.fcall = st, call
  j.call = call.text
  spot.d = dist2(spot, p)
  j.pickup = spot
  j.estPickup = est(spot.d)
  local nx, ny = spot.cx - spot.x, spot.cy - spot.y
  local n = math.max(0.1, math.sqrt(nx * nx + ny * ny))
  j.fireN = {x = nx / n, y = ny / n}
  return true
end

function FIRE.light(j, here)
  local s, n = j.pickup, j.fireN
  local z = (s.z or here.z)
  local base = vec(s.cx + n.x * 4.0, s.cy + n.y * 4.0, z)
  j.fireAt = base
  local kind = j.fcall.kind
  if kind == "ambush" then
    j.fires = 0
    return
  end
  if kind == "car" then
    local car = Scene.vehicle(MODELS.carList, vec(s.cx - n.x * 1.0, s.cy - n.y * 1.0, z + 0.5), math.atan(n.y, n.x))
    if car then
      Scene.keep(j, car)
      try("ENTITY::SET_ENTITY_VISIBLE", car, true)
      try("VEHICLE::SET_VEHICLE_ENGINE_HEALTH", car, -1.0)
      try("FIRE::START_ENTITY_FIRE", car, 1.0, 0, 0)
      j.fireAt = posOf(car)
    end
  end
  local spots = kind == "dumpster" and 1 or (kind == "car" and 1 or 3)
  for i = 1, spots do
    local off = (i - (spots + 1) / 2) * 3.5
    try("FIRE::ADD_EXPLOSION", vec(base.x - n.y * off, base.y + n.x * off, base.z), 3, 1.0, true, false, 0.0)
  end
  if kind == "trapped" then   -- someone by the burning house who cannot get away alone
    local ped = vh.spawn_ped(pick(pedKeys), vec(base.x + n.x * 3.0, base.y + n.y * 3.0, z), 0.0)
    if ped then
      setupPed(ped)
      showPed(ped)
      Scene.keep(j, ped)
      j.victim = ped
      try("PED::_FAKE_SET_PED_LOCO_INJURED", ped, true, 1.0)
      try("TASK::TASK_STAND_STILL", ped, 600000)
    end
  end
  vh.log(string.format("ViceJobs fire: %s lit at %.1f %.1f", kind, base.x, base.y))
end

function FIRE.ambush(j)
  local p = me()
  j.gang = {}
  for i = 1, math.random(2, 3) do
    local at = vec(j.fireAt.x + i * 1.5, j.fireAt.y - i, j.fireAt.z)
    local ped = vh.spawn_ped(pick(pedKeys), at, 0.0)
    if ped then
      setupPed(ped)
      showPed(ped)
      Scene.keep(j, ped)
      try("WEAPON::_GIVE_WEAPON_COLLECTION_TO_PED", ped, joaat("LOADOUT_CHEAT_BASIC_WEAPONS"), joaat("loadout"))
      try("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", ped, false)
      try("TASK::TASK_COMBAT_PED", ped, p, 0, 16, 180000, 0)
      j.gang[#j.gang + 1] = ped
    end
  end
  show("fail", L"AMBUSH!", L"There is no fire: it is a gang out to get you.", nil, 5000)
  sound("fail")
end

function FIRE.count(j) return try("FIRE::GET_NUMBER_OF_FIRES_IN_RANGE", j.fireAt, 25.0) or 0 end

function FIRE.toStation(j, now, here)
  local st = j.station
  local r = nearestRoad(st.x, st.y, 120)
  j.dest = {x = r and r.cx or st.x, y = r and r.cy or st.y, name = st.name, area = st.area, radius = 15}
  j.phase = "to_drop"
  j.backAt = now
  routeTo(j.dest, here.z)
  show("info", L"Back to the station", string.format(L"Return to %s", st.name), nil, 5000)
  if build then build() end
end

function FIRE.update(j, p, v, now, here)
  if j.phase == "to_pickup" then
    local d = dist2(here, j.pickup)
    if not j.lit and d < 200 then j.lit = true FIRE.light(j, here) end
    if j.lit and d < 60 then
      j.phase, j.arriveAt = "fight", now
      gps.clear()
      blipHide()
      if j.fcall.kind == "ambush" then FIRE.ambush(j)
      else show("status", L"Put the fire out with the water cannon", j.victim and L"Someone is trapped: get them out." or nil, nil, 5000) end
    elseif now > j.deadline then fail(L"Too late: another crew took the call.", now) end
    return
  end
  if j.phase == "fight" then
    if j.fcall.kind == "ambush" then
      local left = 0
      for _, g in ipairs(j.gang or {}) do if alive(g) and dist2(posOf(g), here) < 80 then left = left + 1 end end
      if left == 0 or dist2(here, j.fireAt) > 150 then FIRE.toStation(j, now, here) end
      return
    end
    if j.victim and not j.rescued and alive(j.victim) and dist2(posOf(p), posOf(j.victim)) < 3 and vehicleOf(p) == nil then
      j.rescued = true
      try("TASK::TASK_GO_TO_COORD_ANY_MEANS", j.victim, offset(v, 3.0, -4.0, 0.0), 2.0, nil, false, 0, -1.0)
      show("done", L"RESCUED", L"The person is safe.", nil, 4000)
    end
    if now >= (j.countAt or 0) then
      j.countAt = now + 1500
      local n = FIRE.count(j)
      if n > 0 then j.seenFire = true end
      if n ~= j.shownN then j.shownN = n show("status", string.format(L"Fires left: %d", n), nil, nil, 2000) end
      if j.seenFire and n == 0 or (not j.seenFire and now - j.arriveAt > 20000) then
        if j.victim and not j.rescued and alive(j.victim) then   -- the fire is out: the crew brings them out
          j.rescued = "crew"
        end
        show("done", L"FIRE OUT", L"Good work. Back to the station.", nil, 4000)
        sound("done")
        FIRE.toStation(j, now, here)
      end
    end
    return
  end
  if j.phase == "to_drop" and dist2(here, j.dest) <= j.dest.radius and speedOf(v) < 1.5 then
    local mins = (now - j.t0) / 60000
    local pay = FIRE.PAY.base + FIRE.PAY.speed * clamp(1 - (mins - 4) / 10, 0, 1)
    if j.rescued == true then pay = pay + FIRE.PAY.rescue end
    if j.fcall.kind == "ambush" then pay = pay * 0.6 end
    pay = round(clamp(pay, FIRE.PAY.min, FIRE.PAY.max) * S.fireMult)
    gps.clear()
    blipHide()
    show("done", L"CALL COMPLETE", "+" .. money(pay), j.rescued == true and L"with a rescue" or nil, 7000)
    sound("done")
    finish(true, L"Fire: " .. L(j.fcall.text), pay, now)
  end
end

-- The dispatcher's call (no job going on): answer, then report to the nearest station; a truck with its crew waits
-- there. Getting in at the wheel starts the call.
function FIRE.phoneTick(now, p)
  local gap = FIRE.PHONE[S.firePhone] or 0
  if gap == 0 or job or not p then FIRE.ringAt = nil return end
  if not FIRE.ringAt then FIRE.ringAt = now + gap * 1000 * (0.5 + math.random()) return end
  if now >= FIRE.ringAt and not FIRE.call and not FIRE.pending then
    FIRE.ringAt = nil
    FIRE.ring()
  end
end

function FIRE.ring()
  FIRE.seq = (FIRE.seq or 0) + 1
  FIRE.call = {seq = FIRE.seq, real = true}
  fxSend(string.format("phone %d 20000|Fire Dispatch|Incoming call", FIRE.seq))
end

function FIRE.answered(now)
  local p = me()
  if not p then return end
  local st, d = FIRE.nearestStation(posOf(p))
  local r = nearestRoad(st.x, st.y, 120)
  FIRE.pending = {station = st, at = vec(r and r.cx or st.x, r and r.cy or st.y, r and r.z or posOf(p).z), heading = 0.0}
  routeTo(FIRE.pending.at, posOf(p).z)
  show("radio", L"DISPATCH → FIRE RESCUE", L"Report to the station at once:", st.name .. " (" .. distText(d) .. ")", 9000)
  sound("radio")
end

-- The waiting truck: spawned when the player is near the station (ground loaded), the crew inside.
function FIRE.pendingTick(now, p)
  local pd = FIRE.pending
  if not pd or not p then return end
  local here = posOf(p)
  if not pd.truck and dist2(here, pd.at) < 200 then
    local v = vh.spawn_vehicle(FIRE.key("firetruk2"), vec(pd.at.x, pd.at.y, pd.at.z + 0.8), pd.heading)
    if v then
      try("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", v, false, 0, false)
      try("ENTITY::SET_ENTITY_VISIBLE", v, true)
      if FIRE.look then FIRE.lookAt = {v = v, at = now + 800} end
      for seat = 0, 1 do
        local ped = vh.spawn_ped(FIRE.key(FIRE.CREW_M[math.random(#FIRE.CREW_M)]), offset(v, 3.0, 0.0, 0.0), 0.0)
        if ped then setupPed(ped) showPed(ped) try("PED::SET_PED_INTO_VEHICLE", ped, v, seat) end
      end
      pd.truck = v
      FIRE.truck = v
    end
  end
  local v = vehicleOf(p)
  if pd.truck and v == pd.truck and native("VEHICLE::GET_PED_IN_VEHICLE_SEAT", v, -1) == p then
    FIRE.pending = nil
    gps.clear()
    FIRE.honk = true   -- taken as a honk by the main loop: duty and the call in this truck
  end
end

local function updateJob(now, p, v, isDriver)
  local j = job
  if j.ped and now >= (j.visibleAt or 0) then j.visibleAt = now + 1000 showPed(j.ped) end
  if j.shutAt and now > j.shutAt then j.shutAt = nil Scene.rearDoors(j.veh, false) end
  Scene.settle(j, now)
  if not alive(p) then fail(L"You died. The job is lost.", now, true) return end
  if not exists(j.veh) or native("ENTITY::IS_ENTITY_DEAD", j.veh) then fail(L"Vehicle destroyed.", now, true) return end
  if j.kind == "taxi" and wanted(p) then
    fail(L"You are wanted. The customer got out and called another taxi.", now)
    return
  end
  if j.phase == "theft" then Scene.theft(j, now) return end
  if j.phase == "dropoff" then
    if not j.ped or j.virtual or leavingDone(j.ped) or now - j.dropAt > 12000 then complete(j, now) end
    return
  end
  local inJobCar = v ~= nil and v == j.veh and isDriver
  if not inJobCar then
    if not j.outAt then
      j.outAt = now
      show("status", L"Get back behind the wheel within 45 s", L"or the job will be lost", nil, 5000)
    elseif now - j.outAt > 45000 then
      fail(L"You left the vehicle.", now, true)
    end
    return
  end
  j.outAt = nil

  -- distance and damage
  local here = posOf(v)
  local step = dist2(here, j.lastPos)
  if step < 200 then j.driven = j.driven + step end
  j.lastPos = here
  local dmg = damageSince(j.h0, healthOf(v))
  if dmg > j.damage + 0.002 then
    local d = dmg - j.damage
    j.damage = dmg
    onHit(j, now, d)
  end

  if j.kind == "fire" then
    FIRE.update(j, p, v, now, here)
    if job == j and j.phase ~= "fight" then keepRoute(j, v, now) end
    return
  end
  if j.kind == "truck" then
    Truck.update(j, p, v, now, here)
    if job == j then keepRoute(j, v, now) end
    return
  end
  if j.kind == "amb" then Scene.board2(j, v, now) end
  if j.kind == "taxi" then
    Scene.boardGroup(j, v, now)
    Scene.taxiEvents(j, p, v, now)
    if job ~= j then return end
  end
  if j.kind == "tow" then
    Tow.update(j, p, v, now, here)
    if job == j then keepRoute(j, v, now) end
    return
  end

  if j.deadline and now > j.deadline then
    if j.phase == "to_drop" then
      fail(L"The customer gave up: the trip took too long. They left without paying.", now)
    else
      fail(j.kind == "amb" and L"Too late: another ambulance took the patient." or L"Too late: the customer called another taxi.", now)
    end
    return
  end

  if j.phase == "to_pickup" then
    local d = dist2(here, j.pickup)
    if d < 330 then FX.askPavement(j, v) end
    if d < 260 then preparePassenger(j, v) end   -- far enough not to be seen, near enough for the ground to load
    if stopped(v) then
      local nearPed = j.ped and alive(j.ped) and dist2(here, posOf(j.ped)) <= S.stop + 3
      if nearPed or (not j.ped and j.pedTried and dist2(here, currentTarget()) <= j.pickup.radius) then
        j.phase, j.boardAt, j.boardPos = "boarding", now, here
      end
    end
  elseif j.phase == "boarding" then
    updateBoarding(j, v, now)
  elseif j.phase == "to_drop" then
    if j.ped and not j.virtual and not seatedIn(j.ped, v, j.seat) then
      j.outOfSeat = j.outOfSeat or now
      if now - j.outOfSeat > 3000 then
        fail(j.kind == "amb" and L"The patient fell out of the ambulance!" or L"The customer got out during the trip.", now)
        return
      end
    else
      j.outOfSeat = nil
    end
    if j.kind == "amb" then
      updateCondition(j, now)
      if j.condition <= 0 then fail(L"The patient died in transport.", now) return end
    end
    local d = dist2(here, j.dest)
    if d < 150 and not j.nearDest then
      j.nearDest = true
      if j.kind == "taxi" then
        snapTarget(j.dest, here.z)
        local spot = sidewalkSpot(j.dest, here.z)
        if j.dest.ox then j.dest.x, j.dest.y = spot.x, spot.y j.dest.radius = 20 routeTo(j.dest, here.z) end
      end
    end
    if d <= j.dest.radius and stopped(v) then arrive(j, now) return end
  end
  keepRoute(j, v, now)
end

-- ---- duty, horn and dispatch ----------------------------------------------------------------------------------
-- The horn in an ambulance or taxi starts duty: a call comes by itself. Holding the horn for 3 s ends the job
-- and the duty.

local hold = {used = -1, padDown = false, padSince = 0, pending = false, last = -100000, hintShown = false}  -- horn

local function horn(source)
  local now = vh.ticks()
  if now - hold.last < 700 then return end   -- key and pad together (VODKA: N is L3)
  hold.last = now
  hold.pending = source
end

local function endDuty(now, why)
  if job then
    fail(why or L"You cancelled the job.", now, true)
  elseif duty then
    duty = nil
    show("info", L"JOBS OFF", why or L"You ended your shift.", nil, 4000)
    sound("fail")
    if build then build() end
  end
end

local function startDuty(kind, v, now)
  duty = {kind = kind, veh = v, since = now}
  nextCallIn(now, true)
  show("info", ({amb = L"AMBULANCE JOBS ON", tow = L"TOW TRUCK JOBS ON", truck = L"TRUCK JOBS ON"})[kind] or L"TAXI JOBS ON", L"Wait for a call from dispatch.",
    L"Hold the horn for 3 s to stop.", 6000)
  sound("start")
  if build then build() end
end

-- Behind the wheel of a taxi while wanted: the notice stays on screen all the time (the plugin extends the same
-- banner without sliding it in again). Without the plugin: a notification every 10 s.
local function updateWantedNotice(now, p, v, isDriver)
  local on = v ~= nil and isDriver and not (job and job.kind == "amb") and wanted(p)
  if on and hold.kindVeh ~= v then hold.kindVeh, hold.kindVal = v, jobVehicleKind(v) end
  on = on and hold.kindVal == "taxi"
  if not on then hold.wantedAt = nil return end
  if hold.wantedAt and now < hold.wantedAt then return end
  hold.wantedAt = now + (fxReady() and 1000 or 10000)
  show("status", L"JOBS UNAVAILABLE", L"while you are wanted by the police", nil, fxReady() and 2500 or 5000)
end

local function handleHorn(now, p, v, isDriver)
  local source = hold.pending
  hold.pending = false
  if job or duty then return end   -- on duty: a short honk does nothing (end: hold 3 s)
  if not v or not isDriver then
    if source == "menu" then say(L"[ViceJobs] Get into an ambulance or a taxi as the driver.") end
    return
  end
  if now - lastJobEnd < 2000 then return end
  local kind = jobVehicleKind(v)
  if not kind then
    if source == "menu" or not hold.hintShown then
      hold.hintShown = true
      if taxiPartSet[vh.model_key(v)] then
        say(L"[ViceJobs] This is the civilian version of the car. Fares only in a taxi with a TAXI sign on the roof (Stanier G2, Minivan).")
      else
        say(L"[ViceJobs] Jobs: an ambulance, a taxi with a TAXI sign on the roof (Stanier G2, Minivan) or a tow truck.")
      end
    end
    return
  end
  if wanted(p) then
    if kind ~= "taxi" then show("fail", L"Dispatch: no jobs", L"You are wanted by the police.", nil, 5000) end
    sound("fail")
    return
  end
  if native("ENTITY::IS_ENTITY_DEAD", v) then return end
  startDuty(kind, v, now)
end

-- Horn held: from the plugin's input.txt (key and L3), without it from PAD::IS_CONTROL_PRESSED.
local function hornHeld(now)
  if Bank.alive then
    local text = vh.read_file(INPUT_FILE)
    local d, since = (text or ""):match("horn=(%d) since=(%d+)")
    if d == "1" then return now - math.tointeger(tonumber(since)), math.tointeger(tonumber(since)) end
    if d == "0" then return 0, nil end
  end
  if hold.padDown then return now - hold.padSince, hold.padSince end
  return 0, nil
end

local function updateDuty(now, p, v, isDriver)
  local d = duty
  if not exists(d.veh) or native("ENTITY::IS_ENTITY_DEAD", d.veh) then
    duty = nil
    show("fail", L"JOBS OFF", L"Vehicle destroyed.", nil, 5000)
    if build then build() end
    return
  end
  if v ~= d.veh or not isDriver then
    if not d.outAt then d.outAt = now
    elseif now - d.outAt > 45000 then endDuty(now, L"You left the vehicle.") end
    return
  end
  d.outAt = nil
  if job then return end
  if wanted(p) then
    if not d.wantedShown and d.kind ~= "taxi" then
      d.wantedShown = true
      show("status", L"Dispatch is holding calls", L"you are wanted", nil, 4000)
    end
    d.nextAt = math.max(d.nextAt, now + 5000)
    return
  end
  d.wantedShown = nil
  if now >= d.nextAt then
    if not startJob(d.kind, v, now) then d.nextAt = now + 25000 end
  end
end

-- An ambulance on a job drives "with sirens": the police ignore it (like "Police ignore you" in ViceMenu).
local function updatePolice(p)
  local v = vehicleOf(p)
  local on = (job ~= nil and (job.kind == "amb" or job.kind == "tow" or job.kind == "fire"))
    or (v and (jobVehicleKind(v) == "amb" or FIRE.isTruck(v)))   -- always in an ambulance or a fire truck
  if on then
    try("PLAYER::SET_POLICE_IGNORE_PLAYER", p, true)
    try("PLAYER::SET_EVERYONE_IGNORE_PLAYER", p, true)
    try("PLAYER::SET_MAX_WANTED_LEVEL", 0)          -- no stars at all: the player is an on-duty medic
    if wanted(p) then try("PLAYER::CLEAR_PLAYER_WANTED_LEVEL", p) end
    policeIgnored = true
  elseif policeIgnored or vh.ticks() > (FX.policeAt or 0) then
    -- off the job: the police see the player again (every 2 s, in case the game or an old job left it on)
    try("PLAYER::SET_POLICE_IGNORE_PLAYER", p, false)
    try("PLAYER::SET_EVERYONE_IGNORE_PLAYER", p, false)
    if policeIgnored then
      try("PLAYER::SET_MAX_WANTED_LEVEL", 5)
      try("PLAYER::CLEAR_PLAYER_WANTED_LEVEL", p)   -- what was done in the ambulance stays there
    end
    policeIgnored = false
    FX.policeAt = vh.ticks() + 2000
  end
end

local function cancelJob(now)
  if not job and not duty then say(L"[ViceJobs] You have no job or shift.") return end
  endDuty(now or vh.ticks(), L"You cancelled the job.")
end

-- ---- passenger test (diagnostics) ------------------------------------------------------------------------------

local Test = {}
function Test.update(now)
  local t = test
  if not t then return end
  if not alive(t.ped) or not exists(t.veh) then test = nil return end
  if not t.seated and seatedIn(t.ped, t.veh, t.seat) then
    t.seated = now
    say(string.format(L"[Test] The ped sat in seat %d after %.1f s (TASK_ENTER_VEHICLE works).", t.seat, (now - t.t0) / 1000))
  end
  if not t.seated and not t.warped and now - t.t0 > 22000 then
    try("PED::SET_PED_INTO_VEHICLE", t.ped, t.veh, t.seat)
    t.warped = now
    say(L"[Test] The ped did not get in within 22 s: moving them inside (SET_PED_INTO_VEHICLE).")
  end
  if (t.seated and now - t.seated > 6000) or (t.warped and now - t.warped > 6000) then
    if seatedIn(t.ped, t.veh, t.seat) then startLeaving(t.ped, t.veh, t.seat, now, nil) say(L"[Test] The ped gets out.")
    else wanderOff(t.ped) say(L"[Test] The ped is not in the vehicle: walking away.") end
    test = nil
  end
end

function Test.start()
  local p = me()
  local v = p and vehicleOf(p)
  if not v then say(L"[Test] Get into a vehicle as the driver.") return end
  if job or test then say(L"[Test] Finish the job first.") return end
  local ped = acquirePed(offset(v, 3.0, -1.0, 0.0), 0.0, posOf(v))
  if not ped then say(L"[Test] The game did not create the ped (details in ViceHook.log).") return end
  local seat = freeSeat(v, {2, 1, 0})
  if not seat then wanderOff(ped) say(L"[Test] No free seat (IS_VEHICLE_SEAT_FREE).") return end
  try("TASK::TASK_ENTER_VEHICLE", ped, v, 20000, seat, 1.0, 1)
  test = {ped = ped, veh = v, seat = seat, t0 = vh.ticks()}
  say(string.format(L"[Test] Ped %s next to the vehicle gets into seat %d. Stay still.", tostring(ped), seat))
end

-- ---- payouts: transfers into the game through ViceJobsBank.asi ------------------------------------------------
-- Lua cannot reach money in the game, so the pay goes into bank_requests.txt, and the ViceJobsBank.asi plugin (C++,
-- next to ViceMenu.asi) pays it to BuckMe or cash with the game's own code and answers in bank_results.txt. Every
-- transfer has its own id and the plugin keeps a journal: no transfer goes out twice. Without the plugin, pay waits.

do
  local REASONS = {
    unsupported = L"the plugin works only with GTA VI 1.0.2.1",
    faulted = L"error in game code, payouts off until the game restarts",
    ["no-cash-item"] = L"no account to pay into",
    ["at-limit"] = L"the wallet is full",
    invalid = L"the game did not accept this amount",
    refused = L"the game rejected the payout",
    ["no-own-wallet"] = L"this character has no wallet of its own",
  }
  function Bank.targetName(t) return t == "cash" and L"cash" or "BuckMe" end

  local function newId()
    Bank.seq = Bank.seq + 1
    return string.format("v%d-%x", Bank.seq, (math.floor(vh.session()) ~ math.floor(vh.ticks())) & 0xFFFFFFF)
  end

  local function writeRequests()
    local out = {"# ViceJobs: transfers waiting for the ViceJobsBank.asi plugin (id amount target)"}
    for _, t in ipairs(Bank.list) do
      if t.state == "pending" then out[#out + 1] = string.format("%s %d %s", t.id, t.amount, t.target) end
    end
    vh.write_file(BANK_FILES.requests, table.concat(out, "\n") .. "\n")
  end

  function Bank.pending()
    local n, sum, failed = 0, 0, 0
    for _, t in ipairs(Bank.list) do
      if t.state == "pending" then n, sum = n + 1, sum + t.amount
      elseif t.state == "failed" then failed = failed + 1 end
    end
    return n, sum, failed
  end

  local function trim()  -- kept: pending, failed and the last 10 booked
    local done = 0
    for i = #Bank.list, 1, -1 do
      if Bank.list[i].state == "done" then
        done = done + 1
        if done > 10 then table.remove(Bank.list, i) end
      end
    end
  end

  function Bank.queue(amount, target)
    amount = round(amount)
    if amount < 1 then return end
    Bank.list[#Bank.list + 1] = {id = newId(), amount = amount, target = target or S.payTo, state = "pending",
      queuedAt = vh.ticks()}
    trim()
    writeRequests()
    save()
  end

  function Bank.retry()
    local n = 0
    for _, t in ipairs(Bank.list) do
      if t.state == "failed" then
        t.id, t.state, t.info, t.target, t.queuedAt = newId(), "pending", nil, S.payTo, vh.ticks()
        n = n + 1
      end
    end
    writeRequests()
    save()
    say(n > 0 and string.format(L"[Bank] Retrying %d transfer(s).", n) or L"[Bank] No failed transfers.")
    if build then build() end
  end

  function Bank.readStatus(now)
    local text = vh.read_file(BANK_FILES.status)
    local kv = {}
    for k, v in (text or ""):gmatch("([%w_]+)=([^\r\n]*)") do kv[k] = v end
    local ticks = math.tointeger(tonumber(kv.ticks or ""))
    local was = Bank.alive and Bank.state
    Bank.alive = ticks ~= nil and now - ticks < 15000 and now - ticks > -60000
    Bank.state = Bank.alive and (kv.state or "?") or "missing"
    Bank.why = kv.why or ""
    Bank.cash = math.tointeger(tonumber(kv.cash or "")) or -1
    Bank.bank = math.tointeger(tonumber(kv.bank or "")) or -1
    Bank.credit = kv.credit == "1"
    Bank.version = kv.version
    Bank.fx = kv.fx == "1"
    return was ~= (Bank.alive and Bank.state)
  end

  local function readResults()
    local text = vh.read_file(BANK_FILES.results)
    if not text then return false end
    local byId = {}
    for line in text:gmatch("[^\r\n]+") do
      local id, rest = line:match("^([%w%-_]+) (.+)$")
      if id and not line:find("^#") then byId[id] = rest end
    end
    local changed = false
    for _, t in ipairs(Bank.list) do
      local r = t.state == "pending" and byId[t.id]
      if r then
        local after, where = r:match("^ok %d+ %-?%d+ (%-?%d+) (%S+)$")
        if after then
          t.state, t.info = "done", where
          stats.paid = stats.paid + t.amount
          local to = where:find("^cash%+bank") and L"cash and BuckMe" or (where:find("^bank") and "BuckMe" or L"cash")
          say(string.format(L"[Bank] %s: transfer %s booked (balance %s).", to, money(t.amount), money(tonumber(after))))
          if where == "bank-cash-full" then say(L"[Bank] Cash would go over $20,000 (game limit), so the payment went to BuckMe.")
          elseif where == "bank-cash-failed" then say(L"[Bank] The game did not accept cash, so the payment went to BuckMe.")
          elseif where == "cash+bank" then say(L"[Bank] The wallet reached $20,000 (game limit): the rest went to BuckMe.")
          elseif where == "cash-partial" then say(L"[Bank] The wallet reached $20,000 (game limit), and BuckMe did not accept the rest.") end
        else
          local reason = r:match("^fail (%S+)$") or "error"
          t.state, t.info = "failed", reason
          say(string.format(L"[Bank] Transfer %s failed: %s. You can retry it in the menu (Diagnostics).", money(t.amount),
            REASONS[reason] or reason))
        end
        changed = true
      end
    end
    return changed
  end

  function Bank.poll(now)
    if now < Bank.nextPoll then return end
    Bank.nextPoll = now + 1000
    local statusChanged = Bank.readStatus(now)
    local pending, sum = Bank.pending()
    local changed = false
    if pending > 0 then
      changed = readResults()
      if changed then trim() writeRequests() save() end
      pending, sum = Bank.pending()
      if pending > 0 and not Bank.alive and (Bank.warnedAt < 0 or now - Bank.warnedAt > 300000) then
        local oldest = now
        for _, t in ipairs(Bank.list) do if t.state == "pending" then oldest = math.min(oldest, t.queuedAt or now) end end
        if now - oldest > 20000 then
          Bank.warnedAt = now
          say(string.format(L"[Bank] The ViceJobsBank.asi plugin is not running: %s is waiting to be paid. Install it with the ViceJobs installer.", money(sum)))
        end
      end
    end
    if (changed or statusChanged) and build then build() end
  end

  function Bank.line()
    local pending, sum, failed = Bank.pending()
    local tail = (pending > 0 and string.format(L" +%s waiting", money(sum)) or "") .. (failed > 0 and string.format(L", %d failed", failed) or "")
    if not Bank.alive then return L"Payouts off: no plugin" .. tail end
    if Bank.state == "waiting" then return L"Payouts: waiting" .. tail end
    if Bank.state ~= "ready" then return L"Payouts: inactive" .. tail end
    return string.format(L"BuckMe %s, cash %s", Bank.bank >= 0 and money(Bank.bank) or "?",
      Bank.cash >= 0 and money(Bank.cash) or "?") .. tail
  end

  function Bank.report()
    Bank.readStatus(vh.ticks())
    local pending, sum, failed = Bank.pending()
    if not Bank.alive then
      say(L"[Bank] The ViceJobsBank.asi plugin is not running (no fresh bank_status.txt). It should be in the mods folder next to ViceMenu.asi.")
    else
      say(string.format(L"[Bank] Plugin %s: %s%s | BuckMe %s, cash %s, cash payouts: %s", tostring(Bank.version),
        Bank.state, Bank.why ~= "" and (" (" .. Bank.why .. ")") or "", Bank.bank >= 0 and money(Bank.bank) or "?",
        Bank.cash >= 0 and money(Bank.cash) or "?", Bank.credit and L"yes" or L"no"))
    end
    say(string.format(L"[Bank] Waiting %d (%s), failed %d, paid in total %s.", pending, money(sum), failed, money(stats.paid)))
  end
end

-- ---- menu -------------------------------------------------------------------------------------------------------

local UI = {}            -- menu pages and diagnostics

-- A menu page whose callbacks (actions, toggles, choices) go through safe().
-- ViceMenu's window holds about 34 characters a line: longer info text goes on to the next lines, at a space.
function UI.fit(t, width)
  t = tostring(t)
  if (utf8.len(t) or #t) <= width then return t end
  return t:sub(1, utf8.offset(t, width) - 1) .. "…"
end

local function guard(page)
  local g = {page = page}
  function g:action(label, f) page:action(label, safe(f)) end
  function g:toggle(label, on, f) page:toggle(label, on, f and safe(f)) end
  function g:choice(label, opts, i, f) page:choice(label, opts, i, f and safe(f)) end
  function g:link(label, other) page:link(label, other.page or other) end
  function g:info(t) page:info(UI.fit(t, 36)) end
  function g:clear() page:clear() end
  function g:title(t) if page.title then page:title(t) end end
  return g
end

local function setHornKey(key)
  local old = S.hornKey
  if old ~= key then pcall(vh.hotkey, old, nil) end
  local ok = pcall(vh.hotkey, key, safe(function() horn("key") end))
  if not ok then
    vh.notify(string.format(L"ViceJobs: key %s does not work in ViceMenu; keeping N", key))
    key = "N"
    vh.hotkey(key, safe(function() horn("key") end))
  end
  S.hornKey = key
end

local function indexOf(t, v) for i, x in ipairs(t) do if x == v then return i end end return 1 end

local function statusLines()
  if not job and duty then return string.format(L"On duty: %s, waiting", kindName(duty.kind)) end
  if not job then return L"Free: honk in a job vehicle" end
  local tow = job.kind == "tow"
  if job.kind == "truck" then return kindName("truck") .. ": " .. Truck.phaseText(job) end
  if job.kind == "fire" then
    return kindName("fire") .. ": " .. (({to_pickup = L"driving to the call", fight = L"fighting the fire",
      to_drop = L"back to the station"})[job.phase] or job.phase)
  end
  local phase = ({dispatch = L"connecting to dispatch",
    to_pickup = tow and L"driving to the car" or (job.kind == "amb" and L"driving to the patient" or L"picking up the customer"),
    boarding = L"getting in",
    to_drop = tow and L"towing to the impound lot" or (job.kind == "amb" and L"driving to the hospital" or L"driving to the destination"),
    dropoff = L"passenger getting out"})[job.phase] or job.phase
  return kindName(job.kind) .. ": " .. phase
end

-- Spawn a taxi (a Stanier G2 with its taxi kit) or a tow truck in front of the player and put them behind the wheel.
-- A version (preset) takes off every part it does not list, and in GTA VI the body is a part too (Kerosene
-- src/vehpresets.cpp: some versions leave only the wheels, as the Stanier taxi did). So: the parts before, the preset,
-- and a second later the parts it took off go back on, then the parts it brought go on again (they win their slots).
function UI.look(v, what)
  local l = DATA.looks[what][S.look[what]]
  if not l then return end
  if not l[2] then   -- no usable version: the model's taxi parts on the plain car
    UI.pendingLook = {v = v, parts = true, at = vh.ticks() + 600}
    return
  end
  UI.pendingLook = {v = v, id = l[2], at = vh.ticks() + 400}
end

-- A random body colour on a spawned taxi (one in twelve keeps the factory white).
UI.PAINTS = {0x1E999670, 0xBD7415B9, 0x05F909B9, 0x635D3720, 0xAD4290F0, 0x61474F9A, 0xB0682DDC, 0xBFA83E59,
  0xF2E0D1BB, 0x157F8FF3, 0xC2526BAE}   -- ViceMenu's Looks > Paint 1 colours (seen to change the body paint in game)
function UI.paintStep(now)
  local pa = UI.paintAt
  if not pa or now < pa.at then return end
  UI.paintAt = nil
  if not exists(pa.v) then return end
  local id = pa.id or (math.random(12) > 1 and UI.PAINTS[math.random(#UI.PAINTS)])
  if not id then return end
  if pa.again then UI.paintAt = {v = pa.v, at = now + 3000, id = id} end   -- once more: the version can paint it back
  if vh.add_part(pa.v, id) then vh.log(string.format("ViceJobs: taxi paint 0x%08X", id)) return end
  vh.log(string.format("ViceJobs: taxi paint 0x%08X refused", id))
end

function UI.lookStep(now)
  local pl = UI.pendingLook
  if not pl or now < pl.at then return end
  UI.pendingLook = nil
  if not exists(pl.v) then return end
  if pl.kit then
    local n = 0
    for _, id in ipairs(pl.kit) do if vh.add_part(pl.v, id) then n = n + 1 end end
    vh.log(string.format("ViceJobs: kit parts on: %d of %d", n, #pl.kit))
    return
  end
  if pl.parts then
    local m = TAXI_MODELS[vh.model_key(pl.v)]
    local n = 0
    for _, id in ipairs(m and m.parts or {}) do if vh.add_part(pl.v, id) then n = n + 1 end end
    vh.log(string.format("ViceJobs: taxi parts on the plain car: %d", n))
    return
  end
  try("_UNNAMED::_0x6641A3E95C5A9BCF", pl.v, pl.id)   -- once the car is streamed in
  vh.log(string.format("ViceJobs: version 0x%08X", pl.id))
end

function UI.spawn(what)
  local p = me()
  if not p then return end
  if vehicleOf(p) then say(L"[ViceJobs] Get out of the vehicle first.") return end
  if (S.look[what] or 1) > #DATA.looks[what] then S.look[what] = 1 end
  local l = DATA.looks[what][S.look[what]] or DATA.looks[what][1]
  local key = vh.find_model(l[1])
  if not key then say(L"[ViceJobs] ViceMenu does not know this vehicle.") return end
  local here = posOf(p)
  local heading = (try("ENTITY::GET_ENTITY_HEADING", p) or 0.0) * math.pi / 180
  local v = vh.spawn_vehicle(key, offset(p, 0.0, 5.0, 0.5), heading)
  if not v then say(L"[ViceJobs] The game did not create the vehicle (details in ViceHook.log).") return end
  UI.look(v, what)
  try("PED::SET_PED_INTO_VEHICLE", p, v, -1)
  if what == "taxi" then UI.paintAt = {v = v, at = vh.ticks() + 3000, again = true} end   -- a random paint, after the version
  vh.log(string.format("ViceJobs: spawned %s %s version %d", what, l[1], S.look[what]))
end

-- The version choice: saved for spawns, and put on the vehicle the player sits in when it is that model.
function UI.lookChoice(page, what)
  local names = {}
  if (S.look[what] or 1) > #DATA.looks[what] then S.look[what] = 1 end
  for i, l in ipairs(DATA.looks[what]) do names[i] = string.format("%s %d", l[1], i) end
  page:choice(L"Version", names, S.look[what], function(i)
    S.look[what] = i
    local p = me()
    local v = p and vehicleOf(p)
    if v and vh.model_key(v) == vh.find_model(DATA.looks[what][i][1]) then UI.look(v, what) end
    save()
  end)
end

function UI.fixHospital()
  local p = me()
  if not p then return end
  local here = posOf(vehicleOf(p) or p)
  local h, d = nearestHospital(here)
  if d > 600 then   -- a clinic or another medical point: a new drop-off of its own
    DATA.medPoints[#DATA.medPoints + 1] = vec(here.x, here.y, here.z)
    HOSPITALS[#HOSPITALS + 1] = {name = "Medical point " .. #DATA.medPoints, area = "", own = true, points = {vec(here.x, here.y, here.z)}}
    save()
    say(string.format(L"[ViceJobs] New medical point saved: %s (15 m radius).", "Medical point " .. #DATA.medPoints))
    return
  end
  hospFix[h.index] = vec(here.x, here.y, here.z)
  save()
  say(string.format(L"[ViceJobs] Drop-off saved: %s (15 m radius).", h.name))
end

-- Tow truck page: the drop-off at the nearest impound lot (at most 600 m away) is where the player stands; 3 m radius
-- around the towed car.
function UI.fixImpound()
  local p = me()
  if not p then return end
  local here = posOf(vehicleOf(p) or p)
  local lot, d, i = Tow.impound(here)
  if d > 600 then say(string.format(L"[ViceJobs] No impound lot is closer than 600 m (nearest: %s).", lot.name)) return end
  DATA.impoundFix[i] = vec(here.x, here.y, here.z)
  save()
  if build then build() end
  say(string.format(L"[ViceJobs] Impound drop-off saved: %s (3 m radius).", lot.name))
end

-- Truck page: a tractor in front of the player (and into it), or a trailer 11 m behind the player's vehicle.
function UI.spawnTruck(what)
  local p = me()
  if not p then return end
  local v = vehicleOf(p)
  local name = (what == "small" and DATA.trailers[S.trailer]) or (what == "semi" and "trailers") or DATA.tractors[S.tractor]
  local key = name and (MODELS.trailer[name] or vh.find_model(name))
  if not key then say(L"[ViceJobs] ViceMenu does not know this vehicle.") return end
  if what == "tractor" and v then say(L"[ViceJobs] Get out of the vehicle first.") return end
  local heading = (try("ENTITY::GET_ENTITY_HEADING", v or p) or 0.0) * math.pi / 180
  local back = what == "semi" and -13.0 or -8.0
  local at = what ~= "tractor" and offset(v or p, 0.0, v and back or 8.0, 0.8) or offset(p, 0.0, 6.0, 0.5)
  local e = vh.spawn_vehicle(key, at, heading)
  if not e then say(L"[ViceJobs] The game did not create the vehicle (details in ViceHook.log).") return end
  try("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", e, false, 0, false)
  if what == "tractor" then try("PED::SET_PED_INTO_VEHICLE", p, e, -1) else Truck.lastTrailer = e end
  if what == "semi" then
    Truck.withBody(e, key, at, heading, DATA.bodies[S.body], nil, function(t) Truck.lastTrailer = t end)
  end
  vh.log(string.format("ViceJobs: spawned %s", name))
end

function UI.saveBody()
  local t = Truck.lastTrailer
  local name = DATA.bodies[S.body]
  if not (t and exists(t)) then say(L"[ViceJobs] Spawn a semi-trailer first (or hook one up).") return end
  local ok, parts = pcall(vh.vehicle_parts, t)
  if not ok or type(parts) ~= "table" or #parts == 0 then say(L"[ViceJobs] The game gives no parts for this trailer.") return end
  Truck.BODY[name] = parts
  Truck.saveBodies()
  vh.log(string.format("ViceJobs: trailer body %s saved, %d parts", name, #parts))
  say(string.format(L"[ViceJobs] Saved: this trailer is a %s (%d parts).", L(name), #parts))
  if build then build() end
end

function UI.hook()
  local p = me()
  if not Truck.hookNearest(p and vehicleOf(p)) then say(L"[ViceJobs] No trailer within 18 m.") end
end

function UI.unhook()
  local p = me()
  if not Truck.unhook(p and vehicleOf(p)) then say(L"[ViceJobs] No trailer to unhook.") end
end

function UI.vehicleReport()
  local p = me()
  local v = p and vehicleOf(p)
  if not v then say(L"[Diagnostics] You are not in a vehicle.") return end
  local key = vh.model_key(v)
  local h = healthOf(v)
  local maxH = try("ENTITY::GET_ENTITY_MAX_HEALTH", v, false) or 0
  local isDriver = driverOf(v) == p
  local isTaxi, taxiParts, full = taxiInfo(v)
  say(string.format(L"[Diagnostics] Model %s (0x%X), type: %s, driver: %s", vh.model_name(key) or "?", key,
    jobVehicleKind(v) or L"none", isDriver and L"yes" or L"no"))
  if taxiPartSet[key] then
    say(string.format(L"[Diagnostics] Taxi: %s (TAXI parts: %d, parts list %s)", isTaxi and L"yes" or L"no (civilian version)",
      taxiParts, full and L"complete" or L"incomplete"))
  end
  say(string.format(L"[Diagnostics] Health %d/%d, body %.0f, engine %.0f, speed %.1f m/s", h.h, maxH, h.b, h.e, speedOf(v)))
end

function UI.roadReport()
  local p = me()
  if not p then return end
  local here = posOf(vehicleOf(p) or p)
  say(string.format(L"[Diagnostics] Road here: %s | road test: %s (%d yes / %d no) | road points: %d",
    onRoad(here) and L"yes" or L"no", roadCheck.state, roadCheck.yes, roadCheck.no, #ROADS))
end

function UI.blipTest()
  local p = me()
  if not p then return end
  if job then say(L"[Diagnostics] The blip test works only without a job.") return end
  local at = offset(vehicleOf(p) or p, 0.0, 30.0, 0.0)
  local old = S.blips
  S.blips = true
  local ok = blipShow(at, ICON.goal)
  S.blips = old
  if ok then
    UI.testBlipUntil = vh.ticks() + 30000
    say(string.format(L"[Diagnostics] Blip 30 m ahead of you (id %s). It disappears in 30 s.", tostring(blip.id)))
  else
    say(L"[Diagnostics] The game did not create the blip (BLIP_ADD_FOR_COORDS). Details in ViceHook.log.")
  end
end

function gps.test()
  local p = me()
  if not p then return end
  if job then say(L"[Diagnostics] The route test works only without a job.") return end
  local at = offset(vehicleOf(p) or p, 0.0, 300.0, 0.0)
  local old = S.gps
  S.gps, gps.failed = true, false
  local ok = gps.set(at, at.z)
  S.gps = old
  if ok then
    gps.testUntil = vh.ticks() + 30000
    say(L"[Diagnostics] Waypoint 300 m ahead of you: the game should show a GPS route. It disappears in 30 s.")
  else
    say(L"[Diagnostics] The waypoint did not work (details in ViceHook.log).")
  end
end

function UI.logReport()
  vh.log(string.format("ViceJobs %s report: ViceHook %s, places %d, roads %d, road test %s %d/%d, blip %s, ped pool %d",
    VERSION, tostring(vh.version()), #PLACES, #ROADS, roadCheck.state, roadCheck.yes, roadCheck.no, tostring(blip.id), #pool))
  for name, err in pairs(failedNatives) do vh.log("ViceJobs: not working " .. name .. ": " .. err) end
  local pending, sum, failed = Bank.pending()
  vh.log(string.format("ViceJobs: bank %s (%s, %s), czeka %d/%d, nieudane %d, GPS %s", tostring(Bank.alive), Bank.state,
    Bank.why, pending, sum, failed, gps.failed and L"not working" or "ok"))
  say(L"[Diagnostics] Report saved in ViceHook.log.")
end

build = function()
  UI.set:title(L"ViceJobs: settings")
  UI.amb:title(L"ViceJobs: ambulance")
  UI.taxi:title(L"ViceJobs: taxi")
  UI.tow:title(L"ViceJobs: tow truck")
  UI.hist:title(L"ViceJobs: recent jobs")
  UI.diag:title(L"ViceJobs: diagnostics")
  local function miles(list) local t = {} for i, m in ipairs(list) do t[i] = string.format(L"%g mi", m) end return t end
  local function near(list, x) local b = 1 for i, m in ipairs(list) do if math.abs(m - x) < math.abs(list[b] - x) then b = i end end return b end
  local mults = {}
  for i, m in ipairs(DATA.taxiOpt.mult) do mults[i] = string.format("%gx", m) end
  -- a "from" and "up to" pair of choices over LIST for S[lo] and S[hi], kept in order
  local function range(page, labelLo, labelHi, list, lo, hi)
    page:choice(labelLo, miles(list), near(list, S[lo]), function(i)
      S[lo] = list[i]
      if S[hi] <= S[lo] then S[hi] = list[math.min(i + 1, #list)] end
      save() build()
    end)
    page:choice(labelHi, miles(list), near(list, S[hi]), function(i)
      S[hi] = list[i]
      if S[lo] >= S[hi] then S[lo] = list[math.max(i - 1, 1)] end
      save() build()
    end)
  end
  local function mult(page, key)
    page:choice(L"Pay multiplier", mults, near(DATA.taxiOpt.mult, S[key]), function(i) S[key] = DATA.taxiOpt.mult[i] save() build() end)
  end

  UI.main:clear()
  UI.main:info(statusLines())
  UI.main:info(string.format(L"Earned: %s", money(stats.earned)))
  UI.main:info(Bank.line())
  UI.main:action(L"Start jobs", function() horn("menu") end)
  UI.main:action(L"Stop jobs", function() cancelJob() end)
  UI.main:link(L"Ambulance", UI.amb)
  UI.main:link(L"Taxi", UI.taxi)
  UI.main:link(L"Tow truck", UI.tow)
  UI.main:link(L"Fire rescue", UI.fire)
  if DATA.trucking then
    UI.main:link(L"Truck (preview)", UI.truck)
    UI.main:link(L"Car trailers", UI.trail)
  end
  UI.main:link(L"Settings", UI.set)
  UI.main:link(L"Recent jobs", UI.hist)
  UI.main:link(L"Diagnostics", UI.diag)
  UI.main:info(string.format(L"Horn %s: start, hold 3 s: stop", S.hornKey .. (S.padHorn and "/L3" or "")))

  UI.amb:clear()
  range(UI.amb, L"Scene from", L"Scene up to", DATA.taxiOpt.amb, "ambMin", "ambMax")
  mult(UI.amb, "ambMult")
  UI.lookChoice(UI.amb, "amb")
  UI.amb:action(L"Spawn ambulance", function() UI.spawn("amb") end)
  UI.amb:action(L"Save hospital drop-off here", UI.fixHospital)
  local own = 0
  for _ in pairs(hospFix) do own = own + 1 end
  UI.amb:info(string.format(L"Pay $%d-%d, x2 at 100%% condition", round(80 * S.ambMult), round(250 * S.ambMult)))
  UI.amb:info(string.format(L"Own hospital drop-offs: %d", own))

  UI.fire:clear()
  mult(UI.fire, "fireMult")
  UI.fire:choice(L"Dispatcher calls", {L"off", L"rare", L"normal", L"often"}, S.firePhone, function(i)
    S.firePhone = i
    FIRE.ringAt = nil
    save()
  end)
  UI.fire:action(L"Spawn fire truck", FIRE.spawnTruck)
  UI.fire:info(string.format(L"Pay $%d-%d, back at the station", round(80 * S.fireMult), round(250 * S.fireMult)))
  UI.fire:info(L"Honk in a fire truck for a call")

  UI.taxi:clear()
  range(UI.taxi, L"Customer from", L"Customer up to", DATA.taxiOpt.pick, "pickMin", "pickMax")
  range(UI.taxi, L"Fare from", L"Fare up to", DATA.taxiOpt.trip, "tripMin", "tripMax")
  mult(UI.taxi, "taxiMult")
  UI.taxi:toggle(L"Any ordinary car", S.anyCar, function(on) S.anyCar = on hold.kindVeh = nil save() build() end)
  UI.lookChoice(UI.taxi, "taxi")
  UI.taxi:action(L"Spawn taxi", function() UI.spawn("taxi") end)

  UI.tow:clear()
  range(UI.tow, L"Car from", L"Car up to", DATA.taxiOpt.tow, "towMin", "towMax")
  mult(UI.tow, "towMult")
  local pct = {}
  for i, a in ipairs(DATA.taxiOpt.armed) do pct[i] = a .. "%" end
  UI.tow:choice(L"Armed owner (day)", pct, near(DATA.taxiOpt.armed, S.armed), function(i) S.armed = DATA.taxiOpt.armed[i] save() end)
  UI.lookChoice(UI.tow, "tow")
  UI.tow:action(L"Spawn tow truck", function() UI.spawn("tow") end)
  UI.tow:action(L"Save impound drop-off here", UI.fixImpound)
  local fixed = 0
  for _ in pairs(DATA.impoundFix) do fixed = fixed + 1 end
  UI.tow:info(string.format(L"Own impound drop-offs: %d (3 m)", fixed))
  UI.tow:info(L"Tow cars to the police impound")

  if DATA.trucking then
  UI.truck:clear()
  range(UI.truck, L"Loading from", L"Loading up to", DATA.truckOpt, "truckMin", "truckMax")
  mult(UI.truck, "truckMult")
  UI.truck:choice(L"Tractor", DATA.tractors, math.min(S.tractor, #DATA.tractors), function(i) S.tractor = i save() end)
  UI.truck:action(L"Spawn tractor", function() UI.spawnTruck("tractor") end)
  local bodies = {}
  for i, n in ipairs(DATA.bodies) do bodies[i] = L(n) .. (Truck.BODY[n] and " ✓" or "") end
  UI.truck:choice(L"Trailer body", bodies, math.min(S.body, #bodies), function(i) S.body = i save() end)
  UI.truck:action(L"Spawn semi-trailer behind", function() UI.spawnTruck("semi") end)
  UI.truck:action(L"Save trailer behind as this body", UI.saveBody)
  UI.truck:action(L"Hook up the trailer", UI.hook)
  UI.truck:action(L"Unhook the trailer", UI.unhook)
  UI.truck:info(string.format(L"Freight points: %d", #Truck.POINTS))
  UI.truck:info(L"Honk in the tractor for cargo")

  UI.trail:clear()
  UI.trail:toggle(L"Jobs for cars with a hitch", S.hitchJobs, function(on) S.hitchJobs = on hold.kindVeh = nil save() end)
  UI.trail:choice(L"Trailer", DATA.trailers, math.min(S.trailer, #DATA.trailers), function(i) S.trailer = i save() end)
  UI.trail:action(L"Spawn trailer behind", function() UI.spawnTruck("small") end)
  UI.trail:action(L"Hook up the trailer", UI.hook)
  UI.trail:action(L"Unhook the trailer", UI.unhook)
  UI.trail:action(L"Does this car have a hitch?", function()
    local p = me()
    local v = p and vehicleOf(p)
    if not v then say(L"[ViceJobs] Get into the car first.") return end
    local ok, parts = pcall(vh.vehicle_parts, v)
    say(string.format(L"[ViceJobs] Hitch: %s (%d parts read)", Truck.hasHitch(v) and L"yes" or L"no", ok and type(parts) == "table" and #parts or 0))
  end)
  end
  UI.tow:info(string.format(L"Up to $%d, $0 at 80%% damage", round(300 * S.towMult)))

  UI.set:clear()
  local langNames = {L"Auto (VODKA)"}
  for _, n in ipairs(LANG.names) do langNames[#langNames + 1] = n end
  local li = 1
  for i, c in ipairs(LANG.codes) do if c == S.lang then li = i + 1 end end
  UI.set:choice("Language", langNames, li, function(i)
    S.lang = i == 1 and "auto" or LANG.codes[i - 1]
    LANG.pick(S.lang)
    save() build()
  end)
  UI.set:choice(L"Horn key", HORN_KEYS, indexOf(HORN_KEYS, S.hornKey), function(i)
    setHornKey(HORN_KEYS[i]) save() build()
  end)
  UI.set:toggle(L"Horn on pad (L3)", S.padHorn, function(on) S.padHorn = on save() build() end)
  UI.set:choice(L"Pay to", {L(PAY_CHOICES[1]), L(PAY_CHOICES[2])}, indexOf(PAY_TARGETS, S.payTo), function(i)
    S.payTo = PAY_TARGETS[i] save() build()
  end)
  UI.set:toggle(L"GPS route", S.gps, function(on)
    S.gps = on
    if not on then gps.clear() elseif job then local t = currentTarget() if t then gps.set(t, posOf(job.veh).z) end end
    save()
  end)
  UI.set:toggle(L"Passengers as peds", S.realPeds, function(on) S.realPeds = on save() end)
  UI.set:toggle(L"Pink target marker", S.blips, function(on)
    S.blips = on
    if not on then blipHide() elseif job then local t = currentTarget() if t then blipShow(t, targetIcon()) end end
    save()
  end)
  UI.set:choice(L"Stop radius", STOP_CHOICES, indexOf(STOP_METERS, S.stop), function(i)
    S.stop = STOP_METERS[i] save()
  end)
  UI.set:toggle(L"Learn roads", S.learn, function(on) S.learn = on save() end)

  UI.hist:clear()
  UI.hist:info(string.format(L"Earned: %s", money(stats.earned)))
  UI.hist:info(string.format(L"Paid into the game: %s", money(stats.paid)))
  UI.hist:info(string.format(L"Best: %s, driven: %s", money(stats.best), distText(stats.driven)))
  UI.hist:info(string.format(L"Ambulance %d, taxi %d, tow %d, failed %d", stats.amb, stats.taxi, stats.tow, stats.failed))
  UI.hist:info(string.format(L"Truck deliveries: %d", stats.truck))
  UI.hist:info(string.format(L"Fire calls: %d", stats.fire))
  if #history == 0 then UI.hist:info(L"No jobs yet.") end
  for _, h in ipairs(history) do
    local kind, pay, text = h:match("^(%a+)|(%-?%d+)|(.*)$")
    if kind then UI.hist:info(string.format("%s %s: %s", kindName(kind), money(tonumber(pay)), text)) end
  end

  UI.diag:clear()
  UI.diag:link("Taxi tests", UI.dTaxi)
  UI.diag:link("Ambulance tests", UI.dAmb)
  UI.diag:link("Fire rescue tests", UI.dFire)
  UI.diag:link("Truck and trailer tests", UI.dTruck)
  UI.diag:link("General: GPS, bank, roads, log", UI.dGen)
  UI.diag:info(string.format("ViceJobs %s, ViceHook %s", VERSION, tostring(vh.version())))
  UI.diag:info(Bank.line())

  UI.dTaxi:clear()
  UI.dTaxi:choice("Next taxi fare", {"normal", "group of 2", "group of 3", "thief"}, Scene.FORCE_I or 1, function(i)
    Scene.FORCE_I = i
    Scene.FORCE = ({false, "two", "three", "thief"})[i] or nil
  end)
  UI.dTaxi:action("Passenger chat test: next line", function() FIRE.chatTest(1) end)
  UI.dTaxi:action("Passenger chat test: same again", function() FIRE.chatTest(0) end)
  UI.dTaxi:action(L"Passenger test", Test.start)
  UI.dTaxi:action(L"Passenger voice test", function()
    local p = me()
    local v = p and vehicleOf(p)
    if not v then say(L"[Diagnostics] Get into a vehicle with a passenger.") return end
    for s = 0, 3 do
      local q = native("VEHICLE::GET_PED_IN_VEHICLE_SEAT", v, s)
      if q and q ~= p then speak(s, "scared") say(string.format(L"[Diagnostics] The passenger in seat %s should say something.", s)) return end
    end
    say(L"[Diagnostics] No passenger in the vehicle.")
  end)

  UI.dAmb:clear()
  UI.dAmb:action(L"Door test (next door)", function()
    local p = me()
    local v = p and vehicleOf(p)
    if not v then say(L"[Diagnostics] You are not in a vehicle.") return end
    UI.door = ((UI.door or -1) + 1) % 6
    for d = 0, 5 do try("VEHICLE::SET_VEHICLE_DOOR_SHUT", v, d, false) end
    try("VEHICLE::SET_VEHICLE_DOOR_OPEN", v, UI.door, false, false)
    say(string.format(L"[Diagnostics] Door %d open.", UI.door))
  end)

  UI.dFire:clear()
  UI.dFire:action("Fire test: spawn fire truck + crew", FIRE.spawnTruck)
  UI.dFire:action("Fire test: save this truck's look", FIRE.saveLook)
  UI.dFire:choice("Next fire call", {"random", "car fire", "house fire", "dumpster fire", "person trapped", "gang ambush"},
    FIRE.FORCE_I or 1, function(i)
      FIRE.FORCE_I = i
      FIRE.FORCE = ({false, "car", "house", "dumpster", "trapped", "ambush"})[i] or nil
    end)
  UI.dFire:action("Fire dispatcher: call me now", function()
    if job then say("[ViceJobs] Finish the job first.") return end
    FIRE.ring()
  end)
  UI.dFire:action("Fire test: start a fire ahead", FIRE.testFire)
  UI.dFire:action("Fire test: crew out to the fire", FIRE.crewOut)
  UI.dFire:action("Fire test: spawn a cat", FIRE.cat)
  UI.dFire:action("Fire test: phone call", FIRE.phoneTest)

  UI.dTruck:clear()
  for _, cat in ipairs({"semi", "box", "goose", "car"}) do UI.dTruck:link(Truck.CATS[cat].title, UI["dCat_" .. cat]) end
  UI.dTruck:info("Saved to trailer_catalog.txt")
  for _, cat in ipairs({"semi", "box", "goose", "car"}) do
    local pg, c = UI["dCat_" .. cat], Truck.CATS[cat]
    pg:clear()
    pg:choice("Kind", c.kinds, Truck.catKind[cat], function(i) Truck.catKind[cat] = i end)
    pg:action(c.self and "Save the truck I sit in" or "Save the trailer behind", function() Truck.catalogAsk(cat) end)
    pg:info(c.self and "Sit at the wheel of the truck" or "Sit at the wheel, the trailer hooked")
  end

  UI.dGen:clear()
  UI.dGen:info(string.format("ViceJobs %s, ViceHook %s", VERSION, tostring(vh.version())))
  UI.dGen:info(string.format(L"Places %d, roads %d", #PLACES, #ROADS))
  UI.dGen:info(Bank.line())
  UI.dGen:action(L"Vehicle report", UI.vehicleReport)
  UI.dGen:action(L"Is there a road here?", UI.roadReport)
  UI.dGen:action(L"Bank plugin status", Bank.report)
  UI.dGen:action(L"Test transfer $1", function()
    Bank.queue(1, S.payTo)
    say(string.format(L"[Bank] Test transfer of $1 to %s sent to the plugin.", Bank.targetName(S.payTo)))
    build()
  end)
  UI.dGen:action(L"Retry failed transfers", Bank.retry)
  UI.dGen:action(L"GPS route test", gps.test)
  UI.dGen:action(L"Blip test", UI.blipTest)
  UI.dGen:action(L"Banner and sound test", function()
    if not fxReady() then
      say(string.format(L"[Diagnostics] An old ViceJobsBank plugin is running (%s): restart the game to load the new one.", tostring(Bank.version)))
    end
    show("done", L"JOB COMPLETE", "+" .. money(480), L"On-screen banner test", 6000)
    sound("done")
  end)
  UI.dGen:action(L"Report to ViceHook.log", UI.logReport)
  UI.dGen:action(L"Clear learned roads", function()
    ROADS, roadGrid = {}, {}
    saveRoads()
    say(L"[Diagnostics] Learned roads cleared.")
    build()
  end)
end

-- ---- loop -----------------------------------------------------------------------------------------------------

local loop = {nextTick = 0, padOk = true, errors = 0, errorAt = 0, paused = false}

local function frame(now)
  if S.padHorn and loop.padOk then
    local ok, r = pcall(native, "PAD::IS_CONTROL_JUST_PRESSED", 0, HORN_CONTROL)
    if not ok then loop.padOk = false vh.log("ViceJobs: pad horn off: " .. tostring(r))
    elseif r then horn("pad") end
    local ok2, down = pcall(native, "PAD::IS_CONTROL_PRESSED", 0, HORN_CONTROL)
    down = ok2 and down == true
    if down ~= hold.padDown then hold.padDown, hold.padSince = down, now end
  end
  if now < loop.nextTick then return end
  loop.nextTick = now + TICK_MS
  local p = me()
  if not p then return end
  local v = vehicleOf(p)
  local isDriver = v ~= nil and driverOf(v) == p
  if v and isDriver then learn(now, v) end
  if FIRE.honk then FIRE.honk = nil hold.pending = "phone" end
  if hold.pending then handleHorn(now, p, v, isDriver) end
  if duty or job then
    local held, since = hornHeld(now)
    if held >= HOLD_CANCEL_MS and since and since ~= hold.used then
      hold.used = since
      if duty and duty.since < since then endDuty(now, job and L"You cancelled the job." or L"You ended your shift.") end
    end
  end
  if job then updateJob(now, p, v, isDriver) end
  if duty and not job then updateDuty(now, p, v, isDriver) end
  updatePolice(p)
  updateWantedNotice(now, p, v, isDriver)
  UI.lookStep(now)
  UI.paintStep(now)
  Truck.catalogTick(now)
  Truck.tick(now)
  FIRE.tick(now)
  Scene.cleanup(now, posOf(v or p))
  FX.fuel(now, v, isDriver)
  updateLeaving(now)
  if test then Test.update(now) end
  if UI.testBlipUntil and now > UI.testBlipUntil then
    UI.testBlipUntil = nil
    if not job then blipHide() end
  end
  if gps.testUntil and now > gps.testUntil then
    gps.testUntil = nil
    if not job then gps.clear() end
  end
  Bank.poll(now)
  if roadsDirty and now - roadsSavedAt > 60000 then
    roadsSavedAt = now
    saveRoads()
  end
end

onError = function(err, now)
  loop.errors = loop.errors + 1
  vh.log("ViceJobs: error: " .. tostring(err))
  if now - loop.errorAt > 30000 then
    loop.errorAt = now
    vh.notify(L"ViceJobs: error (details in ViceHook.log): " .. tostring(err):sub(1, 90))
  end
  if job then
    local j = job
    job = nil
    pcall(blipHide)
    pcall(gps.clear)
    if j.ped then pcall(wanderOff, j.ped) end
  end
  duty = nil
  if loop.errors >= 30 then
    loop.paused = true
    vh.notify(L"ViceJobs: too many errors, mod paused. Send ViceHook.log to the author; Reload Lua mods will start it again.")
  end
end

local function init()
  BLIP_STYLE = joaat("blip_style_objective")
  ICON = {patient = joaat("blip_npc_large"), fare = joaat("blip_npc"), goal = joaat("blip_objective")}
  HORN_CONTROL = joaat("INPUT_VEH_HORN")
  math.randomseed(vh.ticks())
  load()
  LANG.pick(S.lang)
  loadPlaces()
  NOGO.load()
  FIRE.loadLook()
  Truck.load()
  Truck.loadBodies()
  loadRoads()
  blipRestore()
  if Bank.legacy then
    Bank.queue(Bank.legacy)
    say(string.format(L"[Bank] Earnings from ViceJobs 0.1.0 (%s) go to %s.", money(Bank.legacy), Bank.targetName(S.payTo)))
    Bank.legacy = nil
  end
  UI.main = guard(vh.page("ViceJobs"))
  UI.set = guard(vh.page(L"ViceJobs: settings"))
  UI.amb = guard(vh.page(L"ViceJobs: ambulance"))
  UI.fire = guard(vh.page(L"ViceJobs: fire rescue"))
  UI.hist = guard(vh.page(L"ViceJobs: recent jobs"))
  UI.taxi = guard(vh.page(L"ViceJobs: taxi"))
  UI.tow = guard(vh.page(L"ViceJobs: tow truck"))
  UI.diag = guard(vh.page(L"ViceJobs: diagnostics"))
  UI.dTaxi = guard(vh.page("Diagnostics: taxi"))
  UI.dAmb = guard(vh.page("Diagnostics: ambulance"))
  UI.dFire = guard(vh.page("Diagnostics: fire rescue"))
  UI.dTruck = guard(vh.page("Diagnostics: trucks and trailers"))
  for _, cat in ipairs({"semi", "box", "goose", "car"}) do UI["dCat_" .. cat] = guard(vh.page("Catalog: " .. Truck.CATS[cat].title)) end
  UI.dGen = guard(vh.page("Diagnostics: general"))
  if DATA.trucking then
    UI.truck = guard(vh.page(L"ViceJobs: truck"))
    UI.trail = guard(vh.page(L"ViceJobs: car trailers"))
  end
  setHornKey(S.hornKey)
  for _, name in ipairs(PED_NAMES) do
    local ok, key, kind = pcall(vh.find_model, name)
    if ok and key and (kind == nil or kind == "ped") then pedKeys[#pedKeys + 1] = key end
  end
  if #pedKeys < 4 then for _, k in ipairs(PED_MODELS) do pedKeys[#pedKeys + 1] = k end end
  for _, list in ipairs({{DATA.cars, MODELS.carList, MODELS.car}, {DATA.motos, MODELS.motoList}, {{"towtruck"}, {}, MODELS.tow},
      {DATA.tractors, {}, MODELS.truck}, {DATA.trailers, {}, MODELS.trailer}}) do
    for _, name in ipairs(list[1]) do
      local ok, key, kind = pcall(vh.find_model, name)
      if ok and key and (kind == nil or kind == "vehicle") then
        list[2][#list[2] + 1] = key
        if list[3] == MODELS.trailer then MODELS.trailer[name] = key
        elseif list[3] then list[3][key] = name end
      end
    end
  end
  build()
  vh.on_frame(function()
    if loop.paused then return end
    local now = vh.ticks()
    local ok, err = pcall(frame, now)
    if not ok then onError(err, now) end
  end)
  if introSession ~= vh.session() then
    introSession = vh.session()
    save()
    say(string.format(L"ViceJobs %s: honk (%s) in an ambulance or a taxi to start jobs.", VERSION, S.hornKey))
  end
end

init()

-- For the offline tests (tools/test.lua): internal functions, no effect on the game.
VICEJOBS = {joaat = joaat, money = money, distText = distText, 
  ambulancePay = ambulancePay, taxiPay = taxiPay, job = function() return job end, places = PLACES, roads = ROADS,
  hospitals = HOSPITALS, pool = pool, settings = S, stats = stats, roadCheck = roadCheck, bank = Bank, gps = gps,
  taxiInfo = taxiInfo, nearestHospital = nearestHospital, duty = function() return duty end, fx = FX, pedKeys = pedKeys,
  nogo = NOGO, truck = Truck, fire = FIRE, remember = remember, models = MODELS, impounds = DATA.impounds, scene = Scene}
