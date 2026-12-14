-- ViceJobs 0.3.2: zlecenia dla kierowcy karetki i taksówki w GTA VI (tryb fabularny), jako mod Lua dla ViceMenu
-- (ViceHook 0.9.0+, pod VODKA / larp / VIctory). Używa tylko publicznego API Lua ViceHooka (docs/lua-api.md).
--
-- Jak grać: wsiądź do karetki albo taksówki (żółty Stanier G2 lub Minivan z kogutem TAXI) jako kierowca i zatrąb
-- (klawisz N, domyślny klakson w VODKA; zmienisz go w ViceMenu > Lua mods > ViceJobs > Ustawienia). Centrala wysyła
-- zlecenie, a gra wyznacza trasę GPS do celu (waypoint).
--   Karetka: nie możesz być poszukiwany. Jedź na miejsce zdarzenia (do ok. 5 min jazdy), zatrzymaj się przy rannym,
--            zawieź go do najbliższego szpitala. Zapłata 200-500 $: szybkość, dystans, stan pacjenta (brak uszkodzeń).
--            Przy znacznych uszkodzeniach pojazdu (od 25 %) nie ma zapłaty.
--   Taksówka: jedź po klienta, zatrzymaj się obok niego (domyślnie 7 m), poczekaj, aż wsiądzie, zawieź go w miejsce
--            przy drodze 1-7 mil dalej. Zapłata: taryfa za milę + napiwek za szybki i bezpieczny kurs.
-- Zapłata trafia na konto BuckMe albo do gotówki postaci przez wtyczkę ViceJobsBank.asi (pliki bank_*.txt w folderze
-- moda): API Lua nie sięga pieniędzy w grze.

local VERSION = "0.4.0"

-- Tłumaczenia: lang_<kod>.txt (wiersz: tekst polski TAB tłumaczenie). L"..." zwraca tekst w języku gracza.
local LANG = {code = "pl", t = {}, en = {}}
local function L(s) return LANG.t[s] or LANG.en[s] or s end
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
-- Kod języka z nazwy (pl, pl-PL, pt-BR, zh-Hant-TW...): jeden z LANG.codes albo nil.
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
-- "auto": język z VODKA (launcher-config.json), inaczej z Windows; oba podaje wtyczka w lang.txt.
function LANG.pick(pref)
  local code = LANG.match(pref)
  if not code then
    local text = vh.read_file("lang.txt") or ""
    code = LANG.match(text:match("launcher=([%w%-_]+)")) or LANG.match(text:match("windows=([%w%-_]+)")) or "en"
  end
  LANG.code = code
  LANG.en = code == "pl" and {} or LANG.read("en")
  LANG.t = (code == "pl" or code == "en") and {} or LANG.read(code)
  if code == "en" then LANG.t = LANG.en end
end
local SAVE_FILE, ROADS_FILE, BLIP_FILE, PLACES_FILE = "save.txt", "roads.txt", "blip.txt", "places.txt"
local BANK_FILES = {requests = "bank_requests.txt", results = "bank_results.txt", status = "bank_status.txt"}
local FX_FILE, INPUT_FILE = "fx.txt", "input.txt"   -- polecenia dla wtyczki (napisy, dźwięki, głos) i klakson od niej
local SAVE_FORMAT = 1
local TICK_MS = 200                 -- co ile ms działa logika (klakson z pada sprawdzany jest co klatkę)

-- ---- ustawienia (zapisywane w save.txt) ---------------------------------------------------------------------

local HORN_KEYS = {"N", "E", "H", "G", "Q", "B", "PAGEUP"}
local STOP_CHOICES, STOP_METERS = {"5 m", "7 m", "10 m"}, {5, 7, 10}
local PAY_CHOICES, PAY_TARGETS = {"BuckMe (konto w telefonie)", "gotówka"}, {"bank", "cash"}

local S = {
  hornKey = "N",      -- klawisz klaksonu (VODKA: N)
  padHorn = true,     -- klakson z pada przez PAD::IS_CONTROL_JUST_PRESSED (eksperymentalne)
  realPeds = true,    -- pasażerowie i ranni jako postacie w grze
  gps = true,         -- trasa GPS do celu: waypoint gracza, jak przy zaznaczeniu punktu na mapie
  blips = false,      -- dodatkowy różowy znacznik celu (styl misji)
  payTo = "bank",     -- wypłata: "bank" (BuckMe) albo "cash" (gotówka)
  nav = 15,           -- przypomnienie trasy co N s (0: wyłączone)
  stop = 7,           -- promień zatrzymania przy pasażerze (m)
  learn = true,       -- zapamiętuj punkty dróg podczas jazdy
  lang = "auto",      -- język: "auto" (jak VODKA, inaczej Windows) albo kod z LANG.codes
}

-- ---- stałe gry ------------------------------------------------------------------------------------------------

