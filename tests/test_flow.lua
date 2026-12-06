-- The mod end to end on the mock loader: boot, hooks, waves, boss rewrite, loot, log, developer interface,
-- and the rules of fact 7 as behaviour. Needs REPRISAL_MOD and REPRISAL_TEST_TMP. Run under lua5.4 and lua.
local here = debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*)/[^/]*$") or "."
package.path = here .. "/?.lua;" .. package.path
local T = require("lib")
local M = require("mock")
local mod = assert(os.getenv("REPRISAL_MOD"), "REPRISAL_MOD not set")

local function cfgSource(extra)
  local f = assert(io.open(mod .. "/config.lua", "r"))
  local text = f:read("a")
  f:close()
  -- the tests run with a chance of 1 and no minimum level (the rising chance and the minimum levels have tests of their own, which set them)
  -- bossChoice "faction" is the default of the tests, the first behaviour: most of them are about a raid and its own faction's
  -- boss. The random mode's tests say so in their extra lines (RANDOM below).
  return "local cfg = (function()\n" .. text .. "\nend)()\ncfg.chanceStart = 1.0\ncfg.minBossLevel = {}\ncfg.bossChoice = \"faction\"\n" .. (extra or "") .. "\nreturn cfg\n"
end

local function rowOf(w, group)
  for _, r in ipairs(M.invaderRows) do if r[2] == group and r[3] == 1 then return r[1] end end
  error("no wave-1 row for " .. group)
end

-- a world with one base (level 22, ten level-43 workers), one level-43 player standing in it
local function world(opts)
  local w = M.newWorld(opts)
  local base = w.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } })
  local p = w.addPlayer({ level = 43, pos = { x = 1000.0, y = 1000.0, z = 0.0 } })
  return w, base, p
end

-- the shipped config turns all seven on; the tests that need them pin the same seven in a test-only config, so they do not move with config.lua
local ALL7 = "cfg.bosses = { Hunter = 'GYM_ElecPanda', Believer = 'GYM_LilyQueen', FireCult = 'GYM_ThunderDragonMan', Police = 'GYM_Horus', Labman = 'GYM_BlackGriffon', Ninja = 'GYM_MoonQueen', Viking = 'GYM_SnowTigerBeastman' }"

-- the gate is on in the shipped config; tests of what comes after it (a one-wave group, a level that cannot be read, a timer that
-- never runs) switch it off, and the A1 tests below play the gate itself
local NOGATE = "cfg.requireBeaten = false"

local NINJA = "139"   -- wave-1 row of Invader_Group_NPC_Grade3_Ninja: 3 waves
local function raid(w, row) return w.newIncident({ row = row or NINJA, members = M.crowd(5) }) end

local function bossWrites()
  local n = 0
  for _, wr in ipairs(M.writes) do if wr:find("member.CharacterID=GYM_", 1, true) then n = n + 1 end end
  return n
end

-- play the three waves of a ninja raid on one incident
local function play3(h, inc, counts)
  counts = counts or { 5, 7, 9 }
  for i, n in ipairs(counts) do
    M.refill(inc, M.crowd(n))
    h.wave(inc)
  end
end

-- ================================================================ P1 which raids

