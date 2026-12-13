-- test_flow_enhanced: the enhanced raid (config.enhancedChance, raidSize, raidGrowth): more raiders per wave, rolled once per raid,
-- and always in a boss raid. The tests' config has no enhanced raid by chance and the game's own count (flow_lib.lua): each test asks.
-- Needs REPRISAL_MOD and REPRISAL_TEST_TMP. Run under lua5.4 and lua. The shared setup is in flow_lib.lua.
local here = debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*)/[^/]*$") or "."
package.path = here .. "/?.lua;" .. package.path
local T = require("lib")
local M = require("mock")
local F = require("flow_lib")
local cfgSource, rowOf, world, ALL7, NOGATE, NINJA, announced = F.cfgSource, F.rowOf, F.world, F.ALL7, F.NOGATE, F.NINJA, F.announced
local aworld, aboot, palRaid, G4, ALL_BEATEN, withWorld, iniOf, writeIni, WORLD_ID = F.aworld, F.aboot, F.palRaid, F.G4, F.ALL_BEATEN, F.withWorld, F.iniOf, F.writeIni, F.WORLD_ID

-- no boss by the clan's chance: the raid is a plain one, enhanced or not by its own roll alone
local NOBOSS = "cfg.chanceStart = 0.0\ncfg.chanceStep = 0.0\n" .. NOGATE

local function memberCountOf(inc) return rawget(inc, "_p").MemberCount end

-- a ninja raid of the given waves (lists of { id, level }), refilled as the game does; returns the incident and what each wave read
local function lists(h, w, waves)
  local inc = announced(h, w, NINJA, waves[1])
  local seen, counts = {}, {}
  for i, list in ipairs(waves) do
    if i > 1 then M.refill(inc, list) end
    h.wave(inc)
    seen[i], counts[i] = h.members(inc), memberCountOf(inc)
  end
  return inc, seen, counts
end

local MIXED = { { "Male_Ninja01", 10 }, { "Male_Ninja02", 20 }, { "Female_Ninja01", 30 } }

