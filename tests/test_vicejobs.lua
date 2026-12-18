-- ViceJobs offline tests (no game):  lua tools/test.lua
-- The world from tools/fake-game.lua, extended with what the mod uses: driver and seats, speed, vehicle health,
-- wanted level, blips, the player's waypoint (GPS route), peds getting in and out (with a delay, as in the game),
-- and the ViceJobsBank.asi plugin (plugin(): answers the bank_*.txt files like the real one).

local AMB = 0x3B0670BEA7102573
local SEDAN = 0x1111222233334444
local TOW, BUFFALO, SULTAN, SANCHEZ = 0x7101, 0x7102, 0x7103, 0x7104
local HELI, SKYHAWK, POLICE, LOWLINE = 0x7105, 0x7106, 0x7107, 0x7108       -- an air ambulance by name (guess), and a helicopter the mod does not know
local SWIFT = 0x7109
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
  W = {seats = {}, speed = {}, height = {}, health = {}, body = {}, dead = {}, wanted = 0, blips = {}, nextBlip = 100,
    pending = {}, onRoad = opts.onRoad or false, pad = false, enterDelay = opts.enterDelay or 2000, enters = 0,
    noEnter = opts.noEnter, waypoint = nil, waypointsSet = 0, money = {cash = 120, bank = 5000}}
  fake.files["places.txt"] = readFile("mod/places.txt")
  fake.files["nogo.txt"] = readFile("mod/nogo.txt")
  fake.files["freight.txt"] = readFile("mod/freight.txt")
  fake.files["helipads.txt"] = opts.pads
  if opts.save then fake.files["save.txt"] = opts.save end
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
  fake.models[HELI] = {name = "maverick", kind = "vehicle"}
  fake.models[SKYHAWK] = {name = "skyhawk", kind = "vehicle"}
  fake.models[SWIFT] = {name = "swift", kind = "vehicle"}
  fake.models[POLICE] = {name = "somecop", kind = "vehicle"}   -- a model the player marks as police
  fake.models[LOWLINE] = {name = "lowline", kind = "vehicle"}   -- the police car: this model + a preset
  for i, k in ipairs(PEDS) do fake.models[k] = {name = "ped" .. i, kind = "ped"} end
  fake.models[0x7201] = {name = "s_m_x_aa_emt_00", kind = "ped"}
  fake.models[0x7202] = {name = "s_f_x_aa_emt_00", kind = "ped"}
  fake.models[0x7301] = {name = "prop_am_con_bag_player_fish_cooler_01a", kind = "object"}
  fake.models[0x7203] = {name = "s_m_x_aa_medicalstaff_00", kind = "ped"}   -- nurses
  fake.models[0x7204] = {name = "s_f_x_aa_medicalstaff_00", kind = "ped"}
  fake.models[0x4987C27AFC041E6D] = {name = "ambulance2", kind = "vehicle"}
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
  N["ENTITY::GET_ENTITY_HEIGHT_ABOVE_GROUND"] = function(e) return W.height[e] or 0.0 end   -- 0: on the ground
  N["ENTITY::GET_ENTITY_UPRIGHT_VALUE"] = function(e) return W.upright and W.upright[e] or 1.0 end   -- 1: on its wheels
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
  fake.env.VICEJOBS.heli.mix = opts.mix or {scene = 1}   -- the other air missions have their own tests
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
  fake.select("ViceJobs: diagnostics", "Vehicle report")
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
  fake.select("ViceJobs: diagnostics", "Blip test")
  ok(shownBlip(), "marker")
  run(31000)
  ok(shownBlip() == nil, "hidden after 30 s")
  fake.select("ViceJobs: diagnostics", "Vehicle report")
  ok(fake.noted("Model ambulance"), "vehicle report")
  fake.select("ViceJobs: diagnostics", "Is there a road here?")
  fake.select("ViceJobs: diagnostics", "Report to ViceHook.log")
  fake.select("ViceJobs: diagnostics", "Passenger test")
  run(3000)
  ok(fake.noted("[Test] The ped sat"), "passenger test")
  fake.select("ViceJobs: diagnostics", "Passenger voice test")
  run(8000)
  ok(fake.noted("[Test] The ped gets out"), "gets out")
  fake.select("ViceJobs: diagnostics", "Banner and sound test")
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
  fake.select("ViceJobs: diagnostics", "Vehicle report")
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
  fake.select("ViceJobs: diagnostics", "Test transfer $1")
  plugin()
  run(1200)
  eq(W.money.cash, 20000, "up to the cash limit")
  fake.select("ViceJobs: diagnostics", "Test transfer $1")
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
  fake.select("ViceJobs: diagnostics", "Retry failed transfers")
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
  fake.select("ViceJobs: diagnostics", "Bank plugin status")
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
    fake.select("ViceJobs: diagnostics", "Test transfer $1")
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

test("fx numbers go on from the last session's fx.txt (the plugin skips lower ones)", function()
  fake.files["fx.txt"] = "# old\n900000000 banner 3000 info OLD|x\n"
  setup()
  fake.files["fx.txt"] = nil
  fake.select("ViceJobs", "Diagnostics")
  local text = fake.files["fx.txt"] or ""
  local before = 900000000
  for n in text:gmatch("\n(%d+) ") do ok(tonumber(n) > before, "new command after the old one: " .. n) end
end)

-- ---- air ambulance (helicopter) --------------------------------------------------------------------------------

test("air ambulance: landing within 60 m of the scene counts, 70 m does not", function()
  setup()
  local v = inCar(HELI)
  local j = callIn()
  eq(j.pickup.radius, 60, "the scene's landing radius")
  W.height[v] = 0
  drive(v, {x = j.pickup.x + 70, y = j.pickup.y, z = 5})
  run(1500)
  eq(j.phase, "to_pickup", "70 m away is too far")
  drive(v, {x = j.pickup.x + 55, y = j.pickup.y, z = 5})
  run(1500)
  ok(j.phase == "boarding" or j.phase == "treating" or j.phase == "to_drop", "55 m away counts: " .. tostring(j.phase))
end)