T.test("P1 a ninja raid gets GYM_MoonQueen in slot 1 of its last wave, the rest stay goons", function()
  local w = world()
  local h = M.boot({ world = w })
  local inc = raid(w)
  M.refill(inc, M.crowd(5)); h.wave(inc)
  M.refill(inc, M.crowd(7)); h.wave(inc)
  T.eq(#M.writes, 0, "waves 1 and 2 write nothing")
  M.refill(inc, M.crowd(9)); h.wave(inc)
  local m = h.members(inc)
  T.eq(#m, 9, "the array keeps its length")
  T.eq(m[1], "GYM_MoonQueen/52/no")
  for i = 2, 9 do T.eq(m[i], "Male_Ninja01/39/no", "goon " .. i .. " is the game's own") end
end)

T.test("P1 a monster group raid is never touched, in any wave", function()
  local w = world()
  local h = M.boot({ world = w })
  local inc = w.newIncident({ row = rowOf(w, "Invader_Group_Monster_Grade3_Basic"), members = M.crowd(5, "SheepBall", 20) })
  for _, n in ipairs({ 5, 7, 9 }) do M.refill(inc, M.crowd(n, "SheepBall", 20)); h.wave(inc) end
  T.eq(#M.writes, 0)
  T.contains(h.logText(), "is not a human faction group")
  T.eq(#h.linesWith("wave 3/"), 0)
end)

T.test("P1 Sorajima has no boss: the raid is left alone", function()
  local w = world()
  local h = M.boot({ world = w })
  local inc = w.newIncident({ row = rowOf(w, "Invader_Group_NPC_Grade1_Sorajima"), members = M.crowd(3) })
  h.wave(inc)
  T.eq(#M.writes, 0)
  T.contains(h.logText(), "no boss for faction Sorajima")
end)

T.test("P1 a negotiator visit (type 2) is ignored, even on a ninja row", function()
  local w = world()
  local h = M.boot({ world = w })
  local inc = w.newIncident({ row = NINJA, invaderType = 2, members = { { "U_Negotiator", 10 } } })
  for _ = 1, 4 do h.wave(inc) end
  T.eq(#M.writes, 0)
  T.eq(#h.linesWith(" of Invader_Group"), 0)
end)

T.test("P1 a context that is not an invader incident is ignored", function()
  local w = world()
  local h = M.boot({ world = w })
  local other = M.newObject("SomethingElse", { InvaderType = 1, ChosenInvaderDataRowName = M.fname(NINJA) })
  h.wave(other)
  T.eq(#M.writes, 0)
  T.eq(#h.linesWith(" of Invader_Group"), 0)
end)

T.test("P1 a boss id that is not a monster row is dropped at load, with a log line", function()
  local w = world({ bosses = { "GYM_ElecPanda" } })
  w.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43 } })
  local h = M.boot({ world = w, config = cfgSource(ALL7) })
  T.contains(h.logText(), "boss GYM_MoonQueen (Ninja) dropped: not a row of the monster character table")
  T.contains(h.logText(), "bosses kept: Hunter=GYM_ElecPanda")
  local inc = raid(w)
  play3(h, inc)
  T.eq(bossWrites(), 0, "Ninja has no boss any more")
  T.contains(h.logText(), "no boss for faction Ninja")
end)

T.test("P1 with no monster table readable, no boss is kept", function()
  local w = world({ noMonsterTable = true })
  local h = M.boot({ world = w })
  local inc = raid(w)
  play3(h, inc)
  T.eq(bossWrites(), 0)
  T.contains(h.logText(), "monster character table not readable")
end)

-- ================================================================ P3 last wave

-- A raid the way the game makes it: OnInitialized fires with no row chosen and no member (about ten seconds before the first
-- wave), then the row is chosen, the members arrive and the first wave starts.
local function announced(h, w, row, members, o)
  o = o or {}
  local inc = w.newIncident({ lateRow = true, row = row, members = {}, base = o.base, name = o.name })
  h.init(inc)
  M.choose(inc, row)
  M.refill(inc, members)
  return inc
end

T.test("P3 a one-wave group gets its boss in its only wave, through the early hook (gate off or on)", function()
  for _, extra in ipairs({ NOGATE, "" }) do
    local w = world()
    local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. extra) })
    local inc = announced(h, w, rowOf(w, "Invader_Group_NPC_Grade1_Hunter"), M.crowd(6, "Hunter_Bat", 10))
    h.wave(inc)
    T.eq(h.members(inc)[1], "GYM_ElecPanda/52/no", "gate " .. (extra == "" and "on" or "off"))
    T.eq(#h.members(inc), 6)
  end
end)

T.test("P3 never twice in one raid: a fourth fire, or the last wave again", function()
  local w = world()
  local h = M.boot({ world = w })
  local inc = raid(w)
  play3(h, inc)
  T.eq(bossWrites(), 1)
  M.refill(inc, M.crowd(9)); h.wave(inc)
  M.refill(inc, M.crowd(9)); h.wave(inc)
  T.eq(bossWrites(), 1, "the member list of a later fire is left alone")
  T.eq(h.members(inc)[1], "Male_Ninja01/39/no")
end)

T.test("P3 two raids at once keep their own wave counts", function()
  local w = world()
  w.addBase({ level = 10, pos = { x = 90000.0, y = 0.0, z = 0.0 }, workers = { 30 } })
  local h = M.boot({ world = w })
  local a = w.newIncident({ row = NINJA, members = M.crowd(5), base = w.bases[1] })
  local b = w.newIncident({ row = NINJA, members = M.crowd(5), base = w.bases[2] })
  M.refill(a, M.crowd(5)); h.wave(a)
  M.refill(b, M.crowd(5)); h.wave(b)
  M.refill(a, M.crowd(7)); h.wave(a)
  M.refill(b, M.crowd(7)); h.wave(b)
  M.refill(a, M.crowd(9)); h.wave(a)
  T.eq(h.members(a)[1]:sub(1, 4), "GYM_")
  T.eq(h.members(b)[1], "Male_Ninja01/39/no", "raid b is still at wave 2")
  M.refill(b, M.crowd(9)); h.wave(b)
  T.eq(h.members(b)[1]:sub(1, 4), "GYM_")
  T.eq(bossWrites(), 2)
end)

T.test("P3 a raid that restarts after a long silence counts from wave 1 again", function()
  local w = world()
  local h = M.boot({ world = w, clock = 5000 })
  local inc = raid(w)
  M.refill(inc, M.crowd(5)); h.wave(inc)
  M.refill(inc, M.crowd(7)); h.wave(inc)
  M.clock = M.clock + 3600
  M.refill(inc, M.crowd(9)); h.wave(inc)
  T.eq(bossWrites(), 0, "an hour later this is wave 1 of a new raid, not wave 3")
end)

T.test("P3 a mod started mid-raid never puts the boss early", function()
  local w = world()
  local h = M.boot({ world = w })
  local inc = raid(w)
  M.refill(inc, M.crowd(7), { handles = 5 }); h.wave(inc)   -- the first wave this mod sees is the game's wave 2 (5 handles)
  M.refill(inc, M.crowd(9)); h.wave(inc)
  T.eq(bossWrites(), 0)
end)

-- ================================================================ P4 boss level
-- The players of these P4 tests (and of the world() helper) have no Palbox and no party: no Pal of any player can be read, so the level
-- takes the fallback, the 10 strongest base workers. The new rule (the Palbox and party of the players) has the PB tests below.

local function levelOf(inc, h) return tonumber(h.members(inc)[1]:match("/(%d+)/")) end

T.test("P4 the level: players in the base and the 10 strongest Pals, plus the base level", function()
  local w = world()
  w.addPlayer({ level = 99, pos = { x = 200000.0, y = 0.0, z = 0.0 } })   -- far away: not in the base
  local h = M.boot({ world = w })
  local inc = raid(w)
  play3(h, inc)
  T.eq(levelOf(inc, h), 52)
  T.contains(h.logText(), "players in base=1 (levels 43) palbox read=0 (party 0, box 0) workers read=10 top=10 (the 10 strongest base workers)")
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

-- ================================================================ PB boss level from the players' Palbox and party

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

T.test("PB the third is taken from the pooled Palbox and party of the players in the base", function()
  local w = pbBase(0, rep(90, 10))                                   -- base workers: no longer counted
  w.addPlayer({ level = 40, pos = origin(), box = rep(50, 10), party = rep(50, 2) })
  w.addPlayer({ level = 60, pos = origin(), box = rep(10, 28), partyById = rep(10, 5) })
  w.addPlayer({ level = 99, pos = { x = 200000.0, y = 0.0, z = 0.0 }, box = rep(99, 50) })   -- far away: not in the base
  local lv, h = pbRun(w)
  -- 12 Pals at 50 and 33 at 10: 45 Pals, 33% = 14 (floor of 14.85): twelve 50s and two 10s; with the players 40 and 60
  T.eq(lv, math.floor((40 + 60 + 12 * 50 + 2 * 10) / 16 + 0.5), "45 Pals, the strongest 14")
  T.eq(lv, 45)
  T.contains(h.logText(), "players in base=2 (levels 40,60) palbox read=45 (party 7, box 38) top=14 (33%): 50,50,50,50,50,50,50,50,50,50,...")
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
  T.contains(h.logText(), "palbox read=0 (party 0, box 0) workers read=10 top=10 (the 10 strongest base workers): 43,43,43,43,43,43,43,43,43,43")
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

-- ================================================================ P5 goons

T.test("P5 goons below boss level - 15 are raised, a stronger goon is never lowered", function()
  local w = world()
  local h = M.boot({ world = w })
  local inc = raid(w)
  M.refill(inc, M.crowd(5)); h.wave(inc)
  M.refill(inc, M.crowd(7)); h.wave(inc)
  M.refill(inc, { { "Male_Ninja01", 39 }, { "Male_Ninja01", 10 }, { "Male_Ninja01", 37 }, { "Ninja_Bowgun", 80 }, { "Male_Ninja01", 36 } })
  h.wave(inc)
  local lv = h.memberLevels(inc)
  T.eq(lv[1], 52)
  T.eq(lv[2], 37, "10 -> 37"); T.eq(lv[3], 37, "37 stays"); T.eq(lv[4], 80, "80 is not lowered"); T.eq(lv[5], 37, "36 -> 37")
  T.eq(#lv, 5)
  T.contains(h.logText(), "goons: 2 of 4 raised to 37")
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

T.test("P5 the offset is the config's", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource("cfg.goonLevelOffset = 2") })
  local inc = raid(w)
  M.refill(inc, M.crowd(5)); h.wave(inc)
  M.refill(inc, M.crowd(7)); h.wave(inc)
  M.refill(inc, M.crowd(3, "Male_Ninja01", 10)); h.wave(inc)
  T.eq(h.memberLevels(inc)[2], 50)
end)

-- ================================================================ P6 loot (the table is loot.lua; A2)

-- every item id loot.lua can name, so the mock's item table knows them all
local function lootItems(skip)
  local raw = dofile(mod .. "/loot.lua")
  local set = {}
  for _, br in pairs(raw.brackets) do
    for _, key in ipairs({ "always", "soul", "extra" }) do for _, l in ipairs(br[key] or {}) do set[l.item] = true end end
  end
  set.PalCrystal_Ex, set.PalItem_ToSell_01 = true, true   -- the alphas' own drop in the mock's DT_PalDropItem
  for _, e in pairs(raw.bosses) do
    for _, n in ipairs(e.cards) do set["SkillCard_" .. n] = true end
    for _, n in ipairs(e.books) do set["WorkSuitability_AddTicket_" .. n] = true end
  end
  local list = {}
  for id in pairs(set) do if not (skip and skip[id]) then list[#list + 1] = id end end
  table.sort(list)
  return list
end
local ITEMS = lootItems()
local function lworld(opts)
  opts = opts or {}
  opts.items = opts.items or ITEMS
  return world(opts)
end

local function bossRaid(h, w)
  local inc = raid(w)
  play3(h, inc)
  return inc
end

local function granted(w, item)
  local n = 0
  for _, g in ipairs(w.grants) do if g.item == item then n = n + g.count end end
  return n
end

T.test("P6 loot: an unknown item id is dropped at load and its line only, never granted", function()
  local w, base, p = lworld({ items = lootItems({ DogCoin = true }) })
  local h = M.boot({ world = w })
  T.contains(h.logText(), "item DogCoin is not a row of the item table")
  T.eq(#h.linesWith("item DogCoin is not a row"), 9, "one note per bracket of the tower table")
  T.contains(h.logText(), "loot kept: ")
  local inc = bossRaid(h, w)
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  T.eq(granted(w, "DogCoin"), 0, "the fake item is never given")
  T.truthy(p.counts.Money >= 4400 and p.counts.Money <= 10000, "the other lines are: Money " .. tostring(p.counts.Money))
  T.truthy(p.counts.PalSphere_Tera and p.counts.PalSphere_Master and p.counts.PalUpgradeStone2 or p.counts.PalUpgradeStone3)
end)

T.test("P6 loot: with no readable item table nothing is kept and a boss death grants nothing", function()
  local w, base, p = lworld({ noItemTable = true })
  local h = M.boot({ world = w })
  T.contains(h.logText(), "item table not readable yet")
  local inc = bossRaid(h, w)
  T.contains(h.members(inc)[1], "GYM_MoonQueen", "the boss still comes")
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  T.eq(#w.grants, 0)
end)

T.test("P6 loot: granted once per boss death, even when the death fires twice", function()
  local w, base, p = lworld()
  local h = M.boot({ world = w })
  local inc = bossRaid(h, w)
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  local gold = p.counts.Money
  T.truthy(gold and gold >= 4400 and gold <= 10000, "gold of bracket 50 once: " .. tostring(gold))
  T.eq(#h.linesWith("loot granted"), 1)
  T.contains(h.logText(), "loot granted: bracket 50 (boss level 52, members of the raided clan in the base (the boss's place could not be read)) | 1 receiving player(s), 0 failed, 0 connected player(s) not receiving")
  T.eq(#h.linesWith("loot receiver"), 1)
end)

T.test("P6 loot: a member who fought the boss away from the base receives where it died; the base still counts (PK 2026-12-06)", function()
  local w, base, home = lworld()
  local out = w.addPlayer({ level = 50, pos = { x = 50000.0, y = 0.0, z = 0.0 } })      -- out where the raiders were hit
  local away = w.addPlayer({ level = 50, pos = { x = 0.0, y = 90000.0, z = 0.0 } })     -- near neither
  local stranger = w.addPlayer({ level = 50, pos = { x = 50100.0, y = 0.0, z = 0.0 }, guild = 999 })
  local h = M.boot({ world = w })
  local inc = bossRaid(h, w)
  h.dead(inc, "GYM_MoonQueen", { x = 54000.0, y = 0.0, z = 0.0 }); M.runOnce()
  T.truthy(out.counts.Money, "the member next to the boss when it died")
  T.truthy(home.counts.Money, "the member in the base")
  T.eq(away.counts.Money, nil, "a member near neither")
  T.eq(stranger.counts.Money, nil, "another clan, next to the boss")
  T.contains(h.logText(), "members of the raided clan in the base or near the boss) | 2 receiving player(s), 0 failed, 2 connected player(s) not receiving")
end)

T.test("P6 loot: only members of the raided clan standing within the radius, never another player", function()
  local w, base, near = lworld()
  local edge = w.addPlayer({ level = 50, pos = { x = 7000.0, y = 0.0, z = 0.0 } })
  local far = w.addPlayer({ level = 50, pos = { x = 50000.0, y = 0.0, z = 0.0 } })
  local nowhere = w.addPlayer({ level = 50 })
  local over = w.addPlayer({ level = 50, pos = { x = 7001.0, y = 0.0, z = 0.0 } })
  local stranger = w.addPlayer({ level = 50, pos = { x = 100.0, y = 0.0, z = 0.0 }, guild = 999 })
  local h = M.boot({ world = w })
  local inc = bossRaid(h, w)
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  T.truthy(near.counts.Money and edge.counts.Money, "the member in the base and the one at the edge")
  T.eq(far.counts.Money, nil, "a member far away"); T.eq(nowhere.counts.Money, nil, "unknown position"); T.eq(over.counts.Money, nil, "just outside")
  T.eq(stranger.counts.Money, nil, "standing in the base but of another clan")
  T.contains(h.logText(), "2 receiving player(s), 0 failed, 4 connected player(s) not receiving")
end)

T.test("P6 loot: lootTo = anyone in base gives to every player in the radius, clan or not", function()
  local w, base, near = lworld()
  local stranger = w.addPlayer({ level = 50, pos = { x = 100.0, y = 0.0, z = 0.0 }, guild = 999 })
  local far = w.addPlayer({ level = 50, pos = { x = 50000.0, y = 0.0, z = 0.0 } })
  local h = M.boot({ world = w, config = cfgSource("cfg.lootTo = 'anyone in base'") })
  local inc = bossRaid(h, w)
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  T.truthy(near.counts.Money and stranger.counts.Money)
  T.eq(far.counts.Money, nil)
  T.contains(h.logText(), "anyone in the base (the boss's place could not be read)) | 2 receiving player(s)")
end)

T.test("P6 loot: each receiving player gets his own rolls", function()
  local w, base, p1 = lworld()
  local p2 = w.addPlayer({ level = 43, pos = { x = 500.0, y = 500.0, z = 0.0 } })
  local h = M.boot({ world = w })
  local inc = bossRaid(h, w)
  -- bracket 50: 4 ranged sure lines, the Soul pick and count, LvUP_01 (hit, count), the book (hit, pick), the card (hit) = 11 draws
  local c = M.script({ 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 })          -- the first player: every draw at the bottom; then 0.999 for the second
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  T.eq(p1.counts.Money, 4400, "player 1 rolled the lowest")
  T.eq(p1.counts.PalUpgradeStone2, 5); T.eq(p1.counts.LvUP_01, 1); T.eq(p1.counts.WorkSuitability_AddTicket_Handcraft, 1); T.eq(p1.counts.SkillCard_AirBlade, 1)
  T.eq(p2.counts.Money, 4400 + math.floor(0.999 * 5601), "player 2 rolled the highest the draws give, not a copy of player 1")
  T.eq(p2.counts.PalUpgradeStone3, 5); T.eq(p2.counts.LvUP_01, nil, "a miss"); T.eq(p2.counts.SkillCard_AirBlade, nil)
  T.eq(p2.counts.Money ~= p1.counts.Money, true)
  T.eq(#h.linesWith("loot receiver"), 2); T.contains(h.logText(), "2 receiving player(s)")
end)

T.test("P6 loot: the loot follows the boss level, not the boss: bracket 100 and bracket 20", function()
  local w = M.newWorld({ items = ITEMS, cap = 120 })
  w.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 90, 90, 90, 90, 90, 90, 90, 90, 90, 90 } })
  local p = w.addPlayer({ level = 90, pos = { x = 100.0, y = 0.0, z = 0.0 } })
  local h = M.boot({ world = w, config = cfgSource("cfg.maxLevel = 0") })   -- 0: the game's own cap (here 120)
  local inc = bossRaid(h, w)
  T.eq(levelOf(inc, h), 110)
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  T.truthy(p.counts.PalSphere_Ancient_2 and p.counts.PalSphere_Ancient_2 >= 5 and p.counts.PalSphere_Ancient_2 <= 10)
  T.truthy(p.counts.Money >= 42000 and p.counts.Money <= 84000); T.eq(p.counts.PalSphere_Ancient_1, nil)
  T.contains(h.logText(), "loot granted: bracket 100 (boss level 110")
  local w2 = M.newWorld({ items = ITEMS })
  w2.addBase({ level = 1, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = {} })
  local p2 = w2.addPlayer({ level = 10, pos = { x = 100.0, y = 0.0, z = 0.0 } })
  local h2 = M.boot({ world = w2 })
  local inc2 = bossRaid(h2, w2)
  T.eq(levelOf(inc2, h2), 20, "the floor")
  h2.dead(inc2, "GYM_MoonQueen"); M.runOnce()
  T.truthy(p2.counts.PalSphere and p2.counts.Money <= 1800); T.eq(p2.counts.SkillCard_AirBlade, nil, "no card below bracket 40")
  T.contains(h2.logText(), "loot granted: bracket 20 (boss level 20")
end)

T.test("R2 the ceiling goes above the game's cap: maxLevel 100 over a cap of 80 reaches brackets 90 and 100", function()
  local function levelAt(cfgExtra, cap, lvl)
    local w = M.newWorld({ items = ITEMS, cap = cap })
    w.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { lvl, lvl, lvl, lvl, lvl, lvl, lvl, lvl, lvl, lvl } })
    w.addPlayer({ level = lvl, pos = { x = 100.0, y = 0.0, z = 0.0 } })
    local h = M.boot({ world = w, config = cfgSource(cfgExtra) })
    local inc = bossRaid(h, w)
    return levelOf(inc, h), h, w
  end
  T.eq((levelAt("", 80, 90)), 100, "the shipped maxLevel = 100 is honoured over the cap of 80")
  T.eq((levelAt("cfg.maxLevel = 100", 80, 70)), 85, "70 + 22% is 85: above the cap, below the ceiling")
  T.eq((levelAt("cfg.maxLevel = 95", 120, 90)), 95)
  T.eq((levelAt("cfg.maxLevel = 0", 80, 90)), 80, "0 still means the game's cap")
  T.eq((levelAt("cfg.maxLevel = 50", 80, 90)), 50)
  -- the brackets: a boss of level 85 drops the 80 bracket, level 95 the 90 bracket, level 100 the 100 bracket
  for _, c in ipairs({ { 70, 85, 80 }, { 78, 95, 90 }, { 82, 100, 100 } }) do
    local w = M.newWorld({ items = ITEMS, cap = 80 })
    w.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { c[1], c[1], c[1], c[1], c[1], c[1], c[1], c[1], c[1], c[1] } })
    local p = w.addPlayer({ level = c[1], pos = { x = 100.0, y = 0.0, z = 0.0 } })
    local h = M.boot({ world = w })
    local inc = bossRaid(h, w)
    T.eq(levelOf(inc, h), c[2], "boss level for " .. c[1])
    h.dead(inc, "GYM_MoonQueen"); M.runOnce()
    T.contains(h.logText(), "loot granted: bracket " .. c[3] .. " (boss level " .. c[2], "bracket of level " .. c[2])
  end
  local _, h = levelAt("", 80, 90)
  T.notContains(h.logText(), "game cap (below config.maxLevel)")
end)

T.test("P6 loot: nothing for a goon, for an untracked raid, or before the boss wave", function()
  local w, base, p = lworld()
  local h = M.boot({ world = w })
  local inc = raid(w)
  M.refill(inc, M.crowd(5)); h.wave(inc)
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()                      -- the id of the boss, but no boss was placed
  T.eq(#w.grants, 0)
  M.refill(inc, M.crowd(7)); h.wave(inc)
  M.refill(inc, M.crowd(9)); h.wave(inc)
  h.dead(inc, "Male_Ninja01"); h.dead(inc, "Male_Ninja01")
  T.eq(#w.grants, 0, "goon deaths give nothing")
  local other = raid(w)
  h.dead(other, "GYM_MoonQueen"); M.runOnce()
  T.eq(#w.grants, 0, "a raid this mod does not track")
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  T.truthy(#w.grants > 5, "the boss gives its loot")
end)

T.test("B1 raid bodies: every dead raider, goon, Pal or boss, of any raid, is given its life span from a queued task; the loot still comes", function()
  local w, base, p = lworld()
  local h = M.boot({ world = w })
  T.eq(#h.linesWith("bodySeconds=5"), 1, "the config line says it")
  local inc = raid(w)
  M.refill(inc, M.crowd(5)); h.wave(inc)
  h.dead(inc, "Male_Ninja01"); h.dead(inc, "Male_Ninja01")
  T.eq(#w.lifespans, 0, "nothing is called in the death frame")
  M.runOnce()
  T.eq(#w.lifespans, 2)
  for _, l in ipairs(w.lifespans) do T.eq(l.seconds, 5.0); T.falsy(l.inFrame, "called from a queued task") end
  local other = raid(w)                                         -- a raid this mod does not track (a raid of Pals, say)
  h.dead(other, "SheepBall"); M.runOnce()
  T.eq(#w.lifespans, 3, "every raid, tracked or not")
  M.refill(inc, M.crowd(7)); h.wave(inc)
  M.refill(inc, M.crowd(9)); h.wave(inc)
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  T.eq(#w.lifespans, 4, "the boss's body too")
  T.truthy(#w.grants > 5, "and its loot is granted")
  T.eq(#h.linesWith("raid bodies: each dead raider of this raid goes 5 s after its death"), 2, "one line per raid")
end)

T.test("B1 raid bodies: bodySeconds = 0 leaves every body to the game; a value out of range is refused with a note", function()
  local w = lworld()
  local h = M.boot({ world = w, config = cfgSource("cfg.bodySeconds = 0") })
  local inc = raid(w)
  M.refill(inc, M.crowd(5)); h.wave(inc)
  h.dead(inc, "Male_Ninja01"); M.runOnce()
  T.eq(#w.lifespans, 0); T.eq(#h.linesWith("raid bodies"), 0)
  local w2 = lworld()
  local h2 = M.boot({ world = w2, config = cfgSource("cfg.bodySeconds = 601") })
  T.eq(#h2.linesWith("bodySeconds"), 2, "a note, and the config line with the default")
  T.eq(#h2.linesWith("bodySeconds=5"), 1)
end)

T.test("P6 loot: a loot.lua that does not load, or holds no line, grants nothing and says so; the boss still comes", function()
  for _, src in ipairs({ "return {", "return { brackets = {} }", "return 5" }) do
    local w, base, p = lworld()
    local h = M.boot({ world = w, loot = src })
    local inc = bossRaid(h, w)
    T.contains(h.members(inc)[1], "GYM_MoonQueen")
    h.dead(inc, "GYM_MoonQueen"); M.runOnce()
    T.eq(#w.grants, 0)
    local text = h.logText()
    T.truthy(text:find("loot.lua could not be loaded", 1, true) or text:find("loot table dropped", 1, true) or text:find("boss died: the loot table is empty", 1, true), src)
  end
end)

T.test("P6 loot: the base is gone by the death, the recorded position is used", function()
  local w, base, p = lworld()
  local far = w.addPlayer({ level = 50, pos = { x = 50000.0, y = 0.0, z = 0.0 } })
  local h = M.boot({ world = w })
  local inc = bossRaid(h, w)
  rawset(base, "_alive", false)
  rawset(inc, "_alive", true)
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  T.truthy(p.counts.Money); T.eq(far.counts.Money, nil)
end)

T.test("P6 loot: a refused grant is logged with its code, and counted as failed", function()
  local w = M.newWorld({ items = ITEMS })
  w.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43 } })
  w.addPlayer({ level = 43, pos = { x = 0.0, y = 0.0, z = 0.0 }, grantCode = 3 })
  local h = M.boot({ world = w })
  local inc = bossRaid(h, w)
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  T.contains(h.logText(), "loot grant failed for Money x")
  T.contains(h.logText(), ": result code 3")
  T.contains(h.logText(), "0 receiving player(s), 1 failed")
end)

T.test("P6 loot: the clan cannot be read, anyone in the base gets it, and the log says why", function()
  -- the gate is off here: with it on, a clan that cannot be read gives no boss at all
  local w = M.newWorld({ items = ITEMS })
  w.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43 } })
  local a = w.addPlayer({ level = 43, pos = { x = 100.0, y = 0.0, z = 0.0 }, guild = false })
  local b = w.addPlayer({ level = 43, pos = { x = 200.0, y = 0.0, z = 0.0 }, guild = 999 })
  local h = M.boot({ world = w, config = cfgSource(NOGATE) })
  local inc = bossRaid(h, w)
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  T.contains(h.logText(), "loot: the clan cannot be read for 1 player(s) in the base (step 2 failed: PalPlayerState.GuildBelongTo is not readable): they receive as anyone in the base")
  T.truthy(a.counts.Money, "a player whose clan cannot be read, in the base, receives")
  T.eq(b.counts.Money, nil, "a player read as another clan does not")
  -- no player's clan can be read at all: everyone in the base
  local w2 = M.newWorld({ items = ITEMS })
  w2.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43 } })
  local c = w2.addPlayer({ level = 43, pos = { x = 100.0, y = 0.0, z = 0.0 }, guild = false })
  local d = w2.addPlayer({ level = 43, pos = { x = 200.0, y = 0.0, z = 0.0 }, guildFail = "id" })
  local h2 = M.boot({ world = w2, config = cfgSource(NOGATE) })
  local inc2 = bossRaid(h2, w2)
  h2.dead(inc2, "GYM_MoonQueen"); M.runOnce()
  T.contains(h2.logText(), "loot: the clan cannot be read for 2 player(s) in the base")
  T.truthy(c.counts.Money and d.counts.Money)
  -- the base's own clan cannot be read
  local w3 = M.newWorld({ items = ITEMS })
  w3.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43 }, group = false })
  local e = w3.addPlayer({ level = 43, pos = { x = 100.0, y = 0.0, z = 0.0 } })
  local h3 = M.boot({ world = w3, config = cfgSource(NOGATE) })
  local inc3 = bossRaid(h3, w3)
  h3.dead(inc3, "GYM_MoonQueen"); M.runOnce()
  T.contains(h3.logText(), "loot: the clan cannot be read (step 1 failed: PalBaseCampModel.GroupIdBelongTo is not readable): falling back to anyone in the base")
  T.truthy(e.counts.Money)
end)

-- ================================================================ P7 log

T.test("P7 the log: first line, prefix, one line per event, no player name, id or address", function()
  local w, base, p = lworld()
  local h = M.boot({ world = w })
  local inc = bossRaid(h, w)
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  local lines = h.lines()
  local at
  for i, l in ipairs(lines) do if l:find("Reprisal[^\n]* loaded") then at = at or i end end
  T.truthy(at and lines[at]:match("^%d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d Reprisal v0%.2%.0%-dev loaded$"), "the loaded line: " .. tostring(lines[at or 1]))
  T.truthy(lines[at + 1] and lines[at + 1]:find(" config: ", 1, true), "the loaded line comes right before the config line: " .. tostring(lines[(at or 0) + 1]))
  local seen
  for _, pr in ipairs(M.printed) do if pr == "[Reprisal] Reprisal v0.2.0-dev loaded\n" then seen = true end end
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

-- R2: the "loaded" line is written when the start is over and says WITH ERRORS when the mod is idle or a part failed, so that
-- the production driver can trust it (it used to be the first line, before config.lua and the game files were read).
local function loadedLines(h)
  local out = {}
  for _, l in ipairs(h.lines()) do if l:find("Reprisal[^\n]* loaded") then out[#out + 1] = l end end
  return out
end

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

-- ================================================================ P8 developer interface

T.test("P8 dev off: no command file is opened, no loop is started", function()
  local w = lworld()
  local h = M.boot({ world = w })
  local inc = bossRaid(h, w)
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  for _, o in ipairs(M.opened) do
    T.falsy(o.path:find("cmd.txt", 1, true) or o.path:find("reply.txt", 1, true), "opened " .. o.path)
  end
  T.eq(next(M.loops), nil, "no LoopInGameThreadWithDelay at all")
  T.falsy(h.logText():find("developer file interface", 1, true))
end)

T.test("P8 dev off is the default of the shipped config", function()
  local f = assert(io.open(mod .. "/config.lua", "r")); local text = f:read("a"); f:close()
  T.truthy(text:find("\n  dev = false,", 1, true))
end)

local function devBoot(extraWorld)
  local w, base, p = world()
  local obs = M.newObject("PalInvaderBaseCampObserver", { TargetBaseCampID = { A = base.gid.A, B = base.gid.B, C = base.gid.C, D = base.gid.D }, bIsInvading = false })
  rawget(w.manager, "_p").Observers = M.tmap({ { base.gid, obs } })
  local h = M.boot({ world = w, config = cfgSource("cfg.dev = true") })
  return h, w, base, p
end

T.test("P8 dev on: one 1000 ms loop, status, bases, roster, level", function()
  local h, w = devBoot()
  local n = 0
  for _, l in pairs(M.loops) do n = n + 1; T.eq(l.ms, 1000) end
  T.eq(n, 1)
  local ok, text = h.send("status")
  T.truthy(ok, text); T.contains(text, "hooks: init=registered wave=registered dead=registered"); T.contains(text, "tracked raids=0"); T.contains(text, "bosses=7")
  ok, text = h.send("bases")
  T.truthy(ok, text); T.contains(text, "base 1: level=22 players in radius=1")
  ok, text = h.send("roster 1")
  T.truthy(ok, text); T.contains(text, "10 worker Pal(s) read by"); T.contains(text, "top 10 levels: 43,43,43,43,43,43,43,43,43,43")
  ok, text = h.send("level 1")
  T.truthy(ok, text); T.contains(text, "-> 52")
  T.contains(text, "average=43.00"); T.contains(text, "percent=22")
  T.notContains(text, "SecretPlayerName")
end)

T.test("P8 dev on: bad commands answer ERR, a repeated id runs once", function()
  local h = devBoot()
  local ok, text = h.send("frobnicate"); T.eq(ok, false); T.contains(text, "unknown verb")
  T.falsy(io.open(h.scripts .. "cmd.txt", "r"), "cmd.txt is removed once read")
  ok, text = h.send("roster"); T.eq(ok, false); T.contains(text, "usage")
  ok, text = h.send("roster 9"); T.eq(ok, false); T.contains(text, "no base 9")
  ok, text = h.send("roster x"); T.eq(ok, false); T.contains(text, "bad base index")
  h.send("status", "same")
  local before = #h.linesWith("dev: command status")
  h.send("status", "same")
  T.eq(#h.linesWith("dev: command status"), before, "the same id is not run twice")
  local f = io.open(h.scripts .. "cmd.txt", "w"); f:write("bad!id status\n"); f:close()
  M.runLoops(1000)
  T.contains(h.logText(), "dev: bad command line")
end)

T.test("P8 dev on: raid <base> asks the native route, refused with a raid already there or no player", function()
  local h, w, base, p = devBoot()
  local ok, text = h.send("raid 1")
  T.truthy(ok, text)
  T.eq(#w.managerCalls, 1); T.eq(w.managerCalls[1].name, "RequestIncidentInvaderEnemy")
  T.truthy(w.managerCalls[1].obs, "with the base's observer")
  T.contains(h.logText(), "raid INTENT")
  local inc = raid(w)                       -- a live raid on base 1
  ok, text = h.send("raid 1")
  T.eq(ok, false); T.contains(text, "a live raid already targets base 1")
  T.eq(#w.managerCalls, 1)

  local h2, w2, base2, p2 = devBoot()
  rawget(p2.char, "_p").K2_GetActorLocation = function() return { X = 99999.0, Y = 0.0, Z = 0.0 } end
  ok, text = h2.send("raid 1")
  T.eq(ok, false); T.contains(text, "no player stands in base 1")
  T.eq(#w2.managerCalls, 0)
end)

T.test("P8 dev force: raid <base> <clan> turns the next raid there, a raid of Pals too, into that clan with its boss, its wave count and its title", function()
  local h, w = devBoot()
  local info = w.addInvaderInfo({ asManager = true, waveMax = 4 })
  local ok, text = h.send("raid 1 Ninja")
  T.truthy(ok, text)
  T.contains(text, "the next raid at base 1 is forced to Ninja (GYM_MoonQueen) for 15 min")
  ok, text = h.send("raid 1 Nobody")
  T.eq(ok, false); T.contains(text, "no boss for clan 'Nobody'")
  local inc = announced(h, w, "154", M.crowd(9, "LizardMan", 40))   -- the game drew a raid of Pals of 4 waves
  local seen = {}
  for i = 1, 3 do
    if i > 1 then M.refill(inc, M.crowd(9, "LizardMan", 40)) end
    h.wave(inc)
    seen[i] = h.members(inc)
  end
  T.contains(h.logText(), "dev force: this raid at base 1 becomes Ninja with GYM_MoonQueen")
  T.contains(h.logText(), "dev force: Invader_Group_Monster_Grade4_Sakurajima (4 waves) turns to Invader_Group_NPC_Grade4_Ninja (3 waves), boss GYM_MoonQueen")
  T.eq(rawget(info, "_p").WaveMax, 3, "the Ninja's wave count")
  T.contains(h.logText(), "raid title turned to Invader_Group_NPC_Grade4_Ninja (row 142, was 154)")
  T.eq(M.str(inc.ChosenInvaderDataRowName), "142")
  T.eq(#h.linesWith("raid turned to Ninja"), 3, "every wave is the Ninja's")
  T.truthy(seen[1][1]:match("^Male_Ninja") or seen[1][1]:match("Ninja"), "wave 1 is ninjas: " .. tostring(seen[1][1]))
  T.truthy(seen[3][1]:match("^GYM_MoonQueen/"), "Saya leads wave 3, the Ninja's last: " .. tostring(seen[3][1]))
  T.eq(#h.linesWith("alpha raid"), 0, "no alpha in a forced raid")
  T.eq(#h.linesWith("boss chance"), 0, "no roll")
  T.eq(#h.linesWith("older record under this raid's key was dropped"), 0)
  -- the force is used once: the next raid at the base is the game's own
  local inc2 = announced(h, w, "154", M.crowd(9, "LizardMan", 40), { name = "Second" })
  h.wave(inc2)
  T.eq(#h.linesWith("dev force: this raid"), 1, "taken once")
end)

T.test("P8 dev force: the wave count waits for the game's first wave, and a count the game sets back moves the boss to the real last wave (seen live 2026-12-06)", function()
  local function play(setBack)
    local h, w = devBoot()
    local info = w.addInvaderInfo({ asManager = true, waveMax = 0, current = 0, started = false })   -- as live at the wave-1 seam
    h.send("raid 1 Ninja")
    local inc = announced(h, w, "154", M.crowd(9, "LizardMan", 40))
    h.wave(inc)
    M.runOnce()
    T.contains(h.logText(), "waves: the raid's wave info is not set yet (WaveMax=0 CurrentWave=0 InvadeGrade=3 bIsFirstWaveStarted=false): the write waits for the game's first wave")
    T.eq(#w.infoWrites, 0, "nothing written before the game starts the wave")
    local p = rawget(info, "_p")
    p.bIsFirstWaveStarted, p.WaveMax, p.CurrentWave = true, 4, 1   -- the game sets its own count
    M.runOnce()
    T.eq(p.WaveMax, 3, "then the write")
    if setBack then p.WaveMax = 4 end
    M.runOnce()
    local seen = { h.members(inc) }
    for i = 2, 4 do
      M.refill(inc, M.crowd(9, "LizardMan", 40)); h.wave(inc); seen[i] = h.members(inc)
    end
    return h, seen
  end
  local h, seen = play(false)
  T.contains(h.logText(), "waves: WaveMax written, 3 (reads back 3)")
  T.contains(h.logText(), "waves: WaveMax still 3 after 5 s")
  T.truthy(seen[3][1]:match("^GYM_MoonQueen/"), "Saya in wave 3: " .. tostring(seen[3][1]))
  local h2, seen2 = play(true)
  T.contains(h2.logText(), "waves: NOT changed (the game set WaveMax back to 4 after the write)")
  T.falsy(seen2[3][1]:match("^GYM_"), "no boss in wave 3 when the game keeps 4")
  T.truthy(seen2[4][1]:match("^GYM_MoonQueen/"), "Saya leads the real last wave, 4: " .. tostring(seen2[4][1]))
  T.eq(#h2.linesWith("raid turned to Ninja"), 4, "wave 4 is the Ninja's too")
  T.eq(#h2.linesWith("older record under this raid's key was dropped"), 0)
end)

T.test("P8 dev force with waveChange on: the forced raid draws 4 or 5 waves like any tower boss raid, the boss in the last", function()
  local w, base = world()
  local obs = M.newObject("PalInvaderBaseCampObserver", { TargetBaseCampID = { A = base.gid.A, B = base.gid.B, C = base.gid.C, D = base.gid.D }, bIsInvading = false })
  rawget(w.manager, "_p").Observers = M.tmap({ { base.gid, obs } })
  local info = w.addInvaderInfo({ asManager = true, waveMax = 3 })
  local h = M.boot({ world = w, config = cfgSource("cfg.dev = true\ncfg.waveChange = true") })
  M.script({ 0.3 })   -- the first of 4 or 5
  h.send("raid 1 Police")
  local inc = announced(h, w, "139", M.crowd(6, "Male_Ninja01", 39))   -- the game drew a ninja raid of 3 waves
  local seen = {}
  for i = 1, 4 do
    if i > 1 then M.refill(inc, M.crowd(8, "Male_Ninja01", 39)) end
    h.wave(inc)
    seen[i] = h.members(inc)
  end
  T.contains(h.logText(), "dev force: Invader_Group_NPC_Grade3_Ninja (3 waves) turns to Invader_Group_NPC_Police (3 waves), boss GYM_Horus | waveChange: 4 waves (drew 0.300)")
  T.eq(rawget(info, "_p").WaveMax, 4)
  T.eq(#h.linesWith("raid turned to Police"), 4, "wave 4 is the Police's too")
  T.falsy(seen[3][1]:match("^GYM_"), "no boss in wave 3")
  T.truthy(seen[4][1]:match("^GYM_Horus/"), "Marcus leads wave 4: " .. tostring(seen[4][1]))
end)

T.test("P8 dev on: the roster verb names the failing step", function()
  local w = M.newWorld()
  w.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, noDirector = true })
  local h = M.boot({ world = w, config = cfgSource("cfg.dev = true") })
  local ok, text = h.send("roster 1")
  T.eq(ok, false); T.contains(text, "step 1 failed")
end)

-- ================================================================ fact 7, as behaviour

T.test("F7 nothing is registered from the load thread, a function not loaded is never registered blindly", function()
  M.boot({ world = world(), noTick = true })
  T.eq(M.loadHooks, 0, "no RegisterHook at load, with every function already loaded")
  T.eq(#M.hookRegs, 0)
  local w = world({ functions = false })
  local h = M.boot({ world = w, noTick = true })
  T.eq(M.loadHooks, 0, "no RegisterHook at load")
  M.runOnce()                               -- first game-thread tick
  T.eq(#M.hookRegs, 0); T.eq(M.registerFailures, 0, "no failed RegisterHook call")
  T.contains(h.logText(), "hook init pending: the function is not loaded yet")
  T.contains(h.logText(), "hook wave pending: the function is not loaded yet")
  w.addFunction(M.INIT_PATH, 0x820000); w.addFunction(M.WAVE_PATH, 0x820000); w.addFunction(M.DEAD_PATH, 0x820000); w.addFunction(M.HIT_PATH, 0x820000)
  for _ = 1, 3 do M.runOnce() end           -- the retry chain
  T.eq(#M.hookRegs, 4); T.eq(M.registerFailures, 0)
  T.contains(h.logText(), "start-up finished")
end)

T.test("F7 a native function is never hooked", function()
  local w = world({ functions = false })
  w.addFunction(M.INIT_PATH, 0x400); w.addFunction(M.WAVE_PATH, 0x400); w.addFunction(M.DEAD_PATH, 0x820000); w.addFunction(M.HIT_PATH, 0x820000)
  local h = M.boot({ world = w })
  T.eq(#M.hookRegs, 2)
  T.eq(M.hookRegs[1], M.DEAD_PATH); T.eq(M.hookRegs[2], M.HIT_PATH)
  T.contains(h.logText(), "hook wave NOT registered: the game says this function is native")
  T.contains(h.logText(), "hook init NOT registered: the game says this function is native")
  for _, recs in pairs(w.hooks) do for _, r in ipairs(recs) do T.eq(r.native, false) end end
end)

T.test("F7 only script hooks, only the four paths, a callback returns nothing and never throws", function()
  local w = world()
  local h = M.boot({ world = w })
  T.eq(#M.hookRegs, 4)
  T.eq(M.hookRegs[1], M.INIT_PATH); T.eq(M.hookRegs[2], M.WAVE_PATH); T.eq(M.hookRegs[3], M.DEAD_PATH); T.eq(M.hookRegs[4], M.HIT_PATH)
  local inc0 = w.newIncident({ lateRow = true, members = {} })
  local r0 = h.init(inc0)
  T.eq(r0.n, 0, "the init callback returns nothing")
  local inc = raid(w)
  M.refill(inc, M.crowd(5))
  local res = h.wave(inc)
  T.eq(res.n, 0, "the wave callback returns nothing")
  res = h.dead(inc, "Male_Ninja01")
  T.eq(res.n, 0, "the death callback returns nothing")
  -- an error inside the callback stays inside it
  local w2 = world()
  local h2 = M.boot({ world = w2, config = cfgSource("cfg.chanceStart = 0.5") })
  math.random = function() error("boom") end
  local inc2 = announced(h2, w2, NINJA, M.crowd(5))   -- the roll runs in the wave frame, from the plain values prepared at the start
  local r2 = h2.wave(inc2)
  T.eq(r2.n, 0)
  T.contains(h2.logText(), "hook wave callback error")
  T.eq(M.timerReturns, 0, "no timer callback returned a value")
end)

T.test("F7 the member array is never resized, never read past its length, and no table is written", function()
  local w = lworld()
  local h = M.boot({ world = w })
  local inc = raid(w)
  play3(h, inc, { 5, 7, 1 })
  T.eq(#h.members(inc), 1)
  T.eq(h.arrayGrew(inc), 0)
  local inc2 = raid(w)
  play3(h, inc2)
  T.eq(h.arrayGrew(inc2), 0)
  T.eq(#h.members(inc2), 9)
  h.dead(inc2, "GYM_MoonQueen"); M.runOnce()
  T.eq(#M.forbidden, 0)
  for _, wr in ipairs(M.writes) do T.falsy(wr:find("DT_PalInvader", 1, true), "a raid table was written: " .. wr) end
  for _, wr in ipairs(M.writes) do T.truthy(wr:find("^member%.") or wr:find("^PalPlayer"), "unexpected write: " .. wr) end
end)

T.test("F7 a one-member boss wave: slot 1 only, no goon write", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. NOGATE) })
  local inc = announced(h, w, rowOf(w, "Invader_Group_NPC_Grade1_Hunter"), { { "Hunter_Bat", 10 } })
  h.wave(inc)
  T.eq(#h.members(inc), 1); T.eq(h.members(inc)[1], "GYM_ElecPanda/52/no")
  T.contains(h.logText(), "goons: 0 of 0 raised")
end)

T.test("F7 an empty member array is not written", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. NOGATE) })
  local inc = announced(h, w, rowOf(w, "Invader_Group_NPC_Grade1_Hunter"), {})
  h.wave(inc)
  T.eq(#M.writes, 0); T.eq(h.arrayGrew(inc), 0)
  T.contains(h.logText(), "boss NOT placed: the member array is empty")
end)

T.test("F7 the boss write is logged before it happens, in order", function()
  local w = world()
  local h = M.boot({ world = w })
  local inc = raid(w)
  play3(h, inc)
  local text = h.logText()
  local a, b, c = text:find("boss INTENT", 1, true), text:find("boss write results", 1, true), text:find("boss AFTER write", 1, true)
  T.truthy(a and b and c and a < b and b < c)
  T.contains(text, "boss INTENT slot=1 of 9 members: Male_Ninja01/L39 -> GYM_MoonQueen/L52/no")
end)


-- ================================================================ review findings (R1..R7)

-- R1: a raid is told apart by its address AND the incident's own object name, and a first wave starts a raid.

T.test("R1 a new incident at the address of an old one is another raid, same row, minutes apart", function()
  local w = world()
  local h = M.boot({ world = w })
  local a = raid(w)
  M.refill(a, M.crowd(5)); h.wave(a)                        -- raid A stops after its wave 1
  M.clock = M.clock + 240
  local b = w.reuseAddress(a, { row = NINJA, members = M.crowd(5) })
  T.eq(rawget(b, "_addr"), rawget(a, "_addr"), "same address")
  M.refill(b, M.crowd(5)); h.wave(b)
  M.refill(b, M.crowd(7)); h.wave(b)
  T.notContains(h.members(b)[1], "GYM_", "wave 2 of 3 of raid B holds no boss")
  M.refill(b, M.crowd(9)); h.wave(b)
  T.contains(h.members(b)[1], "GYM_MoonQueen", "wave 3 of 3 holds it")
  T.eq(bossWrites(), 1)
end)

T.test("R1 a new incident at the address of an old one is another raid even when no handle list can be read", function()
  local w = world()
  local h = M.boot({ world = w })
  local function blind(inc, n) M.refill(inc, M.crowd(n)); rawget(inc, "_p").IndividualHandleList = nil end
  local a = raid(w)
  blind(a, 5); h.wave(a)                                    -- raid A stops after its wave 1
  M.clock = M.clock + 240
  local b = w.reuseAddress(a, { row = NINJA, members = M.crowd(5) })
  blind(b, 5); h.wave(b)
  blind(b, 7); h.wave(b)
  T.notContains(h.members(b)[1], "GYM_", "wave 2 of 3 of raid B holds no boss: only the object name tells it from raid A")
  blind(b, 9); h.wave(b)
  T.contains(h.members(b)[1], "GYM_MoonQueen")
  T.eq(bossWrites(), 1)
end)

T.test("R1 after a full boss raid, a new incident at the same address still gets its boss", function()
  local w = world()
  local h = M.boot({ world = w })
  local a = raid(w)
  play3(h, a)
  h.dead(a, "GYM_MoonQueen"); M.runOnce()
  M.clock = M.clock + 150
  local b = w.reuseAddress(a, { row = NINJA, members = M.crowd(5) })
  play3(h, b)
  T.contains(h.members(b)[1], "GYM_MoonQueen")
  T.eq(bossWrites(), 2)
end)

T.test("R1 the first wave of a raid (no handle yet) starts the count again, same key and row within 1800 s", function()
  local w = world()
  local h = M.boot({ world = w })
  local inc = raid(w)
  M.refill(inc, M.crowd(5)); h.wave(inc)
  M.refill(inc, M.crowd(7)); h.wave(inc)                    -- wave 2 of a raid that then stops
  M.clock = M.clock + 240
  M.refill(inc, M.crowd(5), { handles = 0 }); h.wave(inc)   -- the same key shows a first wave: a new raid
  T.contains(h.logText(), "an older record under this raid's key was dropped (first wave)")
  M.refill(inc, M.crowd(7)); h.wave(inc)
  T.notContains(h.members(inc)[1], "GYM_", "wave 2 of 3 of the new raid")
  M.refill(inc, M.crowd(9)); h.wave(inc)
  T.contains(h.members(inc)[1], "GYM_MoonQueen")
  T.eq(bossWrites(), 1)
end)

T.test("R1 a handle list that cannot be read changes nothing: the object name still tells raids apart", function()
  local w = world()
  local h = M.boot({ world = w })
  local a = raid(w)
  rawget(a, "_p").IndividualHandleList = nil
  M.refill(a, M.crowd(5)); rawget(a, "_p").IndividualHandleList = nil; h.wave(a)
  M.refill(a, M.crowd(7)); rawget(a, "_p").IndividualHandleList = nil; h.wave(a)
  M.refill(a, M.crowd(9)); rawget(a, "_p").IndividualHandleList = nil; h.wave(a)
  T.contains(h.members(a)[1], "GYM_MoonQueen")
  T.contains(h.logText(), "IndividualHandleList is not readable")
end)

T.test("R1 the record is closed when the boss dies: the same key can never carry its count over", function()
  local w = world()
  local h = M.boot({ world = w })
  local inc = raid(w)
  play3(h, inc)
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  M.refill(inc, M.crowd(5)); h.wave(inc)                    -- the same object again (the mock cannot make a new one)
  M.refill(inc, M.crowd(7)); h.wave(inc)
  M.refill(inc, M.crowd(9)); h.wave(inc)
  T.contains(h.members(inc)[1], "GYM_MoonQueen", "its own three waves, its own boss")
  T.eq(bossWrites(), 2)
end)

-- R2: a second fire inside one wave is not a wave.

T.test("R2 a fire with SpawnedCount above 0 is not counted as a wave and never writes", function()
  local w = world()
  local h = M.boot({ world = w })
  local inc = raid(w)
  M.refill(inc, M.crowd(5)); h.wave(inc)
  rawget(inc, "_p").SpawnedCount = 3                        -- the same wave, the hook fires again mid-spawn
  h.wave(inc)
  T.contains(h.logText(), "wave fire ignored: SpawnedCount is 3")
  M.refill(inc, M.crowd(7)); h.wave(inc)                    -- true wave 2
  T.notContains(h.members(inc)[1], "GYM_", "true wave 2 of 3")
  M.refill(inc, M.crowd(9))
  rawget(inc, "_p").SpawnedCount = 2; h.wave(inc)          -- a stray fire where the last wave begins: ignored
  T.eq(bossWrites(), 0)
  rawget(inc, "_p").SpawnedCount = 0; h.wave(inc)
  T.contains(h.members(inc)[1], "GYM_MoonQueen")
  T.eq(bossWrites(), 1)
end)

T.test("R2 SpawnedCount that cannot be read is said once and the wave still counts", function()
  local w = world()
  local h = M.boot({ world = w })
  local inc = raid(w)
  for _, n in ipairs({ 5, 7, 9 }) do M.refill(inc, M.crowd(n)); rawget(inc, "_p").SpawnedCount = nil; h.wave(inc) end
  T.contains(h.members(inc)[1], "GYM_MoonQueen")
  T.eq(#h.linesWith("SpawnedCount is not readable"), 1)
end)

-- R3: the level is worked out before the boss wave, never inside its spawn frame.

local function findAllOfDuring(fn)
  local real, calls = _G.FindAllOf, {}
  _G.FindAllOf = function(n) calls[#calls + 1] = n; return real(n) end
  fn()
  _G.FindAllOf = real
  return calls
end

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
  T.contains(h.logText(), "players in base=1 (levels 43) palbox read=0 (party 0, box 0) workers read=10 top=10 (the 10 strongest base workers)")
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

-- R4: the loot is granted from a timer, not inside the death callback.

T.test("R4 the loot grant runs after the death callback returned, once, from the queued timer", function()
  local w, base, p = lworld()
  local h = M.boot({ world = w })
  local inc = bossRaid(h, w)
  M.runOnce()
  local before = #w.grants
  h.dead(inc, "GYM_MoonQueen")
  h.dead(inc, "GYM_MoonQueen")                              -- a second fire before the timer runs
  T.eq(#w.grants - before, 0, "no AddItem inside the hook frame")
  T.eq(#h.linesWith("the boss died"), 1)
  M.runOnce()
  T.truthy(p.counts.Money, "granted after the callback")
  T.eq(#h.linesWith("loot granted"), 1, "once")
end)

T.test("R4 the base is gone before the timer runs: the plain copy of its position is used", function()
  local w, base, p = lworld()
  local h = M.boot({ world = w })
  local inc = bossRaid(h, w)
  h.dead(inc, "GYM_MoonQueen")
  rawset(base, "_alive", false)                             -- gone before the timer runs
  M.runOnce()
  T.truthy(p.counts.Money)
end)

-- R5: all seven bosses are on by default (PK, 2026-11-28), an unmapped faction is left alone, and every boss write is followed up in the log.

T.test("R5 the shipped config turns on all seven bosses: an unmapped faction's raid (Sorajima) is left alone", function()
  local w = world()
  local h = M.boot({ world = w })
  T.contains(h.logText(), "bosses kept: Believer=GYM_LilyQueen FireCult=GYM_ThunderDragonMan Hunter=GYM_ElecPanda Labman=GYM_BlackGriffon Ninja=GYM_MoonQueen Police=GYM_Horus Viking=GYM_SnowTigerBeastman")
  local inc = w.newIncident({ row = rowOf(w, "Invader_Group_NPC_Grade1_Sorajima"), members = M.crowd(6, "Sorajima_Bat", 10) })
  M.refill(inc, M.crowd(6, "Sorajima_Bat", 10)); h.wave(inc)
  T.eq(#M.writes, 0)
  T.contains(h.logText(), "no boss for faction Sorajima")
end)

T.test("R5 a follow-up 15 s after the boss write logs what the game made of it, and changes nothing", function()
  local w = world()
  local h = M.boot({ world = w })
  local inc = bossRaid(h, w)
  local found = false
  for _, ms in ipairs(M.delays) do if ms == 15000 then found = true end end
  T.truthy(found, "a 15000 ms timer was queued")
  w.spawnCharacter("GYM_MoonQueen")
  rawget(inc, "_p").SpawnedCount = 9
  local writes = #M.writes
  M.runOnce()
  T.contains(h.logText(), "boss FOLLOWUP +15s: raid found, SpawnedCount=9 of MemberCount=9, handles=7")
  T.contains(h.logText(), "GYM_MoonQueen present=1, any GYM_ id present=1")
  T.eq(#M.writes, writes, "log only: no write")
end)

T.test("R5 the follow-up says when the boss is not among the live characters, or the raid is gone", function()
  local w = world()
  local h = M.boot({ world = w })
  local inc = bossRaid(h, w)
  rawset(inc, "_alive", false)
  M.runOnce()
  T.contains(h.logText(), "boss FOLLOWUP +15s: raid not found again")
  T.contains(h.logText(), "present=0, any GYM_ id present=0 -> the boss is not among the live characters")
end)

-- R6: the log rotates instead of going silent.

local function fileText(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local t = f:read("a"); f:close()
  return t
end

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
  T.truthy(#h.linesWith("boss INTENT") > 0, "the INTENT line is in the log")
  T.truthy(#h.linesWith("boss AFTER write") > 0)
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

-- R7: the player-state fallback never lends a level to another player.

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

-- ================================================================ A1 the beaten-boss gate

local GATE_READS = { "RecordData", "GuildBelongTo", "TowerBossDefeatFlag", "GroupIdBelongTo" }
local function gateReads(fn)
  M.watch(GATE_READS)
  fn()
  local n = #M.watchHits
  M.unwatch()
  return n
end

-- a world with one base (clan 700), ten level-43 workers and the given players (default: one level-43 member who has beaten
-- every mapped tower); the first raid row of the faction
local function gworld(players, baseOpts)
  local w = M.newWorld({ items = ITEMS })
  local bo = { level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } }
  for k, v in pairs(baseOpts or {}) do bo[k] = v end
  local base = w.addBase(bo)
  local ps = {}
  for _, o in ipairs(players or { {} }) do
    local q = { level = 43, pos = { x = 1000.0, y = 1000.0, z = 0.0 } }
    for k, v in pairs(o) do q[k] = v end
    ps[#ps + 1] = w.addPlayer(q)
  end
  return w, base, ps
end

local function ninjaRaid(h, w, cfgNote)
  local inc = raid(w)
  play3(h, inc)
  return inc
end

local function allNinja(h, inc)
  for _, m in ipairs(h.members(inc)) do if not m:find("^Male_Ninja01/") then return false end end
  return true
end

T.test("A1 gate yes: an online member of the clan has beaten the boss, the raid takes it", function()
  local w, base, ps = gworld()
  local h = M.boot({ world = w })
  local inc = ninjaRaid(h, w)
  T.contains(h.members(inc)[1], "GYM_MoonQueen")
  local items = rawget(rawget(ps[1].state, "_p").RecordData, "_p").TowerBossDefeatFlag.Items
  T.eq(rawget(items, "grew"), 0, "the record's item array is never read past its length")
  T.contains(h.logText(), "gate for GYM_MoonQueen: yes: online clan members=1 of 1 connected (beaten 1, not beaten 0, unreadable 0) clan read for 1, flags read for 1")
end)

T.test("A1 gate: the clan and the record are read from a queued task, never inside a hook frame", function()
  local w = gworld()
  local h = M.boot({ world = w })
  local inc = raid(w)
  M.refill(inc, M.crowd(5))
  local inFrame = gateReads(function() h.fire(M.WAVE_PATH, inc) end)
  T.eq(inFrame, 0, "the first-wave frame reads neither the clan nor the record")
  T.eq(#h.linesWith("gate for"), 0, "no answer yet")
  local queued = gateReads(function() M.runOnce(0) end)
  T.truthy(queued > 0, "the queued task reads them")
  T.eq(#h.linesWith("gate for GYM_MoonQueen: yes"), 1)
  M.refill(inc, M.crowd(7)); h.wave(inc)
  M.refill(inc, M.crowd(9))
  T.eq(gateReads(function() h.fire(M.WAVE_PATH, inc) end), 0, "the boss-wave frame reads neither")
  T.contains(h.members(inc)[1], "GYM_MoonQueen")
  -- the gate task is the same one-shot timer as the level's: integer delay 0
  for _, ms in ipairs(M.delays) do T.eq(math.type(ms), "integer") end
end)

T.test("A1 gate no: nobody online has beaten it, the raid stays a normal one, never another faction's boss", function()
  local w = gworld({ { towers = { GrassBoss = true, ForestBoss = true } } })   -- Zoe and Lily, not Saya
  local h = M.boot({ world = w, config = cfgSource(ALL7) })
  local inc = ninjaRaid(h, w)
  T.eq(#M.writes, 0, "not one write: no boss, no goon raised")
  T.truthy(allNinja(h, inc), "the same ninja crowd, no boss of any faction")
  T.eq(#h.members(inc), 9)
  T.contains(h.logText(), "gate for GYM_MoonQueen: no: online clan members=1 of 1 connected (beaten 0, not beaten 1, unreadable 0)")
  T.contains(h.logText(), "raid not eligible: no online member of the raided clan has beaten GYM_MoonQueen: no roll")
  T.eq(#h.linesWith("boss INTENT"), 0)
  T.eq(#h.linesWith("goons:"), 0)
end)

T.test("A1 gate: only a member of the raided clan counts, wherever he stands; no member online is a no", function()
  -- another clan's player beat it and stands in the base: no
  local w = gworld({ { guild = 999 }, { guild = 700, towers = {} } })
  local h = M.boot({ world = w })
  local inc = ninjaRaid(h, w)
  T.truthy(allNinja(h, inc), "a stranger's record does not open the gate")
  T.contains(h.logText(), "gate for GYM_MoonQueen: no: online clan members=1 of 2 connected")
  -- a member far from the base, unknown position, beat it: yes
  local w2 = gworld({ { pos = { x = 900000.0, y = 0.0, z = 0.0 } }, { guild = 999 } })
  local h2 = M.boot({ world = w2 })
  local inc2 = ninjaRaid(h2, w2)
  T.contains(h2.members(inc2)[1], "GYM_MoonQueen")
  local w3 = gworld({ { pos = false, level = 43 } })
  local h3 = M.boot({ world = w3 })
  local inc3 = ninjaRaid(h3, w3)
  T.contains(h3.members(inc3)[1], "GYM_MoonQueen", "a member with no readable position counts: 'online' is not 'in the base'")
  -- nobody online
  local w4 = gworld({})
  local h4 = M.boot({ world = w4 })
  local inc4 = ninjaRaid(h4, w4)
  T.truthy(allNinja(h4, inc4))
  T.contains(h4.logText(), "gate for GYM_MoonQueen: no: online clan members=0 of 0 connected")
  -- only players of other clans online
  local w5 = gworld({ { guild = 999 } })
  local h5 = M.boot({ world = w5 })
  T.truthy(allNinja(h5, ninjaRaid(h5, w5)))
  T.contains(h5.logText(), "gate for GYM_MoonQueen: no: online clan members=0 of 1 connected")
end)

T.test("R2 gate: a connected member with no live character still counts as online", function()
  local w, base, ps = gworld({ { towers = { SakurajimaBoss = true } }, { towers = {} } })
  rawset(ps[1].char, "_alive", false)   -- his pawn is gone (dead, respawn screen); his PalPlayerState is still there
  local h = M.boot({ world = w })
  local inc = ninjaRaid(h, w)
  T.contains(h.members(inc)[1], "GYM_MoonQueen", "the member who beat Saya is connected: the boss comes")
  T.contains(h.logText(), "gate for GYM_MoonQueen: yes: online clan members=2 of 2 connected")
  -- and the same member alone, not beaten: a real no, with his count
  local w2, _, ps2 = gworld({ { towers = {} } })
  rawset(ps2[1].char, "_alive", false)
  local h2 = M.boot({ world = w2 })
  T.truthy(allNinja(h2, ninjaRaid(h2, w2)))
  T.contains(h2.logText(), "gate for GYM_MoonQueen: no: online clan members=1 of 1 connected")
end)

T.test("R2 gate: a state that says it is a logged-out player is not online", function()
  local w, base, ps = gworld({ { towers = { SakurajimaBoss = true } }, { towers = {} } })
  rawget(ps[1].state, "_p").bIsLogoutPlayer = true
  local h = M.boot({ world = w })
  local inc = ninjaRaid(h, w)
  T.truthy(allNinja(h, inc), "the only online member read has not beaten it")
  T.contains(h.logText(), "gate for GYM_MoonQueen: no: online clan members=1 of 1 connected")
end)

T.test("R2 gate: a flag with a key the mod does not know beside a known one is unreadable, never a silent no", function()
  local w = gworld({ { towers = { GrassBoss = true, DarkIslandBoss = true } } })
  local h = M.boot({ world = w })
  local inc = ninjaRaid(h, w)
  T.truthy(allNinja(h, inc), "gateUnreadable = no boss: the raid stays normal")
  T.contains(h.logText(), "gate for GYM_MoonQueen: unreadable:")
  T.contains(h.logText(), "1 flag(s) keyed in a way the mod does not recognise")
  local w2 = gworld({ { towers = { GrassBoss = true, DarkIslandBoss = true } } })
  local h2 = M.boot({ world = w2, config = cfgSource('cfg.gateUnreadable = "boss"') })
  T.contains(h2.members(ninjaRaid(h2, w2))[1], "GYM_MoonQueen", "gateUnreadable decides, as the brief says for an unreadable gate")
end)

T.test("A1 gate: one member who has beaten it is enough, the others may not have", function()
  local w = gworld({ { towers = {} }, { towers = { GrassBoss = true } }, { towers = { SakurajimaBoss = true } } })
  local h = M.boot({ world = w })
  local inc = ninjaRaid(h, w)
  T.contains(h.members(inc)[1], "GYM_MoonQueen")
  T.contains(h.logText(), "online clan members=3 of 3 connected (beaten 1, not beaten 2, unreadable 0)")
end)

T.test("A1 gate: each faction's boss is asked for its own tower", function()
  local hunter = "Invader_Group_NPC_Grade2_Hunter"    -- 2 waves
  local w = gworld({ { towers = { GrassBoss = true } } })
  local h = M.boot({ world = w, config = cfgSource(ALL7) })
  local a = w.newIncident({ row = rowOf(w, hunter), members = M.crowd(4, "Hunter_Bat", 10) })
  for _, n in ipairs({ 4, 6 }) do M.refill(a, M.crowd(n, "Hunter_Bat", 10)); h.wave(a) end
  T.contains(h.members(a)[1], "GYM_ElecPanda", "Zoe's tower is beaten: the Hunter raid gets her")
  local b = raid(w)
  play3(h, b)
  T.truthy(allNinja(h, b), "Saya's tower is not: the Ninja raid stays normal")
  -- the enum's own spelling, the boss id and a different case are all read
  for _, key in ipairs({ "EPalBossType::GrassBoss", "grassboss", "GYM_ElecPanda" }) do
    local w2 = gworld({ { towers = { [key] = true } } })
    local h2 = M.boot({ world = w2, config = cfgSource(ALL7) })
    local c = w2.newIncident({ row = rowOf(w2, hunter), members = M.crowd(4, "Hunter_Bat", 10) })
    for _, n in ipairs({ 4, 6 }) do M.refill(c, M.crowd(n, "Hunter_Bat", 10)); h2.wave(c) end
    T.contains(h2.members(c)[1], "GYM_ElecPanda", "key " .. key)
  end
  -- a tower name corrected in the config is read
  local w3 = gworld({ { towers = { MyOwnName = true } } })
  local h3 = M.boot({ world = w3, config = cfgSource("cfg.towerKeys.GYM_MoonQueen = { 'MyOwnName' }") })
  T.contains(h3.members(ninjaRaid(h3, w3))[1], "GYM_MoonQueen")
end)

local FAILS = {
  { "the record object", { players = { { recordFail = "record" } } }, "step 1 failed: PalPlayerState.RecordData is not readable" },
  { "the flag struct", { players = { { recordFail = "flag" } } }, "step 2 failed: PalPlayerRecordData.TowerBossDefeatFlag is not readable" },
  { "the item array", { players = { { recordFail = "items" } } }, "step 3 failed: TowerBossDefeatFlag.Items is not readable" },
  { "the item keys", { players = { { itemFail = true } } }, "step 4 failed: no entry of TowerBossDefeatFlag.Items has a readable Key and Value" },
  { "keys the mod does not recognise", { players = { { towers = { ["1"] = true, ["2"] = true } } } }, "1 flag(s) keyed in a way the mod does not recognise" },
  { "the player's guild", { players = { { guild = false } } }, "step 2 failed: PalPlayerState.GuildBelongTo is not readable (1 player(s))" },
  { "the guild's id", { players = { { guildFail = "id" } } }, "step 3 failed: GuildBelongTo.ID is not readable (1 player(s))" },
  -- the last two: the raid still counts, on the shared counter, and that line says why the clan is not known (a second line)
  { "the base's clan", { base = { group = false } }, "step 1 failed: PalBaseCampModel.GroupIdBelongTo is not readable", 2 },
  { "the base's clan is the empty guid", { base = { group = "zero" } }, "the empty guid", 2 },
}

for _, f in ipairs(FAILS) do
  T.test("A1 gate unreadable (" .. f[1] .. "): one line for the failing step, no boss by default, the boss with gateUnreadable = boss", function()
    local w = gworld(f[2].players, f[2].base)
    local h = M.boot({ world = w })
    local inc = ninjaRaid(h, w)
    T.truthy(allNinja(h, inc), "no boss")
    T.eq(#M.writes, 0)
    T.contains(h.logText(), "gate for GYM_MoonQueen: unreadable:")
    T.contains(h.logText(), f[3])
    T.eq(#h.linesWith(f[3]), f[4] or 1, "the failing step is said once (twice when the clan itself is what cannot be read)")
    T.contains(h.logText(), 'raid not eligible: gate unreadable and config.gateUnreadable is "no boss": no roll')
    local w2 = gworld(f[2].players, f[2].base)
    local h2 = M.boot({ world = w2, config = cfgSource("cfg.gateUnreadable = 'boss'") })
    local inc2 = ninjaRaid(h2, w2)
    T.contains(h2.members(inc2)[1], "GYM_MoonQueen")
    T.contains(h2.logText(), 'raid eligible: gate unreadable, config.gateUnreadable is "boss"')
  end)
end

T.test("A1 gate: a yes stands even when another player cannot be read; a member who cannot be read keeps a no from being a no", function()
  local w = gworld({ { guild = false }, {} })
  local h = M.boot({ world = w })
  T.contains(h.members(ninjaRaid(h, w))[1], "GYM_MoonQueen")
  local w2 = gworld({ { guild = false }, { towers = {} } })
  local h2 = M.boot({ world = w2 })
  T.truthy(allNinja(h2, ninjaRaid(h2, w2)))
  T.contains(h2.logText(), "gate for GYM_MoonQueen: unreadable:")
end)

T.test("A1 requireBeaten = false: no gate at all, no record and no player's clan is ever read, the boss comes", function()
  local w = gworld({ { towers = {} } })
  local h = M.boot({ world = w, config = cfgSource("cfg.requireBeaten = false") })
  local inc
  M.watch({ "RecordData", "GuildBelongTo", "TowerBossDefeatFlag" })
  inc = ninjaRaid(h, w)
  local n = #M.watchHits
  local hits = table.concat(M.watchHits, ",")
  M.unwatch()
  T.contains(h.members(inc)[1], "GYM_MoonQueen")
  T.eq(n, 0, "no read of the record or of a player's clan: " .. hits)
  T.eq(#h.linesWith("gate for"), 0); T.eq(#h.linesWith("gate:"), 0)
end)

T.test("A1 gate: a raid with no gate answer by its last wave gets no boss", function()
  local w = gworld()
  local h = M.boot({ world = w })
  local inc = raid(w)
  local real = M.runOnce
  M.runOnce = function() return 0 end                       -- no queued task ever runs between the waves
  M.refill(inc, M.crowd(5)); h.wave(inc)
  M.refill(inc, M.crowd(7)); h.wave(inc)
  M.refill(inc, M.crowd(9)); h.wave(inc)
  M.runOnce = real
  T.truthy(allNinja(h, inc))
  T.contains(h.logText(), "eligibility not known yet: the boss level is not prepared yet")
  T.contains(h.logText(), "no boss: the raid reached its last wave")
  T.eq(#M.writes, 0)
  -- also with gateUnreadable = boss: "no answer" is not "unreadable"
  local w2 = gworld()
  local h2 = M.boot({ world = w2, config = cfgSource("cfg.gateUnreadable = 'boss'") })
  local inc2 = raid(w2)
  M.runOnce = function() return 0 end
  M.refill(inc2, M.crowd(5)); h2.wave(inc2)
  M.refill(inc2, M.crowd(7)); h2.wave(inc2)
  M.refill(inc2, M.crowd(9)); h2.wave(inc2)
  M.runOnce = real
  T.truthy(allNinja(h2, inc2))
end)

T.test("A1 gate: a one-wave raid whose early hook did not fire has no answer by its only wave, so it gets no boss", function()
  local w = gworld()
  local h = M.boot({ world = w, config = cfgSource(ALL7) })
  local inc = w.newIncident({ row = rowOf(w, "Invader_Group_NPC_Grade1_Hunter"), members = M.crowd(6, "Hunter_Bat", 10) })
  h.wave(inc)
  T.eq(h.members(inc)[1], "Hunter_Bat/10/no")
  T.contains(h.logText(), "no boss: the raid reached its last wave")
  T.eq(#h.linesWith("gate for"), 0, "nothing is asked for a raid that cannot use the answer")
end)

T.test("A1 gate: decided once per raid, at its first wave", function()
  local w, base, ps = gworld({ { towers = {} } })
  local h = M.boot({ world = w })
  local inc = raid(w)
  M.refill(inc, M.crowd(5)); h.wave(inc)                    -- first wave: nobody has beaten it
  ps[1].setTowers({ SakurajimaBoss = true })
  M.refill(inc, M.crowd(7)); h.wave(inc)
  M.refill(inc, M.crowd(9)); h.wave(inc)
  T.truthy(allNinja(h, inc), "he beat it after the first wave: too late, the raid was decided")
  T.eq(#h.linesWith("gate for"), 1, "asked once")
  -- the other way round: beaten at the first wave, forgotten later
  local w2, b2, ps2 = gworld()
  local h2 = M.boot({ world = w2 })
  local inc2 = raid(w2)
  M.refill(inc2, M.crowd(5)); h2.wave(inc2)
  rawset(ps2[1].state, "_alive", false)                     -- he logs out
  M.refill(inc2, M.crowd(7)); h2.wave(inc2)
  M.refill(inc2, M.crowd(9)); h2.wave(inc2)
  T.contains(h2.members(inc2)[1], "GYM_MoonQueen")
  T.eq(#h2.linesWith("gate for"), 1)
end)

T.test("A1 gate: the shipped config gives a Hunter raid its boss (Zoe) once the gate says yes: it is no longer left alone", function()
  local w = gworld()
  local h = M.boot({ world = w })
  local inc = w.newIncident({ row = rowOf(w, "Invader_Group_NPC_Grade3_Hunter"), members = M.crowd(5, "Hunter_Bat", 10) })
  for _, c in ipairs({ 5, 7, 9 }) do M.refill(inc, M.crowd(c, "Hunter_Bat", 10)); h.wave(inc) end
  T.notContains(h.logText(), "no boss for faction Hunter")
  T.contains(h.members(inc)[1], "GYM_ElecPanda")
  T.eq(bossWrites(), 1)
end)

T.test("A1 gate: asked for a raid of a mapped faction whatever the chance (the gate comes before the roll); never for a monster raid or an unmapped faction", function()
  local w = gworld()
  local h = M.boot({ world = w, config = cfgSource("cfg.chanceStart = 0\ncfg.chanceStep = 0") })
  T.truthy(gateReads(function() ninjaRaid(h, w) end) > 0, "the gate is read first: the roll only comes for an eligible raid")
  T.eq(bossWrites(), 0, "chance 0: no boss")
  local w2 = gworld()
  local h2 = M.boot({ world = w2 })
  local n = gateReads(function()
    local m = w2.newIncident({ row = rowOf(w2, "Invader_Group_Monster_Grade3_Basic"), members = M.crowd(5, "SheepBall", 20) })
    for _, c in ipairs({ 5, 7, 9 }) do M.refill(m, M.crowd(c, "SheepBall", 20)); h2.wave(m) end
    local s = w2.newIncident({ row = rowOf(w2, "Invader_Group_NPC_Grade3_Sorajima"), members = M.crowd(5, "Sorajima_Bat", 10) })   -- Sorajima is not mapped by default
    for _, c in ipairs({ 5, 7, 9 }) do M.refill(s, M.crowd(c, "Sorajima_Bat", 10)); h2.wave(s) end
  end)
  T.eq(n, 0, "a monster raid and an unmapped faction never ask")
end)

T.test("A1 gate: no player name, id or clan id in any gate line", function()
  local w = gworld({ { name = "SecretPlayerName" }, { guild = 999 }, { guild = false } })
  local h = M.boot({ world = w })
  ninjaRaid(h, w)
  local all = h.logText()
  T.contains(all, "gate for GYM_MoonQueen")
  for _, secret in ipairs({ "SecretPlayerName", "SecretAccount", "9:9:9:9", "700:7:7:7", "999:7:7:7" }) do T.notContains(all, secret) end
end)

local function devGate(players, baseOpts, cfgExtra)
  local w, base, ps = gworld(players, baseOpts)
  local h = M.boot({ world = w, config = cfgSource("cfg.dev = true\n" .. (cfgExtra or "")) })
  return h, w, ps
end

T.test("A1 dev verb beaten <base> also lists the field alphas an online clan member has defeated (NormalBossDefeatFlag keys)", function()
  local h = devGate({ { towers = { GrassBoss = true }, alphas = { BOSS_Anubis = true, BOSS_Kitsunebi = false, SomeSpawner_02 = true } }, { guild = 999, alphas = { BOSS_Other = true } } })
  local ok, text = h.send("beaten 1")
  T.truthy(ok, text)
  T.contains(text, "alpha flags read for 1, defeated (true) keys 2: BOSS_Anubis,SomeSpawner_02")
  T.notContains(text, "BOSS_Other"); T.notContains(text, "BOSS_Kitsunebi")
  local h2 = devGate({ { towers = { GrassBoss = true } } })
  local ok2, t2 = h2.send("beaten 1")
  T.truthy(ok2, t2); T.contains(t2, "alpha flags read for 0, defeated (true) keys 0: none")
end)

T.test("A1 dev verb beaten <base>: yes, no or unreadable for each mapped boss, the count of online members, the paths, the tower names", function()
  local h = devGate({ { name = "SecretPlayerName", towers = { GrassBoss = true, VikingBoss = true } }, { guild = 999 } }, nil, ALL7)
  local ok, text = h.send("beaten 1")
  T.truthy(ok, text)
  T.contains(text, "GYM_ElecPanda (Hunter) = yes"); T.contains(text, "GYM_SnowTigerBeastman (Viking) = yes")
  T.contains(text, "GYM_MoonQueen (Ninja) = no"); T.contains(text, "GYM_Horus (Police) = no")
  T.contains(text, "online clan members=1 of 2 connected")
  T.contains(text, "clan read for 2 by PalPlayerState.GuildBelongTo.ID against PalBaseCampModel.GroupIdBelongTo")
  T.contains(text, "flags read for 1 by PalPlayerState.RecordData.TowerBossDefeatFlag.Items[i].Key/Value")
  T.contains(text, "tower names seen in their flags: GrassBoss,VikingBoss")
  T.notContains(text, "SecretPlayerName"); T.notContains(text, "700:7:7:7")
  T.notContains(h.logText(), "SecretPlayerName")
  -- a failing step is named, the answer is unreadable
  local h2 = devGate({ { recordFail = "record" } })
  local ok2, t2 = h2.send("beaten 1")
  T.truthy(ok2, t2); T.contains(t2, "GYM_MoonQueen (Ninja) = unreadable"); T.contains(t2, "step 1 failed: PalPlayerState.RecordData is not readable")
  -- usage
  local h3, w3 = devGate()
  local ok3, t3 = h3.send("beaten"); T.eq(ok3, false); T.contains(t3, "usage: beaten <base>")
  ok3, t3 = h3.send("beaten 7"); T.eq(ok3, false); T.contains(t3, "no base 7")
  T.contains(select(2, h3.send("frobnicate")), "beaten")
  -- it writes nothing and runs no raid
  T.eq(#M.writes, 0); T.eq(#w3.managerCalls, 0)
end)


-- ================================================================ round 3: the rising chance, the minimum level, the early hook

local CHANCE = "cfg.chanceStart = 0.05\ncfg.chanceStep = 0.05"          -- the shipped chance (the tests run with 1 otherwise)
local function chanceLines(h) return h.linesWith("boss chance: step") end
local function statePath(h) return h.dir .. "/reprisal-state.txt" end

-- A full three-wave ninja raid on the base `base` (default the first), announced the way the game does it.
local function fullRaid(h, w, base, row)
  local inc = announced(h, w, row or NINJA, M.crowd(5), { base = base })
  h.wave(inc)
  M.refill(inc, M.crowd(7)); h.wave(inc)
  M.refill(inc, M.crowd(9)); h.wave(inc)
  return inc
end
local function isBoss(h, inc) return h.members(inc)[1]:find("^GYM_") ~= nil end

-- a world whose boss level comes out exactly `x`-based: base level 20 (+20%), one player and ten workers of level x
local function levelWorld(x)
  local w = M.newWorld({ items = ITEMS })
  w.addBase({ level = 20, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { x, x, x, x, x, x, x, x, x, x } })
  w.addPlayer({ level = x, pos = { x = 1000.0, y = 1000.0, z = 0.0 } })
  return w
end

T.test("A1 gate: an answer prepared before the boss ids were known is asked again at the first wave, and the raid waits for it", function()
  -- the monster table is not readable at the first tick, so the raid is announced while no boss id is known: only the level is
  -- prepared. When the boss ids are checked and the first wave comes, the gate has no answer yet: the raid is not eligible yet.
  local w = M.newWorld({ items = ITEMS, noMonsterTable = true })
  w.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } })
  w.addPlayer({ level = 43, pos = { x = 1000.0, y = 1000.0, z = 0.0 }, towers = {} })
  local h = M.boot({ world = w })
  T.contains(h.logText(), "monster character table not readable yet")
  local inc = announced(h, w, NINJA, M.crowd(5))
  T.contains(h.logText(), "boss level prepared at its start")
  T.eq(#h.linesWith("gate for"), 0, "no boss id was known, no gate asked")
  local w2 = M.newWorld({ items = ITEMS })
  w.paths["/Game/Pal/DataTable/Character/DT_PalMonsterParameter.DT_PalMonsterParameter"] = w2.monsters
  w.paths["/Game/Pal/DataTable/Character/DT_PalMonsterParameter_Common.DT_PalMonsterParameter_Common"] = w2.paths["/Game/Pal/DataTable/Character/DT_PalMonsterParameter_Common.DT_PalMonsterParameter_Common"]
  M.runOnce()                                                 -- the start-up retry checks the boss ids
  T.contains(h.logText(), "bosses kept: Believer=GYM_LilyQueen FireCult=GYM_ThunderDragonMan Hunter=GYM_ElecPanda Labman=GYM_BlackGriffon Ninja=GYM_MoonQueen Police=GYM_Horus Viking=GYM_SnowTigerBeastman")
  h.wave(inc)
  T.contains(h.logText(), "eligibility not known yet: the gate has no answer yet")
  T.eq(#chanceLines(h), 0, "no roll without the gate's answer")
  T.eq(#h.linesWith("gate for GYM_MoonQueen: no"), 1, "the first wave's preparation asked it")
  M.refill(inc, M.crowd(7)); h.wave(inc)
  M.refill(inc, M.crowd(9)); h.wave(inc)
  T.falsy(isBoss(h, inc), "nobody online has beaten it")
  T.contains(h.logText(), "raid not eligible: no online member of the raided clan has beaten GYM_MoonQueen")
end)

T.test("R4 the chance rises 5, 10, 15 over the raids of one clan, and goes back to 5 when a boss comes", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE) })
  -- the draws sit between the steps: 0.07 misses at 5% and hits at 10%; 0.12 misses at 10% and hits at 15%
  M.script({ 0.07, 0.12, 0.12, 0.30, 0.04 })
  local a = fullRaid(h, w)
  T.falsy(isBoss(h, a), "step 0, 5%: 0.07 misses")
  local b = fullRaid(h, w)
  T.falsy(isBoss(h, b), "step 1, 10%: 0.12 misses")
  local c = fullRaid(h, w)
  T.truthy(isBoss(h, c), "step 2, 15%: 0.12 hits")
  local d = fullRaid(h, w)
  T.falsy(isBoss(h, d), "back at step 0, 5%: 0.30 misses")
  local e = fullRaid(h, w)
  T.truthy(isBoss(h, e), "step 1 again, 10%: 0.04 hits")
  local steps = {}
  for _, l in ipairs(chanceLines(h)) do steps[#steps + 1] = l:match("step (%d+), (%d+)%%") end
  T.eq(#chanceLines(h), 5, "one roll per raid")
  local got = {}
  for _, l in ipairs(chanceLines(h)) do got[#got + 1] = l:match("step (%d+), (%d+%%)") .. "/" .. l:match("step (%d+)") end
  T.contains(h.logText(), "step 0, 5%: no boss this time, the clan's chance rises to 10% (step 1)")
  T.contains(h.logText(), "step 1, 10%: no boss this time, the clan's chance rises to 15% (step 2)")
  T.contains(h.logText(), "step 2, 15%: the roll says boss")
  T.contains(h.logText(), "boss placed: the clan's chance goes back to 5%")
  T.eq(#h.linesWith("goes back to 5%"), 2)
  -- the chance only ever rises one step at a time and stops at 100%
  local l = chanceLines(h)
  T.contains(l[4], "step 0, 5%", "after a boss the clan is back at the first step")
  T.contains(l[5], "step 1, 10%")
  T.eq(bossWrites() > 0, true)
end)

T.test("R4 one roll per raid: three waves roll once, a fourth fire rolls nothing", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE) })
  local rolls = M.script({ 0.01 })
  local inc = fullRaid(h, w)
  T.eq(rolls.calls, 1, "one draw for the whole raid")
  M.refill(inc, M.crowd(9)); h.wave(inc)
  T.eq(rolls.calls, 1)
  T.eq(#chanceLines(h), 1)
  T.eq(bossWrites(), 1)
end)

T.test("R4 two clans are counted apart", function()
  local w = M.newWorld({ items = ITEMS })
  local b1 = w.addBase({ level = 22, group = 700, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } })
  local b2 = w.addBase({ level = 22, group = 701, pos = { x = 90000.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } })
  w.addPlayer({ level = 43, pos = { x = 1000.0, y = 1000.0, z = 0.0 } })
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE) })
  M.script({ 0.9, 0.9, 0.9, 0.07 })
  fullRaid(h, w, b1); fullRaid(h, w, b1)                   -- clan 700: two misses, now at step 2
  local other = fullRaid(h, w, b2)                          -- clan 701: its own first raid, 5%
  T.falsy(isBoss(h, other))
  local l = chanceLines(h)
  T.contains(l[1], "step 0, 5%"); T.contains(l[2], "step 1, 10%")
  T.contains(l[3], "step 0, 5%", "clan 701 starts at the first step whatever clan 700 did")
  local again = fullRaid(h, w, b1)                          -- clan 700 is at step 2, 15%: 0.07 hits
  T.contains(chanceLines(h)[4], "step 2, 15%")
  T.truthy(isBoss(h, again))
  fullRaid(h, w, b2)                                        -- clan 701 is at step 1 (one miss), unmoved by clan 700's boss
  T.contains(chanceLines(h)[5], "step 1, 10%")
end)

T.test("R4 two bases of one clan share one counter", function()
  local w = M.newWorld({ items = ITEMS })
  local b1 = w.addBase({ level = 22, group = 700, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } })
  local b2 = w.addBase({ level = 22, group = 700, pos = { x = 90000.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } })
  w.addPlayer({ level = 43, pos = { x = 1000.0, y = 1000.0, z = 0.0 } })
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE) })
  M.script({ 0.9, 0.9, 0.9 })
  fullRaid(h, w, b1)
  fullRaid(h, w, b2)
  fullRaid(h, w, b1)
  local l = chanceLines(h)
  T.contains(l[1], "step 0, 5%"); T.contains(l[2], "step 1, 10%"); T.contains(l[3], "step 2, 15%")
end)

T.test("R4 a restart keeps the step: the file is written from a timer and read once at the next start", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE) })
  T.contains(h.logText(), "chance state: no state file yet, every clan starts at the first step (5%)")
  M.script({ 0.9, 0.9 })
  fullRaid(h, w); fullRaid(h, w)
  M.runOnce()
  local text = fileText(statePath(h))
  T.truthy(text, "the state file is there")
  T.contains(text, "reprisal-state v1\n700:7:7:7=2\nend\n")
  T.eq(fileText(statePath(h) .. ".new"), nil, "no half-written file is left beside it")
  -- the server restarts: the same mod folder, a new process
  local w2 = world()
  local h2 = M.boot({ world = w2, reuse = h.dir })
  T.contains(h2.logText(), "chance state: read 1 clan counter(s) above the first step from reprisal-state.txt")
  M.script({ 0.9 })
  fullRaid(h2, w2)
  T.contains(chanceLines(h2)[#chanceLines(h2)], "step 2, 15%", "the third raid of the clan, after the restart")
  -- a boss resets it, and the reset is kept too
  M.script({ 0.01 })
  fullRaid(h2, w2)
  M.runOnce()
  T.contains(fileText(statePath(h2)), "reprisal-state v1\nend\n", "the clan is back at the first step: no line for it")
  local h3 = M.boot({ world = world(), reuse = h.dir })
  T.contains(h3.logText(), "read 0 clan counter(s)")
end)

T.test("R4 the state file is written from a queued timer, never inside a hook frame", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE) })
  M.script({ 0.9 })
  local inc = announced(h, w, NINJA, M.crowd(5))
  M.runOnce()
  local before = #M.opened
  h.fire(M.WAVE_PATH, inc)                                   -- the frame where the roll happens and the counter moves
  T.eq(#h.linesWith("boss chance: step 0"), 1, "the roll ran in the frame")
  for i = before + 1, #M.opened do T.falsy(M.opened[i].path:find("reprisal%-state"), "the frame opened " .. M.opened[i].path) end
  T.eq(fileText(statePath(h)), nil, "nothing is written yet")
  local renames = #M.renames
  M.runOnce(0)
  T.truthy(fileText(statePath(h)), "the queued timer wrote it")
  T.eq(#M.renames, renames + 1, "write beside, then rename")
  T.eq(M.renames[#M.renames].from, statePath(h) .. ".new")
  for _, ms in ipairs(M.delays) do T.eq(math.type(ms), "integer") end
  -- two changes before the timer runs ride on one write
  local w2 = world()
  local h2 = M.boot({ world = w2, config = cfgSource(CHANCE .. "\n" .. NOGATE) })
  M.script({ 0.9, 0.9 })
  local x, y = announced(h2, w2, NINJA, M.crowd(5)), announced(h2, w2, NINJA, M.crowd(5))
  M.runOnce()
  h2.fire(M.WAVE_PATH, x); h2.fire(M.WAVE_PATH, y)
  local r2 = #M.renames
  M.runOnce(0)
  T.eq(#M.renames, r2 + 1, "one write for two changes")
  T.contains(fileText(statePath(h2)), "700:7:7:7=2")
end)

T.test("R4 the rename onto an existing file fails (Windows rules): remove, then rename; the file is whole", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE), winRename = true })
  M.script({ 0.9, 0.9 })
  fullRaid(h, w)
  T.contains(fileText(statePath(h)), "700:7:7:7=1")
  local before = #M.renames
  fullRaid(h, w)
  T.contains(fileText(statePath(h)), "700:7:7:7=2", "the second write replaced the first")
  T.eq(#M.renames - before, 2, "the first rename was refused, the second went through after the remove")
  T.eq(fileText(statePath(h) .. ".new"), nil)
  T.notContains(h.logText(), "NOT saved")
end)

T.test("R4 a rename that never works: the failure is said once, the counter lives on, the data waits in the .new file", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE), winRename = "always" })
  M.script({ 0.9, 0.9 })
  fullRaid(h, w); fullRaid(h, w)
  T.eq(#h.linesWith("chance state NOT saved"), 1, "said once, not at every change")
  T.contains(chanceLines(h)[2], "step 1, 10%", "the counter went on in memory")
  T.eq(fileText(statePath(h)), nil)
  T.contains(fileText(statePath(h) .. ".new"), "700:7:7:7=2")
  -- the next start finds the data in the .new file
  local h2 = M.boot({ world = world(), reuse = h.dir })
  T.contains(h2.logText(), "read 1 clan counter(s) above the first step from reprisal-state.txt.new")
end)

T.test("R4 a missing or broken state file: every clan starts at the first step, with a log line", function()
  local broken = {
    { "garbage", "this is not a state file" },
    { "no tail", "reprisal-state v1\n700:7:7:7=2\n" },
    { "a bad line", "reprisal-state v1\n700:7:7:7=two\nend\n" },
    { "binary", "\0\1\2\3" },
    { "empty", "" },
  }
  for _, c in ipairs(broken) do
    local w = world()
    local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE), prepare = function(dir)
      local f = assert(io.open(dir .. "/reprisal-state.txt", "wb")); f:write(c[2]); f:close()
    end })
    T.contains(h.logText(), "chance state: reprisal-state.txt is broken", c[1])
    T.contains(h.logText(), "every clan starts at the first step (5%)", c[1])
    M.script({ 0.9 })
    fullRaid(h, w)
    T.contains(chanceLines(h)[1], "step 0, 5%", c[1] .. ": the first raid starts at the first step")
    M.runOnce()
    T.contains(fileText(statePath(h)), "700:7:7:7=1", c[1] .. ": the broken file is replaced by a good one")
  end
end)

T.test("R7 a raid that takes no roll still counts: no draw, no boss, and its clan one step up, once, whatever the reason", function()
  local cases = {
    { "no boss for the faction", function(w) return NINJA, "", nil end, "cfg.bosses = { Hunter = 'GYM_ElecPanda' }", nil, "no boss for its faction" },
    { "a monster group", function(w) return rowOf(w, "Invader_Group_Monster_Grade3_Basic") end, "", nil, "a raid of Pals" },
    { "a level below the boss's minimum", function() return NINJA end, "cfg.minBossLevel = { GYM_MoonQueen = 60 }", nil, "not eligible" },
    { "no online member has beaten the boss (the gate)", function() return NINJA end, "cfg.requireBeaten = true", { towers = {} }, "not eligible" },
    { "the gate cannot be read", function() return NINJA end, "cfg.requireBeaten = true", { recordFail = "record" }, "not eligible" },
  }
  for _, c in ipairs(cases) do
    local w = world()
    local pl = c[4]
    if pl then for _, p in ipairs(w.players) do p.setTowers({}) end end
    if pl and pl.recordFail then w = M.newWorld({ items = ITEMS }); w.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } }); w.addPlayer({ level = 43, pos = { x = 1000.0, y = 1000.0, z = 0.0 }, recordFail = "record" }) end
    local row = c[2](w)
    local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. (c[4] and "cfg.requireBeaten = true" or NOGATE) .. "\n" .. c[3]) })
    local rolls = M.script({ 0.0 })
    local inc = row == NINJA and fullRaid(h, w) or nil
    if not inc then
      local m = announced(h, w, row, M.crowd(5, "SheepBall", 20))
      h.wave(m)
      for _, n in ipairs({ 7, 9 }) do M.refill(m, M.crowd(n, "SheepBall", 20)); h.wave(m) end
    end
    M.runOnce()
    T.eq(#chanceLines(h), 0, c[1] .. ": no roll line")
    T.eq(rolls.calls, 0, c[1] .. ": no draw")
    T.eq(bossWrites(), 0, c[1] .. ": no boss")
    T.eq(#h.linesWith("raid counted ("), 1, c[1] .. ": three waves, one count")
    T.contains(h.logText(), "raid counted (" .. c[5] .. "): the clan's chance rises from 5% to 10% (step 1)", c[1])
    T.contains(fileText(statePath(h)) or "", "reprisal-state v1\n700:7:7:7=1\nend\n", c[1] .. ": the clan is one step up, in the file")
    T.eq(#h.linesWith("chance state saved"), 1, c[1])
  end
end)

T.test("R7 a non-eligible raid between two eligible ones raises the clan's step like any raid", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE .. "\ncfg.bosses = { Ninja = 'GYM_MoonQueen', Hunter = 'GYM_ElecPanda' }\ncfg.minBossLevel = { GYM_MoonQueen = 40, GYM_ElecPanda = 90 }") })
  M.script({ 0.9, 0.9 })
  fullRaid(h, w)                                             -- eligible, a miss: step 1 next
  local hunter = announced(h, w, rowOf(w, "Invader_Group_NPC_Grade1_Hunter"), M.crowd(6, "Hunter_Bat", 10))
  h.wave(hunter)                                             -- level 52 is below Zoe's 90 here: not eligible
  T.contains(h.logText(), "raid not eligible: boss level 52 is below the minimum 90 of GYM_ElecPanda")
  fullRaid(h, w)
  T.contains(h.logText(), "raid counted (not eligible): the clan's chance rises from 10% to 15% (step 2)")
  local l = chanceLines(h)
  T.eq(#l, 2); T.contains(l[2], "step 2, 15%", "the raid in between counted: a miss, a raid with no roll, then 15%")
end)

T.test("R7 PK's dozen: raids of Pals and gated raids raise the chance, the next eligible raid rolls at it, a boss puts it back to 5%", function()
  local w, base, ps = gworld({ { towers = {} } })           -- one online member who has beaten nothing yet
  local h = M.boot({ world = w, config = cfgSource(CHANCE) })
  local PALS = rowOf(w, "Invader_Group_Monster_Grade3_Basic")
  local rolls = M.script({ 0.30, 0.20 })
  local function pals()
    local m = announced(h, w, PALS, M.crowd(5, "SheepBall", 20))
    h.wave(m)
    for _, n in ipairs({ 7, 9 }) do M.refill(m, M.crowd(n, "SheepBall", 20)); h.wave(m) end
    return m
  end
  pals(); pals()                                            -- 5% -> 10% -> 15%
  fullRaid(h, w)                                            -- ninjas, Saya not beaten: no roll, 15% -> 20%
  T.eq(rolls.calls, 0, "nothing rolled so far")
  T.eq(#h.linesWith("raid counted (a raid of Pals)"), 2, "one count per raid of Pals, whatever its waves")
  T.contains(h.logText(), "raid counted (not eligible): the clan's chance rises from 15% to 20% (step 3)")
  ps[1].setTowers({ SakurajimaBoss = true })                 -- he beats Saya
  pals()                                                    -- 20% -> 25%
  local a = fullRaid(h, w)                                  -- eligible: rolls at 25%, 0.30 misses, 25% -> 30%
  T.falsy(isBoss(h, a))
  T.contains(chanceLines(h)[1], "step 4, 25%: no boss this time, the clan's chance rises to 30% (step 5)")
  local b = fullRaid(h, w)                                  -- rolls at 30%, 0.20 hits
  T.truthy(isBoss(h, b), "the boss comes")
  T.contains(chanceLines(h)[2], "step 5, 30%: the roll says boss")
  T.contains(h.logText(), "boss placed: the clan's chance goes back to 5%")
  M.runOnce()
  T.contains(fileText(statePath(h)), "reprisal-state v1\nend\n", "back at the first step: no line for the clan")
  pals()
  T.contains(h.logText(), "raid counted (a raid of Pals): the clan's chance rises from 5% to 10% (step 1)", "and it starts to rise again")
  T.eq(rolls.calls, 2, "two eligible raids, two draws")
end)

T.test("R7 a raid of Pals is counted in the wave frame from plain values, and the file is written by the timer", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE) })
  local m = announced(h, w, rowOf(w, "Invader_Group_Monster_Grade3_Basic"), M.crowd(5, "SheepBall", 20))
  local before = #M.opened
  local reads = gateReads(function() h.fire(M.WAVE_PATH, m) end)
  T.eq(reads, 0, "no clan and no record read in the frame")
  T.eq(#h.linesWith("raid counted (a raid of Pals)"), 1, "counted in the frame")
  for i = before + 1, #M.opened do T.falsy(M.opened[i].path:find("reprisal%-state"), "the frame opened " .. M.opened[i].path) end
  T.eq(fileText(statePath(h)), nil, "nothing is written yet")
  M.runOnce(0)
  T.contains(fileText(statePath(h)), "700:7:7:7=1")
  T.eq(#M.writes, 0, "a raid of Pals is never written to")
end)

T.test("R7 a raid of Pals whose OnInitialized did not fire counts on the shared counter, and the log says so", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE) })
  local m = w.newIncident({ row = rowOf(w, "Invader_Group_Monster_Grade3_Basic"), members = M.crowd(5, "SheepBall", 20) })
  for _, n in ipairs({ 5, 7, 9 }) do M.refill(m, M.crowd(n, "SheepBall", 20)); h.wave(m) end
  T.eq(#h.linesWith("raid counted (a raid of Pals)"), 1, "three waves, one count")
  T.eq(#h.linesWith("the shared \"unknown clan\" counter is used"), 1)
  M.runOnce()
  T.contains(fileText(statePath(h)), "reprisal-state v1\nunknown=1\nend\n")
end)

T.test("R7 a raid counted as not eligible that becomes eligible at a later wave rolls at the chance it started with, counted once", function()
  local w = M.newWorld({ items = ITEMS })
  w.addBase({ level = 0, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = {} })
  local p = w.addPlayer({ level = 5, pos = { x = 1000.0, y = 1000.0, z = 0.0 } })
  local h = M.boot({ world = w, config = cfgSource(NOGATE .. "\n" .. CHANCE .. "\ncfg.minBossLevel = { GYM_MoonQueen = 55 }") })
  local rolls = M.script({ 0.07, 0.99 })
  local inc = announced(h, w, NINJA, M.crowd(5))             -- level 20 (the floor) at the start: below Saya's 55
  rawget(p.char, "_p").CharacterParameterComponent = M.newObject("PalCharacterParameterComponent", { GetLevel = function() return 60 end })
  h.wave(inc)                                                -- the frame says "not eligible" and counts; the refresh then reads level 60
  T.contains(h.logText(), "raid not eligible: boss level 20 is below the minimum 55 of GYM_MoonQueen: no roll")
  T.contains(h.logText(), "raid counted (not eligible): the clan's chance rises from 5% to 10% (step 1)")
  T.eq(rolls.calls, 1, "eligible after the refresh: one draw")
  T.contains(chanceLines(h)[1], "step 0, 5%: no boss this time, the clan's chance rises to 10% (step 1)", "0.07 misses the 5% this raid started with")
  M.refill(inc, M.crowd(7)); h.wave(inc)
  M.refill(inc, M.crowd(9)); h.wave(inc)
  T.falsy(isBoss(h, inc))
  T.eq(#h.linesWith("raid counted ("), 1, "never counted a second time")
  M.runOnce()
  T.contains(fileText(statePath(h)), "700:7:7:7=1", "one raid, one step")
  fullRaid(h, w)
  T.contains(chanceLines(h)[2], "step 1, 10%", "the next raid rolls one step up, not two")
end)

T.test("R7 the roll line shows the draw and what a boss needed; a certain roll says no draw was made", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE) })
  M.script({ 0.0712, 0.0999 })
  fullRaid(h, w); fullRaid(h, w)
  local l = chanceLines(h)
  T.contains(l[1], "(step 1) | drew 0.071, a boss needs less than 0.050")
  T.contains(l[2], "the roll says boss, it comes at the last wave | drew 0.100, a boss needs less than 0.100", "0.0999 is below 10%: a hit, shown rounded")
  local w2 = world()
  local h2 = M.boot({ world = w2, config = cfgSource(NOGATE) })   -- the tests' chance of 1
  fullRaid(h2, w2)
  T.contains(chanceLines(h2)[1], "the roll says boss, it comes at the last wave | no draw, the chance decides alone")
end)

T.test("R7 with no boss switched on nothing is counted; a negotiator visit never counts", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\ncfg.bosses = {}") })
  local m = w.newIncident({ row = rowOf(w, "Invader_Group_Monster_Grade3_Basic"), members = M.crowd(5, "SheepBall", 20) })
  M.refill(m, M.crowd(5, "SheepBall", 20)); h.wave(m)
  fullRaid(h, w)
  M.runOnce()
  T.eq(#h.linesWith("raid counted"), 0)
  T.eq(fileText(statePath(h)), nil, "no boss can ever come: no counter, no file")
  local w2 = world()
  local h2 = M.boot({ world = w2, config = cfgSource(CHANCE) })
  local v = w2.newIncident({ row = NINJA, members = M.crowd(1), invaderType = 2 })
  h2.init(v); h2.wave(v)
  M.runOnce()
  T.eq(#h2.linesWith("raid counted"), 0, "a visit is not a raid")
  T.eq(fileText(statePath(h2)), nil)
end)

T.test("R7 the chance at its cap: a raid still counts once, and the line says it stays", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource("cfg.chanceStart = 0.9\ncfg.chanceStep = 0.05\ncfg.minBossLevel = { GYM_MoonQueen = 99 }") })
  for i = 1, 4 do fullRaid(h, w) end                         -- 90 -> 95 -> 100, then it stays
  T.contains(h.logText(), "raid counted (not eligible): the clan's chance rises from 95% to 100% (step 2)")
  T.eq(#h.linesWith("raid counted (not eligible): the clan's chance stays at 100% (step 2)"), 2)
  M.runOnce()
  T.contains(fileText(statePath(h)), "700:7:7:7=2")
end)


-- ================================================================ the settings of a world: storage and the raid's rules

local WORLD_ID = "0123456789ABCDEF0123456789ABCDEF"
local function withWorld(w, id)
  w.add("PalGameInstance", M.newObject("PalGameInstance", { GetSelectedWorldSaveDirectoryName = function() return id end }))
  return w
end
local function iniOf(id, lines) return "[" .. id .. "]\n" .. table.concat(lines, "\n") .. "\n" end
local function writeIni(text) return function(dir) local f = assert(io.open(dir .. "/world-settings.ini", "wb")); f:write(text); f:close() end end

T.test("W2 a world with settings of its own: they replace config.lua's five values at the raid's preparation, with one log line", function()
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

T.test("W3 a world that goes back to config.lua: leaving it for a world with no settings restores config.lua's five values", function()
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

-- ================================================================ the World Settings page (the six rows)

local OTHER_ID = "BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB"
local function iniPath(h) return h.dir .. "/world-settings.ini" end
-- a booted mod and the title menu's World Settings screen, its classes loaded unless opts.load is false
local function page(opts)
  opts = opts or {}
  local w = opts.world or withWorld(world(), opts.running or OTHER_ID)
  local h = M.boot({ world = w, config = opts.config or cfgSource(CHANCE), prepare = opts.prepare })
  local s = M.settingsScreen(w, h, opts.screen)
  if opts.load ~= false then s.load() end
  return h, s, w
end
local function optionOf(r) return rawget(r.obj, "_p").OptionType end

T.test("M1 the screen is watched for from the first tick; its nine hooks are registered when the game loads it, once", function()
  local w = withWorld(world(), WORLD_ID)
  local h = M.boot({ world = w, noTick = true })
  T.eq(#M.notifies, 0, "nothing is asked of the loader from the load thread")
  M.runOnce()
  T.eq(#M.notifies, 1, "one watch, for the World Settings screen")
  local regs = #M.hookRegs
  T.eq(regs, 4, "the three raid hooks and the fight-back hook, and none of the screen's: its classes are not loaded")
  local s = M.settingsScreen(w, h)
  s.load()
  T.eq(#M.hookRegs - regs, 9)
  for _, path in ipairs(M.SCREEN_PATHS) do T.truthy(w.hooks[path] and #w.hooks[path] == 1, path) end
  for _, fn in ipairs(M.notifies) do fn(s.outer) end          -- the game makes the screen again
  T.eq(#M.hookRegs - regs, 9, "each hook is registered once")
  T.eq(#M.forbidden, 0)
  T.eq(M.registerFailures, 0, "no registration was tried on a function that is not loaded")
  T.eq(#h.linesWith("World Settings"), 0, "nothing to say until a world is shown")
end)

-- the list in order: g1, g2... for the game's rows, R for Enable Raid Events, C for its caution text, m1..m5 for ours
local function order(s)
  local out = {}
  for _, r in ipairs(s.children) do
    if r == s.switchLike then out[#out + 1] = "R" elseif r == s.caution then out[#out + 1] = "C"
    else
      for i, o in ipairs(s.own) do if r == o then out[#out + 1] = "g" .. i end end
      for i, m in ipairs(s.rows()) do if r == m then out[#out + 1] = "m" .. i end end
    end
  end
  return table.concat(out, " ")
end

T.test("M2 a world with no settings of its own: six rows under Enable Raid Events, showing config.lua's values", function()
  local h, s = page()
  local res = s.open(WORLD_ID, false)
  T.eq(res.n, 0, "the hook callback returns nothing")
  local rows = s.rows()
  T.eq(#rows, 6); T.eq(s.created, 6)
  T.eq(#s.children, 11)
  T.eq(order(s), "g1 g2 R m1 m2 m3 m4 m5 m6 g3 g4", "under Enable Raid Events, the game's rows in their order")
  local titles = { "Reprisal: Boss chance at the first raid", "Reprisal: Chance gained per raid", "Reprisal: Highest boss level",
    "Reprisal: Only bosses you have beaten", "Reprisal: Boss raid message", "Reprisal: Boss raid cancel price" }
  for i, t in ipairs(titles) do
    T.eq(rows[i].title.text, t)
    T.truthy(type(rows[i].tip) == "string" and #rows[i].tip > 20, "row " .. i .. " has a tooltip")
    T.eq(rows[i].padding.Left, 8); T.eq(rows[i].padding.Top, 4)
  end
  T.eq(rows[1].value.text, "5%"); T.eq(rows[2].value.text, "5%"); T.eq(rows[3].value.text, "100")
  T.eq(rows[6].value.text, "300%", "the sixth row: the cancel price of a boss raid, 300% by default")
  T.eq(table.concat(rows[6].setups[1], ","), "300,100,1000"); T.eq(rawget(rows[6].obj, "_p").OverrideSliderStepValue, 10)
  T.truthy(rows[6].tip:find("100%-1000%%") and rows[6].tip:find("300%%"), "its tooltip names the range and the default")
  T.eq(table.concat(rows[1].setups[1], ","), "5,0,100"); T.eq(table.concat(rows[2].setups[1], ","), "5,0,25"); T.eq(table.concat(rows[3].setups[1], ","), "100,20,100")
  for _, i in ipairs({ 1, 2, 3, 6 }) do
    T.eq(optionOf(rows[i]), M.OPTION_SLIDER, "a slider takes the option type of the game's slider row")
    T.eq(rawget(rows[i].obj, "_p").IsOverrideSliderStep, true)
    T.eq(#rows[i].onoffs, 0)
  end
  T.eq(rawget(rows[1].obj, "_p").OverrideSliderStepValue, 1); T.eq(rawget(rows[3].obj, "_p").OverrideSliderStepValue, 5)
  for i = 4, 5 do
    T.eq(optionOf(rows[i]), M.OPTION_SWITCH, "a switch takes the option type of the game's On/Off row")
    T.eq(#rows[i].setups, 0); T.eq(rawget(rows[i].obj, "_p").IsOverrideSliderStep, nil)
  end
  T.eq(rows[4].onoffs[1], true, "config.lua: only beaten bosses"); T.eq(rows[5].onoffs[1], true, "config.lua: the message is on")
  T.falsy(s.edited(), "showing the draft is not an edit: the set-up calls' own events are not the player's")
  T.eq(#h.linesWith("World Settings: Reprisal's six rows are in place (config.lua's values)"), 1)
  T.eq(fileText(iniPath(h)), nil, "nothing is written by looking")
  T.eq(#s.own[1].setups, 0, "the game's own rows are never set up by the mod")
end)

T.test("M2 placed under Enable Raid Events: the game's rows below keep their order and their slots; moved once per screen", function()
  local h, s = page({ screen = { caution = true } })
  local before = {}
  for i = 3, 4 do local r = s.own[i]; before[i] = { r.padding.Left, r.padding.Top, r.padding.Right, r.padding.Bottom, r.horizontal, r.vertical } end
  s.open(WORLD_ID, false)
  T.eq(order(s), "g1 g2 R C m1 m2 m3 m4 m5 m6 g3 g4", "the caution text stays with its setting")
  for i = 3, 4 do
    local r = s.own[i]
    T.eq(table.concat({ r.padding.Left, r.padding.Top, r.padding.Right, r.padding.Bottom, r.horizontal, r.vertical }, ","),
      table.concat(before[i], ","), "the game's row " .. i .. " keeps its slot")
  end
  for _, r in ipairs(s.rows()) do T.eq(r.padding.Left, 8); T.eq(r.padding.Top, 4) end
  local moves = s.moves
  s.open(WORLD_ID, false)
  T.eq(s.moves, moves, "the screen set up again finds the rows in place and moves nothing")
  T.eq(order(s), "g1 g2 R C m1 m2 m3 m4 m5 m6 g3 g4")
  T.eq(#h.linesWith("Reprisal's rows stay at its end"), 0); T.eq(#h.linesWith("could not be moved"), 0)
end)

T.test("M2 a moved game row keeps its lit or greyed look (Random Pal Mode of a new world), also when it is built again", function()
  local h, s = page({ screen = { greyed = { [4] = true } } })
  s.open(WORLD_ID, true)
  T.eq(order(s), "g1 g2 R m1 m2 m3 m4 m5 m6 g3 g4")
  T.eq(s.own[3].look, true, "a lit row below the anchor is lit again after the move")
  T.eq(s.own[4].look, false, "a greyed row stays greyed")
  T.eq(rawget(s.own[3].obj, "_p").NowEnabled, true); T.eq(rawget(s.own[4].obj, "_p").NowEnabled, false)
  T.eq(s.own[1].look, true, "a row above the anchor is not touched")
  s.own[3].look = false                                   -- the game builds the row again and loses its look once more
  h.fire(M.CONSTRUCT_PATH, s.own[3].obj); M.runOnce(0)
  T.eq(s.own[3].look, true, "replayed from a timer when the moved row is built again")
  s.own[1].look = false
  h.fire(M.CONSTRUCT_PATH, s.own[1].obj); M.runOnce(0)
  T.eq(s.own[1].look, false, "a row that was never moved is left to the game")
end)

T.test("M2 a moved selector gets its bars back and a moved button keeps its text (Random Pal Mode and its Seed, 2026-12-05)", function()
  local _, s = page({ screen = { selector = { [3] = { { "No Randomization", "By Region", "Completely Random" }, 0 } }, button = { [4] = "" } } })
  s.open(WORLD_ID, true)
  T.eq(order(s), "g1 g2 R m1 m2 m3 m4 m5 m6 g3 g4")
  local lr = s.own[3].lr
  T.eq(lr.bars, 3, "the bars are built again from the same choices")
  T.eq(lr.current, 0, "at the same index"); T.eq(lr.choices[3], "Completely Random")
  T.eq(s.own[4].button, "", "an empty Seed stays empty, so the game makes a seed when Completely Random is picked")
  local _, s2 = page({ screen = { button = { [3] = "9FE022B84FC02DFF6531" } } })
  s2.open(WORLD_ID, false)
  T.eq(s2.own[3].button, "9FE022B84FC02DFF6531", "a seed the game showed is shown again")
end)

T.test("M2 every row below the anchor keeps its order; without Enable Raid Events the rows stay at the end, with one line", function()
  local _, s = page({ screen = { raidAt = 1 } })   -- Enable Raid Events under the first row: three of the game's rows below
  s.open(WORLD_ID, false)
  T.eq(order(s), "g1 R m1 m2 m3 m4 m5 m6 g2 g3 g4")
  local h2, s2 = page({ screen = { raidAt = false } })
  s2.open(WORLD_ID, false)
  T.eq(order(s2), "g1 g2 g3 g4 m1 m2 m3 m4 m5 m6")
  T.eq(#h2.linesWith("World Settings: Enable Raid Events is not in the list; Reprisal's rows stay at its end"), 1)
  T.eq(#h2.linesWith("World Settings: Reprisal's six rows are in place (config.lua's values)"), 1, "the rows still work")
end)

T.test("M2 the echo of a set-up call is not the player's hand: each row is set up once and nothing counts as an edit", function()
  local h, s = page({ screen = { echo = 0.4 } })              -- the game's slider answers 5.4 when it is given 5
  s.open(WORLD_ID, false)
  local rows = s.rows()
  for _, i in ipairs({ 1, 2, 3, 6 }) do T.eq(#rows[i].setups, 1, "slider " .. i .. " was set up once") end
  for i = 4, 5 do T.eq(#rows[i].onoffs, 1, "switch " .. i .. " was set up once") end
  T.falsy(s.edited())
  T.eq(rows[1].value.text, "5%")
  s.save(true); M.runOnce(0)
  T.eq(fileText(iniPath(h)), nil, "nothing to keep")
end)

T.test("M3 the player's hand: the draft follows, the value reads with its unit, a level snaps to its step, the game's own rows are not ours", function()
  local h, s = page()
  s.open(WORLD_ID, false)
  local rows = s.rows()
  s.move(2, 4.0)
  T.eq(rows[2].value.text, "4%"); T.truthy(s.edited(), "the game is told the settings were edited")
  s.move(2, 0.0)
  T.eq(rows[2].value.text, "Off", "no gain per raid reads Off")
  s.move(1, 0.0)
  T.eq(rows[1].value.text, "0%", "the first chance has no Off")
  local before = #rows[3].setups
  s.move(3, 57.4)
  T.eq(rows[3].value.text, "55"); T.eq(#rows[3].setups, before + 1, "the slider is put on the step")
  T.eq(table.concat(rows[3].setups[#rows[3].setups], ","), "55,20,100")
  s.move(3, 55.0)
  T.eq(#rows[3].setups, before + 1, "a value already on its step is left alone")
  s.move(3, 0 / 0)
  T.eq(rows[3].value.text, "55", "not a number: the draft stays")
  -- the game's slider writes its bare number after telling the row: the unit comes back
  rows[1].value.text = "12"
  T.eq(h.fire(M.DISPLAY_PATHS[1], rows[1].slider).n, 0)
  T.eq(rows[1].value.text, "0%")
  rows[2].title.text = "?"
  h.fire(M.CONSTRUCT_PATH, rows[2].obj)
  T.eq(rows[2].title.text, "Reprisal: Chance gained per raid", "a row built again by the game gets its title back")
  -- one of the game's own rows moves: nothing of ours
  local writes = #M.writes
  h.fire(M.SLIDER_EVENT, s.own[1].obj, 3.0); h.fire(M.SWITCH_EVENT, s.own[2].obj, true); h.fire(M.DISPLAY_PATHS[2], s.own[1].slider); h.fire(M.CONSTRUCT_PATH, s.own[3].obj)
  T.eq(#M.writes, writes, "nothing written for a row that is not ours")
  T.eq(s.own[1].title.text, nil); T.eq(#s.own[1].setups, 0)
  T.eq(fileText(iniPath(h)), nil, "a slider move keeps nothing")
end)

T.test("M4 kept only when the game says it saved, from a queued timer; the world then plays by its own values", function()
  local w = withWorld(gworld({ { towers = {} } }), WORLD_ID)             -- nobody has beaten the boss: config.lua's gate says no
  local h, s = page({ world = w })
  s.open(WORLD_ID, false)
  s.move(1, 100.0); s.move(4, false); s.move(3, 30.0)
  s.save(false); M.runOnce(0)
  T.eq(fileText(iniPath(h)), nil, "the game did not save: nothing kept")
  local opened = #M.opened
  T.eq(s.save(true).n, 0)
  for i = opened + 1, #M.opened do T.falsy(M.opened[i].path:find("world%-settings"), "the save frame opened " .. M.opened[i].path) end
  T.eq(fileText(iniPath(h)), nil, "nothing is written inside the hook frame")
  M.runOnce(0)
  T.contains(fileText(iniPath(h)), "[" .. WORLD_ID .. "]\nchanceStartPercent=100\nchanceStepPercent=5\nmaxBossLevel=30\nrequireBeaten=0\nannounce=1\n")
  T.eq(#h.linesWith("World Settings: Reprisal's values are kept for the selected world: boss chance 100% at the first raid, 5% gained per raid, highest boss level 30, beaten bosses only Off, boss raid message On"), 1)
  s.save(true); M.runOnce(0)
  T.eq(#h.linesWith("values are kept"), 1, "nothing changed since: nothing written again")
  T.notContains(h.logText(), WORLD_ID)
  local inc = fullRaid(h, w)
  T.eq(h.members(inc)[1], "GYM_MoonQueen/30/no", "the world's own values: 100%, any boss, level 30 at most")
end)

T.test("M4 a cancelled edit keeps nothing: the screen set up again shows the kept values, and a save then writes nothing", function()
  local h, s = page()
  s.open(WORLD_ID, false)
  s.move(1, 60.0)
  s.open(WORLD_ID, false)                                     -- the player left without saving and came back
  T.eq(s.created, 6, "the same six rows")
  T.eq(s.row(1).value.text, "5%", "the draft is gone")
  s.save(true); M.runOnce(0)
  T.eq(fileText(iniPath(h)), nil)
end)

T.test("M5 a new world: its values wait until the game names it, then are kept under that name", function()
  local now = OTHER_ID                                        -- the world selected before
  local w = world()
  w.add("PalGameInstance", M.newObject("PalGameInstance", { GetSelectedWorldSaveDirectoryName = function() return now end }))
  local h, s = page({ world = w })
  s.open("", true)                                            -- a world about to be made has no folder
  T.eq(#s.rows(), 6)
  T.eq(#h.linesWith("World Settings: Reprisal's six rows are in place (a new world)"), 1)
  s.move(2, 10.0); s.move(5, true)
  T.eq(s.start().n, 0)
  M.runOnce()
  T.eq(fileText(iniPath(h)), nil, "still the old world's name: nothing kept yet")
  now = WORLD_ID
  M.runOnce()
  T.contains(fileText(iniPath(h)), "[" .. WORLD_ID .. "]\nchanceStartPercent=5\nchanceStepPercent=10\nmaxBossLevel=100\nrequireBeaten=1\nannounce=1\n")
  T.notContains(fileText(iniPath(h)), OTHER_ID)
  T.eq(#h.linesWith("World Settings: Reprisal's values are kept for the new world"), 1)
  T.eq(M.runOnce(), 0, "no timer is left running")
end)

T.test("M5 a new world left as it is keeps nothing; one that never starts is given up with one line", function()
  local now = OTHER_ID
  local w = world()
  w.add("PalGameInstance", M.newObject("PalGameInstance", { GetSelectedWorldSaveDirectoryName = function() return now end }))
  local h, s = page({ world = w })
  s.open("", true)
  s.start()
  T.eq(M.runOnce(), 0, "nothing was changed: nothing waits")
  now = WORLD_ID
  T.eq(fileText(iniPath(h)), nil)
  now = OTHER_ID
  s.open("", true)
  s.move(1, 50.0)
  s.start()
  for i = 1, 60 do M.runOnce() end
  T.eq(#h.linesWith("World Settings: the new world was not seen to start, Reprisal's values were NOT kept for it"), 1)
  T.eq(M.runOnce(), 0, "the wait ended")
  T.eq(fileText(iniPath(h)), nil)
end)

T.test("M6 the screen shown for another world reuses its rows and shows that world's own values; an unknown world keeps nothing", function()
  local ini = iniOf(OTHER_ID, { "chanceStartPercent=40", "chanceStepPercent=0", "maxBossLevel=60", "requireBeaten=0", "announce=1" })
  local h, s = page({ prepare = writeIni(ini) })
  s.open(WORLD_ID, false)
  s.move(1, 70.0)
  s.open(OTHER_ID, false)
  T.eq(s.created, 6, "no second set of rows"); T.eq(#s.children, 11)
  T.eq(order(s), "g1 g2 R m1 m2 m3 m4 m5 m6 g3 g4", "the rows stay under Enable Raid Events")
  local rows = s.rows()
  T.eq(rows[1].value.text, "40%"); T.eq(rows[2].value.text, "Off"); T.eq(rows[3].value.text, "60")
  T.eq(rows[4].onoffs[#rows[4].onoffs], false); T.eq(rows[5].onoffs[#rows[5].onoffs], true)
  T.eq(#h.linesWith("World Settings: Reprisal's six rows are in place (this world's own values)"), 1)
  s.save(true); M.runOnce(0)
  T.eq(fileText(iniPath(h)), ini, "the first world's unsaved edit went nowhere, the file is as it was")
  s.open("not a world folder", false)
  T.eq(#h.linesWith("World Settings: the selected world could not be identified, Reprisal's rows are not shown"), 1)
  s.move(1, 90.0)
  s.save(true); M.runOnce(0)
  T.eq(fileText(iniPath(h)), ini, "a world that is not known keeps nothing")
end)

T.test("M7 the game's own rows can come a few frames late: the rows are added then; never there, one line and no more tries", function()
  local h, s = page({ screen = { notReady = true } })
  s.open(WORLD_ID, false)
  T.eq(#s.rows(), 0); T.eq(#h.linesWith("World Settings"), 0, "waiting, not failing")
  M.runOnce(); M.runOnce()
  T.eq(#s.rows(), 0)
  s.ready()
  M.runOnce()
  T.eq(#s.rows(), 6)
  T.eq(#h.linesWith("World Settings: Reprisal's six rows are in place"), 1)
  local h2, s2 = page({ screen = { notReady = true } })
  s2.open(WORLD_ID, false)
  for i = 1, 30 do M.runOnce() end
  T.eq(#h2.linesWith("World Settings: Reprisal's rows could not be added: the game's own rows are not there yet"), 1)
  T.eq(M.runOnce(), 0, "no retry is left")
  T.eq(s2.created, 0)
end)

T.test("M8 a screen function the game says is native is never hooked, and the log says which", function()
  local w = withWorld(world(), WORLD_ID)
  local h = M.boot({ world = w })
  local regs = #M.hookRegs
  local s = M.settingsScreen(w, h, { native = { [M.SAVED_PATH] = true } })
  s.load()
  T.eq(#M.hookRegs - regs, 8)
  T.eq(w.hooks[M.SAVED_PATH], nil)
  T.eq(#h.linesWith("World Settings: a hook is NOT registered (a native function cannot be ruled out): OnCompletedSaveSetting"), 1)
  for _, fn in ipairs(M.notifies) do fn(s.outer) end
  T.eq(#h.linesWith("a hook is NOT registered"), 1, "said once")
end)

T.test("M9 a server never builds the screen: no hook of it, no line about it, and the raids run as before", function()
  local w = withWorld(world(), WORLD_ID)
  local h = M.boot({ world = w, config = cfgSource(NOGATE) })
  local inc = fullRaid(h, w)
  T.truthy(isBoss(h, inc))
  T.eq(#M.hookRegs, 4)
  T.eq(#h.linesWith("World Settings"), 0)
  T.eq(#M.forbidden, 0)
  T.eq(fileText(iniPath(h)), nil)
end)

T.test("M9 a callback of the screen that fails is said in the log and never reaches the game", function()
  local h, s = page()
  s.open(WORLD_ID, false)
  rawget(s.row(1).obj, "_p").Text_OptionTitle = nil            -- the row lost its title widget
  T.eq(h.fire(M.CONSTRUCT_PATH, s.row(1).obj).n, 0, "the callback returned normally")
  T.eq(#h.linesWith("World Settings: a callback failed:"), 1)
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
  T.contains(h3.logText(), "minBossLevel=GYM_BlackGriffon=50,GYM_ElecPanda=20,GYM_Horus=40,GYM_LilyQueen=20,GYM_MoonQueen=55,GYM_SnowTigerBeastman=60,GYM_ThunderDragonMan=30")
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

T.test("R4 a roll that said boss but whose write could not be made counts as an eligible raid without a boss", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. NOGATE .. "\ncfg.chanceStart = 0.5\ncfg.chanceStep = 0.05") })
  M.script({ 0.1 })
  local inc = announced(h, w, rowOf(w, "Invader_Group_NPC_Grade1_Hunter"), {})   -- an empty member array
  h.wave(inc)
  T.contains(h.logText(), "the roll says boss")
  T.contains(h.logText(), "boss NOT placed: the member array is empty")
  T.contains(h.logText(), "the roll said boss but none was placed: the clan's chance was raised to 55% (step 1)")
  M.runOnce()
  T.contains(fileText(statePath(h)), "700:7:7:7=1")
end)

T.test("R4 a roll that said boss, then a raid that ends before its boss wave, raises the clan one step", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE) })
  M.script({ 0.01, 0.99 })
  local inc = announced(h, w, NINJA, M.crowd(5))
  h.wave(inc)                                                -- wave 1 of 3: the roll says boss; the raid then ends
  T.contains(h.logText(), "the roll says boss")
  T.eq(bossWrites(), 0)
  M.runOnce()
  T.contains(fileText(statePath(h)), "700:7:7:7=1", "the step went up at the roll, not at the boss wave")
  fullRaid(h, w)                                             -- the clan's next raid
  local l = chanceLines(h)
  T.contains(l[#l], "step 1, 10%", "an eligible raid that got no boss raised the clan one step")
end)

T.test("R4 a roll that said boss, then a server restart before the boss wave, keeps the raised step", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE) })
  M.script({ 0.01 })
  local inc = announced(h, w, NINJA, M.crowd(5))
  h.wave(inc)
  M.runOnce()                                                -- the state is written; the process then dies (the hit lived in memory only)
  local w2 = world()
  local h2 = M.boot({ world = w2, reuse = h.dir })
  M.script({ 0.99 })
  fullRaid(h2, w2)
  local l = chanceLines(h2)
  T.contains(l[#l], "step 1, 10%", "after the restart the clan is one step up")
end)

T.test("R4 a roll that said boss and a boss placed puts the clan back to the first step, the early raise included", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE) })
  M.script({ 0.01, 0.99 })
  fullRaid(h, w)                                             -- 5%: hit, boss placed
  T.eq(bossWrites(), 1)
  M.runOnce()
  T.contains(fileText(statePath(h)), "reprisal-state v1\nend\n", "no counter kept after a boss")
  fullRaid(h, w)
  local l = chanceLines(h)
  T.contains(l[#l], "step 0, 5%")
  T.eq(#h.linesWith("none was placed"), 0)
end)

T.test("RV3 a preparation finishing after the raid's last wave never rolls (one-wave raid, the 3 s retry runs late)", function()
  local w = M.newWorld({ items = ITEMS })
  w.addPlayer({ level = 50, pos = { x = 1000.0, y = 1000.0, z = 0.0 } })
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. NOGATE .. "\n" .. CHANCE) })
  local rolls = M.script({ 0.0 })
  local inc = w.newIncident({ lateRow = true, members = {} })
  h.init(inc)                                                -- announced with no base yet: the early preparation fails at 0 ms
  w.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } })
  M.choose(inc, rowOf(w, "Invader_Group_NPC_Grade1_Hunter"))
  local run = M.runOnce
  M.runOnce = function() return 0 end                        -- M.refill runs every pending timer: here the 3 s retry must wait
  M.refill(inc, M.crowd(6, "Hunter_Bat", 10))
  M.runOnce = run
  T.eq(#M.once, 1, "the 3 s retry is still pending")
  h.wave(inc)                                                -- the raid's only wave; the retry has not run
  T.eq(h.members(inc)[1], "Hunter_Bat/10/no")
  run()                                                      -- the retry runs now, after the raid's only wave
  T.eq(rolls.calls, 0, "no late roll")
  T.eq(bossWrites(), 0)
  T.eq(#chanceLines(h), 0)
  T.eq(#h.linesWith("raid counted (no answer by its last wave)"), 1, "the raid counted at its only wave, once")
  T.contains(fileText(statePath(h)) or "", "reprisal-state v1\nunknown=1\nend\n", "its clan was not read by then: the shared counter took the step")
end)

T.test("R4 the chance stops at 100%: a certain roll draws nothing, and a boss resets it", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(NOGATE .. "\ncfg.chanceStart = 0.9\ncfg.chanceStep = 0.05") })
  local rolls = M.script({ 0.99, 0.99, 0.99, 0.99 })
  fullRaid(h, w)                                             -- 90%: 0.99 misses
  fullRaid(h, w)                                             -- 95%: 0.99 misses
  fullRaid(h, w)                                             -- 100%: no draw at all
  T.eq(rolls.calls, 2, "a chance of 1 draws nothing")
  T.contains(chanceLines(h)[3], "step 2, 100%")
  T.eq(bossWrites(), 1)
  fullRaid(h, w)                                             -- back at 90%
  T.contains(chanceLines(h)[4], "step 0, 90%")
end)

T.test("R4 the clan cannot be read: the shared \"unknown clan\" counter is used, and the log says so", function()
  local w = M.newWorld({ items = ITEMS })
  local b = w.addBase({ level = 22, group = false, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } })
  w.addPlayer({ level = 43, pos = { x = 1000.0, y = 1000.0, z = 0.0 } })
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE) })
  M.script({ 0.9, 0.9 })
  fullRaid(h, w); fullRaid(h, w)
  T.eq(#h.linesWith("the shared \"unknown clan\" counter is used"), 2)
  T.contains(chanceLines(h)[2], "step 1, 10%")
  M.runOnce()
  T.contains(fileText(statePath(h)), "reprisal-state v1\nunknown=2\nend\n")
  -- with the gate on, an unreadable clan is an unreadable gate: not eligible, no roll; the raid counts on the shared counter
  local h2 = M.boot({ world = w, config = cfgSource(CHANCE) })
  fullRaid(h2, w)
  T.eq(#chanceLines(h2), 0)
  T.eq(#h2.linesWith("raid counted (not eligible)"), 1)
end)

T.test("R4 no player name, id, address or clan key in any chance line, any print or the log", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE) })
  M.script({ 0.9, 0.01 })
  fullRaid(h, w); fullRaid(h, w)
  h.wave(announced(h, w, rowOf(w, "Invader_Group_Monster_Grade3_Basic"), M.crowd(5, "SheepBall", 20)))   -- a raid that only counts
  T.eq(#h.linesWith("raid counted (a raid of Pals)"), 1)
  M.runOnce()
  local all = h.logText() .. "\n" .. table.concat(M.printed, "\n")
  for _, secret in ipairs({ "700:7:7:7", "700, B", "SecretPlayerName", "SecretAccount", "9:9:9:9", "reprisal-state.txt.new" }) do
    if secret ~= "reprisal-state.txt.new" then T.notContains(all, secret) end
  end
  T.contains(all, "step 0, 5%")
  T.contains(fileText(statePath(h)) or "", "reprisal-state v1", "the file is the one place that holds the key")
end)

T.test("R5 OnInitialized: the hook reads nothing but InvaderType and the key, the preparation runs from a queued task", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(NOGATE) })
  local inc = w.newIncident({ lateRow = true, members = {} })
  M.watch({ "ChosenInvaderDataRowName", "InvaderMember", "IndividualHandleList", "SpawnedCount", "MemberCount", "GroupIdBelongTo", "GuildBelongTo", "RecordData", "WorkerDirector", "GetTargetCampModel" })
  h.fire(M.INIT_PATH, inc)
  local inFrame = #M.watchHits
  local hits = table.concat(M.watchHits, ",")
  M.unwatch()
  T.eq(inFrame, 0, "the init frame read: " .. hits)
  T.eq(#M.writes, 0)
  T.eq(#h.linesWith("level not prepared"), 0)
  M.watch({ "GroupIdBelongTo", "WorkerDirector" })
  M.runOnce(0)
  T.truthy(#M.watchHits > 0, "the queued task reads the base and its clan")
  M.unwatch()
  local ok = false
  for _, l in ipairs(h.lines()) do if l:find("a raid is announced (OnInitialized)", 1, true) then ok = true end end
  T.truthy(ok, "one line says the raid was announced")
  for _, ms in ipairs(M.delays) do T.eq(math.type(ms), "integer") end
  T.eq(M.timerReturns, 0)
end)

T.test("R5 OnInitialized: a negotiator visit (type 2) and a context that is not an incident are ignored", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(NOGATE) })
  local v = w.newIncident({ lateRow = true, members = {}, invaderType = 2 })
  h.init(v)
  T.eq(h.fire(M.INIT_PATH, M.newObject("Other", {})).n, 0)
  T.eq(#h.linesWith("a raid is announced"), 0)
  T.eq(h.tracker, nil)
  M.runOnce()
  T.eq(#h.linesWith("players in base"), 0, "nothing was prepared")
  T.eq(h.w.managerCalls[1], nil)
end)

T.test("R5 the early hook prepares the gate for every switched-on boss, once; the wave only reads the answer", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(ALL7) })
  local inc = announced(h, w, NINJA, M.crowd(5))
  T.eq(#h.linesWith("gate for"), 7, "one gate line per switched-on boss, before the faction is known")
  T.contains(h.logText(), "gate for GYM_MoonQueen: yes")
  T.contains(h.logText(), "players in base=1")
  local reads = gateReads(function() h.wave(inc); M.refill(inc, M.crowd(7)); h.wave(inc); M.refill(inc, M.crowd(9)); h.wave(inc) end)
  T.eq(#h.linesWith("gate for"), 7, "the waves ask nothing again")
  T.truthy(isBoss(h, inc))
  T.contains(h.logText(), ", prepared at the raid's start")
end)

T.test("R5 a multi-wave raid answered at its start gets its roll in the first wave's frame, from plain values", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE) })
  M.script({ 0.9 })
  local inc = announced(h, w, NINJA, M.crowd(5))
  local reads = gateReads(function() h.fire(M.WAVE_PATH, inc) end)
  T.eq(reads, 0, "no clan and no record read in the frame")
  T.eq(#chanceLines(h), 1, "the roll happened in the first wave frame, before the last wave is written")
  T.eq(bossWrites(), 0)
end)

T.test("R5 OnInitialized did not fire: the first wave prepares the answer, a 3-wave raid still gets its boss, a one-wave raid none", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(ALL7) })
  local inc = raid(w)
  play3(h, inc)
  T.truthy(isBoss(h, inc))
  T.notContains(h.logText(), "prepared at the raid's start")
  T.contains(h.logText(), "boss level: players in base=1")
  -- one wave, no early hook: no answer by its only wave, no roll; the raid counts, on the shared counter (no clan was read)
  local h2 = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. CHANCE .. "\n" .. NOGATE) })
  local one = w.newIncident({ row = rowOf(w, "Invader_Group_NPC_Grade1_Hunter"), members = M.crowd(6, "Hunter_Bat", 10) })
  M.refill(one, M.crowd(6, "Hunter_Bat", 10)); h2.wave(one)
  T.eq(h2.members(one)[1], "Hunter_Bat/10/no")
  T.eq(#chanceLines(h2), 0, "no roll")
  T.contains(h2.logText(), "no boss: the raid reached its last wave")
  T.contains(h2.logText(), "raid counted (no answer by its last wave): the clan's chance rises from 5% to 10% (step 1)")
  M.runOnce()
  T.contains(fileText(statePath(h2)) or "", "reprisal-state v1\nunknown=1\nend\n")
end)

T.test("R5 fallback: the roll is made when the first wave's preparation completes, before the second wave", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE) })
  M.script({ 0.9 })
  local inc = raid(w)
  M.refill(inc, M.crowd(5)); h.wave(inc)                      -- the first wave queues the preparation, which runs right after the hook
  T.eq(#chanceLines(h), 1, "decided before wave 2 begins")
  T.eq(#h.linesWith("wave 2/"), 0)
end)

T.test("R5 the early preparation that finds no base is tried again 3 s later, and a one-wave raid then gets its boss", function()
  local w = M.newWorld({ items = ITEMS })
  w.addPlayer({ level = 43, pos = { x = 1000.0, y = 1000.0, z = 0.0 } })
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. NOGATE) })
  local inc = w.newIncident({ lateRow = true, members = {} })
  h.init(inc)
  T.contains(h.logText(), "raid not prepared at its start: the raided base could not be found (tried again in 3 s)")
  w.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } })
  M.runOnce()                                                -- the 3 s retry
  T.contains(h.logText(), "players in base=1")
  M.choose(inc, rowOf(w, "Invader_Group_NPC_Grade1_Hunter"))
  M.refill(inc, M.crowd(6, "Hunter_Bat", 10))
  h.wave(inc)
  T.eq(h.members(inc)[1], "GYM_ElecPanda/52/no")
  T.eq(#h.linesWith("raid not prepared at its start"), 1, "tried once more, not again")
end)

T.test("R5 an early record with no wave is adopted by the first wave: no restart line, one record", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(NOGATE) })
  local inc = announced(h, w, NINJA, M.crowd(5))
  h.wave(inc)
  T.notContains(h.logText(), "an older record under this raid's key was dropped")
  T.eq(#h.linesWith("wave 1/3"), 1)
end)

T.test("R4 a step never goes above the cap: at 100% a raid that gets no boss stays at the last step", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. NOGATE .. "\ncfg.chanceStart = 0.9\ncfg.chanceStep = 0.05") })
  for i = 1, 3 do
    local inc = announced(h, w, rowOf(w, "Invader_Group_NPC_Grade1_Hunter"), {})   -- an empty member array: no boss can be written
    h.wave(inc)
  end
  local l = h.linesWith("the roll said boss but none was placed")
  T.eq(#l, 3)
  T.contains(l[1], "raised to 95% (step 1)"); T.contains(l[2], "raised to 100% (step 2)"); T.contains(l[3], "raised to 100% (step 2)")
  M.runOnce()
  T.contains(fileText(statePath(h)), "700:7:7:7=2")
end)

T.test("R4 the state holds at most 500 clans: one more is said and stays at the first step", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE), prepare = function(dir)
    local t = { "reprisal-state v1" }
    for i = 1, 500 do t[#t + 1] = i .. ":0:0:0=3" end
    t[#t + 1] = "end"
    local f = assert(io.open(dir .. "/reprisal-state.txt", "wb")); f:write(table.concat(t, "\n") .. "\n"); f:close()
  end })
  T.contains(h.logText(), "read 500 clan counter(s)")
  M.script({ 0.9, 0.9 })
  fullRaid(h, w); fullRaid(h, w)
  T.eq(#h.linesWith("chance state is full (500 clans)"), 1, "said once")
  T.contains(chanceLines(h)[2], "step 0, 5%", "the new clan cannot rise")
  M.runOnce()
  local text = fileText(statePath(h))
  local n = 0
  for _ in text:gmatch("=3\n") do n = n + 1 end
  T.eq(n, 500); T.notContains(text, "700:7:7:7")
end)

T.test("R5 with no boss switched on, OnInitialized prepares nothing and no raid is tracked", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource("cfg.bosses = {}") })
  local inc = w.newIncident({ lateRow = true, members = {} })
  h.init(inc)
  T.eq(#h.linesWith("a raid is announced"), 0)
  M.runOnce()
  T.eq(#h.linesWith("boss level prepared"), 0)
end)


T.test("R1 the version line and the log carry the new name", function()
  local h = M.boot({ world = world() })
  local first = h.lines()[1]
  T.truthy(first:match("^%d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d Reprisal v0%.2%.0%-dev loaded$"), first)
  T.eq(M.printed[1], "[Reprisal] Reprisal v0.2.0-dev loaded\n")
  local f = io.open(h.dir .. "/reprisal.log", "r"); T.truthy(f); if f then f:close() end
  T.eq(fileText(h.dir .. "/" .. "pali" .. "sade.log"), nil)
end)

-- ================================================================ round 4, F1: the game's real tower keys

-- the keys the real server gave for a player who had beaten five towers (2026-11-28)
local REAL_TOWERS = { BOSS_BATTLE_NAME_GrassBoss = true, BOSS_BATTLE_NAME_ForestBoss = true, BOSS_BATTLE_NAME_ElectricBoss = true,
  BOSS_BATTLE_NAME_DesertBoss = true, BOSS_BATTLE_NAME_SnowBoss = true }

T.test("F1 the gate reads the real prefixed keys: the five beaten towers open their bosses, Saya's (not beaten) is a real no", function()
  local w = gworld({ { towers = REAL_TOWERS } })
  local h = M.boot({ world = w, config = cfgSource(ALL7) })
  local a = w.newIncident({ row = rowOf(w, "Invader_Group_NPC_Grade2_Hunter"), members = M.crowd(4, "Hunter_Bat", 10) })
  for _, n in ipairs({ 4, 6 }) do M.refill(a, M.crowd(n, "Hunter_Bat", 10)); h.wave(a) end
  T.contains(h.members(a)[1], "GYM_ElecPanda", "Zoe: BOSS_BATTLE_NAME_GrassBoss is read")
  local b = raid(w)
  play3(h, b)
  T.truthy(allNinja(h, b), "the Ninja raid stays normal: Saya's tower is not among the five")
  T.contains(h.logText(), "gate for GYM_ElecPanda: yes: online clan members=1 of 1 connected (beaten 1, not beaten 0, unreadable 0)")
  T.contains(h.logText(), "gate for GYM_MoonQueen: no: online clan members=1 of 1 connected (beaten 0, not beaten 1, unreadable 0)")
  local v = w.newIncident({ row = rowOf(w, "Invader_Group_NPC_Grade2_Viking"), members = M.crowd(4, "Viking_Bat", 10) })
  for _, n in ipairs({ 4, 6 }) do M.refill(v, M.crowd(n, "Viking_Bat", 10)); h.wave(v) end
  T.contains(h.logText(), "gate for GYM_SnowTigerBeastman: no: online clan members=1 of 1 connected (beaten 0, not beaten 1, unreadable 0)", "Bjorn's guessed tower is not in the flag: a real no")
  T.notContains(h.members(v)[1], "GYM_", "the Viking raid stays normal")
  local others = {   -- boss id, tower, a group of its faction, its waves
    { "GYM_LilyQueen", "ForestBoss", "Invader_Group_NPC_Grade2_Believer", { 4, 6 } },
    { "GYM_ThunderDragonMan", "ElectricBoss", "Invader_Group_NPC_Grade2_FireCult", { 4, 6 } },
    { "GYM_Horus", "DesertBoss", "Invader_Group_NPC_Police", { 4, 6, 8 } },
    { "GYM_BlackGriffon", "SnowBoss", "Invader_Group_NPC_Grade2_Labman", { 4, 6 } },
  }
  for _, e in ipairs(others) do
    local w2 = gworld({ { towers = { ["BOSS_BATTLE_NAME_" .. e[2]] = true } } })
    local h2 = M.boot({ world = w2, config = cfgSource(ALL7) })
    local c = w2.newIncident({ row = rowOf(w2, e[3]), members = M.crowd(4, "Hunter_Bat", 10) })
    for _, n in ipairs(e[4]) do M.refill(c, M.crowd(n, "Hunter_Bat", 10)); h2.wave(c) end
    T.contains(h2.members(c)[1], e[1], e[2] .. " opens " .. e[1])
  end
end)

T.test("F1 the gate: a key the mod does not know, prefixed, still reads unreadable, never a silent no; a bare key reads like a prefixed one", function()
  local w = gworld({ { towers = { BOSS_BATTLE_NAME_GrassBoss = true, BOSS_BATTLE_NAME_DarkIslandBoss = true } } })
  local h = M.boot({ world = w })
  local inc = ninjaRaid(h, w)
  T.truthy(allNinja(h, inc), "gateUnreadable = no boss: the raid stays normal")
  T.contains(h.logText(), "gate for GYM_MoonQueen: unreadable:")
  T.contains(h.logText(), "1 flag(s) keyed in a way the mod does not recognise")
  -- and a key written without the prefix reads the same as with it
  local w2 = gworld({ { towers = { SakurajimaBoss = true } } })
  local h2 = M.boot({ world = w2 })
  T.contains(h2.members(ninjaRaid(h2, w2))[1], "GYM_MoonQueen", "bare key")
  local w3 = gworld({ { towers = { BOSS_BATTLE_NAME_SakurajimaBoss = true } } })
  local h3 = M.boot({ world = w3 })
  T.contains(h3.members(ninjaRaid(h3, w3))[1], "GYM_MoonQueen", "prefixed key")
end)

-- ================================================================ round 4, F2: a player who is not really connected counts for nothing

local function staleOf(kind, extra)
  local o = { level = 99, pos = { x = 500.0, y = 500.0, z = 0.0 }, stale = kind }
  for k, v in pairs(extra or {}) do o[k] = v end
  return o
end

T.test("F2 the count of connected players: a stale character in the base is not counted, so the summary says 0 not receiving", function()
  for _, kind in ipairs({ "inactive", "orphan" }) do
    local w, base, p = lworld()
    local old = w.addPlayer(staleOf(kind))
    local h = M.boot({ world = w })
    local inc = bossRaid(h, w)
    h.dead(inc, "GYM_MoonQueen"); M.runOnce()
    T.contains(h.logText(), "1 receiving player(s), 0 failed, 0 connected player(s) not receiving", kind)
    T.eq(old.counts.Money, nil, kind .. ": the stale one receives nothing")
    T.truthy(p.counts.Money, "the live one does")
    T.contains(h.logText(), "stale player character(s) ignored (not really connected): 1 character whose state is stale (" .. (kind == "inactive" and "inactive state" or "no controller holds it") .. ")")
    T.notContains(h.logText(), "SecretPlayerName", "no name in the log")
  end
end)

T.test("F2 the reconnect: the old state and character of a player whose game crashed, beside his new ones, count as one player", function()
  local w, base, newOne = lworld()
  local oldChar = w.addPlayer(staleOf("inactive", { level = 62 }))   -- the old character of the same player, still in the world
  local h = M.boot({ world = w })
  local inc = bossRaid(h, w)
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  T.contains(h.logText(), "loot granted: bracket 50 (boss level 52, members of the raided clan in the base (the boss's place could not be read)) | 1 receiving player(s), 0 failed, 0 connected player(s) not receiving")
  T.eq(#h.linesWith("loot receiver"), 1)
  T.eq(oldChar.counts.Money, nil, "the old character gets nothing")
  T.truthy(newOne.counts.Money, "the new one does")
end)

T.test("F2 the gate's online clan member: a stale state of a member who beat the boss is not online", function()
  for _, kind in ipairs({ "inactive", "orphan" }) do
    -- the one live member has not beaten Saya; the stale state has
    local w = gworld({ { towers = {} }, staleOf(kind, { towers = { SakurajimaBoss = true }, noChar = true }) })
    local h = M.boot({ world = w })
    local inc = ninjaRaid(h, w)
    T.truthy(allNinja(h, inc), kind .. ": the stale state's record does not open the gate")
    T.contains(h.logText(), "gate for GYM_MoonQueen: no: online clan members=1 of 1 connected")
    T.contains(h.logText(), "stale player state(s) ignored (not really connected): 1 " .. (kind == "inactive" and "inactive state" or "no controller holds it"))
    -- the same state, live: yes (the control)
    local w2 = gworld({ { towers = {} }, { towers = { SakurajimaBoss = true }, noChar = true } })
    local h2 = M.boot({ world = w2 })
    T.contains(h2.members(ninjaRaid(h2, w2))[1], "GYM_MoonQueen", "control: the same member, connected")
    T.contains(h2.logText(), "gate for GYM_MoonQueen: yes: online clan members=2 of 2 connected")
  end
end)

T.test("F2 the level's players in the base: a stale character is not one of them", function()
  local w, base, p = world()
  w.addPlayer(staleOf("inactive"))
  w.addPlayer(staleOf("orphan", { level = 80 }))
  local h = M.boot({ world = w })
  local inc = raid(w)
  play3(h, inc)
  T.contains(h.logText(), "players in base=1 (levels 43) palbox read=0 (party 0, box 0) workers read=10")
  T.notContains(h.logText(), "levels 43,99")
  T.notContains(h.logText(), "99,43")
  T.contains(h.members(inc)[1], "GYM_MoonQueen/52/no", "the level is the one of the live player alone")
end)

T.test("F2 the loot receivers: a stale character standing in the base gets nothing, even with lootTo = anyone in base", function()
  local w, base, p = lworld()
  local old = w.addPlayer(staleOf("inactive"))
  local h = M.boot({ world = w, config = cfgSource("cfg.lootTo = 'anyone in base'") })
  local inc = bossRaid(h, w)
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  T.truthy(p.counts.Money); T.eq(old.counts.Money, nil)
  T.contains(h.logText(), "1 receiving player(s), 0 failed, 0 connected player(s) not receiving")
end)

T.test("F2 a character of a logged-out player, or held by a logout controller, is not connected", function()
  local w, base, p = lworld()
  local a = w.addPlayer({ level = 70, pos = { x = 300.0, y = 300.0, z = 0.0 } })
  rawget(a.char, "_p").bIsLogoutPlayer = true
  local b = w.addPlayer({ level = 71, pos = { x = 300.0, y = 300.0, z = 0.0 }, logoutController = true })
  local h = M.boot({ world = w })
  local inc = bossRaid(h, w)
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  T.contains(h.logText(), "players in base=1 (levels 43)")
  T.contains(h.logText(), "1 receiving player(s), 0 failed, 0 connected player(s) not receiving")
  T.eq(a.counts.Money, nil); T.eq(b.counts.Money, nil)
  T.contains(h.logText(), "stale player character(s) ignored (not really connected): 1 character held by a logout controller, 1 logged-out character")
end)

T.test("F2 the fallback list of states leaves a stale state out too", function()
  local w, base, p = lworld()
  rawset(rawget(p.char, "_p"), "CachedPlayerState", nil)   -- no character gives a state: the states themselves are listed
  rawset(rawget(p.char, "_p"), "Controller", nil)          -- and none has a live controller to vouch for it and give it
  local old = w.addPlayer(staleOf("inactive", { noState = true }))
  local h = M.boot({ world = w })
  local inc = bossRaid(h, w)
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  T.eq(old.counts.Money, nil, "the stale state is not a receiver")
  T.truthy(p.counts.Money, "the live one is, listed from the states")
  T.contains(h.logText(), "stale player state(s) ignored (not really connected): 1 inactive state")
  T.contains(h.logText(), "1 receiving player(s), 0 failed, 0 connected player(s) not receiving")
end)

T.test("F2 when the game's own player list cannot be read the flag still works, the rest counts as live and the log says so", function()
  -- no PalPlayerController at all
  local w = gworld({ { towers = {}, noController = true }, staleOf("inactive", { towers = { SakurajimaBoss = true }, noChar = true }), { towers = { SakurajimaBoss = true }, noChar = true, noController = true } })
  local h = M.boot({ world = w })
  local inc = ninjaRaid(h, w)
  T.contains(h.members(inc)[1], "GYM_MoonQueen", "the third player is connected as far as anyone can tell: counted")
  T.contains(h.logText(), "gate for GYM_MoonQueen: yes: online clan members=2 of 2 connected")
  T.contains(h.logText(), "stale player state(s) ignored (not really connected): 1 inactive state")
  T.contains(h.logText(), "could not be told live from stale (no PalPlayerController was found): counted as live")
  -- one controller whose PlayerState cannot be read: the list is not used, so an orphan state is counted (never dropped by a half-read list)
  local w2 = gworld({ { towers = {} }, { towers = {}, controllerFail = true } })
  local h2 = M.boot({ world = w2 })
  ninjaRaid(h2, w2)
  T.contains(h2.logText(), "gate for GYM_MoonQueen: no: online clan members=2 of 2 connected")
  T.contains(h2.logText(), "1 of 2 PalPlayerController(s) had no readable PlayerState")
end)

T.test("F2 the stale-state work never runs inside a hook frame (no FindAllOf of players in the wave frame or the death frame)", function()
  local w, base, p = lworld()
  w.addPlayer(staleOf("inactive"))
  local h = M.boot({ world = w })
  local seen = {}
  local real = _G.FindAllOf
  _G.FindAllOf = function(name) if M.inFrame then seen[#seen + 1] = name end; return real(name) end
  local inc = raid(w)
  for i, n in ipairs({ 5, 7, 9 }) do M.refill(inc, M.crowd(n)); h.wave(inc) end
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  _G.FindAllOf = real
  T.eq(#seen, 0, "FindAllOf called inside a frame: " .. table.concat(seen, ","))
end)

-- ---------------------------------------------------------------- round 4 review: the controller vouches, one player once, an old body, an unreadable entry

local function oldBody(level, pos)   -- a character whose state is destroyed and whose controller is gone
  local dead = M.newObject("PalPlayerState", {}); rawset(dead, "_alive", false)
  return M.newObject("PalPlayerCharacter", {
    CharacterParameterComponent = M.newObject("PalCharacterParameterComponent", { GetLevel = function() return level end }),
    CachedPlayerState = dead,
    K2_GetActorLocation = function() return { X = pos.x, Y = pos.y, Z = pos.z } end })
end

T.test("F2 review: a live player whose character carries another (stale) state is still connected: his own live controller vouches for him", function()
  local w, base, ps = gworld({ {}, {} })
  local p = ps[1]
  local ghost = M.newObject("PalPlayerState", { InventoryData = M.newObject("PalPlayerInventoryData", {}) })   -- an inventory that takes nothing
  rawset(rawget(p.char, "_p"), "CachedPlayerState", ghost)   -- the character's own state is not the one his controller holds
  local h = M.boot({ world = w })
  local inc = bossRaid(h, w)
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  T.truthy(p.counts.Money, "the live player with the odd state gets his loot")
  T.truthy(ps[2].counts.Money, "the other one too")
  T.contains(h.logText(), "players in base=2 (levels 43,43)")
  T.contains(h.logText(), "2 receiving player(s), 0 failed, 0 connected player(s) not receiving")
  T.notContains(h.logText(), "stale player character(s)", "nobody is dropped")
  -- the same character with NO live controller is judged by its state alone: the ghost is held by no controller, so stale (control)
  local w2, b2, ps2 = gworld({ {}, {} })
  local ghost2 = M.newObject("PalPlayerState", { InventoryData = rawget(ps2[1].state, "_p").InventoryData })
  rawset(rawget(ps2[1].char, "_p"), "CachedPlayerState", ghost2)
  rawset(rawget(ps2[1].char, "_p"), "Controller", nil)
  local h2 = M.boot({ world = w2 })
  local inc2 = bossRaid(h2, w2)
  h2.dead(inc2, "GYM_MoonQueen"); M.runOnce()
  T.eq(ps2[1].counts.Money, nil, "no controller vouches: the ghost state is stale")
  T.contains(h2.logText(), "stale player character(s) ignored (not really connected): 1 character whose state is stale (no controller holds it)")
end)

T.test("F2 review: two characters carrying one state are one player: one loot pass, one level, in either list order", function()
  for _, reversed in ipairs({ false, true }) do
    local w, base, p = lworld()
    local twin = M.newObject("PalPlayerCharacter", {
      CharacterParameterComponent = M.newObject("PalCharacterParameterComponent", { GetLevel = function() return 62 end }),
      CachedPlayerState = p.state,   -- the old body, re-linked to the new state; no controller of its own
      K2_GetActorLocation = function() return { X = 900.0, Y = 900.0, Z = 0.0 } end })
    w.add("PalPlayerCharacter", twin)
    if reversed then local l = w.byClass["PalPlayerCharacter"]; l[1], l[2] = l[2], l[1] end
    local h = M.boot({ world = w })
    local inc = bossRaid(h, w)
    h.dead(inc, "GYM_MoonQueen"); M.runOnce()
    local tag = reversed and "twin first" or "twin second"
    T.eq(#h.linesWith("loot receiver"), 1, tag .. ": one receiver line")
    local money = 0
    for _, g in ipairs(w.grants) do if g.item == "Money" then money = money + 1 end end
    T.eq(money, 1, tag .. ": one Money grant for one player")
    T.contains(h.logText(), "players in base=1 (levels 43)", tag .. ": his level counts once, the one the live controller holds")
    T.contains(h.logText(), "1 receiving player(s), 0 failed, 0 connected player(s) not receiving", tag)
    T.contains(h.logText(), "1 player character(s) shared a state with another character: counted once", tag)
  end
end)

T.test("F2 review: a character with no readable state and no live controller is an old body and counts for nothing; unjudgeable lists keep it live", function()
  local w, base, p = lworld()
  w.add("PalPlayerCharacter", oldBody(62, { x = 500.0, y = 500.0, z = 0.0 }))   -- in the base
  local h = M.boot({ world = w })
  local inc = bossRaid(h, w)
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  T.contains(h.logText(), "players in base=1 (levels 43)", "the old body is not a player of the base")
  T.contains(h.logText(), "1 receiving player(s), 0 failed, 0 connected player(s) not receiving")
  T.contains(h.logText(), "stale player character(s) ignored (not really connected): 1 character with no readable state and no live controller")
  T.notContains(h.logText(), "could not be told live from stale")
  -- no PalPlayerController at all: the list cannot judge, the old body counts as live and the log says so (the old behaviour)
  local w2 = M.newWorld({ items = ITEMS })
  w2.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } })
  w2.addPlayer({ level = 43, pos = { x = 1000.0, y = 1000.0, z = 0.0 }, noController = true })
  w2.add("PalPlayerCharacter", oldBody(62, { x = 500.0, y = 500.0, z = 0.0 }))
  local h2 = M.boot({ world = w2 })
  local inc2 = bossRaid(h2, w2)
  h2.dead(inc2, "GYM_MoonQueen"); M.runOnce()
  T.contains(h2.logText(), "could not be told live from stale")
  T.notContains(h2.logText(), "character with no readable state")
end)

local function unreadKey(state, text)   -- an entry of the flag whose Key cannot be read
  local items = rawget(rawget(rawget(state, "_p").RecordData, "_p").TowerBossDefeatFlag.Items, "_items")
  for _, it in ipairs(items) do
    if rawget(it, "_p").Key:ToString():find(text, 1, true) then rawget(it, "_p").Key = nil end
  end
end

T.test("A1 review: an entry of the flag whose key cannot be read is never a silent no", function()
  -- Zoe's tower is beaten, Saya's entry cannot be read: it may be hers
  local w, base, ps = gworld({ { towers = { BOSS_BATTLE_NAME_GrassBoss = true, BOSS_BATTLE_NAME_SakurajimaBoss = true } } })
  unreadKey(ps[1].state, "Sakurajima")
  local h = M.boot({ world = w })
  local inc = ninjaRaid(h, w)
  T.truthy(allNinja(h, inc), "gateUnreadable = no boss: the raid stays normal")
  T.contains(h.logText(), "gate for GYM_MoonQueen: unreadable:")
  T.notContains(h.logText(), "gate for GYM_MoonQueen: no:")
  T.contains(h.logText(), "1 flag(s) with an entry whose key or value could not be read")
  -- an unreadable entry beside Saya's own true entry: yes, the wanted key was read
  local w2, b2, ps2 = gworld({ { towers = { BOSS_BATTLE_NAME_GrassBoss = true, BOSS_BATTLE_NAME_SakurajimaBoss = true } } })
  unreadKey(ps2[1].state, "Grass")
  local h2 = M.boot({ world = w2 })
  T.contains(h2.members(ninjaRaid(h2, w2))[1], "GYM_MoonQueen", "Saya's entry read true: yes")
  T.contains(h2.logText(), "gate for GYM_MoonQueen: yes:")
  -- no unreadable entry and Saya not beaten: a real no (control)
  local w3, b3, ps3 = gworld({ { towers = { BOSS_BATTLE_NAME_GrassBoss = true } } })
  local h3 = M.boot({ world = w3 })
  T.truthy(allNinja(h3, ninjaRaid(h3, w3)))
  T.contains(h3.logText(), "gate for GYM_MoonQueen: no:")
  T.notContains(h3.logText(), "could not be read")
end)

-- ================================================================ round 4, F3: the announcement

local announceWorld = world

local function calls(names)   -- count the game lookups the mod makes, by name
  local seen = {}
  local realFind, realAll = _G.StaticFindObject, _G.FindAllOf
  _G.StaticFindObject = function(path) seen[#seen + 1] = path; return realFind(path) end
  _G.FindAllOf = function(name) seen[#seen + 1] = name; return realAll(name) end
  return seen, function() _G.StaticFindObject, _G.FindAllOf = realFind, realAll end
end

T.test("F3 the announce switch off: a whole boss raid and its death make no call at all, no lookup of the function or its context", function()
  local w = announceWorld()
  local h = M.boot({ world = w, config = cfgSource("cfg.announce = false") })
  T.eq(#w.announces, 0)
  local seen, restore = calls()
  local inc = raid(w)
  play3(h, inc)
  M.runOnce()
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  M.runOnce(60000)
  restore()
  T.truthy(#seen > 0, "the lookups of the rest of the mod were seen")
  T.contains(h.members(inc)[1], "GYM_MoonQueen", "the boss raid itself ran")
  T.eq(#w.announces, 0, "SendSystemAnnounce was never called")
  for _, name in ipairs(seen) do
    T.falsy(name:find("PalGameStateInGame", 1, true), "looked up " .. name)
  end
  T.eq(#h.linesWith("announcement"), 0, "not one announcement line")
  T.contains(h.logText(), "announce=false", "the config line says it is off")
end)

T.test("F3 the announce switch on (the default): one text at the boss wave, from a queued timer, never inside the hook frame, only for a boss raid", function()
  local w = announceWorld()
  local h = M.boot({ world = w })                             -- the shipped config: the message is on
  T.contains(h.logText(), "announce=true")
  local inc = raid(w)
  M.refill(inc, M.crowd(5)); h.wave(inc)
  M.refill(inc, M.crowd(7)); h.wave(inc)
  T.eq(#w.announces, 0, "no announcement at wave 1 and wave 2")
  M.refill(inc, M.crowd(9))
  h.fire(M.WAVE_PATH, inc)   -- the boss wave's frame: the hook callback has returned, the queued timer has not run yet
  T.contains(h.members(inc)[1], "GYM_MoonQueen")
  T.eq(#w.announces, 0, "nothing was sent inside the frame")
  M.runOnce(0)
  T.eq(#w.announces, 1, "one message once the timer ran")
  T.eq(w.announces[1].text, "Tower Boss Raid: Saya leads the Ninja raid")
  T.eq(w.announces[1].ctx, "PalGameStateInGame", "the game state is the world context")
  T.eq(w.announces[1].inFrame, false, "called from the timer, not from a hook")
  T.contains(h.logText(), "announcement sent: Tower Boss Raid: Saya leads the Ninja raid")
  -- a fourth fire and the death send nothing more
  M.refill(inc, M.crowd(9)); h.wave(inc)
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  T.eq(#w.announces, 1, "once per boss raid")
  T.notContains(h.logText(), "SecretPlayerName")
  for _, ms in ipairs(M.delays) do T.eq(math.type(ms), "integer") end
end)

T.test("F3 the announcement carries the boss's name from the config's table and the raid's faction", function()
  local w = announceWorld()
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\ncfg.announce = true\ncfg.bossNames.GYM_ElecPanda = 'Zoe the Bold'") })
  local inc = announced(h, w, rowOf(w, "Invader_Group_NPC_Grade1_Hunter"), M.crowd(6, "Hunter_Bat", 10))
  h.wave(inc)
  T.eq(#w.announces, 1)
  T.eq(w.announces[1].text, "Tower Boss Raid: Zoe the Bold leads the Hunter raid")
  -- a boss with no name line is named by its id
  local w2 = announceWorld()
  local h2 = M.boot({ world = w2, config = cfgSource("cfg.announce = true\ncfg.bossNames = {}") })
  play3(h2, raid(w2))
  T.eq(w2.announces[1].text, "Tower Boss Raid: GYM_MoonQueen leads the Ninja raid")
end)

T.test("F3 no boss, no announcement: a raid that is not eligible, a monster raid, a boss that was not written", function()
  local w = gworld({ { towers = {} } })    -- the gate says no
  local h = M.boot({ world = w, config = cfgSource("cfg.announce = true") })
  ninjaRaid(h, w)
  T.eq(#w.announces, 0, "gate no")
  local w2 = announceWorld()
  local h2 = M.boot({ world = w2, config = cfgSource("cfg.announce = true") })
  local inc = w2.newIncident({ row = rowOf(w2, "Invader_Group_Monster_Grade3_Sakurajima"), members = M.crowd(5) })
  play3(h2, inc)
  T.eq(#w2.announces, 0, "monster raid")
  local w3 = announceWorld()
  local h3 = M.boot({ world = w3, config = cfgSource("cfg.announce = true\ncfg.minBossLevel = { GYM_MoonQueen = 90 }") })
  play3(h3, raid(w3))
  T.eq(#w3.announces, 0, "level below the boss's minimum")
end)

T.test("F3 a failing call is logged and the raid, the loot and the other timers go on", function()
  local w2 = M.newWorld({ items = ITEMS, announceFail = true })
  local h = M.boot({ world = w2, config = cfgSource("cfg.announce = true") })
  local base = w2.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } })
  local p = w2.addPlayer({ level = 43, pos = { x = 1000.0, y = 1000.0, z = 0.0 } })
  local inc = raid(w2)
  play3(h, inc)
  M.runOnce()
  T.contains(h.members(inc)[1], "GYM_MoonQueen")
  T.contains(h.logText(), "announcement FAILED (Tower Boss Raid: Saya leads the Ninja raid): ")
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  T.truthy(p.counts.Money, "the loot still came")
end)

T.test("F3 the context object: the game state, else the invader manager, and a clear line when the function or a context is missing", function()
  local w = M.newWorld({ items = ITEMS, noGameState = true })
  w.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } })
  w.addPlayer({ level = 43, pos = { x = 1000.0, y = 1000.0, z = 0.0 } })
  local h = M.boot({ world = w, config = cfgSource("cfg.announce = true") })
  play3(h, raid(w))
  T.eq(#w.announces, 1); T.eq(w.announces[1].ctx, "BP_PalInvaderManager_C", "no game state: the manager is the context")
  local w2 = M.newWorld({ items = ITEMS, noUtility = true })
  w2.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } })
  w2.addPlayer({ level = 43, pos = { x = 1000.0, y = 1000.0, z = 0.0 } })
  local h2 = M.boot({ world = w2, config = cfgSource("cfg.announce = true") })
  local inc = raid(w2); play3(h2, inc)
  T.contains(h2.members(inc)[1], "GYM_MoonQueen", "the raid is not hurt")
  T.contains(h2.logText(), "announcement FAILED (Tower Boss Raid: Saya leads the Ninja raid): Default__PalUtility is not found")
end)

T.test("F3 the developer verb announce <text>: queued, works whatever config.announce says, logs the size and not the words", function()
  local w, base = world()
  local obs = M.newObject("PalInvaderBaseCampObserver", { TargetBaseCampID = { A = base.gid.A, B = base.gid.B, C = base.gid.C, D = base.gid.D }, bIsInvading = false })
  rawget(w.manager, "_p").Observers = M.tmap({ { base.gid, obs } })
  local h = M.boot({ world = w, config = cfgSource("cfg.dev = true\ncfg.announce = false") })
  T.contains(h.logText(), "announce=false")
  local ok, text = h.send("announce Hello brave world 123")
  T.truthy(ok, text); T.contains(text, "queued")
  T.eq(#w.announces, 0, "queued, not run inside the poll")
  M.runOnce(0)
  T.eq(#w.announces, 1); T.eq(w.announces[1].text, "Hello brave world 123"); T.eq(w.announces[1].inFrame, false)
  T.contains(h.logText(), "announcement sent: a developer text of 21 character(s)")
  T.notContains(h.logText(), "Hello brave")
  ok, text = h.send("announce"); T.eq(ok, false); T.contains(text, "usage: announce <text>")
  ok, text = h.send("announce caf\195\169"); T.eq(ok, false)
  ok, text = h.send("frobnicate"); T.contains(text, "announce)")
  T.eq(#w.announces, 1)
end)


-- ================================================================ RB random boss (config.bossChoice = "random", the shipped way)
-- Every other test above runs in faction mode (the harness default). These ask for the random mode, with the chance at 1.

local RANDOM = "cfg.bossChoice = 'random'"
local SEVEN = { "GYM_BlackGriffon", "GYM_ElecPanda", "GYM_Horus", "GYM_LilyQueen", "GYM_MoonQueen", "GYM_SnowTigerBeastman", "GYM_ThunderDragonMan" }

-- The oracle for a turned wave, read from the fixture and not from the mod: the members of a group's wave spread by Number, laid
-- over the slots by cycling. levels[i] is what the game set for slot i. Returns { "id/level/otomo" }.
local function fixtureKinds(group, wave)
  for _, r in ipairs(M.invaderRows) do if r[2] == group and r[3] == wave then return r[4] end end
  error("no row for " .. group .. " wave " .. wave)
end
local function turned(group, wave, levels)
  local flat = {}
  for _, k in ipairs(fixtureKinds(group, wave)) do for _ = 1, k[3] do flat[#flat + 1] = { k[1], k[2] } end end
  local out = {}
  for i, lv in ipairs(levels) do local f = flat[(i - 1) % #flat + 1]; out[i] = f[1] .. "/" .. lv .. "/" .. f[2] end
  return out
end
local function levelsOf(n, level) local l = {}; for i = 1, n do l[i] = level end; return l end
local function levelsOfId(n, text) local l = {}; for i = 1, n do l[i] = text end; return l end

-- Play a raid announced at its start through its waves, one member count per wave; returns what each wave's list read right after
-- its seam, and the incident.
local function playAnnounced(h, w, row, counts, id, level, o)
  local inc = announced(h, w, row, M.crowd(counts[1], id, level), o)
  local seen = {}
  for i, n in ipairs(counts) do
    if i > 1 then M.refill(inc, M.crowd(n, id, level)) end
    h.wave(inc)
    seen[i] = h.members(inc)
  end
  return inc, seen
end

T.test("RB random: only an eligible boss is drawn, by X.rng, uniformly among them", function()
  -- the gate: only Zoe's and Lily's towers are beaten, so only they qualify, whatever the raid's own faction
  local picks = {}
  for _, draw in ipairs({ 0.0, 0.49, 0.5, 0.999 }) do
    local w = gworld({ { towers = { GrassBoss = true, ForestBoss = true } } })
    local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. RANDOM) })
    local rolls = M.script({ draw })
    local inc = playAnnounced(h, w, NINJA, { 5, 7, 9 }, "Male_Ninja01", 39)
    T.eq(rolls.calls, 1, "chance 1 draws nothing; one draw picks the boss")
    local boss = h.members(inc)[1]:match("^([%w_]+)/")
    picks[#picks + 1] = boss
    T.contains(h.logText(), "boss chosen at random: " .. boss .. " (" .. (boss == "GYM_ElecPanda" and "Hunter" or "Believer") .. ") among 2: GYM_ElecPanda, GYM_LilyQueen")
    T.eq(#h.linesWith("boss chosen at random"), 1, "one choice per raid")
  end
  T.eq(table.concat(picks, " "), "GYM_ElecPanda GYM_ElecPanda GYM_LilyQueen GYM_LilyQueen", "a draw below one half is the first, from one half the second")
  -- the minimum levels cut the list too: the boss level here is 52, so only the three bosses with a minimum of 50 or less qualify
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. RANDOM .. "\ncfg.minBossLevel = { GYM_ElecPanda = 53, GYM_LilyQueen = 99, GYM_ThunderDragonMan = 99, GYM_Horus = 60 }") })
  M.script({ 0.999 })
  local inc = playAnnounced(h, w, NINJA, { 5, 7, 9 }, "Male_Ninja01", 39)
  T.contains(h.logText(), "among 3: GYM_BlackGriffon, GYM_MoonQueen, GYM_SnowTigerBeastman")
  T.eq(h.members(inc)[1], "GYM_SnowTigerBeastman/52/no", "the last of the three")
  -- a boss that is switched off (no line in the config's table) or dropped at load (no row in the monster table) is never in the list
  local w4 = M.newWorld({ items = ITEMS, bosses = { "GYM_ElecPanda", "GYM_Horus", "GYM_MoonQueen" } })
  w4.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } })
  w4.addPlayer({ level = 43, pos = { x = 1000.0, y = 1000.0, z = 0.0 } })
  local h4 = M.boot({ world = w4, config = cfgSource(RANDOM .. "\ncfg.bosses = { Hunter = 'GYM_ElecPanda', Police = 'GYM_Horus', Believer = 'GYM_LilyQueen', Ninja = 'GYM_MoonQueen', Viking = 'GYM_SnowTigerBeastman' }\ncfg.bosses.Ninja = nil") })
  M.script({ 0.999 })
  local inc4 = playAnnounced(h4, w4, NINJA, { 5, 7, 9 }, "Male_Ninja01", 39)
  T.contains(h4.logText(), "boss chosen at random: GYM_Horus (Police) among 2: GYM_ElecPanda, GYM_Horus")
  T.eq(h4.members(inc4)[1], "GYM_Horus/52/no", "Saya is switched off, Lily and Bjorn are not in the table of the game")
  -- a draw outside the list never happens: every draw gives one of the eligible ids
  for i = 0, 20 do
    local w2 = world()
    local h2 = M.boot({ world = w2, config = cfgSource(ALL7 .. "\n" .. RANDOM .. "\ncfg.minBossLevel = { GYM_ElecPanda = 99, GYM_LilyQueen = 99 }") })
    M.script({ i / 20 })
    local inc2 = playAnnounced(h2, w2, NINJA, { 5, 7, 9 }, "Male_Ninja01", 39)
    local boss = h2.members(inc2)[1]:match("^([%w_]+)/")
    T.truthy(boss ~= "GYM_ElecPanda" and boss ~= "GYM_LilyQueen" and boss:find("^GYM_"), "draw " .. i / 20 .. " gave " .. tostring(boss))
  end
end)

T.test("RB random: no boss qualifies: the raid is not eligible, counted, no roll, one line that says why for each boss", function()
  local w = gworld({ { towers = {} } })   -- no tower beaten
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. RANDOM) })
  local rolls = M.script({ 0.0 })
  local inc = playAnnounced(h, w, NINJA, { 5, 7, 9 }, "Male_Ninja01", 39)
  T.truthy(allNinja(h, inc), "no boss, no turned member")
  T.eq(#M.writes, 0)
  T.eq(rolls.calls, 0, "no roll, no draw")
  T.eq(#h.linesWith("raid not eligible"), 1, "one line, however many waves")
  T.contains(h.logText(), "raid not eligible: no boss qualifies (GYM_BlackGriffon: tower not beaten; GYM_ElecPanda: tower not beaten; GYM_Horus: tower not beaten; GYM_LilyQueen: tower not beaten; GYM_MoonQueen: tower not beaten; GYM_SnowTigerBeastman: tower not beaten; GYM_ThunderDragonMan: tower not beaten): no roll")
  T.eq(#h.linesWith("raid counted (not eligible)"), 1, "counted once")
  T.eq(#h.linesWith("boss chance"), 0); T.eq(#h.linesWith("boss chosen"), 0); T.eq(#h.linesWith("raid turned"), 0)
  -- the level says no to every boss
  local w2 = world()
  local h2 = M.boot({ world = w2, config = cfgSource(ALL7 .. "\n" .. RANDOM .. "\ncfg.minBossLevel = { GYM_ElecPanda = 60, GYM_LilyQueen = 60, GYM_ThunderDragonMan = 60, GYM_Horus = 60, GYM_BlackGriffon = 60, GYM_MoonQueen = 60, GYM_SnowTigerBeastman = 60 }") })
  local inc2 = playAnnounced(h2, w2, NINJA, { 5, 7, 9 }, "Male_Ninja01", 39)
  T.truthy(allNinja(h2, inc2))
  T.contains(h2.logText(), "raid not eligible: no boss qualifies (GYM_BlackGriffon: level 52 < 60;")
  -- one boss qualifies, the others do not: the raid is eligible and the line is gone
  local w3 = gworld({ { towers = { SnowBoss = true } } })
  local h3 = M.boot({ world = w3, config = cfgSource(ALL7 .. "\n" .. RANDOM) })
  M.script({ 0.0 })
  local inc3 = playAnnounced(h3, w3, NINJA, { 5, 7, 9 }, "Male_Ninja01", 39)
  T.eq(h3.members(inc3)[1], "GYM_BlackGriffon/52/no", "Victor alone qualifies")
  T.contains(h3.logText(), "boss chosen at random: GYM_BlackGriffon (Labman) among 1: GYM_BlackGriffon")
  T.eq(#h3.linesWith("raid not eligible"), 0)
end)

T.test("RB random: no answer yet waits, and a raid with none by its last wave is counted with no boss", function()
  local w = M.newWorld()
  w.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = {} })   -- no level can be worked out
  local h = M.boot({ world = w, config = cfgSource(NOGATE .. "\n" .. RANDOM) })
  local inc = raid(w)
  play3(h, inc)
  T.eq(bossWrites(), 0)
  T.contains(h.logText(), "eligibility not known yet: the boss level is not prepared yet")
  T.contains(h.logText(), "no boss: the raid reached its last wave")
  T.eq(#h.linesWith("raid counted (no answer by its last wave)"), 1)
  T.eq(#h.linesWith("boss chance:"), 0, "no level, no eligibility, no roll")
  T.eq(#h.linesWith("raid turned"), 0)
end)

T.test("RB random: a Sorajima raid and a Police raid roll like any other and get a boss", function()
  -- Sorajima: a faction with no boss of its own. The first eligible boss by id is Victor (Labman).
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. RANDOM) })
  M.script({ 0.0 })
  local inc = playAnnounced(h, w, rowOf(w, "Invader_Group_NPC_Grade3_Sorajima"), { 5, 7, 9 }, "Female_Kunoichi01", 60)
  T.eq(h.members(inc)[1], "GYM_BlackGriffon/52/no", "a Sorajima raid brings a tower boss")
  T.contains(h.logText(), "wave 3/3 of Invader_Group_NPC_Grade3_Sorajima (Sorajima), LAST WAVE")
  T.contains(h.logText(), "boss chosen at random: GYM_BlackGriffon (Labman) among 7: " .. table.concat(SEVEN, ", "))
  T.contains(h.logText(), "raid turned to Labman: wave 1, 5 members from Invader_Group_NPC_Grade3_Labman wave 1")
  T.eq(#h.linesWith("no boss for faction"), 0)
  -- Police: the raid group has no grade; member 1's level (45) picks the grade of the target whose LevelMin_A is nearest: grade 4 (42)
  local w2 = world()
  local h2 = M.boot({ world = w2, config = cfgSource(ALL7 .. "\n" .. RANDOM) })
  M.script({ 0.0 })
  local inc2, seen = playAnnounced(h2, w2, rowOf(w2, "Invader_Group_NPC_Police"), { 8, 9, 10 }, "Police_Invader_Rifle", 45)
  T.eq(h2.members(inc2)[1], "GYM_BlackGriffon/52/no", "a Police raid brings a tower boss")
  T.contains(h2.logText(), "wave 3/3 of Invader_Group_NPC_Police (Police), LAST WAVE")
  T.contains(h2.logText(), "raid turned to Labman: wave 1, 8 members from Invader_Group_NPC_Grade4_Labman wave 1")
  T.contains(h2.logText(), "raid turned to Labman: wave 3, 10 members from Invader_Group_NPC_Grade4_Labman wave 3")
  T.eq(table.concat(seen[1], " "), table.concat(turned("Invader_Group_NPC_Grade4_Labman", 1, levelsOf(8, 45)), " "))
  -- and in the Police's own case the boss's goons are not Police: the boss of the Police raid with its own faction keeps them
  local w3 = world()
  local h3 = M.boot({ world = w3, config = cfgSource(ALL7 .. "\n" .. RANDOM .. "\ncfg.minBossLevel = { GYM_BlackGriffon = 99, GYM_ElecPanda = 99, GYM_LilyQueen = 99, GYM_MoonQueen = 99, GYM_SnowTigerBeastman = 99, GYM_ThunderDragonMan = 99 }") })
  M.script({ 0.0 })
  local inc3, seen3 = playAnnounced(h3, w3, rowOf(w3, "Invader_Group_NPC_Police"), { 8, 9, 10 }, "Police_Invader_Rifle", 80)
  T.eq(h3.members(inc3)[1], "GYM_Horus/52/no", "Marcus alone qualifies: his own clan, nothing to turn")
  T.eq(seen3[1][1], "Police_Invader_Rifle/80/no")
  T.eq(#h3.linesWith("raid turned"), 0)
end)

T.test("RB random: the whole raid is rewritten wave by wave from the boss clan's group, same grade and wave, levels and count kept, cycling", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. RANDOM) })
  M.script({ 0.0 })   -- Victor, the Labman
  -- wave 1: 3 slots over 5 kinds (cut), wave 2: 12 slots over 7 (cycled), wave 3: 9 slots over 9, and the boss in slot 1
  local inc, seen = playAnnounced(h, w, NINJA, { 3, 12, 9 }, "Male_Ninja01", 39)
  local G3 = "Invader_Group_NPC_Grade3_Labman"
  T.eq(table.concat(seen[1], " "), table.concat(turned(G3, 1, levelsOf(3, 39)), " "), "wave 1, cut to the incident's 3 slots")
  T.eq(#seen[1], 3)
  T.eq(table.concat(seen[2], " "), table.concat(turned(G3, 2, levelsOf(12, 39)), " "), "wave 2, cycled over the incident's 12 slots")
  T.eq(#seen[2], 12)
  local last = turned(G3, 3, levelsOf(9, 39))
  last[1] = "GYM_BlackGriffon/52/no"
  T.eq(table.concat(seen[3], " "), table.concat(last, " "), "wave 3: the boss in slot 1, Victor's clan in the others")
  T.eq(seen[1][1], "Male_Scientist01_LaserRifle/39/no", "a literal: the first Labman of rank 3, at the level the game set")
  M.refill(inc, M.crowd(9)); h.wave(inc)
  T.eq(table.concat(h.members(inc), " "), table.concat(levelsOfId(9, "Male_Ninja01/39/no"), " "), "a fourth fire leaves the list the game made alone")
  T.eq(h.arrayGrew(inc), 0, "the array never grows")
  T.eq(#h.linesWith("raid turned to Labman"), 3, "one line per rewritten wave")
  T.contains(h.logText(), "raid turned to Labman: wave 1, 3 members from " .. G3 .. " wave 1")
  T.contains(h.logText(), "raid turned to Labman: wave 2, 12 members from " .. G3 .. " wave 2")
  T.contains(h.logText(), "raid turned to Labman: wave 3, 9 members from " .. G3 .. " wave 3")
  -- the boss wave's goons are raised to boss - 15 but never lowered: a goon at 20 comes up to 37
  local w2 = world()
  local h2 = M.boot({ world = w2, config = cfgSource(ALL7 .. "\n" .. RANDOM) })
  M.script({ 0.0 })
  local _, s2 = playAnnounced(h2, w2, NINJA, { 5, 7, 9 }, "Male_Ninja01", 20)
  T.eq(s2[1][1], "Male_Scientist01_LaserRifle/20/no", "an earlier wave keeps the game's level")
  T.eq(s2[3][2], turned("Invader_Group_NPC_Grade3_Labman", 3, levelsOf(9, 37))[2], "the last wave's goons are raised, as before")
  -- otomo come from the target's row: a Police target brings its Pals
  local w3 = world()
  local h3 = M.boot({ world = w3, config = cfgSource(ALL7 .. "\n" .. RANDOM .. "\ncfg.minBossLevel = { GYM_BlackGriffon = 99, GYM_ElecPanda = 99, GYM_LilyQueen = 99, GYM_MoonQueen = 99, GYM_SnowTigerBeastman = 99, GYM_ThunderDragonMan = 99 }") })
  M.script({ 0.0 })
  local _, s3 = playAnnounced(h3, w3, NINJA, { 8, 9, 10 }, "Male_Ninja01", 39)
  T.eq(s3[1][1], "Police_Invader_Rifle/39/GuardianDog", "Marcus's clan: the Police and their Pals")
  T.eq(table.concat(s3[2], " "), table.concat(turned("Invader_Group_NPC_Police", 2, levelsOf(9, 39)), " "))
end)

T.test("RB title: the turned raid takes the boss clan's wave-1 row at wave 1, and stays one raid to its end", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. RANDOM) })
  M.script({ 0.0 })   -- Victor, the Labman
  local inc, seen = playAnnounced(h, w, NINJA, { 3, 12, 9 }, "Male_Ninja01", 39)
  local G3 = "Invader_Group_NPC_Grade3_Labman"
  T.eq(M.str(inc.ChosenInvaderDataRowName), "112", "the Labman's wave-1 row: the banner names the boss's clan")
  T.contains(h.logText(), "raid title turned to " .. G3 .. " (row 112, was 139)")
  T.eq(#h.linesWith("raid title"), 1, "written once, at wave 1")
  T.eq(#h.linesWith("older record under this raid's key was dropped"), 0, "our own row is read back as the drawn one: no new raid")
  T.eq(#h.linesWith("raid turned to Labman"), 3, "waves 2 and 3 still turn")
  T.eq(seen[3][1], "GYM_BlackGriffon/52/no", "the boss comes in the last wave")
  T.eq(#h.linesWith("wave 3/3 of Invader_Group_NPC_Grade3_Ninja"), 1, "the record keeps the group the game drew")
end)

T.test("RB title: an empty handle list after our title write is still the same raid (seen live 2026-12-06)", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. RANDOM) })
  M.script({ 0.0 })   -- Victor, the Labman
  local inc = announced(h, w, NINJA, M.crowd(3, "Male_Ninja01", 39))
  h.wave(inc)
  T.eq(M.str(inc.ChosenInvaderDataRowName), "112", "the title is written at wave 1")
  local seen = {}
  for i, n in ipairs({ 12, 9 }) do
    M.refill(inc, M.crowd(n, "Male_Ninja01", 39), { handles = 0 })   -- the game's list is empty, as live after the write
    h.wave(inc)
    seen[i + 1] = h.members(inc)
  end
  T.eq(#h.linesWith("older record under this raid's key was dropped"), 0, "no new raid")
  T.eq(#h.linesWith("its row is our title row: the same raid goes on"), 2, "said at waves 2 and 3")
  T.eq(#h.linesWith("boss chosen at random"), 1, "one draw per raid")
  T.eq(#h.linesWith("raid turned to Labman"), 3, "waves 2 and 3 still turn")
  T.eq(#h.linesWith("wave 3/3 of Invader_Group_NPC_Grade3_Ninja"), 1, "wave 3 is counted as wave 3")
  T.eq(seen[3][1], "GYM_BlackGriffon/52/no", "the boss comes in the last wave")
end)

T.test("RB title: kept when the boss clan's group has another number of waves, or the boss's clan comes after wave 1", function()
  local function labWorld(o)
    local w = M.newWorld({ items = ITEMS, rowWaves = o and o.rowWaves })
    w.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } })
    w.addPlayer({ level = 43, pos = { x = 1000.0, y = 1000.0, z = 0.0 } })
    return w
  end
  -- the Labman's third row says wave 6: their group has 6 waves, the ninja raid 3
  local w = labWorld({ rowWaves = { ["114"] = 6 } })
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. RANDOM) })
  M.script({ 0.0 })
  local inc = playAnnounced(h, w, NINJA, { 3, 7, 9 }, "Male_Ninja01", 39)
  T.eq(M.str(inc.ChosenInvaderDataRowName), "139", "the game's row stays")
  T.contains(h.logText(), "raid title kept as Invader_Group_NPC_Grade3_Ninja: Invader_Group_NPC_Grade3_Ninja has 3 waves and Invader_Group_NPC_Grade3_Labman has 6")
  T.eq(#h.linesWith("raid turned to Labman"), 3, "the members turn all the same")
  -- wave 1 had no member to turn: the clan takes the raid at wave 2, after the banner was sent
  local w2 = labWorld()
  local h2 = M.boot({ world = w2, config = cfgSource(ALL7 .. "\n" .. RANDOM) })
  M.script({ 0.0 })
  local inc2 = playAnnounced(h2, w2, NINJA, { 0, 7, 9 }, "Male_Ninja01", 39)
  T.eq(M.str(inc2.ChosenInvaderDataRowName), "139")
  T.contains(h2.logText(), "raid title kept as Invader_Group_NPC_Grade3_Ninja: the banner was sent at wave 1, the boss came at wave 2")
  T.eq(#h2.linesWith("raid title"), 1, "said once")
end)

T.test("RB random: a raid whose boss is of its own faction is not rewritten", function()
  local w2 = world()
  local h2 = M.boot({ world = w2, config = cfgSource(ALL7 .. "\n" .. RANDOM .. "\ncfg.minBossLevel = { GYM_ElecPanda = 99, GYM_LilyQueen = 99, GYM_ThunderDragonMan = 99, GYM_Horus = 99 }") })
  M.script({ 0.5 })   -- Victor, Saya, Bjorn: the draw 0.5 is the second, Saya, the Ninja boss
  local inc, seen = playAnnounced(h2, w2, NINJA, { 5, 7, 9 }, "Male_Ninja01", 39)
  T.contains(h2.logText(), "boss chosen at random: GYM_MoonQueen (Ninja) among 3")
  T.eq(h2.members(inc)[1], "GYM_MoonQueen/52/no")
  for wv = 1, 2 do T.truthy((function() for _, m in ipairs(seen[wv]) do if m ~= "Male_Ninja01/39/no" then return false end end return true end)(), "wave " .. wv .. " is the game's own") end
  T.eq(seen[3][2], "Male_Ninja01/39/no")
  T.eq(#h2.linesWith("raid turned"), 0, "same faction: no rewrite, no line")
  T.eq(#h2.linesWith("raid NOT turned"), 0)
end)

T.test("RB random: no member rows for the boss clan: one line, the members stay, the boss still comes", function()
  local w = M.newWorld({ items = ITEMS, noKinds = { Invader_Group_NPC_Grade3_Labman = true } })
  w.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } })
  w.addPlayer({ level = 43, pos = { x = 1000.0, y = 1000.0, z = 0.0 } })
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. RANDOM) })
  M.script({ 0.0 })   -- Victor
  local inc, seen = playAnnounced(h, w, NINJA, { 5, 7, 9 }, "Male_Ninja01", 39)
  T.eq(seen[1][2], "Male_Ninja01/39/no"); T.eq(seen[2][5], "Male_Ninja01/39/no")
  T.eq(h.members(inc)[1], "GYM_BlackGriffon/52/no", "the boss comes all the same")
  T.eq(h.members(inc)[2], "Male_Ninja01/39/no")
  T.eq(#h.linesWith("raid NOT turned to Labman"), 1, "said once for the raid")
  T.contains(h.logText(), "raid NOT turned to Labman: Invader_Group_NPC_Grade3_Labman has no member rows (the members stay, the boss still comes)")
  T.eq(#h.linesWith("raid turned to"), 0)
  T.contains(h.logText(), "goons: 0 of 8 raised to 37"); T.contains(h.logText(), "boss placed")
  -- the whole member table unreadable (no row lists a member): the same, for a raid of any grade
  local w2 = M.newWorld({ items = ITEMS, noKinds = setmetatable({}, { __index = function() return true end }) })
  w2.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } })
  w2.addPlayer({ level = 43, pos = { x = 1000.0, y = 1000.0, z = 0.0 } })
  local h2 = M.boot({ world = w2, config = cfgSource(ALL7 .. "\n" .. RANDOM) })
  M.script({ 0.0 })
  local inc2 = playAnnounced(h2, w2, rowOf(w2, "Invader_Group_NPC_Police"), { 8, 9, 10 }, "Police_Invader_Rifle", 45)
  T.eq(h2.members(inc2)[1], "GYM_BlackGriffon/52/no")
  T.eq(h2.members(inc2)[2], "Police_Invader_Rifle/45/no")
  T.contains(h2.logText(), "raid NOT turned to Labman: no grade of Labman has member rows")
end)

T.test("RB random: the raid turns from the wave where the boss is chosen: a raid not announced at its start is chosen after wave 1", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. RANDOM) })
  M.script({ 0.0 })
  local inc = raid(w)   -- no OnInitialized: the level and the gate come from the task queued by wave 1, the choice after it
  M.refill(inc, M.crowd(5)); h.wave(inc)
  T.eq(h.members(inc)[2], "Male_Ninja01/39/no", "wave 1: the decision came after the seam")
  M.refill(inc, M.crowd(7)); h.wave(inc)
  T.eq(table.concat(h.members(inc), " "), table.concat(turned("Invader_Group_NPC_Grade3_Labman", 2, levelsOf(7, 39)), " "), "wave 2: turned")
  M.refill(inc, M.crowd(9)); h.wave(inc)
  T.eq(h.members(inc)[1], "GYM_BlackGriffon/52/no")
  T.eq(#h.linesWith("raid turned to Labman"), 2)
  -- the fallback asked the gate for every boss at wave 1, not for one
  T.eq(#h.linesWith("gate for GYM_"), 7)
end)

T.test("RB random: the announcement names the boss's faction, not the raid's", function()
  local w = announceWorld()
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. RANDOM .. "\ncfg.announce = true") })
  M.script({ 0.0 })   -- Victor leads a ninja raid
  playAnnounced(h, w, NINJA, { 5, 7, 9 }, "Male_Ninja01", 39)
  T.eq(#w.announces, 1)
  T.eq(w.announces[1].text, "Tower Boss Raid: Victor leads the Labman raid")
  -- faction mode names the raid's faction, as before
  local w2 = announceWorld()
  local h2 = M.boot({ world = w2, config = cfgSource(ALL7 .. "\ncfg.announce = true") })
  play3(h2, raid(w2))
  T.eq(w2.announces[1].text, "Tower Boss Raid: Saya leads the Ninja raid")
end)

T.test("RB random: the chance still decides: a miss turns nothing and a raid that rolls once rolls once", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. RANDOM .. "\ncfg.chanceStart = 0.05\ncfg.chanceStep = 0.05") })
  local rolls = M.script({ 0.9 })
  local inc = playAnnounced(h, w, NINJA, { 5, 7, 9 }, "Male_Ninja01", 39)
  T.truthy(allNinja(h, inc), "a miss: the raid is the game's")
  T.eq(rolls.calls, 1, "one draw for the raid, none for a choice")
  T.eq(#h.linesWith("boss chance: step 0, 5%: no boss this time"), 1)
  T.eq(#h.linesWith("boss chosen"), 0); T.eq(#h.linesWith("raid turned"), 0)
  -- a hit draws the chance, then the boss
  local w2 = world()
  local h2 = M.boot({ world = w2, config = cfgSource(ALL7 .. "\n" .. RANDOM .. "\ncfg.chanceStart = 0.05\ncfg.chanceStep = 0.05") })
  local rolls2 = M.script({ 0.01, 0.999 })
  local inc2 = playAnnounced(h2, w2, NINJA, { 5, 7, 9 }, "Male_Ninja01", 39)
  T.eq(rolls2.calls, 2, "the chance, then the pick")
  T.eq(h2.members(inc2)[1], "GYM_ThunderDragonMan/52/no", "0.999 is the last of the seven")
  T.contains(h2.logText(), "boss chosen at random: GYM_ThunderDragonMan (FireCult) among 7")
end)

T.test("RB config: bossChoice is checked, logged on the config line, and faction mode stays what it was", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource("cfg.bossChoice = 'regional'") })
  T.contains(h.logText(), 'config bossChoice must be "faction" or "random", using "faction"')
  T.contains(h.logText(), "gateUnreadable=no boss bossChoice=faction lootTo=")
  local hr = M.boot({ world = world(), config = cfgSource("cfg.bossChoice = 'random'") })
  T.contains(hr.logText(), "gateUnreadable=no boss bossChoice=random lootTo=")
  T.contains(hr.logText(), "raid members read: ")
  local h2 = M.boot({ world = world(), config = cfgSource("cfg.bossChoice = 'faction'") })
  T.contains(h2.logText(), "gateUnreadable=no boss bossChoice=faction lootTo=")
  T.notContains(h2.logText(), "config bossChoice")
  T.notContains(h2.logText(), "raid members read")
  T.notContains(h.logText(), "raid members read")
  -- faction mode: a Sorajima raid is only counted, a Ninja raid gets Saya and keeps its own goons, no random line anywhere
  local w3 = world()
  local h3 = M.boot({ world = w3, config = cfgSource("cfg.bossChoice = 'faction'") })
  local s = w3.newIncident({ row = rowOf(w3, "Invader_Group_NPC_Grade1_Sorajima"), members = M.crowd(3) })
  h3.wave(s)
  T.contains(h3.logText(), "raid ignored: no boss for faction Sorajima")
  local inc = raid(w3); play3(h3, inc)
  T.eq(h3.members(inc)[1], "GYM_MoonQueen/52/no")
  for i = 2, 9 do T.eq(h3.members(inc)[i], "Male_Ninja01/39/no") end
  T.eq(#h3.linesWith("boss chosen"), 0); T.eq(#h3.linesWith("raid turned"), 0)
  -- the shipped file asks for the faction (regional) mode (PK, 2026-12-05: "Regional default")
  local f = assert(io.open(mod .. "/config.lua", "r")); local text = f:read("a"); f:close()
  T.contains(text:gsub("%-%-[^\n]*", ""), 'bossChoice = "faction"')
end)


-- ================================================================ AB alpha bosses of a raid of Pals

-- a small alpha table of the tests: the boss level of the usual test world is 52, so One (30), Two (52), Four (40) and Five (45) qualify
-- and Three (60) does not; Two and Five share a spawner (in two spellings); Whalaska is a swimmer the default config leaves out;
-- all are of the region Basic (Meadow), the region of the test raids of Pals
local ALPHAS_LUA = [[return {
  { id = "BOSS_AlphaOne",   name = "Alpha One",   level = 30, spawner = "sp_one", region = "Basic" },
  { id = "BOSS_AlphaTwo",   name = "Alpha Two",   level = 52, spawner = "sp_shared", region = "Basic" },
  { id = "BOSS_AlphaThree", name = "Alpha Three", level = 60, spawner = "sp_three", region = "Basic" },
  { id = "BOSS_AlphaFour",  name = "Alpha Four",  level = 40, spawner = "sp_four", region = "Basic" },
  { id = "BOSS_AlphaFive",  name = "Alpha Five",  level = 45, spawner = "SP_SHARED", region = "Basic" },
  { id = "BOSS_IceNarwhal", name = "Whalaska",    level = 25, spawner = "sp_sea", region = "Basic" },
}]]
local ALPHA_IDS = { "BOSS_AlphaOne", "BOSS_AlphaTwo", "BOSS_AlphaThree", "BOSS_AlphaFour", "BOSS_AlphaFive", "BOSS_IceNarwhal" }
local ALL_BEATEN = { sp_one = true, sp_shared = true, sp_three = true, sp_four = true, sp_sea = true }
local G1, G2, G3, G4, G5 = "Invader_Group_Monster_Grade1_Basic", "Invader_Group_Monster_Grade2_Basic", "Invader_Group_Monster_Grade3_Basic",
  "Invader_Group_Monster_Grade4_Basic", "Invader_Group_Monster_Grade5_Basic"

-- the usual test world (one base, boss level 52) with the given players: a list of addPlayer options (default: one member who has
-- beaten every alpha). Returns the world and the players.
local function aworld(players, o)
  o = o or {}
  local w = M.newWorld({ items = ITEMS, alphaIds = o.alphaIds or ALPHA_IDS })
  w.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } })
  local ps = {}
  for _, q in ipairs(players or { { alphas = ALL_BEATEN } }) do
    local opt = { level = 43, pos = { x = 1000.0, y = 1000.0, z = 0.0 } }
    for k, v in pairs(q) do opt[k] = v end
    ps[#ps + 1] = w.addPlayer(opt)
  end
  return w, ps
end
local function aboot(w, extra, o)
  o = o or {}
  return M.boot({ world = w, alphasLua = o.alphasLua or ALPHAS_LUA, loot = o.loot, config = cfgSource(extra) })
end

-- regional alphas (PK, 2026-12-05: "of course" to "only alphas of the base's region come" by default; random = any region)
local REGION_LUA = [[return {
  { id = "BOSS_AlphaOne",   name = "Alpha One",   level = 30, spawner = "sp_one",   region = "Basic" },
  { id = "BOSS_AlphaTwo",   name = "Alpha Two",   level = 40, spawner = "sp_shared", region = "Snow" },
  { id = "BOSS_AlphaThree", name = "Alpha Three", level = 45, spawner = "sp_three" },
}]]

local function waveTotal(group)
  local n = 0
  for _, r in ipairs(M.invaderRows) do if r[2] == group and r[3] > n then n = r[3] end end
  return n
end
-- every wave of a raid of Pals, announced at its start as the game does it: 5, 6, 7 ... Lizardmen of level 20. Returns the incident and the
-- members after each wave's hook.
local function palRaid(h, w, group, o)
  o = o or {}
  local counts = {}
  for i = 1, waveTotal(group) do counts[i] = 4 + i end
  return playAnnounced(h, w, rowOf(w, group), counts, "LizardMan", 20, o)
end
local function slot1Of(seen) local t = {}; for i, m in ipairs(seen) do t[i] = m[1] end; return t end
local TWO = "BOSS_AlphaTwo/52/no"

T.test("AB regional: in faction mode a raid of Pals brings only an alpha of its own region; random mode, any; no region, random only", function()
  local all = { sp_one = true, sp_shared = true, sp_three = true }
  local function run(extra)
    local w = aworld({ { alphas = all } })
    local h = aboot(w, extra, { alphasLua = REGION_LUA })
    local inc = w.newIncident({ row = rowOf(w, G3), members = M.crowd(5) })
    for _ = 1, 3 do M.refill(inc, M.crowd(5)); h.wave(inc) end
    return h, inc
  end
  local h1, inc1 = run("cfg.chanceStart = 1.0")
  T.eq(h1.members(inc1)[1], "BOSS_AlphaOne/52/no", "faction mode: only the Basic alpha")
  T.contains(h1.logText(), "1 of 3 alpha(s) qualify at boss level 52 in region Basic")
  local w2 = aworld({ { alphas = { sp_shared = true, sp_three = true } } })
  local h2 = aboot(w2, "cfg.chanceStart = 1.0", { alphasLua = REGION_LUA })
  local inc2 = w2.newIncident({ row = rowOf(w2, G3), members = M.crowd(5) })
  for _ = 1, 3 do M.refill(inc2, M.crowd(5)); h2.wave(inc2) end
  T.falsy(h2.members(inc2)[1]:find("^BOSS_"), "the clan beat only alphas of other regions: no alpha, a normal raid")
  T.contains(h2.logText(), "no alpha qualifies (boss level 52: 0 above it, 1 spawner(s) not beaten, 0 gate unreadable, 2 of another region than Basic)")
  local h3, inc3 = run("cfg.chanceStart = 1.0\ncfg.bossChoice = 'random'")
  T.contains(h3.logText(), "3 of 3 alpha(s) qualify at boss level 52")
  T.notContains(h3.logText(), "in region")
  T.truthy(h3.members(inc3)[1]:find("^BOSS_Alpha"), "random mode: one of the three, the regionless one included")
end)

T.test("AB start-up: the alphas are checked against the monster table, the excluded ones counted, the config line says it", function()
  local real = dofile(mod .. "/alphas.lua")
  local ids = {}
  for _, a in ipairs(real) do if a.id ~= "BOSS_Suzaku" and a.id ~= "BOSS_Ronin" then ids[#ids + 1] = a.id end end
  local w = aworld(nil, { alphaIds = ids })
  local h = M.boot({ world = w })   -- the shipped alphas.lua and config
  T.contains(h.logText(), "2 alpha(s) dropped: not a row of the monster character table (BOSS_Suzaku, BOSS_Ronin)")
  T.contains(h.logText(), "alphas kept: 85 of 91 (4 excluded by config.alphaExclude, 2 dropped for a reason above)")
  T.contains(h.logText(), " alphas=true alphaExclude=BOSS_IceNarwhal,BOSS_IceNarwhal_Fire,BOSS_PoseidonOrca,BOSS_Umihebi dev=")
  T.contains(h.logText(), "alpha drop read: 84 of 84 alpha(s) have a drop row (168 line(s), 89 rows listed): the bonus is a second copy of the alpha's own map drop")
  T.contains(h.logText(), "start-up finished: hooks registered, tables checked")
  T.notContains(h.logText(), "loaded WITH ERRORS")
end)

T.test("AB start-up: no alpha in the monster table, or alphas = false, or no alphas.lua: a raid of Pals is only counted, as before", function()
  -- no alpha row in the game's table
  local w = aworld(nil, { alphaIds = {} })
  local h = aboot(w, "")
  T.contains(h.logText(), "alphas kept: 0 of 6 (1 excluded by config.alphaExclude, 5 dropped for a reason above): a raid of Pals is only counted")
  local inc = palRaid(h, w, G3)
  T.eq(#M.writes, 0)
  T.contains(h.logText(), "raid ignored: " .. G3 .. " is not a human faction group")
  T.contains(h.logText(), "raid counted (a raid of Pals)")
  -- switched off
  local w2 = aworld()
  local h2 = aboot(w2, "cfg.alphas = false")
  T.contains(h2.logText(), "alphas: switched off (config.alphas is false), a raid of Pals is only counted")
  T.contains(h2.logText(), " alphas=false alphaExclude=")
  palRaid(h2, w2, G3)
  T.eq(#M.writes, 0)
  T.eq(#h2.linesWith("alpha chosen"), 0)
  T.eq(#h2.linesWith("alpha gate"), 0, "no alpha gate is read")
  T.contains(h2.logText(), "raid ignored: " .. G3 .. " is not a human faction group")
  T.contains(h2.logText(), "raid counted (a raid of Pals)")
  -- alphas.lua that does not load
  local w3 = aworld()
  local h3 = aboot(w3, "", { alphasLua = "this is not lua" })
  T.contains(h3.logText(), "alphas.lua could not be loaded")
  T.contains(h3.logText(), "loaded WITH ERRORS: alphas.lua could not be loaded (a raid of Pals is only counted)")
  T.contains(h3.logText(), "alphas: alphas.lua is not loaded, a raid of Pals is only counted")
  palRaid(h3, w3, G3)
  T.eq(#M.writes, 0)
end)

T.test("AB config: a bad alphas or alphaExclude is said at start-up and the default is used", function()
  local w = aworld()
  local h = aboot(w, "cfg.alphas = 'yes'\ncfg.alphaExclude = 'x'")
  T.contains(h.logText(), "config alphas must be true or false, using true")
  T.contains(h.logText(), "config alphaExclude must be a list of boss ids, using the default list")
  T.contains(h.logText(), " alphas=true alphaExclude=BOSS_IceNarwhal,")
  local w2 = aworld()
  local h2 = aboot(w2, "cfg.alphaExclude = {}")
  T.contains(h2.logText(), "alphaExclude=none")
  T.contains(h2.logText(), "alphas kept: 6 of 6 (0 excluded")
end)

T.test("AB placement: the alpha takes member 1 of wave 3 of 3, wave 4 of 4, wave 4 of 5 (wave 5 still comes), wave 2 of 2, wave 1 of 1; the goons of that wave are raised", function()
  local cases = { { G1, 1 }, { G2, 2 }, { G3, 3 }, { G4, 4 }, { G5, 4 } }
  for _, c in ipairs(cases) do
    local group, at = c[1], c[2]
    local w = aworld()
    local h = aboot(w, "")
    M.script({ 0.34 })   -- one draw: the pick among One, Two, Four, Five (the chance is 1: no roll draw)
    local inc, seen = palRaid(h, w, group)
    local total = waveTotal(group)
    for i = 1, total do
      if i == at then
        T.eq(seen[i][1], TWO, group .. " wave " .. i .. ": the alpha at the boss level")
        for s = 2, #seen[i] do T.eq(seen[i][s], "LizardMan/37/no", group .. " goon " .. s .. " raised to boss - 15, still a Lizardman") end
        T.eq(#seen[i], 4 + i, "the array keeps its length")
      else
        for s = 1, #seen[i] do T.eq(seen[i][s], "LizardMan/20/no", group .. " wave " .. i .. " is the game's own") end
      end
    end
    T.eq(h.arrayGrew(inc), 0)
    T.eq(bossWrites(), 0, "no tower boss in a raid of Pals")
    T.eq(#h.linesWith("alpha raid: BOSS_AlphaTwo (Alpha Two, map level 52, spawner sp_shared) leads wave " .. at .. " of " .. total), 1)
    T.contains(h.logText(), string.format("goons: %d of %d raised to 37 (boss level 52 - 15), none lowered", 4 + at - 1, 4 + at - 1))
    if total == 5 then
      T.contains(h.logText(), "the group has 5 waves, wave 5 still comes")
      T.contains(h.logText(), "wave 4/5 of " .. G5 .. " (Pals), ALPHA WAVE (the group has 5)")
      T.contains(h.logText(), "wave 5/5 of " .. G5 .. " (Pals), LAST WAVE")
      T.eq(#h.linesWith("boss INTENT"), 1, "wave 5 writes nothing")
    else
      T.notContains(h.logText(), "still comes")
    end
    T.eq(#h.linesWith("boss placed"), 1)
  end
end)

T.test("AB roll: the chance, the clan's counter and the reset are the tower's: every raid counts once, a placed alpha resets it", function()
  local w = aworld()
  -- chance 0 at first, +50% per raid, no gate: a human raid, a Pal raid, a Pal raid
  local h = aboot(w, "cfg.chanceStart = 0.0\ncfg.chanceStep = 0.5\n" .. NOGATE)
  M.script({ 0.3, 0.0 })   -- the Pal raid rolls 0.3 (a hit at 50%), then draws the alpha: the first of four
  local a = announced(h, w, NINJA, M.crowd(5)); h.wave(a)
  M.refill(a, M.crowd(7)); h.wave(a); M.refill(a, M.crowd(9)); h.wave(a)
  T.falsy(isBoss(h, a), "a human raid at 0%")
  T.contains(h.logText(), "boss chance: step 0, 0%: no boss this time, the clan's chance rises to 50% (step 1)")
  local b = palRaid(h, w, G3)
  T.eq(h.members(b)[1], "BOSS_AlphaOne/52/no", "the Pal raid rolled at 50%, the human raid's step counted for the same clan")
  T.contains(h.logText(), "boss chance: step 1, 50%: the roll says boss, it comes at wave 3 | drew 0.300")
  T.contains(h.logText(), "boss placed: the clan's chance goes back to 0%")
  local c = palRaid(h, w, G3)
  T.eq(h.members(c)[1], "LizardMan/20/no", "back at 0%")
  T.eq(#chanceLines(h), 3, "one roll per raid, three raids")
  T.contains(chanceLines(h)[3], "step 0, 0%")
  T.eq(#h.linesWith("raid counted"), 0, "a raid that rolled is not counted twice")
end)

T.test("AB roll: a missed roll takes no alpha and the pick draw is never made", function()
  local w = aworld()
  local h = aboot(w, "cfg.chanceStart = 0.4\ncfg.chanceStep = 0.0\n" .. NOGATE)
  local rolls = M.script({ 0.9 })
  local inc, seen = palRaid(h, w, G3)
  T.eq(rolls.calls, 1, "the roll only")
  T.eq(#M.writes, 0)
  T.contains(h.logText(), "no boss this time")
  T.eq(#h.linesWith("alpha chosen"), 0)
end)

T.test("AB pick: one of the eligible alphas, by X.rng, uniformly, in the table's order; the higher alpha and the swimmer never", function()
  local picks = {}
  for _, draw in ipairs({ 0.0, 0.24, 0.26, 0.5, 0.74, 0.76, 0.999 }) do
    local w = aworld()
    local h = aboot(w, "")
    local rolls = M.script({ draw })
    local inc, seen = palRaid(h, w, G3)
    T.eq(rolls.calls, 1, "chance 1 draws nothing; one draw picks the alpha")
    picks[#picks + 1] = seen[3][1]:match("^([%w_]+)/")
    T.contains(h.logText(), "raid eligible: 4 of 5 alpha(s) qualify at boss level 52")
    T.eq(#h.linesWith("alpha chosen"), 1)
  end
  T.eq(table.concat(picks, " "), "BOSS_AlphaOne BOSS_AlphaOne BOSS_AlphaTwo BOSS_AlphaFour BOSS_AlphaFour BOSS_AlphaFive BOSS_AlphaFive")
  -- the line of the choice names it and its place in the raid
  local w = aworld()
  local h = aboot(w, "")
  M.script({ 0.3 })
  palRaid(h, w, G5)
  T.contains(h.logText(), "alpha chosen: BOSS_AlphaTwo (Alpha Two, map level 52, spawner sp_shared) among 4, it comes at wave 4")
  -- a single eligible alpha is no draw at all
  local w2 = aworld({ { alphas = { sp_four = true } } })
  local h2 = aboot(w2, "")
  local rolls = M.script({ 0.99 })
  local _, seen2 = palRaid(h2, w2, G3)
  T.eq(seen2[3][1], "BOSS_AlphaFour/52/no")
  T.eq(rolls.calls, 0)
end)

T.test("AB eligibility: the gate is the alpha's spawner among the keys set true of an online member; a shared spawner unlocks both, case aside", function()
  -- a key set true in another case, and a key set false, and a key of another clan's member
  local w = aworld({ { alphas = { SP_Shared = true, sp_one = false, sp_four = false } }, { guild = 999, alphas = ALL_BEATEN } })
  local h = aboot(w, "")
  local inc, seen = palRaid(h, w, G3)
  T.contains(h.logText(), "raid eligible: 2 of 5 alpha(s) qualify at boss level 52")
  T.contains(h.logText(), "alpha gate: online clan members=1 of 2 connected, alpha flags read for 1, 1 spawner(s) beaten")
  local ok = seen[3][1] == TWO or seen[3][1] == "BOSS_AlphaFive/52/no"
  T.truthy(ok, "Two or Five: one key, both alphas of the spawner: " .. seen[3][1])
  for _, draw in ipairs({ 0.0, 0.999 }) do
    local w2 = aworld({ { alphas = { sp_shared = true } } })
    local h2 = aboot(w2, "")
    M.script({ draw })
    local _, s2 = palRaid(h2, w2, G3)
    T.eq(s2[3][1], draw == 0.0 and "BOSS_AlphaTwo/52/no" or "BOSS_AlphaFive/52/no")
  end
  -- a second member of the clan adds his keys
  local w3 = aworld({ { alphas = { sp_one = true } }, { alphas = { sp_four = true } } })
  local h3 = aboot(w3, "")
  M.script({ 0.99 })
  local _, s3 = palRaid(h3, w3, G3)
  T.contains(h3.logText(), "raid eligible: 2 of 5 alpha(s) qualify at boss level 52")
  T.eq(s3[3][1], "BOSS_AlphaFour/52/no", "One and Four")
end)

T.test("AB eligibility: a level above the boss level is never drawn, a level equal to it is; a level nobody reaches is a counted raid with no roll", function()
  -- boss level 60 here: Three qualifies, and the draw reaches it
  local w = M.newWorld({ items = ITEMS, alphaIds = ALPHA_IDS })
  w.addBase({ level = 0, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = {} })
  w.addPlayer({ level = 60, pos = { x = 1000.0, y = 1000.0, z = 0.0 }, alphas = ALL_BEATEN })
  local h = aboot(w, "")
  M.script({ 0.5 })
  local _, seen = palRaid(h, w, G3)
  T.contains(h.logText(), "raid eligible: 5 of 5 alpha(s) qualify at boss level 60")
  T.eq(seen[3][1], "BOSS_AlphaThree/60/no")
  -- boss level 20 (the floor): every alpha is above it
  local w3 = M.newWorld({ items = ITEMS, alphaIds = ALPHA_IDS })
  w3.addBase({ level = 20, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 10, 10, 10, 10, 10, 10, 10, 10, 10, 10 } })
  w3.addPlayer({ level = 10, pos = { x = 1000.0, y = 1000.0, z = 0.0 }, alphas = ALL_BEATEN })
  local h3 = aboot(w3, "")
  local rolls = M.script({ 0.1 })
  local _, seen3 = palRaid(h3, w3, G3)
  T.eq(#M.writes, 0)
  T.eq(rolls.calls, 0, "no roll, no draw")
  T.eq(#h3.linesWith("raid not eligible: no alpha qualifies (boss level 20: 5 above it, 0 spawner(s) not beaten, 0 gate unreadable): no roll"), 1, "one line for the whole raid")
  T.eq(#h3.linesWith("raid counted (not eligible)"), 1, "the raid counts once")
  T.eq(#chanceLines(h3), 0)
end)

T.test("AB eligibility: no spawner beaten: the raid is counted, no roll, one compact line", function()
  local w = aworld({ { alphas = {} } })
  local h = aboot(w, "cfg.chanceStart = 0.5\ncfg.chanceStep = 0.1")
  local rolls = M.script({ 0.0 })
  palRaid(h, w, G3)
  T.eq(#M.writes, 0)
  T.eq(rolls.calls, 0)
  T.eq(#h.linesWith("raid not eligible"), 1)
  T.contains(h.logText(), "raid not eligible: no alpha qualifies (boss level 52: 1 above it, 4 spawner(s) not beaten, 0 gate unreadable): no roll")
  T.contains(h.logText(), "raid counted (not eligible): the clan's chance rises from 50% to 60% (step 1)")
  T.eq(#chanceLines(h), 0)
  -- the next raid starts from the counted step
  M.script({ 0.55 })
  palRaid(h, w, G3)
  T.contains(h.logText(), "raid counted (not eligible): the clan's chance rises from 60% to 70% (step 2)")
end)

T.test("AB eligibility: a gate that cannot be read follows gateUnreadable: no boss by default, an alpha with \"boss\"; a key that was read stands", function()
  local w = aworld({ {} })   -- a member whose NormalBossDefeatFlag cannot be read
  local h = aboot(w, "")
  palRaid(h, w, G3)
  T.eq(#M.writes, 0)
  T.contains(h.logText(), "raid not eligible: no alpha qualifies (boss level 52: 1 above it, 0 spawner(s) not beaten, 4 gate unreadable): no roll")
  T.contains(h.logText(), "a step of the read failed")
  T.eq(#h.linesWith("raid counted (not eligible)"), 1)
  local w2 = aworld({ {} })
  local h2 = aboot(w2, "cfg.gateUnreadable = 'boss'")
  M.script({ 0.99 })
  local _, seen2 = palRaid(h2, w2, G3)
  T.eq(seen2[3][1], "BOSS_AlphaFive/52/no")
  T.contains(h2.logText(), "raid eligible: 4 of 5 alpha(s) qualify at boss level 52, the gate being unreadable and config.gateUnreadable \"boss\"")
  -- one member has beaten One, the other cannot be read: One qualifies, the rest are unreadable, not a no
  local w3 = aworld({ { alphas = { sp_one = true } }, {} })
  local h3 = aboot(w3, "")
  local _, seen3 = palRaid(h3, w3, G3)
  T.eq(seen3[3][1], "BOSS_AlphaOne/52/no")
  T.contains(h3.logText(), "raid eligible: 1 of 5 alpha(s) qualify at boss level 52")
  -- the clan of the base cannot be read: unreadable too
  local w4 = aworld({ { alphas = ALL_BEATEN, guild = false } })
  local h4 = aboot(w4, "")
  palRaid(h4, w4, G3)
  T.eq(#M.writes, 0)
  T.contains(h4.logText(), "4 gate unreadable")
end)

T.test("AB eligibility: requireBeaten = false reads no alpha flag at all and every alpha that reaches the level can come", function()
  local w = aworld({ { alphas = {} } })
  local h = aboot(w, NOGATE)
  M.watch({ "NormalBossDefeatFlag", "TowerBossDefeatFlag", "GuildBelongTo" })
  M.script({ 0.0 })
  local _, seen = palRaid(h, w, G3)
  local hits = #M.watchHits
  M.unwatch()
  T.eq(hits, 0, "no flag and no clan is read")
  T.eq(seen[3][1], "BOSS_AlphaOne/52/no")
  T.eq(#h.linesWith("alpha gate"), 0)
  T.contains(h.logText(), "raid eligible: 4 of 5 alpha(s) qualify at boss level 52")
end)

T.test("AB eligibility: the excluded swimmers never come, and an own exclude list moves the line", function()
  -- the swimmer (map level 25) reaches the level and its spawner is beaten: only the exclusion keeps it out
  local w = aworld()
  local h = aboot(w, "")
  T.contains(h.logText(), "alphas kept: 5 of 6 (1 excluded by config.alphaExclude")
  local ids = {}
  for _, draw in ipairs({ 0.0, 0.2, 0.4, 0.6, 0.8, 0.99 }) do
    local wi = aworld()
    local hi = aboot(wi, "")
    M.script({ draw })
    local _, seen = palRaid(hi, wi, G3)
    T.truthy(seen[3][1]:find("^BOSS_Alpha"), seen[3][1])
  end
  -- exclude nothing: Whalaska is in the list, the first by the table's order... (it is the last of six)
  local w2 = aworld()
  local h2 = aboot(w2, "cfg.alphaExclude = {}")
  M.script({ 0.99 })
  local _, seen2 = palRaid(h2, w2, G3)
  T.eq(seen2[3][1], "BOSS_IceNarwhal/52/no")
  T.contains(h2.logText(), "raid eligible: 5 of 6 alpha(s) qualify at boss level 52")
  -- exclude the others
  local w3 = aworld()
  local h3 = aboot(w3, "cfg.alphaExclude = { 'BOSS_AlphaOne', 'boss_alphatwo', 'BOSS_AlphaThree', 'BOSS_AlphaFour', 'BOSS_AlphaFive', 'BOSS_IceNarwhal' }")
  palRaid(h3, w3, G3)
  T.eq(#M.writes, 0)
  T.contains(h3.logText(), "alphas kept: 0 of 6 (6 excluded")
end)

T.test("AB frame: the alpha gate and the clan are read from a queued task, never inside a hook frame", function()
  local w = aworld()
  local h = aboot(w, "")
  M.script({ 0.0 })
  local reads = { "NormalBossDefeatFlag", "RecordData", "GuildBelongTo", "GroupIdBelongTo" }
  local inc = w.newIncident({ row = rowOf(w, G3), members = M.crowd(5, "LizardMan", 20) })
  M.refill(inc, M.crowd(5, "LizardMan", 20))
  M.watch(reads)
  h.fire(M.WAVE_PATH, inc)
  T.eq(#M.watchHits, 0, "the first-wave frame reads nothing of the gate")
  M.watchHits = {}
  M.runOnce(0)
  T.truthy(#M.watchHits > 0, "the queued task reads them")
  T.eq(#h.linesWith("alpha gate:"), 1)
  M.watchHits = {}
  M.refill(inc, M.crowd(6, "LizardMan", 20)); h.wave(inc)
  M.refill(inc, M.crowd(7, "LizardMan", 20))
  M.watchHits = {}
  h.fire(M.WAVE_PATH, inc)
  T.eq(#M.watchHits, 0, "the alpha wave's frame reads nothing")
  M.unwatch()
  T.eq(h.members(inc)[1], "BOSS_AlphaOne/52/no", "the raid had no OnInitialized: prepared at its first wave, the alpha still comes at wave 3")
  for _, ms in ipairs(M.delays) do T.eq(math.type(ms), "integer") end
end)

T.test("AB gate: the alpha gate of a raid is read at the raid's start, in the same pass as the towers' gates, once", function()
  local w = aworld()
  local h = aboot(w, "")
  announced(h, w, rowOf(w, G3), M.crowd(5, "LizardMan", 20))
  T.eq(#h.linesWith("alpha gate:"), 1)
  T.contains(h.logText(), "alpha gate: online clan members=1 of 1 connected, alpha flags read for 1, 5 spawner(s) beaten")
  T.eq(#h.linesWith("gate for GYM_MoonQueen"), 1, "the towers' gates are read in the same pass")
  -- with the gate off no player is read, and a raid with no alpha kept reads no alpha gate
  local w2 = aworld(nil, { alphaIds = {} })
  local h2 = aboot(w2, "")
  announced(h2, w2, rowOf(w2, G3), M.crowd(5, "LizardMan", 20))
  T.eq(#h2.linesWith("alpha gate:"), 0)
end)

T.test("AB placement: a level that falls between the roll and the alpha's wave is not taken: the alpha comes at the earlier level", function()
  local w = M.newWorld({ items = ITEMS, alphaIds = ALPHA_IDS })
  w.addBase({ level = 0, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = {} })
  local p = w.addPlayer({ level = 60, pos = { x = 1000.0, y = 1000.0, z = 0.0 }, alphas = ALL_BEATEN })
  local h = aboot(w, "cfg.chanceStart = 0.05\ncfg.chanceStep = 0.05")
  M.script({ 0.01, 0.25 })   -- the roll hits, the pick (of five) is the second: Two
  local inc = announced(h, w, rowOf(w, G3), M.crowd(5, "LizardMan", 20))
  h.wave(inc)
  T.contains(h.logText(), "the roll says boss")
  rawget(p.char, "_p").CharacterParameterComponent = M.newObject("PalCharacterParameterComponent", { GetLevel = function() return 5 end })
  M.refill(inc, M.crowd(6, "LizardMan", 20)); h.wave(inc)
  M.refill(inc, M.crowd(7, "LizardMan", 20)); h.wave(inc)
  T.truthy(#h.linesWith("boss level kept at ") >= 1)
  T.eq(#h.linesWith("boss NOT placed"), 0)
  T.contains(h.logText(), "alpha raid: BOSS_AlphaTwo")
  T.eq(#h.linesWith("goes back to"), 1)
end)

T.test("AB announcement: an alpha raid is a surprise: no message at all, announce on or off, in either mode; a raid without an alpha says nothing", function()
  for _, extra in ipairs({ "cfg.announce = true", "cfg.announce = true\n" .. RANDOM, "cfg.announce = false" }) do
    local w = aworld({ { alphas = ALL_BEATEN } })
    local h = aboot(w, extra)
    M.script({ 0.34 })
    local _, seen = palRaid(h, w, G3)
    T.eq(seen[3][1], TWO, "the alpha does come")
    T.contains(h.logText(), "alpha raid: BOSS_AlphaTwo (Alpha Two, map level 52, spawner sp_shared) leads wave 3 of 3", extra)
    T.eq(#w.announces, 0, "no announcement for an alpha: " .. extra)
    T.eq(#h.linesWith("announcement"), 0, "no announcement line, sent or failed")
  end
  -- a 5-wave raid: still nothing at wave 4 or wave 5
  local w2 = aworld({ { alphas = ALL_BEATEN } })
  local h2 = aboot(w2, "cfg.announce = true")
  M.script({ 0.34 })
  local inc2 = announced(h2, w2, rowOf(w2, G5), M.crowd(5, "LizardMan", 20))
  h2.wave(inc2)
  for n = 6, 9 do M.refill(inc2, M.crowd(n, "LizardMan", 20)); h2.wave(inc2) end
  T.eq(#w2.announces, 0)
  T.contains(h2.logText(), "leads wave 4 of 5", "the alpha is in wave 4 all the same")
  -- a raid with no alpha eligible announces nothing
  local w4 = aworld({ { alphas = {} } })
  local h4 = aboot(w4, "cfg.announce = true")
  palRaid(h4, w4, G3)
  T.eq(#w4.announces, 0)
end)

T.test("AB loot: the alpha's death grants its own map drop again, once, to the receivers of a tower boss; nothing of the tower's table", function()
  local w, ps = aworld()
  local h = aboot(w, "")
  M.script({ 0.34 })
  local inc = palRaid(h, w, G3)
  h.dead(inc, "BOSS_AlphaTwo"); M.runOnce()
  h.dead(inc, "BOSS_AlphaTwo"); M.runOnce()
  T.contains(h.logText(), "the alpha died (level 52)")
  T.eq(#h.linesWith("loot granted"), 1, "once")
  T.contains(h.logText(), "loot granted (alpha): its own map drop again, drop row level 0 (boss level 52, members of the raided clan in the base (the boss's place could not be read)) | 1 receiving player(s), 0 failed, 0 connected player(s) not receiving")
  T.contains(h.linesWith("loot receiver")[1], "loot receiver 1 of 1 (alpha): ")
  local c = ps[1].counts
  local function within(item, lo, hi) T.truthy(c[item] and c[item] >= lo and c[item] <= hi, item .. " " .. tostring(c[item]) .. " not in " .. lo .. ".." .. hi) end
  within("PalCrystal_Ex", 3, 5); within("PalItem_ToSell_01", 3, 5)
  T.eq(c.Meat, nil, "a rate-0 line never drops")
  local n = 0
  for _ in pairs(c) do n = n + 1 end
  T.eq(n, 2, "the Ancient Civilization Parts and the Precious item, nothing else")
  -- a tower boss's death is still granted the tower table, without the alpha mark
  local w2, ps2 = aworld()
  local h2 = aboot(w2, "")
  local inc2 = announced(h2, w2, NINJA, M.crowd(5)); h2.wave(inc2)
  M.refill(inc2, M.crowd(7)); h2.wave(inc2); M.refill(inc2, M.crowd(9)); h2.wave(inc2)
  h2.dead(inc2, "GYM_MoonQueen"); M.runOnce()
  T.contains(h2.logText(), "the boss died (level 52)")
  T.contains(h2.logText(), "loot granted: bracket 50")
  T.notContains(h2.logText(), "(alpha)")
  T.truthy(ps2[1].counts.Money >= 4400, "the tower's gold")
  T.eq(ps2[1].counts.PalCrystal_Ex, nil)
end)

T.test("AB loot: the alpha drop is read at start-up: an unknown item leaves its line, no drop table or no row grants nothing of Reprisal's", function()
  local w = M.newWorld({ items = ITEMS, alphaIds = ALPHA_IDS, dropRows = { BOSS_AlphaTwo000 = { "BOSS_AlphaTwo", 0, { { "NoSuchItem", 100.0, 1, 1 }, { "PalItem_ToSell_01", 100.0, 2, 2 } } } } })
  w.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } })
  local p = w.addPlayer({ level = 43, pos = { x = 1000.0, y = 1000.0, z = 0.0 }, alphas = ALL_BEATEN })
  local h = aboot(w, "")
  T.contains(h.logText(), "alpha drop of BOSS_AlphaTwo: item NoSuchItem is not a row of the item table, left out")
  M.script({ 0.34 })
  local inc = palRaid(h, w, G3)
  h.dead(inc, "BOSS_AlphaTwo"); M.runOnce()
  T.eq(p.counts.PalItem_ToSell_01, 2); T.eq(p.counts.NoSuchItem, nil)
  -- no drop table at all
  local w2 = M.newWorld({ items = ITEMS, alphaIds = ALPHA_IDS, noDropTable = true })
  w2.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } })
  local p2 = w2.addPlayer({ level = 43, pos = { x = 1000.0, y = 1000.0, z = 0.0 }, alphas = ALL_BEATEN })
  local h2 = aboot(w2, "")
  T.contains(h2.logText(), "alpha drop: DT_PalDropItem not found: an alpha's death grants nothing of Reprisal's (the game's own drop stays)")
  T.contains(h2.logText(), "start-up finished")
  M.script({ 0.34 })
  local inc2 = palRaid(h2, w2, G3)
  T.eq(h2.members(inc2)[1], TWO, "the alpha still comes")
  h2.dead(inc2, "BOSS_AlphaTwo"); M.runOnce()
  T.contains(h2.logText(), "alpha died: no drop row of BOSS_AlphaTwo was read, nothing of Reprisal's to grant (the game's own drop stays)")
  T.eq(#w2.grants, 0)
  T.eq(next(p2.counts or {}), nil)
end)

T.test("AB human raids: unchanged: the tower boss and its announcement, never an alpha, alphas on", function()
  local w = aworld()
  local h = aboot(w, ALL7 .. "\ncfg.announce = true")
  local inc = announced(h, w, NINJA, M.crowd(5)); h.wave(inc)
  M.refill(inc, M.crowd(7)); h.wave(inc); M.refill(inc, M.crowd(9)); h.wave(inc)
  T.eq(h.members(inc)[1], "GYM_MoonQueen/52/no")
  T.eq(w.announces[1].text, "Tower Boss Raid: Saya leads the Ninja raid")
  T.eq(#h.linesWith("alpha chosen"), 0)
  T.eq(#h.linesWith("alpha raid:"), 0)
  -- the same in random mode: a human raid takes a tower boss from the whole list, a raid of Pals takes an alpha and keeps its Pals
  local w2 = aworld()
  local h2 = aboot(w2, ALL7 .. "\n" .. RANDOM .. "\ncfg.announce = true")
  M.script({ 0.0 })
  local inc2, seen2 = palRaid(h2, w2, G3)
  T.eq(seen2[3][1], "BOSS_AlphaOne/52/no", "an alpha, in random mode too")
  for i = 1, 2 do for s = 1, #seen2[i] do T.eq(seen2[i][s], "LizardMan/20/no") end end
  for s = 2, #seen2[3] do T.eq(seen2[3][s], "LizardMan/37/no", "the Pals stay Pals") end
  T.eq(#h2.linesWith("raid turned to"), 0, "a raid of Pals is never turned into another group")
  T.eq(#h2.linesWith("boss chosen at random"), 0)
  T.eq(#w2.announces, 0, "the alpha raid says nothing")
  local inc3 = announced(h2, w2, NINJA, M.crowd(5, "Male_Ninja01", 39)); h2.wave(inc3)
  M.refill(inc3, M.crowd(7, "Male_Ninja01", 39)); h2.wave(inc3); M.refill(inc3, M.crowd(9, "Male_Ninja01", 39)); h2.wave(inc3)
  T.truthy(h2.members(inc3)[1]:find("^GYM_"), "a tower boss for the human raid")
  T.eq(#w2.announces, 1, "and its own message, the tower's")
  T.contains(w2.announces[1].text, "Tower Boss Raid: ")
  T.falsy(h2.members(inc3)[1]:find("BOSS_Alpha"))
  -- a tower raid never carries an alpha id and a Pal raid never a GYM_ id: the writes of all of it
  for _, wr in ipairs(M.writes) do
    if wr:find("member.CharacterID=GYM_", 1, true) then T.falsy(wr:find("Alpha"), wr) end
  end
end)

T.test("AB death: a goon's death or another alpha's id is not this raid's alpha: nothing is granted until the alpha itself dies", function()
  local w, ps = aworld()
  local h = aboot(w, "")
  M.script({ 0.34 })
  local inc = palRaid(h, w, G3)
  h.dead(inc, "LizardMan"); M.runOnce()
  T.eq(#w.grants, 0, "a goon pays nothing")
  h.dead(inc, "BOSS_AlphaOne"); M.runOnce()
  T.eq(#w.grants, 0, "another alpha's id is not this raid's alpha")
  h.dead(inc, "BOSS_AlphaTwo"); M.runOnce()
  T.truthy(#w.grants > 0)
  T.eq(#h.linesWith("the alpha died"), 1)
end)

-- ================================================================ NP the negotiator and the cancel price of a boss raid
-- (PK, 2026-12-05, "Simpler version"): the game sends the negotiator BEFORE his raid and the raid's kind is not readable while he
-- stands, so the boss roll of the raid that follows is made when he stands and his price is set (the pre-roll). A hit raises his
-- price; the raid uses that roll instead of a new draw. The pre-roll counts nothing: the raid counts itself when it decides.

local function settle() for _ = 1, 6 do M.runOnce() end end   -- the visitor's poll timers (2 s each)
local function stand(h, v) h.init(v); h.wave(v); settle() end   -- the negotiator's two seams, then his poll
local function costOf(comp) return rawget(comp, "_p").InvaderCancelCost end
local function palRaidOf(w) return w.newIncident({ row = rowOf(w, "Invader_Group_Monster_Grade3_Basic"), members = M.crowd(5, "SheepBall", 20) }) end
local function foreseen(h) return h.linesWith("boss raid foreseen") end
local function notForeseen(h) return h.linesWith("no boss foreseen") end
local HALF = "cfg.chanceStart = 0.5\ncfg.chanceStep = 0.1"   -- a drawn chance, rising 10 points a raid

T.test("NP roll: a hit when he stands raises his price once (300%), read back, one line; the raid uses that roll, draws nothing, places its boss", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(HALF) })
  local c = M.script({ 0.2 })
  local v, comp = w.newVisitor({ cost = 5000 })
  stand(h, v)
  T.eq(costOf(comp), 15000); T.eq(c.calls, 1, "one draw, made at the negotiator")
  T.eq(#foreseen(h), 1); T.eq(#notForeseen(h), 0)
  T.contains(foreseen(h)[1], "boss raid foreseen at base 1: drew 0.200, a boss needs less than 0.500; cancel price 5000 -> 15000 (300%)")
  T.eq(#h.linesWith("raid counted"), 0, "the pre-roll counts nothing")
  local inc = raid(w); play3(h, inc)
  T.eq(c.calls, 1, "the raid drew nothing")
  T.eq(costOf(comp), 15000)
  T.eq(#chanceLines(h), 1)
  T.contains(chanceLines(h)[1], "boss chance: step 0, 50%: the roll made when the negotiator came says boss, it comes at the last wave | drew 0.200, a boss needs less than 0.500")
  T.eq(h.members(inc)[1], "GYM_MoonQueen/52/no")
  T.eq(#h.linesWith("boss placed"), 1)
  -- used once: the next raid of the base, with no negotiator of its own, rolls itself
  local c2 = M.script({ 0.9 })
  local inc2 = raid(w); play3(h, inc2)
  T.eq(c2.calls, 1, "its own draw")
  T.eq(#chanceLines(h), 2)
  T.contains(chanceLines(h)[2], "boss chance: step 0, 50%: no boss this time")
  T.notContains(chanceLines(h)[2], "negotiator came")
  T.eq(costOf(comp), 15000, "his price is not touched again"); T.eq(#foreseen(h), 1)
end)

T.test("NP roll: a miss leaves his price, and the raid that follows gets no boss and draws nothing", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(HALF) })
  local c = M.script({ 0.9 })
  local v, comp = w.newVisitor({ cost = 5000 })
  stand(h, v)
  T.eq(costOf(comp), 5000)
  T.eq(#notForeseen(h), 1); T.eq(#foreseen(h), 0)
  T.contains(notForeseen(h)[1], "no boss foreseen at base 1: drew 0.900, a boss needs less than 0.500")
  local inc = raid(w); play3(h, inc)
  T.eq(c.calls, 1, "the raid drew nothing")
  T.eq(bossWrites(), 0, "no boss, no goon raised")
  T.eq(#chanceLines(h), 1)
  T.contains(chanceLines(h)[1], "boss chance: step 0, 50%: the roll made when the negotiator came says no boss, the clan's chance rises to 60% (step 1) | drew 0.900")
  T.eq(costOf(comp), 5000)
end)

T.test("NP roll: an alpha raid places its alpha from the roll made at the negotiator, and he asks the boss price", function()
  local w = aworld()
  local h = aboot(w, "")
  local v, comp = w.newVisitor({ cost = 5000 })
  stand(h, v)
  T.eq(costOf(comp), 15000)
  T.contains(foreseen(h)[1], "no draw, the chance (100%) decides alone; cancel price 5000 -> 15000 (300%)")
  M.script({ 0.34 })   -- the pick among the eligible alphas
  palRaid(h, w, G3)
  T.contains(h.logText(), "the roll made when the negotiator came says boss, it comes at wave 3")
  T.eq(#h.linesWith("boss placed"), 1)
  T.eq(#w.finished, 0)
end)

T.test("NP roll: a foreseen hit on a raid with no eligible boss of its kind gives no boss, is counted as today, and the price stays raised", function()
  local w = gworld({ { towers = { GrassBoss = true, ForestBoss = true } } })   -- nobody has beaten Saya's tower
  local h = M.boot({ world = w, config = cfgSource(ALL7) })
  local v, comp = w.newVisitor({ cost = 5000 })
  stand(h, v)
  T.eq(costOf(comp), 15000, "the chance is 100%: a hit")
  local inc = ninjaRaid(h, w)
  T.eq(bossWrites(), 0, "no boss written")
  T.contains(h.logText(), "raid not eligible: no online member of the raided clan has beaten GYM_MoonQueen: no roll")
  T.eq(#chanceLines(h), 0, "no roll line")
  T.eq(#h.linesWith("raid counted (not eligible)"), 1, "counted once, as any raid")
  T.eq(costOf(comp), 15000)
end)

T.test("NP roll: no negotiator, or negotiator off, or his visit over before his price: the raid rolls as today", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(HALF) })
  local c = M.script({ 0.2 })
  play3(h, raid(w))
  T.eq(c.calls, 1, "the raid's own draw")
  T.contains(chanceLines(h)[1], "boss chance: step 0, 50%: the roll says boss")
  T.notContains(chanceLines(h)[1], "negotiator came")
  -- off: no pre-roll at all
  local w2 = world()
  local h2 = M.boot({ world = w2, config = cfgSource(HALF .. "\ncfg.negotiator = 'off'") })
  local c2 = M.script({ 0.2 })
  local v2 = w2.newVisitor({ cost = 5000 })
  stand(h2, v2)
  T.eq(c2.calls, 0); T.eq(#foreseen(h2) + #notForeseen(h2), 0)
  play3(h2, raid(w2))
  T.eq(c2.calls, 1); T.notContains(h2.logText(), "negotiator came")
  -- he is gone before his price is read: nothing is rolled for him
  local w3 = world()
  local h3 = M.boot({ world = w3, config = cfgSource(HALF) })
  local c3 = M.script({ 0.2 })
  local v3 = w3.newVisitor({ cost = 5000 })
  h3.init(v3); h3.wave(v3); w3.removeIncident(v3); settle()
  T.eq(c3.calls, 0)
  play3(h3, raid(w3))
  T.eq(c3.calls, 1); T.notContains(h3.logText(), "negotiator came")
end)

T.test("NP roll: a pre-roll waits 1800 s for its raid; later, the raid rolls itself", function()
  for _, late in ipairs({ 1800, 1801 }) do
    local w = world()
    local h = M.boot({ world = w, config = cfgSource(HALF) })
    local c = M.script({ 0.2 })
    local v, comp = w.newVisitor({ cost = 5000 })
    stand(h, v)
    M.clock = M.clock + late
    M.script({ 0.9 })
    play3(h, raid(w))
    if late == 1800 then
      T.contains(chanceLines(h)[1], "the roll made when the negotiator came says boss", "1800 s: still his")
    else
      T.contains(chanceLines(h)[1], "boss chance: step 0, 50%: no boss this time", "1801 s: too old, the raid's own draw")
      T.notContains(chanceLines(h)[1], "negotiator came")
    end
    M.clock = 1000000
  end
end)

T.test("NP roll: an unreadable clan rolls on the shared unknown-clan counter, said so; the pre-roll counts nothing", function()
  local w = M.newWorld({ items = ITEMS })
  w.addBase({ level = 22, group = false, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } })
  w.addPlayer({ level = 43, pos = { x = 1000.0, y = 1000.0, z = 0.0 } })
  local h = M.boot({ world = w, config = cfgSource(HALF .. "\n" .. NOGATE) })
  M.script({ 0.9 })
  local v, comp = w.newVisitor({ cost = 5000 })
  stand(h, v)
  T.eq(#h.linesWith("the negotiator's clan cannot be read (step 1 failed: PalBaseCampModel.GroupIdBelongTo is not readable): the shared \"unknown clan\" counter is used"), 1)
  T.contains(notForeseen(h)[1], "no boss foreseen at base 1: drew 0.900")
  M.runOnce()
  T.eq(fileText(statePath(h)), nil, "nothing was counted, so no state was written")
  play3(h, raid(w))
  T.contains(chanceLines(h)[1], "step 0, 50%: the roll made when the negotiator came says no boss, the clan's chance rises to 60% (step 1)")
  M.runOnce()
  T.contains(fileText(statePath(h)), "unknown=1")
end)

T.test("NP price: 100% leaves his price (said), the percent is the config's and the cut is a floor; a miss never moves it", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource("cfg.bossCancelPercent = 100") })
  local v, comp = w.newVisitor({ cost = 5000 })
  stand(h, v)
  T.eq(costOf(comp), 5000); T.contains(foreseen(h)[1], "cancel price 5000 left as it is (100%)")
  play3(h, raid(w))
  T.contains(chanceLines(h)[1], "the roll made when the negotiator came says boss", "the raid still uses the pre-roll")
  local w2 = world()
  local h2 = M.boot({ world = w2, config = cfgSource("cfg.bossCancelPercent = 150") })
  local v2, comp2 = w2.newVisitor({ cost = 501 })
  stand(h2, v2)
  T.eq(costOf(comp2), 751); T.contains(foreseen(h2)[1], "cancel price 501 -> 751 (150%)")
  local w3 = world()
  local h3 = M.boot({ world = w3, config = cfgSource("cfg.bossCancelPercent = 1000") })
  local v3, comp3 = w3.newVisitor({ cost = 40000 })
  stand(h3, v3)
  T.eq(costOf(comp3), 400000)
  local w4 = world()
  local h4 = M.boot({ world = w4, config = cfgSource("cfg.chanceStart = 0.0\ncfg.chanceStep = 0.0") })
  local v4, comp4 = w4.newVisitor({ cost = 5000 })
  stand(h4, v4)
  T.eq(costOf(comp4), 5000); T.eq(#foreseen(h4), 0)
  T.contains(notForeseen(h4)[1], "no boss foreseen at base 1: no draw, the chance (0%) decides alone")
  play3(h4, raid(w4))
  T.eq(bossWrites(), 0)
end)

T.test("NP price: a write that does not stay, a price that is not set yet, and a negotiator that never stands are logged, not guessed", function()
  local w = world()
  local h = M.boot({ world = w })
  local v, comp = w.newVisitor({ cost = 5000, ignoreWrite = true })
  stand(h, v)
  T.contains(foreseen(h)[1], "cancel price NOT raised: wanted 15000, the write went through and it reads 5000")
  -- he stands late: the poll waits for him, then for his price
  local w2 = world()
  local h2 = M.boot({ world = w2 })
  local v2 = w2.newVisitor({ late = true })
  h2.init(v2); h2.wave(v2)
  M.runOnce(); M.runOnce()
  local comp2 = w2.spawnNegotiator(v2, { cost = 0 })
  M.runOnce()
  T.eq(#foreseen(h2) + #notForeseen(h2), 0, "his price is not set: no roll yet")
  rawget(comp2, "_p").InvaderCancelCost = 7000   -- the game's Setup sets the price
  settle()
  T.eq(costOf(comp2), 21000); T.eq(#foreseen(h2), 1)
  -- his price is never set
  local w4 = world()
  local h4 = M.boot({ world = w4 })
  local v4 = w4.newVisitor({ cost = 0 })
  h4.init(v4); h4.wave(v4)
  for _ = 1, 60 do M.runOnce() end
  T.eq(#h4.linesWith("negotiator not handled: his price is not set yet (45 tries)"), 1)
  -- he never stands
  local w3 = world()
  local h3 = M.boot({ world = w3 })
  local v3 = w3.newVisitor({ late = true })
  h3.init(v3); h3.wave(v3)
  for _ = 1, 60 do M.runOnce() end
  T.eq(#h3.linesWith("negotiator not handled: no member controller yet (45 tries)"), 1)
end)

T.test("NP price: the world's own percent decides (the sixth page row)", function()
  local ini = iniOf(WORLD_ID, { "chanceStartPercent=100", "chanceStepPercent=0", "maxBossLevel=100", "requireBeaten=0", "announce=0", "bossCancelPercent=650" })
  local w = withWorld(world(), WORLD_ID)
  local h = M.boot({ world = w, config = cfgSource(NOGATE), prepare = writeIni(ini) })
  local v, comp = w.newVisitor({ cost = 5000 })
  stand(h, v); play3(h, raid(w))
  T.eq(costOf(comp), 32500)
  T.contains(h.logText(), "boss raid cancel price 650%")
end)

T.test("NP frame: the negotiator's controller, his price, his clan and the raid info are read and written from queued tasks, never in a hook frame", function()
  local w = world()
  local h = M.boot({ world = w })
  local v, comp = w.newVisitor({ cost = 5000 })
  M.watch({ "MemberController", "InvaderCancelCost", "BaseCampId", "InvaderInfo", "GroupIdBelongTo" })
  h.fire(M.INIT_PATH, v); h.fire(M.WAVE_PATH, v)
  T.eq(#M.watchHits, 0, "the two visitor seams read nothing of the negotiator")
  M.runOnce(0)
  settle()
  T.truthy(#M.watchHits > 0, "the queued poll reads them")
  M.unwatch()
  local inc = raid(w)
  M.refill(inc, M.crowd(5)); M.runOnce(0)
  M.watch({ "MemberController", "InvaderCancelCost", "GroupIdBelongTo" })
  h.fire(M.WAVE_PATH, inc)
  T.eq(#M.watchHits, 0, "the raid's wave frame, with its roll taken from the negotiator's, reads none of them")
  M.unwatch()
end)

T.test("NP leave: negotiator off sends him away as soon as he stands, from queued tasks, once; his body goes a moment later", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource("cfg.negotiator = 'off'") })
  T.contains(h.logText(), "negotiator=off")
  local v, comp = w.newVisitor({ cost = 5000 })
  h.init(v); h.wave(v)
  T.eq(#w.finished, 0, "nothing in a hook frame")
  M.runOnce(2000)
  T.eq(#w.finished, 1); T.eq(w.finished[1].inFrame, false, "Finish is called from a queued task")
  T.eq(#w.destroyed, 0, "his body goes a moment later")
  M.runOnce()
  T.eq(#w.destroyed, 1); T.eq(w.destroyed[1].inFrame, false)
  T.eq(#h.linesWith("sent away"), 1)
  T.contains(h.linesWith("sent away")[1], 'negotiator at base 1 sent away (negotiator = "off"): his visit ended with Finish (called), his body removed')
  T.eq(costOf(comp), 5000)
  settle()
  T.eq(#w.finished, 1, "once")
  play3(h, raid(w))   -- the raid after it: no price to raise
  T.eq(#w.finished, 1); T.eq(costOf(comp), 5000)
  -- a Finish that raises still removes his body
  local w3 = world()
  local h3 = M.boot({ world = w3, config = cfgSource("cfg.negotiator = 'off'") })
  local v3 = w3.newVisitor({ cost = 5000, finishFail = true })
  stand(h3, v3)
  T.contains(h3.linesWith("sent away")[1], "Finish (FAILED: ")
  T.contains(h3.linesWith("sent away")[1], "his body removed")
  -- gone before he is found: nothing to do
  local w2 = world()
  local h2 = M.boot({ world = w2, config = cfgSource("cfg.negotiator = 'off'") })
  local v2 = w2.newVisitor({ cost = 5000 })
  h2.init(v2); h2.wave(v2); w2.removeIncident(v2); settle()
  T.eq(#w2.finished, 0); T.eq(#w2.destroyed, 0)
end)

T.test("NP leave: on (the default) keeps him for every raid, a raid of Pals included, whose price is raised all the same", function()
  local w = world()
  local h = M.boot({ world = w })
  T.contains(h.logText(), "negotiator=on")
  local v, comp = w.newVisitor({ cost = 5000 })
  stand(h, v)
  local inc = palRaidOf(w)
  M.refill(inc, M.crowd(5, "SheepBall", 20)); h.wave(inc); M.runOnce()
  T.eq(#w.finished, 0); T.eq(#w.destroyed, 0)
  T.eq(costOf(comp), 15000, "his raid's kind is not known when he stands")
  T.eq(#h.linesWith("negotiator"), 1, "the config line only")
  play3(h, raid(w)); M.runOnce()
  T.eq(#w.finished, 0)
end)

T.test("NP config: the old \"pals off\" is read as on, with a note, and the negotiator stays", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource("cfg.negotiator = 'pals off'") })
  T.contains(h.logText(), 'config negotiator "pals off" is gone')
  T.contains(h.logText(), "negotiator=on")
  local v, comp = w.newVisitor({ cost = 5000 })
  stand(h, v)
  T.eq(#w.finished, 0); T.eq(costOf(comp), 15000)
end)

T.test("NP dev: the negotiator's seams are logged only with config.dev, one line each, in their order; no raid-group line any more", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource("cfg.dev = true") })
  local v = w.newVisitor({ cost = 5000 })
  stand(h, v)
  local inc = raid(w); M.refill(inc, M.crowd(5)); h.wave(inc)
  local seams = h.linesWith("dev: visitor seam")
  T.eq(#seams, 2)
  T.contains(seams[1], "dev: visitor seam init at t=1000000: base 1, InvaderType 2, members [U_Negotiator], chosen row None")
  T.contains(seams[2], "dev: visitor seam wave at t=")
  T.eq(#h.linesWith("dev: negotiator found at base 1 after 1 poll(s): InvaderCancelCost=5000 DestroyBeforeInvadeSeconds=30 FadeOutDestroyDelaySeconds=5"), 1)
  T.eq(#h.linesWith("dev: raid group known"), 0)
  local w2 = world()
  local h2 = M.boot({ world = w2 })
  local v2 = w2.newVisitor({ cost = 5000 })
  stand(h2, v2); play3(h2, raid(w2))
  T.eq(#h2.linesWith("dev: visitor seam"), 0); T.eq(#h2.linesWith("dev: negotiator found"), 0)
end)

T.test("NP regression: a pre-roll belongs to one raid only: an earlier raid's takes it, the next raid never inherits it", function()
  -- his raid is a raid of Pals with no alpha: it only counts, and the pre-roll is gone with it
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(HALF) })
  local c = M.script({ 0.2 })
  local v, comp = w.newVisitor({ cost = 5000 })
  stand(h, v)
  T.eq(costOf(comp), 15000)
  M.clock = M.clock + 10
  local p = announced(h, w, rowOf(w, "Invader_Group_Monster_Grade3_Basic"), M.crowd(5, "SheepBall", 20))
  h.wave(p)
  M.clock = M.clock + 600
  local c2 = M.script({ 0.9 })
  play3(h, raid(w))
  T.eq(c2.calls, 1, "the next raid draws for itself")
  T.eq(#chanceLines(h), 1)
  T.contains(chanceLines(h)[1], "no boss this time"); T.notContains(chanceLines(h)[1], "negotiator came")
  T.eq(bossWrites(), 0)
end)

T.test("NP regression: a negotiator of a later raid is never charged from an earlier raid's roll", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(HALF) })
  local c = M.script({ 0.2 })
  local inc1 = raid(w); play3(h, inc1)   -- an earlier raid, with no negotiator: its own roll hits, its boss is placed
  T.contains(chanceLines(h)[1], "boss chance: step 0, 50%: the roll says boss")
  M.clock = M.clock + 300
  local c2 = M.script({ 0.9 })
  local v, comp = w.newVisitor({ cost = 5000 })
  stand(h, v)   -- the next raid's negotiator: his own roll misses
  T.eq(costOf(comp), 5000, "not the boss price of the raid before")
  T.eq(#notForeseen(h), 1); T.eq(#foreseen(h), 0)
  M.clock = M.clock + 10
  local c3 = M.script({ 0.2 })
  play3(h, raid(w))
  T.eq(c3.calls, 0, "his raid uses his roll")
  T.contains(chanceLines(h)[2], "the roll made when the negotiator came says no boss")
  T.eq(#h.linesWith("boss placed"), 1, "only the first raid had its boss")
end)

T.test("NP regression: a pre-roll made after a raid's record started is not that raid's; the raid after takes it", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(HALF) })
  local v, comp = w.newVisitor({ cost = 5000 })
  h.fire(M.INIT_PATH, v); h.fire(M.WAVE_PATH, v)   -- his poll is queued first
  local inc = w.newIncident({ lateRow = true, row = NINJA, members = M.crowd(5) })
  h.fire(M.INIT_PATH, inc)   -- then the raid is announced: its record starts, its preparation is queued after his poll
  M.choose(inc, NINJA)   -- (M.refill would run the timers now)
  rawget(inc, "_p")._refills = 1   -- what M.refill would have counted: the next refill keeps the handles, so wave 2 is wave 2
  M.clock = M.clock + 5
  M.script({ 0.2 })
  settle()   -- his poll makes the pre-roll 5 s after the raid's record started, then the raid's preparation runs
  T.eq(costOf(comp), 15000)
  M.script({ 0.9 })
  h.wave(inc); M.refill(inc, M.crowd(7)); h.wave(inc); M.refill(inc, M.crowd(9)); h.wave(inc)
  T.notContains(chanceLines(h)[1], "negotiator came", "the raid had started: it rolls itself")
  T.eq(bossWrites(), 0)
  M.clock = M.clock + 60
  local c3 = M.script({ 0.9 })
  play3(h, raid(w))
  T.contains(chanceLines(h)[2], "the roll made when the negotiator came says boss", "the raid that starts after it")
  T.eq(c3.calls, 0)
end)

T.test("NP regression: a 5-wave alpha raid whose alpha dies after wave 4 and before wave 5: wave 5 is the same raid, no second eligibility, no second roll, the clan stays at step 0", function()
  local w = aworld()
  local h = aboot(w, "")
  M.script({ 0.34 })
  local row = rowOf(w, G5)
  local inc = announced(h, w, row, M.crowd(5, "LizardMan", 20))
  for i = 1, 4 do
    if i > 1 then M.refill(inc, M.crowd(4 + i, "LizardMan", 20)) end
    h.wave(inc)
  end
  T.eq(h.members(inc)[1], TWO, "the alpha in wave 4")
  T.eq(#h.linesWith("boss placed"), 1)
  h.dead(inc, "BOSS_AlphaTwo"); M.runOnce()
  T.eq(#h.linesWith("the alpha died"), 1)
  local eligible, chances, counted = #h.linesWith("raid eligible"), #chanceLines(h), #h.linesWith("raid counted")
  M.refill(inc, M.crowd(9, "LizardMan", 20)); h.wave(inc); M.runOnce()
  T.contains(h.logText(), "wave 5/5 of " .. G5 .. " (Pals), LAST WAVE")
  T.eq(#h.linesWith("wave 1/5"), 1, "no second first wave")
  T.eq(#h.linesWith("raid eligible"), eligible, "no second eligibility")
  T.eq(#chanceLines(h), chances, "no second roll"); T.eq(#chanceLines(h), 1)
  T.eq(#h.linesWith("raid counted"), counted)
  T.eq(#h.linesWith("an older record under this raid's key was dropped"), 0)
  T.eq(#h.linesWith("the alpha died"), 1); T.eq(#h.linesWith("loot granted"), 1, "one loot, not two")
  -- the next raid of the clan rolls at step 0: the boss placed put it back, wave 5 added nothing
  M.script({ 0.34 })
  palRaid(h, w, G3)
  T.eq(#chanceLines(h), 2)
  T.contains(chanceLines(h)[2], "boss chance: step 0, ")
end)

-- ================================================================ WV the waves of a boss raid (config.waveChange, experimental)

local WAVES = "cfg.waveChange = true\ncfg.negotiator = 'on'\ncfg.bossCancelPercent = 100"
local function waveRaid(h, w, counts)
  local inc = raid(w)
  local seen = {}
  for i, n in ipairs(counts) do
    M.refill(inc, M.crowd(n)); h.wave(inc); seen[i] = h.members(inc)
  end
  return inc, seen
end

T.test("WV off by default: no draw, no write, no lookup of the raid's info; the boss goes in the group's own last wave", function()
  local w = world()
  local info = w.addInvaderInfo({ asManager = true })
  local h = M.boot({ world = w })
  T.contains(h.logText(), "waveChange=false")
  local c = M.script({ 0.9 })
  local inc, seen = waveRaid(h, w, { 5, 7, 9 })
  T.eq(c.calls, 0, "no draw")
  T.eq(#w.infoWrites, 0); T.eq(rawget(info, "_p").WaveMax, 3)
  T.eq(seen[3][1], "GYM_MoonQueen/52/no")
  T.eq(#h.linesWith("waves:"), 0)
end)

T.test("WV tower raid: 4 waves drawn: WaveMax written and read back, the extra wave repeats the last wave's members, the boss in wave 4", function()
  local w = world()
  local info = w.addInvaderInfo({ asManager = true })
  local h = M.boot({ world = w, config = cfgSource(WAVES) })
  M.script({ 0.3 })
  local inc, seen = waveRaid(h, w, { 5, 7, 9, 6 })
  T.eq(rawget(info, "_p").WaveMax, 4)
  T.eq(#w.infoWrites, 1); T.eq(w.infoWrites[1].inFrame, false); T.eq(w.infoWrites[1].field, "WaveMax")
  T.eq(seen[3][1], "Male_Ninja01/39/no", "wave 3 is no longer the boss wave")
  T.eq(seen[4][1], "GYM_MoonQueen/52/no", "the boss is in the new last wave")
  local kinds = {}   -- the group's wave 3 row, as the table has it
  for _, r in ipairs(M.invaderRows) do
    if r[2] == "Invader_Group_NPC_Grade3_Ninja" and r[3] == 3 and #kinds == 0 then for _, k in ipairs(r[4] or {}) do for _ = 1, k[3] do kinds[#kinds + 1] = k[1] end end end
  end
  T.truthy(#kinds > 1, "the fixture's wave 3 has several kinds")
  for i = 2, 6 do T.eq(seen[4][i], kinds[(i - 1) % #kinds + 1] .. "/39/no", "slot " .. i .. " takes the group's last wave's kind, cycled") end
  T.eq(#seen[4], 6); T.eq(h.arrayGrew(inc), 0)
  T.eq(#h.linesWith("boss INTENT"), 1)
  T.contains(h.logText(), "waves: a tower boss raid of a group of 3 waves: 4 waves (drew 0.300), the live wave count is written next")
  T.contains(h.logText(), "waves: the raid's PalInvaderInfo found by PalInvaderManager.InvaderInfo: WaveMax=3 CurrentWave=1 InvadeGrade=3 bIsFirstWaveStarted=true")
  T.contains(h.logText(), "waves: WaveMax written, 4 (reads back 4) | WaveMax=4 CurrentWave=1")
  T.contains(h.logText(), "waves: wave 4 is beyond the group's own 3: its 6 members are those of wave 3 of Invader_Group_NPC_Grade3_Ninja")
end)

T.test("WV tower raid: 5 waves drawn: the boss in wave 5, found by FindAllOf when the manager does not hold the info", function()
  local w = world()
  local info = w.addInvaderInfo({})
  local h = M.boot({ world = w, config = cfgSource(WAVES) })
  M.script({ 0.7 })
  local _, seen = waveRaid(h, w, { 5, 7, 9, 6, 8 })
  T.eq(rawget(info, "_p").WaveMax, 5)
  T.eq(seen[4][1], "Male_Ninja01/39/no"); T.eq(seen[5][1], "GYM_MoonQueen/52/no")
  T.contains(h.logText(), "found by FindAllOf PalInvaderInfo (1)")
end)

T.test("WV fallback: a write that fails, that does not stay, or an info nobody finds puts today's behaviour back, said in the log", function()
  local cases = { { { failWrite = true }, "write failed" }, { { ignoreWrite = true }, "reads 3, wanted 4" }, { nil, "no PalInvaderInfo for the base: manager.InvaderInfo is empty; 0 PalInvaderInfo actor(s), none for this base" } }
  for _, c in ipairs(cases) do
    local w = world()
    if c[1] then c[1].asManager = true; w.addInvaderInfo(c[1]) end
    local h = M.boot({ world = w, config = cfgSource(WAVES) })
    M.script({ 0.3 })
    local _, seen = waveRaid(h, w, { 5, 7, 9 })
    T.eq(seen[3][1], "GYM_MoonQueen/52/no", c[2] .. ": the boss in the group's last wave")
    T.contains(h.logText(), "waves: NOT changed (", c[2])
    T.contains(h.logText(), c[2])
    T.contains(h.logText(), "the boss goes in the group's last wave, 3")
    T.eq(#h.linesWith("boss INTENT"), 1)
    T.eq(#h.linesWith("is beyond the group's own"), 0)
  end
end)

T.test("WV fallback: a write that has not answered by the group's last wave gives up there, the boss still comes", function()
  local w = world()
  w.addInvaderInfo({ asManager = true })
  local h = M.boot({ world = w, config = cfgSource(WAVES) })
  M.script({ 0.3 })
  local inc = raid(w)
  M.refill(inc, M.crowd(5)); h.wave(inc)
  M.once = {}   -- the queued write never runs
  M.refill(inc, M.crowd(7)); h.wave(inc)
  M.refill(inc, M.crowd(9)); h.wave(inc)
  T.eq(h.members(inc)[1], "GYM_MoonQueen/52/no")
  T.contains(h.logText(), "waves: NOT changed (no answer before the group's last wave)")
end)

T.test("WV a roll that comes at the group's last wave leaves the waves alone; a one-wave group too", function()
  local w = world()
  w.addInvaderInfo({ asManager = true })
  local h = M.boot({ world = w, config = cfgSource(WAVES .. "\n" .. NOGATE .. "\ncfg.bosses = { Hunter = 'GYM_ElecPanda' }") })
  local inc = announced(h, w, rowOf(w, "Invader_Group_NPC_Grade1_Hunter"), M.crowd(6, "Hunter_Bat", 10))
  h.wave(inc)
  T.eq(h.members(inc)[1], "GYM_ElecPanda/52/no")
  T.contains(h.logText(), "waves: left as they are, the roll came at wave 1, the group's last of 1")
  T.eq(#w.infoWrites, 0)
end)

T.test("WV alpha raid: a 5-wave group is cut to 4 with the alpha in wave 4; a 4-wave group is left; a failed write keeps wave 5 coming", function()
  local w = aworld({ { alphas = ALL_BEATEN } })
  local info = w.addInvaderInfo({ asManager = true, waveMax = 5 })
  local h = aboot(w, WAVES)
  M.script({ 0.34 })
  local inc = announced(h, w, rowOf(w, G5), M.crowd(5, "LizardMan", 20))
  h.wave(inc)
  for n = 6, 8 do M.refill(inc, M.crowd(n, "LizardMan", 20)); h.wave(inc) end
  T.eq(rawget(info, "_p").WaveMax, 4)
  T.eq(w.infoWrites[1].inFrame, false)
  T.eq(h.members(inc)[1], TWO, "the alpha at wave 4, which is now the last")
  T.contains(h.logText(), "waves: an alpha raid of a group of 5 waves: 4 waves, the live wave count is written next")
  T.contains(h.logText(), "waves: WaveMax written, 4 (reads back 4)")
  local w2 = aworld({ { alphas = ALL_BEATEN } })
  local info2 = w2.addInvaderInfo({ asManager = true, waveMax = 4 })
  local h2 = aboot(w2, WAVES)
  M.script({ 0.34 })
  palRaid(h2, w2, G4)
  T.eq(#w2.infoWrites, 0); T.contains(h2.logText(), "waves: an alpha raid of a group of 4 waves keeps them")
  local w3 = aworld({ { alphas = ALL_BEATEN } })
  w3.addInvaderInfo({ asManager = true, waveMax = 5, ignoreWrite = true })
  local h3 = aboot(w3, WAVES)
  M.script({ 0.34 })
  local inc3 = announced(h3, w3, rowOf(w3, G5), M.crowd(5, "LizardMan", 20))
  h3.wave(inc3)
  for n = 6, 8 do M.refill(inc3, M.crowd(n, "LizardMan", 20)); h3.wave(inc3) end
  T.eq(h3.members(inc3)[1], TWO, "the alpha is in wave 4 all the same")
  T.contains(h3.logText(), "the alpha stays in wave 4 and the group's wave 5 still comes")
  T.contains(h3.logText(), "the group has 5 waves, wave 5 still comes")
end)

T.test("WV frame: the raid's info is looked for and written from a queued task, never in a hook frame", function()
  local w = world()
  w.addInvaderInfo({ asManager = true })
  local h = M.boot({ world = w, config = cfgSource(WAVES) })
  M.script({ 0.3 })
  local inc = raid(w)
  M.watch({ "InvaderInfo", "BaseCampId", "WaveMax" })
  M.refill(inc, M.crowd(5)); h.fire(M.WAVE_PATH, inc)
  T.eq(#M.watchHits, 0)
  M.runOnce(0); M.refill(inc, M.crowd(7))
  T.truthy(#M.watchHits > 0)
  M.unwatch()
end)


T.test("WV info: the raid's own base decides which PalInvaderInfo is written, not the first one found", function()
  local w = world()
  local second = w.addBase({ level = 5, pos = { x = 900000.0, y = 900000.0, z = 0.0 }, workers = {} })
  local other = w.addInvaderInfo({ base = second, waveMax = 7 })
  local own = w.addInvaderInfo({ waveMax = 3 })
  local h = M.boot({ world = w, config = cfgSource(WAVES) })
  M.script({ 0.3 })
  waveRaid(h, w, { 5, 7, 9, 6 })
  T.eq(rawget(own, "_p").WaveMax, 4); T.eq(rawget(other, "_p").WaveMax, 7, "another base's raid is not touched")
end)

T.test("WV random mode: the raid turned to the boss's clan goes on being turned through the extra wave, the boss in the last", function()
  local w = world()
  local info = w.addInvaderInfo({ asManager = true })
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. RANDOM .. "\n" .. WAVES) })
  M.script({ 0.0, 0.3 })   -- the boss (the first of the sorted list: Victor, the Labmen), then 4 waves
  local _, seen = waveRaid(h, w, { 5, 7, 9, 6 })
  T.eq(rawget(info, "_p").WaveMax, 4)
  T.eq(seen[4][1], "GYM_BlackGriffon/52/no")
  T.contains(h.logText(), "raid turned to Labman: wave 4, 6 members from Invader_Group_NPC_Grade3_Labman wave 3")
  T.falsy(seen[4][2]:find("Ninja"), "the extra wave is the boss's clan: " .. seen[4][2])
  T.eq(#h.linesWith("is beyond the group's own"), 0, "turned, not repeated")
end)

T.finish("test_flow")
