-- test_flow_log: the log: lines, rotation, the loaded line, the new name.
-- Needs REPRISAL_MOD and REPRISAL_TEST_TMP. Run under lua5.4 and lua. The shared setup is in flow_lib.lua.
local here = debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*)/[^/]*$") or "."
package.path = here .. "/?.lua;" .. package.path
local T = require("lib")
local M = require("mock")
local mod = assert(os.getenv("REPRISAL_MOD"), "REPRISAL_MOD not set")
local F = require("flow_lib")
local cfgSource, world, NINJA, raid, play3, lworld = F.cfgSource, F.world, F.NINJA, F.raid, F.play3, F.lworld
local bossRaid, fileText = F.bossRaid, F.fileText

-- R2: the "loaded" line is written when the start is over and says WITH ERRORS when the mod is idle or a part failed, so that
-- the production driver can trust it (it used to be the first line, before config.lua and the game files were read).
local function loadedLines(h)
  local out = {}
  for _, l in ipairs(h.lines()) do if l:find("Reprisal[^\n]* loaded") then out[#out + 1] = l end end
  return out
end

T.test("P7 the log: first line, prefix, one line per event, no player name, id or address", function()
  local w, base, p = lworld()
  local h = M.boot({ world = w })
  local inc = bossRaid(h, w)
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  local lines = h.lines()
  local at
  for i, l in ipairs(lines) do if l:find("Reprisal[^\n]* loaded") then at = at or i end end
  T.truthy(at and lines[at]:match("^%d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d Reprisal v0%.3%.0%-beta loaded$"), "the loaded line: " .. tostring(lines[at or 1]))
  T.truthy(lines[at + 1] and lines[at + 1]:find(" config: ", 1, true), "the loaded line comes right before the config line: " .. tostring(lines[(at or 0) + 1]))
  local seen
  for _, pr in ipairs(M.printed) do if pr == "[Reprisal] Reprisal v0.3.0-beta loaded\n" then seen = true end end
  T.truthy(seen, "the loaded line is printed too")
  for _, pr in ipairs(M.printed) do T.eq(pr:sub(1, 11), "[Reprisal] ", "every print has the prefix"); T.eq(pr:sub(-1), "\n") end
  local all = h.logText() .. "\n" .. table.concat(M.printed, "\n")
  for _, secret in ipairs({ "SecretPlayerName", "SecretAccount", "9:9:9:9", "198.51", "PlayerUId", "700:7:7:7", "700, B", "GuildBelongTo.ID = " }) do T.notContains(all, secret) end
  for _, o in ipairs({ inc, base, p.state, p.char, w.manager }) do T.notContains(all, tostring(rawget(o, "_addr")), "an object address") end
  T.notContains(all, "BP_PalIncidentInvaderEnemy_C_", "the incident's object name is part of the raid key, never logged")
  for _, l in ipairs(lines) do T.falsy(l:find("[\r\n]"), "one line each") end
  local appended = false
  for _, o in ipairs(M.opened) do if o.path:match("reprisal%.log$") and o.mode == "a" then appended = true end end
  T.truthy(appended, "the log is opened in append mode")
end)

T.test("R2 the loaded line is the last word of a good start: nothing about the start fails after it", function()
  local h = M.boot({ world = world() })
  local lines = h.lines()
  local ll = loadedLines(h)
  T.eq(#ll, 1)
  T.falsy(ll[1]:find("WITH ERRORS", 1, true))
  local idx
  for i, l in ipairs(lines) do if l == ll[1] then idx = i end end
  for i = idx + 1, #lines do
    T.falsy(lines[i]:find("the mod is idle", 1, true) or lines[i]:find("could not be loaded", 1, true) or lines[i]:find("could not load", 1, true) or lines[i]:find("start-up error", 1, true), lines[i])
  end
end)

T.test("R2 a mod left idle says loaded WITH ERRORS after its failure line, never a clean loaded line", function()
  local cases = {
    { "config.lua that raises", { config = "error('boom')" }, "config.lua could not be loaded" },
    { "config.lua that does not parse", { config = "return {" }, "config.lua could not be loaded" },
    { "a game file that does not parse", { prepare = function(dir) local f = assert(io.open(dir .. "/src/game.lua", "w")); f:write("return {"); f:close() end }, "a src file could not be loaded" },
    { "a core file that does not parse", { prepare = function(dir) local f = assert(io.open(dir .. "/src/rules.lua", "w")); f:write("return {"); f:close() end }, "src/text.lua or src/rules.lua could not be loaded" },
    { "a game file that raises when wired", { prepare = function(dir) local f = assert(io.open(dir .. "/src/hooks.lua", "w")); f:write("return function() error('wire') end"); f:close() end }, "start-up error" },
  }
  for _, c in ipairs(cases) do
    local opts = { world = world(), noTick = true }
    for k, v in pairs(c[2]) do opts[k] = v end
    local h = M.boot(opts)
    local ll = loadedLines(h)
    T.eq(#ll, 1, c[1])
    T.contains(ll[1], " loaded WITH ERRORS: ", c[1])
    T.contains(ll[1], c[3], c[1])
    T.contains(ll[1], "(the mod is idle)", c[1])
    local lines = h.lines()
    T.eq(lines[#lines], ll[1], c[1] .. ": the verdict is the last line")
    T.truthy(#lines >= 2, c[1] .. ": the failure line comes first")
  end
end)

T.test("R2 a loot.lua that does not load is a start WITH ERRORS (the mod runs, a boss death grants nothing)", function()
  local h = M.boot({ world = world(), loot = "return {" })
  local ll = loadedLines(h)
  T.eq(#ll, 1)
  T.contains(ll[1], "loaded WITH ERRORS: loot.lua could not be loaded")
  T.eq(#h.linesWith(" config: "), 1, "the start went on")
end)

T.test("P7 the log is where the brief says: beside Scripts, in the mod folder", function()
  local h = M.boot({ world = world() })
  local f = io.open(h.dir .. "/reprisal.log", "r")
  T.truthy(f); if f then f:close() end
end)

T.test("R6 after 5000 ignored raids the boss write is still logged (the old 5000-line cap went silent)", function()
  local w = world()
  local h = M.boot({ world = w })
  for i = 1, 5000 do
    local m = w.newIncident({ row = NINJA, members = M.crowd(1) })
    rawget(m, "_p").ChosenInvaderDataRowName = M.fname("13")
    h.wave(m)
  end
  local inc = raid(w)
  play3(h, inc)
  T.contains(h.members(inc)[1], "GYM_MoonQueen")
  T.truthy(#h.linesWith("boss AFTER write") > 0, "the write line is in the log")
end)

T.test("R6 logMaxKB sets the cap; the first line of a new file says the log rotated; two files at most", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource("cfg.logMaxKB = 16") })
  for i = 1, 400 do
    local m = w.newIncident({ row = NINJA, members = M.crowd(1) })
    rawget(m, "_p").ChosenInvaderDataRowName = M.fname("13")
    h.wave(m)
  end
  local cur, old = fileText(h.dir .. "/reprisal.log"), fileText(h.dir .. "/reprisal.log.1")
  T.truthy(cur and old)
  T.truthy(#cur <= 16 * 1024 and #old <= 16 * 1024, "each file within the cap: " .. #cur .. " / " .. #old)
  T.contains(cur:match("^[^\n]*"), "log rotated: the earlier lines are in reprisal.log.1")
  T.falsy(fileText(h.dir .. "/reprisal.log.2"), "no third file")
end)

T.test("R6 a log left by an earlier run is rotated at the next line once it is over the cap", function()
  local h = M.boot({ world = world(), config = cfgSource("cfg.logMaxKB = 16\ncfg.alphas = false"), prepare = function(dir)
    local f = assert(io.open(dir .. "/reprisal.log", "w"))
    f:write(string.rep("an earlier run line\n", 2000)); f:close()
  end })
  local cur, old = fileText(h.dir .. "/reprisal.log"), fileText(h.dir .. "/reprisal.log.1")
  T.truthy(old and old:find("an earlier run line", 1, true), "the old run is in reprisal.log.1")
  T.contains(cur:match("^[^\n]*"), "log rotated")
  T.contains(cur, "config: chanceStart")
  T.notContains(cur, "an earlier run line")
end)

T.test("R1 the version line and the log carry the new name", function()
  local h = M.boot({ world = world() })
  local first = h.lines()[1]
  T.truthy(first:match("^%d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d Reprisal v0%.3%.0%-beta loaded$"), first)
  T.eq(M.printed[1], "[Reprisal] Reprisal v0.3.0-beta loaded\n")
  local f = io.open(h.dir .. "/reprisal.log", "r"); T.truthy(f); if f then f:close() end
  T.eq(fileText(h.dir .. "/" .. "pali" .. "sade.log"), nil)
end)

T.finish("test_flow_log")
