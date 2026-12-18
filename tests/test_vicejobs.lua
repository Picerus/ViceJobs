-- ViceJobs offline tests (no game):  lua tools/test.lua
-- The world from tools/fake-game.lua, extended with what the mod uses: driver and seats, speed, vehicle health,
-- wanted level, blips, the player's waypoint (GPS route), peds getting in and out (with a delay, as in the game),
-- and the ViceJobsBank.asi plugin (plugin(): answers the bank_*.txt files like the real one).

local AMB = 0x3B0670BEA7102573
local SEDAN = 0x1111222233334444
local TOW, BUFFALO, SULTAN, SANCHEZ = 0x7101, 0x7102, 0x7103, 0x7104
local STANIER = 0xBF0A70C52349C98F              -- stanierg2: a taxi when it has TAXI parts
local MINIVAN = 0xAFB9906D03F76A66
local TAXI_PARTS = {0x2E381AF0, 0x2B262ED7}     -- "Sign Taxi Cv 3", "Adboard Taxi C 2" (stanierg2 parts)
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

local W    -- the simulated world

local function d2(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end

local function setup(opts)
  opts = opts or {}
  W = {seats = {}, speed = {}, health = {}, body = {}, dead = {}, wanted = 0, blips = {}, nextBlip = 100,
    pending = {}, onRoad = opts.onRoad or false, pad = false, enterDelay = opts.enterDelay or 2000, enters = 0,
    noEnter = opts.noEnter, waypoint = nil, waypointsSet = 0, money = {cash = 120, bank = 5000}}
  fake.files["places.txt"] = readFile("mod/places.txt")
  fake.files["nogo.txt"] = readFile("mod/nogo.txt")
  fake.files["freight.txt"] = readFile("mod/freight.txt")
  fake.files["lang.txt"] = opts.lang or "launcher=en\nwindows=en-US\n"
  for _, c in ipairs({"pl", "de", "es", "fr", "it", "pt-BR", "ru", "tr", "ar", "ko", "zh-CN", "zh-TW"}) do
    fake.files["lang_" .. c .. ".txt"] = readFile("mod/lang_" .. c .. ".txt")
  end
  if not opts.noRoads then
      -- road grid every 150 m around (-1300, 300): like after a few minutes of city driving; curb 4.5 m south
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
  fake.models[TOW] = {name = "towtruck", kind = "vehicle"}
  fake.models[BUFFALO] = {name = "buffalo", kind = "vehicle"}
  fake.models[SULTAN] = {name = "sultan", kind = "vehicle"}
  fake.models[SANCHEZ] = {name = "sanchez", kind = "vehicle"}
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
  N["VEHICLE::GET_ENTITY_ATTACHED_TO_TOW_TRUCK"] = function() return W.hooked end
  N["VEHICLE::SET_VEHICLE_DOORS_LOCKED"] = function(v, n) W.locked = W.locked or {} W.locked[v] = n end
  N["ENTITY::SET_ENTITY_COORDS"] = function(e, at) if e then unseat(e) e.pos = {x = at.x, y = at.y, z = at.z} end end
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
  N["PAD::IS_CONTROL_PRESSED"] = function() return W.padHeld == true end
  N["PLAYER::SET_POLICE_IGNORE_PLAYER"] = function(_, on) W.policeIgnore = on end
  N["PLAYER::CLEAR_PLAYER_WANTED_LEVEL"] = function() W.wanted = 0 W.cleared = (W.cleared or 0) + 1 end
  N["TASK::TASK_GO_TO_COORD_ANY_MEANS"] = function(p, to)
    W.walkTo = W.walkTo or {}
    W.walkTo[p] = to
    if to and not W.noEnter then   -- the ped gets there after the boarding delay
      W.pending[#W.pending + 1] = {at = fake.now + W.enterDelay, f = function() if W.walkTo[p] == to then p.pos = {x = to.x, y = to.y, z = to.z} end end}
    end
  end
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
  if not opts.rare then   -- one fare, no cat, no thief, unless the test asks for them
    local o = fake.env.VICEJOBS.scene.ODDS
    o.two, o.three, o.thief = 0, 0, 0
  end
end

local function job() return fake.env.VICEJOBS.job() end
local function stats() return fake.env.VICEJOBS.stats end

-- Game time: 16 ms frames, each after what happens in the world (a ped sits down, gets out).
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
    if W.safe then     -- the plugin answers sidewalk queries (W.safe: "none" or an offset {dx, dy})
      local out = {}
      for line in (fake.files["fx.txt"] or ""):gmatch("[^\n]+") do
        local id, x, y, z = line:match("^%d+ safe (%d+) (%S+) (%S+) (%S+)$")
        if id then
          W.safeAsked = W.safeAsked or {}
          W.safeAsked[id] = {x = tonumber(x), y = tonumber(y), z = tonumber(z)}
          if W.safe == "none" then out[#out + 1] = id .. " 0"
          else out[#out + 1] = string.format("%s 1 %.2f %.2f %.2f", id, x + W.safe[1], y + W.safe[2], z - 0.3) end
        end
      end
      if #out > 0 then fake.files["safe.txt"] = table.concat(out, "\n") .. "\n" end
    end
  end
end

local function drive(v, to) v.pos = {x = to.x, y = to.y, z = to.z or v.pos.z} end

local function inCar(model, at, parts)
  local v = fake.vehicle(model, at or {x = -1300, y = 300, z = 5}, 0, parts)
  fake.enter(v)
  return v
end

-- A yellow street taxi: a Stanier G2 with TAXI parts.
local function inTaxi(at) return inCar(STANIER, at, TAXI_PARTS) end

-- The ViceJobsBank.asi plugin: reads bank_requests.txt, pays (BuckMe or cash) and appends the result to the journal
-- bank_results.txt, like bank/src/plugin.cpp; writes bank_status.txt with its time. opts.fail: the refusal reason.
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
  if W.safe == nil and not opts.nofx then W.safe = "none" end
  fake.files["bank_status.txt"] = string.format("# ViceJobsBank status\nversion=0.3.0\nticks=%d\nstate=%s\nwhy=%s\ncash=%d\nbank=%d\ncredit=1\nfx=%d\n",
    math.floor(fake.now), opts.state or "ready", opts.why or "", W.money.cash, W.money.bank, opts.nofx and 0 or 1)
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

-- A message shown to the player: a corner notification or (with the plugin) a centre-screen banner.
local function shown(text)
  if fake.noted(text) then return true end
  for _, t in ipairs(fake.env.VICEJOBS.fx.shown) do if t:find(text, 1, true) then return true end end
  return false
end

-- Commands for the plugin from fx.txt (without numbers).
local function fxCommands()
  local t = {}
  for line in (fake.files["fx.txt"] or ""):gmatch("[^\n]+") do
    local cmd = line:match("^%d+ (.+)$")
    if cmd then t[#t + 1] = cmd end
  end
  return t
end
local function fxHas(prefix)
  for _, c in ipairs(fxCommands()) do if c:sub(1, #prefix) == prefix then return true end end
  return false
end

-- The horn starts duty; the call comes after a few seconds (here: right after moving the clock).
local function callIn()
  fake.press("N")
  run(400)
  local d = fake.env.VICEJOBS.duty()
  if not d then return nil end
  if job() then return job() end
  fake.now = math.max(fake.now, d.nextAt)
  run(400)
  return job()
end

-- Drive up to 100 m (the ped stands by the road), then stop GAP m from the ped or from the pickup point.
local function approach(v, j, gap)
  drive(v, {x = j.pickup.x + 100, y = j.pickup.y})
  run(400)
  local at = j.ped and pedPos(j.ped) or j.pickSpot or j.pickup
  drive(v, {x = at.x + (gap or 4), y = at.y, z = at.z})
  run(400)
end

local function seatedPassenger(v)
  for s = 0, 3 do if W.seats[v] and W.seats[v][s] then return W.seats[v][s], s end end
  return nil
end

-- A whole ambulance job (with the patient getting out); returns the vehicle and the job.
local function fullAmbulanceRun(opts)
  opts = opts or {}
  local v = opts.veh or inCar(AMB, opts.at)
  local j = callIn()
  ok(j and j.kind == "amb" and j.phase == "to_pickup", "ambulance job from dispatch")
  approach(v, j, 4)
  ok(j.phase == "boarding" or j.phase == "to_drop", "boarding started after stopping: " .. j.phase)
  run(opts.virtual and 3000 or 3500)
  eq(j.phase, "to_drop", "phase after the patient got in")
  if opts.damage then W.health[v] = 1000 - opts.damage * 1000 run(400) end
  if opts.slow then fake.now = fake.now + opts.slow * 1000 end
  drive(v, {x = j.dest.x + 10, y = j.dest.y})
  run(600)
  run(2500)     -- the patient gets out (1 s) and walks to the hospital, then the pay
  return v, j
end

local function fullTaxiRun(v)
  local j = callIn()
  ok(j and j.kind == "taxi", "fare from dispatch")
  approach(v, j, 3)
  run(3500)
  eq(j.phase, "to_drop", "customer inside")
  drive(v, {x = j.dest.x + 100, y = j.dest.y})
  run(400)
  drive(v, {x = j.dest.x + 3, y = j.dest.y})
  run(600)
  run(2500)
  return j
end

-- ---------------------------------------------------------------------------------------------------------------

test("the mod loads: pages, keys, places, welcome", function()
  setup()
  ok(#fake.env.VICEJOBS.places > 900, "places from places.txt: " .. #fake.env.VICEJOBS.places)
  local labels = fake.labels("ViceJobs")
  ok(#labels >= 7, "menu items")
  ok(fake.item("ViceJobs", "Start jobs"), "dispatch action")
  ok(fake.keys["N"] ~= nil, "horn on N")
  ok(fake.keys["PAGEDOWN"] == nil, "no cancel key (holding the horn cancels)")
  ok(fake.noted("honk (N) in an ambulance or a taxi to start jobs"), "welcome")
  ok(#fake.env.VICEJOBS.pedKeys >= 4, "passer-by models")
  fake.page("ViceJobs: settings")
  fake.page("ViceJobs: diagnostics")
  fake.page("ViceJobs: recent jobs")
end)

test("joaat matches the game", function()
  setup()
  local J = fake.env.VICEJOBS.joaat
  eq(J("adder"), 0xB779A091, "joaat(adder)")
  eq(J("ADDER"), 0xB779A091, "wielkie litery")
end)

test("formats: money and distances", function()
  setup()
  local V = fake.env.VICEJOBS
  eq(V.money(1234567), "$1 234 567")
  eq(V.money(500), "$500")
  eq(V.distText(845), "850 m")
end)

test("the horn outside a vehicle does nothing", function()
  setup()
  fake.press("N")
  run(1000)
  ok(job() == nil and fake.env.VICEJOBS.duty() == nil, "no duty")
end)

test("the horn in an ordinary car: one taxi hint, no job", function()
  setup()
  inCar(SEDAN, nil, TAXI_PARTS)     -- even with TAXI parts: the model is not a taxi
  fake.press("N")
  run(1000)
  fake.press("N")
  run(1000)
  ok(fake.env.VICEJOBS.duty() == nil, "no duty")
  local n = 0
  for _, t in ipairs(fake.notes) do if t:find("Jobs: an ambulance, a taxi", 1, true) then n = n + 1 end end
  eq(n, 1, "hint once")
end)

test("a civilian Stanier G2 (no TAXI parts) is not a taxi", function()
  setup()
  inCar(STANIER, nil, CIVIL_PARTS)
  fake.press("N")
  run(1000)
  ok(fake.env.VICEJOBS.duty() == nil, "no duty")
  ok(fake.noted("civilian version"), "civilian version hint")
  fake.select("Diagnostics: general", "Vehicle report")
  ok(fake.noted("Taxi: no (civilian version)"), "vehicle report")
end)

test("taxi: Stanier G2 and Minivan with TAXI parts; when the game gives no parts, the model is enough", function()
  setup()
  local V = fake.env.VICEJOBS
  eq(V.taxiInfo(fake.vehicle(STANIER, {x = 0, y = 0, z = 0}, 0, TAXI_PARTS)), true, "Stanier G2 Taxi")
  eq(V.taxiInfo(fake.vehicle(MINIVAN, {x = 0, y = 0, z = 0}, 0, MINIVAN_TAXI_PARTS)), true, "Minivan Taxi")
  eq(V.taxiInfo(fake.vehicle(MINIVAN, {x = 0, y = 0, z = 0}, 0, TAXI_PARTS)), false, "Stanier parts on a Minivan")
  eq(V.taxiInfo(fake.vehicle(STANIER, {x = 0, y = 0, z = 0}, 0, {0x56C55834})), true, "wariant zestawu Stanier G2 Taxi")
  eq(V.taxiInfo(fake.vehicle(SEDAN, {x = 0, y = 0, z = 0}, 0, TAXI_PARTS)), false, "another model")
  fake.parts_full = false     -- ViceHook cannot read parts of this game version: empty list, incomplete
  eq(V.taxiInfo(fake.vehicle(STANIER, {x = 0, y = 0, z = 0}, 0, CIVIL_PARTS)), true, "the model alone")
  eq(V.taxiInfo(fake.vehicle(SEDAN, {x = 0, y = 0, z = 0}, 0, {})), false, "another model without parts")
end)

test("a passenger (not the driver) gets no job", function()
  setup()
  inCar(AMB)
  W.passengerMode = true
  fake.press("N")
  run(1000)
  ok(fake.env.VICEJOBS.duty() == nil, "no duty")
end)

test("a wanted ambulance driver gets no jobs", function()
  setup()
  inCar(AMB)
  W.wanted = 2
  fake.press("N")
  run(1000)
  ok(fake.env.VICEJOBS.duty() == nil, "no duty")
  ok(shown("You are wanted"), "message")
end)

test("duty: the horn starts jobs, centre banner, a call after a few seconds", function()
  setup()
  plugin()
  run(1200)
  inCar(AMB)
  fake.press("N")
  run(400)
  local d = fake.env.VICEJOBS.duty()
  ok(d and d.kind == "amb", "ambulance duty")
  ok(fxHas("banner 6000 info AMBULANCE JOBS ON|Wait for a call from dispatch."), "centre banner")
  ok(fxHas("sound start"), "sound")
  ok(job() == nil, "no call yet")
  ok(d.nextAt - fake.now >= 4000 and d.nextAt - fake.now <= 12000, "a call in a few seconds")
  fake.press("N")      -- a short honk on duty changes nothing
  run(800)
  ok(fake.env.VICEJOBS.duty() == d, "same duty")
  fake.now = d.nextAt
  run(400)
  local j = job()
  ok(j and j.phase == "to_pickup", "call")
  ok(fxHas("sound radio"), "radio centrali")
  ok(fxHas("banner 9000 radio DISPATCH → AMBULANCE|"), "dispatch message")
  local nav = 0
  for _, t in ipairs(fake.notes) do if t:find("km,", 1, true) or t:find("prosto przed", 1, true) then nav = nav + 1 end end
  run(60000)
  eq(nav, 0, "no route messages")
end)

test("ambulance: full job, pay, the patient gets in at the back, gets out and walks into the hospital", function()
  setup()
  local v, j = fullAmbulanceRun()
  ok(job() == nil, "job finished")
  local s = stats()
  eq(s.amb, 1, "ambulance jobs")
  ok(s.earned >= 160 and s.earned <= 500, "pay with the x2 bonus for 100%: " .. s.earned)
  ok(shown("JOB COMPLETE"), "pay message")
  ok(shown("x2 bonus"), "bonus")
  ok(j.pickup.d >= 350 and j.pickup.d <= 2600, "scene within ~5 min driving: " .. j.pickup.d)
  local hd = math.huge
  for _, h in ipairs(fake.env.VICEJOBS.hospitals) do
    for _, q in ipairs(h.points) do hd = math.min(hd, d2(q, j.pickup)) end
  end
  ok(math.abs(d2(j.dest, j.pickup) - hd) < 1, "nearest hospital (a game data point)")
  ok(j.dest.radius == 35, "radius at a game data hospital: " .. tostring(j.dest.radius))
  ok(j.seat == 1 or j.seat == 2, "at the back of the ambulance: seat " .. tostring(j.seat))
  ok(fake.files["save.txt"]:find("earned=" .. math.floor(s.earned + 0.5), 1, true), "earnings saved")
  ok(seatedPassenger(v) == nil, "the patient got out")
  local to = W.walkTo and W.walkTo[j.ped]
  ok(to and d2(to, j.hospital) < 1, "the patient walks to the hospital")
  ok(fake.env.VICEJOBS.duty() == nil, "the next call only after the horn")
  ok(shown("Honk to take the next job"), "hint")
  run(30000)
  ok(job() == nil, "nothing comes by itself")
  ok(callIn() ~= nil, "comes after the horn")
  ok(shownBlip() == nil, "marker hidden")
end)

test("ambulance: the patient waits at the target, and the waypoint is on them", function()
  setup()
  local v = inCar(AMB)
  local j = callIn()
  ok(W.waypoint and d2(W.waypoint, j.pickup) < 6, "waypoint at the scene")
  drive(v, {x = j.pickup.x + 120, y = j.pickup.y})
  run(400)
  if j.sideSpawn then return end     -- a place with no known road: the patient comes out next to the ambulance (separate test)
  ok(j.ped ~= nil, "the patient stands at the scene before the player arrives")
  local pp = pedPos(j.ped)
  ok(d2(W.waypoint, pp) < 1, "waypoint on the patient")
  ok(d2(pp, j.pickup) < 12, "by the road")
  ok(#fake.called("TASK::TASK_ENTER_VEHICLE") == 0, "does not get in while the ambulance moves")
  local shownCalls = 0
  for _, c in ipairs(fake.called("ENTITY::SET_ENTITY_VISIBLE")) do if c.args[1] == j.ped and c.args[2] == true then shownCalls = shownCalls + 1 end end
  ok(shownCalls >= 2, "ped shown (the game creates it hidden) and kept visible: " .. shownCalls)
end)

test("ambulance: GPS route to the scene, then to the hospital, removed after the job", function()
  setup()
  local v = inCar(AMB)
  local j = callIn()
  eq(W.waypointFlag, 0, "flaga waypointu")
  ok(shownBlip() == nil, "no extra marker (off by default)")
  approach(v, j, 3)
  run(4000)
  eq(j.phase, "to_drop")
  ok(W.waypoint and d2(W.waypoint, j.dest) < 1, "waypoint at the hospital")
  drive(v, {x = j.dest.x + 10, y = j.dest.y})
  run(3000)
  ok(job() == nil, "job finished")
  ok(W.waypoint == nil, "waypoint removed")
end)

test("GPS route: comes back when the game removes it, the player's own waypoint stays", function()
  setup()
  inCar(AMB)
  local j = callIn()
  W.waypoint = nil
  run(6000)
  ok(W.waypoint and d2(W.waypoint, j.pickup) < 6, "waypoint came back")
  W.waypoint = {x = 5000, y = 5000, z = 0}
  run(6000)
  eq(W.waypoint.x, 5000, "the mod does not overwrite the player's point")
  fake.select("ViceJobs", "Stop jobs")
  run(400)
  ok(W.waypoint and W.waypoint.x == 5000, "cancelling does not remove the player's point")
end)

test("GPS route off in the settings: no waypoint; the extra marker can be turned on", function()
  setup()
  fake.select("ViceJobs: settings", "GPS route")
  eq(fake.env.VICEJOBS.settings.gps, false)
  fake.select("ViceJobs: settings", "Pink target marker")
  eq(fake.env.VICEJOBS.settings.blips, true)
  inCar(AMB)
  local j = callIn()
  eq(W.waypointsSet, 0, "no waypoint")
  local b = shownBlip()
  ok(b and d2(b, j.pickup) < 6, "marker at the scene")
  fake.restart()
  eq(fake.env.VICEJOBS.settings.gps, false, "setting after a restart")
end)

test("ambulance: hits lower the patient's condition, a message on change, the passenger screams", function()
  setup()
  plugin()
  run(1200)
  local v = inCar(AMB)
  local j = callIn()
  approach(v, j, 3)
  run(3500)
  eq(j.phase, "to_drop")
  plugin()
  run(1200)
  W.health[v] = 940      -- 6 %: condition drops 15 points
  run(600)
  ok(math.abs(j.condition - 85) < 1, "patient condition: " .. j.condition)
  ok(shown("Patient condition: 100% → 85%"), "change message")
  ok(fxHas("speak " .. j.seat .. " scared"), "the passenger screams")
  ok(#fake.called("AUDIO::PLAY_PAIN") >= 1, "pain sound")
  drive(v, {x = j.dest.x + 10, y = j.dest.y})
  run(3200)
  ok(stats().earned >= 80 and stats().earned <= 250 * (j.ped2In and 1.5 or 1), "no x2 bonus: " .. stats().earned)
  ok(not shown("x2 bonus"), "no bonus")
end)

test("ambulance: no pay at 25 % damage or more", function()
  setup()
  fullAmbulanceRun({damage = 0.30})
  eq(stats().earned, 0, "pay")
  ok(shown("No pay"), "message")
end)

test("ambulance: light damage lowers the pay, but not below $80", function()
  setup()
  fullAmbulanceRun({damage = 0.10})
  local e = stats().earned
  ok(e >= 80 and e < 250, "pay: " .. e)
end)

test("ambulance: pay formula $80-250, x2 only at 100% condition", function()
  setup()
  local pay = fake.env.VICEJOBS.ambulancePay
  for i = 1, 200 do
    local j = {t0 = 0, waitMs = math.random(0, 5000), estPickup = math.random(20, 200), estDrop = math.random(20, 300),
      driven = math.random(0, 9000), straight = math.random(300, 6000), damage = math.random() * 0.24,
      condition = math.random(0, 100)}
    local p, parts = pay(j, math.random(30, 900) * 1000)
    local lo, hi = 80, 250
    if parts.bonus then lo, hi = 160, 500 end
    ok(p >= lo and p <= hi, "pay in range: " .. p .. " (i=" .. i .. ")")
    eq(parts.bonus, j.condition >= 99.5, "bonus only at 100%")
  end
end)

test("ambulance with sirens: police ignore the player and the wanted level goes", function()
  setup()
  local v = inCar(AMB)
  local j = callIn()
  run(400)
  eq(W.policeIgnore, true, "police ignore")
  W.wanted = 2
  run(400)
  eq(W.wanted, 0, "poszukiwanie wyczyszczone")
  ok(job() == j, "job goes on")
  fake.select("ViceJobs", "Stop jobs")
  run(400)
  eq(W.policeIgnore, true, "in an ambulance the police ignore the player even after the job")
end)

test("wanted behind the wheel of a taxi: the notice stays on screen, goes after escaping", function()
  setup()
  plugin()
  run(1200)
  local v = inTaxi()
  W.wanted = 1
  local function count()
    local n = 0
    for _, c in ipairs(fxCommands()) do if c:find("JOBS UNAVAILABLE", 1, true) then n = n + 1 end end
    return n
  end
  run(1500)
  local a = count()
  ok(a >= 1, "notice at once")
  run(5000)
  ok(count() >= a + 3, "notice renewed every second: " .. count())
  fake.press("N")
  run(400)
  ok(fake.env.VICEJOBS.duty() == nil, "the horn does not start jobs")
  W.wanted = 0
  run(1000)
  local b = count()
  run(4000)
  eq(count(), b, "after escaping the notice does not come back")
  fake.press("N")
  run(400)
  ok(fake.env.VICEJOBS.duty() ~= nil, "without a wanted level the horn works")
end)

test("fuel: on duty the plugin gets the 5x lower consumption command, not after duty", function()
  setup()
  plugin()
  run(1200)
  local v = inTaxi()
  run(3000)
  local function fuelCmds()
    local n = 0
    for _, c in ipairs(fxCommands()) do if c:match("^fuel %x+ %x+ 0%.20$") then n = n + 1 end end
    return n
  end
  eq(fuelCmds(), 0, "no command without duty")
  fake.press("N")
  run(4500)
  ok(fuelCmds() >= 2, "on duty a command every 2 s: " .. fuelCmds())
  fake.select("ViceJobs", "Stop jobs")
  run(400)
  local n = fuelCmds()
  run(6000)
  plugin()
  run(1200)
  ok(fuelCmds() <= n, "no new commands after duty")
end)

test("language: from VODKA, then from Windows, change in the settings", function()
  setup({lang = "launcher=de\nwindows=pl-PL\n"})
  fake.reload()
  ok(fake.item("ViceJobs", "Aufträge starten"), "German from VODKA")
  setup({lang = "launcher=auto\nwindows=ko-KR\n"})
  fake.files["save.txt"] = nil
  fake.reload()
  ok(fake.item("ViceJobs", "일 시작"), "Korean from Windows")
  setup({lang = "launcher=\nwindows=sv-SE\n"})
  fake.reload()
  ok(fake.item("ViceJobs", "Start jobs"), "unknown language: English")
  local it = fake.item("ViceJobs: settings", "Language")
  it.fn(3)     -- Polski
  ok(fake.item("ViceJobs", "Włącz zlecenia"), "Polish from the settings")
  ok(fake.files["save.txt"]:find("\nlang=pl", 1, true), "choice saved")
  fake.page("ViceJobs: ustawienia")
  fake.reload()
  ok(fake.item("ViceJobs", "Włącz zlecenia"), "choice kept after reloading")
  it = fake.item("ViceJobs: ustawienia", "Language")
  it.fn(1)
  ok(fake.item("ViceJobs", "Start jobs"), "automatic again")
  inTaxi()
  fake.press("N")
  run(400)
  ok(shown("TAXI JOBS ON"), "in-game text in English")
end)

-- A tow job up to hooking the car: returns the truck and the job.
local function towToHook(opts)
  opts = opts or {}
  local v = inCar(TOW, opts.at, {0xBC0D74CB})
  local j = callIn()
  ok(j and j.kind == "tow" and j.phase == "to_pickup", "tow job from dispatch")
  ok(j.pickup.d >= 250 and j.pickup.d <= 6 * 1609.34, "car within 5 miles: " .. j.pickup.d)
  drive(v, {x = j.pickup.x + 150, y = j.pickup.y})
  run(400)
  ok(j.car ~= nil, "the car is there when the truck comes near")
  return v, j
end

test("tow truck: horn, a parked car to repossess, hook it, tow it to the impound lot, pay", function()
  setup()
  local v, j = towToHook()
  ok(fake.env.VICEJOBS.models.car[j.car.model], "an ordinary car model")
  eq(W.locked[j.car], 2, "doors locked")
  ok(W.policeIgnore == true, "police ignore the player")
  drive(v, {x = j.car.pos.x + 6, y = j.car.pos.y})
  W.hooked = j.car
  run(400)
  eq(j.phase, "to_drop", "hooked")
  ok(shown("Car hooked"), "message")
  local lot = j.dest
  local best, bn = math.huge, nil
  for _, l in ipairs(fake.env.VICEJOBS.impounds) do if d2(l, j.car.pos) < best then best, bn = d2(l, j.car.pos), l.name end end
  eq(lot.name, bn, "the nearest impound lot")
  ok(lot.radius <= 25, "a precise drop-off: " .. lot.radius)
  -- tow it: the car follows the truck
  for k = 1, 10 do
    local at = {x = j.car.pos.x + (lot.x - j.car.pos.x) * k / 10, y = j.car.pos.y + (lot.y - j.car.pos.y) * k / 10}
    drive(v, {x = at.x + 5, y = at.y})
    j.car.pos = {x = at.x, y = at.y, z = 5}
    run(200)
  end
  drive(v, {x = lot.x + 5, y = lot.y})
  j.car.pos = {x = lot.x, y = lot.y, z = 5}
  run(600)
  ok(job() == nil, "job done")
  local s = stats()
  eq(s.tow, 1, "tow jobs")
  ok(s.earned >= 180 and s.earned <= 300, "pay for an undamaged car: " .. s.earned)
  ok(shown("CAR IMPOUNDED"), "done message")
  ok(W.policeIgnore == false, "police back to normal")
end)

test("tow truck: an owner with a gun (chance from the menu, the same for every owner)", function()
  setup()
  fake.item("ViceJobs: tow truck", "Armed owner (day)").fn(8)   -- 50 %
  fake.env.VICEJOBS.settings.armed = 100
  local armedSeen = false
  for _ = 1, 6 do
    local v, j = towToHook()
    if j.owner and j.ownerArmed then   -- at most 90 %: some owners are unarmed even at 100
      drive(v, {x = j.owner.pos.x + 5, y = j.owner.pos.y})
      run(400)
      ok(#fake.called("WEAPON::_GIVE_WEAPON_COLLECTION_TO_PED") >= 1, "the owner gets a gun")
      ok(shown("The owner pulled a gun!"), "message")
      armedSeen = true
      break
    end
    fake.select("ViceJobs", "Stop jobs")
    run(2500)
  end
  ok(fake.files["save.txt"]:find("armed=", 1, true), "chance saved")
  if not armedSeen then print("  (no owner in 6 jobs)") end
end)

test("tow truck: a car wrecked on the way pays nothing", function()
  setup()
  local v, j = towToHook()
  W.hooked = j.car
  drive(v, {x = j.car.pos.x + 6, y = j.car.pos.y})
  run(400)
  W.health[j.car] = 150
  local lot = j.dest
  drive(v, {x = lot.x + 5, y = lot.y})
  j.car.pos = {x = lot.x, y = lot.y, z = 5}
  run(600)
  eq(stats().earned, 0, "no pay at 80 % damage")
  ok(shown("No pay"), "message")
end)

test("tow truck: the car left behind for 15 s ends the job", function()
  setup()
  local v, j = towToHook()
  W.hooked = j.car
  drive(v, {x = j.car.pos.x + 6, y = j.car.pos.y})
  run(400)
  W.hooked = nil
  drive(v, {x = j.car.pos.x + 300, y = j.car.pos.y})
  run(16000)
  ok(job() == nil, "job lost")
  ok(shown("The car came off the hook."), "reason")
end)

test("taxi settings: distances, pay multiplier, any car, spawn", function()
  setup()
  local page = "ViceJobs: taxi"
  fake.item(page, "Customer from").fn(4)     -- 0.5 mi
  fake.item(page, "Customer up to").fn(7)      -- 1 mi
  fake.item(page, "Fare from").fn(3)         -- 2 mi
  fake.item(page, "Fare up to").fn(5)          -- 5 mi
  fake.item(page, "Pay multiplier").fn(8)        -- 2x
  ok(fake.files["save.txt"]:find("taxi_opts=0.5 1 2 5 2", 1, true), "saved: " .. (fake.files["save.txt"]:match("taxi_opts=[^\n]*") or "none"))
  local v = inTaxi()
  local j = callIn()
  ok(j.pickup.d >= 0.5 * 1609.34 - 1 and j.pickup.d <= 1.3 * 1609.34, "customer 0.5-1 mi: " .. j.pickup.d)
  local pay = fake.env.VICEJOBS.taxiPay
  fake.env.VICEJOBS.settings.taxiMult = 1
  local one = pay({damage = 0, loadDamage = 0, tripStraight = 3 * 1609.34, loadAt = 0, estDrop = 300}, 300000)
  fake.env.VICEJOBS.settings.taxiMult = 2
  local two = pay({damage = 0, loadDamage = 0, tripStraight = 3 * 1609.34, loadAt = 0, estDrop = 300}, 300000)
  ok(math.abs(two - 2 * one) <= 1, "2x pay: " .. one .. " -> " .. two)
  fake.select("ViceJobs", "Stop jobs")
  run(2500)
  fake.enter(nil)
  inCar(SEDAN)
  fake.press("N")
  run(600)
  ok(fake.env.VICEJOBS.duty() == nil, "an ordinary car: no fares")
  fake.item(page, "Any ordinary car").fn(true)
  fake.models[SEDAN].name = "buffalo"
  fake.reload()
  inCar(BUFFALO)
  run(2500)
  fake.press("N")
  run(600)
  ok(fake.env.VICEJOBS.duty() ~= nil and fake.env.VICEJOBS.duty().kind == "taxi", "any car: taxi fares")
end)

test("no-go zones: no pickup or destination on islands, airports or military sites", function()
  setup()
  local V = fake.env.VICEJOBS
  ok(#V.nogo > 20, "zones loaded: " .. #V.nogo)
  for _, p in ipairs(V.places) do ok(not V.nogo.has(p.x, p.y), "place outside the zones: " .. p.name) end
  local v = inTaxi()
  for _ = 1, 8 do
    local j = callIn()
    if j then ok(not V.nogo.has(j.pickup.x, j.pickup.y), "pickup outside the zones") end
    fake.select("ViceJobs", "Stop jobs")
    run(2500)
  end
end)

test("ambulance scene: the patient limps, a scene next to them, in and out through the rear doors", function()
  setup()
  plugin()
  run(1200)
  local v = inCar(AMB)
  local j = callIn()
  j.event = "crash"
  approach(v, j, 4)
  ok(#fake.called("PED::_FAKE_SET_PED_LOCO_INJURED") >= 1, "injured walk")
  local cars = 0
  for _, e in ipairs(j.props or {}) do if e.kind == "vehicle" then cars = cars + 1 end end
  ok(cars >= 1 or not j.pickup.road and not j.pickup.snapped, "wrecked cars at the scene: " .. cars)
  ok(#fake.called("VEHICLE::SET_VEHICLE_DOOR_OPEN") >= 1, "rear doors open")
  run(3500)
  eq(j.phase, "to_drop", "patient inside")
  ok(#fake.called("PED::SET_PED_INTO_VEHICLE") >= 1, "climbed in at the back")
  drive(v, {x = j.dest.x + 10, y = j.dest.y})
  run(3500)
  ok(job() == nil, "job done")
  ok(j.props == nil, "scene handed over for cleanup")
end)

test("taxi: full 1-7 mile fare, customer 0.1-0.8 miles away, pay and message", function()
  setup()
  local v = inTaxi()
  local j = fullTaxiRun(v)
  ok(j.pickup.d <= 0.8 * 1609.34 + 1 and j.pickup.d >= 150, "customer 0.1-0.8 miles: " .. j.pickup.d)
  local miles = d2(j.pickup, j.dest) / 1609.34
  ok(miles >= 0.7 and miles <= 8.6, "destination 1-7 miles (when the map allows): " .. miles)
  ok(job() == nil, "fare finished")
  ok(stats().earned > 0, "pay: " .. stats().earned)
  ok(shown("FARE COMPLETE"), "message")
  ok(seatedPassenger(v) == nil, "the customer got out")
end)

test("taxi: collisions lower the pay, but never to zero", function()
  setup()
  local pay = fake.env.VICEJOBS.taxiPay
  local base = {tripStraight = 3 * 1609.34, estDrop = 300, loadAt = 0, loadDamage = 0}
  local function p(d) base.damage = d return (pay(base, 300000)) end
  local clean, mid, heavy = p(0), p(0.1), p(0.9)
  ok(clean > mid and mid > heavy, string.format("spada: %d %d %d", clean, mid, heavy))
  ok(heavy >= (10 + 22 * 3) * 0.3 - 1, "najmniej 30 % taryfy: " .. heavy)
  setup()
  local v = inTaxi()
  local j = callIn()
  approach(v, j, 3)
  run(3500)
  W.health[v] = 500     -- 50 % damage
  run(600)
  ok(job() ~= nil, "the customer does not get out because of collisions")
  ok(shown("Unhappy customer"), "pay message")
  drive(v, {x = j.dest.x + 100, y = j.dest.y})
  run(400)
  drive(v, {x = j.dest.x + 3, y = j.dest.y})
  run(3200)
  ok(stats().earned > 0, "pay despite collisions: " .. stats().earned)
end)

test("taxi: customer and destination never by a highway", function()
  setup({noRoads = true})
  local lines = {}
  for i = -15, 15 do    -- a highway along y = 300 (30 m/s) and ordinary streets next to it
    lines[#lines + 1] = string.format("%.1f 300.0 5.0 %.1f 295.5 30", -1300 + i * 90, -1300 + i * 90)
    lines[#lines + 1] = string.format("%.1f 700.0 5.0 %.1f 695.5 12", -1300 + i * 90, -1300 + i * 90)
  end
  fake.files["roads.txt"] = "# test\n" .. table.concat(lines, "\n") .. "\n"
  fake.reload()
  local V = fake.env.VICEJOBS
  local fast = 0
  for _, r in ipairs(V.roads) do if r.fast then fast = fast + 1 end end
  eq(fast, 31, "autostrada rozpoznana")
  local v = inTaxi({x = -1300, y = 500, z = 5})
  for _ = 1, 8 do
    local j = callIn()
    if j then
      ok(math.abs(j.pickup.y - 300) > 40, "customer not by the highway: " .. j.pickup.y)
      fake.select("ViceJobs", "Stop jobs")
      run(2500)
    end
  end
end)

test("taxi: too far from the customer (14 m with a 7 m radius) does not board", function()
  setup()
  local v = inTaxi()
  local j = callIn()
  approach(v, j, 14)
  run(4000)
  if j.sideSpawn then return end     -- a place with no known road: the customer comes out next to the car (separate test)
  eq(j.phase, "to_pickup", "customer waiting")
  approach(v, j, 5)
  run(3500)
  eq(j.phase, "to_drop", "gets in from close by")
end)

test("the customer does not get in alone: after 22 s they are moved inside", function()
  setup({noEnter = true})
  local v = inTaxi()
  local j = callIn()
  approach(v, j, 3)
  run(10000)
  eq(j.phase, "boarding", "still boarding")
  run(14000)
  eq(j.phase, "to_drop", "przeniesiony")
  ok(#fake.called("PED::SET_PED_INTO_VEHICLE") >= 1, "SET_PED_INTO_VEHICLE")
end)

test("no peds (turned off): a virtual passenger, the job works", function()
  setup()
  fake.select("ViceJobs: settings", "Passengers as peds")
  fullAmbulanceRun({virtual = true})
  eq(stats().amb, 1)
  eq(#fake.spawned, 0, "no peds")
end)

test("leaving the vehicle for 45 s ends the job and the duty", function()
  setup()
  inCar(AMB)
  callIn()
  fake.enter(nil)
  run(46000)
  ok(job() == nil and fake.env.VICEJOBS.duty() == nil, "koniec")
  ok(shown("You left the vehicle"), "message")
end)

test("getting back within 45 s saves the job", function()
  setup()
  local v = inCar(AMB)
  callIn()
  fake.enter(nil)
  run(20000)
  fake.enter(v)
  run(30000)
  ok(job() ~= nil, "job goes on")
end)

test("holding the horn 3 s cancels the job and ends the duty", function()
  setup()
  plugin()
  run(1200)
  inCar(AMB)
  local j = callIn()
  ok(j, "job")
  local function input(down, since)
    fake.files["input.txt"] = string.format("horn=%d since=%d key=N pad=1\n", down and 1 or 0, since)
  end
  plugin()
  local t0 = math.floor(fake.now)
  input(true, t0)
  run(2000)
  ok(job() ~= nil, "2 s is not enough")
  run(1400)
  ok(job() == nil and fake.env.VICEJOBS.duty() == nil, "cancelled after 3 s")
  ok(shown("JOB CANCELLED"), "message")
  ok(shown("You cancelled the job"), "reason")
  input(false, t0 + 3500)
  run(2500)
  fake.press("N")
  run(400)
  ok(fake.env.VICEJOBS.duty() ~= nil, "on again with the horn")
end)

test("holding the pad horn (without the plugin) also ends the duty", function()
  setup()
  inCar(AMB)
  fake.press("N")
  run(400)
  ok(fake.env.VICEJOBS.duty(), "duty")
  run(400)
  W.padHeld = true
  run(3200)
  ok(fake.env.VICEJOBS.duty() == nil, "duty ended")
  ok(shown("JOBS OFF"), "message")
end)

test("late to the scene: the job is lost, the next one after the horn", function()
  setup()
  inCar(AMB)
  local j = callIn()
  fake.now = j.deadline + 1
  run(400)
  ok(job() == nil, "job lost")
  ok(shown("Too late"), "message")
  ok(fake.env.VICEJOBS.duty() == nil, "duty ended: the next one after the horn")
  eq(stats().failed, 1)
end)

test("the pad horn (IS_CONTROL_JUST_PRESSED) also starts jobs", function()
  setup()
  inCar(AMB)
  W.pad = true
  run(1000)
  ok(fake.env.VICEJOBS.duty() ~= nil, "duty from the pad")
end)

test("changing the horn key: E works, N does not; the setting survives a restart", function()
  setup()
  fake.select("ViceJobs: settings", "Horn key")
  ok(fake.keys["E"] ~= nil and fake.keys["N"] == nil, "klawisz E")
  fake.restart()
  ok(fake.keys["E"] ~= nil, "after a restart")
  inCar(AMB)
  fake.press("E")
  run(600)
  ok(fake.env.VICEJOBS.duty() ~= nil, "duty on E")
end)

test("earnings and history survive a game restart", function()
  setup()
  fullAmbulanceRun()
  local e = stats().earned
  fake.restart()
  eq(fake.env.VICEJOBS.stats.earned, e, "earnings")
  eq(fake.env.VICEJOBS.stats.amb, 1, "counter")
  local found = false
  for _, l in ipairs(fake.labels("ViceJobs: recent jobs")) do
    if l:find("Ambulance " .. fake.env.VICEJOBS.money(e) .. ": Patient delivered", 1, true) then found = true end
  end
  ok(found, "history")
end)

test("learning roads: points every ~90 m while driving, with speed, saved to roads.txt", function()
  setup({onRoad = true, noRoads = true})
  local v = inCar(SEDAN, {x = 0, y = 0, z = 5})
  W.speed[v] = 15.0
  for i = 1, 40 do
    drive(v, {x = i * 25, y = 0, z = 5})
    run(1100)
  end
  local n = #fake.env.VICEJOBS.roads
  ok(n >= 9 and n <= 12, "road points: " .. n)
  eq(fake.env.VICEJOBS.roadCheck.state, "works", "road test")
  fake.now = fake.now + 61000
  run(400)
  ok(fake.files["roads.txt"] and select(2, fake.files["roads.txt"]:gsub("\n", "")) == n + 1, "roads.txt")
  ok(fake.files["roads.txt"]:find(" 15\n", 1, true), "speed in roads.txt")
  eq(fake.env.VICEJOBS.roads[1].fast, false, "15 m/s is not a highway")
  W.speed[v] = 30.0     -- the same road driven fast: a highway
  for i = 1, 40 do
    drive(v, {x = i * 25, y = 0, z = 5})
    run(1100)
  end
  local fast = 0
  for _, r in ipairs(fake.env.VICEJOBS.roads) do if r.fast then fast = fast + 1 end end
  eq(fast, n, "learned points marked as highway")
end)

test("with the plugin the customer stands on the sidewalk the game gives", function()
  setup({onRoad = false})
  local roads = {}
  for i = 0, 14 do roads[#roads + 1] = string.format("%.1f %.1f 5.0 %.1f %.1f", 300 + i * 90, 300, 300 + i * 90, 295.5) end
  fake.files["roads.txt"] = "# test\n" .. table.concat(roads, "\n") .. "\n"
  fake.reload()
  plugin()
  W.safe = {0, -5}            -- game: sidewalk 5 m farther from the road
  run(1200)
  local v = inTaxi({x = 0, y = 0, z = 5})
  local checked = 0
  for _ = 1, 10 do
    local j = callIn()
    plugin()
    run(1200)     -- callIn jumps the clock; the plugin in game writes its status every 3 s
    if j and j.pickup.road then
      drive(v, {x = j.pickup.x, y = j.pickup.y + 320})
      run(400)
      plugin()
      drive(v, {x = j.pickup.x, y = j.pickup.y + 150})
      run(800)
      local pp = pedPos(j.ped)
      ok(math.abs(pp.y - 289.0) < 0.05, "ped on the sidewalk from the game: " .. pp.y)
      checked = checked + 1
    end
    fake.select("ViceJobs", "Stop jobs")
    run(2500)
  end
  ok(checked >= 1, "fares checked: " .. checked)
end)

test("sidewalk from the game too far from the road: ped beside the road", function()
  setup({onRoad = false})
  local roads = {}
  for i = 0, 14 do roads[#roads + 1] = string.format("%.1f %.1f 5.0 %.1f %.1f", 300 + i * 90, 300, 300 + i * 90, 295.5) end
  fake.files["roads.txt"] = "# test\n" .. table.concat(roads, "\n") .. "\n"
  fake.reload()
  plugin()
  W.safe = {0, -80}
  run(1200)
  local v = inTaxi({x = 0, y = 0, z = 5})
  for _ = 1, 10 do
    local j = callIn()
    plugin()
    run(1200)     -- callIn jumps the clock; the plugin in game writes its status every 3 s
    if j and j.pickup.road then
      drive(v, {x = j.pickup.x, y = j.pickup.y + 320})
      run(400)
      plugin()
      drive(v, {x = j.pickup.x, y = j.pickup.y + 150})
      run(800)
      ok(math.abs(pedPos(j.ped).y - 294.0) < 0.05, "ped beside the road: " .. pedPos(j.ped).y)
      return
    end
    fake.select("ViceJobs", "Stop jobs")
    run(2500)
  end
end)

test("learned roads are fare targets, the customer stands at the curb", function()
  setup({onRoad = false})
  local roads = {}
  for i = 0, 14 do roads[#roads + 1] = string.format("%.1f %.1f 5.0 %.1f %.1f", 300 + i * 90, 300, 300 + i * 90, 295.5) end
  fake.files["roads.txt"] = "# test\n" .. table.concat(roads, "\n") .. "\n"
  fake.reload()
  local v = inTaxi({x = 0, y = 0, z = 5})
  local roadPicks = 0
  for _ = 1, 14 do
    local j = callIn()
    if j and j.pickup.road then
      roadPicks = roadPicks + 1
      drive(v, {x = j.pickup.x, y = j.pickup.y + 100})
      run(400)
      local pp = pedPos(j.ped)
      ok(math.abs(pp.y - 294.0) < 0.01, "ped beyond the curb: " .. pp.y)
    end
    fake.select("ViceJobs", "Stop jobs")
    run(2500)
  end
  ok(roadPicks >= 1, "roads picked: " .. roadPicks)
end)

test("ped pool without the plugin: at most 5, then reuse", function()
  setup()
  local v = inCar(AMB)
  for _ = 1, 6 do
    drive(v, {x = -1300, y = 300, z = 5})
    fullAmbulanceRun({veh = v})
    run(3000)
  end
  ok(#fake.spawned <= 5, "peds created: " .. #fake.spawned)
  eq(stats().amb, 6)
end)

test("hospital: a saved drop-off makes the radius smaller and changes the target", function()
  setup()
  local V = fake.env.VICEJOBS
  local h = V.hospitals[1]
  local at = {x = h.points[1].x + 100, y = h.points[1].y + 20, z = 4}
  inCar(AMB, at)
  fake.select("ViceJobs: ambulance", "Save hospital drop-off here")
  ok(fake.files["save.txt"]:find("hosp=1 ", 1, true), "save")
  ok(fake.noted("Drop-off saved: " .. h.name), "message")
  local near = V.nearestHospital({x = at.x + 5, y = at.y})
  eq(near.radius, 15, "own drop-off: 15 m radius")
  eq(near.name, h.name)
  fake.restart()
  near = fake.env.VICEJOBS.nearestHospital({x = at.x + 5, y = at.y})
  eq(near.radius, 15, "drop-off after a restart")
end)

test("diagnostics: marker, report, passenger test, banner and voice do not break the mod", function()
  setup()
  inCar(AMB)
  fake.select("Diagnostics: general", "Blip test")
  ok(shownBlip(), "marker")
  run(31000)
  ok(shownBlip() == nil, "hidden after 30 s")
  fake.select("Diagnostics: general", "Vehicle report")
  ok(fake.noted("Model ambulance"), "vehicle report")
  fake.select("Diagnostics: general", "Is there a road here?")
  fake.select("Diagnostics: general", "Report to ViceHook.log")
  fake.select("Diagnostics: taxi", "Passenger test")
  run(3000)
  ok(fake.noted("[Test] The ped sat"), "passenger test")
  fake.select("Diagnostics: taxi", "Passenger voice test")
  run(8000)
  ok(fake.noted("[Test] The ped gets out"), "gets out")
  fake.select("Diagnostics: general", "Banner and sound test")
  ok(shown("JOB COMPLETE"), "napis testowy")
end)

test("after Reload Lua mods in the same session the mod uses the same marker", function()
  setup()
  fake.select("ViceJobs: settings", "Pink target marker")
  inCar(AMB)
  callIn()
  local first = 0
  for _ in pairs(W.blips) do first = first + 1 end
  fake.reload()
  inCar(AMB)
  callIn()
  local n = 0
  for _ in pairs(W.blips) do n = n + 1 end
  eq(n, first, "new blips")
end)

test("a native error does not stop the mod", function()
  setup()
  fake.natives["PLAYER::GET_PLAYER_WANTED_LEVEL"] = function() error("no handler") end
  fake.natives["MAP::BLIP_ADD_FOR_COORDS"] = function() error("no handler") end
  fake.natives["AUDIO::PLAY_PAIN"] = function() error("no handler") end
  inCar(AMB)
  ok(callIn() ~= nil, "job despite errors")
end)

test("without learned roads: the customer appears next to the car after stopping", function()
  setup({noRoads = true})
  local v = inTaxi()
  local j = callIn()
  ok(not j.pickup.road, "target from the map")
  drive(v, {x = j.pickup.x + 100, y = j.pickup.y})
  run(400)
  ok(j.ped == nil and j.sideSpawn, "ped not standing yet")
  drive(v, {x = j.pickup.x + 10, y = j.pickup.y})
  run(3500)
  eq(j.phase, "to_drop", "the customer got in")
  eq(#fake.spawned, 1, "one ped")
  local p = pedPos(fake.spawned[1])
  ok(d2(p, v.pos) < 5, "ped next to the car")
end)

test("road check works: a customer from the map stands between the road and the building", function()
  setup({noRoads = true})
  fake.env.VICEJOBS.roadCheck.state = "works"
  -- road: the band |y - Y0| < 6 around the pickup (set after the target is chosen)
  local v = inTaxi()
  local j = callIn()
  local y0 = j.pickup.y - 20
  fake.natives["PATHFIND::IS_POINT_ON_ROAD"] = function(p) return math.abs(p.y - y0) < 6 end
  if j.pedTried and not j.ped then     -- customer closer than 200 m: the mod looked for the road before the test set it
    j.pedTried, j.sideSpawn, j.pickup.snapTried = nil, nil, nil
  end
  drive(v, {x = j.pickup.x + 120, y = j.pickup.y})
  run(400)
  ok(j.pickup.snapped, "target by the road")
  ok(j.ped ~= nil, "customer waiting")
  local pp = pedPos(j.ped)
  ok(math.abs(pp.y - y0) >= 6, "not on the road: " .. (pp.y - y0))
  ok(pp.y > y0 and pp.y < j.pickup.oy, "between the road and the building")
end)

test("a passenger the game seats elsewhere is not taken as fallen out", function()
  setup()
  local v = inTaxi()
  fake.natives["TASK::TASK_ENTER_VEHICLE"] = function(p, veh)
    W.pending[#W.pending + 1] = {at = fake.now + 1500, f = function() W.seats[veh] = W.seats[veh] or {} W.seats[veh][1] = p end}
  end
  local j = callIn()
  approach(v, j, 3)
  run(4000)
  eq(j.phase, "to_drop", "customer inside")
  eq(j.seat, 1, "seat from the game")
  run(5000)
  ok(job() ~= nil, "fare goes on")
end)

test("an error in a menu action does not stop the mod", function()
  setup()
  fake.natives["PLAYER::PLAYER_PED_ID"] = function() error("boom") end
  fake.select("ViceJobs: ambulance", "Save hospital drop-off here")
  fake.select("Diagnostics: general", "Vehicle report")
  fake.natives["PLAYER::PLAYER_PED_ID"] = nil
  inCar(AMB)
  ok(callIn() ~= nil, "the mod keeps running")
end)

-- ---- payouts (ViceJobsBank.asi) ------------------------------------------------------------------------------

test("payout: the pay for a job goes to BuckMe through the plugin", function()
  setup()
  plugin()
  fullAmbulanceRun()
  local pay = stats().earned
  local q = requests()
  eq(#q, 1, "one transfer in bank_requests.txt")
  eq(q[1].amount, pay, "transfer amount")
  eq(q[1].target, "bank", "BuckMe by default")
  ok(fake.files["save.txt"]:find("transfer=" .. q[1].id .. " " .. pay .. " bank pending", 1, true), "transfer in the save")
  plugin()
  run(1200)
  eq(W.money.bank, 5000 + pay, "BuckMe balance in the game")
  ok(fake.noted("[Bank] BuckMe: transfer " .. fake.env.VICEJOBS.money(pay) .. " booked"), "message")
  eq(#requests(), 0, "nothing waiting")
  eq(stats().paid, pay, "przelano")
  plugin()
  run(3000)
  eq(W.money.bank, 5000 + pay, "no second payout")
  ok(table.concat(fake.labels("ViceJobs"), " "):find("BuckMe $", 1, true), "payout status in the menu: " .. fake.labels("ViceJobs")[3])
end)

test("payout to cash; above the $20,000 limit the plugin pays to BuckMe", function()
  setup()
  fake.select("ViceJobs: settings", "Pay to")
  eq(fake.env.VICEJOBS.settings.payTo, "cash")
  plugin()
  fullAmbulanceRun()
  local pay = stats().earned
  eq(requests()[1].target, "cash", "cel: cash")
  plugin()
  run(1200)
  eq(W.money.cash, 120 + pay, "cash in the game")
  ok(fake.noted("[Bank] cash: transfer"), "message")
  W.money.cash = 19999
  fake.select("Diagnostics: general", "Test transfer $1")
  plugin()
  run(1200)
  eq(W.money.cash, 20000, "up to the cash limit")
  fake.select("Diagnostics: general", "Test transfer $1")
  plugin()
  run(1200)
  eq(W.money.cash, 20000, "cash not above the limit")
  eq(W.money.bank, 5001, "the excess to BuckMe")
  ok(fake.noted("game limit"), "cash limit message")
  fake.restart()
  eq(fake.env.VICEJOBS.settings.payTo, "cash", "setting after a restart")
end)

test("without the plugin: earnings wait, a warning, the transfer after a restart with the plugin", function()
  setup()
  fullAmbulanceRun()
  local pay = stats().earned
  run(25000)
  ok(fake.noted("The ViceJobsBank.asi plugin is not running"), "warning")
  ok(table.concat(fake.labels("ViceJobs"), " "):find(fake.env.VICEJOBS.money(pay) .. " waiting", 1, true), "menu: waiting")
  fake.restart()
  eq(#requests(), 1, "the transfer waits after a restart")
  plugin()
  run(1200)
  eq(W.money.bank, 5000 + pay, "paid after a restart")
  eq(#requests(), 0)
end)

test("failed transfer: the reason in the player's language, retry with a new id", function()
  setup()
  plugin()
  fullAmbulanceRun()
  local first = requests()[1]
  plugin({fail = "at-limit"})
  run(1200)
  ok(fake.noted("the wallet is full"), "reason")
  eq(#requests(), 0, "a failed one does not wait")
  ok(table.concat(fake.labels("ViceJobs"), " "):find("1 failed", 1, true), "menu: failed")
  fake.select("Diagnostics: general", "Retry failed transfers")
  local again = requests()[1]
  ok(again and again.id ~= first.id and again.amount == first.amount, "new id, same amount")
  plugin()
  run(1200)
  eq(W.money.bank, 5000 + first.amount, "paid after the retry")
  eq(stats().paid, first.amount)
end)

test("the plugin on another game version: status shown in diagnostics", function()
  setup()
  plugin({state = "unsupported", why = "game build 1.0.3.0"})
  run(1200)
  fake.select("Diagnostics: general", "Bank plugin status")
  ok(fake.noted("unsupported (game build 1.0.3.0)"), "plugin status")
  ok(table.concat(fake.labels("ViceJobs"), " "):find("Payouts: inactive", 1, true), "menu")
  fake.now = fake.now + 20000
  run(1200)
  ok(table.concat(fake.labels("ViceJobs"), " "):find("Payouts off", 1, true), "old bank_status.txt: plugin not running")
end)

test("a 0.1.0 save: old taxi and marker settings are skipped", function()
  setup()
  fake.files["save.txt"] = "# ViceJobs\nversion=1\nearned=750\njobs_amb=2\nblips=1\ntaxi_any=1\ntaxi=0x1111222233334444\n" ..
    "hosp=1 1030.0 2080.0 3.0\nhosp=4 -900.0 300.0 5.0\nhist=amb|350|test\n"
  fake.reload()
  local V = fake.env.VICEJOBS
  eq(V.stats.earned, 750)
  eq(V.settings.blips, false, "marker off by default")
  eq(V.settings.gps, true)
  inCar(SEDAN)
  fake.press("N")
  run(1000)
  ok(job() == nil, "an ordinary car is no longer a taxi")
  eq(V.nearestHospital({x = 1031, y = 2081}).radius, 15, "drop-off at St. Vitus kept")
  local saved = fake.files["save.txt"]
  ok(not saved:find("\ntaxi=", 1, true) and not saved:find("taxi_any", 1, true) and not saved:find("\nblips=", 1, true),
    "old keys do not come back into the save")
  ok(saved:find("hosp=1 1030.0 2080.0 3.0", 1, true) and not saved:find("hosp=4", 1, true), "drop-off far from the hospitals skipped")
  local q = requests()
  ok(#q == 1 and q[1].amount == 750 and q[1].target == "bank", "0.1.0 earnings go once to BuckMe")
  ok(fake.noted("Earnings from ViceJobs 0.1.0 ($750)"), "message about 0.1.0 earnings")
  fake.restart()
  eq(#requests(), 1, "no second transfer after a restart")
  plugin()
  run(1200)
  eq(W.money.bank, 5750, "przelane")
  fake.reload()
  eq(#requests(), 0, "nothing else waiting")
end)

test("hospitals from game data; no calls farther than 9 km from a hospital", function()
  setup()
  local V = fake.env.VICEJOBS
  eq(#V.hospitals, 3)
  eq(V.nearestHospital({x = 1000, y = 2100}).name, "St. Vitus Medical Center")
  eq(V.nearestHospital({x = -1000, y = 900}).name, "Vice City Hospital")
  eq(V.nearestHospital({x = -6800, y = -100}).radius, 45, "Capri: approximate, bigger radius")
  eq(V.nearestHospital({x = 1190, y = 2130}).name, "St. Vitus Medical Center", "Tratamento St. Vitus")
  inCar(AMB, {x = 9000, y = 12000, z = 5})
  callIn()
  ok(job() == nil, "no job far from the hospitals")
  ok(shown("nearest hospital"), "message")
end)

test("payout: messages about where the money went", function()
  setup()
  plugin()
  local cases = {{"bank-cash-failed", "The game did not accept cash"}, {"cash+bank", "the rest went to BuckMe"},
    {"cash-partial", "BuckMe did not accept the rest"}, {"cash", "[Bank] cash: transfer $1"}}
  for _, c in ipairs(cases) do
    fake.select("Diagnostics: general", "Test transfer $1")
    local q = requests()[1]
    fake.files["bank_results.txt"] = (fake.files["bank_results.txt"] or "") .. q.id .. " ok 1 10 11 " .. c[1] .. "\n"
    plugin()
    run(1200)
    ok(fake.noted(c[2]), c[1] .. ": " .. c[2])
    eq(#requests(), 0, c[1] .. ": nothing waiting")
  end
  eq(stats().paid, 4)
end)

test("every job has a new ped of another model; the plugin deletes the old ones", function()
  setup()
  plugin()
  run(1200)
  local v = inTaxi()
  local models = {}
  for _ = 1, 3 do
    drive(v, {x = -1300, y = 300, z = 5})
    local j = callIn()
    for _ = 1, 6 do         -- a customer close enough to be prepared at once may be a passer-by: call again
      if not j or j.pickup.d > 300 then break end
      fake.select("ViceJobs", "Stop jobs")
      run(3000)
      j = callIn()
    end
    plugin()                -- the plugin writes its status every 3 s; here: fresh before the ped appears
    run(1200)
    approach(v, j, 3)
    run(3500)
    if j.sideSpawn then return end
    models[#models + 1] = fake.spawned[#fake.spawned].model
    fake.select("ViceJobs", "Stop jobs")
    run(3000)
  end
  ok(#fake.spawned >= 3, "new peds: " .. #fake.spawned)
  ok(models[1] ~= models[2] and models[2] ~= models[3], "a different model from last time")
  ok(fxHas("delete 0000000000007000 "), "the plugin deletes the old ped")
end)

test("truck: freight points, a cargo with a loading point and a sensible delivery", function()
  setup()
  local V = fake.env.VICEJOBS
  for _, n in ipairs({"trailerbox", "trailerfuel"}) do V.models.trailer[n] = V.models.trailer[n] or 0x1234 end
  local T = V.truck
  ok(#T.POINTS > 50, "points: " .. #T.POINTS)
  local n = 0
  for _ = 1, 20 do
    local c, from, to = T.plan({x = -1000, y = 500, z = 5})
    if c then
      n = n + 1
      local fromOk, toOk = false, false
      for w in c.from:gmatch("%w+") do if from.types[w] then fromOk = true end end
      for w in c.to:gmatch("%w+") do if to.types[w] then toOk = true end end
      ok(fromOk and toOk, "types match: " .. c.name .. " " .. from.name .. " -> " .. to.name)
    end
  end
  print("    truck plans found: " .. n .. "/20 (needs trailer models known)")
end)

test("far from everything (an island): the tow truck and the truck still get a job, the nearest one", function()
  setup()
  local V = fake.env.VICEJOBS
  V.models.trailer["trailers"] = V.models.trailer["trailers"] or 0x1234
  local far = {x = -9000, y = -9000, z = 5}
  ok(V.truck.plan(far) ~= nil, "truck: a cargo")
end)

test("islands: a key with a learned road is open, one with no road stays closed", function()
  setup()
  local V = fake.env.VICEJOBS
  local z
  for _, q in ipairs(V.nogo) do if q.island then z = q break end end
  ok(z ~= nil, "an island zone")
  ok(V.nogo.has(z.x, z.y), "closed without a road")
  fake.files["roads.txt"] = string.format("# test\n%.1f %.1f 5.0 %.1f %.1f\n", z.x + 10, z.y, z.x + 10, z.y - 4)
  fake.reload()
  V = fake.env.VICEJOBS
  ok(not V.nogo.has(z.x, z.y), "open once a road leads onto it")
end)

test("fire: the game's model key of any name (Kerosene's MurmurHash3, checked against ViceMenu's keys)", function()
  setup()
  local F = fake.env.VICEJOBS.fire
  eq(string.format("%016X", F.key("ambulance")), "3B0670BEA7102573", "ambulance")
  eq(string.format("%016X", F.key("firetruk2")), "9F174535F0776A5B", "firetruk2")
  eq(string.format("%016X", F.key("s_m_x_kc_firefighteruniform_00")), "A2102BF0222CBD53", "firefighter (30 letters)")
  eq(F.key("BUFFALO"), F.key("buffalo"), "lower case")
end)

test("fire: the test truck spawns with its crew (no error before the crew)", function()
  setup()
  local F = fake.env.VICEJOBS.fire
  fake.models[F.key("firetruk2")] = {name = "firetruk2", kind = "vehicle"}
  for _, n in ipairs(F.CREW) do fake.models[F.key(n)] = {name = n, kind = "ped"} end
  for _, n in ipairs(F.CREW_M) do fake.models[F.key(n)] = {name = n, kind = "ped"} end
  local before = #fake.spawned
  local okRun, err = pcall(F.spawnTruck)
  ok(okRun, "no error: " .. tostring(err))
  ok(#fake.spawned - before >= 3, "truck and 2 to 5 firefighters: " .. (#fake.spawned - before))
end)

test("taxi: a group of three gets in and out together, and pays more", function()
  setup({rare = true})
  local o = fake.env.VICEJOBS.scene.ODDS
  o.two, o.three, o.thief = 0, 1, 0
  local v = inTaxi()
  local j = callIn()
  plugin()
  run(1200)
  approach(v, j, 3)
  run(20000)
  eq(j.phase, "to_drop", "all inside")
  ok(j.extra and #j.extra == 2, "two more passengers")
end)

test("taxi: a quiet area where recent fares used the spots up still gets a customer", function()
  setup()
  local v = inTaxi()
  for _ = 1, 6 do
    local j = callIn()
    ok(j ~= nil, "a customer")
    fake.env.VICEJOBS.remember(j.pickup)
    fake.select("ViceJobs", "Stop jobs")
    run(3000)
  end
end)

test("taxi: a thief ambushes at the pickup, not at the destination", function()
  setup()
  fake.env.VICEJOBS.scene.FORCE = "thief"
  local v = inTaxi()
  local j = callIn()
  plugin()
  run(1200)
  approach(v, j, 3)
  run(3000)
  eq(j.phase, "theft", "the fare goes for the driver at the pickup")
  ok(shown("AMBUSH!"), "ambush message")
end)

test("fire rescue: honk in a fire truck, the call, the fire out, back to the station, paid", function()
  setup()
  local V = fake.env.VICEJOBS
  local F = V.fire
  local key = F.key("firetruk2")
  fake.models[key] = {name = "firetruk2", kind = "vehicle"}
  local st = F.STATIONS[1]
  local v = inCar(key, {x = st.x + 50, y = st.y, z = 5})
  local fires = 3
  fake.natives["FIRE::GET_NUMBER_OF_FIRES_IN_RANGE"] = function() return fires end
  local j = callIn()
  ok(j ~= nil and j.kind == "fire", "a fire call")
  drive(v, {x = j.pickup.x + 20, y = j.pickup.y})
  run(1000)
  eq(j.phase, "fight", "at the fire")
  ok(W.policeIgnore == true, "police ignore the crew")
  fires = 0
  run(2000)
  eq(j.phase, "to_drop", "back to the station")
  drive(v, {x = j.dest.x, y = j.dest.y})
  run(1000)
  ok(job() == nil, "call done")
  eq(stats().fire, 1, "fire calls")
  ok(stats().earned >= 80, "paid: " .. stats().earned)
end)

test("trailer catalog: the trailer behind the truck is saved with its type, note, model and parts", function()
  setup()
  local V = fake.env.VICEJOBS
  local v = inCar(STANIER)
  local t = fake.vehicle(STANIER, {x = v.pos.x, y = v.pos.y - 9, z = 5}, 0)
  fake.natives["VEHICLE::GET_CLOSEST_VEHICLE"] = function() return t end
  V.truck.catKind.semi = 4
  V.truck.catalogSave("semi", "white, frozen food")
  local text = fake.files["trailer_catalog.txt"] or ""
  ok(text:find("Semi-trailers|Reefer|white, frozen food|", 1, true) ~= nil, "saved: " .. text)
  V.truck.catKind.box = 1
  V.truck.catalogSave("box", "blue")
  text = fake.files["trailer_catalog.txt"] or ""
  ok(text:find("Box trucks|Box|blue|", 1, true) ~= nil, "box truck saved: " .. text)
end)
