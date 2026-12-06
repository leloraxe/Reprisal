-- Reprisal: text helpers, log and reply formats, command parsing. Pure: no loader global, no io.
local T = {}

function T.trim(s)
  s = tostring(s == nil and "" or s)
  s = s:gsub("^%s+", "")
  s = s:gsub("%s+$", "")
  return s
end

-- One line, no control characters, cut at max.
function T.oneLine(s, max)
  s = tostring(s == nil and "" or s)
  s = s:gsub("%c+", " ")
  s = T.trim(s)
  max = max or 1200
  if #s > max then s = s:sub(1, max - 3) .. "..." end
  return s
end

function T.fmt(v)
  local t = type(v)
  if t == "nil" then return "nil" end
  if t == "boolean" then return v and "true" or "false" end
  if t == "number" then
    if math.type(v) == "integer" then return string.format("%d", v) end
    if v ~= v then return "nan" end
    if v == math.huge or v == -math.huge then return v > 0 and "inf" or "-inf" end
    if v == math.floor(v) and math.abs(v) < 1e15 then return string.format("%d", math.floor(v)) end
    return string.format("%.6g", v)
  end
  return tostring(v)
end

function T.logLine(clock, text)
  return tostring(clock) .. " " .. T.oneLine(text, 1200)
end

-- `<id> OK <text>` or `<id> ERR <text>`: always one line, the driver matches the id at the start.
function T.reply(id, ok, text)
  local body = T.oneLine(text, 3000)
  if body == "" then body = "done" end
  return tostring(id) .. " " .. (ok and "OK" or "ERR") .. " " .. body
end

-- Strict integer in [lo, hi], or nil + reason.
function T.parseInt(s, lo, hi)
  if type(s) ~= "string" or not s:match("^%-?%d+$") or #s > 9 then return nil, "not an integer: " .. tostring(s) end
  local n = math.tointeger(tonumber(s))
  if not n then return nil, "not an integer: " .. s end
  if lo and n < lo then return nil, "below " .. tostring(lo) .. ": " .. s end
  if hi and n > hi then return nil, "above " .. tostring(hi) .. ": " .. s end
  return n
end

-- `<id> <verb> [args...]` -> {id, verb, args}, or nil, error text, id (when the id was readable).
function T.parseCommand(line)
  line = T.trim(line)
  if line == "" then return nil, "empty command line" end
  local words = {}
  for w in line:gmatch("%S+") do words[#words + 1] = w end
  local id = words[1]
  if #id > 40 or not id:match("^[%w_%-]+$") then return nil, "bad command id" end
  if #words < 2 then return nil, "missing verb", id end
  local verb = words[2]
  if not verb:match("^%a+$") then return nil, "bad verb", id end
  local args = {}
  for i = 3, #words do args[#args + 1] = words[i] end
  return { id = id, verb = verb:lower(), args = args }
end

return T
