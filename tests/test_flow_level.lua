-- test_flow_level: the boss level, the goons, the minimum level.
-- Needs REPRISAL_MOD and REPRISAL_TEST_TMP. Run under lua5.4 and lua. The shared setup is in flow_lib.lua.
local here = debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*)/[^/]*$") or "."
package.path = here .. "/?.lua;" .. package.path
local T = require("lib")
local M = require("mock")
local mod = assert(os.getenv("REPRISAL_MOD"), "REPRISAL_MOD not set")
local F = require("flow_lib")
local cfgSource, rowOf, world, ALL7, NOGATE, NINJA = F.cfgSource, F.rowOf, F.world, F.ALL7, F.NOGATE, F.NINJA
local raid, bossWrites, play3, announced, levelOf, ITEMS = F.raid, F.bossWrites, F.play3, F.announced, F.levelOf, F.ITEMS
local chanceLines, fullRaid, isBoss, calls = F.chanceLines, F.fullRaid, F.isBoss, F.calls

local function origin() return { x = 0.0, y = 0.0, z = 0.0 } end

local function rep(level, n) local t = {}; for i = 1, n do t[i] = level end; return t end

local function cat(...) local t = {}; for _, l in ipairs({ ... }) do for _, v in ipairs(l) do t[#t + 1] = v end end; return t end

-- a world with one base at the origin (workers as given), and a raid on it played to the boss wave; returns the level and the log
local function pbRun(w, extra)
  local h = M.boot({ world = w, config = extra and cfgSource(extra) or nil })
  local inc = raid(w)
  play3(h, inc)
  return levelOf(inc, h), h
end

local function pbBase(level, workers) local w = M.newWorld(); w.addBase({ level = level or 0, pos = origin(), workers = workers }); return w end

local function findAllOfDuring(fn)
  local real, calls = _G.FindAllOf, {}
  _G.FindAllOf = function(n) calls[#calls + 1] = n; return real(n) end
  fn()
  _G.FindAllOf = real
  return calls
end

-- a world whose boss level comes out exactly `x`-based: base level 20 (+20%), one player and ten workers of level x
local function levelWorld(x)
  local w = M.newWorld({ items = ITEMS })
  w.addBase({ level = 20, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { x, x, x, x, x, x, x, x, x, x } })
  w.addPlayer({ level = x, pos = { x = 1000.0, y = 1000.0, z = 0.0 } })
  return w
end

T.test("P4 the level: players in the base and the 10 strongest Pals, plus the base level", function()
  local w = world()
  w.addPlayer({ level = 99, pos = { x = 200000.0, y = 0.0, z = 0.0 } })   -- far away: not in the base
  local h = M.boot({ world = w })
  local inc = raid(w)
  play3(h, inc)
  T.eq(levelOf(inc, h), 52)
  T.contains(h.logText(), "players in base=1 (levels 43) palbox read=0 (party 0, box 0)")
  T.contains(h.logText(), "workers read=10 top=10 (the 10 strongest base workers)")
end)

T.test("P4 the boss level bonus (levelBonus) raises the level before the clamp; the log says the bonus", function()
  local lv, h = pbRun((world()), "cfg.levelBonus = 50")
  T.eq(lv, 79, "52.46 +50% = 78.69, rounds to 79"); T.contains(h.logText(), "bonus=+50%")
  T.eq((pbRun((world()), "cfg.levelBonus = 100")), 100, "104.92 is clamped to the ceiling, 100")
  local lv0, h0 = pbRun((world()))
  T.eq(lv0, 52, "no bonus: as before"); T.contains(h0.logText(), "bonus=+0%")
end)

T.test("P4 only the 10 strongest Pals count", function()
  local w = M.newWorld()
  w.addBase({ level = 0, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 60, 60, 60, 60, 60, 60, 60, 60, 60, 60, 1, 1, 1, 1, 1 } })
  w.addPlayer({ level = 60, pos = { x = 0.0, y = 0.0, z = 0.0 } })
  local h = M.boot({ world = w })
  local inc = raid(w)
  play3(h, inc)
  T.eq(levelOf(inc, h), 60)
end)

T.test("P4 the roster cannot be read: players alone, one log line per failing step", function()
  local cases = {
    { { noDirector = true, workers = {} }, "roster not read (step 1 failed" },
    { { noContainer = true, workers = {} }, "roster not read (step 2 failed" },
  }
  for _, c in ipairs(cases) do
    local w = M.newWorld()
    local o = c[1]
    o.level, o.pos = 22, { x = 0.0, y = 0.0, z = 0.0 }
    w.addBase(o)
    w.addPlayer({ level = 40, pos = { x = 10.0, y = 10.0, z = 0.0 } })
    local h = M.boot({ world = w })
    local inc = raid(w)
    play3(h, inc)
    T.eq(levelOf(inc, h), 49, "40 + 22% = 48.8 -> 49")
    T.contains(h.logText(), c[2])
    T.contains(h.logText(), "the level uses the players alone")
  end
end)

T.test("P4 empty and broken worker slots are skipped, no slot past the end is read", function()
  local w = M.newWorld()
  local base = w.addBase({ level = 0, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { false, "bad", 50, 50 } })
  w.addPlayer({ level = 50, pos = { x = 0.0, y = 0.0, z = 0.0 } })
  local h = M.boot({ world = w })
  local inc = raid(w)
  play3(h, inc)
  T.eq(levelOf(inc, h), 50)
  T.eq(rawget(base.slots, "grew"), 0, "the slot array was never grown")
  T.contains(h.logText(), "1 worker slot(s) could not be read")
end)

T.test("PB the third is taken from the pooled Palbox and party of the players in the base", function()
  local w = pbBase(0, rep(90, 10))                                   -- base workers: no longer counted
  w.addPlayer({ level = 40, pos = origin(), box = rep(50, 10), party = rep(50, 2) })
  w.addPlayer({ level = 60, pos = origin(), box = rep(10, 28), partyById = rep(10, 5) })
  w.addPlayer({ level = 99, pos = { x = 200000.0, y = 0.0, z = 0.0 }, box = rep(99, 50) })   -- far away: not in the base
  local lv, h = pbRun(w)
  -- 12 Pals at 50 and 33 at 10: 45 Pals, 33% = 14 (floor of 14.85): twelve 50s and two 10s; with the players 40 and 60
  T.eq(lv, math.floor((40 + 60 + 12 * 50 + 2 * 10) / 16 + 0.5), "45 Pals, the strongest 14")
  T.eq(lv, 45)
  T.contains(h.logText(), "players in base=2 (levels 40,60) palbox read=45 (party 7, box 38) top=14 (33%): 50,50,50")
  T.notContains(h.logText(), "workers read")
  T.contains(h.logText(), "palShare=33")
end)

T.test("PB min 1 Pal: a small Palbox still counts its strongest", function()
  local w = pbBase(0, rep(90, 10))
  w.addPlayer({ level = 30, pos = origin(), box = { 70, 5, 5 } })    -- 3 Pals, 33% = 0.99
  local lv, h = pbRun(w)
  T.eq(lv, 50, "(30 + 70) / 2")
  T.contains(h.logText(), "top=1 (33%): 70 ")
end)

T.test("PB the share is the config: palShare 100 counts every Pal read", function()
  local w = pbBase(0)
  w.addPlayer({ level = 40, pos = origin(), box = { 60, 60, 20 } })
  local lv = pbRun(w, "cfg.palShare = 100")
  T.eq(lv, math.floor((40 + 60 + 60 + 20) / 4 + 0.5))
  local w2 = pbBase(0)
  w2.addPlayer({ level = 40, pos = origin(), box = { 60, 60, 20 } })
  T.eq((pbRun(w2, "cfg.palShare = 50")), 50, "50% of 3 Pals is 1: (40 + 60) / 2")
end)

T.test("PB 960 slots are read per player, the party first", function()
  local w = pbBase(0)
  w.addPlayer({ level = 30, pos = origin(), box = cat(rep(30, 958), rep(99, 40)), party = rep(30, 2) })
  local lv, h = pbRun(w, "cfg.palShare = 100")
  T.eq(lv, 30, "the slots past 960 (level 99) are never read")
  T.contains(h.logText(), "palbox read=960 (party 2, box 958)")
  T.contains(h.logText(), "hold more than 960 slots")
end)

T.test("PB the Dimensional Pal Storage is not read", function()
  local w = pbBase(0)
  w.addPlayer({ level = 40, pos = origin(), box = { 40, 40 }, dim = rep(99, 20) })
  M.watch({ "PalDimensionStorage" })
  local lv = pbRun(w, "cfg.palShare = 100")
  T.eq(#M.watchHits, 0, "the storage object is never touched")
  M.unwatch()
  T.eq(lv, 40)
end)

T.test("PB cached slots are preferred to the SlotArray", function()
  local w = pbBase(0)
  w.addPlayer({ level = 50, pos = origin(), box = { 30, 30 }, cached = { 70, 70 } })
  T.eq((pbRun(w, "cfg.palShare = 100")), 63, "(50 + 70 + 70) / 3: the cached slots")
end)

T.test("PB the Palbox falls back to the SlotArray when the cached slots are missing or empty", function()
  local w = pbBase(0)
  w.addPlayer({ level = 50, pos = origin(), box = { 30, 30 } })     -- no cached array at all
  T.eq((pbRun(w, "cfg.palShare = 100")), 37, "(50 + 30 + 30) / 3")
  local w2 = pbBase(0)
  w2.addPlayer({ level = 50, pos = origin(), box = { 30, 30 }, cached = {} })   -- readable but empty
  T.eq((pbRun(w2, "cfg.palShare = 100")), 37)
end)

T.test("PB the party is found by its container id, one container per player", function()
  local w = pbBase(0)
  w.addPlayer({ level = 40, pos = origin(), partyById = { 80, 80 } })
  w.addPlayer({ level = 40, pos = origin(), partyById = { 40 } })
  local lv, h = pbRun(w, "cfg.palShare = 100")
  T.eq(lv, math.floor((40 + 40 + 80 + 80 + 40) / 5 + 0.5), "each player's own container")
  T.contains(h.logText(), "palbox read=3 (party 3, box 0)")
end)

T.test("PB the failing steps are named, the Palbox still counts", function()
  local cases = {
    { { partyFail = "data" }, "palbox: party step 1 failed" },
    { { partyFail = "id" }, "palbox: party step 2 failed" },
    { { partyFail = "manager" }, "palbox: party step 3 failed: PalCharacterContainerManager is not found" },
    { { partyFail = "missing" }, "palbox: party step 4 failed" },
    { { boxFail = "storage" }, "palbox: box step 1 failed" },
    { { boxFail = "array" }, "palbox: box step 2 failed" },
    { { boxFail = "target" }, "palbox: box step 2 failed" },
  }
  for _, c in ipairs(cases) do
    local w = pbBase(0, {})
    local o = { level = 40, pos = origin(), box = { 60, 60 }, partyById = { 60 } }
    for k, v in pairs(c[1]) do o[k] = v end
    w.addPlayer(o)
    local lv, h = pbRun(w, "cfg.palShare = 100")
    T.contains(h.logText(), "level note: " .. c[2], c[2])
    T.truthy(lv ~= nil and lv >= 40, "a level is still prepared")
  end
  -- the player's Palbox read alone still gives the level
  local w = pbBase(0, {})
  w.addPlayer({ level = 40, pos = origin(), box = { 60, 60 }, partyById = { 60 }, partyFail = "id" })
  T.eq((pbRun(w, "cfg.palShare = 100")), 53, "the party is lost: (40 + 60 + 60) / 3 = 53.3")
end)

T.test("PB nothing readable for anyone: the base workers are the sample, one line", function()
  local w = pbBase(22, rep(43, 10))
  w.addPlayer({ level = 43, pos = origin() })                       -- no PalStorage, no OtomoData
  w.addPlayer({ level = 43, pos = origin(), box = {}, party = {} }) -- readable and empty
  local lv, h = pbRun(w)
  T.eq(lv, 52, "the old rule: 43 + 22%")
  T.eq(#h.linesWith("no Pal of any player's Palbox or party could be read"), 1, "said once")
  T.contains(h.logText(), "workers read=10 top=10 (the 10 strongest base workers): 43,43,43")
end)

T.test("PB a base with no player in it uses the base workers", function()
  local w = pbBase(0, rep(60, 12))
  w.addPlayer({ level = 60, pos = { x = 200000.0, y = 0.0, z = 0.0 }, box = rep(20, 30) })
  local lv, h = pbRun(w)
  T.eq(lv, 60)
  T.contains(h.logText(), "workers read=12 top=10")
end)

T.test("PB the level is still clamped to the minimum and the ceiling", function()
  local w = pbBase(50)
  w.addPlayer({ level = 90, pos = origin(), box = rep(95, 9) })
  local lv, h = pbRun(w)
  T.eq(lv, 100, "raw above 100"); T.contains(h.logText(), "clamped to max")
  local w2 = pbBase(0)
  w2.addPlayer({ level = 5, pos = origin(), box = rep(5, 9) })
  local lv2, h2 = pbRun(w2)
  T.eq(lv2, 20, "minLevel"); T.contains(h2.logText(), "clamped to min")
  local w3 = pbBase(50)
  w3.addPlayer({ level = 90, pos = origin(), box = rep(95, 9) })
  T.eq((pbRun(w3, "cfg.maxLevel = 80")), 80, "the configured ceiling")
end)

T.test("PB dev verb level shows the Palbox sample", function()
  local w = pbBase(22, rep(43, 10))
  local base = w.bases[1]
  w.addPlayer({ level = 43, pos = origin(), box = rep(43, 40), party = rep(43, 5) })
  local obs = M.newObject("PalInvaderBaseCampObserver", { TargetBaseCampID = { A = base.gid.A, B = base.gid.B, C = base.gid.C, D = base.gid.D }, bIsInvading = false })
  rawget(w.manager, "_p").Observers = M.tmap({ { base.gid, obs } })
  local h = M.boot({ world = w, config = cfgSource("cfg.dev = true") })
  local ok, text = h.send("level 1")
  T.truthy(ok, text)
  T.contains(text, "palbox read=45 (party 5, box 40) top=14 (33%): 43,43,43,43,43,43,43,43,43,43,...")
  T.contains(text, "-> 52"); T.notContains(text, "SecretPlayerName")
  local w2 = pbBase(22, rep(43, 10))
  local b2 = w2.bases[1]
  w2.addPlayer({ level = 43, pos = origin() })
  local o2 = M.newObject("PalInvaderBaseCampObserver", { TargetBaseCampID = { A = b2.gid.A, B = b2.gid.B, C = b2.gid.C, D = b2.gid.D }, bIsInvading = false })
  rawget(w2.manager, "_p").Observers = M.tmap({ { b2.gid, o2 } })
  local h2 = M.boot({ world = w2, config = cfgSource("cfg.dev = true") })
  ok, text = h2.send("level 1")
  T.truthy(ok, text); T.contains(text, "workers read=10 top=10 (the 10 strongest base workers)"); T.contains(text, "no Pal of any player's Palbox or party could be read")
end)

T.test("P4 clamps: up to the minimum, down to the game's cap", function()
  local w = M.newWorld()
  w.addBase({ level = 1, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = {} })
  w.addPlayer({ level = 5, pos = { x = 0.0, y = 0.0, z = 0.0 } })
  local h = M.boot({ world = w })
  local inc = raid(w)
  play3(h, inc)
  T.eq(levelOf(inc, h), 20)
  T.contains(h.logText(), "clamped to min")

  local w2 = M.newWorld({ cap = 50 })
  w2.addBase({ level = 30, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 60, 60 } })
  w2.addPlayer({ level = 60, pos = { x = 0.0, y = 0.0, z = 0.0 } })
  local h2 = M.boot({ world = w2, config = cfgSource("cfg.maxLevel = 0") })   -- 0: the game's own cap
  local inc2 = raid(w2)
  play3(h2, inc2)
  T.eq(levelOf(inc2, h2), 50)
  T.contains(h2.logText(), "clamped to max")
  T.contains(h2.logText(), "ceiling=50 (game cap)")
end)

T.test("P4 the game's cap cannot be read: the config fallback is used and said", function()
  local w = M.newWorld({ cap = false })
  w.addBase({ level = 30, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 90 } })
  w.addPlayer({ level = 90, pos = { x = 0.0, y = 0.0, z = 0.0 } })
  local h = M.boot({ world = w, config = cfgSource("cfg.maxLevel = 0") })   -- 0: the game's own cap, here unreadable
  local inc = raid(w)
  play3(h, inc)
  T.eq(levelOf(inc, h), 65)
  T.contains(h.logText(), "config.fallbackMaxLevel")
  T.contains(h.logText(), "PalGameSetting.CharacterMaxLevel is not readable")
end)

T.test("P4 no level at all: the boss is not placed, and it is said", function()
  local w = M.newWorld()
  w.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = {} })
  local h = M.boot({ world = w, config = cfgSource(NOGATE) })
  local inc = raid(w)
  play3(h, inc)
  T.eq(bossWrites(), 0)
  T.contains(h.logText(), "level not prepared at wave 1: no player level and no Pal level could be read")
  T.contains(h.logText(), "eligibility not known yet: the boss level is not prepared yet")
  T.contains(h.logText(), "no boss: the raid reached its last wave")
  T.eq(#h.linesWith("boss chance:"), 0, "no level, no eligibility, no roll")
end)

