-- Tiny test library: plain Lua, no dependency. Works under lua5.4 and lua (5.5).
local T = { passed = 0, failed = 0, failures = {} }

local only = os.getenv("REPRISAL_ONLY")

function T.test(name, fn)
  if only and not name:find(only, 1, true) then return end
  local before = T.failed
  T.current = name
  local ok, err = xpcall(fn, function(e) return tostring(e) .. "\n" .. debug.traceback("", 2) end)
  if not ok then
    T.failed = T.failed + 1
    T.failures[#T.failures + 1] = name .. ": ERROR " .. tostring(err)
  end
  if T.failed == before then T.passed = T.passed + 1 end
end

local function fail(msg)
  T.failed = T.failed + 1
  T.failures[#T.failures + 1] = "[" .. tostring(T.current) .. "] " .. msg .. "\n" .. debug.traceback("", 3)
end

function T.eq(a, b, msg)
  if a ~= b then fail((msg or "eq") .. ": expected " .. tostring(b) .. ", got " .. tostring(a)) end
end
function T.truthy(v, msg) if not v then fail((msg or "truthy") .. ": got " .. tostring(v)) end end
function T.falsy(v, msg) if v then fail((msg or "falsy") .. ": got " .. tostring(v)) end end
function T.contains(s, sub, msg)
  if type(s) ~= "string" or not s:find(sub, 1, true) then fail((msg or "contains") .. ": '" .. tostring(sub) .. "' not in '" .. tostring(s):sub(1, 600) .. "'") end
end
function T.notContains(s, sub, msg)
  if type(s) == "string" and s:find(sub, 1, true) then fail((msg or "notContains") .. ": '" .. tostring(sub) .. "' found in '" .. s:sub(1, 600) .. "'") end
end

function T.finish(suite)
  io.stdout:write(string.format("%s: %d passed, %d failed\n", suite, T.passed, T.failed))
  for _, f in ipairs(T.failures) do io.stdout:write("  FAIL " .. f .. "\n") end
  os.exit(T.failed == 0 and 0 or 1)
end

return T