-- Modele: klucze 64-bit z list spawnu ViceMenu (MurmurHash3 x64_128 nazwy; sprawdzone w tools/make_places.py).
local AMBULANCE_MODELS = {[0x3B0670BEA7102573] = "ambulance", [0x4987C27AFC041E6D] = "ambulance2"}
local PED_NAMES = {   -- przechodnie (bez postaci z fabuły), z list ViceMenu; klucze niżej, gdy vh.find_model nie zna nazwy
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

-- Szpitale z danych gry: tabela miejsc gry 1.0.2.1 (odczytana z działającej gry w shyncf-source/gta6-runtime-hashes,
-- data/locations/places.tsv, position_check = game_table). St. Vitus ma tam cztery punkty: dwa "Hospital St. Vitus",
-- "Tratamento St. Vitus" i "UTI St. Vitus"; Vice City Hospital jeden ("Hospital de Vice City"). Gra ma też "Centro
-- Médico de Capri" (obiekt mapy bez pozycji w tych danych): pozycja z mapy gtadb.org, przybliżona.
-- Promień: jak blisko punktu trzeba się zatrzymać. Gracz może dopisać własny podjazd (Ustawienia), z promieniem 15 m.
local HOSPITALS = {
  {name = "St. Vitus Medical Center", area = "Vice Beach", points = {{x = 1026.8, y = 2078.6, z = 3.2},
    {x = 986.1, y = 2153.1, z = 3.9}, {x = 1194.0, y = 2139.0, z = 2.9}, {x = 942.6, y = 2180.8, z = 2.8}}},
  {name = "Vice City Hospital", area = "Rockridge", points = {{x = -1100.2, y = 947.0, z = 6.6}}},
  {name = "Capri Medical Center", area = "Capri", points = {{x = -6876.5, y = -123.4}}, approx = true},
}
local HOSPITAL_RADIUS = {game = 35, approx = 45, own = 15}
local HOSPITAL_MAX_DISTANCE = 9000   -- dalej od każdego szpitala centrala nie przyjmuje zgłoszeń

-- Taksówki: w GTA VI to nie osobne modele, tylko Stanier G2 albo Minivan w wersji "Taxi" (zestaw części gry:
-- "Stanier G2 Taxi" C9034744, "Minivan Taxi" 000EFAC4). Kurs tylko w aucie tego modelu z częściami taksówki
-- (kogut, reklama na dachu, numer). Identyfikatory części z plików gry (Kerosene data/vehicle_parts.txt,
-- vehicle_model_parts.txt: każda część modelu z "Taxi" w nazwie); kits: zestaw i jego warianty, gdyby gra podawała je
-- zamiast pojedynczych części.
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

-- Trasa GPS: HUD::_SET_NEW_WAYPOINT_AT_COORD (0x43D5F41AED047FF0) stawia waypoint gracza, a gra sama rysuje do niego
-- trasę. Bierze x, y, z jako TRZY osobne liczby i flagę (VISE, docs/re-deep/cam-hud-streaming-1.0.2.1.md); w spisie
-- ViceHooka jest pod nazwą TASK::_0x43D5F41AED047FF0 ("vfffi"). SET_WAYPOINT_OFF zdejmuje waypoint i trasę.
local NATIVE_SET_WAYPOINT = "TASK::_0x43D5F41AED047FF0"

local AMB_CALLS = {
  "Wypadek drogowy, kierowca z urazem głowy", "Potrącenie pieszego", "Zasłabnięcie na chodniku",
  "Upadek z wysokości, podejrzenie złamania", "Silny ból w klatce piersiowej", "Reakcja alergiczna",
  "Udar cieplny", "Wypadek motocyklisty", "Atak astmy", "Rozcięta ręka, silne krwawienie",
  "Skręcona kostka, pacjent nie może iść", "Omdlenie w kolejce do sklepu",
}
local TAXI_CALLS = {
  "Klient czeka", "Turystka z walizką czeka", "Spieszący się biznesmen czeka", "Para po kolacji czeka",
  "Klient po imprezie czeka", "Starszy pan z zakupami czeka",
}

-- Wynagrodzenie (README: "Zarobki").
local AMB_PAY = {base = 200, speed = 110, dist = 90, care = 100, heavy = 0.25, distFull = 7000}
local TAXI_PAY = {flag = 10, perMile = 22, tip = 0.30, perDamage = 3.0, floor = 0.30}
local MILE = 1609.34
local TAXI_PICKUP = {0.1 * MILE, 0.8 * MILE}   -- klient 0,1-0,8 mili od taksówki
local TAXI_TRIP = {1 * MILE, 7 * MILE}         -- kurs 1-7 mil (krótkie dużo częściej)
local FAST_ROAD = 24                 -- m/s (86 km/h): punkt drogi nauczony szybciej to autostrada
local HOLD_CANCEL_MS = 3000          -- przytrzymanie klaksonu kończy zlecenie i dyżur

local BLIP_STYLE = 0  -- ustawiane w init() przez joaat
local ICON = {}
local HORN_CONTROL = 0

-- ---- narzędzia ------------------------------------------------------------------------------------------------

local function clamp(v, a, b) if v < a then return a elseif v > b then return b end return v end
local function round(v) return math.floor(v + 0.5) end
local function vec(x, y, z) return {x = x, y = y, z = z or 0.0} end
local function dist2(a, b) local dx, dy = a.x - b.x, a.y - b.y return math.sqrt(dx * dx + dy * dy) end

-- Hash RAGE (joaat) małymi literami, jak liczy go gra.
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

local onError                 -- niżej: zapis błędu do ViceHook.log, przerwanie zlecenia
-- Funkcja dla menu i skrótów: jej błąd trafia do onError, zamiast wyłączać mod.
local function safe(f)
  return function(...)
    local ok, err = pcall(f, ...)
    if not ok and onError then onError(err, vh.ticks()) end
  end
end

-- ---- wywołania natywne ----------------------------------------------------------------------------------------

local native = vh.native
local failedNatives = {}
-- Natywna funkcja, której błąd nie może wyłączyć moda: zwraca nil i zapisuje błąd raz.
local function try(name, ...)
  local ok, r = pcall(native, name, ...)
  if ok then return r end
  if not failedNatives[name] then
    failedNatives[name] = tostring(r)
    vh.log("ViceJobs: " .. name .. " nie zadziałała: " .. tostring(r))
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

-- Ułamek uszkodzeń (0..1) od stanu H0: najgorszy z trzech odczytów zdrowia pojazdu.
local function damageSince(h0, h)
  local d = 0
  for _, k in ipairs({"h", "b", "e"}) do
    if h0[k] > 0 then d = math.max(d, (h0[k] - h[k]) / h0[k]) end
  end
  return clamp(d, 0, 1)
end

-- ---- zapis ----------------------------------------------------------------------------------------------------

local stats = {earned = 0, amb = 0, taxi = 0, failed = 0, best = 0, driven = 0, paid = 0}
local history = {}           -- najnowsze pierwsze: "kind|pay|text"
local hospFix = {}           -- [indeks szpitala] = {x, y, z}: podjazd zapisany przez gracza
-- Wypłaty przez ViceJobsBank.asi (niżej). list: przelewy {id, amount, target, state = pending | done | failed, info}.
local Bank = {list = {}, seq = 0, alive = false, state = "missing", why = "", cash = -1, bank = -1, credit = false,
  nextPoll = 0, warnedAt = -1}
local roadCheck = {state = "unknown", yes = 0, no = 0}
local introSession = -1
local keep = {}              -- linie z nowszej wersji, przepisywane bez zmian

local BOOL_KEYS = {{"pad_horn", "padHorn"}, {"real_peds", "realPeds"}, {"gps", "gps"}, {"blips2", "blips"},
  {"learn", "learn"}}
local NUM_STATS = {{"earned", "earned"}, {"jobs_amb", "amb"}, {"jobs_taxi", "taxi"}, {"failed", "failed"},
  {"best", "best"}, {"driven", "driven"}, {"paid", "paid"}}
local OLD_KEYS = {taxi = true, taxi_any = true, blips = true}  -- z 0.1.0: taksówki oznaczane ręcznie, znacznik domyślnie
local function field(list, key) for _, kf in ipairs(list) do if kf[1] == key then return kf[2] end end return nil end

local function sortedKeys(t)
  local ks = {}
  for k in pairs(t) do ks[#ks + 1] = k end
  table.sort(ks)
  return ks
end

local function save()
  local out = {"# ViceJobs: zapis (README.md: \"Plik zapisu\"). Format " .. SAVE_FORMAT .. ".", "version=" .. SAVE_FORMAT}
  for _, kf in ipairs(NUM_STATS) do out[#out + 1] = kf[1] .. "=" .. round(stats[kf[2]]) end
  out[#out + 1] = "horn=" .. S.hornKey
  for _, kf in ipairs(BOOL_KEYS) do out[#out + 1] = kf[1] .. "=" .. (S[kf[2]] and 1 or 0) end
  out[#out + 1] = "nav=" .. S.nav
  out[#out + 1] = "stop=" .. S.stop
  out[#out + 1] = "pay_to=" .. S.payTo
  out[#out + 1] = "lang=" .. S.lang
  out[#out + 1] = string.format("road_check=%s %d %d", roadCheck.state, roadCheck.yes, roadCheck.no)
  out[#out + 1] = "intro=" .. introSession
  out[#out + 1] = "transfer_seq=" .. Bank.seq
  for _, t in ipairs(Bank.list) do
    out[#out + 1] = string.format("transfer=%s %d %s %s %s", t.id, t.amount, t.target, t.state, t.info or "-")
  end
  for _, i in ipairs(sortedKeys(hospFix)) do
    local p = hospFix[i]
    out[#out + 1] = string.format("hosp=%d %.1f %.1f %.1f", i, p.x, p.y, p.z)
  end
  for _, h in ipairs(history) do out[#out + 1] = "hist=" .. h end
  for _, l in ipairs(keep) do out[#out + 1] = l end
  vh.write_file(SAVE_FILE, table.concat(out, "\n") .. "\n")
end

-- Numer szpitala, którego któryś punkt leży najwyżej max metrów od (x, y).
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
    elseif k and OLD_KEYS[k] then  -- ustawienia z 0.1.0, których już nie ma
    elseif k == "hosp" then  -- podjazd przypisany do szpitala, który leży najwyżej 600 m dalej (numery z 0.1.0 były inne)
      local _, x, y, z = v:match("^(%d+) (%S+) (%S+) (%S+)$")
      x, y, z = tonumber(x), tonumber(y), tonumber(z)
      local i = x and y and z and hospitalNear(x, y, 600)
      if i then hospFix[i] = vec(x, y, z) end
    elseif k == "hist" then history[#history + 1] = v
    else keep[#keep + 1] = line end
  end
  -- Zapis z 0.1.0 (bez wypłat): to, co zarobiłeś na koncie ViceJobs, idzie raz do gry (init kolejkuje przelew).
  if not seen.paid and not seen.pay_to and stats.earned >= 1 then Bank.legacy = round(stats.earned) end
end

-- ---- miejsca na mapie i nauczone drogi ------------------------------------------------------------------------

local PLACES = {}             -- {x, y, name, area}
local ROADS = {}              -- {x, y, z, cx, cy, sp, fast}: punkt na jezdni, przy krawężniku (po prawej), prędkość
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
        PLACES[#PLACES + 1] = {x = x, y = y, name = name ~= "" and name or "miejsce", area = area or ""}
      end
    end
  end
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

local function nearestRoad(x, y, within)   -- najbliższa zapamiętana droga, ale nie autostrada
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

-- Cel z mapy (przybliżony środek budynku) przeniesiony na zapamiętaną drogę obok, jeśli jest w promieniu 60 m:
-- wtedy postać czeka przy krawężniku, a cel jest przy drodze.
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
  local out = {"# ViceJobs: punkty dróg zapamiętane podczas jazdy: x y z krawężnik_x krawężnik_y [prędkość m/s]"}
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

-- Najbliższy szpital i jego najbliższy punkt (wejście z danych gry albo podjazd zapisany przez gracza).
local function nearestHospital(p)
  local best, bd = nil, math.huge
  for i, h in ipairs(HOSPITALS) do
    local pts = {}
    for _, q in ipairs(h.points) do pts[#pts + 1] = {x = q.x, y = q.y, z = q.z, radius = HOSPITAL_RADIUS[h.approx and "approx" or "game"]} end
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

-- ---- sprawdzanie dróg (PATHFIND::IS_POINT_ON_ROAD) -----------------------------------------------------------

local function onRoad(p)
  local r = try("PATHFIND::IS_POINT_ON_ROAD", p, nil)
  return r == true
end

-- Uczy się, czy IS_POINT_ON_ROAD działa w tej grze: pytana tam, gdzie gracz właśnie jedzie po drodze.
local function calibrateRoadCheck(p)
  if roadCheck.state ~= "unknown" then return end
  if onRoad(p) then roadCheck.yes = roadCheck.yes + 1 else roadCheck.no = roadCheck.no + 1 end
  local total = roadCheck.yes + roadCheck.no
  if roadCheck.yes >= 5 and roadCheck.yes >= total * 0.25 then roadCheck.state = "works"
  elseif total >= 30 and roadCheck.yes == 0 then roadCheck.state = "broken" end
end

-- Najbliższy punkt jezdni wokół P (w promieniu do 45 m), albo nil.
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
  local near = roadNear(p.x, p.y, 45)   -- droga już zapamiętana: jej prędkość rośnie do najwyższej widzianej (autostrady)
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

-- ---- znacznik na mapie (jeden blip, przesuwany) ---------------------------------------------------------------
-- REMOVE_BLIP bierze wskaźnik, którego Lua nie poda: mod ma jeden blip na sesję gry, przesuwa go do celu i chowa
-- (skala 0), gdy nie ma zlecenia. Po "Reload Lua mods" bierze ten sam blip z blip.txt.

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
      vh.log("ViceJobs: gra nie utworzyła znacznika (BLIP_ADD_FOR_COORDS -> " .. tostring(id) .. ")")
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
-- Mod stawia waypoint w celu, a gra wyznacza do niego trasę, jak po zaznaczeniu punktu na mapie. Po zleceniu
-- waypoint jest zdejmowany, ale tylko jeśli to wciąż nasz (gracz mógł postawić własny).

local gps = {x = nil, y = nil, failed = false, testUntil = nil}

function gps.mine()  -- czy waypoint w grze to wciąż ten postawiony przez mod (gdy gra nie odpowiada: tak)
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
    vh.log("ViceJobs: waypoint nie zadziałał: " .. tostring(err))
    return false
  end
  gps.x, gps.y = t.x, t.y
  return true
end

function gps.clear()
  if gps.mine() then try("HUD::SET_WAYPOINT_OFF") end
  gps.x, gps.y = nil, nil
end

-- ---- komunikaty na ekranie, dźwięki i głos (ViceJobsBank.asi) ----------------------------------------------------
-- GTA VI nie ma natywnych funkcji do rysowania, a Lua nie poda wskaźnika do funkcji mowy, więc mod pisze polecenia do
-- fx.txt, a wtyczka rysuje napisy na środku ekranu (nakładka ViceHooka), gra dźwięki i każe pasażerowi mówić. Bez
-- wtyczki napisy idą jako zwykłe powiadomienia w rogu.

local FX = {seq = 0, lines = {}, shown = {}}

local function fxReady() return Bank.alive and Bank.fx end

local function fxSend(cmd)
  FX.seq = math.max(FX.seq + 1, math.floor(vh.ticks()) * 16)
  FX.lines[#FX.lines + 1] = FX.seq .. " " .. cmd
  while #FX.lines > 12 do table.remove(FX.lines, 1) end
  vh.write_file(FX_FILE, "# ViceJobs: polecenia dla ViceJobsBank.asi (numer polecenie)\n" .. table.concat(FX.lines, "\n") .. "\n")
end

-- Napis na środku ekranu: STYLE info | radio | done | fail | status, tytuł i do dwóch linii.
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

-- ---- postacie (pasażerowie, ranni) ----------------------------------------------------------------------------
-- Lua nie usunie postaci (DELETE_PED bierze wskaźnik), więc mod trzyma najwyżej POOL_MAX postaci i używa ich
-- ponownie: po kursie postać odchodzi, a przy kolejnym zleceniu (gdy jest daleko od gracza) staje w nowym miejscu.

local POOL_MAX = 5
local pool = {}               -- {ped, busy}
local leaving = {}            -- postacie wysiadające: {ped, veh, seat, t0, step, to}
local pedKeys = {}            -- modele przechodniów (init: z listy ViceMenu po nazwie)

local function poolEntry(ped)
  for _, e in ipairs(pool) do if e.ped == ped then return e end end
  return nil
end

local function releasePed(ped)
  local e = ped and poolEntry(ped)
  if e then e.busy = false end
end

-- Gra tworzy postać ukrytą (IS_ENTITY_VISIBLE: false): mod ją pokazuje, a w trakcie zlecenia pilnuje, żeby została widoczna.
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

-- Wolne postacie daleko od gracza (poza zasięgiem wzroku) usuwa wtyczka (DELETE_ENTITY bierze wskaźnik): każde
-- zlecenie dostaje nową postać losowego modelu. Bez wtyczki postać jest używana ponownie.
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
  for _, e in ipairs(pool) do   -- z wtyczką: ponownie tylko, gdy pula jest pełna (inaczej nowa postać, nowy model)
    if not e.busy and dist2(posOf(e.ped), playerPos) > 120 and (not fxReady() or #pool >= POOL_MAX) then
      native("TASK::CLEAR_PED_TASKS_IMMEDIATELY", e.ped, false, false)
      native("ENTITY::SET_ENTITY_COORDS", e.ped, at, false, false, false, false, -1.0)
      try("ENTITY::SET_ENTITY_HEADING", e.ped, heading or 0.0)
      try("ENTITY::SET_ENTITY_VISIBLE", e.ped, true)
      e.busy = true
      vh.log(string.format("ViceJobs: postać %s użyta ponownie w %.1f %.1f %.1f", tostring(e.ped), at.x, at.y, at.z))
      return e.ped
    end
  end
  if #pool >= POOL_MAX then vh.log("ViceJobs: pula postaci pełna i zajęta") return nil end
  local keys = shuffle({table.unpack(pedKeys)})
  if #keys > 1 and keys[1] == lastPedKey then keys[1], keys[2] = keys[2], keys[1] end   -- inny model niż poprzednio
  for i = 1, math.min(3, #keys) do
    local ped = vh.spawn_ped(keys[i], at, heading or 0.0)
    if ped then
      setupPed(ped)
      lastPedKey = keys[i]
      pool[#pool + 1] = {ped = ped, busy = true}
      vh.log(string.format("ViceJobs: postać %s (%s) w %.1f %.1f %.1f, widoczna: %s", tostring(ped),
        vh.model_name(keys[i]) or string.format("0x%X", keys[i]), at.x, at.y, at.z,
        tostring(try("ENTITY::IS_ENTITY_VISIBLE", ped))))
      return ped
    end
    vh.log(string.format("ViceJobs: gra nie utworzyła postaci 0x%X", keys[i]))
  end
  return nil
end

-- Miejsce, na którym POSTAĆ siedzi w V (najpierw HINT, potem 0..7), albo nil.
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

-- Wysiadanie: zwykłe (z animacją), po 7 s z flagą 16, po 10 s postać stawiana obok pojazdu. Potem idzie do TO (wejście
-- do szpitala, budynek) albo przed siebie.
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

-- ---- wybór celów ------------------------------------------------------------------------------------------------

local recent = {}
local function remember(p)
  table.insert(recent, 1, {x = p.x, y = p.y})
  recent[9] = nil
end
local function wasRecent(p)
  for _, r in ipairs(recent) do if dist2(r, p) < 150 then return true end end
  return false
end

-- Autostrada: punkt nauczony przy prędkości powyżej FAST_ROAD (m/s), albo miejsce, które ma taki punkt obok.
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

-- Punkty w pierścieniu [minD, maxD] od FROM: nauczone drogi i miejsca z mapy. noFast: bez autostrad.
local function ring(from, minD, maxD, noFast)
  local roads, places = {}, {}
  for _, r in ipairs(ROADS) do
    local d = dist2(r, from)
    if d >= minD and d <= maxD and not wasRecent(r) and not (noFast and r.fast) then
      roads[#roads + 1] = {x = r.x, y = r.y, z = r.z, cx = r.cx, cy = r.cy, road = true, d = d}
    end
  end
  for _, p in ipairs(PLACES) do
    local d = dist2(p, from)
    if d >= minD and d <= maxD and not wasRecent(p) and not (noFast and nearFastRoad(p.x, p.y, 60)) then
      places[#places + 1] = {x = p.x, y = p.y, name = p.name, area = p.area, road = false, d = d}
    end
  end
  return shuffle(roads), shuffle(places)
end

local function describe(t)
  if t.name then return t.name .. (t.area ~= "" and (", " .. t.area) or "") end
  local pl = nearestPlace(t, 600)
  if pl then return L"przy: " .. pl.name .. (pl.area ~= "" and (", " .. pl.area) or "") end
  return L"ulica w pobliżu"
end

-- Z dwóch list: droga z prawdopodobieństwem ROADSHARE (jeśli są), inaczej miejsce; ACCEPT(t) może odrzucić kandydata.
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
  for _, r in ipairs({{350, 2600}, {250, 3600}, {150, 5000}}) do
    local roads, places = ring(from, r[1], r[2], true)
    local scene = choose(roads, places, function(t)
      local _, hd = nearestHospital(t)
      return hd >= 400 and hd <= HOSPITAL_MAX_DISTANCE
    end)
    if scene then return scene end
  end
  return nil
end

-- Klient taksówki: 0,1-0,8 mili od taksówki, nigdy przy autostradzie.
local function chooseFare(from)
  for _, r in ipairs({{TAXI_PICKUP[1], TAXI_PICKUP[2] - 60}, {150, TAXI_PICKUP[2] - 60}}) do  -- 60 m zapasu na dojście do drogi
    local roads, places = ring(from, r[1], r[2], true)
    local t = choose(roads, places, nil, 0.5)
    if t then return t end
  end
  return nil
end

-- Cel kursu: 1-7 mil od miejsca odbioru (krótkie dużo częściej: połowa kursów do ~1,75 mili, 7 mil najrzadziej), zwykle budynek z mapy (podjazd pod
-- niego), nigdy przy autostradzie. Gdy mapa nie ma tak dalekiego celu, najbliższy dostępny.
local function chooseDestination(from)
  local r0 = math.random()
  local wantMiles = 1 + 6 * r0 * r0 * r0
  for _, r in ipairs({{TAXI_TRIP[1], TAXI_TRIP[2]}, {0.8 * MILE, 8.5 * MILE}}) do
    local roads, places = ring(from, r[1], r[2], true)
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

-- Miejsce przy drodze, ale nie na jezdni: od punktu przy krawężniku (albo od jezdni w stronę budynku) dalej od drogi,
-- póki IS_POINT_ON_ROAD mówi "droga". Z: wysokość gracza w pobliżu (świat jest wczytany).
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
  local p = vec(bx + dx * 1.5, by + dy * 1.5, z)   -- krawężnik + 1,5 m (gdy gra nie poda chodnika)
  if t.snapped then p = vec(bx + dx * 3, by + dy * 3, z) end
  if roadCheck.state == "works" then
    for _ = 1, 6 do
      if not onRoad(p) then break end
      p = vec(p.x + dx * 1.5, p.y + dy * 1.5, z)
    end
  end
  return p
end

-- Cel z mapy (nie droga): blisko celu mod szuka jezdni obok budynku (postać staje między jezdnią a budynkiem).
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

-- ---- zlecenia ---------------------------------------------------------------------------------------------------

local job = nil               -- bieżące zlecenie
local duty = nil              -- dyżur: {kind, veh, since, nextAt}; zlecenia przychodzą same, aż gracz go zakończy
local lastJobEnd = -100000
local test = nil              -- "Test pasażera" z diagnostyki
local policeIgnored = false

local function est(d) return d * 1.35 / 15 + 15 end   -- przybliżony czas jazdy (s): drogi kręte, ~54 km/h

local build                   -- buduje strony menu (niżej)

local function addHistory(kind, pay, text)
  table.insert(history, 1, string.format("%s|%d|%s", kind, round(pay), (text:gsub("|", "/"))))
  history[13] = nil
end

-- Taksówka: model z TAXI_MODELS i choć jedna część taksówki na aucie (szyld TAXI; kolor bez znaczenia). Zwraca też
-- liczbę części taksówki i to, czy lista części była pełna (odczytana z gry).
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
  if not ok or type(parts) ~= "table" then return true, 0, false end  -- nie da się odczytać części: sam model
  local n = 0
  for _, id in ipairs(parts) do if set[id] then n = n + 1 end end
  if n > 0 then return true, n, full end
  return not full and #parts == 0, 0, full  -- lista niepełna i pusta: ViceHook nie czyta części tej wersji gry
end

local function jobVehicleKind(v)
  local key = vh.model_key(v)
  if AMBULANCE_MODELS[key] then return "amb" end
  local name = vh.model_name(key)
  if name and name:lower():find("ambul") then return "amb" end
  if (taxiInfo(v)) then return "taxi" end
  return nil
end

local function kindName(k) return k == "amb" and L"Karetka" or L"Taxi" end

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

-- Koniec zlecenia. OK: wykonane (PAY: zapłata). Dyżur trwa dalej (chyba że ENDDUTY).
local function finish(ok, text, pay, now, endDuty)
  local j = job
  if not j then return end
  job = nil
  lastJobEnd = now
  blipHide()
  gps.clear()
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
  duty = nil   -- kolejne zlecenie dopiero po ponownym klaksonie
  if not endDuty then show("status", L"Zatrąb, aby przyjąć kolejne zlecenie", nil, nil, 7000) end
  save()
  if build then build() end
end

local function fail(text, now, endDuty)
  show("fail", L"ZLECENIE ANULOWANE", text, nil, 6000)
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
      show("status", L"Centrala: brak zgłoszeń w tej okolicy", string.format(L"najbliższy szpital (%s) jest %s stąd", h.name, distText(hd)), nil, 6000)
      return false
    end
    attachToRoad(scene)
    scene.d = dist2(scene, p)
    local hosp, hd = nearestHospital(scene)
    j.pickup, j.hospital, j.dest = scene, hosp, {x = hosp.x, y = hosp.y, z = hosp.z, name = hosp.name, area = hosp.area}
    j.dest.radius = hosp.radius
    j.call = pick(AMB_CALLS)
    j.estPickup, j.estDrop = est(scene.d), est(hd)
    j.straight = scene.d + hd
  else
    local fare = chooseFare(p)
    if not fare then show("status", L"Centrala: brak klientów w tej okolicy", L"Wróć do miasta.", nil, 5000) return false end
    attachToRoad(fare)
    fare.d = dist2(fare, p)
    j.pickup = fare
    j.call = pick(TAXI_CALLS)
    j.estPickup = est(fare.d)
  end
  remember(j.pickup)
  j.pickup.radius = 25
  j.deadline = now + math.max(120, j.estPickup * (kind == "amb" and 2.5 or 3.0)) * 1000
  job = j
  routeTo(j.pickup, p.z)
  sound("radio")
  show("radio", kind == "amb" and L"CENTRALA → KARETKA" or L"CENTRALA → TAXI", L(j.call) .. ".", L"Miejsce: " .. describe(j.pickup) ..
    " (" .. distText(j.pickup.d) .. ")", 9000)
  if build then build() end
  return true
end

-- Paliwo na dyżurze: wtyczka zostawia z tego, co spaliła gra, tylko FX.fuelFactor (5 razy mniejsze zużycie).
-- Polecenie co 2 s; bez niego wtyczka po 6 s wraca do zwykłego zużycia.
FX.fuelFactor = 0.2
function FX.fuel(now, v, isDriver)
  if not (duty and v and v == duty.veh and isDriver and fxReady()) or now < (FX.fuelAt or 0) then return end
  FX.fuelAt = now + 2000
  local a, b = tostring(v):match("(%x+):(%x+)")
  if a then fxSend(string.format("fuel %s %s %.2f", a, b, FX.fuelFactor)) end
end

-- Chodnik od gry: wtyczka pyta GET_SAFE_COORD_FOR_PED (tylko chodnik), gdy gracz jest ~280 m od klienta;
-- odpowiedź w safe.txt: "<id> 1 x y z" albo "<id> 0".
function FX.askPavement(j, v)
  if j.safeId or j.ped or j.virtual or not S.realPeds or not fxReady() then return end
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

-- Postać na miejscu odbioru, gdy gracz jest blisko (świat wczytany): staje na chodniku, a waypoint idzie na nią.
local function preparePassenger(j, v)
  if j.ped or j.virtual or j.pedTried then return end
  local paved = j.safeId and FX.pavement(j)
  if paved == nil and j.safeId and vh.ticks() - j.safeAt < 1500 then return end   -- czeka chwilę na wtyczkę
  j.pedTried = true
  local vp = posOf(v)
  snapTarget(j.pickup, vp.z)
  if not S.realPeds then j.virtual = true return end
  if not (j.pickup.road or j.pickup.snapped) then j.sideSpawn = true return end  -- nie wiadomo, gdzie chodnik: przy aucie
  local spot = paved or sidewalkSpot(j.pickup, (j.pickup.z or vp.z) + 0.3)
  vh.log(string.format("ViceJobs: miejsce klienta %.1f %.1f %.1f (%s)", spot.x, spot.y, spot.z,
    paved and "chodnik od gry" or "obok drogi"))
  j.pickSpot = {x = spot.x, y = spot.y, z = spot.z}
  routeTo(j.pickSpot, vp.z)
  local heading = math.atan(j.pickup.y - spot.y, j.pickup.x - spot.x) - math.pi / 2  -- twarzą do jezdni
  local ped = acquirePed(spot, heading, vp)
  if not ped then j.virtual = true return end
  j.ped = ped
  try("TASK::TASK_STAND_STILL", ped, 600000)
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
    if not dest then fail(L"Klient zmienił zdanie: brak drogi do celu.", now) return end
    j.dest = dest
    remember(dest)
    dest.radius = 30
    j.tripStraight = dist2(j.pickup, dest)
    j.estDrop = est(j.tripStraight)
    j.deadline = now + (j.estDrop * 2.5 + 90) * 1000
    show("info", L"Klient wsiadł", string.format(L"Kurs do: %s (%s)", describe(dest),
      (string.format(L"%.1f mili", j.tripStraight / MILE):gsub("(%d)%.(%d)", LANG.code == "en" and "%1.%2" or "%1,%2"))), nil, 5000)
    speak(j.seat, "greet")
    sound("start")
  else
    j.deadline = nil
    j.decayAfter = now + (j.estDrop * 1.6 + 30) * 1000
    show("info", L"Ranny na pokładzie", string.format(L"Jedź do: %s. Stan pacjenta: 100%%", j.dest.name), nil, 5000)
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
  if j.sideSpawn and not j.ped and not j.virtual then   -- postać wychodzi zza auta, gdy gracz stanął
    j.ped = acquirePed(offset(v, 3.0, -1.0, 0.0), 0.0, posOf(v))
    if not j.ped then j.virtual = true end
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
  if not j.enterAt then
    j.seat = freeSeat(v, j.kind == "amb" and {1, 2, 0} or {2, 1, 0})   -- karetka: z tyłu (tylne drzwi)
    if not j.seat then wanderOff(j.ped) j.ped, j.virtual = nil, true return end
    try("TASK::TASK_ENTER_VEHICLE", j.ped, v, 20000, j.seat, 1.0, 1)
    j.enterAt = now
    vh.log(string.format("ViceJobs: postać %s wsiada na miejsce %d", tostring(j.ped), j.seat))
  elseif not j.warped and now - j.enterAt > 22000 then
    vh.log("ViceJobs: postać nie wsiadła w 22 s: SET_PED_INTO_VEHICLE")
    try("PED::SET_PED_INTO_VEHICLE", j.ped, v, j.seat)
    j.warped = now
  elseif j.warped and now - j.warped > 3000 then
    vh.log("ViceJobs: postać nie usiadła w pojeździe; kurs bez niej")
    wanderOff(j.ped)
    j.ped, j.virtual = nil, true
    boarded(j, now)
  end
end

-- Zapłata za karetkę: 200 $ + szybkość (do 110) + dystans (do 90) + stan pacjenta (do 100); pacjent w 100 %: x2.
local function ambulancePay(j, now)
  if j.damage >= AMB_PAY.heavy then return 0, nil end
  local elapsed = math.max(1, (now - j.t0 - j.waitMs) / 1000)
  local expected = j.estPickup + j.estDrop + 20
  local speed = clamp((expected / elapsed - 0.6) / 0.8, 0, 1)
  local driven = math.min(j.driven, j.straight * 1.8)
  local dist = clamp(driven / AMB_PAY.distFull, 0, 1)
  local care = clamp(1 - j.damage / AMB_PAY.heavy, 0, 1) * clamp(j.condition / 100, 0, 1)
  local parts = {speed = round(speed * AMB_PAY.speed), dist = round(dist * AMB_PAY.dist), care = round(care * AMB_PAY.care)}
  local total = clamp(AMB_PAY.base + parts.speed + parts.dist + parts.care, 200, 500)
  parts.bonus = j.condition >= 99.5
  if parts.bonus then total = total * 2 end
  return total, parts
end

-- Taksówka: 10 $ + 22 $ za milę (prosto od odbioru do celu). Stłuczki w trakcie kursu obniżają zapłatę, najwyżej do
-- 30 % (nigdy do zera); napiwek do 30 % tylko za szybki kurs bez stłuczek.
local function taxiPay(j, now)
  local hit = math.max(0, j.damage - (j.loadDamage or 0))
  local miles = j.tripStraight / MILE
  local share = math.max(TAXI_PAY.floor, 1 - hit * TAXI_PAY.perDamage)
  local fare = (TAXI_PAY.flag + TAXI_PAY.perMile * miles) * share
  local elapsed = math.max(1, (now - j.loadAt) / 1000)
  local speed = clamp((j.estDrop / elapsed - 0.6) / 0.8, 0, 1)
  local tipShare = hit < 0.02 and 1 or (hit < 0.06 and 0.5 or 0)
  local tip = fare * TAXI_PAY.tip * speed * tipShare
  return math.max(1, round(fare + tip)), {fare = round(fare), tip = round(tip), share = share}
end

-- Na miejscu: pasażer wysiada (animacja) i idzie do szpitala albo budynku; potem zapłata.
local function arrive(j, now)
  j.phase = "dropoff"
  j.dropAt = now
  local to = j.kind == "amb" and vec(j.hospital.x, j.hospital.y, j.hospital.z or posOf(j.veh).z)
    or (j.dest.ox and vec(j.dest.ox, j.dest.oy, posOf(j.veh).z)) or nil
  if j.ped and not j.virtual and seatedIn(j.ped, j.veh, j.seat) then
    startLeaving(j.ped, j.veh, j.seat, now, to)
    j.left = true
  end
  gps.clear()
  blipHide()
end

local function complete(j, now)
  if j.kind == "amb" then
    local pay, parts = ambulancePay(j, now)
    if pay > 0 then
      show("done", L"ZLECENIE WYKONANE", "+" .. money(pay), parts.bonus and L"Premia x2: pacjent dowieziony w 100%" or
        string.format(L"Pacjent przekazany (stan %d%%)", round(j.condition)), 7000)
      sound("done")
      finish(true, L"Pacjent dowieziony: " .. j.dest.name, pay, now)
    else
      show("fail", L"PACJENT DOWIEZIONY", L"Brak zapłaty", string.format(L"karetka mocno uszkodzona (%d%%)", round(j.damage * 100)), 6000)
      sound("fail")
      finish(true, L"Dowieziony, karetka uszkodzona", 0, now)
    end
  else
    local pay, parts = taxiPay(j, now)
    local why = parts.share < 1 and string.format(L"stłuczki: zapłata %d%%", round(parts.share * 100))
      or (parts.tip > 0 and (L"napiwek " .. money(parts.tip)) or L"bez napiwku")
    show("done", L"KURS ZAKOŃCZONY", "+" .. money(pay), why, 7000)
    sound("done")
    finish(true, L"Kurs: " .. describe(j.dest), pay, now)
  end
end

-- Uderzenia: pacjent traci stan (komunikat przy zmianie), pasażer krzyczy albo klnie.
local function onHit(j, now, step)
  if j.phase ~= "to_drop" then return end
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
    show("status", L"Klient niezadowolony", string.format(L"zapłata za kurs: %d%%", round(share * 100)), nil, 3500)
  end
end

local function updateCondition(j, now)
  local hit = math.max(0, j.damage - j.loadDamage)
  local decay = j.decayAfter and now > j.decayAfter and (now - j.decayAfter) / 1000 * 0.5 or 0
  j.condition = clamp(100 - hit * 250 - decay, 0, 100)
  local shown = j.shownCondition
  local c = math.floor(j.condition + 0.5)
  if c < shown and (shown - c >= 3 or (now - (j.conditionAt or 0) > 1500 and c < shown)) then
    show("status", string.format(L"Stan pacjenta: %d%% → %d%%", shown, c), nil, nil, 3500)
    sound("status")
    j.shownCondition, j.conditionAt = c, now
  end
end

local function keepRoute(j, v, now)  -- gra zdejmuje waypoint po dojechaniu albo gracz go zdjął: przywróć, jeśli daleko
  if now < (j.gpsCheckAt or 0) then return end
  j.gpsCheckAt = now + 5000
  local t = currentTarget()
  if S.gps and t and (j.phase == "to_pickup" or j.phase == "to_drop") and try("HUD::IS_WAYPOINT_ACTIVE") == false
      and dist2(posOf(v), t) > 150 then
    gps.set(t, posOf(v).z)
  end
end

local function updateJob(now, p, v, isDriver)
  local j = job
  if j.ped and now >= (j.visibleAt or 0) then j.visibleAt = now + 1000 showPed(j.ped) end
  if not alive(p) then fail(L"Zginąłeś. Zlecenie przepadło.", now, true) return end
  if not exists(j.veh) or native("ENTITY::IS_ENTITY_DEAD", j.veh) then fail(L"Pojazd zniszczony.", now, true) return end
  if j.kind == "taxi" and wanted(p) then
    fail(L"Jesteś poszukiwany. Klient wysiadł i wezwał inną taksówkę.", now)
    return
  end
  if j.phase == "dropoff" then
    if not j.ped or j.virtual or leavingDone(j.ped) or now - j.dropAt > 12000 then complete(j, now) end
    return
  end
  local inJobCar = v ~= nil and v == j.veh and isDriver
  if not inJobCar then
    if not j.outAt then
      j.outAt = now
      show("status", L"Wróć za kierownicę w ciągu 45 s", L"inaczej zlecenie przepadnie", nil, 5000)
    elseif now - j.outAt > 45000 then
      fail(L"Opuściłeś pojazd.", now, true)
    end
    return
  end
  j.outAt = nil

  -- dystans i uszkodzenia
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

  if j.deadline and now > j.deadline then
    if j.phase == "to_drop" then
      fail(L"Klient zrezygnował: za długi kurs. Wysiadł bez płacenia.", now)
    else
      fail(j.kind == "amb" and L"Za późno: rannego zabrała inna karetka." or L"Za późno: klient wezwał inną taksówkę.", now)
    end
    return
  end

  if j.phase == "to_pickup" then
    local d = dist2(here, j.pickup)
    if d < 280 then FX.askPavement(j, v) end
    if d < 200 then preparePassenger(j, v) end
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
        fail(j.kind == "amb" and L"Pacjent wypadł z karetki!" or L"Klient wysiadł w trakcie kursu.", now)
        return
      end
    else
      j.outOfSeat = nil
    end
    if j.kind == "amb" then
      updateCondition(j, now)
      if j.condition <= 0 then fail(L"Pacjent zmarł w transporcie.", now) return end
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

-- ---- dyżur, klakson i centrala ------------------------------------------------------------------------------------
-- Klakson w karetce albo taksówce włącza dyżur: zgłoszenia przychodzą same. Przytrzymanie klaksonu przez 3 s kończy
-- zlecenie i dyżur.

local hold = {used = -1, padDown = false, padSince = 0, pending = false, last = -100000, hintShown = false}  -- klakson

local function horn(source)
  local now = vh.ticks()
  if now - hold.last < 700 then return end   -- klawisz i pad naraz (VODKA: N to L3)
  hold.last = now
  hold.pending = source
end

local function endDuty(now, why)
  if job then
    fail(why or L"Anulowałeś zlecenie.", now, true)
  elseif duty then
    duty = nil
    show("info", L"ZLECENIA WYŁĄCZONE", why or L"Zakończyłeś dyżur.", nil, 4000)
    sound("fail")
    if build then build() end
  end
end

local function startDuty(kind, v, now)
  duty = {kind = kind, veh = v, since = now}
  nextCallIn(now, true)
  show("info", kind == "amb" and L"ZLECENIA KARETKI WŁĄCZONE" or L"ZLECENIA TAXI WŁĄCZONE", L"Czekaj na zgłoszenie z centrali.",
    L"Przytrzymaj klakson 3 s, aby zakończyć.", 6000)
  sound("start")
  if build then build() end
end

-- Za kierownicą taksówki z listem gończym: napis stoi na ekranie przez cały czas (wtyczka przedłuża ten sam
-- baner bez ponownego wjazdu). Bez wtyczki: powiadomienie co 10 s.
local function updateWantedNotice(now, p, v, isDriver)
  local on = v ~= nil and isDriver and not (job and job.kind == "amb") and wanted(p)
  if on and hold.kindVeh ~= v then hold.kindVeh, hold.kindVal = v, jobVehicleKind(v) end
  on = on and hold.kindVal == "taxi"
  if not on then hold.wantedAt = nil return end
  if hold.wantedAt and now < hold.wantedAt then return end
  hold.wantedAt = now + (fxReady() and 1000 or 10000)
  show("status", L"ZLECENIA NIE DZIAŁAJĄ", L"gdy jesteś poszukiwany przez policję", nil, fxReady() and 2500 or 5000)
end

local function handleHorn(now, p, v, isDriver)
  local source = hold.pending
  hold.pending = false
  if job or duty then return end   -- dyżur trwa: krótki klakson nic nie robi (koniec: przytrzymanie 3 s)
  if not v or not isDriver then
    if source == "menu" then say(L"[ViceJobs] Wsiądź do karetki lub taksówki jako kierowca.") end
    return
  end
  if now - lastJobEnd < 2000 then return end
  local kind = jobVehicleKind(v)
  if not kind then
    if source == "menu" or not hold.hintShown then
      hold.hintShown = true
      if taxiPartSet[vh.model_key(v)] then
        say(L"[ViceJobs] To cywilna wersja auta. Kursy tylko w taksówce z szyldem TAXI na dachu (Stanier G2, Minivan).")
      else
        say(L"[ViceJobs] Zlecenia: karetka albo taksówka z szyldem TAXI na dachu (Stanier G2, Minivan).")
      end
    end
    return
  end
  if wanted(p) then
    if kind ~= "taxi" then show("fail", L"Centrala: brak zleceń", L"Jesteś poszukiwany przez policję.", nil, 5000) end
    sound("fail")
    return
  end
  if native("ENTITY::IS_ENTITY_DEAD", v) then return end
  startDuty(kind, v, now)
end

-- Przytrzymany klakson: z input.txt wtyczki (klawisz i L3), a bez niej z PAD::IS_CONTROL_PRESSED.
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
    show("fail", L"ZLECENIA WYŁĄCZONE", L"Pojazd zniszczony.", nil, 5000)
    if build then build() end
    return
  end
  if v ~= d.veh or not isDriver then
    if not d.outAt then d.outAt = now
    elseif now - d.outAt > 45000 then endDuty(now, L"Opuściłeś pojazd.") end
    return
  end
  d.outAt = nil
  if job then return end
  if wanted(p) then
    if not d.wantedShown and d.kind ~= "taxi" then
      d.wantedShown = true
      show("status", L"Centrala wstrzymuje zgłoszenia", L"jesteś poszukiwany", nil, 4000)
    end
    d.nextAt = math.max(d.nextAt, now + 5000)
    return
  end
  d.wantedShown = nil
  if now >= d.nextAt then
    if not startJob(d.kind, v, now) then d.nextAt = now + 25000 end
  end
end

-- Karetka w trakcie zlecenia jedzie "na sygnale": policja ją ignoruje (jak "Police ignore you" w ViceMenu).
local function updatePolice(p)
  local on = job ~= nil and job.kind == "amb"
  if on then
    try("PLAYER::SET_POLICE_IGNORE_PLAYER", p, true)
    if wanted(p) then try("PLAYER::CLEAR_PLAYER_WANTED_LEVEL", p) end
    policeIgnored = true
  elseif policeIgnored then
    try("PLAYER::SET_POLICE_IGNORE_PLAYER", p, false)
    policeIgnored = false
  end
end

local function cancelJob(now)
  if not job and not duty then say(L"[ViceJobs] Nie masz zlecenia ani dyżuru.") return end
  endDuty(now or vh.ticks(), L"Anulowałeś zlecenie.")
end

-- ---- test pasażera (diagnostyka) --------------------------------------------------------------------------------

local Test = {}
function Test.update(now)
  local t = test
  if not t then return end
  if not alive(t.ped) or not exists(t.veh) then test = nil return end
  if not t.seated and seatedIn(t.ped, t.veh, t.seat) then
    t.seated = now
    say(string.format(L"[Test] Postać usiadła na miejscu %d po %.1f s (TASK_ENTER_VEHICLE działa).", t.seat, (now - t.t0) / 1000))
  end
  if not t.seated and not t.warped and now - t.t0 > 22000 then
    try("PED::SET_PED_INTO_VEHICLE", t.ped, t.veh, t.seat)
    t.warped = now
    say(L"[Test] Postać nie wsiadła sama w 22 s: przenoszę ją do środka (SET_PED_INTO_VEHICLE).")
  end
  if (t.seated and now - t.seated > 6000) or (t.warped and now - t.warped > 6000) then
    if seatedIn(t.ped, t.veh, t.seat) then startLeaving(t.ped, t.veh, t.seat, now, nil) say(L"[Test] Postać wysiada.")
    else wanderOff(t.ped) say(L"[Test] Postać nie siedzi w pojeździe: odchodzi.") end
    test = nil
  end
end

function Test.start()
  local p = me()
  local v = p and vehicleOf(p)
  if not v then say(L"[Test] Wsiądź do pojazdu jako kierowca.") return end
  if job or test then say(L"[Test] Najpierw zakończ zlecenie.") return end
  local ped = acquirePed(offset(v, 3.0, -1.0, 0.0), 0.0, posOf(v))
  if not ped then say(L"[Test] Gra nie utworzyła postaci (szczegóły w ViceHook.log).") return end
  local seat = freeSeat(v, {2, 1, 0})
  if not seat then wanderOff(ped) say(L"[Test] Brak wolnego miejsca (IS_VEHICLE_SEAT_FREE).") return end
  try("TASK::TASK_ENTER_VEHICLE", ped, v, 20000, seat, 1.0, 1)
  test = {ped = ped, veh = v, seat = seat, t0 = vh.ticks()}
  say(string.format(L"[Test] Postać %s obok pojazdu wsiada na miejsce %d. Stój w miejscu.", tostring(ped), seat))
end

-- ---- wypłaty: przelewy do gry przez ViceJobsBank.asi ------------------------------------------------------------
-- Lua nie sięga pieniędzy w grze, więc zapłatę wpisuje do bank_requests.txt, a wtyczka ViceJobsBank.asi (C++, obok
-- ViceMenu.asi) wpłaca ją na BuckMe albo do gotówki kodem samej gry i odpisuje w bank_results.txt. Każdy przelew ma
-- własny numer, a wtyczka prowadzi dziennik: żaden przelew nie wyjdzie dwa razy. Bez wtyczki zarobki czekają.

do
  local REASONS = {
    unsupported = L"wtyczka działa tylko z GTA VI 1.0.2.1",
    faulted = L"błąd w kodzie gry, wypłaty wyłączone do restartu gry",
    ["no-cash-item"] = L"brak konta, na które można wpłacić",
    ["at-limit"] = L"portfel jest pełny",
    invalid = L"gra nie przyjęła tej kwoty",
    refused = L"gra odrzuciła wypłatę",
    ["no-own-wallet"] = L"ta postać nie ma własnego portfela",
  }
  function Bank.targetName(t) return t == "cash" and L"gotówka" or "BuckMe" end

  local function newId()
    Bank.seq = Bank.seq + 1
    return string.format("v%d-%x", Bank.seq, (math.floor(vh.session()) ~ math.floor(vh.ticks())) & 0xFFFFFFF)
  end

  local function writeRequests()
    local out = {"# ViceJobs: przelewy czekające na wtyczkę ViceJobsBank.asi (numer kwota cel)"}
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

  local function trim()  -- w zapisie: czekające, nieudane i 10 ostatnich zaksięgowanych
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
    say(n > 0 and string.format(L"[Bank] Ponawiam %d przelew(y).", n) or L"[Bank] Nie ma nieudanych przelewów.")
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
          local to = where:find("^cash%+bank") and L"gotówka i BuckMe" or (where:find("^bank") and "BuckMe" or L"gotówka")
          say(string.format(L"[Bank] %s: przelew %s zaksięgowany (saldo %s).", to, money(t.amount), money(tonumber(after))))
          if where == "bank-cash-full" then say(L"[Bank] Gotówka przekroczyłaby $20 000 (limit gry), więc wpłata poszła na BuckMe.")
          elseif where == "bank-cash-failed" then say(L"[Bank] Gra nie przyjęła gotówki, więc wpłata poszła na BuckMe.")
          elseif where == "cash+bank" then say(L"[Bank] Portfel doszedł do $20 000 (limit gry): reszta poszła na BuckMe.")
          elseif where == "cash-partial" then say(L"[Bank] Portfel doszedł do $20 000 (limit gry), a BuckMe nie przyjęło reszty.") end
        else
          local reason = r:match("^fail (%S+)$") or "error"
          t.state, t.info = "failed", reason
          say(string.format(L"[Bank] Przelew %s nie wyszedł: %s. Ponowisz go w menu (Diagnostyka).", money(t.amount),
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
          say(string.format(L"[Bank] Wtyczka ViceJobsBank.asi nie działa: %s czeka na przelew. Zainstaluj ją instalatorem ViceJobs.", money(sum)))
        end
      end
    end
    if (changed or statusChanged) and build then build() end
  end

  function Bank.line()
    local pending, sum, failed = Bank.pending()
    local tail = (pending > 0 and (L" | czeka " .. money(sum)) or "") .. (failed > 0 and (L" | nieudane: " .. failed) or "")
    if not Bank.alive then return string.format(L"Wypłaty na %s: wtyczka ViceJobsBank nie działa", Bank.targetName(S.payTo)) .. tail end
    if Bank.state == "waiting" then return string.format(L"Wypłaty na %s: wtyczka czeka, aż postać będzie w grze", Bank.targetName(S.payTo)) .. tail end
    if Bank.state ~= "ready" then return L"Wypłaty: wtyczka nieaktywna (" .. (Bank.why ~= "" and Bank.why or Bank.state) .. ")" .. tail end
    return string.format(L"Wypłaty na %s | BuckMe %s, gotówka %s%s", Bank.targetName(S.payTo),
      Bank.bank >= 0 and money(Bank.bank) or "?", Bank.cash >= 0 and money(Bank.cash) or "?", tail)
  end

  function Bank.report()
    Bank.readStatus(vh.ticks())
    local pending, sum, failed = Bank.pending()
    if not Bank.alive then
      say(L"[Bank] Wtyczka ViceJobsBank.asi nie działa (brak świeżego bank_status.txt). Powinna leżeć w folderze mods obok ViceMenu.asi.")
    else
      say(string.format(L"[Bank] Wtyczka %s: %s%s | BuckMe %s, gotówka %s, wypłata gotówki: %s", tostring(Bank.version),
        Bank.state, Bank.why ~= "" and (" (" .. Bank.why .. ")") or "", Bank.bank >= 0 and money(Bank.bank) or "?",
        Bank.cash >= 0 and money(Bank.cash) or "?", Bank.credit and "tak" or "nie"))
    end
    say(string.format(L"[Bank] Czeka %d (%s), nieudane %d, przelano razem %s.", pending, money(sum), failed, money(stats.paid)))
  end
end

-- ---- menu -------------------------------------------------------------------------------------------------------

local UI = {}            -- strony menu i diagnostyka

-- Strona menu, której funkcje (akcje, przełączniki, wybory) przechodzą przez safe().
local function guard(page)
  local g = {page = page}
  function g:action(label, f) page:action(label, safe(f)) end
  function g:toggle(label, on, f) page:toggle(label, on, f and safe(f)) end
  function g:choice(label, opts, i, f) page:choice(label, opts, i, f and safe(f)) end
  function g:link(label, other) page:link(label, other.page or other) end
  function g:info(t) page:info(t) end
  function g:clear() page:clear() end
  function g:title(t) if page.title then page:title(t) end end
  return g
end

local function setHornKey(key)
  local old = S.hornKey
  if old ~= key then pcall(vh.hotkey, old, nil) end
  local ok = pcall(vh.hotkey, key, safe(function() horn("key") end))
  if not ok then
    vh.notify(string.format(L"ViceJobs: klawisz %s nie działa w ViceMenu; zostaje N", key))
    key = "N"
    vh.hotkey(key, safe(function() horn("key") end))
  end
  S.hornKey = key
end

local function indexOf(t, v) for i, x in ipairs(t) do if x == v then return i end end return 1 end

local function statusLines()
  if not job and duty then return string.format(L"Status: dyżur (%s), czekasz na zgłoszenie", kindName(duty.kind)) end
  if not job then return string.format(L"Status: wolny. Zatrąb (%s) w karetce lub taksówce.", S.hornKey) end
  local phase = ({dispatch = L"łączenie z centralą", to_pickup = job.kind == "amb" and L"jazda do rannego" or L"jazda po klienta",
    boarding = "wsiadanie", to_drop = job.kind == "amb" and L"jazda do szpitala" or L"kurs do celu",
    dropoff = L"pasażer wysiada"})[job.phase] or job.phase
  return L"Status: " .. kindName(job.kind) .. ", " .. phase
end

function UI.fixHospital()
  local p = me()
  if not p then return end
  local here = posOf(vehicleOf(p) or p)
  local h, d = nearestHospital(here)
  if d > 600 then say(string.format(L"[ViceJobs] Żaden szpital nie jest bliżej niż 600 m (najbliższy: %s).", h.name)) return end
  hospFix[h.index] = vec(here.x, here.y, here.z)
  save()
  say(string.format(L"[ViceJobs] Zapisano podjazd: %s (promień 15 m).", h.name))
end

function UI.vehicleReport()
  local p = me()
  local v = p and vehicleOf(p)
  if not v then say(L"[Diagnostyka] Nie jesteś w pojeździe.") return end
  local key = vh.model_key(v)
  local h = healthOf(v)
  local maxH = try("ENTITY::GET_ENTITY_MAX_HEALTH", v, false) or 0
  local isDriver = driverOf(v) == p
  local isTaxi, taxiParts, full = taxiInfo(v)
  say(string.format(L"[Diagnostyka] Model %s (0x%X), rodzaj: %s, kierowca: %s", vh.model_name(key) or "?", key,
    jobVehicleKind(v) or "brak", isDriver and "tak" or "nie"))
  if taxiPartSet[key] then
    say(string.format(L"[Diagnostyka] Taksówka: %s (części TAXI: %d, lista części %s)", isTaxi and "tak" or L"nie (wersja cywilna)",
      taxiParts, full and L"pełna" or L"niepełna"))
  end
  say(string.format(L"[Diagnostyka] Zdrowie %d/%d, karoseria %.0f, silnik %.0f, prędkość %.1f m/s", h.h, maxH, h.b, h.e, speedOf(v)))
end

function UI.roadReport()
  local p = me()
  if not p then return end
  local here = posOf(vehicleOf(p) or p)
  say(string.format(L"[Diagnostyka] Droga tutaj: %s | test dróg: %s (%d tak / %d nie) | punktów dróg: %d",
    onRoad(here) and "tak" or "nie", roadCheck.state, roadCheck.yes, roadCheck.no, #ROADS))
end

function UI.blipTest()
  local p = me()
  if not p then return end
  if job then say(L"[Diagnostyka] Test znacznika działa tylko bez zlecenia.") return end
  local at = offset(vehicleOf(p) or p, 0.0, 30.0, 0.0)
  local old = S.blips
  S.blips = true
  local ok = blipShow(at, ICON.goal)
  S.blips = old
  if ok then
    UI.testBlipUntil = vh.ticks() + 30000
    say(string.format(L"[Diagnostyka] Znacznik 30 m przed tobą (id %s). Zniknie za 30 s.", tostring(blip.id)))
  else
    say(L"[Diagnostyka] Gra nie utworzyła znacznika (BLIP_ADD_FOR_COORDS). Szczegóły w ViceHook.log.")
  end
end

function gps.test()
  local p = me()
  if not p then return end
  if job then say(L"[Diagnostyka] Test trasy działa tylko bez zlecenia.") return end
  local at = offset(vehicleOf(p) or p, 0.0, 300.0, 0.0)
  local old = S.gps
  S.gps, gps.failed = true, false
  local ok = gps.set(at, at.z)
  S.gps = old
  if ok then
    gps.testUntil = vh.ticks() + 30000
    say(L"[Diagnostyka] Waypoint 300 m przed tobą: gra powinna pokazać trasę GPS. Zniknie za 30 s.")
  else
    say(L"[Diagnostyka] Waypoint nie zadziałał (szczegóły w ViceHook.log).")
  end
end

function UI.logReport()
  vh.log(string.format("ViceJobs %s raport: ViceHook %s, miejsc %d, dróg %d, test dróg %s %d/%d, blip %s, pula postaci %d",
    VERSION, tostring(vh.version()), #PLACES, #ROADS, roadCheck.state, roadCheck.yes, roadCheck.no, tostring(blip.id), #pool))
  for name, err in pairs(failedNatives) do vh.log("ViceJobs: nie działa " .. name .. ": " .. err) end
  local pending, sum, failed = Bank.pending()
  vh.log(string.format("ViceJobs: bank %s (%s, %s), czeka %d/%d, nieudane %d, GPS %s", tostring(Bank.alive), Bank.state,
    Bank.why, pending, sum, failed, gps.failed and L"nie działa" or "ok"))
  say(L"[Diagnostyka] Raport zapisany w ViceHook.log.")
end

build = function()
  UI.set:title(L"ViceJobs: ustawienia")
  UI.hist:title(L"ViceJobs: ostatnie zlecenia")
  UI.diag:title(L"ViceJobs: diagnostyka")
  UI.main:clear()
  UI.main:info(statusLines())
  UI.main:info(string.format(L"Zarobiono: %s | karetka %d, taxi %d, nieudane %d", money(stats.earned), stats.amb,
    stats.taxi, stats.failed))
  UI.main:info(Bank.line())
  UI.main:action(L"Włącz zlecenia (jak klakson)", function() horn("menu") end)
  UI.main:action(L"Zakończ zlecenia (jak klakson przez 3 s)", function() cancelJob() end)
  UI.main:link(L"Ustawienia", UI.set)
  UI.main:link(L"Ostatnie zlecenia", UI.hist)
  UI.main:link(L"Diagnostyka", UI.diag)
  UI.main:info(string.format(L"Klakson: %s włącza zlecenia, przytrzymany 3 s je kończy", S.hornKey .. (S.padHorn and " / L3" or "")))

  UI.set:clear()
  local langNames = {L"Automatycznie (jak VODKA)"}
  for _, n in ipairs(LANG.names) do langNames[#langNames + 1] = n end
  local li = 1
  for i, c in ipairs(LANG.codes) do if c == S.lang then li = i + 1 end end
  UI.set:choice("Język / Language", langNames, li, function(i)
    S.lang = i == 1 and "auto" or LANG.codes[i - 1]
    LANG.pick(S.lang)
    save() build()
  end)
  UI.set:choice(L"Klawisz klaksonu", HORN_KEYS, indexOf(HORN_KEYS, S.hornKey), function(i)
    setHornKey(HORN_KEYS[i]) save() build()
  end)
  UI.set:toggle(L"Klakson z pada (L3, eksperymentalne)", S.padHorn, function(on) S.padHorn = on save() build() end)
  UI.set:choice(L"Wypłata na", {L(PAY_CHOICES[1]), L(PAY_CHOICES[2])}, indexOf(PAY_TARGETS, S.payTo), function(i)
    S.payTo = PAY_TARGETS[i] save() build()
  end)
  UI.set:toggle(L"Trasa GPS do celu (waypoint)", S.gps, function(on)
    S.gps = on
    if not on then gps.clear() elseif job then local t = currentTarget() if t then gps.set(t, posOf(job.veh).z) end end
    save()
  end)
  UI.set:toggle(L"Pasażerowie jako postacie", S.realPeds, function(on) S.realPeds = on save() end)
  UI.set:toggle(L"Dodatkowy różowy znacznik celu", S.blips, function(on)
    S.blips = on
    if not on then blipHide() elseif job then local t = currentTarget() if t then blipShow(t, targetIcon()) end end
    save()
  end)
  UI.set:choice(L"Promień zatrzymania przy pasażerze", STOP_CHOICES, indexOf(STOP_METERS, S.stop), function(i)
    S.stop = STOP_METERS[i] save()
  end)
  UI.set:toggle(L"Zapamiętuj drogi podczas jazdy", S.learn, function(on) S.learn = on save() end)
  UI.set:action(L"Zapisz tu podjazd najbliższego szpitala", UI.fixHospital)
  local own = 0
  for _ in pairs(hospFix) do own = own + 1 end
  UI.set:info(L"Szpitale: St. Vitus (Vice Beach), Vice City Hospital, Capri | własne podjazdy: " .. own)
  UI.set:info(L"Taksówki: Stanier G2 / Minivan / Vivanite z szyldem TAXI na dachu (kolor bez znaczenia).")

  UI.hist:clear()
  UI.hist:info(string.format(L"Zarobiono: %s | przelano do gry: %s | najlepsze: %s | przejechano: %s", money(stats.earned),
    money(stats.paid), money(stats.best), distText(stats.driven)))
  if #history == 0 then UI.hist:info(L"Brak zleceń.") end
  for _, h in ipairs(history) do
    local kind, pay, text = h:match("^(%a+)|(%-?%d+)|(.*)$")
    if kind then UI.hist:info(string.format("%s %s: %s", kindName(kind), money(tonumber(pay)), text)) end
  end

  UI.diag:clear()
  UI.diag:info(string.format(L"ViceJobs %s, ViceHook %s", VERSION, tostring(vh.version())))
  UI.diag:info(string.format(L"Miejsca: %d | punkty dróg: %d | test dróg: %s", #PLACES, #ROADS, roadCheck.state))
  UI.diag:action(L"Pojazd: model i stan", UI.vehicleReport)
  UI.diag:action(L"Czy tu jest droga?", UI.roadReport)
  UI.diag:info(Bank.line())
  UI.diag:action(L"Stan wtyczki bankowej", Bank.report)
  UI.diag:action(L"Przelew testowy $1", function()
    Bank.queue(1, S.payTo)
    say(string.format(L"[Bank] Przelew testowy $1 na %s wysłany do wtyczki.", Bank.targetName(S.payTo)))
    build()
  end)
  UI.diag:action(L"Ponów nieudane przelewy", Bank.retry)
  UI.diag:action(L"Test trasy GPS (30 s)", gps.test)
  UI.diag:action(L"Test znacznika (30 s)", UI.blipTest)
  UI.diag:action(L"Test pasażera (wsiada i wysiada)", Test.start)
  UI.diag:action(L"Test napisu i dźwięku", function()
    if not fxReady() then
      say(string.format(L"[Diagnostyka] Działa stara wtyczka ViceJobsBank (%s): uruchom grę ponownie, żeby wczytać nową.", tostring(Bank.version)))
    end
    show("done", L"ZLECENIE WYKONANE", "+" .. money(480), L"Test napisu na środku ekranu", 6000)
    sound("done")
  end)
  UI.diag:action(L"Test głosu pasażera", function()
    local p = me()
    local v = p and vehicleOf(p)
    if not v then say(L"[Diagnostyka] Wsiądź do pojazdu z pasażerem.") return end
    for s = 0, 3 do
      local q = native("VEHICLE::GET_PED_IN_VEHICLE_SEAT", v, s)
      if q and q ~= p then speak(s, "scared") say(string.format(L"[Diagnostyka] Pasażer na miejscu %s powinien coś powiedzieć.", s)) return end
    end
    say(L"[Diagnostyka] Brak pasażera w pojeździe.")
  end)
  UI.diag:action(L"Zapisz raport do ViceHook.log", UI.logReport)
  UI.diag:action(L"Wyczyść zapamiętane drogi", function()
    ROADS, roadGrid = {}, {}
    saveRoads()
    say(L"[Diagnostyka] Zapamiętane drogi wyczyszczone.")
    build()
  end)
end

-- ---- pętla ------------------------------------------------------------------------------------------------------

local loop = {nextTick = 0, padOk = true, errors = 0, errorAt = 0, paused = false}

local function frame(now)
  if S.padHorn and loop.padOk then
    local ok, r = pcall(native, "PAD::IS_CONTROL_JUST_PRESSED", 0, HORN_CONTROL)
    if not ok then loop.padOk = false vh.log("ViceJobs: klakson z pada wyłączony: " .. tostring(r))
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
  if hold.pending then handleHorn(now, p, v, isDriver) end
  if duty or job then
    local held, since = hornHeld(now)
    if held >= HOLD_CANCEL_MS and since and since ~= hold.used then
      hold.used = since
      if duty and duty.since < since then endDuty(now, job and L"Anulowałeś zlecenie." or L"Zakończyłeś dyżur.") end
    end
  end
  if job then updateJob(now, p, v, isDriver) end
  if duty and not job then updateDuty(now, p, v, isDriver) end
  updatePolice(p)
  updateWantedNotice(now, p, v, isDriver)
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
  vh.log("ViceJobs: błąd: " .. tostring(err))
  if now - loop.errorAt > 30000 then
    loop.errorAt = now
    vh.notify(L"ViceJobs: błąd (szczegóły w ViceHook.log): " .. tostring(err):sub(1, 90))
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
    vh.notify(L"ViceJobs: za dużo błędów, mod wstrzymany. Wyślij ViceHook.log autorowi; Reload Lua mods uruchomi go znowu.")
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
  loadRoads()
  blipRestore()
  if Bank.legacy then
    Bank.queue(Bank.legacy)
    say(string.format(L"[Bank] Zarobki z ViceJobs 0.1.0 (%s) idą na %s.", money(Bank.legacy), Bank.targetName(S.payTo)))
    Bank.legacy = nil
  end
  UI.main = guard(vh.page("ViceJobs"))
  UI.set = guard(vh.page(L"ViceJobs: ustawienia"))
  UI.hist = guard(vh.page(L"ViceJobs: ostatnie zlecenia"))
  UI.diag = guard(vh.page(L"ViceJobs: diagnostyka"))
  setHornKey(S.hornKey)
  for _, name in ipairs(PED_NAMES) do
    local ok, key, kind = pcall(vh.find_model, name)
    if ok and key and (kind == nil or kind == "ped") then pedKeys[#pedKeys + 1] = key end
  end
  if #pedKeys < 4 then for _, k in ipairs(PED_MODELS) do pedKeys[#pedKeys + 1] = k end end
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
    say(string.format(L"ViceJobs %s: w karetce lub taksówce zatrąb (%s), aby włączyć zlecenia.", VERSION, S.hornKey))
  end
end

init()

-- Dla testów offline (tools/test.lua): wewnętrzne funkcje, bez wpływu na grę.
VICEJOBS = {joaat = joaat, money = money, distText = distText, 
  ambulancePay = ambulancePay, taxiPay = taxiPay, job = function() return job end, places = PLACES, roads = ROADS,
  hospitals = HOSPITALS, pool = pool, settings = S, stats = stats, roadCheck = roadCheck, bank = Bank, gps = gps,
  taxiInfo = taxiInfo, nearestHospital = nearestHospital, duty = function() return duty end, fx = FX, pedKeys = pedKeys}