T.test("P5 goons below your level (the plain average, 43) are raised, a stronger goon is never lowered", function()
  local w = world()
  local h = M.boot({ world = w })
  local inc = raid(w)
  M.refill(inc, M.crowd(5)); h.wave(inc)
  M.refill(inc, M.crowd(7)); h.wave(inc)
  M.refill(inc, { { "Male_Ninja01", 39 }, { "Male_Ninja01", 10 }, { "Male_Ninja01", 43 }, { "Ninja_Bowgun", 80 }, { "Male_Ninja01", 42 } })
  h.wave(inc)
  local lv = h.memberLevels(inc)
  T.eq(lv[1], 52)
  T.eq(lv[2], 43, "10 -> 43"); T.eq(lv[3], 43, "43 stays"); T.eq(lv[4], 80, "80 is not lowered"); T.eq(lv[5], 43, "42 -> 43")
  T.eq(#lv, 5)
  T.contains(h.logText(), "goons: 2 of 4 raised to 43 (your level: the players and their strongest Pals)")
end)

T.test("P5 raiseGoons = false leaves the goons as the game made them", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource("cfg.raiseGoons = false") })
  local inc = raid(w)
  M.refill(inc, M.crowd(5)); h.wave(inc)
  M.refill(inc, M.crowd(7)); h.wave(inc)
  M.refill(inc, M.crowd(6, "Male_Ninja01", 10)); h.wave(inc)
  local lv = h.memberLevels(inc)
  T.eq(lv[1], 52); T.eq(lv[2], 10); T.eq(lv[6], 10)
  T.contains(h.logText(), "raiseGoons is off")
