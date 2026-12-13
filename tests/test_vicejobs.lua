-- Testy ViceJobs offline (bez gry):  lua tools/test.lua
-- Świat z tools/fake-game.lua rozszerzony o to, czego używa mod: kierowca i siedzenia, prędkość, zdrowie pojazdu,
-- poziom poszukiwania, blipy, waypoint gracza (trasa GPS), wsiadanie i wysiadanie postaci (z opóźnieniem, jak w grze),
-- a także wtyczka ViceJobsBank.asi (plugin(): odpowiada na pliki bank_*.txt jak prawdziwa).

local AMB = 0x3B0670BEA7102573
local SEDAN = 0x1111222233334444
local STANIER = 0xBF0A70C52349C98F            -- stanierg2: taksówka, gdy ma części TAXI
local MINIVAN = 0xAFB9906D03F76A66
local TAXI_PARTS = {0x2E381AF0, 0x2B262ED7}   -- "Sign Taxi Cv 3", "Adboard Taxi C 2" (z części stanierg2)
local MINIVAN_TAXI_PARTS = {0x94CA8E37}       -- "Sign Taxi Cv 2" (minivan)
local CIVIL_PARTS = {0x0A0B0C0D}
local PEDS = {0x6F4A92E77592F563, 0x359C45C3DC9C9E9C, 0x1DAA0FB76A94FC2C, 0x2BCA866CE8670F3E, 0xCDE2077F65E4A194,
  0x34AC974D6DDD663E, 0x96826311FB061B98, 0x9824348C99DA94E6, 0x09F52475B7518AE5, 0xB18C7DFA250214B5}

local function readFile(path)
  local f = assert(io.open(path, "rb"))
  local s = f:read("a")
  f:close()
  return s
end

local W  -- stan symulowanego świata

