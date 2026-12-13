-- test_flow_enhanced: the enhanced raid (config.enhancedChance, raidSizeMax, raidGrowth): more raiders per wave, rolled once per raid,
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

T.test("EN no enhanced raid: chance 0 (the tests' config) at up to +100%, a boss-less raid keeps the game's count, no draw, no line, the array untouched", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(NOBOSS .. "\ncfg.raidSizeMax = 100\ncfg.raidGrowth = true") })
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
    local h = M.boot({ world = w, config = cfgSource(NOBOSS .. "\ncfg.enhancedChance = 0.15\ncfg.raidSizeMax = 100") })
    local c = M.script({ case[1], 0.999, 0.01 })   -- the roll, then the size (+100%); a later draw would say yes: the answer is the first one
    local inc, seen, counts = lists(h, w, { M.crowd(5), M.crowd(7), M.crowd(9) })
    T.eq(c.calls, case[2] == "yes" and 2 or 1, "one draw for the raid (and one for its size when it is enhanced), not one per wave")
    local lines = h.linesWith("enhanced raid")
    T.eq(#lines, case[2] == "yes" and 2 or 1); T.contains(lines[1], string.format("enhanced raid: roll %.2f against 15%%: %s", case[1], case[2]))
    if case[2] == "yes" then
      T.contains(lines[2], "enhanced raid: size +100% (up to +100%)")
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
  local h = M.boot({ world = w, config = cfgSource(NOBOSS .. "\ncfg.enhancedChance = 1.0\ncfg.raidSizeMax = 100") })
  local c = M.script({ 0.999 })
  local _, seen = lists(h, w, { M.crowd(5), M.crowd(7) })
  T.eq(#seen[1], 10); T.eq(#seen[2], 14); T.eq(c.calls, 1, "a certain chance draws nothing for the roll: the one draw is the size")
  T.eq(#h.linesWith("enhanced raid: roll n/a against 100%: yes"), 1)
  local w2 = world()
  local h2 = M.boot({ world = w2, config = cfgSource(NOBOSS .. "\ncfg.enhancedChance = 0.5\ncfg.raidSizeMax = 100") })
  M.script({ 0.5 })
  local _, seen2 = lists(h2, w2, { M.crowd(5) })
  T.eq(#seen2[1], 5, "0.50 is not below 50%")
end)

T.test("EN an enhanced raid at +100%: each wave doubled from the game's own members, copies in turn from the first, MemberCount written and read back", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(NOBOSS .. "\ncfg.enhancedChance = 1.0\ncfg.raidSizeMax = 100") })
  M.script({ 0.999 })
  local inc, seen, counts = lists(h, w, { MIXED, { { "Male_Ninja01", 12 }, { "Male_Ninja02", 14 } }, { { "Female_Ninja01", 40 } } })
  T.eq(table.concat(seen[1], " "), "Male_Ninja01/10/no Male_Ninja02/20/no Female_Ninja01/30/no Male_Ninja01/10/no Male_Ninja02/20/no Female_Ninja01/30/no")
  T.eq(table.concat(seen[2], " "), "Male_Ninja01/12/no Male_Ninja02/14/no Male_Ninja01/12/no Male_Ninja02/14/no")
  T.eq(table.concat(seen[3], " "), "Female_Ninja01/40/no Female_Ninja01/40/no")
  T.eq(counts[1], 6); T.eq(counts[2], 4); T.eq(counts[3], 2)
  T.eq(#h.linesWith("raid size: wave 1 grew from 3 to 6 members (size +100%, growth off), MemberCount 6"), 1)
  T.eq(#h.linesWith("raid size: wave 2 grew from 2 to 4 members"), 1); T.eq(#h.linesWith("raid size: wave 3 grew from 1 to 2 members"), 1)
  T.notContains(h.logText(), "NOT")
  -- +150%: 3 x 2.5 = 7.5 rounds to 8, the copies cycle (slots 1, 2, 3, 1, 2)
  local w2 = world()
  local h2 = M.boot({ world = w2, config = cfgSource(NOBOSS .. "\ncfg.enhancedChance = 1.0\ncfg.raidSizeMax = 150") })
  M.script({ 0.999 })
  local _, seen2, counts2 = lists(h2, w2, { MIXED })
  T.eq(#seen2[1], 8); T.eq(counts2[1], 8)
  T.eq(seen2[1][7], "Male_Ninja01/10/no"); T.eq(seen2[1][8], "Male_Ninja02/20/no")
  -- raidSizeMax 0 (config.lua only): no raid is enhanced, not even at a certain chance
  local w3 = world()
  local h3 = M.boot({ world = w3, config = cfgSource(NOBOSS .. "\ncfg.enhancedChance = 1.0\ncfg.raidSizeMax = 0") })
  local c3 = M.script({ 0.0 })
  local inc3, seen3 = lists(h3, w3, { MIXED })
  T.eq(#seen3[1], 3); T.eq(h3.arrayGrew(inc3), 0); T.eq(#h3.linesWith("raid size"), 0); T.eq(#h3.linesWith("enhanced raid"), 0); T.eq(c3.calls, 0)
end)

T.test("EN growth with the raid's level: x1 at 20, 1.5 at 35, 2 at 50, 3 from 80; the average of the game's members; the cap of 40 is said", function()
  local function run(level, max, growth, n)
    local w = world()
    local h = M.boot({ world = w, config = cfgSource(NOBOSS .. "\ncfg.enhancedChance = 1.0\ncfg.raidSizeMax = " .. max .. "\ncfg.raidGrowth = " .. tostring(growth)) })
    M.script({ 0.999 })   -- the size: the most, +100% (m 2) at max 100
    local inc, seen, counts = lists(h, w, { M.crowd(n or 6, nil, level) })
    return #seen[1], counts[1], h
  end
  T.eq((run(20, 100, true)), 12); T.eq((run(35, 100, true)), 18); T.eq((run(50, 100, true)), 24); T.eq((run(80, 100, true)), 36); T.eq((run(120, 100, true)), 36)
  T.eq((run(50, 100, false)), 12, "growth off: the level does not count")
  local n, mc, h = run(80, 300, true, 9)
  T.eq(n, 40); T.eq(mc, 40)
  T.contains(h.logText(), "raid size: wave 1 capped at 40 members (the game's 9, size +300%, growth x3.00 at level 80)")
  T.contains(h.logText(), "raid size: wave 1 grew from 9 to 40 members (size +300%, growth x3.00 at level 80), MemberCount 40")
  -- the average of mixed levels: 10, 20, 30 -> 20: no growth from the level, only the size (3 x 1.5 = 4.5 -> 5)
  local w = world()
  local hm = M.boot({ world = w, config = cfgSource(NOBOSS .. "\ncfg.enhancedChance = 1.0\ncfg.raidSizeMax = 50\ncfg.raidGrowth = true") })
  local _, seen = lists(hm, w, { MIXED })
  T.eq(#seen[1], 5, "the average level 20 is x1: the size alone")
end)

T.test("EN a tower boss raid is enhanced whatever the chance: from the roll's wave, every wave doubled, the boss in slot 1 of its wave, the goons raised across the grown wave", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. NOGATE .. "\ncfg.raidSizeMax = 100") })   -- enhancedChance 0, chanceStart 1: the boss comes
  local c = M.script({ 0.99 })   -- the size: +100%
  local inc, seen, counts = lists(h, w, { M.crowd(5), M.crowd(7), M.crowd(9) })
  T.eq(c.calls, 1, "one draw: the size")
  T.eq(#seen[1], 10); T.eq(#seen[2], 14); T.eq(#seen[3], 18)
  T.eq(counts[3], 18)
  T.eq(#h.linesWith("enhanced raid: size +100% (up to +100%)"), 1, "rolled once, not per wave")
  T.eq(#h.linesWith("enhanced raid: boss raid"), 1, "said once")
  T.eq(#h.linesWith("enhanced raid: roll"), 0, "a boss raid needs no roll")
  T.eq(seen[3][1], "GYM_MoonQueen/52/no", "the boss still leads its wave")
  for s = 2, 18 do T.eq(seen[3][s], "Male_Ninja01/43/no", "goon " .. s .. " of the grown wave raised to the escort level") end
  T.contains(h.logText(), "goons: 17 of 17 raised to 43")
  T.contains(h.logText(), "the array still holds 18 members")
end)

T.test("EN a boss raid takes no roll: a chance that would say no does not matter; one already enhanced by its roll keeps its single line", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. NOGATE .. "\ncfg.raidSizeMax = 100\ncfg.enhancedChance = 0.15") })
  local c = M.script({ 0.999 })
  local _, seen = lists(h, w, { M.crowd(5), M.crowd(7), M.crowd(9) })
  T.eq(#seen[1], 10); T.eq(#seen[3], 18); T.eq(c.calls, 1, "the boss makes the raid enhanced: no chance draw, only the size")
  T.eq(#h.linesWith("enhanced raid: boss raid"), 1); T.eq(#h.linesWith("enhanced raid: roll"), 0)
  -- a certain chance and the boss in the same raid: the boss roll is known first, so the raid is enhanced as a boss raid, once, with no chance roll
  local w2 = world()
  local h2 = M.boot({ world = w2, config = cfgSource(ALL7 .. "\n" .. NOGATE .. "\ncfg.raidSizeMax = 100\ncfg.enhancedChance = 1.0") })
  M.script({ 0.999 })
  local _, seen2 = lists(h2, w2, { M.crowd(5), M.crowd(7), M.crowd(9) })
  T.eq(#seen2[3], 18); T.eq(#h2.linesWith("enhanced raid"), 2, "the boss roll comes first: its line and its size"); T.eq(#h2.linesWith("enhanced raid: boss raid"), 1); T.eq(#h2.linesWith("enhanced raid: roll"), 0)
  T.eq(seen2[3][1], "GYM_MoonQueen/52/no")
end)

T.test("EN a boss raid whose boss roll is known only at wave 2: wave 1 stays as the game made it, the later waves grow", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. NOGATE .. "\ncfg.raidSizeMax = 100") })
  M.script({ 0.999 })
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

T.test("EN an alpha raid is enhanced whatever the chance: its size is rolled before its alphas (m 2: two alphas, waves 2 and 4), every wave grown, the goons raised across it", function()
  local w = aworld({ { alphas = ALL_BEATEN } })
  local h = aboot(w, "cfg.raidSizeMax = 100")
  local c = M.script({ 0.999, 0.34, 0.34, 0.3, 0.999 })   -- the size (+100%), then the two alphas, then their waves: 2 and 4
  local inc, seen = palRaid(h, w, G4)
  T.eq(c.calls, 5, "the size, then a pick and a wave per alpha, no count roll at x2.00")
  for i = 1, 4 do T.eq(#seen[i], 2 * (4 + i), "wave " .. i .. " doubled") end
  T.eq(seen[2][1], F.TWO, "the first alpha leads wave 2"); T.eq(seen[4][1], F.TWO, "the last alpha leads wave 4")
  for s = 2, #seen[4] do T.eq(seen[4][s], "LizardMan/52/no", "goon " .. s .. " raised") end
  T.eq(seen[3][1], "LizardMan/20/no", "no alpha in wave 3, a grown wave of the game's Pals")
  T.eq(#h.linesWith("enhanced raid: boss raid"), 1)
  T.contains(h.logText(), "enhanced raid: size +100% (up to +100%)")
  T.contains(h.logText(), "alpha count: size x2.00, growth off -> 2 alpha(s)")
  T.contains(h.logText(), "goons: 15 of 15 raised to 52")
  -- a raid of Pals with no alpha hit and chance 0: the game's own count
  local w2 = aworld({ { alphas = {} } })
  local h2 = aboot(w2, "cfg.raidSizeMax = 100\ncfg.alphaChance = 0.0")
  local inc2, seen2 = palRaid(h2, w2, G4)
  for i = 1, 4 do T.eq(#seen2[i], 4 + i) end
  T.eq(h2.arrayGrew(inc2), 0)
end)

T.test("EN a random-boss raid that is enhanced: the boss clan's kinds spread over the grown wave, the boss in slot 1, the goons raised across it, the loot on its death", function()
  local w = F.lworld()
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. NOGATE .. "\n" .. F.RANDOM .. "\ncfg.enhancedChance = 1.0\ncfg.raidSizeMax = 50") })
  local c = M.script({ 0.0 })   -- the boss: the first eligible one (Victor, the Labman); the size: +50% (m 1.5, the only value up to +50%)
  local G3 = "Invader_Group_NPC_Grade3_Labman"
  local inc, seen = F.playAnnounced(h, w, NINJA, { 4, 6, 8 }, "Male_Ninja01", 39)
  T.eq(c.calls, 2, "the boss draw and the size: a certain chance draws nothing")
  T.eq(#seen[1], 6); T.eq(#seen[2], 9); T.eq(#seen[3], 12, "the game's 4, 6 and 8 grown by x1.5")
  T.eq(memberCountOf(inc), 12)
  local function turnedOver(wave, n, level)   -- the boss clan's kinds laid over the n slots of the grown wave, in turn
    local flat = {}
    for _, r in ipairs(M.invaderRows) do
      if r[2] == G3 and r[3] == wave then for _, k in ipairs(r[4]) do for _ = 1, k[3] do flat[#flat + 1] = k[1] .. "/" .. level .. "/" .. k[2] end end end
    end
    local out = {}
    for i = 1, n do out[i] = flat[(i - 1) % #flat + 1] end
    return out
  end
  T.eq(table.concat(seen[1], " "), table.concat(turnedOver(1, 6, 39), " "), "wave 1: the Labman's kinds over the six slots")
  T.eq(table.concat(seen[2], " "), table.concat(turnedOver(2, 9, 39), " "), "wave 2: over the nine slots")
  local last = turnedOver(3, 12, 43)   -- the last wave's goons at the escort level
  last[1] = "GYM_BlackGriffon/52/no"
  T.eq(table.concat(seen[3], " "), table.concat(last, " "), "wave 3: the boss in slot 1, Labman goons raised across all twelve slots")
  T.contains(h.logText(), "goons: 11 of 11 raised to 43")
  T.eq(#h.linesWith("raid turned to Labman"), 3)
  T.contains(h.logText(), "raid turned to Labman: wave 3, 12 members from " .. G3 .. " wave 3")
  T.eq(#h.linesWith("enhanced raid: boss raid"), 1)
  h.dead(inc, "GYM_BlackGriffon"); M.runOnce()
  T.eq(#h.linesWith("loot granted"), 1, "the death of the boss still pays its loot, once")
  T.contains(h.logText(), "loot granted: bracket 50 (boss level 52")
end)

T.test("EN a negotiator's visit never rolls and never grows", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. NOGATE .. "\ncfg.enhancedChance = 1.0\ncfg.raidSizeMax = 300") })
  local v = w.newIncident({ row = NINJA, members = { { "U_Negotiator", 10 } }, invaderType = 2 })
  local c = M.script({ 0.0 })
  h.wave(v)
  T.eq(#h.members(v), 1); T.eq(h.members(v)[1], "U_Negotiator/10/no"); T.eq(h.arrayGrew(v), 0)
  T.eq(#h.linesWith("enhanced raid"), 0); T.eq(c.calls, 0); T.eq(#h.linesWith("raid size"), 0)
end)

T.test("EN the settings of a world: its chance, size and growth reach the raid (a world with them, and a world without takes config.lua's)", function()
  local ini = iniOf(WORLD_ID, { "enhancedChancePercent=100", "raidSizeMaxPercent=200", "raidGrowth=0" })
  local w = withWorld(world(), WORLD_ID)
  local h = M.boot({ world = w, config = cfgSource(NOBOSS .. "\ncfg.raidSizeMax = 100"), prepare = writeIni(ini) })   -- the tests pin config.lua's 0, which no world overrides
  M.script({ 0.999 })
  local _, seen = lists(h, w, { M.crowd(4) })
  T.eq(#seen[1], 12, "the world's up to +200% (the most, at the default draw) at a certain chance")
  T.contains(h.logText(), "enhanced raid chance 100%, enhanced raid size up to +200%, enhanced raid grows with the base Off")
  local w2 = withWorld(world(), "FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF")
  local h2 = M.boot({ world = w2, config = cfgSource(NOBOSS), prepare = writeIni(ini) })
  local _, seen2 = lists(h2, w2, { M.crowd(4) })
  T.eq(#seen2[1], 4, "another world: config.lua's chance 0")
  T.contains(h2.logText(), "enhancedChance=0 raidSizeMax=0 raidGrowth=false")
  -- config.lua's raidSizeMax of 0 (no raid is enhanced) wins in a world that has a section of its own, even at a certain chance
  local w3 = withWorld(world(), WORLD_ID)
  local h3 = M.boot({ world = w3, config = cfgSource(NOBOSS), prepare = writeIni(ini) })
  local c3 = M.script({ 0.999 })
  local inc3, seen3 = lists(h3, w3, { M.crowd(4), M.crowd(5) })
  T.eq(#seen3[1], 4); T.eq(#seen3[2], 5); T.eq(h3.arrayGrew(inc3), 0); T.eq(c3.calls, 0, "no roll, no size")
  T.contains(h3.logText(), "world settings: this world has its own")
end)

T.test("EN a raid whose bodies are gone at wave 2 (an empty handle list) is still one raid: counted once, one chance roll, the size kept; a boss raid too", function()
  -- a plain raid (a faction with no boss), the chance in between: the roll says yes once, the size is rolled once
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. NOGATE .. "\ncfg.enhancedChance = 0.5\ncfg.raidSizeMax = 100") })
  local c = M.script({ 0.2, 0.999, 0.01, 0.01 })   -- the roll, the size (+100%); a second roll would draw again
  local inc = announced(h, w, rowOf(w, "Invader_Group_NPC_Grade3_Sorajima"), M.crowd(3))
  h.wave(inc); T.eq(#h.members(inc), 6)
  M.refill(inc, M.crowd(4), { handles = 0 }); h.wave(inc)
  T.eq(#h.members(inc), 8, "wave 2 keeps wave 1's size (x2)")
  M.refill(inc, M.crowd(5), { handles = 0 }); h.wave(inc)
  T.eq(#h.members(inc), 10)
  T.eq(c.calls, 2, "one chance roll and one size roll for the raid")
  T.eq(#h.linesWith("enhanced raid: roll"), 1); T.eq(#h.linesWith("raid counted (no boss for its faction)"), 1, "counted once for its clan")
  T.eq(#h.linesWith("older record"), 0, "no record was dropped")
  -- a boss raid: the same, one record, the boss at its last wave
  local w2 = world()
  local h2 = M.boot({ world = w2, config = cfgSource(ALL7 .. "\n" .. NOGATE .. "\ncfg.raidSizeMax = 100") })
  local c2 = M.script({ 0.99 })
  local inc2 = announced(h2, w2, NINJA, M.crowd(5))
  h2.wave(inc2)
  M.refill(inc2, M.crowd(7), { handles = 0 }); h2.wave(inc2)
  M.refill(inc2, M.crowd(9), { handles = 0 }); h2.wave(inc2)
  T.eq(#h2.members(inc2), 18); T.eq(h2.members(inc2)[1], "GYM_MoonQueen/52/no")
  T.eq(#h2.linesWith("older record"), 0); T.eq(c2.calls, 1, "one size roll")
  T.contains(h2.logText(), "wave 3/3")
end)

T.test("EN a world's own enhanced values reach a plain raid when no boss and no alpha can come (no boss switched on, alphas off)", function()
  local none = "cfg.bosses = {}\ncfg.alphas = false\n" .. NOGATE
  local ini = iniOf(WORLD_ID, { "enhancedChancePercent=100", "raidSizeMaxPercent=200", "raidGrowth=0" })
  local w = withWorld(world(), WORLD_ID)
  local h = M.boot({ world = w, config = cfgSource(none .. "\ncfg.raidSizeMax = 100"), prepare = writeIni(ini) })
  M.script({ 0.999 })
  local _, seen = lists(h, w, { M.crowd(4), M.crowd(5) })
  T.eq(#seen[1], 12, "the world's up to +200% at a certain chance, not config.lua's chance 0")
  T.eq(#seen[2], 15, "kept for the next wave")
  T.eq(#h.linesWith("world settings: this world has its own"), 1)
  -- another world takes config.lua's: the game's own count
  local w2 = withWorld(world(), "FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF")
  local h2 = M.boot({ world = w2, config = cfgSource(none), prepare = writeIni(ini) })
  local _, seen2 = lists(h2, w2, { M.crowd(4) })
  T.eq(#seen2[1], 4)
end)

T.test("EN the size is rolled once per raid: +50% at the floor, the maximum honoured, kept for every wave, one line", function()
  local function run(max, draws)
    local w = world()
    local h = M.boot({ world = w, config = cfgSource(NOBOSS .. "\ncfg.enhancedChance = 1.0\ncfg.raidSizeMax = " .. max) })
    local c = M.script(draws)   -- a chance of 1 draws nothing: the first draw is the size, a later one would change it
    local _, seen = lists(h, w, { M.crowd(6), M.crowd(8), M.crowd(10) })
    return h, seen, c
  end
  local h, seen, c = run(300, { 0.0, 0.999, 0.999 })
  T.eq(c.calls, 1, "one draw for the raid, not one per wave")
  T.eq(#seen[1], 9); T.eq(#seen[2], 12); T.eq(#seen[3], 15, "x1.5 on every wave: the floor kept")
  T.eq(#h.linesWith("enhanced raid: size +50% (up to +300%)"), 1)
  h, seen = run(300, { 0.999, 0.0, 0.0 })
  T.eq(#seen[1], 24); T.eq(#seen[2], 32); T.eq(#seen[3], 40, "x4: +300%, the cap of 40 at wave 3"); T.eq(#h.linesWith("enhanced raid: size +300% (up to +300%)"), 1)
  h, seen = run(50, { 0.999 })
  T.eq(#seen[1], 9, "a maximum of +50% is always +50%"); T.contains(h.logText(), "enhanced raid: size +50% (up to +50%)")
  h, seen = run(100, { 0.5 })
  T.eq(#seen[1], 11, "the middle of +50..+100 is +75%: 6 x 1.75 = 10.5"); T.contains(h.logText(), "enhanced raid: size +75% (up to +100%)")
end)

T.test("EN every raid is eligible: a raid of Pals with no alphas and a faction with no boss roll once and grow at chance 1, never at chance 0; the boss logic is as it was", function()
  for _, case in ipairs({ { "alphas off", "cfg.alphas = false" }, { "alpha chance 0", "cfg.alphaChance = 0.0" } }) do
    local w = aworld()
    local h = aboot(w, case[2] .. "\ncfg.enhancedChance = 1.0\ncfg.raidSizeMax = 100")
    M.script({ 0.999 })
    local inc, seen = palRaid(h, w, F.G3)
    for i = 1, 3 do T.eq(#seen[i], 2 * (4 + i), case[1] .. ": wave " .. i .. " doubled") end
    T.eq(#h.linesWith("raid size: wave"), 3); T.eq(#h.linesWith("alpha chosen"), 0); T.eq(F.bossWrites(), 0, "no boss")
    T.contains(h.logText(), "raid counted (a raid of Pals)")
    T.eq(#h.linesWith("raid counted (a raid of Pals)"), 1, "counted once, not at every wave")
    local w0 = aworld()
    local h0 = aboot(w0, case[2] .. "\ncfg.enhancedChance = 0.0\ncfg.raidSizeMax = 100")
    local c0 = M.script({ 0.0 })
    local inc0, seen0 = palRaid(h0, w0, F.G3)
    for i = 1, 3 do T.eq(#seen0[i], 4 + i) end
    T.eq(h0.arrayGrew(inc0), 0); T.eq(c0.calls, 0); T.eq(#h0.linesWith("raid size"), 0)
    T.contains(h0.logText(), "raid counted (a raid of Pals)")
  end
  -- a faction with no boss (Sorajima), three waves of the game's own count
  local function sorajima(extra, draws)
    local w = world()
    local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. NOGATE .. "\n" .. extra) })
    M.script(draws or { 0.999 })
    local inc = announced(h, w, rowOf(w, "Invader_Group_NPC_Grade1_Sorajima"), M.crowd(3))
    local seen = {}
    for i, n in ipairs({ 3, 4, 5 }) do
      if i > 1 then M.refill(inc, M.crowd(n)) end
      h.wave(inc); seen[i] = h.members(inc)
    end
    return h, inc, seen
  end
  local h, _, seen = sorajima("cfg.enhancedChance = 1.0\ncfg.raidSizeMax = 100")
  T.contains(h.logText(), "no boss for faction Sorajima")
  T.eq(#seen[1], 6); T.eq(#seen[2], 8); T.eq(#seen[3], 10); T.eq(#h.linesWith("raid counted (no boss for its faction)"), 1)
  local h2, inc2, seen2 = sorajima("cfg.enhancedChance = 0.0\ncfg.raidSizeMax = 100")
  T.eq(#seen2[1], 3); T.eq(#seen2[3], 5); T.eq(h2.arrayGrew(inc2), 0); T.eq(#h2.linesWith("enhanced raid"), 0)
  T.contains(h2.logText(), "raid counted (no boss for its faction)")
  -- the roll at a chance in between: once for the raid, at its first wave
  local w3 = world()
  local h3 = M.boot({ world = w3, config = cfgSource(ALL7 .. "\n" .. NOGATE .. "\ncfg.enhancedChance = 0.5\ncfg.raidSizeMax = 100") })
  local c3 = M.script({ 0.2, 0.999, 0.01 })
  local inc3 = announced(h3, w3, rowOf(w3, "Invader_Group_NPC_Grade1_Sorajima"), M.crowd(3))
  h3.wave(inc3); M.refill(inc3, M.crowd(3)); h3.wave(inc3)
  T.eq(c3.calls, 2, "the roll and the size, once"); T.eq(#h3.members(inc3), 6)
  T.contains(h3.logText(), "enhanced raid: roll 0.20 against 50%: yes")
  -- a negotiator's visit is still never touched
  local v = w3.newIncident({ row = rowOf(w3, "Invader_Group_NPC_Grade1_Sorajima"), members = { { "U_Negotiator", 10 } }, invaderType = 2 })
  h3.wave(v); T.eq(#h3.members(v), 1)
end)

T.test("EN the alphas follow the size and the growth: m 2 at x1.5 from the wave's level brings 3, drawn after the size, the wave grown to match", function()
  local w = aworld()
  local h = aboot(w, "cfg.raidSizeMax = 100\ncfg.raidGrowth = true")
  local c = M.script({ 0.999, 0.34, 0.0, 0.5, 0.3, 0.6, 0.999 })   -- the size, then three alphas, then their waves: 2, 3, 4
  local _, seen = F.playAnnounced(h, w, rowOf(w, F.G4), { 5, 6, 7, 8 }, "LizardMan", 35)
  T.eq(c.calls, 7, "the size first, then a pick and a wave per alpha")
  T.contains(h.logText(), "alpha count: size x2.00, growth x1.50 at level 35 -> 3 alpha(s)")
  T.eq(#seen[1], 15); T.eq(#seen[4], 24)
  T.eq(seen[1][1], "LizardMan/35/no"); T.eq(seen[2][1], "BOSS_AlphaTwo/52/no"); T.eq(seen[3][1], "BOSS_AlphaOne/52/no"); T.eq(seen[4][1], "BOSS_AlphaFour/52/no")
  T.contains(h.logText(), "alphas chosen: 3 among 4: ")
  T.contains(h.logText(), "alpha plan: 3 alpha(s) at waves 2, 3, 4 (of waves 1..4)")
  local li, lc, ls = nil, nil, nil
  for i, l in ipairs(h.linesWith("")) do
    if not li and l:find("enhanced raid: size", 1, true) then li = i end
    if not lc and l:find("alpha count", 1, true) then lc = i end
    if not ls and l:find("alphas chosen", 1, true) then ls = i end
  end
  T.truthy(li and lc and ls and li < lc and lc < ls, "the size line, then the count, then the choice")
end)

-- ================================================================ enhancedBoss = false (PK, 2026-12-13): a boss raid rolls like any raid

local OFF_NOTE = " (boss raids roll like any raid: enhancedBoss off)"
local TOWER_OFF = "\ncfg.raidSizeMax = 100\ncfg.enhancedChance = 0.15\ncfg.enhancedBoss = false"

T.test("EN enhancedBoss off, a tower boss raid rolls the chance once like any raid: a yes grows every wave, the boss still leads, the note is on the roll line", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. NOGATE .. TOWER_OFF) })
  local c = M.script({ 0.10, 0.999 })   -- the roll (yes at 15%), then the size (+100%)
  local _, seen, counts = lists(h, w, { M.crowd(5), M.crowd(7), M.crowd(9) })
  T.eq(c.calls, 2, "one roll and one size for the whole raid")
  T.eq(#seen[1], 10); T.eq(#seen[2], 14); T.eq(#seen[3], 18); T.eq(counts[3], 18)
  T.eq(#h.linesWith("enhanced raid: roll 0.10 against 15%: yes" .. OFF_NOTE), 1, "the roll line, with the note, once")
  T.eq(#h.linesWith("enhanced raid: roll"), 1); T.eq(#h.linesWith("enhancedBoss off"), 1)
  T.eq(#h.linesWith("enhanced raid: boss raid"), 0, "not forced")
  T.eq(#h.linesWith("enhanced raid: size +100% (up to +100%)"), 1)
  T.eq(seen[3][1], "GYM_MoonQueen/52/no", "the tower boss still leads its wave, never multiplied")
  local bosses = 0
  for _, name in ipairs(seen[3]) do if name:find("GYM_MoonQueen", 1, true) then bosses = bosses + 1 end end
  T.eq(bosses, 1, "one boss in the grown wave")
end)

T.test("EN enhancedBoss off, a tower boss raid whose roll says no: the game's own waves, the boss placed, one roll line, no size line", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. NOGATE .. TOWER_OFF) })
  local c = M.script({ 0.5 })
  local inc, seen = lists(h, w, { M.crowd(5), M.crowd(7), M.crowd(9) })
  T.eq(c.calls, 1, "the roll only")
  T.eq(#seen[1], 5); T.eq(#seen[2], 7); T.eq(#seen[3], 9); T.eq(h.arrayGrew(inc), 0); T.eq(#h.linesWith("raid size"), 0)
  T.eq(#h.linesWith("enhanced raid: roll 0.50 against 15%: no" .. OFF_NOTE), 1); T.eq(#h.linesWith("enhanced raid"), 1)
  T.eq(seen[3][1], "GYM_MoonQueen/52/no", "the boss is placed all the same")
  -- a chance of 0 makes no roll and no line: the boss raid is simply not enhanced
  local w2 = world()
  local h2 = M.boot({ world = w2, config = cfgSource(ALL7 .. "\n" .. NOGATE .. "\ncfg.raidSizeMax = 100\ncfg.enhancedBoss = false") })
  local c2 = M.script({ 0.0 })
  local inc2, seen2 = lists(h2, w2, { M.crowd(5), M.crowd(7), M.crowd(9) })
  T.eq(c2.calls, 0); T.eq(#seen2[3], 9); T.eq(h2.arrayGrew(inc2), 0); T.eq(#h2.linesWith("enhanced raid"), 0)
  T.eq(seen2[3][1], "GYM_MoonQueen/52/no")
  -- on (config.lua's default, set here in the file too): a boss raid is forced as before, whatever the chance
  local w3 = world()
  local h3 = M.boot({ world = w3, config = cfgSource(ALL7 .. "\n" .. NOGATE .. "\ncfg.raidSizeMax = 100\ncfg.enhancedChance = 0.15\ncfg.enhancedBoss = true") })
  M.script({ 0.999 })
  local _, seen3 = lists(h3, w3, { M.crowd(5) })
  T.eq(#seen3[1], 10); T.eq(#h3.linesWith("enhanced raid: boss raid"), 1); T.eq(#h3.linesWith("enhancedBoss off"), 0)
end)

T.test("EN enhancedBoss off, a raid that rolled at wave 1 before its boss roll said hit keeps that one answer: no second roll, no note", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. NOGATE .. TOWER_OFF) })
  local c = M.script({ 0.9, 0.0 })
  local inc = F.raid(w)
  local real = M.runOnce
  M.runOnce = function() return 0 end
  M.refill(inc, M.crowd(5)); h.wave(inc)
  M.runOnce = real
  M.refill(inc, M.crowd(7)); h.wave(inc)
  M.refill(inc, M.crowd(9)); h.wave(inc)
  T.eq(#h.linesWith("enhanced raid: roll"), 1, "one roll for the raid"); T.contains(h.linesWith("enhanced raid: roll")[1], "0.90 against 15%: no")
  T.notContains(h.logText(), "enhancedBoss off"); T.eq(#h.linesWith("enhanced raid: boss raid"), 0)
  T.eq(#h.members(inc), 9); T.eq(c.calls, 1); T.eq(h.members(inc)[1], "GYM_MoonQueen/52/no")
end)

T.test("EN enhancedBoss off, an alpha raid that is not enhanced counts as x1: one alpha, its wave plan, the game's own waves", function()
  local w = aworld()
  local h = aboot(w, "cfg.raidSizeMax = 100\ncfg.enhancedChance = 0.15\ncfg.enhancedBoss = false")
  local c = M.script({ 0.5, 0.34, 0.3 })   -- the roll (no), the alpha, its wave: 2
  local inc, seen = palRaid(h, w, G4)
  T.eq(c.calls, 3, "the roll, a pick and a wave: no size, no count roll at x1")
  for i = 1, 4 do T.eq(#seen[i], 4 + i, "wave " .. i .. " as the game made it") end
  T.eq(h.arrayGrew(inc), 0)
  T.contains(h.logText(), "enhanced raid: roll 0.50 against 15%: no" .. OFF_NOTE)
  T.eq(#h.linesWith("enhanced raid: roll"), 1); T.eq(#h.linesWith("enhanced raid: boss raid"), 0); T.eq(#h.linesWith("enhanced raid: size"), 0)
  T.contains(h.logText(), "alpha count: size x1.00, growth off -> 1 alpha(s) (at least 1)")
  T.contains(h.logText(), "alpha plan: 1 alpha(s) at waves 2 (of waves 1..4)")
  T.eq(#h.linesWith("alpha chosen"), 1); T.eq(#h.linesWith("alphas placed"), 1)
  T.eq(seen[2][1], F.TWO, "the alpha leads its wave"); T.eq(seen[1][1], "LizardMan/20/no"); T.eq(seen[3][1], "LizardMan/20/no")
  -- the same raid, the roll says yes: it is enhanced by chance, and the alphas follow the size rolled (m 2: two alphas)
  local w2 = aworld()
  local h2 = aboot(w2, "cfg.raidSizeMax = 100\ncfg.enhancedChance = 0.15\ncfg.enhancedBoss = false")
  local c2 = M.script({ 0.10, 0.999, 0.34, 0.34, 0.3, 0.999 })
  local _, seen2 = palRaid(h2, w2, G4)
  T.eq(c2.calls, 6)
  for i = 1, 4 do T.eq(#seen2[i], 2 * (4 + i)) end
  T.contains(h2.logText(), "enhanced raid: roll 0.10 against 15%: yes" .. OFF_NOTE)
  T.contains(h2.logText(), "alpha count: size x2.00, growth off -> 2 alpha(s)")
  T.eq(#h2.linesWith("enhanced raid: roll"), 1)
  -- the roll comes before the size and the size before the alphas
  local ir, is, ic
  for i, l in ipairs(h2.linesWith("")) do
    if not ir and l:find("enhanced raid: roll", 1, true) then ir = i end
    if not is and l:find("enhanced raid: size", 1, true) then is = i end
    if not ic and l:find("alpha count", 1, true) then ic = i end
  end
  T.truthy(ir and is and ic and ir < is and is < ic, "the roll, the size, then the count")
end)

T.test("EN enhancedBoss off and raidGrowth on, an alpha raid that is not enhanced still brings one alpha: the growth counts only for an enhanced raid", function()
  local w = aworld()
  local h = aboot(w, "cfg.raidSizeMax = 100\ncfg.raidGrowth = true\ncfg.enhancedChance = 0.15\ncfg.enhancedBoss = false")
  local c = M.script({ 0.5, 0.34, 0.3 })   -- the roll (no), the alpha, its wave: 2
  local inc, seen = F.playAnnounced(h, w, rowOf(w, F.G4), { 5, 6, 7, 8 }, "LizardMan", 80)
  T.eq(c.calls, 3, "the roll, a pick and a wave: no count roll at x1")
  T.eq(h.arrayGrew(inc), 0)
  T.contains(h.logText(), "alpha count: size x1.00, growth x1.00 (not enhanced) -> 1 alpha(s) (at least 1)")
  T.eq(#h.linesWith("alpha chosen"), 1)
end)

T.test("EN enhancedBoss off, the negotiator's rule A: the foreseen alphas roll the chance once, then follow the size (1 alpha when it says no)", function()
  local function stand(h, v) h.init(v); h.wave(v); for _ = 1, 6 do M.runOnce() end end
  local w = aworld()
  local h = aboot(w, "cfg.alphaChance = 0.01\ncfg.raidSizeMax = 100\ncfg.enhancedChance = 0.15\ncfg.enhancedBoss = false")
  stand(h, w.newVisitor({ cost = 5000 }))
  local c = M.script({ 0.5, 0.34, 0.3 })
  local inc, seen = palRaid(h, w, G4)
  T.contains(h.logText(), "the roll made when the negotiator came says boss (alphas: this raid is of Pals)")
  T.eq(c.calls, 3); T.eq(h.arrayGrew(inc), 0)
  for i = 1, 4 do T.eq(#seen[i], 4 + i) end
  T.eq(#h.linesWith("enhanced raid: roll 0.50 against 15%: no" .. OFF_NOTE), 1); T.eq(#h.linesWith("enhanced raid"), 1)
  T.contains(h.logText(), "alpha count: size x1.00, growth off -> 1 alpha(s) (at least 1)")
  T.eq(#h.linesWith("boss AFTER write"), 1)
  -- a yes: the size is rolled, the alphas follow it
  local w2 = aworld()
  local h2 = aboot(w2, "cfg.alphaChance = 0.01\ncfg.raidSizeMax = 300\ncfg.enhancedChance = 0.15\ncfg.enhancedBoss = false")
  stand(h2, w2.newVisitor({ cost = 5000 }))
  M.script({ 0.01, 0.999, 0.34, 0.0, 0.99, 0.6, 0.0, 0.3, 0.6, 0.999 })
  local _, seen2 = palRaid(h2, w2, G4)
  T.contains(h2.logText(), "alpha count: size x4.00, growth off -> 4 alpha(s)")
  T.eq(#h2.linesWith("boss AFTER write"), 4)
  for i = 1, 4 do T.eq(#seen2[i], 4 * (4 + i)) end
end)

T.test("EN the World Settings row Enhanced boss raids: a world's own Off reaches the raid; a world without the key reads On", function()
  local ini = iniOf(WORLD_ID, { "enhancedChancePercent=100", "raidSizeMaxPercent=100", "raidGrowth=0", "enhancedBoss=0" })
  local w = withWorld(world(), WORLD_ID)
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. NOGATE .. "\ncfg.raidSizeMax = 100"), prepare = writeIni(ini) })
  M.script({ 0.999 })
  local _, seen = lists(h, w, { M.crowd(5) })
  T.eq(#seen[1], 10, "certain chance: grown by the roll")
  T.contains(h.logText(), "enhanced boss raids Off, raiders fight back")
  T.contains(h.logText(), "enhanced raid: roll n/a against 100%: yes" .. OFF_NOTE)
  T.eq(#h.linesWith("enhanced raid: boss raid"), 0)
  local ini2 = iniOf(WORLD_ID, { "enhancedChancePercent=0", "raidSizeMaxPercent=100" })   -- an older file: no enhancedBoss key
  local w2 = withWorld(world(), WORLD_ID)
  local h2 = M.boot({ world = w2, config = cfgSource(ALL7 .. "\n" .. NOGATE .. "\ncfg.raidSizeMax = 100"), prepare = writeIni(ini2) })
  M.script({ 0.999 })
  local _, seen2 = lists(h2, w2, { M.crowd(5) })
  T.eq(#seen2[1], 10, "On: the boss raid is enhanced whatever the chance (0%)")
  T.contains(h2.logText(), "enhanced boss raids On, raiders fight back"); T.eq(#h2.linesWith("enhanced raid: boss raid"), 1)
end)

T.finish("test_flow_enhanced")