end)

T.test("P5 the escort level is the plain average: no base percentage, no bonus, no offset; an old goonLevelOffset line is noted", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource("cfg.goonLevelOffset = 2\ncfg.levelBonus = 50") })
  local inc = raid(w)
  M.refill(inc, M.crowd(5)); h.wave(inc)
  M.refill(inc, M.crowd(7)); h.wave(inc)
  M.refill(inc, M.crowd(3, "Male_Ninja01", 10)); h.wave(inc)
  T.eq(h.memberLevels(inc)[1], 79, "the boss: 52.46 +50%")
  T.eq(h.memberLevels(inc)[2], 43, "the escort: the average 43, the bonus and the base level aside")
  T.contains(h.logText(), "config goonLevelOffset is gone, ignored")
end)

T.test("R3 the boss wave runs no FindAllOf: the level was prepared at the waves before", function()
  local w = world()
  local h = M.boot({ world = w })
  local inc = raid(w)
  M.refill(inc, M.crowd(5)); h.wave(inc)
  M.refill(inc, M.crowd(7)); h.wave(inc)
  M.refill(inc, M.crowd(9))
  local calls = findAllOfDuring(function() h.fire(M.WAVE_PATH, inc) end)   -- the frame alone: the message's timer runs after it
  M.runOnce(0)
  T.eq(#calls, 0, "FindAllOf in the boss frame: " .. table.concat(calls, ","))
  T.eq(levelOf(inc, h), 52)
  T.contains(h.logText(), "(prepared at wave 2, outside the spawn frame)")
  T.contains(h.logText(), "players in base=1 (levels 43) palbox read=0 (party 0, box 0)")
  T.contains(h.logText(), "workers read=10 top=10 (the 10 strongest base workers)")
end)

T.test("R3 the prepared level is refreshed at each wave before the last", function()
  local w = world()
  local h = M.boot({ world = w })
  local inc = raid(w)
  M.refill(inc, M.crowd(5)); h.wave(inc)                    -- the timer after wave 1 prepares level 52
  w.addPlayer({ level = 63, pos = { x = 500.0, y = 500.0, z = 0.0 } })
  M.refill(inc, M.crowd(7)); h.wave(inc)                    -- the timer after wave 2 prepares it again: the new player counts
  M.refill(inc, M.crowd(9)); h.wave(inc)
  T.eq(levelOf(inc, h), 54)
  T.contains(h.logText(), "(prepared at wave 2, outside the spawn frame)")
end)

T.test("R3 a one-wave group's level is prepared at the raid's start, never in its frame", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. NOGATE) })
  local inc = announced(h, w, rowOf(w, "Invader_Group_NPC_Grade1_Hunter"), M.crowd(6, "Hunter_Bat", 10))
  local calls = findAllOfDuring(function() h.fire(M.WAVE_PATH, inc) end)   -- the frame alone: the message's timer runs after it
  M.runOnce(0)
  T.eq(#calls, 0, "FindAllOf in the only wave's frame: " .. table.concat(calls, ","))
  T.eq(levelOf(inc, h), 52)
  T.contains(h.logText(), "(prepared at the raid's start, outside the spawn frame)")
  T.notContains(h.logText(), "computed in the wave frame")
end)