local function d2(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end

local function setup(opts)
  opts = opts or {}
  W = {seats = {}, speed = {}, health = {}, body = {}, dead = {}, wanted = 0, blips = {}, nextBlip = 100,
    pending = {}, onRoad = opts.onRoad or false, pad = false, enterDelay = opts.enterDelay or 2000, enters = 0,
    noEnter = opts.noEnter, waypoint = nil, waypointsSet = 0, money = {cash = 120, bank = 5000}}
  fake.files["places.txt"] = readFile("mod/places.txt")
  if not opts.noRoads then
    -- siatka dróg co 150 m wokół (-1300, 300): jak po kilku minutach jazdy po mieście; krawężnik 4,5 m na południe
    local lines = {}
    for i = -30, 30 do
      for k = -30, 30 do
        local x, y = -1300 + i * 150, 300 + k * 150
        lines[#lines + 1] = string.format("%.1f %.1f 5.0 %.1f %.1f", x, y, x, y - 4.5)
      end
    end
    fake.files["roads.txt"] = "# test\n" .. table.concat(lines, "\n") .. "\n"
  end
  fake.models[AMB] = {name = "ambulance", kind = "vehicle"}
  fake.models[SEDAN] = {name = "sentinel", kind = "vehicle"}
  fake.models[STANIER] = {name = "stanierg2", kind = "vehicle"}
  fake.models[MINIVAN] = {name = "minivan", kind = "vehicle"}
  for i, k in ipairs(PEDS) do fake.models[k] = {name = "ped" .. i, kind = "ped"} end
  local N = fake.natives
  local function seats(v) W.seats[v] = W.seats[v] or {} return W.seats[v] end
  N["VEHICLE::GET_PED_IN_VEHICLE_SEAT"] = function(v, s)
    if s == -1 then return (v and fake.player_vehicle == v and not W.passengerMode) and fake.player or nil end
    return v and seats(v)[s] or nil
  end
  N["VEHICLE::IS_VEHICLE_SEAT_FREE"] = function(v, s) return v ~= nil and s >= 0 and s <= 3 and seats(v)[s] == nil end
  N["TASK::TASK_ENTER_VEHICLE"] = function(p, v, _, s)
    W.enters = W.enters + 1
    if not W.noEnter then W.pending[#W.pending + 1] = {at = fake.now + W.enterDelay, f = function() seats(v)[s] = p end} end
  end
  N["PED::SET_PED_INTO_VEHICLE"] = function(p, v, s)
    if p == fake.player then fake.player_vehicle = v return end
    seats(v)[s] = p
  end
  local function unseat(p)
    for _, t in pairs(W.seats) do for s, q in pairs(t) do if q == p then t[s] = nil end end end
  end
  N["TASK::TASK_LEAVE_ANY_VEHICLE"] = function(p)
    W.pending[#W.pending + 1] = {at = fake.now + 1000, f = function() unseat(p) end}
  end
  N["TASK::TASK_LEAVE_VEHICLE"] = function(p) unseat(p) end
  N["ENTITY::GET_ENTITY_SPEED"] = function(e) return W.speed[e] or 0.0 end
  N["ENTITY::GET_ENTITY_HEALTH"] = function(e) return W.health[e] or 1000 end
  N["ENTITY::GET_ENTITY_MAX_HEALTH"] = function() return 1000 end
  N["VEHICLE::GET_VEHICLE_BODY_HEALTH"] = function(e) return W.body[e] or 1000.0 end
  N["VEHICLE::GET_VEHICLE_ENGINE_HEALTH"] = function() return 1000.0 end
  N["VEHICLE::IS_VEHICLE_ON_ALL_WHEELS"] = function(e) return e ~= nil and e.kind == "vehicle" end
  N["ENTITY::IS_ENTITY_DEAD"] = function(e) return e ~= nil and W.dead[e] == true end
  N["PLAYER::GET_PLAYER_WANTED_LEVEL"] = function() return W.wanted end
  N["PATHFIND::IS_POINT_ON_ROAD"] = function() return W.onRoad end
  N["PAD::IS_CONTROL_JUST_PRESSED"] = function() local p = W.pad W.pad = false return p end
  N["TASK::_0x43D5F41AED047FF0"] = function(x, y, z, flag)   -- HUD::_SET_NEW_WAYPOINT_AT_COORD
    W.waypoint, W.waypointsSet, W.waypointFlag = {x = x, y = y, z = z}, W.waypointsSet + 1, flag
  end
  N["HUD::IS_WAYPOINT_ACTIVE"] = function() return W.waypoint ~= nil end
  N["MAP::_GET_WAYPOINT_COORDS"] = function()
    local w = W.waypoint
    return w and {x = w.x, y = w.y, z = w.z} or {x = 0, y = 0, z = 0}
  end
  N["HUD::SET_WAYPOINT_OFF"] = function() W.waypoint = nil end
  N["MAP::BLIP_ADD_FOR_COORDS"] = function(_, at)
    W.nextBlip = W.nextBlip + 1
    W.blips[W.nextBlip] = {x = at.x, y = at.y, scale = 1.0}
    return W.nextBlip
  end
  N["HUD::DOES_BLIP_EXIST"] = function(id) return W.blips[id] ~= nil end
  N["HUD::SET_BLIP_COORDS"] = function(id, at) local b = W.blips[id] if b then b.x, b.y = at.x, at.y end return b ~= nil end
  N["HUD::SET_BLIP_SCALE"] = function(id, s) local b = W.blips[id] if b then b.scale = s end return b ~= nil end
  N["ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS"] = function(e, w)
    local h = e.heading or 0
    local dx, dy = w.x - e.pos.x, w.y - e.pos.y
    return {x = dx * math.cos(h) + dy * math.sin(h), y = -dx * math.sin(h) + dy * math.cos(h), z = w.z - e.pos.z}
  end
  fake.load("mod")
end

local function job() return fake.env.VICEJOBS.job() end
local function stats() return fake.env.VICEJOBS.stats end

-- Czas gry: klatki po 16 ms, a przed każdą to, co dzieje się w świecie (postać siada, wysiada).
local function run(ms)
  for _ = 1, math.max(1, ms // fake.frame_ms) do
    for i = #W.pending, 1, -1 do
      if fake.now >= W.pending[i].at then
        local f = W.pending[i].f
        table.remove(W.pending, i)
        f()
      end
    end
    fake.frame(1)
  end
end

local function drive(v, to) v.pos = {x = to.x, y = to.y, z = to.z or v.pos.z} end

local function inCar(model, at, parts)
  local v = fake.vehicle(model, at or {x = -1300, y = 300, z = 5}, 0, parts)
  fake.enter(v)
  return v
end

-- Żółta taksówka z ulicy: Stanier G2 z częściami TAXI.
local function inTaxi(at) return inCar(STANIER, at, TAXI_PARTS) end

-- Wtyczka ViceJobsBank.asi: czyta bank_requests.txt, wpłaca (BuckMe albo gotówka) i dopisuje wynik do dziennika
-- bank_results.txt, jak bank/src/plugin.cpp; zapisuje bank_status.txt ze swoim czasem. opts.fail: powód odmowy.
local function plugin(opts)
  opts = opts or {}
  local res = fake.files["bank_results.txt"] or "# ViceJobsBank 0.2.0: transfers done\n"
  for line in (fake.files["bank_requests.txt"] or ""):gmatch("[^\n]+") do
    local id, amount, target = line:match("^([%w%-_]+) (%d+) (%a+)$")
    if id and not ("\n" .. res):find("\n" .. id .. " ", 1, true) then
      if opts.fail then
        res = res .. id .. " fail " .. opts.fail .. "\n"
      else
        local where = target
        if target == "cash" and W.money.cash + amount > 20000 then where = "bank-cash-full" target = "bank" end
        local before = W.money[target]
        W.money[target] = before + tonumber(amount)
        res = res .. string.format("%s ok %d %d %d %s\n", id, amount, before, W.money[target], where)
      end
    end
  end
  fake.files["bank_results.txt"] = res
  fake.files["bank_status.txt"] = string.format("# ViceJobsBank status\nversion=0.2.0\nticks=%d\nstate=%s\nwhy=%s\ncash=%d\nbank=%d\ncredit=1\n",
    math.floor(fake.now), opts.state or "ready", opts.why or "", W.money.cash, W.money.bank)
end

local function requests()
  local t = {}
  for line in (fake.files["bank_requests.txt"] or ""):gmatch("[^\n]+") do
    local id, amount, target = line:match("^([%w%-_]+) (%d+) (%a+)$")
    if id then t[#t + 1] = {id = id, amount = tonumber(amount), target = target} end
  end
  return t
end

local function shownBlip()
  for _, b in pairs(W.blips) do if b.scale > 0 then return b end end
  return nil
end

local function pedPos(p) return fake.env.vh.native("ENTITY::GET_ENTITY_COORDS", p, true) end

-- Podjazd na 60 m (postać pojawia się), potem zatrzymanie GAP m od postaci albo od punktu odbioru.
local function approach(v, j, gap)
  drive(v, {x = j.pickup.x + 60, y = j.pickup.y})
  run(400)
  local at = j.ped and pedPos(j.ped) or j.pickup
  drive(v, {x = at.x + (gap or 4), y = at.y, z = at.z})
  run(400)
end

local function seatedPassenger(v)
  for s = 0, 3 do if W.seats[v] and W.seats[v][s] then return W.seats[v][s], s end end
  return nil
end

-- Przejazd przez całe zlecenie; zwraca pojazd. Opcjonalnie: obrażenia przed dowiezieniem.
local function fullAmbulanceRun(opts)
  opts = opts or {}
  local v = inCar(AMB, opts.at)
  fake.press("N")
  run(2000)
  local j = job()
  ok(j and j.kind == "amb" and j.phase == "to_pickup", "zlecenie karetki po klaksonie")
  approach(v, j, 4)
  ok(j.phase == "boarding" or j.phase == "to_drop", "wsiadanie zaczęło się po zatrzymaniu: " .. j.phase)
  run(opts.virtual and 3000 or 3500)
  eq(j.phase, "to_drop", "faza po wejściu rannego")
  if opts.damage then W.health[v] = 1000 - opts.damage * 1000 end
  if opts.slow then fake.now = fake.now + opts.slow * 1000 end
  drive(v, {x = j.dest.x + 10, y = j.dest.y})
  run(600)
  return v, j
end

-- ---------------------------------------------------------------------------------------------------------------

test("mod się wczytuje: strony, klawisze, miejsca, powitanie", function()
  setup()
  ok(#fake.env.VICEJOBS.places > 900, "miejsca z places.txt: " .. #fake.env.VICEJOBS.places)
  local labels = fake.labels("ViceJobs")
  ok(#labels >= 8, "pozycje menu")
  ok(fake.item("ViceJobs", "Połącz z centralą (jak klakson)"), "akcja centrali")
  ok(fake.keys["N"] ~= nil, "klakson na N")
  ok(fake.keys["PAGEDOWN"] ~= nil, "anulowanie na PAGEDOWN")
  ok(fake.noted("wsiądź do karetki lub taksówki"), "powitanie")
  fake.page("ViceJobs: ustawienia")
  fake.page("ViceJobs: diagnostyka")
  fake.page("ViceJobs: ostatnie zlecenia")
end)

test("joaat liczy jak gra", function()
  setup()
  local J = fake.env.VICEJOBS.joaat
  eq(J("adder"), 0xB779A091, "joaat(adder)")
  eq(J("ADDER"), 0xB779A091, "wielkie litery")
end)

test("formaty: pieniądze, odległości, kierunki", function()
  setup()
  local V = fake.env.VICEJOBS
  eq(V.money(1234567), "$1 234 567")
  eq(V.money(500), "$500")
  eq(V.distText(845), "850 m")
  eq(V.distText(1234), "1,2 km")
  eq(V.compass(0, 10), "północ")
  eq(V.compass(10, 10), "północny wschód")
  eq(V.compass(-10, -10), "południowy zachód")
  eq(V.relative(0, 10), "prosto przed tobą")
  eq(V.relative(10, 0), "w prawo")
  eq(V.relative(-5, -10), "za tobą w lewo")
end)

test("klakson poza pojazdem nic nie robi", function()
  setup()
  fake.press("N")
  run(1000)
  ok(job() == nil, "brak zlecenia")
end)

test("klakson w zwykłym aucie: jedna podpowiedź o taksówce, bez zlecenia", function()
  setup()
  inCar(SEDAN, nil, TAXI_PARTS)   -- nawet z częściami TAXI: model nie jest taksówką
  fake.press("N")
  run(1000)
  fake.press("N")
  run(1000)
  ok(job() == nil, "brak zlecenia")
  local n = 0
  for _, t in ipairs(fake.notes) do if t:find("Zlecenia: karetka albo taksówka", 1, true) then n = n + 1 end end
  eq(n, 1, "podpowiedź raz")
end)

test("cywilny Stanier G2 (bez części TAXI) nie jest taksówką", function()
  setup()
  inCar(STANIER, nil, CIVIL_PARTS)
  fake.press("N")
  run(1000)
  ok(job() == nil, "brak kursu")
  ok(fake.noted("cywilna wersja"), "podpowiedź o wersji cywilnej")
  fake.select("ViceJobs: diagnostyka", "Pojazd: model i stan")
  ok(fake.noted("Taksówka: nie (wersja cywilna)"), "raport pojazdu")
end)

test("taksówka: Stanier G2 i Minivan z częściami TAXI; gdy gra nie podaje części, wystarczy model", function()
  setup()
  local V = fake.env.VICEJOBS
  eq(V.taxiInfo(fake.vehicle(STANIER, {x = 0, y = 0, z = 0}, 0, TAXI_PARTS)), true, "Stanier G2 Taxi")
  eq(V.taxiInfo(fake.vehicle(MINIVAN, {x = 0, y = 0, z = 0}, 0, MINIVAN_TAXI_PARTS)), true, "Minivan Taxi")
  eq(V.taxiInfo(fake.vehicle(MINIVAN, {x = 0, y = 0, z = 0}, 0, TAXI_PARTS)), false, "części Staniera na Minivanie")
  eq(V.taxiInfo(fake.vehicle(STANIER, {x = 0, y = 0, z = 0}, 0, {0x56C55834})), true, "wariant zestawu Stanier G2 Taxi")
  eq(V.taxiInfo(fake.vehicle(SEDAN, {x = 0, y = 0, z = 0}, 0, TAXI_PARTS)), false, "inny model")
  fake.parts_full = false   -- ViceHook nie czyta części tej wersji gry: lista pusta i niepełna
  eq(V.taxiInfo(fake.vehicle(STANIER, {x = 0, y = 0, z = 0}, 0, CIVIL_PARTS)), true, "sam model")
  eq(V.taxiInfo(fake.vehicle(SEDAN, {x = 0, y = 0, z = 0}, 0, {})), false, "inny model bez części")
end)

test("pasażer (nie kierowca) nie dostaje zlecenia", function()
  setup()
  inCar(AMB)
  W.passengerMode = true
  fake.press("N")
  run(1000)
  ok(job() == nil, "brak zlecenia")
end)

test("poszukiwany kierowca karetki nie dostaje zlecenia", function()
  setup()
  inCar(AMB)
  W.wanted = 2
  fake.press("N")
  run(1000)
  ok(job() == nil, "brak zlecenia")
  ok(fake.noted("Jesteś poszukiwany"), "komunikat")
end)

test("karetka: pełne zlecenie, zapłata 200-500 $, ranny wysiada i odchodzi", function()
  setup()
  local v, j = fullAmbulanceRun()
  ok(job() == nil, "zlecenie zakończone")
  local s = stats()
  eq(s.amb, 1, "zlecenia karetki")
  ok(s.earned >= 200 and s.earned <= 500, "zapłata w 200-500: " .. s.earned)
  ok(fake.noted("Pacjent przekazany"), "komunikat o zapłacie")
  ok(j.pickup.d >= 350 and j.pickup.d <= 2600, "miejsce zdarzenia do ~5 min jazdy: " .. j.pickup.d)
  local hd = math.huge
  for _, h in ipairs(fake.env.VICEJOBS.hospitals) do
    for _, q in ipairs(h.points) do hd = math.min(hd, d2(q, j.pickup)) end
  end
  ok(math.abs(d2(j.dest, j.pickup) - hd) < 1, "najbliższy szpital (punkt z danych gry)")
  ok(j.dest.radius == 35, "promień przy szpitalu z danych gry: " .. tostring(j.dest.radius))
  ok(fake.files["save.txt"]:find("earned=" .. math.floor(s.earned + 0.5), 1, true), "zapis zarobków")
  run(3000)
  ok(seatedPassenger(v) == nil, "ranny wysiadł")
  eq(#fake.called("TASK::TASK_WANDER_STANDARD") >= 1, true, "ranny odchodzi")
  ok(shownBlip() == nil, "znacznik schowany")
end)

test("karetka: trasa GPS (waypoint) na miejsce zdarzenia, potem do szpitala, po zleceniu zdjęta", function()
  setup()
  local v = inCar(AMB)
  fake.press("N")
  run(2000)
  local j = job()
  ok(W.waypoint and d2(W.waypoint, j.pickup) < 6, "waypoint na miejscu zdarzenia")
  eq(W.waypointFlag, 0, "flaga waypointu")
  ok(shownBlip() == nil, "bez dodatkowego znacznika (domyślnie wyłączony)")
  approach(v, j, 3)
  run(4000)
  eq(j.phase, "to_drop")
  ok(W.waypoint and d2(W.waypoint, j.dest) < 1, "waypoint przy szpitalu")
  drive(v, {x = j.dest.x + 10, y = j.dest.y})
  run(600)
  ok(job() == nil, "zlecenie zakończone")
  ok(W.waypoint == nil, "waypoint zdjęty")
end)

test("trasa GPS: zdjęty przez grę wraca, własny waypoint gracza zostaje", function()
  setup()
  inCar(AMB)
  fake.press("N")
  run(2000)
  local j = job()
  W.waypoint = nil       -- gracz zdjął waypoint (albo gra po dojechaniu)
  run(6000)
  ok(W.waypoint and d2(W.waypoint, j.pickup) < 6, "waypoint wrócił")
  W.waypoint = {x = 5000, y = 5000, z = 0}   -- gracz zaznaczył własny punkt na mapie
  run(6000)
  eq(W.waypoint.x, 5000, "mod nie nadpisuje punktu gracza")
  fake.press("PAGEDOWN")
  run(400)
  ok(W.waypoint and W.waypoint.x == 5000, "anulowanie nie zdejmuje punktu gracza")
end)

test("trasa GPS wyłączona w ustawieniach: bez waypointu; dodatkowy znacznik można włączyć", function()
  setup()
  fake.select("ViceJobs: ustawienia", "Trasa GPS do celu (waypoint)")
  eq(fake.env.VICEJOBS.settings.gps, false)
  fake.select("ViceJobs: ustawienia", "Dodatkowy różowy znacznik celu")
  eq(fake.env.VICEJOBS.settings.blips, true)
  inCar(AMB)
  fake.press("N")
  run(2000)
  local j = job()
  eq(W.waypointsSet, 0, "brak waypointu")
  local b = shownBlip()
  ok(b and d2(b, j.pickup) < 6, "znacznik na miejscu zdarzenia")
  fake.restart()
  eq(fake.env.VICEJOBS.settings.gps, false, "ustawienie po restarcie")
end)

test("karetka: przy uszkodzeniach od 25 % brak zapłaty", function()
  setup()
  fullAmbulanceRun({damage = 0.30})
  eq(stats().earned, 0, "zapłata")
  eq(stats().amb, 1, "zlecenie zaliczone jako wykonane")
  ok(fake.noted("mocno uszkodzona"), "komunikat")
end)

test("karetka: lekkie uszkodzenia obniżają zapłatę, ale nie poniżej 200 $", function()
  setup()
  fullAmbulanceRun()
  local clean = stats().earned
  fake.reset()
  setup()
  fullAmbulanceRun({damage = 0.10})
  local dented = stats().earned
  ok(dented < clean, string.format("z uszkodzeniami mniej: %d < %d", dented, clean))
  ok(dented >= 200, "minimum 200: " .. dented)
end)

test("karetka: wzór zapłaty zawsze w 200-500 $", function()
  setup()
  local pay = fake.env.VICEJOBS.ambulancePay
  for i = 1, 300 do
    local j = {damage = (i % 25) / 100, t0 = 0, waitMs = 0, estPickup = 30 + i, estDrop = 40 + i, straight = 500 + i * 20,
      driven = i * 37, condition = 100 - (i % 100)}
    local p = pay(j, (60 + i * 3) * 1000)
    ok(p >= 200 and p <= 500, "zapłata " .. p)
  end
  local p = pay({damage = 0.26, t0 = 0, waitMs = 0, estPickup = 60, estDrop = 60, straight = 2000, driven = 2000, condition = 100}, 100000)
  eq(p, 0, "znaczne uszkodzenia")
end)

test("karetka: poszukiwanie w trakcie przerywa zlecenie", function()
  setup()
  inCar(AMB)
  fake.press("N")
  run(2000)
  W.wanted = 1
  run(400)
  ok(job() == nil, "zlecenie przerwane")
  eq(stats().failed, 1, "nieudane")
end)

test("taksówka: pełny kurs 1-7 mil z zapłatą w żółtej taksówce z ulicy", function()
  setup()
  local v = inTaxi()
  fake.press("N")
  run(2000)
  local j = job()
  ok(j and j.kind == "taxi", "kurs taksówki")
  ok(j.pickup.d >= 150 and j.pickup.d <= 1200, "klient blisko: " .. j.pickup.d)
  drive(v, {x = j.pickup.x + 50, y = j.pickup.y})
  run(400)
  if j.pickup.road then   -- przy zapamiętanej drodze klient czeka przy krawężniku; inaczej pojawi się obok auta
    ok(j.ped, "klient czeka przy krawężniku")
    local pp = pedPos(j.ped)
    ok(math.abs(pp.y - (j.pickup.y - 4.5)) < 0.01, "klient przy krawężniku")
    drive(v, {x = pp.x + 6, y = pp.y})   -- 6 m od klienta: w promieniu 7 m
  else
    drive(v, {x = j.pickup.x + 6, y = j.pickup.y})
  end
  run(3500)
  eq(j.phase, "to_drop", "klient w środku")
  local _, seat = seatedPassenger(v)
  eq(seat, 2, "klient z tyłu po prawej")
  local miles = d2(j.pickup, j.dest) / 1609.34
  ok(miles >= 1 and miles <= 7, "cel 1-7 mil: " .. miles)
  ok(W.waypoint and d2(W.waypoint, j.dest) < 1, "trasa GPS do celu kursu")
  drive(v, {x = j.dest.x + 5, y = j.dest.y})
  run(600)
  ok(job() == nil, "kurs zakończony")
  ok(stats().earned > 20, "zapłata: " .. stats().earned)
  eq(stats().taxi, 1)
end)

test("taksówka: za daleko od klienta (10 m przy promieniu 7 m) nie wsiada", function()
  setup()
  local v = inTaxi()
  fake.press("N")
  run(2000)
  local j = job()
  drive(v, {x = j.pickup.x + 50, y = j.pickup.y})
  run(400)
  if j.ped then
    local pp = pedPos(j.ped)
    -- 18 m od klienta i ok. 14-20 m od punktu odbioru (promień 7 m przy postaci, 12 m przy punkcie): za daleko
    drive(v, {x = pp.x + 13, y = pp.y + 13})
  else
    drive(v, {x = j.pickup.x + 30, y = j.pickup.y})   -- bez postaci: poza promieniem 25 m
  end
  run(2000)
  eq(j.phase, "to_pickup", "nadal dojazd")
end)

test("klient nie wsiada sam: po 16 s jest przenoszony do środka", function()
  setup({noEnter = true})
  local v = inTaxi()
  fake.press("N")
  run(2000)
  local j = job()
  approach(v, j, 3)
  run(10000)
  eq(j.phase, "boarding", "czeka na wejście")
  run(8000)
  eq(j.phase, "to_drop", "przeniesiony")
  ok(#fake.called("PED::SET_PED_INTO_VEHICLE") >= 1, "SET_PED_INTO_VEHICLE")
end)

test("bez postaci (wyłączone): pasażer wirtualny, zlecenie działa", function()
  setup()
  fake.select("ViceJobs: ustawienia", "Pasażerowie jako postacie")
  eq(fake.env.VICEJOBS.settings.realPeds, false)
  fullAmbulanceRun({virtual = true})
  eq(stats().amb, 1)
  eq(#fake.spawned, 0, "bez postaci")
end)

test("opuszczenie pojazdu na 45 s kończy zlecenie", function()
  setup()
  inCar(AMB)
  fake.press("N")
  run(2000)
  fake.enter(nil)
  run(1000)
  ok(fake.noted("Wróć za kierownicę"), "ostrzeżenie")
  run(46000)
  ok(job() == nil, "zlecenie przepadło")
  eq(stats().failed, 1)
end)

test("powrót do pojazdu przed upływem 45 s ratuje zlecenie", function()
  setup()
  local v = inCar(AMB)
  fake.press("N")
  run(2000)
  fake.enter(nil)
  run(20000)
  fake.enter(v)
  run(30000)
  ok(job() ~= nil, "zlecenie trwa")
end)

test("PAGEDOWN anuluje zlecenie", function()
  setup()
  inCar(AMB)
  fake.press("N")
  run(2000)
  fake.press("PAGEDOWN")
  run(200)
  ok(job() == nil, "anulowane")
  ok(fake.noted("Zlecenie anulowane"), "komunikat")
end)

test("spóźnienie na miejsce zdarzenia: zlecenie przepada", function()
  setup()
  inCar(AMB)
  fake.press("N")
  run(2000)
  local j = job()
  fake.now = j.deadline + 1
  run(400)
  ok(job() == nil, "przepadło")
  ok(fake.noted("inna karetka"), "komunikat")
end)

test("klakson w trakcie zlecenia podaje drogę do celu", function()
  setup()
  inCar(AMB)
  fake.press("N")
  run(2000)
  run(1000)
  fake.press("N")
  run(400)
  ok(fake.noted("[Karetka] Ranny:"), "status")
end)

test("klakson z pada (IS_CONTROL_JUST_PRESSED) też wzywa centralę", function()
  setup()
  inCar(AMB)
  W.pad = true
  run(2000)
  ok(job() ~= nil, "zlecenie")
end)

test("zmiana klawisza klaksonu: E działa, N nie; zapis przetrwa restart", function()
  setup()
  fake.select("ViceJobs: ustawienia", "Klawisz klaksonu")  -- N -> E
  eq(fake.env.VICEJOBS.settings.hornKey, "E")
  ok(fake.keys["E"] ~= nil and fake.keys["N"] == nil, "klawisze")
  fake.restart()
  eq(fake.env.VICEJOBS.settings.hornKey, "E", "po restarcie")
  ok(fake.keys["E"] ~= nil, "E po restarcie")
end)

test("zarobki i historia przetrwają restart gry", function()
  setup()
  fullAmbulanceRun()
  local earned = stats().earned
  fake.restart()
  eq(stats().earned, earned, "zarobki")
  local h = fake.labels("ViceJobs: ostatnie zlecenia")
  ok(h[2] and h[2]:find("Karetka", 1, true), "historia: " .. tostring(h[2]))
end)

test("nauka dróg: punkty co ~90 m podczas jazdy, zapis do roads.txt", function()
  setup({onRoad = true, noRoads = true})
  local v = inCar(SEDAN, {x = 0, y = 0, z = 5})
  W.speed[v] = 15.0
  for i = 1, 40 do
    drive(v, {x = i * 25, y = 0, z = 5})
    run(1100)
  end
  local n = #fake.env.VICEJOBS.roads
  ok(n >= 9 and n <= 12, "punkty dróg: " .. n)
  eq(fake.env.VICEJOBS.roadCheck.state, "works", "test dróg")
  fake.now = fake.now + 61000
  run(400)
  ok(fake.files["roads.txt"] and select(2, fake.files["roads.txt"]:gsub("\n", "")) == n + 1, "roads.txt")
end)

test("zapamiętane drogi są celem kursu, klient stoi przy krawężniku", function()
  setup({onRoad = true})
  local roads = {}
  for i = 0, 60 do roads[#roads + 1] = string.format("%.1f %.1f 5.0 %.1f %.1f", 300 + i * 90, 300, 300 + i * 90, 295.5) end
  fake.files["roads.txt"] = "# test\n" .. table.concat(roads, "\n") .. "\n"
  fake.reload()
  local v = inTaxi({x = 0, y = 0, z = 5})
  local roadPicks = 0
  for _ = 1, 10 do
    fake.press("N")
    run(2000)
    local j = job()
    if j and j.pickup.road then
      roadPicks = roadPicks + 1
      drive(v, {x = j.pickup.x, y = j.pickup.y + 60})
      run(400)
      local pp = fake.env.vh.native("ENTITY::GET_ENTITY_COORDS", j.ped, true)
      ok(math.abs(pp.y - 295.5) < 0.01, "postać przy krawężniku")
    end
    fake.press("PAGEDOWN")
    run(2500)
  end
  ok(roadPicks >= 2, "drogi wybierane: " .. roadPicks)
end)

test("pula postaci: najwyżej 3, potem ponowne użycie", function()
  setup()
  for _ = 1, 6 do
    fullAmbulanceRun()   -- za każdym razem z centrum; poprzedni ranni zostali przy szpitalach
    run(3000)
  end
  ok(#fake.spawned <= 3, "postaci utworzone: " .. #fake.spawned)
  eq(stats().amb, 6)
end)

test("szpital: zapisany podjazd zmniejsza promień i zmienia cel", function()
  setup()
  local V = fake.env.VICEJOBS
  local h = V.hospitals[1]
  local at = {x = h.points[1].x + 100, y = h.points[1].y + 20, z = 4}
  inCar(AMB, at)
  fake.select("ViceJobs: ustawienia", "Zapisz tu podjazd najbliższego szpitala")
  ok(fake.files["save.txt"]:find("hosp=1 ", 1, true), "zapis")
  ok(fake.noted("Zapisano podjazd: " .. h.name), "komunikat")
  local near = V.nearestHospital({x = at.x + 5, y = at.y})
  eq(near.radius, 15, "własny podjazd: promień 15 m")
  eq(near.name, h.name)
  fake.restart()
  near = fake.env.VICEJOBS.nearestHospital({x = at.x + 5, y = at.y})
  eq(near.radius, 15, "podjazd po restarcie")
end)

test("test znacznika i raport diagnostyczny nie psują moda", function()
  setup()
  inCar(AMB)
  fake.select("ViceJobs: diagnostyka", "Test znacznika (30 s)")
  ok(shownBlip(), "znacznik")
  run(31000)
  ok(shownBlip() == nil, "schowany po 30 s")
  fake.select("ViceJobs: diagnostyka", "Pojazd: model i stan")
  ok(fake.noted("Model ambulance"), "raport pojazdu")
  fake.select("ViceJobs: diagnostyka", "Czy tu jest droga?")
  fake.select("ViceJobs: diagnostyka", "Zapisz raport do ViceHook.log")
  fake.select("ViceJobs: diagnostyka", "Test pasażera (wsiada i wysiada)")
  run(3000)
  ok(fake.noted("[Test] Postać usiadła"), "test pasażera")
  run(8000)
  ok(fake.noted("[Test] Postać wysiada"), "wysiada")
end)

test("po Reload Lua mods w tej samej sesji mod używa tego samego znacznika", function()
  setup()
  inCar(AMB)
  fake.press("N")
  run(2000)
  local first = 0
  for _ in pairs(W.blips) do first = first + 1 end
  fake.reload()
  inCar(AMB)
  fake.press("N")
  run(2000)
  local n = 0
  for _ in pairs(W.blips) do n = n + 1 end
  eq(n, first, "nowych blipów")
end)

test("błąd natywnej funkcji nie wyłącza moda", function()
  setup()
  fake.natives["PLAYER::GET_PLAYER_WANTED_LEVEL"] = function() error("no handler") end
  fake.natives["MAP::BLIP_ADD_FOR_COORDS"] = function() error("no handler") end
  inCar(AMB)
  fake.press("N")
  run(2000)
  ok(job() ~= nil, "zlecenie mimo błędów")
end)

test("bez zapamiętanych dróg: klient pojawia się obok auta po zatrzymaniu", function()
  setup({noRoads = true})
  local v = inTaxi()
  fake.press("N")
  run(2000)
  local j = job()
  ok(not j.pickup.road, "cel z mapy")
  drive(v, {x = j.pickup.x + 60, y = j.pickup.y})
  run(400)
  ok(j.ped == nil and j.sideSpawn, "postać jeszcze nie stoi")
  drive(v, {x = j.pickup.x + 10, y = j.pickup.y})
  run(3500)
  eq(j.phase, "to_drop", "klient wsiadł")
  eq(#fake.spawned, 1, "jedna postać")
  local p = pedPos(fake.spawned[1])
  ok(d2(p, v.pos) < 5, "postać obok auta")
end)

test("test drogi działa: cel z mapy przyciągnięty do jezdni obok", function()
  setup({noRoads = true, onRoad = true})
  fake.env.VICEJOBS.roadCheck.state = "works"
  local v = inTaxi()
  fake.press("N")
  run(2000)
  local j = job()
  drive(v, {x = j.pickup.x + 100, y = j.pickup.y})
  run(400)
  ok(j.pickup.snapped, "cel na jezdni")
  eq(j.pickup.radius, 15, "mniejszy promień")
  drive(v, {x = j.pickup.x + 60, y = j.pickup.y})
  run(400)
  ok(j.ped ~= nil, "klient czeka przy jezdni")
end)

test("pasażer posadzony przez grę na innym miejscu nie jest uznany za wypadniętego", function()
  setup()
  local v = inTaxi()
  -- gra sadza każdego pasażera na miejscu 1, choć mod prosi o 2
  fake.natives["TASK::TASK_ENTER_VEHICLE"] = function(p, veh)
    W.pending[#W.pending + 1] = {at = fake.now + 1500, f = function() W.seats[veh] = W.seats[veh] or {} W.seats[veh][1] = p end}
  end
  fake.press("N")
  run(2000)
  local j = job()
  approach(v, j, 3)
  run(4000)
  eq(j.phase, "to_drop", "klient w środku")
  eq(j.seat, 1, "miejsce z gry")
  run(5000)
  ok(job() ~= nil, "kurs trwa")
end)

test("błąd w akcji menu nie wyłącza moda", function()
  setup()
  fake.natives["PLAYER::PLAYER_PED_ID"] = function() error("boom") end
  fake.select("ViceJobs: ustawienia", "Zapisz tu podjazd najbliższego szpitala")
  fake.select("ViceJobs: diagnostyka", "Pojazd: model i stan")
  fake.natives["PLAYER::PLAYER_PED_ID"] = nil
  inCar(AMB)
  fake.press("N")
  run(2000)
  ok(job() ~= nil, "mod działa dalej")
  ok(#fake.logs >= 1 and fake.logs[1]:find("boom", 1, true), "błąd w logu")
end)

-- ---- wypłaty (ViceJobsBank.asi) -------------------------------------------------------------------------------

test("wypłata: zapłata za zlecenie trafia na BuckMe przez wtyczkę", function()
  setup()
  plugin()
  fullAmbulanceRun()
  local pay = stats().earned
  local q = requests()
  eq(#q, 1, "jeden przelew w bank_requests.txt")
  eq(q[1].amount, pay, "kwota przelewu")
  eq(q[1].target, "bank", "domyślnie BuckMe")
  ok(fake.files["save.txt"]:find("transfer=" .. q[1].id .. " " .. pay .. " bank pending", 1, true), "przelew w zapisie")
  plugin()
  run(1200)
  eq(W.money.bank, 5000 + pay, "saldo BuckMe w grze")
  ok(fake.noted("[Bank] BuckMe: przelew " .. fake.env.VICEJOBS.money(pay) .. " zaksięgowany"), "komunikat")
  eq(#requests(), 0, "nic nie czeka")
  eq(stats().paid, pay, "przelano")
  plugin()
  run(3000)
  eq(W.money.bank, 5000 + pay, "bez drugiej wypłaty")
  ok(fake.labels("ViceJobs")[3]:find("Wypłaty na BuckMe", 1, true), "stan wypłat w menu: " .. fake.labels("ViceJobs")[3])
end)

test("wypłata do gotówki; ponad limit $20 000 wtyczka wpłaca na BuckMe", function()
  setup()
  fake.select("ViceJobs: ustawienia", "Wypłata na")
  eq(fake.env.VICEJOBS.settings.payTo, "cash")
  plugin()
  fullAmbulanceRun()
  local pay = stats().earned
  eq(requests()[1].target, "cash", "cel: gotówka")
  plugin()
  run(1200)
  eq(W.money.cash, 120 + pay, "gotówka w grze")
  ok(fake.noted("[Bank] gotówka: przelew"), "komunikat")
  W.money.cash = 19999
  fake.select("ViceJobs: diagnostyka", "Przelew testowy $1")
  plugin()
  run(1200)
  eq(W.money.cash, 20000, "do limitu gotówki")
  fake.select("ViceJobs: diagnostyka", "Przelew testowy $1")
  plugin()
  run(1200)
  eq(W.money.cash, 20000, "gotówka nie ponad limit")
  eq(W.money.bank, 5001, "nadwyżka na BuckMe")
  ok(fake.noted("limit gry"), "komunikat o limicie gotówki")
  fake.restart()
  eq(fake.env.VICEJOBS.settings.payTo, "cash", "ustawienie po restarcie")
end)

test("bez wtyczki: zarobki czekają, ostrzeżenie, przelew po restarcie z wtyczką", function()
  setup()
  fullAmbulanceRun()
  local pay = stats().earned
  run(25000)
  ok(fake.noted("Wtyczka ViceJobsBank.asi nie działa"), "ostrzeżenie")
  ok(fake.labels("ViceJobs")[3]:find("czeka " .. fake.env.VICEJOBS.money(pay), 1, true), "menu: czeka")
  fake.restart()
  eq(#requests(), 1, "przelew czeka po restarcie")
  plugin()
  run(1200)
  eq(W.money.bank, 5000 + pay, "wypłacone po restarcie")
  eq(#requests(), 0)
end)

test("nieudany przelew: powód po polsku, ponowienie z nowym numerem", function()
  setup()
  plugin()
  fullAmbulanceRun()
  local first = requests()[1]
  plugin({fail = "at-limit"})
  run(1200)
  ok(fake.noted("portfel jest pełny"), "powód")
  eq(#requests(), 0, "nieudany nie czeka")
  ok(fake.labels("ViceJobs")[3]:find("nieudane: 1", 1, true), "menu: nieudane")
  fake.select("ViceJobs: diagnostyka", "Ponów nieudane przelewy")
  local again = requests()[1]
  ok(again and again.id ~= first.id and again.amount == first.amount, "nowy numer, ta sama kwota")
  plugin()
  run(1200)
  eq(W.money.bank, 5000 + first.amount, "wypłacone po ponowieniu")
  eq(stats().paid, first.amount)
end)

test("wtyczka w innej wersji gry: stan widoczny w diagnostyce", function()
  setup()
  plugin({state = "unsupported", why = "game build 1.0.3.0"})
  run(1200)
  fake.select("ViceJobs: diagnostyka", "Stan wtyczki bankowej")
  ok(fake.noted("unsupported (game build 1.0.3.0)"), "stan wtyczki")
  ok(fake.labels("ViceJobs")[3]:find("wtyczka nieaktywna", 1, true), "menu")
  fake.now = fake.now + 20000
  run(1200)
  ok(fake.labels("ViceJobs")[3]:find("nie działa", 1, true), "stary bank_status.txt: wtyczka nie działa")
end)

test("zapis z 0.1.0: stare ustawienia taksówek i znacznika są pomijane", function()
  setup()
  fake.files["save.txt"] = "# ViceJobs\nversion=1\nearned=750\njobs_amb=2\nblips=1\ntaxi_any=1\ntaxi=0x1111222233334444\n" ..
    "hosp=1 1030.0 2080.0 3.0\nhosp=4 -900.0 300.0 5.0\nhist=amb|350|test\n"
  fake.reload()
  local V = fake.env.VICEJOBS
  eq(V.stats.earned, 750)
  eq(V.settings.blips, false, "znacznik domyślnie wyłączony")
  eq(V.settings.gps, true)
  inCar(SEDAN)
  fake.press("N")
  run(1000)
  ok(job() == nil, "zwykłe auto nie jest już taksówką")
  eq(V.nearestHospital({x = 1031, y = 2081}).radius, 15, "podjazd przy St. Vitus zachowany")
  local saved = fake.files["save.txt"]
  ok(not saved:find("\ntaxi=", 1, true) and not saved:find("taxi_any", 1, true) and not saved:find("\nblips=", 1, true),
    "stare klucze nie wracają do zapisu")
  ok(saved:find("hosp=1 1030.0 2080.0 3.0", 1, true) and not saved:find("hosp=4", 1, true), "podjazd daleko od szpitali pominięty")
  local q = requests()
  ok(#q == 1 and q[1].amount == 750 and q[1].target == "bank", "zarobki z 0.1.0 idą raz na BuckMe")
  ok(fake.noted("Zarobki z ViceJobs 0.1.0 ($750)"), "komunikat o zarobkach z 0.1.0")
  fake.restart()
  eq(#requests(), 1, "bez drugiego przelewu po restarcie")
  plugin()
  run(1200)
  eq(W.money.bank, 5750, "przelane")
  fake.reload()
  eq(#requests(), 0, "nic więcej nie czeka")
end)

test("szpitale z danych gry; dalej niż 9 km od szpitala brak zgłoszeń", function()
  setup()
  local V = fake.env.VICEJOBS
  eq(#V.hospitals, 3)
  eq(V.nearestHospital({x = 1000, y = 2100}).name, "St. Vitus Medical Center")
  eq(V.nearestHospital({x = -1000, y = 900}).name, "Vice City Hospital")
  eq(V.nearestHospital({x = -6800, y = -100}).radius, 45, "Capri: przybliżony, większy promień")
  eq(V.nearestHospital({x = 1190, y = 2130}).name, "St. Vitus Medical Center", "Tratamento St. Vitus")
  inCar(AMB, {x = 9000, y = 12000, z = 5})
  fake.press("N")
  run(2000)
  ok(job() == nil, "brak zlecenia daleko od szpitali")
  ok(fake.noted("najbliższy szpital"), "komunikat")
end)

test("wypłata: komunikaty o tym, gdzie poszły pieniądze", function()
  setup()
  plugin()
  local cases = {{"bank-cash-failed", "Gra nie przyjęła gotówki"}, {"cash+bank", "reszta poszła na BuckMe"},
    {"cash-partial", "BuckMe nie przyjęło reszty"}, {"cash", "[Bank] gotówka: przelew $1"}}
  for _, c in ipairs(cases) do
    fake.select("ViceJobs: diagnostyka", "Przelew testowy $1")
    local q = requests()[1]
    fake.files["bank_results.txt"] = (fake.files["bank_results.txt"] or "") .. q.id .. " ok 1 10 11 " .. c[1] .. "\n"
    plugin()
    run(1200)
    ok(fake.noted(c[2]), c[1] .. ": " .. c[2])
    eq(#requests(), 0, c[1] .. ": nic nie czeka")
  end
  eq(stats().paid, 4)
end)