T.test("EN no enhanced raid: chance 0 (the tests' config) at 200%, a boss-less raid keeps the game's count, no draw, no line, the array untouched", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(NOBOSS .. "\ncfg.raidSize = 200\ncfg.raidGrowth = true") })
  local c = M.script({ 0.0 })
  local inc, seen, counts = lists(h, w, { M.crowd(5), M.crowd(7), M.crowd(9) })
  T.eq(c.calls, 0, "chance 0 draws nothing")
  T.eq(#seen[1], 5); T.eq(#seen[2], 7); T.eq(#seen[3], 9)
  T.eq(counts[1], 5); T.eq(counts[3], 9)
  T.eq(h.arrayGrew(inc), 0)
  T.eq(#h.linesWith("enhanced raid"), 0); T.eq(#h.linesWith("raid size"), 0)
  for _, wr in ipairs(M.writes) do T.falsy(wr:find("member.", 1, true), "a member was written: " .. wr) end
end)

T.test("EN the roll: once per raid at its first wave, kept for the later waves; a yes grows every wave, a no none; both logged", function()
  for _, case in ipairs({ { 0.10, "yes" }, { 0.5, "no" } }) do
    local w = world()
    local h = M.boot({ world = w, config = cfgSource(NOBOSS .. "\ncfg.enhancedChance = 0.15\ncfg.raidSize = 200") })
    local c = M.script({ case[1], 0.01, 0.01 })   -- a later draw would say yes: the answer is the first one
    local inc, seen, counts = lists(h, w, { M.crowd(5), M.crowd(7), M.crowd(9) })
    T.eq(c.calls, 1, "one draw for the raid, not one per wave")
    local lines = h.linesWith("enhanced raid")
    T.eq(#lines, 1); T.contains(lines[1], string.format("enhanced raid: roll %.2f against 15%%: %s", case[1], case[2]))
    if case[2] == "yes" then
      T.eq(#seen[1], 10); T.eq(#seen[2], 14); T.eq(#seen[3], 18)
      T.eq(counts[1], 10); T.eq(counts[2], 14); T.eq(counts[3], 18)
      T.eq(#h.linesWith("raid size: wave"), 3)
    else
      T.eq(#seen[1], 5); T.eq(#seen[2], 7); T.eq(#seen[3], 9); T.eq(h.arrayGrew(inc), 0); T.eq(#h.linesWith("raid size"), 0)
    end
    -- a second raid rolls on its own
    local inc2 = announced(h, w, NINJA, M.crowd(5)); M.script({ 0.9 }); h.wave(inc2)
    T.eq(#h.linesWith("enhanced raid: roll"), 2)
    T.contains(h.linesWith("enhanced raid: roll")[2], "0.90 against 15%: no")
  end
end)

T.test("EN the chance is a hard edge: 1 always, 0 never (no draw either way), a draw equal to the chance says no", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(NOBOSS .. "\ncfg.enhancedChance = 1.0\ncfg.raidSize = 200") })
  local c = M.script({ 0.999 })
  local _, seen = lists(h, w, { M.crowd(5), M.crowd(7) })
  T.eq(#seen[1], 10); T.eq(#seen[2], 14); T.eq(c.calls, 0, "a certain chance draws nothing")
  T.eq(#h.linesWith("enhanced raid: roll n/a against 100%: yes"), 1)
  local w2 = world()
  local h2 = M.boot({ world = w2, config = cfgSource(NOBOSS .. "\ncfg.enhancedChance = 0.5\ncfg.raidSize = 200") })
  M.script({ 0.5 })
  local _, seen2 = lists(h2, w2, { M.crowd(5) })
  T.eq(#seen2[1], 5, "0.50 is not below 50%")
end)

T.test("EN an enhanced raid at 200%: each wave doubled from the game's own members, copies in turn from the first, MemberCount written and read back", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(NOBOSS .. "\ncfg.enhancedChance = 1.0\ncfg.raidSize = 200") })
  local inc, seen, counts = lists(h, w, { MIXED, { { "Male_Ninja01", 12 }, { "Male_Ninja02", 14 } }, { { "Female_Ninja01", 40 } } })
  T.eq(table.concat(seen[1], " "), "Male_Ninja01/10/no Male_Ninja02/20/no Female_Ninja01/30/no Male_Ninja01/10/no Male_Ninja02/20/no Female_Ninja01/30/no")
  T.eq(table.concat(seen[2], " "), "Male_Ninja01/12/no Male_Ninja02/14/no Male_Ninja01/12/no Male_Ninja02/14/no")
  T.eq(table.concat(seen[3], " "), "Female_Ninja01/40/no Female_Ninja01/40/no")
  T.eq(counts[1], 6); T.eq(counts[2], 4); T.eq(counts[3], 2)
  T.eq(#h.linesWith("raid size: wave 1 grew from 3 to 6 members (size 200%, growth off), MemberCount 6"), 1)
  T.eq(#h.linesWith("raid size: wave 2 grew from 2 to 4 members"), 1); T.eq(#h.linesWith("raid size: wave 3 grew from 1 to 2 members"), 1)
  T.notContains(h.logText(), "NOT")
  -- 250%: 3 x 2.5 = 7.5 rounds to 8, the copies cycle (slots 1, 2, 3, 1, 2)
  local w2 = world()
  local h2 = M.boot({ world = w2, config = cfgSource(NOBOSS .. "\ncfg.enhancedChance = 1.0\ncfg.raidSize = 250") })
  local _, seen2, counts2 = lists(h2, w2, { MIXED })
  T.eq(#seen2[1], 8); T.eq(counts2[1], 8)
  T.eq(seen2[1][7], "Male_Ninja01/10/no"); T.eq(seen2[1][8], "Male_Ninja02/20/no")
  -- 100%: nothing to add, the array is left alone
  local w3 = world()
  local h3 = M.boot({ world = w3, config = cfgSource(NOBOSS .. "\ncfg.enhancedChance = 1.0\ncfg.raidSize = 100") })
  local inc3, seen3 = lists(h3, w3, { MIXED })
  T.eq(#seen3[1], 3); T.eq(h3.arrayGrew(inc3), 0); T.eq(#h3.linesWith("raid size"), 0)
end)

T.test("EN growth with the raid's level: x1 at 20, 1.5 at 35, 2 at 50, 3 from 80; the average of the game's members; the cap of 40 is said", function()
  local function run(level, size, growth, n)
    local w = world()
    local h = M.boot({ world = w, config = cfgSource(NOBOSS .. "\ncfg.enhancedChance = 1.0\ncfg.raidSize = " .. size .. "\ncfg.raidGrowth = " .. tostring(growth)) })
    local inc, seen, counts = lists(h, w, { M.crowd(n or 6, nil, level) })
    return #seen[1], counts[1], h
  end
  T.eq((run(20, 100, true)), 6); T.eq((run(35, 100, true)), 9); T.eq((run(50, 100, true)), 12); T.eq((run(80, 100, true)), 18); T.eq((run(120, 100, true)), 18)
  T.eq((run(50, 100, false)), 6, "growth off: the level does not count")
  T.eq((run(50, 200, true)), 24, "both multiply")
  local n, mc, h = run(80, 400, true, 9)
  T.eq(n, 40); T.eq(mc, 40)
  T.contains(h.logText(), "raid size: wave 1 capped at 40 members (the game's 9, size 400%, growth x3.00 at level 80)")
  T.contains(h.logText(), "raid size: wave 1 grew from 9 to 40 members (size 400%, growth x3.00 at level 80), MemberCount 40")
  -- the average of mixed levels: 10, 20, 30 -> 20: no growth at all
  local w = world()
  local hm = M.boot({ world = w, config = cfgSource(NOBOSS .. "\ncfg.enhancedChance = 1.0\ncfg.raidSize = 100\ncfg.raidGrowth = true") })
  local _, seen = lists(hm, w, { MIXED })
  T.eq(#seen[1], 3, "the average level 20 is x1")
end)

T.test("EN a tower boss raid is enhanced whatever the chance: from the roll's wave, every wave doubled, the boss in slot 1 of its wave, the goons raised across the grown wave", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. NOGATE .. "\ncfg.raidSize = 200") })   -- enhancedChance 0, chanceStart 1: the boss comes
  local c = M.script({ 0.99 })
  local inc, seen, counts = lists(h, w, { M.crowd(5), M.crowd(7), M.crowd(9) })
  T.eq(c.calls, 0)
  T.eq(#seen[1], 10); T.eq(#seen[2], 14); T.eq(#seen[3], 18)
  T.eq(counts[3], 18)
  T.eq(#h.linesWith("enhanced raid: boss raid"), 1, "said once")
  T.eq(#h.linesWith("enhanced raid: roll"), 0, "a boss raid needs no roll")
  T.eq(seen[3][1], "GYM_MoonQueen/52/no", "the boss still leads its wave")
  for s = 2, 18 do T.eq(seen[3][s], "Male_Ninja01/43/no", "goon " .. s .. " of the grown wave raised to the escort level") end
  T.contains(h.logText(), "goons: 17 of 17 raised to 43")
  T.contains(h.logText(), "the array still holds 18 members")
end)

T.test("EN a boss raid takes no roll: a chance that would say no does not matter; one already enhanced by its roll keeps its single line", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. NOGATE .. "\ncfg.raidSize = 200\ncfg.enhancedChance = 0.15") })
  local c = M.script({ 0.9 })
  local _, seen = lists(h, w, { M.crowd(5), M.crowd(7), M.crowd(9) })
  T.eq(#seen[1], 10); T.eq(#seen[3], 18); T.eq(c.calls, 0, "the boss makes the raid enhanced: no draw")
  T.eq(#h.linesWith("enhanced raid: boss raid"), 1); T.eq(#h.linesWith("enhanced raid: roll"), 0)
  -- the roll says yes at a certain chance and the boss comes in the same raid: one enhancement, the roll's, no second line
  local w2 = world()
  local h2 = M.boot({ world = w2, config = cfgSource(ALL7 .. "\n" .. NOGATE .. "\ncfg.raidSize = 200\ncfg.enhancedChance = 1.0") })
  local _, seen2 = lists(h2, w2, { M.crowd(5), M.crowd(7), M.crowd(9) })
  T.eq(#seen2[3], 18); T.eq(#h2.linesWith("enhanced raid"), 1)
  T.eq(seen2[3][1], "GYM_MoonQueen/52/no")
end)

T.test("EN a boss raid whose boss roll is known only at wave 2: wave 1 stays as the game made it, the later waves grow", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. NOGATE .. "\ncfg.raidSize = 200") })
  local inc = F.raid(w)                                      -- no OnInitialized: nothing prepared before wave 1
  local real = M.runOnce
  M.runOnce = function() return 0 end                       -- the preparation queued by wave 1 has not run yet
  M.refill(inc, M.crowd(5)); h.wave(inc)
  M.runOnce = real
  T.eq(#h.members(inc), 5, "the raid was not known to be a boss raid at wave 1")
  M.refill(inc, M.crowd(7)); h.wave(inc)
  T.eq(#h.members(inc), 14)
  M.refill(inc, M.crowd(9)); h.wave(inc)
  T.eq(#h.members(inc), 18); T.eq(h.members(inc)[1], "GYM_MoonQueen/52/no")
  T.eq(#h.linesWith("enhanced raid: boss raid"), 1); T.eq(#h.linesWith("raid size: wave 1"), 0); T.eq(#h.linesWith("raid size: wave 2 grew from 7 to 14"), 1)
end)

T.test("EN an alpha raid is enhanced whatever the chance: every wave grown, the alpha in slot 1 of its wave, the goons raised across it", function()
  local w = aworld({ { alphas = ALL_BEATEN } })
  local h = aboot(w, "cfg.raidSize = 200")
  M.script({ 0.34 })
  local inc, seen = palRaid(h, w, G4)
  for i = 1, 4 do T.eq(#seen[i], 2 * (4 + i), "wave " .. i .. " doubled") end
  T.eq(seen[4][1], F.TWO, "the alpha leads wave 4")
  for s = 2, #seen[4] do T.eq(seen[4][s], "LizardMan/52/no", "goon " .. s .. " raised") end
  T.eq(seen[3][1], "LizardMan/20/no", "no alpha in wave 3, a grown wave of the game's Pals")
  T.eq(#h.linesWith("enhanced raid: boss raid"), 1)
  T.contains(h.logText(), "goons: 15 of 15 raised to 52")
  -- a raid of Pals with no alpha hit and chance 0: the game's own count
  local w2 = aworld({ { alphas = {} } })
  local h2 = aboot(w2, "cfg.raidSize = 200\ncfg.alphaChance = 0.0")
  local inc2, seen2 = palRaid(h2, w2, G4)
  for i = 1, 4 do T.eq(#seen2[i], 4 + i) end
  T.eq(h2.arrayGrew(inc2), 0)
end)

T.test("EN a negotiator's visit never rolls and never grows", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. NOGATE .. "\ncfg.enhancedChance = 1.0\ncfg.raidSize = 400") })
  local v = w.newIncident({ row = NINJA, members = { { "U_Negotiator", 10 } }, invaderType = 2 })
  local c = M.script({ 0.0 })
  h.wave(v)
  T.eq(#h.members(v), 1); T.eq(h.members(v)[1], "U_Negotiator/10/no"); T.eq(h.arrayGrew(v), 0)
  T.eq(#h.linesWith("enhanced raid"), 0); T.eq(c.calls, 0); T.eq(#h.linesWith("raid size"), 0)
end)

T.test("EN the settings of a world: its chance, size and growth reach the raid (a world with them, and a world without takes config.lua's)", function()
  local ini = iniOf(WORLD_ID, { "enhancedChancePercent=100", "raidSizePercent=300", "raidGrowth=0" })
  local w = withWorld(world(), WORLD_ID)
  local h = M.boot({ world = w, config = cfgSource(NOBOSS), prepare = writeIni(ini) })
  local _, seen = lists(h, w, { M.crowd(4) })
  T.eq(#seen[1], 12, "the world's 300% at a certain chance")
  T.contains(h.logText(), "enhanced raid chance 100%, raiders in an enhanced raid 300%, enhanced raid grows with the base Off")
  local w2 = withWorld(world(), "FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF")
  local h2 = M.boot({ world = w2, config = cfgSource(NOBOSS), prepare = writeIni(ini) })
  local _, seen2 = lists(h2, w2, { M.crowd(4) })
  T.eq(#seen2[1], 4, "another world: config.lua's chance 0")
  T.contains(h2.logText(), "enhancedChance=0 raidSize=100 raidGrowth=false")
end)

T.finish("test_flow_enhanced")
