-- Testy ViceJobs offline (bez gry):  lua tools/test.lua
-- Świat z tools/fake-game.lua rozszerzony o to, czego używa mod: kierowca i siedzenia, prędkość, zdrowie pojazdu,
-- poziom poszukiwania, blipy, wsiadanie i wysiadanie postaci (z opóźnieniem, jak w grze).

local AMB = 0x3B0670BEA7102573
local SEDAN = 0x1111222233334444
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
    noEnter = opts.noEnter}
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
  fake.models[SEDAN] = {name = "stanier", kind = "vehicle"}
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

local function inCar(model, at)
  local v = fake.vehicle(model, at or {x = -1300, y = 300, z = 5})
  fake.enter(v)
  return v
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
  inCar(SEDAN)
  fake.press("N")
  run(1000)
  fake.press("N")
  run(1000)
  ok(job() == nil, "brak zlecenia")
  local n = 0
  for _, t in ipairs(fake.notes) do if t:find("To nie karetka ani taksówka", 1, true) then n = n + 1 end end
  eq(n, 1, "podpowiedź raz")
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
  local _, hd = nil, math.huge
  for _, h in ipairs(fake.env.VICEJOBS.hospitals) do hd = math.min(hd, d2(h, j.pickup)) end
  ok(math.abs(d2(j.dest, j.pickup) - hd) < 1, "najbliższy szpital")
  ok(fake.files["save.txt"]:find("earned=" .. math.floor(s.earned + 0.5), 1, true), "zapis zarobków")
  run(3000)
  ok(seatedPassenger(v) == nil, "ranny wysiadł")
  eq(#fake.called("TASK::TASK_WANDER_STANDARD") >= 1, true, "ranny odchodzi")
  ok(shownBlip() == nil, "znacznik schowany")
end)

test("karetka: znacznik na miejscu zdarzenia, potem przy szpitalu", function()
  setup()
  local v = inCar(AMB)
  fake.press("N")
  run(2000)
  local j = job()
  local b = shownBlip()
  ok(b and d2(b, j.pickup) < 6, "znacznik na miejscu zdarzenia")
  approach(v, j, 3)
  run(4000)
  eq(j.phase, "to_drop")
  b = shownBlip()
  ok(b and d2(b, j.dest) < 1, "znacznik przy szpitalu")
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

test("taksówka: trzeba oznaczyć model; potem pełny kurs 1-7 mil z zapłatą", function()
  setup()
  local v = inCar(SEDAN)
  fake.select("ViceJobs: ustawienia", "To auto jest taksówką")
  ok(fake.files["save.txt"]:find("taxi=0x1111222233334444", 1, true), "model zapisany")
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
  drive(v, {x = j.dest.x + 5, y = j.dest.y})
  run(600)
  ok(job() == nil, "kurs zakończony")
  ok(stats().earned > 20, "zapłata: " .. stats().earned)
  eq(stats().taxi, 1)
end)

test("taksówka: za daleko od klienta (10 m przy promieniu 7 m) nie wsiada", function()
  setup()
  local v = inCar(SEDAN)
  fake.select("ViceJobs: ustawienia", "Taksówka: każdy samochód")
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
  local v = inCar(SEDAN)
  fake.select("ViceJobs: ustawienia", "Taksówka: każdy samochód")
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
  local v = inCar(SEDAN, {x = 0, y = 0, z = 5})
  fake.select("ViceJobs: ustawienia", "Taksówka: każdy samochód")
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
  local h = fake.env.VICEJOBS.hospitals[1]
  inCar(AMB, {x = h.x + 100, y = h.y + 20, z = 4})
  fake.select("ViceJobs: ustawienia", "Zapisz tu podjazd najbliższego szpitala")
  ok(fake.files["save.txt"]:find("hosp=1 ", 1, true), "zapis")
  ok(fake.noted("Zapisano podjazd: " .. h.name), "komunikat")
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
  local v = inCar(SEDAN)
  fake.select("ViceJobs: ustawienia", "Taksówka: każdy samochód")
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
  local v = inCar(SEDAN)
  fake.select("ViceJobs: ustawienia", "Taksówka: każdy samochód")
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
  local v = inCar(SEDAN)
  fake.select("ViceJobs: ustawienia", "Taksówka: każdy samochód")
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
  fake.select("ViceJobs: ustawienia", "To auto jest taksówką")
  fake.select("ViceJobs: diagnostyka", "Pojazd: model i stan")
  fake.natives["PLAYER::PLAYER_PED_ID"] = nil
  inCar(AMB)
  fake.press("N")
  run(2000)
  ok(job() ~= nil, "mod działa dalej")
  ok(#fake.logs >= 1 and fake.logs[1]:find("boom", 1, true), "błąd w logu")
end)
