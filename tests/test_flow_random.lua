-- test_flow_random: the random boss mode.
-- Needs REPRISAL_MOD and REPRISAL_TEST_TMP. Run under lua5.4 and lua. The shared setup is in flow_lib.lua.
local here = debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*)/[^/]*$") or "."
package.path = here .. "/?.lua;" .. package.path
local T = require("lib")
local M = require("mock")
local mod = assert(os.getenv("REPRISAL_MOD"), "REPRISAL_MOD not set")
local F = require("flow_lib")
local cfgSource, rowOf, world, ALL7, NOGATE, NINJA = F.cfgSource, F.rowOf, F.world, F.ALL7, F.NOGATE, F.NINJA
local raid, bossWrites, play3, announced, ITEMS, gworld = F.raid, F.bossWrites, F.play3, F.announced, F.ITEMS, F.gworld
local allNinja, announceWorld, RANDOM, playAnnounced, G3 = F.allNinja, F.announceWorld, F.RANDOM, F.playAnnounced, F.G3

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
  T.contains(h.logText(), "raid not eligible: no boss qualifies (GYM_BlackGriffon: tower not beaten; GYM_ElecPanda: tower not beaten;")
  T.contains(h.logText(), "GYM_ThunderDragonMan: tower not beaten): no roll")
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
  local last = turned(G3, 3, levelsOf(9, 43))   -- the last wave's goons at your level, 43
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
  T.eq(s2[3][2], turned("Invader_Group_NPC_Grade3_Labman", 3, levelsOf(9, 43))[2], "the last wave's goons are raised to your level")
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
  -- a fire after the last wave with an empty list: only the title row tells it from the first wave of a new raid (the tracker restarts
  -- a record whose last wave is played)
  M.refill(inc, M.crowd(9, "Male_Ninja01", 39), { handles = 0 }); h.wave(inc)
  T.eq(#h.linesWith("older record under this raid's key was dropped"), 0, "no new raid")
  T.eq(#h.linesWith("its row is our title row: the same raid goes on"), 3, "said at waves 2, 3 and the fire after the last")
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
  T.eq(seen[3][2], "Male_Ninja01/43/no", "its own goon, raised to your level")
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
  T.eq(h.members(inc)[2], "Male_Ninja01/43/no")
  T.eq(#h.linesWith("raid NOT turned to Labman"), 1, "said once for the raid")
  T.contains(h.logText(), "raid NOT turned to Labman: Invader_Group_NPC_Grade3_Labman has no member rows (the members stay, the boss still comes)")
  T.eq(#h.linesWith("raid turned to"), 0)
  T.contains(h.logText(), "goons: 8 of 8 raised to 43"); T.contains(h.logText(), "boss placed")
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
  T.contains(h2.logText(), "raid members read: ", "the member tables are read in faction mode too: a world can switch to Random at run time")
  T.contains(h.logText(), "raid members read: ")
  -- faction mode: a Sorajima raid is only counted, a Ninja raid gets Saya and keeps its own goons, no random line anywhere
  local w3 = world()
  local h3 = M.boot({ world = w3, config = cfgSource("cfg.bossChoice = 'faction'") })
  local s = w3.newIncident({ row = rowOf(w3, "Invader_Group_NPC_Grade1_Sorajima"), members = M.crowd(3) })
  h3.wave(s)
  T.contains(h3.logText(), "raid ignored: no boss for faction Sorajima")
  local inc = raid(w3); play3(h3, inc)
  T.eq(h3.members(inc)[1], "GYM_MoonQueen/52/no")
  for i = 2, 9 do T.eq(h3.members(inc)[i], "Male_Ninja01/43/no", "its own goons, at your level") end
  T.eq(#h3.linesWith("boss chosen"), 0); T.eq(#h3.linesWith("raid turned"), 0)
  -- the shipped file asks for the faction (regional) mode (PK, 2026-12-05: "Regional default")
  local f = assert(io.open(mod .. "/config.lua", "r")); local text = f:read("a"); f:close()
  T.contains(text:gsub("%-%-[^\n]*", ""), 'bossChoice = "faction"')
end)

T.finish("test_flow_random")
