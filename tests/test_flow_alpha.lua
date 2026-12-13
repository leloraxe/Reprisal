-- test_flow_alpha: alpha bosses of a raid of Pals.
-- Needs REPRISAL_MOD and REPRISAL_TEST_TMP. Run under lua5.4 and lua. The shared setup is in flow_lib.lua.
local here = debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*)/[^/]*$") or "."
package.path = here .. "/?.lua;" .. package.path
local T = require("lib")
local M = require("mock")
local mod = assert(os.getenv("REPRISAL_MOD"), "REPRISAL_MOD not set")
local F = require("flow_lib")
local rowOf, world, ALL7, NOGATE, NINJA, bossWrites = F.rowOf, F.world, F.ALL7, F.NOGATE, F.NINJA, F.bossWrites
local announced, ITEMS, chanceLines, isBoss, RANDOM, ALPHA_IDS = F.announced, F.ITEMS, F.chanceLines, F.isBoss, F.RANDOM, F.ALPHA_IDS
local ALL_BEATEN, G1, G2, G3, G4, G5 = F.ALL_BEATEN, F.G1, F.G2, F.G3, F.G4, F.G5
local aworld, aboot, waveTotal, palRaid, TWO = F.aworld, F.aboot, F.waveTotal, F.palRaid, F.TWO

-- regional alphas (PK, 2026-12-05: "of course" to "only alphas of the base's region come" by default; random = any region)
local REGION_LUA = [[return {
  { id = "BOSS_AlphaOne",   name = "Alpha One",   level = 30, spawner = "sp_one",   region = "Basic" },
  { id = "BOSS_AlphaTwo",   name = "Alpha Two",   level = 40, spawner = "sp_shared", region = "Snow" },
  { id = "BOSS_AlphaThree", name = "Alpha Three", level = 45, spawner = "sp_three" },
}]]

T.test("AB regions: any region by default; with alphasAnyRegion false, only the raid's own region in faction mode, any in random mode", function()
  local all = { sp_one = true, sp_shared = true, sp_three = true }
  local function run(extra)
    local w = aworld({ { alphas = all } })
    local h = aboot(w, extra, { alphasLua = REGION_LUA })
    M.script({})   -- every draw 0.999: the last alpha of the list, at the last alpha wave
    local inc = w.newIncident({ row = rowOf(w, G3), members = M.crowd(5) })
    for _ = 1, 3 do M.refill(inc, M.crowd(5)); h.wave(inc) end
    return h, inc
  end
  local h0, inc0 = run("cfg.chanceStart = 1.0")
  T.truthy(h0.members(inc0)[1]:find("^BOSS_Alpha"), "the default (PK, 2026-12-07): any region")
  T.notContains(h0.logText(), "in region")
  local h1, inc1 = run("cfg.chanceStart = 1.0\ncfg.alphasAnyRegion = false")
  T.eq(h1.members(inc1)[1], "BOSS_AlphaOne/52/no", "faction mode: only the Basic alpha")
  T.contains(h1.logText(), "1 of 3 alpha(s) qualify at alpha level 52 in region Basic")
  local w2 = aworld({ { alphas = { sp_shared = true, sp_three = true } } })
  local h2 = aboot(w2, "cfg.chanceStart = 1.0\ncfg.alphasAnyRegion = false", { alphasLua = REGION_LUA })
  M.script({})
  local inc2 = w2.newIncident({ row = rowOf(w2, G3), members = M.crowd(5) })
  for _ = 1, 3 do M.refill(inc2, M.crowd(5)); h2.wave(inc2) end
  T.falsy(h2.members(inc2)[1]:find("^BOSS_"), "the clan beat only alphas of other regions: no alpha, a normal raid")
  T.contains(h2.logText(), "no alpha qualifies (alpha level 52: 0 above it, 1 spawner(s) not beaten, 0 gate unreadable, 2 of another region than Basic)")
  local h3, inc3 = run("cfg.chanceStart = 1.0\ncfg.alphasAnyRegion = false\ncfg.bossChoice = 'random'")
  T.contains(h3.logText(), "3 of 3 alpha(s) qualify at alpha level 52")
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
  T.contains(h.logText(), " alphas=true alphaExclude=BOSS_IceNarwhal,BOSS_IceNarwhal_Fire,")
  T.contains(h.logText(), "alpha drop read: 84 of 84 alpha(s) have a drop row")
  T.contains(h.logText(), "start-up finished: hooks registered, tables checked")
  local retries = 0
  for _, t in ipairs(M.once) do if t.ms == 5000 then retries = retries + 1 end end
  T.eq(retries, 0, "everything was ready at the first tick: no retry chain is queued")
  T.notContains(h.logText(), "loaded WITH ERRORS")
end)