T.test("R3 nothing prepared (the timers never ran): no roll, no boss, and nothing is worked out in the boss frame", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(NOGATE) })
  local inc = raid(w)
  local real = M.runOnce
  M.runOnce = function() return 0 end                       -- no game-thread timer runs between the waves
  M.refill(inc, M.crowd(5)); h.wave(inc)
  M.refill(inc, M.crowd(7)); h.wave(inc)
  M.refill(inc, M.crowd(9))
  local calls = findAllOfDuring(function() h.wave(inc) end)
  M.runOnce = real
  T.eq(#calls, 0)
  T.eq(bossWrites(), 0)
  T.eq(#h.linesWith("boss chance:"), 0, "no eligibility answer, so no roll")
  T.contains(h.logText(), "no boss: the raid reached its last wave")
end)

T.test("R3 a level that cannot be prepared is said at every wave, gives no roll and no boss", function()
  local w = M.newWorld()
  w.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = {} })
  local h = M.boot({ world = w, config = cfgSource(NOGATE) })
  local inc = raid(w)
  play3(h, inc)
  T.eq(bossWrites(), 0)
  T.contains(h.logText(), "level not prepared at wave 1: no player level and no Pal level could be read (tried again at the next wave)")
  T.eq(#h.linesWith("boss chance:"), 0)
end)

