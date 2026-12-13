-- Runs every test in tests/*.lua again with N different random seeds (the mod seeds math.random from vh.ticks(), so
-- each seed gives other accident scenes, hospitals, fares and destinations):  lua tools/fuzz.lua [N=10]
-- Exit code 1 when any run failed.
local here = (debug.getinfo(1, "S").source:match("^@(.*[/\\])") or "./")
fake = dofile(here .. "fake-game.lua")
local tests = {}
function test(name, f) tests[#tests + 1] = {name = name, f = f} end
function eq(got, want, what)
  if got ~= want then error((what or "value") .. ": got " .. tostring(got) .. ", want " .. tostring(want), 2) end
end
function ok(cond, what) if not cond then error(what or "check failed", 2) end end
function fails(f, pattern)
  local good, err = pcall(f)
  if good or not tostring(err):find(pattern, 1, true) then error("expected an error with: " .. pattern, 2) end
end

local list = package.config:sub(1, 1) == "\\" and io.popen('dir /b /on tests\\*.lua 2>nul') or io.popen("ls tests/*.lua 2>/dev/null")
for line in list:lines() do dofile(line:find("[/\\]") and line or "tests/" .. line) end
list:close()

local runs, bad, seen = 0, 0, {}
for seed = 1, tonumber(arg and arg[1] or 10) do
  for _, t in ipairs(tests) do
    fake.reset()
    fake.now = seed * 7919
    runs = runs + 1
    local good, err = pcall(t.f)
    if not good then
      bad = bad + 1
      local key = t.name .. ": " .. tostring(err):gsub("\n.*", "")
      if not seen[key] then seen[key] = true print("FAIL (seed " .. seed .. ") " .. key) end
    end
  end
end
print(string.format("%s: fuzz %d runs, %d failed", bad == 0 and "PASS" or "FAIL", runs, bad))
os.exit(bad == 0 and 0 or 1)