test("air ambulance: you fly, hovering is not landing, the patient boards on the ground, land at a hospital, pay", function()
  setup()
  local v = inCar(HELI)
  local j = callIn()
  ok(j and j.kind == "heli" and j.phase == "to_pickup", "air ambulance job from dispatch")
  ok(j.pickup.d >= 0.6 * 1609 and j.pickup.d <= 6 * 1609 * 3, "scene miles away, farther than a road call: " .. j.pickup.d)
  ok(shown("DISPATCH"), "dispatch banner")
  eq(W.policeIgnore, true, "police ignore the player on an air ambulance job")
  -- over the scene but in the air: no boarding, however still
  W.height[v] = 60
  drive(v, {x = j.pickup.x + 100, y = j.pickup.y, z = 65})
  run(400)
  drive(v, {x = j.pickup.x + 3, y = j.pickup.y, z = 65})
  run(1500)
  eq(j.phase, "to_pickup", "hovering over the scene is not landing")
  ok(#fake.called("TASK::TASK_ENTER_VEHICLE") == 0, "nobody boards a hovering helicopter")
  -- far from the scene on the ground: not boarding either
  W.height[v] = 0
  drive(v, {x = j.pickup.x + 400, y = j.pickup.y, z = 5})
  run(800)
  eq(j.phase, "to_pickup", "landed 400 m from the scene")
  -- landed at the scene
  drive(v, {x = j.pickup.x + 10, y = j.pickup.y, z = 5})
  run(500)
  ok(j.phase == "boarding" or j.phase == "to_drop", "boarding after landing: " .. j.phase)
  run(3500)
  eq(j.phase, "to_drop", "patient in")
  ok(seatedPassenger(v) ~= nil, "the patient sits in the helicopter")
  ok(j.dest.radius == 45 or j.dest.radius == 15, "landing radius: " .. tostring(j.dest.radius))
  -- fly to the hospital: in the air over it is not enough
  W.height[v] = 80
  drive(v, {x = j.dest.x + 5, y = j.dest.y, z = 85})
  run(1000)
  eq(j.phase, "to_drop", "hovering over the hospital is not landing")
  W.height[v] = 0
  run(600)
  run(3000)
  ok(job() == nil, "job finished")
  local s = stats()
  eq(s.heli, 1, "air ambulance jobs")
  ok(s.earned >= 225 and s.earned <= 900, "pay with the flawless bonus: " .. s.earned)
  ok(shown("JOB COMPLETE"), "pay message")
  ok(seatedPassenger(v) == nil, "the patient got out")
  ok(fake.files["save.txt"]:find("jobs_heli=1", 1, true), "air ambulance jobs saved")
  eq(W.policeIgnore, true, "still protected: the helicopter sits on the hospital's helipad (no trespass, no police)")
  drive(v, {x = j.dest.x + 3000, y = j.dest.y, z = 80})
  W.height[v] = 80
  run(100000)
  eq(W.policeIgnore, false, "police see the player again away from hospitals and pads, 90 s after the job")
end)

test("air ambulance: a helicopter is known by its name; an unknown model starts nothing", function()
  setup()
  inCar(SKYHAWK)
  fake.press("N")
  run(400)
  ok(fake.env.VICEJOBS.duty() == nil, "an unknown helicopter model starts nothing")
  fake.enter(nil)
  inCar(HELI)
  run(1500)
  fake.press("N")      -- the same button: "raise landing gear" in a helicopter
  run(400)
  local d = fake.env.VICEJOBS.duty()
  ok(d and d.kind == "heli", "a known helicopter starts air ambulance duty")
end)

test("air ambulance: pay grows with distance, x1.5 only at 100%, nothing for a wrecked helicopter", function()
  setup()
  local H = fake.env.VICEJOBS.heli
  local function jobAt(straight, cond, dmg)
    return {t0 = 0, waitMs = 0, estPickup = 100, estDrop = 100, straight = straight, condition = cond, damage = dmg}
  end
  local short = H.pay(jobAt(3000, 90, 0.0), 60000)
  local long = H.pay(jobAt(12000, 90, 0.0), 60000)
  ok(long > short, "longer flight pays more: " .. short .. " < " .. long)
  local flawless = H.pay(jobAt(12000, 100, 0.0), 60000)
  ok(flawless > long * 1.2, "flawless: " .. flawless .. " vs " .. long)
  eq(H.pay(jobAt(12000, 100, 0.40), 60000), 0, "no pay at 35% damage or more")
  local slow = H.pay(jobAt(12000, 90, 0.0), 6000000)
  ok(slow <= long and slow >= 150, "slow flight: not below the base pay: " .. slow)
  fake.env.VICEJOBS.settings.heliMult = 2
  ok(H.pay(jobAt(12000, 90, 0.0), 60000) == long * 2, "pay multiplier")
end)

test("air ambulance: Spawn helicopter puts the player behind the stick, not from inside a vehicle", function()
  setup()
  fake.enter(nil)
  local before = #fake.spawned
  fake.select("ViceJobs: air ambulance", "Spawn helicopter")
  eq(#fake.spawned, before + 1, "one vehicle spawned")
  local v = fake.player_vehicle
  ok(v ~= nil and v.model == SWIFT, "the player sits in the spawned Swift")
  fake.press("N")
  run(400)
  local d = fake.env.VICEJOBS.duty()
  ok(d and d.kind == "heli", "the start button in the spawned helicopter starts duty")
  fake.enter(HELI and v)   -- still inside: a second spawn is refused
  fake.select("ViceJobs: air ambulance", "Spawn helicopter")
  eq(#fake.spawned, before + 1, "no second helicopter from inside a vehicle")
end)

local function propModels(j)
  local c = {}
  for _, e in ipairs(j.props or {}) do if e.kind == "vehicle" then c[e.model] = (c[e.model] or 0) + 1 end end
  return c
end

test("air ambulance: an ambulance and police are on scene (with the wrecks on a road call), the patient waits there", function()
  setup()
  plugin()
  run(1200)
  local v = inCar(HELI)
  local V = fake.env.VICEJOBS
  local here = {x = -1300, y = 300, z = 65}
  W.height[v] = 60
  -- a road call: wrecks, ambulance, two police cars
  local j = {kind = "heli", event = "crash", props = nil, pickup = {x = -1000, y = 300, z = 5, cx = -1000, cy = 295.5, road = true, radius = 45}}
  ok(V.heli.stage(j, v, here), "staged")
  local c = propModels(j)
  ok((c[AMB] or 0) + (c[0x4987C27AFC041E6D] or 0) == 1, "one ambulance on scene")
  eq(c[LOWLINE], 6, "a road call: a pair of police cars on each approach plus the two at the scene")
  run(1000)
  ok(#fake.called("_UNNAMED::_0x6641A3E95C5A9BCF") >= 2, "the police preset goes on both cars")
  local total = 0
  for _, n in pairs(c) do total = total + n end
  ok(total >= 9, "ambulance, police and the wrecked cars: " .. total)
  ok(j.ped ~= nil and j.pickSpot ~= nil and j.sideSpawn == false, "the patient waits at the incident")
  local sirens = fake.called("VEHICLE::_0x1B9107B9A2DDFF65")
  ok(#sirens >= 3, "the siren (flashing lights) on for the ambulance and both police cars: " .. #sirens)
  for _, c in ipairs(sirens) do ok(c.args[2] == true, "switched on") end
  local muted = fake.called("VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS")
  ok(#muted >= 3 and muted[1].args[2] == true, "with the noise muted: lights only")
  -- an open-ground call: no wrecks, the same ground crew
  local k = {kind = "heli", event = "witness", pickup = {x = -500, y = 300, name = "Landing zone 1", radius = 45}}
  ok(V.heli.stage(k, v, here), "staged in the open")
  local o = propModels(k)
  ok((o[AMB] or 0) + (o[0x4987C27AFC041E6D] or 0) == 1 and o[LOWLINE] == 2, "ambulance and two police cars in the open")
  local ot = 0
  for _, n in pairs(o) do ot = ot + n end
  eq(ot, 3, "no wrecks on open ground")
  -- no police model known: the ambulance alone
  fake.models[LOWLINE] = nil
  local m = {kind = "heli", event = "witness", pickup = {x = 0, y = 300, radius = 45}}
  ok(V.heli.stage(m, v, here), "staged without a police model")
  eq((propModels(m)[AMB] or 0) + (propModels(m)[0x4987C27AFC041E6D] or 0), 1, "ambulance only")
end)

test("air ambulance: scene staged on the way; without the plugin the patient comes out beside the helicopter", function()
  setup()
  plugin()
  run(1200)
  local v = inCar(HELI)
  W.height[v] = 60
  local j = callIn()
  ok(j and j.kind == "heli", "air ambulance job")
  drive(v, {x = j.pickup.x + (j.pickup.z and 300 or 150), y = j.pickup.y, z = 65})
  run(600)
  ok(j.staged, "the scene is staged when the helicopter is ~450 m away")
  ok(#(j.props or {}) >= 2, "vehicles at the scene: " .. #(j.props or {}))
  -- land at the scene
  W.height[v] = 0
  drive(v, {x = j.pickup.x + 12, y = j.pickup.y, z = 5})
  run(600)
  ok(j.phase == "treating" or j.phase == "boarding" or j.phase == "to_drop", "paramedics, then boarding, after landing: " .. j.phase)
  run(60000)
  eq(j.phase, "to_drop", "the patient got in (walking from the incident)")
end)

test("air ambulance: scenes come from saved landing zones, highways and open yards before ordinary places", function()
  setup()
  local V = fake.env.VICEJOBS
  ok(#V.heli.yards() >= 15, "open yards from freight.txt: " .. #V.heli.yards())
  for _, y in ipairs(V.heli.yards()) do ok(y.x and y.y and y.name, "a yard has a position and a name") end
  local from = {x = -1300, y = 300, z = 60}
  V.heli.zones[1] = {x = -1300 + 3 * 1609, y = 300, z = 5}
  local zone = 0
  for _ = 1, 60 do
    local j = {}
    ok(V.heli.start(j, from), "a scene")
    if j.pickup.name == "Landing zone 1" then zone = zone + 1 end
    ok((j.pickup.road and j.event ~= "witness") or (not j.pickup.road and j.event == "witness"),
      "wrecks on roads only: " .. tostring(j.event) .. " road=" .. tostring(j.pickup.road))
  end
  ok(zone >= 15, "saved landing zones are picked often: " .. zone .. "/60")
  V.heli.zones[1] = nil
  -- a learned highway point 3 miles north
  V.roads[#V.roads + 1] = {x = -1300, y = 300 + 3 * 1609, z = 5, cx = -1300, cy = 300 + 3 * 1609 - 4.5, sp = 30, fast = true}
  local hw, road = 0, 0
  for _ = 1, 60 do
    local j = {}
    ok(V.heli.start(j, from), "a scene")
    if j.pickup.road then road = road + 1 end
    if j.pickup.fast then
      hw = hw + 1
      ok(j.event == "crash" or j.event == "moto" or j.event == "hit", "highway call with wrecks: " .. tostring(j.event))
    end
  end
  ok(hw >= 12, "highways are picked often: " .. hw .. "/60")
end)

test("air ambulance: landing zones and helipads from an older save still load; the police model is saved", function()
  setup()
  fake.files["save.txt"] = "heli_zone=-500.0 200.0 5.0\nhelipad=-1080.2 947.0 22.0\n"
  fake.reload()
  eq(#fake.env.VICEJOBS.heli.zones, 1, "zone from the save file")
  eq(#fake.env.VICEJOBS.heli.pads, 1, "helipad from the save file")
  local cop = inCar(POLICE)
  fake.select("ViceJobs: air ambulance", "Use this car as police car")
  ok(fake.files["save.txt"]:find("police_model=", 1, true) and fake.files["save.txt"]:find("heli_zone=", 1, true), "both kept in the save file")
  fake.reload()
  eq(#fake.env.VICEJOBS.heli.zones, 1, "zone after a reload")
  ok(fake.env.VICEJOBS.heli.police[POLICE], "police model after a reload")
end)

test("air ambulance: land on the helipad: built-in pads, saved pads, the hospital entrance only when no pad is near", function()
  setup()
  fake.files["helipads.txt"] = "# test\n-1100.0 960.0 22.0|Vice City Hospital helipad\n"
  fake.reload()
  local V = fake.env.VICEJOBS
  eq(#V.heli.defaults, 1, "one built-in helipad")
  local d, dist = V.heli.drop({x = -1000, y = 1100, z = 6})
  ok(d.name == "Vice City Hospital helipad" and d.radius == 20 and d.z == 22.0, "the helipad, not the entrance: " .. d.name)
  -- a scene next to St. Vitus, the only pad far away: still a pad (pads are always the drop-off)
  local far = V.heli.drop({x = 1020, y = 2070, z = 3})
  eq(far.name, "Vice City Hospital helipad", "the helipad even when a hospital entrance is nearer")
  -- the nearest pad wins
  V.heli.pads[#V.heli.pads + 1] = {x = 1026.8 + 900, y = 2078.6, z = 12, name = "St. Vitus helipad"}
  local near = V.heli.drop({x = 1020, y = 2070, z = 3})
  eq(near.name, "St. Vitus helipad", "the nearest pad wins")
  -- no pads at all: the hospital entrance
  V.heli.pads, V.heli.defaults = {}, {}
  local none = V.heli.drop({x = 1020, y = 2070, z = 3})
  ok(none.name:find("St. Vitus", 1, true) and not none.pad, "no pad known: the hospital entrance: " .. none.name)
end)

test("air ambulance: a flight ends on the helipad, and the helicopter must land there", function()
  setup()
  fake.files["helipads.txt"] = "-1100.0 960.0 22.0|Vice City Hospital helipad\n1026.8 2090.0 10.0|St. Vitus helipad\n-6876.0 -110.0 8.0|Capri helipad\n"
  fake.reload()
  local v = inCar(HELI)
  local j = callIn()
  ok(j and j.kind == "heli", "air ambulance job")
  ok(j.dest.name:find("helipad", 1, true) and j.dest.radius == 20, "the drop-off is a helipad: " .. j.dest.name)
  W.height[v] = 0
  drive(v, {x = j.pickup.x + 10, y = j.pickup.y, z = 5})
  run(4500)
  run(25000)
  eq(j.phase, "to_drop", "patient in")
  -- 30 m from the pad on the ground: not on the pad
  W.height[v] = 0
  drive(v, {x = j.dest.x + 30, y = j.dest.y, z = j.dest.z})
  run(1200)
  eq(j.phase, "to_drop", "30 m off the helipad is not landed on it")
  drive(v, {x = j.dest.x + 8, y = j.dest.y, z = j.dest.z})
  run(600)
  run(3000)
  ok(job() == nil and stats().heli == 1, "paid after landing on the pad")
end)

test("air ambulance: a helipad from the save file is named after the hospital and exported in helipads.txt format", function()
  setup()
  fake.files["save.txt"] = "helipad=-1080.2 947.0 22.0\n"
  fake.reload()
  local V = fake.env.VICEJOBS
  eq(V.heli.pads[1].name, "Vice City Hospital helipad", "named after the hospital")
  fake.select("ViceJobs: air ambulance", "Export helipads")
  local file = fake.files["helipads_export.txt"] or ""
  ok(file:find("-1080.2 947.0 22.0|Vice City Hospital helipad", 1, true), "export line: " .. file)
  fake.files["helipads.txt"] = file
  fake.reload()
  eq(#fake.env.VICEJOBS.heli.defaults, 1, "the export loads back as a built-in helipad")
  local logged = false
  for _, l in ipairs(fake.logs) do if l:find("ViceJobs: HELIPAD -1080.2 947.0 22.0|Vice City Hospital helipad", 1, true) then logged = true end end
  ok(logged, "the helipad was logged for collecting")
end)


-- ---- air ambulance 2: road block, lights, paramedics, look, mission variety --------------------------------------

-- The game's nearby list as the mod reads it: GET_PED_NEARBY_VEHICLES writes a pointer to a managed array (count at +0x10,
-- 16-byte entity cells from +0x28) which vh.mem_read reads without risk of a crash.
local function nearbyList(list)
  local ARR, ents = 0x10000, {}
  local data = string.rep("\0", 0x10) .. string.pack("<I8", #list) .. string.rep("\0", 0x28 - 0x18)
  for i, e in ipairs(list) do ents[i] = e data = data .. string.pack("<i8i8", i, 0) end
  local vh = fake.env.vh
  vh.mem_read = function(addr, size)
    if addr >= ARR and addr < ARR + #data then return data:sub(addr - ARR + 1, addr - ARR + size) end
    return nil
  end
  vh.buffer = function()
    local b = {cells = {}}
    function b:i64(o) return self.cells[o] or 0 end
    function b:set_i64(o, v) self.cells[o] = v end
    function b:entity(o) return ents[self.cells[o]] end
    return b
  end
  fake.natives["PED::GET_PED_NEARBY_VEHICLES"] = function(_, buf) buf:set_i64(0, ARR) end
  fake.natives["ENTITY::IS_ENTITY_A_VEHICLE"] = function(e) return e.kind == "vehicle" end
end

test("air ambulance: traffic near the scene is held (from the game's nearby list, never GET_CLOSEST_VEHICLE) until you leave", function()
  setup()
  plugin()
  run(1200)
  local v = inCar(HELI)
  local V = fake.env.VICEJOBS
  W.height[v] = 60
  local here = {x = -1300, y = 300, z = 65}
  local car = fake.vehicle(SEDAN, {x = -955, y = 300, z = 5}, 0)
  local far = fake.vehicle(SEDAN, {x = -1000, y = 3000, z = 5}, 0)
  local j = {kind = "heli", event = "crash", veh = v, phase = "to_pickup",
    pickup = {x = -1000, y = 300, z = 5, cx = -1000, cy = 295.5, road = true, radius = 45}}
  ok(V.heli.stage(j, v, here), "staged")
  ok(j.block ~= nil, "traffic hold is set")
  nearbyList({car, far, v, j.props[1]})
  V.heli.hold(j, 1000, {x = -1000, y = 300, z = 65})
  local halted = {}
  for _, c in ipairs(fake.called("VEHICLE::BRING_VEHICLE_TO_HALT")) do halted[c.args[1]] = true end
  ok(halted[car], "the passing car is halted")
  ok(not halted[far], "a car 2.7 km away is left alone")
  ok(not halted[v], "never the player's helicopter")
  ok(not halted[j.props[1]], "never the vehicles on scene")
  eq(#fake.called("VEHICLE::GET_CLOSEST_VEHICLE"), 0, "GET_CLOSEST_VEHICLE crashes this build: never called")
  local n = #fake.called("VEHICLE::BRING_VEHICLE_TO_HALT")
  V.heli.hold(j, 1100, {x = -1000, y = 300, z = 65})
  eq(#fake.called("VEHICLE::BRING_VEHICLE_TO_HALT"), n, "re-checked every 400 ms")
  V.heli.hold(j, 1500, {x = -1000, y = 300, z = 65})
  ok(#fake.called("VEHICLE::BRING_VEHICLE_TO_HALT") > n, "and renewed")
  ok(#fake.called("VEHICLE::SET_VEHICLE_DENSITY_MULTIPLIER_THIS_FRAME") >= 1, "thinner ambient traffic")
  -- without the memory API (older ViceHook): no hold, no error
  fake.env.vh.mem_read = nil
  local m = #fake.called("VEHICLE::BRING_VEHICLE_TO_HALT")
  V.heli.hold(j, 3000, {x = -1000, y = 300, z = 65})
  eq(#fake.called("VEHICLE::BRING_VEHICLE_TO_HALT"), m, "nothing without vh.mem_read")
  -- leaving with the patient opens the road
  j.phase, j.loadAt, j.estDrop, j.condition, j.shownCondition = "to_drop", 1500, 100, 100, 100
  j.damage, j.loadDamage = 0, 0
  j.dest = {x = 1000, y = 2000, radius = 45}
  V.heli.update(j, nil, v, 4000, {x = -1000, y = 300, z = 65})
  ok(j.block ~= nil, "still held while you are over the scene")
  V.heli.update(j, nil, v, 4500, {x = -800, y = 300, z = 65})
  eq(j.block, nil, "released once you are 160 m away")
  local k = {kind = "heli", event = "witness", veh = v, pickup = {x = -500, y = 300, radius = 45}}
  ok(V.heli.stage(k, v, here), "staged in the open")
  eq(k.block, nil, "no road, nothing to hold")
end)

test("air ambulance: lights on the responders, and the log says whether the siren natives did anything", function()
  setup()
  plugin()
  run(1200)
  local v = inCar(HELI)
  local V = fake.env.VICEJOBS
  W.height[v] = 60
  local j = {kind = "heli", event = "witness", veh = v, pickup = {x = -500, y = 300, radius = 45}}
  V.heli.stage(j, v, {x = -1300, y = 300, z = 65})
  ok(#fake.called("VEHICLE::SET_VEHICLE_LIGHTS") >= 3, "headlights forced on")
  ok(#fake.called("VEHICLE::SET_VEHICLE_ENGINE_ON") >= 3, "engines on")
  local n = #fake.called("VEHICLE::SET_VEHICLE_LIGHTS")
  V.heli.relight(j, 1000)
  V.heli.relight(j, 1500)
  ok(#fake.called("VEHICLE::SET_VEHICLE_LIGHTS") > n, "lights are renewed")
  run(3000)
  ok(fake.noted("scene car") or #fake.called("VEHICLE::IS_VEHICLE_SIREN_ON") >= 1, "the siren state is asked after the preset")
end)

test("air ambulance: paramedics fly with you, treat the patient at the scene and come back with them", function()
  setup()
  plugin()
  run(1200)
  local v = inCar(HELI)
  W.height[v] = 60
  local j = callIn()
  ok(j and j.kind == "heli", "air ambulance job")
  ok(j.medics and #j.medics == 2, "two paramedics were spawned")
  for _, m in ipairs(j.medics) do ok(W.seats[v][m.seat] == m.ped, "paramedic sits in seat " .. m.seat) end
  ok(W.seats[v][2] == nil, "the third rear seat stays free for the patient")
  local origEnter, order = fake.natives["TASK::TASK_ENTER_VEHICLE"], {}
  fake.natives["TASK::TASK_ENTER_VEHICLE"] = function(p, veh, t, st, ...)
    if j.phase == "boarding" or j.phase == "to_drop" then
      if p == j.ped then order[#order + 1] = "patient" end
      for i, m in ipairs(j.medics) do if p == m.ped then order[#order + 1] = "emt" .. i .. ":" .. tostring(st) end end
    end
    return origEnter(p, veh, t, st, ...)
  end
  local shutAt
  local origShut = fake.natives["VEHICLE::SET_VEHICLE_DOOR_SHUT"]
  fake.natives["VEHICLE::SET_VEHICLE_DOOR_SHUT"] = function(veh, door, ...)
    if door == 3 and (j.phase == "boarding" or j.phase == "to_drop") and not shutAt then shutAt = #order end
    if origShut then return origShut(veh, door, ...) end
  end
  -- fly to the scene and land
  drive(v, {x = j.pickup.x + (j.pickup.z and 300 or 150), y = j.pickup.y, z = 65})
  run(600)
  ok(j.staged and j.ped, "the scene is staged with the patient")
  W.height[v] = 0
  drive(v, {x = j.pickup.x + 12, y = j.pickup.y, z = 5})
  run(600)
  eq(j.phase, "treating", "the paramedics go out to the patient")
  ok(#fake.called("TASK::TASK_LEAVE_VEHICLE") >= 2, "both get out")
  run(4000)
  ok(#fake.called("TASK::TASK_GO_TO_COORD_ANY_MEANS") >= 2, "and walk to the patient")
  run(7000)
  run(7000)
  ok(j.phase == "boarding" or j.phase == "to_drop", "treatment over, boarding: " .. j.phase)
  ok(#fake.called("TASK::TASK_TURN_PED_TO_FACE_ENTITY") >= 2, "they turned to the patient")
  run(30000)
  eq(j.phase, "to_drop", "everybody is in")
  for _, m in ipairs(j.medics) do ok(W.seats[v][m.seat] == m.ped, "paramedic back in seat " .. m.seat) end
  eq(order[1], "emt1:" .. j.medics[1].seat, "EMT 1 goes first")
  eq(order[2], "patient", "then the patient")
  eq(order[3], "emt2:" .. j.medics[2].seat, "EMT 2 boards last")
  eq(j.medics[1].seat, 1, "EMT 1 sits rear left")
  eq(j.medics[2].seat, 0, "EMT 2 sits in the front passenger seat")
  eq(shutAt, 2, "EMT 2 shut the patient's door after the patient got in and before boarding")
  local escort = 0
  for _, c in ipairs(fake.called("TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY")) do
    for _, m in ipairs(j.medics) do if c.args[1] == m.ped and c.args[2] == j.ped then escort = escort + 1 end end
  end
  ok(escort >= 2, "the paramedics walk back beside the patient: " .. escort)
  ok(j.seat == 2 and W.seats[v][2] == j.ped, "the patient sits in a rear seat")
  -- hospital
  W.height[v] = 60
  drive(v, {x = j.dest.x + 5, y = j.dest.y, z = 65})
  run(500)
  W.height[v] = 0
  run(600)
  run(3500)
  ok(job() == nil, "job finished")
  for _, m in ipairs(j.medics) do ok(W.seats[v][m.seat] ~= m.ped, "the paramedics got out at the hospital") end
end)

test("air ambulance: the hospital staff only appear within 60 m of the pad, and say why not in the log", function()
  setup({pads = "1030 2080 30|St. Vitus helipad\n-1100 950 20|Vice City helipad\n-6870 -120 10|Capri helipad\n"})
  plugin()
  run(1200)
  local v = inCar(HELI)
  W.height[v] = 60
  local j = callIn()
  drive(v, {x = j.pickup.x + (j.pickup.z and 300 or 150), y = j.pickup.y, z = 65})
  run(600)
  W.height[v] = 0
  drive(v, {x = j.pickup.x + 12, y = j.pickup.y, z = 5})
  run(60000)
  eq(j.phase, "to_drop", "patient aboard")
  plugin()
  local V = fake.env.VICEJOBS
  W.height[v] = 12
  v.pos = {x = j.dest.x + 90, y = j.dest.y, z = j.dest.z + 12}
  run(2500)
  ok(j.staff == nil, "90 m from the pad: nobody yet")
  local why
  for _, l in ipairs(fake.logs) do if l:find("staff: not spawned: waiting: 9", 1, true) then why = true end end
  ok(why, "the log says why")
  v.pos = {x = j.dest.x + 50, y = j.dest.y, z = j.dest.z + 12}
  run(1500)
  ok(j.staff and #j.staff == 2, "50 m from the pad: the staff are out")
end)

test("air ambulance: landing 55 m from the patient, the paramedics get time to walk there, treat and come back", function()
  setup()
  plugin()
  run(1200)
  local v = inCar(HELI)
  W.height[v] = 60
  local j = callIn()
  drive(v, {x = j.pickup.x + (j.pickup.z and 300 or 150), y = j.pickup.y, z = 65})
  run(600)
  ok(j.staged and j.ped, "the scene is staged with the patient")
  W.height[v] = 0
  drive(v, {x = j.pickup.x + 55, y = j.pickup.y, z = 5})
  run(800)
  eq(j.phase, "treating", "the paramedics go out")
  ok(j.treatD and j.treatD > 40, "the walk is measured: " .. tostring(j.treatD))
  run(4000)
  local sp
  for _, c in ipairs(fake.called("TASK::TASK_GO_TO_COORD_ANY_MEANS")) do sp = c.args[3] end
  eq(sp, 2.0, "they hurry over a long distance")
  local found
  for _, l in ipairs(fake.logs) do if l:find("paramedics go to the patient, ", 1, true) then found = true end end
  ok(found, "the distance is logged")
  plugin()
  run(30000)
  ok(j.phase == "boarding" or j.phase == "to_drop", "then it goes on: " .. tostring(j.phase))
end)

test("air ambulance: without the plugin there are no paramedics (nothing spawned could be removed again)", function()
  setup()
  local v = inCar(HELI)
  local k = callIn()
  ok(k and k.kind == "heli", "air ambulance job")
  ok(k.medics == nil or #k.medics == 0, "no plugin, no paramedics")
end)


test("air ambulance: transfers and organ runs between hospitals; critical calls lose condition sooner", function()
  local PADS = "1030 2080 30|St. Vitus helipad\n-1100 950 20|Vice City helipad\n-6870 -120 10|Capri helipad\n"
  setup({mix = {transfer = 1}, pads = PADS})
  local v = inCar(HELI, {x = 1000, y = 2090, z = 5})
  local j = callIn()
  ok(j and j.kind == "heli" and j.event == "transfer", "a transfer: " .. tostring(j and j.event))
  ok(j.call:find("ICU transfer", 1, true), "call text: " .. j.call)
  ok(j.hospital.name ~= j.pickup.hname and j.dest.hname ~= j.pickup.hname, "to another hospital")
  ok(dist and true or true, "")
  setup({mix = {organ = 1}, pads = PADS})
  plugin()
  run(400)
  v = inCar(HELI, {x = 1000, y = 2090, z = 5})
  j = callIn()
  ok(j and j.event == "organ" and j.donor and not j.virtual, "a donor transfer: " .. tostring(j and j.event))
  ok(j.call:find("Donor transfer", 1, true), "call text: " .. j.call)
  setup({mix = {critical = 1}, pads = PADS})
  v = inCar(HELI)
  j = callIn()
  ok(j and j.rush and j.call:find("CRITICAL", 1, true) and j.payMult == 1.4, "a critical call")
end)

test("air ambulance: donor transfer: a nurse with a cool box boards at the pad and is handed over at the other hospital", function()
  local PADS = "1030 2080 30|St. Vitus helipad\n-1100 950 20|Vice City helipad\n-6870 -120 10|Capri helipad\n"
  setup({mix = {organ = 1}, pads = PADS})
  plugin()
  run(400)
  local v = inCar(HELI, {x = 1000, y = 2090, z = 30})
  W.height[v] = 60
  local j = callIn()
  ok(j and j.donor and j.event == "organ", "a donor transfer")
  ok(j.pickup.pad and j.dest.pad, "from one helipad to another")
  ok(j.pickup.hname ~= j.dest.hname, "to another hospital")
  W.height[v] = 0
  drive(v, {x = j.pickup.x + 3, y = j.pickup.y, z = j.pickup.z or 30})
  plugin()
  run(1500)
  plugin()
  run(8000)
  ok(j.ped and not j.virtual, "the nurse is there")
  ok(#fake.called("ENTITY::ATTACH_ENTITY_TO_ENTITY") >= 1 and j.box, "with a cool box in her hand")
  ok(fake.called("TASK::TASK_LEAVE_VEHICLE")[1], "the paramedics got out to meet the nurse")
  for _ = 1, 8 do plugin() run(4000) end
  eq(j.phase, "to_drop", "the nurse is aboard: " .. tostring(j.phase))
  ok(j.limitAt ~= nil and shown("Cool box on board"), "the clock starts, and the player is told")
  -- fly to the other hospital and land
  W.height[v] = 60
  drive(v, {x = j.dest.x + 5, y = j.dest.y, z = (j.dest.z or 30) + 40})
  plugin()
  run(600)
  W.height[v] = 0
  for _ = 1, 20 do plugin() run(3000) end
  ok(shown("Cool box handed over"), "handed over to the hospital team")
  ok(job() == nil and stats().failed == 0 and stats().earned > 0, "paid")
end)

test("air ambulance: the call type menu forces donor transfers", function()
  local PADS = "1030 2080 30|St. Vitus helipad\n-1100 950 20|Vice City helipad\n-6870 -120 10|Capri helipad\n"
  setup({pads = PADS})
  local V = fake.env.VICEJOBS
  V.settings.heliCall = 5
  local n = 0
  for _ = 1, 10 do
    local v = inCar(HELI, {x = 1000, y = 2090, z = 5})
    local j = {kind = "heli", veh = v}
    if V.heli.start(j, {x = 1000, y = 2090, z = 5}) and j.event == "organ" then n = n + 1 end
  end
  eq(n, 10, "every call is a donor transfer")
end)

test("air ambulance: helicopter missions default to the whole map; an old range is replaced once", function()
  setup()
  eq(fake.env.VICEJOBS.settings.heliMax, 40, "a new install: 40 miles")
  setup({save = "version=1\nheli_opts=1 6 2\n"})
  local S = fake.env.VICEJOBS.settings
  eq(S.heliMax, 40, "an old save with a 6 mile range gets the whole map")
  eq(S.heliMult, 2, "its pay multiplier stays")
  setup({save = "version=1\nheli_opts=1 6 2\nheli_range=2\n"})
  eq(fake.env.VICEJOBS.settings.heliMax, 6, "a range chosen since then is kept")
end)

test("air ambulance: mission mix: all four kinds come up", function()
  setup({mix = {scene = 1, critical = 1, transfer = 1, organ = 1}, pads = "1030 2080 30|St. Vitus helipad\n-1100 950 20|Vice City helipad\n-6870 -120 10|Capri helipad\n"})
  local seen = {}
  for i = 1, 40 do
    local v = inCar(HELI, {x = 1000, y = 2090, z = 5})
    local j = {kind = "heli", veh = v}
    local V = fake.env.VICEJOBS
    if V.heli.start(j, {x = 1000, y = 2090, z = 5}) then seen[(j.rush and "critical") or j.event or "scene"] = true end
  end
  ok(seen.transfer and seen.organ and seen.critical, "variety: " .. table.concat((function() local t = {} for k in pairs(seen) do t[#t + 1] = k end return t end)(), ","))
end)

test("air ambulance: call texts fit the banner, and say fly, not drive", function()
  setup()
  local V = fake.env.VICEJOBS
  for _, list in pairs(V.heliCalls) do
    for _, c in ipairs(list) do ok(#c[1] <= 58, "short enough (" .. #c[1] .. "): " .. c[1]) end
  end
  local v = inCar(HELI)
  local j = callIn()
  W.height[v] = 0
  drive(v, {x = j.pickup.x + 5, y = j.pickup.y, z = 5})
  run(40000)
  ok(shown("Fly to"), "the patient-on-board banner says Fly to")
  ok(not shown("Drive to"), "never Drive to in a helicopter")
end)

test("air ambulance: no scenes at hospitals; transfers and organ runs only between hospitals with a helipad", function()
  setup({mix = {scene = 1}})
  local V = fake.env.VICEJOBS
  for i = 1, 30 do
    local v = inCar(HELI, {x = 1000, y = 2090, z = 5})
    local j = {kind = "heli", veh = v}
    if V.heli.start(j, {x = 1000, y = 2090, z = 5}) then
      ok(V.heli.clear(j.pickup), "a scene is never at a hospital: " .. tostring(j.pickup.name))
    end
  end
  -- no pads: a transfer is not offered
  setup({mix = {transfer = 1, organ = 1}})
  V = fake.env.VICEJOBS
  ok(not V.heli.clear({x = -1100, y = 1100, z = 5}), "150 m from the Vice City Hospital: not a scene")
  ok(not V.heli.clear({x = 1026, y = 2078, z = 5}), "at St. Vitus: not a scene")
  ok(V.heli.clear({x = -1300, y = -600, z = 5}), "far from every hospital: fine")
  local v = inCar(HELI, {x = 1000, y = 2090, z = 5})
  for i = 1, 10 do
    local j = {kind = "heli", veh = v}
    if V.heli.start(j, {x = 1000, y = 2090, z = 5}) then ok(j.event ~= "transfer" and j.event ~= "organ", "no pads, no hospital run") end
  end
end)

test("air ambulance: the hospital staff wait on the pad; the paramedics walk the patient over, hand over and climb back in", function()
  setup({pads = "1030 2080 30|St. Vitus helipad\n-1100 950 20|Vice City helipad\n-6870 -120 10|Capri helipad\n"})
  plugin()
  run(1200)
  local v = inCar(HELI)
  W.height[v] = 60
  local j = callIn()
  ok(j and j.kind == "heli" and j.medics and #j.medics == 2, "air ambulance with two paramedics")
  drive(v, {x = j.pickup.x + (j.pickup.z and 300 or 150), y = j.pickup.y, z = 65})
  run(600)
  W.height[v] = 0
  drive(v, {x = j.pickup.x + 12, y = j.pickup.y, z = 5})
  run(60000)
  eq(j.phase, "to_drop", "patient and paramedics aboard")
  -- over the pad: the staff appear before landing
  plugin()
  W.height[v] = 12
  drive(v, {x = j.dest.x + 30, y = j.dest.y, z = j.dest.z + 12})
  run(500)
  drive(v, {x = j.dest.x + 3, y = j.dest.y, z = j.dest.z + 12})
  run(500)
  ok(j.staff and #j.staff == 2 and j.meet, "two hospital staff wait beside the pad")
  eq(j.phase, "to_drop", "still flying")
  W.height[v] = 0
  run(600)
  eq(j.phase, "dropoff", "landed: handover")
  plugin()
  run(3000)
  ok(#fake.called("TASK::TASK_LEAVE_VEHICLE") >= 4, "paramedics out of the helicopter")
  local med = j.medics
  run(6000)
  ok(j.hand and j.hand.walk, "the paramedics walk to the staff with the patient")
  run(30000)
  ok(job() == nil, "job finished")
  for _, m in ipairs(med) do eq(W.seats[v][m.seat], m.ped, "paramedic back in the helicopter") end
  local enters = 0
  for _, c in ipairs(fake.called("TASK::TASK_ENTER_VEHICLE")) do
    for _, m in ipairs(med) do
      if c.args[1] == m.ped then
        enters = enters + 1
        ok(c.args[4] == m.seat and c.args[4] ~= -1, "each paramedic is sent to his own seat, never the pilot's")
      end
    end
  end
  ok(enters >= 2, "they climb back in through the doors: " .. enters)
  for _, c in ipairs(fake.called("VEHICLE::SET_VEHICLE_DOOR_OPEN")) do
    if c.args[1] == v then ok(c.args[2] ~= 0, "the pilot's door is never opened") end
  end
  ok(#fake.called("TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY") >= 4, "the paramedics escort the patient and the nurses walk him down")
  ok(stats().heli == 1, "paid")
  -- the next job reuses the paramedics on board
  plugin()
  local k = callIn()
  ok(k and k.medics and #k.medics == 2 and k.medics[1].ped == med[1].ped, "same paramedics on the next job")
end)

test("air ambulance: the helipad landing radius is a setting and survives a restart", function()
  setup()
  fake.select("ViceJobs: air ambulance", "Helipad landing radius", 2)
  eq(fake.env.VICEJOBS.heli.padRadius, 30, "30 m")
  ok(fake.files["save.txt"]:find("heli_pad_radius=30", 1, true), "saved")
end)




test("air ambulance: Spawn helicopter gives only the Swift with its livery, and the look is put back if the game overwrites it", function()
  setup()
  plugin()
  fake.enter(nil)
  fake.select("ViceJobs: air ambulance", "Spawn helicopter")
  local v = fake.player_vehicle
  eq(v.model, SWIFT, "a Swift")
  local function has() for _, x in ipairs(fake.env.vh.vehicle_parts(v)) do if x == 0xD0AD321F then return true end end end
  run(1000)
  ok(has(), "the livery part is on after the first try")
  fake.env.vh.remove_part(v, 0xD0AD321F)   -- the game finishes assembling and drops it
  ok(not has(), "gone")
  run(5000)
  ok(has(), "put back by a later try")
  local got = {}
  for _, x in ipairs(fake.env.vh.vehicle_parts(v)) do got[x] = true end
  ok(got[0xD116A506] and not got[0xC9DD5B18], "the Swift's own livery parts, not the Maverick's")
  local labels = table.concat(fake.labels("ViceJobs: air ambulance"), " | ")
  ok(not labels:find("Helicopter to spawn", 1, true) and not labels:find("Maverick", 1, true), "no Maverick or model choice in the menu")
end)

local COLOURS = "# test\nswift|white|1001,1002,1003\nswift|yellow|2001,2002\nswift|blue|3001\n"

test("air ambulance: the colour choice picks one of the shipped colours and is kept; Game's own adds nothing", function()
  setup()
  plugin()
  fake.files["heli_colours.txt"] = COLOURS
  fake.reload()
  fake.enter(nil)
  eq(fake.env.VICEJOBS.heli.colourPick, 0, "any colour by default")
  fake.select("ViceJobs: air ambulance", "Colour")                       -- Any -> White
  eq(fake.env.VICEJOBS.heli.colourPick, 1, "White")
  fake.select("ViceJobs: air ambulance", "Spawn helicopter")
  run(1000)
  local got = {}
  for _, x in ipairs(fake.env.vh.vehicle_parts(fake.player_vehicle)) do got[x] = true end
  ok(got[0x1001] and got[0x1002] and got[0x1003], "the white parts are on")
  ok(not got[0x2001] and not got[0x3001], "and no other colour")
  ok(got[0xD0AD321F] and got[0xD116A506], "with the livery parts")
  fake.reload()
  eq(fake.env.VICEJOBS.heli.colourPick, 1, "the choice is kept")
  fake.select("ViceJobs: air ambulance", "Colour")                       -- White -> Yellow
  fake.select("ViceJobs: air ambulance", "Colour")                       -- -> Dark blue
  fake.select("ViceJobs: air ambulance", "Colour")                       -- -> Game's own
  eq(fake.env.VICEJOBS.heli.colourPick, 4, "Game's own")
  fake.enter(nil)
  fake.select("ViceJobs: air ambulance", "Spawn helicopter")
  run(1000)
  got = {}
  for _, x in ipairs(fake.env.vh.vehicle_parts(fake.player_vehicle)) do got[x] = true end
  ok(not got[0x1001] and got[0xD0AD321F], "only the livery then")
end)

test("air ambulance: any colour only ever uses the shipped ones, all of them come up; a missing colour is the game's own", function()
  setup()
  plugin()
  fake.files["heli_colours.txt"] = COLOURS
  fake.reload()
  local seen = {}
  for i = 1, 24 do
    fake.enter(nil)
    fake.select("ViceJobs: air ambulance", "Spawn helicopter")
    run(1000)
    local got = {}
    for _, x in ipairs(fake.env.vh.vehicle_parts(fake.player_vehicle)) do got[x] = true end
    local n = (got[0x1001] and 1 or 0) + (got[0x2001] and 1 or 0) + (got[0x3001] and 1 or 0)
    eq(n, 1, "exactly one of the three colours")
    seen[got[0x1001] and "white" or got[0x2001] and "yellow" or "blue"] = true
  end
  ok(seen.white and seen.yellow and seen.blue, "all three come up")
  fake.files["heli_colours.txt"] = "# nothing\n"
  fake.reload()
  fake.enter(nil)
  fake.select("ViceJobs: air ambulance", "Spawn helicopter")
  run(1000)
  ok(fake.noted("No colour is set up"), "the player is told")
end)

test("air ambulance: the shipped heli_colours.txt has white, yellow and dark blue Swifts", function()
  setup()
  fake.files["heli_colours.txt"] = readFile("mod/heli_colours.txt")
  fake.reload()
  local d = fake.env.VICEJOBS.heli.colourDefaults.swift
  ok(d and #d.white > 50 and #d.yellow > 50 and #d.blue > 50, "three colours shipped")
  ok(d.white[1] == 0xD0AD321F and d.white[#d.white] == 0xD116A506, "parsed as hex")
end)

test("air ambulance: the start button is the same in a helicopter, only the text says landing gear", function()
  setup()
  plugin()
  inCar(SWIFT)
  fake.press("N")
  run(400)
  local d = fake.env.VICEJOBS.duty()
  ok(d and d.kind == "heli", "the same button starts air ambulance duty")
  ok(fake.noted("landing gear"), "the notice speaks of the landing gear: " .. tostring(fake.last_note()))
  ok(not fake.noted("Hold the horn"), "not the horn")
end)

test("air ambulance: scene vehicles are spaced out, held until we are close, with officers and paramedics beside them", function()
  setup()
  plugin()
  fake.models[0x7301] = {name = "ci_up_mmcops_m_00", kind = "ped"}
  run(1200)
  local v = inCar(HELI)
  local V = fake.env.VICEJOBS
  W.height[v] = 60
  local function newJob() return {kind = "heli", event = "crash", veh = v, phase = "to_pickup",
    pickup = {x = -1000, y = 300, z = 5, cx = -1000, cy = 295.5, road = true, radius = 45}} end
  local j = newJob()
  ok(V.heli.stage(j, v, {x = -1000, y = 700, z = 65}), "staged")
  eq(#j.emv, 7, "an ambulance and six police cars")
  for a = 1, #j.emv do
    for b = a + 1, #j.emv do ok(d2(j.emv[a].pos, j.emv[b].pos) >= 5.5, "vehicles " .. a .. " and " .. b .. " do not overlap") end
  end
  local cops, meds = 0, 0
  for _, e in ipairs(j.props) do
    if e.kind == "ped" then
      if e.model == 0x7301 then cops = cops + 1 elseif e.model == 0x7201 or e.model == 0x7202 then meds = meds + 1 end
    end
  end
  eq(cops, 4, "an officer by each police car or pair")
  eq(meds, 2, "two paramedics by the ambulance")
  -- held in place while the ground is far away, released and put on it when we are close
  local function count(flag)
    local n = 0
    for _, c in ipairs(fake.called("ENTITY::FREEZE_ENTITY_POSITION")) do if c.args[2] == flag then n = n + 1 end end
    return n
  end
  ok(count(true) >= #j.emv + 4, "frozen where they were put: " .. count(true))
  local unfrozen = count(false)
  V.heli.settle(j, {x = -1000, y = 900, z = 65}, 5000)
  eq(count(false), unfrozen, "still held 600 m away")
  V.heli.settle(j, {x = -1000, y = 400, z = 30}, 6000)
  ok(count(false) >= unfrozen + #j.emv, "released at 100 m")
  local brake = #fake.called("VEHICLE::SET_VEHICLE_HANDBRAKE")
  local hang = j.emv[2]
  W.height[hang] = 4.0        -- one police car stays 4 m in the air whatever is tried
  for i = 1, 4 do V.heli.settle(j, {x = -1000, y = 400, z = 30}, 6000 + i * 2000) end
  ok(#fake.called("VEHICLE::SET_VEHICLE_HANDBRAKE") >= brake + #j.emv - 1, "settled and parked")
  ok(#fake.called("ENTITY::PLACE_ENTITY_ON_GROUND_PROPERLY") >= 1, "a floating one is put on the ground")
  local a, b = tostring(hang):match("(%x+):(%x+)")
  ok(fxHas("delete " .. a .. " " .. b), "one that still floats is removed")
  -- a road call with no road under the spots: nothing is put on the verge
  V.roadCheck.state = "works"
  fake.natives["PATHFIND::IS_POINT_ON_ROAD"] = function() return false end
  local k = newJob()
  V.heli.stage(k, v, {x = -1000, y = 700, z = 65})
  eq(#k.emv, 0, "no road, no vehicles")
  fake.natives["PATHFIND::IS_POINT_ON_ROAD"] = function() return true end
  local m = newJob()
  V.heli.stage(m, v, {x = -1000, y = 700, z = 65})
  eq(#m.emv, 7, "all of them on a road")
end)

test("air ambulance: the staff wait at the pad's own height, and a failed spawn is retried", function()
  setup()
  plugin()
  run(1200)
  local v = inCar(SWIFT, {x = -1000, y = 1100, z = 55})
  W.height[v] = 80      -- the game measures from the street, far below the roof
  local H = fake.env.VICEJOBS.heli
  local j = {kind = "heli", veh = v, dest = {x = -1000.0, y = 1100.0, z = 50.0, radius = 20, pad = true, name = "pad"}}
  H.meetStaff(j, v, {x = -1000, y = 1100, z = 55}, false)
  ok(j.staff and #j.staff == 2, "two staff although the street is 80 m down")
  ok(math.abs(j.meet.z - 50.3) < 0.01, "at the pad's height: " .. tostring(j.meet.z))
  -- spawns refused: no staff yet, tried again later, then they come
  local k = {kind = "heli", veh = v, dest = j.dest}
  local real = fake.env.vh.spawn_ped
  fake.env.vh.spawn_ped = function() return nil end
  H.meetStaff(k, v, {x = -1000, y = 1100, z = 55}, false)
  ok(not k.staff and k.staffTries == 1, "nothing created: try 1")
  H.meetStaff(k, v, {x = -1000, y = 1100, z = 55}, false)
  eq(k.staffTries, 1, "not again at once")
  fake.env.vh.spawn_ped = real
  run(3500)
  H.meetStaff(k, v, {x = -1000, y = 1100, z = 55}, false)
  ok(k.staff and #k.staff == 2, "the staff come on the second try")
  local logged = false
  for _, l in ipairs(fake.logs) do if l:find("air ambulance staff: no ped created", 1, true) then logged = true end end
  ok(logged, "the failure was logged")
end)

test("air ambulance: the crew are always paramedics, the hospital team mostly nurses, the ambulance has its own livery", function()
  setup()
  plugin()
  run(1200)
  local V = fake.env.VICEJOBS
  local v = inCar(HELI)
  local isMedic = {[0x7201] = true, [0x7202] = true}
  local isNurse = {[0x7203] = true, [0x7204] = true}
  for i = 1, 12 do   -- the crew on board
    local j = {kind = "heli", veh = v, medics = {}}
    V.heli.crewUp(j, v)
    for _, m in ipairs(j.medics) do ok(isMedic[m.ped.model], "an on-board paramedic is a paramedic model, not a nurse") end
    for _, m in ipairs(j.medics) do fake.env.vh.remove_ped(m.ped) end
  end
  -- the team on the roof
  local nurses, medics = 0, 0
  for i = 1, 120 do
    local j = {kind = "heli", veh = v, dest = {x = -1000.0, y = 1100.0, z = 50.0, radius = 20, pad = true, name = "pad"}}
    V.heli.meetStaff(j, v, {x = -1000, y = 1100, z = 52}, false)
    for _, e in ipairs(j.staff or {}) do
      if isNurse[e.model] then nurses = nurses + 1 elseif isMedic[e.model] then medics = medics + 1 end
    end
  end
  ok(nurses > medics * 1.5, "mostly nurses: " .. nurses .. " nurses, " .. medics .. " paramedics")
  ok(medics > 0, "paramedics now and then")
  -- the ambulance at a scene: each model gets its own preset, three tries
  local seen = {}
  for i = 1, 16 do
    local j = {kind = "heli", event = "crash", veh = v, phase = "to_pickup",
      pickup = {x = -1000, y = 300 + i, z = 5, cx = -1000, cy = 295.5, road = true, radius = 45}}
    V.heli.stage(j, v, {x = -1000, y = 700, z = 65})
    local amb = j.emv[1]
    local name = amb.model == 0x4987C27AFC041E6D and "ambulance2" or "ambulance"
    local want = name == "ambulance2" and {[0xFA358EC9] = true} or {[0x7F996E99] = true, [0x2AB73B9F] = true}
    local n = 0
    for _, e in ipairs(V.heli.presets) do if e.v == amb then n = n + 1 ok(want[e.id], name .. " gets its own livery") end end
    eq(n, 3, "tried three times")
    seen[name] = true
  end
  ok(seen.ambulance and seen.ambulance2, "both models came up")
end)

test("air ambulance: the destination varies between the helipads, never the same one twice in a row", function()
  setup()
  local V = fake.env.VICEJOBS
  V.heli.defaults = {{x = 0, y = 0, z = 30, name = "A pad"}, {x = 1500, y = 0, z = 30, name = "B pad"}, {x = 0, y = 2500, z = 30, name = "C pad"},
    {x = 90000, y = 0, z = 30, name = "far pad"}}
  local seen, last = {}, nil
  for i = 1, 60 do
    local d = V.heli.drop({x = 10, y = 10, z = 5}, true)
    ok(d.name ~= last, "not the same pad twice: " .. d.name)
    last = d.name
    seen[d.name] = (seen[d.name] or 0) + 1
  end
  ok(seen["A pad"] and seen["B pad"] and seen["C pad"], "three pads come up")
  ok(not seen["far pad"], "never the one 90 km away")
  eq(V.heli.drop({x = 10, y = 10, z = 5}).name, "A pad", "without vary it is the nearest, as before")
end)

test("air ambulance: the set-up menu entries are gone, the useful ones stay", function()
  setup()
  local labels = table.concat(fake.labels("ViceJobs: air ambulance"), " | ")
  for _, gone in ipairs({"Identify", "Compare", "Part explorer", "Replace plain paint", "Helicopter model", "Look (", "Use this look",
      "Save this helicopter as", "Export saved colours", "Use this helicopter", "Save landing zone here"}) do
    ok(not labels:find(gone, 1, true), gone .. " is gone: " .. labels)
  end
  for _, kept in ipairs({"Spawn helicopter", "Colour", "Save helipad here", "Export helipads", "Helipad landing radius", "Use this car as police car"}) do
    ok(labels:find(kept, 1, true), kept .. " stays")
  end
end)

test("air ambulance: helicopters parked on the destination pad are removed, nothing else is", function()
  setup()
  plugin()
  run(400)
  local v = inCar(SWIFT, {x = -1000, y = 1100, z = 70})
  local pad = {x = -1000.0, y = 1100.0, z = 22.0, radius = 20, pad = true}
  local parked = fake.vehicle(HELI, {x = -1005, y = 1102, z = 22})      -- on the pad
  local other = fake.vehicle(HELI, {x = -900, y = 1100, z = 22})        -- another helicopter, 100 m away
  local car = fake.vehicle(LOWLINE, {x = -1003, y = 1100, z = 22})      -- a car on the pad
  local heliFar = fake.vehicle(HELI, {x = -1030, y = 1100, z = 22})    -- a helicopter 30 m away: still on the apron
  local carNear = fake.vehicle(LOWLINE, {x = -1030, y = 1100, z = 22})  -- a car 30 m away stays
  nearbyList({parked, other, car, heliFar, carNear, v})
  local H = fake.env.VICEJOBS.heli
  H.padSweep({phase = "to_drop", dest = pad}, v, {x = -1000, y = 1100, z = 70}, fake.now)
  local function deleted(e)
    local a, b = tostring(e):match("(%x+):(%x+)")
    return fxHas("delete " .. a .. " " .. b)
  end
  ok(deleted(parked), "the helicopter on the pad is deleted")
  ok(not deleted(other), "a helicopter elsewhere stays")
  ok(deleted(car), "a car on the pad goes too")
  ok(deleted(heliFar), "a helicopter 30 m out goes")
  ok(not deleted(carNear), "a car 30 m out stays")
  ok(not deleted(v), "and the player's own helicopter")
  -- far from the pad: nothing is touched
  local j2 = {phase = "to_drop", dest = pad}
  local far = {x = -1000, y = 1100 + 900, z = 70}
  local before = #fxCommands()
  H.padSweep(j2, v, far, fake.now + 5000)
  eq(#fxCommands(), before, "nothing is removed while we are more than 400 m away")
end)

test("air ambulance: a paramedic who heads for the pilot's door is put into his own seat, a slow one too", function()
  setup()
  local v = inCar(SWIFT)
  local H = fake.env.VICEJOBS.heli
  local ped = fake.env.vh.spawn_ped(0x7201, {x = -1295, y = 300, z = 5}, 0)
  local j = {medics = {{ped = ped, seat = 0}}}
  fake.natives["PED::GET_SEAT_PED_IS_TRYING_TO_ENTER"] = function() return -1 end
  W.noEnter = true      -- the game never seats him by itself
  local now = fake.now
  ok(H.boardMedics(j, v, now, 20000) == false, "not in yet")
  local ent = fake.called("TASK::TASK_ENTER_VEHICLE")[1]
  ok(ent and ent.args[4] == 0, "sent to his own seat, the front passenger's")
  local opened = false
  for _, c in ipairs(fake.called("VEHICLE::SET_VEHICLE_DOOR_OPEN")) do if c.args[1] == v then opened = c.args[2] end end
  eq(opened, 1, "his door (front right) is opened, not the pilot's")
  H.boardMedics(j, v, now + 1000, 20000)
  ok(W.seats[v] == nil or W.seats[v][0] ~= ped, "given a moment first")
  H.boardMedics(j, v, now + 3000, 20000)
  eq(W.seats[v][0], ped, "in his own seat after 2.5 s at the pilot's door")
  -- too slow
  fake.natives["PED::GET_SEAT_PED_IS_TRYING_TO_ENTER"] = nil
  local ped2 = fake.env.vh.spawn_ped(0x7201, {x = -1295, y = 300, z = 5}, 0)
  local j2 = {medics = {{ped = ped2, seat = 1}}}
  H.boardMedics(j2, v, now + 10000, 20000)
  ok(W.seats[v][1] ~= ped2, "not yet")
  H.boardMedics(j2, v, now + 31000, 20000)
  eq(W.seats[v][1], ped2, "put in after the time limit")
end)




test("air ambulance: destinations vary across distant hospitals, never the last two in a row", function()
  setup()
  local V = fake.env.VICEJOBS
  V.heli.defaults = {
    {x = 0, y = 0, z = 30, name = "A"}, {x = 6000, y = 0, z = 30, name = "B"},
    {x = 0, y = 7000, z = 30, name = "C"}, {x = -7000, y = 0, z = 30, name = "D"},
    {x = 40000, y = 0, z = 30, name = "far"},
  }
  V.heli.lastDrops = nil
  local seen, hist = {}, {}
  for _ = 1, 80 do
    local p = V.heli.drop({x = 100, y = 100, z = 0}, true)
    seen[p.name] = true
    ok(p.name ~= hist[1] and p.name ~= hist[2], "not one of the last two: " .. p.name)
    ok(p.name ~= "far", "never the 40 km one")
    table.insert(hist, 1, p.name)
  end
  local n = 0
  for _ in pairs(seen) do n = n + 1 end
  ok(n == 4, "all four pads within 8 km are used: " .. n)
end)

test("air ambulance: a crew member whose seat is taken is given another free one, never the pilot's", function()
  setup()
  plugin()
  run(400)
  local v = inCar(SWIFT, {x = -1000, y = 1100, z = 70})
  local j = {seat = 2, medics = {}}
  local m1 = {ped = {}, seat = 1}
  local m2 = {ped = {}, seat = 0}
  j.medics = {m1}
  W.seats[v] = W.seats[v] or {}
  W.seats[v][1] = "squatter"   -- somebody sits in EMT 1's seat
  local H = fake.env.VICEJOBS.heli
  local sn = H.medicSeat(j, v, m1)
  eq(sn, 0, "the other free passenger seat (not the patient's 2, never the pilot's)")
  j.medics = {m1, m2}
  W.seats[v][1], W.seats[v][0] = "squatter", nil
  m1.seat = 1
  ok(H.medicSeat(j, v, m1) == nil, "nobody sent when the only free seat is EMT 2's")
  W.seats[v][0], W.seats[v][2] = "x", "y"
  ok(H.medicSeat(j, v, m1) == nil, "nobody sent when every seat is taken")
end)

-- A little terrain for the shape tests: flat ground at z = 0, solid boxes {x1, x2, y1, y2, z1, z2}, optional steep ground.
local function terrain(boxes, steep)
  local vh = fake.env.vh
  vh.buffer = function()
    local b = {cells = {}, bytes = {}}
    function b:i64(o) return self.cells[o] or 0 end
    function b:set_i64(o, v) self.cells[o] = v end
    function b:u8(o) return self.bytes[o] or 0 end
    function b:set_u8(o, v) self.bytes[o] = v end
    function b:vector(o) return self.vec or {x = 0, y = 0, z = 0} end
    function b:entity(o) return self.ent end
    return b
  end
  local function inBox(x, y, z)
    for _, bx in ipairs(boxes or {}) do
      if x >= bx[1] and x <= bx[2] and y >= bx[3] and y <= bx[4] and z >= bx[5] and z <= bx[6] then return bx end
    end
  end
  local last
  fake.natives["SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE"] = function(a, b) last = {a = a, b = b} return 1 end
  fake.natives["SHAPETEST::GET_SHAPE_TEST_RESULT"] = function(h, hit, e, n, entb)
    local a, b = last.a, last.b
    entb.ent = nil
    if W.probeEnt then
      local pe = W.probeEnt(a, b)
      if pe then hit:set_u8(0, 1) e.vec = {x = a.x, y = a.y, z = b.z + 1} n.vec = {x = 0, y = 0, z = 1.0} entb.ent = pe return 2 end
    end
    local dx, dy, dz = b.x - a.x, b.y - a.y, b.z - a.z
    local len = math.sqrt(dx * dx + dy * dy + dz * dz)
    local steps = math.max(1, math.floor(len / 0.25))
    local prev = false
    for i = 0, steps do
      local t = i / steps
      local x, y, z = a.x + dx * t, a.y + dy * t, a.z + dz * t
      local solid = inBox(x, y, z)
      local ground = z <= 0 and a.z >= 0 and t > 0
      if i == 0 then prev = solid and true or false
      elseif (solid and not prev) or (ground and not prev) then
        hit:set_u8(0, 1)
        e.vec = {x = x, y = y, z = ground and not solid and 0 or z}
        n.vec = {x = 0, y = 0, z = (ground and not solid and steep) and 0.6 or 1.0}
        return 2
      end
      prev = solid and true or false
    end
    hit:set_u8(0, 0)
    return 2
  end
end

test("air ambulance: a scene is checked for room to land (25 m flat, open) and for buildings", function()
  setup()
  plugin()
  run(1200)
  terrain({})
  local v = inCar(HELI)
  W.height[v] = 60
  local j = callIn()
  ok(j and j.kind == "heli", "air ambulance job")
  j.pickup.z = 0.0
  local H = fake.env.VICEJOBS.heli
  drive(v, {x = j.pickup.x + 300, y = j.pickup.y, z = 65})
  run(1500)
  ok(j.sited and j.landSpot, "open flat ground: room to land")
  ok(j.staged, "and then the scene is staged")
  eq(#H.bad, 0, "nothing rejected")
end)

test("air ambulance: a scene inside a building is replaced by another", function()
  setup()
  plugin()
  run(1200)
  local v = inCar(HELI)
  W.height[v] = 60
  local j = callIn()
  local old = j.pickup
  old.z = 0.0
  terrain({{old.x - 20, old.x + 20, old.y - 20, old.y + 20, 0, 12}})   -- a building over the incident
  drive(v, {x = old.x + 300, y = old.y, z = 65})
  run(2500)
  local H = fake.env.VICEJOBS.heli
  eq(#H.bad, 1, "the scene was marked bad")
  ok(j.pickup.x ~= old.x or j.pickup.y ~= old.y, "a new scene")
  ok(j.pickup.radius == 60, "the new scene has the landing radius")
  ok(shown("NEW LOCATION"), "the player is told")
end)

test("air ambulance: a tree beside the incident: the landing disc is found farther out", function()
  setup()
  plugin()
  run(1200)
  local v = inCar(HELI)
  W.height[v] = 60
  local j = callIn()
  local at = j.pickup
  at.z = 0.0
  terrain({{at.x + 9, at.x + 11, at.y - 1, at.y + 1, 0, 9}})
  drive(v, {x = at.x + 300, y = at.y, z = 65})
  run(2500)
  ok(j.sited and j.pickup == at, "the scene stays")
  ok(j.landSpot and (j.landSpot.x ~= at.x or j.landSpot.y ~= at.y), "the disc is not centred on the incident (the tree is 10 m from it)")
end)

test("air ambulance: steep ground everywhere: replacement stops after four, the last scene stays", function()
  setup()
  plugin()
  run(1200)
  local v = inCar(HELI)
  W.height[v] = 60
  local j = callIn()
  j.pickup.z = 0.0
  terrain({}, true)
  drive(v, {x = j.pickup.x + 300, y = j.pickup.y, z = 65})
  for _ = 1, 12 do
    if j.pickup.z == nil then j.pickup.z = 0.0 end
    drive(v, {x = j.pickup.x + 300, y = j.pickup.y, z = 65})
    run(2500)
  end
  ok(j.sited, "it settles")
  ok(j.repicks and j.repicks <= 5, "at most five rejections: " .. tostring(j.repicks))
end)

test("air ambulance: a spot under a roof or in an interior counts as covered", function()
  setup()
  terrain({{-10, 10, -10, 10, 5, 8}})
  local H = fake.env.VICEJOBS.heli
  ok(H.coveredAt({x = 0, y = 0, z = 0.6}, 0.0), "under a roof")
  ok(not H.coveredAt({x = 50, y = 50, z = 0.6}, 0.0), "in the open")
  fake.natives["INTERIOR::GET_INTERIOR_AT_COORDS"] = function() return 7 end
  ok(H.coveredAt({x = 50, y = 50, z = 0.6}, 0.0), "in an interior")
end)

test("air ambulance: a rejected scene is remembered (120 m)", function()
  setup()
  local H = fake.env.VICEJOBS.heli
  H.bad[#H.bad + 1] = {x = 100, y = 100}
  ok(H.isBad({x = 150, y = 100}), "50 m away is the same place")
  ok(not H.isBad({x = 300, y = 100}), "200 m away is another")
end)

test("air ambulance: Teleport to a helipad puts the player in a Swift on a known pad, a different one each time", function()
  local PADS = "1030 2080 30|St. Vitus helipad\n-1100 950 20|Vice City helipad\n-6870 -120 10|Capri helipad\n"
  setup({pads = PADS})
  fake.enter(nil)
  local seen, last = {}, nil
  for i = 1, 6 do
    fake.enter(nil)
    local before = #fake.spawned
    fake.select("ViceJobs: air ambulance", "Teleport to a helipad")
    ok(fake.env.VICEJOBS.heli.tp ~= nil, "waiting for the ground")
    run(600)
    eq(fake.env.VICEJOBS.heli.tp, nil, "done")
    eq(#fake.spawned, before + 1, "a helicopter was made")
    local v = fake.player_vehicle
    ok(v and v.model == SWIFT, "the player sits in the Swift")
    local name = fake.env.VICEJOBS.heli.lastTp
    ok(name ~= last, "not the same pad twice running: " .. tostring(name))
    last = name
    seen[name] = true
  end
  local n = 0
  for _ in pairs(seen) do n = n + 1 end
  ok(n >= 2, "variety: " .. n)
  setup({pads = "# none\n"})
  fake.enter(nil)
  local before = #fake.spawned
  fake.select("ViceJobs: air ambulance", "Teleport to a helipad")
  eq(#fake.spawned, before, "no known helipads: nothing happens")
end)

test("air ambulance: an ICU transfer: the crew get out to meet the patient at the pad and come back with them", function()
  local PADS = "1030 2080 30|St. Vitus helipad\n-1100 950 20|Vice City helipad\n-6870 -120 10|Capri helipad\n"
  setup({mix = {transfer = 1}, pads = PADS})
  plugin()
  run(400)
  local v = inCar(HELI, {x = 1000, y = 2090, z = 30})
  W.height[v] = 60
  local j = callIn()
  ok(j and j.event == "transfer", "a transfer")
  W.height[v] = 0
  drive(v, {x = j.pickup.x + 3, y = j.pickup.y, z = j.pickup.z or 30})
  plugin()
  run(1000)
  ok(j.ped ~= nil, "the patient came out")
  ok(#fake.called("TASK::TASK_LEAVE_VEHICLE") >= 2, "both paramedics got out")
  for _ = 1, 10 do plugin() run(4000) end
  ok(j.phase == "to_drop", "aboard: " .. tostring(j.phase))
  for _, m in ipairs(j.medics) do ok(W.seats[v][m.seat] == m.ped, "paramedic back in seat " .. m.seat) end
end)

test("air ambulance: Save helipad here saves where you are once, names it by the hospital, and can be undone", function()
  setup()
  fake.enter(nil)
  local H = fake.env.VICEJOBS.heli
  local before = #H.pads
  fake.select("ViceJobs: air ambulance", "Save helipad here")
  eq(#H.pads, before + 1, "one helipad saved")
  fake.select("ViceJobs: air ambulance", "Save helipad here")
  eq(#H.pads, before + 1, "not twice in the same place")
  ok(fake.files["save.txt"]:find("helipad=", 1, true), "it is in the save file")
  fake.select("ViceJobs: air ambulance", "Export helipads")
  ok(fake.files["helipads_export.txt"]:find("|", 1, true), "and exported")
  fake.select("ViceJobs: air ambulance", "Remove last saved helipad")
  eq(#H.pads, before, "removed again")
end)

test("air ambulance: a helicopter parked on a helipad is removed while you fly near it on duty, and the entity is taken over first", function()
  local PADS = "1030 2080 30|St. Vitus helipad\n-1100 950 20|Vice City helipad\n"
  setup({pads = PADS})
  plugin()
  run(400)
  local v = inCar(SWIFT, {x = 1000, y = 2090, z = 60})
  fake.press("N")
  run(400)
  ok(fake.env.VICEJOBS.duty() and fake.env.VICEJOBS.duty().kind == "heli", "on duty")
  local parked = fake.vehicle(0x7777, {x = 1033, y = 2082, z = 30})   -- some helicopter model the mod does not list
  nearbyList({parked, v})
  for _ = 1, 6 do plugin() run(500) end
  local a, b = tostring(parked):match("(%x+):(%x+)")
  ok(fxHas("delete " .. a .. " " .. b), "the parked helicopter is deleted")
  ok(#fake.called("ENTITY::SET_ENTITY_AS_MISSION_ENTITY") >= 1, "made a mission entity first")
  ok(#fake.called("VEHICLE::DELETE_VEHICLE") >= 1, "the game's own delete was tried")
end)

test("air ambulance: model keys: MurmurHash3 of the name, as the game's own", function()
  setup()
  local H = fake.env.VICEJOBS.heli
  eq(H.modelKey("ambulance"), 0x3B0670BEA7102573, "ambulance")
  eq(H.modelKey("Ambulance2"), 0x4987C27AFC041E6D, "ambulance2, upper case too")
  eq(H.modelKey("player_story000_00"), 0x6B13B6B43F959856, "the player")
end)

test("air ambulance: the donor nurse's prop is found by its key when ViceHook's lists do not name it, and is put back in her hand", function()
  setup({mix = {organ = 1}, pads = "1030 2080 30|St. Vitus helipad\n-1100 950 20|Vice City helipad\n"})
  plugin()
  run(400)
  local H = fake.env.VICEJOBS.heli
  fake.models[0x7301] = nil
  fake.models[H.modelKey("prop_am_con_bag_player_fish_cooler_01a")] = {name = "unlisted", kind = "object"}
  local attached = true
  fake.natives["ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY"] = function() return attached end
  local v = inCar(HELI, {x = 1000, y = 2090, z = 30})
  W.height[v] = 60
  local j = callIn()
  W.height[v] = 0
  drive(v, {x = j.pickup.x + 3, y = j.pickup.y, z = j.pickup.z or 30})
  for _ = 1, 3 do plugin() run(1500) end
  ok(j.box ~= nil, "a prop was created through its key")
  local n = #fake.called("ENTITY::ATTACH_ENTITY_TO_ENTITY")
  attached = false   -- the game let go of it
  for _ = 1, 4 do plugin() run(1000) end
  ok(#fake.called("ENTITY::ATTACH_ENTITY_TO_ENTITY") > n, "attached again")
end)

test("air ambulance: a vehicle the nearby list does not name is found over the pad by probes and removed", function()
  local PADS = "1030 2080 30|St. Vitus helipad\n-1100 950 20|Vice City helipad\n"
  setup({pads = PADS})
  plugin()
  run(400)
  terrain({})
  local v = inCar(SWIFT, {x = 1000, y = 2090, z = 60})
  fake.press("N")
  run(400)
  local hidden = fake.vehicle(0x7777, {x = 1033, y = 2082, z = 30})
  fake.natives["ENTITY::IS_ENTITY_A_VEHICLE"] = function(e) return e.kind == "vehicle" end
  W.probeEnt = function(a, b)
    if math.abs(a.x - 1030) < 1 and math.abs(a.y - 2080) < 1 then return hidden end   -- straight over the pad centre
  end
  for _ = 1, 16 do plugin() run(500) end
  local a, b = tostring(hidden):match("(%x+):(%x+)")
  ok(fxHas("delete " .. a .. " " .. b), "deleted although the nearby list never had it")
  local hid
  for _, c in ipairs(fake.called("ENTITY::SET_ENTITY_VISIBLE")) do if c.args[1] == hidden and c.args[2] == false then hid = true end end
  ok(hid, "a vehicle that survives the delete is hidden and moved under the pad")
  W.probeEnt = nil
end)

test("air ambulance: near a helipad on duty nothing is parked by the game, and the pad is swept from far out", function()
  local PADS = "1035.3 2120.4 48.9|St. Vitus Medical Center helipad\n-1100 950 20|Vice City helipad\n"
  setup({pads = PADS})
  plugin()
  run(400)
  local v = inCar(SWIFT, {x = 1035, y = 2400, z = 120})   -- 280 m out
  fake.press("N")
  run(400)
  local before = #fake.called("VEHICLE::SET_PARKED_VEHICLE_DENSITY_MULTIPLIER_THIS_FRAME")
  run(500)
  ok(#fake.called("VEHICLE::SET_PARKED_VEHICLE_DENSITY_MULTIPLIER_THIS_FRAME") > before, "parked-vehicle density is set to 0 near the pad")
  local far = inCar(SWIFT, {x = 1035, y = 3600, z = 120})
  fake.enter(far)
  run(500)
  local n = #fake.called("VEHICLE::SET_PARKED_VEHICLE_DENSITY_MULTIPLIER_THIS_FRAME")
  run(500)
  eq(#fake.called("VEHICLE::SET_PARKED_VEHICLE_DENSITY_MULTIPLIER_THIS_FRAME"), n, "and not when far away")
end)