T.test("R7 with no character giving a state, no level is taken from the list order: the Pals count alone", function()
  local w = M.newWorld()
  w.addBase({ level = 0, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 50, 50, 50, 50, 50, 50, 50, 50, 50, 50 } })
  -- no controller either: a live controller would vouch for its character and give the state (round 4 review), a pairing by the
  -- controller and not by list order; this test is about the case where nothing pairs a state with a character
  w.addPlayer({ level = 60, pos = { x = 500000.0, y = 0.0, z = 0.0 }, noState = true, noController = true })
  w.addPlayer({ level = 20, pos = { x = 100.0, y = 0.0, z = 0.0 }, noState = true, noController = true })
  local st = w.byClass["PalPlayerState"]
  st[1], st[2] = st[2], st[1]                               -- the two lists come in no promised order
  local h = M.boot({ world = w })
  local inc = raid(w)
  play3(h, inc)
  T.eq(levelOf(inc, h), 50, "ten level-50 Pals, no player level")
  T.contains(h.logText(), "players in base=1 (levels ) palbox read=0 (party 0, box 0) workers read=10")
end)

T.test("R3 the minimum level: level 59 against a minimum of 60 gives no boss, level 60 gives it", function()
  local function play(x, min)
    local w = levelWorld(x)
    local h = M.boot({ world = w, config = cfgSource(NOGATE .. "\ncfg.minBossLevel = { GYM_MoonQueen = " .. min .. " }") })
    local inc = fullRaid(h, w)
    return h, inc
  end
  local h59, i59 = play(49, 60)
  T.contains(h59.logText(), "boss level 59", "the world makes level 59")
  T.falsy(isBoss(h59, i59), "59 < 60: too bad")
  T.contains(h59.logText(), "raid not eligible: boss level 59 is below the minimum 60 of GYM_MoonQueen: no roll")
  T.eq(bossWrites(), 0)
  T.eq(#chanceLines(h59), 0, "no roll")
  local h60, i60 = play(50, 60)
  T.contains(h60.logText(), "-> 60", "the world makes level 60")
  T.truthy(isBoss(h60, i60), "60 >= 60: the boss comes")
  T.eq(h60.members(i60)[1], "GYM_MoonQueen/60/no")
  -- the minimum is tested after the clamp: a ceiling below the minimum means the boss never comes
  local w = levelWorld(70)
  local h = M.boot({ world = w, config = cfgSource(NOGATE .. "\ncfg.maxLevel = 50\ncfg.minBossLevel = { GYM_MoonQueen = 55 }") })
  local inc = fullRaid(h, w)
  T.falsy(isBoss(h, inc), "level 90 clamped to the ceiling 50, below the minimum 55")
  T.contains(h.logText(), "config minBossLevel GYM_MoonQueen = 55 is above maxLevel 50: that boss can never come")
  -- a boss with no minimum line has none
  local w2 = levelWorld(10)
  local h2 = M.boot({ world = w2, config = cfgSource(NOGATE .. "\ncfg.minBossLevel = { GYM_Horus = 99 }") })
  T.truthy(isBoss(h2, fullRaid(h2, w2)))
  -- the shipped table, applied: Saya's shipped minimum is 55
  local shipped = NOGATE .. "\nlocal real = dofile(" .. string.format("%q", mod .. "/config.lua") .. ")\ncfg.minBossLevel = real.minBossLevel"
  local w3 = levelWorld(40)
  local h3 = M.boot({ world = w3, config = cfgSource(shipped) })
  T.falsy(isBoss(h3, fullRaid(h3, w3)), "level 48 is below Saya's 55")
  T.contains(h3.logText(), "raid not eligible: boss level 48 is below the minimum 55 of GYM_MoonQueen")
  T.contains(h3.logText(), "minBossLevel=GYM_BlackGriffon=50,GYM_ElecPanda=20")
  T.contains(h3.logText(), "GYM_MoonQueen=55,GYM_SnowTigerBeastman=60,GYM_ThunderDragonMan=30")
  local w4 = levelWorld(50)
  local h4 = M.boot({ world = w4, config = cfgSource(shipped) })
  T.truthy(isBoss(h4, fullRaid(h4, w4)), "level 60 is above it")
end)

T.test("R3 a level that falls between the roll and the boss wave is not taken: the earlier level stays, the boss comes (PK 2026-12-06)", function()
  local w = M.newWorld({ items = ITEMS })
  w.addBase({ level = 0, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = {} })
  local p = w.addPlayer({ level = 60, pos = { x = 1000.0, y = 1000.0, z = 0.0 } })
  local h = M.boot({ world = w, config = cfgSource(NOGATE .. "\ncfg.chanceStart = 0.05\ncfg.chanceStep = 0.05\ncfg.minBossLevel = { GYM_MoonQueen = 55 }") })
  M.script({ 0.01 })
  local inc = announced(h, w, NINJA, M.crowd(5))
  h.wave(inc)                                                -- level 60 at the start: eligible, the roll says boss
  T.contains(h.logText(), "the roll says boss")
  rawget(p.char, "_p").CharacterParameterComponent = M.newObject("PalCharacterParameterComponent", { GetLevel = function() return 5 end })
  M.refill(inc, M.crowd(7)); h.wave(inc)                     -- the refresh reads level 20 (the floor): not taken
  M.refill(inc, M.crowd(9)); h.wave(inc)
  T.eq(bossWrites(), 1)
  T.truthy(isBoss(h, inc), "the boss comes at the level read while the player stood in the base")
  T.truthy(#h.linesWith("boss level kept at ") >= 1, "the lower reading is said and not taken")
  T.contains(h.logText(), "the reading at wave 2 gives 20")
  T.eq(#h.linesWith("boss NOT placed"), 0)
  T.eq(#h.linesWith("goes back to"), 1)
end)

T.finish("test_flow_level")
