-- test_flow_world: the settings of a world: storage and the raid rules.
-- Needs REPRISAL_MOD and REPRISAL_TEST_TMP. Run under lua5.4 and lua. The shared setup is in flow_lib.lua.
local here = debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*)/[^/]*$") or "."
package.path = here .. "/?.lua;" .. package.path
local T = require("lib")
local M = require("mock")
local mod = assert(os.getenv("REPRISAL_MOD"), "REPRISAL_MOD not set")
local F = require("flow_lib")
local cfgSource, world, NOGATE, NINJA, fileText, gworld = F.cfgSource, F.world, F.NOGATE, F.NINJA, F.fileText, F.gworld
local CHANCE, chanceLines, statePath, fullRaid, isBoss, WORLD_ID = F.CHANCE, F.chanceLines, F.statePath, F.fullRaid, F.isBoss, F.WORLD_ID
local withWorld, iniOf, writeIni = F.withWorld, F.iniOf, F.writeIni

-- src/world.lua on its own, with a folder of its own and a game that answers a world id
local function loneWorld(dir, cfg, id)
  local logs = {}
  local Rl = dofile(mod .. "/src/rules.lua")
  local X = { rules = Rl, cfg = cfg, root = dir .. "/", log = function(m) logs[#logs + 1] = m end,
    game = { worldId = function() return type(id) == "function" and id() or id end } }
  return dofile(mod .. "/src/world.lua")(X), logs, X
end

local function freshDir(name)
  local dir = os.getenv("REPRISAL_TEST_TMP") .. "/" .. name
  os.execute(string.format("rm -rf '%s' && mkdir -p '%s'", dir, dir))
  return dir
end

local function baseCfg() return { chanceStart = 0.05, chanceStep = 0.05, maxLevel = 100, minLevel = 20, requireBeaten = true, announce = false } end

T.test("W2 a world with settings of its own: they replace config.lua's six values at the raid's preparation, with one log line", function()
  local ini = iniOf(WORLD_ID, { "chanceStartPercent=100", "chanceStepPercent=0", "maxBossLevel=30", "requireBeaten=0", "announce=0" })
  local w = withWorld(gworld({ { towers = {} } }), WORLD_ID)                -- nobody has beaten Saya: config.lua's gate would say no
  local h = M.boot({ world = w, config = cfgSource(CHANCE), prepare = writeIni(ini) })
  local inc = fullRaid(h, w)
  T.eq(h.members(inc)[1], "GYM_MoonQueen/30/no", "the world's gate is off, its chance is 100% and its ceiling 30 (the level rule gives 52)")
  T.eq(#h.linesWith("world settings: this world has its own (World Settings page): boss chance 100% at the first raid, Off gained per raid, highest boss level 30, beaten bosses only Off, boss raid message Off"), 1)
  fullRaid(h, w)
  T.eq(#h.linesWith("world settings:"), 1, "said once, not at every raid")
  T.notContains(h.logText(), WORLD_ID)
  -- the same world file, another world running: config.lua decides
  local w2 = withWorld(gworld({ { towers = {} } }), "FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF")
  local h2 = M.boot({ world = w2, config = cfgSource(CHANCE), prepare = writeIni(ini) })
  local inc2 = fullRaid(h2, w2)
  T.falsy(isBoss(h2, inc2), "config.lua's gate: nobody has beaten the boss")
  T.eq(#h2.linesWith("world settings: none kept for this world, config.lua decides"), 1)
  -- no game instance to ask (the mock's bare world): config.lua decides, and the mod says so once
  local w3 = world()
  local h3 = M.boot({ world = w3, config = cfgSource(CHANCE .. "\n" .. NOGATE), prepare = writeIni(ini) })
  M.script({ 0.9 })
  fullRaid(h3, w3)
  T.contains(chanceLines(h3)[1], "step 0, 5%")
  T.eq(#h3.linesWith("world settings: none kept for this world, config.lua decides"), 1)
end)

T.test("W2 the world's chance and its gain per raid drive the roll and the count", function()
  local ini = iniOf(WORLD_ID, { "chanceStartPercent=20", "chanceStepPercent=10", "maxBossLevel=100", "requireBeaten=0", "announce=0" })
  local w = withWorld(world(), WORLD_ID)
  local h = M.boot({ world = w, config = cfgSource(CHANCE), prepare = writeIni(ini) })
  M.script({ 0.25, 0.25 })
  local a = fullRaid(h, w)
  T.falsy(isBoss(h, a))
  T.contains(chanceLines(h)[1], "step 0, 20%: no boss this time, the clan's chance rises to 30% (step 1) | drew 0.250, a boss needs less than 0.200")
  local b = fullRaid(h, w)
  T.truthy(isBoss(h, b), "0.25 is under 30%")
  T.contains(chanceLines(h)[2], "step 1, 30%: the roll says boss")
  -- a gain of 0: the chance stays where it starts, raid after raid
  local ini0 = iniOf(WORLD_ID, { "chanceStartPercent=20", "chanceStepPercent=0", "maxBossLevel=100", "requireBeaten=0", "announce=0" })
  local w0 = withWorld(world(), WORLD_ID)
  local h0 = M.boot({ world = w0, config = cfgSource(CHANCE), prepare = writeIni(ini0) })
  M.script({ 0.9, 0.9, 0.9 })
  fullRaid(h0, w0); fullRaid(h0, w0); fullRaid(h0, w0)
  T.contains(chanceLines(h0)[3], "step 0, 20%", "no step is ever kept")
  M.runOnce()
  T.eq(fileText(statePath(h0)), nil, "nothing to keep: no state file")
end)

T.test("W2 the world is asked for once per raid, from the queued preparation, never inside a hook frame", function()
  local w = withWorld(world(), WORLD_ID)
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE) })
  M.script({ 0.01, 0.9 })                                     -- the roll says boss: the level is prepared again at waves 1 and 2
  local inc = w.newIncident({ lateRow = true, row = NINJA, members = {} })
  M.watch({ "GetSelectedWorldSaveDirectoryName" })
  h.fire(M.INIT_PATH, inc)
  T.eq(#M.watchHits, 0, "the init frame did not ask")
  M.runOnce(0)
  T.eq(#M.watchHits, 1, "the queued preparation asked once")
  M.choose(inc, NINJA); M.refill(inc, M.crowd(5))
  h.fire(M.WAVE_PATH, inc)
  T.eq(#M.watchHits, 1, "the wave frame did not ask")
  M.runOnce(0)
  M.refill(inc, M.crowd(7)); h.wave(inc)
  M.refill(inc, M.crowd(9)); h.wave(inc)
  T.eq(#h.linesWith("boss level prepared at wave"), 2, "two more preparations ran")
  T.eq(#M.watchHits, 1, "one raid, one question, whatever its waves and its preparations")
  fullRaid(h, w)
  T.eq(#M.watchHits, 2, "the next raid asks again")
  M.unwatch()
end)

T.test("W3 saving a world keeps the others, writes clean values, and the running world takes them at its next raid", function()
  local dir = freshDir("w3-save")
  local other = "000000000000000000000000000000AA"
  local f = assert(io.open(dir .. "/world-settings.ini", "wb")); f:write(iniOf(other, { "chanceStartPercent=40", "requireBeaten=0" })); f:close()
  local cfg = baseCfg()
  local W, logs = loneWorld(dir, cfg, WORLD_ID)
  local shown, own = W.get(WORLD_ID)
  T.eq(own, false, "no section yet: the page shows config.lua's values")
  T.eq(shown.chanceStartPercent, 5); T.eq(shown.requireBeaten, true)
  T.eq(W.sync(), true); T.eq(cfg.chanceStart, 0.05)
  T.eq(logs[#logs], "world settings: none kept for this world, config.lua decides")
  T.eq(W.sync(), false, "nothing changed: nothing said")
  local ok, why = W.save(WORLD_ID:lower(), { chanceStartPercent = 33.3, chanceStepPercent = 99, maxBossLevel = 61, requireBeaten = false, announce = true })
  T.eq(ok, true, why)
  local text = fileText(dir .. "/world-settings.ini")
  T.contains(text, "[" .. other .. "]\nchanceStartPercent=40\nchanceStepPercent=5\nmaxBossLevel=100\nrequireBeaten=0\nannounce=0\n", "the other world is kept, its missing keys filled")
  T.contains(text, "[" .. WORLD_ID .. "]\nchanceStartPercent=33\nchanceStepPercent=25\nmaxBossLevel=60\nrequireBeaten=0\nannounce=1\n")
  T.eq(fileText(dir .. "/world-settings.ini.new"), nil, "no half-written file is left beside it")
  T.eq(W.sync(), true, "the running world is the one that changed")
  T.eq(cfg.chanceStart, 0.33); T.eq(cfg.chanceStep, 0.25); T.eq(cfg.maxLevel, 60); T.eq(cfg.requireBeaten, false); T.eq(cfg.announce, true)
  local got, mine = W.get(WORLD_ID)
  T.eq(mine, true); T.eq(got.maxBossLevel, 60)
  T.eq(W.sync(), false)
  T.eq(W.save(WORLD_ID, { chanceStartPercent = 80, chanceStepPercent = 2, maxBossLevel = 45, requireBeaten = true, announce = false }), true)
  T.eq(W.sync(), true, "the running world was saved again: its new values go in at the next raid")
  T.eq(cfg.chanceStart, 0.8); T.eq(cfg.maxLevel, 45); T.eq(cfg.requireBeaten, true)
  T.eq(W.save(WORLD_ID, { chanceStartPercent = 33, chanceStepPercent = 25, maxBossLevel = 60, requireBeaten = false, announce = true }), true)
  W.sync()
  for _, l in ipairs(logs) do T.notContains(l, WORLD_ID); T.notContains(l, other) end
  -- a new process reads the file again
  local cfg2 = baseCfg()
  local W2 = loneWorld(dir, cfg2, other)
  W2.sync()
  T.eq(cfg2.chanceStart, 0.4); T.eq(cfg2.requireBeaten, false); T.eq(cfg2.maxLevel, 100)
end)

T.test("W3 a world that goes back to config.lua: leaving it for a world with no settings restores config.lua's six values", function()
  local dir = freshDir("w3-back")
  local now = WORLD_ID
  local cfg = baseCfg()
  local W, logs = loneWorld(dir, cfg, function() return now end)
  T.eq(W.save(WORLD_ID, { chanceStartPercent = 50, chanceStepPercent = 1, maxBossLevel = 40, requireBeaten = false, announce = true }), true)
  W.sync()
  T.eq(cfg.chanceStart, 0.5); T.eq(cfg.maxLevel, 40)
  now = "FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF"
  W.sync()
  T.eq(cfg.chanceStart, 0.05); T.eq(cfg.chanceStep, 0.05); T.eq(cfg.maxLevel, 100); T.eq(cfg.requireBeaten, true); T.eq(cfg.announce, false)
  T.eq(logs[#logs], "world settings: none kept for this world, config.lua decides")
  now = nil                                                       -- the game does not say which world runs
  T.eq(W.sync(), false, "still config.lua: nothing said")
  now = "not a world id"
  T.eq(W.sync(), false)
end)

T.test("W3 what is refused: a name that is not a world, and a file that could not be used is never written over", function()
  local dir = freshDir("w3-refuse")
  local W = loneWorld(dir, baseCfg(), WORLD_ID)
  local ok, why = W.save("../evil", { chanceStartPercent = 1 })
  T.eq(ok, false); T.contains(why, "not a world")
  T.eq(fileText(dir .. "/world-settings.ini"), nil, "nothing written")
  local dir2 = freshDir("w3-toomany")
  local many = {}
  for i = 1, 201 do many[#many + 1] = string.format("[%032X]\nchanceStartPercent=9", i) end
  local f = assert(io.open(dir2 .. "/world-settings.ini", "wb")); f:write(table.concat(many, "\n")); f:close()
  local before = fileText(dir2 .. "/world-settings.ini")
  local cfg = baseCfg()
  local W2, logs = loneWorld(dir2, cfg, string.format("%032X", 1))
  W2.sync()
  T.eq(cfg.chanceStart, 0.05, "config.lua decides")
  T.contains(logs[1], "world-settings.ini cannot be used (more than 200 worlds): config.lua decides for every world, and the file is left as it is")
  local ok2, why2 = W2.save(WORLD_ID, { chanceStartPercent = 1 })
  T.eq(ok2, false); T.contains(why2, "left as it is")
  T.eq(fileText(dir2 .. "/world-settings.ini"), before, "the file is untouched")
end)

T.test("W3 an interrupted write: the whole new file waits beside the old name and is read at the next start", function()
  local dir = freshDir("w3-cut")
  local f = assert(io.open(dir .. "/world-settings.ini.new", "wb")); f:write(iniOf(WORLD_ID, { "chanceStartPercent=77" })); f:close()
  local cfg = baseCfg()
  local W = loneWorld(dir, cfg, WORLD_ID)
  W.sync()
  T.eq(cfg.chanceStart, 0.77)
end)

T.finish("test_flow_world")