T.test("AB start-up: no alpha in the monster table, or alphas = false, or no alphas.lua: a raid of Pals is only counted, as before", function()
  -- no alpha row in the game's table
  local w = aworld(nil, { alphaIds = {} })
  local h = aboot(w, "")
  T.contains(h.logText(), "alphas kept: 0 of 6")
  T.contains(h.logText(), "a raid of Pals is only counted")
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
        for s = 2, #seen[i] do T.eq(seen[i][s], "LizardMan/52/no", group .. " goon " .. s .. " raised to boss - 15, still a Lizardman") end
        T.eq(#seen[i], 4 + i, "the array keeps its length")
      else
        for s = 1, #seen[i] do T.eq(seen[i][s], "LizardMan/20/no", group .. " wave " .. i .. " is the game's own") end
      end
    end
    T.eq(h.arrayGrew(inc), 0)
    T.eq(bossWrites(), 0, "no tower boss in a raid of Pals")
    T.eq(#h.linesWith("alpha raid: BOSS_AlphaTwo (Alpha Two, map level 52, spawner sp_shared) leads wave " .. at .. " of " .. total), 1)
    T.contains(h.logText(), string.format("goons: %d of %d raised to 52 (your level: the players and their strongest Pals), none lowered", 4 + at - 1, 4 + at - 1))
    if total == 5 then
      T.contains(h.logText(), "the group has 5 waves, wave 5 still comes")
      T.contains(h.logText(), "wave 4/5 of " .. G5 .. " (Pals), ALPHA WAVE (the group has 5)")
      T.contains(h.logText(), "wave 5/5 of " .. G5 .. " (Pals), LAST WAVE")
      T.eq(#h.linesWith("boss AFTER write"), 1, "wave 5 writes nothing")
    else
      T.notContains(h.logText(), "still comes")
    end
    T.eq(#h.linesWith("alphas placed"), 1)
  end
end)

T.test("AB several alphas: a size of +300% (x4) brings 4, one per wave of a 4-wave raid, each drawn on its own; one roll, one reset; each death its own loot", function()
  local w, ps = aworld()
  local h = aboot(w, "cfg.raidSizeMax = 300")
  M.script({ 0.999, 0.34, 0.0, 0.99, 0.6, 0.0, 0.3, 0.6, 0.999 })   -- the size first (+300%, x4); each alpha among the four on its own: Two, One, Five, Four; then each one's wave: 1, 2, 3, 4
  local inc, seen = palRaid(h, w, G4)
  local want = { "BOSS_AlphaTwo/52/no", "BOSS_AlphaOne/52/no", "BOSS_AlphaFive/52/no", "BOSS_AlphaFour/52/no" }
  for i = 1, 4 do
    T.eq(seen[i][1], want[i], "wave " .. i)
    for s = 2, #seen[i] do T.eq(seen[i][s], "LizardMan/52/no", "wave " .. i .. " goon " .. s .. " raised to your level") end
    T.eq(#seen[i], 4 * (4 + i), "the wave of the game's own count, four times")
  end
  T.contains(h.logText(), "enhanced raid: size +300% (up to +300%)")
  T.contains(h.logText(), "alpha count: size x4.00, growth off -> 4 alpha(s)")
  T.contains(h.logText(), "alphas chosen: 4 among 4: BOSS_AlphaTwo (Alpha Two), BOSS_AlphaOne (Alpha One), BOSS_AlphaFive (Alpha Five), BOSS_AlphaFour (Alpha Four)")
  T.contains(h.logText(), "alpha plan: 4 alpha(s) at waves 1, 2, 3, 4 (of waves 1..4)")
  T.eq(#h.linesWith("boss AFTER write"), 4)
  T.eq(#h.linesWith("alphas placed"), 1, "said once, and the clan's boss chance is left alone")
  T.eq(#chanceLines(h), 1, "one roll for the raid")
  h.dead(inc, "BOSS_AlphaTwo"); M.runOnce()
  h.dead(inc, "BOSS_AlphaTwo"); M.runOnce()
  T.eq(#h.linesWith("loot granted (alpha)"), 1, "a second death of the same id is no alpha of this raid")
  h.dead(inc, "LizardMan"); M.runOnce()
  for _, id in ipairs({ "BOSS_AlphaOne", "BOSS_AlphaFive", "BOSS_AlphaFour" }) do h.dead(inc, id); M.runOnce() end
  T.eq(#h.linesWith("the alpha died (level 52)"), 4)
  T.eq(#h.linesWith("loot granted (alpha)"), 4, "each alpha its own loot")
  T.truthy(ps[1].counts.PalCrystal_Ex and ps[1].counts.PalCrystal_Ex >= 4 * 3, "four drops")
end)

T.test("AB several alphas: the size sets the count (x1 with no enhancement: one at wave 4; x1.5 and x2: two, waves 2 and 4); the same alpha twice; chance 0: no alphas", function()
  local w = aworld()
  local h = aboot(w, "cfg.raidSizeMax = 0")
  M.script({ 0.34 })                                     -- no size draw: the alpha
  local _, seen = palRaid(h, w, G4)
  T.eq(seen[4][1], "BOSS_AlphaTwo/52/no", "one alpha: wave 4, as always")
  for i = 1, 3 do T.eq(seen[i][1], "LizardMan/20/no") end
  T.eq(#h.linesWith("boss AFTER write"), 1)
  T.contains(h.logText(), "alpha count: size x1.00, growth off -> 1 alpha(s)")
  local w2 = aworld()
  local h2 = aboot(w2, "cfg.raidSizeMax = 50")
  M.script({ 0.9, 0.4, 0.34, 0.0, 0.3, 0.999 })          -- the size (+50%: x1.5); the count roll 0.40 < 50%: 2 alphas; Two and One; waves 2 and 4
  local _, seen2 = palRaid(h2, w2, G4)
  T.eq(seen2[2][1], "BOSS_AlphaTwo/52/no", "PK: 2 in 4 waves come at waves 2 and 4"); T.eq(seen2[4][1], "BOSS_AlphaOne/52/no")
  T.eq(seen2[3][1], "LizardMan/20/no", "wave 3 is the game's own Pals, grown")
  T.eq(#seen2[3], 11, "x1.5 of 7")
  T.contains(h2.logText(), "alphas chosen: 2 among 4: ")
  T.contains(h2.logText(), "alpha plan: 2 alpha(s) at waves 2, 4 (of waves 1..4)")
  T.contains(h2.logText(), "alpha count: size x1.50, growth off -> 1 + roll 0.40 against 50%: 2 alpha(s)")
  local w3 = aworld()
  local h3 = aboot(w3, "cfg.raidSizeMax = 100")
  M.script({ 0.999, 0.34, 0.34, 0.3, 0.999 })
  local _, seen3 = palRaid(h3, w3, G4)
  T.eq(seen3[2][1], TWO); T.eq(seen3[4][1], TWO, "the same alpha twice when the dice say so (PK, 2026-12-07)")
  T.contains(h3.logText(), "alpha count: size x2.00, growth off -> 2 alpha(s)")
  T.notContains(h3.logText(), "+ roll", "x2.00 is a whole number: no count roll")
  local w4 = aworld()
  local h4 = aboot(w4, "cfg.alphaChance = 0.0")
  palRaid(h4, w4, G3)
  T.eq(#h4.linesWith("boss AFTER write"), 0, "chance 0: a raid of Pals is only counted")
  T.eq(#h4.linesWith("alpha chosen"), 0)
  T.contains(h4.logText(), "raid counted (a raid of Pals)")
end)

T.test("AB several alphas: the old keys alphaCount and alphaUpTo are noted and ignored, never an error", function()
  local w = aworld()
  local h = aboot(w, "cfg.alphaCount = 4\ncfg.alphaUpTo = false\ncfg.raidSizeMax = 0")
  T.eq(#h.linesWith("config alphaCount is gone, ignored"), 1)
  T.eq(#h.linesWith("config alphaUpTo is gone, ignored"), 1)
  M.script({ 0.34 })
  local _, seen = palRaid(h, w, G4)
  T.eq(seen[4][1], "BOSS_AlphaTwo/52/no"); T.eq(#h.linesWith("boss AFTER write"), 1, "one alpha, not four")
end)

T.test("AB levels: an alpha and its escort come at your level, the plain average; the base level and the bonus are for tower bosses", function()
  local w = M.newWorld({ items = ITEMS, alphaIds = ALPHA_IDS })
  w.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } })
  w.addPlayer({ level = 43, pos = { x = 1000.0, y = 1000.0, z = 0.0 }, alphas = ALL_BEATEN })
  local h = aboot(w, "cfg.levelBonus = 50")
  M.script({ 0.9 })                                      -- One or Four qualify at 43 (Two 52 and Five 45 do not): the second, Four
  local _, seen = palRaid(h, w, G3)
  T.eq(seen[3][1], "BOSS_AlphaFour/43/no", "the average 43, not 52 nor 79")
  for s = 2, #seen[3] do T.eq(seen[3][s], "LizardMan/43/no") end
  T.contains(h.logText(), "2 of 5 alpha(s) qualify at alpha level 43")
end)

T.test("AB roll: a raid of Pals rolls at the alphas' own fixed chance; it still counts on the clan's boss chance, and an alpha never resets it", function()
  local w = aworld()
  -- the boss chance: 0 at first, +50% per raid; the alphas' own: 30%, fixed; no gate. A human raid, then three raids of Pals
  local h = aboot(w, "cfg.chanceStart = 0.0\ncfg.chanceStep = 0.5\ncfg.alphaChance = 0.3\n" .. NOGATE)
  M.script({ 0.9, 0.2, 0.0, 0.999, 0.35 })   -- the human raid draws nothing at 0%; Pals: 0.9 misses 30%; 0.2 hits, then the pick, then the wave; 0.35 misses
  local a = announced(h, w, NINJA, M.crowd(5)); h.wave(a)
  M.refill(a, M.crowd(7)); h.wave(a); M.refill(a, M.crowd(9)); h.wave(a)
  T.falsy(isBoss(h, a), "a human raid at 0%")
  T.contains(h.logText(), "boss chance: step 0, 0%: no boss this time, the clan's chance rises to 50% (step 1)")
  local b = palRaid(h, w, G3)
  T.eq(h.members(b)[1], "LizardMan/20/no", "0.9 misses the alphas' 30%, whatever the clan's 50%")
  T.contains(h.logText(), "alpha chance: step 1, 30% (the alphas' own, fixed): no boss this time, the clan's chance rises to 100% (step 2)")
  local c = palRaid(h, w, G3)
  T.eq(h.members(c)[1], "BOSS_AlphaOne/52/no", "0.2 hits the same fixed 30%")
  T.contains(h.logText(), "alphas placed: the clan's boss chance stays at 100% (the alphas have their own chance)")
  T.eq(#h.linesWith("boss placed"), 0, "an alpha never puts the clan back to 0%")
  local d = palRaid(h, w, G3)
  T.eq(h.members(d)[1], "LizardMan/20/no", "0.35 misses: still 30%, the chance did not rise")
  T.eq(#chanceLines(h), 4, "one roll per raid, four raids")
  T.contains(chanceLines(h)[4], "30% (the alphas' own, fixed)")
  T.eq(#h.linesWith("raid counted"), 0, "a raid that rolled is not counted twice")
end)

T.test("AB roll: a missed roll takes no alpha and the pick draw is never made", function()
  local w = aworld()
  local h = aboot(w, "cfg.alphaChance = 0.4\n" .. NOGATE)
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
    T.eq(rolls.calls, 2, "chance 1 draws nothing; one draw picks the alpha, one its wave")
    picks[#picks + 1] = seen[3][1]:match("^([%w_]+)/")
    T.contains(h.logText(), "raid eligible: 4 of 5 alpha(s) qualify at alpha level 52")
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
  T.eq(rolls.calls, 1, "no pick draw with one eligible alpha: only its wave")
end)

T.test("AB eligibility: the gate is the alpha's spawner among the keys set true of an online member; a shared spawner unlocks both, case aside", function()
  -- a key set true in another case, and a key set false, and a key of another clan's member
  local w = aworld({ { alphas = { SP_Shared = true, sp_one = false, sp_four = false } }, { guild = 999, alphas = ALL_BEATEN } })
  local h = aboot(w, "")
  M.script({})   -- every draw 0.999: the last wave
  local inc, seen = palRaid(h, w, G3)
  T.contains(h.logText(), "raid eligible: 2 of 5 alpha(s) qualify at alpha level 52")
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
  T.contains(h3.logText(), "raid eligible: 2 of 5 alpha(s) qualify at alpha level 52")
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
  T.contains(h.logText(), "raid eligible: 5 of 5 alpha(s) qualify at alpha level 60")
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
  T.eq(#h3.linesWith("raid not eligible: no alpha qualifies (alpha level 10: 5 above it, 0 spawner(s) not beaten, 0 gate unreadable): no roll"), 1, "one line for the whole raid")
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
  T.contains(h.logText(), "raid not eligible: no alpha qualifies (alpha level 52: 1 above it, 4 spawner(s) not beaten, 0 gate unreadable): no roll")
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
  T.contains(h.logText(), "raid not eligible: no alpha qualifies (alpha level 52: 1 above it, 0 spawner(s) not beaten, 4 gate unreadable): no roll")
  T.contains(h.logText(), "a step of the read failed")
  T.eq(#h.linesWith("raid counted (not eligible)"), 1)
  local w2 = aworld({ {} })
  local h2 = aboot(w2, "cfg.gateUnreadable = 'boss'")
  M.script({ 0.99 })
  local _, seen2 = palRaid(h2, w2, G3)
  T.eq(seen2[3][1], "BOSS_AlphaFive/52/no")
  T.contains(h2.logText(), "raid eligible: 4 of 5 alpha(s) qualify at alpha level 52, the gate being unreadable and config.gateUnreadable \"boss\"")
  -- one member has beaten One, the other cannot be read: One qualifies, the rest are unreadable, not a no
  local w3 = aworld({ { alphas = { sp_one = true } }, {} })
  local h3 = aboot(w3, "")
  M.script({})
  local _, seen3 = palRaid(h3, w3, G3)
  T.eq(seen3[3][1], "BOSS_AlphaOne/52/no")
  T.contains(h3.logText(), "raid eligible: 1 of 5 alpha(s) qualify at alpha level 52")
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
  T.contains(h.logText(), "raid eligible: 4 of 5 alpha(s) qualify at alpha level 52")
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
  T.contains(h2.logText(), "raid eligible: 5 of 6 alpha(s) qualify at alpha level 52")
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
  local h = aboot(w, "cfg.alphaChance = 0.05")
  M.script({ 0.01, 0.25 })   -- the roll hits the alphas' 5%, the pick (of five) is the second: Two
  local inc = announced(h, w, rowOf(w, G3), M.crowd(5, "LizardMan", 20))
  h.wave(inc)
  T.contains(h.logText(), "the roll says boss")
  rawget(p.char, "_p").CharacterParameterComponent = M.newObject("PalCharacterParameterComponent", { GetLevel = function() return 5 end })
  M.refill(inc, M.crowd(6, "LizardMan", 20)); h.wave(inc)
  M.refill(inc, M.crowd(7, "LizardMan", 20)); h.wave(inc)
  T.truthy(#h.linesWith("boss level kept at ") >= 1)
  T.eq(#h.linesWith("boss NOT placed"), 0)
  T.contains(h.logText(), "alpha raid: BOSS_AlphaTwo")
  T.eq(#h.linesWith("alphas placed"), 1)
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
  T.contains(h.logText(), "loot granted (alpha): its own map drop again, drop row level 0 (boss level 52")
  T.contains(h.logText(), "1 receiving player(s), 0 failed, 0 connected player(s) not receiving")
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
  w.addBase({ level = 0, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 52, 52, 52, 52, 52, 52, 52, 52, 52, 52 } })
  local p = w.addPlayer({ level = 52, pos = { x = 1000.0, y = 1000.0, z = 0.0 }, alphas = ALL_BEATEN })
  local h = aboot(w, "")
  T.contains(h.logText(), "alpha drop of BOSS_AlphaTwo: item NoSuchItem is not a row of the item table, left out")
  M.script({ 0.34 })
  local inc = palRaid(h, w, G3)
  h.dead(inc, "BOSS_AlphaTwo"); M.runOnce()
  T.eq(p.counts.PalItem_ToSell_01, 2); T.eq(p.counts.NoSuchItem, nil)
  -- no drop table at all
  local w2 = M.newWorld({ items = ITEMS, alphaIds = ALPHA_IDS, noDropTable = true })
  w2.addBase({ level = 0, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 52, 52, 52, 52, 52, 52, 52, 52, 52, 52 } })
  local p2 = w2.addPlayer({ level = 52, pos = { x = 1000.0, y = 1000.0, z = 0.0 }, alphas = ALL_BEATEN })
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
  for s = 2, #seen2[3] do T.eq(seen2[3][s], "LizardMan/52/no", "the Pals stay Pals") end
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

-- ---------------------------------------------------------------- PK, 2026-12-13: the count by chance, each alpha's own wave

local ONE = "BOSS_AlphaOne/52/no"
local function isAlpha(m) return type(m) == "string" and m:find("^BOSS_Alpha") ~= nil end

T.test("AB alpha count by chance: x1.5 brings 1 alpha and a 50% chance of a 2nd, x1.7 a 70% chance, x2.0 exactly 2 whatever the roll; one count draw per raid", function()
  local function play(extra, script, counts)
    local w = aworld()
    local h = aboot(w, extra)
    local c = M.script(script)
    local inc, seen = F.playAnnounced(h, w, rowOf(w, G4), counts or { 5, 6, 7, 8 }, "LizardMan", 20)
    return h, seen, c
  end
  -- raidSizeMax = 50: the size is always +50% (x1.5); the draws: size, count roll, two picks (Two, One), two waves (1 and 4)
  local h, seen, c = play("cfg.raidSizeMax = 50", { 0.9, 0.4, 0.34, 0.0, 0.0, 0.999 })
  T.contains(h.logText(), "alpha count: size x1.50, growth off -> 1 + roll 0.40 against 50%: 2 alpha(s)")
  T.eq(#h.linesWith("alpha count:"), 1, "once per raid")
  T.eq(c.calls, 6, "size, count roll, two picks, two waves: the count is one draw")
  T.eq(seen[1][1], TWO); T.eq(seen[4][1], ONE)
  T.eq(#h.linesWith("boss AFTER write"), 2)
  -- the roll at 0.6 misses the 50%: one alpha, at the wave its own draw says (0.3 of 1..4: wave 2)
  h, seen, c = play("cfg.raidSizeMax = 50", { 0.9, 0.6, 0.34, 0.3 })
  T.contains(h.logText(), "alpha count: size x1.50, growth off -> 1 + roll 0.60 against 50%: 1 alpha(s)")
  T.eq(c.calls, 4, "size, count roll, one pick, one wave")
  T.contains(h.logText(), "alpha plan: 1 alpha(s) at waves 2 (of waves 1..4)")
  T.eq(seen[2][1], TWO); T.falsy(isAlpha(seen[4][1]), "the last wave is not forced to bring an alpha")
  T.eq(#h.linesWith("boss AFTER write"), 1)
  -- x1.7 (+70%): 70%
  h = play("cfg.raidSizeMax = 70", { 0.999, 0.69, 0.34, 0.0, 0.0, 0.999 })
  T.contains(h.logText(), "alpha count: size x1.70, growth off -> 1 + roll 0.69 against 70%: 2 alpha(s)")
  h = play("cfg.raidSizeMax = 70", { 0.999, 0.71, 0.34, 0.5 })
  T.contains(h.logText(), "alpha count: size x1.70, growth off -> 1 + roll 0.71 against 70%: 1 alpha(s)")
  -- x2.0: two, no count roll (the next draws are the picks)
  for _, r in ipairs({ 0.0, 0.5, 0.999 }) do
    h, seen, c = play("cfg.raidSizeMax = 100", { 0.999, 0.34, 0.0, 0.0, 0.999 })
    T.contains(h.logText(), "alpha count: size x2.00, growth off -> 2 alpha(s)")
    T.eq(c.calls, 5, "no count draw at x2.00"); T.eq(#h.linesWith("boss AFTER write"), 2)
  end
  -- x4.0: four, no count draw either
  h, _, c = play("cfg.raidSizeMax = 300", { 0.999, 0.34, 0.0, 0.99, 0.6, 0.0, 0.3, 0.6, 0.999 })
  T.contains(h.logText(), "alpha count: size x4.00, growth off -> 4 alpha(s)"); T.eq(c.calls, 9)
end)

T.test("AB alpha plan: each alpha draws its own wave: both in one wave, both early, spread; none forced to the end; the boss wave is the first planned one", function()
  local function play(extra, script, counts)
    local w = aworld()
    local h = aboot(w, extra)
    M.script(script)
    local inc, seen = F.playAnnounced(h, w, rowOf(w, G4), counts or { 5, 6, 7, 8 }, "LizardMan", 20)
    return h, seen
  end
  local X2 = "cfg.raidSizeMax = 100"   -- x2.0: two alphas, no count roll; draws: the size, Two and One, then their two waves
  -- both in wave 3: slots 1 and 2 of that wave, nothing at the end
  local h, seen = play(X2, { 0.999, 0.34, 0.0, 0.6, 0.6 })
  T.eq(seen[3][1], TWO); T.eq(seen[3][2], ONE, "two alphas in one wave")
  T.falsy(isAlpha(seen[1][1]) or isAlpha(seen[2][1]) or isAlpha(seen[4][1]))
  T.contains(h.logText(), "alpha plan: 2 alpha(s) at waves 3 (x2) (of waves 1..4)")
  T.eq(#h.linesWith("alpha plan: 2"), 1, "the plan is logged once")
  T.eq(#h.linesWith("boss AFTER write"), 2); T.eq(#h.linesWith("alphas placed"), 1)
  T.contains(h.logText(), "wave 3/4 of " .. G4 .. " (Pals), ALPHA WAVE (the group has 4)")   -- the boss wave is the first planned wave
  T.contains(h.logText(), "wave 4/4 of " .. G4 .. " (Pals), LAST WAVE")
  -- both early: waves 1 and 2, the last wave is a plain one
  h, seen = play(X2, { 0.999, 0.34, 0.0, 0.0, 0.3 })
  T.eq(seen[1][1], TWO); T.eq(seen[2][1], ONE)
  T.falsy(isAlpha(seen[3][1]) or isAlpha(seen[4][1]), "nothing at the end")
  T.contains(h.logText(), "alpha plan: 2 alpha(s) at waves 1, 2 (of waves 1..4)")
  -- spread: waves 1 and 4
  h, seen = play(X2, { 0.999, 0.34, 0.0, 0.0, 0.999 })
  T.eq(seen[1][1], TWO); T.eq(seen[4][1], ONE); T.falsy(isAlpha(seen[2][1]) or isAlpha(seen[3][1]))
  T.contains(h.logText(), "alpha plan: 2 alpha(s) at waves 1, 4 (of waves 1..4)")
  -- one alpha (no size): its own wave, here wave 2 (draw 0.3), and the log says where it comes
  h, seen = play("cfg.raidSizeMax = 0", { 0.34, 0.3 })
  T.eq(seen[2][1], TWO); T.falsy(isAlpha(seen[4][1]))
  T.contains(h.logText(), "alpha chosen: BOSS_AlphaTwo (Alpha Two, map level 52, spawner sp_shared) among 4, it comes at wave 2")
  T.contains(h.logText(), "alpha plan: 1 alpha(s) at waves 2 (of waves 1..4)")
  -- a group of five waves: the last alpha wave is 4 (3 to 4 waves, not 5): a draw of 0.999 is wave 4
  local w = aworld()
  local h5 = aboot(w, "cfg.raidSizeMax = 0")
  M.script({ 0.34, 0.999 })
  local _, seen5 = palRaid(h5, w, G5)
  T.eq(seen5[4][1], TWO); T.falsy(isAlpha(seen5[5][1]), "never the fifth wave")
  T.contains(h5.logText(), "alpha plan: 1 alpha(s) at waves 4 (of waves 1..4)")
end)

T.test("AB alpha plan: a wave never takes more alphas than it holds: the extra ones are dropped with a line when no later wave is planned", function()
  local function play(script)
    local w = aworld()
    local h = aboot(w, "cfg.raidSizeMax = 240")   -- x3.4: three alphas, a fourth at 40%
    M.script(script)
    -- wave 2 holds ONE member of the game's, grown to 3 (x3.4); the others as usual
    local _, seen = F.playAnnounced(h, w, rowOf(w, G4), { 5, 1, 7, 8 }, "LizardMan", 20)
    return h, seen
  end
  -- the draws: size (+240%), count roll 0.3 (a fourth alpha), four picks, four waves: 2, 2, 2, 4: wave 2 holds the three
  local h, seen = play({ 0.999, 0.3, 0.34, 0.0, 0.99, 0.6, 0.3, 0.3, 0.3, 0.999 })
  T.contains(h.logText(), "alpha count: size x3.40, growth off -> 3 + roll 0.30 against 40%: 4 alpha(s)")
  T.contains(h.logText(), "alpha plan: 4 alpha(s) at waves 2 (x3), 4 (of waves 1..4)")
  T.eq(#seen[2], 3, "the one-member wave grew to 3")
  for i = 1, 3 do T.truthy(isAlpha(seen[2][i]), "wave 2 slot " .. i) end
  T.truthy(isAlpha(seen[4][1]))
  T.notContains(h.logText(), "alpha plan: wave 2 holds", "it holds them all: nothing moves, nothing is dropped")
  -- all four planned in wave 2: three fit, the fourth has no later wave: dropped, said
  h, seen = play({ 0.999, 0.3, 0.34, 0.0, 0.99, 0.6, 0.3, 0.3, 0.3, 0.3 })
  T.contains(h.logText(), "alpha plan: 4 alpha(s) at waves 2 (x4) (of waves 1..4)")
  T.contains(h.logText(), "alpha plan: wave 2 holds 3 member(s), 1 alpha(s) dropped (no later wave in the plan)")
  T.eq(#h.linesWith("boss AFTER write"), 3, "three written, the fourth dropped")
  T.falsy(isAlpha(seen[4][1]))
end)

T.test("AB alpha plan: a raid decided late (by the queued task of wave 2) draws its waves among the ones to come only", function()
  local w = M.newWorld({ items = ITEMS, alphaIds = ALPHA_IDS })
  w.addBase({ level = 0, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = {} })   -- no player, no Pal: no level at wave 1
  local h = aboot(w, "cfg.raidSizeMax = 0\ncfg.requireBeaten = false")
  M.script({ 0.34, 0.0 })   -- the pick, then the wave draw 0.0: the first wave still open is 3 (the queued task of wave 2 decides; without the floor it would be wave 1, gone)
  local inc = announced(h, w, rowOf(w, G4), M.crowd(5, "LizardMan", 20))
  h.wave(inc)
  T.contains(h.logText(), "eligibility not known yet")
  T.eq(#h.linesWith("alpha plan:"), 0, "nothing decided at wave 1")
  w.addPlayer({ level = 52, pos = { x = 1000.0, y = 1000.0, z = 0.0 }, alphas = ALL_BEATEN })
  local seen = {}
  for i = 2, 4 do M.refill(inc, M.crowd(4 + i, "LizardMan", 20)); h.wave(inc); seen[i] = h.members(inc) end
  T.contains(h.logText(), "alpha chance: step 0, 100% (the alphas' own, fixed): the roll says boss, the alphas' waves are drawn next")
  T.contains(h.logText(), "alpha plan: 1 alpha(s) at waves 3 (of waves 3..4)")
  T.truthy(isAlpha(seen[3][1]), "wave 3, the first wave not gone when the queued task decided: " .. tostring(seen[3][1]))
  T.falsy(isAlpha(seen[2][1]) or isAlpha(seen[4][1]))
  T.contains(h.logText(), "wave 3/4 of " .. G4 .. " (Pals), ALPHA WAVE (the group has 4)")
  T.eq(#h.linesWith("boss AFTER write"), 1)
end)

T.finish("test_flow_alpha")
